#!/usr/bin/env bash
# ============================================================
# ACFS newproj TUI Wizard - Screen Manager
# Loads all screens and provides routing functionality
# ============================================================

# Prevent multiple sourcing
if [[ -n "${_ACFS_NEWPROJ_SCREENS_SH_LOADED:-}" ]]; then
    return 0
fi
_ACFS_NEWPROJ_SCREENS_SH_LOADED=1

# Get the directory of this script
NEWPROJ_LIB_DIR="${NEWPROJ_LIB_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
NEWPROJ_SCREENS_DIR="$NEWPROJ_LIB_DIR/newproj_screens"

# ============================================================
# Dependencies
# ============================================================

# Source core modules
# shellcheck source=newproj_logging.sh
source "$NEWPROJ_LIB_DIR/newproj_logging.sh"
# shellcheck source=newproj_errors.sh
source "$NEWPROJ_LIB_DIR/newproj_errors.sh"
# shellcheck source=newproj_tui.sh
source "$NEWPROJ_LIB_DIR/newproj_tui.sh"
# shellcheck source=newproj_detect.sh
source "$NEWPROJ_LIB_DIR/newproj_detect.sh"
# shellcheck source=newproj_agents.sh
source "$NEWPROJ_LIB_DIR/newproj_agents.sh"

# ============================================================
# Shared Helpers
# ============================================================

newproj_claude_settings_path() {
    local project_dir="$1"
    printf '%s/.claude/settings.local.json\n' "$project_dir"
}

newproj_has_existing_claude_settings() {
    local project_dir="$1"
    local settings_local_json=""

    settings_local_json=$(newproj_claude_settings_path "$project_dir")
    [[ -f "$settings_local_json" ]] || [[ -f "$project_dir/.claude/settings.toml" ]]
}

# ============================================================
# Screen Loading
# ============================================================

# Load all screen modules
load_screens() {
    local screens_dir="$NEWPROJ_SCREENS_DIR"

    if [[ ! -d "$screens_dir" ]]; then
        log_error "Screens directory not found: $screens_dir"
        return 1
    fi

    # Source each screen file
    for screen_file in "$screens_dir"/screen_*.sh; do
        if [[ -f "$screen_file" ]]; then
            log_debug "Loading screen: $screen_file"
            # shellcheck disable=SC1090  # dynamic screen loader
            source "$screen_file"
        fi
    done

    log_info "All screens loaded"
    return 0
}

# ============================================================
# Screen Registry
# ============================================================

# Map of screen IDs to their run functions
declare -gA SCREEN_RUNNERS=(
    ["welcome"]="run_welcome_screen"
    ["project_name"]="run_project_name_screen"
    ["directory"]="run_directory_screen"
    ["tech_stack"]="run_tech_stack_screen"
    ["features"]="run_features_screen"
    ["agents_preview"]="run_agents_preview_screen"
    ["confirmation"]="run_confirmation_screen"
    ["progress"]="run_progress_screen"
    ["success"]="run_success_screen"
)

# Get the run function for a screen
get_screen_runner() {
    local screen_id="$1"
    echo "${SCREEN_RUNNERS[$screen_id]:-}"
}

# ============================================================
# Screen Router
# ============================================================

# Run a specific screen
# Returns: 0 to continue, 1 to exit
run_screen() {
    local screen_id="$1"

    local runner
    runner=$(get_screen_runner "$screen_id")

    if [[ -z "$runner" ]]; then
        log_error "Unknown screen: $screen_id"
        return 1
    fi

    if ! declare -f "$runner" &>/dev/null; then
        log_error "Screen runner function not found: $runner"
        return 1
    fi

    # Track current screen for signal handlers (resize/interrupt)
    # shellcheck disable=SC2034  # used by newproj_errors.sh
    WIZARD_CURRENT_SCREEN="$screen_id"
    local redraw="render_${screen_id}_screen"
    if declare -f "$redraw" &>/dev/null; then
        # shellcheck disable=SC2034  # used by newproj_errors.sh
        WIZARD_REDRAW_FUNCTION="$redraw"
    else
        # shellcheck disable=SC2034  # used by newproj_errors.sh
        WIZARD_REDRAW_FUNCTION=""
    fi

    log_debug "Running screen: $screen_id via $runner"

    # Run the screen
    "$runner"
}

# Main wizard loop
# Runs screens until completion or cancellation
run_wizard() {
    log_info "Starting wizard loop"
    local exit_code=1

    # Initialize TUI
    if ! tui_init; then
        log_error "Failed to initialize TUI"
        echo "Error: Unable to initialize terminal UI"
        echo "Make sure you're running in an interactive terminal"
        return 1
    fi

    # Load all screens
    if ! load_screens; then
        log_error "Failed to load screens"
        return 1
    fi

    # Start at welcome screen
    CURRENT_SCREEN="welcome"
    # shellcheck disable=SC2034  # used by newproj_tui.sh
    SCREEN_HISTORY=()

    # Main loop
    while true; do
        log_debug "Current screen: $CURRENT_SCREEN"
        local screen_before_run="$CURRENT_SCREEN"

        if ! run_screen "$CURRENT_SCREEN"; then
            # Screen indicated exit or error
            log_info "Wizard exited from screen: $CURRENT_SCREEN"
            exit_code=1
            break
        fi

        # The progress screen navigates to "success"; let that screen execute once
        # before considering the wizard complete.
        if [[ "$screen_before_run" == "success" ]]; then
            log_info "Wizard completed successfully"
            exit_code=0
            break
        fi

        # Navigation is handled by individual screens via navigate_forward/navigate_back
        # which update CURRENT_SCREEN
    done

    # Cleanup
    tui_cleanup

    return "$exit_code"
}
