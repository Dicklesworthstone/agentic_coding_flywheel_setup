#!/usr/bin/env bats
# ============================================================
# Unit Tests for newproj_detect.sh - Tech Stack Detection
# ============================================================

load '../test_helper'

setup() {
    common_setup

    # Create temp directory for testing
    TEST_DIR=$(create_temp_dir)
    export TEST_DIR

    # Set up logging
    export ACFS_LOG_DIR="$TEST_DIR/logs"
    mkdir -p "$ACFS_LOG_DIR"
    export ACFS_LOG_LEVEL=0

    # Source dependencies
    source_lib "newproj_logging"
    init_logging

    # Source the detection module
    source_lib "newproj_detect"

    # Create temp project directory
    TEMP_PROJECT=$(create_temp_dir)
}

teardown() {
    common_teardown
}

# ============================================================
# Basic Detection Tests
# ============================================================

@test "detect_tech_stack returns empty for empty directory" {
    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ -z "$output" ]]
}

@test "detect_tech_stack returns nodejs for package.json" {
    echo '{"name":"test"}' > "$TEMP_PROJECT/package.json"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"nodejs"* ]]
}

@test "detect_tech_stack returns typescript when tsconfig.json present" {
    echo '{}' > "$TEMP_PROJECT/tsconfig.json"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"typescript"* ]]
}

@test "detect_tech_stack returns python for pyproject.toml" {
    echo '[project]' > "$TEMP_PROJECT/pyproject.toml"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"python"* ]]
}

@test "detect_tech_stack returns rust for Cargo.toml" {
    echo '[package]' > "$TEMP_PROJECT/Cargo.toml"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"rust"* ]]
}

@test "detect_tech_stack returns go for go.mod" {
    echo 'module test' > "$TEMP_PROJECT/go.mod"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"go"* ]]
}

@test "detect_tech_stack returns ruby for Gemfile" {
    echo 'source "https://rubygems.org"' > "$TEMP_PROJECT/Gemfile"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"ruby"* ]]
}

@test "detect_tech_stack returns java-maven for pom.xml" {
    echo '<project></project>' > "$TEMP_PROJECT/pom.xml"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"java-maven"* ]]
}

@test "detect_tech_stack returns java-gradle for build.gradle" {
    echo 'plugins {}' > "$TEMP_PROJECT/build.gradle"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"java-gradle"* ]]
}

@test "detect_tech_stack returns php for composer.json" {
    echo '{}' > "$TEMP_PROJECT/composer.json"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"php"* ]]
}

@test "detect_tech_stack returns elixir for mix.exs" {
    echo 'defmodule Test.MixProject do' > "$TEMP_PROJECT/mix.exs"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"elixir"* ]]
}

# ============================================================
# Framework Detection Tests
# ============================================================

@test "detect_tech_stack detects nextjs from .next directory" {
    mkdir "$TEMP_PROJECT/.next"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"nextjs"* ]]
}

@test "detect_tech_stack detects nextjs from next.config.js" {
    echo 'module.exports = {}' > "$TEMP_PROJECT/next.config.js"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"nextjs"* ]]
}

@test "detect_tech_stack detects nuxt from nuxt.config.ts" {
    echo 'export default {}' > "$TEMP_PROJECT/nuxt.config.ts"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"nuxt"* ]]
}

@test "detect_tech_stack detects svelte from svelte.config.js" {
    echo 'export default {}' > "$TEMP_PROJECT/svelte.config.js"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"svelte"* ]]
}

@test "detect_tech_stack detects astro from astro.config.mjs" {
    echo 'export default {}' > "$TEMP_PROJECT/astro.config.mjs"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"astro"* ]]
}

@test "detect_tech_stack detects vite from vite.config.ts" {
    echo 'export default {}' > "$TEMP_PROJECT/vite.config.ts"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"vite"* ]]
}

# ============================================================
# Build Tool Detection Tests
# ============================================================

@test "detect_tech_stack detects docker from Dockerfile" {
    echo 'FROM alpine' > "$TEMP_PROJECT/Dockerfile"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"docker"* ]]
}

@test "detect_tech_stack detects docker-compose from docker-compose.yml" {
    echo 'version: "3"' > "$TEMP_PROJECT/docker-compose.yml"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"docker-compose"* ]]
}

@test "detect_tech_stack detects docker-compose from compose.yaml" {
    echo 'version: "3"' > "$TEMP_PROJECT/compose.yaml"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"docker-compose"* ]]
}

@test "detect_tech_stack detects make from Makefile" {
    echo 'all:' > "$TEMP_PROJECT/Makefile"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"make"* ]]
}

@test "detect_tech_stack detects cmake from CMakeLists.txt" {
    echo 'cmake_minimum_required(VERSION 3.0)' > "$TEMP_PROJECT/CMakeLists.txt"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"cmake"* ]]
}

@test "detect_tech_stack detects terraform from main.tf" {
    echo 'resource "aws_instance" "example" {}' > "$TEMP_PROJECT/main.tf"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"terraform"* ]]
}

# ============================================================
# Multiple Stack Detection Tests
# ============================================================

@test "detect_tech_stack detects multiple stacks" {
    echo '{}' > "$TEMP_PROJECT/package.json"
    echo '[project]' > "$TEMP_PROJECT/pyproject.toml"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"nodejs"* ]]
    [[ "$output" == *"python"* ]]
}

@test "detect_tech_stack detects nodejs + typescript" {
    echo '{}' > "$TEMP_PROJECT/package.json"
    echo '{}' > "$TEMP_PROJECT/tsconfig.json"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"nodejs"* ]]
    [[ "$output" == *"typescript"* ]]
}

@test "detect_tech_stack detects nodejs + nextjs + typescript" {
    echo '{}' > "$TEMP_PROJECT/package.json"
    echo '{}' > "$TEMP_PROJECT/tsconfig.json"
    mkdir "$TEMP_PROJECT/.next"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"nodejs"* ]]
    [[ "$output" == *"typescript"* ]]
    [[ "$output" == *"nextjs"* ]]
}

# ============================================================
# Edge Case Tests
# ============================================================

@test "detect_tech_stack prefers pyproject.toml over requirements.txt" {
    echo '[project]' > "$TEMP_PROJECT/pyproject.toml"
    echo 'flask' > "$TEMP_PROJECT/requirements.txt"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"python"* ]]
    [[ "$output" != *"python-legacy"* ]]
}

@test "detect_tech_stack returns python-legacy for requirements.txt alone" {
    echo 'flask' > "$TEMP_PROJECT/requirements.txt"

    run detect_tech_stack "$TEMP_PROJECT"
    assert_success

    [[ "$output" == *"python-legacy"* ]]
}

@test "detect_tech_stack handles non-existent directory" {
    run detect_tech_stack "/nonexistent/path/12345"
    assert_failure
}

@test "detect_tech_stack handles current directory" {
    cd "$TEMP_PROJECT"
    echo '{}' > "package.json"

    run detect_tech_stack "."
    assert_success

    [[ "$output" == *"nodejs"* ]]
}
