#!/bin/bash
#
# onboard - ACFS Interactive Onboarding TUI
#
# Teaches users the ACFS workflow through interactive lessons.
# Uses gum for TUI elements with fallback to basic bash menus.
#
# Usage:
#   onboard                 # Launch interactive menu
#   onboard N               # Jump to lesson number N from the lesson filenames
#   onboard status|list|--status|--list   # Show completion status
#   onboard credential-status             # Inspect stored credential metadata
#   onboard reset|--reset                  # Reset progress
#   onboard help|--help                    # Show help
#   onboard version|--version              # Show version
#

_ONBOARD_WAS_SOURCED=false
_ONBOARD_ORIGINAL_HOME=""
_ONBOARD_ORIGINAL_HOME_WAS_SET=false
_ONBOARD_ORIGINAL_PATH=""
_ONBOARD_ORIGINAL_PATH_WAS_SET=false
_ONBOARD_RESTORE_ERREXIT=false
_ONBOARD_RESTORE_NOUNSET=false
_ONBOARD_RESTORE_PIPEFAIL=false
if [[ -v HOME ]]; then
    _ONBOARD_ORIGINAL_HOME="$HOME"
    _ONBOARD_ORIGINAL_HOME_WAS_SET=true
fi
if [[ -v PATH ]]; then
    _ONBOARD_ORIGINAL_PATH="$PATH"
    _ONBOARD_ORIGINAL_PATH_WAS_SET=true
fi
if [[ "${BASH_SOURCE[0]}" != "${0}" ]]; then
    _ONBOARD_WAS_SOURCED=true
    [[ $- == *e* ]] && _ONBOARD_RESTORE_ERREXIT=true
    [[ $- == *u* ]] && _ONBOARD_RESTORE_NOUNSET=true
    if shopt -qo pipefail 2>/dev/null; then
        _ONBOARD_RESTORE_PIPEFAIL=true
    fi
fi

set -euo pipefail

# Root execution must not resolve helpers from target-user or locally managed
# prefixes. Only unprivileged callers may resolve user-scoped runtime tools.
readonly _ONBOARD_PRIVILEGED_PATH="/usr/sbin:/usr/bin:/sbin:/bin"
if [[ "$EUID" -eq 0 ]]; then
    export PATH="$_ONBOARD_PRIVILEGED_PATH"
fi

# Resolve the physical script path so installed symlinks (e.g. ~/.local/bin/onboard)
# still map back to the real ~/.acfs/onboard tree.
resolve_onboard_script_path() {
    local source_path="${BASH_SOURCE[0]}"
    local dir=""
    local target=""

    while command -v readlink >/dev/null 2>&1 && [[ -L "$source_path" ]]; do
        dir="$(cd -P "$(dirname "$source_path")" && pwd)"
        target="$(readlink "$source_path" 2>/dev/null || true)"
        [[ -n "$target" ]] || break
        if [[ "$target" == /* ]]; then
            source_path="$target"
        else
            source_path="$dir/$target"
        fi
    done

    dir="$(cd -P "$(dirname "$source_path")" && pwd)"
    printf '%s/%s\n' "$dir" "$(basename "$source_path")"
}

_ONBOARD_SCRIPT_PATH="$(resolve_onboard_script_path)"
_ONBOARD_SCRIPT_DIR="$(dirname "$_ONBOARD_SCRIPT_PATH")"

# ─────────────────────────────────────────────────────────────────────────────
# Configuration
# ─────────────────────────────────────────────────────────────────────────────

onboard_sanitize_abs_nonroot_path() {
    local path_value="${1:-}"

    [[ -n "$path_value" ]] || return 1
    path_value="${path_value%/}"
    [[ -n "$path_value" ]] || return 1
    [[ "$path_value" == /* ]] || return 1
    [[ "$path_value" != "/" ]] || return 1
    printf '%s\n' "$path_value"
}

onboard_existing_abs_home() {
    local path_value=""

    path_value="$(onboard_sanitize_abs_nonroot_path "${1:-}" 2>/dev/null || true)"
    [[ -n "$path_value" ]] || return 1
    [[ -d "$path_value" ]] || return 1
    printf '%s\n' "$path_value"
}

onboard_path_looks_like_user_home() {
    local path_value=""
    local marker=""
    local passwd_home=""

    path_value="$(onboard_existing_abs_home "${1:-}" 2>/dev/null || true)"
    [[ -n "$path_value" ]] || return 1

    for marker in .local .config .ssh .bashrc .zshrc .profile .oh-my-zsh .bun .cargo .atuin go; do
        [[ -e "$path_value/$marker" ]] && return 0
    done

    while IFS=: read -r _ _ _ _ _ passwd_home _; do
        passwd_home="$(onboard_sanitize_abs_nonroot_path "$passwd_home" 2>/dev/null || true)"
        [[ -n "$passwd_home" ]] || continue
        [[ "$passwd_home" == "$path_value" ]] && return 0
    done < <(onboard_getent_passwd_entry 2>/dev/null || true)

    return 1
}

onboard_system_binary_path() {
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

    # Ubuntu 26.04 ships a uutils timeout that leaves descendants running.
    if [[ "$name" == timeout && -x /usr/bin/gnutimeout ]]; then
        printf '%s\n' /usr/bin/gnutimeout
        return 0
    fi

    for candidate in \
        "/usr/bin/$name" \
        "/bin/$name" \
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

onboard_resolve_current_user() {
    local current_user=""
    local id_bin=""
    local whoami_bin=""

    id_bin="$(onboard_system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]]; then
        current_user="$("$id_bin" -un 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]]; then
        whoami_bin="$(onboard_system_binary_path whoami 2>/dev/null || true)"
        if [[ -n "$whoami_bin" ]]; then
            current_user="$("$whoami_bin" 2>/dev/null || true)"
        fi
    fi

    [[ -n "$current_user" ]] || return 1
    printf '%s\n' "$current_user"
}

onboard_getent_passwd_entry() {
    local user="${1:-}"
    local getent_bin=""
    local passwd_entry=""
    local passwd_line=""
    local printed_any=false

    getent_bin="$(onboard_system_binary_path getent 2>/dev/null || true)"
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

onboard_passwd_home_from_entry() {
    local passwd_entry="${1:-}"
    local home_candidate=""

    [[ -n "$passwd_entry" ]] || return 1
    IFS=: read -r _ _ _ _ _ home_candidate _ <<< "$passwd_entry"
    home_candidate="$(onboard_sanitize_abs_nonroot_path "$home_candidate" 2>/dev/null || true)"
    [[ -n "$home_candidate" ]] || return 1

    printf '%s\n' "$home_candidate"
}

onboard_lookup_passwd_home() {
    local user="$1"
    local passwd_entry=""
    local home_candidate=""

    [[ -n "$user" ]] || return 1

    passwd_entry="$(onboard_getent_passwd_entry "$user" 2>/dev/null || true)"
    [[ -n "$passwd_entry" ]] || return 1

    home_candidate="$(onboard_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
    [[ -n "$home_candidate" ]] || return 1

    printf '%s\n' "$home_candidate"
}

onboard_resolve_current_home() {
    local current_user=""
    local fallback_home=""
    local passwd_home=""

    fallback_home="$(onboard_sanitize_abs_nonroot_path "${HOME:-}" 2>/dev/null || true)"
    if [[ "${_ONBOARD_WAS_SOURCED:-false}" == "true" ]]; then
        fallback_home="$(onboard_sanitize_abs_nonroot_path "${_ONBOARD_ORIGINAL_HOME:-${HOME:-}}" 2>/dev/null || true)"
    fi
    current_user="$(onboard_resolve_current_user 2>/dev/null || true)"
    if [[ "$current_user" == "root" ]]; then
        printf '/root\n'
        return 0
    fi

    if [[ -n "$current_user" ]]; then
        passwd_home="$(onboard_lookup_passwd_home "$current_user" 2>/dev/null || true)"
        if [[ -n "$passwd_home" ]]; then
            printf '%s\n' "$passwd_home"
            return 0
        fi
    fi

    [[ -n "$fallback_home" ]] || return 1
    printf '%s\n' "$fallback_home"
}
onboard_initial_current_home() {
    local cached_home=""

    if [[ "${_ONBOARD_WAS_SOURCED:-false}" == "true" ]]; then
        cached_home="$(onboard_sanitize_abs_nonroot_path "${_ONBOARD_ORIGINAL_HOME:-${HOME:-}}" 2>/dev/null || true)"
        if [[ -n "$cached_home" ]]; then
            printf '%s\n' "$cached_home"
            return 0
        fi
    fi

    onboard_resolve_current_home
}
_ONBOARD_CURRENT_HOME="$(onboard_initial_current_home 2>/dev/null || true)"
if [[ -n "$_ONBOARD_CURRENT_HOME" ]]; then
    HOME="$_ONBOARD_CURRENT_HOME"
    export HOME
fi

_ONBOARD_EXPLICIT_ACFS_HOME="$(onboard_sanitize_abs_nonroot_path "${ACFS_HOME:-}" 2>/dev/null || true)"
_ONBOARD_DEFAULT_ACFS_HOME=""
if [[ -n "$_ONBOARD_CURRENT_HOME" ]]; then
    _ONBOARD_DEFAULT_ACFS_HOME="${_ONBOARD_CURRENT_HOME}/.acfs"
fi
_ONBOARD_SYSTEM_STATE_FILE="$(onboard_sanitize_abs_nonroot_path "${ACFS_SYSTEM_STATE_FILE:-/var/lib/acfs/state.json}" 2>/dev/null || true)"
if [[ -z "$_ONBOARD_SYSTEM_STATE_FILE" ]]; then
    _ONBOARD_SYSTEM_STATE_FILE="/var/lib/acfs/state.json"
fi
_ONBOARD_FALLBACK_TMPDIR="$(onboard_sanitize_abs_nonroot_path "${TMPDIR:-/tmp}" 2>/dev/null || true)"
if [[ -z "$_ONBOARD_FALLBACK_TMPDIR" ]]; then
    _ONBOARD_FALLBACK_TMPDIR="/tmp"
fi
_ONBOARD_EXPLICIT_TARGET_USER_RAW="${TARGET_USER:-}"
_ONBOARD_EXPLICIT_TARGET_HOME="$(onboard_existing_abs_home "${TARGET_HOME:-}" 2>/dev/null || true)"
_ONBOARD_ACFS_HOME_SOURCE=""
_ONBOARD_RUNTIME_HOME=""
_ONBOARD_RUNTIME_HOME_SOURCE=""

onboard_is_valid_username() {
    local username="${1:-}"
    [[ "$username" =~ ^[a-z_][a-z0-9._-]*$ ]]
}

onboard_resolve_explicit_runtime_home() {
    local target_home=""
    local resolved_home=""

    if [[ -n "$_ONBOARD_EXPLICIT_TARGET_USER_RAW" ]]; then
        onboard_is_valid_username "$_ONBOARD_EXPLICIT_TARGET_USER_RAW" || return 1
        resolved_home="$(onboard_existing_abs_home "$(onboard_home_for_user "$_ONBOARD_EXPLICIT_TARGET_USER_RAW" 2>/dev/null || true)" 2>/dev/null || true)"
        if [[ -n "$resolved_home" ]]; then
            printf '%s\n' "${resolved_home%/}"
            return 0
        fi
        target_home="$_ONBOARD_EXPLICIT_TARGET_HOME"
        if [[ -n "$target_home" ]] && [[ "$target_home" != "${_ONBOARD_CURRENT_HOME:-}" ]] && onboard_candidate_has_acfs_data "$target_home/.acfs"; then
            printf '%s\n' "${target_home%/}"
            return 0
        fi
        return 1
    fi

    target_home="$_ONBOARD_EXPLICIT_TARGET_HOME"
    if [[ -n "$target_home" ]]; then
        printf '%s\n' "${target_home%/}"
        return 0
    fi

    return 1
}

onboard_home_for_user() {
    local user="$1"
    local current_user=""
    local home_candidate=""

    [[ -n "$user" ]] || return 1

    if [[ "$user" == "root" ]]; then
        printf '/root\n'
        return 0
    fi

    home_candidate="$(onboard_lookup_passwd_home "$user" 2>/dev/null || true)"
    if [[ -n "$home_candidate" ]]; then
        printf '%s\n' "$home_candidate"
        return 0
    fi

    current_user="$(onboard_resolve_current_user 2>/dev/null || true)"
    if [[ "$user" == "$current_user" ]]; then
        home_candidate="${_ONBOARD_CURRENT_HOME:-}"
        if [[ -z "$home_candidate" ]]; then
            home_candidate="$(onboard_sanitize_abs_nonroot_path "${HOME:-}" 2>/dev/null || true)"
        fi
        if [[ -n "$home_candidate" ]]; then
            printf '%s\n' "$home_candidate"
            return 0
        fi
    fi

    return 1
}

onboard_read_state_string() {
    local state_file="$1"
    local key="$2"
    local value=""
    local jq_bin=""
    local sed_bin=""

    [[ -f "$state_file" ]] || return 1

    jq_bin="$(onboard_system_binary_path jq 2>/dev/null || true)"
    if [[ -n "$jq_bin" ]]; then
        value="$("$jq_bin" -r --arg key "$key" '.[$key] // empty' "$state_file" 2>/dev/null || true)"
    else
        sed_bin="$(onboard_system_binary_path sed 2>/dev/null || true)"
        if [[ -n "$sed_bin" ]]; then
            while IFS= read -r value; do
                break
            done < <("$sed_bin" -n "s/.*\"${key}\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$state_file" 2>/dev/null || true)
        fi
    fi

    [[ -n "$value" ]] && [[ "$value" != "null" ]] || return 1
    printf '%s\n' "$value"
}

onboard_script_acfs_home() {
    local candidate=""

    candidate="$(cd "$_ONBOARD_SCRIPT_DIR/.." 2>/dev/null && pwd)" || return 1
    [[ "$(basename "$candidate")" == ".acfs" ]] || return 1
    [[ -d "$candidate/onboard" ]] || return 1
    printf '%s\n' "$candidate"
}

onboard_acfs_home_target_home() {
    local acfs_home="$1"
    local target_home=""

    [[ "$acfs_home" == */.acfs ]] || return 1
    target_home="$(onboard_existing_abs_home "${acfs_home%/.acfs}" 2>/dev/null || true)"
    [[ -n "$target_home" ]] || return 1
    printf '%s\n' "${target_home%/}"
}

onboard_candidate_has_acfs_data() {
    local candidate="${1:-}"

    candidate="$(onboard_sanitize_abs_nonroot_path "$candidate" 2>/dev/null || true)"
    [[ -n "$candidate" ]] || return 1

    [[ -f "$candidate/state.json" || -f "$candidate/VERSION" || -f "$candidate/onboard_progress.json" || -d "$candidate/onboard" || -f "$candidate/scripts/lib/cheatsheet.sh" || -f "$candidate/zsh/acfs.zshrc" ]]
}

onboard_current_home_acfs_candidate() {
    local candidate="$_ONBOARD_DEFAULT_ACFS_HOME"
    local current_home="$_ONBOARD_CURRENT_HOME"
    local current_user=""
    local original_home=""
    local state_home=""
    local state_user=""
    local state_user_home=""

    [[ -z "${TARGET_HOME:-}${TARGET_USER:-}${ACFS_HOME:-}" ]] || return 1
    [[ -n "$candidate" && -n "$current_home" ]] || return 1
    [[ "$current_home" != "/root" ]] || return 1
    [[ -f "$candidate/state.json" ]] || return 1
    onboard_candidate_has_acfs_data "$candidate" || return 1

    if [[ "${_ONBOARD_ORIGINAL_HOME_WAS_SET:-false}" == true ]]; then
        original_home="$(onboard_sanitize_abs_nonroot_path "$_ONBOARD_ORIGINAL_HOME" 2>/dev/null || true)"
        [[ -n "$original_home" && "$original_home" == "$current_home" ]] || return 1
    fi

    current_user="$(onboard_resolve_current_user 2>/dev/null || true)"
    [[ -n "$current_user" && "$current_user" != "root" ]] || return 1

    state_home="$(onboard_read_state_string "$candidate/state.json" "target_home" 2>/dev/null || true)"
    [[ -z "$state_home" || "$state_home" == "$current_home" ]] || return 1

    state_user="$(onboard_read_state_string "$candidate/state.json" "target_user" 2>/dev/null || true)"
    if [[ -n "$state_user" && "$state_user" != "$current_user" ]]; then
        state_user_home="$(onboard_home_for_user "$state_user" 2>/dev/null || true)"
        [[ "$state_user_home" == "$current_home" ]] || return 1
    fi

    printf '%s\n' "$candidate"
}

onboard_validate_bin_dir_for_home() {
    local bin_dir="${1:-}"
    local base_home="${2:-}"
    local passwd_line=""
    local passwd_home=""
    local hinted_home=""

    bin_dir="$(onboard_sanitize_abs_nonroot_path "$bin_dir" 2>/dev/null || true)"
    [[ -n "$bin_dir" ]] || return 1
    base_home="$(onboard_sanitize_abs_nonroot_path "$base_home" 2>/dev/null || true)"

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
    hinted_home="$(onboard_sanitize_abs_nonroot_path "$hinted_home" 2>/dev/null || true)"
    if [[ -n "$hinted_home" ]] && [[ -n "$base_home" ]] && [[ "$hinted_home" != "$base_home" ]]; then
        return 1
    fi

    while IFS= read -r passwd_line; do
        passwd_home="$(onboard_passwd_home_from_entry "$passwd_line" 2>/dev/null || true)"
        [[ -n "$passwd_home" ]] || continue
        [[ -n "$base_home" && "$passwd_home" == "$base_home" ]] && continue
        if [[ "$bin_dir" == "$passwd_home" || "$bin_dir" == "$passwd_home/"* ]]; then
            return 1
        fi
    done < <(onboard_getent_passwd_entry 2>/dev/null || true)

    printf '%s\n' "$bin_dir"
}


onboard_resolve_acfs_home() {
    local installed_home=""
    local target_home=""
    local target_user=""
    local candidate=""
    local explicit_target_home=""

    _ONBOARD_ACFS_HOME_SOURCE=""

    installed_home="$(onboard_script_acfs_home 2>/dev/null || true)"
    if onboard_candidate_has_acfs_data "$installed_home"; then
        _ONBOARD_ACFS_HOME_SOURCE="script_acfs_home"
        printf '%s\n' "$installed_home"
        return 0
    fi

    if [[ -n "${SUDO_USER:-}" ]]; then
        target_home="$(onboard_existing_abs_home "$(onboard_home_for_user "$SUDO_USER" 2>/dev/null || true)" 2>/dev/null || true)"
        candidate="${target_home}/.acfs"
        if [[ -n "$target_home" ]] && onboard_candidate_has_acfs_data "$candidate"; then
            _ONBOARD_ACFS_HOME_SOURCE="sudo_user_home"
            printf '%s\n' "$candidate"
            return 0
        fi
    fi

    if [[ ! -f "$_ONBOARD_SYSTEM_STATE_FILE" ]] && onboard_candidate_has_acfs_data "$_ONBOARD_EXPLICIT_ACFS_HOME"; then
        _ONBOARD_ACFS_HOME_SOURCE="explicit_acfs_home"
        printf '%s\n' "$_ONBOARD_EXPLICIT_ACFS_HOME"
        return 0
    fi

    candidate="$(onboard_current_home_acfs_candidate 2>/dev/null || true)"
    if [[ -n "$candidate" ]]; then
        _ONBOARD_ACFS_HOME_SOURCE="current_home"
        printf '%s\n' "$candidate"
        return 0
    fi

    target_home="$(onboard_existing_abs_home "$(onboard_read_state_string "$_ONBOARD_SYSTEM_STATE_FILE" "target_home" 2>/dev/null || true)" 2>/dev/null || true)"
    candidate="${target_home}/.acfs"
    if [[ -n "$target_home" ]] && onboard_candidate_has_acfs_data "$candidate"; then
        _ONBOARD_ACFS_HOME_SOURCE="system_state_target_home"
        printf '%s\n' "$candidate"
        return 0
    fi

    target_user="$(onboard_read_state_string "$_ONBOARD_SYSTEM_STATE_FILE" "target_user" 2>/dev/null || true)"
    if [[ -n "$target_user" ]]; then
        if [[ -z "$target_home" ]]; then
            target_home="$(onboard_existing_abs_home "$(onboard_home_for_user "$target_user" 2>/dev/null || true)" 2>/dev/null || true)"
        fi
        candidate="${target_home}/.acfs"
        if [[ -n "$target_home" ]] && onboard_candidate_has_acfs_data "$candidate"; then
            _ONBOARD_ACFS_HOME_SOURCE="system_state_target_user"
            printf '%s\n' "$candidate"
            return 0
        fi
    fi

    if onboard_candidate_has_acfs_data "$_ONBOARD_EXPLICIT_ACFS_HOME"; then
        _ONBOARD_ACFS_HOME_SOURCE="explicit_acfs_home"
        printf '%s\n' "$_ONBOARD_EXPLICIT_ACFS_HOME"
        return 0
    fi

    explicit_target_home="$(onboard_resolve_explicit_runtime_home 2>/dev/null || true)"
    if [[ -n "$explicit_target_home" ]]; then
        candidate="${explicit_target_home}/.acfs"
        if onboard_candidate_has_acfs_data "$candidate"; then
            _ONBOARD_ACFS_HOME_SOURCE="explicit_target_home"
            printf '%s\n' "$candidate"
            return 0
        fi
    fi

    if [[ -n "${TARGET_HOME:-}" ]] || [[ -n "${TARGET_USER:-}" ]] || [[ -n "$_ONBOARD_EXPLICIT_TARGET_USER_RAW" ]]; then
        printf '%s\n' ""
        return 0
    fi

    if onboard_candidate_has_acfs_data "$_ONBOARD_DEFAULT_ACFS_HOME"; then
        _ONBOARD_ACFS_HOME_SOURCE="default_acfs_home"
        printf '%s\n' "$_ONBOARD_DEFAULT_ACFS_HOME"
        return 0
    fi

    if [[ -n "$_ONBOARD_DEFAULT_ACFS_HOME" ]]; then
        _ONBOARD_ACFS_HOME_SOURCE="default_acfs_home"
        printf '%s\n' "$_ONBOARD_DEFAULT_ACFS_HOME"
        return 0
    fi

    return 1
}

_ONBOARD_ACFS_HOME="$(onboard_resolve_acfs_home 2>/dev/null || true)"

onboard_resolve_runtime_home() {
    local target_home=""
    local target_user=""
    local acfs_path_home=""
    local current_candidate=""
    local state_target_home=""
    local state_target_user_home=""

    _ONBOARD_RUNTIME_HOME=""
    _ONBOARD_RUNTIME_HOME_SOURCE=""

    if onboard_candidate_has_acfs_data "$_ONBOARD_ACFS_HOME"; then
        acfs_path_home="$(onboard_acfs_home_target_home "$_ONBOARD_ACFS_HOME" 2>/dev/null || true)"
    fi

    current_candidate="$(onboard_current_home_acfs_candidate 2>/dev/null || true)"
    if [[ -n "$acfs_path_home" ]] && { [[ "${_ONBOARD_ACFS_HOME_SOURCE:-}" == "current_home" ]] || [[ -n "$current_candidate" && "$_ONBOARD_ACFS_HOME" == "$current_candidate" ]]; }; then
        _ONBOARD_RUNTIME_HOME="${acfs_path_home%/}"
        _ONBOARD_RUNTIME_HOME_SOURCE="current_home"
        return 0
    fi

    target_home="$(onboard_existing_abs_home "$(onboard_read_state_string "$_ONBOARD_SYSTEM_STATE_FILE" "target_home" 2>/dev/null || true)" 2>/dev/null || true)"
    if [[ -n "$target_home" ]]; then
        if ! onboard_candidate_has_acfs_data "$target_home/.acfs" && [[ -n "$acfs_path_home" ]] && onboard_path_looks_like_user_home "$acfs_path_home"; then
            _ONBOARD_RUNTIME_HOME="${acfs_path_home%/}"
            _ONBOARD_RUNTIME_HOME_SOURCE="acfs_home_path"
            return 0
        fi
        _ONBOARD_RUNTIME_HOME="${target_home%/}"
        _ONBOARD_RUNTIME_HOME_SOURCE="system_state_target_home"
        return 0
    fi

    target_user="$(onboard_read_state_string "$_ONBOARD_SYSTEM_STATE_FILE" "target_user" 2>/dev/null || true)"
    if [[ -n "$target_user" ]]; then
        target_home="$(onboard_existing_abs_home "$(onboard_home_for_user "$target_user" 2>/dev/null || true)" 2>/dev/null || true)"
        if [[ -n "$target_home" ]]; then
            _ONBOARD_RUNTIME_HOME="${target_home%/}"
            _ONBOARD_RUNTIME_HOME_SOURCE="system_state_target_user"
            return 0
        fi
    fi

    if onboard_candidate_has_acfs_data "$_ONBOARD_ACFS_HOME"; then
        state_target_home="$(onboard_existing_abs_home "$(onboard_read_state_string "$_ONBOARD_ACFS_HOME/state.json" "target_home" 2>/dev/null || true)" 2>/dev/null || true)"

        if [[ -n "$state_target_home" ]]; then
            if [[ -n "$acfs_path_home" ]] && [[ "$acfs_path_home" == "$state_target_home" ]]; then
                _ONBOARD_RUNTIME_HOME="${acfs_path_home%/}"
                _ONBOARD_RUNTIME_HOME_SOURCE="acfs_home_path"
                return 0
            fi
            if [[ -n "$acfs_path_home" ]] && onboard_path_looks_like_user_home "$acfs_path_home"; then
                _ONBOARD_RUNTIME_HOME="${acfs_path_home%/}"
                _ONBOARD_RUNTIME_HOME_SOURCE="acfs_home_path"
                return 0
            fi
            _ONBOARD_RUNTIME_HOME="${state_target_home%/}"
            _ONBOARD_RUNTIME_HOME_SOURCE="acfs_state_target_home"
            return 0
        fi

        if [[ -n "$acfs_path_home" ]]; then
            _ONBOARD_RUNTIME_HOME="${acfs_path_home%/}"
            _ONBOARD_RUNTIME_HOME_SOURCE="acfs_home_path"
            return 0
        fi

        target_user="$(onboard_read_state_string "$_ONBOARD_ACFS_HOME/state.json" "target_user" 2>/dev/null || true)"
        if [[ -n "$target_user" ]]; then
            state_target_user_home="$(onboard_existing_abs_home "$(onboard_home_for_user "$target_user" 2>/dev/null || true)" 2>/dev/null || true)"
            if [[ -n "$state_target_user_home" ]]; then
                _ONBOARD_RUNTIME_HOME="${state_target_user_home%/}"
                _ONBOARD_RUNTIME_HOME_SOURCE="acfs_state_target_user"
                return 0
            fi
        fi
    fi

    _ONBOARD_RUNTIME_HOME="${_ONBOARD_CURRENT_HOME:-/root}"
    _ONBOARD_RUNTIME_HOME_SOURCE="current_home"
    return 0
}

onboard_resolve_runtime_home >/dev/null 2>&1 || true

onboard_effective_runtime_home() {
    local runtime_home=""
    local explicit_runtime_home=""

    runtime_home="$(onboard_existing_abs_home "${_ONBOARD_RUNTIME_HOME:-}" 2>/dev/null || true)"

    if [[ -n "$_ONBOARD_EXPLICIT_TARGET_HOME" ]] || [[ -n "$_ONBOARD_EXPLICIT_TARGET_USER_RAW" ]]; then
        explicit_runtime_home="$(onboard_resolve_explicit_runtime_home 2>/dev/null || true)"
        if [[ -n "$explicit_runtime_home" ]]; then
            if [[ -n "$runtime_home" ]] && [[ "${_ONBOARD_RUNTIME_HOME_SOURCE:-}" != "current_home" ]]; then
                printf '%s\n' "$runtime_home"
                return 0
            fi
            printf '%s\n' "$explicit_runtime_home"
            return 0
        fi
        if [[ -n "$runtime_home" ]] && [[ "${_ONBOARD_RUNTIME_HOME_SOURCE:-}" != "current_home" ]]; then
            printf '%s\n' "$runtime_home"
            return 0
        fi
        return 1
    fi

    if [[ -n "$runtime_home" ]]; then
        printf '%s\n' "$runtime_home"
        return 0
    fi

    runtime_home="$(onboard_existing_abs_home "${_ONBOARD_CURRENT_HOME:-}" 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 1
    printf '%s\n' "$runtime_home"
}

# Read installation scope without importing the installer's mutable globals or
# executing its generated index. A damaged checkpoint is not an unscoped setup.
_ONBOARD_SELECTION_READY=false
_ONBOARD_SELECTION_MODE=invalid
_ONBOARD_INSTALL_MODE=""
_ONBOARD_INSTALL_MODE_SAVED=false
_ONBOARD_SELECTION_TARGET_HOME=""
_ONBOARD_SELECTION_TARGET_USER=""
_ONBOARD_SELECTION_FILE=""
declare -ga _ONBOARD_SELECTED_MODULES=()

onboard_load_module_selection() {
    _ONBOARD_SELECTION_READY=false
    _ONBOARD_SELECTION_MODE=invalid
    _ONBOARD_INSTALL_MODE=""
    _ONBOARD_INSTALL_MODE_SAVED=false
    _ONBOARD_SELECTED_MODULES=()
    local runtime_home="" legacy_runtime_home="" target_user="" passwd_user="" passwd_home=""
    local state_file="" default_state="" library="" catalog="" root=""
    local bash_bin="" parsed="" policy=""

    runtime_home="$(onboard_effective_runtime_home 2>/dev/null || true)"
    legacy_runtime_home="$runtime_home"
    # An installed ~/.acfs path identifies its owner independently of fields
    # inside the checkpoint being validated.
    if [[ "$_ONBOARD_ACFS_HOME" == */.acfs ]]; then
        runtime_home="${_ONBOARD_ACFS_HOME%/.acfs}"
    fi
    [[ "$runtime_home" == /* && "$runtime_home" != / ]] || {
        printf 'Cannot resolve the onboarding installation owner.\n' >&2
        return 1
    }
    while IFS=: read -r passwd_user _ _ _ _ passwd_home _; do
        if [[ "$passwd_home" == "$runtime_home" ]]; then
            target_user="$passwd_user"
            break
        fi
    done < <(onboard_getent_passwd_entry 2>/dev/null || true)
    if [[ -z "$target_user" ]]; then
        target_user="${_ONBOARD_EXPLICIT_TARGET_USER_RAW:-}"
        [[ -n "$target_user" ]] || target_user="$(onboard_resolve_current_user 2>/dev/null || true)"
    fi
    onboard_is_valid_username "$target_user" || {
        printf 'Cannot resolve a valid onboarding target user.\n' >&2
        return 1
    }
    default_state="${_ONBOARD_ACFS_HOME:-$runtime_home/.acfs}/state.json"
    state_file="${ACFS_STATE_FILE:-$default_state}"
    [[ "$state_file" == /* && "$state_file" != / ]] || {
        printf 'ACFS_STATE_FILE must name an absolute checkpoint file.\n' >&2
        return 1
    }
    _ONBOARD_SELECTION_TARGET_HOME="$runtime_home"
    _ONBOARD_SELECTION_TARGET_USER="$target_user"
    _ONBOARD_SELECTION_FILE="$state_file"
    if [[ "$state_file" == "$runtime_home/.acfs/state.json" ]]; then
        policy=allow-legacy-identity
        if [[ ! -e "$state_file" && ! -L "$state_file" ]]; then
            _ONBOARD_SELECTION_MODE=legacy
            _ONBOARD_INSTALL_MODE=vibe
            _ONBOARD_SELECTION_READY=true
            return 0
        fi
    fi

    for root in "$_ONBOARD_SCRIPT_DIR/.." "$_ONBOARD_SCRIPT_DIR/../.." "$_ONBOARD_ACFS_HOME"; do
        if [[ -f "$root/scripts/lib/state.sh" ]]; then
            library="$root/scripts/lib/state.sh"
            catalog="$root/scripts/generated/manifest_index.sh"
            break
        fi
    done
    bash_bin="$(onboard_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$library" || -z "$bash_bin" ]]; then
        printf 'Cannot validate onboarding selection; restore the complete ACFS runtime.\n' >&2
        return 1
    fi
    if ! parsed="$(PATH="$_ONBOARD_PRIVILEGED_PATH" "$bash_bin" --noprofile --norc -p -c '
        source "$1" || exit 1
        declare -F state_load_module_selection >/dev/null &&
            declare -F state_validate_module_selection_catalog_file >/dev/null || exit 1
        # Legacy installs may keep ACFS outside their recorded target home.
        # Recognize that contract only after parsing the actual default file;
        # malformed scope and every custom checkpoint still fail closed.
        if [[ "$2" == "$7" ]]; then
            state_load_module_selection "$2" || exit 1
        fi
        if [[ "$2" == "$7" && "$ACFS_STATE_SELECTION_MODE" == legacy ]]; then
            :
        elif [[ -n "$6" ]]; then
            state_load_module_selection "$2" "$3" "$4" "$6" || exit 1
        else
            state_load_module_selection "$2" "$3" "$4" || exit 1
        fi
        state_validate_module_selection_catalog_file "$5" || exit 1
        printf "%s\n" "$ACFS_STATE_SELECTION_MODE" "${ACFS_STATE_INSTALL_MODE:-unspecified}"
        if [[ "$ACFS_STATE_SELECTION_MODE" == scoped ]]; then
            printf "%s\n" "${ACFS_STATE_SELECTED_MODULES[@]}"
        fi
    ' _ "$library" "$state_file" "$runtime_home" "$target_user" "$catalog" "$policy" "$default_state")"; then
        printf 'Saved onboarding selection is invalid or belongs to another installation; no progress or authentication changes were made.\n' >&2
        return 1
    fi
    local -a records=()
    mapfile -t records <<< "$parsed"
    case "${records[0]:-}" in
        legacy|scoped) _ONBOARD_SELECTION_MODE="${records[0]}" ;;
        *) return 1 ;;
    esac
    case "${records[1]:-}" in
        safe|vibe)
            _ONBOARD_INSTALL_MODE="${records[1]}"
            _ONBOARD_INSTALL_MODE_SAVED=true
            ;;
        unspecified) _ONBOARD_INSTALL_MODE=safe ;;
        *) return 1 ;;
    esac
    _ONBOARD_SELECTED_MODULES=("${records[@]:2}")
    if [[ "$_ONBOARD_SELECTION_MODE" == legacy && "$state_file" == "$default_state" ]]; then
        # Retain the pre-selection resolver for old relocated installations.
        # Scoped installs always remain bound to the independent owner above.
        if [[ "$legacy_runtime_home" == /* && "$legacy_runtime_home" != / ]]; then
            _ONBOARD_SELECTION_TARGET_HOME="$legacy_runtime_home"
        fi
        target_user="$(onboard_read_state_string "$state_file" target_user 2>/dev/null || true)"
        if onboard_is_valid_username "$target_user"; then
            _ONBOARD_SELECTION_TARGET_USER="$target_user"
        fi
    fi
    _ONBOARD_SELECTION_READY=true
}

onboard_ensure_module_selection() {
    # One screen renders one validated snapshot. Direct calls reload, including
    # after a caller switches checkpoints or repairs the existing checkpoint.
    if [[ "${_ONBOARD_AUTH_SCOPE_SNAPSHOT:-false}" == true && "$_ONBOARD_SELECTION_READY" == true ]]; then
        return 0
    fi
    onboard_load_module_selection
}

onboard_service_module() {
    case "${1:-}" in
        tailscale) printf '%s\n' network.tailscale ;;
        github) printf '%s\n' cli.modern ;;
        claude|codex|antigravity|gemini|opencode|omp|grok) printf 'agents.%s\n' "$1" ;;
        pi) printf '%s\n' stack.pi_agent_rust ;;
        vercel|supabase) printf 'cloud.%s\n' "$1" ;;
        cloudflare|wrangler) printf '%s\n' cloud.wrangler ;;
        *) return 1 ;;
    esac
}

onboard_service_is_selected() {
    local wanted=""
    wanted="$(onboard_service_module "${1:-}")" || return 1
    onboard_module_is_selected "$wanted"
}

onboard_module_is_selected() {
    local wanted="${1:-}" module=""
    [[ -n "$wanted" ]] || return 1
    case "$_ONBOARD_SELECTION_MODE" in
        legacy) return 0 ;;
        scoped)
            for module in "${_ONBOARD_SELECTED_MODULES[@]}"; do
                [[ "$module" != "$wanted" ]] || return 0
            done
            return 1
            ;;
        *) return 2 ;;
    esac
}

onboard_preferred_bin_dir() {
    local runtime_home="${1:-}"
    local candidate=""
    local state_file="$_ONBOARD_ACFS_HOME/state.json"
    local selection_bound=false

    if [[ -z "$runtime_home" ]]; then
        runtime_home="$(onboard_effective_runtime_home 2>/dev/null || true)"
    fi
    runtime_home="$(onboard_existing_abs_home "$runtime_home" 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 1

    # Auth/setup already validated the selected checkpoint. Its bin directory
    # must take precedence even when another installation checkpoint exists.
    # Older scoped snapshots without bin_dir can still use the explicit bin
    # environment or standard user path, but never borrow another checkpoint.
    if [[ "$_ONBOARD_SELECTION_READY" == true ]] &&
        { [[ "$_ONBOARD_SELECTION_MODE" == scoped ]] || [[ -n "${ACFS_STATE_FILE:-}" ]]; }; then
        state_file="$_ONBOARD_SELECTION_FILE"
        selection_bound=true
    fi
    candidate="$(onboard_sanitize_abs_nonroot_path "$(onboard_read_state_string "$state_file" "bin_dir" 2>/dev/null || true)" 2>/dev/null || true)"
    candidate="$(onboard_validate_bin_dir_for_home "$candidate" "$runtime_home" 2>/dev/null || true)"
    if [[ -n "$candidate" ]]; then
        printf '%s\n' "$candidate"
        return 0
    fi

    if [[ "$selection_bound" != true ]]; then
        candidate="$(onboard_sanitize_abs_nonroot_path "$(onboard_read_state_string "$_ONBOARD_SYSTEM_STATE_FILE" "bin_dir" 2>/dev/null || true)" 2>/dev/null || true)"
        candidate="$(onboard_validate_bin_dir_for_home "$candidate" "$runtime_home" 2>/dev/null || true)"
        if [[ -n "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    fi

    candidate="$(onboard_sanitize_abs_nonroot_path "${ACFS_BIN_DIR:-}" 2>/dev/null || true)"
    candidate="$(onboard_validate_bin_dir_for_home "$candidate" "$runtime_home" 2>/dev/null || true)"
    if [[ -n "$candidate" ]]; then
        printf '%s\n' "$candidate"
        return 0
    fi

    printf '%s\n' "$runtime_home/.local/bin"
}

onboard_runtime_binary_path() {
    local name="${1:-}"
    local runtime_home=""
    local primary_bin_dir=""
    local candidate=""
    local path_dir=""
    local sanitized_dir=""
    local -a path_entries=()

    [[ -n "$name" ]] || return 1
    case "$name" in
        .|..) return 1 ;;
        *[!A-Za-z0-9._+-]*) return 1 ;;
    esac

    # A root-owned onboard process must never execute a binary from the target
    # user's writable home. Auth checks are advisory, so failing closed as "not
    # installed" is safer than crossing that privilege boundary. Installer
    # verification and normal onboarding run as the target user and retain the
    # user-scoped search below.
    if [[ "$EUID" -eq 0 ]]; then
        onboard_system_binary_path "$name"
        return $?
    fi

    runtime_home="$(onboard_effective_runtime_home 2>/dev/null || true)"
    [[ -n "$runtime_home" ]] || return 1

    primary_bin_dir="$(onboard_preferred_bin_dir "$runtime_home" 2>/dev/null || true)"
    [[ -n "$primary_bin_dir" ]] || primary_bin_dir="$runtime_home/.local/bin"

    for candidate in \
        "$primary_bin_dir/$name" \
        "$runtime_home/.local/bin/$name" \
        "$runtime_home/.acfs/bin/$name" \
        "$runtime_home/.cargo/bin/$name" \
        "$runtime_home/.bun/bin/$name" \
        "$runtime_home/.atuin/bin/$name" \
        "$runtime_home/go/bin/$name" \
        "$runtime_home/google-cloud-sdk/bin/$name" \
        "/usr/local/go/bin/$name" \
        "/usr/local/bin/$name" \
        "/usr/local/sbin/$name" \
        "/usr/bin/$name" \
        "/bin/$name" \
        "/snap/bin/$name"; do
        if [[ -x "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    IFS=':' read -r -a path_entries <<< "${PATH:-}"
    for path_dir in "${path_entries[@]}"; do
        sanitized_dir="$(onboard_sanitize_abs_nonroot_path "$path_dir" 2>/dev/null || true)"
        [[ -n "$sanitized_dir" ]] || continue
        case "$sanitized_dir" in
            "$runtime_home"|"$runtime_home"/*)
                candidate="$sanitized_dir/$name"
                if [[ -x "$candidate" ]]; then
                    printf '%s\n' "$candidate"
                    return 0
                fi
                ;;
        esac
    done

    return 1
}
LESSONS_DIR="${ACFS_LESSONS_DIR:-${_ONBOARD_ACFS_HOME:+$_ONBOARD_ACFS_HOME/onboard/lessons}}"
PROGRESS_FILE="${ACFS_PROGRESS_FILE:-${_ONBOARD_ACFS_HOME:+$_ONBOARD_ACFS_HOME/onboard_progress.json}}"
if [[ -z "$LESSONS_DIR" ]]; then
    LESSONS_DIR="$_ONBOARD_FALLBACK_TMPDIR/acfs-onboard-empty-lessons"
fi
if [[ -z "$PROGRESS_FILE" ]]; then
    PROGRESS_FILE="$_ONBOARD_FALLBACK_TMPDIR/acfs-onboard-progress.${UID:-$(id -u 2>/dev/null || printf 0)}.$$.json"
fi
PROGRESS_LOCK_FILE="${PROGRESS_FILE}.lock"
VERSION="0.1.0"
MENU_SEPARATOR="─────────────────────────────────"

# ─────────────────────────────────────────────────────────────────────────────
# Signal Handling — clean exit on Ctrl+C / SIGTERM
# ─────────────────────────────────────────────────────────────────────────────
_ONBOARD_ACTIVE_PROGRESS_LOCK=""

_onboard_release_active_progress_lock() {
    if [[ -n "${_ONBOARD_ACTIVE_PROGRESS_LOCK:-}" ]] \
        && declare -F onboard_release_progress_lock >/dev/null 2>&1; then
        onboard_release_progress_lock "$_ONBOARD_ACTIVE_PROGRESS_LOCK"
    fi
    _ONBOARD_ACTIVE_PROGRESS_LOCK=""
}

_onboard_cleanup() {
    local exit_code="${1:-130}"
    _onboard_release_active_progress_lock
    printf '\033[?25h' 2>/dev/null   # Restore cursor visibility
    stty echo 2>/dev/null || true    # Re-enable echo if gum disabled it
    printf '\n' 2>/dev/null || true  # Clean newline so shell prompt isn't mangled
    exit "$exit_code"
}
if [[ "$_ONBOARD_WAS_SOURCED" != "true" ]]; then
    trap '_onboard_cleanup 130' INT
    trap '_onboard_cleanup 143' TERM
    trap '_onboard_cleanup 129' HUP
    trap _onboard_release_active_progress_lock EXIT
fi

# Source gum_ui library if available for consistent theming
for candidate in \
    "$_ONBOARD_SCRIPT_DIR/../scripts/lib/gum_ui.sh" \
    "$_ONBOARD_SCRIPT_DIR/../../scripts/lib/gum_ui.sh" \
    "$_ONBOARD_ACFS_HOME/scripts/lib/gum_ui.sh"; do
    if [[ -f "$candidate" ]]; then
        # shellcheck disable=SC1090,SC1091
        source "$candidate"
        break
    fi
done

if [[ -z "${ACFS_LOCAL_PROGRESS_FILE:-}" && -n "$_ONBOARD_ACFS_HOME" ]]; then
    ACFS_LOCAL_PROGRESS_FILE="$_ONBOARD_ACFS_HOME/local_progress.json"
fi
for candidate in \
    "$_ONBOARD_SCRIPT_DIR/../scripts/lib/progress.sh" \
    "$_ONBOARD_SCRIPT_DIR/../../scripts/lib/progress.sh" \
    "$_ONBOARD_ACFS_HOME/scripts/lib/progress.sh"; do
    if [[ -f "$candidate" ]]; then
        # shellcheck disable=SC1090,SC1091
        source "$candidate" 2>/dev/null || true
        break
    fi
done

# Dynamic lesson discovery
# Finds all *.md files in LESSONS_DIR, sorted by filename
# Extracts titles from the first "# Title" line in each file
declare -ga LESSON_TITLES=()
declare -ga LESSON_FILES=()
declare -ga LESSON_NUMBERS=()
declare -gA LESSON_INDEX_BY_NUMBER=()
# Version-1 progress uses indexes into the complete file list. Keep that
# numbering independently of which lessons this installation offers.
declare -ga LESSON_CATALOG_NUMBERS=()
declare -gA LESSON_CATALOG_FILES=()
declare -gA LESSON_REQUIRED_MODULES=(
    [03_tmux_basics.md]="cli.modern"
    [08_keeping_updated.md]="acfs.update"
    [09_ru.md]="stack.ru"
    [10_dcg.md]="stack.dcg"
    [11_meta_skill.md]="stack.meta_skill"
    [12_jfp.md]="stack.jeffreysprompts"
    [13_apr.md]="stack.automated_plan_reviser"
    [14_pt.md]="stack.process_triage"
    [15_xf.md]="utils.xf"
    [16_beads_rust.md]="stack.beads_rust"
    [17_rch.md]="stack.rch"
    [18_wa.md]="stack.wezterm_automata"
    [19_brenner_bot.md]="stack.brenner_bot"
    [20_newproj.md]="acfs.doctor"
    [21_git_strategy.md]="stack.mcp_agent_mail"
    [22_swarm_coordination.md]="acfs.doctor stack.beads_rust stack.beads_viewer stack.cass stack.cm stack.mcp_agent_mail stack.rch stack.ultimate_bug_scanner"
    [23_srps.md]="stack.srps"
    [33_fsfs.md]="stack.frankensearch"
    [34_sbh.md]="stack.storage_ballast_helper"
    [35_casr.md]="stack.cross_agent_session_resumer"
    [36_dsr.md]="stack.doodlestein_self_releaser"
    [37_asb.md]="stack.agent_settings_backup"
    [38_pcr.md]="stack.pcr"
    [39_ee.md]="stack.eidetic_engine_cli"
    [40_fmd.md]="stack.franken_markdown"
    [41_pi.md]="stack.pi_agent_rust"
    [42_pfr.md]="stack.power_failure_resumer"
)
NUM_LESSONS=0

extract_lesson_number() {
    local basename=$1

    if [[ "$basename" =~ ^([0-9]+)(_|$) ]]; then
        printf '%d\n' "$((10#${BASH_REMATCH[1]}))"
        return 0
    fi

    return 1
}

get_lesson_number() {
    local idx=$1

    if [[ "$idx" =~ ^[0-9]+$ ]] && (( idx >= 0 && idx < ${#LESSON_NUMBERS[@]} )); then
        printf '%s\n' "${LESSON_NUMBERS[$idx]}"
        return 0
    fi

    return 1
}

get_lesson_index_by_number() {
    local lesson_number=$1

    if [[ -n "${LESSON_INDEX_BY_NUMBER[$lesson_number]+x}" ]]; then
        printf '%s\n' "${LESSON_INDEX_BY_NUMBER[$lesson_number]}"
        return 0
    fi

    return 1
}

canonical_lesson_number() {
    local val="${1:-}"
    [[ -n "$val" ]] || return 1
    # If val is a valid array index, resolve to that lesson's number
    if [[ "$val" =~ ^[0-9]+$ ]] && (( val >= 0 && val < ${#LESSON_NUMBERS[@]} )); then
        printf '%s\n' "${LESSON_NUMBERS[$val]}"
        return 0
    fi
    # Check if val is a known lesson number
    if [[ -n "${LESSON_INDEX_BY_NUMBER[$val]+x}" ]]; then
        printf '%s\n' "$val"
        return 0
    fi
    return 1
}

canonical_lesson_index() {
    local val="${1:-}"
    [[ -n "$val" ]] || return 1
    # If val is already a valid array index, return it
    if [[ "$val" =~ ^[0-9]+$ ]] && (( val >= 0 && val < NUM_LESSONS )); then
        printf '%s\n' "$val"
        return 0
    fi
    # Check if val is a known lesson number
    if [[ -n "${LESSON_INDEX_BY_NUMBER[$val]+x}" ]]; then
        printf '%s\n' "${LESSON_INDEX_BY_NUMBER[$val]}"
        return 0
    fi
    return 1
}

get_current_index() {
    local current_num
    current_num="$(get_current 2>/dev/null || printf '0')"
    local idx
    idx="$(get_lesson_index_by_number "$current_num" || true)"
    if [[ -n "$idx" ]]; then
        printf '%s\n' "$idx"
    else
        # Version-2 progress stores stable lesson numbers, not array indexes.
        # If a lesson was removed or renamed, never reinterpret its old number
        # as a different lesson's current index.
        get_next_incomplete
    fi
}

discover_lessons() {
    LESSON_TITLES=()
    LESSON_FILES=()
    LESSON_NUMBERS=()
    LESSON_INDEX_BY_NUMBER=()
    LESSON_CATALOG_NUMBERS=()
    LESSON_CATALOG_FILES=()
    NUM_LESSONS=0
    local scoped="${1:-false}" module

    if [[ ! -d "$LESSONS_DIR" ]]; then
        return
    fi

    # Find all markdown files, sorted by name (handles NN_ prefix ordering)
    # Using plain sort -z for portability (works on macOS/BSD)
    # Lesson files named 00_xxx, 01_xxx sort correctly with alphanumeric sort
    while IFS= read -r -d '' file; do
        local basename
        local lesson_number
        local lesson_index
        basename=$(basename "$file")

        lesson_number="$(extract_lesson_number "$basename" || true)"
        if [[ -z "$lesson_number" ]]; then
            lesson_number="$(( ${#LESSON_CATALOG_NUMBERS[@]} ))"
        fi

        if [[ -n "${LESSON_CATALOG_FILES[$lesson_number]+x}" ]]; then
            local prev_file="${LESSON_CATALOG_FILES[$lesson_number]}"
            echo -e "${YELLOW:-}Warning: duplicate lesson number ${lesson_number} in ${basename} (already assigned to ${prev_file}); assigning unique fallback number.${NC:-}" >&2
            local fallback_num="${#LESSON_CATALOG_NUMBERS[@]}"
            while [[ -n "${LESSON_CATALOG_FILES[$fallback_num]+x}" ]]; do
                ((fallback_num += 100))
            done
            lesson_number="$fallback_num"
        fi

        LESSON_CATALOG_NUMBERS+=("$lesson_number")
        LESSON_CATALOG_FILES["$lesson_number"]="$basename"
        if [[ "$scoped" == true ]]; then
            for module in ${LESSON_REQUIRED_MODULES[$basename]:-}; do
                onboard_module_is_selected "$module" || continue 2
            done
        fi

        LESSON_FILES+=("$basename")
        LESSON_NUMBERS+=("$lesson_number")
        lesson_index=$(( ${#LESSON_FILES[@]} - 1 ))
        LESSON_INDEX_BY_NUMBER["$lesson_number"]="$lesson_index"

        # Extract title from first "# " line
        local title
        title=$({ grep -m1 "^# " "$file" 2>/dev/null || true; } | sed 's/^# //' | head -n 1)
        # Fallback to filename if no title found
        if [[ -z "$title" ]]; then
            title="${basename%.md}"
        fi
        LESSON_TITLES+=("$title")
    done < <(find "$LESSONS_DIR" -maxdepth 1 -name "*.md" -print0 2>/dev/null | sort -z)
    NUM_LESSONS=${#LESSON_FILES[@]}
}

# Lesson summaries - key learning points for celebration screen (pipe-separated)
declare -gA LESSON_SUMMARIES=(
    [0]="Understanding the ACFS philosophy|How AI agents fit into development|Your path to productivity"
    [1]="Navigating with pwd, ls, cd|Creating files and directories|Understanding file paths"
    [2]="SSH key-based authentication|Keeping sessions alive|Remote work best practices"
    [3]="Creating and managing sessions|Window and pane navigation|Session persistence"
    [4]="Your selected agent commands|Saved Safe/Vibe policy|Reviewing provider setup before a task"
    [5]="Choosing a workspace for your selected agents|Reviewing launch policy|Starting a focused task"
    [6]="Using the prompt palette|Common prompts and shortcuts|Customizing your workflow"
    [7]="The agentic development loop|Continuous improvement|Measuring productivity"
    [8]="Keeping tools updated|Staying current with AI agents|Community resources"
    [9]="Multi-repo sync with ru sync|Logical commits via ru commit-sweep|Parallel workflow automation"
    [10]="DCG command safety|Protection packs|Allow-once workflow"
    [21]="Single-branch model for agent swarms|File reservations replace branches|Preventing conflicts with Agent Mail"
)

# Verify the installed tutorial without initializing/migrating progress,
# recording milestones, prompting, or starting authentication. Recovery help
# deliberately remains usable even when these runtime dependencies are broken.
onboard_check_runtime() {
    local library="" catalog="" root="" bash_bin="" lesson=""

    onboard_load_module_selection || return 1

    for root in "$_ONBOARD_SCRIPT_DIR/.." "$_ONBOARD_SCRIPT_DIR/../.." "$_ONBOARD_ACFS_HOME"; do
        if [[ -f "$root/scripts/lib/state.sh" ]]; then
            library="$root/scripts/lib/state.sh"
            catalog="$root/scripts/generated/manifest_index.sh"
            break
        fi
    done
    bash_bin="$(onboard_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$library" || -z "$bash_bin" ]]; then
        printf 'Onboarding runtime is incomplete; re-run the ACFS installer or update to restore state.sh and the module catalogue.\n' >&2
        return 1
    fi
    # Legacy installs can omit a checkpoint, but verification still needs a
    # complete runtime. Parse the catalogue as data through the shared parser;
    # do not execute the generated index or change the accepted saved scope.
    if ! PATH="$_ONBOARD_PRIVILEGED_PATH" "$bash_bin" --noprofile --norc -p -c '
        source "$1" || exit 1
        declare -F state_load_module_selection >/dev/null &&
            declare -F state_validate_module_selection_catalog_file >/dev/null || exit 1
        ACFS_STATE_SELECTION_MODE=scoped
        ACFS_STATE_SELECTED_MODULES=(acfs.onboard)
        state_validate_module_selection_catalog_file "$2"
    ' _ "$library" "$catalog"; then
        printf 'Cannot validate the onboarding runtime; re-run the ACFS installer or update to restore state.sh and the module catalogue.\n' >&2
        return 1
    fi

    if (( NUM_LESSONS == 0 )); then
        printf 'No onboarding lessons are available in %s; re-run the ACFS installer or update to restore the tutorial.\n' "$LESSONS_DIR" >&2
        return 1
    fi
    for lesson in "${LESSON_FILES[@]}"; do
        if [[ ! -f "$LESSONS_DIR/$lesson" || ! -r "$LESSONS_DIR/$lesson" || ! -s "$LESSONS_DIR/$lesson" ]]; then
            printf 'Onboarding lesson is missing, unreadable, or empty: %s. Re-run the ACFS installer or update to restore the tutorial.\n' "$LESSONS_DIR/$lesson" >&2
            return 1
        fi
        onboard_lesson_markdown "$LESSONS_DIR/$lesson" --check-template >/dev/null || return 1
    done
    printf 'Onboarding runtime is ready (%d lessons).\n' "$NUM_LESSONS"
}

# Service definitions for authentication flow
declare -ga AUTH_SERVICES=(
    "tailscale"
    "claude"
    "codex"
    "antigravity"
    "github"
    "vercel"
    "supabase"
    "cloudflare"
)

# These agents are shown when explicitly present in the saved installation
# scope. Keep the original service roster for installations without a selection.
declare -ga AUTH_SELECTED_AGENT_SERVICES=("gemini" "opencode" "omp" "grok" "pi")

declare -gA AUTH_SERVICE_NAMES=(
    [tailscale]="Tailscale"
    [claude]="Claude Code"
    [codex]="Codex CLI"
    [antigravity]="Antigravity CLI"
    [gemini]="Gemini CLI"
    [opencode]="OpenCode"
    [omp]="oh-my-pi"
    [grok]="Grok CLI"
    [pi]="Pi Agent"
    [github]="GitHub"
    [vercel]="Vercel"
    [supabase]="Supabase"
    [cloudflare]="Cloudflare"
)

declare -gA AUTH_SERVICE_DESCRIPTIONS=(
    [tailscale]="Secure VPS access via private network"
    [claude]="Anthropic's AI coding agent"
    [codex]="OpenAI's AI coding agent"
    [antigravity]="Google's AI coding agent"
    [gemini]="Legacy Google coding agent (explicitly selected)"
    [opencode]="Coding agent with provider and model selection"
    [omp]="Multi-provider coding agent with local-model support"
    [grok]="xAI's terminal coding agent"
    [pi]="Native coding agent with provider and local-model support"
    [github]="Code hosting and version control"
    [vercel]="Frontend deployment platform"
    [supabase]="Database and auth backend"
    [cloudflare]="CDN and edge computing"
)

declare -gA AUTH_SERVICE_COMMANDS=(
    [tailscale]="sudo tailscale up"
    [claude]="claude"
    [codex]="codex login --device-auth"
    [antigravity]="agy"
    [gemini]="gemini"
    [opencode]="opencode"
    [omp]="omp"
    [grok]="grok"
    [pi]="pi"
    [github]="gh auth login"
    [vercel]="vercel login"
    [supabase]="supabase login --token YOUR_SUPABASE_ACCESS_TOKEN"
    [cloudflare]="export CLOUDFLARE_API_TOKEN=\"your-token-here\""
)

auth_service_guidance() {
    local service=$1

    case "$service" in
        codex)
            cat <<'EOF'
Use device auth on a headless VPS. If your account does not offer device auth yet,
use the SSH tunnel fallback from the website wizard so the localhost callback works.
EOF
            ;;
        antigravity)
            cat <<'EOF'
Run `agy` and complete the Google authentication flow for Antigravity. ACFS
launches it through the locked agy policy so the model, permissions, and DCG hook
stay pinned after login.
EOF
            ;;
        gemini)
            cat <<'EOF'
Run `gemini` for this explicitly selected legacy agent and follow its provider
setup prompts. Stored credential metadata does not prove that a provider accepts
the credentials; verify the selected provider and model before your first task.
EOF
            ;;
        opencode)
            cat <<'EOF'
Run `opencode auth list` to inspect connected accounts. If a provider needs
authentication, use `opencode auth login`. In `opencode`, use `/connect` and
`/models` to choose the provider and model for your project.
ACFS has not verified this agent's provider configuration or authentication.
EOF
            ;;
        omp)
            cat <<'EOF'
Start `omp`, then use `/model` to select a provider and model. Use `/login` only
when the selected provider requires authentication; local models may need no
login. ACFS has not verified this agent's provider configuration or authentication.
EOF
            ;;
        grok)
            cat <<'EOF'
Start `grok` to review your setup. If sign-in is needed on a headless VPS, run
`grok login --device-auth` and complete the device flow in your browser.
ACFS has not verified this agent's provider configuration or authentication.
EOF
            ;;
        pi)
            cat <<'EOF'
Start `pi` and choose the provider and model for your project. Use `/login` only
when that provider requires authentication; local models may need no login.
ACFS has not verified this agent's provider configuration or authentication and
does not execute credential commands from your configuration.
EOF
            ;;
        vercel)
            cat <<'EOF'
Vercel CLI now supports a headless-safe device login flow, so `vercel login`
works directly on a VPS. If you need non-interactive auth for automation, export
VERCEL_TOKEN in your shell config instead.
EOF
            ;;
        supabase)
            cat <<'EOF'
Create a Supabase access token in your browser first, then pass it with --token
or export SUPABASE_ACCESS_TOKEN in your shell config for later commands.
EOF
            ;;
        cloudflare)
            cat <<'EOF'
Use API tokens on a headless VPS instead of wrangler login. Add
CLOUDFLARE_API_TOKEN to your shell config, and set CLOUDFLARE_ACCOUNT_ID too if
the commands you plan to run require it.
EOF
            ;;
        *)
            cat <<'EOF'
This will open a browser or print an auth URL/code flow.
Follow the prompts to complete authentication.
EOF
            ;;
    esac
}

# Colors (works in most terminals) - fallback if gum_ui not loaded
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
MAGENTA='\033[0;35m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m' # No Color

# Catppuccin Mocha color scheme (if not already set by gum_ui)
ACFS_PRIMARY="${ACFS_PRIMARY:-#89b4fa}"
ACFS_SECONDARY="${ACFS_SECONDARY:-#74c7ec}"
ACFS_SUCCESS="${ACFS_SUCCESS:-#a6e3a1}"
ACFS_WARNING="${ACFS_WARNING:-#f9e2af}"
ACFS_ERROR="${ACFS_ERROR:-#f38ba8}"
ACFS_MUTED="${ACFS_MUTED:-#6c7086}"
ACFS_ACCENT="${ACFS_ACCENT:-#cba6f7}"
ACFS_PINK="${ACFS_PINK:-#f5c2e7}"
ACFS_TEAL="${ACFS_TEAL:-#94e2d5}"

# ─────────────────────────────────────────────────────────────────────────────
# Utility Functions
# ─────────────────────────────────────────────────────────────────────────────

# Check if gum is available
has_gum() {
    command -v gum &>/dev/null
}

has_interactive_tty() {
    [[ -t 0 && -t 1 ]]
}

has_gum_ui() {
    has_gum && has_interactive_tty
}

# Check if glow is available (for markdown rendering)
has_glow() {
    command -v glow &>/dev/null
}

has_nonblank_value() {
    local value="${1-}"
    [[ -n "${value//[[:space:]]/}" ]]
}

normalize_config_value() {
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

has_unresolved_shell_expression() {
    local normalized
    normalized="$(normalize_config_value "${1-}")"

    # Startup files are parsed as text, not sourced. A dollar expansion or
    # command substitution therefore remains unresolved and is not evidence of
    # an actual credential. Environment values are checked separately after the
    # caller's shell has already performed any legitimate expansion.
    case "$normalized" in
        *'$'*|*'`'*) return 0 ;;
    esac
    return 1
}

is_placeholder_secret() {
    local normalized
    normalized="$(normalize_config_value "${1-}")"
    normalized="${normalized,,}"

    case "$normalized" in
        your-token-here|your_token_here|your-token|your_token|your_api_key|your-api-key|your_github_token|your_openai_api_key|your_claude_token|your_vercel_token|your_supabase_access_token|your_cloudflare_api_token|your_gemini_api_key|your-gemini-api-key|your_google_api_key|your_project_id|your_project_location|replace-me|change-me|changeme|"<token>"|"<api-key>"|"<secret>")
            return 0
            ;;
    esac

    return 1
}

has_usable_secret() {
    local normalized
    normalized="$(normalize_config_value "${1-}")"
    has_nonblank_value "$normalized" && ! is_placeholder_secret "$normalized"
}

json_file_has_usable_jq_value() {
    local file_path="${1:-}"
    local jq_expr="${2:-}"
    local candidate=""

    [[ -s "$file_path" ]] || return 1
    [[ -n "$jq_expr" ]] || return 1
    command -v jq >/dev/null 2>&1 || return 1

    while IFS= read -r candidate; do
        if has_usable_secret "$candidate"; then
            return 0
        fi
    done < <(jq -r "$jq_expr" "$file_path" 2>/dev/null || true)

    return 1
}

json_file_has_usable_string_key() {
    local file_path="${1:-}"
    shift || true

    [[ -s "$file_path" ]] || return 1

    local key=""
    local regex=""
    local line=""
    for key in "$@"; do
        [[ -n "$key" ]] || continue
        regex="\"${key}\"[[:space:]]*:[[:space:]]*\"([^\"]+)\""
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" =~ $regex ]] && has_usable_secret "${BASH_REMATCH[1]}"; then
                return 0
            fi
        done < "$file_path"
    done

    return 1
}

file_has_usable_secret() {
    local file=$1
    local value=""

    [[ -f "$file" ]] || return 1
    value="$(cat "$file" 2>/dev/null || true)"
    has_usable_secret "$value"
}

strip_shell_inline_comment() {
    local value="${1-}"
    local quote=""
    local char=""
    local prev=""
    local i

    for (( i = 0; i < ${#value}; i++ )); do
        char="${value:i:1}"

        if [[ -n "$quote" ]]; then
            if [[ "$char" == "\\" ]]; then
                (( i += 1 ))
                continue
            fi
            if [[ "$char" == "$quote" ]]; then
                quote=""
            fi
            continue
        fi

        if [[ "$char" == '"' || "$char" == "'" ]]; then
            quote="$char"
            continue
        fi

        if [[ "$char" == "#" ]]; then
            if (( i == 0 )); then
                printf '%s\n' "${value:0:i}"
                return 0
            fi
            prev="${value:i-1:1}"
            case "$prev" in
                [[:space:]])
                    printf '%s\n' "${value:0:i}"
                    return 0
                    ;;
            esac
        fi
    done

    printf '%s\n' "$value"
}

read_configured_var_from_file() {
    local var_name=$1
    local file_path=$2
    [[ -f "$file_path" ]] || return 1

    local line=""
    local regex="^[[:space:]]*(export[[:space:]]+)?${var_name}[[:space:]]*=(.*)$"
    local configured_value=""
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        if [[ "$line" =~ $regex ]]; then
            local value="${BASH_REMATCH[2]}"
            value="$(strip_shell_inline_comment "$value")"
            value="$(normalize_config_value "$value")"
            configured_value="$value"
        fi
    done < "$file_path"

    if has_nonblank_value "$configured_value" && ! has_unresolved_shell_expression "$configured_value"; then
        printf '%s\n' "$configured_value"
        return 0
    fi

    return 1
}

get_configured_secret() {
    local var_name=$1
    shift
    local env_value="${!var_name-}"
    if has_usable_secret "$env_value"; then
        normalize_config_value "$env_value"
        return 0
    fi

    local file_path=""
    local configured_value=""
    for file_path in "$@"; do
        configured_value="$(read_configured_var_from_file "$var_name" "$file_path" || true)"
        if has_usable_secret "$configured_value"; then
            printf '%s\n' "$configured_value"
            return 0
        fi
    done

    return 1
}

compact_progress_json() {
    [[ -f "$PROGRESS_FILE" ]] || return 1
    tr -d '[:space:]' < "$PROGRESS_FILE" 2>/dev/null
}

progress_file_is_valid() {
    [[ -f "$PROGRESS_FILE" && -s "$PROGRESS_FILE" ]] || return 1

    if command -v jq &>/dev/null; then
        jq -e '
            (type == "object") and
            (.completed? | type == "array") and
            ([.completed[]? | select(
                (type != "number") or (floor != .) or (. < 0)
            )] | length == 0) and
            (
                (.current? == null) or
                ((.current | type) == "number" and (.current | floor) == .current and .current >= 0)
            ) and
            (
                (.version? == null) or
                ((.version | type) == "number" and (.version | floor) == .version and .version >= 1)
            )
        ' "$PROGRESS_FILE" >/dev/null 2>&1
        return $?
    fi

    local compact
    compact="$(compact_progress_json || true)"
    [[ -n "$compact" ]] || return 1
    [[ "$compact" =~ \"completed\":\[([0-9]+(,[0-9]+)*)?\] ]] || return 1
    # Accept null like the jq branch does, or a valid file written while jq
    # was installed gets flagged malformed and needlessly backed up/reset.
    [[ "$compact" =~ \"current\":(null|[0-9]+) ]] || return 1

    return 0
}

onboard_acquire_progress_lock() {
    local lock_fd_var="$1"
    local progress_dir
    progress_dir="$(dirname "$PROGRESS_FILE")"
    mkdir -p "$progress_dir" 2>/dev/null || true

    if [[ "${_ONBOARD_DISABLE_FLOCK:-false}" != "true" ]] && command -v flock &>/dev/null; then
        local fd
        [[ ! -L "$PROGRESS_LOCK_FILE" ]] || return 1
        exec {fd}>>"$PROGRESS_LOCK_FILE" || return 1
        if flock -x -w 5 "$fd" 2>/dev/null; then
            printf -v "$lock_fd_var" '%s' "$fd"
            _ONBOARD_ACTIVE_PROGRESS_LOCK="$fd"
            return 0
        else
            { exec {fd}>&-; } 2>/dev/null || true
            return 1
        fi
    fi

    # Fallback for systems without flock (e.g. macOS / Darwin without util-linux)
    local lock_dir="${PROGRESS_LOCK_FILE}.d"
    [[ ! -L "$lock_dir" ]] || return 1
    local count=0
    while ! mkdir "$lock_dir" 2>/dev/null; do
        [[ ! -L "$lock_dir" ]] || return 1
        if [[ -d "$lock_dir" ]]; then
            local lock_pid_file="$lock_dir/pid"
            if [[ -f "$lock_pid_file" ]]; then
                local lock_pid
                lock_pid="$(cat "$lock_pid_file" 2>/dev/null || true)"
                if [[ "$lock_pid" =~ ^[1-9][0-9]*$ ]] && ! kill -0 "$lock_pid" 2>/dev/null; then
                    if onboard_remove_owned_progress_lock "$lock_dir" "$lock_pid"; then
                        continue
                    fi
                fi
            fi
        fi
        sleep 0.1 2>/dev/null || sleep 1 2>/dev/null || true
        count=$((count + 1))
        if (( count >= 50 )); then
            return 1
        fi
    done

    local current_pid="${BASHPID:-$$}"
    if ! printf '%s\n' "$current_pid" > "$lock_dir/pid" 2>/dev/null; then
        # We created the directory, but ownership was never published. Only an
        # empty directory can be removed safely here; otherwise fail closed.
        rmdir -- "$lock_dir" 2>/dev/null || true
        return 1
    fi
    printf -v "$lock_fd_var" '%s' "dir:$current_pid"
    _ONBOARD_ACTIVE_PROGRESS_LOCK="dir:$current_pid"
    return 0
}

onboard_remove_owned_progress_lock() {
    local lock_dir="$1"
    local expected_pid="$2"
    local lock_pid_file="$lock_dir/pid"
    local current_pid

    [[ "$expected_pid" =~ ^[1-9][0-9]*$ ]] || return 1
    [[ -d "$lock_dir" && ! -L "$lock_dir" ]] || return 1
    [[ -f "$lock_pid_file" ]] || return 1
    current_pid="$(cat "$lock_pid_file" 2>/dev/null || true)"
    [[ -n "$current_pid" && "$current_pid" == "$expected_pid" ]] || return 1

    rm -f -- "$lock_pid_file" 2>/dev/null || return 1
    rmdir -- "$lock_dir" 2>/dev/null
}

onboard_release_progress_lock() {
    local lock_handle="${1:-}"
    if [[ "$lock_handle" =~ ^[0-9]+$ ]]; then
        { exec {lock_handle}>&-; } 2>/dev/null || true
    elif [[ "$lock_handle" =~ ^dir:([0-9]+)$ ]]; then
        local handle_pid="${BASH_REMATCH[1]}"
        local lock_dir="${PROGRESS_LOCK_FILE}.d"
        local lock_pid_file="$lock_dir/pid"
        if [[ -f "$lock_pid_file" ]]; then
            local lock_pid
            lock_pid="$(cat "$lock_pid_file" 2>/dev/null || true)"
            if [[ "$lock_pid" == "$handle_pid" ]]; then
                onboard_remove_owned_progress_lock "$lock_dir" "$handle_pid" || true
            fi
        fi
    fi
    if [[ "${_ONBOARD_ACTIVE_PROGRESS_LOCK:-}" == "$lock_handle" ]]; then
        _ONBOARD_ACTIVE_PROGRESS_LOCK=""
    fi
}

write_default_progress_file() {
    local started_at="$1"
    local last_accessed="$2"
    local progress_dir
    local tmp
    local initial_current="${LESSON_NUMBERS[0]:-0}"

    progress_dir="$(dirname "$PROGRESS_FILE")"
    mkdir -p "$progress_dir" 2>/dev/null || true

    tmp=$(mktemp "${progress_dir}/.acfs_onboard.XXXXXX" 2>/dev/null) || {
        echo -e "${RED}Error: could not initialize progress (mktemp failed).${NC}" >&2
        return 1
    }

    if printf '{"version":2,"completed":[],"current":%s,"started_at":"%s","last_accessed":"%s"}\n' \
        "$initial_current" "$started_at" "$last_accessed" > "$tmp"; then
        mv -- "$tmp" "$PROGRESS_FILE" 2>/dev/null || {
            rm -f -- "$tmp" 2>/dev/null || true
            echo -e "${RED}Error: could not initialize progress (mv failed).${NC}" >&2
            return 1
        }
    else
        rm -f -- "$tmp" 2>/dev/null || true
        echo -e "${RED}Error: could not initialize progress.${NC}" >&2
        return 1
    fi

    return 0
}

get_progress_started_at() {
    local compact
    local started_at

    compact="$(compact_progress_json || true)"
    if [[ -n "$compact" ]]; then
        started_at=$(printf '%s' "$compact" | sed -n 's/.*"started_at":"\([^"]*\)".*/\1/p')
        if [[ "$started_at" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]]; then
            printf '%s\n' "$started_at"
            return 0
        fi
    fi

    date -u +"%Y-%m-%dT%H:%M:%SZ"
}

build_completed_csv() {
    # Callers must pass an already-canonical lesson number. Re-running the
    # index-or-number resolver here can reinterpret a valid lesson number as an
    # array index when the catalog is long enough (for example, 33 -> 42).
    local new_lesson_number="${1-}"
    local existing_csv
    local entry
    local i
    local -a ordered=()
    local -A seen=()

    existing_csv="$(get_completed | tr -d '[:space:]')"
    if [[ -n "$existing_csv" ]]; then
        IFS=',' read -r -a ordered <<< "$existing_csv"
        for entry in "${ordered[@]}"; do
            [[ "$entry" =~ ^[0-9]+$ ]] || continue
            seen["$entry"]=1
        done
    fi

    if [[ "$new_lesson_number" =~ ^[0-9]+$ ]]; then
        seen["$new_lesson_number"]=1
    fi

    ordered=()
    for (( i = 0; i < NUM_LESSONS; i++ )); do
        local l_num="${LESSON_NUMBERS[$i]}"
        if [[ -n "${seen[$l_num]+x}" ]]; then
            ordered+=("$l_num")
            unset "seen[$l_num]"
        fi
    done

    for entry in "${!seen[@]}"; do
        ordered+=("$entry")
    done

    (
        IFS=','
        printf '%s' "${ordered[*]}"
    )
}

get_next_incomplete_from_csv() {
    local completed_csv
    completed_csv="$(printf '%s' "$1" | tr -d '[:space:]')"

    if (( NUM_LESSONS == 0 )); then
        echo "0"
        return 0
    fi

    local i
    for (( i = 0; i < NUM_LESSONS; i++ )); do
        local l_num="${LESSON_NUMBERS[$i]}"
        if [[ ",$completed_csv," != *",$l_num,"* ]]; then
            echo "$l_num"
            return 0
        fi
    done

    echo "${LESSON_NUMBERS[$((NUM_LESSONS - 1))]:-0}"
}

write_progress_without_jq() {
    local completed_csv=$1
    local current_lesson=$2
    local progress_dir
    local tmp
    local now
    local started_at

    progress_dir="$(dirname "$PROGRESS_FILE")"
    mkdir -p "$progress_dir" 2>/dev/null || true

    tmp=$(mktemp "${progress_dir}/.acfs_onboard.XXXXXX" 2>/dev/null) || {
        echo -e "${RED}Error: could not save progress (mktemp failed).${NC}" >&2
        return 1
    }

    now="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
    started_at="$(get_progress_started_at)"

    if printf '{"version":2,"completed":[%s],"current":%s,"started_at":"%s","last_accessed":"%s"}\n' \
        "$completed_csv" "$current_lesson" "$started_at" "$now" > "$tmp"; then
        mv -- "$tmp" "$PROGRESS_FILE" 2>/dev/null || {
            rm -f -- "$tmp" 2>/dev/null || true
            echo -e "${RED}Error: could not save progress (mv failed).${NC}" >&2
            return 1
        }
    else
        rm -f -- "$tmp" 2>/dev/null || true
        echo -e "${RED}Error: could not save progress.${NC}" >&2
        return 1
    fi

    return 0
}

onboard_progress_backup_path() {
    local timestamp
    local base
    local candidate
    local suffix=0

    timestamp="$(date +%Y%m%d_%H%M%S)"
    base="${PROGRESS_FILE}.backup.${timestamp}.${BASHPID:-$$}"
    candidate="$base"
    while [[ -e "$candidate" || -L "$candidate" ]]; do
        ((suffix += 1))
        candidate="${base}.${suffix}"
    done
    printf '%s\n' "$candidate"
}

migrate_legacy_progress() {
    [[ -f "$PROGRESS_FILE" ]] || return 0

    if command -v jq &>/dev/null; then
        if jq -e '(.version? // 1) >= 2' "$PROGRESS_FILE" >/dev/null 2>&1; then
            return 0
        fi
    else
        local compact
        compact="$(compact_progress_json || true)"
        if [[ "$compact" =~ \"version\":([2-9]|[1-9][0-9]+)([,}]) ]]; then
            return 0
        fi
    fi

    local -a migrated_completed=()
    local existing_csv
    existing_csv="$(get_completed | tr -d '[:space:]')"
    if [[ -n "$existing_csv" ]]; then
        local -a raw_entries=()
        IFS=',' read -r -a raw_entries <<< "$existing_csv"
        for entry in "${raw_entries[@]}"; do
            [[ "$entry" =~ ^[0-9]+$ ]] || continue
            if (( entry >= 0 && entry < ${#LESSON_CATALOG_NUMBERS[@]} )); then
                migrated_completed+=("${LESSON_CATALOG_NUMBERS[$entry]}")
            else
                migrated_completed+=("$entry")
            fi
        done
    fi

    local legacy_current
    legacy_current="$(get_current)"
    local migrated_current="${LESSON_CATALOG_NUMBERS[0]:-0}"
    if [[ "$legacy_current" =~ ^[0-9]+$ ]]; then
        if (( legacy_current >= 0 && legacy_current < ${#LESSON_CATALOG_NUMBERS[@]} )); then
            migrated_current="${LESSON_CATALOG_NUMBERS[$legacy_current]}"
        elif [[ -n "${LESSON_CATALOG_FILES[$legacy_current]+x}" ]]; then
            migrated_current="$legacy_current"
        fi
    fi

    local comp_csv
    comp_csv="$(IFS=','; echo "${migrated_completed[*]}")"
    write_progress_without_jq "$comp_csv" "$migrated_current"
}

init_progress() {
    local dir
    local lock_handle
    local now
    dir="$(dirname "$PROGRESS_FILE")"
    mkdir -p "$dir"

    if ! onboard_acquire_progress_lock lock_handle; then
        echo -e "${RED}Error: could not acquire progress lock.${NC}" >&2
        return 1
    fi

    if ! progress_file_is_valid; then
        if [[ -e "$PROGRESS_FILE" || -L "$PROGRESS_FILE" ]]; then
            if [[ ! -f "$PROGRESS_FILE" && ! -L "$PROGRESS_FILE" ]]; then
                echo -e "${RED}Error: progress path exists but is not a regular file or symlink.${NC}" >&2
                onboard_release_progress_lock "$lock_handle"
                return 1
            fi
            local backup
            backup="$(onboard_progress_backup_path)"
            if mv "$PROGRESS_FILE" "$backup" 2>/dev/null; then
                echo -e "${YELLOW}Warning: repaired malformed progress file (backup: $backup).${NC}" >&2
            else
                echo -e "${RED}Error: could not back up malformed progress file.${NC}" >&2
                onboard_release_progress_lock "$lock_handle"
                return 1
            fi
        fi

        now="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
        if ! write_default_progress_file "$now" "$now"; then
            onboard_release_progress_lock "$lock_handle"
            return 1
        fi
    else
        if ! migrate_legacy_progress; then
            echo -e "${RED}Error: could not migrate legacy progress file.${NC}" >&2
            onboard_release_progress_lock "$lock_handle"
            return 1
        fi
    fi

    onboard_release_progress_lock "$lock_handle"
}

onboard_restore_failed_reset_backup() {
    local backup_path="${1:-}"

    [[ -n "$backup_path" ]] || return 0
    [[ -e "$backup_path" || -L "$backup_path" ]] || return 1
    [[ ! -e "$PROGRESS_FILE" && ! -L "$PROGRESS_FILE" ]] || return 1
    mv -- "$backup_path" "$PROGRESS_FILE" 2>/dev/null
}

get_completed() {
    if [[ -f "$PROGRESS_FILE" ]]; then
        if command -v jq &>/dev/null; then
            jq -r '.completed | @csv' "$PROGRESS_FILE" 2>/dev/null | tr -d '"' || echo ""
        else
            local compact
            compact="$(compact_progress_json || true)"
            printf '%s\n' "$compact" | sed -n 's/.*"completed":\[\([^]]*\)\].*/\1/p'
        fi
    else
        echo ""
    fi
}

is_completed() {
    local lesson="${1:-}"
    local lesson_number
    lesson_number="$(canonical_lesson_number "$lesson" || printf '%s' "$lesson")"
    [[ -n "$lesson_number" ]] || return 1
    local completed
    completed="$(get_completed | tr -d ' ')"
    [[ "$completed" =~ (^|,)$lesson_number(,|$) ]]
}

get_current() {
    if [[ -f "$PROGRESS_FILE" ]] && command -v jq &>/dev/null; then
        jq -r '.current // 0' "$PROGRESS_FILE" 2>/dev/null || echo "0"
    else
        local result
        local compact
        compact="$(compact_progress_json || true)"
        result=$(printf '%s\n' "$compact" | sed -n 's/.*"current":\([0-9]*\).*/\1/p' | head -1)
        echo "${result:-0}"
    fi
}

get_next_incomplete() {
    if (( NUM_LESSONS == 0 )); then
        echo "0"
        return 0
    fi

    local i
    for (( i = 0; i < NUM_LESSONS; i++ )); do
        if ! is_completed "$i"; then
            echo "$i"
            return 0
        fi
    done
    echo "$((NUM_LESSONS - 1))"
}

all_lessons_complete() {
    if (( NUM_LESSONS == 0 )); then
        return 1
    fi

    local i
    for (( i = 0; i < NUM_LESSONS; i++ )); do
        if ! is_completed "$i"; then
            return 1
        fi
    done

    return 0
}

mark_completed() {
    local lesson=$1
    local lesson_number
    local lesson_idx
    lesson_number="$(canonical_lesson_number "$lesson" || true)"
    lesson_idx="$(canonical_lesson_index "$lesson" || true)"
    [[ -n "$lesson_number" && -n "$lesson_idx" ]] || return 1

    local lock_handle
    if ! onboard_acquire_progress_lock lock_handle; then
        echo -e "${RED}Error: could not acquire progress lock.${NC}" >&2
        return 1
    fi

    if command -v jq &>/dev/null; then
        local tmp progress_dir
        progress_dir="$(dirname "$PROGRESS_FILE")"
        mkdir -p "$progress_dir" 2>/dev/null || true

        tmp=$(mktemp "${progress_dir}/.acfs_onboard.XXXXXX" 2>/dev/null) || {
            echo -e "${RED}Error: could not save progress (mktemp failed).${NC}" >&2
            onboard_release_progress_lock "$lock_handle"
            return 1
        }

        local lesson_numbers_json
        lesson_numbers_json=$(printf '%s\n' "${LESSON_NUMBERS[@]}" | jq -R . | jq -s 'map(tonumber)')

        if jq --argjson lesson "$lesson_number" --argjson all_lessons "$lesson_numbers_json" '
            .version = 2 |
            .completed = (.completed + [$lesson] | unique | sort) |
            . as $o |
            .current = (
                [$all_lessons[] as $l | select(($o.completed | index($l)) == null) | $l] | first // (if ($all_lessons | length) > 0 then ($all_lessons | last) else 0 end)
            ) |
            .last_accessed = (now | todateiso8601)
        ' "$PROGRESS_FILE" > "$tmp"; then
            mv -- "$tmp" "$PROGRESS_FILE" 2>/dev/null || {
                rm -f -- "$tmp" 2>/dev/null || true
                echo -e "${RED}Error: could not save progress (mv failed).${NC}" >&2
                onboard_release_progress_lock "$lock_handle"
                return 1
            }
        else
            rm -f -- "$tmp" 2>/dev/null || true
            echo -e "${RED}Error: could not save progress.${NC}" >&2
            onboard_release_progress_lock "$lock_handle"
            return 1
        fi

        onboard_release_progress_lock "$lock_handle"
        local_progress_record_onboard_lesson "completed" "$lesson_idx" "$lesson_number" 2>/dev/null || true
        return 0
    fi

    local progress_dir
    local completed_csv
    local next_current
    progress_dir="$(dirname "$PROGRESS_FILE")"
    mkdir -p "$progress_dir" 2>/dev/null || true

    completed_csv="$(build_completed_csv "$lesson_number")"
    next_current="$(get_next_incomplete_from_csv "$completed_csv")"
    if ! write_progress_without_jq "$completed_csv" "$next_current"; then
        onboard_release_progress_lock "$lock_handle"
        return 1
    fi

    onboard_release_progress_lock "$lock_handle"
    local_progress_record_onboard_lesson "completed" "$lesson_idx" "$lesson_number" 2>/dev/null || true
    return 0
}

set_current() {
    local lesson=$1
    local lesson_number
    local lesson_idx
    lesson_number="$(canonical_lesson_number "$lesson" || true)"
    lesson_idx="$(canonical_lesson_index "$lesson" || true)"
    [[ -n "$lesson_number" && -n "$lesson_idx" ]] || return 1

    local lock_handle
    if ! onboard_acquire_progress_lock lock_handle; then
        echo -e "${RED}Error: could not acquire progress lock.${NC}" >&2
        return 1
    fi

    if command -v jq &>/dev/null; then
        local tmp progress_dir
        progress_dir="$(dirname "$PROGRESS_FILE")"
        mkdir -p "$progress_dir" 2>/dev/null || true

        tmp=$(mktemp "${progress_dir}/.acfs_onboard.XXXXXX" 2>/dev/null) || {
            echo -e "${RED}Error: could not update progress (mktemp failed).${NC}" >&2
            onboard_release_progress_lock "$lock_handle"
            return 1
        }

        if jq --argjson lesson "$lesson_number" '
            .version = 2 |
            .current = $lesson |
            .last_accessed = (now | todateiso8601)
        ' "$PROGRESS_FILE" > "$tmp"; then
            mv -- "$tmp" "$PROGRESS_FILE" 2>/dev/null || {
                rm -f -- "$tmp" 2>/dev/null || true
                echo -e "${RED}Error: could not update progress (mv failed).${NC}" >&2
                onboard_release_progress_lock "$lock_handle"
                return 1
            }
        else
            rm -f -- "$tmp" 2>/dev/null || true
            echo -e "${RED}Error: could not update progress.${NC}" >&2
            onboard_release_progress_lock "$lock_handle"
            return 1
        fi

        onboard_release_progress_lock "$lock_handle"
        return 0
    fi

    local progress_dir
    local completed_csv
    progress_dir="$(dirname "$PROGRESS_FILE")"
    mkdir -p "$progress_dir" 2>/dev/null || true

    completed_csv="$(build_completed_csv)"
    if ! write_progress_without_jq "$completed_csv" "$lesson_number"; then
        onboard_release_progress_lock "$lock_handle"
        return 1
    fi

    onboard_release_progress_lock "$lock_handle"
    return 0
}

reset_progress() {
    local progress_dir
    local lock_handle
    local backup=""
    progress_dir="$(dirname "$PROGRESS_FILE")"
    mkdir -p "$progress_dir" 2>/dev/null || true

    if ! onboard_acquire_progress_lock lock_handle; then
        echo -e "${RED}Error: could not acquire progress lock.${NC}" >&2
        return 1
    fi

    if [[ -e "$PROGRESS_FILE" || -L "$PROGRESS_FILE" ]]; then
        if [[ ! -f "$PROGRESS_FILE" && ! -L "$PROGRESS_FILE" ]]; then
            echo -e "${RED}Error: progress path exists but is not a regular file or symlink; reset refused.${NC}" >&2
            onboard_release_progress_lock "$lock_handle"
            return 1
        fi
        backup="$(onboard_progress_backup_path)"
        if mv "$PROGRESS_FILE" "$backup" 2>/dev/null; then
            echo -e "${DIM}Backed up previous progress to: $backup${NC}"
        else
            echo -e "${RED}Error: could not preserve the existing progress file; reset refused.${NC}" >&2
            onboard_release_progress_lock "$lock_handle"
            return 1
        fi
    fi
    local now initial_current tmp
    now="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
    initial_current="${LESSON_NUMBERS[0]:-0}"

    tmp=$(mktemp "${progress_dir}/.acfs_onboard.XXXXXX" 2>/dev/null) || {
        echo -e "${RED}Error: could not reset progress (mktemp failed).${NC}" >&2
        if ! onboard_restore_failed_reset_backup "$backup"; then
            echo -e "${RED}Error: previous progress remains at backup path: $backup${NC}" >&2
        fi
        onboard_release_progress_lock "$lock_handle"
        return 1
    }
    if printf '{"version":2,"completed":[],"current":%s,"started_at":"%s","last_accessed":"%s"}\n' \
        "$initial_current" "$now" "$now" > "$tmp"; then
        mv -- "$tmp" "$PROGRESS_FILE" 2>/dev/null || {
            rm -f -- "$tmp" 2>/dev/null || true
            echo -e "${RED}Error: could not reset progress (mv failed).${NC}" >&2
            if ! onboard_restore_failed_reset_backup "$backup"; then
                echo -e "${RED}Error: previous progress remains at backup path: $backup${NC}" >&2
            fi
            onboard_release_progress_lock "$lock_handle"
            return 1
        }
    else
        rm -f -- "$tmp" 2>/dev/null || true
        echo -e "${RED}Error: could not reset progress (write failed).${NC}" >&2
        if ! onboard_restore_failed_reset_backup "$backup"; then
            echo -e "${RED}Error: previous progress remains at backup path: $backup${NC}" >&2
        fi
        onboard_release_progress_lock "$lock_handle"
        return 1
    fi

    onboard_release_progress_lock "$lock_handle"
    local_progress_record_onboard_event "progress_reset" "reset" 0 "$NUM_LESSONS" 2>/dev/null || true
    echo -e "${GREEN}Progress reset!${NC}"
    return 0
}

# ─────────────────────────────────────────────────────────────────────────────
# Authentication Check Functions
# ─────────────────────────────────────────────────────────────────────────────

# Live status commands must not consume the next menu choice or wait forever
# for a provider. Keep a guardian alive through TERM so a wrapper exiting early
# cannot leave its children holding the captured output pipe open.
onboard_run_auth_probe() {
    (( $# >= 2 )) || return 1
    local timeout_secs="$1" timeout_bin="" bash_bin="" sleep_bin="" cat_bin=""
    shift
    [[ "$timeout_secs" =~ ^[0-9]+([.][0-9]+)?$ && "$timeout_secs" == *[1-9]* ]] || return 1
    timeout_bin="$(onboard_system_binary_path timeout 2>/dev/null)" || return 127
    bash_bin="$(onboard_system_binary_path bash 2>/dev/null)" || return 127
    sleep_bin="$(onboard_system_binary_path sleep 2>/dev/null)" || return 127
    cat_bin="$(onboard_system_binary_path cat 2>/dev/null)" || return 127

    # -p prevents BASH_ENV and imported shell functions from changing the
    # guardian. Arguments stay separate; only provider stdout is captured.
    "$timeout_bin" -k 1 "$timeout_secs" "$bash_bin" --noprofile --norc -p -c '
        set +e
        set +m
        set -o pipefail
        guardian_sleep=$1
        guardian_cat=$2
        shift 2
        trap '\''trap "" HUP INT QUIT TERM; while :; do "$guardian_sleep" 1; done'\'' HUP INT QUIT TERM
        # Keep the monitored pipeline alive until stdout reaches EOF, even if
        # the provider exits normally and leaves a child holding the pipe open.
        "$@" | "$guardian_cat" &
        probe_pid=$!
        probe_status=0
        wait "$probe_pid" || probe_status=$?
        exit "$probe_status"
    ' _ "$sleep_bin" "$cat_bin" "$@" </dev/null 2>/dev/null
}

# Check service readiness using the existing credential and provider checks.
# Returns: 0 = stored credentials or a successful live check,
#          1 = needs attention, 2 = not installed, 3 = outside installation
#          scope, 4 = invalid installation scope, 5 = installed but provider
#          configuration and authentication are unverified.
# Stored credentials alone do not prove that a provider accepts them.
check_auth_status() {
    local service=$1
    local runtime_home=""
    local shell_config_files=()

    onboard_ensure_module_selection || return 4
    onboard_service_is_selected "$service" || return 3

    case "$service" in
        opencode|omp|grok|pi)
            # Multi-provider and local-model agents may need no login at all.
            # Presence is the only safe automatic claim here: do not invoke a
            # provider CLI or execute credential commands from its settings.
            local optional_agent_bin=""
            optional_agent_bin="$(onboard_runtime_binary_path "$service" 2>/dev/null || true)"
            [[ -n "$optional_agent_bin" && -x "$optional_agent_bin" ]] || return 2
            return 5
            ;;
        claude|codex|antigravity|gemini)
            local agent_cli="$service" agent_bin=""
            [[ "$service" != antigravity ]] || agent_cli=agy
            agent_bin="$(onboard_runtime_binary_path "$agent_cli" 2>/dev/null || true)"
            [[ -n "$agent_bin" && -x "$agent_bin" ]] || return 2

            # The menu passes the same passive state it displayed. Do not read
            # token files again or let a stale file override an active export.
            if (( $# > 1 )); then
                case "$2" in
                    file_configured|shell_configured) return 0 ;;
                    unknown|unavailable)
                        [[ "$service" != gemini ]] || return 5
                        return 1
                        ;;
                    *) return 1 ;;
                esac
            fi
            # Gemini has passive metadata support in the shared collector. A
            # direct status call without that snapshot must stay unverified.
            [[ "$service" != gemini ]] || return 5
            ;;
    esac

    runtime_home="$(onboard_effective_runtime_home 2>/dev/null || true)"
    if [[ -n "$runtime_home" ]]; then
        shell_config_files=(
            "$runtime_home/.zshrc.local"
            "$runtime_home/.zshrc"
            "$runtime_home/.bashrc"
            "$runtime_home/.profile"
        )
    fi

    case "$service" in
        tailscale)
            local tailscale_bin=""
            tailscale_bin="$(onboard_runtime_binary_path "tailscale" 2>/dev/null || true)"
            if [[ -z "$tailscale_bin" || ! -x "$tailscale_bin" ]]; then
                return 2
            fi
            local status="unknown" tailscale_output=""
            tailscale_output="$(onboard_run_auth_probe 5 "$tailscale_bin" status --json)" || return 1
            if command -v jq &>/dev/null; then
                status=$(printf '%s\n' "$tailscale_output" | jq -r '.BackendState // "unknown"' 2>/dev/null || echo "unknown")
            else
                if printf '%s\n' "$tailscale_output" | grep -q '"BackendState"[[:space:]]*:[[:space:]]*"[[:space:]]*Running"'; then
                    status="Running"
                fi
            fi
            [[ "$status" == "Running" ]] && return 0 || return 1
            ;;
        claude)
            # Claude Code stores OAuth credentials in ~/.claude/.credentials.json.
            local creds_file="$runtime_home/.claude/.credentials.json"
            [[ -s "$creds_file" ]] || return 1

            if command -v jq &>/dev/null; then
                json_file_has_usable_jq_value "$creds_file" '.claudeAiOauth.accessToken // empty | strings' && return 0 || return 1
            fi

            json_file_has_usable_string_key "$creds_file" "accessToken" && return 0 || return 1
            ;;
        codex)
            # Codex stores auth in ~/.codex/auth.json (or $CODEX_HOME/auth.json).
            # File existence alone isn't enough; check for an access token field.
            local codex_home="${CODEX_HOME:-$runtime_home/.codex}"
            local auth_file="$codex_home/auth.json"
            [[ -s "$auth_file" ]] || return 1

            if command -v jq &>/dev/null; then
                json_file_has_usable_jq_value "$auth_file" '[.tokens.access_token, .access_token, .accessToken, .OPENAI_API_KEY] | .[]? | strings' && return 0 || return 1
            fi

            json_file_has_usable_string_key "$auth_file" "access_token" "accessToken" "OPENAI_API_KEY" && return 0 || return 1
            ;;
        antigravity)
            local antigravity_home="${ANTIGRAVITY_HOME:-$runtime_home/.gemini/antigravity-cli}"
            local token_file="$antigravity_home/antigravity-oauth-token"
            [[ -s "$token_file" ]] || return 1
            if has_usable_secret "$(cat "$token_file" 2>/dev/null || true)"; then
                return 0
            fi
            return 1
            ;;
        github)
            local gh_bin=""
            gh_bin="$(onboard_runtime_binary_path "gh" 2>/dev/null || true)"
            if [[ -z "$gh_bin" || ! -x "$gh_bin" ]]; then
                return 2
            fi
            onboard_run_auth_probe 5 "$gh_bin" auth status -h github.com >/dev/null && return 0 || return 1
            ;;
        vercel)
            local vercel_bin=""
            vercel_bin="$(onboard_runtime_binary_path "vercel" 2>/dev/null || true)"
            if [[ -z "$vercel_bin" || ! -x "$vercel_bin" ]]; then
                return 2
            fi
            if get_configured_secret "VERCEL_TOKEN" "${shell_config_files[@]}" >/dev/null; then
                return 0
            fi
            local vercel_output=""
            if vercel_output="$(onboard_run_auth_probe 5 "$vercel_bin" whoami)" &&
                has_nonblank_value "$vercel_output" &&
                [[ "${vercel_output,,}" != *"not logged"* && "${vercel_output,,}" != *"not authenticated"* ]]; then
                return 0
            fi

            local auth_file=""
            for auth_file in "$runtime_home/.config/vercel/auth.json" "$runtime_home/.vercel/auth.json"; do
                [[ -s "$auth_file" ]] || continue
                if command -v jq &>/dev/null; then
                    local vercel_token=""
                    vercel_token="$(jq -r '.token // empty' "$auth_file" 2>/dev/null || true)"
                    if has_usable_secret "$vercel_token"; then
                        return 0
                    fi
                elif json_file_has_usable_string_key "$auth_file" "token"; then
                    return 0
                fi
            done
            return 1
            ;;
        supabase)
            local supabase_bin=""
            supabase_bin="$(onboard_runtime_binary_path "supabase" 2>/dev/null || true)"
            if [[ -z "$supabase_bin" || ! -x "$supabase_bin" ]]; then
                return 2
            fi
            if get_configured_secret "SUPABASE_ACCESS_TOKEN" "${shell_config_files[@]}" >/dev/null; then
                return 0
            fi
            if file_has_usable_secret "$runtime_home/.supabase/access-token" || file_has_usable_secret "$runtime_home/.config/supabase/access-token"; then
                return 0
            fi
            return 1
            ;;
        cloudflare)
            local wrangler_bin=""
            wrangler_bin="$(onboard_runtime_binary_path "wrangler" 2>/dev/null || true)"
            if [[ -z "$wrangler_bin" || ! -x "$wrangler_bin" ]]; then
                return 2
            fi
            if get_configured_secret "CLOUDFLARE_API_TOKEN" "${shell_config_files[@]}" >/dev/null; then
                return 0
            fi
            # Prefer the CLI check when available (more reliable than config file presence).
            local wrangler_output=""
            if wrangler_output="$(onboard_run_auth_probe 5 "$wrangler_bin" whoami)" &&
                has_nonblank_value "$wrangler_output" &&
                [[ "${wrangler_output,,}" != *"not authenticated"* && "${wrangler_output,,}" != *"not logged"* ]]; then
                return 0
            fi
            return 1
            ;;
        *)
            return 2
            ;;
    esac
}

# Fetch auth status without tripping `set -e`
# Echoes the readiness code above, including 5 (installed but unverified).
get_auth_status_code() {
    local status
    # Capture exit code safely under set -e
    check_auth_status "$@" && status=0 || status=$?
    echo "$status"
}

# Get auth status display for a service
get_auth_status_display() {
    local service=$1
    local status="${2:-}"
    if [[ -z "$status" ]]; then status=$(get_auth_status_code "$service"); fi

    case $status in
        0) echo -e "${GREEN}✓${NC}" ;;
        1) echo -e "${YELLOW}○${NC}" ;;
        2) echo -e "${DIM}—${NC}" ;;
        3) echo -e "${DIM}—${NC}" ;;
        5) echo -e "${CYAN}?${NC}" ;;
        *) echo -e "${YELLOW}?${NC}" ;;
    esac
}

# Reuse the passive services collector in an isolated child, preserving the
# home already resolved by onboarding. Never invoke the setup CLI's separate
# user/home resolver, source shell startup files, or print captured raw output.
onboard_credential_status_json() (
    set +x
    local runtime_home="" collector="" candidate="" bash_bin="" jq_bin="" timeout_bin="" raw="" metadata=""
    local service="" selected_services="[" separator=""
    local -a selected_service_args=()
    if ! onboard_load_module_selection; then
        printf '%s\n' '{"schema_version":1,"kind":"acfs.credential_status","status":"error","read_only":true,"error":"module_selection_unavailable"}'
        return 2
    fi
    runtime_home="$_ONBOARD_SELECTION_TARGET_HOME"
    for service in claude codex antigravity gemini vercel supabase wrangler; do
        if onboard_service_is_selected "$service"; then
            selected_services+="${separator}\"$service\""
            selected_service_args+=("$service")
            separator=,
        fi
    done
    selected_services+="]"
    if [[ ${#selected_service_args[@]} -eq 0 ]]; then
        printf '%s\n' '{"schema_version":1,"kind":"acfs.credential_status","status":"pass","read_only":true,"services":[],"summary":{"required_unmet":0},"safety":{"raw_secret_values_printed":false,"files_mutated":false,"provider_validation_performed":false}}'
        return 0
    fi
    bash_bin="$(onboard_system_binary_path bash 2>/dev/null || true)"
    jq_bin="$(onboard_system_binary_path jq 2>/dev/null || true)"
    timeout_bin="$(onboard_system_binary_path timeout 2>/dev/null || true)"
    for candidate in \
        "$_ONBOARD_ACFS_HOME/scripts/services-setup.sh" \
        "$_ONBOARD_SCRIPT_DIR/../../scripts/services-setup.sh" \
        "$_ONBOARD_SCRIPT_DIR/../scripts/services-setup.sh"; do
        if [[ -f "$candidate" ]]; then collector="$candidate"; break; fi
    done
    if [[ -n "$runtime_home" && -n "$collector" && -n "$bash_bin" && -n "$jq_bin" && -n "$timeout_bin" ]] &&
        raw="$("$timeout_bin" -k 1 5 "$bash_bin" -c '
            set +x
            TARGET_HOME="$2"
            TARGET_USER="$3"
            ACFS_HOME="$4"
            ACFS_STATE_FILE="$5"
            source "$1" >/dev/null || exit 2
            TARGET_HOME="$2"
            SERVICES_SETUP_REQUIRED=()
            shift 5
            services_setup_credential_status_json "$@"
        ' _ "$collector" "$runtime_home" "$_ONBOARD_SELECTION_TARGET_USER" "$_ONBOARD_ACFS_HOME" "$_ONBOARD_SELECTION_FILE" "${selected_service_args[@]}" 2>/dev/null)" &&
        metadata="$(printf '%s' "$raw" | "$jq_bin" -ces --argjson selected "$selected_services" '
            def member($values): . as $value | $values | index($value) != null;
            select(length == 1) | .[0]
            | select(.schema_version == 1 and .kind == "acfs.credential_status" and
                .status == "pass" and .read_only == true and .summary.required_unmet == 0 and
                .safety.raw_secret_values_printed == false and .safety.files_mutated == false and
                .safety.provider_validation_performed == false and (.services | type == "array") and
                ([.services[].service] | length) == ([.services[].service] | unique | length) and
                all(.services[]; (.service | member(["claude","codex","antigravity","gemini","supabase","vercel","wrangler"])) and
                    .requirement == "optional" and .authentication == "unverified" and
                    (.state | member(["missing","placeholder","shell_configured","file_configured","expired","refresh_required","vault_backed","unknown"])) and
                    (.source | member(["none","environment","file","vault"])) and
                    (.remediation | member(["replace_or_unset_placeholder","inspect_local_config","configure_when_needed","validate_before_use","refresh_or_reauthenticate","resolve_vault_reference"]))))
            | .services |= map(select(.service as $service | $selected | index($service) != null))
            | select(([.services[].service] | sort) == ($selected | sort))
            | {schema_version:1,kind:"acfs.credential_status",status:"pass",read_only:true,
                services:[.services[] | {service,state,source,requirement,authentication,remediation}],
                summary:{required_unmet:0},safety:{raw_secret_values_printed:false,files_mutated:false,provider_validation_performed:false}}
        ' 2>/dev/null)"; then
        printf '%s\n' "$metadata"
        return 0
    fi
    printf '%s\n' '{"schema_version":1,"kind":"acfs.credential_status","status":"error","read_only":true,"error":"credential_capture_unavailable"}'
    return 2
)

declare -gA _ONBOARD_CREDENTIAL_STATES=()

show_credential_status() {
    local metadata="" jq_bin="" service="" state="" source="" remediation="" guidance=""
    _ONBOARD_CREDENTIAL_STATES=()
    if ! metadata="$(onboard_credential_status_json)"; then
        printf '\nCredential sources unavailable; authentication remains unverified.\n'
        return 0
    fi
    jq_bin="$(onboard_system_binary_path jq 2>/dev/null || true)"
    printf '\nCredential sources (all optional; authentication=unverified):\n'
    while IFS=$'\t' read -r service state source remediation; do
        _ONBOARD_CREDENTIAL_STATES[$service]="$state"
        case "$remediation" in
            replace_or_unset_placeholder) guidance="Replace or unset the placeholder export or file value." ;;
            inspect_local_config) guidance="Inspect the local credential format before use." ;;
            configure_when_needed) guidance="Configure this service when your project needs it." ;;
            validate_before_use) guidance="Validate with a read-only provider command before use." ;;
            refresh_or_reauthenticate) guidance="Use the provider CLI to refresh or sign in again; stored refresh tokens are unverified." ;;
            resolve_vault_reference) guidance="Resolve the declared Vault reference into the provider environment or credential file, then validate before use." ;;
        esac
        printf '  %s: state=%s; source=%s; remediation=%s\n    %s\n' "$service" "$state" "$source" "$remediation" "$guidance"
    done < <(printf '%s' "$metadata" | "$jq_bin" -r '.services[] | [.service,.state,.source,.remediation] | @tsv')
}

# Show authentication flow
auth_service_action_label() {
    local service=$1 status=$2
    case "$status" in
        1) printf '🔑 Authenticate %s\n' "${AUTH_SERVICE_NAMES[$service]}" ;;
        5) printf '🔎 Review %s setup\n' "${AUTH_SERVICE_NAMES[$service]}" ;;
        *) return 1 ;;
    esac
}

show_auth_flow() {
    while true; do
        onboard_load_module_selection || return 1
        local _ONBOARD_AUTH_SCOPE_SNAPSHOT=true
        local -a auth_services=()
        local -a candidate_services=("${AUTH_SERVICES[@]}")
        if [[ "$_ONBOARD_SELECTION_MODE" == scoped ]]; then
            candidate_services+=("${AUTH_SELECTED_AGENT_SERVICES[@]}")
        fi
        local service=""
        for service in "${candidate_services[@]}"; do
            if onboard_service_is_selected "$service"; then
                auth_services+=("$service")
            fi
        done
        clear 2>/dev/null || true

        if has_gum; then
            gum style \
                --border rounded \
                --border-foreground "$ACFS_ACCENT" \
                --padding "1 4" \
                --margin "1" \
                "$(gum style --foreground "$ACFS_PINK" --bold '🔐 Service Authentication')" \
                "$(gum style --foreground "$ACFS_MUTED" --italic "Connect your services for the full experience")"
        else
            echo ""
            echo -e "${BOLD}${MAGENTA}╭─────────────────────────────────────────╮${NC}"
            echo -e "${BOLD}${MAGENTA}│     🔐 Service Authentication          │${NC}"
            echo -e "${BOLD}${MAGENTA}│  Connect your services                  │${NC}"
            echo -e "${BOLD}${MAGENTA}╰─────────────────────────────────────────╯${NC}"
            echo ""
        fi

        echo ""
        echo -e "${BOLD}Service Status:${NC}"
        echo ""

        local configured=0
        local total=0
        local -A auth_statuses=()
        show_credential_status

        for service in "${auth_services[@]}"; do
            local name="${AUTH_SERVICE_NAMES[$service]}"
            local desc="${AUTH_SERVICE_DESCRIPTIONS[$service]}"
            local status
            local credential_service="$service"
            [[ "$credential_service" != cloudflare ]] || credential_service=wrangler
            status=$(get_auth_status_code "$service" "${_ONBOARD_CREDENTIAL_STATES[$credential_service]:-unavailable}")
            if [[ "$status" != 2 ]]; then
                case "${_ONBOARD_CREDENTIAL_STATES[$credential_service]:-}" in
                    expired|refresh_required|vault_backed) status=1 ;;
                esac
            fi
            auth_statuses[$service]="$status"
            local status_icon
            status_icon=$(get_auth_status_display "$service" "$status")

            if [[ $status -ne 2 ]]; then
                ((total += 1))
                [[ $status -eq 0 ]] && ((configured += 1))
            fi

            printf "  %s  %-15s %b%s%b\n" "$status_icon" "$name" "$DIM" "$desc" "$NC"
        done

        echo ""
        echo -e "${DIM}Legend: ${GREEN}✓${NC} configured or checked  ${YELLOW}○${NC} needs attention  ${CYAN}?${NC} setup unverified  ${DIM}—${NC} not installed${NC}"
        echo ""

        if [[ $total -gt 0 ]]; then
            echo -e "${CYAN}Progress: $configured/$total services configured or checked${NC}"
        fi

        echo ""
        echo -e "${DIM}─────────────────────────────────────────${NC}"

        # Show menu options
        if has_gum; then
            local -a items=()
            for service in "${auth_services[@]}"; do
                local status="${auth_statuses[$service]}"
                if [[ $status -eq 1 || $status -eq 5 ]]; then
                    items+=("$(auth_service_action_label "$service" "$status")")
                fi
            done
            items+=("$MENU_SEPARATOR")
            items+=("📋 [m] Back to menu")
            items+=("🔄 [r] Refresh status")

            # gum draws its menu on stderr, so stderr must stay on the terminal.
            local choice
            choice=$(printf '%s\n' "${items[@]}" | gum choose \
                --cursor.foreground "$ACFS_ACCENT" \
                --selected.foreground "$ACFS_SUCCESS") || true

            # Empty choice (Esc or Ctrl+C) -> back to menu
            if [[ -z "$choice" ]]; then
                return 0
            fi

            case "$choice" in
                *"[m]"*) return 0 ;;
                *"[r]"*) continue ;;
                *)
                    # Match the rendered action exactly, including review
                    # actions for agents whose provider setup is unverified.
                    for service in "${auth_services[@]}"; do
                        local status="${auth_statuses[$service]}"
                        [[ $status -eq 1 || $status -eq 5 ]] || continue
                        if [[ "$choice" == "$(auth_service_action_label "$service" "$status")" ]]; then
                            show_auth_service "$service" "$status"
                            # Loop continues to refresh
                            break
                        fi
                    done
                    ;;
            esac
        else
            echo "Options:"
            echo "  [number] Authenticate or review a listed service's setup"
            echo "  [m]   Back to menu"
            echo "  [r]   Refresh status"
            echo ""

            local -a auth_menu_services=()
            for service in "${auth_services[@]}"; do
                local status="${auth_statuses[$service]}"
                if [[ $status -eq 1 || $status -eq 5 ]]; then
                    auth_menu_services+=("$service")
                    if [[ $status -eq 5 ]]; then
                        echo "  [${#auth_menu_services[@]}] Review ${AUTH_SERVICE_NAMES[$service]} setup"
                    else
                        echo "  [${#auth_menu_services[@]}] ${AUTH_SERVICE_NAMES[$service]}"
                    fi
                fi
            done

            if [[ ${#auth_menu_services[@]} -eq 0 ]]; then
                echo "  No installed services currently need authentication."
            fi

            # EOF on stdin (agent shells, cron, `</dev/null`) must end the
            # menu instead of re-prompting forever with an empty answer.
            read -rp "$(echo -e "${CYAN}Choose:${NC} ")" choice || return 0

            if [[ "$choice" =~ ^[0-9]+$ ]]; then
                local idx=$((10#$choice - 1))
                if [[ $idx -ge 0 ]] && [[ $idx -lt ${#auth_menu_services[@]} ]]; then
                    service="${auth_menu_services[$idx]}"
                    show_auth_service "$service" "${auth_statuses[$service]}"
                    # Loop continues to refresh
                fi
                continue
            fi

            case "$choice" in
                m|M) return 0 ;;
                r|R) continue ;;
            esac
        fi
    done
}

# Show auth instructions for a specific service
show_auth_service() {
    local service=$1
    onboard_load_module_selection || return 1
    if ! onboard_service_is_selected "$service"; then
        printf 'This service is not selected for this installation.\n' >&2
        return 1
    fi
    local name="${AUTH_SERVICE_NAMES[$service]}"
    local cmd="${AUTH_SERVICE_COMMANDS[$service]}"
    local status="${2:-1}" title="" prompt="" affirmative=""
    # Instructions are display-only, including direct calls outside the menu.
    # Never add a provider probe just to choose a heading or button label.
    case "$service" in
        opencode|omp|grok|pi) status=5 ;;
        gemini) status="${2:-5}" ;;
    esac
    if [[ "$status" == 5 ]]; then
        title="Review $name setup"
        prompt="To review $name provider and model setup, start the agent:"
        affirmative="Back to status"
    else
        title="Authenticate $name"
        prompt="To authenticate $name, run this command:"
        affirmative="I've authenticated"
    fi

    clear 2>/dev/null || true

    if has_gum; then
        gum style \
            --border rounded \
            --border-foreground "$ACFS_PRIMARY" \
            --padding "1 2" \
            "$(gum style --foreground "$ACFS_ACCENT" "$title")"

        echo ""
        echo "$prompt"
        echo ""
        gum style --foreground "$ACFS_TEAL" --bold "  $cmd"
        echo ""
        auth_service_guidance "$service"
        echo ""

        gum confirm --affirmative "$affirmative" --negative "Skip for now" || true
    else
        echo ""
        echo -e "${BOLD}${CYAN}$title${NC}"
        echo ""
        echo "$prompt"
        echo ""
        echo -e "  ${GREEN}$cmd${NC}"
        echo ""
        auth_service_guidance "$service"
        echo ""
        read -rp "Press Enter to return (or 's' to skip)... " _ || return 0
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# Display Functions
# ─────────────────────────────────────────────────────────────────────────────

# Calculate progress statistics
# Returns: completed_count|total|percent|est_minutes_remaining
calc_progress_stats() {
    local completed_count=0
    local i
    for (( i = 0; i < NUM_LESSONS; i++ )); do
        if is_completed "$i"; then
            ((completed_count += 1))
        fi
    done
    local total="$NUM_LESSONS"
    if (( total == 0 )); then
        echo "0|0|0|0"
        return 0
    fi
    local percent=$((completed_count * 100 / total))
    local remaining=$((total - completed_count))
    local est_minutes=$((remaining * 5))  # ~5 min per lesson average
    echo "${completed_count}|${total}|${percent}|${est_minutes}"
}

# Render progress bar (20 chars wide)
render_progress_bar() {
    local percent=$1
    local width=20
    local filled=$((percent * width / 100))
    local empty=$((width - filled))
    local bar=""
    for ((i = 0; i < filled; i++)); do bar+="█"; done
    for ((i = 0; i < empty; i++)); do bar+="░"; done
    echo "$bar"
}

show_no_lessons_notice() {
    local message="No lesson markdown files were found in ${LESSONS_DIR}."
    local hint="Re-run the installer or set ACFS_LESSONS_DIR to a directory with onboarding lessons."

    echo ""
    if has_gum; then
        gum style \
            --border rounded \
            --border-foreground "$ACFS_WARNING" \
            --padding "1 2" \
            --margin "0 0 1 0" \
            "$(gum style --foreground "$ACFS_WARNING" --bold '⚠️  No lessons available')" \
            "$(gum style --foreground "$ACFS_MUTED" "$message")" \
            "$(gum style --foreground "$ACFS_MUTED" "$hint")"
    else
        echo -e "${YELLOW}${BOLD}No lessons available.${NC}"
        echo -e "${DIM}${message}${NC}"
        echo -e "${DIM}${hint}${NC}"
    fi
}

# Print header with progress bar
print_header() {
    clear 2>/dev/null || true

    # Get progress stats
    local stats completed total percent est_minutes
    stats=$(calc_progress_stats)
    IFS='|' read -r completed total percent est_minutes <<< "$stats"
    local bar
    bar=$(render_progress_bar "$percent")

    if has_gum; then
        # Build time remaining text
        local time_text=""
        if [[ "$total" -eq 0 ]]; then
            time_text="No lessons found in ${LESSONS_DIR}"
        elif [[ "$completed" -lt "$total" ]]; then
            if [[ "$est_minutes" -ge 60 ]]; then
                time_text="Est. remaining: ~$((est_minutes / 60))h $((est_minutes % 60))m"
            elif [[ "$est_minutes" -gt 0 ]]; then
                time_text="Est. remaining: ~${est_minutes} minutes"
            fi
        else
            time_text="🎉 All lessons complete!"
        fi

        gum style \
            --border rounded \
            --border-foreground "$ACFS_ACCENT" \
            --padding "1 4" \
            --margin "1" \
            "$(gum style --foreground "$ACFS_PINK" --bold '📚 ACFS Onboarding')" \
            "$(gum style --foreground "$ACFS_PRIMARY" "$bar") $(gum style --foreground "$ACFS_SUCCESS" --bold "$completed/$total") $(gum style --foreground "$ACFS_MUTED" "($percent%)")" \
            "$(gum style --foreground "$ACFS_MUTED" --italic "$time_text")"
    else
        # Plain text fallback
        local time_text=""
        if [[ "$total" -eq 0 ]]; then
            time_text="No lessons found in ${LESSONS_DIR}"
        elif [[ "$completed" -lt "$total" ]]; then
            if [[ "$est_minutes" -ge 60 ]]; then
                time_text="Est. remaining: ~$((est_minutes / 60))h $((est_minutes % 60))m"
            elif [[ "$est_minutes" -gt 0 ]]; then
                time_text="Est. remaining: ~${est_minutes} minutes"
            fi
        else
            time_text="All lessons complete!"
        fi

        # Clamp padding at zero: a time_text longer than the box (e.g. the
        # "No lessons found in <path>" message) would otherwise produce a
        # negative printf width, which left-justifies and blows out the border.
        local time_pad=$((27 - ${#time_text}))
        (( time_pad < 0 )) && time_pad=0
        echo ""
        echo -e "${BOLD}${MAGENTA}╭─────────────────────────────────────────────────────╮${NC}"
        echo -e "${BOLD}${MAGENTA}│${NC}  ${BOLD}📚 ACFS Onboarding${NC}                                   ${BOLD}${MAGENTA}│${NC}"
        echo -e "${BOLD}${MAGENTA}│${NC}  ${CYAN}${bar}${NC} ${GREEN}${completed}/${total}${NC} (${percent}%)            ${BOLD}${MAGENTA}│${NC}"
        echo -e "${BOLD}${MAGENTA}│${NC}  ${DIM}${time_text}${NC}$(printf '%*s' "$time_pad" '')${BOLD}${MAGENTA}│${NC}"
        echo -e "${BOLD}${MAGENTA}╰─────────────────────────────────────────────────────╯${NC}"
        echo ""
    fi
}

# Format lesson title with status
format_lesson() {
    local idx=$1
    local title="${LESSON_TITLES[$idx]}"
    local status=""
    local current
    current=$(get_current)

    local lesson_number
    lesson_number="$(get_lesson_number "$idx" || printf '%d' "$((idx + 1))")"

    if is_completed "$idx"; then
        status="${GREEN}✓${NC}"
    elif [[ "$lesson_number" == "$current" ]]; then
        status="${YELLOW}●${NC}"
    else
        status="${DIM}○${NC}"
    fi

    printf "%s [%s] %s" "$status" "$lesson_number" "$title"
}

# Show lesson menu with gum
show_menu_gum() {
    local current i
    current=$(get_current)

    # Build menu items with styled status indicators
    local -a items=()
    for (( i = 0; i < NUM_LESSONS; i++ )); do
        local status=""
        local lesson_number
        lesson_number="$(get_lesson_number "$i" || printf '%d' "$((i + 1))")"
        if is_completed "$i"; then
            status="✓"
        elif [[ "$lesson_number" == "$current" ]]; then
            status="●"
        else
            status="○"
        fi
        items+=("${status} [${lesson_number}] ${LESSON_TITLES[$i]}")
    done
    if (( NUM_LESSONS > 0 )); then
            items+=("$MENU_SEPARATOR")
    fi
    items+=("🔐 [a] Authenticate Services")
    items+=("↺ [r] Restart from beginning")
    items+=("📊 [s] Show status")
    # Show certificate option only when all lessons complete
    if all_lessons_complete; then
        items+=("🏆 [t] View Certificate")
    fi
    items+=("👋 [q] Quit")

    # Show menu with gum using Catppuccin colors
    local choice="" gum_status=0
    choice=$(printf '%s\n' "${items[@]}" | gum choose \
        --cursor.foreground "$ACFS_ACCENT" \
        --selected.foreground "$ACFS_SUCCESS" \
        --header.foreground "$ACFS_PRIMARY" \
        --header "Select a lesson:") || gum_status=$?

    # Parse choice (handles single and double digit lesson numbers)
    # gum reads Ctrl+C as a key and exits 130, so no signal reaches this script.
    # Empty choice (Esc or gum failure) is treated as "invalid" to redraw menu
    if (( gum_status == 130 )); then
        echo "q"
    elif [[ -z "$choice" ]]; then
        echo "invalid"
    elif [[ "$choice" =~ \[([0-9]+)\] ]]; then
        echo "${BASH_REMATCH[1]}"
    elif [[ "$choice" == "$MENU_SEPARATOR" ]]; then
        echo "invalid"
    elif [[ "$choice" =~ \[a\] ]]; then
        echo "a"
    elif [[ "$choice" =~ \[r\] ]]; then
        echo "r"
    elif [[ "$choice" =~ \[s\] ]]; then
        echo "s"
    elif [[ "$choice" =~ \[t\] ]]; then
        echo "t"
    else
        echo "q"
    fi
}

# Show lesson menu with basic bash
show_menu_basic() {
    local i choice=""
    # main_menu captures stdout as the answer. Keep the menu visible while
    # reserving stdout for the selected lesson or action only.
    {
        if (( NUM_LESSONS == 0 )); then
            show_no_lessons_notice
        fi

        echo -e "${BOLD}Choose a lesson:${NC}"
        echo ""

        for (( i = 0; i < NUM_LESSONS; i++ )); do
            echo -e "  $(format_lesson "$i")"
        done

        echo ""
        echo -e "  ${DIM}[a] Authenticate Services${NC}"
        echo -e "  ${DIM}[r] Restart from beginning${NC}"
        echo -e "  ${DIM}[s] Show status${NC}"
        # Show certificate option only when all lessons complete
        if all_lessons_complete; then
            echo -e "  ${GREEN}[t] View Certificate${NC}"
        fi
        echo -e "  ${DIM}[q] Quit${NC}"
        echo ""
    } >&2

    local prompt_opts="a, r, s, q"
    if (( NUM_LESSONS > 0 )); then
        prompt_opts="lesson number, a, r, s, q"
    fi
    if all_lessons_complete; then
        if (( NUM_LESSONS > 0 )); then
            prompt_opts="lesson number, a, r, s, t, q"
        else
            prompt_opts="a, r, s, t, q"
        fi
    fi
    if ! read -rp "$(echo -e "${CYAN}Choose [$prompt_opts]:${NC} ")" choice; then
        # Ctrl-D follows the normal quit path, including under errexit.
        printf '%s\n' q
        return 0
    fi

    # Validate numeric choices against actual lesson count
    # Use 10# to force decimal interpretation (avoids octal error for '08', '09')
    if [[ "$choice" =~ ^[0-9]+$ ]] && get_lesson_index_by_number "$((10#$choice))" >/dev/null 2>&1; then
        echo "$((10#$choice))"
    else
        case "$choice" in
            a|A) echo "a" ;;
            r|R) echo "r" ;;
            s|S) echo "s" ;;
            t|T) echo "t" ;;
            q|Q|"") echo "q" ;;
            *) echo "invalid" ;;
        esac
    fi
}

# The web lessons retain useful static fallbacks. Installed core lessons replace
# their marked practice blocks with one validated installation snapshot. Never
# source a shell startup file, credential file, provider, or NTM to render them.
declare -ga _ONBOARD_LESSON_AGENTS=()
declare -gA _ONBOARD_LESSON_COMMANDS=()

onboard_prepare_lesson_policy() {
    onboard_load_module_selection || return 1
    _ONBOARD_LESSON_AGENTS=()
    _ONBOARD_LESSON_COMMANDS=()
    local service="" command_name="" module=""
    for service in claude codex antigravity "${AUTH_SELECTED_AGENT_SERVICES[@]}"; do
        if [[ "$_ONBOARD_SELECTION_MODE" == legacy ]]; then
            case "$service" in claude|codex|antigravity) ;; *) continue ;; esac
        fi
        onboard_service_is_selected "$service" || continue
        _ONBOARD_LESSON_AGENTS+=("$service")
        command_name="$service"
        [[ "$service" != antigravity ]] || command_name=agy-locked
        _ONBOARD_LESSON_COMMANDS[$service]="$(onboard_runtime_binary_path "$command_name" 2>/dev/null || true)"
    done
    for command_name in acfs ntm caam br bv cm ubs; do
        case "$command_name" in
            ntm|caam|cm) module="stack.$command_name" ;;
            br) module=stack.beads_rust ;;
            bv) module=stack.beads_viewer ;;
            ubs) module=stack.ultimate_bug_scanner ;;
            acfs) module="" ;;
        esac
        if [[ -n "$module" ]] && ! onboard_module_is_selected "$module"; then
            continue
        fi
        _ONBOARD_LESSON_COMMANDS[$command_name]="$(onboard_runtime_binary_path "$command_name" 2>/dev/null || true)"
    done
}

onboard_lesson_command() {
    local service="$1" binary="${_ONBOARD_LESSON_COMMANDS[$1]:-}"
    [[ -n "$binary" ]] || return 1
    # Carry the reviewed checkpoint into policy-aware launchers, including when
    # the tutorial itself was invoked by absolute path with a custom checkpoint.
    case "$service" in
        acfs|antigravity)
            printf 'ACFS_HOME=%q ACFS_STATE_FILE=%q ' "$_ONBOARD_ACFS_HOME" "$_ONBOARD_SELECTION_FILE"
            ;;
    esac
    printf '%q' "$binary"
}

onboard_lesson_policy_note() {
    if [[ "$_ONBOARD_INSTALL_MODE_SAVED" == true ]]; then
        printf '**Saved installation mode: %s.**\n\n' "$_ONBOARD_INSTALL_MODE"
    elif [[ "$_ONBOARD_INSTALL_MODE" == vibe ]]; then
        printf '**Installation mode: vibe (legacy default).**\n\n'
    else
        printf '**Installation mode: safe (conservative fallback for an older checkpoint).**\n\n'
    fi
    if [[ "$_ONBOARD_INSTALL_MODE" == safe ]]; then
        printf '%s\n\n' 'Keep the normal approval and sandbox prompts. The commands below do not add permission overrides.'
    else
        printf '%s\n\n' 'Managed ACFS launchers follow Vibe mode. Review each task and the files it may change before sending it.'
    fi
    if [[ "$_ONBOARD_SELECTION_MODE" == legacy ]]; then
        printf '%s\n\n' 'This older installation has no saved module selection. The standard agent roster is shown; command availability is checked locally.'
    else
        printf '%s\n\n' 'These steps use your saved module selection. A selected or installed command does not establish provider authentication.'
    fi
}

onboard_lesson_selected_agents() {
    local service=""
    if (( ${#_ONBOARD_LESSON_AGENTS[@]} == 0 )); then
        printf '%s\n\n' 'No coding agent is selected for this installation. Choose an agent in your ACFS install profile before starting an agent session.'
        return 0
    fi
    printf '## Your selected agents\n\n'
    for service in "${_ONBOARD_LESSON_AGENTS[@]}"; do
        if [[ -n "${_ONBOARD_LESSON_COMMANDS[$service]:-}" ]]; then
            printf -- '- **%s**: command available; provider setup is unverified.\n' "${AUTH_SERVICE_NAMES[$service]}"
        else
            printf -- '- **%s**: selected, but its launch command is unavailable. Restore this selected tool before continuing.\n' "${AUTH_SERVICE_NAMES[$service]}"
        fi
    done
    printf '\n'
}

onboard_lesson_direct_agent() {
    local service=""
    for service in "${_ONBOARD_LESSON_AGENTS[@]}"; do
        [[ -n "${_ONBOARD_LESSON_COMMANDS[$service]:-}" ]] || continue
        printf 'Open %s from your project directory:\n\n```bash\n' "${AUTH_SERVICE_NAMES[$service]}"
        onboard_lesson_command "$service"
        printf '\n```\n\n'
        printf '%s\n\n' 'Review the provider, model, authentication, and approval settings inside the agent before sending a task.'
        return 0
    done
    printf '%s\n\n' 'No selected agent launch command is available yet. Finish installing the selected tools, then return to onboard 4.'
}

onboard_lesson_account_backup() {
    [[ -n "${_ONBOARD_LESSON_COMMANDS[caam]:-}" ]] || return 0
    local service="" provider="" heading=false
    for service in "${_ONBOARD_LESSON_AGENTS[@]}"; do
        [[ -n "${_ONBOARD_LESSON_COMMANDS[$service]:-}" ]] || continue
        case "$service" in
            claude|codex|gemini|opencode|grok) provider="$service" ;;
            antigravity) provider=agy ;;
            *) continue ;;
        esac
        if [[ "$heading" == false ]]; then
            printf '## Optional account backup\n\n'
            printf '%s\n\n' 'After completing login, save an account with selected CAAM. Use a descriptive account name and keep backups private.'
            printf '```bash\n'
            heading=true
        fi
        onboard_lesson_command caam
        printf ' backup %s my-main-account\n' "$provider"
    done
    [[ "$heading" != true ]] || printf '```\n\n'
}

onboard_lesson_agents() {
    onboard_lesson_policy_note
    onboard_lesson_selected_agents
    local service="" shortcut=""
    for service in "${_ONBOARD_LESSON_AGENTS[@]}"; do
        [[ -n "${_ONBOARD_LESSON_COMMANDS[$service]:-}" ]] || continue
        printf '## %s setup\n\n' "${AUTH_SERVICE_NAMES[$service]}"
        printf 'Start the interactive command from your project directory:\n\n```bash\n'
        onboard_lesson_command "$service"
        printf '\n```\n\n'
        case "$service" in
            claude|codex|opencode|grok)
                printf 'If authentication is needed:\n\n```bash\n'
                onboard_lesson_command "$service"
                case "$service" in
                    claude|opencode) printf ' auth login\n' ;;
                    codex|grok) printf ' login --device-auth\n' ;;
                esac
                printf '```\n\n'
                ;;
        esac
        if [[ "$service" == antigravity ]]; then
            printf '%s\n' 'Use the locked command shown above for Google authentication and normal work. It retains the ACFS model, permissions, and DCG policy without relying on a shell alias.'
        else
            auth_service_guidance "$service"
        fi
        printf '\n'
        shortcut=""
        case "$service" in claude) shortcut=cc ;; codex) shortcut=cod ;; antigravity) shortcut=agy ;; esac
        if [[ -n "$shortcut" && -r "$_ONBOARD_ACFS_HOME/zsh/acfs.zshrc" ]] && onboard_module_is_selected shell.zsh; then
            printf 'In an ACFS Zsh session, `%s` uses the managed launcher and rechecks your saved installation policy.\n\n' "$shortcut"
        fi
    done
    onboard_lesson_account_backup
    printf '## First task\n\n'
    if (( ${#_ONBOARD_LESSON_AGENTS[@]} > 0 )); then
        printf '%s\n\n' 'Once your chosen agent is authenticated, ask it to describe this project without editing files. Review its response before asking for an implementation. Sending a task can use provider credits.'
    fi
    printf '%s\n\n' 'Use the authentication/setup menu in `onboard` to review the selected services. This lesson only displays instructions; it does not sign in, launch agents, or verify a provider account.'
}

onboard_lesson_agent_available() {
    local service=""
    for service in "${_ONBOARD_LESSON_AGENTS[@]}"; do
        [[ -z "${_ONBOARD_LESSON_COMMANDS[$service]:-}" ]] || return 0
    done
    return 1
}

onboard_lesson_project_available() {
    [[ -n "${_ONBOARD_LESSON_COMMANDS[acfs]:-}" ]] && onboard_lesson_agent_available
}

onboard_lesson_ntm_available() {
    [[ -n "${_ONBOARD_LESSON_COMMANDS[ntm]:-}" ]] && onboard_lesson_project_available
}

onboard_lesson_start_workspace() {
    if ! onboard_lesson_ntm_available; then
        if ! onboard_module_is_selected stack.ntm; then
            printf '%s\n\n' 'NTM is not selected for this installation. You can use the same planning and review workflow directly in a selected agent.'
        else
            printf '%s\n\n' 'A selected agent, NTM, and the ACFS command must be available before starting a multi-agent workspace. You can open an available selected agent directly while repairing other tools.'
        fi
    fi
    if ! onboard_lesson_project_available; then
        onboard_lesson_direct_agent
        return 0
    fi
    printf '## Start a workspace with your selected agents\n\n'
    cat <<'EOF'
**Already created the practice project in an earlier lesson?** Reuse that
project and skip the creation command below. If its session is still running,
reattach to it; otherwise open a selected agent from that project's directory.
For another fresh project, choose a different name and empty directory.

For a new practice project only:

EOF
    printf '```bash\n'
    onboard_lesson_command acfs
    printf ' newproj my-first-project "$HOME/projects/my-first-project" --interactive\n```\n\n'
    if onboard_lesson_ntm_available; then
        cat <<'EOF'
Review the project options. On the final screen choose **[n] Start a multi-agent
NTM workspace**. Use `onboard-practice` as the session name for the examples below.
Choose counts only for the agents you want to use.

The project launcher checks your saved selection, the installed NTM's actual
provider support, and your Safe/Vibe policy before asking to start the session.
An unsupported or missing provider can still be opened directly after repair;
do not substitute a different provider's flag. The normal workspace option
does not send a task automatically.

EOF
        printf 'To find and attach to the existing session:\n\n```bash\n'
        onboard_lesson_command ntm
        printf ' list\n'
        onboard_lesson_command ntm
        printf ' attach onboard-practice\n```\n\n'
        printf '%s\n\n' 'Complete any provider login inside its pane. Installed does not mean authenticated. Start with one agent, review its result, then add collaborators deliberately.'
        printf '%s\n\n' 'Use your tmux prefix followed by `d` to detach back to the tutorial shell. Run `onboard` to continue learning while the session stays available.'
    else
        cat <<'EOF'
Review the project options. On the final screen choose **[a] Open in a coding
agent**, then choose an available selected provider. This direct launch needs
no NTM session. The project launcher checks the saved selection and uses the
locked launcher where required. Review provider setup before sending a task.

Exit the agent when you are ready to return to the tutorial shell, then run
`onboard` to continue.

EOF
    fi
}

onboard_lesson_ntm() {
    onboard_lesson_policy_note
    onboard_lesson_selected_agents
    printf '%s\n\n' 'NTM organizes coding agents into persistent tmux sessions. Each agent has its own pane; reconnecting to the session lets you resume supervision.'
    onboard_lesson_start_workspace
    if onboard_lesson_ntm_available; then
        printf '## Send a first task\n\n'
        printf 'When the session is ready, send a small review task:\n\n```bash\n'
        onboard_lesson_command ntm
        printf ' send onboard-practice "Describe this project and propose one small improvement. Do not edit files yet."\n```\n\n'
        printf '%s\n\n' '`ntm send` targets the agents in that session. Review which panes will receive it before sending; a task can use provider credits. Use your tmux prefix followed by `d` to detach while the session keeps running.'
    fi
}

onboard_lesson_palette() {
    onboard_lesson_policy_note
    if onboard_lesson_ntm_available; then
        printf '## Review a prompt before sending it\n\n```bash\n'
        onboard_lesson_command ntm
        printf ' palette\n```\n\n'
        printf '%s\n\n' 'Choose a review, testing, architecture, or debugging prompt. Replace generic file names with your project paths and read the complete prompt before sending.'
        printf 'For the workspace created in onboard 5:\n\n```bash\n'
        onboard_lesson_command ntm
        printf ' send onboard-practice "Review the current changes for correctness and missing tests. Report findings before editing."\n```\n\n'
    else
        printf '## Use a prompt directly\n\n'
        printf '%s\n\n' 'Use the project you chose in onboard 5 and open a selected agent directly.'
        onboard_lesson_direct_agent
    fi
    cat <<'EOF'
## A useful first review prompt

> Read the project instructions and the relevant source. Identify the most
> important correctness gap. Explain the evidence, propose a small change,
> and describe how you would verify it. Wait for my review before editing.

Give each agent a clear task, relevant files, success criteria, and boundaries.
For parallel work, agree on file ownership before agents edit overlapping code.
Review the resulting diff and run the project's relevant checks before committing.

EOF
}

onboard_lesson_workflow() {
    onboard_lesson_policy_note
    onboard_lesson_selected_agents
    printf '## Plan, implement, verify, remember\n\n'
    printf '%s\n\n' 'Choose one concrete improvement. Write down the expected behavior, the files involved, and a check that would show the change works.'
    onboard_lesson_start_workspace
    printf '## Work from the project directory\n\n'
    printf '%s\n\n' 'Detach or exit the agent back to your terminal before running the project commands below. Project creation runs in a separate process and does not change this shell directory.'
    if onboard_lesson_project_available; then
        printf 'For the practice project above (use your chosen directory if different):\n\n```bash\ncd "$HOME/projects/my-first-project"\n```\n\n'
    else
        printf '%s\n\n' 'Change into your existing project directory before using task or memory tools.'
    fi
    if [[ -n "${_ONBOARD_LESSON_COMMANDS[bv]:-}" || -n "${_ONBOARD_LESSON_COMMANDS[br]:-}" ]]; then
        printf '%s\n\n' 'Run task commands only in a project with an initialized Beads tracker. If you declined that project option, enable it first or keep the task in your project notes.'
    fi
    local tool=""
    for tool in bv br cm; do
        [[ -n "${_ONBOARD_LESSON_COMMANDS[$tool]:-}" ]] || continue
        printf '```bash\n'
        onboard_lesson_command "$tool"
        case "$tool" in
            bv) printf ' --robot-triage\n' ;;
            br) printf ' ready --json\n' ;;
            cm) printf ' context "Describe the task you plan to implement" --json\n' ;;
        esac
        printf '```\n\n'
    done
    cat <<'EOF'
## Review and finish the task

Read `AGENTS.md` in the project. Give each collaborator a distinct responsibility
and agree on file ownership before editing. Ask for a proposed change, inspect
the diff, and run the checks appropriate to the project. Review the result
before committing or sending a new task.

EOF
    if [[ -n "${_ONBOARD_LESSON_COMMANDS[ubs]:-}" ]]; then
        printf 'The selected bug scanner can provide an additional check:\n\n```bash\n'
        onboard_lesson_command ubs
        printf ' .\n```\n\n'
    fi
    printf '%s\n\n' 'Record what changed, which checks actually ran, and any remaining gap. Save reusable lessons with the memory and task tools you selected, or in the project notes.'
    onboard_lesson_account_backup
}

onboard_lesson_markdown() {
    local file="$1" block="" line="" start="" end="" inside=false replaced=false invalid=false
    local check_only=false
    [[ "${2:-}" != --check-template ]] || check_only=true
    case "${file##*/}" in
        04_agents_login.md) block=agents ;;
        05_ntm_core.md) block=ntm ;;
        06_ntm_command_palette.md) block=palette ;;
        07_flywheel_loop.md) block=workflow ;;
        *)
            [[ "$check_only" == true ]] || cat -- "$file"
            return $?
            ;;
    esac
    if [[ "$check_only" != true ]]; then
        onboard_prepare_lesson_policy || return 1
    fi
    start="<!-- acfs:onboard:$block:start -->"
    end="<!-- acfs:onboard:$block:end -->"
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" == "$start" ]]; then
            if [[ "$inside" != false || "$replaced" != false ]]; then
                invalid=true
                break
            fi
            inside=true
            if [[ "$check_only" != true ]]; then
                case "$block" in
                    agents) onboard_lesson_agents ;;
                    ntm) onboard_lesson_ntm ;;
                    palette) onboard_lesson_palette ;;
                    workflow) onboard_lesson_workflow ;;
                esac
            fi
        elif [[ "$line" == "$end" ]]; then
            if [[ "$inside" != true ]]; then
                invalid=true
                break
            fi
            inside=false
            replaced=true
        elif [[ "$inside" == false && "$check_only" != true ]]; then
            printf '%s\n' "$line"
        fi
    done < "$file"
    if [[ "$invalid" == true || "$inside" == true || "$replaced" != true ]]; then
        printf 'Onboarding lesson templates are incomplete; run acfs update --repair-runtime, then retry this lesson.\n' >&2
        return 1
    fi
}

# Render markdown content
render_markdown() {
    local file=$1

    if has_glow; then
        # Prevent glow's built-in pager from blocking on long lessons
        PAGER="cat" glow -s dark "$file"
    elif has_gum; then
        gum format -t markdown < "$file"
    elif command -v bat &>/dev/null; then
        bat --paging=never --style=plain --language=markdown "$file"
    else
        # Basic markdown rendering with sed
        local c_magenta c_cyan c_yellow c_bold c_dim c_reset
        c_magenta="$(printf '\033[1;35m')"
        c_cyan="$(printf '\033[36m')"
        c_yellow="$(printf '\033[1;33m')"
        c_bold="$(printf '\033[1m')"
        c_dim="$(printf '\033[90m')"
        c_reset="$(printf '\033[0m')"

        sed \
            -e "s/^# \(.*\)$/${c_magenta}\\1${c_reset}/" \
            -e "s/^## \(.*\)$/${c_cyan}\\1${c_reset}/" \
            -e "s/^### \(.*\)$/${c_yellow}\\1${c_reset}/" \
            -e "s/\*\*\([^*]*\)\*\*/${c_bold}\\1${c_reset}/g" \
            -e 's/`\([^`]*\)`/'"${c_cyan}"'\1'"${c_reset}"'/g' \
            -e "s/^---$/${c_dim}────────────────────────────────────────${c_reset}/" \
            -e "s/^- /  • /" \
            "$file"
    fi
}

# Show celebration screen after completing a lesson
show_celebration() {
    local idx=$1
    local title="${LESSON_TITLES[$idx]}"
    local stats completed_count total
    local next_idx=""
    local lesson_number=""
    lesson_number="$(get_lesson_number "$idx" || printf '%d' "$((idx + 1))")"
    local summaries="${LESSON_SUMMARIES[$lesson_number]:-}"
    stats=$(calc_progress_stats)
    IFS='|' read -r completed_count total _ _ <<< "$stats"
    if [[ -z "$summaries" ]]; then
        if all_lessons_complete; then
            summaries="Key concepts from ${title}|You have completed the full onboarding curriculum"
        else
            next_idx="$(get_current_index)"
            if [[ ! "$next_idx" =~ ^[0-9]+$ ]] || (( next_idx < 0 || next_idx >= NUM_LESSONS )); then
                next_idx=$(get_next_incomplete)
            fi
            if [[ "$next_idx" =~ ^[0-9]+$ ]] && (( next_idx >= 0 && next_idx < NUM_LESSONS )); then
                local next_lesson_number
                next_lesson_number="$(get_lesson_number "$next_idx" || printf '%d' "$((next_idx + 1))")"
                summaries="Key concepts from ${title}|Next recommended lesson: onboard ${next_lesson_number}"
            else
                summaries="Key concepts from ${title}|Continue anytime with onboard status"
            fi
        fi
    fi

    clear 2>/dev/null || true

    if has_gum; then
        # Build summary bullets
        local summary_text=""
        if [[ -n "$summaries" ]]; then
            IFS='|' read -ra items <<< "$summaries"
            for item in "${items[@]}"; do
                summary_text+="$(gum style --foreground "$ACFS_TEAL" "  ✦ $item")"$'\n'
            done
        fi

        gum style \
            --border double \
            --border-foreground "$ACFS_SUCCESS" \
            --padding "2 4" \
            --margin "2" \
            --align center \
            "$(gum style --foreground "$ACFS_SUCCESS" --bold '🎉 Lesson Complete!')" \
            "" \
            "$(gum style --foreground "$ACFS_PINK" --bold "Lesson ${lesson_number}: $title")" \
            "" \
            "$(gum style --foreground "$ACFS_MUTED" 'You learned:')" \
            "$summary_text" \
            "" \
            "$(gum style --foreground "$ACFS_ACCENT" "Progress: ${completed_count}/${total} lessons")"

        sleep 2
    else
        echo ""
        echo -e "${GREEN}${BOLD}╔═══════════════════════════════════════════════════╗${NC}"
        echo -e "${GREEN}${BOLD}║            🎉 Lesson Complete!                     ║${NC}"
        echo -e "${GREEN}${BOLD}╚═══════════════════════════════════════════════════╝${NC}"
        echo ""
        echo -e "${MAGENTA}${BOLD}Lesson ${lesson_number}: $title${NC}"
        echo ""
        echo -e "${DIM}You learned:${NC}"

        if [[ -n "$summaries" ]]; then
            IFS='|' read -ra items <<< "$summaries"
            for item in "${items[@]}"; do
                echo -e "  ${CYAN}✦${NC} $item"
            done
        fi

        echo ""
        echo -e "${CYAN}Progress: ${completed_count}/${total} lessons${NC}"
        echo ""
        sleep 2
    fi
}

# Show completion certificate when all lessons are done
show_completion_certificate() {
    local completed_at
    completed_at=$(date '+%Y-%m-%d %H:%M')
    local_progress_record_onboard_event "tutorial_completed" "completed" "$NUM_LESSONS" "$NUM_LESSONS" 2>/dev/null || true

    clear 2>/dev/null || true

    if has_gum; then
        gum style \
            --border double \
            --border-foreground "$ACFS_SUCCESS" \
            --padding "2 6" \
            --margin "2" \
            --align center \
            "$(gum style --foreground "$ACFS_ACCENT" --bold '╔═══════════════════════════════════════╗')" \
            "$(gum style --foreground "$ACFS_ACCENT" --bold '║     CERTIFICATE OF COMPLETION         ║')" \
            "$(gum style --foreground "$ACFS_ACCENT" --bold '╚═══════════════════════════════════════╝')" \
            "" \
            "$(gum style --foreground "$ACFS_SUCCESS" --bold '🏆 ACFS Onboarding Complete! 🏆')" \
            "" \
            "$(gum style --foreground "$ACFS_PINK" "You have successfully completed all $NUM_LESSONS lessons")" \
            "$(gum style --foreground "$ACFS_PINK" "of the Agentic Coding Flywheel Setup tutorial.")" \
            "" \
            "$(gum style --foreground "$ACFS_TEAL" "Curriculum Highlights:")" \
            "$(gum style --foreground "$ACFS_MUTED" "  • Linux, SSH, tmux, and shell workflow")" \
            "$(gum style --foreground "$ACFS_MUTED" "  • AI agents, prompts, and local skills")" \
            "$(gum style --foreground "$ACFS_MUTED" "  • Coordination, safety, triage, and memory systems")" \
            "$(gum style --foreground "$ACFS_MUTED" "  • Search, debugging, maintenance, and release tooling")" \
            "" \
            "$(gum style --foreground "$ACFS_PRIMARY" "Completed: $completed_at")" \
            "" \
            "$(gum style --foreground "$ACFS_SUCCESS" --bold '🚀 You are ready to fly! 🚀')"

        echo ""
        gum confirm --affirmative "Continue" --negative "" || true
    else
        echo ""
        echo -e "${CYAN}${BOLD}╔═══════════════════════════════════════════════════════════╗${NC}"
        echo -e "${CYAN}${BOLD}║              CERTIFICATE OF COMPLETION                     ║${NC}"
        echo -e "${CYAN}${BOLD}╚═══════════════════════════════════════════════════════════╝${NC}"
        echo ""
        echo -e "${GREEN}${BOLD}         🏆 ACFS Onboarding Complete! 🏆${NC}"
        echo ""
        echo -e "  You have successfully completed all $NUM_LESSONS lessons"
        echo -e "  of the Agentic Coding Flywheel Setup tutorial."
        echo ""
        echo -e "${CYAN}${BOLD}  Curriculum Highlights:${NC}"
        echo -e "    • Linux, SSH, tmux, and shell workflow"
        echo -e "    • AI agents, prompts, and local skills"
        echo -e "    • Coordination, safety, triage, and memory systems"
        echo -e "    • Search, debugging, maintenance, and release tooling"
        echo ""
        echo -e "${DIM}  Completed: $completed_at${NC}"
        echo ""
        echo -e "${GREEN}${BOLD}         🚀 You are ready to fly! 🚀${NC}"
        echo ""
        read -rp "Press Enter to continue..."
    fi
}

# Show a lesson
show_lesson() {
    local idx=$1
    local file="${LESSONS_DIR}/${LESSON_FILES[$idx]}"
    local lesson_number="" content=""
    lesson_number="$(get_lesson_number "$idx" || printf '%d' "$((idx + 1))")"

    if [[ ! -f "$file" ]]; then
        if has_gum; then
            gum style --foreground "$ACFS_ERROR" "Error: Lesson file not found: $file"
        else
            echo -e "${RED}Error: Lesson file not found: $file${NC}"
        fi
        echo "Please ensure ACFS is properly installed."
        return 1
    fi

    # Capture before rendering so a damaged checkpoint or incomplete template
    # cannot leak part of an outdated static practice block onto the screen.
    content="$(onboard_lesson_markdown "$file")" || return 1
    # An authored next lesson may depend on a tool outside this installation.
    # Preserve the practice and its footer while routing to an available lesson.
    local heading=$'\n## Next\n' after="" footer="" suggested="" next_idx=$((idx + 1))
    if [[ "$_ONBOARD_SELECTION_MODE" == scoped && "$content" == *"$heading"* ]]; then
        after="${content#*"$heading"}"
        local next_link=$'\nonboard ([0-9]+)\n'
        if [[ "$after" =~ $next_link ]]; then
            suggested="$((10#${BASH_REMATCH[1]}))"
            if [[ -n "${LESSON_CATALOG_FILES[$suggested]+x}" && -z "${LESSON_INDEX_BY_NUMBER[$suggested]+x}" ]]; then
                if [[ "$after" == *$'\n---\n'* ]]; then
                    footer=$'\n\n---\n'"${after#*$'\n---\n'}"
                fi
                content="${content%%"$heading"*}$heading"
                if (( next_idx < NUM_LESSONS )); then
                    content+=$'\n'"${LESSON_TITLES[$next_idx]}"$'\n\n```bash\nonboard '"${LESSON_NUMBERS[$next_idx]}"$'\n```'
                else
                    content+=$'\nRun `onboard status` to review your progress.'
                fi
                content+="$footer"
            fi
        fi
    fi

    local_progress_record_onboard_lesson "started" "$idx" "$lesson_number" 2>/dev/null || true

    clear 2>/dev/null || true

    # Header with step indicator
    if has_gum; then
        # Build progress dots
        local dots=""
        for ((i = 0; i < NUM_LESSONS; i++)); do
            if is_completed "$i"; then
                dots+="$(gum style --foreground "$ACFS_SUCCESS" "●") "
            elif [[ $i -eq $idx ]]; then
                dots+="$(gum style --foreground "$ACFS_PRIMARY" --bold "●") "
            else
                dots+="$(gum style --foreground "$ACFS_MUTED" "○") "
            fi
        done

        gum style \
            --border rounded \
            --border-foreground "$ACFS_PRIMARY" \
            --padding "1 2" \
            --margin "0 0 1 0" \
            "$(gum style --foreground "$ACFS_ACCENT" "Lesson ${lesson_number} ($((idx + 1))/$NUM_LESSONS)")
$dots
$(gum style --foreground "$ACFS_PINK" --bold "${LESSON_TITLES[$idx]}")"
    else
        echo -e "${BOLD}${MAGENTA}Lesson ${lesson_number}: ${LESSON_TITLES[$idx]}${NC}"
        echo -e "${DIM}─────────────────────────────────────────${NC}"
        echo ""
    fi

    # Content
    render_markdown /dev/stdin <<< "$content"

    echo ""

    # Navigation with gum
    local last_idx=$((NUM_LESSONS - 1))
    if has_gum_ui; then
        gum style --foreground "$ACFS_MUTED" "─────────────────────────────────────────"

        # Build navigation options
        local -a nav_items=()
        nav_items+=("📋 [m] Menu")
        [[ $idx -gt 0 ]] && nav_items+=("⬅️  [p] Previous")
        [[ $idx -lt $last_idx ]] && nav_items+=("➡️  [n] Next")
        nav_items+=("✅ [c] Mark complete")
        nav_items+=("👋 [q] Quit")

        local action=""
        action=$(printf '%s\n' "${nav_items[@]}" | gum choose \
            --cursor.foreground "$ACFS_ACCENT" \
            --selected.foreground "$ACFS_SUCCESS") || true

        # Handle empty action (Esc pressed or gum failed) -> return to menu
        if [[ -z "$action" ]]; then
            return 0
        fi

        case "$action" in
            *"[m]"*) return 0 ;;
            *"[p]"*)
                if [[ $idx -gt 0 ]]; then
                    if ! set_current $((idx - 1)); then
                        return 0
                    fi
                    show_lesson $((idx - 1))
                    return $?
                fi
                ;;
            *"[n]"*)
                if [[ $idx -lt $last_idx ]]; then
                    if ! set_current $((idx + 1)); then
                        return 0
                    fi
                    show_lesson $((idx + 1))
                    return $?
                fi
                ;;
            *"[c]"*)
                local next_idx
                if ! mark_completed "$idx"; then
                    return 0
                fi
                show_celebration "$idx"
                if all_lessons_complete; then
                    show_completion_certificate
                    return 0
                fi
                next_idx="$(get_current_index)"
                if [[ ! "$next_idx" =~ ^[0-9]+$ ]] || (( next_idx < 0 || next_idx >= NUM_LESSONS )); then
                    next_idx=$(get_next_incomplete)
                fi
                if [[ "$next_idx" =~ ^[0-9]+$ ]] && (( next_idx != idx )); then
                    show_lesson "$next_idx"
                    return $?
                fi
                return 0
                ;;
            *"[q]"*) exit 0 ;;
            *) return 0 ;;  # Unknown action -> back to menu
        esac
    else
        if ! has_interactive_tty; then
            return 0
        fi

        echo -e "${DIM}─────────────────────────────────────────${NC}"

        # Navigation
        local nav_options="[m] Menu"
        if [[ $idx -gt 0 ]]; then
            nav_options+="  [p] Previous"
        fi
        if [[ $idx -lt $last_idx ]]; then
            nav_options+="  [n] Next"
        fi
        nav_options+="  [c] Mark complete  [q] Quit"

        echo -e "${DIM}$nav_options${NC}"
        echo ""

        while true; do
            # `onboard N` from a non-TTY (Claude Code's Bash tool, ntm spawn,
            # `</dev/null`) hits EOF here; without the guard `read` fails with
            # action="" and this loop re-prompts unboundedly, pegging a core.
            read -rp "$(echo -e "${CYAN}Action:${NC} ")" action || return 0
            case "$action" in
                m|M) return 0 ;;
                p|P)
                    if [[ $idx -gt 0 ]]; then
                        if ! set_current $((idx - 1)); then
                            return 0
                        fi
                        show_lesson $((idx - 1))
                        return $?
                    fi
                    ;;
                n|N)
                    if [[ $idx -lt $last_idx ]]; then
                        if ! set_current $((idx + 1)); then
                            return 0
                        fi
                        show_lesson $((idx + 1))
                        return $?
                    fi
                    ;;
                c|C)
                    local next_idx
                    if ! mark_completed "$idx"; then
                        return 0
                    fi
                    show_celebration "$idx"
                    if all_lessons_complete; then
                        show_completion_certificate
                        return 0
                    fi
                    next_idx="$(get_current_index)"
                    if [[ ! "$next_idx" =~ ^[0-9]+$ ]] || (( next_idx < 0 || next_idx >= NUM_LESSONS )); then
                        next_idx=$(get_next_incomplete)
                    fi
                    if [[ "$next_idx" =~ ^[0-9]+$ ]] && (( next_idx != idx )); then
                        show_lesson "$next_idx"
                        return $?
                    fi
                    return 0
                    ;;
                q|Q) exit 0 ;;
                "") ;;
                *) echo -e "${YELLOW}Invalid option. Use m/p/n/c/q${NC}" ;;
            esac
        done
    fi
}

# Show completion status
show_status() {
    print_header

    local completed_count=0 i
    for (( i = 0; i < NUM_LESSONS; i++ )); do
        if is_completed "$i"; then
            ((completed_count += 1))
        fi
    done
    local_progress_record_onboard_event "status_invoked" "observed" "$completed_count" "$NUM_LESSONS" 2>/dev/null || true

    if (( NUM_LESSONS == 0 )); then
        show_no_lessons_notice
        echo ""
        if has_gum && has_interactive_tty; then
            gum confirm --affirmative "Continue" --negative "" "Return to menu?" || true
        elif has_interactive_tty; then
            read -rp "Press Enter to continue..."
        fi
        return 0
    fi

    if has_gum; then
        # Styled progress display with gum
        local percent=$((completed_count * 100 / NUM_LESSONS))
        local filled=$((percent / 2))
        local empty=$((50 - filled))

        local bar=""
        for ((i = 0; i < filled; i++)); do bar+="█"; done
        for ((i = 0; i < empty; i++)); do bar+="░"; done

        gum style \
            --border rounded \
            --border-foreground "$ACFS_ACCENT" \
            --padding "1 2" \
            --margin "0 0 1 0" \
            "$(gum style --foreground "$ACFS_PINK" --bold "📊 Progress: $completed_count/$NUM_LESSONS lessons")

$(gum style --foreground "$ACFS_PRIMARY" "$bar") $(gum style --foreground "$ACFS_SUCCESS" --bold "$percent%")"

        # Lesson list with styled status
        echo ""
        local current_lesson_num
        current_lesson_num="$(get_current)"
        for (( i = 0; i < NUM_LESSONS; i++ )); do
            local status_icon
            local status_color
            local lesson_number
            lesson_number="$(get_lesson_number "$i" || printf '%d' "$((i + 1))")"
            if is_completed "$i"; then
                status_icon="✓"
                status_color="$ACFS_SUCCESS"
            elif [[ "$lesson_number" == "$current_lesson_num" ]]; then
                status_icon="●"
                status_color="$ACFS_PRIMARY"
            else
                status_icon="○"
                status_color="$ACFS_MUTED"
            fi
            echo "  $(gum style --foreground "$status_color" "$status_icon") $(gum style --foreground "$ACFS_TEAL" "[${lesson_number}]") ${LESSON_TITLES[$i]}"
        done

        echo ""

        if all_lessons_complete; then
            gum style \
                --foreground "$ACFS_SUCCESS" \
                --bold \
                "🎉 All lessons complete! You're ready to fly!"
        else
            local next_idx
            next_idx=$(get_next_incomplete)
            local next_lesson_number
            next_lesson_number="$(get_lesson_number "$next_idx" || printf '%d' "$((next_idx + 1))")"
            echo "$(gum style --foreground "$ACFS_MUTED" "Next up:") $(gum style --foreground "$ACFS_PRIMARY" "Lesson ${next_lesson_number} - ${LESSON_TITLES[$next_idx]}")"
        fi

        echo ""
        if has_interactive_tty; then
            gum confirm --affirmative "Continue" --negative "" "Ready to continue?" || true
        fi
    else
        echo -e "${BOLD}Progress: $completed_count/$NUM_LESSONS lessons completed${NC}"
        echo ""

        # Progress bar (width based on lesson count)
        local filled=$((completed_count * 45 / NUM_LESSONS))
        local empty=$((45 - filled))
        local i
        printf '%b' "${GREEN}"
        for ((i = 0; i < filled; i++)); do printf '█'; done
        printf '%b' "${DIM}"
        for ((i = 0; i < empty; i++)); do printf '░'; done
        printf '%b' "${NC}"
        echo " $((completed_count * 100 / NUM_LESSONS))%"
        echo ""

        for (( i = 0; i < NUM_LESSONS; i++ )); do
            echo -e "  $(format_lesson "$i")"
        done

        echo ""

        if all_lessons_complete; then
            echo -e "${GREEN}${BOLD}All lessons complete! You're ready to fly!${NC}"
        else
            local next_idx
            next_idx=$(get_next_incomplete)
            local next_lesson_number
            next_lesson_number="$(get_lesson_number "$next_idx" || printf '%d' "$((next_idx + 1))")"
            echo -e "${CYAN}Next up: Lesson ${next_lesson_number} - ${LESSON_TITLES[$next_idx]}${NC}"
        fi

        echo ""
        if has_interactive_tty; then
            read -rp "Press Enter to continue..."
        fi
    fi
}

# ─────────────────────────────────────────────────────────────────────────────
# Main
# ─────────────────────────────────────────────────────────────────────────────

main_menu() {
    if ! has_interactive_tty; then
        echo "Interactive menu requires a TTY. Run 'onboard <lesson-number>', 'onboard status', or 'onboard --help'." >&2
        return 1
    fi

    while true; do
        print_header

        local choice
        if has_gum_ui; then
            choice=$(show_menu_gum)
        else
            choice=$(show_menu_basic)
        fi

        if [[ "$choice" =~ ^[0-9]+$ ]]; then
            # Support dynamically discovered lesson counts instead of assuming
            # the menu will never exceed two digits.
            local idx=""
            idx="$(get_lesson_index_by_number "$((10#$choice))" || true)"
            if [[ -n "$idx" ]]; then
                if ! set_current "$idx"; then
                    continue
                fi
                show_lesson "$idx"
            else
                echo -e "${YELLOW}Invalid lesson number. Please try again.${NC}"
                sleep 1
            fi
            continue
        fi

        case "$choice" in
            a)
                show_auth_flow
                ;;
            r)
                if has_gum; then
                    if gum confirm "Reset all progress?"; then
                        reset_progress || continue
                    fi
                else
                    read -rp "Reset all progress? [y/N] " confirm
                    if [[ "$confirm" =~ ^[Yy]$ ]]; then
                        reset_progress || continue
                    fi
                fi
                ;;
            s)
                show_status
                ;;
            t)
                show_completion_certificate
                ;;
            q)
                echo -e "${GREEN}Happy coding!${NC}"
                exit 0
                ;;
            invalid)
                echo -e "${YELLOW}Invalid choice. Please try again.${NC}"
                sleep 1
                ;;
        esac
    done
}

# Handle command line arguments
onboard_main() {
    local arg="${1:-}"
    local idx=""
    local cheatsheet_script=""
    local candidate=""

    local scoped=false
    # Help/version remain available for recovery. Credential introspection has
    # its own structured error response; tutorial actions validate before they
    # can initialize, reset, or advance either progress file.
    case "$arg" in
        help|--help|-h)
            if onboard_load_module_selection; then
                [[ "$_ONBOARD_SELECTION_MODE" != scoped ]] || scoped=true
            else
                printf 'Showing the complete lesson catalog for recovery.\n' >&2
            fi
            ;;
        version|--version|-v|credential-status|--credential-status|--check-runtime) ;;
        *)
            onboard_load_module_selection || return 1
            [[ "$_ONBOARD_SELECTION_MODE" != scoped ]] || scoped=true
            ;;
    esac
    discover_lessons "$scoped"

    if [[ "$arg" =~ ^[0-9]+$ ]]; then
        idx="$(get_lesson_index_by_number "$((10#$arg))" || true)"
        if [[ -n "$idx" ]]; then
            init_progress
            local_progress_record_onboard_event "session_started" "started" "" "$NUM_LESSONS" 2>/dev/null || true
            if ! set_current "$idx"; then
                return 1
            fi
            show_lesson "$idx"
            return $?
        fi

        local excluded_file="${LESSON_CATALOG_FILES[$((10#$arg))]:-}"
        if [[ -n "$excluded_file" ]]; then
            printf 'Lesson %s requires %s. Run onboard list for the lessons in your saved installation.\n' \
                "$arg" "${LESSON_REQUIRED_MODULES[$excluded_file]}" >&2
        elif (( NUM_LESSONS == 0 )); then
            echo "No lessons are available in $LESSONS_DIR"
        else
            echo "Lesson $arg was not found. Run 'onboard status' to see the available lesson numbers."
        fi
        return 1
    fi

    case "$arg" in
        --check-runtime)
            if [[ $# -ne 1 ]]; then
                printf 'Error: onboard --check-runtime does not accept additional arguments\n' >&2
                return 2
            fi
            onboard_check_runtime
            return $?
            ;;
        --lesson-files)
            # Read-only, for acfs info: the lessons this installation offers.
            (( NUM_LESSONS == 0 )) || printf '%s\n' "${LESSON_FILES[@]}"
            return 0
            ;;
        credential-status|--credential-status)
            if [[ $# -ne 1 ]]; then
                printf 'Error: onboard credential-status does not accept setup or requirement flags\n' >&2
                return 2
            fi
            onboard_credential_status_json
            return $?
            ;;
        --cheatsheet|cheatsheet)
            shift || true
            for candidate in \
                "$_ONBOARD_ACFS_HOME/scripts/lib/cheatsheet.sh" \
                "$_ONBOARD_SCRIPT_DIR/../../scripts/lib/cheatsheet.sh" \
                "$_ONBOARD_SCRIPT_DIR/../scripts/lib/cheatsheet.sh"; do
                if [[ -f "$candidate" ]]; then
                    cheatsheet_script="$candidate"
                    break
                fi
            done

            if [[ -z "$cheatsheet_script" ]]; then
                echo "Error: cheatsheet.sh not found" >&2
                echo "Re-run the ACFS installer or update to get the latest scripts." >&2
                return 1
            fi

            ACFS_HOME="${_ONBOARD_ACFS_HOME:-}" \
                TARGET_HOME="${_ONBOARD_RUNTIME_HOME:-}" \
                ACFS_SYSTEM_STATE_FILE="${_ONBOARD_SYSTEM_STATE_FILE:-}" \
                ACFS_BIN_DIR="$(onboard_preferred_bin_dir "${_ONBOARD_RUNTIME_HOME:-}" 2>/dev/null || true)" \
                bash "$cheatsheet_script" "$@"
            return $?
            ;;
        reset|--reset)
            init_progress
            reset_progress
            return $?
            ;;
        status|list|--status|--list)
            init_progress
            show_status
            return $?
            ;;
        version|--version|-v)
            echo "onboard v$VERSION"
            return 0
            ;;
        help|--help|-h)
            cat <<EOF
ACFS Onboarding Tutorial

Usage:
  onboard           Launch interactive menu
  onboard N         Jump to lesson number N from the lesson filenames
  onboard status    Show completion status
  onboard list      Alias for 'status'
  onboard --status  Alias for 'status'
  onboard --list    Alias for 'status'
  onboard --check-runtime  Verify tutorial runtime and lessons (read-only)
  onboard credential-status  Inspect optional credential sources as JSON (read-only)
  onboard reset     Reset all progress
  onboard --reset   Alias for 'reset'
  onboard help      Alias for '--help'
  onboard --cheatsheet [query]  Show ACFS command cheatsheet
  onboard version   Show version
  onboard --help    Show this help

Lessons:
$(if (( NUM_LESSONS == 0 )); then
    printf '  No lessons discovered in %s\n' "$LESSONS_DIR"
else
    for (( i = 0; i < NUM_LESSONS; i++ )); do
        printf '  %s - %s\n' "$(get_lesson_number "$i" || printf '%d' "$((i + 1))")" "${LESSON_TITLES[$i]}"
    done
fi)

Environment:
  ACFS_LESSONS_DIR   Path to lesson files (default: $LESSONS_DIR)
  ACFS_PROGRESS_FILE Path to progress file (default: $PROGRESS_FILE)
  ACFS_STATE_FILE    Optional checkpoint; must belong to this installation
  ACFS_LOCAL_PROGRESS=off disables local milestone recording
  ACFS_LOCAL_PROGRESS_FILE overrides the milestone file path
EOF
            return 0
            ;;
        "")
            init_progress
            local_progress_record_onboard_event "session_started" "started" "" "$NUM_LESSONS" 2>/dev/null || true
            main_menu
            return $?
            ;;
        *)
            echo "Unknown command: $arg"
            echo "Run 'onboard --help' for usage."
            return 1
            ;;
    esac
}

onboard_restore_shell_options_if_sourced() {
    [[ "$_ONBOARD_WAS_SOURCED" == "true" ]] || return 0

    if [[ "$_ONBOARD_ORIGINAL_HOME_WAS_SET" == "true" ]]; then
        HOME="$_ONBOARD_ORIGINAL_HOME"
        export HOME
    else
        unset HOME
    fi

    if [[ "$_ONBOARD_ORIGINAL_PATH_WAS_SET" == "true" ]]; then
        PATH="$_ONBOARD_ORIGINAL_PATH"
        export PATH
    else
        unset PATH
    fi

    [[ "$_ONBOARD_RESTORE_ERREXIT" == "true" ]] || set +e
    [[ "$_ONBOARD_RESTORE_NOUNSET" == "true" ]] || set +u
    [[ "$_ONBOARD_RESTORE_PIPEFAIL" == "true" ]] || set +o pipefail
}

if [[ "$_ONBOARD_WAS_SOURCED" == true ]]; then
    discover_lessons
fi
onboard_restore_shell_options_if_sourced

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    onboard_main "$@"
fi
