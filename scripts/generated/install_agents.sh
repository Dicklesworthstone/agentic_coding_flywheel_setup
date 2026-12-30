#!/bin/bash -p
# shellcheck disable=SC1090,SC1091
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    builtin printf '%s\n' 'ERROR: install_agents.sh is a source-only library; run install.sh --only <module-id>' >&2
    exit 2
fi
# ============================================================
# AUTO-GENERATED FROM acfs.manifest.yaml - DO NOT EDIT
# Regenerate: bun run generate (from packages/manifest)
# ============================================================

set -euo pipefail

# Generated scripts can execute root-context manifest commands. Establish the
# same OS-owned command-search invariant as install.sh before even resolving
# this script's directory.
export PATH="/usr/sbin:/usr/bin:/sbin:/bin"

# Resolve the script itself before deriving any trusted sibling path. Bash
# preserves the lexical symlink invocation in BASH_SOURCE, so dirname alone
# would let an attacker-selected sibling lib directory become the trust root.
if [[ ! -x /usr/bin/readlink ]]     || ! ACFS_GENERATED_SCRIPT_PATH="$(/usr/bin/readlink -f -- "${BASH_SOURCE[0]}" 2>/dev/null)"     || [[ -z "$ACFS_GENERATED_SCRIPT_PATH" ]]     || [[ ! -f "$ACFS_GENERATED_SCRIPT_PATH" ]]; then
    printf '[ERROR] Unable to canonicalize generated installer path
' >&2
    return 1 2>/dev/null || exit 1
fi
ACFS_GENERATED_SCRIPT_DIR="${ACFS_GENERATED_SCRIPT_PATH%/*}"
[[ -n "$ACFS_GENERATED_SCRIPT_DIR" ]] || ACFS_GENERATED_SCRIPT_DIR="/"

# Ensure logging functions available
if [[ -f "$ACFS_GENERATED_SCRIPT_DIR/../lib/logging.sh" ]]; then
    source "$ACFS_GENERATED_SCRIPT_DIR/../lib/logging.sh"
else
    # Fallback logging functions if logging.sh not found
    # Progress/status output should go to stderr so stdout stays clean for piping.
    log_step() { echo "[*] $*" >&2; }
    log_section() { echo "" >&2; echo "=== $* ===" >&2; }
    log_success() { echo "[OK] $*" >&2; }
    log_error() { echo "[ERROR] $*" >&2; }
    log_warn() { echo "[WARN] $*" >&2; }
    log_info() { echo "    $*" >&2; }
fi

# Source install helpers (run_as_*_shell, selection helpers)
if [[ -f "$ACFS_GENERATED_SCRIPT_DIR/../lib/install_helpers.sh" ]]; then
    # This marker is process-minted control state, never caller configuration.
    # Discard any inherited value before deciding whether this script owns the
    # helper security boundary or is being sourced by install.sh.
    unset ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE
    if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
        ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE=1
    fi
    source "$ACFS_GENERATED_SCRIPT_DIR/../lib/install_helpers.sh"
    unset ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE
fi

acfs_generated_system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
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

acfs_generated_resolve_current_user() {
    local current_user=""
    local id_bin=""
    local whoami_bin=""

    id_bin="$(acfs_generated_system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]]; then
        current_user="$("$id_bin" -un 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]]; then
        whoami_bin="$(acfs_generated_system_binary_path whoami 2>/dev/null || true)"
        if [[ -n "$whoami_bin" ]]; then
            current_user="$("$whoami_bin" 2>/dev/null || true)"
        fi
    fi

    [[ -n "$current_user" ]] || return 1
    printf '%s\n' "$current_user"
}

acfs_generated_getent_passwd_entry() {
    local user="${1-}"
    local getent_bin=""
    local passwd_entry=""
    local passwd_line=""
    local printed_any=false

    getent_bin="$(acfs_generated_system_binary_path getent 2>/dev/null || true)"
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

acfs_generated_passwd_home_from_entry() {
    local passwd_entry="${1:-}"
    local passwd_home=""

    [[ -n "$passwd_entry" ]] || return 1
    IFS=: read -r _ _ _ _ _ passwd_home _ <<< "$passwd_entry"
    if [[ -n "$passwd_home" ]] && [[ "$passwd_home" == /* ]] && [[ "$passwd_home" != "/" ]]; then
        printf '%s\n' "${passwd_home%/}"
        return 0
    fi

    return 1
}

acfs_generated_target_user_exists() {
    local user="${1:-}"
    local id_bin=""

    [[ -n "$user" ]] || return 1
    id_bin="$(acfs_generated_system_binary_path id 2>/dev/null || true)"
    [[ -n "$id_bin" ]] || return 1
    "$id_bin" "$user" >/dev/null 2>&1
}

acfs_generated_default_home_for_new_user() {
    local user="${1:-}"

    [[ -n "$user" ]] || return 1
    [[ "$user" =~ ^[a-z_][a-z0-9._-]*$ ]] || return 1

    if [[ "$user" == "root" ]]; then
        printf '/root\n'
        return 0
    fi

    printf '/home/%s\n' "$user"
}

# When running a generated installer directly (not sourced by install.sh),
# set sane defaults and derive ACFS paths from the script location so
# contract validation passes and local assets are discoverable.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    # Match install.sh defaults
    if [[ -z "${TARGET_USER:-}" ]]; then
        if [[ $EUID -eq 0 ]] && [[ -z "${SUDO_USER:-}" ]]; then
            _ACFS_DETECTED_USER="ubuntu"
        else
            _ACFS_DETECTED_USER="${SUDO_USER:-}"
            if [[ -z "$_ACFS_DETECTED_USER" ]]; then
                _ACFS_DETECTED_USER="$(acfs_generated_resolve_current_user 2>/dev/null || true)"
            fi
            if [[ -z "$_ACFS_DETECTED_USER" ]]; then
                log_error "Unable to resolve the current user for TARGET_USER"
                exit 1
            fi
        fi
        TARGET_USER="$_ACFS_DETECTED_USER"
    fi
    unset _ACFS_DETECTED_USER

    if declare -f _acfs_validate_target_user >/dev/null 2>&1; then
        _acfs_validate_target_user "${TARGET_USER}" "TARGET_USER" || exit 1
    elif [[ -z "${TARGET_USER:-}" ]] || [[ ! "${TARGET_USER}" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
        log_error "Invalid TARGET_USER '${TARGET_USER:-<empty>}' (expected: lowercase user name like 'ubuntu')"
        exit 1
    fi

    MODE="${MODE:-vibe}"

    _ACFS_EXPLICIT_TARGET_HOME="${TARGET_HOME:-}"
    if [[ -n "$_ACFS_EXPLICIT_TARGET_HOME" ]]; then
        _ACFS_EXPLICIT_TARGET_HOME="${_ACFS_EXPLICIT_TARGET_HOME%/}"
    fi
    _ACFS_RESOLVED_TARGET_HOME=""
    if declare -f _acfs_resolve_target_home >/dev/null 2>&1; then
        _ACFS_RESOLVED_TARGET_HOME="$(_acfs_resolve_target_home "${TARGET_USER}" "$_ACFS_EXPLICIT_TARGET_HOME" || true)"
    else
        if [[ "${TARGET_USER}" == "root" ]]; then
            _ACFS_RESOLVED_TARGET_HOME="/root"
        else
            _acfs_passwd_entry="$(acfs_generated_getent_passwd_entry "${TARGET_USER}" 2>/dev/null || true)"
            if [[ -n "$_acfs_passwd_entry" ]]; then
                _ACFS_RESOLVED_TARGET_HOME="$(acfs_generated_passwd_home_from_entry "$_acfs_passwd_entry" 2>/dev/null || true)"
            else
                _acfs_current_user="$(acfs_generated_resolve_current_user 2>/dev/null || true)"
                _acfs_current_home="${HOME:-}"
                if [[ -n "$_acfs_current_home" ]]; then
                    _acfs_current_home="${_acfs_current_home%/}"
                fi
                if [[ "${_acfs_current_user:-}" == "${TARGET_USER}" ]] && [[ -n "$_acfs_current_home" ]] && [[ "$_acfs_current_home" == /* ]] && [[ "$_acfs_current_home" != "/" ]] && { [[ -z "$_ACFS_EXPLICIT_TARGET_HOME" ]] || [[ "$_acfs_current_home" == "$_ACFS_EXPLICIT_TARGET_HOME" ]]; }; then
                    _ACFS_RESOLVED_TARGET_HOME="$_acfs_current_home"
                fi
                unset _acfs_current_user _acfs_current_home
            fi
            unset _acfs_passwd_entry
        fi
    fi
    if [[ -z "$_ACFS_RESOLVED_TARGET_HOME" ]] && [[ $EUID -eq 0 ]] && ! acfs_generated_target_user_exists "${TARGET_USER}"; then
        if [[ -n "$_ACFS_EXPLICIT_TARGET_HOME" ]] && [[ "$_ACFS_EXPLICIT_TARGET_HOME" == /* ]] && [[ "$_ACFS_EXPLICIT_TARGET_HOME" != "/" ]]; then
            _ACFS_RESOLVED_TARGET_HOME="$_ACFS_EXPLICIT_TARGET_HOME"
        else
            _ACFS_RESOLVED_TARGET_HOME="$(acfs_generated_default_home_for_new_user "${TARGET_USER}" 2>/dev/null || true)"
        fi
    fi
    if [[ -n "$_ACFS_RESOLVED_TARGET_HOME" ]]; then
        TARGET_HOME="${_ACFS_RESOLVED_TARGET_HOME%/}"
    fi
    unset _ACFS_EXPLICIT_TARGET_HOME _ACFS_RESOLVED_TARGET_HOME

    if [[ -z "${TARGET_HOME:-}" ]] || [[ "${TARGET_HOME}" == "/" ]] || [[ "${TARGET_HOME}" != /* ]]; then
        log_error "Invalid TARGET_HOME for '${TARGET_USER}': ${TARGET_HOME:-<empty>} (must be an absolute path and cannot be '/')"
        exit 1
    fi

    # Internal path/checksum authority is process-minted in direct mode. Never
    # accept caller-provided ACFS_* path overrides or CHECKSUMS_FILE here.
    unset ACFS_BOOTSTRAP_DIR ACFS_LIB_DIR ACFS_GENERATED_DIR ACFS_ASSETS_DIR
    unset ACFS_CHECKSUMS_YAML ACFS_MANIFEST_YAML CHECKSUMS_FILE
    unset ACFS_MANIFEST_INDEX_LOADED ACFS_GENERATED_SELECTION_READY
    if ! ACFS_BOOTSTRAP_DIR="$(/usr/bin/readlink -f -- "$ACFS_GENERATED_SCRIPT_DIR/../.." 2>/dev/null)"         || [[ -z "$ACFS_BOOTSTRAP_DIR" ]]         || [[ "$ACFS_BOOTSTRAP_DIR" == "/" ]]         || [[ ! -d "$ACFS_BOOTSTRAP_DIR" ]]; then
        log_error "Unable to derive generated installer repository root"
        exit 1
    fi

    ACFS_BIN_DIR="${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}"
    if [[ -z "${ACFS_BIN_DIR:-}" ]] || [[ "${ACFS_BIN_DIR}" == "/" ]] || [[ "${ACFS_BIN_DIR}" != /* ]]; then
        log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${ACFS_BIN_DIR:-<empty>})"
        exit 1
    fi
    ACFS_LIB_DIR="$ACFS_BOOTSTRAP_DIR/scripts/lib"
    ACFS_GENERATED_DIR="$ACFS_BOOTSTRAP_DIR/scripts/generated"
    ACFS_ASSETS_DIR="$ACFS_BOOTSTRAP_DIR/acfs"
    ACFS_CHECKSUMS_YAML="$ACFS_BOOTSTRAP_DIR/checksums.yaml"
    ACFS_MANIFEST_YAML="$ACFS_BOOTSTRAP_DIR/acfs.manifest.yaml"

    export TARGET_USER TARGET_HOME MODE ACFS_BIN_DIR
    export ACFS_BOOTSTRAP_DIR ACFS_LIB_DIR ACFS_GENERATED_DIR ACFS_ASSETS_DIR ACFS_CHECKSUMS_YAML ACFS_MANIFEST_YAML

fi

acfs_generated_ensure_selection() {
    if [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" != "true" ]]; then
        local manifest_index="${ACFS_GENERATED_DIR:-$ACFS_GENERATED_SCRIPT_DIR}/manifest_index.sh"
        if [[ ! -f "$manifest_index" ]]; then
            log_error "Manifest index not found: $manifest_index"
            return 1
        fi
        source "$manifest_index"
        ACFS_MANIFEST_INDEX_LOADED=true
        export ACFS_MANIFEST_INDEX_LOADED
    fi

    if [[ "${ACFS_GENERATED_SELECTION_READY:-false}" != "true" ]]; then
        if ! declare -f acfs_resolve_selection >/dev/null 2>&1; then
            log_error "Install selection helper not loaded"
            return 1
        fi
        acfs_resolve_selection || return 1
        ACFS_GENERATED_SELECTION_READY=true
        export ACFS_GENERATED_SELECTION_READY
    fi

    return 0
}

acfs_generated_should_run_module() {
    local module_id="${1:-}"
    [[ -n "$module_id" ]] || return 1
    acfs_generated_ensure_selection || return 1
    should_run_module "$module_id"
}

# Source contract validation
if [[ -f "$ACFS_GENERATED_SCRIPT_DIR/../lib/contract.sh" ]]; then
    source "$ACFS_GENERATED_SCRIPT_DIR/../lib/contract.sh"
fi

# Optional security verification for upstream installer scripts.
# Scripts that need it should call: acfs_security_init
ACFS_SECURITY_READY=false
acfs_security_init() {
    if [[ "${ACFS_SECURITY_READY}" = "true" ]]; then
        return 0
    fi

    local security_lib="$ACFS_GENERATED_SCRIPT_DIR/../lib/security.sh"
    if [[ ! -f "$security_lib" ]]; then
        log_error "Security library not found: $security_lib"
        return 1
    fi

    # Use ACFS_CHECKSUMS_YAML if set by install.sh bootstrap (overrides security.sh default)
    if [[ -n "${ACFS_CHECKSUMS_YAML:-}" ]]; then
        export CHECKSUMS_FILE="${ACFS_CHECKSUMS_YAML}"
    fi

    # shellcheck source=../lib/security.sh
    # shellcheck disable=SC1091  # runtime relative source
    source "$security_lib"
    load_checksums || { log_error "Failed to load checksums.yaml"; return 1; }
    ACFS_SECURITY_READY=true
    return 0
}

# Category: agents
# Generated modules: 7

# Claude Code
acfs_generated_install_agents_claude() {
    local module_id="agents.claude"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping agents.claude (not selected)"
        return 0
    fi
    log_step "Installing agents.claude"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: agents.claude"
    else
        if ! {
            # Try security-verified install (no unverified fallback; fail closed)
            local install_success=false
            local verified_installer_file=""
            local verified_installer_chmod_bin=""

                # Cleared per attempt so a stale reason from an earlier module can
                # never be misattributed to this one.
                ACFS_LAST_MODULE_FAILURE_REASON=""
            if acfs_security_init; then
                local known_installers_decl=""
                # Check if KNOWN_INSTALLERS is available as an associative array (declare -A)
                known_installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null || true)"
                if [[ "$known_installers_decl" == declare\ -A* ]]; then
                    local tool="claude"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "agents.claude: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "agents.claude: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "agents.claude: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "agents.claude: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "agents.claude: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" 'latest' < /dev/null; then
                            install_success=true
                        else
                            log_error "agents.claude: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "agents.claude: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "agents.claude: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "agents.claude: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "agents.claude: acfs_security_init failed - check security.sh and checksums.yaml"
                ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
            fi
            if [[ -n "$verified_installer_file" ]]; then
                _acfs_remove_temp_files "$verified_installer_file"
                verified_installer_file=""
            fi

            # Verified install is required - no fallback
            if [[ "$install_success" = "true" ]]; then
                true
            else
                log_error "Verified install failed for agents.claude"
                false
            fi
        }; then
            log_error "agents.claude: verified installer failed"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: for candidate in \"\$HOME/.local/bin/claude\" \"\$HOME/.claude/bin/claude\" \"\$HOME/.claude/local/bin/claude\" \"\$HOME/.bun/bin/claude\"; do (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_CLAUDE'
# Generated helper functions used by this child shell.
acfs_generated_system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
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

# Primary-bin helper functions used by this child shell.
acfs_child_log_error() {
    if declare -f log_error >/dev/null 2>&1; then
        log_error "$@"
    else
        echo "[ERROR] $*" >&2
    fi
}

acfs_child_primary_bin_dir() {
    local primary_bin_dir="${ACFS_BIN_DIR:-}"
    local fallback_home="${HOME:-}"

    if [[ -z "$primary_bin_dir" ]]; then
        if [[ -z "$fallback_home" ]] || [[ "$fallback_home" == "/" ]] || [[ "$fallback_home" != /* ]]; then
            acfs_child_log_error "ACFS_BIN_DIR is unset and HOME is not a usable absolute path"
            return 1
        fi
        primary_bin_dir="$fallback_home/.local/bin"
    fi

    if [[ -z "$primary_bin_dir" ]] || [[ "$primary_bin_dir" == "/" ]] || [[ "$primary_bin_dir" != /* ]]; then
        acfs_child_log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${primary_bin_dir:-<empty>})"
        return 1
    fi

    printf '%s\n' "$primary_bin_dir"
}

acfs_child_primary_bin_requires_root() {
    local primary_bin_dir="$1"
    local target_home="${TARGET_HOME:-${HOME:-}}"

    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != "/" ]] || return 0
    case "$primary_bin_dir" in
        "$target_home"|"$target_home"/*) return 1 ;;
        *) return 0 ;;
    esac
}

acfs_child_run_root_bin_command() {
    if [[ -z "${1:-}" || "${1:-}" != /* ]]; then
        acfs_child_log_error "Root primary bin command must be an absolute trusted path (got: ${1:-<empty>})"
        return 1
    fi

    if [[ $EUID -eq 0 ]]; then
        "$@"
        return $?
    fi

    local sudo_bin=""
    sudo_bin="$(acfs_generated_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        "$sudo_bin" -n "$@"
        return $?
    fi

    acfs_child_log_error "Primary bin dir requires root, but sudo is unavailable: ${ACFS_BIN_DIR:-<unset>}"
    return 1
}

acfs_child_primary_bin_tool_path() {
    local name="${1:-}"
    local tool_path=""

    tool_path="$(acfs_generated_system_binary_path "$name" 2>/dev/null || true)"
    if [[ -z "$tool_path" ]]; then
        acfs_child_log_error "Unable to locate trusted $name for primary bin operation"
        return 1
    fi

    printf '%s\n' "$tool_path"
}

acfs_child_ensure_primary_bin_dir() {
    local primary_bin_dir="$1"
    local mkdir_bin=""

    mkdir_bin="$(acfs_child_primary_bin_tool_path mkdir)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$mkdir_bin" -p "$primary_bin_dir"
        return $?
    fi

    "$mkdir_bin" -p "$primary_bin_dir"
}

acfs_link_primary_bin_command() {
    local source_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local ln_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    ln_bin="$(acfs_child_primary_bin_tool_path ln)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$ln_bin" -sf "$source_path" "$dest_path"
        return $?
    fi

    "$ln_bin" -sf "$source_path" "$dest_path"
}

acfs_install_executable_into_primary_bin() {
    local src_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local install_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    install_bin="$(acfs_child_primary_bin_tool_path install)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$install_bin" -m 0755 "$src_path" "$dest_path"
        return $?
    fi

    "$install_bin" -m 0755 "$src_path" "$dest_path"
}

# The native installer's `claude install` publishes the launcher at
# ~/.local/bin/claude (-> ~/.local/share/claude/versions/<ver>); prefer it.
claude_candidate=""
for candidate in "$HOME/.local/bin/claude" "$HOME/.claude/bin/claude" "$HOME/.claude/local/bin/claude" "$HOME/.bun/bin/claude"; do
  if [[ -x "$candidate" ]]; then
    claude_candidate="$candidate"
    break
  fi
done
if [[ -z "$claude_candidate" ]] && [[ -d "$HOME/.claude" ]]; then
  claude_candidate="$(find "$HOME/.claude" -maxdepth 4 -type f -name claude -perm -111 -print -quit 2>/dev/null || true)"
fi
if [[ -z "$claude_candidate" ]] || [[ ! -x "$claude_candidate" ]]; then
  echo "Claude Code: installed but no runnable claude binary found" >&2
  exit 1
fi
# Already in the configured bin dir: linking it there would make
# `ln -sf` replace the launcher with a symlink to itself.
if [[ ! "${claude_candidate%/*}" -ef "${ACFS_BIN_DIR:-$HOME/.local/bin}" ]]; then
  acfs_link_primary_bin_command "$claude_candidate" "claude"
fi
INSTALL_AGENTS_CLAUDE
        then
            log_error "agents.claude: install command failed: for candidate in \"\$HOME/.local/bin/claude\" \"\$HOME/.claude/bin/claude\" \"\$HOME/.claude/local/bin/claude\" \"\$HOME/.bun/bin/claude\"; do"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: \"\$target_bin/claude\" --version || \"\$target_bin/claude\" --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_AGENTS_CLAUDE'
target_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
"$target_bin/claude" --version || "$target_bin/claude" --help
INSTALL_AGENTS_CLAUDE
        then
            log_error "agents.claude: verify failed: \"\$target_bin/claude\" --version || \"\$target_bin/claude\" --help"
            return 1
        fi
    fi

    log_success "agents.claude installed"
}

# OpenAI Codex CLI
acfs_generated_install_agents_codex() {
    local module_id="agents.codex"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping agents.codex (not selected)"
        return 0
    fi
    log_step "Installing agents.codex"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: if ! ~/.bun/bin/bun install -g --trust @openai/codex@latest; then (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_CODEX'
if ! ~/.bun/bin/bun install -g --trust @openai/codex@latest; then
  echo "WARN: Codex CLI latest tag install failed; retrying @openai/codex" >&2
  ~/.bun/bin/bun install -g --trust @openai/codex
fi
INSTALL_AGENTS_CODEX
        then
            log_error "agents.codex: install command failed: if ! ~/.bun/bin/bun install -g --trust @openai/codex@latest; then"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: echo \"Codex CLI: unable to resolve Bun's global bin directory\" >&2 (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_CODEX'
# Generated helper functions used by this child shell.
acfs_generated_system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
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

# Primary-bin helper functions used by this child shell.
acfs_child_log_error() {
    if declare -f log_error >/dev/null 2>&1; then
        log_error "$@"
    else
        echo "[ERROR] $*" >&2
    fi
}

acfs_child_primary_bin_dir() {
    local primary_bin_dir="${ACFS_BIN_DIR:-}"
    local fallback_home="${HOME:-}"

    if [[ -z "$primary_bin_dir" ]]; then
        if [[ -z "$fallback_home" ]] || [[ "$fallback_home" == "/" ]] || [[ "$fallback_home" != /* ]]; then
            acfs_child_log_error "ACFS_BIN_DIR is unset and HOME is not a usable absolute path"
            return 1
        fi
        primary_bin_dir="$fallback_home/.local/bin"
    fi

    if [[ -z "$primary_bin_dir" ]] || [[ "$primary_bin_dir" == "/" ]] || [[ "$primary_bin_dir" != /* ]]; then
        acfs_child_log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${primary_bin_dir:-<empty>})"
        return 1
    fi

    printf '%s\n' "$primary_bin_dir"
}

acfs_child_primary_bin_requires_root() {
    local primary_bin_dir="$1"
    local target_home="${TARGET_HOME:-${HOME:-}}"

    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != "/" ]] || return 0
    case "$primary_bin_dir" in
        "$target_home"|"$target_home"/*) return 1 ;;
        *) return 0 ;;
    esac
}

acfs_child_run_root_bin_command() {
    if [[ -z "${1:-}" || "${1:-}" != /* ]]; then
        acfs_child_log_error "Root primary bin command must be an absolute trusted path (got: ${1:-<empty>})"
        return 1
    fi

    if [[ $EUID -eq 0 ]]; then
        "$@"
        return $?
    fi

    local sudo_bin=""
    sudo_bin="$(acfs_generated_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        "$sudo_bin" -n "$@"
        return $?
    fi

    acfs_child_log_error "Primary bin dir requires root, but sudo is unavailable: ${ACFS_BIN_DIR:-<unset>}"
    return 1
}

acfs_child_primary_bin_tool_path() {
    local name="${1:-}"
    local tool_path=""

    tool_path="$(acfs_generated_system_binary_path "$name" 2>/dev/null || true)"
    if [[ -z "$tool_path" ]]; then
        acfs_child_log_error "Unable to locate trusted $name for primary bin operation"
        return 1
    fi

    printf '%s\n' "$tool_path"
}

acfs_child_ensure_primary_bin_dir() {
    local primary_bin_dir="$1"
    local mkdir_bin=""

    mkdir_bin="$(acfs_child_primary_bin_tool_path mkdir)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$mkdir_bin" -p "$primary_bin_dir"
        return $?
    fi

    "$mkdir_bin" -p "$primary_bin_dir"
}

acfs_link_primary_bin_command() {
    local source_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local ln_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    ln_bin="$(acfs_child_primary_bin_tool_path ln)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$ln_bin" -sf "$source_path" "$dest_path"
        return $?
    fi

    "$ln_bin" -sf "$source_path" "$dest_path"
}

acfs_install_executable_into_primary_bin() {
    local src_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local install_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    install_bin="$(acfs_child_primary_bin_tool_path install)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$install_bin" -m 0755 "$src_path" "$dest_path"
        return $?
    fi

    "$install_bin" -m 0755 "$src_path" "$dest_path"
}

bun_bin="$HOME/.bun/bin/bun"
global_bin="$("$bun_bin" pm bin -g)" || {
  echo "Codex CLI: unable to resolve Bun's global bin directory" >&2
  exit 1
}
if [[ "$global_bin" != /* || "$global_bin" == *$'\n'* || "$global_bin" == *$'\r'* \
      || ! -d "$global_bin" || "$global_bin" -ef / ]]; then
  echo "Codex CLI: Bun returned an invalid global bin directory" >&2
  exit 1
fi
if [[ "${ACFS_BIN_DIR:-$HOME/.local/bin}" -ef "$global_bin" ]]; then
  echo "Codex CLI: choose an ACFS bin directory outside Bun's global bin to avoid replacing the package" >&2
  exit 1
fi
package_path="$global_bin/codex"
if [[ ! -f "$package_path" ]]; then
  echo "Codex CLI: Bun reported success but the package command is missing: $package_path" >&2
  exit 1
fi
wrapper_tmp="$(mktemp "${TMPDIR:-/tmp}/acfs-codex-wrapper.XXXXXX")"
trap 'rm -f "$wrapper_tmp"' EXIT
printf '#!/bin/bash\nexec %q %q "$@"\n' "$bun_bin" "$package_path" > "$wrapper_tmp"
chmod 0755 "$wrapper_tmp"
"$wrapper_tmp" --version >/dev/null
acfs_install_executable_into_primary_bin "$wrapper_tmp" "codex"
INSTALL_AGENTS_CODEX
        then
            log_error "agents.codex: install command failed: echo \"Codex CLI: unable to resolve Bun's global bin directory\" >&2"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: \"\$target_bin/codex\" --version || \"\$target_bin/codex\" --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_AGENTS_CODEX'
target_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
"$target_bin/codex" --version || "$target_bin/codex" --help
INSTALL_AGENTS_CODEX
        then
            log_error "agents.codex: verify failed: \"\$target_bin/codex\" --version || \"\$target_bin/codex\" --help"
            return 1
        fi
    fi

    log_success "agents.codex installed"
}

# Legacy Google Gemini CLI (retired; not installed by default)
acfs_generated_install_agents_gemini() {
    local module_id="agents.gemini"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping agents.gemini (not selected)"
        return 0
    fi
    log_step "Installing agents.gemini"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: ~/.bun/bin/bun install -g --trust @google/gemini-cli@latest (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_GEMINI'
~/.bun/bin/bun install -g --trust @google/gemini-cli@latest
INSTALL_AGENTS_GEMINI
        then
            log_warn "agents.gemini: install command failed: ~/.bun/bin/bun install -g --trust @google/gemini-cli@latest"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.gemini"; then
              log_error "agents.gemini: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.gemini" "install command failed: ~/.bun/bin/bun install -g --trust @google/gemini-cli@latest"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.gemini"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: trap 'rm -f \"\$wrapper_tmp\"' EXIT (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_GEMINI'
# Generated helper functions used by this child shell.
acfs_generated_system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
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

# Primary-bin helper functions used by this child shell.
acfs_child_log_error() {
    if declare -f log_error >/dev/null 2>&1; then
        log_error "$@"
    else
        echo "[ERROR] $*" >&2
    fi
}

acfs_child_primary_bin_dir() {
    local primary_bin_dir="${ACFS_BIN_DIR:-}"
    local fallback_home="${HOME:-}"

    if [[ -z "$primary_bin_dir" ]]; then
        if [[ -z "$fallback_home" ]] || [[ "$fallback_home" == "/" ]] || [[ "$fallback_home" != /* ]]; then
            acfs_child_log_error "ACFS_BIN_DIR is unset and HOME is not a usable absolute path"
            return 1
        fi
        primary_bin_dir="$fallback_home/.local/bin"
    fi

    if [[ -z "$primary_bin_dir" ]] || [[ "$primary_bin_dir" == "/" ]] || [[ "$primary_bin_dir" != /* ]]; then
        acfs_child_log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${primary_bin_dir:-<empty>})"
        return 1
    fi

    printf '%s\n' "$primary_bin_dir"
}

acfs_child_primary_bin_requires_root() {
    local primary_bin_dir="$1"
    local target_home="${TARGET_HOME:-${HOME:-}}"

    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != "/" ]] || return 0
    case "$primary_bin_dir" in
        "$target_home"|"$target_home"/*) return 1 ;;
        *) return 0 ;;
    esac
}

acfs_child_run_root_bin_command() {
    if [[ -z "${1:-}" || "${1:-}" != /* ]]; then
        acfs_child_log_error "Root primary bin command must be an absolute trusted path (got: ${1:-<empty>})"
        return 1
    fi

    if [[ $EUID -eq 0 ]]; then
        "$@"
        return $?
    fi

    local sudo_bin=""
    sudo_bin="$(acfs_generated_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        "$sudo_bin" -n "$@"
        return $?
    fi

    acfs_child_log_error "Primary bin dir requires root, but sudo is unavailable: ${ACFS_BIN_DIR:-<unset>}"
    return 1
}

acfs_child_primary_bin_tool_path() {
    local name="${1:-}"
    local tool_path=""

    tool_path="$(acfs_generated_system_binary_path "$name" 2>/dev/null || true)"
    if [[ -z "$tool_path" ]]; then
        acfs_child_log_error "Unable to locate trusted $name for primary bin operation"
        return 1
    fi

    printf '%s\n' "$tool_path"
}

acfs_child_ensure_primary_bin_dir() {
    local primary_bin_dir="$1"
    local mkdir_bin=""

    mkdir_bin="$(acfs_child_primary_bin_tool_path mkdir)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$mkdir_bin" -p "$primary_bin_dir"
        return $?
    fi

    "$mkdir_bin" -p "$primary_bin_dir"
}

acfs_link_primary_bin_command() {
    local source_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local ln_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    ln_bin="$(acfs_child_primary_bin_tool_path ln)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$ln_bin" -sf "$source_path" "$dest_path"
        return $?
    fi

    "$ln_bin" -sf "$source_path" "$dest_path"
}

acfs_install_executable_into_primary_bin() {
    local src_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local install_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    install_bin="$(acfs_child_primary_bin_tool_path install)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$install_bin" -m 0755 "$src_path" "$dest_path"
        return $?
    fi

    "$install_bin" -m 0755 "$src_path" "$dest_path"
}

wrapper_tmp="$(mktemp "${TMPDIR:-/tmp}/acfs-gemini-wrapper.XXXXXX")"
trap 'rm -f "$wrapper_tmp"' EXIT
cat > "$wrapper_tmp" << 'WRAPPER'
#!/bin/bash
exec "$HOME/.bun/bin/bun" "$HOME/.bun/bin/gemini" "$@"
WRAPPER
chmod 0755 "$wrapper_tmp"
acfs_install_executable_into_primary_bin "$wrapper_tmp" "gemini"
INSTALL_AGENTS_GEMINI
        then
            log_warn "agents.gemini: install command failed: trap 'rm -f \"\$wrapper_tmp\"' EXIT"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.gemini"; then
              log_error "agents.gemini: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.gemini" "install command failed: trap 'rm -f \"\$wrapper_tmp\"' EXIT"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.gemini"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: if [[ ! -f \"\$security_lib\" ]]; then (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_GEMINI'
security_lib="${ACFS_LIB_DIR:-$HOME/.acfs/scripts/lib}/security.sh"
if [[ ! -f "$security_lib" ]]; then
  echo "agents.gemini: security library not found at $security_lib; skipping Gemini patch" >&2
  exit 0
fi
if [[ -n "${ACFS_CHECKSUMS_YAML:-}" ]]; then
  export CHECKSUMS_FILE="$ACFS_CHECKSUMS_YAML"
fi
# shellcheck disable=SC1090,SC1091
source "$security_lib"
if ! load_checksums; then
  echo "agents.gemini: checksum metadata unavailable; skipping Gemini patch" >&2
  exit 0
fi
find_nvm_node() {
  local node_path=""
  while IFS= read -r node_path; do
    if [[ -x "$node_path" ]]; then
      printf '%s\n' "$node_path"
      return 0
    fi
  # Newest final release first, prereleases (v27.0.0-alpha.1) last.
  done < <(compgen -G "$HOME/.nvm/versions/node/*/bin/node" | sort -Vr \
    | awk '/\/v[0-9.]+\/bin\/node$/ {print; next} {rest = rest $0 "\n"} END {printf "%s", rest}')
  return 1
}
if ! nvm_node="$(find_nvm_node)"; then
  nvm_url="${KNOWN_INSTALLERS[nvm]:-}"
  nvm_sha256="$(get_checksum nvm)"
  if [[ -z "$nvm_url" || -z "$nvm_sha256" ]]; then
    echo "agents.gemini: missing verified installer metadata for nvm; skipping Gemini patch" >&2
    exit 0
  fi
  if ! fetch_and_run_with_runner bash "$nvm_url" "$nvm_sha256" "nvm"; then
    echo "agents.gemini: nvm installer verification failed; skipping Gemini patch" >&2
    exit 0
  fi
  export NVM_DIR="$HOME/.nvm"
  if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
    echo "agents.gemini: nvm.sh not found at $NVM_DIR/nvm.sh; skipping Gemini patch" >&2
    exit 0
  fi
  . "$NVM_DIR/nvm.sh"
  # "nvm install node" can pick a prerelease; take the newest final release.
  node_version="$(set +u; nvm ls-remote --no-colors | sed -nE 's/^(->)? *(v[0-9]+[.][0-9]+[.][0-9]+)( .*)?$/\2/p' | tail -n 1)" || node_version=""
  if [[ -z "$node_version" ]] || ! nvm install "$node_version" || ! nvm alias default node; then
    echo "agents.gemini: failed to install Node.js via nvm; skipping Gemini patch" >&2
    exit 0
  fi
fi
if ! nvm_node="$(find_nvm_node)"; then
  echo "agents.gemini: nvm Node.js binary not found after install; skipping Gemini patch" >&2
  exit 0
fi
nvm_node_bin="${nvm_node%/node}"
if [[ -z "$nvm_node_bin" ]]; then
  echo "agents.gemini: nvm Node.js bin not found after install; skipping Gemini patch" >&2
  exit 0
fi
export PATH="$nvm_node_bin:$PATH"
patch_url="${KNOWN_INSTALLERS[gemini_patch]:-}"
patch_sha256="$(get_checksum gemini_patch)"
if [[ -z "$patch_url" || -z "$patch_sha256" ]]; then
  echo "agents.gemini: missing verified installer metadata for gemini_patch; skipping Gemini patch" >&2
  exit 0
fi
if ! fetch_and_run_with_runner bash "$patch_url" "$patch_sha256" "gemini_patch"; then
  echo "agents.gemini: Gemini patch verification failed; skipping patch" >&2
  exit 0
fi
INSTALL_AGENTS_GEMINI
        then
            log_warn "agents.gemini: install command failed: if [[ ! -f \"\$security_lib\" ]]; then"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.gemini"; then
              log_error "agents.gemini: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.gemini" "install command failed: if [[ ! -f \"\$security_lib\" ]]; then"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.gemini"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: \"\$target_bin/gemini\" --version || \"\$target_bin/gemini\" --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_AGENTS_GEMINI'
target_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
"$target_bin/gemini" --version || "$target_bin/gemini" --help
INSTALL_AGENTS_GEMINI
        then
            log_warn "agents.gemini: verify failed: \"\$target_bin/gemini\" --version || \"\$target_bin/gemini\" --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.gemini"; then
              log_error "agents.gemini: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.gemini" "verify failed: \"\$target_bin/gemini\" --version || \"\$target_bin/gemini\" --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.gemini"
            fi
            return 0
        fi
    fi

    log_success "agents.gemini installed"
}

# Antigravity CLI (agy) — Google, successor to the retired Gemini CLI
acfs_generated_install_agents_antigravity() {
    local module_id="agents.antigravity"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping agents.antigravity (not selected)"
        return 0
    fi
    log_step "Installing agents.antigravity"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: agents.antigravity"
    else
        if ! {
            # Try security-verified install (no unverified fallback; fail closed)
            local install_success=false
            local verified_installer_file=""
            local verified_installer_chmod_bin=""

                # Cleared per attempt so a stale reason from an earlier module can
                # never be misattributed to this one.
                ACFS_LAST_MODULE_FAILURE_REASON=""
            if acfs_security_init; then
                local known_installers_decl=""
                # Check if KNOWN_INSTALLERS is available as an associative array (declare -A)
                known_installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null || true)"
                if [[ "$known_installers_decl" == declare\ -A* ]]; then
                    local tool="antigravity"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "agents.antigravity: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "agents.antigravity: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "agents.antigravity: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "agents.antigravity: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "agents.antigravity: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--dir' "${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}" < /dev/null; then
                            install_success=true
                        else
                            log_error "agents.antigravity: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "agents.antigravity: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "agents.antigravity: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "agents.antigravity: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "agents.antigravity: acfs_security_init failed - check security.sh and checksums.yaml"
                ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
            fi
            if [[ -n "$verified_installer_file" ]]; then
                _acfs_remove_temp_files "$verified_installer_file"
                verified_installer_file=""
            fi

            # Verified install is required - no fallback
            if [[ "$install_success" = "true" ]]; then
                true
            else
                log_error "Verified install failed for agents.antigravity"
                false
            fi
        }; then
            log_error "agents.antigravity: verified installer failed"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: install agy-locked launchers and prime settings (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_ANTIGRAVITY'
# acfs-summary: install agy-locked launchers and prime settings
target_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
source_file=""
for candidate in \
  "${ACFS_LIB_DIR:-$HOME/.acfs/scripts/lib}/agy_locked.py" \
  "$HOME/.acfs/scripts/lib/agy_locked.py"; do
  if [[ -f "$candidate" ]]; then
    source_file="$candidate"
    break
  fi
done

if [[ -z "$source_file" ]]; then
  echo "agents.antigravity: agy locked launcher asset not found" >&2
  exit 1
fi

/usr/bin/mkdir -p "$target_bin"
if [[ -L "$target_bin/agy-real" ]] || { [[ -e "$target_bin/agy-real" ]] && [[ ! -f "$target_bin/agy-real" ]]; }; then
  echo "agents.antigravity: refusing unsafe real binary path: $target_bin/agy-real" >&2
  exit 1
fi
if [[ -L "$target_bin/agy" ]] || { [[ -e "$target_bin/agy" ]] && [[ ! -f "$target_bin/agy" ]]; }; then
  echo "agents.antigravity: refusing unsafe launcher path: $target_bin/agy" >&2
  exit 1
fi
if [[ -f "$target_bin/agy" ]]; then
  if /usr/bin/grep -aFq 'Launch Antigravity CLI with ACFS pinned defaults' "$target_bin/agy"; then
    agy_marker_rc=0
  else
    agy_marker_rc=$?
  fi
  case "$agy_marker_rc" in
    0) ;;
    1) /usr/bin/mv -f "$target_bin/agy" "$target_bin/agy-real" ;;
    *)
      echo "agents.antigravity: unable to inspect existing launcher path: $target_bin/agy" >&2
      exit 1
      ;;
  esac
fi
if [[ ! -x "$target_bin/agy-real" ]]; then
  echo "agents.antigravity: real binary is missing or not executable: $target_bin/agy-real" >&2
  exit 1
fi
if /usr/bin/grep -aFq 'Launch Antigravity CLI with ACFS pinned defaults' "$target_bin/agy-real"; then
  echo "agents.antigravity: real path contains an ACFS launcher: $target_bin/agy-real" >&2
  exit 1
else
  agy_marker_rc=$?
  if [[ "$agy_marker_rc" -ne 1 ]]; then
    echo "agents.antigravity: unable to inspect real binary: $target_bin/agy-real" >&2
    exit 1
  fi
fi
/usr/bin/install -m 0755 "$source_file" "$target_bin/agy-locked"
/usr/bin/install -m 0755 "$source_file" "$target_bin/agy"
/usr/bin/install -m 0755 "$source_file" "$target_bin/gmi"

if ! "$target_bin/agy-locked" --acfs-prime-settings; then
  echo "agents.antigravity: failed to prime locked settings and dcg hook" >&2
  exit 1
fi
echo "agents.antigravity: agy locked settings and dcg hook primed" >&2
INSTALL_AGENTS_ANTIGRAVITY
        then
            log_error "agents.antigravity: install command failed: install agy-locked launchers and prime settings"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: verify agy-locked launchers and effective settings (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_AGENTS_ANTIGRAVITY'
# acfs-summary: verify agy-locked launchers and effective settings
target_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
test -x "$target_bin/agy"
test -x "$target_bin/agy-locked"
test -x "$target_bin/agy-real"
test -x "$target_bin/gmi"
/usr/bin/python3 - "$target_bin/agy-locked" <<'PY'
import ast
import json
import os
import pathlib
import subprocess
import sys

settings_path = pathlib.Path.home() / ".gemini" / "antigravity-cli" / "settings.json"
hooks_path = pathlib.Path.home() / ".gemini" / "config" / "hooks.json"
hook_path = pathlib.Path.home() / ".gemini" / "config" / "hooks" / "dcg-antigravity-hook.py"
try:
    # Older launchers pass unknown flags to the actual agent. Confirm
    # the read-only query exists without executing an old wrapper.
    launcher = ast.parse(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
    if not any(
        isinstance(statement, ast.Assign)
        and any(isinstance(target, ast.Name) and target.id == "PRINT_MODEL_CONFIG_FLAG"
                for target in statement.targets)
        and isinstance(statement.value, ast.Constant)
        and statement.value.value == "--acfs-print-config"
        for statement in launcher.body
    ):
        raise ValueError("installed launcher lacks the read-only model query; run acfs update --agents-only")
    effective = json.loads(subprocess.run(
        [sys.argv[1], "--acfs-print-config"], check=True, timeout=5,
        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
        stderr=subprocess.PIPE, text=True,
    ).stdout)
    if not isinstance(effective, dict) or any(
        not isinstance(effective.get(key), str) or not effective[key]
        for key in ("model", "effort")
    ):
        raise ValueError("launcher returned an invalid model policy")
    settings = json.loads(settings_path.read_text(encoding="utf-8"))
    hooks = json.loads(hooks_path.read_text(encoding="utf-8"))
except Exception as exc:
    print(f"invalid Antigravity model policy or settings/hooks: {exc}", file=sys.stderr)
    raise SystemExit(1)

expected = {
    "model": effective["model"],
    "effort": effective["effort"],
    "toolPermission": "always-proceed",
    "artifactReviewPolicy": "always-proceed",
    "enableTelemetry": False,
    "enableTerminalSandbox": False,
    "allowNonWorkspaceAccess": True,
    "notifications": False,
    "showTips": False,
    "showFeedbackSurvey": False,
    "useG1Credits": False,
    "verbosity": "high",
    "runningLightSpeed": "medium",
    "colorScheme": "terminal",
    "editor": "auto",
    "altScreenMode": "never",
}
if os.environ.get("MODE") == "safe":
    expected.update({
        "agentMode": "",
        "toolPermission": "request-review",
        "artifactReviewPolicy": "asks-for-review",
        "enableTerminalSandbox": True,
        "allowNonWorkspaceAccess": False,
    })
for key, value in expected.items():
    if settings.get(key) != value:
        print(f"Antigravity setting {key} is {settings.get(key)!r}, expected {value!r}", file=sys.stderr)
        raise SystemExit(1)
if not hook_path.is_file():
    print(f"Antigravity dcg hook is missing: {hook_path}", file=sys.stderr)
    raise SystemExit(1)
dcg_group = hooks.get("dcg")
pre_tool_use = dcg_group.get("PreToolUse", []) if isinstance(dcg_group, dict) else []
if not isinstance(pre_tool_use, list):
    pre_tool_use = []
hook_registered = any(
    isinstance(entry, dict)
    and entry.get("matcher") == "run_command"
    and any(
        isinstance(hook, dict)
        and hook.get("type") == "command"
        and hook.get("command") == str(hook_path)
        and hook.get("timeout") == 6
        for hook in entry.get("hooks", [])
    )
    for entry in pre_tool_use
)
if not isinstance(dcg_group, dict) or dcg_group.get("enabled") is not True or not hook_registered:
    print(f"Antigravity dcg hook is not enabled and registered in {hooks_path}", file=sys.stderr)
    raise SystemExit(1)
PY
INSTALL_AGENTS_ANTIGRAVITY
        then
            log_error "agents.antigravity: verify failed: verify agy-locked launchers and effective settings"
            return 1
        fi
    fi

    log_success "agents.antigravity installed"
}

# OpenCode (multi-provider agent harness)
acfs_generated_install_agents_opencode() {
    local module_id="agents.opencode"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping agents.opencode (not selected)"
        return 0
    fi
    log_step "Installing agents.opencode"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: agents.opencode"
    else
        if ! {
            # Try security-verified install (no unverified fallback; fail closed)
            local install_success=false
            local verified_installer_file=""
            local verified_installer_chmod_bin=""

                # Cleared per attempt so a stale reason from an earlier module can
                # never be misattributed to this one.
                ACFS_LAST_MODULE_FAILURE_REASON=""
            if acfs_security_init; then
                local known_installers_decl=""
                # Check if KNOWN_INSTALLERS is available as an associative array (declare -A)
                known_installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null || true)"
                if [[ "$known_installers_decl" == declare\ -A* ]]; then
                    local tool="opencode"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "agents.opencode: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "agents.opencode: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "agents.opencode: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "agents.opencode: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "agents.opencode: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "agents.opencode: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "agents.opencode: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "agents.opencode: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "agents.opencode: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "agents.opencode: acfs_security_init failed - check security.sh and checksums.yaml"
                ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
            fi
            if [[ -n "$verified_installer_file" ]]; then
                _acfs_remove_temp_files "$verified_installer_file"
                verified_installer_file=""
            fi

            # Verified install is required - no fallback
            if [[ "$install_success" = "true" ]]; then
                true
            else
                log_error "Verified install failed for agents.opencode"
                false
            fi
        }; then
            log_warn "agents.opencode: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.opencode"; then
              log_error "agents.opencode: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.opencode" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.opencode"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: if [[ ! -x \"\$opencode_bin\" ]]; then (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_OPENCODE'
# Generated helper functions used by this child shell.
acfs_generated_system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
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

# Primary-bin helper functions used by this child shell.
acfs_child_log_error() {
    if declare -f log_error >/dev/null 2>&1; then
        log_error "$@"
    else
        echo "[ERROR] $*" >&2
    fi
}

acfs_child_primary_bin_dir() {
    local primary_bin_dir="${ACFS_BIN_DIR:-}"
    local fallback_home="${HOME:-}"

    if [[ -z "$primary_bin_dir" ]]; then
        if [[ -z "$fallback_home" ]] || [[ "$fallback_home" == "/" ]] || [[ "$fallback_home" != /* ]]; then
            acfs_child_log_error "ACFS_BIN_DIR is unset and HOME is not a usable absolute path"
            return 1
        fi
        primary_bin_dir="$fallback_home/.local/bin"
    fi

    if [[ -z "$primary_bin_dir" ]] || [[ "$primary_bin_dir" == "/" ]] || [[ "$primary_bin_dir" != /* ]]; then
        acfs_child_log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${primary_bin_dir:-<empty>})"
        return 1
    fi

    printf '%s\n' "$primary_bin_dir"
}

acfs_child_primary_bin_requires_root() {
    local primary_bin_dir="$1"
    local target_home="${TARGET_HOME:-${HOME:-}}"

    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != "/" ]] || return 0
    case "$primary_bin_dir" in
        "$target_home"|"$target_home"/*) return 1 ;;
        *) return 0 ;;
    esac
}

acfs_child_run_root_bin_command() {
    if [[ -z "${1:-}" || "${1:-}" != /* ]]; then
        acfs_child_log_error "Root primary bin command must be an absolute trusted path (got: ${1:-<empty>})"
        return 1
    fi

    if [[ $EUID -eq 0 ]]; then
        "$@"
        return $?
    fi

    local sudo_bin=""
    sudo_bin="$(acfs_generated_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        "$sudo_bin" -n "$@"
        return $?
    fi

    acfs_child_log_error "Primary bin dir requires root, but sudo is unavailable: ${ACFS_BIN_DIR:-<unset>}"
    return 1
}

acfs_child_primary_bin_tool_path() {
    local name="${1:-}"
    local tool_path=""

    tool_path="$(acfs_generated_system_binary_path "$name" 2>/dev/null || true)"
    if [[ -z "$tool_path" ]]; then
        acfs_child_log_error "Unable to locate trusted $name for primary bin operation"
        return 1
    fi

    printf '%s\n' "$tool_path"
}

acfs_child_ensure_primary_bin_dir() {
    local primary_bin_dir="$1"
    local mkdir_bin=""

    mkdir_bin="$(acfs_child_primary_bin_tool_path mkdir)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$mkdir_bin" -p "$primary_bin_dir"
        return $?
    fi

    "$mkdir_bin" -p "$primary_bin_dir"
}

acfs_link_primary_bin_command() {
    local source_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local ln_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    ln_bin="$(acfs_child_primary_bin_tool_path ln)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$ln_bin" -sf "$source_path" "$dest_path"
        return $?
    fi

    "$ln_bin" -sf "$source_path" "$dest_path"
}

acfs_install_executable_into_primary_bin() {
    local src_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local install_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    install_bin="$(acfs_child_primary_bin_tool_path install)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$install_bin" -m 0755 "$src_path" "$dest_path"
        return $?
    fi

    "$install_bin" -m 0755 "$src_path" "$dest_path"
}

opencode_bin="$HOME/.opencode/bin/opencode"
if [[ ! -x "$opencode_bin" ]]; then
  echo "OpenCode: installer finished but $opencode_bin is not an executable" >&2
  exit 1
fi
acfs_link_primary_bin_command "$opencode_bin" "opencode"
INSTALL_AGENTS_OPENCODE
        then
            log_warn "agents.opencode: install command failed: if [[ ! -x \"\$opencode_bin\" ]]; then"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.opencode"; then
              log_error "agents.opencode: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.opencode" "install command failed: if [[ ! -x \"\$opencode_bin\" ]]; then"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.opencode"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: opencode --version || opencode --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_AGENTS_OPENCODE'
opencode --version || opencode --help
INSTALL_AGENTS_OPENCODE
        then
            log_warn "agents.opencode: verify failed: opencode --version || opencode --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.opencode"; then
              log_error "agents.opencode: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.opencode" "verify failed: opencode --version || opencode --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.opencode"
            fi
            return 0
        fi
    fi

    log_success "agents.opencode installed"
}

# oh-my-pi (omp) — community fork of the Pi coding agent
acfs_generated_install_agents_omp() {
    local module_id="agents.omp"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping agents.omp (not selected)"
        return 0
    fi
    log_step "Installing agents.omp"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: agents.omp"
    else
        if ! {
            # Try security-verified install (no unverified fallback; fail closed)
            local install_success=false
            local verified_installer_file=""
            local verified_installer_chmod_bin=""

                # Cleared per attempt so a stale reason from an earlier module can
                # never be misattributed to this one.
                ACFS_LAST_MODULE_FAILURE_REASON=""
            if acfs_security_init; then
                local known_installers_decl=""
                # Check if KNOWN_INSTALLERS is available as an associative array (declare -A)
                known_installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null || true)"
                if [[ "$known_installers_decl" == declare\ -A* ]]; then
                    local tool="omp"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "agents.omp: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "agents.omp: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "agents.omp: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "agents.omp: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "agents.omp: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'sh' "$verified_installer_file" '--binary' < /dev/null; then
                            install_success=true
                        else
                            log_error "agents.omp: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "agents.omp: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "agents.omp: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "agents.omp: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "agents.omp: acfs_security_init failed - check security.sh and checksums.yaml"
                ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
            fi
            if [[ -n "$verified_installer_file" ]]; then
                _acfs_remove_temp_files "$verified_installer_file"
                verified_installer_file=""
            fi

            # Verified install is required - no fallback
            if [[ "$install_success" = "true" ]]; then
                true
            else
                log_error "Verified install failed for agents.omp"
                false
            fi
        }; then
            log_warn "agents.omp: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.omp"; then
              log_error "agents.omp: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.omp" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.omp"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: ensure omp is on the ACFS bin dir PATH (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_OMP'
# Generated helper functions used by this child shell.
acfs_generated_system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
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

# Primary-bin helper functions used by this child shell.
acfs_child_log_error() {
    if declare -f log_error >/dev/null 2>&1; then
        log_error "$@"
    else
        echo "[ERROR] $*" >&2
    fi
}

acfs_child_primary_bin_dir() {
    local primary_bin_dir="${ACFS_BIN_DIR:-}"
    local fallback_home="${HOME:-}"

    if [[ -z "$primary_bin_dir" ]]; then
        if [[ -z "$fallback_home" ]] || [[ "$fallback_home" == "/" ]] || [[ "$fallback_home" != /* ]]; then
            acfs_child_log_error "ACFS_BIN_DIR is unset and HOME is not a usable absolute path"
            return 1
        fi
        primary_bin_dir="$fallback_home/.local/bin"
    fi

    if [[ -z "$primary_bin_dir" ]] || [[ "$primary_bin_dir" == "/" ]] || [[ "$primary_bin_dir" != /* ]]; then
        acfs_child_log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${primary_bin_dir:-<empty>})"
        return 1
    fi

    printf '%s\n' "$primary_bin_dir"
}

acfs_child_primary_bin_requires_root() {
    local primary_bin_dir="$1"
    local target_home="${TARGET_HOME:-${HOME:-}}"

    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != "/" ]] || return 0
    case "$primary_bin_dir" in
        "$target_home"|"$target_home"/*) return 1 ;;
        *) return 0 ;;
    esac
}

acfs_child_run_root_bin_command() {
    if [[ -z "${1:-}" || "${1:-}" != /* ]]; then
        acfs_child_log_error "Root primary bin command must be an absolute trusted path (got: ${1:-<empty>})"
        return 1
    fi

    if [[ $EUID -eq 0 ]]; then
        "$@"
        return $?
    fi

    local sudo_bin=""
    sudo_bin="$(acfs_generated_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        "$sudo_bin" -n "$@"
        return $?
    fi

    acfs_child_log_error "Primary bin dir requires root, but sudo is unavailable: ${ACFS_BIN_DIR:-<unset>}"
    return 1
}

acfs_child_primary_bin_tool_path() {
    local name="${1:-}"
    local tool_path=""

    tool_path="$(acfs_generated_system_binary_path "$name" 2>/dev/null || true)"
    if [[ -z "$tool_path" ]]; then
        acfs_child_log_error "Unable to locate trusted $name for primary bin operation"
        return 1
    fi

    printf '%s\n' "$tool_path"
}

acfs_child_ensure_primary_bin_dir() {
    local primary_bin_dir="$1"
    local mkdir_bin=""

    mkdir_bin="$(acfs_child_primary_bin_tool_path mkdir)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$mkdir_bin" -p "$primary_bin_dir"
        return $?
    fi

    "$mkdir_bin" -p "$primary_bin_dir"
}

acfs_link_primary_bin_command() {
    local source_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local ln_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    ln_bin="$(acfs_child_primary_bin_tool_path ln)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$ln_bin" -sf "$source_path" "$dest_path"
        return $?
    fi

    "$ln_bin" -sf "$source_path" "$dest_path"
}

acfs_install_executable_into_primary_bin() {
    local src_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local install_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    install_bin="$(acfs_child_primary_bin_tool_path install)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$install_bin" -m 0755 "$src_path" "$dest_path"
        return $?
    fi

    "$install_bin" -m 0755 "$src_path" "$dest_path"
}

# acfs-summary: ensure omp is on the ACFS bin dir PATH
target_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
omp_bin="$HOME/.local/bin/omp"
if [[ ! -x "$target_bin/omp" && ! -x "$omp_bin" ]]; then
  echo "oh-my-pi: installer finished but no omp executable found in $target_bin or $HOME/.local/bin" >&2
  exit 1
fi
if [[ ! -x "$target_bin/omp" && -x "$omp_bin" ]]; then
  acfs_link_primary_bin_command "$omp_bin" "omp"
fi
INSTALL_AGENTS_OMP
        then
            log_warn "agents.omp: install command failed: ensure omp is on the ACFS bin dir PATH"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.omp"; then
              log_error "agents.omp: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.omp" "install command failed: ensure omp is on the ACFS bin dir PATH"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.omp"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: omp --version || omp --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_AGENTS_OMP'
omp --version || omp --help
INSTALL_AGENTS_OMP
        then
            log_warn "agents.omp: verify failed: omp --version || omp --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.omp"; then
              log_error "agents.omp: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.omp" "verify failed: omp --version || omp --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.omp"
            fi
            return 0
        fi
    fi

    log_success "agents.omp installed"
}

# Grok CLI (xAI coding agent)
acfs_generated_install_agents_grok() {
    local module_id="agents.grok"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping agents.grok (not selected)"
        return 0
    fi
    log_step "Installing agents.grok"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: pre-install check: acfs_grok_check preflight (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_GROK_PRE_INSTALL_CHECK'
# Shared Grok command ownership checks from security.sh.
# The generator embeds this exact block in Grok's child-shell checks. Keep it
# self-contained: the updater runs the same functions as the target user.
# This checks command ownership, not the authenticity of the downloaded binary.
acfs_gnu_timeout_path() {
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
}

acfs_grok_payload_path() {
    local arch=""
    [[ "${HOME:-}" == /* && "$HOME" != / ]] || return 1
    [[ "$(/usr/bin/uname -s)" == Linux ]] || return 1
    arch="$(/usr/bin/uname -m)" || return 1
    case "$arch" in
        x86_64|amd64) arch=x86_64 ;;
        aarch64|arm64) arch=aarch64 ;;
        *) return 1 ;;
    esac
    printf '%s/.grok/downloads/grok-linux-%s\n' "${HOME%/}" "$arch"
}

# Grok's own self-updater keeps each release beside the installer's payload as
# grok-<version>-linux-<arch> and repoints ~/.grok/bin to it. A command bound to
# one of those regular files is still Grok's: it neither conflicts with the
# installer nor stops Grok from being ready. Nothing here executes the file.
acfs_grok_is_self_update_payload() {
    local candidate="${1:-}" payload="" resolved="" dir="" arch=""
    [[ -n "$candidate" ]] || return 1
    payload="$(acfs_grok_payload_path)" || return 1
    arch="${payload##*/grok-linux-}"
    resolved="$(/usr/bin/readlink -e -- "$candidate")" || return 1
    dir="$(/usr/bin/readlink -m -- "${payload%/*}")" || return 1
    [[ "${resolved%/*}" == "$dir" && -f "$resolved" && -x "$resolved" ]] || return 1
    [[ "${resolved##*/}" =~ ^grok-[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9._]+)?-linux-${arch}$ ]]
}

acfs_grok_check() {
    local mode="${1:-ready}" payload="" primary_bin="" record="" record_size="" timeout_bin=""
    local cursor_dir="" candidate="" name="" resolved="" expected=""
    local -a cursor_dirs=() bin_dirs=()
    case "$mode" in preflight|ready) ;; *) return 1 ;; esac
    payload="$(acfs_grok_payload_path)" || {
        printf 'Grok CLI: cannot determine the target Linux payload path.\n' >&2
        return 1
    }
    primary_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
    [[ "$primary_bin" == /* && "$primary_bin" != / ]] || return 1

    # The verified installer uses a clean environment, whereas an existing
    # Cursor session may use either override. Check all relevant records so a
    # discarded environment selector cannot authorize replacing its commands.
    cursor_dirs=("$HOME/.cursor")
    [[ -z "${CURSOR_CONFIG_DIR:-}" ]] || cursor_dirs+=("$CURSOR_CONFIG_DIR")
    [[ -z "${XDG_CONFIG_HOME:-}" ]] || cursor_dirs+=("$XDG_CONFIG_HOME/cursor")
    for cursor_dir in "${cursor_dirs[@]}"; do
        if [[ "$cursor_dir" != /* ]]; then
            printf 'Grok CLI: Cursor configuration path must be absolute before installation.\n' >&2
            return 1
        fi
        record="$cursor_dir/grok-switch.json"
        [[ -e "$record" || -L "$record" ]] || continue
        # A switch record is never permission to take a command name. Only a
        # readable, bounded, explicitly inactive record allows normal binding
        # checks; unknown/new states require owner review too. Do not print its
        # contents or execute a command selected by it.
        if [[ ! -f "$record" || ! -r "$record" || -L "$record" ]]; then
            printf 'Grok CLI: cannot safely read Cursor switch state; existing commands were preserved.\n' >&2
            return 1
        fi
        record_size="$(/usr/bin/stat -c %s -- "$record" 2>/dev/null)" || return 1
        if [[ ! "$record_size" =~ ^[0-9]+$ ]] || (( record_size > 65536 )); then
            printf 'Grok CLI: invalid Cursor switch record; existing commands were preserved.\n' >&2
            return 1
        fi
        timeout_bin="$(acfs_gnu_timeout_path)" || return 1
        if ! "$timeout_bin" --kill-after=1s 2s /usr/bin/jq -e -s '
            length == 1 and (.[0] | type == "object" and .schema == 1 and .state == "inactive")
        ' "$record" >/dev/null 2>&1; then
            printf 'Grok CLI: Cursor switch is active, pending, or unrecognized. Switch back to Grok in Cursor and retry; existing commands were preserved.\n' >&2
            return 1
        fi
    done

    if [[ -L "$payload" || ( -e "$payload" && ! -f "$payload" ) ]]; then
        printf 'Grok CLI: expected payload is not a regular file; refusing command replacement.\n' >&2
        return 1
    fi
    bin_dirs=("$primary_bin" "$HOME/.local/bin" "$HOME/.grok/bin")
    # Both pinned and deployed installers may add links here when their bin
    # directory is absent from PATH. Inspect it only when the target can write
    # there; normal unprivileged users cannot replace these system commands.
    [[ ! -w /usr/local/bin ]] || bin_dirs+=(/usr/local/bin)
    for cursor_dir in "${bin_dirs[@]}"; do
        for name in grok agent; do
            candidate="$cursor_dir/$name"
            [[ -e "$candidate" || -L "$candidate" ]] || continue
            # A broken link to this exact payload is repairable. A dangling
            # link to any other program still owns its name and must survive.
            if [[ "$mode" == preflight && -L "$candidate" && ! -e "$payload" ]]; then
                resolved="$(/usr/bin/readlink -m -- "$candidate")" || return 1
                expected="$(/usr/bin/readlink -m -- "$payload")" || return 1
                [[ "$resolved" != "$expected" ]] || continue
            fi
            if [[ -f "$candidate" && "$candidate" -ef "$payload" ]] \
                || acfs_grok_is_self_update_payload "$candidate"; then
                continue
            fi
            printf 'Grok CLI: command conflict at %s; ACFS will not run or replace it. Switch back to Grok in Cursor or resolve the command ownership first.\n' "$candidate" >&2
            return 1
        done
    done
    [[ "$mode" == ready ]] || return 0
    resolved="$(builtin command -v grok 2>/dev/null)" || resolved=""
    if [[ ! -f "$payload" || ! -x "$payload" || "$resolved" != /* || ! -f "$resolved" ]] \
        || { [[ ! "$resolved" -ef "$payload" ]] && ! acfs_grok_is_self_update_payload "$resolved"; }; then
        printf 'Grok CLI: grok does not resolve to the installed Grok payload; installation is not ready.\n' >&2
        return 1
    fi
    return 0
}

acfs_grok_check preflight
INSTALL_AGENTS_GROK_PRE_INSTALL_CHECK
        then
            log_warn "agents.grok: Grok command ownership is unresolved; existing commands were preserved. Switch back to Grok in Cursor or resolve the command conflict before retrying."
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.grok"; then
              log_error "agents.grok: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.grok" "Grok command ownership is unresolved; existing commands were preserved. Switch back to Grok in Cursor or resolve the command conflict before retrying."
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.grok"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: agents.grok"
    else
        if ! {
            # Try security-verified install (no unverified fallback; fail closed)
            local install_success=false
            local verified_installer_file=""
            local verified_installer_chmod_bin=""

                # Cleared per attempt so a stale reason from an earlier module can
                # never be misattributed to this one.
                ACFS_LAST_MODULE_FAILURE_REASON=""
            if acfs_security_init; then
                local known_installers_decl=""
                # Check if KNOWN_INSTALLERS is available as an associative array (declare -A)
                known_installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null || true)"
                if [[ "$known_installers_decl" == declare\ -A* ]]; then
                    local tool="grok"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "agents.grok: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "agents.grok: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "agents.grok: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "agents.grok: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "agents.grok: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'env' 'GROK_BIN_DIR='"$TARGET_HOME"'/.local/bin' 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "agents.grok: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "agents.grok: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "agents.grok: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "agents.grok: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "agents.grok: acfs_security_init failed - check security.sh and checksums.yaml"
                ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
            fi
            if [[ -n "$verified_installer_file" ]]; then
                _acfs_remove_temp_files "$verified_installer_file"
                verified_installer_file=""
            fi

            # Verified install is required - no fallback
            if [[ "$install_success" = "true" ]]; then
                true
            else
                log_error "Verified install failed for agents.grok"
                false
            fi
        }; then
            log_warn "agents.grok: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.grok"; then
              log_error "agents.grok: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.grok" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.grok"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: bind grok to its installed payload without replacing another command (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_AGENTS_GROK'
# Generated helper functions used by this child shell.
acfs_generated_system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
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

# Primary-bin helper functions used by this child shell.
acfs_child_log_error() {
    if declare -f log_error >/dev/null 2>&1; then
        log_error "$@"
    else
        echo "[ERROR] $*" >&2
    fi
}

acfs_child_primary_bin_dir() {
    local primary_bin_dir="${ACFS_BIN_DIR:-}"
    local fallback_home="${HOME:-}"

    if [[ -z "$primary_bin_dir" ]]; then
        if [[ -z "$fallback_home" ]] || [[ "$fallback_home" == "/" ]] || [[ "$fallback_home" != /* ]]; then
            acfs_child_log_error "ACFS_BIN_DIR is unset and HOME is not a usable absolute path"
            return 1
        fi
        primary_bin_dir="$fallback_home/.local/bin"
    fi

    if [[ -z "$primary_bin_dir" ]] || [[ "$primary_bin_dir" == "/" ]] || [[ "$primary_bin_dir" != /* ]]; then
        acfs_child_log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${primary_bin_dir:-<empty>})"
        return 1
    fi

    printf '%s\n' "$primary_bin_dir"
}

acfs_child_primary_bin_requires_root() {
    local primary_bin_dir="$1"
    local target_home="${TARGET_HOME:-${HOME:-}}"

    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != "/" ]] || return 0
    case "$primary_bin_dir" in
        "$target_home"|"$target_home"/*) return 1 ;;
        *) return 0 ;;
    esac
}

acfs_child_run_root_bin_command() {
    if [[ -z "${1:-}" || "${1:-}" != /* ]]; then
        acfs_child_log_error "Root primary bin command must be an absolute trusted path (got: ${1:-<empty>})"
        return 1
    fi

    if [[ $EUID -eq 0 ]]; then
        "$@"
        return $?
    fi

    local sudo_bin=""
    sudo_bin="$(acfs_generated_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        "$sudo_bin" -n "$@"
        return $?
    fi

    acfs_child_log_error "Primary bin dir requires root, but sudo is unavailable: ${ACFS_BIN_DIR:-<unset>}"
    return 1
}

acfs_child_primary_bin_tool_path() {
    local name="${1:-}"
    local tool_path=""

    tool_path="$(acfs_generated_system_binary_path "$name" 2>/dev/null || true)"
    if [[ -z "$tool_path" ]]; then
        acfs_child_log_error "Unable to locate trusted $name for primary bin operation"
        return 1
    fi

    printf '%s\n' "$tool_path"
}

acfs_child_ensure_primary_bin_dir() {
    local primary_bin_dir="$1"
    local mkdir_bin=""

    mkdir_bin="$(acfs_child_primary_bin_tool_path mkdir)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$mkdir_bin" -p "$primary_bin_dir"
        return $?
    fi

    "$mkdir_bin" -p "$primary_bin_dir"
}

acfs_link_primary_bin_command() {
    local source_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local ln_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    ln_bin="$(acfs_child_primary_bin_tool_path ln)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$ln_bin" -sf "$source_path" "$dest_path"
        return $?
    fi

    "$ln_bin" -sf "$source_path" "$dest_path"
}

acfs_install_executable_into_primary_bin() {
    local src_path="$1"
    local command_name="$2"
    local primary_bin_dir=""
    local dest_path=""
    local install_bin=""

    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1
    dest_path="$primary_bin_dir/$command_name"
    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1
    install_bin="$(acfs_child_primary_bin_tool_path install)" || return 1

    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then
        acfs_child_run_root_bin_command "$install_bin" -m 0755 "$src_path" "$dest_path"
        return $?
    fi

    "$install_bin" -m 0755 "$src_path" "$dest_path"
}

# Shared Grok command ownership checks from security.sh.
# The generator embeds this exact block in Grok's child-shell checks. Keep it
# self-contained: the updater runs the same functions as the target user.
# This checks command ownership, not the authenticity of the downloaded binary.
acfs_gnu_timeout_path() {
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
}

acfs_grok_payload_path() {
    local arch=""
    [[ "${HOME:-}" == /* && "$HOME" != / ]] || return 1
    [[ "$(/usr/bin/uname -s)" == Linux ]] || return 1
    arch="$(/usr/bin/uname -m)" || return 1
    case "$arch" in
        x86_64|amd64) arch=x86_64 ;;
        aarch64|arm64) arch=aarch64 ;;
        *) return 1 ;;
    esac
    printf '%s/.grok/downloads/grok-linux-%s\n' "${HOME%/}" "$arch"
}

# Grok's own self-updater keeps each release beside the installer's payload as
# grok-<version>-linux-<arch> and repoints ~/.grok/bin to it. A command bound to
# one of those regular files is still Grok's: it neither conflicts with the
# installer nor stops Grok from being ready. Nothing here executes the file.
acfs_grok_is_self_update_payload() {
    local candidate="${1:-}" payload="" resolved="" dir="" arch=""
    [[ -n "$candidate" ]] || return 1
    payload="$(acfs_grok_payload_path)" || return 1
    arch="${payload##*/grok-linux-}"
    resolved="$(/usr/bin/readlink -e -- "$candidate")" || return 1
    dir="$(/usr/bin/readlink -m -- "${payload%/*}")" || return 1
    [[ "${resolved%/*}" == "$dir" && -f "$resolved" && -x "$resolved" ]] || return 1
    [[ "${resolved##*/}" =~ ^grok-[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9._]+)?-linux-${arch}$ ]]
}

acfs_grok_check() {
    local mode="${1:-ready}" payload="" primary_bin="" record="" record_size="" timeout_bin=""
    local cursor_dir="" candidate="" name="" resolved="" expected=""
    local -a cursor_dirs=() bin_dirs=()
    case "$mode" in preflight|ready) ;; *) return 1 ;; esac
    payload="$(acfs_grok_payload_path)" || {
        printf 'Grok CLI: cannot determine the target Linux payload path.\n' >&2
        return 1
    }
    primary_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
    [[ "$primary_bin" == /* && "$primary_bin" != / ]] || return 1

    # The verified installer uses a clean environment, whereas an existing
    # Cursor session may use either override. Check all relevant records so a
    # discarded environment selector cannot authorize replacing its commands.
    cursor_dirs=("$HOME/.cursor")
    [[ -z "${CURSOR_CONFIG_DIR:-}" ]] || cursor_dirs+=("$CURSOR_CONFIG_DIR")
    [[ -z "${XDG_CONFIG_HOME:-}" ]] || cursor_dirs+=("$XDG_CONFIG_HOME/cursor")
    for cursor_dir in "${cursor_dirs[@]}"; do
        if [[ "$cursor_dir" != /* ]]; then
            printf 'Grok CLI: Cursor configuration path must be absolute before installation.\n' >&2
            return 1
        fi
        record="$cursor_dir/grok-switch.json"
        [[ -e "$record" || -L "$record" ]] || continue
        # A switch record is never permission to take a command name. Only a
        # readable, bounded, explicitly inactive record allows normal binding
        # checks; unknown/new states require owner review too. Do not print its
        # contents or execute a command selected by it.
        if [[ ! -f "$record" || ! -r "$record" || -L "$record" ]]; then
            printf 'Grok CLI: cannot safely read Cursor switch state; existing commands were preserved.\n' >&2
            return 1
        fi
        record_size="$(/usr/bin/stat -c %s -- "$record" 2>/dev/null)" || return 1
        if [[ ! "$record_size" =~ ^[0-9]+$ ]] || (( record_size > 65536 )); then
            printf 'Grok CLI: invalid Cursor switch record; existing commands were preserved.\n' >&2
            return 1
        fi
        timeout_bin="$(acfs_gnu_timeout_path)" || return 1
        if ! "$timeout_bin" --kill-after=1s 2s /usr/bin/jq -e -s '
            length == 1 and (.[0] | type == "object" and .schema == 1 and .state == "inactive")
        ' "$record" >/dev/null 2>&1; then
            printf 'Grok CLI: Cursor switch is active, pending, or unrecognized. Switch back to Grok in Cursor and retry; existing commands were preserved.\n' >&2
            return 1
        fi
    done

    if [[ -L "$payload" || ( -e "$payload" && ! -f "$payload" ) ]]; then
        printf 'Grok CLI: expected payload is not a regular file; refusing command replacement.\n' >&2
        return 1
    fi
    bin_dirs=("$primary_bin" "$HOME/.local/bin" "$HOME/.grok/bin")
    # Both pinned and deployed installers may add links here when their bin
    # directory is absent from PATH. Inspect it only when the target can write
    # there; normal unprivileged users cannot replace these system commands.
    [[ ! -w /usr/local/bin ]] || bin_dirs+=(/usr/local/bin)
    for cursor_dir in "${bin_dirs[@]}"; do
        for name in grok agent; do
            candidate="$cursor_dir/$name"
            [[ -e "$candidate" || -L "$candidate" ]] || continue
            # A broken link to this exact payload is repairable. A dangling
            # link to any other program still owns its name and must survive.
            if [[ "$mode" == preflight && -L "$candidate" && ! -e "$payload" ]]; then
                resolved="$(/usr/bin/readlink -m -- "$candidate")" || return 1
                expected="$(/usr/bin/readlink -m -- "$payload")" || return 1
                [[ "$resolved" != "$expected" ]] || continue
            fi
            if [[ -f "$candidate" && "$candidate" -ef "$payload" ]] \
                || acfs_grok_is_self_update_payload "$candidate"; then
                continue
            fi
            printf 'Grok CLI: command conflict at %s; ACFS will not run or replace it. Switch back to Grok in Cursor or resolve the command ownership first.\n' "$candidate" >&2
            return 1
        done
    done
    [[ "$mode" == ready ]] || return 0
    resolved="$(builtin command -v grok 2>/dev/null)" || resolved=""
    if [[ ! -f "$payload" || ! -x "$payload" || "$resolved" != /* || ! -f "$resolved" ]] \
        || { [[ ! "$resolved" -ef "$payload" ]] && ! acfs_grok_is_self_update_payload "$resolved"; }; then
        printf 'Grok CLI: grok does not resolve to the installed Grok payload; installation is not ready.\n' >&2
        return 1
    fi
    return 0
}

# acfs-summary: bind grok to its installed payload without replacing another command
acfs_grok_check preflight || exit 1
target_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
grok_payload="$(acfs_grok_payload_path)" || exit 1
if [[ ! -f "$grok_payload" || ! -x "$grok_payload" || -L "$grok_payload" ]]; then
  echo "Grok CLI: installer finished without a regular executable payload" >&2
  exit 1
fi
if [[ ! -e "$target_bin/grok" && ! -L "$target_bin/grok" ]]; then
  acfs_child_ensure_primary_bin_dir "$target_bin" || exit 1
  ln_bin="$(acfs_child_primary_bin_tool_path ln)" || exit 1
  if acfs_child_primary_bin_requires_root "$target_bin"; then
    acfs_child_run_root_bin_command "$ln_bin" -sT -- "$grok_payload" "$target_bin/grok" || exit 1
  else
    "$ln_bin" -sT -- "$grok_payload" "$target_bin/grok" || exit 1
  fi
fi
acfs_grok_check ready || exit 1
INSTALL_AGENTS_GROK
        then
            log_warn "agents.grok: install command failed: bind grok to its installed payload without replacing another command"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.grok"; then
              log_error "agents.grok: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.grok" "install command failed: bind grok to its installed payload without replacing another command"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.grok"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: verify the Grok payload and command binding (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_AGENTS_GROK'
# Shared Grok command ownership checks from security.sh.
# The generator embeds this exact block in Grok's child-shell checks. Keep it
# self-contained: the updater runs the same functions as the target user.
# This checks command ownership, not the authenticity of the downloaded binary.
acfs_gnu_timeout_path() {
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
}

acfs_grok_payload_path() {
    local arch=""
    [[ "${HOME:-}" == /* && "$HOME" != / ]] || return 1
    [[ "$(/usr/bin/uname -s)" == Linux ]] || return 1
    arch="$(/usr/bin/uname -m)" || return 1
    case "$arch" in
        x86_64|amd64) arch=x86_64 ;;
        aarch64|arm64) arch=aarch64 ;;
        *) return 1 ;;
    esac
    printf '%s/.grok/downloads/grok-linux-%s\n' "${HOME%/}" "$arch"
}

# Grok's own self-updater keeps each release beside the installer's payload as
# grok-<version>-linux-<arch> and repoints ~/.grok/bin to it. A command bound to
# one of those regular files is still Grok's: it neither conflicts with the
# installer nor stops Grok from being ready. Nothing here executes the file.
acfs_grok_is_self_update_payload() {
    local candidate="${1:-}" payload="" resolved="" dir="" arch=""
    [[ -n "$candidate" ]] || return 1
    payload="$(acfs_grok_payload_path)" || return 1
    arch="${payload##*/grok-linux-}"
    resolved="$(/usr/bin/readlink -e -- "$candidate")" || return 1
    dir="$(/usr/bin/readlink -m -- "${payload%/*}")" || return 1
    [[ "${resolved%/*}" == "$dir" && -f "$resolved" && -x "$resolved" ]] || return 1
    [[ "${resolved##*/}" =~ ^grok-[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9._]+)?-linux-${arch}$ ]]
}

acfs_grok_check() {
    local mode="${1:-ready}" payload="" primary_bin="" record="" record_size="" timeout_bin=""
    local cursor_dir="" candidate="" name="" resolved="" expected=""
    local -a cursor_dirs=() bin_dirs=()
    case "$mode" in preflight|ready) ;; *) return 1 ;; esac
    payload="$(acfs_grok_payload_path)" || {
        printf 'Grok CLI: cannot determine the target Linux payload path.\n' >&2
        return 1
    }
    primary_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
    [[ "$primary_bin" == /* && "$primary_bin" != / ]] || return 1

    # The verified installer uses a clean environment, whereas an existing
    # Cursor session may use either override. Check all relevant records so a
    # discarded environment selector cannot authorize replacing its commands.
    cursor_dirs=("$HOME/.cursor")
    [[ -z "${CURSOR_CONFIG_DIR:-}" ]] || cursor_dirs+=("$CURSOR_CONFIG_DIR")
    [[ -z "${XDG_CONFIG_HOME:-}" ]] || cursor_dirs+=("$XDG_CONFIG_HOME/cursor")
    for cursor_dir in "${cursor_dirs[@]}"; do
        if [[ "$cursor_dir" != /* ]]; then
            printf 'Grok CLI: Cursor configuration path must be absolute before installation.\n' >&2
            return 1
        fi
        record="$cursor_dir/grok-switch.json"
        [[ -e "$record" || -L "$record" ]] || continue
        # A switch record is never permission to take a command name. Only a
        # readable, bounded, explicitly inactive record allows normal binding
        # checks; unknown/new states require owner review too. Do not print its
        # contents or execute a command selected by it.
        if [[ ! -f "$record" || ! -r "$record" || -L "$record" ]]; then
            printf 'Grok CLI: cannot safely read Cursor switch state; existing commands were preserved.\n' >&2
            return 1
        fi
        record_size="$(/usr/bin/stat -c %s -- "$record" 2>/dev/null)" || return 1
        if [[ ! "$record_size" =~ ^[0-9]+$ ]] || (( record_size > 65536 )); then
            printf 'Grok CLI: invalid Cursor switch record; existing commands were preserved.\n' >&2
            return 1
        fi
        timeout_bin="$(acfs_gnu_timeout_path)" || return 1
        if ! "$timeout_bin" --kill-after=1s 2s /usr/bin/jq -e -s '
            length == 1 and (.[0] | type == "object" and .schema == 1 and .state == "inactive")
        ' "$record" >/dev/null 2>&1; then
            printf 'Grok CLI: Cursor switch is active, pending, or unrecognized. Switch back to Grok in Cursor and retry; existing commands were preserved.\n' >&2
            return 1
        fi
    done

    if [[ -L "$payload" || ( -e "$payload" && ! -f "$payload" ) ]]; then
        printf 'Grok CLI: expected payload is not a regular file; refusing command replacement.\n' >&2
        return 1
    fi
    bin_dirs=("$primary_bin" "$HOME/.local/bin" "$HOME/.grok/bin")
    # Both pinned and deployed installers may add links here when their bin
    # directory is absent from PATH. Inspect it only when the target can write
    # there; normal unprivileged users cannot replace these system commands.
    [[ ! -w /usr/local/bin ]] || bin_dirs+=(/usr/local/bin)
    for cursor_dir in "${bin_dirs[@]}"; do
        for name in grok agent; do
            candidate="$cursor_dir/$name"
            [[ -e "$candidate" || -L "$candidate" ]] || continue
            # A broken link to this exact payload is repairable. A dangling
            # link to any other program still owns its name and must survive.
            if [[ "$mode" == preflight && -L "$candidate" && ! -e "$payload" ]]; then
                resolved="$(/usr/bin/readlink -m -- "$candidate")" || return 1
                expected="$(/usr/bin/readlink -m -- "$payload")" || return 1
                [[ "$resolved" != "$expected" ]] || continue
            fi
            if [[ -f "$candidate" && "$candidate" -ef "$payload" ]] \
                || acfs_grok_is_self_update_payload "$candidate"; then
                continue
            fi
            printf 'Grok CLI: command conflict at %s; ACFS will not run or replace it. Switch back to Grok in Cursor or resolve the command ownership first.\n' "$candidate" >&2
            return 1
        done
    done
    [[ "$mode" == ready ]] || return 0
    resolved="$(builtin command -v grok 2>/dev/null)" || resolved=""
    if [[ ! -f "$payload" || ! -x "$payload" || "$resolved" != /* || ! -f "$resolved" ]] \
        || { [[ ! "$resolved" -ef "$payload" ]] && ! acfs_grok_is_self_update_payload "$resolved"; }; then
        printf 'Grok CLI: grok does not resolve to the installed Grok payload; installation is not ready.\n' >&2
        return 1
    fi
    return 0
}

# acfs-summary: verify the Grok payload and command binding
acfs_grok_check ready || exit 1
grok_payload="$(acfs_grok_payload_path)" || exit 1
timeout_bin="$(acfs_gnu_timeout_path)" || exit 1
"$timeout_bin" --kill-after=2s 10s "$grok_payload" --version
INSTALL_AGENTS_GROK
        then
            log_warn "agents.grok: verify failed: verify the Grok payload and command binding"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "agents.grok"; then
              log_error "agents.grok: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "agents.grok" "verify failed: verify the Grok payload and command binding"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "agents.grok"
            fi
            return 0
        fi
    fi

    log_success "agents.grok installed"
}

# Category scripts are source-only libraries.
