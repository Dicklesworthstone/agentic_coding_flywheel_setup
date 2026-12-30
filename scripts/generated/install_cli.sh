#!/bin/bash -p
# shellcheck disable=SC1090,SC1091
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    builtin printf '%s\n' 'ERROR: install_cli.sh is a source-only library; run install.sh --only <module-id>' >&2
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

# Category: cli
# Generated modules: 1

# Modern CLI tools referenced by the zshrc intent
acfs_generated_install_cli_modern() {
    local module_id="cli.modern"
    acfs_require_contract "module:${module_id}" || return 1
    acfs_generated_ensure_selection || return 1
    if ! should_run_module "${module_id}"; then
        log_info "Skipping cli.modern (not selected)"
        return 0
    fi
    log_step "Installing cli.modern"

    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: pre-install check: command -v apt-get >/dev/null 2>&1 && [[ \"\${ACFS_DISTRO_FAMILY:-ubuntu}\" != arch ]] (current)"
    else
        if ! run_as_current_shell <<'INSTALL_CLI_MODERN_PRE_INSTALL_CHECK'
command -v apt-get >/dev/null 2>&1 && [[ "${ACFS_DISTRO_FAMILY:-ubuntu}" != arch ]]
INSTALL_CLI_MODERN_PRE_INSTALL_CHECK
        then
            log_error "cli.modern: installs with apt-get on Debian/Ubuntu only. Install the CLI tools with your package manager instead (Arch: sudo pacman -S --needed ripgrep tmux fzf direnv jq github-cli git-lfs lsof bind openbsd-netcat strace rsync zstd minisign), then re-run"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: apt-get -o DPkg::Lock::Timeout=600 install -y ripgrep tmux fzf direnv jq gh git-lfs lsof dnsutils netcat-openbsd strace rsync zstd (root)"
    else
        if ! run_as_root_shell <<'INSTALL_CLI_MODERN'
apt-get -o DPkg::Lock::Timeout=600 install -y ripgrep tmux fzf direnv jq gh git-lfs lsof dnsutils netcat-openbsd strace rsync zstd
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: install command failed: apt-get -o DPkg::Lock::Timeout=600 install -y ripgrep tmux fzf direnv jq gh git-lfs lsof dnsutils netcat-openbsd strace rsync zstd"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: command -v minisign >/dev/null 2>&1 || acfs_apt_module_install cli.modern.minisign (root)"
    else
        if ! run_as_root_shell <<'INSTALL_CLI_MODERN'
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

command -v minisign >/dev/null 2>&1 || acfs_apt_module_install cli.modern.minisign
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: install command failed: command -v minisign >/dev/null 2>&1 || acfs_apt_module_install cli.modern.minisign"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: apt-get -o DPkg::Lock::Timeout=600 install -y lsd || true (root)"
    else
        if ! run_as_root_shell <<'INSTALL_CLI_MODERN'
apt-get -o DPkg::Lock::Timeout=600 install -y lsd || true
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: install command failed: apt-get -o DPkg::Lock::Timeout=600 install -y lsd || true"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: apt-get -o DPkg::Lock::Timeout=600 install -y eza || true (root)"
    else
        if ! run_as_root_shell <<'INSTALL_CLI_MODERN'
apt-get -o DPkg::Lock::Timeout=600 install -y eza || true
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: install command failed: apt-get -o DPkg::Lock::Timeout=600 install -y eza || true"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: apt-get -o DPkg::Lock::Timeout=600 install -y bat || apt-get -o DPkg::Lock::Timeout=600 install -y batcat || true (root)"
    else
        if ! run_as_root_shell <<'INSTALL_CLI_MODERN'
apt-get -o DPkg::Lock::Timeout=600 install -y bat || apt-get -o DPkg::Lock::Timeout=600 install -y batcat || true
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: install command failed: apt-get -o DPkg::Lock::Timeout=600 install -y bat || apt-get -o DPkg::Lock::Timeout=600 install -y batcat || true"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: apt-get -o DPkg::Lock::Timeout=600 install -y fd-find || true (root)"
    else
        if ! run_as_root_shell <<'INSTALL_CLI_MODERN'
apt-get -o DPkg::Lock::Timeout=600 install -y fd-find || true
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: install command failed: apt-get -o DPkg::Lock::Timeout=600 install -y fd-find || true"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: apt-get -o DPkg::Lock::Timeout=600 install -y btop || true (root)"
    else
        if ! run_as_root_shell <<'INSTALL_CLI_MODERN'
apt-get -o DPkg::Lock::Timeout=600 install -y btop || true
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: install command failed: apt-get -o DPkg::Lock::Timeout=600 install -y btop || true"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: apt-get -o DPkg::Lock::Timeout=600 install -y du-dust || true (root)"
    else
        if ! run_as_root_shell <<'INSTALL_CLI_MODERN'
apt-get -o DPkg::Lock::Timeout=600 install -y du-dust || true
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: install command failed: apt-get -o DPkg::Lock::Timeout=600 install -y du-dust || true"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: apt-get -o DPkg::Lock::Timeout=600 install -y neovim || true (root)"
    else
        if ! run_as_root_shell <<'INSTALL_CLI_MODERN'
apt-get -o DPkg::Lock::Timeout=600 install -y neovim || true
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: install command failed: apt-get -o DPkg::Lock::Timeout=600 install -y neovim || true"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: install: if ! command -v docker >/dev/null 2>&1 || [[ \"\$(dpkg-query -W -f='\${db:Status-Status}' docker.io 2>/dev/null)\" == \"installed\" ]]; then (root)"
    else
        if ! run_as_root_shell <<'INSTALL_CLI_MODERN'
if ! command -v docker >/dev/null 2>&1 || [[ "$(dpkg-query -W -f='${db:Status-Status}' docker.io 2>/dev/null)" == "installed" ]]; then
  apt-get -o DPkg::Lock::Timeout=600 install -y docker.io || true
  apt-get -o DPkg::Lock::Timeout=600 install -y docker-compose-v2 || true
fi
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: install command failed: if ! command -v docker >/dev/null 2>&1 || [[ \"\$(dpkg-query -W -f='\${db:Status-Status}' docker.io 2>/dev/null)\" == \"installed\" ]]; then"
            return 1
        fi
    fi

    # Verify
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: rg --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
rg --version
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: rg --version"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: tmux -V (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
tmux -V
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: tmux -V"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: fzf --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
fzf --version
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: fzf --version"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: direnv version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
direnv version
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: direnv version"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: jq --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
jq --version
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: jq --version"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: gh --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
gh --version
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: gh --version"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: git-lfs version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
git-lfs version
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: git-lfs version"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: rsync --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
rsync --version
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: rsync --version"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: strace --version (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
strace --version
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: strace --version"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: command -v lsof (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
command -v lsof
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: command -v lsof"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: command -v dig (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
command -v dig
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: command -v dig"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: command -v nc (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
command -v nc
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: command -v nc"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: command -v zstd (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
command -v zstd
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: command -v zstd"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify: command -v minisign (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
command -v minisign
INSTALL_CLI_MODERN
        then
            log_error "cli.modern: verify failed: command -v minisign"
            return 1
        fi
    fi
    if [[ "${DRY_RUN:-false}" = "true" ]]; then
        log_info "dry-run: verify (optional): command -v lsd || command -v eza (target_user)"
    else
        if ! acfs_run_verification_heredoc target_user <<'INSTALL_CLI_MODERN'
command -v lsd || command -v eza
INSTALL_CLI_MODERN
        then
            log_warn "Optional verify failed: cli.modern"
        fi
    fi

    log_success "cli.modern installed"
}

# Category scripts are source-only libraries.
