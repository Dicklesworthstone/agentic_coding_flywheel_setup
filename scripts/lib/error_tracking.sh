#!/usr/bin/env bash
# ============================================================
# ACFS Error Tracking Library
#
# Provides error context tracking and step execution wrappers
# to capture exactly where failures occur during installation.
#
# Related beads:
#   - agentic_coding_flywheel_setup-qqo: Create error context tracking
#   - agentic_coding_flywheel_setup-fkf: EPIC: Per-Phase Error Reporting
# ============================================================

# Prevent multiple sourcing
if [[ -n "${_ACFS_ERROR_TRACKING_SH_LOADED:-}" ]]; then
    return 0
fi
_ACFS_ERROR_TRACKING_SH_LOADED=1

# ============================================================
# Global Error Context Variables
# ============================================================
# These are updated as installation progresses to provide
# context when errors occur.

# Current phase being executed (e.g., "shell_setup", "cli_tools")
CURRENT_PHASE="${CURRENT_PHASE:-}"

# Human-readable name of current phase (e.g., "Shell Setup")
CURRENT_PHASE_NAME="${CURRENT_PHASE_NAME:-}"

# Current step within the phase (e.g., "Installing ripgrep")
CURRENT_STEP="${CURRENT_STEP:-}"

# Last error message captured
LAST_ERROR="${LAST_ERROR:-}"

# Exit code from last failed command
LAST_ERROR_CODE="${LAST_ERROR_CODE:-0}"

# Output captured from last failed command (truncated)
LAST_ERROR_OUTPUT="${LAST_ERROR_OUTPUT:-}"

# Timestamp when error occurred
LAST_ERROR_TIME="${LAST_ERROR_TIME:-}"

# Maximum length of error output to store (prevents huge logs)
ERROR_OUTPUT_MAX_LENGTH="${ERROR_OUTPUT_MAX_LENGTH:-2000}"
if [[ ! "$ERROR_OUTPUT_MAX_LENGTH" =~ ^[0-9]+$ ]] || [[ "$ERROR_OUTPUT_MAX_LENGTH" -lt 1 ]]; then
    ERROR_OUTPUT_MAX_LENGTH=2000
fi

# Enable/disable verbose error output
ERROR_VERBOSE="${ERROR_VERBOSE:-false}"

error_tracking_system_binary_path() {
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

# ============================================================
# Phase Management
# ============================================================

# Set the current phase context
# Usage: set_phase <phase_id> [phase_name]
# Example: set_phase "cli_tools" "CLI Tools"
set_phase() {
    local phase_id="$1"
    local phase_name="${2:-$phase_id}"

    CURRENT_PHASE="$phase_id"
    CURRENT_PHASE_NAME="$phase_name"
    CURRENT_STEP=""
    LAST_ERROR=""
    LAST_ERROR_CODE=0
    LAST_ERROR_OUTPUT=""

    # Update state file if state functions are available
    if [[ "${_ACFS_RUNNING_PHASE:-}" != "$phase_id" ]] && type -t state_phase_start &>/dev/null; then
        # Best-effort: state tracking requires a valid state file (and usually jq).
        # Never let state tracking abort the installer under `set -e`.
        state_phase_start "$phase_id" || true
    fi
}

# ============================================================
# Step Execution with Error Capture
# ============================================================

# Execute a command with error tracking
# Usage: try_step "description" command [args...]
# Returns: Command exit code
#
# On success: Returns 0, clears error state
# On failure: Returns exit code, sets LAST_ERROR_*, updates state
#
# Example:
#   try_step "Installing ripgrep" sudo apt-get install -y ripgrep
#   try_step "Building project" make -j4
#
try_step() {
    local description="$1"
    shift
    local required="${_ACFS_STEP_REQUIRED:-true}"

    # Update step context
    CURRENT_STEP="$description"

    # Update state file if available. Best-effort: state writes can fail early
    # (no state file yet) or if jq is missing. This also records the current step.
    if type -t state_step_result &>/dev/null; then
        state_step_result "$CURRENT_PHASE" "$description" running "$required" || true
    fi

    # Log step start if logging available
    if type -t log_detail &>/dev/null; then
        log_detail "$description..."
    fi

    # Create temp file for output capture
    local output_file
    output_file=$(mktemp "${TMPDIR:-/tmp}/acfs_step.XXXXXX" 2>/dev/null) || output_file=""

    local exit_code=0
    local had_errexit=false
    [[ $- == *e* ]] && had_errexit=true

    # Execute command with output capture
    # We use process substitution to capture both stdout and stderr
    if [[ -n "$output_file" ]]; then
        if [[ "$ERROR_VERBOSE" == "true" ]]; then
            # Verbose mode: show output in real-time AND capture it.
            # We avoid a subshell (...) to preserve global variable updates (SC2030/SC2031).
            # Using a temporary FIFO or redirection to a background process is more robust.
            local fifo_dir fifo
            fifo_dir=$(mktemp -d "${TMPDIR:-/tmp}/acfs_fifo.XXXXXX" 2>/dev/null) || fifo_dir=""
            if [[ -n "$fifo_dir" ]]; then
                fifo="$fifo_dir/fifo"
                mkfifo "$fifo"
                tee "$output_file" < "$fifo" &
                local tee_pid=$!
                
                set +e
                "$@" > "$fifo" 2>&1
                exit_code=$?
                if [[ "$had_errexit" == "true" ]]; then
                    set -e
                else
                    set +e
                fi
                
                # Wait for tee to drain and exit, then clean up the FIFO.
                # The command's exit already closed the write end of the FIFO,
                # so tee will receive EOF and exit on its own.
                wait "$tee_pid" 2>/dev/null || true
                rm -rf "$fifo_dir"
            else
                # Fallback if mkfifo fails
                set +e
                "$@" 2>&1 | tee "$output_file"
                exit_code="${PIPESTATUS[0]}"
                if [[ "$had_errexit" == "true" ]]; then
                    set -e
                else
                    set +e
                fi
            fi
        else
            # Normal mode: capture silently, show on error
            set +e
            "$@" > "$output_file" 2>&1
            exit_code=$?
            if [[ "$had_errexit" == "true" ]]; then
                set -e
            else
                set +e
            fi
        fi
    else
        # If we cannot safely create a temp file, run without capture rather than
        # falling back to predictable /tmp paths (symlink attack risk under sudo/root).
        if "$@"; then
            exit_code=0
        else
            exit_code=$?
        fi
    fi

    if [[ $exit_code -eq 0 ]]; then
        if type -t state_step_result &>/dev/null; then
            state_step_result "$CURRENT_PHASE" "$description" success "$required" || true
        fi
        # Success - clear error state
        LAST_ERROR=""
        LAST_ERROR_CODE=0
        LAST_ERROR_OUTPUT=""
        if [[ -n "$output_file" ]]; then
            rm -f "$output_file" 2>/dev/null || true
        fi
        return 0
    fi

    # Failure - capture error context
    LAST_ERROR="$description failed with exit code $exit_code"
    LAST_ERROR_CODE=$exit_code
    LAST_ERROR_TIME=$(date -Iseconds)

    # Capture and truncate output without slurping arbitrarily large logs into RAM.
    if [[ -n "$output_file" && -f "$output_file" ]]; then
        local max_len
        max_len="${ERROR_OUTPUT_MAX_LENGTH}"
        if [[ ! "$max_len" =~ ^[0-9]+$ ]] || [[ "$max_len" -lt 1 ]]; then
            max_len=2000
        fi
        local captured
        # The end of the output says why the command failed.
        captured="$(tail -c "$((max_len + 1))" "$output_file" 2>/dev/null || printf '')"

        if [[ ${#captured} -gt $max_len ]]; then
            captured="${captured: -$max_len}"
            LAST_ERROR_OUTPUT="[truncated] ...${captured}"
        else
            LAST_ERROR_OUTPUT="$captured"
        fi
    else
        LAST_ERROR_OUTPUT="(command output unavailable: mktemp failed)"
    fi

    if [[ -n "$output_file" ]]; then
        rm -f "$output_file" 2>/dev/null || true
    fi

    # Update state file with failure info
    if type -t state_step_result &>/dev/null; then
        state_step_result "$CURRENT_PHASE" "$description" failed "$required" "$LAST_ERROR" || true
    elif [[ "$required" == "true" ]] && type -t state_phase_fail &>/dev/null; then
        state_phase_fail "$CURRENT_PHASE" "$description" "$LAST_ERROR" || true
    fi

    # Log error if logging available
    if type -t log_error &>/dev/null; then
        log_error "$description failed (exit $exit_code)"
        # Print captured output to help debug failures
        if [[ -n "$LAST_ERROR_OUTPUT" ]]; then
            echo "  Error output:" >&2
            echo "$LAST_ERROR_OUTPUT" | tail -n 50 | sed 's/^/    /' >&2
        fi
    fi

    return "$exit_code"
}

# Execute a command string with try_step semantics (for pipelines/compound commands)
# Usage: try_step_eval "description" "command string"
try_step_eval() {
    local description="$1"
    local command_str="${2:-}"
    local bash_bin=""

    if [[ -z "$command_str" ]]; then
        LAST_ERROR="try_step_eval: missing command string for: $description"
        LAST_ERROR_CODE=1
        LAST_ERROR_OUTPUT="$LAST_ERROR"
        LAST_ERROR_TIME=$(date -Iseconds)
        if type -t state_step_result &>/dev/null; then
            state_step_result "$CURRENT_PHASE" "$description" failed "${_ACFS_STEP_REQUIRED:-true}" "$LAST_ERROR" || true
        elif [[ "${_ACFS_STEP_REQUIRED:-true}" == "true" ]] && type -t state_phase_fail &>/dev/null; then
            state_phase_fail "$CURRENT_PHASE" "$description" "$LAST_ERROR" || true
        fi
        if type -t log_error &>/dev/null; then
            log_error "$LAST_ERROR"
        fi
        return 1
    fi

    bash_bin="$(error_tracking_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$bash_bin" ]]; then
        if type -t log_error &>/dev/null; then
            log_error "try_step_eval: trusted bash not found for: $description"
        fi
        return 127
    fi

    try_step "$description" "$bash_bin" -e -o pipefail -c "$command_str"
}

# Execute a command that can fail without aborting
# Usage: try_step_optional "description" command [args...]
# Returns: Command exit code (but doesn't update error state on failure)
#
# Use for non-critical steps that shouldn't stop installation
try_step_optional() {
    local description="$1"
    shift
    # Bash's dynamic scope carries optionality through nested installer helpers.
    # A failed optional package's internal try_step must not dirty the phase.
    local _ACFS_STEP_REQUIRED=false
    local saved_error="${LAST_ERROR:-}" saved_code="${LAST_ERROR_CODE:-0}"
    local saved_output="${LAST_ERROR_OUTPUT:-}" saved_time="${LAST_ERROR_TIME:-}"

    CURRENT_STEP="$description"
    if type -t state_step_result &>/dev/null; then
        state_step_result "$CURRENT_PHASE" "$description" running false || true
    fi

    if type -t log_detail &>/dev/null; then
        log_detail "$description (optional)..."
    fi

    local exit_code=0 output_file=""
    output_file=$(mktemp "${TMPDIR:-/tmp}/acfs_step.XXXXXX" 2>/dev/null) || output_file=""
    "$@" >"${output_file:-/dev/null}" 2>&1 || exit_code=$?

    if [[ $exit_code -ne 0 ]]; then
        if type -t state_step_result &>/dev/null; then
            state_step_result "$CURRENT_PHASE" "$description" failed false "Optional step failed with exit code $exit_code" || true
        fi
        if type -t log_warn &>/dev/null; then
            log_warn "$description failed (non-critical)"
            if [[ -s "$output_file" ]]; then
                tail -n 10 "$output_file" | sed 's/^/    /' >&2 || true
            fi
        fi
    elif type -t state_step_result &>/dev/null; then
        state_step_result "$CURRENT_PHASE" "$description" success false || true
    fi
    [[ -z "$output_file" ]] || rm -f "$output_file" 2>/dev/null || true

    LAST_ERROR="$saved_error"
    LAST_ERROR_CODE="$saved_code"
    LAST_ERROR_OUTPUT="$saved_output"
    LAST_ERROR_TIME="$saved_time"

    return "$exit_code"
}

