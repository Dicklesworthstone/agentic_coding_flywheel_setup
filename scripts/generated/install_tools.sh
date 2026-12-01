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
        log_info "dry-run: install: if apt-get -o DPkg::Lock::Timeout=120 install -y lazygit; then (root)"
    else
        if ! run_as_root_shell <<'INSTALL_TOOLS_LAZYGIT'
if apt-get -o DPkg::Lock::Timeout=120 install -y lazygit; then
  exit 0
fi
# Fallback to binary install
LG_VER="0.44.1"
ARCH=$(uname -m)
case "$ARCH" in
  x86_64) LG_ARCH="x86_64"; LG_SHA="84682f4ad5a449d0a3ffbc8332200fe8651aee9dd91dcd8d87197ba6c2450dbc" ;;
  aarch64|arm64) LG_ARCH="arm64"; LG_SHA="26a435f47b691325c086dad2f84daa6556df5af8efc52b6ed624fa657605c976" ;;
  *) echo "Unsupported arch for lazygit binary: $ARCH" >&2; exit 1 ;;
esac

LG_URL="https://github.com/jesseduffield/lazygit/releases/download/v${LG_VER}/lazygit_${LG_VER}_Linux_${LG_ARCH}.tar.gz"
TMP_FILE="$(mktemp "${TMPDIR:-/tmp}/acfs_install.XXXXXX")"
trap 'rm -f "$TMP_FILE"' EXIT

curl -q -fsSL "$LG_URL" -o "$TMP_FILE"
echo "$LG_SHA $TMP_FILE" | sha256sum -c - || { echo "Checksum failed"; rm "$TMP_FILE"; exit 1; }

tar -xzf "$TMP_FILE" -C /usr/local/bin lazygit
chmod +x /usr/local/bin/lazygit
rm "$TMP_FILE"
INSTALL_TOOLS_LAZYGIT
        then
            log_error "tools.lazygit: install command failed: if apt-get -o DPkg::Lock::Timeout=120 install -y lazygit; then"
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
        log_info "dry-run: install: case \"\$ARCH\" in (root)"
    else
        if ! run_as_root_shell <<'INSTALL_TOOLS_LAZYDOCKER'
LD_VER="0.23.3"
ARCH=$(uname -m)
case "$ARCH" in
  x86_64) LD_ARCH="x86_64"; LD_SHA="1f3c7037326973b85cb85447b2574595103185f8ed067b605dd43cc201bc8786" ;;
  aarch64|arm64) LD_ARCH="arm64"; LD_SHA="ae7bed0309289396d396b8502b2d78d153a4f8ce8add042f655332241e7eac31" ;;
  *) echo "Unsupported arch for lazydocker binary: $ARCH" >&2; exit 1 ;;
esac

LD_URL="https://github.com/jesseduffield/lazydocker/releases/download/v${LD_VER}/lazydocker_${LD_VER}_Linux_${LD_ARCH}.tar.gz"
TMP_FILE="$(mktemp "${TMPDIR:-/tmp}/acfs_install.XXXXXX")"
trap 'rm -f "$TMP_FILE"' EXIT

curl -q -fsSL "$LD_URL" -o "$TMP_FILE"
echo "$LD_SHA $TMP_FILE" | sha256sum -c - || { echo "Checksum failed"; rm "$TMP_FILE"; exit 1; }

tar -xzf "$TMP_FILE" -C /usr/local/bin lazydocker
chmod +x /usr/local/bin/lazydocker
rm "$TMP_FILE"
INSTALL_TOOLS_LAZYDOCKER
        then
            log_error "tools.lazydocker: install command failed: case \"\$ARCH\" in"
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
                        elif run_as_target_runner 'env' 'ATUIN_NO_MODIFY_PATH=1' 'sh' "$verified_installer_file"; then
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
                        elif run_as_target_runner 'sh' "$verified_installer_file"; then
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
        log_info "dry-run: install: ~/.cargo/bin/cargo install ast-grep --locked (target_user)"
    else
        if ! run_as_target_shell <<'INSTALL_TOOLS_AST_GREP'
~/.cargo/bin/cargo install ast-grep --locked
INSTALL_TOOLS_AST_GREP
        then
            log_error "tools.ast_grep: install command failed: ~/.cargo/bin/cargo install ast-grep --locked"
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
        log_info "dry-run: install: if curl -q --help all 2>/dev/null | grep -q -- '--proto'; then (root)"
    else
        if ! run_as_root_shell <<'INSTALL_TOOLS_VAULT'
# HashiCorp doesn't always publish packages for newest Ubuntu versions.
# Fall back to noble (24.04 LTS) if the current codename isn't supported.
CODENAME=$(lsb_release -cs 2>/dev/null || echo "noble")

CURL_ARGS=(-q -fsSL)
CURL_CHECK_ARGS=(-q -fsSI)
if curl -q --help all 2>/dev/null | grep -q -- '--proto'; then
  CURL_ARGS=(-q --proto '=https' --proto-redir '=https' -fsSL)
  CURL_CHECK_ARGS=(-q --proto '=https' --proto-redir '=https' -fsSI)
fi

# The dist existing is not enough: HashiCorp publishes interim-release
# dists (e.g. questing) that contain no vault package at all, which
# passes a URL probe and then fails apt with "Unable to locate package
# vault". Probe for the actual package and fall back to the newest LTS.
vault_apt_arch="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
vault_pkg_count="$(curl "${CURL_ARGS[@]}" "https://apt.releases.hashicorp.com/dists/${CODENAME}/main/binary-${vault_apt_arch}/Packages" 2>/dev/null | grep -c '^Package: vault$' || true)"
if [[ "${vault_pkg_count:-0}" -eq 0 ]]; then
  CODENAME="noble"
fi

curl "${CURL_ARGS[@]}" https://apt.releases.hashicorp.com/gpg \
  | gpg --batch --yes --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com ${CODENAME} main" \
  > /etc/apt/sources.list.d/hashicorp.list
apt-get -o DPkg::Lock::Timeout=120 update && apt-get -o DPkg::Lock::Timeout=120 install -y vault
INSTALL_TOOLS_VAULT
        then
            log_warn "tools.vault: install command failed: if curl -q --help all 2>/dev/null | grep -q -- '--proto'; then"
            # Optional-module failures are warnings on a default install, but a
            # module the user explicitly named with --only had exactly one job:
            # propagate the failure instead of reporting phase success (#373).
            if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \
                && acfs_module_explicitly_selected "tools.vault"; then
              log_error "tools.vault: explicitly requested via --only; treating optional-module failure as fatal"
              return 1
            fi
            if type -t record_skipped_tool >/dev/null 2>&1; then
              record_skipped_tool "tools.vault" "install command failed: if curl -q --help all 2>/dev/null | grep -q -- '--proto'; then"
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
                        elif run_as_target_runner 'bash' "$verified_installer_file"; then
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
                        elif run_as_target_runner 'bash' "$verified_installer_file"; then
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
                        elif run_as_target_runner 'bash' "$verified_installer_file" '--easy-mode'; then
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
                        elif run_as_target_runner 'bash' "$verified_installer_file"; then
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
                        elif run_as_target_runner 'bash' "$verified_installer_file"; then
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
                        elif run_as_target_runner 'bash' "$verified_installer_file"; then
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
                        elif run_as_target_runner 'env' 'RU_NON_INTERACTIVE=1' 'bash' "$verified_installer_file" '--skip-cass'; then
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
                        elif run_as_target_runner 'env' 'SKIP_CHECKSUM=0' 'LOCK_FILE='"$TARGET_HOME"'/.cache/acfs/aadc-install.lock' "TMPDIR=$verified_installer_tmpdir" 'bash' "$verified_installer_file" '--dest' "${TARGET_HOME}"'/.local/bin' '--verify' "${aadc_release_args[@]}"; then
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
