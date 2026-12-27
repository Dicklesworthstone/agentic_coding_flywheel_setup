#!/bin/bash
# ============================================================
# ACFS Update - Update All Components
# Updates system packages, agents, cloud CLIs, and stack tools
# ============================================================

set -euo pipefail

# Privileged updater execution must never search target-user or locally managed
# prefixes. Target-user commands receive their own explicit PATH later through
# update_run_in_target_context().
UPDATE_PRIVILEGED_PATH="/usr/sbin:/usr/bin:/sbin:/bin"
if [[ "$EUID" -eq 0 ]]; then
    export PATH="$UPDATE_PRIVILEGED_PATH"
fi

# Prevent interactive prompts during apt operations.
# NEEDRESTART_* suppress the post-upgrade "which services to restart?" TUI on
# Ubuntu 22.04+. Exporting alone is insufficient because `sudo` strips env by
# default — the apt calls below pass these vars inline via `env`, and
# update_prepare_apt_for_installers() also chmod-x's the apt hook itself.
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
export NEEDRESTART_SUSPEND=1

# ── single-instance guard ───────────────────────────────────────────────────
# Concurrent updates are a correctness hazard, not just a slow one: every run
# drives `cargo install --force` into the SAME $CARGO_HOME, so they contend on
# cargo's package-cache lock and race each other replacing binaries in
# ~/.cargo/bin, on top of duplicating all rustup/npm/installer work. Three
# overlapping runs were observed on one host, each independently reinstalling
# the same tools while the box became unreachable.
#
# Lock the resolved target home, not the invoking UID: root and the target
# user can otherwise update the same installation concurrently. An existing
# directory inode also avoids creating/truncating caller-selected /tmp files.
# Acquisition runs after home resolution but before repository discovery,
# self-update, logging, or any component update. Never proceed unlocked.

# `--help`/`-h` must always answer, even while another update holds the lock:
# argument parsing happens far below this point, so without this check a user
# asking for usage during a long run would get "skipping" instead of help.
_acfs_update_wants_lock() {
    local arg
    for arg in "$@"; do
        case "$arg" in
            --help | -h | --check-runtime) return 1 ;;
        esac
    done
    return 0
}

# Sourcing this library must not acquire a lock or terminate its caller.
_acfs_update_is_direct_run() {
    # `:-$0` so an interpreter without BASH_SOURCE cannot trip `set -u` here;
    # the fallback compares equal, i.e. defaults to guarding rather than to
    # silently skipping the lock.
    [[ "${BASH_SOURCE[0]:-$0}" == "$0" ]]
}

# Bootstrap rejects group/other-writable code. Pin the mask before any Git or
# filesystem writes so manual updates are safe even from a shell with umask
# 0002 (#515). Sourcing helper functions must preserve the caller's mask.
if _acfs_update_is_direct_run; then
    umask 0022
fi

_acfs_update_acquire_lock() {
    local target_home="${1:-}" flock_bin="" rc=0
    if [[ -z "$target_home" || "$target_home" != /* || ! -d "$target_home/." || "$target_home/." -ef / ]]; then
        printf 'acfs update: cannot resolve a non-root target home; refusing to update unlocked.\n' >&2
        return 1
    fi
    case "${ACFS_UPDATE_LOCK_WAIT:-0}" in
        0|1) ;;
        *) printf 'acfs update: ACFS_UPDATE_LOCK_WAIT must be 0 or 1.\n' >&2; return 1 ;;
    esac
    flock_bin="$(_update_early_system_binary_path flock)" || {
        printf 'acfs update: system flock is required; refusing to update unlocked.\n' >&2
        return 127
    }

    # Only an exec in this SAME process may reuse its open file description.
    # A child inherits descriptors too, but must contend independently rather
    # than start a nested update under its parent's lock. A marker alone is
    # never authority: check the descriptor's inode and call flock every time.
    if [[ "${_ACFS_UPDATE_LOCK_PID:-}" == "$BASHPID" ]]; then
        if [[ ! -d /proc/self/fd/9 || ! "$target_home/." -ef /proc/self/fd/9 ]]; then
            printf 'acfs update: inherited lock does not match the target home; refusing to continue.\n' >&2
            return 1
        fi
    else
        # The /. suffix requires directory traversal even if the path is
        # replaced with a FIFO/device while opening. Never open for writing.
        # Scope stderr to the group, not the exec builtin's permanent state.
        if ! { exec 9<"$target_home/."; } 2>/dev/null; then
            printf 'acfs update: cannot open the target home for locking; refusing to continue.\n' >&2
            return 1
        fi
    fi

    if "$flock_bin" -x -n -E 75 9; then
        rc=0
    else
        rc=$?
    fi
    if [[ "$rc" == 75 && "${ACFS_UPDATE_LOCK_WAIT:-0}" == 1 ]]; then
        printf 'acfs update: another update holds this target home; waiting for it to finish...\n' >&2
        if "$flock_bin" -x 9; then rc=0; else rc=$?; fi
    fi
    if [[ "$rc" != 0 ]]; then
        exec 9<&-
        if [[ "$rc" == 75 ]]; then
            printf 'acfs update: another update holds this target home; no update was performed.\n' >&2
            printf 'Set ACFS_UPDATE_LOCK_WAIT=1 to queue behind it.\n' >&2
            return 75
        fi
        printf 'acfs update: kernel lock acquisition failed; refusing to update unlocked.\n' >&2
        return 1
    fi
    # In particular, do not resume against a replacement home after waiting
    # for a lock on the old directory. No pathname write is used as a stamp.
    if [[ ! -d /proc/self/fd/9 || ! "$target_home/." -ef /proc/self/fd/9 ]]; then
        exec 9<&-
        printf 'acfs update: target home changed while acquiring its lock; refusing to continue.\n' >&2
        return 1
    fi
    export _ACFS_UPDATE_LOCK_PID="$BASHPID"
}

# Unlock explicitly before exiting, like the installer. A program the update
# started and left running, such as a tool's background server, inherited fd 9
# and would make every later update report that another one is active.
_acfs_update_release_lock() {
    [[ "${_ACFS_UPDATE_LOCK_PID:-}" == "$BASHPID" ]] || return 0
    local flock_bin=""
    if flock_bin="$(_update_early_system_binary_path flock)"; then
        "$flock_bin" -u 9 2>/dev/null || true
    fi
    { exec 9<&-; } 2>/dev/null || true
}

ACFS_VERSION="${ACFS_VERSION:-0.1.0}"
ACFS_REPO_OWNER="${ACFS_REPO_OWNER:-Dicklesworthstone}"
ACFS_REPO_NAME="${ACFS_REPO_NAME:-agentic_coding_flywheel_setup}"
ACFS_CHECKSUMS_REF="${ACFS_CHECKSUMS_REF:-main}"

_update_initial_existing_home() {
    local home_candidate="${1:-}"

    [[ -n "$home_candidate" ]] || return 1
    home_candidate="${home_candidate%/}"
    [[ -n "$home_candidate" ]] || return 1
    [[ "$home_candidate" == /* ]] || return 1
    [[ "$home_candidate" != "/" ]] || return 1
    [[ -d "$home_candidate" ]] || return 1
    printf '%s\n' "$home_candidate"
}

_update_early_system_binary_path() {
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

    for candidate in \
        "/usr/bin/$name" \
        "/bin/$name" \
        "/usr/sbin/$name" \
        "/sbin/$name"
    do
        [[ -x "$candidate" ]] || continue
        printf '%s\n' "$candidate"
        return 0
    done
    return 1
}

SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="$(cd "${BASH_SOURCE[0]%/*}" 2>/dev/null && pwd)" || {
        _update_dirname_bin="$(_update_early_system_binary_path dirname 2>/dev/null || true)"
        if [[ -n "$_update_dirname_bin" ]]; then
            SCRIPT_DIR="$(cd "$("$_update_dirname_bin" "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || SCRIPT_DIR=""
        fi
        unset _update_dirname_bin
    }
fi
if [[ -z "$SCRIPT_DIR" ]]; then
    printf 'ERROR: unable to resolve the acfs-update script directory\n' >&2
    return 1 2>/dev/null || exit 1
fi
_UPDATE_STATE_LIBRARY="$SCRIPT_DIR/state.sh"
_UPDATE_MANIFEST_INDEX="$SCRIPT_DIR/../generated/manifest_index.sh"

_update_early_current_user() {
    local current_user=""
    local id_bin=""
    local whoami_bin=""

    id_bin="$(_update_early_system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]]; then
        current_user="$("$id_bin" -un 2>/dev/null || true)"
    fi
    if [[ -z "$current_user" ]]; then
        whoami_bin="$(_update_early_system_binary_path whoami 2>/dev/null || true)"
        if [[ -n "$whoami_bin" ]]; then
            current_user="$("$whoami_bin" 2>/dev/null || true)"
        fi
    fi

    [[ -n "$current_user" ]] || return 1
    printf '%s\n' "$current_user"
}

_update_early_passwd_home_for_user() {
    local user="${1:-}"
    local passwd_entry=""
    local passwd_line=""
    local passwd_home=""
    local getent_bin=""

    [[ -n "$user" ]] || return 1
    getent_bin="$(_update_early_system_binary_path getent 2>/dev/null || true)"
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
    IFS=: read -r _ _ _ _ _ passwd_home _ <<< "$passwd_entry"
    _update_initial_existing_home "$passwd_home"
}

_update_early_runtime_home() {
    local explicit_home=""
    local env_home=""
    local runtime_home=""
    local current_user=""
    local target_user="${TARGET_USER:-}"

    explicit_home="$(_update_initial_existing_home "${TARGET_HOME:-}" 2>/dev/null || true)"
    env_home="$(_update_initial_existing_home "${HOME:-}" 2>/dev/null || true)"
    current_user="$(_update_early_current_user 2>/dev/null || true)"

    if [[ "$target_user" == "root" ]]; then
        printf '/root\n'
        return 0
    fi

    if [[ -n "$target_user" ]]; then
        [[ "$target_user" =~ ^[a-z_][a-z0-9._-]*$ ]] || return 1
        runtime_home="$(_update_early_passwd_home_for_user "$target_user" 2>/dev/null || true)"
        if [[ -n "$runtime_home" ]]; then
            printf '%s\n' "$runtime_home"
            return 0
        fi

        if [[ "$target_user" == "$current_user" ]]; then
            if [[ -n "$env_home" ]] && { [[ -z "$explicit_home" ]] || [[ "$env_home" == "$explicit_home" ]]; }; then
                printf '%s\n' "$env_home"
                return 0
            fi
            if [[ -n "$explicit_home" ]]; then
                printf '%s\n' "$explicit_home"
                return 0
            fi
        fi

        return 1
    fi

    if [[ -n "$explicit_home" && "$explicit_home" != "$env_home" ]]; then
        printf '%s\n' "$explicit_home"
        return 0
    fi

    if [[ -n "$env_home" ]]; then
        printf '%s\n' "$env_home"
        return 0
    fi

    if [[ -n "$current_user" ]]; then
        _update_early_passwd_home_for_user "$current_user"
        return $?
    fi

    if [[ -n "$explicit_home" ]]; then
        printf '%s\n' "$explicit_home"
        return 0
    fi

    return 1
}

_UPDATE_INITIAL_ENV_HOME="$(_update_initial_existing_home "${HOME:-}" 2>/dev/null || true)"
ACFS_INITIAL_ENV_HOME="${ACFS_INITIAL_ENV_HOME:-$_UPDATE_INITIAL_ENV_HOME}"
export ACFS_INITIAL_ENV_HOME
_UPDATE_EARLY_HOME="$(_update_early_runtime_home 2>/dev/null || true)"
if [[ -n "$_UPDATE_EARLY_HOME" ]]; then
    HOME="$_UPDATE_EARLY_HOME"
    export HOME
fi
if _acfs_update_is_direct_run && _acfs_update_wants_lock "$@"; then
    _acfs_update_acquire_lock "$_UPDATE_EARLY_HOME" || exit "$?"
fi
unset _UPDATE_EARLY_HOME

# Discover ACFS_REPO_ROOT: prefer a real git repo over the tarball install dir.
# On fleet machines, update.sh runs from ~/.acfs/scripts/lib/ (no .git) but
# the authoritative source repo lives at /data/projects/agentic_coding_flywheel_setup.
# Without this, self-update can't pull new code and deployed scripts go stale.
_acfs_discover_repo_root() {
    local script_root
    script_root="$(cd "$SCRIPT_DIR/../.." && pwd)"

    # If the script already lives inside a git repo, use it directly
    if [[ -d "$script_root/.git" ]]; then
        printf '%s\n' "$script_root"
        return 0
    fi

    # Search well-known locations for a git-based ACFS checkout
    local -a candidates=(
        "${ACFS_REPO_ROOT:-}"
        "/data/projects/agentic_coding_flywheel_setup"
        "/dp/agentic_coding_flywheel_setup"
    )
    if [[ -n "${HOME:-}" ]]; then
        candidates+=("$HOME/agentic_coding_flywheel_setup")
    fi
    for candidate in "${candidates[@]}"; do
        if [[ -d "$candidate/.git" ]] && [[ -f "$candidate/scripts/lib/update.sh" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    # Fallback: use script-relative root. If this is not a git checkout,
    # self-update turns it into one only when it is the runtime folder itself
    # or the caller asks for it with --bootstrap-self-update.
    printf '%s\n' "$script_root"
}
ACFS_REPO_ROOT="$(_acfs_discover_repo_root)"

# Track if self-update already ran (prevents re-exec loops)
ACFS_SELF_UPDATE_DONE="${ACFS_SELF_UPDATE_DONE:-false}"

# A fetched-runtime fallback selects one immutable revision for this run.
# Do not inherit a previous invocation's selection from the environment.
_ACFS_RUNTIME_SOURCE_REF=""
# Established only by validating a private generation, never by an exported
# selection marker. Keep the source revision through every later deployment.
_ACFS_BOOTSTRAP_ROOT=""
_ACFS_BOOTSTRAP_REF=""
# Only the in-process forced repair may constrain Antigravity installer probes.
_UPDATE_ANTIGRAVITY_REPAIR_BIN=""

if [[ -f "$ACFS_REPO_ROOT/VERSION" ]]; then
    ACFS_VERSION="$(cat "$ACFS_REPO_ROOT/VERSION" 2>/dev/null || echo "$ACFS_VERSION")"
fi

# Build display version: v0.7.0+a7598d0 (with short commit hash when available)
_acfs_short_hash=""
if command -v git &>/dev/null && [[ -d "$ACFS_REPO_ROOT/.git" ]]; then
    _acfs_short_hash=$(git -C "$ACFS_REPO_ROOT" rev-parse --short HEAD 2>/dev/null) || true
fi
if [[ -n "$_acfs_short_hash" ]]; then
    ACFS_VERSION_DISPLAY="v${ACFS_VERSION}+${_acfs_short_hash}"
else
    ACFS_VERSION_DISPLAY="v${ACFS_VERSION}"
fi
unset _acfs_short_hash

# Colors - respect NO_COLOR standard (https://no-color.org/)
# Related: bd-39ye
if [[ -z "${NO_COLOR:-}" ]] && [[ -t 2 ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[0;33m'
    CYAN='\033[0;36m'
    BOLD='\033[1m'
    DIM='\033[2m'
    NC='\033[0m'
else
    RED=''
    GREEN=''
    YELLOW=''
    CYAN=''
    BOLD=''
    DIM=''
    NC=''
fi

# Counters
SUCCESS_COUNT=0
SKIP_COUNT=0
FAIL_COUNT=0
# Backoff prevents another attempt but leaves a previous verification failure
# unresolved. Keep its skip accounting separate from new command failures.
BACKOFF_COUNT=0
UPDATE_BACKOFF_FAILURES=()
UPDATE_LAST_COMMAND_OUTPUT=""

# Per-tool version holds (issue #357). A held tool is skipped by every
# verified-installer path and reported (never silently) in the summary.
HELD_COUNT=0
UPDATE_HELD_TOOLS=()
# Distinguished exit codes returned from inside the verified-installer choke
# point so run_cmd and the wrapper functions can identify deliberate holds and
# deferred verification failures. Chosen well away from common tool exit codes.
UPDATE_EXIT_HELD=93
UPDATE_EXIT_ROLLBACK_BACKOFF=94
# Internal result from verification BEFORE execution, not an installer exit.
UPDATE_EXIT_CHECKSUM=95
UPDATE_PIN_FAILURES=()
UPDATE_LAST_HOLD_DETAILS=""
UPDATE_LAST_HOLD_TOOL=""
UPDATE_LAST_BACKOFF_DETAILS=""
# Only an in-process current-release check can report an installation no-op.
UPDATE_LAST_CURRENT_DETAILS=""
# Post-install smoke verdict (issue #378): healthy | unsupported | broken.
UPDATE_LAST_SMOKE_VERDICT=""
UPDATE_LAST_SMOKE_DETAIL=""

# Flags
UPDATE_APT=true
# Runtime-only maintenance can update Go's package without a system upgrade.
# An explicit --no-apt still disables that targeted package operation.
UPDATE_GO_PACKAGES=true
# Shell-only maintenance may update an apt-owned TUI without a system upgrade.
UPDATE_TUI_PACKAGES=true
UPDATE_APT_INDEX_READY=false
UPDATE_AGENTS=true
UPDATE_CLOUD=true
UPDATE_RUNTIME=true
UPDATE_STACK=true
UPDATE_SHELL=true
UPDATE_SELF=true
BOOTSTRAP_SELF_UPDATE=false
REPAIR_RUNTIME=false
CHECK_RUNTIME=false
FORCE_MODE=false
DRY_RUN=false
VERBOSE=false
QUIET=false
YES_MODE=false
ABORT_ON_FAILURE=false
REBOOT_REQUIRED=false

# Installation scope is loaded from the resolved target's state, never from
# exported selectors. Keep one validated snapshot across self-update and all
# component dispatch in this process.
UPDATE_MODULE_SELECTION_READY=false
UPDATE_DISTRO_FAMILY=""
declare -gA UPDATE_MODULE_FAMILIES=()

# Logging
_UPDATE_DEFAULT_LOG_DIR="${HOME:-/tmp}/.acfs/logs/updates"
_UPDATE_EXPLICIT_LOG_DIR="${UPDATE_LOG_DIR:-}"
UPDATE_LOG_DIR="${UPDATE_LOG_DIR:-$_UPDATE_DEFAULT_LOG_DIR}"
UPDATE_LOG_FILE=""
UPDATE_TMPDIR_SWITCH_NOTE=""

# Version tracking
declare -gA VERSION_BEFORE=()
declare -gA VERSION_AFTER=()

update_is_read_only_mode() {
    [[ "${DRY_RUN:-false}" == "true" ]]
}

update_sanitize_abs_nonroot_path() {
    local path_value="${1:-}"

    [[ -n "$path_value" ]] || return 1
    path_value="${path_value%/}"
    [[ -n "$path_value" ]] || return 1
    [[ "$path_value" == /* ]] || return 1
    [[ "$path_value" != "/" ]] || return 1
    printf '%s\n' "$path_value"
}

update_validate_bin_dir_for_home() {
    local bin_dir="${1:-}"
    local base_home="${2:-}"
    local passwd_line=""
    local passwd_home=""
    local hinted_home=""

    bin_dir="$(update_sanitize_abs_nonroot_path "$bin_dir" 2>/dev/null || true)"
    [[ -n "$bin_dir" ]] || return 1
    base_home="$(update_existing_home "$base_home" 2>/dev/null || true)"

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
    hinted_home="${hinted_home%/}"
    if [[ "$hinted_home" != /* ]] || [[ "$hinted_home" == "/" ]]; then
        hinted_home=""
    fi
    if [[ -n "$hinted_home" ]] && [[ -n "$base_home" ]] && [[ "$hinted_home" != "$base_home" ]]; then
        return 1
    fi

    while IFS= read -r passwd_line; do
        passwd_home="$(update_passwd_home_from_entry "$passwd_line" 2>/dev/null || true)"
        passwd_home="$(update_existing_home "$passwd_home" 2>/dev/null || true)"
        [[ -n "$passwd_home" ]] || continue
        [[ -n "$base_home" && "$passwd_home" == "$base_home" ]] && continue
        if [[ "$bin_dir" == "$passwd_home" || "$bin_dir" == "$passwd_home/"* ]]; then
            return 1
        fi
    done < <(update_getent_passwd_entry 2>/dev/null || true)

    printf '%s\n' "$bin_dir"
}

# ============================================================
# Path Setup
# ============================================================

ensure_path() {
    local dir
    local to_add=()
    local system_path_prefix="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
    local current_path="${PATH:-$system_path_prefix}"
    local seen_path=":$current_path:"
    local sanitized_primary_bin=""
    local _primary_bin=""

    if [[ "$EUID" -eq 0 ]]; then
        export PATH="$UPDATE_PRIVILEGED_PATH"
        return 0
    fi

    sanitized_primary_bin="$(update_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "${HOME:-}" 2>/dev/null || true)"
    _primary_bin="${sanitized_primary_bin:-$HOME/.local/bin}"

    for dir in \
        "$_primary_bin" \
        "$HOME/.local/bin" \
        "$HOME/.acfs/bin" \
        "$HOME/.bun/bin" \
        "$HOME/.cargo/bin" \
        "$HOME/.atuin/bin" \
        "$HOME/go/bin" \
        "$HOME/google-cloud-sdk/bin" \
        "/usr/local/sbin" \
        "/usr/local/bin" \
        "/usr/sbin" \
        "/usr/bin" \
        "/sbin" \
        "/bin" \
        "/snap/bin"; do
        [[ -d "$dir" ]] || continue
        case "$seen_path" in
            *":$dir:"*) ;;
            *)
                to_add+=("$dir")
                seen_path="${seen_path}${dir}:"
                ;;
        esac
    done

    if [[ ${#to_add[@]} -gt 0 ]]; then
        local prefix
        prefix=$(IFS=:; echo "${to_add[*]}")
        export PATH="$prefix${current_path:+:$current_path}"
    fi
}

update_stack_agent_mail_helpers_loaded() {
    declare -f _stack_agent_mail_cli_path >/dev/null 2>&1 \
        && declare -f _stack_repair_agent_mail_cli_symlink >/dev/null 2>&1 \
        && declare -f _stack_configure_agent_mail_service >/dev/null 2>&1 \
        && declare -f _stack_wait_for_agent_mail_health >/dev/null 2>&1
}

update_clear_stack_agent_mail_helpers() {
    unset -f _stack_agent_mail_cli_path \
        _stack_repair_agent_mail_cli_symlink \
        _stack_configure_agent_mail_service \
        _stack_wait_for_agent_mail_health 2>/dev/null || true
}

update_source_stack_lib() {
    local runtime_acfs_home=""
    local candidate=""
    local -a candidates=()

    if update_stack_agent_mail_helpers_loaded; then
        return 0
    fi

    runtime_acfs_home="$(update_runtime_acfs_home 2>/dev/null || true)"
    if [[ -n "$_ACFS_BOOTSTRAP_ROOT" ]]; then
        candidates=("$_ACFS_BOOTSTRAP_ROOT/scripts/lib/stack.sh")
    else
        candidates+=("$SCRIPT_DIR/stack.sh")
        [[ -n "$runtime_acfs_home" ]] && candidates+=("$runtime_acfs_home/scripts/lib/stack.sh")
        candidates+=(
            "$ACFS_REPO_ROOT/scripts/lib/stack.sh"
            "/data/projects/agentic_coding_flywheel_setup/scripts/lib/stack.sh"
            "/dp/agentic_coding_flywheel_setup/scripts/lib/stack.sh"
        )
    fi

    for candidate in "${candidates[@]}"; do
        [[ -n "$candidate" && -r "$candidate" ]] || continue
        update_clear_stack_agent_mail_helpers
        # shellcheck source=stack.sh
        if source "$candidate"; then
            if update_stack_agent_mail_helpers_loaded; then
                log_to_file "Loaded stack.sh from $candidate"
                return 0
            fi
            log_to_file "Ignoring stack.sh from $candidate: missing Agent Mail service helpers"
        else
            log_to_file "Ignoring stack.sh from $candidate: source failed"
        fi
    done

    update_clear_stack_agent_mail_helpers
    echo "Stack library not found in deployed or repo paths" >&2
    return 1
}

update_preferred_user_bin_dir() {
    local state_file=""
    local bin_dir=""
    local target_user=""
    local target_home=""
    local current_user=""
    local current_state_file=""
    local acfs_home_state_file=""
    local target_state_file=""
    local explicit_bin_dir=""
    local explicit_state_file=""
    local sanitized_acfs_home=""

    target_user="$(update_target_user)"
    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    explicit_bin_dir="$(update_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$target_home" 2>/dev/null || true)"
    if [[ -n "$explicit_bin_dir" ]]; then
        printf '%s\n' "$explicit_bin_dir"
        return 0
    fi

    current_user="$(update_current_user)"
    explicit_state_file="$(update_sanitize_abs_nonroot_path "${ACFS_STATE_FILE:-}" 2>/dev/null || true)"
    sanitized_acfs_home="$(update_sanitize_abs_nonroot_path "${ACFS_HOME:-}" 2>/dev/null || true)"
    [[ -n "$sanitized_acfs_home" ]] && acfs_home_state_file="$sanitized_acfs_home/state.json"
    [[ -n "$target_home" ]] && target_state_file="$target_home/.acfs/state.json"
    if [[ "$target_user" == "$current_user" ]] && [[ -n "${HOME:-}" ]] && [[ "${HOME}" == /* ]] && [[ "${HOME}" != "/" ]]; then
        current_state_file="$HOME/.acfs/state.json"
    fi

    for state_file in \
        "$explicit_state_file" \
        "$acfs_home_state_file" \
        "$target_state_file" \
        "$current_state_file" \
        "/var/lib/acfs/state.json"; do
        [[ -n "$state_file" && -f "$state_file" ]] || continue

        bin_dir="$(update_read_state_string_from_file "$state_file" "bin_dir" 2>/dev/null || true)"

        bin_dir="$(update_validate_bin_dir_for_home "$bin_dir" "$target_home" 2>/dev/null || true)"
        if [[ -n "$bin_dir" ]]; then
            printf '%s\n' "$bin_dir"
            return 0
        fi
    done

    if [[ -n "$target_home" ]]; then
        printf '%s\n' "$target_home/.local/bin"
        return 0
    fi

    return 1
}

update_read_state_string_from_file() {
    local state_file="${1:-}"
    local key="${2:-}"
    local value=""
    local jq_bin=""
    local sed_bin=""
    local head_bin=""

    [[ -f "$state_file" ]] || return 1
    [[ "$key" =~ ^[A-Za-z0-9_-]+$ ]] || return 1

    jq_bin="$(update_system_binary_path jq 2>/dev/null || true)"
    if [[ -n "$jq_bin" ]]; then
        value="$("$jq_bin" -r --arg key "$key" '.[$key] // empty' "$state_file" 2>/dev/null || true)"
        value="${value%%$'\n'*}"
    fi

    if [[ -z "$value" ]]; then
        sed_bin="$(update_system_binary_path sed 2>/dev/null || true)"
        head_bin="$(update_system_binary_path head 2>/dev/null || true)"
        if [[ -n "$sed_bin" && -n "$head_bin" ]]; then
            value="$("$sed_bin" -n "s/.*\"${key}\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$state_file" 2>/dev/null | "$head_bin" -n 1 || true)"
        elif [[ -n "$sed_bin" ]]; then
            value="$("$sed_bin" -n "s/.*\"${key}\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$state_file" 2>/dev/null || true)"
            value="${value%%$'\n'*}"
        fi
    fi

    [[ -n "$value" ]] && [[ "$value" != "null" ]] || return 1
    printf '%s\n' "$value"
}

update_default_user_bin_dir() {
    local target_user=""
    local target_home=""

    target_user="$(update_target_user)"
    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    if [[ -n "$target_home" ]]; then
        printf '%s\n' "$target_home/.local/bin"
        return 0
    fi

    return 1
}

update_runtime_primary_bin_dir() {
    local primary_bin=""
    local target_user_raw="${TARGET_USER:-}"
    local target_user=""
    local current_user=""
    local target_home=""
    local runtime_home=""

    target_user="$(update_target_user 2>/dev/null || true)"
    current_user="$(update_current_user)"
    if [[ -n "$target_user" ]]; then
        target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    fi

    if [[ -n "$target_user_raw" && -z "$target_user" ]]; then
        return 1
    fi
    if [[ -n "$target_user" ]] && [[ -n "$current_user" ]] && [[ "$target_user" != "$current_user" ]] && [[ -z "$target_home" ]]; then
        return 1
    fi

    primary_bin="$(update_preferred_user_bin_dir 2>/dev/null || true)"
    if [[ -z "$primary_bin" ]]; then
        primary_bin="$(update_default_user_bin_dir 2>/dev/null || true)"
    fi
    if [[ -z "$primary_bin" ]]; then
        runtime_home="$(update_existing_home "${HOME:-}" 2>/dev/null || true)"
        primary_bin="$(update_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$runtime_home" 2>/dev/null || true)"
    fi
    if [[ -z "$primary_bin" ]]; then
        runtime_home="$(update_existing_home "${HOME:-}" 2>/dev/null || true)"
        [[ -n "$runtime_home" ]] || return 1
        primary_bin="$runtime_home/.local/bin"
    fi

    primary_bin="$(update_sanitize_abs_nonroot_path "$primary_bin" 2>/dev/null || true)"
    [[ -n "$primary_bin" ]] || return 1
    printf '%s\n' "$primary_bin"
}


update_runtime_acfs_home() {
    local target_user_raw="${TARGET_USER:-}"
    local target_user=""
    local current_user=""
    local target_home=""
    local runtime_home=""
    local explicit_acfs_home=""

    target_user="$(update_target_user 2>/dev/null || true)"
    current_user="$(update_current_user)"
    if [[ -n "$target_user" ]]; then
        target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    fi

    if [[ -n "$target_home" ]]; then
        explicit_acfs_home="$(update_sanitize_abs_nonroot_path "${ACFS_HOME:-}" 2>/dev/null || true)"
        if [[ -n "${ACFS_HOME:-}" && "$explicit_acfs_home" != "$target_home/.acfs" ]]; then
            # A privileged caller's old default is not the target's runtime.
            # Keep that established account-handoff behavior, while treating a
            # custom root as installation policy which must validate as data.
            if [[ "$target_user" != "$current_user" && "$explicit_acfs_home" == */.acfs ]]; then
                local caller_home=""
                caller_home="$(update_existing_home "${_UPDATE_INITIAL_ENV_HOME:-${HOME:-}}" 2>/dev/null || true)"
                if [[ -n "$caller_home" && "$caller_home" != "$target_home" &&
                      "$explicit_acfs_home" == "$caller_home/.acfs" ]]; then
                    printf '%s\n' "$target_home/.acfs"
                    return 0
                fi
            fi
            update_bootstrap_files runtime-root "$explicit_acfs_home" "$target_home" "$target_user"
            return $?
        fi
        printf '%s\n' "$target_home/.acfs"
        return 0
    fi

    if [[ -n "$target_user_raw" && -z "$target_user" ]]; then
        return 1
    fi
    if [[ -n "$target_user" ]] && [[ -n "$current_user" ]] && [[ "$target_user" != "$current_user" ]]; then
        return 1
    fi

    runtime_home="$(update_existing_home "${HOME:-}" 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 1

    explicit_acfs_home="$(update_sanitize_abs_nonroot_path "${ACFS_HOME:-}" 2>/dev/null || true)"
    if [[ -n "${ACFS_HOME:-}" && "$explicit_acfs_home" != "$runtime_home/.acfs" ]]; then
        update_bootstrap_files runtime-root "$explicit_acfs_home" "$runtime_home" "$current_user"
        return $?
    fi

    printf '%s\n' "$runtime_home/.acfs"
}

update_runtime_shell_home() {
    local target_user_raw="${TARGET_USER:-}"
    local target_user=""
    local current_user=""
    local target_home=""
    local runtime_home=""

    target_user="$(update_target_user 2>/dev/null || true)"
    current_user="$(update_current_user)"
    if [[ -n "$target_user" ]]; then
        target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    fi

    if [[ -n "$target_home" ]]; then
        printf '%s\n' "$target_home"
        return 0
    fi

    if [[ -n "$target_user_raw" && -z "$target_user" ]]; then
        return 1
    fi
    if [[ -n "$target_user" ]] && [[ -n "$current_user" ]] && [[ "$target_user" != "$current_user" ]]; then
        return 1
    fi

    runtime_home="$(update_existing_home "${HOME:-}" 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 1
    printf '%s\n' "$runtime_home"
}

update_validate_module_selection_catalog_file() {
    case "${ACFS_STATE_SELECTION_MODE:-invalid}" in
        legacy) return 0 ;;
        scoped) ;;
        *) return 1 ;;
    esac
    local catalog_file="$1" awk_bin="" catalog=""
    local -a known_modules=()
    awk_bin="$(update_system_binary_path awk 2>/dev/null || true)"
    # Parse the canonical data block without executing surrounding shell.
    # Deployment uses this same reader before publishing a replacement index.
    if [[ -z "$awk_bin" || ! -f "$catalog_file" || -L "$catalog_file" || ! -r "$catalog_file" ]] || ! catalog="$("$awk_bin" '
        /^ACFS_MODULES_IN_ORDER=\($/ {
            if (found++) bad=1
            inside=1
            next
        }
        inside && /^\)$/ { inside=0; complete=1; next }
        inside {
            if ($0 !~ /^  "[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+"$/) {
                bad=1
                next
            }
            id=substr($0, 4, length($0)-4)
            if (seen[id]++) bad=1
            print id
        }
        END { if (found != 1 || !complete || inside || bad) exit 1 }
    ' "$catalog_file")"; then
        echo "Unable to read the ACFS module catalog; refusing to expand the installation" >&2
        return 1
    fi
    mapfile -t known_modules <<< "$catalog"
    state_validate_module_selection_catalog "${known_modules[@]}"
}

update_load_module_selection() {
    [[ "$UPDATE_MODULE_SELECTION_READY" == "true" ]] && return 0

    local acfs_home="" target_user="" target_home=""
    acfs_home="$(update_runtime_acfs_home 2>/dev/null || true)"
    if [[ -z "$acfs_home" ]]; then
        echo "Unable to resolve the target installation's module selection" >&2
        return 1
    fi
    export ACFS_HOME="$acfs_home"

    if ! declare -F state_load_module_selection >/dev/null \
        || ! declare -F state_module_is_selected >/dev/null \
        || ! declare -F state_validate_module_selection_catalog >/dev/null; then
        # Loading an old reader first sets its include guard and prevents a
        # newer fallback from defining the missing functions. Direct runs
        # repair incomplete dependencies before reaching this loader.
        if [[ -z "$_ACFS_BOOTSTRAP_ROOT" ]]; then
            update_bootstrap_files local "$(cd "${_UPDATE_STATE_LIBRARY%/scripts/lib/state.sh}" && pwd -P)" || return 1
        fi
        # shellcheck source=state.sh
        source "$_UPDATE_STATE_LIBRARY" || return 1
    fi

    if ! declare -F state_load_module_selection >/dev/null \
        || ! declare -F state_module_is_selected >/dev/null \
        || ! declare -F state_validate_module_selection_catalog >/dev/null; then
        echo "Missing state.sh functions: state_load_module_selection, state_module_is_selected, state_validate_module_selection_catalog; use --repair-runtime from a current ACFS checkout" >&2
        return 1
    fi
    target_user="$(update_target_user 2>/dev/null || true)"
    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    if [[ -z "$target_user" || -z "$target_home" ]]; then
        echo "Cannot bind the checkpoint to the update target" >&2
        return 1
    fi
    local state_file="$acfs_home/state.json"
    local explicit_state_file="${ACFS_STATE_FILE:-}"
    # Apply the bootstrap's strict, read-only JSON/path checks on ordinary
    # runs too, including --no-self-update and already activated generations.
    # The shared reader below remains authoritative for identity and scope.
    update_bootstrap_files checkpoint "${explicit_state_file:-$state_file}" "$target_user" || return 1
    if [[ -n "$explicit_state_file" ]]; then
        if [[ "$explicit_state_file" != /* || "$explicit_state_file" == / ]]; then
            echo "ACFS_STATE_FILE must name an absolute checkpoint file" >&2
            return 1
        fi
        if [[ "$explicit_state_file" != "$state_file" ]]; then
            # Validate identity and selection in the same read. A missing or
            # unrelated explicit checkpoint must never become a legacy update.
            state_load_module_selection "$explicit_state_file" "$target_home" "$target_user" || return 1
        elif [[ "$state_file" == "$target_home/.acfs/state.json" ]]; then
            # The wrapper exports this default even for older installations
            # with no checkpoint. Preserve their documented legacy behavior.
            state_load_module_selection "$state_file" "$target_home" "$target_user" allow-legacy-identity || return 1
        else
            state_load_module_selection "$state_file" "$target_home" "$target_user" || return 1
        fi
    elif [[ "$state_file" == "$target_home/.acfs/state.json" ]]; then
        state_load_module_selection "$state_file" "$target_home" "$target_user" allow-legacy-identity || return 1
    else
        state_load_module_selection "$state_file" "$target_home" "$target_user" || return 1
    fi

    update_validate_module_selection_catalog_file "$_UPDATE_MANIFEST_INDEX" || return 1
    update_load_module_platforms || return 1
    if [[ -n "${ACFS_STATE_INSTALL_MODE:-}" ]]; then
        export MODE="$ACFS_STATE_INSTALL_MODE"
    fi
    # The scheduler or sudo caller may have a different HOME/ACFS_HOME.
    # A default hold belongs to the same installation as the checkpoint.
    : "${ACFS_HOLDS_FILE:=$acfs_home/holds.yaml}"
    UPDATE_MODULE_SELECTION_READY=true
}

# Read the manifest's platform constraints as data, just like the module
# catalogue above. Never source a generated index merely to decide whether a
# command may run. An absent map means the manifest declares no restrictions;
# a partial or malformed map is an error, not permission to run every module.
update_load_module_platforms() {
    local awk_bin="" metadata="" module="" families=""
    declare -gA UPDATE_MODULE_FAMILIES=()
    UPDATE_DISTRO_FAMILY=""
    awk_bin="$(update_system_binary_path awk 2>/dev/null || true)"
    if [[ "${ACFS_STATE_SELECTION_MODE:-invalid}" == legacy \
        && ! -e "$_UPDATE_MANIFEST_INDEX" && ! -L "$_UPDATE_MANIFEST_INDEX" ]]; then
        # Pre-selection installations may not have a bundled index yet. Keep
        # their existing recovery path; any supplied map must still validate.
        metadata=""
    elif [[ -z "$awk_bin" || ! -f "$_UPDATE_MANIFEST_INDEX" ]] || ! metadata="$("$awk_bin" '
        /^declare -gA ACFS_MODULE_FAMILIES=\($/ {
            if (found++) bad=1
            inside=1
            next
        }
        inside && /^\)$/ { inside=0; complete=1; next }
        inside {
            if ($0 !~ /^  \[\047[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+\047\]="(ubuntu|arch)( (ubuntu|arch))*"$/) {
                bad=1
                next
            }
            row=$0
            sub(/^  \[\047/, "", row)
            split(row, fields, "\047\\]=\"")
            id=fields[1]
            families=fields[2]
            sub(/"$/, "", families)
            if (seen[id]++) bad=1
            print id "\t" families
        }
        END { if (inside || bad || (found && !complete)) exit 1 }
    ' "$_UPDATE_MANIFEST_INDEX")"; then
        echo "Unable to read ACFS module platform constraints; no component updates were run" >&2
        return 1
    fi
    while IFS=$'\t' read -r module families; do
        [[ -n "$module" ]] || continue
        UPDATE_MODULE_FAMILIES["$module"]="$families"
    done <<< "$metadata"

    case "${ACFS_DISTRO_FAMILY:-}" in
        ubuntu|arch) UPDATE_DISTRO_FAMILY="$ACFS_DISTRO_FAMILY" ;;
        "")
            if [[ -r /etc/os-release ]] && grep -Eq '^(ID_LIKE=.*arch|ID="?(arch|omarchy)"?$)' /etc/os-release; then
                UPDATE_DISTRO_FAMILY=arch
            else
                UPDATE_DISTRO_FAMILY=ubuntu
            fi
            ;;
        *)
            echo "Unsupported ACFS_DISTRO_FAMILY; expected ubuntu or arch" >&2
            return 1
            ;;
    esac
}

# Maintenance eligibility is the saved intent intersected with the manifest's
# platform constraints. Keep the saved selection intact: omitting a module on
# this host must not silently erase the operator's requested installation.
update_module_is_selected() {
    local module="${1:-}" candidate="" families=""
    state_module_is_selected "$module" || return $?
    families="${UPDATE_MODULE_FAMILIES[$module]:-}"
    [[ -n "$families" ]] || return 0
    for candidate in $families; do
        [[ "$candidate" != "$UPDATE_DISTRO_FAMILY" ]] || return 0
    done
    return 1
}

update_module_skip_reason() {
    local module="$1"
    if state_module_is_selected "$module" && [[ -n "${UPDATE_MODULE_FAMILIES[$module]:-}" ]]; then
        printf 'not applicable on %s (supports %s)' "$UPDATE_DISTRO_FAMILY" "${UPDATE_MODULE_FAMILIES[$module]}"
    else
        printf 'not selected for this installation'
    fi
}

update_selection_has_prefix() {
    local prefix="" module=""
    case "${ACFS_STATE_SELECTION_MODE:-invalid}" in
        legacy) return 0 ;;
        scoped) ;;
        *) return 2 ;;
    esac
    for prefix in "$@"; do
        for module in "${ACFS_STATE_SELECTED_MODULES[@]}"; do
            if [[ "$module" == "$prefix"* ]] && update_module_is_selected "$module"; then
                return 0
            fi
        done
    done
    return 1
}

update_run_selected_module() {
    local module="$1"
    shift
    update_load_module_selection || return 1
    if update_module_is_selected "$module"; then
        "$@"
    else
        log_item "skip" "$module" "$(update_module_skip_reason "$module")"
    fi
}

# Internal libraries remain a coherent runtime even for a small installation.
# Public entrypoints and managed configuration belong to their manifest module.
update_deployed_asset_is_selected() {
    case "$1" in
        tmux/tmux.conf) update_module_is_selected cli.modern ;;
        onboard/*) update_module_is_selected acfs.onboard ;;
        bin/acfs) update_module_is_selected acfs.doctor ;;
        bin/acfs-update) update_module_is_selected acfs.update ;;
        bin/agy-locked) update_module_is_selected agents.antigravity ;;
        zsh/*|completions/*) update_module_is_selected shell.omz ;;
        *) return 0 ;;
    esac
}

update_binary_exists() {
    local resolved=""
    case "$1" in
        ast-grep|lsd|dust|tldr|rust_proxy|caut) resolved="$(update_rust_binary_path "$1" 2>/dev/null || true)" ;;
        *) resolved="$(update_binary_path "$1" 2>/dev/null || true)" ;;
    esac
    [[ -n "$resolved" ]]
}

update_tool_binary_path() {
    local tool="$1"
    local installer_env="${2:-}"
    if [[ "$tool" == agy && -n "$_UPDATE_ANTIGRAVITY_REPAIR_BIN" ]]; then
        local repair_command="$_UPDATE_ANTIGRAVITY_REPAIR_BIN/agy"
        [[ -f "$repair_command" && -x "$repair_command" && ! -L "$repair_command" ]] || return 1
        printf '%s\n' "$repair_command"
        return 0
    fi
    local primary_bin=""
    local user_bin=""
    local target_user=""
    local target_home=""
    local candidate=""
    local -a candidates=()

    target_user="$(update_target_user)"
    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    user_bin="$(update_default_user_bin_dir 2>/dev/null || true)"
    primary_bin="$(update_preferred_user_bin_dir 2>/dev/null || true)"

    case "$tool" in
        opencode)
            # The pinned installer always writes here. A second PATH copy
            # cannot authorize a repair or become its rollback destination.
            [[ -n "$target_home" ]] || return 1
            candidate="$target_home/.opencode/bin/opencode"
            [[ -f "$candidate" && -x "$candidate" && ! -L "$candidate" ]] || return 1
            printf '%s\n' "$candidate"
            return 0
            ;;
        rch)
            # Snapshot, verify and restore the same destination the installer
            # sees. A healthy PATH copy cannot validate a custom installation.
            local -a rch_context=()
            update_rch_installer_context rch_context "$installer_env" || return 1
            candidate="${rch_context[0]}/rch"
            [[ -f "$candidate" && -x "$candidate" ]] || return 1
            printf '%s\n' "$candidate"
            return 0
            ;;
        asb)
            if [[ -n "${DEST:-}" ]]; then
                # ASB honors DEST inside the target account. A transport may
                # remove it, and relative destinations are relative to that
                # runner's home, not this updater's working directory. Query
                # that same context before choosing a snapshot or smoke probe.
                local asb_shell=""
                asb_shell="$(update_system_binary_path sh)" || return 1
                candidate="$(update_run_in_target_context "" "$asb_shell" -c '
                    if [ -n "${DEST:-}" ]; then
                        case "$DEST" in
                            /*) ;;
                            *) DEST="$(pwd -P)/$DEST" || exit 1 ;;
                        esac
                        printf "%s/asb\n" "${DEST%/}"
                    fi
                ')" || return 1
                if [[ -n "$candidate" ]]; then
                    # An unrelated default command cannot prove this explicit
                    # destination was installed or recovered successfully.
                    [[ -x "$candidate" && ! -d "$candidate" ]] || return 1
                    printf '%s\n' "$candidate"
                    return 0
                fi
            fi
            ;;
        grok)
            # Grok's command may deliberately belong to Cursor. Snapshot and
            # smoke-check only the payload to which the verified command binds.
            update_check_grok_command ready
            return $?
            ;;
        atuin)
            [[ -n "$primary_bin" ]] && candidates+=("$primary_bin/atuin")
            [[ -n "$user_bin" ]] && candidates+=("$user_bin/atuin")
            [[ -n "$target_home" ]] && candidates+=("$target_home/.atuin/bin/atuin")
            ;;
        zoxide)
            [[ -n "$primary_bin" ]] && candidates+=("$primary_bin/zoxide")
            [[ -n "$user_bin" ]] && candidates+=("$user_bin/zoxide")
            ;;
        uv)
            [[ -n "$primary_bin" ]] && candidates+=("$primary_bin/uv")
            [[ -n "$user_bin" ]] && candidates+=("$user_bin/uv")
            ;;
        *)
            ;;
    esac

    for candidate in "${candidates[@]}"; do
        [[ -x "$candidate" && ! -d "$candidate" ]] || continue
        printf '%s\n' "$candidate"
        return 0
    done

    update_binary_path "$tool"
}

update_tool_version_from_path() {
    local tool="$1"
    local binary_path="${2:-}"

    [[ -n "$binary_path" ]] || {
        printf 'unknown\n'
        return 0
    }

    case "$tool" in
        atuin|zoxide)
            update_run_bounded_in_target_context "$binary_path" --version 2>/dev/null | awk '{print $2}' || echo "unknown"
            ;;
        *)
            update_run_bounded_in_target_context "$binary_path" --version 2>/dev/null | awk 'NR == 1 { print }' || echo "unknown"
            ;;
    esac
}

# nvm lives in ~/.nvm by default, but nvm 0.40+ uses $XDG_CONFIG_HOME/nvm
# when that variable is set (common on Arch/Omarchy); install.sh already
# handles both, so the updater must look in the same places.
update_nvm_dirs() {
    printf '%s\n' "${NVM_DIR:-$HOME/.nvm}" "$HOME/.nvm" "${XDG_CONFIG_HOME:-$HOME/.config}/nvm" | awk '!seen[$0]++'
}

update_has_nvm_node() {
    local node_path="" nvm_dir=""

    while IFS= read -r nvm_dir; do
        while IFS= read -r node_path; do
            [[ -x "$node_path" ]] && return 0
        done < <(compgen -G "$nvm_dir/versions/node/*/bin/node")
    done < <(update_nvm_dirs)

    return 1
}

update_nvm_node_bin_dir() {
    local node_path="" nvm_dir=""

    while IFS= read -r nvm_dir; do
        while IFS= read -r node_path; do
            if [[ -x "$node_path" ]]; then
                printf '%s\n' "${node_path%/node}"
                return 0
            fi
        # Newest final release first, prereleases (v27.0.0-alpha.1) last.
        done < <(compgen -G "$nvm_dir/versions/node/*/bin/node" | sort -Vr \
            | awk '/\/v[0-9.]+\/bin\/node$/ {print; next} {rest = rest $0 "\n"} END {printf "%s", rest}')
    done < <(update_nvm_dirs)

    return 1
}

update_ensure_gemini_patch_node() {
    if update_has_nvm_node; then
        return 0
    fi

    # `return $?` (not `return 1`) so a hold skip (exit 93) keeps its meaning
    # for run_cmd instead of being flattened into a failure (#357).
    update_run_verified_installer nvm || return $?

    export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
    if [[ ! -s "$NVM_DIR/nvm.sh" && -s "${XDG_CONFIG_HOME:-$HOME/.config}/nvm/nvm.sh" ]]; then
        export NVM_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nvm"
    fi
    if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
        echo "nvm.sh not found at $NVM_DIR/nvm.sh" >&2
        return 1
    fi

    # shellcheck disable=SC1090
    . "$NVM_DIR/nvm.sh"
    # "node" can be a prerelease; see update_nvm_and_node.
    local node_version=""
    node_version="$(set +u; nvm ls-remote --no-colors | sed -nE 's/^(->)? *(v[0-9]+[.][0-9]+[.][0-9]+)( .*)?$/\2/p' | tail -n 1)"
    if [[ -z "$node_version" ]]; then
        echo "nvm lists no final Node.js release" >&2
        return 1
    fi
    nvm install "$node_version" || return 1
    nvm alias default node

    update_has_nvm_node
}

# Strip userinfo ("user:token@") from a URL. `git remote get-url` applies
# url.<base>.insteadOf rewrites, so a host that injects a token that way
# reports https://x-access-token:<token>@github.com/... as its origin. That
# must never reach a log, and it is still the expected origin.
acfs_strip_url_userinfo() {
    local url="${1:-}"
    if [[ "$url" =~ ^([a-zA-Z][a-zA-Z0-9+.-]*://)[^/@]+@(.*)$ ]]; then
        printf '%s%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    else
        printf '%s\n' "$url"
    fi
}

is_expected_acfs_origin_url() {
    local url="$1"
    local normalized=""
    normalized="$(acfs_strip_url_userinfo "$url")"
    normalized="${normalized%/}"

    case "$normalized" in
        https://github.com/*)
            normalized="${normalized#https://github.com/}"
            ;;
        git@github.com:*)
            normalized="${normalized#git@github.com:}"
            ;;
        ssh://git@github.com/*)
            normalized="${normalized#ssh://git@github.com/}"
            ;;
        *)
            return 1
            ;;
    esac

    normalized="${normalized%.git}"
    normalized="${normalized,,}"

    local expected="${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}"
    expected="${expected,,}"
    [[ "$normalized" == "$expected" ]]
}

# ============================================================
# Logging Infrastructure
# ============================================================

# The Version line names the git checkout ACFS_REPO_ROOT, but fleet nightlies
# run the deployed copy under ~/.acfs with --no-self-update, which only a
# self-updating run refreshes. On 2026-10-13 logs said v0.10.0+c86c2073 while
# eight hosts ran that morning's update.sh and a 10-04 stack.sh. When this run
# executes code outside the checkout, say whether it matches the named commit.
update_runtime_provenance_line() {
    local runtime_root="" cmp_bin="" git_bin="" matches=""

    if [[ -n "$_ACFS_BOOTSTRAP_ROOT" ]]; then
        printf 'Runtime: %s (verified complete generation at %s; source %s)\n' \
            "$_ACFS_BOOTSTRAP_ROOT" "$_ACFS_BOOTSTRAP_REF" "$ACFS_REPO_ROOT"
        return 0
    fi
    runtime_root="$(cd "$SCRIPT_DIR/../.." 2>/dev/null && pwd)" || return 1
    [[ -n "$runtime_root" && -n "${ACFS_REPO_ROOT:-}" && "$runtime_root" != "$ACFS_REPO_ROOT" ]] || return 1
    [[ -f "$SCRIPT_DIR/update.sh" ]] || return 1
    cmp_bin="$(update_system_binary_path cmp 2>/dev/null || true)"
    git_bin="$(update_system_binary_path git 2>/dev/null || true)"
    if [[ -n "$cmp_bin" && -n "$git_bin" && -d "$ACFS_REPO_ROOT/.git" ]] &&
        "$git_bin" -C "$ACFS_REPO_ROOT" cat-file -e HEAD:scripts/lib/update.sh 2>/dev/null; then
        if "$git_bin" -C "$ACFS_REPO_ROOT" show HEAD:scripts/lib/update.sh 2>/dev/null | "$cmp_bin" -s - "$SCRIPT_DIR/update.sh"; then
            matches=yes
        else
            matches=no
        fi
    fi
    case "$matches" in
        yes) printf 'Runtime: %s (deployed copy; update.sh matches that commit)\n' "$runtime_root" ;;
        no) printf 'Runtime: %s (deployed copy; update.sh differs from that commit, so this run uses other code: a self-updating acfs update deploys it)\n' "$runtime_root" ;;
        *) printf 'Runtime: %s (deployed copy; not compared with the checkout)\n' "$runtime_root" ;;
    esac
}

init_logging() {
    if update_is_read_only_mode; then
        UPDATE_LOG_FILE=""
        return 0
    fi

    if [[ -z "$_UPDATE_EXPLICIT_LOG_DIR" && "$UPDATE_LOG_DIR" == "$_UPDATE_DEFAULT_LOG_DIR" ]]; then
        local acfs_home=""
        acfs_home="$(update_runtime_acfs_home)" || return 1
        UPDATE_LOG_DIR="$acfs_home/logs/updates"
    fi

    mkdir -p "$UPDATE_LOG_DIR"
    UPDATE_LOG_FILE="$UPDATE_LOG_DIR/$(date '+%Y-%m-%d-%H%M%S').log"

    # Write log header
    {
        echo "==============================================="
        echo "ACFS Update Log"
        echo "Started: $(date -Iseconds)"
        echo "User: $(update_current_user 2>/dev/null || true)"
        echo "Version: $ACFS_VERSION_DISPLAY"
        update_runtime_provenance_line 2>/dev/null || true
        echo "==============================================="
        echo ""
    } >> "$UPDATE_LOG_FILE"
}

log_to_file() {
    local msg="$1"
    if [[ -n "$UPDATE_LOG_FILE" ]]; then
        echo "[$(date '+%H:%M:%S')] $msg" >> "$UPDATE_LOG_FILE"
    fi
}

update_ensure_jq_available() {
    if cmd_exists jq; then
        return 0
    fi

    if update_is_read_only_mode; then
        echo -e "${YELLOW}Dry-run: jq is missing; skipping jq installation and continuing with limited preview${NC}" >&2
        return 0
    fi

    update_load_module_selection || return 1
    if [[ "$UPDATE_APT" != true ]] || ! update_module_is_selected base.system; then
        echo -e "${YELLOW}Warning: jq is missing; automatic package installation is outside this update's system-package scope. Install jq separately to enable all update operations; continuing with limited functionality.${NC}" >&2
        return 0
    fi

    if update_skip_held_tool jq "jq"; then
        return 0
    fi
    if [[ "$UPDATE_DISTRO_FAMILY" == arch ]]; then
        # update_apt adds the missing prerequisite to its single pacman -Syu
        # transaction. A separate refresh/install would risk a partial upgrade.
        log_to_file "jq is missing; deferring installation to the system package upgrade"
        return 0
    fi

    echo -e "${YELLOW}Installing jq (required for update operations)...${NC}" >&2
    # Pass noninteractive env inline: sudo strips DEBIAN_FRONTEND/NEEDRESTART_*
    # from the caller's environment by default, so exports alone won't reach apt.
    local _apt_env=(env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1)
    local -a sudo_cmd=()
    if update_sudo_prefix sudo_cmd; then
        "${sudo_cmd[@]}" "${_apt_env[@]}" apt-get update -qq 2>/dev/null \
            && "${sudo_cmd[@]}" "${_apt_env[@]}" apt-get install -y -qq jq 2>/dev/null || true
    fi

    if ! cmd_exists jq; then
        echo -e "${YELLOW}Warning: jq could not be installed; some operations may be limited${NC}" >&2
    fi
}

# ============================================================
# Version Detection
# ============================================================

get_version() {
    local tool="$1"
    local version=""
    local tool_bin=""

    case "$tool" in
        bun)
            tool_bin="$(update_binary_path "bun" 2>/dev/null || true)"
            if [[ -n "$tool_bin" ]]; then
                version=$(update_run_bounded_in_target_context "$tool_bin" --version 2>/dev/null || echo "unknown")
            else
                version="unknown"
            fi
            ;;
        rust)
            tool_bin="$(update_rust_binary_path "rustc" 2>/dev/null || true)"
            local rust_env_bin=""
            rust_env_bin="$(update_system_binary_path env 2>/dev/null || true)"
            if [[ -n "$tool_bin" && -n "$rust_env_bin" ]]; then
                # A version probe must not install a missing override toolchain,
                # including during --dry-run.
                version=$(update_run_rust_in_target_context "$rust_env_bin" RUSTUP_AUTO_INSTALL=0 "$tool_bin" --version 2>/dev/null | awk '{print $2}' || echo "unknown")
            else
                version="unknown"
            fi
            ;;
        uv)
            tool_bin="$(update_binary_path "uv" 2>/dev/null || true)"
            if [[ -n "$tool_bin" ]]; then
                version=$(update_run_bounded_in_target_context "$tool_bin" --version 2>/dev/null | awk '{print $2}' || echo "unknown")
            else
                version="unknown"
            fi
            ;;
        grok)
            # A preserved Cursor command can answer --version successfully.
            # Check ownership without execution, then probe the Grok payload.
            if update_require_security >/dev/null 2>&1; then
                tool_bin="$(update_check_grok_command ready 2>/dev/null || true)"
            fi
            if [[ -n "$tool_bin" ]]; then
                version=$(update_run_bounded_in_target_context "$tool_bin" --version 2>/dev/null | awk 'NR == 1 { print }' || echo "unknown")
            else
                version="unknown"
            fi
            ;;
        claude|codex|agy|gemini|opencode|omp|wrangler|supabase|vercel)
            tool_bin="$(update_binary_path "$tool" 2>/dev/null || true)"
            if [[ -n "$tool_bin" ]]; then
                version=$(update_run_bounded_in_target_context "$tool_bin" --version 2>/dev/null | awk 'NR == 1 { print }' || echo "unknown")
            else
                version="unknown"
            fi
            ;;
        pcr)
            local pcr_bin=""
            pcr_bin="$(update_binary_path "claude-post-compact-reminder" 2>/dev/null || true)"
            if [[ -n "$pcr_bin" ]]; then
                version=$(update_run_bounded_in_target_context "$pcr_bin" --version 2>/dev/null | awk 'NR == 1 { print }' || echo "unknown")
            else
                version="unknown"
            fi
            ;;
        pfr)
            # pfr has no --version flag; report presence only
            tool_bin="$(update_binary_path "pfr" 2>/dev/null || true)"
            if [[ -n "$tool_bin" ]]; then
                version="installed"
            else
                version="unknown"
            fi
            ;;
        ntm)
            tool_bin="$(update_binary_path "$tool" 2>/dev/null || true)"
            if [[ -n "$tool_bin" ]]; then
                version=$(update_run_bounded_in_target_context "$tool_bin" version 2>/dev/null | awk 'NR == 1 { print }' || echo "unknown")
            else
                version="unknown"
            fi
            ;;
        ubs|bv|cass|cm|caam|slb|ru|dcg|apr|pt|xf|jfp|ms|br|rch|giil|csctf|srps|tru|rano|mdwb|s2p|brenner|fsfs|sbh|casr|dsr|asb|ee|fmd|pi|aadc)
            tool_bin="$(update_binary_path "$tool" 2>/dev/null || true)"
            if [[ -n "$tool_bin" ]]; then
                version=$(update_run_bounded_in_target_context "$tool_bin" --version 2>/dev/null | awk 'NR == 1 { print }' || echo "unknown")
            else
                version="unknown"
            fi
            ;;
        ast-grep|lsd|dust|tldr|rust_proxy|caut)
            tool_bin="$(update_rust_binary_path "$tool" 2>/dev/null || true)"
            local cargo_probe_timeout="" UPDATE_LAST_COMMAND_OUTPUT=""
            cargo_probe_timeout="$(update_system_binary_path timeout 2>/dev/null || true)"
            # These before/after displays must not spend the 30-minute build
            # budget on a broken binary, or wait on a background stdout writer.
            if [[ -n "$tool_bin" && -n "$cargo_probe_timeout" ]] \
                && update_capture_command update_run_rust_in_target_context \
                    "$cargo_probe_timeout" --kill-after=5s "${UPDATE_SMOKE_TIMEOUT:-20}" \
                    "$tool_bin" --version 2>/dev/null; then
                version="${UPDATE_LAST_COMMAND_OUTPUT%%$'\n'*}"
                [[ -n "$version" ]] || version="unknown"
            else
                version="unknown"
            fi
            ;;
        atuin)
            version=$(update_tool_version_from_path "atuin" "$(update_tool_binary_path "atuin" 2>/dev/null || true)")
            ;;
        zoxide)
            version=$(update_tool_version_from_path "zoxide" "$(update_tool_binary_path "zoxide" 2>/dev/null || true)")
            ;;
        omz)
            # OMZ version from .oh-my-zsh git tag or commit
            local omz_dir=""
            omz_dir="$(update_shell_install_dir omz 2>/dev/null || true)"
            if [[ -n "$omz_dir" && -d "$omz_dir/.git" ]]; then
                version=$(update_run_shell_git "$omz_dir" describe --tags --abbrev=0 2>/dev/null || \
                          update_run_shell_git "$omz_dir" rev-parse --short HEAD 2>/dev/null || echo "unknown")
            else
                version="unknown"
            fi
            ;;
        p10k)
            # P10K version from git tag or commit
            local p10k_dir=""
            p10k_dir="$(update_shell_install_dir custom 2>/dev/null || true)"
            [[ -z "$p10k_dir" ]] || p10k_dir+="/themes/powerlevel10k"
            if [[ -n "$p10k_dir" && -d "$p10k_dir/.git" ]]; then
                version=$(update_run_shell_git "$p10k_dir" describe --tags --abbrev=0 2>/dev/null || \
                          update_run_shell_git "$p10k_dir" rev-parse --short HEAD 2>/dev/null || echo "unknown")
            else
                version="unknown"
            fi
            ;;
        *)
            version="unknown"
            ;;
    esac

    echo "$version"
}

capture_version_before() {
    local tool="$1"
    VERSION_BEFORE["$tool"]=$(get_version "$tool")
    log_to_file "Version before [$tool]: ${VERSION_BEFORE[$tool]}"
}

capture_version_after() {
    local tool="$1"
    VERSION_AFTER["$tool"]=$(get_version "$tool")
    log_to_file "Version after [$tool]: ${VERSION_AFTER[$tool]}"

    local before="${VERSION_BEFORE[$tool]:-unknown}"
    local after="${VERSION_AFTER[$tool]}"

    if [[ "$before" != "$after" ]]; then
        log_to_file "Updated [$tool]: $before -> $after"
        return 0
    fi
    return 1
}

get_file_mtime() {
    local path="$1"

    if [[ ! -e "$path" ]]; then
        return 1
    fi

    if stat -c %Y "$path" >/dev/null 2>&1; then
        stat -c %Y "$path"
        return 0
    fi

    if stat -f %m "$path" >/dev/null 2>&1; then
        stat -f %m "$path"
        return 0
    fi

    return 1
}

# ============================================================
# Helper Functions
# ============================================================

log_section() {
    log_to_file "=== $1 ==="
    if [[ "$QUIET" != "true" ]]; then
        echo ""
        echo -e "${BOLD}${CYAN}$1${NC}"
        echo "------------------------------------------------------------"
    fi
}

log_item() {
    local status="$1"
    local msg="$2"
    local details="${3:-}"

    log_to_file "[$status] $msg${details:+ - $details}"

    case "$status" in
        ok)
            [[ "$QUIET" != "true" ]] && printf "  ${GREEN}[ok]${NC} %s\n" "$msg"
            [[ -n "$details" && "$VERBOSE" == "true" && "$QUIET" != "true" ]] && printf "       ${DIM}%s${NC}\n" "$details"
            ((SUCCESS_COUNT += 1))
            ;;
        skip)
            [[ "$QUIET" != "true" ]] && printf "  ${DIM}[skip]${NC} %s\n" "$msg"
            [[ -n "$details" && "$QUIET" != "true" ]] && printf "       ${DIM}%s${NC}\n" "$details"
            ((SKIP_COUNT += 1))
            ;;
        fail)
            # Always show failures even in quiet mode
            printf "  ${RED}[fail]${NC} %s\n" "$msg"
            [[ -n "$details" ]] && printf "       ${DIM}%s${NC}\n" "$details"
            ((FAIL_COUNT += 1))
            if [[ "${ABORT_ON_FAILURE:-false}" == "true" ]]; then
                echo -e "${RED}Aborting due to failure (--abort-on-failure)${NC}"
                log_to_file "ABORT: Stopping due to --abort-on-failure"
                exit 1
            fi
            ;;
        run)
            [[ "$QUIET" != "true" ]] && printf "  ${YELLOW}[...]${NC} %s\n" "$msg"
            ;;
        warn)
            [[ "$QUIET" != "true" ]] && printf "  ${YELLOW}[warn]${NC} %s\n" "$msg"
            [[ -n "$details" && "$QUIET" != "true" ]] && printf "       ${DIM}%s${NC}\n" "$details"
            ;;
        wait)
            [[ "$QUIET" != "true" ]] && printf "  ${YELLOW}[wait]${NC} %s\n" "$msg"
            [[ -n "$details" && "$QUIET" != "true" ]] && printf "       ${DIM}%s${NC}\n" "$details"
            ;;
        fix)
            [[ "$QUIET" != "true" ]] && printf "  ${YELLOW}[fix]${NC} %s\n" "$msg"
            [[ -n "$details" && "$QUIET" != "true" ]] && printf "       ${DIM}%s${NC}\n" "$details"
            ((SUCCESS_COUNT += 1))
            ;;
        info)
            [[ "$QUIET" != "true" ]] && printf "  ${CYAN}[info]${NC} %s\n" "$msg"
            [[ -n "$details" && "$QUIET" != "true" ]] && printf "       ${DIM}%s${NC}\n" "$details"
            ;;
    esac

    return 0
}

# Print a printf-formatted line to stdout unless QUIET=true.
# Always returns 0 so callers can safely use this as the last statement of a
# function under `set -euo pipefail`. The naive idiom
# `[[ "$QUIET" != "true" ]] && printf …` propagates exit 1 when QUIET=true,
# which killed acfs-nightly-update on any night a per-tool function actually
# upgraded a tool (issue #279).
update_say() {
    if [[ "${QUIET:-false}" != "true" ]]; then
        # shellcheck disable=SC2059
        printf "$@"
    fi
    return 0
}

update_finish_cmd_ok() {
    local desc="$1"
    local details="${2:-}"

    if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
        printf "\033[1A\033[2K  ${GREEN}[ok]${NC} %s\n" "$desc"
    elif [[ "$QUIET" != "true" ]]; then
        printf "  ${GREEN}[ok]${NC} %s\n" "$desc"
    fi
    [[ -n "$details" && "$QUIET" != "true" ]] && printf "       ${DIM}%s${NC}\n" "$details"

    log_to_file "Success: $desc${details:+ - $details}"
    ((SUCCESS_COUNT += 1))
}

update_finish_cmd_skip() {
    local desc="$1"
    local details="${2:-}"

    if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
        printf "\033[1A\033[2K  ${DIM}[skip]${NC} %s\n" "$desc"
    elif [[ "$QUIET" != "true" ]]; then
        printf "  ${DIM}[skip]${NC} %s\n" "$desc"
    fi
    [[ -n "$details" && "$QUIET" != "true" ]] && printf "       ${DIM}%s${NC}\n" "$details"

    log_to_file "Skipped: $desc${details:+ - $details}"
    ((SKIP_COUNT += 1))
}

# Called only after a genuine backoff skip has been reported. A deferred retry
# must not turn a failed installation into a successful nightly health record.
update_note_backoff_failure() {
    local desc="$1"
    UPDATE_BACKOFF_FAILURES+=("$desc: $UPDATE_LAST_BACKOFF_DETAILS")
    ((BACKOFF_COUNT += 1))
    log_to_file "Unresolved verification failure: $desc - $UPDATE_LAST_BACKOFF_DETAILS"

    if [[ "$ABORT_ON_FAILURE" == "true" ]]; then
        printf 'BACKOFF: %s -- %s\n' "$desc" "$UPDATE_LAST_BACKOFF_DETAILS"
        printf '%s\n' 'Aborting due to unresolved verification failure (--abort-on-failure)'
        log_to_file "ABORT: Stopping due to unresolved verification failure (--abort-on-failure)"
        exit 1
    fi
    return 0
}

# Only ACFS verification wrappers own result 95. An unrelated command that
# happens to exit 95 must remain an ordinary command failure.
update_is_pin_failure() {
    [[ "${1:-}" == "$UPDATE_EXIT_CHECKSUM" ]] || return 1
    case "${2:-}" in
        update_run_verified_installer|update_run_verified_installer_with_env|update_install_missing_runtime|update_nvm_and_node|update_install_missing_omz) return 0 ;;
        update_run_verified_installer_with_target_tmpdir|_run_claude_installer_with_timeout) return 0 ;;
        update_run_pcr_installer_and_verify|update_run_slb_verified_install|update_migrate_bun_claude|update_run_asb_installer|update_run_aadc_installer|update_reinstall_antigravity|update_reinstall_omp|update_opencode_command) return 0 ;;
        *) return 1 ;;
    esac
}

update_finish_cmd_pin_failure() {
    local desc="$1" seen=""
    for seen in "${UPDATE_PIN_FAILURES[@]}"; do
        [[ "$seen" == "$desc" ]] && return 0
    done
    UPDATE_PIN_FAILURES+=("$desc")
    local details="CHECKSUM BLOCKED: installer not executed; review published checksums.yaml."
    update_finish_cmd_fail "$desc" "$details Reinstalling or --force cannot bypass verification."
}

update_finish_cmd_fail() {
    local desc="$1"
    local details="${2:-}"

    if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
        printf "\033[1A\033[2K  ${RED}[fail]${NC} %s\n" "$desc"
    else
        printf "  ${RED}[fail]${NC} %s\n" "$desc"
    fi
    [[ -n "$details" ]] && printf "       ${DIM}%s${NC}\n" "$details"

    log_to_file "Failed: $desc${details:+ - $details}"
    ((FAIL_COUNT += 1))

    if [[ "$ABORT_ON_FAILURE" == "true" ]]; then
        echo -e "${RED}Aborting due to failure (--abort-on-failure)${NC}"
        log_to_file "ABORT: Stopping due to --abort-on-failure"
        exit 1
    fi
}

# Stream a regular capture file rather than the command's pipe. Installers can
# leave a background process holding stdout/stderr open after they return; that
# process must not keep tee (and the entire update) waiting for EOF. The lifetime
# watcher belongs only to this call and also exits if the updater is killed.
# Commands still execute in this shell, preserving hold/backoff and other state.
update_run_streamed_command() {
    local stream_dir="" lifetime_pid="" stream_pid="" owner_pid="$BASHPID"
    local exit_code=0 stream_status=0 lifetime_status=0 utility=""
    local -A stream_bins=()
    for utility in tail tee; do
        if ! stream_bins["$utility"]="$(update_system_binary_path "$utility")"; then
            printf 'Unable to stream update output: trusted %s is unavailable; command was not run.\n' "$utility" >&2
            return 1
        fi
    done
    if ! stream_dir="$(mktemp -d "${TMPDIR:-/tmp}/acfs-stream.XXXXXX")" \
        || ! { : > "$stream_dir/output" && : > "$stream_dir/lifetime"; }; then
        printf 'Unable to allocate update output stream; command was not run.\n' >&2
        return 1
    fi

    # tail --pid drains the capture before exiting, including a final partial
    # line. The watcher uses a separate empty file, so a descendant that keeps
    # writing the capture cannot extend the foreground command's lifetime.
    "${stream_bins[tail]}" --pid="$owner_pid" --sleep-interval=0.1 \
        -c +1 -f -- "$stream_dir/lifetime" >/dev/null 2>&1 &
    lifetime_pid=$!
    (
        "${stream_bins[tail]}" --pid="$lifetime_pid" --sleep-interval=0.1 \
            -c +1 -f -- "$stream_dir/output" | "${stream_bins[tee]}" -a -- "$UPDATE_LOG_FILE"
    ) &
    stream_pid=$!

    "$@" >"$stream_dir/output" 2>&1 || exit_code=$?
    # This is our empty-file watcher, never the installer or one of its
    # services. KILL also works when the caller inherited an ignored TERM.
    kill -KILL "$lifetime_pid" 2>/dev/null || stream_status=1
    wait "$lifetime_pid" 2>/dev/null || lifetime_status=$?
    [[ "$lifetime_status" -eq 137 ]] || stream_status=1
    wait "$stream_pid" || stream_status=$?
    rm -f -- "$stream_dir/output" "$stream_dir/lifetime" 2>/dev/null || true
    rmdir -- "$stream_dir" 2>/dev/null || true
    if [[ "$stream_status" -ne 0 ]]; then
        printf 'Unable to finish streaming update output (exit %s).\n' "$stream_status" >&2
        [[ "$exit_code" -ne 0 ]] || exit_code=1
    fi
    return "$exit_code"
}

update_run_logged_passthrough() {
    local cmd_display=""
    cmd_display=$(printf '%q ' "$@")
    log_to_file "Running: $cmd_display"

    if [[ -n "${UPDATE_LOG_FILE:-}" ]]; then
        {
            echo ""
            echo "----- COMMAND: $cmd_display"
        } >> "$UPDATE_LOG_FILE"
    fi

    if [[ "$QUIET" != "true" && -n "${UPDATE_LOG_FILE:-}" ]]; then
        update_run_streamed_command "$@"
        return $?
    fi

    if [[ -n "${UPDATE_LOG_FILE:-}" ]]; then
        "$@" >> "$UPDATE_LOG_FILE" 2>&1
        return $?
    fi

    if [[ "$QUIET" != "true" ]]; then
        "$@"
    else
        "$@" >/dev/null 2>&1
    fi
}

# Capture one attempt without a pipe that a background child can keep open.
# Run in the caller's shell so verified-installer hold/backoff details survive.
# External commands receive the same deadline and detached stdin as run_cmd;
# shell functions keep their existing target-context/installer deadlines.
update_capture_command() {
    local capture_tmp="" exit_code=0
    UPDATE_LAST_COMMAND_OUTPUT=""

    if ! capture_tmp="$(mktemp "${TMPDIR:-/tmp}/acfs-capture.XXXXXX")"; then
        printf 'Unable to allocate update command capture; command was not run.\n' >&2
        return 1
    fi

    _run_bounded "$@" >"$capture_tmp" 2>&1 || exit_code=$?
    if ! UPDATE_LAST_COMMAND_OUTPUT="$(cat -- "$capture_tmp")"; then
        UPDATE_LAST_COMMAND_OUTPUT=""
        printf 'Unable to read update command output; refusing to report success.\n' >&2
        [[ "$exit_code" -ne 0 ]] || exit_code=1
    fi
    rm -f -- "$capture_tmp" 2>/dev/null || true
    return "$exit_code"
}

update_run_command_capture_with_retry() {
    local desc="$1"
    shift

    local max_attempts
    max_attempts="$(update_retry_max_attempts)"
    local attempt=1
    local exit_code=0
    local output=""
    local cmd_display=""
    cmd_display=$(printf '%q ' "$@")
    UPDATE_LAST_COMMAND_OUTPUT=""

    log_to_file "Running (captured with retry): $cmd_display"

    while [[ $attempt -le $max_attempts ]]; do
        exit_code=0
        update_capture_command "$@" || exit_code=$?
        output="$UPDATE_LAST_COMMAND_OUTPUT"
        [[ -n "$output" ]] && log_to_file "Output: $output"
        [[ "$VERBOSE" == "true" && "$QUIET" != "true" && -n "$output" ]] && printf "%s\n" "$output"

        if [[ $exit_code -eq 0 ]]; then
            return 0
        fi

        # A pin refusal is not a transient network error, even when the
        # diagnostic contains retry-looking text (for example in the URL).
        if update_is_pin_failure "$exit_code" "${1:-}"; then
            return "$exit_code"
        fi

        # Hold/backoff skips (issue #357) are deliberate; never retry them.
        if [[ $exit_code -eq $UPDATE_EXIT_HELD || $exit_code -eq $UPDATE_EXIT_ROLLBACK_BACKOFF ]]; then
            return "$exit_code"
        fi

        if update_is_transient_failure_output "$output" && [[ $attempt -lt $max_attempts ]]; then
            local sleep_secs
            sleep_secs="$(update_retry_sleep_seconds "$attempt")"
            log_to_file "Transient error detected for $desc, retrying in ${sleep_secs}s (attempt $attempt/$max_attempts)"
            sleep "$sleep_secs"
            ((attempt += 1))
            continue
        fi

        break
    done

    return "$exit_code"
}

update_shell_tool_state_improved() {
    local before_path="${1:-}"
    local before_version="${2:-unknown}"
    local after_path="${3:-}"
    local after_version="${4:-unknown}"

    [[ -n "$after_path" && -x "$after_path" ]] || return 1
    [[ -n "$after_version" && "$after_version" != "unknown" ]] || return 1

    [[ -z "$before_path" || "$after_path" != "$before_path" || "$after_version" != "$before_version" ]]
}

update_write_atuin_guard_wrapper() {
    local wrapper_path="${1:-}"
    local real_bin="${2:-}"
    local real_bin_q=""
    local backup_path=""

    [[ -n "$wrapper_path" && -n "$real_bin" && -x "$real_bin" && ! -d "$real_bin" ]] || return 1
    # A command-name directory is user data, and a custom bin directory can
    # alias the payload directory itself. Neither may be replaced by a wrapper.
    [[ ! -d "$wrapper_path" ]] || return 1
    if [[ ! -L "$wrapper_path" && "$wrapper_path" -ef "$real_bin" ]]; then
        return 1
    fi
    printf -v real_bin_q '%q' "$real_bin"

    if [[ -e "$wrapper_path" || -L "$wrapper_path" ]]; then
        if [[ ! -L "$wrapper_path" ]] && grep -Fq "agent hook integration disabled by ACFS" "$wrapper_path" 2>/dev/null; then
            :
        else
            backup_path="${wrapper_path}.acfs-backup.$(date +%s).$$"
            mv "$wrapper_path" "$backup_path" 2>/dev/null || return 1
        fi
    fi

    {
        cat <<'ATUIN_ACFS_WRAPPER_HEAD'
#!/usr/bin/env bash
set -euo pipefail

real_atuin_bin="${ATUIN_REAL_BIN:-}"
if [[ -z "$real_atuin_bin" ]]; then
ATUIN_ACFS_WRAPPER_HEAD
        printf '    real_atuin_bin=%s\n' "$real_bin_q"
        cat <<'ATUIN_ACFS_WRAPPER_TAIL'
fi

if [[ ! -x "$real_atuin_bin" ]]; then
    echo "atuin wrapper: real atuin binary not found at $real_atuin_bin" >&2
    exit 127
fi

if [[ "${1:-}" == "hook" ]]; then
    # atuin wrapper: agent hook integration disabled by ACFS
    # A running agent can retain hook configuration after its config file is
    # repaired. Consume the payload before exiting so the writer never sees
    # EPIPE while that stale process winds down.
    cat >/dev/null || true
    exit 0
fi

_acfs_atuin_agent_context() {
    local parent_comm=""

    if [[ -n "${CODEX_CI:-}" || -n "${CODEX_THREAD_ID:-}" || -n "${CLAUDE_PROJECT_DIR:-}" || -n "${AGENT_NAME:-}" ]]; then
        return 0
    fi

    # Linux: read the parent name directly. `ps -p` still walks every /proc entry,
    # which cost ~0.8 s per typed command on a 2,600-process host (trj, 2026-10-14).
    if [[ -r "/proc/${PPID:-0}/comm" ]]; then
        IFS= read -r parent_comm < "/proc/${PPID:-0}/comm" || parent_comm=""
    else
        parent_comm="$(ps -o comm= -p "${PPID:-0}" 2>/dev/null || true)"
    fi
    case "$parent_comm" in
        claude|codex|cod|cc|agy|antigravity|agy-locked|gmi|gemini|bun|node) return 0 ;;
        *) return 1 ;;
    esac
}

if [[ "${1:-}" == "history" && ( "${2:-}" == "start" || "${2:-}" == "end" ) ]] && _acfs_atuin_agent_context; then
    exit 0
fi

exec "$real_atuin_bin" "$@"
ATUIN_ACFS_WRAPPER_TAIL
    } > "$wrapper_path" || return 1
    chmod 0755 "$wrapper_path"
}

update_strip_atuin_agent_hooks_from_config() {
    local config_path="${1:-}"
    local current_json=""
    local cleaned_json=""

    [[ -f "$config_path" ]] || return 0
    command -v jq >/dev/null 2>&1 || return 1

    current_json="$(cat "$config_path")" || return 1
    cleaned_json="$(jq '
        def is_atuin_agent_hook:
          ((.command? // "") | type) == "string"
          and ((.command? // "") | test("(^|[[:space:]])([^[:space:]]*/)?atuin[[:space:]]+hook[[:space:]]+(claude-code|codex|pi)([[:space:]]|$)"));
        if (.hooks | type) == "object" then
          .hooks |= with_entries(
            if (.value | type) == "array" then
              .value |= map(
                if (.hooks | type) == "array" then
                  .hooks |= map(select(is_atuin_agent_hook | not))
                else . end
              )
              | .value |= map(select(((.hooks | type) != "array") or ((.hooks | length) > 0)))
            else . end
          )
          | .hooks |= with_entries(select(((.value | type) != "array") or ((.value | length) > 0)))
        else . end
    ' "$config_path")" || return 1

    if [[ "$cleaned_json" != "$current_json" ]]; then
        printf '%s\n' "$cleaned_json" > "$config_path" || return 1
        log_to_file "Removed Atuin agent hooks from $config_path"
    fi
}

update_disable_atuin_agent_integrations() {
    local target_home="${1:-}"
    local pi_extension=""
    local current_pi_extension=""
    local desired_pi_extension=""

    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != "/" ]] || return 1

    update_strip_atuin_agent_hooks_from_config "$target_home/.codex/hooks.json" || return 1
    update_strip_atuin_agent_hooks_from_config "$target_home/.claude/settings.json" || return 1

    pi_extension="$target_home/.pi/agent/extensions/atuin.ts"
    if [[ -f "$pi_extension" ]]; then
        current_pi_extension="$(cat "$pi_extension")" || return 1
        desired_pi_extension="$(cat <<'ATUIN_PI_DISABLED'
/** Atuin integration intentionally disabled by ACFS. */
export default function atuinDisabled(): void {
	// Keep this no-op module so the upstream installer does not recreate hooks.
}
ATUIN_PI_DISABLED
        )"
        if [[ "$current_pi_extension" == "$desired_pi_extension" ]]; then
            return 0
        fi
        printf '%s\n' "$desired_pi_extension" > "$pi_extension" || return 1
        log_to_file "Disabled Atuin pi extension: $pi_extension"
    fi
}

update_repair_atuin_install() {
    local target_user=""
    local target_home=""
    local preferred_src=""
    local primary_dir=""
    local user_bin=""
    local installed_wrapper=false

    target_user="$(update_target_user)"
    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    [[ -n "$target_home" ]] && preferred_src="$target_home/.atuin/bin/atuin"
    primary_dir="$(update_preferred_user_bin_dir 2>/dev/null || true)"
    user_bin="$(update_default_user_bin_dir 2>/dev/null || true)"
    local -a bin_dirs=()
    local dir=""

    [[ -n "$primary_dir" ]] && bin_dirs+=("$primary_dir")
    if [[ -n "$user_bin" && "$user_bin" != "$primary_dir" ]]; then
        bin_dirs+=("$user_bin")
    fi

    if [[ -x "$preferred_src" && ! -d "$preferred_src" ]]; then
        for dir in "${bin_dirs[@]}"; do
            [[ -n "$dir" ]] || continue
            mkdir -p "$dir" 2>/dev/null || return 1
            if [[ "${EUID:-$(id -u)}" -eq 0 && -n "$target_home" && "$dir" == "$target_home/"* ]]; then
                local chown_dir="$dir"
                while [[ "$chown_dir" == "$target_home/"* && "$chown_dir" != "$target_home" ]]; do
                    chown "$target_user:$target_user" "$chown_dir" 2>/dev/null || chown "$target_user" "$chown_dir" 2>/dev/null || true
                    chown_dir="${chown_dir%/*}"
                done
            fi
            if update_write_atuin_guard_wrapper "$dir/atuin" "$preferred_src" 2>/dev/null; then
                installed_wrapper=true
                if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
                    chown "$target_user:$target_user" "$dir/atuin" 2>/dev/null || chown "$target_user" "$dir/atuin" 2>/dev/null || true
                fi
                log_to_file "Atuin guard wrapper installed: $dir/atuin -> $preferred_src"
            else
                return 1
            fi
        done
    fi

    if [[ "$installed_wrapper" != true ]]; then
        return 1
    fi

    update_disable_atuin_agent_integrations "$target_home" || return 1

    hash -r 2>/dev/null || true

    local resolved_bin=""
    resolved_bin="$(update_tool_binary_path "atuin" 2>/dev/null || true)"
    [[ -n "$resolved_bin" && -x "$resolved_bin" ]] || return 1
    update_verify_native_command "$resolved_bin" >/dev/null 2>&1
}

update_repair_zoxide_install() {
    local primary_dir=""
    local user_bin=""

    primary_dir="$(update_preferred_user_bin_dir 2>/dev/null || true)"
    user_bin="$(update_default_user_bin_dir 2>/dev/null || true)"

    # The upstream zoxide installer writes to ~/.local/bin by default. When ACFS
    # uses a custom bin_dir that comes earlier in PATH, keep that shim pointed at
    # the freshly reinstalled binary so shells don't continue resolving a stale
    # copy from the custom directory.
    if [[ -n "$primary_dir" && -n "$user_bin" && "$primary_dir" != "$user_bin" ]]; then
        local preferred_src="$user_bin/zoxide"
        [[ -x "$preferred_src" && ! -d "$preferred_src" && ! -d "$primary_dir/zoxide" ]] || return 1
        mkdir -p "$primary_dir" 2>/dev/null || return 1
        # Distinct spellings can name the same directory. Check after mkdir:
        # a path like new/../.local/bin becomes resolvable only when new exists.
        # Relinking through that alias would replace the payload with itself.
        if [[ ! "$primary_dir" -ef "$user_bin" ]]; then
            if ln -sfn -- "$preferred_src" "$primary_dir/zoxide" 2>/dev/null; then
                log_to_file "Zoxide symlink normalized: $primary_dir/zoxide -> $preferred_src"
            else
                return 1
            fi
        fi
    fi

    hash -r 2>/dev/null || true

    local resolved_bin=""
    resolved_bin="$(update_tool_binary_path "zoxide" 2>/dev/null || true)"
    [[ -n "$resolved_bin" && -x "$resolved_bin" ]] || return 1
    update_verify_native_command "$resolved_bin" >/dev/null 2>&1
}

update_repair_uv_install() {
    local primary_dir=""
    local user_bin=""

    primary_dir="$(update_preferred_user_bin_dir 2>/dev/null || true)"
    user_bin="$(update_default_user_bin_dir 2>/dev/null || true)"

    # The official uv installer writes uv/uvx to ~/.local/bin by default.
    # If ACFS has a custom bin_dir earlier in PATH, keep that directory pointed
    # at the freshly installed target-user binaries.
    if [[ -n "$primary_dir" && -n "$user_bin" && "$primary_dir" != "$user_bin" ]]; then
        local preferred_src=""
        local binary_name=""
        mkdir -p "$primary_dir" 2>/dev/null || return 1
        # Compare actual directories after creation, as with Zoxide. Replacing
        # a payload through an alternate directory spelling would link it to
        # itself rather than publish a usable command.
        if [[ ! "$primary_dir" -ef "$user_bin" ]]; then
            # Validate the complete pair before changing either entrypoint.
            # ln otherwise follows a directory destination and can leave an
            # old custom command in use while a repaired copy exists elsewhere.
            for binary_name in uv uvx; do
                preferred_src="$user_bin/$binary_name"
                [[ -f "$preferred_src" && -x "$preferred_src" && ! -d "$primary_dir/$binary_name" ]] || return 1
            done
            for binary_name in uv uvx; do
                preferred_src="$user_bin/$binary_name"
                ln -sfn -- "$preferred_src" "$primary_dir/$binary_name" 2>/dev/null || return 1
                log_to_file "uv symlink normalized: $primary_dir/$binary_name -> $preferred_src"
            done
        fi
    fi

    hash -r 2>/dev/null || true

    local resolved_bin=""
    resolved_bin="$(update_tool_binary_path "uv" 2>/dev/null || true)"
    [[ -n "$resolved_bin" && -x "$resolved_bin" ]] || return 1
    update_verify_native_command "$resolved_bin" >/dev/null 2>&1
}

update_run_verified_installer_with_shell_repair() {
    local desc="$1"
    local tool="$2"
    local repair_fn="$3"
    shift 3

    local before_path=""
    local before_version="unknown"
    local after_path=""
    local after_version="unknown"
    local exit_code=0

    before_path="$(update_tool_binary_path "$tool" 2>/dev/null || true)"
    before_version="$(get_version "$tool")"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "$desc" "dry-run: verified installer + repair"
        return 0
    fi

    log_item "run" "$desc"
    update_run_command_capture_with_retry "$desc" update_run_verified_installer "$tool" "$@" || exit_code=$?

    if [[ $exit_code -eq $UPDATE_EXIT_HELD && -n "$UPDATE_LAST_HOLD_DETAILS" ]]; then
        update_finish_cmd_skip "$desc" "HELD: $UPDATE_LAST_HOLD_DETAILS"
        update_note_held_tool "$tool"
        return 0
    fi
    if [[ $exit_code -eq $UPDATE_EXIT_ROLLBACK_BACKOFF && -n "$UPDATE_LAST_BACKOFF_DETAILS" ]]; then
        update_finish_cmd_skip "$desc" "BACKOFF: $UPDATE_LAST_BACKOFF_DETAILS"
        update_note_backoff_failure "$desc"
        return 0
    fi
    if update_is_pin_failure "$exit_code" update_run_verified_installer; then
        # A shim repair cannot make rejected installer bytes trustworthy. Keep
        # this refusal visible and do not mutate the installed configuration.
        update_finish_cmd_pin_failure "$desc"
        return "$UPDATE_EXIT_CHECKSUM"
    fi

    if ! "$repair_fn" >/dev/null 2>&1; then
        # A runnable payload is not enough: Atuin also requires guarded
        # launchers and removal of its agent hooks, and custom bin paths must
        # resolve to the repaired tool before this update can report success.
        update_finish_cmd_fail "$desc" "post-install repair failed"
        return 1
    fi
    after_path="$(update_tool_binary_path "$tool" 2>/dev/null || true)"
    after_version="$(get_version "$tool")"

    if [[ $exit_code -eq 0 ]]; then
        if [[ -n "$after_path" && -x "$after_path" && "$after_version" != "unknown" ]]; then
            update_finish_cmd_ok "$desc"
            return 0
        fi
        update_finish_cmd_fail "$desc" "installer completed but binary verification failed"
        return 1
    fi

    if update_shell_tool_state_improved "$before_path" "$before_version" "$after_path" "$after_version"; then
        update_finish_cmd_ok "$desc" "verified repaired binary at ${after_path} (${after_version})"
        return 0
    fi

    if update_is_transient_failure_output "$UPDATE_LAST_COMMAND_OUTPUT" && [[ -n "$after_path" && -x "$after_path" && "$after_version" != "unknown" ]]; then
        update_finish_cmd_skip "$desc" "upstream temporarily unavailable; existing ${tool} ${after_version} remains installed"
        return 0
    fi

    update_finish_cmd_fail "$desc" "installer exited ${exit_code}"
    return 1
}

update_create_target_readable_temp_file() {
    local prefix="${1:-}"
    local candidate=""
    local tmpdir_candidate=""
    local template=""
    local tmp_file=""
    local mktemp_bin=""
    local chmod_bin=""
    local rm_bin=""
    local dir_uid=""
    local file_uid=""
    local -a candidate_dirs=()
    local -a templates=()
    local duplicate_template="false"

    [[ -n "$prefix" ]] || {
        echo "update_create_target_readable_temp_file requires a prefix" >&2
        return 1
    }
    case "$prefix" in
        .|..|*[!A-Za-z0-9._+-]*)
            echo "Invalid temp file prefix: $prefix" >&2
            return 1
            ;;
    esac

    mktemp_bin="$(update_system_binary_path mktemp 2>/dev/null || true)"
    chmod_bin="$(update_system_binary_path chmod 2>/dev/null || true)"
    rm_bin="$(update_system_binary_path rm 2>/dev/null || true)"
    local stat_bin=""
    stat_bin="$(update_system_binary_path stat 2>/dev/null || true)"
    if [[ -z "$mktemp_bin" || -z "$chmod_bin" || -z "$rm_bin" || -z "$stat_bin" ]]; then
        echo "Trusted temp-file helpers unavailable" >&2
        return 1
    fi
    local head_bin=""
    head_bin="$(update_system_binary_path head 2>/dev/null || true)"

    # Verified bytes are executed later under a different user identity. Keep
    # the pathname anchored below fixed system-owned temp roots: validating
    # only an environment-selected final directory is insufficient because an
    # attacker who owns one of its ancestors can rename and replace that
    # directory after validation. Never create or follow an override path here.
    candidate_dirs+=("/tmp" "/var/tmp")

    for candidate in "${candidate_dirs[@]}"; do
        tmpdir_candidate="${candidate%/}"
        [[ -n "$tmpdir_candidate" ]] || continue
        [[ "$tmpdir_candidate" == /* ]] || continue
        [[ "$tmpdir_candidate" != "/" ]] || continue
        [[ "$tmpdir_candidate" != *[[:space:]]* ]] || continue

        duplicate_template="false"
        for template in "${templates[@]}"; do
            if [[ "$template" == "$tmpdir_candidate/${prefix}.XXXXXX" ]]; then
                duplicate_template="true"
                break
            fi
        done
        [[ "$duplicate_template" == "false" ]] || continue

        [[ -d "$tmpdir_candidate" && ! -L "$tmpdir_candidate" && -w "$tmpdir_candidate" ]] || continue
        # The verified installer script is staged here and executed later as
        # the target user. In a world-writable directory without the sticky
        # bit (for example, a misconfigured 0777 system temp root) any local user could swap
        # the file between verification and execution, so skip such dirs.
        # Group-writable shared directories have the same replacement risk.
        local dir_mode=""
        local dir_mode_value=0
        dir_mode="$("$stat_bin" -c '%a' "$tmpdir_candidate" 2>/dev/null || "$stat_bin" -f '%Lp' "$tmpdir_candidate" 2>/dev/null || true)"
        dir_uid="$("$stat_bin" -c '%u' "$tmpdir_candidate" 2>/dev/null || "$stat_bin" -f '%u' "$tmpdir_candidate" 2>/dev/null || true)"
        if [[ ! "$dir_mode" =~ ^[0-7]{3,4}$ ]] || [[ ! "$dir_uid" =~ ^[0-9]+$ ]]; then
            continue
        fi
        # An untrusted directory owner can chmod or rename the directory after
        # this check even when its current mode is 0755. Root and the updater's
        # own identity are the only owners that can safely anchor the path.
        if [[ "$dir_uid" != "0" && "$dir_uid" != "$EUID" ]]; then
            continue
        fi
        dir_mode_value=$((8#$dir_mode))
        if (( (dir_mode_value & 0022) != 0 )); then
            # Sticky directories protect a file from peer users, but the
            # directory owner can still unlink/replace any entry. Ownership is
            # trusted above; require sticky semantics against every peer user.
            if [[ ! -k "$tmpdir_candidate" ]]; then
                continue
            fi
        fi
        templates+=("$tmpdir_candidate/${prefix}.XXXXXX")
    done

    for template in "${templates[@]}"; do
        tmp_file="$("$mktemp_bin" "$template" 2>/dev/null || true)"
        [[ -n "$tmp_file" ]] || continue
        if ! "$chmod_bin" 0755 "$tmp_file" 2>/dev/null; then
            "$rm_bin" -f -- "$tmp_file" 2>/dev/null || true
            continue
        fi
        file_uid="$("$stat_bin" -c '%u' "$tmp_file" 2>/dev/null || "$stat_bin" -f '%u' "$tmp_file" 2>/dev/null || true)"
        if [[ ! -f "$tmp_file" || -L "$tmp_file" || "$file_uid" != "$EUID" ]]; then
            "$rm_bin" -f -- "$tmp_file" 2>/dev/null || true
            continue
        fi
        # Once a per-user tmpfs quota on /tmp is spent (systemd 256+ usrquota)
        # mktemp still succeeds and only the data write fails, which broke
        # every verified installer on fmd. Test a write before choosing a dir.
        if [[ -n "$head_bin" ]] && ! "$head_bin" -c 1048576 /dev/zero > "$tmp_file" 2>/dev/null; then
            "$rm_bin" -f -- "$tmp_file" 2>/dev/null || true
            continue
        fi
        : > "$tmp_file"
        if update_run_in_target_context "" test -r "$tmp_file" >/dev/null 2>&1; then
            printf '%s\n' "$tmp_file"
            return 0
        fi
        "$rm_bin" -f -- "$tmp_file" 2>/dev/null || true
    done

    echo "Failed to create a target-readable temp file for $prefix" >&2
    return 1
}

# Bounded command execution: detached stdin (so nothing blocks on input) plus a hard
# timeout for external commands. The main hang this guards against is run_cmd's output
# capture blocking forever on a child that leaks an inherited fd — that is handled by
# the temp-file capture below and applies to everything, including shell functions.
#
# IMPORTANT: `timeout` (like `setsid`) execs its argument and CANNOT run a shell
# function or builtin — and acfs wraps most commands in functions
# (update_run_in_target_context, update_run_verified_installer, ...). Wrapping those in
# `timeout` makes them fail with exit 127 ("No such file or directory"). So the hard
# timeout is applied ONLY when the command is a real external executable; functions run
# directly and rely on the temp-file capture to stay hang-proof. Override the ceiling
# with UPDATE_CMD_TIMEOUT.
_run_bounded() {
    if [[ "$(type -t -- "${1:-}" 2>/dev/null)" == "file" ]]; then
        local timeout_bin=""
        timeout_bin="$(update_system_binary_path timeout)" || {
            printf 'Cannot enforce external update command deadline: GNU timeout unavailable.\n' >&2
            return 127
        }
        "$timeout_bin" --kill-after=30s "${UPDATE_CMD_TIMEOUT:-1800}" "$@" </dev/null
    else
        "$@" </dev/null
    fi
}

run_cmd() {
    local desc="$1"
    shift
    local cmd_display=""
    cmd_display=$(printf '%q ' "$@")

    # Stale hold/backoff details from an earlier tool must not misclassify an
    # unrelated exit code (issue #357).
    UPDATE_LAST_HOLD_DETAILS=""
    UPDATE_LAST_HOLD_TOOL=""
    UPDATE_LAST_BACKOFF_DETAILS=""
    UPDATE_LAST_CURRENT_DETAILS=""

    log_to_file "Running: $cmd_display"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "$desc" "dry-run: $cmd_display"
        return 0
    fi

    log_item "run" "$desc"

    local exit_code=0

    # In verbose mode, stream command output to the console AND log file.
    # In non-verbose mode, capture output for logging without flooding the terminal.
    if [[ "$VERBOSE" == "true" ]]; then
        if [[ -n "${UPDATE_LOG_FILE:-}" ]]; then
            # Separate commands in the log for readability.
            {
                echo ""
                echo "----- COMMAND: $cmd_display"
            } >> "$UPDATE_LOG_FILE"
        fi

        if [[ "$QUIET" != "true" ]] && [[ -n "${UPDATE_LOG_FILE:-}" ]]; then
            # Preserve caller-shell state and live output without waiting on
            # a descendant that inherited the command's stdout/stderr.
            update_run_streamed_command _run_bounded "$@" || exit_code=$?
        elif [[ -n "${UPDATE_LOG_FILE:-}" ]]; then
            if _run_bounded "$@" >> "$UPDATE_LOG_FILE" 2>&1; then
                exit_code=0
            else
                exit_code=$?
            fi
        else
            # Should not happen (init_logging sets UPDATE_LOG_FILE), but keep a safe fallback.
            if [[ "$QUIET" != "true" ]]; then
                _run_bounded "$@" || exit_code=$?
            else
                _run_bounded "$@" >/dev/null 2>&1 || exit_code=$?
            fi
        fi
    else
        # Non-verbose: capture output to a temp FILE rather than a command-substitution
        # pipe. Command substitution blocks until the pipe reaches EOF, which never
        # happens if a child leaks the inherited write fd — that is how a single stuck
        # `cargo install` used to hang the entire update. With a file, once the
        # foreground command returns we simply read whatever it wrote. _run_bounded
        # adds the hard timeout + detached stdin.
        local output="" _rc_tmp=""
        _rc_tmp="$(mktemp "${TMPDIR:-/tmp}/acfs-run.XXXXXX" 2>/dev/null || true)"
        if [[ -n "$_rc_tmp" ]]; then
            _run_bounded "$@" >"$_rc_tmp" 2>&1 || exit_code=$?
            output="$(cat "$_rc_tmp" 2>/dev/null || true)"
            rm -f "$_rc_tmp" 2>/dev/null || true
        else
            output=$(_run_bounded "$@" 2>&1) || exit_code=$?
        fi
        [[ -n "$output" ]] && log_to_file "Output: $output"
        # These are also valid native command statuses. The ordinary failure
        # log below preserves them without inventing an elapsed duration or
        # attributing a tool-specific deadline to this caller's global limit.
    fi

    if [[ $exit_code -eq 0 ]]; then
        if [[ -n "$UPDATE_LAST_CURRENT_DETAILS" ]]; then
            update_finish_cmd_skip "$desc" "$UPDATE_LAST_CURRENT_DETAILS"
            return 0
        fi
        # Move cursor up and overwrite (only in non-verbose, non-quiet mode)
        if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
            printf "\033[1A\033[2K  ${GREEN}[ok]${NC} %s\n" "$desc"
        elif [[ "$QUIET" != "true" ]]; then
            printf "  ${GREEN}[ok]${NC} %s\n" "$desc"
        fi
        log_to_file "Success: $desc"
        ((SUCCESS_COUNT += 1))
        return 0
    elif update_is_pin_failure "$exit_code" "${1:-}"; then
        update_finish_cmd_pin_failure "$desc"
        return 0
    elif [[ $exit_code -eq $UPDATE_EXIT_HELD && -n "$UPDATE_LAST_HOLD_DETAILS" ]]; then
        # A held tool is a deliberate skip, not a failure (issue #357). The
        # details globals were reset at the top of this call and can only have
        # been set by the hold check inside this command's own call chain.
        update_finish_cmd_skip "$desc" "HELD: $UPDATE_LAST_HOLD_DETAILS"
        update_note_held_tool "$UPDATE_LAST_HOLD_TOOL"
        return 0
    elif [[ $exit_code -eq $UPDATE_EXIT_ROLLBACK_BACKOFF && -n "$UPDATE_LAST_BACKOFF_DETAILS" ]]; then
        update_finish_cmd_skip "$desc" "BACKOFF: $UPDATE_LAST_BACKOFF_DETAILS"
        update_note_backoff_failure "$desc"
        return 0
    else
        if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
            printf "\033[1A\033[2K  ${RED}[fail]${NC} %s\n" "$desc"
        else
            printf "  ${RED}[fail]${NC} %s\n" "$desc"
        fi
        log_to_file "Failed: $desc (exit code: $exit_code)"
        ((FAIL_COUNT += 1))

        # Handle abort-on-failure
        if [[ "$ABORT_ON_FAILURE" == "true" ]]; then
            echo -e "${RED}Aborting due to failure (--abort-on-failure)${NC}"
            log_to_file "ABORT: Stopping due to --abort-on-failure"
            exit 1
        fi
        return 0
    fi
}

# Run bun command with retry logic for transient failures
# Usage: run_cmd_bun_with_retry "description" bun_bin install -g --trust pkg@latest
run_cmd_bun_with_retry() {
    local desc="$1"
    shift
    local max_attempts
    max_attempts="$(update_retry_max_attempts)"
    local attempt=1
    local exit_code=0
    local output=""
    local cmd_display=""
    cmd_display=$(printf '%q ' "$@")

    log_to_file "Running (with retry): $cmd_display"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "$desc" "dry-run: $cmd_display"
        return 0
    fi

    log_item "run" "$desc"

    while [[ $attempt -le $max_attempts ]]; do
        exit_code=0
        output=""

        if [[ "$VERBOSE" == "true" && -n "${UPDATE_LOG_FILE:-}" ]]; then
            # Separate commands in the log for readability.
            {
                echo ""
                echo "----- COMMAND (attempt $attempt/$max_attempts): $cmd_display"
            } >> "$UPDATE_LOG_FILE"
        fi
        update_capture_command "$@" || exit_code=$?
        output="$UPDATE_LAST_COMMAND_OUTPUT"
        if [[ "$VERBOSE" == "true" && -n "${UPDATE_LOG_FILE:-}" ]]; then
            [[ -n "$output" ]] && printf '%s\n' "$output" >> "$UPDATE_LOG_FILE"
        else
            [[ -n "$output" ]] && log_to_file "Output: $output"
        fi
        [[ "$VERBOSE" == "true" && "$QUIET" != "true" && -n "$output" ]] && printf '%s\n' "$output"

        if [[ $exit_code -eq 0 ]]; then
            # Move cursor up and overwrite (only in non-verbose, non-quiet mode)
            if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
                printf "\033[1A\033[2K  ${GREEN}[ok]${NC} %s\n" "$desc"
            elif [[ "$QUIET" != "true" ]]; then
                printf "  ${GREEN}[ok]${NC} %s\n" "$desc"
            fi
            log_to_file "Success: $desc"
            ((SUCCESS_COUNT += 1))
            return 0
        fi

        # Check for transient errors that warrant a retry
        local is_transient=false
        if update_is_transient_failure_output "$output"; then
            is_transient=true
        fi

        if [[ "$is_transient" == "true" ]] && [[ $attempt -lt $max_attempts ]]; then
            local sleep_secs
            sleep_secs="$(update_retry_sleep_seconds "$attempt")"
            log_to_file "Transient error detected, retrying in ${sleep_secs}s (attempt $attempt/$max_attempts)"

            if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
                printf "\033[1A\033[2K  ${YELLOW}[retry]${NC} %s (attempt %d/%d)\n" "$desc" "$attempt" "$max_attempts"
            elif [[ "$QUIET" != "true" ]]; then
                printf "  ${YELLOW}[retry]${NC} %s (attempt %d/%d)\n" "$desc" "$attempt" "$max_attempts"
            fi

            # Clear bun's tmp cache to avoid stale locks in the target runtime home.
            local bun_runtime_home=""
            local bun_cache_tmp=""
            bun_runtime_home="$(update_runtime_shell_home 2>/dev/null || true)"
            if [[ -n "$bun_runtime_home" ]]; then
                bun_cache_tmp="$bun_runtime_home/.bun/install/cache/.tmp"
            elif [[ -n "${HOME:-}" ]]; then
                bun_cache_tmp="$HOME/.bun/install/cache/.tmp"
            fi
            if [[ -n "$bun_cache_tmp" && -d "$bun_cache_tmp" ]]; then
                rm -rf "$bun_cache_tmp" 2>/dev/null || true
                log_to_file "Cleared bun cache .tmp directory"
            fi

            sleep "$sleep_secs"
            ((attempt += 1))

            # Re-display "running" status for the retry
            if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
                log_item "run" "$desc"
            fi
        else
            break
        fi
    done

    # Final failure
    if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
        printf "\033[1A\033[2K  ${RED}[fail]${NC} %s\n" "$desc"
    else
        printf "  ${RED}[fail]${NC} %s\n" "$desc"
    fi
    log_to_file "Failed: $desc (exit code: $exit_code after $attempt attempts)"
    ((FAIL_COUNT += 1))

    if [[ "$ABORT_ON_FAILURE" == "true" ]]; then
        echo -e "${RED}Aborting due to failure (--abort-on-failure)${NC}"
        log_to_file "ABORT: Stopping due to --abort-on-failure"
        exit 1
    fi
    return 0
}

update_is_transient_failure_output() {
    local output="${1:-}"

    [[ -n "$output" ]] || return 1

    # Recovery failures are terminal for this attempt, even when an upstream
    # diagnostic also mentions a network error. Retrying would immediately
    # hit the newly recorded backoff and hide a damaged install as a skip.
    case "$output" in
        *"POST-INSTALL VERIFICATION FAILED for "*|*"ROLLBACK FAILED for "*) return 1 ;;
    esac

    # HTTP status codes must be whole tokens: a bare '500' also matched
    # version strings like 2.500.1, and a bare 'curl:' matched permanent
    # failures such as 'curl: (22) ... 404', which then retried forever and
    # were reported as 'upstream temporarily unavailable'. Only curl's network
    # exit codes (DNS, connect, timeout, SSL, empty reply, recv) are transient.
    printf '%s\n' "$output" | grep -qiE \
        'failed to map segment|ENOENT|EACCES|EAGAIN|Connection reset|timed out|rate limit|API rate limit exceeded|too many requests|(^|[^0-9.])(429|50[0-4])([^0-9.]|$)|TLS|temporary failure|connection refused|reset by peer|network is unreachable|could not resolve host|curl: \((6|7|28|35|52|56)\)|wget:|failed to download|download.*failed|unable to fetch some archives|could not fetch release info|version [^[:space:]]+ was not found'
}

update_retry_max_attempts() {
    local raw="${ACFS_UPDATE_RETRY_MAX_ATTEMPTS:-3}"

    if [[ -z "$raw" || ! "$raw" =~ ^[0-9]+$ ]]; then
        printf '3\n'
        return 0
    fi

    while [[ "${#raw}" -gt 1 && "$raw" == 0* ]]; do
        raw="${raw#0}"
    done

    if [[ "$raw" =~ ^0+$ ]]; then
        printf '1\n'
        return 0
    fi

    if [[ "${#raw}" -gt 2 ]] || ((10#$raw > 20)); then
        printf '20\n'
        return 0
    fi

    printf '%d\n' "$((10#$raw))"
}

update_retry_sleep_seconds() {
    local attempt="${1:-1}"

    if [[ -z "$attempt" || ! "$attempt" =~ ^[0-9]+$ || "$attempt" =~ ^0+$ ]]; then
        attempt=1
    else
        while [[ "${#attempt}" -gt 1 && "$attempt" == 0* ]]; do
            attempt="${attempt#0}"
        done
        if [[ "${#attempt}" -gt 2 ]] || ((10#$attempt > 20)); then
            attempt=20
        else
            attempt="$((10#$attempt))"
        fi
    fi

    if [[ -n "${ACFS_UPDATE_RETRY_SLEEP_SECONDS:-}" ]]; then
        if [[ "$ACFS_UPDATE_RETRY_SLEEP_SECONDS" =~ ^[0-9]+$ ]]; then
            local raw_sleep="$ACFS_UPDATE_RETRY_SLEEP_SECONDS"
            while [[ "${#raw_sleep}" -gt 1 && "$raw_sleep" == 0* ]]; do
                raw_sleep="${raw_sleep#0}"
            done
            if [[ "${#raw_sleep}" -gt 3 ]] || ((10#$raw_sleep > 300)); then
                printf '300\n'
            else
                printf '%d\n' "$((10#$raw_sleep))"
            fi
        else
            printf '%s\n' "$((attempt * 2))"
        fi
        return 0
    fi

    printf '%s\n' "$((attempt * 2))"
}

_run_cmd_with_retry_internal() {
    local desc="$1"
    local failure_mode="$2"
    shift 2

    local max_attempts
    max_attempts="$(update_retry_max_attempts)"
    local attempt=1
    local exit_code=0
    local output=""
    local cmd_display=""
    cmd_display=$(printf '%q ' "$@")

    log_to_file "Running (with retry): $cmd_display"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "$desc" "dry-run: $cmd_display"
        return 0
    fi

    log_item "run" "$desc"

    while [[ $attempt -le $max_attempts ]]; do
        exit_code=0
        output=""

        if [[ "$VERBOSE" == "true" && -n "${UPDATE_LOG_FILE:-}" ]]; then
            {
                echo ""
                echo "----- COMMAND (attempt $attempt/$max_attempts): $cmd_display"
            } >> "$UPDATE_LOG_FILE"
        fi
        update_capture_command "$@" || exit_code=$?
        output="$UPDATE_LAST_COMMAND_OUTPUT"
        if [[ "$VERBOSE" == "true" && -n "${UPDATE_LOG_FILE:-}" ]]; then
            [[ -n "$output" ]] && printf '%s\n' "$output" >> "$UPDATE_LOG_FILE"
        else
            [[ -n "$output" ]] && log_to_file "Output: $output"
        fi
        [[ "$VERBOSE" == "true" && "$QUIET" != "true" && -n "$output" ]] && printf '%s\n' "$output"

        if [[ $exit_code -eq 0 ]]; then
            if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
                printf "\033[1A\033[2K  ${GREEN}[ok]${NC} %s\n" "$desc"
            elif [[ "$QUIET" != "true" ]]; then
                printf "  ${GREEN}[ok]${NC} %s\n" "$desc"
            fi
            log_to_file "Success: $desc"
            ((SUCCESS_COUNT += 1))
            return 0
        fi

        if update_is_transient_failure_output "$output" && [[ $attempt -lt $max_attempts ]]; then
            local sleep_secs
            sleep_secs="$(update_retry_sleep_seconds "$attempt")"
            log_to_file "Transient error detected, retrying in ${sleep_secs}s (attempt $attempt/$max_attempts)"

            if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
                printf "\033[1A\033[2K  ${YELLOW}[retry]${NC} %s (attempt %d/%d)\n" "$desc" "$attempt" "$max_attempts"
            elif [[ "$QUIET" != "true" ]]; then
                printf "  ${YELLOW}[retry]${NC} %s (attempt %d/%d)\n" "$desc" "$attempt" "$max_attempts"
            fi

            sleep "$sleep_secs"
            ((attempt += 1))

            if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
                log_item "run" "$desc"
            fi
            continue
        fi

        break
    done

    if [[ "$failure_mode" == "fallback" ]]; then
        if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
            printf "\033[1A\033[2K  ${YELLOW}[retry]${NC} %s\n" "$desc"
        elif [[ "$QUIET" != "true" ]]; then
            printf "  ${YELLOW}[retry]${NC} %s\n" "$desc"
        fi
        log_to_file "Failed: $desc (exit code: $exit_code after $attempt attempts), will try fallback"
        return "$exit_code"
    fi

    if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
        printf "\033[1A\033[2K  ${RED}[fail]${NC} %s\n" "$desc"
    else
        printf "  ${RED}[fail]${NC} %s\n" "$desc"
    fi
    log_to_file "Failed: $desc (exit code: $exit_code after $attempt attempts)"
    ((FAIL_COUNT += 1))

    if [[ "$ABORT_ON_FAILURE" == "true" ]]; then
        echo -e "${RED}Aborting due to failure (--abort-on-failure)${NC}"
        log_to_file "ABORT: Stopping due to --abort-on-failure"
        exit 1
    fi

    return "$exit_code"
}

run_cmd_with_retry_status() {
    local desc="$1"
    shift
    _run_cmd_with_retry_internal "$desc" "fail" "$@"
}

run_cmd_attempt_with_retry() {
    local desc="$1"
    shift
    _run_cmd_with_retry_internal "$desc" "fallback" "$@"
}

# Check if command exists
cmd_exists() {
    local cmd="${1:-}"

    [[ -n "$cmd" ]] || return 1
    case "$cmd" in
        .|..) return 1 ;;
        *[!A-Za-z0-9._+-]*) return 1 ;;
    esac

    command -v "$cmd" &>/dev/null
}

# Get sudo (empty if already root)
get_sudo() {
    if [[ $EUID -eq 0 ]]; then
        echo ""
    else
        update_system_binary_path sudo 2>/dev/null || return 1
    fi
}

update_sudo_prefix() {
    local -n _sudo_prefix_ref="$1"
    local env_bin=""
    _sudo_prefix_ref=()

    env_bin="$(update_system_binary_path env 2>/dev/null || true)"
    [[ -n "$env_bin" ]] || return 1

    if [[ $EUID -eq 0 ]]; then
        _sudo_prefix_ref=("$env_bin" "PATH=$UPDATE_PRIVILEGED_PATH")
        return 0
    fi

    local sudo_bin=""
    sudo_bin="$(get_sudo 2>/dev/null || true)"
    [[ -n "$sudo_bin" ]] || return 1
    _sudo_prefix_ref=("$sudo_bin" -n "$env_bin" "PATH=$UPDATE_PRIVILEGED_PATH")
}

update_sudo_display() {
    local -n _sudo_display_ref="$1"
    local sudo_display=""

    if ((${#_sudo_display_ref[@]} > 0)); then
        printf -v sudo_display '%q ' "${_sudo_display_ref[@]}"
    fi
    printf '%s' "$sudo_display"
}

run_cmd_sudo() {
    local desc="$1"
    shift

    local -a sudo_cmd=()
    if ! update_sudo_prefix sudo_cmd; then
        update_finish_cmd_fail "$desc" "sudo unavailable for non-root command"
        return 1
    fi
    run_cmd "$desc" "${sudo_cmd[@]}" "$@"
}

run_cmd_sudo_with_retry_status() {
    local desc="$1"
    shift

    local -a sudo_cmd=()
    if ! update_sudo_prefix sudo_cmd; then
        update_finish_cmd_fail "$desc" "sudo unavailable for non-root command"
        return 1
    fi
    run_cmd_with_retry_status "$desc" "${sudo_cmd[@]}" "$@"
}

run_cmd_sudo_attempt_with_retry() {
    local desc="$1"
    shift

    local -a sudo_cmd=()
    if ! update_sudo_prefix sudo_cmd; then
        update_finish_cmd_fail "$desc" "sudo unavailable for non-root command"
        return 1
    fi
    run_cmd_attempt_with_retry "$desc" "${sudo_cmd[@]}" "$@"
}

update_system_binary_path() {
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

    if [[ "$name" == timeout ]]; then
        # Ubuntu 26.04's uutils timeout cannot KILL TERM-resistant descendants.
        local version=""
        if [[ -x /usr/bin/gnutimeout ]]; then
            builtin printf '%s\n' /usr/bin/gnutimeout
        elif [[ -x /usr/bin/timeout ]] && version="$(LC_ALL=C /usr/bin/timeout --version 2>/dev/null)" \
            && [[ "$version" == 'timeout (GNU coreutils) '* ]]; then
            builtin printf '%s\n' /usr/bin/timeout
        else
            return 1
        fi
        return 0
    fi

    for candidate in \
        "/usr/bin/$name" \
        "/bin/$name" \
        "/usr/sbin/$name" \
        "/sbin/$name"
    do
        [[ -x "$candidate" ]] || continue
        printf '%s\n' "$candidate"
        return 0
    done

    return 1
}

update_curl() {
    local curl_bin=""
    local curl_help=""
    local -a curl_args=(--connect-timeout 30 --max-time 60 -fsSL)

    curl_bin="$(update_system_binary_path curl 2>/dev/null || true)"
    if [[ -z "$curl_bin" ]]; then
        echo "curl not found in trusted system paths" >&2
        return 127
    fi

    if curl_help="$("$curl_bin" --help all 2>/dev/null)" && [[ "$curl_help" == *"--proto"* ]]; then
        curl_args=(--proto '=https' --proto-redir '=https' "${curl_args[@]}")
    fi

    "$curl_bin" "${curl_args[@]}" "$@"
}

update_sha256_file() {
    local filepath="${1:-}"
    local sha_bin=""
    local output=""
    local hash=""

    [[ -r "$filepath" ]] || return 1

    if sha_bin="$(update_system_binary_path sha256sum 2>/dev/null)"; then
        output="$("$sha_bin" "$filepath")" || return 1
    elif sha_bin="$(update_system_binary_path shasum 2>/dev/null)"; then
        output="$("$sha_bin" -a 256 "$filepath")" || return 1
    else
        return 1
    fi

    read -r hash _ <<< "$output"
    [[ -n "$hash" ]] || return 1
    printf '%s\n' "$hash"
}

update_current_user() {
    local current_user=""
    local id_bin=""
    local whoami_bin=""

    id_bin="$(update_system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]]; then
        current_user="$("$id_bin" -un 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]]; then
        whoami_bin="$(update_system_binary_path whoami 2>/dev/null || true)"
        if [[ -n "$whoami_bin" ]]; then
            current_user="$("$whoami_bin" 2>/dev/null || true)"
        fi
    fi

    [[ -n "$current_user" ]] || return 1
    printf '%s\n' "$current_user"
}

update_getent_passwd_entry() {
  local user="${1-}"
  local getent_bin=""
  local passwd_entry=""
  local passwd_line=""
  local printed_any=false

  getent_bin="$(update_system_binary_path getent 2>/dev/null || true)"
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

update_passwd_home_from_entry() {
  local passwd_entry="${1:-}"
  local passwd_home=""

  [[ -n "$passwd_entry" ]] || return 1
  IFS=: read -r _ _ _ _ _ passwd_home _ <<< "$passwd_entry"
  passwd_home="$(update_sanitize_abs_nonroot_path "$passwd_home" 2>/dev/null || true)"
  [[ -n "$passwd_home" ]] || return 1
  printf '%s\n' "$passwd_home"
}

update_validate_target_user() {
    local target_user="${1:-}"

    if [[ -z "$target_user" ]] || [[ ! "$target_user" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
        echo "Invalid TARGET_USER '${target_user:-<empty>}' (expected: lowercase user name like 'ubuntu')" >&2
        return 1
    fi
}

update_target_user() {
    local target_user="${TARGET_USER:-}"
    local current_user=""

    if [[ -n "$target_user" ]]; then
        update_validate_target_user "$target_user" || return 1
        printf '%s\n' "$target_user"
        return 0
    fi

    current_user="$(update_current_user)"
    target_user="${current_user:-ubuntu}"
    update_validate_target_user "$target_user" || return 1
    printf '%s\n' "$target_user"
}

update_existing_home() {
    local home_candidate="${1:-}"

    [[ -n "$home_candidate" ]] || return 1
    home_candidate="${home_candidate%/}"
    [[ -n "$home_candidate" ]] || return 1
    [[ "$home_candidate" == /* ]] || return 1
    [[ "$home_candidate" != "/" ]] || return 1
    [[ -d "$home_candidate" ]] || return 1
    printf '%s\n' "$home_candidate"
}

update_target_home() {
    local target_user="${1:-}"
    local explicit_home=""
    local passwd_entry=""
    local current_user=""
    local current_home=""

    update_validate_target_user "$target_user" || return 1

    explicit_home="$(update_existing_home "${TARGET_HOME:-}" 2>/dev/null || true)"
    current_user="$(update_current_user)"
    if [[ "$target_user" == "root" ]]; then
        printf '%s\n' "/root"
        return 0
    fi
    if [[ -n "$explicit_home" && -z "${TARGET_USER:-}" && "$target_user" == "$current_user" ]]; then
        printf '%s\n' "$explicit_home"
        return 0
    fi

    passwd_entry="$(update_getent_passwd_entry "$target_user" 2>/dev/null || true)"
    if [[ -n "$passwd_entry" ]]; then
        passwd_entry="$(update_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
        passwd_entry="$(update_existing_home "$passwd_entry" 2>/dev/null || true)"
        if [[ -n "$passwd_entry" ]]; then
            printf '%s\n' "${passwd_entry%/}"
            return 0
        fi
    fi

    if [[ "$target_user" == "$current_user" ]]; then
        current_home="$(update_existing_home "${HOME:-}" 2>/dev/null || true)"
        if [[ -n "$current_home" ]] && { [[ -z "$explicit_home" ]] || [[ "$current_home" == "$explicit_home" ]]; }; then
            printf '%s\n' "$current_home"
            return 0
        fi
    fi

    if [[ -n "$explicit_home" && "$target_user" == "$current_user" ]]; then
        printf '%s\n' "$explicit_home"
        return 0
    fi

    return 1
}

update_target_path() {
    local target_home="$1"
    local configured_bin=""
    local target_bin=""
    local current_path="${PATH:-}"
    local dir=""
    local seen_path=":"
    local path_prefix=""
    local -a path_entries=()

    configured_bin="$(update_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$target_home" 2>/dev/null || true)"
    target_bin="${configured_bin:-$target_home/.local/bin}"

    [[ -n "$target_home" ]] || return 1
    [[ "$target_home" == /* ]] || return 1
    [[ "$target_home" != "/" ]] || return 1
    [[ -n "$target_bin" ]] || return 1
    [[ "$target_bin" == /* ]] || return 1
    [[ "$target_bin" != "/" ]] || return 1

    for dir in \
        "$target_bin" \
        "$target_home/.local/bin" \
        "$target_home/.acfs/bin" \
        "$target_home/.bun/bin" \
        "$target_home/.cargo/bin" \
        "$target_home/.atuin/bin" \
        "$target_home/go/bin" \
        "$target_home/google-cloud-sdk/bin" \
        "/usr/local/sbin" \
        "/usr/local/bin" \
        "/usr/sbin" \
        "/usr/bin" \
        "/sbin" \
        "/bin" \
        "/snap/bin"; do
        case "$seen_path" in
            *":$dir:"*) ;;
            *)
                path_entries+=("$dir")
                seen_path="${seen_path}${dir}:"
                ;;
        esac
    done

    path_prefix=$(IFS=:; echo "${path_entries[*]}")
    printf '%s\n' "$path_prefix${current_path:+:$current_path}"
}

update_binary_path() {
    local tool="${1:-}"
    local target_user=""
    local target_home=""
    local primary_bin=""
    local configured_bin=""
    local current_user=""
    local candidate=""

    [[ -n "$tool" ]] || return 1
    case "$tool" in
        .|..) return 1 ;;
        *[!A-Za-z0-9._+-]*) return 1 ;;
    esac

    target_user="$(update_target_user 2>/dev/null || true)"
    update_validate_target_user "$target_user" >/dev/null 2>&1 || return 1

    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    current_user="$(update_current_user)"
    if [[ -z "$target_home" ]] && [[ "$target_user" == "$current_user" ]] && [[ -n "${HOME:-}" ]] && [[ "$HOME" == /* ]] && [[ "$HOME" != "/" ]]; then
        target_home="${HOME%/}"
    fi
    [[ -n "$target_home" ]] || return 1

    primary_bin="$(update_preferred_user_bin_dir 2>/dev/null || true)"
    configured_bin="$(update_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$target_home" 2>/dev/null || true)"
    if [[ -z "$primary_bin" ]] || [[ "$primary_bin" != /* ]] || [[ "$primary_bin" == "/" ]]; then
        primary_bin="${configured_bin:-$target_home/.local/bin}"
    fi

    # A selected runtime has a manifest-owned installation location. An
    # unrelated PATH copy cannot satisfy its repair or become the binary
    # that a scoped update upgrades, snapshots or uses for its packages.
    if [[ "${ACFS_STATE_SELECTION_MODE:-}" == scoped && ( "$tool" == bun || "$tool" == uv ) ]] \
        && update_module_is_selected "lang.$tool"; then
        local -a runtime_paths=("$target_home/.bun/bin/bun")
        if [[ "$tool" == uv ]]; then
            runtime_paths=("$primary_bin/uv" "$target_home/.local/bin/uv")
        fi
        for candidate in "${runtime_paths[@]}"; do
            [[ -f "$candidate" && -x "$candidate" ]] || continue
            printf '%s\n' "$candidate"
            return 0
        done
        return 1
    fi

    for candidate in \
        "$primary_bin/$tool" \
        "$target_home/.local/bin/$tool" \
        "$target_home/.acfs/bin/$tool" \
        "$target_home/.bun/bin/$tool" \
        "$target_home/.cargo/bin/$tool" \
        "$target_home/.atuin/bin/$tool" \
        "$target_home/.opencode/bin/$tool" \
        "$target_home/.grok/bin/$tool" \
        "$target_home/go/bin/$tool" \
        "$target_home/google-cloud-sdk/bin/$tool" \
        "$target_home/bin/$tool" \
        "/usr/local/go/bin/$tool" \
        "/usr/local/bin/$tool" \
        "/usr/local/sbin/$tool" \
        "/usr/bin/$tool" \
        "/bin/$tool" \
        "/usr/sbin/$tool" \
        "/sbin/$tool" \
        "/snap/bin/$tool"; do
        [[ -x "$candidate" ]] || continue
        printf '%s\n' "$candidate"
        return 0
    done

    return 1
}

# Names of exported variables that update_run_in_target_context removes, on top
# of its own list. A function sets it with local for the commands it runs.
UPDATE_TARGET_ENV_UNSET=()

update_run_in_target_context() {
    local bash_env_assignment="${1:-}"
    shift

    local target_user=""
    local current_user=""
    local target_home=""
    local target_path=""
    target_user="$(update_target_user 2>/dev/null || true)"
    update_validate_target_user "$target_user" || return 1
    current_user="$(update_current_user)"
    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    if [[ -z "$target_home" ]] || [[ "$target_home" != /* ]] || [[ "$target_home" == "/" ]]; then
        echo "Unable to resolve TARGET_HOME for '$target_user'; export TARGET_HOME explicitly" >&2
        return 1
    fi
    target_path="$(update_target_path "$target_home" 2>/dev/null || true)"
    [[ -n "$target_path" ]] || {
        echo "Unable to build target PATH for '$target_user'" >&2
        return 1
    }

    local sanitized_acfs_home=""
    local env_assignment=""
    local -a env_args=()
    if [[ "$current_user" != "$target_user" ]]; then
        # Direct library entrypoints retain the invoking UID until this call.
        # HOME alone does not redirect agent configuration, Agent Mail state,
        # or Bun's independently configurable global package/cache stores.
        # The public wrapper applies the same policy before its earlier UID
        # handoff; explicit target-owned assignments below remain supported.
        env_args+=(
            -u CARGO_HOME -u CARGO_TARGET_DIR -u CARGO_INSTALL_ROOT -u RUSTUP_HOME -u RUSTUP_TOOLCHAIN
            -u NVM_DIR -u NVM_BIN -u NVM_INC -u NVM_CD_FLAGS
            -u NVM_NODEJS_ORG_MIRROR -u NVM_IOJS_ORG_MIRROR -u NVM_AUTH_HEADER
            -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_RUNTIME_DIR
            -u BUN_INSTALL_GLOBAL_DIR -u BUN_INSTALL_BIN -u BUN_INSTALL_CACHE_DIR
            -u CLAUDE_CONFIG_DIR -u CODEX_HOME -u DATABASE_URL -u STORAGE_ROOT
            -u ACFS_AGY_MODEL -u ACFS_AGY_EFFORT
            -u NPM_CONFIG_USERCONFIG -u npm_config_userconfig
            -u NPM_CONFIG_GLOBALCONFIG -u npm_config_globalconfig
            -u NPM_CONFIG_CACHE -u npm_config_cache -u NPM_CONFIG_PREFIX -u npm_config_prefix
            -u PREFIX -u NODE_OPTIONS -u NODE_PATH -u BASH_ENV -u ENV
        )
    fi
    local env_name=""
    for env_name in "${UPDATE_TARGET_ENV_UNSET[@]}"; do
        env_args+=(-u "$env_name")
    done
    # BUN_INSTALL keeps `bun install -g` upgrades on the ~/.bun/bin ACFS puts on
    # PATH instead of bun's XDG_CACHE_HOME fallback (#388).
    env_args+=("UV_NO_CONFIG=1" "HOME=$target_home" "PATH=$target_path" "BUN_INSTALL=$target_home/.bun")
    [[ -n "$target_user" ]] && env_args+=("TARGET_USER=$target_user")
    [[ -n "$target_home" ]] && env_args+=("TARGET_HOME=$target_home")
    sanitized_acfs_home="$(update_sanitize_abs_nonroot_path "${ACFS_HOME:-}" 2>/dev/null || true)"
    [[ -n "$sanitized_acfs_home" ]] && env_args+=("ACFS_HOME=$sanitized_acfs_home")
    if [[ -n "$bash_env_assignment" ]]; then
        while IFS= read -r env_assignment || [[ -n "$env_assignment" ]]; do
            [[ -n "$env_assignment" ]] || continue
            if [[ ! "$env_assignment" =~ ^([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]]; then
                echo "Invalid target context env assignment: $env_assignment" >&2
                return 1
            fi
            env_args+=("${BASH_REMATCH[1]}=${BASH_REMATCH[2]}")
        done <<< "$bash_env_assignment"
    fi

    local env_bin=""
    local sh_bin=""
    env_bin="$(update_system_binary_path env 2>/dev/null || true)"
    sh_bin="$(update_system_binary_path sh 2>/dev/null || true)"
    if [[ -z "$env_bin" || -z "$sh_bin" ]]; then
        echo "Cannot build target-user command environment (env/sh unavailable)" >&2
        return 1
    fi

    if [[ "$current_user" == "$target_user" ]]; then
        (
            if ! cd "$target_home"; then
                echo "Unable to enter target home for '$target_user': $target_home" >&2
                exit 1
            fi
            "$env_bin" "${env_args[@]}" "$@"
        )
        return $?
    fi

    # Root already has authority to drop privileges. Prefer runuser, which
    # also works when no-new-privileges prevents sudo from starting.
    local runuser_bin=""
    runuser_bin="$(update_system_binary_path runuser 2>/dev/null || true)"
    if [[ $EUID -eq 0 && -n "$runuser_bin" ]]; then
        "$runuser_bin" -u "$target_user" -- "$env_bin" "${env_args[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "$@"
        return $?
    fi

    local sudo_bin=""
    sudo_bin="$(update_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        "$sudo_bin" -n -u "$target_user" "$env_bin" "${env_args[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "$@"
        return $?
    fi

    if [[ -n "$runuser_bin" ]]; then
        "$runuser_bin" -u "$target_user" -- "$env_bin" "${env_args[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "$@"
        return $?
    fi

    echo "Cannot switch to target user '$target_user' (sudo/runuser unavailable)" >&2
    return 1
}

# Native target commands still need a deadline when invoked through a shell
# function: run_cmd's outer timeout applies only to external executables.
update_run_bounded_in_target_context() {
    [[ $# -gt 0 ]] || return 1
    local timeout_bin=""
    timeout_bin="$(update_system_binary_path timeout)" || {
        printf 'Cannot enforce target-account update deadline: GNU timeout unavailable.\n' >&2
        return 127
    }
    update_run_in_target_context "" "$timeout_bin" --kill-after=30s "${UPDATE_CMD_TIMEOUT:-1800}" "$@"
}

# A native self-updater can exit successfully after leaving an unusable
# replacement. Count the operation only after the same installed entrypoint
# answers its version probe in the target account. Preserve the native update
# status, and give verification its own short smoke deadline rather than the
# much longer install deadline.
update_native_tool_and_verify() {
    local binary="${1:-}"
    local UPDATE_CMD_TIMEOUT="${2:-1800}"
    shift 2
    [[ -n "$binary" && $# -gt 0 ]] || return 1
    update_run_bounded_in_target_context "$binary" "$@" || return $?
    update_verify_native_command "$binary"
}

# Reuse the same version contract for native updates and verified-installer
# repairs. Version display is intentionally best-effort and cannot authorize
# success: it turns failed probes into "unknown" and can accept empty output.
update_verify_native_command() {
    local binary="${1:-}"
    if [[ ! -f "$binary" || ! -x "$binary" ]]; then
        printf 'POST-INSTALL VERIFICATION FAILED for %s: missing or unexecutable command\n' "$binary" >&2
        return 1
    fi
    local output="" status=0
    output="$(update_run_smoke_probe "$binary" --version)" || status=$?
    if [[ "$status" -ne 0 ]]; then
        [[ -z "$output" ]] || printf '%s\n' "$output" >&2
        printf 'POST-INSTALL VERIFICATION FAILED for %s: version verification failed (exit %s)\n' "$binary" "$status" >&2
        return "$status"
    fi
    if [[ -z "${output//[[:space:]]/}" ]]; then
        printf 'POST-INSTALL VERIFICATION FAILED for %s: version verification returned no version\n' "$binary" >&2
        return 1
    fi
    printf '%s\n' "$output"
}

# The caller's custom Cargo bin directory is relevant only for its own account.
# Resolve relative overrides before the target runner changes directory.
update_rust_binary_path() {
    local tool="${1:-}" target_user="" current_user="" cargo_home=""
    case "$tool" in rustup|rustc|cargo|ast-grep|lsd|dust|tldr|aadc|rust_proxy|caut) ;; *) return 1 ;; esac
    case "$tool" in
        ast-grep|lsd|dust|tldr)
            local registry_binary=""
            registry_binary="$(update_cargo_registry_destination "$tool")" || return 1
            if [[ -x "$registry_binary" && ! -d "$registry_binary" ]]; then
                printf '%s\n' "$registry_binary"
                return 0
            fi
            ;;
    esac
    target_user="$(update_target_user)" || return 1
    current_user="$(update_current_user)" || return 1
    if [[ "$target_user" == "$current_user" && -n "${CARGO_HOME:-}" ]]; then
        cargo_home="$CARGO_HOME"
        if [[ "$cargo_home" != /* ]]; then
            cargo_home="$(builtin pwd -P)/$cargo_home" || return 1
        fi
        if [[ -x "$cargo_home/bin/$tool" && ! -d "$cargo_home/bin/$tool" ]]; then
            printf '%s\n' "$cargo_home/bin/$tool"
            return 0
        fi
    fi
    update_binary_path "$tool"
}

# Rustup chooses its toolchain and install directories from the environment,
# not the path of the rustup/rustc executable. A root caller updating another
# account must not carry its own Rust homes or toolchain into that account.
# Preserve explicit overrides when the caller is updating its own toolchain.
update_run_rust_in_target_context() {
    [[ $# -gt 0 ]] || return 1
    local target_user="" current_user="" env_bin=""
    local name="" value="" caller_dir=""
    local -a rust_env=()
    target_user="$(update_target_user)" || return 1
    current_user="$(update_current_user)" || return 1

    if [[ "$target_user" == "$current_user" ]]; then
        for name in RUSTUP_HOME CARGO_HOME CARGO_TARGET_DIR CARGO_INSTALL_ROOT; do
            value="${!name:-}"
            if [[ -n "$value" && "$value" != /* ]]; then
                [[ -n "$caller_dir" ]] || caller_dir="$(builtin pwd -P)" || return 1
                rust_env+=("$name=$caller_dir/$value")
            fi
        done
    else
        rust_env=(-u RUSTUP_HOME -u CARGO_HOME -u CARGO_TARGET_DIR -u CARGO_INSTALL_ROOT -u RUSTUP_TOOLCHAIN)
    fi

    env_bin="$(update_system_binary_path env 2>/dev/null || true)"
    if [[ -z "$env_bin" ]]; then
        echo "Cannot isolate target-user Rust environment (env unavailable)" >&2
        return 1
    fi

    update_run_bounded_in_target_context "$env_bin" "${rust_env[@]}" "$@"
}

# Account-owned maintenance keeps the caller's custom paths only when the
# caller is updating its own installation. Anchor relative paths before the
# target runner changes directory; do not source shell startup files to find
# another user's configuration.
update_maintenance_absolute_path() {
    local value="${1:-}"
    [[ -n "$value" ]] || return 1
    if [[ "$value" != /* ]]; then
        value="$(builtin pwd -P)/$value" || return 1
    fi
    printf '%s\n' "$value"
}

update_shell_install_dir() {
    local kind="${1:-}" target_user="" current_user="" target_home="" omz="" custom=""
    target_user="$(update_target_user)" || return 1
    current_user="$(update_current_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != / ]] || return 1
    omz="$target_home/.oh-my-zsh"
    if [[ "$current_user" == "$target_user" && -n "${ZSH:-}" ]]; then
        omz="$(update_maintenance_absolute_path "$ZSH")" || return 1
    fi
    custom="$omz/custom"
    if [[ "$current_user" == "$target_user" && -n "${ZSH_CUSTOM:-}" ]]; then
        custom="$(update_maintenance_absolute_path "$ZSH_CUSTOM")" || return 1
    fi
    case "$kind" in
        omz) printf '%s\n' "$omz" ;;
        custom) printf '%s\n' "$custom" ;;
        *) return 1 ;;
    esac
}

# This is a policy for these maintenance commands, not generic environment
# isolation. Preserve same-account configuration/auth choices; cross-account
# commands use the target's storage roots and cannot inherit caller selectors
# for GitHub/gcloud credentials, shell installations, or Claude hook settings.
update_run_maintenance_in_target_context() {
    local kind="${1:-}"
    shift
    [[ $# -gt 0 ]] || return 1
    case "$kind" in cloud|shell|guide|hook|ntm) ;; *) return 1 ;; esac
    local target_user="" current_user="" target_home="" env_bin="" name="" value=""
    local -a env_unsets=() env_values=() path_names=()
    target_user="$(update_target_user)" || return 1
    current_user="$(update_current_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != / ]] || return 1
    if [[ "$current_user" == "$target_user" ]]; then
        path_names=(XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME)
    else
        env_values+=("XDG_CONFIG_HOME=$target_home/.config" "XDG_CACHE_HOME=$target_home/.cache"
            "XDG_DATA_HOME=$target_home/.local/share" "XDG_STATE_HOME=$target_home/.local/state")
        env_unsets+=(-u XDG_RUNTIME_DIR)
    fi
    case "$kind" in
        cloud)
            if [[ "$current_user" == "$target_user" ]]; then
                path_names+=(GH_CONFIG_DIR CLOUDSDK_CONFIG CLOUDSDK_AUTH_ACCESS_TOKEN_FILE
                    CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE)
                # A bare interpreter name is searched on PATH. Only a relative
                # pathname changes meaning when the target runner changes cwd.
                if [[ "${CLOUDSDK_PYTHON:-}" == */* && "$CLOUDSDK_PYTHON" != /* ]]; then
                    value="$(update_maintenance_absolute_path "$CLOUDSDK_PYTHON")" || return 1
                    env_values+=("CLOUDSDK_PYTHON=$value")
                fi
            else
                env_values+=("CLOUDSDK_CONFIG=$target_home/.config/gcloud")
                env_unsets+=(-u CLOUDSDK_ACTIVE_CONFIG_NAME -u CLOUDSDK_CORE_ACCOUNT
                    -u CLOUDSDK_AUTH_ACCESS_TOKEN -u CLOUDSDK_AUTH_ACCESS_TOKEN_FILE
                    -u CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE -u CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT
                    -u CLOUDSDK_PYTHON)
            fi
            ;;
        shell)
            value="$(update_shell_install_dir omz)" || return 1
            env_values+=("ZSH=$value")
            value="$(update_shell_install_dir custom)" || return 1
            env_values+=("ZSH_CUSTOM=$value")
            if [[ "$current_user" == "$target_user" ]]; then
                path_names+=(ZDOTDIR ZSH_CACHE_DIR ZSH_COMPDUMP)
            else
                env_unsets+=(-u ZDOTDIR -u ZSH_CACHE_DIR -u ZSH_COMPDUMP)
            fi
            ;;
        guide)
            # The guide has its own resolver, using ACFS_TARGET_* rather than
            # TARGET_*; authoritative values must also beat inherited SUDO_USER.
            env_values+=("ACFS_TARGET_USER=$target_user" "ACFS_TARGET_HOME=$target_home")
            ;;
        hook)
            if [[ "$current_user" != "$target_user" ]]; then
                env_unsets+=(-u CLAUDE_CONFIG_DIR)
            elif [[ -n "${CLAUDE_CONFIG_DIR:-}" ]]; then
                value="$CLAUDE_CONFIG_DIR"
                # DCG explicitly expands these two tilde forms itself.
                case "$value" in
                    '~') value="$target_home" ;;
                    \~/*) value="$target_home/${value#\~/}" ;;
                    *) value="$(update_maintenance_absolute_path "$value")" || return 1 ;;
                esac
                env_values+=("CLAUDE_CONFIG_DIR=$value")
            fi
            ;;
        ntm)
            if [[ "$current_user" != "$target_user" ]]; then
                env_unsets+=(-u NTM_CONFIG)
            elif [[ -n "${NTM_CONFIG:-}" ]]; then
                value="$NTM_CONFIG"
                case "$value" in
                    '~') value="$target_home" ;;
                    \~/*) value="$target_home/${value#\~/}" ;;
                    *) value="$(update_maintenance_absolute_path "$value")" || return 1 ;;
                esac
                env_values+=("NTM_CONFIG=$value")
            fi
            ;;
    esac
    for name in "${path_names[@]}"; do
        value="${!name:-}"
        [[ -n "$value" ]] || continue
        value="$(update_maintenance_absolute_path "$value")" || return 1
        env_values+=("$name=$value")
    done
    if [[ "$kind" == shell || "$kind" == cloud ]]; then
        # Explicit -C repositories (including gh Git extensions) must not be
        # redirected by a surrounding shell's repository/index/object selectors.
        env_unsets+=(-u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR -u GIT_INDEX_FILE
            -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES)
        if [[ "$current_user" != "$target_user" ]]; then
            # Shell Git can call `gh auth git-credential` too. Its target
            # account's stored credentials must win over caller selectors.
            # Same-account shell GH_CONFIG_DIR stays unchanged: a Git helper
            # interprets it after -C, not in the updater's original cwd.
            env_values+=("GH_CONFIG_DIR=$target_home/.config/gh")
            env_unsets+=(-u GH_TOKEN -u GITHUB_TOKEN -u GH_ENTERPRISE_TOKEN -u GITHUB_ENTERPRISE_TOKEN -u GH_HOST)
            env_unsets+=(-u GIT_CONFIG -u GIT_CONFIG_GLOBAL -u GIT_CONFIG_SYSTEM
                -u GIT_CONFIG_PARAMETERS -u GIT_CONFIG_COUNT -u GIT_ASKPASS
                -u GIT_SSH -u GIT_SSH_COMMAND)
        fi
    fi
    env_bin="$(update_system_binary_path env 2>/dev/null || true)"
    if [[ -z "$env_bin" ]]; then
        printf 'Cannot build target-account maintenance environment (env unavailable)\n' >&2
        return 1
    fi
    update_run_bounded_in_target_context "$env_bin" "${env_unsets[@]}" "${env_values[@]}" "$@"
}

update_run_shell_command() {
    local duration="$1" timeout_bin=""
    shift
    timeout_bin="$(update_system_binary_path timeout 2>/dev/null || true)"
    [[ -n "$timeout_bin" ]] || { printf 'Shell update requires system timeout\n' >&2; return 127; }
    update_run_maintenance_in_target_context shell "$timeout_bin" "$duration" "$@"
}

update_run_shell_git() {
    local directory="$1" git_bin=""
    shift
    git_bin="$(update_system_binary_path git 2>/dev/null || true)"
    [[ -n "$git_bin" ]] || { printf 'Shell update requires system git\n' >&2; return 127; }
    update_run_shell_command 60 "$git_bin" -C "$directory" "$@"
}

# ============================================================
# Migration Cleanup
# ============================================================

update_claude_settings_has_legacy_git_safety_guard_hook() {
    local settings_file="${1:-}"

    [[ -f "$settings_file" && -s "$settings_file" ]] || return 1
    command -v jq >/dev/null 2>&1 || return 1

    jq -e '
      def legacy_git_safety_guard_command:
        type == "object"
        and ((.type? // "command") == "command")
        and ((.command? // "") | strings | contains("git_safety_guard"));
      def event_entry_matches:
        if type == "object" and (.hooks? | type) == "array" then
          any(.hooks[]?; legacy_git_safety_guard_command)
        else
          legacy_git_safety_guard_command
        end;
      def hook_event_entries:
        if (.hooks? | type) == "object" then
          .hooks | to_entries[]? | .value | arrays | .[]?
        elif (.hooks? | type) == "array" then
          .hooks[]?
        else
          empty
        end;
      any(hook_event_entries; event_entry_matches)
    ' "$settings_file" >/dev/null 2>&1
}

# A legacy guard may be retired only when DCG protects the same Claude
# profile. Keep this migration limited to the owning account's default profile;
# custom profiles and cross-account library calls retain their current hooks.
update_legacy_git_safety_guard_replacement_ready() {
    local runtime_home="$1"
    local target_user="" current_user="" dcg_bin="" env_bin="" timeout_bin="" jq_bin="" bash_bin=""
    local settings_file="$runtime_home/.claude/settings.json"

    target_user="$(update_target_user)" || return 1
    current_user="$(update_current_user)" || return 1
    [[ "$target_user" == "$current_user" && -z "${CLAUDE_CONFIG_DIR:-}" ]] || return 1
    [[ -f "$settings_file" && ! -L "$settings_file" && -O "$settings_file" ]] || return 1
    update_claude_settings_has_legacy_git_safety_guard_hook "$settings_file" || return 1

    dcg_bin="$(update_binary_path dcg 2>/dev/null || true)"
    [[ -n "$dcg_bin" && -f "$dcg_bin" && -x "$dcg_bin" ]] || return 1
    env_bin="$(update_system_binary_path env)" || return 1
    timeout_bin="$(update_system_binary_path timeout)" || return 1
    jq_bin="$(update_system_binary_path jq)" || return 1
    bash_bin="$(update_system_binary_path bash)" || return 1

    # Inspect the exact default profile being migrated, under its owner.
    # File capture avoids waiting for inherited pipe writers; KILL bounds a
    # broken health probe even when it ignores TERM. Do not request --fix.
    local UPDATE_LAST_COMMAND_OUTPUT=""
    update_capture_command update_run_maintenance_in_target_context hook \
        "$env_bin" "CLAUDE_CONFIG_DIR=$runtime_home/.claude" \
        "$timeout_bin" --signal=KILL 15 "$dcg_bin" doctor --format json || return 1
    printf '%s' "$UPDATE_LAST_COMMAND_OUTPUT" | "$jq_bin" -es '
        length == 1 and (
            .[0] |
            (.ok == true) and
            any(.checks[]?; .id == "hook_wiring" and .status == "ok") and
            any(.checks[]?; .id == "observe_mode" and .status == "ok")
        )
    ' >/dev/null 2>&1 || return 1

    # Doctor's pattern smoke test does not resolve every effective policy or
    # Claude allowlist. Feed inert JSON through the real hook before retiring
    # the old guard. The payload is printf data, never a shell command.
    # The inner pipe supplies stdin after the maintenance runner detaches it.
    # Positional parameters expand in the inner Bash, after target handoff.
    # shellcheck disable=SC2016
    update_capture_command update_run_maintenance_in_target_context hook \
        "$env_bin" -u BASH_ENV -u ENV "CLAUDE_CONFIG_DIR=$runtime_home/.claude" \
        DCG_NO_SELF_HEAL=1 "$timeout_bin" --signal=KILL 15 \
        "$bash_bin" --noprofile --norc -o pipefail -c \
        'printf "%s\n" "$1" | "$2" --robot --agent claude-code' \
        acfs-dcg-probe '{"tool_name":"Bash","tool_input":{"command":"git reset --hard"}}' \
        "$dcg_bin" || return 1
    printf '%s' "$UPDATE_LAST_COMMAND_OUTPUT" | "$jq_bin" -es '
        length == 1 and (
            .[0].hookSpecificOutput |
            .hookEventName == "PreToolUse" and
            .permissionDecision == "deny" and
            .ruleId == "core.git:reset-hard" and
            .packId == "core.git"
        )
    ' >/dev/null 2>&1
}

# Migrate only selected, unheld guards after stack maintenance has completed.
# Missing or unhealthy replacements leave the existing hook intact.
cleanup_legacy_git_safety_guard() {
    [[ "$UPDATE_STACK" == true ]] || return 0
    update_load_module_selection || return 1
    update_module_is_selected agents.claude || return 0
    update_module_is_selected stack.dcg || return 0
    update_tool_hold_details dcg && return 0
    update_tool_hold_details claude && return 0
    local runtime_home=""
    runtime_home="$(update_runtime_shell_home 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 0

    if update_is_read_only_mode; then
        if update_claude_settings_has_legacy_git_safety_guard_hook "$runtime_home/.claude/settings.json"; then
            log_item "skip" "legacy cleanup" "dry-run: would verify DCG before migrating git_safety_guard registrations"
        fi
        return 0
    fi

    update_legacy_git_safety_guard_replacement_ready "$runtime_home" || return 0

    # Other, inactive profiles may still reference the old script files. Only
    # remove registrations from the profile whose replacement was verified.
    local cleaned=false
    local settings_file="$runtime_home/.claude/settings.json"
    if update_claude_settings_has_legacy_git_safety_guard_hook "$settings_file"; then
        local tmp_settings
        tmp_settings=$(mktemp "${TMPDIR:-/tmp}/acfs_settings.XXXXXX" 2>/dev/null) || tmp_settings=""
        if [[ -n "$tmp_settings" ]]; then
            if jq '
              def legacy_git_safety_guard_command:
                type == "object"
                and ((.type? // "command") == "command")
                and ((.command? // "") | strings | contains("git_safety_guard"));
              def strip_legacy_git_safety_guard:
                if type == "object" and (.hooks? | type) == "array" then
                  .hooks = [ .hooks[]? | select(legacy_git_safety_guard_command | not) ] |
                  select((.hooks | length) > 0)
                else
                  select(legacy_git_safety_guard_command | not)
                end;
              if (.hooks? | type) == "object" then
                .hooks |= with_entries(
                  if (.value | type) == "array" then
                    .value = [ .value[]? | strip_legacy_git_safety_guard ]
                  else
                    .
                  end
                )
              elif (.hooks? | type) == "array" then
                .hooks = [ .hooks[]? | strip_legacy_git_safety_guard ]
              else
                .
              end
            ' "$settings_file" > "$tmp_settings" 2>/dev/null; then
                if update_atomic_deploy_file "$tmp_settings" "$settings_file" "" "$settings_file"; then
                    cleaned=true
                    log_to_file "Cleaned git_safety_guard references from $settings_file"
                fi
            fi
            rm -f "$tmp_settings"
        fi
    fi

    if [[ "$cleaned" == "true" ]]; then
        log_item "ok" "legacy cleanup" "retired git_safety_guard registrations; script files preserved"
    fi
}

cleanup_legacy_bv_alias() {
    [[ "$UPDATE_STACK" == true ]] || return 0
    update_load_module_selection || return 1
    update_module_is_selected stack.beads_viewer || return 0
    local runtime_home=""
    runtime_home="$(update_runtime_shell_home 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 0
    local zshrc_local="$runtime_home/.zshrc.local"
    [[ -f "$zshrc_local" && ! -L "$zshrc_local" ]] || return 0
    _update_zsh_cleanup_applies "$runtime_home" || return 0

    update_zshrc_local_has_active_bv_alias() {
        local file="${1:-}"
        [[ -f "$file" ]] || return 1

        awk '
            /^[[:space:]]*#/ { next }
            /^[[:space:]]*alias[[:space:]]+bv=/ { found=1; exit }
            END { exit(found ? 0 : 1) }
        ' "$file" 2>/dev/null
    }

    update_zshrc_local_has_active_bv_block() {
        local file="${1:-}"
        [[ -f "$file" ]] || return 1

        awk '
            /^[[:space:]]*#/ { next }
            /^[[:space:]]*if[[:space:]]+\[[^]]*\.local\/bin\/bv[^]]*\][[:space:]]*;[[:space:]]*then[[:space:]]*$/ { found=1; exit }
            END { exit(found ? 0 : 1) }
        ' "$file" 2>/dev/null
    }

    if update_is_read_only_mode; then
        if update_zshrc_local_has_active_bv_alias "$zshrc_local" || update_zshrc_local_has_active_bv_block "$zshrc_local"; then
            log_item "skip" "legacy cleanup" "dry-run: would remove stale bv alias block from .zshrc.local"
        fi
        return 0
    fi

    # The bv() function in acfs.zshrc handles beads_viewer PATH resolution.
    # Any leftover "alias bv=" in .zshrc.local causes zsh parse errors
    # ("defining function based on alias 'bv'") when acfs.zshrc tries to
    # define the bv() function after .zshrc.local has already created an alias.
    #
    # The alias was typically inside an if/elif/fi block like:
    #   # === BV ...
    #   if [ -x "$HOME/.local/bin/bv" ]; then
    #       alias bv="..."
    #   elif ...
    #   fi
    # A naive sed '/alias bv=/d' leaves orphaned if/elif/fi with empty
    # bodies — a syntax error.  We must remove the entire block.
    # Strategy: target the specific if/elif/fi block containing bv aliases
    # or their skeletons.  Do NOT use '/^# === BV/,/^fi$/d' because the
    # BV comment may precede a for/done block (PATH setup) with no fi,
    # causing sed to delete to EOF.
    if update_zshrc_local_has_active_bv_alias "$zshrc_local"; then
        # Remove the if/elif/fi block containing bv alias checks
        sed -i '/^[[:space:]]*if[[:space:]]\+\[.*\.local\/bin\/bv.*\][[:space:]]*;[[:space:]]*then[[:space:]]*$/,/^[[:space:]]*fi[[:space:]]*$/d' "$zshrc_local"
        # Safety net: remove any standalone alias bv= lines
        sed -i '/^[[:space:]]*alias[[:space:]]\+bv=/d' "$zshrc_local"
        log_item "ok" "legacy cleanup" "removed stale bv alias block from .zshrc.local"
        log_to_file "Removed bv alias block from $zshrc_local"
    fi

    # Also clean up orphaned if/elif/fi skeletons left by earlier runs
    # that only deleted the alias lines but not the surrounding block.
    if update_zshrc_local_has_active_bv_block "$zshrc_local"; then
        sed -i '/^[[:space:]]*if[[:space:]]\+\[.*\.local\/bin\/bv.*\][[:space:]]*;[[:space:]]*then[[:space:]]*$/,/^[[:space:]]*fi[[:space:]]*$/d' "$zshrc_local"
        log_item "ok" "legacy cleanup" "removed orphaned bv if/elif/fi skeleton from .zshrc.local"
        log_to_file "Removed orphaned bv block skeleton from $zshrc_local"
    fi
}

# Fix stale aliases in deployed acfs.zshrc
# Older versions aliased br='bun run dev', which shadows beads_rust (br).
cleanup_legacy_br_alias() {
    [[ "$UPDATE_STACK" == true ]] || return 0
    update_load_module_selection || return 1
    update_module_is_selected stack.beads_rust || return 0
    local deployed="$ACFS_HOME/zsh/acfs.zshrc"
    [[ -f "$deployed" && ! -L "$deployed" ]] || return 0

    if update_is_read_only_mode; then
        if grep -q "^alias br='bun run dev'" "$deployed" 2>/dev/null; then
            log_item "skip" "legacy cleanup" "dry-run: would fix br alias conflict in deployed acfs.zshrc"
        fi
        return 0
    fi

    # Check for the exact problematic alias (uncommented)
    if grep -q "^alias br='bun run dev'" "$deployed" 2>/dev/null; then
        # Comment out the old alias (sync_acfs_zshrc will deploy the correct version later;
        # this sed is a safety net for when the repo isn't available)
        sed -i "s|^alias br='bun run dev'|# alias br='bun run dev'  # disabled - conflicts with beads_rust (br)|" "$deployed"
        log_item "ok" "legacy cleanup" "fixed br alias conflict in deployed acfs.zshrc"
        log_to_file "Commented out alias br='bun run dev' in $deployed"
    fi
}

# Older default installations predate the managed loader. For a separate
# runtime, only touch home-level shell settings when its loader is active.
_update_zsh_cleanup_applies() {
    local home="$1"
    [[ "$ACFS_HOME" != "$home/.acfs" ]] || return 0
    acfs_zsh_custom_loader_active "$home/.zshrc" "$ACFS_HOME" "$home"
}

# The atuin installer appends `eval "$(atuin init zsh)"` to ~/.zshrc, outside
# the ACFS-managed loader (issue #359 item 3). Now that acfs.zshrc owns atuin
# init, comment the unmanaged line out -- but only when the deployed managed
# loader really carries the init, so atuin never ends up uninitialized. Only
# the exact stock line is touched; a customized invocation is left alone.
cleanup_unmanaged_atuin_init() {
    [[ "$UPDATE_SHELL" == true ]] || return 0
    update_load_module_selection || return 1
    update_module_is_selected shell.omz || return 0
    update_module_is_selected tools.atuin || return 0
    local runtime_home=""
    runtime_home="$(update_runtime_shell_home 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 0
    local zshrc="$runtime_home/.zshrc"
    local deployed="$ACFS_HOME/zsh/acfs.zshrc"
    [[ -f "$zshrc" && ! -L "$zshrc" && -f "$deployed" ]] || return 0
    _update_zsh_cleanup_applies "$runtime_home" || return 0
    grep -q 'atuin init zsh' "$deployed" 2>/dev/null || return 0
    grep -Eq '^[[:space:]]*eval "\$\(atuin init zsh\)"[[:space:]]*$' "$zshrc" 2>/dev/null || return 0

    if update_is_read_only_mode; then
        log_item "skip" "atuin init cleanup" "dry-run: would comment the unmanaged 'atuin init' line in ~/.zshrc (managed by acfs.zshrc now)"
        return 0
    fi

    if sed -i 's|^\([[:space:]]*\)eval "\$(atuin init zsh)"[[:space:]]*$|\1# eval "$(atuin init zsh)"  # disabled by ACFS: atuin init now lives in ~/.acfs/zsh/acfs.zshrc (#359)|' "$zshrc" 2>/dev/null; then
        log_item "ok" "atuin init cleanup" "commented the unmanaged 'atuin init' line in ~/.zshrc; the managed acfs.zshrc block owns it now"
        log_to_file "Commented unmanaged atuin init line in $zshrc"
    fi
}

# Publish a complete runtime file without changing the inode existing readers
# have open. Callers own source selection, idempotency, and success reporting.
# An explicit mode/reference implements the runtime manifest's permissions;
# otherwise preserve cp's existing-target mode or source mode masked by umask.
# Optional arguments after the source label are a command prefix (e.g. sudo)
# used for the whole publication, including cleanup of privileged staging files.
update_atomic_deploy_file() (
    local source_file="$1"
    local deployed_file="$2"
    local target_mode="${3:-}"
    local mode_reference="${4:-}"
    local source_label="${5:-$source_file}"
    local deployed_dir="${deployed_file%/*}"
    local deployed_tmp=""
    local -a deploy_prefix=("${@:6}")

    trap 'if [[ -n "$deployed_tmp" ]]; then "${deploy_prefix[@]}" rm -f -- "$deployed_tmp"; fi' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM

    if ! "${deploy_prefix[@]}" mkdir -p -- "$deployed_dir"; then
        log_to_file "Failed to create deployment directory for $deployed_file"
        exit 1
    fi
    if ! deployed_tmp="$("${deploy_prefix[@]}" mktemp "$deployed_dir/.acfs-deploy.XXXXXX")"; then
        log_to_file "Failed to create deployment staging file for $deployed_file"
        exit 1
    fi
    if ! "${deploy_prefix[@]}" cp -- "$source_file" "$deployed_tmp"; then
        log_to_file "Failed to stage $source_label -> $deployed_file"
        exit 1
    fi

    local mode_status=0
    if [[ -n "$target_mode" ]]; then
        "${deploy_prefix[@]}" chmod "$target_mode" "$deployed_tmp" || mode_status=$?
    elif [[ -n "$mode_reference" ]]; then
        "${deploy_prefix[@]}" chmod --reference="$mode_reference" "$deployed_tmp" || mode_status=$?
    elif [[ -f "$deployed_file" ]]; then
        "${deploy_prefix[@]}" chmod --reference="$deployed_file" "$deployed_tmp" || mode_status=$?
    else
        local source_mode="" creation_mask=""
        if ! source_mode="$("${deploy_prefix[@]}" stat -Lc '%a' -- "$source_file")" || [[ ! "$source_mode" =~ ^[0-7]{1,4}$ ]]; then
            log_to_file "Failed to determine deployment permissions for $source_label"
            exit 1
        fi
        creation_mask="$(umask)"
        printf -v target_mode '%o' "$((8#$source_mode & ~8#$creation_mask))"
        "${deploy_prefix[@]}" chmod "$target_mode" "$deployed_tmp" || mode_status=$?
    fi
    if [[ "$mode_status" -ne 0 ]]; then
        log_to_file "Failed to set deployment permissions for $deployed_file"
        exit 1
    fi
    # -T rejects directory targets instead of moving the staging file inside.
    # Both paths share a directory, so publication is a single rename.
    if ! "${deploy_prefix[@]}" mv -fT -- "$deployed_tmp" "$deployed_file"; then
        log_to_file "Failed to replace $deployed_file from $source_label"
        exit 1
    fi
    deployed_tmp=""
)

# Installs of selected modules from before December 27, 2026 left ~/.acfs/tmux
# and ~/.acfs/zsh owned by root. No file in such a folder can be replaced, and
# that stopped every update.
update_own_runtime_folder() {
    local folder="$1"
    local owner="$EUID:${GROUPS[0]}"
    local -a sudo_cmd=()

    [[ -d "$folder" && ! -L "$folder" && ! -w "$folder" ]] || return 0
    if update_sudo_prefix sudo_cmd && "${sudo_cmd[@]}" chown -h -- "$owner" "$folder" 2>/dev/null && [[ -w "$folder" ]]; then
        log_to_file "Took over $folder, which this account could not write to"
        return 0
    fi
    printf 'ACFS cannot write to %s. Make the folder yours, then update again: sudo chown %s %q\n' "$folder" "$owner" "$folder" >&2
    return 1
}

# Publish to the same validated runtime as sync_acfs_deployed.
sync_acfs_zshrc() {
    update_load_module_selection || return 1
    update_module_is_selected shell.omz || return 0
    local repo_zshrc="$ACFS_REPO_ROOT/acfs/zsh/acfs.zshrc"
    local deployed_zshrc="$ACFS_HOME/zsh/acfs.zshrc"

    [[ -f "$repo_zshrc" ]] || return 0

    # Skip if deployed copy is identical
    if [[ -f "$deployed_zshrc" ]] && cmp -s "$repo_zshrc" "$deployed_zshrc"; then
        return 0
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "acfs.zshrc" "dry-run: would sync from repo (changed)"
        return 0
    fi

    local had_deployed=false
    [[ -f "$deployed_zshrc" ]] && had_deployed=true

    update_own_runtime_folder "${deployed_zshrc%/*}" || return $?
    update_atomic_deploy_file "$repo_zshrc" "$deployed_zshrc" || return $?
    if [[ "$had_deployed" == "true" ]]; then
        # acfs.zshrc is a managed file: any hand edits to the deployed copy are
        # replaced on sync. Say so instead of reporting a routine sync (#359).
        log_item "warn" "acfs.zshrc" "synced from repo; the deployed copy differed and was replaced (local modifications, if any, are gone -- this file is managed by ACFS)"
        log_to_file "Deployed $repo_zshrc -> $deployed_zshrc (replaced differing deployed copy)"
    else
        log_item "ok" "acfs.zshrc" "synced from repo"
        log_to_file "Deployed $repo_zshrc -> $deployed_zshrc"
    fi
}

sync_acfs_zsh_loader() {
    update_load_module_selection || return 1
    update_module_is_selected shell.omz || return 0
    local runtime_home=""
    runtime_home="$(update_runtime_shell_home 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 0
    local user_zshrc="$runtime_home/.zshrc"
    local acfs_loader_source=""
    local stale_local_source='[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"'

    [[ -f "$user_zshrc" && ! -L "$user_zshrc" ]] || return 0
    if [[ "$ACFS_HOME" == "$runtime_home/.acfs" ]]; then
        acfs_loader_source="$(acfs_zsh_loader_source_line "$ACFS_HOME" "$runtime_home")" || return 1
        _update_file_has_active_exact_line "$user_zshrc" "$acfs_loader_source" || return 0
    else
        _update_zsh_cleanup_applies "$runtime_home" || return 0
    fi

    if ! _update_file_has_active_exact_line "$user_zshrc" "$stale_local_source"; then
        return 0
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "acfs.zsh loader" "dry-run: would remove duplicate ~/.zshrc.local sourcing from ~/.zshrc"
        return 0
    fi

    sed -i '\|^[[:space:]]*\[ -f "\$HOME/\.zshrc\.local" \] && source "\$HOME/\.zshrc\.local"[[:space:]]*$|d' "$user_zshrc"
    log_item "ok" "acfs.zsh loader" "removed duplicate ~/.zshrc.local sourcing from ~/.zshrc"
    log_to_file "Removed duplicate .zshrc.local sourcing from $user_zshrc"
}

_update_file_has_active_exact_line() {
    local file="${1:-}"
    local expected_line="${2:-}"

    [[ -n "$file" && -n "$expected_line" && -f "$file" ]] || return 1

    awk -v expected="$expected_line" '
        /^[[:space:]]*#/ { next }
        {
            line=$0
            sub(/^[[:space:]]+/, "", line)
            sub(/[[:space:]]+$/, "", line)
            if (line == expected) { found=1; exit }
        }
        END { exit(found ? 0 : 1) }
    ' "$file" 2>/dev/null
}

_update_profile_path_has_fragment() {
    local file="${1:-}"
    local fragment="${2:-}"

    [[ -n "$file" && -n "$fragment" && -f "$file" ]] || return 1
    awk -v fragment="$fragment" '
        /^[[:space:]]*#/ { next }
        /^[[:space:]]*(export[[:space:]]+)?PATH[[:space:]]*=/ && index($0, fragment) { found=1; exit }
        END { exit(found ? 0 : 1) }
    ' "$file" 2>/dev/null
}

_update_sed_literal() {
    # This is used in sed's default BRE mode with | as the delimiter.
    # Do not escape literal parentheses: \(...\) is a BRE capture group.
    printf '%s' "$1" | sed 's/[][\\.^$*|]/\\&/g'
}

sync_acfs_profile_paths() {
    update_load_module_selection || return 1
    update_module_is_selected shell.omz || return 0
    local runtime_home=""
    runtime_home="$(update_runtime_shell_home 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 0
    local user_profile="$runtime_home/.profile"
    local legacy_path_line='export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"'
    local current_path_line='export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
    local escaped_legacy_path_line=""

    if [[ ! -f "$user_profile" ]]; then
        if [[ "$DRY_RUN" == "true" ]]; then
            log_item "skip" "acfs.profile" "dry-run: would create login PATH including ~/.atuin/bin"
            return 0
        fi

        {
            printf '# ~/.profile: executed by bash for login shells\n'
            printf '\n'
            printf '# User binary paths\n'
            printf '%s\n' "$current_path_line"
        } > "$user_profile"
        log_item "ok" "acfs.profile" "created login PATH including ~/.atuin/bin"
        log_to_file "Created ACFS-managed PATH line in $user_profile"
        return 0
    fi

    if grep -Fxq "$legacy_path_line" "$user_profile" 2>/dev/null; then
        if [[ "$DRY_RUN" == "true" ]]; then
            log_item "skip" "acfs.profile" "dry-run: would update login PATH to include ~/.atuin/bin"
            return 0
        fi

        escaped_legacy_path_line="$(_update_sed_literal "$legacy_path_line")"
        sed -i "s|^$escaped_legacy_path_line$|$current_path_line|" "$user_profile"
        log_item "ok" "acfs.profile" "updated login PATH to include ~/.atuin/bin"
        log_to_file "Updated ACFS-managed PATH line in $user_profile"
        return 0
    fi

    if _update_profile_path_has_fragment "$user_profile" '.local/bin' && \
       _update_profile_path_has_fragment "$user_profile" '.atuin/bin'; then
        return 0
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "acfs.profile" "dry-run: would add login PATH including ~/.atuin/bin"
        return 0
    fi

    {
        printf '\n'
        printf '# Added by ACFS - user binary paths\n'
        printf '%s\n' "$current_path_line"
    } >> "$user_profile"
    log_item "ok" "acfs.profile" "added login PATH including ~/.atuin/bin"
    log_to_file "Added ACFS-managed PATH line to $user_profile"
}

sync_acfs_zprofile_paths() {
    update_load_module_selection || return 1
    update_module_is_selected shell.omz || return 0
    local runtime_home=""
    runtime_home="$(update_runtime_shell_home 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 0
    local user_zprofile="$runtime_home/.zprofile"
    local legacy_path_line='export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"'
    local current_path_line='export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
    local escaped_legacy_path_line=""

    if [[ ! -f "$user_zprofile" ]]; then
        if [[ "$DRY_RUN" == "true" ]]; then
            log_item "skip" "acfs.zprofile" "dry-run: would create login PATH including ~/.atuin/bin"
            return 0
        fi

        {
            printf '# ~/.zprofile: executed by zsh for login shells\n'
            printf '\n'
            printf '# User binary paths\n'
            printf '%s\n' "$current_path_line"
        } > "$user_zprofile"
        log_item "ok" "acfs.zprofile" "created login PATH including ~/.atuin/bin"
        log_to_file "Created ACFS-managed PATH line in $user_zprofile"
        return 0
    fi

    if grep -Fxq "$legacy_path_line" "$user_zprofile" 2>/dev/null; then
        if [[ "$DRY_RUN" == "true" ]]; then
            log_item "skip" "acfs.zprofile" "dry-run: would update login PATH to include ~/.atuin/bin"
            return 0
        fi

        escaped_legacy_path_line="$(_update_sed_literal "$legacy_path_line")"
        sed -i "s|^$escaped_legacy_path_line$|$current_path_line|" "$user_zprofile"
        log_item "ok" "acfs.zprofile" "updated login PATH to include ~/.atuin/bin"
        log_to_file "Updated ACFS-managed PATH line in $user_zprofile"
        return 0
    fi

    if _update_profile_path_has_fragment "$user_zprofile" '.local/bin' && \
       _update_profile_path_has_fragment "$user_zprofile" '.atuin/bin'; then
        return 0
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "acfs.zprofile" "dry-run: would add login PATH including ~/.atuin/bin"
        return 0
    fi

    {
        printf '\n'
        printf '# Added by ACFS - user binary paths\n'
        printf '%s\n' "$current_path_line"
    } >> "$user_zprofile"
    log_item "ok" "acfs.zprofile" "added login PATH including ~/.atuin/bin"
    log_to_file "Added ACFS-managed PATH line to $user_zprofile"
}

# Sync critical scripts from the git repo to ~/.acfs/ so that subsequent
# runs of 'acfs update' (invoked from ~/.acfs/scripts/lib/update.sh) use
# the latest code.  Without this, fleet machines that run from the
# tarball-installed ~/.acfs/ never pick up fixes to update.sh, security.sh,
# or checksums.yaml — the self-update pulls into the git repo but the
# deployed copies at ~/.acfs/ remain stale.
update_resolve_deployment_ref() {
    local requested="${1:-}" revision=""
    [[ -n "$requested" ]] || return 0
    if ! revision="$(update_bootstrap_git rev-parse --verify --end-of-options "${requested}^{commit}")" \
        || [[ ! "$revision" =~ ^[0-9a-f]{40}$|^[0-9a-f]{64}$ ]]; then
        printf '%s\n' 'Unable to resolve the ACFS deployment revision; runtime preserved.' >&2
        return 1
    fi
    printf '%s\n' "$revision"
}

sync_acfs_deployed() (
    update_load_module_selection || return 1
    local source_ref="${1:-}"
    local acfs_home="" catalog_snapshot="" catalog_mode="" catalog_source=""
    local catalog_relative="scripts/generated/manifest_index.sh"
    local ACFS_STATE_SELECTION_MODE="${ACFS_STATE_SELECTION_MODE:-invalid}"
    local -a ACFS_STATE_SELECTED_MODULES=("${ACFS_STATE_SELECTED_MODULES[@]}")
    case "$ACFS_STATE_SELECTION_MODE" in
        legacy|scoped) ;;
        *) printf '%s\n' 'Cannot deploy an ACFS runtime without validated installation scope.' >&2; return 1 ;;
    esac
    if [[ $# -gt 2 || ( $# -eq 2 && "$2" != --shell-config ) ]]; then
        printf '%s\n' 'Unsupported ACFS runtime deployment option.' >&2
        return 2
    fi
    acfs_home="$(update_runtime_acfs_home 2>/dev/null || true)"
    [[ -n "$acfs_home" ]] || return 0
    source_ref="$(update_resolve_deployment_ref "$source_ref")" || return 1

    # An upstream-only catalogue would strand an installation that selected a
    # reviewed plugin (or any module removed from the candidate). Admit the
    # exact replacement before copying even the first runtime or shell file.
    # Retain its snapshot so a working-tree edit cannot replace checked bytes.
    trap 'if [[ -n "$catalog_snapshot" ]]; then rm -f -- "$catalog_snapshot"; fi' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
    if [[ "$ACFS_STATE_SELECTION_MODE" == scoped ]]; then
        if [[ -n "$source_ref" ]]; then
            if ! catalog_mode="$(update_bootstrap_git ls-tree "$source_ref" -- "$catalog_relative" | awk 'NR == 1 { print $1 }')" \
                || [[ "$catalog_mode" != 100644 && "$catalog_mode" != 100755 ]]; then
                printf '%s\n' 'Candidate ACFS runtime has no regular module catalog; runtime preserved.' >&2
                return 1
            fi
        else
            catalog_source="$ACFS_REPO_ROOT/$catalog_relative"
            if [[ ! -f "$catalog_source" || -L "$catalog_source" || ! -r "$catalog_source" ]]; then
                printf '%s\n' 'Candidate ACFS runtime has no readable regular module catalog; runtime preserved.' >&2
                return 1
            fi
        fi
        catalog_snapshot="$(mktemp "${TMPDIR:-/tmp}/acfs-deploy-catalog.XXXXXX")" || return 1
        if [[ -n "$source_ref" ]]; then
            if ! update_bootstrap_git show "${source_ref}:${catalog_relative}" > "$catalog_snapshot"; then
                printf '%s\n' 'Unable to read the candidate ACFS module catalog; runtime preserved.' >&2
                return 1
            fi
        elif ! cp -- "$catalog_source" "$catalog_snapshot"; then
            printf '%s\n' 'Unable to snapshot the candidate ACFS module catalog; runtime preserved.' >&2
            return 1
        fi
        if ! update_validate_module_selection_catalog_file "$catalog_snapshot"; then
            printf '%s\n' 'Candidate ACFS runtime is incompatible with saved module selection; runtime preserved.' >&2
            return 1
        fi
    fi

    # Login loaders must pass the same admission before --no-self-update can
    # publish them from a checkout that omits this installation's modules.
    if [[ "${2:-}" == --shell-config ]]; then
        sync_acfs_profile_paths || return $?
        sync_acfs_zprofile_paths || return $?
        sync_acfs_zsh_loader || return $?
        if [[ -z "$source_ref" ]]; then
            sync_acfs_zshrc || return $?
        fi
    fi

    # When the repo IS ~/.acfs (self-managed git-checkout installs), the
    # identity-path files (scripts/lib, scripts/generated, acfs.manifest.yaml,
    # checksums.yaml, VERSION, ...) are already fresh from the git pull and are skipped below
    # by the git-tracked target guard. The REMAPPED pairs, however, still
    # need deploying on that topology (acfs/onboard/lessons/*.md ->
    # onboard/lessons/, packages/onboard/onboard.sh -> onboard/onboard.sh,
    # acfs/zsh/* -> zsh/*), so do not bail out entirely; a per-file
    # same-path guard below prevents any file from being copied onto itself.

    _acfs_deployed_path_is_git_tracked() {
        local deployed_root="$1"
        local deployed_rel="$2"

        [[ -d "$deployed_root/.git" ]] || return 1
        update_git_at "$deployed_root" ls-files --error-unmatch -- "$deployed_rel" >/dev/null 2>&1
    }

    _acfs_deployed_source_mode() {
        local repo_rel="$1"

        [[ -n "$source_ref" ]] || return 0
        update_bootstrap_git ls-tree "$source_ref" -- "$repo_rel" 2>/dev/null | awk 'NR == 1 { print $1 }'
    }

    _acfs_deployed_target_mode_override() {
        local deployed_rel="$1"

        case "$deployed_rel" in
            bin/acfs|bin/acfs-update|bin/flywheel-update-agents-md|onboard/onboard.sh|scripts/generated/*.sh|scripts/lib/*.sh|scripts/nightly-update.sh|scripts/services-setup.sh|scripts/agent-readiness-audit.sh)
                printf '%s\n' "755"
                ;;
        esac
    }

    _acfs_deployed_target_mode_is_healthy() {
        local deployed_file="$1"
        local target_mode="${2:-}"

        case "$target_mode" in
            755) [[ -x "$deployed_file" ]] ;;
            *) return 0 ;;
        esac
    }

    local synced=0
    _acfs_sync_deployed_file() {
        local sync_status=0
        # Keep scratch-file cleanup and signal handlers local to this file's
        # deployment; the updater/nightly caller has its own traps. Status 10
        # means an intentional no-op, so only completed syncs affect the count.
        (
            local repo_rel="$1"
            local deployed_rel="$2"
            local deployed_file="$acfs_home/$deployed_rel"
            local source_file=""
            local source_tmp=""
            local source_label="$repo_rel"
            local source_mode=""
            local target_mode_override=""

            update_deployed_asset_is_selected "$deployed_rel" || exit 10

            trap 'if [[ -n "$source_tmp" ]]; then rm -f -- "$source_tmp"; fi' EXIT
            trap 'exit 129' HUP
            trap 'exit 130' INT
            trap 'exit 143' TERM

            if _acfs_deployed_path_is_git_tracked "$acfs_home" "$deployed_rel"; then
                log_to_file "Skipped syncing $source_label -> $deployed_file (target is git-managed)"
                exit 10
            fi

            if [[ "$repo_rel" == "$catalog_relative" && -n "$catalog_snapshot" ]]; then
                source_file="$catalog_snapshot"
                source_mode="$catalog_mode"
                [[ -z "$source_ref" ]] || source_label="${source_ref}:${repo_rel}"
            elif [[ -n "$source_ref" ]]; then
                source_label="${source_ref}:${repo_rel}"
                if ! source_mode="$(_acfs_deployed_source_mode "$repo_rel")"; then
                    log_to_file "Failed to read source mode for $source_label"
                    exit 1
                fi
                # Older refs can omit optional assets. Only a successful
                # lookup with no entry is a skip; errors must fail the sync.
                [[ -n "$source_mode" ]] || exit 10
                if ! source_tmp="$(mktemp "${TMPDIR:-/tmp}/acfs-deploy-sync.XXXXXX" 2>/dev/null)"; then
                    log_to_file "Failed to create source staging file for ${source_ref}:${repo_rel}"
                    exit 1
                fi
                if ! update_bootstrap_git show "${source_ref}:${repo_rel}" > "$source_tmp" 2>/dev/null; then
                    log_to_file "Failed to extract $source_label"
                    exit 1
                fi
                source_file="$source_tmp"
            else
                source_file="$ACFS_REPO_ROOT/$repo_rel"
                [[ -f "$source_file" ]] || exit 10
                # Never copy a file onto itself (identity pairs when the repo
                # checkout and ~/.acfs are the same directory).
                local resolved_source resolved_target
                resolved_source="$(realpath "$source_file" 2>/dev/null || printf '%s\n' "$source_file")"
                resolved_target="$(realpath "$deployed_file" 2>/dev/null || printf '%s\n' "$deployed_file")"
                [[ "$resolved_source" != "$resolved_target" ]] || exit 10
            fi
            target_mode_override="$(_acfs_deployed_target_mode_override "$deployed_rel")"

            # Skip only when content and required deployed mode are both healthy.
            if [[ -f "$deployed_file" ]] && cmp -s "$source_file" "$deployed_file" && _acfs_deployed_target_mode_is_healthy "$deployed_file" "$target_mode_override"; then
                exit 10
            fi

            if [[ "${DRY_RUN:-false}" == "true" ]]; then
                log_to_file "Would sync $source_label -> $deployed_file"
                exit 0
            fi

            local mode_reference="$source_file"
            if [[ -z "$target_mode_override" && -n "$source_ref" ]]; then
                case "$source_mode" in
                    100755) target_mode_override=755 ;;
                    100644) target_mode_override=644 ;;
                    *)
                        log_to_file "Failed to determine deployment permissions for $source_label (git mode: ${source_mode:-missing})"
                        exit 1
                        ;;
                esac
            fi
            update_own_runtime_folder "${deployed_file%/*}" || exit $?
            update_atomic_deploy_file "$source_file" "$deployed_file" \
                "$target_mode_override" "$mode_reference" "$source_label" || exit $?
            log_to_file "Synced $source_label -> $deployed_file"
        ) || sync_status=$?

        case "$sync_status" in
            0) synced=$((synced + 1)) ;;
            10) return 0 ;;
            *) return "$sync_status" ;;
        esac
    }

    local -a file_pairs=(
        # repo-relative-path : deployed-relative-path
        "acfs/tmux/tmux.conf:tmux/tmux.conf"
        "packages/onboard/onboard.sh:onboard/onboard.sh"
        "scripts/lib/doctor.sh:scripts/lib/doctor.sh"
        "scripts/lib/user.sh:scripts/lib/user.sh"
        "scripts/lib/doctor.sh:bin/acfs"
        "scripts/lib/acfs-services.sh:scripts/lib/acfs-services.sh"
        "scripts/acfs-update:bin/acfs-update"
        "scripts/generate-root-agents-md.sh:bin/flywheel-update-agents-md"
        "scripts/lib/agy_model_guard.sh:scripts/lib/agy_model_guard.sh"
        "scripts/lib/agy_e2e_harness.sh:scripts/lib/agy_e2e_harness.sh"
        "scripts/lib/agy_locked.py:scripts/lib/agy_locked.py"
        "scripts/lib/agy_locked.py:bin/agy-locked"
        "scripts/services-setup.sh:scripts/services-setup.sh"
        "scripts/agent-readiness-audit.sh:scripts/agent-readiness-audit.sh"
        "packages/manifest/src/agent-readiness-audit.ts:packages/manifest/src/agent-readiness-audit.ts"
        "packages/manifest/src/agent-profile-rehearsal.ts:packages/manifest/src/agent-profile-rehearsal.ts"
        "packages/manifest/src/binary-architecture.ts:packages/manifest/src/binary-architecture.ts"
        "scripts/lib/info.sh:scripts/lib/info.sh"
        "scripts/lib/status.sh:scripts/lib/status.sh"
        "scripts/lib/rescue.sh:scripts/lib/rescue.sh"
        "scripts/lib/errors.sh:scripts/lib/errors.sh"
        "scripts/lib/changelog.sh:scripts/lib/changelog.sh"
        "scripts/lib/export-config.sh:scripts/lib/export-config.sh"
        "scripts/lib/continue.sh:scripts/lib/continue.sh"
        "scripts/lib/session.sh:scripts/lib/session.sh"
        "scripts/lib/cheatsheet.sh:scripts/lib/cheatsheet.sh"
        "scripts/lib/dashboard.sh:scripts/lib/dashboard.sh"
        "scripts/lib/support.sh:scripts/lib/support.sh"
        "scripts/lib/policy_lint.sh:scripts/lib/policy_lint.sh"
        "scripts/lib/credential_preflight.sh:scripts/lib/credential_preflight.sh"
        "scripts/lib/swarm_launch.sh:scripts/lib/swarm_launch.sh"
        "scripts/lib/swarm_launch_recovery.py:scripts/lib/swarm_launch_recovery.py"
        "scripts/lib/swarm_plan.sh:scripts/lib/swarm_plan.sh"
        "scripts/lib/swarm_status.sh:scripts/lib/swarm_status.sh"
        "scripts/lib/swarm_doctor.sh:scripts/lib/swarm_doctor.sh"
        "scripts/lib/swarm_simulation.sh:scripts/lib/swarm_simulation.sh"
        "scripts/lib/swarm_packet.sh:scripts/lib/swarm_packet.sh"
        "scripts/lib/swarm_assign.sh:scripts/lib/swarm_assign.sh"
        "scripts/lib/swarm_convergence.sh:scripts/lib/swarm_convergence.sh"
        "scripts/lib/swarm_calibration.sh:scripts/lib/swarm_calibration.sh"
        "scripts/lib/swarm_inventory.sh:scripts/lib/swarm_inventory.sh"
        "scripts/lib/swarm_fleet_probe.sh:scripts/lib/swarm_fleet_probe.sh"
        "scripts/lib/landing_plane.sh:scripts/lib/landing_plane.sh"
        "scripts/lib/capacity.sh:scripts/lib/capacity.sh"
        "scripts/lib/provenance.sh:scripts/lib/provenance.sh"
        "scripts/lib/offline_artifact_pack.sh:scripts/lib/offline_artifact_pack.sh"
        "scripts/lib/provisioning_packet.sh:scripts/lib/provisioning_packet.sh"
        "scripts/lib/state.sh:scripts/lib/state.sh"
        "scripts/lib/update.sh:scripts/lib/update.sh"
        "scripts/lib/apt_modules.sh:scripts/lib/apt_modules.sh"
        "scripts/lib/logging.sh:scripts/lib/logging.sh"
        "scripts/lib/output.sh:scripts/lib/output.sh"
        "scripts/lib/gum_ui.sh:scripts/lib/gum_ui.sh"
        "scripts/lib/progress.sh:scripts/lib/progress.sh"
        "scripts/lib/install_helpers.sh:scripts/lib/install_helpers.sh"
        "scripts/lib/module_selector.sh:scripts/lib/module_selector.sh"
        "scripts/lib/stack.sh:scripts/lib/stack.sh"
        "scripts/lib/contract.sh:scripts/lib/contract.sh"
        "scripts/lib/nightly_update.sh:scripts/lib/nightly_update.sh"
        "scripts/lib/nightly_update.sh:scripts/nightly-update.sh"
        "scripts/lib/security.sh:scripts/lib/security.sh"
        "scripts/lib/holds.sh:scripts/lib/holds.sh"
        "scripts/lib/github_api.sh:scripts/lib/github_api.sh"
        "scripts/lib/tools.sh:scripts/lib/tools.sh"
        "scripts/lib/autofix.sh:scripts/lib/autofix.sh"
        "scripts/lib/doctor_fix.sh:scripts/lib/doctor_fix.sh"
        "scripts/lib/webhook.sh:scripts/lib/webhook.sh"
        "scripts/lib/notify.sh:scripts/lib/notify.sh"
        "scripts/lib/notifications.sh:scripts/lib/notifications.sh"
        "scripts/lib/newproj.sh:scripts/lib/newproj.sh"
        "scripts/lib/newproj_agents.sh:scripts/lib/newproj_agents.sh"
        "scripts/lib/newproj_detect.sh:scripts/lib/newproj_detect.sh"
        "scripts/lib/newproj_errors.sh:scripts/lib/newproj_errors.sh"
        "scripts/lib/newproj_logging.sh:scripts/lib/newproj_logging.sh"
        "scripts/lib/newproj_screens.sh:scripts/lib/newproj_screens.sh"
        "scripts/lib/newproj_tui.sh:scripts/lib/newproj_tui.sh"
        "scripts/lib/ntm_policy.py:scripts/lib/ntm_policy.py"
        "scripts/lib/newproj_screens/screen_agents_preview.sh:scripts/lib/newproj_screens/screen_agents_preview.sh"
        "scripts/lib/newproj_screens/screen_confirmation.sh:scripts/lib/newproj_screens/screen_confirmation.sh"
        "scripts/lib/newproj_screens/screen_directory.sh:scripts/lib/newproj_screens/screen_directory.sh"
        "scripts/lib/newproj_screens/screen_features.sh:scripts/lib/newproj_screens/screen_features.sh"
        "scripts/lib/newproj_screens/screen_progress.sh:scripts/lib/newproj_screens/screen_progress.sh"
        "scripts/lib/newproj_screens/screen_project_name.sh:scripts/lib/newproj_screens/screen_project_name.sh"
        "scripts/lib/newproj_screens/screen_success.sh:scripts/lib/newproj_screens/screen_success.sh"
        "scripts/lib/newproj_screens/screen_tech_stack.sh:scripts/lib/newproj_screens/screen_tech_stack.sh"
        "scripts/lib/newproj_screens/screen_welcome.sh:scripts/lib/newproj_screens/screen_welcome.sh"
        "scripts/templates/acfs-nightly-update.service:scripts/templates/acfs-nightly-update.service"
        "scripts/templates/acfs-nightly-update.timer:scripts/templates/acfs-nightly-update.timer"
        "acfs.manifest.yaml:acfs.manifest.yaml"
        "checksums.yaml:checksums.yaml"
        "scripts/completions/_acfs:completions/_acfs"
        "scripts/completions/acfs.bash:completions/acfs.bash"
        "acfs/zsh/acfs.zshrc:zsh/acfs.zshrc"
        "acfs/zsh/p10k.zsh:zsh/p10k.zsh"
        "VERSION:VERSION"
        "CHANGELOG.md:CHANGELOG.md"
    )

    for pair in "${file_pairs[@]}"; do
        local repo_rel="${pair%%:*}"
        local deployed_rel="${pair##*:}"
        _acfs_sync_deployed_file "$repo_rel" "$deployed_rel" || return $?
    done

    local -a generated_paths=(
        scripts/generated/doctor_checks.sh
        scripts/generated/install_acfs.sh
        scripts/generated/install_agents.sh
        scripts/generated/install_all.sh
        scripts/generated/install_base.sh
        scripts/generated/install_cli.sh
        scripts/generated/install_cloud.sh
        scripts/generated/install_db.sh
        scripts/generated/install_filesystem.sh
        scripts/generated/install_lang.sh
        scripts/generated/install_network.sh
        scripts/generated/install_shell.sh
        scripts/generated/install_stack.sh
        scripts/generated/install_tools.sh
        scripts/generated/install_users.sh
        scripts/generated/internal_checksums.sh
        scripts/generated/manifest_index.sh
    )
    local generated_script=""
    local expected_generated=""
    local generated_allowed=false
    local generated_tree=""
    if [[ -n "$source_ref" ]]; then
        if ! generated_tree="$(update_bootstrap_git ls-tree -r --name-only "$source_ref" -- scripts/generated 2>/dev/null)"; then
            log_to_file "Unable to enumerate generated runtime assets from $source_ref"
            return 1
        fi
        while IFS= read -r generated_script; do
            [[ "$generated_script" == scripts/generated/*.sh ]] || continue
            generated_allowed=false
            for expected_generated in "${generated_paths[@]}"; do
                if [[ "$generated_script" == "$expected_generated" ]]; then
                    generated_allowed=true
                    break
                fi
            done
            if [[ "$generated_allowed" != "true" ]]; then
                log_to_file "Refusing unexpected generated runtime asset from $source_ref: $generated_script"
                return 1
            fi
        done <<< "$generated_tree"
    else
        for generated_script in "$ACFS_REPO_ROOT/scripts/generated/"*.sh; do
            [[ -f "$generated_script" ]] || continue
            generated_script="scripts/generated/$(basename "$generated_script")"
            generated_allowed=false
            for expected_generated in "${generated_paths[@]}"; do
                if [[ "$generated_script" == "$expected_generated" ]]; then
                    generated_allowed=true
                    break
                fi
            done
            if [[ "$generated_allowed" != "true" ]]; then
                log_to_file "Refusing unexpected generated runtime asset: $generated_script"
                return 1
            fi
        done
    fi

    for generated_script in "${generated_paths[@]}"; do
        if [[ "$generated_script" == "$catalog_relative" && -n "$catalog_snapshot" ]]; then
            : # Publish admitted bytes even if the working tree changed.
        elif [[ -n "$source_ref" ]]; then
            if ! update_bootstrap_git cat-file -e "${source_ref}:${generated_script}" 2>/dev/null; then
                continue
            fi
        elif [[ ! -f "$ACFS_REPO_ROOT/$generated_script" || -L "$ACFS_REPO_ROOT/$generated_script" ]]; then
            continue
        fi
        _acfs_sync_deployed_file "$generated_script" "$generated_script" || return $?
    done

    local lesson_file=""
    local lesson_name=""
    if [[ -n "$source_ref" ]]; then
        while IFS= read -r lesson_file; do
            [[ "$lesson_file" == acfs/onboard/lessons/*.md ]] || continue
            lesson_name="$(basename "$lesson_file")"
            _acfs_sync_deployed_file "$lesson_file" "onboard/lessons/$lesson_name" || return $?
        done < <(update_bootstrap_git ls-tree -r --name-only "$source_ref" -- acfs/onboard/lessons 2>/dev/null || true)
    else
        for lesson_file in "$ACFS_REPO_ROOT/acfs/onboard/lessons/"*.md; do
            [[ -f "$lesson_file" ]] || continue
            lesson_name="$(basename "$lesson_file")"
            _acfs_sync_deployed_file "acfs/onboard/lessons/$lesson_name" "onboard/lessons/$lesson_name" || return $?
        done
    fi

    if [[ $synced -gt 0 ]]; then
        if [[ -n "$source_ref" ]]; then
            log_to_file "Synced $synced file(s) from $source_ref to $acfs_home"
        else
            log_to_file "Synced $synced file(s) from repo to $acfs_home"
        fi
    fi

    update_normalize_runtime_modes "$acfs_home"
)

# The fleet tools refuse group/other-writable runtime files and directories,
# since another writer could swap reviewed code. Under a per-user-group umask
# (0002, Ubuntu's default for login users) installer copies, git pulls of a
# self-managed ~/.acfs and the syncs above all leave 664/775 modes, so
# `acfs swarm inventory probe-fleet` refused ACFS's own runtime as
# unsafe_input_file. Normalize private, owned runtime objects without following
# mutable pathnames for chmod or changing foreign/shared subtrees.
update_normalize_runtime_modes() {
    local acfs_home="${1:-}"
    local python_bin=""
    local timeout_bin=""
    local stat_bin=""
    local runtime_owner=""
    local repair_output="" repair_line="" repair_status=0

    acfs_home="${acfs_home%/}"
    [[ -n "$acfs_home" && "$acfs_home" == /* ]] || return 0
    [[ "$acfs_home" != "${HOME%/}" ]] || return 0
    [[ -d "$acfs_home" || -L "$acfs_home" ]] || return 0
    python_bin="$(update_system_binary_path python3 2>/dev/null || true)"
    timeout_bin="$(update_system_binary_path timeout 2>/dev/null || true)"
    if [[ -z "$python_bin" || -z "$timeout_bin" ]]; then
        log_to_file "Skipped runtime mode repair under $acfs_home: trusted Python/timeout unavailable"
        return 0
    fi

    # Keep the early root refusal, but do not treat it as authority for the
    # descendants. The helper checks every opened directory and file again.
    if [[ "$EUID" == 0 ]]; then
        stat_bin="$(update_system_binary_path stat 2>/dev/null || true)"
        if [[ -n "$stat_bin" ]]; then
            runtime_owner="$("$stat_bin" -c '%u' "$acfs_home" 2>/dev/null || "$stat_bin" -f '%u' "$acfs_home" 2>/dev/null || true)"
        fi
        if [[ "$runtime_owner" != 0 ]]; then
            log_to_file "Skipped runtime mode repair under $acfs_home as root (owner uid ${runtime_owner:-unknown}); the owner's own acfs update repairs it"
            return 0
        fi
    fi

    repair_output="$("$timeout_bin" --signal=KILL 60 "$python_bin" -I -u - \
        "$acfs_home" "${DRY_RUN:-false}" <<'ACFS_RUNTIME_MODES_PY'
import errno
import grp
import os
import pwd
import stat
import sys

root, dry_run = sys.argv[1:]
dry_run = dry_run == "true"
uid, gid = os.geteuid(), os.getegid()
held, scans = [], []
changed = skipped = 0
private_group_result = None
directory_flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC


class Refused(ValueError):
    pass


class Replaced(Refused):
    pass


def identity(info):
    # Concurrent creation of unrelated children must not invalidate a directory.
    return (info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_gid)


def refuse(path, reason, info=None, replaced=False):
    observed = (f"uid={info.st_uid}, gid={info.st_gid}, "
                f"mode={stat.S_IMODE(info.st_mode):04o}" if info else "ownership/mode unavailable")
    error = Replaced if replaced else Refused
    raise error(f"Runtime mode repair refused {path!r}: {reason} ({observed}). "
                "Stop concurrent writers and review this component's ownership, group and ACL sharing; "
                "repair only an intended private runtime, without recursive chmod/chown or following links.")


def record(error):
    global skipped
    skipped += 1
    print(str(error), flush=True)


def named_info(parent, name, path):
    try:
        return os.stat(name, dir_fd=parent, follow_symlinks=False)
    except OSError as error:
        refuse(path, f"cannot inspect component: {error.strerror}", replaced=True)


def fence():
    for node in held:
        current = os.fstat(node["fd"])
        if identity(current) != node["identity"]:
            refuse(node["path"], "directory identity or permissions changed", current, replaced=True)
        if node["parent"] is not None:
            named = named_info(node["parent"], node["name"], node["path"])
            if identity(named) != identity(current):
                refuse(node["path"], "directory path was replaced", named, replaced=True)


def private_group():
    global private_group_result
    if private_group_result is None:
        try:
            account, group = pwd.getpwuid(uid), grp.getgrgid(gid)
            private_group_result = (account.pw_gid == gid and group.gr_name == account.pw_name
                                    and not (set(group.gr_mem) - {account.pw_name})
                                    and not any(other.pw_uid != uid and other.pw_gid == gid
                                                for other in pwd.getpwall()))
        except (KeyError, OSError):
            private_group_result = False
    return private_group_result


def has_acl(fd, path, info):
    if not hasattr(os, "getxattr"):
        refuse(path, "ACL inspection is unavailable", info)
    for attribute in ("system.posix_acl_access", "system.posix_acl_default"):
        try:
            if os.getxattr(fd, attribute):
                return True
        except OSError as error:
            if error.errno not in (errno.ENODATA, errno.ENOTSUP, errno.EOPNOTSUPP):
                refuse(path, f"cannot inspect sharing ACL: {error.strerror}", info)
    return False


def open_directory(parent, name, path, managed, device=None):
    global changed
    before = named_info(parent, name, path)
    if not stat.S_ISDIR(before.st_mode):
        refuse(path, "symlink or non-directory component", before)
    if before.st_uid not in ((uid,) if managed else (0, uid)):
        refuse(path, "foreign-owned directory; subtree was not traversed", before)
    if device is not None and before.st_dev != device:
        refuse(path, "different filesystem; subtree was not traversed", before)
    try:
        fd = os.open(name, directory_flags, dir_fd=parent)
    except OSError as error:
        refuse(path, f"cannot open directory without following links: {error.strerror}", before)
    node = {"fd": fd, "parent": parent, "name": name, "path": path,
            "identity": identity(before)}
    held.append(node)
    try:
        current = os.fstat(fd)
        if identity(current) != identity(before):
            refuse(path, "directory changed while opening", current, replaced=True)
        mode = stat.S_IMODE(current.st_mode)
        sticky_tmp = (not managed and path in ("/tmp", "/var/tmp")
                      and current.st_uid == 0 and mode == 0o1777)
        if mode & 0o022 and not sticky_tmp:
            if (not managed or current.st_gid != gid or mode & 0o7002
                    or not private_group() or has_acl(fd, path, current)):
                refuse(path, "shared or writable directory is not eligible for private repair", current)
            fence()
            if not dry_run:
                tightened = mode & ~0o022
                os.fchmod(fd, tightened)
                after = os.fstat(fd)
                expected = (current.st_dev, current.st_ino, stat.S_IFDIR | tightened, uid, current.st_gid)
                if identity(after) != expected:
                    refuse(path, "directory changed during permission repair", after, replaced=True)
                node["identity"] = identity(after)
                fence()
            changed += 1
        fence()
        return node
    except BaseException:
        held.pop()
        os.close(fd)
        raise


def normalize_file(parent, name, path, before):
    global changed
    mode = stat.S_IMODE(before.st_mode)
    if not mode & 0o022:
        return
    if before.st_uid != uid:
        refuse(path, "foreign-owned file", before)
    if before.st_nlink != 1:
        refuse(path, "multiply-linked file may also exist outside the runtime", before)
    if before.st_gid != gid or mode & 0o7000 or not private_group():
        refuse(path, "shared group or special-mode file", before)
    try:
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=parent)
    except OSError as error:
        refuse(path, f"cannot open file without following links: {error.strerror}", before)
    try:
        current = os.fstat(fd)
        if identity(current) != identity(before) or current.st_nlink != 1:
            refuse(path, "file changed while opening", current)
        if has_acl(fd, path, current):
            refuse(path, "file has a sharing ACL", current)
        fence()
        named = named_info(parent, name, path)
        if identity(named) != identity(current) or named.st_nlink != 1:
            refuse(path, "file path was replaced before permission repair", named)
        if not dry_run:
            tightened = mode & ~0o022
            os.fchmod(fd, tightened)
            after = os.fstat(fd)
            expected = (current.st_dev, current.st_ino, stat.S_IFREG | tightened, uid, current.st_gid)
            if identity(after) != expected or after.st_nlink != 1:
                refuse(path, "file changed during permission repair", after)
            fence()
            named = named_info(parent, name, path)
            if identity(named) != identity(after) or named.st_nlink != 1:
                refuse(path, "file path was replaced during permission repair", named)
        changed += 1
    finally:
        os.close(fd)


try:
    if (not root.startswith("/") or root.startswith("//") or root == "/"
            or os.path.normpath(root) != root or any(char in root for char in "\r\n\x00")):
        refuse(root, "runtime path must be canonical and absolute")
    parent = open_directory(None, "/", "/", False)
    parts, path = root.split("/")[1:], ""
    for index, part in enumerate(parts):
        path += "/" + part
        parent = open_directory(parent["fd"], part, path, index == len(parts) - 1)
    device = os.fstat(parent["fd"]).st_dev
    scans.append((parent, os.scandir(parent["fd"])))
    while scans:
        node, entries = scans[-1]
        try:
            entry = next(entries)
        except StopIteration:
            fence()
            entries.close()
            scans.pop()
            held.pop()
            os.close(node["fd"])
            continue
        if node["path"] == root and entry.name == ".git":
            continue
        child_path = node["path"] + "/" + entry.name
        try:
            before = named_info(node["fd"], entry.name, child_path)
            if stat.S_ISDIR(before.st_mode):
                child = open_directory(node["fd"], entry.name, child_path, True, device)
                try:
                    iterator = os.scandir(child["fd"])
                except OSError:
                    held.pop()
                    os.close(child["fd"])
                    raise
                scans.append((child, iterator))
            elif stat.S_ISREG(before.st_mode):
                normalize_file(node["fd"], entry.name, child_path, before)
            # Symlinks and special files are never followed or chmodded.
        except Replaced:
            raise
        except Refused as error:
            record(error)
        except OSError as error:
            record(f"Runtime mode repair refused {child_path!r}: {error.strerror}")
    fence()
except Refused as error:
    record(error)
except OSError as error:
    component = held[-1]["path"] if held else root
    record(f"Runtime mode repair refused {component!r}: {error.strerror}")
finally:
    for _, iterator in reversed(scans):
        iterator.close()
    for node in reversed(held):
        os.close(node["fd"])

if changed:
    action = "Would remove" if dry_run else "Removed"
    print(f"{action} group/other write from {changed} path(s) under {root}", flush=True)
if skipped:
    print(f"Runtime mode repair incomplete under {root}: {skipped} unsafe component(s) refused; "
          "review the exact-component diagnostics before retrying.", flush=True)
    sys.exit(1)
ACFS_RUNTIME_MODES_PY
    )" || repair_status=$?
    while IFS= read -r repair_line; do
        [[ -z "$repair_line" ]] || log_to_file "$repair_line"
    done <<< "$repair_output"
    if [[ "$repair_status" -ne 0 ]]; then
        log_to_file "Unable to complete safe runtime mode repair under $acfs_home (helper exit $repair_status)"
    fi
    # Best effort only; deployment and execution retain their independent
    # unsafe-path checks. A refusal is logged, never advertised as full repair.
    return 0
}

sync_acfs_global_wrapper() (
    update_load_module_selection || exit 1
    update_module_is_selected acfs.doctor || exit 0
    local source_ref="${1:-}"
    local deployed_file="${2:-/usr/local/bin/acfs}"
    local repo_rel="scripts/acfs-global"
    local source_file="$ACFS_REPO_ROOT/$repo_rel"
    local source_tmp=""
    local source_label="$repo_rel"
    local source_mode=""
    local deployed_dir="${deployed_file%/*}"
    local -a deploy_prefix=()

    trap 'if [[ -n "$source_tmp" ]]; then rm -f -- "$source_tmp"; fi' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM

    if [[ -n "$source_ref" ]]; then
        source_label="${source_ref}:$repo_rel"
        if ! source_mode="$(update_bootstrap_git ls-tree "$source_ref" -- "$repo_rel" 2>/dev/null | awk 'NR == 1 { print $1 }')"; then
            log_to_file "Failed to read source mode for $source_label"
            exit 1
        fi
        case "$source_mode" in
            "") exit 0 ;; # Older refs can omit this optional entry point.
            100644|100755) ;;
            *)
                log_to_file "Refusing global wrapper from $source_label (git mode: $source_mode)"
                exit 1
                ;;
        esac
        if ! source_tmp="$(mktemp "${TMPDIR:-/tmp}/acfs-global-sync.XXXXXX" 2>/dev/null)"; then
            log_to_file "Failed to create source staging file for $source_label"
            exit 1
        fi
        if ! update_bootstrap_git show "${source_ref}:$repo_rel" > "$source_tmp" 2>/dev/null; then
            log_to_file "Failed to extract $source_label"
            exit 1
        fi
        source_file="$source_tmp"
    else
        [[ -f "$source_file" ]] || exit 0
    fi

    if [[ -f "$deployed_file" ]] && cmp -s "$source_file" "$deployed_file" && [[ -x "$deployed_file" ]]; then
        exit 0
    fi

    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        log_to_file "Would sync $source_label -> $deployed_file"
        exit 0
    fi

    # Atomic replacement needs a writable directory, even when the old file
    # itself is writable. Choose privileges before staging: a failed copy or
    # rename is an update failure, not a reason to retry arbitrary I/O as root.
    if [[ ! -w "$deployed_dir" ]]; then
        if ! update_sudo_prefix deploy_prefix || ! "${deploy_prefix[@]}" true >/dev/null 2>&1; then
            log_to_file "Skipped syncing $source_label -> $deployed_file (needs root)"
            exit 0
        fi
    fi

    update_atomic_deploy_file "$source_file" "$deployed_file" 755 "" "$source_label" \
        "${deploy_prefix[@]}" || exit $?
    log_to_file "Synced $source_label -> $deployed_file"
)

sync_acfs_global_command_links() {
    update_load_module_selection || return 1
    local acfs_home=""
    local global_bin_dir="${ACFS_GLOBAL_BIN_DIR:-/usr/local/bin}"
    local spec=""
    local source_path=""
    local dest_path=""
    local sudo_bin=""

    acfs_home="$(update_runtime_acfs_home 2>/dev/null || true)"
    [[ -n "$acfs_home" ]] || return 0
    [[ -n "$global_bin_dir" && "$global_bin_dir" == /* && "$global_bin_dir" != "/" ]] || return 0

    for spec in \
        "$acfs_home/bin/acfs-update:$global_bin_dir/acfs-update" \
        "$acfs_home/onboard/onboard.sh:$global_bin_dir/onboard"
    do
        source_path="${spec%%:*}"
        dest_path="${spec#*:}"

        case "$dest_path" in
            */acfs-update) update_module_is_selected acfs.update || continue ;;
            */onboard) update_module_is_selected acfs.onboard || continue ;;
        esac

        if [[ ! -x "$source_path" ]]; then
            log_to_file "Skipped linking $dest_path -> $source_path (source missing)"
            continue
        fi

        if [[ -L "$dest_path" ]] && [[ "$(readlink "$dest_path" 2>/dev/null || true)" == "$source_path" ]]; then
            continue
        fi

        if [[ -e "$dest_path" && ! -L "$dest_path" ]]; then
            log_to_file "Skipped linking $dest_path -> $source_path (non-symlink exists)"
            continue
        fi

        if [[ "${DRY_RUN:-false}" == "true" ]]; then
            log_to_file "Would link $dest_path -> $source_path"
            continue
        fi

        if mkdir -p "$global_bin_dir" 2>/dev/null && ln -sfn "$source_path" "$dest_path" 2>/dev/null; then
            log_to_file "Linked $dest_path -> $source_path"
            continue
        fi

        sudo_bin="$(update_system_binary_path sudo 2>/dev/null || true)"
        if [[ -n "$sudo_bin" ]] && "$sudo_bin" -n true >/dev/null 2>&1; then
            "$sudo_bin" -n mkdir -p "$global_bin_dir" 2>/dev/null || true
            if "$sudo_bin" -n ln -sfn "$source_path" "$dest_path" 2>/dev/null; then
                log_to_file "Linked $dest_path -> $source_path"
                continue
            fi
        fi

        log_to_file "Skipped linking $dest_path -> $source_path (needs root)"
    done

    # Resumed installs used to leave a copy of doctor.sh in the primary bin
    # dir. It takes ~/.local for the installation and refuses every command,
    # also when /usr/local/bin/acfs hands over to it. Replace only that copy.
    update_module_is_selected acfs.doctor || return 0
    local -a header=()
    source_path="$acfs_home/bin/acfs"
    dest_path="$(update_runtime_primary_bin_dir 2>/dev/null || true)/acfs"
    [[ -x "$source_path" && -f "$dest_path" && ! -L "$dest_path" ]] || return 0
    [[ ! "$dest_path" -ef "$source_path" && -r "$dest_path" ]] || return 0
    mapfile -t -n 4 header < "$dest_path"
    [[ "${header[3]:-}" == "# ACFS Doctor - System Health Check" ]] || return 0
    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        log_to_file "Would link $dest_path -> $source_path"
    elif update_run_in_target_context "" ln -sfn "$source_path" "$dest_path" 2>/dev/null; then
        log_to_file "Linked $dest_path -> $source_path"
    else
        log_item "fail" "acfs command" "could not replace $dest_path; run: ln -sf $source_path $dest_path"
    fi
}

# ============================================================
# Checksums Refresh (Auto-update from GitHub)
# ============================================================

CHECKSUMS_LOCAL="${ACFS_HOME:-$HOME/.acfs}/checksums.yaml"

# State-dir cache for remotely fetched checksums on git-checkout installs.
# refresh_checksums() writes here instead of clobbering a tracked
# checksums.yaml inside a git work tree (issue #364).
update_remote_checksums_cache_file() {
    local state_home="${XDG_STATE_HOME:-}"
    if [[ -z "$state_home" ]]; then
        local runtime_home=""
        runtime_home="$(update_existing_home "${HOME:-}" 2>/dev/null || true)"
        [[ -n "$runtime_home" ]] || return 1
        state_home="$runtime_home/.local/state"
    fi
    printf '%s\n' "$state_home/acfs/checksums.remote.yaml"
}

# Return 0 when the given directory lives inside a git work tree (a checkout
# install), meaning tracked files there must never be overwritten in place.
update_dir_is_git_checkout() {
    local dir="$1"
    [[ -n "$dir" && -d "$dir" ]] || return 1
    command -v git >/dev/null 2>&1 || return 1
    [[ "$(update_git_at "$dir" rev-parse --is-inside-work-tree 2>/dev/null)" == "true" ]]
}

update_resolve_checksums_file() {
    local installed_checksums=""
    local repo_checksums=""
    local default_acfs_home=""
    local remote_cache=""
    default_acfs_home="$(update_runtime_acfs_home 2>/dev/null || true)"
    [[ -n "$default_acfs_home" ]] && installed_checksums="$default_acfs_home/checksums.yaml"

    # A validated generation is the immutable baseline. A deliberately
    # refreshed remote ledger may supersede it through the existing cache.
    if [[ -n "$_ACFS_BOOTSTRAP_ROOT" ]]; then
        installed_checksums="$_ACFS_BOOTSTRAP_ROOT/checksums.yaml"
    fi

    # On git-checkout installs refresh_checksums() maintains a state-dir cache
    # of the latest remote ledger instead of touching the tracked file. Prefer
    # that cache when it is valid and not older than the tracked candidates.
    remote_cache="$(update_remote_checksums_cache_file 2>/dev/null || true)"
    if [[ -n "$remote_cache" && -f "$remote_cache" && ! -L "$remote_cache" && -r "$remote_cache" ]] \
        && update_checksums_file_has_required_metadata "$remote_cache" 2>/dev/null; then
        local newer_tracked=""
        local -a tracked_candidates=("$installed_checksums")
        if [[ -z "$_ACFS_BOOTSTRAP_ROOT" ]]; then
            tracked_candidates+=("${ACFS_REPO_ROOT:+${ACFS_REPO_ROOT}/checksums.yaml}")
        fi
        for newer_tracked in "${tracked_candidates[@]}"; do
            [[ -n "$newer_tracked" && -f "$newer_tracked" && "$newer_tracked" -nt "$remote_cache" ]] && break
            newer_tracked=""
        done
        if [[ -z "$newer_tracked" ]]; then
            printf '%s\n' "$remote_cache"
            return 0
        fi
    fi

    if [[ -n "$_ACFS_BOOTSTRAP_ROOT" ]]; then
        printf '%s\n' "$installed_checksums"
        return 0
    fi

    if [[ -n "${ACFS_REPO_ROOT:-}" ]] && [[ -r "${ACFS_REPO_ROOT}/checksums.yaml" ]]; then
        repo_checksums="${ACFS_REPO_ROOT}/checksums.yaml"
    fi

    # When running update.sh from a repo checkout, prefer the repo's committed
    # checksums over any installed ~/.acfs cache so local development does not
    # inherit stale metadata from an older ACFS install.
    if [[ -n "$repo_checksums" ]] && [[ "${ACFS_REPO_ROOT}" != "$default_acfs_home" ]]; then
        printf '%s\n' "$repo_checksums"
        return 0
    fi

    if [[ -r "$installed_checksums" ]]; then
        printf '%s\n' "$installed_checksums"
        return 0
    fi

    if [[ -n "$repo_checksums" ]]; then
        printf '%s\n' "$repo_checksums"
        return 0
    fi

    return 1
}

update_sync_known_installer_urls_from_checksums() {
    local file="${1:-${CHECKSUMS_FILE:-}}"
    local current_tool=""
    local in_installers=false
    local installers_indent=0
    local tool_indent=""
    local line=""
    local installers_decl=""

    [[ -n "$file" && -r "$file" ]] || return 0
    installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null)" || return 0
    [[ "$installers_decl" =~ ^declare[[:space:]]+-[^[:space:]]*A[^[:space:]]*[[:space:]]+KNOWN_INSTALLERS= ]] || return 0

    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"

        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ -z "${line//[[:space:]]/}" ]] && continue

        local indent="${line%%[^ ]*}"
        local indent_len="${#indent}"

        if [[ "$in_installers" == "false" ]]; then
            if [[ "$line" =~ ^[[:space:]]*installers:[[:space:]]*$ ]]; then
                in_installers=true
                installers_indent="$indent_len"
                tool_indent=""
                current_tool=""
            fi
            continue
        fi

        if (( indent_len <= installers_indent )); then
            in_installers=false
            tool_indent=""
            current_tool=""
            continue
        fi

        if [[ "$line" =~ ^[[:space:]]*([[:alnum:]_-]+):[[:space:]]*$ ]]; then
            if [[ -z "$tool_indent" ]]; then
                tool_indent="$indent_len"
            fi

            if (( indent_len == tool_indent )); then
                current_tool="${BASH_REMATCH[1]}"
                continue
            fi
        fi

        if [[ -n "$current_tool" ]] && [[ "$line" =~ ^[[:space:]]*url:[[:space:]]*(.*)$ ]]; then
            local refreshed_url="${BASH_REMATCH[1]}"
            refreshed_url="${refreshed_url%%#*}"
            refreshed_url="${refreshed_url%"${refreshed_url##*[![:space:]]}"}"
            refreshed_url="${refreshed_url#"${refreshed_url%%[![:space:]]*}"}"
            refreshed_url="${refreshed_url%\"}"
            refreshed_url="${refreshed_url#\"}"
            refreshed_url="${refreshed_url%\'}"
            refreshed_url="${refreshed_url#\'}"
            [[ "$refreshed_url" =~ ^https://[^[:space:]]+$ ]] || continue

            local previous_url="${KNOWN_INSTALLERS[$current_tool]:-}"
            if [[ "$previous_url" != "$refreshed_url" ]]; then
                KNOWN_INSTALLERS["$current_tool"]="$refreshed_url"
                log_to_file "Updated verified installer URL for $current_tool from checksums.yaml"
            fi
        fi
    done < "$file"

    return 0
}

update_required_checksum_tools() {
    printf '%s\n' \
        aadc antigravity apr asb atuin br brenner_bot bun bv caam casr cass claude cm csctf dcg dsr \
        ee fmd fsfs gemini_patch giil grok jfp mcp_agent_mail mdwb ms ntm nvm ohmyzsh omp opencode \
        pcr pfr pi pt rano rch ru rust s2p sbh slb srps tru ubs uv xf zoxide
}

update_checksums_file_has_required_metadata() {
    local file="$1"
    local current_tool=""
    local in_installers=false
    local installers_indent=0
    local tool_indent=""
    local line=""
    local -A parsed_urls=()
    local -A parsed_sha256=()

    [[ -r "$file" ]] || return 1

    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"

        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ -z "${line//[[:space:]]/}" ]] && continue

        local indent="${line%%[^ ]*}"
        local indent_len="${#indent}"

        if [[ "$in_installers" == "false" ]]; then
            if [[ "$line" =~ ^[[:space:]]*installers:[[:space:]]*$ ]]; then
                in_installers=true
                installers_indent="$indent_len"
                tool_indent=""
                current_tool=""
            fi
            continue
        fi

        if (( indent_len <= installers_indent )); then
            in_installers=false
            tool_indent=""
            current_tool=""
            continue
        fi

        if [[ "$line" =~ ^[[:space:]]*([[:alnum:]_-]+):[[:space:]]*$ ]]; then
            if [[ -z "$tool_indent" ]]; then
                tool_indent="$indent_len"
            fi

            if (( indent_len == tool_indent )); then
                current_tool="${BASH_REMATCH[1]}"
                continue
            fi
        fi

        [[ -n "$current_tool" ]] || continue

        if [[ "$line" =~ ^[[:space:]]*url:[[:space:]]*(.*)$ ]]; then
            local refreshed_url="${BASH_REMATCH[1]}"
            refreshed_url="${refreshed_url%%#*}"
            refreshed_url="${refreshed_url%"${refreshed_url##*[![:space:]]}"}"
            refreshed_url="${refreshed_url#"${refreshed_url%%[![:space:]]*}"}"
            refreshed_url="${refreshed_url%\"}"
            refreshed_url="${refreshed_url#\"}"
            refreshed_url="${refreshed_url%\'}"
            refreshed_url="${refreshed_url#\'}"

            if [[ "$refreshed_url" =~ ^https://[^[:space:]]+$ ]]; then
                parsed_urls["$current_tool"]="$refreshed_url"
            fi
            continue
        fi

        if [[ "$line" =~ ^[[:space:]]*sha256:[[:space:]]*(.*)$ ]]; then
            local refreshed_sha="${BASH_REMATCH[1]}"
            refreshed_sha="${refreshed_sha%%#*}"
            refreshed_sha="${refreshed_sha%"${refreshed_sha##*[![:space:]]}"}"
            refreshed_sha="${refreshed_sha#"${refreshed_sha%%[![:space:]]*}"}"
            refreshed_sha="${refreshed_sha%\"}"
            refreshed_sha="${refreshed_sha#\"}"
            refreshed_sha="${refreshed_sha%\'}"
            refreshed_sha="${refreshed_sha#\'}"

            if [[ "$refreshed_sha" =~ ^[0-9A-Fa-f]{64}$ ]]; then
                parsed_sha256["$current_tool"]="${refreshed_sha,,}"
            fi
        fi
    done < "$file"

    local tool
    while IFS= read -r tool; do
        if [[ -z "${parsed_urls[$tool]:-}" ]] || [[ -z "${parsed_sha256[$tool]:-}" ]]; then
            return 1
        fi
    done < <(update_required_checksum_tools)

    return 0
}

# Refresh checksums.yaml from GitHub before verifying installers
# This ensures we always have the latest checksums without requiring
# a full ACFS re-install.
refresh_checksums() {
    local quiet="${1:-false}"

    # Read-only contract: --dry-run must not perform network I/O or overwrite
    # the deployed checksums.yaml on disk. The existing cached file is used for
    # any verification reporting during the dry run.
    if update_is_read_only_mode; then
        [[ "$quiet" != "true" ]] && log_item "skip" "checksums refresh" "dry-run: would sync checksums.yaml from GitHub"
        return 0
    fi

    local checksums_local=""
    local checksums_ref="${ACFS_CHECKSUMS_REF:-main}"
    local date_bin=""
    local mkdir_bin=""
    local mktemp_bin=""
    local mv_bin=""
    local chmod_bin=""
    local rm_bin=""
    local cache_buster=""
    local api_url="https://api.github.com/repos/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/contents/checksums.yaml?ref=${checksums_ref}"
    local raw_url=""
    local fetched_source=""
    local fetched_valid=false

    date_bin="$(update_system_binary_path date 2>/dev/null || true)"
    mkdir_bin="$(update_system_binary_path mkdir 2>/dev/null || true)"
    mktemp_bin="$(update_system_binary_path mktemp 2>/dev/null || true)"
    mv_bin="$(update_system_binary_path mv 2>/dev/null || true)"
    chmod_bin="$(update_system_binary_path chmod 2>/dev/null || true)"
    rm_bin="$(update_system_binary_path rm 2>/dev/null || true)"

    if [[ -z "$mkdir_bin" || -z "$mktemp_bin" || -z "$mv_bin" || -z "$chmod_bin" ]]; then
        [[ "$quiet" != "true" ]] && log_item "warn" "checksums refresh" "trusted system tools unavailable, using cached"
        log_to_file "Checksums refresh failed: trusted system tools unavailable"
        return 1
    fi

    if [[ -n "$date_bin" ]]; then
        cache_buster="$("$date_bin" +%s 2>/dev/null || printf '0')"
    else
        cache_buster="0"
    fi
    raw_url="https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${checksums_ref}/checksums.yaml?cb=${cache_buster}"

    checksums_local="$(update_runtime_acfs_home 2>/dev/null || true)"
    if [[ -z "$checksums_local" ]]; then
        log_to_file "Checksums refresh skipped: unable to resolve runtime ACFS home"
        return 1
    fi

    # Both Git checkouts and active generations retain an immutable baseline.
    # Put a deliberately refreshed installer ledger in the state-dir cache
    # that update_resolve_checksums_file()/security.sh can actually consume.
    if [[ -n "$_ACFS_BOOTSTRAP_ROOT" ]] || update_dir_is_git_checkout "$checksums_local"; then
        local cache_target=""
        cache_target="$(update_remote_checksums_cache_file 2>/dev/null || true)"
        if [[ -z "$cache_target" ]]; then
            log_to_file "Checksums refresh skipped: checkout install but no state cache path"
            return 1
        fi
        log_to_file "Checkout install detected: refreshing checksums into $cache_target"
        checksums_local="$cache_target"
    else
        checksums_local="$checksums_local/checksums.yaml"
    fi

    # Create directory if needed
    if ! "$mkdir_bin" -p "${checksums_local%/*}"; then
        [[ "$quiet" != "true" ]] && log_item "warn" "checksums refresh" "failed to prepare cache directory, using cached"
        log_to_file "Checksums refresh failed: mkdir failed"
        return 1
    fi

    # Download with timeout and retry
    local tmp_checksums
    tmp_checksums=$("$mktemp_bin" "${TMPDIR:-/tmp}/acfs-checksums.XXXXXX" 2>/dev/null || true)
    if [[ -z "$tmp_checksums" ]]; then
        [[ "$quiet" != "true" ]] && log_item "warn" "checksums refresh" "failed to create temp file, using cached"
        log_to_file "Checksums refresh failed: mktemp failed"
        return 1
    fi

    if update_curl \
        --connect-timeout 5 \
        --max-time 30 \
        -H "Accept: application/vnd.github.raw" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        -o "$tmp_checksums" \
        "$api_url" 2>/dev/null; then
        if update_checksums_file_has_required_metadata "$tmp_checksums"; then
            fetched_source="$api_url"
            fetched_valid=true
        else
            log_to_file "Checksums refresh API content was invalid; trying raw fallback"
        fi
    else
        log_to_file "Checksums refresh API fetch failed; trying raw fallback"
    fi

    if [[ "$fetched_valid" != "true" ]] && update_curl --connect-timeout 5 --max-time 30 -o "$tmp_checksums" "$raw_url" 2>/dev/null; then
        fetched_source="$raw_url"
        if update_checksums_file_has_required_metadata "$tmp_checksums"; then
            fetched_valid=true
        fi
    fi

    if [[ "$fetched_valid" != "true" ]]; then
        [[ -n "$rm_bin" ]] && "$rm_bin" -f "$tmp_checksums" 2>/dev/null || true
        [[ "$quiet" != "true" ]] && log_item "warn" "checksums refresh" "invalid or unavailable remote checksums, using cached"
        log_to_file "Checksums refresh failed: invalid or unavailable remote checksums"
        return 1
    fi

    if "$mv_bin" "$tmp_checksums" "$checksums_local" 2>/dev/null; then
        "$chmod_bin" 644 "$checksums_local" 2>/dev/null || true  # Ensure readable permissions
        if [[ "$quiet" != "true" ]]; then
            log_item "ok" "checksums refresh" "synced from GitHub"
        fi
        log_to_file "Refreshed checksums.yaml from $fetched_source"
        return 0
    else
        [[ -n "$rm_bin" ]] && "$rm_bin" -f "$tmp_checksums" 2>/dev/null || true
        [[ "$quiet" != "true" ]] && log_item "warn" "checksums refresh" "failed to install, using cached"
        log_to_file "Checksums refresh failed: mv failed"
        return 1
    fi
}

# ============================================================
# Upstream installer verification (checksums.yaml)
# ============================================================

UPDATE_SECURITY_READY=false
update_require_security() {
    if [[ "${UPDATE_SECURITY_READY}" == "true" ]]; then
        return 0
    fi

    # Refresh checksums from GitHub before loading
    # This ensures we have the latest checksums when security verification is needed
    refresh_checksums "${QUIET:-false}" || true

    # Check for security.sh in expected locations
    local security_script=""
    local candidate=""
    local primary_bin=""
    local runtime_acfs_home=""
    primary_bin="$(update_runtime_primary_bin_dir 2>/dev/null || true)"
    runtime_acfs_home="$(update_runtime_acfs_home 2>/dev/null || true)"
    local -a security_candidates=()
    if [[ -n "$_ACFS_BOOTSTRAP_ROOT" ]]; then
        security_candidates=("$_ACFS_BOOTSTRAP_ROOT/scripts/lib/security.sh")
    else
        [[ -n "$primary_bin" ]] && security_candidates+=("$primary_bin/security.sh")
        [[ -n "$runtime_acfs_home" ]] && security_candidates+=("$runtime_acfs_home/scripts/lib/security.sh")
        if [[ -n "${ACFS_REPO_ROOT:-}" ]]; then
            security_candidates+=("${ACFS_REPO_ROOT}/scripts/lib/security.sh")
        fi
    fi

    for candidate in "${security_candidates[@]}"; do
        if [[ -n "$candidate" ]] && [[ -f "$candidate" ]]; then
            security_script="$candidate"
            break
        fi
    done

    if [[ -z "$security_script" ]]; then
        echo "" >&2
        echo "═══════════════════════════════════════════════════════════════" >&2
        echo "  ERROR: security.sh not found" >&2
        echo "═══════════════════════════════════════════════════════════════" >&2
        echo "" >&2
        echo "  The security verification script is missing." >&2
        echo "  This is required for --stack updates." >&2
        echo "" >&2
        echo "  Checked locations:" >&2
        printf '    - %s\n' "${security_candidates[@]}" >&2
        echo "" >&2
        echo "  This usually means:" >&2
        echo "    1. You have an older ACFS installation, OR" >&2
        echo "    2. The installation didn't complete fully" >&2
        echo "" >&2
        echo "  TO FIX: Re-run the ACFS installer:" >&2
        echo "" >&2
        echo "    curl -fsSL https://agent-flywheel.com/install | bash -s -- --yes" >&2
        echo "" >&2
        echo "═══════════════════════════════════════════════════════════════" >&2
        echo "" >&2
        return 1
    fi

    local resolved_checksums_file=""
    resolved_checksums_file="$(update_resolve_checksums_file 2>/dev/null || true)"
    if [[ -n "$resolved_checksums_file" ]]; then
        export CHECKSUMS_FILE="$resolved_checksums_file"
    fi
    # shellcheck disable=SC1090,SC1091  # runtime-resolved absolute path source
    source "$security_script" || return 1
    load_checksums || return 1
    update_sync_known_installer_urls_from_checksums "${CHECKSUMS_FILE:-}"

    UPDATE_SECURITY_READY=true
    return 0
}

# Grok's ownership check and installer must see the same account, command
# directory and Cursor selectors. Do not accept inline overrides that could
# inspect one account and then install into another. The caller's custom
# selectors belong only to its own account, as with other maintenance jobs.
update_grok_target_env() {
    local inline_env="${1:-}"
    local target_user="" current_user="" target_home="" primary_bin="" target_path=""
    local cursor_config="" xdg_config="" value="" assignment=""
    target_user="$(update_target_user)" || return 1
    current_user="$(update_current_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != / ]] || return 1
    primary_bin="$(update_runtime_primary_bin_dir)" || return 1
    primary_bin="$(update_validate_bin_dir_for_home "$primary_bin" "$target_home")" || return 1
    target_path="$(ACFS_BIN_DIR="$primary_bin" update_target_path "$target_home")" || return 1

    if [[ "$target_user" == "$current_user" ]]; then
        cursor_config="${CURSOR_CONFIG_DIR:-}"
        xdg_config="${XDG_CONFIG_HOME:-}"
    fi
    for value in "$target_home" "$primary_bin" "$target_path" "$cursor_config" "$xdg_config"; do
        if [[ "$value" == *$'\n'* || "$value" == *$'\r'* ]]; then
            printf 'Grok update: target paths must not contain line breaks.\n' >&2
            return 1
        fi
    done
    if [[ -n "$cursor_config" ]]; then
        cursor_config="$(update_maintenance_absolute_path "$cursor_config")" || return 1
    fi
    if [[ -n "$xdg_config" ]]; then
        xdg_config="$(update_maintenance_absolute_path "$xdg_config")" || return 1
    fi
    # Relative selectors can acquire line breaks from the caller's directory.
    # Validate their final values before serializing environment assignments.
    for value in "$cursor_config" "$xdg_config"; do
        if [[ "$value" == *$'\n'* || "$value" == *$'\r'* ]]; then
            printf 'Grok update: target paths must not contain line breaks.\n' >&2
            return 1
        fi
    done

    while IFS= read -r assignment || [[ -n "$assignment" ]]; do
        [[ -n "$assignment" ]] || continue
        if [[ "$assignment" != "GROK_BIN_DIR=$primary_bin" ]]; then
            printf 'Grok update: only GROK_BIN_DIR matching the configured ACFS bin directory is accepted.\n' >&2
            return 1
        fi
    done <<< "$inline_env"

    printf '%s\n' "HOME=$target_home" "PATH=$target_path" \
        "ACFS_BIN_DIR=$primary_bin" "GROK_BIN_DIR=$primary_bin" \
        "CURSOR_CONFIG_DIR=$cursor_config" "XDG_CONFIG_HOME=$xdg_config"
}

# The canonical check is side-effect free and must run as the target account:
# root's writability checks and Cursor configuration do not describe that user.
# A ready result prints the payload path so consumers never rediscover a
# different executable through the updater's generic candidate search.
update_check_grok_command() {
    local mode="${1:-}"
    case "$mode" in preflight|ready) ;; *) return 1 ;; esac
    local helper_source="" target_env="" env_bin="" bash_bin="" assignment=""
    local -a env_args=()
    if ! helper_source="$(declare -f acfs_gnu_timeout_path acfs_grok_payload_path acfs_grok_is_self_update_payload acfs_grok_check)"; then
        printf 'Grok update: canonical command ownership verification is unavailable.\n' >&2
        return 1
    fi
    target_env="$(update_grok_target_env)" || return 1
    while IFS= read -r assignment; do
        env_args+=("$assignment")
    done <<< "$target_env"
    env_bin="$(update_system_binary_path env)" || return 1
    bash_bin="$(update_system_binary_path bash)" || return 1
    update_run_bounded_in_target_context "$env_bin" -i "${env_args[@]}" \
        "$bash_bin" --noprofile --norc -c "$helper_source"$'\n''
acfs_grok_check "$1" || exit 1
if [[ "$1" == ready ]]; then
    acfs_grok_payload_path
fi
' acfs-grok-check "$mode"
}

update_fsfs_linux_target_triple() {
    local arch=""

    [[ "$(uname -s 2>/dev/null)" == "Linux" ]] || return 1
    arch="$(uname -m 2>/dev/null || true)"

    case "$arch" in
        x86_64|amd64)
            printf '%s\n' "x86_64-unknown-linux-musl"
            ;;
        aarch64|arm64)
            printf '%s\n' "aarch64-unknown-linux-musl"
            ;;
        *)
            return 1
            ;;
    esac
}

update_is_valid_fsfs_version() {
    local version="${1:-}"
    [[ "$version" =~ ^v[0-9][A-Za-z0-9._-]*$ ]]
}

update_resolve_fsfs_latest_version() {
    if [[ -n "${ACFS_FSFS_VERSION:-}" ]]; then
        update_is_valid_fsfs_version "$ACFS_FSFS_VERSION" || return 1
        printf '%s\n' "$ACFS_FSFS_VERSION"
        return 0
    fi

    local latest_url="https://api.github.com/repos/Dicklesworthstone/frankensearch/releases/latest"
    local redirect_url="https://github.com/Dicklesworthstone/frankensearch/releases/latest"
    local tag=""
    tag="$(update_curl -H "Accept: application/vnd.github.v3+json" "$latest_url" 2>/dev/null \
        | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
        | head -n 1 || true)"

    if update_is_valid_fsfs_version "$tag"; then
        printf '%s\n' "$tag"
        return 0
    fi

    tag="$(update_curl -o /dev/null -w '%{url_effective}' "$redirect_url" 2>/dev/null \
        | sed -E 's|.*/tag/||' || true)"

    update_is_valid_fsfs_version "$tag" || return 1
    printf '%s\n' "$tag"
}

update_fetch_fsfs_artifact_checksum() {
    local checksum_url="$1"
    local checksum=""

    checksum="$(update_curl "$checksum_url" 2>/dev/null \
        | awk 'NR == 1 { print $1 }' || true)"
    [[ "$checksum" =~ ^[0-9A-Fa-f]{64}$ ]] || return 1
    printf '%s\n' "${checksum,,}"
}

update_resolve_fsfs_artifact_contract() {
    local fsfs_target="$1"
    local -a candidates=()
    local candidate=""
    local fsfs_version=""
    local fsfs_version_bare=""
    local fsfs_artifact_url=""
    local fsfs_checksum=""

    if [[ -z "$fsfs_target" ]]; then
        return 1
    fi

    if [[ -n "${ACFS_FSFS_VERSION:-}" ]]; then
        update_is_valid_fsfs_version "$ACFS_FSFS_VERSION" || return 1
        candidates+=("$ACFS_FSFS_VERSION")
    else
        while IFS= read -r candidate; do
            [[ -n "$candidate" ]] || continue
            case " ${candidates[*]} " in
                *" $candidate "*) ;;
                *) candidates+=("$candidate") ;;
            esac
        done < <(
            update_curl \
                -H "Accept: application/vnd.github.v3+json" \
                "https://api.github.com/repos/Dicklesworthstone/frankensearch/releases?per_page=10" 2>/dev/null \
                | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' || true
        )

        candidate="$(update_curl -o /dev/null -w '%{url_effective}' \
            "https://github.com/Dicklesworthstone/frankensearch/releases/latest" 2>/dev/null \
            | sed -E 's|.*/tag/||' || true)"
        if update_is_valid_fsfs_version "$candidate"; then
            case " ${candidates[*]} " in
                *" $candidate "*) ;;
                *) candidates+=("$candidate") ;;
            esac
        fi
    fi

    for fsfs_version in "${candidates[@]}"; do
        update_is_valid_fsfs_version "$fsfs_version" || continue
        fsfs_version_bare="${fsfs_version#v}"
        fsfs_artifact_url="https://github.com/Dicklesworthstone/frankensearch/releases/download/${fsfs_version}/fsfs-lite-${fsfs_version_bare}-${fsfs_target}.tar.xz"
        if fsfs_checksum="$(update_fetch_fsfs_artifact_checksum "${fsfs_artifact_url}.sha256" 2>/dev/null)"; then
            printf '%s\n%s\n%s\n' "$fsfs_version" "$fsfs_artifact_url" "$fsfs_checksum"
            return 0
        fi
        log_to_file "FrankenSearch lite artifact checksum unavailable for ${fsfs_version}"
    done

    return 1
}

# ASB publishes the installed script itself, so its release checksum can prove
# installed bytes directly without a version probe or a local install receipt.
# Keep the adapter restricted to the reviewed installer contract: other tools
# ship archives, source trees, or separately managed service/configuration files.
update_resolve_asb_release_tag() {
    local tag="${ASB_VERSION:-}" release_page=""
    local release_prefix="https://github.com/Dicklesworthstone/agent_settings_backup_script/releases/tag/"
    if [[ -n "$tag" ]]; then
        tag="v${tag#v}"
    else
        release_page="$(update_curl --head --max-redirs 5 \
            -A 'agentic_coding_flywheel_setup-agent (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)' \
            -o /dev/null -w '%{url_effective}' \
            'https://github.com/Dicklesworthstone/agent_settings_backup_script/releases/latest')" || return 1
        [[ "$release_page" == "$release_prefix"* ]] || return 1
        tag="${release_page#"$release_prefix"}"
    fi
    [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)*$ ]] || return 1
    printf '%s\n' "$tag"
}

update_asb_release_checksum() {
    local tag="${1:-}" awk_bin=""
    [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)*$ ]] || return 1
    awk_bin="$(update_system_binary_path awk)" || return 1
    # Match the pinned installer's exact, unique manifest-entry rule. A nearby
    # digest, an ambiguous duplicate, or a missing manifest is never evidence.
    update_curl --max-filesize 1048576 --max-redirs 5 \
        -A 'agentic_coding_flywheel_setup-agent (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)' \
        "https://github.com/Dicklesworthstone/agent_settings_backup_script/releases/download/$tag/asb-checksums.txt" \
        | "$awk_bin" '
            { sub(/\r$/, "") }
            $2 == "asb" || $2 == "*asb" {
                count++
                if (NF != 2 || length($1) != 64 || $1 ~ /[^0-9a-fA-F]/) bad = 1
                digest = tolower($1)
            }
            END { if (count != 1 || bad) exit 1; print digest }
        '
}

update_asb_installed_release_matches() {
    local target_home="${1:-}" expected="${2:-}" python_bin="" bash_bin=""
    [[ "$target_home" == /* && "$target_home" != / ]] || return 1
    [[ "$expected" =~ ^[[:xdigit:]]{64}$ ]] || return 1
    python_bin="$(update_system_binary_path python3)" || return 1
    bash_bin="$(update_system_binary_path bash)" || return 1
    # Inspect target-owned bytes as that account, never as a privileged caller.
    # Isolated Python ignores PYTHONPATH/startup injection; no installed ASB code
    # runs to establish its authenticity. Unusual layouts use the real installer.
    UPDATE_CMD_TIMEOUT=10 update_run_bounded_in_target_context "$python_bin" -I -c '
import hashlib
import os
import shutil
import stat
import subprocess
import sys

def check():
    home, expected, system_bash = sys.argv[1:]
    if home != os.environ.get("HOME") or home != os.path.normpath(home):
        return False
    path = os.path.join(home, ".local", "bin", "asb")
    if shutil.which("asb") != path:
        return False
    parents = []
    parent = None
    try:
        for part, directory in ((home, home), (".local", os.path.join(home, ".local")),
                                ("bin", os.path.dirname(path))):
            fd = os.open(part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
            metadata = os.fstat(fd)
            parents.append((fd, directory, metadata))
            if metadata.st_uid != os.geteuid() or metadata.st_mode & 0o022:
                return False
            parent = fd
        fd = os.open("asb", os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent)
        with os.fdopen(fd, "rb") as installed:
            before = os.fstat(installed.fileno())
            if (not stat.S_ISREG(before.st_mode) or before.st_uid != os.geteuid()
                    or stat.S_IMODE(before.st_mode) != 0o755 or before.st_nlink != 1):
                return False
            digest = hashlib.sha256()
            first_line = installed.readline(4097)
            if first_line.rstrip(b"\n") != b"#!/usr/bin/env bash":
                return False
            digest.update(first_line)
            for chunk in iter(lambda: installed.read(65536), b""):
                digest.update(chunk)
            after = os.fstat(installed.fileno())
            current = os.stat("asb", dir_fd=parent, follow_symlinks=False)
            fields = ("st_dev", "st_ino", "st_mode", "st_uid", "st_gid", "st_size",
                      "st_mtime_ns", "st_ctime_ns", "st_nlink")
            if any(getattr(before, key) != getattr(after, key)
                   or getattr(after, key) != getattr(current, key) for key in fields):
                return False
            if digest.hexdigest() != expected.lower():
                return False
        for _, directory, before in parents:
            current = os.lstat(directory)
            if any(getattr(before, key) != getattr(current, key)
                   for key in ("st_dev", "st_ino", "st_mode", "st_uid", "st_gid")):
                return False
    finally:
        for fd, _, _ in parents:
            os.close(fd)
    # Retain the upstream prerequisite checks even when no publication is
    # needed. A target-owned PATH shim must not run to prove its own identity.
    # Custom Bash installations keep the original verified-installer path.
    bash = shutil.which("bash")
    if (not bash or not os.path.samefile(bash, system_bash)
            or not shutil.which("git") or not shutil.which("perl")):
        return False
    major = subprocess.run([system_bash, "--noprofile", "--norc", "-c", "printf %s \"${BASH_VERSINFO[0]}\""],
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL, timeout=5, check=True,
                           env={"HOME": home, "PATH": "/usr/bin:/bin", "LC_ALL": "C"}).stdout
    return major.isdigit() and int(major) >= 4

try:
    sys.exit(0 if check() else 1)
except (OSError, ValueError, subprocess.SubprocessError):
    sys.exit(1)
' "$target_home" "$expected" "$bash_bin"
}

# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_run_asb_installer() {
    UPDATE_LAST_CURRENT_DETAILS=""
    [[ "${DRY_RUN:-false}" != true ]] || return 0

    if update_tool_hold_details asb; then
        echo "SKIPPED (hold): asb $UPDATE_LAST_HOLD_DETAILS" >&2
        log_to_file "Hold honored for asb: $UPDATE_LAST_HOLD_DETAILS"
        return "$UPDATE_EXIT_HELD"
    fi
    local installer_sha=""
    if update_rollback_state_lookup asb >/dev/null 2>&1 \
        && update_require_security >/dev/null 2>&1; then
        installer_sha="$(get_checksum asb)"
    fi
    if update_tool_rollback_backoff_details asb "$installer_sha"; then
        echo "SKIPPED (rollback backoff): asb -- $UPDATE_LAST_BACKOFF_DETAILS" >&2
        log_to_file "Rollback backoff honored for asb: $UPDATE_LAST_BACKOFF_DETAILS"
        return "$UPDATE_EXIT_ROLLBACK_BACKOFF"
    fi
    update_require_security || return 1
    installer_sha="$(get_checksum asb)"
    if [[ -z "${KNOWN_INSTALLERS[asb]:-}" || ! "$installer_sha" =~ ^[[:xdigit:]]{64}$ ]]; then
        echo "Missing or invalid checksum entry for asb in checksums.yaml" >&2
        return "$UPDATE_EXIT_CHECKSUM"
    fi

    # A changed pin requires review of the new installer's payload contract.
    # Do not optimize alternate destinations, unsafe main, or unknown options.
    if [[ "$installer_sha" != 9069cd335b79bab7047271bbabb2ba018423a3a4fb95916c4ee9d5f11582bd94 \
        || "${KNOWN_INSTALLERS[asb]}" != 'https://raw.githubusercontent.com/Dicklesworthstone/agent_settings_backup_script/main/install.sh' \
        || -n "${DEST:-}${ASB_SYSTEM:-}${ASB_UNSAFE_MAIN:-}${ACFS_VERIFIED_INSTALLER_CACHE:-}" || $# -ne 0 ]]; then
        update_run_verified_installer asb "$@"
        return $?
    fi

    local release_tag="" release_checksum="" target_user="" target_home=""
    if ! release_tag="$(update_resolve_asb_release_tag)"; then
        update_run_verified_installer asb "$@"
        return $?
    fi
    if [[ "${FORCE_MODE:-false}" != true ]]; then
        release_checksum="$(update_asb_release_checksum "$release_tag")" || release_checksum=""
        target_user="$(update_target_user)" || target_user=""
        target_home="$(update_target_home "$target_user" 2>/dev/null)" || target_home=""
        if [[ -n "$release_checksum" ]] \
            && update_asb_installed_release_matches "$target_home" "$release_checksum"; then
            UPDATE_LAST_CURRENT_DETAILS="already $release_tag; installed release checksum verified"
            log_to_file "ASB $UPDATE_LAST_CURRENT_DETAILS"
            return 0
        fi
    fi

    # Keep the actual install tied to the exact release just examined. This
    # explicit assignment also survives sudo's cross-account env filtering.
    update_run_verified_installer_with_env asb "ASB_VERSION=$release_tag" "$@"
}

update_run_fsfs_installer() {
    # Explicit source, artifact, version, and integrity selectors belong to the
    # upstream installer. Do not replace them with ACFS's managed lite archive.
    local fsfs_custom=false fsfs_arg="" fsfs_override="" fsfs_value="" fsfs_env=""
    for fsfs_arg in "$@"; do
        case "$fsfs_arg" in
            --from-source|--artifact-url|--offline|--version|--checksum|--checksum-url)
                fsfs_custom=true
                ;;
        esac
    done
    for fsfs_override in VERSION OWNER REPO ARTIFACT_URL CHECKSUM CHECKSUM_URL; do
        fsfs_value="${!fsfs_override:-}"
        [[ -n "$fsfs_value" ]] || continue
        if [[ "$fsfs_value" == *$'\n'* || "$fsfs_value" == *$'\r'* ]]; then
            echo "FrankenSearch $fsfs_override override must contain a single line" >&2
            return 1
        fi
        fsfs_custom=true
        [[ -z "$fsfs_env" ]] || fsfs_env+=$'\n'
        fsfs_env+="$fsfs_override=$fsfs_value"
    done
    if [[ "$fsfs_custom" == true ]]; then
        if [[ -n "$fsfs_env" ]]; then
            # sudo can discard inherited selectors, including a required
            # checksum. Carry them through the target-account runner explicitly.
            update_run_verified_installer_with_env fsfs "$fsfs_env" "$@"
        else
            update_run_verified_installer fsfs "$@"
        fi
        return $?
    fi

    local -a fsfs_args=("$@")
    local -a fsfs_contract=()
    local fsfs_target=""
    local fsfs_version=""
    local fsfs_artifact_url=""
    local fsfs_checksum=""

    if [[ "$(uname -s 2>/dev/null)" == "Linux" ]]; then
        if ! fsfs_target="$(update_fsfs_linux_target_triple 2>/dev/null)"; then
            log_to_file "FrankenSearch Linux lite artifact unsupported for this architecture"
            echo "FrankenSearch Linux binary artifact unavailable for this architecture; skipping source-build fallback" >&2
            return 1
        fi

        mapfile -t fsfs_contract < <(update_resolve_fsfs_artifact_contract "$fsfs_target")
        fsfs_version="${fsfs_contract[0]:-}"
        fsfs_artifact_url="${fsfs_contract[1]:-}"
        fsfs_checksum="${fsfs_contract[2]:-}"
        if [[ -z "$fsfs_version" || -z "$fsfs_artifact_url" || -z "$fsfs_checksum" ]]; then
            log_to_file "FrankenSearch release artifact contract unavailable; skipping source-build fallback"
            echo "Unable to resolve a FrankenSearch lite artifact with a checksum; skipping source-build fallback" >&2
            return 1
        fi

        fsfs_args+=(
            --lite
            --version "$fsfs_version"
            --artifact-url "$fsfs_artifact_url"
            --checksum "$fsfs_checksum"
        )
        log_to_file "FrankenSearch Linux lite artifact selected: $fsfs_artifact_url"
    fi

    update_run_verified_installer fsfs "${fsfs_args[@]}"
}

# AADC's optional installation uses the reviewed binary release on every run,
# including nightly maintenance. Do not reintroduce the old unpinned Cargo
# route or let ambient installer variables disable artifact verification.
update_run_aadc_installer() {
    update_require_security || return 1
    local target_user="" target_home="" install_dir="" active_binary="" component=""
    local -a aadc_release_args=()
    target_user="$(update_target_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    [[ "$target_home" == /* && "$target_home" != / && -d "$target_home" ]] || return 1
    acfs_aadc_release_args aadc_release_args || return 1

    install_dir="$target_home/.local/bin"
    active_binary="$(update_tool_binary_path aadc 2>/dev/null || true)"
    # Replace a legacy ACFS Cargo installation in place. Moving it to .local
    # would make rollback restore .cargo while a broken new .local binary
    # continued to shadow it. Do not adopt arbitrary PATH or system locations.
    if [[ ! -e "$install_dir/aadc" && ! -L "$install_dir/aadc" \
        && "$active_binary" == "$target_home/.cargo/bin/aadc" ]]; then
        install_dir="$target_home/.cargo/bin"
    fi
    for component in "$target_home" "${install_dir%/bin}" "$install_dir" "$install_dir/aadc"; do
        if [[ -L "$component" ]]; then
            printf 'AADC refuses a symlink in its managed installation path: %s\n' "$component" >&2
            return 1
        fi
    done
    if [[ -e "$install_dir/aadc" && ! -f "$install_dir/aadc" ]]; then
        printf 'AADC installation destination is not a regular file: %s/aadc\n' "$install_dir" >&2
        return 1
    fi
    update_run_verified_installer_with_env aadc \
        "SKIP_CHECKSUM=0"$'\n'"LOCK_FILE=$target_home/.cache/acfs/aadc-install.lock" \
        --dest "$install_dir" --verify "${aadc_release_args[@]}"
}

# Drift-aware SLB preservation (#329): SLB mediates approval for dangerous
# commands, so a nightly update must never silently replace a binary the
# operator has audited or pinned. ACFS records the hash of the binary it last
# installed in a sidecar next to it; an installed binary that does not match that
# recorded hash (including any binary installed before the sidecar existed)
# is treated as operator-owned and preserved with a logged notice unless
# ACFS_FORCE_SLB_UPDATE=1 is set, in which case the previous binary is backed
# up first. A binary that matches the sidecar is exactly what ACFS last wrote
# and is safe to refresh.
update_slb_sidecar_path_for() {
    local slb_path="${1:-}"
    [[ -n "$slb_path" ]] || return 1
    printf '%s/.slb.acfs-sha256\n' "${slb_path%/*}"
}

# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_run_slb_verified_install() {
    local slb_path=""
    local sidecar_file=""
    local current_hash=""
    local recorded_hash=""
    local target_user=""
    local target_home=""
    local install_dir=""
    local installed_path=""
    local installed_hash=""
    local backup_path=""
    local cp_bin=""
    local mkdir_bin=""
    local bash_bin=""
    local chmod_bin=""
    local -a sudo_prefix=()

    slb_path="$(update_binary_path slb 2>/dev/null || true)"
    if [[ -n "$slb_path" ]]; then
        sidecar_file="$(update_slb_sidecar_path_for "$slb_path")"
        current_hash="$(update_sha256_file "$slb_path" 2>/dev/null || true)"
        if [[ -f "$sidecar_file" && ! -L "$sidecar_file" ]]; then
            recorded_hash="$(< "$sidecar_file")"
        fi

        if [[ "${ACFS_FORCE_SLB_UPDATE:-0}" == "1" ]]; then
            echo "SLB: updating existing binary at $slb_path (ACFS_FORCE_SLB_UPDATE=1); previous binary will be saved as slb.acfs-bak" >&2
            log_to_file "SLB: forced verified update over existing binary at $slb_path (ACFS_FORCE_SLB_UPDATE=1)"
        elif [[ "$current_hash" =~ ^[0-9a-fA-F]{64}$ ]] \
            && [[ "$recorded_hash" =~ ^[0-9a-fA-F]{64}$ ]] \
            && [[ "${current_hash,,}" == "${recorded_hash,,}" ]]; then
            # Exactly what ACFS last built, unmodified: safe to refresh.
            log_to_file "SLB: existing binary at $slb_path matches ACFS sidecar hash; refreshing"
        else
            echo "SLB: preserving existing binary at $slb_path (not the binary ACFS last installed; possibly operator-audited). Set ACFS_FORCE_SLB_UPDATE=1 to replace it." >&2
            log_to_file "SLB: preserved existing binary at $slb_path (hash does not match ACFS sidecar; skipping verified update)"
            return 0
        fi
    fi

    target_user="$(update_target_user 2>/dev/null || true)"
    update_validate_target_user "$target_user" || return 1
    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    [[ -n "$target_home" ]] || {
        echo "Unable to resolve target home for verified SLB update" >&2
        return 1
    }

    if [[ -n "$slb_path" ]]; then
        install_dir="${slb_path%/*}"
    else
        install_dir="$(update_preferred_user_bin_dir 2>/dev/null || true)"
        install_dir="$(update_validate_bin_dir_for_home "$install_dir" "$target_home" 2>/dev/null || true)"
    fi
    if [[ -z "$install_dir" || "$install_dir" != /* || "$install_dir" == "/" ]]; then
        echo "Unable to resolve a safe installation directory for SLB" >&2
        return 1
    fi

    installed_path="$install_dir/slb"
    sidecar_file="$(update_slb_sidecar_path_for "$installed_path")"
    if [[ -L "$installed_path" ]]; then
        echo "Refusing to replace symlinked SLB path: $installed_path" >&2
        return 1
    fi
    if [[ -L "$sidecar_file" ]] || { [[ -e "$sidecar_file" ]] && [[ ! -f "$sidecar_file" ]]; }; then
        echo "Refusing unsafe SLB checksum sidecar: $sidecar_file" >&2
        return 1
    fi

    cp_bin="$(update_system_binary_path cp 2>/dev/null || true)"
    mkdir_bin="$(update_system_binary_path mkdir 2>/dev/null || true)"
    bash_bin="$(update_system_binary_path bash 2>/dev/null || true)"
    chmod_bin="$(update_system_binary_path chmod 2>/dev/null || true)"
    if [[ -z "$cp_bin" || -z "$mkdir_bin" || -z "$bash_bin" || -z "$chmod_bin" ]]; then
        echo "Required system tools are unavailable for verified SLB update" >&2
        return 1
    fi

    if ! update_run_in_target_context "" "$mkdir_bin" -p -- "$install_dir"; then
        update_sudo_prefix sudo_prefix || return 1
        "${sudo_prefix[@]}" "$mkdir_bin" -p -- "$install_dir" || return 1
    fi

    if [[ -n "$slb_path" && "${ACFS_FORCE_SLB_UPDATE:-0}" == "1" ]]; then
        backup_path="$slb_path.acfs-bak"
        if [[ -L "$backup_path" ]] || { [[ -e "$backup_path" ]] && [[ ! -f "$backup_path" ]]; }; then
            echo "Refusing unsafe SLB backup path: $backup_path" >&2
            return 1
        fi
        if ! update_run_in_target_context "" "$cp_bin" -f -- "$slb_path" "$backup_path"; then
            update_sudo_prefix sudo_prefix || return 1
            "${sudo_prefix[@]}" "$cp_bin" -f -- "$slb_path" "$backup_path" || return 1
        fi
    fi

    log_to_file "Installing SLB through the checksum-verified upstream installer"
    update_run_verified_installer_with_env slb "INSTALL_DIR=$install_dir" || return $?

    if [[ ! -x "$installed_path" || -L "$installed_path" ]]; then
        echo "Verified SLB installer did not produce a safe executable at $installed_path" >&2
        return 1
    fi
    installed_hash="$(update_sha256_file "$installed_path" 2>/dev/null || true)"
    if [[ ! "$installed_hash" =~ ^[0-9a-fA-F]{64}$ ]]; then
        echo "Unable to hash the installed SLB binary at $installed_path" >&2
        return 1
    fi

    if ! update_run_in_target_context "" "$bash_bin" --noprofile --norc -c '
        set -euo pipefail
        sidecar_file="$1"
        installed_hash="$2"
        if [[ -L "$sidecar_file" ]] || { [[ -e "$sidecar_file" ]] && [[ ! -f "$sidecar_file" ]]; }; then
            exit 73
        fi
        umask 022
        printf "%s\n" "$installed_hash" > "$sidecar_file"
        "$3" 0644 -- "$sidecar_file"
    ' _ "$sidecar_file" "${installed_hash,,}" "$chmod_bin"; then
        update_sudo_prefix sudo_prefix || return 1
        "${sudo_prefix[@]}" "$bash_bin" --noprofile --norc -c '
            set -euo pipefail
            sidecar_file="$1"
            installed_hash="$2"
            if [[ -L "$sidecar_file" ]] || { [[ -e "$sidecar_file" ]] && [[ ! -f "$sidecar_file" ]]; }; then
                exit 73
            fi
            umask 022
            printf "%s\n" "$installed_hash" > "$sidecar_file"
            "$3" 0644 -- "$sidecar_file"
        ' _ "$sidecar_file" "${installed_hash,,}" "$chmod_bin" || return 1
    fi

    recorded_hash="$(< "$sidecar_file")"
    [[ "$recorded_hash" == "${installed_hash,,}" ]] || {
        echo "Failed to record the installed SLB checksum at $sidecar_file" >&2
        return 1
    }
}

# Shared by the two Cargo maintenance paths below, inside the target account.
# Cargo owns its build cache; ACFS only prepares a safe persistent directory.
# Source receipts attest to a previous successful build within this account,
# not to release signatures. Keep them separate from verified-release receipts.
update_cargo_state_program() {
    cat <<'PY'
import hashlib, json, os, re, secrets, stat, subprocess, sys, tempfile

mode, tool, *args = sys.argv[1:]
fds = []
links = []

def safe_directory(name, parent=None, create=False):
    if create:
        try:
            os.mkdir(name, 0o700, dir_fd=parent)
        except FileExistsError:
            pass
    fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
    fds.append(fd)
    info = os.fstat(fd)
    if info.st_uid != os.geteuid() or stat.S_IMODE(info.st_mode) & 0o022:
        raise ValueError("unsafe Cargo state directory owner or mode")
    links.append((parent, name, fd))
    return fd

def recheck_directories():
    for parent, name, fd in links:
        named = os.stat(name, dir_fd=parent, follow_symlinks=False)
        opened = os.fstat(fd)
        if (named.st_dev, named.st_ino) != (opened.st_dev, opened.st_ino):
            raise ValueError("Cargo state directory changed")

def managed_directory(parts, create):
    home = os.environ["HOME"]
    if not os.path.isabs(home) or home == "/":
        raise ValueError("invalid target home")
    fd = safe_directory(home)
    path = home
    for part in (".cache", "acfs", *parts):
        fd = safe_directory(part, fd, create)
        path = os.path.join(path, part)
    recheck_directories()
    return fd, path

def absolute_path(value):
    path = os.path.abspath(value)
    if path == "/" or any(char in path for char in "\r\n\0"):
        raise ValueError("invalid Cargo path")
    return path

def registry_install_root(cargo):
    home = absolute_path(os.environ.get("CARGO_HOME") or os.path.join(os.environ["HOME"], ".cargo"))
    if "CARGO_INSTALL_ROOT" in os.environ:
        return absolute_path(os.environ["CARGO_INSTALL_ROOT"])
    def config_in(directory):
        legacy = os.path.join(directory, "config")
        candidate = legacy if os.path.exists(legacy) else os.path.join(directory, "config.toml")
        return candidate if os.path.exists(candidate) else None

    # cargo install starts discovery at CARGO_HOME, not the invoking project.
    # Nearest .cargo configs win over ancestors, then the global Cargo-home
    # config is the fallback unless that directory was already encountered.
    configs = []
    directory = home
    encountered_home = False
    while True:
        config_dir = os.path.join(directory, ".cargo")
        encountered_home |= os.path.realpath(config_dir) == os.path.realpath(home)
        config = config_in(config_dir)
        if config:
            configs.append(config)
        parent = os.path.dirname(directory)
        if parent == directory:
            break
        directory = parent
    if not encountered_home:
        config = config_in(home)
        if config:
            configs.append(config)
    if not configs:
        return home
    try:
        import tomllib
    except ImportError:
        try:
            import tomli as tomllib
        except ImportError as error:
            raise ValueError("Cargo config needs tomllib/tomli; repair base.system") from error

    loaded = 0
    total_bytes = 0
    includes_supported = False

    def require_includes():
        nonlocal includes_supported
        if includes_supported:
            return
        # Includes became stable in Cargo 1.94. An older Cargo may ignore the
        # key; following it here could verify a different installation.
        with tempfile.TemporaryFile() as output:
            result = subprocess.run([cargo, "--version"], stdin=subprocess.DEVNULL,
                                    stdout=output, stderr=output, check=False,
                                    env=os.environ | {"RUSTUP_AUTO_INSTALL": "0"})
            output.seek(0)
            version = output.read(65536).decode("utf-8")
        match = re.match(r"^cargo ([0-9]+)\.([0-9]+)\.([0-9]+)(-[^ +]+)?(?:[ +]|$)", version.strip())
        release = tuple(map(int, match.groups()[:3])) if match else ()
        if (result.returncode or not match or release < (1, 94, 0)
                or (release == (1, 94, 0) and match.group(4))):
            raise ValueError("Cargo config includes require a verified Cargo 1.94 or newer")
        includes_supported = True

    def load(path, ancestors=(), optional=False):
        nonlocal loaded, total_bytes
        identity = os.path.realpath(path)
        loaded += 1
        if loaded > 128 or len(ancestors) >= 32 or identity in ancestors:
            raise ValueError("Cargo config include limit or cycle")
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
        except FileNotFoundError:
            # Optional applies only to this file. A required descendant of
            # an existing optional parent must still fail the update.
            if optional:
                return None
            raise
        with os.fdopen(fd, "rb") as stream:
            info = os.fstat(stream.fileno())
            if not stat.S_ISREG(info.st_mode) or info.st_size > 1048576:
                raise ValueError("Cargo config must be a regular file of at most 1 MiB")
            raw = stream.read(1048577)
        total_bytes += len(raw)
        if len(raw) > 1048576 or total_bytes > 4194304:
            raise ValueError("Cargo config size limit")
        data = tomllib.loads(raw.decode("utf-8"))
        includes = data.get("include", [])
        if not isinstance(includes, list):
            raise ValueError("Cargo config include must be an array")
        if includes:
            require_includes()
        root = None
        for entry in includes:
            optional_entry = False
            if isinstance(entry, dict):
                optional_entry = entry.get("optional", False)
                if not isinstance(optional_entry, bool) or set(entry) - {"path", "optional"}:
                    raise ValueError("invalid Cargo config include options")
                entry = entry.get("path")
            if not isinstance(entry, str) or not entry.endswith(".toml"):
                raise ValueError("Cargo config include must name a .toml file")
            included = load(absolute_path(os.path.join(os.path.dirname(path), entry)),
                            (*ancestors, identity), optional_entry)
            if included is not None:
                root = included
        install = data.get("install", {})
        if not isinstance(install, dict):
            raise ValueError("Cargo config install must be a table")
        if "root" in install:
            # Preserve origin until precedence has selected the value. A
            # shadowed lower root value need not have the winning value's type.
            root = (install["root"], path)
        return root

    root = None
    for config in configs:
        configured = load(config)
        if root is None:
            root = configured
        # Lower configs still have to parse, even after a root has won.
    if root is None:
        return home
    value, origin = root
    if not isinstance(value, str):
        raise ValueError("Cargo config install.root must be a string")
    # Cargo resolves path-like roots from the defining config's grandparent.
    # Its legacy bare-name behavior instead uses cargo install's cwd (HOME
    # under our target runner); '\\' is not a separator on the target Linux OS.
    if "/" not in value:
        return absolute_path(value)
    return absolute_path(os.path.join(os.path.dirname(os.path.dirname(origin)), value))

def destination(registry=False):
    root = absolute_path(os.environ.get("CARGO_HOME") or os.path.join(os.environ["HOME"], ".cargo"))
    if registry:
        root = registry_install_root(args[0])
    # Bind to the actual configured store, including an operator's symlinked
    # Cargo home. Source receipts additionally require a regular non-symlink file.
    return os.path.join(os.path.realpath(os.path.join(root, "bin")), tool)

def digest(path, installed=True):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        before = os.fstat(fd)
        permissions = stat.S_IMODE(before.st_mode)
        # Cargo hard-links release/<bin> to release/deps/<bin>-<hash> on
        # Linux. Only the installed copy must have no other writable aliases.
        if (not stat.S_ISREG(before.st_mode) or before.st_uid != os.geteuid()
                or (installed and before.st_nlink != 1) or not permissions & 0o100
                or permissions & 0o7022 or (installed and permissions != 0o755)):
            raise ValueError("unsafe source binary owner, type or mode")
        value = hashlib.sha256()
        while True:
            chunk = os.read(fd, 262144)
            if not chunk:
                break
            value.update(chunk)
        after = os.fstat(fd)
        named = os.stat(path, follow_symlinks=False)
        if ((before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns, before.st_ctime_ns)
                != (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns, after.st_ctime_ns)
                or (after.st_dev, after.st_ino) != (named.st_dev, named.st_ino)):
            raise ValueError("source binary changed while hashing")
        return value.hexdigest()
    finally:
        os.close(fd)

try:
    if not re.fullmatch(r"[a-z][a-z0-9_-]{0,63}", tool):
        raise ValueError("invalid Cargo tool name")
    if mode == "target":
        explicit = os.environ.get("CARGO_TARGET_DIR")
        if explicit:
            print(absolute_path(explicit))
        else:
            _, path = managed_directory(("cargo-targets", tool), True)
            print(path)
    elif mode == "destination":
        print(destination())
    elif mode == "registry-destination":
        print(destination(registry=True))
    elif mode == "probe":
        # A short outer timeout bounds this process and its foreground child.
        # File capture prevents a detached child inheriting stdout from keeping
        # a shell command substitution alive after the version command exits.
        with tempfile.TemporaryFile() as output:
            result = subprocess.run([args[0], "--version"], stdin=subprocess.DEVNULL,
                                    stdout=output, stderr=output, check=False)
            output.seek(0)
            version = output.read(65536)
        if result.returncode != 0 or not version.strip():
            raise ValueError("Cargo binary version probe failed or returned no version")
    elif mode in ("digest", "check"):
        value = digest(args[0], installed=(mode == "check"))
        if mode == "digest":
            print(value)
        elif len(args) != 2 or value != args[1]:
            raise ValueError("installed source binary differs from build")
    elif mode in ("match", "write"):
        repo, revision, installed, *expected = args
        if not repo or not re.fullmatch(r"(?:[a-f0-9]{40}|[a-f0-9]{64})", revision):
            raise ValueError("invalid source build identity")
        if installed != destination():
            raise ValueError("source destination changed")
        value = digest(installed)
        if mode == "write" and (len(expected) != 1 or value != expected[0]):
            raise ValueError("installed source binary differs from build")
        receipt = {"schema": 1, "repo": repo, "revision": revision,
                   "binary": tool, "path": installed, "sha256": value, "mode": 0o755}
        parent, _ = managed_directory(("source-builds",), mode == "write")
        name = tool + ".json"
        if mode == "match":
            fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent)
            try:
                info = os.fstat(fd)
                if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid()
                        or info.st_nlink != 1 or stat.S_IMODE(info.st_mode) != 0o600
                        or info.st_size > 65536):
                    raise ValueError("unsafe source receipt")
                with os.fdopen(fd, "r", encoding="utf-8", closefd=False) as stream:
                    if json.load(stream) != receipt:
                        raise ValueError("source receipt does not match")
            finally:
                os.close(fd)
        else:
            temporary = "." + name + "." + secrets.token_hex(12)
            fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                         0o600, dir_fd=parent)
            with os.fdopen(fd, "w", encoding="utf-8") as stream:
                json.dump(receipt, stream, sort_keys=True)
                stream.write("\n")
                stream.flush()
                os.fsync(stream.fileno())
            recheck_directories()
            os.replace(temporary, name, src_dir_fd=parent, dst_dir_fd=parent)
        recheck_directories()
    else:
        raise ValueError("invalid Cargo state operation")
except (OSError, ValueError, KeyError, TypeError) as error:
    if mode != "match":
        print("Cargo maintenance state: " + str(error), file=sys.stderr)
    sys.exit(1)
finally:
    for fd in reversed(fds):
        os.close(fd)
PY
}

# Resolve in the same account and environment that will run cargo install.
# Do not let a healthy default or PATH copy authorize a configured-root no-op.
update_cargo_registry_destination() {
    local binary_name="${1:-}" cargo_bin="${2:-}" python_bin="" timeout_bin="" state_program=""
    # Binary discovery must still work after Cargo itself has been removed.
    # Only config includes need its version; actual installs require it above.
    [[ -n "$cargo_bin" ]] || cargo_bin="$(update_rust_binary_path cargo 2>/dev/null || true)"
    python_bin="$(update_system_binary_path python3)" || return 1
    timeout_bin="$(update_system_binary_path timeout)" || return 1
    state_program="$(update_cargo_state_program)" || return 1
    update_run_rust_in_target_context "$timeout_bin" --kill-after=5s 20 \
        "$python_bin" -I -c "$state_program" registry-destination "$binary_name" "$cargo_bin"
}

# Native Cargo already skips an installed registry release with matching build
# options. --force defeats that check and recompiles it on every nightly (#531).
# Retain --locked and repairs; only force an unchanged release when requested
# or its installed executable fails verification. Keep artifacts across retries.
# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_run_cargo_registry_install() {
    local crate="${1:-}" binary_name="${2:-}" cargo_bin="${3:-}"
    case "$crate:$binary_name" in
        ast-grep:ast-grep|lsd:lsd|du-dust:dust|tealdeer:tldr) ;;
        *) return 1 ;;
    esac
    [[ -n "$cargo_bin" ]] || return 1
    if update_tool_hold_details "$crate"; then
        echo "SKIPPED (hold): $crate $UPDATE_LAST_HOLD_DETAILS" >&2
        return "$UPDATE_EXIT_HELD"
    fi
    local bash_bin="" python_bin="" timeout_bin="" state_program=""
    bash_bin="$(update_system_binary_path bash)" || return 1
    python_bin="$(update_system_binary_path python3)" || return 1
    timeout_bin="$(update_system_binary_path timeout)" || return 1
    state_program="$(update_cargo_state_program)" || return 1
    update_run_rust_in_target_context "$bash_bin" --noprofile --norc -c '
        set -euo pipefail
        crate="$1" cargo_bin="$2" python_bin="$3" timeout_bin="$4"
        state_program="$5" force_mode="$6" binary_name="$7" smoke_timeout="$8"
        cargo_state() {
            local deadline=20
            if [[ "$1" == probe ]]; then deadline="$smoke_timeout"; fi
            "$timeout_bin" --kill-after=5s "$deadline" "$python_bin" -I -c "$state_program" "$@"
        }
        installed="$(cargo_state registry-destination "$binary_name" "$cargo_bin")"
        if [[ "$force_mode" != true && ( -e "$installed" || -L "$installed" ) ]] \
            && ! cargo_state probe "$binary_name" "$installed"; then
            force_mode=true
            printf "Repairing %s: installed executable failed its version check\n" "$binary_name" >&2
        fi
        target_dir="$(cargo_state target "$crate")"
        install_args=(install "$crate" --locked --target-dir "$target_dir")
        if [[ "$force_mode" == true ]]; then install_args+=(--force); fi
        "$cargo_bin" "${install_args[@]}"
        if [[ "$(cargo_state registry-destination "$binary_name" "$cargo_bin")" != "$installed" ]]; then
            printf "Cargo installation destination changed during update; refusing to report success\n" >&2
            exit 1
        fi
        cargo_state probe "$binary_name" "$installed"
    ' _ "$crate" "$cargo_bin" "$python_bin" "$timeout_bin" "$state_program" "${FORCE_MODE:-false}" \
        "$binary_name" "${UPDATE_SMOKE_TIMEOUT:-20}"
}

# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_run_cargo_git_source_install() {
    local repo_url="${1:-}"
    local binary_name="${2:-}"

    if [[ -z "$repo_url" || -z "$binary_name" ]]; then
        echo "update_run_cargo_git_source_install requires repo URL and binary name" >&2
        return 1
    fi

    # Per-tool version hold (issue #357): this source-build path bypasses the
    # verified-installer wrapper, so honor the hold here, before any clone or
    # cargo build. Without it a held rust_proxy was still rebuilt from source
    # (20+ minutes per host) on every run.
    if update_tool_hold_details "$binary_name"; then
        echo "SKIPPED (hold): $binary_name $UPDATE_LAST_HOLD_DETAILS" >&2
        log_to_file "Hold honored for $binary_name: $UPDATE_LAST_HOLD_DETAILS"
        return "$UPDATE_EXIT_HELD"
    fi

    local cargo_bin="" bash_bin="" python_bin="" timeout_bin="" state_program=""
    if ! cargo_bin="$(update_rust_binary_path cargo)" \
        || ! bash_bin="$(update_system_binary_path bash)" \
        || ! python_bin="$(update_system_binary_path python3)" \
        || ! timeout_bin="$(update_system_binary_path timeout)"; then
        printf 'Cannot build %s: target Cargo, Bash, Python and timeout are required.\n' "$binary_name" >&2
        return 1
    fi
    state_program="$(update_cargo_state_program)" || return 1

    local build_cmd
    build_cmd="$(cat <<'EOF'
set -euo pipefail
repo_url="$1" binary_name="$2" cargo_bin="$3"
python_bin="$4" timeout_bin="$5" state_program="$6" force_mode="$7" smoke_timeout="$8"
cargo_state() {
    local deadline=20
    if [[ "$1" == probe ]]; then deadline="$smoke_timeout"; fi
    "$timeout_bin" --kill-after=5s "$deadline" "$python_bin" -I -c "$state_program" "$@"
}
healthy_source_binary() {
    cargo_state probe "$binary_name" "$installed"
}
installed="$(cargo_state destination "$binary_name")"
# A raw legacy .commit stamp does not bind the repository, destination, or
# installed bytes. Only a previous successful build receipt permits this skip.
if [[ "$force_mode" != true && "${ACFS_SOURCE_REBUILD:-0}" != 1 ]]; then
    acfs_upstream="$("$timeout_bin" --kill-after=5s "$smoke_timeout" git ls-remote "$repo_url" HEAD 2>/dev/null |
        awk 'NR == 1 { print $1 }')" || acfs_upstream=""
    if [[ -n "$acfs_upstream" ]] \
        && cargo_state match "$binary_name" "$repo_url" "$acfs_upstream" "$installed" \
        && healthy_source_binary \
        && cargo_state match "$binary_name" "$repo_url" "$acfs_upstream" "$installed"; then
        echo "$binary_name already built from upstream ${acfs_upstream:0:12}; skipping source rebuild"
        exit 0
    fi
fi
target_dir="$(cargo_state target "$binary_name")"
make_acfs_cargo_tmp_dir() {
    local candidate=""
    local tmp_dir=""
    local tmpdir_value="${TMPDIR:-}"
    local non_default_tmpdir=""
    local -a candidates=()

    if [[ -n "$tmpdir_value" && "${tmpdir_value%/}" != "/tmp" ]]; then
        non_default_tmpdir="${tmpdir_value%/}"
    fi

    [[ -n "${ACFS_UPDATE_TMPDIR:-}" ]] && candidates+=("${ACFS_UPDATE_TMPDIR%/}")
    [[ -n "$non_default_tmpdir" ]] && candidates+=("$non_default_tmpdir")
    candidates+=("/data/tmp" "$HOME/.cache/acfs/tmp")
    [[ -n "$tmpdir_value" ]] && candidates+=("${tmpdir_value%/}")
    candidates+=("/tmp")

    for candidate in "${candidates[@]}"; do
        [[ -n "$candidate" ]] || continue
        [[ "$candidate" != "/" ]] || continue
        # Do not seed a group-writable ~/.cache/acfs before release staging.
        # This changes creation only; existing shared directories stay intact.
        (umask 077; mkdir -p "$candidate") 2>/dev/null || continue
        [[ -d "$candidate" && -w "$candidate" ]] || continue
        tmp_dir="$(mktemp -d "$candidate/acfs_cargo_build.XXXXXX" 2>/dev/null)" || continue
        printf '%s\n' "$tmp_dir"
        return 0
    done

    return 1
}
ACFS_TMP_DIR="$(make_acfs_cargo_tmp_dir)" || {
    echo "No writable temporary directory available for cargo source build" >&2
    exit 1
}
trap '[ -n "$ACFS_TMP_DIR" ] && rm -rf "$ACFS_TMP_DIR"' EXIT
git clone --depth 1 "$repo_url" "$ACFS_TMP_DIR/src"
cd "$ACFS_TMP_DIR/src"
acfs_built_revision="$(git rev-parse HEAD)"
# A throwaway clone outside rch's canonical project root can never be offloaded:
# rch rejects it ("Project path normalization failed ... outside canonical root")
# and, where the shim requires remote, refuses local fallback too (exit 103).
# RCH_ENABLED=0 is rch's own disable switch, scoped to this one-off tool build.
RCH_ENABLED=0 "$cargo_bin" build --release --target-dir "$target_dir"
built_hash="$(cargo_state digest "$binary_name" "$target_dir/release/$binary_name")"
mkdir -p "${installed%/*}"
# Keep the old executable available while copying and testing the candidate.
# Staging beside the destination makes publication and rollback atomic renames.
stage="$(mktemp -d -- "${installed%/*}/.acfs-source-${binary_name}.XXXXXXXX")"
candidate="$stage/$binary_name"
previous="$stage/.previous"
candidate_fd=""
published=false
committed=false
finish_source_update() {
    local status=$?
    trap - EXIT HUP INT TERM
    if [[ "$committed" != true && -n "$candidate_fd" && ! -L "$installed" && "$installed" -ef "/proc/self/fd/$candidate_fd" ]]; then
        if [[ -e "$previous" || -L "$previous" ]]; then
            if ! mv -fT -- "$previous" "$installed"; then
                printf 'Rollback failed for %s. Previous executable retained at %s\n' "$installed" "$previous" >&2
                exit 1
            fi
        else
            command -p rm -f -- "$installed" || exit 1
        fi
    elif [[ "$published" == true && "$committed" != true && ( -e "$previous" || -L "$previous" ) ]]; then
        # The failed candidate may have removed or replaced itself. Restore
        # only into an empty slot, never overwrite another process's binary.
        if ! ln -PT -- "$previous" "$installed"; then
            printf 'Binary path changed during verification. Previous executable retained at %s\n' "$previous" >&2
            exit 1
        fi
    fi
    command -p rm -f -- "$candidate" "$previous"
    rmdir -- "$stage"
    rm -rf "$ACFS_TMP_DIR"
    exit "$status"
}
trap finish_source_update EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
install -m 0755 "$target_dir/release/$binary_name" "$candidate"
cargo_state check "$binary_name" "$candidate" "$built_hash"
cargo_state probe "$binary_name" "$candidate"
cargo_state check "$binary_name" "$candidate" "$built_hash"
if [[ -e "$installed" || -L "$installed" ]]; then
    [[ -f "$installed" || -L "$installed" ]] || { echo "Invalid binary destination: $installed" >&2; exit 1; }
    ln -P -- "$installed" "$previous"
fi
exec {candidate_fd}<"$candidate"
mv -fT -- "$candidate" "$installed"
published=true
healthy_source_binary || { echo "$binary_name failed its installed version check" >&2; exit 1; }
# write rehashes the installed bytes after the probe and binds the receipt to
# the revision actually cloned. A failed probe or receipt rolls back on exit.
cargo_state write "$binary_name" "$repo_url" "$acfs_built_revision" "$installed" "$built_hash"
committed=true
EOF
)"
    # Source utilities share runtime maintenance's account isolation and
    # deadline. In particular, a custom CARGO_HOME belongs only to its caller;
    # a privileged updater must not build into its own stores for another user.
    update_run_rust_in_target_context "$bash_bin" --noprofile --norc -c "$build_cmd" \
        _ "$repo_url" "$binary_name" "$cargo_bin" "$python_bin" "$timeout_bin" \
        "$state_program" "${FORCE_MODE:-false}" "${UPDATE_SMOKE_TIMEOUT:-20}"
}

# ============================================================
# Per-Tool Version Holds & Post-Install Verification (issue #357)
# ============================================================
# Real incident: the nightly installed br 0.5.2 which could not
# read existing beads databases; recovery required a manual
# fleet-wide downgrade re-applied every morning. Two defenses:
#   1. Holds (~/.acfs/holds.yaml via scripts/lib/holds.sh): a
#      held tool is skipped with owner/reason/expiry named in
#      the log, the summary, and acfs doctor.
#   2. Post-install verification + rollback: before an install
#      the current binary is retained at <binary>.prev; after
#      the install a smoke check runs and on failure the
#      previous binary is restored atomically. The failure is
#      recorded with a backoff count so the nightly does not
#      retry-loop the same broken release every night.
# ============================================================

UPDATE_HOLDS_READY=false

update_require_holds() {
    if [[ "$UPDATE_HOLDS_READY" == "true" ]]; then
        return 0
    fi
    if type -t acfs_holds_active_details &>/dev/null; then
        UPDATE_HOLDS_READY=true
        return 0
    fi

    local candidate=""
    local runtime_acfs_home=""
    runtime_acfs_home="$(update_runtime_acfs_home 2>/dev/null || true)"
    local -a holds_candidates=()
    if [[ -n "$_ACFS_BOOTSTRAP_ROOT" ]]; then
        holds_candidates=("$_ACFS_BOOTSTRAP_ROOT/scripts/lib/holds.sh")
    else
        [[ -n "$SCRIPT_DIR" ]] && holds_candidates+=("$SCRIPT_DIR/holds.sh")
        [[ -n "$runtime_acfs_home" ]] && holds_candidates+=("$runtime_acfs_home/scripts/lib/holds.sh")
        if [[ -n "${ACFS_REPO_ROOT:-}" ]]; then
            holds_candidates+=("${ACFS_REPO_ROOT}/scripts/lib/holds.sh")
        fi
    fi

    for candidate in "${holds_candidates[@]}"; do
        if [[ -n "$candidate" && -f "$candidate" ]]; then
            # shellcheck source=/dev/null
            if source "$candidate" 2>/dev/null && type -t acfs_holds_active_details &>/dev/null; then
                UPDATE_HOLDS_READY=true
                return 0
            fi
        fi
    done

    # Missing holds.sh (older deployed tree) degrades to "no holds", never to
    # a failed update.
    return 1
}

# Set UPDATE_LAST_HOLD_DETAILS and return 0 when an ACTIVE hold covers the
# tool. An expired hold warns once here and returns 1 (update proceeds).
update_tool_hold_details() {
    local tool="${1:-}"
    UPDATE_LAST_HOLD_DETAILS=""
    UPDATE_LAST_HOLD_TOOL=""
    [[ -n "$tool" ]] || return 1
    update_require_holds || return 1

    local details=""
    local hold_rc=0
    details="$(acfs_holds_active_details "$tool" 2>/dev/null)" || hold_rc=$?
    case "$hold_rc" in
        0)
            UPDATE_LAST_HOLD_DETAILS="$details"
            UPDATE_LAST_HOLD_TOOL="$tool"
            return 0
            ;;
        2)
            log_item "warn" "$tool hold expired" "$details -- hold ignored, updating normally (acfs unhold $tool to clean up)"
            return 1
            ;;
        *)
            return 1
            ;;
    esac
}

# Record a held tool exactly once per run for the summary.
update_note_held_tool() {
    local tool="${1:-}"
    [[ -n "$tool" ]] || return 0
    local seen=""
    for seen in "${UPDATE_HELD_TOOLS[@]}"; do
        [[ "$seen" == "$tool" ]] && return 0
    done
    UPDATE_HELD_TOOLS+=("$tool")
    ((HELD_COUNT += 1))
    return 0
}

# Native and package-manager updates do not pass through the verified
# installer wrapper. Apply the same policy before probing or replacing their
# tools, including --force and previews, and account for skips in this shell.
update_skip_held_tool() {
    local tool="$1" description="${2:-$1}"
    update_tool_hold_details "$tool" || return 1
    log_item "skip" "$description" "HELD: $UPDATE_LAST_HOLD_DETAILS"
    update_note_held_tool "$tool"
    return 0
}

# ============================================================
# minisign prerequisite (issue #375)
# ============================================================
# The mcp_agent_mail (>= 0.3.31) and caam (>= 0.1.18) installers verify
# release signatures with minisign and fail closed without it. Fresh installs
# provision it in the base phase; hosts installed before that get it here,
# before any installer that needs it runs, so the nightly never fails on a
# silent missing prerequisite.
# ============================================================

UPDATE_MINISIGN_STATUS=""   # "" (unchecked), present, installed, or missing

update_minisign_install_hint() {
    if ! command -v apt-get &>/dev/null && command -v pacman &>/dev/null; then
        printf '%s' "sudo pacman -S --needed minisign"
    else
        printf '%s' "sudo apt-get -o DPkg::Lock::Timeout=600 install -y minisign"
    fi
}

# Failure text for a tool whose installer cannot verify releases without minisign.
update_minisign_missing_details() {
    if update_minisign_lacks_ubuntu_package; then
        printf '%s' "minisign is required to verify release signatures but is not installed, and Ubuntu 22.04 has no package for it; re-run acfs update, which installs Ubuntu 24.04's"
        return 0
    fi
    printf '%s' "minisign is required to verify release signatures but is not installed; run '$(update_minisign_install_hint)' and re-run acfs update"
}

# True on Ubuntu 22.04, the one supported release without a minisign package.
update_minisign_lacks_ubuntu_package() (
    ID="" VERSION_ID=""
    # shellcheck source=/dev/null
    . /etc/os-release 2>/dev/null || return 1
    [[ "$ID:$VERSION_ID" == ubuntu:22.04 ]]
)

# minisign is a system package (/usr/bin), but honor a user-local copy too.
update_minisign_present() {
    update_system_binary_path minisign >/dev/null 2>&1 || update_binary_exists minisign
}

# Ensure minisign is available, installing it through the system package
# manager when we can. Returns 0 when present (or freshly installed), 1 when
# it is missing and could not be installed. Result is cached per run.
update_ensure_minisign() {
    case "$UPDATE_MINISIGN_STATUS" in
        present|installed) return 0 ;;
        missing) return 1 ;;
    esac

    if update_minisign_present; then
        UPDATE_MINISIGN_STATUS="present"
        return 0
    fi

    update_load_module_selection || return 1
    if [[ "$UPDATE_APT" != true ]] || ! update_module_is_selected base.system; then
        log_to_file "minisign missing; automatic package installation is outside this update's system-package scope"
        UPDATE_MINISIGN_STATUS="missing"
        return 1
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "minisign" "dry-run: would install (required by the MCP Agent Mail and CAAM installers)"
        UPDATE_MINISIGN_STATUS="missing"
        return 1
    fi

    local -a sudo_cmd=()
    if ! update_sudo_prefix sudo_cmd; then
        log_to_file "minisign missing and sudo unavailable; cannot install it"
        UPDATE_MINISIGN_STATUS="missing"
        return 1
    fi

    if update_minisign_lacks_ubuntu_package; then
        run_cmd "Installing minisign (release signature verification)" \
            update_apt_module_call repair cli.modern.minisign || true
    elif command -v apt-get &>/dev/null; then
        run_cmd_sudo_with_retry_status "Installing minisign (release signature verification)" \
            env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 \
            apt-get -o DPkg::Lock::Timeout=600 install -y minisign || true
    elif command -v pacman &>/dev/null; then
        run_cmd_sudo_with_retry_status "Installing minisign (release signature verification)" \
            pacman -S --needed --noconfirm minisign || true
    else
        log_to_file "minisign missing and no supported package manager found"
    fi

    if update_minisign_present; then
        UPDATE_MINISIGN_STATUS="installed"
        return 0
    fi
    UPDATE_MINISIGN_STATUS="missing"
    return 1
}

# Installer key -> binary name, for the few tools where they differ. An empty
# result means "no single binary to snapshot/verify" and the rollback layer
# steps aside for that tool.
update_tool_rollback_binary_name() {
    local tool="${1:-}"
    case "$tool" in
        nvm) printf '%s\n' "" ;;                     # shell function, not a binary
        rust) printf '%s\n' "" ;;                    # toolchain tree; runtime repair verifies nightly cargo/rustc
        ohmyzsh) printf '%s\n' "" ;;                 # shell tree; repair verifies the startup payload
        pcr) printf '%s\n' "claude-post-compact-reminder" ;;
        brenner_bot) printf '%s\n' "brenner" ;;
        antigravity) printf '%s\n' "agy" ;;
        mcp_agent_mail) printf '%s\n' "am" ;;
        srps) printf '%s\n' "sysmoni" ;;             # installer publishes sysmoni + srps-* helpers, no `srps`
        tru) printf '%s\n' "toon" ;;                 # checksum key is the toon_rust package; the binary is toon
        *) printf '%s\n' "$tool" ;;
    esac
}

# Per-tool smoke probe (issue #378): the argument that proves a fresh binary
# starts, for tools whose CLI rejects the default `--version`. Every probe here
# must be headless-safe (no TTY, no display, no optional runtime dependency):
# the probe answers "does this binary run?", not "is this host fully set up?".
# Tools without an entry go through the fallback chain in
# update_tool_smoke_check (`--version`, `--help`, `version`).
update_tool_smoke_probe() {
    local tool="${1:-}"
    case "$tool" in
        fsfs) printf '%s\n' "version" ;;    # subcommand-only CLI; `--version` is "unknown flag"
        mdwb) printf '%s\n' "--help" ;;     # Click CLI without a --version option
        pfr)  printf '%s\n' "--help" ;;     # `--doctor` is a health report: fails without Ghostty
        *)    printf '%s\n' "" ;;
    esac
}

# Exit statuses that prove the binary itself is broken, independent of which
# probe argument it was given: timeout(1) expiry (124), cannot execute or
# target-context setup failure (126),
# missing interpreter/loader (127), or death by signal (128+N).
update_smoke_exit_status_is_fatal() {
    local status="${1:-0}"
    [[ "$status" =~ ^[0-9]+$ ]] || return 1
    ((status == 124 || status == 126 || status == 127 || status > 128))
}

# Does the probe output look like a CLI argument-parsing rejection? Every
# mainstream parser prints a usage line or an "unknown/unexpected/no such
# option" message on an unsupported flag; a binary that got that far
# demonstrably executed. Case-insensitive so `Usage:` and `usage:` both count.
update_smoke_output_indicates_probe_rejected() {
    local output="${1:-}"
    local lowered=""
    # LC_ALL=C: probe output may contain bytes that a UTF-8 tr rejects, and
    # that must not abort the updater under errexit.
    lowered="$(printf '%s' "$output" | LC_ALL=C tr '[:upper:]' '[:lower:]' 2>/dev/null || true)"
    case "$lowered" in
        *"usage:"*|*"usage :"*|*"unknown flag"*|*"unknown option"*|*"unknown command"*|\
        *"unknown argument"*|*"unknown subcommand"*|*"unexpected argument"*|\
        *"unrecognized argument"*|*"unrecognized option"*|*"unrecognised option"*|\
        *"no such option"*|*"no such command"*|*"invalid option"*|*"invalid flag"*|\
        *"illegal option"*|*"not a valid"*|*"try '"*"--help'"*|*"try \`"*"--help'"*)
            return 0 ;;
    esac
    return 1
}

# Run one probe with a bounded wall clock, stdin detached (a TUI must never
# block verification on a terminal). Prints the probe's combined output and
# returns its exit status; 124 when the timeout expired, or 126 when the
# target context could not start the probe.
_update_capture_smoke_target() {
    local end_marker="$1" status=0
    shift
    update_run_in_target_context "" "$@" </dev/null || status=$?
    # Preserve native trailing newlines through update_capture_command's
    # string capture. A background writer cannot hold its regular file open
    # in a way that delays this command's return.
    printf '%s' "$end_marker"
    return "$status"
}

update_run_smoke_probe() {
    local binary="${1:-}"
    shift
    local timeout_bin="" sh_bin="" output="" status=0
    sh_bin="$(update_system_binary_path sh 2>/dev/null || true)"
    if [[ -z "$sh_bin" ]]; then
        printf 'Cannot start target-account smoke probe (sh unavailable)\n' >&2
        return 126
    fi

    # A transport or timeout setup error can also print "usage". Only classify
    # native CLI output after this trusted payload, inside the target account
    # and the timeout, reaches the exec boundary. Keep the receipt out of the
    # returned output and preserve the native status and trailing newlines.
    local receipt="ACFS_SMOKE_STARTED_${BASHPID}_${RANDOM}_${RANDOM}"
    local start_marker=$'\n'"$receipt"$'\n'
    local end_marker="${receipt}:done"
    local -a command_argv=("$sh_bin" -c 'printf "\n%s\n" "$1"; shift; exec "$@"' \
        acfs-smoke "$receipt" "$binary" "$@")
    timeout_bin="$(update_system_binary_path timeout)" || {
        printf 'Cannot enforce target-account smoke probe deadline: GNU timeout unavailable.\n' >&2
        return 126
    }
    command_argv=("$timeout_bin" --kill-after=5s "${UPDATE_SMOKE_TIMEOUT:-20}" "${command_argv[@]}")
    # A pipe capture waits for every inherited writer, even after timeout has
    # returned because the foreground probe finished. Use the updater's file
    # capture so a probe's background helper cannot stall the update forever.
    local UPDATE_LAST_COMMAND_OUTPUT=""
    update_capture_command _update_capture_smoke_target "$end_marker" "${command_argv[@]}" || status=$?
    output="${UPDATE_LAST_COMMAND_OUTPUT/"$end_marker"/}"
    if [[ "$output" != *"$start_marker"* ]]; then
        printf '%s' "$output"
        printf '\nTarget-account smoke probe did not reach execution\n' >&2
        return 126
    fi
    printf '%s' "${output/"$start_marker"/}"
    return "$status"
}

# Smoke-check an installed binary. Generous 20s ceiling per probe: a healthy
# binary that does startup work (Supabase CLI takes ~5s) must not be
# misreported as broken by a tight verification timeout.
#
# Verdict is left in UPDATE_LAST_SMOKE_VERDICT (issue #378):
#   healthy      -- a probe exited 0; the binary runs.
#   unsupported  -- every probe was rejected as an unknown argument (usage
#                   error), but the binary executed and returned. This is a
#                   gap in the probe table, not a broken install, and MUST NOT
#                   trigger a rollback or backoff.
#   broken       -- a probe timed out, could not execute, died by signal, or
#                   failed without a usage-style rejection (crash, missing
#                   runtime, traceback).
# Return status: 0 for healthy, 1 otherwise (callers branch on the verdict).
update_tool_smoke_check() {
    local tool="${1:-}"
    local binary="${2:-}"
    UPDATE_LAST_SMOKE_VERDICT="broken"
    UPDATE_LAST_SMOKE_DETAIL=""
    UPDATE_LAST_SMOKE_VERSION=""
    if [[ "$tool" == opencode ]]; then
        # Enforce the native updater's version contract before discarding
        # recovery state. A blank response or working help page is insufficient.
        if update_verify_native_command "$binary"; then
            UPDATE_LAST_SMOKE_VERDICT="healthy"
            return 0
        fi
        UPDATE_LAST_SMOKE_DETAIL="OpenCode version verification failed at '$binary'"
        return 1
    fi
    if [[ "$tool" == rch ]]; then
        # RCH has a shared, explicit version contract. Do not accept a working
        # help page in place of a failed version probe, or inspect a private
        # target-account destination with the controller's file permissions.
        update_rch_binary_smoke_check rch "$binary"
        return $?
    fi
    if [[ -z "$binary" || ! -x "$binary" ]]; then
        UPDATE_LAST_SMOKE_DETAIL="binary missing or not executable"
        return 1
    fi

    # Explicit per-tool probe first, then the generic chain, each tried once.
    local -a probes=()
    local declared_probe=""
    declared_probe="$(update_tool_smoke_probe "$tool")"
    [[ -n "$declared_probe" ]] && probes+=("$declared_probe")
    # `--help` before the bare `version` word: a flag no parser treats as a
    # positional argument is safer than a word some CLIs would act on.
    local fallback=""
    for fallback in "--version" "--help" "version"; do
        [[ "$fallback" == "$declared_probe" ]] || probes+=("$fallback")
    done

    local probe="" output="" status=0
    local all_rejected=true
    local -a attempts=()
    for probe in "${probes[@]}"; do
        # `if` form: a plain `output=$(...)` would trip errexit on a failing
        # probe before the status could be classified.
        if output="$(update_run_smoke_probe "$binary" "$probe")"; then
            status=0
        else
            status=$?
        fi
        output="${output:0:4096}"
        if ((status == 0)); then
            UPDATE_LAST_SMOKE_VERDICT="healthy"
            UPDATE_LAST_SMOKE_DETAIL="'$binary $probe' exited 0"
            return 0
        fi
        attempts+=("'$probe' exit $status")
        if update_smoke_exit_status_is_fatal "$status"; then
            UPDATE_LAST_SMOKE_VERDICT="broken"
            UPDATE_LAST_SMOKE_DETAIL="'$binary $probe' exit $status (timeout, target context unavailable, not executable, or killed by signal)"
            return 1
        fi
        update_smoke_output_indicates_probe_rejected "$output" || all_rejected=false
    done

    local attempts_summary=""
    attempts_summary="$(printf '%s; ' "${attempts[@]}")"
    attempts_summary="${attempts_summary%; }"
    if [[ "$all_rejected" == "true" ]]; then
        UPDATE_LAST_SMOKE_VERDICT="unsupported"
        UPDATE_LAST_SMOKE_DETAIL="'$binary' executed but rejected every probe as an unknown argument (${attempts_summary}); add a probe for '$tool' to update_tool_smoke_probe"
    else
        UPDATE_LAST_SMOKE_VERDICT="broken"
        UPDATE_LAST_SMOKE_DETAIL="'$binary' failed every probe without a usage-style rejection (${attempts_summary})"
    fi
    return 1
}

# State file recording post-install verification failures per tool, so the
# nightly backs off instead of retry-looping a broken release. Plain text,
# one `tool count last_failure_epoch [installer_sha256 [release_tag]]` line
# per tool: the pinned installer that failed and the upstream release that was
# latest at the time (`-` for an unknown sha before a tag; both absent in
# lines written before they were tracked).
update_rollback_state_file() {
    local state_home="" runtime_home="" target_user="" current_user=""
    target_user="$(update_target_user)" || return 1
    current_user="$(update_current_user)" || return 1
    if [[ "$current_user" != "$target_user" ]]; then
        # A controller's XDG path belongs to that controller, not the account
        # whose failed installation needs to remain backed off on its next run.
        runtime_home="$(update_target_home "$target_user")" || return 1
        [[ "$runtime_home" == /* && "$runtime_home" != / ]] || return 1
        state_home="$runtime_home/.local/state"
    elif [[ -n "${XDG_STATE_HOME:-}" ]]; then
        # The target runner enters HOME. Resolve a caller-owned relative path
        # before that transition so ordinary updates keep their existing store.
        state_home="$(update_maintenance_absolute_path "$XDG_STATE_HOME")" || return 1
    else
        runtime_home="$(update_existing_home "${HOME:-}")" || return 1
        state_home="$runtime_home/.local/state"
    fi
    printf '%s\n' "$state_home/acfs/update-rollback.state"
}

update_rollback_state_lookup() {
    local tool="${1:-}"
    local state_file="" bash_bin="" awk_bin=""
    state_file="$(update_rollback_state_file)" || return 1
    bash_bin="$(update_system_binary_path bash)" || return 1
    awk_bin="$(update_system_binary_path awk)" || return 1
    # The controller may not be able to traverse the target's private home.
    # Read with the same account that writes the receipt, without startup code.
    update_run_in_target_context "" "$bash_bin" --noprofile --norc -p -c '
        state_file="$1" tool="$2" awk_bin="$3"
        [[ -f "$state_file" && -r "$state_file" && ! -L "$state_file" ]] || exit 1
        "$awk_bin" -v tool="$tool" '\''$1 == tool { print $2, $3, $4, $5; found = 1 } END { exit found ? 0 : 1 }'\'' "$state_file"
    ' acfs-rollback-read "$state_file" "$tool" "$awk_bin"
}

# Latest release tag of the GitHub repo a tool's pinned installer lives in
# (raw.githubusercontent.com/OWNER/REPO/...), read from the releases/latest
# redirect: no API token, no rate limit. Fails for any other installer, a repo
# without a release, and network errors.
update_tool_latest_release_tag() {
    local tool="${1:-}" url="" effective=""
    declare -p KNOWN_INSTALLERS >/dev/null 2>&1 || return 1
    url="${KNOWN_INSTALLERS[$tool]:-}"
    [[ "$url" =~ ^https://raw\.githubusercontent\.com/([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)/ ]] || return 1
    effective="$(update_curl --connect-timeout 5 --max-time 15 -o /dev/null -w '%{url_effective}' \
        "https://github.com/${BASH_REMATCH[1]}/releases/latest" 2>/dev/null)" || return 1
    [[ "$effective" =~ ^https://github\.com/[^/]+/[^/]+/releases/tag/([A-Za-z0-9._+-]{1,64})$ ]] || return 1
    printf '%s\n' "${BASH_REMATCH[1]}"
}

# Resolve the installer's directory and optional-worker policy inside its
# actual account/transport. In particular, sudo can drop ambient selectors,
# while explicit inline assignments must survive the handoff. Return only
# bounded data; never source installer output or execute shell startup files.
update_rch_installer_context() {
    local -n _rch_context_result="$1"
    local installer_env="${2:-}" env_bin="" bash_bin="" assignment="" output=""
    local -a env_args=() fields=()
    _rch_context_result=()
    env_bin="$(update_system_binary_path env)" || return 1
    bash_bin="$(update_system_binary_path bash)" || return 1
    while IFS= read -r assignment || [[ -n "$assignment" ]]; do
        [[ -n "$assignment" ]] || continue
        [[ "$assignment" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] || return 1
        # HOME can change a cross-account transport's working directory;
        # callers select the account through TARGET_USER/TARGET_HOME instead.
        [[ "$assignment" != HOME=* ]] || return 1
        env_args+=("$assignment")
    done <<< "$installer_env"
    output="$(update_run_smoke_probe "$env_bin" "${env_args[@]}" \
        "$bash_bin" --noprofile --norc -p -c '
        set -eu
        install_dir="${RCH_INSTALL_DIR:-$HOME/.local/bin}"
        case "$install_dir" in
            /*) ;;
            *) install_dir="$(pwd -P)/$install_dir" || exit 1 ;;
        esac
        case "$install_dir" in
            /|*"
"*|*"$(printf "\r")"*) exit 1 ;;
        esac
        worker_required=1
        if [[ "${RCH_SKIP_FLEET_SYNC:-}" == 1 \
            && ! -e "$install_dir/rch-wkr" && ! -L "$install_dir/rch-wkr" ]]; then
            worker_required=0
        fi
        ordinary_release=1
        if [[ -n "${VERSION:-}${RCH_CONFIG_DIR:-}${RCH_RUNTIME_DIR:-}${RCH_RABS_INSTALL_DIR:-}" \
            || -n "${RCH_SHIM_WATCHDOG:-}${RCH_INSTALLER_LIB:-}${ACFS_VERIFIED_INSTALLER_CACHE:-}" \
            || -e Cargo.toml || -L Cargo.toml ]]; then
            ordinary_release=0
        fi
        printf "%s\n%s\n%s\n" "${install_dir%/}" "$worker_required" "$ordinary_release"
    ' 2>/dev/null)" || return 1
    mapfile -t fields <<< "$output"
    [[ ${#fields[@]} -eq 3 && "${fields[0]}" == /* && "${fields[0]}" != / \
        && "${fields[1]}" =~ ^[01]$ && "${fields[2]}" =~ ^[01]$ ]] || return 1
    _rch_context_result=("${fields[@]}")
}

# The RCH installer drains the daemon before replacing its binaries, even if
# the release is unchanged (#530). Avoid that maintenance for an ordinary
# nightly/manual update only when the complete installed release is current.
# This is a version check, not an artifact-integrity attestation; --force keeps
# the verified installer available for repairs and configuration changes.
update_rch_release_is_current() {
    UPDATE_LAST_CURRENT_DETAILS=""
    local installer_env="${1:-}"
    shift
    [[ "${FORCE_MODE:-false}" != true && "${DRY_RUN:-false}" != true ]] || return 1
    [[ $# -eq 1 && "$1" == --easy-mode ]] || return 1
    # Offline/cache selection belongs to the controller's security layer,
    # even when the target-account transport drops the caller's environment.
    [[ -z "${ACFS_VERIFIED_INSTALLER_CACHE:-}" ]] || return 1
    local assignment=""
    while IFS= read -r assignment || [[ -n "$assignment" ]]; do
        case "$assignment" in
            ""|RCH_SKIP_SKILL=*|RCH_INSTALL_DIR=*|RCH_SKIP_FLEET_SYNC=*) ;;
            *) return 1 ;;
        esac
    done <<< "$installer_env"

    [[ "${KNOWN_INSTALLERS[rch]:-}" == https://raw.githubusercontent.com/Dicklesworthstone/remote_compilation_helper/main/install.sh ]] || return 1

    local install_dir="" binary="" output="" release_tag="" release_version="" installed_build="" build_identity=""
    local -a context=() binaries=(rch rchd)
    update_rch_installer_context context "$installer_env" || return 1
    # Explicit versions, configuration changes and source checkouts retain
    # upstream semantics, using the environment that reaches the installer.
    [[ "${context[2]}" == 1 ]] || return 1
    install_dir="${context[0]}"
    # Fleet-disabled installations may omit the worker. If one is present
    # (including a broken symlink), it still needs to match the release.
    if [[ "${context[1]}" == 1 ]]; then
        binaries+=(rch-wkr)
    fi

    release_tag="$(update_tool_latest_release_tag rch)" || return 1
    release_version="${release_tag#v}"
    local version_pattern='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$'
    [[ "$release_version" =~ $version_pattern ]] || return 1

    # Probe the actual destination as the target account. The controller may
    # not be able to traverse that account's private home itself. Missing or
    # non-executable required binaries fail these probes and require repair.
    for binary in "${binaries[@]}"; do
        output="$(update_run_smoke_probe "$install_dir/$binary" --version 2>/dev/null)" || return 1
        [[ "$output" == "$binary "* ]] || return 1
        output="${output#"$binary "}"
        build_identity="${output#v}"
        if [[ -z "$installed_build" ]]; then
            installed_build="$build_identity"
        elif [[ "$build_identity" != "$installed_build" ]]; then
            # A partial upgrade can leave the same package version built from
            # different revisions. It still needs the installer's repair path.
            return 1
        fi
        # Published binaries may append a clean build commit. Preserve the
        # complete semantic version, including prerelease/build metadata;
        # dirty/overlay stamps or unrecognized output cannot authorize a skip.
        if [[ "$output" =~ ^(.+)\ \(commit\ [[:xdigit:]]{7,12}\)$ ]]; then
            output="${BASH_REMATCH[1]}"
        fi
        [[ "${output#v}" == "$release_version" ]] || return 1
    done

    UPDATE_LAST_CURRENT_DETAILS="already $release_tag; RCH installer and daemon drain skipped"
    log_to_file "RCH $UPDATE_LAST_CURRENT_DETAILS"
    return 0
}

# All three RCH programs implement the same headless --version contract.
# Unlike the unchanged-release shortcut, post-install verification accepts
# coherent source builds with dirty/overlay stamps. Keep the entire identity:
# equal package versions alone cannot establish that the family was upgraded.
update_rch_binary_smoke_check() {
    local binary="${1:-}" binary_path="${2:-}" output="" status=0
    UPDATE_LAST_SMOKE_VERDICT="broken"
    UPDATE_LAST_SMOKE_DETAIL=""
    UPDATE_LAST_SMOKE_VERSION=""
    if [[ -z "$binary_path" ]]; then
        UPDATE_LAST_SMOKE_DETAIL="$binary destination could not be resolved"
        return 1
    fi
    if output="$(update_run_smoke_probe "$binary_path" --version 2>/dev/null)"; then
        :
    else
        status=$?
        UPDATE_LAST_SMOKE_DETAIL="'$binary_path --version' exit $status"
        return 1
    fi
    if [[ "$output" != "$binary "* ]]; then
        UPDATE_LAST_SMOKE_DETAIL="'$binary_path --version' did not identify $binary"
        return 1
    fi
    output="${output#"$binary "}"
    output="${output#v}"
    local version_pattern='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?( \(commit [[:xdigit:]]{7,12}(-dirty|-overlay-[[:xdigit:]]{64})?\))?$'
    if [[ ! "$output" =~ $version_pattern ]]; then
        UPDATE_LAST_SMOKE_DETAIL="'$binary_path --version' returned an unrecognized build identity"
        return 1
    fi
    UPDATE_LAST_SMOKE_VERDICT="healthy"
    UPDATE_LAST_SMOKE_VERSION="$output"
    UPDATE_LAST_SMOKE_DETAIL="'$binary_path --version' reported $output"
    return 0
}

# Verify companions against the just-probed client, without starting/stopping
# services or falling back to commands that could launch a daemon. The worker
# policy includes its pre-install presence: losing a previously installed
# worker is not made acceptable by RCH_SKIP_FLEET_SYNC=1.
update_rch_family_smoke_check() {
    local install_dir="$1" worker_required="$2" client_version="$3" binary=""
    local -a binaries=(rchd)
    [[ "$worker_required" != 1 ]] || binaries+=(rch-wkr)
    for binary in "${binaries[@]}"; do
        update_rch_binary_smoke_check "$binary" "$install_dir/$binary" || return 1
        if [[ "$UPDATE_LAST_SMOKE_VERSION" != "$client_version" ]]; then
            UPDATE_LAST_SMOKE_VERDICT="broken"
            UPDATE_LAST_SMOKE_DETAIL="$binary build '$UPDATE_LAST_SMOKE_VERSION' does not match rch build '$client_version' at $install_dir"
            return 1
        fi
    done
    return 0
}

_update_rollback_state_rewrite() {
    local tool="${1:-}"
    local new_line="${2:-}"
    local state_file="" utility="" utility_path="" rewrite_script=""
    local -a state_bins=()
    state_file="$(update_rollback_state_file)" || return 1
    for utility in bash mkdir mktemp awk mv rm; do
        utility_path="$(update_system_binary_path "$utility")" || return 1
        state_bins+=("$utility_path")
    done

    # Keep the whole read/stage/rename operation in the target account. A
    # controller-owned 0600 receipt would disappear from the target's next
    # nightly run, even though its binary was recovered successfully.
    read -r -d '' rewrite_script <<'ROLLBACK_STATE' || true
set -euo pipefail
umask 077
state_file="$1" tool="$2" new_line="$3"
mkdir_bin="$4" mktemp_bin="$5" awk_bin="$6" mv_bin="$7" rm_bin="$8"
tmp_file=""
trap '[[ -z "$tmp_file" ]] || "$rm_bin" -f -- "$tmp_file"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

if [[ -e "$state_file" || -L "$state_file" ]]; then
    if [[ ! -f "$state_file" || ! -r "$state_file" || -L "$state_file" ]]; then
        printf 'Cannot read existing rollback history; preserving %s\n' "$state_file" >&2
        exit 1
    fi
fi
"$mkdir_bin" -p -- "${state_file%/*}" || exit 1
tmp_file="$("$mktemp_bin" -- "${state_file}.XXXXXX")" || exit 1
if [[ -e "$state_file" || -L "$state_file" ]]; then
    [[ -f "$state_file" && -r "$state_file" && ! -L "$state_file" ]] || exit 1
    # An awk read failure must not be hidden by the following printf: that
    # would publish one new entry while discarding every retained record.
    "$awk_bin" -v tool="$tool" '$1 != tool { print }' "$state_file" > "$tmp_file" || exit 1
fi
if [[ -n "$new_line" ]]; then
    printf '%s\n' "$new_line" >> "$tmp_file" || exit 1
fi
[[ ! -L "$state_file" && ( ! -e "$state_file" || -f "$state_file" ) ]] || exit 1
"$mv_bin" -fT -- "$tmp_file" "$state_file" || exit 1
tmp_file=""
ROLLBACK_STATE

    update_run_in_target_context "" "${state_bins[0]}" --noprofile --norc -p -c \
        "$rewrite_script" acfs-rollback-write "$state_file" "$tool" "$new_line" "${state_bins[@]:1}"
}

update_rollback_state_record_failure() {
    local tool="${1:-}"
    local installer_sha="${2:-}"
    local release_tag="${3:-}"
    [[ -n "$tool" ]] || return 1
    [[ "$installer_sha" =~ ^[[:xdigit:]]{64}$ ]] || installer_sha=""
    [[ "$release_tag" =~ ^[A-Za-z0-9._+-]{1,64}$ ]] || release_tag=""
    # The tag is the fifth field, so an unknown sha needs a placeholder.
    [[ -z "$release_tag" || -n "$installer_sha" ]] || installer_sha="-"
    local count=0
    local entry=""
    entry="$(update_rollback_state_lookup "$tool" 2>/dev/null || true)"
    [[ -n "$entry" ]] && count="${entry%% *}"
    [[ "$count" =~ ^[0-9]+$ ]] || count=0
    _update_rollback_state_rewrite "$tool" "$tool $((count + 1)) $(date +%s)${installer_sha:+ $installer_sha}${release_tag:+ $release_tag}"
}

update_rollback_state_clear() {
    local tool="${1:-}"
    [[ -n "$tool" ]] || return 1
    update_rollback_state_lookup "$tool" >/dev/null 2>&1 || return 0
    _update_rollback_state_rewrite "$tool" ""
}

# Backoff: after N verification failures, skip re-attempting the tool for
# min(N, 7) days. --force overrides (a human is watching); holds do not.
# Pass the currently pinned installer sha as $2: a pin that differs from the
# one that failed is a new release and is tried right away, so an upstream fix
# reaches the host the next run instead of up to a week later (csctf on the
# non-AVX2 yto stayed broken in backoff after its fixed installer was pinned,
# 2026-10-13). A failure recorded without a pin counts as a different pin.
# Most fixes ship as a new release behind an unchanged installer, so a latest
# release tag that differs from the one recorded at the failure lifts the
# backoff too (xf v0.4.3 fixed ts2's glibc failure, but ts2 stayed backed off
# another six days). An unknown tag on either side lifts nothing.
update_tool_rollback_backoff_details() {
    local tool="${1:-}"
    local current_sha="${2:-}"
    UPDATE_LAST_BACKOFF_DETAILS=""
    [[ -n "$tool" ]] || return 1
    [[ "${FORCE_MODE:-false}" == "true" ]] && return 1

    local entry="" count=0 last_epoch=0 failed_sha="" failed_tag="" current_tag=""
    entry="$(update_rollback_state_lookup "$tool" 2>/dev/null || true)"
    [[ -n "$entry" ]] || return 1
    read -r count last_epoch failed_sha failed_tag <<<"$entry"
    [[ "$count" =~ ^[0-9]+$ && "$last_epoch" =~ ^[0-9]+$ ]] || return 1
    ((count > 0)) || return 1

    if [[ "$current_sha" =~ ^[[:xdigit:]]{64}$ && "$failed_sha" != "$current_sha" ]]; then
        log_to_file "Rollback backoff lifted for $tool: its pinned installer changed since the last failed verification (${failed_sha:0:12}${failed_sha:+ -> }${current_sha:0:12})"
        return 1
    fi

    local backoff_days="$count"
    ((backoff_days > 7)) && backoff_days=7
    local retry_epoch=$((last_epoch + backoff_days * 86400))
    local now_epoch=0
    now_epoch="$(date +%s)"
    # A broken clock fails open: better to retry the update than to wedge.
    [[ "$now_epoch" =~ ^[0-9]+$ ]] || return 1
    ((now_epoch < retry_epoch)) || return 1

    if [[ -n "$failed_tag" ]]; then
        current_tag="$(update_tool_latest_release_tag "$tool" 2>/dev/null || true)"
        if [[ -n "$current_tag" && "$current_tag" != "$failed_tag" ]]; then
            log_to_file "Rollback backoff lifted for $tool: a new release was published since the last failed verification ($failed_tag -> $current_tag)"
            return 1
        fi
    fi

    local retry_display=""
    retry_display="$(date -d "@$retry_epoch" +%F 2>/dev/null || date -r "$retry_epoch" +%F 2>/dev/null || echo "later")"
    UPDATE_LAST_BACKOFF_DETAILS="post-install verification failed ${count} time(s); retry suppressed until ${retry_display} (use --force to retry now)"
    return 0
}

# Hash a retained binary with the account that owns the update. Resolving the
# utility through trusted system paths must not turn a target-owned pathname
# into a privileged read when the updater itself runs as root.
update_target_file_sha256() {
    local filepath="${1:-}" sha_bin="" output="" hash=""
    local -a sha_args=()
    [[ -n "$filepath" ]] || return 1
    if sha_bin="$(update_system_binary_path sha256sum)"; then
        :
    elif sha_bin="$(update_system_binary_path shasum)"; then
        sha_args=(-a 256)
    else
        return 1
    fi
    output="$(update_run_in_target_context "" "$sha_bin" "${sha_args[@]}" -- "$filepath")" || return 1
    read -r hash _ <<< "$output"
    # GNU checksum tools prefix escaped filenames with a backslash. The
    # digest remains the first field; filenames are never parsed as commands.
    hash="${hash#\\}"
    [[ "$hash" =~ ^[[:xdigit:]]{64}$ ]] || return 1
    printf '%s\n' "${hash,,}"
}

# Retain the current payload before the installer replaces it. Resolve command
# symlinks without changing them, and publish the verified copy atomically so
# an interrupted copy cannot truncate an earlier .prev. All writes run as the
# target account. This is single-file recovery, not a package/tree snapshot.
# A fresh install or unwritable destination simply has no rollback candidate.
update_snapshot_tool_binary() {
    local tool="${1:-}"
    local installer_env="${2:-}"
    UPDATE_ROLLBACK_PREV_PATH=""
    UPDATE_ROLLBACK_BIN_PATH=""
    UPDATE_ROLLBACK_SHA256=""

    local binary_name=""
    binary_name="$(update_tool_rollback_binary_name "$tool")"
    [[ -n "$binary_name" ]] || return 0

    local command_path="" bin_path="" tmp_path="" snapshot_sha="" utility_name=""
    local -A snapshot_bins=()
    command_path="$(update_tool_binary_path "$binary_name" "$installer_env" 2>/dev/null || true)"
    [[ -n "$command_path" && -x "$command_path" && ! -d "$command_path" ]] || return 0
    for utility_name in readlink mktemp cp cmp mv rm; do
        if ! snapshot_bins["$utility_name"]="$(update_system_binary_path "$utility_name")"; then
            log_to_file "Cannot snapshot $tool: trusted $utility_name is unavailable"
            return 0
        fi
    done
    bin_path="$(update_run_in_target_context "" "${snapshot_bins[readlink]}" -f -- "$command_path" 2>/dev/null || true)"
    [[ "$bin_path" == /* && -f "$bin_path" && -x "$bin_path" && ! -L "$bin_path" ]] || return 0
    if [[ -L "$bin_path.prev" || ( -e "$bin_path.prev" && ! -f "$bin_path.prev" ) ]]; then
        log_to_file "Refusing unsafe $tool snapshot destination at $bin_path.prev"
        return 0
    fi

    tmp_path="$(update_run_in_target_context "" "${snapshot_bins[mktemp]}" -- "$bin_path.prev.tmp.XXXXXX" 2>/dev/null || true)"
    if [[ -z "$tmp_path" ]]; then
        log_to_file "Could not stage previous $tool binary beside $bin_path (continuing without rollback candidate)"
        return 0
    fi
    if update_run_in_target_context "" "${snapshot_bins[cp]}" -p --no-dereference --remove-destination -- "$bin_path" "$tmp_path" 2>/dev/null \
        && [[ -f "$tmp_path" && ! -L "$tmp_path" ]] \
        && update_run_in_target_context "" "${snapshot_bins[cmp]}" -s -- "$bin_path" "$tmp_path" 2>/dev/null \
        && snapshot_sha="$(update_target_file_sha256 "$tmp_path" 2>/dev/null)" \
        && [[ ! -L "$bin_path.prev" && ( ! -e "$bin_path.prev" || -f "$bin_path.prev" ) ]] \
        && update_run_in_target_context "" "${snapshot_bins[mv]}" -fT -- "$tmp_path" "$bin_path.prev" 2>/dev/null; then
        UPDATE_ROLLBACK_PREV_PATH="$bin_path.prev"
        UPDATE_ROLLBACK_BIN_PATH="$bin_path"
        UPDATE_ROLLBACK_SHA256="$snapshot_sha"
        log_to_file "Retained previous $tool binary at $bin_path.prev"
    else
        update_run_in_target_context "" "${snapshot_bins[rm]}" -f -- "$tmp_path" 2>/dev/null || true
        log_to_file "Could not retain previous $tool binary at $bin_path.prev (continuing without rollback candidate)"
    fi
    return 0
}

# After an installer run: smoke-check the installed binary and roll back to
# the retained .prev on failure. Returns 0 when the tool is healthy
# (or unverifiable), 1 when verification failed (rolled back or not).
update_verify_tool_or_rollback() {
    local tool="${1:-}"
    local installer_sha="${2:-}"
    local installer_env="${3:-}"
    local rch_install_dir="${4:-}" rch_worker_required="${5:-}"
    local prev_path="${UPDATE_ROLLBACK_PREV_PATH:-}"

    local binary_name=""
    binary_name="$(update_tool_rollback_binary_name "$tool")"
    [[ -n "$binary_name" ]] || return 0

    local new_path="" client_healthy=false rch_context_ready=true
    if [[ "$tool" == rch ]]; then
        local -a rch_context=()
        if ! update_rch_installer_context rch_context "$installer_env"; then
            rch_context_ready=false
            UPDATE_LAST_SMOKE_VERDICT="broken"
            UPDATE_LAST_SMOKE_DETAIL="RCH installer context could not be resolved after installation"
        elif [[ -n "$rch_install_dir" && "$rch_install_dir" != "${rch_context[0]}" ]]; then
            rch_context_ready=false
            UPDATE_LAST_SMOKE_VERDICT="broken"
            UPDATE_LAST_SMOKE_DETAIL="RCH installer destination changed during installation"
        else
            rch_install_dir="${rch_context[0]}"
            # Newly installed optional workers must also be healthy; a worker
            # required before the installer ran cannot disappear unnoticed.
            [[ "$rch_worker_required" == 1 ]] || rch_worker_required="${rch_context[1]}"
            new_path="$rch_install_dir/rch"
        fi
    else
        new_path="$(update_tool_binary_path "$binary_name" "$installer_env" 2>/dev/null || true)"
    fi
    # A named command is required even on a fresh install. Most stack tools
    # call this shared wrapper directly, without another per-tool verifier;
    # an installer exiting zero without publishing an executable is a failed
    # install, not a successful update with nothing to check. Tools that do not
    # expose a single command (nvm and the Rust toolchain) opt out explicitly
    # above; their runtime wrappers perform the required readiness checks.

    if [[ "$rch_context_ready" == true ]] && update_tool_smoke_check "$tool" "$new_path"; then
        client_healthy=true
        if [[ "$tool" != rch ]] \
            || update_rch_family_smoke_check "$rch_install_dir" "$rch_worker_required" "$UPDATE_LAST_SMOKE_VERSION"; then
            update_rollback_state_clear "$tool" || true
            return 0
        fi
    fi

    # Issue #378: a probe the CLI does not understand is a gap in our probe
    # table, not a broken install. The binary executed and parsed arguments;
    # keep it, keep it out of backoff, and say so in the log.
    if [[ "${UPDATE_LAST_SMOKE_VERDICT:-}" == "unsupported" ]]; then
        echo "POST-INSTALL VERIFICATION UNAVAILABLE for $tool: ${UPDATE_LAST_SMOKE_DETAIL:-smoke probe unsupported}; keeping the new binary" >&2
        log_to_file "POST-INSTALL VERIFICATION UNAVAILABLE for $tool at $new_path: ${UPDATE_LAST_SMOKE_DETAIL:-smoke probe unsupported}"
        update_rollback_state_clear "$tool" || true
        return 0
    fi

    echo "POST-INSTALL VERIFICATION FAILED for $tool: ${UPDATE_LAST_SMOKE_DETAIL:-"'$new_path' failed its smoke check"}" >&2
    log_to_file "POST-INSTALL VERIFICATION FAILED for $tool at $new_path: ${UPDATE_LAST_SMOKE_DETAIL:-smoke check failed}"

    local rch_repair_needed=true
    if [[ "$tool" == rch && ( "$client_healthy" == true || "$rch_context_ready" != true ) ]]; then
        # The snapshot covers only the client. Replacing a working client
        # cannot recover a damaged companion and may worsen a mixed upgrade.
        echo "RCH client rollback not attempted; daemon/worker recovery requires the verified installer" >&2
        log_to_file "RCH client rollback not attempted; daemon/worker recovery requires the verified installer"
    elif [[ -n "$prev_path" ]]; then
        local restore_target="$new_path"
        [[ -n "${UPDATE_ROLLBACK_BIN_PATH:-}" ]] && restore_target="$UPDATE_ROLLBACK_BIN_PATH"
        local mv_bin="" retained_sha="" recovery_error="" restored_path=""
        if [[ -L "$prev_path" || ! -f "$prev_path" ]]; then
            recovery_error="retained backup is missing, a symlink, or not a regular file"
        elif [[ ! "${UPDATE_ROLLBACK_SHA256:-}" =~ ^[[:xdigit:]]{64}$ ]]; then
            recovery_error="retained backup has no verified snapshot digest"
        elif ! retained_sha="$(update_target_file_sha256 "$prev_path" 2>/dev/null)" \
            || [[ "$retained_sha" != "$UPDATE_ROLLBACK_SHA256" ]]; then
            recovery_error="retained backup no longer matches the verified snapshot"
        elif [[ -z "$restore_target" || -L "$restore_target" \
            || ( -e "$restore_target" && ! -f "$restore_target" ) ]]; then
            recovery_error="original payload destination is unsafe or no longer a regular-file slot"
        elif ! mv_bin="$(update_system_binary_path mv)"; then
            recovery_error="trusted mv is unavailable"
        elif ! update_run_in_target_context "" "$mv_bin" -fT -- "$prev_path" "$restore_target" 2>/dev/null; then
            recovery_error="could not restore $prev_path -> $restore_target as the target account"
        else
            # An intact wrapper can still launch a damaged payload, and an
            # installer can change a package-manager symlink to another target.
            # Only the currently discoverable command proves recovery worked.
            if [[ "$tool" == rch ]]; then
                restored_path="$rch_install_dir/rch"
            else
                restored_path="$(update_tool_binary_path "$binary_name" "$installer_env" 2>/dev/null || true)"
            fi
            if update_tool_smoke_check "$tool" "$restored_path"; then
                echo "ROLLED BACK: restored previous $tool binary at $restore_target and verified the active command" >&2
                log_to_file "ROLLED BACK $tool: restored $restore_target; active command $restored_path passed its smoke check"
                if [[ "$tool" == rch ]] \
                    && update_rch_family_smoke_check "$rch_install_dir" "$rch_worker_required" "$UPDATE_LAST_SMOKE_VERSION"; then
                    rch_repair_needed=false
                fi
            else
                recovery_error="retained file restored, but active command recovery is ${UPDATE_LAST_SMOKE_VERDICT:-unverified}: ${UPDATE_LAST_SMOKE_DETAIL:-smoke check failed}; package/tree recovery may be required"
            fi
        fi
        if [[ -n "$recovery_error" ]]; then
            echo "ROLLBACK FAILED for $tool: $recovery_error" >&2
            log_to_file "ROLLBACK FAILED for $tool: $recovery_error"
        fi
    else
        echo "No previous $tool binary retained; cannot roll back automatically" >&2
        log_to_file "No previous $tool binary retained for rollback"
    fi

    if [[ "$tool" == rch && "$rch_repair_needed" == true ]]; then
        echo "RCH installation still requires repair: ${UPDATE_LAST_SMOKE_DETAIL:-family verification failed}; daemon and worker were not rolled back" >&2
        log_to_file "RCH installation still requires repair: ${UPDATE_LAST_SMOKE_DETAIL:-family verification failed}; daemon and worker were not rolled back"
    fi
    update_rollback_state_record_failure "$tool" "$installer_sha" \
        "$(update_tool_latest_release_tag "$tool" 2>/dev/null || true)" || true
    return 1
}

# ============================================================
# Verified Installer Wrappers
# ============================================================
# Download an upstream installer, verify its SHA-256 checksum
# against checksums.yaml, and execute it in the target context.
# ============================================================

# GNU timeout treats zero as no deadline. Bound decimal precision so a
# nonzero value cannot underflow to zero or overflow during conversion.
update_valid_deadline() {
    local duration="${1:-}"
    [[ ${#duration} -le 64 && "$duration" =~ ^([0-9]+([.][0-9]*)?|[.][0-9]+)([smhd])?$ ]] &&
        [[ "${BASH_REMATCH[1]:-}" == *[1-9]* ]]
}

# Build the interpreter prefix once, before acquiring an installer. Both the
# shared wrapper and Agent Mail's service-aware path must enforce the same
# deadline inside the target account; a timeout around a shell function cannot
# provide that boundary. The caller supplies the name of an indexed array.
update_verified_installer_runner() {
    local -n _installer_runner_ref="$1"
    _installer_runner_ref=()
    local installer_timeout="${UPDATE_CMD_TIMEOUT:-1800}"
    local installer_timeout_bin="" installer_bash_bin=""

    if ! update_valid_deadline "$installer_timeout"; then
        printf 'Verified installer deadline must be a positive duration (for example 30, 0.5s, or 2m); UPDATE_CMD_TIMEOUT is invalid.\n' >&2
        return 1
    fi
    if ! installer_timeout_bin="$(update_system_binary_path timeout)" \
        || ! installer_bash_bin="$(update_system_binary_path bash)"; then
        printf 'Cannot enforce verified installer deadline: trusted timeout and bash are required.\n' >&2
        return 1
    fi

    # A TERM-exiting shell can leave a TERM-resistant child alive after a
    # timeout with a kill grace. Kill the ordinary installer process group at
    # the deadline, before cleanup, recovery, or service changes can race it.
    # Deliberately escaped sessions remain outside this process-group boundary.
    _installer_runner_ref=("$installer_timeout_bin" --signal=KILL "$installer_timeout" "$installer_bash_bin")
}

# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_run_verified_installer_with_env() {
    if [[ $# -lt 1 ]]; then
        echo "update_run_verified_installer_with_env requires a tool name" >&2
        return 1
    fi

    local tool="$1"
    local bash_env_assignment="${2:-}"
    if [[ $# -ge 2 ]]; then
        shift 2
    else
        shift
    fi

    # Per-tool version hold (issue #357): a held tool is skipped before any
    # download, with owner/reason/expiry named so the skip is never silent.
    if update_tool_hold_details "$tool"; then
        echo "SKIPPED (hold): $tool $UPDATE_LAST_HOLD_DETAILS" >&2
        log_to_file "Hold honored for $tool: $UPDATE_LAST_HOLD_DETAILS"
        return "$UPDATE_EXIT_HELD"
    fi

    # Rollback backoff (issue #357): a tool whose fresh install failed its
    # post-install smoke check recently is not retried every run, unless
    # its pinned installer has changed since (needs checksums loaded).
    local backoff_current_sha=""
    if update_rollback_state_lookup "$tool" >/dev/null 2>&1 \
        && update_require_security >/dev/null 2>&1; then
        backoff_current_sha="$(get_checksum "$tool")"
    fi
    if update_tool_rollback_backoff_details "$tool" "$backoff_current_sha"; then
        echo "SKIPPED (rollback backoff): $tool -- $UPDATE_LAST_BACKOFF_DETAILS" >&2
        log_to_file "Rollback backoff honored for $tool: $UPDATE_LAST_BACKOFF_DETAILS"
        return "$UPDATE_EXIT_ROLLBACK_BACKOFF"
    fi

    if ! update_require_security; then
        echo "Security verification unavailable (missing $SCRIPT_DIR/security.sh, repo scripts/lib/security.sh, or checksums.yaml)" >&2
        return 1
    fi

    local -a installer_runner=()
    update_verified_installer_runner installer_runner || return 1

    local url="${KNOWN_INSTALLERS[$tool]:-}"
    local expected_sha256
    expected_sha256="$(get_checksum "$tool")"

    if [[ -z "$url" ]] || [[ ! "$expected_sha256" =~ ^[[:xdigit:]]{64}$ ]]; then
        echo "Missing or invalid checksum entry for $tool in checksums.yaml" >&2
        return "$UPDATE_EXIT_CHECKSUM"
    fi

    if [[ -n "$bash_env_assignment" ]]; then
        local env_assignment=""
        local normalized_env_assignment=""
        while IFS= read -r env_assignment || [[ -n "$env_assignment" ]]; do
            [[ -n "$env_assignment" ]] || continue
            if [[ ! "$env_assignment" =~ ^([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]]; then
                echo "Invalid inline env assignment for $tool installer: $env_assignment" >&2
                return 1
            fi
            normalized_env_assignment+="${BASH_REMATCH[1]}=${BASH_REMATCH[2]}"$'\n'
        done <<< "$bash_env_assignment"
        bash_env_assignment="${normalized_env_assignment%$'\n'}"
    fi

    if [[ "$tool" == rch ]] && update_rch_release_is_current "$bash_env_assignment" "$@"; then
        return 0
    fi

    local -a rch_install_context=()
    if [[ "$tool" == rch ]] && ! update_rch_installer_context rch_install_context "$bash_env_assignment"; then
        echo "Cannot resolve RCH installation destination and required binaries; installer was not executed" >&2
        return 1
    fi

    if [[ "$tool" == grok ]]; then
        bash_env_assignment="$(update_grok_target_env "$bash_env_assignment")" || return 1
        if ! update_check_grok_command preflight; then
            printf 'Grok update blocked before download: existing command ownership could not be verified.\n' >&2
            return 1
        fi
    fi

    local tmp_install=""
    tmp_install="$(update_create_target_readable_temp_file "acfs-update-${tool}" 2>/dev/null)" || tmp_install=""
    if [[ -z "$tmp_install" ]]; then
        echo "Failed to create target-readable temp file for verified $tool installer" >&2
        return 1
    fi

    # verify_checksum runs in this shell and sets a structured failure reason.
    # Clear it first: a previous refusal cannot classify a later network error.
    ACFS_LAST_MODULE_FAILURE_REASON=""
    if verify_checksum "$url" "$expected_sha256" "$tool" > "$tmp_install"; then
        :
    else
        local verify_exit_code=$?
        rm -f "$tmp_install" 2>/dev/null || true
        if [[ "${ACFS_LAST_MODULE_FAILURE_REASON:-}" == "checksum" ]]; then
            return "$UPDATE_EXIT_CHECKSUM"
        fi
        [[ "$verify_exit_code" == "$UPDATE_EXIT_CHECKSUM" ]] && verify_exit_code=1
        return "$verify_exit_code"
    fi

    # Verification may accept a new pin or URL after refreshing metadata.
    # Backoff must identify the accepted bytes, not the stale pin supplied to
    # the verifier, or the same broken installer can run again after rollback.
    local installer_sha256=""
    if ! installer_sha256="$(calculate_file_sha256 "$tmp_install")" \
        || [[ ! "$installer_sha256" =~ ^[[:xdigit:]]{64}$ ]]; then
        echo "Cannot hash verified installer for $tool; refusing to execute it" >&2
        rm -f "$tmp_install" 2>/dev/null || true
        return 1
    fi

    local installer_chmod_bin=""
    installer_chmod_bin="$(update_system_binary_path chmod 2>/dev/null || true)"
    if [[ -z "$installer_chmod_bin" ]] || ! "$installer_chmod_bin" 0755 "$tmp_install"; then
        rm -f "$tmp_install" 2>/dev/null || true
        return 1
    fi

    # Give the installer a private TMPDIR and remove it when the installer
    # returns, whatever its exit status (#451).
    local installer_env="$bash_env_assignment"
    local installer_tmpdir=""
    installer_tmpdir="$(update_private_installer_tmpdir "$tool" "$bash_env_assignment")"
    [[ -z "$installer_tmpdir" ]] \
        || installer_env="${bash_env_assignment:+$bash_env_assignment$'\n'}TMPDIR=$installer_tmpdir"

    if [[ "$tool" == aadc ]]; then
        # AADC's artifact hash must be checked by OS tools, never an imported
        # shell function or target-writable PATH shim. Its lock also depends on
        # the private staging ancestry; refusing that ancestry must be fatal.
        local aadc_user="" aadc_home="" aadc_env_bin="" aadc_assignment="" aadc_proxy=""
        local -a aadc_clean_env=()
        aadc_user="$(update_target_user)" || return 1
        aadc_home="$(update_target_home "$aadc_user")" || return 1
        if [[ -z "$installer_tmpdir" ]] || ! aadc_env_bin="$(update_system_binary_path env)"; then
            printf 'AADC requires a private installer TMPDIR and trusted env; installer was not executed.\n' >&2
            rm -f "$tmp_install" 2>/dev/null || true
            return 1
        fi
        while IFS= read -r aadc_assignment || [[ -n "$aadc_assignment" ]]; do
            case "$aadc_assignment" in
                ""|SKIP_CHECKSUM=0|"LOCK_FILE=$aadc_home/.cache/acfs/aadc-install.lock"|"TMPDIR=$installer_tmpdir") ;;
                *)
                    printf 'AADC refuses unapproved installer environment variable: %s\n' "${aadc_assignment%%=*}" >&2
                    rm -f "$tmp_install" 2>/dev/null || true
                    update_remove_target_installer_tmpdir "$tool" "$installer_tmpdir" || true
                    return 1
                    ;;
            esac
        done <<< "$installer_env"
        aadc_clean_env=(-i "HOME=$aadc_home" "USER=$aadc_user" "LOGNAME=$aadc_user"
            "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
            "LANG=C.UTF-8" "TERM=${TERM:-dumb}" "SKIP_CHECKSUM=0"
            "LOCK_FILE=$aadc_home/.cache/acfs/aadc-install.lock" "TMPDIR=$installer_tmpdir")
        # Preserve network transport only; no caller code, toolchain, startup
        # hooks, or installer policy reaches the verified interpreter.
        for aadc_proxy in http_proxy https_proxy all_proxy no_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY; do
            [[ -z "${!aadc_proxy:-}" ]] || aadc_clean_env+=("$aadc_proxy=${!aadc_proxy}")
        done
        installer_runner=("$aadc_env_bin" "${aadc_clean_env[@]}" "${installer_runner[@]}" -p)
        installer_env=""
    fi

    # Retain the current binary as <binary>.prev so a broken release can be
    # rolled back after the post-install smoke check (issue #357).
    update_snapshot_tool_binary "$tool" "$bash_env_assignment"

    local exit_code=0
    if [[ "$tool" == ohmyzsh ]]; then
        # Reuse the shell maintenance account/environment policy. In particular,
        # a caller's Git selectors cannot redirect the install into another repo,
        # and cross-account ZDOTDIR must not replace the operator's shell config.
        local omz_env_bin="" omz_assignment=""
        local -a omz_env=()
        omz_env_bin="$(update_system_binary_path env 2>/dev/null || true)"
        while IFS= read -r omz_assignment || [[ -n "$omz_assignment" ]]; do
            [[ -z "$omz_assignment" ]] || omz_env+=("$omz_assignment")
        done <<< "$installer_env"
        if [[ -z "$omz_env_bin" ]]; then
            exit_code=1
        else
            update_run_maintenance_in_target_context shell "$omz_env_bin" \
                -u BASH_ENV -u ENV -u REPO -u REMOTE -u BRANCH \
                "${omz_env[@]}" "${installer_runner[@]}" -p \
                "$tmp_install" "$@" </dev/null || exit_code=$?
        fi
    else
        update_run_in_target_context "$installer_env" "${installer_runner[@]}" \
            "$tmp_install" "$@" </dev/null || exit_code=$?
    fi
    rm -f "$tmp_install" 2>/dev/null || true
    if [[ -n "$installer_tmpdir" ]]; then
        update_remove_target_installer_tmpdir "$tool" "$installer_tmpdir" || true
    fi
    # A verified upstream script may use any exit code. It cannot manufacture
    # the pre-execution checksum-refusal classification used by callers.
    [[ "$exit_code" == "$UPDATE_EXIT_CHECKSUM" ]] && exit_code=1

    if [[ "$tool" == grok ]] && ! update_check_grok_command ready >/dev/null; then
        # The installer exit alone is not readiness. A damaged payload may
        # still be safely restored when its command bindings remain owned.
        # A conflict must return before probing or rolling back any command.
        printf 'Grok update failed command readiness verification.\n' >&2
        [[ "$exit_code" -ne 0 ]] || exit_code=1
        if [[ -z "${UPDATE_ROLLBACK_PREV_PATH:-}" || -z "${UPDATE_ROLLBACK_BIN_PATH:-}" ]] \
            || ! update_check_grok_command preflight; then
            printf 'Grok recovery stopped; competing commands were not probed or rolled back.\n' >&2
            return "$exit_code"
        fi
    fi

    if [[ $exit_code -eq 0 || "$tool" == rch ]] || {
        [[ -n "${UPDATE_ROLLBACK_PREV_PATH:-}" && -n "${UPDATE_ROLLBACK_BIN_PATH:-}" ]]
    }; then
        # An installer may damage the working binary before failing. Check the
        # retained installation on that path too, but preserve its original
        # failure status even if recovery succeeds or verification is healthy.
        if ! update_verify_tool_or_rollback "$tool" "$installer_sha256" "$bash_env_assignment" \
            "${rch_install_context[0]:-}" "${rch_install_context[1]:-}"; then
            [[ $exit_code -ne 0 ]] || exit_code=1
        fi
    fi

    return "$exit_code"
}

# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_run_verified_installer() {
    if [[ $# -lt 1 ]]; then
        echo "update_run_verified_installer requires a tool name" >&2
        return 1
    fi

    local tool="$1"
    shift
    local installer_env=""
    if [[ "$tool" == atuin ]]; then
        # Pass this explicitly through sudo/runuser too. The updater owns the
        # guarded launchers; the upstream installer must not edit shell PATH.
        installer_env="ATUIN_NO_MODIFY_PATH=1"
    fi
    update_run_verified_installer_with_env "$tool" "$installer_env" "$@"
}

update_prepare_target_installer_tmpdir() {
    local tool="${1:-}"
    local expected_home="${2:-}"
    local target_user=""
    local target_home=""

    [[ -n "$tool" ]] || {
        echo "update_prepare_target_installer_tmpdir requires a tool name" >&2
        return 1
    }
    case "$tool" in
        .|..|*[!A-Za-z0-9._+-]*)
            echo "Invalid tool name for installer TMPDIR: $tool" >&2
            return 1
            ;;
    esac

    target_user="$(update_target_user 2>/dev/null || true)"
    update_validate_target_user "$target_user" || return 1

    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    if [[ -z "$target_home" || "$target_home" != /* || "$target_home" == "/" ]]; then
        echo "Unable to resolve TARGET_HOME for '$target_user'; cannot prepare installer TMPDIR" >&2
        return 1
    fi

    if [[ -n "$expected_home" && "$target_home" != "$expected_home" ]]; then
        echo "Installer staging target home changed: expected '$expected_home', resolved '$target_home'; retry after correcting target-user configuration" >&2
        return 1
    fi
    if ! declare -F acfs_prepare_installer_tmpdir >/dev/null; then
        # Local staging preflight must not refresh checksums or download bytes.
        # shellcheck source=security.sh
        source "$SCRIPT_DIR/security.sh" || return 1
    fi
    acfs_prepare_installer_tmpdir "$target_home" "$tool" update_run_in_target_context ""
}

# Prepare the private TMPDIR for one verified installer run (#451). Upstream
# installers whose own cleanup is broken (a trap that runs after its `local` is
# gone, a temp-dir array filled in a subshell) or that keep their scratch on
# purpose would otherwise leave a directory in the shared TMPDIR on every
# nightly run. Prints the directory to pass as TMPDIR; the caller removes it
# with update_remove_target_installer_tmpdir when the installer returns.
# Prints nothing when the caller's env assignment ($2) already sets TMPDIR (that
# caller owns it) or when no directory can be made (the installer then runs
# without a private one, and the update log says which TMPDIR it gets).
update_private_installer_tmpdir() {
    local tool="${1:-}"
    local env_assignment="${2:-}"
    local tmpdir=""
    local target_user=""
    local current_user=""

    [[ $'\n'"$env_assignment" != *$'\n'TMPDIR=* ]] || return 0
    tmpdir="$(update_prepare_target_installer_tmpdir "$tool")" || tmpdir=""
    if [[ "$tmpdir" == /* && "$tmpdir" != *$'\n'* && "$tmpdir" != *$'\r'* ]]; then
        printf '%s\n' "$tmpdir"
        return 0
    fi

    # This process's TMPDIR reaches the installer only when
    # update_run_in_target_context runs it as the same user, or switches users
    # with runuser. It switches with sudo whenever sudo exists, and sudo's
    # env_reset drops TMPDIR.
    target_user="$(update_target_user 2>/dev/null || true)"
    current_user="$(update_current_user 2>/dev/null || true)"
    if [[ -n "$target_user" && "$target_user" != "$current_user" ]] \
        && update_system_binary_path sudo >/dev/null 2>&1; then
        log_to_file "No private TMPDIR for the $tool installer; it runs as $target_user through sudo, which does not pass TMPDIR on, so it uses that user's default (normally /tmp)"
    else
        log_to_file "No private TMPDIR for the $tool installer; it inherits TMPDIR=${TMPDIR:-/tmp}"
    fi
    return 0
}

# Remove one per-run TMPDIR made by update_prepare_target_installer_tmpdir.
# Only "<target home>/.cache/acfs/installer-tmp/<tool>.<mktemp suffix>"
# qualifies; anything else is left in place. Removal runs as the target user.
update_remove_target_installer_tmpdir() {
    local tool="${1:-}"
    local tmpdir="${2:-}"
    local target_user=""
    local target_home=""
    local tmpdir_parent=""
    local tmpdir_suffix=""
    local rm_bin=""

    case "$tool" in
        ""|.|..|*[!A-Za-z0-9._+-]*)
            echo "Invalid tool name for installer TMPDIR cleanup: $tool" >&2
            return 1
            ;;
    esac

    target_user="$(update_target_user 2>/dev/null || true)"
    update_validate_target_user "$target_user" || return 1
    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    if [[ -z "$target_home" || "$target_home" != /* || "$target_home" == "/" ]]; then
        echo "Unable to resolve TARGET_HOME for '$target_user'; leaving installer TMPDIR: $tmpdir" >&2
        return 1
    fi

    tmpdir_parent="$target_home/.cache/acfs/installer-tmp"
    tmpdir_suffix="${tmpdir#"$tmpdir_parent/$tool."}"
    if [[ "$tmpdir" != "$tmpdir_parent/$tool."* || -z "$tmpdir_suffix" \
        || "$tmpdir_suffix" == *[!A-Za-z0-9]* || -L "$tmpdir_parent" || -L "$tmpdir" ]]; then
        echo "Leaving installer TMPDIR that does not match its template: $tmpdir" >&2
        return 1
    fi

    rm_bin="$(update_system_binary_path rm 2>/dev/null || true)"
    if [[ -z "$rm_bin" ]]; then
        echo "Trusted rm not found; leaving installer TMPDIR: $tmpdir" >&2
        return 1
    fi
    if ! update_run_in_target_context "" "$rm_bin" -rf --one-file-system -- "$tmpdir"; then
        echo "Failed to remove installer TMPDIR: $tmpdir" >&2
        return 1
    fi
}

update_run_verified_installer_with_target_tmpdir() {
    if [[ $# -lt 1 ]]; then
        echo "update_run_verified_installer_with_target_tmpdir requires a tool name" >&2
        return 1
    fi

    local tool="$1"
    shift
    local tmpdir=""
    local run_status=0

    tmpdir="$(update_prepare_target_installer_tmpdir "$tool")" || return $?
    update_run_verified_installer_with_env "$tool" "TMPDIR=$tmpdir" "$@" || run_status=$?
    update_remove_target_installer_tmpdir "$tool" "$tmpdir" || true
    return "$run_status"
}

update_run_verified_installer_with_target_tmpdir_or_existing_on_transient() {
    if [[ $# -lt 4 ]]; then
        echo "update_run_verified_installer_with_target_tmpdir_or_existing_on_transient requires desc, installer key, binary name, and version tool" >&2
        return 1
    fi

    local desc="$1"
    local installer_key="$2"
    local binary_name="$3"
    local version_tool="$4"
    shift 4

    local exit_code=0
    local existing_path=""
    local existing_version="unknown"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "$desc" "dry-run: verified installer with target TMPDIR"
        return 0
    fi

    log_item "run" "$desc"
    update_run_command_capture_with_retry "$desc" update_run_verified_installer_with_target_tmpdir "$installer_key" "$@" || exit_code=$?

    if [[ $exit_code -eq $UPDATE_EXIT_CHECKSUM ]]; then
        update_finish_cmd_pin_failure "$desc"
        return "$exit_code"
    fi
    if [[ $exit_code -eq $UPDATE_EXIT_HELD && -n "$UPDATE_LAST_HOLD_DETAILS" ]]; then
        update_finish_cmd_skip "$desc" "HELD: $UPDATE_LAST_HOLD_DETAILS"
        update_note_held_tool "$installer_key"
        return 0
    fi
    if [[ $exit_code -eq $UPDATE_EXIT_ROLLBACK_BACKOFF && -n "$UPDATE_LAST_BACKOFF_DETAILS" ]]; then
        update_finish_cmd_skip "$desc" "BACKOFF: $UPDATE_LAST_BACKOFF_DETAILS"
        update_note_backoff_failure "$desc"
        return 0
    fi

    existing_path="$(update_binary_path "$binary_name" 2>/dev/null || true)"
    existing_version="$(get_version "$version_tool" 2>/dev/null || true)"
    if [[ $exit_code -eq 0 ]]; then
        if [[ -n "$existing_path" && -x "$existing_path" && -n "$existing_version" && "$existing_version" != "unknown" ]]; then
            update_finish_cmd_ok "$desc"
            return 0
        fi

        update_finish_cmd_fail "$desc" "installer completed but ${binary_name} verification failed"
        return 1
    fi

    if update_is_transient_failure_output "$UPDATE_LAST_COMMAND_OUTPUT" && [[ -n "$existing_path" && -x "$existing_path" && -n "$existing_version" && "$existing_version" != "unknown" ]]; then
        update_finish_cmd_skip "$desc" "upstream temporarily unavailable; existing ${binary_name} ${existing_version} remains installed"
        return 0
    fi

    update_finish_cmd_fail "$desc" "installer exited ${exit_code}"
    return 1
}

update_run_verified_installer_or_existing_on_transient() {
    if [[ $# -lt 4 ]]; then
        echo "update_run_verified_installer_or_existing_on_transient requires desc, installer key, binary name, and version tool" >&2
        return 1
    fi

    local desc="$1"
    local installer_key="$2"
    local binary_name="$3"
    local version_tool="$4"
    shift 4

    local exit_code=0
    local existing_path=""
    local existing_version="unknown"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "$desc" "dry-run: verified installer"
        return 0
    fi

    log_item "run" "$desc"
    update_run_command_capture_with_retry "$desc" update_run_verified_installer "$installer_key" "$@" || exit_code=$?

    if [[ $exit_code -eq $UPDATE_EXIT_CHECKSUM ]]; then
        update_finish_cmd_pin_failure "$desc"
        return "$exit_code"
    fi
    if [[ $exit_code -eq $UPDATE_EXIT_HELD && -n "$UPDATE_LAST_HOLD_DETAILS" ]]; then
        update_finish_cmd_skip "$desc" "HELD: $UPDATE_LAST_HOLD_DETAILS"
        update_note_held_tool "$installer_key"
        return 0
    fi
    if [[ $exit_code -eq $UPDATE_EXIT_ROLLBACK_BACKOFF && -n "$UPDATE_LAST_BACKOFF_DETAILS" ]]; then
        update_finish_cmd_skip "$desc" "BACKOFF: $UPDATE_LAST_BACKOFF_DETAILS"
        update_note_backoff_failure "$desc"
        return 0
    fi

    existing_path="$(update_binary_path "$binary_name" 2>/dev/null || true)"
    existing_version="$(get_version "$version_tool" 2>/dev/null || true)"
    if [[ $exit_code -eq 0 ]]; then
        if [[ -n "$existing_path" && -x "$existing_path" && -n "$existing_version" && "$existing_version" != "unknown" ]]; then
            update_finish_cmd_ok "$desc"
            return 0
        fi

        update_finish_cmd_fail "$desc" "installer completed but ${binary_name} verification failed"
        return 1
    fi

    if update_is_transient_failure_output "$UPDATE_LAST_COMMAND_OUTPUT" && [[ -n "$existing_path" && -x "$existing_path" && -n "$existing_version" && "$existing_version" != "unknown" ]]; then
        update_finish_cmd_skip "$desc" "upstream temporarily unavailable; existing ${binary_name} ${existing_version} remains installed"
        return 0
    fi

    update_finish_cmd_fail "$desc" "installer exited ${exit_code}"
    return 1
}

update_run_pcr_installer_and_verify() {
    local hook_script="${1:-}"

    if [[ -z "$hook_script" ]]; then
        echo "PCR hook path is required" >&2
        return 1
    fi

    update_run_verified_installer pcr --yes || return $?

    if [[ ! -x "$hook_script" ]]; then
        echo "PCR installer completed but hook is missing or not executable: $hook_script" >&2
        return 1
    fi

    update_run_verified_installer pcr --doctor --json
}

# ============================================================
# Update Functions
# ============================================================

# ------------------------------------------------------------
# Refresh installed security.sh from the repo checkout.
# Stale installed copies shadow the repo because
# update_require_security() searches installed paths first.
#
# Note: sync_acfs_deployed() also syncs security.sh, but this
# function provides a targeted safety net with hardcoded paths
# that works even before sync_acfs_deployed was introduced.
# ------------------------------------------------------------
update_refresh_installed_security() {
    local installed_security=""
    local runtime_acfs_home=""
    runtime_acfs_home="$(update_runtime_acfs_home 2>/dev/null || true)"
    [[ -n "$runtime_acfs_home" ]] || return 0
    installed_security="$runtime_acfs_home/scripts/lib/security.sh"
    [[ -f "$installed_security" ]] || return 0

    # Find the authoritative repo checkout (may differ from ACFS_REPO_ROOT
    # when running from the installed copy at ~/.acfs).
    local repo_security=""
    local -a repo_candidates=(
        "${ACFS_REPO_ROOT}/scripts/lib/security.sh"
    )
    for candidate in "${repo_candidates[@]}"; do
        # Skip if it resolves to the same file as the installed copy
        if [[ -f "$candidate" ]] && [[ "$(realpath "$candidate" 2>/dev/null)" != "$(realpath "$installed_security" 2>/dev/null)" ]]; then
            repo_security="$candidate"
            break
        fi
    done
    [[ -n "$repo_security" ]] || return 0

    local repo_sec_hash installed_sec_hash
    repo_sec_hash=$(update_sha256_file "$repo_security" 2>/dev/null) || true
    installed_sec_hash=$(update_sha256_file "$installed_security" 2>/dev/null) || true
    if [[ -n "$repo_sec_hash" ]] && [[ "$repo_sec_hash" != "$installed_sec_hash" ]]; then
        if [[ "${DRY_RUN:-false}" == "true" ]]; then
            log_to_file "Would refresh installed security.sh from $repo_security (was stale)"
            return 0
        fi
        update_atomic_deploy_file "$repo_security" "$installed_security" || return $?
        log_to_file "Refreshed installed security.sh from $repo_security (was stale)"
    fi
}

# ------------------------------------------------------------
# Deploy the runtime from an already-fetched remote without changing the
# checkout.
# Called when a full git pull is not possible (dirty worktree,
# ff-only failure, wrong branch, etc.) but we still need fresh
# checksums and URLs so verified-installer checks don't break.
# Requires: git fetch origin main has already succeeded.
# ------------------------------------------------------------
_acfs_refresh_security_from_fetched_remote() {
    local source_ref=""
    if ! source_ref="$(update_bootstrap_git rev-parse --verify 'FETCH_HEAD^{commit}')" || [[ -z "$source_ref" ]]; then
        log_item "fail" "ACFS runtime" "unable to resolve fetched main"
        return 1
    fi
    update_bootstrap_handoff "$source_ref" "$@"
}

_acfs_remote_main_head() {
    update_bootstrap_git ls-remote --heads origin main 2>/dev/null | awk 'NR==1 { print $1 }'
}

# Describe what a real self-update would do, using only local objects and the
# remote head from ls-remote: no fetch, no ref updates, no working-tree change.
# The commit count is known only when origin/main's commit is already local.
_acfs_self_update_preview() {
    local local_head="$1"
    local remote_head="$2"
    local range="${local_head:0:12}..${remote_head:0:12}"
    local preview="" commit_count=""

    if update_bootstrap_git cat-file -e "${remote_head}^{commit}" 2>/dev/null; then
        if update_bootstrap_git merge-base --is-ancestor "$local_head" "$remote_head" 2>/dev/null; then
            commit_count="$(update_bootstrap_git rev-list --count "${local_head}..${remote_head}" 2>/dev/null || true)"
            preview="would fast-forward main $range (${commit_count:-?} commits)"
        elif update_bootstrap_git merge-base --is-ancestor "$remote_head" "$local_head" 2>/dev/null; then
            printf 'local main is ahead of origin/main (%s); nothing to pull\n' "${remote_head:0:12}"
            return 0
        else
            printf 'local main has diverged from origin/main (%s); the ff-only pull would fail\n' "${remote_head:0:12}"
            return 0
        fi
    else
        # Without origin/main's commit there is no way to tell a fast-forward
        # from a divergence, so do not promise one.
        preview="would fetch, then fast-forward main $range if possible (commit count unknown until fetched)"
    fi

    # The real run pulls over tracked local modifications only in our own
    # checkout, where it keeps copies of them.
    if [[ -n "$(update_bootstrap_git status --porcelain --untracked-files=no 2>/dev/null)" ]]; then
        if update_bootstrap_is_own_checkout; then
            preview+="; changed ACFS files would be replaced, with copies in backups/"
        else
            preview+="; tracked local modifications would block the pull"
        fi
    fi
    printf '%s; nothing fetched or pulled\n' "$preview"
}

# Keep the bootstrap inside this file: legacy deployers publish update.sh
# before they know about its new dependencies. Preparation never changes the
# active generation. Receipts are inert data, and interrupted generations stay
# private for diagnosis instead of replacing a working updater.
update_bootstrap_files() {
    local python_bin="" bash_bin="" git_bin=""
    python_bin="$(update_system_binary_path python3)" || return 127
    bash_bin="$(update_system_binary_path bash)" || return 127
    git_bin="$(update_system_binary_path git 2>/dev/null || true)"
    "$python_bin" -I - "$bash_bin" "$git_bin" "$@" <<'ACFS_UPDATE_BOOTSTRAP_PY'
import errno
import hashlib
import json
import os
import pwd
import re
import secrets
import stat
import subprocess
import sys

# The synchronous parent owns the update lock. A killed parent must not leave
# an orphaned preparation process retaining its inherited open description.
locked_home = None
try:
    inherited = os.fstat(9)
    if os.environ.get("_ACFS_UPDATE_LOCK_PID") and stat.S_ISDIR(inherited.st_mode):
        locked_home = (inherited.st_dev, inherited.st_ino)
    os.close(9)
except OSError as error:
    if error.errno != errno.EBADF:
        raise

BASH, GIT, action, *args = sys.argv[1:]
LEDGER = "scripts/generated/internal_checksums.sh"
REQUIRED = {
    "scripts/lib/update.sh", "scripts/lib/state.sh", "scripts/lib/progress.sh",
    "scripts/generated/manifest_index.sh", "scripts/lib/security.sh",
    "scripts/lib/logging.sh", "scripts/lib/github_api.sh", "scripts/lib/tools.sh",
    "scripts/lib/holds.sh", "scripts/lib/stack.sh", "scripts/lib/nightly_update.sh",
    "scripts/lib/apt_modules.sh",
    "scripts/lib/notify.sh", "checksums.yaml", "VERSION", "acfs.manifest.yaml",
}
FUNCTIONS = ("state_load_module_selection", "state_module_is_selected",
             "state_validate_module_selection_catalog")
FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
owners = {0, os.geteuid()}
target_uid, target_gid = os.geteuid(), os.getegid()
clean_env = {"PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "LC_ALL": "C", "NO_COLOR": "1"}

def fail(message):
    raise ValueError(message)

def absolute(path):
    if (not isinstance(path, str) or not path.startswith("/") or path.startswith("//") or path == "/"
            or os.path.normpath(path) != path or any(ord(c) < 32 for c in path)):
        fail("unsafe absolute path: " + repr(path))
    return path

def relative(path):
    if (not isinstance(path, str) or not re.fullmatch(r"[A-Za-z0-9_./-]+", path)
            or any(part in ("", ".", "..") for part in path.split("/"))):
        fail("unsafe runtime path: " + repr(path))
    return path

def check(info, path, directory=False, private=False):
    kind = stat.S_ISDIR if directory else stat.S_ISREG
    if not kind(info.st_mode) or info.st_uid not in owners or info.st_mode & 0o022:
        fail("unsafe ownership, permissions or type: " + path)
    if private and info.st_mode & 0o077:
        fail("runtime generation is not private: " + path)

def directory(path, *, private=False, check_ancestors=True, allow_root=False):
    if path != "/" or not allow_root:
        absolute(path)
    fd = os.open("/", FLAGS)
    try:
        parts = [] if path == "/" else path[1:].split("/")
        for i, part in enumerate(parts):
            child = os.open(part, FLAGS, dir_fd=fd)
            os.close(fd)
            fd = child
            info = os.fstat(fd)
            if check_ancestors and i < len(parts) - 1:
                # Trusted sticky temporary roots are allowed outside the
                # runtime boundary; other writable ancestors allow swaps.
                if info.st_uid not in owners or (info.st_mode & 0o022 and not info.st_mode & stat.S_ISVTX):
                    fail("unsafe runtime ancestor: " + "/".join(parts[:i + 1]))
        check(os.fstat(fd), path, directory=True, private=private)
        return fd
    except BaseException:
        os.close(fd)
        raise

def child_dir(parent, name, *, create=False):
    relative(name)
    if "/" in name:
        fail("expected one directory component")
    if create:
        try:
            os.mkdir(name, 0o700, dir_fd=parent)
            created = os.open(name, FLAGS, dir_fd=parent)
            os.fchown(created, target_uid, target_gid)
            os.fchmod(created, 0o700)
            os.close(created)
            os.fsync(parent)
        except FileExistsError:
            pass
    fd = os.open(name, FLAGS, dir_fd=parent)
    try:
        check(os.fstat(fd), name, directory=True)
        return fd
    except BaseException:
        os.close(fd)
        raise

def parent_fd(root, path, *, create=False):
    parts = relative(path).split("/")
    fd = os.dup(root)
    try:
        for part in parts[:-1]:
            child = child_dir(fd, part, create=create)
            os.close(fd)
            fd = child
        return fd, parts[-1]
    except BaseException:
        os.close(fd)
        raise

def read(root, path, bound=16 * 1024 * 1024, *, private=False, required_mode=None,
         literal_name=False):
    if literal_name:
        # Checkpoint basenames are operator-selected, not inventory paths.
        # Accept spaces while retaining the same dirfd/type/ownership checks.
        if (not path or path in (".", "..") or "/" in path
                or any(ord(c) < 32 for c in path)):
            fail("unsafe checkpoint filename")
        parent, name = os.dup(root), path
    else:
        parent, name = parent_fd(root, path)
    try:
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=parent)
        try:
            before = os.fstat(fd)
            check(before, path, private=private)
            if required_mode is not None and stat.S_IMODE(before.st_mode) != required_mode:
                fail("generation permission mismatch: " + path)
            if before.st_size > bound:
                fail("runtime input exceeds byte bound: " + path)
            with os.fdopen(os.dup(fd), "rb") as stream:
                data = stream.read(bound + 1)
            after = os.fstat(fd)
            linked = os.stat(name, dir_fd=parent, follow_symlinks=False)
            def identity(info):
                return (info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_gid,
                        info.st_size, info.st_mtime_ns, info.st_ctime_ns, info.st_nlink)
            if (len(data) > bound or identity(before) != identity(after)
                    or (after.st_dev, after.st_ino) != (linked.st_dev, linked.st_ino)):
                fail("runtime input changed while reading: " + path)
            return data
        finally:
            os.close(fd)
    finally:
        os.close(parent)

def write(root, path, data, mode=0o600):
    parent, name = parent_fd(root, path, create=True)
    try:
        fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC,
                     mode, dir_fd=parent)
        with os.fdopen(fd, "wb") as stream:
            os.fchown(stream.fileno(), target_uid, target_gid)
            os.fchmod(stream.fileno(), mode)
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.fsync(parent)
    finally:
        os.close(parent)

def digest(data):
    return hashlib.sha256(data).hexdigest()

def blob_digest(data, oid):
    if not isinstance(oid, str) or not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", oid):
        fail("invalid Git blob identity")
    return hashlib.new("sha1" if len(oid) == 40 else "sha256",
                       b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()

def check_store_binding():
    fd = directory(store_path, private=True)
    try:
        if (os.fstat(fd).st_dev, os.fstat(fd).st_ino) != (os.fstat(store_fd).st_dev, os.fstat(store_fd).st_ino):
            fail("runtime store changed during bootstrap")
    finally:
        os.close(fd)

def object_json(data, path):
    def pairs(items):
        result = {}
        for key, value in items:
            if key in result:
                fail("duplicate field " + key)
            result[key] = value
        return result
    try:
        value = json.loads(data, object_pairs_hook=pairs)
        if not isinstance(value, dict):
            fail("expected one JSON object")
    except ValueError as error:
        fail(path + " is not valid JSON: " + str(error))
    return value

def ledger_entries(data):
    if len(data) > 65536:
        fail("internal checksum ledger exceeds 64 KiB")
    result, phase = {}, "schema"
    lines = data.decode("utf-8").splitlines()
    if len(lines) > 256:
        fail("internal checksum ledger exceeds its line bound")
    for line in lines:
        if not line or line.startswith("#"):
            continue
        if phase == "schema" and line == "ACFS_INTERNAL_CHECKSUMS_SCHEMA=1":
            phase = "array"
        elif phase == "array" and line == "declare -gA ACFS_INTERNAL_CHECKSUMS=(":
            phase = "entries"
        elif phase == "entries" and line == ")":
            phase = "count"
        elif phase == "entries":
            match = re.fullmatch(r'  \[([A-Za-z0-9_./-]+)\]="([0-9a-f]{64})"', line)
            if not match or match[1] in result:
                fail("invalid or duplicate internal checksum entry")
            path = relative(match[1])
            if any(part.startswith(".") for part in path.split("/")):
                fail("internal checksum entry targets private metadata")
            result[path] = match[2]
        elif phase == "count" and line == "ACFS_INTERNAL_CHECKSUMS_COUNT=" + str(len(result)):
            phase = "done"
        else:
            fail("invalid internal checksum ledger grammar")
    if phase != "done" or not REQUIRED <= result.keys() or LEDGER in result:
        fail("internal checksum ledger is incomplete")
    return result

def syntax(path):
    result = subprocess.run([BASH, "--noprofile", "--norc", "-n", path], env=clean_env,
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                            stderr=subprocess.PIPE, timeout=30, close_fds=True)
    if result.returncode:
        fail("Bash syntax validation failed: " + path)

def checkpoint(path):
    absolute(path)
    try:
        fd = directory(os.path.dirname(path), allow_root=True)
    except FileNotFoundError:
        # The shared scope reader permits only an absent DEFAULT checkpoint.
        # A missing explicit checkpoint still fails its identity validation.
        return {"path": path, "sha256": None}
    try:
        try:
            data = read(fd, os.path.basename(path), 1024 * 1024, literal_name=True)
        except FileNotFoundError:
            return {"path": path, "sha256": None}
    finally:
        os.close(fd)
    state = object_json(data, path)
    if "schema_version" in state and (type(state["schema_version"]) is not int
                                      or state["schema_version"] not in (1, 2, 3)):
        fail("unsupported installation checkpoint schema")
    if "mode" in state and state["mode"] not in ("safe", "vibe"):
        fail("invalid installation checkpoint mode")
    return {"path": path, "sha256": digest(data)}

def custom_runtime(root, home, user, state_file=None):
    """Bind a non-default root to its account before any runtime mutation."""
    absolute(root)
    absolute(home)
    if root == home or home.startswith(root + "/"):
        fail("ACFS_HOME cannot contain the target home")
    account = pwd.getpwnam(user)
    owners.add(account.pw_uid)
    fd = directory(root)
    try:
        # The accepted checkpoint may be outside the runtime tree. Its exact
        # path is authority for both identity and scope, even when the root
        # contains a different checkpoint. All path components retain the same
        # no-follow and ownership checks as runtime-root state.json.
        state_file = absolute(state_file or os.environ.get("ACFS_STATE_FILE") or root + "/state.json")
        parent = directory(os.path.dirname(state_file), allow_root=True)
        try:
            state = object_json(read(parent, os.path.basename(state_file), 1024 * 1024, literal_name=True), state_file)
        finally:
            os.close(parent)
        if state.get("target_home") != home or state.get("target_user") != user:
            fail("custom ACFS_HOME checkpoint does not belong to the resolved target")
        if "schema_version" in state and (type(state["schema_version"]) is not int
                                           or state["schema_version"] not in (1, 2, 3)):
            fail("unsupported installation checkpoint schema")
        if "mode" in state and state["mode"] not in ("safe", "vibe"):
            fail("invalid installation checkpoint mode")
        if "module_selection" in state:
            selection = state["module_selection"]
            if (type(selection) is not dict or type(selection.get("schema_version")) is not int
                    or selection["schema_version"] != 1):
                fail("invalid custom ACFS_HOME module selection")
            selected = selection.get("selected_modules")
            requested = selection.get("requested_modules", [])
            def modules(value):
                return (type(value) is list and all(type(item) is str and
                        re.fullmatch(r"[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+", item)
                        for item in value) and len(value) == len(set(value)))
            if (not modules(selected) or not selected or not modules(requested)
                    or not set(requested).issubset(selected)):
                fail("invalid custom ACFS_HOME module selection")
        return fd
    except BaseException:
        os.close(fd)
        raise

def inspect_generation(path):
    absolute(path)
    name = os.path.basename(path)
    if os.path.dirname(path) != store_path or not re.fullmatch(r"generation-[0-9a-f]{12}-[0-9a-f]{24}", name):
        fail("generation is outside the target runtime store")
    fd = child_dir(store_fd, name)
    check(os.fstat(fd), path, directory=True, private=True)
    try:
        receipt = object_json(read(fd, ".bootstrap.json", 131072, private=True, required_mode=0o600),
                              path + "/.bootstrap.json")
        if (type(receipt.get("schema")) is not int or receipt["schema"] != 1
                or receipt.get("target_home") != home or receipt.get("target_user") != user
                or receipt.get("acfs_home", home + "/.acfs") != runtime_root
                or not isinstance(receipt.get("files"), dict) or not isinstance(receipt.get("ref"), str)
                or not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", receipt["ref"])):
            fail("generation receipt does not match the target identity")
        absolute(receipt.get("repo"))
        expected = ledger_entries(read(fd, LEDGER, 65536, private=True))
        inventory = receipt["files"]
        if inventory.keys() != (expected.keys() | {LEDGER}):
            fail("generation receipt has an incomplete inventory")
        total = 0
        for path, entry in inventory.items():
            if not isinstance(entry, dict) or entry.get("git_mode") not in ("100644", "100755"):
                fail("generation source mode mismatch: " + path)
            data = read(fd, path, private=True,
                        required_mode=0o700 if entry["git_mode"] == "100755" else 0o600)
            total += len(data)
            if (total > 64 * 1024 * 1024 or entry.get("sha256") != digest(data)
                    or (path != LEDGER and entry["sha256"] != expected[path])):
                fail("generation digest or mode mismatch: " + path)
            oid = entry.get("blob", "")
            if blob_digest(data, oid) != oid:
                fail("generation Git blob mismatch: " + path)
        actual = set()
        for base, directories, files, walk_fd in os.fwalk(".", dir_fd=fd, follow_symlinks=False):
            check(os.fstat(walk_fd), base, directory=True, private=True)
            for child in directories:
                check(os.stat(child, dir_fd=walk_fd, follow_symlinks=False), child,
                      directory=True, private=True)
            actual.update(os.path.normpath(os.path.join(base, child)) for child in files)
        if actual != inventory.keys() | {".bootstrap.json"}:
            fail("generation contains unexpected runtime files")
        return receipt
    finally:
        os.close(fd)

def entry_parent(*, create=False):
    fd = os.dup(acfs_fd)
    try:
        for component in ("scripts", "lib"):
            try:
                child = child_dir(fd, component, create=create)
            except FileNotFoundError:
                os.close(fd)
                return None
            os.close(fd)
            fd = child
        try:
            read(fd, "update.sh")
        except FileNotFoundError:
            pass
        return fd
    except BaseException:
        os.close(fd)
        raise

try:
    if action == "runtime-root":
        root, home, user = args
        fd = custom_runtime(root, home, user)
        os.close(fd)
        print(root)
        sys.exit(0)
    if action == "checkpoint":
        path, user = args
        # Root maintaining another account reads that account's checkpoint
        # below a home the account itself owns. Unknown accounts own nothing.
        try:
            owners.add(pwd.getpwnam(user).pw_uid)
        except KeyError:
            pass
        checkpoint(path)
        sys.exit(0)
    if action == "local":
        root = absolute(args[0])
        fd = directory(root, check_ancestors=False)
        missing = []
        for path in ("scripts/lib/state.sh", "scripts/lib/progress.sh", "scripts/generated/manifest_index.sh"):
            try:
                data = read(fd, path)
            except FileNotFoundError:
                missing.append(path)
                continue
            syntax(root + "/" + path)
            if path.endswith("/state.sh"):
                text = data.decode("utf-8")
                missing.extend(path + ": " + name for name in FUNCTIONS
                               if not re.search(r"^" + name + r"\(\)\s*\{", text, re.M))
        os.close(fd)
        if missing:
            print("ACFS bootstrap: missing/outdated dependencies: " + ", ".join(missing), file=sys.stderr)
            sys.exit(2)
        sys.exit(0)
    if action == "prepare":
        repo, ref, home, user, state_file = args
    elif action in ("inspect", "activate", "entry-check", "entry"):
        generation, home, user, *extra = args
        if action == "activate":
            state_file, = extra
    elif action == "current":
        home, user = args
    else:
        fail("unknown bootstrap operation")
    absolute(home)
    account = pwd.getpwnam(user)
    target_uid, target_gid = account.pw_uid, account.pw_gid
    if os.geteuid() != target_uid:
        # The public wrapper switches to the installed account first. Never
        # execute a target-writable generation as a more privileged account.
        fail("run runtime recovery as the installed account, not another user or root")
    owners.add(target_uid)
    home_fd = directory(home)
    if locked_home is not None and locked_home != (os.fstat(home_fd).st_dev, os.fstat(home_fd).st_ino):
        fail("bootstrap target home no longer matches the held update lock")
    runtime_root = absolute(os.environ.get("ACFS_HOME") or home + "/.acfs")
    if runtime_root == home + "/.acfs":
        try:
            acfs_fd = child_dir(home_fd, ".acfs", create=action == "prepare")
        except FileNotFoundError:
            if action == "current":
                sys.exit(3)
            raise
    else:
        selected_state = state_file if action in ("prepare", "activate") else None
        acfs_fd = custom_runtime(runtime_root, home, user, selected_state)
    store_path = runtime_root + "/.update-runtime"
    try:
        store_fd = child_dir(acfs_fd, ".update-runtime", create=action == "prepare")
    except FileNotFoundError:
        if action == "current":
            sys.exit(3)
        raise
    check(os.fstat(store_fd), store_path, directory=True, private=True)
    if action == "current":
        try:
            pointer = object_json(read(store_fd, "current", 4096, private=True), store_path + "/current")
        except FileNotFoundError:
            sys.exit(3)
        if (set(pointer) != {"schema", "generation"} or type(pointer["schema"]) is not int
                or pointer["schema"] != 1):
            fail("invalid current-generation receipt")
        generation = store_path + "/" + relative(pointer["generation"])
        inspect_generation(generation)
        check_store_binding()
        print(generation)
    elif action == "prepare":
        absolute(repo)
        if not GIT:
            fail("system Git is required to prepare an authenticated runtime")
        if not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", ref):
            fail("bootstrap requires one immutable commit ID")
        repo_fd = directory(repo)
        git_fd = child_dir(repo_fd, ".git")
        git_env = dict(clean_env, GIT_NO_REPLACE_OBJECTS="1", GIT_CONFIG_NOSYSTEM="1",
                       GIT_CONFIG_GLOBAL="/dev/null", GIT_OPTIONAL_LOCKS="0")
        def git(*command):
            result = subprocess.run([GIT, "--no-replace-objects", "-c", "core.fsmonitor=false",
                                     "--git-dir=/proc/self/fd/" + str(git_fd), *command],
                                    env=git_env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                    stderr=subprocess.PIPE, pass_fds=(git_fd,), timeout=30)
            if result.returncode:
                fail("cannot read immutable Git source for " + command[-1])
            return result.stdout
        if git("rev-parse", "--verify", ref + "^{commit}").decode().strip() != ref:
            fail("source revision is not the requested commit")
        def blob(path):
            relative(path)
            tree = git("ls-tree", "-z", ref, "--", path)
            match = re.fullmatch(rb"(100644|100755) blob ([0-9a-f]{40}|[0-9a-f]{64})\t" + re.escape(path.encode()) + rb"\0", tree)
            if not match:
                fail("missing or nonregular Git source: " + path)
            mode, oid = (part.decode() for part in match.groups())
            size = int(git("cat-file", "-s", oid))
            if not 0 <= size <= 16 * 1024 * 1024:
                fail("Git source exceeds byte bound: " + path)
            data = git("cat-file", "blob", oid)
            if len(data) != size or blob_digest(data, oid) != oid:
                fail("Git source changed: " + path)
            return data, {"sha256": digest(data), "blob": oid, "git_mode": mode}
        ledger, ledger_info = blob(LEDGER)
        expected = ledger_entries(ledger)
        saved_checkpoint = checkpoint(state_file)
        name = "generation-" + ref[:12] + "-" + secrets.token_hex(12)
        stage_fd = child_dir(store_fd, name, create=True)
        generation = store_path + "/" + name
        write(stage_fd, LEDGER, ledger)
        inventory = {LEDGER: ledger_info}
        total = len(ledger)
        for path, expected_hash in expected.items():
            data, entry = blob(path)
            total += len(data)
            if total > 64 * 1024 * 1024 or entry["sha256"] != expected_hash:
                fail("internal checksum mismatch or bundle too large: " + path)
            write(stage_fd, path, data, 0o700 if entry["git_mode"] == "100755" else 0o600)
            inventory[path] = entry
            if path.endswith(".sh"):
                syntax(generation + "/" + path)
        probe_env = dict(clean_env, HOME=home, TARGET_HOME=home, ACFS_HOME=runtime_root, ACFS_STATE_FILE=state_file,
                         ACFS_BOOTSTRAP_PROBE="1")
        probe = r'''
exec 9<&-
source "$1/scripts/lib/update.sh"
if ! declare -F update_bootstrap_admit >/dev/null || ! declare -F update_bootstrap_files >/dev/null; then
    printf '%s\n' 'Source revision lacks the complete updater bootstrap protocol' >&2
    exit 1
fi
BOOTSTRAP_PROBE_HOME="$2" BOOTSTRAP_PROBE_USER="$3"
update_target_user() { printf '%s\n' "$BOOTSTRAP_PROBE_USER"; }
update_target_home() { [[ "$1" == "$BOOTSTRAP_PROBE_USER" ]] && printf '%s\n' "$BOOTSTRAP_PROBE_HOME"; }
HOME="$2" TARGET_HOME="$2" TARGET_USER="$3" ACFS_REPO_ROOT="$1"
update_load_module_selection
'''
        result = subprocess.run([BASH, "--noprofile", "--norc", "-c", probe, "bootstrap",
                                 generation, home, user], env=probe_env, stdin=subprocess.DEVNULL,
                                stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, close_fds=True, timeout=30)
        if result.returncode:
            fail("candidate scope validation failed: " + result.stderr.decode("utf-8", "replace")[:4096].strip())
        if checkpoint(state_file) != saved_checkpoint:
            fail("checkpoint changed during bootstrap preparation")
        receipt = {"schema": 1, "ref": ref, "repo": repo, "target_home": home, "acfs_home": runtime_root,
                   "target_user": user, "checkpoint": saved_checkpoint, "files": inventory}
        write(stage_fd, ".bootstrap.json", json.dumps(receipt, sort_keys=True).encode() + b"\n")
        os.fsync(stage_fd)
        os.fsync(store_fd)
        inspect_generation(generation)
        check_store_binding()
        print(generation)
    else:
        receipt = inspect_generation(generation)
        if action == "inspect":
            check_store_binding()
            print(receipt["repo"])
            print(receipt["ref"])
        elif action in ("entry-check", "entry"):
            parent = entry_parent(create=action == "entry")
            if action == "entry":
                pointer = object_json(read(store_fd, "current", 4096, private=True), store_path + "/current")
                if pointer != {"schema": 1, "generation": os.path.basename(generation)}:
                    fail("activate the verified generation before publishing its entrypoint")
                saved = receipt.get("checkpoint", {})
                if checkpoint(saved.get("path")) != saved:
                    fail("checkpoint changed before entrypoint publication")
                generation_fd = child_dir(store_fd, os.path.basename(generation))
                data = read(generation_fd, "scripts/lib/update.sh", private=True)
                if digest(data) != receipt["files"]["scripts/lib/update.sh"]["sha256"]:
                    fail("candidate updater changed before entrypoint publication")
                temporary = ".acfs-bootstrap-entry-" + secrets.token_hex(12)
                write(parent, temporary, data, 0o755)
                check_store_binding()
                current_parent = entry_parent()
                if current_parent is None or (os.fstat(parent).st_dev, os.fstat(parent).st_ino) != (
                        os.fstat(current_parent).st_dev, os.fstat(current_parent).st_ino):
                    fail("entrypoint directory changed before publication")
                os.replace(temporary, "update.sh", src_dir_fd=parent, dst_dir_fd=parent)
                os.fsync(parent)
            if parent is not None:
                os.close(parent)
        else:
            if checkpoint(state_file) != receipt.get("checkpoint"):
                fail("checkpoint changed since bootstrap preparation; previous runtime retained")
            try:
                read(store_fd, "current", 4096, private=True)
            except FileNotFoundError:
                pass
            temporary = ".current-" + secrets.token_hex(12)
            pointer = {"schema": 1, "generation": os.path.basename(generation)}
            write(store_fd, temporary, json.dumps(pointer, sort_keys=True).encode() + b"\n")
            check_store_binding()
            os.replace(temporary, "current", src_dir_fd=store_fd, dst_dir_fd=store_fd)
            os.fsync(store_fd)
except (OSError, ValueError, KeyError, IndexError, TypeError, UnicodeError, subprocess.SubprocessError) as error:
    print("ACFS bootstrap: " + str(error), file=sys.stderr)
    sys.exit(1)
ACFS_UPDATE_BOOTSTRAP_PY
}

# Never let inherited Git selectors, replacement objects, hooks or maintenance
# redirect a pinned deployment or keep the updater's lock alive in a child.
update_git_at() (
    local root="$1" name="" git_bin=""
    shift
    exec 9<&-
    for name in "${!GIT_@}"; do unset "$name"; done
    git_bin="$(update_system_binary_path git)" || return 127
    export GIT_NO_REPLACE_OBJECTS=1 GIT_OPTIONAL_LOCKS=0
    "$git_bin" --no-replace-objects -C "$root" \
        -c core.fsmonitor=false -c core.hooksPath=/dev/null \
        -c maintenance.auto=false -c gc.auto=0 "$@"
)

update_bootstrap_git() {
    update_git_at "$ACFS_REPO_ROOT" "$@"
}

# A website install has no Git checkout: ACFS_REPO_ROOT is then the runtime
# folder itself (~/.acfs), and the ACFS files in it are ours to update. A
# folder without Git anywhere else may be somebody's own copy of the
# repository, so that one changes only with --bootstrap-self-update.
update_bootstrap_is_runtime_root() {
    local acfs_home=""
    acfs_home="$(update_runtime_acfs_home 2>/dev/null)" || return 1
    [[ -n "$acfs_home" && "$ACFS_REPO_ROOT" -ef "$acfs_home" ]]
}

update_bootstrap_may_take_over() {
    [[ "$BOOTSTRAP_SELF_UPDATE" == "true" ]] || update_bootstrap_is_runtime_root
}

# The updater turns the runtime folder into a checkout without an upstream
# branch. A clone made by hand has one, and its local edits stay in place.
update_bootstrap_is_own_checkout() {
    update_bootstrap_is_runtime_root &&
        ! update_bootstrap_git config --local --get branch.main.remote >/dev/null
}

# Put the checkout at REVISION, after copying every file whose content would
# be lost to backups/. HEAD is empty while the folder has no commit yet.
update_bootstrap_replace_files() {
    local revision="$1" head="${2:-}" listed="" added="" entry="" path="" stored="" file="" backup="" index=0
    local -a paths=() files=() hashes=() changed=()
    local -A blobs=()
    listed="$(update_bootstrap_git -c core.quotePath=false ls-tree -r "$revision")" || return 1
    while IFS= read -r entry; do
        path="${entry#*$'\t'}"
        entry="${entry%%$'\t'*}"
        [[ -n "$path" ]] || continue
        blobs["$path"]="${entry##* }"
        paths+=("$path")
    done <<< "$listed"
    if [[ -n "$head" ]]; then
        # Changed since the commit, or in the way of a file the update adds.
        listed="$(update_bootstrap_git -c core.quotePath=false diff --no-renames --name-only "$head")" || return 1
        added="$(update_bootstrap_git -c core.quotePath=false diff --no-renames --name-only \
            --diff-filter=A "$head" "$revision")" || return 1
        mapfile -t paths <<< "$listed"$'\n'"$added"
    else
        # Deployed from acfs/ in the repository, and the files people edit.
        paths+=(zsh/acfs.zshrc zsh/p10k.zsh tmux/tmux.conf)
    fi
    for path in "${paths[@]}"; do
        file="$ACFS_REPO_ROOT/$path"
        if [[ -z "$path" ]]; then
            continue
        elif [[ -f "$file" && ! -L "$file" ]]; then
            files+=("$path")
        elif [[ -e "$file" || -L "$file" ]]; then
            changed+=("$path")
        fi
    done
    if [[ "${#files[@]}" -gt 0 ]]; then
        listed="$(printf '%s\n' "${files[@]}" | update_bootstrap_git hash-object --no-filters --stdin-paths)" || return 1
        mapfile -t hashes <<< "$listed"
        for index in "${!files[@]}"; do
            stored="${files[index]}"
            case "$stored" in zsh/*|tmux/*) stored="acfs/$stored" ;; esac
            [[ "${hashes[index]:-}" == "${blobs["$stored"]:-missing}" ]] || changed+=("${files[index]}")
        done
    fi
    for path in "${changed[@]}"; do
        file="$ACFS_REPO_ROOT/$path"
        if [[ -z "$backup" ]]; then
            backup="$ACFS_REPO_ROOT/backups/acfs-files-$(date +%Y%m%d-%H%M%S)"
            (umask 077 && mkdir -p -- "${backup%/*}" && mkdir -- "$backup") || return 1
        fi
        if ! mkdir -p -- "$(dirname -- "$backup/$path")" || ! cp -a -- "$file" "$backup/$path"; then
            echo "Cannot save $file before replacing it; ACFS files left as they were" >&2
            return 1
        fi
    done
    if ! update_bootstrap_git checkout --quiet -f -B main "$revision"; then
        [[ -z "$backup" ]] || echo "The ACFS files from before this update are in $backup" >&2
        return 1
    fi
    [[ -z "$backup" ]] || log_item "info" "ACFS files" "${#changed[@]} differed from the new version; the old ones are in $backup"
}

update_bootstrap_fetch_revision() {
    local origin="" revision=""
    local -a depth=()
    if [[ ! -d "$ACFS_REPO_ROOT/.git" ]]; then
        echo "Recovery requires a current ACFS Git checkout; run its scripts/lib/update.sh --repair-runtime --yes as the installed account" >&2
        return 1
    fi
    # get-url applies insteadOf: a canonical-looking raw config value is not
    # proof that Git will contact the expected authenticated remote.
    origin="$(update_bootstrap_git remote get-url origin)" || return 1
    if ! is_expected_acfs_origin_url "$origin"; then
        echo "Refusing ACFS bootstrap from unexpected origin: $(acfs_strip_url_userinfo "$origin")" >&2
        return 1
    fi
    # One commit is about 12 MB and the whole history over 180. Later fetches
    # start from this commit, so a fast-forward still works.
    update_bootstrap_git rev-parse --verify --quiet HEAD >/dev/null || depth=(--depth 1)
    update_bootstrap_git -c fetch.fsckObjects=true fetch --quiet "${depth[@]}" origin main || return 1
    revision="$(update_bootstrap_git rev-parse --verify 'FETCH_HEAD^{commit}')" || return 1
    [[ "$revision" =~ ^[0-9a-f]{40}$|^[0-9a-f]{64}$ ]] || return 1
    printf '%s\n' "$revision"
}

update_bootstrap_use() {
    local generation="$1" target_home="$2" target_user="$3" receipt=""
    local -a fields=()
    receipt="$(exec 9<&-; update_bootstrap_files inspect "$generation" "$target_home" "$target_user")" || return 1
    mapfile -t fields <<< "$receipt"
    [[ "${#fields[@]}" == 2 ]] || return 1
    ACFS_REPO_ROOT="${fields[0]}"
    _ACFS_BOOTSTRAP_ROOT="$generation"
    _ACFS_BOOTSTRAP_REF="${fields[1]}"
    _ACFS_RUNTIME_SOURCE_REF="$_ACFS_BOOTSTRAP_REF"
    _UPDATE_STATE_LIBRARY="$generation/scripts/lib/state.sh"
    _UPDATE_MANIFEST_INDEX="$generation/scripts/generated/manifest_index.sh"
    ACFS_VERSION="$(cat "$generation/VERSION")"
    ACFS_VERSION_DISPLAY="v${ACFS_VERSION}+${_ACFS_BOOTSTRAP_REF:0:7}"
}

update_bootstrap_exec() {
    local generation="$1" target_home="$2" target_user="$3" bash_bin="" acfs_home=""
    shift 3
    acfs_home="$(update_runtime_acfs_home)" || return 1
    update_bootstrap_use "$generation" "$target_home" "$target_user" || return 1
    _acfs_update_acquire_lock "$target_home" || return $?
    bash_bin="$(update_system_binary_path bash)" || return 127
    # Freeze the same resolved installation across exec. Preserve an empty
    # TARGET_USER: resolving it anew via passwd would discard an explicit HOME.
    export HOME="$target_home" TARGET_HOME="$target_home" TARGET_USER="${TARGET_USER:-}"
    export ACFS_HOME="$acfs_home" ACFS_REPO_ROOT
    export ACFS_STATE_FILE="${ACFS_STATE_FILE:-$acfs_home/state.json}"
    export _ACFS_UPDATE_HANDOFF_PID="$BASHPID" ACFS_SELF_UPDATE_DONE=true
    exec "$bash_bin" "$generation/scripts/lib/update.sh" "$@"
}

update_bootstrap_entry_is_tracked() {
    local acfs_home=""
    acfs_home="$(update_runtime_acfs_home)" || return 1
    update_git_at "$acfs_home" ls-files --error-unmatch -- scripts/lib/update.sh >/dev/null 2>&1
}

update_bootstrap_advance_checkout() {
    local revision="$1" head="" branch="" dirty=""
    head="$(update_bootstrap_git rev-parse --verify HEAD 2>/dev/null || true)"
    if [[ -z "$head" ]]; then
        update_bootstrap_may_take_over || return 0
        # Reached only after the complete new runtime has been prepared.
        update_bootstrap_replace_files "$revision"
        return $?
    fi
    branch="$(update_bootstrap_git branch --show-current)" || return 1
    # Running the installer again rewrites files in our own checkout. Treating
    # that as somebody's edits would leave them behind on every later update.
    if [[ "$branch" == main ]] && update_bootstrap_is_own_checkout &&
        update_bootstrap_git merge-base --is-ancestor "$head" "$revision"; then
        update_bootstrap_replace_files "$revision" "$head"
        return $?
    fi
    dirty="$(update_bootstrap_git status --porcelain --untracked-files=no)" || return 1
    if [[ "$branch" == main && -z "$dirty" ]]; then
        if ! update_bootstrap_git merge --ff-only "$revision" >&2; then
            log_item "warn" "ACFS checkout" "cannot fast-forward; using the verified runtime without replacing tracked files"
        fi
    else
        log_item "warn" "ACFS checkout" "preserving branch and tracked modifications; using the verified runtime"
    fi
}

update_bootstrap_entry_ready() {
    local generation="$1" target_home="$2" target_user="$3" acfs_home=""
    acfs_home="$(update_runtime_acfs_home)" || return 1
    update_bootstrap_files entry-check "$generation" "$target_home" "$target_user" || return 1
    if update_bootstrap_entry_is_tracked "$target_home"; then
        # A self-managed checkout cannot receive an independent file copy.
        # Either its safe fast-forward installed this protocol, or an existing
        # protocol entry can dispatch into the verified generation.
        if ! grep -Fqx 'update_bootstrap_admit() {' "$acfs_home/scripts/lib/update.sh"; then
            echo "Tracked legacy updater cannot dispatch the repaired runtime; reconcile the checkout on main and retry --repair-runtime" >&2
            return 1
        fi
    fi
}

update_bootstrap_publish_entry() {
    local generation="$1" target_home="$2" target_user="$3"
    if ! update_bootstrap_entry_is_tracked "$target_home"; then
        update_bootstrap_files entry "$generation" "$target_home" "$target_user" || return 1
    fi
}

update_bootstrap_prepare_handoff() {
    local revision="$1" target_home="$2" target_user="$3" generation="" state_file="" acfs_home=""
    acfs_home="$(update_runtime_acfs_home)" || return 1
    export ACFS_HOME="$acfs_home"
    state_file="${ACFS_STATE_FILE:-$acfs_home/state.json}"
    # Bash's command-substitution wrapper must release its inherited copy too;
    # closing only Python's descriptor leaves an orphan shell holding the lock.
    generation="$(exec 9<&-; update_bootstrap_files prepare "$ACFS_REPO_ROOT" "$revision" \
        "$target_home" "$target_user" "$state_file")" || return 1
    # Check publication paths before advancing even a clean checkout.
    update_bootstrap_files entry-check "$generation" "$target_home" "$target_user" || return 1
    _acfs_update_acquire_lock "$target_home" || return $?
    update_bootstrap_advance_checkout "$revision" || return 1
    update_bootstrap_entry_ready "$generation" "$target_home" "$target_user" || return 1
    _acfs_update_acquire_lock "$target_home" || return $?
    update_bootstrap_files activate "$generation" "$target_home" "$target_user" "$state_file" || return 1
    update_bootstrap_publish_entry "$generation" "$target_home" "$target_user" || return 1
    _ACFS_PREPARED_GENERATION="$generation"
}

update_bootstrap_handoff() {
    local revision="$1" target_user="" target_home=""
    shift
    target_user="$(update_target_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    _acfs_update_acquire_lock "$target_home" || return $?
    if [[ "$_ACFS_BOOTSTRAP_REF" == "$revision" && -n "$_ACFS_BOOTSTRAP_ROOT" ]]; then
        sync_acfs_deployed "$revision" || return $?
        sync_acfs_global_wrapper "$revision" || return $?
        sync_acfs_global_command_links
        return 0
    fi
    if ! update_bootstrap_prepare_handoff "$revision" "$target_home" "$target_user"; then
        echo "ACFS itself could not be updated. To update only your tools: acfs update --no-self-update" >&2
        return 1
    fi
    update_bootstrap_exec "$_ACFS_PREPARED_GENERATION" "$target_home" "$target_user" "$@"
}

update_bootstrap_repair() {
    local target_home="$1" target_user="$2" revision=""
    shift 2
    if [[ "$DRY_RUN" == "true" ]]; then
        printf 'Would prepare and validate a complete ACFS runtime for %s; no files changed or fetched.\n' "$target_home"
        return 0
    fi
    _acfs_update_acquire_lock "$target_home" || return $?
    revision="$(exec 9<&-; update_bootstrap_fetch_revision)" || return 1
    update_bootstrap_prepare_handoff "$revision" "$target_home" "$target_user" || return 1
    if [[ "$REPAIR_RUNTIME" == "true" ]]; then
        printf 'ACFS runtime repaired at %s for %s. Checkpoint preserved; run acfs update --yes to resume scoped updates.\n' "$revision" "$target_home"
        return 0
    fi
    update_bootstrap_exec "$_ACFS_PREPARED_GENERATION" "$target_home" "$target_user" "$@"
}

# This admission path must remain independent of state.sh. In particular an
# older deployer can publish this updater before deploying its new reader.
update_bootstrap_admit() {
    local target_user="" target_home="" generation="" running_root="" rc=0 bash_bin="" acfs_home=""
    if ! update_system_binary_path python3 >/dev/null 2>&1; then
        printf '%s\n' 'ACFS update requires system Python 3 to validate the runtime and saved scope.' \
            'On Debian/Ubuntu, reinstall python3-minimal and its default python3.X-minimal dependency with apt. Find the version with: apt-cache depends python3-minimal' \
            'On Arch, restore it with: sudo pacman -Syu python. Then rerun acfs update.' >&2
        return 127
    fi
    target_user="$(update_target_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    acfs_home="$(update_runtime_acfs_home)" || return 1
    export ACFS_HOME="$acfs_home"
    running_root="$(cd "$SCRIPT_DIR/../.." && pwd -P)" || return 1
    # Every bootstrap check below refuses group-writable runtime code, so the
    # repair at the end of sync_acfs_deployed never ran on an installation a
    # umask-0002 shell left at 664/775. Apply that same owned, private-group
    # repair first; anything it refuses is still refused below. Diagnostics
    # run unlocked and stay read-only.
    if [[ "$CHECK_RUNTIME" != "true" ]]; then
        update_normalize_runtime_modes "$acfs_home"
    fi
    if [[ "$REPAIR_RUNTIME" == "true" ]]; then
        update_bootstrap_repair "$target_home" "$target_user" "$@"
        return $?
    fi
    if [[ -e "$acfs_home/.update-runtime/current" || -L "$acfs_home/.update-runtime/current" ]]; then
        generation="$(exec 9<&-; update_bootstrap_files current "$target_home" "$target_user")" || return 1
        update_bootstrap_use "$generation" "$target_home" "$target_user" || return 1
        if [[ "$CHECK_RUNTIME" == "true" ]]; then
            printf 'ACFS runtime verified: %s (%s)\n' "$generation" "$_ACFS_BOOTSTRAP_REF"
            return 0
        fi
        if [[ "$running_root" != "$generation" ]]; then
            _acfs_update_acquire_lock "$target_home" || return $?
            bash_bin="$(update_system_binary_path bash)" || return 127
            export HOME="$target_home" TARGET_HOME="$target_home" TARGET_USER="${TARGET_USER:-}"
            export ACFS_HOME="$acfs_home" ACFS_REPO_ROOT
            export ACFS_STATE_FILE="${ACFS_STATE_FILE:-$acfs_home/state.json}"
            # A routine dispatch must still fetch on this invocation. Only a
            # validated preparation in this same PID may suppress that fetch.
            unset _ACFS_UPDATE_HANDOFF_PID
            export ACFS_SELF_UPDATE_DONE=false
            exec "$bash_bin" "$generation/scripts/lib/update.sh" "$@"
        fi
        if [[ "${_ACFS_UPDATE_HANDOFF_PID:-}" != "$BASHPID" ]]; then
            ACFS_SELF_UPDATE_DONE=false
        fi
        return 0
    fi
    if [[ "$CHECK_RUNTIME" == "true" ]]; then
        # A diagnostic run from a healthy checkout must inspect the deployed
        # installation, not accidentally report its own adjacent libraries.
        update_bootstrap_files local "$acfs_home" || return $?
        printf 'ACFS deployed module-selection libraries are available; no activated runtime generation.\n'
        return 0
    fi
    if update_bootstrap_files local "$running_root"; then
        ACFS_SELF_UPDATE_DONE=false
        return 0
    else
        rc=$?
    fi
    [[ "$rc" == 2 ]] || return "$rc"
    if [[ "$UPDATE_SELF" != "true" || "$DRY_RUN" == "true" ]]; then
        echo "Incomplete updater dependencies; run --repair-runtime --yes from a current ACFS checkout" >&2
        return 1
    fi
    update_bootstrap_repair "$target_home" "$target_user" "$@"
}

# ------------------------------------------------------------
# Self-Update: Update ACFS itself before anything else
# ------------------------------------------------------------
# This ensures users always have the latest update logic,
# security fixes, and new tool definitions.
# ------------------------------------------------------------
update_acfs_self() {
    log_section "ACFS Self-Update"
    if [[ "$UPDATE_SELF" != "true" ]]; then
        log_item "skip" "ACFS self-update" "disabled via --no-self-update"
        return 0
    fi
    # Admission validates the receipt and the same-process handoff before
    # accepting this marker. An environment variable alone cannot skip work.
    if [[ "$ACFS_SELF_UPDATE_DONE" == "true" && -n "$_ACFS_BOOTSTRAP_REF" ]]; then
        log_item "info" "ACFS self-update" "verified runtime active at $_ACFS_BOOTSTRAP_REF"
        sync_acfs_deployed "$_ACFS_BOOTSTRAP_REF" || return $?
        sync_acfs_global_wrapper "$_ACFS_BOOTSTRAP_REF" || return $?
        sync_acfs_global_command_links
        return 0
    fi

    local origin_url="" local_head="" remote_head=""
    if [[ -d "$ACFS_REPO_ROOT/.git" ]]; then
        local_head="$(update_bootstrap_git rev-parse --verify HEAD 2>/dev/null || true)"
        origin_url="$(update_bootstrap_git remote get-url origin 2>/dev/null || true)"
    fi
    if [[ -n "$local_head$origin_url" ]] && ! is_expected_acfs_origin_url "$origin_url"; then
        log_item "warn" "ACFS self-update" "unexpected origin remote: $(acfs_strip_url_userinfo "$origin_url")"
        # Git can send GitHub's address to a mirror (url.<base>.insteadOf).
        # ACFS never updates itself from one, but a website install that has
        # not downloaded ACFS yet still gets its tools.
        if [[ -z "$local_head" && "$BOOTSTRAP_SELF_UPDATE" != "true" ]] && update_bootstrap_is_runtime_root; then
            return 0
        fi
        return 1
    fi
    if [[ -z "$local_head" ]]; then
        # Never downloaded, a first download that did not finish, or a
        # checkout that Git will not read for another account.
        if [[ ! -O "$ACFS_REPO_ROOT" ]]; then
            log_item "skip" "ACFS self-update" "only the account that owns $ACFS_REPO_ROOT can update ACFS itself; run acfs update from that account"
            return 0
        fi
        if [[ -e "$ACFS_REPO_ROOT/.git" && ! -d "$ACFS_REPO_ROOT/.git" ]] || ! update_bootstrap_may_take_over; then
            log_item "skip" "ACFS self-update" \
                "$ACFS_REPO_ROOT is not a complete Git checkout. To make it one, run once: acfs update --bootstrap-self-update (replaces the ACFS files there; copies of the old ones go to backups/)"
            return 0
        fi
        if update_is_read_only_mode; then
            log_item "skip" "ACFS self-update" "dry-run: would download the current ACFS and replace its files in $ACFS_REPO_ROOT, keeping copies of the old ones"
            return 0
        fi
        log_item "run" "Downloading ACFS itself from GitHub"
        [[ -d "$ACFS_REPO_ROOT/.git" ]] || update_bootstrap_git init --quiet -b main || return 1
        [[ -n "$origin_url" ]] ||
            update_bootstrap_git remote add origin "https://github.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}.git" || return 1
    fi

    if update_is_read_only_mode; then
        remote_head="$(exec 9<&-; _acfs_remote_main_head)"
        if [[ -z "$remote_head" ]]; then
            log_item "skip" "ACFS self-update" "dry-run: would prepare and validate the fetched runtime before changing the checkout"
            return 0
        fi
        if [[ "$local_head" == "$remote_head" ]]; then
            log_item "ok" "ACFS $ACFS_VERSION_DISPLAY" "already up to date"
        else
            log_item "skip" "ACFS self-update" \
                "dry-run: $(_acfs_self_update_preview "$local_head" "$remote_head")"
        fi
        return 0
    fi
    if ! remote_head="$(exec 9<&-; update_bootstrap_fetch_revision)"; then
        # Without a checkout yet, a failed download must not block the tools.
        [[ -z "$local_head" && "$BOOTSTRAP_SELF_UPDATE" != "true" ]] || return 1
        log_item "warn" "ACFS self-update" "could not download ACFS from GitHub; updating your tools with the installed version. The next acfs update tries again"
        return 0
    fi
    update_bootstrap_handoff "$remote_head" "$@"
}

# Prevent needrestart from hanging apt on Ubuntu 22.04+. The apt hook
# /usr/lib/needrestart/apt-pinvoke prompts interactively even when
# NEEDRESTART_SUSPEND=1 is exported, because sudo strips the env var before
# reaching the hook. Disabling the hook executable is the bulletproof fix —
# matches install.sh::prepare_apt_for_installers, as does the lock timeout: the
# tools' own installers call apt-get without our options, and it gives up at once
# while Ubuntu's daily unattended upgrade holds the package lock.
update_prepare_apt_for_installers() {
    local apt_hook="/usr/lib/needrestart/apt-pinvoke"
    local nr_conf_dir="/etc/needrestart/conf.d"
    local nr_conf_file="$nr_conf_dir/50-acfs-noninteractive.conf"
    local lock_conf="/etc/apt/apt.conf.d/50-acfs-lock-timeout"

    [[ "${DRY_RUN:-false}" == "true" ]] && return 0
    command -v apt-get &>/dev/null || return 0

    local -a sudo_cmd=()
    if ! update_sudo_prefix sudo_cmd; then
        log_to_file "Skipped apt preparation (sudo unavailable)"
        return 0
    fi

    # Method 1: disable the apt hook executable. Bulletproof — the hook can't
    # run at all once the exec bit is cleared.
    if [[ -f "$apt_hook" && -x "$apt_hook" ]]; then
        log_to_file "Disabling needrestart apt hook to prevent interactive hangs"
        "${sudo_cmd[@]}" chmod -x "$apt_hook" 2>/dev/null || true
    fi

    # Method 2: drop a conf file that forces auto-restart if needrestart runs
    # via some other path (e.g. user re-enables the hook). Idempotent — always
    # (re)write so a stale/corrupted prior conf is corrected.
    if [[ -d "$nr_conf_dir" ]] || "${sudo_cmd[@]}" mkdir -p "$nr_conf_dir" 2>/dev/null; then
        printf '$nrconf{restart} = %s;\n' "'a'" \
            | "${sudo_cmd[@]}" tee "$nr_conf_file" >/dev/null 2>&1 || true
    fi

    # An existing file stays: the value may have been changed on purpose.
    if [[ ! -e "$lock_conf" && -d "${lock_conf%/*}" ]]; then
        printf '%s\n' '// Written by ACFS: wait for the package lock (seconds) instead of failing at once.' \
            'DPkg::Lock::Timeout "600";' \
            | "${sudo_cmd[@]}" tee "$lock_conf" >/dev/null 2>&1 || true
    fi
}

# Base utilities must be available to system-context installers. An unrelated
# same-named executable in the target home only satisfies a user CLI tool.
# Match base.system's functional checks. An inherited PKG_CONFIG_PATH, user
# Python installation or compiler shim must not satisfy a system prerequisite.
update_system_package_probe() {
    local executable="" env_bin="" UPDATE_CMD_TIMEOUT=10
    executable="$(update_system_binary_path "$1")" || return 1
    env_bin="$(update_system_binary_path env)" || return 1
    shift
    _run_bounded "$env_bin" -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
        "$executable" "$@" >/dev/null 2>&1
}

update_package_data_present() {
    case "$1" in
        libssl-dev) [[ -r /usr/include/openssl/ssl.h ]] ;;
        ca-certificates) [[ -s /etc/ssl/certs/ca-certificates.crt ]] ;;
        *) return 1 ;;
    esac
}

update_package_command_present() {
    case "$1" in
        curl|git|jq|gpg|python3) update_system_binary_path "$1" >/dev/null 2>&1 ;;
        cc|c++|make|pkg-config|tar|xz|zsh) update_system_package_probe "$1" --version ;;
        unzip) update_system_package_probe unzip -v ;;
        python3-tomli)
            update_system_package_probe python3 -I -c 'import importlib.util; parser = __import__("tomllib" if importlib.util.find_spec("tomllib") else "tomli"); assert parser.loads("acfs = true")["acfs"] is True'
            ;;
        libssl-dev)
            update_package_data_present "$1" || return 1
            # A missing pkg-config is its own repair. Verify the metadata
            # once the executable has been restored.
            ! update_system_binary_path pkg-config >/dev/null || update_system_package_probe pkg-config --exists openssl
            ;;
        ca-certificates) update_package_data_present "$1" ;;
        *) update_binary_exists "$1" ;;
    esac
}

# Debian splits the default launcher, versioned executable, and standard
# library between packages. apt --reinstall does not reinstall dependencies.
# Select owners from the native package database, never from a user symlink.
update_collect_apt_python_repair() {
    local -n python_packages="$1" python_commands="$2"
    local dpkg="" env_bin="" apt_cache="" default_info="" deps="" versioned="" package="" status="" rc=0
    local -a wanted=()
    env_bin="$(update_system_binary_path env)" || {
        log_item "fail" "Python 3 repair" "cannot isolate the package metadata environment"
        return 1
    }
    local -a metadata_env=("$env_bin" -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C)
    dpkg="$(update_system_binary_path dpkg-query)" || {
        log_item "fail" "Python 3 repair" "cannot inspect Debian package ownership without dpkg-query"
        return 1
    }
    # Prefer the installed default. If python3-minimal is absent, apt's
    # candidate describes the default it will install on this release.
    default_info="$(_run_bounded "${metadata_env[@]}" "$dpkg" -W '-f=${Pre-Depends}, ${Depends}' python3-minimal 2>/dev/null)" || rc=$?
    if (( rc == 0 )) && [[ "$default_info" =~ (^|,[[:space:]]*)(python3[.][0-9]+-minimal)([[:space:]]|,|$) ]]; then
        versioned="${BASH_REMATCH[2]}"
    elif (( rc == 0 || rc == 1 )); then
        apt_cache="$(update_system_binary_path apt-cache)" || apt_cache=""
        if [[ -n "$apt_cache" ]] && deps="$(_run_bounded "${metadata_env[@]}" "$apt_cache" depends python3-minimal)" \
            && [[ "$deps" =~ [[:space:]](PreDepends|Depends):[[:space:]]+(python3[.][0-9]+-minimal)([[:space:]]|$) ]]; then
            versioned="${BASH_REMATCH[2]}"
        fi
    fi
    if [[ -z "$versioned" ]]; then
        log_item "fail" "Python 3 repair" "cannot identify the default python3.X-minimal provider of python3-minimal"
        return 1
    fi

    for package in python3 python3-minimal "$versioned"; do
        update_skip_held_tool "$package" "$package" && return 0
        rc=0
        status="$(_run_bounded "${metadata_env[@]}" "$dpkg" -W '-f=${Status}' "$package" 2>/dev/null)" || rc=$?
        if (( rc > 1 )); then
            log_item "fail" "Python 3 repair" "cannot inspect dpkg status of $package"
            return 1
        fi
        if [[ "$status" == 'hold '* ]]; then
            log_item "skip" "Python 3 repair" "HELD by dpkg: $package"
            update_note_held_tool "$package"
            return 0
        fi
        case "$package" in
            # Install the complete runtime if absent. When installed, this
            # metapackage owns neither missing executable.
            python3) [[ "$status" == "install ok installed" ]] && continue ;;
            # Always restore the default link. Include the versioned owner
            # only if its executable is also unavailable in the system paths.
            "$versioned")
                if [[ "$(update_system_binary_path "${package%-minimal}" 2>/dev/null)" == "/usr/bin/${package%-minimal}" ]]; then
                    continue
                fi
                ;;
        esac
        wanted+=("$package")
    done
    python_packages+=("${wanted[@]}")
    python_commands+=(python3)
}

# Called only for an eligible base.system package update. Repair the system
# prerequisites first, then only the selected shell and CLI packages.
update_collect_package_repairs() {
    local manager="$1"
    local -n packages_ref="$2" commands_ref="$3"
    local -a commands=()
    local -A scheduled=()
    if [[ "$FORCE_MODE" == true && "${ACFS_STATE_SELECTION_MODE:-}" == scoped ]]; then
        commands=(curl git jq gpg python3)
        # If Python itself disappeared, restore its native packages below.
        # Do not guess that a missing interpreter needs the 3.10 backport.
        if update_package_command_present python3; then
            commands+=(python3-tomli)
        fi
        commands+=(cc c++ make pkg-config libssl-dev unzip tar xz ca-certificates)
        if update_module_is_selected shell.zsh; then
            commands+=(zsh)
        fi
        if update_module_is_selected cli.modern; then
            commands+=(rg tmux fzf direnv gh git-lfs rsync strace lsof dig nc zstd minisign)
        fi
    elif [[ "$manager" == pacman ]] && ! cmd_exists jq; then
        # Match the ordinary jq bootstrap on Ubuntu, including legacy hosts.
        commands=(jq)
    fi
    local cmd package probe_status
    for cmd in "${commands[@]}"; do
        update_package_command_present "$cmd" && continue
        probe_status=$?
        # A slow host can miss the probe's deadline even when a tool works.
        # Do not turn an inconclusive check into a privileged reinstall.
        if (( probe_status == 124 || probe_status == 137 )); then
            log_item "fail" "System package repair" "probe timed out for $cmd; skipping package repairs"
            return 1
        fi
        if [[ "$cmd:$manager" == python3:apt ]]; then
            update_collect_apt_python_repair "$2" "$3" || return 1
            continue
        fi
        # One unknown name would fail the whole repair; update_ensure_minisign
        # gets this one separately.
        if [[ "$cmd:$manager" == minisign:apt ]] && update_minisign_lacks_ubuntu_package; then
            continue
        fi
        package="$cmd"
        case "$cmd:$manager" in
            gpg:pacman) package=gnupg ;;
            python3:pacman|python3-tomli:pacman) package=python ;;
            cc:*|c++:pacman) package=gcc ;;
            c++:apt) package=g++ ;;
            pkg-config:pacman) package=pkgconf ;;
            libssl-dev:pacman) package=openssl ;;
            ca-certificates:pacman) package=ca-certificates-utils ;;
            xz:apt) package=xz-utils ;;
            rg:*) package=ripgrep ;;
            dig:apt) package=bind9-dnsutils ;;
            dig:pacman) package=bind ;;
            gh:pacman) package=github-cli ;;
            nc:apt) package=netcat-openbsd ;;
            nc:pacman) package=openbsd-netcat ;;
        esac
        update_skip_held_tool "$cmd" "$cmd" && continue
        if [[ "$package" != "$cmd" ]] && update_skip_held_tool "$package" "$package"; then
            continue
        fi
        # On Arch a single gcc package provides both drivers. Request it once
        # while retaining independent verification of cc and c++.
        if [[ -z "${scheduled[$package]:-}" ]]; then
            packages_ref+=("$package")
            scheduled["$package"]=1
        fi
        commands_ref+=("$cmd")
    done
    return 0
}

update_verify_package_repairs() {
    [[ "$DRY_RUN" != true ]] || return 0
    local cmd
    local -a missing=()
    for cmd in "$@"; do
        if ! update_package_command_present "$cmd"; then
            missing+=("$cmd")
        elif [[ "$cmd" == python3 ]] && ! update_package_command_present python3-tomli; then
            missing+=("Python TOML parser")
        elif [[ "$cmd" == pkg-config ]] && ! update_system_package_probe pkg-config --exists openssl; then
            missing+=("OpenSSL pkg-config metadata")
        fi
    done
    if (( ${#missing[@]} )); then
        log_item "fail" "Required package commands" "still unavailable after package repair: ${missing[*]}"
        return 1
    fi
}

update_apt() {
    if [[ "$UPDATE_APT" != "true" ]]; then
        return 0
    fi
    update_load_module_selection || return 1
    update_module_is_selected base.system || return 0

    # Arch-family (Arch, Omarchy): the system package manager is pacman, and
    # partial upgrades are unsupported there, so the only correct operation is
    # a full `-Syu`. Keep it under the same --apt/--no-apt switches.
    local -a repair_packages=() repair_commands=()
    if [[ "$UPDATE_DISTRO_FAMILY" == arch ]] || { ! command -v apt-get &>/dev/null && command -v pacman &>/dev/null; }; then
        log_section "System Packages (pacman)"
        if ! command -v pacman &>/dev/null; then
            log_item "fail" "pacman -Syu" "pacman is unavailable on the target Arch installation"
            return 0
        fi
        update_collect_package_repairs pacman repair_packages repair_commands || return 0
        if [[ "$DRY_RUN" == "true" ]]; then
            log_item "skip" "pacman -Syu" "dry-run: pacman -Syu --noconfirm ${repair_packages[*]}"
            return 0
        fi
        if run_cmd_sudo_with_retry_status "pacman -Syu" pacman -Syu --noconfirm "${repair_packages[@]}" && \
            update_verify_package_repairs "${repair_commands[@]}"; then
            log_item "ok" "pacman -Syu" "system packages up to date"
        fi
        check_reboot_required
        return 0
    fi

    log_section "System Packages (apt)"

    # Neutralise needrestart before any apt-get call — must happen first so
    # even `apt update` (which can trigger the hook on some configs) is safe.
    update_prepare_apt_for_installers

    # Check if apt/dpkg is available (Linux only)
    if ! command -v apt-get &>/dev/null; then
        log_item "skip" "apt" "not available (non-Debian system)"
        return 0
    fi

    # Check for apt lock (with automatic waiting)
    if ! check_apt_lock; then
        return 0
    fi

    # Fix any broken packages first. If repair itself fails, skip the rest of
    # apt for this run so the real failure is not buried under a cascading
    # upgrade/autoremove failure.
    if ! fix_apt_issues; then
        log_to_file "Skipping apt update/upgrade because apt repair failed"
        return 0
    fi

    # Run apt update
    if ! run_cmd_sudo_with_retry_status "apt update" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 apt-get update -y -o APT::Update::Error-Mode=any; then
        log_to_file "Skipping apt upgrade/autoremove because the package index refresh failed"
        check_reboot_required
        return 0
    fi
    [[ "$DRY_RUN" == true ]] || UPDATE_APT_INDEX_READY=true

    # Get list of upgradable packages before upgrade
    local upgradable_list=""
    local upgrade_count=0
    if ! upgradable_list=$(LC_ALL=C apt list --upgradable 2>/dev/null); then
        log_item "fail" "apt upgrade" "could not list upgradable packages; skipping upgrade and autoremove"
        check_reboot_required
        return 0
    fi
    upgradable_list=$(printf '%s\n' "$upgradable_list" | awk 'NF && !/^Listing/')
    if [[ -n "$upgradable_list" ]]; then
        upgrade_count=$(printf '%s\n' "$upgradable_list" | wc -l)
        log_to_file "Upgradable packages ($upgrade_count):"
        log_to_file "$upgradable_list"
    fi

    if [[ $upgrade_count -eq 0 ]]; then
        log_item "ok" "apt upgrade" "all packages up to date"
    else
        log_to_file "Attempting apt upgrade for $upgrade_count upgradable package candidates..."
        if ! run_cmd_sudo_attempt_with_retry "apt upgrade" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 apt-get upgrade -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold; then
            if ! run_cmd_sudo_with_retry_status "apt upgrade --fix-missing" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 apt-get upgrade -y --fix-missing -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold; then
                log_to_file "Skipping apt autoremove because package upgrades failed"
                check_reboot_required
                return 0
            fi
        fi
    fi

    update_collect_package_repairs apt repair_packages repair_commands || return 0
    if (( ${#repair_packages[@]} )); then
        # --reinstall restores files even when dpkg still marks the package
        # installed. Refuse to remove other packages to satisfy a repair.
        if ! run_cmd_sudo_with_retry_status "Repair missing system packages" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 \
            apt-get -o DPkg::Lock::Timeout=600 install -y --reinstall --no-remove "${repair_packages[@]}" || \
            ! update_verify_package_repairs "${repair_commands[@]}"; then
            check_reboot_required
            return 0
        fi
    fi
    run_cmd_sudo_with_retry_status "apt autoremove" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 apt-get autoremove -y || true

    # Check if reboot is required (kernel updates, etc.)
    check_reboot_required
}

# Restore only selected APT modules that failed or lost their installed files.
update_apt_module_call() {
    local action="$1" module="$2" helper="${_UPDATE_STATE_LIBRARY%/*}/apt_modules.sh"
    local bash_bin="" env_bin="" command_timeout="${UPDATE_CMD_TIMEOUT:-1800}"
    local -a prefix=()
    case "$action:$module" in
        probe:network.tailscale|probe:tools.vault|probe:db.postgres18|repair:network.tailscale|repair:tools.vault|repair:db.postgres18|repair:cli.modern.minisign) ;;
        *) return 2 ;;
    esac
    [[ -f "$helper" ]] || { printf 'Missing package repair helper: %s\n' "$helper" >&2; return 2; }
    bash_bin="$(update_system_binary_path bash)" || return 2
    env_bin="$(update_system_binary_path env)" || return 2
    # Read-only health probes need no elevation. Repair uses the same explicit,
    # non-interactive privilege boundary as other system package operations.
    if [[ "$action" == repair ]]; then
        update_sudo_prefix prefix || return 2
    else
        command_timeout=75
    fi
    # shellcheck disable=SC2016  # Positional arguments expand in the clean child.
    UPDATE_CMD_TIMEOUT="$command_timeout" _run_bounded "${prefix[@]}" "$env_bin" -i PATH="$UPDATE_PRIVILEGED_PATH" LC_ALL=C \
        HOME=/root DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 \
        ACFS_DISTRO_FAMILY=ubuntu "$bash_bin" --noprofile --norc -p -c '
            set -euo pipefail
            source "$1"
            if [[ "$2" == repair ]]; then
                acfs_apt_module_install "$3" repair || exit $?
            fi
            acfs_apt_module_probe "$3"
        ' acfs-apt-module "$helper" "$action" "$module"
}

# 0: a discovered command belongs outside this module; 1: absent or owned by
# the expected APT package; 2: ownership could not be established safely.
update_apt_module_external_binary() {
    local tool="$1" binary="" readlink_bin="" dpkg_bin="" env_bin="" resolved="" owners="" code=0 line="" owner=""
    binary="$(update_binary_path "$tool" 2>/dev/null || true)"
    [[ -n "$binary" ]] || return 1
    readlink_bin="$(update_system_binary_path readlink)" || return 2
    dpkg_bin="$(update_system_binary_path dpkg-query)" || return 2
    env_bin="$(update_system_binary_path env)" || return 2
    resolved="$(UPDATE_CMD_TIMEOUT=15 _run_bounded "$env_bin" -i PATH="$UPDATE_PRIVILEGED_PATH" LC_ALL=C \
        "$readlink_bin" -f -- "$binary")" || return 2
    owners="$(UPDATE_CMD_TIMEOUT=15 _run_bounded "$env_bin" -i PATH="$UPDATE_PRIVILEGED_PATH" LC_ALL=C \
        "$dpkg_bin" -S "$resolved" 2>/dev/null)" || code=$?
    case "$code" in 0) ;; 1) printf '%s\n' "$binary"; return 0 ;; *) return 2 ;; esac
    while IFS= read -r line; do
        [[ "$line" == *": $resolved" ]] || continue
        owner="${line%": $resolved"}"
        [[ "${owner%%:*}" != "$tool" ]] || return 1
    done <<< "$owners"
    printf '%s\n' "$binary"
}

update_apt_modules() {
    [[ "$UPDATE_APT" == true && "$FORCE_MODE" == true ]] || return 0
    update_load_module_selection || return 1
    [[ "${ACFS_STATE_SELECTION_MODE:-invalid}" == scoped && "$UPDATE_DISTRO_FAMILY" == ubuntu ]] || return 0
    local dpkg_bin="" env_bin="" module="" tool="" package="" desired="" external="" code=0 blocked=false
    local -a packages=() holds=()
    for module in network.tailscale tools.vault db.postgres18; do
        update_module_is_selected "$module" || continue
        case "$module" in
            network.tailscale) tool=tailscale; packages=(tailscale) ;;
            tools.vault) tool=vault; packages=(vault) ;;
            db.postgres18) tool=postgres; packages=(postgresql-18 postgresql-client-18) ;;
        esac
        blocked=false
        holds=("$module" "$tool")
        [[ "$module" != db.postgres18 ]] || holds+=("${packages[@]}")
        for package in "${holds[@]}"; do
            if update_skip_held_tool "$package" "$module"; then blocked=true; break; fi
        done
        [[ "$blocked" != true ]] || continue
        if [[ -z "$dpkg_bin" ]]; then
            dpkg_bin="$(update_system_binary_path dpkg-query)" || {
                update_finish_cmd_fail "$module" "system dpkg-query unavailable"
                return 0
            }
            env_bin="$(update_system_binary_path env)" || {
                update_finish_cmd_fail "$module" "system env unavailable"
                return 0
            }
        fi
        for package in "${packages[@]}"; do
            code=0
            # shellcheck disable=SC2016  # This is dpkg-query's format expression.
            desired="$(UPDATE_CMD_TIMEOUT=15 _run_bounded "$env_bin" -i PATH="$UPDATE_PRIVILEGED_PATH" LC_ALL=C \
                "$dpkg_bin" -W '-f=${db:Status-Want}' "$package" 2>/dev/null)" || code=$?
            if [[ "$code:$desired" == 0:hold ]]; then
                log_item skip "$module" "$package held by the system package manager"
                blocked=true
                break
            fi
            case "$code:$desired" in
                0:install|0:deinstall|0:purge|0:unknown|1:*) ;;
                *)
                    update_finish_cmd_fail "$module" "cannot inspect package hold for $package (exit $code)"
                    blocked=true
                    break ;;
            esac
        done
        [[ "$blocked" != true ]] || continue
        if [[ "$module" != db.postgres18 ]]; then
            code=0
            external="$(update_apt_module_external_binary "$tool")" || code=$?
            if (( code == 0 )); then
                log_item skip "$module" "preserving externally managed command at $external"
                continue
            elif (( code != 1 )); then
                update_finish_cmd_fail "$module" "cannot determine the existing command's package ownership"
                continue
            fi
        fi
        code=0
        update_apt_module_call probe "$module" >/dev/null 2>&1 || code=$?
        case "$code" in
            0) log_item skip "$module" "selected package installation is healthy" ;;
            1) run_cmd "Repair $module" update_apt_module_call repair "$module" ;;
            *) update_finish_cmd_fail "$module" "package health probe was inconclusive (exit $code); no repair attempted" ;;
        esac
    done
}

# Wait for apt lock to be released, with automatic retry
# Returns 0 if lock is free, 1 if still locked after max attempts
apt_lock_is_held() {
    local lockfile="$1"

    local fuser_bin=""
    fuser_bin="$(update_system_binary_path fuser 2>/dev/null || true)"
    [[ -n "$fuser_bin" ]] || return 1
    [[ -f "$lockfile" ]] || return 1

    # Try as current user first (works when lockfile is readable).
    if "$fuser_bin" "$lockfile" &>/dev/null; then
        return 0
    fi

    # Fallback to non-interactive sudo to avoid hanging in safe mode / CI.
    local sudo_bin=""
    sudo_bin="$(update_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        "$sudo_bin" -n "$fuser_bin" "$lockfile" &>/dev/null && return 0
    fi

    return 1
}

apt_lock_holder_details() {
    local lockfile="$1"
    local details=""

    local fuser_bin=""
    fuser_bin="$(update_system_binary_path fuser 2>/dev/null || true)"
    [[ -n "$fuser_bin" ]] || return 1
    [[ -f "$lockfile" ]] || return 1

    details=$("$fuser_bin" -v "$lockfile" 2>&1 || true)
    if [[ -n "$details" ]]; then
        printf '%s\n' "$details"
        return 0
    fi

    local sudo_bin=""
    sudo_bin="$(update_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        details=$("$sudo_bin" -n "$fuser_bin" -v "$lockfile" 2>/dev/null || true)
        if [[ -n "$details" ]]; then
            printf '%s\n' "$details"
            return 0
        fi
    fi

    return 1
}

wait_for_apt_lock() {
    local max_wait="$1"
    local interval=5
    local waited=0
    local fuser_bin=""

    fuser_bin="$(update_system_binary_path fuser 2>/dev/null || true)"
    if [[ -z "$fuser_bin" ]]; then
        log_to_file "fuser not available (psmisc not installed), skipping apt lock detection"
        return 0
    fi

    while [[ $waited -lt $max_wait ]]; do
        # Only check actual lock files — background processes (e.g. unattended-upgrades
        # daemon) don't hold locks unless actively installing
        local lock_held=false
        for lockfile in /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock /var/lib/dpkg/lock; do
            if apt_lock_is_held "$lockfile"; then
                lock_held=true
                break
            fi
        done

        if [[ "$lock_held" == "false" ]]; then
            return 0
        fi

        if [[ $waited -eq 0 ]]; then
            log_item "wait" "apt lock" "waiting for other package operations to complete..."
            log_to_file "APT lock detected, waiting up to ${max_wait}s for release"
            local lock_info=""
            lock_info=$(apt_lock_holder_details /var/lib/dpkg/lock-frontend 2>/dev/null || true)
            [[ -n "$lock_info" ]] && log_to_file "Lock holder: $lock_info"
        fi

        sleep "$interval"
        waited=$((waited + interval))

        # Progress indicator every 30 seconds
        if [[ $((waited % 30)) -eq 0 ]] && [[ "$QUIET" != "true" ]]; then
            echo -e "       ${DIM}Still waiting... (${waited}s/${max_wait}s)${NC}"
        fi
    done

    return 1
}

# Fix common dpkg/apt issues automatically
fix_apt_issues() {
    log_to_file "Checking for apt issues to fix..."

    # Fix interrupted dpkg (check if there are pending updates)
    if ls /var/lib/dpkg/updates/* &>/dev/null; then
        local -a sudo_cmd=()
        if ! update_sudo_prefix sudo_cmd; then
            update_finish_cmd_fail "dpkg repair" "sudo unavailable for non-root dpkg repair"
            return 1
        fi
        log_item "run" "dpkg repair"
        # Same rule as the apt repair below: a preview does not configure
        # packages (#396). Report and carry on, so the rest of the section is
        # still previewed.
        if update_is_read_only_mode; then
            update_finish_cmd_skip "dpkg repair" \
                "dry-run: $(update_sudo_display sudo_cmd)dpkg --configure -a"
        else
            log_to_file "Running: $(update_sudo_display sudo_cmd)dpkg --configure -a"
            local dpkg_output
            local dpkg_exit=0
            if dpkg_output=$("${sudo_cmd[@]}" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 dpkg --configure -a 2>&1); then
                :
            else
                dpkg_exit=$?
            fi
            [[ -n "$dpkg_output" ]] && log_to_file "dpkg output: $dpkg_output"
            if [[ $dpkg_exit -ne 0 ]]; then
                update_finish_cmd_fail "dpkg repair" "dpkg --configure -a failed (exit $dpkg_exit)"
                return 1
            fi
            update_finish_cmd_ok "dpkg repair" "configured interrupted packages"
        fi
    fi

    # Check for broken dependencies or packages needing reinstall
    local needs_fix=false
    local broken_count=0
    broken_count=$(dpkg -l 2>/dev/null | grep -c "^..R" || true)
    broken_count=$((broken_count + 0))  # Ensure integer
    if [[ $broken_count -gt 0 ]]; then
        needs_fix=true
        log_to_file "Found $broken_count package(s) in reinstall-required state"
    fi

    # Also check if apt reports broken dependencies. This has to run with the
    # same privileges the repair would use: unprivileged `apt-get check` cannot
    # take /var/lib/dpkg/lock-frontend and exits 100 on a perfectly healthy
    # system, which made every run decide apt needed repairing (#396). A probe
    # that cannot read the state must report "unknown", never "broken".
    # `sudo -n true` first: where sudo would prompt, the probe's failure would
    # again be about permissions rather than packages, which is the same
    # mistake one level further out.
    local -a probe_cmd=()
    if update_sudo_prefix probe_cmd && "${probe_cmd[@]}" true &>/dev/null; then
        if ! "${probe_cmd[@]}" apt-get check &>/dev/null; then
            needs_fix=true
            log_to_file "apt-get check reported issues"
        fi
    else
        log_to_file "Skipping apt-get check: no privileged path to read package state"
    fi

    if [[ "$needs_fix" == "true" ]]; then
        log_item "run" "apt repair"
        local -a sudo_cmd=()
        if ! update_sudo_prefix sudo_cmd; then
            update_finish_cmd_fail "apt repair" "sudo unavailable for non-root apt repair"
            return 1
        fi
        # `--dry-run` previews; it does not repair. Every other step in this
        # section already reports itself skipped, and this one mutated the
        # system instead (#396).
        if update_is_read_only_mode; then
            update_finish_cmd_skip "apt repair" \
                "dry-run: $(update_sudo_display sudo_cmd)apt-get -f install -y"
            return 0
        fi
        log_to_file "Running: $(update_sudo_display sudo_cmd)apt-get -f install -y"
        local apt_output
        local apt_exit=0
        if apt_output=$("${sudo_cmd[@]}" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 apt-get -f install -y 2>&1); then
            :
        else
            apt_exit=$?
        fi
        [[ -n "$apt_output" ]] && log_to_file "apt-get -f output: $apt_output"
        if [[ $apt_exit -ne 0 ]]; then
            update_finish_cmd_fail "apt repair" "apt-get -f install failed (exit $apt_exit)"
            return 1
        fi
        update_finish_cmd_ok "apt repair" "fixed broken dependencies"
    fi
}

# Check if apt is locked by another process, with automatic waiting and fixing
check_apt_lock() {
    # Only check if actual dpkg/apt lock files are held by a process.
    # Background daemons (e.g. unattended-upgrades) don't hold locks unless
    # actively installing, so pgrep-based checks cause false positives.
    local locks_held=false
    for lockfile in /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock /var/lib/dpkg/lock; do
        if apt_lock_is_held "$lockfile"; then
            locks_held=true
            break
        fi
    done

    if [[ "$locks_held" == "false" ]]; then
        return 0  # No locks held, safe to proceed
    fi

    # Lock IS held — wait for release
    if wait_for_apt_lock 600; then
        log_item "ok" "apt lock" "lock released, proceeding"
        return 0
    fi

    # Still locked after waiting — show diagnostic
    log_item "skip" "apt" "another program is still changing packages after 10 minutes"
    log_to_file "APT lock still held after waiting"

    local lock_holder=""
    lock_holder=$(apt_lock_holder_details /var/lib/dpkg/lock-frontend 2>/dev/null || true)
    if [[ -n "$lock_holder" ]]; then
        log_to_file "Lock holder: $lock_holder"
        if [[ "$QUIET" != "true" ]]; then
            echo -e "       ${DIM}Lock held by: $lock_holder${NC}"
        fi
    fi

    if [[ "$ABORT_ON_FAILURE" == "true" ]]; then
        echo -e "${RED}Aborting: apt is locked and could not be released${NC}"
        log_to_file "ABORT: Stopping due to --abort-on-failure"
        exit 1
    fi

    return 1
}

# Check if system reboot is required after updates
check_reboot_required() {
    if [[ -f /var/run/reboot-required ]]; then
        log_item "warn" "Reboot required" "kernel or critical package updated"
        log_to_file "REBOOT REQUIRED: /var/run/reboot-required exists"

        if [[ -f /var/run/reboot-required.pkgs ]]; then
            local pkgs
            pkgs=$(cat /var/run/reboot-required.pkgs 2>/dev/null || echo "unknown")
            log_to_file "Packages requiring reboot: $pkgs"
            if [[ "$QUIET" != "true" ]]; then
                echo -e "       ${DIM}Packages: $pkgs${NC}"
            fi
        fi

        # Set a global flag for summary
        REBOOT_REQUIRED=true
    fi
}

# A failed first install can leave a selected runtime absent. --force repairs
# it through the same checksum/hold/account boundary used for other tools.
# Supplement shared command checks with runtime-specific readiness before
# run_cmd records success. Rust has no single executable named "rust"; its
# rustup-managed toolchain requires explicit nightly cargo/rustc checks below.
# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_install_missing_runtime() {
    local tool="${1:-}" target_user="" target_home="" current_user=""
    local installer_env="" binary_path="" rustup_bin="" env_bin=""
    local cargo_home="" rustup_home="" runtime_command="" bin_dir=""
    local -a installer_args=()
    case "$tool" in bun|uv|rust) ;; *) return 1 ;; esac

    target_user="$(update_target_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != / ]] || return 1

    case "$tool" in
        uv)
            bin_dir="$(update_preferred_user_bin_dir)" || return 1
            [[ -n "$bin_dir" && "$bin_dir" == /* && "$bin_dir" != / ]] || return 1
            # Keep uv self-update enabled, and leave ACFS shell configuration
            # to the shell modules. A caller's unmanaged-install override must
            # not redirect this repair outside the target installation.
            installer_env="UV_INSTALL_DIR=$bin_dir"$'\n'"UV_NO_MODIFY_PATH=1"$'\n'"UV_UNMANAGED_INSTALL="
            ;;
        rust)
            current_user="$(update_current_user)" || return 1
            cargo_home="$target_home/.cargo"
            rustup_home="$target_home/.rustup"
            if [[ "$target_user" == "$current_user" ]]; then
                cargo_home="$(update_maintenance_absolute_path "${CARGO_HOME:-$cargo_home}")" || return 1
                rustup_home="$(update_maintenance_absolute_path "${RUSTUP_HOME:-$rustup_home}")" || return 1
            fi
            installer_env="CARGO_HOME=$cargo_home"$'\n'"RUSTUP_HOME=$rustup_home"
            if [[ "$target_user" != "$current_user" ]]; then
                installer_env+=$'\n'"RUSTUP_TOOLCHAIN="
            fi
            # The manifest's sh -s -- sentinel is not a rustup-init argument
            # when the verified script is executed from a file.
            installer_args=(-y --default-toolchain nightly --no-modify-path)
            ;;
    esac

    update_run_verified_installer_with_env "$tool" "$installer_env" "${installer_args[@]}" || return $?

    if [[ "$tool" == rust ]]; then
        rustup_bin="$(update_rust_binary_path rustup 2>/dev/null || true)"
        env_bin="$(update_system_binary_path env 2>/dev/null || true)"
        if [[ -z "$rustup_bin" || ! -x "$rustup_bin" || -d "$rustup_bin" || -z "$env_bin" ]]; then
            printf 'Rust installer completed without a usable rustup executable.\n' >&2
            return 1
        fi
        for runtime_command in cargo rustc; do
            binary_path="$(update_rust_binary_path "$runtime_command" 2>/dev/null || true)"
            if [[ -z "$binary_path" || ! -x "$binary_path" || -d "$binary_path" ]] \
                || ! update_run_rust_in_target_context "$env_bin" RUSTUP_AUTO_INSTALL=0 \
                    "$rustup_bin" run nightly "$binary_path" --version; then
                printf 'Rust installer completed but nightly %s verification failed.\n' "$runtime_command" >&2
                return 1
            fi
        done
    else
        binary_path="$(update_binary_path "$tool" 2>/dev/null || true)"
        if [[ -z "$binary_path" || ! -x "$binary_path" || -d "$binary_path" ]] \
            || ! update_run_bounded_in_target_context "$binary_path" --version; then
            printf '%s installer completed but runtime verification failed.\n' "$tool" >&2
            return 1
        fi
    fi
}

# A forced dry run previews prerequisite installation without creating its
# binary. Dependent tools may preview their next step only when that repair is
# actually within this invocation's category, saved scope, and hold policy.
update_missing_runtime_install_is_previewed() {
    local module="$1" tool="$2"
    [[ "$DRY_RUN" == true && "$FORCE_MODE" == true && "$UPDATE_RUNTIME" == true ]] || return 1
    update_module_is_selected "$module" && ! update_tool_hold_details "$tool"
}

# nvm is a shell function, so binary discovery cannot find its installation.
# Keep explicit same-account locations, but never use the caller's nvm tree
# when maintaining another account. Do not source a profile to discover it.
update_nvm_install_dir() {
    local target_user="" current_user="" target_home="" xdg_home="" nvm_dir=""
    target_user="$(update_target_user)" || return 1
    current_user="$(update_current_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != / ]] || return 1

    xdg_home="$target_home/.config"
    if [[ "$target_user" == "$current_user" ]]; then
        if [[ -n "${NVM_DIR:-}" ]]; then
            nvm_dir="$(update_maintenance_absolute_path "$NVM_DIR")" || return 1
        elif [[ -n "${XDG_CONFIG_HOME:-}" ]]; then
            xdg_home="$(update_maintenance_absolute_path "$XDG_CONFIG_HOME")" || return 1
        fi
    fi
    if [[ -z "$nvm_dir" ]]; then
        for nvm_dir in "$target_home/.nvm" "$xdg_home/nvm" "$target_home/.config/nvm"; do
            [[ ! -s "$nvm_dir/nvm.sh" ]] || break
        done
        if [[ ! -s "$nvm_dir/nvm.sh" ]]; then
            nvm_dir="$target_home/.nvm"
            if [[ "$target_user" == "$current_user" && -n "${XDG_CONFIG_HOME:-}" ]]; then
                nvm_dir="$xdg_home/nvm"
            fi
        fi
    fi
    nvm_dir="${nvm_dir%/}"
    [[ -n "$nvm_dir" && "$nvm_dir" != / && "$nvm_dir" != *$'\n'* && "$nvm_dir" != *$'\r'* ]] || return 1
    printf '%s\n' "$nvm_dir"
}

# Keep installer holds/checksum classifications in the caller, while every
# source, version probe and mutation executes under the target user's UID.
# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_nvm_and_node() {
    local nvm_dir="$1" target_user="" current_user="" name=""
    local nvm_env="" current_version="" approved_version="" probe_rc=0 node_rc=0
    local -a nvm_runner=()
    target_user="$(update_target_user)" || return 1
    current_user="$(update_current_user)" || return 1
    update_verified_installer_runner nvm_runner || return 1

    # The verified installer chooses its own pinned source. Ambient installer
    # selectors, shell startup hooks and Git worktree overrides must not change
    # that source or redirect its checkout. Every command below that could read
    # them goes through update_run_in_target_context, which removes this list.
    # (Unset local variables would hide them only from this shell: child
    # processes still get the exported value.)
    local -a UPDATE_TARGET_ENV_UNSET=(
        BASH_ENV ENV NVM_SOURCE NVM_INSTALL_VERSION NVM_INSTALL_GITHUB_REPO
        METHOD NODE_VERSION NVM_INSTALL_THIRD_PARTY_HOOK
        GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY
        GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_CONFIG GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
    )
    if [[ "$target_user" != "$current_user" ]]; then
        while IFS= read -r name; do
            case "${name^^}" in
                NVM_*|NPM_CONFIG_*|NODE_OPTIONS|NODE_PATH|PREFIX|XDG_CONFIG_HOME|XDG_CACHE_HOME|XDG_DATA_HOME|XDG_STATE_HOME)
                    UPDATE_TARGET_ENV_UNSET+=("$name")
                    ;;
            esac
        done < <(compgen -e)
    fi
    nvm_env="NVM_DIR=$nvm_dir"$'\n'"PROFILE=/dev/null"

    if ! update_require_security; then
        printf 'Cannot load the approved nvm installer and checksum.\n' >&2
        return 1
    fi
    if [[ "${KNOWN_INSTALLERS[nvm]:-}" =~ /nvm/v([0-9]+\.[0-9]+\.[0-9]+)/install\.sh$ ]]; then
        approved_version="${BASH_REMATCH[1]}"
    else
        printf 'Cannot determine the approved nvm version from its installer URL.\n' >&2
        return 1
    fi

    if [[ -s "$nvm_dir/nvm.sh" ]]; then
        current_version="$(update_run_in_target_context "$nvm_env" "${nvm_runner[@]}" --noprofile --norc -c '
            . "$NVM_DIR/nvm.sh" --no-use >/dev/null || exit $?
            nvm --version
        ')" || probe_rc=$?
        if [[ "$probe_rc" -ne 0 || ! "$current_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            if [[ "$FORCE_MODE" != true ]]; then
                printf 'nvm version verification failed; use --force to repair this selected runtime.\n' >&2
                return 1
            fi
            current_version=""
        fi
    fi

    # Refresh an older/missing manager through the approved installer, without
    # downgrading a newer nvm installed by the operator.
    if [[ -z "$current_version" ]] \
        || [[ "$(printf '%s\n' "$approved_version" "$current_version" | sort -V | head -n 1)" != "$approved_version" ]]; then
        update_run_bounded_in_target_context mkdir -p -- "$nvm_dir" || return 1
        update_run_verified_installer_with_env nvm "$nvm_env" || return $?
    fi

    update_run_in_target_context "$nvm_env" "${nvm_runner[@]}" --noprofile --norc -c '
        if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
            printf "nvm installer completed without nvm.sh.\n" >&2
            exit 1
        fi
        . "$NVM_DIR/nvm.sh" --no-use || exit $?
        manager_version=$(nvm --version) || exit $?
        if [[ ! "$manager_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
            || [[ "$(printf "%s\n" "$1" "$manager_version" | sort -V | head -n 1)" != "$1" ]]; then
            printf "nvm did not reach the approved version %s.\n" "$1" >&2
            exit 1
        fi
        printf "nvm %s\n" "$manager_version"

        selector=node
        had_default=false
        if [[ -e "$NVM_DIR/alias/default" || -L "$NVM_DIR/alias/default" ]]; then
            had_default=true
            if [[ ! -f "$NVM_DIR/alias/default" || ! -r "$NVM_DIR/alias/default" ]]; then
                printf "Cannot read the existing nvm default alias.\n" >&2
                exit 1
            fi
            selector=$(nvm_alias default) || exit $?
        fi
        # Resolve user aliases without freezing nvm-managed rolling LTS aliases
        # to the exact release recorded before the remote version lookup.
        declare -gA seen=()
        for ((depth=0; depth<32; depth++)); do
            if [[ -z "$selector" || "$selector" == -* || "$selector" == *[[:space:]]* ]]; then
                printf "Invalid nvm default alias.\n" >&2
                exit 1
            fi
            case "$selector" in
                node|stable|lts/*|system|none) break ;;
            esac
            [[ ! "$selector" =~ ^v?[0-9]+([.][0-9]+){0,2}$ ]] || break
            if [[ -n "${seen[$selector]:-}" ]]; then
                printf "Cyclic nvm default alias: %s\n" "$selector" >&2
                exit 1
            fi
            seen[$selector]=1
            selector=$(nvm_alias "$selector") || exit $?
        done
        if [[ "$depth" -eq 32 ]]; then
            printf "nvm default alias exceeds the resolution limit.\n" >&2
            exit 1
        fi
        case "$selector" in
            system|none)
                printf "Preserving nvm default %s; Node is not managed by nvm.\n" "$selector"
                exit 0
                ;;
        esac

        install_args=()
        previous_node=$(nvm which default 2>/dev/null) || previous_node=""
        previous_version=""
        if [[ "$previous_node" == "$NVM_DIR"/versions/node/*/bin/node \
            && -x "$previous_node" && -x "${previous_node%/node}/npm" ]]; then
            previous_version="${previous_node%/bin/node}"
            previous_version="${previous_version##*/}"
        fi
        # Capture the old default before a remote LTS lookup refreshes aliases.
        # Exact, different versions work across nvm releases; asking newer nvm
        # to reinstall packages from its current version fails on a no-op run.
        desired_version=$(nvm version-remote "$selector") || exit $?
        # Since 2026-10 nodejs.org also indexes Current-line prereleases (v27.0.0-alpha.*), and nvm 0.40.1
        # resolves node/stable to the newest index entry, prerelease or not. Those selectors mean the newest
        # final release: take the last exact vX.Y.Z from ls-remote, which nvm lists in ascending order.
        if [[ "$selector" == node || "$selector" == stable ]] \
            && [[ ! "$desired_version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            remote_versions=$(nvm ls-remote --no-colors) || exit $?
            desired_version=""
            while read -r remote_version remote_rest; do
                [[ "$remote_version" != "->" ]] || read -r remote_version _ <<< "$remote_rest"
                [[ ! "$remote_version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || desired_version=$remote_version
            done <<< "$remote_versions"
        fi
        if [[ ! "$desired_version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            printf "Cannot resolve the requested Node release: %s\n" "$selector" >&2
            exit 1
        fi
        if [[ -n "$previous_version" && "$previous_version" != "$desired_version" ]]; then
            install_args+=("--reinstall-packages-from=$previous_version")
        fi
        nvm install "${install_args[@]}" "$desired_version" || exit $?
        nvm use "$desired_version" || exit $?
        node_bin=$(nvm which current) || exit $?
        if [[ "$node_bin" != "$NVM_DIR"/versions/node/*/bin/node || ! -x "$node_bin" ]]; then
            printf "nvm did not activate an installed Node executable.\n" >&2
            exit 1
        fi
        node_version=$("$node_bin" --version) || exit $?
        if [[ "$node_version" != "$desired_version" ]]; then
            printf "Node verification expected %s, got %s.\n" "$desired_version" "$node_version" >&2
            exit 1
        fi
        printf "Node.js %s\n" "$node_version"
        if [[ "$had_default" == false ]]; then
            nvm alias default node || exit $?
        fi
        # An installed prerelease outranks the final release for nvm, so new shells would keep starting it.
        # Name the final release instead; the next update moves the alias on.
        if [[ "$selector" == node || "$selector" == stable ]] \
            && [[ "$(nvm version default)" != "$desired_version" ]]; then
            nvm alias "$selector" "$desired_version" || exit $?
        fi
    ' acfs-nvm "$approved_version" || node_rc=$?
    # Only the checksum wrapper may classify a refusal as result 95.
    [[ "$node_rc" -ne "$UPDATE_EXIT_CHECKSUM" ]] || node_rc=1
    return "$node_rc"
}

update_nvm() {
    [[ "$UPDATE_RUNTIME" == true ]] || return 0
    update_load_module_selection || return 1
    update_module_is_selected lang.nvm || return 0
    if update_tool_hold_details nvm; then
        log_item "skip" "nvm / Node.js" "HELD: $UPDATE_LAST_HOLD_DETAILS"
        update_note_held_tool nvm
        return 0
    fi

    log_section "Node.js (nvm)"
    local nvm_dir=""
    if ! nvm_dir="$(update_nvm_install_dir)"; then
        log_item "fail" "nvm / Node.js" "cannot resolve the target installation"
        return 0
    fi
    if [[ ! -s "$nvm_dir/nvm.sh" && "$FORCE_MODE" != true ]]; then
        log_item "skip" "nvm / Node.js" "not installed"
        return 0
    fi
    run_cmd "nvm / Node.js" update_nvm_and_node "$nvm_dir"
}

update_bun() {
    if [[ "$UPDATE_RUNTIME" != "true" ]]; then
        return 0
    fi
    update_load_module_selection || return 1
    update_module_is_selected lang.bun || return 0
    update_skip_held_tool bun "Bun" && return 0

    log_section "Bun Runtime"

    local bun_bin=""
    bun_bin="$(update_binary_path bun 2>/dev/null || true)"

    if [[ -z "$bun_bin" ]]; then
        if [[ "$FORCE_MODE" == "true" ]]; then
            run_cmd "Bun (install)" update_install_missing_runtime bun
        else
            log_item "skip" "Bun" "not installed"
        fi
        return 0
    fi

    # Capture version before update
    capture_version_before "bun"

    local failures_before="$FAIL_COUNT"
    run_cmd "Bun self-upgrade" update_native_tool_and_verify "$bun_bin" "${UPDATE_CMD_TIMEOUT:-1800}" upgrade

    # Do not rerun a failed replacement with the longer update deadline just
    # to display its version; the smoke probe already captured its failure.
    if [[ "$FAIL_COUNT" -eq "$failures_before" ]] && capture_version_after "bun"; then
        update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[bun]}" "${VERSION_AFTER[bun]}"
    fi
}

# Stage a forced native repair without removing a working guarded command.
# The vendor installer treats any existing agy file as a completed install and
# its final native handoff edits shell configuration, so give both a private
# destination and a private configuration home until the payload is verified.
update_reinstall_antigravity() {
    local target_user="" target_home="" target_bin="" recovery_dir="" candidate_bin=""
    local name="" utility="" output="" installer_env="" publish_path="" candidate_sha=""
    local status=0 recovery_status=0 marker_status=0 retained_sha=""
    local -a commands=(agy agy-real agy-locked gmi)
    local -A repair_bins=() retained=()

    target_user="$(update_target_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    target_bin="$(update_runtime_primary_bin_dir)" || return 1
    [[ -n "$target_bin" ]] || return 1
    # Bind launcher refresh to the same validated destination, including when
    # that directory was recovered from the installation checkpoint.
    local ACFS_BIN_DIR="$target_bin"
    for utility in mkdir cp cmp mv grep mktemp; do
        repair_bins["$utility"]="$(update_system_binary_path "$utility")" || return 1
    done
    for name in "${commands[@]}"; do
        if [[ -L "$target_bin/$name" || ( -e "$target_bin/$name" && ! -f "$target_bin/$name" ) ]]; then
            printf 'Antigravity repair refuses unsafe command destination: %s\n' "$target_bin/$name" >&2
            return 1
        fi
    done

    recovery_dir="$(update_prepare_target_installer_tmpdir antigravity-repair "$target_home")" || return 1
    candidate_bin="$recovery_dir/candidate"
    update_run_in_target_context "" "${repair_bins[mkdir]}" -p -- \
        "$candidate_bin" "$recovery_dir/vendor-home" "$recovery_dir/vendor-tmp" \
        "$recovery_dir/original" "$recovery_dir/failed" || return 1
    # Inline assignments follow the target runner's defaults. This changes only
    # the vendor process, not the account used for installation or later probes.
    installer_env="HOME=$recovery_dir/vendor-home
TMPDIR=$recovery_dir/vendor-tmp
ZDOTDIR=$recovery_dir/vendor-home
XDG_CONFIG_HOME=$recovery_dir/vendor-home/.config
XDG_DATA_HOME=$recovery_dir/vendor-home/.local/share
XDG_CACHE_HOME=$recovery_dir/vendor-home/.cache
XDG_STATE_HOME=$recovery_dir/vendor-home/.local/state
XDG_RUNTIME_DIR=$recovery_dir/vendor-home/.run
ACFS_BIN_DIR=$candidate_bin"
    # A second installation on PATH must not certify an installer no-op or
    # become the shared rollback layer's snapshot destination.
    local _UPDATE_ANTIGRAVITY_REPAIR_BIN="$candidate_bin"
    update_run_verified_installer_with_env antigravity "$installer_env" --dir "$candidate_bin" || status=$?
    [[ "$status" -eq 0 ]] || return "$status"

    if [[ -L "$candidate_bin/agy" || ! -f "$candidate_bin/agy" || ! -x "$candidate_bin/agy" ]]; then
        printf 'Antigravity installer did not publish a regular native executable.\n' >&2
        return 1
    fi
    update_run_in_target_context "" "${repair_bins[grep]}" -aFq \
        -e 'Launch Antigravity CLI with ACFS pinned defaults' \
        -e 'acfs-agy-locked-launcher-v1' -- "$candidate_bin/agy" || marker_status=$?
    if [[ "$marker_status" -ne 1 ]]; then
        printf 'Antigravity replacement is a launcher or could not be inspected.\n' >&2
        return 1
    fi
    output="$(update_run_smoke_probe "$candidate_bin/agy" --version)" || status=$?
    if [[ "$status" -ne 0 || -z "${output//[[:space:]]/}" ]]; then
        printf 'Antigravity replacement did not return a working version.\n' >&2
        # An executed probe cannot manufacture a checksum refusal.
        [[ "$status" -ne 0 && "$status" -ne "$UPDATE_EXIT_CHECKSUM" ]] || status=1
        return "$status"
    fi
    candidate_sha="$(update_target_file_sha256 "$candidate_bin/agy")" || return 1

    update_run_in_target_context "" "${repair_bins[mkdir]}" -p -- "$target_bin" || return 1
    for name in "${commands[@]}"; do
        if [[ -L "$target_bin/$name" || ( -e "$target_bin/$name" && ! -f "$target_bin/$name" ) ]]; then
            printf 'Antigravity command destination changed before publication: %s\n' "$target_bin/$name" >&2
            return 1
        fi
        [[ -f "$target_bin/$name" ]] || continue
        if ! update_run_in_target_context "" "${repair_bins[cp]}" -p --no-dereference -- \
                "$target_bin/$name" "$recovery_dir/original/$name" \
            || ! update_run_in_target_context "" "${repair_bins[cmp]}" -s -- \
                "$target_bin/$name" "$recovery_dir/original/$name" \
            || ! retained_sha="$(update_target_file_sha256 "$recovery_dir/original/$name")"; then
            printf 'Cannot retain Antigravity command before repair: %s\n' "$target_bin/$name" >&2
            return 1
        fi
        retained["$name"]="$retained_sha"
    done

    # Stage beside the final payload for an atomic rename even when the custom
    # command directory and installer cache are on different filesystems. Never
    # expose the raw native payload as agy: existing guarded entrypoints remain.
    publish_path="$(update_run_in_target_context "" "${repair_bins[mktemp]}" -- \
        "$target_bin/.agy-real.acfs.XXXXXX")" || return 1
    if ! update_run_in_target_context "" "${repair_bins[cp]}" -p --no-dereference -- \
            "$candidate_bin/agy" "$publish_path" \
        || [[ -L "$publish_path" || ! -f "$publish_path" || ! -x "$publish_path" ]] \
        || [[ "$(update_target_file_sha256 "$publish_path")" != "$candidate_sha" ]] \
        || ! update_run_in_target_context "" "${repair_bins[mv]}" -fT -- "$publish_path" "$target_bin/agy-real"; then
        printf 'Cannot publish verified Antigravity payload; retained files: %s\n' "$recovery_dir" >&2
        return 1
    fi

    output="$(update_run_smoke_probe "$target_bin/agy-real" --version)" || status=$?
    [[ "$status" -ne 0 || -n "${output//[[:space:]]/}" ]] || status=1
    if [[ "$status" -eq 0 ]]; then
        # The new native payload is already installed. Do not migrate an older
        # unwrapped agy over it while rebuilding the guarded entrypoints.
        update_install_agy_locked_launchers true || status=$?
    fi
    if [[ "$status" -eq 0 ]]; then
        output="$(update_run_smoke_probe "$target_bin/agy" --version)" || status=$?
        [[ "$status" -ne 0 || -n "${output//[[:space:]]/}" ]] || status=1
    fi
    if [[ "$status" -eq 0 ]]; then
        update_remove_target_installer_tmpdir antigravity-repair "$recovery_dir" || true
        return 0
    fi
    [[ "$status" -ne "$UPDATE_EXIT_CHECKSUM" ]] || status=1

    # Restore the exact prior command set, including absent commands. Validate
    # each retained payload before moving any current command out of the way;
    # a changed backup must never be followed or published as a recovery.
    for name in "${commands[@]}"; do
        if [[ -n "${retained[$name]:-}" ]]; then
            if [[ -L "$recovery_dir/original/$name" || ! -f "$recovery_dir/original/$name" ]] \
                || ! retained_sha="$(update_target_file_sha256 "$recovery_dir/original/$name")" \
                || [[ "$retained_sha" != "${retained[$name]}" ]]; then
                printf 'Antigravity recovery refuses changed retained file: %s\n' "$recovery_dir/original/$name" >&2
                recovery_status=1
                continue
            fi
        fi
        if [[ -e "$target_bin/$name" && ! -f "$target_bin/$name" && ! -L "$target_bin/$name" ]]; then
            printf 'Antigravity recovery refuses changed command destination: %s\n' "$target_bin/$name" >&2
            recovery_status=1
            continue
        fi
        if [[ -f "$target_bin/$name" || -L "$target_bin/$name" ]] \
            && ! update_run_in_target_context "" "${repair_bins[mv]}" -T -- \
                "$target_bin/$name" "$recovery_dir/failed/$name"; then
            recovery_status=1
            continue
        fi
        if [[ -n "${retained[$name]:-}" ]]; then
            if ! update_run_in_target_context "" "${repair_bins[cp]}" -p --no-dereference -- \
                    "$recovery_dir/original/$name" "$target_bin/$name" \
                || ! update_run_in_target_context "" "${repair_bins[cmp]}" -s -- \
                    "$recovery_dir/original/$name" "$target_bin/$name"; then
                recovery_status=1
            fi
        fi
    done
    if [[ "$recovery_status" -ne 0 ]]; then
        printf 'Antigravity command recovery was incomplete; retained files: %s\n' "$recovery_dir" >&2
        return 1
    fi
    printf 'Antigravity repair failed; prior command files restored. Retained diagnostics: %s\n' "$recovery_dir" >&2
    return "$status"
}

update_install_agy_locked_launchers() {
    local preserve_native="${1:-false}"
    local target_user=""
    local target_home=""
    local target_bin=""
    local source_file=""
    local agy_marker_rc=1
    local grep_bin=""
    local install_bin=""
    local mkdir_bin=""
    local mv_bin=""
    local env_bin=""
    local -a prime_env=()

    case "${MODE:-}" in
        safe|vibe) prime_env+=("MODE=$MODE") ;;
        "") ;;
        *)
            log_item "warn" "agy locked launchers" "invalid installation mode"
            return 1
            ;;
    esac
    if [[ -n "${ACFS_STATE_FILE:-}" ]]; then
        if [[ "$ACFS_STATE_FILE" != /* || "$ACFS_STATE_FILE" == / ]]; then
            log_item "warn" "agy locked launchers" "checkpoint path must be absolute"
            return 1
        fi
        prime_env+=("ACFS_STATE_FILE=$ACFS_STATE_FILE")
    fi

    target_user="$(update_target_user)"
    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
    [[ -n "$target_home" ]] || return 1

    target_bin="$(update_preferred_user_bin_dir 2>/dev/null || true)"
    if [[ -z "$target_bin" ]]; then
        target_bin="${ACFS_BIN_DIR:-$target_home/.local/bin}"
    fi
    target_bin="$(update_validate_bin_dir_for_home "$target_bin" "$target_home" 2>/dev/null || true)"
    [[ -n "$target_bin" ]] || target_bin="$target_home/.local/bin"

    grep_bin="$(update_system_binary_path grep 2>/dev/null || true)"
    install_bin="$(update_system_binary_path install 2>/dev/null || true)"
    mkdir_bin="$(update_system_binary_path mkdir 2>/dev/null || true)"
    mv_bin="$(update_system_binary_path mv 2>/dev/null || true)"
    env_bin="$(update_system_binary_path env 2>/dev/null || true)"
    if [[ -z "$grep_bin" || -z "$install_bin" || -z "$mkdir_bin" || -z "$mv_bin" || -z "$env_bin" ]]; then
        log_item "warn" "agy locked launchers" "required trusted system tool is unavailable"
        return 1
    fi

    for source_file in \
        "$ACFS_REPO_ROOT/scripts/lib/agy_locked.py" \
        "$target_home/.acfs/scripts/lib/agy_locked.py"; do
        [[ -f "$source_file" ]] || continue
        if [[ "$DRY_RUN" == "true" ]]; then
            log_item "skip" "agy locked launchers" "dry-run"
            return 0
        fi
        update_run_in_target_context "" "$mkdir_bin" -p "$target_bin" || return 1
        if [[ -L "$target_bin/agy-real" ]] \
            || { [[ -e "$target_bin/agy-real" ]] && [[ ! -f "$target_bin/agy-real" ]]; }; then
            log_item "warn" "agy locked launchers" "unsafe real Antigravity path: $target_bin/agy-real"
            return 1
        fi
        if [[ -L "$target_bin/agy" ]] \
            || { [[ -e "$target_bin/agy" ]] && [[ ! -f "$target_bin/agy" ]]; }; then
            log_item "warn" "agy locked launchers" "unsafe Antigravity launcher path: $target_bin/agy"
            return 1
        fi
        if [[ "$preserve_native" != true && -f "$target_bin/agy" ]]; then
            if "$grep_bin" -aFq 'Launch Antigravity CLI with ACFS pinned defaults' "$target_bin/agy"; then
                agy_marker_rc=0
            else
                agy_marker_rc=$?
            fi
            case "$agy_marker_rc" in
                0) ;;
                1)
                    update_run_in_target_context "" "$mv_bin" -f "$target_bin/agy" "$target_bin/agy-real" || return 1
                    ;;
                *)
                    log_item "warn" "agy locked launchers" "unable to inspect existing Antigravity path"
                    return 1
                    ;;
            esac
        fi
        if [[ ! -x "$target_bin/agy-real" ]]; then
            log_item "warn" "agy locked launchers" "real Antigravity binary is missing or not executable"
            return 1
        fi
        if "$grep_bin" -aFq 'Launch Antigravity CLI with ACFS pinned defaults' "$target_bin/agy-real"; then
            log_item "warn" "agy locked launchers" "real Antigravity path contains an ACFS launcher"
            return 1
        else
            agy_marker_rc=$?
            if [[ "$agy_marker_rc" -ne 1 ]]; then
                log_item "warn" "agy locked launchers" "unable to inspect real Antigravity binary"
                return 1
            fi
        fi
        update_run_in_target_context "" "$install_bin" -m 0755 "$source_file" "$target_bin/agy-locked" || return 1
        update_run_in_target_context "" "$install_bin" -m 0755 "$source_file" "$target_bin/agy" || return 1
        update_run_in_target_context "" "$install_bin" -m 0755 "$source_file" "$target_bin/gmi" || return 1
        if update_run_bounded_in_target_context "$env_bin" "${prime_env[@]}" "$target_bin/agy-locked" --acfs-prime-settings; then
            log_item "info" "Antigravity locked settings" "model, permissions, and dcg hook primed"
        else
            log_item "warn" "Antigravity locked settings" "model, permissions, or dcg hook could not be primed"
            return 1
        fi
        # The caller records one successful operation only after all launchers
        # and their required settings have been established.
        log_item "info" "agy locked launchers" "$target_bin/agy, $target_bin/agy-locked, $target_bin/gmi"
        return 0
    done

    log_item "warn" "agy locked launchers" "source asset not found"
    return 1
}

# Preserve the Bun package until the native command is installed, selected, and
# executable. The generic rollback retains a payload, but a native installer can
# replace ~/.local/bin/claude with a different symlink; retain that binding too.
update_migrate_bun_claude() {
    local previous_command="$1" target_home="" native_command="" previous_payload=""
    target_home="$(update_target_home "$(update_target_user)")" || return 1
    [[ -n "$target_home" && "$target_home" != / ]] || return 1
    native_command="$target_home/.local/bin/claude"

    local utility="" recovery_dir="" had_native=false activated_alias=false
    local -A migration_bins=()
    for utility in mktemp cp mv readlink ln cmp; do
        migration_bins["$utility"]="$(update_system_binary_path "$utility")" || return 1
    done
    previous_payload="$(update_run_in_target_context "" "${migration_bins[readlink]}" -f -- "$previous_command")" || return 1
    if [[ -e "$native_command" && ! -f "$native_command" && ! -L "$native_command" ]]; then
        printf 'Cannot migrate Claude: native command destination is not a file or symlink.\n' >&2
        return 1
    fi
    recovery_dir="$(update_run_in_target_context "" "${migration_bins[mktemp]}" -d -- \
        "$target_home/.acfs-claude-migration.XXXXXX")" || return 1
    if [[ -e "$native_command" || -L "$native_command" ]]; then
        update_run_in_target_context "" "${migration_bins[cp]}" -a --no-dereference -- \
            "$native_command" "$recovery_dir/original-command" || return 1
        had_native=true
    fi

    local status=0 native_payload="" active_command="" active_payload=""
    update_run_verified_installer claude latest || status=$?
    # A genuine refusal happens before execution. Hold/backoff details prove
    # that provenance: an executed installer can also exit with 93 or 94, in
    # which case its changed command binding still needs recovery.
    case "$status" in
        "$UPDATE_EXIT_CHECKSUM") return "$status" ;;
        "$UPDATE_EXIT_HELD") [[ -z "$UPDATE_LAST_HOLD_DETAILS" ]] || return "$status" ;;
        "$UPDATE_EXIT_ROLLBACK_BACKOFF") [[ -z "$UPDATE_LAST_BACKOFF_DETAILS" ]] || return "$status" ;;
    esac
    if [[ "$status" -eq 0 ]]; then
        native_payload="$(update_run_in_target_context "" "${migration_bins[readlink]}" -f -- "$native_command" 2>/dev/null || true)"
        case "$native_payload" in
            ""|"$previous_payload"|*/.bun/*|*/node_modules/*) status=1 ;;
            *) update_run_smoke_probe "$native_command" --version >/dev/null 2>&1 || status=1 ;;
        esac
    fi

    # A custom primary bin may still select the old Bun symlink. Activate the
    # verified native command there atomically before retiring its package.
    if [[ "$status" -eq 0 && "$previous_command" != "$native_command" \
          && "$previous_command" != "$target_home/.bun/"* ]]; then
        if [[ -L "$previous_command" ]] \
            && update_run_in_target_context "" "${migration_bins[cp]}" -a --no-dereference -- \
                "$previous_command" "$recovery_dir/original-active-command" \
            && update_run_in_target_context "" "${migration_bins[ln]}" -s -- \
                "$native_command" "$recovery_dir/native-command" \
            && update_run_in_target_context "" "${migration_bins[mv]}" -fT -- \
                "$recovery_dir/native-command" "$previous_command"; then
            activated_alias=true
        else
            status=1
        fi
    fi
    if [[ "$status" -eq 0 ]]; then
        active_command="$(update_binary_path claude 2>/dev/null || true)"
        active_payload="$(update_run_in_target_context "" "${migration_bins[readlink]}" -f -- "$active_command" 2>/dev/null || true)"
        if [[ "$active_payload" != "$native_payload" ]] \
            || ! update_run_smoke_probe "$active_command" --version >/dev/null 2>&1; then
            status=1
        fi
    fi

    if [[ "$status" -ne 0 ]]; then
        local native_unchanged=false current_link="" original_link="" recovered=true
        if [[ "$had_native" == true ]]; then
            if [[ -L "$native_command" && -L "$recovery_dir/original-command" ]] \
                && current_link="$(update_run_in_target_context "" "${migration_bins[readlink]}" -- "$native_command")" \
                && original_link="$(update_run_in_target_context "" "${migration_bins[readlink]}" -- "$recovery_dir/original-command")" \
                && [[ "$current_link" == "$original_link" ]]; then
                native_unchanged=true
            elif [[ -f "$native_command" && ! -L "$native_command" \
                    && ! -L "$recovery_dir/original-command" ]] \
                && update_run_in_target_context "" "${migration_bins[cmp]}" -s -- \
                    "$native_command" "$recovery_dir/original-command"; then
                native_unchanged=true
            fi
        fi
        if [[ "$native_unchanged" != true ]]; then
            if [[ -e "$native_command" || -L "$native_command" ]]; then
                update_run_in_target_context "" "${migration_bins[mv]}" -T -- \
                    "$native_command" "$recovery_dir/failed-native-command" || recovered=false
            fi
            if [[ "$recovered" == true && "$had_native" == true ]]; then
                update_run_in_target_context "" "${migration_bins[cp]}" -a --no-dereference -- \
                    "$recovery_dir/original-command" "$native_command" || recovered=false
            fi
        fi
        if [[ "$activated_alias" == true ]]; then
            update_run_in_target_context "" "${migration_bins[mv]}" -fT -- \
                "$recovery_dir/original-active-command" "$previous_command" || recovered=false
        fi
        active_command="$(update_binary_path claude 2>/dev/null || true)"
        if [[ "$recovered" == true ]] && update_run_smoke_probe "$active_command" --version >/dev/null 2>&1; then
            log_to_file "Claude native migration failed; retained the working Bun installation (recovery: $recovery_dir)"
        else
            printf 'Claude migration recovery needs attention; retained command backups: %s\n' "$recovery_dir" >&2
        fi
        return "$status"
    fi

    local bun_bin=""
    bun_bin="$(update_binary_path bun 2>/dev/null || true)"
    if [[ -n "$bun_bin" ]] \
        && update_run_bounded_in_target_context "$bun_bin" remove -g @anthropic-ai/claude-code; then
        log_to_file "Claude native migration verified; retired the Bun package as the target account"
    else
        log_item "warn" "Claude Code" "native command verified; old Bun package retained because cleanup was unavailable or failed"
    fi
    return 0
}

# Bun-managed CLIs may have a Node shebang even on a Bun-only installation.
# Resolve the installed package in the target account and verify its launcher
# before publishing. A failed probe leaves the previous entry in place.
update_reconcile_bun_launcher() {
    local bun_bin="$1" tool="$2" primary_bin="" utility="" utility_path=""
    local probe_timeout="" timeout_bin="" awk_bin="" total_timeout=""
    local -a utility_paths=()
    probe_timeout="${UPDATE_SMOKE_TIMEOUT:-20}"
    if ! update_valid_deadline "$probe_timeout"; then
        printf 'Bun launcher verification requires a positive duration (for example 20, 0.5s, or 2m); UPDATE_SMOKE_TIMEOUT is invalid.\n' >&2
        return 1
    fi
    timeout_bin="$(update_system_binary_path timeout)" || return 1
    awk_bin="$(update_system_binary_path awk)" || return 1
    # At most four probes run: directory lookup, native entry, candidate, and
    # existing launcher. Give each its own budget, plus its kill grace, while
    # retaining an outer bound for target transport and filesystem operations.
    total_timeout="$(LC_ALL=C "$awk_bin" -v duration="$probe_timeout" 'BEGIN {
        unit = substr(duration, length(duration), 1)
        seconds = duration + 0
        if (unit == "m") seconds *= 60
        if (unit == "h") seconds *= 3600
        if (unit == "d") seconds *= 86400
        printf "%.9f\n", 4 * (seconds + 5) + 20
    }')" || return 1
    primary_bin="$(update_runtime_primary_bin_dir)" || return 1
    for utility in bash mkdir mktemp chmod mv rm; do
        utility_path="$(update_system_binary_path "$utility")" || return 1
        utility_paths+=("$utility_path")
    done

    local repair_script=""
    read -r -d '' repair_script <<'BUN_LAUNCHER' || true
set -euo pipefail
unset BASH_ENV ENV
bun_bin="$1" primary_bin="$2" force="$3"
mkdir_bin="$4" mktemp_bin="$5" chmod_bin="$6" mv_bin="$7" rm_bin="$8"
tool="$9" probe_timeout="${10}" timeout_bin="${11}"
launcher="$primary_bin/$tool"
global_bin="" package=""
staged="" query_output=""
trap '[[ -z "$staged" ]] || "$rm_bin" -f -- "$staged"; [[ -z "$query_output" ]] || "$rm_bin" -f -- "$query_output"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# The outer smoke runner captures stdout/stderr to a regular file. Report the
# phase and shell-escaped command before starting it, so even a timeout names
# the exact probe and retains whatever output the tool produced. Diagnostics
# stay on stderr: the Bun global-bin query must parse stdout alone.
launcher_probe() {
    local phase="$1" status=0
    shift
    printf 'Verifying %s (%s; timeout %s):' "$tool" "$phase" "$probe_timeout" >&2
    printf ' %q' "$@" >&2
    printf '\n' >&2
    "$timeout_bin" --kill-after=5s "$probe_timeout" "$@" || status=$?
    if [[ "$status" -ne 0 ]]; then
        printf 'Verification failed for %s (%s; exit %s).\n' "$tool" "$phase" "$status" >&2
        # A missing Node interpreter may legitimately need the Bun launcher.
        # A hung command must remain terminal, preserving the previous entry.
        if [[ "$status" == 124 || "$status" == 137 ]]; then
            exit "$status"
        fi
    fi
    return "$status"
}

# Keep a healthy custom launcher on ordinary updates. --force explicitly
# rebuilds the managed binding, including one whose version probe hangs.
if [[ "$tool" == codex && "$force" != true && -x "$launcher" ]] \
    && launcher_probe "existing launcher" "$launcher" --version; then
    exit 0
fi
if [[ -e "$launcher" && ! -f "$launcher" && ! -L "$launcher" ]]; then
    printf '%s launcher destination is not a file or symlink: %s\n' "${tool^}" "$launcher" >&2
    exit 1
fi
# Ask Bun in the same account, home and environment used for installation.
# Its global config and BUN_INSTALL_BIN can independently select this directory;
# reconstructing it from BUN_INSTALL would bind a stale or missing package.
query_output="$("$mktemp_bin" "${TMPDIR:-/tmp}/acfs-bun-directory.XXXXXXXX")"
# A helper may inherit stdout after Bun itself exits. A regular-file capture
# lets the bounded foreground query finish without waiting for that writer.
# The subshell keeps launcher_probe's terminal timeout status recoverable here.
status=0
(launcher_probe "Bun global directory" "$bun_bin" pm bin -g) > "$query_output" || status=$?
global_bin="$(< "$query_output")"
"$rm_bin" -f -- "$query_output"
query_output=""
if [[ "$status" -ne 0 ]]; then
    [[ -z "$global_bin" ]] || printf 'Bun directory query output: %s\n' "$global_bin" >&2
    printf 'Unable to resolve the Bun global bin directory (exit %s).\n' "$status" >&2
    exit "$status"
fi
if [[ "$global_bin" != /* || "$global_bin" == *$'\n'* || "$global_bin" == *$'\r'* \
      || ! -d "$global_bin" || "$global_bin" -ef / ]]; then
    printf 'Bun returned an invalid global bin directory; keeping the existing %s launcher.\n' "${tool^}" >&2
    exit 1
fi
package="$global_bin/$tool"
if [[ ! -f "$package" ]]; then
    printf 'Bun reported success but the %s package command is missing: %s\n' "${tool^}" "$package" >&2
    exit 1
fi

# Prefer a cloud CLI's own interpreter when its installed entry works.
# Its bin directory may be off PATH, in which case bind that exact entry.
use_native=false
if [[ "$tool" != codex && -x "$package" ]] \
    && launcher_probe "native package" "$package" --version; then
    active="$(type -P "$tool" || true)"
    [[ -z "$active" || ! "$active" -ef "$package" ]] || exit 0
    use_native=true
fi
if [[ "$primary_bin" -ef "$global_bin" ]]; then
    printf 'Cannot replace the %s package with its launcher; choose a primary bin outside %s.\n' "${tool^}" "$global_bin" >&2
    exit 1
fi
"$mkdir_bin" -p -- "$primary_bin"
staged="$("$mktemp_bin" "$primary_bin/.acfs-$tool.XXXXXX")"
if [[ "$use_native" == true ]]; then
    printf '#!/bin/bash\nexec %q "$@"\n' "$package" > "$staged"
else
    printf '#!/bin/bash\nexec %q %q "$@"\n' "$bun_bin" "$package" > "$staged"
fi
"$chmod_bin" 0755 "$staged"
launcher_probe "candidate launcher" "$staged" --version || exit $?
if [[ "$tool" != codex && "$force" != true && -x "$launcher" ]] \
    && launcher_probe "existing launcher" "$launcher" --version; then
    exit 0
fi
"$mv_bin" -fT -- "$staged" "$launcher"
staged=""
BUN_LAUNCHER

    # The outer deadline covers the complete bounded sequence, rather than
    # making every healthy startup compete for one probe's allowance. -p
    # ignores inherited Bash startup files/functions in the target account.
    local UPDATE_SMOKE_TIMEOUT="$total_timeout"
    update_run_smoke_probe "${utility_paths[0]}" --noprofile --norc -p -c \
        "$repair_script" _ "$bun_bin" "$primary_bin" "$FORCE_MODE" "${utility_paths[@]:1}" \
        "$tool" "$probe_timeout" "$timeout_bin"
}

# A broken executable cannot repair itself. The verified OMP installer replaces
# its destination even at the current version; bind it to the selected bin dir.
update_reinstall_omp() {
    local omp_dir="" omp_binary="" output="" status=0
    omp_dir="$(update_runtime_primary_bin_dir)" || return 1
    omp_binary="$omp_dir/omp"
    if [[ -e "$omp_binary" && ! -f "$omp_binary" ]]; then
        printf 'Cannot reinstall OMP over a non-file destination: %s\n' "$omp_binary" >&2
        return 1
    fi

    update_run_verified_installer_with_env omp "PI_INSTALL_DIR=$omp_dir" --binary || return $?

    # A different PATH copy cannot prove that this repair installed anything.
    # Upstream publishes a regular executable, replacing any old launcher link.
    if [[ ! -f "$omp_binary" || ! -x "$omp_binary" || -L "$omp_binary" ]]; then
        printf 'OMP installer did not publish its executable at %s\n' "$omp_binary" >&2
        return 1
    fi
    output="$(update_run_smoke_probe "$omp_binary" --version)" || status=$?
    if [[ "$status" -ne 0 ]]; then
        [[ -z "$output" ]] || printf '%s\n' "$output" >&2
        printf 'OMP version verification failed (exit %s): %s\n' "$status" "$omp_binary" >&2
        # A native exit cannot claim that checksum verification refused to run.
        [[ "$status" != "$UPDATE_EXIT_CHECKSUM" ]] || status=1
        return "$status"
    fi
    if [[ -z "${output//[[:space:]]/}" ]]; then
        printf 'OMP version verification returned no version: %s\n' "$omp_binary" >&2
        return 1
    fi
    printf '%s\n' "$output"
}

# OpenCode's private vendor directory is in updater discovery, but absent
# from the user's normal PATH. Complete the manifest's public command link
# on both a verified repair and a native upgrade of an orphaned payload.
update_opencode_command() {
    local current="$1" home="$2" primary="" payload="" launcher=""
    local readlink_bin="" mkdir_bin="" ln_bin="" resolved=""
    [[ -n "$home" ]] || return 1
    payload="$home/.opencode/bin/opencode"
    if [[ "$FORCE_MODE" != true ]] || {
        [[ "${ACFS_STATE_SELECTION_MODE:-}" == legacy && -n "$current" && ! "$current" -ef "$payload" ]]
    }; then
        # Preserve native updates for standalone installations. Only the
        # private vendor payload needs a missing primary-bin link restored.
        local status=0
        update_native_tool_and_verify "$current" "${UPDATE_OPENCODE_TIMEOUT:-600}" upgrade || status=$?
        # Only a verified installer refusal can classify an update as blocked.
        [[ "$status" != "$UPDATE_EXIT_CHECKSUM" ]] || return 1
        [[ "$status" == 0 ]] || return "$status"
        [[ "$current" == "$payload" ]] || return 0
    fi

    primary="$(update_runtime_primary_bin_dir)" || return 1
    launcher="$primary/opencode"
    if [[ -L "$payload" || ( -e "$payload" && ! -f "$payload" ) ]]; then
        printf 'Refusing unsafe OpenCode installer destination: %s\n' "$payload" >&2
        return 1
    fi
    if [[ -L "$launcher" ]]; then
        # A dangling link to the manifest destination is recoverable.
        readlink_bin="$(update_system_binary_path readlink)" || return 1
        resolved="$(update_run_in_target_context "" "$readlink_bin" -m -- "$launcher")" || return 1
        if [[ "$resolved" != "$payload" && ! "$launcher" -ef "$payload" ]]; then
            printf 'Refusing to replace an unrelated OpenCode link: %s\n' "$launcher" >&2
            return 1
        fi
    elif [[ -e "$launcher" && ! "$primary" -ef "${payload%/*}" ]]; then
        printf 'Refusing to replace an unrelated OpenCode command: %s\n' "$launcher" >&2
        return 1
    fi

    if [[ "$FORCE_MODE" == true ]]; then
        # The vendor checks any opencode on PATH and may exit without
        # installing. Keep the broken command off that path and leave shell
        # startup files alone. The shared verifier owns snapshots and rollback.
        local stat_bin="" previous="" installed=""
        if [[ -f "$payload" ]]; then
            stat_bin="$(update_system_binary_path stat)" || return 1
            previous="$(update_run_in_target_context "" "$stat_bin" -c '%d:%i:%z' -- "$payload")" || return 1
        fi
        update_run_verified_installer_with_env opencode "PATH=/usr/sbin:/usr/bin:/sbin:/bin" --no-modify-path || return $?
        # Even this reduced PATH can contain a system installation. A zero
        # exit and a working but unchanged old payload do not prove a repair.
        if [[ -n "$previous" ]]; then
            installed="$(update_run_in_target_context "" "$stat_bin" -c '%d:%i:%z' -- "$payload")" || return 1
            if [[ "$previous" == "$installed" ]]; then
                printf 'OpenCode installer did not replace the existing command at %s\n' "$payload" >&2
                return 1
            fi
        fi
    fi
    [[ -f "$payload" && -x "$payload" && ! -L "$payload" ]] || return 1
    if [[ ! -e "$launcher" && ! -L "$launcher" ]]; then
        mkdir_bin="$(update_system_binary_path mkdir)" || return 1
        ln_bin="$(update_system_binary_path ln)" || return 1
        update_run_in_target_context "" "$mkdir_bin" -p -- "$primary" || return 1
        # No replacement, including if a competing writer won the race.
        update_run_in_target_context "" "$ln_bin" -sT -- "$payload" "$launcher" || return 1
    fi
    [[ "$launcher" -ef "$payload" ]] || return 1
    update_verify_native_command "$launcher" || return 1
}

update_agents() {
    if [[ "$UPDATE_AGENTS" != "true" ]]; then
        return 0
    fi
    update_load_module_selection || return 1
    update_selection_has_prefix agents. || return 0

    local target_user=""
    local target_home=""
    target_user="$(update_target_user)"
    target_home="$(update_target_home "$target_user" 2>/dev/null || true)"

    log_section "Coding Agents"

    # Claude Code - can update without bun; supports install/reinstall with --force.
    #
    # A forced Bun-to-native migration keeps the working package and command
    # bindings until the verified replacement is ready.
    local claude_path=""
    claude_path="$(update_binary_path claude 2>/dev/null || true)"
    local bun_claude_detected=false

    # Check if claude is bun-installed. This can happen in two ways:
    # 1. Direct path: ~/.bun/bin/claude
    # 2. Symlink: ~/.local/bin/claude -> ~/.bun/bin/claude (created by installer)
    # We need to resolve symlinks to detect case 2.
    if [[ -n "$claude_path" ]]; then
        local resolved_path="$claude_path"
        if [[ -L "$claude_path" ]]; then
            resolved_path=$(readlink -f "$claude_path" 2>/dev/null) || resolved_path="$claude_path"
        fi
        if [[ "$claude_path" == *".bun"* || "$claude_path" == *"node_modules"* || \
              "$resolved_path" == *".bun"* || "$resolved_path" == *"node_modules"* ]]; then
            bun_claude_detected=true
        fi
    fi

    if ! update_module_is_selected agents.claude; then
        log_item "skip" "Claude Code" "$(update_module_skip_reason agents.claude)"
    elif update_skip_held_tool claude "Claude Code"; then
        :
    elif [[ -n "$claude_path" ]] && [[ "$bun_claude_detected" != "true" || "$FORCE_MODE" != "true" ]]; then
        capture_version_before "claude"

        # Verification already refreshes metadata once. A refused pin cannot
        # be repaired by rerunning the same installer as a "reinstall".
        local claude_update_status=0
        run_cmd_claude_update || claude_update_status=$?
        if [[ "$claude_update_status" != 0 && "$claude_update_status" != "$UPDATE_EXIT_CHECKSUM" ]]; then
            log_to_file "Claude update failed, attempting reinstall via official installer"
            if update_require_security; then
                # INTENTIONAL: verified installer is the correct fallback for failed updates.
                # Keep the same watchdog as the first attempt: run_cmd cannot bound a
                # shell function, and a hung claude.ai installer is exactly why the
                # first attempt has a timeout (#125).
                run_cmd "Claude Code (reinstall)" _run_claude_installer_with_timeout "${CLAUDE_INSTALLER_TIMEOUT:-300}"
            else
                log_item "fail" "Claude Code" "update failed and reinstall unavailable (missing security.sh)"
            fi
        fi

        # Show version change without double-counting (run_cmd already incremented SUCCESS_COUNT)
        if capture_version_after "claude"; then
            update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[claude]}" "${VERSION_AFTER[claude]}"
        fi
    elif [[ "$FORCE_MODE" == "true" ]]; then
        capture_version_before "claude"
        if update_require_security; then
            # INTENTIONAL: verified installer is the correct path for fresh installs
            if [[ "$bun_claude_detected" == "true" ]]; then
                run_cmd "Claude Code (native migration)" update_migrate_bun_claude "$claude_path"
            else
                run_cmd "Claude Code (install)" update_run_verified_installer claude latest
            fi
            if capture_version_after "claude"; then
                update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[claude]}" "${VERSION_AFTER[claude]}"
            fi
        else
            log_item "fail" "Claude Code" "not installed and install unavailable (missing security.sh/checksums.yaml)"
        fi
    else
        log_item "skip" "Claude Code" "not installed (use --force to install)"
    fi

    local bun_bin=""
    bun_bin="$(update_binary_path bun 2>/dev/null || true)"

    # Codex CLI via bun (--trust allows postinstall scripts)
    # Uses fallback chain: @latest -> unversioned -> pinned 0.87.0
    # npm can 404 briefly after publishing; pinned version is reliable fallback
    if ! update_module_is_selected agents.codex; then
        log_item "skip" "Codex CLI" "$(update_module_skip_reason agents.codex)"
    elif update_skip_held_tool codex "Codex CLI"; then
        :
    elif [[ -z "$bun_bin" ]]; then
        # One line for one cause: a missing Bun only matters through Codex, so
        # it is reported once, against Codex (it used to be a Bun line plus a
        # Codex line). Not a failure when there is no Codex to update.
        if update_missing_runtime_install_is_previewed lang.bun bun; then
            run_cmd "Codex CLI (after Bun installation)" update_run_bounded_in_target_context \
                bun install -g --trust @openai/codex@latest
        elif update_binary_exists codex || [[ "$FORCE_MODE" == "true" ]]; then
            log_item "fail" "Codex CLI" "Bun not installed (required for Codex updates)"
        else
            log_item "skip" "Codex CLI" "not installed; Bun not installed either"
        fi
    elif update_binary_exists codex || [[ "$FORCE_MODE" == "true" ]]; then
        local codex_fallback_version="0.87.0"

        capture_version_before "codex"
        
        log_item "run" "Codex CLI"
        local success=false
        local output=""
        local max_attempts
        max_attempts="$(update_retry_max_attempts)"
        
        if [[ "$DRY_RUN" == "true" ]]; then
            log_item "skip" "Codex CLI" "dry-run"
        else
            for pkg in "@openai/codex@latest" "@openai/codex" "@openai/codex@$codex_fallback_version"; do
                # The pinned fallback exists for fresh installs when the registry
                # briefly 404s a new release. Never let it downgrade a newer,
                # working codex just because the latest lookups failed.
                if [[ "$pkg" == "@openai/codex@$codex_fallback_version" ]]; then
                    local existing_codex_version=""
                    existing_codex_version="$(printf '%s\n' "${VERSION_BEFORE[codex]:-}" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)"
                    if [[ -n "$existing_codex_version" ]] && \
                       [[ "$(printf '%s\n' "$codex_fallback_version" "$existing_codex_version" | sort -V | tail -1)" != "$codex_fallback_version" ]]; then
                        log_to_file "Skipping pinned fallback $pkg: installed codex $existing_codex_version is newer"
                        continue
                    fi
                fi
                log_to_file "Trying bun install $pkg"
                local attempt=1
                while [[ $attempt -le $max_attempts ]]; do
                    if output=$(update_run_bounded_in_target_context "$bun_bin" install -g --trust "$pkg" 2>&1); then
                        success=true
                        break 2
                    fi
                    if [[ $attempt -lt $max_attempts ]]; then
                        sleep "$(update_retry_sleep_seconds "$attempt")"
                    fi
                    attempt=$((attempt + 1))
                done
                log_to_file "Failed $pkg after $max_attempts attempts: $output"
            done
            
            if [[ "$success" == "true" ]]; then
                local codex_verify_status=0
                output="$(update_reconcile_bun_launcher "$bun_bin" codex 2>&1)" || codex_verify_status=$?
                [[ -z "$output" ]] || log_to_file "Codex launcher verification: $output"
                if [[ "$codex_verify_status" -eq 0 ]]; then
                    update_finish_cmd_ok "Codex CLI"
                else
                    update_finish_cmd_fail "Codex CLI" "launcher verification failed (exit $codex_verify_status)"
                fi
            else
                log_to_file "All Codex install attempts failed. Last output: $output"
                update_finish_cmd_fail "Codex CLI"
            fi
        fi

        # Show version change without double-counting
        if capture_version_after "codex"; then
            update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[codex]}" "${VERSION_AFTER[codex]}"
        fi
    else
        log_item "skip" "Codex CLI" "not installed (use --force to install)"
    fi

    # Antigravity CLI is a standalone native binary; keep the real binary updated
    # and refresh the ACFS locked launchers (`agy-locked`, `agy`, and `gmi`).
    local agy_bin=""
    if update_binary_exists agy-real; then
        agy_bin="$(update_binary_path agy-real 2>/dev/null || true)"
    elif update_binary_exists agy; then
        agy_bin="$(update_binary_path agy 2>/dev/null || true)"
    fi

    # A rejected native replacement must not be launched again merely to
    # display its version with the much longer update deadline.
    local native_failures_before=0
    if ! update_module_is_selected agents.antigravity; then
        log_item "skip" "Antigravity CLI" "$(update_module_skip_reason agents.antigravity)"
    elif update_skip_held_tool antigravity "Antigravity CLI"; then
        :
    elif [[ "$FORCE_MODE" == "true" ]]; then
        capture_version_before "agy"
        run_cmd "Antigravity CLI (reinstall)" update_reinstall_antigravity
        if capture_version_after "agy"; then
            update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[agy]}" "${VERSION_AFTER[agy]}"
        fi
    elif [[ -n "$agy_bin" ]]; then
        capture_version_before "agy"
        native_failures_before="$FAIL_COUNT"
        run_cmd "Antigravity CLI" update_native_tool_and_verify "$agy_bin" "${UPDATE_CMD_TIMEOUT:-1800}" update
        if [[ "$FAIL_COUNT" -eq "$native_failures_before" ]] && capture_version_after "agy"; then
            update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[agy]}" "${VERSION_AFTER[agy]}"
        fi
        run_cmd "Antigravity locked launchers" update_install_agy_locked_launchers
    else
        log_item "skip" "Antigravity CLI" "not installed (use --force to install)"
    fi

    # oh-my-pi (omp) normally uses its native updater. --force installs or
    # repairs it through the verified installer even when a broken binary exists.
    if ! update_module_is_selected agents.omp; then
        log_item "skip" "oh-my-pi (omp)" "$(update_module_skip_reason agents.omp)"
    elif update_skip_held_tool omp "oh-my-pi (omp)"; then
        :
    elif update_binary_exists omp && [[ "$FORCE_MODE" != "true" ]]; then
        local omp_bin=""
        omp_bin="$(update_binary_path omp 2>/dev/null || true)"
        capture_version_before "omp"
        native_failures_before="$FAIL_COUNT"
        run_cmd "oh-my-pi (omp)" update_native_tool_and_verify "$omp_bin" "${UPDATE_CMD_TIMEOUT:-1800}" update
        if [[ "$FAIL_COUNT" -eq "$native_failures_before" ]] && capture_version_after "omp"; then
            update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[omp]}" "${VERSION_AFTER[omp]}"
        fi
    elif [[ "$FORCE_MODE" == "true" ]]; then
        capture_version_before "omp"
        if update_require_security; then
            run_cmd "oh-my-pi (install/reinstall)" update_reinstall_omp
            if capture_version_after "omp"; then
                update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[omp]}" "${VERSION_AFTER[omp]}"
            fi
        else
            log_item "fail" "oh-my-pi (omp)" "not installed and install unavailable (missing security.sh/checksums.yaml)"
        fi
    else
        log_item "skip" "oh-my-pi (omp)" "not installed (use --force to install)"
    fi

    # Keep mise in control of its own wrapper even on forced updates.
    if ! update_module_is_selected agents.opencode; then
        log_item "skip" "OpenCode" "$(update_module_skip_reason agents.opencode)"
    elif update_skip_held_tool opencode "OpenCode"; then
        :
    elif update_binary_exists opencode || [[ "$FORCE_MODE" == true ]]; then
        local opencode_bin=""
        opencode_bin="$(update_binary_path opencode 2>/dev/null || true)"
        if [[ -f "$opencode_bin" ]] && grep -q 'exec mise x' "$opencode_bin" 2>/dev/null; then
            # Omarchy's mise wrapper (omarchy-mise-install) runs `mise use -g`
            # on every launch, so it is already current; `opencode upgrade`
            # under mise hung for 4.5 days on omarchy holding the update lock.
            log_item "skip" "OpenCode" "managed by a mise wrapper (updates itself on launch)"
        else
            # A broken old executable may hang. Do not launch it to display
            # the previous version when the user has requested a repair.
            if [[ "$FORCE_MODE" == true ]]; then
                VERSION_BEFORE[opencode]=unknown
            else
                capture_version_before "opencode"
            fi
            native_failures_before="$FAIL_COUNT"
            run_cmd "OpenCode" update_opencode_command "$opencode_bin" "$target_home"
            if [[ "$DRY_RUN" != true && "$FAIL_COUNT" -eq "$native_failures_before" ]] && capture_version_after "opencode"; then
                update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[opencode]}" "${VERSION_AFTER[opencode]}"
            fi
        fi
    else
        log_item "skip" "OpenCode" "not installed (use --force to install)"
    fi

    # Grok CLI has no documented native self-update; refresh by re-running the
    # verified installer. GROK_BIN_DIR keeps the binary in the ACFS bin dir
    # instead of the upstream default ~/.grok/bin.
    if ! update_module_is_selected agents.grok; then
        log_item "skip" "Grok CLI" "$(update_module_skip_reason agents.grok)"
    elif update_skip_held_tool grok "Grok CLI"; then
        :
    elif update_binary_exists grok || [[ "$FORCE_MODE" == "true" ]]; then
        if update_require_security; then
            local grok_bin_dir=""
            grok_bin_dir="$(update_runtime_primary_bin_dir 2>/dev/null || true)"
            capture_version_before "grok"
            if [[ -n "$grok_bin_dir" ]]; then
                run_cmd "Grok CLI" update_run_verified_installer_with_env grok "GROK_BIN_DIR=$grok_bin_dir"
            else
                run_cmd "Grok CLI" update_run_verified_installer grok
            fi
            if capture_version_after "grok"; then
                update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[grok]}" "${VERSION_AFTER[grok]}"
            fi
        elif update_binary_exists grok; then
            log_item "fail" "Grok CLI" "update unavailable (missing security.sh/checksums.yaml)"
        else
            log_item "fail" "Grok CLI" "not installed and install unavailable (missing security.sh/checksums.yaml)"
        fi
    else
        log_item "skip" "Grok CLI" "not installed (use --force to install)"
    fi
}

# Claude uses the same target-account payload deadline as other verified
# installers. Killing an outer verifier shell leaves its timeout/installer
# descendants alive and prevents cleanup or rollback from finishing. Keep the
# verifier synchronous and scope the shorter limit to this invocation. Network
# acquisition retains security.sh's independent transfer/retry bounds; this is
# an installer-execution limit, not a deadline for the complete update job.
# Preserve native statuses, including 124/137; the shared KILL deadline returns
# 137, which by itself cannot distinguish expiry from a native installer exit.
_run_claude_installer_with_timeout() {
    local UPDATE_CMD_TIMEOUT="${1:-300}"
    update_run_verified_installer claude latest
}

# Helper for Claude update with proper error handling
# FIX(bd-gsjqf.2): Replaced bare "claude update --channel latest" (flag does not exist)
# with update_run_verified_installer which uses the official install.sh script.
# See: https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues/125
run_cmd_claude_update() {
    local desc="Claude Code (verified installer)"
    local cmd_display="update_run_verified_installer claude latest"
    local claude_installer_timeout="${CLAUDE_INSTALLER_TIMEOUT:-300}"
    local claude_timeout_display="$claude_installer_timeout"
    [[ "$claude_timeout_display" == *[smhd] ]] || claude_timeout_display+="s"

    log_to_file "Running: $cmd_display (installer execution limit: $claude_timeout_display)"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_item "skip" "$desc" "dry-run: $cmd_display"
        return 0
    fi

    # Account for intentional skips before execution so the counters and
    # operator-visible hold/backoff details remain in this shell (#357).
    if update_tool_hold_details "claude"; then
        log_item "skip" "$desc" "HELD: $UPDATE_LAST_HOLD_DETAILS"
        update_note_held_tool "claude"
        return 0
    fi
    local backoff_current_sha=""
    if update_rollback_state_lookup "claude" >/dev/null 2>&1 \
        && update_require_security >/dev/null 2>&1; then
        backoff_current_sha="$(get_checksum claude)"
    fi
    if update_tool_rollback_backoff_details "claude" "$backoff_current_sha"; then
        log_item "skip" "$desc" "BACKOFF: $UPDATE_LAST_BACKOFF_DETAILS"
        update_note_backoff_failure "$desc"
        return 0
    fi

    log_item "run" "$desc"

    local exit_code=0

    if [[ "$VERBOSE" == "true" ]]; then
        update_run_logged_passthrough _run_claude_installer_with_timeout \
            "$claude_installer_timeout" || exit_code=$?
    else
        # A child can inherit stdout even when its parent has completed. Use
        # the shared file capture instead of waiting for a pipe to reach EOF.
        update_capture_command _run_claude_installer_with_timeout \
            "$claude_installer_timeout" || exit_code=$?
        [[ -n "$UPDATE_LAST_COMMAND_OUTPUT" ]] && log_to_file "Output: $UPDATE_LAST_COMMAND_OUTPUT"
    fi

    # This typed result crosses the target-account process boundary;
    # do not infer checksum failures from log text or a stale shell global.
    if [[ $exit_code -eq $UPDATE_EXIT_CHECKSUM ]]; then
        update_finish_cmd_pin_failure "$desc"
        return "$exit_code"
    fi

    if [[ $exit_code -eq 0 ]]; then
        if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
            echo -e "\033[1A\033[2K  ${GREEN}[ok]${NC} $desc"
        elif [[ "$QUIET" != "true" ]]; then
            echo -e "  ${GREEN}[ok]${NC} $desc"
        fi
        log_to_file "Success: $desc"
        ((SUCCESS_COUNT += 1))
        return 0
    else
        if [[ "$QUIET" != "true" ]] && [[ "$VERBOSE" != "true" ]]; then
            echo -e "\033[1A\033[2K  ${YELLOW}[retry]${NC} $desc"
        elif [[ "$QUIET" != "true" ]]; then
            echo -e "  ${YELLOW}[retry]${NC} $desc"
        fi
        log_to_file "Failed: $desc (exit code: $exit_code; installer execution limit: $claude_timeout_display), will try reinstall"
        return 1
    fi
}

supabase_release_update_script() {
    declare -f update_system_binary_path
    cat <<'EOF'
set -euo pipefail

supabase_system_binary_path() {
  local name="${1:-}"
  local candidate=""

  [[ -n "$name" ]] || return 1
  case "$name" in
    .|..) return 1 ;;
    *[!A-Za-z0-9._+-]*) return 1 ;;
  esac

  for candidate in \
    "/usr/bin/$name" \
    "/bin/$name" \
    "/usr/local/bin/$name" \
    "/usr/local/sbin/$name" \
    "/usr/sbin/$name" \
    "/sbin/$name"
  do
    [[ -x "$candidate" ]] || continue
    printf '%s\n' "$candidate"
    return 0
  done

  return 1
}

SUPABASE_TIMEOUT_BIN="$(update_system_binary_path timeout)" || {
  echo "Supabase CLI: GNU timeout required for post-install verification" >&2
  exit 127
}
SUPABASE_CURL_BIN="$(supabase_system_binary_path curl 2>/dev/null || true)"
SUPABASE_CURL_ARGS=(--connect-timeout 30 --max-time 300 -fsSL)
if [[ -n "$SUPABASE_CURL_BIN" ]] && curl_help="$("$SUPABASE_CURL_BIN" --help all 2>/dev/null)" && [[ "$curl_help" == *"--proto"* ]]; then
  SUPABASE_CURL_ARGS=(--proto '=https' --proto-redir '=https' --connect-timeout 30 --max-time 300 -fsSL)
fi
unset curl_help

supabase_curl() {
  if [[ -z "$SUPABASE_CURL_BIN" || ! -x "$SUPABASE_CURL_BIN" ]]; then
    echo "Supabase CLI: trusted curl not found" >&2
    return 127
  fi

  "$SUPABASE_CURL_BIN" "${SUPABASE_CURL_ARGS[@]}" "$@"
}

supabase_sha256_file() {
  local filepath="$1"
  local sha_bin=""
  local output=""
  local hash=""

  if sha_bin="$(supabase_system_binary_path sha256sum 2>/dev/null)"; then
    output="$("$sha_bin" "$filepath")" || return 1
  elif sha_bin="$(supabase_system_binary_path shasum 2>/dev/null)"; then
    output="$("$sha_bin" -a 256 "$filepath")" || return 1
  else
    echo "Supabase CLI: no trusted SHA256 tool available (need sha256sum or shasum)" >&2
    return 1
  fi

  read -r hash _ <<< "$output"
  [[ -n "$hash" ]] || return 1
  printf '%s\n' "$hash"
}

arch=""
case "$(uname -m)" in
  x86_64) arch="amd64" ;;
  aarch64|arm64) arch="arm64" ;;
  *)
    echo "Supabase CLI: unsupported architecture ($(uname -m))" >&2
    exit 1
    ;;
esac

release_url="$(supabase_curl -o /dev/null -w '%{url_effective}\n' "https://github.com/supabase/cli/releases/latest" 2>/dev/null)" || true
tag="${release_url##*/}"
if [[ -z "$tag" ]] || [[ "$tag" != v* ]]; then
  echo "Supabase CLI: failed to resolve latest release tag" >&2
  exit 1
fi

version="${tag#v}"
base_url="https://github.com/supabase/cli/releases/download/${tag}"
tarball="supabase_${version}_linux_${arch}.tar.gz"
# Supabase CLI v2.99.0 (2026-05-18) renamed the per-version asset to plain
# `checksums.txt`. Older releases still ship `supabase_${version}_checksums.txt`.
# Try the new name first, then fall back to the legacy one so both work. (#282)
checksums_new="checksums.txt"
checksums_legacy="supabase_${version}_checksums.txt"

tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/acfs-supabase.XXXXXX" 2>/dev/null)" || tmp_dir=""
tmp_tgz="$(mktemp "${TMPDIR:-/tmp}/acfs-supabase.tgz.XXXXXX" 2>/dev/null)" || tmp_tgz=""
tmp_checksums="$(mktemp "${TMPDIR:-/tmp}/acfs-supabase.sha.XXXXXX" 2>/dev/null)" || tmp_checksums=""
extracted_bin=""

if [[ -z "$tmp_dir" ]] || [[ -z "$tmp_tgz" ]] || [[ -z "$tmp_checksums" ]]; then
  echo "Supabase CLI: failed to create temp files" >&2
  exit 1
fi

cleanup() {
  [[ -n "${tmp_tgz:-}" ]] && rm -f "$tmp_tgz" 2>/dev/null || true
  [[ -n "${tmp_checksums:-}" ]] && rm -f "$tmp_checksums" 2>/dev/null || true
  [[ -n "${extracted_bin:-}" ]] && rm -f "$extracted_bin" 2>/dev/null || true
  if [[ -n "${tmp_dir:-}" ]] && [[ -d "$tmp_dir" ]]; then
    find "$tmp_dir" -type f -delete 2>/dev/null || true
    find "$tmp_dir" -depth -type d -empty -delete 2>/dev/null || true
  fi
}
trap cleanup EXIT

if ! supabase_curl -o "$tmp_tgz" "${base_url}/${tarball}" 2>/dev/null; then
  echo "Supabase CLI: failed to download ${tarball}" >&2
  exit 1
fi
if ! supabase_curl -o "$tmp_checksums" "${base_url}/${checksums_new}" 2>/dev/null \
   && ! supabase_curl -o "$tmp_checksums" "${base_url}/${checksums_legacy}" 2>/dev/null; then
  echo "Supabase CLI: failed to download checksums (tried ${checksums_new} and ${checksums_legacy})" >&2
  exit 1
fi

expected_sha="$(awk -v tb="$tarball" '$2 == tb {print $1; exit}' "$tmp_checksums" 2>/dev/null)"
if [[ -z "$expected_sha" ]]; then
  echo "Supabase CLI: checksum entry not found for ${tarball}" >&2
  exit 1
fi

actual_sha=""
if ! actual_sha="$(supabase_sha256_file "$tmp_tgz")"; then
  exit 1
fi

if [[ -z "$actual_sha" ]] || [[ "$actual_sha" != "$expected_sha" ]]; then
  echo "Supabase CLI: checksum mismatch" >&2
  echo "  Expected: $expected_sha" >&2
  echo "  Actual:   ${actual_sha:-<missing>}" >&2
  exit 1
fi

if ! tar -xzf "$tmp_tgz" -C "$tmp_dir" --no-same-owner --no-same-permissions supabase 2>/dev/null; then
  tar -xzf "$tmp_tgz" -C "$tmp_dir" --no-same-owner --no-same-permissions 2>/dev/null || {
    echo "Supabase CLI: failed to extract tarball" >&2
    exit 1
  }
fi

extracted_bin="$tmp_dir/supabase"
if [[ ! -f "$extracted_bin" ]]; then
  extracted_bin="$(find "$tmp_dir" -maxdepth 2 -type f -name supabase -print -quit 2>/dev/null || true)"
fi
if [[ -z "$extracted_bin" ]] || [[ ! -f "$extracted_bin" ]]; then
  echo "Supabase CLI: binary not found after extract" >&2
  exit 1
fi

mkdir -p "${ACFS_PRIMARY_BIN_DIR:-${ACFS_BIN_DIR:-$HOME/.local/bin}}"
install -m 0755 "$extracted_bin" "${ACFS_PRIMARY_BIN_DIR:-${ACFS_BIN_DIR:-$HOME/.local/bin}}/supabase"

# Post-install smoke test. The supabase binary is ~115MB, and this is its
# first exec, so the kernel faults it in from cold page cache. On a host under
# IO pressure that read can take far longer than a trivial `--version`
# suggests, so a short timeout reports "installed but failed to run" for an
# install that is actually fine. Retry with a generous budget before failing.
supabase_installed_bin="${ACFS_PRIMARY_BIN_DIR:-${ACFS_BIN_DIR:-$HOME/.local/bin}}/supabase"
supabase_smoke_ok=""
for supabase_attempt in 1 2 3; do
  if "$SUPABASE_TIMEOUT_BIN" --kill-after=5s 60s "$supabase_installed_bin" --version >/dev/null 2>&1; then
    supabase_smoke_ok=1
    break
  fi
  if [[ "$supabase_attempt" -lt 3 ]]; then
    sleep 2
  fi
done
if [[ -z "$supabase_smoke_ok" ]]; then
  echo "Supabase CLI: installed but failed to run" >&2
  exit 1
fi
EOF
}

update_bun_cloud_package() {
    local bun_bin="$1" package="$2" status=0
    local tool="${package%@latest}"
    # Give bin discovery and each cold CLI startup its own bounded probe.
    # Keep an operator's explicit smoke timeout unless overridden for cloud.
    local deadline="${ACFS_UPDATE_CLOUD_VERIFY_TIMEOUT:-${UPDATE_SMOKE_TIMEOUT:-90s}}"
    if ! update_valid_deadline "$deadline"; then
        printf 'Invalid cloud verification deadline. Set ACFS_UPDATE_CLOUD_VERIFY_TIMEOUT to a positive duration such as 90s or 2m.\n' >&2
        return 1
    fi
    update_run_bounded_in_target_context "$bun_bin" install -g --trust "$package" || return $?
    UPDATE_SMOKE_TIMEOUT="$deadline" update_reconcile_bun_launcher "$bun_bin" "$tool" || status=$?
    if (( status != 0 )); then
        # The registry operation succeeded. A launcher failure is terminal,
        # even if the version probe printed a transient-looking diagnostic.
        printf 'POST-INSTALL VERIFICATION FAILED for %s (exit %s, deadline %s)\n' "$tool" "$status" "$deadline" >&2
    fi
    return "$status"
}

update_cloud() {
    if [[ "$UPDATE_CLOUD" != "true" ]]; then
        return 0
    fi
    update_load_module_selection || return 1

    log_section "Cloud CLIs"

    local bun_bin=""
    local has_bun=false
    bun_bin="$(update_binary_path bun 2>/dev/null || true)"
    [[ -n "$bun_bin" ]] && has_bun=true

    # Wrangler (--trust allows postinstall scripts for native binaries)
    if ! update_module_is_selected cloud.wrangler; then
        log_item "skip" "Wrangler" "$(update_module_skip_reason cloud.wrangler)"
    elif update_skip_held_tool wrangler "Wrangler (Cloudflare)"; then
        :
    elif update_binary_exists wrangler || [[ "$FORCE_MODE" == "true" ]]; then
        if [[ "$has_bun" == "true" ]]; then
            run_cmd_bun_with_retry "Wrangler (Cloudflare)" update_bun_cloud_package "$bun_bin" wrangler@latest
        elif update_missing_runtime_install_is_previewed lang.bun bun; then
            run_cmd "Wrangler (Cloudflare, after Bun installation)" update_run_bounded_in_target_context \
                bun install -g --trust wrangler@latest
        else
            log_item "fail" "Wrangler (Cloudflare)" "bun not installed (required)"
        fi
    else
        log_item "skip" "Wrangler" "not installed"
    fi

    # Supabase (verified GitHub release binary; installed to ~/.local/bin)
    if ! update_module_is_selected cloud.supabase; then
        log_item "skip" "Supabase CLI" "$(update_module_skip_reason cloud.supabase)"
    elif update_skip_held_tool supabase "Supabase CLI"; then
        :
    elif update_binary_exists supabase || [[ "$FORCE_MODE" == "true" ]]; then
        local supabase_primary_bin=""
        capture_version_before "supabase"
        supabase_primary_bin="$(update_runtime_primary_bin_dir 2>/dev/null || true)"
        if [[ -z "$supabase_primary_bin" ]]; then
            log_item "fail" "Supabase CLI" "unable to resolve target install bin"
        else
            run_cmd "Supabase CLI" update_run_in_target_context "ACFS_PRIMARY_BIN_DIR=$supabase_primary_bin" bash -c "$(supabase_release_update_script)"
            # Refresh PATH in case the target bin was created during install.
            ensure_path
            if capture_version_after "supabase"; then
                update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[supabase]}" "${VERSION_AFTER[supabase]}"
            fi
        fi
    else
        log_item "skip" "Supabase CLI" "not installed"
    fi

    # Vercel (--trust allows postinstall scripts for native binaries)
    if ! update_module_is_selected cloud.vercel; then
        log_item "skip" "Vercel CLI" "$(update_module_skip_reason cloud.vercel)"
    elif update_skip_held_tool vercel "Vercel CLI"; then
        :
    elif update_binary_exists vercel || [[ "$FORCE_MODE" == "true" ]]; then
        if [[ "$has_bun" == "true" ]]; then
            run_cmd_bun_with_retry "Vercel CLI" update_bun_cloud_package "$bun_bin" vercel@latest
        elif update_missing_runtime_install_is_previewed lang.bun bun; then
            run_cmd "Vercel CLI (after Bun installation)" update_run_bounded_in_target_context \
                bun install -g --trust vercel@latest
        else
            log_item "fail" "Vercel CLI" "bun not installed (required)"
        fi
    else
        log_item "skip" "Vercel CLI" "not installed"
    fi

    # GitHub CLI (gh) - update extensions
    local gh_bin=""
    gh_bin="$(update_binary_path gh 2>/dev/null || true)"
    if ! update_module_is_selected cli.modern; then
        log_item "skip" "GitHub CLI" "$(update_module_skip_reason cli.modern)"
    elif update_skip_held_tool gh "GitHub CLI extensions"; then
        :
    elif [[ -n "$gh_bin" ]]; then
        capture_version_before "gh"
        # Update gh extensions if any are installed
        local gh_extensions=0 gh_inventory="" gh_inventory_status=0
        # Keep stderr separate: a transport warning is not an extension row.
        # An unreadable inventory must not masquerade as a successful empty list.
        gh_inventory=$(update_run_maintenance_in_target_context cloud "$gh_bin" extension list) || gh_inventory_status=$?
        if [[ $gh_inventory_status -eq 4 ]]; then
            # gh's exit code for "not signed in", which every new machine is.
            log_item "skip" "GitHub CLI extensions" "not signed in to GitHub (gh auth login)"
        elif [[ $gh_inventory_status -ne 0 ]]; then
            log_item "fail" "GitHub CLI extensions" "extension inventory failed (exit $gh_inventory_status)"
            log_to_file "GitHub CLI extension inventory failed (exit $gh_inventory_status)"
        else
            gh_extensions=$(printf '%s\n' "$gh_inventory" | awk '
                NF && $0 !~ /no installed extensions found|No extensions installed/ { count++ }
                END { print count + 0 }')
            if [[ $gh_extensions -gt 0 ]]; then
                run_cmd "GitHub CLI extensions" update_run_maintenance_in_target_context cloud "$gh_bin" extension upgrade --all
            else
                log_item "ok" "GitHub CLI" "no extensions to update"
            fi
        fi
        # gh itself is updated via apt, log current version
        if capture_version_after "gh"; then
            update_say "       ${DIM}version: %s${NC}\n" "${VERSION_AFTER[gh]}"
        fi
    else
        log_item "skip" "GitHub CLI" "not installed"
    fi

    # Google Cloud SDK (gcloud)
    local gcloud_bin=""
    gcloud_bin="$(update_binary_path gcloud 2>/dev/null || true)"
    # No manifest module owns gcloud. Preserve legacy maintenance, but do not
    # claim an independently installed SDK as part of a saved module selection.
    if [[ "${ACFS_STATE_SELECTION_MODE:-invalid}" != legacy ]]; then
        log_item "skip" "Google Cloud SDK" "not managed by the saved installation selection"
    elif update_skip_held_tool gcloud "Google Cloud SDK"; then
        :
    elif [[ -n "$gcloud_bin" ]]; then
        if dpkg -s google-cloud-cli >/dev/null 2>&1; then
            # apt-managed installs disable `gcloud components update`;
            # the package is updated via apt-get instead.
            log_item "ok" "Google Cloud SDK" "apt-managed (update via apt-get upgrade)"
            log_to_file "gcloud is apt-managed; components update disabled by Google. Update with: sudo apt-get install -y --only-upgrade google-cloud-cli"
        else
            capture_version_before "gcloud"
            # gcloud components update requires --quiet for non-interactive
            run_cmd "Google Cloud SDK" update_run_maintenance_in_target_context cloud "$gcloud_bin" components update --quiet
            if capture_version_after "gcloud"; then
                update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[gcloud]}" "${VERSION_AFTER[gcloud]}"
            fi
        fi
    else
        log_item "skip" "Google Cloud SDK" "not installed"
    fi
}

# A failed `rustup update nightly` normally rolls back to the previous
# toolchain. When the rollback itself fails (seen twice on one host: "detected
# conflict" on a leftover rust-std file, then "could not rename ... Directory not
# empty"), rustup leaves the channel toolchain registered with only rustc. There
# is no cargo and no host std, so every later cargo call in that account fails
# until someone notices. This repairs exactly that state:
# - keep the stranded copy, moved inside RUSTUP_HOME and never deleted;
# - reinstall the channel with the targets and components that
#   multirust-config.toml still records;
# - re-wrap cargo if a shim had wrapped it before (rch keeps the real binary as
#   bin/cargo-rch-real);
# - put the stranded copy back if the reinstall fails.
update_rust_nightly_repair_script() {
    cat <<'EOF'
set -uo pipefail
rustup="$1" rch="${2:-}"
home="$("$rustup" show home 2>/dev/null)" || home=""
if [[ "$home" != /* || ! -d "$home/toolchains" ]]; then
    echo "Cannot locate RUSTUP_HOME for the nightly repair" >&2
    exit 1
fi
name=""
while read -r candidate _; do
    case "$candidate" in
        nightly-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-*) ;;
        nightly-?*) name="$candidate"; break ;;
    esac
done < <("$rustup" toolchain list 2>/dev/null)
if [[ -z "$name" ]]; then
    echo "No nightly channel toolchain to repair" >&2
    exit 1
fi
dir="$home/toolchains/$name"
if [[ ! -d "$dir" || -L "$dir" ]]; then
    echo "Cannot repair $name: $dir is not a toolchain directory" >&2
    exit 1
fi
host="${name#nightly-}"
targets=() components=()
config="$dir/lib/rustlib/multirust-config.toml"
if [[ -f "$config" ]]; then
    pkg=""
    while IFS= read -r line; do
        case "$line" in
            'pkg = "'*'"') pkg="${line#pkg = \"}"; pkg="${pkg%\"}" ;;
            'target = "'*'"')
                target="${line#target = \"}"; target="${target%\"}"
                case "$pkg" in
                    "") ;;
                    rust-std) [[ "$target" == "$host" || "$target" == '*' ]] || targets+=("$target") ;;
                    rustc|cargo) ;;
                    *) components+=("${pkg%-preview}") ;;
                esac
                pkg="" ;;
        esac
    done < "$config"
fi
mapfile -t components < <(printf '%s\n' ${components[@]+"${components[@]}"} | awk 'NF && !seen[$0]++')
wrapped=false
[[ -e "$dir/bin/cargo-rch-real" ]] && wrapped=true
aside="$home/stranded-toolchains/$name-$(date -u +%Y%m%dT%H%M%SZ)"
if ! mkdir -p "$home/stranded-toolchains" || ! mv -- "$dir" "$aside"; then
    echo "Cannot move the stranded $name aside" >&2
    exit 1
fi
echo "Moved the stranded $name (no runnable cargo) to $aside"
target_list="$(IFS=,; printf '%s' "${targets[*]-}")"
if ! "$rustup" toolchain install "$name" --profile minimal --no-self-update ${target_list:+--target "$target_list"}; then
    # Keep whatever the failed install left and put the stranded copy back.
    [[ ! -e "$dir" ]] || mv -- "$dir" "$aside.partial" || true
    mv -- "$aside" "$dir" && echo "Reinstall failed; restored the stranded $name" >&2
    exit 1
fi
unavailable=()
for component in ${components[@]+"${components[@]}"}; do
    "$rustup" component add --toolchain "$name" "$component" || unavailable+=("$component")
done
if ! RUSTUP_AUTO_INSTALL=0 "$rustup" run "$name" cargo --version; then
    echo "Reinstalled $name still cannot run cargo" >&2
    exit 1
fi
if [[ "$wrapped" == true ]]; then
    if [[ -n "$rch" && -x "$rch" ]]; then
        "$rch" shim install </dev/null || echo "Warning: cargo shim reinstall failed; run: rch shim install" >&2
    else
        echo "Warning: $name had a cargo shim but rch is unavailable; cargo is unwrapped" >&2
    fi
fi
echo "Reinstalled $name: targets=[${target_list}] components=[${components[*]-}] unavailable=[${unavailable[*]-}]"
EOF
}

update_rust_repair_stranded_nightly() {
    local rustup_bin="$1" env_bin="" bash_bin="" rch_bin=""
    env_bin="$(update_system_binary_path env 2>/dev/null || true)"
    bash_bin="$(update_system_binary_path bash 2>/dev/null || true)"
    [[ -n "$env_bin" && -n "$bash_bin" ]] || return 0
    # A clean rollback leaves nightly runnable: nothing to repair.
    if update_run_rust_in_target_context "$env_bin" RUSTUP_AUTO_INSTALL=0 \
            "$rustup_bin" run nightly cargo --version >/dev/null 2>&1; then
        return 0
    fi
    rch_bin="$(update_binary_path rch 2>/dev/null || true)"
    run_cmd "Rust nightly (repair stranded toolchain)" \
        update_run_rust_in_target_context "$bash_bin" -c "$(update_rust_nightly_repair_script)" \
        acfs-rust-nightly-repair "$rustup_bin" "$rch_bin"
}

update_rust() {
    if [[ "$UPDATE_RUNTIME" != "true" ]]; then
        return 0
    fi
    update_load_module_selection || return 1
    update_module_is_selected lang.rust || return 0

    # Native rustup updates and forced nightly repair must honor the same
    # per-tool hold as the verified fresh-install path.
    if update_tool_hold_details rust; then
        log_item "skip" "Rust" "HELD: $UPDATE_LAST_HOLD_DETAILS"
        update_note_held_tool rust
        return 0
    fi

    log_section "Rust Toolchain"

    local rustup_bin=""
    rustup_bin="$(update_rust_binary_path rustup 2>/dev/null || true)"

    if [[ -z "$rustup_bin" ]]; then
        if [[ "$FORCE_MODE" == "true" ]]; then
            run_cmd "Rust (install)" update_install_missing_runtime rust
        else
            log_item "skip" "Rust" "not installed"
        fi
        return 0
    fi

    # Capture version before update
    capture_version_before "rust"

    # Update stable toolchain
    run_cmd "Rust stable" update_run_rust_in_target_context "$rustup_bin" update stable

    # --force also repairs the manifest's required nightly toolchain when a
    # partial first install left only rustup or stable behind.
    if [[ "$FORCE_MODE" == "true" ]] \
        || update_run_rust_in_target_context "$rustup_bin" toolchain list 2>/dev/null | grep "^nightly" >/dev/null; then
        local nightly_failures_before="$FAIL_COUNT"
        run_cmd "Rust nightly" update_run_rust_in_target_context "$rustup_bin" update nightly
        # run_cmd reports a failed step but returns 0; the failure count is the signal.
        if (( FAIL_COUNT > nightly_failures_before )); then
            update_rust_repair_stranded_nightly "$rustup_bin"
        fi
    fi

    # Update rustup itself
    run_cmd "rustup self-update" update_run_rust_in_target_context "$rustup_bin" self update

    # Show version change without double-counting
    if capture_version_after "rust"; then
        update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[rust]}" "${VERSION_AFTER[rust]}"
    fi

    # Log installed toolchains
    local toolchains
    toolchains=$(update_run_rust_in_target_context "$rustup_bin" toolchain list 2>/dev/null | tr '\n' ', ' | sed 's/, $//')
    log_to_file "Installed toolchains: $toolchains"
}

# cargo install can succeed while an older copy earlier in the target's binary
# search order keeps serving every caller. On two fleet hosts a 2025
# ~/.local/bin/ast-grep 0.40.1 preceded the updated ~/.cargo/bin/ast-grep 0.51.3:
# the update logged success, the reported version never changed, and UBS ran
# its Rust rules on the stale engine. Report that instead of claiming currency.
# Until 2026-12-26 the UBS installer put that copy there on every ACFS server,
# so an older ast-grep in ~/.local/bin is set aside instead of reported.
update_check_cargo_binary_shadow() {
    local name="$1" cargo_bin="$2" installed="" effective="" target_home="" mv_bin=""
    local installed_version="" effective_version=""
    installed="$(update_cargo_registry_destination "$name" "$cargo_bin")" || return 0
    [[ -x "$installed" && ! -d "$installed" ]] || return 0
    # Only the default Cargo home is part of update_binary_path's search order;
    # a binary outside a custom CARGO_HOME may have a different search order.
    target_home="$(update_target_home "$(update_target_user)" 2>/dev/null)" || return 0
    [[ -n "$target_home" && "${installed%/*}" == "${target_home%/}/.cargo/bin" ]] || return 0
    effective="$(update_binary_path "$name" 2>/dev/null)" || return 0
    [[ "$effective" != "$installed" ]] || return 0
    installed_version="$(update_run_smoke_probe "$installed" --version 2>/dev/null | awk 'NR == 1 { print; exit }')" \
        || installed_version=""
    effective_version="$(update_run_smoke_probe "$effective" --version 2>/dev/null | awk 'NR == 1 { print; exit }')" \
        || effective_version=""
    [[ -n "$installed_version" && "$installed_version" != "$effective_version" ]] || return 0
    if [[ "$name" == ast-grep && "$DRY_RUN" != true && -n "$effective_version" \
        && "$effective" == "${target_home%/}/.local/bin/ast-grep" && -f "$effective" && ! -L "$effective" \
        && ! -e "$effective.prev" && ! -L "$effective.prev" \
        && "$(printf '%s\n' "$installed_version" "$effective_version" | sort -V | head -n 1)" == "$effective_version" ]] \
        && mv_bin="$(update_system_binary_path mv)" \
        && update_run_in_target_context "" "$mv_bin" -nT -- "$effective" "$effective.prev" 2>/dev/null \
        && [[ "$(update_binary_path ast-grep 2>/dev/null)" == "$installed" ]]; then
        log_item "ok" "ast-grep: set an older copy aside" \
            "$effective ($effective_version) is now $effective.prev, so $installed ($installed_version) is used"
        return 0
    fi
    log_item "fail" "$name: an older copy shadows the update" \
        "$effective (${effective_version:-unknown version}) precedes the updated $installed ($installed_version); remove or update the earlier copy"
}

# Print the reviewed ast-grep release (version, URL, SHA256; one per line) and
# then the program that installs it. As in update_lazytui_release, a subshell
# keeps security.sh's globals out of the updater.
update_ast_grep_release() (
    local security_library="${_UPDATE_STATE_LIBRARY%/*}/security.sh"
    local -a release=()
    [[ -f "$security_library" ]] || return 1
    # shellcheck source=security.sh
    source "$security_library" || return 1
    acfs_ast_grep_release release || return 1
    printf '%s\n' "${release[@]}"
    acfs_ast_grep_install_program
)

# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_install_ast_grep_release() {
    local bin_dir="$1" version="$2" url="$3" sha256="$4" program="" bash_bin=""
    # run_cmd shows its arguments, so the program isn't one of them.
    program="$(update_ast_grep_release)" || return 1
    program="$(tail -n +4 <<< "$program")"
    bash_bin="$(update_system_binary_path bash)" || return 1
    update_run_rust_in_target_context "$bash_bin" --noprofile --norc -c "$program" \
        acfs-ast-grep "$bin_dir" "$version" "$url" "$sha256"
}

# Keep ast-grep at the reviewed ready-made release, in the folder where Cargo
# installed it before. Returns 1 where no release has been reviewed for this
# machine; the caller compiles it with Cargo there.
update_ast_grep() {
    local cargo_bin="$1" contract="" installed="" current="" version="" url="" sha256=""
    update_skip_held_tool ast-grep "ast-grep" && return 0
    contract="$(update_ast_grep_release)" || return 1
    { read -r version; read -r url; read -r sha256; } <<< "$contract"

    if ! installed="$(update_cargo_registry_destination ast-grep "$cargo_bin")"; then
        log_item "fail" "ast-grep" "cannot resolve the configured Cargo installation destination"
        return 0
    fi
    if [[ -e "$installed" || -L "$installed" ]]; then
        current="$(update_run_smoke_probe "$installed" --version 2>/dev/null | awk 'NR == 1 { print; exit }')" || current=""
    elif [[ "$FORCE_MODE" != true ]] && ! update_binary_exists ast-grep; then
        return 0
    fi

    if [[ "$current" =~ ^ast-grep\ ([0-9]+[.][0-9]+[.][0-9]+)$ ]]; then
        current="${BASH_REMATCH[1]}"
    else
        current=""
    fi
    if [[ -n "$current" && "$current" != "$version" \
        && "$(printf '%s\n' "$current" "$version" | sort -V | tail -n 1)" == "$current" ]]; then
        log_item "skip" "ast-grep" "installed $current is newer than reviewed $version; keeping it"
    elif [[ "$current" == "$version" && "$FORCE_MODE" != true ]]; then
        log_item "skip" "ast-grep" "already at reviewed release $version"
    else
        capture_version_before ast-grep
        run_cmd "Update ast-grep" update_install_ast_grep_release \
            "${installed%/*}" "$version" "$url" "$sha256"
        if capture_version_after ast-grep; then
            update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[ast-grep]}" "${VERSION_AFTER[ast-grep]}"
        fi
    fi
    update_check_cargo_binary_shadow ast-grep "$cargo_bin"
}

update_cargo_tools() {
    if [[ "$UPDATE_RUNTIME" != "true" ]]; then
        return 0
    fi
    update_load_module_selection || return 1

    log_section "Cargo Tools"

    local cargo_bin="" compile_ast_grep=false
    cargo_bin="$(update_rust_binary_path cargo 2>/dev/null || true)"
    if update_module_is_selected tools.ast_grep && ! update_ast_grep "$cargo_bin"; then
        compile_ast_grep=true
    fi
    if [[ -z "$cargo_bin" ]]; then
        if [[ "$FORCE_MODE" == "true" && "$compile_ast_grep" == true ]]; then
            if update_missing_runtime_install_is_previewed lang.rust rust; then
                # update_rust previews the prerequisite without creating Cargo.
                run_cmd "Update ast-grep (after Rust installation)" \
                    update_run_cargo_registry_install ast-grep ast-grep cargo
            else
                log_item "fail" "Cargo tools" "cargo not found (required to repair ast-grep)"
            fi
        elif [[ "$compile_ast_grep" == true || "${ACFS_STATE_SELECTION_MODE:-invalid}" == legacy ]]; then
            # Nothing below needs Cargo otherwise, so its absence is no news.
            log_item "skip" "Cargo tools" "cargo not found"
        fi
        return 0
    fi

    # Tools to update via cargo install
    # Format: package_name|binary_name
    local tools=("ast-grep|ast-grep" "lsd|lsd" "du-dust|dust" "tealdeer|tldr")

    for entry in "${tools[@]}"; do
        local tool="${entry%|*}"
        local binary_name="${entry#*|}"

        case "$tool" in
            ast-grep) [[ "$compile_ast_grep" == true ]] || continue ;;
            # cli.modern owns apt packages, not these separate Cargo installs.
            # Keep maintenance of existing extras only for legacy installations.
            *) [[ "${ACFS_STATE_SELECTION_MODE:-invalid}" == legacy ]] || continue ;;
        esac

        update_skip_held_tool "$tool" "$tool" && continue

        local registry_binary=""
        if ! registry_binary="$(update_cargo_registry_destination "$binary_name" "$cargo_bin")"; then
            log_item "fail" "$tool" "cannot resolve the configured Cargo installation destination"
            continue
        fi
        if [[ ! -e "$registry_binary" && ! -L "$registry_binary" ]] && ! update_binary_exists "$binary_name"; then
            [[ "$FORCE_MODE" == "true" && "$tool" == ast-grep ]] || continue
        fi

        capture_version_before "$binary_name"
        
        # Cargo checks for newer registry releases itself. Recompilation of an
        # unchanged release is reserved for a requested or unhealthy-install repair.
        run_cmd "Update $tool" update_run_cargo_registry_install "$tool" "$binary_name" "$cargo_bin"

        if capture_version_after "$binary_name"; then
             update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[$binary_name]}" "${VERSION_AFTER[$binary_name]}"
        fi
        update_check_cargo_binary_shadow "$binary_name" "$cargo_bin"
    done
}

update_uv() {
    if [[ "$UPDATE_RUNTIME" != "true" ]]; then
        return 0
    fi
    update_load_module_selection || return 1
    update_module_is_selected lang.uv || return 0
    update_skip_held_tool uv "uv" && return 0

    log_section "Python Tools (uv)"

    local uv_bin=""
    uv_bin="$(update_binary_path uv 2>/dev/null || true)"

    if [[ -z "$uv_bin" ]]; then
        if [[ "$FORCE_MODE" == "true" ]]; then
            run_cmd "uv (install)" update_install_missing_runtime uv
        else
            log_item "skip" "uv" "not installed"
        fi
        return 0
    fi

    # Capture version before update
    capture_version_before "uv"

    local failures_before="$FAIL_COUNT"
    if ! run_cmd_attempt_with_retry "uv self-update" update_native_tool_and_verify "$uv_bin" "${UPDATE_CMD_TIMEOUT:-1800}" self update; then
        if update_require_security; then
            update_run_verified_installer_with_shell_repair "uv verified installer fallback" "uv" update_repair_uv_install || true
        else
            update_finish_cmd_fail "uv self-update" "failed and checksum-verified installer fallback is unavailable"
        fi
    fi

    # Show version change without double-counting
    if [[ "$FAIL_COUNT" -eq "$failures_before" ]] && capture_version_after "uv"; then
        update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[uv]}" "${VERSION_AFTER[uv]}"
    fi
}

# Package presence does not establish ownership of the selected Go executable:
# a manual /usr/local/go can shadow an installed golang-go package. Follow the
# selected command's symlinks and require an exact dpkg ownership/status match.
update_go_apt_packages() {
    local go_path="$1" dpkg_bin="" readlink_bin="" resolved="" owners="" line="" package="" status=""
    [[ "$go_path" == /* ]] || return 1
    dpkg_bin="$(update_system_binary_path dpkg-query)" || return 1
    readlink_bin="$(update_system_binary_path readlink)" || return 1
    resolved="$(_run_bounded "$readlink_bin" -f -- "$go_path")" || return 1
    [[ -n "$resolved" && "$resolved" == /* ]] || return 1
    owners="$(_run_bounded "$dpkg_bin" -S "$resolved" 2>/dev/null)" || return 1
    while IFS= read -r line; do
        [[ "$line" == *": $resolved" ]] || continue
        package="${line%": $resolved"}"
        [[ "$package" =~ ^golang(-[0-9]+[.][0-9]+)?-go(:[a-z0-9]+)?$ ]] || continue
        status="$(_run_bounded "$dpkg_bin" -W '-f=${Status}' "$package" 2>/dev/null)" || continue
        [[ "$status" == "install ok installed" ]] || continue
        # The normal distro command follows its default Go metapackage. A
        # separately selected versioned compiler stays on its own package.
        if [[ "$go_path" == /usr/bin/go || "$go_path" == /bin/go ]]; then
            status="$(_run_bounded "$dpkg_bin" -W '-f=${Status}' golang-go 2>/dev/null)" || status=""
            if [[ "$status" == "install ok installed" && "${package%%:*}" != golang-go ]]; then
                printf '%s\n' golang-go
            fi
        fi
        # Target the actual compiler too: its security/point release can
        # change while the metapackage's minimum dependency remains satisfied.
        printf '%s\n' "$package"
        return 0
    done <<< "$owners"
    return 1
}

# Probe the installed compiler, not a toolchain selected/downloaded by the
# caller's environment or workspace. User-owned Go must never execute as root.
# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_verify_go() {
    local go_path="${1:-}" env_bin="" bash_bin=""
    [[ -n "$go_path" ]] || go_path="$(update_binary_path go 2>/dev/null || true)"
    if [[ -z "$go_path" || ! -x "$go_path" || -d "$go_path" ]]; then
        printf 'Go verification failed: no usable target Go executable.\n' >&2
        return 1
    fi
    env_bin="$(update_system_binary_path env)" || return 1
    bash_bin="$(update_system_binary_path bash)" || return 1
    # Keep capture inside the bounded child shell too: a background writer
    # inheriting Go's stdout must not keep the caller's substitution open.
    update_run_bounded_in_target_context "$env_bin" -u GOROOT -u GOPATH -u BASH_ENV -u ENV \
        GOTOOLCHAIN=local GOENV=off GOWORK=off "$bash_bin" --noprofile --norc -c '
            version=$("$1" version) || exit $?
            if [[ ! "$version" =~ ^go[[:blank:]]version[[:blank:]][^[:space:]]+([[:blank:]][^[:space:]]+)+$ ]]; then
                printf "Go verification returned an invalid version: %s\n" "$version" >&2
                exit 1
            fi
            printf "%s\n" "$version"
        ' acfs-go "$go_path"
}

# Keep metadata refresh, package installation and readiness as one accounted
# operation. A successful apt exit alone cannot establish a usable runtime.
# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_go_package_install() {
    local package="" default_package="" apt_bin="" env_bin="" dpkg_bin="" depends="" provider="" status=""
    local -a sudo_cmd=() install_options=() packages=("$@")
    [[ ${#packages[@]} -gt 0 ]] || return 1
    for package in "${packages[@]}"; do
        [[ "$package" =~ ^golang(-[0-9]+[.][0-9]+)?-go(:[a-z0-9]+)?$ ]] || return 1
        [[ "${package%%:*}" != golang-go ]] || default_package="$package"
    done
    apt_bin="$(update_system_binary_path apt-get)" || return 1
    env_bin="$(update_system_binary_path env)" || return 1
    if ! update_sudo_prefix sudo_cmd; then
        printf 'Go package maintenance requires root or noninteractive sudo.\n' >&2
        return 1
    fi

    if [[ "$FORCE_MODE" == true ]]; then
        install_options+=(--reinstall)
        # Reinstalling only a metapackage cannot restore a missing compiler
        # owned by its versioned dependency. Include that installed provider.
        if [[ -n "$default_package" ]] && dpkg_bin="$(update_system_binary_path dpkg-query)"; then
            depends="$(_run_bounded "$dpkg_bin" -W '-f=${Depends}' "$default_package" 2>/dev/null)" || depends=""
            if [[ "$depends" =~ (^|,[[:space:]]*)(golang-[0-9]+[.][0-9]+-go)([[:space:]]|,|$) ]]; then
                provider="${BASH_REMATCH[2]}"
                status="$(_run_bounded "$dpkg_bin" -W '-f=${Status}' "$provider" 2>/dev/null)" || status=""
                if [[ "$status" == "install ok installed" && " ${packages[*]} " != *" $provider "* ]]; then
                    packages+=("$provider")
                fi
            fi
        fi
    else
        install_options+=(--only-upgrade)
    fi

    update_prepare_apt_for_installers
    if [[ "$UPDATE_APT_INDEX_READY" != true ]]; then
        update_run_command_capture_with_retry "Go package metadata" \
            "${sudo_cmd[@]}" "$env_bin" DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 \
            "$apt_bin" -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
        UPDATE_APT_INDEX_READY=true
    fi
    update_run_command_capture_with_retry "Go package installation" \
        "${sudo_cmd[@]}" "$env_bin" DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 \
        "$apt_bin" -o DPkg::Lock::Timeout=600 install -y "${install_options[@]}" "${packages[@]}" || return $?
    update_verify_go
}

update_go() {
    [[ "$UPDATE_RUNTIME" == true ]] || return 0
    update_load_module_selection || return 1
    update_module_is_selected lang.go || return 0
    if update_tool_hold_details go; then
        log_item "skip" "Go" "HELD: $UPDATE_LAST_HOLD_DETAILS"
        update_note_held_tool go
        return 0
    fi

    log_section "Go Runtime"
    local go_path="" apt_bin="" package_list=""
    local -a packages=()
    go_path="$(update_binary_path go 2>/dev/null || true)"
    if [[ -z "$go_path" && ( "$FORCE_MODE" != true || "$UPDATE_GO_PACKAGES" != true ) ]]; then
        log_item "skip" "Go" "not installed (package repair requires --force without --no-apt)"
        return 0
    fi

    # Match the manifest's apt-only install gate. In particular, an Arch host
    # must not gain Debian packages or an unsupported partial pacman upgrade.
    if [[ "$UPDATE_DISTRO_FAMILY" != arch && "$UPDATE_GO_PACKAGES" == true ]]; then
        apt_bin="$(update_system_binary_path apt-get 2>/dev/null || true)"
        if [[ -n "$apt_bin" ]]; then
            if [[ -z "$go_path" ]]; then
                package_list=golang-go
            else
                package_list="$(update_go_apt_packages "$go_path" 2>/dev/null || true)"
            fi
        fi
    fi
    if [[ -n "$package_list" ]]; then
        mapfile -t packages <<< "$package_list"
        run_cmd "Go package maintenance" update_go_package_install "${packages[@]}"
    elif [[ -n "$go_path" ]]; then
        log_to_file "Go package changes skipped: disabled or executable not owned by an installed Go apt package ($go_path)"
        run_cmd "Go verification (no package changes)" update_verify_go "$go_path"
    else
        update_finish_cmd_fail "Go" "selected runtime is missing; apt repair is unavailable on this platform. Install Go with the system package manager"
    fi
}

# Download release evidence as its owner, with bounded HTTPS transport. The
# destination is inside a freshly created private staging directory; callers
# verify its complete content before it can authorize execution or a receipt.
update_download_release_file() {
    local release_url="$1" release_path="$2" release_limit="$3" curl_bin="" sh_bin=""
    [[ "$release_url" == https://* && "$release_limit" =~ ^[0-9]+$ ]] || return 1
    curl_bin="$(update_system_binary_path curl)" || return 1
    sh_bin="$(update_system_binary_path sh)" || return 1
    # Set the mask AFTER switching accounts: sudo/runuser policy may replace
    # the invoking shell's mask. Release evidence must stay non-writable by
    # other users even when the caller uses Ubuntu's ordinary umask 002.
    UPDATE_CMD_TIMEOUT=180 update_run_bounded_in_target_context "$sh_bin" \
        -c 'umask 077; exec "$@"' _ "$curl_bin" \
        --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --connect-timeout 10 --max-time 175 --max-redirs 5 --max-filesize "$release_limit" \
        -A 'agentic_coding_flywheel_setup-agent (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)' \
        --output "$release_path" "$release_url"
}

# Stage one authenticated archive and its exact signed metadata. Hash members
# without extracting or executing them, so a different concurrent installation
# cannot be mislabeled as the release we just verified. The upstream installer
# still verifies these same staged witnesses through its ordinary local URL
# path; no signature or archive-shape gate is bypassed.
update_agent_mail_stage_release() {
    local -n staged_release_result="$1"
    local contract="$2" artifact_url="$3" archive_sha="$4" target_home="$5"
    staged_release_result=()
    local python_bin="" timeout_bin="" stage_dir="" proof="" rc=0
    local artifact_name="${artifact_url##*/}" release_base="${artifact_url%/*}"
    [[ "$artifact_url" == https://github.com/Dicklesworthstone/mcp_agent_mail_rust/releases/download/* ]] || return 1
    [[ "$artifact_name" =~ ^mcp-agent-mail-[A-Za-z0-9_-]+\.tar\.(xz|gz)$ ]] || return 1
    [[ "$archive_sha" =~ ^[a-f0-9]{64}$ ]] || return 1
    python_bin="$(update_system_binary_path python3)" || return 1
    timeout_bin="$(update_system_binary_path timeout)" || return 1
    stage_dir="$(update_prepare_target_installer_tmpdir mcp_agent_mail "$target_home")" || return 1
    [[ -n "$stage_dir" ]] || return 1
    if ! (
        # Scope all release transport to a private mask without changing the
        # updater's shell state; the target runner also enforces it after sudo.
        umask 077
        update_download_release_file "$artifact_url" "$stage_dir/$artifact_name" 1073741824 \
            && update_download_release_file "$release_base/SHA256SUMS" "$stage_dir/SHA256SUMS" 1048576 \
            && update_download_release_file "$release_base/SHA256SUMS.minisig" "$stage_dir/SHA256SUMS.minisig" 1048576
    ); then
        rc=1
    elif ! proof="$(update_run_in_target_context "" "$timeout_bin" --signal=KILL 180 "$python_bin" -I -c '
import hashlib, json, os, pathlib, stat, sys, tarfile

def identity(info):
    return (info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_gid,
            info.st_nlink, info.st_size, info.st_mtime_ns, info.st_ctime_ns)

def opened(path, limit):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    info = os.fstat(fd)
    if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid()
            or info.st_nlink != 1 or stat.S_IMODE(info.st_mode) & 0o022
            or not 0 < info.st_size <= limit):
        os.close(fd)
        raise ValueError("unsafe release evidence")
    return os.fdopen(fd, "rb"), info

def unchanged(stream, before, path):
    after = os.fstat(stream.fileno())
    named = os.stat(path, follow_symlinks=False)
    if identity(before) != identity(after) or identity(after) != identity(named):
        raise ValueError("release evidence changed while reading")

def digest(stream):
    result = hashlib.sha256()
    for chunk in iter(lambda: stream.read(1024 * 1024), b""):
        result.update(chunk)
    return result.hexdigest()

try:
    directory, name, expected, contract_text, home, artifact_url = sys.argv[1:]
    contract = json.loads(contract_text)
    if (contract["release"]["sha256"] != expected
            or contract["release"]["artifact"] != artifact_url):
        raise ValueError("archive contract differs")
    for filename, key in (("SHA256SUMS", "manifest"), ("SHA256SUMS.minisig", "signature")):
        path = os.path.join(directory, filename)
        stream, before = opened(path, 1048576)
        with stream:
            if digest(stream) != contract["release"][key]:
                raise ValueError("signed metadata changed since authentication")
            unchanged(stream, before, path)
    path = os.path.join(directory, name)
    archive, before = opened(path, 1073741824)
    required = ("am", "mcp-agent-mail")
    allowed = set(required) | {"README.md", "LICENSE"}
    members = {}
    total = 0
    with archive:
        if digest(archive) != expected:
            raise ValueError("archive checksum mismatch")
        archive.seek(0)
        with tarfile.open(fileobj=archive, mode="r|*") as contents:
            for member in contents:
                if (member.name not in allowed or member.name in members
                        or not member.isfile() or member.issparse()
                        or any(key.startswith("GNU.sparse") for key in member.pax_headers)
                        or member.size < 0 or member.size > 1073741824):
                    raise ValueError("unexpected archive member")
                total += member.size
                if total > 2147483648:
                    raise ValueError("expanded archive exceeds bound")
                if member.name in required and (not member.mode & 0o111 or member.size == 0):
                    raise ValueError("invalid executable member")
                source = contents.extractfile(member)
                if source is None:
                    raise ValueError("missing member bytes")
                with source:
                    members[member.name] = digest(source)
        unchanged(archive, before, path)
    if not all(name in members for name in required):
        raise ValueError("incomplete release payload")
    inventory = [{"path": os.path.join(home, "mcp_agent_mail", name),
                  "mode": 0o755, "sha256": members[name]} for name in required]
    print(json.dumps(inventory, sort_keys=True, separators=(",", ":")))
    print(pathlib.Path(path).as_uri())
except (OSError, ValueError, KeyError, TypeError, tarfile.TarError, EOFError):
    sys.exit(1)
' "$stage_dir" "$artifact_name" "$archive_sha" "$contract" "$target_home" "$artifact_url")"; then
        rc=1
    fi
    if [[ "$rc" -ne 0 ]]; then
        update_remove_target_installer_tmpdir mcp_agent_mail "$stage_dir" || true
        return 1
    fi
    local -a proof_lines=()
    mapfile -t proof_lines <<< "$proof"
    if [[ ${#proof_lines[@]} -ne 2 || -z "${proof_lines[0]}" || "${proof_lines[1]}" != file://* ]]; then
        update_remove_target_installer_tmpdir mcp_agent_mail "$stage_dir" || true
        return 1
    fi
    staged_release_result=("${proof_lines[0]}" "${proof_lines[1]}" "$stage_dir")
}

# Evidence of a completed, verified installation, never a version-string cache.
# The adapter supplies its complete release/installer/options contract and ALL
# immutable payload paths. Only that adapter may write after verified success.
# Receipts are data, read and atomically published as the target account. A
# missing interpreter, unsafe path, malformed receipt, or drift is a cache miss.
# This detects drift since an authenticated install within the account's trust
# boundary; it cannot authenticate arbitrary pre-existing files or defend
# against an attacker who can rewrite that account's updater and receipts.
update_release_receipt() {
    local receipt_mode="${1:-}" receipt_tool="${2:-}" receipt_contract="${3:-}"
    [[ $# -ge 3 ]] || return 1
    shift 3
    local receipt_expected=""
    case "$receipt_mode" in
        match|invalidate) ;;
        check-verified|write-verified)
            [[ $# -gt 1 && -n "$1" ]] || return 1
            receipt_expected="$1"
            shift
            ;;
        *) return 1 ;;
    esac
    [[ "$receipt_tool" =~ ^[a-z][a-z0-9_]{0,63}$ ]] || return 1
    local receipt_home="" receipt_python="" receipt_timeout=""
    receipt_home="$(update_target_home "$(update_target_user)")" || return 1
    receipt_python="$(update_system_binary_path python3)" || return 1
    receipt_timeout="$(update_system_binary_path timeout)" || return 1
    update_run_in_target_context "" "$receipt_timeout" --signal=KILL 30 \
        "$receipt_python" -I -c '
import hashlib, json, os, secrets, stat, sys

def reject_duplicates(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate field")
        result[key] = value
    return result

def decode(raw):
    if len(raw) > 65536:
        raise ValueError("oversized receipt")
    return json.loads(raw, object_pairs_hook=reject_duplicates)

def safe_directory(path, parent=None, create=False, private=False):
    if create:
        try:
            os.mkdir(path, 0o700, dir_fd=parent)
        except FileExistsError:
            pass
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
    info = os.fstat(fd)
    if info.st_uid != os.geteuid() or stat.S_IMODE(info.st_mode) & 0o022:
        os.close(fd)
        raise ValueError("unsafe directory owner/mode")
    if private and stat.S_IMODE(info.st_mode) != 0o700:
        os.close(fd)
        raise ValueError("receipt directory must be private")
    return fd

def regular_file(name, parent, private=False):
    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent)
    info = os.fstat(fd)
    mode = stat.S_IMODE(info.st_mode)
    if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or
            info.st_uid != os.geteuid() or mode & 0o022 or
            (private and (mode != 0o600 or info.st_size > 65536))):
        os.close(fd)
        raise ValueError("unsafe file type/owner/mode")
    return fd, info

def inventory(home_fd, home, paths):
    if not paths or len(paths) != len(set(paths)):
        raise ValueError("missing or duplicate inventory")
    result = []
    for path in paths:
        if not path.startswith(home + "/"):
            raise ValueError("payload outside target home")
        parts = path[len(home) + 1:].split("/")
        if any(part in ("", ".", "..") for part in parts):
            raise ValueError("noncanonical payload path")
        parent = os.dup(home_fd)
        try:
            for part in parts[:-1]:
                child = safe_directory(part, parent)
                os.close(parent)
                parent = child
            fd, before = regular_file(parts[-1], parent)
            with os.fdopen(fd, "rb") as stream:
                if not stat.S_IMODE(before.st_mode) & 0o111:
                    raise ValueError("payload is not executable")
                digest = hashlib.sha256()
                for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                    digest.update(chunk)
                after = os.fstat(stream.fileno())
            named = os.stat(parts[-1], dir_fd=parent, follow_symlinks=False)
            identity = lambda s: (s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns, s.st_ctime_ns)
            if identity(before) != identity(after) or identity(after) != identity(named):
                raise ValueError("payload changed during verification")
            result.append({"path": path, "mode": stat.S_IMODE(after.st_mode),
                           "sha256": digest.hexdigest()})
        finally:
            os.close(parent)
    return result

try:
    mode, tool, home, contract_text, expected_text, *paths = sys.argv[1:]
    if (not home.startswith("/") or home == "/" or os.path.normpath(home) != home
            or home != os.environ.get("HOME")):
        raise ValueError("invalid target home")
    contract = decode(contract_text)
    if not isinstance(contract, dict) or (mode != "invalidate" and not contract):
        raise ValueError("missing contract")
    home_fd = safe_directory(home)
    # Expected digests come from authenticated archive members, before the
    # installer runs. A same-version concurrent replacement cannot become
    # release evidence merely because it now occupies the installed paths.
    if mode in ("check-verified", "write-verified"):
        expected = decode(expected_text)
        if not isinstance(expected, list) or not expected:
            raise ValueError("missing authenticated payload inventory")
        if inventory(home_fd, home, paths) != expected:
            raise ValueError("installed payload differs from authenticated archive")
        if mode == "check-verified":
            os.close(home_fd)
            sys.exit(0)
    parent = os.dup(home_fd)
    try:
        for part in (".local", "state", "acfs", "verified-installs"):
            child = safe_directory(part, parent, create=(mode == "write-verified"),
                                   private=(part == "verified-installs"))
            os.close(parent)
            parent = child
        name = tool + ".json"
        previous = None
        try:
            fd, _ = regular_file(name, parent, private=True)
        except FileNotFoundError:
            if mode == "match":
                raise
        else:
            with os.fdopen(fd, "rb") as stream:
                raw = stream.read(65537)
            if mode == "match":
                previous = decode(raw)
        if mode == "invalidate":
            payload = {"schema": 1, "invalidated": True}
        else:
            payload = {"schema": 1, "contract": contract,
                       "files": inventory(home_fd, home, paths)}
            if mode == "write-verified" and payload["files"] != expected:
                raise ValueError("payload changed before receipt publication")
        if mode == "match":
            if (not isinstance(previous, dict) or type(previous.get("schema")) is not int
                    or previous != payload):
                raise ValueError("installation evidence differs")
        else:
            temporary = "." + tool + "." + secrets.token_hex(16)
            fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                         0o600, dir_fd=parent)
            try:
                with os.fdopen(fd, "w") as stream:
                    json.dump(payload, stream, sort_keys=True, separators=(",", ":"))
                    stream.write("\n")
                    stream.flush()
                    os.fsync(stream.fileno())
                os.replace(temporary, name, src_dir_fd=parent, dst_dir_fd=parent)
                os.fsync(parent)
            finally:
                try:
                    os.unlink(temporary, dir_fd=parent)
                except FileNotFoundError:
                    pass
    finally:
        os.close(parent)
        os.close(home_fd)
except FileNotFoundError:
    sys.exit(0 if sys.argv[1] == "invalidate" else 1)
except (OSError, ValueError, TypeError, KeyError):
    sys.exit(1)
' "$receipt_mode" "$receipt_tool" "$receipt_home" "$receipt_contract" "$receipt_expected" "$@"
}

# Hold the pinned Agent Mail installer's own destination lock while checking a
# no-op and reconciling the service. The lock lives only in the target-account
# helper: neither this shell nor a background service can inherit its flock fd.
# Keep Bash's original coprocess pipes (close-on-exec), never duplicated fds.
# Call these helpers directly, not through command substitution or a subshell.
# acquire: 0=held, 75=busy, 3=destination absent, 1=unsafe/unavailable.
# check:   0=clear, 2=pending transaction, 1=unsafe/lost.
update_agent_mail_lock_acquire() {
    local lock_home="${1:-}" lock_python="" lock_reply="" lock_status=1
    [[ -z "${UPDATE_AGENT_MAIL_LOCK_PID:-}" ]] || return 1
    [[ "$lock_home" == /* && "$lock_home" != / ]] || return 1
    lock_python="$(update_system_binary_path python3)" || return 1

    coproc ACFS_AGENT_MAIL_LOCK_HOLDER {
        update_run_in_target_context "" "$lock_python" -I -c '
import fcntl, os, stat, sys

class MissingDestination(Exception):
    pass

class BusyLock(Exception):
    pass

def directory(name, parent=None, owned=False, private=False):
    fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
    info = os.fstat(fd)
    mode = stat.S_IMODE(info.st_mode)
    if ((owned and (info.st_uid != os.geteuid() or mode & 0o022)) or
            (private and mode != 0o700)):
        os.close(fd)
        raise ValueError("unsafe directory owner/mode")
    return fd

def identity(fd):
    info = os.fstat(fd)
    return info.st_dev, info.st_ino, info.st_uid, stat.S_IMODE(info.st_mode)

def open_home(home):
    if (not home.startswith("/") or home == "/" or os.path.normpath(home) != home
            or home != os.environ.get("HOME")):
        raise ValueError("invalid target home")
    parts = home[1:].split("/")
    if any(part in ("", ".", "..") for part in parts):
        raise ValueError("noncanonical target home")
    fd = directory("/")
    chain = [identity(fd)]
    try:
        for index, part in enumerate(parts):
            child = directory(part, fd, owned=(index == len(parts) - 1))
            os.close(fd)
            fd = child
            chain.append(identity(fd))
        return fd, chain
    except BaseException:
        os.close(fd)
        raise

def inspect(home, home_chain, dest_identity, lock_name, lock_identity):
    home_fd, current_chain = open_home(home)
    try:
        if current_chain != home_chain:
            raise ValueError("target home authority changed")
        dest_fd = directory("mcp_agent_mail", home_fd, owned=True)
        try:
            if identity(dest_fd) != dest_identity:
                raise ValueError("destination authority changed")
            current_lock = directory(lock_name, dest_fd, owned=True, private=True)
            try:
                if identity(current_lock) != lock_identity:
                    raise ValueError("lock authority changed")
            finally:
                os.close(current_lock)
            try:
                os.stat(".mcp-agent-mail-install-transaction.active",
                        dir_fd=dest_fd, follow_symlinks=False)
            except FileNotFoundError:
                return "CLEAR"
            return "PENDING"
        finally:
            os.close(dest_fd)
    finally:
        os.close(home_fd)

def reply(value):
    print("ACFS_AM_LOCK_" + value, flush=True)

home = sys.argv[1]
held = None
try:
    # Wait until Bash has saved the original coprocess descriptors. Even an
    # immediate BUSY/MISSING response then remains available for its handshake.
    if sys.stdin.readline(32) != "ACQUIRE\n":
        raise ValueError("invalid acquire command")
    try:
        home_fd, home_chain = open_home(home)
        try:
            try:
                dest_fd = directory("mcp_agent_mail", home_fd, owned=True)
            except FileNotFoundError as exc:
                raise MissingDestination() from exc
            try:
                dest_identity = identity(dest_fd)
                lock_name = ".mcp-agent-mail-install.lock.%s.d" % os.geteuid()
                try:
                    os.mkdir(lock_name, 0o700, dir_fd=dest_fd)
                except FileExistsError:
                    pass
                held = directory(lock_name, dest_fd, owned=True, private=True)
                lock_identity = identity(held)
                try:
                    fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError as exc:
                    raise BusyLock() from exc
                inspect(home, home_chain, dest_identity, lock_name, lock_identity)
            finally:
                os.close(dest_fd)
        finally:
            os.close(home_fd)
        startup = "READY"
    except MissingDestination:
        startup = "MISSING"
    except BusyLock:
        startup = "BUSY"
    except (OSError, ValueError):
        startup = "UNSAFE"
    if startup != "READY" and held is not None:
        os.close(held)
        held = None
    reply(startup)
    while True:
        command = sys.stdin.readline(32)
        if not command:
            break
        if command == "RELEASE\n":
            if held is not None:
                os.close(held)
                held = None
            reply("RELEASED")
            break
        if command != "CHECK\n" or held is None or startup != "READY":
            reply("UNSAFE")
            break
        try:
            if identity(held) != lock_identity:
                raise ValueError("held authority changed")
            reply(inspect(home, home_chain, dest_identity, lock_name, lock_identity))
        except (OSError, ValueError):
            reply("UNSAFE")
            break
except (OSError, ValueError):
    pass
finally:
    if held is not None:
        os.close(held)
' "$lock_home"
    }
    UPDATE_AGENT_MAIL_LOCK_READ_FD="${ACFS_AGENT_MAIL_LOCK_HOLDER[0]:-}" \
    UPDATE_AGENT_MAIL_LOCK_WRITE_FD="${ACFS_AGENT_MAIL_LOCK_HOLDER[1]:-}" \
    UPDATE_AGENT_MAIL_LOCK_PID="${ACFS_AGENT_MAIL_LOCK_HOLDER_PID:-}" \
    UPDATE_AGENT_MAIL_LOCK_HOME="$lock_home"

    if [[ "${UPDATE_AGENT_MAIL_LOCK_READ_FD:-}" =~ ^[0-9]+$ \
        && "${UPDATE_AGENT_MAIL_LOCK_WRITE_FD:-}" =~ ^[0-9]+$ ]] \
        && { printf 'ACQUIRE\n' >&"$UPDATE_AGENT_MAIL_LOCK_WRITE_FD"; } 2>/dev/null \
        && IFS= read -r -t 10 -u "$UPDATE_AGENT_MAIL_LOCK_READ_FD" lock_reply; then
        case "$lock_reply" in
            ACFS_AM_LOCK_READY) return 0 ;;
            ACFS_AM_LOCK_BUSY) lock_status=75 ;;
            ACFS_AM_LOCK_MISSING) lock_status=3 ;;
        esac
    fi
    update_agent_mail_lock_release || true
    return "$lock_status"
}

update_agent_mail_lock_check() {
    local lock_reply=""
    [[ "${UPDATE_AGENT_MAIL_LOCK_PID:-}" =~ ^[0-9]+$ \
        && "${UPDATE_AGENT_MAIL_LOCK_READ_FD:-}" =~ ^[0-9]+$ \
        && "${UPDATE_AGENT_MAIL_LOCK_WRITE_FD:-}" =~ ^[0-9]+$ ]] || return 1
    { printf 'CHECK\n' >&"$UPDATE_AGENT_MAIL_LOCK_WRITE_FD"; } 2>/dev/null || return 1
    IFS= read -r -t 5 -u "$UPDATE_AGENT_MAIL_LOCK_READ_FD" lock_reply 2>/dev/null || return 1
    case "$lock_reply" in
        ACFS_AM_LOCK_CLEAR) return 0 ;;
        ACFS_AM_LOCK_PENDING) return 2 ;;
        *) return 1 ;;
    esac
}

update_agent_mail_lock_release() {
    local lock_read_fd="${UPDATE_AGENT_MAIL_LOCK_READ_FD:-}"
    local lock_write_fd="${UPDATE_AGENT_MAIL_LOCK_WRITE_FD:-}"
    local lock_pid="${UPDATE_AGENT_MAIL_LOCK_PID:-}" lock_reply="" lock_status=0
    if [[ "$lock_read_fd" =~ ^[0-9]+$ && "$lock_write_fd" =~ ^[0-9]+$ ]]; then
        if { printf 'RELEASE\n' >&"$lock_write_fd"; } 2>/dev/null \
            && IFS= read -r -t 5 -u "$lock_read_fd" lock_reply 2>/dev/null \
            && [[ "$lock_reply" == ACFS_AM_LOCK_RELEASED ]]; then
            # The acknowledgment follows close(flock_fd). Do not wait without
            # a deadline for a privilege-switching wrapper to finish cleanup.
            :
        else
            lock_status=1
        fi
    elif [[ -n "$lock_pid" ]]; then
        lock_status=1
    fi
    if [[ "$lock_write_fd" =~ ^[0-9]+$ ]]; then
        { exec {lock_write_fd}>&-; } 2>/dev/null || true
    fi
    if [[ "$lock_read_fd" =~ ^[0-9]+$ ]]; then
        { exec {lock_read_fd}<&-; } 2>/dev/null || true
    fi
    # Bash reaps a live coprocess asynchronously; reap an already dead child
    # here without allowing release to become an unbounded process wait.
    if [[ "$lock_pid" =~ ^[0-9]+$ ]] && ! kill -0 "$lock_pid" 2>/dev/null; then
        wait "$lock_pid" 2>/dev/null || true
    fi
    UPDATE_AGENT_MAIL_LOCK_READ_FD=""
    UPDATE_AGENT_MAIL_LOCK_WRITE_FD=""
    UPDATE_AGENT_MAIL_LOCK_PID=""
    UPDATE_AGENT_MAIL_LOCK_HOME=""
    return "$lock_status"
}

# Opt in only for the reviewed release-archive contract. A new installer pin
# requires a fresh adapter review, not an assumption that its security or
# configuration requirements stayed the same. Legacy Sigstore, custom sources,
# and offline installs keep the upstream installer's independent checks.
update_agent_mail_release_contract() {
    local -n am_contract_result="$1"
    local installer_url="$2" installer_sha="$3"
    am_contract_result=()
    [[ "$installer_url" == https://raw.githubusercontent.com/Dicklesworthstone/mcp_agent_mail_rust/refs/heads/main/install.sh ]] || return 1
    # Reviewed upstream revisions bc796a2d, baa88392, 80a64560 and b7a56055 share
    # this signed-archive and destination-lock contract. 80a64560 changes source
    # build receipts and rejects duplicate authenticated checksums; neither
    # changes this release-archive adapter. b7a56055 (with e8ce4ee9, 1eb2f203)
    # only adds a macOS Rosetta arch override, moves the launchd bearer token to
    # a private file, and passes project-only targets to MCP client setup: no
    # Linux target, artifact name, SHA256SUMS/minisign key, DEST, lock or
    # override variable changes. e3363219 (with d825e90a, afee5cc7, 0cfc24df)
    # picks the glibc build on Linux x86_64 where the host can run it, as the
    # targets below do, and adds AM_INSTALL_LINUX_LIBC to choose; the rest is
    # macOS and help text. Keep approval explicit: a checksum refresh alone must
    # never authorize a new receipt adapter.
    case "$installer_sha" in
        6fd6ed2b83271021cf84845aa7f895da8967d130aa3949abc778eddd88b1aaa7|\
        3de2d65db5405432e56e28eddfd5046226fc8d2bedf53b7fb56a003aa9e88454|\
        16c12f599faa11e633dd6bcf9a4f9fb4c0436a7a7514b249eff295bf0ef00af8|\
        3ad113dd53c55102b48f472f36672576e068f6f8d8999dad69ac0536043af300|\
        b44be67a4f0894ee2b2554b7308adda3ff5d38bc0f7d08b724d464bb80f9880e)
            ;;
        *)
            log_to_file "MCP Agent Mail release adapter has not reviewed installer SHA-256 ${installer_sha:-<missing>}; using the independently verified upstream installer. Maintainers must review the adapter before enabling release reuse."
            return 1
            ;;
    esac
    # Archive-derived inventory and target-account lock coordination require
    # Python. Without it retain the existing verified installer path.
    update_system_binary_path python3 >/dev/null || return 1
    local override=""
    for override in OWNER REPO ARTIFACT_URL CHECKSUM CHECKSUM_URL SIGSTORE_BUNDLE_URL DEST \
        ACFS_VERIFIED_INSTALLER_CACHE AM_INSTALL_LOCK_FILE AM_LINK_DIR AM_INSTALL_LINUX_LIBC \
        PYTHON_MIGRATION_MARKER PYTHON_MIGRATION_SKIP_MARKER; do
        [[ -z "${!override:-}" ]] || return 1
    done
    [[ "${AM_OFFLINE:-0}" == 0 ]] || return 1

    local tag="${VERSION:-}" major="" minor="" patch=""
    [[ -n "$tag" ]] || tag="$(update_tool_latest_release_tag mcp_agent_mail)" || return 1
    [[ "$tag" =~ ^v?([0-9]{1,6})\.([0-9]{1,6})\.([0-9]{1,6})(-[0-9A-Za-z][0-9A-Za-z.-]*)?$ ]] || return 1
    major="${BASH_REMATCH[1]}" minor="${BASH_REMATCH[2]}" patch="${BASH_REMATCH[3]}"
    ((10#$major > 0 || 10#$minor > 3 || (10#$minor == 3 && 10#$patch >= 31))) || return 1
    tag="v${tag#v}"

    local uname_bin="" minisign_bin="" timeout_bin="" jq_bin="" awk_bin="" sed_bin=""
    uname_bin="$(update_system_binary_path uname)" || return 1
    minisign_bin="$(update_system_binary_path minisign)" || return 1
    timeout_bin="$(update_system_binary_path timeout)" || return 1
    jq_bin="$(update_system_binary_path jq)" || return 1
    awk_bin="$(update_system_binary_path awk)" || return 1
    sed_bin="$(update_system_binary_path sed)" || return 1
    local platform="" arch="" target="" candidate="" artifact="" artifact_sha=""
    platform="$("$uname_bin" -s)" || return 1
    arch="$("$uname_bin" -m)" || return 1
    local -a targets=() candidates=()
    case "$platform/$arch" in
        Linux/x86_64|Linux/amd64)
            # The faster glibc build needs glibc 2.28, like the upstream choice.
            local getconf_bin="" glibc=""
            targets=(x86_64-unknown-linux-musl x86_64-unknown-linux-gnu)
            if getconf_bin="$(update_system_binary_path getconf)" \
                && glibc="$("$getconf_bin" GNU_LIBC_VERSION 2>/dev/null)" \
                && [[ "$glibc" =~ ^glibc\ ([0-9]+)\.([0-9]+) ]] \
                && ((BASH_REMATCH[1] > 2 || (BASH_REMATCH[1] == 2 && BASH_REMATCH[2] >= 28))); then
                targets=(x86_64-unknown-linux-gnu x86_64-unknown-linux-musl)
            fi
            ;;
        Linux/aarch64|Linux/arm64) targets=(aarch64-unknown-linux-gnu) ;;
        *) return 1 ;;
    esac
    for target in "${targets[@]}"; do
        candidates+=("mcp-agent-mail-$target.tar.xz" "mcp-agent-mail-$target.tar.gz")
    done

    local manifest="" signature="" status=0 manifest_sha="" signature_sha="" contract=""
    local release_base="https://github.com/Dicklesworthstone/mcp_agent_mail_rust/releases/download/$tag"
    local public_key='RWTQGPeLsnm9G7VFdFWkkcRi3wJK/PqsYxWC+oLNN74W9IjBxRU1Xu70'
    manifest="$(update_create_target_readable_temp_file acfs-am-manifest)" || return 1
    signature="$(update_create_target_readable_temp_file acfs-am-signature)" || {
        rm -f -- "$manifest"
        return 1
    }
    local -a fetch_args=(--connect-timeout 5 --max-time 15 --max-filesize 1048576
        -A 'agentic_coding_flywheel_setup-agent (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)')
    if ! update_curl "${fetch_args[@]}" "$release_base/SHA256SUMS" > "$manifest" \
        || ! update_curl "${fetch_args[@]}" "$release_base/SHA256SUMS.minisig" > "$signature" \
        || ! "$timeout_bin" --signal=KILL 15 "$minisign_bin" -Vm "$manifest" -x "$signature" -P "$public_key" >/dev/null 2>&1; then
        status=1
    fi
    # Minisign authenticates line 3 with its global signature. Match the exact
    # product/tag and the upstream contract's accepted source-commit forms.
    local comment="" signed_metadata="" signed_commit="" prefix=""
    if [[ "$status" -eq 0 ]]; then
        comment="$("$sed_bin" -n '3p' "$signature")"
        comment="${comment%$'\r'}"
        prefix="trusted comment: mcp_agent_mail_rust $tag "
        if [[ "$comment" != "$prefix"* ]]; then
            status=1
        else
            signed_metadata="${comment#"$prefix"}"
            signed_commit="$signed_metadata"
            case "$signed_metadata" in
                source\ *\ SHA256SUMS)
                    signed_commit="${signed_metadata#source }"
                    signed_commit="${signed_commit% SHA256SUMS}"
                    ;;
            esac
            if [[ "$signed_metadata" != SHA256SUMS && ! "$signed_commit" =~ ^[0-9a-fA-F]{40}$ ]]; then
                status=1
            fi
        fi
    fi
    if [[ "$status" -eq 0 ]]; then
        for candidate in "${candidates[@]}"; do
            # Exactly one well-formed entry, never the first of duplicates.
            if artifact_sha="$("$awk_bin" -v asset="$candidate" '
                $2 == asset || $2 == ("./" asset) || $2 == ("*" asset) {
                    count++; hash=$1; if (NF != 2) bad=1
                }
                END {
                    if (count == 0) exit 1
                    if (count != 1 || bad || length(hash) != 64 || hash ~ /[^0-9A-Fa-f]/) exit 2
                    print tolower(hash)
                }
                ' "$manifest")"; then
                artifact="$candidate"
                break
            elif [[ "$?" -ne 1 ]]; then
                status=1
                break
            fi
        done
        [[ -n "$artifact" ]] || status=1
    fi
    if [[ "$status" -eq 0 ]]; then
        manifest_sha="$(update_sha256_file "$manifest")" || status=1
        signature_sha="$(update_sha256_file "$signature")" || status=1
        contract="$("$jq_bin" -cn --arg url "$installer_url" --arg pin "$installer_sha" \
            --arg tag "$tag" --arg artifact "$release_base/$artifact" --arg hash "$artifact_sha" \
            --arg manifest "$manifest_sha" --arg signature "$signature_sha" --arg key "$public_key" \
            --arg platform "$platform/$arch" \
            '{adapter:"agent-mail-minisign-v2",installer:{url:$url,sha256:$pin},release:{tag:$tag,artifact:$artifact,sha256:$hash,manifest:$manifest,signature:$signature,key:$key},platform:$platform,options:["--yes","--no-service","--force","--offline","AM_INSTALL_SKIP_MCP_SETUP=1","AM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1"]}')" || status=1
    fi
    rm -f -- "$manifest" "$signature"
    [[ "$status" -eq 0 ]] || return 1
    am_contract_result=("$contract" "$tag" "$release_base/$artifact" "$artifact_sha")
}

# Installer and service idempotency are deliberately separate. Even a verified
# payload no-op must reconcile a changed unit or repair an unhealthy service.
update_agent_mail() {
    local agent_mail_rc=0
    update_agent_mail_impl "$@" || agent_mail_rc=$?
    # All early exits release the coprocess-held lock. The service cannot
    # inherit the lock descriptor, which exists only in its owner process.
    update_agent_mail_lock_release || true
    return "$agent_mail_rc"
}

update_agent_mail_impl() {
    local minisign_ready="${1:-false}" tool=mcp_agent_mail
    local url="${KNOWN_INSTALLERS[$tool]:-}" expected_sha256=""
    expected_sha256="$(get_checksum "$tool")"
    local -a am_installer_runner=()
    if [[ "$DRY_RUN" == true ]]; then
        log_item skip "MCP Agent Mail" "dry-run: verify release/install evidence + reconcile service"
        return 0
    elif update_tool_hold_details "$tool"; then
        log_item skip "MCP Agent Mail" "HELD: $UPDATE_LAST_HOLD_DETAILS"
        update_note_held_tool "$tool"
        return 0
    elif [[ "$minisign_ready" != true ]]; then
        log_item fail "MCP Agent Mail" "$(update_minisign_missing_details)"
        return 0
    elif ! update_verified_installer_runner am_installer_runner; then
        log_item fail "MCP Agent Mail" "cannot enforce verified installer deadline"
        return 0
    elif [[ -z "$url" || -z "$expected_sha256" ]]; then
        log_item fail "MCP Agent Mail" "unknown installer URL/checksum"
        return 0
    fi

    local target_user="" target_home="" target_context_error=""
    target_user="$(update_target_user 2>/dev/null || true)"
    if [[ -z "$target_user" ]]; then
        target_context_error="unable to resolve target user"
    else
        target_home="$(update_target_home "$target_user" 2>/dev/null || true)"
        if [[ -z "$target_home" || "$target_home" != /* || "$target_home" == / ]]; then
            target_context_error="unable to resolve target home for '$target_user'"
        fi
    fi
    if [[ -n "$target_context_error" ]]; then
        update_finish_cmd_fail "MCP Agent Mail" "$target_context_error"
        return 0
    fi

    local -a am_release=() am_release_args=() am_stage=()
    local -a am_files=("$target_home/mcp_agent_mail/am" "$target_home/mcp_agent_mail/mcp-agent-mail")
    local am_current=false am_lock_rc=0 am_lock_held=false am_payload_inventory=""
    if update_agent_mail_release_contract am_release "$url" "$expected_sha256"; then
        # Resolve once and constrain the upstream installer to those exact
        # archive bytes; a latest-release race cannot mint a false receipt.
        am_release_args=(--version "${am_release[1]}" --artifact-url "${am_release[2]}" --checksum "${am_release[3]}")
        # Share the upstream destination lock through receipt verification and
        # service work. A pending transaction requires the installer to recover
        # it, so release our acquisition before running the installer itself.
        local am_transaction_clear=false
        update_agent_mail_lock_acquire "$target_home" || am_lock_rc=$?
        case "$am_lock_rc" in
            0)
                am_lock_held=true
                am_lock_rc=0
                update_agent_mail_lock_check || am_lock_rc=$?
                case "$am_lock_rc" in
                    0) am_transaction_clear=true ;;
                    2) ;; # Upstream recovery owns the active journal.
                    *) update_finish_cmd_fail "MCP Agent Mail" "installer lock authority changed"; return 0 ;;
                esac
                ;;
            3) ;; # Fresh install: upstream creates its destination authority.
            *) update_finish_cmd_fail "MCP Agent Mail" "another installer is active or the destination lock is unsafe"; return 0 ;;
        esac
        if [[ "$FORCE_MODE" != true && "$am_transaction_clear" == true ]] \
            && update_release_receipt match "$tool" "${am_release[0]}" "${am_files[@]}"; then
            am_current=true
            log_to_file "MCP Agent Mail installation already verified at ${am_release[1]}; skipping installer download and execution"
        fi
    fi
    if [[ "$am_current" != true ]]; then
        if [[ "$am_lock_held" == true ]]; then
            if ! update_agent_mail_lock_release; then
                update_finish_cmd_fail "MCP Agent Mail" "could not release installer lock before installation"
                return 0
            fi
            am_lock_held=false
        fi
        local tmp_install="" installer_chmod_bin="" am_installer_sha=""
        tmp_install="$(update_create_target_readable_temp_file "acfs-install-am" 2>/dev/null)" || tmp_install=""
        if [[ -z "$tmp_install" ]]; then
            log_item fail "MCP Agent Mail" "failed to create target-readable temp file for verified installer"
            return 0
        fi
        if ! verify_checksum "$url" "$expected_sha256" "$tool" > "$tmp_install"; then
            rm -f -- "$tmp_install"
            log_item fail "MCP Agent Mail" "verification failed"
            return 0
        fi
        installer_chmod_bin="$(update_system_binary_path chmod 2>/dev/null || true)"
        if [[ -z "$installer_chmod_bin" ]] || ! "$installer_chmod_bin" 0755 "$tmp_install"; then
            rm -f -- "$tmp_install"
            update_finish_cmd_fail "MCP Agent Mail" "failed to make verified installer executable"
            return 0
        fi
        # Verification may refresh the approved pin. Bind evidence only to the
        # exact reviewed bytes actually executed, never a stale expected SHA.
        am_installer_sha="$(update_sha256_file "$tmp_install" 2>/dev/null || true)"
        if [[ ${#am_release[@]} -gt 0 && "$am_installer_sha" != "$expected_sha256" ]]; then
            # A refreshed pin is allowed to install, but the old adapter must
            # not attest its payload or impose an unreviewed local-artifact route.
            am_release=()
            am_release_args=()
        fi
        if [[ ${#am_release[@]} -gt 0 ]]; then
            if ! update_agent_mail_stage_release am_stage "${am_release[0]}" "${am_release[2]}" "${am_release[3]}" "$target_home"; then
                rm -f -- "$tmp_install"
                update_finish_cmd_fail "MCP Agent Mail" "authenticated release staging failed"
                return 0
            fi
            am_payload_inventory="${am_stage[0]}"
            am_release_args=(--version "${am_release[1]}" --artifact-url "${am_stage[1]}" --checksum "${am_release[3]}" --offline)
        fi
        update_release_receipt invalidate "$tool" '{}' >/dev/null 2>&1 || true
        log_item run "MCP Agent Mail"
        local am_installer_env=$'AM_INSTALL_SKIP_MCP_SETUP=1\nAM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1'
        local am_installer_tmpdir="" am_installer_rc=0
        am_installer_tmpdir="$(update_private_installer_tmpdir "$tool" "$am_installer_env")"
        [[ -z "$am_installer_tmpdir" ]] || am_installer_env+=$'\n'"TMPDIR=$am_installer_tmpdir"
        # We already decided to install. Upstream --force suppresses its
        # informational probes of the old binaries, which may be corrupted;
        # it never disables release checksum/signature verification.
        update_run_logged_passthrough update_run_in_target_context "$am_installer_env" \
            "${am_installer_runner[@]}" "$tmp_install" --dest "$target_home/mcp_agent_mail" --yes --no-service --force \
            "${am_release_args[@]}" </dev/null || am_installer_rc=$?
        rm -f -- "$tmp_install"
        if [[ -n "$am_installer_tmpdir" ]]; then
            update_remove_target_installer_tmpdir "$tool" "$am_installer_tmpdir" || true
        fi
        if [[ ${#am_stage[@]} -gt 0 ]]; then
            update_remove_target_installer_tmpdir "$tool" "${am_stage[2]}" || true
        fi
        if [[ "$am_installer_rc" -ne 0 ]]; then
            log_item fail "MCP Agent Mail" "installer failed (exit $am_installer_rc)"
            return 0
        fi
        if [[ ${#am_release[@]} -gt 0 ]]; then
            if ! update_agent_mail_lock_acquire "$target_home" || ! update_agent_mail_lock_check; then
                update_finish_cmd_fail "MCP Agent Mail" "installation changed or another installer is active before reconciliation"
                return 0
            fi
            am_lock_held=true
            if ! update_release_receipt check-verified "$tool" "${am_release[0]}" "$am_payload_inventory" "${am_files[@]}"; then
                update_finish_cmd_fail "MCP Agent Mail" "installed payload differs from the authenticated release archive"
                return 0
            fi
        fi
        if [[ ${#am_release[@]} -gt 0 && "$am_installer_sha" == "$expected_sha256" \
              && "${KNOWN_INSTALLERS[$tool]:-}" == "$url" && "$(get_checksum "$tool")" == "$expected_sha256" ]]; then
            local cli_version="" server_version=""
            if cli_version="$(update_run_smoke_probe "${am_files[0]}" --version)" \
                && server_version="$(update_run_smoke_probe "${am_files[1]}" --version)" \
                && [[ "$cli_version" == "am ${am_release[1]#v}" \
                   && "$server_version" == "mcp-agent-mail ${am_release[1]#v}" ]] \
                && update_release_receipt write-verified "$tool" "${am_release[0]}" "$am_payload_inventory" "${am_files[@]}"; then
                log_to_file "Recorded verified Agent Mail release/install evidence for ${am_release[1]}"
            else
                log_to_file "Agent Mail install evidence unavailable; next update will reverify through the installer"
            fi
        fi
    fi

    if [[ "$am_lock_held" == true ]] && ! update_agent_mail_lock_check; then
        update_finish_cmd_fail "MCP Agent Mail" "installer transaction or lock authority changed before service reconciliation"
        return 0
    fi
    local am_service_rc=1
    if update_source_stack_lib; then
        if ! ACFS_STACK_TRUST_TARGET_HOME=true TARGET_USER="$target_user" TARGET_HOME="$target_home" \
            _stack_repair_agent_mail_cli_symlink; then
            update_finish_cmd_fail "MCP Agent Mail" "command link repair failed"
            return 0
        fi
        am_service_rc=0
        ACFS_STACK_TRUST_TARGET_HOME=true TARGET_USER="$target_user" TARGET_HOME="$target_home" \
            _stack_configure_agent_mail_service || am_service_rc=$?
    fi
    if [[ "$am_service_rc" -eq 75 ]]; then
        # Explicit local service opt-out remains a success, including on a
        # payload no-op. A per-tool hold above suppresses BOTH operations.
        update_finish_cmd_ok "MCP Agent Mail" "service skipped: local opt-out"
    elif [[ "$am_service_rc" -eq 0 ]] && \
        ACFS_STACK_TRUST_TARGET_HOME=true TARGET_USER="$target_user" TARGET_HOME="$target_home" _stack_wait_for_agent_mail_health; then
        if [[ "$am_current" == true ]]; then
            log_item skip "MCP Agent Mail" "already ${am_release[1]}; signed release and installed payload verified; service reconciled"
        else
            update_finish_cmd_ok "MCP Agent Mail"
        fi
    else
        update_finish_cmd_fail "MCP Agent Mail" "service setup/readiness failed"
    fi
}

# Use the deployed helper, so persistent NTM commands never point into an
# updater's temporary checkout or staging directory. The helper recognizes
# native/ACFS defaults and preserves unrelated settings and custom commands.
update_configure_ntm_policy() {
    update_load_module_selection || return 1
    update_module_is_selected stack.ntm || return 0
    [[ "$DRY_RUN" != true ]] || return 0
    update_tool_hold_details ntm && return 0

    local target_user="" target_home="" acfs_home="" helper="" python="" candidate=""
    target_user="$(update_target_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    acfs_home="$(update_runtime_acfs_home)" || return 1
    helper="$acfs_home/scripts/lib/ntm_policy.py"
    if [[ ! -f "$helper" ]]; then
        # Only the self-update step puts it there; --repair-runtime doesn't.
        printf 'NTM launch policy is missing; run acfs update without --no-self-update to install it: %s\n' "$helper" >&2
        return 1
    fi
    for candidate in /usr/bin/python3 /usr/local/bin/python3 /opt/homebrew/bin/python3; do
        [[ -x "$candidate" ]] || continue
        if update_run_maintenance_in_target_context ntm "$candidate" -I "$helper" parser >/dev/null 2>&1; then
            python="$candidate"
            break
        fi
    done
    if [[ -z "$python" ]]; then
        printf 'NTM launch policy requires Python with TOML support; repair the ACFS runtime and retry\n' >&2
        return 1
    fi
    update_run_maintenance_in_target_context ntm "$python" -I "$helper" configure \
        --project "$target_home" --state-file "${ACFS_STATE_FILE:-$acfs_home/state.json}" \
        --target-home "$target_home" --target-user "$target_user" --discover-binaries
}

update_stack() {
    if [[ "$UPDATE_STACK" != "true" ]]; then
        return 0
    fi
    update_load_module_selection || return 1
    update_selection_has_prefix stack. utils. || return 0

    log_section "Agent Flywheel Stack"

    if ! update_require_security; then
        log_item "fail" "stack updates" "security verification unavailable (missing security.sh/checksums.yaml)"
        return 0
    fi

    # Brenner Bot - skip all toolchain deps (NTM, CASS, CM) because ACFS
    # installs/updates them individually below.  Previously only --skip-cass
    # was passed, causing brenner's install_toolchain() to redundantly rebuild
    # NTM and CM from source — a 5+ hour hang on slow machines (fixes #210).
    if update_module_is_selected stack.brenner_bot; then
        capture_version_before "brenner"
        run_cmd "Brenner Bot" update_run_verified_installer brenner_bot --skip-ntm --skip-cass --skip-cm
        if capture_version_after "brenner"; then
            update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[brenner]}" "${VERSION_AFTER[brenner]}"
        fi
    fi

    # Selected tools retain their existing install/update and failure handling.
    if update_module_is_selected stack.ntm; then
        capture_version_before "ntm"
        if update_run_verified_installer_or_existing_on_transient "NTM" ntm ntm ntm; then
            # Reconcile even after a transient download failure retained a
            # working binary. Holds, rollback backoff and previews stay inert.
            if [[ "$DRY_RUN" != true && -z "$UPDATE_LAST_BACKOFF_DETAILS" ]] \
                && ! update_tool_hold_details ntm; then
                run_cmd "NTM launch policy" update_configure_ntm_policy
            fi
        fi
        if capture_version_after "ntm"; then
            update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[ntm]}" "${VERSION_AFTER[ntm]}"
        fi
    fi

    # minisign (issue #375): the MCP Agent Mail and CAAM installers fail
    # closed without it. A held tool must not provision prerequisites merely
    # because it belongs to the saved selection. Existing tool dispatch below
    # retains hold reporting and failure accounting.
    local minisign_ready=true
    if { update_module_is_selected stack.mcp_agent_mail && ! update_tool_hold_details mcp_agent_mail; } \
        || { update_module_is_selected stack.caam && ! update_tool_hold_details caam; }; then
        update_ensure_minisign || minisign_ready=false
    fi

    # Verify release/install evidence before downloading an unchanged Agent
    # Mail installer; always reconcile its managed service after a payload no-op.
    update_run_selected_module stack.mcp_agent_mail update_agent_mail "$minisign_ready"

    # Meta Skill (ms) - always install/update (installer is idempotent)
    update_run_selected_module stack.meta_skill update_run_verified_installer_or_existing_on_transient "Meta Skill" ms ms ms --easy-mode || true

    # APR (Automated Plan Reviser Pro) - always install/update
    update_run_selected_module stack.automated_plan_reviser run_cmd "APR" update_run_verified_installer apr --easy-mode

    # Process Triage (pt) - always install/update
    update_run_selected_module stack.process_triage run_cmd "Process Triage" update_run_verified_installer pt

    # xf (X Archive Search) - always install/update
    update_run_selected_module utils.xf run_cmd "xf" update_run_verified_installer xf --easy-mode

    # Preserve the selected installation's repair policy: an interrupted first
    # install can leave JFP absent, and --force must be able to restore it.
    # A hold protects missing tools too and takes precedence over --force.
    if ! update_module_is_selected stack.jeffreysprompts; then
        log_item "skip" "JeffreysPrompts" "$(update_module_skip_reason stack.jeffreysprompts)"
    elif update_skip_held_tool jfp "JeffreysPrompts"; then
        :
    elif update_binary_exists jfp || [[ "$FORCE_MODE" == "true" ]]; then
        run_cmd "JeffreysPrompts" update_run_verified_installer jfp
    else
        log_item "skip" "JeffreysPrompts" "not installed (use --force to install)"
    fi

    # UBS - always install/update (installer is idempotent). --skip-hooks: the
    # nightly runs from $HOME, and UBS's --easy-mode auto-accepted its hook
    # prompts there, re-installing the legacy git_safety_guard that
    # cleanup_legacy_git_safety_guard had just removed and writing
    # $CLAUDE_PROJECT_DIR-relative hook paths into the user-level
    # ~/.claude/settings.json every night (#400). ACFS wires agent hooks (DCG)
    # itself; per-project UBS hooks are a choice made inside a repo.
    # --skip-ast-grep: update_cargo_tools maintains ast-grep. UBS cannot see
    # that copy from here and would put an older one in front of it.
    update_run_selected_module stack.ultimate_bug_scanner run_cmd "Ultimate Bug Scanner" update_run_verified_installer ubs --easy-mode --skip-hooks --skip-ast-grep

    # Beads Viewer - always install/update
    update_run_selected_module stack.beads_viewer run_cmd "Beads Viewer" update_run_verified_installer bv

    # Beads Rust (br) - local issue tracker CLI - always install/update
    update_run_selected_module stack.beads_rust run_cmd "Beads Rust" update_run_verified_installer br

    # CASS - always install/update. Its upstream installer uses a lock inside
    # TMPDIR; give it an ACFS-owned target-user temp root so stale shared
    # /tmp or /data/tmp locks cannot make only CASS fail during `acfs update`.
    update_run_selected_module stack.cass update_run_verified_installer_with_target_tmpdir_or_existing_on_transient "CASS" cass cass cass --easy-mode --verify || true

    # CASS Memory - always install/update, but do not trust installer exit 0
    # unless the CLI is still present and versionable afterward.
    update_run_selected_module stack.cm update_run_verified_installer_or_existing_on_transient "CASS Memory" cm cm cm --easy-mode --verify || true

    # CAAM - always install/update. Releases >= 0.1.18 are minisign-signed and
    # the installer fails closed without minisign (#375); a held CAAM still
    # skips through the shared path regardless.
    if ! update_module_is_selected stack.caam; then
        log_item "skip" "CAAM" "$(update_module_skip_reason stack.caam)"
    elif [[ "$minisign_ready" == "true" || "$DRY_RUN" == "true" ]] || update_tool_hold_details caam; then
        run_cmd "CAAM" update_run_verified_installer caam
    else
        log_item "fail" "CAAM" "$(update_minisign_missing_details)"
    fi

    # SLB - install when absent; refresh only ACFS-managed binaries (#329).
    # An operator-audited/pinned binary is preserved unless ACFS_FORCE_SLB_UPDATE=1.
    update_run_selected_module stack.slb run_cmd "SLB" update_run_slb_verified_install

    # RU (Repo Updater) - always install/update
    update_run_selected_module stack.ru run_cmd "RU" update_run_verified_installer_with_env ru "RU_NON_INTERACTIVE=1"

    # DCG (Destructive Command Guard) - always install/update, but do not
    # report a transient installer/network failure when an existing dcg remains
    # usable and versionable.
    update_run_selected_module stack.dcg update_run_verified_installer_or_existing_on_transient "DCG" dcg dcg dcg --easy-mode || true
    # A hold protects configuration as well as the installed binary.
    if update_module_is_selected stack.dcg && update_module_is_selected agents.claude \
        && ! update_tool_hold_details dcg \
        && ! update_skip_held_tool claude "DCG Hook (Claude configuration)" \
        && update_binary_exists dcg && update_binary_exists claude; then
        local dcg_bin=""
        dcg_bin="$(update_binary_path dcg 2>/dev/null || true)"
        if [[ -n "$dcg_bin" ]]; then
            run_cmd "DCG Hook" update_run_maintenance_in_target_context hook "$dcg_bin" install --force 2>/dev/null || true
        fi
    fi

    # RCH (Remote Compilation Helper) - the verified-installer path skips an
    # unchanged installed release before it can drain the daemon (#530).
    # An operator's RCH_SKIP_SKILL=1 (for example in a drop-in for
    # acfs-nightly-update.service) tells the installer to leave the rch agent
    # skill alone when another tool manages it
    # (Dicklesworthstone/remote_compilation_helper#93). Forward it as an
    # explicit installer env assignment: when the installer runs for another
    # user through sudo, sudo drops the caller's environment. Binary, hook and
    # daemon updates are unaffected; rch installers that predate the variable
    # ignore it.
    if ! update_module_is_selected stack.rch; then
        log_item "skip" "RCH" "$(update_module_skip_reason stack.rch)"
    elif [[ "${RCH_SKIP_SKILL:-}" == "1" ]]; then
        run_cmd "RCH" update_run_verified_installer_with_env rch "RCH_SKIP_SKILL=1" --easy-mode
    else
        run_cmd "RCH" update_run_verified_installer rch --easy-mode
    fi

    # GIIL (Google Image Inline Linker) - always install/update
    update_run_selected_module utils.giil run_cmd "GIIL" update_run_verified_installer giil

    # CSCTF (Chat Shared Conversation To File) - always install/update
    update_run_selected_module utils.csctf run_cmd "CSCTF" update_run_verified_installer csctf

    # SRPS (System Resource Protection Script) - always install/update
    update_run_selected_module stack.srps run_cmd "SRPS" update_run_verified_installer srps

    # TRU (Toon Rust) - always install/update
    update_run_selected_module utils.toon_rust run_cmd "TRU" update_run_verified_installer tru

    # RANO - always install/update
    update_run_selected_module utils.rano run_cmd "RANO" update_run_verified_installer rano

    # MDWB (Markdown Web Browser) - always install/update
    update_run_selected_module utils.mdwb run_cmd "MDWB" update_run_verified_installer mdwb --yes

    # S2P (Source to Prompt TUI) - always install/update
    update_run_selected_module utils.s2p run_cmd "S2P" update_run_verified_installer s2p -- --skip-cass

    # FrankenSearch (fsfs) - prefer the small Linux release asset to avoid
    # upstream's missing-full-binary source-build fallback on Ubuntu.
    update_run_selected_module stack.frankensearch run_cmd "FrankenSearch" update_run_fsfs_installer --easy-mode

    # Storage Ballast Helper (sbh) - always install/update
    update_run_selected_module stack.storage_ballast_helper run_cmd "SBH" update_run_verified_installer sbh

    # Cross-Agent Session Resumer (casr) - always install/update
    update_run_selected_module stack.cross_agent_session_resumer run_cmd "CASR" update_run_verified_installer casr

    # ASCII Art Diagram Corrector - install the pinned, checksummed release;
    # preserve opt-in scope and holds, including a missing --force repair.
    if update_module_is_selected utils.aadc; then
        if update_skip_held_tool aadc "AADC"; then
            :
        elif update_binary_exists aadc || [[ "$FORCE_MODE" == "true" ]]; then
            capture_version_before "aadc"
            run_cmd "AADC" update_run_aadc_installer
            if capture_version_after "aadc"; then
                update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[aadc]}" "${VERSION_AFTER[aadc]}"
            fi
        else
            log_item "skip" "AADC" "not installed (use --force to install)"
        fi
    fi

    # Rust Proxy (rust_proxy) - update when installed, or install with --force
    if update_module_is_selected utils.rust_proxy && { update_binary_exists rust_proxy || [[ "$FORCE_MODE" == "true" ]]; }; then
        capture_version_before "rust_proxy"
        run_cmd "Rust Proxy" update_run_cargo_git_source_install https://github.com/Dicklesworthstone/rust_proxy.git rust_proxy
        if capture_version_after "rust_proxy"; then
            update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[rust_proxy]}" "${VERSION_AFTER[rust_proxy]}"
        fi
    fi

    # Coding Agent Usage Tracker (caut) - maintain the selected source-built
    # utility, including a missing installation explicitly repaired with --force.
    if update_module_is_selected utils.caut; then
        if update_skip_held_tool caut "CAUT"; then
            :
        elif update_binary_exists caut || [[ "$FORCE_MODE" == "true" ]]; then
            capture_version_before "caut"
            run_cmd "CAUT" update_run_cargo_git_source_install https://github.com/Dicklesworthstone/coding_agent_usage_tracker.git caut
            if capture_version_after "caut"; then
                update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[caut]}" "${VERSION_AFTER[caut]}"
            fi
        else
            log_item "skip" "CAUT" "not installed (use --force to install)"
        fi
    fi

    # Agent Settings Backup (asb) - update when installed, or install with --force
    if update_module_is_selected stack.agent_settings_backup && { update_binary_exists asb || [[ "$FORCE_MODE" == "true" ]]; }; then
        run_cmd "ASB" update_run_asb_installer
    fi

    # Post-Compact Reminder (pcr) - only update when Claude Code is installed
    local pcr_hook_script=""
    pcr_hook_script="$(update_runtime_primary_bin_dir 2>/dev/null || true)"
    [[ -n "$pcr_hook_script" ]] && pcr_hook_script="$pcr_hook_script/claude-post-compact-reminder"
    if ! update_module_is_selected stack.pcr; then
        log_item "skip" "PCR" "$(update_module_skip_reason stack.pcr)"
    elif ! update_binary_exists claude; then
        log_item "skip" "PCR" "Claude Code not installed"
    elif [[ -z "$pcr_hook_script" ]]; then
        log_item "fail" "PCR" "unable to resolve target hook path"
    elif [[ -e "$pcr_hook_script" || "$FORCE_MODE" == "true" ]]; then
        local pcr_mtime_before=""
        local pcr_mtime_after=""
        pcr_mtime_before="$(get_file_mtime "$pcr_hook_script" 2>/dev/null || true)"
        if [[ -n "$pcr_mtime_before" ]]; then
            log_to_file "PCR hook mtime before: $pcr_mtime_before ($pcr_hook_script)"
        else
            log_to_file "PCR hook mtime before: missing ($pcr_hook_script)"
        fi

        run_cmd "PCR" update_run_pcr_installer_and_verify "$pcr_hook_script"

        pcr_mtime_after="$(get_file_mtime "$pcr_hook_script" 2>/dev/null || true)"
        if [[ -n "$pcr_mtime_after" ]]; then
            log_to_file "PCR hook mtime after: $pcr_mtime_after ($pcr_hook_script)"
        else
            log_to_file "PCR hook mtime after: missing ($pcr_hook_script)"
        fi

        if [[ -n "$pcr_mtime_before" && -n "$pcr_mtime_after" && "$pcr_mtime_before" != "$pcr_mtime_after" ]]; then
            update_say "       ${DIM}%s → %s${NC}\n" "$pcr_mtime_before" "$pcr_mtime_after"
        elif [[ -n "$pcr_mtime_after" ]]; then
            log_to_file "PCR hook already up to date: mtime unchanged ($pcr_mtime_after)"
        fi
    else
        log_item "skip" "PCR" "not installed (use --force to install)"
    fi

    # DSR (Doodlestein Self-Releaser) - always install/update
    update_run_selected_module stack.doodlestein_self_releaser run_cmd "DSR" update_run_verified_installer dsr --easy-mode

    # EE (Eidetic Engine) - always install/update
    update_run_selected_module stack.eidetic_engine_cli run_cmd "EE" update_run_verified_installer ee --easy-mode

    # FMD (Franken Markdown) - always install/update
    update_run_selected_module stack.franken_markdown run_cmd "FMD" update_run_verified_installer fmd --easy-mode

    # PI (Pi Agent Rust) - always install/update
    update_run_selected_module stack.pi_agent_rust run_cmd "PI" update_run_verified_installer pi --yes --easy-mode

    # PFR (Power Failure Resumer) - always install/update
    update_run_selected_module stack.power_failure_resumer run_cmd "PFR" update_run_verified_installer pfr --easy-mode --install-skill
}

# ============================================================
# Flywheel Agent Guide Generation (~/.acfs/docs/flywheel-agent-guide.md)
# ============================================================
update_root_agents_md() {
    [[ "$UPDATE_AGENTS" == true || "$UPDATE_STACK" == true ]] || return 0
    update_load_module_selection || return 1
    # Intersect the requested update categories with saved installation scope.
    # An agents-only installation must not regenerate guidance on --stack-only
    # (or vice versa) just because one side of each condition is selected.
    if ! { [[ "$UPDATE_AGENTS" == true ]] && update_selection_has_prefix agents.; } \
        && ! { [[ "$UPDATE_STACK" == true ]] && update_selection_has_prefix stack.; }; then
        return 0
    fi
    log_section "Agent Guide"

    local root_agents_generator=""
    root_agents_generator="$(update_binary_path flywheel-update-agents-md 2>/dev/null || true)"

    if [[ -z "$root_agents_generator" ]]; then
        local candidate=""
        local primary_bin=""
        local runtime_acfs_home=""
        primary_bin="$(update_runtime_primary_bin_dir 2>/dev/null || true)"
        runtime_acfs_home="$(update_runtime_acfs_home 2>/dev/null || true)"
        local -a security_candidates=()
        [[ -n "$primary_bin" ]] && security_candidates+=("$primary_bin/flywheel-update-agents-md")
        [[ -n "$runtime_acfs_home" ]] && security_candidates+=("$runtime_acfs_home/bin/flywheel-update-agents-md")
        if [[ -n "${ACFS_REPO_ROOT:-}" ]]; then
            security_candidates+=("${ACFS_REPO_ROOT}/scripts/generate-root-agents-md.sh")
        fi

        for candidate in "${security_candidates[@]}"; do
            if [[ -n "$candidate" ]] && [[ -f "$candidate" ]]; then
                root_agents_generator="$(update_maintenance_absolute_path "$candidate")" || return 1
                break
            fi
        done
    fi
    if [[ -z "$root_agents_generator" || "$root_agents_generator" != /* || ! -f "$root_agents_generator" ]]; then
        log_item "skip" "Agent guide" "flywheel-update-agents-md not installed"
        return 0
    fi
    local -a generator_argv=("$root_agents_generator")
    if [[ ! -x "$root_agents_generator" ]]; then
        local bash_bin=""
        bash_bin="$(update_system_binary_path bash 2>/dev/null || true)"
        if [[ -z "$bash_bin" ]]; then
            log_item "fail" "Agent guide" "system bash unavailable"
            return 0
        fi
        generator_argv=("$bash_bin" "$root_agents_generator")
    fi
    # Installed command discovery still wins. A selected fallback can run
    # directly; refreshing a user guide does not require repairing a global
    # command link or falling back to an unresolved executable name.
    run_cmd "Agent guide" update_run_maintenance_in_target_context guide "${generator_argv[@]}"
}

# ============================================================
# Shell Tool Updates
# Related: bead db0
# ============================================================

# The verified installer has no standalone binary for the shared smoke check.
# Check the startup payload as the target account before reporting a repair.
update_install_missing_omz() {
    local omz_dir="$1" bash_bin="" installer_env=""
    if [[ -e "$omz_dir" || -L "$omz_dir" ]]; then
        printf 'Refusing to replace the existing shell path: %s\n' "$omz_dir" >&2
        return 1
    fi
    bash_bin="$(update_system_binary_path bash 2>/dev/null || true)"
    [[ -n "$bash_bin" ]] || return 1
    installer_env="ZSH=$omz_dir"$'\nRUNZSH=no\nCHSH=no\nKEEP_ZSHRC=yes\nPATH=/usr/sbin:/usr/bin:/sbin:/bin'
    update_run_verified_installer_with_env ohmyzsh "$installer_env" \
        --unattended --keep-zshrc || return $?
    if ! update_run_shell_command 10 "$bash_bin" --noprofile --norc -p -c \
        '[[ -r "$1/oh-my-zsh.sh" && -s "$1/oh-my-zsh.sh" && -d "$1/lib" ]]' bash "$omz_dir"; then
        printf 'Oh-My-Zsh installer returned without a readable startup payload: %s\n' "$omz_dir" >&2
        return 1
    fi
}

# Clone into an adjacent private staging directory, then publish only a complete
# payload. An interrupted or invalid clone must leave the requested install path
# available for a later --force retry, without replacing a concurrent install.
update_install_shell_repository() {
    local destination="$1" repository="$2" payload="$3" utility=""
    local -A shell_bins=()
    for utility in bash git mkdir mktemp mv rmdir; do
        shell_bins["$utility"]="$(update_system_binary_path "$utility" 2>/dev/null || true)"
        [[ -n "${shell_bins[$utility]}" ]] || return 1
    done
    update_run_shell_command 120 "${shell_bins[bash]}" --noprofile --norc -p -c '
        set -eu
        destination=$1 repository=$2 payload=$3
        git_bin=$4 mkdir_bin=$5 mktemp_bin=$6 mv_bin=$7 rmdir_bin=$8
        [[ "$destination" == /* && "$destination" != / ]] || exit 1
        if [[ -e "$destination" || -L "$destination" ]]; then
            printf "Refusing to replace the existing shell path: %s\n" "$destination" >&2
            exit 1
        fi
        umask 077
        parent=${destination%/*}
        "$mkdir_bin" -p -- "$parent"
        stage=$("$mktemp_bin" -d "$parent/.acfs-shell.XXXXXX")
        if ! "$git_bin" clone --depth=1 -- "$repository" "$stage/tree"; then
            printf "Shell clone failed; diagnostic files retained at %s\n" "$stage" >&2
            exit 1
        fi
        if [[ ! -r "$stage/tree/$payload" || ! -s "$stage/tree/$payload" || ! -d "$stage/tree/.git" ]]; then
            printf "Shell clone is missing %s; retained at %s\n" "$payload" "$stage" >&2
            exit 1
        fi
        # -n never replaces a path installed concurrently. GNU mv returns zero
        # on that no-op, so explicitly check that the staged tree was moved.
        "$mv_bin" -nT -- "$stage/tree" "$destination"
        if [[ -e "$stage/tree" ]]; then
            printf "Shell destination appeared during repair; retained clone at %s\n" "$stage" >&2
            exit 1
        fi
        "$rmdir_bin" -- "$stage"
    ' bash "$destination" "$repository" "$payload" "${shell_bins[git]}" \
        "${shell_bins[mkdir]}" "${shell_bins[mktemp]}" "${shell_bins[mv]}" "${shell_bins[rmdir]}"
}

# Do not create theme/plugin directories inside an absent OMZ install: doing so
# makes its installer refuse the next repair because the destination now exists.
update_can_repair_shell_component() {
    update_is_read_only_mode && return 0
    local omz_dir="" bash_bin=""
    omz_dir="$(update_shell_install_dir omz 2>/dev/null || true)"
    bash_bin="$(update_system_binary_path bash 2>/dev/null || true)"
    [[ -n "$omz_dir" && -n "$bash_bin" ]] || return 1
    update_run_shell_command 10 "$bash_bin" --noprofile --norc -p -c \
        '[[ -r "$1/oh-my-zsh.sh" && -s "$1/oh-my-zsh.sh" && -d "$1/lib" ]]' bash "$omz_dir"
}

# log_item "fail" counts a failure and handles --abort-on-failure. The parts below
# must still return 0: main runs under set -e, so a 1 would end the whole update
# there, before the stack tools and the summary.

# Update Oh-My-Zsh via its built-in upgrade script
update_omz() {
    update_skip_held_tool omz "Oh-My-Zsh" && return 0
    update_skip_held_tool ohmyzsh "Oh-My-Zsh" && return 0
    local omz_dir=""
    omz_dir="$(update_shell_install_dir omz 2>/dev/null || true)"

    if [[ -z "$omz_dir" ]]; then
        log_item "fail" "Oh-My-Zsh" "unable to resolve target shell directory"
        return 0
    fi
    if [[ ! -d "$omz_dir" ]]; then
        if [[ "$FORCE_MODE" == true ]]; then
            run_cmd "Oh-My-Zsh (install)" update_install_missing_omz "$omz_dir"
        else
            log_item "skip" "Oh-My-Zsh" "not installed"
        fi
        return 0
    fi

    capture_version_before "omz"

    # OMZ has its own upgrade script that handles everything
    # Set DISABLE_UPDATE_PROMPT to avoid interactive prompts
    local upgrade_script="$omz_dir/tools/upgrade.sh"
    if [[ -x "$upgrade_script" ]]; then
        local env_bin=""
        env_bin="$(update_system_binary_path env 2>/dev/null || true)"
        [[ -n "$env_bin" ]] || { log_item "fail" "Oh-My-Zsh" "system env unavailable"; return 0; }
        run_cmd "Oh-My-Zsh upgrade" update_run_shell_command 120 "$env_bin" DISABLE_UPDATE_PROMPT=true "$upgrade_script"
    elif [[ -f "$upgrade_script" ]]; then
        local env_bin="" bash_bin=""
        env_bin="$(update_system_binary_path env 2>/dev/null || true)"
        bash_bin="$(update_system_binary_path bash 2>/dev/null || true)"
        [[ -n "$env_bin" && -n "$bash_bin" ]] || { log_item "fail" "Oh-My-Zsh" "system env/bash unavailable"; return 0; }
        run_cmd "Oh-My-Zsh upgrade" update_run_shell_command 120 "$env_bin" DISABLE_UPDATE_PROMPT=true "$bash_bin" "$upgrade_script"
    else
        # Fallback to git pull
        if [[ -d "$omz_dir/.git" ]]; then
            run_cmd "Oh-My-Zsh (git pull)" update_run_shell_git "$omz_dir" pull --ff-only
        else
            log_item "skip" "Oh-My-Zsh" "no upgrade mechanism found"
            return 0
        fi
    fi

    # Show version change without double-counting
    if capture_version_after "omz"; then
        update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[omz]}" "${VERSION_AFTER[omz]}"
    fi
}

# Update Powerlevel10k theme via git
update_p10k() {
    update_skip_held_tool p10k "Powerlevel10k" && return 0
    local p10k_dir=""
    p10k_dir="$(update_shell_install_dir custom 2>/dev/null || true)"
    [[ -z "$p10k_dir" ]] || p10k_dir+="/themes/powerlevel10k"

    if [[ -z "$p10k_dir" ]]; then
        log_item "fail" "Powerlevel10k" "unable to resolve target shell directory"
        return 0
    fi
    if [[ ! -d "$p10k_dir" ]]; then
        if [[ "$FORCE_MODE" != true ]]; then
            log_item "skip" "Powerlevel10k" "not installed"
        elif ! update_can_repair_shell_component; then
            log_item "skip" "Powerlevel10k" "Oh-My-Zsh must be repaired first"
        else
            run_cmd "Powerlevel10k (install)" update_install_shell_repository "$p10k_dir" \
                https://github.com/romkatv/powerlevel10k.git powerlevel10k.zsh-theme
        fi
        return 0
    fi

    if [[ ! -d "$p10k_dir/.git" ]]; then
        log_item "skip" "Powerlevel10k" "not a git repo"
        return 0
    fi

    if update_is_read_only_mode; then
        log_item "skip" "Powerlevel10k" "dry-run: git pull --ff-only"
        return 0
    fi

    capture_version_before "p10k"

    # Use --ff-only to avoid merge conflicts
    local output=""
    local exit_code=0
    output=$(update_run_shell_git "$p10k_dir" pull --ff-only 2>&1) || exit_code=$?

    if [[ $exit_code -eq 0 ]]; then
        if ! grep -q "Already up to date" <<< "$output"; then
            if capture_version_after "p10k"; then
                log_item "ok" "Powerlevel10k updated" "${VERSION_BEFORE[p10k]} → ${VERSION_AFTER[p10k]}"
            else
                log_item "ok" "Powerlevel10k updated" "(version unchanged)"
            fi
        else
            log_item "ok" "Powerlevel10k" "already up to date"
        fi
    else
        # Check if it's a ff-only failure (local changes)
        if grep -qi "fatal.*not possible to fast-forward" <<< "$output"; then
            log_item "skip" "Powerlevel10k" "local changes detected, manual merge required"
            log_to_file "P10K update failed: $output"
        else
            log_item "fail" "Powerlevel10k" "git pull failed"
            log_to_file "P10K update failed: $output"
            # Note: log_item "fail" already increments FAIL_COUNT
        fi
    fi
}

# Update zsh plugins via git
update_zsh_plugins() {
    local zsh_custom=""
    zsh_custom="$(update_shell_install_dir custom 2>/dev/null || true)"
    if [[ -z "$zsh_custom" ]]; then
        log_item "fail" "zsh plugins" "unable to resolve target shell directory"
        return 0
    fi
    local plugins_dir="$zsh_custom/plugins"

    if update_is_read_only_mode; then
        local preview="dry-run: git pull --ff-only"
        [[ "$FORCE_MODE" != true ]] || preview+="; install missing manifest plugins"
        log_item "skip" "zsh plugins" "$preview"
        return 0
    fi

    # Known plugins to update
    local -a plugins=(
        "zsh-autosuggestions"
        "zsh-syntax-highlighting"
        "zsh-completions"
        "zsh-history-substring-search"
    )

    local updated=0
    local skipped=0
    local attempted=0
    local plugin=""

    for plugin in "${plugins[@]}"; do
        local plugin_dir="$plugins_dir/$plugin"

        if [[ ! -d "$plugin_dir" ]]; then
            [[ "$FORCE_MODE" == true ]] || continue
            # Only the two plugins provided by shell.omz in the manifest are
            # repairable. Other known plugins remain opt-in, update-only tools.
            case "$plugin" in
                zsh-autosuggestions|zsh-syntax-highlighting) ;;
                *) continue ;;
            esac
            ((attempted += 1))
            update_skip_held_tool "$plugin" "$plugin" && continue
            if ! update_can_repair_shell_component; then
                log_item "skip" "$plugin" "Oh-My-Zsh must be repaired first"
                continue
            fi
            run_cmd "$plugin (install)" update_install_shell_repository "$plugin_dir" \
                "https://github.com/zsh-users/$plugin.git" "$plugin.zsh"
            continue
        fi

        ((attempted += 1))
        update_skip_held_tool "$plugin" "$plugin" && continue

        if [[ ! -d "$plugin_dir/.git" ]]; then
            log_item "warn" "$plugin" "not a git repo (skipped)"
            log_to_file "Plugin $plugin exists but is not a git repo"
            continue
        fi

        local output=""
        local exit_code=0
        output=$(update_run_shell_git "$plugin_dir" pull --ff-only 2>&1) || exit_code=$?

        if [[ $exit_code -eq 0 ]]; then
            if ! grep -q "Already up to date" <<< "$output"; then
                log_item "ok" "$plugin" "updated"
                ((updated += 1))
            else
                ((skipped += 1))
            fi
        else
            if grep -qi "fatal.*not possible to fast-forward" <<< "$output"; then
                log_item "skip" "$plugin" "local changes"
            else
                log_item "fail" "$plugin" "git pull failed"
                log_to_file "$plugin update failed: $output"
            fi
        fi
    done

    if [[ $updated -eq 0 && $skipped -gt 0 ]]; then
        log_item "ok" "zsh plugins" "$skipped plugins already up to date"
    elif [[ $attempted -eq 0 ]]; then
        log_item "skip" "zsh plugins" "no plugins installed"
    fi
}

# Update Atuin with its dedicated cargo-dist updater, falling back only when
# older installations do not provide one.
update_atuin() {
    update_skip_held_tool atuin "Atuin" && return 0
    local atuin_bin=""
    local atuin_update_bin=""
    local target_home=""
    local ver_after=""
    atuin_bin="$(update_tool_binary_path "atuin" 2>/dev/null || true)"
    if [[ -z "$atuin_bin" && "$FORCE_MODE" != "true" ]]; then
        log_item "skip" "Atuin" "not installed"
        return 0
    fi

    capture_version_before "atuin"
    local needs_reinstall=false

    target_home="$(update_target_home "$(update_target_user)" 2>/dev/null || true)"
    [[ -n "$target_home" ]] && atuin_update_bin="$target_home/.atuin/bin/atuin-update"

    if [[ -n "$atuin_bin" && -x "$atuin_update_bin" ]]; then
        if run_cmd_attempt_with_retry "Atuin updater" update_run_bounded_in_target_context "$atuin_update_bin"; then
            # The repair writes the wrapper and edits agent settings.
            [[ "$DRY_RUN" != "true" ]] || return 0
            if ! update_repair_atuin_install >/dev/null 2>&1; then
                log_item "fail" "Atuin" "updated, but agent-integration cleanup failed"
                return 0
            fi
            ver_after="$(get_version "atuin")"
            if [[ -n "$ver_after" && "$ver_after" != "unknown" ]]; then
                log_to_file "Atuin updater succeeded (version: $ver_after), skipping setup installer"
            else
                log_to_file "Atuin updater ran but version check was inconclusive; agent-aware setup fallback remains disabled"
            fi
        else
            log_item "skip" "Atuin" "dedicated updater failed; agent-aware setup fallback is disabled"
            return 0
        fi
    # Compatibility path for releases that exposed self-update on the main CLI.
    elif [[ -n "$atuin_bin" ]] && update_run_bounded_in_target_context "$atuin_bin" --help 2>&1 | grep "self-update" >/dev/null; then
        if run_cmd_attempt_with_retry "Atuin self-update" update_run_bounded_in_target_context "$atuin_bin" self-update; then
            [[ "$DRY_RUN" != "true" ]] || return 0
            if ! update_repair_atuin_install >/dev/null 2>&1; then
                log_item "fail" "Atuin" "updated, but agent-integration cleanup failed"
                return 0
            fi
            # If self-update succeeded, check whether version is now current;
            # skip the heavier reinstall path to avoid a stalling curl download.
            ver_after="$(get_version "atuin")"
            if [[ -n "$ver_after" && "$ver_after" != "unknown" ]]; then
                log_to_file "Atuin self-update succeeded (version: $ver_after), skipping reinstall"
            else
                # self-update ran but we can't determine version — fall through
                log_to_file "Atuin self-update ran but version check inconclusive, trying reinstall"
                needs_reinstall=true
            fi
        else
            log_to_file "Atuin self-update failed, trying reinstall"
            needs_reinstall=true
        fi
    else
        needs_reinstall=true
    fi

    if [[ "$needs_reinstall" == "true" ]]; then
        if update_require_security; then
            if declare -p KNOWN_INSTALLERS >/dev/null 2>&1 && [[ "${KNOWN_INSTALLERS[atuin]-}" == "https://setup.atuin.sh" ]]; then
                if [[ -z "$atuin_bin" ]]; then
                    log_item "fail" "Atuin" "cannot repair missing tool with the agent-aware setup installer"
                else
                    log_item "skip" "Atuin" "refusing agent-aware setup installer"
                fi
                return 0
            fi
            local install_desc="Atuin (reinstall)"
            [[ -n "$atuin_bin" ]] || install_desc="Atuin (install)"
            if ! update_run_verified_installer_with_shell_repair "$install_desc" "atuin" update_repair_atuin_install; then
                :
            fi
        else
            if [[ -z "$atuin_bin" ]]; then
                log_item "fail" "Atuin" "not installed and checksum-verified installer unavailable"
                return 0
            fi
            # Last resort: no checksum verification available
            if [[ "$YES_MODE" == "true" ]]; then
                log_item "skip" "Atuin" "checksum verification unavailable (missing security.sh/checksums.yaml)"
            else
                log_item "skip" "Atuin" "no self-update command, manual update recommended"
                local curl_cmd="curl --connect-timeout 30 --max-time 300 -fsSL"
                if command -v curl &>/dev/null && curl --help all 2>/dev/null | grep -q -- '--proto'; then
                    curl_cmd="curl --proto '=https' --proto-redir '=https' --connect-timeout 30 --max-time 300 -fsSL"
                fi
                log_to_file "Atuin update (manual; review first):"
                log_to_file "  ${curl_cmd} https://github.com/atuinsh/atuin/releases/latest/download/atuin-installer.sh -o /tmp/atuin.install.sh"
                log_to_file "  sed -n '1,120p' /tmp/atuin.install.sh"
                log_to_file "  ATUIN_NO_MODIFY_PATH=1 bash /tmp/atuin.install.sh"
            fi
            return 0
        fi
    fi

    # Show version change without double-counting
    if capture_version_after "atuin"; then
        update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[atuin]}" "${VERSION_AFTER[atuin]}"
    fi
}

# Update Zoxide via reinstall (checksum verified)
update_zoxide() {
    update_skip_held_tool zoxide "Zoxide" && return 0
    local zoxide_bin=""
    zoxide_bin="$(update_tool_binary_path "zoxide" 2>/dev/null || true)"
    if [[ -z "$zoxide_bin" && "$FORCE_MODE" != "true" ]]; then
        log_item "skip" "Zoxide" "not installed"
        return 0
    fi

    capture_version_before "zoxide"

    # Zoxide doesn't have self-update, reinstall via official installer
    if update_require_security; then
        local install_desc="Zoxide (reinstall)"
        [[ -n "$zoxide_bin" ]] || install_desc="Zoxide (install)"
        if ! update_run_verified_installer_with_shell_repair "$install_desc" "zoxide" update_repair_zoxide_install; then
            :
        fi
    else
        if [[ -z "$zoxide_bin" ]]; then
            log_item "fail" "Zoxide" "not installed and checksum-verified installer unavailable"
            return 0
        fi
        # Last resort: no checksum verification available
        if [[ "$YES_MODE" == "true" ]]; then
            log_item "skip" "Zoxide" "checksum verification unavailable (missing security.sh/checksums.yaml)"
        else
            log_item "skip" "Zoxide" "no self-update command, manual update recommended"
            local curl_cmd="curl --connect-timeout 30 --max-time 300 -fsSL"
            if command -v curl &>/dev/null && curl --help all 2>/dev/null | grep -q -- '--proto'; then
                curl_cmd="curl --proto '=https' --proto-redir '=https' --connect-timeout 30 --max-time 300 -fsSL"
            fi
            log_to_file "Zoxide update (manual; review first):"
            log_to_file "  ${curl_cmd} https://raw.githubusercontent.com/ajeetdsouza/zoxide/main/install.sh -o /tmp/zoxide.install.sh"
            log_to_file "  sed -n '1,120p' /tmp/zoxide.install.sh"
            log_to_file "  bash /tmp/zoxide.install.sh"
        fi
        return 0
    fi

    # Show version change without double-counting
    if capture_version_after "zoxide"; then
        update_say "       ${DIM}%s → %s${NC}\n" "${VERSION_BEFORE[zoxide]}" "${VERSION_AFTER[zoxide]}"
    fi
}

# Load only the local, reviewed release contract from the active runtime.
# A subshell keeps security.sh's globals out of the updater and never refreshes
# unrelated installer checksums or interprets the manifest as executable YAML.
update_lazytui_release() (
    local security_library="${_UPDATE_STATE_LIBRARY%/*}/security.sh"
    local -a release=()
    [[ -f "$security_library" ]] || return 1
    # shellcheck source=security.sh
    source "$security_library" || return 1
    acfs_lazytui_release "$1" release || return 1
    printf '%s\n' "${release[@]}"
)

update_lazytui_managed_path() {
    case "${1:-}" in
        lazygit|lazydocker) printf '/usr/local/bin/%s\n' "$1" ;;
        *) return 1 ;;
    esac
}

# Both upstream programs identify the version explicitly; LazyGit prints
# "version=..." among build metadata, while LazyDocker prints "Version: ...".
# Capture inside the bounded target shell so a leaked stdout cannot hang the
# updater, and never execute a selected user-owned command as the invoking root.
update_lazytui_version() {
    local binary="$1" expected="${2:-}" bash_bin="" env_bin=""
    local UPDATE_CMD_TIMEOUT="${UPDATE_SMOKE_TIMEOUT:-20}"
    [[ -f "$binary" && -x "$binary" ]] || return 1
    bash_bin="$(update_system_binary_path bash)" || return 1
    env_bin="$(update_system_binary_path env)" || return 1
    update_run_bounded_in_target_context "$env_bin" -u BASH_ENV -u ENV \
        "$bash_bin" --noprofile --norc -c '
            output=$("$1" --version) || exit $?
            pattern="(^|[[:space:],])[Vv]ersion[:=][[:blank:]]*v?([0-9]{1,9}[.][0-9]{1,9}[.][0-9]{1,9})([[:space:],]|$)"
            [[ "$output" =~ $pattern ]] || { printf "Invalid TUI version output: %s\n" "$output" >&2; exit 1; }
            version="${BASH_REMATCH[2]}"
            [[ -z "$2" || "$version" == "$2" ]] || {
                printf "Expected TUI version %s, received %s\n" "$2" "$version" >&2; exit 1;
            }
            printf "%s\n" "$version"
        ' acfs-lazytui "$binary" "$expected"
}

# Presence of an apt package is insufficient when a manual binary shadows it.
# Require ownership of the resolved command, or an installed package when its
# command is missing and --force will repair it. Preserve Debian package holds.
update_lazytui_apt_package() {
    local tool="$1" binary="$2" dpkg_bin="" readlink_bin="" resolved="" owners="" line="" package="" status=""
    dpkg_bin="$(update_system_binary_path dpkg-query)" || return 1
    if [[ -n "$binary" ]]; then
        readlink_bin="$(update_system_binary_path readlink)" || return 1
        resolved="$(_run_bounded "$readlink_bin" -f -- "$binary")" || return 1
        owners="$(_run_bounded "$dpkg_bin" -S "$resolved" 2>/dev/null)" || return 1
        while IFS= read -r line; do
            [[ "$line" == *": $resolved" ]] || continue
            package="${line%": $resolved"}"
            [[ "$package" =~ ^[a-z0-9][a-z0-9+.-]*(:[a-z0-9]+)?$ ]] || continue
            break
        done <<< "$owners"
        [[ "$package" =~ ^[a-z0-9][a-z0-9+.-]*(:[a-z0-9]+)?$ ]] || return 1
    else
        package="$tool"
    fi
    status="$(_run_bounded "$dpkg_bin" -W '-f=${Status}' "$package" 2>/dev/null)" || return 1
    [[ "$status" == 'install ok installed' || "$status" == 'hold ok installed' ]] || return 1
    printf '%s\n%s\n' "$package" "$status"
}

# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_lazytui_package_install() {
    local tool="$1" package="$2" apt_bin="" env_bin="" binary=""
    local -a sudo_cmd=() install_options=(--only-upgrade)
    [[ "${package%%:*}" == "$tool" && "$package" =~ ^(lazygit|lazydocker)(:[a-z0-9]+)?$ ]] || return 1
    apt_bin="$(update_system_binary_path apt-get)" || return 1
    env_bin="$(update_system_binary_path env)" || return 1
    update_sudo_prefix sudo_cmd || return 1
    [[ "$FORCE_MODE" != true ]] || install_options=(--reinstall)
    update_prepare_apt_for_installers
    if [[ "$UPDATE_APT_INDEX_READY" != true ]]; then
        update_run_command_capture_with_retry "$tool package metadata" \
            "${sudo_cmd[@]}" "$env_bin" DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 \
            "$apt_bin" -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
        UPDATE_APT_INDEX_READY=true
    fi
    update_run_command_capture_with_retry "$tool package installation" \
        "${sudo_cmd[@]}" "$env_bin" DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 \
        "$apt_bin" -o DPkg::Lock::Timeout=600 install -y "${install_options[@]}" "$package" || return $?
    binary="$(update_binary_path "$tool" 2>/dev/null)" || return 1
    update_lazytui_version "$binary"
}

# Stage only the exact regular binary from a checksum-verified release. No
# archive path is extracted onto the filesystem, and staged bytes are probed
# under the target account before any privileged replacement occurs.
# shellcheck disable=SC2317,SC2329  # invoked indirectly via run_cmd()
update_lazytui_install_release() (
    local tool="$1" destination="$2" version="$3" url="$4" expected_sha="$5"
    local archive="" staged="" curl_bin="" python_bin="" chmod_bin="" actual_sha=""
    local had_previous=false
    local -a sudo_cmd=()
    [[ "$tool" == lazygit || "$tool" == lazydocker ]] || return 1
    [[ "$version" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ && "$expected_sha" =~ ^[a-f0-9]{64}$ ]] || return 1
    [[ "$url" == "https://github.com/jesseduffield/$tool/releases/download/v$version/${tool}_${version}_Linux_"*.tar.gz ]] || return 1
    [[ "$destination" == "$(update_lazytui_managed_path "$tool")" ]] || return 1
    if [[ -L "$destination" || ( -e "$destination" && ! -f "$destination" ) \
        || -L "$destination.prev" || ( -e "$destination.prev" && ! -f "$destination.prev" ) ]]; then
        printf 'Refusing unsafe %s binary or backup path.\n' "$tool" >&2
        return 1
    fi
    curl_bin="$(update_system_binary_path curl)" || return 1
    python_bin="$(update_system_binary_path python3)" || return 1
    chmod_bin="$(update_system_binary_path chmod)" || return 1
    update_sudo_prefix sudo_cmd || return 1
    trap '[[ -z "$archive" ]] || rm -f -- "$archive"; [[ -z "$staged" ]] || rm -f -- "$staged"' EXIT
    archive="$(update_create_target_readable_temp_file "acfs-$tool-archive")" || return 1
    staged="$(update_create_target_readable_temp_file "acfs-$tool-binary")" || return 1
    _run_bounded "$curl_bin" -q --fail --silent --show-error --location \
        --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 175 \
        --max-redirs 5 --max-filesize 67108864 \
        -A 'agentic_coding_flywheel_setup-agent (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)' \
        --output "$archive" "$url" || return $?
    actual_sha="$(update_sha256_file "$archive")" || return 1
    if [[ "$actual_sha" != "$expected_sha" ]]; then
        printf '%s release checksum mismatch; installed binary was preserved.\n' "$tool" >&2
        return 1
    fi
    _run_bounded "$python_bin" -I -c '
import os, shutil, sys, tarfile
archive, staged, tool = sys.argv[1:]
with tarfile.open(archive, "r:gz") as release:
    matches = [member for member in release if member.name == tool]
    if len(matches) != 1 or not matches[0].isfile() or not 0 < matches[0].size <= 134217728:
        raise SystemExit("Release must contain exactly one regular TUI binary")
    with release.extractfile(matches[0]) as source:
        fd = os.open(staged, os.O_WRONLY | os.O_TRUNC | os.O_NOFOLLOW)
        with os.fdopen(fd, "wb") as target:
            shutil.copyfileobj(source, target)
' "$archive" "$staged" "$tool" || return 1
    "$chmod_bin" 0755 "$staged" || return 1
    update_lazytui_version "$staged" "$version" || return 1
    if [[ -f "$destination" ]]; then
        update_atomic_deploy_file "$destination" "$destination.prev" "" "$destination" "$tool previous binary" \
            "${sudo_cmd[@]}" || return 1
        had_previous=true
    fi
    update_atomic_deploy_file "$staged" "$destination" 0755 "" "$tool reviewed release" \
        "${sudo_cmd[@]}" || return 1
    if ! update_lazytui_version "$destination" "$version"; then
        if [[ "$had_previous" == true ]]; then
            update_atomic_deploy_file "$destination.prev" "$destination" "" "$destination.prev" "$tool rollback" \
                "${sudo_cmd[@]}" || { printf '%s rollback failed.\n' "$tool" >&2; return 1; }
            printf '%s published binary failed verification; previous binary restored.\n' "$tool" >&2
        else
            "${sudo_cmd[@]}" rm -f -- "$destination" || return 1
            printf '%s published binary failed verification; failed fresh install removed.\n' "$tool" >&2
        fi
        return 1
    fi
)

update_lazytui() {
    local tool="$1" binary="" destination="" package_info="" contract="" current="" component=""
    local -a package=() release=() current_parts=() release_parts=()
    [[ "$tool" == lazygit || "$tool" == lazydocker ]] || return 1
    [[ "$UPDATE_SHELL" == true ]] || return 0
    update_load_module_selection || return 1
    update_module_is_selected "tools.$tool" || return 0
    update_skip_held_tool "$tool" "$tool" && return 0
    binary="$(update_binary_path "$tool" 2>/dev/null || true)"
    if [[ -z "$binary" && "$FORCE_MODE" != true ]]; then
        log_item skip "$tool" "not installed (repair requires --force)"
        return 0
    fi
    if [[ "$UPDATE_DISTRO_FAMILY" != arch ]]; then
        package_info="$(update_lazytui_apt_package "$tool" "$binary" 2>/dev/null || true)"
    fi
    if [[ -n "$package_info" ]]; then
        mapfile -t package <<< "$package_info"
        if [[ "${package[1]}" == 'hold ok installed' ]]; then
            log_item skip "$tool" "held by the system package manager"
        elif [[ "${package[0]%%:*}" != "$tool" ]]; then
            log_to_file "$tool: preserving command owned by ${package[0]}"
            run_cmd "$tool verification (externally managed package)" update_lazytui_version "$binary"
        elif [[ "$UPDATE_TUI_PACKAGES" == true ]]; then
            run_cmd "$tool package maintenance" update_lazytui_package_install "$tool" "${package[0]}"
        elif [[ -z "$binary" ]]; then
            log_item skip "$tool" "missing; --no-apt prevents package repair"
        else
            run_cmd "$tool verification (--no-apt)" update_lazytui_version "$binary"
        fi
        return 0
    fi
    destination="$(update_lazytui_managed_path "$tool")" || return 1
    if [[ -n "$binary" && "$binary" != "$destination" ]]; then
        log_to_file "$tool: preserving externally managed command at $binary"
        run_cmd "$tool verification (externally managed)" update_lazytui_version "$binary"
        return 0
    fi
    if ! contract="$(update_lazytui_release "$tool")"; then
        update_finish_cmd_fail "$tool" "no reviewed release contract for this platform"
        return 0
    fi
    mapfile -t release <<< "$contract"
    [[ ${#release[@]} -eq 3 ]] || { update_finish_cmd_fail "$tool" "invalid reviewed release contract"; return 0; }
    if [[ -n "$binary" ]]; then
        current="$(update_lazytui_version "$binary" 2>/dev/null || true)"
        if [[ -n "$current" ]]; then
            IFS=. read -r -a current_parts <<< "$current"
            IFS=. read -r -a release_parts <<< "${release[0]}"
            for component in 0 1 2; do
                if (( 10#${current_parts[component]} > 10#${release_parts[component]} )); then
                    log_item skip "$tool" "installed $current is newer than reviewed ${release[0]}; preserving it"
                    return 0
                fi
                (( 10#${current_parts[component]} == 10#${release_parts[component]} )) || break
            done
            if [[ "$current" == "${release[0]}" && "$FORCE_MODE" != true ]]; then
                log_item skip "$tool" "already at reviewed release $current"
                return 0
            fi
        elif [[ "$FORCE_MODE" != true ]]; then
            update_finish_cmd_fail "$tool" "installed binary failed verification; use --force to repair it"
            return 0
        fi
    fi
    run_cmd "$tool reviewed release ${release[0]}" update_lazytui_install_release \
        "$tool" "$destination" "${release[@]}"
}

# Main shell update dispatcher
update_shell() {
    if [[ "$UPDATE_SHELL" != "true" ]]; then
        return 0
    fi
    update_load_module_selection || return 1

    log_section "Shell Tools"

    # Git-based updates (OMZ, P10K, plugins)
    update_run_selected_module shell.omz update_omz
    update_run_selected_module shell.omz update_p10k
    update_run_selected_module shell.omz update_zsh_plugins

    # Installer-based updates (Atuin, Zoxide)
    update_run_selected_module tools.atuin update_atuin
    update_run_selected_module tools.zoxide update_zoxide
    update_run_selected_module tools.lazygit update_lazytui lazygit
    update_run_selected_module tools.lazydocker update_lazytui lazydocker

    # Keep the runtime source selected during self-update. A fetched-runtime
    # fallback must not be undone by a later sync from the dirty checkout.
    local source_ref="${_ACFS_RUNTIME_SOURCE_REF:-}"
    source_ref="$(update_resolve_deployment_ref "$source_ref")" || return 1
    sync_acfs_deployed "$source_ref" --shell-config || return $?
    # Re-run after the sync so the first run that deploys an atuin-owning
    # acfs.zshrc also retires the unmanaged ~/.zshrc init line (#359).
    cleanup_unmanaged_atuin_init
    sync_acfs_global_wrapper "$source_ref" || return $?
    sync_acfs_global_command_links
}

# ============================================================
# Summary
# ============================================================

# After the tools have been updated, an ACFS-managed service can still be
# executing the binary that was just replaced -- `cass --version` reports the
# new release while the live watcher runs the old, now-deleted inode (issue
# #381). Report it loudly; never restart a service group behind the operator's
# back, because that would cut off in-flight agent work.
#
# Opt-in (#464): ACFS_UPDATE_RESTART_SERVICES names services (comma- or
# space-separated, e.g. "cm" or "cm,cass") that the operator has chosen to have
# restarted when, and only when, this report finds them stale. Unset keeps the
# report-only default. Set it in a drop-in for acfs-nightly-update.service to
# limit it to the nightly run.
update_run_service_command() {
    local duration="$1" services_script="$2"
    shift 2
    local bash_bin="" env_bin="" timeout_bin=""
    local target_user="" target_home="" target_bin="" target_path=""
    bash_bin="$(update_system_binary_path bash)" || return 1
    env_bin="$(update_system_binary_path env)" || return 1
    timeout_bin="$(update_system_binary_path timeout)" || return 1
    [[ -n "$bash_bin" && -n "$env_bin" && -n "$timeout_bin" ]] || return 1
    target_user="$(update_target_user)" || return 1
    target_home="$(update_target_home "$target_user")" || return 1
    target_bin="$(update_runtime_primary_bin_dir)" || return 1
    target_path="$(PATH="$UPDATE_PRIVILEGED_PATH" ACFS_BIN_DIR="$target_bin" update_target_path "$target_home")" || return 1

    # Reuse the account runner and its XDG storage normalization, but never
    # borrow the caller's service manager or tmux socket. Derive the runtime
    # directory after dropping privileges, using the actual target UID. An
    # absent user bus must stay absent rather than falling back to root's bus.
    local UPDATE_CMD_TIMEOUT="$duration"
    update_run_maintenance_in_target_context guide "$env_bin" \
        -u BASH_ENV -u ENV -u XDG_RUNTIME_DIR -u DBUS_SESSION_BUS_ADDRESS \
        -u DBUS_SESSION_BUS_PID -u DBUS_SYSTEM_BUS_ADDRESS -u DBUS_STARTER_ADDRESS \
        -u DBUS_STARTER_BUS_TYPE -u SYSTEMD_BUS_ADDRESS -u SYSTEMD_HOST -u SYSTEMD_MACHINE \
        -u TMUX -u TMUX_PANE -u TMUX_TMPDIR \
        "PATH=$target_path" "ACFS_BIN_DIR=$target_bin" \
        "$bash_bin" --noprofile --norc -c '
            runtime_dir="/run/user/$EUID"
            if [[ -d "$runtime_dir" && ! -L "$runtime_dir" && -O "$runtime_dir" ]]; then
                export XDG_RUNTIME_DIR="$runtime_dir"
                if [[ -S "$runtime_dir/bus" && ! -L "$runtime_dir/bus" && -O "$runtime_dir/bus" ]]; then
                    export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus"
                fi
            fi
            exec "$@"
        ' acfs-service-context "$bash_bin" --noprofile --norc "$services_script" "$@"
}

update_report_service_binary_drift() {
    local services_script=""
    local drift_output=""
    local service="" state="" detail=""
    local drift_rc=0
    local -a drift_cmd=()
    local -a restart_cmd=()
    local -a known_services=()
    local -a stale_services=()
    local -a requested_names=()
    local -a restart_services=()
    local reported=false
    local name="" module="" output="" restart_rc=0

    [[ "$DRY_RUN" == "true" ]] && return 0

    services_script="$(update_runtime_acfs_home 2>/dev/null || true)/scripts/lib/acfs-services.sh"
    [[ -r "$services_script" ]] || return 0

    drift_cmd=(update_run_service_command 30 "$services_script" drift --robot)
    drift_output="$("${drift_cmd[@]}" 2>/dev/null)" || drift_rc=$?
    # The robot protocol returns 1 when any managed service is stale. This is
    # still a complete observation, including when another service stays stale
    # after an opted-in restart. Transport failures and timeouts are not.
    if [[ "$drift_rc" -ne 0 && "$drift_rc" -ne 1 ]]; then
        log_to_file "Service drift inspection failed in the target account (exit $drift_rc); no service restarts were run"
        return 0
    fi
    [[ -n "$drift_output" ]] || return 0

    while IFS='|' read -r service state detail; do
        [[ -n "$service" ]] && known_services+=("$service")
        [[ -n "$service" && "$state" == "stale" ]] || continue
        if [[ "$reported" != "true" ]]; then
            reported=true
            echo ""
            printf "${YELLOW}${BOLD}! Updated tools are installed but not live${NC}\n"
            printf "${DIM}These ACFS-managed services still run the executable they started with:${NC}\n"
        fi
        printf "${YELLOW}  %s: %s${NC}\n" "$service" "$detail"
        printf "${DIM}    Restart just this service: acfs services restart %s${NC}\n" "$service"
        log_to_file "SERVICE BINARY DRIFT: $service: $detail"
        stale_services+=("$service")
    done <<< "$drift_output"

    [[ "$reported" == "true" ]] || return 0

    # Restart only the stale services the operator listed. Names are matched
    # against the services the drift report itself returned, so an unknown or
    # misspelled entry restarts nothing; say so rather than ignore it silently.
    local requested="${ACFS_UPDATE_RESTART_SERVICES:-}"
    read -r -a requested_names <<< "${requested//,/ }"
    for name in "${requested_names[@]+"${requested_names[@]}"}"; do
        if [[ " ${known_services[*]} " != *" $name "* ]]; then
            log_to_file "ACFS_UPDATE_RESTART_SERVICES: ignoring unknown service '$name' (managed: ${known_services[*]})"
            printf "${DIM}    ACFS_UPDATE_RESTART_SERVICES: ignoring unknown service '%s' (managed: %s)${NC}\n" "$name" "${known_services[*]}"
            continue
        fi
        [[ " ${stale_services[*]} " == *" $name "* ]] || continue
        if [[ "$UPDATE_STACK" != true ]]; then
            log_to_file "ACFS_UPDATE_RESTART_SERVICES: leaving '$name' running because stack updates are disabled"
            continue
        fi
        # A standing nightly restart opt-in cannot enlarge a targeted update
        # or take ownership of services omitted from this installation.
        update_load_module_selection || return 1
        case "$name" in
            agent-mail) module=stack.mcp_agent_mail ;;
            cm) module=stack.cm ;;
            cass) module=stack.cass ;;
            *)
                log_to_file "ACFS_UPDATE_RESTART_SERVICES: leaving '$name' running because its manifest module is unknown"
                continue
                ;;
        esac
        if ! update_module_is_selected "$module"; then
            log_to_file "ACFS_UPDATE_RESTART_SERVICES: leaving '$name' running because $module is not selected for this installation"
            continue
        fi
        # A stale process still deserves a report. Applying a newer binary
        # by restarting it must respect the same hold as the install step.
        if update_skip_held_tool "${module#stack.}" "Restart $name"; then
            continue
        fi
        [[ " ${restart_services[*]-} " == *" $name "* ]] || restart_services+=("$name")
    done

    for service in "${restart_services[@]+"${restart_services[@]}"}"; do
        restart_cmd=(update_run_service_command 300 "$services_script" restart "$service")
        restart_rc=0
        output="$("${restart_cmd[@]}" 2>&1)" || restart_rc=$?
        log_to_file "ACFS_UPDATE_RESTART_SERVICES: acfs services restart $service exited $restart_rc: $output"
        if [[ $restart_rc -ne 0 ]]; then
            printf "${YELLOW}  Restart of %s failed (exit %s); it still runs the old binary. Details in the update log.${NC}\n" "$service" "$restart_rc"
            continue
        fi
        # Confirm with the same check that found the drift.
        drift_rc=0
        drift_output="$("${drift_cmd[@]}" 2>/dev/null)" || drift_rc=$?
        state=""
        if [[ "$drift_rc" -eq 0 || "$drift_rc" -eq 1 ]]; then
            state="$(printf '%s\n' "$drift_output" | awk -F'|' -v s="$service" '$1 == s { print $2 "|" $3; exit }')"
        fi
        if [[ "${state%%|*}" == "ok" ]]; then
            printf "${GREEN}  Restarted %s; it now runs the installed binary (ACFS_UPDATE_RESTART_SERVICES)${NC}\n" "$service"
            log_to_file "ACFS_UPDATE_RESTART_SERVICES: $service restarted and verified"
        else
            printf "${YELLOW}  Restarted %s, but the drift check now reports: %s${NC}\n" "$service" "${state:-no result}"
            log_to_file "ACFS_UPDATE_RESTART_SERVICES: $service restarted; drift check reports ${state:-no result}"
        fi
    done

    if [[ ${#restart_services[@]} -lt ${#stale_services[@]} ]]; then
        printf "${DIM}    A restart interrupts that service (Agent Mail stays up unless you restart it too);${NC}\n"
        printf "${DIM}    pick a quiescent moment so in-flight agent work is not cut off.${NC}\n"
        printf "${DIM}    To restart chosen services automatically when this happens: ACFS_UPDATE_RESTART_SERVICES=<names>${NC}\n"
    fi
    return 0
}

print_summary() {
    local backoff_summary=""
    if [[ $BACKOFF_COUNT -gt 0 ]]; then
        local deferred=""
        backoff_summary=", $BACKOFF_COUNT retry(s) deferred after verification failure"
        printf '\nVERIFICATION BACKOFF: %d update(s) deferred after earlier verification failures.\n' "$BACKOFF_COUNT"
        for deferred in "${UPDATE_BACKOFF_FAILURES[@]}"; do
            printf '  - %s\n' "$deferred"
            log_to_file "VERIFICATION BACKOFF: $deferred"
        done
        printf '%s\n' 'These failures remain unresolved; this run is not a full success.'
    fi

    # Pin failures are infrastructure blockers, not background noise among
    # ordinary tool failures. Keep the existing aggregate/exit-code contract,
    # but always name the blocked updates, including under --quiet.
    if [[ ${#UPDATE_PIN_FAILURES[@]} -gt 0 ]]; then
        local blocked=""
        printf '\nCHECKSUM BLOCKED: %d update(s) were refused before installer execution.\n' "${#UPDATE_PIN_FAILURES[@]}"
        for blocked in "${UPDATE_PIN_FAILURES[@]}"; do
            printf '  - %s\n' "$blocked"
            log_to_file "CHECKSUM BLOCKED: $blocked"
        done
        printf '%s\n' 'Review published checksums.yaml and the verification diagnostics; do not bypass the pin.'
        log_to_file 'Pin recovery requires reviewed checksums.yaml metadata; --force is not an override.'
    fi

    # Log footer to file
    if [[ -n "$UPDATE_LOG_FILE" ]]; then
        {
            echo ""
            echo "==============================================="
            echo "Summary"
            echo "==============================================="
            echo "Updated: $SUCCESS_COUNT"
            echo "Skipped: $SKIP_COUNT"
            echo "Failed:  $FAIL_COUNT"
            if [[ $BACKOFF_COUNT -gt 0 ]]; then
                echo "Backoff: $BACKOFF_COUNT (unresolved verification failures)"
            fi
            if [[ $HELD_COUNT -gt 0 ]]; then
                echo "Held:    $HELD_COUNT (${UPDATE_HELD_TOOLS[*]})"
            fi
            if [[ "$REBOOT_REQUIRED" == "true" ]]; then
                echo "Reboot:  REQUIRED"
            fi
            echo ""
            echo "Completed: $(date -Iseconds)"
            echo "==============================================="
        } >> "$UPDATE_LOG_FILE"
    fi

    # Console output (respects quiet mode for success, always shows failures)
    if [[ "$QUIET" != "true" ]]; then
        echo ""
        echo "============================================================"
        printf "Summary: ${GREEN}%d updated${NC}, ${DIM}%d skipped${NC}, ${RED}%d failed${NC}" "$SUCCESS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT"
        if [[ $BACKOFF_COUNT -gt 0 ]]; then
            printf ", ${YELLOW}%d in verification backoff${NC}" "$BACKOFF_COUNT"
        fi
        if [[ $HELD_COUNT -gt 0 ]]; then
            printf ", ${YELLOW}%d held${NC}" "$HELD_COUNT"
        fi
        printf "\n"
        echo ""

        # A hold must be reported every run, never silently applied (#357).
        if [[ $HELD_COUNT -gt 0 ]]; then
            printf "${YELLOW}Held tools (skipped by this run): %s${NC}\n" "${UPDATE_HELD_TOOLS[*]}"
            printf "${DIM}Review with 'acfs holds'; release with 'acfs unhold <tool>'.${NC}\n"
            echo ""
        fi

        if [[ $FAIL_COUNT -eq 0 && $BACKOFF_COUNT -eq 0 ]]; then
            printf "${GREEN}All updates completed successfully!${NC}\n"
        elif [[ $SUCCESS_COUNT -gt 0 ]]; then
            printf "${YELLOW}Partial failure: %d tool(s) updated, %d failed%s. Check output above.${NC}\n" "$SUCCESS_COUNT" "$FAIL_COUNT" "$backoff_summary"
        elif [[ $BACKOFF_COUNT -gt 0 ]]; then
            printf "${RED}Update incomplete: nothing was updated (%d error(s)%s).${NC}\n" "$FAIL_COUNT" "$backoff_summary"
        else
            printf "${RED}Update failed: nothing was updated (%d error(s)).${NC}\n" "$FAIL_COUNT"
        fi

        # Reboot warning
        if [[ "$REBOOT_REQUIRED" == "true" ]]; then
            echo ""
            printf "${YELLOW}${BOLD}⚠ System reboot required${NC}\n"
            printf "${DIM}Run: sudo reboot${NC}\n"
        fi

        if [[ "$DRY_RUN" == "true" ]]; then
            echo ""
            printf "${DIM}(dry-run mode - no changes were made)${NC}\n"
        fi

        # Show log location
        if [[ -n "$UPDATE_LOG_FILE" ]]; then
            echo ""
            printf "${DIM}Log: %s${NC}\n" "$UPDATE_LOG_FILE"
        fi
    elif [[ $FAIL_COUNT -gt 0 || $BACKOFF_COUNT -gt 0 ]]; then
        # In quiet mode, still report failures -- and distinguish "some tools
        # failed" from "the update failed" so a partial failure is actionable
        # instead of ambient (#357).
        echo ""
        if [[ $SUCCESS_COUNT -gt 0 ]]; then
            printf "${YELLOW}Partial failure: %d updated, %d failed%s${NC}\n" "$SUCCESS_COUNT" "$FAIL_COUNT" "$backoff_summary"
        elif [[ $BACKOFF_COUNT -gt 0 ]]; then
            printf "${RED}Update incomplete: %d error(s)%s, nothing updated${NC}\n" "$FAIL_COUNT" "$backoff_summary"
        else
            printf "${RED}Update failed: %d error(s), nothing updated${NC}\n" "$FAIL_COUNT"
        fi
        if [[ $HELD_COUNT -gt 0 ]]; then
            printf "${YELLOW}Held tools (skipped): %s${NC}\n" "${UPDATE_HELD_TOOLS[*]}"
        fi
        if [[ -n "$UPDATE_LOG_FILE" ]]; then
            printf "${DIM}See: %s${NC}\n" "$UPDATE_LOG_FILE"
        fi
    elif [[ $HELD_COUNT -gt 0 ]]; then
        # Quiet clean run with holds: still name them (#357).
        printf "${YELLOW}Held tools (skipped): %s${NC} -- review with 'acfs holds'\n" "${UPDATE_HELD_TOOLS[*]}"
    fi
}

# Many installers ask GitHub's API for their latest release. Without a login
# GitHub answers 60 requests an hour per IP address, and one full update uses
# more than 20. Asking for the limit itself does not count.
update_explain_github_limit() {
    local jq_bin="" date_bin="" reset=""

    [[ $FAIL_COUNT -gt 0 && "$DRY_RUN" != "true" ]] || return 0
    jq_bin="$(update_system_binary_path jq 2>/dev/null)" || return 0
    date_bin="$(update_system_binary_path date 2>/dev/null)" || return 0
    reset="$(update_curl --max-time 10 https://api.github.com/rate_limit 2>/dev/null \
        | "$jq_bin" -r '.resources.core | select(.remaining == 0) | .reset' 2>/dev/null)" || return 0
    [[ "$reset" =~ ^[0-9]+$ ]] || return 0
    reset="$("$date_bin" -d "@$reset" '+%H:%M %Z' 2>/dev/null)" || return 0

    log_to_file "GitHub API limit used up until $reset"
    printf "\n${YELLOW}GitHub's hourly limit for this server's IP address is used up, which can make tools fail to update.${NC}\n"
    printf "Run acfs-update again after %s.\n" "$reset"
}

# ============================================================
# CLI
# ============================================================

usage() {
    cat << 'EOF'
acfs update - Update all ACFS components

USAGE:
  acfs-update [options]
  acfs update [options]    (if acfs wrapper is installed)

INSTALLATION SCOPE:
  Saved installation choices also control updates. Category flags narrow
  those choices; --force can reinstall selected tools without adding omitted
  modules. To add a module, rerun the installer with --only <module-id>.
  Older installations without saved module choices retain full-update behavior.

CATEGORY OPTIONS (select what to update):
  --apt-only         Only update system packages (apt)
  --agents-only      Only update coding agents (Claude, Codex, Antigravity, omp, Grok)
  --cloud-only       Only update cloud CLIs (Wrangler, Supabase, Vercel, gh, gcloud)
  --shell-only       Only update shell tools (OMZ, P10K, plugins, Atuin, Zoxide,
                     LazyGit, LazyDocker)
  --runtime-only     Only update runtimes (Node/nvm, Bun, Rust, uv, Go)
  --stack-only       Only update Agent Flywheel stack tools
  --stack            Include Agent Flywheel stack tools (enabled by default)

SKIP OPTIONS (exclude categories from update):
  --no-self-update   Skip ACFS self-update
  --no-apt           Skip system package updates and targeted Go/TUI package changes
  --no-agents        Skip coding agent updates
  --no-cloud         Skip cloud CLI updates
  --no-shell         Skip shell tool updates
  --no-runtime       Skip runtime updates (Node/nvm, Bun, Rust, uv, Go)
  --no-stack         Skip Agent Flywheel stack tool updates

BEHAVIOR OPTIONS:
  --check-runtime    Read-only check of the target's deployed updater dependencies
  --repair-runtime   Validate and activate a complete runtime, then stop without
                     updating tools or changing the installation checkpoint
  --bootstrap-self-update
                     Turn a copy of ACFS outside ~/.acfs into a git checkout,
                     replacing its files; copies of the old ones go to backups/.
                     ~/.acfs itself needs no option
  --force            Force reinstallation even if already up to date
  --dry-run          Preview changes without making them
  --yes, -y          Non-interactive mode, skip all prompts
  --quiet, -q        Minimal output, only show errors and summary
  --verbose, -v      Show detailed output including command details
  --abort-on-failure Stop immediately on first failure
  --continue         Continue after failures (default)
  --help, -h         Show this help message

PER-TOOL VERSION HOLDS:
  A hold pins one tool out of updates without pausing everything else.
  Each hold records an owner, reason, and optional expiry; expired holds
  warn and are ignored. Held tools are named in every update summary.

  acfs hold br --reason "0.5.2 regression" --expiry 2026-09-15
  acfs holds           # list holds
  acfs unhold br       # release the hold

POST-INSTALL VERIFICATION & ROLLBACK:
  Before a verified installer replaces a tool binary, the previous binary
  is retained at <binary>.prev. After the install a smoke check runs
  (--version); if it fails, the previous binary is restored and the
  failure is recorded (~/.local/state/acfs/update-rollback.state) so
  nightly runs back off instead of reinstalling the same broken release.
  A deferred retry still makes the run incomplete (exit 1 or 2); its previous
  verification failure is named in the summary, including with --quiet.
  Use --force to retry a backed-off tool immediately.

EXIT CODES:
  0   all updates succeeded (held tools count as deliberate skips)
  1   nothing updated; failures or deferred verification retries remain
  2   some tools updated; failures or deferred verification retries remain

EXAMPLES:
  # Standard update (all selected modules across every category)
  acfs-update

  # Skip Agent Flywheel stack updates (faster)
  acfs-update --no-stack

  # Only update agents
  acfs-update --agents-only

  # Only update runtimes
  acfs-update --runtime-only

  # Only update Agent Flywheel stack tools
  acfs-update --stack-only

  # Update everything except apt (faster)
  acfs-update --no-apt

  # Preview what would be updated
  acfs-update --dry-run

  # Automated CI/cron mode
  acfs-update --yes --quiet

  # Update your tools and leave ACFS itself alone
  acfs-update --no-self-update

  # Recover missing/outdated updater libraries from a current ACFS checkout
  bash scripts/lib/update.sh --repair-runtime --yes

  # Strict mode: stop on first error
  acfs-update --abort-on-failure

WHAT EACH CATEGORY UPDATES:
  self:     ACFS itself - validates the complete runtime at one fetched revision,
            then fast-forwards a clean main checkout and re-executes that runtime
            An install from the website becomes a git checkout the first time;
            ACFS files that differ are replaced, with copies in ~/.acfs/backups
  apt:      System packages via apt update && apt upgrade && apt autoremove
            --force also restores missing base prerequisites and selected zsh
            and CLI packages on installations with a saved module selection
  shell:    Oh-My-Zsh, Powerlevel10k, zsh plugins (git pull)
            Atuin, Zoxide (reinstall from upstream)
  agents:   Claude Code (verified installer: checksums.yaml-pinned latest channel)
            Codex CLI (bun install -g --trust @openai/codex@latest)
            Antigravity CLI (agy update; installs agy-locked and maps gmi to agy)
            oh-my-pi (omp update; verified installer for fresh installs)
            Grok CLI (verified installer re-run; kept in the ACFS bin dir)
  cloud:    Wrangler, Vercel (bun install -g --trust <pkg>@latest)
            Supabase CLI (verified GitHub release tarball + sha256 checksums)
            GitHub CLI (gh extension upgrade --all)
            Google Cloud SDK (gcloud components update)
  runtime:  Node.js (nvm default channel, preserves version pins and global packages)
            Bun (bun upgrade), Rust (rustup update), uv (uv self update)
            Go (targeted apt update/repair; --no-apt keeps verification only)
  stack:    Agent Flywheel stack tools (verified upstream installers)
            Installs missing tools and updates existing ones automatically:
            NTM, Agent Mail, Meta Skill, APR, pt, xf, UBS, BV, BR, CASS, CM,
            CAAM, SLB, RU, DCG, RCH, GIIL, CSCTF, SRPS, TRU, RANO, MDWB, S2P, Brenner Bot,
            FSFS, SBH, CASR, DSR, ASB, PCR, EE, FMD, PI, PFR
            Exception: JFP requires subscription, only updated if already installed

LOGS:
  Update logs are saved to: ~/.acfs/logs/updates/
  Log files are timestamped: YYYY-MM-DD-HHMMSS.log

  Example: tail -f ~/.acfs/logs/updates/$(ls -1t ~/.acfs/logs/updates | head -1)

ENVIRONMENT VARIABLES:
  ACFS_HOME          Base directory for ACFS (default: ~/.acfs)
  ACFS_VERSION       Override version string in logs
  ACFS_UPDATE_RESTART_SERVICES
                     Managed services to restart when the end-of-update drift
                     check finds them running a replaced binary, e.g. "cm" or
                     "cm,cass" (default: unset, report only). For the nightly
                     run only, set it in a drop-in for acfs-nightly-update.service.
  RCH_SKIP_SKILL     Set to 1 to update rch but leave its Claude/Codex agent
                     skill untouched (for a skill another tool manages).
                     Forwarded to the rch installer; versions that predate
                     it ignore it.

TROUBLESHOOTING:
  - If apt is locked: wait for other package operations to finish.
    To see who holds the lock:
      sudo fuser -v /var/lib/dpkg/lock-frontend || true
      sudo systemctl status unattended-upgrades --no-pager || true
    If unattended-upgrades is running, wait for it to complete (recommended),
    or temporarily stop it:
      sudo systemctl stop unattended-upgrades
    (After the update finishes, re-enable it:)
      sudo systemctl start unattended-upgrades

  - If an agent update fails: try running the verified update command:
    acfs update --agents --force
    # Or update individual agent CLIs:
    bun install -g --trust @openai/codex@latest
    agy update

  - If shell tools fail to update: check git remote access:
    git -C ~/.oh-my-zsh remote -v

  - View recent logs:
    ls -lt ~/.acfs/logs/updates/ | head -5
    cat ~/.acfs/logs/updates/LATEST_LOG_FILE

  - Force reinstall a specific tool:
    acfs-update --force --agents-only
EOF
}

# ── process-storm watchdog (#348) ───────────────────────────────────────────
# A host once accumulated ~3,600 concurrent `ast-grep` processes during
# overlapping `acfs update` runs and went into fork exhaustion. It had to be
# rebooted, which destroyed every trace of what was spawning them: no parent
# chain, no argv, no fork rate. ACFS itself never fans `ast-grep` out (it only
# installs it and runs timeout-bounded `--version` probes, one at a
# time), so the mechanism remains unknown — and unknowable without evidence
# captured while the storm is live.
#
# This watchdog samples the process table during an update and, the first time
# any single process name (or the table as a whole) blows past a threshold,
# writes a forensic snapshot to disk: the per-name histogram, the offending
# processes with their parents and full argv, the parent histogram, load, and
# the kernel fork counter. That file survives the reboot.
#
# Everything in the sampling and dumping path uses bash builtins only — no
# fork, no subshell, no external binary. That is not micro-optimisation: the
# failure being diagnosed IS fork exhaustion, and a watchdog that has to fork
# `ps` is exactly the watchdog that cannot report on it.

ACFS_PROCWATCH_PID=""
ACFS_PROCWATCH_ACTIVE_FIFO=""

# Result globals set by update_procwatch_scan().
PROCWATCH_TOTAL=0
PROCWATCH_TOP_COMM=""
PROCWATCH_TOP_COUNT=0
declare -gA PROCWATCH_COUNTS=()

# Online CPUs, read from /proc without forking. Falls back to 1.
update_procwatch_cpu_count() {
    local procroot="${1:-/proc}"
    local line
    local count=0

    if [[ -r "$procroot/cpuinfo" ]]; then
        while IFS= read -r line; do
            if [[ "$line" == processor* ]]; then count=$((count + 1)); fi
        done < "$procroot/cpuinfo"
    fi
    (( count > 0 )) || count=1
    printf '%s' "$count"
}

# PPid of a pid, parsed from /proc/<pid>/stat into the named variable. The comm
# field is parenthesised and may itself contain spaces or ')', so split after
# the LAST ') '. Writes into a variable rather than stdout so callers need no
# command substitution (which forks).
update_procwatch_read_ppid() {
    local _pw_var="$1"
    local _pw_stat="$2"
    local _pw_line="" _pw_rest=""

    read -r _pw_line < "$_pw_stat" 2>/dev/null || return 1
    _pw_rest="${_pw_line##*') '}"
    [[ "$_pw_rest" != "$_pw_line" ]] || return 1
    _pw_rest="${_pw_rest#* }"
    _pw_rest="${_pw_rest%% *}"
    [[ "$_pw_rest" =~ ^[0-9]+$ ]] || return 1
    printf -v "$_pw_var" '%s' "$_pw_rest"
}

# Full argv of a pid into the named variable. /proc/<pid>/cmdline is
# NUL-separated and bash cannot hold NUL in a variable, so read the records
# into an array and rejoin with spaces.
update_procwatch_read_cmdline() {
    local _pw_var="$1"
    local _pw_file="$2"
    local -a _pw_argv=()

    mapfile -d '' -t _pw_argv < "$_pw_file" 2>/dev/null || return 1
    (( ${#_pw_argv[@]} > 0 )) || return 1
    printf -v "$_pw_var" '%s' "${_pw_argv[*]}"
}

# Sample the process table. Sets PROCWATCH_TOTAL / PROCWATCH_TOP_COMM /
# PROCWATCH_TOP_COUNT / PROCWATCH_COUNTS. Returns 1 if /proc is unusable.
update_procwatch_scan() {
    local procroot="${1:-/proc}"
    local min_interesting="${2:-0}"
    local entry comm
    local -a entries=()

    PROCWATCH_COUNTS=()
    PROCWATCH_TOTAL=0
    PROCWATCH_TOP_COMM=""
    PROCWATCH_TOP_COUNT=0

    [[ -d "$procroot" ]] || return 1

    entries=("$procroot"/[0-9]*)
    # An unmatched glob expands to itself; treat that as "no processes".
    if (( ${#entries[@]} == 1 )) && [[ ! -e "${entries[0]}" ]]; then
        entries=()
    fi
    (( ${#entries[@]} > 0 )) || return 1

    # Cheap early-out: no threshold can be crossed while the whole table is
    # smaller than the smallest of them, so skip the per-process reads
    # entirely. This is what keeps the steady-state cost of the watchdog at
    # one directory glob per tick on a healthy host. PROCWATCH_COUNTS and
    # PROCWATCH_TOP_* stay empty in that case, by design.
    if (( min_interesting > 0 && ${#entries[@]} < min_interesting )); then
        PROCWATCH_TOTAL=${#entries[@]}
        return 0
    fi

    for entry in "${entries[@]}"; do
        [[ -r "$entry/comm" ]] || continue
        comm=""
        read -r comm < "$entry/comm" 2>/dev/null || continue
        [[ -n "$comm" ]] || continue
        # comm is at most 15 bytes but is process-controlled; keep it to a
        # character set that is safe as an associative-array subscript.
        comm="${comm//[^[:alnum:]._+:-]/_}"
        PROCWATCH_COUNTS["$comm"]=$(( ${PROCWATCH_COUNTS["$comm"]:-0} + 1 ))
        PROCWATCH_TOTAL=$(( PROCWATCH_TOTAL + 1 ))
    done

    (( PROCWATCH_TOTAL > 0 )) || return 1

    for comm in "${!PROCWATCH_COUNTS[@]}"; do
        if (( PROCWATCH_COUNTS["$comm"] > PROCWATCH_TOP_COUNT )); then
            PROCWATCH_TOP_COUNT=${PROCWATCH_COUNTS["$comm"]}
            PROCWATCH_TOP_COMM="$comm"
        fi
    done

    return 0
}

# Append a forensic snapshot to "$dumpfile". Assumes update_procwatch_scan()
# has just run against the same "$procroot".
update_procwatch_dump() {
    local procroot="$1"
    local dumpfile="$2"
    local reason="$3"
    local max_procs="${4:-256}"

    local comm entry pid ppid cmdline line item key
    local -a ordered=()
    local -A ppid_counts=()
    local shown=0
    local i j

    {
        printf '# ACFS process-storm snapshot\n'
        printf 'time:      %(%Y-%m-%dT%H:%M:%S%z)T\n' -1
        printf 'reason:    %s\n' "$reason"
        printf 'acfs:      update pid=%s\n' "$$"
        printf 'total:     %s processes\n' "$PROCWATCH_TOTAL"
        printf 'top:       %s x %s\n' "${PROCWATCH_TOP_COMM:-<none>}" "$PROCWATCH_TOP_COUNT"

        if [[ -r "$procroot/loadavg" ]] && read -r line < "$procroot/loadavg" 2>/dev/null; then
            printf 'loadavg:   %s\n' "$line"
        fi
        # /proc/stat's "processes" counter is total forks since boot; two
        # snapshots of it give the spawn rate directly.
        if [[ -r "$procroot/stat" ]]; then
            while IFS= read -r line; do
                case "$line" in
                    'processes '*) printf 'forks:     %s (cumulative since boot)\n' "${line#processes }" ;;
                    'procs_running '*) printf 'runnable:  %s\n' "${line#procs_running }" ;;
                    'procs_blocked '*) printf 'blocked:   %s\n' "${line#procs_blocked }" ;;
                esac
            done < "$procroot/stat"
        fi
        if [[ -r "$procroot/sys/kernel/pid_max" ]] && read -r line < "$procroot/sys/kernel/pid_max" 2>/dev/null; then
            printf 'pid_max:   %s\n' "$line"
        fi
        if [[ -r "$procroot/sys/kernel/threads-max" ]] && read -r line < "$procroot/sys/kernel/threads-max" 2>/dev/null; then
            printf 'thr_max:   %s\n' "$line"
        fi

        printf '\n## process-name histogram (descending)\n'
        for comm in "${!PROCWATCH_COUNTS[@]}"; do
            printf -v item '%08d %s' "${PROCWATCH_COUNTS["$comm"]}" "$comm"
            ordered+=("$item")
        done
        # Insertion sort: at most a few hundred distinct names, and it keeps
        # this path free of `sort`.
        for (( i = 1; i < ${#ordered[@]}; i++ )); do
            key="${ordered[i]}"
            j=$(( i - 1 ))
            while (( j >= 0 )) && [[ "${ordered[j]}" < "$key" ]]; do
                ordered[j + 1]="${ordered[j]}"
                j=$(( j - 1 ))
            done
            ordered[j + 1]="$key"
        done
        for item in "${ordered[@]}"; do
            printf '  %6d  %s\n' "10#${item%% *}" "${item#* }"
        done

        if [[ -n "$PROCWATCH_TOP_COMM" ]]; then
            printf '\n## processes named %s (first %s, with parent and argv)\n' \
                "$PROCWATCH_TOP_COMM" "$max_procs"
            for entry in "$procroot"/[0-9]*; do
                [[ -r "$entry/comm" ]] || continue
                comm=""
                read -r comm < "$entry/comm" 2>/dev/null || continue
                comm="${comm//[^[:alnum:]._+:-]/_}"
                [[ "$comm" == "$PROCWATCH_TOP_COMM" ]] || continue
                pid="${entry##*/}"
                ppid="?"
                update_procwatch_read_ppid ppid "$entry/stat" || ppid="?"
                ppid_counts["$ppid"]=$(( ${ppid_counts["$ppid"]:-0} + 1 ))
                if (( shown < max_procs )); then
                    cmdline=""
                    update_procwatch_read_cmdline cmdline "$entry/cmdline" || cmdline=""
                    printf '  pid=%-8s ppid=%-8s %s\n' "$pid" "$ppid" "${cmdline:-<none>}"
                    shown=$(( shown + 1 ))
                fi
            done

            printf '\n## parents of %s (ppid, count, parent comm and argv)\n' "$PROCWATCH_TOP_COMM"
            for ppid in "${!ppid_counts[@]}"; do
                comm=""
                cmdline=""
                if [[ -r "$procroot/$ppid/comm" ]]; then
                    read -r comm < "$procroot/$ppid/comm" 2>/dev/null || comm=""
                    update_procwatch_read_cmdline cmdline "$procroot/$ppid/cmdline" || cmdline=""
                fi
                printf '  ppid=%-8s count=%-6s %s :: %s\n' \
                    "$ppid" "${ppid_counts["$ppid"]}" "${comm:-<gone>}" "${cmdline:-<none>}"
            done
        fi
    } >> "$dumpfile" 2>/dev/null || return 1

    return 0
}

# Sampling loop; runs in the background for the duration of the update. Takes
# every tunable as an argument so it is testable without touching the caller's
# environment.
update_procwatch_loop() {
    local procroot="$1"
    local dumpdir="$2"
    local interval="$3"
    local comm_threshold="$4"
    local total_threshold="$5"
    local max_dumps="$6"
    local tick_fifo="${7:-}"
    local once="${8:-0}"

    local dumps=0
    local reason stamp dumpfile
    local have_fifo=0
    local min_interesting="$comm_threshold"

    if (( total_threshold < min_interesting )); then
        min_interesting="$total_threshold"
    fi

    # Fork-free sleep: block on a FIFO nobody writes to until `read` times out.
    # `sleep` costs a fork per tick, and the whole point is to keep sampling
    # once forking stops. Opened read-write so the open itself cannot block.
    # In braces, so that only this open is quiet and not the warnings below.
    if [[ -n "$tick_fifo" ]] && { exec 8<>"$tick_fifo"; } 2>/dev/null; then
        have_fifo=1
    fi

    while true; do
        if update_procwatch_scan "$procroot" "$min_interesting"; then
            reason=""
            if (( PROCWATCH_TOP_COUNT >= comm_threshold )); then
                reason="process name '$PROCWATCH_TOP_COMM' reached $PROCWATCH_TOP_COUNT (threshold $comm_threshold)"
            elif (( PROCWATCH_TOTAL >= total_threshold )); then
                reason="process table reached $PROCWATCH_TOTAL entries (threshold $total_threshold)"
            fi

            if [[ -n "$reason" ]]; then
                printf -v stamp '%(%Y%m%dT%H%M%S)T' -1
                dumpfile="$dumpdir/storm-$stamp-$$-$dumps.txt"
                if update_procwatch_dump "$procroot" "$dumpfile" "$reason" 256; then
                    printf 'acfs: process-storm watchdog tripped (%s); snapshot: %s\n' \
                        "$reason" "$dumpfile" >&2
                    dumps=$(( dumps + 1 ))
                    if (( dumps >= max_dumps )); then
                        printf 'acfs: process-storm watchdog wrote %s snapshots; stopping.\n' \
                            "$max_dumps" >&2
                        break
                    fi
                fi
            fi
        fi

        if [[ "$once" == "1" ]]; then break; fi

        if (( have_fifo )); then
            read -r -t "$interval" -u 8 _ || true
        else
            sleep "$interval" || break
        fi
    done

    if (( have_fifo )); then { exec 8>&-; } 2>/dev/null || true; fi
    return 0
}

update_procwatch_start() {
    local procroot="${ACFS_PROCWATCH_PROC:-/proc}"
    local cores comm_threshold total_threshold interval max_dumps dumpdir tick_fifo acfs_home

    update_is_read_only_mode && return 0
    [[ "${ACFS_PROCWATCH:-1}" != "0" ]] || return 0
    [[ -n "${BASH_VERSION:-}" ]] || return 0
    # /proc is Linux-only, and there is no fork-free equivalent elsewhere.
    [[ -r "$procroot/loadavg" ]] || return 0
    [[ -z "$ACFS_PROCWATCH_PID" ]] || return 0

    cores="$(update_procwatch_cpu_count "$procroot")"
    interval="${ACFS_PROCWATCH_INTERVAL:-30}"
    max_dumps="${ACFS_PROCWATCH_MAX_DUMPS:-5}"

    # Defaults scale with the box: a legitimate build peaks near one compiler
    # per core, so 32x cores is far above anything normal while still catching
    # a storm (3,646 processes on a 10-core host) long before the table fills.
    comm_threshold="${ACFS_PROCWATCH_THRESHOLD:-}"
    if [[ -z "$comm_threshold" ]]; then
        comm_threshold=$(( cores * 32 ))
        (( comm_threshold >= 256 )) || comm_threshold=256
    fi
    total_threshold="${ACFS_PROCWATCH_TOTAL_THRESHOLD:-}"
    if [[ -z "$total_threshold" ]]; then
        total_threshold=$(( cores * 200 ))
        (( total_threshold >= 2000 )) || total_threshold=2000
    fi

    case "${interval}${comm_threshold}${total_threshold}${max_dumps}" in
        '' | *[!0-9]*) return 0 ;;
    esac
    (( interval > 0 && comm_threshold > 0 && total_threshold > 0 && max_dumps > 0 )) || return 0

    acfs_home="$(update_runtime_acfs_home)" || return 0
    dumpdir="${ACFS_PROCWATCH_DIR:-$acfs_home/diagnostics/procwatch}"
    mkdir -p "$dumpdir" 2>/dev/null || return 0
    [[ -w "$dumpdir" ]] || return 0

    # One FIFO per watcher, created up front while forking still works.
    tick_fifo="$dumpdir/.tick.$$"
    rm -f "$tick_fifo" 2>/dev/null || true
    mkfifo -m 0600 "$tick_fifo" 2>/dev/null || tick_fifo=""

    # Explicit subshell so fd 9 — the exclusive per-UID update lock (#347) —
    # can be closed in the child. If the parent were ever SIGKILLed, a watchdog
    # still holding that descriptor would keep the lock alive and make every
    # later `acfs update` skip. The child also drops the parent's EXIT trap so
    # it never runs the stop handler against itself.
    (
        trap - EXIT
        { exec 9>&-; } 2>/dev/null || true
        update_procwatch_loop "$procroot" "$dumpdir" "$interval" \
            "$comm_threshold" "$total_threshold" "$max_dumps" "$tick_fifo"
    ) &
    ACFS_PROCWATCH_PID="$!"
    ACFS_PROCWATCH_ACTIVE_FIFO="$tick_fifo"
    if declare -F log_to_file >/dev/null 2>&1; then
        log_to_file "process-storm watchdog started (pid $ACFS_PROCWATCH_PID, interval ${interval}s, name threshold $comm_threshold, table threshold $total_threshold, snapshots -> $dumpdir)"
    fi
    return 0
}

update_procwatch_stop() {
    local pid="$ACFS_PROCWATCH_PID"
    local fifo="$ACFS_PROCWATCH_ACTIVE_FIFO"

    ACFS_PROCWATCH_PID=""
    ACFS_PROCWATCH_ACTIVE_FIFO=""
    if [[ -n "$pid" ]]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    if [[ -n "$fifo" ]]; then rm -f "$fifo" 2>/dev/null || true; fi
    return 0
}


# ============================================================
# Temp directory
# ============================================================

# systemd 256+ mounts /tmp and /dev/shm with usrquota. Once one user's quota
# is spent, every write by that user there fails (EDQUOT) while df still shows
# free space and mktemp still succeeds. The nightly unit runs with no TMPDIR,
# so one over-quota /tmp failed 46 tools in a single run (fmd, 2026-10-13).
# The probe writes ACFS_TMPDIR_PROBE_BYTES (default 16 MiB, about one large
# download) so a nearly spent quota is caught too, not only a spent one.
update_tmpdir_accepts_writes() {
    local dir="${1:-}" probe="" head_bin="" ok=1

    [[ "$dir" == /* && -d "$dir" && -w "$dir" ]] || return 1
    head_bin="$(update_system_binary_path head 2>/dev/null)" || return 1
    probe="$(mktemp "$dir/acfs-tmpprobe.XXXXXX" 2>/dev/null)" || return 1
    if "$head_bin" -c "${ACFS_TMPDIR_PROBE_BYTES:-16777216}" /dev/zero 2>/dev/null >"$probe"; then
        ok=0
    fi
    rm -f -- "$probe" 2>/dev/null || true
    return "$ok"
}

# Keep TMPDIR when it takes a test write; otherwise move this run (and the
# installers it starts, which inherit TMPDIR) to the first fallback that does.
update_ensure_writable_tmpdir() {
    local current="${TMPDIR:-/tmp}" candidate=""
    local home_tmp="${HOME:-}/.cache/acfs/tmp"
    local -a candidates=()

    UPDATE_TMPDIR_SWITCH_NOTE=""
    update_is_read_only_mode && return 0
    update_tmpdir_accepts_writes "$current" && return 0

    [[ -n "${ACFS_UPDATE_TMPDIR:-}" ]] && candidates+=("${ACFS_UPDATE_TMPDIR%/}")
    candidates+=("/data/tmp" "/var/tmp")
    # Only a HOME we own: root updating another user must not leave a
    # root-owned directory in that user's home.
    if [[ -n "${HOME:-}" && -O "$HOME" ]] && (umask 077; mkdir -p "$home_tmp") 2>/dev/null; then
        candidates+=("$home_tmp")
    fi

    for candidate in "${candidates[@]}"; do
        [[ "$candidate" != "${current%/}" ]] || continue
        if update_tmpdir_accepts_writes "$candidate"; then
            UPDATE_TMPDIR_SWITCH_NOTE="TMPDIR $current refuses writes (full or over quota); using $candidate for this run"
            echo "acfs update: $UPDATE_TMPDIR_SWITCH_NOTE" >&2
            TMPDIR="$candidate"
            export TMPDIR
            return 0
        fi
    done

    echo "acfs update: warning: TMPDIR $current refuses writes and no fallback took a test write; downloads will likely fail" >&2
    return 0
}

# #483: on hosts whose load never drops below nproc, #448 advises running
# `acfs update --yes` (which has no load gate) instead of the nightly wrapper,
# and some run it straight from the nightly unit. Record such a run in the
# wrapper's execution record so doctor and status see it. Only a full (default
# category selection), non-interactive, non-dry run counts, including failures
# that abort before the normal summary;
# self-update may be on or off, as in the nightly. The reader/writer lives in
# nightly_update.sh, sourced only from a copy carrying the health API marker
# because older wrappers ran the whole update when sourced. Best effort: this
# never changes the update's exit status.
update_record_nightly_outcome() {
    local rc="${1:-}" helper="$SCRIPT_DIR/nightly_update.sh"
    local acfs_home="" state_file="" first_line="" marker=""
    local record_rc=0

    [[ "$YES_MODE" == "true" ]] || return 0
    update_is_read_only_mode && return 0
    [[ "$UPDATE_APT" == "true" && "$UPDATE_AGENTS" == "true" && "$UPDATE_CLOUD" == "true" &&
       "$UPDATE_RUNTIME" == "true" && "$UPDATE_STACK" == "true" && "$UPDATE_SHELL" == "true" ]] || return 0
    acfs_home="$(update_runtime_acfs_home)" || return 0
    state_file="$acfs_home/nightly-update.state"
    [[ -f "$state_file" && ! -L "$state_file" ]] || return 0
    [[ -f "$helper" && -r "$helper" && ! -L "$helper" ]] || return 0
    { IFS= read -r first_line; IFS= read -r marker; } < "$helper" || return 0
    [[ "$first_line" == '#!'* && "$marker" == '# ACFS_NIGHTLY_HEALTH_API=1' ]] || return 0
    (
        # shellcheck source=scripts/lib/nightly_update.sh
        source "$helper" </dev/null >/dev/null 2>&1 || exit 1
        declare -F acfs_nightly_record_direct_update >/dev/null || exit 1
        acfs_nightly_record_direct_update "$state_file" "$rc"
    ) || record_rc=$?
    case "$record_rc" in
        0) log_to_file "Recorded this update (exit $rc) in the nightly execution record" ;;
        2) log_to_file "The nightly wrapper is running and records this update's outcome" ;;
        *) log_to_file "Did not record this update in the nightly execution record" ;;
    esac
    return 0
}

update_finalize() {
    local update_rc="$1"

    # Capture the updater's status before cleanup. Neither a failed watchdog
    # stop nor unavailable health storage may change the command's result.
    trap - EXIT HUP INT TERM
    update_procwatch_stop || true
    update_record_nightly_outcome "$update_rc" || true
    _acfs_update_release_lock
    exit "$update_rc"
}

main() {
    # Ensure PATH includes user tool directories
    ensure_path

    # Save original arguments before parsing (for re-exec after self-update)
    local -a ACFS_UPDATE_ARGS=("$@")

    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            --apt-only)
                UPDATE_APT=true
                UPDATE_AGENTS=false
                UPDATE_CLOUD=false
                UPDATE_RUNTIME=false
                UPDATE_STACK=false
                UPDATE_SHELL=false
                shift
                ;;
            --agents-only)
                UPDATE_APT=false
                UPDATE_AGENTS=true
                UPDATE_CLOUD=false
                UPDATE_RUNTIME=false
                UPDATE_STACK=false
                UPDATE_SHELL=false
                shift
                ;;
            --cloud-only)
                UPDATE_APT=false
                UPDATE_AGENTS=false
                UPDATE_CLOUD=true
                UPDATE_RUNTIME=false
                UPDATE_STACK=false
                UPDATE_SHELL=false
                shift
                ;;
            --shell-only)
                UPDATE_APT=false
                UPDATE_AGENTS=false
                UPDATE_CLOUD=false
                UPDATE_RUNTIME=false
                UPDATE_STACK=false
                UPDATE_SHELL=true
                shift
                ;;
            --runtime-only)
                UPDATE_APT=false
                UPDATE_AGENTS=false
                UPDATE_CLOUD=false
                UPDATE_RUNTIME=true
                UPDATE_STACK=false
                UPDATE_SHELL=false
                shift
                ;;
            --stack-only)
                UPDATE_APT=false
                UPDATE_AGENTS=false
                UPDATE_CLOUD=false
                UPDATE_RUNTIME=false
                UPDATE_STACK=true
                UPDATE_SHELL=false
                shift
                ;;
            --stack)
                UPDATE_STACK=true
                shift
                ;;
            --no-apt)
                UPDATE_APT=false
                UPDATE_GO_PACKAGES=false
                UPDATE_TUI_PACKAGES=false
                shift
                ;;
            --no-agents)
                UPDATE_AGENTS=false
                shift
                ;;
            --no-cloud)
                UPDATE_CLOUD=false
                shift
                ;;
            --no-shell)
                UPDATE_SHELL=false
                shift
                ;;
            --no-runtime)
                UPDATE_RUNTIME=false
                shift
                ;;
            --no-stack)
                UPDATE_STACK=false
                shift
                ;;
            --no-self-update)
                UPDATE_SELF=false
                shift
                ;;
            --bootstrap-self-update)
                BOOTSTRAP_SELF_UPDATE=true
                shift
                ;;
            --repair-runtime)
                REPAIR_RUNTIME=true
                shift
                ;;
            --check-runtime)
                CHECK_RUNTIME=true
                shift
                ;;
            --force)
                FORCE_MODE=true
                shift
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --verbose|-v)
                VERBOSE=true
                shift
                ;;
            --quiet|-q)
                QUIET=true
                shift
                ;;
            --yes|-y)
                YES_MODE=true
                shift
                ;;
            --abort-on-failure)
                ABORT_ON_FAILURE=true
                shift
                ;;
            --continue)
                ABORT_ON_FAILURE=false
                shift
                ;;
            --help|-h)
                usage
                exit 0
                ;;
            *)
                echo "Unknown option: $1" >&2
                echo "Try: acfs update --help" >&2
                exit 1
                ;;
        esac
    done

    if [[ "$REPAIR_RUNTIME" == true && "$CHECK_RUNTIME" == true ]]; then
        echo "--repair-runtime and --check-runtime are mutually exclusive" >&2
        return 1
    fi

    # No reader, checkpoint migration, log initialization or optional tool may
    # run until the updater has a complete runtime. Diagnostics are read-only;
    # explicit repair stops immediately after publishing the verified runtime.
    update_bootstrap_admit "${ACFS_UPDATE_ARGS[@]}" || return $?
    if [[ "$REPAIR_RUNTIME" == true || "$CHECK_RUNTIME" == true ]]; then
        return 0
    fi

    # Guard against running as root (unless ACFS is actually installed in /root)
    # This check is placed after argument parsing so --yes works correctly
    if [[ $EUID -eq 0 ]] && [[ "${HOME}" != "/root" ]]; then
        echo -e "${YELLOW}Warning: Running as root but HOME is $HOME.${NC}"
        echo "ACFS update should typically be run as the target user (e.g. ubuntu)."
        if [[ "$YES_MODE" != "true" ]]; then
            echo -n "Continue anyway? [y/N] "
            read -r response < /dev/tty || true
            if [[ ! "$response" =~ ^[Yy] ]]; then
                exit 1
            fi
        fi
    fi

    # Own finalization before self-update or any installer can fail. Successful
    # exec does not run EXIT; the replacement updater installs its own handler.
    trap 'update_finalize "$?"' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM

    # The saved target scope must be readable before self-update can publish
    # commands/configuration or any component updater can install a tool.
    # Explicit category flags narrow that scope; --force does not broaden it.
    update_load_module_selection || return 1

    # Every download below goes through TMPDIR, self-update included.
    update_ensure_writable_tmpdir

    # Self-update ACFS before touching any other components.
    # This runs BEFORE init_logging so we get the latest update logic ASAP.
    # Pass original args so re-exec (if update.sh changed) uses the same arguments.
    update_acfs_self "${ACFS_UPDATE_ARGS[@]}"

    # Initialize logging
    init_logging
    [[ -z "$UPDATE_TMPDIR_SWITCH_NOTE" ]] || log_to_file "$UPDATE_TMPDIR_SWITCH_NOTE"

    # Process-storm watchdog (#348): capture the evidence a fork-exhaustion
    # event destroys. Read-only; writes only when a threshold trips.
    update_procwatch_start

    # Header
    if [[ "$QUIET" != "true" ]]; then
        echo ""
        echo -e "${BOLD}ACFS Update $ACFS_VERSION_DISPLAY${NC}"
        echo -e "User: $(update_current_user 2>/dev/null || true)"
        echo -e "Date: $(date '+%Y-%m-%d %H:%M')"

        if [[ "$DRY_RUN" == "true" ]]; then
            echo -e "${YELLOW}Mode: dry-run${NC}"
        fi
    fi

    # Set non-interactive mode if --yes was passed
    if [[ "$YES_MODE" == "true" ]]; then
        export ACFS_INTERACTIVE=false
    fi

    # Ensure jq is available (issue #180): on minimal Ubuntu installs jq may
    # not be present, but later update steps (DCG cleanup, state management)
    # depend on it. Keep dry-run truly read-only by skipping the install there.
    update_ensure_jq_available

    # Clean up legacy artifacts from previous versions
    cleanup_legacy_br_alias
    cleanup_legacy_bv_alias
    cleanup_unmanaged_atuin_init

    # Run updates
    update_apt
    update_apt_modules
    update_nvm
    update_bun
    update_agents
    update_cloud
    update_rust
    update_cargo_tools
    update_uv
    update_go
    update_shell
    update_stack
    cleanup_legacy_git_safety_guard
    update_root_agents_md

    # Report managed services still running a replaced binary (#381)
    update_report_service_binary_drift

    # Summary
    print_summary
    update_explain_github_limit

    # Exit code (issue #357): distinguish a partial failure (some tools
    # updated, some failed or remain in verification backoff) from a total
    # failure so callers and the nightly log can tell "60 succeeded, 2 failed"
    # from "the update failed".
    #   0 = everything succeeded (held tools count as deliberate skips)
    #   1 = failures or deferred verification retries; nothing updated
    #   2 = failures or deferred verification retries; some tools updated
    local update_rc=0
    if [[ $FAIL_COUNT -gt 0 || $BACKOFF_COUNT -gt 0 ]]; then
        update_rc=1
        if [[ $SUCCESS_COUNT -gt 0 ]]; then
            update_rc=2
        fi
    fi
    exit "$update_rc"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
