#!/bin/bash -p
# shellcheck disable=SC1090,SC1091
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    builtin printf '%s\n' 'ERROR: install_stack.sh is a source-only library; run install.sh --only <module-id>' >&2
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

# Category: stack
# Generated modules: 29

# Named tmux manager (agent cockpit)
acfs_generated_install_stack_ntm() {
    local module_id="stack.ntm"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.ntm (not selected)"
        return 0
    fi
    log_step "Installing stack.ntm"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.ntm"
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
                    local tool="ntm"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.ntm: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.ntm: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.ntm: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.ntm: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.ntm: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--no-shell' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.ntm: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.ntm: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.ntm: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.ntm: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.ntm: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.ntm"
                false
            fi
        }; then
            log_error "stack.ntm: verified installer failed"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: ntm --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_NTM'
ntm --help
INSTALL_STACK_NTM
        then
            log_error "stack.ntm: verify failed: ntm --help"
            return 1
        fi
    fi

    log_success "stack.ntm installed"
}

# Like gmail for coding agents; Rust MCP server + am CLI; Git archive + SQLite index; local HTTP service on 127.0.0.1:8765
acfs_generated_install_stack_mcp_agent_mail() {
    local module_id="stack.mcp_agent_mail"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.mcp_agent_mail (not selected)"
        return 0
    fi
    log_step "Installing stack.mcp_agent_mail"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.mcp_agent_mail"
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
                    local tool="mcp_agent_mail"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.mcp_agent_mail: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.mcp_agent_mail: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.mcp_agent_mail: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.mcp_agent_mail: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.mcp_agent_mail: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'env' 'AM_INSTALL_SKIP_MCP_SETUP=1' 'AM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1' 'bash' "$verified_installer_file" '--dest' "$TARGET_HOME"'/mcp_agent_mail' '--yes' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.mcp_agent_mail: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.mcp_agent_mail: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.mcp_agent_mail: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.mcp_agent_mail: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.mcp_agent_mail: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.mcp_agent_mail"
                false
            fi
        }; then
            log_error "stack.mcp_agent_mail: verified installer failed"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: if ! command -v am >/dev/null 2>&1; then (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_STACK_MCP_AGENT_MAIL'
if ! command -v am >/dev/null 2>&1; then
  echo "Agent Mail CLI missing after install" >&2
  exit 1
fi
storage_root="$HOME/.mcp_agent_mail_git_mailbox_repo"
unit_dir="$HOME/.config/systemd/user"
unit_file="$unit_dir/agent-mail.service"
am_bin="$(command -v am)"
db_url="sqlite:///${storage_root}/storage.sqlite3"

# Detect MCP base path: Rust am uses /mcp/, Python mcp_agent_mail uses /api/
if "$am_bin" --version 2>/dev/null | grep -q '^am '; then
    am_mcp_path="/mcp/"
else
    am_mcp_path="/api/"
fi

systemd_unit_reject_line_breaks() {
    local value="${1:-}"
    [[ "$value" != *$'\n'* && "$value" != *$'\r'* ]]
}

systemd_unit_path_escape() {
    local value="${1:-}"
    local tab=$'\t'

    systemd_unit_reject_line_breaks "$value" || return 1
    value="${value//\\/\\\\}"
    value="${value//%/%%}"
    value="${value// /\\s}"
    value="${value//$tab/\\t}"
    printf '%s\n' "$value"
}

systemd_unit_quote() {
    local value="${1:-}"
    local escape_dollar="${2:-false}"

    systemd_unit_reject_line_breaks "$value" || return 1
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    value="${value//%/%%}"
    if [[ "$escape_dollar" == "true" ]]; then
        value="${value//\$/\$\$}"
    fi
    printf '"%s"\n' "$value"
}

systemd_unit_exec_arg() {
    systemd_unit_quote "${1:-}" true
}

systemd_unit_exec_command() {
    systemd_unit_quote "${1:-}" false
}

systemd_unit_env_assignment() {
    local name="${1:-}"
    local value="${2:-}"

    [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || return 1
    systemd_unit_quote "${name}=${value}" false
}

mkdir -p "$storage_root" "$unit_dir"
storage_root_unit="$(systemd_unit_path_escape "$storage_root")" || exit 1
rust_log_env="$(systemd_unit_env_assignment RUST_LOG info)" || exit 1
storage_root_env="$(systemd_unit_env_assignment STORAGE_ROOT "$storage_root")" || exit 1
database_url_env="$(systemd_unit_env_assignment DATABASE_URL "$db_url")" || exit 1
http_allow_env="$(systemd_unit_env_assignment HTTP_ALLOW_LOCALHOST_UNAUTHENTICATED true)" || exit 1
am_bin_exec="$(systemd_unit_exec_command "$am_bin")" || exit 1
am_mcp_path_exec="$(systemd_unit_exec_arg "$am_mcp_path")" || exit 1
cat > "$unit_file" <<UNIT_EOF
[Unit]
Description=MCP Agent Mail Server
After=network.target

[Service]
Type=simple
WorkingDirectory=$storage_root_unit
Environment=$rust_log_env
Environment=$storage_root_env
Environment=$database_url_env
Environment=$http_allow_env
ExecStart=${am_bin_exec} serve-http --no-tui --host 127.0.0.1 --port 8765 --path ${am_mcp_path_exec}
Restart=always
RestartSec=5
LimitNOFILE=65536

[Install]
WantedBy=default.target
UNIT_EOF

runtime_dir="/run/user/$(id -u)"
if [[ -d "$runtime_dir" ]]; then
  export XDG_RUNTIME_DIR="$runtime_dir"
  if [[ -S "$runtime_dir/bus" ]]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus"
  fi
fi

# Pre-check: determine if systemctl --user is usable.  On fresh VPS
# installs run from root, /run/user/<uid> may exist (created by
# install.sh Phase 1) but the D-Bus session bus may not be up yet.
_systemctl_user_ok=false
if command -v systemctl >/dev/null 2>&1; then
  if ! systemctl --user show-environment >/dev/null 2>&1; then
    # Try setting DBUS_SESSION_BUS_ADDRESS to trigger socket activation
    if [[ -n "${XDG_RUNTIME_DIR:-}" ]]; then
      export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$XDG_RUNTIME_DIR/bus}"
    fi
    if systemctl --user show-environment >/dev/null 2>&1; then
      _systemctl_user_ok=true
    fi
  else
    _systemctl_user_ok=true
  fi
fi

fallback_pid_file="$storage_root/agent-mail.pid"
fallback_log_file="$storage_root/agent-mail.log"

agent_mail_service_curl() {
  local curl_bin=""
  local candidate=""

  for candidate in /usr/bin/curl /bin/curl /usr/local/bin/curl /usr/local/sbin/curl /usr/sbin/curl /sbin/curl; do
    [[ -x "$candidate" ]] || continue
    curl_bin="$candidate"
    break
  done

  [[ -n "$curl_bin" ]] || return 127
  "$curl_bin" "$@"
}

agent_mail_readiness_ready() {
  local max_attempts="${1:-1}"
  local attempt=0
  local readiness_body=""
  local readiness_url=""

  while (( attempt < max_attempts )); do
    attempt=$((attempt + 1))
    for readiness_url in \
      http://127.0.0.1:8765/health/readiness \
      http://127.0.0.1:8765/health
    do
      readiness_body="$(agent_mail_service_curl -fsS --max-time 5 "$readiness_url" 2>/dev/null)" || continue
      if printf '%s\n' "$readiness_body" | grep -Eq '"status"[[:space:]]*:[[:space:]]*"ready"([[:space:]]*[,}])'; then
        return 0
      fi
    done
    if (( attempt < max_attempts )); then
      sleep 1
    fi
  done

  return 1
}

stop_agent_mail_fallback() {
  local existing_pid=""
  local managed_pid=""
  local victim_args=""
  local victim_exe=""
  local am_real=""
  local owner_matches=false
  if [[ -f "$fallback_pid_file" ]]; then
    existing_pid="$(cat "$fallback_pid_file" 2>/dev/null || true)"
    if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
      managed_pid="$(systemctl --user show agent-mail.service -p MainPID --value 2>/dev/null || true)"
    fi
    if [[ "$managed_pid" =~ ^[1-9][0-9]*$ ]] && [[ "$existing_pid" == "$managed_pid" ]]; then
      echo "Agent Mail: PID $existing_pid belongs to agent-mail.service; leaving it to the supervisor" >&2
      rm -f "$fallback_pid_file"
      return 0
    fi
    if [[ "$existing_pid" =~ ^[1-9][0-9]*$ ]] && kill -0 "$existing_pid" 2>/dev/null; then
      victim_args="$(ps -p "$existing_pid" -o args= 2>/dev/null || true)"
      victim_exe="$(readlink -f "/proc/$existing_pid/exe" 2>/dev/null || true)"
      am_real="$(readlink -f "$am_bin" 2>/dev/null || printf '%s' "$am_bin")"
      if [[ ! "$victim_args" =~ (^|[[:space:]])serve-http([[:space:]]|$) ]] ||
         [[ ! "$victim_args" =~ (^|[[:space:]])--port(=|[[:space:]]+)8765([[:space:]]|$) ]]; then
        owner_matches=false
      elif [[ -n "$victim_exe" ]]; then
        [[ "$victim_exe" == "$am_real" ]] && owner_matches=true
      elif [[ "$victim_args" =~ (^|/)am([[:space:]]|$) ]]; then
        owner_matches=true
      fi
    fi
    if [[ "$owner_matches" == "true" ]]; then
      kill "$existing_pid" >/dev/null 2>&1 || true
      for _ in {1..10}; do
        if ! kill -0 "$existing_pid" 2>/dev/null; then
          break
        fi
        sleep 1
      done
      if kill -0 "$existing_pid" 2>/dev/null; then
        echo "Agent Mail: fallback PID $existing_pid did not stop after SIGTERM; refusing a hard kill" >&2
        return 1
      fi
    fi
    rm -f "$fallback_pid_file"
  fi
}

launch_agent_mail_fallback() {
  if agent_mail_service_curl -fsS --max-time 5 http://127.0.0.1:8765/health/liveness >/dev/null 2>&1 && \
     agent_mail_readiness_ready 4; then
    return 0
  fi

  if [[ -f "$fallback_pid_file" ]]; then
    stop_agent_mail_fallback || return 1
  fi

  # Detach into its own session/process group when setsid is available
  # so the verified bootstrap process-group quiescence check does not
  # mistake the long-lived daemon for a stray installer descendant.
  if command -v setsid >/dev/null 2>&1; then
    setsid nohup env \
      RUST_LOG=info \
      STORAGE_ROOT="$storage_root" \
      DATABASE_URL="$db_url" \
      HTTP_ALLOW_LOCALHOST_UNAUTHENTICATED=true \
      "$am_bin" serve-http --no-tui --host 127.0.0.1 --port 8765 --path "$am_mcp_path" \
      >>"$fallback_log_file" 2>&1 < /dev/null &
  else
    nohup env \
      RUST_LOG=info \
      STORAGE_ROOT="$storage_root" \
      DATABASE_URL="$db_url" \
      HTTP_ALLOW_LOCALHOST_UNAUTHENTICATED=true \
      "$am_bin" serve-http --no-tui --host 127.0.0.1 --port 8765 --path "$am_mcp_path" \
      >>"$fallback_log_file" 2>&1 < /dev/null &
  fi
  echo $! > "$fallback_pid_file"
}

agent_mail_port_holder() {
  # Whatever is listening on 127.0.0.1:8765 right now (empty when nothing
  # is, or when no socket-inspection tool is available).
  # Guard against lsof/ss returning exit 1 when nothing is listening and
  # avoid early-closing pipes (SIGPIPE) under set -euo pipefail.
  local raw=""
  if command -v ss >/dev/null 2>&1; then
    raw="$(ss -H -ltnp 'sport = :8765' 2>/dev/null || true)"
    if [[ -n "$raw" ]]; then
      printf '%s\n' "$raw" | awk 'NR <= 3'
    fi
  elif command -v lsof >/dev/null 2>&1; then
    raw="$(lsof -nP -iTCP:8765 -sTCP:LISTEN 2>/dev/null || true)"
    if [[ -n "$raw" ]]; then
      printf '%s\n' "$raw" | awk 'NR > 1 && NR <= 4'
    fi
  fi
}

warn_if_agent_mail_port_taken() {
  local holder=""
  if agent_mail_service_curl -fsS --max-time 5 http://127.0.0.1:8765/health/liveness >/dev/null 2>&1; then
    return 0
  fi
  holder="$(agent_mail_port_holder || true)"
  [[ -n "$holder" ]] || return 0
  echo "Agent Mail: 127.0.0.1:8765 is already held by another process that is not Agent Mail:" >&2
  printf '  %s\n' "$holder" >&2
  echo "  Agent Mail cannot bind until that port is free. 'cm serve' (CASS Memory) defaults to the same port;" >&2
  echo "  run it as 'cm serve --port 8766' (or MCP_HTTP_PORT=8766) and re-run this step." >&2
}
warn_if_agent_mail_port_taken

if [[ "$_systemctl_user_ok" = "true" ]]; then
  stop_agent_mail_fallback || exit 1
  systemctl --user daemon-reload >/dev/null 2>&1 || true
  systemctl --user enable agent-mail.service >/dev/null 2>&1 || exit 1
  systemctl --user restart agent-mail.service >/dev/null 2>&1 || exit 1
  active_waited=0
  active_max_wait=30
  until systemctl --user is-active --quiet agent-mail.service >/dev/null 2>&1; do
    if [[ "$active_waited" -ge "$active_max_wait" ]]; then
      break
    fi
    sleep 1
    active_waited=$((active_waited + 1))
  done
  systemctl --user is-active --quiet agent-mail.service >/dev/null 2>&1
else
  echo "Agent Mail: systemctl --user unavailable, using background fallback" >&2
  launch_agent_mail_fallback
fi
INSTALL_STACK_MCP_AGENT_MAIL
        then
            log_error "stack.mcp_agent_mail: install command failed: if ! command -v am >/dev/null 2>&1; then"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: for candidate in /usr/bin/curl /bin/curl /usr/local/bin/curl /usr/local/sbin/curl /usr/sbin/curl /sbin/curl; do (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_STACK_MCP_AGENT_MAIL'
# Shared Agent Mail readiness deadline from acfs-services.sh.
# One monotonic budget covers liveness, both readiness endpoints and retries.
# Normal interpreter startup and bounded cancellation cleanup add a small
# amount of overhead; request time never resets the caller's readiness budget.
acfs_agent_mail_health_probe() {
    local curl_bin="${1:-}" base_url="${2:-}"
    local max_wait="${3:-15}" max_attempts="${4:-0}"
    local retry_liveness="${5:-true}" liveness_timeout="${6:-3}"
    local readiness_timeout="${7:-10}" python_bin="" candidate=""

    [[ -f "$curl_bin" && -x "$curl_bin" ]] || return 1
    for candidate in /usr/bin/python3 /bin/python3 /usr/local/bin/python3 /opt/homebrew/bin/python3; do
        if [[ -f "$candidate" && -x "$candidate" ]]; then
            python_bin="$candidate"
            break
        fi
    done
    if [[ -z "$python_bin" ]]; then
        printf 'Python 3 is required for bounded Agent Mail readiness checks.\n' >&2
        return 1
    fi
    "$python_bin" -I - "$curl_bin" "$base_url" "$max_wait" "$max_attempts" \
        "$retry_liveness" "$liveness_timeout" "$readiness_timeout" <<'PY'
import math
import os
import re
import signal
import subprocess
import sys
import time

curl, base, budget_arg, attempts_arg, retry_arg, live_arg, ready_arg = sys.argv[1:]
try:
    budget = float(budget_arg)
    max_attempts = int(attempts_arg)
    live_cap = float(live_arg)
    ready_cap = float(ready_arg)
    if not (math.isfinite(budget) and 0 <= budget <= 3600
            and 0 <= max_attempts <= 1000
            and math.isfinite(live_cap) and 0 < live_cap <= 10
            and math.isfinite(ready_cap) and 0 < ready_cap <= 10
            and retry_arg in ("true", "false")):
        raise ValueError("invalid readiness budget")
except ValueError:
    print("Invalid Agent Mail readiness budget.", file=sys.stderr)
    sys.exit(1)

def interrupted(signum, _frame):
    raise SystemExit(128 + signum)

signal.signal(signal.SIGTERM, interrupted)
signal.signal(signal.SIGHUP, interrupted)
deadline = time.monotonic() + budget
retry_liveness = retry_arg == "true"
ready_pattern = re.compile(rb'"status"\s*:\s*"ready"\s*[,}]')

def stop(child):
    try:
        os.killpg(child.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    try:
        child.communicate(timeout=1)
    except subprocess.TimeoutExpired:
        if child.stdout:
            child.stdout.close()

def request(path, cap):
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        return None
    request_budget = min(cap, remaining)
    try:
        child = subprocess.Popen(
            [curl, "-q", "-fsS", "--max-time", f"{request_budget:.6f}", "--", base + path],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True,
        )
    except OSError:
        return None
    try:
        output, _ = child.communicate(
            timeout=max(0, min(request_budget, deadline - time.monotonic())))
    except subprocess.TimeoutExpired:
        stop(child)
        return None
    except BaseException:
        stop(child)
        raise
    if child.returncode or time.monotonic() >= deadline:
        return None
    return output

attempt = 0
status = 1
alive = False
while time.monotonic() < deadline and (max_attempts == 0 or attempt < max_attempts):
    if retry_liveness or attempt == 0:
        alive = False
        for path in ("/health/liveness", "/healthz"):
            if request(path, live_cap) is not None:
                alive = True
                break
        if not alive and not retry_liveness:
            sys.exit(1)
    status = 2 if alive else 1
    if alive:
        for path in ("/health/readiness", "/health"):
            body = request(path, ready_cap)
            if body is not None and ready_pattern.search(body):
                sys.exit(0)
    attempt += 1
    if max_attempts and attempt >= max_attempts:
        break
    remaining = deadline - time.monotonic()
    if remaining > 0:
        time.sleep(min(1, remaining))
sys.exit(status)
PY
}

# Wait for the managed Agent Mail service to become healthy.
# The generator embeds the shared helper in this phase-9 child; the
# installed ACFS runtime is not deployed until the next phase.
am_health_curl=""
for candidate in /usr/bin/curl /bin/curl /usr/local/bin/curl /usr/local/sbin/curl /usr/sbin/curl /sbin/curl; do
  [[ -x "$candidate" ]] || continue
  am_health_curl="$candidate"
  break
done
[[ -n "$am_health_curl" ]] || exit 1

agent_mail_port_holder() {
  local raw=""
  if command -v ss >/dev/null 2>&1; then
    raw="$(ss -H -ltnp 'sport = :8765' 2>/dev/null || true)"
    if [[ -n "$raw" ]]; then
      printf '%s\n' "$raw" | awk 'NR <= 3'
    fi
  elif command -v lsof >/dev/null 2>&1; then
    raw="$(lsof -nP -iTCP:8765 -sTCP:LISTEN 2>/dev/null || true)"
    if [[ -n "$raw" ]]; then
      printf '%s\n' "$raw" | awk 'NR > 1 && NR <= 4'
    fi
  fi
}

max_wait=240
if ! acfs_agent_mail_health_probe "$am_health_curl" http://127.0.0.1:8765 "$max_wait" 0 true 10 10; then
  echo "Agent Mail service did not become ready on 127.0.0.1:8765 within ${max_wait}s" >&2
  holder="$(agent_mail_port_holder || true)"
  if [[ -n "$holder" ]]; then
    echo "Something else is listening on 127.0.0.1:8765, so Agent Mail cannot bind:" >&2
    printf '  %s\n' "$holder" >&2
    echo "If this is 'cm serve' (CASS Memory), restart it with 'cm serve --port 8766' (or MCP_HTTP_PORT=8766)." >&2
  fi
  exit 1
fi
INSTALL_STACK_MCP_AGENT_MAIL
        then
            log_error "stack.mcp_agent_mail: install command failed: for candidate in /usr/bin/curl /bin/curl /usr/local/bin/curl /usr/local/sbin/curl /usr/sbin/curl /sbin/curl; do"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: command -v am (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_MCP_AGENT_MAIL'
command -v am
INSTALL_STACK_MCP_AGENT_MAIL
        then
            log_error "stack.mcp_agent_mail: verify failed: command -v am"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: if [[ -d \"\$runtime_dir\" ]]; then (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_MCP_AGENT_MAIL'
agent_mail_service_curl() {
  local curl_bin=""
  local candidate=""

  for candidate in /usr/bin/curl /bin/curl /usr/local/bin/curl /usr/local/sbin/curl /usr/sbin/curl /sbin/curl; do
    [[ -x "$candidate" ]] || continue
    curl_bin="$candidate"
    break
  done

  [[ -n "$curl_bin" ]] || return 127
  "$curl_bin" "$@"
}

agent_mail_readiness_ready() {
  local readiness_body=""
  local readiness_url=""

  for readiness_url in \
    http://127.0.0.1:8765/health/readiness \
    http://127.0.0.1:8765/health
  do
    readiness_body="$(agent_mail_service_curl -fsS --max-time 10 "$readiness_url" 2>/dev/null)" || continue
    if printf '%s\n' "$readiness_body" | grep -Eq '"status"[[:space:]]*:[[:space:]]*"ready"([[:space:]]*[,}])'; then
      return 0
    fi
  done

  return 1
}

runtime_dir="/run/user/$(id -u)"
if [[ -d "$runtime_dir" ]]; then
  export XDG_RUNTIME_DIR="$runtime_dir"
  export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus"
fi
if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
  systemctl --user is-active --quiet agent-mail.service >/dev/null 2>&1 || exit 1
fi
agent_mail_service_curl -fsS --max-time 10 http://127.0.0.1:8765/health/liveness >/dev/null
# Agent Mail caches readiness probes for a short TTL (6s) and refreshes
# asynchronously on the first request after idle expiry (returning 503
# database_probe_stale briefly). Retry briefly once liveness succeeds.
verify_attempt=0
until agent_mail_readiness_ready; do
  verify_attempt=$((verify_attempt + 1))
  if [[ "$verify_attempt" -ge 8 ]]; then
    exit 1
  fi
  sleep 1
done
INSTALL_STACK_MCP_AGENT_MAIL
        then
            log_error "stack.mcp_agent_mail: verify failed: if [[ -d \"\$runtime_dir\" ]]; then"
            return 1
        fi
    fi

    log_success "stack.mcp_agent_mail installed"
}

# Local-first skill management with hybrid search and MCP integration (ms)
acfs_generated_install_stack_meta_skill() {
    local module_id="stack.meta_skill"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.meta_skill (not selected)"
        return 0
    fi
    log_step "Installing stack.meta_skill"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.meta_skill"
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
                    local tool="ms"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.meta_skill: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.meta_skill: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.meta_skill: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.meta_skill: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.meta_skill: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.meta_skill: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.meta_skill: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.meta_skill: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.meta_skill: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.meta_skill: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.meta_skill"
                false
            fi
        }; then
            log_error "stack.meta_skill: verified installer failed"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: ms --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_META_SKILL'
ms --version
INSTALL_STACK_META_SKILL
        then
            log_error "stack.meta_skill: verify failed: ms --version"
            return 1
        fi
    fi

    log_success "stack.meta_skill installed"
}

# Automated iterative spec refinement with extended AI reasoning (apr)
acfs_generated_install_stack_automated_plan_reviser() {
    local module_id="stack.automated_plan_reviser"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.automated_plan_reviser (not selected)"
        return 0
    fi
    log_step "Installing stack.automated_plan_reviser"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.automated_plan_reviser"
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
                    local tool="apr"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.automated_plan_reviser: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.automated_plan_reviser: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.automated_plan_reviser: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.automated_plan_reviser: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.automated_plan_reviser: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.automated_plan_reviser: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.automated_plan_reviser: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.automated_plan_reviser: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.automated_plan_reviser: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.automated_plan_reviser: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.automated_plan_reviser"
                false
            fi
        }; then
            log_warn "stack.automated_plan_reviser: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.automated_plan_reviser"; then
              log_error "stack.automated_plan_reviser: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.automated_plan_reviser" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.automated_plan_reviser"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: apr --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_AUTOMATED_PLAN_REVISER'
apr --help
INSTALL_STACK_AUTOMATED_PLAN_REVISER
        then
            log_warn "stack.automated_plan_reviser: verify failed: apr --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.automated_plan_reviser"; then
              log_error "stack.automated_plan_reviser: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.automated_plan_reviser" "verify failed: apr --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.automated_plan_reviser"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify (optional): apr --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_AUTOMATED_PLAN_REVISER'
apr --version
INSTALL_STACK_AUTOMATED_PLAN_REVISER
        then
            log_warn "Optional verify failed: stack.automated_plan_reviser"
        fi
    fi

    log_success "stack.automated_plan_reviser installed"
}

# Curated battle-tested prompts for AI agents - browse, search, copy, and export (jfp)
acfs_generated_install_stack_jeffreysprompts() {
    local module_id="stack.jeffreysprompts"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.jeffreysprompts (not selected)"
        return 0
    fi
    log_step "Installing stack.jeffreysprompts"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.jeffreysprompts"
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
                    local tool="jfp"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.jeffreysprompts: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.jeffreysprompts: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.jeffreysprompts: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.jeffreysprompts: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.jeffreysprompts: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.jeffreysprompts: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.jeffreysprompts: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.jeffreysprompts: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.jeffreysprompts: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.jeffreysprompts: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.jeffreysprompts"
                false
            fi
        }; then
            log_warn "stack.jeffreysprompts: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.jeffreysprompts"; then
              log_error "stack.jeffreysprompts: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.jeffreysprompts" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.jeffreysprompts"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: jfp --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_JEFFREYSPROMPTS'
jfp --version
INSTALL_STACK_JEFFREYSPROMPTS
        then
            log_warn "stack.jeffreysprompts: verify failed: jfp --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.jeffreysprompts"; then
              log_error "stack.jeffreysprompts: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.jeffreysprompts" "verify failed: jfp --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.jeffreysprompts"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify (optional): jfp doctor (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_JEFFREYSPROMPTS'
jfp doctor
INSTALL_STACK_JEFFREYSPROMPTS
        then
            log_warn "Optional verify failed: stack.jeffreysprompts"
        fi
    fi

    log_success "stack.jeffreysprompts installed"
}

# Find and terminate stuck/zombie processes with intelligent scoring (pt)
acfs_generated_install_stack_process_triage() {
    local module_id="stack.process_triage"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.process_triage (not selected)"
        return 0
    fi
    log_step "Installing stack.process_triage"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.process_triage"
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
                    local tool="pt"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.process_triage: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.process_triage: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.process_triage: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.process_triage: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.process_triage: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.process_triage: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.process_triage: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.process_triage: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.process_triage: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.process_triage: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.process_triage"
                false
            fi
        }; then
            log_warn "stack.process_triage: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.process_triage"; then
              log_error "stack.process_triage: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.process_triage" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.process_triage"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: pt --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_PROCESS_TRIAGE'
pt --help
INSTALL_STACK_PROCESS_TRIAGE
        then
            log_warn "stack.process_triage: verify failed: pt --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.process_triage"; then
              log_error "stack.process_triage: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.process_triage" "verify failed: pt --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.process_triage"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify (optional): pt --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_PROCESS_TRIAGE'
pt --version
INSTALL_STACK_PROCESS_TRIAGE
        then
            log_warn "Optional verify failed: stack.process_triage"
        fi
    fi

    log_success "stack.process_triage installed"
}

# UBS bug scanning (easy-mode)
acfs_generated_install_stack_ultimate_bug_scanner() {
    local module_id="stack.ultimate_bug_scanner"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.ultimate_bug_scanner (not selected)"
        return 0
    fi
    log_step "Installing stack.ultimate_bug_scanner"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.ultimate_bug_scanner"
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
                    local tool="ubs"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.ultimate_bug_scanner: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.ultimate_bug_scanner: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.ultimate_bug_scanner: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.ultimate_bug_scanner: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.ultimate_bug_scanner: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode' '--skip-hooks' '--skip-ast-grep' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.ultimate_bug_scanner: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.ultimate_bug_scanner: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.ultimate_bug_scanner: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.ultimate_bug_scanner: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.ultimate_bug_scanner: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.ultimate_bug_scanner"
                false
            fi
        }; then
            log_error "stack.ultimate_bug_scanner: verified installer failed"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: ubs --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_ULTIMATE_BUG_SCANNER'
ubs --help
INSTALL_STACK_ULTIMATE_BUG_SCANNER
        then
            log_error "stack.ultimate_bug_scanner: verify failed: ubs --help"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify (optional): cd /tmp && ubs doctor (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_ULTIMATE_BUG_SCANNER'
cd /tmp && ubs doctor
INSTALL_STACK_ULTIMATE_BUG_SCANNER
        then
            log_warn "Optional verify failed: stack.ultimate_bug_scanner"
        fi
    fi

    log_success "stack.ultimate_bug_scanner installed"
}

# beads_rust (br) - Rust issue tracker with graph-aware dependencies
acfs_generated_install_stack_beads_rust() {
    local module_id="stack.beads_rust"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.beads_rust (not selected)"
        return 0
    fi
    log_step "Installing stack.beads_rust"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.beads_rust"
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
                    local tool="br"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.beads_rust: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.beads_rust: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.beads_rust: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.beads_rust: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.beads_rust: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.beads_rust: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.beads_rust: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.beads_rust: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.beads_rust: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.beads_rust: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.beads_rust"
                false
            fi
        }; then
            log_error "stack.beads_rust: verified installer failed"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: br --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_BEADS_RUST'
br --version
INSTALL_STACK_BEADS_RUST
        then
            log_error "stack.beads_rust: verify failed: br --version"
            return 1
        fi
    fi

    log_success "stack.beads_rust installed"
}

# bv TUI for Beads tasks
acfs_generated_install_stack_beads_viewer() {
    local module_id="stack.beads_viewer"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.beads_viewer (not selected)"
        return 0
    fi
    log_step "Installing stack.beads_viewer"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.beads_viewer"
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
                    local tool="bv"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.beads_viewer: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.beads_viewer: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.beads_viewer: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.beads_viewer: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.beads_viewer: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.beads_viewer: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.beads_viewer: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.beads_viewer: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.beads_viewer: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.beads_viewer: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.beads_viewer"
                false
            fi
        }; then
            log_error "stack.beads_viewer: verified installer failed"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: bv --help || bv --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_BEADS_VIEWER'
bv --help || bv --version
INSTALL_STACK_BEADS_VIEWER
        then
            log_error "stack.beads_viewer: verify failed: bv --help || bv --version"
            return 1
        fi
    fi

    log_success "stack.beads_viewer installed"
}

# Unified search across agent session history
acfs_generated_install_stack_cass() {
    local module_id="stack.cass"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.cass (not selected)"
        return 0
    fi
    log_step "Installing stack.cass"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.cass"
    else
        if ! {
            # Try security-verified install (no unverified fallback; fail closed)
            local install_success=false
            local verified_installer_file=""
            local verified_installer_chmod_bin=""
            local verified_installer_env_ready=true

            local verified_installer_tmpdir_template="$TARGET_HOME"'/.cache/acfs/installer-tmp/cass.XXXXXX'
            local verified_installer_tmpdir_parent="${verified_installer_tmpdir_template%/*}"
            local verified_installer_tmpdir_prefix="${verified_installer_tmpdir_template%XXXXXX}"
            local verified_installer_tmpdir=""
            local verified_installer_tmpdir_suffix=""
            local verified_installer_tmpdir_owned=false
            if [[ "$verified_installer_tmpdir_template" != *XXXXXX* ]]; then
                log_error "stack.cass: installer TMPDIR template must contain XXXXXX: $verified_installer_tmpdir_template"
                verified_installer_env_ready=false
            elif [[ "$verified_installer_tmpdir_parent" != "$TARGET_HOME/.cache/acfs/installer-tmp" ]]; then
                log_error "stack.cass: installer TMPDIR parent escaped the approved target-home path"
                verified_installer_env_ready=false
            elif ! acfs_security_init; then
                log_error "stack.cass: acfs_security_init failed - check security.sh and checksums.yaml"
                verified_installer_env_ready=false
            elif ! verified_installer_tmpdir="$(acfs_prepare_installer_tmpdir "$TARGET_HOME" 'cass' run_as_target)"; then
                log_error "stack.cass: failed to prepare private installer TMPDIR"
                verified_installer_env_ready=false
            elif [[ -z "$verified_installer_tmpdir" ]]; then
                log_error "stack.cass: installer TMPDIR creation returned an empty path"
                verified_installer_env_ready=false
            else
                verified_installer_tmpdir_suffix="${verified_installer_tmpdir#"$verified_installer_tmpdir_prefix"}"
                if [[ "$verified_installer_tmpdir" != "$verified_installer_tmpdir_prefix"* || -z "$verified_installer_tmpdir_suffix" || "$verified_installer_tmpdir_suffix" == *[!A-Za-z0-9]* || ! -d "$verified_installer_tmpdir" || -L "$verified_installer_tmpdir" || -L "$verified_installer_tmpdir_parent" ]]; then
                    log_error "stack.cass: installer TMPDIR escaped its trusted template: $verified_installer_tmpdir"
                    verified_installer_env_ready=false
                else
                    verified_installer_tmpdir_owned=true
                fi
            fi

                # Cleared per attempt so a stale reason from an earlier module can
                # never be misattributed to this one.
                ACFS_LAST_MODULE_FAILURE_REASON=""
            if [[ "$verified_installer_env_ready" = "true" ]]; then
                local known_installers_decl=""
                # Check if KNOWN_INSTALLERS is available as an associative array (declare -A)
                known_installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null || true)"
                if [[ "$known_installers_decl" == declare\ -A* ]]; then
                    local tool="cass"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.cass: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.cass: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.cass: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.cass: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.cass: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'env' "TMPDIR=$verified_installer_tmpdir" 'bash' "$verified_installer_file" '--easy-mode' '--verify' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.cass: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.cass: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.cass: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.cass: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.cass: verified installer environment setup failed"
                ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
            fi
            if [[ -n "$verified_installer_file" ]]; then
                _acfs_remove_temp_files "$verified_installer_file"
                verified_installer_file=""
            fi

            # Remove this run's TMPDIR on every outcome. Only the exact directory the
            # private staging helper returned and the template check accepted qualifies.
            # It is re-checked and removed as the target user; a cleanup problem only
            # warns and never changes the install result or its failure reason.
            if [[ "$verified_installer_tmpdir_owned" = "true" ]]; then
                local verified_installer_rm_bin=""
                if [[ "$verified_installer_tmpdir" != "$verified_installer_tmpdir_prefix"* || -z "$verified_installer_tmpdir_suffix" || "$verified_installer_tmpdir_suffix" == *[!A-Za-z0-9]* || "$verified_installer_tmpdir" != "$verified_installer_tmpdir_parent/"* || "$verified_installer_tmpdir_parent" != "$TARGET_HOME/.cache/acfs/installer-tmp" || -L "$TARGET_HOME" || -L "$TARGET_HOME/.cache" || -L "$TARGET_HOME/.cache/acfs" || -L "$verified_installer_tmpdir_parent" || -L "$verified_installer_tmpdir" ]]; then
                    log_warn "stack.cass: leaving installer TMPDIR that no longer matches its trusted template: $verified_installer_tmpdir"
                elif ! verified_installer_rm_bin="$(acfs_generated_system_binary_path rm 2>/dev/null)"; then
                    log_warn "stack.cass: trusted rm not found; leaving installer TMPDIR: $verified_installer_tmpdir"
                elif ! run_as_target "$verified_installer_rm_bin" -rf --one-file-system -- "$verified_installer_tmpdir"; then
                    log_warn "stack.cass: failed to remove installer TMPDIR: $verified_installer_tmpdir"
                fi
                verified_installer_tmpdir_owned=false
            fi

            # Verified install is required - no fallback
            if [[ "$install_success" = "true" ]]; then
                true
            else
                log_error "Verified install failed for stack.cass"
                false
            fi
        }; then
            log_error "stack.cass: verified installer failed"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: cass --help || cass --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_CASS'
cass --help || cass --version
INSTALL_STACK_CASS
        then
            log_error "stack.cass: verify failed: cass --help || cass --version"
            return 1
        fi
    fi

    log_success "stack.cass installed"
}

# Procedural memory for agents (cass-memory)
acfs_generated_install_stack_cm() {
    local module_id="stack.cm"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.cm (not selected)"
        return 0
    fi
    log_step "Installing stack.cm"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.cm"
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
                    local tool="cm"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.cm: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.cm: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.cm: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.cm: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.cm: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode' '--verify' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.cm: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.cm: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.cm: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.cm: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.cm: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.cm"
                false
            fi
        }; then
            log_error "stack.cm: verified installer failed"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: cm --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_CM'
cm --version
INSTALL_STACK_CM
        then
            log_error "stack.cm: verify failed: cm --version"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify (optional): timeout 30 cm doctor --json (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_CM'
timeout 30 cm doctor --json
INSTALL_STACK_CM
        then
            log_warn "Optional verify failed: stack.cm"
        fi
    fi

    log_success "stack.cm installed"
}

# Instant auth switching for agent CLIs
acfs_generated_install_stack_caam() {
    local module_id="stack.caam"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.caam (not selected)"
        return 0
    fi
    log_step "Installing stack.caam"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.caam"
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
                    local tool="caam"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.caam: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.caam: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.caam: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.caam: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.caam: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.caam: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.caam: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.caam: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.caam: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.caam: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.caam"
                false
            fi
        }; then
            log_error "stack.caam: verified installer failed"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: caam status || caam --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_CAAM'
caam status || caam --help
INSTALL_STACK_CAAM
        then
            log_error "stack.caam: verify failed: caam status || caam --help"
            return 1
        fi
    fi

    log_success "stack.caam installed"
}

# Two-person rule for dangerous commands (optional guardrails)
acfs_generated_install_stack_slb() {
    local module_id="stack.slb"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.slb (not selected)"
        return 0
    fi
    log_step "Installing stack.slb"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.slb"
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
                    local tool="slb"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.slb: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.slb: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.slb: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.slb: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.slb: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'env' 'INSTALL_DIR='"$TARGET_HOME"'/.local/bin' 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.slb: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.slb: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.slb: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.slb: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.slb: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.slb"
                false
            fi
        }; then
            log_warn "stack.slb: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.slb"; then
              log_error "stack.slb: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.slb" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.slb"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: printf '%s\\n' \"\${slb_sha256%% *}\" > \"\$HOME/.local/bin/.slb.acfs-sha256\" (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_STACK_SLB'
slb_sha256="$(sha256sum "$HOME/.local/bin/slb")"
printf '%s\n' "${slb_sha256%% *}" > "$HOME/.local/bin/.slb.acfs-sha256"
INSTALL_STACK_SLB
        then
            log_warn "stack.slb: install command failed: printf '%s\\n' \"\${slb_sha256%% *}\" > \"\$HOME/.local/bin/.slb.acfs-sha256\""
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.slb"; then
              log_error "stack.slb: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.slb" "install command failed: printf '%s\\n' \"\${slb_sha256%% *}\" > \"\$HOME/.local/bin/.slb.acfs-sha256\""
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.slb"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: export PATH=\"\$HOME/go/bin:\$PATH\" && slb >/dev/null 2>&1 || slb --help >/dev/null 2>&1 (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_SLB'
export PATH="$HOME/go/bin:$PATH" && slb >/dev/null 2>&1 || slb --help >/dev/null 2>&1
INSTALL_STACK_SLB
        then
            log_warn "stack.slb: verify failed: export PATH=\"\$HOME/go/bin:\$PATH\" && slb >/dev/null 2>&1 || slb --help >/dev/null 2>&1"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.slb"; then
              log_error "stack.slb: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.slb" "verify failed: export PATH=\"\$HOME/go/bin:\$PATH\" && slb >/dev/null 2>&1 || slb --help >/dev/null 2>&1"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.slb"
            fi
            return 0
        fi
    fi

    log_success "stack.slb installed"
}

# Destructive Command Guard - pre-execution hook (Claude Code, Codex, Gemini, Copilot, Cursor, and more) blocking destructive git/fs/database commands
acfs_generated_install_stack_dcg() {
    local module_id="stack.dcg"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.dcg (not selected)"
        return 0
    fi
    log_step "Installing stack.dcg"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.dcg"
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
                    local tool="dcg"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.dcg: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.dcg: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.dcg: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.dcg: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.dcg: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.dcg: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.dcg: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.dcg: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.dcg: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.dcg: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.dcg"
                false
            fi
        }; then
            log_error "stack.dcg: verified installer failed"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: if command -v claude >/dev/null 2>&1; then (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_STACK_DCG'
if command -v claude >/dev/null 2>&1; then
  dcg install --force
fi
INSTALL_STACK_DCG
        then
            log_error "stack.dcg: install command failed: if command -v claude >/dev/null 2>&1; then"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: dcg --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_DCG'
dcg --version
INSTALL_STACK_DCG
        then
            log_error "stack.dcg: verify failed: dcg --version"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: claude_settings_has_command_hook \"\$settings\" \"\$dcg_command_pattern\" || (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_DCG'
claude_settings_has_command_hook() {
  local settings_file="${1:-}"
  local command_pattern="${2:-}"
  local jq_bin=""

  [[ -n "$settings_file" && -n "$command_pattern" ]] || return 1
  [[ -f "$settings_file" && -s "$settings_file" ]] || return 1
  for jq_bin in /usr/bin/jq /bin/jq /usr/local/bin/jq /usr/local/sbin/jq /usr/sbin/jq /sbin/jq; do
    [[ -x "$jq_bin" ]] && break
  done
  [[ -x "$jq_bin" ]] || return 1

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

settings="$HOME/.claude/settings.json"
alt_settings="$HOME/.config/claude/settings.json"
dcg_command_pattern='(^|[[:space:]/])dcg([[:space:]]|$)'

claude_settings_has_command_hook "$settings" "$dcg_command_pattern" ||
  claude_settings_has_command_hook "$alt_settings" "$dcg_command_pattern"
INSTALL_STACK_DCG
        then
            log_error "stack.dcg: verify failed: claude_settings_has_command_hook \"\$settings\" \"\$dcg_command_pattern\" ||"
            return 1
        fi
    fi

    log_success "stack.dcg installed"
}

# Repo Updater - multi-repo sync + AI-driven commit automation
acfs_generated_install_stack_ru() {
    local module_id="stack.ru"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.ru (not selected)"
        return 0
    fi
    log_step "Installing stack.ru"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.ru"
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
                    local tool="ru"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.ru: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.ru: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.ru: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.ru: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.ru: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'env' 'RU_NON_INTERACTIVE=1' 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.ru: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.ru: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.ru: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.ru: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.ru: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.ru"
                false
            fi
        }; then
            log_error "stack.ru: verified installer failed"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: ru --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_RU'
ru --version
INSTALL_STACK_RU
        then
            log_error "stack.ru: verify failed: ru --version"
            return 1
        fi
    fi

    log_success "stack.ru installed"
}

# Brenner Bot - research session manager with hypothesis tracking
acfs_generated_install_stack_brenner_bot() {
    local module_id="stack.brenner_bot"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.brenner_bot (not selected)"
        return 0
    fi
    log_step "Installing stack.brenner_bot"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.brenner_bot"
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
                    local tool="brenner_bot"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.brenner_bot: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.brenner_bot: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.brenner_bot: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.brenner_bot: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.brenner_bot: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--skip-ntm' '--skip-cass' '--skip-cm' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.brenner_bot: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.brenner_bot: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.brenner_bot: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.brenner_bot: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.brenner_bot: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.brenner_bot"
                false
            fi
        }; then
            log_warn "stack.brenner_bot: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.brenner_bot"; then
              log_error "stack.brenner_bot: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.brenner_bot" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.brenner_bot"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: brenner --version || brenner --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_BRENNER_BOT'
brenner --version || brenner --help
INSTALL_STACK_BRENNER_BOT
        then
            log_warn "stack.brenner_bot: verify failed: brenner --version || brenner --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.brenner_bot"; then
              log_error "stack.brenner_bot: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.brenner_bot" "verify failed: brenner --version || brenner --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.brenner_bot"
            fi
            return 0
        fi
    fi

    log_success "stack.brenner_bot installed"
}

# Remote Compilation Helper - transparent build offloading for AI coding agents
acfs_generated_install_stack_rch() {
    local module_id="stack.rch"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.rch (not selected)"
        return 0
    fi
    log_step "Installing stack.rch"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.rch"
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
                    local tool="rch"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.rch: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.rch: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.rch: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.rch: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.rch: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.rch: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.rch: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.rch: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.rch: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.rch: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.rch"
                false
            fi
        }; then
            log_warn "stack.rch: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.rch"; then
              log_error "stack.rch: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.rch" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.rch"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: rch --version || rch --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_RCH'
rch --version || rch --help
INSTALL_STACK_RCH
        then
            log_warn "stack.rch: verify failed: rch --version || rch --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.rch"; then
              log_error "stack.rch: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.rch" "verify failed: rch --version || rch --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.rch"
            fi
            return 0
        fi
    fi

    log_success "stack.rch installed"
}

# WezTerm Automata (wa) - superseded by FrankenTerm (ft); not installed by ACFS
acfs_generated_install_stack_wezterm_automata() {
    local module_id="stack.wezterm_automata"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.wezterm_automata (not selected)"
        return 0
    fi
    log_step "Installing stack.wezterm_automata"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: FrankenTerm is not installed by ACFS yet (no source build) (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_STACK_WEZTERM_AUTOMATA'
# acfs-summary: FrankenTerm is not installed by ACFS yet (no source build)
echo "stack.wezterm_automata: not installed. ACFS no longer builds wa from source:" >&2
echo "  the repository is now FrankenTerm and has no 'wa' package." >&2
echo "  Install FrankenTerm with its own verified release installer:" >&2
echo "  https://github.com/Dicklesworthstone/frankenterm#installation" >&2
exit 1
INSTALL_STACK_WEZTERM_AUTOMATA
        then
            log_warn "stack.wezterm_automata: install command failed: FrankenTerm is not installed by ACFS yet (no source build)"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.wezterm_automata"; then
              log_error "stack.wezterm_automata: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.wezterm_automata" "install command failed: FrankenTerm is not installed by ACFS yet (no source build)"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.wezterm_automata"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: wa --version || wa --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_WEZTERM_AUTOMATA'
wa --version || wa --help
INSTALL_STACK_WEZTERM_AUTOMATA
        then
            log_warn "stack.wezterm_automata: verify failed: wa --version || wa --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.wezterm_automata"; then
              log_error "stack.wezterm_automata: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.wezterm_automata" "verify failed: wa --version || wa --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.wezterm_automata"
            fi
            return 0
        fi
    fi

    log_success "stack.wezterm_automata installed"
}

# System Resource Protection Script - ananicy-cpp rules + TUI monitor for responsive dev workstations
acfs_generated_install_stack_srps() {
    local module_id="stack.srps"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.srps (not selected)"
        return 0
    fi
    case "${ACFS_DISTRO_FAMILY:-ubuntu}" in
        ubuntu) ;;
        *)
            log_info "Skipping stack.srps (not supported on the ${ACFS_DISTRO_FAMILY:-ubuntu} distro family; supported: ubuntu)"
            return 0
            ;;
    esac
    log_step "Installing stack.srps"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: pre-install check: if [[ \"\$(id -un)\" == \"\$TARGET_USER\" ]]; then (current)"
    else
        if ! run_as_current_shell <<'INSTALL_STACK_SRPS_PRE_INSTALL_CHECK'
if [[ "$(id -un)" == "$TARGET_USER" ]]; then
  sudo -n true 2>/dev/null || { : < /dev/tty; } 2>/dev/null
else
  sudo -n -u "$TARGET_USER" sudo -n true 2>/dev/null
fi
INSTALL_STACK_SRPS_PRE_INSTALL_CHECK
        then
            log_warn "stack.srps: needs your sudo password: log in as yourself, not root, and retry"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.srps"; then
              log_error "stack.srps: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.srps" "needs your sudo password: log in as yourself, not root, and retry"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.srps"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.srps"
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
                    local tool="srps"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.srps: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.srps: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.srps: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.srps: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.srps: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--install' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.srps: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.srps: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.srps: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.srps: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.srps: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.srps"
                false
            fi
        }; then
            log_warn "stack.srps: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.srps"; then
              log_error "stack.srps: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.srps" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.srps"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: command -v sysmoni (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_SRPS'
command -v sysmoni
INSTALL_STACK_SRPS
        then
            log_warn "stack.srps: verify failed: command -v sysmoni"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.srps"; then
              log_error "stack.srps: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.srps" "verify failed: command -v sysmoni"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.srps"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: systemctl is-active ananicy-cpp (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_SRPS'
systemctl is-active ananicy-cpp
INSTALL_STACK_SRPS
        then
            log_warn "stack.srps: verify failed: systemctl is-active ananicy-cpp"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.srps"; then
              log_error "stack.srps: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.srps" "verify failed: systemctl is-active ananicy-cpp"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.srps"
            fi
            return 0
        fi
    fi

    log_success "stack.srps installed"
}

# Two-tier hybrid local search — lexical (BM25) + semantic retrieval with progressive delivery (fsfs)
acfs_generated_install_stack_frankensearch() {
    local module_id="stack.frankensearch"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.frankensearch (not selected)"
        return 0
    fi
    log_step "Installing stack.frankensearch"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.frankensearch"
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
                    local tool="fsfs"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.frankensearch: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        local -a fsfs_installer_args=('--easy-mode')
                        local fsfs_arch=""
                        local fsfs_target=""
                        local fsfs_version=""
                        local fsfs_version_bare=""
                        local fsfs_artifact_url=""
                        local fsfs_checksum=""
                        local fsfs_candidate=""
                        local -a fsfs_candidates=()
                        local fsfs_can_run=true

                        if [[ "$(uname -s 2>/dev/null)" == "Linux" ]]; then
                            fsfs_arch="$(uname -m 2>/dev/null || true)"
                            case "$fsfs_arch" in
                                x86_64|amd64) fsfs_target="x86_64-unknown-linux-musl" ;;
                                aarch64|arm64) fsfs_target="aarch64-unknown-linux-musl" ;;
                                *) fsfs_target="" ;;
                            esac

                            if [[ -z "$fsfs_target" ]]; then
                                fsfs_can_run=false
                                log_warn "stack.frankensearch: FrankenSearch Linux binary artifact unavailable for this architecture; skipping source-build fallback"
                            else
                                if [[ -n "${ACFS_FSFS_VERSION:-}" ]]; then
                                    fsfs_candidates+=("$ACFS_FSFS_VERSION")
                                else
                                    while IFS= read -r fsfs_candidate; do
                                        [[ -n "$fsfs_candidate" ]] || continue
                                        case " ${fsfs_candidates[*]} " in
                                            *" $fsfs_candidate "*) ;;
                                            *) fsfs_candidates+=("$fsfs_candidate") ;;
                                        esac
                                    done < <(acfs_curl --connect-timeout 30 --max-time 60 -H "Accept: application/vnd.github.v3+json" "https://api.github.com/repos/Dicklesworthstone/frankensearch/releases?per_page=10" 2>/dev/null | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' || true)

                                    fsfs_candidate="$(acfs_curl --connect-timeout 30 --max-time 60 -o /dev/null -w '%{url_effective}' "https://github.com/Dicklesworthstone/frankensearch/releases/latest" 2>/dev/null | sed -E 's|.*/tag/||' || true)"
                                    if [[ "$fsfs_candidate" =~ ^v[0-9][A-Za-z0-9._-]*$ ]]; then
                                        case " ${fsfs_candidates[*]} " in
                                            *" $fsfs_candidate "*) ;;
                                            *) fsfs_candidates+=("$fsfs_candidate") ;;
                                        esac
                                    fi
                                fi

                                if [[ ${#fsfs_candidates[@]} -eq 0 ]]; then
                                    fsfs_can_run=false
                                    log_warn "stack.frankensearch: unable to resolve FrankenSearch release; skipping source-build fallback"
                                else
                                    for fsfs_version in "${fsfs_candidates[@]}"; do
                                        [[ "$fsfs_version" =~ ^v[0-9][A-Za-z0-9._-]*$ ]] || continue
                                        fsfs_version_bare="${fsfs_version#v}"
                                        fsfs_artifact_url="https://github.com/Dicklesworthstone/frankensearch/releases/download/${fsfs_version}/fsfs-lite-${fsfs_version_bare}-${fsfs_target}.tar.xz"
                                        fsfs_checksum="$(acfs_curl --connect-timeout 30 --max-time 60 "${fsfs_artifact_url}.sha256" 2>/dev/null | awk 'NR == 1 { print $1 }' || true)"
                                        if [[ "$fsfs_checksum" =~ ^[0-9A-Fa-f]{64}$ ]]; then
                                            # The artifact override does not select the installer's model profile.
                                            # Lite binaries need --lite to skip semantic model provisioning.
                                            fsfs_installer_args+=(
                                                --lite
                                                --version "$fsfs_version"
                                                --artifact-url "$fsfs_artifact_url"
                                                --checksum "${fsfs_checksum,,}"
                                            )
                                            log_info "stack.frankensearch: using FrankenSearch Linux lite artifact $fsfs_artifact_url"
                                            log_info "stack.frankensearch: keyword-only search (--lite); semantic model downloads and loader checks are skipped"
                                            break
                                        fi
                                        log_warn "stack.frankensearch: FrankenSearch lite artifact checksum unavailable for $fsfs_version"
                                    done
                                    if [[ ! "$fsfs_checksum" =~ ^[0-9A-Fa-f]{64}$ ]]; then
                                        fsfs_can_run=false
                                        log_warn "stack.frankensearch: unable to resolve a FrankenSearch lite artifact with a checksum; skipping source-build fallback"
                                    fi
                                fi
                            fi
                        fi

                        if [[ "$fsfs_can_run" == "true" ]]; then
                            if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                                log_error "stack.frankensearch: failed to create verified installer staging file"
                                ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                                verified_installer_file=""
                            elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                                log_error "stack.frankensearch: installer verification failed"
                                : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                            elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                                log_error "stack.frankensearch: trusted chmod not found for verified installer staging"
                                ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                            elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                                log_error "stack.frankensearch: failed to make verified installer staging file read-only"
                                ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            elif run_as_target_runner 'bash' "$verified_installer_file" "${fsfs_installer_args[@]}" < /dev/null; then
                                install_success=true
                            else
                                log_error "stack.frankensearch: verified installer execution failed"
                                ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                            fi
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.frankensearch: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.frankensearch: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.frankensearch: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.frankensearch: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.frankensearch"
                false
            fi
        }; then
            log_warn "stack.frankensearch: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.frankensearch"; then
              log_error "stack.frankensearch: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.frankensearch" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.frankensearch"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: fsfs version || fsfs --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_FRANKENSEARCH'
fsfs version || fsfs --help
INSTALL_STACK_FRANKENSEARCH
        then
            log_warn "stack.frankensearch: verify failed: fsfs version || fsfs --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.frankensearch"; then
              log_error "stack.frankensearch: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.frankensearch" "verify failed: fsfs version || fsfs --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.frankensearch"
            fi
            return 0
        fi
    fi

    log_success "stack.frankensearch installed"
}

# Cross-platform disk-pressure defense for AI coding workloads (sbh)
acfs_generated_install_stack_storage_ballast_helper() {
    local module_id="stack.storage_ballast_helper"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.storage_ballast_helper (not selected)"
        return 0
    fi
    log_step "Installing stack.storage_ballast_helper"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.storage_ballast_helper"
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
                    local tool="sbh"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.storage_ballast_helper: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.storage_ballast_helper: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.storage_ballast_helper: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.storage_ballast_helper: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.storage_ballast_helper: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.storage_ballast_helper: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.storage_ballast_helper: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.storage_ballast_helper: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.storage_ballast_helper: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.storage_ballast_helper: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.storage_ballast_helper"
                false
            fi
        }; then
            log_warn "stack.storage_ballast_helper: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.storage_ballast_helper"; then
              log_error "stack.storage_ballast_helper: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.storage_ballast_helper" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.storage_ballast_helper"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: command -v sbh (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_STORAGE_BALLAST_HELPER'
command -v sbh
INSTALL_STACK_STORAGE_BALLAST_HELPER
        then
            log_warn "stack.storage_ballast_helper: verify failed: command -v sbh"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.storage_ballast_helper"; then
              log_error "stack.storage_ballast_helper: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.storage_ballast_helper" "verify failed: command -v sbh"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.storage_ballast_helper"
            fi
            return 0
        fi
    fi

    log_success "stack.storage_ballast_helper installed"
}

# Cross-provider AI coding session resumption — convert and resume sessions across providers (casr)
acfs_generated_install_stack_cross_agent_session_resumer() {
    local module_id="stack.cross_agent_session_resumer"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.cross_agent_session_resumer (not selected)"
        return 0
    fi
    log_step "Installing stack.cross_agent_session_resumer"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.cross_agent_session_resumer"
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
                    local tool="casr"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.cross_agent_session_resumer: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.cross_agent_session_resumer: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.cross_agent_session_resumer: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.cross_agent_session_resumer: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.cross_agent_session_resumer: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.cross_agent_session_resumer: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.cross_agent_session_resumer: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.cross_agent_session_resumer: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.cross_agent_session_resumer: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.cross_agent_session_resumer: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.cross_agent_session_resumer"
                false
            fi
        }; then
            log_warn "stack.cross_agent_session_resumer: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.cross_agent_session_resumer"; then
              log_error "stack.cross_agent_session_resumer: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.cross_agent_session_resumer" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.cross_agent_session_resumer"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: casr providers || casr --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_CROSS_AGENT_SESSION_RESUMER'
casr providers || casr --help
INSTALL_STACK_CROSS_AGENT_SESSION_RESUMER
        then
            log_warn "stack.cross_agent_session_resumer: verify failed: casr providers || casr --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.cross_agent_session_resumer"; then
              log_error "stack.cross_agent_session_resumer: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.cross_agent_session_resumer" "verify failed: casr providers || casr --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.cross_agent_session_resumer"
            fi
            return 0
        fi
    fi

    log_success "stack.cross_agent_session_resumer installed"
}

# Fallback release infrastructure — local builds via act when GitHub Actions is throttled (dsr)
acfs_generated_install_stack_doodlestein_self_releaser() {
    local module_id="stack.doodlestein_self_releaser"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.doodlestein_self_releaser (not selected)"
        return 0
    fi
    log_step "Installing stack.doodlestein_self_releaser"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.doodlestein_self_releaser"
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
                    local tool="dsr"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.doodlestein_self_releaser: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.doodlestein_self_releaser: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.doodlestein_self_releaser: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.doodlestein_self_releaser: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.doodlestein_self_releaser: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.doodlestein_self_releaser: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.doodlestein_self_releaser: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.doodlestein_self_releaser: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.doodlestein_self_releaser: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.doodlestein_self_releaser: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.doodlestein_self_releaser"
                false
            fi
        }; then
            log_warn "stack.doodlestein_self_releaser: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.doodlestein_self_releaser"; then
              log_error "stack.doodlestein_self_releaser: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.doodlestein_self_releaser" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.doodlestein_self_releaser"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: dsr --version || dsr --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_DOODLESTEIN_SELF_RELEASER'
dsr --version || dsr --help
INSTALL_STACK_DOODLESTEIN_SELF_RELEASER
        then
            log_warn "stack.doodlestein_self_releaser: verify failed: dsr --version || dsr --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.doodlestein_self_releaser"; then
              log_error "stack.doodlestein_self_releaser: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.doodlestein_self_releaser" "verify failed: dsr --version || dsr --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.doodlestein_self_releaser"
            fi
            return 0
        fi
    fi

    log_success "stack.doodlestein_self_releaser installed"
}

# Smart backup tool for AI coding agent configuration folders (asb)
acfs_generated_install_stack_agent_settings_backup() {
    local module_id="stack.agent_settings_backup"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.agent_settings_backup (not selected)"
        return 0
    fi
    log_step "Installing stack.agent_settings_backup"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.agent_settings_backup"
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
                    local tool="asb"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.agent_settings_backup: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.agent_settings_backup: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.agent_settings_backup: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.agent_settings_backup: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.agent_settings_backup: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.agent_settings_backup: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.agent_settings_backup: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.agent_settings_backup: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.agent_settings_backup: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.agent_settings_backup: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.agent_settings_backup"
                false
            fi
        }; then
            log_warn "stack.agent_settings_backup: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.agent_settings_backup"; then
              log_error "stack.agent_settings_backup: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.agent_settings_backup" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.agent_settings_backup"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: if [[ -d \"\$backup_root\" ]]; then (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_STACK_AGENT_SETTINGS_BACKUP'
backup_root="${ASB_BACKUP_ROOT:-$HOME/.agent_settings_backups}"
existing_backup_repo=""

if [[ -d "$backup_root" ]]; then
  existing_backup_repo="$(find "$backup_root" -mindepth 2 -maxdepth 2 -name .git -print -quit 2>/dev/null || true)"
fi

if [[ -n "$existing_backup_repo" ]]; then
  echo "ASB backup history already exists at $backup_root" >&2
else
  if asb backup; then
    echo "ASB initial backup created at $backup_root" >&2
  else
    echo "WARN: ASB initial backup failed; continuing without a seeded backup repo" >&2
  fi
fi

cron_status="$(asb schedule --status --cron 2>&1 || true)"
systemd_status="$(asb schedule --status --systemd 2>&1 || true)"
cron_missing=false
systemd_missing=false

if printf '%s' "$cron_status" | grep -q "No cron schedule found"; then
  cron_missing=true
fi
if printf '%s' "$systemd_status" | grep -q "Systemd timer is not enabled"; then
  systemd_missing=true
fi

if [[ "$cron_missing" == "true" && "$systemd_missing" == "true" ]]; then
  if asb schedule --cron --interval daily >/dev/null 2>&1; then
    echo "ASB scheduled backups enabled via cron (daily)." >&2
  else
    echo "WARN: ASB scheduled backup setup failed; continuing without automation" >&2
  fi
fi

echo "ASB backup root: $backup_root" >&2
INSTALL_STACK_AGENT_SETTINGS_BACKUP
        then
            log_warn "stack.agent_settings_backup: install command failed: if [[ -d \"\$backup_root\" ]]; then"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.agent_settings_backup"; then
              log_error "stack.agent_settings_backup: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.agent_settings_backup" "install command failed: if [[ -d \"\$backup_root\" ]]; then"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.agent_settings_backup"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: asb version || asb help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_AGENT_SETTINGS_BACKUP'
asb version || asb help
INSTALL_STACK_AGENT_SETTINGS_BACKUP
        then
            log_warn "stack.agent_settings_backup: verify failed: asb version || asb help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.agent_settings_backup"; then
              log_error "stack.agent_settings_backup: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.agent_settings_backup" "verify failed: asb version || asb help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.agent_settings_backup"
            fi
            return 0
        fi
    fi

    log_success "stack.agent_settings_backup installed"
}

# Post-compaction reminder hook for Claude Code that forces an AGENTS.md re-read
acfs_generated_install_stack_pcr() {
    local module_id="stack.pcr"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.pcr (not selected)"
        return 0
    fi
    log_step "Installing stack.pcr"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: pre-install check: command -v claude >/dev/null 2>&1 (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_STACK_PCR_PRE_INSTALL_CHECK'
command -v claude >/dev/null 2>&1
INSTALL_STACK_PCR_PRE_INSTALL_CHECK
        then
            log_warn "stack.pcr: Skipping PCR - Claude Code not found"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.pcr"; then
              log_error "stack.pcr: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.pcr" "Skipping PCR - Claude Code not found"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.pcr"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.pcr"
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
                    local tool="pcr"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.pcr: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.pcr: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.pcr: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.pcr: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.pcr: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--yes' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.pcr: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.pcr: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.pcr: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.pcr: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.pcr: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.pcr"
                false
            fi
        }; then
            log_warn "stack.pcr: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.pcr"; then
              log_error "stack.pcr: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.pcr" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.pcr"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: test -x \"\$hook_script\" || exit 1 (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_PCR'
claude_settings_has_command_hook() {
  local settings_file="${1:-}"
  local command_pattern="${2:-}"
  local jq_bin=""

  [[ -n "$settings_file" && -n "$command_pattern" ]] || return 1
  [[ -f "$settings_file" && -s "$settings_file" ]] || return 1
  for jq_bin in /usr/bin/jq /bin/jq /usr/local/bin/jq /usr/local/sbin/jq /usr/sbin/jq /sbin/jq; do
    [[ -x "$jq_bin" ]] && break
  done
  [[ -x "$jq_bin" ]] || return 1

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

target_home="${TARGET_HOME:-$HOME}"
hook_script="$target_home/.local/bin/claude-post-compact-reminder"
settings="$target_home/.claude/settings.json"
alt_settings="$target_home/.config/claude/settings.json"
pcr_command_pattern='(^|[[:space:]/])claude-post-compact-reminder([[:space:]]|$)'

test -x "$hook_script" || exit 1

claude_settings_has_command_hook "$settings" "$pcr_command_pattern" ||
  claude_settings_has_command_hook "$alt_settings" "$pcr_command_pattern"
INSTALL_STACK_PCR
        then
            log_warn "stack.pcr: verify failed: test -x \"\$hook_script\" || exit 1"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.pcr"; then
              log_error "stack.pcr: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.pcr" "verify failed: test -x \"\$hook_script\" || exit 1"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.pcr"
            fi
            return 0
        fi
    fi

    log_success "stack.pcr installed"
}

# Durable, local-first, explainable memory for coding agents (ee)
acfs_generated_install_stack_eidetic_engine_cli() {
    local module_id="stack.eidetic_engine_cli"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.eidetic_engine_cli (not selected)"
        return 0
    fi
    log_step "Installing stack.eidetic_engine_cli"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.eidetic_engine_cli"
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
                    local tool="ee"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.eidetic_engine_cli: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.eidetic_engine_cli: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.eidetic_engine_cli: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.eidetic_engine_cli: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.eidetic_engine_cli: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.eidetic_engine_cli: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.eidetic_engine_cli: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.eidetic_engine_cli: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.eidetic_engine_cli: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.eidetic_engine_cli: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.eidetic_engine_cli"
                false
            fi
        }; then
            log_warn "stack.eidetic_engine_cli: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.eidetic_engine_cli"; then
              log_error "stack.eidetic_engine_cli: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.eidetic_engine_cli" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.eidetic_engine_cli"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: ee --version || ee --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_EIDETIC_ENGINE_CLI'
ee --version || ee --help
INSTALL_STACK_EIDETIC_ENGINE_CLI
        then
            log_warn "stack.eidetic_engine_cli: verify failed: ee --version || ee --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.eidetic_engine_cli"; then
              log_error "stack.eidetic_engine_cli: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.eidetic_engine_cli" "verify failed: ee --version || ee --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.eidetic_engine_cli"
            fi
            return 0
        fi
    fi

    log_success "stack.eidetic_engine_cli installed"
}

# Pure-Rust Markdown engine rendering self-contained HTML and tagged PDF (fmd)
acfs_generated_install_stack_franken_markdown() {
    local module_id="stack.franken_markdown"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.franken_markdown (not selected)"
        return 0
    fi
    log_step "Installing stack.franken_markdown"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.franken_markdown"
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
                    local tool="fmd"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.franken_markdown: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.franken_markdown: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.franken_markdown: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.franken_markdown: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.franken_markdown: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.franken_markdown: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.franken_markdown: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.franken_markdown: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.franken_markdown: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.franken_markdown: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.franken_markdown"
                false
            fi
        }; then
            log_warn "stack.franken_markdown: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.franken_markdown"; then
              log_error "stack.franken_markdown: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.franken_markdown" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.franken_markdown"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: fmd --version || fmd --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_FRANKEN_MARKDOWN'
fmd --version || fmd --help
INSTALL_STACK_FRANKEN_MARKDOWN
        then
            log_warn "stack.franken_markdown: verify failed: fmd --version || fmd --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.franken_markdown"; then
              log_error "stack.franken_markdown: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.franken_markdown" "verify failed: fmd --version || fmd --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.franken_markdown"
            fi
            return 0
        fi
    fi

    log_success "stack.franken_markdown installed"
}

# Native single-binary Rust port of the Pi coding agent (pi)
acfs_generated_install_stack_pi_agent_rust() {
    local module_id="stack.pi_agent_rust"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.pi_agent_rust (not selected)"
        return 0
    fi
    log_step "Installing stack.pi_agent_rust"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.pi_agent_rust"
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
                    local tool="pi"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.pi_agent_rust: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.pi_agent_rust: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.pi_agent_rust: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.pi_agent_rust: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.pi_agent_rust: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--yes' '--easy-mode' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.pi_agent_rust: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.pi_agent_rust: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.pi_agent_rust: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.pi_agent_rust: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.pi_agent_rust: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.pi_agent_rust"
                false
            fi
        }; then
            log_warn "stack.pi_agent_rust: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.pi_agent_rust"; then
              log_error "stack.pi_agent_rust: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.pi_agent_rust" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.pi_agent_rust"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: pi --version || pi --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_PI_AGENT_RUST'
pi --version || pi --help
INSTALL_STACK_PI_AGENT_RUST
        then
            log_warn "stack.pi_agent_rust: verify failed: pi --version || pi --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.pi_agent_rust"; then
              log_error "stack.pi_agent_rust: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.pi_agent_rust" "verify failed: pi --version || pi --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.pi_agent_rust"
            fi
            return 0
        fi
    fi

    log_success "stack.pi_agent_rust installed"
}

# Recover crashed coding-agent sessions after a hard power cut (pfr)
acfs_generated_install_stack_power_failure_resumer() {
    local module_id="stack.power_failure_resumer"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping stack.power_failure_resumer (not selected)"
        return 0
    fi
    log_step "Installing stack.power_failure_resumer"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: stack.power_failure_resumer"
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
                    local tool="pfr"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "stack.power_failure_resumer: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "stack.power_failure_resumer: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "stack.power_failure_resumer: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "stack.power_failure_resumer: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "stack.power_failure_resumer: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode' '--install-skill' < /dev/null; then
                            install_success=true
                        else
                            log_error "stack.power_failure_resumer: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "stack.power_failure_resumer: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "stack.power_failure_resumer: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "stack.power_failure_resumer: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "stack.power_failure_resumer: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for stack.power_failure_resumer"
                false
            fi
        }; then
            log_warn "stack.power_failure_resumer: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.power_failure_resumer"; then
              log_error "stack.power_failure_resumer: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.power_failure_resumer" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.power_failure_resumer"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: command -v pfr (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_STACK_POWER_FAILURE_RESUMER'
command -v pfr
INSTALL_STACK_POWER_FAILURE_RESUMER
        then
            log_warn "stack.power_failure_resumer: verify failed: command -v pfr"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "stack.power_failure_resumer"; then
              log_error "stack.power_failure_resumer: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "stack.power_failure_resumer" "verify failed: command -v pfr"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "stack.power_failure_resumer"
            fi
            return 0
        fi
    fi

    log_success "stack.power_failure_resumer installed"
}

# Category scripts are source-only libraries.
