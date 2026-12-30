#!/bin/bash -p
# shellcheck disable=SC1090,SC1091
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    builtin printf '%s\n' 'ERROR: install_tools.sh is a source-only library; run install.sh --only <module-id>' >&2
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

# Category: tools
# Generated modules: 16

# Lazygit (apt or binary fallback)
acfs_generated_install_tools_lazygit() {
    local module_id="tools.lazygit"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping tools.lazygit (not selected)"
        return 0
    fi
    log_step "Installing tools.lazygit"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: if apt-get -o DPkg::Lock::Timeout=600 install -y lazygit; then (root)"
    else
        if ! run_as_root_shell <<'INSTALL_TOOLS_LAZYGIT'
if apt-get -o DPkg::Lock::Timeout=600 install -y lazygit; then
  exit 0
fi
# Fallback to the same reviewed release used by acfs update.
source "${ACFS_LIB_DIR:?}/security.sh"
LG_RELEASE=()
acfs_lazytui_release lazygit LG_RELEASE || exit 1
TMP_FILE="$(mktemp "${TMPDIR:-/tmp}/acfs_install.XXXXXX")"
trap 'rm -f "$TMP_FILE"' EXIT

acfs_curl -fsSL "${LG_RELEASE[1]}" -o "$TMP_FILE"
echo "${LG_RELEASE[2]} $TMP_FILE" | sha256sum -c - || { echo "Checksum failed"; rm "$TMP_FILE"; exit 1; }

tar -xzf "$TMP_FILE" -C /usr/local/bin lazygit
chmod +x /usr/local/bin/lazygit
rm "$TMP_FILE"
INSTALL_TOOLS_LAZYGIT
        then
            log_error "tools.lazygit: install command failed: if apt-get -o DPkg::Lock::Timeout=600 install -y lazygit; then"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: lazygit --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_TOOLS_LAZYGIT'
lazygit --version
INSTALL_TOOLS_LAZYGIT
        then
            log_error "tools.lazygit: verify failed: lazygit --version"
            return 1
        fi
    fi

    log_success "tools.lazygit installed"
}

# Lazydocker (binary install)
acfs_generated_install_tools_lazydocker() {
    local module_id="tools.lazydocker"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping tools.lazydocker (not selected)"
        return 0
    fi
    log_step "Installing tools.lazydocker"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: source \"\${ACFS_LIB_DIR:?}/security.sh\" (root)"
    else
        if ! run_as_root_shell <<'INSTALL_TOOLS_LAZYDOCKER'
source "${ACFS_LIB_DIR:?}/security.sh"
LD_RELEASE=()
acfs_lazytui_release lazydocker LD_RELEASE || exit 1
TMP_FILE="$(mktemp "${TMPDIR:-/tmp}/acfs_install.XXXXXX")"
trap 'rm -f "$TMP_FILE"' EXIT

acfs_curl -fsSL "${LD_RELEASE[1]}" -o "$TMP_FILE"
echo "${LD_RELEASE[2]} $TMP_FILE" | sha256sum -c - || { echo "Checksum failed"; rm "$TMP_FILE"; exit 1; }

tar -xzf "$TMP_FILE" -C /usr/local/bin lazydocker
chmod +x /usr/local/bin/lazydocker
rm "$TMP_FILE"
INSTALL_TOOLS_LAZYDOCKER
        then
            log_error "tools.lazydocker: install command failed: source \"\${ACFS_LIB_DIR:?}/security.sh\""
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: lazydocker --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_TOOLS_LAZYDOCKER'
lazydocker --version
INSTALL_TOOLS_LAZYDOCKER
        then
            log_error "tools.lazydocker: verify failed: lazydocker --version"
            return 1
        fi
    fi

    log_success "tools.lazydocker installed"
}

# Atuin CLI with guarded agent-safe shim
acfs_generated_install_tools_atuin() {
    local module_id="tools.atuin"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping tools.atuin (not selected)"
        return 0
    fi
    log_step "Installing tools.atuin"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: tools.atuin"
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
                    local tool="atuin"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "tools.atuin: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "tools.atuin: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "tools.atuin: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "tools.atuin: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "tools.atuin: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'env' 'ATUIN_NO_MODIFY_PATH=1' 'sh' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "tools.atuin: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "tools.atuin: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "tools.atuin: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "tools.atuin: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "tools.atuin: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for tools.atuin"
                false
            fi
        }; then
            log_error "tools.atuin: verified installer failed"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: install Atuin guard wrapper (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_TOOLS_ATUIN'
# acfs-summary: install Atuin guard wrapper
real_bin="$HOME/.atuin/bin/atuin"
primary_dir="${ACFS_BIN_DIR:-$HOME/.local/bin}"
fallback_dir="$HOME/.local/bin"

write_atuin_guard_wrapper() {
  local wrapper_path="${1:-}"
  local real_bin_path="${2:-}"
  local real_bin_q=""
  local backup_path=""

  [[ -n "$wrapper_path" && -n "$real_bin_path" && -x "$real_bin_path" ]] || return 1
  printf -v real_bin_q "%q" "$real_bin_path"

  if [[ -e "$wrapper_path" || -L "$wrapper_path" ]]; then
    if [[ ! -L "$wrapper_path" ]] && grep -Fq "agent hook integration disabled by ACFS" "$wrapper_path" 2>/dev/null; then
      :
    else
      backup_path="${wrapper_path}.acfs-backup.$(date +%s).$$"
      mv "$wrapper_path" "$backup_path" 2>/dev/null || return 1
    fi
  fi

  {
    cat <<\ATUIN_ACFS_WRAPPER_HEAD
#!/usr/bin/env bash
set -euo pipefail

real_atuin_bin="${ATUIN_REAL_BIN:-}"
if [[ -z "$real_atuin_bin" ]]; then
ATUIN_ACFS_WRAPPER_HEAD
    printf "    real_atuin_bin=%s\n" "$real_bin_q"
    cat <<\ATUIN_ACFS_WRAPPER_TAIL
fi

if [[ ! -x "$real_atuin_bin" ]]; then
    echo "atuin wrapper: real atuin binary not found at $real_atuin_bin" >&2
    exit 127
fi

if [[ "${1:-}" == "hook" ]]; then
    # atuin wrapper: agent hook integration disabled by ACFS
    # Drain retained hook payloads so stale agent processes do not see EPIPE.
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
  } > "$wrapper_path"
  chmod 0755 "$wrapper_path"
}

for dir in "$primary_dir" "$fallback_dir"; do
  [[ -n "$dir" ]] || continue
  mkdir -p "$dir"
  write_atuin_guard_wrapper "$dir/atuin" "$real_bin"
  [[ "$fallback_dir" != "$primary_dir" ]] || break
done
INSTALL_TOOLS_ATUIN
        then
            log_error "tools.atuin: install command failed: install Atuin guard wrapper"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: ~/.atuin/bin/atuin --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_TOOLS_ATUIN'
~/.atuin/bin/atuin --version
INSTALL_TOOLS_ATUIN
        then
            log_error "tools.atuin: verify failed: ~/.atuin/bin/atuin --version"
            return 1
        fi
    fi

    log_success "tools.atuin installed"
}

# Zoxide (better cd)
acfs_generated_install_tools_zoxide() {
    local module_id="tools.zoxide"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping tools.zoxide (not selected)"
        return 0
    fi
    log_step "Installing tools.zoxide"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: tools.zoxide"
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
                    local tool="zoxide"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "tools.zoxide: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "tools.zoxide: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "tools.zoxide: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "tools.zoxide: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "tools.zoxide: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'sh' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "tools.zoxide: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "tools.zoxide: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "tools.zoxide: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "tools.zoxide: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "tools.zoxide: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for tools.zoxide"
                false
            fi
        }; then
            log_error "tools.zoxide: verified installer failed"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: command -v zoxide (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_TOOLS_ZOXIDE'
command -v zoxide
INSTALL_TOOLS_ZOXIDE
        then
            log_error "tools.zoxide: verify failed: command -v zoxide"
            return 1
        fi
    fi

    log_success "tools.zoxide installed"
}

# ast-grep (used by UBS for syntax-aware scanning)
acfs_generated_install_tools_ast_grep() {
    local module_id="tools.ast_grep"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping tools.ast_grep (not selected)"
        return 0
    fi
    log_step "Installing tools.ast_grep"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: install the reviewed ast-grep release, or compile it with Cargo (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_TOOLS_AST_GREP'
# acfs-summary: install the reviewed ast-grep release, or compile it with Cargo
source "${ACFS_LIB_DIR:-$HOME/.acfs/scripts/lib}/security.sh"
AG_RELEASE=()
if acfs_ast_grep_release AG_RELEASE \
  && bash -c "$(acfs_ast_grep_install_program)" acfs-ast-grep "$HOME/.cargo/bin" "${AG_RELEASE[@]}"; then
  exit 0
fi
~/.cargo/bin/cargo install ast-grep --locked --force
INSTALL_TOOLS_AST_GREP
        then
            log_error "tools.ast_grep: install command failed: install the reviewed ast-grep release, or compile it with Cargo"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: ast-grep --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_TOOLS_AST_GREP'
ast-grep --version
INSTALL_TOOLS_AST_GREP
        then
            log_error "tools.ast_grep: verify failed: ast-grep --version"
            return 1
        fi
    fi

    log_success "tools.ast_grep installed"
}

# HashiCorp Vault CLI
acfs_generated_install_tools_vault() {
    local module_id="tools.vault"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping tools.vault (not selected)"
        return 0
    fi
    log_step "Installing tools.vault"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: pre-install check: command -v apt-get >/dev/null 2>&1 && [[ \"\${ACFS_DISTRO_FAMILY:-ubuntu}\" != arch ]] (current)"
    else
        if ! run_as_current_shell <<'INSTALL_TOOLS_VAULT_PRE_INSTALL_CHECK'
command -v apt-get >/dev/null 2>&1 && [[ "${ACFS_DISTRO_FAMILY:-ubuntu}" != arch ]]
INSTALL_TOOLS_VAULT_PRE_INSTALL_CHECK
        then
            log_warn "tools.vault: installs from the HashiCorp apt repository on Debian/Ubuntu only. Install Vault with your package manager instead (Arch: sudo pacman -S --needed vault), then re-run"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "tools.vault"; then
              log_error "tools.vault: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "tools.vault" "installs from the HashiCorp apt repository on Debian/Ubuntu only. Install Vault with your package manager instead (Arch: sudo pacman -S --needed vault), then re-run"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "tools.vault"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: acfs_apt_module_install tools.vault (root)"
    else
        if ! run_as_root_shell <<'INSTALL_TOOLS_VAULT'
# Shared package installation and repair recipes from apt_modules.sh.
#!/usr/bin/env bash
# Source-only APT module installation and repair; caller supplies privileges.
_acfs_apt_system_binary() {
    local name="${1:-}" candidate="" version=""
    [[ "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9._+-]*$ ]] || return 2
    if [[ "$name" == timeout ]]; then
        for candidate in /usr/bin/gnutimeout /usr/bin/timeout /bin/timeout; do
            [[ -f "$candidate" && -x "$candidate" ]] || continue
            version="$("$candidate" --version 2>/dev/null)" || continue
            if [[ "$version" == 'timeout (GNU coreutils) '* ]]; then
                printf '%s\n' "$candidate"
                return 0
            fi
        done
        return 1
    fi
    for candidate in "/usr/bin/$name" "/bin/$name" "/usr/sbin/$name" "/sbin/$name"; do
        if [[ -f "$candidate" && -x "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}
_acfs_apt_command() {
    local binary=""
    binary="$(_acfs_apt_system_binary "$1")" || return 127
    shift
    "$binary" "$@"
}
_acfs_apt_probe_command() {
    local binary="" timeout_bin=""
    timeout_bin="$(_acfs_apt_system_binary timeout)" || return 2
    if [[ "$1" == /* ]]; then
        binary="$1"
        [[ -f "$binary" && -x "$binary" ]] || return 1
    else
        binary="$(_acfs_apt_system_binary "$1")" || return 1
    fi
    shift
    "$timeout_bin" --kill-after=5s 15s "$binary" "$@"
}
# 0 healthy, 1 missing/unhealthy, 2 unsupported; preserve external failure codes.
acfs_apt_module_probe() (
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
    unset APT_CONFIG BASH_ENV ENV
    local module="${1:-}" package="" status="" version="" code=0
    [[ $# -eq 1 ]] || return 2
    case "$module" in
        network.tailscale)
            _acfs_apt_probe_command tailscale version || return $?
            status="$(_acfs_apt_probe_command systemctl is-enabled tailscaled)" || code=$?
            if (( code == 0 )); then
                [[ -n "$status" ]] || return 2
                printf '%s\n' "$status"
                return 0
            fi
            # Probe errors are not permission to reinstall or enable a service.
            # Preserve explicitly masked services too.
            case "$code:$status" in
                1:disabled|1:not-found|4:not-found) return 1 ;;
                1:*|4:*) return 2 ;;
                *) return "$code" ;;
            esac
            ;;
        tools.vault) _acfs_apt_probe_command vault --version ;;
        cli.modern.minisign) _acfs_apt_probe_command minisign -v ;;
        db.postgres18)
            for package in postgresql-18 postgresql-client-18; do
                status="$(_acfs_apt_probe_command dpkg-query -W '-f=${db:Status-Status}' "$package")" || return $?
                [[ "$status" == installed ]] || return 1
            done
            version="$(_acfs_apt_probe_command /usr/lib/postgresql/18/bin/postgres --version)" || return $?
            [[ "$version" == 'postgres (PostgreSQL) 18.'* ]] || return 1
            version="$(_acfs_apt_probe_command /usr/lib/postgresql/18/bin/psql --version)" || return $?
            [[ "$version" == 'psql (PostgreSQL) 18.'* ]]
            ;;
        *) printf 'Unsupported APT module: %s\n' "$module" >&2; return 2 ;;
    esac
)
# Keep custom repository configuration intact.
_acfs_apt_check_repository() {
    local key="$1" source="$2" expected="$3" path="" links="" actual=""
    for path in /etc/apt "${key%/*}" "${source%/*}" "$key" "$source"; do
        if [[ -L "$path" ]]; then
            printf 'Refusing symlinked package repository path: %s\n' "$path" >&2
            return 1
        fi
    done
    for path in "$key" "$source"; do
        if [[ -e "$path" ]]; then
            [[ -f "$path" ]] || { printf 'Refusing non-regular repository file: %s\n' "$path" >&2; return 1; }
            links="$(_acfs_apt_command stat -c %h "$path")" || return $?
            [[ "$links" == 1 ]] || { printf 'Refusing linked repository file: %s\n' "$path" >&2; return 1; }
        fi
    done
    if [[ -e "$source" ]]; then
        actual="$(_acfs_apt_command cat "$source")" || return $?
        if [[ "$actual" != "$expected" ]]; then
            printf 'Existing %s differs from this release\047s repository; review it before retrying.\n' "$source" >&2
            return 1
        fi
    fi
}
# A new server has no /root/.gnupg, and without these options gpg stops there
# instead of reading the key.
_acfs_apt_check_key() {
    _acfs_apt_probe_command gpg --batch --no-options --no-keyring --trust-model always --show-keys "$1" >/dev/null
}
# Stage complete metadata; retain failed staging for diagnosis.
_acfs_apt_prepare_repository() {
    local key="$1" source="$2" expected="$3" key_url="$4" format="$5" mode="${6:-install}"
    local temporary="" retained="" need_key=false key_status=0
    _acfs_apt_check_repository "$key" "$source" "$expected" || return $?
    _acfs_apt_command install -d -m 0755 "${key%/*}" "${source%/*}" || return $?
    if [[ ! -s "$key" ]]; then
        need_key=true
    elif [[ "$mode" == repair ]]; then
        _acfs_apt_check_key "$key" 2>/dev/null || key_status=$?
        case "$key_status" in
            0) ;;
            2) need_key=true ;;
            *) return "$key_status" ;;
        esac
    fi
    if [[ "$need_key" == true ]]; then
        temporary="$(_acfs_apt_command mktemp "${key%/*}/.acfs-key.XXXXXX")" || return $?
        if [[ "$format" == armored ]]; then
            _acfs_apt_command curl -q --proto '=https' --proto-redir '=https' -fsSL \
                --connect-timeout 15 --max-time 60 "$key_url" \
                | _acfs_apt_command gpg --batch --dearmor > "$temporary" || return $?
        else
            _acfs_apt_command curl -q --proto '=https' --proto-redir '=https' -fsSL \
                --connect-timeout 15 --max-time 60 "$key_url" > "$temporary" || return $?
        fi
        [[ -s "$temporary" ]] || { printf 'Repository key download was empty.\n' >&2; return 1; }
        _acfs_apt_check_key "$temporary" || return $?
        _acfs_apt_command chmod 0644 "$temporary" || return $?
        # Repair a truncated managed key only after validating its replacement.
        # Retain the previous bytes; valid existing keys are never replaced.
        if [[ -e "$key" && "$mode" == repair ]]; then
            retained="$(_acfs_apt_command mktemp -d "${key%/*}/.acfs-key-retained.XXXXXX")" || return $?
            _acfs_apt_command mv -nT "$key" "$retained/original.gpg" || return $?
            [[ ! -e "$key" && ! -L "$key" ]] || return 1
            printf 'Previous incomplete repository key retained at %s\n' "$retained/original.gpg" >&2
        fi
        _acfs_apt_command mv -T "$temporary" "$key" || return $?
    fi
    if [[ ! -e "$source" ]]; then
        temporary="$(_acfs_apt_command mktemp "${source%/*}/.acfs-source.XXXXXX")" || return $?
        printf '%s\n' "$expected" > "$temporary" || return $?
        _acfs_apt_command chmod 0644 "$temporary" || return $?
        _acfs_apt_command mv -T "$temporary" "$source" || return $?
    fi
}
# Ubuntu 22.04 has no minisign package. 24.04's needs only libraries 22.04 has,
# and Ubuntu signs both archives with the same key. Its package list goes to a
# temporary folder, so everything else keeps coming from 22.04.
_acfs_apt_install_noble_minisign() (
    local ID="" VERSION_ID="" architecture="" mirror="" work="" package=""
    local key=/usr/share/keyrings/ubuntu-archive-keyring.gpg
    local -a noble=()
    # shellcheck source=/dev/null
    . /etc/os-release || return $?
    if [[ "$ID:$VERSION_ID" != ubuntu:22.04 ]]; then
        printf 'The package lists of this system have no minisign package.\n' >&2
        return 1
    fi
    architecture="$(_acfs_apt_command dpkg --print-architecture)" || return $?
    case "$architecture" in
        amd64) mirror=http://archive.ubuntu.com/ubuntu ;;
        arm64) mirror=http://ports.ubuntu.com/ubuntu-ports ;;
        *) printf 'No minisign package for %s.\n' "$architecture" >&2; return 1 ;;
    esac
    umask 022
    work="$(_acfs_apt_command mktemp -d)" || return $?
    trap '_acfs_apt_command rm -rf -- "$work"' EXIT
    # apt downloads as its own user, who must be able to reach the folder.
    _acfs_apt_command chmod 0755 "$work" || return $?
    _acfs_apt_command mkdir -p "$work/lists/partial" "$work/cache/archives/partial" || return $?
    printf 'deb [signed-by=%s] %s noble universe\n' "$key" "$mirror" > "$work/sources.list" || return $?
    noble=(-o "Dir::Etc::SourceList=$work/sources.list" -o Dir::Etc::SourceParts=-
        -o "Dir::State::Lists=$work/lists" -o "Dir::Cache=$work/cache" -o Acquire::Languages=none
        -o Acquire::Retries=3)
    _acfs_apt_command apt-get "${noble[@]}" -o APT::Update::Error-Mode=any update || return $?
    cd -- "$work" || return $?
    _acfs_apt_command apt-get "${noble[@]}" download minisign || return $?
    for package in "$work"/minisign_*.deb; do
        [[ -f "$package" ]] || break
        _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y "$package"
        return
    done
    printf 'Ubuntu 24.04 minisign package was not downloaded.\n' >&2
    return 1
)
acfs_apt_module_install() (
    # if/! callers suppress errexit: explicitly check every step.
    set -o pipefail
    umask 077
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
    unset APT_CONFIG BASH_ENV ENV
    local module="${1:-}" mode="${2:-install}" codename="" architecture="" inventory=""
    local source="" key="" url="" use_pgdg=false package=""
    local -a reinstall=() no_remove=() packages=()
    [[ $# -ge 1 && $# -le 2 ]] || return 2
    case "$mode" in
        install) ;;
        repair) reinstall=(--reinstall); no_remove=(--no-remove) ;;
        *) printf 'Unknown APT module operation: %s\n' "$mode" >&2; return 2 ;;
    esac
    case "$module" in network.tailscale|tools.vault|db.postgres18|cli.modern.minisign|utils.mdwb) ;; *) return 2 ;; esac
    if [[ "${ACFS_DISTRO_FAMILY:-ubuntu}" == arch ]] || ! _acfs_apt_system_binary apt-get >/dev/null; then
        printf 'This module requires the Ubuntu/Debian APT installation path: %s\n' "$module" >&2
        return 2
    fi
    case "$module" in
        network.tailscale)
            codename="$(_acfs_apt_command lsb_release -cs 2>/dev/null)" || codename=jammy
            case "$codename" in oracular|plucky|questing) codename=noble ;; esac
            [[ "$codename" =~ ^[a-z][a-z0-9-]*$ ]] || return 2
            key=/usr/share/keyrings/tailscale-archive-keyring.gpg
            source=/etc/apt/sources.list.d/tailscale.list
            url="https://pkgs.tailscale.com/stable/ubuntu/${codename}.noarmor.gpg"
            _acfs_apt_prepare_repository "$key" "$source" \
                "deb [signed-by=$key] https://pkgs.tailscale.com/stable/ubuntu $codename main" "$url" binary "$mode" || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 "${no_remove[@]}" install -y "${reinstall[@]}" tailscale || return $?
            _acfs_apt_command systemctl enable tailscaled
            ;;
        tools.vault)
            codename="$(_acfs_apt_command lsb_release -cs 2>/dev/null)" || codename=noble
            architecture="$(_acfs_apt_command dpkg --print-architecture 2>/dev/null)" || architecture=amd64
            [[ "$codename" =~ ^[a-z][a-z0-9-]*$ && "$architecture" =~ ^[a-z0-9][a-z0-9-]*$ ]] || return 2
            inventory="$(_acfs_apt_command curl -q --proto '=https' --proto-redir '=https' -fsSL \
                --connect-timeout 15 --max-time 60 \
                "https://apt.releases.hashicorp.com/dists/${codename}/main/binary-${architecture}/Packages" 2>/dev/null)" || inventory=""
            if [[ $'\n'"$inventory"$'\n' != *$'\nPackage: vault\n'* ]]; then
                codename=noble
            fi
            key=/usr/share/keyrings/hashicorp-archive-keyring.gpg
            source=/etc/apt/sources.list.d/hashicorp.list
            _acfs_apt_prepare_repository "$key" "$source" \
                "deb [signed-by=$key] https://apt.releases.hashicorp.com $codename main" \
                https://apt.releases.hashicorp.com/gpg armored "$mode" || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 "${no_remove[@]}" install -y "${reinstall[@]}" vault
            ;;
        cli.modern.minisign)
            if _acfs_apt_command apt-cache show minisign >/dev/null 2>&1; then
                _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 "${no_remove[@]}" install -y "${reinstall[@]}" minisign
            else
                _acfs_apt_install_noble_minisign
            fi
            ;;
        utils.mdwb)
            # What mdwb's installer checks for, then all that Playwright lists for
            # Chromium: with one missing, both would call sudo. Ubuntu 24.04
            # added "t64" to some of the names.
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            inventory="$(_acfs_apt_command apt-cache pkgnames lib)" || return $?
            for package in git libatomic1 tesseract-ocr xvfb \
                fonts-freefont-ttf fonts-ipafont-gothic fonts-liberation fonts-noto-color-emoji \
                fonts-tlwg-loma-otf fonts-unifont fonts-wqy-zenhei xfonts-cyrillic xfonts-scalable \
                libasound2 libatk-bridge2.0-0 libatk1.0-0 libatspi2.0-0 libcairo2 libcups2 libdbus-1-3 \
                libdrm2 libfontconfig1 libfreetype6 libgbm1 libglib2.0-0 libnspr4 libnss3 libpango-1.0-0 \
                libwayland-client0 libx11-6 libxcb1 libxcomposite1 libxdamage1 libxext6 libxfixes3 \
                libxkbcommon0 libxrandr2; do
                [[ $'\n'"$inventory"$'\n' != *$'\n'"${package}t64"$'\n'* ]] || package+=t64
                packages+=("$package")
            done
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y --no-install-recommends \
                "${reinstall[@]}" "${packages[@]}"
            ;;
        db.postgres18)
            local ID="" VERSION_ID="" VERSION_CODENAME=""
            # shellcheck source=/dev/null
            . /etc/os-release || return $?
            case "$ID:$VERSION_ID:$VERSION_CODENAME" in
                ubuntu:26.04:resolute) ;;
                ubuntu:24.04:noble|ubuntu:22.04:jammy) use_pgdg=true ;;
                *) printf '%s\n' 'PostgreSQL 18 requires Ubuntu 22.04, 24.04 or 26.04 LTS; complete the OS upgrade first.' >&2; return 2 ;;
            esac
            if [[ "$use_pgdg" == true ]]; then
                key=/etc/apt/keyrings/postgresql.gpg
                source=/etc/apt/sources.list.d/pgdg.list
                _acfs_apt_prepare_repository "$key" "$source" \
                    "deb [signed-by=$key] https://apt.postgresql.org/pub/repos/apt ${VERSION_CODENAME}-pgdg main" \
                    https://www.postgresql.org/media/keys/ACCC4CF8.asc armored "$mode" || return $?
            fi
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y \
                "${reinstall[@]}" postgresql-18 postgresql-client-18
            ;;
    esac
)

acfs_apt_module_install tools.vault
INSTALL_TOOLS_VAULT
        then
            log_warn "tools.vault: install command failed: acfs_apt_module_install tools.vault"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "tools.vault"; then
              log_error "tools.vault: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "tools.vault" "install command failed: acfs_apt_module_install tools.vault"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "tools.vault"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: vault --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_TOOLS_VAULT'
vault --version
INSTALL_TOOLS_VAULT
        then
            log_warn "tools.vault: verify failed: vault --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "tools.vault"; then
              log_error "tools.vault: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "tools.vault" "verify failed: vault --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "tools.vault"
            fi
            return 0
        fi
    fi

    log_success "tools.vault installed"
}

# Get Image from Internet Link - download cloud images for visual debugging
acfs_generated_install_utils_giil() {
    local module_id="utils.giil"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping utils.giil (not selected)"
        return 0
    fi
    log_step "Installing utils.giil"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: utils.giil"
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
                    local tool="giil"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "utils.giil: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "utils.giil: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "utils.giil: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "utils.giil: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "utils.giil: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "utils.giil: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "utils.giil: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "utils.giil: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "utils.giil: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "utils.giil: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for utils.giil"
                false
            fi
        }; then
            log_warn "utils.giil: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.giil"; then
              log_error "utils.giil: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.giil" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.giil"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: giil --help || giil --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_GIIL'
giil --help || giil --version
INSTALL_UTILS_GIIL
        then
            log_warn "utils.giil: verify failed: giil --help || giil --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.giil"; then
              log_error "utils.giil: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.giil" "verify failed: giil --help || giil --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.giil"
            fi
            return 0
        fi
    fi

    log_success "utils.giil installed"
}

# Chat Shared Conversation to File - convert AI share links to Markdown/HTML
acfs_generated_install_utils_csctf() {
    local module_id="utils.csctf"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping utils.csctf (not selected)"
        return 0
    fi
    log_step "Installing utils.csctf"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: utils.csctf"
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
                    local tool="csctf"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "utils.csctf: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "utils.csctf: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "utils.csctf: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "utils.csctf: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "utils.csctf: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "utils.csctf: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "utils.csctf: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "utils.csctf: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "utils.csctf: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "utils.csctf: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for utils.csctf"
                false
            fi
        }; then
            log_warn "utils.csctf: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.csctf"; then
              log_error "utils.csctf: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.csctf" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.csctf"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: csctf --help || csctf --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_CSCTF'
csctf --help || csctf --version
INSTALL_UTILS_CSCTF
        then
            log_warn "utils.csctf: verify failed: csctf --help || csctf --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.csctf"; then
              log_error "utils.csctf: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.csctf" "verify failed: csctf --help || csctf --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.csctf"
            fi
            return 0
        fi
    fi

    log_success "utils.csctf installed"
}

# xf - Ultra-fast X/Twitter archive search with Tantivy
acfs_generated_install_utils_xf() {
    local module_id="utils.xf"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping utils.xf (not selected)"
        return 0
    fi
    log_step "Installing utils.xf"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: utils.xf"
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
                    local tool="xf"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "utils.xf: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "utils.xf: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "utils.xf: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "utils.xf: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "utils.xf: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode' < /dev/null; then
                            install_success=true
                        else
                            log_error "utils.xf: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "utils.xf: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "utils.xf: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "utils.xf: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "utils.xf: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for utils.xf"
                false
            fi
        }; then
            log_warn "utils.xf: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.xf"; then
              log_error "utils.xf: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.xf" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.xf"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: xf --help || xf --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_XF'
xf --help || xf --version
INSTALL_UTILS_XF
        then
            log_warn "utils.xf: verify failed: xf --help || xf --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.xf"; then
              log_error "utils.xf: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.xf" "verify failed: xf --help || xf --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.xf"
            fi
            return 0
        fi
    fi

    log_success "utils.xf installed"
}

# toon_rust (toon) - Token-optimized notation format for LLM context efficiency
acfs_generated_install_utils_toon_rust() {
    local module_id="utils.toon_rust"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping utils.toon_rust (not selected)"
        return 0
    fi
    log_step "Installing utils.toon_rust"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: utils.toon_rust"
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
                    local tool="tru"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "utils.toon_rust: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "utils.toon_rust: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "utils.toon_rust: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "utils.toon_rust: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "utils.toon_rust: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "utils.toon_rust: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "utils.toon_rust: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "utils.toon_rust: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "utils.toon_rust: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "utils.toon_rust: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for utils.toon_rust"
                false
            fi
        }; then
            log_warn "utils.toon_rust: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.toon_rust"; then
              log_error "utils.toon_rust: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.toon_rust" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.toon_rust"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: toon --help || toon --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_TOON_RUST'
toon --help || toon --version
INSTALL_UTILS_TOON_RUST
        then
            log_warn "utils.toon_rust: verify failed: toon --help || toon --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.toon_rust"; then
              log_error "utils.toon_rust: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.toon_rust" "verify failed: toon --help || toon --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.toon_rust"
            fi
            return 0
        fi
    fi

    log_success "utils.toon_rust installed"
}

# rano - Network observer that attributes AI CLI sockets to processes and providers
acfs_generated_install_utils_rano() {
    local module_id="utils.rano"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping utils.rano (not selected)"
        return 0
    fi
    log_step "Installing utils.rano"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: utils.rano"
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
                    local tool="rano"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "utils.rano: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "utils.rano: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "utils.rano: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "utils.rano: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "utils.rano: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "utils.rano: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "utils.rano: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "utils.rano: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "utils.rano: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "utils.rano: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for utils.rano"
                false
            fi
        }; then
            log_warn "utils.rano: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.rano"; then
              log_error "utils.rano: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.rano" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.rano"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: rano --help || rano --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_RANO'
rano --help || rano --version
INSTALL_UTILS_RANO
        then
            log_warn "utils.rano: verify failed: rano --help || rano --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.rano"; then
              log_error "utils.rano: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.rano" "verify failed: rano --help || rano --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.rano"
            fi
            return 0
        fi
    fi

    log_success "utils.rano installed"
}

# markdown_web_browser (mdwb) - Convert websites to Markdown for LLM consumption
acfs_generated_install_utils_mdwb() {
    local module_id="utils.mdwb"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping utils.mdwb (not selected)"
        return 0
    fi
    log_step "Installing utils.mdwb"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: [[ \"\${ACFS_DISTRO_FAMILY:-ubuntu}\" == arch ]] || acfs_apt_module_install utils.mdwb (root)"
    else
        if ! run_as_root_shell <<'INSTALL_UTILS_MDWB'
# Shared package installation and repair recipes from apt_modules.sh.
#!/usr/bin/env bash
# Source-only APT module installation and repair; caller supplies privileges.
_acfs_apt_system_binary() {
    local name="${1:-}" candidate="" version=""
    [[ "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9._+-]*$ ]] || return 2
    if [[ "$name" == timeout ]]; then
        for candidate in /usr/bin/gnutimeout /usr/bin/timeout /bin/timeout; do
            [[ -f "$candidate" && -x "$candidate" ]] || continue
            version="$("$candidate" --version 2>/dev/null)" || continue
            if [[ "$version" == 'timeout (GNU coreutils) '* ]]; then
                printf '%s\n' "$candidate"
                return 0
            fi
        done
        return 1
    fi
    for candidate in "/usr/bin/$name" "/bin/$name" "/usr/sbin/$name" "/sbin/$name"; do
        if [[ -f "$candidate" && -x "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}
_acfs_apt_command() {
    local binary=""
    binary="$(_acfs_apt_system_binary "$1")" || return 127
    shift
    "$binary" "$@"
}
_acfs_apt_probe_command() {
    local binary="" timeout_bin=""
    timeout_bin="$(_acfs_apt_system_binary timeout)" || return 2
    if [[ "$1" == /* ]]; then
        binary="$1"
        [[ -f "$binary" && -x "$binary" ]] || return 1
    else
        binary="$(_acfs_apt_system_binary "$1")" || return 1
    fi
    shift
    "$timeout_bin" --kill-after=5s 15s "$binary" "$@"
}
# 0 healthy, 1 missing/unhealthy, 2 unsupported; preserve external failure codes.
acfs_apt_module_probe() (
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
    unset APT_CONFIG BASH_ENV ENV
    local module="${1:-}" package="" status="" version="" code=0
    [[ $# -eq 1 ]] || return 2
    case "$module" in
        network.tailscale)
            _acfs_apt_probe_command tailscale version || return $?
            status="$(_acfs_apt_probe_command systemctl is-enabled tailscaled)" || code=$?
            if (( code == 0 )); then
                [[ -n "$status" ]] || return 2
                printf '%s\n' "$status"
                return 0
            fi
            # Probe errors are not permission to reinstall or enable a service.
            # Preserve explicitly masked services too.
            case "$code:$status" in
                1:disabled|1:not-found|4:not-found) return 1 ;;
                1:*|4:*) return 2 ;;
                *) return "$code" ;;
            esac
            ;;
        tools.vault) _acfs_apt_probe_command vault --version ;;
        cli.modern.minisign) _acfs_apt_probe_command minisign -v ;;
        db.postgres18)
            for package in postgresql-18 postgresql-client-18; do
                status="$(_acfs_apt_probe_command dpkg-query -W '-f=${db:Status-Status}' "$package")" || return $?
                [[ "$status" == installed ]] || return 1
            done
            version="$(_acfs_apt_probe_command /usr/lib/postgresql/18/bin/postgres --version)" || return $?
            [[ "$version" == 'postgres (PostgreSQL) 18.'* ]] || return 1
            version="$(_acfs_apt_probe_command /usr/lib/postgresql/18/bin/psql --version)" || return $?
            [[ "$version" == 'psql (PostgreSQL) 18.'* ]]
            ;;
        *) printf 'Unsupported APT module: %s\n' "$module" >&2; return 2 ;;
    esac
)
# Keep custom repository configuration intact.
_acfs_apt_check_repository() {
    local key="$1" source="$2" expected="$3" path="" links="" actual=""
    for path in /etc/apt "${key%/*}" "${source%/*}" "$key" "$source"; do
        if [[ -L "$path" ]]; then
            printf 'Refusing symlinked package repository path: %s\n' "$path" >&2
            return 1
        fi
    done
    for path in "$key" "$source"; do
        if [[ -e "$path" ]]; then
            [[ -f "$path" ]] || { printf 'Refusing non-regular repository file: %s\n' "$path" >&2; return 1; }
            links="$(_acfs_apt_command stat -c %h "$path")" || return $?
            [[ "$links" == 1 ]] || { printf 'Refusing linked repository file: %s\n' "$path" >&2; return 1; }
        fi
    done
    if [[ -e "$source" ]]; then
        actual="$(_acfs_apt_command cat "$source")" || return $?
        if [[ "$actual" != "$expected" ]]; then
            printf 'Existing %s differs from this release\047s repository; review it before retrying.\n' "$source" >&2
            return 1
        fi
    fi
}
# A new server has no /root/.gnupg, and without these options gpg stops there
# instead of reading the key.
_acfs_apt_check_key() {
    _acfs_apt_probe_command gpg --batch --no-options --no-keyring --trust-model always --show-keys "$1" >/dev/null
}
# Stage complete metadata; retain failed staging for diagnosis.
_acfs_apt_prepare_repository() {
    local key="$1" source="$2" expected="$3" key_url="$4" format="$5" mode="${6:-install}"
    local temporary="" retained="" need_key=false key_status=0
    _acfs_apt_check_repository "$key" "$source" "$expected" || return $?
    _acfs_apt_command install -d -m 0755 "${key%/*}" "${source%/*}" || return $?
    if [[ ! -s "$key" ]]; then
        need_key=true
    elif [[ "$mode" == repair ]]; then
        _acfs_apt_check_key "$key" 2>/dev/null || key_status=$?
        case "$key_status" in
            0) ;;
            2) need_key=true ;;
            *) return "$key_status" ;;
        esac
    fi
    if [[ "$need_key" == true ]]; then
        temporary="$(_acfs_apt_command mktemp "${key%/*}/.acfs-key.XXXXXX")" || return $?
        if [[ "$format" == armored ]]; then
            _acfs_apt_command curl -q --proto '=https' --proto-redir '=https' -fsSL \
                --connect-timeout 15 --max-time 60 "$key_url" \
                | _acfs_apt_command gpg --batch --dearmor > "$temporary" || return $?
        else
            _acfs_apt_command curl -q --proto '=https' --proto-redir '=https' -fsSL \
                --connect-timeout 15 --max-time 60 "$key_url" > "$temporary" || return $?
        fi
        [[ -s "$temporary" ]] || { printf 'Repository key download was empty.\n' >&2; return 1; }
        _acfs_apt_check_key "$temporary" || return $?
        _acfs_apt_command chmod 0644 "$temporary" || return $?
        # Repair a truncated managed key only after validating its replacement.
        # Retain the previous bytes; valid existing keys are never replaced.
        if [[ -e "$key" && "$mode" == repair ]]; then
            retained="$(_acfs_apt_command mktemp -d "${key%/*}/.acfs-key-retained.XXXXXX")" || return $?
            _acfs_apt_command mv -nT "$key" "$retained/original.gpg" || return $?
            [[ ! -e "$key" && ! -L "$key" ]] || return 1
            printf 'Previous incomplete repository key retained at %s\n' "$retained/original.gpg" >&2
        fi
        _acfs_apt_command mv -T "$temporary" "$key" || return $?
    fi
    if [[ ! -e "$source" ]]; then
        temporary="$(_acfs_apt_command mktemp "${source%/*}/.acfs-source.XXXXXX")" || return $?
        printf '%s\n' "$expected" > "$temporary" || return $?
        _acfs_apt_command chmod 0644 "$temporary" || return $?
        _acfs_apt_command mv -T "$temporary" "$source" || return $?
    fi
}
# Ubuntu 22.04 has no minisign package. 24.04's needs only libraries 22.04 has,
# and Ubuntu signs both archives with the same key. Its package list goes to a
# temporary folder, so everything else keeps coming from 22.04.
_acfs_apt_install_noble_minisign() (
    local ID="" VERSION_ID="" architecture="" mirror="" work="" package=""
    local key=/usr/share/keyrings/ubuntu-archive-keyring.gpg
    local -a noble=()
    # shellcheck source=/dev/null
    . /etc/os-release || return $?
    if [[ "$ID:$VERSION_ID" != ubuntu:22.04 ]]; then
        printf 'The package lists of this system have no minisign package.\n' >&2
        return 1
    fi
    architecture="$(_acfs_apt_command dpkg --print-architecture)" || return $?
    case "$architecture" in
        amd64) mirror=http://archive.ubuntu.com/ubuntu ;;
        arm64) mirror=http://ports.ubuntu.com/ubuntu-ports ;;
        *) printf 'No minisign package for %s.\n' "$architecture" >&2; return 1 ;;
    esac
    umask 022
    work="$(_acfs_apt_command mktemp -d)" || return $?
    trap '_acfs_apt_command rm -rf -- "$work"' EXIT
    # apt downloads as its own user, who must be able to reach the folder.
    _acfs_apt_command chmod 0755 "$work" || return $?
    _acfs_apt_command mkdir -p "$work/lists/partial" "$work/cache/archives/partial" || return $?
    printf 'deb [signed-by=%s] %s noble universe\n' "$key" "$mirror" > "$work/sources.list" || return $?
    noble=(-o "Dir::Etc::SourceList=$work/sources.list" -o Dir::Etc::SourceParts=-
        -o "Dir::State::Lists=$work/lists" -o "Dir::Cache=$work/cache" -o Acquire::Languages=none
        -o Acquire::Retries=3)
    _acfs_apt_command apt-get "${noble[@]}" -o APT::Update::Error-Mode=any update || return $?
    cd -- "$work" || return $?
    _acfs_apt_command apt-get "${noble[@]}" download minisign || return $?
    for package in "$work"/minisign_*.deb; do
        [[ -f "$package" ]] || break
        _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y "$package"
        return
    done
    printf 'Ubuntu 24.04 minisign package was not downloaded.\n' >&2
    return 1
)
acfs_apt_module_install() (
    # if/! callers suppress errexit: explicitly check every step.
    set -o pipefail
    umask 077
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
    unset APT_CONFIG BASH_ENV ENV
    local module="${1:-}" mode="${2:-install}" codename="" architecture="" inventory=""
    local source="" key="" url="" use_pgdg=false package=""
    local -a reinstall=() no_remove=() packages=()
    [[ $# -ge 1 && $# -le 2 ]] || return 2
    case "$mode" in
        install) ;;
        repair) reinstall=(--reinstall); no_remove=(--no-remove) ;;
        *) printf 'Unknown APT module operation: %s\n' "$mode" >&2; return 2 ;;
    esac
    case "$module" in network.tailscale|tools.vault|db.postgres18|cli.modern.minisign|utils.mdwb) ;; *) return 2 ;; esac
    if [[ "${ACFS_DISTRO_FAMILY:-ubuntu}" == arch ]] || ! _acfs_apt_system_binary apt-get >/dev/null; then
        printf 'This module requires the Ubuntu/Debian APT installation path: %s\n' "$module" >&2
        return 2
    fi
    case "$module" in
        network.tailscale)
            codename="$(_acfs_apt_command lsb_release -cs 2>/dev/null)" || codename=jammy
            case "$codename" in oracular|plucky|questing) codename=noble ;; esac
            [[ "$codename" =~ ^[a-z][a-z0-9-]*$ ]] || return 2
            key=/usr/share/keyrings/tailscale-archive-keyring.gpg
            source=/etc/apt/sources.list.d/tailscale.list
            url="https://pkgs.tailscale.com/stable/ubuntu/${codename}.noarmor.gpg"
            _acfs_apt_prepare_repository "$key" "$source" \
                "deb [signed-by=$key] https://pkgs.tailscale.com/stable/ubuntu $codename main" "$url" binary "$mode" || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 "${no_remove[@]}" install -y "${reinstall[@]}" tailscale || return $?
            _acfs_apt_command systemctl enable tailscaled
            ;;
        tools.vault)
            codename="$(_acfs_apt_command lsb_release -cs 2>/dev/null)" || codename=noble
            architecture="$(_acfs_apt_command dpkg --print-architecture 2>/dev/null)" || architecture=amd64
            [[ "$codename" =~ ^[a-z][a-z0-9-]*$ && "$architecture" =~ ^[a-z0-9][a-z0-9-]*$ ]] || return 2
            inventory="$(_acfs_apt_command curl -q --proto '=https' --proto-redir '=https' -fsSL \
                --connect-timeout 15 --max-time 60 \
                "https://apt.releases.hashicorp.com/dists/${codename}/main/binary-${architecture}/Packages" 2>/dev/null)" || inventory=""
            if [[ $'\n'"$inventory"$'\n' != *$'\nPackage: vault\n'* ]]; then
                codename=noble
            fi
            key=/usr/share/keyrings/hashicorp-archive-keyring.gpg
            source=/etc/apt/sources.list.d/hashicorp.list
            _acfs_apt_prepare_repository "$key" "$source" \
                "deb [signed-by=$key] https://apt.releases.hashicorp.com $codename main" \
                https://apt.releases.hashicorp.com/gpg armored "$mode" || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 "${no_remove[@]}" install -y "${reinstall[@]}" vault
            ;;
        cli.modern.minisign)
            if _acfs_apt_command apt-cache show minisign >/dev/null 2>&1; then
                _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 "${no_remove[@]}" install -y "${reinstall[@]}" minisign
            else
                _acfs_apt_install_noble_minisign
            fi
            ;;
        utils.mdwb)
            # What mdwb's installer checks for, then all that Playwright lists for
            # Chromium: with one missing, both would call sudo. Ubuntu 24.04
            # added "t64" to some of the names.
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            inventory="$(_acfs_apt_command apt-cache pkgnames lib)" || return $?
            for package in git libatomic1 tesseract-ocr xvfb \
                fonts-freefont-ttf fonts-ipafont-gothic fonts-liberation fonts-noto-color-emoji \
                fonts-tlwg-loma-otf fonts-unifont fonts-wqy-zenhei xfonts-cyrillic xfonts-scalable \
                libasound2 libatk-bridge2.0-0 libatk1.0-0 libatspi2.0-0 libcairo2 libcups2 libdbus-1-3 \
                libdrm2 libfontconfig1 libfreetype6 libgbm1 libglib2.0-0 libnspr4 libnss3 libpango-1.0-0 \
                libwayland-client0 libx11-6 libxcb1 libxcomposite1 libxdamage1 libxext6 libxfixes3 \
                libxkbcommon0 libxrandr2; do
                [[ $'\n'"$inventory"$'\n' != *$'\n'"${package}t64"$'\n'* ]] || package+=t64
                packages+=("$package")
            done
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y --no-install-recommends \
                "${reinstall[@]}" "${packages[@]}"
            ;;
        db.postgres18)
            local ID="" VERSION_ID="" VERSION_CODENAME=""
            # shellcheck source=/dev/null
            . /etc/os-release || return $?
            case "$ID:$VERSION_ID:$VERSION_CODENAME" in
                ubuntu:26.04:resolute) ;;
                ubuntu:24.04:noble|ubuntu:22.04:jammy) use_pgdg=true ;;
                *) printf '%s\n' 'PostgreSQL 18 requires Ubuntu 22.04, 24.04 or 26.04 LTS; complete the OS upgrade first.' >&2; return 2 ;;
            esac
            if [[ "$use_pgdg" == true ]]; then
                key=/etc/apt/keyrings/postgresql.gpg
                source=/etc/apt/sources.list.d/pgdg.list
                _acfs_apt_prepare_repository "$key" "$source" \
                    "deb [signed-by=$key] https://apt.postgresql.org/pub/repos/apt ${VERSION_CODENAME}-pgdg main" \
                    https://www.postgresql.org/media/keys/ACCC4CF8.asc armored "$mode" || return $?
            fi
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update || return $?
            _acfs_apt_command apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y \
                "${reinstall[@]}" postgresql-18 postgresql-client-18
            ;;
    esac
)

[[ "${ACFS_DISTRO_FAMILY:-ubuntu}" == arch ]] || acfs_apt_module_install utils.mdwb
INSTALL_UTILS_MDWB
        then
            log_warn "utils.mdwb: system packages failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.mdwb"; then
              log_error "utils.mdwb: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.mdwb" "system packages failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.mdwb"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: utils.mdwb"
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
                    local tool="mdwb"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "utils.mdwb: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "utils.mdwb: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "utils.mdwb: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "utils.mdwb: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "utils.mdwb: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'bash' "$verified_installer_file" < /dev/null; then
                            install_success=true
                        else
                            log_error "utils.mdwb: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "utils.mdwb: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "utils.mdwb: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "utils.mdwb: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "utils.mdwb: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for utils.mdwb"
                false
            fi
        }; then
            log_warn "utils.mdwb: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.mdwb"; then
              log_error "utils.mdwb: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.mdwb" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.mdwb"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: mdwb --help || mdwb --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_MDWB'
mdwb --help || mdwb --version
INSTALL_UTILS_MDWB
        then
            log_warn "utils.mdwb: verify failed: mdwb --help || mdwb --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.mdwb"; then
              log_error "utils.mdwb: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.mdwb" "verify failed: mdwb --help || mdwb --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.mdwb"
            fi
            return 0
        fi
    fi

    log_success "utils.mdwb installed"
}

# source_to_prompt_tui (s2p) - Code to LLM prompt generator with TUI
acfs_generated_install_utils_s2p() {
    local module_id="utils.s2p"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping utils.s2p (not selected)"
        return 0
    fi
    log_step "Installing utils.s2p"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: utils.s2p"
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
                    local tool="s2p"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "utils.s2p: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "utils.s2p: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "utils.s2p: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "utils.s2p: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "utils.s2p: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif run_as_target_runner 'env' 'RU_NON_INTERACTIVE=1' 'bash' "$verified_installer_file" '--skip-cass' < /dev/null; then
                            install_success=true
                        else
                            log_error "utils.s2p: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "utils.s2p: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "utils.s2p: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "utils.s2p: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "utils.s2p: acfs_security_init failed - check security.sh and checksums.yaml"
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
                log_error "Verified install failed for utils.s2p"
                false
            fi
        }; then
            log_warn "utils.s2p: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.s2p"; then
              log_error "utils.s2p: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.s2p" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.s2p"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: s2p --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_S2P'
s2p --help
INSTALL_UTILS_S2P
        then
            log_warn "utils.s2p: verify failed: s2p --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.s2p"; then
              log_error "utils.s2p: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.s2p" "verify failed: s2p --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.s2p"
            fi
            return 0
        fi
    fi

    log_success "utils.s2p installed"
}

# rust_proxy - Targeted transparent proxy routing selected domains through an upstream HTTP proxy
acfs_generated_install_utils_rust_proxy() {
    local module_id="utils.rust_proxy"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping utils.rust_proxy (not selected)"
        return 0
    fi
    log_step "Installing utils.rust_proxy"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: trap '[ -n \"\$ACFS_TMP_DIR\" ] && rm -rf \"\$ACFS_TMP_DIR\"' EXIT (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_UTILS_RUST_PROXY'
# Build rust_proxy from source (no install.sh available)
ACFS_TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/acfs_proxy.XXXXXX")"
trap '[ -n "$ACFS_TMP_DIR" ] && rm -rf "$ACFS_TMP_DIR"' EXIT
git clone --depth 1 https://github.com/Dicklesworthstone/rust_proxy.git "$ACFS_TMP_DIR/rust_proxy"
cd "$ACFS_TMP_DIR/rust_proxy"
cargo build --release
cp "${CARGO_TARGET_DIR:-target}/release/rust_proxy" ~/.cargo/bin/
INSTALL_UTILS_RUST_PROXY
        then
            log_warn "utils.rust_proxy: install command failed: trap '[ -n \"\$ACFS_TMP_DIR\" ] && rm -rf \"\$ACFS_TMP_DIR\"' EXIT"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.rust_proxy"; then
              log_error "utils.rust_proxy: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.rust_proxy" "install command failed: trap '[ -n \"\$ACFS_TMP_DIR\" ] && rm -rf \"\$ACFS_TMP_DIR\"' EXIT"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.rust_proxy"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: rust_proxy --help || rust_proxy --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_RUST_PROXY'
rust_proxy --help || rust_proxy --version
INSTALL_UTILS_RUST_PROXY
        then
            log_warn "utils.rust_proxy: verify failed: rust_proxy --help || rust_proxy --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.rust_proxy"; then
              log_error "utils.rust_proxy: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.rust_proxy" "verify failed: rust_proxy --help || rust_proxy --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.rust_proxy"
            fi
            return 0
        fi
    fi

    log_success "utils.rust_proxy installed"
}

# aadc - ASCII diagram corrector that realigns ragged right borders
acfs_generated_install_utils_aadc() {
    local module_id="utils.aadc"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping utils.aadc (not selected)"
        return 0
    fi
    log_step "Installing utils.aadc"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verified installer: utils.aadc"
    else
        if ! {
            # Try security-verified install (no unverified fallback; fail closed)
            local install_success=false
            local verified_installer_file=""
            local verified_installer_chmod_bin=""
            local -a aadc_release_args=()
            local verified_installer_env_ready=true

            local verified_installer_tmpdir_template="$TARGET_HOME"'/.cache/acfs/installer-tmp/aadc.XXXXXX'
            local verified_installer_tmpdir_parent="${verified_installer_tmpdir_template%/*}"
            local verified_installer_tmpdir_prefix="${verified_installer_tmpdir_template%XXXXXX}"
            local verified_installer_tmpdir=""
            local verified_installer_tmpdir_suffix=""
            local verified_installer_tmpdir_owned=false
            if [[ "$verified_installer_tmpdir_template" != *XXXXXX* ]]; then
                log_error "utils.aadc: installer TMPDIR template must contain XXXXXX: $verified_installer_tmpdir_template"
                verified_installer_env_ready=false
            elif [[ "$verified_installer_tmpdir_parent" != "$TARGET_HOME/.cache/acfs/installer-tmp" ]]; then
                log_error "utils.aadc: installer TMPDIR parent escaped the approved target-home path"
                verified_installer_env_ready=false
            elif ! acfs_security_init; then
                log_error "utils.aadc: acfs_security_init failed - check security.sh and checksums.yaml"
                verified_installer_env_ready=false
            elif ! verified_installer_tmpdir="$(acfs_prepare_installer_tmpdir "$TARGET_HOME" 'aadc' run_as_target)"; then
                log_error "utils.aadc: failed to prepare private installer TMPDIR"
                verified_installer_env_ready=false
            elif [[ -z "$verified_installer_tmpdir" ]]; then
                log_error "utils.aadc: installer TMPDIR creation returned an empty path"
                verified_installer_env_ready=false
            else
                verified_installer_tmpdir_suffix="${verified_installer_tmpdir#"$verified_installer_tmpdir_prefix"}"
                if [[ "$verified_installer_tmpdir" != "$verified_installer_tmpdir_prefix"* || -z "$verified_installer_tmpdir_suffix" || "$verified_installer_tmpdir_suffix" == *[!A-Za-z0-9]* || ! -d "$verified_installer_tmpdir" || -L "$verified_installer_tmpdir" || -L "$verified_installer_tmpdir_parent" ]]; then
                    log_error "utils.aadc: installer TMPDIR escaped its trusted template: $verified_installer_tmpdir"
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
                    local tool="aadc"
                    local url=""
                    local expected_sha256=""

                    # Safe access with explicit empty default
                    url="${KNOWN_INSTALLERS[$tool]:-}"
                    if ! expected_sha256="$(get_checksum "$tool")"; then
                        log_error "utils.aadc: get_checksum failed for tool '$tool'"
                        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        expected_sha256=""
                    fi

                    if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then
                        if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then
                            log_error "utils.aadc: failed to create verified installer staging file"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                            verified_installer_file=""
                        elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then
                            log_error "utils.aadc: installer verification failed"
                            : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"
                        elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then
                            log_error "utils.aadc: trusted chmod not found for verified installer staging"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then
                            log_error "utils.aadc: failed to make verified installer staging file read-only"
                            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
                        elif ! acfs_aadc_release_args aadc_release_args; then
                            log_error "utils.aadc: no reviewed AADC release artifact for this platform; source compilation was not started"
                            ACFS_LAST_MODULE_FAILURE_REASON="unsupported platform"
                        elif run_as_target_runner 'env' 'SKIP_CHECKSUM=0' 'LOCK_FILE='"$TARGET_HOME"'/.cache/acfs/aadc-install.lock' "TMPDIR=$verified_installer_tmpdir" 'bash' "$verified_installer_file" '--dest' "${TARGET_HOME}"'/.local/bin' '--verify' "${aadc_release_args[@]}" < /dev/null; then
                            install_success=true
                        else
                            log_error "utils.aadc: verified installer execution failed"
                            ACFS_LAST_MODULE_FAILURE_REASON="installer execution"
                        fi
                    else
                        if [[ -z "$url" ]]; then
                            log_error "utils.aadc: KNOWN_INSTALLERS[$tool] not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                        if [[ -z "$expected_sha256" ]]; then
                            log_error "utils.aadc: checksum for '$tool' not found"
                            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                        fi
                    fi
                else
                    log_error "utils.aadc: KNOWN_INSTALLERS array not available"
                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
                fi
            else
                log_error "utils.aadc: verified installer environment setup failed"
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
                    log_warn "utils.aadc: leaving installer TMPDIR that no longer matches its trusted template: $verified_installer_tmpdir"
                elif ! verified_installer_rm_bin="$(acfs_generated_system_binary_path rm 2>/dev/null)"; then
                    log_warn "utils.aadc: trusted rm not found; leaving installer TMPDIR: $verified_installer_tmpdir"
                elif ! run_as_target "$verified_installer_rm_bin" -rf --one-file-system -- "$verified_installer_tmpdir"; then
                    log_warn "utils.aadc: failed to remove installer TMPDIR: $verified_installer_tmpdir"
                fi
                verified_installer_tmpdir_owned=false
            fi

            # Verified install is required - no fallback
            if [[ "$install_success" = "true" ]]; then
                true
            else
                log_error "Verified install failed for utils.aadc"
                false
            fi
        }; then
            log_warn "utils.aadc: verified installer failed"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.aadc"; then
              log_error "utils.aadc: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.aadc" "verified installer failed"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.aadc"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: aadc --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_AADC'
aadc --version
INSTALL_UTILS_AADC
        then
            log_warn "utils.aadc: verify failed: aadc --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.aadc"; then
              log_error "utils.aadc: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.aadc" "verify failed: aadc --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.aadc"
            fi
            return 0
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: aadc --help (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_AADC'
aadc --help
INSTALL_UTILS_AADC
        then
            log_warn "utils.aadc: verify failed: aadc --help"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.aadc"; then
              log_error "utils.aadc: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.aadc" "verify failed: aadc --help"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.aadc"
            fi
            return 0
        fi
    fi

    log_success "utils.aadc installed"
}

# coding_agent_usage_tracker (caut) - LLM provider usage tracker
acfs_generated_install_utils_caut() {
    local module_id="utils.caut"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping utils.caut (not selected)"
        return 0
    fi
    log_step "Installing utils.caut"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: trap '[ -n \"\$ACFS_TMP_DIR\" ] && rm -rf \"\$ACFS_TMP_DIR\"' EXIT (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_UTILS_CAUT'
# Build caut from source (no install.sh available)
ACFS_TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/acfs_caut.XXXXXX")"
trap '[ -n "$ACFS_TMP_DIR" ] && rm -rf "$ACFS_TMP_DIR"' EXIT
git clone --depth 1 https://github.com/Dicklesworthstone/coding_agent_usage_tracker.git "$ACFS_TMP_DIR/caut"
cd "$ACFS_TMP_DIR/caut"
cargo build --release
cp "${CARGO_TARGET_DIR:-target}/release/caut" ~/.cargo/bin/
INSTALL_UTILS_CAUT
        then
            log_warn "utils.caut: install command failed: trap '[ -n \"\$ACFS_TMP_DIR\" ] && rm -rf \"\$ACFS_TMP_DIR\"' EXIT"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.caut"; then
              log_error "utils.caut: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.caut" "install command failed: trap '[ -n \"\$ACFS_TMP_DIR\" ] && rm -rf \"\$ACFS_TMP_DIR\"' EXIT"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.caut"
            fi
            return 0
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: caut --help || caut --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_UTILS_CAUT'
caut --help || caut --version
INSTALL_UTILS_CAUT
        then
            log_warn "utils.caut: verify failed: caut --help || caut --version"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "utils.caut"; then
              log_error "utils.caut: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "utils.caut" "verify failed: caut --help || caut --version"
            elif type -t state_tool_skip >/dev/null 2>&1; then
              state_tool_skip "utils.caut"
            fi
            return 0
        fi
    fi

    log_success "utils.caut installed"
}

# Category scripts are source-only libraries.
