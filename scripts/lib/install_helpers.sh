#!/usr/bin/env bash
# shellcheck disable=SC1091
# ============================================================
# ACFS Installer - Install Helpers
# Shared helpers for module execution and selection.
# ============================================================

# NOTE: Do not enable strict mode here. This file is sourced by
# installers and generated scripts and must not leak set -euo pipefail.

INSTALL_HELPERS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Ensure logging functions are available (best effort). logging.sh itself skips
# what this shell already has; an inherited ACFS_BLUE says nothing about that.
# shellcheck source=logging.sh
source "$INSTALL_HELPERS_DIR/logging.sh" 2>/dev/null || true

# Source progress bar library (bd-21kh)
if [[ -z "${ACFS_PROGRESS_TOTAL:-}" ]]; then
    # shellcheck source=progress.sh
    source "$INSTALL_HELPERS_DIR/progress.sh" 2>/dev/null || true
fi

# ------------------------------------------------------------
# Selection state (populated by parse_args or manifest selection)
# ------------------------------------------------------------
if [[ "${ONLY_MODULES+x}" != "x" ]]; then
    ONLY_MODULES=()
fi
if [[ "${ONLY_PHASES+x}" != "x" ]]; then
    ONLY_PHASES=()
fi
if [[ "${SKIP_MODULES+x}" != "x" ]]; then
    SKIP_MODULES=()
fi
if [[ "${ACFS_SAVED_SELECTION_MODULES+x}" != "x" ]]; then
    ACFS_SAVED_SELECTION_MODULES=()
fi
if [[ "${ACFS_SAVED_REQUESTED_MODULES+x}" != "x" ]]; then
    ACFS_SAVED_REQUESTED_MODULES=()
fi
: "${ACFS_SAVED_SELECTION_ACTIVE:=false}"
: "${NO_DEPS:=false}"
: "${PRINT_PLAN:=false}"

# ------------------------------------------------------------
# Feature flags: generated vs legacy installers (mjt.5.6)
# ------------------------------------------------------------
# These flags let maintainers roll out the manifest-driven, generated installers
# category-by-category while keeping a fast rollback path.
#
# Precedence:
#   1) ACFS_USE_GENERATED_<CATEGORY> (if set)
#   2) ACFS_USE_GENERATED            (if set)
#   3) Default for migrated categories (see ACFS_GENERATED_MIGRATED_CATEGORIES)
#
# Valid values: 0/1, true/false, yes/no, on/off (case-insensitive)
#
# Categories are the manifest "category" values (e.g., base, shell, cli, lang, tools, agents, db, cloud, stack, acfs).
#
# Note: The orchestrator (install.sh) remains responsible for state/resume framing.

# Default categories array. Set via ACFS_GENERATED_DEFAULT_CATEGORIES in code,
# or override at runtime with ACFS_GENERATED_MIGRATED_CATEGORIES env var (comma-separated).
ACFS_GENERATED_DEFAULT_CATEGORIES=() # Empty until categories are explicitly migrated.

# Human-meaningful failure category (network, checksum, missing dependency,
# installer execution, environment setup) set by a generated acfs_generated_install_stack_X
# function on its own failure paths, and read (then cleared) immediately
# after by acfs_run_generated_category_phase below. Never a raw curl exit
# code or HTTP status -- see ACFS_MODULE_FAILURES' render site for why.
ACFS_LAST_MODULE_FAILURE_REASON=""

_acfs_upper() {
    local s="${1:-}"
    # Bash 4+: ${var^^}
    echo "${s^^}"
}

_acfs_normalize_bool() {
    local raw="${1:-}"
    case "${raw,,}" in
        1|true|yes|on) echo "1" ;;
        0|false|no|off) echo "0" ;;
        *) return 1 ;;
    esac
}

acfs_flag_bool() {
    local var_name="$1"
    local raw="${!var_name:-}"

    if [[ -z "${raw:-}" ]]; then
        echo ""
        return 0
    fi

    local normalized=""
    if normalized="$(_acfs_normalize_bool "$raw")"; then
        echo "$normalized"
        return 0
    fi

    if declare -f log_warn >/dev/null 2>&1; then
        log_warn "Ignoring invalid ${var_name}=${raw} (expected 0/1 or true/false)"
    else
        echo "WARN: Ignoring invalid ${var_name}=${raw} (expected 0/1 or true/false)" >&2
    fi

    echo ""
    return 0
}

# ------------------------------------------------------------
# Effective selection (computed once after manifest_index)
# Uses -g for global scope when sourced inside a function
# ------------------------------------------------------------
declare -gA ACFS_EFFECTIVE_RUN=()
declare -gA ACFS_PLAN_REASON=()
declare -gA ACFS_PLAN_EXCLUDE_REASON=()
declare -ga ACFS_EFFECTIVE_PLAN=()
declare -ga ACFS_UNREADY_MODULES=()

acfs_normalize_only_phases() {
    if [[ "${#ONLY_PHASES[@]}" -eq 0 ]]; then
        return 0
    fi

    local -a normalized=()
    local phase=""
    local lower=""

    for phase in "${ONLY_PHASES[@]}"; do
        [[ -n "$phase" ]] || continue
        lower="${phase,,}"

        if [[ "$lower" =~ ^[0-9]+$ ]]; then
            normalized+=("$lower")
            continue
        fi

        case "$lower" in
            base|base_deps|system) normalized+=("1") ;;
            user_setup|user|users) normalized+=("2") ;;
            filesystem|fs) normalized+=("3") ;;
            shell_setup|shell) normalized+=("4") ;;
            cli_tools|cli) normalized+=("5") ;;
            languages|language|lang) normalized+=("6") ;;
            agents|agent) normalized+=("7") ;;
            cloud_db|cloud-db) normalized+=("8") ;;
            stack) normalized+=("9") ;;
            finalize|final) normalized+=("10") ;;
            *) normalized+=("$phase") ;;
        esac
    done

    ONLY_PHASES=("${normalized[@]}")
    return 0
}

source_manifest_index() {
    if [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" == "true" ]]; then
        return 0
    fi
    local root="${REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
    local index_path="${ACFS_GENERATED_DIR:-$root/scripts/generated}/manifest_index.sh"
    if [[ -f "$index_path" ]]; then
        # shellcheck source=../generated/manifest_index.sh
        source "$index_path"
        return 0
    fi
    return 1
}

acfs_apply_profile() {
    local profile_id="$1"
    if [[ -z "$profile_id" ]]; then
        log_error "--profile requires a profile name"
        return 1
    fi

    if [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" != "true" ]]; then
        if ! source_manifest_index 2>/dev/null; then
            log_error "Manifest index not loaded. Cannot apply profile $profile_id."
            return 1
        fi
    fi

    local -A profile_exists=()
    local p=""
    for p in "${ACFS_PROFILES_IN_ORDER[@]}"; do
        profile_exists["$p"]=1
    done

    if [[ -z "${profile_exists[$profile_id]:-}" ]]; then
        log_error "Unknown profile id: $profile_id (available: ${ACFS_PROFILES_IN_ORDER[*]})"
        return 1
    fi

    local only_mods="${ACFS_PROFILE_ONLY_MODULES["$profile_id"]:-}"
    local only_phs="${ACFS_PROFILE_ONLY_PHASES["$profile_id"]:-}"
    local profile_has_selectors=false
    if [[ -n "$only_mods" || -n "$only_phs" ]]; then
        profile_has_selectors=true
    fi
    if [[ "$profile_has_selectors" == "true" ]] \
        && [[ "${ACFS_EXPLICIT_TARGETED_SELECTION:-false}" == "true" ]]; then
        log_error "Selection error: profile $profile_id cannot be combined with explicit --only or --only-phase selectors."
        return 1
    fi

    # A profile application is a state transition, not an append operation.
    # Mode-only profiles preserve explicit selectors; selector-bearing profiles
    # replace any selection previously derived from another profile.
    if [[ "$profile_has_selectors" == "true" ]] \
        || [[ "${ACFS_EXPLICIT_TARGETED_SELECTION:-false}" != "true" ]]; then
        ONLY_MODULES=()
        ONLY_PHASES=()
    fi

    # Set mode if specified by profile
    local mode="${ACFS_PROFILE_MODE["$profile_id"]:-}"
    if [[ -n "$mode" ]]; then
        MODE="$mode"
    fi

    # Populate ONLY_MODULES if profile defines onlyModules
    if [[ -n "$only_mods" ]]; then
        IFS=',' read -ra _mods <<< "$only_mods"
        local m=""
        for m in "${_mods[@]}"; do
            [[ -n "$m" ]] && ONLY_MODULES+=("$m")
        done
    fi

    # Populate ONLY_PHASES if profile defines onlyPhases
    if [[ -n "$only_phs" ]]; then
        IFS=',' read -ra _phs <<< "$only_phs"
        local ph=""
        for ph in "${_phs[@]}"; do
            [[ -n "$ph" ]] && ONLY_PHASES+=("$ph")
        done
    fi

    ACFS_SELECTED_PROFILE="$profile_id"
    export ACFS_SELECTED_PROFILE
    return 0
}

acfs_resolve_selection() {
    ACFS_PLAN_OMITS_SAVED_DEPENDENCIES=false
    if [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" != "true" ]]; then
        log_error "Manifest index not loaded. Cannot resolve selection."
        return 1
    fi

    # Clear arrays while preserving their types
    # Re-declare with -gA to ensure they remain global associative arrays
    declare -gA ACFS_EFFECTIVE_RUN=()
    declare -gA ACFS_PLAN_REASON=()
    declare -gA ACFS_PLAN_EXCLUDE_REASON=()
    ACFS_EFFECTIVE_PLAN=()

    # Normalize named phases like "agents" to manifest phase numbers
    acfs_normalize_only_phases

    local -A module_exists=()
    local -A phase_exists=()
    local module=""
    local phase=""
    for module in "${ACFS_MODULES_IN_ORDER[@]}"; do
        module_exists["$module"]=1
        phase="${ACFS_MODULE_PHASE["$module"]:-}"
        if [[ -n "$phase" ]]; then
            phase_exists["$phase"]=1
        fi
    done

    local -A desired=()
    local -A start_reason=()
    local using_saved_scope=false

    if [[ "${#ONLY_MODULES[@]}" -gt 0 ]]; then
        for module in "${ONLY_MODULES[@]}"; do
            [[ -n "$module" ]] || continue
            if [[ -z "${module_exists[$module]:-}" ]]; then
                log_error "Unknown module id in --only: $module"
                return 1
            fi
            # A direct request must install the named module, not succeed via
            # the generated family's skip guard. Defaults, phase selections,
            # and saved cross-platform scope retain their normal skip policy.
            if ! acfs_module_supports_family "$module"; then
                log_error "Selection error: $module was explicitly requested but is not supported on the ${ACFS_DISTRO_FAMILY:-ubuntu} distro family."
                log_error "Supported families: ${ACFS_MODULE_FAMILIES[$module]}. Use a supported host or remove --only $module."
                return 1
            fi
            desired["$module"]=1
            start_reason["$module"]="explicitly requested"
        done
    fi

    # Explicit module roots and phase roots are additive. Preserve an explicit
    # reason when both selectors include the same module.
    if [[ "${#ONLY_PHASES[@]}" -gt 0 ]]; then
        for phase in "${ONLY_PHASES[@]}"; do
            [[ -n "$phase" ]] || continue
            if [[ -z "${phase_exists[$phase]:-}" ]]; then
                log_error "Unknown phase in --only-phase: $phase"
                return 1
            fi
        done
        for module in "${ACFS_MODULES_IN_ORDER[@]}"; do
            phase="${ACFS_MODULE_PHASE["$module"]:-}"
            for target_phase in "${ONLY_PHASES[@]}"; do
                if [[ "$phase" == "$target_phase" ]]; then
                    desired["$module"]=1
                    if [[ -z "${start_reason[$module]:-}" ]]; then
                        start_reason["$module"]="phase $phase"
                    fi
                    break
                fi
            done
        done
    fi

    if [[ "${#ONLY_MODULES[@]}" -eq 0 && "${#ONLY_PHASES[@]}" -eq 0 ]]; then
        if [[ "${ACFS_SAVED_SELECTION_ACTIVE:-false}" == true ]]; then
            using_saved_scope=true
            if [[ ${#ACFS_SAVED_SELECTION_MODULES[@]} -eq 0 ]]; then
                log_error "The saved module selection is empty."
                return 1
            fi
            for module in "${ACFS_SAVED_SELECTION_MODULES[@]}"; do
                if [[ -z "$module" || -z "${module_exists[$module]:-}" ]]; then
                    log_error "Unknown module id in saved selection: $module"
                    return 1
                fi
                desired["$module"]=1
                start_reason["$module"]="saved installation"
            done
            for module in "${ACFS_SAVED_REQUESTED_MODULES[@]}"; do
                if [[ -z "$module" || -z "${desired[$module]:-}" ]]; then
                    log_error "Saved requested module is outside the installation selection: $module"
                    return 1
                fi
                start_reason["$module"]="explicitly requested"
            done
        else
            for module in "${ACFS_MODULES_IN_ORDER[@]}"; do
                local enabled="${ACFS_MODULE_DEFAULT["$module"]:-1}"
                if [[ "$enabled" == "1" || "$enabled" == "true" ]]; then
                    desired["$module"]=1
                    start_reason["$module"]="default"
                else
                    ACFS_PLAN_EXCLUDE_REASON["$module"]="disabled by default"
                fi
            done
        fi
    fi

    local -A skip_set=()
    local -A skip_reason=()

    for module in "${SKIP_MODULES[@]}"; do
        [[ -n "$module" ]] || continue
        if [[ -z "${module_exists[$module]:-}" ]]; then
            log_error "Unknown module id in --skip: $module"
            return 1
        fi
        skip_set["$module"]=1
        skip_reason["$module"]="explicitly skipped"
    done

    if [[ "${SKIP_TAGS+x}" == "x" ]] && [[ "${#SKIP_TAGS[@]}" -gt 0 ]]; then
        local tag=""
        for tag in "${SKIP_TAGS[@]}"; do
            [[ -n "$tag" ]] || continue
            for module in "${ACFS_MODULES_IN_ORDER[@]}"; do
                local tags="${ACFS_MODULE_TAGS["$module"]:-}"
                [[ -n "$tags" ]] || continue
                IFS=',' read -ra _tags <<< "$tags"
                local _tag=""
                for _tag in "${_tags[@]}"; do
                    if [[ "$_tag" == "$tag" ]]; then
                        skip_set["$module"]=1
                        if [[ -z "${skip_reason[$module]:-}" ]]; then
                            skip_reason["$module"]="skipped tag $tag"
                        fi
                        break
                    fi
                done
            done
        done
    fi

    if [[ "${SKIP_CATEGORIES+x}" == "x" ]] && [[ "${#SKIP_CATEGORIES[@]}" -gt 0 ]]; then
        local category=""
        for category in "${SKIP_CATEGORIES[@]}"; do
            [[ -n "$category" ]] || continue
            for module in "${ACFS_MODULES_IN_ORDER[@]}"; do
                if [[ "${ACFS_MODULE_CATEGORY["$module"]:-}" == "$category" ]]; then
                    skip_set["$module"]=1
                    if [[ -z "${skip_reason[$module]:-}" ]]; then
                        skip_reason["$module"]="skipped category $category"
                    fi
                fi
            done
        done
    fi

    if [[ "${#ONLY_MODULES[@]}" -gt 0 ]]; then
        for module in "${ONLY_MODULES[@]}"; do
            [[ -n "$module" ]] || continue
            if [[ -n "${skip_set[$module]:-}" ]]; then
                log_error "Selection error: $module was requested with --only and excluded by ${skip_reason[$module]}"
                log_error "Remove the skip selector or omit --only $module."
                return 1
            fi
        done
    fi

    for module in "${!skip_set[@]}"; do
        if [[ -n "${desired[$module]:-}" ]]; then
            unset "desired[$module]"
            ACFS_PLAN_EXCLUDE_REASON["$module"]="${skip_reason[$module]}"
        elif [[ -z "${ACFS_PLAN_EXCLUDE_REASON[$module]:-}" ]]; then
            ACFS_PLAN_EXCLUDE_REASON["$module"]="${skip_reason[$module]}"
        fi
    done

    # When --no-deps is enabled, the user is explicitly asking to bypass dependency
    # closure. In that mode we allow "unsafe" selections (including skipping deps)
    # and rely on the warning printed below.
    if [[ "${NO_DEPS:-false}" != "true" ]]; then
        local found_dep=""
        local found_chain=""
        _acfs_find_skipped_dep() {
            local current="$1"
            local path="$2"
            local deps="${ACFS_MODULE_DEPS["$current"]:-}"
            [[ -n "$deps" ]] || return 1
            IFS=',' read -ra _deps <<< "$deps"
            local dep=""
            for dep in "${_deps[@]}"; do
                [[ -n "$dep" ]] || continue
                if [[ -n "${skip_set[$dep]:-}" ]]; then
                    found_dep="$dep"
                    found_chain="$path -> $dep"
                    return 0
                fi
                if [[ -n "${visited[$dep]:-}" ]]; then
                    continue
                fi
                visited["$dep"]=1
                if _acfs_find_skipped_dep "$dep" "$path -> $dep"; then
                    return 0
                fi
            done
            return 1
        }

        for module in "${!desired[@]}"; do
            local -A visited=()
            visited["$module"]=1
            found_dep=""
            found_chain=""
            if _acfs_find_skipped_dep "$module" "$module"; then
                log_error "Selection error: $module depends on skipped $found_dep"
                log_error "Dependency chain: $found_chain"
                log_error "Remove --skip $found_dep or omit $module."
                return 1
            fi
        done
    fi

    if [[ "${NO_DEPS:-false}" == "true" ]]; then
        log_warn "WARNING: --no-deps disables dependency closure; install may be incomplete."
    else
        local -a queue=()
        local idx=0
        local saved_scope_missing_dependencies=false
        for module in "${!desired[@]}"; do
            queue+=("$module")
        done
        while [[ $idx -lt ${#queue[@]} ]]; do
            local current="${queue[$idx]}"
            idx=$((idx + 1))
            local deps="${ACFS_MODULE_DEPS["$current"]:-}"
            [[ -n "$deps" ]] || continue
            IFS=',' read -ra _deps <<< "$deps"
            local dep=""
            for dep in "${_deps[@]}"; do
                [[ -n "$dep" ]] || continue
                if [[ -n "${skip_set[$dep]:-}" ]]; then
                    log_error "Selection error: $current depends on skipped $dep"
                    log_error "Remove --skip $dep or add --no-deps if debugging."
                    return 1
                fi
                if [[ -z "${module_exists[$dep]:-}" ]]; then
                    log_error "Manifest error: $current depends on unknown module $dep"
                    return 1
                fi
                if [[ -z "${desired[$dep]:-}" ]]; then
                    # Saved modules are the approved resolved scope, not new
                    # selector roots. Re-expanding them would undo an earlier
                    # --no-deps choice or silently adopt new manifest deps on
                    # retry/force-reinstall. Explicit selectors still expand.
                    if [[ "$using_saved_scope" == true ]]; then
                        log_warn "Dependency $current -> $dep is outside the saved installation; leaving its module scope unchanged."
                        saved_scope_missing_dependencies=true
                        continue
                    fi
                    desired["$dep"]=1
                    if [[ -z "${start_reason[$dep]:-}" ]]; then
                        start_reason["$dep"]="dependency of $current"
                    fi
                    queue+=("$dep")
                fi
            done
        done
        if [[ "$saved_scope_missing_dependencies" == true ]]; then
            ACFS_PLAN_OMITS_SAVED_DEPENDENCIES=true
            log_warn "To include dependencies, explicitly select a module with --only or choose a --profile."
        fi
    fi

    for module in "${ACFS_MODULES_IN_ORDER[@]}"; do
        if [[ -n "${desired[$module]:-}" ]]; then
            unset "ACFS_PLAN_EXCLUDE_REASON[$module]"
            ACFS_EFFECTIVE_RUN["$module"]=1
            ACFS_EFFECTIVE_PLAN+=("$module")
            if [[ -n "${start_reason[$module]:-}" ]]; then
                # shellcheck disable=SC2034  # consumed by print_execution_plan
                ACFS_PLAN_REASON["$module"]="${start_reason[$module]}"
            else
                # shellcheck disable=SC2034  # consumed by print_execution_plan
                ACFS_PLAN_REASON["$module"]="included"
            fi
        else
            if [[ -n "${ACFS_PLAN_EXCLUDE_REASON[$module]:-}" ]]; then
                continue
            fi
            if [[ "${#ONLY_MODULES[@]}" -gt 0 ]]; then
                ACFS_PLAN_EXCLUDE_REASON["$module"]="not selected"
            elif [[ "${#ONLY_PHASES[@]}" -gt 0 ]]; then
                ACFS_PLAN_EXCLUDE_REASON["$module"]="filtered by phase"
            else
                ACFS_PLAN_EXCLUDE_REASON["$module"]="not selected"
            fi
        fi
    done

    ACFS_GENERATED_SELECTION_READY=true
    export ACFS_GENERATED_SELECTION_READY
}

should_run_module() {
    local module_id="$1"
    [[ -n "${ACFS_EFFECTIVE_RUN[$module_id]:-}" ]]
}

# Does a module apply to this distro family? (#385)
#
# The answer comes from the manifest's `families` key, surfaced by the
# generated ACFS_MODULE_FAMILIES map. A module with no entry applies
# everywhere, which is true of all but the handful whose upstream installer is
# package-manager specific. Reading the declaration here rather than hardcoding
# a family test per module is what lets the installer's skip and doctor's
# expectations derive from the same place.
acfs_module_supports_family() {
    local module_id="${1:-}"
    local family="${2:-${ACFS_DISTRO_FAMILY:-ubuntu}}"
    local families=""
    local families_map_decl=""
    local candidate=""

    [[ -n "$module_id" ]] || return 0

    # No index loaded (or an older index without the map): do not invent a
    # restriction the manifest did not declare.
    families_map_decl="$(declare -p ACFS_MODULE_FAMILIES 2>/dev/null || true)"
    [[ "$families_map_decl" == declare\ -A* ]] || return 0

    families="${ACFS_MODULE_FAMILIES[$module_id]:-}"
    [[ -n "$families" ]] || return 0

    for candidate in $families; do
        [[ "$candidate" == "$family" ]] && return 0
    done
    return 1
}

# True when the user explicitly named this module with --only, as opposed to
# it being pulled in as a dependency, by --only-phase, or by default.
# Consumed by generated optional-module failure handlers: a failing optional
# module stays a warn-and-skip on a default install, but must fail the run
# when installing it was the entire point of the invocation (#373).
acfs_module_explicitly_selected() {
    local module_id="${1:-}"
    [[ -n "$module_id" ]] || return 1
    local reason_map_decl=""
    reason_map_decl="$(declare -p ACFS_PLAN_REASON 2>/dev/null || true)"
    [[ "$reason_map_decl" == declare\ -A* ]] || return 1
    [[ "${ACFS_PLAN_REASON[$module_id]:-}" == "explicitly requested" ]]
}

# ------------------------------------------------------------
# Feature flags for incremental category rollout (mjt.5.6)
#
# Goal: allow safe, reversible migration from legacy install.sh implementations
# to manifest-driven generated installers, category-by-category.
#
# Global switch:
#   ACFS_USE_GENERATED=0|1
#     - 0: force legacy for all categories (except per-category overrides)
#     - 1: enable generated for categories that are migrated by default
#
# Per-category overrides (override global):
#   ACFS_USE_GENERATED_<CATEGORY>=0|1
#
# Default behavior when per-category overrides are unset:
#   - generated for migrated categories
#   - legacy for unmigrated categories
#
# Configure migrated categories via:
#   - ACFS_GENERATED_MIGRATED_CATEGORIES="base,lang,agents"   (comma-separated), OR
#   - ACFS_GENERATED_DEFAULT_CATEGORIES (array in this file)
# ------------------------------------------------------------

: "${ACFS_USE_GENERATED:=1}" # Default to "enabled", but only affects migrated categories.

_acfs_category_is_migrated() {
    local category="${1:-}"
    [[ -n "$category" ]] || return 1

    local migrated_categories=()
    if [[ -n "${ACFS_GENERATED_MIGRATED_CATEGORIES:-}" ]]; then
        # Runtime override via env var (comma-separated)
        IFS=',' read -ra migrated_categories <<< "${ACFS_GENERATED_MIGRATED_CATEGORIES}"
    else
        # Code-defined defaults
        migrated_categories=("${ACFS_GENERATED_DEFAULT_CATEGORIES[@]}")
    fi

    local c=""
    for c in "${migrated_categories[@]}"; do
        # Trim leading/trailing whitespace
        c="${c#"${c%%[![:space:]]*}"}"
        c="${c%"${c##*[![:space:]]}"}"
        [[ -n "$c" ]] || continue
        if [[ "${c,,}" == "${category,,}" ]]; then
            return 0
        fi
    done

    return 1
}

# Returns 0 (true) if generated should be used, 1 (false) for legacy.
acfs_use_generated_for_category() {
    local category="${1:-}"
    [[ -n "$category" ]] || return 1

    # Users is orchestration-only today: the install.sh orchestrator owns user creation,
    # SSH key migration, and sudo policy. The manifest module `users.ubuntu` is marked
    # `generated: false` with an empty install list, so enabling generated users would
    # effectively skip user creation and fail verification.
    #
    # Guardrail: force legacy for users even if someone sets ACFS_USE_GENERATED_USERS=1.
    if [[ "${category,,}" == "users" ]]; then
        local users_flag
        users_flag="$(acfs_flag_bool "ACFS_USE_GENERATED_USERS")"
        if [[ "$users_flag" == "1" ]]; then
            if declare -f log_warn >/dev/null 2>&1; then
                log_warn "ACFS_USE_GENERATED_USERS=1 is not supported yet (users is orchestration-only); using legacy user normalization"
            else
                echo "WARN: ACFS_USE_GENERATED_USERS=1 is not supported yet (users is orchestration-only); using legacy user normalization" >&2
            fi
        fi
        return 1
    fi

    # 1) Per-category override
    local category_upper
    category_upper="$(_acfs_upper "$category")"
    local category_var="ACFS_USE_GENERATED_${category_upper}"
    local category_value
    category_value="$(acfs_flag_bool "$category_var")"
    if [[ "$category_value" == "1" ]]; then
        return 0
    elif [[ "$category_value" == "0" ]]; then
        return 1
    fi

    # 2) Global kill switch (0 forces legacy)
    local global_value
    global_value="$(acfs_flag_bool "ACFS_USE_GENERATED")"
    if [[ -z "$global_value" ]]; then
        global_value="1"
    fi
    if [[ "$global_value" == "0" ]]; then
        return 1
    fi

    # 3) Default: generated for migrated categories...
    if _acfs_category_is_migrated "$category"; then
        return 0
    fi

    # 3b) Selection-filtered runs must use generated dispatch for every category.
    # The top-level installer still enters every phase; legacy phase bodies are
    # coarse category installers and do not know ACFS_EFFECTIVE_PLAN. Generated
    # category dispatch is module-aware and no-ops when a category/phase has no
    # selected modules, so it is the only safe path for --only/--only-phase/--skip.
    if acfs_selection_filters_active; then
        return 0
    fi

    return 1
}

acfs_selection_filters_active() {
    [[ "${ACFS_SAVED_SELECTION_ACTIVE:-false}" == true ]] && return 0
    [[ "${ONLY_MODULES+x}" == "x" && ${#ONLY_MODULES[@]} -gt 0 ]] && return 0
    [[ "${ONLY_PHASES+x}" == "x" && ${#ONLY_PHASES[@]} -gt 0 ]] && return 0
    [[ "${SKIP_MODULES+x}" == "x" && ${#SKIP_MODULES[@]} -gt 0 ]] && return 0
    [[ "${SKIP_TAGS+x}" == "x" && ${#SKIP_TAGS[@]} -gt 0 ]] && return 0
    [[ "${SKIP_CATEGORIES+x}" == "x" && ${#SKIP_CATEGORIES[@]} -gt 0 ]] && return 0
    return 1
}

# Resolves the authored category from the loaded manifest index. A module ID's
# namespace is not category authority: first-party aliases and plugin IDs may
# deliberately group into a different canonical category.
acfs_use_generated_for_module() {
    local module_id="${1:-}"
    [[ -n "$module_id" ]] || return 1

    [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" == "true" ]] || return 1
    local category_map_decl=""
    category_map_decl="$(declare -p ACFS_MODULE_CATEGORY 2>/dev/null || true)"
    [[ "$category_map_decl" == declare\ -A* ]] || return 1

    local category="${ACFS_MODULE_CATEGORY[$module_id]:-}"
    [[ -n "$category" ]] || return 1
    acfs_use_generated_for_category "$category"
}

# Returns generated function name (from manifest_index) if enabled, else empty string.
acfs_get_module_installer() {
    local module_id="${1:-}"
    [[ -n "$module_id" ]] || { echo ""; return 0; }

    if acfs_use_generated_for_module "$module_id"; then
        echo "${ACFS_MODULE_FUNC[$module_id]:-}"
        return 0
    fi

    echo ""
    return 0
}

# Log current feature flag state (for debugging).
acfs_log_feature_flags() {
    local -a categories=()
    local categories_decl=""
    categories_decl="$(declare -p ACFS_CATEGORIES_IN_ORDER 2>/dev/null || true)"
    if [[ "$categories_decl" == declare\ -a* ]]; then
        categories=("${ACFS_CATEGORIES_IN_ORDER[@]}")
    else
        categories=("base" "users" "filesystem" "shell" "cli" "network" "lang" "tools" "db" "cloud" "agents" "stack" "acfs")
    fi

    if declare -f log_detail >/dev/null 2>&1; then
        log_detail "Feature flags:"
        log_detail "  ACFS_USE_GENERATED=${ACFS_USE_GENERATED:-1}"
        log_detail "  ACFS_GENERATED_MIGRATED_CATEGORIES=${ACFS_GENERATED_MIGRATED_CATEGORIES:-<default>}"
    else
        echo "Feature flags:" >&2
        echo "  ACFS_USE_GENERATED=${ACFS_USE_GENERATED:-1}" >&2
        echo "  ACFS_GENERATED_MIGRATED_CATEGORIES=${ACFS_GENERATED_MIGRATED_CATEGORIES:-<default>}" >&2
    fi

    local cat=""
    for cat in "${categories[@]}"; do
        local upper_cat
        upper_cat="$(_acfs_upper "$cat")"
        local flag_name="ACFS_USE_GENERATED_${upper_cat}"
        local flag_value="${!flag_name:-}"
        if [[ -n "$flag_value" ]]; then
            if declare -f log_detail >/dev/null 2>&1; then
                log_detail "  ${flag_name}=${flag_value}"
            else
                echo "  ${flag_name}=${flag_value}" >&2
            fi
        fi
    done
}

# ------------------------------------------------------------
# Legacy flag mapping (mjt.5.5)
# Maps old-style --skip-* flags to SKIP_MODULES array
# ------------------------------------------------------------
acfs_apply_legacy_skips() {
    # Map legacy flags to module skips
    # These globals are set by parse_args in install.sh

    if [[ "${SKIP_POSTGRES:-false}" == "true" ]]; then
        SKIP_MODULES+=("db.postgres18")
    fi

    if [[ "${SKIP_VAULT:-false}" == "true" ]]; then
        SKIP_MODULES+=("tools.vault")
    fi

    if [[ "${SKIP_CLOUD:-false}" == "true" ]]; then
        SKIP_MODULES+=("cloud.wrangler" "cloud.supabase" "cloud.vercel")
    fi
}

# ------------------------------------------------------------
# Command execution helpers (heredoc-friendly)
# ------------------------------------------------------------

# Shell source for adding common user-installed tool paths at execution time.
# HOME and ACFS_BIN_DIR are expanded by the target shell from env data, so
# poisoned values stay inert while home-relative paths resolve correctly.
_acfs_user_path_export_source() {
    # BUN_INSTALL keeps `bun install -g` on the ~/.bun/bin this PATH advertises (#388).
    printf '%s\n' '_acfs_primary_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"; export BUN_INSTALL="$HOME/.bun"; export PATH="${_acfs_primary_bin}:$HOME/.local/bin:$HOME/.acfs/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$HOME/go/bin:$PATH"'
}

# Shell source for privileged commands. Root execution must never search the
# target user's bin directories or installation-specific local prefixes.
_acfs_privileged_path_export_source() {
    printf '%s\n' 'export PATH="/usr/sbin:/usr/bin:/sbin:/bin"'
}

_run_shell_with_strict_mode() {
    local cmd="$1"
    local path_export_source="${2:-}"
    local env_bin=""
    local bash_bin=""
    if [[ -z "$path_export_source" ]]; then
        if [[ "$EUID" -eq 0 ]]; then
            path_export_source="$(_acfs_privileged_path_export_source)"
        else
            path_export_source="$(_acfs_user_path_export_source)"
        fi
    fi

    env_bin="$(_acfs_system_binary_path env 2>/dev/null || true)"
    [[ -n "$env_bin" ]] || {
        log_error "Unable to locate env for strict shell execution"
        return 1
    }
    bash_bin="$(_acfs_system_binary_path bash 2>/dev/null || true)"
    [[ -n "$bash_bin" ]] || {
        log_error "Unable to locate bash for strict shell execution"
        return 1
    }

    # Keep path values in env data. The fixed shell wrapper expands HOME and
    # ACFS_BIN_DIR at runtime without re-parsing their contents.
    local -a shell_env=("ACFS_BASH_BIN=$bash_bin" "UV_NO_CONFIG=1")

    if [[ -n "$cmd" ]]; then
        # IMPORTANT: Avoid `bash -l` (login shell). Third-party installers can
        # leave broken profile files that would break non-interactive runs.
        "$env_bin" "${shell_env[@]}" "$bash_bin" -c "$path_export_source; set -euo pipefail; eval \"\$1\"" _ "$cmd"
        return $?
    fi

    # stdin mode (supports heredocs/pipes)
    "$env_bin" "${shell_env[@]}" "$bash_bin" -c "$path_export_source; set -euo pipefail; (printf \"%s\\n\" \"set -euo pipefail\"; cat) | \"\$ACFS_BASH_BIN\" -s"
}

# Resolve a target user's home via NSS/getent with safe fallbacks.
if [[ "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE:-0}" == "1" ]] || ! declare -f _acfs_valid_target_username >/dev/null 2>&1; then
    _acfs_valid_target_username() {
        local user="${1:-}"
        [[ -n "$user" ]] || return 1
        [[ "$user" =~ ^[a-z_][a-z0-9._-]*$ ]]
    }
fi

if [[ "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE:-0}" == "1" ]] || ! declare -f _acfs_validate_target_user >/dev/null 2>&1; then
    _acfs_validate_target_user() {
        local user="${1:-${TARGET_USER:-}}"
        local label="${2:-TARGET_USER}"
        local display="${user:-<empty>}"

        if _acfs_valid_target_username "$user"; then
            return 0
        fi

        if declare -f log_error >/dev/null 2>&1; then
            log_error "Invalid ${label} '$display' (expected: lowercase user name like 'ubuntu')"
        else
            printf "ERROR: Invalid %s '%s' (expected: lowercase user name like 'ubuntu')\n" "$label" "$display" >&2
        fi
        return 1
    }
fi

if [[ "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE:-0}" == "1" ]] || ! declare -f _acfs_system_binary_path >/dev/null 2>&1; then
    _acfs_system_binary_path() {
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
fi

if [[ "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE:-0}" == "1" ]] || ! declare -f _acfs_resolve_current_user >/dev/null 2>&1; then
    _acfs_resolve_current_user() {
        local current_user=""
        local id_bin=""
        local whoami_bin=""

        id_bin="$(_acfs_system_binary_path id 2>/dev/null || true)"
        if [[ -n "$id_bin" ]]; then
            current_user="$("$id_bin" -un 2>/dev/null || true)"
        fi

        if [[ -z "$current_user" ]]; then
            whoami_bin="$(_acfs_system_binary_path whoami 2>/dev/null || true)"
            if [[ -n "$whoami_bin" ]]; then
                current_user="$("$whoami_bin" 2>/dev/null || true)"
            fi
        fi

        [[ -n "$current_user" ]] || return 1
        printf '%s\n' "$current_user"
    }
fi

if [[ "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE:-0}" == "1" ]] || ! declare -f _acfs_getent_passwd_entry >/dev/null 2>&1; then
    _acfs_getent_passwd_entry() {
        local user="${1:-}"
        local getent_bin=""
        local passwd_entry=""
        local passwd_line=""

        [[ -n "$user" ]] || return 1
        getent_bin="$(_acfs_system_binary_path getent 2>/dev/null || true)"
        if [[ -n "$getent_bin" ]]; then
            passwd_entry="$("$getent_bin" passwd "$user" 2>/dev/null || true)"
        fi

        if [[ -z "$passwd_entry" ]] && [[ -r /etc/passwd ]]; then
            while IFS= builtin read -r passwd_line; do
                [[ "${passwd_line%%:*}" == "$user" ]] || continue
                passwd_entry="$passwd_line"
                break
            done < /etc/passwd
        fi

        [[ -n "$passwd_entry" ]] || return 1
        printf '%s\n' "$passwd_entry"
    }
fi

if [[ "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE:-0}" == "1" ]] || ! declare -f _acfs_passwd_home_from_entry >/dev/null 2>&1; then
    _acfs_passwd_home_from_entry() {
        local passwd_entry="${1:-}"
        local _passwd_user=""
        local _passwd_pw=""
        local _passwd_uid=""
        local _passwd_gid=""
        local _passwd_gecos=""
        local passwd_home=""
        local _passwd_shell=""

        [[ -n "$passwd_entry" ]] || return 1
        IFS=':' builtin read -r _passwd_user _passwd_pw _passwd_uid _passwd_gid _passwd_gecos passwd_home _passwd_shell <<< "$passwd_entry"
        [[ -n "$passwd_home" ]] || return 1
        [[ "$passwd_home" == /* ]] || return 1
        [[ "$passwd_home" != / ]] || return 1
        printf '%s\n' "${passwd_home%/}"
    }
fi

if [[ "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE:-0}" == "1" ]] || ! declare -f _acfs_resolve_target_home >/dev/null 2>&1; then
    _acfs_resolve_target_home() {
        local user="${1:-ubuntu}"
        local expected_home="${2:-}"
        local passwd_entry=""
        local current_user=""
        local current_home=""

        if [[ -n "$expected_home" ]] && [[ "$expected_home" == /* ]] && [[ "$expected_home" != / ]]; then
            expected_home="${expected_home%/}"
        else
            expected_home=""
        fi

        if [[ "$user" == "root" ]]; then
            printf '/root\n'
            return 0
        fi

        passwd_entry="$(_acfs_getent_passwd_entry "$user" 2>/dev/null || true)"
        if [[ -n "$passwd_entry" ]]; then
            passwd_entry="$(_acfs_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
            if [[ -n "$passwd_entry" ]]; then
                printf '%s\n' "$passwd_entry"
                return 0
            fi
        fi

        current_user="$(_acfs_resolve_current_user 2>/dev/null || true)"
        if [[ "$current_user" == "$user" ]] && [[ -n "${HOME:-}" ]] && [[ "${HOME}" == /* ]] && [[ "${HOME}" != / ]]; then
            current_home="${HOME%/}"
            if [[ -z "$expected_home" ]] || [[ "$current_home" == "$expected_home" ]]; then
                printf '%s\n' "$current_home"
                return 0
            fi
        fi

        return 1
    }
fi

if [[ "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE:-0}" == "1" ]] || ! declare -f _acfs_clean_runner_env_allowed >/dev/null 2>&1; then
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
fi

if [[ "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE:-0}" == "1" ]] || ! declare -f _acfs_validate_clean_runner_command >/dev/null 2>&1; then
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
fi

if [[ "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE:-0}" == "1" ]] || ! declare -f run_as_target >/dev/null 2>&1; then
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

        local user="${TARGET_USER:-ubuntu}"
        local explicit_user_home="${TARGET_HOME:-}"
        local explicit_user_home_for_repair=""
        local invalid_explicit_user_home=""
        local user_home=""
        local passwd_entry=""
        local primary_bin_dir=""
        local acfs_home_for_target=""
        local env_bin=""
        local bash_bin=""
        local sh_bin=""
        local sudo_bin=""
        local runuser_bin=""
        local su_bin=""
        local -a command_argv=()

        # Only ACFS-authored target commands receive installation policy.
        # Validate before dispatch; verified upstream installers keep their
        # clean environment and never receive these runtime controls.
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

        _acfs_validate_target_user "$user" "TARGET_USER" || return 1
        env_bin="$(_acfs_system_binary_path env 2>/dev/null || true)"
        [[ -n "$env_bin" ]] || {
            log_error "Unable to locate env for target-user command"
            return 1
        }
        bash_bin="$(_acfs_system_binary_path bash 2>/dev/null || true)"
        [[ -n "$bash_bin" ]] || {
            log_error "Unable to locate bash for target-user command"
            return 1
        }
        sh_bin="$(_acfs_system_binary_path sh 2>/dev/null || true)"
        [[ -n "$sh_bin" ]] || {
            log_error "Unable to locate sh for target-user command"
            return 1
        }

        if [[ "$user" == "root" ]]; then
            user_home="/root"
        else
            passwd_entry="$(_acfs_getent_passwd_entry "$user" 2>/dev/null || true)"
            if [[ -n "$passwd_entry" ]]; then
                user_home="$(_acfs_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
            fi
        fi

        if [[ "$explicit_user_home" == /* ]] && [[ "$explicit_user_home" != "/" ]]; then
            explicit_user_home_for_repair="${explicit_user_home%/}"
            [[ "$explicit_user_home_for_repair" != "/" ]] || explicit_user_home_for_repair=""
        elif [[ -n "$explicit_user_home" ]]; then
            invalid_explicit_user_home="$explicit_user_home"
        fi

        if [[ -z "$user_home" ]]; then
            user_home="$(_acfs_resolve_target_home "$user" "$explicit_user_home_for_repair" || true)"
        fi

        if [[ -z "$user_home" ]] || [[ "$user_home" == "/" ]] || [[ "$user_home" != /* ]]; then
            local displayed_user_home="${user_home:-}"
            [[ -n "$displayed_user_home" ]] || displayed_user_home="$invalid_explicit_user_home"
            log_error "Invalid TARGET_HOME for '$user': ${displayed_user_home:-<empty>} (must be an absolute path and cannot be '/')"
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
        # Target-user commands must see the standard system prefixes explicitly:
        # callers such as install.sh sanitize their own PATH to the OS-owned
        # directories, so inheriting $PATH alone hides /usr/local/bin (#386).
        local system_path_prefix="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
        local current_path="${PATH:-}"
        local command_path="$target_path_prefix:$system_path_prefix${current_path:+:$current_path}"
        if [[ "$clean_environment" == "true" ]]; then
            # Fixed PATH for verified upstream installers: no caller or
            # user-writable entries, matching sudo's secure_path so an
            # installer can find the binary it just placed in /usr/local/bin.
            command_path="$system_path_prefix"
        fi

        # UV_NO_CONFIG prevents uv from looking for config in /root when running via sudo/runuser.
        # HOME is set explicitly for consistent tool installs and path resolution.
        # PATH must include user-local ACFS bins because we deliberately avoid
        # login shells and therefore cannot depend on profile files.
        # BUN_INSTALL pins bun's global bin dir to the ~/.bun/bin on that PATH
        # (the value acfs.zshrc exports); otherwise bun follows XDG_CACHE_HOME
        # and strands `bun install -g` binaries in ~/.cache/.bun/bin (#388).
        local -a env_args=("UV_NO_CONFIG=1" "HOME=$user_home" "PATH=$command_path" "BUN_INSTALL=$user_home/.bun")

        # Pass core ACFS variables to the target user environment
        env_args+=("TARGET_USER=$user" "TARGET_HOME=$user_home")
        if [[ "$clean_environment" == "true" ]]; then
            # TERM survives sanitization (caller's value, `dumb` fallback) so
            # installers that touch terminfo do not abort under `env -i` (#370).
            env_args=(-i "${env_args[@]}" "USER=$user" "LOGNAME=$user" "LANG=C.UTF-8" "TERM=${TERM:-dumb}")
        fi
        # Preserve the target user's live service-manager socket without
        # accepting either value from the caller environment.
        local target_uid=""
        local target_runtime_dir=""
        local id_bin=""
        id_bin="$(_acfs_system_binary_path id 2>/dev/null || true)"
        if [[ -n "$id_bin" ]] && target_uid="$("$id_bin" -u "$user" 2>/dev/null)"; then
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
            [[ -n "$acfs_home_for_target" ]] && env_args+=("ACFS_HOME=$acfs_home_for_target")
            [[ -n "${ACFS_BIN_DIR:-}" ]] && env_args+=("ACFS_BIN_DIR=$primary_bin_dir")
            [[ -n "${ACFS_BOOTSTRAP_DIR:-}" ]] && env_args+=("ACFS_BOOTSTRAP_DIR=$ACFS_BOOTSTRAP_DIR")
            [[ -n "${ACFS_LIB_DIR:-}" ]] && env_args+=("ACFS_LIB_DIR=$ACFS_LIB_DIR")
            [[ -n "${ACFS_GENERATED_DIR:-}" ]] && env_args+=("ACFS_GENERATED_DIR=$ACFS_GENERATED_DIR")
            [[ -n "${ACFS_ASSETS_DIR:-}" ]] && env_args+=("ACFS_ASSETS_DIR=$ACFS_ASSETS_DIR")
            [[ -n "${ACFS_CHECKSUMS_YAML:-}" ]] && env_args+=("ACFS_CHECKSUMS_YAML=$ACFS_CHECKSUMS_YAML")
            [[ -n "${ACFS_MANIFEST_YAML:-}" ]] && env_args+=("ACFS_MANIFEST_YAML=$ACFS_MANIFEST_YAML")
            [[ -n "${CHECKSUMS_FILE:-}" ]] && env_args+=("CHECKSUMS_FILE=$CHECKSUMS_FILE")
            [[ -n "${SCRIPT_DIR:-}" ]] && env_args+=("SCRIPT_DIR=$SCRIPT_DIR")
            [[ -n "${ACFS_RAW:-}" ]] && env_args+=("ACFS_RAW=$ACFS_RAW")
            [[ -n "${ACFS_VERSION:-}" ]] && env_args+=("ACFS_VERSION=$ACFS_VERSION")
            [[ -n "${ACFS_REF:-}" ]] && env_args+=("ACFS_REF=$ACFS_REF")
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
        if [[ "$(_acfs_resolve_current_user 2>/dev/null || true)" == "$user" ]]; then
            # Use explicit home path to avoid ambiguity if $HOME was mutated.
            (
                if ! cd "$user_home"; then
                    log_error "Unable to enter target home for '$user': $user_home"
                    exit 1
                fi
                "$env_bin" "${env_args[@]}" "${command_argv[@]}"
            )
            return $?
        fi

        # Root should use util-linux runuser directly rather than depending on
        # a possibly restrictive sudoers policy.
        runuser_bin="$(_acfs_system_binary_path runuser 2>/dev/null || true)"
        sudo_bin="$(_acfs_system_binary_path sudo 2>/dev/null || true)"
        if [[ $EUID -eq 0 && -n "$runuser_bin" ]]; then
            # shellcheck disable=SC2016  # $HOME/$@ expand inside sh -c
            "$runuser_bin" -u "$user" -- "$env_bin" "${env_args[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "${command_argv[@]}"
            return $?
        fi
        if [[ -n "$sudo_bin" ]]; then
            # shellcheck disable=SC2016  # $HOME/$@ expand inside sh -c
            # Use sh -c to ensure the cd happens as the target user.
            "$sudo_bin" -n -u "$user" "$env_bin" "${env_args[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "${command_argv[@]}"
            return $?
        fi

        # Root-only fallbacks.
        if [[ -n "$runuser_bin" ]]; then
            # shellcheck disable=SC2016  # $HOME/$@ expand inside sh -c
            "$runuser_bin" -u "$user" -- "$env_bin" "${env_args[@]}" "$sh_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "${command_argv[@]}"
            return $?
        fi

        if [[ "$clean_environment" == "true" ]]; then
            log_error "Refusing clean target-user execution through su; use sudo or runuser"
            return 1
        fi

        su_bin="$(_acfs_system_binary_path su 2>/dev/null || true)"
        [[ -n "$su_bin" ]] || {
            log_error "Unable to locate sudo, runuser, or su for target-user command"
            return 1
        }

        # su without login (-) to avoid sourcing profile files.
        local env_assignments=""
        local kv=""
        for kv in "${env_args[@]}"; do
            env_assignments+=" $(printf '%q' "$kv")"
        done
        env_assignments="${env_assignments# }"
        local user_home_q
        local env_bin_q
        user_home_q="$(printf '%q' "$user_home")"
        env_bin_q="$(printf '%q' "$env_bin")"
        "$su_bin" "$user" -c "cd $user_home_q || exit 1; $env_bin_q $env_assignments $(printf '%q ' "${command_argv[@]}")"
    }
fi

acfs_validate_primary_bin_dir() {
    local primary_bin_dir="${ACFS_BIN_DIR:-}"

    if [[ -z "$primary_bin_dir" ]] || [[ "$primary_bin_dir" == "/" ]] || [[ "$primary_bin_dir" != /* ]]; then
        log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${primary_bin_dir:-<empty>})"
        return 1
    fi
}

acfs_primary_bin_dir_uses_root() {
    acfs_validate_primary_bin_dir >/dev/null || return 1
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

    sudo_bin="$(_acfs_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        "$sudo_bin" -n "$@"
        return $?
    fi

    log_error "Primary bin dir requires root, but sudo is unavailable: ${ACFS_BIN_DIR:-<unset>}"
    return 1
}


# NTM's launch-policy helper parses TOML with isolated system Python. A
# user-site/pip environment must not make a bare system Python look ready.
acfs_system_python_toml_ready() {
    local python_bin=""
    python_bin="$(_acfs_system_binary_path python3 2>/dev/null)" || return 1
    "$python_bin" -I -c 'import importlib.util; parser = __import__("tomllib" if importlib.util.find_spec("tomllib") else "tomli"); assert parser.loads("acfs = true")["acfs"] is True'
}

# Run after base packages and the apt index are available. Supported Ubuntu
# 22.04 uses Python 3.10, whose standard library does not include tomllib.
# Keep modern hosts unchanged and install only the distribution-owned parser.
acfs_ensure_system_toml_parser() {
    if acfs_system_python_toml_ready >/dev/null 2>&1; then
        return 0
    fi

    local apt_get_bin=""
    apt_get_bin="$(_acfs_system_binary_path apt-get 2>/dev/null)" || {
        log_error "System Python cannot parse TOML. Install the distribution's python3-tomli package (or use system Python 3.11+) before launching NTM."
        return 1
    }
    log_detail "Installing the system Python TOML parser (python3-tomli)"
    if ! _acfs_run_root_bin_command "$apt_get_bin" -o DPkg::Lock::Timeout=600 install -y python3-tomli; then
        log_error "Unable to install python3-tomli. On Ubuntu 22.04, enable the official universe repository, refresh the apt index, and re-run ACFS."
        return 1
    fi
    if ! acfs_system_python_toml_ready >/dev/null 2>&1; then
        log_error "python3-tomli was installed, but isolated system Python still cannot parse TOML. Check the system Python installation before re-running ACFS."
        return 1
    fi
}

_acfs_primary_bin_tool_path() {
    local name="${1:-}"
    local tool_path=""

    tool_path="$(_acfs_system_binary_path "$name" 2>/dev/null || true)"
    if [[ -z "$tool_path" ]]; then
        log_error "Unable to locate trusted $name for primary bin operation"
        return 1
    fi

    printf '%s\n' "$tool_path"
}

acfs_ensure_primary_bin_dir() {
    local mkdir_bin=""

    acfs_validate_primary_bin_dir || return 1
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
    local dest_path=""
    local ln_bin=""

    acfs_ensure_primary_bin_dir || return 1
    ln_bin="$(_acfs_primary_bin_tool_path ln)" || return 1
    dest_path="$ACFS_BIN_DIR/$command_name"

    if acfs_primary_bin_dir_uses_root; then
        _acfs_run_root_bin_command "$ln_bin" -sf "$source_path" "$dest_path"
        return $?
    fi

    run_as_target "$ln_bin" -sf "$source_path" "$dest_path"
}

acfs_install_executable_into_primary_bin() {
    local src_path="$1"
    local command_name="$2"
    local dest_path=""
    local install_bin=""

    acfs_ensure_primary_bin_dir || return 1
    install_bin="$(_acfs_primary_bin_tool_path install)" || return 1
    dest_path="$ACFS_BIN_DIR/$command_name"

    if acfs_primary_bin_dir_uses_root; then
        _acfs_run_root_bin_command "$install_bin" -m 0755 "$src_path" "$dest_path"
        return $?
    fi

    run_as_target "$install_bin" -m 0755 "$src_path" "$dest_path"
}

# Deploy the workspace guide from the same verified source as the installer.
# Both the authored filesystem phase and its manifest module use this helper.
# Publish the managed copy atomically; seed user instructions with a no-replace
# link so an existing file, directory, or even dangling symlink is preserved.
acfs_install_workspace_template() {
    local target_home="${1:-${TARGET_HOME:-}}"
    local workspace="${2:-/data/projects}"
    local source_root="${ACFS_TRUSTED_INTERNAL_SOURCE_ROOT:-}"
    local ledger_sha="${ACFS_TRUSTED_INTERNAL_LEDGER_SHA256:-}"
    local python_bin=""
    local -a writer=()

    if [[ "$source_root" != /* || "$source_root" == / || ! "$ledger_sha" =~ ^[0-9a-f]{64}$ ]]; then
        log_error "Workspace template requires the verified ACFS source identity"
        return 1
    fi
    if ! python_bin="$(_acfs_system_binary_path python3 2>/dev/null)"; then
        log_error "Workspace template requires system Python 3. Install the base.system module or provide python3 in the system path."
        return 1
    fi
    writer=("$python_bin")
    if [[ $EUID -ne 0 && "${TARGET_USER:-ubuntu}" != "$(_acfs_resolve_current_user)" ]]; then
        writer=(_acfs_run_root_bin_command "$python_bin")
    fi
    "${writer[@]}" -I - "${TARGET_USER:-ubuntu}" \
        "$target_home" "$workspace" "$source_root" "$ledger_sha" <<'PY'
import hashlib
import os
import pwd
import re
import secrets
import stat
import sys

user, home, workspace, source, ledger_sha = sys.argv[1:]
directory_flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC

def directory(path):
    if not path.startswith("/") or path == "/" or any(p in (".", "..", "") for p in path[1:].split("/")):
        raise ValueError("invalid workspace template path")
    fd = os.open("/", directory_flags)
    try:
        for part in path[1:].split("/"):
            child = os.open(part, directory_flags, dir_fd=fd)
            os.close(fd)
            fd = child
        return fd
    except BaseException:
        os.close(fd)
        raise

def read_file(path):
    parent, name = os.path.split(path)
    parent_fd = directory(parent)
    try:
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=parent_fd)
        with os.fdopen(fd, "rb") as stream:
            if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
                raise ValueError("workspace template source is not a regular file")
            body = stream.read(2 * 1024 * 1024 + 1)
            if len(body) > 2 * 1024 * 1024:
                raise ValueError("workspace template source exceeds the size limit")
            return body
    finally:
        os.close(parent_fd)

def child_directory(parent_fd, name):
    try:
        os.mkdir(name, 0o755, dir_fd=parent_fd)
    except FileExistsError:
        pass
    return os.open(name, directory_flags, dir_fd=parent_fd)

def publish(parent_fd, name, body, *, replace):
    try:
        existing = os.stat(name, dir_fd=parent_fd, follow_symlinks=False)
    except FileNotFoundError:
        existing = None
    if existing is not None:
        if not replace:
            return
        if not stat.S_ISREG(existing.st_mode) or existing.st_uid != os.geteuid():
            raise ValueError("managed workspace template is not an owned regular file")

    temporary = "." + name + "." + secrets.token_hex(16)
    fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC,
                 0o600, dir_fd=parent_fd)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(body)
            stream.flush()
            os.fchmod(stream.fileno(), 0o644)
            os.fsync(stream.fileno())
        if replace:
            os.replace(temporary, name, src_dir_fd=parent_fd, dst_dir_fd=parent_fd)
        else:
            try:
                os.link(temporary, name, src_dir_fd=parent_fd, dst_dir_fd=parent_fd,
                        follow_symlinks=False)
            except FileExistsError:
                # Another writer won after the absence check. Its instructions
                # have the same precedence as a file present before this run.
                pass
        os.fsync(parent_fd)
    finally:
        try:
            os.unlink(temporary, dir_fd=parent_fd)
        except FileNotFoundError:
            pass

try:
    ledger = read_file(source + "/scripts/generated/internal_checksums.sh")
    if hashlib.sha256(ledger).hexdigest() != ledger_sha:
        raise ValueError("internal checksum ledger changed after source verification")
    expected = re.findall(rb'^  \[acfs/AGENTS\.md\]="([0-9a-f]{64})"$', ledger, re.MULTILINE)
    body = read_file(source + "/acfs/AGENTS.md")
    if len(expected) != 1 or hashlib.sha256(body).hexdigest().encode() != expected[0]:
        raise ValueError("workspace template changed after source verification")

    account = pwd.getpwnam(user)
    # Read the authenticated bootstrap while it is still root-private. All
    # writes then run with the target identity, never root through user paths.
    if os.geteuid() == 0 and account.pw_uid != 0:
        os.setgroups([])
        os.setgid(account.pw_gid)
        os.setuid(account.pw_uid)
    elif os.geteuid() != account.pw_uid:
        raise ValueError("workspace template writer is not the target user")

    home_fd = directory(home)
    try:
        acfs_fd = child_directory(home_fd, ".acfs")
        try:
            docs_fd = child_directory(acfs_fd, "docs")
            try:
                publish(docs_fd, "AGENTS.workspace.md", body, replace=True)
            finally:
                os.close(docs_fd)
        finally:
            os.close(acfs_fd)
    finally:
        os.close(home_fd)
    workspace_fd = directory(workspace)
    try:
        publish(workspace_fd, "AGENTS.md", body, replace=False)
    finally:
        os.close(workspace_fd)
except (OSError, ValueError, KeyError) as error:
    print("ERROR: Unable to install the verified workspace template: " + str(error), file=sys.stderr)
    sys.exit(1)
PY
}

# Run a shell string (or stdin) as TARGET_USER
run_as_target_shell() {
    local cmd="${1:-}"
    local path_export_source
    local env_bin=""
    local bash_bin=""
    path_export_source="$(_acfs_user_path_export_source)"

    if ! declare -f run_as_target >/dev/null 2>&1; then
        log_error "run_as_target_shell requires run_as_target"
        return 1
    fi
    env_bin="$(_acfs_system_binary_path env 2>/dev/null || true)"
    [[ -n "$env_bin" ]] || {
        log_error "Unable to locate env for target-user shell command"
        return 1
    }
    bash_bin="$(_acfs_system_binary_path bash 2>/dev/null || true)"
    [[ -n "$bash_bin" ]] || {
        log_error "Unable to locate bash for target-user shell command"
        return 1
    }

    # Keep user-provided path values in env data. The fixed shell wrapper
    # expands HOME/ACFS_BIN_DIR at runtime without re-parsing their contents.
    local -a shell_env=("ACFS_BASH_BIN=$bash_bin" "UV_NO_CONFIG=1")

    if [[ -n "$cmd" ]]; then
        # IMPORTANT: Avoid `bash -l` (login shell). Profile files are not a stable API.
        run_as_target "$env_bin" "${shell_env[@]}" "$bash_bin" -c "$path_export_source; set -euo pipefail; eval \"\$1\"" _ "$cmd"
        return $?
    fi

    # stdin mode
    run_as_target "$env_bin" "${shell_env[@]}" "$bash_bin" -c "$path_export_source; set -euo pipefail; (printf \"%s\\n\" \"set -euo pipefail\"; cat) | \"\$ACFS_BASH_BIN\" -s"
}

# Run a command as TARGET_USER while preserving stdin for the final runner.
# Typical usage: echo script | run_as_target_runner "bash" "-s" "--" "arg1"
# Env-prefixed usage is also supported: echo script | run_as_target_runner "env" "FOO=bar" "bash" "-s"
run_as_target_runner() (
    if [[ $# -eq 0 ]]; then
        log_error "run_as_target_runner requires a runner"
        return 1
    fi
    local runner="$1"
    shift
    
    if ! declare -f run_as_target >/dev/null 2>&1; then
        log_error "run_as_target_runner requires run_as_target"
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

    # A checksum proves the staged file only if ambient shell-startup hooks and
    # exported functions cannot run before it. Clean mode supplies only the
    # target identity, validated ACFS context, and explicitly declared runner
    # environment.
    run_as_target --acfs-clean-environment "$runner" "$@"
)

# Run a shell string (or stdin) as root
run_as_root_shell() {
    local cmd="${1:-}"
    local path_export_source=""
    local env_bin=""
    local bash_bin=""
    local sudo_bin=""
    # Authored manifest asset deployment must retain the source identity in
    # both direct-root child shells and the explicit sudo environment below.
    local -x ACFS_TRUSTED_INTERNAL_SOURCE_ROOT="${ACFS_TRUSTED_INTERNAL_SOURCE_ROOT:-}"
    local -x ACFS_TRUSTED_INTERNAL_LEDGER_SHA256="${ACFS_TRUSTED_INTERNAL_LEDGER_SHA256:-}"

    path_export_source="$(_acfs_privileged_path_export_source)"
    if [[ "$EUID" -eq 0 ]]; then
        _run_shell_with_strict_mode "$cmd" "$path_export_source"
        return $?
    fi
    env_bin="$(_acfs_system_binary_path env 2>/dev/null || true)"
    [[ -n "$env_bin" ]] || {
        log_error "Unable to locate env for root shell command"
        return 1
    }
    bash_bin="$(_acfs_system_binary_path bash 2>/dev/null || true)"
    [[ -n "$bash_bin" ]] || {
        log_error "Unable to locate bash for root shell command"
        return 1
    }
    # Build env args for passing through sudo
    local -a env_cmd=()
    local -a env_args=()
    [[ -n "${TARGET_USER:-}" ]] && env_args+=("TARGET_USER=$TARGET_USER")
    [[ -n "${TARGET_HOME:-}" ]] && env_args+=("TARGET_HOME=$TARGET_HOME")
    [[ -n "${ACFS_HOME:-}" ]] && env_args+=("ACFS_HOME=$ACFS_HOME")
    [[ -n "${ACFS_BIN_DIR:-}" ]] && env_args+=("ACFS_BIN_DIR=$ACFS_BIN_DIR")
    [[ -n "${ACFS_BOOTSTRAP_DIR:-}" ]] && env_args+=("ACFS_BOOTSTRAP_DIR=$ACFS_BOOTSTRAP_DIR")
    [[ -n "${ACFS_LIB_DIR:-}" ]] && env_args+=("ACFS_LIB_DIR=$ACFS_LIB_DIR")
    [[ -n "${ACFS_GENERATED_DIR:-}" ]] && env_args+=("ACFS_GENERATED_DIR=$ACFS_GENERATED_DIR")
    [[ -n "${ACFS_ASSETS_DIR:-}" ]] && env_args+=("ACFS_ASSETS_DIR=$ACFS_ASSETS_DIR")
    [[ -n "${ACFS_CHECKSUMS_YAML:-}" ]] && env_args+=("ACFS_CHECKSUMS_YAML=$ACFS_CHECKSUMS_YAML")
    [[ -n "${ACFS_MANIFEST_YAML:-}" ]] && env_args+=("ACFS_MANIFEST_YAML=$ACFS_MANIFEST_YAML")
    [[ -n "${ACFS_TRUSTED_INTERNAL_SOURCE_ROOT:-}" ]] && env_args+=("ACFS_TRUSTED_INTERNAL_SOURCE_ROOT=$ACFS_TRUSTED_INTERNAL_SOURCE_ROOT")
    [[ -n "${ACFS_TRUSTED_INTERNAL_LEDGER_SHA256:-}" ]] && env_args+=("ACFS_TRUSTED_INTERNAL_LEDGER_SHA256=$ACFS_TRUSTED_INTERNAL_LEDGER_SHA256")
    [[ -n "${CHECKSUMS_FILE:-}" ]] && env_args+=("CHECKSUMS_FILE=$CHECKSUMS_FILE")
    [[ -n "${SCRIPT_DIR:-}" ]] && env_args+=("SCRIPT_DIR=$SCRIPT_DIR")
    [[ -n "${ACFS_RAW:-}" ]] && env_args+=("ACFS_RAW=$ACFS_RAW")
    [[ -n "${ACFS_VERSION:-}" ]] && env_args+=("ACFS_VERSION=$ACFS_VERSION")
    [[ -n "${ACFS_REF:-}" ]] && env_args+=("ACFS_REF=$ACFS_REF")

    env_cmd=("$env_bin" "${env_args[@]}" "ACFS_BASH_BIN=$bash_bin" "UV_NO_CONFIG=1")

    sudo_bin="$(_acfs_system_binary_path sudo 2>/dev/null || true)"
    if [[ -n "$sudo_bin" ]]; then
        if [[ -n "$cmd" ]]; then
            "$sudo_bin" -n "${env_cmd[@]}" "$bash_bin" -c "$path_export_source; set -euo pipefail; eval \"\$1\"" _ "$cmd"
            return $?
        fi
        "$sudo_bin" -n "${env_cmd[@]}" "$bash_bin" -c "$path_export_source; set -euo pipefail; (printf \"%s\\n\" \"set -euo pipefail\"; cat) | \"\$ACFS_BASH_BIN\" -s"
        return $?
    fi

    log_error "run_as_root_shell requires root or sudo"
    return 1
}

# Run a shell string (or stdin) as current user
run_as_current_shell() {
    local cmd="${1:-}"
    _run_shell_with_strict_mode "$cmd"
}

# ------------------------------------------------------------
# Skip-if-installed logic (bd-1eop)
# ------------------------------------------------------------
# These functions check whether a module is already installed
# using the installed_check field from the manifest.
#
# Set ACFS_FORCE_REINSTALL=true (or 1) to bypass these checks.
# The install.sh --force-reinstall flag sets this.
# ------------------------------------------------------------

: "${ACFS_FORCE_REINSTALL:=false}"

# Helper to check if force reinstall is enabled (handles true/1/yes)
_acfs_force_reinstall_enabled() {
    case "${ACFS_FORCE_REINSTALL:-false}" in
        true|1|yes|on) return 0 ;;
        *) return 1 ;;
    esac
}

# Installed-state probes must not prevent recovery from a broken executable or
# consume the rest of a curl|bash installer's input. Keep the normal execution
# context, but give the check's process group a deadline with kill escalation.
# The allowance exceeds Supabase's documented 60-second cold-start window;
# it does not limit installation commands.
acfs_run_verification_shell() {
    local run_as="${1:-}"
    local check_cmd="${2:-}"
    local verification_timeout="${3-120}"
    local install_mode="${MODE:-vibe}"
    local distro_family="${ACFS_DISTRO_FAMILY:-ubuntu}"
    local timeout_bin="" bash_bin="" sleep_bin="" bounded_cmd=""

    [[ -n "$check_cmd" ]] || return 1
    # Callers such as the generated Doctor use a shorter probe budget. A zero,
    # empty, or option-like value must never disable the deadline.
    if [[ ! "$verification_timeout" =~ ^[0-9]+([.][0-9]+)?$ || ! "$verification_timeout" =~ [1-9] ]]; then
        log_error "Invalid installed-state verification timeout"
        return 2
    fi
    case "$install_mode" in
        safe|vibe) ;;
        *)
            log_error "Invalid installation mode for installed-state verification"
            return 1
            ;;
    esac
    case "$distro_family" in
        ubuntu|arch) ;;
        *)
            log_error "Invalid distribution family for installed-state verification"
            return 1
            ;;
    esac
    case "$run_as" in
        root|target_user|target|current) ;;
        *) return 1 ;;
    esac
    timeout_bin="$(_acfs_system_binary_path timeout 2>/dev/null)" || {
        log_error "Unable to locate trusted timeout for installed-state verification"
        return 1
    }
    bash_bin="$(_acfs_system_binary_path bash 2>/dev/null)" || return 1
    sleep_bin="$(_acfs_system_binary_path sleep 2>/dev/null)" || return 1
    [[ -n "$timeout_bin" && -n "$bash_bin" && -n "$sleep_bin" ]] || return 1

    # Pass the authored shell source as one data argument. Quoting every argv
    # element also preserves executable paths containing spaces or shell text.
    # timeout cancels kill-after when its direct child exits. A shell check
    # can die on TERM while its resistant children remain alive, so retain a
    # guardian until escalation and execute the actual check in a strict child.
    # Privileged mode prevents either new shell from loading ambient startup
    # hooks/functions. Authored checks may still define/source their helpers.
    # Pass validated mode and distro as argv data: shell variables may not be
    # exported, and sudo can clear them. Dropping the distro would check the
    # Ubuntu sudoers path on Arch and incorrectly accept a stale vibe grant.
    # Disabling job control keeps that child in timeout's process group.
    printf -v bounded_cmd '%q ' "$timeout_bin" --kill-after=2s "${verification_timeout}s" \
        "$bash_bin" --noprofile --norc -p -c '
            set +e
            set +m
            trap '\''trap "" HUP INT QUIT TERM; while :; do "$3" 1; done'\'' HUP INT QUIT TERM
            export MODE="$4" ACFS_DISTRO_FAMILY="$5"
            "$2" --noprofile --norc -p -eu -o pipefail -c "$1" "$2" &
            probe_pid=$!
            probe_status=0
            wait "$probe_pid" || probe_status=$?
            exit "$probe_status"
        ' _ "$check_cmd" "$bash_bin" "$sleep_bin" "$install_mode" "$distro_family"
    case "$run_as" in
        root) run_as_root_shell "$bounded_cmd" </dev/null ;;
        target_user|target) run_as_target_shell "$bounded_cmd" </dev/null ;;
        current) run_as_current_shell "$bounded_cmd" </dev/null ;;
    esac
}

# Generated post-install checks supply a quoted heredoc, including any child
# helper definitions. Only the source comes from stdin; the probe itself gets EOF.
acfs_run_verification_heredoc() {
    local check_cmd="" check_output="" check_status=0
    IFS= read -r -d '' check_cmd || :
    # Many checks print a whole help page. Show what a check says only when it
    # fails. As in try_step, a file can't wait for a process that it left behind.
    check_output="$(mktemp "${TMPDIR:-/tmp}/acfs_verify.XXXXXX" 2>/dev/null)" || check_output=""
    if [[ -z "$check_output" ]]; then
        acfs_run_verification_shell "$1" "$check_cmd"
        return
    fi
    acfs_run_verification_shell "$1" "$check_cmd" > "$check_output" 2>&1 || check_status=$?
    [[ "$check_status" -eq 0 ]] || cat -- "$check_output" >&2
    rm -f -- "$check_output"
    return "$check_status"
}

# Native-command counterpart for authored alternate-layout checks and recovery
# probes. Retain the command's status rather than letting a later echo or a
# successful pipeline hide a failed or timed-out executable.
acfs_run_verification_command() {
    local run_as="${1:-}"
    local check_cmd=""
    shift || return 1
    [[ $# -gt 0 && -n "$1" ]] || return 1
    printf -v check_cmd '%q ' "$@"
    acfs_run_verification_shell "$run_as" "exec $check_cmd"
}

# Check if a module is already installed
# Returns 0 (true) if installed, 1 (false) if not installed or check fails
acfs_module_is_installed() {
    local module_id="$1"

    # If force reinstall is enabled, always return "not installed"
    if _acfs_force_reinstall_enabled; then
        return 1
    fi

    # Check if manifest index is loaded
    if [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" != "true" ]]; then
        return 1
    fi

    # Get the installed_check command for this module
    local check_cmd="${ACFS_MODULE_INSTALLED_CHECK[$module_id]:-}"
    if [[ -z "$check_cmd" ]]; then
        # No check defined - assume not installed
        return 1
    fi

    # Get execution context (default: current)
    local run_as="${ACFS_MODULE_INSTALLED_CHECK_RUN_AS[$module_id]:-current}"

    # Missing privilege helpers or timeout fail closed; never run a target or
    # root check in the caller's context as a fallback.
    acfs_run_verification_shell "$run_as" "$check_cmd" >/dev/null 2>&1
}

# Verify the module's required checks in their authored execution context.
# Completion records and installed_check are only hints: a binary can exist
# while its dependencies, configuration, or service are still unusable (#474).
# This deliberately ignores --force-reinstall, which controls installation,
# not whether the installed result is functional.
acfs_verify_module() {
    local module_id="${1:-}"
    local authored_status=0

    [[ -n "$module_id" ]] || return 1
    # The orchestrator owns distro-specific and non-generated installation
    # paths. Its verifier can replace a generic manifest probe when those
    # authored paths intentionally install a different service or location.
    # Return 2 means no override; every other nonzero result fails closed.
    if declare -f acfs_verify_authored_module >/dev/null 2>&1; then
        if acfs_verify_authored_module "$module_id"; then
            return 0
        else
            authored_status=$?
        fi
        [[ "$authored_status" == "2" ]] || return 1
    fi
    acfs_verify_module_commands "$module_id"
}

# Kept separate so an authored verifier can require the manifest checks AND
# additional readiness (for example PostgreSQL accepting connections) without
# recursively re-entering its own override.
acfs_verify_module_commands() {
    local module_id="${1:-}"
    local map_name=""
    local map_decl=""
    local count=""
    local check_index=0
    local check_cmd=""
    local run_as=""

    [[ -n "$module_id" && "${ACFS_MANIFEST_INDEX_LOADED:-false}" == "true" ]] || return 1
    for map_name in ACFS_MODULE_VERIFY_COUNT ACFS_MODULE_VERIFY_COMMAND ACFS_MODULE_VERIFY_RUN_AS; do
        map_decl="$(declare -p "$map_name" 2>/dev/null || true)"
        [[ "$map_decl" == declare\ -A* ]] || return 1
    done

    count="${ACFS_MODULE_VERIFY_COUNT[$module_id]:-}"
    [[ "$count" =~ ^(0|[1-9][0-9]*)$ ]] || return 1
    run_as="${ACFS_MODULE_VERIFY_RUN_AS[$module_id]:-}"
    case "$run_as" in
        root|target_user|current) ;;
        *) return 1 ;;
    esac

    for ((check_index = 0; check_index < count; check_index++)); do
        check_cmd="${ACFS_MODULE_VERIFY_COMMAND[$module_id.$check_index]:-}"
        [[ -n "$check_cmd" ]] || return 1
        # Use the same strict child-shell helpers as the generated installer.
        # Separate invocations preserve check isolation and ensure an early
        # failure cannot be concealed by a later successful command.
        acfs_run_verification_shell "$run_as" "$check_cmd" >/dev/null 2>&1 || return 1
    done
    return 0
}

# Validate selected modules belonging to a numeric manifest phase. Optional
# modules do not block phase completion unless explicitly requested with --only,
# matching the generated installer's optional-module failure handling.
# Resume is different: every applicable selected module must be healthy before
# skipping its entire phase. Otherwise an optional failure (or a later broken
# binary) would never reach the idempotent module installer on ordinary retries.
# The modules that aren't healthy end up in ACFS_UNREADY_MODULES, for the caller.
acfs_verify_phase_modules() {
    local phase="${1:-}"
    local verification_mode="${2:-complete}"
    local module=""
    local map_name=""
    local map_decl=""
    ACFS_UNREADY_MODULES=()

    [[ -n "$phase" && "${ACFS_MANIFEST_INDEX_LOADED:-false}" == "true" ]] || return 1
    case "$verification_mode" in complete|resume) ;; *) return 1 ;; esac
    for map_name in ACFS_MODULE_PHASE ACFS_MODULE_OPTIONAL; do
        map_decl="$(declare -p "$map_name" 2>/dev/null || true)"
        [[ "$map_decl" == declare\ -A* ]] || return 1
    done
    for module in "${ACFS_EFFECTIVE_PLAN[@]}"; do
        [[ "${ACFS_MODULE_PHASE[$module]:-}" == "$phase" ]] || continue
        acfs_module_supports_family "$module" || continue
        if [[ "$verification_mode" == complete && "${ACFS_MODULE_OPTIONAL[$module]:-0}" == "1" ]] \
            && ! acfs_module_explicitly_selected "$module"; then
            continue
        fi
        if ! acfs_verify_module "$module"; then
            if [[ "$verification_mode" == resume ]]; then
                log_warn "Selected module needs another installation attempt: $module"
            else
                log_warn "Required module is not ready: $module"
            fi
            ACFS_UNREADY_MODULES+=("$module")
        fi
    done
    [[ ${#ACFS_UNREADY_MODULES[@]} -eq 0 ]]
}

# Check if a module should be skipped (already installed and verified)
# Returns 0 (true) if should skip, 1 (false) if should install
acfs_should_skip_module() {
    local module_id="$1"
    local authored_status=0

    # If force reinstall, don't skip
    if _acfs_force_reinstall_enabled; then
        return 1
    fi

    # Authored verifiers know about valid alternate locations (for example
    # ~/.config/nvm or /usr/local/bin). Their functional result is stronger
    # evidence than a generic presence probe tied to one installation layout.
    if declare -f acfs_verify_authored_module >/dev/null 2>&1; then
        if acfs_verify_authored_module "$module_id"; then
            return 0
        else
            authored_status=$?
        fi
        [[ "$authored_status" == "2" ]] || return 1
    fi

    # A presence-only probe must not hide failed configuration or dependencies.
    if acfs_module_is_installed "$module_id" && acfs_verify_module_commands "$module_id"; then
        return 0
    fi

    return 1
}

# ------------------------------------------------------------
# Command existence helpers
# ------------------------------------------------------------

command_exists() {
    local cmd="${1:-}"

    [[ -n "$cmd" ]] || return 1
    case "$cmd" in
        .|..) return 1 ;;
        *[!A-Za-z0-9._+-]*) return 1 ;;
    esac

    command -v "$cmd" >/dev/null 2>&1
}

command_exists_as_target() {
    local cmd="${1:-}"
    local path_export_source
    local env_bin=""
    local bash_bin=""

    [[ -n "$cmd" ]] || return 1
    case "$cmd" in
        .|..) return 1 ;;
        *[!A-Za-z0-9._+-]*) return 1 ;;
    esac

    if ! declare -f run_as_target >/dev/null 2>&1; then
        return 1
    fi

    path_export_source="$(_acfs_user_path_export_source)"
    env_bin="$(_acfs_system_binary_path env 2>/dev/null || true)"
    bash_bin="$(_acfs_system_binary_path bash 2>/dev/null || true)"
    [[ -n "$env_bin" && -n "$bash_bin" ]] || return 1

    # NOTE: We intentionally avoid embedding $cmd into the shell string.
    # Passing as $1 avoids quoting bugs when cmd contains special chars.
    #
    # Also, extend PATH with common user install locations so we can detect
    # tools installed under the configured user bin dir, cargo, bun, etc.
    run_as_target "$env_bin" "$bash_bin" -c \
        "$path_export_source; command -v -- \"\$1\" >/dev/null 2>&1" \
        _ "$cmd"
}

# ------------------------------------------------------------
# Alias for backwards compatibility with install.sh
# The canonical implementation is acfs_use_generated_for_category() above.
# ------------------------------------------------------------
acfs_use_generated_category() {
    acfs_use_generated_for_category "$@"
}

acfs_run_generated_category_phase() {
    local category="$1"
    local phase="$2"

    if [[ "${ACFS_MANIFEST_INDEX_LOADED:-false}" != "true" ]]; then
        log_error "Manifest index not loaded; cannot run generated category: $category"
        ACFS_MODULE_FAILURES+=("$category (manifest index not loaded)")
        return 1
    fi
    if [[ "${ACFS_GENERATED_SOURCED:-false}" != "true" ]]; then
        log_error "Generated installers not sourced; cannot run generated category: $category"
        ACFS_MODULE_FAILURES+=("$category (generated installers not sourced)")
        return 1
    fi
    local generated_map_decl=""
    generated_map_decl="$(declare -p ACFS_MODULE_GENERATED 2>/dev/null || true)"
    if [[ "$generated_map_decl" != declare\ -A* ]]; then
        log_error "Generated-module metadata is missing or invalid"
        ACFS_MODULE_FAILURES+=("$category (generated-module metadata missing)")
        return 1
    fi

    local module=""
    local key=""
    local func=""
    local desc=""
    local generated=""
    local ran_any=false
    local had_failure=false

    # Count modules for progress tracking (bd-21kh)
    local module_count=0
    if declare -f progress_count_modules >/dev/null 2>&1; then
        module_count=$(progress_count_modules "$category" "$phase")
    fi

    # Initialize progress bar if we have modules
    if [[ "$module_count" -gt 0 ]] && declare -f progress_init >/dev/null 2>&1; then
        progress_init "$module_count"
    fi

    for module in "${ACFS_EFFECTIVE_PLAN[@]}"; do
        key="$module"
        if [[ "${ACFS_MODULE_CATEGORY[$key]:-}" != "$category" ]]; then
            continue
        fi
        if [[ "${ACFS_MODULE_PHASE[$key]:-}" != "$phase" ]]; then
            continue
        fi
        generated="${ACFS_MODULE_GENERATED[$key]:-}"
        case "$generated" in
            0)
                log_error "Orchestration-owned module reached generated dispatch without its authored handler: $module"
                ACFS_MODULE_FAILURES+=("$module (authored orchestration handler not active)")
                had_failure=true
                continue
                ;;
            1) ;;
            *)
                log_error "Missing generated-module metadata for $module"
                ACFS_MODULE_FAILURES+=("$module (generated-module metadata missing)")
                had_failure=true
                continue
                ;;
        esac
        func="${ACFS_MODULE_FUNC[$key]:-}"
        desc="${ACFS_MODULE_DESC[$key]:-$module}"
        if [[ -z "$func" ]]; then
            log_error "Missing generated function for $module"
            ACFS_MODULE_FAILURES+=("$module (missing generated function)")
            had_failure=true
            continue
        fi
        if ! declare -f "$func" >/dev/null 2>&1; then
            log_error "Generated function not found: $func (module $module)"
            ACFS_MODULE_FAILURES+=("$module (generated function not found: $func)")
            had_failure=true
            continue
        fi

        # Skip-if-installed check (bd-1eop)
        if acfs_should_skip_module "$module"; then
            log_info "Skipping $module (already installed)"
            # Still update progress bar to show skip
            if declare -f progress_update >/dev/null 2>&1; then
                progress_update "$module" "$desc [skipped]"
            fi
            ran_any=true
            continue
        fi

        # Update progress bar before installing (bd-21kh)
        if declare -f progress_update >/dev/null 2>&1; then
            progress_update "$module" "$desc"
        fi

        if ! "$func"; then
            log_error "Generated module failed: $module"
            # $func (the generated acfs_generated_install_stack_X function) sets
            # ACFS_LAST_MODULE_FAILURE_REASON to a human-meaningful category
            # (network, checksum, missing dependency, installer execution,
            # environment setup) on each of its own failure paths -- never a
            # raw curl exit code or HTTP status. Fall back to a generic
            # label for any failure path that predates this convention or
            # doesn't set it, so the summary never shows a bare module id
            # with two very different failures rendering identically.
            local failure_reason="${ACFS_LAST_MODULE_FAILURE_REASON:-installation failed}"
            ACFS_MODULE_FAILURES+=("$module ($failure_reason)")
            ACFS_LAST_MODULE_FAILURE_REASON=""
            had_failure=true
            ran_any=true
            continue
        fi
        ran_any=true
    done

    # Finish progress bar
    if [[ "$module_count" -gt 0 ]] && declare -f progress_finish >/dev/null 2>&1; then
        progress_finish
    fi

    if [[ "$ran_any" != "true" ]]; then
        log_detail "No generated modules selected for $category (phase $phase)"
    fi

    # Finish every selected module so best-effort tooling (notably the skills
    # installer) still gets a chance to run, but propagate aggregate failure
    # to run_phase. Otherwise the enclosing phase is persisted as completed
    # and a resume skips the modules that actually failed.
    if [[ "$had_failure" == "true" ]]; then
        return 1
    fi

    return 0
}
