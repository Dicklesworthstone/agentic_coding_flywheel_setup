#!/usr/bin/env bash
# ACFS_SCOPED_VERIFICATION_FILTER=1
# ============================================================
# ACFS State Management Library
#
# Provides phase-granular progress persistence with stable phase IDs.
# Implements state.json v3 schema for robust resume capability.
#
# Schema Version History:
#   v1: Used numeric phase array [1, 2, 3, ...] (legacy, install.sh inline)
#   v2: Uses stable phase IDs ["user_setup", "filesystem", ...]
#   v3: Adds ubuntu_upgrade section for multi-reboot upgrade tracking
#
# Related beads:
#   - agentic_coding_flywheel_setup-5zt: Design state.json v2 schema
#   - agentic_coding_flywheel_setup-uxc: Implement init_state() and save_state()
#   - agentic_coding_flywheel_setup-aa1: Implement atomic state file writes
# ============================================================

# The terminal writer and read-only commands interpret the same proof. Emit
# the filter before initializing state so inspection cannot run progress hooks.
state_scoped_verification_filter() {
    /bin/cat <<'ACFS_SCOPED_VERIFICATION_JQ'
        def valid_scope:
            def ids: type == "array" and length == (unique | length) and
                all(.[]; type == "string" and test("\\A[a-z][a-z0-9_-]*(\\.[a-z][a-z0-9_-]*)+\\z"));
            .module_selection | type == "object" and .schema_version == 1 and
            (.selected_modules | ids and length > 0) and
            ((has("requested_modules") | not) or (.requested_modules | ids)) and
            (((.requested_modules // []) - .selected_modules) | length == 0);
        def clean_steps:
            if .phase_steps == null then true
            else .phase_steps | type == "object" and all(.[]; type == "object" and
                all(.[]; type == "object" and
                    ((.required == null or (.required | type == "boolean")) and
                     (.required == false or .status == "success" or .status == "verified"))))
            end;
        def scoped_policy:
            {attempt:.scoped_install_attempt, mode, target_user, target_home,
             selected_modules:(.module_selection.selected_modules | sort),
             requested_modules:((.module_selection.requested_modules // []) | sort),
             phase_attempts:(.phase_attempts // {}), pinned_ref, pinned_ref_ledger_sha256, source_ledger_sha256};
        def scoped_complete:
            .scoped_install_verified == true and valid_scope and
            (.scoped_verified_policy == scoped_policy) and
            (.scoped_install_attempt | type == "string" and
                test("\\A[0-9a-f]{64}:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\z")) and
            (.mode == "safe" or .mode == "vibe") and
            (.target_user | type == "string" and length > 0 and (test("[[:cntrl:]]") | not)) and
            (.target_home | type == "string" and startswith("/") and . != "/" and (test("[[:cntrl:]]") | not)) and
            (.completed_phases | type == "array" and all(.[]; type == "string" and length > 0)) and
            (.interrupted == null or .interrupted == false) and
            (.partial_phases | . == null or ((type == "array" or type == "object") and length == 0)) and
            (has("pending_smoke_modules") | not) and clean_steps and
            all([.failed_phase,.failed_step,.failed_error,.current_phase,.current_step][]; . == null or . == "");
ACFS_SCOPED_VERIFICATION_JQ
}

if [[ "${BASH_SOURCE[0]}" == "$0" && "${1:-}" == --print-scoped-verification-filter ]]; then
    state_scoped_verification_filter
    exit $?
fi

# Only a locally initialized library may skip loading. An exported marker in a
# fresh shell does not carry the functions or ownership of an open lock.
if [[ -n "${_ACFS_STATE_SH_LOADED:-}" ]] &&
    [[ "$(declare -p _ACFS_STATE_SH_LOADED 2>/dev/null)" == "declare -- "* ]] &&
    declare -F _state_acquire_lock >/dev/null; then
    return 0
fi
_ACFS_STATE_SH_LOADED=1

# Lock ownership is established here and by successful acquisition, never by
# caller-supplied environment values. Do not close any caller descriptor here.
unset ACFS_LOCK_FD
_ACFS_STATE_LOCKED=false
_ACFS_STATE_LOCK_DEPTH=0
_ACFS_STATE_LOCK_FILE=""
_ACFS_STATE_LOCK_OWNER_PID=""
_ACFS_STATE_OWNER_KEY=""
_ACFS_STATE_OWNER_HOME=""
_ACFS_STATE_OWNER_GROUP=""
# Installer identity is bound only after the orchestrator verifies its source
# ledger. An exported digest or a remote branch name is not evidence about the
# actual scripts being installed (particularly for local/offline archives).
_ACFS_STATE_SOURCE_LEDGER_SHA256=""
_ACFS_STATE_REPAIR_PIN=""
_ACFS_STATE_REPAIR_CANDIDATE=""
_ACFS_STATE_SCOPED_ATTEMPT=""
_ACFS_STATE_SAVED_REPAIR_BINDING=""
_ACFS_STATE_REINSTALL_REPAIR_BINDING=""
_ACFS_STATE_REINSTALL_SELECTION_MODE=""
_ACFS_STATE_REINSTALL_SELECTION_FILE=""
declare -ga _ACFS_STATE_REINSTALL_MODULES=()
declare -ga _ACFS_STATE_REINSTALL_REQUESTED_MODULES=()
_ACFS_PENDING_REINSTALL_FILE=""
ACFS_STATE_SELECTION_MODE=invalid
ACFS_STATE_INSTALL_MODE=""
ACFS_STATE_REPAIR_REF=""
declare -ga ACFS_STATE_SELECTED_MODULES=()
declare -ga ACFS_STATE_REQUESTED_MODULES=()
export -n _ACFS_STATE_SH_LOADED _ACFS_STATE_LOCKED _ACFS_STATE_LOCK_DEPTH \
    _ACFS_STATE_LOCK_FILE _ACFS_STATE_LOCK_OWNER_PID _ACFS_STATE_OWNER_KEY _ACFS_STATE_OWNER_HOME _ACFS_STATE_OWNER_GROUP \
    _ACFS_STATE_SOURCE_LEDGER_SHA256 _ACFS_STATE_REPAIR_PIN \
    _ACFS_STATE_SCOPED_ATTEMPT _ACFS_STATE_REPAIR_CANDIDATE _ACFS_STATE_SAVED_REPAIR_BINDING _ACFS_STATE_REINSTALL_REPAIR_BINDING \
    _ACFS_STATE_REINSTALL_SELECTION_MODE _ACFS_STATE_REINSTALL_SELECTION_FILE _ACFS_PENDING_REINSTALL_FILE \
    ACFS_STATE_SELECTION_MODE ACFS_STATE_INSTALL_MODE ACFS_STATE_REPAIR_REF

_ACFS_STATE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ "${1:-}" != --selection-only ]] && ! type -t local_progress_record_installer_phase >/dev/null 2>&1 && [[ -f "$_ACFS_STATE_SCRIPT_DIR/progress.sh" ]]; then
    # shellcheck source=progress.sh
    source "$_ACFS_STATE_SCRIPT_DIR/progress.sh" 2>/dev/null || true
fi

# ============================================================
# Render exactly the same login binding during setup and maintenance.
# A new login has no installer environment. Keep the default relocatable,
# and quote a custom installation root as inert data even in interactive zsh.
acfs_zsh_loader_source_line() {
    local root="$1" home="$2" guard="${3:-}"
    [[ "$root" == /* && "$root" != / && "$root" != *[[:cntrl:]]* ]] || return 1
    if [[ "$root" == "$home/.acfs" ]]; then
        # shellcheck disable=SC2016
        [[ "$guard" != guarded ]] || printf '%s' '[[ -f "$HOME/.acfs/zsh/acfs.zshrc" ]] && '
        # shellcheck disable=SC2016  # Expanded by the login shell.
        printf '%s\n' 'source "$HOME/.acfs/zsh/acfs.zshrc"'
    else
        local quoted
        quoted=$(printf '%s' "$root" | sed "s/'/'\\\\''/g") || return 1
        printf "export ACFS_HOME='%s' && " "$quoted"
        # shellcheck disable=SC2016
        [[ "$guard" != guarded ]] || printf '%s' '[[ -f "$ACFS_HOME/zsh/acfs.zshrc" ]] && '
        # shellcheck disable=SC2016
        printf '%s\n' 'source "$ACFS_HOME/zsh/acfs.zshrc"'
    fi
}

# Never treat another installation's loader (or a comment) as a match.
acfs_zsh_custom_loader_active() {
    local file="$1" root="$2" home="$3" plain guarded
    [[ -f "$file" ]] || return 1
    plain="$(acfs_zsh_loader_source_line "$root" "$home")" || return 1
    guarded="$(acfs_zsh_loader_source_line "$root" "$home" guarded)" || return 1
    grep -Fxq -e "$plain" -e "$guarded" -- "$file"
}

# ============================================================
# Color Constants - respect NO_COLOR standard (https://no-color.org/)
# Related: bd-39ye
# ============================================================
if [[ -z "${NO_COLOR:-}" ]] && [[ -t 2 ]]; then
    _STATE_BLUE='\033[0;34m'
    _STATE_GREEN='\033[0;32m'
    _STATE_YELLOW='\033[0;33m'
    _STATE_RED='\033[0;31m'
    _STATE_GRAY='\033[0;90m'
    _STATE_NC='\033[0m'
else
    _STATE_BLUE=''
    _STATE_GREEN=''
    _STATE_YELLOW=''
    _STATE_RED=''
    _STATE_GRAY=''
    _STATE_NC=''
fi

# ============================================================
# State File Schema v3 Documentation
# ============================================================
#
# {
#   "schema_version": 3,                      # Schema version for compatibility
#   "version": "0.1.0",                       # ACFS version that created this state
#   "source_ledger_sha256": "...",            # Source last deployed by successful finalization
#   "pinned_ref": "...",                      # Optional canonical revision for Doctor repair commands
#   "pinned_ref_ledger_sha256": "...",        # Verified runtime ledger for that revision
#   "module_selection": {                    # Optional; absent means legacy full-install behavior
#     "schema_version": 1,
#     "selected_modules": ["base.system", ...], # Cumulative intent, including failed selected installs
#     "requested_modules": ["agents.grok", ...] # Optional; explicitly required roots, including optional tools
#   },
#   "mode": "vibe",                           # Installation mode (vibe|safe)
#   "started_at": "2025-01-15T10:30:00Z",     # When installation started
#   "last_updated": "2025-01-15T10:42:00Z",   # Last state update timestamp
#   "completed_phases": ["user_setup", ...],  # Phases that completed successfully
#   "partial_phases": ["cli_tools", ...],    # Started phases still needing recovery
#   "phase_attempts": {"cli_tools": 2},       # Incremented for each phase retry
#   "phase_steps": {                          # Latest result for each named step
#     "cli_tools": {
#       "Installing packages": {
#         "status": "failed", "required": true, "attempt": 2,
#         "error": "sudo failed", "updated_at": "2025-01-15T10:42:00Z"
#       }
#     }
#   },
#   "current_phase": "cli_tools",             # Phase currently in progress (null if idle)
#   "current_step": "Installing ripgrep",     # Step within current phase (null if idle)
#   "failed_phase": null,                     # Phase where failure occurred (null if no failure)
#   "failed_step": null,                      # Step where failure occurred (null if no failure)
#   "failed_error": null,                     # Error message from failure (null if no failure)
#   "skipped_tools": ["utils.csctf"],         # Optional modules whose install failed; acfs.nightly if left out with --skip
#   "skipped_phases": ["postgres", "vault"],  # Phases user chose to skip
#   "phase_durations": {                      # Timing data (seconds per phase)
#     "user_setup": 12,
#     "apt_packages": 45
#   },
#   "target_user": "ubuntu",                  # User ACFS is installing for
#   "skip_postgres": false,                   # CLI flag values for reference
#   "skip_vault": false,
#   "skip_cloud": false
#   "ubuntu_upgrade": {                       # Present only while upgrading Ubuntu
#     "enabled": true,
#     "original_version": "24.04",
#     "target_version": "26.04",
#     "current_stage": "upgrading"
#   }
# }
#
# Design Decision: Track Phase IDs, Not Numbers
# ---------------------------------------------
# Problem: If we store completed_phases: [1, 2, 3, 4, 5] and later ACFS
# reorders phases or adds a new phase 3, the resume logic would skip
# the wrong phases.
#
# Solution: Use stable string identifiers that never change meaning.
# If we rename a phase, we update the ID mapping, not the stored data.
#
# ============================================================

# ============================================================
# Phase ID Constants
# ============================================================
# These IDs are stable identifiers that should never change meaning.
# Order may change, but the ID always refers to the same logical phase.
#
# Mapping from current install.sh phase numbers to stable IDs:
#   Phase 1: User normalization    → user_setup
#   Phase 2: Filesystem setup      → filesystem
#   Phase 3: Shell setup           → shell_setup
#   Phase 4: CLI tools             → cli_tools
#   Phase 5: Language runtimes     → languages
#   Phase 6: Coding agents         → agents
#   Phase 7: Cloud & database      → cloud_db
#   Phase 8: Agent Flywheel        → stack
#   Phase 9: Final wiring          → finalize

# Canonical ordered list of phase IDs (defines execution order)
readonly ACFS_PHASE_IDS=(
    "user_setup"
    "filesystem"
    "shell_setup"
    "cli_tools"
    "languages"
    "agents"
    "cloud_db"
    "stack"
    "finalize"
)

# Human-readable phase names for display
# Note: Must use -g for global scope when sourced from inside a function
declare -gA ACFS_PHASE_NAMES=(
    # Display-only: base dependencies run after confirmation and state_init,
    # so a failure there is recorded as failed_phase=base_deps. It is not a
    # checkpointed phase (not in ACFS_PHASE_IDS) and reruns on every resume.
    [base_deps]="Base Dependencies"
    [user_setup]="User Normalization"
    [filesystem]="Filesystem Setup"
    [shell_setup]="Shell Setup"
    [cli_tools]="CLI Tools"
    [languages]="Language Runtimes"
    [agents]="Coding Agents"
    [cloud_db]="Cloud & Database Tools"
    [stack]="Agent Flywheel Stack"
    [finalize]="Final Wiring"
)

# Current schema version
# v2: Stable phase IDs (original)
# v3: Added ubuntu_upgrade section for multi-reboot upgrade tracking
readonly ACFS_STATE_SCHEMA_VERSION=3

# ============================================================
# State File Location
# ============================================================
# ACFS_STATE_FILE should be set by the caller (typically install.sh)
# Default location: ~/.acfs/state.json

state_sanitize_abs_nonroot_path() {
    local path_value="${1:-}"

    [[ -n "$path_value" ]] || return 1
    path_value="${path_value%/}"
    [[ -n "$path_value" ]] || return 1
    [[ "$path_value" == /* ]] || return 1
    [[ "$path_value" != "/" ]] || return 1
    printf '%s\n' "$path_value"
}

state_is_valid_username() {
    local username="${1:-}"
    [[ "$username" =~ ^[a-z_][a-z0-9._-]*$ ]]
}

state_system_binary_path() {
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

state_resolve_current_user() {
    local current_user=""
    local id_bin=""
    local whoami_bin=""

    id_bin="$(state_system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]]; then
        current_user="$("$id_bin" -un 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]]; then
        whoami_bin="$(state_system_binary_path whoami 2>/dev/null || true)"
        if [[ -n "$whoami_bin" ]]; then
            current_user="$("$whoami_bin" 2>/dev/null || true)"
        fi
    fi

    [[ -n "$current_user" ]] || return 1
    printf '%s\n' "$current_user"
}

state_getent_passwd_entry() {
  local user="${1-}"
  local getent_bin=""
  local passwd_entry=""
  local passwd_line=""
  local printed_any=false

  getent_bin="$(state_system_binary_path getent 2>/dev/null || true)"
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

state_passwd_home_from_entry() {
  local passwd_entry="${1:-}"
  local passwd_home=""

  [[ -n "$passwd_entry" ]] || return 1
  IFS=: read -r _ _ _ _ _ passwd_home _ <<< "$passwd_entry"
  passwd_home="$(state_sanitize_abs_nonroot_path "$passwd_home" 2>/dev/null || true)"
  [[ -n "$passwd_home" ]] || return 1
  printf '%s\n' "$passwd_home"
}

state_resolve_current_home() {
    local current_user=""
    local home_candidate=""
    local passwd_entry=""
    local passwd_home=""

    home_candidate="$(state_sanitize_abs_nonroot_path "${HOME:-}" 2>/dev/null || true)"
    current_user="$(state_resolve_current_user 2>/dev/null || true)"
    if [[ "$current_user" == "root" ]]; then
        printf '/root\n'
        return 0
    fi

    if [[ -n "$current_user" ]]; then
        passwd_entry="$(state_getent_passwd_entry "$current_user" 2>/dev/null || true)"
        if [[ -n "$passwd_entry" ]]; then
            passwd_home="$(state_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
            if [[ -n "$passwd_home" ]]; then
                printf '%s\n' "$passwd_home"
                return 0
            fi
        fi
    fi

    [[ -n "$home_candidate" ]] || return 1
    printf '%s\n' "$home_candidate"
}

state_resolve_target_home() {
    local current_user=""
    local explicit_home=""
    local resolved_home=""
    local target_user="${TARGET_USER:-}"

    explicit_home="$(state_sanitize_abs_nonroot_path "${TARGET_HOME:-}" 2>/dev/null || true)"

    if [[ -z "$target_user" ]]; then
        if [[ -n "$explicit_home" ]]; then
            printf '%s\n' "$explicit_home"
            return 0
        fi

        resolved_home="$(state_resolve_current_home 2>/dev/null || true)"
        if [[ -n "$resolved_home" ]]; then
            printf '%s\n' "$resolved_home"
        else
            printf '/root\n'
        fi
        return 0
    fi

    state_is_valid_username "$target_user" || return 1

    if [[ "$target_user" == "root" ]]; then
        printf '/root\n'
        return 0
    fi

    local passwd_entry=""
    passwd_entry="$(state_getent_passwd_entry "$target_user" 2>/dev/null || true)"
    if [[ -n "$passwd_entry" ]]; then
        resolved_home="$(state_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
        if [[ -n "$resolved_home" ]]; then
            printf '%s\n' "$resolved_home"
            return 0
        fi
    fi

    if [[ $EUID -eq 0 ]]; then
        local id_bin=""
        id_bin="$(state_system_binary_path id 2>/dev/null || true)"
        if [[ -n "$id_bin" ]] && ! "$id_bin" "$target_user" >/dev/null 2>&1; then
            if [[ -n "$explicit_home" ]]; then
                printf '%s\n' "$explicit_home"
                return 0
            fi
            printf '/home/%s\n' "$target_user"
            return 0
        fi
    fi

    current_user="$(state_resolve_current_user 2>/dev/null || true)"
    if [[ -z "$current_user" ]] || [[ "$current_user" != "$target_user" ]]; then
        return 1
    fi

    if [[ -n "$explicit_home" ]]; then
        printf '%s\n' "$explicit_home"
        return 0
    fi

    resolved_home="$(state_resolve_current_home 2>/dev/null || true)"
    if [[ -z "$resolved_home" ]]; then
        return 1
    fi
    printf '%s\n' "$resolved_home"
}

# Resolve existing policy for a launch. The installer's state_get_file chooses
# a write destination and cannot determine whether a system-only policy exists.
state_get_launch_file() {
    local target_home="${1%/}" explicit="${2:-}"
    local canonical="$target_home/.acfs/state.json" runtime="${ACFS_HOME:-$target_home/.acfs}"
    local path ancestor
    runtime="${runtime%/}/state.json"
    for path in "$explicit" "$canonical" "$runtime" "${ACFS_SYSTEM_STATE_FILE:-/var/lib/acfs/state.json}"; do
        [[ -n "$path" ]] || continue
        [[ "$path" == /* && "$path" != / && "$path" != *[[:cntrl:]]* ]] || return 1
        if [[ -e "$path" || -L "$path" ]]; then
            # A dangling link, FIFO or malformed file must be rejected by the
            # reader. Its presence cannot authorize trying another checkpoint.
            [[ -z "$explicit" || "$path" == "$explicit" ]] || return 1
            printf '%s\n' "$path"
            return 0
        fi
        # An inaccessible parent is not evidence that a checkpoint is absent.
        ancestor="${path%/*}"
        while [[ -n "$ancestor" && ! -e "$ancestor" && ! -L "$ancestor" ]]; do
            ancestor="${ancestor%/*}"
        done
        [[ -d "${ancestor:-/}" && -x "${ancestor:-/}" ]] || return 1
        [[ "$path" != "$explicit" || "$explicit" == "$canonical" ]] || return 1
    done
    [[ "$runtime" == "$canonical" || "$explicit" == "$canonical" ]] || return 1
    printf '%s\n' "$canonical"
}

state_get_file() {
    local REPLY=""
    _state_find_file || return 1
    printf '%s\n' "$REPLY"
}

# These two answer in REPLY instead of on stdout. Every installer step saves the
# state twice, and each command substitution forks the installer's large shell.
_state_find_file() {
    REPLY=""
    if [[ -n "${ACFS_STATE_FILE:-}" ]]; then
        REPLY="$ACFS_STATE_FILE"
        return 0
    fi

    if [[ -n "${ACFS_HOME:-}" ]]; then
        REPLY="${ACFS_HOME}/state.json"
        return 0
    fi

    local state_home
    state_home="$(state_resolve_target_home 2>/dev/null || true)"
    [[ -n "$state_home" ]] || return 1
    REPLY="${state_home}/.acfs/state.json"
}

_state_parent_dir() {
    REPLY="${1%/*}"
    [[ "$1" == */* ]] || REPLY="."
    REPLY="${REPLY:-/}"
}

# ============================================================
# State File Operations
# ============================================================

# Bind the checksum ledger already verified by the installer orchestrator.
# The state library also serves non-installer commands, which leave this unset.
# Usage: state_bind_installer_source <ledger-sha256> [verified-commit] [candidate-commit]
state_bind_installer_source() {
    local digest="${1:-}" pin="${2:-}" candidate="${3:-${2:-}}"
    [[ "$digest" =~ ^[0-9a-f]{64}$ &&
        ( -z "$candidate" || "$candidate" =~ ^[0-9a-f]{40}$ ) &&
        ( -z "$pin" || "$pin" == "$candidate" ) ]] || return 1
    _ACFS_STATE_SOURCE_LEDGER_SHA256="$digest"
    _ACFS_STATE_REPAIR_PIN="$pin"
    _ACFS_STATE_REPAIR_CANDIDATE="$candidate"
}

# During a temporary network failure a prior verified pin is reusable only for
# this same remote candidate and this exact set of verified installer bytes.
_state_effective_repair_pin() {
    if [[ -n "$_ACFS_STATE_REPAIR_PIN" ]]; then
        printf '%s\n' "$_ACFS_STATE_REPAIR_PIN"
    elif [[ -n "$_ACFS_STATE_REPAIR_CANDIDATE" &&
            "${1:-}" == "$_ACFS_STATE_REPAIR_CANDIDATE:$_ACFS_STATE_SOURCE_LEDGER_SHA256" ]]; then
        printf '%s\n' "$_ACFS_STATE_REPAIR_CANDIDATE"
    fi
}

# A recorded selection is the cumulative set of modules this installation is
# meant to manage, not proof that their installers succeeded. Failed selected
# modules must remain visible to doctor and available for update/repair.
# Older checkpoints without this optional object retain their full-install
# behavior; a targeted repair must never turn one into a smaller installation.
state_is_valid_module_id() {
    [[ "${1:-}" =~ ^[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+$ ]]
}

state_module_selection_json() {
    # An explicit request list is optional for older callers/checkpoints.
    # Usage: state_module_selection_json [--requested <IDs...> --] <selected IDs...>
    local include_requests=false
    local -a requested_input=() requested_modules=()
    if [[ "${1:-}" == --requested ]]; then
        include_requests=true
        shift
        while [[ $# -gt 0 && "$1" != -- ]]; do
            requested_input+=("$1")
            shift
        done
        [[ "${1:-}" == -- ]] || return 1
        shift
    fi
    [[ $# -gt 0 ]] || return 1
    local module="" separator=""
    local -A seen=() requested_seen=()
    local -a modules=()
    for module in "$@"; do
        if ! state_is_valid_module_id "$module"; then
            printf '%s\n' 'Invalid module ID in installation selection.' >&2
            return 1
        fi
        if [[ -z "${seen[$module]+present}" ]]; then
            seen["$module"]=1
            modules+=("$module")
        fi
    done
    for module in "${requested_input[@]}"; do
        if ! state_is_valid_module_id "$module" || [[ -z "${seen[$module]+present}" ]]; then
            printf '%s\n' 'Requested modules must belong to the installation selection.' >&2
            return 1
        fi
        if [[ -z "${requested_seen[$module]+present}" ]]; then
            requested_seen["$module"]=1
            requested_modules+=("$module")
        fi
    done
    # Validated IDs contain no JSON metacharacters. This also works during
    # early initialization, before the base-dependency phase provides jq.
    printf '{"schema_version":1,"selected_modules":['
    for module in "${modules[@]}"; do
        printf '%s"%s"' "$separator" "$module"
        separator=,
    done
    printf ']'
    if [[ "$include_requests" == true ]]; then
        printf ',"requested_modules":['
        separator=""
        for module in "${requested_modules[@]}"; do
            printf '%s"%s"' "$separator" "$module"
            separator=,
        done
        printf ']'
    fi
    printf '}\n'
}

# Only explicit roots make optional modules required. A resolved dependency or
# phase member must not become required just because it was saved in state.
state_requested_modules_for_plan() {
    local reasons_decl="" module=""
    reasons_decl="$(declare -p ACFS_PLAN_REASON 2>/dev/null || true)"
    [[ "$reasons_decl" == declare\ -A* ]] || return 0
    for module in "$@"; do
        state_is_valid_module_id "$module" || return 1
        if [[ "${ACFS_PLAN_REASON[$module]:-}" == "explicitly requested" ]]; then
            printf '%s\n' "$module"
        fi
    done
    return 0
}

# Read-only policy loader for doctor and update. Always clear the previous
# target's policy first; a failed load must not reuse a previously valid scope.
# Missing state/object => legacy. An explicit invalid scope is an error.
# Optional expected home/user bind a custom checkpoint to its resolved target
# in the same parse. Such an explicit checkpoint must exist and identify both.
# The fourth argument allow-legacy-identity is restricted to the target default
# path: absent legacy identity is allowed, but conflicting explicit fields fail.
state_load_module_selection() {
    ACFS_STATE_SELECTION_MODE=invalid
    ACFS_STATE_INSTALL_MODE=""
    ACFS_STATE_REPAIR_REF=""
    _ACFS_STATE_SAVED_REPAIR_BINDING=""
    declare -ga ACFS_STATE_SELECTED_MODULES=()
    declare -ga ACFS_STATE_REQUESTED_MODULES=()
    local state_file="${1:-}"
    local expected_home="${2:-}" expected_user="${3:-}" verify_identity=false
    local allow_legacy_identity=false
    if [[ $# -gt 1 ]]; then
        if [[ ( $# -ne 3 && $# -ne 4 ) || "$expected_home" != /* || "$expected_home" == / || -z "$expected_user" ]]; then
            printf '%s\n' 'ACFS checkpoints require a resolved target home and user.' >&2
            return 1
        fi
        if [[ $# -eq 4 ]]; then
            if [[ "$4" != allow-legacy-identity ]]; then
                printf '%s\n' 'Unknown ACFS checkpoint identity policy.' >&2
                return 1
            fi
            allow_legacy_identity=true
        fi
        verify_identity=true
    fi
    [[ -n "$state_file" ]] || state_file="$(state_get_file)" || return 1
    if [[ "$allow_legacy_identity" == true && "$state_file" != "$expected_home/.acfs/state.json" ]]; then
        printf '%s\n' 'Legacy identity is allowed only at the target default checkpoint.' >&2
        return 1
    fi
    if [[ ! -e "$state_file" && ! -L "$state_file" ]]; then
        if [[ "$verify_identity" == true && "$allow_legacy_identity" != true ]]; then
            printf 'Explicit ACFS checkpoint does not exist: %s\n' "$state_file" >&2
            return 1
        fi
        ACFS_STATE_SELECTION_MODE=legacy
        return 0
    fi
    if [[ ! -f "$state_file" || -L "$state_file" || ! -r "$state_file" ]]; then
        printf 'Cannot safely read ACFS module selection: %s\n' "$state_file" >&2
        return 1
    fi

    _state_decode_module_selection "$state_file" "$expected_home" "$expected_user" "$verify_identity" "$allow_legacy_identity"
}

# Decode the checked file or a descriptor containing a caller's existing
# snapshot. Status uses the latter so a concurrent atomic checkpoint update
# cannot mix one install's phase result with another install's tool selection.
_state_decode_module_selection() {
    local state_file="$1" expected_home="$2" expected_user="$3"
    local verify_identity="$4" allow_legacy_identity="$5"
    local parsed=""
    if command -v jq >/dev/null 2>&1; then
        if ! parsed=$(jq -ner --stream --arg expected_home "$expected_home" \
            --arg expected_user "$expected_user" --argjson verify_identity "$verify_identity" \
            --argjson allow_legacy_identity "$allow_legacy_identity" \
            --argjson supported_schema "$ACFS_STATE_SCHEMA_VERSION" '
            # Normal object parsing discards duplicate keys before validation.
            # As in swarm_plan_validate_snapshot, every completed node path
            # must be unique, including containers and scalar replacements.
            # Reconstruct the same accepted stream; never reopen the checkpoint
            # between ambiguity checks and extracting its launch/repair policy.
            [inputs] as $events |
            reduce $events[] as $event ({seen:{}};
                ($event[0] | if ($event | length) == 1 then .[:-1] else . end) as $path |
                ($path | tojson) as $key |
                if .seen[$key] then error("duplicate checkpoint field")
                else .seen[$key] = true end) |
            [fromstream($events[])] |
            if length != 1 or (.[0] | type) != "object" then
                error("expected one installation state object")
            else .[0] end |
            # Schema-less and v1/v2 checkpoints retain their legacy migration
            # path. Future or malformed schemas cannot authorize current tools.
            if has("schema_version") and (.schema_version |
                type != "number" or . != floor or . < 1 or . > $supported_schema) then
                error("unsupported installation checkpoint schema")
            else . end |
            if $verify_identity and (
                (.target_home != $expected_home and (($allow_legacy_identity | not) or has("target_home"))) or
                (.target_user != $expected_user and (($allow_legacy_identity | not) or has("target_user")))
            ) then
                error("checkpoint does not belong to the resolved target")
            else . end |
            if has("mode") and (.mode != "safe" and .mode != "vibe") then
                error("invalid installation mode")
            else . end |
            # Emit only a closed-grammar reference and digest. Older metadata
            # remains readable, but cannot authenticate a subsequent repair.
            (if (has("pinned_ref") or has("pinned_ref_ledger_sha256")) | not then ""
             elif (.pinned_ref | type == "string" and test("\\A[0-9a-f]{40}\\z")) and
                  (.pinned_ref_ledger_sha256 | type == "string" and test("\\A[0-9a-f]{64}\\z"))
             then .pinned_ref + ":" + .pinned_ref_ledger_sha256 else "unbound" end) as $binding |
            # Historical checkpoints may have a branch, tag or short SHA.
            # Only emit safe single-line fields into the shell record stream.
            (.pinned_ref | if type == "string" and test("\\A[A-Za-z0-9._/-]{1,120}\\z")
                then . else "" end) as $repair_ref |
            (.mode // "") as $install_mode |
            if has("module_selection") | not then "legacy", $install_mode, $binding, $repair_ref
            else .module_selection | . as $selection |
                if type != "object" or .schema_version != 1 then
                    error("unsupported module selection schema")
                elif (.selected_modules | type) != "array" then
                    error("selected_modules must be an array")
                elif (.selected_modules | length) == 0 then
                    error("selected_modules must not be empty")
                elif (.selected_modules | all(.[];
                    type == "string" and test("\\A[a-z][a-z0-9_-]*(\\.[a-z][a-z0-9_-]*)+\\z"))) | not then
                    error("invalid module ID in selected_modules")
                elif (.selected_modules | length) != (.selected_modules | unique | length) then
                    error("duplicate module ID in selected_modules")
                elif has("requested_modules") and (.requested_modules | type != "array") then
                    error("requested_modules must be an array")
                elif ((.requested_modules // []) | all(.[];
                    type == "string" and test("\\A[a-z][a-z0-9_-]*(\\.[a-z][a-z0-9_-]*)+\\z"))) | not then
                    error("invalid module ID in requested_modules")
                elif ((.requested_modules // []) | length) != ((.requested_modules // []) | unique | length) then
                    error("duplicate module ID in requested_modules")
                # Not "module": jq 1.6 (Ubuntu 22.04) rejects a variable named
                # after a jq keyword and compiles none of this program.
                elif any((.requested_modules // [])[];
                    . as $module_id | $selection.selected_modules | index($module_id) == null) then
                    error("requested_modules must be a subset of selected_modules")
                else "scoped", $install_mode, $binding, $repair_ref, .selected_modules[], "--requested--", (.requested_modules // [])[] end
            end
        ' -- "$state_file"); then
            printf 'Invalid ACFS module selection in %s\n' "$state_file" >&2
            return 1
        fi
    elif command -v python3 >/dev/null 2>&1; then
        if ! parsed=$(python3 - "$state_file" "$verify_identity" "$expected_home" "$expected_user" "$allow_legacy_identity" "$ACFS_STATE_SCHEMA_VERSION" <<'ACFS_SELECTION_PY'
import json
import re
import sys

def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate checkpoint field")
        result[key] = value
    return result

try:
    with open(sys.argv[1], encoding="utf-8") as source:
        state = json.load(source, object_pairs_hook=unique_object)
    if not isinstance(state, dict):
        raise ValueError("expected one installation state object")
    if "schema_version" in state:
        schema = state["schema_version"]
        if type(schema) not in (int, float) or schema not in range(1, int(sys.argv[6]) + 1):
            raise ValueError("unsupported installation checkpoint schema")
    if sys.argv[2] == "true":
        for key, expected in (("target_home", sys.argv[3]), ("target_user", sys.argv[4])):
            if (key in state or sys.argv[5] != "true") and state.get(key) != expected:
                raise ValueError("checkpoint does not belong to the resolved target")
    install_mode = state.get("mode", "")
    if "mode" in state and install_mode not in ("safe", "vibe"):
        raise ValueError("invalid installation mode")
    pin = state.get("pinned_ref")
    repair_ref = pin if isinstance(pin, str) and re.fullmatch(r"[A-Za-z0-9._/-]{1,120}", pin) else ""
    binding = ""
    if "pinned_ref" in state or "pinned_ref_ledger_sha256" in state:
        digest = state.get("pinned_ref_ledger_sha256")
        binding = (pin + ":" + digest if isinstance(pin, str) and re.fullmatch(r"[0-9a-f]{40}", pin)
                   and isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest) else "unbound")
    if "module_selection" not in state:
        print("legacy")
        print(install_mode)
        print(binding)
        print(repair_ref)
    else:
        selection = state["module_selection"]
        if not isinstance(selection, dict) or type(selection.get("schema_version")) not in (int, float) or selection["schema_version"] != 1:
            raise ValueError("unsupported module selection schema")
        modules = selection.get("selected_modules")
        if not isinstance(modules, list) or not modules or any(not isinstance(item, str) or not re.fullmatch(r"[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+", item) for item in modules):
            raise ValueError("invalid selected_modules list")
        if len(set(modules)) != len(modules):
            raise ValueError("duplicate module ID in selected_modules")
        requested = selection.get("requested_modules", [])
        if not isinstance(requested, list) or any(not isinstance(item, str) or item not in modules for item in requested):
            raise ValueError("requested_modules must be a subset of selected_modules")
        if len(set(requested)) != len(requested):
            raise ValueError("duplicate module ID in requested_modules")
        print("scoped")
        print(install_mode)
        print(binding)
        print(repair_ref)
        print("\n".join(modules))
        print("--requested--")
        if requested:
            print("\n".join(requested))
except (OSError, ValueError) as error:
    print("Cannot read ACFS module selection: " + str(error), file=sys.stderr)
    sys.exit(1)
ACFS_SELECTION_PY
        ); then
            return 1
        fi
    else
        printf '%s\n' 'Cannot validate ACFS module selection without jq or python3.' >&2
        return 1
    fi

    local -a records=()
    mapfile -t records <<< "$parsed"
    _ACFS_STATE_SAVED_REPAIR_BINDING="${records[2]:-}"
    ACFS_STATE_REPAIR_REF="${records[3]:-}"
    case "${records[0]:-}" in
        legacy)
            ACFS_STATE_SELECTION_MODE=legacy
            ACFS_STATE_INSTALL_MODE="${records[1]:-}"
            ;;
        scoped)
            local record="" reading_requests=false
            for record in "${records[@]:4}"; do
                if [[ "$record" == --requested-- ]]; then
                    reading_requests=true
                elif [[ "$reading_requests" == true ]]; then
                    ACFS_STATE_REQUESTED_MODULES+=("$record")
                else
                    ACFS_STATE_SELECTED_MODULES+=("$record")
                fi
            done
            ACFS_STATE_SELECTION_MODE=scoped
            ACFS_STATE_INSTALL_MODE="${records[1]:-}"
            ;;
        *) return 1 ;;
    esac
}

# Call only after a successful load. Return 2 for an invalid/unloaded policy so
# mutation consumers can distinguish a damaged checkpoint from an omission.
state_module_is_selected() {
    local wanted="${1:-}" module=""
    state_is_valid_module_id "$wanted" || return 2
    case "${ACFS_STATE_SELECTION_MODE:-invalid}" in
        legacy) return 0 ;;
        scoped)
            for module in "${ACFS_STATE_SELECTED_MODULES[@]}"; do
                [[ "$module" != "$wanted" ]] || return 0
            done
            return 1
            ;;
        *) return 2 ;;
    esac
}

# Consumers supply IDs from their already trusted manifest catalogue. Unknown
# saved IDs must not turn an incompatible installation into an all-skipped pass.
state_validate_module_selection_catalog() {
    case "${ACFS_STATE_SELECTION_MODE:-invalid}" in
        legacy) return 0 ;;
        scoped) ;;
        *) return 1 ;;
    esac
    if [[ $# -eq 0 ]]; then
        printf '%s\n' 'Cannot validate saved module selection: module catalogue is unavailable.' >&2
        return 1
    fi
    local module=""
    local -A known=()
    for module in "$@"; do
        state_is_valid_module_id "$module" || return 1
        known["$module"]=1
    done
    for module in "${ACFS_STATE_SELECTED_MODULES[@]}"; do
        if [[ -z "${known[$module]+present}" ]]; then
            printf 'Saved module selection contains an unsupported module: %s\n' "$module" >&2
            return 1
        fi
    done
}

# Read the generated catalogue as data. Post-install tools need to validate
# saved intent before running any tool or sourcing unrelated generated code.
state_validate_module_selection_catalog_file() {
    local catalog_file="${1:-}" line="" module=""
    local inside=false found=false complete=false
    local entry_pattern='^  "([a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+)"$'
    local -a modules=()
    local -A seen=()
    [[ "${ACFS_STATE_SELECTION_MODE:-invalid}" != legacy ]] || return 0
    if [[ "${ACFS_STATE_SELECTION_MODE:-invalid}" != scoped ||
          ! -f "$catalog_file" || -L "$catalog_file" || ! -r "$catalog_file" ]]; then
        printf '%s\n' 'Cannot safely read the ACFS module catalogue.' >&2
        return 1
    fi
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" == 'ACFS_MODULES_IN_ORDER=(' ]]; then
            [[ "$found" == false ]] || break
            found=true
            inside=true
        elif [[ "$inside" == true && "$line" == ')' ]]; then
            inside=false
            complete=true
        elif [[ "$inside" == true ]]; then
            [[ "$line" =~ $entry_pattern ]] || break
            module="${BASH_REMATCH[1]}"
            [[ -z "${seen[$module]+present}" ]] || break
            seen["$module"]=1
            modules+=("$module")
        fi
        line=""
    done < "$catalog_file"
    if [[ -n "$line" || "$found" != true || "$complete" != true || "$inside" == true ]]; then
        printf '%s\n' 'The ACFS module catalogue is incomplete or malformed.' >&2
        return 1
    fi
    state_validate_module_selection_catalog "${modules[@]}"
}

# Merge an approved plan while holding the existing state lock across the
# read/validate/write cycle. Narrow --only repairs add intent, never erase it.
state_record_module_selection() {
    local state_file="" merged="" previous="" status=0
    local install_mode="${MODE:-}" update_mode=false
    local begin_install=false attempt=""
    local -a requested_modules=()
    if [[ "${1:-}" == --begin-install ]]; then
        shift
        begin_install=true
        _ACFS_STATE_SCOPED_ATTEMPT=""
    fi
    state_module_selection_json "$@" >/dev/null || return 1
    case "$install_mode" in
        ""|safe|vibe) ;;
        *)
            printf '%s\n' 'Invalid installation mode; refusing to update the checkpoint.' >&2
            return 1
            ;;
    esac
    state_file=$(state_get_file) || return 1
    [[ -f "$state_file" ]] || return 1
    _state_acquire_lock || return 1
    if ! state_load_module_selection "$state_file"; then
        _state_release_lock
        return 1
    fi
    # MODE is the accepted policy for this invocation. Preserve saved policy
    # for library callers that only update scope and do not provide a mode.
    if [[ -n "$install_mode" && "$install_mode" != "$ACFS_STATE_INSTALL_MODE" ]]; then
        update_mode=true
    fi
    # The next repair must use this accepted install's source, even when the
    # installation failed before finalize. Only an installer that bound its
    # verified ledger may replace a pin; library callers preserve existing data.
    local update_pin=false pin="" binding=""
    if [[ -n "$_ACFS_STATE_SOURCE_LEDGER_SHA256" ]]; then
        pin=$(_state_effective_repair_pin "$_ACFS_STATE_SAVED_REPAIR_BINDING")
        [[ -z "$pin" ]] || binding="$pin:$_ACFS_STATE_SOURCE_LEDGER_SHA256"
        [[ "$_ACFS_STATE_SAVED_REPAIR_BINDING" == "$binding" ]] || update_pin=true
    fi
    if [[ "$ACFS_STATE_SELECTION_MODE" == scoped ]]; then
        mapfile -t requested_modules < <(state_requested_modules_for_plan "$@")
        previous=$(state_module_selection_json --requested "${ACFS_STATE_REQUESTED_MODULES[@]}" -- \
            "${ACFS_STATE_SELECTED_MODULES[@]}") || status=1
        merged=$(state_module_selection_json --requested "${ACFS_STATE_REQUESTED_MODULES[@]}" \
            "${requested_modules[@]}" -- "${ACFS_STATE_SELECTED_MODULES[@]}" "$@") || status=1
    fi
    # Accepting an installation-wide mode also accepts its owned sudo policy,
    # even when this repair omits user setup. Reserve that work in the same
    # transaction: interruption immediately after acceptance must not leave a
    # completed legacy checkpoint claiming safe mode with the old NOPASSWD rule.
    local reserve_sudo_policy=false module=""
    if [[ "$begin_install" == true ]]; then
        if [[ "$ACFS_STATE_SELECTION_MODE" == legacy ]]; then
            reserve_sudo_policy=true
        else
            for module in "${ACFS_STATE_SELECTED_MODULES[@]}" "$@"; do
                if [[ "$module" == users.ubuntu ]]; then
                    reserve_sudo_policy=true
                    break
                fi
            done
        fi
    fi
    # Bind this invocation to the verified source and this checkpoint generation.
    # Distinct ACFS_HOME install locks may still point at the same custom state.
    if [[ "$begin_install" == true && "$ACFS_STATE_SELECTION_MODE" == scoped &&
          -n "$_ACFS_STATE_SOURCE_LEDGER_SHA256" ]]; then
        local uuid=""
        if state_load_module_selection "$state_file" "$TARGET_HOME" "$TARGET_USER" 2>/dev/null; then
            if IFS= read -r uuid < /proc/sys/kernel/random/uuid && [[ "$uuid" =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ ]]; then
                attempt="$_ACFS_STATE_SOURCE_LEDGER_SHA256:$uuid"
            else
                status=1
            fi
        elif [[ "$state_file" != "$TARGET_HOME/.acfs/state.json" ]] ||
                ! state_load_module_selection "$state_file" "$TARGET_HOME" "$TARGET_USER" allow-legacy-identity; then
            status=1
        fi
    fi
    if [[ "$status" -eq 0 && ( "$begin_install" == true || "$merged" != "$previous" || "$update_mode" == true || "$update_pin" == true ) ]]; then
        if command -v jq >/dev/null 2>&1; then
            state_update_with_args '
                del(.scoped_install_attempt, .scoped_verified_policy) |
                if $selection != null then .scoped_install_verified = false else del(.scoped_install_verified) end |
                if $attempt != "" then
                    # The previous finalize phase does not verify this accepted plan.
                    .scoped_install_attempt = $attempt |
                    .partial_phases = ((.partial_phases // []) + ["module_verification"] | unique)
                else . end |
                if $reserve_sudo_policy then
                    .partial_phases = ((.partial_phases // []) + ["sudo_policy"] | unique)
                else . end |
                if $selection != null then
                    .module_selection.selected_modules = $selection.selected_modules |
                    .module_selection.requested_modules = $selection.requested_modules
                else . end |
                if $mode == "" then . else .mode = $mode end |
                if $update_pin then
                    if $pin == "" then del(.pinned_ref, .pinned_ref_ledger_sha256)
                    else .pinned_ref = $pin | .pinned_ref_ledger_sha256 = $digest end
                else . end' \
                --arg attempt "$attempt" --argjson selection "${merged:-null}" --arg mode "$install_mode" \
                --argjson reserve_sudo_policy "$reserve_sudo_policy" \
                --argjson update_pin "$update_pin" --arg pin "$pin" --arg digest "$_ACFS_STATE_SOURCE_LEDGER_SHA256" || status=1
        else
            # An interrupted base-deps phase may still lack jq. The selection
            # loader validated this checkpoint with Python under the same lock.
            local updated=""
            if updated=$(python3 - "$state_file" "${merged:-null}" "$install_mode" "$update_pin" \
                "$pin" "$_ACFS_STATE_SOURCE_LEDGER_SHA256" "$attempt" "$reserve_sudo_policy" <<'ACFS_ACCEPTED_POLICY_PY'
import json
import sys

file, selection, mode, update_pin, pin, digest, attempt, reserve_sudo_policy = sys.argv[1:]
with open(file, encoding="utf-8") as stream:
    state = json.load(stream)
state.pop("scoped_install_attempt", None)
state.pop("scoped_verified_policy", None)
pending = []
if attempt:
    state["scoped_install_attempt"] = attempt
    pending.append("module_verification")
if reserve_sudo_policy == "true":
    pending.append("sudo_policy")
if pending:
    partial = state.get("partial_phases")
    if isinstance(partial, dict):
        # jq imports these older per-phase failure records after bootstrap.
        for phase in pending:
            partial.setdefault(phase, {})
    elif partial is None or isinstance(partial, list) and all(isinstance(phase, str) for phase in partial):
        state["partial_phases"] = sorted(set((partial or []) + pending))
    else:
        raise ValueError("invalid partial phase checkpoint")
if selection != "null":
    state["scoped_install_verified"] = False
    state["module_selection"].update(json.loads(selection))
else:
    state.pop("scoped_install_verified", None)
if mode:
    state["mode"] = mode
if update_pin == "true":
    if pin:
        state.update(pinned_ref=pin, pinned_ref_ledger_sha256=digest)
    else:
        state.pop("pinned_ref", None)
        state.pop("pinned_ref_ledger_sha256", None)
print(json.dumps(state, indent=2))
ACFS_ACCEPTED_POLICY_PY
            ); then
                state_write_atomic "$state_file" "$updated" || status=1
            else
                status=1
            fi
        fi
        if [[ "$status" -eq 0 ]]; then
            state_load_module_selection "$state_file" || status=1
            if [[ "$begin_install" == true && "$status" -eq 0 ]]; then
                _ACFS_STATE_SCOPED_ATTEMPT="$attempt"
            fi
        fi
    fi
    _state_release_lock
    return "$status"
}

# Initialize a new state file with default values
# Usage: state_init
# Returns: 0 on success, 1 on failure
state_init() {
    # A fresh choice is provisional until the install confirmation succeeds.
    # Hold the usual writer lock from validation through archive and replacement.
    if [[ -z "${_ACFS_PENDING_REINSTALL_FILE:-}" ]]; then
        _state_init_checkpoint
        return $?
    fi

    local state_file="" status=0
    state_file=$(state_get_file) || return 1
    [[ "$state_file" == "$_ACFS_PENDING_REINSTALL_FILE" ]] || return 1
    _state_acquire_lock || return 1
    local validation=0
    state_validate || validation=$?
    if [[ "$validation" -eq 6 ]]; then
        status=1
    elif _state_archive_reinstall_checkpoint "$state_file"; then
        # A filtered force repair reexecutes the selected modules. Replacing
        # the checkpoint here would erase failures in modules it cannot verify.
        if [[ "${ACFS_FORCE_REINSTALL:-false}" == true ]] && state_has_explicit_filters; then
            status="$validation"
        else
            _state_init_checkpoint || status=$?
        fi
    else
        status=1
    fi
    _state_release_lock
    if [[ "$status" -eq 0 ]]; then
        _ACFS_PENDING_REINSTALL_FILE=""
    fi
    return "$status"
}

_state_archive_reinstall_checkpoint() {
    local state_file="$1" backup_file=""
    if [[ ! -f "$state_file" || -L "$state_file" || "$state_file" -ef /var/lib/acfs/state.json ]]; then
        printf 'Cannot archive the installation checkpoint: %s\n' "$state_file" >&2
        return 1
    fi
    # Recheck identity after the prompt. Only the default per-user checkpoint
    # may predate the target account fields.
    if [[ -n "${TARGET_HOME:-}" && -n "${TARGET_USER:-}" ]]; then
        if [[ "$state_file" == "$TARGET_HOME/.acfs/state.json" ]]; then
            state_load_module_selection "$state_file" "$TARGET_HOME" "$TARGET_USER" allow-legacy-identity || return 1
        else
            state_load_module_selection "$state_file" "$TARGET_HOME" "$TARGET_USER" || return 1
        fi
    elif [[ "$state_file" != "${ACFS_HOME:-$HOME/.acfs}/state.json" ]]; then
        printf 'Cannot validate the target for custom checkpoint %s\n' "$state_file" >&2
        return 1
    fi
    backup_file=$(mktemp "${state_file}.backup.$(date +%Y%m%d_%H%M%S).XXXXXX") || return 1
    # Checkpoint writers publish by rename. Archiving the old inode keeps
    # the previous bytes and ownership even if replacement fails or is interrupted.
    if ! ln -fT -- "$state_file" "$backup_file"; then
        rm -f -- "$backup_file"
        printf 'Could not archive the installation checkpoint: %s\n' "$state_file" >&2
        return 1
    fi
    state_sync_path_if_enabled "$(dirname "$state_file")"
    printf 'Archived previous installation checkpoint: %s\n' "$backup_file" >&2
}

# Fresh machines can reach the initial checkpoint before any JSON parser is
# installed. Encode bytes in the C locale so multibyte UTF-8 is kept intact.
_state_bootstrap_json_string() {
    local LC_ALL=C value="$1" char="" escaped="" result='"' i
    for ((i=0; i<${#value}; i++)); do
        char="${value:i:1}"
        case "$char" in
            '"'|\\) result+="\\$char" ;;
            [[:cntrl:]]) printf -v escaped '\\u%04x' "'$char"; result+="$escaped" ;;
            *) result+="$char" ;;
        esac
    done
    printf '%s"' "$result"
}

_state_init_checkpoint() {
    local state_file
    state_file="$(state_get_file 2>/dev/null || true)"
    if [[ -z "$state_file" ]]; then
        declare -f log_error &>/dev/null && log_error "state_init: unable to resolve state file path"
        return 1
    fi

    local state_dir
    state_dir="$(dirname "$state_file")"
    local resolved_target_home=""
    resolved_target_home="$(state_resolve_target_home 2>/dev/null || true)"
    if [[ -z "$resolved_target_home" ]]; then
        declare -f log_error &>/dev/null && log_error "state_init: unable to resolve target home"
        return 1
    fi

    # Ensure directory exists
    if [[ ! -d "$state_dir" ]]; then
        # Try without sudo first (works for user directories like ~/.acfs)
        # Fall back to sudo for system directories like /var/lib/acfs
        local mkdir_bin=""
        mkdir_bin="$(state_system_binary_path mkdir 2>/dev/null || true)"
        [[ -n "$mkdir_bin" ]] || return 1
        if ! "$mkdir_bin" -p "$state_dir" 2>/dev/null; then
            local sudo_bin=""
            sudo_bin="$(state_system_binary_path sudo 2>/dev/null || true)"
            if [[ $EUID -ne 0 && -n "$sudo_bin" ]]; then
                "$sudo_bin" -n "$mkdir_bin" -p "$state_dir" || return 1
                # Fix ownership so current user can write to it
                local chown_bin=""
                local id_bin=""
                chown_bin="$(state_system_binary_path chown 2>/dev/null || true)"
                id_bin="$(state_system_binary_path id 2>/dev/null || true)"
                if [[ -n "$chown_bin" && -n "$id_bin" ]]; then
                    "$sudo_bin" -n "$chown_bin" "$("$id_bin" -u):$("$id_bin" -g)" "$state_dir" 2>/dev/null || true
                fi
            else
                return 1
            fi
        fi

        # If running as root but targeting a non-root user, ensure the directory
        # is owned by the target user so they can access the state file later.
        # This is critical for `acfs doctor` to work after a failed install.
        if [[ $EUID -eq 0 ]] && [[ -n "${TARGET_USER:-}" ]] && [[ "$TARGET_USER" != "root" ]]; then
            local target_home=""
            target_home="$(state_resolve_target_home 2>/dev/null || true)"
            if [[ -n "$target_home" ]] && [[ "$target_home" != "/" ]] && [[ "$target_home" == /* ]] && [[ "$state_dir" == "$target_home/"* ]]; then
                local target_group=""
                local id_bin=""
                id_bin="$(state_system_binary_path id 2>/dev/null || true)"
                if [[ -n "$id_bin" ]]; then
                    target_group="$("$id_bin" -gn "$TARGET_USER" 2>/dev/null || true)"
                fi
                local chown_bin=""
                chown_bin="$(state_system_binary_path chown 2>/dev/null || true)"
                if [[ -n "$chown_bin" ]]; then
                    if [[ -n "$target_group" ]]; then
                        "$chown_bin" "$TARGET_USER:$target_group" "$state_dir" 2>/dev/null \
                            || "$chown_bin" "$TARGET_USER:$TARGET_USER" "$state_dir" 2>/dev/null \
                            || true
                    else
                        "$chown_bin" "$TARGET_USER" "$state_dir" 2>/dev/null || true
                    fi
                fi
            fi
        fi
    fi

    local now
    now="$(date -Iseconds)"

    local state_version="${ACFS_VERSION:-unknown}"
    local state_target_user="${TARGET_USER:-}"
    if [[ -z "$state_target_user" ]]; then
        state_target_user="$(state_resolve_current_user 2>/dev/null || true)"
    fi
    state_target_user="${state_target_user:-unknown}"

    local module_selection="null" repair_pin="" saved_binding=""
    local -a previous_modules=() previous_requests=() current_requests=()
    local preserve_legacy_selection=false
    if [[ -e "$state_file" || -L "$state_file" ]]; then
        local validation=0
        state_validate || validation=$?
        [[ "$validation" -ne 6 ]] || return 1
        state_load_module_selection "$state_file" || return 1
        saved_binding="$_ACFS_STATE_SAVED_REPAIR_BINDING"
        if [[ "$ACFS_STATE_SELECTION_MODE" == scoped ]]; then
            previous_modules=("${ACFS_STATE_SELECTED_MODULES[@]}")
            previous_requests=("${ACFS_STATE_REQUESTED_MODULES[@]}")
        else
            preserve_legacy_selection=true
        fi
    elif [[ "${_ACFS_STATE_REINSTALL_SELECTION_FILE:-}" == "$state_file" ]]; then
        saved_binding="$_ACFS_STATE_REINSTALL_REPAIR_BINDING"
        case "${_ACFS_STATE_REINSTALL_SELECTION_MODE:-}" in
            scoped)
                previous_modules=("${_ACFS_STATE_REINSTALL_MODULES[@]}")
                previous_requests=("${_ACFS_STATE_REINSTALL_REQUESTED_MODULES[@]}")
                ;;
            legacy) preserve_legacy_selection=true ;;
        esac
    fi
    repair_pin=$(_state_effective_repair_pin "$saved_binding")
    if [[ "$preserve_legacy_selection" != true ]]; then
        if [[ "${ACFS_EFFECTIVE_PLAN+x}" == x && ${#ACFS_EFFECTIVE_PLAN[@]} -gt 0 ]]; then
            mapfile -t current_requests < <(state_requested_modules_for_plan "${ACFS_EFFECTIVE_PLAN[@]}")
            module_selection=$(state_module_selection_json --requested "${previous_requests[@]}" \
                "${current_requests[@]}" -- "${previous_modules[@]}" "${ACFS_EFFECTIVE_PLAN[@]}") || return 1
        elif [[ ${#previous_modules[@]} -gt 0 ]]; then
            module_selection=$(state_module_selection_json --requested "${previous_requests[@]}" -- \
                "${previous_modules[@]}") || return 1
        fi
    fi

    # Normalize boolean values for JSON
    local skip_pg="false"; [[ "${SKIP_POSTGRES:-false}" == "true" ]] && skip_pg="true"
    local skip_v="false"; [[ "${SKIP_VAULT:-false}" == "true" ]] && skip_v="true"
    local skip_c="false"; [[ "${SKIP_CLOUD:-false}" == "true" ]] && skip_c="true"

    local initial_state
    if command -v jq &>/dev/null; then
        initial_state=$(jq -n \
            --argjson schema_version "$ACFS_STATE_SCHEMA_VERSION" \
            --arg ver "$state_version" \
            --arg pin "$repair_pin" --arg pin_digest "$_ACFS_STATE_SOURCE_LEDGER_SHA256" \
            --arg user "$state_target_user" \
            --arg home "$resolved_target_home" \
            --arg bin_dir "${ACFS_BIN_DIR:-$resolved_target_home/.local/bin}" \
            --arg ts "$now" \
            --arg mode "${MODE:-${ACFS_MODE:-vibe}}" \
            --argjson skip_pg "$skip_pg" \
            --argjson skip_v "$skip_v" \
            --argjson skip_c "$skip_c" \
            --argjson module_selection "$module_selection" \
            '{
                schema_version: $schema_version,
                version: $ver,
                source_ledger_sha256: null,
                target_user: $user,
                target_home: $home,
                bin_dir: $bin_dir,
                started_at: $ts,
                last_updated: $ts,
                mode: $mode,
                completed_phases: [],
                partial_phases: [],
                phase_attempts: {},
                phase_steps: {},
                failed_phase: null,
                failed_step: null,
                skip_postgres: $skip_pg,
                skip_vault: $skip_v,
                skip_cloud: $skip_c,
                ubuntu_upgrade: {
                    enabled: false,
                    current_stage: "none",
                    upgrade_path: [],
                    completed_upgrades: []
                }
            } + (if $pin == "" then {} else {pinned_ref:$pin,pinned_ref_ledger_sha256:$pin_digest} end)
              + (if $module_selection == null then {} else {module_selection: $module_selection} end)')
    else
        # Fallback to heredoc if jq is not yet installed
        initial_state=$(cat <<EOF
{
  "schema_version": $ACFS_STATE_SCHEMA_VERSION,
  "version": $(_state_bootstrap_json_string "$state_version"),
  "source_ledger_sha256": null,
  $(if [[ -n "$repair_pin" ]]; then printf '"pinned_ref": "%s", "pinned_ref_ledger_sha256": "%s",' "$repair_pin" "$_ACFS_STATE_SOURCE_LEDGER_SHA256"; fi)
  $(if [[ "$module_selection" != null ]]; then printf '"module_selection": %s,' "$module_selection"; fi)
  "target_user": $(_state_bootstrap_json_string "$state_target_user"),
  "target_home": $(_state_bootstrap_json_string "$resolved_target_home"),
  "bin_dir": $(_state_bootstrap_json_string "${ACFS_BIN_DIR:-$resolved_target_home/.local/bin}"),
  "started_at": $(_state_bootstrap_json_string "$now"),
  "last_updated": $(_state_bootstrap_json_string "$now"),
  "mode": $(_state_bootstrap_json_string "${MODE:-${ACFS_MODE:-vibe}}"),
  "completed_phases": [],
  "partial_phases": [],
  "phase_attempts": {},
  "phase_steps": {},
  "failed_phase": null,
  "failed_step": null,
  "skip_postgres": $skip_pg,
  "skip_vault": $skip_v,
  "skip_cloud": $skip_c,
  "ubuntu_upgrade": {
    "enabled": false,
    "current_stage": "none",
    "upgrade_path": [],
    "completed_upgrades": []
  }
}
EOF
)
    fi

    if ! state_write_atomic "$state_file" "$initial_state"; then
        return 1
    fi

    _ACFS_STATE_REINSTALL_SELECTION_MODE=""
    _ACFS_STATE_REINSTALL_SELECTION_FILE=""
    _ACFS_STATE_REINSTALL_REPAIR_BINDING=""
    _ACFS_STATE_REINSTALL_MODULES=()
    _ACFS_STATE_REINSTALL_REQUESTED_MODULES=()
    state_sync_path_if_enabled "$state_dir"

    return 0
}

# Write state file atomically using temp file + rename
#
# This implements the atomic write pattern to prevent corruption:
#   1. Write to a temp file in the same directory
#   2. Rename temp file to target (atomic on POSIX filesystems)
#
# If the system crashes or SSH disconnects mid-write, the state file
# remains valid because the rename either completes fully or not at all.
# Forced durability sync is intentionally opt-in: external sync/fsync can block
# indefinitely on container overlays or distressed disks, while a stale checkpoint
# is safer than a hung installer.
#
# Usage: state_write_atomic <file_path> <content>
#
# Returns:
#   0 - Success
#   1 - Disk full or write error
#   2 - Permission denied
#   3 - Invalid arguments
#
# Related: agentic_coding_flywheel_setup-aa1
state_write_atomic() {
    local file_path="$1"
    local content="$2"
    local temp_file
    local target_dir

    # Validate arguments
    if [[ -z "$file_path" ]]; then
        declare -f log_error &>/dev/null && log_error "state_write_atomic: file path required"
        return 3
    fi
    if [[ -z "$content" ]]; then
        declare -f log_error &>/dev/null && log_error "state_write_atomic: content required"
        return 3
    fi

    local REPLY=""
    _state_parent_dir "$file_path"
    target_dir="$REPLY"

    # Ensure target directory exists
    if [[ ! -d "$target_dir" ]]; then
        if ! mkdir -p "$target_dir" 2>/dev/null; then
            declare -f log_error &>/dev/null && log_error "state_write_atomic: cannot create directory $target_dir"
            return 2
        fi
        _state_give_to_target_user "$target_dir"
    fi

    # Check disk space before attempting write (require at least 1MB free)
    local available_kb=""
    # Use -P for POSIX portability (prevents line wrapping on long device names)
    # Use -k for 1K blocks
    { read -r && read -r _ _ _ available_kb _; } < <(df -kP "$target_dir" 2>/dev/null) || true
    if [[ "$available_kb" =~ ^[0-9]+$ ]] && [[ "$available_kb" -lt 1024 ]]; then
        declare -f log_error &>/dev/null && log_error "state_write_atomic: insufficient disk space (${available_kb}KB available, 1024KB minimum)"
        return 1
    fi

    # Create temp file in same directory (ensures same filesystem for atomic rename).
    # SECURITY: Never fall back to predictable temp paths (symlink/clobber risk under sudo/root).
    temp_file="$(mktemp "${target_dir}/.state.XXXXXX.tmp" 2>/dev/null)" || {
        if [[ ! -w "$target_dir" ]]; then
            declare -f log_error &>/dev/null && log_error "state_write_atomic: permission denied creating temp file in $target_dir"
            return 2
        fi
        declare -f log_error &>/dev/null && log_error "state_write_atomic: failed to create temp file in $target_dir"
        return 1
    }

    # Write content to temp file
    # Using printf for more reliable output than echo
    printf '%s\n' "$content" > "$temp_file" 2>/dev/null
    local write_err=$?
    if [[ $write_err -ne 0 ]]; then
        rm -f "$temp_file" 2>/dev/null || true

        if [[ ! -w "$target_dir" ]]; then
            declare -f log_error &>/dev/null && log_error "state_write_atomic: permission denied writing temp file in $target_dir"
            return 2
        fi

        declare -f log_error &>/dev/null && log_error "state_write_atomic: failed to write temp file (error $write_err)"
        return 1
    fi

    state_sync_path_if_enabled "$temp_file"

    # Set appropriate permissions before moving (state may include failure context; keep it owner-only).
    chmod 600 "$temp_file" 2>/dev/null || true

    # Hand the file over BEFORE the atomic move. This prevents a race window
    # where the file is owned by root/600 and unreadable.
    _state_give_to_target_user "$temp_file"

    # Atomic rename: on POSIX filesystems, rename() is guaranteed atomic
    # when source and target are on the same filesystem
    mv -f "$temp_file" "$file_path" 2>/dev/null
    local mv_err=$?
    if [[ $mv_err -ne 0 ]]; then
        rm -f "$temp_file" 2>/dev/null || true

        # Check for permission issues
        if [[ ! -w "$target_dir" ]] || [[ -f "$file_path" && ! -w "$file_path" ]]; then
            declare -f log_error &>/dev/null && log_error "state_write_atomic: permission denied on $file_path"
            return 2
        fi

        declare -f log_error &>/dev/null && log_error "state_write_atomic: atomic rename failed (error $mv_err)"
        return 1
    fi

    state_sync_path_if_enabled "$target_dir"

    return 0
}

# When root installs for another account, state under that account's home belongs
# to the account. System state under /var/lib/acfs stays with root.
#
# The account is looked up once, because every installer step saves the state. An
# incomplete answer is not kept: the account may be created a few steps later.
_state_give_to_target_user() {
    local path="$1"
    [[ $EUID -eq 0 && -n "${TARGET_USER:-}" && "$TARGET_USER" != "root" ]] || return 0

    local key="$TARGET_USER:${TARGET_HOME:-}"
    if [[ "${_ACFS_STATE_OWNER_KEY:-}" != "$key" ]]; then
        _ACFS_STATE_OWNER_KEY=""
        _ACFS_STATE_OWNER_HOME="$(state_resolve_target_home 2>/dev/null || true)"
        _ACFS_STATE_OWNER_GROUP="$(id -gn "$TARGET_USER" 2>/dev/null || true)"
        if [[ -n "$_ACFS_STATE_OWNER_HOME" && -n "$_ACFS_STATE_OWNER_GROUP" ]]; then
            _ACFS_STATE_OWNER_KEY="$key"
        fi
    fi

    [[ "$_ACFS_STATE_OWNER_HOME" == /?* && "$path" == "$_ACFS_STATE_OWNER_HOME/"* ]] || return 0
    if [[ -n "$_ACFS_STATE_OWNER_GROUP" ]]; then
        chown "$TARGET_USER:$_ACFS_STATE_OWNER_GROUP" "$path" 2>/dev/null \
            || chown "$TARGET_USER:$TARGET_USER" "$path" 2>/dev/null \
            || true
    else
        chown "$TARGET_USER" "$path" 2>/dev/null || true
    fi
}

state_durable_sync_enabled() {
    case "${ACFS_STATE_DURABLE_SYNC:-false}" in
        true|TRUE|1|yes|YES)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

state_sync_path_if_enabled() {
    local path="${1:-}"
    [[ -n "$path" ]] || return 0
    state_durable_sync_enabled || return 0

    command -v python3 &>/dev/null || return 0
    python3 - "$path" <<'PY' 2>/dev/null || true
import os
import sys

path = sys.argv[1]
flags = os.O_RDONLY
if os.path.isdir(path) and hasattr(os, "O_DIRECTORY"):
    flags |= os.O_DIRECTORY

try:
    fd = os.open(path, flags)
except OSError:
    sys.exit(0)

try:
    os.fsync(fd)
finally:
    os.close(fd)
PY
}

# ============================================================
# Locking
# ============================================================

# Acquire a lock for the state file using flock (FD 200).
# This replaces the former mkdir-based lock which had no PID tracking
# and could leave stale lock directories after crashes.
# The descriptor and nesting depth belong to the Bash process that acquired it.
#
# Usage: _state_acquire_lock
# Returns: 0 on success, 1 on timeout/failure
_state_acquire_lock() {
    # A fork inherits both the descriptor and the bookkeeping, but is not a
    # nested caller. Close only its copy: flock -u would unlock the parent's
    # shared open-file description. BASHPID changes in subshells; $$ does not.
    if [[ "${_ACFS_STATE_LOCK_OWNER_PID:-}" != "$BASHPID" ]]; then
        _state_close_lock_fd
    fi

    local REPLY=""
    _state_find_file || return 1
    local lock_file="${REPLY}.lock"

    # If already locked by this process, track nested callers so an inner
    # state_save cannot release the outer caller's lock early.
    if [[ "${_ACFS_STATE_LOCKED:-}" == "true" ]]; then
        [[ "${_ACFS_STATE_LOCK_FILE:-}" == "$lock_file" ]] || return 1
        _ACFS_STATE_LOCK_DEPTH=$(( ${_ACFS_STATE_LOCK_DEPTH:-1} + 1 ))
        return 0
    fi

    # Ensure parent directory exists
    _state_parent_dir "$REPLY"
    if [[ ! -d "$REPLY" ]] && ! mkdir -p "$REPLY" 2>/dev/null; then
        # If we can't create the directory, warn but don't fail
        # State operations will fail later with clearer errors
        return 1
    fi

    # Every outer acquisition starts with a fresh open-file description.
    _state_close_lock_fd

    # Open lock file on FD 200.
    # Using >> to avoid truncating while opening for locking
    # Fallback FD is 195, NOT 199: install.sh holds its install lock on FD
    # 199 (fallback 198) for its whole run, and ubuntu_upgrade.sh uses
    # 197/196. Reopening 199 here would silently drop the install lock.
    if [[ -z "${ACFS_LOCK_FD:-}" ]]; then
        if (exec 200>>"$lock_file") 2>/dev/null; then
            exec 200>>"$lock_file"
            ACFS_LOCK_FD=200
        elif (exec 195>>"$lock_file") 2>/dev/null; then
            exec 195>>"$lock_file"
            ACFS_LOCK_FD=195
        else
            # Lock acquisition not possible, return failure
            return 1
        fi
    fi

    [[ -n "${ACFS_LOCK_FD:-}" ]] || return 1
    _ACFS_STATE_LOCK_OWNER_PID="$BASHPID"

    local lock_timeout="${ACFS_STATE_LOCK_TIMEOUT:-30}"
    if [[ ! "$lock_timeout" =~ ^[0-9]+$ ]] || [[ "$lock_timeout" -lt 1 ]]; then
        lock_timeout=30
    fi

    # State writes can briefly queue behind durable atomic writes. Wait long
    # enough to preserve resume metadata instead of dropping contended updates.
    if ! flock -w "$lock_timeout" "${ACFS_LOCK_FD}" 2>/dev/null; then
        _state_close_lock_fd
        return 1
    fi

    _ACFS_STATE_LOCKED=true
    _ACFS_STATE_LOCK_DEPTH=1
    _ACFS_STATE_LOCK_FILE="$lock_file"
    return 0
}

_state_close_lock_fd() {
    case "${ACFS_LOCK_FD:-}" in
        195)
            { exec 195>&-; } 2>/dev/null || true
            ;;
        200)
            { exec 200>&-; } 2>/dev/null || true
            ;;
    esac
    unset ACFS_LOCK_FD
    _ACFS_STATE_LOCK_FILE=""
    _ACFS_STATE_LOCK_OWNER_PID=""
    _ACFS_STATE_LOCKED=false
    _ACFS_STATE_LOCK_DEPTH=0
}

# Release the lock
# Usage: _state_release_lock
_state_release_lock() {
    # A child may discard its inherited copy, but only the acquiring process
    # may unlock the shared open-file description or consume nested depth.
    if [[ "${_ACFS_STATE_LOCK_OWNER_PID:-}" != "$BASHPID" ||
        "${_ACFS_STATE_LOCKED:-}" != true ]]; then
        _state_close_lock_fd
        return 0
    fi

    local lock_depth="${_ACFS_STATE_LOCK_DEPTH:-0}"
    if [[ "$lock_depth" -gt 1 ]]; then
        _ACFS_STATE_LOCK_DEPTH=$(( lock_depth - 1 ))
        return 0
    fi

    case "${ACFS_LOCK_FD:-}" in
        195|200) flock -u "$ACFS_LOCK_FD" 2>/dev/null || true ;;
    esac
    _state_close_lock_fd
}

# Mark state as interrupted by a signal (SIGTERM, SIGINT, SIGHUP).
# Preserve the active phase and step as unfinished work before clearing the
# live cursor. A signal must never leave an older completion flag authoritative.
#
# Usage: state_mark_interrupted
# Returns: 0 on success, 1 if state file does not exist
state_mark_interrupted() {
    local state_file
    state_file="$(state_get_file)"

    [[ -f "$state_file" ]] || return 1

    # Best-effort: do not let jq absence block signal handling
    command -v jq &>/dev/null || return 0

    _state_update_with_jq '
        (.current_phase // "") as $phase |
        (.current_step // "") as $step |
        if $phase != "" then
            .completed_phases = ((.completed_phases // []) | map(select(. != $phase))) |
            .partial_phases = ((.partial_phases // []) + [$phase] | unique) |
            if $step != "" and .phase_steps[$phase][$step].status == "running" then
                .phase_steps[$phase][$step].status = "failed" |
                .phase_steps[$phase][$step].error = "Installation interrupted" |
                .phase_steps[$phase][$step].updated_at = (now | todate) |
                if .phase_steps[$phase][$step].required != false then
                    .failed_phase = $phase |
                    .failed_step = $step |
                    .failed_error = "Installation interrupted"
                else . end
            else . end
        else . end |
        .current_phase = null |
        .current_step  = null |
        .interrupted   = true |
        .last_updated  = (now | todate)
    '
}

# Load existing state file
# Usage: state_load
# Outputs: JSON content to stdout
# Returns: 0 on success, 1 if file doesn't exist or is invalid
state_load() {
    local REPLY=""
    _state_find_file || true
    local state_file="$REPLY"

    if [[ ! -f "$state_file" ]]; then
        return 1
    fi

    # Read and validate JSON
    local content
    if command -v jq &>/dev/null; then
        # Early #474 releases stored partial_phases as an object with failure
        # arrays. Import those records before any query or mutation; merely
        # retrying must not discard their required failures.
        if ! content=$(jq '
            if (.partial_phases | type) == "object" then
                .partial_phases as $legacy |
                reduce ($legacy | to_entries[]) as $phase (.;
                    reduce ($phase.value.failures // [])[] as $failure (.;
                        ($failure.step // "Execution failed") as $step |
                        if .phase_steps[$phase.key][$step] == null then
                            .phase_steps[$phase.key][$step] = {
                                status: "failed", required: true,
                                attempt: (.phase_attempts[$phase.key] // 0),
                                error: ($failure.error // "Previous phase failure")
                            }
                        else . end
                    )
                ) |
                .partial_phases = ($legacy | keys)
            else . end
        ' "$state_file" 2>/dev/null); then
            return 1
        fi
        # An empty checkpoint says nothing. Callers ask it questions with jq -e,
        # and for jq 1.6 (Ubuntu 22.04) the answer to each would be yes.
        [[ -n "$content" ]] || return 1
    else
        if ! content=$(cat "$state_file" 2>/dev/null); then
            return 1
        fi

        # Trim leading/trailing whitespace and ensure it looks like JSON object
        local trimmed
        trimmed="$(printf '%s' "$content" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        if [[ -z "$trimmed" ]] || [[ "${trimmed:0:1}" != "{" ]] || [[ "${trimmed: -1}" != "}" ]]; then
            return 1
        fi
    fi

    echo "$content"
}

# Get a value from state using jq
# Usage: state_get <key>
# Example: state_get ".current_phase"
# Returns: 0 and prints value, or 1 if not found
state_get() {
    local key="$1"
    local state

    if ! state=$(state_load); then
        return 1
    fi

    # Use jq if available, fallback to grep-based extraction
    if command -v jq &>/dev/null; then
        echo "$state" | jq -r "$key // empty"
    else
        # Basic fallback for simple keys (no nested paths)
        # This is a simplified parser - prefer having jq installed
        # Uses sed instead of grep -oP for POSIX compatibility (macOS, BSD)
        # The state file is jq-pretty-printed (arrays span lines), so flatten
        # before matching. Array values are returned as one-line JSON with the
        # element quotes intact so callers can test membership against the
        # exact quoted element; scalar values are returned unquoted.
        local simple_key="${key#.}"
        local flat array_value
        flat="$(printf '%s' "$state" | tr '\n\t' '  ')"
        array_value="$(printf '%s' "$flat" | sed -n "s/.*\"${simple_key}\"[[:space:]]*:[[:space:]]*\(\[[^]]*\]\).*/\1/p")"
        if [[ -n "$array_value" ]]; then
            printf '%s\n' "$array_value"
        else
            printf '%s' "$flat" | sed -n "s/.*\"${simple_key}\"[[:space:]]*:[[:space:]]*\([^,}]*\).*/\1/p" | tr -d '"' | head -1
        fi
    fi
}

# ============================================================
# Convenience Functions for install.sh Integration
# ============================================================
# NOTE: Keep a single canonical copy of these helpers in this file.
# Duplicate function definitions later in the file will override earlier ones.

# Initialize state for a new or resumed installation
# Usage: init_installation_state
# Returns: 0 on success, 1 if state is corrupted/incompatible
init_installation_state() {
    local state_file
    state_file="$(state_get_file)"

    # Check for existing state
    if [[ -f "$state_file" ]]; then
        state_check_version
        local check_result=$?

        case $check_result in
            0)
                # State is current version, load it
                return 0
                ;;
            2)
                # Legacy v1 state - needs migration decision
                return 2
                ;;
            *)
                # Corrupted or unknown - needs fresh start
                return 1
                ;;
        esac
    fi

    # No state file - initialize fresh
    state_init
}

# Check if we're resuming a previous installation
# Usage: is_resume_installation
# Returns: 0 if resuming, 1 if fresh install
is_resume_installation() {
    local state_file
    state_file="$(state_get_file)"

    if [[ ! -f "$state_file" ]]; then
        return 1
    fi

    # Check if any phases are completed
    if command -v jq &>/dev/null; then
        local state
        if state=$(state_load 2>/dev/null); then
            local completed_count
            completed_count=$(echo "$state" | jq -r '.completed_phases | length')
            [[ "$completed_count" -gt 0 ]]
            return $?
        fi
    fi

    return 1
}

# Get the total number of phases
get_total_phases() {
    echo "${#ACFS_PHASE_IDS[@]}"
}

# Get the count of completed phases
get_completed_phase_count() {
    if ! command -v jq &>/dev/null; then
        echo "0"
        return
    fi

    local state
    if state=$(state_load 2>/dev/null); then
        echo "$state" | jq -r '.completed_phases | length'
    else
        echo "0"
    fi
}

# Get the next phase that needs to run
# Usage: get_next_pending_phase
# Outputs: Phase ID or empty if all complete
get_next_pending_phase() {
    for phase_id in "${ACFS_PHASE_IDS[@]}"; do
        if ! state_should_skip_phase "$phase_id"; then
            echo "$phase_id"
            return 0
        fi
    done
    echo ""
}

# ============================================================
# Resume Confirmation (bead 4xi)
# ============================================================
# When ACFS detects a previous incomplete installation, this function
# determines whether to resume, start fresh, or abort.
#
# Design Decision: Silent Resume by Default
# ------------------------------------------
# Users who run ./install.sh on a partially-installed system generally
# WANT to resume. Forcing an interactive prompt every time creates friction,
# especially for agentic workflows that run non-interactively.
#
# Behavior:
#   - Default (no flags, no TTY): Silent resume with status message
#   - --resume flag: Explicit resume intent, no prompt
#   - --force-reinstall flag: Fresh install, wipe state
#   - --interactive flag + TTY: Show prompt for user choice
#
# CLI Flags (set these before calling confirm_resume):
#   ACFS_FORCE_RESUME=true      - Force resume without prompts
#   ACFS_FORCE_REINSTALL=true   - Force fresh install
#   ACFS_INTERACTIVE=true       - Enable interactive prompts
# ============================================================

# Confirm whether to resume a previous installation
#
# Usage: confirm_resume
#
# Returns:
#   0 - Resume (continue from last completed phase)
#   1 - Fresh install (wipe state and start over)
#   2 - User chose to abort (exit installation successfully)
#   3 - State preparation failed (stop installation with an error)
#
# Side effects:
#   - Queues a valid checkpoint for archive by state_init after installation confirmation
#   - Prints status messages to stderr
#
# Related: agentic_coding_flywheel_setup-4xi
confirm_resume() {
    _ACFS_PENDING_REINSTALL_FILE=""
    local state_file
    if ! state_file="$(state_get_file)"; then
        _confirm_resume_log_warn "Cannot resolve the installation checkpoint. Refusing to resume."
        return 3
    fi
    # Recovery may already have moved this same checkpoint aside. Keep its
    # captured scope until state_init writes the replacement; never reuse a
    # different target's captured selection.
    if [[ "${_ACFS_STATE_REINSTALL_SELECTION_FILE:-}" != "$state_file" ]]; then
        _ACFS_STATE_REINSTALL_SELECTION_MODE=""
        _ACFS_STATE_REINSTALL_SELECTION_FILE=""
        _ACFS_STATE_REINSTALL_REPAIR_BINDING=""
        _ACFS_STATE_REINSTALL_MODULES=()
        _ACFS_STATE_REINSTALL_REQUESTED_MODULES=()
    fi
    if ! state_load_module_selection "$state_file"; then
        _confirm_resume_log_warn "Cannot read the saved module selection. Refusing to reset or resume."
        return 3
    fi

    # If no state file, nothing to resume - proceed with fresh install
    if [[ ! -f "$state_file" ]]; then
        return 1
    fi

    # --force-reinstall and the interactive fresh option reset progress, not
    # the tools already entrusted to ACFS. Capture intent before any path can
    # back up the checkpoint, including recovery of its outer state fields.
    _ACFS_STATE_REINSTALL_SELECTION_MODE="$ACFS_STATE_SELECTION_MODE"
    _ACFS_STATE_REINSTALL_SELECTION_FILE="$state_file"
    _ACFS_STATE_REINSTALL_REPAIR_BINDING="$_ACFS_STATE_SAVED_REPAIR_BINDING"
    _ACFS_STATE_REINSTALL_MODULES=("${ACFS_STATE_SELECTED_MODULES[@]}")
    _ACFS_STATE_REINSTALL_REQUESTED_MODULES=("${ACFS_STATE_REQUESTED_MODULES[@]}")

    # A parser may disappear between confirmation and initialization. Keep
    # existing progress intact when checkpoint inspection cannot run.
    if ! command -v jq >/dev/null 2>&1; then
        _confirm_resume_log_warn "Cannot validate state safely without jq: $state_file"
        return 3
    fi
    local state
    if ! state=$(state_load); then
        _confirm_resume_log_warn "Cannot read the installation checkpoint. Refusing to reset or resume."
        return 3
    fi

    # Extract all resume info in a single jq call (5→1 subprocess spawns)
    # Note: Uses ASCII Unit Separator (0x1f) as delimiter since bash strips null bytes
    local completed_count=0 last_phase="" started_at="" failed_phase="" mode="" pending_phase="" has_work=false
    if command -v jq &>/dev/null; then
        local extracted
        if ! extracted=$(echo "$state" | jq -r '
            [
                (.completed_phases | length | tostring),
                (.completed_phases[-1] // "unknown"),
                (.started_at // "unknown"),
                (.failed_phase // ""),
                (.mode // "unknown"),
                (.current_phase // .partial_phases[-1] // ""),
                ((.interrupted == true or (.current_phase // "") != "" or
                  (.partial_phases | length) > 0 or (.phase_attempts | length) > 0 or
                  (.phase_steps | length) > 0) | tostring)
            ] | join("\u001f")
        '); then
            _confirm_resume_log_warn "Cannot read the installation checkpoint. Refusing to resume."
            return 3
        fi
        IFS=$'\x1f' read -r completed_count last_phase started_at failed_phase mode pending_phase has_work <<< "$extracted"
    fi

    # Handle explicit CLI flags first (these override everything)
    if [[ "${ACFS_FORCE_REINSTALL:-}" == "true" ]]; then
        if state_has_explicit_filters; then
            _confirm_resume_log_info "Forcing the selected modules to reinstall and retaining other checkpoint progress."
        else
            _confirm_resume_log_info "Force reinstall requested."
        fi
        _ACFS_PENDING_REINSTALL_FILE="$state_file"
        return 1
    fi

    local force_resume_requested=false
    if [[ "${ACFS_FORCE_RESUME:-}" == "true" ]]; then
        force_resume_requested=true
    fi

    # A signal between the first phase's steps can leave no completed phase
    # and no failed_phase. Keep its progress and verification obligations.
    if [[ "$force_resume_requested" != true && "$has_work" != true && "$completed_count" -eq 0 &&
          ( -z "$failed_phase" || "$failed_phase" == null ) ]]; then
        return 1
    fi

    local total_phases="${#ACFS_PHASE_IDS[@]}"

    local resume_version=""
    local state_version=""
    local refresh_source=false
    local state_source=""
    if command -v jq &>/dev/null; then
        if ! state_version=$(echo "$state" | jq -r '.version // "unknown"'); then
            _confirm_resume_log_warn "Cannot read the checkpoint version. Refusing to resume."
            return 3
        fi
    fi
    if [[ -n "$_ACFS_STATE_SOURCE_LEDGER_SHA256" ]]; then
        if ! state_source=$(printf '%s' "$state" | jq -r '
            .source_ledger_sha256 |
            if . == null then ""
            elif type == "string" and test("^[0-9a-f]{64}$") then .
            else error("invalid installer source identity") end
        '); then
            _confirm_resume_log_warn "Cannot read the checkpoint source identity. Refusing to resume."
            return 3
        fi
        if [[ "$state_source" != "$_ACFS_STATE_SOURCE_LEDGER_SHA256" ]]; then
            refresh_source=true
            if [[ -n "$state_source" ]]; then
                _confirm_resume_log_info "Verified installer source changed since finalization."
            else
                _confirm_resume_log_info "Previous finalization has no verified source identity."
            fi
        fi
    fi
    if [[ -n "${ACFS_VERSION:-}" && -n "$state_version" && "$state_version" != "unknown" ]]; then
        if [[ "$ACFS_VERSION" != "$state_version" ]] && command -v jq &>/dev/null; then
            _confirm_resume_log_warn "Version mismatch: state=$state_version, running=$ACFS_VERSION"
            resume_version="$ACFS_VERSION"
        fi
    fi
    if [[ -n "$resume_version" || "$refresh_source" == "true" ]]; then
        _confirm_resume_log_info "Finalize will be re-run on resume to deploy updated scripts"
        # This snapshot is only for the prompt. Commit invalidation against
        # freshly locked state after the user chooses to resume. Source
        # identity changes only when finalization actually succeeds.
        if ! state=$(printf '%s' "$state" | jq --arg ver "$resume_version" '
            .completed_phases = (.completed_phases | map(select(. != "finalize"))) |
            if $ver != "" then .version = $ver else . end
        '); then
            _confirm_resume_log_warn "Cannot prepare the checkpoint source/version update. Refusing to resume."
            return 3
        fi

        if ! extracted=$(echo "$state" | jq -r '
            [
                (.completed_phases | length | tostring),
                (.completed_phases[-1] // "unknown"),
                (.started_at // "unknown"),
                (.failed_phase // ""),
                (.mode // "unknown")
            ] | join("\u001f")
        '); then
            _confirm_resume_log_warn "Cannot read the updated checkpoint. Refusing to resume."
            return 3
        fi
        IFS=$'\x1f' read -r completed_count last_phase started_at failed_phase mode <<< "$extracted"
    fi

    if [[ "$completed_count" -eq 0 ]]; then
        last_phase="${failed_phase:-${pending_phase:-the beginning}}"
    fi
    local last_phase_name="${ACFS_PHASE_NAMES[$last_phase]:-$last_phase}"
    if [[ "$force_resume_requested" == "true" ]]; then
        local forced_resume_phase="$last_phase_name"
        if [[ -z "$forced_resume_phase" || "$forced_resume_phase" == "unknown" ]]; then
            forced_resume_phase="the beginning"
        fi
        _confirm_resume_commit_identity "$resume_version" "$refresh_source" || return 3
        _confirm_resume_log_info "Force resume requested."
        _confirm_resume_log_info "Resuming installation from: $forced_resume_phase"
        _confirm_resume_log_info "Progress: $completed_count/$total_phases phases completed"
        return 0
    fi

    # Default behavior: silent resume with status
    # Show clear status so user knows what's happening
    echo "" >&2
    _confirm_resume_log_info "Previous installation detected"
    _confirm_resume_log_info "  Started: $started_at"
    _confirm_resume_log_info "  Mode: $mode"
    _confirm_resume_log_info "  Progress: $completed_count/$total_phases phases"
    if [[ "$completed_count" -gt 0 ]]; then
        _confirm_resume_log_info "  Last completed: $last_phase_name"
    else
        _confirm_resume_log_info "  Resume from: $last_phase_name"
    fi

    if [[ -n "$failed_phase" && "$failed_phase" != "null" ]]; then
        local failed_name="${ACFS_PHASE_NAMES[$failed_phase]:-$failed_phase}"
        _confirm_resume_log_warn "  Previous failure at: $failed_name"
    fi

    # Only prompt if --interactive was requested and we have a controlling TTY.
    if [[ "${ACFS_INTERACTIVE:-}" == "true" ]] && (exec 3<>/dev/tty) 2>/dev/null; then
        echo "" >&2
        echo "Options:" >&2
        echo "  [R] Resume from $last_phase_name (default)" >&2
        echo "  [F] Fresh install (wipe state)" >&2
        echo "  [A] Abort" >&2
        echo "" >&2

        local choice
        if [[ "${HAS_GUM:-false}" == "true" ]] && command -v gum &>/dev/null; then
            # Use gum for nicer selection (render UI to the controlling TTY; capture selection on stdout).
            choice=$(gum choose "Resume" "Fresh install" "Abort" < /dev/tty 2> /dev/tty) || return 3
            case "$choice" in
                "Fresh install")
                    _confirm_resume_log_info "Starting fresh install..."
                    _ACFS_PENDING_REINSTALL_FILE="$state_file"
                    return 1
                    ;;
                "Abort")
                    _confirm_resume_log_info "Installation aborted."
                    return 2
                    ;;
                *)
                    _confirm_resume_commit_identity "$resume_version" "$refresh_source" || return 3
                    _confirm_resume_log_info "Resuming installation..."
                    return 0
                    ;;
            esac
        else
            # Fallback to read prompt
            read -r -p "Choice [R/f/a]: " choice < /dev/tty || return 3
            case "${choice,,}" in
                f|fresh)
                    _confirm_resume_log_info "Starting fresh install..."
                    _ACFS_PENDING_REINSTALL_FILE="$state_file"
                    return 1
                    ;;
                a|abort)
                    _confirm_resume_log_info "Installation aborted."
                    return 2
                    ;;
                *)
                    _confirm_resume_commit_identity "$resume_version" "$refresh_source" || return 3
                    _confirm_resume_log_info "Resuming installation..."
                    return 0
                    ;;
            esac
        fi
    fi

    # Non-interactive: silent resume (default behavior)
    echo "" >&2
    _confirm_resume_commit_identity "$resume_version" "$refresh_source" || return 3
    _confirm_resume_log_info "Resuming installation (use --force-reinstall for fresh start)"
    echo "" >&2
    return 0
}

# Persist the required source/version transition before accepting a resume. Updating
# the live document under the state lock preserves progress/failure records
# written while an interactive prompt was open. A failed write must not leave
# the caller using an old completed-finalize flag as evidence of current assets.
_confirm_resume_commit_identity() {
    local version="${1:-}"
    local refresh_source="${2:-false}"
    [[ -n "$version" || "$refresh_source" == "true" ]] || return 0

    if ! state_update_with_args '
        .completed_phases = (.completed_phases | map(select(. != "finalize"))) |
        if $ver != "" then .version = $ver else . end
    ' --arg ver "$version"; then
        _confirm_resume_log_warn "Cannot save the updated installation checkpoint. Refusing to resume."
        return 3
    fi
    return 0
}

# Helper: Log info message for confirm_resume
_confirm_resume_log_info() {
    local msg="$1"
    if [[ "${HAS_GUM:-false}" == "true" ]] && command -v gum &>/dev/null; then
        gum style --foreground "#89b4fa" "$msg" >&2
    else
        echo -e "${_STATE_BLUE}$msg${_STATE_NC}" >&2
    fi
}

# Helper: Log warning message for confirm_resume
_confirm_resume_log_warn() {
    local msg="$1"
    if [[ "${HAS_GUM:-false}" == "true" ]] && command -v gum &>/dev/null; then
        gum style --foreground "#f9e2af" "$msg" >&2
    else
        echo -e "${_STATE_YELLOW}$msg${_STATE_NC}" >&2
    fi
}

# Parse CLI flags and set resume/reinstall globals
# Usage: parse_resume_flags "$@"
# Sets: ACFS_FORCE_RESUME, ACFS_FORCE_REINSTALL, ACFS_INTERACTIVE
#
# Flags recognized:
#   --resume           Force resume without prompts
#   --force-reinstall  Force fresh install, wipe state
#   --interactive      Enable interactive prompts
parse_resume_flags() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --resume)
                export ACFS_FORCE_RESUME=true
                ;;
            --force-reinstall)
                export ACFS_FORCE_REINSTALL=true
                ;;
            --interactive)
                export ACFS_INTERACTIVE=true
                ;;
        esac
        shift
    done
}

# ============================================================
# Ubuntu Upgrade State Tracking
# ============================================================
# These functions track multi-reboot Ubuntu upgrade progress.
# The upgrade state is stored in a separate section of state.json
# to keep it isolated from installation phase state.
#
# Schema v3 adds the ubuntu_upgrade section:
# {
#   "ubuntu_upgrade": {
#     "enabled": true,
#     "started_at": "2025-01-15T10:00:00Z",
#     "original_version": "22.04",
#     "target_version": "26.04",
#     "upgrade_path": ["24.04", "26.04"],
#     "current_stage": "upgrading",
#     "completed_upgrades": [
#       {"from": "22.04", "to": "24.04", "completed_at": "..."}
#     ],
#     "current_upgrade": {"from": "24.04", "to": "26.04", "started_at": "..."},
#     "needs_reboot": false,
#     "resume_after_reboot": true,
#     "last_error": null
#   }
# }
#
# Related beads: agentic_coding_flywheel_setup-2yd
# ============================================================

# Initialize upgrade state when starting an upgrade sequence
# Usage: state_upgrade_init <original_version> <target_version> <upgrade_path_json>
# Example: state_upgrade_init "22.04" "26.04" '["24.04", "26.04"]'
state_upgrade_init() {
    local original_version="$1"
    local target_version="$2"
    local upgrade_path="$3"  # JSON array string

    if ! command -v jq &>/dev/null; then
        echo "Error: jq is required for state_upgrade_init" >&2
        return 1
    fi

    local now
    now="$(date -Iseconds)"

    _state_update_with_jq \
        '
        .ubuntu_upgrade = {
            "enabled": true,
            "started_at": $now,
            "original_version": $orig,
            "target_version": $target,
            "upgrade_path": $path,
            "current_stage": "initializing",
            "completed_upgrades": [],
            "current_upgrade": null,
            "needs_reboot": false,
            "resume_after_reboot": false,
            "last_error": null
        }
        ' \
        --arg now "$now" \
        --arg orig "$original_version" \
        --arg target "$target_version" \
        --argjson path "$upgrade_path"
}

# Mark current upgrade step as starting
# Usage: state_upgrade_start <from_version> <to_version>
state_upgrade_start() {
    local from_version="$1"
    local to_version="$2"

    if ! command -v jq &>/dev/null; then
        return 1
    fi

    local now
    now="$(date -Iseconds)"

    _state_update_with_jq \
        '
        .ubuntu_upgrade.current_stage = "upgrading" |
        .ubuntu_upgrade.current_upgrade = {
            "from": $from,
            "to": $to,
            "started_at": $now
        }
        ' \
        --arg now "$now" \
        --arg from "$from_version" \
        --arg to "$to_version"
}

# Mark current upgrade step as completed
# Usage: state_upgrade_complete <to_version>
state_upgrade_complete() {
    local to_version="$1"

    if ! command -v jq &>/dev/null; then
        return 1
    fi

    local now
    now="$(date -Iseconds)"

    _state_update_with_jq \
        '
        (.ubuntu_upgrade.current_upgrade.from // "") as $from |
        .ubuntu_upgrade.completed_upgrades = ((.ubuntu_upgrade.completed_upgrades // []) + [{
            "from": $from,
            "to": $to,
            "completed_at": $now
        }]) |
        .ubuntu_upgrade.current_upgrade = null |
        .ubuntu_upgrade.current_stage = "step_complete"
        ' \
        --arg now "$now" \
        --arg to "$to_version"
}

# Mark that system needs reboot before continuing
# Usage: state_upgrade_needs_reboot
state_upgrade_needs_reboot() {
    if ! command -v jq &>/dev/null; then
        return 1
    fi

    state_update "
        .ubuntu_upgrade.needs_reboot = true |
        .ubuntu_upgrade.resume_after_reboot = true |
        .ubuntu_upgrade.current_stage = \"awaiting_reboot\"
    "
}

# Clear reboot flags after successful resume
# Usage: state_upgrade_resumed
state_upgrade_resumed() {
    if ! command -v jq &>/dev/null; then
        return 1
    fi

    state_update "
        .ubuntu_upgrade.needs_reboot = false |
        .ubuntu_upgrade.resume_after_reboot = false |
        .ubuntu_upgrade.current_stage = \"resumed\"
    "
}

# Check if upgrade sequence is complete
# Usage: state_upgrade_is_complete
# Returns: 0 if complete, 1 if not complete or not upgrading
state_upgrade_is_complete() {
    if ! command -v jq &>/dev/null; then
        return 1
    fi

    local state
    state=$(state_load) || return 1

    # Check if ubuntu_upgrade section exists and is enabled
    local enabled
    enabled=$(echo "$state" | jq -r '.ubuntu_upgrade.enabled // false')
    if [[ "$enabled" != "true" ]]; then
        return 1  # Not in upgrade mode
    fi

    # Check if current stage is completed
    local stage
    stage=$(echo "$state" | jq -r '.ubuntu_upgrade.current_stage // ""')
    if [[ "$stage" == "completed" ]]; then
        return 0
    fi

    # Check if all upgrades in path are completed
    local path_count completed_count
    path_count=$(echo "$state" | jq -r '.ubuntu_upgrade.upgrade_path | length')
    completed_count=$(echo "$state" | jq -r '.ubuntu_upgrade.completed_upgrades | length')

    if [[ "$completed_count" -ge "$path_count" ]]; then
        return 0
    fi

    return 1
}

# Get current upgrade stage
# Usage: state_upgrade_get_stage
# Outputs: not_started | initializing | upgrading | awaiting_reboot | resumed | step_complete | completed | error
state_upgrade_get_stage() {
    if ! command -v jq &>/dev/null; then
        echo "not_started"
        return 0
    fi

    local state
    if ! state=$(state_load 2>/dev/null); then
        echo "not_started"
        return 0
    fi

    local enabled
    enabled=$(echo "$state" | jq -r '.ubuntu_upgrade.enabled // false')
    if [[ "$enabled" != "true" ]]; then
        echo "not_started"
        return 0
    fi

    local stage
    stage=$(echo "$state" | jq -r '.ubuntu_upgrade.current_stage // "not_started"')
    echo "$stage"
}

# Record an error during upgrade
# Usage: state_upgrade_set_error <error_message>
state_upgrade_set_error() {
    local error_msg="$1"

    if ! command -v jq &>/dev/null; then
        return 1
    fi

    _state_update_with_jq \
        '
        .ubuntu_upgrade.last_error = $err |
        .ubuntu_upgrade.current_stage = "error"
        ' \
        --arg err "$error_msg"
}

# Mark upgrade sequence as fully completed
# Usage: state_upgrade_mark_complete
state_upgrade_mark_complete() {
    if ! command -v jq &>/dev/null; then
        return 1
    fi

    local now
    now="$(date -Iseconds)"

    _state_update_with_jq \
        '
        .ubuntu_upgrade.current_stage = "completed" |
        .ubuntu_upgrade.completed_at = $now |
        .ubuntu_upgrade.needs_reboot = false |
        .ubuntu_upgrade.resume_after_reboot = false |
        .ubuntu_upgrade.current_upgrade = null
        ' \
        --arg now "$now"
}

# Clean up upgrade state after completion
# Usage: state_upgrade_cleanup
# This removes the ubuntu_upgrade section entirely
state_upgrade_cleanup() {
    if ! command -v jq &>/dev/null; then
        return 1
    fi

    state_update "del(.ubuntu_upgrade)"
}

# Check if we're in the middle of an upgrade
# Usage: state_upgrade_in_progress
# Returns: 0 if upgrade is in progress, 1 if not
state_upgrade_in_progress() {
    local stage
    stage=$(state_upgrade_get_stage)

    case "$stage" in
        initializing|upgrading|awaiting_reboot|resumed|step_complete)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# Get the next version to upgrade to
# Usage: state_upgrade_get_next_version
# Outputs: next version string or empty if no more upgrades
state_upgrade_get_next_version() {
    if ! command -v jq &>/dev/null; then
        return 1
    fi

    local state
    state=$(state_load) || return 1

    local completed_count
    completed_count=$(echo "$state" | jq -r '.ubuntu_upgrade.completed_upgrades | length')

    # Get the next item in upgrade_path based on completed count
    echo "$state" | jq -r ".ubuntu_upgrade.upgrade_path[$completed_count] // empty"
}

# Get upgrade progress summary
# Usage: state_upgrade_get_progress
# Outputs: JSON object with progress info
state_upgrade_get_progress() {
    if ! command -v jq &>/dev/null; then
        echo '{"error": "jq required"}'
        return 1
    fi

    local state
    if ! state=$(state_load 2>/dev/null); then
        echo '{"error": "no state"}'
        return 1
    fi

    echo "$state" | jq '
        {
            enabled: (.ubuntu_upgrade.enabled // false),
            stage: (.ubuntu_upgrade.current_stage // "not_started"),
            original: (.ubuntu_upgrade.original_version // null),
            target: (.ubuntu_upgrade.target_version // null),
            completed_count: ((.ubuntu_upgrade.completed_upgrades // []) | length),
            total_count: ((.ubuntu_upgrade.upgrade_path // []) | length),
            needs_reboot: (.ubuntu_upgrade.needs_reboot // false),
            last_error: (.ubuntu_upgrade.last_error // null)
        }
    '
}

# Print upgrade status for user display
# Usage: state_upgrade_print_status
# Optimized: Single jq call extracts all fields (was 11 subprocess spawns, now 1)
state_upgrade_print_status() {
    if ! command -v jq &>/dev/null; then
        echo "Upgrade status unavailable (jq required)"
        return 1
    fi

    local state
    if ! state=$(state_load 2>/dev/null); then
        echo "No upgrade in progress"
        return 0
    fi

    # Extract all fields in a single jq call (11→1 subprocess spawns)
    # Note: Uses ASCII Unit Separator (0x1f) as delimiter since bash strips null bytes
    # Uses ASCII Record Separator (0x1e) for internal list items to prevent breaking read.
    local extracted
    extracted=$(echo "$state" | jq -r '
        .ubuntu_upgrade as $u |
        [
            ($u.enabled // false | tostring),
            ($u.original_version // ""),
            ($u.target_version // ""),
            ($u.current_stage // ""),
            ($u.completed_upgrades | length | tostring),
            ($u.upgrade_path | length | tostring),
            ($u.completed_upgrades // [] | map("  ✓ \(.from) → \(.to)") | join("\u001e")),
            ($u.current_upgrade.from // ""),
            ($u.current_upgrade.to // ""),
            ($u.last_error // "")
        ] | join("\u001f")
    ')

    # Parse unit-separator-delimited fields
    local enabled original target stage completed_count total_count completed_list current_from current_to error
    IFS=$'\x1f' read -r enabled original target stage completed_count total_count completed_list current_from current_to error <<< "$extracted"

    # Restore newlines in the completed list
    completed_list="${completed_list//[$'\x1e']/$'\n'}"

    if [[ "$enabled" != "true" ]]; then
        echo "No upgrade in progress"
        return 0
    fi

    echo "=== Ubuntu Upgrade Status ==="
    echo "Original: $original → Target: $target"
    echo "Progress: $completed_count/$total_count upgrades completed"
    echo "Stage: $stage"

    # Show completed upgrades
    if [[ "$completed_count" -gt 0 ]] && [[ -n "$completed_list" ]]; then
        echo ""
        echo "Completed upgrades:"
        echo "$completed_list"
    fi

    # Show current upgrade if any
    if [[ -n "$current_from" ]]; then
        echo ""
        echo "Current upgrade: $current_from → $current_to"
    fi

    # Show error if any
    if [[ -n "$error" ]]; then
        echo ""
        echo "Last error: $error"
    fi
}
# Save/update the state file
# Usage: state_save <json_content>
# Returns: 0 on success, 1 on failure
state_save() {
    local content="$1"
    local state_file
    state_file="$(state_get_file)"

    if ! _state_acquire_lock; then
        declare -f log_error &>/dev/null && log_error "state_save: failed to acquire lock"
        return 1
    fi

    local status=0
    if ! state_write_atomic "$state_file" "$content"; then
        declare -f log_error &>/dev/null && log_error "state_save: state_write_atomic failed"
        status=1
    fi

    _state_release_lock
    return $status
}

# Apply a jq mutation while holding the state lock across the full
# read-modify-write cycle. Callers may pass jq arguments after the filter.
_state_update_with_jq() {
    local jq_expr="$1"
    shift

    if ! command -v jq &>/dev/null; then
        echo "Error: jq is required for state_update" >&2
        return 1
    fi

    if ! _state_acquire_lock; then
        return 1
    fi

    local REPLY=""
    _state_find_file || {
        _state_release_lock
        return 1
    }
    local state_file="$REPLY"

    local state
    if ! state=$(state_load); then
        _state_release_lock
        return 1
    fi

    local new_state
    if ! new_state=$(printf '%s' "$state" | jq "$@" "$jq_expr"); then
        _state_release_lock
        return 1
    fi

    local status=0
    if ! state_write_atomic "$state_file" "$new_state"; then
        declare -f log_error &>/dev/null && log_error "state_update: state_write_atomic failed"
        status=1
    fi

    _state_release_lock
    return $status
}

# Update specific fields in state
# Usage: state_update <jq_expression>
# Example: state_update '.current_phase = "cli_tools"'
# Returns: 0 on success, 1 on failure
state_update() {
    local jq_expr="$1"

    _state_update_with_jq "$jq_expr"
}

# Update state with a jq expression plus jq arguments.
# Usage: state_update_with_args <jq_expression> --arg key value [jq flags...]
state_update_with_args() {
    local jq_expr="$1"
    shift

    _state_update_with_jq "$jq_expr" "$@"
}

# Persist the current resume hint while preserving the normal atomic write and
# ownership semantics used for the main state file.
# Usage: state_set_resume_hint <resume_hint>
# Returns: 0 on success, 1 on failure
state_set_resume_hint() {
    local resume_hint="${1-}"

    if ! command -v jq &>/dev/null; then
        return 1
    fi

    if ! _state_acquire_lock; then
        return 1
    fi

    local state
    if ! state=$(state_load); then
        _state_release_lock
        return 1
    fi

    local new_state
    if ! new_state=$(echo "$state" | jq --arg hint "$resume_hint" '
        .resume_hint = (if $hint == "" then null else $hint end)
    '); then
        _state_release_lock
        return 1
    fi

    local save_result=0
    state_save "$new_state" || save_result=$?
    _state_release_lock
    return $save_result
}

# ============================================================
# Phase Lifecycle Functions
# ============================================================

# Mark a phase as starting
# Usage: state_phase_start <phase_id> [step_description]
state_phase_start() {
    local phase_id="$1"
    local step="${2:-}"
    _ACFS_PHASE_STATE_WRITE_FAILED=false
    local start_time
    start_time=$(date +%s)
    [[ -n "$phase_id" ]] || return 1

    _state_update_with_jq '
        # Import pre-step-tracking failures before a retry. Merely starting
        # another attempt does not demonstrate that the failed work recovered.
        (.phase_attempts[$phase] // 0) as $attempt |
        (.failed_phase // "") as $failed_phase |
        (.failed_step // "Execution failed") as $failed_step |
        if $failed_phase != "" and .phase_steps[$failed_phase][$failed_step] == null then
            # A failure in the new phase can replace the legacy scalar fields.
            # Preserve the old failure under its own phase and attempt first.
            .phase_steps[$failed_phase][$failed_step] = {
                status: "failed", required: true, attempt: (.phase_attempts[$failed_phase] // 0),
                error: (.failed_error // "Previous phase failure")
            } |
            .completed_phases = ((.completed_phases // []) - [$failed_phase]) |
            .partial_phases = ((.partial_phases // []) + [$failed_phase] | unique)
        else . end |
        .phase_attempts[$phase] = ($attempt + 1) |
        if .skipped_phases != null then .skipped_phases -= [$phase] else . end |
        .completed_phases = ((.completed_phases // []) | map(select(. != $phase))) |
        .partial_phases = ((.partial_phases // []) + [$phase] | unique) |
        .current_phase = $phase |
        .current_step = (if $step == "" then null else $step end) |
        .phase_start_time = $start |
        .interrupted = false
    ' --arg phase "$phase_id" --arg step "$step" --argjson start "$start_time"
}

# Record a named step without discarding other failures in the same phase.
# Optional wrappers pass required=false, including through nested try_step calls.
# Usage: state_step_result <phase> <step> <running|success|failed> [required] [error]
state_step_result() {
    local phase_id="${1:-}"
    local step="${2:-}"
    local status="${3:-}"
    local required="${4:-true}"
    local error="${5:-}"
    [[ -n "$phase_id" && -n "$step" ]] || return 1
    case "$status" in running|success|failed) ;; *) return 1 ;; esac
    case "$required" in true|false) ;; *) return 1 ;; esac

    local write_result=0
    _state_update_with_jq '
        .phase_steps[$phase][$step] = {
            status: $status, required: $required,
            attempt: (.phase_attempts[$phase] // 0),
            error: (if $error == "" then null else $error end),
            updated_at: (now | todate)
        } |
        if $status == "running" then
            .current_phase = $phase | .current_step = $step
        elif (.current_phase // "") == $phase and (.current_step // "") == $step then
            .current_step = null
        else . end |
        if $required and $status != "success" then
            .completed_phases = ((.completed_phases // []) | map(select(. != $phase))) |
            .partial_phases = ((.partial_phases // []) + [$phase] | unique)
        else . end |
        if $required and $status == "failed" then
            .failed_phase = $phase | .failed_step = $step | .failed_error = $error
        elif (.failed_phase // "") == $phase and (.failed_step // "") == $step and
             ($status == "success" or $required == false) then
            # Recovering one step must not hide another step failure.
            [(.phase_steps // {} | to_entries[]) as $p |
                ($p.value | to_entries[]) |
                select(.value.required != false and .value.status == "failed") |
                {phase: $p.key, step: .key, error: .value.error}][0] as $remaining |
            .failed_phase = ($remaining.phase // null) |
            .failed_step = ($remaining.step // null) |
            .failed_error = ($remaining.error // null)
        else . end
    ' --arg phase "$phase_id" --arg step "$step" --arg status "$status" \
        --argjson required "$required" --arg error "$error" || write_result=$?
    if [[ "$required" == "true" && "$write_result" -ne 0 ]]; then
        # The caller may continue best-effort work. A later successful write
        # must not hide the required result we could not persist this attempt.
        _ACFS_PHASE_STATE_WRITE_FAILED=true
    fi
    return "$write_result"
}

# Reclassify only a step whose caller has established manifest optionality.
# Retain the error for diagnostics and leave unrelated mandatory failures intact.
state_step_optional() {
    local phase_id="${1:-}" step="${2:-}"
    [[ -n "$phase_id" && -n "$step" ]] || return 1
    _state_update_with_jq '
        if .phase_steps[$phase][$step] != null then
            .phase_steps[$phase][$step].required = false
        elif (.failed_phase // "") == $phase and (.failed_step // "") == $step then
            .phase_steps[$phase][$step] = {
                status: "failed", required: false,
                attempt: (.phase_attempts[$phase] // 0), error: .failed_error
            }
        else . end |
        if (.failed_phase // "") == $phase and (.failed_step // "") == $step then
            [(.phase_steps // {} | to_entries[]) as $p |
                ($p.value | to_entries[]) |
                select(.value.required != false and .value.status == "failed") |
                {phase: $p.key, step: .key, error: .value.error}][0] as $remaining |
            .failed_phase = ($remaining.phase // null) |
            .failed_step = ($remaining.step // null) |
            .failed_error = ($remaining.error // null)
        else . end
    ' --arg phase "$phase_id" --arg step "$step"
}

# Return true only when all required work succeeded. `current` restricts the
# check to this attempt; old failures can only be reconciled after live checks.
# Usage: state_phase_is_clean <phase> [all|current]
state_phase_is_clean() {
    local phase_id="$1"
    local scope="${2:-all}"
    local state
    [[ "${_ACFS_PHASE_STATE_WRITE_FAILED:-false}" != "true" ]] || return 1
    command -v jq &>/dev/null || return 1
    state=$(state_load) || return 1
    printf '%s' "$state" | jq -e --arg phase "$phase_id" --arg scope "$scope" '
        (.phase_attempts[$phase] // 0) as $attempt |
        [.phase_steps[$phase] // {} | .[] |
            select(.required != false and (.status == "failed" or .status == "running")) |
            select($scope == "all" or (.attempt // 0) == $attempt)] | length == 0
    ' >/dev/null 2>&1 || return 1
    if [[ "$scope" == "all" ]]; then
        printf '%s' "$state" | jq -e --arg phase "$phase_id" \
            '(.failed_phase // "") != $phase' >/dev/null 2>&1
    fi
}

# A successful check of the current repair plan is not proof about failures
# from an earlier, broader plan. Before reconciling those failures, verify the
# cumulative installation intent too. Keep the wider plan inside a subshell:
# no later phase installer may inherit these read-only verification selectors.
# Prints the modules that still don't work, one per line.
state_verify_phase_recovery() (
    local phase_id="$1"
    state_phase_is_clean "$phase_id" && return 0

    local state_file=""
    state_file="$(state_get_file)" || return 1
    state_load_module_selection "$state_file" || return 1
    case "${ACFS_STATE_SELECTION_MODE:-invalid}" in
        legacy)
            # There is no recorded scope for old checkpoints. A filtered run
            # cannot establish which omitted modules produced their failures.
            if state_has_explicit_filters; then
                printf '%s\n' 'Previous phase failures remain unresolved: a filtered repair cannot verify the original scope of this legacy checkpoint.' >&2
                printf '%s\n' 'Rerun the original full installation plan to verify the remaining work.' >&2
                return 1
            fi
            return 0
            ;;
        scoped)
            if ! declare -p ACFS_MODULES_IN_ORDER >/dev/null 2>&1; then
                printf '%s\n' 'Cannot verify previous phase failures without the module catalogue.' >&2
                return 1
            fi
            state_validate_module_selection_catalog "${ACFS_MODULES_IN_ORDER[@]}" || return 1
            ;;
        *) return 1 ;;
    esac

    local module="" reasons_decl=""
    local -A seen=()
    for module in "${ACFS_EFFECTIVE_PLAN[@]}"; do
        seen["$module"]=1
    done
    for module in "${ACFS_STATE_SELECTED_MODULES[@]}"; do
        if [[ -z "${seen[$module]+present}" ]]; then
            ACFS_EFFECTIVE_PLAN+=("$module")
            seen["$module"]=1
        fi
    done
    reasons_decl="$(declare -p ACFS_PLAN_REASON 2>/dev/null || true)"
    if [[ "$reasons_decl" != declare\ -A* ]]; then
        unset ACFS_PLAN_REASON
        declare -gA ACFS_PLAN_REASON=()
    fi
    # Optional modules explicitly requested by an earlier run remain required,
    # even though the current repair requests a different module.
    for module in "${ACFS_STATE_REQUESTED_MODULES[@]}"; do
        ACFS_PLAN_REASON["$module"]="explicitly requested"
    done
    # The phase verifier intentionally skips unknown phase entries and modules
    # for other platforms during normal installation. Neither is live proof
    # that a previous required failure recovered.
    local map_name="" map_decl="" module_phase=""
    for map_name in ACFS_MODULE_PHASE ACFS_MODULE_OPTIONAL; do
        map_decl="$(declare -p "$map_name" 2>/dev/null || true)"
        [[ "$map_decl" == declare\ -A* ]] || return 1
    done
    for module in "${ACFS_EFFECTIVE_PLAN[@]}"; do
        if ! module_phase="$(state_manifest_phase_to_id "${ACFS_MODULE_PHASE[$module]:-}")"; then
            printf 'Cannot verify previous phase failures: missing or invalid phase for %s.\n' "$module" >&2
            return 1
        fi
        case "${ACFS_MODULE_OPTIONAL[$module]:-}" in
            0|1) ;;
            *) printf 'Cannot verify previous phase failures: invalid optionality for %s.\n' "$module" >&2; return 1 ;;
        esac
        [[ "$module_phase" == "$phase_id" ]] || continue
        if [[ "${ACFS_MODULE_OPTIONAL[$module]}" == 1 ]] && ! acfs_module_explicitly_selected "$module"; then
            continue
        fi
        if ! acfs_module_supports_family "$module"; then
            printf 'Cannot verify previous phase failures: required module %s is not applicable on this platform.\n' "$module" >&2
            return 1
        fi
    done
    # --strict covers what this run selects. An optional module that only an
    # earlier run selected may have been skipped on purpose since.
    STRICT_MODE=false
    acfs_verify_phase "$phase_id" complete >&2 && return 0
    printf '%s\n' "${ACFS_UNREADY_MODULES[@]}"
    return 1
)

# Live verification may resolve old failures, including an installation repaired
# manually or by an alternate dependency path. Never forgive a required failure
# from the current attempt. `all` is reserved for verification before execution.
# Usage: state_phase_reconcile <phase> [previous|all]
state_phase_reconcile() {
    local phase_id="$1"
    local scope="${2:-previous}"
    case "$scope" in previous|all) ;; *) return 1 ;; esac
    if [[ "$scope" == "previous" ]] && ! state_phase_is_clean "$phase_id" current; then
        return 1
    fi

    _state_update_with_jq '
        (.phase_attempts[$phase] // 0) as $attempt |
        .phase_steps[$phase] = ((.phase_steps[$phase] // {}) | with_entries(
            if .value.required != false and
               (.value.status == "failed" or .value.status == "running") and
               ($scope == "all" or (.value.attempt // 0) < $attempt) then
                .value.status = "verified" |
                .value.verified_at = (now | todate)
            else . end
        )) |
        if (.failed_phase // "") == $phase then
            [(.phase_steps // {} | to_entries[]) as $p |
                ($p.value | to_entries[]) |
                select(.value.required != false and .value.status == "failed") |
                {phase: $p.key, step: .key, error: .value.error}][0] as $remaining |
            .failed_phase = ($remaining.phase // null) |
            .failed_step = ($remaining.step // null) |
            .failed_error = ($remaining.error // null)
        else . end
    ' --arg phase "$phase_id" --arg scope "$scope"
}

# Publish terminal proof only for this accepted source/attempt and the entire
# saved policy. A narrow repair is still allowed to finish without certifying
# modules or requested optional roots that it never checked.
state_record_scoped_install_verified() {
    local attempt="${_ACFS_STATE_SCOPED_ATTEMPT:-}"
    [[ -n "$attempt" ]] || return 0
    local state_file="" state="" updated="" plan="" status=0
    local -a requested=()
    mapfile -t requested < <(state_requested_modules_for_plan "$@")
    plan=$(state_module_selection_json --requested "${requested[@]}" -- "$@") || return 1
    state_file=$(state_get_file) || return 1
    _state_acquire_lock || return 1
    if ! state=$(state_load); then
        status=1
    elif ! updated=$(printf '%s' "$state" | jq -c --argjson plan "$plan" --arg attempt "$attempt" \
            --arg user "${TARGET_USER:-}" --arg home "${TARGET_HOME:-}" --arg mode "${MODE:-}" \
            "$(state_scoped_verification_filter)"'
        if .scoped_install_attempt != $attempt then error("installation checkpoint changed during verification")
        elif .target_user != $user or .target_home != $home or .mode != $mode then
            error("installation target or mode changed during verification")
        elif .module_selection.schema_version != 1 or
             (.module_selection.selected_modules | sort) != ($plan.selected_modules | sort) or
             ((.module_selection.requested_modules // []) | sort) != ($plan.requested_modules | sort) or
             (.completed_phases | type != "array") or
             ((.current_phase // "") != "" and .current_phase != "base_deps") or
             (.failed_phase // "") != "" or .interrupted == true or
             has("pending_smoke_modules") or
             ((.partial_phases // []) | any(.[]; . != "base_deps" and . != "module_verification")) or
             ((.phase_steps // {}) | any(.[] | .[]; .required != false and (.status == "failed" or .status == "running")))
        then null else
            # Base dependencies run outside run_phase. Both base verification
            # passes succeeded before this terminal transaction.
            .partial_phases = ((.partial_phases // []) - ["base_deps", "module_verification"]) |
            if .current_phase == "base_deps" then
                .current_phase = null | .current_step = null | del(.phase_start_time)
            else . end |
            .scoped_install_verified = true |
            # Older writers may preserve unfamiliar fields while changing
            # the scope, source or phase generation. Readers compare this
            # projection against the same checkpoint before accepting true.
            .scoped_verified_policy = scoped_policy |
            if scoped_complete then . else error("invalid scoped verification checkpoint") end
        end'); then
        status=1
    elif [[ "$updated" != null ]]; then
        state_write_atomic "$state_file" "$updated" || status=1
    fi
    _state_release_lock
    return "$status"
}

# Ledger for terminal checks that normal phase/version verification cannot
# resolve. The partial phase also makes existing status and rescue readers
# treat this checkpoint as incomplete, even across process interruption.
# Both arguments are space-separated module IDs from the resolved smoke plan.
state_update_smoke_pending() {
    _state_update_with_jq '
        def ids: split(" ") | map(select(length > 0));
        (if has("pending_smoke_modules") then .pending_smoke_modules else [] end) as $prior |
        if ($prior | type) != "array" or
           ($prior | any(.[]; type != "string" or length == 0)) or
           (((.partial_phases // []) | index("post_install")) != null and ($prior | length) == 0)
        then error("invalid pending post-install checks") else . end |
        (($prior - ($checked | ids)) + ($pending | ids) | unique) as $remaining |
        if ($remaining | length) > 0 then
            .pending_smoke_modules = $remaining |
            .partial_phases = ((.partial_phases // []) + ["post_install"] | unique)
        else
            del(.pending_smoke_modules) |
            .partial_phases = ((.partial_phases // []) - ["post_install"])
        end
    ' --arg checked "$1" --arg pending "$2"
}

# Return true when any required result remains unresolved, including legacy
# failed_* records. Base dependencies always re-execute. Terminal verification
# clears its own reservation after this failure check.
state_has_required_failures() {
    local state
    local result=0
    command -v jq &>/dev/null || return 0
    state=$(state_load) || return 0
    printf '%s' "$state" | jq -e --arg attempt "${_ACFS_STATE_SCOPED_ATTEMPT:-}" '
        ($attempt != "" and .scoped_install_attempt == $attempt) as $own_attempt |
        (.failed_phase // "") != "" or
        ([.partial_phases // [] | .[] |
            select(. != "base_deps" and (. != "module_verification" or ($own_attempt | not)))] | length > 0) or
        ([.phase_steps // {} | .[] | .[] |
            select(.required != false and (.status == "failed" or .status == "running"))] | length > 0)
    ' >/dev/null 2>&1 || result=$?
    # jq returns 1 for a valid false result; malformed tracking data or a read
    # failure must not be interpreted as a clean installation.
    [[ "$result" -ne 1 ]]
}

# Update the current step within a phase
# Usage: state_step_update <step_description>
state_step_update() {
    local step="$1"

    if ! command -v jq &>/dev/null; then
        return 1
    fi

    if ! _state_acquire_lock; then
        return 1
    fi

    # Use jq's --arg for proper JSON escaping
    local state
    if ! state=$(state_load); then
        _state_release_lock
        return 1
    fi

    local new_state
    if ! new_state=$(echo "$state" | jq --arg step "$step" '.current_step = $step'); then
        _state_release_lock
        return 1
    fi

    local save_result=0
    state_save "$new_state" || save_result=$?
    _state_release_lock
    return $save_result
}

# Mark a phase as completed
# Usage: state_phase_complete <phase_id>
state_phase_complete() {
    local phase_id="$1"

    if ! command -v jq &>/dev/null; then
        return 1
    fi

    if ! _state_acquire_lock; then
        return 1
    fi

    local state
    if ! state=$(state_load); then
        _state_release_lock
        return 1
    fi

    # A phase function may tolerate an error and return zero. Its required step
    # results, including failures inherited from an earlier attempt, still have
    # to be resolved before a completion checkpoint can be written.
    if ! state_phase_is_clean "$phase_id"; then
        state_update_with_args '
            .completed_phases = ((.completed_phases // []) | map(select(. != $phase))) |
            .partial_phases = ((.partial_phases // []) + [$phase] | unique)
        ' --arg phase "$phase_id" || true
        _state_release_lock
        return 1
    fi

    # Calculate duration if start time was recorded
    local start_time duration
    start_time=$(echo "$state" | jq -r '.phase_start_time // empty')
    # Validate start_time is a valid integer before arithmetic to handle corrupted state
    if [[ -n "$start_time" && "$start_time" =~ ^[0-9]+$ ]]; then
        duration=$(($(date +%s) - start_time))
        # Protect against negative duration (clock skew or corrupted timestamp)
        if [[ "$duration" -lt 0 ]]; then
            duration=0
        fi
    else
        duration=0
    fi

    # Add phase to completed list, record duration, clear current
    local new_state
    if ! new_state=$(echo "$state" | jq --arg phase "$phase_id" --argjson dur "$duration" \
        --arg source "$_ACFS_STATE_SOURCE_LEDGER_SHA256" '
        # Preserve insertion order for resume UX while preventing duplicates.
        # NOTE: `unique` sorts arrays, which breaks "last completed phase" reporting.
        .completed_phases = (
          (.completed_phases // []) as $phases |
          if ($phases | index($phase)) == null then $phases + [$phase] else $phases end
        ) |
        .partial_phases = ((.partial_phases // []) | map(select(. != $phase))) |
        .phase_durations[$phase] = $dur |
        # Publish the source identity with the completed deployment, never
        # before it. Interrupted or narrowly targeted installs cannot claim
        # that the current runtime assets were successfully deployed.
        if $phase == "finalize" and $source != "" then .source_ledger_sha256 = $source else . end |
        .current_phase = null |
        .current_step = null |
        del(.phase_start_time)
    '); then
        _state_release_lock
        return 1
    fi

    local save_result=0
    state_save "$new_state" || save_result=$?
    _state_release_lock
    return $save_result
}

# Mark a phase as failed
# Usage: state_phase_fail <phase_id> <step> <error_message>
state_phase_fail() {
    local phase_id="$1"
    local step="$2"
    local error="$3"

    if ! command -v jq &>/dev/null; then
        return 1
    fi

    if ! _state_acquire_lock; then
        return 1
    fi

    # Use jq's --arg for proper JSON escaping (handles quotes, backslashes, newlines)
    local state
    if ! state=$(state_load); then
        _state_release_lock
        return 1
    fi

    local new_state
    if ! new_state=$(echo "$state" | jq \
        --arg phase "$phase_id" \
        --arg step "$step" \
        --arg err "$error" '
        . as $state |
        ($step == "Execution failed" and ($state.failed_phase // "") == $phase and ($state.failed_step // "") != "") as $preserve_detailed_failure |
        .failed_phase = $phase |
        .failed_step = (if $preserve_detailed_failure then $state.failed_step else $step end) |
        .failed_error = (if $preserve_detailed_failure then ($state.failed_error // $err) else $err end) |
        .phase_steps[$phase][.failed_step] = {
            status: "failed", required: true,
            attempt: (.phase_attempts[$phase] // 0),
            error: .failed_error, updated_at: (now | todate)
        } |
        .completed_phases = ((.completed_phases // []) | map(select(. != $phase))) |
        .partial_phases = ((.partial_phases // []) + [$phase] | unique) |
        .current_phase = null |
        .current_step = null
    '); then
        _state_release_lock
        return 1
    fi

    local save_result=0
    state_save "$new_state" || save_result=$?
    _state_release_lock
    return $save_result
}

# Mark a phase as skipped
# Usage: state_phase_skip <phase_id>
state_phase_skip() {
    local phase_id="$1"

    # Best-effort: never abort the installer if we can't persist skip metadata.
    command -v jq &>/dev/null || return 0

    if ! _state_acquire_lock; then
        return 0
    fi

    local state
    state=$(state_load 2>/dev/null) || { _state_release_lock; return 0; }

    local new_state
    new_state=$(echo "$state" | jq --arg phase "$phase_id" '
        # Preserve insertion order while preventing duplicates.
        .skipped_phases = (
          (.skipped_phases // []) as $phases |
          if ($phases | index($phase)) == null then $phases + [$phase] else $phases end
        )
    ' 2>/dev/null) || { _state_release_lock; return 0; }

    state_save "$new_state" 2>/dev/null || true
    _state_release_lock
    return 0
}

# Mark a tool as skipped
# Usage: state_tool_skip <tool_name>
state_tool_skip() {
    local tool="$1"

    # Best-effort: never abort the installer if we can't persist skip metadata.
    command -v jq &>/dev/null || return 0

    if ! _state_acquire_lock; then
        return 0
    fi

    local state
    state=$(state_load 2>/dev/null) || { _state_release_lock; return 0; }

    local new_state
    new_state=$(echo "$state" | jq --arg tool "$tool" '
        # Preserve insertion order while preventing duplicates.
        .skipped_tools = (
          (.skipped_tools // []) as $tools |
          if ($tools | index($tool)) == null then $tools + [$tool] else $tools end
        )
    ' 2>/dev/null) || { _state_release_lock; return 0; }

    state_save "$new_state" 2>/dev/null || true
    _state_release_lock
    return 0
}

# ============================================================
# Query Functions
# ============================================================

# Check if a phase has been completed
# Usage: state_is_phase_completed <phase_id>
# Returns: 0 if completed, 1 if not
state_is_phase_completed() {
    local phase_id="$1"
    local completed

    if ! completed=$(state_get ".completed_phases"); then
        return 1
    fi

    # Check if phase_id is in the completed list
    if command -v jq &>/dev/null; then
        local state
        state=$(state_load) || return 1
        echo "$state" | jq -e --arg phase "$phase_id" '
            ((.completed_phases // []) | index($phase) != null) and
            ((.partial_phases // []) | index($phase) == null) and
            (.failed_phase // "") != $phase and
            ([.phase_steps[$phase] // {} | .[] |
                select(.required != false and (.status == "failed" or .status == "running"))] | length == 0)
        ' &>/dev/null
    else
        # Fallback: Check for exact match with JSON quote boundaries to avoid
        # false positives (e.g., "base" matching "database"). The completed
        # value is a JSON array string like '["user_setup", "filesystem"]'.
        [[ "$completed" == *"\"$phase_id\""* ]]
    fi
}

# Check if a phase should be skipped
# Usage: state_should_skip_phase <phase_id>
# Returns: 0 if should skip, 1 if should run
state_manifest_phase_to_id() {
    case "${1:-}" in
        1) printf '%s\n' "base_deps" ;;
        2) printf '%s\n' "user_setup" ;;
        3) printf '%s\n' "filesystem" ;;
        4) printf '%s\n' "shell_setup" ;;
        5) printf '%s\n' "cli_tools" ;;
        6) printf '%s\n' "languages" ;;
        7) printf '%s\n' "agents" ;;
        8) printf '%s\n' "cloud_db" ;;
        9) printf '%s\n' "stack" ;;
        10) printf '%s\n' "finalize" ;;
        *) return 1 ;;
    esac
}

state_selection_includes_phase() {
    local phase_id="$1"
    local module=""
    local module_phase_num=""
    local module_phase_name=""
    local target_phase=""
    local target_phase_name=""

    if [[ "${ACFS_EFFECTIVE_PLAN+x}" == "x" ]]; then
        if [[ ${#ACFS_EFFECTIVE_PLAN[@]} -gt 0 ]]; then
            for module in "${ACFS_EFFECTIVE_PLAN[@]}"; do
                module_phase_num="${ACFS_MODULE_PHASE[$module]:-}"
                module_phase_name="$(state_manifest_phase_to_id "$module_phase_num" 2>/dev/null || true)"
                if [[ "$module_phase_name" == "$phase_id" ]]; then
                    return 0
                fi
            done
            return 1
        fi
    fi

    if [[ "${ONLY_MODULES+x}" == "x" ]] && [[ ${#ONLY_MODULES[@]} -gt 0 ]]; then
        for module in "${ONLY_MODULES[@]}"; do
            module_phase_num="${ACFS_MODULE_PHASE[$module]:-}"
            module_phase_name="$(state_manifest_phase_to_id "$module_phase_num" 2>/dev/null || true)"
            if [[ "$module_phase_name" == "$phase_id" ]]; then
                return 0
            fi
        done
    fi

    if [[ "${ONLY_PHASES+x}" == "x" ]] && [[ ${#ONLY_PHASES[@]} -gt 0 ]]; then
        for target_phase in "${ONLY_PHASES[@]}"; do
            target_phase_name="$(state_manifest_phase_to_id "$target_phase" 2>/dev/null || true)"
            if [[ "$target_phase_name" == "$phase_id" ]]; then
                return 0
            fi
        done
    fi

    return 1
}

state_has_module_selection() {
    if [[ "${ONLY_MODULES+x}" == "x" ]] && [[ ${#ONLY_MODULES[@]} -gt 0 ]]; then
        return 0
    fi
    if [[ "${ONLY_PHASES+x}" == "x" ]] && [[ ${#ONLY_PHASES[@]} -gt 0 ]]; then
        return 0
    fi
    return 1
}

# A saved scope by itself is the whole managed installation. Only an explicit
# module, phase or exclusion narrows a forced reinstall to a repair.
state_has_explicit_filters() {
    state_has_module_selection && return 0
    [[ "${SKIP_MODULES+x}" == x ]] && [[ ${#SKIP_MODULES[@]} -gt 0 ]] && return 0
    [[ "${SKIP_TAGS+x}" == x ]] && [[ ${#SKIP_TAGS[@]} -gt 0 ]] && return 0
    [[ "${SKIP_CATEGORIES+x}" == x ]] && [[ ${#SKIP_CATEGORIES[@]} -gt 0 ]] && return 0
    [[ "${SKIP_POSTGRES:-false}" == true || "${SKIP_VAULT:-false}" == true || "${SKIP_CLOUD:-false}" == true ]]
}

state_should_skip_phase() {
    local phase_id="$1"

    # An explicit forced repair runs each selected phase even if it was
    # previously complete or skipped. Keep every other phase intact.
    if [[ "${ACFS_FORCE_REINSTALL:-false}" == true ]] && state_has_explicit_filters; then
        ! state_selection_includes_phase "$phase_id"
        return
    fi

    # Targeted recovery must not execute an unrelated completed phase merely
    # because its components are unavailable on this machine.
    if { state_has_module_selection || [[ "${ACFS_SAVED_SELECTION_ACTIVE:-false}" == true ]]; } \
        && ! state_selection_includes_phase "$phase_id"; then
        return 0
    fi

    # Explicit skips remain authoritative even when an old completed flag no
    # longer validates. A skipped phase must not perform installation work.
    if command -v jq &>/dev/null; then
        local state
        state=$(state_load) || return 1
        if echo "$state" | jq -e --arg phase "$phase_id" '(.skipped_phases // []) | index($phase) != null' &>/dev/null; then
            return 0
        fi
    fi

    # Skip if already completed
    if state_is_phase_completed "$phase_id"; then
        # Bug #213: When --only selects a module whose parent phase is already
        # completed, the phase must re-run so the module installer can execute.
        # Check whether any requested module belongs to this phase.
        if state_has_module_selection && state_selection_includes_phase "$phase_id"; then
            return 1
        fi

        # Completion flags written by older installers are not evidence that
        # the components are present. Only live verification authorizes a skip.
        if type -t acfs_verify_phase &>/dev/null && acfs_verify_phase "$phase_id" resume; then
            return 0
        fi
        return 1
    fi

    return 1
}

# Get list of phases that still need to run
# Usage: state_get_pending_phases
# Outputs: One phase ID per line
state_get_pending_phases() {
    for phase_id in "${ACFS_PHASE_IDS[@]}"; do
        if ! state_should_skip_phase "$phase_id"; then
            echo "$phase_id"
        fi
    done
}

# Get the phase where installation failed (if any)
# Usage: state_get_failed_phase
# Outputs: Phase ID or empty
state_get_failed_phase() {
    state_get ".failed_phase"
}

# ============================================================
# State Validation
# ============================================================
# Validates state files to handle corruption and incompatibility.
# Related beads: agentic_coding_flywheel_setup-d09

# Validate state file structure and content
# Usage: state_validate
# Returns:
#   0 - Valid state file
#   1 - File doesn't exist (fresh install)
#   2 - Corrupted JSON (cannot parse)
#   3 - Missing required fields
#   4 - Unknown/future schema version
#   5 - Legacy v1 schema (needs migration decision)
#   6 - Checkpoint cannot be read or validated (preserve it for retry)
state_validate() {
    local state_file verdict
    state_file="$(state_get_file)" || return 6
    if [[ ! -e "$state_file" && ! -L "$state_file" ]]; then
        return 1
    fi
    if [[ ! -f "$state_file" || -L "$state_file" || ! -r "$state_file" ]]; then
        printf 'Cannot read installation checkpoint: %s\n' "$state_file" >&2
        return 6
    fi
    if ! command -v jq >/dev/null 2>&1; then
        printf 'Cannot validate state safely without jq: %s\n' "$state_file" >&2
        return 6
    fi

    # Let a functioning parser distinguish malformed input from a failed read
    # or validator. Never infer permission to archive from a process exit code.
    if ! verdict=$(jq -Rsr --argjson supported "$ACFS_STATE_SCHEMA_VERSION" '
        (try {state:fromjson} catch {malformed:true}) |
        if .malformed then "malformed" else .state |
            if type != "object" then "fields"
            elif has("schema_version") | not then "legacy"
            elif (.schema_version | type != "number" or . != floor or . < 1 or . > 2147483647) then "schema"
            elif .schema_version == 1 then "legacy"
            elif .schema_version > $supported then "future"
            elif (has("version") and has("mode") and (.completed_phases | type == "array")) then "valid"
            else "fields" end
        end' < "$state_file"); then
        printf 'Cannot validate installation checkpoint with jq: %s\n' "$state_file" >&2
        return 6
    fi
    case "$verdict" in
        valid) return 0 ;;
        malformed) printf 'Corrupted JSON in state file: %s\n' "$state_file" >&2; return 2 ;;
        fields) printf 'State file missing or invalid required fields (version, mode, completed_phases)\n' >&2; return 3 ;;
        schema) printf 'State file has invalid schema_version (expected a bounded integer)\n' >&2; return 3 ;;
        future) printf 'State file has newer schema than supported (v%s)\n' "$ACFS_STATE_SCHEMA_VERSION" >&2; return 4 ;;
        legacy) printf 'Legacy v1 state file detected\n' >&2; return 5 ;;
        *) printf 'Unexpected jq validation result for %s\n' "$state_file" >&2; return 6 ;;
    esac
}

# Handle invalid state file with user interaction
# Usage: state_handle_invalid <validation_code>
# Returns: 0 if handled (fresh start), 1 if should abort
state_handle_invalid() {
    local code="$1"
    local state_file
    state_file="$(state_get_file)"

    case "$code" in
        1)
            # No state file - nothing to handle
            return 0
            ;;
        2)
            # Corrupted JSON
            echo ""
            echo "WARNING: The installation state file is corrupted."
            echo "File: $state_file"
            echo ""
            echo "Options:"
            echo "  1. Start fresh (backup and remove corrupted file)"
            echo "  2. Abort and investigate"
            echo ""

            # In non-interactive mode (YES_MODE), default to fresh start
            if [[ "${YES_MODE:-false}" == "true" ]]; then
                echo "Non-interactive mode: starting fresh install"
                if ! state_backup_and_remove; then
                    echo "ERROR: Failed to move corrupted state file out of the way; aborting." >&2
                    return 1
                fi
                return 0
            fi

            local response=""
            if [[ -t 0 ]]; then
                read -r -p "Start fresh? [Y/n] " response < /dev/tty || return 1
            elif [[ -r /dev/tty ]]; then
                read -r -p "Start fresh? [Y/n] " response < /dev/tty || return 1
            else
                echo "ERROR: --yes is required when no TTY is available" >&2
                return 1
            fi
            if [[ "$response" =~ ^[Nn] ]]; then
                return 1
            fi
            if ! state_backup_and_remove; then
                echo "ERROR: Failed to move corrupted state file out of the way; aborting." >&2
                return 1
            fi
            return 0
            ;;
        3)
            # Missing required fields
            echo ""
            echo "WARNING: State file is missing required fields."
            echo "File: $state_file"
            echo ""
            echo "This may be from a very old or manually edited install."
            echo ""

            if [[ "${YES_MODE:-false}" == "true" ]]; then
                echo "Non-interactive mode: starting fresh install"
                if ! state_backup_and_remove; then
                    echo "ERROR: Failed to move invalid state file out of the way; aborting." >&2
                    return 1
                fi
                return 0
            fi

            local response=""
            if [[ -t 0 ]]; then
                read -r -p "Start fresh install? [Y/n] " response < /dev/tty || return 1
            elif [[ -r /dev/tty ]]; then
                read -r -p "Start fresh install? [Y/n] " response < /dev/tty || return 1
            else
                echo "ERROR: --yes is required when no TTY is available" >&2
                return 1
            fi
            if [[ "$response" =~ ^[Nn] ]]; then
                return 1
            fi
            if ! state_backup_and_remove; then
                echo "ERROR: Failed to move invalid state file out of the way; aborting." >&2
                return 1
            fi
            return 0
            ;;
        4)
            # Future schema version
            echo ""
            echo "WARNING: State file uses a newer schema version."
            echo "File: $state_file"
            echo ""
            echo "This ACFS version may be older than the one that created this state."
            echo "Consider upgrading ACFS or starting fresh."
            echo ""

            if [[ "${YES_MODE:-false}" == "true" ]]; then
                echo "Non-interactive mode: starting fresh install"
                if ! state_backup_and_remove; then
                    echo "ERROR: Failed to move incompatible state file out of the way; aborting." >&2
                    return 1
                fi
                return 0
            fi

            local response=""
            if [[ -t 0 ]]; then
                read -r -p "Start fresh install? [Y/n] " response < /dev/tty || return 1
            elif [[ -r /dev/tty ]]; then
                read -r -p "Start fresh install? [Y/n] " response < /dev/tty || return 1
            else
                echo "ERROR: --yes is required when no TTY is available" >&2
                return 1
            fi
            if [[ "$response" =~ ^[Nn] ]]; then
                return 1
            fi
            if ! state_backup_and_remove; then
                echo "ERROR: Failed to move incompatible state file out of the way; aborting." >&2
                return 1
            fi
            return 0
            ;;
        5)
            # Legacy v1 schema
            echo ""
            echo "Found state file from previous ACFS version (v1 schema)."
            echo "File: $state_file"
            echo ""

            if command -v jq &>/dev/null; then
                echo "Options:"
                echo "  1. Migrate state to v2 (preserve progress)"
                echo "  2. Start fresh (discard previous progress)"
                echo ""

                if [[ "${YES_MODE:-false}" == "true" ]]; then
                    echo "Non-interactive mode: migrating to v2"
                    state_migrate_v1_to_v2
                    return $?
                fi

                local response=""
                if [[ -t 0 ]]; then
                    read -r -p "Migrate existing state? [Y/n] " response || return 1
                elif [[ -r /dev/tty ]]; then
                    read -r -p "Migrate existing state? [Y/n] " response < /dev/tty || return 1
                else
                    echo "ERROR: --yes is required when no TTY is available" >&2
                    return 1
                fi
                if [[ "$response" =~ ^[Nn] ]]; then
                    if ! state_backup_and_remove; then
                        echo "ERROR: Failed to move legacy state file out of the way; aborting." >&2
                        return 1
                    fi
                else
                    state_migrate_v1_to_v2 || return 1
                fi
            else
                echo "Error: jq is required for state migration" >&2
                return 1
            fi
            return 0
            ;;
        6)
            printf 'Checkpoint preserved. Restore read access and a working jq, then retry.\n' >&2
            return 1
            ;;
        *)
            # Unknown code
            echo "Unknown validation result: $code" >&2
            return 1
            ;;
    esac
}

# Backup and quarantine corrupted state file (move aside)
# Usage: state_backup_and_remove [--install-target]
state_backup_and_remove() {
    local state_file
    state_file="$(state_get_file 2>/dev/null || true)"
    if [[ -z "$state_file" ]]; then
        declare -f log_error &>/dev/null && log_error "state_backup_and_remove: unable to resolve state file path"
        return 1
    fi

    if [[ -f "$state_file" ]]; then
        local expected_user_state=""
        if [[ -n "${ACFS_HOME:-}" ]]; then
            expected_user_state="${ACFS_HOME}/state.json"
        else
            local expected_target_home=""
            expected_target_home="$(state_resolve_target_home 2>/dev/null || true)"
            if [[ -z "$expected_target_home" ]]; then
                declare -f log_error &>/dev/null && log_error "state_backup_and_remove: unable to resolve target home"
                return 1
            fi
            expected_user_state="${expected_target_home}/.acfs/state.json"
        fi
        local expected_system_state="/var/lib/acfs/state.json"

        if [[ "${1:-}" == --install-target ]]; then
            # Explicit installer recovery never owns the OS upgrade checkpoint.
            if [[ "$state_file" -ef "$expected_system_state" || -L "$state_file" ]]; then
                printf 'Refusing to reset protected checkpoint: %s\n' "$state_file" >&2
                return 1
            fi
            # The standard path must also be recoverable when its JSON is
            # damaged. At any custom path, require the resolved account identity.
            if [[ "$state_file" != "${TARGET_HOME:?}/.acfs/state.json" ]]; then
                state_load_module_selection "$state_file" "$TARGET_HOME" "${TARGET_USER:?}" || return 1
            fi
        elif [[ "$state_file" != "$expected_user_state" && "$state_file" != "$expected_system_state" ]]; then
            printf 'Refusing to move unexpected state file path: %s\nExpected: %s or %s\n' \
                "$state_file" "$expected_user_state" "$expected_system_state" >&2
            return 1
        fi

        local backup_file
        backup_file=$(mktemp "${state_file}.backup.$(date +%Y%m%d_%H%M%S).XXXXXX") || return 1

        if mv "$state_file" "$backup_file" 2>/dev/null; then
            if declare -f log_warn &>/dev/null; then
                log_warn "Moved state file aside: $backup_file"
            else
                echo "Moved state file aside: $backup_file" >&2
            fi
        else
            rm -f -- "$backup_file"
            if declare -f log_error &>/dev/null; then
                log_error "Failed to move state file to backup: $backup_file"
            else
                echo "Failed to move state file to backup: $backup_file" >&2
            fi
            return 1
        fi
    fi

    return 0
}

# Convenience function to validate and handle state
# Usage: state_ensure_valid
# Returns: 0 if state is valid or fresh, 1 if should abort
state_ensure_valid() {
    local state_file="" code=0 had_state=false
    state_file=$(state_get_file) || return 1
    [[ ! -e "$state_file" && ! -L "$state_file" ]] || had_state=true
    # Automatic checkpoint recovery must not erase an explicit invalid scope
    # and then mistake the missing replacement for a legacy installation.
    state_load_module_selection "$state_file" || return 1
    if declare -p ACFS_MODULES_IN_ORDER >/dev/null 2>&1; then
        state_validate_module_selection_catalog "${ACFS_MODULES_IN_ORDER[@]}" || return 1
    fi
    local selection_mode="$ACFS_STATE_SELECTION_MODE" saved_binding="$_ACFS_STATE_SAVED_REPAIR_BINDING"
    local -a selected_modules=("${ACFS_STATE_SELECTED_MODULES[@]}")
    local -a requested_modules=("${ACFS_STATE_REQUESTED_MODULES[@]}")
    state_validate || code=$?

    if [[ $code -eq 0 ]]; then
        return 0  # Valid state
    fi

    state_handle_invalid "$code" || return 1
    if [[ "$had_state" == true && ! -e "$state_file" && ! -L "$state_file" ]]; then
        # A valid scope can accompany recoverable progress/schema damage.
        # Preserve both scoped intent and legacy full-install semantics.
        _ACFS_STATE_REINSTALL_SELECTION_MODE="$selection_mode"
        _ACFS_STATE_REINSTALL_REPAIR_BINDING="$saved_binding"
        _ACFS_STATE_REINSTALL_SELECTION_FILE="$state_file"
        _ACFS_STATE_REINSTALL_MODULES=("${selected_modules[@]}")
        _ACFS_STATE_REINSTALL_REQUESTED_MODULES=("${requested_modules[@]}")
    fi
}

# ============================================================
# Backwards Compatibility
# ============================================================

# Check schema version and migrate if needed
# Usage: state_check_version
# Returns: 0 if current or migrated, 1 if incompatible
state_check_version() {
    local state_file
    state_file="$(state_get_file)"

    if [[ ! -f "$state_file" ]]; then
        return 0  # No state file, fresh install
    fi

    local state
    if ! state=$(state_load); then
        return 1
    fi

    local version
    if command -v jq &>/dev/null; then
        version=$(echo "$state" | jq -r '.schema_version // 1')
    else
        # Fallback: if no schema_version field, assume v1
        # Uses sed for POSIX compatibility (macOS/BSD don't have grep -oP)
        if grep -q '"schema_version"' "$state_file"; then
            version=$(sed -n 's/.*"schema_version"[[:space:]]*:[[:space:]]*\([0-9]*\).*/\1/p' "$state_file" | head -1)
        else
            version=1
        fi
    fi

    case "$version" in
        1)
            # Legacy v1 schema - offer fresh start or migration
            echo "Detected legacy state.json (v1). A fresh install is recommended." >&2
            return 2  # Special return code for "needs migration decision"
            ;;
        2|3)
            return 0  # Current versions (v2 is compatible with v3)
            ;;
        *)
            echo "Unknown state.json schema version: $version" >&2
            return 1
            ;;
    esac
}

# Migrate v1 state to v2 (best effort)
# Usage: state_migrate_v1_to_v2
# Returns: 0 on success
state_migrate_v1_to_v2() {
    # The prompt can outlive another checkpoint writer. Read, convert and
    # publish under the same lock so migration cannot replace newer progress
    # with its earlier snapshot. A checkpoint that has already moved to another
    # schema must be revalidated instead of being downgraded by a stale prompt.
    _state_update_with_jq '
            if has("schema_version") and .schema_version != 1 then
                error("checkpoint schema changed before legacy migration; retry")
            else . end |
            .schema_version = 2 |
            .completed_phases = (
                .completed_phases // [] |
                map(
                    if . == 1 then "user_setup"
                    elif . == 2 then "filesystem"
                    elif . == 3 then "shell_setup"
                    elif . == 4 then "cli_tools"
                    elif . == 5 then "languages"
                    elif . == 6 then "agents"
                    elif . == 7 then "cloud_db"
                    elif . == 8 then "stack"
                    elif . == 9 then "finalize"
                    else .
                    end
                )
            ) |
            .current_phase = null |
            .current_step = null |
            .failed_phase = null |
            .failed_step = null |
            .failed_error = null |
            .skipped_tools = [] |
            .skipped_phases = [] |
            .phase_durations = {}
        '
}

# ============================================================
# Display Functions
# ============================================================

# Print state summary for resume prompt
# Usage: state_print_summary
state_print_summary() {
    local state
    if ! state=$(state_load); then
        echo "No installation state found."
        return 1
    fi

    if ! command -v jq &>/dev/null; then
        echo "State file exists but jq is needed for detailed summary."
        return 0
    fi

    local version mode started completed current failed
    version=$(echo "$state" | jq -r '.version // "unknown"')
    mode=$(echo "$state" | jq -r '.mode // "unknown"')
    started=$(echo "$state" | jq -r '.started_at // "unknown"')
    completed=$(echo "$state" | jq -r '.completed_phases | length')
    current=$(echo "$state" | jq -r '.current_phase // "none"')
    failed=$(echo "$state" | jq -r '.failed_phase // "none"')

    echo "=== ACFS Installation State ==="
    echo "Version: $version (mode: $mode)"
    echo "Started: $started"
    echo "Completed phases: $completed/${#ACFS_PHASE_IDS[@]}"

    if [[ "$failed" != "none" && "$failed" != "null" ]]; then
        local failed_step failed_error
        failed_step=$(echo "$state" | jq -r '.failed_step // "unknown"')
        failed_error=$(echo "$state" | jq -r '.failed_error // "unknown"')
        echo "FAILED at: $failed ($failed_step)"
        echo "Error: $failed_error"
    elif [[ "$current" != "none" && "$current" != "null" ]]; then
        echo "In progress: $current"
    fi

    echo ""
    echo "Completed:"
    echo "$state" | jq -r '.completed_phases[]' 2>/dev/null | while read -r phase; do
        local name="${ACFS_PHASE_NAMES[$phase]:-$phase}"
        local dur
        dur=$(echo "$state" | jq -r --arg p "$phase" '.phase_durations[$p] // 0')
        if [[ "$dur" -gt 0 ]]; then
            echo "  [x] $name (${dur}s)"
        else
            echo "  [x] $name"
        fi
    done

    echo ""
    echo "Pending:"
    for phase in "${ACFS_PHASE_IDS[@]}"; do
        if ! state_is_phase_completed "$phase"; then
            local name="${ACFS_PHASE_NAMES[$phase]:-$phase}"
            echo "  [ ] $name"
        fi
    done
}

# ============================================================
# Phase Execution Wrapper
# ============================================================
# This is the main entry point for executing installation phases.
# It handles skip logic, state tracking, timing, and error capture.
#
# Related beads:
#   - agentic_coding_flywheel_setup-yaj: Implement run_phase() wrapper

# Run a phase with state tracking and skip logic
# Usage: run_phase <phase_id> <display_name> <function_name> [args...]
# Example: run_phase "cli_tools" "5/10 CLI Tools" install_cli_tools
# Returns: 0 on success, 1 on failure
run_phase() {
    local phase_id="$1"
    local display_name="$2"
    local phase_func="$3"
    shift 3 || true

    # Validate phase_id is known
    local valid_phase=false
    for p in "${ACFS_PHASE_IDS[@]}"; do
        if [[ "$p" == "$phase_id" ]]; then
            valid_phase=true
            break
        fi
    done

    if [[ "$valid_phase" != "true" ]]; then
        echo "Warning: Unknown phase ID '$phase_id' - proceeding anyway" >&2
    fi

    # Get human-readable name for logging
    local human_name="${ACFS_PHASE_NAMES[$phase_id]:-$phase_id}"

    # Check if phase should be skipped (already completed or user-skipped)
    if state_should_skip_phase "$phase_id"; then
        if state_is_phase_completed "$phase_id"; then
            _run_phase_log_skip "$display_name" "already completed"
        else
            _run_phase_log_skip "$display_name" "not selected"
        fi
        return 0
    fi

    # Keep context in this shell, and prevent an installer's set_phase call from
    # opening a second attempt inside the same run_phase invocation.
    local _ACFS_RUNNING_PHASE="$phase_id"
    local _ACFS_PHASE_STATE_WRITE_FAILED=false
    CURRENT_PHASE="$phase_id"
    CURRENT_PHASE_NAME="$human_name"
    CURRENT_STEP=""

    # Failure to persist a start must not let execution leave an old completed
    # checkpoint behind (for example, when the filesystem has filled up).
    if ! state_phase_start "$phase_id" "Starting $human_name"; then
        _run_phase_log_failure "$display_name" 1
        return 1
    fi
    local module_failures_before="${ACFS_MODULE_FAILURES[*]:-}"
    local_progress_record_installer_phase "$phase_id" "started" 2>/dev/null || true

    # Execute the phase function
    _run_phase_log_start "$display_name"
    local start_time
    start_time=$(date +%s)

    # Execute and capture exit code correctly
    # (can't use "if ! cmd; then exit_code=$?" because $? would be 0 from the negation)
    local exit_code=0
    "$phase_func" "$@" || exit_code=$?

    local end_time
    end_time=$(date +%s)
    local duration=$((end_time - start_time))

    if [[ "${ACFS_MODULE_FAILURES[*]:-}" != "$module_failures_before" ]]; then
        exit_code=1
    fi

    if [[ $exit_code -eq 0 ]] && ! state_phase_is_clean "$phase_id" current; then
        exit_code=1
    fi

    if [[ $exit_code -eq 0 ]] && type -t acfs_verify_phase &>/dev/null; then
        if acfs_verify_phase "$phase_id" complete; then
            # Installed-state checks may resolve a previous run's failures.
            # Current required failures were rejected above and are never
            # forgiven by verification of some other working component.
            local unready="" module=""
            if unready="$(state_verify_phase_recovery "$phase_id")"; then
                state_phase_reconcile "$phase_id" || exit_code=1
            else
                exit_code=1
                for module in $unready; do
                    ACFS_MODULE_FAILURES+=("$module (still missing or not working since an earlier run)")
                done
            fi
        else
            state_phase_fail "$phase_id" "Verification failed" "Required installed-state checks failed" || true
            exit_code=1
        fi
    fi

    if [[ $exit_code -eq 0 ]] && state_phase_complete "$phase_id"; then
        local_progress_record_installer_phase "$phase_id" "completed" 2>/dev/null || true
        _run_phase_log_success "$display_name" "$duration"
        return 0
    else
        [[ $exit_code -ne 0 ]] || exit_code=1
        # Failure - record failure state
        local error_msg="Phase '$human_name' failed with exit code $exit_code"
        state_phase_fail "$phase_id" "Execution failed" "$error_msg"
        local_progress_record_installer_phase "$phase_id" "failed" 2>/dev/null || true
        _run_phase_log_failure "$display_name" "$exit_code"
        return 1
    fi
}

# Helper: Log phase skip (gray, muted)
_run_phase_log_skip() {
    local display_name="$1"
    local reason="$2"

    if [[ "${HAS_GUM:-false}" == "true" ]] && command -v gum &>/dev/null; then
        gum style --foreground "#6c7086" "[$display_name] Skipped ($reason)" >&2
    else
        echo -e "${_STATE_GRAY}[$display_name] Skipped ($reason)${_STATE_NC}" >&2
    fi
}

# Helper: Log phase start (blue)
_run_phase_log_start() {
    local display_name="$1"

    if [[ "${HAS_GUM:-false}" == "true" ]] && command -v gum &>/dev/null; then
        gum style --foreground "#89b4fa" --bold "[$display_name] Starting..." >&2
    else
        echo -e "${_STATE_BLUE}[$display_name] Starting...${_STATE_NC}" >&2
    fi
}

# Helper: Log phase success (green)
_run_phase_log_success() {
    local display_name="$1"
    local duration="$2"

    local msg="[$display_name] Complete"
    if [[ "$duration" -gt 0 ]]; then
        msg="$msg (${duration}s)"
    fi

    if [[ "${HAS_GUM:-false}" == "true" ]] && command -v gum &>/dev/null; then
        gum style --foreground "#a6e3a1" --bold "$msg" >&2
    else
        echo -e "${_STATE_GREEN}$msg${_STATE_NC}" >&2
    fi
}

# Helper: Log phase failure (red)
_run_phase_log_failure() {
    local display_name="$1"
    local exit_code="$2"

    if [[ "${HAS_GUM:-false}" == "true" ]] && command -v gum &>/dev/null; then
        gum style --foreground "#f38ba8" --bold "[$display_name] FAILED (exit code: $exit_code)" >&2
    else
        echo -e "${_STATE_RED}[$display_name] FAILED (exit code: $exit_code)${_STATE_NC}" >&2
    fi
}
