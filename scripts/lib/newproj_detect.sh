#!/usr/bin/env bash
# ============================================================
# ACFS newproj TUI Wizard - Tech Stack Detection
# Automatically detects project tech stack from config files
# ============================================================

# Prevent multiple sourcing
if [[ -n "${_ACFS_NEWPROJ_DETECT_SH_LOADED:-}" ]]; then
    return 0
fi
_ACFS_NEWPROJ_DETECT_SH_LOADED=1

# ============================================================
# Tech Stack Detection
# ============================================================

# Detect project tech stack by scanning for config files
# Usage: detected=($(detect_tech_stack "/path/to/project"))
# Returns: space-separated list of detected technologies
detect_tech_stack() {
    local dir="${1:-.}"
    local detected=()

    # Resolve to absolute path
    if ! dir="$(cd "$dir" 2>/dev/null && pwd)"; then
        log_error "Cannot access directory: $dir" 2>/dev/null || true
        return 1
    fi

    # Check if directory is readable
    if [[ ! -r "$dir" ]]; then
        log_warn "Cannot read directory: $dir" 2>/dev/null || true
        return 1
    fi

    log_debug "Scanning for tech stack in: $dir" 2>/dev/null || true

    # ========================================
    # Primary Language/Runtime Detection
    # ========================================

    # Node.js / JavaScript
    if [[ -f "$dir/package.json" ]]; then
        detected+=("nodejs")
        log_tech_detect "nodejs" "package.json" "high" 2>/dev/null || true
    fi

    # TypeScript
    if [[ -f "$dir/tsconfig.json" ]]; then
        detected+=("typescript")
        log_tech_detect "typescript" "tsconfig.json" "high" 2>/dev/null || true
    fi

    # Python (modern)
    if [[ -f "$dir/pyproject.toml" ]]; then
        detected+=("python")
        log_tech_detect "python" "pyproject.toml" "high" 2>/dev/null || true
    # Python (legacy) - only if no pyproject.toml
    elif [[ -f "$dir/requirements.txt" ]]; then
        detected+=("python-legacy")
        log_tech_detect "python-legacy" "requirements.txt" "medium" 2>/dev/null || true
    fi

    # Rust
    if [[ -f "$dir/Cargo.toml" ]]; then
        detected+=("rust")
        log_tech_detect "rust" "Cargo.toml" "high" 2>/dev/null || true
    fi

    # Go
    if [[ -f "$dir/go.mod" ]]; then
        detected+=("go")
        log_tech_detect "go" "go.mod" "high" 2>/dev/null || true
    fi

    # Ruby
    if [[ -f "$dir/Gemfile" ]]; then
        detected+=("ruby")
        log_tech_detect "ruby" "Gemfile" "high" 2>/dev/null || true
    fi

    # Java/Maven
    if [[ -f "$dir/pom.xml" ]]; then
        detected+=("java-maven")
        log_tech_detect "java-maven" "pom.xml" "high" 2>/dev/null || true
    fi

    # Java/Gradle
    if [[ -f "$dir/build.gradle" || -f "$dir/build.gradle.kts" ]]; then
        detected+=("java-gradle")
        local gradle_file="build.gradle"
        [[ -f "$dir/build.gradle.kts" ]] && gradle_file="build.gradle.kts"
        log_tech_detect "java-gradle" "$gradle_file" "high" 2>/dev/null || true
    fi

    # PHP
    if [[ -f "$dir/composer.json" ]]; then
        detected+=("php")
        log_tech_detect "php" "composer.json" "high" 2>/dev/null || true
    fi

    # Elixir
    if [[ -f "$dir/mix.exs" ]]; then
        detected+=("elixir")
        log_tech_detect "elixir" "mix.exs" "high" 2>/dev/null || true
    fi

    # ========================================
    # Framework Detection (secondary)
    # ========================================

    # Next.js
    if [[ -d "$dir/.next" || -f "$dir/next.config.js" || -f "$dir/next.config.mjs" || -f "$dir/next.config.ts" ]]; then
        detected+=("nextjs")
        local next_indicator=".next"
        [[ -f "$dir/next.config.js" ]] && next_indicator="next.config.js"
        [[ -f "$dir/next.config.mjs" ]] && next_indicator="next.config.mjs"
        [[ -f "$dir/next.config.ts" ]] && next_indicator="next.config.ts"
        log_tech_detect "nextjs" "$next_indicator" "high" 2>/dev/null || true
    fi

    # Nuxt.js
    if [[ -f "$dir/nuxt.config.js" || -f "$dir/nuxt.config.ts" ]]; then
        detected+=("nuxt")
        local nuxt_file="nuxt.config.js"
        [[ -f "$dir/nuxt.config.ts" ]] && nuxt_file="nuxt.config.ts"
        log_tech_detect "nuxt" "$nuxt_file" "high" 2>/dev/null || true
    fi

    # SvelteKit
    if [[ -f "$dir/svelte.config.js" ]]; then
        detected+=("svelte")
        log_tech_detect "svelte" "svelte.config.js" "high" 2>/dev/null || true
    fi

    # Astro
    if [[ -f "$dir/astro.config.mjs" || -f "$dir/astro.config.ts" ]]; then
        detected+=("astro")
        local astro_file="astro.config.mjs"
        [[ -f "$dir/astro.config.ts" ]] && astro_file="astro.config.ts"
        log_tech_detect "astro" "$astro_file" "high" 2>/dev/null || true
    fi

    # Remix
    if [[ -f "$dir/remix.config.js" ]]; then
        detected+=("remix")
        log_tech_detect "remix" "remix.config.js" "high" 2>/dev/null || true
    fi

    # Vite
    if [[ -f "$dir/vite.config.js" || -f "$dir/vite.config.ts" ]]; then
        detected+=("vite")
        local vite_file="vite.config.js"
        [[ -f "$dir/vite.config.ts" ]] && vite_file="vite.config.ts"
        log_tech_detect "vite" "$vite_file" "medium" 2>/dev/null || true
    fi

    # ========================================
    # Build Tools / Infrastructure
    # ========================================

    # Make
    if [[ -f "$dir/Makefile" || -f "$dir/makefile" || -f "$dir/GNUmakefile" ]]; then
        detected+=("make")
        log_tech_detect "make" "Makefile" "medium" 2>/dev/null || true
    fi

    # CMake
    if [[ -f "$dir/CMakeLists.txt" ]]; then
        detected+=("cmake")
        log_tech_detect "cmake" "CMakeLists.txt" "high" 2>/dev/null || true
    fi

    # Docker
    if [[ -f "$dir/Dockerfile" ]]; then
        detected+=("docker")
        log_tech_detect "docker" "Dockerfile" "high" 2>/dev/null || true
    fi

    # Docker Compose
    if [[ -f "$dir/docker-compose.yml" || -f "$dir/docker-compose.yaml" || -f "$dir/compose.yml" || -f "$dir/compose.yaml" ]]; then
        detected+=("docker-compose")
        local compose_file="docker-compose.yml"
        [[ -f "$dir/docker-compose.yaml" ]] && compose_file="docker-compose.yaml"
        [[ -f "$dir/compose.yml" ]] && compose_file="compose.yml"
        [[ -f "$dir/compose.yaml" ]] && compose_file="compose.yaml"
        log_tech_detect "docker-compose" "$compose_file" "high" 2>/dev/null || true
    fi

    # Terraform
    if [[ -f "$dir/main.tf" || -f "$dir/terraform.tf" ]]; then
        detected+=("terraform")
        log_tech_detect "terraform" "*.tf" "high" 2>/dev/null || true
    fi

    # ========================================
    # Return Results
    # ========================================

    if [[ ${#detected[@]} -eq 0 ]]; then
        log_info "No tech stack detected in: $dir" 2>/dev/null || true
    else
        log_info "Detected tech stack: ${detected[*]}" 2>/dev/null || true
    fi

    echo "${detected[@]}"
}
