#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154
# ============================================================
# ACFS - Interactive Module Selector TUI Library (bd-l56ty)
# ============================================================
# Provides an interactive terminal selector for ACFS install profiles
# and optional module groups with safe non-interactive fallbacks.

# Prevent multiple sourcing
if [[ -n "${_ACFS_MODULE_SELECTOR_SH_LOADED:-}" ]]; then
    return 0
fi
_ACFS_MODULE_SELECTOR_SH_LOADED=1

ACFS_MODULE_SELECTOR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Ensure dependencies are available
if ! declare -F log_info &>/dev/null; then
    if [[ -f "$ACFS_MODULE_SELECTOR_DIR/logging.sh" ]]; then
        # shellcheck source=logging.sh
        source "$ACFS_MODULE_SELECTOR_DIR/logging.sh"
    fi
fi

if ! declare -F acfs_resolve_selection &>/dev/null; then
    if [[ -f "$ACFS_MODULE_SELECTOR_DIR/install_helpers.sh" ]]; then
        # shellcheck source=install_helpers.sh
        source "$ACFS_MODULE_SELECTOR_DIR/install_helpers.sh"
    fi
fi

acfs_is_interactive_terminal() {
    # Non-interactive if explicitly requested or running in automated test/CI
    if [[ "${YES_MODE:-false}" == "true" ]] || [[ "${CI:-}" == "true" ]]; then
        return 1
    fi

    # Interactive if stdin/stdout are attached to a terminal or one bidirectional
    # /dev/tty descriptor can actually be opened by the caller.
    if [[ -t 0 && -t 1 ]]; then
        return 0
    fi
    # Scope stderr suppression to the open; exec redirections otherwise persist.
    local tty_fd=""
    if { exec {tty_fd}<>/dev/tty; } 2>/dev/null; then
        exec {tty_fd}>&-
        return 0
    fi
    return 1
}

acfs_append_selection_args() {
    local -n selection_argv="$1"
    local value="" module="" tag="" module_tag="" category=""
    if [[ -n "${MODE:-}" && ( "$MODE" != vibe || "${ACFS_INTERACTIVE:-false}" == true \
        || "${ACFS_MODE_EXPLICIT:-false}" == true || -n "${ACFS_STATE_INSTALL_MODE:-}" ) ]]; then
        selection_argv+=(--mode "$MODE")
    fi
    local profile_has_selectors=false
    if [[ -n "${ACFS_SELECTED_PROFILE:-}" ]]; then
        # Full, safe and vibe also select manifest defaults on a scoped install.
        selection_argv+=(--profile "$ACFS_SELECTED_PROFILE")
        if [[ -n "${ACFS_PROFILE_ONLY_MODULES["$ACFS_SELECTED_PROFILE"]:-}" \
            || -n "${ACFS_PROFILE_ONLY_PHASES["$ACFS_SELECTED_PROFILE"]:-}" ]]; then
            profile_has_selectors=true
        fi
    fi
    if [[ "$profile_has_selectors" != true ]]; then
        for value in "${ONLY_MODULES[@]}"; do
            [[ -n "$value" ]] && selection_argv+=(--only "$value")
        done
        for value in "${ONLY_PHASES[@]}"; do
            [[ -n "$value" ]] && selection_argv+=(--only-phase "$value")
        done
    fi

    local -A skipped=()
    for module in "${SKIP_MODULES[@]}"; do
        [[ -n "$module" && -z "${skipped[$module]:-}" ]] || continue
        selection_argv+=(--skip "$module")
        skipped["$module"]=1
    done
    # Tags/categories are internal selectors, not public CLI flags. Expand them
    # into supported --skip arguments so the copied command preserves exclusions.
    local -a module_tags=()
    for module in "${ACFS_MODULES_IN_ORDER[@]}"; do
        [[ -z "${skipped[$module]:-}" ]] || continue
        local exclude=false
        for category in "${SKIP_CATEGORIES[@]}"; do
            if [[ -n "$category" && "${ACFS_MODULE_CATEGORY["$module"]:-}" == "$category" ]]; then
                exclude=true
                break
            fi
        done
        IFS=',' read -ra module_tags <<< "${ACFS_MODULE_TAGS["$module"]:-}"
        for tag in "${SKIP_TAGS[@]}"; do
            [[ -n "$tag" ]] || continue
            for module_tag in "${module_tags[@]}"; do
                if [[ "$module_tag" == "$tag" ]]; then
                    exclude=true
                    break
                fi
            done
            [[ "$exclude" == "true" ]] && break
        done
        if [[ "$exclude" == "true" ]]; then
            selection_argv+=(--skip "$module")
            skipped["$module"]=1
        fi
    done
    if [[ "${NO_DEPS:-false}" == "true" ]]; then
        selection_argv+=(--no-deps)
    fi
}

# main calls this only after the user accepted a plan in the picker. Replace
# the selectors that seeded the menu; retain all other validated argv verbatim.
acfs_build_reviewed_upgrade_args() {
    local -n continuation_argv="$1"
    shift
    continuation_argv=()
    while (( $# )); do
        case "$1" in
            --profile|--mode|--only|--only-phase|--skip) shift 2 || return 1 ;;
            --profile=*|--interactive|--interactive-resume|--skip-cloud|--skip-postgres|--skip-vault|--no-deps) shift ;;
            *) continuation_argv+=("$1"); shift ;;
        esac
    done
    continuation_argv+=(--interactive-resume)
    acfs_append_selection_args continuation_argv
}

acfs_format_reproducible_cli_command() {
    local -a cmd=(bash install.sh)
    acfs_append_selection_args cmd
    # Bash %q preserves argument boundaries and prevents shell metacharacters in
    # values from becoming commands when a user copies the displayed invocation.
    local rendered=""
    printf -v rendered '%q ' "${cmd[@]}"
    printf '%s\n' "${rendered% }"
}

acfs_render_selection_review() {
    local title="ACFS Installation Plan Review"
    local total_count="${#ACFS_MODULES_IN_ORDER[@]}"
    local selected_count="${#ACFS_EFFECTIVE_PLAN[@]}"
    local skipped_count=$((total_count - selected_count))

    echo ""
    echo "================================================================="
    echo " $title"
    echo "================================================================="
    echo " Selected Profile: ${ACFS_SELECTED_PROFILE:-default (vibe)}"
    echo " Mode:             ${MODE:-vibe}"
    echo " Plan Summary:     ${selected_count}/${total_count} modules selected (${skipped_count} skipped)"
    echo "-----------------------------------------------------------------"
    echo " Included Modules by Phase:"
    local current_phase=""
    local mod=""
    for mod in "${ACFS_EFFECTIVE_PLAN[@]}"; do
        local ph="${ACFS_MODULE_PHASE["$mod"]:-?}"
        local desc="${ACFS_MODULE_DESC["$mod"]:-$mod}"
        local reason="${ACFS_PLAN_REASON["$mod"]:-included}"
        local opt="${ACFS_MODULE_OPTIONAL["$mod"]:-1}"
        local lock_marker=""
        if [[ "$opt" == "0" ]]; then
            lock_marker=" [Locked Core]"
        fi

        if [[ "$ph" != "$current_phase" ]]; then
            current_phase="$ph"
            echo "   [Phase $ph]"
        fi
        echo "     • $mod - $desc$lock_marker"
        if [[ "$reason" != "default" && "$reason" != "included" && "$reason" != "explicitly requested" ]]; then
            echo "       └─ reason: $reason"
        fi
    done

    if [[ "$skipped_count" -gt 0 ]]; then
        echo "-----------------------------------------------------------------"
        echo " Skipped / Excluded Modules:"
        for mod in "${ACFS_MODULES_IN_ORDER[@]}"; do
            if [[ -z "${ACFS_EFFECTIVE_RUN["$mod"]:-}" ]]; then
                local exc_reason="${ACFS_PLAN_EXCLUDE_REASON["$mod"]:-not selected}"
                echo "     ✕ $mod ($exc_reason)"
            fi
        done
    fi

    echo "-----------------------------------------------------------------"
    echo " Reproducible CLI Command:"
    echo "   $(acfs_format_reproducible_cli_command)"
    echo "================================================================="
    echo ""
}

# A failed resolver clears its output arrays. Never allow an old readiness flag
# or an empty --only selection (which means defaults) to authorize installation.
acfs_validate_interactive_plan() {
    ACFS_GENERATED_SELECTION_READY=false
    if ! acfs_resolve_selection; then
        return 1
    fi
    if [[ "${#ACFS_EFFECTIVE_PLAN[@]}" -eq 0 ]]; then
        ACFS_GENERATED_SELECTION_READY=false
        log_error "No modules selected. Choose a nonempty plan or abort installation."
        return 1
    fi
}

acfs_render_custom_module_choices() {
    local mod="" state="" i=1
    for mod in "${ACFS_MODULES_IN_ORDER[@]}"; do
        [[ "${ACFS_MODULE_OPTIONAL["$mod"]:-1}" == "1" ]] || continue
        state="[ ]"
        [[ -n "${ACFS_EFFECTIVE_RUN["$mod"]:-}" ]] && state="[x]"
        printf "  %2d) %s %-25s - %s\n" "$i" "$state" "$mod" "${ACFS_MODULE_DESC["$mod"]:-$mod}"
        i=$((i + 1))
    done
}

# Build a candidate without changing the accepted plan. Disabling a dependency
# also disables its selected optional dependents, but never a locked core module.
# Enabling a module explicitly restores any prerequisites excluded by earlier
# toggles. The shared resolver remains the authority for the final plan.
acfs_toggle_custom_module() {
    local target="${1:-}" mod="" dep="" current=""
    local -A exists=() affected=() skip_set=()
    for mod in "${ACFS_MODULES_IN_ORDER[@]}"; do
        exists["$mod"]=1
    done
    if [[ -z "$target" || -z "${exists[$target]:-}" ]]; then
        log_error "Unknown module: $target"
        return 1
    fi
    if [[ "${ACFS_MODULE_OPTIONAL["$target"]:-1}" != "1" ]]; then
        log_error "Cannot disable locked core module: $target"
        return 1
    fi

    local disabling=false changed=true
    local -a deps=() queue=("$target")
    affected["$target"]=1
    if [[ -n "${ACFS_EFFECTIVE_RUN["$target"]:-}" ]]; then
        disabling=true
        if [[ "${NO_DEPS:-false}" != "true" ]]; then
            while [[ "$changed" == "true" ]]; do
                changed=false
                for mod in "${ACFS_MODULES_IN_ORDER[@]}"; do
                    [[ -n "${ACFS_EFFECTIVE_RUN["$mod"]:-}" && -z "${affected[$mod]:-}" ]] || continue
                    IFS=',' read -ra deps <<< "${ACFS_MODULE_DEPS["$mod"]:-}"
                    for dep in "${deps[@]}"; do
                        [[ -n "$dep" && -n "${affected[$dep]:-}" ]] || continue
                        affected["$mod"]=1
                        changed=true
                        break
                    done
                done
            done
        fi
        for mod in "${ACFS_MODULES_IN_ORDER[@]}"; do
            if [[ -n "${affected[$mod]:-}" && "${ACFS_MODULE_OPTIONAL["$mod"]:-1}" != "1" ]]; then
                log_error "Cannot disable $target: it is required by locked core module $mod."
                return 1
            fi
        done
    elif [[ "${NO_DEPS:-false}" != "true" ]]; then
        local index=0
        while [[ "$index" -lt "${#queue[@]}" ]]; do
            current="${queue[$index]}"
            index=$((index + 1))
            IFS=',' read -ra deps <<< "${ACFS_MODULE_DEPS["$current"]:-}"
            for dep in "${deps[@]}"; do
                [[ -n "$dep" && -z "${affected[$dep]:-}" ]] || continue
                affected["$dep"]=1
                queue+=("$dep")
            done
        done
    fi

    local -a candidate_only=() candidate_skip=()
    for mod in "${ONLY_MODULES[@]}"; do
        if [[ "$disabling" != "true" || -z "${affected[$mod]:-}" ]]; then
            candidate_only+=("$mod")
        fi
    done
    [[ "$disabling" == "true" ]] || candidate_only+=("$target")
    for mod in "${SKIP_MODULES[@]}"; do
        [[ -n "$mod" ]] || continue
        if [[ "$disabling" == "true" || -z "${affected[$mod]:-}" ]]; then
            skip_set["$mod"]=1
        fi
    done
    if [[ "$disabling" == "true" ]]; then
        for mod in "${!affected[@]}"; do
            skip_set["$mod"]=1
        done
    fi
    for mod in "${ACFS_MODULES_IN_ORDER[@]}"; do
        [[ -z "${skip_set[$mod]:-}" ]] || candidate_skip+=("$mod")
    done

    # Removing the sole consumer of a dependency must leave that previously
    # selected module checked. Preserve these roots as phases, bounded by the
    # exact skip set, so they don't become mandatory --only requests.
    local phase=""
    local -a candidate_phases=()
    local -A retained_phases=()
    for phase in "${ONLY_PHASES[@]}"; do
        retained_phases["$phase"]=1
    done
    if [[ "$disabling" == true && "${NO_DEPS:-false}" != true ]]; then
        for mod in "${ACFS_EFFECTIVE_PLAN[@]}"; do
            [[ -n "${affected[$mod]:-}" ]] || continue
            IFS=',' read -ra deps <<< "${ACFS_MODULE_DEPS[$mod]:-}"
            for dep in "${deps[@]}"; do
                if [[ -n "$dep" && -z "${affected[$dep]:-}" && -n "${ACFS_EFFECTIVE_RUN[$dep]:-}" ]]; then
                    retained_phases["${ACFS_MODULE_PHASE[$dep]}"]=1
                fi
            done
        done
    fi
    # Drop exhausted phases and emit each remaining phase in manifest order.
    for mod in "${ACFS_EFFECTIVE_PLAN[@]}"; do
        phase="${ACFS_MODULE_PHASE[$mod]}"
        if [[ -n "${retained_phases[$phase]:-}" && -z "${skip_set[$mod]:-}" ]]; then
            candidate_phases+=("$phase")
            unset 'retained_phases[$phase]'
        fi
    done
    if [[ ${#candidate_only[@]} -eq 0 && ${#candidate_phases[@]} -eq 0 ]]; then
        log_error "Cannot disable the last selected module. Abort instead of installing defaults."
        return 1
    fi

    # Resolver globals and readiness flags from a rejected edit cannot escape
    # this subshell. There is no eval and no installer execution here.
    if ! (
        ONLY_MODULES=("${candidate_only[@]}")
        ONLY_PHASES=("${candidate_phases[@]}")
        SKIP_MODULES=("${candidate_skip[@]}")
        acfs_validate_interactive_plan
    ); then
        log_error "Selection unchanged; the proposed edit could not be resolved."
        return 1
    fi
    ONLY_MODULES=("${candidate_only[@]}")
    ONLY_PHASES=("${candidate_phases[@]}")
    SKIP_MODULES=("${candidate_skip[@]}")
    acfs_validate_interactive_plan || return 1
    for mod in "${ACFS_MODULES_IN_ORDER[@]}"; do
        [[ -n "${affected[$mod]:-}" ]] || continue
        if [[ "$disabling" == "true" ]]; then
            printf 'Disabled: %s\n' "$mod"
        elif [[ "$mod" == "$target" ]]; then
            printf 'Enabled: %s\n' "$mod"
        else
            printf 'Required by %s: %s\n' "$target" "$mod"
        fi
    done
}

acfs_interactive_custom_module_toggles() {
    echo ""
    echo "--- Custom Module Selection ---"
    echo "Core required modules are locked and cannot be disabled."
    echo "Disabling a prerequisite also disables its optional dependents."
    echo "Enabling a module restores its required dependencies."
    echo ""

    local optional_modules=()
    local mod=""
    for mod in "${ACFS_MODULES_IN_ORDER[@]}"; do
        local opt="${ACFS_MODULE_OPTIONAL["$mod"]:-1}"
        if [[ "$opt" == "1" ]]; then
            optional_modules+=("$mod")
        fi
    done

    acfs_render_custom_module_choices
    echo ""
    echo "Type the number or ID to toggle skip status, or 'done' to finish:"

    local input=""
    while true; do
        if ! read -r -p "Toggle [number/ID/done]: " input; then
            echo "Input closed; cancelling module customization." >&2
            return 1
        fi

        [[ -z "$input" || "$input" == "done" || "$input" == "d" ]] && break

        local target=""
        # Bound arithmetic and force decimal: 08 is a valid menu selection, not
        # an octal expression, and untrusted input must never become a subscript.
        local number=0
        if [[ "$input" =~ ^[0-9]{1,6}$ ]]; then
            number=$((10#$input))
            if [[ "$number" -ge 1 && "$number" -le "${#optional_modules[@]}" ]]; then
                target="${optional_modules[$((number - 1))]}"
            fi
        else
            for mod in "${optional_modules[@]}"; do
                if [[ "$mod" == "$input" ]]; then
                    target="$mod"
                    break
                fi
            done
        fi

        if [[ -z "$target" ]]; then
            echo "Unknown optional module: $input" >&2
            continue
        fi

        if acfs_toggle_custom_module "$target"; then
            acfs_render_custom_module_choices
        fi
    done
}

acfs_prepare_custom_selection() {
    # A first visit to Custom edits the current installation. Choosing a named
    # profile or supplying explicit selector roots intentionally replaces it.
    local saved_seed=false
    if [[ "${ACFS_STATE_SELECTION_MODE:-legacy}" == scoped && -z "${ACFS_SELECTED_PROFILE:-}"
        && ${#ONLY_MODULES[@]} -eq 0 && ${#ONLY_PHASES[@]} -eq 0 ]]; then
        saved_seed=true
        local ACFS_SAVED_SELECTION_ACTIVE=true
        local -a ACFS_SAVED_SELECTION_MODULES=("${ACFS_STATE_SELECTED_MODULES[@]}")
        local -a ACFS_SAVED_REQUESTED_MODULES=("${ACFS_STATE_REQUESTED_MODULES[@]}")
    fi
    acfs_validate_interactive_plan || return 1
    # Preserve native module and phase roots. Turning the resolved closure
    # into --only flags makes optional phase members mandatory, and can reject
    # an otherwise valid default install on a different distro family.
    local mod="" phase=""
    local -A seen_phases=()
    if [[ ${#ONLY_MODULES[@]} -eq 0 && ${#ONLY_PHASES[@]} -eq 0 ]]; then
        # Materialize implicit roots as phases with the exact exclusions below
        # so adding the first explicit module doesn't discard the prior scope.
        for mod in "${ACFS_EFFECTIVE_PLAN[@]}"; do
            case "${ACFS_PLAN_REASON[$mod]}" in
                'explicitly requested') ONLY_MODULES+=("$mod"); continue ;;
                default|'saved installation') ;;
                *) continue ;;
            esac
            phase="${ACFS_MODULE_PHASE[$mod]}"
            if [[ -z "${seen_phases[$phase]:-}" ]]; then
                ONLY_PHASES+=("$phase")
                seen_phases["$phase"]=1
            fi
        done
    fi
    if [[ "$saved_seed" == true && "${ACFS_PLAN_OMITS_SAVED_DEPENDENCIES:-false}" == true ]]; then
        NO_DEPS=true
    fi
    SKIP_MODULES=()
    for mod in "${ACFS_MODULES_IN_ORDER[@]}"; do
        [[ -n "${ACFS_EFFECTIVE_RUN["$mod"]:-}" ]] || SKIP_MODULES+=("$mod")
    done
    # Capture the effect of broad filters in the exact module lists. Leaving a
    # hidden skip-tag/category active would make later toggles impossible.
    SKIP_TAGS=()
    SKIP_CATEGORIES=()
    ACFS_SELECTED_PROFILE=""
    ACFS_CLI_PROFILE=""
    ACFS_EXPLICIT_TARGETED_SELECTION=true
    export ACFS_SELECTED_PROFILE
}

acfs_interactive_module_selector() {
    if ! acfs_is_interactive_terminal; then
        if [[ "${ACFS_INTERACTIVE:-false}" == "true" ]]; then
            log_error "Interactive module selection requested (--interactive), but no interactive TTY is attached."
            log_error "Run with --yes to accept defaults or provide explicit flags (--profile, --only, --skip)."
            return 1
        fi
        # Default non-interactive path: resolve selection with current settings and return
        acfs_resolve_selection
        return $?
    fi

    if [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" != "true" ]]; then
        if ! source_manifest_index 2>/dev/null; then
            log_error "Manifest index not loaded. Cannot open module selector."
            return 1
        fi
    fi

    local tty_fd=""
    if ! { exec {tty_fd}<>/dev/tty; } 2>/dev/null; then
        log_error "Interactive module selection requested, but /dev/tty could not be opened."
        return 1
    fi
    local selector_status=0
    _acfs_interactive_module_selector_on_tty <&"$tty_fd" >&"$tty_fd" || selector_status=$?
    exec {tty_fd}>&-
    return "$selector_status"
}

_acfs_interactive_module_selector_on_tty() {
    local selector_entry_mode="${MODE:-vibe}"
    local selector_entry_no_deps="${NO_DEPS:-false}"
    case "$selector_entry_mode" in
        vibe|safe) ;;
        *)
            log_error "Invalid installation mode: $selector_entry_mode"
            return 1
            ;;
    esac

    while true; do
        echo ""
        echo "╔═══════════════════════════════════════════════════════════════╗"
        echo "║            ACFS - Interactive Module Selector                 ║"
        echo "╚═══════════════════════════════════════════════════════════════╝"
        echo ""
        echo " Select an installation profile:"
        echo "   1) vibe         - Full Agentic Flywheel stack (Recommended)"
        echo "   2) safe         - Strict security verification mode"
        echo "   3) minimal      - Lightweight core agentic essentials"
        echo "   4) agents-only  - Only coding agents (Claude Code, Codex, AGY, OpenCode)"
        echo "   5) cloud-only   - Only cloud & deployment CLIs (Wrangler, Supabase, Vercel)"
        echo "   6) stack-only   - Agent Flywheel coordination tools only (NTM, Mail, UBS, Beads, CASS)"
        echo "   7) custom       - Custom per-module selection / advanced toggles"
        echo "   q) Quit / Abort installation"
        echo ""

        local profile_choice=""
        if ! read -r -p " Choose profile [1-7, q]: " profile_choice; then
            echo "Input closed; cancelling installation." >&2
            return 1
        fi

        case "$profile_choice" in
            1|vibe|"")
                ACFS_EXPLICIT_TARGETED_SELECTION=false
                acfs_apply_profile "vibe" || continue
                ;;
            2|safe)
                ACFS_EXPLICIT_TARGETED_SELECTION=false
                acfs_apply_profile "safe" || continue
                ;;
            3|minimal)
                ACFS_EXPLICIT_TARGETED_SELECTION=false
                acfs_apply_profile "minimal" || continue
                ;;
            4|agents-only|agents)
                ACFS_EXPLICIT_TARGETED_SELECTION=false
                acfs_apply_profile "agents-only" || continue
                ;;
            5|cloud-only|cloud)
                ACFS_EXPLICIT_TARGETED_SELECTION=false
                acfs_apply_profile "cloud-only" || continue
                ;;
            6|stack-only|stack)
                ACFS_EXPLICIT_TARGETED_SELECTION=false
                acfs_apply_profile "stack-only" || continue
                ;;
            7|custom)
                acfs_prepare_custom_selection || continue
                if ! acfs_interactive_custom_module_toggles; then
                    return 1
                fi
                ;;
            q|Q|quit|exit)
                echo "Installation cancelled by user." >&2
                return 1
                ;;
            *)
                echo "Invalid selection: $profile_choice" >&2
                continue
                ;;
        esac

        if ! acfs_validate_interactive_plan; then
            echo "Failed to resolve selection. Please adjust your choices." >&2
            continue
        fi

        acfs_render_selection_review

        local confirm_choice=""
        while true; do
            echo " What would you like to do?"
            echo "   1) Proceed with installation"
            echo "   2) Choose a different profile"
            echo "   3) Customize individual modules"
            echo "   q) Abort"
            echo ""
            if ! read -r -p " Selection [1-3, q]: " confirm_choice; then
                echo "Input closed; cancelling installation." >&2
                return 1
            fi

            case "$confirm_choice" in
                1|""|y|Y|yes)
                    acfs_validate_interactive_plan || return 1
                    echo "Proceeding with installation..."
                    return 0
                    ;;
                2)
                    ONLY_MODULES=()
                    ONLY_PHASES=()
                    SKIP_MODULES=()
                    SKIP_TAGS=()
                    SKIP_CATEGORIES=()
                    ACFS_SELECTED_PROFILE=""
                    ACFS_CLI_PROFILE=""
                    ACFS_EXPLICIT_TARGETED_SELECTION=false
                    # Abandon the reviewed profile's mode, preserving the
                    # saved or CLI mode that was active before this menu.
                    MODE="$selector_entry_mode"
                    NO_DEPS="$selector_entry_no_deps"
                    break
                    ;;
                3)
                    acfs_prepare_custom_selection || return 1
                    if ! acfs_interactive_custom_module_toggles; then
                        return 1
                    fi
                    acfs_validate_interactive_plan || return 1
                    acfs_render_selection_review
                    continue
                    ;;
                q|Q|quit|abort)
                    echo "Installation cancelled by user." >&2
                    return 1
                    ;;
                *)
                    echo "Invalid selection: $confirm_choice" >&2
                    ;;
            esac
        done
    done
}
