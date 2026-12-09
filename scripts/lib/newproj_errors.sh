#!/usr/bin/env bash
# ============================================================
# ACFS newproj TUI Wizard - Error Handling and Recovery
# Provides robust error handling, signal management, and cleanup
# ============================================================

# Prevent multiple sourcing
if [[ -n "${_ACFS_NEWPROJ_ERRORS_SH_LOADED:-}" ]]; then
    return 0
fi
_ACFS_NEWPROJ_ERRORS_SH_LOADED=1

# ============================================================
# Configuration
# ============================================================

# Colors for error messages
readonly NEWPROJ_RED='\033[0;31m'
readonly NEWPROJ_YELLOW='\033[0;33m'
readonly NEWPROJ_NC='\033[0m'

# Minimum terminal size
readonly MIN_TERMINAL_COLS=60
readonly MIN_TERMINAL_LINES=15

# ============================================================
# State Management
# ============================================================

# Items to clean up on exit
declare -ga WIZARD_CLEANUP_ITEMS=()

# Transaction state
WIZARD_TRANSACTION_ACTIVE=false
declare -ga WIZARD_CREATED_FILES=()
WIZARD_PROJECT_ROOT=""

# Saved terminal state
SAVED_STTY=""

# Current screen for redraw
WIZARD_CURRENT_SCREEN=""

# Redraw function (set by TUI framework)
WIZARD_REDRAW_FUNCTION=""

newproj_tty_printf() {
    local format="$1"
    shift

    if [[ -z "${BATS_TEST_NAME:-}" && -z "${ACFS_TEST_MODE:-}" ]] && [[ -w /dev/tty ]] && { printf "$format" "$@" > /dev/tty; } 2>/dev/null; then
        return 0
    fi

    printf "$format" "$@" >&2
}

# Both project-creation interfaces must honor the same saved policy as cc.
# Do not use an ambient MODE: an older shell can retain MODE=vibe after the
# installation changes to Safe mode. Existing project settings are preserved
# by the callers; this generates defaults only for a new settings file.
newproj_claude_settings() (
    local lib_dir selected runtime user saved_mode mode=vibe
    local -a checkpoints=()
    local PATH=/usr/sbin:/usr/bin:/sbin:/bin
    lib_dir=$(CDPATH='' cd -- "${BASH_SOURCE[0]%/*}" && pwd -P) || return 1
    # Read policy in a subshell: state.sh and the wizard both define state_get.
    # shellcheck source=state.sh
    if source "$lib_dir/state.sh" --selection-only &&
        user=$(state_resolve_current_user) &&
        selected=$(state_get_launch_file "$HOME" "${ACFS_STATE_FILE:-}"); then
        runtime="${ACFS_HOME:-$HOME/.acfs}"
        runtime="${runtime%/}/state.json"
        if [[ "$selected" != "$HOME/.acfs/state.json" || -e "$selected" || -L "$selected" ]]; then
            checkpoints+=("$selected")
        fi
        # Either Safe setting must be respected when a separate runtime and
        # home checkpoint are present. ACFS_STATE_FILE explicitly selects one.
        if [[ -z "${ACFS_STATE_FILE:-}" && "$runtime" != "$HOME/.acfs/state.json" &&
              "$runtime" != "$selected" ]]; then
            checkpoints+=("$runtime")
        fi
    else
        mode=invalid
    fi

    local checkpoint legacy
    for checkpoint in "${checkpoints[@]}"; do
        legacy=false
        [[ "$checkpoint" != "$HOME/.acfs/state.json" ]] || legacy=true
        # Pass a single bounded, no-follow snapshot to the same decoder and
        # catalogue validator as an agent launch. A FIFO must never hang setup.
        if ! saved_mode=$(set -o pipefail
            python3 -I - "$checkpoint" <<'ACFS_NEWPROJ_READ_STATE_PY' | (
import os
import stat
import sys

try:
    fd = os.open(sys.argv[1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as source:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            sys.exit(1)
        data = source.read(1024 * 1024 + 1)
        if len(data) > 1024 * 1024:
            sys.exit(1)
        sys.stdout.buffer.write(data)
except OSError:
    sys.exit(1)
ACFS_NEWPROJ_READ_STATE_PY
                _state_decode_module_selection /dev/fd/3 "$HOME" "$user" true "$legacy" 3<&0 &&
                    state_validate_module_selection_catalog_file "$lib_dir/../generated/manifest_index.sh" &&
                    printf '%s\n' "${ACFS_STATE_INSTALL_MODE:-safe}"
            )
        ); then
            mode=invalid
            break
        elif [[ "$saved_mode" != vibe ]]; then
            mode=safe
            break
        fi
    done
    if [[ "$mode" == invalid ]]; then
        printf '%s\n' 'ACFS newproj: cannot validate saved installation mode; using safe Claude permissions.' >&2
    fi
    python3 -I - "$mode" <<'ACFS_NEWPROJ_CLAUDE_SETTINGS_PY'
import json
import sys

permissions = ({"allow": ["Read", "Edit", "Write", "Bash"]} if sys.argv[1] == "vibe"
               else {"defaultMode": "default", "allow": []})
print(json.dumps({"permissions": permissions}, indent=2))
ACFS_NEWPROJ_CLAUDE_SETTINGS_PY
)

# ============================================================
# Cleanup Registration
# ============================================================

# Normalize a path to an absolute form when possible.
# Usage: normalize_path "/path/or/relative"
normalize_path() {
    local path="$1"

    if [[ -z "$path" ]]; then
        return 1
    fi

    # Expand ~
    if [[ "$path" == "~" ]]; then
        path="$HOME"
    elif [[ ${path:0:1} == "~" && ${path:1:1} == "/" ]]; then
        path="${HOME}/${path:2}"
    fi

    # Make absolute if relative
    if [[ "$path" != /* ]]; then
        path="$(pwd)/$path"
    fi

    # Resolve parent directory when possible
    local parent
    parent=$(dirname "$path")
    if [[ -d "$parent" ]]; then
        local resolved_parent
        resolved_parent=$(cd "$parent" 2>/dev/null && pwd) || true
        if [[ -n "$resolved_parent" ]]; then
            path="$resolved_parent/$(basename "$path")"
        fi
    fi

    # Strip trailing slashes (except root)
    while [[ "$path" != "/" && "$path" == */ ]]; do
        path="${path%/}"
    done

    printf '%s' "$path"
}

# Validate cleanup target to avoid catastrophic deletions.
# Usage: safe_cleanup_target "/path"
safe_cleanup_target() {
    local raw="$1"
    local target
    target=$(normalize_path "$raw") || return 1

    case "$target" in
        ""|"/"|"."|".."|"/."|"/.." )
            return 1
            ;;
    esac

    if [[ -n "${HOME:-}" && "$target" == "$HOME" ]]; then
        return 1
    fi

    if [[ -n "${WIZARD_PROJECT_ROOT:-}" ]]; then
        local root
        root=$(normalize_path "$WIZARD_PROJECT_ROOT") || return 1

        # Refuse unsafe roots
        if [[ "$root" == "/" || ( -n "${HOME:-}" && "$root" == "$HOME" ) ]]; then
            return 1
        fi

        if [[ "$target" != "$root" && "$target" != "$root/"* ]]; then
            return 1
        fi
    fi

    printf '%s' "$target"
}

# Register an item for cleanup on exit
# Usage: register_cleanup "/path/to/file_or_dir"
register_cleanup() {
    local item="$1"

    local existing
    for existing in "${WIZARD_CLEANUP_ITEMS[@]}"; do
        if [[ "$existing" == "$item" ]]; then
            return 0
        fi
    done

    WIZARD_CLEANUP_ITEMS+=("$item")
    log_debug "Registered for cleanup: $item" 2>/dev/null || true
}

# Remove an item from cleanup list (when successfully committed)
# Usage: unregister_cleanup "/path/to/file_or_dir"
unregister_cleanup() {
    local item="$1"
    local new_items=()
    for i in "${WIZARD_CLEANUP_ITEMS[@]}"; do
        if [[ "$i" != "$item" ]]; then
            new_items+=("$i")
        fi
    done
    WIZARD_CLEANUP_ITEMS=("${new_items[@]}")
    log_debug "Unregistered from cleanup: $item" 2>/dev/null || true
}

# ============================================================
# Signal Handlers
# ============================================================

# Main cleanup function called on exit
cleanup_on_exit() {
    local exit_code=$?

    log_debug "Running cleanup with exit code: $exit_code" 2>/dev/null || true

    # Clean up registered items if we're exiting with error
    if [[ "$exit_code" -ne 0 && "$WIZARD_TRANSACTION_ACTIVE" == "true" ]]; then
        for item in "${WIZARD_CLEANUP_ITEMS[@]}"; do
            local safe_item
            safe_item=$(safe_cleanup_target "$item") || {
                log_warn "Skipping unsafe cleanup target: $item" 2>/dev/null || true
                continue
            }
            log_debug "Cleaning up: $safe_item" 2>/dev/null || true
            rm -rf "$safe_item" 2>/dev/null || true
        done
    fi

    # Restore terminal state
    if [[ -n "${SAVED_STTY:-}" ]]; then
        stty "$SAVED_STTY" 2>/dev/null || true
    fi

    # Show cursor if hidden
    tput cnorm 2>/dev/null || true

    # Clear any line formatting
    echo -e "${NEWPROJ_NC}" 2>/dev/null || true

    # Finalize logging if available
    if declare -f finalize_logging &>/dev/null; then
        finalize_logging "$exit_code"
    fi

    return "$exit_code"
}

# Handle Ctrl+C interrupt
handle_interrupt() {
    local current_screen="${WIZARD_CURRENT_SCREEN:-unknown}"

    log_warn "Interrupt received on screen: $current_screen" 2>/dev/null || true

    # Show confirmation prompt
    echo ""
    echo -e "${NEWPROJ_YELLOW}Wizard interrupted.${NEWPROJ_NC}"

    # Read with timeout to prevent hanging
    local confirm=""
    read -r -t 30 -p "Cancel wizard? (y/N) " confirm < /dev/tty || true
    if [[ "$confirm" =~ ^[Yy]$ ]]; then
        log_info "User confirmed cancellation" 2>/dev/null || true
        echo -e "${NEWPROJ_RED}Wizard cancelled.${NEWPROJ_NC}"
        exit 130  # 128 + SIGINT
    else
        log_info "User continued after interrupt" 2>/dev/null || true
        echo ""
        echo "Continuing..."
        # Redraw current screen if function is available
        redraw_current_screen
    fi
}

# Handle terminal resize
handle_resize() {
    local new_cols
    local new_lines
    new_cols=$(tput cols 2>/dev/null || echo 80)
    new_lines=$(tput lines 2>/dev/null || echo 24)

    log_debug "Terminal resized to ${new_cols}x${new_lines}" 2>/dev/null || true

    # Check minimum size
    if [[ "$new_cols" -lt "$MIN_TERMINAL_COLS" || "$new_lines" -lt "$MIN_TERMINAL_LINES" ]]; then
        log_warn "Terminal too small: ${new_cols}x${new_lines}" 2>/dev/null || true
        show_terminal_too_small_message "$new_cols" "$new_lines"
    else
        redraw_current_screen
    fi
}

# Redraw the current screen
redraw_current_screen() {
    if [[ -n "$WIZARD_REDRAW_FUNCTION" ]] && declare -f "$WIZARD_REDRAW_FUNCTION" &>/dev/null; then
        "$WIZARD_REDRAW_FUNCTION"
    fi
}

# Show message when terminal is too small
show_terminal_too_small_message() {
    local cols="${1:-0}"
    local lines="${2:-0}"

    clear
    echo ""
    echo -e "${NEWPROJ_YELLOW}Terminal too small!${NEWPROJ_NC}"
    echo ""
    echo "Current size: ${cols}x${lines}"
    echo "Minimum required: ${MIN_TERMINAL_COLS}x${MIN_TERMINAL_LINES}"
    echo ""
    echo "Please resize your terminal and the wizard will continue."
}

# Setup all signal handlers
# Usage: setup_signal_handlers
setup_signal_handlers() {
    # Save current terminal settings
    SAVED_STTY=$(stty -g 2>/dev/null || true)

    # Install handlers
    trap cleanup_on_exit EXIT
    trap handle_interrupt INT
    trap handle_resize WINCH

    log_debug "Signal handlers installed" 2>/dev/null || true
}

# ============================================================
# Pre-flight Checks
# ============================================================

# Run all pre-flight checks before starting wizard
# Returns: 0 if all checks pass, 1 if critical check fails
preflight_check() {
    local errors=()
    local warnings=()

    log_info "Running pre-flight checks..." 2>/dev/null || true

    # Check terminal is interactive
    if ! [[ -t 0 && -t 1 ]]; then
        errors+=("Not running in interactive terminal (stdin/stdout not TTY)")
    fi

    # Check terminal size
    local cols
    local lines
    cols=$(tput cols 2>/dev/null || echo 0)
    lines=$(tput lines 2>/dev/null || echo 0)

    if [[ "$cols" -lt "$MIN_TERMINAL_COLS" || "$lines" -lt "$MIN_TERMINAL_LINES" ]]; then
        errors+=("Terminal too small (${cols}x${lines}). Minimum: ${MIN_TERMINAL_COLS}x${MIN_TERMINAL_LINES}")
    fi

    # Check required commands
    local required_cmds=(git python3)
    for cmd in "${required_cmds[@]}"; do
        if ! command -v "$cmd" &>/dev/null; then
            errors+=("Required command not found: $cmd")
        fi
    done

    # Check optional commands
    local optional_cmds=(br gum glow)
    for cmd in "${optional_cmds[@]}"; do
        if ! command -v "$cmd" &>/dev/null; then
            warnings+=("Optional command not found: $cmd (some features may be limited)")
        fi
    done

    # Check write permissions in common locations
    if [[ -n "${HOME:-}" ]] && [[ ! -w "$HOME" ]]; then
        warnings+=("No write permission to home directory")
    fi

    # Report warnings
    for warn in "${warnings[@]}"; do
        log_warn "$warn" 2>/dev/null || true
        echo -e "  ${NEWPROJ_YELLOW}!${NEWPROJ_NC} $warn"
    done

    # Report errors
    if [[ ${#errors[@]} -gt 0 ]]; then
        echo "" >&2
        echo -e "${NEWPROJ_RED}Pre-flight checks failed:${NEWPROJ_NC}" >&2
        for err in "${errors[@]}"; do
            log_error "$err" 2>/dev/null || true
            echo -e "  ${NEWPROJ_RED}✗${NEWPROJ_NC} $err" >&2
        done
        echo "" >&2
        return 1
    fi

    log_info "Pre-flight checks passed" 2>/dev/null || true
    return 0
}

# ============================================================
# Error Recovery Functions
# ============================================================

# Try to create a directory with error handling
# Usage: try_create_directory "/path/to/dir"
# Returns: 0 on success, 1 on failure
try_create_directory() {
    local dir="$1"
    local first_entry=""

    log_debug "Creating directory: $dir" 2>/dev/null || true

    # Check if path already exists
    if [[ -e "$dir" ]]; then
        if [[ ! -d "$dir" ]]; then
            log_error "Path exists and is not a directory: $dir" 2>/dev/null || true
            show_error_with_recovery "exists" "Path exists and is not a directory: $dir"
            return 1
        fi

        if [[ ! -r "$dir" || ! -x "$dir" ]]; then
            log_error "Cannot inspect existing directory: $dir" 2>/dev/null || true
            show_error_with_recovery "permission" "Cannot inspect existing directory: $dir"
            return 1
        fi

        if [[ ! -w "$dir" ]]; then
            log_error "No write permission to directory: $dir" 2>/dev/null || true
            show_error_with_recovery "permission" "No write permission to: $dir"
            return 1
        fi

        first_entry=$(find "$dir/." -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null) || {
            log_error "Cannot inspect existing directory: $dir" 2>/dev/null || true
            show_error_with_recovery "permission" "Cannot inspect existing directory: $dir"
            return 1
        }

        if [[ -n "$first_entry" ]]; then
            log_error "Directory already exists and is not empty: $dir" 2>/dev/null || true
            show_error_with_recovery "exists" "Directory already exists and is not empty: $dir"
            return 1
        fi

        log_info "Using existing empty directory: $dir" 2>/dev/null || true
        return 0
    fi

    # Check parent directory exists and is usable for creation.
    local parent_dir
    parent_dir=$(dirname "$dir")
    if [[ ! -d "$parent_dir" ]]; then
        log_error "Parent directory does not exist: $parent_dir" 2>/dev/null || true
        show_error_with_recovery "no_parent" "Parent directory does not exist: $parent_dir"
        return 1
    fi

    if [[ ! -w "$parent_dir" || ! -x "$parent_dir" ]]; then
        log_error "Cannot create entries in parent directory: $parent_dir" 2>/dev/null || true
        show_error_with_recovery "permission" "Cannot create entries in parent directory: $parent_dir"
        return 1
    fi

    # Try to create the directory
    mkdir -p "$dir" 2>/dev/null
    local errno=$?
    if [[ $errno -ne 0 ]]; then
        log_error "Failed to create directory: $dir (errno: $errno)" 2>/dev/null || true

        # Try to diagnose the error
        if ! df "$(dirname "$dir")" &>/dev/null; then
            show_error_with_recovery "disk_full" "Failed to create directory (disk may be full)"
        else
            show_error_with_recovery "unknown" "Failed to create directory: $dir"
        fi
        return $errno
    fi

    # Register for cleanup and track for rollback
    register_cleanup "$dir"
    track_created_file "$dir"

    log_file_op "MKDIR" "$dir" "OK" 2>/dev/null || true
    return 0
}

# Run a project tool without repository selectors inherited from a Git hook,
# worktree, or surrounding agent session. Even `git -C` follows GIT_DIR and
# GIT_WORK_TREE, and an inherited index/object directory can modify another
# project while reporting success here. br may invoke Git internally too.
# Keep account-level Git configuration, identity, authentication and templates;
# only repository-local state and injected per-command configuration are reset.
# Beads also honors workspace/database overrides independently of cwd. A new
# project must never inherit the calling agent's tracker or external cache.
# Also used immediately before exec when handing the project to an agent,
# NTM, or an interactive shell; creation-time isolation alone is insufficient.
newproj_clear_project_environment() {
    local name
    for name in GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE \
        GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_NAMESPACE \
        GIT_IMPLICIT_WORK_TREE GIT_GRAFT_FILE GIT_REPLACE_REF_BASE GIT_PREFIX \
        GIT_SHALLOW_FILE GIT_SUPER_PREFIX GIT_INTERNAL_SUPER_PREFIX \
        GIT_CEILING_DIRECTORIES GIT_DISCOVERY_ACROSS_FILESYSTEM \
        GIT_CONFIG GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT \
        BEADS_DIR BEADS_DB BD_DB BD_DATABASE BEADS_JSONL BEADS_CACHE_DIR; do
        unset "$name" || return 1
    done
    # Entries accompany GIT_CONFIG_COUNT, but must not leak into child tools
    # that construct their own numbered Git configuration environment.
    for name in "${!GIT_CONFIG_KEY_@}" "${!GIT_CONFIG_VALUE_@}"; do
        [[ -n "$name" ]] || continue
        unset "$name" || return 1
    done
}

# The subshell preserves every caller variable, including on command failure.
newproj_run_project_command() (
    newproj_clear_project_environment || return 1
    "$@"
)

# Try to initialize git repository
# Usage: try_git_init "/path/to/dir"
try_git_init() {
    local dir="$1"

    log_debug "Initializing git in: $dir" 2>/dev/null || true

    # Check if already a git repo
    if [[ -d "$dir/.git" ]]; then
        log_info "Already a git repository: $dir" 2>/dev/null || true
        return 0
    fi

    # -q: this runs under run_screen_handler_capture, which treats the last
    # stdout line as the next screen id; "Initialized empty Git repository…"
    # became an "Unknown screen" abort on [r] Retry.
    newproj_run_project_command git -C "$dir" init -q -b main 2>/dev/null
    local errno=$?
    if [[ $errno -ne 0 ]]; then
        log_error "git init failed in $dir (errno: $errno)" 2>/dev/null || true
        show_error_with_recovery "git_init" "Failed to initialize git repository"
        return $errno
    fi

    track_created_file "$dir/.git"
    log_cmd "git init" 0 2>/dev/null || true
    return 0
}

# Try to initialize beads (br)
# Usage: try_br_init "/path/to/dir"
try_br_init() {
    local dir="$1"

    log_debug "Initializing br in: $dir" 2>/dev/null || true

    # Check if br is available
    if ! command -v br &>/dev/null; then
        log_warn "br not found - skipping beads initialization" 2>/dev/null || true
        newproj_tty_printf "%b\n" "${NEWPROJ_YELLOW}Note: br not installed. Skipping beads setup.${NEWPROJ_NC}"
        return 2
    fi

    # Check if already initialized
    if [[ -d "$dir/.beads" ]]; then
        log_info "Beads already initialized: $dir" 2>/dev/null || true
        return 0
    fi

    # Capture output so a failure reason is never silently discarded
    # (GH #315: users saw .beads missing with no explanation).
    local br_output=""
    br_output=$(cd "$dir" && newproj_run_project_command br init 2>&1)
    local errno=$?
    if [[ $errno -ne 0 ]]; then
        log_warn "br init failed in $dir (errno: $errno): $br_output" 2>/dev/null || true
        newproj_tty_printf "%b\n" "${NEWPROJ_YELLOW}Warning: Failed to initialize beads (br init exit $errno). You can run 'br init' later.${NEWPROJ_NC}"
        if [[ -n "$br_output" ]]; then
            newproj_tty_printf "%b\n" "${NEWPROJ_YELLOW}br init said: $br_output${NEWPROJ_NC}"
        fi
        return 2
    fi

    track_created_file "$dir/.beads"
    log_cmd "br init" 0 2>/dev/null || true
    return 0
}

# Try to write a file
# Usage: try_write_file "/path/to/file" "content"
try_write_file() {
    local file="$1"
    local content="$2"

    log_debug "Writing file: $file" 2>/dev/null || true

    if ! command -v python3 >/dev/null 2>&1; then
        show_error_with_recovery "write" "Safe wizard file creation requires python3"
        return 1
    fi

    if [[ -e "$file" || -L "$file" ]]; then
        log_error "Refusing to overwrite existing file: $file" 2>/dev/null || true
        show_error_with_recovery "exists" "Refusing to overwrite existing file: $file"
        return 1
    fi

    # Hold directory descriptors through creation: neither a linked ancestor
    # nor a leaf created after the check above may redirect/truncate the write.
    # Content uses stdin, not argv/environment. NUL records preserve even
    # newline-containing paths while tracking only directories we created.
    local writer_fd writer_pid created_path
    if ! exec {writer_fd}< <(
        set -o pipefail
        printf '%s' "$content" | python3 -I /dev/fd/3 "$file" 3<<'ACFS_NEWPROJ_WRITE_PY'
from contextlib import contextmanager, ExitStack
import os
import sys


@contextmanager
def opened(name, flags, mode=0o755, parent=None):
    with ExitStack() as owner:
        descriptor = os.open(name, flags, mode, dir_fd=parent)
        owner.callback(os.close, descriptor)
        yield descriptor


def record(path):
    sys.stdout.buffer.write(os.fsencode(path) + b"\0")
    sys.stdout.buffer.flush()


path = sys.argv[1]
try:
    parts = path.split("/")
    if parts[-1] in ("", ".", ".."):
        raise ValueError("file path must name an ordinary file")
    data = memoryview(sys.stdin.buffer.read())
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    prefix = "/" if path.startswith("/") else ""
    with ExitStack() as handles:
        parent = handles.enter_context(opened(prefix or ".", flags))
        for part in parts[:-1]:
            if part in ("", "."):
                continue
            prefix = os.path.join(prefix, part)
            try:
                child = handles.enter_context(opened(part, flags, parent=parent))
            except FileNotFoundError:
                try:
                    os.mkdir(part, mode=0o755, dir_fd=parent)
                except FileExistsError:
                    pass  # Another creator won; open without following links.
                else:
                    record(prefix)
                child = handles.enter_context(opened(part, flags, parent=parent))
            parent = child
        output = handles.enter_context(opened(parts[-1], os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                                              mode=0o644, parent=parent))
        while data:
            written = os.write(output, data)
            if written <= 0:
                raise OSError("file write made no progress")
            data = data[written:]
        os.fsync(output)
        record(path)
except FileExistsError:
    print("Refusing to overwrite existing file: " + path, file=sys.stderr)
    sys.exit(1)
except (OSError, ValueError) as error:
    print("Cannot safely create file: " + str(error), file=sys.stderr)
    sys.exit(1)
ACFS_NEWPROJ_WRITE_PY
    ); then
        show_error_with_recovery "write" "Could not start safe file creation: $file"
        return 1
    fi
    writer_pid=$!
    while IFS= read -r -d '' created_path <&"$writer_fd"; do
        register_cleanup "$created_path"
        track_created_file "$created_path"
    done
    exec {writer_fd}<&-
    local errno=0
    wait "$writer_pid" || errno=$?
    if [[ $errno -ne 0 ]]; then
        log_error "Failed to write file: $file (errno: $errno)" 2>/dev/null || true
        show_error_with_recovery "write" "Failed to write file: $file"
        return $errno
    fi

    log_file_op "WRITE" "$file" "OK" 2>/dev/null || true
    return 0
}

# ============================================================
# Transaction Management
# ============================================================

# Begin a transaction for project creation
# All files created after this will be tracked for rollback
begin_project_creation() {
    local project_root="${1:-}"
    WIZARD_TRANSACTION_ACTIVE=true
    WIZARD_CLEANUP_ITEMS=()
    WIZARD_CREATED_FILES=()
    WIZARD_PROJECT_ROOT="$project_root"
    log_info "Beginning project creation transaction" 2>/dev/null || true
}

# Track a created file within the current transaction
track_created_file() {
    local path="$1"

    if [[ "$WIZARD_TRANSACTION_ACTIVE" != "true" ]] || [[ -z "$path" ]]; then
        return 0
    fi

    local existing
    for existing in "${WIZARD_CREATED_FILES[@]}"; do
        if [[ "$existing" == "$path" ]]; then
            return 0
        fi
    done

    WIZARD_CREATED_FILES+=("$path")
    register_cleanup "$path"
}

# Commit the transaction (files will not be cleaned up)
commit_project_creation() {
    WIZARD_TRANSACTION_ACTIVE=false

    # Remove all created files from cleanup list
    for file in "${WIZARD_CREATED_FILES[@]}"; do
        unregister_cleanup "$file"
    done

    WIZARD_CLEANUP_ITEMS=()
    WIZARD_CREATED_FILES=()
    WIZARD_PROJECT_ROOT=""

    log_info "Project creation committed successfully" 2>/dev/null || true
}

suspend_project_creation_cleanup() {
    WIZARD_TRANSACTION_ACTIVE=false
    WIZARD_CLEANUP_ITEMS=()
    log_info "Suspended automatic cleanup for failed project creation" 2>/dev/null || true
}

# Rollback the transaction (remove all created files)
rollback_project_creation() {
    log_error "Rolling back project creation..." 2>/dev/null || true

    # Remove files in reverse order (deepest first)
    local i
    for ((i=${#WIZARD_CREATED_FILES[@]}-1; i>=0; i--)); do
        local file="${WIZARD_CREATED_FILES[i]}"
        local safe_file
        safe_file=$(safe_cleanup_target "$file") || {
            log_warn "Skipping unsafe rollback target: $file" 2>/dev/null || true
            continue
        }
        log_debug "Removing: $safe_file" 2>/dev/null || true
        rm -rf "$safe_file" 2>/dev/null || true
    done

    WIZARD_CLEANUP_ITEMS=()
    WIZARD_CREATED_FILES=()
    WIZARD_TRANSACTION_ACTIVE=false
    WIZARD_PROJECT_ROOT=""

    newproj_tty_printf "%b\n" "${NEWPROJ_YELLOW}Project creation rolled back.${NEWPROJ_NC}"
}

# ============================================================
# Graceful Degradation
# ============================================================

# Try an optional feature, skip gracefully if it fails
# Usage: optional_feature "feature_name" command [args...]
# Returns: 0 always (feature is optional)
optional_feature() {
    local feature_name="$1"
    shift

    log_debug "Attempting optional feature: $feature_name" 2>/dev/null || true

    if [[ $# -eq 0 ]]; then
        log_warn "Optional feature skipped: $feature_name" 2>/dev/null || true
        return 0
    fi

    if "$@" 2>/dev/null; then
        log_info "Optional feature succeeded: $feature_name" 2>/dev/null || true
        return 0
    else
        log_warn "Optional feature skipped: $feature_name" 2>/dev/null || true
        return 0  # Don't fail the wizard
    fi
}

# Check if a feature is available
# Usage: if feature_available "gum"; then ... fi
feature_available() {
    local feature="$1"
    command -v "$feature" &>/dev/null
}

# ============================================================
# User-Friendly Error Messages
# ============================================================

# Show an error with recovery hints
# Usage: show_error_with_recovery "error_type" "message"
show_error_with_recovery() {
    local error_type="$1"
    local message="$2"

    newproj_tty_printf "%b\n" ""
    newproj_tty_printf "%b\n" "${NEWPROJ_RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NEWPROJ_NC}"
    newproj_tty_printf "%b\n" "${NEWPROJ_RED}  Error: $message${NEWPROJ_NC}"
    newproj_tty_printf "%b\n" "${NEWPROJ_RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NEWPROJ_NC}"
    newproj_tty_printf "%b\n" ""

    case "$error_type" in
        permission)
            newproj_tty_printf "%s\n" "How to fix:"
            newproj_tty_printf "%s\n" "  1. Check permissions: ls -la <parent_directory>"
            newproj_tty_printf "%s\n" "  2. Fix ownership: sudo chown -R \$(whoami) <directory>"
            ;;
        disk_full)
            newproj_tty_printf "%s\n" "How to fix:"
            newproj_tty_printf "%s\n" "  1. Check disk space: df -h"
            newproj_tty_printf "%s\n" "  2. Free up space and try again"
            ;;
        exists)
            newproj_tty_printf "%s\n" "How to fix:"
            newproj_tty_printf "%s\n" "  1. Choose a different project name"
            newproj_tty_printf "%s\n" "  2. Or move/rename the existing directory first"
            ;;
        no_parent)
            newproj_tty_printf "%s\n" "How to fix:"
            newproj_tty_printf "%s\n" "  1. Create the parent directory first"
            newproj_tty_printf "%s\n" "  2. Or choose a different location"
            ;;
        git_not_installed)
            newproj_tty_printf "%s\n" "How to fix:"
            newproj_tty_printf "%s\n" "  1. Install git: sudo apt install git"
            newproj_tty_printf "%s\n" "  2. Run wizard again"
            ;;
        git_init)
            newproj_tty_printf "%s\n" "How to fix:"
            newproj_tty_printf "%s\n" "  1. Check if git is installed: git --version"
            newproj_tty_printf "%s\n" "  2. Check directory permissions"
            ;;
        write)
            newproj_tty_printf "%s\n" "How to fix:"
            newproj_tty_printf "%s\n" "  1. Check write permissions to the directory"
            newproj_tty_printf "%s\n" "  2. Check available disk space"
            ;;
        *)
            newproj_tty_printf "%s\n" "For more details, check the log file."
            ;;
    esac

    newproj_tty_printf "%b\n" ""
    newproj_tty_printf "%s\n" "Need help? Run: acfs newproj --help"

    # Show log location if available
    if [[ -n "${ACFS_SESSION_LOG:-}" && -f "${ACFS_SESSION_LOG:-}" ]]; then
        newproj_tty_printf "%b\n" ""
        newproj_tty_printf "%s\n" "Debug log: $ACFS_SESSION_LOG"
    fi
    newproj_tty_printf "%b\n" ""
}

# ============================================================
# Validation Helpers
# ============================================================

# Validate project name
# Usage: validate_project_name "name"
# Returns: 0 if valid, 1 if invalid
validate_project_name() {
    local name="$1"
    local error_msg=""

    # Check if empty
    if [[ -z "$name" ]]; then
        error_msg="Project name cannot be empty"
    # Check length
    elif [[ ${#name} -lt 2 ]]; then
        error_msg="Project name must be at least 2 characters"
    elif [[ ${#name} -gt 100 ]]; then
        error_msg="Project name must be less than 100 characters"
    # Reject common test-framework leakage before generic validation.
    elif [[ "$name" =~ ^test_ ]]; then
        error_msg="Project names starting with 'test_' are not allowed"
    elif [[ "$name" =~ %[0-9a-fA-F]{2} ]]; then
        error_msg="Project name contains URL-encoded characters (e.g., %2d, %5f)"
    # Check for valid characters (alphanumeric, dash, underscore)
    elif [[ ! "$name" =~ ^[a-zA-Z][a-zA-Z0-9_-]*$ ]]; then
        error_msg="Project name must start with a letter and contain only letters, numbers, dashes, and underscores"
    # Check for reserved names
    elif [[ "$name" =~ ^(node_modules|\.git|\.beads|__pycache__|\.venv|venv)$ ]]; then
        error_msg="'$name' is a reserved name"
    fi

    if [[ -n "$error_msg" ]]; then
        log_validation "project_name" "$name" "FAIL" "$error_msg" 2>/dev/null || true
        echo "$error_msg"
        return 1
    fi

    log_validation "project_name" "$name" "PASS" 2>/dev/null || true
    return 0
}

# Validate directory path
# Usage: validate_directory "/path/to/dir"
# Returns: 0 if valid, 1 if invalid
validate_directory() {
    local dir="$1"
    local error_msg=""

    # Expand tilde to home directory (safe, no eval)
    # Handles: ~, ~/path, ~user (falls back to literal for ~user)
    local expanded_dir
    if [[ "$dir" == "~" ]]; then
        expanded_dir="$HOME"
    elif [[ ${dir:0:1} == "~" && ${dir:1:1} == "/" ]]; then
        expanded_dir="${HOME}/${dir#~/}"
    else
        # No tilde expansion needed (or ~user form which we don't expand for security)
        expanded_dir="$dir"
    fi

    # Check if path is absolute or can be made absolute
    if [[ "$expanded_dir" != /* ]]; then
        expanded_dir="$(pwd)/$expanded_dir"
    fi

    # Check parent directory exists
    local parent_dir
    parent_dir=$(dirname "$expanded_dir")
    if [[ ! -d "$parent_dir" ]]; then
        error_msg="Parent directory does not exist: $parent_dir"
    # Check parent is writable and searchable for creation.
    elif [[ ! -w "$parent_dir" ]]; then
        error_msg="No write permission to: $parent_dir"
    elif [[ ! -x "$parent_dir" ]]; then
        error_msg="Cannot create entries in parent directory: $parent_dir"
    # Check if target already exists
    elif [[ -e "$expanded_dir" ]]; then
        error_msg="Path already exists: $expanded_dir"
    fi

    if [[ -n "$error_msg" ]]; then
        log_validation "directory" "$dir" "FAIL" "$error_msg" 2>/dev/null || true
        echo "$error_msg"
        return 1
    fi

    log_validation "directory" "$dir" "PASS" 2>/dev/null || true
    echo "$expanded_dir"  # Return expanded path
    return 0
}
