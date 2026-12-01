#!/bin/bash -p
# shellcheck disable=SC1090,SC1091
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

# Doctor checks generated from manifest
# Format: ID<TAB>DESCRIPTION<TAB>CHECK_COMMAND<TAB>REQUIRED/OPTIONAL<TAB>RUN_AS
# Using tab delimiter to avoid conflicts with | in shell commands
# Commands are encoded (\n, \t, \\) and decoded via printf before execution

declare -a MANIFEST_CHECKS=(
    "base.system.1	Base packages + sane defaults	curl --version	required	root"
    "base.system.2	Base packages + sane defaults	git --version	required	root"
    "base.system.3	Base packages + sane defaults	jq --version	required	root"
    "base.system.4	Base packages + sane defaults	gpg --version	required	root"
    "base.system.5	Base packages + sane defaults	/usr/bin/sudo --version	required	root"
    "base.system.6	Base packages + sane defaults	/usr/sbin/visudo --version	required	root"
    "base.system.7	Base packages + sane defaults	/usr/bin/python3 --version	required	root"
    "base.system.8	Base packages + sane defaults	/usr/bin/python3 -I -c 'import importlib.util; parser = __import__(\"tomllib\" if importlib.util.find_spec(\"tomllib\") else \"tomli\"); assert parser.loads(\"acfs = true\")[\"acfs\"] is True'	required	root"
    "base.system.9	Base packages + sane defaults	/usr/bin/cc --version && /usr/bin/c++ --version && /usr/bin/make --version	required	root"
    "base.system.10	Base packages + sane defaults	/usr/bin/pkg-config --exists openssl && test -r /usr/include/openssl/ssl.h	required	root"
    "base.system.11	Base packages + sane defaults	/usr/bin/unzip -v && /usr/bin/tar --version && /usr/bin/xz --version	required	root"
    "base.system.12	Base packages + sane defaults	test -s /etc/ssl/certs/ca-certificates.crt	required	root"
    "users.ubuntu.1	Ensure target user + passwordless sudo + ssh keys	id \"\${TARGET_USER:-ubuntu}\"	required	root"
    "users.ubuntu.2	Ensure target user + passwordless sudo + ssh keys	[[ \"\${MODE:-vibe}\" != \"vibe\" ]] || runuser -u \"\${TARGET_USER:-ubuntu}\" -- sudo -n true	required	root"
    "users.ubuntu.3	Ensure target user + passwordless sudo + ssh keys	# A completed vibe installation must re-enter user setup when safe\\n# mode is requested. Check only ACFS's managed policy, not unrelated\\n# administrator rules or the invoking user's cached sudo timestamp.\\nif [[ \"\${MODE:-vibe}\" == safe ]]; then\\n  policy_file=/etc/sudoers.d/90-ubuntu-acfs\\n  [[ \"\${ACFS_DISTRO_FAMILY:-ubuntu}\" != arch ]] || policy_file=/etc/sudoers.d/90-acfs\\n  if [[ -e \"\$policy_file\" || -L \"\$policy_file\" ]]; then\\n    [[ -f \"\$policy_file\" && ! -L \"\$policy_file\" ]] || exit 1\\n    metadata=\"\$(stat -c '%u:%a:%h' -- \"\$policy_file\")\" || exit 1\\n    IFS=: read -r owner permissions links <<< \"\$metadata\"\\n    [[ \"\$owner\" == 0 && \"\$links\" == 1 && \"\$permissions\" =~ ^[0-7]{3,4}\$ ]] || exit 1\\n    (( (8#\$permissions & 0022) == 0 )) || exit 1\\n    [[ \"\$(cat -- \"\$policy_file\")\" == \"\${TARGET_USER:-ubuntu} ALL=(ALL) PASSWD:ALL\" ]] || exit 1\\n  fi\\nfi	required	root"
    "base.filesystem.1	Create workspace and ACFS directories	test -d /data/projects	required	root"
    "base.filesystem.2	Create workspace and ACFS directories	# Resolve TARGET_HOME using generated helper functions. Doctor\\n# injects these helpers for manifest checks that reference\\n# acfs_generated_* functions, so this stays consistent with\\n# installer target-home resolution and avoids inherited HOME leaks.\\nexplicit_target_home=\"\${TARGET_HOME:-}\"\\nif [[ -n \"\$explicit_target_home\" ]]; then\\n  explicit_target_home=\"\${explicit_target_home%/}\"\\nfi\\ntarget_home=\"\"\\nif [[ \"\${TARGET_USER:-ubuntu}\" == \"root\" ]]; then\\n  target_home=\"/root\"\\nelse\\n  _acfs_passwd_entry=\"\$(acfs_generated_getent_passwd_entry \"\${TARGET_USER:-ubuntu}\" 2>/dev/null || true)\"\\n  if [[ -n \"\$_acfs_passwd_entry\" ]]; then\\n    target_home=\"\$(acfs_generated_passwd_home_from_entry \"\$_acfs_passwd_entry\" 2>/dev/null || true)\"\\n  else\\n    current_user=\"\$(acfs_generated_resolve_current_user 2>/dev/null || true)\"\\n    current_home=\"\${HOME:-}\"\\n    if [[ -n \"\$current_home\" ]]; then\\n      current_home=\"\${current_home%/}\"\\n    fi\\n    if [[ -n \"\$current_user\" ]] && [[ \"\$current_user\" == \"\${TARGET_USER:-ubuntu}\" ]] && [[ -n \"\$current_home\" ]] && [[ \"\$current_home\" == /* ]] && [[ \"\$current_home\" != \"/\" ]] && { [[ -z \"\$explicit_target_home\" ]] || [[ \"\$current_home\" == \"\$explicit_target_home\" ]]; }; then\\n      target_home=\"\$current_home\"\\n    fi\\n    unset current_user current_home\\n  fi\\n  unset _acfs_passwd_entry\\nfi\\nunset explicit_target_home\\nif [[ -z \"\$target_home\" ]] || [[ \"\$target_home\" == \"/\" ]] || [[ \"\$target_home\" != /* ]]; then\\n  echo \"ERROR: Unable to resolve TARGET_HOME for '\${TARGET_USER:-ubuntu}'; export TARGET_HOME explicitly (got: '\${target_home:-<empty>}')\" >&2\\n  exit 1\\nfi\\ntest -d \"\$target_home/.acfs\"\\ntest -f \"\$target_home/.acfs/docs/AGENTS.workspace.md\"	required	root"
    "shell.zsh	Zsh shell package	zsh --version	required	root"
    "shell.login	Validated and recoverable login-shell configuration	source \"\${ACFS_LIB_DIR:-\$HOME/.acfs/scripts/lib}/user.sh\"\\nuser_login_shell_configured	required	current"
    "shell.omz.1	Oh My Zsh + Powerlevel10k + plugins + ACFS config	test -d ~/.oh-my-zsh	required	target_user"
    "shell.omz.2	Oh My Zsh + Powerlevel10k + plugins + ACFS config	test -f ~/.acfs/zsh/acfs.zshrc	required	target_user"
    "shell.omz.3	Oh My Zsh + Powerlevel10k + plugins + ACFS config	test -f ~/.p10k.zsh	required	target_user"
    "shell.omz.4	Oh My Zsh + Powerlevel10k + plugins + ACFS config	source \"\${ACFS_LIB_DIR:-\$HOME/.acfs/scripts/lib}/user.sh\"\\nuser_login_shell_configured	required	target_user"
    "cli.modern.1	Modern CLI tools referenced by the zshrc intent	rg --version	required	target_user"
    "cli.modern.2	Modern CLI tools referenced by the zshrc intent	tmux -V	required	target_user"
    "cli.modern.3	Modern CLI tools referenced by the zshrc intent	fzf --version	required	target_user"
    "cli.modern.4	Modern CLI tools referenced by the zshrc intent	direnv version	required	target_user"
    "cli.modern.5	Modern CLI tools referenced by the zshrc intent	jq --version	required	target_user"
    "cli.modern.6	Modern CLI tools referenced by the zshrc intent	gh --version	required	target_user"
    "cli.modern.7	Modern CLI tools referenced by the zshrc intent	git-lfs version	required	target_user"
    "cli.modern.8	Modern CLI tools referenced by the zshrc intent	rsync --version	required	target_user"
    "cli.modern.9	Modern CLI tools referenced by the zshrc intent	strace --version	required	target_user"
    "cli.modern.10	Modern CLI tools referenced by the zshrc intent	command -v lsof	required	target_user"
    "cli.modern.11	Modern CLI tools referenced by the zshrc intent	command -v dig	required	target_user"
    "cli.modern.12	Modern CLI tools referenced by the zshrc intent	command -v nc	required	target_user"
    "cli.modern.13	Modern CLI tools referenced by the zshrc intent	command -v zstd	required	target_user"
    "cli.modern.14	Modern CLI tools referenced by the zshrc intent	command -v minisign	required	target_user"
    "cli.modern.15	Modern CLI tools referenced by the zshrc intent	command -v lsd || command -v eza	optional	target_user"
    "tools.lazygit	Lazygit (apt or binary fallback)	lazygit --version	required	target_user"
    "tools.lazydocker	Lazydocker (binary install)	lazydocker --version	required	target_user"
    "network.tailscale.1	Zero-config mesh VPN for secure remote VPS access	tailscale version	required	root"
    "network.tailscale.2	Zero-config mesh VPN for secure remote VPS access	systemctl is-enabled tailscaled	required	root"
    "network.ssh_keepalive.1	Configure SSH server keepalive to prevent VPN/NAT disconnects	grep -E '^ClientAliveInterval[[:space:]]+60' /etc/ssh/sshd_config	optional	root"
    "network.ssh_keepalive.2	Configure SSH server keepalive to prevent VPN/NAT disconnects	grep -E '^ClientAliveCountMax[[:space:]]+3' /etc/ssh/sshd_config	optional	root"
    "lang.bun	Bun runtime for JS tooling and global CLIs	~/.bun/bin/bun --version	required	target_user"
    "lang.uv	uv Python tooling (fast venvs)	command -v uv >/dev/null 2>&1 && uv --version	required	target_user"
    "lang.rust.1	Rust nightly + cargo	~/.cargo/bin/cargo --version	required	target_user"
    "lang.rust.2	Rust nightly + cargo	~/.cargo/bin/rustup show | grep -q nightly	required	target_user"
    "lang.go	Go toolchain	go version	required	target_user"
    "lang.nvm	nvm + latest Node.js	export NVM_DIR=\"\$HOME/.nvm\"\\n[ -s \"\$NVM_DIR/nvm.sh\" ] && . \"\$NVM_DIR/nvm.sh\"\\nnode --version	required	target_user"
    "tools.atuin	Atuin CLI with guarded agent-safe shim	~/.atuin/bin/atuin --version	required	target_user"
    "tools.zoxide	Zoxide (better cd)	command -v zoxide	required	target_user"
    "tools.ast_grep	ast-grep (used by UBS for syntax-aware scanning)	ast-grep --version	required	target_user"
    "agents.claude	Claude Code	target_bin=\"\${ACFS_BIN_DIR:-\$HOME/.local/bin}\"\\n\"\$target_bin/claude\" --version || \"\$target_bin/claude\" --help	required	target_user"
    "agents.codex	OpenAI Codex CLI	target_bin=\"\${ACFS_BIN_DIR:-\$HOME/.local/bin}\"\\n\"\$target_bin/codex\" --version || \"\$target_bin/codex\" --help	required	target_user"
    "agents.gemini	Legacy Google Gemini CLI (retired; not installed by default)	target_bin=\"\${ACFS_BIN_DIR:-\$HOME/.local/bin}\"\\n\"\$target_bin/gemini\" --version || \"\$target_bin/gemini\" --help	optional	target_user"
    "agents.antigravity	Antigravity CLI (agy) — Google, successor to the retired Gemini CLI	# acfs-summary: verify agy-locked launchers and effective settings\\ntarget_bin=\"\${ACFS_BIN_DIR:-\$HOME/.local/bin}\"\\ntest -x \"\$target_bin/agy\"\\ntest -x \"\$target_bin/agy-locked\"\\ntest -x \"\$target_bin/agy-real\"\\ntest -x \"\$target_bin/gmi\"\\n/usr/bin/python3 - \"\$target_bin/agy-locked\" <<'PY'\\nimport ast\\nimport json\\nimport os\\nimport pathlib\\nimport subprocess\\nimport sys\\n\\nsettings_path = pathlib.Path.home() / \".gemini\" / \"antigravity-cli\" / \"settings.json\"\\nhooks_path = pathlib.Path.home() / \".gemini\" / \"config\" / \"hooks.json\"\\nhook_path = pathlib.Path.home() / \".gemini\" / \"config\" / \"hooks\" / \"dcg-antigravity-hook.py\"\\ntry:\\n    # Older launchers pass unknown flags to the actual agent. Confirm\\n    # the read-only query exists without executing an old wrapper.\\n    launcher = ast.parse(pathlib.Path(sys.argv[1]).read_text(encoding=\"utf-8\"))\\n    if not any(\\n        isinstance(statement, ast.Assign)\\n        and any(isinstance(target, ast.Name) and target.id == \"PRINT_MODEL_CONFIG_FLAG\"\\n                for target in statement.targets)\\n        and isinstance(statement.value, ast.Constant)\\n        and statement.value.value == \"--acfs-print-config\"\\n        for statement in launcher.body\\n    ):\\n        raise ValueError(\"installed launcher lacks the read-only model query; run acfs update --agents-only\")\\n    effective = json.loads(subprocess.run(\\n        [sys.argv[1], \"--acfs-print-config\"], check=True, timeout=5,\\n        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,\\n        stderr=subprocess.PIPE, text=True,\\n    ).stdout)\\n    if not isinstance(effective, dict) or any(\\n        not isinstance(effective.get(key), str) or not effective[key]\\n        for key in (\"model\", \"effort\")\\n    ):\\n        raise ValueError(\"launcher returned an invalid model policy\")\\n    settings = json.loads(settings_path.read_text(encoding=\"utf-8\"))\\n    hooks = json.loads(hooks_path.read_text(encoding=\"utf-8\"))\\nexcept Exception as exc:\\n    print(f\"invalid Antigravity model policy or settings/hooks: {exc}\", file=sys.stderr)\\n    raise SystemExit(1)\\n\\nexpected = {\\n    \"model\": effective[\"model\"],\\n    \"effort\": effective[\"effort\"],\\n    \"toolPermission\": \"always-proceed\",\\n    \"artifactReviewPolicy\": \"always-proceed\",\\n    \"enableTelemetry\": False,\\n    \"enableTerminalSandbox\": False,\\n    \"allowNonWorkspaceAccess\": True,\\n    \"notifications\": False,\\n    \"showTips\": False,\\n    \"showFeedbackSurvey\": False,\\n    \"useG1Credits\": False,\\n    \"verbosity\": \"high\",\\n    \"runningLightSpeed\": \"medium\",\\n    \"colorScheme\": \"terminal\",\\n    \"editor\": \"auto\",\\n    \"altScreenMode\": \"never\",\\n}\\nif os.environ.get(\"MODE\") == \"safe\":\\n    expected.update({\\n        \"agentMode\": \"\",\\n        \"toolPermission\": \"request-review\",\\n        \"artifactReviewPolicy\": \"asks-for-review\",\\n        \"enableTerminalSandbox\": True,\\n        \"allowNonWorkspaceAccess\": False,\\n    })\\nfor key, value in expected.items():\\n    if settings.get(key) != value:\\n        print(f\"Antigravity setting {key} is {settings.get(key)!r}, expected {value!r}\", file=sys.stderr)\\n        raise SystemExit(1)\\nif not hook_path.is_file():\\n    print(f\"Antigravity dcg hook is missing: {hook_path}\", file=sys.stderr)\\n    raise SystemExit(1)\\ndcg_group = hooks.get(\"dcg\")\\npre_tool_use = dcg_group.get(\"PreToolUse\", []) if isinstance(dcg_group, dict) else []\\nif not isinstance(pre_tool_use, list):\\n    pre_tool_use = []\\nhook_registered = any(\\n    isinstance(entry, dict)\\n    and entry.get(\"matcher\") == \"run_command\"\\n    and any(\\n        isinstance(hook, dict)\\n        and hook.get(\"type\") == \"command\"\\n        and hook.get(\"command\") == str(hook_path)\\n        and hook.get(\"timeout\") == 6\\n        for hook in entry.get(\"hooks\", [])\\n    )\\n    for entry in pre_tool_use\\n)\\nif not isinstance(dcg_group, dict) or dcg_group.get(\"enabled\") is not True or not hook_registered:\\n    print(f\"Antigravity dcg hook is not enabled and registered in {hooks_path}\", file=sys.stderr)\\n    raise SystemExit(1)\\nPY	required	target_user"
    "agents.opencode	OpenCode (multi-provider agent harness)	opencode --version || opencode --help	optional	target_user"
    "agents.omp	oh-my-pi (omp) — community fork of the Pi coding agent	omp --version || omp --help	optional	target_user"
    "agents.grok	Grok CLI (xAI coding agent)	# Shared Grok command ownership checks from security.sh.\\n# The generator embeds this exact block in Grok's child-shell checks. Keep it\\n# self-contained: the updater runs the same functions as the target user.\\n# This checks command ownership, not the authenticity of the downloaded binary.\\nacfs_gnu_timeout_path() {\\n    # Ubuntu 26.04's uutils timeout cannot KILL TERM-resistant descendants.\\n    local version=\"\"\\n    if [[ -x /usr/bin/gnutimeout ]]; then\\n        builtin printf '%s\\\\n' /usr/bin/gnutimeout\\n    elif [[ -x /usr/bin/timeout ]] && version=\"\$(LC_ALL=C /usr/bin/timeout --version 2>/dev/null)\" \\\\\\n        && [[ \"\$version\" == 'timeout (GNU coreutils) '* ]]; then\\n        builtin printf '%s\\\\n' /usr/bin/timeout\\n    else\\n        return 1\\n    fi\\n}\\n\\nacfs_grok_payload_path() {\\n    local arch=\"\"\\n    [[ \"\${HOME:-}\" == /* && \"\$HOME\" != / ]] || return 1\\n    [[ \"\$(/usr/bin/uname -s)\" == Linux ]] || return 1\\n    arch=\"\$(/usr/bin/uname -m)\" || return 1\\n    case \"\$arch\" in\\n        x86_64|amd64) arch=x86_64 ;;\\n        aarch64|arm64) arch=aarch64 ;;\\n        *) return 1 ;;\\n    esac\\n    printf '%s/.grok/downloads/grok-linux-%s\\\\n' \"\${HOME%/}\" \"\$arch\"\\n}\\n\\n# Grok's own self-updater keeps each release beside the installer's payload as\\n# grok-<version>-linux-<arch> and repoints ~/.grok/bin to it. A command bound to\\n# one of those regular files is still Grok's: it neither conflicts with the\\n# installer nor stops Grok from being ready. Nothing here executes the file.\\nacfs_grok_is_self_update_payload() {\\n    local candidate=\"\${1:-}\" payload=\"\" resolved=\"\" dir=\"\" arch=\"\"\\n    [[ -n \"\$candidate\" ]] || return 1\\n    payload=\"\$(acfs_grok_payload_path)\" || return 1\\n    arch=\"\${payload##*/grok-linux-}\"\\n    resolved=\"\$(/usr/bin/readlink -e -- \"\$candidate\")\" || return 1\\n    dir=\"\$(/usr/bin/readlink -m -- \"\${payload%/*}\")\" || return 1\\n    [[ \"\${resolved%/*}\" == \"\$dir\" && -f \"\$resolved\" && -x \"\$resolved\" ]] || return 1\\n    [[ \"\${resolved##*/}\" =~ ^grok-[0-9]+\\\\.[0-9]+\\\\.[0-9]+(-[A-Za-z0-9._]+)?-linux-\${arch}\$ ]]\\n}\\n\\nacfs_grok_check() {\\n    local mode=\"\${1:-ready}\" payload=\"\" primary_bin=\"\" record=\"\" record_size=\"\" timeout_bin=\"\"\\n    local cursor_dir=\"\" candidate=\"\" name=\"\" resolved=\"\" expected=\"\"\\n    local -a cursor_dirs=() bin_dirs=()\\n    case \"\$mode\" in preflight|ready) ;; *) return 1 ;; esac\\n    payload=\"\$(acfs_grok_payload_path)\" || {\\n        printf 'Grok CLI: cannot determine the target Linux payload path.\\\\n' >&2\\n        return 1\\n    }\\n    primary_bin=\"\${ACFS_BIN_DIR:-\$HOME/.local/bin}\"\\n    [[ \"\$primary_bin\" == /* && \"\$primary_bin\" != / ]] || return 1\\n\\n    # The verified installer uses a clean environment, whereas an existing\\n    # Cursor session may use either override. Check all relevant records so a\\n    # discarded environment selector cannot authorize replacing its commands.\\n    cursor_dirs=(\"\$HOME/.cursor\")\\n    [[ -z \"\${CURSOR_CONFIG_DIR:-}\" ]] || cursor_dirs+=(\"\$CURSOR_CONFIG_DIR\")\\n    [[ -z \"\${XDG_CONFIG_HOME:-}\" ]] || cursor_dirs+=(\"\$XDG_CONFIG_HOME/cursor\")\\n    for cursor_dir in \"\${cursor_dirs[@]}\"; do\\n        if [[ \"\$cursor_dir\" != /* ]]; then\\n            printf 'Grok CLI: Cursor configuration path must be absolute before installation.\\\\n' >&2\\n            return 1\\n        fi\\n        record=\"\$cursor_dir/grok-switch.json\"\\n        [[ -e \"\$record\" || -L \"\$record\" ]] || continue\\n        # A switch record is never permission to take a command name. Only a\\n        # readable, bounded, explicitly inactive record allows normal binding\\n        # checks; unknown/new states require owner review too. Do not print its\\n        # contents or execute a command selected by it.\\n        if [[ ! -f \"\$record\" || ! -r \"\$record\" || -L \"\$record\" ]]; then\\n            printf 'Grok CLI: cannot safely read Cursor switch state; existing commands were preserved.\\\\n' >&2\\n            return 1\\n        fi\\n        record_size=\"\$(/usr/bin/stat -c %s -- \"\$record\" 2>/dev/null)\" || return 1\\n        if [[ ! \"\$record_size\" =~ ^[0-9]+\$ ]] || (( record_size > 65536 )); then\\n            printf 'Grok CLI: invalid Cursor switch record; existing commands were preserved.\\\\n' >&2\\n            return 1\\n        fi\\n        timeout_bin=\"\$(acfs_gnu_timeout_path)\" || return 1\\n        if ! \"\$timeout_bin\" --kill-after=1s 2s /usr/bin/jq -e -s '\\n            length == 1 and (.[0] | type == \"object\" and .schema == 1 and .state == \"inactive\")\\n        ' \"\$record\" >/dev/null 2>&1; then\\n            printf 'Grok CLI: Cursor switch is active, pending, or unrecognized. Switch back to Grok in Cursor and retry; existing commands were preserved.\\\\n' >&2\\n            return 1\\n        fi\\n    done\\n\\n    if [[ -L \"\$payload\" || ( -e \"\$payload\" && ! -f \"\$payload\" ) ]]; then\\n        printf 'Grok CLI: expected payload is not a regular file; refusing command replacement.\\\\n' >&2\\n        return 1\\n    fi\\n    bin_dirs=(\"\$primary_bin\" \"\$HOME/.local/bin\" \"\$HOME/.grok/bin\")\\n    # Both pinned and deployed installers may add links here when their bin\\n    # directory is absent from PATH. Inspect it only when the target can write\\n    # there; normal unprivileged users cannot replace these system commands.\\n    [[ ! -w /usr/local/bin ]] || bin_dirs+=(/usr/local/bin)\\n    for cursor_dir in \"\${bin_dirs[@]}\"; do\\n        for name in grok agent; do\\n            candidate=\"\$cursor_dir/\$name\"\\n            [[ -e \"\$candidate\" || -L \"\$candidate\" ]] || continue\\n            # A broken link to this exact payload is repairable. A dangling\\n            # link to any other program still owns its name and must survive.\\n            if [[ \"\$mode\" == preflight && -L \"\$candidate\" && ! -e \"\$payload\" ]]; then\\n                resolved=\"\$(/usr/bin/readlink -m -- \"\$candidate\")\" || return 1\\n                expected=\"\$(/usr/bin/readlink -m -- \"\$payload\")\" || return 1\\n                [[ \"\$resolved\" != \"\$expected\" ]] || continue\\n            fi\\n            if [[ -f \"\$candidate\" && \"\$candidate\" -ef \"\$payload\" ]] \\\\\\n                || acfs_grok_is_self_update_payload \"\$candidate\"; then\\n                continue\\n            fi\\n            printf 'Grok CLI: command conflict at %s; ACFS will not run or replace it. Switch back to Grok in Cursor or resolve the command ownership first.\\\\n' \"\$candidate\" >&2\\n            return 1\\n        done\\n    done\\n    [[ \"\$mode\" == ready ]] || return 0\\n    resolved=\"\$(builtin command -v grok 2>/dev/null)\" || resolved=\"\"\\n    if [[ ! -f \"\$payload\" || ! -x \"\$payload\" || \"\$resolved\" != /* || ! -f \"\$resolved\" ]] \\\\\\n        || { [[ ! \"\$resolved\" -ef \"\$payload\" ]] && ! acfs_grok_is_self_update_payload \"\$resolved\"; }; then\\n        printf 'Grok CLI: grok does not resolve to the installed Grok payload; installation is not ready.\\\\n' >&2\\n        return 1\\n    fi\\n    return 0\\n}\\n\\n# acfs-summary: verify the Grok payload and command binding\\nacfs_grok_check ready || exit 1\\ngrok_payload=\"\$(acfs_grok_payload_path)\" || exit 1\\ntimeout_bin=\"\$(acfs_gnu_timeout_path)\" || exit 1\\n\"\$timeout_bin\" --kill-after=2s 10s \"\$grok_payload\" --version	optional	target_user"
    "tools.vault	HashiCorp Vault CLI	vault --version	optional	target_user"
    "db.postgres18.1	PostgreSQL 18	for package in postgresql-18 postgresql-client-18; do\\n  package_status=\$(dpkg-query -W -f='\${db:Status-Status}' \"\$package\" 2>/dev/null) || exit 1\\n  test \"\$package_status\" = installed || exit 1\\ndone\\n/usr/lib/postgresql/18/bin/postgres --version | grep -E '^postgres \\\\(PostgreSQL\\\\) 18\\\\.' || exit 1\\n/usr/lib/postgresql/18/bin/psql --version | grep -E '^psql \\\\(PostgreSQL\\\\) 18\\\\.'	optional	root"
    "db.postgres18.2	PostgreSQL 18	systemctl status postgresql --no-pager	optional	root"
    "cloud.wrangler	Cloudflare Wrangler CLI	wrangler --version	optional	target_user"
    "cloud.supabase	Supabase CLI	supabase --version	optional	target_user"
    "cloud.vercel	Vercel CLI	vercel --version	optional	target_user"
    "stack.ntm	Named tmux manager (agent cockpit)	ntm --help	required	target_user"
    "stack.mcp_agent_mail.1	Like gmail for coding agents; Rust MCP server + am CLI; Git archive + SQLite index; local HTTP service on 127.0.0.1:8765	command -v am	required	target_user"
    "stack.mcp_agent_mail.2	Like gmail for coding agents; Rust MCP server + am CLI; Git archive + SQLite index; local HTTP service on 127.0.0.1:8765	agent_mail_service_curl() {\\n  local curl_bin=\"\"\\n  local candidate=\"\"\\n\\n  for candidate in /usr/bin/curl /bin/curl /usr/local/bin/curl /usr/local/sbin/curl /usr/sbin/curl /sbin/curl; do\\n    [[ -x \"\$candidate\" ]] || continue\\n    curl_bin=\"\$candidate\"\\n    break\\n  done\\n\\n  [[ -n \"\$curl_bin\" ]] || return 127\\n  \"\$curl_bin\" \"\$@\"\\n}\\n\\nagent_mail_readiness_ready() {\\n  local readiness_body=\"\"\\n  local readiness_url=\"\"\\n\\n  for readiness_url in \\\\\\n    http://127.0.0.1:8765/health/readiness \\\\\\n    http://127.0.0.1:8765/health\\n  do\\n    readiness_body=\"\$(agent_mail_service_curl -fsS --max-time 10 \"\$readiness_url\" 2>/dev/null)\" || continue\\n    if printf '%s\\\\n' \"\$readiness_body\" | grep -Eq '\"status\"[[:space:]]*:[[:space:]]*\"ready\"([[:space:]]*[,}])'; then\\n      return 0\\n    fi\\n  done\\n\\n  return 1\\n}\\n\\nruntime_dir=\"/run/user/\$(id -u)\"\\nif [[ -d \"\$runtime_dir\" ]]; then\\n  export XDG_RUNTIME_DIR=\"\$runtime_dir\"\\n  export DBUS_SESSION_BUS_ADDRESS=\"unix:path=\$runtime_dir/bus\"\\nfi\\nif command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then\\n  systemctl --user is-active --quiet agent-mail.service >/dev/null 2>&1 || exit 1\\nfi\\nagent_mail_service_curl -fsS --max-time 10 http://127.0.0.1:8765/health/liveness >/dev/null\\n# Agent Mail caches readiness probes for a short TTL (6s) and refreshes\\n# asynchronously on the first request after idle expiry (returning 503\\n# database_probe_stale briefly). Retry briefly once liveness succeeds.\\nverify_attempt=0\\nuntil agent_mail_readiness_ready; do\\n  verify_attempt=\$((verify_attempt + 1))\\n  if [[ \"\$verify_attempt\" -ge 8 ]]; then\\n    exit 1\\n  fi\\n  sleep 1\\ndone	required	target_user"
    "stack.meta_skill.1	Local-first skill management with hybrid search and MCP integration (ms)	ms --version	required	target_user"
    "stack.meta_skill.2	Local-first skill management with hybrid search and MCP integration (ms)	ms doctor	optional	target_user"
    "stack.automated_plan_reviser.1	Automated iterative spec refinement with extended AI reasoning (apr)	apr --help	optional	target_user"
    "stack.automated_plan_reviser.2	Automated iterative spec refinement with extended AI reasoning (apr)	apr --version	optional	target_user"
    "stack.jeffreysprompts.1	Curated battle-tested prompts for AI agents - browse, search, copy, and export (jfp)	jfp --version	optional	target_user"
    "stack.jeffreysprompts.2	Curated battle-tested prompts for AI agents - browse, search, copy, and export (jfp)	jfp doctor	optional	target_user"
    "stack.process_triage.1	Find and terminate stuck/zombie processes with intelligent scoring (pt)	pt --help	optional	target_user"
    "stack.process_triage.2	Find and terminate stuck/zombie processes with intelligent scoring (pt)	pt --version	optional	target_user"
    "stack.ultimate_bug_scanner.1	UBS bug scanning (easy-mode)	ubs --help	required	target_user"
    "stack.ultimate_bug_scanner.2	UBS bug scanning (easy-mode)	cd /tmp && ubs doctor	optional	target_user"
    "stack.beads_rust.1	beads_rust (br) - Rust issue tracker with graph-aware dependencies	br --version	required	target_user"
    "stack.beads_rust.2	beads_rust (br) - Rust issue tracker with graph-aware dependencies	br list --json 2>/dev/null	optional	target_user"
    "stack.beads_viewer	bv TUI for Beads tasks	bv --help || bv --version	required	target_user"
    "stack.cass	Unified search across agent session history	cass --help || cass --version	required	target_user"
    "stack.cm.1	Procedural memory for agents (cass-memory)	cm --version	required	target_user"
    "stack.cm.2	Procedural memory for agents (cass-memory)	timeout 30 cm doctor --json	optional	target_user"
    "stack.caam	Instant auth switching for agent CLIs	caam status || caam --help	required	target_user"
    "stack.slb	Two-person rule for dangerous commands (optional guardrails)	export PATH=\"\$HOME/go/bin:\$PATH\" && slb >/dev/null 2>&1 || slb --help >/dev/null 2>&1	optional	target_user"
    "stack.dcg.1	Destructive Command Guard - pre-execution hook (Claude Code, Codex, Gemini, Copilot, Cursor, and more) blocking destructive git/fs/database commands	dcg --version	required	target_user"
    "stack.dcg.2	Destructive Command Guard - pre-execution hook (Claude Code, Codex, Gemini, Copilot, Cursor, and more) blocking destructive git/fs/database commands	claude_settings_has_command_hook() {\\n  local settings_file=\"\${1:-}\"\\n  local command_pattern=\"\${2:-}\"\\n  local jq_bin=\"\"\\n\\n  [[ -n \"\$settings_file\" && -n \"\$command_pattern\" ]] || return 1\\n  [[ -f \"\$settings_file\" ]] || return 1\\n  for jq_bin in /usr/bin/jq /bin/jq /usr/local/bin/jq /usr/local/sbin/jq /usr/sbin/jq /sbin/jq; do\\n    [[ -x \"\$jq_bin\" ]] && break\\n  done\\n  [[ -x \"\$jq_bin\" ]] || return 1\\n\\n  \"\$jq_bin\" -e --arg pattern \"\$command_pattern\" '\\n    def command_hook_matches:\\n      type == \"object\"\\n      and ((.type? // \"command\") == \"command\")\\n      and ((.command? // \"\") | strings | test(\$pattern));\\n    def event_entry_matches:\\n      if type == \"object\" and (.hooks? | type) == \"array\" then\\n        any(.hooks[]?; command_hook_matches)\\n      else\\n        command_hook_matches\\n      end;\\n    def hook_event_entries:\\n      if (.hooks? | type) == \"object\" then\\n        .hooks | to_entries[]? | .value | arrays | .[]?\\n      elif (.hooks? | type) == \"array\" then\\n        .hooks[]?\\n      else\\n        empty\\n      end;\\n    any(hook_event_entries; event_entry_matches)\\n  ' \"\$settings_file\" >/dev/null 2>&1\\n}\\n\\nsettings=\"\$HOME/.claude/settings.json\"\\nalt_settings=\"\$HOME/.config/claude/settings.json\"\\ndcg_command_pattern='(^|[[:space:]/])dcg([[:space:]]|\$)'\\n\\nclaude_settings_has_command_hook \"\$settings\" \"\$dcg_command_pattern\" ||\\n  claude_settings_has_command_hook \"\$alt_settings\" \"\$dcg_command_pattern\"	required	target_user"
    "stack.ru	Repo Updater - multi-repo sync + AI-driven commit automation	ru --version	required	target_user"
    "stack.brenner_bot	Brenner Bot - research session manager with hypothesis tracking	brenner --version || brenner --help	optional	target_user"
    "stack.rch	Remote Compilation Helper - transparent build offloading for AI coding agents	rch --version || rch --help	optional	target_user"
    "stack.wezterm_automata	WezTerm Automata (wa) - superseded by FrankenTerm (ft); not installed by ACFS	wa --version || wa --help	optional	target_user"
    "stack.srps.1	System Resource Protection Script - ananicy-cpp rules + TUI monitor for responsive dev workstations	command -v sysmoni	optional	target_user"
    "stack.srps.2	System Resource Protection Script - ananicy-cpp rules + TUI monitor for responsive dev workstations	systemctl is-active ananicy-cpp	optional	target_user"
    "stack.frankensearch	Two-tier hybrid local search — lexical (BM25) + semantic retrieval with progressive delivery (fsfs)	fsfs version || fsfs --help	optional	target_user"
    "stack.storage_ballast_helper	Cross-platform disk-pressure defense for AI coding workloads (sbh)	command -v sbh	optional	target_user"
    "stack.cross_agent_session_resumer	Cross-provider AI coding session resumption — convert and resume sessions across providers (casr)	casr providers || casr --help	optional	target_user"
    "stack.doodlestein_self_releaser	Fallback release infrastructure — local builds via act when GitHub Actions is throttled (dsr)	dsr --version || dsr --help	optional	target_user"
    "stack.agent_settings_backup	Smart backup tool for AI coding agent configuration folders (asb)	asb version || asb help	optional	target_user"
    "stack.pcr	Post-compaction reminder hook for Claude Code that forces an AGENTS.md re-read	claude_settings_has_command_hook() {\\n  local settings_file=\"\${1:-}\"\\n  local command_pattern=\"\${2:-}\"\\n  local jq_bin=\"\"\\n\\n  [[ -n \"\$settings_file\" && -n \"\$command_pattern\" ]] || return 1\\n  [[ -f \"\$settings_file\" ]] || return 1\\n  for jq_bin in /usr/bin/jq /bin/jq /usr/local/bin/jq /usr/local/sbin/jq /usr/sbin/jq /sbin/jq; do\\n    [[ -x \"\$jq_bin\" ]] && break\\n  done\\n  [[ -x \"\$jq_bin\" ]] || return 1\\n\\n  \"\$jq_bin\" -e --arg pattern \"\$command_pattern\" '\\n    def command_hook_matches:\\n      type == \"object\"\\n      and ((.type? // \"command\") == \"command\")\\n      and ((.command? // \"\") | strings | test(\$pattern));\\n    def event_entry_matches:\\n      if type == \"object\" and (.hooks? | type) == \"array\" then\\n        any(.hooks[]?; command_hook_matches)\\n      else\\n        command_hook_matches\\n      end;\\n    def hook_event_entries:\\n      if (.hooks? | type) == \"object\" then\\n        .hooks | to_entries[]? | .value | arrays | .[]?\\n      elif (.hooks? | type) == \"array\" then\\n        .hooks[]?\\n      else\\n        empty\\n      end;\\n    any(hook_event_entries; event_entry_matches)\\n  ' \"\$settings_file\" >/dev/null 2>&1\\n}\\n\\ntarget_home=\"\${TARGET_HOME:-\$HOME}\"\\nhook_script=\"\$target_home/.local/bin/claude-post-compact-reminder\"\\nsettings=\"\$target_home/.claude/settings.json\"\\nalt_settings=\"\$target_home/.config/claude/settings.json\"\\npcr_command_pattern='(^|[[:space:]/])claude-post-compact-reminder([[:space:]]|\$)'\\n\\ntest -x \"\$hook_script\" || exit 1\\n\\nclaude_settings_has_command_hook \"\$settings\" \"\$pcr_command_pattern\" ||\\n  claude_settings_has_command_hook \"\$alt_settings\" \"\$pcr_command_pattern\"	optional	target_user"
    "stack.eidetic_engine_cli	Durable, local-first, explainable memory for coding agents (ee)	ee --version || ee --help	optional	target_user"
    "stack.franken_markdown	Pure-Rust Markdown engine rendering self-contained HTML and tagged PDF (fmd)	fmd --version || fmd --help	optional	target_user"
    "stack.pi_agent_rust	Native single-binary Rust port of the Pi coding agent (pi)	pi --version || pi --help	optional	target_user"
    "stack.power_failure_resumer	Recover crashed coding-agent sessions after a hard power cut (pfr)	command -v pfr	optional	target_user"
    "utils.giil	Get Image from Internet Link - download cloud images for visual debugging	giil --help || giil --version	optional	target_user"
    "utils.csctf	Chat Shared Conversation to File - convert AI share links to Markdown/HTML	csctf --help || csctf --version	optional	target_user"
    "utils.xf	xf - Ultra-fast X/Twitter archive search with Tantivy	xf --help || xf --version	optional	target_user"
    "utils.toon_rust	toon_rust (toon) - Token-optimized notation format for LLM context efficiency	toon --help || toon --version	optional	target_user"
    "utils.rano	rano - Network observer that attributes AI CLI sockets to processes and providers	rano --help || rano --version	optional	target_user"
    "utils.mdwb	markdown_web_browser (mdwb) - Convert websites to Markdown for LLM consumption	mdwb --help || mdwb --version	optional	target_user"
    "utils.s2p	source_to_prompt_tui (s2p) - Code to LLM prompt generator with TUI	s2p --help	optional	target_user"
    "utils.rust_proxy	rust_proxy - Targeted transparent proxy routing selected domains through an upstream HTTP proxy	rust_proxy --help || rust_proxy --version	optional	target_user"
    "utils.aadc.1	aadc - ASCII diagram corrector that realigns ragged right borders	aadc --version	optional	target_user"
    "utils.aadc.2	aadc - ASCII diagram corrector that realigns ragged right borders	aadc --help	optional	target_user"
    "utils.caut	coding_agent_usage_tracker (caut) - LLM provider usage tracker	caut --help || caut --version	optional	target_user"
    "acfs.workspace.1	Agent workspace with tmux session and project folder	test -d /data/projects/my_first_project	optional	target_user"
    "acfs.workspace.2	Agent workspace with tmux session and project folder	acfs_has_active_agents_alias() {\\n  local file=\"\${1:-}\"\\n  [[ -f \"\$file\" ]] || return 1\\n\\n  awk '\\n      /^[[:space:]]*#/ { next }\\n      /^[[:space:]]*alias[[:space:]]+agents=/ { found=1; exit }\\n      END { exit(found ? 0 : 1) }\\n  ' \"\$file\" 2>/dev/null\\n}\\n\\nacfs_has_active_agents_alias ~/.zshrc.local || acfs_has_active_agents_alias ~/.zshrc	optional	target_user"
    "acfs.onboard	Onboarding TUI tutorial	onboard --help || command -v onboard	required	target_user"
    "acfs.update	ACFS update command wrapper	acfs-update --help || command -v acfs-update	required	target_user"
    "acfs.nightly	Nightly auto-update timer (systemd)	systemctl --user is-enabled acfs-nightly-update.timer	optional	target_user"
    "acfs.doctor	ACFS doctor command for health checks	acfs doctor --help || command -v acfs	required	target_user"
)

# Space-separated distro families a module applies to (#385).
# A module with no entry here applies to every family.
declare -gA ACFS_MODULE_FAMILIES=(
  ['stack.srps']="ubuntu"
)

# Execute a manifest check in the requested context without prompting.
run_manifest_check_command() {
    local run_as="$1"
    local cmd="$2"
    local target_user="${TARGET_USER:-ubuntu}"
    local target_home="${TARGET_HOME:-}"
    local explicit_target_home=""
    local resolved_target_home=""
    local target_path=""
    local current_user=""
    local current_home=""
    local system_path_prefix="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"

    explicit_target_home="$target_home"
    if [[ -n "$explicit_target_home" ]]; then
        explicit_target_home="${explicit_target_home%/}"
    fi

    if declare -f _acfs_validate_target_user >/dev/null 2>&1; then
        _acfs_validate_target_user "$target_user" "TARGET_USER" || return 1
    elif [[ -z "$target_user" ]] || [[ ! "$target_user" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
        log_error "Invalid TARGET_USER '${target_user:-<empty>}' (expected: lowercase user name like 'ubuntu')"
        return 1
    fi

    if declare -f _acfs_resolve_target_home >/dev/null 2>&1; then
        resolved_target_home="$(_acfs_resolve_target_home "$target_user" "$explicit_target_home" || true)"
    elif [[ "$target_user" == "root" ]]; then
        resolved_target_home="/root"
    else
        local _acfs_passwd_entry=""
        _acfs_passwd_entry="$(acfs_generated_getent_passwd_entry "$target_user" 2>/dev/null || true)"
        if [[ -n "$_acfs_passwd_entry" ]]; then
            resolved_target_home="$(acfs_generated_passwd_home_from_entry "$_acfs_passwd_entry" 2>/dev/null || true)"
        else
            _acfs_current_user="$(acfs_generated_resolve_current_user 2>/dev/null || true)"
            current_home="${HOME:-}"
            if [[ -n "$current_home" ]]; then
                current_home="${current_home%/}"
            fi
            if [[ "${_acfs_current_user:-}" == "$target_user" ]] && [[ -n "$current_home" ]] && [[ "$current_home" == /* ]] && [[ "$current_home" != "/" ]] && { [[ -z "$explicit_target_home" ]] || [[ "$current_home" == "$explicit_target_home" ]]; }; then
                resolved_target_home="$current_home"
            fi
            unset _acfs_current_user
        fi
        unset _acfs_passwd_entry
    fi
    if [[ -n "$resolved_target_home" ]]; then
        target_home="${resolved_target_home%/}"
    fi

    if [[ "$cmd" == *"acfs_generated_"* ]]; then
        local helper_prelude=""
        helper_prelude="$(declare -f acfs_generated_system_binary_path acfs_generated_resolve_current_user acfs_generated_getent_passwd_entry acfs_generated_passwd_home_from_entry 2>/dev/null || true)"
        if [[ -z "$helper_prelude" ]]; then
            log_error "Generated helper functions are unavailable for manifest check command"
            return 1
        fi
        cmd="${helper_prelude}"$'\n'"${cmd}"
    fi

    local env_bin=""
    local bash_bin=""
    env_bin="$(acfs_generated_system_binary_path env 2>/dev/null || true)"
    bash_bin="$(acfs_generated_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$env_bin" || -z "$bash_bin" ]]; then
        return 1
    fi

    case "$run_as" in
        target_user)
            if [[ -z "$target_home" ]] || [[ "$target_home" != /* ]] || [[ "$target_home" == "/" ]]; then
                log_error "Invalid TARGET_HOME for '$target_user': ${target_home:-<empty>} (must be an absolute path and cannot be '/')"
                return 1
            fi
            local target_bin="${ACFS_BIN_DIR:-$target_home/.local/bin}"
            if [[ -z "$target_bin" ]] || [[ "$target_bin" != /* ]] || [[ "$target_bin" == "/" ]]; then
                log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${target_bin:-<empty>})"
                return 1
            fi
            local dir=""
            local seen_path=":"
            local target_path_prefix=""
            local -a target_path_entries=()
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
                        target_path_entries+=("$dir")
                        seen_path="${seen_path}${dir}:"
                        ;;
                esac
            done
            target_path_prefix=$(IFS=:; echo "${target_path_entries[*]}")
            target_path="$target_path_prefix${PATH:+:$PATH}"
            current_user="$(acfs_generated_resolve_current_user 2>/dev/null || true)"
            if [[ "${current_user:-}" == "$target_user" ]]; then
                "$env_bin" TARGET_USER="$target_user" TARGET_HOME="$target_home" HOME="$target_home" PATH="$target_path" "$bash_bin" -o pipefail -c "$cmd"
                return $?
            fi
            local runuser_bin=""
            runuser_bin="$(acfs_generated_system_binary_path runuser 2>/dev/null || true)"
            if [[ $EUID -eq 0 && -n "$runuser_bin" ]]; then
                "$runuser_bin" -u "$target_user" -- "$env_bin" TARGET_USER="$target_user" TARGET_HOME="$target_home" HOME="$target_home" PATH="$target_path" "$bash_bin" -o pipefail -c "$cmd"
                return $?
            fi
            local sudo_bin=""
            sudo_bin="$(acfs_generated_system_binary_path sudo 2>/dev/null || true)"
            if [[ -n "$sudo_bin" ]]; then
                "$sudo_bin" -n -u "$target_user" "$env_bin" TARGET_USER="$target_user" TARGET_HOME="$target_home" HOME="$target_home" PATH="$target_path" "$bash_bin" -o pipefail -c "$cmd"
                return $?
            fi
            return 1
            ;;
        root)
            if [[ $EUID -eq 0 ]]; then
                if [[ -n "$target_home" ]] && [[ "$target_home" == /* ]] && [[ "$target_home" != "/" ]]; then
                    "$env_bin" TARGET_USER="$target_user" TARGET_HOME="$target_home" PATH="$system_path_prefix" "$bash_bin" -o pipefail -c "$cmd"
                else
                    "$env_bin" TARGET_USER="$target_user" PATH="$system_path_prefix" "$bash_bin" -o pipefail -c "$cmd"
                fi
                return $?
            fi
            local sudo_bin=""
            sudo_bin="$(acfs_generated_system_binary_path sudo 2>/dev/null || true)"
            if [[ -n "$sudo_bin" ]]; then
                if [[ -n "$target_home" ]] && [[ "$target_home" == /* ]] && [[ "$target_home" != "/" ]]; then
                    "$sudo_bin" -n "$env_bin" TARGET_USER="$target_user" TARGET_HOME="$target_home" PATH="$system_path_prefix" "$bash_bin" -o pipefail -c "$cmd"
                else
                    "$sudo_bin" -n "$env_bin" TARGET_USER="$target_user" PATH="$system_path_prefix" "$bash_bin" -o pipefail -c "$cmd"
                fi
                return $?
            fi
            return 1
            ;;
        current|*)
            if [[ -n "$target_home" ]] && [[ "$target_home" == /* ]] && [[ "$target_home" != "/" ]]; then
                "$env_bin" TARGET_USER="$target_user" TARGET_HOME="$target_home" "$bash_bin" -o pipefail -c "$cmd"
            else
                "$env_bin" TARGET_USER="$target_user" "$bash_bin" -o pipefail -c "$cmd"
            fi
            ;;
    esac
}

# Run all manifest checks
run_manifest_checks() {
    local passed=0
    local failed=0
    local skipped=0

    for check in "${MANIFEST_CHECKS[@]}"; do
        # Use tab as delimiter (safe - won't appear in commands)
        IFS=$'\t' read -r id desc cmd optional run_as <<< "$check"
        cmd="$(printf '%b' "$cmd")"
        run_as="${run_as:-current}"
        
        if run_manifest_check_command "$run_as" "$cmd" &>/dev/null; then
            echo -e "${ACFS_GREEN-\033[0;32m}[ok]${ACFS_NC-\033[0m} $id - $desc"
            ((passed += 1))
        elif [[ "$optional" = "optional" ]]; then
            echo -e "${ACFS_YELLOW-\033[0;33m}[skip]${ACFS_NC-\033[0m} $id - $desc"
            ((skipped += 1))
        else
            echo -e "${ACFS_RED-\033[0;31m}[fail]${ACFS_NC-\033[0m} $id - $desc"
            ((failed += 1))
        fi
    done

    echo ""
    echo "Passed: $passed, Failed: $failed, Skipped: $skipped"
    [[ $failed -eq 0 ]]
}

# Run if executed directly
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    run_manifest_checks
fi
