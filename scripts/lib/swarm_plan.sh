#!/usr/bin/env bash
# ============================================================
# ACFS Swarm Plan - queue-aware launch advisor
#
# Reads current swarm status and capacity JSON, then emits a read-only
# launch recommendation. This script never starts agents, mutates Beads,
# sends Agent Mail, force-releases reservations, or runs build commands.
# ============================================================

set -euo pipefail

SWARM_PLAN_JSON=false
SWARM_PLAN_AGENTS=""
SWARM_PLAN_PROFILE="balanced"
SWARM_PLAN_WORKLOAD="standard"
SWARM_PLAN_STATUS_FILE=""
SWARM_PLAN_CAPACITY_FILE=""
SWARM_PLAN_MAX_INPUT_BYTES=1048576
SWARM_PLAN_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SWARM_STATUS_SCRIPT="${ACFS_SWARM_STATUS_SCRIPT:-$SWARM_PLAN_SCRIPT_DIR/swarm_status.sh}"
SWARM_CAPACITY_SCRIPT="${ACFS_SWARM_CAPACITY_SCRIPT:-$SWARM_PLAN_SCRIPT_DIR/capacity.sh}"

swarm_plan_usage() {
    cat <<'EOF'
Usage: acfs swarm plan --agents N [OPTIONS]

Options:
  --json              Emit machine-readable JSON
  --agents N          Requested agent count (1 through 1000000)
  --profile NAME      balanced, codex-heavy, review-heavy, or docs-heavy
                      (default: balanced)
  --workload NAME     light, standard, or heavy (default: standard)
  --status-file FILE  Read an existing swarm_status.json snapshot
  --capacity-file FILE
                      Replay saved capacity with --status-file; run no probes
  --help, -h          Show this help

Live capacity plans allocate agents only to selected native providers.
Paired snapshot replay does not consult this machine's installation.

Exit codes:
  0  Launch is reasonable
  1  Review warnings; a wait recommendation forbids launch advice
  2  Hard blockers must be fixed before launching
EOF
}

swarm_plan_parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --json)
                SWARM_PLAN_JSON=true
                shift
                ;;
            --agents)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --agents requires a positive integer" >&2
                    return 2
                fi
                SWARM_PLAN_AGENTS="$2"
                shift 2
                ;;
            --profile)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --profile requires a value" >&2
                    return 2
                fi
                SWARM_PLAN_PROFILE="$2"
                shift 2
                ;;
            --workload)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --workload requires a value" >&2
                    return 2
                fi
                SWARM_PLAN_WORKLOAD="$2"
                shift 2
                ;;
            --status-file)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --status-file requires a path" >&2
                    return 2
                fi
                SWARM_PLAN_STATUS_FILE="$2"
                shift 2
                ;;
            --capacity-file)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --capacity-file requires a path" >&2
                    return 2
                fi
                SWARM_PLAN_CAPACITY_FILE="$2"
                shift 2
                ;;
            --help|-h)
                swarm_plan_usage
                return 100
                ;;
            *)
                echo "Error: unknown option: $1" >&2
                echo "Run 'acfs swarm plan --help' for usage." >&2
                return 2
                ;;
        esac
    done

    # Bound and normalize decimal input before Bash arithmetic or jq --argjson.
    # Leading zeroes must not select octal, and huge values must not wrap.
    if [[ ! "$SWARM_PLAN_AGENTS" =~ ^[0-9]+$ || ${#SWARM_PLAN_AGENTS} -gt 32 ]]; then
        echo "Error: --agents requires an integer from 1 through 1000000" >&2
        return 2
    fi
    SWARM_PLAN_AGENTS="${SWARM_PLAN_AGENTS#"${SWARM_PLAN_AGENTS%%[!0]*}"}"
    if [[ -z "$SWARM_PLAN_AGENTS" || ${#SWARM_PLAN_AGENTS} -gt 7 ]] || (( 10#$SWARM_PLAN_AGENTS > 1000000 )); then
        echo "Error: --agents requires an integer from 1 through 1000000" >&2
        return 2
    fi
    SWARM_PLAN_AGENTS="$((10#$SWARM_PLAN_AGENTS))"

    if [[ -n "$SWARM_PLAN_CAPACITY_FILE" && -z "$SWARM_PLAN_STATUS_FILE" ]]; then
        echo "Error: --capacity-file requires --status-file for paired replay" >&2
        return 2
    fi

    case "$SWARM_PLAN_PROFILE" in
        balanced|codex-heavy|review-heavy|docs-heavy) ;;
        *)
            echo "Error: unsupported profile: $SWARM_PLAN_PROFILE" >&2
            return 2
            ;;
    esac

    case "$SWARM_PLAN_WORKLOAD" in
        light|standard|heavy) ;;
        *)
            echo "Error: unsupported workload: $SWARM_PLAN_WORKLOAD" >&2
            return 2
            ;;
    esac
}

swarm_plan_binary_path() {
    local name="${1:-}"
    local path_value=""

    [[ -n "$name" ]] || return 1
    case "$name" in
        .|..|*/*) return 1 ;;
    esac

    path_value="$(command -v "$name" 2>/dev/null || true)"
    [[ -n "$path_value" && -x "$path_value" ]] || return 1
    printf '%s\n' "$path_value"
}

# Bind live advice to the same target account and saved scope as NTM launch.
# No provider version, credential, or configuration probes belong in planning.
swarm_plan_collect_selection() (
    local jq_bin="$1" home="${TARGET_HOME:-${HOME:-}}" user="" checkpoint="" mode="" bytes=""
    local -a providers=() identity=()
    PATH=/usr/sbin:/usr/bin:/sbin:/bin
    user="$(id -un)" || return 1
    [[ -n "$user" && "${TARGET_USER:-$user}" == "$user" && "$home" == /* && "$home" != / ]] || return 1
    home="${home%/}"
    # shellcheck source=state.sh
    source "$SWARM_PLAN_SCRIPT_DIR/state.sh" --selection-only >/dev/null || return 1
    checkpoint="$(state_get_launch_file "$home" "${ACFS_STATE_FILE:-}")" || return 1
    if [[ "$checkpoint" == "$home/.acfs/state.json" && ! -e "$checkpoint" && ! -L "$checkpoint" ]]; then
        # Only an absent default checkpoint carries legacy Vibe behavior.
        mode=vibe
        ACFS_STATE_SELECTION_MODE=legacy
    else
        # Match the regular-file and byte bounds enforced at launch.
        [[ -f "$checkpoint" && ! -L "$checkpoint" ]] || return 1
        bytes="$(stat -c %s -- "$checkpoint")" || return 1
        (( bytes <= SWARM_PLAN_MAX_INPUT_BYTES )) || return 1
        [[ "$checkpoint" != "$home/.acfs/state.json" ]] || identity+=(allow-legacy-identity)
        state_load_module_selection "$checkpoint" "$home" "$user" "${identity[@]}" || return 1
        state_validate_module_selection_catalog_file "$SWARM_PLAN_SCRIPT_DIR/../generated/manifest_index.sh" || return 1
        mode="$ACFS_STATE_INSTALL_MODE"
        [[ "$mode" == safe || "$mode" == vibe ]] || return 1
    fi
    state_module_is_selected stack.ntm || return 3
    state_module_is_selected agents.claude && providers+=(cc)
    state_module_is_selected agents.codex && providers+=(cod)
    state_module_is_selected agents.antigravity && providers+=(agy)
    (( ${#providers[@]} > 0 )) || return 4
    "$jq_bin" -cn --arg mode "$mode" --arg scope "$ACFS_STATE_SELECTION_MODE" \
        --args '{mode:$mode, scope:$scope, providers:$ARGS.positional}' "${providers[@]}"
)

swarm_plan_collect_status_json() {
    if [[ -n "$SWARM_PLAN_STATUS_FILE" ]]; then
        if [[ ! -f "$SWARM_PLAN_STATUS_FILE" ]]; then
            echo "Error: status file not found: $SWARM_PLAN_STATUS_FILE" >&2
            return 2
        fi
        cat -- "$SWARM_PLAN_STATUS_FILE"
        return $?
    fi

    if [[ ! -f "$SWARM_STATUS_SCRIPT" ]]; then
        echo "Error: swarm_status.sh not found" >&2
        return 2
    fi

    bash "$SWARM_STATUS_SCRIPT" --json
}

swarm_plan_collect_capacity_json() {
    if [[ -n "$SWARM_PLAN_CAPACITY_FILE" ]]; then
        if [[ ! -f "$SWARM_PLAN_CAPACITY_FILE" ]]; then
            echo "Error: capacity file not found: $SWARM_PLAN_CAPACITY_FILE" >&2
            return 2
        fi
        cat -- "$SWARM_PLAN_CAPACITY_FILE"
        return $?
    fi

    if [[ ! -f "$SWARM_CAPACITY_SCRIPT" ]]; then
        echo "Error: capacity.sh not found" >&2
        return 2
    fi

    bash "$SWARM_CAPACITY_SCRIPT" \
        --json \
        --workload "$SWARM_PLAN_WORKLOAD" \
        --profile "${SWARM_PLAN_AGENTS}-agents" \
        --recommend-ntm
}

# A trailing sentinel preserves whitespace through command substitution. Bash
# drops NUL bytes, so taint them with another invalid JSON control byte instead
# of accidentally turning malformed input into a valid (possibly healthy) report.
swarm_plan_collect_bounded_json() {
    local collector="$1"
    "$collector" 2>/dev/null | head -c "$((SWARM_PLAN_MAX_INPUT_BYTES + 1))" \
        | LC_ALL=C tr '\000' '\001' || return $?
    printf '.'
}

# Validate the original JSON stream before normal parsing: jq normally keeps
# only the last duplicate key, which could conceal an earlier fail/zero limit.
# Completed node paths are unique in an unambiguous JSON tree, including empty
# containers and scalar/container replacements. Bound nesting and node counts.
swarm_plan_validate_snapshot() {
    local jq_bin="$1" kind="$2" input="$3"
    local LC_ALL=C
    (( ${#input} <= SWARM_PLAN_MAX_INPUT_BYTES )) || return 1
    printf '%s' "$input" | "$jq_bin" -ne --stream '
      reduce inputs as $event ({seen: {}, count: 0};
        ($event[0] | if ($event | length) == 1 then .[:-1] else . end) as $path
        | ($path | tojson) as $key
        | if ($path | length) > 32 or .count >= 50000 or .seen[$key] then
            error("ambiguous or excessive JSON")
          else .seen[$key] = true | .count += 1 end)
      | true
    ' >/dev/null 2>&1 || return 1

    printf '%s' "$input" | "$jq_bin" -es \
        --arg kind "$kind" --arg workload "$SWARM_PLAN_WORKLOAD" \
        --argjson agents "$SWARM_PLAN_AGENTS" '
      def number_value:
        if type == "number" then .
        elif type == "string" and test("^[0-9]+([.][0-9]+)?$") then tonumber
        else -1 end;
      def nonnegative:
        number_value | . >= 0 and . <= 9007199254740991;
      def count:
        number_value | . >= 0 and . <= 9007199254740991 and . == floor;
      def telemetry_count:
        if type == "number" then
          isfinite and (isnan | not) and . >= 0 and . <= 9007199254740991 and . == floor
        else false end;
      def psi_percentage:
        if type == "number" then
          isfinite and (isnan | not) and . >= 0 and . <= 100
        else false end;
      def counts($keys):
        . as $o | all($keys[]; . as $k | $o[$k] == null or ($o[$k] | count));
      def state:
        . == "pass" or . == "warn" or . == "fail" or . == "unknown" or . == "timeout" or . == "skip";
      def diagnostic:
        (.status == null or (.status | state))
        and (.warnings == null or (.warnings | type == "array" and all(.[]; type == "string")));
      def probe:
        if . == null then true else
          type == "object" and diagnostic
          and (. as $o | all(["available", "healthy", "status_json_ok", "queue_json_ok",
            "robot_ok", "robot_status_ok", "tmux_available"][];
            . as $k | $o[$k] == null or ($o[$k] | type == "boolean")))
          and counts(["queue_depth", "active_build_count", "slots_available", "slots_total",
            "workers_total", "workers_healthy", "workers_busy", "workers_offline",
            "pressure_warning_count", "stale_worker_count", "ready_count", "open_count",
            "in_progress_count", "stale_in_progress_count", "stale_work_count", "stale_count",
            "tmux_session_count", "tmux_window_count"])
        end;
      length == 1 and (.[0] |
        type == "object" and .schema_version == 1
        and (.status == "pass" or .status == "warn" or .status == "fail")
        and if $kind == "status" then
          (.host | type == "object" and diagnostic
            and counts(["cpu_count", "mem_available_kb"])
            and (.load_1m == null or (.load_1m | nonnegative))
            and (.swap_total_kb == null or (.swap_total_kb | telemetry_count))
            and (.swap_free_kb == null or (.swap_free_kb | telemetry_count))
            and (.swap_total_kb == null or .swap_free_kb == null or .swap_free_kb <= .swap_total_kb)
            and (.memory_psi_some_avg60 == null or (.memory_psi_some_avg60 | psi_percentage))
            and (.memory_psi_full_avg60 == null or (.memory_psi_full_avg60 | psi_percentage))
            and (.memory_psi_some_avg60 == null or .memory_psi_full_avg60 == null
              or .memory_psi_full_avg60 <= .memory_psi_some_avg60))
          and (.probes | type == "object"
            and all(.agent_mail, .beads, .bv, .rch, .ntm; probe))
          and (.stale_work == null or (.stale_work | type == "object"
            and counts(["total_stale_count", "stale_count"])))
        else
          (.capacity | type == "object"
            and (.recommended_agent_count | count)
            and (if .safe_agent_count == null then (.max_agent_count | count)
                 else (.safe_agent_count | count) end)
            and counts(["safe_agent_count", "max_agent_count"]))
          and (.profile_check == null or (.profile_check | type == "object" and diagnostic
            and (.requested_agents == null or ((.requested_agents | count)
              and (.requested_agents | number_value) == $agents))))
          and (.assumptions == null or (.assumptions | type == "object"
            and (.workload == null or .workload == $workload)))
          and (.host == null or (.host | type == "object" and counts(["cpu_count"])))
          and (.recommendations == null or (.recommendations | type == "array"
            and all(.[]; type == "string")))
        end)
    ' >/dev/null 2>&1
}

swarm_plan_jq_filter() {
    cat <<'JQ'
def n($v):
  if $v == null then 0
  elif ($v | type) == "number" then $v
  elif (($v | type) == "string") and ($v | test("^[0-9]+([.][0-9]+)?$")) then ($v | tonumber)
  else 0 end;

def b($v): $v == true;
def min2($a; $b): if $a < $b then $a else $b end;

def check($id; $status; $summary; $details; $commands):
  {
    id: $id,
    status: $status,
    summary: $summary,
    details: $details,
    commands: $commands
  };

def agent_mix($count; $profile):
  (if $profile == "codex-heavy" then {cc:5, cod:11, agy:4}
   elif $profile == "docs-heavy" then {cc:1, cod:1, agy:2}
   elif $profile == "review-heavy" then {cc:1, cod:1, agy:1}
   else {cc:2, cod:2, agy:1} end) as $weights
  | ($selection.providers // ["cc", "cod", "agy"]) as $providers
  | ([$providers[] | $weights[.]] | add) as $total
  | (reduce $providers[] as $key ({cc:0, cod:0, agy:0};
       .[$key] = ($count * $weights[$key] / $total | floor))) as $mix
  # Preserve the original profile rounding when all providers are available.
  # For a subset, give the last slot to the largest fractional remainder.
  | (if ($providers | length) == 3 then
       (if $profile == "codex-heavy" then "cod" else "agy" end)
     else ($providers | max_by(($count * $weights[.]) % $total)) end) as $last
  | $mix | .[$last] += ($count - ($mix | add));

def example_plan($count; $safe; $recommended; $has_warnings; $has_failures; $must_wait):
  if $has_failures then
    {requested_agents: $count, status: "fail", recommendation: "block"}
  elif $safe < 1 or $count > $safe then
    {requested_agents: $count, status: "fail", recommendation: "block"}
  elif $must_wait or $recommended < 1 or $count > $recommended then
    {requested_agents: $count, status: "warn", recommendation: "defer_or_reduce"}
  elif $has_warnings then
    {requested_agents: $count, status: "warn", recommendation: "launch_with_review"}
  else
    {requested_agents: $count, status: "pass", recommendation: "launch"}
  end;

$status as $s
| $capacity as $c
| ($s.probes.agent_mail // {}) as $am
| ($s.probes.beads // {}) as $beads
| ($s.probes.bv // {}) as $bv
| ($s.probes.rch // {}) as $rch
| ($s.probes.ntm // {}) as $ntm
| ($s.host // {}) as $host
| (n($host.cpu_count)) as $host_cpu_count
| (n($host.load_1m)) as $host_load_1m
| (n($host.mem_available_kb)) as $host_mem_available_kb
| ($host.swap_total_kb != null and $host.swap_free_kb != null) as $host_swap_known
| ($host.memory_psi_some_avg60 != null and $host.memory_psi_full_avg60 != null) as $host_psi_known
| ($host_cpu_count > 0 and $host.load_1m != null and $host.mem_available_kb != null
   and $host_swap_known and $host_psi_known) as $host_evidence_known
| (if $host_swap_known and $host.swap_total_kb > 0 then
     (($host.swap_total_kb - $host.swap_free_kb) / $host.swap_total_kb * 100)
   else null end) as $host_swap_used_percent
# These are conservative launch-admission thresholds, not kernel OOM limits.
# No configured swap (0/0) is distinct from exhausted configured swap.
| ($host.memory_psi_full_avg60 != null and $host.memory_psi_full_avg60 >= 10) as $host_memory_stalled
| ($host.memory_psi_full_avg60 != null and $host.memory_psi_full_avg60 >= 1) as $host_memory_pressure
| (if n($host.cpu_count) > 0 then (n($host.load_1m) / n($host.cpu_count)) else 0 end) as $host_load_ratio
| (($host_cpu_count > 0 and $host_load_ratio >= 1.25)
   or ($host.mem_available_kb != null and $host_mem_available_kb < 4194304)
   or $host_memory_pressure or $host_swap_used_percent >= 90) as $host_pressure_high
| (n($c.capacity.recommended_agent_count)) as $capacity_recommended
| (n($c.capacity.safe_agent_count)) as $capacity_safe
# Zero is a real capacity limit, not a request to use the larger legacy maximum.
| (if $c.capacity.safe_agent_count != null then $capacity_safe else n($c.capacity.max_agent_count) end) as $safe_from_capacity
| (n($rch.queue_depth)) as $rch_queue_depth
| (n($rch.active_build_count)) as $rch_active_builds
| (n($rch.slots_available)) as $rch_slots_available
| (n($rch.workers_total)) as $rch_workers_total
| (n($rch.workers_healthy)) as $rch_workers_healthy
| (n($rch.workers_busy)) as $rch_workers_busy
| (n($rch.workers_offline)) as $rch_workers_offline
| (n($rch.pressure_warning_count)) as $rch_pressure_warning_count
| (n($rch.stale_worker_count)) as $rch_stale_worker_count
| ((b($rch.queue_json_ok) | not) or $rch_stale_worker_count > 0
   or ($rch.status != "pass" and $rch.status != "warn")
   or any([$rch.queue_depth, $rch.active_build_count, $rch.slots_available,
     $rch.workers_total, $rch.workers_healthy][]; . == null)) as $rch_telemetry_uncertain
| (n($beads.stale_in_progress_count) + n($beads.stale_work_count) + n($beads.stale_count) + n($s.stale_work.total_stale_count) + n($s.stale_work.stale_count)) as $stale_work_count
| (
    if (b($rch.available) | not) then "fail"
    elif (b($rch.status_json_ok) | not) or $rch.status == "fail" then "fail"
    elif ($rch_workers_total < 1) then "fail"
    elif ($rch_workers_total > 0 and $rch_workers_healthy < 1) then "fail"
    elif ($rch.status == "warn" or $rch_telemetry_uncertain or $rch_slots_available < 1 or $rch_queue_depth > 0 or $rch_active_builds > 0 or $rch_workers_busy > 0 or $rch_pressure_warning_count > 0) then "warn"
    else "pass" end
  ) as $rch_check_status
| (if $safe_from_capacity > 0 then $safe_from_capacity else 0 end) as $safe_agents
# Every limit constrains the result. RCH availability must never increase the
# host recommendation, and an exhausted limit must never fall back to a larger one.
| (min2($requested_agents; min2($safe_agents; $capacity_recommended))) as $host_recommended
| (
    if $rch_check_status == "fail" or $rch_telemetry_uncertain then 0
    elif $rch_check_status == "warn" then min2($host_recommended; $rch_slots_available)
    else $host_recommended end
  ) as $recommended_agents
| [
    check(
      "reported_health";
      (if $s.status == "fail" or $host.status == "fail" then "fail"
       elif $s.status == "warn" or ($host.status // "unknown") != "pass" then "warn"
       else "pass" end);
      (if $s.status == "fail" or $host.status == "fail" then "Source status reports a hard blocker"
       elif $s.status == "warn" or ($host.status // "unknown") != "pass" then "Source status reports warnings or uncertain host health"
       else "Source status reports usable health" end);
      ($host.warnings // []);
      ["acfs swarm status --json"]
    ),
    check(
      "host_capacity";
      (if ($safe_agents < 1 or $requested_agents > $safe_agents or ($c.status // "warn") == "fail" or ($c.profile_check.status // "warn") == "fail") then "fail"
       elif (($c.status // "warn") == "warn" or ($c.profile_check.status // "pass") == "warn" or $capacity_recommended < 1 or $requested_agents > $capacity_recommended) then "warn"
       else "pass" end);
      (if ($safe_agents < 1) then "Capacity model reports no safe launch size"
       elif $requested_agents > $safe_agents then "Requested agent count exceeds the safe capacity limit"
       elif ($c.status == "fail" or $c.profile_check.status == "fail") then "Capacity model reports a hard blocker"
       elif $capacity_recommended < 1 then "Capacity model recommends waiting before launching"
       elif $requested_agents > $capacity_recommended then "Requested count exceeds the conservative recommendation"
       elif ($c.status == "warn" or $c.profile_check.status == "warn") then "Capacity model reports warnings requiring review"
       else "Requested count is within the capacity recommendation" end);
      ($c.recommendations // []);
      ["acfs capacity --json --profile " + ($requested_agents | tostring) + "-agents --recommend-ntm"]
    ),
    check(
      "host_pressure";
      (if $host_memory_stalled then "fail"
       elif ($host_evidence_known | not) or $host_pressure_high then "warn" else "pass" end);
      (if $host_memory_stalled then "Sustained full memory pressure is at least 10%; wait for stalls to clear"
       elif $host_memory_pressure then "Sustained full memory pressure is at least 1%; pause new launches"
       elif $host_swap_used_percent >= 90 then "Swap use is at least 90%; pause new launches until headroom recovers"
       elif ($host_evidence_known | not) then "Host pressure telemetry is incomplete; collect fresh CPU, load, memory, swap and PSI readings"
       elif ($host_cpu_count > 0 and $host_load_ratio >= 1.25 and $host.mem_available_kb != null and $host_mem_available_kb < 4194304) then "Host load and available memory are already under pressure"
       elif ($host_cpu_count > 0 and $host_load_ratio >= 1.25) then "Host load is already high; pause new launches until pressure clears"
       elif ($host.mem_available_kb != null and $host_mem_available_kb < 4194304) then "Available memory is below the conservative launch threshold"
       else "Host pressure is acceptable" end);
      ([
        if ($host_cpu_count > 0 and $host_load_ratio >= 1.25) then "load_1m=" + ($host_load_1m | tostring) + " cpu_count=" + ($host_cpu_count | tostring) else empty end,
        if ($host.mem_available_kb != null and $host_mem_available_kb < 4194304) then "mem_available_kb=" + ($host_mem_available_kb | tostring) else empty end,
        if $host.swap_total_kb != null then "swap_total_kb=" + ($host.swap_total_kb | tostring) else "swap_total_kb=unknown" end,
        if $host.swap_free_kb != null then "swap_free_kb=" + ($host.swap_free_kb | tostring) else "swap_free_kb=unknown" end,
        if $host_swap_used_percent != null then "swap_used_percent=" + ($host_swap_used_percent | tostring) else empty end,
        if $host.memory_psi_some_avg60 != null then "memory_psi_some_avg60=" + ($host.memory_psi_some_avg60 | tostring) else "memory_psi_some_avg60=unknown" end,
        if $host.memory_psi_full_avg60 != null then "memory_psi_full_avg60=" + ($host.memory_psi_full_avg60 | tostring) else "memory_psi_full_avg60=unknown" end
      ]);
      ["acfs swarm status --json", "acfs capacity --json --recommend-ntm"]
    ),
    check(
      "rch_pressure";
      $rch_check_status;
      (if (b($rch.available) | not) then "RCH is unavailable for CPU-heavy build/test offload"
       elif (b($rch.status_json_ok) | not) then "RCH status JSON failed or timed out"
       # A probe that parsed but failed (e.g. no workers registered) must name
       # the real cause, not a JSON/timeout failure the operator cannot find.
       elif ($rch_workers_total < 1) then "RCH reports no workers"
       elif ($rch_workers_total > 0 and $rch_workers_healthy < 1) then "RCH reports no healthy workers"
       elif $rch.status == "fail" then "RCH status probe reports a failure; inspect rch status"
       elif (b($rch.queue_json_ok) | not) then "RCH queue telemetry failed or is unavailable; wait for a fresh probe"
       elif $rch_stale_worker_count > 0 then "RCH pressure telemetry has stale workers; wait for fresh telemetry"
       elif $rch_telemetry_uncertain then "RCH pressure telemetry is incomplete; collect fresh counters"
       elif $rch_slots_available < 1 then "RCH has no available build slots; wait for capacity"
       elif $rch_queue_depth > 0 then "RCH queue already has pending work"
       elif $rch_active_builds > 0 then "RCH has active builds"
       elif $rch_pressure_warning_count > 0 then "RCH workers report elevated pressure"
       elif $rch_workers_busy > 0 or $rch.status == "warn" then "RCH reports busy workers or warnings requiring review"
       else "RCH pressure is acceptable" end);
      ($rch.warnings // []);
      ["rch status", "rch queue --json", "rch workers probe --all"]
    ),
    check(
      "coordination_health";
      (if ((b($am.available) | not) or (b($beads.available) | not) or (b($bv.available) | not) or ($beads.status // "warn") != "pass" or (b($bv.robot_ok) | not)) then "fail"
       elif (($am.status // "warn") != "pass" or ($am.healthy == false)) then "warn"
       else "pass" end);
      (if (b($beads.available) | not) then "br is unavailable"
       elif (b($bv.available) | not) then "bv is unavailable"
       elif (b($am.available) | not) then "Agent Mail CLI is unavailable"
       elif ($beads.status // "warn") != "pass" then "Beads JSON commands failed or timed out"
       elif (b($bv.robot_ok) | not) then "bv robot mode failed or timed out"
       elif (($am.status // "warn") != "pass" or ($am.healthy == false)) then "Agent Mail health is uncertain"
       else "Coordination probes are usable" end);
      (($am.warnings // []) + ($beads.warnings // []) + ($bv.warnings // []));
      ["br ready --json", "bv --robot-next", "mcp-agent-mail doctor check --json"]
    ),
    check(
      "ntm_tmux";
      (if (b($ntm.available) | not) then "fail"
       elif (b($ntm.robot_status_ok)) then "pass"
       elif (b($ntm.tmux_available)) then "warn"
       else "fail" end);
      (if (b($ntm.available) | not) then "NTM is unavailable for launch command generation"
       elif (b($ntm.robot_status_ok)) then "NTM robot status is usable"
       elif (b($ntm.tmux_available)) then "NTM robot status is uncertain, but tmux is usable"
       else "NTM and tmux are unavailable" end);
      ($ntm.warnings // []);
      ["ntm --robot-status", "tmux list-sessions -F '#S #{session_windows}'"]
    ),
    check(
      "active_work";
      (if $stale_work_count > 0 or n($beads.in_progress_count) > 0 then "warn" else "pass" end);
      (if $stale_work_count > 0 then "Stale in-progress work requires verification before adding agents"
       elif n($beads.in_progress_count) > 0 then "There is active in-progress Beads work; inspect before adding agents"
       else "No in-progress Beads work reported" end);
      (if $stale_work_count > 0 then ["stale_work_count=" + ($stale_work_count | tostring)] else [] end);
      ["br list --status in_progress --json", "acfs swarm status --json", "acfs swarm doctor --stale-hours 12"]
    ),
    check(
      "active_sessions";
      (if n($ntm.tmux_session_count) >= $requested_agents and $requested_agents > 1 then "warn" else "pass" end);
      (if n($ntm.tmux_session_count) >= $requested_agents and $requested_agents > 1 then "Existing tmux session count is already at or above the requested agent count" else "Existing tmux activity does not block planning" end);
      [];
      ["ntm --robot-status", "acfs swarm status --json"]
    )
  ] as $checks
| (if any($checks[]; .status == "fail") then "fail" elif any($checks[]; .status == "warn") then "warn" else "pass" end) as $plan_status
| (if $plan_status == "fail" then 2 elif $plan_status == "warn" then 1 else 0 end) as $exit_code
# Resolve the admission decision once, before constructing any launch advice.
# A warning can require waiting; it does not automatically authorize a command.
# Scale down only when there is a smaller safe recommendation. Reviewable
# warnings retain their status and need explicit acceptance at launch, but
# cannot permanently block a request that already fits every capacity limit.
| (if ($plan_status == "fail" or ($host_evidence_known | not) or $host_pressure_high or $stale_work_count > 0 or $recommended_agents < 1) then "wait"
   elif $requested_agents > $recommended_agents then "scale_down"
   else "proceed" end) as $quiesce_recommendation
| (if $plan_status == "fail" then "block"
   elif $quiesce_recommendation == "wait" or $requested_agents > $recommended_agents then "defer_or_reduce"
   elif $plan_status == "warn" then "launch_with_review"
   else "launch" end) as $recommendation
| (if $quiesce_recommendation == "wait" then null else $recommended_agents end) as $launch_agents
| (if ($launch_agents // 0) > 0 then agent_mix($launch_agents; $profile) else null end) as $mix
| ([$checks[] | select(.status != "pass") | .summary] | unique) as $warnings
| (if ($warnings | length) > 0 then $warnings
   else ["No load-shedding pressure detected"] end) as $quiesce_reasons
| {
    schema_version: 1,
    generated_at: (now | todateiso8601),
    status: $plan_status,
    exit_code: $exit_code,
    requested_agents: $requested_agents,
    recommended_agents: $launch_agents,
    safe_agents: (if $safe_agents > 0 then $safe_agents else null end),
    workload: $workload,
    profile: $profile,
    recommendation: $recommendation,
    recommended_action:
      (if $plan_status == "fail" then "Do not launch; resolve hard blockers first."
       elif $quiesce_recommendation == "wait" then "Wait before launching new agents; resolve pressure or stale telemetry/work first."
       elif $requested_agents > $recommended_agents then "Reduce to " + ($recommended_agents | tostring) + " agents or wait for pressure to clear."
       elif $plan_status == "warn" then "Launch only after reviewing warnings."
       else "Launch is reasonable." end),
    quiesce_advisory: {
      recommendation: $quiesce_recommendation,
      action:
        (if $quiesce_recommendation == "wait" then "Wait before launching new agents; inspect the listed pressure or stale-work reasons."
         elif $quiesce_recommendation == "scale_down" then "Scale down to " + ($recommended_agents | tostring) + " agents or wait for pressure to clear."
         elif $plan_status == "warn" then "The requested launch size fits capacity; review the listed warnings before proceeding."
         else "Proceed with the requested launch size." end),
      recommended_agents:
        (if $quiesce_recommendation == "proceed" then $requested_agents
         elif $quiesce_recommendation == "scale_down" and $recommended_agents > 0 then $recommended_agents
         else null end),
      reasons: $quiesce_reasons,
      does_not: ["kill sessions", "delete files", "release reservations", "mutate Beads"]
    },
    inputs: {
      swarm_status_file: (if $status_file == "" then null else $status_file end),
      capacity_file: (if $capacity_file == "" then null else $capacity_file end),
      assessment_scope: (if $capacity_file != "" then "snapshot_replay"
                         elif $status_file != "" then "mixed_snapshot_and_live" else "live_probes" end),
      replay_only: ($capacity_file != ""),
      agent_selection: $selection,
      snapshot_freshness_verified: false,
      capacity_profile: (($requested_agents | tostring) + "-agents"),
      capacity_workload: $workload
    },
    summary: {
      failed: ([$checks[] | select(.status == "fail")] | length),
      warnings: ([$checks[] | select(.status == "warn")] | length),
      passed: ([$checks[] | select(.status == "pass")] | length),
      beads_ready: ($beads.ready_count // null),
      beads_in_progress: ($beads.in_progress_count // null),
      tmux_sessions: ($ntm.tmux_session_count // null),
      rch_queue_depth: ($rch.queue_depth // null),
      rch_slots_available: ($rch.slots_available // null)
    },
    checks: $checks,
    launch_profile: {
      recommended: ($plan_status != "fail" and ($launch_agents // 0) > 0),
      not_executed: true,
      agent_count: $launch_agents,
      label: (if ($launch_agents // 0) > 0 then "swarm-" + ($launch_agents | tostring) else null end),
      mix: $mix,
      command:
        (if ($launch_agents // 0) > 0 then
          "ntm spawn myproject --label swarm-" + ($launch_agents | tostring)
          + " --cc=" + ($mix.cc | tostring)
          + " --cod=" + ($mix.cod | tostring)
          + " --agy=" + ($mix.agy | tostring)
          + " --assign --stagger-mode=smart"
        else null end)
    },
    rch_policy: {
      cpu_heavy_commands_require_rch: true,
      required_prefix: "rch exec --",
      examples: ["rch exec -- cargo test", "rch exec -- cargo clippy"],
      forbidden_local_examples: ["cargo test", "cargo build --release"]
    },
    safety: {
      read_only: true,
      launches_agents: false,
      mutates_beads: false,
      sends_agent_mail: false,
      force_releases_reservations: false,
      runs_builds: false
    },
    warnings: $warnings,
    next_commands: ([$checks[] | select(.status != "pass") | .commands[]] | unique),
    examples: [10, 25, 50] | map(example_plan(.; $safe_agents; $recommended_agents; ($plan_status == "warn"); ($plan_status == "fail"); ($quiesce_recommendation == "wait")))
  }
JQ
}

swarm_plan_jq_error_report() {
    local message="$1"
    local jq_bin="$2"
    local check_id="${3:-planner_input}"

    "$jq_bin" -n \
        --arg generated_at "$(date -Iseconds)" \
        --arg message "$message" \
        --arg check_id "$check_id" \
        '(if $check_id == "agent_selection" then ["acfs agent-readiness --json", "acfs doctor --json"]
          else ["acfs swarm status --json", "acfs capacity --json --recommend-ntm"] end) as $commands | {
            schema_version: 1,
            generated_at: $generated_at,
            status: "fail",
            exit_code: 2,
            requested_agents: null,
            recommended_agents: null,
            safe_agents: null,
            workload: null,
            profile: null,
            recommendation: "block",
            recommended_action: $message,
            checks: [
                {
                    id: $check_id,
                    status: "fail",
                    summary: $message,
                    details: [],
                    commands: $commands
                }
            ],
            launch_profile: {recommended: false, not_executed: true, agent_count: null, label: null, mix: null, command: null},
            quiesce_advisory: {
                recommendation: "wait",
                action: $message,
                recommended_agents: null,
                reasons: [$message],
                does_not: ["kill sessions", "delete files", "release reservations", "mutate Beads"]
            },
            warnings: [$message],
            next_commands: $commands,
            examples: []
        }'
}

swarm_plan_build_report() {
    local jq_bin=""
    local status_json=""
    local capacity_json=""
    local report=""
    local selection_json=null message=""

    jq_bin="$(swarm_plan_binary_path jq 2>/dev/null || true)"
    if [[ -z "$jq_bin" ]]; then
        printf '{"schema_version":1,"status":"fail","exit_code":2,"recommendation":"block","recommended_action":"jq is required for swarm plan JSON evaluation","checks":[{"id":"jq","status":"fail","summary":"jq is required for swarm plan JSON evaluation","details":[],"commands":["sudo apt-get -o DPkg::Lock::Timeout=120 install -y jq"]}],"launch_profile":{"recommended":false,"not_executed":true,"agent_count":null,"label":null,"mix":null,"command":null},"warnings":["jq is required for swarm plan JSON evaluation"],"next_commands":["sudo apt-get -o DPkg::Lock::Timeout=120 install -y jq"],"examples":[]}\n'
        return 0
    fi

    # Paired replay must not depend on the reviewing machine's local policy.
    if [[ -z "$SWARM_PLAN_CAPACITY_FILE" ]]; then
        selection_json="$(swarm_plan_collect_selection "$jq_bin" 2>/dev/null)" || {
            case $? in
                3) message="NTM is outside the saved module selection" ;;
                4) message="No native swarm provider is selected. Select Claude, Codex or Antigravity." ;;
                *) message="Cannot validate the saved ACFS mode, module selection or target account" ;;
            esac
            swarm_plan_jq_error_report "$message" "$jq_bin" agent_selection
            return 0
        }
    fi

    status_json="$(swarm_plan_collect_bounded_json swarm_plan_collect_status_json)" || {
        swarm_plan_jq_error_report "swarm status JSON is unavailable" "$jq_bin"
        return 0
    }

    capacity_json="$(swarm_plan_collect_bounded_json swarm_plan_collect_capacity_json)" || {
        swarm_plan_jq_error_report "capacity JSON is unavailable" "$jq_bin"
        return 0
    }

    status_json="${status_json%.}"
    capacity_json="${capacity_json%.}"

    if ! swarm_plan_validate_snapshot "$jq_bin" status "$status_json"; then
        swarm_plan_jq_error_report "swarm status JSON is malformed, ambiguous, unsupported or exceeds input limits" "$jq_bin"
        return 0
    fi

    if ! swarm_plan_validate_snapshot "$jq_bin" capacity "$capacity_json"; then
        swarm_plan_jq_error_report "capacity JSON is malformed, ambiguous, unsupported or does not match the requested count/workload" "$jq_bin"
        return 0
    fi

    # Pass snapshots on stdin, not argv: even valid reports can exceed the OS
    # per-argument limit. Capture before printing so failures cannot leak partial JSON.
    if ! report="$(printf '%s\n%s\n' "$status_json" "$capacity_json" | "$jq_bin" -s \
        --argjson requested_agents "$SWARM_PLAN_AGENTS" \
        --argjson selection "$selection_json" \
        --arg profile "$SWARM_PLAN_PROFILE" \
        --arg workload "$SWARM_PLAN_WORKLOAD" \
        --arg status_file "$SWARM_PLAN_STATUS_FILE" \
        --arg capacity_file "$SWARM_PLAN_CAPACITY_FILE" \
        '.[0] as $status | .[1] as $capacity | '"$(swarm_plan_jq_filter)" 2>/dev/null)"; then
        swarm_plan_jq_error_report "Unable to evaluate swarm admission from these snapshots" "$jq_bin"
        return 0
    fi
    printf '%s\n' "$report"
}

swarm_plan_emit_human() {
    local report="$1"
    local jq_bin="$2"
    local launch_command=""

    echo "ACFS Swarm Plan"
    if [[ -n "$SWARM_PLAN_CAPACITY_FILE" ]]; then
        echo "Assessment: saved snapshot replay (no probes run; freshness and host identity are not verified)"
    elif [[ -n "$SWARM_PLAN_STATUS_FILE" ]]; then
        echo "Assessment: saved status with live capacity (verify both describe the same host and time)"
    fi
    echo "Status: $("${jq_bin}" -r '.status' <<<"$report")"
    echo "Requested: $("${jq_bin}" -r '.requested_agents // "unknown"' <<<"$report") agents"
    echo "Recommended: $("${jq_bin}" -r '.recommended_agents // "none"' <<<"$report") agents"
    echo "Safe max: $("${jq_bin}" -r '.safe_agents // "none"' <<<"$report") agents"
    echo "Workload: $("${jq_bin}" -r '.workload // "unknown"' <<<"$report")"
    echo "Profile: $("${jq_bin}" -r '.profile // "unknown"' <<<"$report")"
    "${jq_bin}" -r '.inputs.agent_selection | select(.scope == "scoped") |
        "Selected providers (\(.mode) mode): \(.providers | join(", "))"' <<<"$report"
    echo "Recommendation: $("${jq_bin}" -r '.recommendation' <<<"$report")"
    echo "Action: $("${jq_bin}" -r '.recommended_action' <<<"$report")"
    echo "Quiesce: $("${jq_bin}" -r '.quiesce_advisory.recommendation // "wait"' <<<"$report") - $("${jq_bin}" -r '.quiesce_advisory.action // "Inspect status before launching."' <<<"$report")"

    launch_command="$("${jq_bin}" -r '.launch_profile.command // ""' <<<"$report")"
    if [[ -n "$launch_command" ]]; then
        echo ""
        echo "Launch command (not executed):"
        echo "  $launch_command"
    fi

    if [[ "$("${jq_bin}" -r '.warnings | length' <<<"$report")" != "0" ]]; then
        echo ""
        echo "Warnings:"
        "${jq_bin}" -r '.warnings[] | "  - " + .' <<<"$report"
    fi

    if [[ "$("${jq_bin}" -r '.next_commands | length' <<<"$report")" != "0" ]]; then
        echo ""
        echo "Next commands:"
        "${jq_bin}" -r '.next_commands[] | "  " + .' <<<"$report"
    fi
}

swarm_plan_main() {
    local parse_status=0
    local report=""
    local jq_bin=""
    local exit_code=2

    set +e
    swarm_plan_parse_args "$@"
    parse_status=$?
    set -e

    if [[ $parse_status -eq 100 ]]; then
        return 0
    elif [[ $parse_status -ne 0 ]]; then
        return "$parse_status"
    fi

    report="$(swarm_plan_build_report)"
    jq_bin="$(swarm_plan_binary_path jq 2>/dev/null || true)"
    if [[ -z "$jq_bin" ]]; then
        printf '%s\n' "$report"
        return 2
    fi

    exit_code="$("$jq_bin" -r '.exit_code // 2' <<<"$report" 2>/dev/null || echo 2)"

    if [[ "$SWARM_PLAN_JSON" == true ]]; then
        printf '%s\n' "$report"
    else
        swarm_plan_emit_human "$report" "$jq_bin"
    fi

    return "$exit_code"
}

swarm_plan_main "$@"
