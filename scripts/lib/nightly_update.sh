#!/usr/bin/env bash
# ACFS_NIGHTLY_HEALTH_API=1
# ============================================================
# ACFS Nightly Update - Pre-flight wrapper
#
# Called by systemd timer at 4am. Checks system health before
# running acfs-update to avoid updating under adverse conditions.
#
# Pre-flight checks:
#   1. Load average - defer if system is overloaded
#   2. Disk space   - defer if critically low (<2GB)
#   3. Low-risk cleanup if disk is tight (<5GB)
#   4. Run acfs-update --yes --quiet --no-self-update by default
#
# Logs to: ~/.acfs/logs/updates/nightly-YYYY-MM-DD-HHMMSS.log
# State:   ~/.acfs/nightly-update.state (atomic, not an executable shell file)
# Retries: two more pre-flight checks at 30-minute intervals, then stop.
# ============================================================

# Shared, side-effect-free reader for `acfs status`. Keep this before the
# execution guard: both the repository path and deployed nightly-update.sh
# can be sourced without starting an update or changing shell options/HOME.
acfs_nightly_state_read() {
    local file="$1" record="" number=""
    local version outcome reason attempt_ts success_ts first_skip skip_date skips attempt retry extra

    [[ -f "$file" && -r "$file" && ! -L "$file" ]] || return 1
    # Bound the read and require one complete record. Never source/eval state.
    # A NUL delimiter or a full buffer is not EOF. Refuse a hidden suffix
    # rather than accepting a valid-looking record before the first NUL.
    if IFS= read -r -d '' -n 1024 record < "$file"; then return 1; fi
    [[ ${#record} -lt 1024 && "$record" == *$'\n' ]] || return 1
    record="${record%$'\n'}"
    [[ "$record" != *$'\n'* && "$record" != *$'\r'* ]] || return 1
    IFS=$'\t' read -r version outcome reason attempt_ts success_ts first_skip skip_date skips attempt retry extra <<< "$record"
    [[ "$version" == 1 && -z "$extra" ]] || return 1
    case "$outcome" in retrying|skipped|running|success|failed|interrupted) ;; *) return 1 ;; esac
    case "$reason" in none|load|disk|metrics|update|interrupted) ;; *) return 1 ;; esac
    for number in "$attempt_ts" "$success_ts" "$first_skip" "$retry"; do
        [[ "$number" =~ ^(0|[1-9][0-9]{0,9})$ ]] || return 1
    done
    [[ "$skips" =~ ^(0|[1-9][0-9]{0,5})$ && "$attempt" =~ ^[1-3]$ ]] || return 1
    [[ "$skip_date" == - || "$skip_date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || return 1
    # Reject missing/extra/empty columns (IFS normally collapses adjacent tabs).
    [[ "$record" == "$(printf '1\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' \
        "$outcome" "$reason" "$attempt_ts" "$success_ts" "$first_skip" "$skip_date" "$skips" "$attempt" "$retry")" ]] || return 1
    if [[ "$outcome" == success ]]; then
        [[ "$success_ts" != 0 && "$skips" == 0 && "$first_skip" == 0 && "$skip_date" == - && "$reason" == none ]] || return 1
    fi
    if [[ "$outcome" == retrying ]]; then
        (( retry > attempt_ts && retry - attempt_ts <= 1800 && skips > 0 )) || return 1
    else
        [[ "$retry" == 0 ]] || return 1
    fi
    if [[ "$skips" == 0 ]]; then
        [[ "$first_skip" == 0 && "$skip_date" == - ]] || return 1
    else
        [[ "$first_skip" != 0 && "$skip_date" != - ]] || return 1
    fi
    ACFS_NIGHTLY_OUTCOME="$outcome"
    ACFS_NIGHTLY_REASON="$reason"
    ACFS_NIGHTLY_LAST_ATTEMPT="$attempt_ts"
    ACFS_NIGHTLY_LAST_SUCCESS="$success_ts"
    ACFS_NIGHTLY_FIRST_SKIP="$first_skip"
    ACFS_NIGHTLY_SKIP_DATE="$skip_date"
    ACFS_NIGHTLY_SKIPPED_NIGHTS="$skips"
    ACFS_NIGHTLY_ATTEMPT="$attempt"
    ACFS_NIGHTLY_NEXT_RETRY="$retry"
}

# Read-only summary of the persisted retry window. No timer, process, network,
# updater, or log probe is made here: even a fresh running record is not proof
# that a process is alive, and a successful run is not proof of upstream parity.
# Output is one tab-separated health/message/JSON record for status and doctor.
# A subshell prevents parser globals or sourced shell options leaking to callers.
acfs_nightly_health_report() (
    local file="${1:-}" now="${2:-}" level=skip code=not_recorded
    local message="nightly: no execution record" data=null suffix=""
    local last_success=null next_retry=null

    if [[ -e "$file" || -L "$file" ]]; then
        level=warn
        code=invalid_state
        message="nightly: execution record unreadable or invalid; inspect local update logs"
        if acfs_nightly_state_read "$file"; then
            [[ "$ACFS_NIGHTLY_LAST_SUCCESS" == 0 ]] || last_success="$ACFS_NIGHTLY_LAST_SUCCESS"
            [[ "$ACFS_NIGHTLY_NEXT_RETRY" == 0 ]] || next_retry="$ACFS_NIGHTLY_NEXT_RETRY"
            data=$(printf '{"outcome":"%s","reason":"%s","skipped_nights":%s,"last_attempt_epoch":%s,"last_success_epoch":%s,"next_retry_epoch":%s}' \
                "$ACFS_NIGHTLY_OUTCOME" "$ACFS_NIGHTLY_REASON" "$ACFS_NIGHTLY_SKIPPED_NIGHTS" \
                "$ACFS_NIGHTLY_LAST_ATTEMPT" "$last_success" "$next_retry")
            if [[ -z "$now" ]]; then
                now=$(date +%s 2>/dev/null) || now=""
            fi
            if (( ACFS_NIGHTLY_SKIPPED_NIGHTS > 0 )); then
                suffix="; $ACFS_NIGHTLY_SKIPPED_NIGHTS skipped night(s) since last full success"
            fi
            if [[ ! "$now" =~ ^[1-9][0-9]{0,9}$ ]]; then
                code=clock_unavailable
                message="nightly: cannot determine execution-record age"
            elif (( ACFS_NIGHTLY_LAST_ATTEMPT > now + 300 || ACFS_NIGHTLY_LAST_SUCCESS > now + 300 )); then
                code=clock_skew
                message="nightly: execution record is future-dated; check the system clock"
            else
                case "$ACFS_NIGHTLY_OUTCOME" in
                    success)
                        if (( now - ACFS_NIGHTLY_LAST_SUCCESS > 259200 )); then
                            code=stale_success
                            message="nightly: last full success more than 3 days ago; inspect the timer"
                        else
                            level=pass
                            code=success
                            message="nightly: last recorded update completed successfully"
                        fi
                        ;;
                    skipped)
                        code=skipped
                        message="nightly: retry budget exhausted ($ACFS_NIGHTLY_REASON)"
                        ;;
                    retrying)
                        code=retrying
                        message="nightly: deferred ($ACFS_NIGHTLY_REASON), retry scheduled"
                        if (( now > ACFS_NIGHTLY_NEXT_RETRY + 300 )); then
                            code=retry_overdue
                            message="nightly: scheduled retry overdue; inspect the service"
                        fi
                        ;;
                    running)
                        code=running
                        message="nightly: update recorded in progress, not yet successful"
                        # The unit allows two hours for retry + execution. Allow
                        # another five minutes before calling the record stale.
                        if (( now - ACFS_NIGHTLY_LAST_ATTEMPT > 7500 )); then
                            code=run_overdue
                            message="nightly: in-progress record exceeds the service time budget"
                        fi
                        ;;
                    failed)
                        code=failed
                        message="nightly: last update failed or partially failed; inspect local update logs"
                        ;;
                    interrupted)
                        code=interrupted
                        message="nightly: last update was interrupted; inspect the service and logs"
                        ;;
                esac
            fi
            message+="$suffix"
        fi
    fi
    # All strings above are literals or closed-enum parser output; raw file
    # contents and paths never enter diagnostics or the JSON contract.
    printf '%s\t%s\t{"health":"%s","code":"%s","state":%s}\n' \
        "$level" "$message" "$level" "$code" "$data"
)

# Reserve fd 9 for the nightly state directory, separately from the updater's
# HOME-directory lock. Call only in the wrapper or a recorder subshell. A
# read-only directory lock cannot truncate a legacy lock-file target or block
# opening a FIFO. Both writers must lock this same inode for their whole run.
# Returns 2 for contention, 1 for an unsafe path or failed locking operation.
acfs_nightly_lock_acquire() {
    local directory="${1:-}" flock_bin="" candidate="" rc=0

    while [[ "$directory" == */ ]]; do directory="${directory%/}"; done
    if [[ "$directory" != /* || -L "$directory" || ! -d "$directory/." ||
          ! -O "$directory/." || "$directory/." -ef / ]]; then
        printf 'acfs nightly: cannot validate the state directory; refusing to run unlocked.\n' >&2
        return 1
    fi
    for candidate in /usr/bin/flock /bin/flock; do
        if [[ -f "$candidate" && -x "$candidate" ]]; then
            flock_bin="$candidate"
            break
        fi
    done
    if [[ -z "$flock_bin" ]]; then
        printf 'acfs nightly: system flock is required; refusing to run unlocked.\n' >&2
        return 1
    fi

    # The /. suffix requires directory traversal even if the pathname changes
    # to a FIFO/device while opening. Keep stderr redirection local to the group.
    if ! { exec 9<"$directory/."; } 2>/dev/null; then
        printf 'acfs nightly: cannot open the state directory for locking.\n' >&2
        return 1
    fi
    if "$flock_bin" -x -n -E 75 9; then rc=0; else rc=$?; fi
    if [[ "$rc" != 0 ]]; then
        exec 9<&-
        [[ "$rc" != 75 ]] || return 2
        printf 'acfs nightly: kernel lock acquisition failed; refusing to run unlocked.\n' >&2
        return 1
    fi
    if [[ -L "$directory" || ! -d /proc/self/fd/9 || ! -O /proc/self/fd/9 ||
          ! "$directory/." -ef /proc/self/fd/9 ]]; then
        exec 9<&-
        printf 'acfs nightly: state directory changed while acquiring its lock.\n' >&2
        return 1
    fi
}

# Atomically replace the record with the ACFS_NIGHTLY_* fields. Writers hold
# the state-directory lock; the reader above validates whatever they produce.
acfs_nightly_state_write() {
    local file="$1" tmp=""
    tmp="$(mktemp "${file}.XXXXXX")" || return 1
    printf '1\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$ACFS_NIGHTLY_OUTCOME" "$ACFS_NIGHTLY_REASON" \
        "$ACFS_NIGHTLY_LAST_ATTEMPT" "$ACFS_NIGHTLY_LAST_SUCCESS" \
        "$ACFS_NIGHTLY_FIRST_SKIP" "$ACFS_NIGHTLY_SKIP_DATE" \
        "$ACFS_NIGHTLY_SKIPPED_NIGHTS" "$ACFS_NIGHTLY_ATTEMPT" \
        "$ACFS_NIGHTLY_NEXT_RETRY" > "$tmp" &&
        mv -fT -- "$tmp" "$file"
}

# Record a completed `acfs update --yes` that ran outside this wrapper (#483).
# Hosts whose load never drops below nproc follow #448's advice and run the
# updater straight from the nightly unit; without this the record keeps its
# last wrapper outcome and doctor/status warn forever. update.sh calls this
# after a full, non-interactive run with that run's exit status.
#
# Refreshes only an existing, valid record owned by the caller: a host that
# never ran the wrapper keeps "not recorded" (and so never gains a stale-success
# warning), and an invalid record stays untouched for inspection. When the
# wrapper holds the lock, it is the caller and records its own outcome.
# Success resets the skip history like a wrapper success; a failure keeps the
# last success and the skip history, like a wrapper failure.
# Returns 0 when recorded, 2 when the running wrapper owns the record, and 1
# when nothing was recorded.
acfs_nightly_record_direct_update() (
    local file="${1:-}" rc="${2:-}" now="${3:-}"

    [[ "$rc" =~ ^[0-9]{1,3}$ ]] || return 1
    [[ -f "$file" && ! -L "$file" && -O "$file" ]] || return 1
    acfs_nightly_lock_acquire "${file%/*}" || return $?
    acfs_nightly_state_read "$file" || return 1
    if [[ -z "$now" ]]; then
        now=$(date +%s 2>/dev/null) || return 1
    fi
    [[ "$now" =~ ^[1-9][0-9]{0,9}$ ]] || return 1

    ACFS_NIGHTLY_LAST_ATTEMPT="$now"
    ACFS_NIGHTLY_ATTEMPT=1
    ACFS_NIGHTLY_NEXT_RETRY=0
    if [[ "$rc" == 0 ]]; then
        ACFS_NIGHTLY_OUTCOME=success
        ACFS_NIGHTLY_REASON=none
        ACFS_NIGHTLY_LAST_SUCCESS="$now"
        ACFS_NIGHTLY_FIRST_SKIP=0
        ACFS_NIGHTLY_SKIP_DATE=-
        ACFS_NIGHTLY_SKIPPED_NIGHTS=0
    else
        ACFS_NIGHTLY_OUTCOME=failed
        ACFS_NIGHTLY_REASON=update
    fi
    acfs_nightly_state_write "$file"
)

if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then
    return 0
fi

set -euo pipefail

# Match the updater and service defaults even when invoked from a permissive
# shell or an older installed unit. Keep this after the source-only guard.
umask 0022

sanitize_abs_nonroot_path() {
    local path_value="${1:-}"

    [[ -n "$path_value" ]] || return 1
    path_value="${path_value%/}"
    [[ -n "$path_value" ]] || return 1
    [[ "$path_value" == /* ]] || return 1
    [[ "$path_value" != "/" ]] || return 1
    printf '%s\n' "$path_value"
}

system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
    case "$name" in
        .|..)
            return 1
            ;;
        *[!A-Za-z0-9._+-]*)
            return 1
            ;;
    esac

    # Ubuntu 26.04 keeps GNU timeout under this name; the uutils variant
    # does not reliably terminate descendants that retain the probe pipes.
    if [[ "$name" == timeout && -x /usr/bin/gnutimeout ]]; then
        printf '%s\n' /usr/bin/gnutimeout
        return 0
    fi

    for candidate in \
        "/usr/bin/$name" \
        "/bin/$name" \
        "/usr/local/bin/$name" \
        "/usr/local/sbin/$name" \
        "/usr/sbin/$name" \
        "/sbin/$name"
    do
        [[ -x "$candidate" ]] || continue
        if [[ "$name" == timeout && "$(LC_ALL=C "$candidate" --version 2>/dev/null)" != 'timeout (GNU coreutils) '* ]]; then
            continue
        fi
        printf '%s\n' "$candidate"
        return 0
    done

    return 1
}

resolve_current_user() {
    local current_user=""
    local id_bin=""
    local whoami_bin=""

    id_bin="$(system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]]; then
        current_user="$("$id_bin" -un 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]]; then
        whoami_bin="$(system_binary_path whoami 2>/dev/null || true)"
        if [[ -n "$whoami_bin" ]]; then
            current_user="$("$whoami_bin" 2>/dev/null || true)"
        fi
    fi

    [[ -n "$current_user" ]] || return 1
    printf '%s\n' "$current_user"
}

getent_passwd_entry() {
  local user="${1-}"
  local getent_bin=""
  local passwd_entry=""
  local passwd_line=""
  local printed_any=false

  getent_bin="$(system_binary_path getent 2>/dev/null || true)"
  if [[ -z "$user" ]]; then
    if [[ -n "$getent_bin" ]]; then
      while IFS= read -r passwd_line; do
        printf '%s\n' "$passwd_line"
        printed_any=true
      done < <("$getent_bin" passwd 2>/dev/null || true)
      if [[ "$printed_any" == true ]]; then
        return 0
      fi
    fi

    [[ -r /etc/passwd ]] || return 1
    while IFS= read -r passwd_line; do
      printf '%s\n' "$passwd_line"
    done < /etc/passwd
    return 0
  fi

  if [[ -n "$getent_bin" ]]; then
    passwd_entry="$("$getent_bin" passwd "$user" 2>/dev/null || true)"
  fi

  if [[ -z "$passwd_entry" ]] && [[ -r /etc/passwd ]]; then
    while IFS= read -r passwd_line; do
      [[ "${passwd_line%%:*}" == "$user" ]] || continue
      passwd_entry="$passwd_line"
      break
    done < /etc/passwd
  fi

  [[ -n "$passwd_entry" ]] || return 1
  printf '%s\n' "$passwd_entry"
}

passwd_home_from_entry() {
  local passwd_entry="${1:-}"
  local passwd_home=""

  [[ -n "$passwd_entry" ]] || return 1
  IFS=: read -r _ _ _ _ _ passwd_home _ <<< "$passwd_entry"
  passwd_home="$(sanitize_abs_nonroot_path "$passwd_home" 2>/dev/null || true)"
  [[ -n "$passwd_home" ]] || return 1
  printf '%s\n' "$passwd_home"
}

read_state_string_from_file() {
    local state_file="${1:-}"
    local key="${2:-}"
    local jq_expr="${3:-}"
    local value=""
    local jq_bin=""
    local sed_bin=""
    local head_bin=""

    [[ -f "$state_file" ]] || return 1
    [[ "$key" =~ ^[A-Za-z0-9_-]+$ ]] || return 1

    jq_bin="$(system_binary_path jq 2>/dev/null || true)"
    if [[ -n "$jq_bin" && -n "$jq_expr" ]]; then
        value="$("$jq_bin" -r "$jq_expr" "$state_file" 2>/dev/null || true)"
        value="${value%%$'\n'*}"
    fi

    if [[ -z "$value" ]]; then
        sed_bin="$(system_binary_path sed 2>/dev/null || true)"
        head_bin="$(system_binary_path head 2>/dev/null || true)"
        if [[ -n "$sed_bin" && -n "$head_bin" ]]; then
            value="$("$sed_bin" -n "s/.*\"${key}\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$state_file" 2>/dev/null | "$head_bin" -n 1 || true)"
        elif [[ -n "$sed_bin" ]]; then
            value="$("$sed_bin" -n "s/.*\"${key}\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$state_file" 2>/dev/null || true)"
            value="${value%%$'\n'*}"
        fi
    fi

    [[ -n "$value" ]] || return 1
    printf '%s\n' "$value"
}

resolve_current_home() {
    local current_user=""
    local home_candidate=""
    local passwd_entry=""
    local passwd_home=""

    home_candidate="$(sanitize_abs_nonroot_path "${HOME:-}" 2>/dev/null || true)"
    if declare -F nightly_home_has_update_entrypoint >/dev/null 2>&1 &&
        nightly_home_has_update_entrypoint "$home_candidate" "${ACFS_HOME:-$home_candidate/.acfs}"; then
        printf '%s\n' "$home_candidate"
        return 0
    fi

    current_user="$(resolve_current_user 2>/dev/null || true)"
    if [[ "$current_user" == "root" ]]; then
        printf '/root\n'
        return 0
    fi

    if [[ -n "$current_user" ]]; then
        passwd_entry="$(getent_passwd_entry "$current_user" 2>/dev/null || true)"
        if [[ -n "$passwd_entry" ]]; then
            passwd_home="$(passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
            if [[ -n "$passwd_home" ]]; then
                printf '%s\n' "$passwd_home"
                return 0
            fi
        fi
    fi

    [[ -n "$home_candidate" ]] || return 1
    printf '%s\n' "$home_candidate"
}

nightly_home_has_update_entrypoint() {
    local candidate_home="${1:-}"
    local candidate_root="${2:-${1%/}/.acfs}"

    candidate_home="$(sanitize_abs_nonroot_path "$candidate_home" 2>/dev/null || true)"
    [[ -n "$candidate_home" ]] || return 1

    [[ -x "$candidate_root/bin/acfs-update" || -f "$candidate_root/scripts/lib/update.sh" ||
       ( "$candidate_root" == "$candidate_home/.acfs" && -x "$candidate_home/.local/bin/acfs-update" ) ]]
}

# Resolve home directory (systemd %h may not set HOME reliably)
requested_checkpoint="${ACFS_STATE_FILE:-}"
requested_acfs_home="${ACFS_HOME:-}"
original_home="${HOME:-}"
# A deployed wrapper is also a usable entrypoint without exported variables.
# Resolve its link before deriving the runtime; the checkout's lib path is not
# an installed root and continues to use ordinary account discovery.
wrapper_source="${BASH_SOURCE[0]}"
readlink_bin="$(system_binary_path readlink 2>/dev/null || true)"
if [[ -n "$readlink_bin" ]]; then
    wrapper_source="$("$readlink_bin" -f -- "$wrapper_source")" || exit 1
fi
if [[ -z "$requested_acfs_home" ]]; then
    if [[ "$wrapper_source" == */scripts/nightly-update.sh ]]; then
        requested_acfs_home="${wrapper_source%/scripts/nightly-update.sh}"
    fi
fi
if [[ -n "$requested_acfs_home" ]]; then
    # Check the original bytes: command substitution below removes trailing
    # newlines, which must not turn an invalid explicit choice into a valid one.
    if [[ "$requested_acfs_home" == *[[:cntrl:]]* ]]; then
        printf '%s\n' 'ACFS_HOME must not contain control characters.' >&2
        exit 1
    fi
    ACFS_HOME="$(sanitize_abs_nonroot_path "$requested_acfs_home")" || {
        printf '%s\n' 'ACFS_HOME must name an absolute runtime directory.' >&2
        exit 1
    }
fi
explicit_system_state_file="${ACFS_SYSTEM_STATE_FILE:-}"
HOME="$(resolve_current_home)" || {
    echo "ERROR: Unable to resolve a valid HOME for nightly update" >&2
    exit 1
}
export HOME
TARGET_HOME="$(sanitize_abs_nonroot_path "${TARGET_HOME:-}" 2>/dev/null || true)"
ACFS_HOME="$(sanitize_abs_nonroot_path "${ACFS_HOME:-}" 2>/dev/null || true)"
ACFS_STATE_FILE="$(sanitize_abs_nonroot_path "${ACFS_STATE_FILE:-}" 2>/dev/null || true)"
ACFS_SYSTEM_STATE_FILE="$(sanitize_abs_nonroot_path "${ACFS_SYSTEM_STATE_FILE:-/var/lib/acfs/state.json}" 2>/dev/null || true)"
explicit_system_state_file="$(sanitize_abs_nonroot_path "$explicit_system_state_file" 2>/dev/null || true)"
ACFS_BIN_DIR="$(sanitize_abs_nonroot_path "${ACFS_BIN_DIR:-}" 2>/dev/null || true)"
explicit_target_home="${TARGET_HOME:-}"
if [[ -n "$explicit_target_home" ]]; then
    if nightly_home_has_update_entrypoint "$explicit_target_home" "${ACFS_HOME:-$explicit_target_home/.acfs}" ||
        ! nightly_home_has_update_entrypoint "$HOME"; then
        HOME="$explicit_target_home"
        # Discard a privileged caller's default, but retain a deliberately
        # selected runtime. The service binds this path independently of HOME.
        if [[ -z "$ACFS_HOME" || ( "$original_home" != "$HOME" && "$ACFS_HOME" == "$original_home/.acfs" ) ]]; then
            ACFS_HOME="$explicit_target_home/.acfs"
        fi
        export HOME ACFS_HOME
    fi
fi
export TARGET_HOME ACFS_HOME ACFS_STATE_FILE ACFS_SYSTEM_STATE_FILE ACFS_BIN_DIR

read_bin_dir_from_state_file() {
    local state_file="$1"
    local bin_dir=""

    bin_dir="$(read_state_string_from_file "$state_file" bin_dir '.bin_dir // empty' 2>/dev/null || true)"

    if [[ -n "$bin_dir" ]] && [[ "$bin_dir" == /* ]] && [[ "$bin_dir" != "/" ]]; then
        printf '%s\n' "${bin_dir%/}"
        return 0
    fi

    return 1
}

read_target_home_from_state_file() {
    local state_file="$1"
    local target_home=""

    target_home="$(read_state_string_from_file "$state_file" target_home '.target_home // empty' 2>/dev/null || true)"

    target_home="$(sanitize_abs_nonroot_path "$target_home" 2>/dev/null || true)"
    [[ -n "$target_home" ]] || return 1
    [[ -d "$target_home" ]] || return 1
    printf '%s\n' "$target_home"
}

state_file_path_target_home() {
    local state_file="$1"
    local candidate_home=""

    [[ "$state_file" == */.acfs/state.json ]] || return 1
    candidate_home="${state_file%/.acfs/state.json}"
    candidate_home="$(sanitize_abs_nonroot_path "$candidate_home" 2>/dev/null || true)"
    [[ -n "$candidate_home" ]] || return 1
    [[ -d "$candidate_home" ]] || return 1
    printf '%s\n' "$candidate_home"
}

state_file_matches_target_home() {
    local state_file="$1"
    local expected_home="$2"
    local state_home=""

    [[ -f "$state_file" ]] || return 1
    expected_home="$(sanitize_abs_nonroot_path "$expected_home" 2>/dev/null || true)"
    [[ -n "$expected_home" ]] || return 1

    state_home="$(state_file_path_target_home "$state_file" 2>/dev/null || true)"
    if [[ -z "$state_home" ]]; then
        state_home="$(read_target_home_from_state_file "$state_file" 2>/dev/null || true)"
    fi

    [[ -n "$state_home" ]] || return 1
    [[ "$state_home" == "$expected_home" ]]
}

validate_bin_dir_for_home() {
    local bin_dir="${1:-}"
    local base_home="${2:-}"
    local passwd_line=""
    local passwd_home=""
    local hinted_home=""

    bin_dir="$(sanitize_abs_nonroot_path "$bin_dir" 2>/dev/null || true)"
    [[ -n "$bin_dir" ]] || return 1
    base_home="$(sanitize_abs_nonroot_path "$base_home" 2>/dev/null || true)"

    if [[ -n "$base_home" ]] && [[ "$bin_dir" == "$base_home" || "$bin_dir" == "$base_home/"* ]]; then
        printf '%s\n' "$bin_dir"
        return 0
    fi

    case "$bin_dir" in
        */.local/bin) hinted_home="${bin_dir%/.local/bin}" ;;
        */.acfs/bin) hinted_home="${bin_dir%/.acfs/bin}" ;;
        */.bun/bin) hinted_home="${bin_dir%/.bun/bin}" ;;
        */.cargo/bin) hinted_home="${bin_dir%/.cargo/bin}" ;;
        */.atuin/bin) hinted_home="${bin_dir%/.atuin/bin}" ;;
        */go/bin) hinted_home="${bin_dir%/go/bin}" ;;
        */google-cloud-sdk/bin) hinted_home="${bin_dir%/google-cloud-sdk/bin}" ;;
    esac
    hinted_home="$(sanitize_abs_nonroot_path "$hinted_home" 2>/dev/null || true)"
    if [[ -n "$hinted_home" ]] && [[ -n "$base_home" ]] && [[ "$hinted_home" != "$base_home" ]]; then
        return 1
    fi

    while IFS= read -r passwd_line; do
        passwd_home="$(passwd_home_from_entry "$passwd_line" 2>/dev/null || true)"
        [[ -n "$passwd_home" ]] || continue
        [[ -n "$base_home" && "$passwd_home" == "$base_home" ]] && continue
        if [[ "$bin_dir" == "$passwd_home" || "$bin_dir" == "$passwd_home/"* ]]; then
            return 1
        fi
    done < <(getent_passwd_entry 2>/dev/null || true)

    printf '%s\n' "$bin_dir"
}

# A root-owned scheduler may target an ordinary login without exporting
# TARGET_USER. Bind it to the independent passwd home, just as acfs-update
# does. A checkpoint cannot choose the user used to verify its own identity.
nightly_checkpoint_user() {
    local home="$1" current_user="" login="" passwd_home="" matched=""
    if [[ -n "${TARGET_USER:-}" ]]; then
        printf '%s\n' "$TARGET_USER"
        return
    fi
    current_user="$(resolve_current_user)" || return 1
    if [[ "$current_user" == root && "$home" != /root ]]; then
        while IFS=: read -r login _ _ _ _ passwd_home _; do
            [[ "$passwd_home" == "$home" ]] || continue
            if [[ -n "$matched" && "$matched" != "$login" ]]; then
                printf 'Ambiguous login for nightly target home: %s\n' "$home" >&2
                return 1
            fi
            matched="$login"
        done < <(getent_passwd_entry)
    fi
    printf '%s\n' "${matched:-$current_user}"
}

# Check filesystem authority before logs, cleanup, or runtime code can run.
# Scope/identity still comes from the shared state reader below; this only
# rejects links, writable/foreign paths, and unbounded checkpoint inputs.
nightly_validate_runtime_paths() {
    local root="$1" checkpoint="$2" home="$3" python_bin="" user=""
    python_bin="$(system_binary_path python3)" || return 1
    user="$(nightly_checkpoint_user "$home")" || return 1
    "$python_bin" - "$root" "$checkpoint" "$home" "$user" <<'ACFS_NIGHTLY_PATHS_PY'
import json
import os
import pwd
import stat
import sys

root, checkpoint, home, user = sys.argv[1:]
def unique_object(items):
    value = {}
    for key, item in items:
        if key in value:
            raise ValueError("duplicate checkpoint field: " + key)
        value[key] = item
    return value

try:
    account = pwd.getpwnam(user)
    if account.pw_uid != os.geteuid() and (os.geteuid() != 0 or account.pw_dir != home):
        raise ValueError("nightly target does not match the executing account")
    owners = {0, os.geteuid(), account.pw_uid}
    strict = root != home + "/.acfs"
    if root == home or home.startswith(root + "/"):
        raise ValueError("ACFS_HOME cannot contain the target home")
    for path, kind, required in ((root, "directory", strict),
                                 (checkpoint, "checkpoint", strict or checkpoint != home + "/.acfs/state.json")):
        if (not path.startswith("/") or path.startswith("//") or path == "/" or
                os.path.normpath(path) != path or any(ord(c) < 32 or ord(c) == 127 for c in path)):
            raise ValueError("unsafe absolute nightly path: " + repr(path))
        parts = path[1:].split("/")
        parent = os.open("/", os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
        try:
            for index, part in enumerate(parts):
                leaf = index == len(parts) - 1
                flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK
                if not leaf or kind == "directory":
                    flags |= os.O_DIRECTORY
                try:
                    child = os.open(part, flags, dir_fd=parent)
                except FileNotFoundError:
                    if required:
                        raise
                    break
                os.close(parent)
                parent = child
                info = os.fstat(parent)
                if info.st_uid not in owners or (info.st_mode & 0o022 and (leaf or not info.st_mode & stat.S_ISVTX)):
                    raise ValueError("unsafe nightly path ownership or permissions: " + path)
                if leaf and kind == "checkpoint" and (not stat.S_ISREG(info.st_mode) or info.st_size > 1024 * 1024):
                    raise ValueError("nightly checkpoint must be a regular file of at most 1 MiB")
                if leaf and kind == "checkpoint":
                    with os.fdopen(os.dup(parent), "rb") as stream:
                        data = stream.read(1024 * 1024 + 1)
                    if len(data) > 1024 * 1024:
                        raise ValueError("nightly checkpoint exceeds 1 MiB")
                    state = json.loads(data, object_pairs_hook=unique_object)
                    if not isinstance(state, dict) or ("schema_version" in state and
                            (type(state["schema_version"]) is not int or state["schema_version"] not in (1, 2, 3))):
                        raise ValueError("unsupported nightly installation checkpoint schema")
        finally:
            os.close(parent)
except (OSError, KeyError, ValueError) as error:
    print("Cannot validate nightly runtime: " + str(error), file=sys.stderr)
    sys.exit(1)
ACFS_NIGHTLY_PATHS_PY
}

# An explicit checkpoint is a constraint on the resolved target. Never use
# its contents to choose a different HOME, and never substitute a default
# checkpoint when the requested one cannot be read. Run the same read-only
# selection parser used by status and doctor before creating logs or cleaning
# caches. Locate it beside the running wrapper in either deployed layout.
nightly_read_checkpoint_scope() (
    local checkpoint="$1" home="$2" user="" lib_dir="" policy="${3:-bound}"
    local -a identity=()
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin
    if [[ "$checkpoint" == "$home/.acfs/state.json" && "${ACFS_HOME:-$home/.acfs}" == "$home/.acfs" ]]; then
        # Legacy wrappers also export this path for pre-checkpoint installs.
        [[ -e "$checkpoint" || -L "$checkpoint" ]] || { printf 'legacy\n'; return 0; }
        identity=(allow-legacy-identity)
    fi
    user="$(nightly_checkpoint_user "$home")" || return 1
    lib_dir="$(cd -- "$(dirname -- "${wrapper_source:-${BASH_SOURCE[0]}}")" && pwd -P)" || return 1
    [[ -f "$lib_dir/state.sh" ]] || lib_dir="$lib_dir/lib"
    if [[ ! -f "$lib_dir/state.sh" || -L "$lib_dir/state.sh" ]]; then
        printf '%s\n' 'Cannot validate nightly checkpoint without the ACFS state reader.' >&2
        return 1
    fi
    # shellcheck source=state.sh
    source "$lib_dir/state.sh" --selection-only || return 1
    if [[ "$policy" == system-hint ]]; then
        # Older system checkpoints can identify only the target home. Their
        # historical discovery role confers no authority over scoped installs.
        state_load_module_selection "$checkpoint" || return 1
        if [[ "$ACFS_STATE_SELECTION_MODE" == scoped ]]; then
            state_load_module_selection "$checkpoint" "$home" "$user" || return 1
        fi
    else
        state_load_module_selection "$checkpoint" "$home" "$user" "${identity[@]}" || return 1
    fi
    state_validate_module_selection_catalog_file "$lib_dir/../generated/manifest_index.sh" || return 1
    if [[ "$ACFS_STATE_SELECTION_MODE" == legacy ]]; then
        printf 'legacy\n'
    else
        printf '%s\n' "${ACFS_STATE_SELECTED_MODULES[@]}"
    fi
)

nightly_scope_includes() {
    [[ "$nightly_scope" == legacy || $'\n'"$nightly_scope"$'\n' == *$'\n'"$1"$'\n'* ]]
}

nightly_scope=legacy
checkpoint_policy=bound
state_candidates=()
state_target_home=""
# A custom root is an explicit installation choice. Its own (or explicitly
# separate) checkpoint must validate; neither canonical nor system state may
# silently turn it into a legacy full installation.
if [[ -n "$ACFS_HOME" && "$ACFS_HOME" != "$HOME/.acfs" ]]; then
    if [[ -z "$requested_checkpoint" ]]; then
        ACFS_STATE_FILE="$ACFS_HOME/state.json"
        requested_checkpoint="$ACFS_STATE_FILE"
    fi
    nightly_validate_runtime_paths "$ACFS_HOME" "$ACFS_STATE_FILE" "$HOME" || exit 1
fi
if [[ -n "$requested_checkpoint" ]]; then
    if [[ -z "$ACFS_STATE_FILE" || "$requested_checkpoint" == *[[:cntrl:]]* ]]; then
        printf '%s\n' 'ACFS_STATE_FILE must name an absolute checkpoint file.' >&2
        exit 1
    fi
    nightly_scope="$(nightly_read_checkpoint_scope "$ACFS_STATE_FILE" "$HOME")" || exit 1
    # HOME is already independently resolved. Only read the optional bin
    # directory hint here; validate it against that same HOME below.
    if [[ -f "$ACFS_STATE_FILE" ]]; then
        ACFS_BIN_DIR="$(read_bin_dir_from_state_file "$ACFS_STATE_FILE" 2>/dev/null || true)"
    fi
else
    if [[ -n "$explicit_system_state_file" ]]; then
        state_candidates+=("$ACFS_SYSTEM_STATE_FILE")
    fi
    if [[ "$HOME" == "/root" ]]; then
        [[ -z "$explicit_system_state_file" && -n "${ACFS_SYSTEM_STATE_FILE:-}" ]] && state_candidates+=("$ACFS_SYSTEM_STATE_FILE")
        state_candidates+=("$HOME/.acfs/state.json")
    else
        state_candidates+=("$HOME/.acfs/state.json")
        [[ -z "$explicit_system_state_file" && -n "${ACFS_SYSTEM_STATE_FILE:-}" ]] && state_candidates+=("$ACFS_SYSTEM_STATE_FILE")
    fi
fi

for state_candidate in "${state_candidates[@]}"; do
    [[ -n "$state_candidate" && ( -e "$state_candidate" || -L "$state_candidate" ) ]] || continue
    if [[ "$state_candidate" == "$HOME/.acfs/state.json" ]]; then
        # A target-local checkpoint must agree with its location; it cannot
        # redirect a stale timer to another live installation.
        nightly_scope="$(nightly_read_checkpoint_scope "$state_candidate" "$HOME")" || exit 1
        ACFS_STATE_FILE="$state_candidate"
        ACFS_BIN_DIR="$(read_bin_dir_from_state_file "$state_candidate" 2>/dev/null || true)"
        break
    fi
    if [[ ! -f "$state_candidate" || -L "$state_candidate" ]]; then
        printf 'Cannot safely read nightly checkpoint: %s\n' "$state_candidate" >&2
        exit 1
    fi
    if [[ -n "$explicit_target_home" ]] && ! state_file_matches_target_home "$state_candidate" "$explicit_target_home"; then
        continue
    fi
    state_target_home="$(read_target_home_from_state_file "$state_candidate" 2>/dev/null || true)"
    if [[ -z "${state_target_home:-}" ]]; then
        state_target_home="$(state_file_path_target_home "$state_candidate" 2>/dev/null || true)"
    fi
    if [[ -n "${state_target_home:-}" ]]; then
        if ! nightly_home_has_update_entrypoint "$state_target_home"; then
            continue
        fi
        TARGET_HOME="$state_target_home"
        HOME="$TARGET_HOME"
        ACFS_HOME="$TARGET_HOME/.acfs"
        export HOME TARGET_HOME ACFS_HOME
    fi
    # System state can locate the installation. Once located, prefer its
    # current local intent over a stale global provisioning checkpoint.
    if [[ -e "$HOME/.acfs/state.json" || -L "$HOME/.acfs/state.json" ]]; then
        state_candidate="$HOME/.acfs/state.json"
        checkpoint_policy=bound
    else
        checkpoint_policy=system-hint
    fi
    nightly_scope="$(nightly_read_checkpoint_scope "$state_candidate" "$HOME" "$checkpoint_policy")" || exit 1
    ACFS_STATE_FILE="$state_candidate"
    ACFS_BIN_DIR="$(read_bin_dir_from_state_file "$state_candidate" 2>/dev/null || true)"
    export ACFS_STATE_FILE ACFS_BIN_DIR
    break
done

if ! nightly_scope_includes acfs.nightly; then
    printf '%s\n' 'SKIP: acfs.nightly is outside the saved installation selection.'
    exit 0
fi

if [[ -z "${ACFS_HOME:-}" ]]; then
    ACFS_HOME="$HOME/.acfs"
fi
ACFS_STATE_FILE="${ACFS_STATE_FILE:-$ACFS_HOME/state.json}"
nightly_validate_runtime_paths "$ACFS_HOME" "$ACFS_STATE_FILE" "$HOME" || exit 1
export ACFS_HOME ACFS_STATE_FILE

ACFS_BIN_DIR="$(sanitize_abs_nonroot_path "${ACFS_BIN_DIR:-}" 2>/dev/null || true)"
# Validate persisted or ambient bin_dir against the resolved runtime home.
# HOME is updated from state when a live target install is discovered, so an
# unrelated exported TARGET_HOME must not poison the preflight PATH.
ACFS_BIN_DIR="$(validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$HOME" 2>/dev/null || true)"
export ACFS_BIN_DIR

PATH_PREFIX=""
if [[ -n "${ACFS_BIN_DIR:-}" ]]; then
    PATH_PREFIX="${ACFS_BIN_DIR}:"
fi
export PATH="${PATH_PREFIX}${ACFS_HOME}/bin:${HOME}/.local/bin:${HOME}/.cargo/bin:${HOME}/.bun/bin:${HOME}/.atuin/bin:${HOME}/go/bin:${PATH:-/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin}"

TIMESTAMP="$(date '+%Y-%m-%d-%H%M%S')"
LOG_DIR="$ACFS_HOME/logs/updates"
LOG_FILE="$LOG_DIR/nightly-${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*"; }

# ── Source notification library (best-effort, non-fatal) ─────
_ACFS_NOTIFY_LIB=""
notify_candidates=("$ACFS_HOME/scripts/lib/notify.sh")
if [[ "$ACFS_HOME" == "$HOME/.acfs" ]]; then
    notify_candidates+=("/data/projects/agentic_coding_flywheel_setup/scripts/lib/notify.sh")
fi
for _candidate in "${notify_candidates[@]}"; do
    if [[ -f "$_candidate" ]]; then
        _ACFS_NOTIFY_LIB="$_candidate"
        break
    fi
done
if [[ -n "$_ACFS_NOTIFY_LIB" ]]; then
    # shellcheck source=scripts/lib/notify.sh
    source "$_ACFS_NOTIFY_LIB" 2>/dev/null || true
fi

# Finalize every trusted invocation, including failures before acfs-update can
# start. Invalid installation paths/scope were rejected above without loading
# notification code. Health writes require both the lock and a valid old record;
# an unreadable record must remain intact even when its failure is reported.
NIGHTLY_STATE_READY=false
NIGHTLY_FINALIZED=false
NIGHTLY_STAGE="preparing nightly log"
NIGHTLY_FAILURE_DETAIL=""

nightly_write_state() {
    if ! acfs_nightly_state_write "$NIGHTLY_STATE_FILE"; then
        NIGHTLY_FAILURE_DETAIL="persisting nightly health state"
        log "ERROR: cannot persist nightly health state; refusing to continue"
        return 1
    fi
}

# Invoked indirectly by the EXIT trap below. Capture the actual exit status
# before any best-effort recording or delivery, and never let either replace it.
# shellcheck disable=SC2329
nightly_on_exit() {
    local exit_status=$? detail
    trap - EXIT
    if [[ "$NIGHTLY_STATE_READY" == true && "$NIGHTLY_FINALIZED" != true ]]; then
        ACFS_NIGHTLY_OUTCOME=interrupted
        ACFS_NIGHTLY_REASON=interrupted
        ACFS_NIGHTLY_NEXT_RETRY=0
        nightly_write_state || { log "ERROR: could not record interrupted nightly update" || true; }
    fi
    if (( exit_status != 0 )); then
        if [[ "$NIGHTLY_FINALIZED" == true && "${UPDATE_RC:-}" == 2 ]]; then
            detail="partial failure (exit code 2): some tools failed while others updated"
        else
            detail="${NIGHTLY_FAILURE_DETAIL:-$NIGHTLY_STAGE} (exit code $exit_status); inspect the nightly service and update logs"
        fi
        if type -t acfs_notify_update_failure &>/dev/null; then
            (ACFS_NTFY_SYNC=true; acfs_notify_update_failure "$detail") 9>&- 2>/dev/null || true
        fi
    elif [[ "$NIGHTLY_FINALIZED" == true && "${ACFS_NIGHTLY_OUTCOME:-}" == success ]]; then
        if type -t acfs_notify_update_success &>/dev/null; then
            (ACFS_NTFY_SYNC=true; acfs_notify_update_success) 9>&- 2>/dev/null || true
        fi
    fi
    return "$exit_status"
}
trap nightly_on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "$LOG_DIR"
# Refuse an unwritable log synchronously: failure in the asynchronous tee alone
# would not necessarily fail the wrapper or reach its notification finalizer.
: >> "$LOG_FILE"
# Redirect all output to the log AND journal (systemd already owns stdout/stderr).
exec > >(tee -a "$LOG_FILE") 2>&1
log "=== ACFS Nightly Update starting ==="
log "Date: $(date)"
log "Host: $(hostname)"

# ── Bounded retries and persistent health state ──────────
# A single service invocation owns the retry window. No detached jobs, no
# forced updates, and no overlapping manual/timer runs. The lock survives
# sleeps but is closed in the updater so its background children cannot own it.
NIGHTLY_STAGE="validating retry settings"
NIGHTLY_MAX_RETRIES="${ACFS_NIGHTLY_MAX_RETRIES:-2}"
NIGHTLY_RETRY_DELAY="${ACFS_NIGHTLY_RETRY_DELAY_SECONDS:-1800}"
if [[ ! "$NIGHTLY_MAX_RETRIES" =~ ^[0-2]$ ]] ||
    [[ ! "$NIGHTLY_RETRY_DELAY" =~ ^[1-9][0-9]{0,3}$ ]] ||
    (( NIGHTLY_RETRY_DELAY > 1800 )); then
    log "ERROR: retries must be 0..2 and retry delay must be 1..1800 seconds"
    exit 1
fi
NIGHTLY_STATE_FILE="$ACFS_HOME/nightly-update.state"
NIGHTLY_STAGE="acquiring the nightly update lock"
if acfs_nightly_lock_acquire "$ACFS_HOME"; then
    :
else
    NIGHTLY_LOCK_RC=$?
    if [[ "$NIGHTLY_LOCK_RC" == 2 ]]; then
        log "SKIP: another nightly update/retry window is already running"
        exit 0
    fi
    log "ERROR: cannot acquire the nightly state lock; refusing an unlocked update"
    exit 1
fi

ACFS_NIGHTLY_OUTCOME=running
ACFS_NIGHTLY_REASON=none
ACFS_NIGHTLY_LAST_ATTEMPT=0
ACFS_NIGHTLY_LAST_SUCCESS=0
ACFS_NIGHTLY_FIRST_SKIP=0
ACFS_NIGHTLY_SKIP_DATE=-
ACFS_NIGHTLY_SKIPPED_NIGHTS=0
ACFS_NIGHTLY_ATTEMPT=1
ACFS_NIGHTLY_NEXT_RETRY=0
NIGHTLY_STAGE="reading nightly health state"
if [[ -e "$NIGHTLY_STATE_FILE" || -L "$NIGHTLY_STATE_FILE" ]]; then
    if ! acfs_nightly_state_read "$NIGHTLY_STATE_FILE"; then
        log "ERROR: invalid nightly state: $NIGHTLY_STATE_FILE (preserved for inspection)"
        exit 1
    fi
fi
NIGHTLY_STATE_READY=true
# Freeze the date for this retry window, including one spanning midnight.
NIGHTLY_DATE="$(date +%F)"

nightly_resources_ready() {
    # Collect BOTH metrics on every attempt. Failed probes and malformed values
    # are not zero load / unlimited disk. Validate before any Bash arithmetic.
    NPROC="$(nproc 2>/dev/null)" || NPROC=""
    LOAD_5MIN="$(awk '{print $2}' /proc/loadavg 2>/dev/null)" || LOAD_5MIN=""
    ROOT_AVAIL_KB="$(LC_ALL=C df --output=avail / 2>/dev/null | tail -1 | tr -d '[:space:]')" || ROOT_AVAIL_KB=""
    if [[ ! "$NPROC" =~ ^[1-9][0-9]{0,5}$ ||
          ! "$LOAD_5MIN" =~ ^[0-9]{1,6}(\.[0-9]{1,6})?$ ||
          ! "$ROOT_AVAIL_KB" =~ ^[0-9]{1,15}$ ]]; then
        ACFS_NIGHTLY_REASON=metrics
        log "DEFER: load/CPU/disk metrics unavailable or invalid; cannot establish safe update conditions"
        return 1
    fi
    LOAD_INT=$((10#${LOAD_5MIN%%.*}))
    ROOT_AVAIL_GB=$((10#$ROOT_AVAIL_KB / 1048576))
    if (( LOAD_INT >= NPROC )); then
        ACFS_NIGHTLY_REASON=load
        log "DEFER: 5-min load average ($LOAD_5MIN) >= nproc ($NPROC). System overloaded."
        return 1
    fi
    if (( ROOT_AVAIL_GB < 2 )); then
        ACFS_NIGHTLY_REASON=disk
        log "DEFER: Root filesystem has only ${ROOT_AVAIL_GB}GB free (need >= 2GB). Critically low."
        return 1
    fi
    ACFS_NIGHTLY_REASON=none
    log "OK: Load average $LOAD_5MIN < $NPROC cores; root has ${ROOT_AVAIL_GB}GB free"
}

# The updater's bootstrap runs even for --help. Bound that work separately from
# the real update, including descendants that keep captured output open after
# their parent exits. ACFS_NIGHTLY_HELP_TIMEOUT_SECONDS is 1..120 (default 15).
nightly_update_help() {
    local updater="$1" limit="${ACFS_NIGHTLY_HELP_TIMEOUT_SECONDS:-15}"
    local tool binary output status=0
    local -a binaries=()
    if [[ ! "$limit" =~ ^[1-9][0-9]{0,2}$ ]] || (( limit > 120 )); then
        log "ERROR: ACFS_NIGHTLY_HELP_TIMEOUT_SECONDS must be 1..120 seconds" >&2
        return 1
    fi
    for tool in timeout bash sleep cat; do
        if ! binary=$(system_binary_path "$tool"); then
            log "ERROR: system $tool is required for bounded updater option checks" >&2
            return 1
        fi
        binaries+=("$binary")
    done
    # Keep the guardian alive after TERM so timeout's KILL reaches the complete
    # process group, even if the updater exits while a child owns its output pipe.
    output=$("${binaries[0]}" --kill-after=1 -- "$limit" \
        "${binaries[1]}" --noprofile --norc -p -c '
            set +e
            set +m
            set -o pipefail
            guardian_sleep=$1
            guardian_cat=$2
            shift 2
            trap '\''trap "" HUP INT QUIT TERM; while :; do "$guardian_sleep" 1; done'\'' HUP INT QUIT TERM
            "$@" 2>&1 | "$guardian_cat" &
            probe_pid=$!
            probe_status=0
            wait "$probe_pid" || probe_status=$?
            exit "$probe_status"
        ' _ "${binaries[2]}" "${binaries[3]}" "$updater" --help </dev/null) || status=$?
    if (( status != 0 )); then
        [[ -z "$output" ]] || printf '%s\n' "$output" >&2
        log "ERROR: cannot inspect acfs-update options (probe exit $status; deadline ${limit}s); no update started" >&2
        return 1
    fi
    printf '%s\n' "$output"
}

NIGHTLY_STAGE="checking update resources"
for (( ACFS_NIGHTLY_ATTEMPT=1; ACFS_NIGHTLY_ATTEMPT<=NIGHTLY_MAX_RETRIES+1; ACFS_NIGHTLY_ATTEMPT++ )); do
    ACFS_NIGHTLY_LAST_ATTEMPT="$(date +%s)"
    ACFS_NIGHTLY_NEXT_RETRY=0
    if nightly_resources_ready; then
        ACFS_NIGHTLY_OUTCOME=running
        nightly_write_state
        break
    fi
    if [[ "$ACFS_NIGHTLY_SKIP_DATE" != "$NIGHTLY_DATE" ]]; then
        # Count distinct nights with a blocked pre-flight since the last fully
        # successful run, not retries or manual invocations on the same date.
        if (( ACFS_NIGHTLY_SKIPPED_NIGHTS < 999999 )); then
            ACFS_NIGHTLY_SKIPPED_NIGHTS=$((ACFS_NIGHTLY_SKIPPED_NIGHTS + 1))
        fi
        ACFS_NIGHTLY_SKIP_DATE="$NIGHTLY_DATE"
    fi
    if (( ACFS_NIGHTLY_FIRST_SKIP == 0 )); then
        ACFS_NIGHTLY_FIRST_SKIP="$ACFS_NIGHTLY_LAST_ATTEMPT"
    fi
    if (( ACFS_NIGHTLY_ATTEMPT > NIGHTLY_MAX_RETRIES )); then
        ACFS_NIGHTLY_OUTCOME=skipped
        nightly_write_state
        NIGHTLY_FINALIZED=true
        log "SKIP: retry budget exhausted; ${ACFS_NIGHTLY_SKIPPED_NIGHTS} skipped night(s) since last success. See acfs status."
        exit 0
    fi
    ACFS_NIGHTLY_OUTCOME=retrying
    ACFS_NIGHTLY_NEXT_RETRY=$((ACFS_NIGHTLY_LAST_ATTEMPT + NIGHTLY_RETRY_DELAY))
    nightly_write_state
    log "RETRY: checking load and disk again in ${NIGHTLY_RETRY_DELAY}s (attempt $((ACFS_NIGHTLY_ATTEMPT + 1))/$((NIGHTLY_MAX_RETRIES + 1)))"
    sleep "$NIGHTLY_RETRY_DELAY" 9>&-
done

# A retry window can span an hour. Re-read scope before cleanup and dispatch
# so narrowing the installation during the wait takes effect on this run.
if (( ACFS_NIGHTLY_ATTEMPT > 1 )); then
    NIGHTLY_STAGE="revalidating installation selection after resource wait"
    if [[ "$checkpoint_policy" == system-hint && ( -e "$HOME/.acfs/state.json" || -L "$HOME/.acfs/state.json" ) ]]; then
        ACFS_STATE_FILE="$HOME/.acfs/state.json"
        checkpoint_policy=bound
    fi
    nightly_validate_runtime_paths "$ACFS_HOME" "$ACFS_STATE_FILE" "$HOME" || exit 1
    refreshed_scope="$(nightly_read_checkpoint_scope "$ACFS_STATE_FILE" "$HOME" "$checkpoint_policy")" || exit 1
    if [[ "$nightly_scope" != legacy && "$refreshed_scope" == legacy ]]; then
        log "ERROR: saved module selection disappeared during pre-flight; refusing a broader update."
        exit 1
    fi
    nightly_scope="$refreshed_scope"
    if ! nightly_scope_includes acfs.nightly; then
        log "SKIP: acfs.nightly was removed from the installation during pre-flight."
        exit 0
    fi
fi

# ── Pre-flight 3: Low-risk cleanup if tight on space ──────
NIGHTLY_STAGE="preparing update storage"
if [[ "$ROOT_AVAIL_GB" -lt 5 ]]; then
    log "WARN: Disk below 5GB free (${ROOT_AVAIL_GB}GB). Running safe cleanup..."
    FREED=0

    # Clean old /tmp build artifacts (>7 days)
    # Note: || true after du pipeline guards against set -eo pipefail
    # killing the script if a file disappears between find and du (race).
    tmp_patterns=()
    if nightly_scope_includes lang.rust; then tmp_patterns+=("cargo-install*" "rustc*"); fi
    if nightly_scope_includes lang.nvm; then tmp_patterns+=("npm-*"); fi
    if nightly_scope_includes lang.bun; then tmp_patterns+=("bun-*"); fi
    cleanup_user="$(nightly_checkpoint_user "$HOME")" || exit 1
    for pattern in "${tmp_patterns[@]}"; do
        while IFS= read -r -d '' dir; do
            sz="$(du -sk "$dir" 2>/dev/null | cut -f1 || true)"
            sz="${sz:-0}"
            rm -rf "$dir" 2>/dev/null && FREED=$((FREED + sz)) && log "  Cleaned: $dir (${sz}KB)"
        done < <(find /tmp -maxdepth 1 -user "$cleanup_user" -name "$pattern" -mtime +7 -print0 2>/dev/null || true)
    done

    # Cargo registry cache if > 500MB
    CARGO_REGISTRY="$HOME/.cargo/registry/cache"
    if nightly_scope_includes lang.rust && [[ -d "$CARGO_REGISTRY" ]]; then
        REG_SIZE_KB="$(du -sk "$CARGO_REGISTRY" 2>/dev/null | cut -f1 || true)"
        REG_SIZE_KB="${REG_SIZE_KB:-0}"
        if [[ "$REG_SIZE_KB" -gt 512000 ]]; then
            rm -rf "$CARGO_REGISTRY" 2>/dev/null || true
            FREED=$((FREED + REG_SIZE_KB))
            log "  Cleaned: cargo registry cache (${REG_SIZE_KB}KB)"
        fi
    fi

    # Bun install cache if > 500MB
    BUN_CACHE="$HOME/.bun/install/cache"
    if nightly_scope_includes lang.bun && [[ -d "$BUN_CACHE" ]]; then
        BUN_SIZE_KB="$(du -sk "$BUN_CACHE" 2>/dev/null | cut -f1 || true)"
        BUN_SIZE_KB="${BUN_SIZE_KB:-0}"
        if [[ "$BUN_SIZE_KB" -gt 512000 ]]; then
            rm -rf "$BUN_CACHE" 2>/dev/null || true
            FREED=$((FREED + BUN_SIZE_KB))
            log "  Cleaned: bun install cache (${BUN_SIZE_KB}KB)"
        fi
    fi

    log "Cleanup freed ~$((FREED / 1024))MB"
fi

# ── Housekeeping: rotate this service's own logs (>30 days) ──
# Unconditional: one log accumulates per night, and until now it was only
# ever cleaned once the disk had already dropped below 5GB free.
while IFS= read -r -d '' f; do
    rm -f "$f" 2>/dev/null && log "  Rotated old nightly log: $f"
done < <(find "$LOG_DIR" -name "nightly-*.log" -mtime +30 -print0 2>/dev/null || true)

# ── Run acfs-update ───────────────────────────────────────
NIGHTLY_STAGE="locating acfs-update"
ACFS_UPDATE=""
update_candidates=(
    "$ACFS_HOME/bin/acfs-update"
)
if [[ "$ACFS_HOME" == "$HOME/.acfs" ]]; then
    update_candidates+=("$HOME/.local/bin/acfs-update")
    if [[ -n "${ACFS_BIN_DIR:-}" && "$ACFS_BIN_DIR" != "$ACFS_HOME/bin" && "$ACFS_BIN_DIR" != "$HOME/.local/bin" ]]; then
        update_candidates+=("${ACFS_BIN_DIR}/acfs-update")
    fi
fi
update_candidates+=("$ACFS_HOME/scripts/lib/update.sh")
if [[ "$ACFS_HOME" == "$HOME/.acfs" ]]; then
    update_candidates+=("/data/projects/agentic_coding_flywheel_setup/scripts/acfs-update")
fi

for candidate in "${update_candidates[@]}"; do
    if [[ -x "$candidate" ]]; then
        ACFS_UPDATE="$candidate"
        break
    fi
done

if [[ -z "$ACFS_UPDATE" ]]; then
    log "ERROR: acfs-update not found in any expected location"
    exit 1
fi

# By default, nightly updates skip ACFS self-update because many machines run
# from a deployed ~/.acfs tree instead of a git checkout. Opt in by setting
# ACFS_NIGHTLY_SELF_UPDATE=true in a systemd override or the unit environment.
NIGHTLY_UPDATE_ARGS=(--yes --quiet)
NIGHTLY_STAGE="checking acfs-update options"
if [[ "${ACFS_NIGHTLY_SELF_UPDATE:-false}" != "true" ]]; then
    # Only pass --no-self-update if this acfs-update supports it; older
    # acfs-update versions lack the flag and would error out on an unknown arg
    # (e.g. ACFS 0.1.0/0.5.0), which fails the whole nightly update.
    # Capture the help text first: under `set -o pipefail`, piping straight
    # into `grep -q` can fail spuriously (grep exits at the first match and
    # the help writer dies on SIGPIPE), which would silently re-enable
    # self-update on machines that must not self-update.
    if ! update_help="$(nightly_update_help "$ACFS_UPDATE" 9>&-)"; then
        exit 1
    fi
    if grep -q -- '--no-self-update' <<<"$update_help"; then
        NIGHTLY_UPDATE_ARGS+=(--no-self-update)
    fi
fi

log "Running: $ACFS_UPDATE ${NIGHTLY_UPDATE_ARGS[*]}"
log "---"

# Run update; capture exit code but don't fail the whole script
NIGHTLY_STAGE="running acfs-update"
set +e
"$ACFS_UPDATE" "${NIGHTLY_UPDATE_ARGS[@]}" 9>&-
UPDATE_RC=$?
set -e

ACFS_NIGHTLY_NEXT_RETRY=0
if [[ "$UPDATE_RC" -eq 0 ]]; then
    ACFS_NIGHTLY_OUTCOME=success
    ACFS_NIGHTLY_REASON=none
    ACFS_NIGHTLY_LAST_SUCCESS="$(date +%s)"
    ACFS_NIGHTLY_FIRST_SKIP=0
    ACFS_NIGHTLY_SKIP_DATE=-
    ACFS_NIGHTLY_SKIPPED_NIGHTS=0
else
    # Partial failure (2) is not full recovery; do not refresh success time.
    ACFS_NIGHTLY_OUTCOME=failed
    ACFS_NIGHTLY_REASON=update
fi
if ! nightly_write_state; then
    # Persistence must not turn a partial or failed updater result into an
    # unrelated status. A successful update still fails if health is unwritten.
    if (( UPDATE_RC != 0 )); then
        exit "$UPDATE_RC"
    fi
    exit 1
fi
NIGHTLY_FINALIZED=true

log "---"
if [[ "$UPDATE_RC" -eq 0 ]]; then
    log "=== Nightly update completed successfully ==="
elif [[ "$UPDATE_RC" -eq 2 ]]; then
    # acfs-update exit 2 = partial failure: most tools updated, a few failed
    # (issue #357). Distinct wording so "60 succeeded, 2 failed" is never read
    # as "the update failed".
    log "=== Nightly update PARTIALLY failed (exit 2): most tools updated, some failed -- see the acfs-update log ==="
else
    log "=== Nightly update FAILED (exit code $UPDATE_RC) ==="
fi

exit "$UPDATE_RC"
