#!/usr/bin/env bash
# shellcheck disable=SC1091
# ============================================================
# ACFS Post-Install Services Setup
# Interactive wizard to configure AI agents and cloud services
# Run after main installer completes: acfs services-setup
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

services_setup_sanitize_abs_nonroot_path() {
    local path_value="${1:-}"

    [[ -n "$path_value" ]] || return 1
    path_value="${path_value%/}"
    [[ -n "$path_value" ]] || return 1
    [[ "$path_value" == /* ]] || return 1
    [[ "$path_value" != "/" ]] || return 1
    printf '%s\n' "$path_value"
}

services_setup_system_binary_path() {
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

services_setup_resolve_current_user() {
    local current_user=""
    local id_bin=""
    local whoami_bin=""

    id_bin="$(services_setup_system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]]; then
        current_user="$("$id_bin" -un 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]]; then
        whoami_bin="$(services_setup_system_binary_path whoami 2>/dev/null || true)"
        if [[ -n "$whoami_bin" ]]; then
            current_user="$("$whoami_bin" 2>/dev/null || true)"
        fi
    fi

    [[ -n "$current_user" ]] || return 1
    printf '%s\n' "$current_user"
}

services_setup_getent_passwd_entry() {
    local user="${1-}"
    local getent_bin=""
    local passwd_entry=""
    local passwd_line=""
    local printed_any=false

    getent_bin="$(services_setup_system_binary_path getent 2>/dev/null || true)"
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

services_setup_passwd_home_from_entry() {
    local passwd_entry="${1:-}"
    local _passwd_user=""
    local _passwd_pw=""
    local _passwd_uid=""
    local _passwd_gid=""
    local _passwd_gecos=""
    local passwd_home=""
    local _passwd_shell=""

    [[ -n "$passwd_entry" ]] || return 1
    IFS=':' read -r _passwd_user _passwd_pw _passwd_uid _passwd_gid _passwd_gecos passwd_home _passwd_shell <<< "$passwd_entry"
    passwd_home="$(services_setup_sanitize_abs_nonroot_path "$passwd_home" 2>/dev/null || true)"
    [[ -n "$passwd_home" ]] || return 1
    printf '%s\n' "$passwd_home"
}

services_setup_resolve_current_home() {
    local current_user=""
    local home_candidate=""
    local passwd_entry=""
    local passwd_home=""

    home_candidate="$(services_setup_sanitize_abs_nonroot_path "${HOME:-}" 2>/dev/null || true)"
    current_user="$(services_setup_resolve_current_user 2>/dev/null || true)"
    if [[ "$current_user" == "root" ]]; then
        printf '/root\n'
        return 0
    fi

    if [[ -n "$current_user" ]]; then
        passwd_entry="$(services_setup_getent_passwd_entry "$current_user" 2>/dev/null || true)"
        if [[ -n "$passwd_entry" ]]; then
            passwd_home="$(services_setup_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
            if [[ -n "$passwd_home" ]]; then
                printf '%s\n' "$passwd_home"
                return 0
            fi
        fi
    fi

    [[ -n "$home_candidate" ]] || return 1
    printf '%s\n' "$home_candidate"
}

_SERVICES_SETUP_ENV_HOME="$(services_setup_sanitize_abs_nonroot_path "${HOME:-}" 2>/dev/null || true)"
_SERVICES_SETUP_CURRENT_USER="$(services_setup_resolve_current_user 2>/dev/null || true)"
_SERVICES_SETUP_CURRENT_HOME="$(services_setup_resolve_current_home 2>/dev/null || true)"
if [[ -n "$_SERVICES_SETUP_CURRENT_HOME" ]]; then
    HOME="$_SERVICES_SETUP_CURRENT_HOME"
    export HOME
fi

ACFS_HOME="$(services_setup_sanitize_abs_nonroot_path "${ACFS_HOME:-}" 2>/dev/null || true)"
TARGET_HOME="$(services_setup_sanitize_abs_nonroot_path "${TARGET_HOME:-}" 2>/dev/null || true)"
ACFS_BIN_DIR="$(services_setup_sanitize_abs_nonroot_path "${ACFS_BIN_DIR:-}" 2>/dev/null || true)"
export ACFS_HOME TARGET_HOME ACFS_BIN_DIR

resolve_script_lib_dir() {
    local -a candidates=()
    local candidate=""

    candidates+=("$SCRIPT_DIR/lib")

    if [[ -n "${ACFS_HOME:-}" ]] && [[ "${ACFS_HOME}" == /* ]]; then
        candidates+=("${ACFS_HOME%/}/scripts/lib")
    fi

    if [[ -n "${TARGET_HOME:-}" ]] && [[ "${TARGET_HOME}" == /* ]]; then
        candidates+=("${TARGET_HOME%/}/.acfs/scripts/lib")
    fi

    if [[ -n "${_SERVICES_SETUP_CURRENT_HOME:-}" ]]; then
        candidates+=("${_SERVICES_SETUP_CURRENT_HOME}/.acfs/scripts/lib")
    fi

    for candidate in "${candidates[@]}"; do
        if [[ -f "$candidate/logging.sh" ]] && [[ -f "$candidate/gum_ui.sh" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    return 1
}

ACFS_LIB_DIR="$(resolve_script_lib_dir || true)"

# Source libraries from the script-adjacent install first, then explicit ACFS
# and target-home hints, and only finally the caller HOME fallback.
if [[ -n "$ACFS_LIB_DIR" ]]; then
    source "$ACFS_LIB_DIR/logging.sh"
    source "$ACFS_LIB_DIR/gum_ui.sh"
else
    echo "Error: Cannot find ACFS script libraries"
    echo "Expected at: $SCRIPT_DIR/lib/ or ${ACFS_HOME:-<acfs-home>}/scripts/lib/ or ${TARGET_HOME:-<target-home>}/.acfs/scripts/lib/ or ${_SERVICES_SETUP_CURRENT_HOME:-<home>}/.acfs/scripts/lib/"
    exit 1
fi

# ============================================================
# Configuration
# ============================================================

TARGET_USER="${TARGET_USER:-${SUDO_USER:-${_SERVICES_SETUP_CURRENT_USER:-}}}"
SERVICES_SETUP_ACTION="${SERVICES_SETUP_ACTION:-}"
SERVICES_SETUP_NONINTERACTIVE="${SERVICES_SETUP_NONINTERACTIVE:-false}"
SERVICES_SETUP_REQUIRED=()

services_setup_valid_target_user() {
    local user="${1:-}"
    [[ -n "$user" ]] || return 1
    [[ "$user" =~ ^[a-z_][a-z0-9._-]*$ ]]
}

services_setup_validate_target_user() {
    local user="${1:-${TARGET_USER:-}}"
    local display="${user:-<empty>}"

    if services_setup_valid_target_user "$user"; then
        return 0
    fi

    log_error "Invalid TARGET_USER '$display' (expected: lowercase user name like 'ubuntu')"
    return 1
}

resolve_home_dir() {
    local user="$1"
    local expected_home="${2:-}"
    local home=""
    local current_user=""
    local current_home=""
    local initial_env_home=""
    local passwd_entry=""

    expected_home="$(services_setup_sanitize_abs_nonroot_path "$expected_home" 2>/dev/null || true)"

    current_user="$(services_setup_resolve_current_user 2>/dev/null || true)"
    if [[ "$current_user" == "$user" ]] && [[ -n "$expected_home" ]]; then
        current_home="$(services_setup_sanitize_abs_nonroot_path "${HOME:-}" 2>/dev/null || true)"
        initial_env_home="$(services_setup_sanitize_abs_nonroot_path "${_SERVICES_SETUP_ENV_HOME:-}" 2>/dev/null || true)"
        if [[ "$current_home" != "$expected_home" ]] && [[ "$initial_env_home" != "$expected_home" ]] && {
            { declare -F services_setup_target_home_has_acfs_data >/dev/null 2>&1 && services_setup_target_home_has_acfs_data "$expected_home"; } \
                || [[ -n "${ACFS_BIN_DIR:-}" ]]
        }; then
            printf '%s' "$expected_home"
            return 0
        fi
    fi

    passwd_entry="$(services_setup_getent_passwd_entry "$user" 2>/dev/null || true)"
    if [[ -n "$passwd_entry" ]]; then
        home="$(services_setup_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
    fi
    if [[ -n "$home" ]]; then
        printf '%s' "$home"
        return 0
    fi

    if [[ "$user" == "root" ]]; then
        printf '/root'
        return 0
    fi

    if [[ "$current_user" == "$user" ]]; then
        home="$(services_setup_sanitize_abs_nonroot_path "${HOME:-}" 2>/dev/null || true)"
        if [[ -n "$home" ]] && { [[ -z "$expected_home" ]] || [[ "$home" == "$expected_home" ]]; }; then
            printf '%s' "$home"
            return 0
        fi
    fi

    return 1
}

services_setup_validate_bin_dir_for_home() {
    local bin_dir="${1:-}"
    local base_home="${2:-}"
    local passwd_line=""
    local passwd_home=""
    local hinted_home=""

    bin_dir="$(services_setup_sanitize_abs_nonroot_path "$bin_dir" 2>/dev/null || true)"
    [[ -n "$bin_dir" ]] || return 1
    base_home="$(services_setup_sanitize_abs_nonroot_path "$base_home" 2>/dev/null || true)"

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
    hinted_home="$(services_setup_sanitize_abs_nonroot_path "$hinted_home" 2>/dev/null || true)"
    if [[ -n "$hinted_home" ]] && [[ -n "$base_home" ]] && [[ "$hinted_home" != "$base_home" ]]; then
        return 1
    fi

    while IFS= read -r passwd_line; do
        passwd_home="$(services_setup_passwd_home_from_entry "$passwd_line" 2>/dev/null || true)"
        [[ -n "$passwd_home" ]] || continue
        [[ -n "$base_home" && "$passwd_home" == "$base_home" ]] && continue
        if [[ "$bin_dir" == "$passwd_home" || "$bin_dir" == "$passwd_home/"* ]]; then
            return 1
        fi
    done < <(services_setup_getent_passwd_entry 2>/dev/null || true)

    printf '%s\n' "$bin_dir"
}

services_setup_target_home_has_acfs_data() {
    local home_dir="${1:-}"

    home_dir="$(services_setup_sanitize_abs_nonroot_path "$home_dir" 2>/dev/null || true)"
    [[ -n "$home_dir" ]] || return 1

    [[ -f "$home_dir/.acfs/state.json" ]] \
        || [[ -f "$home_dir/.acfs/VERSION" ]] \
        || [[ -f "$home_dir/.acfs/version" ]] \
        || { [[ -f "$home_dir/.acfs/scripts/services-setup.sh" ]] && [[ -d "$home_dir/.acfs/scripts/lib" ]]; }
}

BUN_BIN="${BUN_BIN:-}"

init_target_context() {
    local bun_bin_dir=""
    local current_user=""
    local explicit_target_home=""
    local resolved_target_home=""

    services_setup_validate_target_user "$TARGET_USER" || return 1

    explicit_target_home="$(services_setup_sanitize_abs_nonroot_path "${TARGET_HOME:-}" 2>/dev/null || true)"
    resolved_target_home="$(resolve_home_dir "$TARGET_USER" "$explicit_target_home" 2>/dev/null || true)"
    if [[ -n "$resolved_target_home" ]]; then
        TARGET_HOME="$resolved_target_home"
    elif [[ -n "$explicit_target_home" ]]; then
        current_user="$(services_setup_resolve_current_user 2>/dev/null || true)"
        if [[ -z "$current_user" ]] || [[ "$TARGET_USER" != "$current_user" ]]; then
            log_error "Unable to determine home directory for user: $TARGET_USER"
            return 1
        fi
        TARGET_HOME="$explicit_target_home"
    fi
    if [[ -z "${TARGET_HOME:-}" ]]; then
        log_error "Unable to determine home directory for user: $TARGET_USER"
        return 1
    fi
    export TARGET_HOME

    ACFS_HOME="$(services_setup_sanitize_abs_nonroot_path "${ACFS_HOME:-}" 2>/dev/null || true)"
    if [[ -n "$explicit_target_home" ]] && [[ "$explicit_target_home" != "$TARGET_HOME" ]]; then
        case "$ACFS_HOME" in
            "$explicit_target_home"|"$explicit_target_home"/*)
                ACFS_HOME="$TARGET_HOME/.acfs"
                ;;
        esac
    fi
    export ACFS_HOME

    ACFS_BIN_DIR="$(services_setup_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$TARGET_HOME" 2>/dev/null || true)"
    export ACFS_BIN_DIR

    # Validate saved intent before looking up or invoking any target-user tool.
    services_setup_load_module_selection || return 1

    if [[ -n "${BUN_BIN:-}" && -x "${BUN_BIN:-}" ]]; then
        bun_bin_dir="$(services_setup_validate_bin_dir_for_home "${BUN_BIN%/*}" "$TARGET_HOME" 2>/dev/null || true)"
        [[ -n "$bun_bin_dir" ]] || BUN_BIN=""
    fi

    if [[ -z "${BUN_BIN:-}" || ! -x "${BUN_BIN:-}" ]]; then
        BUN_BIN="$(find_user_bin "bun" 2>/dev/null || true)"
    fi
}

# Service status tracking
declare -gA SERVICE_STATUS=()

_SERVICES_SETUP_SELECTION_MODE=invalid
_SERVICES_SETUP_SELECTION_FILE=""
declare -ga _SERVICES_SETUP_SELECTED_MODULES=()

# Read the same target-bound checkpoint and catalogue as doctor/update. Loading
# the parser in a separate shell keeps its mutable installer globals out of this
# wizard. A corrupt/custom checkpoint must never become a legacy full install.
services_setup_load_module_selection() {
    _SERVICES_SETUP_SELECTION_MODE=invalid
    _SERVICES_SETUP_SELECTION_FILE=""
    _SERVICES_SETUP_SELECTED_MODULES=()
    local library="" catalog="" bash_bin="" parsed="" target_home=""
    local -a records=()

    services_setup_validate_target_user "${TARGET_USER:-}" || return 1
    target_home="$(services_setup_sanitize_abs_nonroot_path "${TARGET_HOME:-}" 2>/dev/null || true)"
    [[ -n "$target_home" && "$target_home" != *[[:cntrl:]]* ]] || {
        log_error "Cannot resolve the services setup installation owner."
        return 1
    }
    library="${ACFS_LIB_DIR:-$SCRIPT_DIR/lib}/state.sh"
    catalog="${library%/lib/state.sh}/generated/manifest_index.sh"
    bash_bin="$(services_setup_system_binary_path bash 2>/dev/null || true)"
    if [[ ! -r "$library" || -z "$bash_bin" ]]; then
        log_error "Cannot validate services setup selection; restore the complete ACFS runtime."
        return 1
    fi
    if ! parsed="$(PATH=/usr/bin:/bin "$bash_bin" --noprofile --norc -p -c '
        source "$1" --selection-only >/dev/null || exit 1
        declare -F state_get_launch_file >/dev/null &&
            declare -F state_load_module_selection >/dev/null &&
            declare -F state_validate_module_selection_catalog_file >/dev/null || exit 1
        ACFS_HOME="$5"
        ACFS_SYSTEM_STATE_FILE="$6"
        checkpoint="$(state_get_launch_file "$2" "$4")" || exit 1
        if [[ "$checkpoint" == "$2/.acfs/state.json" ]]; then
            state_load_module_selection "$checkpoint" "$2" "$3" allow-legacy-identity || exit 1
        else
            state_load_module_selection "$checkpoint" "$2" "$3" || exit 1
        fi
        state_validate_module_selection_catalog_file "$7" || exit 1
        # Keep the historical no-checkpoint launch behavior, without turning a
        # missing canonical file into an explicit custom policy for children.
        [[ -e "$checkpoint" ]] || checkpoint=""
        printf "%s\n" "$ACFS_STATE_SELECTION_MODE" "$checkpoint"
        if [[ "$ACFS_STATE_SELECTION_MODE" == scoped ]]; then
            printf "%s\n" "${ACFS_STATE_SELECTED_MODULES[@]}"
        fi
    ' _ "$library" "$target_home" "$TARGET_USER" "${ACFS_STATE_FILE:-}" \
        "${ACFS_HOME:-}" "${ACFS_SYSTEM_STATE_FILE:-}" "$catalog")"; then
        log_error "Saved services setup selection is invalid or belongs to another installation; no service probes or configuration changes were made."
        return 1
    fi
    mapfile -t records <<< "$parsed"
    case "${records[0]:-}" in
        legacy|scoped) _SERVICES_SETUP_SELECTION_MODE="${records[0]}" ;;
        *) return 1 ;;
    esac
    _SERVICES_SETUP_SELECTION_FILE="${records[1]:-}"
    _SERVICES_SETUP_SELECTED_MODULES=("${records[@]:2}")
}

services_setup_service_module() {
    case "${1:-}" in
        claude|codex|antigravity|gemini) printf 'agents.%s\n' "$1" ;;
        vercel|supabase|wrangler) printf 'cloud.%s\n' "$1" ;;
        postgres) printf '%s\n' db.postgres18 ;;
        dcg) printf '%s\n' stack.dcg ;;
        *) return 2 ;;
    esac
}

services_setup_service_is_selected() {
    local wanted="" module=""
    wanted="$(services_setup_service_module "${1:-}")" || return 2
    case "$_SERVICES_SETUP_SELECTION_MODE" in
        legacy) return 0 ;;
        scoped)
            for module in "${_SERVICES_SETUP_SELECTED_MODULES[@]}"; do
                [[ "$module" != "$wanted" ]] || return 0
            done
            return 1
            ;;
        *) return 2 ;;
    esac
}

# Re-read before each configuration action: a menu/status snapshot is advisory,
# not permission to configure a module removed from the saved scope meanwhile.
services_setup_require_selected_service() {
    local service="${1:-}"
    services_setup_load_module_selection || return 1
    if ! services_setup_service_is_selected "$service"; then
        log_error "Service '$service' is outside the saved installation selection; no configuration changes were made."
        return 1
    fi
}

# ============================================================
# Helper Functions
# ============================================================

# Run a command as target user
run_as_user() {
    local -a env_cmd=()
    local primary_bin_dir=""
    local env_bin=""
    local bash_bin=""
    local sh_bin=""
    local sudo_bin=""
    local runuser_bin=""
    local su_bin=""
    local target_home_for_cd=""
    local -a command_argv=()

    services_setup_validate_target_user "$TARGET_USER" || return 1

    env_bin="$(services_setup_system_binary_path env 2>/dev/null || true)"
    [[ -n "$env_bin" ]] || {
        log_error "Unable to locate env for target-user service setup command"
        return 1
    }
    bash_bin="$(services_setup_system_binary_path bash 2>/dev/null || true)"
    [[ -n "$bash_bin" ]] || {
        log_error "Unable to locate bash for target-user service setup command"
        return 1
    }
    sh_bin="$(services_setup_system_binary_path sh 2>/dev/null || true)"
    [[ -n "$sh_bin" ]] || {
        log_error "Unable to locate sh for target-user service setup command"
        return 1
    }

    primary_bin_dir="$(services_setup_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}" 2>/dev/null || true)"
    if [[ -z "$primary_bin_dir" ]] && [[ -n "${TARGET_HOME:-}" ]]; then
        primary_bin_dir="$TARGET_HOME/.local/bin"
    fi
    target_home_for_cd="$(services_setup_sanitize_abs_nonroot_path "${TARGET_HOME:-}" 2>/dev/null || true)"

    env_cmd=("$env_bin" "TARGET_USER=$TARGET_USER")
    [[ -n "${TARGET_HOME:-}" ]] && env_cmd+=("TARGET_HOME=$TARGET_HOME" "HOME=$TARGET_HOME")
    [[ -n "${ACFS_HOME:-}" ]] && env_cmd+=("ACFS_HOME=$ACFS_HOME")
    [[ -n "$primary_bin_dir" ]] && env_cmd+=("ACFS_BIN_DIR=$primary_bin_dir")
    # Carry the validated policy through sudo/runuser as well as same-user
    # launches; an explicit safe checkpoint must not fall back to a vibe file.
    [[ -z "${_SERVICES_SETUP_SELECTION_FILE:-}" ]] ||
        env_cmd+=("ACFS_STATE_FILE=$_SERVICES_SETUP_SELECTION_FILE")

    command_argv=("$@")
    if [[ ${#command_argv[@]} -gt 0 ]]; then
        case "${command_argv[0]}" in
            env)
                command_argv[0]="$env_bin"
                local env_command_index=1
                while [[ "$env_command_index" -lt "${#command_argv[@]}" ]]; do
                    case "${command_argv[env_command_index]}" in
                        *=*) ((env_command_index += 1)) ;;
                        --) ((env_command_index += 1)); break ;;
                        -*) break ;;
                        *) break ;;
                    esac
                done
                if [[ "$env_command_index" -lt "${#command_argv[@]}" ]]; then
                    case "${command_argv[env_command_index]}" in
                        env) command_argv[env_command_index]="$env_bin" ;;
                        bash) command_argv[env_command_index]="$bash_bin" ;;
                        sh) command_argv[env_command_index]="$sh_bin" ;;
                    esac
                fi
                ;;
            bash) command_argv[0]="$bash_bin" ;;
            sh) command_argv[0]="$sh_bin" ;;
        esac
    fi

    if [[ "$(services_setup_resolve_current_user 2>/dev/null || true)" == "$TARGET_USER" ]]; then
        if [[ -n "$target_home_for_cd" ]]; then
            (
                if ! cd "$target_home_for_cd"; then
                    log_error "Unable to enter target home for '$TARGET_USER': $target_home_for_cd"
                    exit 1
                fi
                "${env_cmd[@]}" "${command_argv[@]}"
            )
        else
            "${env_cmd[@]}" "${command_argv[@]}"
        fi
        return $?
    fi

    sudo_bin="$(services_setup_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        if [[ -n "$target_home_for_cd" ]]; then
            # shellcheck disable=SC2016  # $HOME/$@ expand inside sh -c.
            "$sudo_bin" -n -u "$TARGET_USER" -H "${env_cmd[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "${command_argv[@]}"
        else
            "$sudo_bin" -n -u "$TARGET_USER" -H "${env_cmd[@]}" "${command_argv[@]}"
        fi
        return $?
    fi
    
    runuser_bin="$(services_setup_system_binary_path runuser 2>/dev/null || true)"
    if [[ -n "$runuser_bin" ]]; then
        if [[ -n "$target_home_for_cd" ]]; then
            # shellcheck disable=SC2016  # $HOME/$@ expand inside sh -c.
            "$runuser_bin" -u "$TARGET_USER" -- "${env_cmd[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "${command_argv[@]}"
        else
            "$runuser_bin" -u "$TARGET_USER" -- "${env_cmd[@]}" "${command_argv[@]}"
        fi
        return $?
    fi

    su_bin="$(services_setup_system_binary_path su 2>/dev/null || true)"
    [[ -n "$su_bin" ]] || {
        log_error "Unable to locate sudo, runuser, or su for target-user service setup command"
        return 1
    }

    local -a quoted_cmd=()
    local arg=""
    if [[ -n "$target_home_for_cd" ]]; then
        command_argv=("$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "${command_argv[@]}")
    fi
    for arg in "${env_cmd[@]}" "${command_argv[@]}"; do
        quoted_cmd+=("$(printf '%q' "$arg")")
    done
    "$su_bin" "$TARGET_USER" -c "${quoted_cmd[*]}"
}

# Run a shell string as target user (use for pipelines/redirections).
run_as_user_shell() {
    local cmd="${1:-}"
    local -a env_cmd=()
    local primary_bin_dir=""
    local env_bin=""
    local bash_bin=""
    local sudo_bin=""
    local runuser_bin=""
    local su_bin=""
    local target_home_for_cd=""

    services_setup_validate_target_user "$TARGET_USER" || return 1

    env_bin="$(services_setup_system_binary_path env 2>/dev/null || true)"
    bash_bin="$(services_setup_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$env_bin" || -z "$bash_bin" ]]; then
        log_error "Unable to locate env or bash for target-user service setup shell command"
        return 1
    fi

    primary_bin_dir="$(services_setup_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}" 2>/dev/null || true)"
    if [[ -z "$primary_bin_dir" ]] && [[ -n "${TARGET_HOME:-}" ]]; then
        primary_bin_dir="$TARGET_HOME/.local/bin"
    fi
    target_home_for_cd="$(services_setup_sanitize_abs_nonroot_path "${TARGET_HOME:-}" 2>/dev/null || true)"

    env_cmd=("$env_bin" "TARGET_USER=$TARGET_USER")
    [[ -n "${TARGET_HOME:-}" ]] && env_cmd+=("TARGET_HOME=$TARGET_HOME" "HOME=$TARGET_HOME")
    [[ -n "${ACFS_HOME:-}" ]] && env_cmd+=("ACFS_HOME=$ACFS_HOME")
    [[ -n "$primary_bin_dir" ]] && env_cmd+=("ACFS_BIN_DIR=$primary_bin_dir")

    if [[ "$(services_setup_resolve_current_user 2>/dev/null || true)" == "$TARGET_USER" ]]; then
        if [[ -n "$target_home_for_cd" ]]; then
            (
                if ! cd "$target_home_for_cd"; then
                    log_error "Unable to enter target home for '$TARGET_USER': $target_home_for_cd"
                    exit 1
                fi
                "${env_cmd[@]}" "$bash_bin" -c "$cmd"
            )
        else
            "${env_cmd[@]}" "$bash_bin" -c "$cmd"
        fi
    elif sudo_bin="$(services_setup_system_binary_path sudo 2>/dev/null || true)" && [[ -n "$sudo_bin" ]]; then
        if [[ -n "$target_home_for_cd" ]]; then
            # shellcheck disable=SC2016  # $HOME/$@ expand inside bash -c.
            "$sudo_bin" -n -u "$TARGET_USER" -H "${env_cmd[@]}" "$bash_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "$bash_bin" -c "$cmd"
        else
            "$sudo_bin" -n -u "$TARGET_USER" -H "${env_cmd[@]}" "$bash_bin" -c "$cmd"
        fi
    elif runuser_bin="$(services_setup_system_binary_path runuser 2>/dev/null || true)" && [[ -n "$runuser_bin" ]]; then
        if [[ -n "$target_home_for_cd" ]]; then
            # shellcheck disable=SC2016  # $HOME/$@ expand inside bash -c.
            "$runuser_bin" -u "$TARGET_USER" -- "${env_cmd[@]}" "$bash_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "$bash_bin" -c "$cmd"
        else
            "$runuser_bin" -u "$TARGET_USER" -- "${env_cmd[@]}" "$bash_bin" -c "$cmd"
        fi
    else
        su_bin="$(services_setup_system_binary_path su 2>/dev/null || true)"
        [[ -n "$su_bin" ]] || {
            log_error "Unable to locate sudo, runuser, or su for target-user service setup shell command"
            return 1
        }

        local -a quoted_cmd=()
        local arg=""
        local -a shell_argv=("$bash_bin" "-c" "$cmd")
        if [[ -n "$target_home_for_cd" ]]; then
            shell_argv=("$bash_bin" "-c" 'cd "$HOME" || exit 1; exec "$@"' _ "${shell_argv[@]}")
        fi
        for arg in "${env_cmd[@]}" "${shell_argv[@]}"; do
            quoted_cmd+=("$(printf '%q' "$arg")")
        done
        "$su_bin" "$TARGET_USER" -c "${quoted_cmd[*]}"
    fi
}

# Check if a command exists in target user's PATH
# More robust than checking binary paths directly - respects user's PATH
user_command_exists() {
    local cmd="${1:-}"
    local primary_bin_dir=""

    [[ -n "$cmd" ]] || return 1
    case "$cmd" in
        .|..) return 1 ;;
        *[!A-Za-z0-9._+-]*) return 1 ;;
    esac

    primary_bin_dir="${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}"
    primary_bin_dir="$(services_setup_validate_bin_dir_for_home "$primary_bin_dir" "$TARGET_HOME" 2>/dev/null || true)"
    [[ -n "$primary_bin_dir" ]] || primary_bin_dir="$TARGET_HOME/.local/bin"
    local target_path_prefix="$primary_bin_dir:$TARGET_HOME/.local/bin:$TARGET_HOME/.acfs/bin:$TARGET_HOME/.cargo/bin:$TARGET_HOME/.bun/bin:$TARGET_HOME/.atuin/bin:$TARGET_HOME/go/bin"
    # Include common user install locations (bun/cargo/etc) even when running
    # via sudo, which may otherwise provide a restricted PATH.
    # shellcheck disable=SC2016  # $HOME/$PATH expand inside the target user's bash -c
    run_as_user env ACFS_TARGET_PATH_PREFIX="$target_path_prefix" bash -c \
        'export PATH="$ACFS_TARGET_PATH_PREFIX:$PATH"; command -v -- "$1" >/dev/null 2>&1' \
        _ "$cmd"
}

# Check if a file exists (from current user perspective)
# Used for checking config files in target user's home
user_file_exists() {
    local path="$1"
    [[ -f "$path" ]]
}

services_setup_normalize_config_value() {
    local value="${1-}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"

    if [[ ${#value} -ge 2 ]]; then
        local first_char="${value:0:1}"
        local last_char="${value: -1}"
        if [[ ( "$first_char" == '"' && "$last_char" == '"' ) || ( "$first_char" == "'" && "$last_char" == "'" ) ]]; then
            value="${value:1:${#value}-2}"
            value="${value#"${value%%[![:space:]]*}"}"
            value="${value%"${value##*[![:space:]]}"}"
        fi
    fi

    printf '%s\n' "$value"
}

services_setup_is_placeholder_secret() {
    local normalized=""
    normalized="$(services_setup_normalize_config_value "${1-}")"
    normalized="${normalized,,}"

    case "$normalized" in
        your-token-here|your_token_here|your-token|your_token|your_api_key|your-api-key|your_github_token|your_openai_api_key|your_claude_token|your_vercel_token|your_supabase_access_token|your_cloudflare_api_token|your_gemini_api_key|your-gemini-api-key|your_google_api_key|your_project_id|your_project_location|replace-me|change-me|changeme|"<token>"|"<api-key>"|"<secret>")
            return 0
            ;;
    esac

    return 1
}

services_setup_has_usable_secret() {
    local normalized=""
    normalized="$(services_setup_normalize_config_value "${1-}")"
    [[ -n "${normalized//[[:space:]]/}" && "${normalized,,}" != vault://* ]] && ! services_setup_is_placeholder_secret "$normalized"
}

# ACFS provenance annotation, not a URI accepted by provider CLIs or Vault.
# This parses metadata only. Never resolve a reference during diagnostics.
services_setup_vault_reference_state() {
    local value="" component="" location="" field=""
    local -a components=()
    value="$(services_setup_normalize_config_value "${1-}")"
    [[ "$value" == vault://* && ${#value} -le 2048 ]] || { printf 'unknown\n'; return; }
    location="${value#vault://}"; field="${location##*#}"; location="${location%#*}"
    [[ "$location" != "$field" && "$location" == */* && "$field" =~ ^[a-zA-Z0-9_.-]+$ && "$location" =~ ^[a-zA-Z0-9_.-]+(/[a-zA-Z0-9_.-]+)+$ ]] || { printf 'unknown\n'; return; }
    IFS=/ read -r -a components <<< "$location"
    components+=("$field")
    for component in "${components[@]}"; do
        if [[ "$component" == . || "$component" == .. ]] || services_setup_is_placeholder_secret "$component"; then
            printf 'unknown\n'; return
        fi
    done
    printf 'vault_backed\n'
}

json_file_has_usable_jq_value() {
    local path="${1:-}"
    local jq_expr="${2:-}"
    local candidate=""
    local jq_bin=""

    [[ -s "$path" ]] || return 1
    [[ -n "$jq_expr" ]] || return 1
    jq_bin="$(services_setup_system_binary_path jq 2>/dev/null || true)"
    [[ -n "$jq_bin" ]] || return 1

    while IFS= read -r candidate; do
        if services_setup_has_usable_secret "$candidate"; then
            return 0
        fi
    done < <("$jq_bin" -r "$jq_expr" "$path" 2>/dev/null || true)

    return 1
}

json_file_has_usable_string_key() {
    local path="${1:-}"
    shift || true

    [[ -s "$path" ]] || return 1

    local key=""
    local regex=""
    local line=""
    for key in "$@"; do
        [[ -n "$key" ]] || continue
        regex="\"${key}\"[[:space:]]*:[[:space:]]*\"([^\"]+)\""
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" =~ $regex ]] && services_setup_has_usable_secret "${BASH_REMATCH[1]}"; then
                return 0
            fi
        done < "$path"
    done

    return 1
}

file_has_usable_secret() {
    local path="${1:-}"
    local value=""

    [[ -f "$path" ]] || return 1
    value="$(cat "$path" 2>/dev/null || true)"
    services_setup_has_usable_secret "$value"
}

# Parse the actual TOML document, not shell assignments or partial regexes.
# Match base.system's isolated system TOML parser (tomli on Ubuntu 22.04).
# Tokens enter the parser only through stdin.
services_setup_wrangler_credentials_json() {
    local python_bin=""
    local candidate=""
    local parser_import='import importlib.util; parser = __import__("tomllib" if importlib.util.find_spec("tomllib") else "tomli")'
    for candidate in /usr/bin/python3 /usr/local/bin/python3 /opt/homebrew/bin/python3; do
        if [[ -f "$candidate" && -x "$candidate" ]] && "$candidate" -I -c "$parser_import" >/dev/null 2>&1; then
            python_bin="$candidate"; break
        fi
    done
    [[ -n "$python_bin" ]] || return 1
    "$python_bin" -I -c "$parser_import"'
import datetime, json, re, sys
data = parser.loads(sys.stdin.read())
def reject_nul(value):
    if isinstance(value, str) and "\x00" in value:
        raise ValueError("invalid credential bytes")
    if isinstance(value, dict):
        for item in value.values(): reject_nul(item)
    if isinstance(value, list):
        for item in value: reject_nul(item)
reject_nul(data)
expiry = data.get("expiration_time")
stamp = 0
if expiry is not None:
    stamp = "invalid"
    if isinstance(expiry, str) and re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,6})?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])", expiry):
        try:
            parsed = datetime.datetime.fromisoformat(expiry.replace("Z", "+00:00"))
            stamp = int(parsed.timestamp() * 1000)
        except (ValueError, OverflowError):
            pass
print(json.dumps({"oauth_token":data.get("oauth_token"), "refresh_token":data.get("refresh_token"), "expiresAt":stamp, "api_token":data.get("api_token")}))
' 2>/dev/null
}

# JWT payload expiry is unverified local metadata, never signature/auth proof.
services_setup_jwt_expiry() {
    local candidate="$1" jq_bin="$2"
    printf '%s' "$candidate" | "$jq_bin" -Rsr '
        split(".") as $parts
        | if ($parts | length) != 3 then "unknown"
          elif any($parts[]; length == 0 or (test("^[A-Za-z0-9_-]+$") | not)) then "invalid"
          else ($parts[1] | gsub("-";"+") | gsub("_";"/") | @base64d) as $payload
          | ($payload | @base64 | gsub("=+$";"") | gsub("\\+";"-") | gsub("/";"_")) as $encoded
          | if $encoded != $parts[1] then "invalid" else ($payload | fromjson) as $claims
          | if ($claims | type) != "object" or any($claims | .. | strings; index("\u0000")) then "invalid"
            elif $claims.exp == null then "unknown"
            elif ($claims.exp | type) != "number" then "invalid"
            elif $claims.exp < 0 or $claims.exp > 253402300799 or ($claims.exp | floor) != $claims.exp then "invalid"
            elif $claims.exp <= now then "expired" else "not_expired" end
          end
          end
    ' 2>/dev/null
}

# Emit metadata only. These states describe stored candidate credentials;
# they never assert that a provider accepts them or that OAuth can refresh.
services_setup_credential_file_state() {
    local path="$1" expression="$2" jq_bin="$3" oauth_format="${4:-none}"
    local candidate="" values="" contents="" size="" head_bin="" wc_bin="" placeholder=false
    local access="" refresh="" expiration="" encoded_contents=""
    [[ -f "$path" ]] || { printf 'missing\n'; return; }
    [[ -r "$path" ]] || { printf 'unknown\n'; return; }
    [[ -s "$path" ]] || { printf 'missing\n'; return; }
    [[ "$expression" != unsupported ]] || { printf 'unknown\n'; return; }
    head_bin="$(services_setup_system_binary_path head 2>/dev/null || true)"
    wc_bin="$(services_setup_system_binary_path wc 2>/dev/null || true)"
    [[ -n "$head_bin" && -n "$wc_bin" ]] || { printf 'unknown\n'; return; }
    # Capture once, including trailing newlines. A sentinel prevents command
    # substitution trimming them before we count the actual captured bytes.
    # Separate size/read operations let a producer replace the file in between.
    # JSON-encode the bounded bytes before Bash can silently strip NULs.
    encoded_contents="$(
        set -o pipefail
        "$head_bin" -c 1048577 -- "$path" 2>/dev/null | "$jq_bin" -Rs '
            if index("\u0000") then error("invalid credential bytes") else . end
        ' 2>/dev/null
    )" || { printf 'unknown\n'; return; }
    contents="$(printf '%s' "$encoded_contents" | "$jq_bin" -rj '.' && printf '.')" || { printf 'unknown\n'; return; }
    contents="${contents%.}"
    size="$(printf '%s' "$contents" | "$wc_bin" -c)" || { printf 'unknown\n'; return; }
    [[ "$size" =~ ^[[:space:]]*([0-9]+)[[:space:]]*$ ]] || { printf 'unknown\n'; return; }
    (( BASH_REMATCH[1] <= 1048576 )) || { printf 'unknown\n'; return; }
    if [[ "$oauth_format" == wrangler ]]; then
        contents="$(printf '%s' "$contents" | services_setup_wrangler_credentials_json)" || { printf 'unknown\n'; return; }
    fi
    if [[ "$expression" == plaintext ]]; then
        candidate="$contents"
        if [[ "$(services_setup_normalize_config_value "$candidate")" == [vV][aA][uU][lL][tT]://* ]]; then services_setup_vault_reference_state "$candidate"
        elif services_setup_has_usable_secret "$candidate"; then printf 'file_configured\n'
        elif services_setup_is_placeholder_secret "$candidate"; then printf 'placeholder\n'
        else printf 'missing\n'; fi
        return
    fi
    printf '%s' "$contents" | "$jq_bin" -es 'length == 1 and (.[0] | type == "object") and
        all(.[0] | .. | strings; index("\u0000") | not)' >/dev/null 2>&1 || { printf 'unknown\n'; return; }
    if [[ "$oauth_format" == claude || "$oauth_format" == gemini || "$oauth_format" == vercel || "$oauth_format" == wrangler ]]; then
        # Read fields from the same captured JSON snapshot. Millisecond expiry
        # metadata is passive evidence only; refresh token presence proves no
        # provider acceptance or refreshability. Never print either token.
        access="$(printf '%s' "$contents" | "$jq_bin" -r --arg format "$oauth_format" '
            if $format == "claude" then .claudeAiOauth.accessToken
            elif $format == "vercel" then .token
            elif $format == "wrangler" then .oauth_token else .access_token end
            | if . == null then "" elif type == "string" then . else error("invalid token type") end
        ' 2>/dev/null)" || { printf 'unknown\n'; return; }
        refresh="$(printf '%s' "$contents" | "$jq_bin" -r --arg format "$oauth_format" '
            if $format == "claude" then .claudeAiOauth.refreshToken
            elif $format == "vercel" then .refreshToken else .refresh_token end
            | if . == null then "" elif type == "string" then . else error("invalid token type") end
        ' 2>/dev/null)" || { printf 'unknown\n'; return; }
        expiration="$(printf '%s' "$contents" | "$jq_bin" -r --arg format "$oauth_format" '
            (if $format == "claude" then .claudeAiOauth.expiresAt
             elif $format == "vercel" or $format == "wrangler" then .expiresAt else .expiry_date end) as $expiry
            | (if $format == "vercel" then 1 else 1000 end) as $scale
            | if $expiry == null then "unknown"
              elif ($expiry | type) != "number" then "invalid"
              elif $expiry < 0 or $expiry > (253402300800 * $scale - 1) or ($expiry | floor) != $expiry then "invalid"
              elif $expiry <= (now * $scale) then "expired" else "not_expired" end
        ' 2>/dev/null)" || { printf 'unknown\n'; return; }
        if [[ "$(services_setup_normalize_config_value "$access")" == [vV][aA][uU][lL][tT]://* ]]; then
            services_setup_vault_reference_state "$access"
        elif services_setup_has_usable_secret "$access"; then
            case "$expiration" in
                invalid) printf 'unknown\n' ;;
                expired) printf 'expired\n' ;;
                *) printf 'file_configured\n' ;;
            esac
        elif services_setup_is_placeholder_secret "$access"; then
            printf 'placeholder\n'
        elif [[ "$(services_setup_normalize_config_value "$refresh")" == [vV][aA][uU][lL][tT]://* ]]; then
            services_setup_vault_reference_state "$refresh"
        elif services_setup_has_usable_secret "$refresh"; then
            if [[ "$expiration" == invalid ]]; then printf 'unknown\n'; else printf 'refresh_required\n'; fi
        elif services_setup_is_placeholder_secret "$refresh"; then
            printf 'placeholder\n'
        else
            if [[ "$oauth_format" == wrangler ]] && printf '%s' "$contents" | "$jq_bin" -e '.api_token != null' >/dev/null; then
                printf 'unknown\n'
            else printf 'missing\n'; fi
        fi
        return
    fi
    # Keep each string encoded until extraction; embedded LF must not turn one
    # invalid reference into multiple apparently usable candidate tokens.
    values="$(printf '%s' "$contents" | "$jq_bin" -c "[$expression]" 2>/dev/null)" || { printf 'unknown\n'; return; }
    while IFS= read -r encoded_contents; do
        if [[ "$oauth_format" == codex ]]; then
            candidate="$(printf '%s' "$encoded_contents" | "$jq_bin" -rj '.value')" || { printf 'unknown\n'; return; }
        else
            candidate="$(printf '%s' "$encoded_contents" | "$jq_bin" -rj '.')" || { printf 'unknown\n'; return; }
        fi
        if [[ "$(services_setup_normalize_config_value "$candidate")" == [vV][aA][uU][lL][tT]://* ]]; then services_setup_vault_reference_state "$candidate"; return; fi
        if services_setup_has_usable_secret "$candidate"; then
            if [[ "$oauth_format" == codex ]] && printf '%s' "$encoded_contents" | "$jq_bin" -e '.oauth == true' >/dev/null; then
                expiration="$(services_setup_jwt_expiry "$candidate" "$jq_bin")" || { printf 'unknown\n'; return; }
                case "$expiration" in invalid) printf 'unknown\n'; return ;; expired) printf 'expired\n'; return ;; esac
            fi
            printf 'file_configured\n'; return
        fi
        if services_setup_is_placeholder_secret "$candidate"; then placeholder=true; fi
    done < <(printf '%s' "$values" | "$jq_bin" -c '.[]')
    if [[ "$oauth_format" == codex ]]; then
        if [[ "$placeholder" == true ]]; then printf 'placeholder\n'; return; fi
        refresh="$(printf '%s' "$contents" | "$jq_bin" -r '.tokens.refresh_token | if . == null then "" elif type == "string" then . else error("invalid token type") end' 2>/dev/null)" || { printf 'unknown\n'; return; }
        if [[ "$(services_setup_normalize_config_value "$refresh")" == [vV][aA][uU][lL][tT]://* ]]; then services_setup_vault_reference_state "$refresh"; return; fi
        if services_setup_has_usable_secret "$refresh"; then printf 'refresh_required\n'; return; fi
        if services_setup_is_placeholder_secret "$refresh"; then placeholder=true; fi
    fi
    if [[ "$placeholder" == true ]]; then printf 'placeholder\n'; else printf 'missing\n'; fi
}

services_setup_credential_status_json() (
    # A subshell preserves the caller's tracing options without tracing values.
    set +x
    local jq_bin="" service="" env_name="" value="" state="" source=""
    local requirement="" file_state="" required="" vault_env="" codex_home="" antigravity_home="" vercel_home="" wrangler_home="" config_home_default="" uname_bin="" i=0 unmet=0
    local -a services=(claude codex antigravity gemini vercel supabase wrangler) env_names=() candidates=() records=()
    # Doctor may further narrow this inventory. Explicit requirements never
    # authorize reading credentials for a service outside the saved selection.
    if (( $# )); then
        services=("$@")
    fi
    if ! services_setup_load_module_selection; then
        printf '%s\n' '{"schema_version":1,"kind":"acfs.credential_status","status":"error","error":"module_selection_unavailable","read_only":true}'
        return 2
    fi
    for required in "${SERVICES_SETUP_REQUIRED[@]}"; do
        if ! services_setup_service_is_selected "$required"; then
            printf '%s\n' '{"schema_version":1,"kind":"acfs.credential_status","status":"error","error":"required_service_outside_selection","read_only":true}'
            return 2
        fi
    done
    local -a selected_services=()
    local selection_status=0
    for service in "${services[@]}"; do
        selection_status=0
        services_setup_service_is_selected "$service" || selection_status=$?
        case "$selection_status" in
            0) selected_services+=("$service") ;;
            1) ;;
            *) return 2 ;;
        esac
    done
    services=("${selected_services[@]}")
    jq_bin="$(services_setup_system_binary_path jq 2>/dev/null || true)"
    if [[ -z "$jq_bin" ]]; then
        printf '%s\n' '{"schema_version":1,"kind":"acfs.credential_status","status":"error","error":"jq_unavailable","read_only":true}'
        return 2
    fi
    vercel_home="$(services_setup_sanitize_abs_nonroot_path "${XDG_DATA_HOME:-}" 2>/dev/null || true)"
    vercel_home="${vercel_home:-$TARGET_HOME/.local/share}/com.vercel.cli"
    config_home_default="$TARGET_HOME/.config"
    uname_bin="$(services_setup_system_binary_path uname 2>/dev/null || true)"
    if [[ -n "$uname_bin" && "$("$uname_bin" -s)" == Darwin ]]; then
        vercel_home="$TARGET_HOME/Library/Application Support/com.vercel.cli"
        config_home_default="$TARGET_HOME/Library/Preferences"
    fi
    wrangler_home="$(services_setup_sanitize_abs_nonroot_path "${XDG_CONFIG_HOME:-}" 2>/dev/null || true)"
    wrangler_home="${wrangler_home:-$config_home_default}/.wrangler"
    [[ ! -d "$TARGET_HOME/.wrangler" ]] || wrangler_home="$TARGET_HOME/.wrangler"
    for service in "${services[@]}"; do
        case "$service" in
            claude) env_names=(ANTHROPIC_API_KEY); candidates=("$TARGET_HOME/.claude/.credentials.json" '' claude) ;;
            codex)
                env_names=(OPENAI_API_KEY)
                codex_home="${CODEX_HOME:-$TARGET_HOME/.codex}"
                candidates=("$codex_home/auth.json" '[{value:.tokens.access_token,oauth:true},{value:.access_token,oauth:true},{value:.accessToken,oauth:true},{value:.OPENAI_API_KEY,oauth:false}] | .[] | select(.value | type == "string")' codex)
                ;;
            antigravity)
                # The locked AGY profile uses its own opaque OAuth token, not
                # Gemini CLI's OAuth JSON or a Gemini/OpenAI API-key export.
                env_names=()
                antigravity_home="${ANTIGRAVITY_HOME:-$TARGET_HOME/.gemini/antigravity-cli}"
                candidates=("$antigravity_home/antigravity-oauth-token" plaintext none)
                ;;
            gemini) env_names=(GEMINI_API_KEY GOOGLE_API_KEY); candidates=("$TARGET_HOME/.gemini/oauth_creds.json" '' gemini) ;;
            vercel) env_names=(VERCEL_TOKEN); candidates=("$vercel_home/auth.json" '' vercel "$TARGET_HOME/.config/vercel/auth.json" '' vercel "$TARGET_HOME/.vercel/auth.json" '' vercel "$TARGET_HOME/.now/auth.json" '' vercel) ;;
            supabase) env_names=(SUPABASE_ACCESS_TOKEN); candidates=("$TARGET_HOME/.supabase/access-token" plaintext none "$TARGET_HOME/.config/supabase/access-token" plaintext none) ;;
            wrangler) env_names=(CLOUDFLARE_API_TOKEN); candidates=("$wrangler_home/config/default.toml" '' wrangler) ;;
            *) return 2 ;;
        esac
        state=missing; source=none; requirement=optional
        for required in "${SERVICES_SETUP_REQUIRED[@]}"; do
            [[ "$required" != "$service" ]] || requirement=required
        done
        for env_name in "${env_names[@]}"; do
            value="${!env_name-}"
            [[ -n "${value//[[:space:]]/}" ]] || continue
            source=environment
            if [[ "$(services_setup_normalize_config_value "$value")" == [vV][aA][uU][lL][tT]://* ]]; then
                state="$(services_setup_vault_reference_state "$value")"; source=vault
            elif services_setup_has_usable_secret "$value"; then state=shell_configured
            elif services_setup_is_placeholder_secret "$value"; then state=placeholder
            else state=missing; fi
            break
        done
        if [[ "$source" == none ]]; then
            vault_env="ACFS_${service^^}_VAULT_REF"; value="${!vault_env-}"
            if [[ -n "${value//[[:space:]]/}" ]]; then
                state="$(services_setup_vault_reference_state "$value")"; source=vault
            fi
        fi
        if [[ "$source" == none ]]; then
            for ((i = 0; i < ${#candidates[@]}; i += 3)); do
                file_state="$(services_setup_credential_file_state "${candidates[i]}" "${candidates[i+1]}" "$jq_bin" "${candidates[i+2]}")"
                if [[ "$file_state" != missing ]]; then state="$file_state"; source="file"; break; fi
            done
        fi
        [[ "$state" != vault_backed ]] || source=vault
        value=""
        if [[ "$requirement" == required && "$state" != shell_configured && "$state" != file_configured ]]; then
            unmet=$((unmet + 1))
        fi
        records+=("$("$jq_bin" -cn --arg service "$service" --arg state "$state" --arg source "$source" --arg requirement "$requirement" \
            '{service:$service,state:$state,source:$source,requirement:$requirement,authentication:"unverified",remediation:(if $state == "placeholder" then "replace_or_unset_placeholder" elif $state == "unknown" then "inspect_local_config" elif $state == "vault_backed" then "resolve_vault_reference" elif $state == "expired" or $state == "refresh_required" then "refresh_or_reauthenticate" elif $state == "missing" then "configure_when_needed" else "validate_before_use" end)}')")
    done
    printf '%s\n' "${records[@]}" | "$jq_bin" -s --argjson unmet "$unmet" \
        '{schema_version:1,kind:"acfs.credential_status",status:(if $unmet > 0 then "warn" else "pass" end),read_only:true,services:.,summary:{required_unmet:$unmet},safety:{raw_secret_values_printed:false,files_mutated:false,provider_validation_performed:false}}'
    [[ "$unmet" == 0 ]]
)

claude_settings_has_command_hook() {
    local settings_file="${1:-}"
    local command_pattern="${2:-}"
    local jq_bin=""

    [[ -n "$settings_file" && -n "$command_pattern" ]] || return 1
    [[ -f "$settings_file" && -s "$settings_file" ]] || return 1
    jq_bin="$(services_setup_system_binary_path jq 2>/dev/null || true)"
    [[ -n "$jq_bin" ]] || return 1

    "$jq_bin" -e --arg pattern "$command_pattern" '
      def command_hook_matches:
        type == "object"
        and ((.type? // "command") == "command")
        and ((.command? // "") | strings | test($pattern));
      def event_entry_matches:
        if type == "object" and (.hooks? | type) == "array" then
          any(.hooks[]?; command_hook_matches)
        else
          command_hook_matches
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

# Check if a directory exists and is non-empty
user_dir_has_content() {
    local path="$1"
    [[ -d "$path" && -n "$(ls -A "$path" 2>/dev/null)" ]]
}

find_user_bin() {
    local name="${1:-}"
    local primary_bin_dir=""

    [[ -n "$name" ]] || return 1
    case "$name" in
        .|..) return 1 ;;
        *[!A-Za-z0-9._+-]*) return 1 ;;
    esac

    primary_bin_dir="${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}"
    primary_bin_dir="$(services_setup_validate_bin_dir_for_home "$primary_bin_dir" "$TARGET_HOME" 2>/dev/null || true)"
    [[ -n "$primary_bin_dir" ]] || primary_bin_dir="$TARGET_HOME/.local/bin"

    local candidates=(
        "$primary_bin_dir/$name"
        "$TARGET_HOME/.local/bin/$name"
        "$TARGET_HOME/.acfs/bin/$name"
        "$TARGET_HOME/.cargo/bin/$name"
        "$TARGET_HOME/.bun/bin/$name"
        "$TARGET_HOME/.atuin/bin/$name"
        "/usr/local/bin/$name"
        "/usr/local/sbin/$name"
        "/usr/bin/$name"
        "/bin/$name"
        "/snap/bin/$name"
    )

    local candidate
    for candidate in "${candidates[@]}"; do
        if [[ -x "$candidate" ]]; then
            printf '%s' "$candidate"
            return 0
        fi
    done

    return 1
}

dcg_hook_registered() {
    local settings_file="$TARGET_HOME/.claude/settings.json"
    local alt_settings_file="$TARGET_HOME/.config/claude/settings.json"
    local dcg_command_pattern='(^|[[:space:]/"\x27;&|()<>])dcg([[:space:]"\x27;&|()<>]|$)'

    if claude_settings_has_command_hook "$settings_file" "$dcg_command_pattern"; then
        return 0
    fi

    if claude_settings_has_command_hook "$alt_settings_file" "$dcg_command_pattern"; then
        return 0
    fi

    return 1
}

select_dcg_packs() {
    local -a options=(
        "database.postgresql (PostgreSQL guard pack)"
        "kubernetes (kubectl + cluster safety)"
        "cloud.aws (AWS CLI guard pack)"
    )

    local selected_lines=""

    if [[ "$HAS_GUM" == "true" ]]; then
        if [[ -r /dev/tty ]]; then
            selected_lines=$(gum choose --no-limit \
                --header "Select additional DCG packs (space to toggle, enter to confirm)" \
                --cursor.foreground "$ACFS_ACCENT" \
                --selected.foreground "$ACFS_SUCCESS" \
                "${options[@]}" < /dev/tty) || true
        elif [[ -t 0 ]]; then
            selected_lines=$(gum choose --no-limit \
                --header "Select additional DCG packs (space to toggle, enter to confirm)" \
                --cursor.foreground "$ACFS_ACCENT" \
                --selected.foreground "$ACFS_SUCCESS" \
                "${options[@]}") || true
        else
            echo "ERROR: --yes is required when no TTY is available" >&2
            return 1
        fi
    else
        echo "Select additional DCG packs (enter numbers separated by spaces, or 'all')"
        local input=""
        if [[ -t 0 ]]; then
            read -r -p "Select: " input
        elif [[ -r /dev/tty ]]; then
            read -r -p "Select: " input < /dev/tty
        else
            echo "ERROR: --yes is required when no TTY is available" >&2
            return 1
        fi

        if [[ "$input" == "all" ]]; then
            for opt in "${options[@]}"; do
                selected_lines+="${opt}"$'\n'
            done
        else
            local user_input=""
            for num in $input; do
                if [[ "$num" =~ ^[0-9]+$ ]] && [[ "$num" -ge 1 ]] && [[ "$num" -le "${#options[@]}" ]]; then
                    user_input+="$num "
                fi
            done
            selected_lines=""
            for num in $user_input; do
                if [[ "$num" =~ ^[0-9]+$ ]] && [[ "$num" -ge 1 ]] && [[ "$num" -le "${#options[@]}" ]]; then
                    selected_lines+="${options[$((10#$num - 1))]}"$'\n'
                fi
            done
        fi
    fi

    local -a packs=()
    local line
    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        packs+=("${line%% *}")
    done <<< "$selected_lines"

    printf '%s' "${packs[*]}"
}

remove_dcg_hook_from_settings() {
    local settings_file="$1"
    local dirname_bin=""
    local jq_bin=""
    local mktemp_bin=""
    local mv_bin=""
    local rm_bin=""
    local tee_bin=""

    if [[ -L "$settings_file" ]]; then
        gum_warn "Skipping DCG hook cleanup (symlink): $settings_file"
        return 1
    fi

    dirname_bin="$(services_setup_system_binary_path dirname 2>/dev/null || true)"
    jq_bin="$(services_setup_system_binary_path jq 2>/dev/null || true)"
    mktemp_bin="$(services_setup_system_binary_path mktemp 2>/dev/null || true)"
    mv_bin="$(services_setup_system_binary_path mv 2>/dev/null || true)"
    rm_bin="$(services_setup_system_binary_path rm 2>/dev/null || true)"
    tee_bin="$(services_setup_system_binary_path tee 2>/dev/null || true)"
    if [[ -z "$dirname_bin" || -z "$jq_bin" || -z "$mktemp_bin" || -z "$mv_bin" || -z "$rm_bin" || -z "$tee_bin" ]]; then
        gum_warn "Required system helper not available; cannot remove DCG hook automatically"
        gum_detail "Remove the dcg hook entry from: $settings_file"
        return 1
    fi

    local settings_dir
    settings_dir="$("$dirname_bin" "$settings_file")"

    local tmp
    tmp="$(run_as_user "$mktemp_bin" "${settings_dir}/.acfs_dcg_cleanup.XXXXXX" 2>/dev/null || true)"
    if [[ -z "$tmp" ]]; then
        gum_warn "Could not update $settings_file (mktemp failed)"
        return 1
    fi

    # Anchored: a bare `test("dcg")` also removed user hooks whose command
    # merely contained the substring (e.g. ~/scripts/dcg_notify.sh).
    local dcg_command_pattern='(^|[[:space:]/"\x27;&|()<>])dcg([[:space:]"\x27;&|()<>]|$)'
    local jq_program
    IFS= read -r -d '' jq_program <<'JQ' || true
def strip_dcg:
  if (type == "object" and has("hooks") and (.hooks | type) == "array") then
    .hooks |= [ .[]? | select(.type != "command" or ((.command // "") | test($dcg_re) | not)) ] |
    select((.hooks | length) > 0)
  else
    select(.type != "command" or ((.command // "") | test($dcg_re) | not))
  end;

.hooks = (.hooks // {}) |
if (.hooks.PreToolUse | type) != "array" then
  .hooks.PreToolUse = []
else
  .hooks.PreToolUse = [
    .hooks.PreToolUse[]?
    | strip_dcg
  ]
end
JQ

    if run_as_user "$jq_bin" --arg dcg_re "$dcg_command_pattern" "$jq_program" "$settings_file" 2>/dev/null | run_as_user "$tee_bin" "$tmp" >/dev/null; then
        run_as_user "$mv_bin" -- "$tmp" "$settings_file" 2>/dev/null || {
            run_as_user "$rm_bin" -f -- "$tmp" 2>/dev/null || true
            gum_warn "Could not update $settings_file (mv failed)"
            return 1
        }
    else
        run_as_user "$rm_bin" -f -- "$tmp" 2>/dev/null || true
        gum_warn "Could not update $settings_file (invalid JSON?)"
        return 1
    fi

    return 0
}

cleanup_stale_dcg_hook() {
    if user_command_exists dcg; then
        return 0
    fi

    if ! dcg_hook_registered; then
        return 0
    fi

    gum_warn "DCG hook registered but dcg binary is missing"
    gum_detail "You can reinstall DCG or remove the hook registration."

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" ]]; then
        gum_detail "Skipping cleanup (noninteractive)"
        return 0
    fi

    if ! gum_confirm "Remove stale DCG hook from Claude settings?"; then
        gum_warn "Skipped removing DCG hook"
        return 0
    fi

    local cleaned_any="false"
    local settings_file=""
    local settings_files=(
        "$TARGET_HOME/.claude/settings.json"
        "$TARGET_HOME/.config/claude/settings.json"
    )

    for settings_file in "${settings_files[@]}"; do
        if [[ -f "$settings_file" ]]; then
            if remove_dcg_hook_from_settings "$settings_file"; then
                cleaned_any="true"
                gum_success "Removed DCG hook from $settings_file"
            fi
        fi
    done

    if [[ "$cleaned_any" != "true" ]]; then
        gum_warn "No DCG hook entries removed"
    fi
}

# ============================================================
# Status Check Functions
# ============================================================

check_claude_status() {
    local claude_bin
    claude_bin="$(find_user_bin "claude" 2>/dev/null || true)"

    if [[ -z "$claude_bin" || ! -x "$claude_bin" ]]; then
        SERVICE_STATUS[claude]="not_installed"
        return
    fi

    if json_file_has_usable_jq_value \
        "$TARGET_HOME/.claude/.credentials.json" \
        '.claudeAiOauth.accessToken // empty | strings' || \
       { ! services_setup_system_binary_path jq >/dev/null 2>&1 && json_file_has_usable_string_key "$TARGET_HOME/.claude/.credentials.json" "accessToken"; }; then
        SERVICE_STATUS[claude]="configured"
    else
        SERVICE_STATUS[claude]="installed"
    fi
}

check_codex_status() {
    local codex_bin
    codex_bin="$(find_user_bin "codex" 2>/dev/null || true)"

    if [[ -z "$codex_bin" || ! -x "$codex_bin" ]]; then
        SERVICE_STATUS[codex]="not_installed"
        return
    fi

    if json_file_has_usable_jq_value \
        "$TARGET_HOME/.codex/auth.json" \
        '[.tokens.access_token, .access_token, .accessToken, .OPENAI_API_KEY] | .[]? | strings' || \
       { ! services_setup_system_binary_path jq >/dev/null 2>&1 && json_file_has_usable_string_key "$TARGET_HOME/.codex/auth.json" "access_token" "accessToken" "OPENAI_API_KEY"; }; then
        SERVICE_STATUS[codex]="configured"
    else
        SERVICE_STATUS[codex]="installed"
    fi
}

check_antigravity_status() {
    local agy_bin="" jq_bin="" metadata=""
    agy_bin="$(find_user_bin "agy" 2>/dev/null || true)"
    if [[ -z "$agy_bin" || ! -x "$agy_bin" ]]; then
        SERVICE_STATUS[antigravity]="not_installed"
        return
    fi

    SERVICE_STATUS[antigravity]="installed"
    jq_bin="$(services_setup_system_binary_path jq 2>/dev/null || true)"
    # Reuse the bounded, trace-safe snapshot instead of reading token bytes
    # into this interactive caller. Presence is never provider acceptance.
    if [[ -n "$jq_bin" ]] && metadata="$(services_setup_credential_status_json antigravity)" &&
        printf '%s' "$metadata" | "$jq_bin" -e 'any(.services[];
            .service == "antigravity" and .state == "file_configured")' >/dev/null; then
        SERVICE_STATUS[antigravity]="configured"
    fi
}

check_gemini_status() {
    local gemini_bin
    gemini_bin="$(find_user_bin "gemini" 2>/dev/null || true)"

    if [[ -z "$gemini_bin" || ! -x "$gemini_bin" ]]; then
        SERVICE_STATUS[gemini]="not_installed"
        return
    fi

    # Check for real Gemini OAuth state, not just a leftover or blank artifact.
    if json_file_has_usable_jq_value \
        "$TARGET_HOME/.gemini/google_accounts.json" \
        '.active // empty | strings' || \
       { ! services_setup_system_binary_path jq >/dev/null 2>&1 && json_file_has_usable_string_key "$TARGET_HOME/.gemini/google_accounts.json" "active"; } || \
       json_file_has_usable_jq_value \
        "$TARGET_HOME/.gemini/oauth_creds.json" \
        '[.access_token, .refresh_token] | .[]? | strings' || \
       { ! services_setup_system_binary_path jq >/dev/null 2>&1 && json_file_has_usable_string_key "$TARGET_HOME/.gemini/oauth_creds.json" "access_token" "refresh_token"; }; then
        SERVICE_STATUS[gemini]="configured"
    else
        SERVICE_STATUS[gemini]="installed"
    fi
}

check_vercel_status() {
    local vercel_bin
    vercel_bin="$(find_user_bin "vercel" 2>/dev/null || true)"

    if [[ -z "$vercel_bin" || ! -x "$vercel_bin" ]]; then
        SERVICE_STATUS[vercel]="not_installed"
        return
    fi

    # Check if logged in by looking for a usable auth token.
    if services_setup_has_usable_secret "${VERCEL_TOKEN:-}" || \
       json_file_has_usable_jq_value "$TARGET_HOME/.config/vercel/auth.json" '.token // empty | strings' || \
       json_file_has_usable_jq_value "$TARGET_HOME/.vercel/auth.json" '.token // empty | strings' || \
       { ! services_setup_system_binary_path jq >/dev/null 2>&1 && json_file_has_usable_string_key "$TARGET_HOME/.config/vercel/auth.json" "token"; } || \
       { ! services_setup_system_binary_path jq >/dev/null 2>&1 && json_file_has_usable_string_key "$TARGET_HOME/.vercel/auth.json" "token"; }; then
        SERVICE_STATUS[vercel]="configured"
    else
        SERVICE_STATUS[vercel]="installed"
    fi
}

check_supabase_status() {
    local supabase_bin
    supabase_bin="$(find_user_bin "supabase" 2>/dev/null || true)"

    if [[ -z "$supabase_bin" || ! -x "$supabase_bin" ]]; then
        SERVICE_STATUS[supabase]="not_installed"
        return
    fi

    # Check for access token
    if services_setup_has_usable_secret "${SUPABASE_ACCESS_TOKEN:-}"; then
        SERVICE_STATUS[supabase]="configured"
    elif file_has_usable_secret "$TARGET_HOME/.supabase/access-token" || \
         file_has_usable_secret "$TARGET_HOME/.config/supabase/access-token"; then
        SERVICE_STATUS[supabase]="configured"
    else
        SERVICE_STATUS[supabase]="installed"
    fi
}

check_wrangler_status() {
    local wrangler_bin
    local bash_bin=""
    wrangler_bin="$(find_user_bin "wrangler" 2>/dev/null || true)"

    if [[ -z "$wrangler_bin" || ! -x "$wrangler_bin" ]]; then
        SERVICE_STATUS[wrangler]="not_installed"
        return
    fi

    if run_as_user "$wrangler_bin" whoami >/dev/null 2>&1; then
        SERVICE_STATUS[wrangler]="configured"
    elif services_setup_has_usable_secret "${CLOUDFLARE_API_TOKEN:-}"; then
        bash_bin="$(services_setup_system_binary_path bash 2>/dev/null || true)"
        if [[ -n "$bash_bin" ]] && printf '%s\n' "$CLOUDFLARE_API_TOKEN" | \
            run_as_user "$bash_bin" -c 'IFS= read -r acfs_tok; export CLOUDFLARE_API_TOKEN="$acfs_tok"; exec "$0" whoami' "$wrangler_bin" \
                >/dev/null 2>&1; then
            SERVICE_STATUS[wrangler]="configured"
        else
            SERVICE_STATUS[wrangler]="installed"
        fi
    else
        SERVICE_STATUS[wrangler]="installed"
    fi
}

check_postgres_status() {
    # Check if psql is available to the target user
    if ! user_command_exists psql; then
        SERVICE_STATUS[postgres]="not_installed"
        return
    fi

    # Check if service is running and user can connect
    if run_as_user psql -c 'SELECT 1' &>/dev/null; then
        SERVICE_STATUS[postgres]="configured"
    elif systemctl is-active --quiet postgresql 2>/dev/null; then
        SERVICE_STATUS[postgres]="running"
    else
        SERVICE_STATUS[postgres]="installed"
    fi
}

check_dcg_status() {
    if ! user_command_exists dcg; then
        SERVICE_STATUS[dcg]="not_installed"
        return
    fi

    if ! services_setup_service_is_selected claude || ! user_command_exists claude; then
        SERVICE_STATUS[dcg]="installed"
        return
    fi

    if dcg_hook_registered; then
        SERVICE_STATUS[dcg]="configured"
    else
        SERVICE_STATUS[dcg]="installed"
    fi
}

check_all_status() {
    services_setup_load_module_selection || return 1
    local service="" checker="" selection_status=0
    for service in claude codex antigravity gemini vercel supabase wrangler postgres dcg; do
        selection_status=0
        services_setup_service_is_selected "$service" || selection_status=$?
        case "$selection_status" in
            0)
                checker="check_${service}_status"
                "$checker" || return 1
                ;;
            1) SERVICE_STATUS["$service"]=not_selected ;;
            *) return 1 ;;
        esac
    done
    # The interactive CLI's legacy configured indicator is storage readiness,
    # never an exemption from the shared lifecycle model.
    local metadata="" jq_bin="" state="" metadata_status=0
    jq_bin="$(services_setup_system_binary_path jq 2>/dev/null || true)"
    if [[ -n "$jq_bin" ]]; then
        metadata="$(services_setup_credential_status_json)" || metadata_status=$?
        # Exit 1 is a valid inventory with unmet explicit requirements. Parser,
        # policy and schema failures must stop the screen instead of vanishing.
        [[ "$metadata_status" -le 1 ]] || return 1
        printf '%s' "$metadata" | "$jq_bin" -e '.status != "error" and (.services | type == "array")' >/dev/null || return 1
        while IFS=$'\t' read -r service state; do
            case "$state" in
                shell_configured|file_configured) [[ "${SERVICE_STATUS[$service]:-}" != installed ]] || SERVICE_STATUS[$service]=configured ;;
                *) [[ "${SERVICE_STATUS[$service]:-}" != configured ]] || SERVICE_STATUS[$service]=installed ;;
            esac
        done < <(printf '%s' "$metadata" | "$jq_bin" -r '.services[] | [.service,.state] | @tsv')
    fi
}

# ============================================================
# Status Display
# ============================================================

get_status_icon() {
    local status="$1"
    case "$status" in
        configured) echo "✓" ;;
        running)    echo "●" ;;
        installed)  echo "○" ;;
        not_selected) echo "–" ;;
        *)          echo "✗" ;;
    esac
}

get_status_color() {
    local status="$1"
    case "$status" in
        configured) echo "$ACFS_SUCCESS" ;;
        running)    echo "$ACFS_WARNING" ;;
        installed)  echo "$ACFS_WARNING" ;;
        not_selected) echo "$ACFS_MUTED" ;;
        *)          echo "$ACFS_ERROR" ;;
    esac
}

print_status_table() {
    echo ""
    gum_section "Service Status"
    echo ""

    local services=("claude" "codex" "antigravity" "gemini" "vercel" "supabase" "wrangler" "postgres")
    local labels=("Claude Code" "Codex CLI" "Antigravity CLI" "Gemini CLI (legacy)" "Vercel" "Supabase" "Cloudflare" "PostgreSQL")
    local categories=("AI Agent" "AI Agent" "AI Agent" "AI Agent" "Cloud" "Cloud" "Cloud" "Database")

    if [[ "$HAS_GUM" == "true" ]]; then
        # Use gum table for beautiful display
        local table_data="Service,Category,Status,Action\n"
        for i in "${!services[@]}"; do
            local svc="${services[$i]}"
            local label="${labels[$i]}"
            local category="${categories[$i]}"
            local status="${SERVICE_STATUS[$svc]:-unknown}"
            local icon
            icon=$(get_status_icon "$status")
            local action=""
            case "$status" in
                configured) action="Ready" ;;
                running|installed) action="Needs setup" ;;
                not_installed) action="Install first" ;;
                not_selected) action="Outside saved selection" ;;
                *) action="Check" ;;
            esac
            table_data+="$icon $label,$category,$status,$action\n"
        done

        local dcg_status="${SERVICE_STATUS[dcg]:-unknown}"
        local dcg_icon
        dcg_icon=$(get_status_icon "$dcg_status")
        local dcg_action=""
        case "$dcg_status" in
            configured) dcg_action="Ready" ;;
            installed) dcg_action="Needs setup" ;;
            not_installed) dcg_action="Install first" ;;
            not_selected) dcg_action="Outside saved selection" ;;
            *) dcg_action="Check" ;;
        esac
        table_data+="$dcg_icon DCG (Destructive Command Guard),Safety,$dcg_status,$dcg_action\n"

        printf "%b\n" "$table_data" | gum table \
            --border.foreground "$ACFS_MUTED" \
            --header.foreground "$ACFS_PRIMARY"
    else
        # Fallback to simple display
        for i in "${!services[@]}"; do
            local svc="${services[$i]}"
            local label="${labels[$i]}"
            local status="${SERVICE_STATUS[$svc]:-unknown}"
            local icon
            icon=$(get_status_icon "$status")

            case "$status" in
                configured) printf "%b\n" "\033[32m  $icon $label: $status\033[0m" ;;
                running|installed) printf "%b\n" "\033[33m  $icon $label: $status\033[0m" ;;
                not_selected) printf '  %s %s: outside saved selection\n' "$icon" "$label" ;;
                *) printf "%b\n" "\033[31m  $icon $label: $status\033[0m" ;;
            esac
        done

        local dcg_status="${SERVICE_STATUS[dcg]:-unknown}"
        local dcg_icon
        dcg_icon=$(get_status_icon "$dcg_status")
        case "$dcg_status" in
            configured) printf "%b\n" "\033[32m  $dcg_icon DCG (Destructive Command Guard): $dcg_status\033[0m" ;;
            running|installed) printf "%b\n" "\033[33m  $dcg_icon DCG (Destructive Command Guard): $dcg_status\033[0m" ;;
            not_selected) printf '  %s DCG (Destructive Command Guard): outside saved selection\n' "$dcg_icon" ;;
            *) printf "%b\n" "\033[31m  $dcg_icon DCG (Destructive Command Guard): $dcg_status\033[0m" ;;
        esac
    fi
    echo ""
}

# ============================================================
# Setup Functions
# ============================================================

setup_claude() {
    services_setup_require_selected_service claude || return 1
    local claude_bin
    claude_bin="$(find_user_bin "claude" 2>/dev/null || true)"

    if [[ -z "$claude_bin" || ! -x "$claude_bin" ]]; then
        gum_error "Claude Code not installed. Run the main installer first."
        return 1
    fi

    if [[ "${SERVICE_STATUS[claude]:-unknown}" == "configured" ]]; then
        if ! gum_confirm "Claude Code appears to be configured. Reconfigure?"; then
            return 0
        fi
    fi

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" ]]; then
        gum_warn "Claude Code requires interactive OAuth; skipping in --yes mode."
        gum_detail "Run 'acfs services-setup' interactively to authenticate Claude Code."
        return 0
    fi

    gum_box "Claude Code Setup" "Claude Code uses OAuth to authenticate.
When you run 'claude', it will:
1. Open a browser window (or show a URL)
2. Ask you to log in with your Anthropic account
3. Authorize the CLI

Press Enter to launch Claude Code login..."

    if ! read -r; then
        gum_warn "Claude Code login cancelled because stdin reached EOF."
        return 1
    fi

    # Run claude interactively
    if ! run_as_user "$claude_bin"; then
        gum_error "Claude Code login failed."
        return 1
    fi

    # Re-check status
    check_claude_status
    if [[ "${SERVICE_STATUS[claude]:-unknown}" == "configured" ]]; then
        gum_success "Claude Code configured successfully!"
    else
        gum_warn "Claude Code may not be fully configured. Try running 'claude' again."
        return 1
    fi
    return 0
}

setup_codex() {
    services_setup_require_selected_service codex || return 1
    local codex_bin
    codex_bin="$(find_user_bin "codex" 2>/dev/null || true)"

    if [[ -z "$codex_bin" || ! -x "$codex_bin" ]]; then
        gum_error "Codex CLI not installed. Run the main installer first."
        return 1
    fi

    if [[ "${SERVICE_STATUS[codex]:-unknown}" == "configured" ]]; then
        if ! gum_confirm "Codex CLI appears to be configured. Reconfigure?"; then
            return 0
        fi
    fi

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" ]]; then
        gum_warn "Codex requires interactive device authentication; skipping in --yes mode."
        gum_detail "Run 'acfs services-setup' interactively to authenticate Codex."
        return 0
    fi

    gum_box "Codex CLI Setup" "Codex works best on a headless VPS with device auth.
If you have device auth enabled in ChatGPT Settings → Security, we will launch
that flow now. If not, use the SSH tunnel fallback from the website wizard."

    gum_detail "Launching Codex device-auth login..."
    if ! run_as_user "$codex_bin" login --device-auth; then
        gum_error "Codex device-auth login failed."
        return 1
    fi

    check_codex_status
    if [[ "${SERVICE_STATUS[codex]:-unknown}" == "configured" ]]; then
        gum_success "Codex CLI configured successfully!"
    else
        gum_warn "Codex CLI did not report configured credentials after login."
        return 1
    fi
    return 0
}

configure_dcg() {
    services_setup_require_selected_service dcg || return 1
    local configure_claude=false
    if services_setup_service_is_selected claude; then
        configure_claude=true
        cleanup_stale_dcg_hook
    fi

    local dcg_bin
    dcg_bin="$(find_user_bin "dcg" 2>/dev/null || true)"

    if [[ -z "$dcg_bin" || ! -x "$dcg_bin" ]]; then
        gum_error "DCG not installed. Run the main installer first."
        gum_detail "Then run: dcg install (or re-run acfs services-setup)"
        return 1
    fi

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" != "true" ]]; then
        gum_box "DCG Safety Primer" "DCG (Destructive Command Guard) blocks dangerous commands before they run.

Examples it will block:
  • git reset --hard
  • rm -rf ./src
  • DROP TABLE users

When blocked, you'll see:
  • Why it matched
  • A safer alternative
  • An allow-once code for legit bypasses

Try it:
  dcg test 'git status'
  dcg test 'git reset --hard' --explain"
    fi

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" != "true" ]]; then
        gum_box "DCG Setup" "DCG blocks destructive git/filesystem commands before they execute.
It also supports optional protection packs (database, Kubernetes, cloud)."
    fi

    if [[ "$configure_claude" == true ]] && user_command_exists claude; then
        if dcg_hook_registered; then
            gum_success "DCG hook already registered with Claude Code"
        else
            if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" ]]; then
                gum_detail "Registering DCG hook (noninteractive)"
                run_as_user "$dcg_bin" install || gum_warn "DCG hook registration failed"
            else
                if gum_confirm "Register DCG hook for Claude Code?"; then
                    run_as_user "$dcg_bin" install || gum_warn "DCG hook registration failed"
                else
                    gum_warn "Skipped DCG hook registration"
                    gum_detail "You can enable later with: dcg install"
                fi
            fi
        fi
    elif [[ "$configure_claude" == true ]]; then
        gum_warn "Claude Code not detected; skipping hook registration"
        gum_detail "Install Claude Code, then run: dcg install"
    else
        gum_detail "Claude Code is outside the saved selection; skipping its hooks."
    fi

    if [[ "$configure_claude" == true ]] && user_command_exists claude &&
        ! run_as_user "$dcg_bin" doctor &>/dev/null; then
        gum_warn "DCG doctor reported issues"
        if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" ]]; then
            gum_detail "Attempting DCG repair (noninteractive)"
            run_as_user "$dcg_bin" install --force || gum_warn "DCG repair failed"
        else
            if gum_confirm "Attempt DCG repair by re-registering the hook?"; then
                run_as_user "$dcg_bin" install --force || gum_warn "DCG repair failed"
            else
                gum_warn "Skipped DCG repair"
            fi
        fi
    fi

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" ]]; then
        gum_detail "Skipping pack selection (noninteractive)"
        return 0
    fi

    if ! gum_confirm "Enable additional DCG protection packs?"; then
        return 0
    fi

    local selected
    selected="$(select_dcg_packs)"
    if [[ -z "$selected" ]]; then
        gum_warn "No packs selected"
        return 0
    fi

    local config_dir="$TARGET_HOME/.config/dcg"
    local config_file="$config_dir/config.toml"
    local mkdir_bin=""
    local tee_bin=""

    if [[ -L "$config_dir" || -L "$config_file" ]]; then
        gum_error "Refusing to operate: $config_dir or $config_file is a symlink"
        return 1
    fi

    if [[ -f "$config_file" ]]; then
        if ! gum_confirm "Update existing DCG config at $config_file?"; then
            gum_warn "Skipped DCG config update"
            return 0
        fi
    fi

    mkdir_bin="$(services_setup_system_binary_path mkdir 2>/dev/null || true)"
    tee_bin="$(services_setup_system_binary_path tee 2>/dev/null || true)"
    if [[ -z "$mkdir_bin" || -z "$tee_bin" ]]; then
        gum_error "Required system helper not available; cannot write DCG config"
        return 1
    fi

    if ! run_as_user "$mkdir_bin" -p "$config_dir"; then
        gum_error "Could not create DCG config directory"
        return 1
    fi

    {
        echo "[packs]"
        echo "enabled = ["
        for pack in $selected; do
            echo "    \"${pack}\","
        done
        echo "]"
    } | run_as_user "$tee_bin" "$config_file" >/dev/null || {
        gum_error "Could not write DCG config"
        return 1
    }

    gum_success "DCG config written to $config_file"
}


print_cli_help() {
    cat << 'EOF'
ACFS services-setup

Interactive:
  acfs services-setup

Options:
  --yes, -y    Configure selected services that have non-interactive credentials
  --install-claude-guard  Install DCG hook for Claude Code (non-interactive)
  --credential-status   Offline credential-source JSON; no login/provider probes
  --require SERVICE     Require usable stored candidates for a service (repeatable)
  --help, -h   Show this help
EOF
}

maybe_run_cli_action() {
    local arg
    local credential_query=false mutating_action=false
    SERVICES_SETUP_REQUIRED=()

    # A help request anywhere wins (#484). Recording it as just another action
    # let a later flag replace it: `--help --install-claude-guard` installed
    # the DCG hook instead of printing help.
    for arg in "$@"; do
        case "$arg" in
            --help|-h)
                SERVICES_SETUP_ACTION="help"
                return 0
                ;;
        esac
    done

    while [[ $# -gt 0 ]]; do
        arg="$1"
        case "$arg" in
            --yes|-y)
                SERVICES_SETUP_NONINTERACTIVE="true"
                mutating_action=true
                ;;
            --install-claude-guard)
                SERVICES_SETUP_ACTION="install-claude-guard"
                SERVICES_SETUP_NONINTERACTIVE="true"
                mutating_action=true
                ;;
            --credential-status)
                SERVICES_SETUP_ACTION="credential-status"
                credential_query=true
                ;;
            --require)
                case "${2:-}" in
                    claude|codex|antigravity|gemini|vercel|supabase|wrangler) SERVICES_SETUP_REQUIRED+=("$2"); shift ;;
                    *) echo "Error: --require needs a supported service name" >&2; return 2 ;;
                esac
                ;;
            --help|-h)
                SERVICES_SETUP_ACTION="help"
                ;;
            *)
                echo "Error: unsupported services-setup option; run --help" >&2
                return 2
                ;;
        esac
        shift || true
    done

    if [[ "$credential_query" == true && "$mutating_action" == true ]] ||
       [[ ${#SERVICES_SETUP_REQUIRED[@]} -gt 0 && "$credential_query" != true ]]; then
        echo "Error: --credential-status cannot configure services; --require needs --credential-status" >&2
        return 2
    fi

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" && -z "$SERVICES_SETUP_ACTION" ]]; then
        SERVICES_SETUP_ACTION="setup-all"
    fi

    return 0
}

run_cli_action() {
    case "${SERVICES_SETUP_ACTION:-}" in
        help)
            print_cli_help
            return 0
            ;;
        credential-status)
            init_target_context || return 2
            services_setup_credential_status_json
            return $?
            ;;
        install-claude-guard)
            if ! init_target_context; then
                return 1
            fi
            services_setup_require_selected_service claude || return 1
            configure_dcg
            return $?
            ;;
        setup-all)
            if ! init_target_context; then
                return 1
            fi
            setup_all_unconfigured
            return $?
            ;;
        *)
            return 1
            ;;
    esac
}

setup_antigravity() {
    services_setup_require_selected_service antigravity || return 1
    local agy_bin="" antigravity_home=""
    agy_bin="$(find_user_bin "agy" 2>/dev/null || true)"
    if [[ -z "$agy_bin" || ! -x "$agy_bin" ]]; then
        gum_error "Antigravity CLI not installed. Run the main installer first."
        return 1
    fi
    if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" ]]; then
        gum_warn "Antigravity CLI requires interactive Google sign-in; skipping in --yes mode."
        gum_detail "Run 'agy' interactively to authenticate Antigravity CLI."
        return 0
    fi
    if [[ "${SERVICE_STATUS[antigravity]:-unknown}" == configured ]]; then
        if ! gum_confirm "Antigravity CLI has stored credentials. Reconfigure?"; then
            return 0
        fi
    fi

    gum_box "Antigravity CLI Setup" "Antigravity uses Google sign-in.
The installed agy launcher preserves the ACFS model and permission policy.
Complete the browser flow or the URL shown on a headless server.

Press Enter to launch Antigravity..."
    if ! read -r; then
        gum_warn "Antigravity login cancelled because stdin reached EOF."
        return 1
    fi

    antigravity_home="${ANTIGRAVITY_HOME:-$TARGET_HOME/.gemini/antigravity-cli}"
    # run_as_user changes directory and may cross a sudo boundary. Carry only
    # the selected configuration location, resolved before that transition.
    [[ "$antigravity_home" == /* ]] || antigravity_home="$PWD/$antigravity_home"
    if ! run_as_user env "ANTIGRAVITY_HOME=$antigravity_home" "$agy_bin"; then
        gum_error "Antigravity CLI sign-in exited unsuccessfully."
        return 1
    fi
    check_antigravity_status
    if [[ "${SERVICE_STATUS[antigravity]:-unknown}" == configured ]]; then
        gum_success "Antigravity OAuth credentials are stored; verify account access in agy."
    else
        gum_warn "Antigravity CLI did not leave a usable stored credential."
        return 1
    fi
}

setup_gemini() {
    services_setup_require_selected_service gemini || return 1
    local gemini_bin
    gemini_bin="$(find_user_bin "gemini" 2>/dev/null || true)"

    if [[ -z "$gemini_bin" || ! -x "$gemini_bin" ]]; then
        gum_error "Gemini CLI not installed. Run the main installer first."
        return 1
    fi

    if [[ "${SERVICE_STATUS[gemini]:-unknown}" == "configured" ]]; then
        if ! gum_confirm "Gemini CLI appears to be configured. Reconfigure?"; then
            return 0
        fi
    fi

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" ]]; then
        gum_warn "Gemini CLI requires interactive OAuth; skipping in --yes mode."
        gum_detail "Run 'acfs services-setup' interactively to authenticate Gemini CLI."
        return 0
    fi

    gum_box "Gemini CLI Setup" "Gemini CLI uses Google OAuth to authenticate.
When you run 'gemini', it will:
1. Open a browser window (or show a URL)
2. Ask you to log in with your Google account
3. Authorize the CLI

Press Enter to launch Gemini login..."

    if ! read -r; then
        gum_warn "Gemini CLI login cancelled because stdin reached EOF."
        return 1
    fi

    if ! run_as_user "$gemini_bin"; then
        gum_error "Gemini CLI login failed."
        return 1
    fi

    check_gemini_status
    if [[ "${SERVICE_STATUS[gemini]:-unknown}" == "configured" ]]; then
        gum_success "Gemini CLI configured successfully!"
    else
        gum_warn "Gemini CLI did not report configured credentials after login."
        return 1
    fi
    return 0
}

setup_vercel() {
    services_setup_require_selected_service vercel || return 1
    local vercel_bin
    local bash_bin
    vercel_bin="$(find_user_bin "vercel" 2>/dev/null || true)"

    if [[ -z "$vercel_bin" || ! -x "$vercel_bin" ]]; then
        gum_error "Vercel CLI not installed. Run the main installer first."
        return 1
    fi

    if [[ "${SERVICE_STATUS[vercel]:-unknown}" == "configured" ]]; then
        if ! gum_confirm "Vercel appears to be configured. Reconfigure?"; then
            return 0
        fi
    fi

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" && -z "${VERCEL_TOKEN:-}" ]]; then
        gum_warn "VERCEL_TOKEN is not set; skipping Vercel in --yes mode."
        return 0
    fi

    if [[ -n "${VERCEL_TOKEN:-}" ]]; then
        gum_box "Vercel Setup" "Using VERCEL_TOKEN from your environment to authenticate the CLI."
    else
        gum_box "Vercel Setup" "Vercel works best on a headless VPS with an access token.

If you already created one at https://vercel.com/account/tokens, export
VERCEL_TOKEN and rerun this step for a non-browser flow.

Press Enter to continue with Vercel login..."
        if ! read -r; then
            gum_warn "Vercel login cancelled because stdin reached EOF."
            return 1
        fi
    fi

    if [[ -n "${VERCEL_TOKEN:-}" ]]; then
        # Vercel rejects --token with `login`; an exported VERCEL_TOKEN is the
        # supported non-interactive authentication mechanism. Transfer the
        # secret over stdin so it never appears in this child command's argv,
        # then validate it with an authenticated, read-only command.
        bash_bin="$(services_setup_system_binary_path bash 2>/dev/null || true)"
        if [[ -z "$bash_bin" ]]; then
            gum_error "A trusted Bash executable is required to validate VERCEL_TOKEN."
            return 1
        fi
        if ! printf '%s\n' "$VERCEL_TOKEN" | run_as_user "$bash_bin" -c 'IFS= read -r acfs_tok; export VERCEL_TOKEN="$acfs_tok"; exec "$0" whoami' "$vercel_bin"; then
            gum_error "Vercel rejected VERCEL_TOKEN. Check the token and try again."
            return 1
        fi
    else
        if ! run_as_user "$vercel_bin" login; then
            gum_error "Vercel login failed."
            return 1
        fi
    fi

    check_vercel_status
    if [[ "${SERVICE_STATUS[vercel]:-unknown}" == "configured" ]]; then
        gum_success "Vercel configured successfully!"
    else
        gum_warn "Vercel did not report usable credentials after login."
        return 1
    fi
    return 0
}

setup_supabase() {
    services_setup_require_selected_service supabase || return 1
    local supabase_bin
    supabase_bin="$(find_user_bin "supabase" 2>/dev/null || true)"

    if [[ -z "$supabase_bin" || ! -x "$supabase_bin" ]]; then
        gum_error "Supabase CLI not installed. Run the main installer first."
        return 1
    fi

    if [[ "${SERVICE_STATUS[supabase]:-unknown}" == "configured" ]]; then
        if ! gum_confirm "Supabase appears to be configured. Reconfigure?"; then
            return 0
        fi
    fi

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" && -z "${SUPABASE_ACCESS_TOKEN:-}" ]]; then
        gum_warn "SUPABASE_ACCESS_TOKEN is not set; skipping Supabase in --yes mode."
        return 0
    fi

    if [[ -n "${SUPABASE_ACCESS_TOKEN:-}" ]]; then
        gum_box "Supabase Setup" "Using SUPABASE_ACCESS_TOKEN from your environment to configure the CLI."
    else
        gum_box "Supabase Setup" "Supabase CLI can use an access token on a headless VPS.

Note: some Supabase projects expose the direct Postgres host over IPv6-only.
If your VPS/network is IPv4-only, use the Supabase pooler connection string instead.

Press Enter to continue with Supabase login..."
        if ! read -r; then
            gum_warn "Supabase login cancelled because stdin reached EOF."
            return 1
        fi
    fi

    if [[ -n "${SUPABASE_ACCESS_TOKEN:-}" ]]; then
        # Supabase resolves a piped token before starting its interactive flow,
        # allowing the CLI to persist credentials without exposing the secret
        # in argv or a sudo command log.
        if ! printf '%s\n' "$SUPABASE_ACCESS_TOKEN" | run_as_user "$supabase_bin" login --no-browser; then
            gum_error "Supabase rejected SUPABASE_ACCESS_TOKEN. Check the token and try again."
            return 1
        fi
    else
        if ! run_as_user "$supabase_bin" login --no-browser; then
            gum_error "Supabase login failed."
            return 1
        fi
    fi

    check_supabase_status
    if [[ "${SERVICE_STATUS[supabase]:-unknown}" == "configured" ]]; then
        gum_success "Supabase configured successfully!"
    else
        gum_warn "Supabase did not report usable credentials after login."
        return 1
    fi
    return 0
}

setup_wrangler() {
    services_setup_require_selected_service wrangler || return 1
    local wrangler_bin
    wrangler_bin="$(find_user_bin "wrangler" 2>/dev/null || true)"

    if [[ -z "$wrangler_bin" || ! -x "$wrangler_bin" ]]; then
        gum_error "Wrangler (Cloudflare) CLI not installed. Run the main installer first."
        return 1
    fi

    if [[ "${SERVICE_STATUS[wrangler]:-unknown}" == "configured" ]]; then
        if ! gum_confirm "Cloudflare/Wrangler appears to be configured. Reconfigure?"; then
            return 0
        fi
    fi

    if [[ "$SERVICES_SETUP_NONINTERACTIVE" == "true" && -z "${CLOUDFLARE_API_TOKEN:-}" ]]; then
        gum_warn "CLOUDFLARE_API_TOKEN is not set; skipping Wrangler in --yes mode."
        return 0
    fi

    if [[ -n "${CLOUDFLARE_API_TOKEN:-}" ]]; then
        gum_box "Cloudflare Wrangler Setup" "Using CLOUDFLARE_API_TOKEN from your environment.
If your workflows need it, also export CLOUDFLARE_ACCOUNT_ID."
    else
        gum_box "Cloudflare Wrangler Setup" "Wrangler browser login is awkward on a headless VPS.

Recommended flow:
1. Create an API token at https://dash.cloudflare.com/profile/api-tokens
2. Export CLOUDFLARE_API_TOKEN in your shell
3. Re-run this step (and add CLOUDFLARE_ACCOUNT_ID if your commands need it)

You can still try browser-based login if you have a browser-capable session or SSH tunnel."
    fi

    if [[ -n "${CLOUDFLARE_API_TOKEN:-}" ]]; then
        gum_detail "Using CLOUDFLARE_API_TOKEN from environment"
    elif gum_confirm "Try browser-based 'wrangler login' anyway?"; then
        if ! run_as_user "$wrangler_bin" login; then
            gum_error "Wrangler login failed."
            return 1
        fi
    else
        gum_warn "Skipping Wrangler OAuth. Export CLOUDFLARE_API_TOKEN and rerun this step when ready."
        return 0
    fi

    check_wrangler_status
    if [[ "${SERVICE_STATUS[wrangler]:-unknown}" == "configured" ]]; then
        gum_success "Cloudflare/Wrangler configured successfully!"
    else
        gum_warn "Wrangler did not accept the configured credentials."
        return 1
    fi
    return 0
}

setup_postgres() {
    services_setup_require_selected_service postgres || return 1
    if ! user_command_exists psql; then
        gum_error "PostgreSQL not installed. Run the main installer first."
        return 1
    fi

    gum_box "PostgreSQL Status" "Checking PostgreSQL configuration..."

    # Check service status
    local systemctl_bin=""
    systemctl_bin="$(services_setup_system_binary_path systemctl 2>/dev/null || true)"
    if [[ -n "$systemctl_bin" ]] && "$systemctl_bin" is-active --quiet postgresql 2>/dev/null; then
        gum_success "PostgreSQL service is running"
    else
        gum_warn "PostgreSQL service is not running"
        if gum_confirm "Start PostgreSQL service?"; then
            local -a sudo_cmd=()
            local sudo_bin=""
            if [[ $EUID -ne 0 ]]; then
                sudo_bin="$(services_setup_system_binary_path sudo 2>/dev/null || true)"
                if [[ -z "$sudo_bin" ]]; then
                    gum_error "sudo not found; cannot start PostgreSQL service"
                    return 1
                fi
                sudo_cmd=("$sudo_bin" -n)
            fi
            if [[ -z "$systemctl_bin" ]]; then
                gum_error "systemctl not found; cannot start PostgreSQL service"
                return 1
            fi
            if ! "${sudo_cmd[@]}" "$systemctl_bin" start postgresql; then
                gum_error "Could not start PostgreSQL without prompting for sudo"
                gum_detail "Run acfs services-setup from a root shell, or re-run the main installer in vibe mode to enable passwordless sudo."
                return 1
            fi
            if ! "${sudo_cmd[@]}" "$systemctl_bin" enable postgresql; then
                gum_error "Could not enable PostgreSQL without prompting for sudo"
                gum_detail "Run acfs services-setup from a root shell, or re-run the main installer in vibe mode to enable passwordless sudo."
                return 1
            fi
            gum_success "PostgreSQL service started and enabled"
        fi
    fi

    # Test connection
    if run_as_user psql -c 'SELECT version()' &>/dev/null; then
        gum_success "Database connection working"
        echo ""
        gum_detail "PostgreSQL version:"
        run_as_user psql -c 'SELECT version()' 2>/dev/null | head -3
    else
        gum_warn "Cannot connect to database as $TARGET_USER"
        gum_detail "This is normal if you haven't created a role yet"
        gum_detail "The installer should have created a role for you"
    fi

    check_postgres_status
}

# ============================================================
# Interactive Menu
# ============================================================

show_menu() {
    check_all_status || return 1
    print_status_table

    echo ""
    local -a items=()
    local services=("claude" "codex" "antigravity" "gemini" "dcg" "vercel" "supabase" "wrangler" "postgres")
    local labels=("Claude Code" "Codex CLI" "Antigravity CLI" "Gemini CLI (legacy)" "DCG" "Vercel" "Supabase" "Cloudflare Wrangler" "PostgreSQL")
    local descs=("AI coding assistant" "OpenAI assistant" "Google AI assistant" "Legacy Google assistant" "Destructive command guard" "Deployment platform" "Database platform" "Edge platform" "Local database")
    local i=0 choice=""
    for i in "${!services[@]}"; do
        local svc="${services[$i]}"
        local status="${SERVICE_STATUS[$svc]:-unknown}"
        [[ "$status" != not_selected ]] || continue
        local icon
        icon="$(get_status_icon "$status")"
        items+=("$icon ${labels[$i]} - ${descs[$i]} [$status]")
    done

    if [[ "$HAS_GUM" == "true" ]]; then
        items+=("─────────────────────────────────────────")
        items+=("⚡ Configure ALL unconfigured services")
        items+=("🔄 Refresh status")
        items+=("👋 Exit")

        gum style --foreground "$ACFS_PRIMARY" --bold "What would you like to configure?"
        echo ""
        choice=$(printf '%s\n' "${items[@]}" | gum filter \
            --indicator.foreground "$ACFS_ACCENT" \
            --match.foreground "$ACFS_SUCCESS" \
            --placeholder "Type to filter services..." \
            --height 12) || return 1
    else
        items+=("Configure ALL unconfigured services" "Refresh status" "Exit")
        choice="$(gum_choose "What would you like to configure?" "${items[@]}")" || return 1
    fi

    case "$choice" in
        *"Claude"*)      setup_claude ;;
        *"Codex"*)       setup_codex ;;
        *"Antigravity"*) setup_antigravity ;;
        *"Gemini"*)      setup_gemini ;;
        *"DCG"*)         configure_dcg ;;
        *"Vercel"*)      setup_vercel ;;
        *"Supabase"*)    setup_supabase ;;
        *"Wrangler"*)   setup_wrangler ;;
        *"PostgreSQL"*)  setup_postgres ;;
        *"ALL"*)         setup_all_unconfigured ;;
        *"Refresh"*)     return 0 ;;
        *"Exit"*)        exit 0 ;;
        *)              return 0 ;;
    esac
}

setup_all_unconfigured() {
    check_all_status || return 1
    gum_section "Configuring All Unconfigured Services"

    local services=("claude" "codex" "antigravity" "gemini" "dcg" "vercel" "supabase" "wrangler")
    local labels=("Claude Code" "Codex CLI" "Antigravity CLI" "Gemini CLI (legacy)" "DCG (Destructive Command Guard)" "Vercel" "Supabase" "Cloudflare Wrangler")
    local setup_funcs=("setup_claude" "setup_codex" "setup_antigravity" "setup_gemini" "configure_dcg" "setup_vercel" "setup_supabase" "setup_wrangler")
    local had_failure=false
    local needs_postgres=false
    local i=0 j=0

    # Intentionally omitted tools are not configuration failures. A selected
    # but missing binary is still a failed installation and must stay visible.
    local needs_setup=0
    for i in "${!services[@]}"; do
        local status="${SERVICE_STATUS[${services[$i]}]:-unknown}"
        if [[ "$status" == not_installed && "$_SERVICES_SETUP_SELECTION_MODE" == scoped ]]; then
            had_failure=true
            gum_warn "${labels[$i]} was selected but is not installed; repair it with the ACFS installer before configuring it."
        elif [[ "$status" != configured && "$status" != not_installed && "$status" != not_selected ]]; then
            ((needs_setup += 1))
        fi
    done
    if services_setup_service_is_selected postgres; then
        if [[ "${SERVICE_STATUS[postgres]:-unknown}" != not_installed ]]; then
            needs_postgres=true
        elif [[ "$_SERVICES_SETUP_SELECTION_MODE" == scoped ]]; then
            had_failure=true
            gum_warn "PostgreSQL was selected but is not installed; repair it with the ACFS installer before configuring it."
        fi
    fi

    if [[ $needs_setup -eq 0 && "$needs_postgres" == false ]]; then
        if [[ "$had_failure" == true ]]; then
            return 1
        fi
        if [[ "$HAS_GUM" == "true" ]]; then
            gum style \
                --foreground "$ACFS_SUCCESS" \
                --bold \
                "✓ All services are already configured!"
        else
            gum_success "All services are already configured!"
        fi
        return 0
    fi

    local current=0
    for i in "${!services[@]}"; do
        local svc="${services[$i]}"
        local label="${labels[$i]}"
        local func="${setup_funcs[$i]}"
        local status="${SERVICE_STATUS[$svc]:-unknown}"

        if [[ "$status" != configured && "$status" != not_installed && "$status" != not_selected ]]; then
            ((current += 1))
            echo ""

            if [[ "$HAS_GUM" == "true" ]]; then
                # Show wizard-style progress
                local dots=""
                for ((j = 1; j <= needs_setup; j++)); do
                    if [[ $j -lt $current ]]; then
                        dots+="$(gum style --foreground "$ACFS_SUCCESS" "●") "
                    elif [[ $j -eq $current ]]; then
                        dots+="$(gum style --foreground "$ACFS_PRIMARY" --bold "●") "
                    else
                        dots+="$(gum style --foreground "$ACFS_MUTED" "○") "
                    fi
                done

                gum style \
                    --border rounded \
                    --border-foreground "$ACFS_PRIMARY" \
                    --padding "0 2" \
                    --margin "0 0 1 0" \
                    "$(gum style --foreground "$ACFS_ACCENT" "Service $current of $needs_setup") $dots
$(gum style --foreground "$ACFS_PINK" --bold "Setting up $label...")"
            else
                gum_step "$current" "$needs_setup" "Setting up $label..."
            fi

            if ! "$func"; then
                had_failure=true
                gum_warn "$label setup failed; continuing with the remaining services."
            fi
        fi
    done

    if [[ "$needs_postgres" == true ]]; then
        echo ""
        if [[ "$HAS_GUM" == "true" ]]; then
            gum style --foreground "$ACFS_MUTED" "Checking PostgreSQL status..."
        fi
        if ! setup_postgres; then
            had_failure=true
            gum_warn "PostgreSQL status check failed; continuing with final reporting."
        fi
    fi

    # Preserve legacy guide refreshes. The guide generator probes every tool,
    # so scoped setup leaves that separate action to an explicit user request.
    local agents_script="$SCRIPT_DIR/generate-root-agents-md.sh"
    if [[ "$_SERVICES_SETUP_SELECTION_MODE" == legacy && -x "$agents_script" ]]; then
        "$agents_script" 2>/dev/null || true
    fi

    check_all_status || return 1
    print_status_table

    echo ""
    if [[ "$HAS_GUM" == "true" ]]; then
        gum style \
            --border double \
            --border-foreground "$ACFS_SUCCESS" \
            --padding "1 2" \
            --margin "1 0" \
            --align center \
            "$(gum style --foreground "$ACFS_SUCCESS" --bold '✓ Setup Pass Complete!')
$(gum style --foreground "$ACFS_TEAL" "Available configuration steps have finished")"
    else
        gum_success "Setup pass complete!"
    fi

    if [[ "$had_failure" == "true" ]]; then
        gum_warn "One or more service setup steps failed. Review the messages above and retry those services."
        return 1
    fi
    return 0
}

# ============================================================
# Main
# ============================================================

main() {
    # Resolve identity and validate saved scope before rendering/probing tools.
    init_target_context || return 1

    if [[ "$HAS_GUM" == "true" ]]; then
        # Styled header
        echo ""
        gum style \
            --border double \
            --border-foreground "$ACFS_ACCENT" \
            --padding "1 3" \
            --margin "0 0 1 0" \
            "$(gum style --foreground "$ACFS_PINK" --bold '⚙️  ACFS Services Setup')
$(gum style --foreground "$ACFS_MUTED" "Configure AI agents and cloud services")"

        gum style --foreground "$ACFS_TEAL" "  User: $TARGET_USER"
    else
        print_compact_banner
        echo ""
        gum_detail "Post-install services configuration for user: $TARGET_USER"
    fi
    echo ""

    # Native agent/database selections do not require Bun to configure them.
    # Main loop
    while true; do
        show_menu || return 1
        echo ""
        if [[ "$HAS_GUM" == "true" ]]; then
            if ! gum confirm \
                --prompt.foreground "$ACFS_PRIMARY" \
                --selected.foreground "$ACFS_SUCCESS" \
                "Configure more services?"; then
                break
            fi
        else
            if ! gum_confirm "Configure more services?"; then
                break
            fi
        fi
    done

    # Final status
    check_all_status || return 1
    print_status_table

    if [[ "$HAS_GUM" == "true" ]]; then
        gum style \
            --border double \
            --border-foreground "$ACFS_SUCCESS" \
            --padding "1 3" \
            --margin "1 0" \
            --align center \
            "$(gum style --foreground "$ACFS_SUCCESS" --bold '🎉 Services Setup Complete!')

$(gum style --foreground "$ACFS_TEAL" 'Your ACFS environment is configured!')

$(gum style --foreground "$ACFS_MUTED" 'Next steps:')
$(gum style --foreground "$ACFS_PRIMARY" '  • Start coding with:') $(gum style --foreground "$ACFS_ACCENT" 'cc') $(gum style --foreground "$ACFS_MUTED" '(Claude Code)')
$(gum style --foreground "$ACFS_PRIMARY" '  • Create a project:') $(gum style --foreground "$ACFS_ACCENT" 'ntm new myproject')
$(gum style --foreground "$ACFS_PRIMARY" '  • Run the onboarding:') $(gum style --foreground "$ACFS_ACCENT" 'onboard')

$(gum style --foreground "$ACFS_PINK" --bold '  Happy coding! 🚀')"
    else
        gum_completion "Services Setup Complete" "Your ACFS environment is configured!

Next steps:
  • Start coding with: cc (Claude Code)
  • Create a project session: ntm new myproject
  • Run the onboarding: onboard

Happy coding!"
    fi
}

# Run main if not sourced
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    maybe_run_cli_action "$@"
    if [[ -n "${SERVICES_SETUP_ACTION:-}" ]]; then
        run_cli_action
        exit $?
    fi
    main "$@"
fi
