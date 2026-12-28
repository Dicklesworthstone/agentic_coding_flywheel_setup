#!/bin/bash -p
# ============================================================
# ACFS Ubuntu Upgrade Resume Script
#
# This script is copied to /var/lib/acfs/ and executed after
# each reboot during the Ubuntu upgrade process.
#
# CRITICAL SAFETY: This script includes safeguards to prevent
# reboot loops. It checks actual system state, not just the
# state file, and disables itself when complete or on failure.
#
# Workflow:
# 1. Source libraries and acquire the shared upgrade lock
# 2. Check if already at target version (prevent loops)
# 3. Check if more upgrades needed
# 4. If complete: cleanup, disable service, launch continue_install.sh
# 5. If not complete: run next upgrade and trigger reboot
# 6. On failure: update MOTD with error, disable service, exit (NO reboot)
#
# This script is designed to be run by systemd on boot.
# ============================================================

builtin set -euo pipefail

# This entry point runs as root after reboot, before any recovered library can
# establish its own command-search policy. Match install.sh's trusted PATH and
# discard executable environment hooks before the first external command.
# A startup hook already executed by a caller's `bash script` cannot be undone;
# systemd and manual recovery should invoke /bin/bash -p (as the shebang does).
builtin export PATH=/usr/sbin:/usr/bin:/sbin:/bin
builtin unset BASH_ENV ENV LD_PRELOAD LD_LIBRARY_PATH LD_AUDIT LD_DEBUG LD_PROFILE
builtin unset DYLD_INSERT_LIBRARIES DYLD_LIBRARY_PATH DYLD_FRAMEWORK_PATH
builtin unset CURL_CA_BUNDLE SSL_CERT_FILE SSL_CERT_DIR REQUESTS_CA_BUNDLE GIT_SSL_CAINFO
# Lock possession and sourced-library markers are process-minted authority.
builtin unset ACFS_INSTALL_ATTEMPT ACFS_REPORT_INSTALL_OUTCOME RESUME_MANUAL_HANDOFF
builtin unset ACFS_UPGRADE_LOCK_FD _ACFS_UPGRADE_LOCK_FILE ACFS_LOCK_FD
builtin unset _ACFS_STATE_LOCKED _ACFS_STATE_LOCK_FILE _ACFS_STATE_LOCK_DEPTH _ACFS_STATE_SH_LOADED
while IFS= builtin read -r _acfs_resume_inherited_function; do
    if ! builtin unset -f -- "$_acfs_resume_inherited_function"; then
        builtin printf 'ERROR: Cannot discard inherited shell functions for upgrade recovery.\n' >&2
        builtin exit 1
    fi
done < <(builtin compgen -A function)
builtin unset _acfs_resume_inherited_function
builtin unalias -a 2>/dev/null || true

# Recovery is an explicit CLI operation, never an inherited environment flag.
# Parse before filesystem writes so --help and invalid arguments are inert.
parse_resume_args() {
    RESUME_RETARGET_UBUNTU=false
    RESUME_CONTINUE_INSTALL=false
    RESUME_HELP=false
    if [[ $# == 0 ]]; then return 0; fi
    if [[ $# == 1 ]]; then
        case "$1" in
            --retarget-ubuntu=26.04) RESUME_RETARGET_UBUNTU=true; return 0 ;;
            --continue-install) RESUME_CONTINUE_INSTALL=true; return 0 ;;
            --help|-h) RESUME_HELP=true; return 0 ;;
        esac
    fi
    printf 'Usage: upgrade_resume.sh [--continue-install | --retarget-ubuntu=26.04 | --help]\n' >&2
    return 2
}
parse_resume_args "$@" || exit "$?"
if [[ "$RESUME_HELP" == true ]]; then
    printf '%s\n' \
        'Usage: upgrade_resume.sh [--continue-install | --retarget-ubuntu=26.04]' \
        '--continue-install: run the saved installation in this terminal after Ubuntu has finished upgrading.' \
        'With no arguments: resume the saved upgrade under systemd.' \
        '--retarget-ubuntu=26.04: preserve and replan an existing checkpoint, then exit.' \
        'Requires current recovery libraries and a matching post-upgrade continuation.' \
        'Does not change APT sources, install packages, start services, or reboot.' \
        'Take a snapshot first. Review the new plan before restarting the resume service.'
    exit 0
fi

# Help and invalid-argument handling above remain usable without privilege.
if [[ "$EUID" != 0 || "$UID" != "$EUID" ]]; then
    printf 'ERROR: Upgrade recovery must run directly as root.\n' >&2
    exit 1
fi
umask 077
if [[ "$RESUME_CONTINUE_INSTALL" == true ]] && ! (exec 3<>/dev/tty) 2>/dev/null; then
    printf 'ERROR: --continue-install requires a controlling terminal. Reconnect with SSH and try again.\n' >&2
    exit 1
fi

# Validate the entire root-owned path before creating logs or sourcing saved
# executable context. The controlled directory itself may never be group- or
# world-writable. An ancestor may be sticky (such as /tmp, for fixtures) or
# group-writable by a system group without world write: stock Ubuntu ships
# /var/log as root:syslog 0775, and refusing it stranded every resume after
# the release-upgrade reboot. Pass "ancestor" as $2 when the path is only the
# container of a directory about to be created (the log parent's /var/log);
# the created directory is then checked as the controlled one. No environment
# path override exists.
resume_recovery_directory_safe() {
    local path="${1:-}" role="${2:-controlled}" parent owner group mode
    [[ "$path" == /* && "$path" != / && "$path" != */ && "$path" != *//* ]] || return 1
    [[ "$path" != *'/./'* && "$path" != */. && "$path" != *'/../'* && "$path" != */.. ]] || return 1
    parent="$path"
    while [[ -n "$parent" && "$parent" != / ]]; do
        [[ -d "$parent" && ! -L "$parent" ]] || return 1
        read -r owner group mode < <(/usr/bin/stat -c '%u %g %a' -- "$parent") || return 1
        [[ "$owner" == 0 && "$group" =~ ^[0-9]+$ && "$mode" =~ ^[0-7]{3,4}$ ]] || return 1
        if (( (8#$mode & 8#022) != 0 )); then
            [[ "$parent" != "$path" || "$role" == ancestor ]] || return 1
            if (( (8#$mode & 8#1000) == 0 )); then
                (( (8#$mode & 8#002) == 0 && group < 1000 )) || return 1
            fi
        fi
        parent="${parent%/*}"
    done
}

resume_recovery_file_safe() {
    local path="${1:-}" owner links mode
    [[ "$path" == /* && -f "$path" && ! -L "$path" ]] || return 1
    resume_recovery_directory_safe "${path%/*}" || return 1
    read -r owner links mode < <(/usr/bin/stat -c '%u %h %a' -- "$path") || return 1
    [[ "$owner" == 0 && "$links" == 1 && "$mode" =~ ^[0-7]{3,4}$ ]] || return 1
    (( (8#$mode & 8#022) == 0 )) || return 1
}

# Read one bounded, unambiguous checkpoint snapshot before any recovered code
# runs. A target_version substring is not authority to resume an OS upgrade.
# Python is already required by the reviewed EOL recovery path; do not install
# it here or fall back to a parser that silently accepts duplicate JSON keys.
resume_read_checkpoint() {
    local state_file="${1:-}"
    resume_recovery_file_safe "$state_file" || return 1
    [[ -x /usr/bin/python3 ]] || {
        printf 'ERROR: Python 3 is required to validate saved upgrade state.\n' >&2
        return 1
    }
    /usr/bin/python3 -I - "$state_file" <<'ACFS_RESUME_CHECKPOINT_PY'
import json
import math
import os
import re
import stat
import sys

LIMIT = 65536
STAGES = {
    "not_started", "initializing", "upgrading", "awaiting_reboot",
    "pre_upgrade_reboot", "resumed", "step_complete", "completed", "error",
}


def reject(*_):
    raise ValueError("invalid checkpoint")


def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            reject()
        result[key] = value
    return result


def identity(info):
    return (info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns,
            info.st_ctime_ns, info.st_uid, info.st_gid, info.st_mode, info.st_nlink)


try:
    fd = os.open(sys.argv[1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        before = os.fstat(fd)
        if (not stat.S_ISREG(before.st_mode) or before.st_uid != 0
                or before.st_nlink != 1 or before.st_mode & 0o022
                or not 0 < before.st_size <= LIMIT):
            reject()
        data = bytearray()
        while len(data) <= LIMIT:
            chunk = os.read(fd, min(16384, LIMIT + 1 - len(data)))
            if not chunk:
                break
            data.extend(chunk)
        if len(data) != before.st_size or identity(os.fstat(fd)) != identity(before):
            reject()
    finally:
        os.close(fd)
    state = json.loads(data.decode("utf-8"), object_pairs_hook=unique, parse_constant=reject)
    pending = [(state, 0)]
    nodes = 0
    while pending:
        value, depth = pending.pop()
        nodes += 1
        if depth > 48 or nodes > 16384:
            reject()
        if isinstance(value, dict):
            pending.extend((item, depth + 1) for item in value.values())
        elif isinstance(value, list):
            pending.extend((item, depth + 1) for item in value)
        elif isinstance(value, float) and not math.isfinite(value):
            reject()
    if (not isinstance(state, dict) or type(state.get("schema_version")) is not int
            or state["schema_version"] != 3):
        reject()
    upgrade = state.get("ubuntu_upgrade")
    if (not isinstance(upgrade, dict) or type(upgrade.get("enabled")) is not bool
            or not isinstance(upgrade.get("current_stage"), str)
            or upgrade["current_stage"] not in STAGES
            or not isinstance(upgrade.get("target_version"), str)
            or not re.fullmatch(r"[0-9]{2}\.(04|10)", upgrade["target_version"])):
        reject()
    if "install_handoff" in upgrade:
        handoff = upgrade["install_handoff"]
        if (not isinstance(handoff, dict) or set(handoff) != {"status", "attempt"}
                or upgrade["current_stage"] != "completed"
                or handoff["status"] not in ("awaiting", "running", "completed", "failed", "declined", "interrupted", "unconfirmed")
                or not isinstance(handoff["attempt"], str)):
            reject()
        if handoff["status"] == "awaiting":
            if handoff["attempt"] != "":
                reject()
        elif not re.fullmatch(r"install-attempt\.[A-Za-z0-9]{10}", handoff["attempt"]):
            reject()
    print(json.dumps(state, sort_keys=True, separators=(",", ":"), allow_nan=False))
except (OSError, ValueError, TypeError, RecursionError, OverflowError):
    print("ERROR: Saved upgrade checkpoint is unreadable, ambiguous, unsupported, or oversized; it was not changed.", file=sys.stderr)
    sys.exit(1)
ACFS_RESUME_CHECKPOINT_PY
}

resume_checkpoint_enabled() {
    jq -e '.ubuntu_upgrade.enabled == true and .ubuntu_upgrade.current_stage != "not_started"' \
        >/dev/null 2>&1 <<< "$1"
}

resume_initialize_log() {
    local parent="${ACFS_LOG%/*}"
    resume_recovery_directory_safe "${parent%/*}" ancestor || return 1
    if [[ ! -e "$parent" && ! -L "$parent" ]]; then
        /usr/bin/mkdir -m 700 -- "$parent" || return 1
    fi
    resume_recovery_directory_safe "$parent" || return 1
    if [[ ! -e "$ACFS_LOG" && ! -L "$ACFS_LOG" ]]; then
        (umask 077; set -C; : > "$ACFS_LOG") || return 1
    fi
    resume_recovery_file_safe "$ACFS_LOG"
}

# Normal resume must enforce the same trust boundary as explicit retargeting.
# Refuse before logging/MOTD/service changes when recovery inputs are unsafe.
resume_validate_inputs() {
    local file
    for file in "$ACFS_STATE_FILE" "$ACFS_LIB_DIR/state.sh" \
        "$ACFS_LIB_DIR/ubuntu_upgrade.sh" "$ACFS_CONTINUE_CONTEXT_FILE" \
        "$ACFS_RESUME_DIR/continue_install.sh"; do
        resume_recovery_file_safe "$file" || return 1
    done
    for file in "$ACFS_LIB_DIR/logging.sh" "$ACFS_LIB_DIR/progress.sh"; do
        if [[ -e "$file" || -L "$file" ]]; then
            resume_recovery_file_safe "$file" || return 1
            /bin/bash -n "$file" || return 1
        fi
    done
    if [[ -e "${ACFS_STATE_FILE}.lock" || -L "${ACFS_STATE_FILE}.lock" ]]; then
        resume_recovery_file_safe "${ACFS_STATE_FILE}.lock" || return 1
    fi
    for file in "$ACFS_LIB_DIR/state.sh" "$ACFS_LIB_DIR/ubuntu_upgrade.sh" \
        "$ACFS_CONTINUE_CONTEXT_FILE" "$ACFS_RESUME_DIR/continue_install.sh"; do
        /bin/bash -n "$file" || return 1
    done
}

# Constants
ACFS_RESUME_DIR="/var/lib/acfs"
ACFS_LIB_DIR="${ACFS_RESUME_DIR}/lib"
ACFS_LOG="/var/log/acfs/upgrade_resume.log"
ACFS_STATE_FILE="${ACFS_RESUME_DIR}/state.json"
ACFS_CONTINUE_CONTEXT_FILE="${ACFS_RESUME_DIR}/continue_context.env"
# The persisted target is authoritative. A default or ambient environment
# value must never authorize changing an existing host's requested release.
UBUNTU_TARGET_VERSION="26.04"
SERVICE_NAME="acfs-upgrade-resume"

# Do not let failed recovery write through a redirected log or execute a
# target-user-controlled library. Keep the evidence intact for manual repair.
if ! resume_validate_inputs || ! command -v jq >/dev/null 2>&1 \
    || ! RESUME_CHECKPOINT_SNAPSHOT=$(resume_read_checkpoint "$ACFS_STATE_FILE"); then
    printf 'ERROR: Recovery inputs or log paths are missing, unsafe, or invalid. No service, state, or MOTD changes were made.\n' >&2
    exit 1
fi
if [[ "$RESUME_RETARGET_UBUNTU" != true ]] && ! resume_checkpoint_enabled "$RESUME_CHECKPOINT_SNAPSHOT"; then
    printf 'ERROR: The saved checkpoint does not enable upgrade resumption. No recovery code or installation was started.\n' >&2
    exit 1
fi
if [[ "$RESUME_CONTINUE_INSTALL" == true ]] && ! jq -e '.ubuntu_upgrade.current_stage == "completed"' \
        >/dev/null <<< "$RESUME_CHECKPOINT_SNAPSHOT"; then
    printf 'ERROR: Ubuntu has not finished upgrading; --continue-install cannot start an upgrade or reboot.\n' >&2
    exit 1
fi
if ! resume_initialize_log; then
    printf 'ERROR: Recovery log path is unsafe or unavailable. No service, state, or MOTD changes were made.\n' >&2
    exit 1
fi

# Read target version from state file if available.
read_target_version_from_state() {
    local state_file="$1"
    [[ -f "$state_file" ]] || return 1
    command -v jq &>/dev/null || return 1
    # The resume state is JSON, not arbitrary text containing a target_version
    # substring. Reject damaged/missing state instead of inventing a target.
    jq -ser 'if length == 1 and (.[0] | type) == "object" then
        .[0].ubuntu_upgrade.target_version | strings | select(test("^[0-9]{2}\\.(04|10)$"))
        else empty end' \
        "$state_file" 2>/dev/null
}

# A numeric comparison is not a release-support policy. Old checkpoints must
# be explicitly recovered, not silently relabelled as a different target.
validate_resume_target() {
    case "${1:-}" in
        22.04|24.04|26.04) return 0 ;;
        *)
            log_error "Unsupported saved Ubuntu target. Review the upgrade state and explicitly select Ubuntu 26.04 LTS with the current installer; the target was not changed."
            return 1
            ;;
    esac
}

compute_version_num() {
    local version="$1"
    if [[ ! "$version" =~ ^([0-9]{2})\.(04|10)(\.[0-9]+)?$ ]]; then
        return 1
    fi

    local major="${BASH_REMATCH[1]}"
    local minor="${BASH_REMATCH[2]}"

    # Force base-10 parsing for the zero-prefixed April release number.
    printf "%d%02d" "$((10#$major))" "$((10#$minor))"
}

ubuntu_is_at_or_beyond_target_version() {
    local current_version="$1"
    local current_version_num target_version_num
    current_version_num=$(compute_version_num "$current_version") || return 1
    target_version_num=$(compute_version_num "$UBUNTU_TARGET_VERSION") || return 1
    [[ "$current_version_num" -ge "$target_version_num" ]]
}

state_target_version=$(jq -er '.ubuntu_upgrade.target_version' <<< "$RESUME_CHECKPOINT_SNAPSHOT")
UBUNTU_TARGET_VERSION="$state_target_version"
export UBUNTU_TARGET_VERSION

# Always derive the number after reading the stored target. Never allow a
# caller's stale numeric value to disagree with the persisted release string.
UBUNTU_TARGET_VERSION_NUM="$(compute_version_num "$UBUNTU_TARGET_VERSION" || printf '')"
if [[ ! "${UBUNTU_TARGET_VERSION_NUM:-}" =~ ^[0-9]+$ ]]; then
    UBUNTU_TARGET_VERSION_NUM=""
fi
export UBUNTU_TARGET_VERSION_NUM

# Logging function for this script
log() {
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] $*" | tee -a "$ACFS_LOG" || true
}

log_error() {
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] ERROR: $*" | tee -a "$ACFS_LOG" >&2 || true
}

load_continue_context() {
    resume_recovery_file_safe "$ACFS_CONTINUE_CONTEXT_FILE" || return 1
    /bin/bash -n "$ACFS_CONTINUE_CONTEXT_FILE" || return 1

    # An omitted field must not inherit another machine/user's environment.
    # The caller may have a local CONTINUE_INSTALL_ARGS array during retarget;
    # assign to it rather than unsetting it and exposing a shadowed global.
    CONTINUE_HOME=""
    CONTINUE_TARGET_USER=""
    CONTINUE_TARGET_HOME=""
    CONTINUE_ACFS_HOME=""
    CONTINUE_ACFS_STATE_FILE=""
    CONTINUE_ACFS_REF=""
    CONTINUE_REQUIRES_TTY=""
    CONTINUE_INSTALL_URL=""
    CONTINUE_INSTALL_ARGS=()
    # shellcheck source=/dev/null
    source "$ACFS_CONTINUE_CONTEXT_FILE" || return 1
}

# Administrative checkpoint-only recovery. Run in a subshell so the temporary
# target, context variables and lock trap cannot alter the normal dispatcher.
retarget_resume_checkpoint() {
    (
        [[ "$EUID" == 0 ]] || { log_error "Retargeting requires root"; return 1; }
        local old_target file current current_num remaining path_json snapshot now active
        local script="${ACFS_RESUME_DIR}/continue_install.sh"
        old_target=$(read_target_version_from_state "$ACFS_STATE_FILE") || return 1
        case "$old_target" in
            22.04|24.04|25.10|26.04) ;;
            *) log_error "Only a reviewed older LTS or legacy 25.10 target can be retargeted"; return 1 ;;
        esac
        for file in "$ACFS_STATE_FILE" "$ACFS_LIB_DIR/state.sh" \
            "$ACFS_LIB_DIR/ubuntu_upgrade.sh" "$ACFS_CONTINUE_CONTEXT_FILE" "$script"; do
            if ! resume_recovery_file_safe "$file"; then
                log_error "Recovery inputs must be root-owned, single-link regular files in trusted directories"
                return 1
            fi
        done
        # The new library refuses obsolete targets at source time. This is a
        # process-local requested target; the checkpoint is not yet changed.
        export UBUNTU_TARGET_VERSION=26.04 UBUNTU_TARGET_VERSION_NUM=2604
        # shellcheck source=/dev/null
        source "$ACFS_LIB_DIR/state.sh" || return 1
        # shellcheck source=/dev/null
        source "$ACFS_LIB_DIR/ubuntu_upgrade.sh" || return 1
        for function_name in ubuntu_validate_upgrade_versions ubuntu_calculate_upgrade_path \
            ubuntu_check_apt_state ubuntu_check_reboot_required state_update_with_args; do
            if ! declare -F "$function_name" >/dev/null; then
                log_error "Restore the current recovery libraries before retargeting"
                return 1
            fi
        done
        upgrade_acquire_lock || return 1
        trap 'upgrade_release_lock' EXIT
        # Use the actual persisted object as a compare-and-swap precondition
        # inside the state library's separate read/modify/write lock.
        snapshot=$(resume_read_checkpoint "$ACFS_STATE_FILE") || return 1
        snapshot=$(jq -ce '.ubuntu_upgrade' <<< "$snapshot") || return 1
        if [[ "$(jq -r '.target_version' <<< "$snapshot")" != "$old_target" ]]; then
            log_error "Upgrade target changed while acquiring the lock; no retarget was applied"
            return 1
        fi
        active=$(systemctl show --property=ActiveState --value acfs-continue-install.service 2>/dev/null) || {
            log_error "Cannot determine continuation status; no retarget was applied"
            return 1
        }
        case "$active" in inactive|failed) ;; *) log_error "Installer continuation is active or unresolved; no retarget was applied"; return 1 ;; esac
        current=$(ubuntu_get_version_string) || return 1
        current_num=$(compute_version_num "$current") || return 1
        ubuntu_validate_upgrade_versions "$current_num" 2604 || return 1
        ubuntu_check_apt_state || return 1
        ubuntu_check_reboot_required || return 1
        remaining=$(ubuntu_calculate_upgrade_path 2604) || return 1
        path_json=$(printf '%s' "$remaining" | jq -Rs 'split("\n") | map(select(length > 0))') || return 1

        # Never rewrite or re-interpret a generated continuation. Require its
        # saved argv to match and already skip the finished OS upgrade; older
        # kernel-only continuations need regeneration with the current installer.
        local -a CONTINUE_INSTALL_ARGS=()
        local declaration rendered="" arg has_skip=false assignments=0 matches=0 line
        load_continue_context || return 1
        declaration=$(declare -p CONTINUE_INSTALL_ARGS) || return 1
        [[ "$declaration" == 'declare -a '* ]] || return 1
        for arg in "${CONTINUE_INSTALL_ARGS[@]}"; do
            [[ "$arg" != --skip-ubuntu-upgrade ]] || has_skip=true
            rendered+=" $(printf '%q' "$arg")"
        done
        [[ "$has_skip" == true ]] || { log_error "Continuation must be regenerated with --skip-ubuntu-upgrade before retargeting"; return 1; }
        /bin/bash -n "$script" || return 1
        while IFS= read -r line || [[ -n "$line" ]]; do
            [[ "$line" != INSTALL_ARGS=* ]] || assignments=$((assignments+1))
            [[ "$line" != "INSTALL_ARGS=(${rendered# })" ]] || matches=$((matches+1))
        done < "$script"
        [[ "$assignments" == 1 && "$matches" == 1 ]] || {
            log_error "Continuation arguments do not match saved context; no retarget was applied"
            return 1
        }
        # Already-retargeted checkpoints are a no-op, not another history entry.
        if [[ "$old_target" == 26.04 ]]; then
            log "Saved target is already Ubuntu 26.04; checkpoint unchanged"
            return 0
        fi
        now=$(date -Iseconds) || return 1
        if ! state_update_with_args '
            if .ubuntu_upgrade != $expected then error("upgrade state changed during retarget") else
                .ubuntu_upgrade as $previous |
                if (($previous.target_migrations // []) | type) != "array" then
                    error("invalid target migration history")
                elif $previous.install_handoff != null and $previous.install_handoff.status != "awaiting" then
                    error("installer handoff already attempted; reconcile it before requesting a separate upgrade")
                else
                    .ubuntu_upgrade.target_migrations = (($previous.target_migrations // []) + [{
                        from: $previous.target_version, to: "26.04", at: $now,
                        live_version: $current, previous: ($previous | del(.target_migrations))
                    }]) |
                    del(.ubuntu_upgrade.install_handoff) |
                    .ubuntu_upgrade.target_version = "26.04" |
                    .ubuntu_upgrade.upgrade_path = $path |
                    .ubuntu_upgrade.completed_upgrades = [] |
                    .ubuntu_upgrade.current_upgrade = null |
                    .ubuntu_upgrade.completed_at = null |
                    .ubuntu_upgrade.last_error = null |
                    .ubuntu_upgrade.current_stage = "initializing" |
                    .ubuntu_upgrade.enabled = true |
                    .ubuntu_upgrade.needs_reboot = false |
                    .ubuntu_upgrade.resume_after_reboot = false
                end
            end' --argjson expected "$snapshot" --argjson path "$path_json" \
            --arg current "$current" --arg now "$now"; then
            log_error "Could not persist the retargeted checkpoint; no upgrade or reboot was started"
            return 1
        fi
        log "Saved target changed to Ubuntu 26.04; previous checkpoint preserved in ubuntu_upgrade.target_migrations"
        log "Remaining release hops: ${remaining//$'\n'/ -> }"
        log "No upgrade was started. Review state, then run: sudo systemctl enable --now acfs-upgrade-resume"
    )
}

# Clean up the resume infrastructure on success.
# This uses strict path checks because it runs as root on boot; a bad rm -rf would be catastrophic.
cleanup_resume_files() {
    local expected_resume_dir="/var/lib/acfs"
    if [[ "${ACFS_RESUME_DIR:-}" != "$expected_resume_dir" ]]; then
        log_error "Refusing to clean up unexpected ACFS_RESUME_DIR: ${ACFS_RESUME_DIR:-<unset>} (expected: $expected_resume_dir)"
        return 1
    fi

    local script_path="${ACFS_RESUME_DIR}/upgrade_resume.sh"
    local lib_dir="${ACFS_RESUME_DIR}/lib"

    if [[ "$script_path" != "$expected_resume_dir/upgrade_resume.sh" ]]; then
        log_error "Refusing to remove unexpected resume script path: $script_path"
        return 1
    fi
    if [[ "$lib_dir" != "$expected_resume_dir/lib" ]]; then
        log_error "Refusing to remove unexpected lib dir path: $lib_dir"
        return 1
    fi

    rm -f -- "$script_path" 2>/dev/null || true
    rm -rf -- "$lib_dir" 2>/dev/null || true
}

# Cleanup function - disables the service to prevent loops
# NOTE: We do NOT call systemctl stop here because this script IS the running
# service. Calling stop would kill ourselves before completing cleanup.
cleanup_service() {
    log "Disabling ${SERVICE_NAME} service to prevent reboot loops..."
    systemctl disable "${SERVICE_NAME}.service" 2>/dev/null || true
    # DO NOT call systemctl stop - that would kill this running script!
}

# Update MOTD with failure message and instructions
update_motd_failure() {
    local error_msg="$1"
    local motd_file="/etc/update-motd.d/00-acfs-upgrade"

    # Security: This message will be embedded into a shell script. Prevent any
    # possibility of shell injection by normalizing to a single line and
    # using shell-escaped assignment when writing the MOTD script.
    error_msg="${error_msg//$'\r'/ }"
    error_msg="${error_msg//$'\n'/ }"
    error_msg="${error_msg//$'\t'/ }"

    # Truncate error message to fit box
    # Box content: "║  Error: " (10) + message + " ║" (2) = 64, so max = 52
    local max_len=52
    if [[ ${#error_msg} -gt $max_len ]]; then
        error_msg="${error_msg:0:49}..."
    fi
    local padded_err
    padded_err=$(printf "%-${max_len}s" "$error_msg")
    local padded_err_q
    padded_err_q=$(printf '%q' "$padded_err")

    cat > "$motd_file" << 'MOTD_SCRIPT'
#!/bin/bash
C='\033[0;31m'    # Red
Y='\033[1;33m'    # Yellow
B='\033[1m'       # Bold
N='\033[0m'       # Reset

echo ""
echo -e "${C}╔══════════════════════════════════════════════════════════════╗${N}"
echo -e "${C}║${N}           ${C}${B}*** ACFS UBUNTU UPGRADE FAILED ***${N}                ${C}║${N}"
echo -e "${C}╠══════════════════════════════════════════════════════════════╣${N}"
echo -e "${C}║${N}                                                              ${C}║${N}"
MOTD_SCRIPT

    # Add the error message with proper padding
    cat >> "$motd_file" << MOTD_ERROR
ERROR_MSG=${padded_err_q}
echo -e "\${C}║\${N}  \${Y}Error:\${N} \${ERROR_MSG}\${C}║\${N}"
MOTD_ERROR

    cat >> "$motd_file" << 'MOTD_FOOTER'
echo -e "${C}║${N}                                                              ${C}║${N}"
echo -e "${C}║${N}  ${B}TO RETRY (AFTER FIXING):${N}                                   ${C}║${N}"
echo -e "${C}║${N}    sudo systemctl enable --now acfs-upgrade-resume           ${C}║${N}"
echo -e "${C}║${N}                                                              ${C}║${N}"
echo -e "${C}║${N}  ${B}TO CHECK STATUS:${N}                                           ${C}║${N}"
echo -e "${C}║${N}    /var/lib/acfs/check_status.sh                             ${C}║${N}"
echo -e "${C}║${N}                                                              ${C}║${N}"
echo -e "${C}║${N}  ${B}TO VIEW LOGS:${N}                                              ${C}║${N}"
echo -e "${C}║${N}    sudo journalctl -t acfs -o cat -e                         ${C}║${N}"
echo -e "${C}║${N}    cat /var/log/acfs/upgrade_resume.log                      ${C}║${N}"
echo -e "${C}║${N}                                                              ${C}║${N}"
echo -e "${C}╚══════════════════════════════════════════════════════════════╝${N}"
echo ""
MOTD_FOOTER

    chmod +x "$motd_file"
}

# Remove MOTD
remove_motd() {
    rm -f /etc/update-motd.d/00-acfs-upgrade 2>/dev/null || true
}

# Replace the login message with the script on stdin, in one step. It survives
# a disconnected login.
publish_motd() {
    local motd=/etc/update-motd.d/00-acfs-upgrade candidate
    resume_recovery_directory_safe "${motd%/*}" || return 1
    candidate=$(mktemp "${motd%/*}/.acfs-handoff.XXXXXXXX") || return 1
    cat > "$candidate" || return 1
    chmod 0755 "$candidate" && mv -T -- "$candidate" "$motd" && resume_sync_file_and_parent "$motd"
}

# After the last reboot the installation runs by itself for about 20 minutes.
# Tell whoever logs in meanwhile, or they start a second one. The message asks
# systemd each time; continue_install.sh removes it after a success.
show_install_progress() {
    publish_motd << 'MOTD_INSTALL'
#!/bin/bash
# ACFS login message while the installation runs after an Ubuntu upgrade
if ! systemctl is-active --quiet acfs-continue-install.service; then
    printf '\nThe ACFS installation is no longer running. See how it ended:\n'
    printf '  sudo journalctl -t acfs -o cat -e\n\n'
    exit 0
fi
C=$'\033[0;36m'    # Cyan (borders)
Y=$'\033[1;33m'    # Yellow (title)
N=$'\033[0m'       # Reset
line() { printf '%s║%s  %s%-60s%s%s║%s\n' "$C" "$N" "${2:-}" "$1" "$N" "$C" "$N"; }

echo ""
echo "${C}╔══════════════════════════════════════════════════════════════╗${N}"
line "             >>> ACFS IS BEING INSTALLED <<<" "$Y"
echo "${C}╠══════════════════════════════════════════════════════════════╣${N}"
line ""
line "The Ubuntu upgrade is done. The installation started by"
line "itself and takes about 20 minutes. Do NOT start it again."
line "Follow it: sudo journalctl -t acfs -o cat -f"
line ""
echo "${C}╚══════════════════════════════════════════════════════════════╝${N}"
echo ""
MOTD_INSTALL
}

# Update state to mark upgrade as complete
mark_state_complete() {
    if [[ -f "$ACFS_STATE_FILE" ]] && command -v jq &>/dev/null; then
        if jq -e '.ubuntu_upgrade | .current_stage == "completed" and .completed_at != null
                and .needs_reboot == false and .resume_after_reboot == false and .current_upgrade == null' \
                "$ACFS_STATE_FILE" >/dev/null; then
            return 0
        fi
        local tmp_file=""
        local completed_at=""
        tmp_file="$(mktemp "${ACFS_STATE_FILE}.tmp.XXXXXX" 2>/dev/null)" || tmp_file=""

        if [[ -z "$tmp_file" ]]; then
            log_error "mktemp failed; cannot persist completion"
            return 1
        fi

        completed_at="$(date -Iseconds)"
        if jq --arg now "$completed_at" '
            .ubuntu_upgrade.current_stage = "completed" |
            .ubuntu_upgrade.completed_at = $now |
            .ubuntu_upgrade.needs_reboot = false |
            .ubuntu_upgrade.resume_after_reboot = false |
            .ubuntu_upgrade.current_upgrade = null
        ' "$ACFS_STATE_FILE" > "$tmp_file" 2>/dev/null; then
            if mv "$tmp_file" "$ACFS_STATE_FILE" 2>/dev/null; then
                log "State updated to 'completed'"
            else
                rm -f "$tmp_file" 2>/dev/null || true
                log_error "Failed to write updated state file"
                return 1
            fi
        else
            rm -f "$tmp_file" 2>/dev/null || true
            log_error "Failed to update state file"
            return 1
        fi
    else
        log_error "Missing state file or jq; cannot persist completion"
        return 1
    fi
    return 0
}

# The upgrade lock serializes the foreground wrapper as well as boot dispatch.
# Save the claim before execution and reconcile only that attempt on recovery.
resume_sync_file_and_parent() {
    /usr/bin/python3 -I - "$1" <<'PY'
import os, sys
for path in (sys.argv[1], os.path.dirname(sys.argv[1])):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)
PY
}

resume_set_handoff() {
    local status="$1" attempt="$2"
    # This ledger belongs to boot recovery, independently of the account or
    # home retained for the installation that will follow.
    if ! TARGET_USER=root TARGET_HOME=/root state_update_with_args '
        if .ubuntu_upgrade.enabled == true and .ubuntu_upgrade.current_stage == "completed"
            and .ubuntu_upgrade.install_handoff == $previous then
            .ubuntu_upgrade.install_handoff = {status: $status, attempt: $attempt}
        else error("upgrade handoff changed") end
    ' --argjson previous "$handoff" --arg status "$status" --arg attempt "$attempt"; then
        log_error "Could not record installer handoff ($status); preserving recovery files"
        return 1
    fi
    # The claim must survive power loss before any installer process runs.
    resume_sync_file_and_parent "$ACFS_STATE_FILE" || return 1
    handoff=$(jq -cn --arg status "$status" --arg attempt "$attempt" '{status:$status,attempt:$attempt}')
}

resume_handoff_outcome() {
    local attempt="$1" directory="$ACFS_RESUME_DIR/$1" outcome="$ACFS_RESUME_DIR/$1/outcome"
    [[ "$attempt" =~ ^install-attempt\.[[:alnum:]]{10}$ ]] || return 1
    resume_recovery_directory_safe "$directory" || return 1
    [[ "$(/usr/bin/stat -c '%a' -- "$directory")" == 700 ]] || return 1
    if [[ ! -e "$outcome" && ! -L "$outcome" ]]; then
        printf 'missing\n'
    elif ! resume_recovery_file_safe "$outcome"; then
        return 1
    elif cmp -s "$outcome" <(printf 'completed\n'); then
        printf 'completed\n'
    elif cmp -s "$outcome" <(printf 'declined\n'); then
        printf 'declined\n'
    else
        return 1
    fi
}

show_install_handoff() {
    local message="${1:-Ubuntu upgrade complete. ACFS installation is waiting for confirmation.}"
    log "$message"
    log "Review the saved handoff: sudo /bin/bash -p /var/lib/acfs/upgrade_resume.sh --continue-install"
    # Only the two fixed messages from this dispatcher reach the MOTD.
    publish_motd < <(
        printf '%s\n' '#!/bin/bash'
        printf 'printf "%%s\\n" %q\n' "$message" 'To review or continue, run: sudo /bin/bash -p /var/lib/acfs/upgrade_resume.sh --continue-install'
    )
}

resume_manual_install() {
    local script="$1" handoff="$2" status attempt outcome active rc=0
    local unconfirmed_message="ACFS installer outcome is unconfirmed. Review the target installation checkpoint and logs before another install."
    status=$(jq -r '.status // "new"' <<< "$handoff") || return 1
    attempt=$(jq -r '.attempt // ""' <<< "$handoff") || return 1
    case "$status" in
        new)
            # The new producer always claims before running the installer. An
            # absent claim on its completed OS checkpoint can safely be armed
            # after an interruption between OS completion and handoff creation.
            if [[ -z "$CONTINUE_REQUIRES_TTY" && "${current_stage:-}" == completed ]]; then
                show_install_handoff "Legacy Ubuntu checkpoint is complete. ACFS installation outcome is unknown. Review the target checkpoint and installer logs before another install." || return 1
                log_error "Cannot infer whether the previous installer already ran; preserving the checkpoint."
                return 1
            fi
            resume_set_handoff awaiting "" || return 1
            ;;
        completed)
            log "The saved installer handoff already completed."
            remove_motd
            return 0
            ;;
        running|unconfirmed|declined|failed|interrupted)
            # Acquiring the lock proves the previous foreground wrapper no
            # longer owns it. Check only its receipt before allowing a retry.
            if ! outcome=$(resume_handoff_outcome "$attempt"); then
                log_error "Invalid handoff receipt for $attempt; inspect recovery files before retrying."
                return 1
            fi
            if [[ "$outcome" == completed ]]; then
                resume_set_handoff completed "$attempt" || return 1
                remove_motd
                log "Recovered completed installer handoff; no second installation started."
                return 0
            fi
            if [[ "$status" == running || ( "$status" == unconfirmed && "$outcome" == declined ) ]]; then
                if [[ "$outcome" == missing ]]; then
                    # A legacy wrapper may have finished normally without
                    # ever supporting receipts. Its death cannot prove retry
                    # is safe, even after acquiring the abandoned claim.
                    if [[ -z "$CONTINUE_REQUIRES_TTY" ]]; then outcome=unconfirmed; else outcome=interrupted; fi
                fi
                resume_set_handoff "$outcome" "$attempt" || return 1
                if [[ "$outcome" == unconfirmed ]]; then
                    show_install_handoff "$unconfirmed_message" || return 1
                    return 1
                fi
                log "Previous installer handoff was $outcome. Review installation progress before retrying."
                show_install_handoff || return 1
                [[ "${RESUME_CONTINUE_INSTALL:-false}" != true ]]
                return
            fi
            if [[ "$status" == unconfirmed ]]; then
                # Older installers exit zero for both success and an aborted
                # resume. A completed target checkpoint may predate this run.
                show_install_handoff "$unconfirmed_message" || return 1
                return 1
            fi
            ;;
        awaiting) ;;
        *) log_error "Unknown installer handoff state; preserving recovery files"; return 1 ;;
    esac
    if [[ "${RESUME_CONTINUE_INSTALL:-false}" != true ]]; then
        show_install_handoff
        return
    fi

    # A previous unattended continuation could still be running. An error
    # querying systemd is not evidence the unit is idle.
    active=$(systemctl show --property=ActiveState --value acfs-continue-install.service) || return 1
    case "$active" in
        inactive|failed) ;;
        *) log_error "A continuation is active or unresolved ($active); retry when idle."; return 1 ;;
    esac
    local directory
    directory=$(mktemp -d "$ACFS_RESUME_DIR/install-attempt.XXXXXXXXXX") || return 1
    attempt="${directory##*/}"
    resume_set_handoff running "$attempt" || return 1
    # Start in a clean root environment, like the transient system service.
    # The generated wrapper restores its reviewed target/installation settings.
    /usr/bin/env -i PATH="$PATH" HOME=/root TERM="${TERM:-dumb}" \
        ACFS_INSTALL_ATTEMPT="$attempt" /bin/bash -p "$script" </dev/tty >/dev/tty 2>&1 || rc=$?
    if ! outcome=$(resume_handoff_outcome "$attempt"); then
        log_error "Invalid handoff receipt for $attempt; inspect recovery files before retrying."
        return 1
    fi
    case "$outcome" in
        completed)
            resume_set_handoff completed "$attempt" || return 1
            remove_motd
            log "Confirmed completion of the saved installer handoff (wrapper exit $rc)."
            return "$rc"
            ;;
        declined) status=declined ;;
        missing)
            case "$rc" in
                0) status=unconfirmed ;;
                *) if (( rc > 128 )); then status=interrupted; else status=failed; fi ;;
            esac
            ;;
    esac
    resume_set_handoff "$status" "$attempt" || return 1
    log "Installer handoff $status (wrapper exit $rc); retained $attempt."
    if [[ "$status" == unconfirmed ]]; then
        show_install_handoff "$unconfirmed_message" || return 1
        return 1
    fi
    show_install_handoff || return 1
    [[ "$status" == declined ]]
}

# Launch continue script using systemd-run for reliability
# nohup+background is unreliable when parent service exits
launch_continue_script() {
    local script="${ACFS_RESUME_DIR}/continue_install.sh"
    local unit="acfs-continue-install.service"
    if ! command -v systemd-run &>/dev/null || ! command -v systemctl &>/dev/null; then
        log_error "systemd is required for a durable installer continuation; no background fallback was started"
        return 1
    fi

    # A retry must not launch a second package manager or installer alongside
    # a previously accepted continuation. The fixed unit name also closes the
    # race if another caller starts it after this check.
    if systemctl is-active --quiet "$unit"; then
        log "Installer continuation is already running under $unit; not starting another copy"
        if [[ "${1:-}" == boot ]]; then show_install_progress || remove_motd; fi
        [[ "${RESUME_CONTINUE_INSTALL:-false}" != true ]]
        return
    fi

    if ! resume_recovery_file_safe "$script" || ! /bin/bash -n "$script"; then
        log_error "Missing, symlinked, or invalid continuation script: $script"
        log "Restore the recovery files from the same installer ref before retrying; original options will not be guessed"
        return 1
    fi
    if ! load_continue_context; then
        log_error "Cannot load the original continuation context; refusing to guess target-user settings"
        return 1
    fi

    local needs_tty=true arg handoff
    for arg in "${CONTINUE_INSTALL_ARGS[@]}"; do
        case "$arg" in --yes|-y) needs_tty=false ;; esac
    done
    if [[ -n "$CONTINUE_REQUIRES_TTY" && "$needs_tty" != "$CONTINUE_REQUIRES_TTY" ]]; then
        log_error "Saved confirmation policy conflicts with continuation arguments; refusing launch"
        return 1
    fi
    if [[ "$needs_tty" == true || -n "$CONTINUE_REQUIRES_TTY" ]]; then
        # Both generated files embed the same shell-quoted argument list.
        # Compare those saved bytes: re-rendering %q under a service's locale
        # can change the spelling of an unchanged non-ASCII path.
        local context_args="" script_args="" context_count=0 script_count=0
        while IFS= read -r arg || [[ -n "$arg" ]]; do
            if [[ "$arg" == CONTINUE_INSTALL_ARGS=* ]]; then
                context_args="${arg#CONTINUE_}"
                context_count=$((context_count+1))
            fi
        done < "$ACFS_CONTINUE_CONTEXT_FILE"
        while IFS= read -r arg || [[ -n "$arg" ]]; do
            if [[ "$arg" == INSTALL_ARGS=* ]]; then
                script_args="$arg"
                script_count=$((script_count+1))
            fi
        done < "$script"
        if [[ "$context_count" != 1 || "$script_count" != 1 || "$context_args" != "$script_args" ]]; then
            log_error "Continuation arguments do not match the saved review; preserving recovery files"
            return 1
        fi
    fi
    if [[ "$needs_tty" == true ]]; then
        RESUME_MANUAL_HANDOFF=true
        if [[ -z "$CONTINUE_REQUIRES_TTY" ]]; then
            log "Legacy continuation: the saved installer may not report its outcome. An unconfirmed zero exit requires review."
        fi
        handoff=$(jq -c '.ubuntu_upgrade.install_handoff' "$ACFS_STATE_FILE") || return 1
        resume_manual_install "$script" "$handoff"
        return
    fi
    if [[ "${RESUME_CONTINUE_INSTALL:-false}" == true || \
        "$(jq -r '.ubuntu_upgrade.install_handoff != null' <<< "${locked_checkpoint:-null}")" == true ]]; then
        log_error "Saved interactive handoff conflicts with unattended launch; refusing to replay"
        return 1
    fi

    if [[ "${1:-}" == boot ]]; then
        # An unattended installation must not be started a second time by
        # the enabled boot unit following an immediate reboot.
        cleanup_service
        boot_cleanup_pending=false
        show_install_progress || remove_motd
    fi
    log "Launching continue_install.sh to resume ACFS installation"
    local continue_home="${CONTINUE_HOME:-/root}"
    local -a continue_env_args=("--setenv=HOME=${continue_home}")

    if [[ -n "${CONTINUE_TARGET_USER:-}" ]]; then
        continue_env_args+=("--setenv=TARGET_USER=${CONTINUE_TARGET_USER}")
    fi
    if [[ -n "${CONTINUE_TARGET_HOME:-}" ]]; then
        continue_env_args+=("--setenv=TARGET_HOME=${CONTINUE_TARGET_HOME}")
    fi
    if [[ -n "${CONTINUE_ACFS_HOME:-}" ]]; then
        continue_env_args+=("--setenv=ACFS_HOME=${CONTINUE_ACFS_HOME}")
    fi
    if [[ -n "${CONTINUE_ACFS_STATE_FILE:-}" ]]; then
        continue_env_args+=("--setenv=ACFS_STATE_FILE=${CONTINUE_ACFS_STATE_FILE}")
    fi
    if [[ -n "${CONTINUE_ACFS_REF:-}" ]]; then
        continue_env_args+=("--setenv=ACFS_REF=${CONTINUE_ACFS_REF}")
    fi

    # Type=exec without --no-block waits for exec, NOT for the installation to
    # finish. This catches launch failures that a queued oneshot job conceals.
    # RuntimeMaxSec replaces the old oneshot's whole-install startup timeout.
    # Capture the launch result before logging: a full log disk must never
    # turn an accepted service into an attempted duplicate launch.
    systemctl reset-failed "$unit" 2>/dev/null || true
    local launch_output="" launch_status=0
    launch_output=$(systemd-run --collect --no-ask-password \
        --unit=acfs-continue-install \
        --description="ACFS Installation Continuation" \
        --property=Type=exec \
        --property=TimeoutStartSec=120 \
        --property=RuntimeMaxSec=7200 \
        --property=SyslogIdentifier=acfs \
        --property=StandardOutput=journal \
        --property=StandardError=journal \
        "${continue_env_args[@]}" \
        /bin/bash -p "$script" 2>&1) || launch_status=$?
    [[ -z "$launch_output" ]] || log "$launch_output" || true
    if [[ "$launch_status" -ne 0 ]]; then
        log_error "systemd could not start the installer continuation (status $launch_status); no background fallback was started"
        log "Inspect: journalctl -u acfs-continue-install; recovery files remain available"
        return 1
    fi

    log "ACFS continuation started under systemd; installation is still in progress"
    log "Follow it with: sudo journalctl -t acfs -o cat -f"
    return 0
}

# ============================================================
# MAIN EXECUTION STARTS HERE
# ============================================================

log "=== ACFS Upgrade Resume Starting ==="
log "Script: $0"
log "Current directory: $(pwd)"

if [[ "${RESUME_RETARGET_UBUNTU:-false}" == true ]]; then
    retarget_resume_checkpoint
    exit "$?"
fi

# Reject obsolete targets before sourcing a library that requires a reviewed
# LTS destination. Do not silently upgrade beyond the original request.
if [[ -z "$state_target_version" || -z "$UBUNTU_TARGET_VERSION_NUM" ]] \
    || ! validate_resume_target "$state_target_version"; then
    cleanup_service
    update_motd_failure "Invalid upgrade target - review state"
    exit 1
fi

# Acquire the SAME lock used by the upgrader before observing or completing
# the live host. os-release and a temporarily clean dpkg audit can otherwise
# become visible while a different process is still finishing the release.
# The completion/continuation path needs this lock just as much as a new hop.
if [[ ! -d "$ACFS_LIB_DIR" ]]; then
    log_error "Library directory not found: $ACFS_LIB_DIR"
    cleanup_service
    update_motd_failure "Library files missing"
    exit 1
fi

log "Sourcing libraries from $ACFS_LIB_DIR"

if [[ -f "$ACFS_LIB_DIR/logging.sh" ]]; then
    # shellcheck source=/dev/null
    if ! source "$ACFS_LIB_DIR/logging.sh"; then
        cleanup_service
        update_motd_failure "Logging library initialization failed"
        exit 1
    fi
fi

if [[ -f "$ACFS_LIB_DIR/state.sh" ]]; then
    # shellcheck source=/dev/null
    if ! source "$ACFS_LIB_DIR/state.sh"; then
        cleanup_service
        update_motd_failure "State library initialization failed"
        exit 1
    fi
else
    log_error "state.sh not found"
    cleanup_service
    update_motd_failure "state.sh missing"
    exit 1
fi

if [[ -f "$ACFS_LIB_DIR/ubuntu_upgrade.sh" ]]; then
    # shellcheck source=/dev/null
    if ! source "$ACFS_LIB_DIR/ubuntu_upgrade.sh"; then
        cleanup_service
        update_motd_failure "Upgrade library initialization failed"
        exit 1
    fi
else
    log_error "ubuntu_upgrade.sh not found"
    cleanup_service
    update_motd_failure "ubuntu_upgrade.sh missing"
    exit 1
fi

if ! declare -F ubuntu_validate_upgrade_versions >/dev/null \
    || ! declare -F ubuntu_configure_release_prompt >/dev/null; then
    log_error "The saved upgrade library predates the reviewed LTS policy; restore recovery files from the current installer before retrying"
    cleanup_service
    update_motd_failure "Saved upgrade library needs updating"
    exit 1
fi

if ! upgrade_acquire_lock; then
    log_error "Another Ubuntu upgrade process is already running"
    exit 1
fi
trap 'upgrade_release_lock' EXIT

# Re-read the entire checkpoint after acquiring the lock. Changes to enabled,
# stage, account, or history matter even if the target release stayed the same.
# Refusal must not disable another process's service or overwrite its evidence.
if ! locked_checkpoint=$(resume_read_checkpoint "$ACFS_STATE_FILE") \
    || [[ "$locked_checkpoint" != "$RESUME_CHECKPOINT_SNAPSHOT" ]] \
    || ! resume_checkpoint_enabled "$locked_checkpoint"; then
    log_error "Upgrade checkpoint changed or became invalid while acquiring the lock; review state before retrying"
    exit 1
fi
current_stage=$(jq -er '.ubuntu_upgrade.current_stage' <<< "$locked_checkpoint")

# ============================================================
# CRITICAL SAFETY CHECK #1: Are we already at target version?
# This prevents reboot loops if the state file is stale/wrong.
# ============================================================

# Get current Ubuntu version directly from the system (not state file)
if [[ -f /etc/os-release ]]; then
    # shellcheck disable=SC1091
    source /etc/os-release
    if [[ "${ID:-}" != ubuntu ]]; then
        log_error "Upgrade resume is only supported on Ubuntu"
        cleanup_service
        update_motd_failure "Host is not Ubuntu"
        exit 1
    fi
    CURRENT_UBUNTU_VERSION="${VERSION_ID:-unknown}"
else
    log_error "Cannot read /etc/os-release"
    CURRENT_UBUNTU_VERSION="unknown"
fi

log "Current Ubuntu version (from system): $CURRENT_UBUNTU_VERSION"
log "Target Ubuntu version: $UBUNTU_TARGET_VERSION"

# Apply the SAME source/destination policy as the executor before the early
# completion path. An EOL or unreviewed future release is not a successful
# no-op merely because its version number is larger than the target.
if ! current_version_num=$(compute_version_num "$CURRENT_UBUNTU_VERSION") \
    || ! ubuntu_validate_upgrade_versions "$current_version_num" "$UBUNTU_TARGET_VERSION_NUM"; then
    cleanup_service
    update_motd_failure "Unsupported host or target - review recovery"
    exit 1
fi

# A completed checkpoint cannot authorize replaying the OS upgrade on a host
# below its recorded target. This can indicate copied state or a restored VPS.
if [[ "$current_stage" == completed ]] && ! ubuntu_is_at_or_beyond_target_version "$CURRENT_UBUNTU_VERSION"; then
    log_error "Checkpoint says completed but the live OS has not reached its target; review recovery instead of replaying an upgrade"
    exit 1
fi

# Ubuntu catches up on its missed daily updates right after a boot. The package
# checks below would take that for a broken system.
ubuntu_wait_for_packages || true

# If we're already at target, we're DONE - clean up and exit
if ubuntu_is_at_or_beyond_target_version "$CURRENT_UBUNTU_VERSION"; then
    # os-release can change before package configuration finishes. Do not
    # launch the installer on a partially upgraded machine merely because
    # its release number now matches the target.
    package_audit=""
    if ! package_audit=$(dpkg --audit 2>&1) || [[ -n "${package_audit//[[:space:]]/}" ]]; then
        log_error "Target version reached but dpkg still requires recovery; refusing installer continuation"
        cleanup_service
        update_motd_failure "Package recovery required - run dpkg --audit"
        exit 1
    fi
    log "SUCCESS: Already at or beyond target version (current: $CURRENT_UBUNTU_VERSION, target: $UBUNTU_TARGET_VERSION)!"
    log "Cleaning up upgrade infrastructure..."

    if [[ "${RESUME_CONTINUE_INSTALL:-false}" == true ]]; then
        launch_continue_script
        exit "$?"
    fi

    # Leave the boot unit available until the final handoff is recoverable.
    # An unattended launch disables it immediately before submitting the
    # transient unit. Interactive dispatch first persists the login notice.
    boot_cleanup_pending=true
    ubuntu_restore_release_prompt || true
    # Update state to mark as complete (before removing files)
    export ACFS_STATE_FILE="${ACFS_RESUME_DIR}/state.json"
    if ! mark_state_complete; then
        cleanup_service
        update_motd_failure "Cannot persist completed upgrade state"
        exit 1
    fi

    if ! launch_continue_script boot; then
        if [[ "${RESUME_MANUAL_HANDOFF:-false}" != true ]]; then
            [[ "$boot_cleanup_pending" != true ]] || cleanup_service
            update_motd_failure "Installer continuation failed - retry manually"
        fi
        log_error "Keeping recovery files. Review the upgrade log; for terminal installation use sudo /bin/bash -p /var/lib/acfs/upgrade_resume.sh --continue-install"
        exit 1
    fi
    if [[ "$boot_cleanup_pending" == true ]]; then
        cleanup_service
    fi

    # The continuation is a detached service and may still source these
    # libraries. Do not remove its inputs or recovery evidence underneath it.
    log "Retaining resume files until the installer continuation finishes"

    log "=== Upgrade Resume Complete (target reached) ==="
    exit 0
fi

# Set state file location for resume context
export ACFS_STATE_FILE="${ACFS_STATE_FILE}"

# ============================================================
# Check current stage in state
# ============================================================

# Use the validated locked snapshot, not a second permissive read of the file.
log "Current stage from state file: $current_stage"

# A kernel-only reboot did not finish a release hop. Continue in this service
# using the live OS. The existing continuation may contain --skip-ubuntu-upgrade
# from an earlier hop; launching it here would bypass the remaining upgrades.
if [[ "$current_stage" == "pre_upgrade_reboot" ]]; then
    log "Kernel reboot completed; recomputing the pending release hop from the live OS"
fi

# Select the channel from the live source: LTS-to-LTS, or 25.10 recovery.
if ! ubuntu_configure_release_prompt; then
    cleanup_service
    update_motd_failure "Cannot configure release upgrade channel"
    exit 1
fi

# Mark that we've successfully resumed after reboot
log "Marking upgrade as resumed"
if ! state_upgrade_resumed; then
    cleanup_service
    update_motd_failure "Cannot persist resumed upgrade state"
    exit 1
fi

# ============================================================
# More upgrades needed - get next version from the LIVE host
# ============================================================

# Completion was checked against os-release above. The persisted path and
# completed-hop count are progress metadata, not authority to skip a release.
if ! remaining_path=$(ubuntu_calculate_upgrade_path "$UBUNTU_TARGET_VERSION_NUM") || [[ -z "$remaining_path" ]]; then
    log_error "No reviewed remaining upgrade path from $CURRENT_UBUNTU_VERSION to $UBUNTU_TARGET_VERSION"
    state_upgrade_set_error "No reviewed live-host upgrade path" || true
    cleanup_service
    update_motd_failure "No supported path - review recovery"
    exit 1
fi
next_version="${remaining_path%%$'\n'*}"
if ! next_version_num=$(compute_version_num "$next_version") \
    || ! current_version_num=$(compute_version_num "$CURRENT_UBUNTU_VERSION") \
    || [[ "$next_version_num" -le "$current_version_num" || "$next_version_num" -gt "$UBUNTU_TARGET_VERSION_NUM" ]]; then
    cleanup_service
    update_motd_failure "Non-advancing upgrade path - review state"
    exit 1
fi

log "Next upgrade target: $next_version"

# Update MOTD with progress
log "Updating MOTD with upgrade progress..."
upgrade_update_motd "Upgrading: $CURRENT_UBUNTU_VERSION → $next_version"

# Run preflight checks before continuing
log "Running preflight checks..."
package_audit=""
if ! package_audit=$(dpkg --audit 2>&1) || [[ -n "${package_audit//[[:space:]]/}" ]] || ! ubuntu_preflight_checks; then
    log_error "Preflight checks failed - cannot continue upgrade"
    state_upgrade_set_error "Preflight checks failed after reboot" || true
    cleanup_service
    update_motd_failure "Preflight checks failed"
    exit 1
fi

# ============================================================
# Perform the upgrade
# ============================================================

log "Starting upgrade from $CURRENT_UBUNTU_VERSION to $next_version"
if ! state_upgrade_start "$CURRENT_UBUNTU_VERSION" "$next_version"; then
    cleanup_service
    update_motd_failure "Cannot persist the next upgrade hop"
    exit 1
fi

if ! ubuntu_do_upgrade "$next_version"; then
    log_error "do-release-upgrade failed"
    state_upgrade_set_error "do-release-upgrade failed for $CURRENT_UBUNTU_VERSION → $next_version" || true

    # CRITICAL: Disable service to prevent reboot loop on failure
    cleanup_service
    update_motd_failure "do-release-upgrade failed"

    log "=== Upgrade Failed - Service Disabled ==="
    # DO NOT REBOOT - just exit
    exit 1
fi

# ============================================================
# Upgrade succeeded - prepare for reboot
# ============================================================

# A successful command exit is not proof that the requested release was
# installed. Never write a completed-hop checkpoint for a no-op or wrong hop.
installed_version="$(ubuntu_get_version_string)" || installed_version=""
installed_version_num="$(compute_version_num "$installed_version")" || installed_version_num=""
package_audit=""
if [[ "$installed_version_num" != "$next_version_num" ]] \
    || ! package_audit=$(dpkg --audit 2>&1) || [[ -n "${package_audit//[[:space:]]/}" ]]; then
    state_upgrade_set_error "Release upgrade did not finish the requested hop cleanly" || true
    cleanup_service
    update_motd_failure "Upgrade incomplete - inspect OS and dpkg"
    exit 1
fi

if ! state_upgrade_complete "$next_version"; then
    cleanup_service
    update_motd_failure "Cannot persist completed release hop"
    exit 1
fi
log "Upgrade to $next_version completed successfully"

if ! state_upgrade_needs_reboot; then
    cleanup_service
    update_motd_failure "Cannot persist reboot state"
    exit 1
fi
log "System needs reboot to complete upgrade"

# Update MOTD before reboot
upgrade_update_motd "Rebooting to complete upgrade to $next_version..."

# Trigger reboot (1 minute delay for user to read messages)
log "Triggering reboot in 1 minute..."
# Schedule synchronously: the legacy helper backgrounds shutdown and hides
# errors, which can strand a host with a checkpoint claiming a reboot is due.
if ! shutdown -r +1 "ACFS: Ubuntu upgrade requires reboot"; then
    state_upgrade_set_error "reboot_scheduling_failed" || true
    cleanup_service
    update_motd_failure "Reboot scheduling failed - review logs"
    exit 1
fi

log "=== Upgrade Resume Script Exiting (reboot pending) ==="
exit 0
