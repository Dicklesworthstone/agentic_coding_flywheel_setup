#!/bin/bash
# shellcheck disable=SC1090,SC1091
# ============================================================
# ACFS - Agentic Coding Flywheel Setup
# Main installer script
#
# Usage:
#   { acfs_installer="$(curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/main/install.sh")" || acfs_installer="$(curl -fsSL "https://cdn.jsdelivr.net/gh/Dicklesworthstone/agentic_coding_flywheel_setup@main/install.sh")"; } && printf '%s\n' "$acfs_installer" | bash -s -- --yes --mode vibe
#
# Options:
#   --yes         Skip all prompts, use defaults
#   --mode vibe   Enable passwordless sudo, full agent permissions
#   --dry-run     Print what would be done without changing system
#   --print       Print upstream scripts/versions that will be run
#   --skip-postgres   Skip PostgreSQL 18 installation
#   --skip-vault      Skip HashiCorp Vault installation
#   --skip-cloud      Skip cloud CLIs (wrangler, supabase, vercel)
#   --resume          Resume from checkpoint (default when state exists)
#   --force-reinstall Start fresh, ignore existing state
#   --reset-state     Move state file aside and exit (for debugging)
#   --interactive     Enable interactive prompts for resume decisions
#   --skip-preflight  Skip pre-flight system validation
#   --auto-fix        Enable auto-fix for pre-flight issues (prompt mode, default)
#   --no-auto-fix     Disable auto-fix (only warn about issues)
#   --auto-fix-accept-all  Auto-fix all issues without prompting (for CI)
#   --auto-fix-dry-run     Show what auto-fix would do without executing
#   --skip-ubuntu-upgrade  Suppress an explicitly requested Ubuntu upgrade
#   --target-ubuntu=VER    Opt into a Ubuntu release upgrade (e.g., 26.04 LTS)
#   --strict          Stop after the first phase in which any tool fails, optional ones included
#   --list-modules    List available modules and exit
#   --print-plan      Print execution plan and exit (no installs)
#   --only <modules>      Only run these modules (repeatable; comma/space list ok)
#   --only-phase <phases> Only run these phases (repeatable; comma/space list ok)
#   --skip <modules>      Skip these modules (repeatable; comma/space list ok)
#   --no-deps             Disable automatic dependency closure (expert/debug)
#   --checksums-ref <ref> Fetch checksums.yaml from this ref (default: main for pinned tags/SHAs)
#   --verified-installer-cache <dir>  Use a verified installer entrypoint cache; refuse live fallback
#   --bootstrap-archive <file>  Use an explicitly selected local repository archive
#   --ref <ref>          Git ref to install (branch, tag, or SHA). Equivalent to
#                        ACFS_REF env var but works reliably in curl|bash pipelines.
#   --pin-ref            Print resolved SHA and pinned command, then exit
# ============================================================

set -euo pipefail

# Early PATH setup: sanitize PATH to OS-owned system directories to prevent
# untrusted caller or locally managed prefixes from hijacking installer tools.
# /usr/local and Homebrew are intentionally excluded from privileged bootstrap
# resolution because their ownership/mode is installation-specific.
_ACFS_EARLY_PATH="/usr/sbin:/usr/bin:/sbin:/bin"
builtin export PATH="$_ACFS_EARLY_PATH"
builtin unset _ACFS_EARLY_PATH

# ============================================================
# Bash version guard (must run before any bash 4+ syntax below)
# ------------------------------------------------------------
# This installer uses bash 4+ features (associative arrays `declare -A`, etc.).
# macOS ships bash 3.2 (2007) at /bin/bash, so `curl ... | bash` there would
# otherwise die deep inside the script with a cryptic syntax error. Detect an
# old interpreter early, re-exec a local install.sh under a newer bash if one is
# on PATH (e.g. Homebrew's), and otherwise fail with an actionable message. A
# curl pipe has no reusable script path, so it must be restarted explicitly
# with the newer interpreter. Only bash 3.2-safe syntax is permitted here.
# ============================================================
if [ "${BASH_VERSINFO[0]:-0}" -lt 4 ] || {
    [ "${BASH_VERSINFO[0]:-0}" -eq 4 ] && [ "${BASH_VERSINFO[1]:-0}" -lt 4 ]
}; then
    if [ -z "${ACFS_BASH_REEXEC:-}" ] && [ -r "$0" ]; then
        case "$0" in
            *.sh) _acfs_can_reexec=true ;;
            *) _acfs_can_reexec=false ;;
        esac
    else
        _acfs_can_reexec=false
    fi
    # Homebrew prefixes are commonly owned by the interactive user. Never
    # execute a Homebrew Bash with root authority merely because the caller ran
    # this unsupported macOS path through sudo.
    if [ "$_acfs_can_reexec" = true ] && [ "${EUID:-1}" -ne 0 ]; then
        for _acfs_newer_bash in \
            /opt/homebrew/bin/bash \
            /usr/local/bin/bash; do
            if [ -n "$_acfs_newer_bash" ] && [ -x "$_acfs_newer_bash" ] \
                && [ "$_acfs_newer_bash" != "${BASH:-}" ] \
                && "$_acfs_newer_bash" -c '[ "${BASH_VERSINFO[0]:-0}" -gt 4 ] || { [ "${BASH_VERSINFO[0]:-0}" -eq 4 ] && [ "${BASH_VERSINFO[1]:-0}" -ge 4 ]; }' 2>/dev/null; then
                export ACFS_BASH_REEXEC=1
                exec "$_acfs_newer_bash" --noprofile --norc -p "$0" "$@"
            fi
        done
    fi
    printf '%s\n' "ERROR: ACFS requires bash 4.4+ (found ${BASH_VERSION:-unknown})." >&2
    printf '%s\n' "ACFS officially supports Ubuntu 22.04+; on macOS install a newer bash first:" >&2
    printf '%s\n' "    brew install bash" >&2
    printf '%s\n' "    PATH=\"/opt/homebrew/bin:\$PATH\" bash install.sh" >&2
    printf '%s\n' "For a curl pipeline, pipe directly to the newer interpreter:" >&2
    printf '%s\n' "    curl -fsSL <installer-url> | /opt/homebrew/bin/bash -s -- --yes --mode vibe" >&2
    exit 1
fi

# Strip executable loader/shell startup hooks before launching any system
# helper. BASH_ENV may already have affected this interpreter before the first
# script byte ran, so remove every function it could have installed as well as
# preventing those hooks from reaching later (potentially privileged) children.
# Ordinary configuration such as proxy variables remains available.
builtin unset BASH_ENV ENV
builtin unset LD_PRELOAD LD_LIBRARY_PATH LD_AUDIT LD_DEBUG LD_PROFILE
builtin unset DYLD_INSERT_LIBRARIES DYLD_LIBRARY_PATH DYLD_FRAMEWORK_PATH
# HTTPS is a provenance boundary for the pinned GitHub archive. Do not let an
# ambient environment replace curl's system trust store; proxy variables are
# preserved separately because proxy-only VPS networks are supported.
builtin unset CURL_CA_BUNDLE SSL_CERT_FILE SSL_CERT_DIR REQUESTS_CA_BUNDLE GIT_SSL_CAINFO
while IFS= builtin read -r _acfs_inherited_function; do
    if ! builtin unset -f -- "$_acfs_inherited_function"; then
        builtin printf 'ERROR: Unable to remove inherited shell function: %s\n' \
            "$_acfs_inherited_function" >&2
        builtin exit 1
    fi
done < <(builtin compgen -A function)
builtin unset _acfs_inherited_function
# BASH_ENV can also enable alias expansion and install aliases before the first
# installer byte is read. Aliases are executable shell state just like exported
# functions, so do not let them influence bootstrap command resolution.
builtin unalias -a 2>/dev/null || true

# Enable shell tracing when ACFS_DEBUG=true (matches the hint in our error messages)
[[ "${ACFS_DEBUG:-}" == "true" ]] && set -x

# Prevent apt/dpkg from displaying interactive dialogs (kernel upgrade prompts,
# debconf questions, etc.) that corrupt the terminal with ncurses escape sequences
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a    # Automatically restart services without asking
export NEEDRESTART_SUSPEND=1 # Suppress needrestart prompts during installation
export DEBCONF_NONINTERACTIVE_SEEN=true

# ============================================================
# Configuration
# ============================================================
ACFS_VERSION="0.12.1"

# ------------------------------------------------------------
# Best-effort failure tracking (record-and-continue abort paths).
# Populated by _run_phase_with_report() and acfs_run_generated_category_phase()
# so print_summary()/cleanup() can name what failed instead of either
# silently exiting or silently claiming success. Global (not `local`) so the
# EXIT trap can read them no matter which call stack was active when the
# process died.
# ------------------------------------------------------------
declare -ag ACFS_PHASE_FAILURES=()
declare -ag ACFS_MODULE_FAILURES=()
# Optional (non-fatal) generated modules that did not install, as
# "<module> (<reason>)". Populated by record_skipped_tool() below; without it a
# stale installer pin on an optional module was one WARN line in a long log
# while the same failure on a required module was named in the summary box (#387).
declare -ag ACFS_OPTIONAL_MODULE_SKIPS=()
# Set by acfs_stack_phase_selection_verdict() when SOME (but not all) of the
# modules the user explicitly requested with --only failed and nothing else
# went wrong: main exits 2 (the #357 partial-failure code) instead of 1.
ACFS_INSTALL_PARTIAL_FAILURE=0
# Idempotency guard for the EXIT-trap skills/summary fallback (see cleanup()).
ACFS_SKILLS_AND_SUMMARY_DONE=0
# Set by print_summary() once it has told the user what failed, so that
# cleanup() doesn't say it again.
ACFS_FAILURE_SUMMARY_SHOWN=0
# Set once the user has confirmed a real install is proceeding (past
# --help/--print/dry-run/decline-to-install exits). Scopes the EXIT-trap
# fallback so it never fires for those benign early exits.
ACFS_INSTALL_RUN_CONFIRMED=0
# Allow fork installations by overriding these via environment variables
ACFS_REPO_OWNER="${ACFS_REPO_OWNER:-Dicklesworthstone}"
ACFS_REPO_NAME="${ACFS_REPO_NAME:-agentic_coding_flywheel_setup}"
ACFS_REF="${ACFS_REF:-main}"
# Preserve the original ref (branch/tag/sha) before resolving to a commit SHA.
ACFS_REF_INPUT="$ACFS_REF"
# Checksums ref defaults to ACFS_REF_INPUT, but pinned tags/SHAs fall back to main
# to avoid stale checksums for fast-moving upstream installers.
_ACFS_CHECKSUMS_REF_FROM_ENV="${ACFS_CHECKSUMS_REF:-}"
ACFS_CHECKSUMS_REF_EXPLICIT=false
ACFS_CHECKSUMS_REF="$_ACFS_CHECKSUMS_REF_FROM_ENV"
if [[ -z "$ACFS_CHECKSUMS_REF" ]]; then
    if [[ "$ACFS_REF_INPUT" =~ ^v[0-9]+(\.[0-9]+){1,2}([.-][A-Za-z0-9]+)*$ ]] || [[ "$ACFS_REF_INPUT" =~ ^[0-9a-f]{7,40}$ ]]; then
        ACFS_CHECKSUMS_REF="main"
    else
        ACFS_CHECKSUMS_REF="$ACFS_REF_INPUT"
    fi
else
    ACFS_CHECKSUMS_REF_EXPLICIT=true
fi
unset _ACFS_CHECKSUMS_REF_FROM_ENV
ACFS_RAW="https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${ACFS_REF}"
ACFS_CHECKSUMS_RAW="https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${ACFS_CHECKSUMS_REF}"
export ACFS_RAW ACFS_CHECKSUMS_REF ACFS_CHECKSUMS_RAW ACFS_CHECKSUMS_REF_EXPLICIT ACFS_VERSION
CHECKSUMS_FILE=""
export CHECKSUMS_FILE
ACFS_VERIFIED_INSTALLER_CACHE="${ACFS_VERIFIED_INSTALLER_CACHE:-}"
export ACFS_VERIFIED_INSTALLER_CACHE
ACFS_COMMIT_SHA=""       # Short SHA for display (12 chars)
ACFS_COMMIT_SHA_FULL=""  # Full SHA for pinning resume scripts (40 chars)

# Early curl defaults: enforce HTTPS (including redirects) when supported.
# This is used before security.sh is available (bootstrap / early library sourcing).
ACFS_EARLY_CURL_ARGS=(-q --connect-timeout 30 --max-time 300 -fsSL)
# Note: ACFS_HOME is set after TARGET_HOME is determined
ACFS_LOG_DIR="/var/log/acfs"

# Claude Code deletes session transcripts older than cleanupPeriodDays
# (default 30) from ~/.claude/projects with no warning, destroying history
# before cass can index it (issue #330). ACFS sets a high explicit value at
# install time so retention is a visible, user-changeable choice; the value is
# only written when the key is absent, so a user-chosen value is never
# overridden. Exposed as a constant so tests exercise the exact merge filter.
ACFS_CLAUDE_RETENTION_DAYS=99999
ACFS_CLAUDE_RETENTION_JQ_FILTER="if has(\"cleanupPeriodDays\") then . else .cleanupPeriodDays = $ACFS_CLAUDE_RETENTION_DAYS end"
_ACFS_BOOTSTRAP_DIR_OWNED=false
_ACFS_BOOTSTRAP_DIR_CREATED=""
_ACFS_BOOTSTRAP_DIR_TMP_ROOT=""
# Cleanup authority is process-minted, never inherited from the caller.
ACFS_TMP_ARCHIVE=""
_ACFS_TMP_ARCHIVE_OWNED=false
_ACFS_TMP_ARCHIVE_CREATED=""
_ACFS_TMP_ARCHIVE_TMP_ROOT=""
ACFS_TMP_INSTALL=""
_ACFS_TMP_INSTALL_OWNED=false
_ACFS_TMP_INSTALL_CREATED=""
_ACFS_TMP_INSTALL_TMP_ROOT=""
# Local archive authority can only be minted by an explicit command-line
# option. Never inherit a production bootstrap bypass from the environment.
BOOTSTRAP_ARCHIVE_PATH=""
# Process-owned descriptor binding the exact local archive selected by the CLI.
# Never inherit descriptor authority from the caller.
BOOTSTRAP_ARCHIVE_FD=""
ACFS_RESOLVED_BOOTSTRAP_ARCHIVE_FILE=""
# This marker is set only for the verified child spawned from an explicitly
# selected local archive. It never grants authority: a caller spoofing it can
# only force the installer into the more restrictive local-archive behavior.
case "${ACFS_LOCAL_ARCHIVE_SOURCE:-false}" in
    true) ;;
    *) ACFS_LOCAL_ARCHIVE_SOURCE=false ;;
esac
export ACFS_LOCAL_ARCHIVE_SOURCE
# Integrity values are process-minted after a closed-grammar ledger parse and
# full checksum verification. Never inherit them from the caller.
ACFS_TRUSTED_INTERNAL_LEDGER_SHA256=""
ACFS_TRUSTED_PREFLIGHT_SHA256=""
ACFS_TRUSTED_INTERNAL_SOURCE_ROOT=""
# The outer streamed process supervises one verified child and owns cleanup;
# suppress duplicate failure UX in that supervisor. This flag is process-minted
# and deliberately not exported. The source-kind variables are hint-only and
# confer no trust or execution authority.
ACFS_BOOTSTRAP_SUPERVISOR=false
ACFS_BOOTSTRAP_CHILD_PID=""
ACFS_BOOTSTRAP_CHILD_PGID=""
ACFS_BOOTSTRAP_CHILD_STARTTIME=""
ACFS_BOOTSTRAP_CHILD_STATE="QUIESCENT"
ACFS_BOOTSTRAP_PENDING_SIGNAL=""
ACFS_BOOTSTRAP_SIGNAL_HANDLING=false
ACFS_BOOTSTRAP_PRESERVE_TREE=false
ACFS_BOOTSTRAP_PS_BIN=""
ACFS_BOOTSTRAP_SLEEP_BIN=""
ACFS_CLEANUP_ACTIVE=false
# Cancellation authority exists only inside acfs_wait_early_apt's local scope.
# Never let caller-supplied state activate its PID/descriptor signal handler.
ACFS_EARLY_APT_ACTIVE=false
ACFS_VERIFIED_BOOTSTRAP_SOURCE="${ACFS_VERIFIED_BOOTSTRAP_SOURCE:-}"
ACFS_BOOTSTRAP_ORIGINAL_ARCHIVE_PATH="${ACFS_BOOTSTRAP_ORIGINAL_ARCHIVE_PATH:-}"
ACFS_BOOTSTRAP_ORIGINAL_CHECKSUMS_REF="${ACFS_BOOTSTRAP_ORIGINAL_CHECKSUMS_REF:-}"

acfs_early_system_binary_path() {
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
        builtin printf '%s\n' "$candidate"
        return 0
    done

    return 1
}

# Internal bootstrap and checksum paths are process-minted. A caller cannot
# select code or checksum authority by exporting these names.
unset ACFS_BOOTSTRAP_DIR ACFS_LIB_DIR ACFS_GENERATED_DIR ACFS_ASSETS_DIR
unset ACFS_CHECKSUMS_YAML ACFS_MANIFEST_YAML CHECKSUMS_FILE
CHECKSUMS_FILE=""
export CHECKSUMS_FILE

# SCRIPT_DIR is empty when running via curl|bash (stdin; no file on disk).
# Canonicalize the containing directory without GNU-only `readlink -f`, and
# reject a symlink script rather than resolving it through an attacker-selected
# sibling tree. This remains portable to the supported macOS local-checkout
# guard path as well as Ubuntu.
SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    _acfs_script_source="${BASH_SOURCE[0]}"
    _acfs_script_dir="."
    _acfs_script_name="$_acfs_script_source"
    if [[ "$_acfs_script_source" == */* ]]; then
        _acfs_script_dir="${_acfs_script_source%/*}"
        _acfs_script_name="${_acfs_script_source##*/}"
    fi
    _canonical_script=""
    if [[ -L "$_acfs_script_source" ]] \
        || ! _canonical_script="$(builtin cd -P -- "$_acfs_script_dir" 2>/dev/null \
            && builtin printf '%s/%s\n' "$(builtin pwd -P)" "$_acfs_script_name")" \
        || [[ -z "$_canonical_script" ]] \
        || [[ ! -f "$_canonical_script" || -L "$_canonical_script" ]]; then
        echo "ERROR: Unable to canonicalize local install.sh path" >&2
        exit 1
    fi
    SCRIPT_DIR="${_canonical_script%/*}"
    [[ -n "$SCRIPT_DIR" ]] || SCRIPT_DIR="/"
    unset _acfs_script_source _acfs_script_dir _acfs_script_name _canonical_script
fi

acfs_early_sudo_binary_path() {
    # SUDO is an internal execution variable initialized by ensure_root(). Do
    # not accept an inherited value here: this helper runs before ensure_root()
    # during bootstrap, and an executable path supplied by the caller must not
    # be allowed to impersonate the privileged command runner.
    acfs_early_system_binary_path sudo
}

_acfs_os_release_field() {
    # Read a single field from /etc/os-release without sourcing it (sourcing
    # would pollute the shell namespace with NAME/ID/VERSION etc.).
    local key="${1:-}" line=""
    [[ -r /etc/os-release ]] || return 0
    line="$(grep -E "^${key}=" /etc/os-release 2>/dev/null | head -n1 || true)"
    line="${line#*=}"
    line="${line%\"}"
    line="${line#\"}"
    printf '%s\n' "$line"
}

# ------------------------------------------------------------
# Distro detection (runs once, before any package operations).
# ACFS_DISTRO_FAMILY is "arch" when /etc/os-release reports ID=arch,
# an ID_LIKE containing arch, or ID=omarchy; everything else defaults
# to "ubuntu" so historical behavior is preserved on unknown distros.
# ------------------------------------------------------------
ACFS_DISTRO_ID="$(_acfs_os_release_field ID)"
ACFS_DISTRO_PRETTY="$(_acfs_os_release_field PRETTY_NAME)"
ACFS_IS_OMARCHY=false
_acfs_id_like="$(_acfs_os_release_field ID_LIKE)"
if [[ "$ACFS_DISTRO_ID" == "omarchy" ]] \
   || [[ "$ACFS_DISTRO_ID" == "arch" ]] \
   || [[ " $_acfs_id_like " == *" arch "* ]]; then
    ACFS_DISTRO_FAMILY="arch"
else
    ACFS_DISTRO_FAMILY="ubuntu"
fi
if [[ "$ACFS_DISTRO_ID" == "omarchy" ]]; then
    ACFS_IS_OMARCHY=true
fi
unset _acfs_id_like
readonly ACFS_DISTRO_ID ACFS_DISTRO_FAMILY ACFS_IS_OMARCHY ACFS_DISTRO_PRETTY
# Exported so child scripts (preflight.sh, doctor.sh via the smoke test,
# tailscale.sh) see the same verdict instead of re-deriving it.
export ACFS_DISTRO_ID ACFS_DISTRO_FAMILY ACFS_IS_OMARCHY

_acfs_early_curl_bin="$(acfs_early_system_binary_path curl 2>/dev/null || true)"
_acfs_early_grep_bin="$(acfs_early_system_binary_path grep 2>/dev/null || true)"
if [[ -n "$_acfs_early_curl_bin" && -n "$_acfs_early_grep_bin" ]] && "$_acfs_early_curl_bin" --help all 2>/dev/null | "$_acfs_early_grep_bin" -q -- '--proto'; then
    ACFS_EARLY_CURL_ARGS=(-q --proto '=https' --proto-redir '=https' --connect-timeout 30 --max-time 300 -fsSL)
fi
unset _acfs_early_curl_bin _acfs_early_grep_bin

acfs_early_resolve_current_user() {
    local current_user=""
    local id_bin=""
    local whoami_bin=""

    id_bin="$(acfs_early_system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]]; then
        current_user="$("$id_bin" -un 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]]; then
        whoami_bin="$(acfs_early_system_binary_path whoami 2>/dev/null || true)"
        if [[ -n "$whoami_bin" ]]; then
            current_user="$("$whoami_bin" 2>/dev/null || true)"
        fi
    fi

    [[ -n "$current_user" ]] || return 1
    echo "$current_user"
}

acfs_early_getent_passwd_entry() {
    local user="${1:-}"
    local getent_bin=""
    local passwd_line=""
    local passwd_user=""

    getent_bin="$(acfs_early_system_binary_path getent 2>/dev/null || true)"
    if [[ -n "$getent_bin" ]]; then
        if [[ -n "$user" ]]; then
            "$getent_bin" passwd "$user" 2>/dev/null
        else
            "$getent_bin" passwd 2>/dev/null
        fi
        return $?
    fi

    [[ -r /etc/passwd ]] || return 1

    if [[ -n "$user" ]]; then
        while IFS= read -r passwd_line; do
            IFS=: read -r passwd_user _ <<< "$passwd_line"
            if [[ "$passwd_user" == "$user" ]]; then
                echo "$passwd_line"
                return 0
            fi
        done < /etc/passwd
        return 1
    fi

    while IFS= read -r passwd_line; do
        echo "$passwd_line"
    done < /etc/passwd
}
# Default options
YES_MODE=false
DRY_RUN=false
PRINT_MODE=false
PIN_REF_MODE=false
MODE="vibe"
ACFS_MODE_EXPLICIT=false
SKIP_POSTGRES=false
SKIP_VAULT=false
SKIP_CLOUD=false
STRICT_MODE=false

# Manifest-driven selection options (mjt.5.3)
LIST_MODULES=false
PRINT_PLAN_MODE=false
ONLY_MODULES=()
ONLY_PHASES=()
SKIP_MODULES=()
NO_DEPS=false
ACFS_CLI_PROFILE=""
ACFS_SELECTED_PROFILE=""
ACFS_EXPLICIT_TARGETED_SELECTION=false
ACFS_SAVED_SELECTION_ACTIVE=false
ACFS_SAVED_SELECTION_MODULES=()
ACFS_SAVED_REQUESTED_MODULES=()

# Resume/reinstall options (used by state.sh confirm_resume)
export ACFS_FORCE_RESUME=false
export ACFS_FORCE_REINSTALL=false
# NOTE: When unset/empty, downstream libs default to interactive behavior when a TTY is available.
# install.sh forces non-interactive behavior in --yes mode.
export ACFS_INTERACTIVE="${ACFS_INTERACTIVE:-}"
ACFS_INTERACTIVE_RESUME_ONLY=false
RESET_STATE_ONLY=false
ACFS_INSTALL_LOCK_FD=""
ACFS_INSTALL_LOCK_FILE=""
ACFS_INSTALL_LOCK_OWNER=""
ACFS_MAINTENANCE_FD=""
ACFS_INSTALL_OWNS_CHECKPOINT=false

# Preflight options
SKIP_PREFLIGHT=false

# Auto-fix options (bd-19y9.3.4)
# Modes: "prompt" (default, interactive), "yes" (accept all), "no" (disable), "dry-run" (preview only)
AUTO_FIX_MODE="prompt"
export AUTO_FIX_MODE

# Ubuntu release upgrades are opt-in; supported LTS hosts stay in place by default.
SKIP_UBUNTU_UPGRADE=false
TARGET_UBUNTU_VERSION="26.04"
TARGET_UBUNTU_VERSION_EXPLICIT=false  # true when user passes --target-ubuntu

# Target user configuration
# Default: detect the current user (or SUDO_USER if running under sudo).
# Override with env var: TARGET_USER=myuser
# Note: Previously defaulted to "ubuntu" which broke non-ubuntu VPS installs.
if [[ -z "${TARGET_USER:-}" ]]; then
    if [[ $EUID -eq 0 ]] && [[ -z "${SUDO_USER:-}" ]]; then
        if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
            # Arch/Omarchy machines are almost always personal workstations with
            # an existing human account. Fabricating an `ubuntu` user there
            # would configure the wrong account, so require an explicit choice.
            printf 'ERROR: Running as root without sudo on an Arch-family system.\n' >&2
            printf '       Re-run as your normal user (the installer will sudo as needed),\n' >&2
            printf '       or set TARGET_USER=<your-username> explicitly.\n' >&2
            exit 1
        fi
        _ACFS_DETECTED_USER="ubuntu"
    else
        _ACFS_DETECTED_USER="${SUDO_USER:-}"
        if [[ -z "$_ACFS_DETECTED_USER" ]]; then
            _ACFS_DETECTED_USER="$(acfs_early_resolve_current_user 2>/dev/null || true)"
        fi
        if [[ -z "$_ACFS_DETECTED_USER" ]]; then
            printf 'ERROR: Unable to resolve the current user for TARGET_USER\n' >&2
            exit 1
        fi
    fi
    TARGET_USER="$_ACFS_DETECTED_USER"
fi
unset _ACFS_DETECTED_USER
# Export TARGET_USER early so subprocesses (e.g. preflight.sh) can use it
# to determine the correct installation partition for disk-space checks (#243).
export TARGET_USER
# Leave TARGET_HOME unset by default; init_target_paths derives it from the
# real passwd entry when possible and otherwise fails closed.
TARGET_HOME="${TARGET_HOME:-}"
export TARGET_HOME

# Colors, by the same rule as scripts/lib/logging.sh: only for a terminal, and
# not with NO_COLOR. Decided here, before acfs_log_init puts tee on stderr.
RED='' GREEN='' YELLOW='' BLUE='' GRAY='' NC=''
if [[ -z "${NO_COLOR:-}" && -t 2 ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[0;33m'
    BLUE='\033[0;34m'
    GRAY='\033[0;90m'
    NC='\033[0m'
fi
# The libraries read these and would otherwise turn colors on by themselves.
export ACFS_RED="$RED" ACFS_GREEN="$GREEN" ACFS_YELLOW="$YELLOW" ACFS_BLUE="$BLUE" ACFS_GRAY="$GRAY" ACFS_NC="$NC"

# Check if gum is available for enhanced UI
HAS_GUM=false
if acfs_early_system_binary_path gum &>/dev/null; then
    HAS_GUM=true
fi

# ============================================================
# Prevent logging.sh from overwriting our inline logging functions
# ============================================================
export _ACFS_LOGGING_SH_LOADED=1

# ============================================================
# Minimal error-tracking fallbacks
# These are replaced once scripts/lib/error_tracking.sh is sourced (detect_environment()).
# ============================================================
type -t set_phase &>/dev/null || set_phase() { :; }
type -t try_step &>/dev/null || try_step() { shift; "$@"; }
type -t try_step_optional &>/dev/null || try_step_optional() { shift; "$@"; }
type -t try_step_eval &>/dev/null || try_step_eval() {
    local bash_bin=""
    bash_bin="$(acfs_early_system_binary_path bash 2>/dev/null || true)"
    [[ -n "$bash_bin" ]] || return 127
    shift
    "$bash_bin" -e -o pipefail -c "$1"
}

# ============================================================
# Installer libraries are sourced later in main() via detect_environment(), after
# bootstrapping the repo archive for curl|bash runs (prevents mixed refs).
# ============================================================

# ============================================================
# Source Ubuntu upgrade library for auto-upgrade functionality (nb4)
# ============================================================
_source_ubuntu_upgrade_lib() {
    # An inherited marker is not evidence that this process loaded policy.
    # This entrypoint has one caller: load explicitly, never export a bypass.
    unset ACFS_UBUNTU_UPGRADE_LOADED

    # Only the source root whose closed-world checksum ledger was verified by
    # detect_environment may supply executable upgrade policy.
    if [[ -n "${ACFS_LIB_DIR:-}" ]] \
        && [[ "$ACFS_LIB_DIR" == "${ACFS_TRUSTED_INTERNAL_SOURCE_ROOT:-}/scripts/lib" ]] \
        && [[ -f "$ACFS_LIB_DIR/ubuntu_upgrade.sh" ]] \
        && [[ ! -L "$ACFS_LIB_DIR/ubuntu_upgrade.sh" ]]; then
        # shellcheck source=scripts/lib/ubuntu_upgrade.sh
        if ! source "$ACFS_LIB_DIR/ubuntu_upgrade.sh"; then
            log_error "Ubuntu upgrade policy failed to load; refusing normal installation."
            return 1
        fi
        return 0
    fi

    # Never fall back to the caller's working directory or an independent
    # network fetch: either would mix executable policy from another tree.
    return 1
}

# ============================================================
# Fetch commit SHA and date from GitHub API
# This ensures we always know exactly which version is running
# ============================================================
export ACFS_COMMIT_DATE=""  # exported for child processes/debugging
ACFS_COMMIT_AGE=""

# Resolve a ref to its commit SHA ONCE per run, memoized.
#
# WHY THIS EXISTS - it buys three things at once:
#
#   1. Cacheable URLs. A SHA-pinned URL is immutable, so it is fresh BY
#      CONSTRUCTION and needs no cache-buster. That removes the HTTP 429
#      exposure that broke a client install, on the DEFAULT path rather than
#      only when someone pins a SHA by hand.
#   2. No limiter pressure. Cacheable requests are served by the CDN instead of
#      forcing an origin fetch every time.
#   3. RUN CONSISTENCY, which is the subtle one. A long install that fetches
#      "main" repeatedly can straddle a branch that MOVED mid-run and end up
#      mixing files from two different commits. Resolving once and reusing the
#      SHA makes every fetch in the run come from the same tree.
#
# Resolution order is deliberate. `git ls-remote` speaks the git protocol on
# github.com, NOT the api.github.com REST endpoint, so it keeps working when the
# REST limiter is the thing that is failing - which is precisely the situation
# on the fallback paths that call this. The REST API is only the second choice.
#
# Echoes a 40-char SHA on success, empty on failure. Never fatal: an install
# must still work when both resolvers are unreachable.
ACFS_RESOLVED_REF_SHA=""
ACFS_RESOLVED_REF_INPUT=""

acfs_resolve_ref_sha() {
    local ref="${1:-}"
    [[ -n "$ref" ]] || return 0

    # Memoized: resolve at most once per ref per run.
    if [[ "$ACFS_RESOLVED_REF_INPUT" == "$ref" ]]; then
        printf '%s' "$ACFS_RESOLVED_REF_SHA"
        return 0
    fi

    local sha=""

    # A complete object name is already immutable. Normalizing it locally
    # avoids making an explicitly pinned install depend on GitHub availability;
    # the subsequent archive request still proves whether that object exists.
    if [[ "$ref" =~ ^[0-9A-Fa-f]{40}$ ]]; then
        sha="${ref,,}"
        ACFS_RESOLVED_REF_INPUT="$ref"
        ACFS_RESOLVED_REF_SHA="$sha"
        printf '%s' "$sha"
        return 0
    fi

    # 1. git ls-remote - authoritative and outside the REST limiter.
    local git_bin=""
    local timeout_bin=""
    local env_bin=""
    git_bin="$(acfs_early_system_binary_path git 2>/dev/null || true)"
    timeout_bin="$(acfs_early_system_binary_path timeout 2>/dev/null || true)"
    env_bin="$(acfs_early_system_binary_path env 2>/dev/null || true)"
    if [[ -n "$git_bin" && -n "$timeout_bin" && -n "$env_bin" ]]; then
        local remote_url="https://github.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}.git"
        local refs_output=""
        local head_sha=""
        local tag_sha=""
        local peeled_tag_sha=""

        # Bound git independently of its transport configuration. For a short
        # ref, query the exact branch/tag namespaces and define branch precedence
        # explicitly; for an annotated tag, use its peeled commit object.
        if [[ "$ref" == refs/* ]]; then
            refs_output="$("$env_bin" -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
                HOME=/ GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1 \
                GIT_CONFIG_GLOBAL=/dev/null \
                "$timeout_bin" --kill-after=2s 10s \
                "$git_bin" -C / ls-remote "$remote_url" "$ref" "${ref}^{}" 2>/dev/null || true)"
        else
            refs_output="$("$env_bin" -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
                HOME=/ GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1 \
                GIT_CONFIG_GLOBAL=/dev/null \
                "$timeout_bin" --kill-after=2s 10s \
                "$git_bin" -C / ls-remote "$remote_url" \
                "refs/heads/$ref" "refs/tags/$ref" "refs/tags/${ref}^{}" \
                2>/dev/null || true)"
        fi

        local candidate_sha=""
        local candidate_ref=""
        while IFS=$'\t' read -r candidate_sha candidate_ref; do
            [[ "$candidate_sha" =~ ^[0-9a-f]{40}$ ]] || continue
            if [[ "$ref" == refs/heads/* && "$candidate_ref" == "$ref" ]]; then
                head_sha="$candidate_sha"
            elif [[ "$ref" == refs/tags/* && "$candidate_ref" == "$ref" ]]; then
                tag_sha="$candidate_sha"
            elif [[ "$ref" == refs/tags/* && "$candidate_ref" == "${ref}^{}" ]]; then
                peeled_tag_sha="$candidate_sha"
            elif [[ "$ref" == refs/* && "$candidate_ref" == "$ref" ]]; then
                head_sha="$candidate_sha"
            else
                case "$candidate_ref" in
                    "refs/heads/$ref") head_sha="$candidate_sha" ;;
                    "refs/tags/$ref") tag_sha="$candidate_sha" ;;
                    "refs/tags/$ref^{}") peeled_tag_sha="$candidate_sha" ;;
                esac
            fi
        done <<< "$refs_output"

        if [[ -n "$head_sha" ]]; then
            sha="$head_sha"
        elif [[ -n "$peeled_tag_sha" ]]; then
            sha="$peeled_tag_sha"
        elif [[ -n "$tag_sha" ]]; then
            sha="$tag_sha"
        fi
    fi

    # 2. REST API fallback.
    if [[ ! "$sha" =~ ^[0-9a-f]{40}$ ]]; then
        local curl_bin=""
        curl_bin="$(acfs_early_system_binary_path curl 2>/dev/null || true)"
        if [[ -n "$curl_bin" ]]; then
            local api_url="https://api.github.com/repos/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/commits/${ref}"
            local resp=""
            resp="$("$curl_bin" "${ACFS_EARLY_CURL_ARGS[@]}" --max-time 10 \
                -H "Accept: application/vnd.github.sha" \
                -H "X-GitHub-Api-Version: 2022-11-28" \
                "$api_url" 2>/dev/null || true)"
            resp="${resp//[$'\r\n\t ']/}"
            [[ "$resp" =~ ^[0-9a-f]{40}$ ]] && sha="$resp"
        fi
    fi

    [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || sha=""
    ACFS_RESOLVED_REF_INPUT="$ref"
    ACFS_RESOLVED_REF_SHA="$sha"
    printf '%s' "$sha"
}

# The ref to actually put in a URL: the resolved SHA when we have one,
# otherwise the ref as given.
acfs_effective_ref() {
    local ref="${1:-}"
    acfs_resolve_ref_sha "$ref" >/dev/null
    if [[ -n "$ACFS_RESOLVED_REF_SHA" ]]; then
        printf '%s' "$ACFS_RESOLVED_REF_SHA"
    else
        printf '%s' "$ref"
    fi
}

# Echo a "?cb=<epoch>" cache-buster ONLY when the URL is still mutable.
#
# Takes the EFFECTIVE ref (post-resolution). If we resolved to a SHA the URL is
# immutable - fresh by construction and fully cacheable - so busting the cache
# would be pure downside: it defeats the CDN, forces an origin fetch, and is
# exactly the pattern that got a client HTTP 429 from raw.githubusercontent.com.
#
# If resolution FAILED we are still on a branch or tag that can move, so the
# cache-buster is still earning its keep and is deliberately retained. See each
# call site for why staleness there is a correctness problem rather than a
# freshness preference.
#
# The 40-char test is exact on purpose. An earlier version accepted 7-40 hex
# chars, which silently misclassified plausible BRANCH names - `deadbeef`,
# `abc1234` - as immutable SHAs, and the failure mode was stale content on a
# mutable ref: precisely the correctness problem the cache-buster prevents.
# Shape is not identity. Trust acfs_resolve_ref_sha, which asks git or the API
# what the ref actually is, rather than guessing from the string.
#
# NOTE FOR THE NEXT PERSON: a cache-buster appearing here is NOT the same bug as
# the ones removed from the documented install commands in 8433cd3f. Those
# appended a timestamp to a URL fetched on every install, which tripped the
# limiter. This one fires only when we could not resolve a SHA. Do not delete it
# without reading the rationale at the call site.
acfs_cache_buster_suffix() {
    local effective_ref="${1:-}"
    if [[ "$effective_ref" =~ ^[0-9a-f]{40}$ ]]; then
        printf ''
        return 0
    fi
    printf '?cb=%s' "$(date +%s)"
}

fetch_commit_sha() {
    # Already have it? Skip
    if [[ -n "$ACFS_COMMIT_SHA" && "$ACFS_COMMIT_SHA" != "(unknown)" ]]; then
        return 0
    fi

    # An explicitly selected archive has no independently established Git
    # identity. Never label those local bytes as the current remote branch.
    if [[ "$ACFS_LOCAL_ARCHIVE_SOURCE" == "true" && -n "${SCRIPT_DIR:-}" ]]; then
        ACFS_COMMIT_SHA="(local archive)"
        ACFS_COMMIT_SHA_FULL=""
        return 0
    fi

    # Resolve identity once through the git-first resolver. The REST endpoint is
    # only optional metadata below; it must never override branch/tag semantics
    # or become the authority for which repository object is installed.
    acfs_resolve_ref_sha "$ACFS_REF" >/dev/null
    if [[ ! "$ACFS_RESOLVED_REF_SHA" =~ ^[0-9a-f]{40}$ ]]; then
        ACFS_COMMIT_SHA="(unknown)"
        ACFS_COMMIT_SHA_FULL=""
        return 0
    fi
    ACFS_COMMIT_SHA_FULL="$ACFS_RESOLVED_REF_SHA"
    ACFS_COMMIT_SHA="${ACFS_COMMIT_SHA_FULL:0:12}"

    # Best-effort authored-date metadata is queried by the exact resolved SHA.
    # Failure or malformed JSON cannot change the already-established identity.
    local curl_bin=""
    curl_bin="$(acfs_early_system_binary_path curl 2>/dev/null || true)"
    local api_url="https://api.github.com/repos/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/commits/${ACFS_COMMIT_SHA_FULL}"
    local response=""

    if [[ -n "$curl_bin" ]] \
        && response=$("$curl_bin" "${ACFS_EARLY_CURL_ARGS[@]}" --max-time 5 "$api_url" 2>/dev/null); then
        local commit_date=""

        local python3_bin=""
        python3_bin="$(acfs_early_system_binary_path python3 2>/dev/null || true)"
        if [[ -n "$python3_bin" ]]; then
            commit_date="$(builtin printf '%s' "$response" | "$python3_bin" -c \
                "import sys, json; print(json.load(sys.stdin).get('commit', {}).get('author', {}).get('date', ''))" \
                2>/dev/null || true)"
        else
            local grep_bin=""
            local head_bin=""
            local sed_bin=""
            grep_bin="$(acfs_early_system_binary_path grep 2>/dev/null || true)"
            head_bin="$(acfs_early_system_binary_path head 2>/dev/null || true)"
            sed_bin="$(acfs_early_system_binary_path sed 2>/dev/null || true)"
            if [[ -n "$grep_bin" && -n "$head_bin" && -n "$sed_bin" ]]; then
                commit_date="$(builtin printf '%s' "$response" \
                    | "$grep_bin" -o '"date":[[:space:]]*"[^"]*"' \
                    | "$head_bin" -n 1 \
                    | "$sed_bin" 's/.*"\([^"]*\)".*/\1/' || true)"
            fi
        fi

        if [[ -n "$commit_date" ]]; then
            ACFS_COMMIT_DATE="$commit_date"
            # Calculate age
            local now commit_ts age_seconds
            now=$(date +%s 2>/dev/null || echo 0)
            # Parse ISO 8601 date - handle both GNU and BSD date
            if date -d "$commit_date" +%s &>/dev/null; then
                # GNU date
                commit_ts=$(date -d "$commit_date" +%s 2>/dev/null || echo 0)
            else
                # BSD date - try simpler parsing
                commit_ts=$(date -j -f "%Y-%m-%dT%H:%M:%SZ" "$commit_date" +%s 2>/dev/null || echo 0)
            fi

            if [[ "$now" -gt 0 && "$commit_ts" -gt 0 ]]; then
                age_seconds=$((now - commit_ts))
                # Handle negative age (clock skew / future commit)
                if [[ $age_seconds -lt 0 ]]; then
                    ACFS_COMMIT_AGE="just now"
                elif [[ $age_seconds -lt 60 ]]; then
                    ACFS_COMMIT_AGE="${age_seconds}s ago"
                elif [[ $age_seconds -lt 3600 ]]; then
                    ACFS_COMMIT_AGE="$((age_seconds / 60))m ago"
                elif [[ $age_seconds -lt 86400 ]]; then
                    ACFS_COMMIT_AGE="$((age_seconds / 3600))h ago"
                else
                    ACFS_COMMIT_AGE="$((age_seconds / 86400))d ago"
                fi
            fi
        fi

    fi
    return 0
}

# ============================================================
# Install gum FIRST for beautiful UI from the start
# ============================================================
# Wait in the installer shell so its signal traps run promptly. The write end
# of this private pipe is also cancellation authority: closing it reaches the
# privileged supervisor even when sudo execs and the caller cannot signal it.
# Capture output in a private regular file, never a blocking command substitution.
# Args: output variable (empty to discard), trusted mktemp/rm, command and args.
acfs_wait_early_apt() {
    local output_var="$1" mktemp_bin="$2" rm_bin="$3"
    shift 3
    local output_file="" output_value="" command_status=0 launch_status=0
    local previous_pid=""
    local monitor_enabled=false signal_count=0
    # These locals are dynamically visible to the installer's signal handler.
    # Publish the active flag only after all ownership slots are initialized.
    local ACFS_EARLY_APT_PID="" ACFS_EARLY_APT_CONTROL_FD=""
    local ACFS_EARLY_APT_SIGNAL="" ACFS_EARLY_APT_SIGNAL_COUNT=0
    local ACFS_EARLY_APT_ACTIVE=true

    if [[ -n "$output_var" ]]; then
        [[ "$output_var" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]] || return 2
        printf -v "$output_var" '%s' ""
        # Pin the directory: an inherited TMPDIR may be owned by another user
        # who could replace the capture path before the child opens it.
        output_file="$("$mktemp_bin" /tmp/acfs-early-apt.XXXXXXXX)" || command_status=1
        [[ -n "$output_file" && -f "$output_file" && ! -L "$output_file" ]] || command_status=1
    fi

    if ((command_status == 0)) && [[ -z "$ACFS_EARLY_APT_SIGNAL" ]]; then
        # An asynchronous command still has foreground /dev/tty access when
        # job control is off. Keep sudo's original argv and authentication flow.
        [[ "$-" != *m* ]] || monitor_enabled=true
        set +m
        previous_pid="${!:-}"
        if { exec {ACFS_EARLY_APT_CONTROL_FD}> >(exec "$@" >"${output_file:-/dev/null}" 2>&1); }; then
            ACFS_EARLY_APT_PID=$!
        else
            launch_status=1
            # The pipe child can exist even if allocating its parent FD fails.
            # Reap that child after EOF cleanup, without waiting for an older
            # unrelated job when the fork itself left $! unchanged.
            if [[ "${!:-}" != "$previous_pid" ]]; then
                ACFS_EARLY_APT_PID="${!:-}"
            fi
        fi
        if [[ "$monitor_enabled" == true ]]; then
            set -m
        fi
        # A signal may have arrived between the fork and publishing its PID/FD.
        if [[ -n "$ACFS_EARLY_APT_SIGNAL" ]]; then
            _acfs_signal_handler "$ACFS_EARLY_APT_SIGNAL"
        fi
        if [[ -n "$ACFS_EARLY_APT_PID" ]]; then
            while :; do
                signal_count=$ACFS_EARLY_APT_SIGNAL_COUNT
                command_status=0
                wait "$ACFS_EARLY_APT_PID" || command_status=$?
                # A trapped signal interrupts wait before the child is reaped.
                # Retry only when a handler ran, preserving native exit codes.
                ((signal_count == ACFS_EARLY_APT_SIGNAL_COUNT)) && break
            done
            ACFS_EARLY_APT_PID=""
        fi
        ((launch_status == 0)) || command_status=$launch_status
    fi

    if [[ -n "$ACFS_EARLY_APT_CONTROL_FD" ]]; then
        exec {ACFS_EARLY_APT_CONTROL_FD}>&-
        ACFS_EARLY_APT_CONTROL_FD=""
    fi
    if [[ -n "$output_file" ]]; then
        if [[ -z "$ACFS_EARLY_APT_SIGNAL" ]]; then
            output_value="$(<"$output_file")"
            printf -v "$output_var" '%s' "$output_value"
        fi
        "$rm_bin" -f -- "$output_file" 2>/dev/null || true
    fi
    ACFS_EARLY_APT_ACTIVE=false
    if [[ -n "$ACFS_EARLY_APT_SIGNAL" ]]; then
        # Only now may ordinary cleanup mark interruption and release the lock.
        _acfs_signal_handler "$ACFS_EARLY_APT_SIGNAL"
    fi
    return "$command_status"
}

# Run in a dedicated foreground Bash after sudo, so authentication still uses
# the caller's terminal. Only apt/timeout detach; this shell receives terminal
# signals and forwards cancellation to timeout, which signals its whole group.
# Stdin is the parent's cancellation pipe; apt itself receives /dev/null.
# Args: trusted setsid, timeout, Bash and sleep paths, apt command and arguments.
acfs_run_early_apt() {
    local setsid_bin="$1"
    local timeout_bin="$2"
    local bash_bin="$3"
    local sleep_bin="$4"
    shift 4
    local apt_pid=""
    local apt_status=0
    local signal_status=0
    local apt_finished=false control_line="" read_status=0

    # An asynchronous child must not be a process-group leader before setsid:
    # then setsid execs timeout directly, and apt_pid is the timeout supervisor.
    set +m
    # Record signals even between spawning the child and publishing its PID.
    # Once published, signal immediately as well: a trap can run just before
    # wait starts, and must not leave that wait blocked for the full timeout.
    trap '((signal_status != 0)) || signal_status=130; [[ -z "$apt_pid" ]] || kill -TERM "$apt_pid" 2>/dev/null || true' INT
    trap '((signal_status != 0)) || signal_status=143; [[ -z "$apt_pid" ]] || kill -TERM "$apt_pid" 2>/dev/null || true' TERM
    trap '((signal_status != 0)) || signal_status=129; [[ -z "$apt_pid" ]] || kill -TERM "$apt_pid" 2>/dev/null || true' HUP
    # This dedicated shell has only one child. Arm before spawning so even an
    # immediately completed command cannot be missed by the control-pipe wait.
    trap 'apt_finished=true' CHLD

    if ((signal_status != 0)); then
        return "$signal_status"
    fi

    # Keep timeout's monitored child alive through the kill grace. apt can
    # exit on TERM while a dpkg/helper child ignores it and keeps the captured
    # output pipe open; monitoring apt directly would cancel kill escalation.
    # The guardian and apt share timeout's detached process group. Normal apt
    # completion returns its exact status without waiting for the kill grace.
    "$setsid_bin" --wait "$timeout_bin" --kill-after=10 300 "$bash_bin" -p -c '
        set +e
        set +m
        guardian_sleep=$1
        shift
        trap '\''trap "" HUP INT QUIT TERM; while :; do "$guardian_sleep" 1; done'\'' HUP INT QUIT TERM
        "$@" &
        child_pid=$!
        child_status=0
        wait "$child_pid" || child_status=$?
        exit "$child_status"
    ' acfs-early-apt-guardian "$sleep_bin" "$@" </dev/null &
    apt_pid=$!
    if ((signal_status != 0)); then
        kill -TERM "$apt_pid" 2>/dev/null || true
    fi
    while [[ "$apt_finished" != true ]] && ((signal_status == 0)); do
        # read is a Bash builtin: no polling subprocesses. Its short deadline
        # also handles shells that resume a read after the child's CHLD trap.
        if IFS= read -r -t 0.1 control_line; then
            continue
        else
            read_status=$?
        fi
        if ((read_status <= 128)); then
            # EOF means cancellation or parent death, including across sudo's
            # UID boundary. The privileged supervisor owns and signals timeout.
            signal_status=143
            kill -TERM "$apt_pid" 2>/dev/null || true
        fi
    done
    wait "$apt_pid" || apt_status=$?
    if ((signal_status != 0)); then
        # wait is interruptible. Reap the cancelled command before exiting;
        # timeout's kill grace also bounds a command that ignores SIGTERM.
        trap '' INT TERM HUP
        wait "$apt_pid" 2>/dev/null || true
        return "$signal_status"
    fi
    return "$apt_status"
}

install_gum_early() {
    # Already have gum? Great!
    if acfs_early_system_binary_path gum &>/dev/null; then
        HAS_GUM=true
        return 0
    fi

    # Respect dry-run / print-only modes: do not modify the system just to
    # improve UI.
    if [[ "${DRY_RUN:-false}" == "true" ]] || [[ "${PRINT_MODE:-false}" == "true" ]]; then
        return 0
    fi

    # Only attempt early gum install on Ubuntu systems (apt repo/key setup is
    # Ubuntu-specific). Preflight/ensure_ubuntu will stop execution later on
    # unsupported OS versions. Arch-family systems get gum via pacman in
    # install_cli_tools.
    if [[ "$ACFS_DISTRO_FAMILY" != "ubuntu" ]]; then
        return 0
    fi
    local version_id=""
    version_id="$(_acfs_os_release_field VERSION_ID)"
    local version_major="${version_id%%.*}"
    if [[ -z "$version_id" ]] || [[ "$version_major" -lt 22 ]]; then
        return 0
    fi

    local curl_bin=""
    local gpg_bin=""
    local apt_get_bin=""
    local timeout_bin=""
    local setsid_bin=""
    local env_bin=""
    local bash_bin=""
    local sleep_bin=""
    local mktemp_bin=""
    local rm_bin=""
    local mkdir_bin=""
    local tee_bin=""

    # Need curl to fetch gum - if curl isn't installed yet, skip early install
    # (gum will be installed later in install_cli_tools after ensure_base_deps)
    curl_bin="$(acfs_early_system_binary_path curl 2>/dev/null || true)"
    if [[ -z "$curl_bin" ]]; then
        return 0
    fi

    # Need gpg for apt key handling
    gpg_bin="$(acfs_early_system_binary_path gpg 2>/dev/null || true)"
    if [[ -z "$gpg_bin" ]]; then
        return 0
    fi

    # Need apt-get for installation
    apt_get_bin="$(acfs_early_system_binary_path apt-get 2>/dev/null || true)"
    if [[ -z "$apt_get_bin" ]]; then
        return 0
    fi
    timeout_bin="$(acfs_early_system_binary_path timeout 2>/dev/null || true)"
    if [[ -z "$timeout_bin" ]]; then
        return 0
    fi
    setsid_bin="$(acfs_early_system_binary_path setsid 2>/dev/null || true)"
    env_bin="$(acfs_early_system_binary_path env 2>/dev/null || true)"
    bash_bin="$(acfs_early_system_binary_path bash 2>/dev/null || true)"
    sleep_bin="$(acfs_early_system_binary_path sleep 2>/dev/null || true)"
    mktemp_bin="$(acfs_early_system_binary_path mktemp 2>/dev/null || true)"
    rm_bin="$(acfs_early_system_binary_path rm 2>/dev/null || true)"
    if [[ -z "$setsid_bin" || -z "$env_bin" || -z "$bash_bin" || -z "$sleep_bin" \
        || -z "$mktemp_bin" || -z "$rm_bin" ]]; then
        return 0
    fi
    mkdir_bin="$(acfs_early_system_binary_path mkdir 2>/dev/null || true)"
    tee_bin="$(acfs_early_system_binary_path tee 2>/dev/null || true)"
    if [[ -z "$mkdir_bin" || -z "$tee_bin" ]]; then
        return 0
    fi

    # Need root/sudo for apt operations
    local -a sudo_cmd=()
    local sudo_bin=""
    if [[ $EUID -ne 0 ]]; then
        sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
        if [[ -n "$sudo_bin" ]]; then
            sudo_cmd=("$sudo_bin")
        else
            # Can't install gum without sudo, fall back to plain output
            return 0
        fi
    fi

    local apt_runner=""
    apt_runner="$(declare -f acfs_run_early_apt)"
    apt_runner+=$'\nacfs_run_early_apt "$@"'

    echo -e "\033[0;90m    → Installing gum for enhanced UI...\033[0m" >&2

    # Step 1: Fetch Charm GPG key (with timeout)
    echo -e "\033[0;90m      ↳ Fetching Charm repository key...\033[0m" >&2
    "${sudo_cmd[@]}" "$mkdir_bin" -p /etc/apt/keyrings 2>/dev/null || true
    if ! "$curl_bin" "${ACFS_EARLY_CURL_ARGS[@]}" --connect-timeout 10 --max-time 30 \
        https://repo.charm.sh/apt/gpg.key 2>/dev/null | \
        "${sudo_cmd[@]}" "$gpg_bin" --batch --yes --dearmor -o /etc/apt/keyrings/charm.gpg 2>/dev/null; then
        echo -e "\033[0;33m      ⚠ Could not fetch Charm key (skipping gum, will retry later)\033[0m" >&2
        return 0
    fi

    # Step 2: Add apt repository (using DEB822 format to avoid .migrate warnings on upgrade)
    "${sudo_cmd[@]}" "$tee_bin" /etc/apt/sources.list.d/charm.sources > /dev/null 2>&1 << 'EOF'
Types: deb
URIs: https://repo.charm.sh/apt/
Suites: *
Components: *
Signed-By: /etc/apt/keyrings/charm.gpg
EOF

    # Step 3: Update apt (this can be slow on fresh systems)
    # Detach noninteractive apt from the controlling TTY to prevent SIGTTOU
    # stops. Keep ordinary timeout inside that session so its process-group
    # signal also reaches dpkg/helpers retaining the captured output pipe.
    # The foreground supervisor forwards terminal cancellation to that group.
    # sudo stays outside setsid: it may need the caller's terminal to prompt
    # or use cached credentials (#475). Set DEBIAN_FRONTEND after sudo, and
    # use privileged Bash mode to ignore startup files and imported functions.
    echo -e "\033[0;90m      ↳ Updating package lists (may take 30-60s on fresh systems)...\033[0m" >&2
    if ! acfs_wait_early_apt "" "$mktemp_bin" "$rm_bin" \
        "${sudo_cmd[@]}" "$env_bin" DEBIAN_FRONTEND=noninteractive "$bash_bin" -p -c "$apt_runner" \
        acfs-early-apt "$setsid_bin" "$timeout_bin" "$bash_bin" "$sleep_bin" "$apt_get_bin" \
        -o DPkg::Lock::Timeout=120 update -y -o Dpkg::Progress-Fancy="0" -o APT::Color="0"; then
        # Reset terminal line position in case apt left cursor in bad state
        echo -e "\r\033[K\033[0;33m      ⚠ apt-get update slow/failed (skipping gum, will retry later)\033[0m" >&2
        return 0
    fi

    # Step 4: Install gum
    # Use DEBIAN_FRONTEND=noninteractive and disable fancy progress to prevent
    # terminal cursor position issues when apt-get fails or times out
    echo -e "\033[0;90m      ↳ Installing gum package...\033[0m" >&2
    local apt_output
    if acfs_wait_early_apt apt_output "$mktemp_bin" "$rm_bin" \
        "${sudo_cmd[@]}" "$env_bin" DEBIAN_FRONTEND=noninteractive "$bash_bin" -p -c "$apt_runner" \
        acfs-early-apt "$setsid_bin" "$timeout_bin" "$bash_bin" "$sleep_bin" "$apt_get_bin" \
        -o DPkg::Lock::Timeout=120 install -y -o Dpkg::Progress-Fancy="0" -o APT::Color="0" gum; then
        HAS_GUM=true
        # Reset terminal line position and show success
        echo -e "\r\033[K\033[0;32m    ✓ gum installed - enhanced UI enabled!\033[0m" >&2
    else
        # Reset terminal line position in case apt left cursor in bad state
        echo -e "\r\033[K\033[0;33m      ⚠ gum install failed (continuing without enhanced UI)\033[0m" >&2
        # Show brief reason if available (e.g., "Unable to locate package", timeout, etc.)
        if echo "$apt_output" | grep -qi "unable to locate\|not found\|timeout"; then
            echo -e "\033[0;90m        (Charm repository may be unavailable or package not found)\033[0m" >&2
        fi
    fi
}

# ============================================================
# ASCII Art Banner
# ============================================================
print_banner() {
    # Ensure terminal is in a clean state before printing banner
    # (previous apt/dpkg operations may have left cursor in bad position)
    echo -e "\r\033[K" >&2

    # Build version line with proper padding (63 chars inner width)
    local version_text="Agentic Coding Flywheel Setup v${ACFS_VERSION}"
    local padding=$(( (63 - ${#version_text}) / 2 ))
    local version_line
    version_line=$(printf "║%*s%s%*s║" "$padding" "" "$version_text" "$((63 - padding - ${#version_text}))" "")

    # Build commit info line
    local commit_text=""
    if [[ -n "$ACFS_COMMIT_SHA" && "$ACFS_COMMIT_SHA" != "(unknown)" ]]; then
        commit_text="Commit: ${ACFS_COMMIT_SHA}"
        if [[ -n "$ACFS_COMMIT_AGE" ]]; then
            commit_text="${commit_text} (${ACFS_COMMIT_AGE})"
        fi
    fi
    local commit_padding=$(( (63 - ${#commit_text}) / 2 ))
    local commit_line
    if [[ -n "$commit_text" ]]; then
        commit_line=$(printf "║%*s%s%*s║" "$commit_padding" "" "$commit_text" "$((63 - commit_padding - ${#commit_text}))" "")
    else
        commit_line="║                                                               ║"
    fi

    local banner="
╔═══════════════════════════════════════════════════════════════╗
║                                                               ║
║     █████╗  ██████╗███████╗███████╗                           ║
║    ██╔══██╗██╔════╝██╔════╝██╔════╝                           ║
║    ███████║██║     █████╗  ███████╗                           ║
║    ██╔══██║██║     ██╔══╝  ╚════██║                           ║
║    ██║  ██║╚██████╗██║     ███████║                           ║
║    ╚═╝  ╚═╝ ╚═════╝╚═╝     ╚══════╝                           ║
║                                                               ║
${version_line}
${commit_line}
║                                                               ║
╚═══════════════════════════════════════════════════════════════╝
"

    printf '%b%s%b\n' "$BLUE" "$banner" "$NC" >&2
}

# Doctor can fetch only from the canonical repository. Confirm that the
# remotely suggested commit contains the exact runtime ledger verified here.
# Source-kind environment hints alone cannot establish repository provenance.
acfs_bind_checkpoint_source() {
    local digest="$ACFS_TRUSTED_INTERNAL_LEDGER_SHA256"
    local candidate="" pin="" published_digest="" curl_bin=""
    if [[ "${ACFS_VERIFIED_BOOTSTRAP_SOURCE:-}" == remote &&
          "${ACFS_LOCAL_ARCHIVE_SOURCE:-false}" != true &&
          "$ACFS_REPO_OWNER/$ACFS_REPO_NAME" == Dicklesworthstone/agentic_coding_flywheel_setup &&
          "$ACFS_REF" =~ ^[0-9a-f]{40}$ ]]; then
        candidate="$ACFS_REF"
        local ledger_url="https://raw.githubusercontent.com/$ACFS_REPO_OWNER/$ACFS_REPO_NAME/$candidate/scripts/generated/internal_checksums.sh"
        curl_bin=$(acfs_early_system_binary_path curl 2>/dev/null || true)
        if [[ -n "$curl_bin" ]] && published_digest=$(
            set -o pipefail
            "$curl_bin" -q --proto '=https' --connect-timeout 6 --max-time 10 --max-filesize 4194304 -fsS "$ledger_url" |
                acfs_calculate_file_sha256 /dev/stdin
        ); then
            if [[ "$published_digest" == "$digest" ]]; then
                pin="$candidate"
            else
                # Contradictory bytes invalidate a cached pin. Only an
                # unavailable lookup may fall back to a matching saved binding.
                candidate=""
            fi
        fi
    fi
    state_bind_installer_source "$digest" "$pin" "$candidate"
}

# ============================================================
# Pinned Ref Output (bd-31ps.8.1)
# Prints resolved SHA and copy-pasteable pinned command
# ============================================================
print_pinned_ref() {
    local sha="${ACFS_COMMIT_SHA_FULL:-$ACFS_COMMIT_SHA}"

    if [[ -z "$sha" || "$sha" == "(unknown)" || "$sha" == "(curl not available)" ]]; then
        echo "Error: Could not resolve ref '$ACFS_REF' to SHA" >&2
        echo "" >&2
        echo "Possible causes:" >&2
        echo "  - Invalid ref (branch, tag, or SHA)" >&2
        echo "  - GitHub API rate limit or network issue" >&2
        echo "" >&2
        echo "Try:" >&2
        echo "  export ACFS_REF=main  # use main branch" >&2
        echo "  export ACFS_REF=v1.0  # use a tag" >&2
        exit 1
    fi

    local short_sha="${sha:0:12}"
    local install_url="https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${sha}/install.sh"

    echo ""
    echo "═════════════════════════════════════════════════════════════════"
    echo "                    ACFS Pinned Reference"
    echo "═════════════════════════════════════════════════════════════════"
    echo ""
    echo "  Requested ref:  ${ACFS_REF_INPUT:-$ACFS_REF}"
    echo "  Resolved SHA:   ${short_sha}"
    if [[ -n "${ACFS_COMMIT_SHA_FULL:-}" ]]; then
        echo "  Full SHA:       ${ACFS_COMMIT_SHA_FULL}"
    fi
    if [[ -n "${ACFS_COMMIT_DATE:-}" ]]; then
        echo "  Commit date:    ${ACFS_COMMIT_DATE}"
    fi
    if [[ -n "${ACFS_COMMIT_AGE:-}" ]]; then
        echo "  Commit age:     ${ACFS_COMMIT_AGE}"
    fi
    echo ""
    echo "─────────────────────────────────────────────────────────────────"
    echo "Copy-paste this command to install from this exact commit:"
    echo ""
    echo "  curl -fsSL \"${install_url}\" | bash -s -- --yes --mode vibe --ref \"${sha}\""
    echo ""
    echo "─────────────────────────────────────────────────────────────────"
    echo ""
    echo "Tip: Pinned refs ensure reproducible installs across machines."
    echo "     Use tags (e.g., v1.0.0) for stable releases."
    echo ""
}

# ============================================================
# Logging functions
# An install prints hundreds of these lines, so they don't start gum: it takes
# up to a third of a second each time, and it prints no color here because
# acfs_log_init sends stderr through tee.
# ============================================================
log_step() {
    local step="${1:-}"
    local message="${2:-}"

    # Allow single-arg usage: treat the arg as the message
    if [[ -z "$message" ]]; then
        message="$step"
        step="*"
    fi

    printf '%b[%s]%b %s\n' "$BLUE" "$step" "$NC" "$message" >&2
}

log_detail() {
    printf '%b    → %s%b\n' "$GRAY" "$1" "$NC" >&2
}

log_info() {
    log_detail "$1"
}

log_success() {
    printf '%b✓ %s%b\n' "$GREEN" "$1" "$NC" >&2
}

log_warn() {
    printf '%b⚠ %s%b\n' "$YELLOW" "$1" "$NC" >&2
}

log_error() {
    printf '%b✖ %s%b\n' "$RED" "$1" "$NC" >&2
}

log_fatal() {
    log_error "$1"
    exit 1
}

# Append a selection argument to ARRAY, accepting one id, a comma-separated
# list, or a whitespace-separated list (#398). The flags are repeatable, but
# `--print-plan` echoes the parsed selection space-separated, so a list reads
# like it was accepted; rejecting one as a single unknown id was a papercut
# with no upside. Empty items between separators are ignored so `a,,b` and a
# trailing comma behave.
append_comma_or_space_separated() {
    local -n _target="$1"
    local raw="$2" flag="$3" item="" added=0
    local -a items=()
    IFS=', ' read -r -a items <<<"$raw"
    for item in "${items[@]}"; do
        if [[ -n "$item" ]]; then
            _target+=("$item")
            added=$((added + 1))
        fi
    done
    if [[ "$added" -eq 0 ]]; then
        log_fatal "$flag requires at least one non-empty value (got: $raw)"
    fi
}

log_section() {
    printf '\n%b═══ %s ═══%b\n' "$BLUE" "$1" "$NC" >&2
}

# ============================================================
# Log file capture (tee stderr to file)
# ============================================================

# Initialize log file capture: tee stderr to a timestamped log file.
# After calling, all stderr output is captured to ACFS_LOG_FILE.
acfs_log_init() {
    local log_dir="${1:-${ACFS_HOME:+${ACFS_HOME}/logs}}"
    local saved_stderr_fd=""

    # Fallback if ACFS_HOME not set or empty
    if [[ -z "$log_dir" ]]; then
        log_dir="${ACFS_LOG_DIR:-/var/log/acfs}"
    fi

    ACFS_LOG_INITIALIZED=false
    ACFS_LOG_STDERR_CAPTURED=false
    ACFS_LOG_ORIGINAL_STDERR_FD=""

    # Create log directory
    mkdir -p "$log_dir" 2>/dev/null || return 1

    ACFS_LOG_FILE="${log_dir}/install-$(date +%Y%m%d_%H%M%S).log"
    export ACFS_LOG_FILE

    # Write log header
    {
        printf '=== ACFS Install Log ===\n'
        printf 'Started: %s\n' "$(date -Iseconds)"
        printf 'Version: %s\n' "${ACFS_VERSION:-unknown}"
        printf 'User: %s\n' "${TARGET_USER:-unknown}"
        printf 'Home: %s\n' "${TARGET_HOME:-unknown}"
        printf 'Mode: %s\n' "${MODE:-unknown}"
        printf 'Bash: %s\n' "${BASH_VERSION:-unknown}"
        printf '========================\n\n'
    } > "$ACFS_LOG_FILE" 2>/dev/null || return 1
    ACFS_LOG_INITIALIZED=true

    # Fix ownership so target user can read logs
    if [[ -n "${TARGET_USER:-}" ]] && [[ "$(id -u)" -eq 0 ]]; then
        chown "${TARGET_USER}:${TARGET_USER}" "$log_dir" "$ACFS_LOG_FILE" 2>/dev/null || true
    fi

    # Tee stderr: all stderr output goes to both terminal and log file.
    # fd 3 = original stderr (preserved for terminal output).
    #
    # NOTE: Process substitution >(tee ...) can fail on some systems
    # (especially Ubuntu 25.04 with bash 5.3+). We use a subshell guard
    # to prevent set -e from exiting the entire script on failure.
    # If tee logging fails, we fall back to simple file redirection.
    local tee_logging_ok=false
    if command -v tee >/dev/null 2>&1; then
        # Test if process substitution works before committing to it.
        # On bash 5.3+, bare `exec` under set -e can exit the script
        # before `if` catches the failure, so we test in a subshell.
        # shellcheck disable=SC2261
        if (exec 3>&1; echo test > >(cat >/dev/null)) 2>/dev/null; then
            # Process substitution works - set up tee logging
            # Save original stderr first. Use an ACFS-owned dynamic fd instead
            # of fd 3, because BATS and other callers may already own fd 3.
            if exec {saved_stderr_fd}>&2; then
                ACFS_LOG_ORIGINAL_STDERR_FD="$saved_stderr_fd"
                # Now redirect stderr to tee (which sends to both log and original stderr)
                # shellcheck disable=SC2261
                # Use subshell test first to prevent exec from exiting under bash 5.3+
                if (set +e; exec 2> >(tee -a "$ACFS_LOG_FILE" >&"$saved_stderr_fd")) 2>/dev/null; then
                    if exec 2> >(tee -a "$ACFS_LOG_FILE" >&"$saved_stderr_fd"); then
                        tee_logging_ok=true
                        ACFS_LOG_STDERR_CAPTURED=true
                    fi
                fi
            fi
        fi
    fi

    if [[ "$tee_logging_ok" != "true" ]]; then
        if [[ -n "${ACFS_LOG_ORIGINAL_STDERR_FD:-}" ]]; then
            { exec {ACFS_LOG_ORIGINAL_STDERR_FD}>&-; } 2>/dev/null || true
            ACFS_LOG_ORIGINAL_STDERR_FD=""
        fi
        # Fallback: redirect stderr to both terminal (via original fd) and log file
        # This is less elegant but works on all bash versions
        echo "Note: Tee logging unavailable on this system, using fallback" >&2 || true
        # Save original stderr, then append to log file for each command
        # We'll rely on explicit logging calls instead of automatic tee
        ACFS_LOG_FALLBACK=true
        export ACFS_LOG_FALLBACK
    fi

    log_detail "Log file: $ACFS_LOG_FILE"
}

# Close log file capture and restore stderr.
# Strips ANSI color codes from the log for clean text output.
acfs_log_close() {
    # Restore only an fd that acfs_log_init opened. Callers and test harnesses
    # often use fd 3 themselves; inheriting it must not make us redirect/close it.
    if [[ "${ACFS_LOG_STDERR_CAPTURED:-false}" == "true" && -n "${ACFS_LOG_ORIGINAL_STDERR_FD:-}" ]]; then
        exec 2>&"${ACFS_LOG_ORIGINAL_STDERR_FD}" || true
        { exec {ACFS_LOG_ORIGINAL_STDERR_FD}>&-; } 2>/dev/null || true
        ACFS_LOG_ORIGINAL_STDERR_FD=""
        ACFS_LOG_STDERR_CAPTURED=false
    fi

    if [[ "${ACFS_LOG_INITIALIZED:-false}" == "true" && -n "${ACFS_LOG_FILE:-}" && -f "$ACFS_LOG_FILE" ]]; then
        # Strip ANSI escape codes for clean log
        sed -i $'s/\033\[[0-9;]*m//g' "$ACFS_LOG_FILE" 2>/dev/null || true

        # Append footer
        {
            printf '\n========================\n'
            printf 'Finished: %s\n' "$(date -Iseconds)"
            printf '========================\n'
        } >> "$ACFS_LOG_FILE"

        # Fix ownership
        if [[ -n "${TARGET_USER:-}" ]] && [[ "$(id -u)" -eq 0 ]]; then
            chown "${TARGET_USER}:${TARGET_USER}" "$ACFS_LOG_FILE" 2>/dev/null || true
        fi
    fi
    ACFS_LOG_INITIALIZED=false
}

# ============================================================
# Install summary JSON (bd-31ps.3.2)
# ============================================================

# Emit a local performance budget artifact derived from an install summary.
# Usage: acfs_performance_budget_emit <summary_file>
# Output: ~/.acfs/logs/performance_budget_<timestamp>.json
acfs_performance_budget_emit() {
    local summary_file="$1"

    command -v jq &>/dev/null || return 0
    [[ -f "$summary_file" ]] || return 0

    local summary_dir summary_base budget_suffix budget_file generated_at
    summary_dir="$(dirname "$summary_file")"
    summary_base="$(basename "$summary_file")"
    budget_suffix="${summary_base#install_summary_}"
    if [[ "$budget_suffix" == "$summary_base" ]]; then
        budget_suffix="$(date +%Y%m%d_%H%M%S).json"
    fi
    budget_file="${summary_dir}/performance_budget_${budget_suffix}"
    generated_at="$(date -Iseconds)"

    jq -n \
        --slurpfile summary "$summary_file" \
        --arg generated_at "$generated_at" \
        --arg source_summary "$summary_base" '
        ($summary[0] // {}) as $s |
        def budget_status($actual; $warn; $fail):
            if ($actual == null) then "unknown"
            elif ($actual >= $fail) then "fail"
            elif ($actual >= $warn) then "warn"
            else "pass"
            end;
        def aggregate_status($items):
            if any($items[]?; .status == "fail") then "fail"
            elif any($items[]?; .status == "warn") then "warn"
            elif any($items[]?; .status == "unknown") then "unknown"
            else "pass"
            end;
        ($s.total_seconds // null) as $total_seconds |
        2700 as $total_warn |
        4500 as $total_fail |
        900 as $phase_warn |
        1800 as $phase_fail |
        [
            {
                name: "total_duration_seconds",
                actual: $total_seconds,
                warn: $total_warn,
                fail: $total_fail,
                unit: "seconds",
                status: budget_status($total_seconds; $total_warn; $total_fail)
            }
        ] as $budgets |
        (($s.phases // []) | map({
            id: (.id // "unknown"),
            duration_seconds: (.duration_seconds // null),
            warn_seconds: $phase_warn,
            fail_seconds: $phase_fail,
            status: budget_status((.duration_seconds // null); $phase_warn; $phase_fail)
        })) as $phases |
        {
            schema_version: 1,
            generated_at: $generated_at,
            threshold_profile: "installer_factory_v1",
            status: aggregate_status($budgets + $phases),
            scenario: {
                kind: "installer",
                backend: "local",
                ubuntu_final: ($s.environment.ubuntu_version // "unknown"),
                mode: ($s.environment.mode // "unknown"),
                host_class: "unknown"
            },
            run: {
                run_id: ($source_summary | sub("^install_summary_"; "") | sub("\\.json$"; "")),
                acfs_version: ($s.environment.acfs_version // "unknown"),
                completed_at: ($s.timestamp // null),
                duration_seconds: $total_seconds,
                install_status: ($s.status // "unknown")
            },
            budgets: $budgets,
            phases: $phases,
            probes: [],
            resources: [],
            artifacts: [
                {
                    path: $source_summary,
                    kind: "source_summary",
                    redacted: true
                }
            ],
            comparison: {
                baseline_source: "none",
                delta_pct: null,
                status: "unknown"
            },
            recommendations: []
        }' > "$budget_file" 2>/dev/null || return 0

    ACFS_PERFORMANCE_BUDGET_FILE="$budget_file"
    export ACFS_PERFORMANCE_BUDGET_FILE

    if [[ -n "${TARGET_USER:-}" ]] && [[ "$(id -u)" -eq 0 ]]; then
        chown "${TARGET_USER}:${TARGET_USER}" "$budget_file" 2>/dev/null || true
    fi

    log_detail "Performance budget: $budget_file"
}

# Emit a JSON summary of the install run for downstream tooling.
# Usage: acfs_summary_emit <status> [total_seconds]
#   status: "success" or "failure"
#   total_seconds: total wall-clock time (optional, default 0)
# Output: ~/.acfs/logs/install_summary_<timestamp>.json
acfs_summary_emit() {
    local status="$1"
    local total_seconds="${2:-0}"

    # Require jq (installed by ensure_base_deps before phases run)
    command -v jq &>/dev/null || return 1

    local resolved_target_home=""
    local explicit_target_home=""
    if [[ -n "${TARGET_HOME:-}" ]] && [[ "${TARGET_HOME}" == /* ]] && [[ "${TARGET_HOME}" != "/" ]]; then
        explicit_target_home="${TARGET_HOME%/}"
    fi
    resolved_target_home="$(acfs_home_for_user "${TARGET_USER:-ubuntu}" "$explicit_target_home" 2>/dev/null || true)"
    resolved_target_home="${resolved_target_home%/}"
    if [[ -z "$resolved_target_home" ]] || [[ "$resolved_target_home" == "/" ]] || [[ "$resolved_target_home" != /* ]]; then
        return 1
    fi

    local summary_home="${ACFS_HOME:-}"
    if [[ -z "$summary_home" ]]; then
        summary_home="${resolved_target_home}/.acfs"
    fi

    local summary_dir="${summary_home}/logs"
    mkdir -p "$summary_dir" 2>/dev/null || return 1

    ACFS_SUMMARY_FILE="${summary_dir}/install_summary_$(date +%Y%m%d_%H%M%S).json"
    export ACFS_SUMMARY_FILE

    # Read phase data from state.json if available
    local phases_json="[]"
    local failure_json="null"
    if [[ -f "${ACFS_STATE_FILE:-}" ]] && command -v jq &>/dev/null; then
        # Build phases array: [{id, name, duration_seconds}] in completion order
        phases_json=$(jq -r '
            (.completed_phases // []) as $completed |
            (.phase_durations // {}) as $durations |
            [$completed[] | {id: ., duration_seconds: ($durations[.] // null)}]
        ' "$ACFS_STATE_FILE" 2>/dev/null) || phases_json="[]"

        # Build failure object if present with precise resume hint (bd-31ps.9.1)
        local failed_phase
        failed_phase=$(jq -r '.failed_phase // empty' "$ACFS_STATE_FILE" 2>/dev/null) || true
        if [[ -n "$failed_phase" ]]; then
            local resume_hint
            resume_hint=$(generate_resume_hint "$failed_phase" "")
            failure_json=$(jq -n \
                --arg phase "$failed_phase" \
                --arg step "$(jq -r '.failed_step // empty' "$ACFS_STATE_FILE" 2>/dev/null)" \
                --arg error "$(jq -r '.failed_error // empty' "$ACFS_STATE_FILE" 2>/dev/null)" \
                --arg resume_hint "$resume_hint" \
                '{phase: $phase, step: (if $step == "" then null else $step end), error: (if $error == "" then null else $error end), resume_hint: $resume_hint}')
        fi
    fi

    # Get Ubuntu version
    local ubuntu_version="unknown"
    if command -v lsb_release &>/dev/null; then
        ubuntu_version=$(lsb_release -rs 2>/dev/null) || ubuntu_version="unknown"
    fi

    # Construct the summary JSON
    jq -n \
        --argjson schema_version 1 \
        --arg status "$status" \
        --arg timestamp "$(date -Iseconds)" \
        --argjson total_seconds "$total_seconds" \
        --arg acfs_version "${ACFS_VERSION:-unknown}" \
        --arg mode "${MODE:-unknown}" \
        --arg ubuntu_version "$ubuntu_version" \
        --arg target_user "${TARGET_USER:-unknown}" \
        --arg target_home "${resolved_target_home:-unknown}" \
        --argjson phases "$phases_json" \
        --argjson failure "$failure_json" \
        --arg log_file "${ACFS_LOG_FILE:-}" \
        '{
            schema_version: $schema_version,
            status: $status,
            timestamp: $timestamp,
            total_seconds: $total_seconds,
            environment: {
                acfs_version: $acfs_version,
                mode: $mode,
                ubuntu_version: $ubuntu_version,
                target_user: $target_user,
                target_home: $target_home
            },
            phases: $phases,
            failure: $failure,
            log_file: (if $log_file != "" then $log_file else null end)
        }' > "$ACFS_SUMMARY_FILE" 2>/dev/null || return 1

    # Fix ownership so target user can read
    if [[ -n "${TARGET_USER:-}" ]] && [[ "$(id -u)" -eq 0 ]]; then
        chown "${TARGET_USER}:${TARGET_USER}" "$ACFS_SUMMARY_FILE" 2>/dev/null || true
    fi

    acfs_performance_budget_emit "$ACFS_SUMMARY_FILE" 2>/dev/null || true

    log_detail "Summary: $ACFS_SUMMARY_FILE"
}

# ============================================================
# Resume Hint Generation (bd-31ps.9.1)
# ============================================================
# Generates a precise, copyable command to resume installation from failure.
# Includes all relevant flags to reproduce the original invocation.
generate_resume_hint() {
    local failed_phase="${1:-}"
    local failed_step="${2:-}"

    # Start with base command
    local cmd=""
    local install_url=""
    local install_url_q=""
    local arg_q=""
    local resume_ref=""
    local resume_repo_owner="${ACFS_REPO_OWNER:-Dicklesworthstone}"
    local resume_repo_name="${ACFS_REPO_NAME:-agentic_coding_flywheel_setup}"
    local replay_env="" env_name="" env_value=""
    local -a resume_args=(--resume)

    # A copied command may run in a fresh login shell, where the original
    # target, custom checkpoint and repository are no longer exported. Bind those values
    # to the installer process (not curl), so it validates and resumes the same
    # installation instead of loading another user's/default module scope.
    for env_name in TARGET_USER TARGET_HOME ACFS_HOME ACFS_STATE_FILE ACFS_BIN_DIR ACFS_REPO_OWNER ACFS_REPO_NAME; do
        env_value="${!env_name:-}"
        [[ -n "$env_value" ]] || continue
        printf -v env_value '%q' "$env_value"
        replay_env+="$env_name=$env_value "
    done

    # A verified archive child has a temporary SCRIPT_DIR, but its logical
    # origin is still the streamed installer. Never suggest that deleted path.
    local logical_streamed=false
    if [[ -z "${SCRIPT_DIR:-}" ]] \
        || [[ "${ACFS_VERIFIED_BOOTSTRAP_SOURCE:-}" == "remote" ]] \
        || [[ "${ACFS_VERIFIED_BOOTSTRAP_SOURCE:-}" == "local_archive" ]]; then
        logical_streamed=true
    fi

    # Prefer curl|bash one-liner for logical streamed invocations; local script
    # only for a durable local checkout.
    if [[ "$logical_streamed" == "true" ]]; then
        # curl|bash invocation - use one-liner format
        cmd="curl -q -fsSL"
        if [[ -n "${ACFS_COMMIT_SHA_FULL:-}" ]]; then
            # Pin to exact commit SHA for reproducibility
            install_url="https://raw.githubusercontent.com/${resume_repo_owner}/${resume_repo_name}/${ACFS_COMMIT_SHA_FULL}/install.sh"
        elif [[ -n "${ACFS_REF_INPUT:-}" && "${ACFS_REF_INPUT}" != "main" ]]; then
            install_url="https://raw.githubusercontent.com/${resume_repo_owner}/${resume_repo_name}/${ACFS_REF_INPUT}/install.sh"
        elif [[ "$resume_repo_owner" != "Dicklesworthstone" ]] \
            || [[ "$resume_repo_name" != "agentic_coding_flywheel_setup" ]]; then
            install_url="https://raw.githubusercontent.com/${resume_repo_owner}/${resume_repo_name}/${ACFS_REF_INPUT:-main}/install.sh"
        else
            install_url="https://acfs.sh"
        fi
        printf -v install_url_q '%q' "$install_url"
        cmd="$cmd $install_url_q"
        cmd="$cmd | ${replay_env}bash -p -s --"
    else
        # Local script invocation
        local local_install
        local_install="${SCRIPT_DIR%/}/install.sh"
        printf -v local_install '%q' "$local_install"
        cmd="${replay_env}bash $local_install"
    fi

    # Always add --resume flag (skips completed phases via state.json)

    # An explicit/profile-selected vibe mode must not silently revert to a
    # saved safe mode when replayed before the checkpoint was updated. Keep
    # the short default hint only when no policy has been selected or loaded.
    if [[ "${MODE:-vibe}" != vibe || "${ACFS_MODE_EXPLICIT:-false}" == true \
        || -n "${ACFS_SELECTED_PROFILE:-}" || -n "${ACFS_STATE_INSTALL_MODE:-}" ]]; then
        resume_args+=(--mode "${MODE:-vibe}")
    fi

    # Propagate --ref even for main so a receiving shell's ACFS_REF cannot
    # change the bootstrap after curl has downloaded the intended installer.
    if [[ "$logical_streamed" == "true" && -n "${ACFS_COMMIT_SHA_FULL:-}" ]]; then
        resume_ref="$ACFS_COMMIT_SHA_FULL"
    else
        resume_ref="${ACFS_REF_INPUT:-main}"
    fi
    resume_args+=(--ref "$resume_ref")

    # Preserve known checksum metadata, including main: a receiving shell's
    # ACFS_CHECKSUMS_REF is treated as explicit before --ref is parsed. The
    # verified handoff pinned that ref to one commit for this run; a resume has
    # to see what was approved since, so it gets the ref the user started with.
    local resume_checksums_ref="${ACFS_BOOTSTRAP_ORIGINAL_CHECKSUMS_REF:-${ACFS_CHECKSUMS_REF:-}}"
    if [[ -n "$resume_checksums_ref" ]]; then
        resume_args+=(--checksums-ref "$resume_checksums_ref")
    fi
    if [[ -n "${ACFS_VERIFIED_INSTALLER_CACHE:-}" ]]; then
        resume_args+=(--verified-installer-cache "$ACFS_VERIFIED_INSTALLER_CACHE")
    fi
    if [[ "${ACFS_VERIFIED_BOOTSTRAP_SOURCE:-}" == "local_archive" ]] \
        && [[ -n "${ACFS_BOOTSTRAP_ORIGINAL_ARCHIVE_PATH:-}" ]]; then
        resume_args+=(--bootstrap-archive "$ACFS_BOOTSTRAP_ORIGINAL_ARCHIVE_PATH")
    fi

    # Preserve manifest selection semantics. A targeted failed install must
    # not suggest a resume command that silently expands into the full default
    # installation plan.
    local selection=""
    local selected_profile_has_selectors=false
    if [[ -n "${ACFS_SELECTED_PROFILE:-}" ]]; then
        # Even a defaults-only profile overrides the persisted module scope.
        # Replay it alongside any explicit roots the profile permits.
        resume_args+=(--profile "$ACFS_SELECTED_PROFILE")
        if [[ -n "${ACFS_PROFILE_ONLY_MODULES["$ACFS_SELECTED_PROFILE"]:-}" \
            || -n "${ACFS_PROFILE_ONLY_PHASES["$ACFS_SELECTED_PROFILE"]:-}" ]]; then
            selected_profile_has_selectors=true
        fi
    fi
    if [[ "$selected_profile_has_selectors" != "true" && "${ONLY_MODULES+x}" == "x" ]]; then
        for selection in "${ONLY_MODULES[@]}"; do
            resume_args+=(--only "$selection")
        done
    fi
    if [[ "$selected_profile_has_selectors" != "true" && "${ONLY_PHASES+x}" == "x" ]]; then
        for selection in "${ONLY_PHASES[@]}"; do
            resume_args+=(--only-phase "$selection")
        done
    fi
    if [[ "${SKIP_MODULES+x}" == "x" ]]; then
        for selection in "${SKIP_MODULES[@]}"; do
            resume_args+=(--skip "$selection")
        done
    fi
    [[ "${NO_DEPS:-false}" == "true" ]] && resume_args+=(--no-deps)

    # Resume an explicitly requested release upgrade with the same destination.
    # --resume alone does not opt into upgrades, including a pending pre-upgrade
    # reboot. Keep --skip-ubuntu-upgrade below so an original skip still wins.
    if [[ "${TARGET_UBUNTU_VERSION_EXPLICIT:-false}" == true ]]; then
        resume_args+=(--target-ubuntu "$TARGET_UBUNTU_VERSION")
    fi

    # Add skip flags that were used
    [[ "${SKIP_POSTGRES:-false}" == "true" ]] && resume_args+=(--skip-postgres)
    [[ "${SKIP_VAULT:-false}" == "true" ]] && resume_args+=(--skip-vault)
    [[ "${SKIP_CLOUD:-false}" == "true" ]] && resume_args+=(--skip-cloud)
    [[ "${SKIP_PREFLIGHT:-false}" == "true" ]] && resume_args+=(--skip-preflight)
    [[ "${SKIP_UBUNTU_UPGRADE:-false}" == "true" ]] && resume_args+=(--skip-ubuntu-upgrade)

    # Add --yes if original run was non-interactive
    [[ "${YES_MODE:-false}" == "true" ]] && resume_args+=(--yes)

    # Add --strict if it was set
    [[ "${STRICT_MODE:-false}" == "true" || "${ACFS_STRICT_MODE:-false}" == "true" ]] && resume_args+=(--strict)

    for arg_q in "${resume_args[@]}"; do
        printf -v arg_q '%q' "$arg_q"
        cmd="$cmd $arg_q"
    done

    echo "$cmd"
}

acfs_install_run_has_failures() {
    if [[ "${SMOKE_TEST_FAILED:-false}" == "true" ]] \
        || [[ ${#ACFS_PHASE_FAILURES[@]} -gt 0 ]] \
        || [[ ${#ACFS_MODULE_FAILURES[@]} -gt 0 ]]; then
        return 0
    fi
    # A new process has empty reporting arrays. Persisted required failures
    # and interrupted phases must still prevent a resumed run claiming success.
    if [[ "${DRY_RUN:-false}" != "true" ]] && type -t state_has_required_failures &>/dev/null; then
        state_has_required_failures && return 0
    fi
    return 1
}

# Terminal exit status of a finished run (returned, not exited): 0 when clean;
# 2 when the only thing that went wrong is that SOME (not all) of the
# explicitly requested --only modules failed, so callers can tell a partial
# result from a total failure (#357/#373); 1 for every other failure.
acfs_install_terminal_exit_status() {
    acfs_install_run_has_failures || return 0
    if [[ "${ACFS_INSTALL_PARTIAL_FAILURE:-0}" == "1" ]] \
        && [[ "${SMOKE_TEST_FAILED:-false}" != "true" ]] \
        && [[ ${#ACFS_PHASE_FAILURES[@]} -le 1 ]]; then
        return 2
    fi
    return 1
}

# A reboot continuation needs positive evidence of the installer's decision:
# inspection, attaching to another run and scheduling a reboot can all exit 0.
# Reopen the root-owned attempt directory only at the terminal decision. No
# writable receipt descriptor is inherited by target-user installation steps.
acfs_record_continue_outcome() {
    [[ -n "${ACFS_INSTALL_ATTEMPT:-}" ]] || return 0
    /usr/bin/python3 -I - "$ACFS_INSTALL_ATTEMPT" "$1" <<'ACFS_CONTINUE_OUTCOME_PY'
import os
import re
import sys

attempt, outcome = sys.argv[1:]
if (os.geteuid() != 0 or not re.fullmatch(r"install-attempt\.[A-Za-z0-9]{10}", attempt)
        or outcome not in ("completed", "declined")):
    sys.exit("Invalid ACFS continuation attempt or outcome")

flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
directory = os.open("/", flags)
for component in ("var", "lib", "acfs", attempt):
    child = os.open(component, flags, dir_fd=directory)
    os.close(directory)
    directory = child
    info = os.fstat(directory)
    if info.st_uid != 0 or info.st_mode & (0o077 if component == attempt else 0o022):
        sys.exit("Unsafe ACFS continuation directory")

fd = os.open("outcome.pending", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
             0o600, dir_fd=directory)
with os.fdopen(fd, "wb") as receipt:
    receipt.write((outcome + "\n").encode("ascii"))
    receipt.flush()
    os.fsync(receipt.fileno())
# The exclusive temporary name serializes writers. Publish only complete,
# flushed bytes, and never replace a terminal decision.
try:
    os.stat("outcome", dir_fd=directory, follow_symlinks=False)
except FileNotFoundError:
    os.rename("outcome.pending", "outcome", src_dir_fd=directory, dst_dir_fd=directory)
else:
    os.unlink("outcome.pending", dir_fd=directory)
    sys.exit("ACFS continuation already has a terminal outcome")
os.fsync(directory)
os.close(directory)
ACFS_CONTINUE_OUTCOME_PY
}

# Emit success-only UI and integrations behind one terminal-status gate.
# This intentionally returns success when the run failed: main still performs
# the normal summary/exit path, but no success side effect escapes first.
acfs_report_success_if_clean() {
    local total_seconds="${1:-0}"

    if acfs_install_run_has_failures; then
        return 0
    fi

    if type -t report_success &>/dev/null; then
        report_success 9 "$total_seconds"
    fi
    acfs_summary_emit "success" "$total_seconds" 2>/dev/null || true
    if type -t webhook_notify &>/dev/null; then
        webhook_notify "success" "${ACFS_SUMMARY_FILE:-}" 2>/dev/null || true
    fi
    if type -t acfs_notify_install_success &>/dev/null; then
        acfs_notify_install_success 2>/dev/null || true
    fi
}

# Print the resume hint with explanation and copyable block
print_resume_hint() {
    local failed_phase="${1:-}"
    local failed_step="${2:-}"
    local resume_cmd=""
    local resume_repo_owner="${ACFS_REPO_OWNER:-Dicklesworthstone}"
    local resume_repo_name="${ACFS_REPO_NAME:-agentic_coding_flywheel_setup}"
    if ! resume_cmd=$(generate_resume_hint "${failed_phase:-}" "${failed_step:-}" 2>/dev/null); then
        if [[ -n "${SCRIPT_DIR:-}" ]] \
            && [[ -z "${ACFS_VERIFIED_BOOTSTRAP_SOURCE:-}" ]]; then
            local local_install
            local_install="${SCRIPT_DIR%/}/install.sh"
            printf -v local_install '%q' "$local_install"
            resume_cmd="bash $local_install --resume --yes"
        else
            local fallback_ref="${ACFS_COMMIT_SHA_FULL:-${ACFS_REF_INPUT:-main}}"
            local fallback_url="https://acfs.sh"
            local fallback_url_q=""
            if [[ "$resume_repo_owner" != "Dicklesworthstone" ]] \
                || [[ "$resume_repo_name" != "agentic_coding_flywheel_setup" ]] \
                || [[ "$fallback_ref" != "main" ]]; then
                fallback_url="https://raw.githubusercontent.com/${resume_repo_owner}/${resume_repo_name}/${fallback_ref}/install.sh"
            fi
            printf -v fallback_url_q '%q' "$fallback_url"
            resume_cmd="curl -q -fsSL $fallback_url_q | bash -p -s -- --resume --yes"
        fi
    fi

    log_info ""
    log_info "╔══════════════════════════════════════════════════════════════╗"
    log_info "║  To resume installation from this point:                     ║"
    log_info "╚══════════════════════════════════════════════════════════════╝"
    log_info ""
    log_info "  $resume_cmd"
    log_info ""

    if [[ -n "${failed_phase:-}" ]]; then
        log_detail "Failed phase: ${failed_phase:-}"
    fi
    if [[ -n "${failed_step:-}" ]]; then
        log_detail "Failed step: ${failed_step:-}"
    fi

    # Also persist the precise resume hint into state.json, but only through the
    # state library so we keep same-directory atomic writes and target-user ownership.
    if [[ -f "${ACFS_STATE_FILE:-}" ]] && type -t state_set_resume_hint &>/dev/null; then
        state_set_resume_hint "${resume_cmd:-}" 2>/dev/null || true
    fi
}

# After a clean run, replace the command an earlier failed run may have saved.
# A run that covered only part of the saved modules leaves the rest unverified;
# the command it was started with would never change that, so save the one
# without its selectors, which resumes everything that is saved.
acfs_update_saved_resume_command() {
    type -t state_set_resume_hint &>/dev/null || return 0
    local command_line=""
    if [[ -n "$(state_get '(.scoped_install_verified == false)' 2>/dev/null)" ]]; then
        command_line=$(
            ONLY_MODULES=() ONLY_PHASES=() SKIP_MODULES=()
            SKIP_POSTGRES=false SKIP_VAULT=false SKIP_CLOUD=false
            ACFS_SELECTED_PROFILE=""
            generate_resume_hint
        ) || return 1
    fi
    state_set_resume_hint "$command_line"
}

# ============================================================
# Error handling
# ============================================================
# Track whether cleanup was triggered by a signal (not a normal EXIT).
_ACFS_SIGNAL_RECEIVED=""

_acfs_bootstrap_mark_quiescent() {
    ACFS_BOOTSTRAP_CHILD_PID=""
    ACFS_BOOTSTRAP_CHILD_PGID=""
    ACFS_BOOTSTRAP_CHILD_STARTTIME=""
    ACFS_BOOTSTRAP_CHILD_STATE="QUIESCENT"
    ACFS_BOOTSTRAP_PENDING_SIGNAL=""
    ACFS_BOOTSTRAP_PRESERVE_TREE=false
}

_acfs_bootstrap_proc_identity() {
    local pid="${1:-}"
    local proc_stat=""
    local proc_tail=""
    local -a proc_fields=()

    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    [[ -r "/proc/$pid/stat" ]] || return 1
    if ! IFS= builtin read -r proc_stat < "/proc/$pid/stat"; then
        return 1
    fi

    # comm (field 2) is parenthesized and may contain spaces or ')'. Removing
    # through the final ") " makes proc_fields[2] the process group (field 5)
    # and proc_fields[19] the immutable start time (field 22).
    proc_tail="${proc_stat##*) }"
    [[ "$proc_tail" != "$proc_stat" ]] || return 1
    IFS=' ' read -r -a proc_fields <<< "$proc_tail"
    ((${#proc_fields[@]} >= 20)) || return 1
    [[ "${proc_fields[2]}" =~ ^[0-9]+$ ]] || return 1
    [[ "${proc_fields[19]}" =~ ^[0-9]+$ ]] || return 1
    builtin printf '%s %s\n' "${proc_fields[2]}" "${proc_fields[19]}"
}

_acfs_bootstrap_leader_identity_matches() {
    local pid="${ACFS_BOOTSTRAP_CHILD_PID:-}"
    local pgid="${ACFS_BOOTSTRAP_CHILD_PGID:-}"
    local starttime="${ACFS_BOOTSTRAP_CHILD_STARTTIME:-}"
    local observed_identity=""

    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    [[ "$pgid" == "$pid" ]] || return 1
    [[ "$starttime" =~ ^[0-9]+$ ]] || return 1
    observed_identity="$(_acfs_bootstrap_proc_identity "$pid" 2>/dev/null || true)"
    [[ "$observed_identity" == "$pgid $starttime" ]]
}

_acfs_bootstrap_signal_exit() {
    # Exit with 128+signum (standard convention) to trigger the EXIT trap.
    case "$1" in
        TERM) exit 143 ;;
        INT)  exit 130 ;;
        HUP)  exit 129 ;;
        *)    exit 1   ;;
    esac
}

_acfs_bootstrap_group_may_be_live() {
    local pgid="${ACFS_BOOTSTRAP_CHILD_PGID:-}"
    local ps_bin="${ACFS_BOOTSTRAP_PS_BIN:-}"
    local process_table=""
    local observed_pgid=""
    local observed_state=""

    # Unknown identity or an unavailable observer is not proof of quiescence.
    [[ "$pgid" =~ ^[0-9]+$ ]] || return 0
    [[ "$pgid" != "0" && "$pgid" != "1" ]] || return 0
    [[ -x "$ps_bin" ]] || return 0
    if ! process_table="$("$ps_bin" -e -o pgid= -o stat= 2>/dev/null)"; then
        return 0
    fi

    while read -r observed_pgid observed_state _; do
        [[ "$observed_pgid" == "$pgid" ]] || continue
        # A zombie cannot execute from the verified tree. Its parent still needs
        # to reap it, but it must not make cleanup wait forever.
        [[ "$observed_state" == Z* ]] || return 0
    done <<< "$process_table"

    return 1
}

_acfs_wait_for_bootstrap_group_quiescence() {
    local attempts="${1:-40}"
    local delay="${2:-0.25}"
    local sleep_bin="${ACFS_BOOTSTRAP_SLEEP_BIN:-}"
    local attempt=0

    [[ -x "$sleep_bin" ]] || return 1
    for ((attempt = 0; attempt < attempts; attempt++)); do
        if ! _acfs_bootstrap_group_may_be_live; then
            return 0
        fi
        if ! "$sleep_bin" "$delay"; then
            return 1
        fi
    done

    ! _acfs_bootstrap_group_may_be_live
}

_acfs_terminate_bootstrap_group() {
    local pid="${ACFS_BOOTSTRAP_CHILD_PID:-}"
    local pgid="${ACFS_BOOTSTRAP_CHILD_PGID:-}"

    if [[ "${ACFS_BOOTSTRAP_CHILD_STATE:-}" != "RUNNING" ]] \
        || [[ ! "$pid" =~ ^[0-9]+$ ]] \
        || [[ ! "$pgid" =~ ^[0-9]+$ ]] \
        || [[ "$pgid" != "$pid" ]] \
        || [[ "$pgid" == "0" || "$pgid" == "1" ]]; then
        ACFS_BOOTSTRAP_PRESERVE_TREE=true
        log_error "Cannot safely signal the verified bootstrap child: process-group identity is unproven"
        return 1
    fi

    # PID numbers are reusable capabilities. Refuse a negative-PGID signal if
    # the original leader has already been reaped or its Linux start time no
    # longer matches the identity captured at publication.
    if ! _acfs_bootstrap_leader_identity_matches; then
        ACFS_BOOTSTRAP_PRESERVE_TREE=true
        log_error "Cannot safely signal the verified bootstrap group: leader identity changed"
        return 1
    fi

    # Always terminate the whole validated child group. Forwarding INT to a
    # non-job-control asynchronous Bash is unreliable because Bash starts such
    # children with SIGINT/SIGQUIT ignored.
    if ! builtin kill -TERM -- "-$pgid" 2>/dev/null \
        && _acfs_bootstrap_group_may_be_live; then
        ACFS_BOOTSTRAP_PRESERVE_TREE=true
        log_error "Unable to terminate verified bootstrap process group $pgid"
        return 1
    fi

    if ! _acfs_wait_for_bootstrap_group_quiescence 40 0.25; then
        ACFS_BOOTSTRAP_PRESERVE_TREE=true
        log_error "Verified bootstrap process group $pgid did not stop within 10 seconds"
        return 1
    fi

    # Reap the group leader after every member is quiescent. Its status is not
    # propagated on a signal path; the supervisor exits with 128+signum below.
    wait "$pid" 2>/dev/null || true
    _acfs_bootstrap_mark_quiescent
    return 0
}

_acfs_signal_handler() {
    local signal="$1"
    _ACFS_SIGNAL_RECEIVED="$signal"

    # An EXIT trap is already unwinding the process. Re-entering it through a
    # nested signal-triggered exit can skip the fail-safe preservation branch.
    if [[ "${ACFS_CLEANUP_ACTIVE:-false}" == "true" ]]; then
        if [[ "${ACFS_BOOTSTRAP_CHILD_STATE:-QUIESCENT}" != "QUIESCENT" ]]; then
            ACFS_BOOTSTRAP_PRESERVE_TREE=true
        fi
        return 0
    fi

    if [[ "${ACFS_EARLY_APT_ACTIVE:-false}" == true ]]; then
        [[ -n "$ACFS_EARLY_APT_SIGNAL" ]] || ACFS_EARLY_APT_SIGNAL="$signal"
        ((ACFS_EARLY_APT_SIGNAL_COUNT += 1))
        if [[ -n "$ACFS_EARLY_APT_CONTROL_FD" ]]; then
            exec {ACFS_EARLY_APT_CONTROL_FD}>&-
            ACFS_EARLY_APT_CONTROL_FD=""
        fi
        # Also stop sudo if it is still authenticating. After a privileged
        # exec this may be denied; EOF above still reaches the root supervisor.
        if [[ -n "$ACFS_EARLY_APT_PID" ]]; then
            kill -TERM "$ACFS_EARLY_APT_PID" 2>/dev/null || true
        fi
        return 0
    fi

    # A signal can arrive after the fork but before $! and the PGID have been
    # published. Record it and let the spawning path establish a safe identity
    # before it signals anything.
    if [[ "${ACFS_BOOTSTRAP_SIGNAL_HANDLING:-false}" == "true" ]] \
        || [[ "${ACFS_BOOTSTRAP_CHILD_STATE:-QUIESCENT}" == "SPAWNING" ]]; then
        ACFS_BOOTSTRAP_PENDING_SIGNAL="$signal"
        return 0
    fi

    if [[ "${ACFS_BOOTSTRAP_CHILD_STATE:-QUIESCENT}" == "RUNNING" ]]; then
        ACFS_BOOTSTRAP_SIGNAL_HANDLING=true
        _acfs_terminate_bootstrap_group || true
        ACFS_BOOTSTRAP_SIGNAL_HANDLING=false
    elif [[ "${ACFS_BOOTSTRAP_CHILD_STATE:-QUIESCENT}" != "QUIESCENT" ]]; then
        # An impossible/unknown state must preserve the verified source tree.
        ACFS_BOOTSTRAP_PRESERVE_TREE=true
    fi

    _acfs_bootstrap_signal_exit "$signal"
}

acfs_bootstrap_dir_is_owned_temp() {
    local dir="${1:-}"
    local tmp_root="${_ACFS_BOOTSTRAP_DIR_TMP_ROOT:-}"

    [[ "${_ACFS_BOOTSTRAP_DIR_OWNED:-false}" == "true" ]] || return 1
    [[ -n "$dir" ]] || return 1
    [[ -n "${_ACFS_BOOTSTRAP_DIR_CREATED:-}" ]] || return 1
    [[ "$dir" == "$_ACFS_BOOTSTRAP_DIR_CREATED" ]] || return 1

    dir="${dir%/}"
    [[ "$dir" == /* ]] || return 1
    [[ "$dir" != "/" ]] || return 1
    [[ "$tmp_root" == /* ]] || return 1
    [[ "$dir" == "$tmp_root"/acfs-bootstrap-* ]] || return 1
    [[ -d "$dir" ]] || return 1
}

acfs_file_is_owned_temp() {
    local path="${1:-}"
    local created="${2:-}"
    local tmp_root="${3:-}"
    local prefix="${4:-}"
    local owned="${5:-false}"

    [[ "$owned" == "true" ]] || return 1
    [[ -n "$path" && "$path" == "$created" ]] || return 1
    [[ "$path" == /* && "$path" != "/" ]] || return 1
    tmp_root="${tmp_root%/}"
    [[ "$tmp_root" == /* && "$tmp_root" != "/" ]] || return 1
    [[ -n "$prefix" && "$path" == "$tmp_root/$prefix"* ]] || return 1
    [[ -f "$path" && ! -L "$path" ]]
}

acfs_remember_install_lock() {
    ACFS_INSTALL_LOCK_FD="$1"
    ACFS_INSTALL_LOCK_FILE="$2"
    ACFS_INSTALL_LOCK_OWNER="$BASHPID"
}

# The updater locks the target home directory, even when ACFS_HOME is elsewhere.
# Take its inode lock after the progress lock so a second installer can still
# follow the active installer's log.
acfs_lock_target_home() {
    local target_home="$1" fd="" status=0
    if [[ "$target_home" != /* || ! -d "$target_home/." || "$target_home/." -ef / ]]; then
        log_error "Invalid target home for maintenance locking: $target_home"
        return 1
    fi
    # Open a fresh directory description even when a parent supplied a lock FD.
    if ! { exec {fd}<"$target_home/."; } 2>/dev/null; then
        log_error "Cannot open $target_home for maintenance locking."
        return 1
    fi
    command -p flock -x -n -E 75 "$fd" || status=$?
    if [[ "$status" != 0 ]]; then
        exec {fd}<&-
        if [[ "$status" == 75 ]]; then
            log_error "Another ACFS update or installation is modifying $target_home. Wait for it to finish and retry."
        else
            log_error "Cannot acquire the maintenance lock for $target_home."
        fi
        return "$status"
    fi
    if [[ ! "$target_home/." -ef "/proc/self/fd/$fd" ]]; then
        exec {fd}<&-
        log_error "Target home changed while acquiring its maintenance lock."
        return 1
    fi
    ACFS_MAINTENANCE_FD="$fd"
}

# Find the newest install-*.log under a log directory (the live log of the
# currently-running installer). Echoes the path, or nothing if none found.
acfs_latest_install_log() {
    local log_dir="${1:-}"
    [[ -n "$log_dir" ]] || return 1
    [[ -d "$log_dir" ]] || return 1
    local latest=""
    # Newest by mtime; install log filenames are controlled (install-<ts>.log),
    # so the ls-based approach is safe here.
    # shellcheck disable=SC2012
    latest="$(ls -1t "$log_dir"/install-*.log 2>/dev/null | head -n1 || true)"
    [[ -n "$latest" ]] || return 1
    printf '%s\n' "$latest"
}

# When another installer already holds the lock, attach to its progress instead
# of just failing (#301). Prints a copy/pasteable tail command always, and, when
# attached to an interactive terminal, follows the live log until the running
# installer releases the lock, then returns so the caller can exit cleanly.
#
# Args: $1 = lock file path, $2 = log directory
# Returns 0 if it followed to completion of the other installer, 1 otherwise.
acfs_attach_to_running_install() {
    local lock_file="${1:-}"
    local log_dir="${2:-}"
    local live_log=""
    live_log="$(acfs_latest_install_log "$log_dir" 2>/dev/null || true)"

    log_info "Another ACFS installer is already running on this machine."
    if [[ -n "$live_log" ]]; then
        log_info "Attaching to its progress. The live log is:"
        log_info "    $live_log"
        log_info "You can also watch it yourself any time with:"
        log_info "    tail -f $live_log"
    else
        log_info "Lock file: $lock_file"
        log_info "Watch its progress with:"
        log_info "    tail -f ${log_dir}/install-*.log"
    fi

    # Only auto-follow when interactive and we found a log and have the tools.
    if [[ ! -t 1 ]] || [[ -z "$live_log" ]] || ! command -v tail >/dev/null 2>&1; then
        return 1
    fi

    log_info ""
    log_info "Following live install output (Ctrl-C to stop watching; the running"
    log_info "installer keeps going regardless)..."
    log_info ""

    # Follow the log, but stop once the lock becomes free (other installer done).
    # A watcher polls the lock with a non-blocking flock; when it succeeds, the
    # other installer has finished, so we terminate the tail and return.
    if command -v flock >/dev/null 2>&1; then
        local _tail_pid=""
        local _watcher_pid="$BASHPID"
        # Background jobs can inherit SIGINT ignored. Tie the follower to this
        # watcher as well, so interrupting it cannot orphan tail in a terminal
        # session that stays open. The independent installer is unaffected.
        tail --pid="$_watcher_pid" -n +1 -f "$live_log" &
        _tail_pid=$!
        # Poll for lock release in this shell.
        while kill -0 "$_tail_pid" 2>/dev/null; do
            # Open and probe in the SAME subshell. A descriptor opened by a
            # completed subshell is unavailable to flock in this shell (or
            # could refer to an unrelated caller-owned descriptor). The
            # subshell also releases the probe lock without touching parent
            # descriptors. Append mode preserves any lock-file evidence.
            if (exec 197>>"$lock_file" && flock -n 197) 2>/dev/null; then
                # Acquired -> the other installer released the lock (finished).
                kill "$_tail_pid" 2>/dev/null || true
                wait "$_tail_pid" 2>/dev/null || true
                log_info ""
                log_info "The running installer has finished. Re-run this command to"
                log_info "continue or verify your installation (e.g. 'acfs doctor')."
                return 0
            fi
            sleep 2
        done
        log_info "Stopped receiving live output before the installer released its lock."
        return 1
    fi

    # No flock available for the watcher: just follow until the user stops.
    tail -n +1 -f "$live_log"
    return 0
}

acfs_release_install_lock() {
    [[ "${ACFS_INSTALL_LOCK_OWNER:-}" == "$BASHPID" ]] || return 0
    if [[ -n "${ACFS_MAINTENANCE_FD:-}" ]]; then
        # Explicit unlock keeps an inherited FD in a background child from
        # holding up the next update after the installer has finished.
        command -p flock -u "$ACFS_MAINTENANCE_FD" 2>/dev/null || true
        { exec {ACFS_MAINTENANCE_FD}<&-; } 2>/dev/null || true
        ACFS_MAINTENANCE_FD=""
    fi
    case "${ACFS_INSTALL_LOCK_FD:-}" in
        198)
            flock -u 198 2>/dev/null || true
            { exec 198>&-; } 2>/dev/null || true
            ;;
        199)
            flock -u 199 2>/dev/null || true
            { exec 199>&-; } 2>/dev/null || true
            ;;
    esac
    ACFS_INSTALL_LOCK_FD=""
    ACFS_INSTALL_LOCK_FILE=""
    ACFS_INSTALL_LOCK_OWNER=""
}

cleanup() {
    # Capture exit code FIRST, before any other commands can overwrite $?
    local exit_code=$?
    ACFS_CLEANUP_ACTIVE=true
    # Recovery and inspection commands can fail while pointing at someone
    # else's checkpoint or while its writer holds the lock. Their EXIT trap
    # must still release resources, but has no installation to report.
    local report_install=true
    if [[ "${ACFS_INSTALL_OWNS_CHECKPOINT:-false}" != true || -n "${_ACFS_PENDING_REINSTALL_FILE:-}" \
        || "${RESET_STATE_ONLY:-false}" == true || "${DRY_RUN:-false}" == true \
        || "${PRINT_MODE:-false}" == true || "${PRINT_PLAN_MODE:-false}" == true \
        || "${LIST_MODULES:-false}" == true || "${PIN_REF_MODE:-false}" == true ]]; then
        report_install=false
    fi

    # Cleanup must never abort — disable errexit for the entire function.
    set +e

    if [[ "$BOOTSTRAP_ARCHIVE_FD" =~ ^[0-9]+$ ]]; then
        exec {BOOTSTRAP_ARCHIVE_FD}<&-
        BOOTSTRAP_ARCHIVE_FD=""
    fi

    if acfs_bootstrap_dir_is_owned_temp "${ACFS_BOOTSTRAP_DIR:-}"; then
        if [[ "${ACFS_BOOTSTRAP_PRESERVE_TREE:-false}" == "true" ]] \
            || [[ "${ACFS_BOOTSTRAP_CHILD_STATE:-QUIESCENT}" != "QUIESCENT" ]] \
            || [[ -n "${ACFS_BOOTSTRAP_CHILD_PID:-}" ]] \
            || [[ -n "${ACFS_BOOTSTRAP_CHILD_PGID:-}" ]] \
            || [[ -n "${ACFS_BOOTSTRAP_CHILD_STARTTIME:-}" ]]; then
            # Removing the archive while an unobserved descendant may still be
            # executing from it creates a use-after-cleanup race. Leak this one
            # bounded temp tree instead and make the preservation visible.
            log_warn "Preserving verified bootstrap tree because child quiescence is not proven: $ACFS_BOOTSTRAP_DIR"
            _ACFS_BOOTSTRAP_DIR_OWNED=false
        else
            rm -rf -- "$ACFS_BOOTSTRAP_DIR" 2>/dev/null || true
        fi
    fi

    if acfs_file_is_owned_temp \
        "${ACFS_TMP_ARCHIVE:-}" \
        "${_ACFS_TMP_ARCHIVE_CREATED:-}" \
        "${_ACFS_TMP_ARCHIVE_TMP_ROOT:-}" \
        "acfs-archive-" \
        "${_ACFS_TMP_ARCHIVE_OWNED:-false}"; then
        rm -f -- "$ACFS_TMP_ARCHIVE" 2>/dev/null || true
    fi

    if acfs_file_is_owned_temp \
        "${ACFS_TMP_INSTALL:-}" \
        "${_ACFS_TMP_INSTALL_CREATED:-}" \
        "${_ACFS_TMP_INSTALL_TMP_ROOT:-}" \
        "acfs-install-" \
        "${_ACFS_TMP_INSTALL_OWNED:-false}"; then
        rm -f -- "$ACFS_TMP_INSTALL" 2>/dev/null || true
    fi

    # If a signal triggered this cleanup, mark state as interrupted so
    # resume logic does not see a partially-started phase.
    if [[ "$report_install" == true && -n "${_ACFS_SIGNAL_RECEIVED:-}" ]]; then
        if type -t state_mark_interrupted &>/dev/null; then
            state_mark_interrupted 2>/dev/null || true
        fi
    fi

    if [[ "$report_install" == true && $exit_code -ne 0 && "${ACFS_BOOTSTRAP_SUPERVISOR:-false}" != "true" ]]; then
        # Get failed phase from state if available
        local failed_phase=""
        local failed_step=""
        if [[ -f "${ACFS_STATE_FILE:-}" ]] && command -v jq &>/dev/null; then
            failed_phase=$(jq -r '.failed_phase // empty' "${ACFS_STATE_FILE:-}" 2>/dev/null) || true
            failed_step=$(jq -r '.failed_step // empty' "${ACFS_STATE_FILE:-}" 2>/dev/null) || true
        fi
        if [[ "${ACFS_FAILURE_SUMMARY_SHOWN:-0}" == "1" ]]; then
            # The closing message has just named the failures, the log and the
            # resume command. Only save that command for `acfs continue`.
            print_resume_hint "${failed_phase:-}" "${failed_step:-}" >/dev/null 2>&1
        else
            log_error ""
            log_error "ACFS installation failed!"
            log_error ""
            log_error "To debug:"
            if [[ -n "${ACFS_LOG_FILE:-}" ]] && [[ -f "${ACFS_LOG_FILE:-}" ]]; then
                log_error "  1. Check the log: cat ${ACFS_LOG_FILE:-}"
            elif [[ -n "${ACFS_LOG_DIR:-}" ]] && [[ -d "${ACFS_LOG_DIR:-}" ]]; then
                log_error "  1. Check the log: cat ${ACFS_LOG_DIR:-}/install.log"
            else
                log_error "  1. Re-run with ACFS_DEBUG=true for detailed output"
            fi
            log_error "  2. If installed, run: acfs doctor (try as ${TARGET_USER:-ubuntu})"
            log_error "     (If you ran the installer as root: sudo -u ${TARGET_USER:-ubuntu} -i bash -lc 'acfs doctor')"
            log_error ""
            print_resume_hint "${failed_phase:-}" "${failed_step:-}"
            log_error ""
        fi
        # Emit failure summary (best-effort)
        acfs_summary_emit "failure" 0 2>/dev/null || true
        # Send webhook notification for failure (bd-2zqr)
        if type -t webhook_notify &>/dev/null; then
            webhook_notify "failure" "${ACFS_SUMMARY_FILE:-}" 2>/dev/null || true
        fi
        # Send ntfy.sh notification for failure (bd-2igt6)
        if type -t acfs_notify_install_failure &>/dev/null; then
            acfs_notify_install_failure "${failed_phase:-unknown phase}${failed_step:+: $failed_step}" 2>/dev/null || true
        fi
    fi

    # Operator hard requirement: no matter what fails during setup, skills
    # must still install and onboarding instructions must still be shown.
    # The normal main() flow now record-and-continues through phase/module
    # failures so it always reaches the manifest-mapped stack.meta_skill installer and
    # print_summary on its own — but if something dies in a way that bypasses
    # that (an unhandled `set -e` exit, a signal, a bug), this is the last-
    # resort net. Guarded by ACFS_SKILLS_AND_SUMMARY_DONE so a normal
    # completion (which sets the flag itself) never runs this twice, and by
    # ACFS_INSTALL_RUN_CONFIRMED so benign early exits (--help, --print,
    # dry-run, user declined) never trigger it at all.
    if [[ "$report_install" == true && "${ACFS_INSTALL_RUN_CONFIRMED:-0}" == "1" && "${ACFS_SKILLS_AND_SUMMARY_DONE:-0}" != "1" ]]; then
        ACFS_SKILLS_AND_SUMMARY_DONE=1
        # A successful skills fallback cannot certify the remaining phases.
        # An unexpected exit may precede every persisted step/failure marker.
        ACFS_PHASE_FAILURES+=("installer exited before normal completion (status $exit_code)")
        log_error "Installation ended before reaching normal completion; attempting best-effort skills install + onboarding summary anyway."
        local skills_installer=""
        local skills_map_decl=""
        skills_map_decl="$(declare -p ACFS_MODULE_FUNC 2>/dev/null || true)"
        if [[ "$skills_map_decl" == declare\ -A* ]]; then
            skills_installer="${ACFS_MODULE_FUNC[stack.meta_skill]:-}"
        fi
        if [[ "${DRY_RUN:-false}" != "true" ]]; then
            if [[ ! "$skills_installer" =~ ^acfs_generated_install_[a-z0-9_]+$ ]] \
                || ! declare -f "$skills_installer" >/dev/null 2>&1; then
                log_error "Manifest-mapped stack.meta_skill installer is unavailable during EXIT fallback"
                ACFS_MODULE_FAILURES+=("stack.meta_skill (EXIT-trap fallback unavailable)")
            elif ! "$skills_installer"; then
                ACFS_MODULE_FAILURES+=("stack.meta_skill (EXIT-trap fallback attempt)")
            fi
        fi
        if type -t print_summary &>/dev/null; then
            print_summary || true
        fi
    fi

    acfs_release_install_lock
    # Finalize log file (restore stderr, strip colors, add footer)
    acfs_log_close 2>/dev/null || true
}
trap cleanup EXIT
trap '_acfs_signal_handler TERM' TERM
trap '_acfs_signal_handler INT'  INT
trap '_acfs_signal_handler HUP'  HUP

# ============================================================
# Parse arguments
# ============================================================
acfs_require_ref_arg_value() {
    local flag="$1"
    local value="${2:-}"
    local example="$3"

    if [[ -z "$value" || "$value" == -* ]]; then
        log_fatal "$flag requires a ref (e.g., $example)"
    fi
    if [[ "$value" == *$'\n'* || "$value" == *$'\r'* ]]; then
        log_fatal "$flag requires a single-line ref"
    fi
    if ((${#value} > 120)); then
        log_fatal "$flag ref is too long"
    fi
    if [[ ! "$value" =~ ^[A-Za-z0-9._/-]+$ ]]; then
        log_fatal "$flag contains unsafe ref characters; use letters, numbers, '.', '_', '-', and '/'"
    fi
    case "$value" in
        @|.|..|/*|*/|.*|*.|*//*|*/.*|*..*|*.lock)
            log_fatal "$flag has invalid git ref syntax"
            ;;
    esac
}

acfs_resolve_verified_installer_cache_dir() {
    local flag="$1"
    local value="${2:-}"
    local candidate=""
    local resolved=""
    local cache_root=""

    if [[ -z "$value" || "$value" == -* ]]; then
        log_fatal "$flag requires a directory"
    fi
    if [[ "$value" == *$'\n'* || "$value" == *$'\r'* ]]; then
        log_fatal "$flag requires a single-line directory"
    fi

    case "$value" in
        /*) candidate="$value" ;;
        *) candidate="$PWD/$value" ;;
    esac
    candidate="${candidate%/}"

    if [[ -z "$candidate" || ! -d "$candidate" ]]; then
        log_fatal "$flag must point to an existing verified installer cache directory (got: $value)"
    fi

    resolved="$(cd "$candidate" && pwd -P)" || {
        log_fatal "$flag could not resolve directory: $value"
    }

    if [[ -r "$resolved/manifest.json" ]]; then
        cache_root="$resolved"
    elif [[ -r "$resolved/acfs-installer-cache/manifest.json" ]]; then
        cache_root="$resolved/acfs-installer-cache"
    else
        log_fatal "$flag must point to acfs-installer-cache/ or its parent directory with manifest.json"
    fi

    cache_root="$(cd "$cache_root" && pwd -P)" || {
        log_fatal "$flag could not resolve the verified installer cache root: $value"
    }
    printf '%s\n' "$cache_root"
}

acfs_resolve_bootstrap_archive_file() {
    local flag="$1"
    local value="${2:-}"
    local candidate=""
    local candidate_dir=""
    local candidate_name=""
    local resolved_dir=""

    if [[ -z "$value" || "$value" == -* ]]; then
        log_fatal "$flag requires a repository .tar.gz file"
    fi
    if [[ "$value" == *$'\n'* || "$value" == *$'\r'* ]]; then
        log_fatal "$flag requires a single-line file path"
    fi

    case "$value" in
        /*) candidate="$value" ;;
        *) candidate="$PWD/$value" ;;
    esac
    candidate_name="${candidate##*/}"
    candidate_dir="${candidate%/*}"
    [[ -n "$candidate_dir" ]] || candidate_dir="/"

    if [[ -z "$candidate_name" || ! -f "$candidate" || ! -r "$candidate" || -L "$candidate" ]]; then
        log_fatal "$flag must point to a readable, non-symlink regular file (got: $value)"
    fi
    resolved_dir="$(cd "$candidate_dir" && pwd -P)" || {
        log_fatal "$flag could not resolve file directory: $value"
    }
    candidate="$resolved_dir/$candidate_name"
    if [[ ! -f "$candidate" || ! -r "$candidate" || -L "$candidate" ]]; then
        log_fatal "$flag resolved to an invalid file: $value"
    fi

    ACFS_RESOLVED_BOOTSTRAP_ARCHIVE_FILE="$candidate"
}

acfs_select_bootstrap_archive_file() {
    local flag="$1"
    local value="${2:-}"

    if [[ -n "$BOOTSTRAP_ARCHIVE_PATH" || -n "$BOOTSTRAP_ARCHIVE_FD" ]]; then
        log_fatal "$flag may be specified only once"
    fi

    ACFS_RESOLVED_BOOTSTRAP_ARCHIVE_FILE=""
    acfs_resolve_bootstrap_archive_file "$flag" "$value"
    BOOTSTRAP_ARCHIVE_PATH="$ACFS_RESOLVED_BOOTSTRAP_ARCHIVE_FILE"
    [[ -n "$BOOTSTRAP_ARCHIVE_PATH" ]] || log_fatal "$flag could not resolve the archive"

    # Pin the selected filesystem object immediately. Later staging reads only
    # from this descriptor, so a pathname replacement cannot swap archive
    # bytes between argument parsing and bootstrap.
    if ! exec {BOOTSTRAP_ARCHIVE_FD}<"$BOOTSTRAP_ARCHIVE_PATH"; then
        BOOTSTRAP_ARCHIVE_FD=""
        log_fatal "$flag could not open archive: $value"
    fi
    if [[ -L "$BOOTSTRAP_ARCHIVE_PATH" ]] \
        || [[ ! -f "$BOOTSTRAP_ARCHIVE_PATH" ]] \
        || { [[ -L "/dev/fd/$BOOTSTRAP_ARCHIVE_FD" ]] && [[ ! "$BOOTSTRAP_ARCHIVE_PATH" -ef "/dev/fd/$BOOTSTRAP_ARCHIVE_FD" ]]; }; then
        exec {BOOTSTRAP_ARCHIVE_FD}<&-
        BOOTSTRAP_ARCHIVE_FD=""
        log_fatal "$flag archive changed while it was being selected: $value"
    fi
}

acfs_normalize_verified_installer_cache_configuration() {
    if [[ -z "${ACFS_VERIFIED_INSTALLER_CACHE:-}" ]]; then
        return 0
    fi

    ACFS_VERIFIED_INSTALLER_CACHE="$(
        acfs_resolve_verified_installer_cache_dir \
            "ACFS_VERIFIED_INSTALLER_CACHE" "$ACFS_VERIFIED_INSTALLER_CACHE"
    )"
    export ACFS_VERIFIED_INSTALLER_CACHE
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --help|-h)
                cat <<'EOF'
ACFS - Agentic Coding Flywheel Setup Installer

Usage:
  curl -fsSL https://agent-flywheel.com/install | bash -s -- [options]
  bash install.sh [options]

Options:
  --yes, -y               Non-interactive mode (accept defaults)
  --mode <vibe|safe>      Install mode (default: vibe)
  --interactive           Ask questions even where a default would do
  --strict                Stop after the first phase in which a tool fails,
                          optional ones included. Without it, the installer
                          goes on and lists every failure at the end.
  --webhook <url>         Send the result to this URL when the run is over
  --help, -h              Show this help message

What to install:
  --profile <profile>     Module profile (e.g. vibe, safe, minimal, agents-only, cloud-only, stack-only)
  --only <modules>        Only run these modules. Repeatable, and accepts a
                          comma- or space-separated list:
                            --only stack.cass --only stack.ubs
                            --only stack.cass,stack.ubs
  --only-phase <phases>   Only run these phases (same list forms)
  --skip <modules>        Skip these modules (same list forms)
  --skip-postgres         Skip PostgreSQL 18
  --skip-vault            Skip HashiCorp Vault
  --skip-cloud            Skip the cloud CLIs (Wrangler, Supabase, Vercel)
  --no-deps               Disable automatic dependency closure (expert/debug)

Look without installing:
  --dry-run               Preview changes without applying
  --print                 Show selected modules and their verified installer URLs and SHA-256 pins
  --print-plan            Print the execution plan and exit
  --list-modules          List available modules and exit

After an earlier run:
  --resume                Resume interrupted installation
  --interactive-resume    Prompt about an existing checkpoint using the supplied module plan
  --force-reinstall       Force reinstall of all modules
  --reset-state           Move the saved state aside and exit

Checks before installing:
  --auto-fix              Offer to fix the problems they find (default)
  --auto-fix-accept-all   Fix them without asking
  --auto-fix-dry-run      Show the fixes without making them
  --no-auto-fix           Only warn about them
  --skip-preflight        Skip these checks

Ubuntu upgrade:
  --target-ubuntu <VER>   Opt into a release upgrade (22.04, 24.04, or 26.04 LTS)
  --skip-ubuntu-upgrade   Suppress an explicitly requested release upgrade

Which version of ACFS:
  --ref <ref>             Install from this branch, tag or commit
  --pin-ref, --confirm-ref
                          Print a command that always installs the current commit, and exit
  --checksums-ref <ref>   Take the approved installer checksums from this ref
  --bootstrap-archive <file>
                          Use this local copy of the ACFS repository archive
  --verified-installer-cache <dir>
                          Use a verified installer entrypoint cache and refuse live fallback
EOF
                exit 0
                ;;
            --yes|-y)
                YES_MODE=true
                shift
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --print)
                PRINT_MODE=true
                shift
                ;;
            --profile|--profile=*)
                if [[ "$1" == "--profile" ]]; then
                    if [[ -z "${2:-}" || "$2" == -* ]]; then
                        log_fatal "--profile requires a profile ID"
                    fi
                    ACFS_CLI_PROFILE="$2"
                    shift 2
                else
                    ACFS_CLI_PROFILE="${1#*=}"
                    if [[ -z "$ACFS_CLI_PROFILE" ]]; then
                        log_fatal "--profile requires a profile ID"
                    fi
                    shift
                fi
                ;;
            --mode)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_fatal "--mode requires a value (e.g., --mode vibe)"
                fi
                MODE="$2"
                case "$MODE" in
                    vibe|safe) ;;
                    *)
                        log_fatal "Invalid --mode '$MODE' (expected: vibe or safe)"
                        ;;
                esac
                ACFS_MODE_EXPLICIT=true
                shift 2
                ;;
            --skip-postgres)
                SKIP_POSTGRES=true
                shift
                ;;
            --skip-vault)
                SKIP_VAULT=true
                shift
                ;;
            --skip-cloud)
                SKIP_CLOUD=true
                shift
                ;;
            --resume)
                export ACFS_FORCE_RESUME=true
                shift
                ;;
            --force-reinstall)
                export ACFS_FORCE_REINSTALL=true
                shift
                ;;
            --reset-state)
                RESET_STATE_ONLY=true
                shift
                ;;
            --interactive)
                export ACFS_INTERACTIVE=true
                ACFS_INTERACTIVE_RESUME_ONLY=false
                shift
                ;;
            --interactive-resume)
                export ACFS_INTERACTIVE=true
                ACFS_INTERACTIVE_RESUME_ONLY=true
                shift
                ;;
            --strict)
                # Every selected module is required, and the first failure stops
                # the run (acfs_verify_phase, record_skipped_tool, acfs_stop_if_strict).
                STRICT_MODE=true
                export ACFS_STRICT_MODE=true
                shift
                ;;
            --skip-preflight)
                SKIP_PREFLIGHT=true
                shift
                ;;
            --auto-fix)
                # Enable auto-fix with prompts (default for interactive)
                AUTO_FIX_MODE="prompt"
                shift
                ;;
            --no-auto-fix)
                # Disable auto-fix entirely - only show warnings
                AUTO_FIX_MODE="no"
                shift
                ;;
            --auto-fix-accept-all)
                # Non-interactive: fix all issues without prompting
                AUTO_FIX_MODE="yes"
                shift
                ;;
            --auto-fix-dry-run)
                # Show what auto-fix would do without executing
                AUTO_FIX_MODE="dry-run"
                shift
                ;;
            --checksums-ref|--checksums-ref=*)
                if [[ "$1" == "--checksums-ref" ]]; then
                    acfs_require_ref_arg_value "--checksums-ref" "${2:-}" "--checksums-ref main"
                    ACFS_CHECKSUMS_REF="$2"
                    shift 2
                else
                    ACFS_CHECKSUMS_REF="${1#*=}"
                    acfs_require_ref_arg_value "--checksums-ref" "$ACFS_CHECKSUMS_REF" "--checksums-ref=main"
                    shift
                fi
                ACFS_CHECKSUMS_REF_EXPLICIT=true
                ACFS_CHECKSUMS_RAW="https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${ACFS_CHECKSUMS_REF}"
                export ACFS_CHECKSUMS_REF ACFS_CHECKSUMS_RAW ACFS_CHECKSUMS_REF_EXPLICIT
                ;;
            --verified-installer-cache|--verified-installer-cache=*)
                if [[ "$1" == "--verified-installer-cache" ]]; then
                    if [[ -z "${2:-}" || "$2" == -* ]]; then
                        log_fatal "--verified-installer-cache requires a directory"
                    fi
                    ACFS_VERIFIED_INSTALLER_CACHE="$2"
                    shift 2
                else
                    ACFS_VERIFIED_INSTALLER_CACHE="${1#*=}"
                    if [[ -z "$ACFS_VERIFIED_INSTALLER_CACHE" ]]; then
                        log_fatal "--verified-installer-cache requires a directory"
                    fi
                    shift
                fi
                export ACFS_VERIFIED_INSTALLER_CACHE
                ;;
            --bootstrap-archive|--bootstrap-archive=*)
                if [[ "$1" == "--bootstrap-archive" ]]; then
                    acfs_select_bootstrap_archive_file "$1" "${2:-}"
                    shift 2
                else
                    acfs_select_bootstrap_archive_file "--bootstrap-archive" "${1#*=}"
                    shift
                fi
                ;;
            --pin-ref|--confirm-ref)
                # Print resolved SHA and pinned command, then exit
                PIN_REF_MODE=true
                shift
                ;;
            --ref|--ref=*)
                # Set ACFS_REF from CLI (fixes curl|bash where env vars
                # bind to curl, not bash: ACFS_REF=v1 curl ... | bash
                # doesn't propagate to the bash process)
                if [[ "$1" == "--ref" ]]; then
                    acfs_require_ref_arg_value "--ref" "${2:-}" "--ref main"
                    ACFS_REF="$2"
                    shift 2
                else
                    ACFS_REF="${1#*=}"
                    acfs_require_ref_arg_value "--ref" "$ACFS_REF" "--ref=main"
                    shift
                fi
                ACFS_REF_INPUT="$ACFS_REF"
                ACFS_RAW="https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${ACFS_REF}"
                # Recalculate checksums ref for the new install ref unless the
                # user explicitly pinned checksum metadata with --checksums-ref
                # or ACFS_CHECKSUMS_REF.
                if [[ "${ACFS_CHECKSUMS_REF_EXPLICIT:-false}" != "true" ]]; then
                    if [[ "$ACFS_REF" =~ ^v[0-9]+(\.[0-9]+){1,2}([.-][A-Za-z0-9]+)*$ ]] || [[ "$ACFS_REF" =~ ^[0-9a-f]{7,40}$ ]]; then
                        ACFS_CHECKSUMS_REF="main"
                    else
                        ACFS_CHECKSUMS_REF="$ACFS_REF"
                    fi
                fi
                ACFS_CHECKSUMS_RAW="https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${ACFS_CHECKSUMS_REF}"
                export ACFS_REF ACFS_RAW ACFS_CHECKSUMS_REF ACFS_CHECKSUMS_RAW ACFS_CHECKSUMS_REF_EXPLICIT
                ;;
            --skip-ubuntu-upgrade)
                # Suppress an explicitly requested Ubuntu version upgrade.
                # shellcheck disable=SC2034  # used by run_ubuntu_upgrade_phase
                SKIP_UBUNTU_UPGRADE=true
                shift
                ;;
            --target-ubuntu|--target-ubuntu=*)
                # Opt into an Ubuntu release upgrade with this destination.
                if [[ "$1" == "--target-ubuntu" ]]; then
                    if [[ -z "${2:-}" || "$2" == -* ]]; then
                        log_fatal "--target-ubuntu requires a version (e.g., --target-ubuntu 26.04)"
                    fi
                    # shellcheck disable=SC2034  # used by run_ubuntu_upgrade_phase
                    TARGET_UBUNTU_VERSION="$2"
                    TARGET_UBUNTU_VERSION_EXPLICIT=true
                    shift 2
                else
                    # Handle --target-ubuntu=26.04 format
                    # shellcheck disable=SC2034  # used by run_ubuntu_upgrade_phase
                    TARGET_UBUNTU_VERSION="${1#*=}"
                    TARGET_UBUNTU_VERSION_EXPLICIT=true
                    shift
                fi
                ;;
            --list-modules)
                LIST_MODULES=true
                shift
                ;;
            --print-plan)
                PRINT_PLAN_MODE=true
                shift
                ;;
            --only)
                # Add module(s) to ONLY_MODULES list (for manifest-driven selection)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_fatal "--only requires a module ID"
                fi
                append_comma_or_space_separated ONLY_MODULES "$2" "--only"
                ACFS_EXPLICIT_TARGETED_SELECTION=true
                shift 2
                ;;
            --only-phase)
                # Add phase(s) to ONLY_PHASES list
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_fatal "--only-phase requires a phase number"
                fi
                append_comma_or_space_separated ONLY_PHASES "$2" "--only-phase"
                ACFS_EXPLICIT_TARGETED_SELECTION=true
                shift 2
                ;;
            --skip)
                # Add module(s) to SKIP_MODULES list
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_fatal "--skip requires a module ID"
                fi
                append_comma_or_space_separated SKIP_MODULES "$2" "--skip"
                shift 2
                ;;
            --no-deps)
                # Disable automatic dependency resolution
                NO_DEPS=true
                shift
                ;;
            --webhook|--webhook=*)
                # Webhook URL for install completion notification (bd-2zqr)
                if [[ "$1" == "--webhook" ]]; then
                    if [[ -z "${2:-}" || "$2" == -* ]]; then
                        log_fatal "--webhook requires a URL (e.g., --webhook https://hooks.slack.com/...)"
                    fi
                    export ACFS_WEBHOOK_URL="$2"
                    shift 2
                else
                    # Handle --webhook=https://... format
                    export ACFS_WEBHOOK_URL="${1#*=}"
                    if [[ -z "$ACFS_WEBHOOK_URL" ]]; then
                        log_fatal "--webhook requires a URL (e.g., --webhook=https://hooks.slack.com/...)"
                    fi
                    shift
                fi
                ;;
            *)
                log_fatal "Unknown option: $1"
                ;;
        esac
    done
}

# ============================================================
# Utility functions
# ============================================================
normalize_read_only_modes() {
    if [[ "${DRY_RUN:-false}" != "true" ]] && [[ "${PRINT_MODE:-false}" != "true" ]]; then
        return 0
    fi

    case "${AUTO_FIX_MODE:-prompt}" in
        no|dry-run)
            ;;
        *)
            AUTO_FIX_MODE="dry-run"
            ;;
    esac
}

command_exists() {
    local cmd="${1:-}"

    [[ -n "$cmd" ]] || return 1
    case "$cmd" in
        .|..) return 1 ;;
        *[!A-Za-z0-9._+-]*) return 1 ;;
    esac

    command -v "$cmd" &>/dev/null
}

# Interactive yes/no confirmation prompt
# Returns 0 for yes, 1 for no
confirm() {
    local prompt="${1:-Continue?}"
    local response=""

    # In --yes mode, auto-accept all prompts (fixes non-TTY curl|bash failure)
    if [[ "${YES_MODE:-false}" == "true" ]]; then
        return 0
    fi

    if [[ -t 0 ]]; then
        read -r -p "$prompt [y/N] " response < /dev/tty
    else
        # Non-interactive mode - default to no
        return 1
    fi

    [[ "$response" =~ ^[Yy]$ ]]
}

# ============================================================
# Auto-Fix Handler (bd-19y9.3.4)
# Dispatches auto-fix actions based on AUTO_FIX_MODE
# ============================================================
#
# Usage: handle_autofix <fix_name> <description> <fix_function>
#   fix_name     - Short identifier (e.g., "existing")
#   description  - Human-readable description of the issue
#   fix_function - Function to call for fixing (receives "fix" or "dry-run" as $1)
#
# Returns:
#   0 - Issue was fixed (or dry-run shown)
#   1 - User declined to fix or auto-fix is disabled
#   2 - Fix function failed
#
# shellcheck disable=SC2329
handle_autofix() {
    local fix_name="$1"
    local description="$2"
    local fix_function="$3"

    case "${AUTO_FIX_MODE:-prompt}" in
        "no")
            # Just warn, don't fix
            log_warn "[PRE-FLIGHT] $description"
            log_warn "[PRE-FLIGHT] Use --auto-fix to resolve automatically"
            return 1
            ;;
        "dry-run")
            # Show what would be done
            log_info "[DRY-RUN] Would auto-fix: $description"
            if type -t "$fix_function" &>/dev/null; then
                "$fix_function" "dry-run" || true
            fi
            return 0
            ;;
        "yes")
            # Fix automatically without prompting
            log_info "[AUTO-FIX] Fixing: $description"
            if type -t "$fix_function" &>/dev/null; then
                if "$fix_function" "fix"; then
                    log_success "[AUTO-FIX] Fixed: $fix_name"
                    return 0
                else
                    log_error "[AUTO-FIX] Failed to fix: $fix_name"
                    return 2
                fi
            else
                log_error "[AUTO-FIX] Fix function not found: $fix_function"
                return 2
            fi
            ;;
        "prompt"|*)
            # Interactive: ask user before fixing
            log_warn "[PRE-FLIGHT] $description"
            if [[ "${YES_MODE:-false}" == "true" ]]; then
                # In --yes mode, default to accepting auto-fix
                log_info "[AUTO-FIX] Fixing (--yes mode): $description"
                if type -t "$fix_function" &>/dev/null; then
                    if "$fix_function" "fix"; then
                        log_success "[AUTO-FIX] Fixed: $fix_name"
                        return 0
                    else
                        log_error "[AUTO-FIX] Failed to fix: $fix_name"
                        return 2
                    fi
                fi
            else
                # Interactive prompt
                local response=""
                printf "%b" "${ACFS_YELLOW:-}Would you like ACFS to fix this automatically? [Y/n] ${ACFS_NC:-}" >&2
                read -r response </dev/tty 2>/dev/null || response="y"
                case "${response:-y}" in
                    [Yy]|[Yy][Ee][Ss]|"")
                        log_info "[AUTO-FIX] Fixing: $description"
                        if type -t "$fix_function" &>/dev/null; then
                            if "$fix_function" "fix"; then
                                log_success "[AUTO-FIX] Fixed: $fix_name"
                                return 0
                            else
                                log_error "[AUTO-FIX] Failed to fix: $fix_name"
                                return 2
                            fi
                        fi
                        ;;
                    *)
                        log_info "[PRE-FLIGHT] Skipped auto-fix for: $fix_name"
                        return 1
                        ;;
                esac
            fi
            ;;
    esac
}

# Export for use in preflight and autofix scripts
export -f handle_autofix 2>/dev/null || true

# ============================================================
# Environment Detection (mjt.5.3)
# Sets up paths for libs and generated scripts BEFORE sourcing them.
# ============================================================
detect_environment() {
    # Set lib and generated script directories based on context
    if [[ -n "${SCRIPT_DIR:-}" ]]; then
        # Local checkout mode. The canonical install.sh location is the sole
        # authority even if a caller exported bootstrap/path variables.
        ACFS_BOOTSTRAP_DIR=""
        ACFS_LIB_DIR="$SCRIPT_DIR/scripts/lib"
        ACFS_GENERATED_DIR="$SCRIPT_DIR/scripts/generated"
        ACFS_ASSETS_DIR="$SCRIPT_DIR/acfs"
        ACFS_CHECKSUMS_YAML="$SCRIPT_DIR/checksums.yaml"
        ACFS_MANIFEST_YAML="$SCRIPT_DIR/acfs.manifest.yaml"
    elif acfs_bootstrap_dir_is_owned_temp "${ACFS_BOOTSTRAP_DIR:-}"; then
        # curl|bash mode: use only the archive directory minted by this process.
        ACFS_LIB_DIR="$ACFS_BOOTSTRAP_DIR/scripts/lib"
        ACFS_GENERATED_DIR="$ACFS_BOOTSTRAP_DIR/scripts/generated"
        ACFS_ASSETS_DIR="$ACFS_BOOTSTRAP_DIR/acfs"
        ACFS_CHECKSUMS_YAML="$ACFS_BOOTSTRAP_DIR/checksums.yaml"
        ACFS_MANIFEST_YAML="$ACFS_BOOTSTRAP_DIR/acfs.manifest.yaml"
    else
        echo "ERROR: No process-owned ACFS source tree is available" >&2
        exit 1
    fi
    CHECKSUMS_FILE="$ACFS_CHECKSUMS_YAML"

    export ACFS_LIB_DIR ACFS_GENERATED_DIR ACFS_ASSETS_DIR ACFS_CHECKSUMS_YAML ACFS_MANIFEST_YAML CHECKSUMS_FILE

    # Validate that library directory exists - if not, fail early with a clear message
    if [[ ! -d "$ACFS_LIB_DIR" ]]; then
        local abs_lib_dir="$ACFS_LIB_DIR"
        # Try to show absolute path for better debugging
        if [[ "$ACFS_LIB_DIR" == ./* ]]; then
            abs_lib_dir="$(pwd)/${ACFS_LIB_DIR#./}"
        fi
        echo "ERROR: Library directory not found: $abs_lib_dir" >&2
        if [[ -n "${SCRIPT_DIR:-}" && ! -e "$SCRIPT_DIR/scripts" ]]; then
            # A downloaded install.sh run by path is treated as a checkout.
            echo "install.sh was run as a standalone file, which needs a full repository checkout beside it." >&2
            echo "To run a downloaded copy, stream it like curl|bash: bash -s -- [options] < install.sh" >&2
        else
            echo "This typically means bootstrap failed or the script is being run from an unexpected location." >&2
            echo "For curl|bash installation, ensure network connectivity to GitHub." >&2
            echo "For a local checkout, run the install.sh at the repository root." >&2
        fi
        exit 1
    fi

    local _ics_base=""
    if [[ -n "${ACFS_BOOTSTRAP_DIR:-}" ]]; then
        _ics_base="$ACFS_BOOTSTRAP_DIR"
    elif [[ -n "${SCRIPT_DIR:-}" ]]; then
        _ics_base="$SCRIPT_DIR"
    else
        echo "ERROR: Unable to resolve internal-checksum source root" >&2
        exit 1
    fi

    # The checksum ledger is data, not code. Parse it with a closed grammar,
    # enforce the complete source closure, and verify it before sourcing even
    # logging.sh.
    local _ics_ledger="$ACFS_GENERATED_DIR/internal_checksums.sh"
    if ! acfs_verify_internal_checksums_data "$_ics_base" "$_ics_ledger" true; then
        echo "ERROR: Unable to verify the internal checksum ledger safely" >&2
        exit 1
    fi

    # logging.sh has now been verified as inert bytes from the selected source.
    # shellcheck source=scripts/lib/logging.sh
    source "$ACFS_LIB_DIR/logging.sh"
    log_success "Internal script integrity verified (${ACFS_INTERNAL_CHECKSUMS_COUNT} scripts)"

    if [[ -f "$ACFS_LIB_DIR/security.sh" ]]; then
        # shellcheck source=scripts/lib/security.sh
        source "$ACFS_LIB_DIR/security.sh"
    fi

    if [[ -f "$ACFS_LIB_DIR/contract.sh" ]]; then
        # shellcheck source=scripts/lib/contract.sh
        source "$ACFS_LIB_DIR/contract.sh"
    fi

    if [[ -f "$ACFS_LIB_DIR/install_helpers.sh" ]]; then
        # shellcheck source=scripts/lib/install_helpers.sh
        # Internal helper-bootstrap control must never be supplied by the
        # caller's environment. install.sh owns the runner functions here.
        unset ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE
        source "$ACFS_LIB_DIR/install_helpers.sh"
        unset ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE
    fi

    if [[ -f "$ACFS_LIB_DIR/module_selector.sh" ]]; then
        # shellcheck source=scripts/lib/module_selector.sh
        source "$ACFS_LIB_DIR/module_selector.sh"
    fi

    # Generated manifest installers target Ubuntu/apt. On Arch-family systems
    # route every category through the legacy (pacman-aware) paths instead of
    # refactoring the generator system.
    # acfs_use_generated_for_category is the canonical predicate (used by
    # acfs_use_generated_for_module / acfs_get_module_installer);
    # acfs_use_generated_category is its alias. Override both.
    if [[ "${ACFS_DISTRO_FAMILY:-}" == "arch" ]] && declare -f acfs_use_generated_for_category >/dev/null 2>&1; then
        acfs_use_generated_for_category() { return 1; }
        acfs_use_generated_category() { return 1; }
    fi

    if [[ -f "$ACFS_LIB_DIR/user.sh" ]]; then
        # shellcheck source=scripts/lib/user.sh
        source "$ACFS_LIB_DIR/user.sh"
    fi

    # Source state management for resume/progress tracking (mjt.5.8)
    if [[ -f "$ACFS_LIB_DIR/state.sh" ]]; then
        # shellcheck source=scripts/lib/state.sh
        source "$ACFS_LIB_DIR/state.sh"
        # Bind resume to the verified runtime bytes, not a mutable branch or a
        # version label shared by many commits. Local archives use this same
        # identity without claiming an unrelated remote commit was installed.
        if ! acfs_bind_checkpoint_source; then
            log_error "Unable to bind installation checkpoints to the verified source"
            exit 1
        fi
    fi

    # Source error pattern matcher (report.sh uses get_suggested_fix when available).
    if [[ -f "$ACFS_LIB_DIR/errors.sh" ]]; then
        # shellcheck source=scripts/lib/errors.sh
        source "$ACFS_LIB_DIR/errors.sh"
    fi

    # Source structured failure/success reporting (mjt.5.8).
    if [[ -f "$ACFS_LIB_DIR/report.sh" ]]; then
        # shellcheck source=scripts/lib/report.sh
        source "$ACFS_LIB_DIR/report.sh"
    fi

    # Source error tracking for try_step wrappers (mjt.5.8)
    if [[ -f "$ACFS_LIB_DIR/error_tracking.sh" ]]; then
        # shellcheck source=scripts/lib/error_tracking.sh
        source "$ACFS_LIB_DIR/error_tracking.sh"
    fi

    # Source Ubuntu upgrade library from the same lib dir when available (nb4).
    if [[ -f "$ACFS_LIB_DIR/ubuntu_upgrade.sh" ]]; then
        # shellcheck source=scripts/lib/ubuntu_upgrade.sh
        source "$ACFS_LIB_DIR/ubuntu_upgrade.sh"
        export ACFS_UBUNTU_UPGRADE_LOADED=1
    fi

    # Source tailscale installer (bt5)
    if [[ -f "$ACFS_LIB_DIR/tailscale.sh" ]]; then
        # shellcheck source=scripts/lib/tailscale.sh
        source "$ACFS_LIB_DIR/tailscale.sh"
    fi

    # Source auto-fix modules (bd-19y9.3.4)
    if [[ -f "$ACFS_LIB_DIR/autofix.sh" ]]; then
        # shellcheck source=scripts/lib/autofix.sh
        source "$ACFS_LIB_DIR/autofix.sh"
        export ACFS_AUTOFIX_LOADED=1
    fi
    if [[ -f "$ACFS_LIB_DIR/autofix_existing.sh" ]]; then
        # shellcheck source=scripts/lib/autofix_existing.sh
        source "$ACFS_LIB_DIR/autofix_existing.sh"
    fi

    # Source webhook notification library (bd-2zqr)
    if [[ -f "$ACFS_LIB_DIR/webhook.sh" ]]; then
        # shellcheck source=scripts/lib/webhook.sh
        source "$ACFS_LIB_DIR/webhook.sh"
    fi
    # Source ntfy.sh notification library (bd-2igt6)
    if [[ -f "$ACFS_LIB_DIR/notify.sh" ]]; then
        # shellcheck source=scripts/lib/notify.sh
        source "$ACFS_LIB_DIR/notify.sh"
    fi

    # Source manifest index (data-only, safe to source)
    if [[ -f "$ACFS_GENERATED_DIR/manifest_index.sh" ]]; then
        # shellcheck source=scripts/generated/manifest_index.sh
        source "$ACFS_GENERATED_DIR/manifest_index.sh"
        ACFS_MANIFEST_INDEX_LOADED=true
    else
        ACFS_MANIFEST_INDEX_LOADED=false
    fi

    export ACFS_MANIFEST_INDEX_LOADED
}

# ============================================================
# Source Generated Installers (mjt.5.6)
# Loads generated category scripts for module functions.
# ============================================================
source_generated_installers() {
    if [[ "${ACFS_GENERATED_SOURCED:-false}" == "true" ]]; then
        return 0
    fi

    if [[ -z "${ACFS_GENERATED_DIR:-}" ]]; then
        log_warn "ACFS_GENERATED_DIR not set; cannot source generated installers"
        return 0
    fi

    if [[ ! -d "$ACFS_GENERATED_DIR" ]]; then
        log_warn "Generated installers directory not found: $ACFS_GENERATED_DIR"
        return 0
    fi

    local categories_decl=""
    categories_decl="$(declare -p ACFS_CATEGORIES_IN_ORDER 2>/dev/null || true)"
    if [[ "$categories_decl" != declare\ -a* ]]; then
        log_error "Manifest index is missing canonical category metadata"
        return 1
    fi

    local category=""
    local script=""
    for category in "${ACFS_CATEGORIES_IN_ORDER[@]}"; do
        script="install_${category}.sh"
        if [[ ! -f "$ACFS_GENERATED_DIR/$script" || -L "$ACFS_GENERATED_DIR/$script" ]]; then
            log_error "Generated category library missing or unsafe: $ACFS_GENERATED_DIR/$script"
            return 1
        fi
        # shellcheck source=/dev/null
        source "$ACFS_GENERATED_DIR/$script"
    done

    ACFS_GENERATED_SOURCED=true
    export ACFS_GENERATED_SOURCED
}

# ============================================================
# List Modules (mjt.5.3)
# Prints available modules from manifest_index.sh
# ============================================================
list_modules() {
    if [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" != "true" ]]; then
        echo "Error: Manifest index not loaded. Cannot list modules." >&2
        return 1
    fi

    echo "Available ACFS Modules"
    echo "======================"
    echo ""

    local current_phase=""
    local module=""
    local phase=""
    local category=""
    local deps=""
    local enabled=""
    local key=""
    local enabled_marker=""
    for module in "${ACFS_MODULES_IN_ORDER[@]}"; do
        # Use key variable to prevent arithmetic evaluation with dots
        key="$module"
        phase="${ACFS_MODULE_PHASE[$key]:-?}"
        category="${ACFS_MODULE_CATEGORY[$key]:-?}"
        deps="${ACFS_MODULE_DEPS[$key]:-none}"
        enabled="${ACFS_MODULE_DEFAULT[$key]:-1}"

        if [[ "$phase" != "$current_phase" ]]; then
            echo ""
            echo "Phase $phase:"
            current_phase="$phase"
        fi

        enabled_marker="+"
        if [[ "$enabled" == "0" || "$enabled" == "false" ]]; then
            enabled_marker="-"
        fi

        echo "  [$enabled_marker] $module ($category)"
        if [[ -n "$deps" ]] && [[ "$deps" != "none" ]]; then
            echo "      deps: $deps"
        fi
    done

    echo ""
    echo "Legend: [+] enabled by default, [-] optional"
    echo "Total: ${#ACFS_MODULES_IN_ORDER[@]} modules"
}

# ============================================================
# Print Plan (mjt.5.3)
# Prints the effective execution plan without running installs.
# ============================================================
print_execution_plan() {
    if [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" != "true" ]]; then
        echo "Error: Manifest index not loaded. Cannot print plan." >&2
        return 1
    fi

    echo "ACFS Installation Plan"
    echo "======================"
    echo ""
    echo "Mode: $MODE"
    echo "Selected modules: ${#ACFS_EFFECTIVE_PLAN[@]} of ${#ACFS_MODULES_IN_ORDER[@]} available"
    echo ""

    # Show selection settings if non-default
    if [[ ${#ONLY_MODULES[@]} -gt 0 ]]; then
        echo "Selection: --only ${ONLY_MODULES[*]}"
    elif [[ ${#ONLY_PHASES[@]} -gt 0 ]]; then
        echo "Selection: --only-phase ${ONLY_PHASES[*]}"
    fi
    if [[ ${#SKIP_MODULES[@]} -gt 0 ]]; then
        echo "Skipped:   --skip ${SKIP_MODULES[*]}"
    fi
    if [[ "${NO_DEPS:-false}" == "true" ]]; then
        echo "⚠ --no-deps: dependencies NOT auto-installed"
    fi
    echo ""
    echo "Execution order:"
    echo ""

    local idx=1
    local module phase func key reason generated target
    for module in "${ACFS_EFFECTIVE_PLAN[@]}"; do
        # Use key variable to prevent arithmetic evaluation with dots
        key="$module"
        phase="${ACFS_MODULE_PHASE[$key]:-?}"
        func="${ACFS_MODULE_FUNC[$key]:-?}"
        generated="${ACFS_MODULE_GENERATED[$key]:-?}"
        if [[ "$generated" == "0" ]]; then
            target="[orchestration-owned]"
        else
            target="${func}()"
        fi
        reason="${ACFS_PLAN_REASON[$key]:-}"
        if [[ -n "$reason" ]]; then
            printf "  %2d. [Phase %s] %s -> %s  (%s)\n" "$idx" "$phase" "$module" "$target" "$reason"
        else
            printf "  %2d. [Phase %s] %s -> %s\n" "$idx" "$phase" "$module" "$target"
        fi
        ((++idx))  # Use ++idx to avoid exit on zero under set -e
    done

    echo ""
    echo "Legacy options (will be migrated to --skip):"
    echo "  --skip-postgres: $SKIP_POSTGRES"
    echo "  --skip-vault:    $SKIP_VAULT"
    echo "  --skip-cloud:    $SKIP_CLOUD"
    echo ""
    echo "This is a preview. Run without --print-plan to execute."
}

print_installer_sources() {
    echo "ACFS installer sources (mode: $MODE)"
    echo "Manifest recipes: acfs.manifest.yaml"
    echo "SHA-256 pins below apply to the named installer scripts."
    echo "Selected modules: ${#ACFS_EFFECTIVE_PLAN[@]}"

    local module tool
    for module in "${ACFS_EFFECTIVE_PLAN[@]}"; do
        printf '\n%s — %s\n' "$module" "${ACFS_MODULE_DESC[$module]}"
        tool="${ACFS_MODULE_VERIFIED_INSTALLER_TOOL[$module]:-}"
        if [[ -n "$tool" ]]; then
            # Share the execution path's checksum source selection, including
            # alternate refs and offline caches. This table loads once.
            acfs_load_upstream_checksums || return 1
            if [[ -z "${ACFS_UPSTREAM_URLS[$tool]:-}" || -z "${ACFS_UPSTREAM_SHA256[$tool]:-}" ]]; then
                log_error "Missing installer URL or SHA-256 for $module ($tool)"
                return 1
            fi
            printf '  Installer: %s\n  SHA-256: %s\n' "${ACFS_UPSTREAM_URLS[$tool]}" "${ACFS_UPSTREAM_SHA256[$tool]}"
        fi
        if [[ "${ACFS_MODULE_GENERATED[$module]}" == 0 ]]; then
            echo "  Implementation: install.sh (orchestration)"
        else
            printf '  Manifest implementation: scripts/generated/install_%s.sh (%s)\n' \
                "${ACFS_MODULE_CATEGORY[$module]}" "${ACFS_MODULE_FUNC[$module]}"
        fi
    done
}

# ============================================================
# Auto-Fix Functions (bd-19y9.3.4)
# ============================================================
# Handles automatic fixing of pre-flight issues based on AUTO_FIX_MODE

# Handle a single auto-fix item based on current mode
# Usage: handle_autofix <fix_name> <description>
handle_autofix() {
    local fix_name="$1"
    local description="$2"
    local fix_func="autofix_${fix_name}_fix"

    case "$AUTO_FIX_MODE" in
        "no")
            log_warn "[PRE-FLIGHT] $description"
            log_warn "[PRE-FLIGHT] Use --auto-fix to resolve automatically"
            ;;
        "dry-run")
            log_info "[DRY-RUN] Would auto-fix: $description"
            if type "$fix_func" &>/dev/null; then
                "$fix_func" dry-run 2>&1 | while IFS= read -r line; do
                    log_detail "  $line"
                done
            fi
            ;;
        "yes")
            log_info "[AUTO-FIX] Fixing: $description"
            if type "$fix_func" &>/dev/null; then
                "$fix_func" fix
            else
                log_warn "[AUTO-FIX] Fix function not available: $fix_func"
            fi
            ;;
        "prompt")
            log_warn "[PRE-FLIGHT] $description"
            # In --yes mode or non-TTY (curl|bash), auto-accept the fix
            if [[ "${YES_MODE:-false}" == "true" ]] || [[ ! -t 0 ]]; then
                log_info "[AUTO-FIX] Fixing (non-interactive): $description"
                if type "$fix_func" &>/dev/null; then
                    "$fix_func" fix
                else
                    log_warn "[AUTO-FIX] Fix function not available: $fix_func"
                fi
            elif confirm "Would you like ACFS to fix this automatically?"; then
                log_info "[AUTO-FIX] Fixing: $description"
                if type "$fix_func" &>/dev/null; then
                    "$fix_func" fix
                else
                    log_warn "[AUTO-FIX] Fix function not available: $fix_func"
                fi
            else
                log_warn "[PRE-FLIGHT] Skipped auto-fix for: $description"
            fi
            ;;
    esac
}

# Run auto-fix checks before main preflight validation
run_autofix_checks() {
    # Skip if auto-fix modules not loaded
    if [[ "${ACFS_AUTOFIX_LOADED:-0}" != "1" ]]; then
        return 0
    fi

    # Skip if auto-fix disabled
    if [[ "$AUTO_FIX_MODE" == "no" ]]; then
        log_debug "Auto-fix disabled via --no-auto-fix" 2>/dev/null || true
        return 0
    fi

    log_info "Running auto-fix pre-flight checks..."

    # Check for existing ACFS installation
    # Skip this check when --only or --only-phase is specified, since the user
    # is targeting a specific module on an already-installed system
    if [[ ${#ONLY_MODULES[@]} -eq 0 ]] && [[ ${#ONLY_PHASES[@]} -eq 0 ]]; then
        if type autofix_existing_acfs_needs_handling &>/dev/null; then
            if autofix_existing_acfs_needs_handling 2>/dev/null; then
                local version
                version=$(get_installed_version 2>/dev/null || echo "unknown")
                handle_autofix "existing" "Existing ACFS installation detected (version: $version)"
            fi
        fi
    else
        log_debug "Skipping existing-installation check (--only/--only-phase mode)"
    fi

    # Add more auto-fix checks here as they are implemented.
    # Another package manager at work is not among them: the installer waits for
    # it (ubuntu_wait_for_packages) and never stops it or removes its locks.
    # Do NOT wire scripts/lib/autofix_version_managers.sh (bd-19y9.3.2) in here
    # as-is: it treats any nvm installation as a conflict, but ACFS installs
    # nvm itself (manifest module lang.nvm), so every idempotent re-run would
    # try to dismantle ACFS's own Node toolchain. It needs an "ACFS-managed nvm
    # is not a conflict" rule first.

    log_debug "Auto-fix pre-flight checks complete"
}

# ============================================================
# Pre-Flight Validation
# ============================================================
# Runs system validation checks before installation begins.
# Related beads: agentic_coding_flywheel_setup-545

run_preflight_checks() {
    log_step "0/9" "Running pre-flight validation..."

    local preflight_script=""
    local source_root=""
    local ledger_path=""

    # Preflight is executable policy. Accept it only from the validated
    # bootstrap archive or the canonical local checkout, never from the
    # caller's working directory or an independent mutable network fetch.
    if [[ -n "${SCRIPT_DIR:-}" ]] \
        && [[ -f "$SCRIPT_DIR/scripts/preflight.sh" ]] \
        && [[ ! -L "$SCRIPT_DIR/scripts/preflight.sh" ]]; then
        source_root="$SCRIPT_DIR"
        preflight_script="$SCRIPT_DIR/scripts/preflight.sh"
    elif acfs_bootstrap_dir_is_owned_temp "${ACFS_BOOTSTRAP_DIR:-}" \
        && [[ -f "$ACFS_BOOTSTRAP_DIR/scripts/preflight.sh" ]] \
        && [[ ! -L "$ACFS_BOOTSTRAP_DIR/scripts/preflight.sh" ]]; then
        source_root="$ACFS_BOOTSTRAP_DIR"
        preflight_script="$ACFS_BOOTSTRAP_DIR/scripts/preflight.sh"
    else
        log_error "Trusted preflight script is missing from the selected ACFS source"
        return 1
    fi

    ledger_path="$source_root/scripts/generated/internal_checksums.sh"
    if [[ "$source_root" != "${ACFS_TRUSTED_INTERNAL_SOURCE_ROOT:-}" ]] \
        || [[ ! "${ACFS_TRUSTED_INTERNAL_LEDGER_SHA256:-}" =~ ^[0-9a-f]{64}$ ]] \
        || [[ ! "${ACFS_TRUSTED_PREFLIGHT_SHA256:-}" =~ ^[0-9a-f]{64}$ ]]; then
        log_error "Trusted preflight integrity state is unavailable"
        return 1
    fi

    local ledger_sha=""
    ledger_sha="$(acfs_calculate_file_sha256 "$ledger_path" 2>/dev/null || true)"
    if [[ "$ledger_sha" != "$ACFS_TRUSTED_INTERNAL_LEDGER_SHA256" ]]; then
        log_error "Internal checksum ledger changed after source verification"
        return 1
    fi

    # Bind and hash the exact object that Bash will read, closing the pathname
    # swap window between integrity verification and policy execution.
    local preflight_hash_fd=""
    local preflight_exec_fd=""
    if ! exec {preflight_hash_fd}<"$preflight_script"; then
        log_error "Unable to bind trusted preflight script"
        return 1
    fi
    if ! exec {preflight_exec_fd}<"$preflight_script"; then
        exec {preflight_hash_fd}<&-
        log_error "Unable to bind trusted preflight script for execution"
        return 1
    fi
    if [[ -L "$preflight_script" ]] \
        || { [[ -L "/dev/fd/$preflight_hash_fd" ]] && [[ ! "$preflight_script" -ef "/dev/fd/$preflight_hash_fd" ]]; } \
        || [[ ! "/dev/fd/$preflight_hash_fd" -ef "/dev/fd/$preflight_exec_fd" ]]; then
        exec {preflight_hash_fd}<&-
        exec {preflight_exec_fd}<&-
        log_error "Trusted preflight script changed while it was being opened"
        return 1
    fi
    local preflight_sha=""
    preflight_sha="$(acfs_calculate_file_sha256 "/dev/fd/$preflight_hash_fd" 2>/dev/null || true)"
    exec {preflight_hash_fd}<&-
    if [[ "$preflight_sha" != "$ACFS_TRUSTED_PREFLIGHT_SHA256" ]]; then
        exec {preflight_exec_fd}<&-
        log_error "Trusted preflight script changed after source verification"
        return 1
    fi

    # Run preflight checks and capture exit code correctly
    # (can't use "if ! cmd; then exit_code=$?" because $? would be 0 from the negation)
    local exit_code=0
    local bash_bin=""
    local env_bin=""
    bash_bin="$(acfs_early_system_binary_path bash 2>/dev/null || true)"
    env_bin="$(acfs_early_system_binary_path env 2>/dev/null || true)"
    if [[ -z "$bash_bin" || -z "$env_bin" ]]; then
        exec {preflight_exec_fd}<&-
        log_error "Trusted bash/env is unavailable; preflight checks cannot run"
        return 1
    fi

    local preflight_user=""
    local passwd_line=""
    local preflight_home=""
    local preflight_shell=""
    preflight_user="${TARGET_USER:-}"
    passwd_line="$(acfs_early_getent_passwd_entry "$preflight_user" 2>/dev/null || true)"
    if [[ -z "$passwd_line" ]]; then
        preflight_user="$(acfs_early_resolve_current_user 2>/dev/null || true)"
    fi
    passwd_line="$(acfs_early_getent_passwd_entry "$preflight_user" 2>/dev/null || true)"
    if [[ -n "$passwd_line" ]]; then
        local passwd_remainder="$passwd_line"
        local passwd_field=0
        for ((passwd_field=0; passwd_field<5; passwd_field++)); do
            passwd_remainder="${passwd_remainder#*:}"
        done
        preflight_home="${passwd_remainder%%:*}"
        preflight_shell="${passwd_remainder#*:}"
    fi
    if [[ -z "$preflight_home" || "$preflight_home" != /* || ! -d "$preflight_home" ]]; then
        exec {preflight_exec_fd}<&-
        log_error "Unable to resolve a trusted HOME for preflight checks"
        return 1
    fi

    local preflight_network="${ACFS_PREFLIGHT_NETWORK:-check}"
    if [[ "$preflight_network" != "check" && "$preflight_network" != "skip" ]]; then
        exec {preflight_exec_fd}<&-
        log_error "ACFS_PREFLIGHT_NETWORK must be 'check' or 'skip'"
        return 1
    fi

    local -a preflight_env=(
        -i
        "PATH=/usr/sbin:/usr/bin:/sbin:/bin"
        "LC_ALL=C"
        "HOME=$preflight_home"
        "TARGET_USER=${TARGET_USER:-ubuntu}"
        "ACFS_CHECKSUMS_YAML=$ACFS_CHECKSUMS_YAML"
        "ACFS_PREFLIGHT_NETWORK=$preflight_network"
    )
    if [[ -n "$preflight_shell" && "$preflight_shell" == /* && -x "$preflight_shell" ]]; then
        preflight_env+=("SHELL=$preflight_shell")
    fi
    if [[ -n "${TARGET_HOME:-}" ]]; then
        preflight_env+=("TARGET_HOME=$TARGET_HOME")
    fi

    # Preserve only the network configuration preflight actually needs. Array
    # assignments keep proxy credentials opaque; reject control characters and
    # unbounded values before handing them to env(1).
    local proxy_name=""
    local proxy_value=""
    for proxy_name in HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY \
        http_proxy https_proxy all_proxy no_proxy; do
        proxy_value="${!proxy_name:-}"
        [[ -n "$proxy_value" ]] || continue
        if [[ "$proxy_value" == *$'\n'* || "$proxy_value" == *$'\r'* ]] \
            || ((${#proxy_value} > 8192)); then
            exec {preflight_exec_fd}<&-
            log_error "$proxy_name contains an unsafe or excessively long proxy value"
            return 1
        fi
        preflight_env+=("$proxy_name=$proxy_value")
    done

    "$env_bin" "${preflight_env[@]}" "$bash_bin" --noprofile --norc "/dev/fd/$preflight_exec_fd" \
        || exit_code=$?
    exec {preflight_exec_fd}<&-

    if [[ $exit_code -ne 0 ]]; then
        echo "" >&2
        log_error "Pre-flight validation failed!"
        echo "" >&2
        log_info "Run preflight checks for details:"
        log_info "  bash $preflight_script"
        echo "" >&2
        log_info "Use --skip-preflight to bypass (not recommended)"
        echo "" >&2
        return 1
    fi

    log_success "[0/9] Pre-flight validation passed"
    echo ""
}

ACFS_CURL_BASE_ARGS=(-q --connect-timeout 30 --max-time 300 -fsSL)
_acfs_early_curl_bin="$(acfs_early_system_binary_path curl 2>/dev/null || true)"
_acfs_early_grep_bin="$(acfs_early_system_binary_path grep 2>/dev/null || true)"
if [[ -n "$_acfs_early_curl_bin" && -n "$_acfs_early_grep_bin" ]] && "$_acfs_early_curl_bin" --help all 2>/dev/null | "$_acfs_early_grep_bin" -q -- '--proto'; then
    ACFS_CURL_BASE_ARGS=(-q --proto '=https' --proto-redir '=https' --connect-timeout 30 --max-time 300 -fsSL)
fi
unset _acfs_early_curl_bin _acfs_early_grep_bin

acfs_curl() {
    local curl_bin=""
    curl_bin="$(acfs_early_system_binary_path curl 2>/dev/null || true)"
    if [[ -z "$curl_bin" ]]; then
        log_error "Unable to locate curl"
        return 1
    fi

    "$curl_bin" "${ACFS_CURL_BASE_ARGS[@]}" "$@"
}

# Automatic retry for transient network errors (fast total budget).
ACFS_CURL_RETRY_DELAYS=(0 5 15)

acfs_is_retryable_curl_exit_code() {
    local exit_code="${1:-0}"
    case "$exit_code" in
        6|7|28|35|52|56) return 0 ;; # DNS/connect/timeout/SSL/empty reply/recv error
        *) return 1 ;;
    esac
}

# Decide whether an HTTP status is worth retrying. Mirrors
# scripts/lib/security.sh's acfs_is_retryable_http_status exactly (7a59cb29)
# -- duplicated rather than sourced because acfs_curl_with_retry runs inside
# bootstrap_repo_archive, BEFORE security.sh exists on disk in curl-pipe
# mode (detect_environment only sources it once bootstrap has already
# fetched it). This is the exact fetch leg 64a5a6e8 says it closed 429
# exposure on -- the DEFAULT install path, ref=main, not a pinned SHA --
# and it was still fatal-on-first-429 until this duplication, because the
# 7a59cb29 fix landed only in security.sh's separate download helper.
#
# curl collapses EVERY HTTP >= 400 into exit code 22, so the exit code alone
# cannot tell a rate limit from a genuine 404. Retry: 429/503/502/504.
# Fatal: 404 and 403 -- retrying cannot change the answer.
acfs_is_retryable_http_status() {
    local http_status="${1:-0}"
    case "$http_status" in
        429|503|502|504) return 0 ;;
        *) return 1 ;;
    esac
}

# Seconds to wait per the server's Retry-After header, echoed on stdout.
# Empty when absent or unusable. Mirrors security.sh's
# acfs_retry_after_seconds (see the duplication note above).
acfs_retry_after_seconds() {
    local headers_file="${1:-}"
    [[ -s "$headers_file" ]] || return 0
    local grep_bin="" tail_bin="" sed_bin=""
    grep_bin="$(acfs_early_system_binary_path grep 2>/dev/null || true)"
    tail_bin="$(acfs_early_system_binary_path tail 2>/dev/null || true)"
    sed_bin="$(acfs_early_system_binary_path sed 2>/dev/null || true)"
    [[ -n "$grep_bin" && -n "$tail_bin" && -n "$sed_bin" ]] || return 0
    local value=""
    value="$("$grep_bin" -i '^retry-after:' "$headers_file" 2>/dev/null | "$tail_bin" -1 \
        | "$sed_bin" 's/^[Rr]etry-[Aa]fter:[[:space:]]*//; s/[[:space:]]*$//' || true)"
    [[ "$value" =~ ^[0-9]+$ ]] || return 0
    (( value > 300 )) && value=300
    printf '%s' "$value"
}

acfs_curl_with_retry() {
    local url="$1"
    local output_path="$2"

    if [[ -z "$url" || -z "$output_path" ]]; then
        log_error "acfs_curl_with_retry: missing url or output path"
        return 1
    fi

    local attempt delay exit_code
    local max_attempts="${#ACFS_CURL_RETRY_DELAYS[@]}"
    if (( max_attempts == 0 )); then
        ACFS_CURL_RETRY_DELAYS=(0 5 15)
        max_attempts="${#ACFS_CURL_RETRY_DELAYS[@]}"
    fi

    local mktemp_bin="" rm_bin="" grep_bin="" tail_bin="" awk_bin=""
    mktemp_bin="$(acfs_early_system_binary_path mktemp 2>/dev/null || true)"
    rm_bin="$(acfs_early_system_binary_path rm 2>/dev/null || true)"
    grep_bin="$(acfs_early_system_binary_path grep 2>/dev/null || true)"
    tail_bin="$(acfs_early_system_binary_path tail 2>/dev/null || true)"
    awk_bin="$(acfs_early_system_binary_path awk 2>/dev/null || true)"
    if [[ -z "$mktemp_bin" || -z "$rm_bin" || -z "$grep_bin" || -z "$tail_bin" || -z "$awk_bin" ]]; then
        log_error "Unable to resolve trusted system tools for bootstrap download retry"
        return 1
    fi

    local retries=$((max_attempts - 1))
    for ((attempt=0; attempt<max_attempts; attempt++)); do
        # Capture response headers alongside the body so an HTTP failure can
        # be classified by STATUS rather than by curl's catch-all exit 22.
        local hdr_file=""
        hdr_file="$("$mktemp_bin" "/tmp/acfs-bootstrap-hdr.XXXXXX" 2>/dev/null || true)"

        exit_code=0
        if [[ -n "$hdr_file" ]]; then
            acfs_curl -o "$output_path" -D "$hdr_file" "$url" || exit_code=$?
        else
            acfs_curl -o "$output_path" "$url" || exit_code=$?
        fi

        if (( exit_code == 0 )); then
            [[ -n "$hdr_file" ]] && "$rm_bin" -f "$hdr_file" 2>/dev/null || true
            return 0
        fi

        local retryable=1
        local server_delay=""
        local http_status=""
        if acfs_is_retryable_curl_exit_code "$exit_code"; then
            retryable=0
        elif (( exit_code == 22 )) && [[ -n "$hdr_file" && -s "$hdr_file" ]]; then
            http_status="$("$grep_bin" -oE '^HTTP/[0-9.]+ [0-9]{3}' "$hdr_file" 2>/dev/null \
                | "$tail_bin" -1 | "$awk_bin" '{print $2}')" || http_status=""
            if [[ -n "$http_status" ]] && acfs_is_retryable_http_status "$http_status"; then
                server_delay="$(acfs_retry_after_seconds "$hdr_file")"
                retryable=0
            elif [[ -n "$http_status" ]]; then
                log_detail "HTTP ${http_status} is not retryable"
            fi
        fi

        [[ -n "$hdr_file" ]] && "$rm_bin" -f "$hdr_file" 2>/dev/null || true
        if (( retryable != 0 )); then
            return "$exit_code"
        fi
        if (( attempt + 1 >= max_attempts )); then
            break
        fi

        delay="${ACFS_CURL_RETRY_DELAYS[$((attempt + 1))]}"
        if [[ -n "$server_delay" ]]; then
            delay="$server_delay"
            log_detail "Retry $((attempt + 1))/${retries} after HTTP ${http_status} (honouring Retry-After: ${delay}s)..."
        else
            log_detail "Retry $((attempt + 1))/${retries} (waiting ${delay}s)..."
        fi
        sleep "$delay"
    done

    return "$exit_code"
}

acfs_calculate_file_sha256() {
    local file_path="${1:-}"
    local hash_bin=""
    local env_bin=""
    local hash_output=""
    local hash=""

    env_bin="$(acfs_early_system_binary_path env 2>/dev/null || true)"
    if [[ -z "$env_bin" ]]; then
        log_error "No trusted env tool available for SHA256 calculation"
        return 1
    fi

    hash_bin="$(acfs_early_system_binary_path sha256sum 2>/dev/null || true)"
    if [[ -n "$hash_bin" ]]; then
        hash_output="$("$env_bin" -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
            "$hash_bin" -- "$file_path")" || return 1
    else
        hash_bin="$(acfs_early_system_binary_path shasum 2>/dev/null || true)"
        if [[ -z "$hash_bin" ]]; then
            log_error "No trusted SHA256 tool available (need sha256sum or shasum)"
            return 1
        fi
        hash_output="$("$env_bin" -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
            "$hash_bin" -a 256 -- "$file_path")" || return 1
    fi

    hash="${hash_output%%[[:space:]]*}"
    if [[ ! "$hash" =~ ^[0-9A-Fa-f]{64}$ ]]; then
        log_error "Trusted SHA256 tool returned an invalid digest"
        return 1
    fi
    printf '%s\n' "${hash,,}"
}

# Parse the generated internal-checksum ledger as strict data. The ledger sits
# beside executable code and therefore must never be sourced before its own
# provenance is established; accepting only the generator's tiny data grammar
# prevents command injection while still allowing every tracked file to be
# verified before sourcing.
acfs_load_internal_checksums_data() {
    local ledger_path="${1:-}"
    local bound_fd_path="${2:-false}"
    if [[ -z "$ledger_path" || ! -f "$ledger_path" ]] \
        || { [[ "$bound_fd_path" != "true" ]] && [[ -L "$ledger_path" ]]; }; then
        printf 'ERROR: Internal checksum ledger is missing or unsafe: %s\n' "${ledger_path:-<empty>}" >&2
        return 1
    fi

    local ledger_fd=""
    if ! exec {ledger_fd}<"$ledger_path"; then
        printf 'ERROR: Internal checksum ledger cannot be bound safely\n' >&2
        return 1
    fi
    if [[ ! "/dev/fd/$ledger_fd" -ef "$ledger_path" ]]; then
        exec {ledger_fd}<&-
        printf 'ERROR: Internal checksum ledger changed while being opened\n' >&2
        return 1
    fi

    local stat_bin=""
    local env_bin=""
    local ledger_size=""
    stat_bin="$(acfs_early_system_binary_path stat 2>/dev/null || true)"
    env_bin="$(acfs_early_system_binary_path env 2>/dev/null || true)"
    if [[ -z "$stat_bin" || -z "$env_bin" ]]; then
        exec {ledger_fd}<&-
        printf 'ERROR: Trusted stat/env tools are unavailable for ledger validation\n' >&2
        return 1
    fi
    ledger_size="$("$env_bin" -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
        "$stat_bin" -c '%s' -- "/dev/fd/$ledger_fd" 2>/dev/null || true)"
    if [[ ! "$ledger_size" =~ ^[0-9]+$ ]]; then
        ledger_size="$("$env_bin" -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
            "$stat_bin" -f '%z' "/dev/fd/$ledger_fd" 2>/dev/null || true)"
    fi
    if [[ ! "$ledger_size" =~ ^[0-9]+$ ]] || (( ledger_size == 0 || ledger_size > 65536 )); then
        exec {ledger_fd}<&-
        printf 'ERROR: Internal checksum ledger exceeds its 64 KiB byte bound\n' >&2
        return 1
    fi

    local -a ledger_lines=()
    if ! mapfile -t ledger_lines <&"$ledger_fd"; then
        exec {ledger_fd}<&-
        printf 'ERROR: Internal checksum ledger could not be read\n' >&2
        return 1
    fi
    exec {ledger_fd}<&-

    unset ACFS_INTERNAL_CHECKSUMS ACFS_INTERNAL_CHECKSUMS_COUNT ACFS_INTERNAL_CHECKSUMS_SCHEMA
    declare -gA ACFS_INTERNAL_CHECKSUMS=()

    local entry_re='^[[:space:]]*\[([A-Za-z0-9_./-]+)\]="([0-9a-f]{64})"$'
    local count_re='^ACFS_INTERNAL_CHECKSUMS_COUNT=([0-9]+)$'
    local line=""
    local path=""
    local digest=""
    local parsed_count=0
    local declared_count=""
    local count_seen=0
    local schema_seen=0
    local array_open=false
    local array_seen=false
    local line_count=0
    local parse_state="expect_schema"

    for line in "${ledger_lines[@]}"; do
        ((line_count += 1))
        if (( line_count > 256 )) || ((${#line} > 4096)); then
            printf 'ERROR: Internal checksum ledger exceeds its bounded data grammar\n' >&2
            return 1
        fi
        case "$line" in
            ''|'#'*)
                continue
                ;;
            'ACFS_INTERNAL_CHECKSUMS_SCHEMA=1')
                [[ "$parse_state" == "expect_schema" ]] || {
                    printf 'ERROR: Internal checksum ledger schema is out of order\n' >&2
                    return 1
                }
                ((schema_seen += 1))
                parse_state="expect_array"
                continue
                ;;
            'declare -gA ACFS_INTERNAL_CHECKSUMS=(')
                if [[ "$parse_state" != "expect_array" ]] \
                    || [[ "$array_seen" == "true" || "$array_open" == "true" ]]; then
                    printf 'ERROR: Internal checksum ledger repeats its array declaration\n' >&2
                    return 1
                fi
                array_seen=true
                array_open=true
                parse_state="in_array"
                continue
                ;;
            ')')
                if [[ "$parse_state" != "in_array" || "$array_open" != "true" ]]; then
                    printf 'ERROR: Internal checksum ledger has an unmatched array terminator\n' >&2
                    return 1
                fi
                array_open=false
                parse_state="expect_count"
                continue
                ;;
        esac

        if [[ "$line" =~ $entry_re ]]; then
            if [[ "$parse_state" != "in_array" || "$array_open" != "true" ]]; then
                printf 'ERROR: Internal checksum entry appears outside its data array\n' >&2
                return 1
            fi
            path="${BASH_REMATCH[1]}"
            digest="${BASH_REMATCH[2]}"
            case "$path" in
                /*|*..*)
                    printf 'ERROR: Internal checksum ledger contains an unsafe path: %s\n' "$path" >&2
                    return 1
                    ;;
            esac
            if [[ -n "${ACFS_INTERNAL_CHECKSUMS[$path]+present}" ]]; then
                printf 'ERROR: Internal checksum ledger repeats path: %s\n' "$path" >&2
                return 1
            fi
            ACFS_INTERNAL_CHECKSUMS["$path"]="$digest"
            ((parsed_count += 1))
            continue
        fi

        if [[ "$line" =~ $count_re ]]; then
            if [[ "$parse_state" != "expect_count" ]]; then
                printf 'ERROR: Internal checksum ledger count is out of order\n' >&2
                return 1
            fi
            ((count_seen += 1))
            declared_count="${BASH_REMATCH[1]}"
            parse_state="done"
            continue
        fi

        printf 'ERROR: Internal checksum ledger contains unsupported data: %s\n' "$line" >&2
        return 1
    done

    if (( schema_seen != 1 )) || [[ "$array_seen" != "true" ]] || [[ "$array_open" == "true" ]] \
        || [[ "$parse_state" != "done" ]] || (( count_seen != 1 )) \
        || [[ "$declared_count" != "$parsed_count" ]] || (( parsed_count == 0 )); then
        printf 'ERROR: Internal checksum ledger structure/count is invalid\n' >&2
        return 1
    fi

    # Closed-world trust boundary: every member of the deliberately
    # checksum-controlled bootstrap/critical set must be present exactly once.
    # A self-consistent ledger with a lowered count must not silently narrow
    # that coverage.
    local -a required_paths=(
        install.sh
        checksums.yaml
        scripts/preflight.sh
        scripts/lib/security.sh
        scripts/lib/apt_modules.sh
        scripts/lib/holds.sh
        scripts/lib/github_api.sh
        scripts/lib/contract.sh
        scripts/lib/update.sh
        scripts/lib/doctor.sh
        scripts/lib/acfs-services.sh
        scripts/lib/doctor_fix.sh
        scripts/lib/offline_artifact_pack.sh
        scripts/lib/provisioning_packet.sh
        scripts/lib/autofix.sh
        scripts/lib/autofix_existing.sh
        scripts/lib/autofix_version_managers.sh
        scripts/lib/ubuntu_upgrade.sh
        scripts/lib/upgrade_resume.sh
        scripts/lib/install_helpers.sh
        scripts/lib/logging.sh
        scripts/lib/output.sh
        scripts/lib/gum_ui.sh
        scripts/lib/progress.sh
        scripts/lib/state.sh
        scripts/lib/report.sh
        scripts/lib/error_tracking.sh
        scripts/lib/session.sh
        scripts/lib/os_detect.sh
        scripts/lib/errors.sh
        scripts/lib/user.sh
        scripts/lib/tools.sh
        scripts/lib/tailscale.sh
        scripts/lib/webhook.sh
        scripts/lib/notify.sh
        scripts/lib/stack.sh
        scripts/lib/export-config.sh
        scripts/acfs-global
        scripts/acfs-update
        scripts/lib/nightly_update.sh
        scripts/templates/acfs-upgrade-resume.service
        scripts/templates/acfs-nightly-update.service
        scripts/templates/acfs-nightly-update.timer
        packages/onboard/onboard.sh
        VERSION
        acfs.manifest.yaml
        acfs/AGENTS.md
        acfs/onboard/docs/ntm/command_palette.md
        acfs/tmux/tmux.conf
        acfs/zsh/acfs.zshrc
        acfs/zsh/p10k.zsh
        scripts/completions/_acfs
        scripts/completions/acfs.bash
        scripts/generate-root-agents-md.sh
        scripts/lib/agy_e2e_harness.sh
        scripts/lib/agy_locked.py
        scripts/lib/agy_model_guard.sh
        scripts/lib/capacity.sh
        scripts/lib/changelog.sh
        scripts/lib/cheatsheet.sh
        scripts/lib/continue.sh
        scripts/lib/credential_preflight.sh
        scripts/lib/dashboard.sh
        scripts/lib/info.sh
        scripts/lib/landing_plane.sh
        scripts/lib/module_selector.sh
        scripts/lib/newproj.sh
        scripts/lib/newproj_agents.sh
        scripts/lib/newproj_detect.sh
        scripts/lib/newproj_errors.sh
        scripts/lib/newproj_logging.sh
        scripts/lib/newproj_screens.sh
        scripts/lib/newproj_screens/screen_agents_preview.sh
        scripts/lib/newproj_screens/screen_confirmation.sh
        scripts/lib/newproj_screens/screen_directory.sh
        scripts/lib/newproj_screens/screen_features.sh
        scripts/lib/newproj_screens/screen_progress.sh
        scripts/lib/newproj_screens/screen_project_name.sh
        scripts/lib/newproj_screens/screen_success.sh
        scripts/lib/newproj_screens/screen_tech_stack.sh
        scripts/lib/newproj_screens/screen_welcome.sh
        scripts/lib/newproj_tui.sh
        scripts/lib/ntm_policy.py
        scripts/lib/notifications.sh
        scripts/lib/policy_lint.sh
        scripts/lib/provenance.sh
        scripts/lib/rescue.sh
        scripts/lib/status.sh
        scripts/lib/support.sh
        scripts/lib/swarm_assign.sh
        scripts/lib/swarm_calibration.sh
        scripts/lib/swarm_convergence.sh
        scripts/lib/swarm_doctor.sh
        scripts/lib/swarm_fleet_probe.sh
        scripts/lib/swarm_inventory.sh
        scripts/lib/swarm_launch.sh
        scripts/lib/swarm_launch_recovery.py
        scripts/lib/swarm_packet.sh
        scripts/lib/swarm_plan.sh
        scripts/lib/swarm_simulation.sh
        scripts/lib/swarm_status.sh
        scripts/services-setup.sh
        scripts/agent-readiness-audit.sh
        packages/manifest/src/agent-readiness-audit.ts
        packages/manifest/src/agent-profile-rehearsal.ts
        packages/manifest/src/binary-architecture.ts
        scripts/generated/manifest_index.sh
        scripts/generated/doctor_checks.sh
        scripts/generated/install_all.sh
        scripts/generated/install_base.sh
        scripts/generated/install_users.sh
        scripts/generated/install_filesystem.sh
        scripts/generated/install_shell.sh
        scripts/generated/install_cli.sh
        scripts/generated/install_network.sh
        scripts/generated/install_lang.sh
        scripts/generated/install_tools.sh
        scripts/generated/install_db.sh
        scripts/generated/install_cloud.sh
        scripts/generated/install_agents.sh
        scripts/generated/install_stack.sh
        scripts/generated/install_acfs.sh
    )
    if (( parsed_count != ${#required_paths[@]} )); then
        printf 'ERROR: Internal checksum ledger membership is incomplete or expanded unexpectedly\n' >&2
        return 1
    fi

    local required_path=""
    for required_path in "${required_paths[@]}"; do
        if [[ -z "${ACFS_INTERNAL_CHECKSUMS[$required_path]+present}" ]]; then
            printf 'ERROR: Internal checksum ledger is missing required path: %s\n' "$required_path" >&2
            return 1
        fi
    done

    ACFS_INTERNAL_CHECKSUMS_SCHEMA=1
    ACFS_INTERNAL_CHECKSUMS_COUNT="$declared_count"
    return 0
}

acfs_verify_internal_checksums_data() {
    local source_root="${1:-}"
    local ledger_path="${2:-}"
    local remember_trust="${3:-false}"

    if [[ -z "$source_root" || "$source_root" != /* || ! -d "$source_root" || -L "$source_root" ]]; then
        printf 'ERROR: Internal-checksum source root is missing or unsafe\n' >&2
        return 1
    fi

    # Bind parse and hash descriptors before trusting any ledger entry. Keeping
    # distinct open-file descriptions prevents the parser's EOF offset from
    # making the digest read vacuous, while inode equality closes pathname swaps.
    local ledger_parse_fd=""
    local ledger_hash_fd=""
    if [[ -z "$ledger_path" || ! -f "$ledger_path" || -L "$ledger_path" ]] \
        || ! exec {ledger_parse_fd}<"$ledger_path" \
        || ! exec {ledger_hash_fd}<"$ledger_path"; then
        if [[ "$ledger_parse_fd" =~ ^[0-9]+$ ]]; then
            exec {ledger_parse_fd}<&-
        fi
        if [[ "$ledger_hash_fd" =~ ^[0-9]+$ ]]; then
            exec {ledger_hash_fd}<&-
        fi
        printf 'ERROR: Internal checksum ledger could not be bound\n' >&2
        return 1
    fi
    if { [[ -L "/dev/fd/$ledger_parse_fd" ]] && [[ ! "$ledger_path" -ef "/dev/fd/$ledger_parse_fd" ]]; } \
        || [[ ! "/dev/fd/$ledger_parse_fd" -ef "/dev/fd/$ledger_hash_fd" ]]; then
        exec {ledger_parse_fd}<&-
        exec {ledger_hash_fd}<&-
        printf 'ERROR: Internal checksum ledger changed while being bound\n' >&2
        return 1
    fi
    if ! acfs_load_internal_checksums_data "/dev/fd/$ledger_parse_fd" true; then
        exec {ledger_parse_fd}<&-
        exec {ledger_hash_fd}<&-
        return 1
    fi
    exec {ledger_parse_fd}<&-

    local failed=0
    local rel_path=""
    local expected=""
    local source_file=""
    local actual=""
    for rel_path in "${!ACFS_INTERNAL_CHECKSUMS[@]}"; do
        expected="${ACFS_INTERNAL_CHECKSUMS[$rel_path]}"
        source_file="$source_root/$rel_path"
        if [[ ! -f "$source_file" || -L "$source_file" ]]; then
            printf 'ERROR: INTEGRITY: %s missing or unsafe\n' "$rel_path" >&2
            ((failed += 1))
            continue
        fi
        actual="$(acfs_calculate_file_sha256 "$source_file" 2>/dev/null || true)"
        if [[ -z "$actual" || "$actual" != "$expected" ]]; then
            printf 'ERROR: INTEGRITY: %s checksum mismatch\n' "$rel_path" >&2
            ((failed += 1))
        fi
    done
    if (( failed > 0 )); then
        exec {ledger_hash_fd}<&-
        printf 'ERROR: Internal script integrity check failed: %s file(s) missing, unsafe, or modified\n' "$failed" >&2
        return 1
    fi

    local ledger_sha=""
    ledger_sha="$(acfs_calculate_file_sha256 "/dev/fd/$ledger_hash_fd" 2>/dev/null || true)"
    exec {ledger_hash_fd}<&-
    if [[ ! "$ledger_sha" =~ ^[0-9a-f]{64}$ ]]; then
        printf 'ERROR: Internal checksum ledger digest is unavailable\n' >&2
        return 1
    fi

    if [[ "$remember_trust" == "true" ]]; then
        ACFS_TRUSTED_INTERNAL_LEDGER_SHA256="$ledger_sha"
        ACFS_TRUSTED_PREFLIGHT_SHA256="${ACFS_INTERNAL_CHECKSUMS[scripts/preflight.sh]}"
        ACFS_TRUSTED_INTERNAL_SOURCE_ROOT="$source_root"
    fi
    return 0
}

acfs_download_file_and_verify_sha256() {
    local url="$1"
    local output_path="$2"
    local expected_sha256="$3"
    local label="${4:-download}"

    if [[ -z "$url" || -z "$output_path" || -z "$expected_sha256" ]]; then
        log_error "acfs_download_file_and_verify_sha256: missing url, output path, or expected sha256"
        return 1
    fi

    if [[ "$url" != https://* ]]; then
        log_error "Security error: upstream URL is not HTTPS: $url"
        return 1
    fi

    if ! acfs_curl_with_retry "$url" "$output_path"; then
        log_error "Failed to download $label"
        log_detail "URL: $url"
        return 1
    fi

    local actual_sha256=""
    actual_sha256="$(acfs_calculate_file_sha256 "$output_path")" || actual_sha256=""

    if [[ -z "$actual_sha256" ]] || [[ "$actual_sha256" != "$expected_sha256" ]]; then
        log_error "Security error: checksum mismatch for $label"
        log_detail "URL: $url"
        log_detail "Expected: $expected_sha256"
        log_detail "Actual:   ${actual_sha256:-<missing>}"
        return 1
    fi

    return 0
}

bootstrap_repo_archive() {
    if [[ -n "${SCRIPT_DIR:-}" ]]; then
        return 0
    fi

    local ref="$ACFS_REF"
    # Resolve the ref to an immutable SHA once per run. On the DEFAULT install
    # the ref is "main", so without this every fetch is mutable and needs a
    # cache-buster - leaving the 429 exposure exactly where the clients most
    # likely to hit it are. Resolving also pins the whole run to ONE commit, so
    # a long install cannot straddle a branch that moved mid-run and end up
    # mixing files from two trees.
    #
    # GitHub caches archives for up to 5 minutes, so if resolution fails and we
    # are still on a mutable ref, the cache-buster is retained to guarantee a
    # fresh download.
    local effective_ref=""
    local archive_url=""
    if [[ -z "$BOOTSTRAP_ARCHIVE_PATH" ]]; then
        acfs_resolve_ref_sha "$ref" >/dev/null
        effective_ref="${ACFS_RESOLVED_REF_SHA:-}"
        if [[ ! "$effective_ref" =~ ^[0-9a-f]{40}$ ]]; then
            log_error "Unable to resolve '$ref' to an immutable commit; refusing a mutable bootstrap archive"
            return 1
        fi
        ACFS_COMMIT_SHA_FULL="$effective_ref"
        ACFS_COMMIT_SHA="${effective_ref:0:12}"
        ACFS_REF="$effective_ref"
        ACFS_RAW="https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${ACFS_REF}"
        export ACFS_REF ACFS_RAW
        archive_url="https://github.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/archive/${effective_ref}.tar.gz$(acfs_cache_buster_suffix "$effective_ref")"
    fi
    local ref_safe="${ref//[^a-zA-Z0-9._-]/_}"
    local tmp_dir
    local mktemp_bin=""
    local chmod_bin=""
    local tar_bin=""
    local rm_bin=""
    local find_bin=""
    local bash_bin=""
    local grep_bin=""
    local head_bin=""
    local cut_bin=""
    local tr_bin=""
    local cat_bin=""
    local env_bin=""

    tar_bin="$(acfs_early_system_binary_path tar 2>/dev/null || true)"
    if [[ -z "$tar_bin" ]]; then
        log_error "Bootstrap requires tar (install tar or run from a local checkout)"
        return 1
    fi
    mktemp_bin="$(acfs_early_system_binary_path mktemp 2>/dev/null || true)"
    chmod_bin="$(acfs_early_system_binary_path chmod 2>/dev/null || true)"
    rm_bin="$(acfs_early_system_binary_path rm 2>/dev/null || true)"
    find_bin="$(acfs_early_system_binary_path find 2>/dev/null || true)"
    bash_bin="$(acfs_early_system_binary_path bash 2>/dev/null || true)"
    grep_bin="$(acfs_early_system_binary_path grep 2>/dev/null || true)"
    head_bin="$(acfs_early_system_binary_path head 2>/dev/null || true)"
    cut_bin="$(acfs_early_system_binary_path cut 2>/dev/null || true)"
    tr_bin="$(acfs_early_system_binary_path tr 2>/dev/null || true)"
    cat_bin="$(acfs_early_system_binary_path cat 2>/dev/null || true)"
    env_bin="$(acfs_early_system_binary_path env 2>/dev/null || true)"
    if [[ -z "$mktemp_bin" || -z "$chmod_bin" || -z "$rm_bin" || -z "$find_bin" || -z "$bash_bin" || -z "$grep_bin" || -z "$head_bin" || -z "$cut_bin" || -z "$tr_bin" || -z "$cat_bin" || -z "$env_bin" ]]; then
        log_error "Bootstrap requires core system utilities (mktemp, chmod, rm, find, bash, grep, head, cut, tr, cat, env)"
        return 1
    fi

    # mktemp portability: BSD mktemp requires Xs at end of template; tar doesn't need a .tar.gz suffix.
    ACFS_TMP_ARCHIVE="$("$mktemp_bin" "/tmp/acfs-archive-${ref_safe}.XXXXXX" 2>/dev/null)" || {
        log_fatal "Failed to create temp file for archive"
    }
    _ACFS_TMP_ARCHIVE_CREATED="$ACFS_TMP_ARCHIVE"
    _ACFS_TMP_ARCHIVE_TMP_ROOT="/tmp"
    _ACFS_TMP_ARCHIVE_OWNED=true

    tmp_dir="$("$mktemp_bin" -d "/tmp/acfs-bootstrap-${ref_safe}.XXXXXX" 2>/dev/null)" || {
        log_fatal "Failed to create temp dir for extraction"
    }
    ACFS_BOOTSTRAP_DIR="$tmp_dir"
    _ACFS_BOOTSTRAP_DIR_CREATED="$tmp_dir"
    _ACFS_BOOTSTRAP_DIR_TMP_ROOT="/tmp"
    _ACFS_BOOTSTRAP_DIR_OWNED=true
    # Keep mktemp's private mode until the full extracted tree is validated.

    log_step "Bootstrapping ACFS archive (${ref})"

    # An offline archive is accepted only through the explicit CLI option
    # parsed in this process. Ambient ACFS_TEST_* variables have no authority.
    if [[ -n "$BOOTSTRAP_ARCHIVE_PATH" ]]; then
        if [[ ! "$BOOTSTRAP_ARCHIVE_FD" =~ ^[0-9]+$ ]] \
            || [[ ! -f "/dev/fd/$BOOTSTRAP_ARCHIVE_FD" ]]; then
            log_error "Process-owned local bootstrap archive descriptor is unavailable"
            "$rm_bin" -f "$ACFS_TMP_ARCHIVE"
            "$rm_bin" -rf "$tmp_dir"
            return 1
        fi
        log_detail "Using explicitly selected local archive $BOOTSTRAP_ARCHIVE_PATH"
        if ! "$cat_bin" <&"$BOOTSTRAP_ARCHIVE_FD" >"$ACFS_TMP_ARCHIVE"; then
            exec {BOOTSTRAP_ARCHIVE_FD}<&-
            BOOTSTRAP_ARCHIVE_FD=""
            log_error "Failed to stage local archive for bootstrap"
            "$rm_bin" -f "$ACFS_TMP_ARCHIVE"
            "$rm_bin" -rf "$tmp_dir"
            return 1
        fi
        exec {BOOTSTRAP_ARCHIVE_FD}<&-
        BOOTSTRAP_ARCHIVE_FD=""
    else
        log_detail "Downloading ${archive_url}"
        if ! acfs_curl_with_retry "$archive_url" "$ACFS_TMP_ARCHIVE"; then
            log_error "Failed to download ACFS archive. Try again, or pin ACFS_REF to a tag/sha."
            "$rm_bin" -f "$ACFS_TMP_ARCHIVE"
            "$rm_bin" -rf "$tmp_dir"
            return 1
        fi
    fi

    log_detail "Extracting runtime assets"
    if ! (umask 077; "$env_bin" -i \
        PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
        TAR_OPTIONS= GZIP= BZIP= BZIP2= XZ_OPT= \
        "$tar_bin" --no-same-owner --no-same-permissions --delay-directory-restore \
        --no-xattrs --no-acls --no-selinux -xzf "$ACFS_TMP_ARCHIVE" \
        -C "$tmp_dir" --strip-components=1 \
        --wildcards --wildcards-match-slash \
        "*/scripts/**" \
        "*/packages/onboard/**" \
        "*/packages/manifest/src/agent-readiness-audit.ts" \
        "*/packages/manifest/src/agent-profile-rehearsal.ts" \
        "*/packages/manifest/src/binary-architecture.ts" \
        "*/acfs/**" \
        "*/install.sh" \
        "*/checksums.yaml" \
        "*/acfs.manifest.yaml" \
        "*/VERSION"); then
        log_error "Failed to extract ACFS bootstrap archive (tar error)"
        "$rm_bin" -f "$ACFS_TMP_ARCHIVE"
        return 1
    fi
    # CHANGELOG.md only feeds `acfs changelog`. Archives built from the runtime
    # subset may omit it, and GNU tar fails on an unmatched member, so it gets
    # its own best-effort pass (top level only: `*` must not match `/`).
    (umask 077; "$env_bin" -i \
        PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
        TAR_OPTIONS= GZIP= BZIP= BZIP2= XZ_OPT= \
        "$tar_bin" --no-same-owner --no-same-permissions --delay-directory-restore \
        --no-xattrs --no-acls --no-selinux -xzf "$ACFS_TMP_ARCHIVE" \
        -C "$tmp_dir" --strip-components=1 \
        --wildcards --no-wildcards-match-slash \
        "*/CHANGELOG.md") >/dev/null 2>&1 || true
    "$rm_bin" -f "$ACFS_TMP_ARCHIVE"

    local unsafe_archive_object=""
    if ! unsafe_archive_object="$("$find_bin" -P "$tmp_dir" \
        \( -type l -o \( -type f -links +1 \) -o \( ! -type f ! -type d \) \) \
        -print -quit 2>/dev/null)"; then
        log_error "Failed to inspect the complete extracted bootstrap tree"
        return 1
    fi
    if [[ -n "$unsafe_archive_object" ]]; then
        log_error "Bootstrap archive contains an unsafe link or special filesystem object"
        log_detail "Rejected: $unsafe_archive_object"
        return 1
    fi

    if [[ ! -f "$tmp_dir/install.sh" ]] \
        || [[ ! -f "$tmp_dir/acfs.manifest.yaml" ]] \
        || [[ ! -f "$tmp_dir/checksums.yaml" ]] \
        || [[ ! -f "$tmp_dir/VERSION" ]] \
        || [[ ! -f "$tmp_dir/scripts/preflight.sh" ]] \
        || [[ ! -f "$tmp_dir/scripts/generated/internal_checksums.sh" ]] \
        || [[ ! -f "$tmp_dir/scripts/acfs-global" ]] \
        || [[ ! -f "$tmp_dir/scripts/acfs-update" ]] \
        || [[ ! -f "$tmp_dir/packages/onboard/onboard.sh" ]]; then
        log_error "Bootstrap archive is missing required runtime or integrity files"
        return 1
    fi

    if [[ ! -f "$tmp_dir/scripts/generated/manifest_index.sh" ]]; then
        log_error "Bootstrap archive missing scripts/generated/manifest_index.sh"
        return 1
    fi

    if ! acfs_verify_internal_checksums_data \
        "$tmp_dir" "$tmp_dir/scripts/generated/internal_checksums.sh" true; then
        log_error "Bootstrap archive failed its internal executable integrity contract"
        return 1
    fi

    log_detail "Validating extracted shell scripts (bash -n)"
    local shellcheck_failed=false
    while IFS= read -r -d '' script_file; do
        if ! "$env_bin" -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
            "$bash_bin" --noprofile --norc -n "$script_file" >/dev/null 2>&1; then
            log_error "Syntax error in extracted script: $script_file"
            shellcheck_failed=true
            break
        fi
    done < <("$find_bin" "$tmp_dir" -type f -name "*.sh" -print0)

    if [[ "$shellcheck_failed" == "true" ]]; then
        log_error "Bootstrap validation failed. Retry or pin ACFS_REF to a known-good tag/sha."
        return 1
    fi

    local manifest_sha expected_sha
    manifest_sha="$(acfs_calculate_file_sha256 "$tmp_dir/acfs.manifest.yaml")" || return 1
    expected_sha="$("$grep_bin" -E '^ACFS_MANIFEST_SHA256=' "$tmp_dir/scripts/generated/manifest_index.sh" | "$head_bin" -n 1 | "$cut_bin" -d'=' -f2 | "$tr_bin" -d '"[:space:]\r' || true)"

    if [[ -z "$expected_sha" ]]; then
        log_error "Bootstrap manifest index missing ACFS_MANIFEST_SHA256"
        return 1
    fi

    if [[ "$manifest_sha" != "$expected_sha" ]]; then
        log_error "Bootstrap mismatch: manifest and manifest index disagree."
        log_detail "Expected: $expected_sha"
        log_detail "Actual:   $manifest_sha"
        return 1
    fi

    # Only now make the validated source tree readable by TARGET_USER. Apply
    # deterministic modes instead of trusting archive metadata.
    if ! "$find_bin" -P "$tmp_dir" -type d -exec "$chmod_bin" 0755 {} + \
        || ! "$find_bin" -P "$tmp_dir" -type f -exec "$chmod_bin" 0644 {} + \
        || ! "$find_bin" -P "$tmp_dir/scripts" -type f -name '*.sh' -exec "$chmod_bin" 0755 {} + \
        || ! "$chmod_bin" 0755 "$tmp_dir/scripts/acfs-global" "$tmp_dir/scripts/acfs-update" \
            "$tmp_dir/packages/onboard/onboard.sh"; then
        log_error "Failed to normalize validated bootstrap tree permissions"
        return 1
    fi

    ACFS_BOOTSTRAP_DIR="$tmp_dir"
    ACFS_LIB_DIR="$tmp_dir/scripts/lib"
    ACFS_GENERATED_DIR="$tmp_dir/scripts/generated"
    ACFS_ASSETS_DIR="$tmp_dir/acfs"
    ACFS_CHECKSUMS_YAML="$tmp_dir/checksums.yaml"
    ACFS_MANIFEST_YAML="$tmp_dir/acfs.manifest.yaml"

    export ACFS_BOOTSTRAP_DIR ACFS_LIB_DIR ACFS_GENERATED_DIR ACFS_ASSETS_DIR ACFS_CHECKSUMS_YAML ACFS_MANIFEST_YAML

    log_success "Bootstrap archive ready"
    return 0
}

# Print the first env executable whose --help offers --default-signal.
acfs_signal_capable_env() {
    local candidate="" help=""
    for candidate in "$@"; do
        [[ -n "$candidate" ]] || continue
        if help="$(LC_ALL=C "$candidate" --help 2>&1)" \
            && [[ "$help" == *"--default-signal"* ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

# True when this process has a controlling terminal that sudo can prompt on.
# stdin is the curl pipe in the documented flow, so test /dev/tty itself.
acfs_bootstrap_has_terminal() {
    ( : </dev/tty ) 2>/dev/null
}

# --yes suppresses ACFS's own prompts, not sudo's password prompt. The
# non-prompting handoff runs the verified installer under setsid, which has no
# controlling terminal, so for a non-root caller whose sudo still needs a
# password every privileged step failed, one phase after another (#475).
# Settle sudo here, while this process still owns the terminal.
# Returns 0 when the setsid handoff can keep working (root, passwordless sudo,
# or no sudo for ensure_root to report), 2 when sudo authenticated on the
# terminal and the child must stay on it, and 1 when sudo cannot work.
acfs_bootstrap_sudo_preflight() {
    local sudo_bin=""

    [[ "$EUID" -ne 0 ]] || return 0
    sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
    [[ -n "$sudo_bin" ]] || return 0
    # -k ignores cached credentials. After a recent sudo on this terminal,
    # plain `sudo -n true` succeeds from the terminal's timestamp, but the
    # setsid child has no terminal and cannot use that timestamp, so it would
    # fail exactly as before. Only a policy that needs no password keeps setsid.
    if "$sudo_bin" -n -k true >/dev/null 2>&1; then
        return 0
    fi

    if ! acfs_bootstrap_has_terminal; then
        log_error "sudo needs a password, and with no terminal it cannot ask for one"
        log_error "Run the installer as root, configure passwordless sudo, or start it from an interactive terminal"
        return 1
    fi
    log_warn "sudo needs your password before ACFS can install anything"
    if ! "$sudo_bin" -v; then
        log_error "sudo authentication failed; nothing was installed"
        return 1
    fi
    return 2
}

acfs_run_verified_bootstrap_installer() {
    local verified_installer="${ACFS_BOOTSTRAP_DIR:-}/install.sh"
    local bash_bin=""
    local env_bin=""
    local ps_bin=""
    local setsid_bin=""
    local sleep_bin=""
    bash_bin="$(acfs_early_system_binary_path bash 2>/dev/null || true)"
    env_bin="$(acfs_early_system_binary_path env 2>/dev/null || true)"

    if [[ -z "${ACFS_BOOTSTRAP_DIR:-}" ]] \
        || ! acfs_bootstrap_dir_is_owned_temp "$ACFS_BOOTSTRAP_DIR" \
        || [[ ! -f "$verified_installer" || -L "$verified_installer" ]] \
        || [[ -z "$bash_bin" ]] \
        || [[ -z "$env_bin" ]]; then
        log_error "Verified bootstrap installer is unavailable"
        return 1
    fi

    # Give both handoff paths known signal dispositions. This is essential for
    # the asynchronous path (Bash otherwise starts it with SIGINT/SIGQUIT
    # ignored) and also closes inherited-ignore edge cases on the foreground path.
    # Ubuntu 25.10's default env is uutils 0.2, which lacks --default-signal;
    # GNU env stays installed there as gnuenv (26.04's uutils env supports it).
    if ! env_bin="$(acfs_signal_capable_env "$env_bin" \
        "$(acfs_early_system_binary_path gnuenv 2>/dev/null || true)")"; then
        log_error "Verified bootstrap handoff requires env --default-signal support"
        return 1
    fi

    # A setsid child cannot use the caller's controlling terminal. Keep the
    # documented prompt-capable curl flow in the existing session; non-prompting
    # modes use the stronger process-group supervisor below.
    local prompt_capable_handoff=true
    if [[ "${DRY_RUN:-false}" == "true" ]] \
        || [[ "${PRINT_MODE:-false}" == "true" ]] \
        || [[ "${LIST_MODULES:-false}" == "true" ]] \
        || [[ "${PRINT_PLAN_MODE:-false}" == "true" ]] \
        || [[ "${RESET_STATE_ONLY:-false}" == "true" ]]; then
        prompt_capable_handoff=false
    elif [[ "${YES_MODE:-false}" == "true" ]]; then
        prompt_capable_handoff=false
        # An install that will need sudo stays on the terminal when sudo has
        # to ask for a password there; see acfs_bootstrap_sudo_preflight.
        local sudo_preflight_status=0
        acfs_bootstrap_sudo_preflight || sudo_preflight_status=$?
        case "$sudo_preflight_status" in
            0) ;;
            2) prompt_capable_handoff=true ;;
            *) return 1 ;;
        esac
    fi

    if [[ "${ACFS_BOOTSTRAP_CHILD_STATE:-QUIESCENT}" != "QUIESCENT" ]] \
        || [[ -n "${ACFS_BOOTSTRAP_CHILD_PID:-}" ]] \
        || [[ -n "${ACFS_BOOTSTRAP_CHILD_PGID:-}" ]] \
        || [[ -n "${ACFS_BOOTSTRAP_CHILD_STARTTIME:-}" ]]; then
        log_error "Verified bootstrap handoff is already active"
        ACFS_BOOTSTRAP_PRESERVE_TREE=true
        return 1
    fi

    # Recheck the executable policy object immediately before handing it to a
    # fresh privileged-mode Bash. The archive-wide verifier established the
    # expected value; this check detects accidental mutation after validation.
    local expected_installer_sha="${ACFS_INTERNAL_CHECKSUMS[install.sh]:-}"
    local actual_installer_sha=""
    actual_installer_sha="$(acfs_calculate_file_sha256 "$verified_installer" 2>/dev/null || true)"
    if [[ ! "$expected_installer_sha" =~ ^[0-9a-f]{64}$ ]] \
        || [[ "$actual_installer_sha" != "$expected_installer_sha" ]]; then
        log_error "Verified bootstrap installer changed after archive validation"
        return 1
    fi

    # Remove source-selection arguments consumed by this verifier. A remote run
    # is re-issued with the exact resolved SHA; an explicit local archive keeps
    # its user-supplied ref only as non-authoritative configuration and carries a
    # restrictive marker so it cannot claim remote provenance or start a reboot.
    local original_ref="${ACFS_REF_INPUT:-main}"
    local source_is_local_archive=false
    local child_ref="$original_ref"
    if [[ -n "${BOOTSTRAP_ARCHIVE_PATH:-}" ]]; then
        source_is_local_archive=true
    else
        child_ref="${ACFS_COMMIT_SHA_FULL:-}"
        if [[ ! "$child_ref" =~ ^[0-9a-f]{40}$ ]]; then
            log_error "Verified remote bootstrap has no immutable child ref"
            return 1
        fi
    fi

    # Preserve the relationship between the requested source and checksum refs.
    # When both named the same branch, both must become the same immutable SHA;
    # a deliberately separate checksum ref (for example tag -> main) remains so.
    local original_checksums_ref="${ACFS_CHECKSUMS_REF:-$original_ref}"
    local child_checksums_ref="$original_checksums_ref"
    if [[ "$child_checksums_ref" == "$original_ref" ]]; then
        child_checksums_ref="$child_ref"
    fi

    local -a child_args=()
    local installer_cache_arg_seen=false
    while (($# > 0)); do
        case "$1" in
            --bootstrap-archive|--ref|--checksums-ref)
                if (($# < 2)); then
                    log_error "$1 requires a value"
                    return 1
                fi
                shift 2
                ;;
            --bootstrap-archive=*|--ref=*|--checksums-ref=*|--verified-installer-cache=*)
                if [[ "$1" == --verified-installer-cache=* ]]; then
                    installer_cache_arg_seen=true
                fi
                shift
                ;;
            --verified-installer-cache)
                if (($# < 2)); then
                    log_error "$1 requires a value"
                    return 1
                fi
                installer_cache_arg_seen=true
                shift 2
                ;;
            *)
                child_args+=("$1")
                shift
                ;;
        esac
    done

    child_args+=(--ref "$child_ref" --checksums-ref "$child_checksums_ref")
    if [[ "$installer_cache_arg_seen" == "true" && -z "${ACFS_VERIFIED_INSTALLER_CACHE:-}" ]]; then
        log_error "Verified installer cache argument was not normalized before bootstrap handoff"
        return 1
    fi
    if [[ -n "${ACFS_VERIFIED_INSTALLER_CACHE:-}" ]]; then
        child_args+=(--verified-installer-cache "$ACFS_VERIFIED_INSTALLER_CACHE")
    fi

    log_detail "Handing execution to the verified archive installer"
    local source_kind="remote"
    local original_archive_path=""
    if [[ "$source_is_local_archive" == "true" ]]; then
        source_kind="local_archive"
        original_archive_path="$BOOTSTRAP_ARCHIVE_PATH"
    fi

    if [[ "$prompt_capable_handoff" == "true" ]]; then
        # A foreground child retains /dev/tty behavior and receives terminal
        # signals naturally. Its descendant tree has no dedicated group that we
        # can prove quiescent, so preserve the bounded verified tree on every
        # exit instead of risking use-after-cleanup.
        ACFS_BOOTSTRAP_PRESERVE_TREE=true
        log_warn "Interactive verified handoff will preserve its bootstrap tree: $ACFS_BOOTSTRAP_DIR"
        local interactive_child_status=0
        if "$env_bin" \
            --default-signal=INT \
            --default-signal=QUIT \
            --default-signal=TERM \
            --default-signal=HUP \
            ACFS_LOCAL_ARCHIVE_SOURCE="$source_is_local_archive" \
            ACFS_VERIFIED_BOOTSTRAP_SOURCE="$source_kind" \
            ACFS_BOOTSTRAP_ORIGINAL_ARCHIVE_PATH="$original_archive_path" \
            ACFS_BOOTSTRAP_ORIGINAL_CHECKSUMS_REF="$original_checksums_ref" \
            "$bash_bin" --noprofile --norc -p "$verified_installer" "${child_args[@]}" \
            <&0 >&1 2>&2; then
            interactive_child_status=0
        else
            interactive_child_status=$?
        fi
        return "$interactive_child_status"
    fi

    # Only the non-prompting path needs OS process-group observation and
    # util-linux session creation. Do not make interactive compatibility depend
    # on these supervision-only tools.
    ps_bin="$(acfs_early_system_binary_path ps 2>/dev/null || true)"
    setsid_bin="$(acfs_early_system_binary_path setsid 2>/dev/null || true)"
    sleep_bin="$(acfs_early_system_binary_path sleep 2>/dev/null || true)"
    if [[ -z "$ps_bin" || -z "$setsid_bin" || -z "$sleep_bin" ]]; then
        log_error "Verified non-interactive handoff requires ps, setsid, and sleep"
        return 1
    fi
    local setsid_help=""
    if ! setsid_help="$(LC_ALL=C "$setsid_bin" --help 2>&1)" \
        || [[ "$setsid_help" != *"--wait"* ]]; then
        log_error "Verified bootstrap handoff requires setsid --wait support"
        return 1
    fi

    ACFS_BOOTSTRAP_PS_BIN="$ps_bin"
    ACFS_BOOTSTRAP_SLEEP_BIN="$sleep_bin"
    ACFS_BOOTSTRAP_CHILD_PID=""
    ACFS_BOOTSTRAP_CHILD_PGID=""
    ACFS_BOOTSTRAP_CHILD_STARTTIME=""
    ACFS_BOOTSTRAP_PENDING_SIGNAL=""
    ACFS_BOOTSTRAP_SIGNAL_HANDLING=false
    ACFS_BOOTSTRAP_PRESERVE_TREE=false

    # With monitor mode off, the asynchronous launcher is not born a process-
    # group leader, so setsid can transform that exact $! process without an
    # intermediate fork. Restore the caller's monitor setting immediately.
    local monitor_was_enabled=false
    local monitor_restore_failed=false
    local launch_identity=""
    local launch_starttime=""
    local observed_identity=""
    local observed_pgid=""
    local observed_starttime=""
    local group_validated=false
    local validation_attempt=0
    case "$-" in
        *m*)
            monitor_was_enabled=true
            if ! set +m; then
                log_error "Unable to disable job control for verified bootstrap handoff"
                return 1
            fi
            ;;
    esac

    ACFS_BOOTSTRAP_CHILD_STATE="SPAWNING"
    "$env_bin" \
        --default-signal=INT \
        --default-signal=QUIT \
        --default-signal=TERM \
        --default-signal=HUP \
        ACFS_LOCAL_ARCHIVE_SOURCE="$source_is_local_archive" \
        ACFS_VERIFIED_BOOTSTRAP_SOURCE="$source_kind" \
        ACFS_BOOTSTRAP_ORIGINAL_ARCHIVE_PATH="$original_archive_path" \
        ACFS_BOOTSTRAP_ORIGINAL_CHECKSUMS_REF="$original_checksums_ref" \
        "$setsid_bin" --wait \
        "$bash_bin" --noprofile --norc -p "$verified_installer" "${child_args[@]}" \
        <&0 >&1 2>&2 &
    ACFS_BOOTSTRAP_CHILD_PID=$!
    launch_identity="$(_acfs_bootstrap_proc_identity "$ACFS_BOOTSTRAP_CHILD_PID" 2>/dev/null || true)"
    launch_starttime="${launch_identity#* }"

    if [[ "$monitor_was_enabled" == "true" ]] && ! set -m; then
        monitor_restore_failed=true
    fi

    # Do not trust $! as a group identity until the OS confirms that the exact
    # launcher became its own process-group leader. Signals received during this
    # window remain pending in the SPAWNING state.
    if [[ "$launch_starttime" =~ ^[0-9]+$ ]]; then
        for ((validation_attempt = 0; validation_attempt < 20; validation_attempt++)); do
            observed_identity="$(_acfs_bootstrap_proc_identity "$ACFS_BOOTSTRAP_CHILD_PID" 2>/dev/null || true)"
            observed_pgid="${observed_identity%% *}"
            observed_starttime="${observed_identity#* }"
            if [[ "$observed_pgid" == "$ACFS_BOOTSTRAP_CHILD_PID" ]] \
                && [[ "$observed_starttime" == "$launch_starttime" ]]; then
                group_validated=true
                break
            fi
            if [[ -n "$observed_starttime" && "$observed_starttime" != "$launch_starttime" ]]; then
                break
            fi
            if ! builtin kill -0 "$ACFS_BOOTSTRAP_CHILD_PID" 2>/dev/null; then
                break
            fi
            if ! "$sleep_bin" 0.25; then
                break
            fi
        done
    fi

    if [[ "$group_validated" != "true" ]]; then
        # Descendants may exist even if the leader exited before publication.
        # Do not signal a bare numeric PID after validation failed: it may have
        # exited and been reused. Preserve the source tree because full child
        # identity and quiescence cannot be proven.
        ACFS_BOOTSTRAP_PRESERVE_TREE=true
        log_error "Verified bootstrap child did not establish its expected process group"
        local unvalidated_pending_signal="${ACFS_BOOTSTRAP_PENDING_SIGNAL:-}"
        if [[ -n "$unvalidated_pending_signal" ]]; then
            _acfs_bootstrap_signal_exit "$unvalidated_pending_signal"
        fi
        return 1
    fi

    ACFS_BOOTSTRAP_CHILD_PGID="$ACFS_BOOTSTRAP_CHILD_PID"
    ACFS_BOOTSTRAP_CHILD_STARTTIME="$observed_starttime"
    ACFS_BOOTSTRAP_CHILD_STATE="RUNNING"

    # Replay a signal that arrived in the fork-to-publication window only after
    # the process-group capability is proven.
    local pending_signal="${ACFS_BOOTSTRAP_PENDING_SIGNAL:-}"
    ACFS_BOOTSTRAP_PENDING_SIGNAL=""
    if [[ -n "$pending_signal" ]]; then
        _acfs_signal_handler "$pending_signal"
    fi

    if [[ "$monitor_restore_failed" == "true" ]]; then
        log_error "Unable to restore job control after verified bootstrap handoff"
        _acfs_terminate_bootstrap_group || true
        return 1
    fi

    local child_status=0
    if wait "$ACFS_BOOTSTRAP_CHILD_PID"; then
        child_status=0
    else
        child_status=$?
    fi

    # The group leader can exit while a descendant keeps executing archive
    # bytes. Prove the entire group quiescent before granting cleanup authority.
    if _acfs_wait_for_bootstrap_group_quiescence 20 0.25; then
        _acfs_bootstrap_mark_quiescent
    else
        ACFS_BOOTSTRAP_PRESERVE_TREE=true
        log_error "Verified bootstrap process group remained live after its leader exited"
        if ((child_status == 0)); then
            child_status=1
        fi
    fi

    return "$child_status"
}

_acfs_install_asset_has_symlink_component_under_prefix() {
    local prefix="$1"
    local dest_path="$2"

    case "$dest_path" in
        "$prefix" | "$prefix"/*) ;;
        *) return 1 ;; # Not under prefix; no signal
    esac

    local rel="${dest_path#"$prefix"}"
    rel="${rel#/}"

    local current="$prefix"
    if [[ -L "$current" ]]; then
        return 0
    fi

    if [[ -z "$rel" ]]; then
        return 1
    fi

    local -a parts=()
    IFS='/' read -r -a parts <<< "$rel"
    local part=""

    for part in "${parts[@]}"; do
        [[ -n "$part" ]] || continue
        current="$current/$part"
        if [[ -L "$current" ]]; then
            return 0
        fi
    done

    return 1
}

_acfs_internal_asset_is_rendered_data() {
    local rel_path="${1:-}"
    local lesson_name=""

    case "$rel_path" in
        acfs/onboard/lessons/*.md)
            lesson_name="${rel_path#acfs/onboard/lessons/}"
            [[ -n "$lesson_name" && "$lesson_name" != */* && "$lesson_name" != "." && "$lesson_name" != ".." ]]
            ;;
        CHANGELOG.md)
            # Inert Markdown that `acfs changelog` parses with shell builtins.
            # Kept out of the ledger so a changelog edit cannot break bootstrap
            # verification.
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

_acfs_internal_asset_expected_sha256() {
    local rel_path="${1:-}"
    local expected=""

    if [[ "$rel_path" == "scripts/generated/internal_checksums.sh" ]]; then
        expected="${ACFS_TRUSTED_INTERNAL_LEDGER_SHA256:-}"
    else
        declare -p ACFS_INTERNAL_CHECKSUMS >/dev/null 2>&1 || return 1
        [[ -n "${ACFS_INTERNAL_CHECKSUMS[$rel_path]+present}" ]] || return 1
        expected="${ACFS_INTERNAL_CHECKSUMS[$rel_path]}"
    fi

    [[ "$expected" =~ ^[0-9a-f]{64}$ ]] || return 1
    printf '%s\n' "$expected"
}

install_asset() {
    local rel_path="$1"
    local dest_path="$2"

    # Security: Validate rel_path doesn't contain path traversal
    if [[ "$rel_path" == *".."* ]]; then
        log_error "install_asset: Invalid path (contains '..'): $rel_path"
        return 1
    fi

    if [[ -z "${ACFS_HOME:-}" ]] || [[ -z "${TARGET_HOME:-}" ]]; then
        log_error "install_asset: ACFS_HOME/TARGET_HOME not set (call init_target_paths first)"
        return 1
    fi

    # Select one already-verified source tree and bind every consumed runtime
    # asset back to it. Lessons and CHANGELOG.md are rendered as inert Markdown
    # and are the only explicit non-ledger data exceptions; executable/config/
    # policy assets must remain members of the closed internal checksum set.
    local source_root=""
    local trusted_source_root="${ACFS_TRUSTED_INTERNAL_SOURCE_ROOT:-}"
    if [[ -n "${ACFS_BOOTSTRAP_DIR:-}" ]]; then
        source_root="$ACFS_BOOTSTRAP_DIR"
    else
        source_root="${SCRIPT_DIR:-}"
    fi
    if [[ -z "$trusted_source_root" || "$trusted_source_root" != /* || "$trusted_source_root" == "/" ]] \
        || [[ ! -d "$trusted_source_root" || -L "$trusted_source_root" ]] \
        || [[ "$source_root" != "$trusted_source_root" ]]; then
        log_error "install_asset: Selected source tree is not the verified ACFS tree"
        return 1
    fi

    local source_asset="$source_root/$rel_path"
    if [[ ! -f "$source_asset" || -L "$source_asset" ]]; then
        log_error "install_asset: Source asset is missing or unsafe in the selected ACFS tree: $rel_path"
        return 1
    fi

    local expected_source_sha=""
    local actual_source_sha=""
    if ! _acfs_internal_asset_is_rendered_data "$rel_path"; then
        expected_source_sha="$(_acfs_internal_asset_expected_sha256 "$rel_path" 2>/dev/null || true)"
        if [[ ! "$expected_source_sha" =~ ^[0-9a-f]{64}$ ]]; then
            log_error "install_asset: Source asset is outside the internal checksum contract: $rel_path"
            return 1
        fi
        actual_source_sha="$(acfs_calculate_file_sha256 "$source_asset" 2>/dev/null || true)"
        if [[ "$actual_source_sha" != "$expected_source_sha" ]]; then
            log_error "install_asset: Source asset changed after source verification: $rel_path"
            return 1
        fi
    fi

    local -a sudo_cmd=()
    local sudo_bin=""
    if [[ $EUID -ne 0 ]]; then
        sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
        if [[ -n "$sudo_bin" ]]; then
            sudo_cmd=("$sudo_bin")
        fi
    fi

    local mkdir_bin=""
    local cp_bin=""
    mkdir_bin="$(acfs_early_system_binary_path mkdir 2>/dev/null || true)"
    if [[ -z "$mkdir_bin" ]]; then
        log_error "install_asset: Unable to locate mkdir"
        return 1
    fi
    cp_bin="$(acfs_early_system_binary_path cp 2>/dev/null || true)"
    if [[ -z "$cp_bin" ]]; then
        log_error "install_asset: Unable to locate cp"
        return 1
    fi

    # Security: Validate dest_path is under expected directories
    local allowed_prefixes=("$ACFS_HOME" "$TARGET_HOME" "/data" "/usr/local/bin")
    if [[ -n "${ACFS_BIN_DIR:-}" ]] && [[ "$ACFS_BIN_DIR" == /* ]] && [[ "$ACFS_BIN_DIR" != "/" ]]; then
        allowed_prefixes+=("$ACFS_BIN_DIR")
    fi
    local valid_dest=false
    for prefix in "${allowed_prefixes[@]}"; do
        [[ -n "$prefix" ]] || continue
        case "$dest_path" in
            "$prefix" | "$prefix"/*)
                valid_dest=true
                break
                ;;
        esac
    done
    if [[ "$valid_dest" != "true" ]]; then
        log_error "install_asset: Destination outside allowed paths: $dest_path"
        return 1
    fi

    # Ensure destination directory exists (matches install_asset_from_path behavior)
    local _ia_dest_dir
    _ia_dest_dir="$(dirname "$dest_path")"
    if [[ ! -d "$_ia_dest_dir" ]]; then
        if [[ -w "$(dirname "$_ia_dest_dir" 2>/dev/null)" ]] || [[ $EUID -eq 0 ]]; then
            "$mkdir_bin" -p "$_ia_dest_dir" 2>/dev/null || true
        elif [[ ${#sudo_cmd[@]} -gt 0 ]]; then
            "${sudo_cmd[@]}" "$mkdir_bin" -p "$_ia_dest_dir" 2>/dev/null || true
        fi
    fi

    # If running with elevated privileges, refuse to write through symlink path
    # components for sensitive destinations (prevents symlink clobber attacks).
    if [[ $EUID -eq 0 ]]; then
        if _acfs_install_asset_has_symlink_component_under_prefix "$ACFS_HOME" "$dest_path" || \
           _acfs_install_asset_has_symlink_component_under_prefix "$TARGET_HOME" "$dest_path" || \
           _acfs_install_asset_has_symlink_component_under_prefix "/usr/local/bin" "$dest_path"; then
            log_error "install_asset: Refusing to write through symlink path component: $dest_path"
            return 1
        fi
        if [[ -n "${ACFS_BIN_DIR:-}" ]] && [[ "$ACFS_BIN_DIR" == /* ]] && [[ "$ACFS_BIN_DIR" != "/" ]] && \
           [[ "$ACFS_BIN_DIR" != "/usr/local/bin" ]] && \
           _acfs_install_asset_has_symlink_component_under_prefix "$ACFS_BIN_DIR" "$dest_path"; then
            log_error "install_asset: Refusing to write through symlink path component: $dest_path"
            return 1
        fi
    fi

    local dest_dir
    dest_dir="$(dirname "$dest_path")"

    if [[ -L "$dest_path" || ( -e "$dest_path" && ! -f "$dest_path" ) ]]; then
        log_error "install_asset: Refusing to replace a linked or non-regular destination: $dest_path"
        return 1
    fi

    # Publishing a replacement needs permission on the parent directory, even
    # when an existing file itself is writable. Keep the same privilege runner
    # for staging, metadata preservation, verification and the final rename.
    local need_sudo=false
    [[ -w "$dest_dir" ]] || need_sudo=true
    if [[ -e "$dest_path" ]]; then
        [[ -w "$dest_path" ]] || need_sudo=true
        [[ -O "$dest_path" || $EUID -eq 0 ]] || need_sudo=true
    fi

    if [[ "$need_sudo" == "true" ]] && [[ ${#sudo_cmd[@]} -eq 0 ]]; then
        log_error "install_asset: Destination not writable and sudo not available: $dest_path"
        return 1
    fi

    local mktemp_bin="" chmod_bin="" mv_bin="" sha256sum_bin=""
    mktemp_bin="$(acfs_early_system_binary_path mktemp)" || return 1
    chmod_bin="$(acfs_early_system_binary_path chmod)" || return 1
    mv_bin="$(acfs_early_system_binary_path mv)" || return 1
    sha256sum_bin="$(acfs_early_system_binary_path sha256sum)" || return 1
    local -a publish_cmd=()
    if [[ "$need_sudo" == "true" ]]; then
        publish_cmd=("${sudo_cmd[@]}")
    fi

    # Never truncate the live inode: it may still be executing in an agent's
    # session, and a partial copy or failed verification must leave its previous
    # working bytes intact. An adjacent candidate keeps rename on one filesystem.
    # Retain failed candidates for diagnostics; only a successful rename consumes
    # the temporary file, without changing the installer's signal/EXIT traps.
    local staged_asset=""
    if ! staged_asset="$("${publish_cmd[@]}" "$mktemp_bin" "$dest_dir/.acfs-asset.XXXXXX")"; then
        log_error "install_asset: Cannot stage the verified source asset beside: $dest_path"
        return 1
    fi
    if ! "${publish_cmd[@]}" "$cp_bin" -- "$source_asset" "$staged_asset"; then
        log_error "install_asset: Failed to copy verified source asset: $rel_path (candidate retained: $staged_asset)"
        return 1
    fi
    if [[ -n "$expected_source_sha" ]]; then
        local staged_digest=""
        staged_digest="$("${publish_cmd[@]}" "$sha256sum_bin" -- "$staged_asset" 2>/dev/null)" || staged_digest=""
        # sha256sum prefixes escaped filename records with a backslash. The
        # temporary file can inherit a literal backslash from a custom home.
        staged_digest="${staged_digest#\\}"
        if [[ "${staged_digest%% *}" != "$expected_source_sha" ]]; then
            log_error "install_asset: Staged asset does not match the verified source: $rel_path (candidate retained: $staged_asset)"
            return 1
        fi
    fi

    if [[ -L "$dest_path" || ( -e "$dest_path" && ! -f "$dest_path" ) ]]; then
        log_error "install_asset: Destination changed to a linked or non-regular file: $dest_path (candidate retained: $staged_asset)"
        return 1
    fi
    if [[ -f "$dest_path" ]]; then
        # cp onto a live file used to preserve its owner, permissions and ACL.
        # Apply those attributes to the already verified candidate instead.
        if ! "${publish_cmd[@]}" "$cp_bin" --attributes-only --preserve=mode,ownership -- "$dest_path" "$staged_asset"; then
            log_error "install_asset: Cannot preserve destination attributes: $dest_path (candidate retained: $staged_asset)"
            return 1
        fi
    else
        # Match a fresh copy's source permissions and current umask, without
        # importing special bits or shared writes from a developer checkout.
        # Validate stat/umask output before using it in shell arithmetic.
        local stat_bin="" source_mode="" creation_mask="" install_mode=""
        stat_bin="$(acfs_early_system_binary_path stat)" || return 1
        source_mode="$("${publish_cmd[@]}" "$stat_bin" -c '%a' -- "$source_asset")" || source_mode=""
        creation_mask="$(builtin umask)" || creation_mask=""
        if [[ ! "$source_mode" =~ ^[0-7]{1,4}$ || ! "$creation_mask" =~ ^[0-7]{1,4}$ ]]; then
            log_error "install_asset: Cannot determine new asset permissions: $rel_path (candidate retained: $staged_asset)"
            return 1
        fi
        printf -v install_mode '%04o' "$((8#$source_mode & 0777 & ~8#$creation_mask & ~0022))"
        if ! "${publish_cmd[@]}" "$chmod_bin" "$install_mode" -- "$staged_asset"; then
            log_error "install_asset: Cannot set new asset permissions: $rel_path (candidate retained: $staged_asset)"
            return 1
        fi
    fi
    if ! "${publish_cmd[@]}" "$mv_bin" -fT -- "$staged_asset" "$dest_path"; then
        log_error "install_asset: Cannot publish the verified source asset: $rel_path (candidate retained: $staged_asset)"
        return 1
    fi
}

install_asset_from_path() {
    local src_path="$1"
    local dest_path="$2"

    if [[ -z "$src_path" || -z "$dest_path" ]]; then
        log_error "install_asset_from_path: Missing source or destination path"
        return 1
    fi

    if [[ ! -f "$src_path" ]]; then
        log_error "install_asset_from_path: Source file not found: $src_path"
        return 1
    fi

    local dest_dir
    dest_dir="$(dirname "$dest_path")"

    local -a sudo_cmd=()
    local sudo_bin=""
    if [[ $EUID -ne 0 ]]; then
        sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
        if [[ -n "$sudo_bin" ]]; then
            sudo_cmd=("$sudo_bin")
        fi
    fi

    local mkdir_bin=""
    local cp_bin=""
    mkdir_bin="$(acfs_early_system_binary_path mkdir 2>/dev/null || true)"
    if [[ -z "$mkdir_bin" ]]; then
        log_error "install_asset_from_path: Unable to locate mkdir"
        return 1
    fi
    cp_bin="$(acfs_early_system_binary_path cp 2>/dev/null || true)"
    if [[ -z "$cp_bin" ]]; then
        log_error "install_asset_from_path: Unable to locate cp"
        return 1
    fi

    local need_sudo=false
    if [[ -e "$dest_path" ]]; then
        [[ -w "$dest_path" ]] || need_sudo=true
    else
        [[ -w "$dest_dir" ]] || need_sudo=true
    fi

    if [[ "$need_sudo" == "true" ]] && [[ ${#sudo_cmd[@]} -eq 0 ]]; then
        log_error "install_asset_from_path: Destination not writable and sudo not available: $dest_path"
        return 1
    fi

    if [[ "$need_sudo" == "true" ]]; then
        if ! "${sudo_cmd[@]}" "$mkdir_bin" -p "$dest_dir"; then
            log_error "install_asset_from_path: Failed to create destination directory: $dest_dir"
            return 1
        fi
        if ! "${sudo_cmd[@]}" "$cp_bin" "$src_path" "$dest_path"; then
            log_error "install_asset_from_path: Failed to copy $src_path to $dest_path"
            return 1
        fi
    else
        if ! "$mkdir_bin" -p "$dest_dir"; then
            log_error "install_asset_from_path: Failed to create destination directory: $dest_dir"
            return 1
        fi
        if ! "$cp_bin" "$src_path" "$dest_path"; then
            log_error "install_asset_from_path: Failed to copy $src_path to $dest_path"
            return 1
        fi
    fi

    if [[ ! -f "$dest_path" ]]; then
        log_error "install_asset_from_path: File not created: $dest_path"
        return 1
    fi
}

install_checksums_yaml() {
    local dest_path="$1"

    if [[ -z "$dest_path" ]]; then
        log_error "install_checksums_yaml: Missing destination path"
        return 1
    fi

    # If checksums ref matches the install ref, use the standard asset path.
    if [[ -z "${ACFS_CHECKSUMS_REF:-}" || -z "${ACFS_REF_INPUT:-}" || "$ACFS_CHECKSUMS_REF" == "$ACFS_REF_INPUT" ]]; then
        install_asset "checksums.yaml" "$dest_path"
        return $?
    fi

    # Otherwise, fetch checksums from the dedicated checksums ref.
    # Preserve the exact fetched bytes, including all trailing newlines, for
    # provenance checks against the committed checksums.yaml blob.
    local content=""
    local sentinel="__ACFS_EOF_SENTINEL__"
    content="$(acfs_fetch_fresh_checksums_via_api && printf '%s' "$sentinel")" || {
        # FALLBACK, reached only when the GitHub API call above failed.
        # A stale checksums.yaml would mean verifying against the wrong
        # checksums, so for a MUTABLE ref freshness is a correctness
        # requirement and the cache-buster stays. For an immutable SHA the file
        # cannot change, so the buster is dropped and the request stays
        # cacheable - which matters most here, since the API failure that got us
        # into this branch is often rate limiting on the same infrastructure.
        local eff_cref
        acfs_resolve_ref_sha "$ACFS_CHECKSUMS_REF" >/dev/null
        eff_cref="${ACFS_RESOLVED_REF_SHA:-$ACFS_CHECKSUMS_REF}"
        content="$(
            acfs_fetch_url_content "https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${eff_cref}/checksums.yaml$(acfs_cache_buster_suffix "$eff_cref")" &&
                printf '%s' "$sentinel"
        )" || {
            log_error "Failed to fetch checksums.yaml from ref '${ACFS_CHECKSUMS_REF}'"
            return 1
        }
    }
    content="${content%"$sentinel"}"
    if ! ( acfs_parse_checksums_content "$content" && acfs_validate_upstream_checksums ); then
        log_error "Fetched checksums.yaml from ref '${ACFS_CHECKSUMS_REF}' failed validation"
        return 1
    fi

    local dest_dir
    dest_dir="$(dirname "$dest_path")"

    local -a sudo_cmd=()
    local sudo_bin=""
    if [[ $EUID -ne 0 ]]; then
        sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
        if [[ -n "$sudo_bin" ]]; then
            sudo_cmd=("$sudo_bin")
        fi
    fi

    local mkdir_bin=""
    local tee_bin=""
    mkdir_bin="$(acfs_early_system_binary_path mkdir 2>/dev/null || true)"
    if [[ -z "$mkdir_bin" ]]; then
        log_error "install_checksums_yaml: Unable to locate mkdir"
        return 1
    fi
    tee_bin="$(acfs_early_system_binary_path tee 2>/dev/null || true)"
    if [[ -z "$tee_bin" ]]; then
        log_error "install_checksums_yaml: Unable to locate tee"
        return 1
    fi

    if [[ ! -d "$dest_dir" ]]; then
        if [[ -w "$(dirname "$dest_dir" 2>/dev/null)" ]] || [[ $EUID -eq 0 ]]; then
            "$mkdir_bin" -p "$dest_dir" 2>/dev/null || true
        elif [[ ${#sudo_cmd[@]} -gt 0 ]]; then
            "${sudo_cmd[@]}" "$mkdir_bin" -p "$dest_dir" 2>/dev/null || true
        fi
    fi

    local need_sudo=false
    if [[ -e "$dest_path" ]]; then
        [[ -w "$dest_path" ]] || need_sudo=true
    else
        [[ -w "$dest_dir" ]] || need_sudo=true
    fi

    if [[ "$need_sudo" == "true" ]] && [[ ${#sudo_cmd[@]} -eq 0 ]]; then
        log_error "install_checksums_yaml: Destination not writable and sudo not available: $dest_path"
        return 1
    fi

    if [[ "$need_sudo" == "true" ]]; then
        if ! printf '%s' "$content" | "${sudo_cmd[@]}" "$tee_bin" "$dest_path" >/dev/null; then
            log_error "install_checksums_yaml: Failed to write $dest_path"
            return 1
        fi
    else
        if ! printf '%s' "$content" > "$dest_path"; then
            log_error "install_checksums_yaml: Failed to write $dest_path"
            return 1
        fi
    fi

    if [[ ! -f "$dest_path" ]]; then
        log_error "install_checksums_yaml: File not created: $dest_path"
        return 1
    fi
}

_acfs_clean_runner_env_allowed() {
    local user_home="${1:-}"
    local assignment="${2:-}"
    local value=""
    local leaf=""
    local component=""

    case "$assignment" in
        ATUIN_NO_MODIFY_PATH=1|AM_INSTALL_SKIP_MCP_SETUP=1|AM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1|RU_NON_INTERACTIVE=1|SKIP_CHECKSUM=0)
            return 0
            ;;
        "LOCK_FILE=$user_home/.cache/acfs/aadc-install.lock")
            [[ ! -L "$user_home" && ! -L "$user_home/.cache" && ! -L "$user_home/.cache/acfs" ]]
            return $?
            ;;
        "GROK_BIN_DIR=$user_home/.local/bin")
            return 0
            ;;
        TMPDIR=*)
            value="${assignment#TMPDIR=}"
            for component in \
                "$user_home" \
                "$user_home/.cache" \
                "$user_home/.cache/acfs" \
                "$user_home/.cache/acfs/installer-tmp"; do
                [[ ! -L "$component" ]] || return 1
            done
            if [[ "$value" == "$user_home/.cache/acfs/installer-tmp" ]]; then
                [[ -d "$value" && ! -L "$value" ]]
                return $?
            fi
            case "$value" in
                "$user_home/.cache/acfs/installer-tmp/"*) ;;
                *) return 1 ;;
            esac
            leaf="${value#"$user_home/.cache/acfs/installer-tmp/"}"
            [[ -n "$leaf" && "$leaf" != "." && "$leaf" != ".." ]] || return 1
            [[ "$leaf" != *[!A-Za-z0-9._-]* ]] || return 1
            [[ -d "$value" && ! -L "$value" ]]
            return $?
            ;;
    esac
    return 1
}

_acfs_validate_clean_runner_command() {
    local user_home="${1:-}"
    shift || return 1
    local -a argv=("$@")
    local index=0
    local assignment=""
    local name=""
    local seen_names=":"
    local runner=""
    local entrypoint=""

    [[ ${#argv[@]} -gt 0 ]] || {
        log_error "Clean target runner requires a command"
        return 1
    }

    if [[ "${argv[0]}" == "env" ]]; then
        index=1
        while [[ "$index" -lt "${#argv[@]}" && "${argv[index]}" == *=* ]]; do
            assignment="${argv[index]}"
            name="${assignment%%=*}"
            case "$seen_names" in
                *":$name:"*)
                    log_error "Duplicate clean runner environment variable: $name"
                    return 1
                    ;;
            esac
            if ! _acfs_clean_runner_env_allowed "$user_home" "$assignment"; then
                log_error "Refusing unapproved clean runner environment variable: $name"
                return 1
            fi
            seen_names+="$name:"
            ((index += 1))
        done
    fi

    [[ "$index" -lt "${#argv[@]}" ]] || {
        log_error "Clean target runner is missing bash or sh"
        return 1
    }
    runner="${argv[index]}"
    case "$runner" in
        bash|sh) ;;
        *)
            log_error "Refusing unapproved clean target runner: $runner"
            return 1
            ;;
    esac
    ((index += 1))
    [[ "$index" -lt "${#argv[@]}" ]] || {
        log_error "Clean target runner is missing a verified file or stdin mode"
        return 1
    }

    entrypoint="${argv[index]}"
    if [[ "$entrypoint" == "-s" ]]; then
        ((index += 1))
        if [[ "$index" -ge "${#argv[@]}" || "${argv[index]}" != "--" ]]; then
            log_error "Clean target runner stdin mode requires -- before script arguments"
            return 1
        fi
        return 0
    fi
    if [[ "$entrypoint" != /* || ! -f "$entrypoint" || -L "$entrypoint" ]]; then
        log_error "Clean target runner requires a regular, non-symlink absolute script file"
        return 1
    fi
}

# Generated optional modules report a non-fatal failure through
# record_skipped_tool "<module>" "<reason>" when it is defined (else they fall
# back to state_tool_skip). install.sh does not source scripts/lib/tools.sh, so
# this is the installer's own implementation: it keeps the persisted skip
# marker and additionally records the module for the final summary box, using
# the categorized reason the module set (checksum, network, missing
# dependency, ...) when the generated call site only says "verified installer
# failed" (#387).
record_skipped_tool() {
    local module="${1:-}"
    local reason="${2:-installation failed}"
    local existing=""

    [[ -n "$module" ]] || return 0
    if [[ "$reason" == "verified installer failed" && -n "${ACFS_LAST_MODULE_FAILURE_REASON:-}" ]]; then
        reason="$ACFS_LAST_MODULE_FAILURE_REASON"
    fi
    ACFS_LAST_MODULE_FAILURE_REASON=""
    # Verify-step reasons embed the whole probe command; keep the box readable.
    if (( ${#reason} > 72 )); then
        reason="${reason:0:69}..."
    fi

    for existing in "${ACFS_OPTIONAL_MODULE_SKIPS[@]}" "${ACFS_MODULE_FAILURES[@]}"; do
        if [[ "$existing" == "$module ("* ]]; then
            return 0
        fi
    done
    if [[ "${STRICT_MODE:-false}" == true ]]; then
        ACFS_MODULE_FAILURES+=("$module ($reason)")
        return 0
    fi
    ACFS_OPTIONAL_MODULE_SKIPS+=("$module ($reason)")

    if type -t state_tool_skip >/dev/null 2>&1; then
        state_tool_skip "$module" || true
    fi
    return 0
}

# Map a checksums.yaml tool key (pfr, ubs, ...) to its manifest module id
# (stack.power_failure_resumer, stack.ultimate_bug_scanner, ...) using the
# generated ACFS_MODULE_VERIFIED_INSTALLER_TOOL index, so the legacy stack
# phase names a skipped module exactly as the generated dispatch and
# `acfs doctor` do. A module in the preferred category wins; otherwise any
# module with that tool key (the legacy stack phase also installs utils.*
# and agents.* tools). Falls back to "<category>.<tool>" when the index is
# not loaded or does not know the tool (#389).
acfs_module_id_for_verified_installer_tool() {
    local tool="${1:-}"
    local category="${2:-stack}"
    local map_decl=""
    local module_id=""
    local any_match=""

    [[ -n "$tool" ]] || return 1
    map_decl="$(declare -p ACFS_MODULE_VERIFIED_INSTALLER_TOOL 2>/dev/null || true)"
    if [[ "$map_decl" == declare\ -A* ]]; then
        for module_id in "${!ACFS_MODULE_VERIFIED_INSTALLER_TOOL[@]}"; do
            [[ "${ACFS_MODULE_VERIFIED_INSTALLER_TOOL[$module_id]}" == "$tool" ]] || continue
            if [[ "$module_id" == "$category."* ]]; then
                printf '%s\n' "$module_id"
                return 0
            fi
            [[ -n "$any_match" ]] || any_match="$module_id"
        done
    fi
    if [[ -n "$any_match" ]]; then
        printf '%s\n' "$any_match"
        return 0
    fi
    printf '%s.%s\n' "$category" "$tool"
}

# True when the loaded manifest index marks <module id> `optional: false`.
# Without an index, or for a module it does not know, this is false so callers
# stay on the lenient path instead of inventing a failure.
acfs_legacy_module_is_required() {
    local module_id="${1:-}"
    local map_decl=""

    [[ -n "$module_id" ]] || return 1
    if type -t acfs_module_explicitly_selected &>/dev/null \
        && acfs_module_explicitly_selected "$module_id"; then
        return 0
    fi
    map_decl="$(declare -p ACFS_MODULE_OPTIONAL 2>/dev/null || true)"
    [[ "$map_decl" == declare\ -A* ]] || return 1
    [[ "${ACFS_MODULE_OPTIONAL[$module_id]:-}" == "0" ]]
}

# Carry optional-module semantics through nested try_step calls. Merely
# logging a required failure as a warning must never make it optional.
acfs_try_module_step() {
    local module_id="$1"
    shift
    if acfs_legacy_module_is_required "$module_id"; then
        try_step "$@"
    else
        try_step_optional "$@"
    fi
}

# Some modules have no steps written out in this file, and an ordinary install
# doesn't go through the generated phases. Run the manifest's installer for one
# of them, or a first install records the module as selected and never sets it up.
acfs_run_manifest_module() {
    local module_id="$1"
    local description="$2"
    local installer=""

    acfs_legacy_module_selected "$module_id" || return 0
    acfs_module_supports_family "$module_id" || return 0
    if acfs_should_skip_module "$module_id"; then
        log_detail "$module_id already set up"
        return 0
    fi
    if [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" == "true" ]]; then
        installer="${ACFS_MODULE_FUNC[$module_id]:-}"
    fi
    if [[ -z "$installer" ]] || ! declare -F "$installer" >/dev/null; then
        log_warn "$module_id was not set up: its installer is not loaded"
        return 1
    fi
    acfs_try_module_step "$module_id" "$description" "$installer"
}

# These authored paths intentionally support installations outside the
# generated Ubuntu layout. Run binary probes as the target user; do not add
# user-controlled directories to the privileged runner's PATH.
# Return 2 when the manifest's normal verification commands should be used.
acfs_verify_authored_module() {
    local module_id="$1"
    local executable=""
    case "$module_id" in
        db.postgres18)
            if acfs_use_generated_category "db"; then
                acfs_verify_module_commands "$module_id" || return 1
            fi
            acfs_postgres_ready
            ;;
        tools.lazygit|tools.lazydocker)
            executable="$(binary_path "${module_id#*.}" 2>/dev/null)" || return 1
            [[ -n "$executable" ]] || return 1
            acfs_run_verification_command target_user "$executable" --version >/dev/null 2>&1
            ;;
        lang.go)
            executable="$(binary_path go 2>/dev/null)" || executable="/usr/local/go/bin/go"
            acfs_run_verification_command target_user "$executable" version >/dev/null 2>&1
            ;;
        lang.nvm)
            executable="$(_target_latest_nvm_node_bin 2>/dev/null)" || return 1
            acfs_run_verification_command target_user "$executable/node" --version >/dev/null 2>&1
            ;;
        network.tailscale)
            executable="$(binary_path tailscale 2>/dev/null)" || return 1
            acfs_run_verification_command target_user "$executable" version >/dev/null 2>&1 || return 1
            if command_exists systemctl && [[ -d /run/systemd/system ]]; then
                acfs_run_verification_shell root \
                    'systemctl is-enabled --quiet tailscaled && systemctl is-active --quiet tailscaled'
            fi
            ;;
        *) return 2 ;;
    esac
}

# Hook used by state.sh for both resume decisions and phase completion.
# Resume also retries selected optional components; an optional failure may
# finish a run, but must not be skipped forever by a completed phase record.
acfs_verify_phase() {
    local phase_id="$1"
    local verification_mode="${2:-complete}"
    local phase_number="" module="" ready=true completing=false
    [[ "$verification_mode" != complete ]] || completing=true
    if ! type -t acfs_verify_phase_modules &>/dev/null; then
        log_error "Module verification is unavailable; cannot validate $phase_id"
        return 1
    fi
    case "$phase_id" in
        base_deps) phase_number=1 ;;
        user_setup) phase_number=2 ;;
        filesystem) phase_number=3 ;;
        shell_setup) phase_number=4 ;;
        cli_tools) phase_number=5 ;;
        languages) phase_number=6 ;;
        agents) phase_number=7 ;;
        cloud_db) phase_number=8 ;;
        stack) phase_number=9 ;;
        finalize) phase_number=10 ;;
        *) return 1 ;;
    esac
    # With --strict, a missing optional component fails its phase as well.
    [[ "${STRICT_MODE:-false}" != true ]] || verification_mode=resume
    ACFS_UNREADY_MODULES=()
    acfs_verify_phase_modules "$phase_number" "$verification_mode" || ready=false

    if [[ "$phase_id" == "cloud_db" && "$verification_mode" == "resume" ]]; then
        if ! acfs_use_generated_category "db" && [[ "${SKIP_POSTGRES:-false}" != "true" ]] \
            && acfs_legacy_module_selected "db.postgres18"; then
            acfs_postgres_ready || ACFS_UNREADY_MODULES+=("db.postgres18")
        fi
        if ! acfs_use_generated_category "tools" && [[ "${SKIP_VAULT:-false}" != "true" ]] \
            && acfs_legacy_module_selected "tools.vault"; then
            acfs_verify_module "tools.vault" || ACFS_UNREADY_MODULES+=("tools.vault")
        fi
    fi
    [[ "$ready" != true || ${#ACFS_UNREADY_MODULES[@]} -gt 0 ]] || return 0

    # Before a phase runs, an unready module only means that it has work to do.
    # Afterwards it's a failure, which the summary has to name.
    if [[ "$completing" == true ]]; then
        for module in "${ACFS_UNREADY_MODULES[@]}"; do
            [[ "${ACFS_MODULE_FAILURES[*]}" == *"$module ("* ]] \
                || ACFS_MODULE_FAILURES+=("$module (missing or not working)")
        done
    fi
    return 1
}

# Ordinary installs go on after a failed phase and list every failure at the
# end. With --strict the first one ends the run; resuming starts there again.
acfs_stop_if_strict() {
    local started="$1"
    [[ "${STRICT_MODE:-false}" == true ]] || return 0
    log_error "Stopping after the first failed phase (--strict)"
    ACFS_SKILLS_AND_SUMMARY_DONE=1
    print_summary "$(( $(date +%s) - started ))"
    exit 1
}

# Recheck selected essentials after all phases, before the target-user smoke test.
acfs_verify_installation() {
    local phase_id=""
    local failed=false
    for phase_id in base_deps user_setup filesystem shell_setup cli_tools languages agents cloud_db stack finalize; do
        if ! acfs_verify_phase "$phase_id" complete; then
            log_error "Installed-state verification failed for $phase_id"
            ACFS_PHASE_FAILURES+=("$phase_id (installed-state verification failed)")
            if type -t state_phase_fail &>/dev/null; then
                state_phase_fail "$phase_id" "Installed-state verification" \
                    "Required components are missing or nonfunctional" || true
            fi
            failed=true
        fi
    done
    [[ "$failed" == "false" ]]
}

# Failure path for a module in the legacy (non-generated) stack phase whose
# call site is written as non-fatal (`try_step ... || <this>`). The verdict
# follows the manifest, not the call site:
#   - an OPTIONAL module reaches the "Optional modules skipped" summary block
#     exactly like its generated counterpart instead of being one WARN line in
#     a long log (#389); the run stays successful;
#   - a REQUIRED module (`optional: false`: br, bv, cass, cm, caam, dcg, ru,
#     ubs, ms) is recorded in ACFS_MODULE_FAILURES, so the summary names it
#     as a failure and the run exits non-zero, which is the verdict the
#     generated dispatch reaches for the same module. Listing it under
#     "Optional modules skipped" would print success over a required module.
# The categorized reason (checksum, network, ...) is whatever the
# verified-installer path left in ACFS_LAST_MODULE_FAILURE_REASON.
#   acfs_optional_module_install_failed "<tool key>" "<display name>"
acfs_optional_module_install_failed() {
    local tool="${1:-}"
    local display="${2:-$tool}"
    local module_id=""
    local reason=""

    if [[ -z "$tool" ]]; then
        log_warn "$display installation may have failed"
        return 0
    fi
    module_id="$(acfs_module_id_for_verified_installer_tool "$tool" "stack")"
    if acfs_legacy_module_is_required "$module_id"; then
        reason="${ACFS_LAST_MODULE_FAILURE_REASON:-verified installer failed}"
        ACFS_LAST_MODULE_FAILURE_REASON=""
        log_error "$display installation failed ($module_id is a required module: $reason)"
        ACFS_MODULE_FAILURES+=("$module_id ($reason)")
        return 0
    fi
    log_warn "$display installation may have failed"
    if type -t state_step_optional &>/dev/null; then
        state_step_optional "${CURRENT_PHASE:-stack}" "${CURRENT_STEP:-}" || true
    fi
    record_skipped_tool "$module_id" "verified installer failed"
    return 0
}

# Where bun puts `bun install -g` binaries for the target user, as bun itself
# resolves it in the run_as_target environment (BUN_INSTALL_BIN, then
# BUN_INSTALL/bin, then XDG_CACHE_HOME/.bun/bin, then ~/.cache/.bun/bin).
# Prints nothing and fails when bun cannot answer (no global install yet).
acfs_bun_global_bin_dir_as_target() {
    local bun_bin="${1:-}"
    local dir=""

    [[ -n "$bun_bin" && -x "$bun_bin" ]] || return 1
    # Never let a failing bun trip errexit when a caller runs this directly.
    dir="$(run_as_target "$bun_bin" pm -g bin 2>/dev/null | tail -n 1 || true)"
    [[ "$dir" == /* ]] || return 1
    printf '%s\n' "$dir"
}

# After a `bun install -g <package>` that did not produce $TARGET_HOME/.bun/bin/<binary>:
# ask bun where it actually puts global binaries and, when that is not the
# ACFS bin dir, say so with the one-line fix. Silent when bun agrees on the
# directory (then the install genuinely failed) or cannot answer (#388).
# Returns 0 when a mismatch was reported, 1 otherwise.
#   acfs_note_bun_global_bin_mismatch "<binary>" "<package spec>" "<bun path>"
acfs_note_bun_global_bin_mismatch() {
    local binary="${1:-}"
    local package="${2:-$binary}"
    local bun_bin="${3:-$TARGET_HOME/.bun/bin/bun}"
    local expected_dir="$TARGET_HOME/.bun/bin"
    local actual_dir=""

    actual_dir="$(acfs_bun_global_bin_dir_as_target "$bun_bin" 2>/dev/null || true)"
    [[ -n "$actual_dir" && "$actual_dir" != "$expected_dir" ]] || return 1
    log_warn "$binary: bun's global bin dir resolved to $actual_dir, not $expected_dir (BUN_INSTALL is not $TARGET_HOME/.bun in that environment)"
    if [[ -x "$actual_dir/$binary" ]]; then
        log_detail "$binary is stranded at $actual_dir/$binary, which is not on the PATH ACFS configures"
    fi
    log_detail "Fix: BUN_INSTALL=\"\$HOME/.bun\" bun install -g --trust $package   (acfs doctor reports this as bun.global_bin_dir)"
    return 0
}

# A `bun install -g <package>` reported success but <binary> is not in
# $TARGET_HOME/.bun/bin: one warning that names the real location when bun
# put it elsewhere, instead of N identical "binary not found" lines (#388).
#   acfs_warn_bun_global_binary_missing "<binary>" "<package spec>" "<bun path>"
acfs_warn_bun_global_binary_missing() {
    local binary="${1:-}"
    local package="${2:-$binary}"
    local bun_bin="${3:-$TARGET_HOME/.bun/bin/bun}"

    if ! acfs_note_bun_global_bin_mismatch "$binary" "$package" "$bun_bin"; then
        log_warn "$binary: install finished but binary not found in $TARGET_HOME/.bun/bin"
    fi
    return 0
}

run_as_target() {
    local clean_environment=false
    local require_sha256sum=false
    if [[ "${1:-}" == "--acfs-clean-environment" ]]; then
        clean_environment=true
        shift
        if [[ "${1:-}" == "--acfs-require-sha256sum" ]]; then
            require_sha256sum=true
            shift
        fi
    fi
    if [[ $# -eq 0 ]]; then
        log_error "run_as_target requires a command"
        return 1
    fi

    local user="$TARGET_USER"
    local explicit_user_home="${TARGET_HOME:-}"
    local explicit_user_home_for_repair=""
    local user_home=""
    local passwd_entry=""
    local passwd_home=""
    local primary_bin_dir=""
    local acfs_home_for_target=""
    local env_bin=""
    local bash_bin=""
    local sh_bin=""
    local sudo_bin=""
    local runuser_bin=""
    local su_bin=""
    local -a command_argv=()

    # Authored target commands need the accepted policy even when sudo or
    # runuser clears the parent environment. Upstream installers remain
    # isolated from these ACFS runtime controls.
    if [[ "$clean_environment" != true ]]; then
        case "${MODE:-}" in
            ""|safe|vibe) ;;
            *)
                log_error "Invalid installation mode for target-user command"
                return 1
                ;;
        esac
        if [[ -n "${ACFS_STATE_FILE:-}" && ( "$ACFS_STATE_FILE" != /* || "$ACFS_STATE_FILE" == / ) ]]; then
            log_error "ACFS_STATE_FILE must be an absolute file path for target-user commands"
            return 1
        fi
    fi

    if [[ -z "$user" ]] || [[ ! "$user" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
        log_error "Invalid TARGET_USER '${user:-<empty>}' (expected: lowercase user name like 'ubuntu')"
        return 1
    fi
    env_bin="$(acfs_early_system_binary_path env 2>/dev/null || true)"
    if [[ -z "$env_bin" ]]; then
        log_error "Unable to locate env for target-user command"
        return 1
    fi
    bash_bin="$(acfs_early_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$bash_bin" ]]; then
        log_error "Unable to locate bash for target-user command"
        return 1
    fi
    sh_bin="$(acfs_early_system_binary_path sh 2>/dev/null || true)"
    if [[ -z "$sh_bin" ]]; then
        log_error "Unable to locate sh for target-user command"
        return 1
    fi

    if [[ "$user" == "root" ]]; then
        user_home="/root"
    else
        passwd_entry="$(acfs_early_getent_passwd_entry "$user" 2>/dev/null || true)"
        if [[ -n "$passwd_entry" ]]; then
            IFS=: read -r _ _ _ _ _ passwd_home _ <<< "$passwd_entry"
            if [[ -n "$passwd_home" ]] && [[ "$passwd_home" == /* ]] && [[ "$passwd_home" != "/" ]]; then
                user_home="${passwd_home%/}"
            fi
        fi
    fi

    if [[ "$explicit_user_home" == /* ]] && [[ "$explicit_user_home" != "/" ]]; then
        explicit_user_home_for_repair="${explicit_user_home%/}"
        [[ "$explicit_user_home_for_repair" != "/" ]] || explicit_user_home_for_repair=""
    fi

    if [[ -z "$user_home" ]]; then
        user_home="$(acfs_home_for_user "$user" "$explicit_user_home_for_repair" || true)"
    fi
    if [[ -z "$user_home" && -n "$explicit_user_home_for_repair" ]]; then
        user_home="$explicit_user_home_for_repair"
    fi
    if [[ -z "$user_home" ]] || [[ "$user_home" == "/" ]] || [[ "$user_home" != /* ]]; then
        log_error "Invalid TARGET_HOME for '$user': ${user_home:-<empty>} (must be an absolute path and cannot be '/')"
        return 1
    fi

    if [[ "$clean_environment" == "true" ]] \
        && ! _acfs_validate_clean_runner_command "$user_home" "$@"; then
        return 1
    fi

    primary_bin_dir="${ACFS_BIN_DIR:-$user_home/.local/bin}"
    if [[ -n "$explicit_user_home_for_repair" ]] && [[ "$explicit_user_home_for_repair" != "$user_home" ]]; then
        case "$primary_bin_dir" in
            "$explicit_user_home_for_repair"|"$explicit_user_home_for_repair"/*)
                primary_bin_dir="$user_home/.local/bin"
                ;;
        esac
    fi
    acfs_home_for_target="${ACFS_HOME:-}"
    if [[ -n "$explicit_user_home_for_repair" ]] && [[ "$explicit_user_home_for_repair" != "$user_home" ]]; then
        case "$acfs_home_for_target" in
            "$explicit_user_home_for_repair"|"$explicit_user_home_for_repair"/*)
                acfs_home_for_target="$user_home/.acfs"
                ;;
        esac
    fi

    local target_path_prefix="$primary_bin_dir:$user_home/.local/bin:$user_home/.acfs/bin:$user_home/.cargo/bin:$user_home/.bun/bin:$user_home/.atuin/bin:$user_home/go/bin"
    # Target-user commands must see the standard system prefixes explicitly.
    # install.sh sanitizes its own PATH to the OS-owned directories, so
    # inheriting $PATH alone would hide /usr/local/bin from every verify step
    # even though `sudo make install` / `install -m755 ... /usr/local/bin`
    # is where many upstream installers put their binaries (#386).
    local system_path_prefix="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
    local current_path="${PATH:-}"
    local command_path="$target_path_prefix:$system_path_prefix${current_path:+:$current_path}"
    if [[ "$clean_environment" == "true" ]]; then
        # Verified upstream installers get a fixed PATH with no caller or
        # user-writable entries. It deliberately matches sudo's secure_path:
        # /usr/local/{s,}bin are the FHS-standard root-owned prefixes that
        # source builds (CMake, `make install`) and prebuilt-binary installers
        # target, so an installer's own `command -v <tool>` post-install
        # check must be able to find what it just installed (#386).
        command_path="$system_path_prefix"
    fi

    # Environment variables to set for target user commands
    # UV_NO_CONFIG prevents uv from looking for config in /root when running via sudo
    # HOME is set explicitly to ensure consistent home directory.
    # PATH must include the target user's tool bins because we intentionally
    # avoid login shells and therefore cannot rely on profile files.
    # XDG_RUNTIME_DIR / DBUS_SESSION_BUS_ADDRESS let user services work even when
    # install.sh is running as root and switching to TARGET_USER non-interactively.
    # BUN_INSTALL pins bun's global bin dir to the ~/.bun/bin that ACFS puts on
    # PATH (the same value acfs.zshrc exports). Without it bun resolves
    # $XDG_CACHE_HOME/.bun/bin (or ~/.cache/.bun/bin) on desktops that export
    # XDG_CACHE_HOME, and every `bun install -g` (codex, wrangler, vercel, ...)
    # lands on a directory nothing looks at (#388).
    local -a env_args=("UV_NO_CONFIG=1" "HOME=$user_home" "PATH=$command_path" "BUN_INSTALL=$user_home/.bun" "TARGET_USER=$user" "TARGET_HOME=$user_home")
    if [[ "$clean_environment" == "true" ]]; then
        # TERM must survive sanitization: verified installers that touch
        # terminfo (e.g. SRPS's unguarded `tput` color helpers) die with
        # "TERM environment variable not set." under a bare `env -i`.
        # Pass the caller's TERM through when set, defaulting to `dumb`
        # so color-capable installers degrade instead of aborting (#370).
        env_args=(-i "${env_args[@]}" "USER=$user" "LOGNAME=$user" "LANG=C.UTF-8" "TERM=${TERM:-dumb}")
    fi
    local target_uid=""
    local target_runtime_dir=""
    local id_bin=""
    local current_user=""
    id_bin="$(acfs_early_system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]] && target_uid="$($id_bin -u "$user" 2>/dev/null)"; then
        target_runtime_dir="/run/user/$target_uid"
        if [[ -d "$target_runtime_dir" && ! -L "$target_runtime_dir" ]]; then
            env_args+=("XDG_RUNTIME_DIR=$target_runtime_dir")
            if [[ -S "$target_runtime_dir/bus" && ! -L "$target_runtime_dir/bus" ]]; then
                env_args+=("DBUS_SESSION_BUS_ADDRESS=unix:path=$target_runtime_dir/bus")
            fi
        fi
    fi

    # Verified upstream code receives no ambient ACFS path/source overrides.
    if [[ "$clean_environment" != "true" ]]; then
        [[ -n "${MODE:-}" ]] && env_args+=("MODE=$MODE")
        [[ -n "${ACFS_STATE_FILE:-}" ]] && env_args+=("ACFS_STATE_FILE=$ACFS_STATE_FILE")
        if [[ -n "$acfs_home_for_target" ]]; then env_args+=("ACFS_HOME=$acfs_home_for_target"); fi
        if [[ -n "${ACFS_BIN_DIR:-}" ]]; then env_args+=("ACFS_BIN_DIR=$primary_bin_dir"); fi
        if [[ -n "${ACFS_BOOTSTRAP_DIR:-}" ]]; then env_args+=("ACFS_BOOTSTRAP_DIR=$ACFS_BOOTSTRAP_DIR"); fi
        if [[ -n "${ACFS_LIB_DIR:-}" ]]; then env_args+=("ACFS_LIB_DIR=$ACFS_LIB_DIR"); fi
        if [[ -n "${ACFS_GENERATED_DIR:-}" ]]; then env_args+=("ACFS_GENERATED_DIR=$ACFS_GENERATED_DIR"); fi
        if [[ -n "${ACFS_ASSETS_DIR:-}" ]]; then env_args+=("ACFS_ASSETS_DIR=$ACFS_ASSETS_DIR"); fi
        if [[ -n "${ACFS_CHECKSUMS_YAML:-}" ]]; then env_args+=("ACFS_CHECKSUMS_YAML=$ACFS_CHECKSUMS_YAML"); fi
        if [[ -n "${ACFS_MANIFEST_YAML:-}" ]]; then env_args+=("ACFS_MANIFEST_YAML=$ACFS_MANIFEST_YAML"); fi
        if [[ -n "${CHECKSUMS_FILE:-}" ]]; then env_args+=("CHECKSUMS_FILE=$CHECKSUMS_FILE"); fi
        if [[ -n "${SCRIPT_DIR:-}" ]]; then env_args+=("SCRIPT_DIR=$SCRIPT_DIR"); fi
        if [[ -n "${ACFS_RAW:-}" ]]; then env_args+=("ACFS_RAW=$ACFS_RAW"); fi
        if [[ -n "${ACFS_VERSION:-}" ]]; then env_args+=("ACFS_VERSION=$ACFS_VERSION"); fi
        if [[ -n "${ACFS_REF:-}" ]]; then env_args+=("ACFS_REF=$ACFS_REF"); fi
    fi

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

    # uv skips archive verification when sha256sum is unavailable. Probe in
    # the same sanitized target context that will execute the installer,
    # after validating its original argv. /dev/null preserves installer stdin.
    if [[ "$require_sha256sum" == "true" ]]; then
        # shellcheck disable=SC2016  # Expanded only by the clean target shell.
        command_argv=("$sh_bin" -c '
            if ! command -v sha256sum >/dev/null 2>&1 ||
                ! checksum_output="$(sha256sum -b /dev/null </dev/null 2>/dev/null)" ||
                [ "${checksum_output%%[[:space:]]*}" != "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" ]; then
                printf "%s\n" "uv: a working sha256sum is required for archive verification; repair or install coreutils before retrying." >&2
                exit 1
            fi
            unset checksum_output
            exec "$@"
        ' acfs-uv-checksum-prerequisite "${command_argv[@]}")
    fi

    # Already the target user
    current_user="$(acfs_early_resolve_current_user 2>/dev/null || true)"
    if [[ "${current_user:-}" == "$user" ]]; then
        (
            if ! cd "$user_home"; then
                log_error "Unable to enter target home for '$user': $user_home"
                exit 1
            fi
            "$env_bin" "${env_args[@]}" "${command_argv[@]}"
        )
        return $?
    fi

    # IMPORTANT: Do NOT use sudo -i as it sources profile files (.profile, .bashrc)
    # which may be corrupted by third-party installers (e.g., uv adds lines that
    # reference non-existent files). Instead:
    # - Use runuser as root, otherwise noninteractive sudo, without profiles
    # - Set HOME explicitly in the environment
    # - Use sh -c to cd to home directory before executing
    #
    # The sh -c wrapper: 'cd "$HOME" && exec "$@"' _ "$@"
    # - First $@ expands inside sh -c to become positional params
    # - _ is $0 (script name placeholder)
    # - exec "$@" replaces sh with the target command, preserving stdin
    runuser_bin="$(acfs_early_system_binary_path runuser 2>/dev/null || true)"
    sudo_bin="$(acfs_early_system_binary_path sudo 2>/dev/null || true)"
    if [[ $EUID -eq 0 && -n "$runuser_bin" ]]; then
        # Root needs no sudo policy hop; util-linux runuser is deterministic.
        # shellcheck disable=SC2016  # $HOME/$@ expand inside sh -c
        "$runuser_bin" -u "$user" -- "$env_bin" "${env_args[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "${command_argv[@]}"
        return $?
    fi
    if [[ -n "$sudo_bin" ]]; then
        # shellcheck disable=SC2016  # $HOME/$@ expand inside sh -c
        "$sudo_bin" -n -u "$user" "$env_bin" "${env_args[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "${command_argv[@]}"
        return $?
    fi

    # Fallbacks (root-only typically)
    # Note: Avoid -l flag to prevent sourcing profiles
    if [[ -n "$runuser_bin" ]]; then
        # shellcheck disable=SC2016  # $HOME/$@ expand inside sh -c
        "$runuser_bin" -u "$user" -- "$env_bin" "${env_args[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "${command_argv[@]}"
        return $?
    fi

    if [[ "$clean_environment" == "true" ]]; then
        log_error "Refusing clean target-user execution through su; use sudo or runuser"
        return 1
    fi

    su_bin="$(acfs_early_system_binary_path su 2>/dev/null || true)"
    if [[ -z "$su_bin" ]]; then
        log_error "Unable to locate sudo, runuser, or su for target-user command"
        return 1
    fi

    # su without - to avoid sourcing login shell profiles
    local env_assignments=""
    local kv=""
    for kv in "${env_args[@]}"; do
        env_assignments+=" $(printf '%q' "$kv")"
    done
    env_assignments="${env_assignments# }"
    local user_home_q
    local env_bin_q
    user_home_q=$(printf '%q' "$user_home")
    env_bin_q=$(printf '%q' "$env_bin")
    "$su_bin" "$user" -c "cd $user_home_q || exit 1; $env_bin_q $env_assignments $(printf '%q ' "${command_argv[@]}")"
}

run_as_target_runner() (
    if [[ $# -eq 0 ]]; then
        log_error "run_as_target_runner requires a runner"
        return 1
    fi

    local _acfs_exported_names=""
    local _acfs_exported_name=""
    local _acfs_function_names=""
    local _acfs_function_name=""

    # env -i sanitizes the verified installer's final environment, but it is
    # too late to protect the trusted helper processes used to prepare that
    # launch. Remove every export attribute in this subshell before the first
    # external command can observe loader/startup controls such as LD_* or
    # DYLD_*. Values remain available to run_as_target as ordinary shell data.
    _acfs_exported_names="$(builtin compgen -e || builtin true)"
    if [[ -n "$_acfs_exported_names" ]]; then
        while builtin read -r _acfs_exported_name; do
            if ! builtin export -n "${_acfs_exported_name?}" 2>/dev/null; then
                builtin printf 'ERROR: unable to isolate exported environment entry: %s\n' \
                    "$_acfs_exported_name" >&2
                return 1
            fi
        done <<< "$_acfs_exported_names"
    fi

    # Imported/exported functions use BASH_FUNC_* environment entries and are
    # not enumerated by compgen -e. Remove their export attributes separately;
    # the function definitions remain callable in this subshell.
    _acfs_function_names="$(builtin compgen -A function || builtin true)"
    if [[ -n "$_acfs_function_names" ]]; then
        while builtin read -r _acfs_function_name; do
            if ! builtin export -n -f "${_acfs_function_name?}" 2>/dev/null; then
                builtin printf 'ERROR: unable to isolate exported shell function: %s\n' \
                    "$_acfs_function_name" >&2
                return 1
            fi
        done <<< "$_acfs_function_names"
    fi

    run_as_target --acfs-clean-environment "$@"
)

# ============================================================
# Upstream installer verification (checksums.yaml)
# ============================================================

declare -A ACFS_UPSTREAM_URLS=()
declare -A ACFS_UPSTREAM_SHA256=()
ACFS_UPSTREAM_LOADED=false

acfs_fetch_url_content() {
    local url="$1"

    if [[ "$url" != https://* ]]; then
        log_error "Security error: upstream URL is not HTTPS: $url"
        return 1
    fi

    local sentinel="__ACFS_EOF_SENTINEL__"
    local max_attempts="${#ACFS_CURL_RETRY_DELAYS[@]}"
    local retries=$((max_attempts - 1))

    local attempt delay
    for ((attempt=0; attempt<max_attempts; attempt++)); do
        delay="${ACFS_CURL_RETRY_DELAYS[$attempt]}"
        if (( attempt > 0 )); then
            log_info "Retry ${attempt}/${retries} for fetching upstream URL (waiting ${delay}s)..."
            sleep "$delay"
        fi

        local content status=0
        # IMPORTANT: keep this `curl` call set -e-safe so transient failures
        # don't abort the installer before our retry loop can run.
        content="$(
            acfs_curl "$url" 2>/dev/null || exit $?
            printf '%s' "$sentinel"
        )" || status=$?

        if (( status == 0 )) && [[ "$content" == *"$sentinel" ]]; then
            (( attempt > 0 )) && log_info "Succeeded on retry ${attempt} for fetching upstream URL"
            printf '%s' "${content%"$sentinel"}"
            return 0
        fi

        if ! acfs_is_retryable_curl_exit_code "$status"; then
            log_error "Failed to fetch upstream URL: $url"
            return 1
        fi
    done

    log_error "Failed to fetch upstream URL after ${max_attempts} attempts: $url"
    return 1
}

# Fetch checksums.yaml directly via GitHub API (bypasses CDN caching entirely).
# This is used as a fallback when cached checksums don't match upstream.
# Uses ACFS_CHECKSUMS_REF to avoid stale checksums when ACFS_REF is pinned.
# Uses the raw content header to get the file directly without base64 encoding.
acfs_fetch_fresh_checksums_via_api() {
    local api_url="https://api.github.com/repos/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/contents/checksums.yaml?ref=${ACFS_CHECKSUMS_REF}"

    # Use application/vnd.github.raw to get raw file content directly (no base64)
    local content sentinel="__ACFS_EOF_SENTINEL__"
    content="$(
        acfs_curl \
            -H "Accept: application/vnd.github.raw" \
            -H "X-GitHub-Api-Version: 2022-11-28" \
            "$api_url" 2>/dev/null || exit $?
        printf '%s' "$sentinel"
    )" || {
        log_detail "GitHub API request failed for checksums.yaml"
        return 1
    }
    content="${content%"$sentinel"}"

    if [[ -z "$content" ]]; then
        log_detail "Empty content from GitHub API"
        return 1
    fi

    # Verify it looks like valid checksums.yaml (should start with a comment or "installers:")
    if [[ ! "$content" =~ ^[[:space:]]*(#|installers:) ]]; then
        log_detail "GitHub API returned unexpected content format"
        return 1
    fi

    printf '%s' "$content"
}

# Parse checksums.yaml content into associative arrays.
# Takes YAML content as argument, populates ACFS_UPSTREAM_URLS and ACFS_UPSTREAM_SHA256.
acfs_parse_checksums_content() {
    local content="$1"
    local in_installers=false
    local installers_indent=0
    local current_tool=""
    local tool_indent=""
    local -A parsed_urls=()
    local -A parsed_sha256=()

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
                current_tool=""
                tool_indent=""
            fi
            continue
        fi

        if (( indent_len <= installers_indent )); then
            in_installers=false
            current_tool=""
            tool_indent=""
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

        # Robust parsing: handle quoted or unquoted values, strip comments
        if [[ "$line" =~ ^[[:space:]]*url:[[:space:]]*(.*)$ ]]; then
            local val="${BASH_REMATCH[1]}"
            val="${val%%#*}"                    # Strip comments
            val="${val%"${val##*[![:space:]]}"}" # Trim trailing space
            val="${val#"${val%%[![:space:]]*}"}" # Trim leading space
            val="${val%\"}" val="${val#\"}"      # Strip double quotes
            val="${val%\'}" val="${val#\'}"      # Strip single quotes

            if [[ "$val" =~ ^https://[^[:space:]]+$ ]]; then
                parsed_urls["$current_tool"]="$val"
            fi
            continue
        fi

        if [[ "$line" =~ ^[[:space:]]*sha256:[[:space:]]*(.*)$ ]]; then
            local val="${BASH_REMATCH[1]}"
            val="${val%%#*}"
            val="${val%"${val##*[![:space:]]}"}"
            val="${val#"${val%%[![:space:]]*}"}"
            val="${val%\"}" val="${val#\"}"
            val="${val%\'}" val="${val#\'}"

            if [[ "$val" =~ ^[0-9A-Fa-f]{64}$ ]]; then
                parsed_sha256["$current_tool"]="${val,,}"
            fi
            continue
        fi
    done <<< "$content"

    if [[ ${#parsed_sha256[@]} -eq 0 ]]; then
        return 1
    fi

    # Commit parsed data only after the new content has at least one usable
    # checksum, so a malformed refresh cannot erase a previously loaded table.
    ACFS_UPSTREAM_URLS=()
    ACFS_UPSTREAM_SHA256=()
    local tool
    for tool in "${!parsed_sha256[@]}"; do
        ACFS_UPSTREAM_SHA256["$tool"]="${parsed_sha256[$tool]}"
        if [[ -n "${parsed_urls[$tool]:-}" ]]; then
            ACFS_UPSTREAM_URLS["$tool"]="${parsed_urls[$tool]}"
        fi
    done

    return 0
}

acfs_required_upstream_tools() {
    printf '%s\n' \
        antigravity atuin bun bv caam cass claude cm dcg gemini_patch mcp_agent_mail ntm ohmyzsh ru rust slb ubs uv zoxide
}

acfs_validate_upstream_checksums() {
    local missing_required_tools=false
    local tool

    while IFS= read -r tool; do
        if [[ -z "${ACFS_UPSTREAM_URLS[$tool]:-}" ]] || [[ -z "${ACFS_UPSTREAM_SHA256[$tool]:-}" ]]; then
            log_error "checksums.yaml missing entry for '$tool'"
            missing_required_tools=true
        fi
    done < <(acfs_required_upstream_tools)

    [[ "$missing_required_tools" != "true" ]]
}

acfs_load_upstream_checksums() {
    if [[ "$ACFS_UPSTREAM_LOADED" == "true" ]]; then
        return 0
    fi

    local content=""
    local checksums_file=""
    local checksums_source="unknown"
    local prefer_local_checksums=true
    local installer_cache_requested=false

    if [[ -n "${ACFS_VERIFIED_INSTALLER_CACHE:-}" ]]; then
        installer_cache_requested=true
    fi

    # If checksums ref differs from the install ref, avoid using bootstrapped/local
    # checksums which may be stale for fast-moving upstream installers.
    # An explicit installer cache is a stricter capability boundary: its
    # checked-in checksums are validated against manifest.json by security.sh,
    # and loading alternate metadata from the network would violate the
    # caller's no-live-fallback request.
    if [[ "$installer_cache_requested" != "true" ]] \
        && [[ -n "${ACFS_CHECKSUMS_REF:-}" && -n "${ACFS_REF_INPUT:-}" && "$ACFS_CHECKSUMS_REF" != "$ACFS_REF_INPUT" ]]; then
        prefer_local_checksums=false
        log_detail "Using checksums from ref '${ACFS_CHECKSUMS_REF}' (install ref: '${ACFS_REF_INPUT}')"
    fi

    if [[ "$prefer_local_checksums" == "true" && -n "${ACFS_CHECKSUMS_YAML:-}" ]] && [[ -r "$ACFS_CHECKSUMS_YAML" ]]; then
        checksums_file="$ACFS_CHECKSUMS_YAML"
        checksums_source="bootstrap"
    elif [[ "$prefer_local_checksums" == "true" && -n "${SCRIPT_DIR:-}" ]] && [[ -r "$SCRIPT_DIR/checksums.yaml" ]]; then
        checksums_file="$SCRIPT_DIR/checksums.yaml"
        checksums_source="local"
    elif [[ "$prefer_local_checksums" == "true" && -n "${ACFS_BOOTSTRAP_DIR:-}" ]] && [[ -r "$ACFS_BOOTSTRAP_DIR/checksums.yaml" ]]; then
        checksums_file="$ACFS_BOOTSTRAP_DIR/checksums.yaml"
        checksums_source="bootstrap"
    fi

    if [[ -n "$checksums_file" ]]; then
        if ! content="$(<"$checksums_file")"; then
            log_error "Failed to read checksums.yaml from selected source: $checksums_file"
            return 1
        fi
    else
        if [[ "$installer_cache_requested" == "true" ]]; then
            log_error "Verified installer cache requires readable source-tree checksums.yaml; refusing live metadata fetch"
            return 1
        fi
        # Fetch via GitHub API (bypasses CDN caching entirely)
        content="$(acfs_fetch_fresh_checksums_via_api)" || {
            # Fallback to raw.githubusercontent.com. Cache-busted only for a
            # mutable ref, where a stale answer would verify against the wrong
            # checksums; an immutable SHA is fresh by construction and stays
            # cacheable so this fallback does not itself trip the limiter.
            local eff_cref
            acfs_resolve_ref_sha "$ACFS_CHECKSUMS_REF" >/dev/null
            eff_cref="${ACFS_RESOLVED_REF_SHA:-$ACFS_CHECKSUMS_REF}"
            content="$(acfs_fetch_url_content "https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${eff_cref}/checksums.yaml$(acfs_cache_buster_suffix "$eff_cref")")" || {
                log_error "Failed to fetch checksums.yaml from any source"
                return 1
            }
            checksums_source="raw-cdn"
        }
        # If we didn't fall back to raw-cdn, the API succeeded
        [[ "$checksums_source" == "unknown" ]] && checksums_source="github-api"
    fi

    if ! acfs_parse_checksums_content "$content"; then
        log_error "checksums.yaml contains no valid installer checksums"
        return 1
    fi

    if ! acfs_validate_upstream_checksums; then
        return 1
    fi

    ACFS_UPSTREAM_LOADED=true
    return 0
}

acfs_run_verified_upstream_script_as_target_with_env() {
    if [[ $# -lt 2 ]]; then
        log_error "acfs_run_verified_upstream_script_as_target_with_env requires a tool and runner"
        return 1
    fi

    local tool="$1"
    local runner="$2"
    local runner_env_assignment="${3:-}"
    if [[ $# -ge 3 ]]; then
        shift 3
    else
        set --
    fi

    # Cleared per attempt so a stale reason from an earlier tool can never be
    # attributed to this one in the optional-skip summary (#389). The
    # security.sh staging path sets the categorized reason (network,
    # checksum, ...) on its own failure branches.
    ACFS_LAST_MODULE_FAILURE_REASON=""
    acfs_load_upstream_checksums || {
        local load_status=$?
        : "${ACFS_LAST_MODULE_FAILURE_REASON:=environment setup}"
        return "$load_status"
    }

    local url="${ACFS_UPSTREAM_URLS[$tool]:-}"
    local expected_sha256="${ACFS_UPSTREAM_SHA256[$tool]:-}"
    if [[ -z "$url" ]] || [[ -z "$expected_sha256" ]]; then
        log_error "No checksum recorded for upstream installer: $tool"
        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
        return 1
    fi
    if [[ -n "$runner_env_assignment" ]] && [[ ! "$runner_env_assignment" =~ ^[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]+$ ]]; then
        log_error "Invalid inline env assignment for upstream installer '$tool': $runner_env_assignment"
        ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
        return 1
    fi

    local staged_installer=""

    # Upstream installers stage downloads in TMPDIR and some enforce multi-GB
    # free-space floors. On systems where /tmp is a small tmpfs (common on
    # Arch/Omarchy laptops), stage on real disk instead.
    local tmpdir_assignment=""
    local tmp_avail_kb=""
    local df_bin=""
    local awk_bin=""
    local acfs_tmpdir_parent=""
    local acfs_tmpdir=""
    df_bin="$(acfs_early_system_binary_path df 2>/dev/null || true)"
    awk_bin="$(acfs_early_system_binary_path awk 2>/dev/null || true)"
    if [[ -z "$df_bin" || -z "$awk_bin" ]]; then
        log_error "Trusted df/awk are required for installer TMPDIR capacity checks"
        ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
        return 1
    fi
    if ! tmp_avail_kb="$("$df_bin" -Pk /tmp 2>/dev/null | "$awk_bin" 'NR==2{print $4}')" \
        || [[ ! "$tmp_avail_kb" =~ ^[0-9]+$ ]]; then
        log_error "Unable to determine available space for installer TMPDIR"
        ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
        return 1
    fi
    if [[ -n "$tmp_avail_kb" ]] && (( tmp_avail_kb < 2097152 )); then
        acfs_tmpdir_parent="$TARGET_HOME/.cache/acfs/installer-tmp"
        # The shared helper validates the entire ancestry and creates private
        # directories as the target user, independently of the process umask.
        # Refuse unsafe components before downloading the upstream installer.
        if ! acfs_tmpdir="$(acfs_prepare_installer_tmpdir "$TARGET_HOME" acfs run_as_target)" \
            || [[ "$acfs_tmpdir" != "$acfs_tmpdir_parent/acfs."* ]] \
            || [[ ! -d "$acfs_tmpdir" ]] \
            || [[ -L "$acfs_tmpdir" ]]; then
            log_error "Failed to create a confined target-user installer TMPDIR"
            ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
            return 1
        fi
        tmpdir_assignment="TMPDIR=$acfs_tmpdir"
        log_detail "Low space on /tmp ($(( tmp_avail_kb / 1024 ))MB); staging upstream installers in $acfs_tmpdir"
    fi

    # Keep the established `runner -s -- args...` contract: the verified file
    # is the runner's stdin, so argument numbering and installers that read
    # their own script stream behave exactly as they did on the live-fetch
    # path. Capture status so the staging file is removed on both outcomes.
    local run_status=0
    local -a runner_options=()
    if [[ "$tool" == "uv" ]]; then
        runner_options+=(--acfs-require-sha256sum)
    fi
    if acfs_stage_verified_installer staged_installer "$url" "$expected_sha256" "$tool"; then
        if [[ -n "$runner_env_assignment" && -n "$tmpdir_assignment" ]]; then
            run_as_target_runner "${runner_options[@]}" env "$runner_env_assignment" "$tmpdir_assignment" \
                "$runner" -s -- "$@" < "$staged_installer" || run_status=$?
        elif [[ -n "$tmpdir_assignment" ]]; then
            run_as_target_runner "${runner_options[@]}" env "$tmpdir_assignment" \
                "$runner" -s -- "$@" < "$staged_installer" || run_status=$?
        elif [[ -n "$runner_env_assignment" ]]; then
            run_as_target_runner "${runner_options[@]}" env "$runner_env_assignment" \
                "$runner" -s -- "$@" < "$staged_installer" || run_status=$?
        else
            run_as_target_runner "${runner_options[@]}" "$runner" -s -- "$@" < "$staged_installer" || run_status=$?
        fi
    else
        run_status=$?
    fi

    [[ -z "$staged_installer" ]] || _acfs_remove_temp_files "$staged_installer"
    # Remove this run's low-space TMPDIR whatever the installer did. Only the
    # exact mktemp result qualifies; it is re-checked and removed as the target
    # user, and a cleanup problem only warns, so run_status is never masked.
    if [[ -n "$acfs_tmpdir" ]]; then
        local acfs_tmpdir_suffix="${acfs_tmpdir#"$acfs_tmpdir_parent/acfs."}"
        local acfs_rm_bin=""
        if [[ "$acfs_tmpdir" != "$acfs_tmpdir_parent/acfs."* || -z "$acfs_tmpdir_suffix" \
            || "$acfs_tmpdir_suffix" == *[!A-Za-z0-9]* || -L "$acfs_tmpdir" ]] \
            || _acfs_install_asset_has_symlink_component_under_prefix \
                "$TARGET_HOME" "$acfs_tmpdir_parent"; then
            log_warn "Leaving installer TMPDIR that no longer matches its template: $acfs_tmpdir"
        elif ! acfs_rm_bin="$(acfs_early_system_binary_path rm 2>/dev/null)" || [[ -z "$acfs_rm_bin" ]]; then
            log_warn "Trusted rm not found; leaving installer TMPDIR: $acfs_tmpdir"
        elif ! run_as_target "$acfs_rm_bin" -rf --one-file-system -- "$acfs_tmpdir" 2>/dev/null; then
            log_warn "Failed to remove installer TMPDIR: $acfs_tmpdir"
        fi
    fi
    if [[ "$run_status" -ne 0 ]]; then
        : "${ACFS_LAST_MODULE_FAILURE_REASON:=installer execution}"
    fi
    return "$run_status"
}

acfs_run_verified_upstream_script_as_target() {
    if [[ $# -lt 2 ]]; then
        log_error "acfs_run_verified_upstream_script_as_target requires a tool and runner"
        return 1
    fi

    local tool="$1"
    local runner="$2"
    if [[ $# -ge 2 ]]; then
        shift 2
    else
        set --
    fi
    acfs_run_verified_upstream_script_as_target_with_env "$tool" "$runner" "" "$@"
}

ensure_root() {
    if [[ $EUID -ne 0 ]]; then
        local sudo_bin=""
        sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
        if [[ -n "$sudo_bin" ]]; then
            SUDO="$sudo_bin"
        elif [[ "$DRY_RUN" == "true" ]]; then
            # Dry-run should be able to print actions even on systems without sudo.
            SUDO="sudo"
            log_warn "sudo not found (dry-run mode). No commands will be executed."
        else
            log_fatal "This script requires root privileges. Please run as root or install sudo."
        fi
    else
        SUDO=""
    fi
}

# Much of the installation runs as the target account and reads files from this
# checkout. In /root it can't, and modules that work would count as broken.
acfs_require_readable_checkout() {
    local account="${TARGET_USER:-ubuntu}" runuser_bin=""
    [[ -n "${SCRIPT_DIR:-}" && $EUID -eq 0 ]] || return 0
    runuser_bin="$(acfs_early_system_binary_path runuser 2>/dev/null)" || return 0
    # The account may not exist yet, and gets no more rights than this one.
    id -u "$account" &>/dev/null || account=nobody
    # shellcheck disable=SC2016
    if ! "$runuser_bin" -u "$account" -- /bin/bash -c '[[ -r "$1" ]]' _ "$SCRIPT_DIR/scripts/lib/user.sh" 2>/dev/null; then
        log_error "The account ${TARGET_USER:-ubuntu} can't read this copy of ACFS in $SCRIPT_DIR, and much of the installation runs as that account."
        log_error "Copy it to a folder that everyone can read, and start it there with the same options:"
        log_error "  cp -rT $(printf '%q' "$SCRIPT_DIR") /opt/acfs && bash /opt/acfs/install.sh"
        return 1
    fi
}

# Two apt defaults stop the tools' own installers, which call apt-get without
# our options:
# - On Ubuntu 22.04+, needrestart hooks into apt via /usr/lib/needrestart/apt-pinvoke
#   and can wait for interactive input even with NEEDRESTART_SUSPEND=1, because
#   sudo drops the environment variable.
# - apt-get gives up at once while another process holds the package lock, such as
#   Ubuntu's daily unattended upgrade. That can take several minutes.
prepare_apt_for_installers() {
    local apt_hook="/usr/lib/needrestart/apt-pinvoke"
    local nr_conf_dir="/etc/needrestart/conf.d"
    local lock_conf="/etc/apt/apt.conf.d/50-acfs-lock-timeout"
    local chmod_bin=""
    local mkdir_bin=""
    local tee_bin=""
    local -a sudo_cmd=()

    # needrestart is an apt hook; nothing to neutralise on pacman systems, and
    # creating /etc/needrestart on an Arch box would just be litter.
    if [[ "${ACFS_DISTRO_FAMILY:-ubuntu}" != "ubuntu" ]]; then
        return 0
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        if [[ -f "$apt_hook" ]]; then
            log_detail "dry-run: would disable needrestart apt hook at $apt_hook"
        fi
        [[ -e "$lock_conf" ]] || log_detail "dry-run: would let apt wait up to 10 minutes for the package lock ($lock_conf)"
        return 0
    fi

    chmod_bin="$(acfs_early_system_binary_path chmod 2>/dev/null || true)"
    mkdir_bin="$(acfs_early_system_binary_path mkdir 2>/dev/null || true)"
    tee_bin="$(acfs_early_system_binary_path tee 2>/dev/null || true)"
    if [[ -z "$chmod_bin" || -z "$mkdir_bin" || -z "$tee_bin" ]]; then
        log_warn "Skipping apt preparation: required coreutils unavailable"
        return 0
    fi
    if [[ $EUID -ne 0 ]]; then
        local sudo_bin=""
        sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
        [[ -n "$sudo_bin" ]] || return 0
        sudo_cmd=("$sudo_bin")
    fi

    # Method 1: Disable the apt hook executable (prevents it from running)
    if [[ -f "$apt_hook" && -x "$apt_hook" ]]; then
        log_detail "Disabling needrestart apt hook to prevent installation hangs"
        "${sudo_cmd[@]}" "$chmod_bin" -x "$apt_hook" 2>/dev/null || true
    fi

    # Method 2: Configure needrestart to auto-restart services without prompting
    if [[ -d "$nr_conf_dir" ]] || "${sudo_cmd[@]}" "$mkdir_bin" -p "$nr_conf_dir" 2>/dev/null; then
        echo '$nrconf{restart} = '\''a'\'';' | "${sudo_cmd[@]}" "$tee_bin" "$nr_conf_dir/50-acfs-noninteractive.conf" >/dev/null 2>&1 || true
    fi

    # An existing file stays: the value may have been changed on purpose.
    if [[ ! -e "$lock_conf" && -d "${lock_conf%/*}" ]]; then
        printf '%s\n' '// Written by ACFS: wait for the package lock (seconds) instead of failing at once.' \
            'DPkg::Lock::Timeout "600";' \
            | "${sudo_cmd[@]}" "$tee_bin" "$lock_conf" >/dev/null 2>&1 || true
    fi
}

acfs_chown_tree() {
    local owner_group="$1"
    local path="$2"

    if [[ -z "$owner_group" ]]; then
        log_error "acfs_chown_tree: owner/group is required"
        return 1
    fi
    if [[ -z "$path" ]]; then
        log_error "acfs_chown_tree: path is required"
        return 1
    fi
    if [[ "$path" == "/" ]]; then
        log_error "acfs_chown_tree: refusing to chown '/'"
        return 1
    fi

    # SECURITY: Prevent recursive chown from dereferencing symlinks under the tree.
    # For top-level symlinks (e.g., symlinked /data), resolve to the real path so
    # ownership is applied to the intended directory.
    local resolved="$path"
    if [[ -L "$path" ]]; then
        if ! command_exists readlink; then
            log_error "acfs_chown_tree: readlink is required to resolve symlink: $path"
            return 1
        fi
        resolved="$(readlink -f "$path" 2>/dev/null || true)"
        if [[ -z "$resolved" ]] || [[ "$resolved" == "/" ]]; then
            log_error "acfs_chown_tree: refusing to chown unresolved/unsafe symlink: $path"
            return 1
        fi
    fi

    # Guardrail: prevent catastrophic recursive chown if a caller misconfigures
    # TARGET_HOME (or other paths) to a system directory.
    #
    # If you *really* need to chown one of these paths, you can override with:
    #   ACFS_ALLOW_UNSAFE_CHOWN=1
    if [[ "${ACFS_ALLOW_UNSAFE_CHOWN:-0}" != "1" ]]; then
        local unsafe_prefix=""
        for unsafe_prefix in /etc /usr /bin /sbin /lib /lib64 /boot /proc /sys /dev /run /var /opt; do
            if [[ "$resolved" == "$unsafe_prefix" || "$resolved" == "$unsafe_prefix/"* ]]; then
                log_error "acfs_chown_tree: refusing to chown unsafe system path: $resolved"
                log_error "If you intended this (rare), re-run with ACFS_ALLOW_UNSAFE_CHOWN=1"
                return 1
            fi
        done
    fi

    # GNU coreutils: -h = do not dereference symlinks; -R = recursive.
    # Transient files (SSH control sockets, etc.) may vanish during the
    # recursive walk of a live home directory.  Only fail on non-transient errors.
    local _chown_err=""
    _chown_err=$($SUDO chown -hR "$owner_group" "$resolved" 2>&1) || {
        local _real_err
        _real_err=$(printf '%s\n' "$_chown_err" | grep -v "No such file or directory" || true)
        if [[ -n "$_real_err" ]]; then
            log_error "acfs_chown_tree: chown failed for $resolved"
            return 1
        fi
        log_detail "acfs_chown_tree: transient file warnings during chown (safe to ignore)"
    }
}

# Fix ownership of the target user's home directory.
#
# The recursive walk exists for cloud images that pre-create /home/ubuntu as
# root:root. On an Arch/Omarchy workstation the home directory is a real,
# long-lived personal home: it can be hundreds of GB, contain bind/NFS mounts,
# and deliberately hold files owned by other users (rootless container storage
# with subuid maps, shared group dirs). Walking it with `chown -R` is slow and
# can corrupt those setups, so on Arch-family hosts we only fix the top-level
# directory when it is already owned by the target user and fall back to the
# recursive repair solely when the home itself is mis-owned.
acfs_chown_target_home() {
    local owner_group="$1"
    local home="$2"

    if [[ "${ACFS_DISTRO_FAMILY:-ubuntu}" == "arch" ]]; then
        local current_owner=""
        current_owner="$(stat -c %U "$home" 2>/dev/null || true)"
        if [[ "$current_owner" == "${owner_group%%:*}" ]]; then
            log_detail "Home directory already owned by ${owner_group%%:*}; skipping recursive chown on Arch-family host"
            return 0
        fi
    fi

    acfs_chown_tree "$owner_group" "$home"
}

confirm_or_exit() {
    if [[ "$DRY_RUN" == "true" ]] || [[ "$YES_MODE" == "true" ]]; then
        return 0
    fi

    if [[ "$HAS_GUM" == "true" ]] && [[ -r /dev/tty ]]; then
        local confirm_status=0
        gum confirm "Proceed with ACFS install? (mode=$MODE)" < /dev/tty > /dev/tty || confirm_status=$?
        if (( confirm_status != 0 )); then
            if (( confirm_status == 1 )); then
                acfs_record_continue_outcome declined || exit 1
            fi
            exit "$confirm_status"
        fi
        return 0
    fi

    local reply=""
    if [[ -t 0 ]]; then
        read -r -p "Proceed with ACFS install? (mode=$MODE) [y/N] " reply || exit 1
    elif [[ -r /dev/tty ]]; then
        read -r -p "Proceed with ACFS install? (mode=$MODE) [y/N] " reply < /dev/tty || exit 1
    else
        log_fatal "--yes is required when no TTY is available"
    fi
    case "$reply" in
        y|Y|yes|YES) return 0 ;;
        *)
            acfs_record_continue_outcome declined || exit 1
            exit 1
            ;;
    esac
}

# Resolve a user's home directory from NSS when possible.
acfs_home_for_user() {
    local user="${1:-}"
    local expected_home="${2:-}"
    local passwd_entry=""
    local current_user=""
    local current_home=""
    local passwd_home=""

    [[ -n "$user" ]] || return 1
    if [[ -n "$expected_home" ]] && [[ "$expected_home" == /* ]] && [[ "$expected_home" != "/" ]]; then
        expected_home="${expected_home%/}"
    else
        expected_home=""
    fi

    if [[ "$user" == "root" ]]; then
        echo /root
        return 0
    fi

    passwd_entry="$(acfs_early_getent_passwd_entry "$user" 2>/dev/null || true)"
    if [[ -n "$passwd_entry" ]]; then
        IFS=: read -r _ _ _ _ _ passwd_home _ <<< "$passwd_entry"
        if [[ -n "$passwd_home" ]] && [[ "$passwd_home" == /* ]] && [[ "$passwd_home" != "/" ]]; then
            echo "${passwd_home%/}"
            return 0
        fi
    fi

    current_user="$(acfs_early_resolve_current_user 2>/dev/null || true)"
    if [[ "$current_user" == "$user" ]] && [[ -n "${HOME:-}" ]] && [[ "${HOME}" == /* ]] && [[ "${HOME}" != "/" ]]; then
        current_home="${HOME%/}"
        if [[ -z "$expected_home" ]] || [[ "$current_home" == "$expected_home" ]]; then
            echo "$current_home"
            return 0
        fi
    fi

    return 1
}

acfs_default_home_for_new_user() {
    local user="${1:-}"

    [[ -n "$user" ]] || return 1
    [[ "$user" =~ ^[a-z_][a-z0-9._-]*$ ]] || return 1

    if [[ "$user" == "root" ]]; then
        printf '/root\n'
        return 0
    fi

    printf '/home/%s\n' "$user"
}

# Set up target-specific paths
# Must be called after ensure_root
init_target_paths() {
    validate_target_user

    # Resolve the target user's actual home directory through NSS/getent first.
    # Inherited TARGET_HOME is a hint only; if it cannot be validated against
    # passwd/root/current-HOME, fail closed instead of operating in a stale home.
    local explicit_target_home_raw="${TARGET_HOME:-}"
    local current_user=""
    local explicit_target_home=""
    local resolved_target_home=""
    if [[ "$explicit_target_home_raw" == /* ]] && [[ "$explicit_target_home_raw" != "/" ]]; then
        explicit_target_home="${explicit_target_home_raw%/}"
        [[ "$explicit_target_home" != "/" ]] || explicit_target_home=""
    fi
    resolved_target_home="$(acfs_home_for_user "$TARGET_USER" "$explicit_target_home" 2>/dev/null || true)"
    if [[ -n "$resolved_target_home" ]]; then
        TARGET_HOME="$resolved_target_home"
    elif [[ $EUID -eq 0 ]] && ! id "$TARGET_USER" &>/dev/null; then
        if [[ -n "$explicit_target_home" ]]; then
            TARGET_HOME="$explicit_target_home"
        else
            TARGET_HOME="$(acfs_default_home_for_new_user "$TARGET_USER" 2>/dev/null || true)"
        fi
    elif [[ -n "$explicit_target_home" ]]; then
        current_user="$(acfs_early_resolve_current_user 2>/dev/null || true)"
        if [[ -n "$current_user" && "$TARGET_USER" == "$current_user" ]]; then
            TARGET_HOME="$explicit_target_home"
        else
            TARGET_HOME=""
        fi
    else
        TARGET_HOME=""
    fi

    if [[ -z "$TARGET_HOME" ]]; then
        log_fatal "Unable to resolve TARGET_HOME for '$TARGET_USER'; export TARGET_HOME explicitly"
    fi

    if [[ -z "$TARGET_HOME" ]] || [[ "$TARGET_HOME" == "/" ]]; then
        log_fatal "Invalid TARGET_HOME: '${TARGET_HOME:-<empty>}'"
    fi
    if [[ "$TARGET_HOME" != /* ]]; then
        log_fatal "TARGET_HOME must be an absolute path (got: $TARGET_HOME)"
    fi

    # Configurable binary install directory (fixes #211).
    # Override via ACFS_BIN_DIR for shared/multi-user machines:
    #   ACFS_BIN_DIR=/usr/local/bin ./install.sh
    ACFS_BIN_DIR="${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}"
    if [[ -n "$explicit_target_home" ]] && [[ "$explicit_target_home" != "$TARGET_HOME" ]]; then
        case "$ACFS_BIN_DIR" in
            "$explicit_target_home"|"$explicit_target_home"/*)
                ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
                ;;
        esac
    fi
    if [[ -z "$ACFS_BIN_DIR" ]] || [[ "$ACFS_BIN_DIR" == "/" ]] || [[ "$ACFS_BIN_DIR" != /* ]]; then
        log_fatal "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${ACFS_BIN_DIR:-<empty>})"
    fi

    # ACFS directories for target user
    ACFS_HOME="${ACFS_HOME:-$TARGET_HOME/.acfs}"
    if [[ -n "$explicit_target_home" ]] && [[ "$explicit_target_home" != "$TARGET_HOME" ]]; then
        case "$ACFS_HOME" in
            "$explicit_target_home"|"$explicit_target_home"/*)
                ACFS_HOME="$TARGET_HOME/.acfs"
                ;;
        esac
    fi
    ACFS_STATE_FILE="${ACFS_STATE_FILE:-$ACFS_HOME/state.json}"
    if [[ -n "$explicit_target_home" ]] && [[ "$explicit_target_home" != "$TARGET_HOME" ]]; then
        case "$ACFS_STATE_FILE" in
            "$explicit_target_home"|"$explicit_target_home"/*)
                ACFS_STATE_FILE="$ACFS_HOME/state.json"
                ;;
        esac
    fi

    # Basic hardening: refuse to use a symlinked ACFS_HOME when running with
    # elevated privileges (prevents clobbering arbitrary paths via symlink tricks).
    if [[ -e "$ACFS_HOME" ]] && [[ -L "$ACFS_HOME" ]]; then
        log_fatal "Refusing to use ACFS_HOME because it is a symlink: $ACFS_HOME"
    fi

    log_detail "Target user: $TARGET_USER"
    log_detail "Target home: $TARGET_HOME"

    # Export for generated installers (run via subshells).
    export TARGET_USER TARGET_HOME ACFS_HOME ACFS_STATE_FILE ACFS_BIN_DIR
}

acfs_primary_bin_dir_uses_root() {
    [[ -n "${ACFS_BIN_DIR:-}" ]] || return 1
    [[ -n "${TARGET_HOME:-}" ]] || return 1

    case "$ACFS_BIN_DIR" in
        "$TARGET_HOME"|"$TARGET_HOME"/*)
            return 1
            ;;
        *)
            return 0
            ;;
    esac
}

_acfs_primary_bin_tool_path() {
    local name="${1:-}"
    local tool_path=""

    tool_path="$(acfs_early_system_binary_path "$name" 2>/dev/null || true)"
    if [[ -z "$tool_path" ]]; then
        log_error "Unable to locate trusted $name for primary bin operation"
        return 1
    fi

    printf '%s\n' "$tool_path"
}

_acfs_run_root_bin_command() {
    local sudo_bin=""

    if [[ -z "${1:-}" || "${1:-}" != /* ]]; then
        log_error "Root primary bin command must be an absolute trusted path (got: ${1:-<empty>})"
        return 1
    fi

    if [[ $EUID -eq 0 ]]; then
        "$@"
        return $?
    fi

    sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        "$sudo_bin" -n "$@"
        return $?
    fi

    log_error "Primary bin dir requires root, but sudo is unavailable: ${ACFS_BIN_DIR:-<unset>}"
    return 1
}

acfs_ensure_primary_bin_dir() {
    local mkdir_bin=""
    mkdir_bin="$(_acfs_primary_bin_tool_path mkdir)" || return 1

    if acfs_primary_bin_dir_uses_root; then
        _acfs_run_root_bin_command "$mkdir_bin" -p "$ACFS_BIN_DIR"
        return $?
    fi

    run_as_target "$mkdir_bin" -p "$ACFS_BIN_DIR"
}

acfs_link_primary_bin_command() {
    local source_path="$1"
    local command_name="$2"
    local dest_path="$ACFS_BIN_DIR/$command_name"
    local ln_bin=""

    acfs_ensure_primary_bin_dir || return 1
    ln_bin="$(_acfs_primary_bin_tool_path ln)" || return 1

    if acfs_primary_bin_dir_uses_root; then
        _acfs_run_root_bin_command "$ln_bin" -sf "$source_path" "$dest_path"
        return $?
    fi

    run_as_target "$ln_bin" -sf "$source_path" "$dest_path"
}

acfs_link_global_bin_command() {
    local source_path="$1"
    local command_name="$2"
    local dest_path="/usr/local/bin/$command_name"
    local ln_bin=""

    if [[ -e "$dest_path" && ! -L "$dest_path" ]]; then
        log_error "Refusing to replace existing non-symlink global command: $dest_path"
        return 1
    fi

    ln_bin="$(_acfs_primary_bin_tool_path ln)" || return 1
    _acfs_run_root_bin_command "$ln_bin" -sf "$source_path" "$dest_path"
}

configure_acfs_nightly_timer() {
    local output=""
    local status=0

    output="$(run_as_target bash -c '
set -euo pipefail

target_user="${1:-}"
target_home="${2:-}"
acfs_home="${3:-}"
state_file="${4:-}"
bin_dir="${5:-}"

if ! command -v systemctl >/dev/null 2>&1; then
    printf "%s\n" "ACFS_NIGHTLY_SYSTEMD_UNAVAILABLE: systemctl not found"
    exit 0
fi

if ! systemctl --user show-environment >/dev/null 2>&1; then
    printf "%s\n" "ACFS_NIGHTLY_SYSTEMD_UNAVAILABLE: user systemd manager unavailable"
    exit 0
fi

# Bind the service to the accepted installation, not the environment retained
# by a user manager that may have started before this install or repair.
LC_ALL=C
if [[ ! "$target_user" =~ ^[a-z_][a-z0-9._-]*$ ]] \
    || [[ "${TARGET_USER:-}" != "$target_user" || "$HOME" != "$target_home" ]]; then
    printf "%s\n" "invalid target identity for the nightly service" >&2
    exit 1
fi
for name in target_home acfs_home state_file bin_dir; do
    value="${!name}"
    if [[ "$value" != /* || -z "${value//\//}" || "$value" =~ [[:cntrl:]] ]]; then
        printf "invalid %s for the nightly service\n" "$name" >&2
        exit 1
    fi
done

service_src="$acfs_home/scripts/templates/acfs-nightly-update.service"
timer_src="$acfs_home/scripts/templates/acfs-nightly-update.timer"
wrapper="$acfs_home/scripts/nightly-update.sh"
for required_path in "$service_src" "$timer_src" "$wrapper"; do
    if [[ ! -f "$required_path" || ! -r "$required_path" ]]; then
        printf "missing required nightly asset: %s\n" "$required_path" >&2
        exit 1
    fi
done
if [[ -L "$state_file" || ! -f "$state_file" || ! -r "$state_file" ]]; then
    printf "cannot read accepted nightly checkpoint: %s\n" "$state_file" >&2
    exit 1
fi

# systemd.syntax quoting is not shell quoting: Environment expands percent
# specifiers, but only ExecStart also expands dollars. Pass the wrapper as a
# Bash argument so literal dollars are not part of the executable pathname.
    systemd_quote() {
        local value="$1"
        value="${value//\\/\\\\}"
        value="${value//\"/\\\"}"
        value="${value//%/%%}"
        if [[ "${2:-}" == exec ]]; then value="${value//\$/\$\$}"; fi
        printf "\"%s\"" "$value"
    }

unit_dir="$target_home/.config/systemd/user"
service_dest="$unit_dir/acfs-nightly-update.service"
timer_dest="$unit_dir/acfs-nightly-update.timer"
mkdir -p "$unit_dir"
for unit_path in "$service_dest" "$timer_dest"; do
    if [[ -L "$unit_path" || ( -e "$unit_path" && ! -f "$unit_path" ) ]]; then
        printf "refusing unsafe nightly unit path: %s\n" "$unit_path" >&2
        exit 1
    fi
done

# Prepare complete replacements before touching the installed units. Keep
# unrelated user drop-ins intact; they remain under the operators control.
umask 077
service_stage="$(mktemp "$unit_dir/.acfs-nightly-update.service.XXXXXX")"
timer_stage="$(mktemp "$unit_dir/.acfs-nightly-update.timer.XXXXXX")"
cp "$service_src" "$service_stage"
cp "$timer_src" "$timer_stage"
service_path="$bin_dir:$acfs_home/bin:$target_home/.local/bin:$target_home/.cargo/bin:$target_home/.bun/bin:$target_home/.atuin/bin:$target_home/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
{
    printf "\n[Service]\n# Accepted ACFS installation context.\n"
    for assignment in "HOME=$target_home" "TARGET_USER=$target_user" \
        "TARGET_HOME=$target_home" "ACFS_HOME=$acfs_home" \
        "ACFS_STATE_FILE=$state_file" "ACFS_BIN_DIR=$bin_dir" "PATH=$service_path"; do
        printf "Environment=%s\n" "$(systemd_quote "$assignment")"
    done
    printf "ExecStart=\nExecStart=/bin/bash -- %s\n" "$(systemd_quote "$wrapper" exec)"
} >> "$service_stage"
chmod 644 "$service_stage" "$timer_stage"
chmod 755 "$wrapper"
mv -f -- "$service_stage" "$service_dest"
mv -f -- "$timer_stage" "$timer_dest"
systemctl --user daemon-reload
systemctl --user enable --now acfs-nightly-update.timer
systemctl --user is-enabled acfs-nightly-update.timer >/dev/null
' -- "${TARGET_USER:-}" "${TARGET_HOME:-}" "${ACFS_HOME:-}" \
        "${ACFS_STATE_FILE:-}" "${ACFS_BIN_DIR:-}" 2>&1)" || status=$?

    if [[ "$status" -ne 0 ]]; then
        log_error "Failed to enable ACFS nightly update timer"
        if [[ -n "$output" ]]; then
            log_detail "$output"
        fi
        return "$status"
    fi

    if [[ "$output" == *"ACFS_NIGHTLY_SYSTEMD_UNAVAILABLE"* ]]; then
        log_warn "Skipping ACFS nightly update timer because user systemd is unavailable"
        if [[ -n "$output" ]]; then
            log_detail "$output"
        fi
        return 0
    fi

    log_detail "ACFS nightly update timer enabled"
}

# finalize deploys the nightly runtime files unconditionally (acfs-update and
# doctor use them), but enabling the timer is what the acfs.nightly module
# does. The timer pulls and applies upstream changes unattended, so a --skip or
# --only that deselects the module must hold here as well, not only in the
# generated module dispatch (#476).
acfs_finalize_nightly_timer() {
    local reason="not selected"
    local reasons_decl=""

    if acfs_legacy_module_selected "acfs.nightly"; then
        try_step "Configuring ACFS nightly update timer" configure_acfs_nightly_timer || return 1
        return 0
    fi

    reasons_decl="$(declare -p ACFS_PLAN_EXCLUDE_REASON 2>/dev/null || true)"
    if [[ "$reasons_decl" == declare\ -A* ]]; then
        reason="${ACFS_PLAN_EXCLUDE_REASON["acfs.nightly"]:-not selected}"
    fi
    log_detail "Skipping ACFS nightly update timer (acfs.nightly: $reason)"

    # Persist an explicit opt-out so doctor reports the absent timer as the
    # user's choice. A module that is merely outside an --only selection was
    # not opted out of, so its state is left alone.
    case "$reason" in
        "explicitly skipped"|"skipped tag "*|"skipped category "*)
            if type -t state_tool_skip >/dev/null 2>&1; then
                state_tool_skip "acfs.nightly" || true
            fi
            ;;
    esac
    return 0
}

acfs_install_executable_into_primary_bin() {
    local src_path="$1"
    local command_name="$2"
    local dest_path="$ACFS_BIN_DIR/$command_name"
    local install_bin=""

    acfs_ensure_primary_bin_dir || return 1
    install_bin="$(_acfs_primary_bin_tool_path install)" || return 1

    if acfs_primary_bin_dir_uses_root; then
        _acfs_run_root_bin_command "$install_bin" -m 0755 "$src_path" "$dest_path"
        return $?
    fi

    run_as_target "$install_bin" -m 0755 "$src_path" "$dest_path"
}

validate_target_user() {
    if [[ -z "${TARGET_USER:-}" ]]; then
        log_fatal "TARGET_USER is empty"
    fi

    # Hard-stop on unsafe usernames (prevents injection into sudoers/paths).
    if [[ ! "$TARGET_USER" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
        log_fatal "Invalid TARGET_USER '$TARGET_USER' (expected: lowercase user name like 'ubuntu')"
    fi
}

ensure_ubuntu() {
    # Historical name kept for compatibility; accepts Ubuntu 22.04+ and any
    # Arch-family distro (Arch, Omarchy). ACFS_DISTRO_FAMILY is set at the top
    # of this script from /etc/os-release.
    if [[ ! -f /etc/os-release ]]; then
        log_fatal "Cannot detect OS. ACFS supports Ubuntu 22.04+ or Arch Linux."
    fi

    if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        if [[ "$ACFS_IS_OMARCHY" == "true" ]]; then
            log_detail "OS: ${ACFS_DISTRO_PRETTY:-Omarchy} (Omarchy/Arch family)"
        else
            log_detail "OS: ${ACFS_DISTRO_PRETTY:-Arch} (Arch family)"
        fi
        return 0
    fi

    # shellcheck disable=SC1091
    source /etc/os-release

    if [[ "${ID:-}" != "ubuntu" ]]; then
        log_fatal "Unsupported OS: ${PRETTY_NAME:-${ID:-unknown}}. ACFS supports Ubuntu 22.04+ or Arch Linux."
    fi

    local version_id="${VERSION_ID:-}"
    if [[ -z "$version_id" ]]; then
        log_fatal "Cannot detect Ubuntu version (VERSION_ID missing)"
    fi

    local VERSION_MAJOR="${version_id%%.*}"
    if [[ "$VERSION_MAJOR" -lt 22 ]]; then
        log_fatal "Unsupported Ubuntu version: ${version_id}. ACFS supports Ubuntu 22.04+ only."
    fi

    if [[ "$VERSION_MAJOR" -lt 24 ]]; then
        log_warn "Ubuntu $version_id detected. Recommended: Ubuntu 24.04 or 26.04 LTS"
    fi

    log_detail "OS: Ubuntu $version_id"
}

# ============================================================
# Ubuntu Auto-Upgrade Phase (nb4)
# Runs as "Phase -1" before all other installation phases.
# Handles supported LTS hops (22.04 → 24.04 → 26.04) and 25.10 recovery.
# ============================================================
acfs_read_upgrade_checkpoint() {
    if [[ "$EUID" -eq 0 ]]; then
        acfs_read_upgrade_checkpoint_root "$@"
        return $?
    fi

    # Upgrade evidence is deliberately root-only. Read the fixed system path
    # with the same sudo authentication available to normal package installs,
    # rather than mistaking an inaccessible parent for an absent checkpoint.
    [[ "${1:-}" == /var/lib/acfs/state.json ]] || return 1
    local sudo_bin bash_bin
    sudo_bin=$(acfs_early_sudo_binary_path) || return 1
    bash_bin=$(acfs_early_system_binary_path bash) || return 1
    {
        printf 'set -euo pipefail\nPATH=/usr/sbin:/usr/bin:/sbin:/bin\nexport PATH\n'
        declare -f acfs_early_system_binary_path acfs_read_upgrade_checkpoint_root
        printf 'acfs_read_upgrade_checkpoint_root "$1" "$2"\n'
    } | "$sudo_bin" -u root "$bash_bin" --noprofile --norc -p -s -- /var/lib/acfs/state.json "${2:-}"
}

acfs_read_upgrade_checkpoint_root() {
    [[ "$EUID" -eq 0 ]] || return 1
    local checkpoint="${1:-}" target="${2:-}" parent jq_bin stat_bin metadata
    local links owner permissions size
    [[ "$checkpoint" == /* && "$checkpoint" != *'/../'* && "$checkpoint" != */.. ]] || return 1
    parent="$checkpoint"
    while [[ -n "$parent" && "$parent" != / ]]; do
        [[ ! -L "$parent" ]] || return 1
        parent="${parent%/*}"
    done
    if [[ ! -e "$checkpoint" ]]; then
        printf 'not_started\n'
        return 0
    fi
    # This is system upgrade state, not the target user's application state.
    # Refuse unsafe or malformed evidence instead of treating it as a new run.
    [[ -f "$checkpoint" && -r "$checkpoint" ]] || return 1
    stat_bin=$(acfs_early_system_binary_path stat) || return 1
    metadata=$("$stat_bin" -c '%h:%u:%a:%s' -- "$checkpoint") || return 1
    IFS=: read -r links owner permissions size <<< "$metadata"
    [[ "$links" == 1 && "$owner" == 0 && "$permissions" =~ ^[0-7]{3,4}$ \
        && "$size" =~ ^[0-9]+$ ]] || return 1
    (( (8#$permissions & 8#022) == 0 && size > 0 && size <= 1048576 )) || return 1
    jq_bin=$(acfs_early_system_binary_path jq) || return 1
    "$jq_bin" -er -s --arg target "$target" '
        if length != 1 then error("expected one state document") else .[0] end |
        if type != "object" then error("state object required") else . end |
        if (.schema_version != 1 and .schema_version != 2 and .schema_version != 3)
            then error("unsupported state schema") else . end |
        if .ubuntu_upgrade == null then "not_started" else
            .ubuntu_upgrade |
            if type != "object" then error("invalid upgrade state") else . end |
            if (.enabled | type) != "boolean" then error("invalid enabled flag") else . end |
            if (.current_stage | type) != "string" then error("invalid stage type") else . end |
            if (has("needs_reboot") and (.needs_reboot | type) != "boolean") or
               (has("resume_after_reboot") and (.resume_after_reboot | type) != "boolean")
                then error("invalid reboot flags") else . end |
            .current_stage as $stage |
            if (["not_started", "initializing", "upgrading", "awaiting_reboot", "resumed",
                 "step_complete", "pre_upgrade_reboot", "completed", "error"] | index($stage)) == null
                then error("unknown stage") else . end |
            if $stage != "not_started" and $stage != "completed" and .enabled != true
                then error("disabled active state") else . end |
            if $stage != "not_started" and $stage != "completed" and .target_version != $target
                then error("changed upgrade destination") else . end |
            if ($stage == "not_started" or $stage == "completed") and
                (.needs_reboot == true or .resume_after_reboot == true or .current_upgrade != null)
                then error("unfinished terminal state") else $stage end
        end
    ' "$checkpoint" 2>/dev/null
}

run_ubuntu_upgrade_phase() {
    # Skip if user requested
    if [[ "$SKIP_UBUNTU_UPGRADE" == "true" ]]; then
        log_detail "Skipping Ubuntu upgrade (--skip-ubuntu-upgrade)"
        return 0
    fi

    if [[ "${TARGET_UBUNTU_VERSION_EXPLICIT:-false}" != true ]]; then
        log_detail "Keeping the current Ubuntu release; use --target-ubuntu=26.04 to request an upgrade."
        return 0
    fi

    # Only upgrade actual Ubuntu systems
    if [[ ! -f /etc/os-release ]]; then
        log_detail "Not an Ubuntu system, skipping upgrade"
        return 0
    fi
    # shellcheck disable=SC1091
    if ! source /etc/os-release || [[ -z "${ID:-}" ]]; then
        log_error "Cannot identify the operating system for the requested upgrade."
        return 1
    fi
    if [[ "$ID" != "ubuntu" ]]; then
        log_detail "Not Ubuntu (detected: $ID), skipping upgrade"
        return 0
    fi

    # Validate the release before arithmetic, library loading, or package writes.
    # A cached/failed `apt list` is not evidence that an OS upgrade is unnecessary.
    # An explicit destination opts into this phase. Normal installs keep
    # supported LTS releases in place and never enter the upgrade machinery.
    case "$TARGET_UBUNTU_VERSION" in
        22.04|24.04|26.04) ;;
        *)
            log_error "Unsupported Ubuntu target; use 26.04 LTS (or supported 22.04/24.04 LTS)."
            return 1
            ;;
    esac
    local target_version_num="${TARGET_UBUNTU_VERSION/./}"
    # Pass the requested target BEFORE sourcing: the library validates and
    # derives its numeric counterpart at load time. Do not overwrite it later.
    export UBUNTU_TARGET_VERSION="$TARGET_UBUNTU_VERSION"
    export UBUNTU_TARGET_VERSION_NUM="$target_version_num"

    # Source upgrade library
    if ! _source_ubuntu_upgrade_lib; then
        log_error "Could not load ubuntu_upgrade.sh; refusing to bypass the requested OS upgrade."
        return 1
    fi

    # Get current version (as number for comparison, as string for display)
    local current_version_num current_version_str
    if ! current_version_str=$(ubuntu_get_version_string) \
        || ! current_version_num=$(ubuntu_get_version_number) \
        || ! ubuntu_validate_upgrade_versions "$current_version_num" "$target_version_num"; then
        log_error "No supported Ubuntu source-to-target upgrade policy could be established."
        return 1
    fi
    log_detail "Current Ubuntu version: $current_version_str"

    # Upgrade tracking state must survive reboots and cannot depend on the
    # target user's home existing yet (user normalization runs later).
    # Use a root-owned, persistent state file under the resume directory.
    local upgrade_state_file="${ACFS_RESUME_DIR:-/var/lib/acfs}/state.json"
    local had_state_file=false
    local previous_state_file="${ACFS_STATE_FILE:-}"
    if [[ "${ACFS_STATE_FILE+x}" == "x" ]]; then
        had_state_file=true
    fi
    # The resume generator needs the validated installation checkpoint while
    # state helpers below operate exclusively on the system upgrade record.
    local ACFS_UPGRADE_INSTALL_STATE_FILE="$previous_state_file"
    export ACFS_STATE_FILE="$upgrade_state_file"

    # Read existing evidence without the lenient "unreadable means not_started"
    # fallback used by informational state queries. Never repair it implicitly.
    local upgrade_stage
    if ! upgrade_stage=$(acfs_read_upgrade_checkpoint "$upgrade_state_file" "$TARGET_UBUNTU_VERSION"); then
        log_error "Cannot validate existing Ubuntu upgrade state; preserve it and inspect before retrying."
        restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
        return 1
    fi

    case "$upgrade_stage" in
        initializing|upgrading|awaiting_reboot|resumed|step_complete)
            log_error "Detected Ubuntu upgrade in progress (stage: $upgrade_stage)"
            log_error "Refusing to continue normal installation during an active upgrade."
            log_info "Monitoring:"
            log_info "  - /var/lib/acfs/check_status.sh"
            log_info "  - sudo journalctl -t acfs -o cat -f"
            log_info "  - tail -f /var/log/acfs/upgrade_resume.log"
            restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
            return 1
            ;;
        pre_upgrade_reboot)
            # Do not clear/rewrite this checkpoint until the lock is held and
            # the recorded target, prerequisites and state have been rechecked.
            local skip_upgrade_warning=true
            ;;
        error)
            log_error "Previous Ubuntu upgrade attempt failed (stage: error)"
            log_error "Check logs:"
            log_info "  journalctl -u acfs-upgrade-resume"
            log_info "  tail -100 /var/log/acfs/upgrade_resume.log"
            log_error "To reset and retry upgrade:"
            log_info "  sudo mv -- '${upgrade_state_file}' '${upgrade_state_file}.backup.\$(date +%Y%m%d_%H%M%S)'"
            log_error "Normal installation remains blocked while upgrade recovery is incomplete."
            log_info "  Preserve the checkpoint and resolve the failed upgrade before retrying."
            restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
            return 1
            ;;
    esac

    # Check if upgrade is needed (using numeric comparison)
    if ubuntu_version_gte "$current_version_num" "$target_version_num"; then
        if [[ "$upgrade_stage" == pre_upgrade_reboot ]]; then
            log_error "An unfinished pre-upgrade checkpoint conflicts with the current OS; inspect resume state."
            restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
            return 1
        fi
        log_detail "Ubuntu $current_version_str meets target ($TARGET_UBUNTU_VERSION)"
        restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
        return 0
    fi

    # The explicitly selected archive is process-bound and intentionally
    # cleaned after this run. A reboot continuation cannot silently replace it
    # with mutable main, so fail before starting any upgrade that can reboot.
    if [[ -n "${BOOTSTRAP_ARCHIVE_PATH:-}" ]] \
        || [[ "${ACFS_LOCAL_ARCHIVE_SOURCE:-false}" == "true" ]]; then
        log_error "Ubuntu upgrade requires reboot-safe source identity, but --bootstrap-archive is process-local"
        log_info "Re-run with --skip-ubuntu-upgrade, or use a remote --ref that resolves to an immutable commit."
        restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
        return 1
    fi

    # Ubuntu distribution upgrades require root (do-release-upgrade, systemd units,
    # /var/lib/acfs state). If the installer is being run as a sudo-capable user,
    # abort with clear guidance rather than failing mid-upgrade.
    if [[ $EUID -ne 0 ]]; then
        log_error "Ubuntu auto-upgrade requires running the installer as root"
        log_info "Re-run as root (e.g., run 'sudo -i' then run the install command again), or use --skip-ubuntu-upgrade."
        restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
        return 1
    fi

    # Refuse missing mandatory machinery before acquiring mutation authority.
    local required_function
    for required_function in ubuntu_preflight_checks ubuntu_start_upgrade_sequence \
        state_ensure_valid state_load state_init state_update \
        upgrade_acquire_lock upgrade_release_lock ubuntu_prepare_eol_repositories; do
        if ! declare -F "$required_function" >/dev/null; then
            log_error "Required Ubuntu upgrade function is unavailable: $required_function"
            restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
            return 1
        fi
    done

    # Calculate upgrade path (function takes target version NUMBER, determines current internally)
    # Returns newline-separated list of version strings to upgrade through
    local upgrade_path
    if ! upgrade_path=$(ubuntu_calculate_upgrade_path "$target_version_num") \
        || [[ -z "$upgrade_path" ]]; then
        log_error "No supported upgrade path found from $current_version_str to $TARGET_UBUNTU_VERSION; refusing normal installation."
        restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
        return 1
    fi

    log_step "-1/9" "Ubuntu Auto-Upgrade"
    # Format the validated path for display (e.g., "24.04 → 26.04").
    local upgrade_path_display
    upgrade_path_display=$(echo "$upgrade_path" | tr '\n' ' ' | sed 's/ $//; s/ / → /g')
    log_info "Upgrade path: $current_version_str → $upgrade_path_display"

    # Show warning and get confirmation (unless --yes mode or resuming from pre-reboot)
    if [[ "${skip_upgrade_warning:-}" != "true" ]]; then
        if type -t ubuntu_show_upgrade_warning &>/dev/null; then
            ubuntu_show_upgrade_warning
        fi

        if [[ "$YES_MODE" != "true" ]]; then
            log_warn "Ubuntu upgrade will take 30-60 minutes per version and require reboots."
            log_warn "Your SSH session will disconnect. Reconnect after each reboot."
            echo ""

            if [[ -t 0 ]]; then
                read -r -p "Proceed with Ubuntu upgrade? [y/N] " response
            elif [[ -r /dev/tty ]]; then
                echo -n "Proceed with Ubuntu upgrade? [y/N] " >&2
                read -r response < /dev/tty
            else
                log_fatal "--yes is required when no TTY is available"
            fi

            if [[ ! "$response" =~ ^[Yy] ]]; then
                log_info "Ubuntu upgrade skipped by user"
                log_info "Continuing with ACFS installation on Ubuntu $current_version_str"
                restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
                return 0
            fi
        fi
    fi

    local upgrade_lock_acquired=false
    if ! type -t upgrade_acquire_lock &>/dev/null; then
        log_error "Ubuntu upgrade lock is unavailable; refusing to continue upgrade."
        restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
        return 1
    fi
    if ! upgrade_acquire_lock; then
        restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
        return 1
    fi
    upgrade_lock_acquired=true

    # Another process may have advanced the checkpoint while we requested the
    # lock. Re-read under the lock, including its destination validation.
    local locked_stage
    if ! locked_stage=$(acfs_read_upgrade_checkpoint "$upgrade_state_file" "$TARGET_UBUNTU_VERSION") \
        || [[ "$locked_stage" != "$upgrade_stage" ]]; then
        log_error "Ubuntu upgrade state changed before lock acquisition; retry after inspecting the active run."
        release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
        restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
        return 1
    fi

    # The upgrade now runs before normal dependency bootstrap. Its state reader
    # needs jq and its network preflight needs curl even on a minimal VPS.
    # On an EOL source, recover official APT locations before acquisition.
    # Never run package commands before the root/source/lock checks above.
    local -a upgrade_bootstrap_packages=()
    local upgrade_bootstrap_tool
    for upgrade_bootstrap_tool in jq curl; do
        if ! acfs_early_system_binary_path "$upgrade_bootstrap_tool" &>/dev/null; then
            upgrade_bootstrap_packages+=("$upgrade_bootstrap_tool")
        fi
    done
    if [[ ${#upgrade_bootstrap_packages[@]} -gt 0 ]]; then
        local apt_get_bin bootstrap_verified=true
        ubuntu_wait_for_packages || true
        if ! ubuntu_prepare_eol_repositories \
            || ! apt_get_bin=$(acfs_early_system_binary_path apt-get) \
            || ! "$apt_get_bin" -o DPkg::Lock::Timeout=600 -o APT::Update::Error-Mode=any update -qq \
            || ! "$apt_get_bin" -o DPkg::Lock::Timeout=600 install -y "${upgrade_bootstrap_packages[@]}"; then
            bootstrap_verified=false
        fi
        for upgrade_bootstrap_tool in jq curl; do
            if ! acfs_early_system_binary_path "$upgrade_bootstrap_tool" &>/dev/null; then
                bootstrap_verified=false
            fi
        done
        if [[ "$bootstrap_verified" != true ]]; then
            log_error "Upgrade prerequisites could not be installed safely; refusing to start an untracked or uncheckable upgrade."
            release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
            restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
            return 1
        fi
    fi

    # Check if system requires reboot before upgrade (package updates pending)
    # This must be handled before preflight checks, otherwise do-release-upgrade fails
    if [[ -f /var/run/reboot-required ]]; then
        log_warn "System requires reboot before upgrade can proceed"
        if [[ -f /var/run/reboot-required.pkgs ]]; then
            log_detail "Packages requiring reboot: $(tr '\n' ' ' < /var/run/reboot-required.pkgs | sed 's/ $//')"
        fi

        if [[ "$YES_MODE" == "true" ]]; then
            log_info "Automatically rebooting to clear pending updates..."

            # This path already requires root. A failed persistent-directory
            # creation must not be hidden by conditional-call errexit rules.
            local mkdir_bin=""
            if ! mkdir_bin=$(acfs_early_system_binary_path mkdir) \
                || ! "$mkdir_bin" -p "${ACFS_RESUME_DIR:-/var/lib/acfs}"; then
                log_error "Cannot prepare persistent upgrade state; refusing automatic reboot."
                release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
                restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
                return 1
            fi
            if ! state_ensure_valid \
                || { ! state_load >/dev/null 2>&1 && ! state_init; }; then
                log_error "Cannot initialize valid upgrade state; refusing automatic reboot."
                release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
                restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
                return 1
            fi

            # Set stage so we know to continue after reboot
            if type -t state_update_with_args &>/dev/null; then
                if ! state_update_with_args '
                    .ubuntu_upgrade.enabled = true |
                    .ubuntu_upgrade.current_stage = "pre_upgrade_reboot" |
                    .ubuntu_upgrade.original_version = $current_version |
                    .ubuntu_upgrade.target_version = $target_version
                ' --arg current_version "$current_version_str" --arg target_version "$TARGET_UBUNTU_VERSION"; then
                    log_error "Failed to record upgrade stage; cannot safely auto-reboot."
                    log_info "Please reboot manually and re-run the installer."
                    release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
                    restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
                    return 1
                fi
            else
                log_error "State tracking is unavailable; cannot safely auto-reboot."
                log_info "Please reboot manually and re-run the installer."
                release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
                restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
                return 1
            fi

            # Set up resume infrastructure
            local acfs_source_dir=""
            if [[ -n "${SCRIPT_DIR:-}" ]] && [[ -d "$SCRIPT_DIR" ]]; then
                acfs_source_dir="$SCRIPT_DIR"
            elif [[ -n "${ACFS_BOOTSTRAP_DIR:-}" ]] && [[ -d "$ACFS_BOOTSTRAP_DIR" ]]; then
                acfs_source_dir="$ACFS_BOOTSTRAP_DIR"
            fi

            if [[ -z "$acfs_source_dir" ]] || ! type -t upgrade_setup_infrastructure &>/dev/null; then
                log_error "Resume infrastructure is unavailable. Cannot safely auto-reboot."
                log_info "Please reboot manually and re-run the installer."
                release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
                restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
                return 1
            fi
            if ! upgrade_setup_infrastructure "$acfs_source_dir" "$@"; then
                log_error "Failed to set up resume infrastructure. Cannot safely reboot."
                log_info "Please reboot manually and re-run the installer."
                release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
                restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
                return 1
            fi

            # Update MOTD before reboot
            # MOTD is best effort, not evidence that recovery or reboot worked.
            upgrade_update_motd "Rebooting for upgrade to ${UBUNTU_TARGET_VERSION:-Ubuntu}..." || true

            # Trigger reboot
            log_warn "Rebooting in 10 seconds..."
            echo ""
            log_info "After reconnecting via SSH, the upgrade continues automatically in the background."
            log_info "To monitor progress:"
            log_info "  sudo journalctl -t acfs -o cat -f"
            log_info "  tail -f /var/log/acfs/upgrade_resume.log"
            echo ""
            if ! sleep 10 \
                || ! shutdown -r now "ACFS: Rebooting to apply pending updates before Ubuntu upgrade"; then
                log_error "Automatic reboot was not scheduled. The recovery checkpoint was preserved; inspect it before rebooting manually."
                release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
                restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
                return 1
            fi
            exit 0
        else
            log_error "Manual action required: reboot the system first"
            log_info "Run: sudo reboot"
            log_info "Then re-run the ACFS installer"
            release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
            restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
            return 1
        fi
    fi

    # Run preflight checks
    if type -t ubuntu_preflight_checks &>/dev/null; then
        if ! ubuntu_preflight_checks; then
            log_error "Preflight checks failed. Cannot proceed with upgrade."
            log_info "Use --skip-ubuntu-upgrade to bypass (not recommended)"
            release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
            restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
            return 1
        fi
    fi

    # Ensure a state file exists so upgrade tracking can persist progress.
    # (The main install resume prompt/state init happens later, but upgrades
    # need state_update/state_upgrade_* to be able to write immediately.)
    if type -t state_ensure_valid &>/dev/null; then
        if ! state_ensure_valid; then
            log_error "State validation failed. Aborting Ubuntu upgrade."
            release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
            restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
            return 1
        fi
    fi
    if type -t state_load &>/dev/null && type -t state_init &>/dev/null; then
        if ! state_load >/dev/null 2>&1; then
            log_detail "Initializing state file for Ubuntu upgrade tracking..."
            if ! state_init; then
                log_error "Failed to initialize state file. Aborting Ubuntu upgrade."
                release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
                restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
                return 1
            fi
        fi
    fi

    # Preserve the prior reboot evidence until all preflight/state checks pass.
    if [[ "$upgrade_stage" == pre_upgrade_reboot ]]; then
        if ! state_update ".ubuntu_upgrade.current_stage = \"not_started\" | .ubuntu_upgrade.enabled = false"; then
            log_error "Failed to clear the pre-upgrade checkpoint under the upgrade lock."
            release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
            restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
            return 1
        fi
    fi

    # Start the upgrade sequence
    # This will trigger reboots and the resume service will continue
    log_info "Starting Ubuntu upgrade sequence..."

    if type -t ubuntu_start_upgrade_sequence &>/dev/null; then
        # Provide a source directory so we can copy upgrade-resume assets.
        # Local checkout: SCRIPT_DIR is set.
        # curl|bash: bootstrap_repo_archive prepared ACFS_BOOTSTRAP_DIR.
        local acfs_source_dir=""
        if [[ -n "${SCRIPT_DIR:-}" ]] && [[ -d "$SCRIPT_DIR" ]]; then
            acfs_source_dir="$SCRIPT_DIR"
        elif [[ -n "${ACFS_BOOTSTRAP_DIR:-}" ]] && [[ -d "$ACFS_BOOTSTRAP_DIR" ]]; then
            acfs_source_dir="$ACFS_BOOTSTRAP_DIR"
        else
            acfs_source_dir="."
        fi

        if ! ubuntu_start_upgrade_sequence "$acfs_source_dir" "$@"; then
            log_error "Ubuntu upgrade failed to start"
            release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
            restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
            return 1
        fi

        # If we get here, the script is about to exit for reboot
        # The resume service will take over after reboot
        log_info "Upgrade initiated. System will reboot shortly."
        log_info "Reconnect via SSH after reboot - upgrade will continue automatically."
        exit 0
    else
        log_error "ubuntu_start_upgrade_sequence not available; refusing normal installation."
        release_ubuntu_upgrade_lock_if_acquired "$upgrade_lock_acquired"
        restore_previous_acfs_state_file "$had_state_file" "$previous_state_file"
        return 1
    fi
}

release_ubuntu_upgrade_lock_if_acquired() {
    local upgrade_lock_acquired="${1:-false}"
    if [[ "$upgrade_lock_acquired" == "true" ]] && type -t upgrade_release_lock &>/dev/null; then
        upgrade_release_lock
    fi
}

restore_previous_acfs_state_file() {
    local had_state_file=${1:-false}
    local previous_state_file=${2-}

    if [[ "$had_state_file" == "true" ]]; then
        export ACFS_STATE_FILE="$previous_state_file"
    else
        unset ACFS_STATE_FILE
    fi
}

# ------------------------------------------------------------
# Arch-family (pacman) support
# ------------------------------------------------------------

# Install packages via pacman, mirroring the apt flow's try_step/sudo idioms.
acfs_arch_pkg_install() {
    if [[ $# -eq 0 ]]; then
        return 0
    fi

    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        log_detail "dry-run: would install (pacman): $*"
        return 0
    fi

    local pacman_bin=""
    pacman_bin="$(acfs_early_system_binary_path pacman 2>/dev/null || true)"
    if [[ -z "$pacman_bin" ]]; then
        log_error "pacman not found; cannot install: $*"
        return 1
    fi

    local -a sudo_cmd=()
    if [[ $EUID -ne 0 ]]; then
        local sudo_bin=""
        sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
        if [[ -z "$sudo_bin" ]]; then
            log_error "sudo not found; cannot install: $*"
            return 1
        fi
        sudo_cmd=("$sudo_bin")
    fi

    # Sync the package database once per run before the first install. A stale
    # sync DB makes pacman 404 on package downloads (very common on a laptop
    # that hasn't been updated in a few days), which would otherwise abort the
    # whole install at ensure_base_deps. `-Sy` alone invites partial upgrades
    # (Arch wiki: "never -Sy then -S"), so the first call is a full `-Syu`,
    # exactly what Omarchy's own installer does.
    if [[ "${ACFS_ARCH_DB_SYNCED:-false}" != "true" ]]; then
        if try_step_optional "Refreshing pacman database and upgrading system (pacman -Syu)" \
            "${sudo_cmd[@]}" "$pacman_bin" -Syu --noconfirm; then
            ACFS_ARCH_DB_SYNCED=true
        else
            # A failed full upgrade (e.g. a conflict needing manual resolution)
            # should not block installing the ACFS package set; fall back to a
            # refresh-only sync so the download URLs are at least current.
            # Never fall back to a bare `pacman -Sy`: refreshing the database
            # and then installing packages without upgrading is the classic
            # Arch partial-upgrade footgun (new packages link against libs the
            # system does not have yet). Continue against the existing
            # database instead; a stale mirror then surfaces as a clean
            # per-package 404 that the caller retries, rather than a broken
            # system.
            log_warn "pacman -Syu failed; continuing with the existing package database (run 'sudo pacman -Syu' manually, then re-run the installer, if package installs fail)"
            ACFS_ARCH_DB_SYNCED=true
        fi
    fi

    # This primitive is also used for optional packages and batch attempts
    # followed by individual recovery. Its caller decides whether failure is
    # fatal; recording it here would poison a successfully recovered phase.
    try_step_optional "Installing (pacman): $*" "${sudo_cmd[@]}" "$pacman_bin" -S --needed --noconfirm "$@" || return 1
}

# Install a package list one-by-one, reporting which packages failed, so one
# conflicting or unavailable package (e.g. openbsd-netcat vs gnu-netcat) does
# not take the whole required batch down with it.
acfs_arch_pkg_install_each() {
    local -a failed=()
    local pkg=""
    for pkg in "$@"; do
        acfs_arch_pkg_install "$pkg" >/dev/null 2>&1 || failed+=("$pkg")
    done
    if [[ ${#failed[@]} -gt 0 ]]; then
        log_warn "pacman could not install: ${failed[*]}"
        return 1
    fi
    return 0
}

# Echo the first available AUR helper (yay/paru), if any.
acfs_arch_aur_helper() {
    local helper=""
    for helper in yay paru; do
        if command_exists "$helper"; then
            printf '%s\n' "$helper"
            return 0
        fi
    done
    return 1
}


ensure_base_deps() {
    set_phase "base_deps" "Base Dependencies" 1
    log_step "0/9" "Checking base dependencies..."
    local apt_get_bin=""
    local -a sudo_cmd=()

    if acfs_use_generated_category "base"; then
        log_detail "Using generated installers for base (phase 1)"
        acfs_run_generated_category_phase "base" "1" || return 1
        return 0
    fi

    # This phase runs before run_phase's selection gate. Arch always uses this
    # authored path, as does an Ubuntu install with generated base disabled.
    # Respect saved/--no-deps scope here too: installing a missing Arch base
    # package may trigger a full system upgrade on the first pacman invocation.
    if ! acfs_legacy_module_selected "base.system"; then
        log_detail "Skipping base packages (base.system is not selected)"
        return 0
    fi

    # Arch-family: pacman equivalents of the Ubuntu base package set.
    if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        if [[ "$DRY_RUN" == "true" ]]; then
            log_detail "dry-run: would install (pacman): curl git ca-certificates unzip tar xz jq python base-devel sudo gnupg openssl pkgconf"
            return 0
        fi
        # On Arch the first pacman call triggers a full 'pacman -Syu' (main()
        # only calls this after the install is confirmed), so only touch pacman
        # here when a base dependency is actually missing; on Omarchy they are
        # all present already and the system upgrade then waits for the first
        # real package install.
        local -a arch_base_missing=()
        local arch_base_pkg=""
        local pacman_bin=""
        pacman_bin="$(acfs_early_system_binary_path pacman 2>/dev/null || true)"
        if [[ -z "$pacman_bin" ]]; then
            log_error "pacman not found; cannot inspect Arch base dependencies"
            return 1
        fi
        for arch_base_pkg in curl git ca-certificates unzip tar xz jq python base-devel sudo gnupg openssl pkgconf; do
            if ! "$pacman_bin" -Qq "$arch_base_pkg" &>/dev/null && ! "$pacman_bin" -Qg "$arch_base_pkg" &>/dev/null; then
                arch_base_missing+=("$arch_base_pkg")
            fi
        done
        if [[ ${#arch_base_missing[@]} -eq 0 ]]; then
            log_detail "Base dependencies already present (pacman)"
            return 0
        fi
        acfs_arch_pkg_install "${arch_base_missing[@]}" || return 1
        return 0
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        local sudo_prefix=""
        if [[ -n "${SUDO:-}" ]]; then
            sudo_prefix="$SUDO "
        fi

        log_detail "dry-run: would run: ${sudo_prefix}apt-get -o DPkg::Lock::Timeout=600 update -y"
        log_detail "dry-run: would install: curl git ca-certificates unzip tar xz-utils jq python3 build-essential sudo gnupg libssl-dev pkg-config"
        log_detail "dry-run: would install python3-tomli only if isolated system Python cannot parse TOML"
        return 0
    fi

    apt_get_bin="$(acfs_early_system_binary_path apt-get 2>/dev/null || true)"
    if [[ -z "$apt_get_bin" ]]; then
        log_error "apt-get not found; cannot install base dependencies"
        return 1
    fi
    if [[ $EUID -ne 0 ]]; then
        local sudo_bin=""
        sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
        if [[ -z "$sudo_bin" ]]; then
            log_error "sudo not found; cannot install base dependencies"
            return 1
        fi
        sudo_cmd=("$sudo_bin")
    fi

    log_detail "Updating apt package index"
    try_step "Updating apt package index" "${sudo_cmd[@]}" "$apt_get_bin" -o DPkg::Lock::Timeout=600 update -y || return 1

    log_detail "Installing base packages"
    try_step "Installing base packages" "${sudo_cmd[@]}" "$apt_get_bin" -o DPkg::Lock::Timeout=600 install -y curl git ca-certificates unzip tar xz-utils jq python3 build-essential sudo gnupg libssl-dev pkg-config || return 1
    try_step "Installing the system Python TOML parser" acfs_ensure_system_toml_parser || return 1
}

# ============================================================
# Phase 1: User normalization
# ============================================================
acfs_generate_random_password() {
    local password=""
    local digest=""

    if command_exists openssl; then
        password="$(openssl rand -base64 32 2>/dev/null || true)"
        if [[ -n "$password" ]]; then
            printf '%s\n' "$password"
            return 0
        fi
    fi

    if command_exists python3; then
        password="$(python3 -c "import secrets; print(secrets.token_urlsafe(32))" 2>/dev/null || true)"
        if [[ -n "$password" ]]; then
            printf '%s\n' "$password"
            return 0
        fi
    fi

    if [[ -r /dev/urandom ]] && command_exists tr && command_exists head; then
        # Under pipefail, tr exits with SIGPIPE after head reads enough bytes.
        # The output is still valid, so force the pipeline status back to zero.
        password="$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32 || true)"
        if [[ -n "$password" ]]; then
            printf '%s\n' "$password"
            return 0
        fi
    fi

    if command_exists sha256sum; then
        digest="$(date +%s%N | sha256sum 2>/dev/null || true)"
        digest="${digest%% *}"
        if [[ -n "$digest" ]]; then
            printf '%s\n' "${digest:0:32}"
            return 0
        fi
    fi

    return 1
}

acfs_install_sudoers_dropin() {
    local description="${1:-}"
    local content="${2:-}"
    local destination="${3:-}"
    local destination_name=""
    local mktemp_bin=""
    local chmod_bin=""
    local mv_bin=""
    local rm_bin=""
    local tee_bin=""
    local visudo_bin=""
    local staged_file=""
    local -a sudo_prefix=()

    [[ -n "$description" && -n "$content" ]] || {
        log_error "acfs_install_sudoers_dropin requires a description and content"
        return 1
    }
    case "$destination" in
        /etc/sudoers.d/*) destination_name="${destination#/etc/sudoers.d/}" ;;
        *) destination_name="" ;;
    esac
    if [[ -z "$destination_name" || "$destination_name" == "." || "$destination_name" == ".." \
        || "$destination_name" == *[!A-Za-z0-9._-]* ]]; then
        log_error "Refusing invalid sudoers destination: ${destination:-<empty>}"
        return 1
    fi

    mktemp_bin="$(acfs_early_system_binary_path mktemp 2>/dev/null || true)"
    chmod_bin="$(acfs_early_system_binary_path chmod 2>/dev/null || true)"
    mv_bin="$(acfs_early_system_binary_path mv 2>/dev/null || true)"
    rm_bin="$(acfs_early_system_binary_path rm 2>/dev/null || true)"
    tee_bin="$(acfs_early_system_binary_path tee 2>/dev/null || true)"
    visudo_bin="$(acfs_early_system_binary_path visudo 2>/dev/null || true)"
    if [[ -z "$mktemp_bin" || -z "$chmod_bin" || -z "$mv_bin" || -z "$rm_bin" || -z "$tee_bin" || -z "$visudo_bin" ]]; then
        log_error "Trusted mktemp, chmod, mv, rm, tee, and visudo executables are required for sudoers changes"
        return 1
    fi
    if [[ -n "${SUDO:-}" ]]; then
        sudo_prefix=("$SUDO")
    fi

    # Create the candidate as root in the destination directory. A non-root
    # invoking user must never own the pathname that visudo validates and the
    # privileged replacement later consumes; mode 0440 alone would not prevent
    # its owner from chmod/write/unlink between those operations.
    staged_file="$("${sudo_prefix[@]}" "$mktemp_bin" "/etc/sudoers.d/.${destination_name}.XXXXXX" 2>/dev/null || true)"
    if [[ -z "$staged_file" ]]; then
        log_error "Unable to create a temporary file for the sudoers drop-in"
        return 1
    fi

    if ! printf '%s\n' "$content" | "${sudo_prefix[@]}" "$tee_bin" -- "$staged_file" >/dev/null \
        || ! "${sudo_prefix[@]}" "$chmod_bin" 0440 "$staged_file"; then
        "${sudo_prefix[@]}" "$rm_bin" -f -- "$staged_file" 2>/dev/null || true
        log_error "Unable to stage sudoers content for validation"
        return 1
    fi
    if ! "${sudo_prefix[@]}" "$visudo_bin" -c -f "$staged_file" >/dev/null 2>&1; then
        "${sudo_prefix[@]}" "$rm_bin" -f -- "$staged_file" 2>/dev/null || true
        log_error "Generated sudoers content failed validation; $destination was left untouched"
        return 1
    fi
    # Both paths are on /etc's filesystem, so rename replaces the validated
    # drop-in atomically instead of unlinking the live file before a copy.
    if ! try_step "$description" "${sudo_prefix[@]}" "$mv_bin" -f -- "$staged_file" "$destination"; then
        "${sudo_prefix[@]}" "$rm_bin" -f -- "$staged_file" 2>/dev/null || true
        return 1
    fi
    return 0
}

# Reconcile only the exact per-user policy written by ACFS. A mode change
# must not leave an earlier NOPASSWD grant active, and an administrator's
# replacement at this pathname must not be silently overwritten.
acfs_configure_sudo_policy() {
    local policy_file="/etc/sudoers.d/90-ubuntu-acfs"
    local policy="" existing="" metadata="" owner="" permissions="" links=""
    local test_bin="" cat_bin="" stat_bin="" id_bin="" target_uid=""
    local -a sudo_prefix=()

    user_require_valid_target_user "$TARGET_USER" || return 1
    case "$MODE" in
        vibe) policy="$TARGET_USER ALL=(ALL) NOPASSWD:ALL" ;;
        safe) policy="$TARGET_USER ALL=(ALL) PASSWD:ALL" ;;
        *) log_error "Invalid installation mode for sudo policy: $MODE"; return 1 ;;
    esac
    [[ "${ACFS_DISTRO_FAMILY:-ubuntu}" != arch ]] || policy_file="/etc/sudoers.d/90-acfs"
    [[ -z "${SUDO:-}" ]] || sudo_prefix=("$SUDO")
    test_bin="$(acfs_early_system_binary_path test)" || return 1
    cat_bin="$(acfs_early_system_binary_path cat)" || return 1
    stat_bin="$(acfs_early_system_binary_path stat)" || return 1

    if "${sudo_prefix[@]}" "$test_bin" -e "$policy_file" \
        || "${sudo_prefix[@]}" "$test_bin" -L "$policy_file"; then
        if ! "${sudo_prefix[@]}" "$test_bin" -f "$policy_file" \
            || "${sudo_prefix[@]}" "$test_bin" -L "$policy_file"; then
            log_error "Refusing to replace a linked or non-regular ACFS sudo policy: $policy_file"
            return 1
        fi
        metadata="$("${sudo_prefix[@]}" "$stat_bin" -c '%u:%a:%h' -- "$policy_file")" || return 1
        IFS=: read -r owner permissions links <<< "$metadata"
        if [[ "$owner" != 0 || "$links" != 1 || ! "$permissions" =~ ^[0-7]{3,4}$ ]] \
            || (( (8#$permissions & 0022) != 0 )); then
            log_error "Refusing to replace an unsafe ACFS sudo policy: $policy_file"
            return 1
        fi
        existing="$("${sudo_prefix[@]}" "$cat_bin" -- "$policy_file")" || return 1
        case "$existing" in
            "$TARGET_USER ALL=(ALL) NOPASSWD:ALL"|"$TARGET_USER ALL=(ALL) PASSWD:ALL") ;;
            *)
                log_error "The ACFS sudo policy contains custom or foreign rules; preserving $policy_file. Review it before changing installation mode."
                return 1
                ;;
        esac
        [[ "$existing" != "$policy" ]] || return 0
        if [[ "$MODE" == safe && "$EUID" -ne 0 ]]; then
            id_bin="$(acfs_early_system_binary_path id)" || return 1
            target_uid="$("$id_bin" -u "$TARGET_USER")" || return 1
            [[ "$target_uid" =~ ^[0-9]+$ ]] || return 1
            if [[ "$target_uid" == "$EUID" ]]; then
                # Streamed installs may run under setsid without a terminal.
                # Revoking this process's own grant would strand every later
                # privileged phase even though this one atomic write succeeds.
                log_error "Changing your own ACFS sudo policy to safe mode requires a root installer process. The existing policy was left untouched."
                log_info "Rerun this installation as root (for a checkout: sudo env TARGET_USER=$TARGET_USER bash install.sh --mode safe, keeping your other options)."
                return 1
            fi
        fi
    elif [[ "$MODE" == safe ]]; then
        # A fresh safe install does not alter unrelated administrator policy.
        # Arch's default wheel entitlement is handled separately below.
        return 0
    fi

    acfs_install_sudoers_dropin "Applying $MODE sudo policy for $TARGET_USER" \
        "$policy" "$policy_file"
}

# Mode is installation-wide, while a repair can deliberately omit user setup.
# Reconcile the accepted cumulative policy without repeating account, group or
# SSH changes. Reserve only this operation: repairing sudo cannot certify an
# unrelated failure in user_setup or consume a pending target-user smoke check.
acfs_reconcile_saved_sudo_policy() (
    [[ "${DRY_RUN:-false}" != true ]] || return 0
    if type -t state_load_module_selection >/dev/null; then
        local -a identity_args=()
        [[ "$ACFS_STATE_FILE" != "$TARGET_HOME/.acfs/state.json" ]] \
            || identity_args+=(allow-legacy-identity)
        state_load_module_selection "$ACFS_STATE_FILE" "$TARGET_HOME" "$TARGET_USER" \
            "${identity_args[@]}" || return 1
        if [[ "$ACFS_STATE_INSTALL_MODE" != "$MODE" ]]; then
            log_error "The accepted installation mode changed before sudo policy reconciliation; retry the installation"
            return 1
        fi
        local selection_rc=0
        state_module_is_selected users.ubuntu || selection_rc=$?
        case "$selection_rc" in 0) ;; 1) return 0 ;; *) return 1 ;; esac
    elif ! acfs_legacy_module_selected users.ubuntu; then
        return 0
    fi

    # The checkpoint binds names and paths, not the current local/NSS account.
    # Keep the same identity check that precedes privilege changes in user setup.
    if ! user_verify_local_account_identity "$TARGET_USER" "$TARGET_HOME"; then
        log_error "Target account identity could not be verified; preserving the ACFS sudo policy"
        return 1
    fi

    # MODE was saved before module execution. Retry even when it already equals
    # the checkpoint: a previous attempt may have failed or been interrupted
    # before replacing the owned sudoers file. A failed checkpoint write must
    # stop before that replacement, and a failed policy write stays retryable.
    if type -t state_update >/dev/null; then
        state_update '.partial_phases = ((.partial_phases // []) + ["sudo_policy"] | unique)' || return 1
    fi
    acfs_configure_sudo_policy || return 1
    if type -t state_update >/dev/null; then
        state_update '.partial_phases = ((.partial_phases // []) - ["sudo_policy"])' || return 1
    fi
)

# Legacy phase bodies are coarse category installers and do not consult the
# module selection plan. When selection filters (--only/--only-phase/--skip)
# are active, individually guarded legacy modules must honor them too (#350:
# the Arch legacy routing bypassed module selection entirely).
# Returns 0 when the module should run, 1 when it was deselected.
acfs_legacy_module_selected() {
    local module_id="$1"
    # The resolved plan is authoritative even without explicit CLI filters:
    # optional/default-off modules must not leak into an ordinary Arch install.
    if [[ "${ACFS_GENERATED_SELECTION_READY:-false}" == true ]]; then
        should_run_module "$module_id"
        return $?
    fi
    declare -f acfs_selection_filters_active >/dev/null 2>&1 || return 0
    acfs_selection_filters_active || return 0
    should_run_module "$module_id"
}

normalize_user() {
    set_phase "user_setup" "User Normalization"
    log_step "1/9" "Normalizing user account..."

    if declare -f acfs_selection_filters_active >/dev/null 2>&1 && acfs_selection_filters_active && ! should_run_module "users.ubuntu"; then
        log_detail "Skipping user normalization (users.ubuntu is not selected)"
        log_success "User normalization skipped"
        return 0
    fi

    if [[ $EUID -eq 0 ]] && type -t prompt_ssh_key &>/dev/null; then
        if ! prompt_ssh_key; then
            log_warn "SSH key prompt failed or was skipped; continuing"
        fi
    fi

    if acfs_use_generated_category "users"; then
        log_detail "Using generated installers for users (phase 2)"
        acfs_run_generated_category_phase "users" "2" || return 1
        log_success "User normalization complete"
        return 0
    fi

    # Create target user if it doesn't exist
    if ! id "$TARGET_USER" &>/dev/null; then
        log_detail "Creating user: $TARGET_USER"

        # Generate random password (user will use SSH key, but password is needed for sudo in safe mode).
        local user_password=""
        user_password="$(acfs_generate_random_password 2>/dev/null || true)"

        # We intentionally do NOT use try_step here because user creation can be
        # a recoverable race (e.g., another process creates the user between the
        # id check and useradd). Using try_step would record state_phase_fail and
        # poison resume state even if we recover.
        local useradd_exit=0
        local useradd_output=""
        local initial_shell=""
        local created_entry=""
        local local_created_entry=""
        local created_shell=""

        if ! initial_shell="$(user_select_initial_login_shell bash)"; then
            log_error "No executable bash path is approved by a readable, safe /etc/shells; refusing to create '$TARGET_USER'"
            return 1
        fi
        
        # Create user with the home directory chosen during bootstrap. Fresh
        # root installs resolve this before the user exists so logs/state land
        # in the same home that useradd records in passwd.
        useradd_output="$($SUDO useradd -m -d "$TARGET_HOME" -s "$initial_shell" "$TARGET_USER" 2>&1)" || useradd_exit=$?
        
        if [[ $useradd_exit -ne 0 ]]; then
            # A username that appears between the pre-check and useradd is not
            # proven to be the account ACFS intended to create. Never grant it
            # sudo/wheel membership or mutate its home on the strength of a
            # racy id(1) observation; fail closed and let the next run validate
            # the now-existing account before any privilege changes.
            log_error "Failed to create user '$TARGET_USER' (useradd exit ${useradd_exit}); refusing to trust a concurrently appeared account."
            if [[ -n "$useradd_output" ]]; then
                local first_line=""
                first_line="$(printf '%s\n' "$useradd_output" | head -n 1)"
                [[ -n "$first_line" ]] && log_detail "useradd: $first_line"
            fi
            return 1
        else
            created_entry="$(user_login_passwd_entry "$TARGET_USER" 2>/dev/null || true)"
            created_shell="${created_entry##*:}"
            if ! user_verify_local_account_identity "$TARGET_USER" "$TARGET_HOME" "$initial_shell" ||
               ! user_shell_is_approved "$created_shell" ||
               ! user_shell_executable_by_account "$created_shell" "$TARGET_USER"; then
                log_error "Created account '$TARGET_USER' did not retain the intended local identity, home, and approved login shell; refusing to set credentials or privileges"
                return 1
            fi

            # Set password if user creation succeeded
            if [[ -n "$user_password" ]]; then
                # Never let ACFS_DEBUG's xtrace echo the password into the
                # install log: support bundles ship that log, and the
                # redaction patterns key on the "Generated password" phrasing,
                # not on a traced "+ echo user:pw | chpasswd" line.
                {
                    local chpasswd_xtrace_was_on=0
                    [[ $- == *x* ]] && chpasswd_xtrace_was_on=1
                    set +x
                    local chpasswd_rc=0
                    echo "$TARGET_USER:$user_password" | $SUDO chpasswd || chpasswd_rc=$?
                    if [[ "$chpasswd_xtrace_was_on" -eq 1 ]]; then set -x; fi
                    [[ "$chpasswd_rc" -eq 0 ]]
                }
                
                # Print password for the operator (important for safe mode)
                echo "" >&2
                if declare -f log_sensitive >/dev/null; then
                    log_sensitive "Generated password for '$TARGET_USER': $user_password"
                    log_sensitive "Save this password! You may need it for sudo access (safe mode)."
                else
                    log_warn "Generated password for '$TARGET_USER': $user_password"
                    log_warn "Save this password! You may need it for sudo access (safe mode)."
                fi
                echo "" >&2
            else
                log_warn "Failed to generate password for $TARGET_USER"
            fi
        fi
    fi
    # Whether this account pre-existed or was just created, privilege and
    # ownership changes require a stable local/NSS identity at TARGET_HOME.
    if ! user_verify_local_account_identity "$TARGET_USER" "$TARGET_HOME"; then
        log_error "Target account '$TARGET_USER' does not match the expected local identity/home '$TARGET_HOME'; refusing privilege and ownership changes"
        return 1
    fi

    # Ensure the target user has sudo-group membership even on reruns.
    # If user creation succeeded but the first `usermod` attempt failed,
    # reruns should still apply the group change (idempotent).
    if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        try_step "Ensuring $TARGET_USER is in wheel group" $SUDO usermod -aG wheel "$TARGET_USER" || return 1
    else
        try_step "Ensuring $TARGET_USER is in sudo group" $SUDO usermod -aG sudo "$TARGET_USER" || return 1
    fi

    # Ensure home directory has correct ownership
    # CRITICAL: useradd -m does NOT change ownership of existing directories (common on VPS)
    # Cloud images often pre-create /home/ubuntu owned by root:root
    if [[ -d "$TARGET_HOME" ]]; then
        try_step "Setting home directory ownership" acfs_chown_target_home "$TARGET_USER:$TARGET_USER" "$TARGET_HOME" || return 1
    fi

    # Apply the accepted mode in both directions, including resumed installs.
    acfs_configure_sudo_policy || return 1
    if [[ "$MODE" == "safe" && "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        # Safe mode on Arch: wheel membership alone grants nothing because the
        # stock /etc/sudoers ships `%wheel` commented out (Ubuntu's `sudo` group
        # is enabled by default). Without this the target user would have no
        # sudo at all. Omarchy already enables %wheel, so this is a no-op there.
        if ! $SUDO grep -Eqs '^[[:space:]]*%wheel[[:space:]]+ALL=' /etc/sudoers /etc/sudoers.d/* 2>/dev/null; then
            log_detail "Enabling password-prompted sudo for the wheel group"
            acfs_install_sudoers_dropin \
                "Installing wheel sudoers drop-in" \
                "%wheel ALL=(ALL:ALL) ALL" \
                "/etc/sudoers.d/90-acfs-wheel" || return 1
        fi
    fi

    # Ensure root's SSH keys are present for the target user (do not overwrite existing keys)
    if [[ $EUID -eq 0 ]] && [[ -f /root/.ssh/authorized_keys ]]; then
        log_detail "Syncing SSH keys to $TARGET_USER"
        try_step "Creating .ssh directory" $SUDO mkdir -p "$TARGET_HOME/.ssh" || return 1

        # Basic hardening: refuse to follow symlinks as root.
        if [[ -L "$TARGET_HOME/.ssh" ]]; then
            log_error "Refusing to manage SSH keys: $TARGET_HOME/.ssh is a symlink"
            return 1
        fi
        if [[ -L "$TARGET_HOME/.ssh/authorized_keys" ]]; then
            log_error "Refusing to manage SSH keys: $TARGET_HOME/.ssh/authorized_keys is a symlink"
            return 1
        fi

        try_step "Ensuring authorized_keys exists" $SUDO touch "$TARGET_HOME/.ssh/authorized_keys" || return 1
        # shellcheck disable=SC2016  # Variables expand inside the bash -c script, not here.
        try_step "Merging SSH authorized_keys" bash -c '
            set -euo pipefail
            src="/root/.ssh/authorized_keys"
            dst="$1"
            while IFS= read -r line || [[ -n "$line" ]]; do
                [[ -n "$line" ]] || continue
                if grep -Fxq "$line" "$dst" 2>/dev/null; then
                    continue
                fi
                # Ensure destination file ends with newline before appending
                if [[ -s "$dst" ]]; then
                    last_char=""
                    last_char=$(tail -c 1 "$dst" | od -An -t u1 | tr -d " " 2>/dev/null || true)
                    if [[ "$last_char" != "10" ]]; then
                        printf "\n" >> "$dst"
                    fi
                fi
                printf "%s\n" "$line" >> "$dst"
            done < "$src"
        ' -- "$TARGET_HOME/.ssh/authorized_keys" || return 1
        try_step "Setting SSH directory ownership" acfs_chown_tree "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.ssh" || return 1
        try_step "Setting SSH directory permissions" $SUDO chmod 700 "$TARGET_HOME/.ssh" || return 1
        try_step "Setting authorized_keys permissions" $SUDO chmod 600 "$TARGET_HOME/.ssh/authorized_keys" || return 1
    fi

    # Add target user to docker group if docker is installed
    if getent group docker &>/dev/null; then
        try_step_optional "Adding $TARGET_USER to docker group" $SUDO usermod -aG docker "$TARGET_USER" || true
    fi

    # Enable lingering user sessions so systemctl --user works on fresh VPS installs
    # where the target user has never had an interactive login (no /run/user/<uid>).
    # This must happen BEFORE the stack phase (Phase 8) attempts systemctl --user.
    if command_exists loginctl; then
        log_detail "Enabling loginctl linger for $TARGET_USER"
        $SUDO loginctl enable-linger "$TARGET_USER" 2>/dev/null || true
    fi
    local target_uid=""
    if target_uid="$(id -u "$TARGET_USER" 2>/dev/null)"; then
        local runtime_dir="/run/user/$target_uid"
        if [[ ! -d "$runtime_dir" ]]; then
            log_detail "Creating XDG_RUNTIME_DIR: $runtime_dir"
            $SUDO mkdir -p "$runtime_dir"
            $SUDO chown "$TARGET_USER:$TARGET_USER" "$runtime_dir"
            $SUDO chmod 700 "$runtime_dir"
        fi
    fi

    log_success "User normalization complete"
}

# ============================================================
# Phase 2: Filesystem setup
# ============================================================
# Keep diagnostics usable when a later phase fails on a fresh machine. Doctor
# now validates the saved module scope before running any probes, so copying
# only doctor.sh leaves it unable to explain the original installation failure.
# Both filesystem implementations call this after creating the target home.
acfs_install_early_doctor() {
    log_detail "Installing early diagnostics from the verified ACFS source"
    try_step "Creating early Doctor runtime directories" $SUDO mkdir -p \
        "$ACFS_HOME/bin" "$ACFS_HOME/scripts/lib" "$ACFS_HOME/scripts/generated" || return 1

    local relative_path=""
    local -a diagnostic_assets=(
        scripts/lib/logging.sh
        scripts/lib/output.sh
        scripts/lib/progress.sh
        scripts/lib/gum_ui.sh
        scripts/lib/state.sh
        scripts/lib/user.sh
        scripts/lib/install_helpers.sh
        scripts/generated/manifest_index.sh
        scripts/generated/doctor_checks.sh
        scripts/lib/doctor.sh
    )
    for relative_path in "${diagnostic_assets[@]}"; do
        try_step "Installing early diagnostics: $relative_path" \
            install_asset "$relative_path" "$ACFS_HOME/$relative_path" || return 1
        try_step "Setting early diagnostics permissions: $relative_path" \
            $SUDO chmod 755 "$ACFS_HOME/$relative_path" || return 1
        try_step "Setting early diagnostics ownership: $relative_path" \
            $SUDO chown -h "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/$relative_path" || return 1
    done
    try_step "Installing early Doctor version metadata" install_asset VERSION "$ACFS_HOME/VERSION" || return 1
    try_step "Setting early Doctor version permissions" $SUDO chmod 644 "$ACFS_HOME/VERSION" || return 1
    try_step "Setting early Doctor directory ownership" $SUDO chown -h "$TARGET_USER:$TARGET_USER" \
        "$ACFS_HOME/bin" "$ACFS_HOME/scripts" "$ACFS_HOME/scripts/lib" \
        "$ACFS_HOME/scripts/generated" "$ACFS_HOME/VERSION" || return 1

    # Publish the public command only after all diagnostic dependencies exist.
    # Explicit expert subsets that omit Doctor retain their command selection;
    # they can still invoke the internal diagnostic script by its exact path.
    if acfs_legacy_module_selected "acfs.doctor"; then
        try_step "Installing early acfs CLI" install_asset "scripts/lib/doctor.sh" "$ACFS_HOME/bin/acfs" || return 1
        try_step "Setting early acfs permissions" $SUDO chmod 755 "$ACFS_HOME/bin/acfs" || return 1
        try_step "Setting early acfs ownership" $SUDO chown -h "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/bin/acfs" || return 1
        # These two directories already contain the CLI or its global wrapper.
        # Linking either one would replace a managed file with a self-link or
        # prevent the authenticated wrapper copy below.
        if [[ "${ACFS_BIN_DIR%/}" != "${ACFS_HOME%/}/bin" && "${ACFS_BIN_DIR%/}" != "/usr/local/bin" ]]; then
            try_step "Linking early acfs command" acfs_link_primary_bin_command "$ACFS_HOME/bin/acfs" "acfs" || return 1
        fi
        # Fresh Bash/root sessions do not yet have the managed zsh PATH. Reuse
        # the normal target-aware wrapper so the documented recovery command
        # works before shell setup and finalization have run.
        try_step "Installing early global acfs wrapper" install_asset "scripts/acfs-global" "/usr/local/bin/acfs" || return 1
        try_step "Setting early global acfs permissions" $SUDO chmod 755 "/usr/local/bin/acfs" || return 1
    fi
}

setup_filesystem() {
    set_phase "filesystem" "Filesystem Setup"
    log_step "2/9" "Setting up filesystem..."

    if ! acfs_legacy_module_selected "base.filesystem"; then
        log_detail "Skipping filesystem setup (base.filesystem is not selected)"
        return 0
    fi

    if acfs_use_generated_category "filesystem"; then
        log_detail "Using generated installers for filesystem (phase 3)"
        acfs_run_generated_category_phase "filesystem" "3" || return 1
        acfs_install_early_doctor || return 1
        log_success "Filesystem setup complete"
        return 0
    fi

    # Basic hardening: refuse to follow symlinks as root.
    # Prevents symlink tricks like /data -> / or /data/projects -> /etc.
    local fs_path=""
    for fs_path in /data /data/projects /data/cache; do
        if [[ -e "$fs_path" && -L "$fs_path" ]]; then
            log_error "Refusing to set up filesystem: $fs_path is a symlink"
            return 1
        fi
    done

    # System directories
    local sys_dirs=("/data/projects" "/data/cache")
    for dir in "${sys_dirs[@]}"; do
        if [[ ! -d "$dir" ]]; then
            log_detail "Creating: $dir"
            try_step "Creating $dir" $SUDO mkdir -p "$dir" || return 1
        fi
    done

    # Ensure workspace directories are owned by target user (avoid over-broad recursive chown).
    try_step "Setting /data ownership" $SUDO chown -h "$TARGET_USER:$TARGET_USER" /data /data/projects /data/cache || true

    # CRITICAL: Fix home directory ownership FIRST, before any run_as_target calls
    # Some cloud images (e.g., Hetzner) have /home/ubuntu owned by root after user creation
    # If we don't fix this first, all run_as_target mkdir calls below will fail
    try_step "Fixing home directory ownership" acfs_chown_target_home "$TARGET_USER:$TARGET_USER" "$TARGET_HOME" || true

    # User directories (in TARGET_HOME, not $HOME)
    # CRITICAL: Create these as target user to ensure correct ownership
    local user_dirs=("Development" "Projects" "dotfiles")
    for dir in "${user_dirs[@]}"; do
        local full_path="$TARGET_HOME/$dir"
        if [[ ! -d "$full_path" ]]; then
            log_detail "Creating: $full_path"
            try_step "Creating $full_path" run_as_target mkdir -p "$full_path" || return 1
        fi
    done

    # Create ACFS directories (as root, then chown)
    try_step "Creating ACFS directories" $SUDO mkdir -p "$ACFS_HOME"/{zsh,tmux,bin,docs,logs,scripts/lib} || return 1
    try_step "Setting ACFS directory ownership" acfs_chown_tree "$TARGET_USER:$TARGET_USER" "$ACFS_HOME" || return 1
    try_step "Creating ACFS log directory" $SUDO mkdir -p "$ACFS_LOG_DIR" || return 1

    # The canonical guide is required by base.filesystem verification. Keep
    # deployment identical to the generated module and preserve workspace
    # instructions on reruns, including dangling user-owned symlinks.
    try_step "Installing workspace AGENTS.md template" \
        acfs_install_workspace_template "$TARGET_HOME" /data/projects || return 1

    acfs_install_early_doctor || return 1

    # Create user's bin and .bun directories early - many installers need them
    # This prevents NTM, UBS, CASS, Bun, etc. from creating them as root via sudo
    try_step "Creating bin directory ($ACFS_BIN_DIR)" acfs_ensure_primary_bin_dir || return 1
    try_step "Creating .bun directory" run_as_target mkdir -p "$TARGET_HOME/.bun" || return 1

    log_success "Filesystem setup complete"
}

# ============================================================
# Phase 3: Shell setup (zsh + oh-my-zsh + p10k)
# ============================================================
profile_path_has_fragment() {
    local file="${1:-}"
    local fragment="${2:-}"

    [[ -n "$file" && -n "$fragment" && -f "$file" ]] || return 1
    awk -v fragment="$fragment" '
        /^[[:space:]]*#/ { next }
        /^[[:space:]]*(export[[:space:]]+)?PATH[[:space:]]*=/ && index($0, fragment) { found=1; exit }
        END { exit(found ? 0 : 1) }
    ' "$file" 2>/dev/null
}

profile_path_sed_literal() {
    # This is used in sed's default BRE mode with | as the delimiter.
    # Do not escape literal parentheses: \(...\) is a BRE capture group.
    printf '%s' "$1" | sed 's/[][\\.^$*|]/\\&/g'
}

acfs_zshrc_is_managed_loader() {
    local file="${1:-}" loader="$2"

    [[ -f "$file" ]] || return 1
    ACFS_EXPECTED_LOADER="$loader" awk '
        /^[[:space:]]*$/ { next }
        { lines[++line_count]=$0 }
        END {
            if (line_count == 2 &&
                lines[1] ~ /^# ACFS loader/ &&
                lines[2] == ENVIRON["ACFS_EXPECTED_LOADER"]) {
                exit 0
            }
            exit 1
        }
    ' "$file" 2>/dev/null
}

setup_shell() {
    set_phase "shell_setup" "Shell Setup"
    log_step "3/9" "Setting up shell..."

    if acfs_use_generated_category "shell"; then
        log_detail "Using generated installers for shell (phase 4)"
        acfs_run_generated_category_phase "shell" "4" || return 1
        log_success "Shell setup complete"
        return 0
    fi

    # Install zsh
    if acfs_legacy_module_selected "shell.zsh" && ! binary_installed "zsh"; then
        log_detail "Installing zsh"
        if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
            try_step "Installing zsh (pacman)" acfs_arch_pkg_install zsh git || return 1
        else
            try_step "Installing zsh" $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y zsh || return 1
        fi
    fi

    if acfs_legacy_module_selected "shell.omz"; then
        setup_shell_legacy_omz || return 1
    fi

    # Installing the zsh package alone must not change an existing login shell.
    if acfs_legacy_module_selected "shell.login"; then
        try_step "Setting zsh as default shell" set_default_shell || return 1
    fi

    log_success "Shell setup complete"
}

setup_shell_legacy_omz() {
    local loader=""
    loader="$(acfs_zsh_loader_source_line "$ACFS_HOME" "$TARGET_HOME")" || return 1
    # Install Oh My Zsh for target user
    # (Ubuntu path only; Arch-family systems keep their existing prompt setup.)
    # Check multiple possible locations for existing installation
    local omz_dir="$TARGET_HOME/.oh-my-zsh"
    local omz_installed=false
    # Oh My Zsh writes its template when there is no ~/.zshrc. Only a file that
    # was here before is the user's and worth a backup below.
    local had_zshrc=false
    [[ ! -f "$TARGET_HOME/.zshrc" ]] || had_zshrc=true

    if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        log_detail "Arch-family detected; skipping Oh My Zsh/Powerlevel10k entirely"
    elif [[ -d "$omz_dir" ]]; then
        omz_installed=true
        log_detail "Oh My Zsh already installed at $omz_dir"
    elif [[ -d "/root/.oh-my-zsh" ]] && [[ "$EUID" -eq 0 ]]; then
        # If running as root and oh-my-zsh exists in /root, copy it to target
        # Use -rL to dereference symlinks (avoids broken symlinks pointing to /root/)
        log_detail "Oh My Zsh found in /root, copying to $TARGET_USER"
        $SUDO cp -rL /root/.oh-my-zsh "$omz_dir"
        acfs_chown_tree "$TARGET_USER:$TARGET_USER" "$omz_dir"
        omz_installed=true
    elif [[ -f "$TARGET_HOME/.zshrc" ]] && grep -q "oh-my-zsh" "$TARGET_HOME/.zshrc" 2>/dev/null; then
        # oh-my-zsh referenced in .zshrc but directory missing - unusual state
        log_warn "Oh My Zsh referenced in .zshrc but directory not found; reinstalling"
    fi

    if [[ "$ACFS_DISTRO_FAMILY" != "arch" ]] && [[ "$omz_installed" != "true" ]]; then
        log_detail "Installing Oh My Zsh for $TARGET_USER"
        # Run as target user to install in their home
        # --keep-zshrc: without it OMZ moves the user's real ~/.zshrc to
        # .zshrc.pre-oh-my-zsh and writes its template, and ACFS then backs up
        # the template as the "pre-acfs" copy.
        try_step "Installing Oh My Zsh" acfs_run_verified_upstream_script_as_target "ohmyzsh" "sh" --unattended --keep-zshrc || return 1
    fi

    # Install Powerlevel10k theme
    local p10k_dir="$omz_dir/custom/themes/powerlevel10k"
    if [[ "$ACFS_DISTRO_FAMILY" != "arch" ]] && [[ ! -d "$p10k_dir" ]]; then
        log_detail "Installing Powerlevel10k theme"
        try_step "Installing Powerlevel10k theme" run_as_target git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$p10k_dir" || return 1
    fi

    # Install zsh plugins
    local custom_plugins="$omz_dir/custom/plugins"

    if [[ "$ACFS_DISTRO_FAMILY" != "arch" ]] && [[ ! -d "$custom_plugins/zsh-autosuggestions" ]]; then
        log_detail "Installing zsh-autosuggestions"
        try_step "Installing zsh-autosuggestions" run_as_target git clone https://github.com/zsh-users/zsh-autosuggestions "$custom_plugins/zsh-autosuggestions" || return 1
    fi

    if [[ "$ACFS_DISTRO_FAMILY" != "arch" ]] && [[ ! -d "$custom_plugins/zsh-syntax-highlighting" ]]; then
        log_detail "Installing zsh-syntax-highlighting"
        try_step "Installing zsh-syntax-highlighting" run_as_target git clone https://github.com/zsh-users/zsh-syntax-highlighting.git "$custom_plugins/zsh-syntax-highlighting" || return 1
    fi

    # Copy ACFS zshrc
    log_detail "Installing ACFS zshrc"
    try_step "Installing ACFS zshrc" install_asset "acfs/zsh/acfs.zshrc" "$ACFS_HOME/zsh/acfs.zshrc" || return 1
    try_step "Setting zshrc ownership" $SUDO chown -h "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/zsh" "$ACFS_HOME/zsh/acfs.zshrc" || return 1

    # Install pre-configured Powerlevel10k theme settings (Ubuntu path only).
    # This prevents the p10k configuration wizard from launching on first login
    if [[ "$ACFS_DISTRO_FAMILY" != "arch" ]]; then
        log_detail "Installing Powerlevel10k configuration"
        # ~/.p10k.zsh is user-tuned; keep a backup like ~/.zshrc gets instead
        # of silently clobbering it on --force-reinstall or a state reset.
        if [[ -f "$TARGET_HOME/.p10k.zsh" ]] && ! $SUDO cmp -s "$TARGET_HOME/.p10k.zsh" "$ACFS_BOOTSTRAP_DIR/acfs/zsh/p10k.zsh" 2>/dev/null; then
            try_step_optional "Backing up existing p10k config" $SUDO cp -a "$TARGET_HOME/.p10k.zsh" "$TARGET_HOME/.p10k.zsh.pre-acfs.$(date +%Y%m%d%H%M%S)" || log_warn "Could not back up existing ~/.p10k.zsh"
        fi
        try_step "Installing p10k config" install_asset "acfs/zsh/p10k.zsh" "$TARGET_HOME/.p10k.zsh" || return 1
        try_step "Setting p10k config ownership" $SUDO chown "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.p10k.zsh" || return 1
    fi

    # Configure ~/.zshrc for the target user.
    local user_zshrc="$TARGET_HOME/.zshrc"
    if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        # Arch/Omarchy: NEVER replace an existing ~/.zshrc (users often manage
        # their own prompt, e.g. starship). Create a minimal file only when
        # absent, then append a single guarded loader line (idempotent).
        if [[ ! -f "$user_zshrc" ]]; then
            cat > "$user_zshrc" << 'EOF'
# ~/.zshrc: executed by zsh for interactive shells
EOF
        fi
        if { [[ "$ACFS_HOME" == "$TARGET_HOME/.acfs" ]] && ! grep -Fq '.acfs/zsh/acfs.zshrc' "$user_zshrc"; } ||
            { [[ "$ACFS_HOME" != "$TARGET_HOME/.acfs" ]] && ! acfs_zsh_custom_loader_active "$user_zshrc" "$ACFS_HOME" "$TARGET_HOME"; }; then
            loader="$(acfs_zsh_loader_source_line "$ACFS_HOME" "$TARGET_HOME" guarded)" || return 1
            {
                echo ""
                echo "# Added by ACFS"
                printf '%s\n' "$loader"
            } >> "$user_zshrc"
            log_detail "Appended ACFS loader to $user_zshrc"
        fi
        try_step "Setting .zshrc ownership" $SUDO chown "$TARGET_USER:$TARGET_USER" "$user_zshrc" || return 1
    else
        # Ubuntu: create the minimal managed loader (backup existing if needed)
        if [[ "$had_zshrc" == "true" && -f "$user_zshrc" ]] && ! acfs_zshrc_is_managed_loader "$user_zshrc" "$loader"; then
            local backup
            backup="$user_zshrc.pre-acfs.$(date +%Y%m%d%H%M%S)"
            if [[ "${ACFS_CI:-false}" == "true" ]]; then
                log_detail "Existing .zshrc found; backing up to $(basename "$backup")"
            else
                log_warn "Existing .zshrc found; backing up to $(basename "$backup")"
            fi
            $SUDO cp "$user_zshrc" "$backup"
            $SUDO chown "$TARGET_USER:$TARGET_USER" "$backup" 2>/dev/null || true
        fi

        printf '# ACFS loader\n%s\n' "$loader" > "$user_zshrc" || return 1
        try_step "Setting .zshrc ownership" $SUDO chown "$TARGET_USER:$TARGET_USER" "$user_zshrc" || return 1
    fi

    # Ensure core user-installed tool paths are present for login shells.
    # This prevents warnings from tools like Claude's installer that check PATH
    local user_profile="$TARGET_HOME/.profile"
    local user_zprofile="$TARGET_HOME/.zprofile"
    local legacy_profile_path_line='export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"'
    # shellcheck disable=SC2016  # We want $HOME/$PATH to expand when .profile is sourced, not during install.
    local profile_path_line='export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
    if [[ ! -f "$user_profile" ]]; then
        # Create new .profile
        {
            echo "# ~/.profile: executed by bash for login shells"
            echo ""
            echo "# User binary paths"
            echo "$profile_path_line"
        } > "$user_profile"
        $SUDO chown "$TARGET_USER:$TARGET_USER" "$user_profile"
    elif grep -Fxq "$legacy_profile_path_line" "$user_profile" 2>/dev/null; then
        sed -i "s|^$(profile_path_sed_literal "$legacy_profile_path_line")$|$profile_path_line|" "$user_profile"
    elif ! profile_path_has_fragment "$user_profile" '.local/bin' || \
         ! profile_path_has_fragment "$user_profile" '.atuin/bin'; then
        # Append to existing .profile
        {
            echo ""
            echo "# Added by ACFS - user binary paths"
            echo "$profile_path_line"
        } >> "$user_profile"
    fi
    # Ensure correct ownership (handles edge case where file was created by root)
    [[ -f "$user_profile" ]] && $SUDO chown "$TARGET_USER:$TARGET_USER" "$user_profile" 2>/dev/null || true

    # zsh login shells do not read ~/.profile, so mirror the login PATH there.
    if [[ ! -f "$user_zprofile" ]]; then
        {
            echo "# ~/.zprofile: executed by zsh for login shells"
            echo ""
            echo "# User binary paths"
            echo "$profile_path_line"
        } > "$user_zprofile"
        $SUDO chown "$TARGET_USER:$TARGET_USER" "$user_zprofile"
    elif grep -Fxq "$legacy_profile_path_line" "$user_zprofile" 2>/dev/null; then
        sed -i "s|^$(profile_path_sed_literal "$legacy_profile_path_line")$|$profile_path_line|" "$user_zprofile"
    elif ! profile_path_has_fragment "$user_zprofile" '.local/bin' || \
         ! profile_path_has_fragment "$user_zprofile" '.atuin/bin'; then
        {
            echo ""
            echo "# Added by ACFS - user binary paths"
            echo "$profile_path_line"
        } >> "$user_zprofile"
    fi
    [[ -f "$user_zprofile" ]] && $SUDO chown "$TARGET_USER:$TARGET_USER" "$user_zprofile" 2>/dev/null || true

}

# ============================================================
# Phase 4: CLI tools
# ============================================================
install_github_cli() {
    # GitHub CLI (gh) is a core tool for ACFS workflows (PRs, auth, issues).
    # Prefer distro apt; fall back to the official GitHub CLI apt repo if needed.

    if binary_installed "gh"; then
        return 0
    fi

    log_detail "Installing GitHub CLI (gh)"

    # First try default apt repos (often available on Ubuntu 24.04+/25.x).
    if $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y gh >/dev/null 2>&1; then
        return 0
    fi

    # Fallback: add official GitHub CLI apt repo and retry.
    log_detail "gh not available in default apt repos; adding GitHub CLI apt repo"

    if ! $SUDO mkdir -p /etc/apt/keyrings; then
        return 1
    fi
    if ! acfs_curl https://cli.github.com/packages/githubcli-archive-keyring.gpg | \
        $SUDO dd of=/etc/apt/keyrings/githubcli-archive-keyring.gpg status=none 2>/dev/null; then
        return 1
    fi
    $SUDO chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg 2>/dev/null || true

    local arch
    arch="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
    if ! echo "deb [arch=$arch signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | \
        $SUDO tee /etc/apt/sources.list.d/github-cli.list > /dev/null; then
        return 1
    fi

    $SUDO apt-get -o DPkg::Lock::Timeout=600 update -y >/dev/null 2>&1 || true
    if ! $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y gh >/dev/null 2>&1; then
        return 1
    fi
    return 0
}

install_cli_tools() {
    set_phase "cli_tools" "CLI Tools"
    log_step "4/9" "Installing CLI tools..."

    # Keep category failures independent, and apply the same resolved plan to
    # generated and authored paths (including Arch's pacman installers).
    local cli_phase_rc=0
    if acfs_use_generated_category "cli"; then
        log_detail "Using generated installers for cli (phase 5)"
        acfs_run_generated_category_phase "cli" "5" || cli_phase_rc=1
    elif acfs_legacy_module_selected "cli.modern"; then
        install_cli_tools_legacy_modern || cli_phase_rc=1
    fi

    if acfs_use_generated_category "network"; then
        log_detail "Using generated installers for network (phase 5)"
        acfs_run_generated_category_phase "network" "5" || cli_phase_rc=1
    elif acfs_legacy_module_selected "network.tailscale"; then
        if acfs_should_skip_module "network.tailscale"; then
            log_detail "Tailscale already installed"
        else
            log_detail "Installing Tailscale..."
            if acfs_try_module_step "network.tailscale" "Installing Tailscale" install_tailscale; then
                log_success "Tailscale installed"
            else
                log_warn "Tailscale installation failed (continuing with the remaining phases)"
                if acfs_legacy_module_is_required "network.tailscale"; then
                    cli_phase_rc=1
                fi
            fi
        fi
    fi
    if ! acfs_use_generated_category "network"; then
        acfs_run_manifest_module "network.ssh_keepalive" "Configuring SSH keepalive" || true
    fi

    if acfs_use_generated_category "tools"; then
        log_detail "Using generated installers for tools (phase 5)"
        acfs_run_generated_category_phase "tools" "5" || cli_phase_rc=1
    else
        if acfs_legacy_module_selected "tools.lazygit"; then
            install_cli_tools_legacy_lazygit || cli_phase_rc=1
        fi
        if acfs_legacy_module_selected "tools.lazydocker"; then
            install_cli_tools_legacy_lazydocker || cli_phase_rc=1
        fi
    fi

    if [[ "$cli_phase_rc" -ne 0 ]]; then
        log_warn "CLI tools phase finished with module failures (see summary); the phase will be retried on resume"
        return 1
    fi
    log_success "CLI tools installed"
}

install_optional_apt_packages() {
    # Ubuntu's package names: dust is du-dust, and Docker Compose is
    # docker-compose-v2 (docker-compose-plugin exists only in Docker's repository).
    local -a wanted=(lsd eza bat fd-find btop du-dust neovim htop tree ncdu httpie entr mtr pv cosign)
    # docker.io would replace a Docker from Docker's repository; keep that one.
    # (dpkg -s also succeeds for a docker.io that was removed but not purged.)
    if ! command_exists docker || [[ "$(dpkg-query -W -f='${db:Status-Status}' docker.io 2>/dev/null)" == "installed" ]]; then
        wanted+=(docker.io docker-compose-v2)
    fi

    # One name this release doesn't have fails the whole batch, so leave those
    # out first (24.04 has no du-dust or cosign, for example).
    local pkg=""
    local -a available=()
    for pkg in "${wanted[@]}"; do
        if apt-cache show "$pkg" >/dev/null 2>&1; then
            available+=("$pkg")
        else
            log_detail "$pkg not available (optional)"
        fi
    done
    [[ ${#available[@]} -gt 0 ]] || return 0

    if ! $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y "${available[@]}" >/dev/null 2>&1; then
        # Fallback: some packages failed, install individually to get what we can
        log_detail "Batch install failed, trying packages individually"
        for pkg in "${available[@]}"; do
            $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y "$pkg" >/dev/null 2>&1 || log_detail "$pkg could not be installed (optional)"
        done
    fi
}

install_cli_tools_legacy_modern() {
    # Install gum if not already installed (install_gum_early may have skipped
    # if curl/gpg weren't available at that point)
    if binary_installed "gum"; then
        log_detail "gum already installed"
    elif [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        log_detail "Installing gum for glamorous shell scripts"
        try_step_optional "Installing optional gum" acfs_arch_pkg_install gum || true
        if binary_installed "gum"; then
            HAS_GUM=true
            log_success "gum installed - enhanced UI now available"
        else
            log_detail "gum installation failed (optional, continuing)"
        fi
    else
        log_detail "Installing gum for glamorous shell scripts"
        try_step_optional "Creating apt keyrings directory" $SUDO mkdir -p /etc/apt/keyrings || true
        try_step_optional "Adding Charm apt key" try_step_eval "Adding Charm apt key" "set -o pipefail; if curl --help all 2>/dev/null | grep -q -- '--proto'; then curl --proto '=https' --proto-redir '=https' -fsSL https://repo.charm.sh/apt/gpg.key; else curl -fsSL https://repo.charm.sh/apt/gpg.key; fi | $SUDO gpg --batch --yes --dearmor -o /etc/apt/keyrings/charm.gpg 2>/dev/null" || true
        try_step_optional "Adding Charm apt repo" try_step_eval "Adding Charm apt repo" "printf 'Types: deb\nURIs: https://repo.charm.sh/apt/\nSuites: *\nComponents: *\nSigned-By: /etc/apt/keyrings/charm.gpg\n' | $SUDO tee /etc/apt/sources.list.d/charm.sources > /dev/null" || true
        try_step_optional "Updating apt cache" $SUDO apt-get -o DPkg::Lock::Timeout=600 update -y || true
        if try_step_optional "Installing gum" $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y gum 2>/dev/null; then
            HAS_GUM=true
            log_success "gum installed - enhanced UI now available"
        else
            log_detail "gum installation failed (optional, continuing)"
        fi
    fi


    # Required CLI packages. Arch-family installs gh/gum straight from pacman;
    # Ubuntu uses the batch below plus the dedicated GitHub CLI installer.
    if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        # sqlite provides the headers/libs utils.caut needs at link time
        # (rusqlite without the bundled feature); Arch ships them in the
        # main sqlite package (#372).
        local -a arch_required_pkgs=(ripgrep tmux fzf direnv jq git-lfs lsof bind strace rsync zstd gum github-cli minisign sqlite)
        # openbsd-netcat conflicts with gnu-netcat; only add it when no `nc`
        # provider is present so an existing choice never aborts the batch.
        if ! command_exists nc; then
            arch_required_pkgs+=(openbsd-netcat)
        fi
        log_detail "Installing required pacman packages"
        if ! try_step_optional "Installing required CLI package batch" acfs_arch_pkg_install "${arch_required_pkgs[@]}"; then
            # One bad package (conflict, mirror glitch) must not abort the
            # whole CLI-tools phase; retry individually and only fail if a
            # truly required binary is still missing afterwards.
            log_detail "Batch install failed, trying packages individually"
            try_step_optional "Retrying CLI packages individually" acfs_arch_pkg_install_each "${arch_required_pkgs[@]}" || true
        fi
        # A successful alternative must satisfy the complete required tool
        # set. The former five-binary check missed direnv, git-lfs, and others.
        try_step "Verifying required CLI tools" acfs_verify_module "cli.modern" || return 1
        local req_bin=""
        for req_bin in rg tmux fzf direnv jq git-lfs lsof dig strace rsync zstd gum gh minisign sqlite3 nc; do
            if ! binary_installed "$req_bin"; then
                log_error "Required tool '$req_bin' could not be installed via pacman"
                return 1
            fi
        done
    else
        log_detail "Installing required apt packages"
        # libsqlite3-dev: utils.caut links the system libsqlite3 (rusqlite
        # without the bundled feature), so the dev package must exist before
        # its cargo build (#372).
        try_step "Installing required apt packages" $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y ripgrep tmux fzf direnv jq git-lfs lsof dnsutils netcat-openbsd strace rsync zstd libsqlite3-dev || return 1
        # Not in the batch: Ubuntu 22.04 has no minisign package, and one
        # unknown name stops the whole batch. Only the Agent Mail and CAAM
        # installers need it, so without it the rest still gets installed.
        # shellcheck disable=SC2016  # $1 belongs to the child shell.
        if ! binary_installed minisign && ! try_step "Installing minisign" $SUDO env DEBIAN_FRONTEND=noninteractive \
            bash -p -c 'source "$1" && acfs_apt_module_install cli.modern.minisign' acfs-minisign "$ACFS_LIB_DIR/apt_modules.sh"; then
            ACFS_MODULE_FAILURES+=("cli.modern (minisign could not be installed; Agent Mail and CAAM need it)")
        fi
    fi

    # GitHub CLI (gh)
    local gh_bin=""
    gh_bin="$(binary_path gh 2>/dev/null || true)"
    if [[ -n "$gh_bin" ]]; then
        log_detail "gh already installed ($("$gh_bin" --version 2>/dev/null | head -1 || echo 'gh'))"
    elif [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        # gh came from the required pacman batch above; fail loudly if absent.
        if binary_installed "gh"; then
            log_success "gh installed"
        else
            log_fatal "Failed to install GitHub CLI (gh)"
        fi
    else
        if try_step "Installing GitHub CLI" install_github_cli; then
            log_success "gh installed"
        else
            log_fatal "Failed to install GitHub CLI (gh)"
        fi
    fi

    # Git LFS setup (best-effort: installs hooks config for the target user)
    if command_exists git-lfs; then
        log_detail "Configuring git-lfs for $TARGET_USER"
        try_step_optional "Configuring git-lfs" run_as_target git lfs install --skip-repo || true
    fi

    # Install optional packages - batch install for speed (14→1 package-manager calls)
    if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        local -a arch_optional_pkgs=(lsd eza bat fd btop dust neovim htop tree ncdu httpie entr mtr pv docker docker-compose cosign)
        log_detail "Installing optional pacman packages"
        try_step_optional "Installing optional CLI packages" acfs_arch_pkg_install "${arch_optional_pkgs[@]}" || {
            log_detail "Batch install failed, trying packages individually"
            local pkg=""
            for pkg in "${arch_optional_pkgs[@]}"; do
                try_step_optional "Installing optional $pkg" acfs_arch_pkg_install "$pkg" >/dev/null 2>&1 || log_detail "$pkg not available (optional)"
            done
        }
        # pacman never starts services (unlike docker.io's apt postinst), so
        # an installed-but-dead docker would make `docker ps` and lazydocker
        # fail until the user enables it by hand.
        if pacman -Qq docker &>/dev/null && command_exists systemctl && [[ -d /run/systemd/system ]]; then
            try_step_optional "Enabling Docker service" $SUDO systemctl enable --now docker.service || log_warn "Docker installed but its service could not be started (optional)"
        fi
    else
        log_detail "Installing optional apt packages"
        install_optional_apt_packages
    fi

    # Docker belongs to cli.modern; selecting another phase-5 tool must not
    # install the daemon or grant the target account Docker group privileges.
    if getent group docker &>/dev/null; then
        try_step_optional "Adding $TARGET_USER to docker group" $SUDO usermod -aG docker "$TARGET_USER" || true
    else
        log_detail "Docker group not found, skipping group membership"
    fi
}

install_cli_tools_legacy_lazygit() {
    # Robust lazygit install (apt or binary fallback)
    if ! binary_installed "lazygit"; then
        log_detail "Installing lazygit..."
        local pm_installed=false
        if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
            # pacman first; pinned-tarball fallback below if it fails.
            try_step_optional "Installing lazygit package" acfs_arch_pkg_install lazygit >/dev/null 2>&1 && pm_installed=true
        elif $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y lazygit >/dev/null 2>&1; then
            pm_installed=true
        fi
        if [[ "$pm_installed" != "true" ]]; then
            local arch=""
            case "$(uname -m)" in
                x86_64) arch="x86_64" ;;
                aarch64|arm64) arch="arm64" ;;
            esac
            if [[ -n "$arch" ]]; then
                local lg_ver="0.44.1"
                local lg_url="https://github.com/jesseduffield/lazygit/releases/download/v${lg_ver}/lazygit_${lg_ver}_Linux_${arch}.tar.gz"
                local lg_sha256=""
                case "$arch" in
                    x86_64) lg_sha256="84682f4ad5a449d0a3ffbc8332200fe8651aee9dd91dcd8d87197ba6c2450dbc" ;;
                    arm64) lg_sha256="26a435f47b691325c086dad2f84daa6556df5af8efc52b6ed624fa657605c976" ;;
                esac
                local lg_tmp=""
                local mktemp_bin=""
                mktemp_bin="$(acfs_early_system_binary_path mktemp 2>/dev/null || true)"
                if [[ -n "$mktemp_bin" ]]; then
                    lg_tmp="$("$mktemp_bin" "${TMPDIR:-/tmp}/acfs-lazygit.XXXXXX" 2>/dev/null)" || lg_tmp=""
                fi
                if [[ -n "$lg_tmp" ]]; then
                    if acfs_download_file_and_verify_sha256 "$lg_url" "$lg_tmp" "$lg_sha256" "lazygit ${lg_ver} (${arch})"; then
                        if $SUDO tar -xzf "$lg_tmp" -C /usr/local/bin --no-same-owner --no-same-permissions lazygit 2>/dev/null; then
                            $SUDO chmod 0755 /usr/local/bin/lazygit 2>/dev/null || true
                            if binary_installed "lazygit"; then
                                log_detail "lazygit installed from GitHub release"
                            else
                                log_warn "lazygit: extracted but binary not found in PATH (skipping)"
                            fi
                        else
                            log_warn "lazygit: failed to extract tarball (skipping)"
                        fi
                    fi
                    rm -f "$lg_tmp" 2>/dev/null || true
                fi
            fi
        fi
    fi

}

install_cli_tools_legacy_lazydocker() {
    # Try pacman independently of cli.modern; lazydocker is its own module.
    if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]] && ! binary_installed "lazydocker"; then
        try_step_optional "Installing lazydocker package" acfs_arch_pkg_install lazydocker || true
    fi

    # Robust lazydocker install (binary fallback)
    if ! binary_installed "lazydocker"; then
        log_detail "Installing lazydocker..."
        local arch=""
        case "$(uname -m)" in
            x86_64) arch="x86_64" ;;
            aarch64|arm64) arch="arm64" ;;
        esac
        if [[ -n "$arch" ]]; then
            local ld_ver="0.23.3"
            local ld_url="https://github.com/jesseduffield/lazydocker/releases/download/v${ld_ver}/lazydocker_${ld_ver}_Linux_${arch}.tar.gz"
            local ld_sha256=""
            case "$arch" in
                x86_64) ld_sha256="1f3c7037326973b85cb85447b2574595103185f8ed067b605dd43cc201bc8786" ;;
                arm64) ld_sha256="ae7bed0309289396d396b8502b2d78d153a4f8ce8add042f655332241e7eac31" ;;
            esac
            local ld_tmp=""
            local mktemp_bin=""
            mktemp_bin="$(acfs_early_system_binary_path mktemp 2>/dev/null || true)"
            if [[ -n "$mktemp_bin" ]]; then
                ld_tmp="$("$mktemp_bin" "${TMPDIR:-/tmp}/acfs-lazydocker.XXXXXX" 2>/dev/null)" || ld_tmp=""
            fi
            if [[ -n "$ld_tmp" ]]; then
                if acfs_download_file_and_verify_sha256 "$ld_url" "$ld_tmp" "$ld_sha256" "lazydocker ${ld_ver} (${arch})"; then
                    if $SUDO tar -xzf "$ld_tmp" -C /usr/local/bin --no-same-owner --no-same-permissions lazydocker 2>/dev/null; then
                        $SUDO chmod 0755 /usr/local/bin/lazydocker 2>/dev/null || true
                        if binary_installed "lazydocker"; then
                            log_detail "lazydocker installed from GitHub release"
                        else
                            log_warn "lazydocker: extracted but binary not found in PATH (skipping)"
                        fi
                    else
                        log_warn "lazydocker: failed to extract tarball (skipping)"
                    fi
                fi
                rm -f "$ld_tmp" 2>/dev/null || true
            fi
        fi
    fi

}

# ============================================================
# Phase 5: Language runtimes
# ============================================================
_target_has_nvm_node() {
    local node_path=""

    while IFS= read -r node_path; do
        [[ -x "$node_path" ]] && return 0
    done < <(compgen -G "$TARGET_HOME/.nvm/versions/node/*/bin/node")
    # nvm 0.40+ may live in $HOME/.config/nvm when NVM_DIR was preset in the
    # login environment (e.g. mise/omarchy dotfiles on Arch-family systems).
    while IFS= read -r node_path; do
        [[ -x "$node_path" ]] && return 0
    done < <(compgen -G "$TARGET_HOME/.config/nvm/versions/node/*/bin/node")

    return 1
}

_target_latest_nvm_node_bin() {
    local node_path=""

    while IFS= read -r node_path; do
        if [[ -x "$node_path" ]]; then
            printf '%s\n' "${node_path%/node}"
            return 0
        fi
    # Newest final release first, prereleases (v27.0.0-alpha.1) last.
    done < <(compgen -G "$TARGET_HOME/.nvm/versions/node/*/bin/node" | sort -Vr \
        | awk '/\/v[0-9.]+\/bin\/node$/ {print; next} {rest = rest $0 "\n"} END {printf "%s", rest}')
    while IFS= read -r node_path; do
        if [[ -x "$node_path" ]]; then
            printf '%s\n' "${node_path%/node}"
            return 0
        fi
    done < <(compgen -G "$TARGET_HOME/.config/nvm/versions/node/*/bin/node" | sort -Vr \
        | awk '/\/v[0-9.]+\/bin\/node$/ {print; next} {rest = rest $0 "\n"} END {printf "%s", rest}')

    return 1
}

_ensure_target_nvm_node() {
    local existing_node_bin=""
    if _target_has_nvm_node \
        && existing_node_bin="$(_target_latest_nvm_node_bin 2>/dev/null)" \
        && acfs_run_verification_command target_user "$existing_node_bin/node" --version >/dev/null 2>&1; then
        log_detail "nvm + Node.js already installed"
        return 0
    fi

    log_detail "Installing nvm + latest Node.js for $TARGET_USER"
    try_step "Installing nvm" acfs_run_verified_upstream_script_as_target "nvm" "bash" || return 1
    # nvm refuses to run with an npm prefix configured (exit 11) even when Node
    # itself installed fine (#351): strip the prefix env vars for the nvm call,
    # and on failure verify the installed node binary before failing the phase.
    local nvm_rc=0
    # This attempt has a verified fallback below. A nonzero nvm exit after a
    # working Node installation must not leave a required-step failure behind.
    try_step_optional "Installing Node.js via nvm" run_as_target env -u NPM_CONFIG_PREFIX -u npm_config_prefix bash -c '
        set -euo pipefail
        unset NPM_CONFIG_PREFIX npm_config_prefix
        export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
        if [[ ! -s "$NVM_DIR/nvm.sh" && -s "$HOME/.config/nvm/nvm.sh" ]]; then
            # nvm 0.40+ installs to $HOME/.config/nvm when NVM_DIR was preset
            # in the login environment (e.g. by mise/omarchy dotfiles).
            export NVM_DIR="$HOME/.config/nvm"
        fi
        if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
            echo "nvm.sh not found at $NVM_DIR/nvm.sh" >&2
            exit 1
        fi
        . "$NVM_DIR/nvm.sh"
        # "nvm install node" takes the newest entry nodejs.org lists, and that
        # can be a prerelease (v27.0.0-alpha.*). Take the newest final release.
        node_version="$(set +u; nvm ls-remote --no-colors | sed -nE "s/^(->)? *(v[0-9]+[.][0-9]+[.][0-9]+)( .*)?$/\2/p" | tail -n 1)"
        if [[ -z "$node_version" ]]; then
            echo "nvm lists no final Node.js release" >&2
            exit 1
        fi
        nvm install "$node_version"
        nvm alias default node
    ' || nvm_rc=$?

    if (( nvm_rc != 0 )); then
        # nvm can exit nonzero (notably 11 on npm-prefix detection) after Node
        # was already installed correctly. Trust a working node binary.
        local node_bin_dir=""
        if node_bin_dir="$(_target_latest_nvm_node_bin 2>/dev/null)" \
            && acfs_run_verification_command target_user "$node_bin_dir/node" --version >/dev/null 2>&1; then
            log_warn "nvm exited with status $nvm_rc but Node.js at $node_bin_dir/node works; continuing (#351)"
            return 0
        fi
        return 1
    fi

    _target_has_nvm_node
}

install_languages_legacy_lang() {
    local lang_rc=0

    # These runtimes are independent. Keep installing the others after a
    # failure, but retain every required failure for the summary and resume.
    # Bun (install as target user)
    local bun_bin="$TARGET_HOME/.bun/bin/bun"
    if acfs_legacy_module_selected "lang.bun" && ! acfs_should_skip_module "lang.bun"; then
        log_detail "Installing Bun for $TARGET_USER"
        try_step "Installing Bun" acfs_run_verified_upstream_script_as_target "bun" "bash" || {
            ACFS_MODULE_FAILURES+=("lang.bun (${ACFS_LAST_MODULE_FAILURE_REASON:-installation failed})")
            ACFS_LAST_MODULE_FAILURE_REASON=""
            lang_rc=1
        }
    fi

    # NOTE: node→bun symlink REMOVED (bug #145). The symlink shadowed real Node.js
    # from nvm and broke TypeScript builds. Bun already handles #!/usr/bin/env node
    # shebangs natively when running .js files via bun, so the symlink was unnecessary.

    # Rust nightly (install as target user)
    # We use nightly for latest features and to install tools like dust/lsd
    local cargo_bin="$TARGET_HOME/.cargo/bin/cargo"
    if acfs_legacy_module_selected "lang.rust" && ! acfs_should_skip_module "lang.rust"; then
        log_detail "Installing Rust nightly for $TARGET_USER"
        try_step "Installing Rust nightly" acfs_run_verified_upstream_script_as_target "rust" "sh" -y --default-toolchain nightly || {
            ACFS_MODULE_FAILURES+=("lang.rust (${ACFS_LAST_MODULE_FAILURE_REASON:-installation failed})")
            ACFS_LAST_MODULE_FAILURE_REASON=""
            lang_rc=1
        }
    fi

    # Go (system-wide)
    if acfs_legacy_module_selected "lang.go" && ! acfs_should_skip_module "lang.go"; then
        log_detail "Installing Go"
        local go_rc=0
        if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
            try_step "Installing Go (pacman)" acfs_arch_pkg_install go || go_rc=1
        else
            try_step "Installing Go" $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y golang-go || go_rc=1
        fi
        if [[ "$go_rc" -ne 0 ]]; then
            ACFS_MODULE_FAILURES+=("lang.go (package installation failed)")
            lang_rc=1
        fi
    fi

    # uv (install as target user)
    if ! acfs_legacy_module_selected "lang.uv"; then
        log_detail "Skipping uv (not selected)"
    elif acfs_should_skip_module "lang.uv"; then
        log_detail "uv already installed"
    else
        log_detail "Installing uv for $TARGET_USER"
        try_step "Installing uv" acfs_run_verified_upstream_script_as_target "uv" "sh" || {
            ACFS_MODULE_FAILURES+=("lang.uv (${ACFS_LAST_MODULE_FAILURE_REASON:-installation failed})")
            ACFS_LAST_MODULE_FAILURE_REASON=""
            lang_rc=1
        }
    fi

    if acfs_legacy_module_selected "lang.nvm"; then
        _ensure_target_nvm_node || {
            ACFS_MODULE_FAILURES+=("lang.nvm (${ACFS_LAST_MODULE_FAILURE_REASON:-Node.js installation failed})")
            ACFS_LAST_MODULE_FAILURE_REASON=""
            lang_rc=1
        }
    fi

    return "$lang_rc"
}

install_languages_legacy_tools() {
    local cargo_bin="$TARGET_HOME/.cargo/bin/cargo"
    local tools_rc=0

    # Helper to install cargo tools with fallback
    _cargo_install() {
        local tool="$1"
        local bin_name="${2:-$1}"
        if [[ ! -x "$TARGET_HOME/.cargo/bin/$bin_name" ]]; then
            if [[ -x "$cargo_bin" ]]; then
                log_detail "Installing $tool via cargo"
                if try_step_optional "Installing $tool via cargo" run_as_target "$cargo_bin" install "$tool" --locked 2>/dev/null || \
                   try_step_optional "Installing $tool via cargo (no --locked)" run_as_target "$cargo_bin" install "$tool"; then
                    log_success "$tool installed"
                else
                    log_warn "Failed to install $tool (optional)"
                fi
            fi
        fi
    }

    # ast-grep (sg) - required by UBS for syntax-aware scanning
    if acfs_legacy_module_selected "tools.ast_grep" && ! acfs_should_skip_module "tools.ast_grep"; then
        # The reviewed ready-made release takes seconds. Cargo compiles for many
        # minutes, so it only steps in when that release cannot be used.
        local -a ast_grep_release=()
        if acfs_ast_grep_release ast_grep_release \
            && try_step_optional "Installing ast-grep ${ast_grep_release[0]}" \
                run_as_target bash -c "$(acfs_ast_grep_install_program)" acfs-ast-grep \
                "$TARGET_HOME/.cargo/bin" "${ast_grep_release[@]}"; then
            log_success "ast-grep installed"
        elif [[ -x "$cargo_bin" ]]; then
            log_detail "Compiling ast-grep (sg) with Cargo; this can take many minutes"
            if try_step "Installing ast-grep via cargo" run_as_target "$cargo_bin" install ast-grep --locked --force; then
                log_success "ast-grep installed"
            else
                # A from-source Rust build on a small VPS can OOM; that must
                # not abort the whole install (agents, cloud, stack, finalize)
                # — record it and move on. UBS degrades without sg; it does
                # not fail.
                log_error "Failed to install ast-grep (sg); continuing (recorded as a module failure)"
                ACFS_MODULE_FAILURES+=("tools.ast_grep (cargo install failed)")
                tools_rc=1
            fi
        else
            log_error "Cargo not found at $cargo_bin (cannot install ast-grep); continuing"
            ACFS_MODULE_FAILURES+=("tools.ast_grep (cargo unavailable)")
            tools_rc=1
        fi
    fi

    # These tools belong to cli.modern. A selection limited to language
    # runtimes or another tool must not build unrelated CLI tools.
    if acfs_legacy_module_selected "cli.modern"; then
        # Cargo only fills in what the system packages didn't provide, such as
        # dust on Ubuntu 24.04. Compiling a packaged tool as well takes many
        # minutes, and updates maintain the packages, not these builds.
        # Batch downloads the index once and allows parallel compilation.
        local cargo_tools_needed=()
        local tool="" bin_name="" renamed="" packaged_path=""
        local -A cargo_bin_map=(
            ["du-dust"]="dust"
            ["lsd"]="lsd"
            ["bat"]="bat"
            ["fd-find"]="fd"
            ["ripgrep"]="rg"
        )

        for tool in du-dust lsd bat fd-find ripgrep; do
            bin_name="${cargo_bin_map[$tool]}"
            if [[ -x "$TARGET_HOME/.cargo/bin/$bin_name" ]] || acfs_early_system_binary_path "$bin_name" >/dev/null 2>&1; then
                continue
            fi
            # Debian and Ubuntu rename these two. Scripts and agents, which
            # don't see the aliases in acfs.zshrc, expect the usual names.
            case "$bin_name" in
                bat) renamed="batcat" ;;
                fd) renamed="fdfind" ;;
                *) renamed="" ;;
            esac
            if [[ -n "$renamed" ]] && packaged_path="$(acfs_early_system_binary_path "$renamed" 2>/dev/null)"; then
                if [[ ! -e "$ACFS_BIN_DIR/$bin_name" && ! -L "$ACFS_BIN_DIR/$bin_name" ]]; then
                    try_step_optional "Linking $bin_name to $packaged_path" acfs_link_primary_bin_command "$packaged_path" "$bin_name" \
                        || log_warn "Could not link $bin_name; use $renamed"
                fi
                continue
            fi
            cargo_tools_needed+=("$tool")
        done

        # Batch install if there are tools to install
        if [[ ${#cargo_tools_needed[@]} -gt 0 ]] && [[ -x "$cargo_bin" ]]; then
            log_detail "Batch installing ${#cargo_tools_needed[@]} cargo tools: ${cargo_tools_needed[*]}"
            if try_step_optional "Batch installing cargo tools" run_as_target "$cargo_bin" install "${cargo_tools_needed[@]}" --locked 2>/dev/null || \
               try_step_optional "Batch installing cargo tools (no --locked)" run_as_target "$cargo_bin" install "${cargo_tools_needed[@]}"; then
                log_success "Cargo tools batch installed: ${cargo_tools_needed[*]}"
            else
                # Fallback: install individually if batch fails
                log_warn "Batch install failed, falling back to individual installs"
                for tool in "${cargo_tools_needed[@]}"; do
                    _cargo_install "$tool" "${cargo_bin_map[$tool]}"
                done
            fi
        fi
    fi

    # Atuin (install as target user)
    # Check both the data directory and the binary location
    if ! acfs_legacy_module_selected "tools.atuin"; then
        log_detail "Skipping Atuin (not selected)"
    elif acfs_should_skip_module "tools.atuin"; then
        log_detail "Atuin already installed"
    else
        log_detail "Installing Atuin for $TARGET_USER"
        try_step "Installing Atuin" acfs_run_verified_upstream_script_as_target_with_env "atuin" "sh" "ATUIN_NO_MODIFY_PATH=1" || {
            ACFS_MODULE_FAILURES+=("tools.atuin (${ACFS_LAST_MODULE_FAILURE_REASON:-installation failed})")
            ACFS_LAST_MODULE_FAILURE_REASON=""
            tools_rc=1
        }
    fi

    if acfs_legacy_module_selected "tools.atuin" && [[ -x "$TARGET_HOME/.atuin/bin/atuin" ]]; then
        if run_as_target bash -c '
            set -euo pipefail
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
        ' >/dev/null 2>&1; then
            log_detail "Atuin guard wrapper installed in $ACFS_BIN_DIR and ~/.local/bin"
        else
            log_detail "Skipping Atuin guard wrapper installation for $ACFS_BIN_DIR"
        fi
    fi

    # Zoxide - prefer apt to avoid GitHub API rate limits in CI
    # Check multiple possible locations
    if ! acfs_legacy_module_selected "tools.zoxide"; then
        log_detail "Skipping Zoxide (not selected)"
    elif acfs_should_skip_module "tools.zoxide"; then
        log_detail "Zoxide already installed"
    else
        log_detail "Installing Zoxide for $TARGET_USER"
        # Prefer the distro package (avoids GitHub API rate limits), fall back
        # to the verified upstream script if the package is unavailable or
        # cannot be installed. A successful fallback resolves this module only;
        # it must not hide an earlier Atuin or ast-grep failure (#503).
        local zoxide_installed=false
        if [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
            if try_step_optional "Installing Zoxide (pacman)" acfs_arch_pkg_install zoxide; then
                zoxide_installed=true
            else
                log_detail "pacman install failed, falling back to upstream script"
            fi
        elif apt-cache show zoxide &>/dev/null; then
            if try_step_optional "Installing Zoxide (apt)" $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y zoxide; then
                zoxide_installed=true
            else
                log_detail "apt install failed, falling back to upstream script"
            fi
        fi
        if [[ "$zoxide_installed" != true ]]; then
            try_step "Installing Zoxide (upstream)" acfs_run_verified_upstream_script_as_target "zoxide" "sh" || {
                ACFS_MODULE_FAILURES+=("tools.zoxide (${ACFS_LAST_MODULE_FAILURE_REASON:-installation failed})")
                ACFS_LAST_MODULE_FAILURE_REASON=""
                tools_rc=1
            }
        fi
    fi

    return "$tools_rc"
}

install_languages() {
    set_phase "languages" "Language Runtimes"
    log_step "5/9" "Installing language runtimes..."

    local ran_any=false
    local lang_phase_rc=0

    if acfs_use_generated_category "lang"; then
        log_detail "Using generated installers for lang (phase 6)"
        acfs_run_generated_category_phase "lang" "6" || lang_phase_rc=1
        ran_any=true
    else
        # A lang failure (e.g. an nvm/Node hiccup, #351) must not prevent the
        # independent tool modules below from installing; record and continue.
        install_languages_legacy_lang || lang_phase_rc=1
        ran_any=true
    fi

    if acfs_use_generated_category "tools"; then
        log_detail "Using generated installers for tools (phase 6)"
        acfs_run_generated_category_phase "tools" "6" || lang_phase_rc=1
        ran_any=true
    else
        install_languages_legacy_tools || lang_phase_rc=1
        ran_any=true
    fi

    if [[ "$ran_any" != "true" ]]; then
        log_warn "No language/tool modules selected"
    fi

    if [[ "$lang_phase_rc" -ne 0 ]]; then
        log_warn "Language phase finished with module failures (see summary); the phase will be retried on resume"
        return 1
    fi
    log_success "Language runtimes installed"
}

# ============================================================
# Phase 6: Coding agents
# ============================================================
install_agy_locked_launchers() {
    local source_asset=""
    local selected_source_root=""
    local trusted_source_root="${ACFS_TRUSTED_INTERNAL_SOURCE_ROOT:-}"
    local expected_source_sha=""
    local actual_source_sha=""
    local agy_marker_rc=1
    local grep_bin=""

    if [[ -n "${ACFS_BOOTSTRAP_DIR:-}" ]]; then
        selected_source_root="$ACFS_BOOTSTRAP_DIR"
    else
        selected_source_root="${SCRIPT_DIR:-}"
    fi
    source_asset="$trusted_source_root/scripts/lib/agy_locked.py"
    expected_source_sha="${ACFS_INTERNAL_CHECKSUMS[scripts/lib/agy_locked.py]:-}"

    if [[ -z "$trusted_source_root" ]] \
        || [[ "$trusted_source_root" != /* ]] \
        || [[ "$trusted_source_root" == "/" ]] \
        || [[ ! -d "$trusted_source_root" ]] \
        || [[ -L "$trusted_source_root" ]] \
        || [[ "$selected_source_root" != "$trusted_source_root" ]] \
        || [[ "${ACFS_LIB_DIR:-}" != "$trusted_source_root/scripts/lib" ]] \
        || [[ ! -f "$source_asset" ]] \
        || [[ -L "$source_asset" ]] \
        || [[ ! "$expected_source_sha" =~ ^[0-9a-f]{64}$ ]]; then
        log_error "Antigravity locked launcher asset is missing or unsafe in the verified ACFS source: $source_asset"
        return 1
    fi

    actual_source_sha="$(acfs_calculate_file_sha256 "$source_asset" 2>/dev/null || true)"
    if [[ "$actual_source_sha" != "$expected_source_sha" ]]; then
        log_error "Antigravity locked launcher asset changed after source verification: $source_asset"
        return 1
    fi

    acfs_ensure_primary_bin_dir || return 1

    grep_bin="$(acfs_early_system_binary_path grep 2>/dev/null || true)"
    if [[ -z "$grep_bin" ]]; then
        log_error "Trusted grep is required to identify the Antigravity launcher"
        return 1
    fi

    if [[ -L "$ACFS_BIN_DIR/agy-real" ]] \
        || { [[ -e "$ACFS_BIN_DIR/agy-real" ]] && [[ ! -f "$ACFS_BIN_DIR/agy-real" ]]; }; then
        log_error "Refusing unsafe real Antigravity path: $ACFS_BIN_DIR/agy-real"
        return 1
    fi
    if [[ -L "$ACFS_BIN_DIR/agy" ]] \
        || { [[ -e "$ACFS_BIN_DIR/agy" ]] && [[ ! -f "$ACFS_BIN_DIR/agy" ]]; }; then
        log_error "Refusing unsafe Antigravity launcher path: $ACFS_BIN_DIR/agy"
        return 1
    fi

    if [[ -f "$ACFS_BIN_DIR/agy" ]]; then
        if "$grep_bin" -aFq 'Launch Antigravity CLI with ACFS pinned defaults' "$ACFS_BIN_DIR/agy"; then
            agy_marker_rc=0
        else
            agy_marker_rc=$?
        fi
        case "$agy_marker_rc" in
            0) ;;
            1)
                try_step "Relocating real agy binary" $SUDO mv -f "$ACFS_BIN_DIR/agy" "$ACFS_BIN_DIR/agy-real" || return 1
                ;;
            *)
                log_error "Unable to inspect existing Antigravity path: $ACFS_BIN_DIR/agy"
                return 1
                ;;
        esac
    fi
    if [[ ! -x "$ACFS_BIN_DIR/agy-real" ]]; then
        log_error "Real Antigravity binary is missing or not executable: $ACFS_BIN_DIR/agy-real"
        return 1
    fi
    if "$grep_bin" -aFq 'Launch Antigravity CLI with ACFS pinned defaults' "$ACFS_BIN_DIR/agy-real"; then
        log_error "Real Antigravity path contains an ACFS launcher: $ACFS_BIN_DIR/agy-real"
        return 1
    else
        agy_marker_rc=$?
        if [[ "$agy_marker_rc" -ne 1 ]]; then
            log_error "Unable to inspect real Antigravity binary: $ACFS_BIN_DIR/agy-real"
            return 1
        fi
    fi

    try_step "Installing agy locked launcher" install_asset "scripts/lib/agy_locked.py" "$ACFS_BIN_DIR/agy-locked" || return 1
    try_step "Installing agy PATH shim" install_asset "scripts/lib/agy_locked.py" "$ACFS_BIN_DIR/agy" || return 1
    try_step "Installing gmi Antigravity launcher" install_asset "scripts/lib/agy_locked.py" "$ACFS_BIN_DIR/gmi" || return 1
    try_step "Setting agy launcher permissions" $SUDO chmod 0755 "$ACFS_BIN_DIR/agy-locked" "$ACFS_BIN_DIR/agy" "$ACFS_BIN_DIR/gmi" || return 1
    try_step "Setting agy launcher ownership" $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_BIN_DIR/agy-locked" "$ACFS_BIN_DIR/agy" "$ACFS_BIN_DIR/gmi" || return 1
    try_step "Priming agy locked settings and dcg hook" run_as_target "$ACFS_BIN_DIR/agy-locked" --acfs-prime-settings || return 1
}

install_agents_phase() {
    set_phase "agents" "Coding Agents"
    log_step "6/9" "Installing coding agents..."

    if acfs_use_generated_category "agents"; then
        log_detail "Using generated installers for agents (phase 7)"
        acfs_run_generated_category_phase "agents" "7" || return 1

        # CI/doctor expectations: ensure `claude` resolves to ~/.local/bin/claude.
        # The native installer can choose non-standard paths, and bun installs land in ~/.bun/bin.
        local claude_bin_local="$ACFS_BIN_DIR/claude"
        if acfs_legacy_module_selected "agents.claude" && [[ ! -x "$claude_bin_local" ]]; then
            acfs_ensure_primary_bin_dir 2>/dev/null || true

            local claude_candidate=""
            local candidates=(
                "$TARGET_HOME/.claude/bin/claude"
                "$TARGET_HOME/.claude/local/bin/claude"
                "$TARGET_HOME/.bun/bin/claude"
            )
            for claude_candidate in "${candidates[@]}"; do
                if [[ -x "$claude_candidate" ]]; then
                    break
                fi
                claude_candidate=""
            done

            if [[ -z "$claude_candidate" ]] && [[ -d "$TARGET_HOME/.claude" ]]; then
                claude_candidate="$(run_as_target find "$TARGET_HOME/.claude" -maxdepth 4 -type f -name claude -perm -111 -print -quit 2>/dev/null || true)"
            fi

            if [[ -n "$claude_candidate" ]] && [[ -x "$claude_candidate" ]]; then
                try_step "Linking Claude Code into $ACFS_BIN_DIR" acfs_link_primary_bin_command "$claude_candidate" "claude" || true
            fi
        fi

        log_success "Coding agents installed"
        return 0
    fi

    # Native Claude and Antigravity do not depend on Bun. A failed language
    # install must not prevent their independent installation or recovery.
    local bun_bin="$TARGET_HOME/.bun/bin/bun"
    local agents_phase_rc=0

    # Claude Code (install as target user)
    # NOTE: The native installer may choose a non-standard install path; CI smoke
    # checks require claude to exist at ~/.local/bin/claude or ~/.bun/bin/claude.
    local claude_bin_local="$ACFS_BIN_DIR/claude"
    local claude_bin_bun="$TARGET_HOME/.bun/bin/claude"
    if ! acfs_legacy_module_selected "agents.claude"; then
        log_detail "Skipping Claude Code (agents.claude is not selected)"
    elif [[ -x "$claude_bin_local" ]] && acfs_verify_module "agents.claude"; then
        log_detail "Claude Code already installed ($claude_bin_local)"
    elif [[ -x "$claude_bin_bun" ]] \
        && acfs_run_verification_command target_user "$claude_bin_bun" --version >/dev/null 2>&1; then
        log_detail "Claude Code already installed ($claude_bin_bun)"
    else
        acfs_ensure_primary_bin_dir 2>/dev/null || true

        log_detail "Installing Claude Code (native) for $TARGET_USER"
        try_step_optional "Installing Claude Code (native)" acfs_run_verified_upstream_script_as_target "claude" "bash" latest || true

        if ! acfs_verify_module "agents.claude" \
            && ! acfs_run_verification_command target_user "$claude_bin_bun" --version >/dev/null 2>&1; then
            if [[ -x "$bun_bin" ]]; then
                log_detail "Claude Code not found in standard paths; attempting bun install"
                try_step_optional "Installing Claude Code (bun)" run_as_target "$bun_bin" install -g --trust @anthropic-ai/claude-code@latest || true
            else
                log_detail "Skipping Claude Code bun fallback (Bun is not available)"
            fi
        fi

        # Best-effort: if claude landed in ~/.claude/*, link it into ~/.local/bin.
        if [[ ! -x "$claude_bin_local" && ! -x "$claude_bin_bun" ]]; then
            local claude_candidate=""
            local candidates=(
                "$TARGET_HOME/.claude/bin/claude"
                "$TARGET_HOME/.claude/local/bin/claude"
            )
            for claude_candidate in "${candidates[@]}"; do
                if [[ -x "$claude_candidate" ]]; then
                    break
                fi
                claude_candidate=""
            done

            if [[ -z "$claude_candidate" ]] && [[ -d "$TARGET_HOME/.claude" ]]; then
                claude_candidate="$(run_as_target find "$TARGET_HOME/.claude" -maxdepth 4 -type f -name claude -perm -111 -print -quit 2>/dev/null || true)"
            fi

            if [[ -n "$claude_candidate" ]] && [[ -x "$claude_candidate" ]]; then
                try_step "Linking Claude Code into $ACFS_BIN_DIR" acfs_link_primary_bin_command "$claude_candidate" "claude" || true
            fi
        fi

        if [[ -x "$claude_bin_local" || -x "$claude_bin_bun" ]]; then
            log_success "Claude Code installed"
        else
            log_error "Claude Code installation failed (claude not found in standard paths)"
            acfs_note_bun_global_bin_mismatch "claude" "@anthropic-ai/claude-code@latest" "$bun_bin" || true
        fi
    fi

    # Prefer ~/.local/bin for Claude to avoid PATH conflict warnings in acfs doctor.
    # (If Claude was installed via bun, link it into ~/.local/bin which is earlier in PATH.)
    if acfs_legacy_module_selected "agents.claude" && [[ ! -x "$claude_bin_local" && -x "$claude_bin_bun" ]]; then
        acfs_ensure_primary_bin_dir 2>/dev/null || true
        try_step "Linking Claude Code into $ACFS_BIN_DIR" acfs_link_primary_bin_command "$claude_bin_bun" "claude" || true
    fi
    if acfs_legacy_module_selected "agents.claude" && ! acfs_verify_module "agents.claude"; then
        ACFS_MODULE_FAILURES+=("agents.claude (required verification failed after install attempts)")
        agents_phase_rc=1
    fi

    # Codex CLI (install as target user)
    # Uses fallback chain: @latest -> unversioned -> pinned 0.87.0
    # npm can 404 briefly after publishing; pinned version is reliable fallback
    local codex_install_blocked=false
    local codex_install_attempted=false
    if ! acfs_legacy_module_selected "agents.codex"; then
        log_detail "Skipping Codex CLI (agents.codex is not selected)"
    elif acfs_should_skip_module "agents.codex"; then
        log_detail "Codex CLI already installed and verified"
    elif [[ ! -x "$bun_bin" ]]; then
        log_error "Bun not found at $bun_bin; Codex CLI installation will be retried after the languages phase succeeds"
        ACFS_MODULE_FAILURES+=("agents.codex (bun missing; languages phase must succeed first)")
        agents_phase_rc=1
        codex_install_blocked=true
    else
        codex_install_attempted=true
        log_detail "Installing Codex CLI for $TARGET_USER"
        try_step "Installing Codex CLI" run_as_target bash -c '
        set -euo pipefail
        bun_bin="$1"
        CODEX_FALLBACK_VERSION="0.87.0"
        if "$bun_bin" install -g --trust @openai/codex@latest 2>/dev/null; then
            exit 0
        fi
        echo "WARN: Codex CLI @latest failed; retrying unversioned" >&2
        if "$bun_bin" install -g --trust @openai/codex 2>/dev/null; then
            exit 0
        fi
        echo "WARN: Codex CLI unversioned failed; retrying pinned $CODEX_FALLBACK_VERSION" >&2
        "$bun_bin" install -g --trust "@openai/codex@$CODEX_FALLBACK_VERSION"
        ' _ "$bun_bin" || true
    fi

    # Create wrapper script that uses bun as runtime (avoids node PATH issues)
    # Ask Bun in the same target account that installed the package: its global
    # bin can be configured independently of BUN_INSTALL. Rebuild stale launchers
    # on retry, but publish only after the replacement executes successfully.
    if [[ "$codex_install_attempted" == true ]]; then
        local codex_global_bin="" codex_package_path="" codex_wrapper_error=""
        local codex_wrapper_tmp=""
        local mktemp_bin="" chmod_bin="" rm_bin="" codex_wrapper_bash=""
        if ! codex_global_bin="$(run_as_target "$bun_bin" pm bin -g)"; then
            codex_wrapper_error="unable to resolve Bun's global bin directory"
        elif [[ "$codex_global_bin" != /* || "$codex_global_bin" == *$'\n'* || "$codex_global_bin" == *$'\r'* \
                || ! -d "$codex_global_bin" || "$codex_global_bin" -ef / ]]; then
            codex_wrapper_error="Bun returned an invalid global bin directory"
        elif [[ "$ACFS_BIN_DIR" -ef "$codex_global_bin" ]]; then
            codex_wrapper_error="choose an ACFS bin directory outside Bun's global bin to avoid replacing the package"
        elif [[ ! -f "$codex_global_bin/codex" ]]; then
            codex_wrapper_error="Bun reported success but the package command is missing: $codex_global_bin/codex"
        else
            codex_package_path="$codex_global_bin/codex"
            mktemp_bin="$(acfs_early_system_binary_path mktemp 2>/dev/null || true)"
            chmod_bin="$(acfs_early_system_binary_path chmod 2>/dev/null || true)"
            rm_bin="$(acfs_early_system_binary_path rm 2>/dev/null || true)"
            codex_wrapper_bash="$(acfs_early_system_binary_path bash 2>/dev/null || true)"
            # The caller opens the staged file for both operations so a target
            # account need not traverse the caller's private TMPDIR.
            if [[ -z "$mktemp_bin" || -z "$chmod_bin" || -z "$rm_bin" || -z "$codex_wrapper_bash" ]]; then
                codex_wrapper_error="trusted system file tools are unavailable"
            elif ! codex_wrapper_tmp="$("$mktemp_bin" "${TMPDIR:-/tmp}/acfs-codex-wrapper.XXXXXX" 2>/dev/null)"; then
                codex_wrapper_error="unable to stage the Bun launcher"
            elif ! printf '#!/bin/bash\nexec %q %q "$@"\n' "$bun_bin" "$codex_package_path" > "$codex_wrapper_tmp" \
                || ! "$chmod_bin" 0755 "$codex_wrapper_tmp" \
                || ! run_as_target "$codex_wrapper_bash" --noprofile --norc -p -s -- --version < "$codex_wrapper_tmp" >/dev/null; then
                codex_wrapper_error="the staged Bun launcher failed verification"
            elif ! try_step "Creating Codex bun wrapper" acfs_install_executable_into_primary_bin /dev/stdin "codex" < "$codex_wrapper_tmp"; then
                codex_wrapper_error="unable to publish the verified Bun launcher"
            fi
        fi
        if [[ -n "$codex_wrapper_tmp" && -n "$rm_bin" ]]; then
            "$rm_bin" -f "$codex_wrapper_tmp" 2>/dev/null || true
        fi
        if [[ -n "$codex_wrapper_error" ]]; then
            log_error "Codex CLI: $codex_wrapper_error"
            ACFS_MODULE_FAILURES+=("agents.codex ($codex_wrapper_error)")
            agents_phase_rc=1
            codex_install_blocked=true
        fi
    fi
    if acfs_legacy_module_selected "agents.codex" && ! acfs_verify_module "agents.codex"; then
        if [[ "$codex_install_blocked" != true ]]; then
            log_error "Codex CLI installation failed (configured executable is not functional)"
            # Name bun's real global bin dir when the install itself succeeded
            # but landed off the ACFS PATH (#388).
            acfs_note_bun_global_bin_mismatch "codex" "@openai/codex@latest" "$bun_bin" || true
            ACFS_MODULE_FAILURES+=("agents.codex (required verification failed after install attempts)")
        fi
        agents_phase_rc=1
    fi

    # Antigravity CLI (agy): standalone native binary. The locked wrapper keeps
    # the model/settings/DCG hook pinned while leaving the real agy binary intact.
    local antigravity_failure="locked launcher or dcg priming failed"
    if ! acfs_legacy_module_selected "agents.antigravity"; then
        log_detail "Skipping Antigravity CLI (agents.antigravity is not selected)"
    elif acfs_should_skip_module "agents.antigravity"; then
        log_detail "Antigravity CLI already installed"
    else
        log_detail "Installing Antigravity CLI for $TARGET_USER"
        if ! try_step_optional "Installing Antigravity CLI" acfs_run_verified_upstream_script_as_target "antigravity" "bash" --dir "${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}"; then
            antigravity_failure="${ACFS_LAST_MODULE_FAILURE_REASON:-$antigravity_failure}"
            ACFS_LAST_MODULE_FAILURE_REASON=""
            if [[ "$antigravity_failure" == "checksum" ]]; then
                log_warn "Google changed its Antigravity installer script and ACFS has not approved the new version yet, so ACFS did not run it"
            else
                log_warn "Antigravity installer returned nonzero; verifying the required launcher postcondition"
            fi
        fi
    fi
    if acfs_legacy_module_selected "agents.antigravity" && ! install_agy_locked_launchers; then
        ACFS_MODULE_FAILURES+=("agents.antigravity ($antigravity_failure)")
        agents_phase_rc=1
    fi

    # These modules are phase 7 in the manifest. Keeping them in the legacy
    # stack phase made a targeted agent install skip the requested tool.
    install_agents_legacy_optional || agents_phase_rc=1

    if [[ "$agents_phase_rc" -ne 0 ]]; then
        log_error "Coding agents phase finished with required-agent failures"
        return 1
    fi

    log_success "Coding agents installed"
}

install_agents_legacy_optional() {
    local failures_before=${#ACFS_MODULE_FAILURES[@]}

    # Grok CLI (xAI)
    if ! acfs_legacy_module_selected "agents.grok"; then
        log_detail "Skipping Grok CLI (agents.grok is not selected)"
    elif binary_installed "grok"; then
        log_detail "Grok CLI already installed"
    else
        log_detail "Installing Grok CLI"
        # Keep the verified-installer capability identical to the manifest
        # contract. A custom ACFS_BIN_DIR is handled by the link step below.
        acfs_try_module_step "agents.grok" "Installing Grok CLI" acfs_run_verified_upstream_script_as_target_with_env "grok" "bash" "GROK_BIN_DIR=$TARGET_HOME/.local/bin" || acfs_optional_module_install_failed "grok" "Grok CLI"
        local grok_installed_bin=""
        local grok_candidate=""
        for grok_candidate in "$TARGET_HOME/.local/bin/grok" "$TARGET_HOME/.grok/bin/grok"; do
            if [[ -x "$grok_candidate" ]]; then
                grok_installed_bin="$grok_candidate"
                break
            fi
        done
        if [[ ! -x "$ACFS_BIN_DIR/grok" ]] && [[ -n "$grok_installed_bin" ]]; then
            acfs_try_module_step "agents.grok" "Linking grok into $ACFS_BIN_DIR" acfs_link_primary_bin_command "$grok_installed_bin" "grok" || log_warn "Could not link grok into $ACFS_BIN_DIR"
        fi
    fi

    # oh-my-pi (omp)
    if ! acfs_legacy_module_selected "agents.omp"; then
        log_detail "Skipping oh-my-pi (agents.omp is not selected)"
    elif binary_installed "omp"; then
        log_detail "oh-my-pi already installed"
    else
        log_detail "Installing oh-my-pi"
        # --binary forces the prebuilt release binary (default ~/.local/bin) so
        # the install stays deterministic even when bun is present.
        acfs_try_module_step "agents.omp" "Installing oh-my-pi" acfs_run_verified_upstream_script_as_target "omp" "sh" --binary || acfs_optional_module_install_failed "omp" "oh-my-pi"
        if [[ ! -x "$ACFS_BIN_DIR/omp" ]] && [[ -x "$TARGET_HOME/.local/bin/omp" ]]; then
            acfs_try_module_step "agents.omp" "Linking omp into $ACFS_BIN_DIR" acfs_link_primary_bin_command "$TARGET_HOME/.local/bin/omp" "omp" || log_warn "Could not link omp into $ACFS_BIN_DIR"
        fi
    fi

    # OpenCode
    if ! acfs_legacy_module_selected "agents.opencode"; then
        log_detail "Skipping OpenCode (agents.opencode is not selected)"
    elif binary_installed "opencode"; then
        log_detail "OpenCode already installed"
    else
        log_detail "Installing OpenCode"
        acfs_try_module_step "agents.opencode" "Installing OpenCode" acfs_run_verified_upstream_script_as_target "opencode" "bash" || acfs_optional_module_install_failed "opencode" "OpenCode"
        # The upstream installer hardcodes ~/.opencode/bin; normalize it into
        # the ACFS bin dir in the same phase as the manifest module.
        if [[ -x "$TARGET_HOME/.opencode/bin/opencode" ]]; then
            acfs_try_module_step "agents.opencode" "Linking opencode into $ACFS_BIN_DIR" acfs_link_primary_bin_command "$TARGET_HOME/.opencode/bin/opencode" "opencode" || log_warn "Could not link opencode into $ACFS_BIN_DIR"
        fi
    fi

    (( ${#ACFS_MODULE_FAILURES[@]} == failures_before ))
}

# ============================================================
# Phase 7: Cloud & database tools
# ============================================================

# Probe the local server as its service account, with explicit connection
# parameters. A client binary, an active umbrella unit, or an inherited
# PGHOST pointing at another machine cannot satisfy this postcondition.
acfs_postgres_run_as_owner() {
    local runner=""
    if [[ $EUID -eq 0 ]]; then
        runner="$(acfs_early_system_binary_path runuser 2>/dev/null)" || return 1
        "$runner" -u postgres -- "$@"
    else
        runner="$(acfs_early_sudo_binary_path 2>/dev/null)" || return 1
        "$runner" -n -u postgres -H -- "$@"
    fi
}

acfs_postgres_query() {
    local port="${1:-5432}"
    local psql_bin="" env_bin="" result=""
    [[ "$port" =~ ^[0-9]+$ ]] || return 1
    psql_bin="$(acfs_early_system_binary_path psql 2>/dev/null)" || return 1
    env_bin="$(acfs_early_system_binary_path env 2>/dev/null)" || return 1
    result="$(acfs_postgres_run_as_owner "$env_bin" -u PGHOST -u PGSERVICE -u PGSERVICEFILE \
        -u PGOPTIONS -u PGPASSWORD PGCONNECT_TIMEOUT=5 "$psql_bin" -X \
        -h /var/run/postgresql -p "$port" -U postgres -d postgres -Atqc 'SELECT 1' 2>/dev/null)" || return 1
    [[ "$result" == "1" ]]
}

acfs_postgres_ready() {
    if [[ "${ACFS_DISTRO_FAMILY:-}" == "arch" ]]; then
        pacman -Qq postgresql >/dev/null 2>&1 || return 1
        $SUDO test -f /var/lib/postgres/data/PG_VERSION || return 1
        acfs_postgres_query 5432
        return $?
    fi

    local clusters_bin="" clusters="" version="" name="" port="" status="" rest=""
    local required_version=""
    acfs_use_generated_category "db" && required_version=18
    clusters_bin="$(acfs_early_system_binary_path pg_lsclusters 2>/dev/null)" || return 1
    clusters="$("$clusters_bin" --no-header 2>/dev/null)" || return 1
    while read -r version name port status rest; do
        [[ -n "$version" && -n "$name" && "$status" == online* ]] || continue
        [[ -z "$required_version" || "$version" == "$required_version" ]] || continue
        if acfs_postgres_query "$port"; then
            return 0
        fi
    done <<< "$clusters"
    return 1
}

# Repair service/cluster setup without reinstalling a working package or
# replacing data. Existing clusters are started in place; another PostgreSQL
# major version never satisfies an explicitly selected generated PG18 module.
acfs_postgres_start_existing() {
    acfs_postgres_ready && return 0
    if [[ "${ACFS_DISTRO_FAMILY:-}" == "arch" ]]; then
        if command_exists systemctl && [[ -d /run/systemd/system ]]; then
            try_step "Enabling and starting PostgreSQL service" \
                $SUDO systemctl enable --now postgresql.service || return 1
        else
            local pg_ctl_bin=""
            pg_ctl_bin="$(acfs_early_system_binary_path pg_ctl 2>/dev/null)" || return 1
            try_step "Starting PostgreSQL server" acfs_postgres_run_as_owner "$pg_ctl_bin" \
                -D /var/lib/postgres/data -l /var/lib/postgres/data/acfs-startup.log -w start || return 1
        fi
    else
        local clusters_bin="" control_bin="" create_bin="" clusters=""
        local version="" name="" port="" status="" rest="" required_version=""
        local found=false
        acfs_use_generated_category "db" && required_version=18
        clusters_bin="$(acfs_early_system_binary_path pg_lsclusters 2>/dev/null)" || return 1
        control_bin="$(acfs_early_system_binary_path pg_ctlcluster 2>/dev/null)" || return 1
        clusters="$("$clusters_bin" --no-header 2>/dev/null)" || return 1
        while read -r version name port status rest; do
            [[ "$version" =~ ^[0-9]+$ && -n "$name" ]] || continue
            [[ -z "$required_version" || "$version" == "$required_version" ]] || continue
            found=true
            if [[ "$status" != online* ]]; then
                try_step "Starting PostgreSQL cluster $version/$name" \
                    $SUDO "$control_bin" "$version" "$name" start || return 1
            fi
        done <<< "$clusters"
        if [[ "$found" != "true" ]]; then
            [[ "$required_version" == "18" ]] || return 1
            acfs_verify_module_commands "db.postgres18" || return 1
            create_bin="$(acfs_early_system_binary_path pg_createcluster 2>/dev/null)" || return 1
            try_step "Initializing PostgreSQL 18 cluster" \
                $SUDO "$create_bin" 18 main --start || return 1
        fi
        if command_exists systemctl && [[ -d /run/systemd/system ]]; then
            try_step "Enabling PostgreSQL service" $SUDO systemctl enable postgresql || return 1
        fi
    fi
    acfs_postgres_ready
}

# Best-effort superuser role + database for the target user, shared by the
# PGDG and native-fallback install paths.
acfs_postgres_bootstrap_role() {
    local runuser_bin=""
    local postgres_sudo_bin=""
    local psql_bin=""
    local createuser_bin=""
    local createdb_bin=""
    local grep_bin=""
    local -a postgres_runner=()
    runuser_bin="$(acfs_early_system_binary_path runuser 2>/dev/null || true)"
    postgres_sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
    psql_bin="$(acfs_early_system_binary_path psql 2>/dev/null || true)"
    createuser_bin="$(acfs_early_system_binary_path createuser 2>/dev/null || true)"
    createdb_bin="$(acfs_early_system_binary_path createdb 2>/dev/null || true)"
    grep_bin="$(acfs_early_system_binary_path grep 2>/dev/null || true)"
    if [[ $EUID -eq 0 && -n "$runuser_bin" ]]; then
        postgres_runner=("$runuser_bin" -u postgres --)
    elif [[ -n "$postgres_sudo_bin" ]]; then
        postgres_runner=("$postgres_sudo_bin" -n -u postgres -H)
    fi
    if [[ ${#postgres_runner[@]} -gt 0 && -n "$psql_bin" && -n "$createuser_bin" && -n "$createdb_bin" && -n "$grep_bin" ]]; then
        "${postgres_runner[@]}" "$psql_bin" -tAc "SELECT 1 FROM pg_roles WHERE rolname='$TARGET_USER'" | "$grep_bin" -q 1 || \
            "${postgres_runner[@]}" "$createuser_bin" -s "$TARGET_USER" 2>/dev/null || true
        "${postgres_runner[@]}" "$psql_bin" -tAc "SELECT 1 FROM pg_database WHERE datname='$TARGET_USER'" | "$grep_bin" -q 1 || \
            "${postgres_runner[@]}" "$createdb_bin" "$TARGET_USER" 2>/dev/null || true
    fi
}

# PostgreSQL on Arch-family: pacman package + initdb as the postgres user.
acfs_arch_install_postgres() {
    if ! pacman -Qq postgresql >/dev/null 2>&1 && ! acfs_arch_pkg_install postgresql; then
        return 1
    fi

    local pg_data="/var/lib/postgres/data"
    local -a sudo_cmd=()
    if [[ $EUID -ne 0 ]]; then
        local sudo_bin=""
        sudo_bin="$(acfs_early_sudo_binary_path 2>/dev/null || true)"
        [[ -n "$sudo_bin" ]] && sudo_cmd=("$sudo_bin")
    fi

    if ! "${sudo_cmd[@]}" test -f "$pg_data/PG_VERSION"; then
        try_step_eval "Preparing PostgreSQL data directory" \
            "${sudo_cmd[*]} mkdir -p '$pg_data' && ${sudo_cmd[*]} chown postgres:postgres '$pg_data' && ${sudo_cmd[*]} chmod 700 '$pg_data'" || return 1

        # initdb refuses to run as root; run as the postgres user.
        local runuser_bin=""
        runuser_bin="$(acfs_early_system_binary_path runuser 2>/dev/null || true)"
        local -a pg_runner=()
        if [[ $EUID -eq 0 && -n "$runuser_bin" ]]; then
            pg_runner=("$runuser_bin" -u postgres --)
        elif [[ ${#sudo_cmd[@]} -gt 0 ]]; then
            pg_runner=("${sudo_cmd[@]}" -u postgres -H --)
        fi
        if [[ ${#pg_runner[@]} -gt 0 ]]; then
            # Explicit locale/encoding: under runuser the env is clean (-> SQL_ASCII
            # cluster); under sudo it inherits a LANG that may not be generated.
            # C.UTF-8 is always available on Arch (Arch wiki canonical invocation).
            try_step "Initializing PostgreSQL cluster" "${pg_runner[@]}" initdb --locale=C.UTF-8 --encoding=UTF8 -D "$pg_data" \
                || return 1
        else
            log_warn "PostgreSQL: cannot run initdb (no runuser/sudo)"
            return 1
        fi
    fi

    acfs_postgres_start_existing || return 1

    acfs_postgres_bootstrap_role || log_warn "PostgreSQL: role bootstrap failed (continuing)"

    acfs_postgres_ready
}

# Vault on Arch-family: prefer a pinned generic Linux binary published in
# checksums.yaml; otherwise use an AUR helper (vault-bin) when available.
acfs_arch_install_vault() {
    # Vault ships in Arch's official `extra` repo; that is the consistent,
    # signed path and needs neither a pinned binary nor an AUR helper.
    if acfs_arch_pkg_install vault && binary_installed "vault"; then
        return 0
    fi
    # checksums.yaml pins installer scripts only (no generic binaries), so the
    # remaining fallback is the AUR vault-bin package when a helper is present.
    log_detail "Vault: pacman install unavailable; trying the AUR fallback"

    local aur_helper=""
    if aur_helper="$(acfs_arch_aur_helper)"; then
        if try_step "Installing Vault (AUR: $aur_helper)" run_as_target "$aur_helper" -S --needed --noconfirm vault-bin; then
            return 0
        fi
        log_warn "Vault: AUR installation failed (optional)"
        return 1
    fi

    log_warn "Vault: not available from pacman and no AUR helper (yay/paru) found (skipping; install vault manually if needed)"
    return 1
}

install_cloud_db_legacy_db() {
    local codename="$1"

    # PostgreSQL 18 (via PGDG)
    if [[ "$SKIP_POSTGRES" == "true" ]]; then
        log_detail "Skipping PostgreSQL (--skip-postgres)"
        return 0
    elif acfs_postgres_ready; then
        log_detail "PostgreSQL is installed and accepts local queries"
        return 0
    elif [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        log_detail "Installing or repairing PostgreSQL (pacman)"
        acfs_arch_install_postgres || return 1
    elif command_exists pg_lsclusters && [[ -n "$(pg_lsclusters --no-header 2>/dev/null)" ]]; then
        # Preserve an installed server and its data when only startup failed.
        acfs_postgres_start_existing || return 1
    else
        # PGDG may lag behind new Ubuntu codenames (e.g. 25.10) - fall back to noble (24.04 LTS) when needed.
        local pgdg_codename="$codename"
        if command_exists curl && ! curl -sfI "https://apt.postgresql.org/pub/repos/apt/dists/${codename}-pgdg/Release" >/dev/null 2>&1; then
            pgdg_codename="noble"
            log_detail "PGDG repo unavailable for $codename, using $pgdg_codename"
        fi

        log_detail "Installing PostgreSQL 18 (PGDG repo, codename=$pgdg_codename)"
        try_step "Creating apt keyrings for PostgreSQL" $SUDO mkdir -p /etc/apt/keyrings || true

        if ! try_step_eval "Adding PostgreSQL apt key" "set -o pipefail; if curl --help all 2>/dev/null | grep -q -- '--proto'; then curl --proto '=https' --proto-redir '=https' -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc; else curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc; fi | $SUDO gpg --batch --yes --dearmor -o /etc/apt/keyrings/postgresql.gpg 2>/dev/null"; then
            log_warn "PostgreSQL: failed to install signing key (skipping)"
        else
            try_step_eval "Adding PostgreSQL apt repo" "echo 'deb [signed-by=/etc/apt/keyrings/postgresql.gpg] https://apt.postgresql.org/pub/repos/apt ${pgdg_codename}-pgdg main' | $SUDO tee /etc/apt/sources.list.d/pgdg.list > /dev/null" || true

            try_step "Updating apt cache for PostgreSQL" $SUDO apt-get -o DPkg::Lock::Timeout=600 update -y || log_warn "PostgreSQL: apt-get update failed (continuing)"

            if try_step "Installing PostgreSQL 18" $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y postgresql-18 postgresql-client-18; then
                log_success "PostgreSQL 18 installed"

                # Best-effort service start (GitHub Actions containers may not have systemd)
                if command_exists systemctl && [[ -d /run/systemd/system ]]; then
                    try_step "Enabling PostgreSQL service" $SUDO systemctl enable postgresql || true
                    try_step "Starting PostgreSQL service" $SUDO systemctl start postgresql || true
                elif command_exists pg_ctlcluster; then
                    # Start directly without systemd to avoid noisy `systemctl` errors in containers.
                    try_step "Starting PostgreSQL cluster" $SUDO pg_ctlcluster 18 main start || true
                elif command_exists service; then
                    try_step "Starting PostgreSQL service (service)" $SUDO service postgresql start || true
                fi

                # Best-effort role + db for target user
                acfs_postgres_bootstrap_role || true
            else
                # PGDG's package can be uninstallable on this release even
                # when the dist exists: noble's postgresql-18 depends on
                # libicu74, which questing (25.10) no longer ships. Fall back
                # to Ubuntu's native postgresql metapackage rather than
                # leaving the machine with no database — doctor accepts any
                # working psql, and 25.10 fleet hosts already run native 17.
                log_warn "PostgreSQL 18 via PGDG failed; falling back to Ubuntu-native postgresql"
                try_step "Removing unusable PGDG apt source" $SUDO rm -f /etc/apt/sources.list.d/pgdg.list || true
                try_step "Updating apt cache (native PostgreSQL)" $SUDO apt-get -o DPkg::Lock::Timeout=600 update -y || true
                if try_step "Installing native PostgreSQL" $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y postgresql postgresql-client; then
                    log_success "PostgreSQL (Ubuntu native) installed"
                    if command_exists systemctl && [[ -d /run/systemd/system ]]; then
                        try_step "Enabling PostgreSQL service" $SUDO systemctl enable postgresql || true
                        try_step "Starting PostgreSQL service" $SUDO systemctl start postgresql || true
                    elif command_exists service; then
                        try_step "Starting PostgreSQL service (service)" $SUDO service postgresql start || true
                    fi
                    acfs_postgres_bootstrap_role || true
                else
                    log_warn "PostgreSQL: installation failed (optional)"
                fi
            fi
        fi
    fi
    acfs_postgres_start_existing || return 1
    acfs_postgres_bootstrap_role || true
    acfs_postgres_ready
}

install_cloud_db_legacy_tools() {
    local codename="$1"

    # Vault (HashiCorp apt repo)
    if [[ "$SKIP_VAULT" == "true" ]]; then
        log_detail "Skipping Vault (--skip-vault)"
    elif acfs_should_skip_module "tools.vault"; then
        log_detail "Vault is installed and verified"
    elif [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        log_detail "Installing Vault (Arch path)"
        acfs_arch_install_vault || true
    else
        # HashiCorp doesn't always have packages for newest Ubuntu versions,
        # and a dist can EXIST while containing no vault package at all
        # (questing does exactly this, which passes a URL probe and then
        # fails apt with "Unable to locate package vault"). Probe for the
        # actual package; fall back to noble (24.04 LTS) when it is absent.
        local vault_codename="$codename"
        local vault_apt_arch vault_pkg_count
        vault_apt_arch="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
        vault_pkg_count="$(curl -fsSL "https://apt.releases.hashicorp.com/dists/${codename}/main/binary-${vault_apt_arch}/Packages" 2>/dev/null | grep -c '^Package: vault$' || true)"
        if [[ "${vault_pkg_count:-0}" -eq 0 ]]; then
            vault_codename="noble"
            log_detail "HashiCorp repo has no vault package for $codename, using $vault_codename"
        fi

        log_detail "Installing Vault (HashiCorp repo, codename=$vault_codename)"
        try_step "Creating apt keyrings for Vault" $SUDO mkdir -p /etc/apt/keyrings || true

        if ! try_step_eval "Adding HashiCorp apt key" "set -o pipefail; if curl --help all 2>/dev/null | grep -q -- '--proto'; then curl --proto '=https' --proto-redir '=https' -fsSL https://apt.releases.hashicorp.com/gpg; else curl -fsSL https://apt.releases.hashicorp.com/gpg; fi | $SUDO gpg --batch --yes --dearmor -o /etc/apt/keyrings/hashicorp.gpg 2>/dev/null"; then
            log_warn "Vault: failed to install signing key (skipping)"
        else
            try_step_eval "Adding HashiCorp apt repo" "echo 'deb [signed-by=/etc/apt/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com ${vault_codename} main' | $SUDO tee /etc/apt/sources.list.d/hashicorp.list > /dev/null" || true

            try_step "Updating apt cache for Vault" $SUDO apt-get -o DPkg::Lock::Timeout=600 update -y || log_warn "Vault: apt-get update failed (continuing)"
            if try_step "Installing Vault" $SUDO apt-get -o DPkg::Lock::Timeout=600 install -y vault; then
                log_success "Vault installed"
            else
                log_warn "Vault: installation failed (optional)"
            fi
        fi
    fi
}

cleanup_supabase_cli_release_temp() {
    local tmp_dir="${1:-}"
    local tmp_tgz="${2:-}"
    local tmp_checksums="${3:-}"

    [[ -n "$tmp_tgz" ]] && rm -f -- "$tmp_tgz" 2>/dev/null || true
    [[ -n "$tmp_checksums" ]] && rm -f -- "$tmp_checksums" 2>/dev/null || true

    if [[ -n "$tmp_dir" && -d "$tmp_dir" ]]; then
        case "$tmp_dir" in
            "${TMPDIR:-/tmp}"/acfs-supabase.*) rm -rf -- "$tmp_dir" 2>/dev/null || true ;;
            *) log_warn "Supabase CLI: refusing to clean unexpected temp dir: $tmp_dir" ;;
        esac
    fi
}

install_supabase_cli_release() {
    local arch=""
    case "$(uname -m)" in
        x86_64) arch="amd64" ;;
        aarch64|arm64) arch="arm64" ;;
        *)
            log_error "Supabase CLI: unsupported architecture ($(uname -m))"
            return 1
            ;;
    esac

    local release_url=""
    release_url="$(acfs_curl -o /dev/null -w '%{url_effective}\n' "https://github.com/supabase/cli/releases/latest" 2>/dev/null | tail -n1)" || true
    local tag="${release_url##*/}"
    if [[ -z "$tag" ]] || [[ "$tag" != v* ]]; then
        log_error "Supabase CLI: failed to resolve latest release tag"
        return 1
    fi

    local version="${tag#v}"
    local base_url="https://github.com/supabase/cli/releases/download/${tag}"
    local tarball="supabase_${version}_linux_${arch}.tar.gz"
    # Supabase CLI v2.99.0 (2026-05-18) renamed the per-version asset to plain
    # `checksums.txt`. Older releases still ship `supabase_${version}_checksums.txt`.
    # Try the new name first, then fall back to the legacy one so both work. (#282)
    local checksums_new="checksums.txt"
    local checksums_legacy="supabase_${version}_checksums.txt"

    local tmp_dir=""
    local tmp_tgz=""
    local tmp_checksums=""
    local mktemp_bin=""
    mktemp_bin="$(acfs_early_system_binary_path mktemp 2>/dev/null || true)"
    if [[ -n "$mktemp_bin" ]]; then
        tmp_dir="$("$mktemp_bin" -d "${TMPDIR:-/tmp}/acfs-supabase.XXXXXX" 2>/dev/null)" || tmp_dir=""
        tmp_tgz="$("$mktemp_bin" "${TMPDIR:-/tmp}/acfs-supabase.tgz.XXXXXX" 2>/dev/null)" || tmp_tgz=""
        tmp_checksums="$("$mktemp_bin" "${TMPDIR:-/tmp}/acfs-supabase.sha.XXXXXX" 2>/dev/null)" || tmp_checksums=""
    fi

    if [[ -z "$tmp_dir" ]] || [[ -z "$tmp_tgz" ]] || [[ -z "$tmp_checksums" ]]; then
        log_error "Supabase CLI: failed to create temp files"
        cleanup_supabase_cli_release_temp "$tmp_dir" "$tmp_tgz" "$tmp_checksums"
        return 1
    fi

    if ! acfs_curl -o "$tmp_tgz" "${base_url}/${tarball}" 2>/dev/null; then
        log_error "Supabase CLI: failed to download ${tarball}"
        cleanup_supabase_cli_release_temp "$tmp_dir" "$tmp_tgz" "$tmp_checksums"
        return 1
    fi
    if ! acfs_curl -o "$tmp_checksums" "${base_url}/${checksums_new}" 2>/dev/null \
       && ! acfs_curl -o "$tmp_checksums" "${base_url}/${checksums_legacy}" 2>/dev/null; then
        log_error "Supabase CLI: failed to download checksums (tried ${checksums_new} and ${checksums_legacy})"
        cleanup_supabase_cli_release_temp "$tmp_dir" "$tmp_tgz" "$tmp_checksums"
        return 1
    fi

    local expected_sha=""
    expected_sha="$(grep -E " ${tarball}\$" "$tmp_checksums" 2>/dev/null | awk '{print $1}' | head -n1)" || true
    if [[ -z "$expected_sha" ]]; then
        log_error "Supabase CLI: checksum entry not found for ${tarball}"
        cleanup_supabase_cli_release_temp "$tmp_dir" "$tmp_tgz" "$tmp_checksums"
        return 1
    fi

    local actual_sha=""
    actual_sha="$(acfs_calculate_file_sha256 "$tmp_tgz" 2>/dev/null)" || actual_sha=""
    if [[ -z "$actual_sha" ]] || [[ "$actual_sha" != "$expected_sha" ]]; then
        log_error "Supabase CLI: checksum mismatch"
        log_error "  Expected: $expected_sha"
        log_error "  Actual:   ${actual_sha:-<missing>}"
        cleanup_supabase_cli_release_temp "$tmp_dir" "$tmp_tgz" "$tmp_checksums"
        return 1
    fi

    # Extract only the binary if possible (keeps tmp dir clean).
    if ! tar -xzf "$tmp_tgz" -C "$tmp_dir" supabase 2>/dev/null; then
        tar -xzf "$tmp_tgz" -C "$tmp_dir" 2>/dev/null || {
            log_error "Supabase CLI: failed to extract tarball"
            cleanup_supabase_cli_release_temp "$tmp_dir" "$tmp_tgz" "$tmp_checksums"
            return 1
        }
    fi

    local extracted_bin="$tmp_dir/supabase"
    if [[ ! -f "$extracted_bin" ]]; then
        extracted_bin="$(find "$tmp_dir" -maxdepth 2 -type f -name supabase -print -quit 2>/dev/null || true)"
    fi
    if [[ -z "$extracted_bin" ]] || [[ ! -f "$extracted_bin" ]]; then
        log_error "Supabase CLI: binary not found after extract"
        cleanup_supabase_cli_release_temp "$tmp_dir" "$tmp_tgz" "$tmp_checksums"
        return 1
    fi

    chmod 755 "$tmp_dir" 2>/dev/null || true
    chmod 755 "$extracted_bin" 2>/dev/null || true

    acfs_ensure_primary_bin_dir 2>/dev/null || true
    if ! acfs_install_executable_into_primary_bin "$extracted_bin" "supabase"; then
        log_error "Supabase CLI: failed to install into $ACFS_BIN_DIR"
        cleanup_supabase_cli_release_temp "$tmp_dir" "$tmp_tgz" "$tmp_checksums"
        return 1
    fi
    if ! acfs_run_verification_command target_user "$ACFS_BIN_DIR/supabase" --version >/dev/null 2>&1; then
        log_error "Supabase CLI: installed but failed to run"
        cleanup_supabase_cli_release_temp "$tmp_dir" "$tmp_tgz" "$tmp_checksums"
        return 1
    fi

    cleanup_supabase_cli_release_temp "$tmp_dir" "$tmp_tgz" "$tmp_checksums"

    return 0
}

install_cloud_db_legacy_cloud() {
    # Cloud CLIs (bun global installs)
    if [[ "$SKIP_CLOUD" == "true" ]]; then
        log_detail "Skipping cloud CLIs (--skip-cloud)"
    else
        local bun_bin="$TARGET_HOME/.bun/bin/bun"
        if [[ ! -x "$bun_bin" ]]; then
            log_warn "Cloud CLIs: bun not found at $bun_bin (skipping)"
        else
            local cli
            for cli in wrangler supabase vercel; do
                if ! acfs_legacy_module_selected "cloud.$cli"; then
                    log_detail "Skipping $cli (cloud.$cli is not selected)"
                    continue
                fi
                if [[ "$cli" == "supabase" ]]; then
                    if [[ -x "$ACFS_BIN_DIR/supabase" ]] || [[ -x "$TARGET_HOME/.bun/bin/supabase" ]]; then
                        log_detail "supabase already installed"
                        continue
                    fi

                    log_detail "Installing supabase (direct binary)"
                    if try_step "Installing supabase" install_supabase_cli_release; then
                        log_success "supabase installed"
                    else
                        log_warn "supabase installation failed (optional)"
                    fi
                    continue
                fi

                if [[ -x "$TARGET_HOME/.bun/bin/$cli" ]]; then
                    log_detail "$cli already installed"
                    continue
                fi

                log_detail "Installing $cli via bun"
                if try_step "Installing $cli via bun" run_as_target "$bun_bin" install -g --trust "${cli}@latest"; then
                    if [[ -x "$TARGET_HOME/.bun/bin/$cli" ]]; then
                        log_success "$cli installed"
                        # Create a bun-based shim in ACFS_BIN_DIR for wrangler (issue #152).
                        # wrangler installed via bun may fail at runtime if node is missing.
                        # The shim uses `bun x` to run wrangler, avoiding the node dependency.
                        if [[ "$cli" == "wrangler" ]] && ! command -v node &>/dev/null; then
                            local shim_dir="$ACFS_BIN_DIR"
                            local wrangler_wrapper_tmp=""
                            local mktemp_bin="" chmod_bin="" rm_bin="" grep_bin=""
                            mktemp_bin="$(acfs_early_system_binary_path mktemp 2>/dev/null || true)"
                            chmod_bin="$(acfs_early_system_binary_path chmod 2>/dev/null || true)"
                            rm_bin="$(acfs_early_system_binary_path rm 2>/dev/null || true)"
                            grep_bin="$(acfs_early_system_binary_path grep 2>/dev/null || true)"
                            acfs_ensure_primary_bin_dir 2>/dev/null || true
                            if [[ -z "$mktemp_bin" || -z "$chmod_bin" || -z "$rm_bin" || -z "$grep_bin" ]]; then
                                log_warn "Skipping Wrangler wrapper: trusted system file tools are unavailable"
                            elif [[ ! -f "$shim_dir/wrangler" ]] || "$grep_bin" -q 'bun x wrangler' "$shim_dir/wrangler" 2>/dev/null; then
                                wrangler_wrapper_tmp="$("$mktemp_bin" "${TMPDIR:-/tmp}/acfs-wrangler-wrapper.XXXXXX" 2>/dev/null)" || true
                                if [[ -n "$wrangler_wrapper_tmp" ]]; then
                                    cat > "$wrangler_wrapper_tmp" <<WRANGLER_SHIM
#!/usr/bin/env bash
# Wrangler shim: uses bun to run wrangler when node is not available.
# Created by ACFS installer (issue #152).
exec "$TARGET_HOME/.bun/bin/bun" x wrangler@latest "\$@"
WRANGLER_SHIM
                                    "$chmod_bin" 0755 "$wrangler_wrapper_tmp" || true
                                    if acfs_install_executable_into_primary_bin "$wrangler_wrapper_tmp" "wrangler"; then
                                        log_detail "Created bun-based wrangler shim at $shim_dir/wrangler (node not found)"
                                    fi
                                    "$rm_bin" -f "$wrangler_wrapper_tmp" 2>/dev/null || true
                                fi
                            fi
                        fi
                    else
                        acfs_warn_bun_global_binary_missing "$cli" "${cli}@latest" "$bun_bin"
                    fi
                else
                    log_warn "$cli installation failed (optional)"
                fi
            done
        fi
    fi
}

install_cloud_db() {
    set_phase "cloud_db" "Cloud & Database Tools"
    log_step "7/9" "Installing cloud & database tools..."

    local codename="noble"
    if [[ -f /etc/os-release ]]; then
        # shellcheck disable=SC1091
        source /etc/os-release
        codename="${VERSION_CODENAME:-noble}"
    fi

    local ran_any=false
    local cloud_phase_rc=0

    if acfs_use_generated_category "db"; then
        log_detail "Using generated installers for db (phase 8)"
        if should_run_module "db.postgres18" && acfs_module_is_installed "db.postgres18"; then
            try_step_optional "Repairing existing PostgreSQL service" acfs_postgres_start_existing || true
        fi
        acfs_run_generated_category_phase "db" "8" || cloud_phase_rc=1
        if should_run_module "db.postgres18"; then
            if ! acfs_try_module_step "db.postgres18" "Verifying PostgreSQL service" acfs_postgres_start_existing; then
                if acfs_legacy_module_is_required "db.postgres18"; then
                    cloud_phase_rc=1
                else
                    record_skipped_tool "db.postgres18" "server is not functional"
                fi
            fi
        fi
        ran_any=true
    elif acfs_legacy_module_selected "db.postgres18"; then
        # Installation strategies may fall back. The final server probe owns
        # the required/optional verdict, not an intermediate package attempt.
        try_step_optional "Installing or repairing PostgreSQL" install_cloud_db_legacy_db "$codename" || true
        if [[ "$SKIP_POSTGRES" != "true" ]] && ! acfs_try_module_step "db.postgres18" "Verifying PostgreSQL service" acfs_postgres_ready; then
            if acfs_legacy_module_is_required "db.postgres18"; then
                cloud_phase_rc=1
            else
                record_skipped_tool "db.postgres18" "server is not functional"
            fi
        fi
        ran_any=true
    fi

    if acfs_use_generated_category "tools"; then
        log_detail "Using generated installers for tools (phase 8)"
        acfs_run_generated_category_phase "tools" "8" || cloud_phase_rc=1
        ran_any=true
    elif acfs_legacy_module_selected "tools.vault"; then
        try_step_optional "Installing Vault" install_cloud_db_legacy_tools "$codename" || true
        if [[ "$SKIP_VAULT" != "true" ]] && ! acfs_try_module_step "tools.vault" "Verifying Vault" acfs_verify_module "tools.vault"; then
            if acfs_legacy_module_is_required "tools.vault"; then
                cloud_phase_rc=1
            else
                record_skipped_tool "tools.vault" "verification failed"
            fi
        fi
        ran_any=true
    fi

    if acfs_use_generated_category "cloud"; then
        log_detail "Using generated installers for cloud (phase 8)"
        acfs_run_generated_category_phase "cloud" "8" || cloud_phase_rc=1
        ran_any=true
    else
        try_step_optional "Installing optional cloud CLIs" install_cloud_db_legacy_cloud || true
        ran_any=true
    fi

    if [[ "$ran_any" != "true" ]]; then
        log_warn "No cloud/db/tools modules selected"
    fi

    if [[ "$cloud_phase_rc" -ne 0 ]]; then
        log_warn "Cloud & database phase finished with required-module failures (see summary); the phase will be retried on resume"
        return 1
    fi
    log_success "Cloud & database tools phase complete"
}

# ============================================================
# Phase 8: Agent Flywheel stack
# ============================================================

# Resolve binaries only from target-owned or stable system locations.
# Do not trust arbitrary inherited PATH entries here: they can point at tools from
# the caller's shell instead of the target installation we are managing.
binary_path() {
    local name="${1:-}"
    local primary_bin=""
    local candidate=""

    [[ -n "$name" ]] || return 1
    case "$name" in
        .|..) return 1 ;;
        *[!A-Za-z0-9._+-]*) return 1 ;;
    esac

    primary_bin="${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}"

    for candidate in \
        "$primary_bin/$name" \
        "$TARGET_HOME/.local/bin/$name" \
        "$TARGET_HOME/.acfs/bin/$name" \
        "$TARGET_HOME/.cargo/bin/$name" \
        "$TARGET_HOME/.bun/bin/$name" \
        "$TARGET_HOME/.atuin/bin/$name" \
        "$TARGET_HOME/.opencode/bin/$name" \
        "$TARGET_HOME/.grok/bin/$name" \
        "$TARGET_HOME/go/bin/$name" \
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

    return 1
}

binary_installed() {
    local path=""
    path="$(binary_path "$1" 2>/dev/null || true)"
    [[ -n "$path" ]]
}

# Honest verdict for a failed stack phase under explicit --only selection
# (#373). Distinguishes "every module the user asked for failed" from a
# partial failure, prints an accurate summary, and flags pure partial
# failures so main can exit 2 (the #357 partial-failure exit code) instead
# of 1. Never changes the phase result: a failed phase stays failed.
acfs_stack_phase_selection_verdict() {
    local failures_before="${1:-0}"

    declare -p ACFS_PLAN_REASON >/dev/null 2>&1 || return 0
    [[ "${ONLY_MODULES+x}" == "x" ]] || return 0
    [[ ${#ONLY_MODULES[@]} -gt 0 ]] || return 0

    # Modules of this phase (categories tools/stack, phase 9) the user
    # explicitly named with --only.
    local -a requested=()
    local module=""
    for module in "${ACFS_EFFECTIVE_PLAN[@]}"; do
        case "${ACFS_MODULE_CATEGORY[$module]:-}" in
            tools | stack) ;;
            *) continue ;;
        esac
        [[ "${ACFS_MODULE_PHASE[$module]:-}" == "9" ]] || continue
        [[ "${ACFS_PLAN_REASON[$module]:-}" == "explicitly requested" ]] || continue
        requested+=("$module")
    done
    [[ ${#requested[@]} -gt 0 ]] || return 0

    # Failures recorded during this phase only (module id is the first word
    # of each ACFS_MODULE_FAILURES entry: "module (reason)").
    local -a phase_failures=("${ACFS_MODULE_FAILURES[@]:$failures_before}")
    local -a failed_requested=()
    local other_failures=0
    local entry="" failed_id="" is_requested=""
    for entry in "${phase_failures[@]}"; do
        failed_id="${entry%% *}"
        is_requested=""
        for module in "${requested[@]}"; do
            if [[ "$module" == "$failed_id" ]]; then
                is_requested=1
                break
            fi
        done
        if [[ -n "$is_requested" ]]; then
            failed_requested+=("$failed_id")
        else
            other_failures=$((other_failures + 1))
        fi
    done
    [[ ${#failed_requested[@]} -gt 0 ]] || return 0

    if [[ ${#failed_requested[@]} -eq ${#requested[@]} ]]; then
        log_error "Stack phase failed: all ${#requested[@]} explicitly requested module(s) failed: ${failed_requested[*]}"
    else
        log_warn "Stack phase partially failed: ${#failed_requested[@]} of ${#requested[@]} explicitly requested module(s) failed: ${failed_requested[*]}"
        if [[ "$other_failures" -eq 0 ]]; then
            ACFS_INSTALL_PARTIAL_FAILURE=1
        fi
    fi
    return 0
}

install_stack_phase() {
    set_phase "stack" "Agent Flywheel Stack"
    log_step "8/9" "Installing Agent Flywheel stack..."

    # Install utils.* modules (category: tools, phase: 9) — bug #146 fix
    # Run every category in this phase before deciding the phase result: a
    # single failing utils.* module must not skip ntm, Agent Mail, the skills
    # installer, br/bv, cass, cm, ... (the `|| return 1` short-circuit did
    # exactly that once category failures started propagating).
    local stack_phase_rc=0
    local stack_failures_before=${#ACFS_MODULE_FAILURES[@]}
    if acfs_use_generated_category "tools"; then
        log_detail "Using generated installers for tools (phase 9)"
        acfs_run_generated_category_phase "tools" "9" || stack_phase_rc=1
    fi

    if acfs_use_generated_category "stack"; then
        log_detail "Using generated installers for stack (phase 9)"
        acfs_run_generated_category_phase "stack" "9" || stack_phase_rc=1
        if [[ "$stack_phase_rc" -eq 0 ]]; then
            log_success "Agent Flywheel stack installed"
        else
            acfs_stack_phase_selection_verdict "$stack_failures_before"
        fi
        return "$stack_phase_rc"
    fi

    # NTM (Named Tmux Manager)
    if ! acfs_legacy_module_selected "stack.ntm"; then
        log_detail "Skipping NTM (stack.ntm is not selected)"
    elif acfs_should_skip_module "stack.ntm"; then
        log_detail "NTM already installed"
    else
        log_detail "Installing NTM"
        # The upstream installer can exit non-zero in non-interactive CI while still
        # successfully installing. Run it best-effort, then verify the binary.
        local ntm_exit=0
        acfs_run_verified_upstream_script_as_target "ntm" "bash" --no-shell || ntm_exit=$?

        if _smoke_run_as_target "command -v ntm >/dev/null && ntm --help >/dev/null 2>&1"; then
            log_success "NTM installed"
        else
            log_warn "NTM installation failed (installer exit ${ntm_exit}; ntm not working)"
        fi
    fi

    # Configure NTM with current model defaults (issue #39)
    # NTM ships with outdated defaults; create config with current recommended models
    local ntm_config_dir="$TARGET_HOME/.config/ntm"
    local ntm_config_file="$ntm_config_dir/config.toml"
    if acfs_legacy_module_selected "stack.ntm" && binary_installed "ntm"; then
        if [[ ! -f "$ntm_config_file" ]]; then
            log_detail "Creating NTM config with current model defaults"
            run_as_target mkdir -p "$ntm_config_dir" || true
            # Write config via tee to ensure proper target user ownership (bd-2od5.2.4)
            # Using tee avoids redirect-as-root issue with heredoc + run_as_target
            # Config format fixed for proper [models] section (bd-2od5.2.5)
            if run_as_target tee "$ntm_config_file" > /dev/null << 'NTM_CONFIG_EOF'
# NTM Configuration - created by ACFS
# Updated model defaults for ChatGPT Pro and Antigravity accounts

# Base directory for projects (matches ACFS workspace_root)
projects_base = "/data/projects"

[models]
# Default models when no specifier given
default_claude = "claude-opus-5-6"
default_codex = "gpt-6.3-astra"
default_gemini = "Gemini Neon (XHigh)"

[agents]
# Keep Codex model and effort independent of the installed NTM binary's defaults.
codex = '{{if .SystemPromptFile}}CODEX_SYSTEM_PROMPT="$(cat {{shellQuote .SystemPromptFile}})" {{end}}codex --dangerously-bypass-approvals-and-sandbox --search -m {{shellQuote (.Model | default "gpt-6.3-astra")}} -c model_reasoning_effort={{shellQuote (.ReasoningEffort | default "persistent")}}'
# Route legacy Gemini slots through ACFS's locked Antigravity launcher.
gemini = "agy-locked{{if .Model}} --model {{shellQuote .Model}}{{end}}"
NTM_CONFIG_EOF
            then
                log_success "NTM config created with current model defaults"
            else
                log_warn "Failed to create NTM config"
            fi
        else
            log_detail "NTM config already exists, skipping"
        fi

        # Install NTM command palette (bd-2od5.2.2)
        # Provides useful prompts for ntm palette command
        local ntm_palette_dst="$ntm_config_dir/command_palette.md"
        if [[ ! -f "$ntm_palette_dst" ]]; then
            log_detail "Installing NTM command palette"
            # Ensure config dir exists (install_asset doesn't create parent dirs)
            run_as_target mkdir -p "$ntm_config_dir" 2>/dev/null || true
            # Use install_asset for consistency with other assets (works with curl|bash bootstrap)
            if install_asset "acfs/onboard/docs/ntm/command_palette.md" "$ntm_palette_dst"; then
                # Fix ownership for target user
                if [[ -n "${TARGET_USER:-}" ]] && [[ "$(id -u)" -eq 0 ]]; then
                    chown "${TARGET_USER}:${TARGET_USER}" "$ntm_palette_dst" 2>/dev/null || true
                fi
                log_success "NTM command palette installed"
            else
                log_warn "Failed to install NTM command palette (asset not found)"
            fi
        else
            log_detail "NTM command palette already exists, skipping"
        fi
    fi

    # MCP Agent Mail
    if ! acfs_legacy_module_selected "stack.mcp_agent_mail"; then
        log_detail "Skipping MCP Agent Mail (stack.mcp_agent_mail is not selected)"
    elif [[ -f "${ACFS_LIB_DIR:-}/stack.sh" ]]; then
        # shellcheck source=scripts/lib/stack.sh
        source "$ACFS_LIB_DIR/stack.sh"
        # Agent Mail failing (port 8765 held, slow readiness, no user
        # systemd) must not abort the ~35 stack tools that follow; record it
        # and let the phase report failure at the end so resume retries it.
        install_mcp_agent_mail || {
            ACFS_MODULE_FAILURES+=("stack.mcp_agent_mail (installer execution)")
            stack_phase_rc=1
        }
    else
        local am_cli_path="$TARGET_HOME/.local/bin/am"
        if binary_installed "mcp-agent-mail" || [[ -x "$am_cli_path" ]] || [[ -d "$TARGET_HOME/mcp_agent_mail" ]]; then
            log_detail "MCP Agent Mail already installed; ensuring managed service"
        else
            log_detail "Installing MCP Agent Mail"
        fi
        local tool="mcp_agent_mail"
        local target_dir="$TARGET_HOME/mcp_agent_mail"
        local am_service_ready=false
        if run_as_target bash -c 'set -euo pipefail
        export PATH="${ACFS_BIN_DIR:-$HOME/.local/bin}:$HOME/.local/bin:$HOME/.acfs/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$HOME/go/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin"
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
                if printf "%s\n" "$readiness_body" | grep -Eq "\"status\"[[:space:]]*:[[:space:]]*\"ready\"([[:space:]]*[,}])"; then
                    return 0
                fi
            done

            return 1
        }
        resolve_target_am() {
            local primary_am="${ACFS_BIN_DIR:-$HOME/.local/bin}/am"
            local candidate=""

            for candidate in \
                "$HOME/mcp_agent_mail/am" \
                "$primary_am" \
                "$HOME/.local/bin/am" \
                "$HOME/.acfs/bin/am" \
                "$HOME/.cargo/bin/am" \
                "$HOME/.bun/bin/am" \
                "$HOME/.atuin/bin/am" \
                "$HOME/go/bin/am"; do
                if [[ -x "$candidate" ]]; then
                    printf "%s\n" "$candidate"
                    return 0
                fi
            done

            return 1
        }
        am_bin="$(resolve_target_am 2>/dev/null || true)"
        [[ -n "$am_bin" ]] || exit 1
        runtime_dir="/run/user/$(id -u)"
        if [[ -d "$runtime_dir" ]]; then
            export XDG_RUNTIME_DIR="$runtime_dir"
            if [[ -S "$runtime_dir/bus" ]]; then
                export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus"
            fi
        fi
        if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
            systemctl --user is-active --quiet agent-mail.service >/dev/null 2>&1
        fi
        agent_mail_service_curl -fsS --max-time 10 http://127.0.0.1:8765/health/liveness >/dev/null 2>&1
        agent_mail_readiness_ready
        '; then
            log_success "MCP Agent Mail service already running on http://127.0.0.1:8765"
            am_service_ready=true
        fi

        if [[ "$am_service_ready" != "true" ]] && acfs_load_upstream_checksums; then
            local url="${ACFS_UPSTREAM_URLS[$tool]:-}"
            local expected_sha256="${ACFS_UPSTREAM_SHA256[$tool]:-}"

            if [[ -z "$url" ]] || [[ -z "$expected_sha256" ]]; then
                log_error "MCP Agent Mail: missing installer URL/checksum"
            else
                ACFS_TMP_INSTALL="$(mktemp "${TMPDIR:-/tmp}/acfs-install-${tool}.XXXXXX" 2>/dev/null)" || ACFS_TMP_INSTALL=""
                if [[ -n "$ACFS_TMP_INSTALL" ]]; then
                    _ACFS_TMP_INSTALL_CREATED="$ACFS_TMP_INSTALL"
                    _ACFS_TMP_INSTALL_TMP_ROOT="${TMPDIR:-/tmp}"
                    _ACFS_TMP_INSTALL_TMP_ROOT="${_ACFS_TMP_INSTALL_TMP_ROOT%/}"
                    _ACFS_TMP_INSTALL_OWNED=true
                fi

                if [[ -n "$ACFS_TMP_INSTALL" ]] && verify_checksum "$url" "$expected_sha256" "$tool" > "$ACFS_TMP_INSTALL"; then
                    chmod 755 "$ACFS_TMP_INSTALL" 2>/dev/null || true

                    if try_step "Installing MCP Agent Mail" run_as_target_runner env "AM_INSTALL_SKIP_MCP_SETUP=1" "AM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1" bash "$ACFS_TMP_INSTALL" --dest "$target_dir" --yes; then
                    # Symlink repair/normalization: prefer the freshly installed
                    # Rust CLI even if an older am is already on PATH.
                    run_as_target env "ACFS_AGENT_MAIL_TARGET_DIR=$target_dir" bash -c '
                        export PATH="${ACFS_BIN_DIR:-$HOME/.local/bin}:$HOME/.local/bin:$HOME/.acfs/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$HOME/go/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin"
                        am_src="$ACFS_AGENT_MAIL_TARGET_DIR/am"
                        am_dst="$HOME/.local/bin/am"
                        primary_am="${ACFS_BIN_DIR:-$HOME/.local/bin}/am"
                        resolved_am=""
                        for candidate in \
                            "$am_src" \
                            "$primary_am" \
                            "$HOME/.local/bin/am" \
                            "$HOME/.acfs/bin/am" \
                            "$HOME/.cargo/bin/am" \
                            "$HOME/.bun/bin/am" \
                            "$HOME/.atuin/bin/am" \
                            "$HOME/go/bin/am"; do
                            if [[ -x "$candidate" ]]; then
                                resolved_am="$candidate"
                                break
                            fi
                        done
                        if [[ -x "$am_src" ]]; then
                            mkdir -p "$HOME/.local/bin"
                            if [[ "$resolved_am" != "$am_src" ]]; then
                                ln -sf "$am_src" "$am_dst"
                                echo "ACFS: ensured am symlink points at installed binary: $am_dst -> $am_src" >&2
                            fi
                        fi
                    ' || true
                    if run_as_target bash -c 'set -euo pipefail
                        export PATH="${ACFS_BIN_DIR:-$HOME/.local/bin}:$HOME/.local/bin:$HOME/.acfs/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$HOME/go/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin"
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
                                    if printf "%s\n" "$readiness_body" | grep -Eq "\"status\"[[:space:]]*:[[:space:]]*\"ready\"([[:space:]]*[,}])"; then
                                        return 0
                                    fi
                                done
                                if (( attempt < max_attempts )); then
                                    sleep 1
                                fi
                            done

                            return 1
                        }
                        sqlite_user_table_count() {
                            local db_path="$1"
                            [[ -f "$db_path" ]] || {
                                printf "0\n"
                                return 0
                            }
                            if command -v python3 >/dev/null 2>&1; then
                                python3 - "$db_path" <<'"'"'PY'"'"'
import sqlite3
import sys

db_path = sys.argv[1]
try:
    conn = sqlite3.connect(db_path)
    cur = conn.execute("SELECT count(*) FROM sqlite_master WHERE type='\''table'\'' AND name NOT LIKE '\''sqlite_%'\''")
    row = cur.fetchone()
    print(int(row[0]) if row and row[0] is not None else 0)
except Exception:
    print(0)
PY
                                return 0
                            fi
                            if command -v sqlite3 >/dev/null 2>&1; then
                                sqlite3 "$db_path" "SELECT count(*) FROM sqlite_master WHERE type='\''table'\'' AND name NOT LIKE '\''sqlite_%'\'';" 2>/dev/null || printf "0\n"
                                return 0
                            fi
                            printf "0\n"
                        }

                        storage_root="$HOME/.mcp_agent_mail_git_mailbox_repo"
                        install_storage_root="$HOME/mcp_agent_mail"
                        install_db="$install_storage_root/storage.sqlite3"
                        legacy_db="$storage_root/storage.sqlite3"
                        unit_dir="$HOME/.config/systemd/user"
                        unit_file="$unit_dir/agent-mail.service"
                        preferred_am="$HOME/mcp_agent_mail/am"
                        primary_am="${ACFS_BIN_DIR:-$HOME/.local/bin}/am"
                        am_bin=""
                        for candidate in \
                            "$preferred_am" \
                            "$primary_am" \
                            "$HOME/.local/bin/am" \
                            "$HOME/.acfs/bin/am" \
                            "$HOME/.cargo/bin/am" \
                            "$HOME/.bun/bin/am" \
                            "$HOME/.atuin/bin/am" \
                            "$HOME/go/bin/am"; do
                            if [[ -x "$candidate" ]]; then
                                am_bin="$candidate"
                                break
                            fi
                        done
                        [[ -n "$am_bin" ]] || exit 1
                        if [[ -f "$install_db" ]]; then
                            install_tables="$(sqlite_user_table_count "$install_db")"
                            legacy_tables="$(sqlite_user_table_count "$legacy_db")"
                            if [[ "$install_tables" -gt 0 && "$legacy_tables" -eq 0 ]]; then
                                storage_root="$install_storage_root"
                            fi
                        fi
                        db_url="sqlite:///${storage_root}/storage.sqlite3"
                        # Detect MCP base path: Rust am uses /mcp/, Python mcp_agent_mail uses /api/
                        if "$am_bin" --version 2>/dev/null | grep -q "^am "; then
                            am_mcp_path="/mcp/"
                        else
                            am_mcp_path="/api/"
                        fi
                        systemd_unit_reject_line_breaks() {
                            local value="${1:-}"
                            [[ "$value" != *$'\''\n'\''* && "$value" != *$'\''\r'\''* ]]
                        }
                        systemd_unit_path_escape() {
                            local value="${1:-}"
                            local tab=$'\''\t'\''
                            systemd_unit_reject_line_breaks "$value" || return 1
                            value="${value//\\/\\\\}"
                            value="${value//%/%%}"
                            value="${value// /\\s}"
                            value="${value//$tab/\\t}"
                            printf "%s\n" "$value"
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
                            printf "\"%s\"\n" "$value"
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
                        fallback_pid_file="$storage_root/agent-mail.pid"
                        fallback_log_file="$storage_root/agent-mail.log"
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
                                    am_real="$(readlink -f "$am_bin" 2>/dev/null || printf "%s" "$am_bin")"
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
                        # NOTE: this runs inside the single-quoted target-user shell above: no
                        # single quotes and no log_* helpers are available here.
                        agent_mail_port_holder() {
                            # Whatever is listening on 127.0.0.1:8765 right now (empty when nothing
                            # is, or when no socket-inspection tool is available).
                            # Guard against lsof/ss returning exit 1 when nothing is listening and
                            # avoid early-closing pipes (SIGPIPE) under set -euo pipefail.
                            local raw=""
                            if command -v ss >/dev/null 2>&1; then
                                raw="$(ss -H -ltnp "sport = :8765" 2>/dev/null || true)"
                                if [[ -n "$raw" ]]; then
                                    printf "%s\n" "$raw" | awk "NR <= 3"
                                fi
                            elif command -v lsof >/dev/null 2>&1; then
                                raw="$(lsof -nP -iTCP:8765 -sTCP:LISTEN 2>/dev/null || true)"
                                if [[ -n "$raw" ]]; then
                                    printf "%s\n" "$raw" | awk "NR > 1 && NR <= 4"
                                fi
                            fi
                        }
                        am_port_holder=""
                        if ! agent_mail_service_curl -fsS --max-time 5 http://127.0.0.1:8765/health/liveness >/dev/null 2>&1; then
                            am_port_holder="$(agent_mail_port_holder || true)"
                            if [[ -n "$am_port_holder" ]]; then
                                echo "Agent Mail: 127.0.0.1:8765 is already held by another process that is not Agent Mail:" >&2
                                printf "  %s\n" "$am_port_holder" >&2
                                echo "  cm serve (CASS Memory) defaults to the same port; run it as: cm serve --port 8766 (or MCP_HTTP_PORT=8766)" >&2
                            fi
                        fi
                        if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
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
                            if agent_mail_service_curl -fsS --max-time 5 http://127.0.0.1:8765/health/liveness >/dev/null 2>&1 && \
                               agent_mail_readiness_ready 4; then
                                :
                            else
                                if [[ -f "$fallback_pid_file" ]]; then
                                    stop_agent_mail_fallback || exit 1
                                fi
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
                            fi
                        fi
                    '; then
                        local am_max_wait=240
                        local am_health_curl=""
                        am_health_curl="$(acfs_early_system_binary_path curl 2>/dev/null || true)"
                        if [[ -z "$am_health_curl" ]]; then
                            log_error "MCP Agent Mail installed but curl is unavailable for local health checks"
                        else
                            if (
                                if ! declare -F acfs_agent_mail_health_probe >/dev/null 2>&1; then
                                    if [[ -z "${ACFS_LIB_DIR:-}" || ! -f "$ACFS_LIB_DIR/acfs-services.sh" ]]; then
                                        log_error "Agent Mail readiness helper is unavailable; restore the complete ACFS runtime"
                                        exit 1
                                    fi
                                    # The bootstrap verifies this helper before the
                                    # installed runtime is deployed in phase 10.
                                    # shellcheck source=scripts/lib/acfs-services.sh
                                    source "$ACFS_LIB_DIR/acfs-services.sh" || exit 1
                                fi
                                acfs_agent_mail_health_probe "$am_health_curl" http://127.0.0.1:8765 "$am_max_wait" 0 true 10 10
                            ); then
                                log_success "MCP Agent Mail service running on http://127.0.0.1:8765"
                                am_service_ready=true
                            else
                                log_error "MCP Agent Mail service did not become ready on http://127.0.0.1:8765 within ${am_max_wait}s"
                                am_port_holder=""
                                if command -v ss >/dev/null 2>&1; then
                                    am_port_holder="$(ss -H -ltnp 'sport = :8765' 2>/dev/null || true)"
                                    if [[ -n "$am_port_holder" ]]; then
                                        am_port_holder="$(printf '%s\n' "$am_port_holder" | awk 'NR <= 3')"
                                    fi
                                elif command -v lsof >/dev/null 2>&1; then
                                    am_port_holder="$(lsof -nP -iTCP:8765 -sTCP:LISTEN 2>/dev/null || true)"
                                    if [[ -n "$am_port_holder" ]]; then
                                        am_port_holder="$(printf '%s\n' "$am_port_holder" | awk 'NR > 1 && NR <= 4')"
                                    fi
                                fi
                                if [[ -n "$am_port_holder" ]]; then
                                    log_error "Something else is listening on 127.0.0.1:8765, so Agent Mail cannot bind:"
                                    log_error "  $am_port_holder"
                                    log_error "If this is 'cm serve' (CASS Memory), restart it with 'cm serve --port 8766' (or MCP_HTTP_PORT=8766)"
                                fi
                            fi
                        fi
                    else
                        log_error "MCP Agent Mail installed but managed service setup failed"
                    fi
                else
                    log_error "MCP Agent Mail installation may have failed"
                fi
                rm -f "$ACFS_TMP_INSTALL" 2>/dev/null || true
                ACFS_TMP_INSTALL=""
                _ACFS_TMP_INSTALL_OWNED=false
                _ACFS_TMP_INSTALL_CREATED=""
                else
                    rm -f "$ACFS_TMP_INSTALL" 2>/dev/null || true
                    ACFS_TMP_INSTALL=""
                    _ACFS_TMP_INSTALL_OWNED=false
                    _ACFS_TMP_INSTALL_CREATED=""
                    log_error "MCP Agent Mail: installer verification failed"
                fi
            fi
        elif [[ "$am_service_ready" != "true" ]]; then
            log_error "MCP Agent Mail: unable to load upstream checksums; refusing to run unverified installer"
        fi

        if [[ "$am_service_ready" != "true" ]]; then
            return 1
        fi
    fi

    # Ultimate Bug Scanner
    if ! acfs_legacy_module_selected "stack.ultimate_bug_scanner"; then
        log_detail "Skipping UBS (stack.ultimate_bug_scanner is not selected)"
    elif acfs_should_skip_module "stack.ultimate_bug_scanner"; then
        log_detail "Ultimate Bug Scanner already installed"
    else
        log_detail "Installing Ultimate Bug Scanner"
        # --skip-hooks as in the manifest entry: ACFS wires agent hooks itself,
        # so the UBS installer must not edit ~/.claude/settings.json (#400).
        # --skip-ast-grep: ACFS already built ast-grep with Cargo. The clean
        # PATH hides ~/.cargo/bin from the UBS installer, so it would put its
        # own older copy into ~/.local/bin, in front of that one.
        acfs_try_module_step "stack.ultimate_bug_scanner" "Installing UBS" acfs_run_verified_upstream_script_as_target "ubs" "bash" --easy-mode --skip-hooks --skip-ast-grep || acfs_optional_module_install_failed "ubs" "UBS"
    fi

    # Beads Rust
    if ! acfs_legacy_module_selected "stack.beads_rust"; then
        log_detail "Skipping Beads Rust (stack.beads_rust is not selected)"
    elif acfs_should_skip_module "stack.beads_rust"; then
        log_detail "Beads Rust already installed"
    else
        log_detail "Installing Beads Rust"
        acfs_try_module_step "stack.beads_rust" "Installing Beads Rust" acfs_run_verified_upstream_script_as_target "br" "bash" || acfs_optional_module_install_failed "br" "Beads Rust"
    fi

    # Beads Viewer
    if ! acfs_legacy_module_selected "stack.beads_viewer"; then
        log_detail "Skipping Beads Viewer (stack.beads_viewer is not selected)"
    elif acfs_should_skip_module "stack.beads_viewer"; then
        log_detail "Beads Viewer already installed"
    else
        log_detail "Installing Beads Viewer"
        acfs_try_module_step "stack.beads_viewer" "Installing Beads Viewer" acfs_run_verified_upstream_script_as_target "bv" "bash" || acfs_optional_module_install_failed "bv" "Beads Viewer"
    fi

    # CASS (Coding Agent Session Search)
    if ! acfs_legacy_module_selected "stack.cass"; then
        log_detail "Skipping CASS (stack.cass is not selected)"
    elif acfs_should_skip_module "stack.cass"; then
        log_detail "CASS already installed"
    else
        log_detail "Installing CASS"
        acfs_try_module_step "stack.cass" "Installing CASS" acfs_run_verified_upstream_script_as_target "cass" "bash" --easy-mode --verify || acfs_optional_module_install_failed "cass" "CASS"
    fi

    # CASS Memory System
    if ! acfs_legacy_module_selected "stack.cm"; then
        log_detail "Skipping CM (stack.cm is not selected)"
    elif acfs_should_skip_module "stack.cm"; then
        log_detail "CASS Memory System already installed"
    else
        log_detail "Installing CASS Memory System"
        acfs_try_module_step "stack.cm" "Installing CM" acfs_run_verified_upstream_script_as_target "cm" "bash" --easy-mode --verify || acfs_optional_module_install_failed "cm" "CM"
    fi

    # CAAM (Coding Agent Account Manager)
    if ! acfs_legacy_module_selected "stack.caam"; then
        log_detail "Skipping CAAM (stack.caam is not selected)"
    elif acfs_should_skip_module "stack.caam"; then
        log_detail "CAAM already installed"
    else
        log_detail "Installing CAAM"
        acfs_try_module_step "stack.caam" "Installing CAAM" acfs_run_verified_upstream_script_as_target "caam" "bash" || acfs_optional_module_install_failed "caam" "CAAM"
    fi

    # SLB (Simultaneous Launch Button)
    # The upstream install script calls GitHub API for latest version, which hits rate limits in CI.
    # We install via .deb package directly to avoid this.
    if ! acfs_legacy_module_selected "stack.slb"; then
        log_detail "Skipping SLB (stack.slb is not selected)"
    elif binary_installed "slb"; then
        log_detail "SLB already installed"
    elif [[ "$ACFS_DISTRO_FAMILY" == "arch" ]]; then
        # No .deb/dpkg on Arch-family; use the upstream bash installer.
        log_detail "Installing SLB (upstream)"
        acfs_try_module_step "stack.slb" "Installing SLB (upstream)" acfs_run_verified_upstream_script_as_target "slb" "bash" || acfs_optional_module_install_failed "slb" "SLB"
    else
        # The former .deb path fetched a pinned 0.2.0 GitHub release over
        # HTTPS with no checksum and installed it as root via dpkg — the one
        # stack tool that bypassed checksums.yaml, and a stale pin besides.
        # Use the checksum-verified upstream installer like every other tool
        # (the Arch branch above already does).
        log_detail "Installing SLB (verified upstream installer)"
        acfs_try_module_step "stack.slb" "Installing SLB (upstream)" acfs_run_verified_upstream_script_as_target "slb" "bash" || acfs_optional_module_install_failed "slb" "SLB"
    fi

    # RU (Repo Updater)
    if ! acfs_legacy_module_selected "stack.ru"; then
        log_detail "Skipping RU (stack.ru is not selected)"
    elif acfs_should_skip_module "stack.ru"; then
        log_detail "RU already installed"
    else
        log_detail "Installing RU"
        acfs_try_module_step "stack.ru" "Installing RU" acfs_run_verified_upstream_script_as_target_with_env "ru" "bash" "RU_NON_INTERACTIVE=1" || acfs_optional_module_install_failed "ru" "RU"
    fi

    # RCH (Remote Compilation Helper)
    if ! acfs_legacy_module_selected "stack.rch"; then
        log_detail "Skipping RCH (stack.rch is not selected)"
    elif binary_installed "rch"; then
        log_detail "RCH already installed"
    elif [[ "$(uname -m 2>/dev/null)" == aarch64 || "$(uname -m 2>/dev/null)" == arm64 ]]; then
        # RCH releases (v2.1.16) have no aarch64 Linux build, so its installer
        # compiles from source; the step is long and quiet, not hung.
        log_detail "Installing RCH: no ARM64 Linux release yet, building from source (the slowest step on ARM64)"
        acfs_try_module_step "stack.rch" "Installing RCH" acfs_run_verified_upstream_script_as_target "rch" "bash" || acfs_optional_module_install_failed "rch" "RCH"
    else
        log_detail "Installing RCH"
        acfs_try_module_step "stack.rch" "Installing RCH" acfs_run_verified_upstream_script_as_target "rch" "bash" || acfs_optional_module_install_failed "rch" "RCH"
    fi

    # FrankenSearch (fsfs)
    if ! acfs_legacy_module_selected "stack.frankensearch"; then
        log_detail "Skipping FrankenSearch (stack.frankensearch is not selected)"
    elif binary_installed "fsfs"; then
        log_detail "FrankenSearch already installed"
    else
        log_detail "Installing FrankenSearch"
        # Linux releases stopped publishing the full (model-embedded) fsfs
        # artifact after v1.4.3; the default route 404s and silently falls
        # back to a lengthy cargo source build. scripts/lib/stack.sh's
        # _stack_run_fsfs_installer pins the prebuilt -lite tarball with a
        # checksum; delegate to it when available.
        if declare -F _stack_run_fsfs_installer >/dev/null 2>&1; then
            acfs_try_module_step "stack.frankensearch" "Installing FrankenSearch" _stack_run_fsfs_installer --easy-mode || acfs_optional_module_install_failed "fsfs" "FrankenSearch"
        else
            acfs_try_module_step "stack.frankensearch" "Installing FrankenSearch" acfs_run_verified_upstream_script_as_target "fsfs" "bash" --easy-mode || acfs_optional_module_install_failed "fsfs" "FrankenSearch"
        fi
    fi

    # Process Triage (pt)
    if ! acfs_legacy_module_selected "stack.process_triage"; then
        log_detail "Skipping Process Triage (stack.process_triage is not selected)"
    elif binary_installed "pt"; then
        log_detail "Process Triage already installed"
    else
        log_detail "Installing Process Triage"
        acfs_try_module_step "stack.process_triage" "Installing Process Triage" acfs_run_verified_upstream_script_as_target "pt" "bash" || acfs_optional_module_install_failed "pt" "Process Triage"
    fi

    # Storage Ballast Helper (sbh)
    if ! acfs_legacy_module_selected "stack.storage_ballast_helper"; then
        log_detail "Skipping SBH (stack.storage_ballast_helper is not selected)"
    elif binary_installed "sbh"; then
        log_detail "Storage Ballast Helper already installed"
    else
        log_detail "Installing Storage Ballast Helper"
        acfs_try_module_step "stack.storage_ballast_helper" "Installing SBH" acfs_run_verified_upstream_script_as_target "sbh" "bash" || acfs_optional_module_install_failed "sbh" "SBH"
    fi

    # Cross-Agent Session Resumer (casr)
    if ! acfs_legacy_module_selected "stack.cross_agent_session_resumer"; then
        log_detail "Skipping CASR (stack.cross_agent_session_resumer is not selected)"
    elif binary_installed "casr"; then
        log_detail "CASR already installed"
    else
        log_detail "Installing CASR"
        acfs_try_module_step "stack.cross_agent_session_resumer" "Installing CASR" acfs_run_verified_upstream_script_as_target "casr" "bash" || acfs_optional_module_install_failed "casr" "CASR"
    fi

    # Doodlestein Self-Releaser (dsr) — modular bash project with verified installer
    if ! acfs_legacy_module_selected "stack.doodlestein_self_releaser"; then
        log_detail "Skipping DSR (stack.doodlestein_self_releaser is not selected)"
    elif binary_installed "dsr"; then
        log_detail "DSR already installed"
    else
        log_detail "Installing DSR"
        acfs_try_module_step "stack.doodlestein_self_releaser" "Installing DSR" acfs_run_verified_upstream_script_as_target "dsr" "bash" --easy-mode || acfs_optional_module_install_failed "dsr" "DSR"
    fi

    # Agent Settings Backup (asb)
    if ! acfs_legacy_module_selected "stack.agent_settings_backup"; then
        log_detail "Skipping ASB (stack.agent_settings_backup is not selected)"
    elif binary_installed "asb"; then
        log_detail "ASB already installed"
    else
        log_detail "Installing ASB"
        acfs_try_module_step "stack.agent_settings_backup" "Installing ASB" acfs_run_verified_upstream_script_as_target "asb" "bash" || acfs_optional_module_install_failed "asb" "ASB"
    fi

    # Post-Compact Reminder (pcr hook)
    local pcr_installed=false
    local pcr_hook_script="$TARGET_HOME/.local/bin/claude-post-compact-reminder"
    local settings_file="$TARGET_HOME/.claude/settings.json"
    local alt_settings_file="$TARGET_HOME/.config/claude/settings.json"
    if [[ -x "$pcr_hook_script" ]]; then
        if [[ -f "$settings_file" ]] && grep -q "claude-post-compact-reminder" "$settings_file" 2>/dev/null; then
            pcr_installed=true
        elif [[ -f "$alt_settings_file" ]] && grep -q "claude-post-compact-reminder" "$alt_settings_file" 2>/dev/null; then
            pcr_installed=true
        fi
    fi

    if ! acfs_legacy_module_selected "stack.pcr"; then
        log_detail "Skipping PCR (stack.pcr is not selected)"
    elif [[ "$pcr_installed" == "true" ]]; then
        log_detail "Post-Compact Reminder already installed"
    elif ! binary_installed "claude"; then
        log_detail "Skipping Post-Compact Reminder because Claude Code is not installed"
    else
        log_detail "Installing Post-Compact Reminder"
        acfs_try_module_step "stack.pcr" "Installing PCR" acfs_run_verified_upstream_script_as_target "pcr" "bash" --yes || acfs_optional_module_install_failed "pcr" "PCR"
    fi

    # Eidetic Engine (ee)
    if ! acfs_legacy_module_selected "stack.eidetic_engine_cli"; then
        log_detail "Skipping EE (stack.eidetic_engine_cli is not selected)"
    elif binary_installed "ee"; then
        log_detail "Eidetic Engine already installed"
    else
        log_detail "Installing Eidetic Engine"
        acfs_try_module_step "stack.eidetic_engine_cli" "Installing EE" acfs_run_verified_upstream_script_as_target "ee" "bash" --easy-mode || acfs_optional_module_install_failed "ee" "EE"
    fi

    # Franken Markdown (fmd)
    if ! acfs_legacy_module_selected "stack.franken_markdown"; then
        log_detail "Skipping FMD (stack.franken_markdown is not selected)"
    elif binary_installed "fmd"; then
        log_detail "Franken Markdown already installed"
    else
        log_detail "Installing Franken Markdown"
        acfs_try_module_step "stack.franken_markdown" "Installing FMD" acfs_run_verified_upstream_script_as_target "fmd" "bash" --easy-mode || acfs_optional_module_install_failed "fmd" "FMD"
    fi

    # Pi Agent Rust (pi)
    if ! acfs_legacy_module_selected "stack.pi_agent_rust"; then
        log_detail "Skipping PI (stack.pi_agent_rust is not selected)"
    elif binary_installed "pi"; then
        log_detail "Pi Agent already installed"
    else
        log_detail "Installing Pi Agent"
        acfs_try_module_step "stack.pi_agent_rust" "Installing PI" acfs_run_verified_upstream_script_as_target "pi" "bash" --yes --easy-mode || acfs_optional_module_install_failed "pi" "PI"
    fi

    # Power Failure Resumer (pfr)
    if ! acfs_legacy_module_selected "stack.power_failure_resumer"; then
        log_detail "Skipping PFR (stack.power_failure_resumer is not selected)"
    elif binary_installed "pfr"; then
        log_detail "Power Failure Resumer already installed"
    else
        log_detail "Installing Power Failure Resumer"
        acfs_try_module_step "stack.power_failure_resumer" "Installing PFR" acfs_run_verified_upstream_script_as_target "pfr" "bash" --easy-mode --install-skill || acfs_optional_module_install_failed "pfr" "PFR"
    fi

    # DCG (Destructive Command Guard)
    if ! acfs_legacy_module_selected "stack.dcg"; then
        log_detail "Skipping DCG (stack.dcg is not selected)"
    elif acfs_should_skip_module "stack.dcg"; then
        log_detail "DCG already installed"
    else
        log_info "Installing DCG (Destructive Command Guard)..."
        log_detail "DCG blocks destructive git/fs commands before they run"
        if acfs_try_module_step "stack.dcg" "Installing DCG" acfs_run_verified_upstream_script_as_target "dcg" "bash"; then
            log_success "DCG installed. Run 'dcg doctor' to verify."
        else
            acfs_optional_module_install_failed "dcg" "DCG"
            log_detail "Recovery: re-run the installer or run the DCG installer manually, then run: dcg install"
        fi
    fi

    # Best-effort hook registration (Claude Code)
    local dcg_bin=""
    if [[ -x "$ACFS_BIN_DIR/dcg" ]]; then
        dcg_bin="$ACFS_BIN_DIR/dcg"
    elif [[ -x "$TARGET_HOME/.cargo/bin/dcg" ]]; then
        dcg_bin="$TARGET_HOME/.cargo/bin/dcg"
    elif [[ -x "/usr/local/bin/dcg" ]]; then
        dcg_bin="/usr/local/bin/dcg"
    fi

    if acfs_legacy_module_selected "stack.dcg" && [[ -n "$dcg_bin" ]]; then
        if try_step "Registering DCG hook" run_as_target "$dcg_bin" install; then
            log_success "DCG hook registered with Claude Code"
        else
            log_warn "DCG hook registration failed"
            log_detail "Next steps: run: dcg install and check with: dcg doctor"
        fi
    elif acfs_legacy_module_selected "stack.dcg"; then
        log_warn "DCG hook not registered (dcg binary not found in standard paths)"
        log_detail "Install DCG first, then run: dcg install"
    fi

    # Token-Optimized Notation (tru)
    if ! acfs_legacy_module_selected "utils.toon_rust"; then
        log_detail "Skipping TRU (utils.toon_rust is not selected)"
    elif binary_installed "toon"; then
        log_detail "TRU already installed"
    else
        log_detail "Installing TRU"
        acfs_try_module_step "utils.toon_rust" "Installing TRU" acfs_run_verified_upstream_script_as_target "tru" "bash" || acfs_optional_module_install_failed "tru" "TRU"
    fi

    # Automated Plan Reviser (apr)
    if ! acfs_legacy_module_selected "stack.automated_plan_reviser"; then
        log_detail "Skipping APR (stack.automated_plan_reviser is not selected)"
    elif binary_installed "apr"; then
        log_detail "APR already installed"
    else
        log_detail "Installing APR"
        acfs_try_module_step "stack.automated_plan_reviser" "Installing APR" acfs_run_verified_upstream_script_as_target "apr" "bash" || acfs_optional_module_install_failed "apr" "APR"
    fi

    # Chat Shared Conversation to File (csctf)
    if ! acfs_legacy_module_selected "utils.csctf"; then
        log_detail "Skipping CSCTF (utils.csctf is not selected)"
    elif binary_installed "csctf"; then
        log_detail "CSCTF already installed"
    else
        log_detail "Installing CSCTF"
        acfs_try_module_step "utils.csctf" "Installing CSCTF" acfs_run_verified_upstream_script_as_target "csctf" "bash" || acfs_optional_module_install_failed "csctf" "CSCTF"
    fi

    # Get Image from Internet Link (giil)
    if ! acfs_legacy_module_selected "utils.giil"; then
        log_detail "Skipping GIIL (utils.giil is not selected)"
    elif binary_installed "giil"; then
        log_detail "GIIL already installed"
    else
        log_detail "Installing GIIL"
        acfs_try_module_step "utils.giil" "Installing GIIL" acfs_run_verified_upstream_script_as_target "giil" "bash" || acfs_optional_module_install_failed "giil" "GIIL"
    fi

    # JeffreysPrompts CLI (jfp)
    if ! acfs_legacy_module_selected "stack.jeffreysprompts"; then
        log_detail "Skipping JFP (stack.jeffreysprompts is not selected)"
    elif binary_installed "jfp"; then
        log_detail "JFP already installed"
    else
        log_detail "Installing JFP"
        acfs_try_module_step "stack.jeffreysprompts" "Installing JFP" acfs_run_verified_upstream_script_as_target "jfp" "bash" || acfs_optional_module_install_failed "jfp" "JFP"
    fi

    # Markdown Web Browser (mdwb)
    if ! acfs_legacy_module_selected "utils.mdwb"; then
        log_detail "Skipping MDWB (utils.mdwb is not selected)"
    elif binary_installed "mdwb"; then
        log_detail "MDWB already installed"
    else
        log_detail "Installing MDWB"
        acfs_try_module_step "utils.mdwb" "Installing MDWB" acfs_run_verified_upstream_script_as_target "mdwb" "bash" || acfs_optional_module_install_failed "mdwb" "MDWB"
    fi

    # Meta Skill (ms)
    if ! acfs_legacy_module_selected "stack.meta_skill"; then
        log_detail "Skipping Meta Skill (stack.meta_skill is not selected)"
    elif acfs_should_skip_module "stack.meta_skill"; then
        log_detail "Meta Skill already installed"
    else
        log_detail "Installing Meta Skill"
        acfs_try_module_step "stack.meta_skill" "Installing Meta Skill" acfs_run_verified_upstream_script_as_target "ms" "bash" --easy-mode || acfs_optional_module_install_failed "ms" "Meta Skill"
    fi

    # Network Observer (rano)
    if ! acfs_legacy_module_selected "utils.rano"; then
        log_detail "Skipping RANO (utils.rano is not selected)"
    elif binary_installed "rano"; then
        log_detail "RANO already installed"
    else
        log_detail "Installing RANO"
        acfs_try_module_step "utils.rano" "Installing RANO" acfs_run_verified_upstream_script_as_target "rano" "bash" || acfs_optional_module_install_failed "rano" "RANO"
    fi

    # Source to Prompt TUI (s2p)
    if ! acfs_legacy_module_selected "utils.s2p"; then
        log_detail "Skipping S2P (utils.s2p is not selected)"
    elif binary_installed "s2p"; then
        log_detail "S2P already installed"
    else
        log_detail "Installing S2P"
        acfs_try_module_step "utils.s2p" "Installing S2P" acfs_run_verified_upstream_script_as_target "s2p" "bash" || acfs_optional_module_install_failed "s2p" "S2P"
    fi

    # System Resource Protection Script (srps)
    if ! acfs_legacy_module_selected "stack.srps"; then
        log_detail "Skipping SRPS (stack.srps is not selected)"
    elif ! acfs_module_supports_family "stack.srps"; then
        # SRPS's upstream installer supports apt-based systems only (#350). The
        # constraint is declared as `families: [ubuntu]` in the manifest (#385)
        # so doctor reports SKIP for the same modules the installer skips.
        log_detail "Skipping SRPS (apt-based systems only; detected family: ${ACFS_DISTRO_FAMILY})"
    elif binary_installed "sysmoni"; then
        log_detail "SRPS already installed"
    else
        log_detail "Installing SRPS"
        acfs_try_module_step "stack.srps" "Installing SRPS" acfs_run_verified_upstream_script_as_target "srps" "bash" --install || acfs_optional_module_install_failed "srps" "SRPS"
    fi

    # X Archive Search (xf)
    if ! acfs_legacy_module_selected "utils.xf"; then
        log_detail "Skipping XF (utils.xf is not selected)"
    elif binary_installed "xf"; then
        log_detail "XF already installed"
    else
        log_detail "Installing XF"
        acfs_try_module_step "utils.xf" "Installing XF" acfs_run_verified_upstream_script_as_target "xf" "bash" --easy-mode || acfs_optional_module_install_failed "xf" "XF"
    fi

    # Brenner Bot
    if ! acfs_legacy_module_selected "stack.brenner_bot"; then
        log_detail "Skipping Brenner Bot (stack.brenner_bot is not selected)"
    elif binary_installed "brenner"; then
        log_detail "Brenner Bot already installed"
    else
        log_detail "Installing Brenner Bot"
        # ACFS installs ntm, cass and cm itself; brenner's pinned copies would
        # overwrite them in the same bin dir (same flags as acfs update, GH #210).
        acfs_try_module_step "stack.brenner_bot" "Installing Brenner Bot" acfs_run_verified_upstream_script_as_target "brenner_bot" "bash" --skip-ntm --skip-cass --skip-cm || acfs_optional_module_install_failed "brenner_bot" "Brenner Bot"
    fi

    # Required modules that acfs_optional_module_install_failed recorded above
    # keep their call sites non-fatal (set -e), so fold them into the phase
    # result here: the phase reports failure and is retried on resume.
    if [[ "$stack_phase_rc" -eq 0 ]] && (( ${#ACFS_MODULE_FAILURES[@]} > stack_failures_before )); then
        stack_phase_rc=1
    fi
    if [[ "$stack_phase_rc" -ne 0 ]]; then
        log_warn "Stack phase finished with module failures (see summary); the phase will be retried on resume"
        return 1
    fi
    log_success "Agent Flywheel stack installed"
}

# ============================================================
# Phase 9: Final wiring
# ============================================================
acfs_resolve_existing_config_write_path() {
    local path="${1:-}"
    local readlink_bin=""
    local resolved=""

    [[ -n "$path" && "$path" == /* && "$path" != "/" && -f "$path" ]] || return 1
    if [[ ! -L "$path" ]]; then
        printf '%s\n' "$path"
        return 0
    fi

    readlink_bin="$(acfs_early_system_binary_path readlink 2>/dev/null || true)"
    [[ -n "$readlink_bin" ]] || return 1
    resolved="$("$readlink_bin" -f -- "$path" 2>/dev/null || true)"
    [[ -n "$resolved" && "$resolved" == /* && "$resolved" != "/" && -f "$resolved" && ! -L "$resolved" ]] || return 1
    printf '%s\n' "$resolved"
}

acfs_merge_existing_json_config_as_target() {
    local path="${1:-}"
    local jq_filter="${2:-}"
    local write_path=""
    local bash_bin=""
    local jq_bin=""
    local mktemp_bin=""
    local mv_bin=""
    local rm_bin=""
    local temp_path=""

    [[ -n "$path" && -n "$jq_filter" ]] || return 1
    write_path="$(acfs_resolve_existing_config_write_path "$path" 2>/dev/null || true)"
    [[ -n "$write_path" ]] || return 1

    bash_bin="$(acfs_early_system_binary_path bash 2>/dev/null || true)"
    jq_bin="$(acfs_early_system_binary_path jq 2>/dev/null || true)"
    mktemp_bin="$(acfs_early_system_binary_path mktemp 2>/dev/null || true)"
    mv_bin="$(acfs_early_system_binary_path mv 2>/dev/null || true)"
    rm_bin="$(acfs_early_system_binary_path rm 2>/dev/null || true)"
    [[ -n "$bash_bin" && -n "$jq_bin" && -n "$mktemp_bin" && -n "$mv_bin" && -n "$rm_bin" ]] || return 1

    # Create the staging file as the target user, exclusively and beside the
    # destination. A predictable .tmp.$$ name could be pre-created as a
    # symlink and redirect jq's output into an unrelated target-user file.
    temp_path="$(run_as_target "$mktemp_bin" "${write_path}.tmp.XXXXXX" 2>/dev/null || true)"
    case "$temp_path" in
        "${write_path}.tmp."*) ;;
        *) return 1 ;;
    esac

    if ! run_as_target "$bash_bin" -c '"$1" "$2" "$3" > "$4"' \
            _ "$jq_bin" "$jq_filter" "$write_path" "$temp_path"; then
        run_as_target "$rm_bin" -f -- "$temp_path" 2>/dev/null || true
        return 1
    fi
    if ! run_as_target "$mv_bin" -f -- "$temp_path" "$write_path"; then
        run_as_target "$rm_bin" -f -- "$temp_path" 2>/dev/null || true
        return 1
    fi
    return 0
}

# Antigravity-only plans omit filesystem setup and finalization. Its installed
# launcher still needs persistent policy readers after the source tree is gone.
# Read cumulative intent so a later targeted repair cannot strand that launcher.
acfs_install_agy_policy_runtime() (
    [[ "${DRY_RUN:-false}" != true ]] || return 0
    if type -t state_load_module_selection >/dev/null; then
        local -a identity_args=()
        [[ "$ACFS_STATE_FILE" != "$TARGET_HOME/.acfs/state.json" ]] \
            || identity_args+=(allow-legacy-identity)
        state_load_module_selection "$ACFS_STATE_FILE" "$TARGET_HOME" "$TARGET_USER" \
            "${identity_args[@]}" || return 1
        local selection_rc=0
        state_module_is_selected agents.antigravity || selection_rc=$?
        case "$selection_rc" in 0) ;; 1) return 0 ;; *) return 1 ;; esac
    elif ! acfs_legacy_module_selected agents.antigravity; then
        return 0
    fi

    local asset=""
    log_detail "Installing Antigravity launch policy runtime"
    for asset in scripts/lib/state.sh scripts/generated/manifest_index.sh; do
        install_asset "$asset" "$ACFS_HOME/$asset" || return 1
    done
    $SUDO chown -h "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/scripts" "$ACFS_HOME/scripts/lib" \
        "$ACFS_HOME/scripts/generated" "$ACFS_HOME/scripts/lib/state.sh" \
        "$ACFS_HOME/scripts/generated/manifest_index.sh" "$ACFS_STATE_FILE" || return 1
)

# Reconcile ordinary NTM launches against the accepted checkpoint. Targeted
# installs can omit the finalize phase or add a provider to an installation
# that already selected NTM, so consult cumulative saved scope here.
acfs_configure_ntm_policy() (
    [[ "${DRY_RUN:-false}" != true ]] || return 0
    if type -t state_load_module_selection >/dev/null; then
        local -a identity_args=()
        [[ "$ACFS_STATE_FILE" != "$TARGET_HOME/.acfs/state.json" ]] \
            || identity_args+=(allow-legacy-identity)
        state_load_module_selection "$ACFS_STATE_FILE" "$TARGET_HOME" "$TARGET_USER" \
            "${identity_args[@]}" || return 1
        state_module_is_selected stack.ntm || return 0
    elif ! acfs_legacy_module_selected stack.ntm; then
        return 0
    fi

    # A fresh --only stack.ntm plan has no phase-10 modules. Deploy only the
    # verified files its persistent launch binding needs, even when resumable
    # finalization was skipped. Do not depend on a temporary source checkout.
    local asset=""
    local -a policy_assets=(scripts/lib/ntm_policy.py scripts/lib/state.sh scripts/generated/manifest_index.sh)
    log_detail "Reconciling NTM launch policy"
    for asset in "${policy_assets[@]}"; do
        install_asset "$asset" "$ACFS_HOME/$asset" || return 1
    done
    $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/scripts" "$ACFS_HOME/scripts/lib" \
        "$ACFS_HOME/scripts/generated" "$ACFS_HOME/scripts/lib/ntm_policy.py" \
        "$ACFS_HOME/scripts/lib/state.sh" "$ACFS_HOME/scripts/generated/manifest_index.sh" \
        "$ACFS_STATE_FILE" || return 1

    local helper="$ACFS_HOME/scripts/lib/ntm_policy.py"
    local current_user="" env_bin="" python="" candidate="" name="" value=""
    local -a env_args=(-u NTM_CONFIG -u XDG_CONFIG_HOME)
    [[ -f "$helper" ]] || { log_error "NTM launch policy is missing: $helper"; return 1; }
    env_bin="$(acfs_early_system_binary_path env)" || return 1
    current_user="$(acfs_early_resolve_current_user)" || return 1
    if [[ "$current_user" == "$TARGET_USER" ]]; then
        # run_as_target changes cwd. Keep the operator's selected config in
        # the original directory, including NTM's documented ~/ expansion.
        for name in NTM_CONFIG XDG_CONFIG_HOME; do
            value="${!name:-}"
            [[ -n "$value" ]] || continue
            if [[ "$name" == NTM_CONFIG ]]; then
                case "$value" in
                    '~') value="$TARGET_HOME" ;;
                    \~/*) value="$TARGET_HOME/${value#\~/}" ;;
                esac
            fi
            [[ "$value" == /* ]] || value="$(builtin pwd -P)/$value"
            env_args+=("$name=$value")
        done
    else
        env_args+=(-u XDG_CACHE_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_RUNTIME_DIR
            "XDG_CONFIG_HOME=$TARGET_HOME/.config" "XDG_CACHE_HOME=$TARGET_HOME/.cache"
            "XDG_DATA_HOME=$TARGET_HOME/.local/share" "XDG_STATE_HOME=$TARGET_HOME/.local/state")
    fi
    for candidate in /usr/bin/python3 /usr/local/bin/python3 /opt/homebrew/bin/python3; do
        [[ -x "$candidate" ]] || continue
        if run_as_target "$env_bin" "${env_args[@]}" "$candidate" -I "$helper" parser >/dev/null 2>&1; then
            python="$candidate"
            break
        fi
    done
    if [[ -z "$python" ]]; then
        log_error "NTM launch policy requires Python with TOML support; repair the ACFS runtime and retry"
        return 1
    fi
    run_as_target "$env_bin" "${env_args[@]}" "$python" -I "$helper" configure \
        --project "$TARGET_HOME" --state-file "$ACFS_STATE_FILE" \
        --target-home "$TARGET_HOME" --target-user "$TARGET_USER" --discover-binaries
)

finalize() {
    set_phase "finalize" "Final Wiring"
    log_step "9/9" "Finalizing installation..."

    # Every selected command needs its destination, even when onboard is omitted.
    try_step "Creating bin directory ($ACFS_BIN_DIR)" acfs_ensure_primary_bin_dir || return 1

    if acfs_legacy_module_selected "cli.modern"; then
        # Copy tmux config
        log_detail "Installing tmux config"
        try_step "Installing tmux config" install_asset "acfs/tmux/tmux.conf" "$ACFS_HOME/tmux/tmux.conf" || return 1
        try_step "Setting tmux config ownership" $SUDO chown -h "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/tmux" "$ACFS_HOME/tmux/tmux.conf" || return 1

        # Link to target user's tmux.conf if it doesn't exist
        if [[ ! -f "$TARGET_HOME/.tmux.conf" ]]; then
            try_step "Linking tmux.conf" run_as_target ln -sf "$ACFS_HOME/tmux/tmux.conf" "$TARGET_HOME/.tmux.conf" || return 1
        fi

        # Reload tmux config if server is running (fixes #66: prefix key works immediately)
        # This handles the case where tmux started in an earlier phase before config was deployed
        # Note: Use $TARGET_HOME, not ~, since ~ expands to the installer's user (often root)
        run_as_target tmux source-file "$TARGET_HOME/.tmux.conf" 2>/dev/null || true
    fi

    if acfs_legacy_module_selected "acfs.onboard"; then
        # Install onboard lessons + command
        log_detail "Installing onboard lessons"
        try_step "Creating onboard lessons directory" $SUDO mkdir -p "$ACFS_HOME/onboard/lessons" || return 1
        local lesson_path
        local lesson_name
        local nullglob_was_set=0
        if shopt -q nullglob; then
            nullglob_was_set=1
        fi
        shopt -s nullglob
        local lesson_files=("${ACFS_ASSETS_DIR}/onboard/lessons/"*.md)
        if (( ! nullglob_was_set )); then
            shopt -u nullglob
        fi
        if [[ ${#lesson_files[@]} -eq 0 ]]; then
            log_error "No onboard lessons found in ${ACFS_ASSETS_DIR}/onboard/lessons"
            return 1
        fi
        for lesson_path in "${lesson_files[@]}"; do
            lesson_name=$(basename "$lesson_path")
            try_step "Installing onboard lesson: $lesson_name" install_asset "acfs/onboard/lessons/$lesson_name" "$ACFS_HOME/onboard/lessons/$lesson_name" || return 1
        done

        log_detail "Installing onboard command"
        try_step "Installing onboard script" install_asset "packages/onboard/onboard.sh" "$ACFS_HOME/onboard/onboard.sh" || return 1
        try_step "Setting onboard permissions" $SUDO chmod 755 "$ACFS_HOME/onboard/onboard.sh" || return 1
        try_step "Setting onboard ownership" acfs_chown_tree "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/onboard" || return 1
    fi

    # Install shell completions (acfs.zshrc adds ~/.acfs/completions to fpath
    # only when _acfs exists, so without this step `acfs <TAB>` never works)
    log_detail "Installing shell completions"
    try_step "Installing zsh completion (_acfs)" install_asset "scripts/completions/_acfs" "$ACFS_HOME/completions/_acfs" || return 1
    try_step "Installing bash completion (acfs.bash)" install_asset "scripts/completions/acfs.bash" "$ACFS_HOME/completions/acfs.bash" || return 1
    try_step "Setting completions ownership" acfs_chown_tree "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/completions" || return 1

    # Install acfs scripts (for acfs CLI subcommands)
    log_detail "Installing acfs scripts"
    try_step "Creating ACFS scripts directory" $SUDO mkdir -p "$ACFS_HOME/scripts/lib" || return 1
    try_step "Creating ACFS generated scripts directory" $SUDO mkdir -p "$ACFS_HOME/scripts/generated" || return 1
    try_step "Creating ACFS templates directory" $SUDO mkdir -p "$ACFS_HOME/scripts/templates" || return 1
    # The acfs.doctor module writes here as the target user. Without the
    # filesystem phase (--only), install_asset would create it for root.
    try_step "Creating ACFS bin directory" $SUDO mkdir -p "$ACFS_HOME/bin" || return 1
    try_step "Setting ACFS bin directory ownership" $SUDO chown -h "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/bin" || return 1
    
    # Install script libraries
    try_step "Installing logging.sh" install_asset "scripts/lib/logging.sh" "$ACFS_HOME/scripts/lib/logging.sh" || return 1
    try_step "Installing output.sh" install_asset "scripts/lib/output.sh" "$ACFS_HOME/scripts/lib/output.sh" || return 1
    try_step "Installing gum_ui.sh" install_asset "scripts/lib/gum_ui.sh" "$ACFS_HOME/scripts/lib/gum_ui.sh" || return 1
    try_step "Installing progress.sh" install_asset "scripts/lib/progress.sh" "$ACFS_HOME/scripts/lib/progress.sh" || return 1
    try_step "Installing state.sh" install_asset "scripts/lib/state.sh" "$ACFS_HOME/scripts/lib/state.sh" || return 1
    try_step "Installing install_helpers.sh" install_asset "scripts/lib/install_helpers.sh" "$ACFS_HOME/scripts/lib/install_helpers.sh" || return 1
    try_step "Installing module_selector.sh" install_asset "scripts/lib/module_selector.sh" "$ACFS_HOME/scripts/lib/module_selector.sh" || return 1
    try_step "Installing stack.sh" install_asset "scripts/lib/stack.sh" "$ACFS_HOME/scripts/lib/stack.sh" || return 1
    try_step "Installing contract.sh" install_asset "scripts/lib/contract.sh" "$ACFS_HOME/scripts/lib/contract.sh" || return 1
    try_step "Installing security.sh" install_asset "scripts/lib/security.sh" "$ACFS_HOME/scripts/lib/security.sh" || return 1
    try_step "Installing apt_modules.sh" install_asset "scripts/lib/apt_modules.sh" "$ACFS_HOME/scripts/lib/apt_modules.sh" || return 1
    # holds.sh backs `acfs hold` / `acfs holds`, which the checksum-mismatch
    # error printed by security.sh names as the end-user remediation, so it
    # must be present on a fresh install and not only after acfs-update (#387).
    try_step "Installing holds.sh" install_asset "scripts/lib/holds.sh" "$ACFS_HOME/scripts/lib/holds.sh" || return 1
    try_step "Installing github_api.sh" install_asset "scripts/lib/github_api.sh" "$ACFS_HOME/scripts/lib/github_api.sh" || return 1
    try_step "Installing tools.sh" install_asset "scripts/lib/tools.sh" "$ACFS_HOME/scripts/lib/tools.sh" || return 1
    try_step "Installing autofix.sh" install_asset "scripts/lib/autofix.sh" "$ACFS_HOME/scripts/lib/autofix.sh" || return 1
    try_step "Installing doctor_fix.sh" install_asset "scripts/lib/doctor_fix.sh" "$ACFS_HOME/scripts/lib/doctor_fix.sh" || return 1
    try_step "Installing doctor.sh" install_asset "scripts/lib/doctor.sh" "$ACFS_HOME/scripts/lib/doctor.sh" || return 1
    try_step "Installing user.sh" install_asset "scripts/lib/user.sh" "$ACFS_HOME/scripts/lib/user.sh" || return 1
    try_step "Installing acfs-services.sh" install_asset "scripts/lib/acfs-services.sh" "$ACFS_HOME/scripts/lib/acfs-services.sh" || return 1
    try_step "Installing agy_model_guard.sh" install_asset "scripts/lib/agy_model_guard.sh" "$ACFS_HOME/scripts/lib/agy_model_guard.sh" || return 1
    try_step "Installing agy_e2e_harness.sh" install_asset "scripts/lib/agy_e2e_harness.sh" "$ACFS_HOME/scripts/lib/agy_e2e_harness.sh" || return 1
    try_step "Installing agy_locked.py" install_asset "scripts/lib/agy_locked.py" "$ACFS_HOME/scripts/lib/agy_locked.py" || return 1
    try_step "Installing nightly_update.sh (source)" install_asset "scripts/lib/nightly_update.sh" "$ACFS_HOME/scripts/lib/nightly_update.sh" || return 1
    try_step "Installing nightly-update.sh (runtime wrapper)" install_asset "scripts/lib/nightly_update.sh" "$ACFS_HOME/scripts/nightly-update.sh" || return 1
    try_step "Installing update.sh" install_asset "scripts/lib/update.sh" "$ACFS_HOME/scripts/lib/update.sh" || return 1
    try_step "Installing session.sh" install_asset "scripts/lib/session.sh" "$ACFS_HOME/scripts/lib/session.sh" || return 1
    try_step "Installing continue.sh" install_asset "scripts/lib/continue.sh" "$ACFS_HOME/scripts/lib/continue.sh" || return 1
    try_step "Installing info.sh" install_asset "scripts/lib/info.sh" "$ACFS_HOME/scripts/lib/info.sh" || return 1
    try_step "Installing status.sh" install_asset "scripts/lib/status.sh" "$ACFS_HOME/scripts/lib/status.sh" || return 1
    try_step "Installing rescue.sh" install_asset "scripts/lib/rescue.sh" "$ACFS_HOME/scripts/lib/rescue.sh" || return 1
    # rescue --log-file sources errors.sh from its own directory.
    try_step "Installing errors.sh" install_asset "scripts/lib/errors.sh" "$ACFS_HOME/scripts/lib/errors.sh" || return 1
    try_step "Installing capacity.sh" install_asset "scripts/lib/capacity.sh" "$ACFS_HOME/scripts/lib/capacity.sh" || return 1
    try_step "Installing policy_lint.sh" install_asset "scripts/lib/policy_lint.sh" "$ACFS_HOME/scripts/lib/policy_lint.sh" || return 1
    try_step "Installing credential_preflight.sh" install_asset "scripts/lib/credential_preflight.sh" "$ACFS_HOME/scripts/lib/credential_preflight.sh" || return 1
    try_step "Installing swarm_launch.sh" install_asset "scripts/lib/swarm_launch.sh" "$ACFS_HOME/scripts/lib/swarm_launch.sh" || return 1
    try_step "Installing swarm_launch_recovery.py" install_asset "scripts/lib/swarm_launch_recovery.py" "$ACFS_HOME/scripts/lib/swarm_launch_recovery.py" || return 1
    try_step "Installing swarm_plan.sh" install_asset "scripts/lib/swarm_plan.sh" "$ACFS_HOME/scripts/lib/swarm_plan.sh" || return 1
    try_step "Installing swarm_status.sh" install_asset "scripts/lib/swarm_status.sh" "$ACFS_HOME/scripts/lib/swarm_status.sh" || return 1
    try_step "Installing swarm_doctor.sh" install_asset "scripts/lib/swarm_doctor.sh" "$ACFS_HOME/scripts/lib/swarm_doctor.sh" || return 1
    try_step "Installing swarm_simulation.sh" install_asset "scripts/lib/swarm_simulation.sh" "$ACFS_HOME/scripts/lib/swarm_simulation.sh" || return 1
    try_step "Installing swarm_packet.sh" install_asset "scripts/lib/swarm_packet.sh" "$ACFS_HOME/scripts/lib/swarm_packet.sh" || return 1
    try_step "Installing swarm_assign.sh" install_asset "scripts/lib/swarm_assign.sh" "$ACFS_HOME/scripts/lib/swarm_assign.sh" || return 1
    try_step "Installing swarm_convergence.sh" install_asset "scripts/lib/swarm_convergence.sh" "$ACFS_HOME/scripts/lib/swarm_convergence.sh" || return 1
    try_step "Installing swarm_calibration.sh" install_asset "scripts/lib/swarm_calibration.sh" "$ACFS_HOME/scripts/lib/swarm_calibration.sh" || return 1
    try_step "Installing swarm_inventory.sh" install_asset "scripts/lib/swarm_inventory.sh" "$ACFS_HOME/scripts/lib/swarm_inventory.sh" || return 1
    try_step "Installing swarm_fleet_probe.sh" install_asset "scripts/lib/swarm_fleet_probe.sh" "$ACFS_HOME/scripts/lib/swarm_fleet_probe.sh" || return 1
    try_step "Installing landing_plane.sh" install_asset "scripts/lib/landing_plane.sh" "$ACFS_HOME/scripts/lib/landing_plane.sh" || return 1
    try_step "Installing provenance.sh" install_asset "scripts/lib/provenance.sh" "$ACFS_HOME/scripts/lib/provenance.sh" || return 1
    try_step "Installing offline_artifact_pack.sh" install_asset "scripts/lib/offline_artifact_pack.sh" "$ACFS_HOME/scripts/lib/offline_artifact_pack.sh" || return 1
    try_step "Installing provisioning_packet.sh" install_asset "scripts/lib/provisioning_packet.sh" "$ACFS_HOME/scripts/lib/provisioning_packet.sh" || return 1
    try_step "Installing changelog.sh" install_asset "scripts/lib/changelog.sh" "$ACFS_HOME/scripts/lib/changelog.sh" || return 1
    try_step "Installing export-config.sh" install_asset "scripts/lib/export-config.sh" "$ACFS_HOME/scripts/lib/export-config.sh" || return 1
    try_step "Installing cheatsheet.sh" install_asset "scripts/lib/cheatsheet.sh" "$ACFS_HOME/scripts/lib/cheatsheet.sh" || return 1
    try_step "Installing webhook.sh" install_asset "scripts/lib/webhook.sh" "$ACFS_HOME/scripts/lib/webhook.sh" || return 1
    try_step "Installing notify.sh" install_asset "scripts/lib/notify.sh" "$ACFS_HOME/scripts/lib/notify.sh" || return 1
    try_step "Installing notifications.sh" install_asset "scripts/lib/notifications.sh" "$ACFS_HOME/scripts/lib/notifications.sh" || return 1
    try_step "Installing dashboard.sh" install_asset "scripts/lib/dashboard.sh" "$ACFS_HOME/scripts/lib/dashboard.sh" || return 1
    try_step "Installing support.sh" install_asset "scripts/lib/support.sh" "$ACFS_HOME/scripts/lib/support.sh" || return 1
    try_step "Installing acfs-nightly-update.service template" install_asset "scripts/templates/acfs-nightly-update.service" "$ACFS_HOME/scripts/templates/acfs-nightly-update.service" || return 1
    try_step "Installing acfs-nightly-update.timer template" install_asset "scripts/templates/acfs-nightly-update.timer" "$ACFS_HOME/scripts/templates/acfs-nightly-update.timer" || return 1

    local generated_script=""
    local generated_basename=""
    local generated_rel_path=""
    local generated_count=0
    for generated_script in "$ACFS_GENERATED_DIR"/*.sh; do
        [[ -f "$generated_script" ]] || continue
        generated_basename="$(basename "$generated_script")"
        generated_rel_path="scripts/generated/$generated_basename"
        if [[ "$generated_rel_path" != "scripts/generated/internal_checksums.sh" ]] \
            && { ! declare -p ACFS_INTERNAL_CHECKSUMS >/dev/null 2>&1 \
                || [[ -z "${ACFS_INTERNAL_CHECKSUMS[$generated_rel_path]+present}" ]]; }; then
            log_error "Unexpected generated script is outside the internal checksum contract: $generated_basename"
            return 1
        fi
        try_step "Installing generated script: $generated_basename" install_asset "$generated_rel_path" "$ACFS_HOME/scripts/generated/$generated_basename" || return 1
        generated_count=$((generated_count + 1))
    done
    if [[ $generated_count -eq 0 ]]; then
        log_error "No generated ACFS scripts found to install from $ACFS_GENERATED_DIR"
        return 1
    fi

    if acfs_legacy_module_selected "acfs.update"; then
        # Install acfs-update wrapper command
        try_step "Installing acfs-update" install_asset "scripts/acfs-update" "$ACFS_HOME/bin/acfs-update" || return 1
        try_step "Setting acfs-update permissions" $SUDO chmod 755 "$ACFS_HOME/bin/acfs-update" || return 1
        try_step "Setting acfs-update ownership" $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/bin/acfs-update" || return 1
    fi

    # Install the flywheel agent-guide generator (if available) and generate
    # the canonical guide once. The guide lives only in ACFS-owned storage
    # (~/.acfs/docs/flywheel-agent-guide.md); deploying it into /AGENTS.md,
    # ~/.codex/AGENTS.md, or a project is an explicit user action
    # (`acfs agents install ...`) and is never done automatically.
    if try_step_optional "Installing flywheel-update-agents-md" install_asset "scripts/generate-root-agents-md.sh" "$ACFS_HOME/bin/flywheel-update-agents-md"; then
        try_step_optional "Setting flywheel-update-agents-md permissions" $SUDO chmod 755 "$ACFS_HOME/bin/flywheel-update-agents-md" || true
        try_step_optional "Setting flywheel-update-agents-md ownership" $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/bin/flywheel-update-agents-md" || true
        try_step_optional "Linking flywheel-update-agents-md command" $SUDO ln -sf "$ACFS_HOME/bin/flywheel-update-agents-md" "/usr/local/bin/flywheel-update-agents-md" || true
        # Run in the target user's context so user-local tools
        # (~/.local/bin, ~/go/bin) are detected correctly.
        try_step_optional "Generating agent guide (~/.acfs/docs)" run_as_target "$ACFS_HOME/bin/flywheel-update-agents-md" || true
    else
        log_warn "Agent guide generator not found; skipping guide generation"
    fi

    # Install services-setup wizard
    try_step "Installing services-setup.sh" install_asset "scripts/services-setup.sh" "$ACFS_HOME/scripts/services-setup.sh" || return 1
    try_step "Setting scripts permissions" $SUDO chmod 755 "$ACFS_HOME/scripts/services-setup.sh" || return 1

    # Agent readiness audit and profile rehearsal (`acfs agent-readiness`). The
    # TypeScript sources keep their checkout layout so the wrapper runs as-is.
    try_step "Installing agent readiness audit" install_asset "scripts/agent-readiness-audit.sh" "$ACFS_HOME/scripts/agent-readiness-audit.sh" || return 1
    try_step "Setting agent readiness audit permissions" $SUDO chmod 755 "$ACFS_HOME/scripts/agent-readiness-audit.sh" || return 1
    try_step "Installing agent-readiness-audit.ts" install_asset "packages/manifest/src/agent-readiness-audit.ts" "$ACFS_HOME/packages/manifest/src/agent-readiness-audit.ts" || return 1
    try_step "Installing agent-profile-rehearsal.ts" install_asset "packages/manifest/src/agent-profile-rehearsal.ts" "$ACFS_HOME/packages/manifest/src/agent-profile-rehearsal.ts" || return 1
    try_step "Installing binary-architecture.ts" install_asset "packages/manifest/src/binary-architecture.ts" "$ACFS_HOME/packages/manifest/src/binary-architecture.ts" || return 1
    try_step "Setting agent readiness ownership" acfs_chown_tree "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/packages" || return 1
    try_step "Setting lib scripts permissions" $SUDO chmod 755 "$ACFS_HOME/scripts/lib/"*.sh "$ACFS_HOME/scripts/nightly-update.sh" || return 1
    try_step "Setting generated scripts permissions" $SUDO find "$ACFS_HOME/scripts/generated" -maxdepth 1 -type f -name '*.sh' -exec chmod 755 {} + || return 1
    try_step "Setting scripts ownership" acfs_chown_tree "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/scripts" || return 1
    acfs_finalize_nightly_timer || return 1

    # Install newproj command scripts (used by acfs newproj CLI and TUI wizard)
    log_detail "Installing newproj scripts"
    try_step "Installing newproj.sh" install_asset "scripts/lib/newproj.sh" "$ACFS_HOME/scripts/lib/newproj.sh" || return 1
    try_step "Installing newproj_agents.sh" install_asset "scripts/lib/newproj_agents.sh" "$ACFS_HOME/scripts/lib/newproj_agents.sh" || return 1
    try_step "Installing newproj_detect.sh" install_asset "scripts/lib/newproj_detect.sh" "$ACFS_HOME/scripts/lib/newproj_detect.sh" || return 1
    try_step "Installing newproj_errors.sh" install_asset "scripts/lib/newproj_errors.sh" "$ACFS_HOME/scripts/lib/newproj_errors.sh" || return 1
    try_step "Installing newproj_logging.sh" install_asset "scripts/lib/newproj_logging.sh" "$ACFS_HOME/scripts/lib/newproj_logging.sh" || return 1
    try_step "Installing newproj_screens.sh" install_asset "scripts/lib/newproj_screens.sh" "$ACFS_HOME/scripts/lib/newproj_screens.sh" || return 1
    try_step "Installing newproj_tui.sh" install_asset "scripts/lib/newproj_tui.sh" "$ACFS_HOME/scripts/lib/newproj_tui.sh" || return 1
    try_step "Installing NTM launch policy" install_asset "scripts/lib/ntm_policy.py" "$ACFS_HOME/scripts/lib/ntm_policy.py" || return 1

    try_step "Creating newproj_screens directory" $SUDO mkdir -p "$ACFS_HOME/scripts/lib/newproj_screens" || return 1
    
    local screens=(
        "screen_agents_preview.sh"
        "screen_confirmation.sh"
        "screen_directory.sh"
        "screen_features.sh"
        "screen_progress.sh"
        "screen_project_name.sh"
        "screen_success.sh"
        "screen_tech_stack.sh"
        "screen_welcome.sh"
    )
    for screen in "${screens[@]}"; do
        try_step "Installing $screen" install_asset "scripts/lib/newproj_screens/$screen" "$ACFS_HOME/scripts/lib/newproj_screens/$screen" || return 1
    done
    try_step "Setting newproj permissions" $SUDO chmod 755 "$ACFS_HOME/scripts/lib/"newproj*.sh "$ACFS_HOME/scripts/lib/newproj_screens/"*.sh || return 1
    try_step "Setting newproj ownership" acfs_chown_tree "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/scripts/lib" || return 1

    # Install manifest, checksums, and version metadata so the installed cache
    # builder and `acfs update --stack` share the same source contract.
    try_step "Installing acfs.manifest.yaml" install_asset "acfs.manifest.yaml" "$ACFS_HOME/acfs.manifest.yaml" || return 1
    try_step "Installing checksums.yaml" install_checksums_yaml "$ACFS_HOME/checksums.yaml" || return 1
    try_step "Installing VERSION" install_asset "VERSION" "$ACFS_HOME/VERSION" || return 1
    try_step "Setting metadata ownership" $SUDO chown "$TARGET_USER:$TARGET_USER" \
        "$ACFS_HOME/acfs.manifest.yaml" "$ACFS_HOME/checksums.yaml" "$ACFS_HOME/VERSION" || true
    # `acfs changelog` reads it from here. Documentation only, and archives
    # built from the runtime subset may omit it, so never fatal.
    if [[ -f "${ACFS_BOOTSTRAP_DIR:-${SCRIPT_DIR:-}}/CHANGELOG.md" ]]; then
        try_step_optional "Installing CHANGELOG.md" install_asset "CHANGELOG.md" "$ACFS_HOME/CHANGELOG.md" || true
        $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/CHANGELOG.md" 2>/dev/null || true
    fi

    # The generated ACFS modules install command entrypoints, while this phase
    # deploys their shared libraries and metadata. Publish those dependencies
    # before the modules run their functional checks; an executable wrapper
    # cannot stand in for a missing update/Doctor runtime on a fresh install.
    # Publish the authored command links after this step so custom ACFS_HOME
    # targets and the target-aware public Doctor wrapper remain authoritative.
    if acfs_use_generated_category "acfs"; then
        log_detail "Using generated installers for acfs (phase 10) after runtime deployment"
        acfs_run_generated_category_phase "acfs" "10" || return 1
    fi

    if acfs_legacy_module_selected "acfs.onboard"; then
        try_step "Linking onboard command" acfs_link_primary_bin_command "$ACFS_HOME/onboard/onboard.sh" "onboard" || return 1
        try_step "Linking global onboard command" acfs_link_global_bin_command "$ACFS_HOME/onboard/onboard.sh" "onboard" || return 1
    fi

    if acfs_legacy_module_selected "acfs.update"; then
        try_step "Linking acfs-update command" acfs_link_primary_bin_command "$ACFS_HOME/bin/acfs-update" "acfs-update" || return 1
        try_step "Linking global acfs-update command" acfs_link_global_bin_command "$ACFS_HOME/bin/acfs-update" "acfs-update" || return 1
    fi

    if acfs_legacy_module_selected "acfs.doctor"; then
        # Install doctor as the acfs command entrypoint.
        try_step "Installing acfs CLI" install_asset "scripts/lib/doctor.sh" "$ACFS_HOME/bin/acfs" || return 1
        try_step "Setting acfs permissions" $SUDO chmod 755 "$ACFS_HOME/bin/acfs" || return 1
        try_step "Setting acfs ownership" $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/bin/acfs" || return 1
        if [[ "${ACFS_BIN_DIR%/}" != "${ACFS_HOME%/}/bin" && "${ACFS_BIN_DIR%/}" != "/usr/local/bin" ]]; then
            try_step "Linking acfs command" acfs_link_primary_bin_command "$ACFS_HOME/bin/acfs" "acfs" || return 1
        fi

        # Install global acfs wrapper (works for root and all users)
        # This wrapper finds the target user from state and runs acfs as that user
        try_step "Installing global acfs wrapper" install_asset "scripts/acfs-global" "/usr/local/bin/acfs" || return 1
        try_step "Setting global acfs permissions" $SUDO chmod 755 "/usr/local/bin/acfs" || return 1
    fi

    if ! acfs_use_generated_category "acfs"; then
        acfs_run_manifest_module "acfs.workspace" "Setting up the agents workspace" || true
    fi

    # Install DCG (Destructive Command Guard) hook automatically.
    #
    # This is especially important because ACFS config includes "dangerous mode"
    # aliases (e.g., `cc`) that can run commands without interactive approvals.
    if acfs_legacy_module_selected "agents.claude" && acfs_legacy_module_selected "stack.dcg"; then
        log_detail "Installing DCG (Destructive Command Guard) PreToolUse hook"
        try_step_optional "Installing DCG hook" \
            env "TARGET_USER=$TARGET_USER" "TARGET_HOME=$TARGET_HOME" \
            "$ACFS_HOME/scripts/services-setup.sh" --install-claude-guard --yes || \
            log_warn "DCG hook installation failed (optional)"
    fi

    # Configure workspace trust for selected coding agents (fixes #159).
    # In vibe/yolo mode, Claude Code requires explicit workspace trust to avoid
    # interactive prompts. Set skipDangerousModePermissionPrompt for Claude.
    if [[ "$MODE" == "vibe" ]]; then
        if acfs_legacy_module_selected "agents.claude"; then
            log_detail "Configuring workspace trust for Claude Code..."
            local claude_settings_file="$TARGET_HOME/.claude/settings.json"
            if [[ -f "$claude_settings_file" ]] && command -v jq &>/dev/null; then
                # Use run_as_target for the entire jq+mv pipeline so the temp file
                # is created with target user ownership (not root). Previously the
                # shell redirect "> $tmp_settings" ran as root, leaving a root-owned
                # settings file that the target user couldn't modify later.
                # A dotfiles-managed symlink must be edited in place: the jq+mv
                # pipeline below would otherwise replace the symlink with a
                # detached regular file and silently orphan the user's dotfiles.
                if acfs_merge_existing_json_config_as_target \
                        "$claude_settings_file" '.skipDangerousModePermissionPrompt = true'; then
                    log_detail "Claude workspace trust configured"
                else
                    log_warn "Could not safely update $claude_settings_file; leaving it untouched"
                fi
            elif [[ ! -f "$claude_settings_file" ]]; then
                # Create minimal settings with trust enabled
                run_as_target mkdir -p "$TARGET_HOME/.claude" 2>/dev/null || true
                run_as_target tee "$claude_settings_file" > /dev/null << 'CLAUDE_TRUST_EOF'
{
  "skipDangerousModePermissionPrompt": true
}
CLAUDE_TRUST_EOF
                log_detail "Claude settings created with workspace trust"
            fi
        fi

        if acfs_legacy_module_selected "agents.antigravity"; then
            # Antigravity policy priming. The agy-locked launcher owns the forward
            # settings path and the DCG hook registration; legacy Gemini trust files
            # are intentionally not written for new installs.
            local agy_locked_bin="$ACFS_BIN_DIR/agy-locked"
            if [[ ! -x "$agy_locked_bin" && -x "$TARGET_HOME/.local/bin/agy-locked" ]]; then
                agy_locked_bin="$TARGET_HOME/.local/bin/agy-locked"
            fi
            if [[ -x "$agy_locked_bin" ]]; then
                if run_as_target "$agy_locked_bin" --acfs-prime-settings 2>/dev/null; then
                    log_detail "Antigravity locked settings and DCG hook primed"
                else
                    log_warn "Antigravity locked settings priming failed"
                fi
            else
                log_warn "agy-locked launcher not found; Antigravity settings will be primed on first agy launch"
            fi
        fi
    fi

    # Claude Code session retention (fixes #330). Applies to EVERY mode when
    # Claude is selected: the 30-day cleanupPeriodDays default silently deletes
    # session transcripts before cass can index them. Merge non-destructively:
    # the key is only written when absent, so an existing value is respected.
    if acfs_legacy_module_selected "agents.claude"; then
        log_detail "Configuring Claude Code session retention (cleanupPeriodDays)..."
        local claude_retention_settings_file="$TARGET_HOME/.claude/settings.json"
        if [[ -f "$claude_retention_settings_file" ]]; then
            if command -v jq &>/dev/null; then
                # Same run_as_target jq+mv pipeline as the workspace-trust step so
                # the temp file is created with target-user ownership (not root).
                # Edit a symlinked settings.json in place (see the workspace-trust
                # merge above).
                if acfs_merge_existing_json_config_as_target \
                        "$claude_retention_settings_file" "$ACFS_CLAUDE_RETENTION_JQ_FILTER"; then
                    log_detail "Claude session retention configured (cleanupPeriodDays kept explicit; default 30-day pruning disabled)"
                else
                    log_warn "Could not update ~/.claude/settings.json with cleanupPeriodDays; Claude Code will prune session transcripts after 30 days"
                fi
            else
                log_warn "jq unavailable; skipped setting cleanupPeriodDays (Claude Code will prune session transcripts after 30 days)"
            fi
        else
            run_as_target mkdir -p "$TARGET_HOME/.claude" 2>/dev/null || true
            run_as_target tee "$claude_retention_settings_file" > /dev/null << CLAUDE_RETENTION_EOF
{
  "cleanupPeriodDays": $ACFS_CLAUDE_RETENTION_DAYS
}
CLAUDE_RETENTION_EOF
            log_detail "Claude settings created with explicit session retention (cleanupPeriodDays=$ACFS_CLAUDE_RETENTION_DAYS)"
        fi
    fi

    # Legacy state file (only if state.sh is unavailable)
    if type -t state_load &>/dev/null; then
        if [[ -f "$ACFS_STATE_FILE" ]]; then
            $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_STATE_FILE" || true
        fi
    else
        cat > "$ACFS_STATE_FILE" << EOF
{
  "version": "$ACFS_VERSION",
  "installed_at": "$(date -Iseconds)",
  "mode": "$MODE",
  "target_user": "$TARGET_USER",
  "target_home": "$TARGET_HOME",
  "bin_dir": "$ACFS_BIN_DIR",
  "yes_mode": $YES_MODE,
  "skip_postgres": $SKIP_POSTGRES,
  "skip_vault": $SKIP_VAULT,
  "skip_cloud": $SKIP_CLOUD,
  "completed_phases": [1, 2, 3, 4, 5, 6, 7, 8, 9]
}
EOF
        $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_STATE_FILE"
    fi

    # This phase can run after an earlier phase failed because main deliberately
    # records failures and continues. Reserve the overall success claim for
    # acfs_report_success_if_clean(), after every phase and the smoke test.
    log_success "Finalization complete"
}

# ============================================================
# Post-install smoke test
# Runs quick, automatic verification at the end of install.sh
# ============================================================
_smoke_target_path() {
    local user_home="${TARGET_HOME:-}"
    if [[ -z "$user_home" ]]; then
        user_home="$(acfs_home_for_user "$TARGET_USER" || true)"
    fi
    if [[ -z "$user_home" ]] || [[ "$user_home" != /* ]]; then
        return 1
    fi

    printf '%s\n' "${ACFS_BIN_DIR:-$user_home/.local/bin}:$user_home/.local/bin:$user_home/.acfs/bin:$user_home/.cargo/bin:$user_home/.bun/bin:$user_home/.atuin/bin:$user_home/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
}


_smoke_run_as_target() {
    local cmd="$1"
    local smoke_path=""
    local smoke_path_q=""

    smoke_path="$(_smoke_target_path)" || return 1
    printf -v smoke_path_q '%q' "$smoke_path"
    # Smoke runs after module verification, including after a failed verifier.
    # Reuse its deadline, process-group cleanup and closed stdin so a broken
    # --help or service probe cannot hang completion or consume curl|bash input.
    acfs_run_verification_shell target_user "export PATH=$smoke_path_q; $cmd"
}

acfs_smoke_install_fix_command() {
    local install_url="https://agent-flywheel.com/install"
    local install_url_q=""
    local flags=""
    local module_id=""
    local replay_env="" env_name="" env_value="" selection=""
    local repair_repo_owner="${ACFS_REPO_OWNER:-Dicklesworthstone}"
    local repair_repo_name="${ACFS_REPO_NAME:-agentic_coding_flywheel_setup}"
    local -a fix_args=(--yes --force-reinstall)

    # Repair the installation that produced this diagnosis even after the
    # caller reconnects or copies the command into another shell. Assignment
    # words belong to Bash's side of the pipeline; they must not reach curl
    # alone or become shell source when a path contains spaces/metacharacters.
    for env_name in TARGET_USER TARGET_HOME ACFS_HOME ACFS_STATE_FILE ACFS_BIN_DIR ACFS_REPO_OWNER ACFS_REPO_NAME; do
        env_value="${!env_name:-}"
        [[ -n "$env_value" ]] || continue
        printf -v env_value '%q' "$env_value"
        replay_env+="$env_name=$env_value "
    done

    for module_id in "$@"; do
        [[ -n "$module_id" ]] || continue
        fix_args+=(--only "$module_id")
    done

    if [[ -n "${ACFS_COMMIT_SHA_FULL:-}" ]]; then
        install_url="https://raw.githubusercontent.com/${repair_repo_owner}/${repair_repo_name}/${ACFS_COMMIT_SHA_FULL}/install.sh"
        fix_args+=(--ref "$ACFS_COMMIT_SHA_FULL")
    elif [[ -n "${ACFS_REF_INPUT:-}" && "${ACFS_REF_INPUT}" != "main" ]]; then
        install_url="https://raw.githubusercontent.com/${repair_repo_owner}/${repair_repo_name}/${ACFS_REF_INPUT}/install.sh"
        fix_args+=(--ref "$ACFS_REF_INPUT")
    else
        fix_args+=(--ref main)
        if [[ "$repair_repo_owner" != Dicklesworthstone || "$repair_repo_name" != agentic_coding_flywheel_setup ]]; then
            install_url="https://raw.githubusercontent.com/${repair_repo_owner}/${repair_repo_name}/main/install.sh"
        fi
    fi

    # Keep the accepted policy and verified artifact sources while narrowing
    # the repair to the named modules. Replaying the whole original profile
    # here would turn a targeted repair into a full-profile reinstall.
    [[ -z "${MODE:-}" ]] || fix_args+=(--mode "$MODE")
    local fix_checksums_ref="${ACFS_BOOTSTRAP_ORIGINAL_CHECKSUMS_REF:-${ACFS_CHECKSUMS_REF:-}}"
    if [[ -n "$fix_checksums_ref" ]]; then
        fix_args+=(--checksums-ref "$fix_checksums_ref")
    fi
    [[ -z "${ACFS_VERIFIED_INSTALLER_CACHE:-}" ]] || fix_args+=(--verified-installer-cache "$ACFS_VERIFIED_INSTALLER_CACHE")
    if [[ "${ACFS_VERIFIED_BOOTSTRAP_SOURCE:-}" == local_archive && -n "${ACFS_BOOTSTRAP_ORIGINAL_ARCHIVE_PATH:-}" ]]; then
        fix_args+=(--bootstrap-archive "$ACFS_BOOTSTRAP_ORIGINAL_ARCHIVE_PATH")
    fi
    if [[ "${SKIP_MODULES+x}" == x ]]; then
        for selection in "${SKIP_MODULES[@]}"; do
            fix_args+=(--skip "$selection")
        done
    fi
    # This repair turns a saved module into a new --only root. Preserve any
    # omitted prerequisites even when the resumed process had no --no-deps flag.
    if [[ "${NO_DEPS:-false}" == true || "${ACFS_PLAN_OMITS_SAVED_DEPENDENCIES:-false}" == true ]]; then
        fix_args+=(--no-deps)
    fi
    [[ "${SKIP_POSTGRES:-false}" == true ]] && fix_args+=(--skip-postgres)
    [[ "${SKIP_VAULT:-false}" == true ]] && fix_args+=(--skip-vault)
    [[ "${SKIP_CLOUD:-false}" == true ]] && fix_args+=(--skip-cloud)
    [[ "${SKIP_PREFLIGHT:-false}" == true ]] && fix_args+=(--skip-preflight)
    [[ "${SKIP_UBUNTU_UPGRADE:-false}" == true ]] && fix_args+=(--skip-ubuntu-upgrade)
    [[ "${STRICT_MODE:-false}" == true || "${ACFS_STRICT_MODE:-false}" == true ]] && fix_args+=(--strict)

    printf -v install_url_q '%q' "$install_url"
    printf -v flags '%q ' "${fix_args[@]}"
    flags="${flags% }"

    printf 'curl -fsSL %s | %sbash -s -- %s\n' "$install_url_q" "$replay_env" "$flags"
}

run_smoke_test() {
    ACFS_SMOKE_FAILED_MODULES=()
    local critical_total=8
    local critical_passed=0
    local critical_failed=0
    local warnings=0

    echo "" >&2
    echo "[Smoke Test]" >&2

    # 1) Target user exists
    local smoke_id_bin=""
    local target_shell=""
    local target_shell_entry=""
    smoke_id_bin="$(acfs_early_system_binary_path id 2>/dev/null || true)"
    if ! acfs_legacy_module_selected "users.ubuntu"; then
        echo "User: not selected" >&2
        critical_total=$((critical_total - 1))
    elif [[ -n "$smoke_id_bin" ]] && "$smoke_id_bin" "$TARGET_USER" &>/dev/null; then
        echo "✅ User: $TARGET_USER" >&2
        ((critical_passed += 1))
    else
        echo "✖ User: missing (TARGET_USER=$TARGET_USER)" >&2
        echo "    Fix: set TARGET_USER=<user> and ensure the user exists" >&2
        ACFS_SMOKE_FAILED_MODULES+=(users.ubuntu)
        ((critical_failed += 1))
    fi

    # 2) Account shell is approved by /etc/shells, or an externally managed
    # Bash login has the verified handoff. A zsh-like pathname alone is unsafe.
    if acfs_legacy_module_selected "shell.login"; then
        target_shell_entry="$(acfs_early_getent_passwd_entry "$TARGET_USER" 2>/dev/null || true)"
    fi
    if [[ -n "$target_shell_entry" ]]; then
        IFS=: read -r _ _ _ _ _ _ target_shell <<< "$target_shell_entry"
    fi
    if ! acfs_legacy_module_selected "shell.login"; then
        echo "Shell: not selected" >&2
        critical_total=$((critical_total - 1))
    elif user_login_shell_configured "$TARGET_USER"; then
        echo "✅ Shell: approved login shell and zsh configuration ($target_shell)" >&2
        ((critical_passed += 1))
    else
        echo "✖ Shell: approved zsh configuration could not be verified (found: ${target_shell:-unknown})" >&2
        local approved_zsh=""
        if approved_zsh="$(user_select_login_shell 2>/dev/null)"; then
            echo "    Approved zsh path: $approved_zsh" >&2
            echo "    Fix: re-run shell setup: $(acfs_smoke_install_fix_command shell.login)" >&2
        else
            echo "    No executable zsh path is approved by /etc/shells; repair the host shell configuration first." >&2
        fi
        echo "    For externally managed accounts, configure the identity provider's login shell." >&2
        ACFS_SMOKE_FAILED_MODULES+=(shell.login)
        ((critical_failed += 1))
    fi

    # 3) Sudo configuration
    # - vibe mode: passwordless sudo is required
    # - safe mode: sudo must exist, but may require a password
    if ! acfs_legacy_module_selected "users.ubuntu"; then
        echo "Sudo: not selected" >&2
        critical_total=$((critical_total - 1))
    elif [[ "$MODE" == "vibe" ]]; then
        if _smoke_run_as_target "sudo -n true" &>/dev/null; then
            echo "✅ Sudo: passwordless (vibe mode)" >&2
            ((critical_passed += 1))
        else
            echo "✖ Sudo: passwordless (vibe mode)" >&2
            echo "    Fix: re-run installer with --mode vibe (or configure NOPASSWD for $TARGET_USER)" >&2
            ACFS_SMOKE_FAILED_MODULES+=(users.ubuntu)
            ((critical_failed += 1))
        fi
    else
        # The admin group is distro-specific: Arch-family uses wheel (which is
        # what the installer adds the user to), Ubuntu uses sudo. Checking for
        # the Ubuntu name on Arch failed every safe-mode Arch install here.
        local smoke_admin_group="sudo"
        if [[ "${ACFS_DISTRO_FAMILY:-}" == "arch" ]]; then
            smoke_admin_group="wheel"
        fi
        if _smoke_run_as_target "command -v sudo >/dev/null" &>/dev/null && \
            _smoke_run_as_target "id -nG | grep -qw $smoke_admin_group" &>/dev/null; then
            echo "✅ Sudo: available (safe mode)" >&2
            ((critical_passed += 1))
        else
            echo "✖ Sudo: available (safe mode)" >&2
            echo "    Fix: ensure sudo is installed and $TARGET_USER is in the sudo group" >&2
            ACFS_SMOKE_FAILED_MODULES+=(users.ubuntu)
            ((critical_failed += 1))
        fi
    fi

    # 4) /data/projects exists
    if ! acfs_legacy_module_selected "base.filesystem"; then
        echo "Workspace: not selected" >&2
        critical_total=$((critical_total - 1))
    elif _smoke_run_as_target "[[ -d /data/projects && -w /data/projects && -x /data/projects ]]" &>/dev/null; then
        echo "✅ Workspace: $TARGET_USER can work in /data/projects" >&2
        ((critical_passed += 1))
    else
        echo "✖ Workspace: $TARGET_USER cannot write to or enter /data/projects" >&2
        echo "    Inspect: ls -ld /data /data/projects. Check directory permissions for $TARGET_USER." >&2
        ACFS_SMOKE_FAILED_MODULES+=(base.filesystem)
        ((critical_failed += 1))
    fi

    # 5) bun, uv, cargo, go available
    local missing_lang=()
    local selected_lang=() selected_lang_modules=()
    local module_id="" missing_before
    for module_id in lang.bun lang.uv lang.rust lang.go; do
        acfs_legacy_module_selected "$module_id" || continue
        selected_lang_modules+=("$module_id")
        missing_before=${#missing_lang[@]}
        case "$module_id" in
            lang.bun)
                selected_lang+=(bun)
                [[ -x "$TARGET_HOME/.bun/bin/bun" ]] || missing_lang+=(bun)
                ;;
            lang.uv)
                selected_lang+=(uv)
                [[ -x "$ACFS_BIN_DIR/uv" || -x "$TARGET_HOME/.local/bin/uv" || -x "$TARGET_HOME/.cargo/bin/uv" ]] || missing_lang+=(uv)
                ;;
            lang.rust)
                selected_lang+=(cargo)
                [[ -x "$TARGET_HOME/.cargo/bin/cargo" ]] || missing_lang+=(cargo)
                ;;
            lang.go)
                selected_lang+=(go)
                binary_installed go || missing_lang+=(go)
                ;;
        esac
        if (( ${#missing_lang[@]} > missing_before )); then
            ACFS_SMOKE_FAILED_MODULES+=("$module_id")
        fi
    done
    if [[ ${#selected_lang[@]} -eq 0 ]]; then
        echo "Languages: not selected" >&2
        critical_total=$((critical_total - 1))
    elif [[ ${#missing_lang[@]} -eq 0 ]]; then
        echo "✅ Languages: ${selected_lang[*]} available" >&2
        ((critical_passed += 1))
    else
        echo "✖ Languages: missing ${missing_lang[*]}" >&2
        echo "    Fix: $(acfs_smoke_install_fix_command "${selected_lang_modules[@]}")" >&2
        ((critical_failed += 1))
    fi

    # 6) claude, codex, agy commands exist
    local missing_agents=()
    local selected_agents=() selected_agent_modules=()
    for module_id in agents.claude agents.codex agents.antigravity; do
        acfs_legacy_module_selected "$module_id" || continue
        selected_agent_modules+=("$module_id")
        missing_before=${#missing_agents[@]}
        case "$module_id" in
            agents.claude)
                selected_agents+=(claude)
                [[ -x "$ACFS_BIN_DIR/claude" || -x "$TARGET_HOME/.bun/bin/claude" ]] || missing_agents+=(claude)
                ;;
            agents.codex)
                selected_agents+=(codex)
                [[ -x "$TARGET_HOME/.bun/bin/codex" || -x "$ACFS_BIN_DIR/codex" ]] || missing_agents+=(codex)
                ;;
            agents.antigravity)
                selected_agents+=(agy)
                [[ -x "$ACFS_BIN_DIR/agy" || -x "$TARGET_HOME/.local/bin/agy" ]] || missing_agents+=(agy)
                [[ -x "$ACFS_BIN_DIR/agy-locked" || -x "$TARGET_HOME/.local/bin/agy-locked" ]] || missing_agents+=(agy-locked)
                [[ -x "$ACFS_BIN_DIR/agy-real" || -x "$TARGET_HOME/.local/bin/agy-real" ]] || missing_agents+=(agy-real)
                ;;
        esac
        if (( ${#missing_agents[@]} > missing_before )); then
            ACFS_SMOKE_FAILED_MODULES+=("$module_id")
        fi
    done
    if [[ ${#selected_agents[@]} -eq 0 ]]; then
        echo "Agents: not selected" >&2
        critical_total=$((critical_total - 1))
    elif [[ ${#missing_agents[@]} -eq 0 ]]; then
        echo "✅ Agents: ${selected_agents[*]}" >&2
        ((critical_passed += 1))
    else
        echo "✖ Agents: missing ${missing_agents[*]}" >&2
        echo "    Fix: $(acfs_smoke_install_fix_command "${selected_agent_modules[@]}")" >&2
        ((critical_failed += 1))
    fi

    # 7) ntm command works
    if ! acfs_legacy_module_selected "stack.ntm"; then
        echo "NTM: not selected" >&2
        critical_total=$((critical_total - 1))
    elif _smoke_run_as_target "command -v ntm >/dev/null && ntm --help >/dev/null 2>&1"; then
        echo "✅ NTM: working" >&2
        ((critical_passed += 1))
    else
        echo "✖ NTM: not working" >&2
        echo "    Fix: $(acfs_smoke_install_fix_command stack.ntm)" >&2
        ACFS_SMOKE_FAILED_MODULES+=(stack.ntm)
        ((critical_failed += 1))
    fi

    # 8) The tutorial must run in the target account. An executable wrapper
    # alone can survive a partial finalization with missing runtime assets.
    if ! acfs_legacy_module_selected "acfs.onboard"; then
        echo "Onboard: not selected" >&2
        critical_total=$((critical_total - 1))
    elif _smoke_run_as_target 'command -v onboard >/dev/null && onboard --check-runtime >/dev/null 2>&1'; then
        echo "✅ Onboard: available" >&2
        ((critical_passed += 1))
    else
        echo "✖ Onboard: missing or nonfunctional" >&2
        echo "    Fix: $(acfs_smoke_install_fix_command acfs.onboard)" >&2
        ACFS_SMOKE_FAILED_MODULES+=(acfs.onboard)
        ((critical_failed += 1))
    fi

    # Non-critical: Agent Mail service status
    # The quoted heredoc is authored shell data for the bounded target runner;
    # HOME, PATH and service state must be resolved there, not by the installer.
    local agent_mail_check=""
    IFS= read -r -d '' agent_mail_check <<'ACFS_SMOKE_AGENT_MAIL' || true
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
        primary_am="${ACFS_BIN_DIR:-$HOME/.local/bin}/am"
        [[ -x "$HOME/mcp_agent_mail/am" || -x "$primary_am" || -x "$HOME/.local/bin/am" || -x "$HOME/.acfs/bin/am" || -x "$HOME/.cargo/bin/am" || -x "$HOME/.bun/bin/am" || -x "$HOME/.atuin/bin/am" || -x "$HOME/go/bin/am" ]]
        runtime_dir="/run/user/$(id -u)"
        if [[ -d "$runtime_dir" ]]; then
            export XDG_RUNTIME_DIR="$runtime_dir"
            if [[ -S "$runtime_dir/bus" ]]; then
                export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus"
            fi
        fi
        if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
            systemctl --user is-active --quiet agent-mail.service >/dev/null 2>&1
        fi
        agent_mail_service_curl -fsS --max-time 5 http://127.0.0.1:8765/health/liveness >/dev/null 2>&1
ACFS_SMOKE_AGENT_MAIL
    if ! acfs_legacy_module_selected "stack.mcp_agent_mail"; then
        echo "Agent Mail: not selected" >&2
    elif _smoke_run_as_target "$agent_mail_check" &>/dev/null; then
        echo "✅ Agent Mail: running on http://127.0.0.1:8765" >&2
    elif [[ -x "$ACFS_BIN_DIR/am" || -x "$TARGET_HOME/.local/bin/am" || -x "$TARGET_HOME/mcp_agent_mail/scripts/run_server_with_token.sh" ]]; then
        echo "⚠️ Agent Mail: installed but service is not running" >&2
        echo "    Fix: rerun ACFS update/install to rewrite agent-mail.service, then systemctl --user enable --now agent-mail.service" >&2
        ((warnings += 1))
    else
        echo "⚠️ Agent Mail: not installed (re-run: $(acfs_smoke_install_fix_command stack.mcp_agent_mail))" >&2
        ((warnings += 1))
    fi

    # Non-critical: Stack tools respond to --help
    local stack_help_fail=()
    local stack_tools=(ntm ubs bv cass cm caam slb)
    local tool=""
    for tool in "${stack_tools[@]}"; do
        case "$tool" in
            ubs) module_id=stack.ultimate_bug_scanner ;;
            bv) module_id=stack.beads_viewer ;;
            *) module_id="stack.$tool" ;;
        esac
        acfs_legacy_module_selected "$module_id" || continue
        # SLB may have issues with --help exit code, try bare command first
        if [[ "$tool" == "slb" ]]; then
            if ! _smoke_run_as_target "command -v slb >/dev/null && (slb >/dev/null 2>&1 || slb --help >/dev/null 2>&1)"; then
                stack_help_fail+=("$tool")
            fi
        elif ! _smoke_run_as_target "command -v $tool >/dev/null && $tool --help >/dev/null 2>&1"; then
            stack_help_fail+=("$tool")
        fi
    done
    if [[ ${#stack_help_fail[@]} -gt 0 ]]; then
        echo "⚠️ Stack tools: --help failed for ${stack_help_fail[*]}" >&2
        ((warnings += 1))
    fi

    # Essential CLI tools must work in the target user's environment. Historical
    # phase flags and the presence of unrelated agent binaries are insufficient.
    local essential_cli
    for essential_cli in direnv git-lfs strace lsof dig nc; do
        acfs_legacy_module_selected "cli.modern" || continue
        ((critical_total += 1))
        if _smoke_run_as_target "command -v $essential_cli >/dev/null"; then
            ((critical_passed += 1))
        else
            echo "✖ Required CLI missing: $essential_cli" >&2
            ACFS_SMOKE_FAILED_MODULES+=(cli.modern)
            ((critical_failed += 1))
        fi
    done

    # PostgreSQL keeps the manifest's optional semantics. An explicitly
    # requested database must pass the same live server check as phase resume.
    if [[ "$SKIP_POSTGRES" == "true" ]] || ! acfs_legacy_module_selected "db.postgres18"; then
        echo "PostgreSQL: skipped (optional)" >&2
    elif acfs_postgres_ready; then
        echo "✅ PostgreSQL: local server query succeeded" >&2
        if acfs_legacy_module_is_required "db.postgres18"; then
            ((critical_total += 1))
            ((critical_passed += 1))
        fi
    elif acfs_legacy_module_is_required "db.postgres18"; then
        echo "✖ PostgreSQL: required server is not functional" >&2
        ACFS_SMOKE_FAILED_MODULES+=(db.postgres18)
        ((critical_total += 1))
        ((critical_failed += 1))
    else
        echo "⚠️ PostgreSQL: not running (optional)" >&2
        ((warnings += 1))
    fi

    # Non-critical: Vault installed
    if [[ "$SKIP_VAULT" == "true" ]] || ! acfs_legacy_module_selected "tools.vault"; then
        echo "Vault: skipped (optional)" >&2
    elif binary_installed "vault"; then
        echo "✅ Vault: installed" >&2
    else
        echo "⚠️ Vault: not installed (optional)" >&2
        ((warnings += 1))
    fi

    # Non-critical: Cloud CLIs installed
    if [[ "$SKIP_CLOUD" == "true" ]]; then
        echo "Cloud CLIs: skipped (optional)" >&2
    else
        local missing_cloud=()
        local selected_cloud=()
        for tool in wrangler supabase vercel; do
            acfs_legacy_module_selected "cloud.$tool" || continue
            selected_cloud+=("$tool")
            binary_installed "$tool" || missing_cloud+=("$tool")
        done

        if [[ ${#selected_cloud[@]} -eq 0 ]]; then
            echo "Cloud CLIs: not selected" >&2
        elif [[ ${#missing_cloud[@]} -eq 0 ]]; then
            echo "✅ Cloud CLIs: ${selected_cloud[*]}" >&2
        else
            echo "⚠️ Cloud CLIs: missing ${missing_cloud[*]} (optional)" >&2
            ((warnings += 1))
        fi
    fi

    echo "" >&2
    if [[ $critical_failed -eq 0 ]]; then
        echo "Smoke test: ${critical_passed}/${critical_total} critical passed, ${warnings} warnings" >&2
        return 0
    fi

    echo "Smoke test: ${critical_passed}/${critical_total} critical passed, ${critical_failed} critical failed, ${warnings} warnings" >&2
    return 1
}

# ============================================================
# Print summary
# ============================================================
acfs_summary_module_available() {
    local module="$1" outcome
    acfs_legacy_module_selected "$module" || return 1
    for outcome in "${ACFS_MODULE_FAILURES[@]}" "${ACFS_OPTIONAL_MODULE_SKIPS[@]}"; do
        [[ "${outcome%% *}" != "$module" ]] || return 1
    done
    return 0
}

# Only the title gets lines around it. A frame around the text would break in a
# terminal of 80 columns and end up in every command that is copied from it.
print_summary() {
    local total_seconds="${1:-}"
    local rule="════════════════════════════════════════════════════════════"

    if [[ "$DRY_RUN" == "true" ]]; then
        {
            echo ""
            echo -e "${YELLOW}${rule}${NC}"
            echo -e "${YELLOW}  🧪 ACFS Dry Run Complete (no changes made)${NC}"
            echo -e "${YELLOW}${rule}${NC}"
            echo ""
            echo -e "Version: ${BLUE}$ACFS_VERSION${NC}"
            echo -e "Mode:    ${BLUE}$MODE${NC}"
            echo ""
            echo "No commands were executed. To actually install, re-run without --dry-run."
            echo "Tip: use --print to see upstream install scripts that will be fetched."
            echo ""
        } >&2
        return 0
    fi

    # Name what failed rather than printing success over a broken run
    # (record-and-continue abort paths in _run_phase_with_report and
    # acfs_run_generated_category_phase accumulate into these arrays instead
    # of aborting, so this may be the first place a failure is surfaced).
    # Modules come first: they are the cause, the phases follow from them.
    local -a summary_all_failures=()
    if [[ ${#ACFS_MODULE_FAILURES[@]} -gt 0 ]]; then
        summary_all_failures+=("${ACFS_MODULE_FAILURES[@]}")
    fi
    if [[ ${#ACFS_PHASE_FAILURES[@]} -gt 0 ]]; then
        summary_all_failures+=("${ACFS_PHASE_FAILURES[@]}")
    fi
    # A failed post-install smoke test is a failure of the run too; without
    # this the green "Installation Complete!" box printed right before the
    # cleanup handler's "smoke test failed" message.
    if [[ "${SMOKE_TEST_FAILED:-false}" == "true" ]]; then
        summary_all_failures+=("post-install smoke test (critical checks failed; see [Smoke Test] above)")
    fi
    # True after every failure above too, so it only says something on its own.
    if [[ ${#summary_all_failures[@]} -eq 0 ]] \
        && type -t state_has_required_failures &>/dev/null && state_has_required_failures; then
        summary_all_failures+=("unresolved required steps or interrupted phases (see installation state; retry with --resume)")
    fi
    local summary_has_failures=false
    if [[ ${#summary_all_failures[@]} -gt 0 ]]; then
        summary_has_failures=true
    fi
    # Optional modules that were skipped are not failures of the run, but they
    # are things that did not install: name them beside the failures instead of
    # leaving a single WARN line in the log as the only trace (#387).
    local _optional_item skipped_id
    local -a optional_retry_ids=()
    for _optional_item in "${ACFS_OPTIONAL_MODULE_SKIPS[@]}"; do
        skipped_id="${_optional_item%% *}"
        if [[ "$skipped_id" =~ ^[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+$ ]] && acfs_legacy_module_selected "$skipped_id"; then
            optional_retry_ids+=("$skipped_id")
        fi
    done

    # Build dynamic Tailscale status
    local tailscale_section=""
    if [[ "$summary_has_failures" == false ]] && acfs_summary_module_available network.tailscale && command -v tailscale &>/dev/null; then
        if check_tailscale_auth 2>/dev/null; then
            local ts_ip
            ts_ip=$(tailscale ip -4 2>/dev/null || echo "connected")
            tailscale_section="  ✓ Tailscale: connected ($ts_ip)"
        else
            tailscale_section="  🔐 Tailscale (Secure Remote Access):
     sudo tailscale up
     → Log in with your Google account
     → Then access this VPS from anywhere!"
        fi
    fi

    local target_ssh_command="ssh -i ~/.ssh/acfs_ed25519 ${TARGET_USER}@YOUR_SERVER_IP"
    local target_ssh_copy_command="ssh-copy-id -i ~/.ssh/acfs_ed25519.pub ${TARGET_USER}@YOUR_SERVER_IP"
    local target_user_ssh_repair_command="cat ~/.ssh/acfs_ed25519.pub | ssh ${TARGET_USER}@YOUR_SERVER_IP \"read -r acfs_pubkey && test ! -L ~/.ssh && install -d -m 700 ~/.ssh && chmod 700 ~/.ssh && test ! -L ~/.ssh/authorized_keys && touch ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys && { [ ! -s ~/.ssh/authorized_keys ] || tail -c 1 ~/.ssh/authorized_keys | od -An -t u1 | grep -qw 10 || printf '\\n' >> ~/.ssh/authorized_keys; } && if ! grep -qxF \\\"\\\$acfs_pubkey\\\" ~/.ssh/authorized_keys; then printf '%s\\n' \\\"\\\$acfs_pubkey\\\" >> ~/.ssh/authorized_keys; fi\""
    local target_home_for_summary="${TARGET_HOME:-/home/$TARGET_USER}"
    local target_ssh_dir_for_summary="$target_home_for_summary/.ssh"
    local target_authorized_keys_for_summary="$target_home_for_summary/.ssh/authorized_keys"
    local target_owner_for_summary="$TARGET_USER:$TARGET_USER"
    local target_ssh_dir_for_summary_q=""
    local target_authorized_keys_for_summary_q=""
    local target_user_for_summary_q=""
    local target_owner_for_summary_q=""
    printf -v target_ssh_dir_for_summary_q '%q' "$target_ssh_dir_for_summary"
    printf -v target_authorized_keys_for_summary_q '%q' "$target_authorized_keys_for_summary"
    printf -v target_user_for_summary_q '%q' "$TARGET_USER"
    printf -v target_owner_for_summary_q '%q' "$target_owner_for_summary"
    local target_ssh_remote_command="read -r acfs_pubkey && test ! -L $target_ssh_dir_for_summary_q && install -d -m 700 -o $target_user_for_summary_q -g $target_user_for_summary_q $target_ssh_dir_for_summary_q && test ! -L $target_authorized_keys_for_summary_q && touch $target_authorized_keys_for_summary_q && { [ ! -s $target_authorized_keys_for_summary_q ] || tail -c 1 $target_authorized_keys_for_summary_q | od -An -t u1 | grep -qw 10 || printf \"\\n\" >> $target_authorized_keys_for_summary_q; } && if ! grep -qxF \"\$acfs_pubkey\" $target_authorized_keys_for_summary_q; then printf \"%s\\n\" \"\$acfs_pubkey\" >> $target_authorized_keys_for_summary_q; fi && chown $target_owner_for_summary_q $target_authorized_keys_for_summary_q && chmod 600 $target_authorized_keys_for_summary_q"
    local target_ssh_remote_command_q="$target_ssh_remote_command"
    target_ssh_remote_command_q=${target_ssh_remote_command_q//\'/\'\\\'\'}
    printf -v target_ssh_remote_command_q "'%s'" "$target_ssh_remote_command_q"
    local target_ssh_repair_command="cat ~/.ssh/acfs_ed25519.pub | ssh root@YOUR_SERVER_IP $target_ssh_remote_command_q"

    # A tool that failed doesn't lock anyone out. Leave the login steps out only
    # when the account itself may not be set up.
    local account_ready=false failure=""
    if acfs_summary_module_available users.ubuntu; then
        account_ready=true
        for failure in "${ACFS_PHASE_FAILURES[@]}"; do
            case "$failure" in
                "1/9 "* | "user_setup "* | "installer exited "*) account_ready=false ;;
            esac
        done
    fi

    local ssh_key_missing=false
    if [[ "$account_ready" == true && "${ACFS_SSH_KEY_WARNING:-false}" == true ]]; then
        ssh_key_missing=true
    fi

    # Commands stand out in blue.
    local command_on="" command_off=""
    printf -v command_on '%b' "$BLUE"
    printf -v command_off '%b' "$NC"
    local command_line=$'\n'"     $command_on"

    local -a login_steps=()
    if [[ "$account_ready" == true ]]; then
        if [[ "$ssh_key_missing" == true ]]; then
            login_steps+=("Set up SSH key access for $TARGET_USER using the instructions above.")
        fi
        login_steps+=("If you logged in as root, keep this connection open and test the"$'\n'"     $TARGET_USER login from another local terminal:$command_line$target_ssh_command$command_off")
    fi

    local -a next_steps=()
    if [[ "$summary_has_failures" == true ]]; then
        local unapproved=""
        for failure in "${ACFS_MODULE_FAILURES[@]}"; do
            [[ "$failure" != *" (checksum)" ]] || unapproved+="${unapproved:+, }${failure%% *}"
        done
        if [[ -n "$unapproved" ]]; then
            next_steps+=("There's nothing for you to fix here: $unapproved"$'\n'"     The maker changed the installer script, and ACFS doesn't run a version it hasn't approved yet. Resume tomorrow with the command below. If the list above names a tool that isn't mentioned here, check the log for that one.")
        else
            next_steps+=("Keep this session open and resolve the reported failures before proceeding.")
        fi
        next_steps+=("Resume the same installation:$command_line$(generate_resume_hint)$command_off")
        if acfs_summary_module_available acfs.doctor; then
            next_steps+=("See what works and what is missing:${command_line}acfs doctor$command_off")
        fi
        next_steps+=("${login_steps[@]}")
        next_steps+=("Open the onboarding lessons in your browser while you recover the VPS:${command_line}https://agent-flywheel.com/learn$command_off")
    else
        next_steps+=("${login_steps[@]}")
        if acfs_summary_module_available acfs.onboard; then
            next_steps+=("Run the onboarding tutorial:${command_line}onboard$command_off")
        fi
        if acfs_summary_module_available acfs.doctor; then
            next_steps+=("Check the selected installation:${command_line}acfs doctor$command_off")
        fi
        if acfs_summary_module_available stack.ntm; then
            next_steps+=("Start your agent cockpit:${command_line}ntm$command_off")
        fi
        if (( ${#optional_retry_ids[@]} > 0 )); then
            next_steps+=("After resolving the warnings, retry the skipped modules using this installation's options. For a checksum mismatch, verify that the chosen revision contains the corrected pin:$command_line$(acfs_smoke_install_fix_command "${optional_retry_ids[@]}")$command_off")
        fi
        if (( ${#next_steps[@]} == 0 )); then
            next_steps+=("Continue with the modules selected for this installation.")
        fi
    fi
    local next_steps_content="Next steps:" step
    local step_num=0
    for step in "${next_steps[@]}"; do
        ((step_num += 1))
        next_steps_content+=$'\n\n'"  $step_num. $step"
    done
    if [[ -n "${ACFS_LOG_FILE:-}" ]]; then
        next_steps_content+=$'\n\n'"Installation log: $ACFS_LOG_FILE"
    fi

    local summary_color="$GREEN"
    local summary_title="🎉 ACFS Installation Complete!"
    if [[ "$summary_has_failures" == "true" ]]; then
        summary_color="$RED"
        summary_title="⚠️  ACFS Installation Finished With Failures"
    fi

    {
        echo ""
        echo -e "${summary_color}${rule}${NC}"
        echo -e "${summary_color}  ${summary_title}${NC}"
        echo -e "${summary_color}${rule}${NC}"
        echo ""
        if [[ "$summary_has_failures" == "true" ]]; then
            echo -e "${RED}COMPLETED WITH FAILURES — the following did not install:${NC}"
            printf '  ✗ %s\n' "${summary_all_failures[@]}"
            echo -e "${GRAY}Re-run the installer (it resumes) or check the log to retry these.${NC}"
            echo ""
        fi
        if [[ ${#ACFS_OPTIONAL_MODULE_SKIPS[@]} -gt 0 ]]; then
            echo -e "${YELLOW}Optional modules skipped (not installed; see WARN lines above):${NC}"
            printf '  ○ %s\n' "${ACFS_OPTIONAL_MODULE_SKIPS[@]}"
            echo ""
        fi
        echo -e "Version: ${BLUE}$ACFS_VERSION${NC}"
        echo -e "Mode:    ${BLUE}$MODE${NC}"
        if [[ "$total_seconds" =~ ^[0-9]+$ ]]; then
            echo -e "Time:    ${BLUE}$((total_seconds / 60))m $((total_seconds % 60))s${NC}"
        fi
        echo ""
        # Show Tailscale auth section if applicable
        if [[ -n "$tailscale_section" ]]; then
            echo -e "${YELLOW}Service Authentication:${NC}"
            echo ""
            printf '%s\n' "$tailscale_section"
            echo ""
        fi
        # The commands contain backslashes: print them with %s, not echo -e.
        if [[ "$ssh_key_missing" == true ]]; then
            echo -e "${RED}SSH key setup required for $TARGET_USER:${NC}"
            echo ""
            echo "  You connected with a password, so no SSH key was copied to $TARGET_USER."
            echo "  You can't log in as $TARGET_USER until you set up SSH key access."
            echo "  Passwordless sudo for $TARGET_USER is not a login password."
            echo ""
            echo "  From your local machine, first try this only if you can already sign in as $TARGET_USER:"
            printf '     %s\n' "${command_on}${target_user_ssh_repair_command}${command_off}"
            echo ""
            echo "  This uses the $TARGET_USER account and does not ask for the VPS root password."
            echo ""
            echo "  If you only have the VPS root password or that cannot connect, use the root fallback:"
            printf '     %s\n' "${command_on}${target_ssh_repair_command}${command_off}"
            echo ""
            echo "  This asks for the VPS root password once, then installs your local key for $TARGET_USER."
            echo ""
            echo "  ssh-copy-id is optional and only works if you know the $TARGET_USER Linux account password:"
            printf '     %s\n' "${command_on}${target_ssh_copy_command}${command_off}"
            echo ""
        fi
        printf '%s\n' "$next_steps_content"
        echo ""
    } >&2
    if [[ "$summary_has_failures" == true ]]; then
        ACFS_FAILURE_SUMMARY_SHOWN=1
    fi
}

# ============================================================
# Main
# ============================================================
acfs_validate_ubuntu_target() {
    case "${TARGET_UBUNTU_VERSION:-}" in
        22.04|24.04|26.04) return 0 ;;
        *)
            log_error "Unsupported Ubuntu target; use 26.04 LTS (or supported 22.04/24.04 LTS)."
            return 1
            ;;
    esac
}

# OS upgrades require an explicit destination, including full installs and
# targeted repairs. --skip-ubuntu-upgrade wins regardless of argument order.
acfs_ubuntu_upgrade_requested() {
    [[ "${SKIP_UBUNTU_UPGRADE:-false}" != true ]] \
        && [[ "${TARGET_UBUNTU_VERSION_EXPLICIT:-false}" == true ]]
}

# Check SYSTEM upgrade evidence before gum, autofix, dependency bootstrap, or
# target-user state reset. Targeted selection and --skip-ubuntu-upgrade suppress
# new distribution upgrades; neither grants permission to modify a half-upgraded
# system. This read-only gate does not replace the phase's lock and recheck.
# The system path is fixed, never taken from caller environment.
acfs_guard_ubuntu_install_checkpoint() {
    local os_id stage
    [[ -f /etc/os-release ]] || return 0
    # shellcheck disable=SC1091
    if ! os_id=$(source /etc/os-release || exit 1; printf '%s\n' "${ID:-}"); then
        log_error "Cannot identify the OS before checking upgrade state."
        return 1
    fi
    [[ -n "$os_id" ]] || return 1
    [[ "$os_id" == ubuntu ]] || return 0
    if ! stage=$(acfs_read_upgrade_checkpoint /var/lib/acfs/state.json "$TARGET_UBUNTU_VERSION"); then
        log_error "Cannot validate system upgrade state. Inspect /var/lib/acfs/state.json before installing packages."
        return 1
    fi
    case "$stage" in
        not_started|completed) return 0 ;;
        pre_upgrade_reboot)
            if [[ "${RESET_STATE_ONLY:-false}" != true ]] && acfs_ubuntu_upgrade_requested; then
                return 0  # The upgrade phase validates/resumes this checkpoint.
            fi
            ;;
    esac
    log_error "Ubuntu recovery is incomplete (stage: $stage); normal package installation is blocked."
    log_info "Inspect the resume service and /var/log/acfs/upgrade_resume.log; preserve the checkpoint."
    log_info "  journalctl -u acfs-upgrade-resume"
    # This guard runs before the upgrade phase, whose own reset hint is
    # therefore never shown for these stages.
    log_info "Once the upgrade is resolved (or abandoned), set the checkpoint aside and rerun:"
    log_info "  sudo mv -- /var/lib/acfs/state.json /var/lib/acfs/state.json.backup.\$(date +%Y%m%d_%H%M%S)"
    return 1
}

# jq is required to validate and update install checkpoints; Python can read
# saved module selection but cannot replace jq for state validation.
acfs_checkpoint_jq_ready() {
    local jq_bin="" result=""
    jq_bin="$(acfs_early_system_binary_path jq)" &&
        result="$("$jq_bin" -er '.checkpoint' <<< '{"checkpoint":"ready"}' 2>/dev/null)" &&
        [[ "$result" == ready ]]
}

# A minimal Ubuntu image may have neither jq nor sudo. Print a command
# usable from the same root shell even when informational logging is quiet.
acfs_print_checkpoint_jq_recovery() {
    printf '%s\n' 'Run the following command as root, then retry the installer.' >&2
    if [[ "${ACFS_DISTRO_FAMILY:-ubuntu}" == arch ]]; then
        printf '  %s\n' 'pacman -S jq' >&2
    else
        printf '  %s\n' 'apt-get update && apt-get install --reinstall jq' >&2
    fi
}

acfs_install_checkpoint_jq() {
    local manager="" sudo_bin=""
    local -a runner=()
    if (( EUID != 0 )); then
        if ! sudo_bin="$(acfs_early_sudo_binary_path)"; then
            log_error "Install jq as root and retry. The installer could not obtain system sudo."
            return 1
        fi
        runner=("$sudo_bin")
    fi
    log_info "Installing jq to validate and save the installation checkpoint."
    if [[ "$ACFS_DISTRO_FAMILY" == arch ]]; then
        manager="$(acfs_early_system_binary_path pacman)" &&
            "${runner[@]}" "$manager" -S --noconfirm jq || return 1
    else
        manager="$(acfs_early_system_binary_path apt-get)" || return 1
        ubuntu_wait_for_packages || true
        local -a apt=("${runner[@]}" "$manager" -o DPkg::Lock::Timeout=600)
        # Try authenticated local archives before refreshing. Ubuntu container
        # images can purge cached debs in an update hook even if the mirror fails.
        local cached_output=""
        if cached_output=$("${apt[@]}" --no-download --reinstall install -y --no-install-recommends jq 2>&1) &&
            acfs_checkpoint_jq_ready; then
            return 0
        fi
        if ! "${apt[@]}" -o APT::Update::Error-Mode=any update -qq; then
            [[ -z "$cached_output" ]] || printf '%s\n' "$cached_output" >&2
            return 1
        fi
        "${apt[@]}" --reinstall install -y --no-install-recommends jq || return 1
    fi
    acfs_checkpoint_jq_ready
}

# Validate persisted intent before any package or operating-system changes.
# Existing custom checkpoints must identify the same target as this install.
# Default legacy checkpoints can predate target identity and scope metadata.
acfs_load_installation_selection() {
    type -t state_load_module_selection >/dev/null 2>&1 || return 0
    local state_file="${ACFS_STATE_FILE:-$ACFS_HOME/state.json}"
    if [[ "$state_file" != /* || "$state_file" == / ]]; then
        log_error "ACFS_STATE_FILE must be an absolute file path: $state_file"
        return 1
    fi
    if [[ -f "$state_file" && ! -L "$state_file" ]] &&
        ! acfs_checkpoint_jq_ready && ! acfs_early_system_binary_path python3 >/dev/null 2>&1; then
        log_error "Cannot inspect the saved checkpoint without a system JSON parser. Install jq and rerun the same command."
        acfs_print_checkpoint_jq_recovery
        return 1
    fi
    if [[ "$state_file" != "$TARGET_HOME/.acfs/state.json" ]] \
        && [[ -e "$state_file" || -L "$state_file" ]]; then
        state_load_module_selection "$state_file" "$TARGET_HOME" "$TARGET_USER" || return 1
    elif [[ "$state_file" == "$TARGET_HOME/.acfs/state.json" ]]; then
        state_load_module_selection "$state_file" "$TARGET_HOME" "$TARGET_USER" allow-legacy-identity || return 1
    else
        state_load_module_selection "$state_file" || return 1
    fi
    state_validate_module_selection_catalog "${ACFS_MODULES_IN_ORDER[@]}"
}

acfs_apply_saved_installation_selection() {
    # A new shell starts in vibe mode. Preserve the installation's accepted
    # policy unless --mode was explicit; a later profile mode can still override.
    if [[ "${ACFS_MODE_EXPLICIT:-false}" != true && -n "${ACFS_STATE_INSTALL_MODE:-}" ]]; then
        MODE="$ACFS_STATE_INSTALL_MODE"
    fi
    ACFS_SAVED_SELECTION_ACTIVE=false
    ACFS_SAVED_SELECTION_MODULES=()
    ACFS_SAVED_REQUESTED_MODULES=()
    if [[ "${ACFS_STATE_SELECTION_MODE:-legacy}" == scoped \
        && -z "${ACFS_CLI_PROFILE:-}" \
        && "${ACFS_INTERACTIVE:-false}" != true && "${ACFS_INTERACTIVE_RESUME_ONLY:-false}" != true ]] \
        && [[ ${#ONLY_MODULES[@]} -eq 0 && ${#ONLY_PHASES[@]} -eq 0 ]]; then
        # Saved intent is an implicit default, not a set of new --only roots.
        # Explicit module, phase, and profile choices can still expand it.
        ACFS_SAVED_SELECTION_MODULES=("${ACFS_STATE_SELECTED_MODULES[@]}")
        ACFS_SAVED_REQUESTED_MODULES=("${ACFS_STATE_REQUESTED_MODULES[@]}")
        ACFS_SAVED_SELECTION_ACTIVE=true
        log_info "Using the saved module selection (use --profile full to expand it)."
    fi
}

# Preview the same saved defaults without requiring privileges or checkpoint
# repair. Explicit selectors still inherit mode unless they override it.
acfs_preview_installation_selection() {
    type -t state_resolve_target_home >/dev/null 2>&1 || return 0
    local preview_home="" preview_acfs_home="" preview_state_file=""
    preview_home="$(state_resolve_target_home 2>/dev/null || true)"
    if [[ -z "$preview_home" ]]; then
        log_warn "Cannot resolve the saved installation target; showing the fallback manifest plan. Resolve the target before installing."
        return 0
    fi
    preview_acfs_home="${ACFS_HOME:-$preview_home/.acfs}"
    preview_state_file="${ACFS_STATE_FILE:-$preview_acfs_home/state.json}"
    if TARGET_HOME="$preview_home" ACFS_HOME="$preview_acfs_home" ACFS_STATE_FILE="$preview_state_file" \
        acfs_load_installation_selection; then
        acfs_apply_saved_installation_selection
    else
        log_warn "Cannot validate the saved module selection; showing the fallback manifest plan. Repair the checkpoint before installing."
    fi
}

main() {
    # The fleet tools refuse group/other-writable runtime files, and a login
    # user's per-user-group umask (0002 on Ubuntu) would make every installed
    # file 664. Nothing ACFS writes is meant to be group-writable.
    umask 022
    parse_args "$@"
    if [[ "$RESET_STATE_ONLY" == true && ( "$DRY_RUN" == true || "$PRINT_MODE" == true ) ]]; then
        log_error "--reset-state moves a checkpoint. Use it separately from --dry-run or --print."
        exit 1
    fi
    acfs_require_ref_arg_value "ACFS_REF" "${ACFS_REF:-}" "main"
    acfs_require_ref_arg_value "ACFS_CHECKSUMS_REF" "${ACFS_CHECKSUMS_REF:-}" "main"
    normalize_read_only_modes
    acfs_validate_ubuntu_target || exit 1

    if [[ -n "$BOOTSTRAP_ARCHIVE_PATH" && -n "${SCRIPT_DIR:-}" ]]; then
        log_fatal "--bootstrap-archive is only valid for streamed installs; local checkouts already provide the source tree"
    fi
    if [[ -n "$BOOTSTRAP_ARCHIVE_PATH" && "$PIN_REF_MODE" == "true" ]]; then
        log_fatal "--bootstrap-archive cannot be combined with --pin-ref"
    fi

    # --yes should always behave non-interactively (skip prompts), regardless of flag order.
    if [[ "$YES_MODE" == "true" ]]; then
        export ACFS_INTERACTIVE=false
    elif [[ "${ACFS_INTERACTIVE_RESUME_ONLY:-false}" == true && "$LIST_MODULES" != true \
        && "$PRINT_PLAN_MODE" != true && "$PRINT_MODE" != true && "$DRY_RUN" != true \
        && "$PIN_REF_MODE" != true ]] && ! (exec 3<>/dev/tty) 2>/dev/null; then
        log_error "The reviewed installation needs an interactive terminal for checkpoint and installation prompts."
        exit 1
    fi

    # Handle --pin-ref early (before any heavy setup) - just resolve SHA and exit
    if [[ "$PIN_REF_MODE" == "true" ]]; then
        fetch_commit_sha
        print_pinned_ref
        exit 0
    fi

    acfs_normalize_verified_installer_cache_configuration

    if [[ -z "${SCRIPT_DIR:-}" ]]; then
        # Resolve ACFS_REF to a specific commit SHA early to prevent mixed-ref installs.
        # Without this, we could download a tarball for one commit and later fetch commit metadata
        # (or resume scripts) from a newer commit if the branch/tag moves mid-install.
        if [[ -n "$BOOTSTRAP_ARCHIVE_PATH" ]]; then
            ACFS_COMMIT_SHA="(local archive)"
        else
            fetch_commit_sha
            if [[ -n "${ACFS_COMMIT_SHA_FULL:-}" ]]; then
                ACFS_REF="$ACFS_COMMIT_SHA_FULL"
                ACFS_RAW="https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${ACFS_REF}"
                export ACFS_REF ACFS_RAW
            fi
        fi
        # Download and extract the repo archive for curl-pipe mode.
        # This sets ACFS_BOOTSTRAP_DIR and related paths. If it fails, we cannot continue
        # because the library files (install_helpers.sh, etc.) won't be available.
        if ! bootstrap_repo_archive; then
            log_error "Bootstrap failed. Cannot continue without library files."
            log_error "Try again, or run from a local checkout instead of curl|bash."
            exit 1
        fi
        # Verify bootstrap succeeded - ACFS_BOOTSTRAP_DIR must be set for curl-pipe mode
        if [[ -z "${ACFS_BOOTSTRAP_DIR:-}" ]]; then
            log_error "Bootstrap did not set ACFS_BOOTSTRAP_DIR. This is a bug."
            exit 1
        fi

        # The streamed file was only a verifier. Continue exclusively in the
        # archive's ledger-attested install.sh so policy and runtime assets come
        # from one immutable repository object. The outer process waits so its
        # process-minted cleanup authority remains responsible for the temp tree.
        local verified_child_status=0
        ACFS_BOOTSTRAP_SUPERVISOR=true
        if acfs_run_verified_bootstrap_installer "$@"; then
            verified_child_status=0
        else
            verified_child_status=$?
        fi
        exit "$verified_child_status"
    fi

    # The verified installer owns the decision. Child tools must not inherit
    # the attempt identity and accidentally report on behalf of this run.
    export -n ACFS_INSTALL_ATTEMPT

    # Detect environment and source manifest index (mjt.5.3)
    # This must happen BEFORE any handlers that need module data
    detect_environment

    # No package-changing helper or per-user state reset may precede this gate.
    # Read-only inspection remains available for diagnosing interrupted runs.
    if [[ "$LIST_MODULES" != true && "$PRINT_PLAN_MODE" != true \
        && "$DRY_RUN" != true && "$PRINT_MODE" != true ]]; then
        acfs_guard_ubuntu_install_checkpoint || exit 1
    fi

    # Resolve the target and read its scope before upgrades, bootstrap packages,
    # or autofix can mutate the host. Explicit state reset remains a recovery
    # operation, and inspection modes remain usable with damaged checkpoints.
    if [[ "$LIST_MODULES" != true && "$PRINT_PLAN_MODE" != true \
        && "$DRY_RUN" != true && "$PRINT_MODE" != true ]]; then
        # Resolving a stale TARGET_HOME can rebase derived paths. An explicit
        # checkpoint (including one selected via ACFS_HOME) identifies the
        # installation to operate on; never silently substitute another one.
        local requested_state_file="${ACFS_STATE_FILE:-${ACFS_HOME:+$ACFS_HOME/state.json}}"
        if [[ "$RESET_STATE_ONLY" != true ]]; then
            ensure_root
            validate_target_user
        fi
        init_target_paths
        if [[ -n "$requested_state_file" && "$requested_state_file" != "$ACFS_STATE_FILE" ]]; then
            log_error "The checkpoint $requested_state_file conflicts with the resolved target home. Check TARGET_USER and TARGET_HOME."
            exit 1
        fi
        if [[ "$RESET_STATE_ONLY" != true ]]; then
            if ! acfs_load_installation_selection; then
                log_error "The saved module selection cannot be used safely. Resolve the checkpoint before reinstalling."
                exit 1
            fi
        fi
    elif [[ "$PRINT_PLAN_MODE" == true || "$DRY_RUN" == true || "$PRINT_MODE" == true ]]; then
        acfs_preview_installation_selection
    fi

    # Acquire install-wide flock to prevent concurrent install.sh processes.
    # Uses FD 199 (autofix.sh already uses FD 200 for its own lock).
    # Read-only modes (--list-modules, --print-plan, --dry-run, --print) skip locking.
    if [[ "$LIST_MODULES" != "true" ]] && [[ "$PRINT_PLAN_MODE" != "true" ]] \
       && [[ "$DRY_RUN" != "true" ]] && [[ "$PRINT_MODE" != "true" ]]; then
        local _acfs_lock_home="${TARGET_HOME:-}"
        if [[ -z "$_acfs_lock_home" ]]; then
            _acfs_lock_home="$(acfs_home_for_user "${TARGET_USER:-ubuntu}" || true)"
        fi
        if [[ -z "$_acfs_lock_home" ]] && [[ $EUID -eq 0 ]] && ! id "${TARGET_USER:-ubuntu}" &>/dev/null; then
            _acfs_lock_home="$(acfs_default_home_for_new_user "${TARGET_USER:-ubuntu}" 2>/dev/null || true)"
        fi
        if [[ -z "$_acfs_lock_home" ]] || [[ "$_acfs_lock_home" != /* ]]; then
            log_error "Unable to resolve TARGET_HOME for '${TARGET_USER:-ubuntu}'; export TARGET_HOME explicitly"
            exit 1
        fi
        local _acfs_lock_dir="${ACFS_HOME:-${_acfs_lock_home}/.acfs}"
        if ! mkdir -p "$_acfs_lock_home" "$_acfs_lock_dir" 2>/dev/null; then
            log_error "Unable to prepare the target home or ACFS install lock directory: $_acfs_lock_dir"
            exit 1
        fi
        local _acfs_lock_file="$_acfs_lock_dir/.install.lock"
        # NOTE: On bash 5.3+, `exec N>file` under set -e exits the script
        # before `if` can catch the failure. We test in a subshell first,
        # then only exec in the main shell if the subshell succeeded.
        local _acfs_lock_fd=""
        if (exec 199>>"$_acfs_lock_file") 2>/dev/null; then
            exec 199>>"$_acfs_lock_file"
            _acfs_lock_fd=199
        elif (exec 198>>"$_acfs_lock_file") 2>/dev/null; then
            exec 198>>"$_acfs_lock_file"
            _acfs_lock_fd=198
        fi
        if [[ -n "$_acfs_lock_fd" ]]; then
            if ! command -v flock &>/dev/null; then
                log_error "flock is required to serialize installations. Install util-linux and retry."
                exit 1
            fi
            # A read-only status probe can briefly hold a shared lock.
            # Give it time to exit before declaring another installer active.
            if ! flock -w 1 "$_acfs_lock_fd"; then
                # A second invocation only watches the lock holder. Its EXIT
                # trap must never update that installation's checkpoint.
                if acfs_attach_to_running_install "$_acfs_lock_file" "$_acfs_lock_dir/logs"; then
                    exit 0
                fi
                log_error "Wait for it to finish, then retry. Lock file: $_acfs_lock_file"
                exit 1
            fi
            acfs_remember_install_lock "$_acfs_lock_fd" "$_acfs_lock_file"
        else
            log_error "Unable to open ACFS install lock file: $_acfs_lock_file"
            exit 1
        fi

        acfs_lock_target_home "$_acfs_lock_home" || exit "$?"

        if [[ "$RESET_STATE_ONLY" != true ]]; then
            # The previous installer may have finished between the initial
            # validation and flock. Resolve the scope that actually won the lock.
            if ! acfs_load_installation_selection; then
                log_error "The saved checkpoint changed or cannot be validated. Inspect it before reinstalling."
                exit 1
            fi
            acfs_apply_saved_installation_selection
            ACFS_INSTALL_OWNS_CHECKPOINT=true
        fi
    fi

    # Source generated installers for manifest-driven execution (mjt.5.6)
    # Skip when we're only listing/printing plan or running dry-run/print-only modes.
    if [[ "$LIST_MODULES" != "true" ]] && [[ "$PRINT_PLAN_MODE" != "true" ]] && [[ "$DRY_RUN" != "true" ]] && [[ "$PRINT_MODE" != "true" ]]; then
        source_generated_installers
    fi

    # Map legacy --skip-* flags to SKIP_MODULES (mjt.5.5)
    # This allows --skip-postgres, --skip-vault, --skip-cloud to work
    # through the manifest-driven selection engine
    acfs_apply_legacy_skips

    # Apply profile if requested via CLI flag (bd-l56ty)
    if [[ -n "${ACFS_CLI_PROFILE:-}" ]]; then
        if ! acfs_apply_profile "$ACFS_CLI_PROFILE"; then
            exit 1
        fi
    fi

    # Interactive module selector if requested (--interactive) or resolve module selection (mjt.5.4)
    # Computes ACFS_EFFECTIVE_PLAN and ACFS_EFFECTIVE_RUN based on:
    # - CLI flags (--profile, --only, --skip, --no-deps, --only-phase)
    # - Legacy flags mapped above
    # - Manifest defaults and dependency graph
    local picker_reviewed=false
    if [[ "${ACFS_INTERACTIVE:-false}" == true && "${ACFS_INTERACTIVE_RESUME_ONLY:-false}" != true \
        && "${YES_MODE:-false}" != true && "$LIST_MODULES" != true && "$PRINT_PLAN_MODE" != true && "$DRY_RUN" != true ]]; then
        if ! acfs_interactive_module_selector; then
            exit 1
        fi
        # Legacy flags already seeded SKIP_MODULES. After review, use the
        # exact plan for legacy installs and verification, including mixed cloud selections.
        SKIP_POSTGRES=false
        SKIP_VAULT=false
        SKIP_CLOUD=false
        picker_reviewed=true
    else
        if ! acfs_resolve_selection; then
            exit 1
        fi
    fi

    # An empty plan cannot authorize an install or create a legacy/full-scope
    # checkpoint. Keep inspection and explicit state reset available.
    if [[ "$LIST_MODULES" != true && "$PRINT_PLAN_MODE" != true \
        && "$DRY_RUN" != true && "$PRINT_MODE" != true && "$RESET_STATE_ONLY" != true ]] \
        && { [[ "${ACFS_EFFECTIVE_PLAN+x}" != x ]] || [[ ${#ACFS_EFFECTIVE_PLAN[@]} -eq 0 ]]; }; then
        log_error "No modules selected. Choose a nonempty plan or inspect your selectors with --print-plan."
        exit 1
    fi

    # Handle --list-modules: print available modules and exit (mjt.5.3)
    if [[ "$LIST_MODULES" == "true" ]]; then
        list_modules
        exit 0
    fi

    # Handle --print-plan: print execution plan and exit (mjt.5.3/5.4)
    if [[ "$PRINT_PLAN_MODE" == "true" ]]; then
        print_execution_plan
        exit 0
    fi

    # Source inspection needs the resolved plan but no host preflight, package
    # bootstrap, or install confirmation. Keep --dry-run precedence when combined.
    if [[ "$PRINT_MODE" == true && "$DRY_RUN" != true ]]; then
        print_installer_sources || exit 1
        exit 0
    fi

    # Handle --reset-state: move state file aside and exit
    if [[ "$RESET_STATE_ONLY" == "true" ]]; then
        echo "Resetting ACFS state..." >&2
        local state_file="${ACFS_STATE_FILE:-$ACFS_HOME/state.json}"
        if [[ "$state_file" != /* || "$state_file" == / || -L "$state_file" || ( -e "$state_file" && ! -f "$state_file" ) ]]; then
            log_error "Cannot reset an unsafe checkpoint path: $state_file"
            exit 1
        fi
        if [[ -f "$state_file" ]]; then
            # Maintenance commands share the checkpoint lock, even when they
            # use a different install lock. The subshell closes its lock FD.
            if ! (export ACFS_STATE_FILE="$state_file"; _state_acquire_lock && state_backup_and_remove --install-target); then
                log_error "Failed to move the installation checkpoint aside: $state_file"
                exit 1
            fi
        else
            echo "No state file found at: $state_file" >&2
        fi
        exit 0
    fi

    # Resolve OS upgrades before ANY helper that can install packages or alter
    # package-manager configuration. The upgrade phase owns its own bootstrap,
    # preflight, confirmation, lock and reboot-resume state. General ACFS
    # preflight/autofix belongs after it, on the final operating system.
    if [[ "$DRY_RUN" != true && "$PRINT_MODE" != true ]]; then
        ensure_ubuntu
        acfs_require_readable_checkout || exit 1
        if acfs_ubuntu_upgrade_requested; then
            local -a upgrade_args=("$@")
            if [[ "$picker_reviewed" == true ]]; then
                acfs_build_reviewed_upgrade_args upgrade_args "$@" || exit 1
            fi
            if ! run_ubuntu_upgrade_phase "${upgrade_args[@]}"; then
                log_error "Ubuntu preparation failed; normal installation has not started."
                exit 1
            fi
        else
            log_debug "No new Ubuntu upgrade requested; system checkpoint gate still applies."
        fi
    fi

    # Fetch commit SHA for version display
    fetch_commit_sha

    # Print beautiful ASCII banner (now with gum if available!)
    print_banner

    if [[ "$DRY_RUN" == "true" ]]; then
        log_warn "Dry run mode - no changes will be made"
        echo ""
    fi

    # Run auto-fix checks before preflight (bd-19y9.3.4)
    if [[ "$SKIP_PREFLIGHT" != "true" ]]; then
        run_autofix_checks
    fi

    # Run pre-flight validation (Phase 0)
    if [[ "$SKIP_PREFLIGHT" != "true" ]]; then
        if ! run_preflight_checks; then
            exit 1
        fi
    fi

    # Dry-run mode should be truly non-destructive. Print the plan/summary and exit
    # before any system-modifying steps (apt/user/upgrade) can run.
    if [[ "$DRY_RUN" == "true" ]]; then
        print_execution_plan || true
        ACFS_SKILLS_AND_SUMMARY_DONE=1
        print_summary
        exit 0
    fi

    # Plan inspection and OS recovery have finished. If this install needs a
    # parser, obtain consent before changing packages and verify it before any
    # checkpoint repair, archive, or write. Base dependencies install curl/git.
    local install_confirmed=false
    if ! acfs_checkpoint_jq_ready; then
        confirm_or_exit
        install_confirmed=true
        if ! acfs_install_checkpoint_jq; then
            log_error "A working system jq is required. Resolve the package error, install jq, and retry; the checkpoint has been preserved."
            acfs_print_checkpoint_jq_recovery
            return 1
        fi
    fi

    acfs_log_init   # Start capturing stderr to log file (uses ACFS_HOME/logs)

    # ============================================================
    # State Management and Resume Logic (mjt.5.8)
    # ============================================================
    # Initialize state file location (uses TARGET_USER's home)
    ACFS_HOME="${ACFS_HOME:-$TARGET_HOME/.acfs}"
    ACFS_STATE_FILE="${ACFS_STATE_FILE:-$ACFS_HOME/state.json}"
    export ACFS_HOME ACFS_STATE_FILE

    if [[ "$DRY_RUN" != true ]] && type -t state_load_module_selection >/dev/null; then
        if ! acfs_load_installation_selection; then
            log_error "The saved module selection cannot be used safely. Resolve the checkpoint before reinstalling."
            exit 1
        fi
    fi

    # Validate and handle existing state only after its selection is checked.
    if type -t state_ensure_valid &>/dev/null; then
        if ! state_ensure_valid; then
            log_error "State validation failed. Aborting."
            exit 1
        fi
    fi

    # Check for resume scenario (if state functions available)
    if type -t confirm_resume &>/dev/null; then
        # Use || to capture non-zero exit codes without triggering set -e
        # confirm_resume returns: 0=resume, 1=fresh install, 2=user abort,
        # 3=checkpoint preparation failure. Unknown statuses also fail closed.
        local resume_result=0
        confirm_resume || resume_result=$?
        case $resume_result in
            0) # Resume - state functions will skip completed phases
                log_info "Resuming installation from last checkpoint..."
                ;;
            1) # Fresh install - confirm before proceeding, then initialize state
                [[ "$install_confirmed" == true ]] || confirm_or_exit
                if type -t state_init &>/dev/null; then
                    state_init || return 1
                fi
                ;;
            2) # Abort
                acfs_record_continue_outcome declined || exit 1
                log_info "Installation aborted by user."
                exit 0
                ;;
            *)
                log_error "Unable to prepare installation state for resume (status $resume_result)."
                log_error "Resolve the checkpoint error and re-run the installer."
                exit 1
                ;;
        esac
    else
        [[ "$install_confirmed" == true ]] || confirm_or_exit
    fi

    # Persist the approved plan before executing any modules, including base
    # dependencies. A failed or interrupted package operation must retain new
    # selections for the next resume, and a failed checkpoint write must stop
    # before package mutation. Targeted repairs union with the existing scope.
    if [[ "$DRY_RUN" != true ]] && type -t state_record_module_selection >/dev/null; then
        if ! state_record_module_selection --begin-install "${ACFS_EFFECTIVE_PLAN[@]}"; then
            log_error "Could not record the selected modules; installation has stopped before module execution."
            return 1
        fi
    fi

    # Normal ACFS dependencies belong after the OS upgrade decision (the
    # upgrade phase installs its own minimal requirements under its own lock)
    # and after the user's go-ahead: on Arch the first package install is a
    # full `pacman -Syu`, which must not upgrade the whole system before an
    # interactive user has answered the confirmation prompt.
    # Both helpers can change machine-wide APT policy. Keep even optional
    # presentation setup behind preflight, consent and checkpoint persistence.
    prepare_apt_for_installers  # No interactive apt hooks on Ubuntu (#70), wait for the package lock
    ubuntu_wait_for_packages || true
    if acfs_legacy_module_selected "cli.modern"; then
        install_gum_early
    fi
    ensure_base_deps

    # Base dependencies run before the resumable phase loop because state and
    # module verification need jq. Clear only older failures after checking
    # the actual dependencies, and retain any failure from this attempt.
    if [[ "$DRY_RUN" != "true" ]]; then
        acfs_verify_phase "base_deps" complete || return 1
        if type -t state_phase_reconcile &>/dev/null; then
            # This phase runs outside run_phase, but has the same recovery
            # obligation: a narrow repair cannot certify prior base failures
            # without checking the saved installation's required modules.
            state_phase_is_clean "base_deps" current || return 1
            state_verify_phase_recovery "base_deps" >/dev/null || return 1
            state_phase_reconcile "base_deps" previous || return 1
        fi
    fi

    # From here on the user has confirmed a real install: the cleanup() EXIT
    # trap's best-effort skills/summary fallback is only allowed to engage
    # past this point, so --help/--print/early-bootstrap-failure/user-decline
    # exits (all of which happen before this line) never trigger a bogus
    # "installation complete" summary or an unrequested skills install.
    ACFS_INSTALL_RUN_CONFIRMED=1

    if [[ "$DRY_RUN" != "true" ]]; then
        # Reserve the actual terminal checks before any resumable phase can
        # publish completion. Interruption leaves these modules pending.
        local -a smoke_modules=() ACFS_SMOKE_FAILED_MODULES=()
        local smoke_module
        if type -t state_update_smoke_pending >/dev/null; then
            for smoke_module in users.ubuntu shell.login base.filesystem \
                    lang.bun lang.uv lang.rust lang.go agents.claude agents.codex \
                    agents.antigravity stack.ntm acfs.onboard cli.modern; do
                if acfs_legacy_module_selected "$smoke_module"; then
                    smoke_modules+=("$smoke_module")
                fi
            done
            if [[ "$SKIP_POSTGRES" != true ]] && acfs_legacy_module_selected db.postgres18 && \
                    acfs_legacy_module_is_required db.postgres18; then
                smoke_modules+=(db.postgres18)
            fi
            if (( ${#smoke_modules[@]} )) && ! state_update_smoke_pending "" "${smoke_modules[*]}"; then
                log_error "Could not record the pending post-install checks. Installation has stopped."
                return 1
            fi
        fi

        # Execute phases with state tracking (mjt.5.8)
        # A historical completion record can skip work only after live
        # verification. Partial phases rerun their idempotent module checks.

        # Track installation timing for report_success
        local installation_start_time
        installation_start_time=$(date +%s)

        # Helper: Run phase with structured error reporting (mjt.5.8)
        _run_phase_with_report() {
            local phase_id="$1"
            local phase_display="$2"
            local phase_func="$3"
            local phase_num="${phase_display%%/*}"
            # Extract name after the leading "X/Y " prefix (robust to multi-digit totals).
            local phase_name="${phase_display#* }"

            # Show progress header before running phase
            if type -t show_progress_header &>/dev/null; then
                show_progress_header "$phase_num" 9 "$phase_name" "$installation_start_time" "$phase_id"
            fi
            ubuntu_wait_for_packages || true

            # Record-and-continue: a failing phase must not abort the run, or
            # later phases (critically "stack", which installs skills) and the
            # final print_summary would never be reached. Failures are
            # accumulated in ACFS_PHASE_FAILURES and named in the summary
            # instead of silently swallowed.
            local module_failures_before=${#ACFS_MODULE_FAILURES[@]}
            if type -t run_phase &>/dev/null; then
                if ! run_phase "$phase_id" "$phase_display" "$phase_func"; then
                    # Every later step overwrites CURRENT_STEP and LAST_ERROR, so
                    # name the modules that failed in this phase instead.
                    local -a phase_module_failures=("${ACFS_MODULE_FAILURES[@]:$module_failures_before}")
                    if (( ${#phase_module_failures[@]} > 0 )); then
                        local CURRENT_STEP="" LAST_ERROR="" LAST_ERROR_OUTPUT="" module_failure=""
                        for module_failure in "${phase_module_failures[@]}"; do
                            CURRENT_STEP+="${CURRENT_STEP:+, }${module_failure%% *}"
                            LAST_ERROR+="${LAST_ERROR:+; }${module_failure/%(checksum)/(checksum mismatch)}"
                        done
                    fi
                    # Use structured error reporting
                    if type -t report_failure &>/dev/null; then
                        report_failure "$phase_num" 9
                    else
                        log_error "Phase $phase_display failed"
                    fi
                    # Print precise resume hint (bd-31ps.9.1)
                    print_resume_hint "$phase_id" ""
                    ACFS_PHASE_FAILURES+=("$phase_display")
                    acfs_stop_if_strict "$installation_start_time"
                    return 1
                fi
            else
                # Fallback: direct call with basic error handling
                if ! "$phase_func"; then
                    log_error "Phase $phase_display failed"
                    print_resume_hint "$phase_id" ""
                    ACFS_PHASE_FAILURES+=("$phase_display")
                    acfs_stop_if_strict "$installation_start_time"
                    return 1
                fi
            fi
        }

        _run_phase_with_report "user_setup" "1/9 User Setup" normalize_user || true
        _run_phase_with_report "filesystem" "2/9 Filesystem" setup_filesystem || true
        _run_phase_with_report "shell_setup" "3/9 Shell Setup" setup_shell || true
        _run_phase_with_report "cli_tools" "4/9 CLI Tools" install_cli_tools || true
        _run_phase_with_report "languages" "5/9 Languages" install_languages || true
        _run_phase_with_report "agents" "6/9 Coding Agents" install_agents_phase || true
        _run_phase_with_report "cloud_db" "7/9 Cloud & DB" install_cloud_db || true
        _run_phase_with_report "stack" "8/9 Stack" install_stack_phase || true
        _run_phase_with_report "finalize" "9/9 Finalize" finalize || true

        # A narrow repair still accepts an installation-wide mode. Keep the
        # ACFS-owned sudo grant consistent with that mode even when user setup
        # was outside this run's selected phases.
        if ! acfs_reconcile_saved_sudo_policy; then
            log_error "ACFS sudo policy could not be reconciled; resolve the reported error and retry"
            ACFS_PHASE_FAILURES+=("ACFS sudo policy")
        fi

        # Keep selected AGY launches usable even when this run deliberately
        # omitted or resumed past finalization. A failure is retried next run.
        if ! acfs_install_agy_policy_runtime; then
            log_error "Antigravity launch policy runtime could not be installed; resolve the reported error and retry"
            ACFS_PHASE_FAILURES+=("Antigravity launch policy runtime")
        fi

        # Run after resumable phases, including narrow plans that deliberately
        # skip finalize. A policy failure must prevent a completion receipt;
        # the next run retries this owned operation without clearing unrelated
        # phase failures or leaving an unselected finalize phase failed.
        if ! acfs_configure_ntm_policy; then
            log_error "NTM launch policy could not be reconciled; resolve the reported error and retry"
            ACFS_PHASE_FAILURES+=("NTM launch policy")
        fi

        # Also check targeted installs, and detect a component that became
        # unavailable after its own phase completed.
        acfs_verify_installation || true

        # Always update manifest, checksums.yaml, and VERSION after all phases complete
        # This ensures resume installs get fresh metadata even if finalize was previously completed
        # Related: PR #44 - fix checksums.yaml becoming stale on resume installs
        local metadata_source_root="${SCRIPT_DIR:-${ACFS_BOOTSTRAP_DIR:-}}"
        if [[ -n "$metadata_source_root" ]] && [[ -d "$metadata_source_root" ]]; then
            if [[ -f "$metadata_source_root/checksums.yaml" ]]; then
                log_detail "Ensuring checksums.yaml is up to date"
                install_checksums_yaml "$ACFS_HOME/checksums.yaml" || true
                $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/checksums.yaml" 2>/dev/null || true
            fi
            if [[ -f "$metadata_source_root/VERSION" ]]; then
                log_detail "Ensuring VERSION is up to date"
                install_asset "VERSION" "$ACFS_HOME/VERSION" || true
                $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/VERSION" 2>/dev/null || true
            fi
            if [[ -f "$metadata_source_root/CHANGELOG.md" ]]; then
                install_asset "CHANGELOG.md" "$ACFS_HOME/CHANGELOG.md" || true
                $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/CHANGELOG.md" 2>/dev/null || true
            fi
            if [[ -f "$metadata_source_root/acfs.manifest.yaml" ]]; then
                log_detail "Ensuring acfs.manifest.yaml is up to date"
                install_asset "acfs.manifest.yaml" "$ACFS_HOME/acfs.manifest.yaml" || true
                $SUDO chown "$TARGET_USER:$TARGET_USER" "$ACFS_HOME/acfs.manifest.yaml" 2>/dev/null || true
            fi
        fi

        # Smoke probes honor the resolved selection, including targeted repairs.
        # A successful manifest check alone does not establish target-user access.
        SMOKE_TEST_FAILED=false
        run_smoke_test || SMOKE_TEST_FAILED=true
        if (( ${#smoke_modules[@]} )); then
            # An unclassified failure leaves the whole reservation in place.
            if [[ "$SMOKE_TEST_FAILED" != true ]] || (( ${#ACFS_SMOKE_FAILED_MODULES[@]} )); then
                if ! state_update_smoke_pending "${smoke_modules[*]}" "${ACFS_SMOKE_FAILED_MODULES[*]}"; then
                    log_error "Could not save the post-install check results. Resume to verify them again."
                    SMOKE_TEST_FAILED=true
                fi
            fi
        fi

        # Decide terminal status before emitting any completion UI, success
        # artifact, webhook, or notification. This includes smoke-test failure,
        # which used to be discovered only after success was already sent.
        local installation_end_time total_seconds
        installation_end_time=$(date +%s)
        total_seconds=$((installation_end_time - installation_start_time))
        if type -t state_record_scoped_install_verified >/dev/null && ! acfs_install_run_has_failures && \
                [[ -z "${ACFS_OPTIONAL_MODULE_SKIPS[*]:-}" ]]; then
            if ! state_record_scoped_install_verified "${ACFS_EFFECTIVE_PLAN[@]}"; then
                log_error "Could not save the verified installation result. Resume to verify it again."
                ACFS_PHASE_FAILURES+=("could not save the verified installation result")
            fi
        fi
        if ! acfs_install_run_has_failures && ! acfs_update_saved_resume_command; then
            log_warn "Could not update the saved resume command; 'acfs continue' may show an old one."
        fi
        acfs_report_success_if_clean "$total_seconds"
    fi

    # Normal completion path reached: the phase loop above already gave the
    # "stack" phase (which installs skills via its manifest-mapped installer) its
    # chance to run, so the EXIT-trap fallback in cleanup() must not repeat it.
    ACFS_SKILLS_AND_SUMMARY_DONE=1
    print_summary "${total_seconds:-}"

    local terminal_exit_status=0
    acfs_install_terminal_exit_status || terminal_exit_status=$?
    if [[ "$terminal_exit_status" -ne 0 ]]; then
        exit "$terminal_exit_status"
    fi
    acfs_record_continue_outcome completed
    # After an Ubuntu upgrade, each login shows how this installation is going
    # (scripts/lib/upgrade_resume.sh). That's over, whoever started this run.
    $SUDO rm -f /etc/update-motd.d/00-acfs-upgrade || true
}

main "$@"
