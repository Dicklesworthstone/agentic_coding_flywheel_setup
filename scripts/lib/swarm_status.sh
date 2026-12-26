#!/usr/bin/env bash
# ============================================================
# ACFS Swarm Status - local coordination snapshot
#
# Fast, offline collector for dashboards, support bundles, and
# pre-swarm checks. External coordination tools are optional and
# every probe must degrade to structured warnings instead of hangs.
# ============================================================

set -euo pipefail

SWARM_STATUS_JSON=false
SWARM_STATUS_NTM_ONLY=false
SWARM_STATUS_TIMEOUT="${ACFS_SWARM_STATUS_TIMEOUT:-3}"
SWARM_STATUS_GENERATED_AT="$(date -Iseconds 2>/dev/null || date)"
SWARM_STATUS_OVERALL="pass"
SWARM_STATUS_WARNINGS=()

HOST_STATUS="pass"
HOST_WARNINGS=()
HOST_DURATION_MS=0
HOST_CPU_COUNT=0
HOST_LOAD_1M="null"
HOST_MEM_TOTAL_KB=0
HOST_MEM_AVAILABLE_KB=0
HOST_SWAP_TOTAL_KB="null"
HOST_SWAP_FREE_KB="null"
HOST_MEMORY_PSI_SOME_AVG60="null"
HOST_MEMORY_PSI_FULL_AVG60="null"
HOST_DISK_AVAILABLE_KB=0

NTM_STATUS="warn"
NTM_WARNINGS=()
NTM_DURATION_MS=0
NTM_AVAILABLE=false
NTM_ROBOT_STATUS_OK=false
NTM_TMUX_AVAILABLE=false
NTM_TMUX_QUERY_OK=false
NTM_TMUX_SESSION_COUNT="null"
NTM_TMUX_WINDOW_COUNT="null"

AGENT_MAIL_STATUS="warn"
AGENT_MAIL_WARNINGS=()
AGENT_MAIL_DURATION_MS=0
AGENT_MAIL_AVAILABLE=false
AGENT_MAIL_HEALTHY="null"
AGENT_MAIL_RESERVATIONS_JSON="null"

BEADS_STATUS="warn"
BEADS_WARNINGS=()
BEADS_DURATION_MS=0
BEADS_AVAILABLE=false
BEADS_READY_COUNT="null"
BEADS_IN_PROGRESS_COUNT="null"
BEADS_STALE_IN_PROGRESS_COUNT="null"
BEADS_OPEN_COUNT="null"
BEADS_IN_PROGRESS_ITEMS_JSON="[]"

BV_STATUS="warn"
BV_WARNINGS=()
BV_DURATION_MS=0
BV_AVAILABLE=false
BV_ROBOT_OK=false

RCH_STATUS="warn"
RCH_WARNINGS=()
RCH_DURATION_MS=0
RCH_AVAILABLE=false
RCH_STATUS_JSON_OK=false
RCH_QUEUE_JSON_OK=false
RCH_QUEUE_DEPTH="null"
RCH_ACTIVE_BUILD_COUNT="null"
RCH_WORKERS_TOTAL="null"
RCH_WORKERS_HEALTHY="null"
RCH_WORKERS_BUSY="null"
RCH_WORKERS_OFFLINE="null"
RCH_SLOTS_TOTAL="null"
RCH_SLOTS_AVAILABLE="null"
RCH_PRESSURE_WARNING_COUNT="null"
RCH_STALE_WORKER_COUNT="null"

swarm_status_usage() {
    cat <<'EOF'
Usage: acfs swarm status [OPTIONS]

Options:
  --json       Emit machine-readable JSON
  --ntm-only   Query only NTM/tmux; skip host, Beads, mail, BV and RCH probes
  --help, -h   Show this help

Environment:
  ACFS_SWARM_STATUS_TIMEOUT=SECONDS  Per-tool timeout (default: 3)
EOF
}

swarm_status_parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --json)
                SWARM_STATUS_JSON=true
                shift
                ;;
            --ntm-only)
                SWARM_STATUS_NTM_ONLY=true
                SWARM_STATUS_JSON=true
                shift
                ;;
            --help|-h)
                swarm_status_usage
                exit 0
                ;;
            *)
                echo "Error: unknown option: $1" >&2
                echo "Run 'acfs swarm status --help' for usage." >&2
                exit 2
                ;;
        esac
    done
}

swarm_status_binary_path() {
    local name="${1:-}"
    local path_value=""

    [[ -n "$name" ]] || return 1
    case "$name" in
        .|..|*/*) return 1 ;;
    esac

    # Ubuntu 26.04 ships a uutils timeout that leaves descendants running.
    if [[ "$name" == timeout && -x /usr/bin/gnutimeout ]]; then
        printf '%s\n' /usr/bin/gnutimeout
        return 0
    fi

    path_value="$(command -v "$name" 2>/dev/null || true)"
    [[ -n "$path_value" && -x "$path_value" ]] || return 1
    if [[ "$name" == timeout && "$(LC_ALL=C "$path_value" --version 2>/dev/null)" != 'timeout (GNU coreutils) '* ]]; then
        return 1
    fi
    printf '%s\n' "$path_value"
}

# Not date +%s%3N: Ubuntu 26.04's date (uutils 0.10.0) drops the leading zeros of
# %3N, so .016 comes out as .160 and time seems to run backwards.
swarm_status_now_ms() {
    local now="${EPOCHREALTIME/[.,]/}"
    printf '%s\n' "${now%???}"
}

swarm_status_duration_ms() {
    local start_ms="$1"
    local end_ms=""
    end_ms="$(swarm_status_now_ms)"
    printf '%s\n' "$((end_ms - start_ms))"
}

swarm_status_run_with_timeout() {
    local timeout_secs="$1"
    shift

    # A zero duration disables GNU timeout. Invalid or unavailable bounds must
    # produce the caller's structured warning without executing the probe.
    [[ "$timeout_secs" =~ ^[0-9]+([.][0-9]+)?$ && -n "${timeout_secs//[.0]/}" ]] || return 2
    local timeout_bin="" sleep_bin=""
    timeout_bin="$(swarm_status_binary_path timeout 2>/dev/null)" || return 127
    sleep_bin="$(swarm_status_binary_path sleep 2>/dev/null)" || return 127

    # Keep the monitored process alive through escalation even if a wrapper
    # exits on TERM while its descendants retain our captured output pipe.
    # Use the calling Bash and disable startup hooks in this guardian only.
    # Callers parse stdout, so a tool's stderr notices must stay out of it.
    "$timeout_bin" --kill-after=1 -- "$timeout_secs" "$BASH" --noprofile --norc -p -c '
        set +e
        set +m
        guardian_sleep=$1
        shift
        trap '\''trap "" HUP INT QUIT TERM; while :; do "$guardian_sleep" 1; done'\'' HUP INT QUIT TERM
        "$@" &
        probe_pid=$!
        probe_status=0
        wait "$probe_pid" || probe_status=$?
        exit "$probe_status"
    ' _ "$sleep_bin" "$@" </dev/null 2>/dev/null
}

swarm_status_json_array() {
    local jq_bin="$1"
    shift

    if [[ $# -eq 0 ]]; then
        printf '[]\n'
        return 0
    fi

    printf '%s\n' "$@" | "$jq_bin" -R . | "$jq_bin" -s .
}

swarm_status_json_number() {
    local value="${1:-}"
    if [[ "$value" =~ ^[0-9]+$ ]]; then
        printf '%s\n' "$value"
    else
        printf 'null\n'
    fi
}

swarm_status_count_json_items() {
    local json="$1"
    local jq_bin="$2"
    local count=""

    # Unreadable output is unknown, not an empty queue.
    count="$(printf '%s' "$json" | "$jq_bin" -r 'if type == "array" then length else (.total // (.issues | length) // 0) end' 2>/dev/null || true)"
    [[ "$count" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$count"
}

swarm_status_beads_in_progress_items_json() {
    local json="$1"
    local jq_bin="$2"

    printf '%s' "$json" | "$jq_bin" -c '
        def items:
            if type == "array" then .
            elif (.issues | type) == "array" then .issues
            elif (.items | type) == "array" then .items
            else []
            end;
        [
            items[]? | {
                id: (.id // .issue_id // null),
                title: (.title // null),
                assignee: (.assignee // .owner // null),
                created_at: (.created_at // null),
                updated_at: (.updated_at // null)
            }
        ][0:20]
    ' 2>/dev/null || printf '[]\n'
}

# Count in-progress Beads with no update for ACFS_SWARM_STALE_HOURS. The launch
# planner reads this count and waits when it is above zero. Same default and
# timestamp rules as swarm doctor.
swarm_status_stale_beads_count() {
    local json="$1"
    local jq_bin="$2"
    local stale_hours="${ACFS_SWARM_STALE_HOURS:-12}"

    [[ "$stale_hours" =~ ^[1-9][0-9]{0,5}$ ]] || stale_hours=12
    printf '%s' "$json" | "$jq_bin" --argjson stale_seconds "$((stale_hours * 3600))" '
        def items:
            if type == "array" then .
            elif (.issues | type) == "array" then .issues
            elif (.items | type) == "array" then .items
            else []
            end;
        def ts_epoch:
            if type == "string" and length > 0 then
                (try (sub("\\.[0-9]+Z$"; "Z") | sub("\\+00:00$"; "Z") | fromdateiso8601) catch null)
            else null end;
        [
            items[]?
            | ((.updated_at // .created_at) | ts_epoch) as $activity
            | select($activity != null and (now - $activity) >= $stale_seconds)
        ] | length
    ' 2>/dev/null || printf 'null\n'
}

swarm_status_parse_rch_status_metrics() {
    local json="$1"
    local jq_bin="$2"
    local metrics=""

    metrics="$(printf '%s' "$json" | "$jq_bin" -r '
        def root: if type == "object" and (.data | type) == "object" then .data else . end;
        def daemon:
            (root.daemon // {}) as $d
            | if ($d.daemon | type) == "object" then $d.daemon else $d end;
        def workers: (root.workers // root.daemon.workers // []);
        def active_builds: (root.active_builds // root.daemon.active_builds // []);
        def queued_builds: (root.queued_builds // root.daemon.queued_builds // []);
        def num($v):
            if ($v | type) == "number" then $v
            elif (($v | type) == "string" and ($v | test("^[0-9]+([.][0-9]+)?$"))) then ($v | tonumber)
            else 0 end;
        def n($v):
            if ($v | type) == "number" then ($v | floor | tostring)
            elif (($v | type) == "string" and ($v | test("^[0-9]+$"))) then $v
            else "null" end;
        root as $r
        | daemon as $d
        | [
            n($d.workers_total // $r.workers_total // (workers | length)),
            n($d.workers_healthy // $r.workers_healthy // ([workers[]? | select((.status // "") == "healthy")] | length)),
            n($r.workers_busy // ([workers[]? | select(num(.used_slots // 0) > 0)] | length)),
            n($r.workers_offline // ([workers[]? | select((.status // "") | IN("offline", "disabled", "unhealthy", "failed"))] | length)),
            n($d.slots_total // $r.slots_total),
            n($d.slots_available // $r.slots_available),
            n($r.queue_depth // $r.queue.active // (queued_builds | length)),
            n($r.active_build_count // (active_builds | length)),
            n([workers[]? | select((.pressure_state // "healthy") != "healthy")] | length),
            n([workers[]? | select((.pressure_telemetry_fresh == false) or ((.pressure_state // "") | IN("telemetry_gap", "stale")))] | length)
          ] | @tsv
    ' 2>/dev/null || true)"

    [[ -n "$metrics" ]] || return 1
    IFS=$'\t' read -r \
        RCH_WORKERS_TOTAL \
        RCH_WORKERS_HEALTHY \
        RCH_WORKERS_BUSY \
        RCH_WORKERS_OFFLINE \
        RCH_SLOTS_TOTAL \
        RCH_SLOTS_AVAILABLE \
        RCH_QUEUE_DEPTH \
        RCH_ACTIVE_BUILD_COUNT \
        RCH_PRESSURE_WARNING_COUNT \
        RCH_STALE_WORKER_COUNT <<< "$metrics"
}

swarm_status_parse_rch_queue_metrics() {
    local json="$1"
    local jq_bin="$2"
    local metrics=""
    local queue_depth active_count slots_total slots_available workers_total workers_healthy workers_busy workers_offline

    metrics="$(printf '%s' "$json" | "$jq_bin" -r '
        def root: if type == "object" and (.data | type) == "object" then .data else . end;
        def active_builds: (root.active_builds // []);
        def queued_builds: (root.queued_builds // []);
        def n($v):
            if ($v | type) == "number" then ($v | floor | tostring)
            elif (($v | type) == "string" and ($v | test("^[0-9]+$"))) then $v
            else "null" end;
        root as $r
        | [
            n($r.queue_depth // (queued_builds | length)),
            n($r.active_build_count // (active_builds | length)),
            n($r.slots_total),
            n($r.slots_available),
            n($r.workers_total),
            n($r.workers_healthy // $r.workers_available),
            n($r.workers_busy),
            n($r.workers_offline)
          ] | @tsv
    ' 2>/dev/null || true)"

    [[ -n "$metrics" ]] || return 1
    IFS=$'\t' read -r queue_depth active_count slots_total slots_available workers_total workers_healthy workers_busy workers_offline <<< "$metrics"

    [[ "$queue_depth" =~ ^[0-9]+$ ]] && RCH_QUEUE_DEPTH="$queue_depth"
    [[ "$active_count" =~ ^[0-9]+$ ]] && RCH_ACTIVE_BUILD_COUNT="$active_count"
    [[ "$slots_total" =~ ^[0-9]+$ ]] && RCH_SLOTS_TOTAL="$slots_total"
    [[ "$slots_available" =~ ^[0-9]+$ ]] && RCH_SLOTS_AVAILABLE="$slots_available"
    [[ "$workers_total" =~ ^[0-9]+$ ]] && RCH_WORKERS_TOTAL="$workers_total"
    [[ "$workers_healthy" =~ ^[0-9]+$ ]] && RCH_WORKERS_HEALTHY="$workers_healthy"
    [[ "$workers_busy" =~ ^[0-9]+$ ]] && RCH_WORKERS_BUSY="$workers_busy"
    [[ "$workers_offline" =~ ^[0-9]+$ ]] && RCH_WORKERS_OFFLINE="$workers_offline"
}

# Parse a complete, bounded observation. Unknown data must not become zero:
# 0/0 swap means no configured swap, while a positive total with zero free
# means exhausted swap. Stay within the integer precision shared by JSON users.
swarm_status_parse_swap_info() {
    LC_ALL=C awk '
        {
            bytes += length($0) + 1
            if (bytes > 65536) { bad = 1; exit }
        }
        $1 == "SwapTotal:" || $1 == "SwapFree:" {
            if (++seen[$1] != 1 || NF != 3 || $3 != "kB" ||
                $2 !~ /^[0-9]+$/ || length($2) > 16 ||
                ($2 + 0) > 9007199254740991) {
                bad = 1
                exit
            }
            value[$1] = $2 + 0
        }
        END {
            if (bad || seen["SwapTotal:"] != 1 || seen["SwapFree:"] != 1 ||
                value["SwapFree:"] > value["SwapTotal:"]) exit 1
            printf "%.0f\t%.0f\n", value["SwapTotal:"], value["SwapFree:"]
        }
    '
}

swarm_status_parse_memory_psi() {
    LC_ALL=C awk '
        function percentage(value, parts, count) {
            count = split(value, parts, ".")
            return value ~ /^[0-9]+([.][0-9]+)?$/ &&
                length(parts[1]) <= 3 &&
                (count == 1 || length(parts[2]) <= 6) && (value + 0) <= 100
        }
        {
            bytes += length($0) + 1
            if (bytes > 4096) { bad = 1; exit }
            if (NF == 0) next
            if (($1 != "some" && $1 != "full") || ++seen[$1] != 1 || NF != 5) {
                bad = 1
                exit
            }
            kind = $1
            for (i = 2; i <= NF; i++) {
                if (split($i, pair, "=") != 2 || ++fields[kind, pair[1]] != 1) {
                    bad = 1
                    exit
                }
                if (pair[1] == "avg10" || pair[1] == "avg60" || pair[1] == "avg300") {
                    if (!percentage(pair[2])) { bad = 1; exit }
                    if (pair[1] == "avg60") value[kind] = pair[2] + 0
                } else if (pair[1] != "total" || pair[2] !~ /^[0-9]+$/ || length(pair[2]) > 20) {
                    bad = 1
                    exit
                }
            }
        }
        END {
            if (bad || seen["some"] != 1 || seen["full"] != 1 ||
                fields["some", "avg60"] != 1 || fields["full", "avg60"] != 1 ||
                value["full"] > value["some"]) exit 1
            printf "%.6f\t%.6f\n", value["some"], value["full"]
        }
    '
}

swarm_status_read_swap_info() {
    head -c 65537 /proc/meminfo 2>/dev/null | swarm_status_parse_swap_info
}

swarm_status_read_memory_psi() {
    head -c 4097 /proc/pressure/memory 2>/dev/null | swarm_status_parse_memory_psi
}

swarm_status_collect_memory_pressure() {
    local observation=""
    HOST_SWAP_TOTAL_KB="null"
    HOST_SWAP_FREE_KB="null"
    HOST_MEMORY_PSI_SOME_AVG60="null"
    HOST_MEMORY_PSI_FULL_AVG60="null"

    if observation="$(swarm_status_read_swap_info)"; then
        IFS=$'\t' read -r HOST_SWAP_TOTAL_KB HOST_SWAP_FREE_KB <<< "$observation"
    else
        HOST_WARNINGS+=("Swap headroom is unknown: /proc/meminfo is unreadable, incomplete, or invalid")
    fi
    if observation="$(swarm_status_read_memory_psi)"; then
        IFS=$'\t' read -r HOST_MEMORY_PSI_SOME_AVG60 HOST_MEMORY_PSI_FULL_AVG60 <<< "$observation"
    else
        HOST_WARNINGS+=("Memory PSI is unknown: /proc/pressure/memory is unreadable, incomplete, or invalid")
    fi
}

swarm_status_collect_host() {
    local start_ms=""
    start_ms="$(swarm_status_now_ms)"

    HOST_CPU_COUNT="$(nproc 2>/dev/null || echo 0)"
    [[ "$HOST_CPU_COUNT" =~ ^[0-9]+$ ]] || HOST_CPU_COUNT=0

    if [[ -r /proc/loadavg ]]; then
        HOST_LOAD_1M="$(awk '{print $1}' /proc/loadavg 2>/dev/null || echo null)"
        [[ "$HOST_LOAD_1M" =~ ^[0-9]+([.][0-9]+)?$ ]] || HOST_LOAD_1M="null"
    else
        HOST_WARNINGS+=("/proc/loadavg is not readable")
    fi

    if [[ -r /proc/meminfo ]]; then
        HOST_MEM_TOTAL_KB="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
        HOST_MEM_AVAILABLE_KB="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
    else
        HOST_WARNINGS+=("/proc/meminfo is not readable")
    fi
    [[ "$HOST_MEM_TOTAL_KB" =~ ^[0-9]+$ ]] || HOST_MEM_TOTAL_KB=0
    [[ "$HOST_MEM_AVAILABLE_KB" =~ ^[0-9]+$ ]] || HOST_MEM_AVAILABLE_KB=0
    swarm_status_collect_memory_pressure

    HOST_DISK_AVAILABLE_KB="$(df -k "${HOME:-/}" 2>/dev/null | awk 'NR==2 {print $4}' || echo 0)"
    [[ "$HOST_DISK_AVAILABLE_KB" =~ ^[0-9]+$ ]] || HOST_DISK_AVAILABLE_KB=0

    if [[ ${#HOST_WARNINGS[@]} -gt 0 ]]; then
        HOST_STATUS="warn"
    fi
    HOST_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
}

swarm_status_collect_ntm() {
    local start_ms=""
    start_ms="$(swarm_status_now_ms)"

    local ntm_bin=""
    local tmux_bin=""
    local output=""
    local exit_status=0

    ntm_bin="$(swarm_status_binary_path ntm 2>/dev/null || true)"
    if [[ -n "$ntm_bin" ]]; then
        NTM_AVAILABLE=true
        output="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$ntm_bin" --robot-status)" || exit_status=$?
        if [[ $exit_status -eq 0 && -n "$output" ]]; then
            NTM_ROBOT_STATUS_OK=true
        else
            NTM_WARNINGS+=("ntm --robot-status failed or timed out")
        fi
    else
        NTM_WARNINGS+=("ntm not found in PATH")
    fi

    tmux_bin="$(swarm_status_binary_path tmux 2>/dev/null || true)"
    if [[ -n "$tmux_bin" ]]; then
        NTM_TMUX_AVAILABLE=true
        exit_status=0
        output="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$tmux_bin" list-sessions -F '#S	#{session_windows}')" || exit_status=$?
        if [[ $exit_status -eq 0 && -n "$output" ]]; then
            NTM_TMUX_QUERY_OK=true
            NTM_TMUX_SESSION_COUNT="$(printf '%s\n' "$output" | sed '/^[[:space:]]*$/d' | wc -l | tr -d ' ')"
            NTM_TMUX_WINDOW_COUNT="$(printf '%s\n' "$output" | awk -F '\t' '{sum += $2} END {print sum + 0}')"
        else
            NTM_TMUX_SESSION_COUNT=0
            NTM_TMUX_WINDOW_COUNT=0
            NTM_WARNINGS+=("tmux has no listable sessions or timed out")
        fi
    else
        NTM_WARNINGS+=("tmux not found in PATH")
    fi

    if [[ "$NTM_AVAILABLE" == true && "$NTM_ROBOT_STATUS_OK" == true ]]; then
        NTM_STATUS="pass"
    elif [[ "$NTM_TMUX_AVAILABLE" == true ]]; then
        NTM_STATUS="warn"
    fi
    NTM_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
}

# Print this project's active file reservations on one line, in the fields that
# swarm doctor reads. Returns 1 when they are unknown, and 3 when they are known
# but not how recently their holders were active.
swarm_status_agent_mail_reservations() {
    local am_bin="$1"
    local jq_bin="$2"
    local output=""
    local reservations=""
    local project=""
    local agents=""

    # am says on stderr that a project is not registered. Nobody can hold files
    # there, so that is an empty list. Print stderr only when am fails, so its
    # notices never mix with the JSON.
    if ! output="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$BASH" --noprofile --norc -p -c '
        { errors="$("$@" 2>&1 >&3 3>&-)"; } 3>&1 || {
            status=$?
            printf "%s\n" "$errors"
            exit "$status"
        }
    ' _ "$am_bin" robot reservations --json --all)"; then
        [[ "${output,,}" == *"project not found"* ]] || return 1
        printf '[]\n'
        return 0
    fi

    # stale_risk means am read a different mailbox than the running server uses.
    reservations="$(printf '%s' "$output" | "$jq_bin" -c '
        select(.reservation_read_attestation.state != "stale_risk")
        | .all_active | arrays
        | map({path_pattern: .path, agent_name: .agent, exclusive, granted_ts, expires_ts, last_activity_ts: null})
    ' 2>/dev/null)" || return 1
    [[ -n "$reservations" ]] || return 1
    if [[ "$reservations" == "[]" ]]; then
        printf '[]\n'
        return 0
    fi

    # A renewed lease keeps its first granted_ts, so an old grant can belong to
    # a busy agent. Only the holder's own last_active_ts shows activity.
    project="$(printf '%s' "$output" | "$jq_bin" -r '._meta.project // empty' 2>/dev/null || true)"
    if agents="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$am_bin" agents list --json ${project:+--project "$project"})" &&
        agents="$(printf '%s\n%s\n' "$reservations" "$agents" | "$jq_bin" -cs '
            (.[1] | map({(.name): .last_active_ts}) | add // {}) as $last_active
            | .[0] | map(.last_activity_ts = $last_active[.agent_name // ""])
        ' 2>/dev/null)"; then
        printf '%s\n' "$agents"
        return 0
    fi
    printf '%s\n' "$reservations"
    return 3
}

swarm_status_collect_agent_mail() {
    local start_ms=""
    start_ms="$(swarm_status_now_ms)"

    local am_bin=""
    local candidate=""
    local output=""
    local exit_status=0
    local jq_bin=""
    local reservations_fd=""
    local reservations_pid=""
    local reservations_status=0

    for candidate in am mcp-agent-mail agent-mail mcp_agent_mail; do
        am_bin="$(swarm_status_binary_path "$candidate" 2>/dev/null || true)"
        [[ -n "$am_bin" ]] && break
    done

    if [[ -z "$am_bin" ]]; then
        AGENT_MAIL_WARNINGS+=("Agent Mail CLI not found in PATH")
        AGENT_MAIL_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
        return 0
    fi

    AGENT_MAIL_AVAILABLE=true
    jq_bin="$(swarm_status_binary_path jq 2>/dev/null || true)"
    if [[ -n "$jq_bin" ]]; then
        # Read reservations beside the doctor check instead of after it, so
        # they add little or no wait.
        exec {reservations_fd}< <(swarm_status_agent_mail_reservations "$am_bin" "$jq_bin")
        reservations_pid=$!
    fi
    output="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$am_bin" doctor check --json)" || exit_status=$?
    if [[ $exit_status -eq 0 && -n "$output" ]]; then
        if [[ -n "$jq_bin" ]]; then
            # Not `.healthy // .ok`: jq's // skips false, which hid a failing report.
            AGENT_MAIL_HEALTHY="$(printf '%s' "$output" | "$jq_bin" -r '[.healthy, .ok] | map(select(type == "boolean")) | first' 2>/dev/null || true)"
            [[ "$AGENT_MAIL_HEALTHY" == true || "$AGENT_MAIL_HEALTHY" == false ]] || AGENT_MAIL_HEALTHY="null"
        fi
        if [[ "$AGENT_MAIL_HEALTHY" == false ]]; then
            AGENT_MAIL_WARNINGS+=("Agent Mail doctor reports an unhealthy mailbox; run: am doctor check")
        else
            AGENT_MAIL_STATUS="pass"
        fi
    else
        AGENT_MAIL_WARNINGS+=("Agent Mail doctor check failed or timed out")
    fi

    if [[ -n "$reservations_pid" ]]; then
        IFS= read -r AGENT_MAIL_RESERVATIONS_JSON <&"$reservations_fd" || true
        exec {reservations_fd}<&-
        wait "$reservations_pid" || reservations_status=$?
        case "$reservations_status" in
            0) ;;
            3) AGENT_MAIL_WARNINGS+=("Agent Mail holder activity could not be read; inactive reservations may be missed") ;;
            *)
                AGENT_MAIL_RESERVATIONS_JSON="null"
                AGENT_MAIL_WARNINGS+=("Agent Mail reservations could not be read; run: am robot reservations --all")
                ;;
        esac
    fi

    AGENT_MAIL_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
}

swarm_status_collect_beads() {
    local start_ms=""
    start_ms="$(swarm_status_now_ms)"

    local br_bin=""
    local jq_bin=""
    local output=""
    local exit_status=0

    br_bin="$(swarm_status_binary_path br 2>/dev/null || true)"
    jq_bin="$(swarm_status_binary_path jq 2>/dev/null || true)"

    if [[ -z "$br_bin" ]]; then
        BEADS_WARNINGS+=("br not found in PATH")
        BEADS_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
        return 0
    fi
    BEADS_AVAILABLE=true

    if [[ -z "$jq_bin" ]]; then
        BEADS_WARNINGS+=("jq not found; cannot parse br JSON")
        BEADS_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
        return 0
    fi

    output="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$br_bin" ready --json)" || exit_status=$?
    if [[ $exit_status -eq 0 ]]; then
        BEADS_READY_COUNT="$(swarm_status_count_json_items "$output" "$jq_bin")" || {
            BEADS_READY_COUNT="null"
            BEADS_WARNINGS+=("br ready --json returned unreadable JSON")
        }
    else
        BEADS_WARNINGS+=("br ready --json failed or timed out")
    fi

    exit_status=0
    output="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$br_bin" list --status in_progress --json)" || exit_status=$?
    if [[ $exit_status -eq 0 ]]; then
        BEADS_IN_PROGRESS_COUNT="$(swarm_status_count_json_items "$output" "$jq_bin")" || {
            BEADS_IN_PROGRESS_COUNT="null"
            BEADS_WARNINGS+=("br list --status in_progress --json returned unreadable JSON")
        }
        BEADS_IN_PROGRESS_ITEMS_JSON="$(swarm_status_beads_in_progress_items_json "$output" "$jq_bin")"
        BEADS_STALE_IN_PROGRESS_COUNT="$(swarm_status_stale_beads_count "$output" "$jq_bin")"
    else
        BEADS_WARNINGS+=("br list --status in_progress --json failed or timed out")
    fi

    exit_status=0
    output="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$br_bin" list --status open --json)" || exit_status=$?
    if [[ $exit_status -eq 0 ]]; then
        BEADS_OPEN_COUNT="$(swarm_status_count_json_items "$output" "$jq_bin")" || {
            BEADS_OPEN_COUNT="null"
            BEADS_WARNINGS+=("br list --status open --json returned unreadable JSON")
        }
    else
        BEADS_WARNINGS+=("br list --status open --json failed or timed out")
    fi

    if [[ ${#BEADS_WARNINGS[@]} -eq 0 ]]; then
        BEADS_STATUS="pass"
    fi
    BEADS_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
}

swarm_status_collect_bv() {
    local start_ms=""
    start_ms="$(swarm_status_now_ms)"

    local bv_bin=""
    local output=""
    local exit_status=0

    bv_bin="$(swarm_status_binary_path bv 2>/dev/null || true)"
    if [[ -z "$bv_bin" ]]; then
        BV_WARNINGS+=("bv not found in PATH")
        BV_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
        return 0
    fi

    BV_AVAILABLE=true
    output="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$bv_bin" --robot-next)" || exit_status=$?
    if [[ $exit_status -eq 0 && -n "$output" ]]; then
        BV_ROBOT_OK=true
        BV_STATUS="pass"
    else
        BV_WARNINGS+=("bv --robot-next failed or timed out")
    fi
    BV_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
}

swarm_status_collect_rch() {
    local start_ms=""
    start_ms="$(swarm_status_now_ms)"

    local rch_bin=""
    local output=""
    local queue_output=""
    local exit_status=0
    local queue_exit_status=0
    local jq_bin=""

    rch_bin="$(swarm_status_binary_path rch 2>/dev/null || true)"
    if [[ -z "$rch_bin" ]]; then
        RCH_WARNINGS+=("rch not found in PATH")
        RCH_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
        return 0
    fi

    RCH_AVAILABLE=true
    output="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$rch_bin" status --json)" || exit_status=$?
    if [[ $exit_status -eq 0 && -n "$output" ]]; then
        jq_bin="$(swarm_status_binary_path jq 2>/dev/null || true)"
        if [[ -z "$jq_bin" ]]; then
            RCH_STATUS_JSON_OK=true
            RCH_WARNINGS+=("jq not found; cannot parse RCH pressure details")
        elif printf '%s' "$output" | "$jq_bin" . >/dev/null 2>&1; then
            RCH_STATUS_JSON_OK=true
            swarm_status_parse_rch_status_metrics "$output" "$jq_bin" || RCH_WARNINGS+=("rch status --json metrics could not be parsed")
        else
            RCH_WARNINGS+=("rch status --json returned invalid JSON")
        fi
    else
        RCH_WARNINGS+=("rch status --json failed or timed out")
    fi

    if [[ "$RCH_STATUS_JSON_OK" == true && -n "$jq_bin" ]]; then
        queue_output="$(swarm_status_run_with_timeout "$SWARM_STATUS_TIMEOUT" "$rch_bin" queue --json)" || queue_exit_status=$?
        if [[ $queue_exit_status -eq 0 && -n "$queue_output" ]]; then
            if printf '%s' "$queue_output" | "$jq_bin" . >/dev/null 2>&1; then
                RCH_QUEUE_JSON_OK=true
                swarm_status_parse_rch_queue_metrics "$queue_output" "$jq_bin" || RCH_WARNINGS+=("rch queue --json metrics could not be parsed")
            else
                RCH_WARNINGS+=("rch queue --json returned invalid JSON")
            fi
        else
            RCH_WARNINGS+=("rch queue --json failed or timed out")
        fi
    fi

    if [[ "$RCH_PRESSURE_WARNING_COUNT" =~ ^[0-9]+$ ]] && (( RCH_PRESSURE_WARNING_COUNT > 0 )); then
        RCH_WARNINGS+=("rch reports $RCH_PRESSURE_WARNING_COUNT worker(s) with elevated pressure")
    fi
    if [[ "$RCH_STALE_WORKER_COUNT" =~ ^[0-9]+$ ]] && (( RCH_STALE_WORKER_COUNT > 0 )); then
        RCH_WARNINGS+=("rch reports $RCH_STALE_WORKER_COUNT worker(s) with stale pressure telemetry")
    fi

    if [[ "$RCH_STATUS_JSON_OK" == true && ${#RCH_WARNINGS[@]} -eq 0 ]]; then
        RCH_STATUS="pass"
    fi
    RCH_DURATION_MS="$(swarm_status_duration_ms "$start_ms")"
}

swarm_status_collect_all() {
    swarm_status_collect_host
    swarm_status_collect_ntm
    swarm_status_collect_agent_mail
    swarm_status_collect_beads
    swarm_status_collect_bv
    swarm_status_collect_rch

    SWARM_STATUS_WARNINGS=("${HOST_WARNINGS[@]}" "${NTM_WARNINGS[@]}" "${AGENT_MAIL_WARNINGS[@]}" "${BEADS_WARNINGS[@]}" "${BV_WARNINGS[@]}" "${RCH_WARNINGS[@]}")

    if [[ "$HOST_STATUS" == "fail" || "$NTM_STATUS" == "fail" || "$AGENT_MAIL_STATUS" == "fail" || "$BEADS_STATUS" == "fail" || "$BV_STATUS" == "fail" || "$RCH_STATUS" == "fail" ]]; then
        SWARM_STATUS_OVERALL="fail"
    elif [[ ${#SWARM_STATUS_WARNINGS[@]} -gt 0 ]]; then
        SWARM_STATUS_OVERALL="warn"
    fi
}

swarm_status_emit_json() {
    local jq_bin=""
    jq_bin="$(swarm_status_binary_path jq 2>/dev/null || true)"

    if [[ -z "$jq_bin" ]]; then
        printf '{"schema_version":1,"generated_at":"%s","status":"warn","warnings":["jq not found; full swarm status JSON unavailable"]}\n' "$SWARM_STATUS_GENERATED_AT"
        return 0
    fi

    local warnings_json host_warnings_json ntm_warnings_json agent_mail_warnings_json beads_warnings_json bv_warnings_json rch_warnings_json
    warnings_json="$(swarm_status_json_array "$jq_bin" "${SWARM_STATUS_WARNINGS[@]}")"
    host_warnings_json="$(swarm_status_json_array "$jq_bin" "${HOST_WARNINGS[@]}")"
    ntm_warnings_json="$(swarm_status_json_array "$jq_bin" "${NTM_WARNINGS[@]}")"
    agent_mail_warnings_json="$(swarm_status_json_array "$jq_bin" "${AGENT_MAIL_WARNINGS[@]}")"
    beads_warnings_json="$(swarm_status_json_array "$jq_bin" "${BEADS_WARNINGS[@]}")"
    bv_warnings_json="$(swarm_status_json_array "$jq_bin" "${BV_WARNINGS[@]}")"
    rch_warnings_json="$(swarm_status_json_array "$jq_bin" "${RCH_WARNINGS[@]}")"

    # Reservations arrive on stdin: a busy project can hold more of them than
    # Linux allows in one command argument.
    printf '%s\n' "$AGENT_MAIL_RESERVATIONS_JSON" | "$jq_bin" \
        --arg generated_at "$SWARM_STATUS_GENERATED_AT" \
        --arg status "$SWARM_STATUS_OVERALL" \
        --argjson warnings "$warnings_json" \
        --arg host_status "$HOST_STATUS" \
        --argjson host_warnings "$host_warnings_json" \
        --argjson host_duration_ms "$(swarm_status_json_number "$HOST_DURATION_MS")" \
        --argjson host_cpu_count "$(swarm_status_json_number "$HOST_CPU_COUNT")" \
        --argjson host_load_1m "$HOST_LOAD_1M" \
        --argjson host_mem_total_kb "$(swarm_status_json_number "$HOST_MEM_TOTAL_KB")" \
        --argjson host_mem_available_kb "$(swarm_status_json_number "$HOST_MEM_AVAILABLE_KB")" \
        --argjson host_swap_total_kb "$HOST_SWAP_TOTAL_KB" \
        --argjson host_swap_free_kb "$HOST_SWAP_FREE_KB" \
        --argjson host_memory_psi_some_avg60 "$HOST_MEMORY_PSI_SOME_AVG60" \
        --argjson host_memory_psi_full_avg60 "$HOST_MEMORY_PSI_FULL_AVG60" \
        --argjson host_disk_available_kb "$(swarm_status_json_number "$HOST_DISK_AVAILABLE_KB")" \
        --arg ntm_status "$NTM_STATUS" \
        --argjson ntm_warnings "$ntm_warnings_json" \
        --argjson ntm_duration_ms "$(swarm_status_json_number "$NTM_DURATION_MS")" \
        --argjson ntm_available "$NTM_AVAILABLE" \
        --argjson ntm_robot_status_ok "$NTM_ROBOT_STATUS_OK" \
        --argjson ntm_tmux_available "$NTM_TMUX_AVAILABLE" \
        --argjson ntm_tmux_query_ok "$NTM_TMUX_QUERY_OK" \
        --argjson ntm_tmux_session_count "$NTM_TMUX_SESSION_COUNT" \
        --argjson ntm_tmux_window_count "$NTM_TMUX_WINDOW_COUNT" \
        --arg agent_mail_status "$AGENT_MAIL_STATUS" \
        --argjson agent_mail_warnings "$agent_mail_warnings_json" \
        --argjson agent_mail_duration_ms "$(swarm_status_json_number "$AGENT_MAIL_DURATION_MS")" \
        --argjson agent_mail_available "$AGENT_MAIL_AVAILABLE" \
        --argjson agent_mail_healthy "$AGENT_MAIL_HEALTHY" \
        --arg beads_status "$BEADS_STATUS" \
        --argjson beads_warnings "$beads_warnings_json" \
        --argjson beads_duration_ms "$(swarm_status_json_number "$BEADS_DURATION_MS")" \
        --argjson beads_available "$BEADS_AVAILABLE" \
        --argjson beads_ready_count "$BEADS_READY_COUNT" \
        --argjson beads_in_progress_count "$BEADS_IN_PROGRESS_COUNT" \
        --argjson beads_stale_in_progress_count "$BEADS_STALE_IN_PROGRESS_COUNT" \
        --argjson beads_open_count "$BEADS_OPEN_COUNT" \
        --argjson beads_in_progress_items "$BEADS_IN_PROGRESS_ITEMS_JSON" \
        --arg bv_status "$BV_STATUS" \
        --argjson bv_warnings "$bv_warnings_json" \
        --argjson bv_duration_ms "$(swarm_status_json_number "$BV_DURATION_MS")" \
        --argjson bv_available "$BV_AVAILABLE" \
        --argjson bv_robot_ok "$BV_ROBOT_OK" \
        --arg rch_status "$RCH_STATUS" \
        --argjson rch_warnings "$rch_warnings_json" \
        --argjson rch_duration_ms "$(swarm_status_json_number "$RCH_DURATION_MS")" \
        --argjson rch_available "$RCH_AVAILABLE" \
        --argjson rch_status_json_ok "$RCH_STATUS_JSON_OK" \
        --argjson rch_queue_json_ok "$RCH_QUEUE_JSON_OK" \
        --argjson rch_queue_depth "$(swarm_status_json_number "$RCH_QUEUE_DEPTH")" \
        --argjson rch_active_build_count "$(swarm_status_json_number "$RCH_ACTIVE_BUILD_COUNT")" \
        --argjson rch_workers_total "$(swarm_status_json_number "$RCH_WORKERS_TOTAL")" \
        --argjson rch_workers_healthy "$(swarm_status_json_number "$RCH_WORKERS_HEALTHY")" \
        --argjson rch_workers_busy "$(swarm_status_json_number "$RCH_WORKERS_BUSY")" \
        --argjson rch_workers_offline "$(swarm_status_json_number "$RCH_WORKERS_OFFLINE")" \
        --argjson rch_slots_total "$(swarm_status_json_number "$RCH_SLOTS_TOTAL")" \
        --argjson rch_slots_available "$(swarm_status_json_number "$RCH_SLOTS_AVAILABLE")" \
        --argjson rch_pressure_warning_count "$(swarm_status_json_number "$RCH_PRESSURE_WARNING_COUNT")" \
        --argjson rch_stale_worker_count "$(swarm_status_json_number "$RCH_STALE_WORKER_COUNT")" \
        '. as $file_reservations
        | {
            schema_version: 1,
            generated_at: $generated_at,
            status: $status,
            warnings: $warnings,
            host: {
                status: $host_status,
                duration_ms: $host_duration_ms,
                warnings: $host_warnings,
                cpu_count: $host_cpu_count,
                load_1m: $host_load_1m,
                mem_total_kb: $host_mem_total_kb,
                mem_available_kb: $host_mem_available_kb,
                swap_total_kb: $host_swap_total_kb,
                swap_free_kb: $host_swap_free_kb,
                memory_psi_some_avg60: $host_memory_psi_some_avg60,
                memory_psi_full_avg60: $host_memory_psi_full_avg60,
                disk_available_kb: $host_disk_available_kb
            },
            probes: {
                ntm: {
                    status: $ntm_status,
                    available: $ntm_available,
                    robot_status_ok: $ntm_robot_status_ok,
                    tmux_available: $ntm_tmux_available,
                    tmux_query_ok: $ntm_tmux_query_ok,
                    tmux_session_count: $ntm_tmux_session_count,
                    tmux_window_count: $ntm_tmux_window_count,
                    duration_ms: $ntm_duration_ms,
                    warnings: $ntm_warnings
                },
                agent_mail: {
                    status: $agent_mail_status,
                    available: $agent_mail_available,
                    healthy: $agent_mail_healthy,
                    file_reservations: $file_reservations,
                    duration_ms: $agent_mail_duration_ms,
                    warnings: $agent_mail_warnings
                },
                beads: {
                    status: $beads_status,
                    available: $beads_available,
                    ready_count: $beads_ready_count,
                    in_progress_count: $beads_in_progress_count,
                    stale_in_progress_count: $beads_stale_in_progress_count,
                    open_count: $beads_open_count,
                    in_progress_items: $beads_in_progress_items,
                    duration_ms: $beads_duration_ms,
                    warnings: $beads_warnings
                },
                bv: {
                    status: $bv_status,
                    available: $bv_available,
                    robot_ok: $bv_robot_ok,
                    duration_ms: $bv_duration_ms,
                    warnings: $bv_warnings
                },
                rch: {
                    status: $rch_status,
                    available: $rch_available,
                    status_json_ok: $rch_status_json_ok,
                    queue_json_ok: $rch_queue_json_ok,
                    queue_depth: $rch_queue_depth,
                    active_build_count: $rch_active_build_count,
                    workers_total: $rch_workers_total,
                    workers_healthy: $rch_workers_healthy,
                    workers_busy: $rch_workers_busy,
                    workers_offline: $rch_workers_offline,
                    slots_total: $rch_slots_total,
                    slots_available: $rch_slots_available,
                    pressure_warning_count: $rch_pressure_warning_count,
                    stale_worker_count: $rch_stale_worker_count,
                    duration_ms: $rch_duration_ms,
                    warnings: $rch_warnings
                }
            }
        }'
}

swarm_status_emit_human() {
    local swap_reading="unknown" psi_some_reading="unknown" psi_full_reading="unknown"
    if [[ "$HOST_SWAP_TOTAL_KB" != "null" && "$HOST_SWAP_FREE_KB" != "null" ]]; then
        if [[ "$HOST_SWAP_TOTAL_KB" == 0 ]]; then
            swap_reading="none configured (0/0 KiB)"
        else
            swap_reading="${HOST_SWAP_FREE_KB}/${HOST_SWAP_TOTAL_KB} KiB free"
        fi
    fi
    [[ "$HOST_MEMORY_PSI_SOME_AVG60" == "null" ]] || psi_some_reading="${HOST_MEMORY_PSI_SOME_AVG60}%"
    [[ "$HOST_MEMORY_PSI_FULL_AVG60" == "null" ]] || psi_full_reading="${HOST_MEMORY_PSI_FULL_AVG60}%"
    # jq already produced this list, so it is either a readable array or null.
    local reservation_count="null"
    [[ "$AGENT_MAIL_RESERVATIONS_JSON" == "null" ]] ||
        reservation_count="$(swarm_status_count_json_items "$AGENT_MAIL_RESERVATIONS_JSON" "$(swarm_status_binary_path jq)")"
    echo "ACFS Swarm Status"
    echo "Status: $SWARM_STATUS_OVERALL"
    echo "Host: ${HOST_CPU_COUNT} CPU, ${HOST_MEM_AVAILABLE_KB}/${HOST_MEM_TOTAL_KB} KiB memory available"
    echo "Swap: $swap_reading; memory PSI avg60: some=$psi_some_reading, full=$psi_full_reading"
    echo "NTM/tmux: $NTM_STATUS (${NTM_TMUX_SESSION_COUNT} sessions, ${NTM_TMUX_WINDOW_COUNT} windows)"
    echo "Agent Mail: $AGENT_MAIL_STATUS (reservations=${reservation_count})"
    echo "Beads: $BEADS_STATUS (ready=${BEADS_READY_COUNT}, in_progress=${BEADS_IN_PROGRESS_COUNT}, open=${BEADS_OPEN_COUNT})"
    echo "bv: $BV_STATUS"
    echo "RCH: $RCH_STATUS (queue=${RCH_QUEUE_DEPTH}, active=${RCH_ACTIVE_BUILD_COUNT}, workers=${RCH_WORKERS_HEALTHY}/${RCH_WORKERS_TOTAL}, busy=${RCH_WORKERS_BUSY}, slots=${RCH_SLOTS_AVAILABLE}/${RCH_SLOTS_TOTAL})"
    if [[ ${#SWARM_STATUS_WARNINGS[@]} -gt 0 ]]; then
        echo ""
        echo "Warnings:"
        printf '  - %s\n' "${SWARM_STATUS_WARNINGS[@]}"
    fi
}

swarm_status_main() {
    swarm_status_parse_args "$@"
    if [[ "$SWARM_STATUS_NTM_ONLY" == true ]]; then
        local jq_bin=""
        jq_bin="$(swarm_status_binary_path jq 2>/dev/null || true)"
        [[ -n "$jq_bin" ]] || { echo "Error: jq is required for NTM-only JSON" >&2; return 2; }
        swarm_status_collect_ntm
        swarm_status_emit_json | "$jq_bin" '{schema_version, generated_at, status: .probes.ntm.status, probes: {ntm: .probes.ntm}}'
        return
    fi
    swarm_status_collect_all
    if [[ "$SWARM_STATUS_JSON" == true ]]; then
        swarm_status_emit_json
    else
        swarm_status_emit_human
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    swarm_status_main "$@"
fi
