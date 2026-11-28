#!/usr/bin/env bash
# Dependency-aware custom selection against the real resolver and fixture metadata.
# No installers, network access, or host configuration changes are performed.
# shellcheck disable=SC2034
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/logging.sh
source "$REPO_ROOT/scripts/lib/logging.sh"
# shellcheck source=scripts/lib/install_helpers.sh
source "$REPO_ROOT/scripts/lib/install_helpers.sh"
# shellcheck source=scripts/lib/module_selector.sh
source "$REPO_ROOT/scripts/lib/module_selector.sh"

fixture() {
    ACFS_MANIFEST_INDEX_LOADED=true
    ACFS_GENERATED_SELECTION_READY=false
    ACFS_SELECTED_PROFILE=""
    ACFS_CLI_PROFILE=""
    ACFS_EXPLICIT_TARGETED_SELECTION=false
    ACFS_INTERACTIVE=false
    YES_MODE=false
    NO_DEPS=false
    MODE=vibe
    ONLY_MODULES=()
    ONLY_PHASES=()
    SKIP_MODULES=()
    SKIP_TAGS=()
    SKIP_CATEGORIES=()
    declare -ga ACFS_MODULES_IN_ORDER=(
        base.core tools.one tools.two tools.three tools.four tools.five tools.six
        lang.runtime agents.alpha cloud.deploy stack.workflow acfs.locked
    )
    declare -gA ACFS_MODULE_DEPS=(
        [lang.runtime]=base.core [agents.alpha]=lang.runtime
        [stack.workflow]=agents.alpha [cloud.deploy]=base.core
        [acfs.locked]=stack.workflow
    )
    declare -gA ACFS_MODULE_PHASE=() ACFS_MODULE_DESC=() ACFS_MODULE_OPTIONAL=()
    declare -gA ACFS_MODULE_DEFAULT=() ACFS_MODULE_TAGS=() ACFS_MODULE_CATEGORY=()
    local mod=""
    for mod in "${ACFS_MODULES_IN_ORDER[@]}"; do
        ACFS_MODULE_PHASE["$mod"]=5
        ACFS_MODULE_DESC["$mod"]="Fixture $mod"
        ACFS_MODULE_OPTIONAL["$mod"]=1
        ACFS_MODULE_DEFAULT["$mod"]=0
        ACFS_MODULE_TAGS["$mod"]=extra
        ACFS_MODULE_CATEGORY["$mod"]=tools
    done
    ACFS_MODULE_PHASE[base.core]=1
    ACFS_MODULE_PHASE[lang.runtime]=6
    ACFS_MODULE_PHASE[agents.alpha]=7
    ACFS_MODULE_PHASE[cloud.deploy]=8
    ACFS_MODULE_PHASE[stack.workflow]=9
    ACFS_MODULE_PHASE[acfs.locked]=10
    ACFS_MODULE_OPTIONAL[base.core]=0
    ACFS_MODULE_OPTIONAL[acfs.locked]=0
    for mod in base.core lang.runtime agents.alpha stack.workflow; do
        ACFS_MODULE_DEFAULT["$mod"]=1
        ACFS_MODULE_TAGS["$mod"]=essential
    done
    ACFS_MODULE_CATEGORY[cloud.deploy]=cloud
    declare -ga ACFS_PROFILES_IN_ORDER=(vibe safe minimal agents-only cloud-only stack-only)
    declare -gA ACFS_PROFILE_MODE=([vibe]=vibe [safe]=safe)
    declare -gA ACFS_PROFILE_ONLY_MODULES=(
        [minimal]=agents.alpha,stack.workflow [cloud-only]=cloud.deploy
    )
    declare -gA ACFS_PROFILE_ONLY_PHASES=([agents-only]=7 [stack-only]=9)
    acfs_resolve_selection
}

snapshot() {
    declare -p ONLY_MODULES ONLY_PHASES SKIP_MODULES SKIP_TAGS SKIP_CATEGORIES \
        ACFS_EFFECTIVE_PLAN ACFS_EFFECTIVE_RUN ACFS_PLAN_REASON \
        ACFS_PLAN_EXCLUDE_REASON ACFS_GENERATED_SELECTION_READY
}

expect_plan() {
    local actual="${ACFS_EFFECTIVE_PLAN[*]}"
    [[ "$actual" == "$1" ]] || {
        printf 'Expected plan: %s\nActual plan:   %s\n' "$1" "$actual" >&2
        return 1
    }
}

test_customize_preserves_selected_profile_roots() {
    fixture || return 1
    # Enter the real picker, review agents-only, customize without edits and
    # accept. A phase member can be optional even when a dependency is core.
    _acfs_interactive_module_selector_on_tty <<< $'4\n3\ndone\n1' >/dev/null || return 1
    expect_plan 'base.core lang.runtime agents.alpha' || return 1
    [[ "${#ONLY_MODULES[@]}" -eq 0 && "${ONLY_PHASES[*]}" == 7
        && "${ACFS_PLAN_REASON[agents.alpha]}" == 'phase 7'
        && "${ACFS_PLAN_REASON[lang.runtime]}" == 'dependency of agents.alpha' ]] || return 1
    # A deliberate addition should be the sole new explicit root.
    acfs_toggle_custom_module cloud.deploy >/dev/null || return 1
    expect_plan 'base.core lang.runtime agents.alpha cloud.deploy' || return 1
    [[ "${ONLY_MODULES[*]}" == cloud.deploy && "${ONLY_PHASES[*]}" == 7
        && "${ACFS_PLAN_REASON[cloud.deploy]}" == 'explicitly requested' ]] || return 1

    fixture || return 1
    _acfs_interactive_module_selector_on_tty <<< $'5\n3\ndone\n1' >/dev/null || return 1
    expect_plan 'base.core cloud.deploy' || return 1
    [[ "${ONLY_MODULES[*]}" == cloud.deploy && "${#ONLY_PHASES[@]}" -eq 0
        && "${ACFS_PLAN_REASON[base.core]}" == 'dependency of cloud.deploy' ]] || return 1
    acfs_toggle_custom_module cloud.deploy >/dev/null || return 1
    expect_plan base.core || return 1
    [[ "${#ONLY_MODULES[@]}" -eq 0 && "${ONLY_PHASES[*]}" == 1 ]]
}

test_custom_defaults_accept_family_specific_members() {
    fixture || return 1
    ACFS_DISTRO_FAMILY=arch
    declare -gA ACFS_MODULE_FAMILIES=([agents.alpha]=ubuntu)
    # Cross-family defaults are valid and skipped at execution. An --only
    # request for the same module must continue to fail in the resolver.
    _acfs_interactive_module_selector_on_tty <<< $'7\ndone\n1' >/dev/null || return 1
    expect_plan 'base.core lang.runtime agents.alpha stack.workflow' || return 1
    [[ "${#ONLY_MODULES[@]}" -eq 0 ]] || return 1
    ONLY_MODULES=(agents.alpha)
    ! acfs_resolve_selection >/dev/null 2>&1
}

test_custom_resumes_checkpoint_and_preserves_requested_roots() {
    fixture || return 1
    ACFS_STATE_SELECTION_MODE=scoped
    ACFS_STATE_SELECTED_MODULES=(base.core cloud.deploy tools.one)
    ACFS_STATE_REQUESTED_MODULES=(cloud.deploy)
    _acfs_interactive_module_selector_on_tty <<< $'7\ndone\n1' >/dev/null || return 1
    expect_plan 'base.core tools.one cloud.deploy' || return 1
    [[ "${ONLY_MODULES[*]}" == cloud.deploy && "${ONLY_PHASES[*]}" == '1 5'
        && "${NO_DEPS}" == false && "${ACFS_SAVED_SELECTION_ACTIVE}" == false ]] || return 1
    acfs_toggle_custom_module agents.alpha >/dev/null || return 1
    expect_plan 'base.core tools.one lang.runtime agents.alpha cloud.deploy' || return 1

    fixture || return 1
    ONLY_MODULES=(tools.two)
    _acfs_interactive_module_selector_on_tty <<< $'7\ndone\n1' >/dev/null || return 1
    expect_plan tools.two || return 1
    fixture || return 1
    _acfs_interactive_module_selector_on_tty <<< $'1\n3\ndone\n1' >/dev/null || return 1
    expect_plan 'base.core lang.runtime agents.alpha stack.workflow'
}

test_custom_replays_checkpoint_with_omitted_dependencies() {
    fixture || return 1
    ACFS_STATE_SELECTION_MODE=scoped
    ACFS_STATE_SELECTED_MODULES=(cloud.deploy)
    ACFS_STATE_REQUESTED_MODULES=(cloud.deploy)
    _acfs_interactive_module_selector_on_tty <<< $'7\ndone\n1' >/dev/null 2>&1 || return 1
    expect_plan cloud.deploy || return 1
    [[ "$NO_DEPS" == true && "$(acfs_format_reproducible_cli_command)" == *--no-deps* ]] || return 1

    fixture || return 1
    _acfs_interactive_module_selector_on_tty <<< $'7\ndone\n2\n5\n1' >/dev/null 2>&1 || return 1
    [[ "$NO_DEPS" == false ]] || return 1
    expect_plan 'base.core cloud.deploy'
}

test_disable_prerequisite_cascades() {
    fixture || return 1
    acfs_prepare_custom_selection || return 1
    acfs_interactive_custom_module_toggles <<< $'lang.runtime\ndone' >/dev/null || return 1
    acfs_resolve_selection || return 1
    expect_plan base.core
}

test_enable_restores_transitive_prerequisites() {
    fixture || return 1
    acfs_prepare_custom_selection || return 1
    acfs_toggle_custom_module lang.runtime >/dev/null || return 1
    acfs_toggle_custom_module stack.workflow >/dev/null || return 1
    expect_plan 'base.core lang.runtime agents.alpha stack.workflow' || return 1
    [[ "${ACFS_PLAN_REASON[lang.runtime]}" == 'dependency of agents.alpha' ]]
}

test_repeated_edits_use_resolved_state() {
    fixture || return 1
    acfs_prepare_custom_selection || return 1
    acfs_interactive_custom_module_toggles <<< $'lang.runtime\nstack.workflow\nlang.runtime\ndone' >/dev/null || return 1
    expect_plan base.core
}

test_locked_dependents_prevent_cascade() {
    fixture || return 1
    ONLY_MODULES=(acfs.locked)
    acfs_prepare_custom_selection || return 1
    local before
    before="$(snapshot)"
    if acfs_toggle_custom_module lang.runtime >/dev/null 2>&1; then return 1; fi
    [[ "$(snapshot)" == "$before" ]]
}

test_locked_core_cannot_be_toggled() {
    fixture || return 1
    acfs_prepare_custom_selection || return 1
    local before
    before="$(snapshot)"
    if acfs_toggle_custom_module base.core >/dev/null 2>&1; then return 1; fi
    [[ "$(snapshot)" == "$before" ]]
}

test_rejected_candidate_preserves_plan() {
    fixture || return 1
    acfs_prepare_custom_selection || return 1
    ACFS_MODULE_DEPS[cloud.deploy]=missing.module
    local before
    before="$(snapshot)"
    if acfs_toggle_custom_module cloud.deploy >/dev/null 2>&1; then return 1; fi
    [[ "$(snapshot)" == "$before" ]]
}

test_invalid_target_preserves_plan() {
    fixture || return 1
    acfs_prepare_custom_selection || return 1
    local before
    before="$(snapshot)"
    if acfs_toggle_custom_module 'not.a.module' >/dev/null 2>&1; then return 1; fi
    if acfs_toggle_custom_module '' >/dev/null 2>&1; then return 1; fi
    [[ "$(snapshot)" == "$before" ]]
}

test_last_module_never_expands_to_defaults() {
    fixture || return 1
    NO_DEPS=true
    ONLY_MODULES=(tools.one)
    acfs_prepare_custom_selection 2>/dev/null || return 1
    local before
    before="$(snapshot)"
    if acfs_toggle_custom_module tools.one >/dev/null 2>&1; then return 1; fi
    [[ "$(snapshot)" == "$before" ]] || return 1
    expect_plan tools.one
}

test_broad_filters_are_materialized() {
    fixture || return 1
    ACFS_MODULE_DEFAULT[cloud.deploy]=1
    SKIP_TAGS=(extra)
    SKIP_CATEGORIES=(cloud)
    acfs_prepare_custom_selection || return 1
    [[ "${#SKIP_TAGS[@]}" -eq 0 && "${#SKIP_CATEGORIES[@]}" -eq 0 ]] || return 1
    expect_plan 'base.core lang.runtime agents.alpha stack.workflow' || return 1
    acfs_toggle_custom_module cloud.deploy >/dev/null || return 1
    expect_plan 'base.core lang.runtime agents.alpha cloud.deploy stack.workflow'
}

test_disabled_by_default_module_can_be_enabled() {
    fixture || return 1
    acfs_prepare_custom_selection || return 1
    acfs_toggle_custom_module tools.one >/dev/null || return 1
    expect_plan 'base.core tools.one lang.runtime agents.alpha stack.workflow'
}

test_decimal_menu_input() {
    fixture || return 1
    acfs_prepare_custom_selection || return 1
    acfs_interactive_custom_module_toggles <<< $'08\ndone' >/dev/null || return 1
    expect_plan 'base.core lang.runtime'
}

test_oversized_menu_input_is_inert() {
    fixture || return 1
    acfs_prepare_custom_selection || return 1
    local before
    before="$(snapshot)"
    acfs_interactive_custom_module_toggles <<< $'999999999999999999999999999999\n0\ndone' >/dev/null 2>&1 || return 1
    [[ "$(snapshot)" == "$before" ]]
}

test_eof_cancels_instead_of_proceeding() {
    fixture || return 1
    if _acfs_interactive_module_selector_on_tty <<< $'1\n3\nlang.runtime' >/dev/null 2>&1; then
        return 1
    fi
}

test_failed_profile_does_not_authorize_previous_plan() {
    fixture || return 1
    ACFS_PROFILES_IN_ORDER=(vibe safe)
    # A missing minimal profile must return to profile selection, not interpret
    # the following 1 as authorization to install the old default plan.
    if _acfs_interactive_module_selector_on_tty <<< $'3\n1' >/dev/null 2>&1; then
        return 1
    fi
}

test_profile_reselection_clears_all_filters() {
    fixture || return 1
    SKIP_TAGS=(extra)
    SKIP_CATEGORIES=(cloud)
    _acfs_interactive_module_selector_on_tty <<< $'2\n2\n5\n1' >/dev/null || return 1
    [[ "$MODE" == vibe && "$ACFS_SELECTED_PROFILE" == cloud-only ]] || return 1
    [[ "${#SKIP_TAGS[@]}" -eq 0 && "${#SKIP_CATEGORIES[@]}" -eq 0 ]] || return 1
    expect_plan 'base.core cloud.deploy'
}

test_profile_reselection_restores_incoming_safe_mode() {
    local profile="" expected_profile="" input="" replay=""
    for profile in minimal agents-only custom; do
        fixture || return 1
        MODE=safe
        case "$profile" in
            minimal)
                expected_profile=minimal
                input=$'1\n2\n3\n1'
                ;;
            agents-only)
                expected_profile=agents-only
                input=$'1\n2\n4\n1'
                ;;
            custom)
                expected_profile=""
                input=$'1\n2\n7\ndone\n1'
                ;;
        esac
        # Choose vibe, abandon its review, then choose a profile without a
        # mode. The original safe policy must survive every restart path.
        _acfs_interactive_module_selector_on_tty <<< "$input" >/dev/null || return 1
        [[ "$MODE" == safe && "$ACFS_SELECTED_PROFILE" == "$expected_profile" ]] || return 1
        replay="$(acfs_format_reproducible_cli_command)" || return 1
        [[ "$replay" == *"--mode safe"* ]] || return 1
    done
}

test_profile_reselection_allows_later_explicit_mode_choice() {
    fixture || return 1
    MODE=safe
    _acfs_interactive_module_selector_on_tty <<< $'3\n2\n1\n1' >/dev/null || return 1
    [[ "$MODE" == vibe && "$ACFS_SELECTED_PROFILE" == vibe ]] || return 1

    fixture || return 1
    MODE=vibe
    _acfs_interactive_module_selector_on_tty <<< $'3\n2\n2\n1' >/dev/null || return 1
    [[ "$MODE" == safe && "$ACFS_SELECTED_PROFILE" == safe ]]
}

test_reviewed_upgrade_replays_picker_intent() {
    # Replay the produced argv through install.sh's real argument parser. A
    # profile and an edited custom selection must reconstruct the reviewed
    # plan, including which modules were requested versus pulled in as deps.
    eval "$(sed -n '/^parse_args()/,/^}$/p; /^append_comma_or_space_separated()/,/^}$/p' "$REPO_ROOT/install.sh")"
    local choice="" input="" before="" cache='dist cache; $literal'
    local -a args=() original=()
    for choice in profile custom; do
        fixture || return 1
        ACFS_INTERACTIVE=true
        MODE=safe
        original=(--interactive --profile=vibe --mode safe --skip-cloud
            --strict --verified-installer-cache "$cache" --resume --webhook=--skip-cloud)
        case "$choice" in
            profile) input=$'1\n2\n5\n1' ;;
            custom)
                NO_DEPS=true
                original+=(--no-deps)
                input=$'7\ntools.one\nlang.runtime\ndone\n1'
                ;;
        esac
        _acfs_interactive_module_selector_on_tty <<< "$input" >/dev/null || return 1
        before="$(declare -p ACFS_EFFECTIVE_PLAN ACFS_PLAN_REASON)"
        acfs_build_reviewed_upgrade_args args "${original[@]}" || return 1
        [[ "${args[0]}" == --strict && "${args[1]}" == --verified-installer-cache
            && "${args[2]}" == "$cache" && "${args[3]}" == --resume
            && "${args[4]}" == --webhook=--skip-cloud && "${args[5]}" == --interactive-resume ]] || return 1

        fixture || return 1
        ACFS_INTERACTIVE_RESUME_ONLY=false
        ACFS_FORCE_RESUME=false
        SKIP_CLOUD=false
        parse_args "${args[@]}" || return 1
        [[ "$YES_MODE" == false && "$ACFS_INTERACTIVE" == true
            && "$ACFS_INTERACTIVE_RESUME_ONLY" == true && "$MODE" == safe
            && "$ACFS_FORCE_RESUME" == true && "$SKIP_CLOUD" == false
            && "$ACFS_VERIFIED_INSTALLER_CACHE" == "$cache" && "$ACFS_WEBHOOK_URL" == --skip-cloud ]] || return 1
        case "$choice" in
            profile)
                [[ "$ACFS_CLI_PROFILE" == cloud-only && "$NO_DEPS" == false ]] || return 1
                acfs_apply_profile "$ACFS_CLI_PROFILE" || return 1
                ;;
            custom)
                [[ -z "$ACFS_CLI_PROFILE" && "${#ONLY_MODULES[@]}" -gt 0 && "$NO_DEPS" == true ]] || return 1
                ;;
        esac
        acfs_resolve_selection || return 1
        [[ "$(declare -p ACFS_EFFECTIVE_PLAN ACFS_PLAN_REASON)" == "$before" ]] || return 1
    done
}

test_interactive_selector_rejects_invalid_entry_mode() {
    fixture || return 1
    MODE=unexpected
    if _acfs_interactive_module_selector_on_tty <<< $'1\n1' >/dev/null 2>&1; then
        return 1
    fi
    [[ "$MODE" == unexpected && -z "$ACFS_SELECTED_PROFILE" ]]
}

test_invalid_plan_clears_readiness() {
    fixture || return 1
    ONLY_MODULES=(missing.module)
    if acfs_validate_interactive_plan >/dev/null 2>&1; then return 1; fi
    [[ "$ACFS_GENERATED_SELECTION_READY" == false ]]
}

test_empty_plan_cannot_be_customized() {
    fixture || return 1
    SKIP_MODULES=("${ACFS_MODULES_IN_ORDER[@]}")
    if acfs_prepare_custom_selection >/dev/null 2>&1; then return 1; fi
    [[ "$ACFS_GENERATED_SELECTION_READY" == false ]]
}

test_no_deps_preserves_explicit_expert_behavior() {
    fixture || return 1
    NO_DEPS=true
    acfs_prepare_custom_selection 2>/dev/null || return 1
    acfs_toggle_custom_module lang.runtime >/dev/null 2>&1 || return 1
    expect_plan 'base.core agents.alpha stack.workflow'
}

passed=0
failed=0
for test in \
    test_customize_preserves_selected_profile_roots \
    test_custom_defaults_accept_family_specific_members \
    test_custom_resumes_checkpoint_and_preserves_requested_roots \
    test_custom_replays_checkpoint_with_omitted_dependencies \
    test_disable_prerequisite_cascades \
    test_enable_restores_transitive_prerequisites \
    test_repeated_edits_use_resolved_state \
    test_locked_dependents_prevent_cascade \
    test_locked_core_cannot_be_toggled \
    test_rejected_candidate_preserves_plan \
    test_invalid_target_preserves_plan \
    test_last_module_never_expands_to_defaults \
    test_broad_filters_are_materialized \
    test_disabled_by_default_module_can_be_enabled \
    test_decimal_menu_input \
    test_oversized_menu_input_is_inert \
    test_eof_cancels_instead_of_proceeding \
    test_failed_profile_does_not_authorize_previous_plan \
    test_profile_reselection_clears_all_filters \
    test_profile_reselection_restores_incoming_safe_mode \
    test_profile_reselection_allows_later_explicit_mode_choice \
    test_reviewed_upgrade_replays_picker_intent \
    test_interactive_selector_rejects_invalid_entry_mode \
    test_invalid_plan_clears_readiness \
    test_empty_plan_cannot_be_customized \
    test_no_deps_preserves_explicit_expert_behavior; do
    if ("$test"); then
        printf 'PASS: %s\n' "$test"
        passed=$((passed + 1))
    else
        printf 'FAIL: %s\n' "$test" >&2
        failed=$((failed + 1))
    fi
done
printf '\nPassed: %s; failed: %s\n' "$passed" "$failed"
[[ "$failed" -eq 0 ]]
