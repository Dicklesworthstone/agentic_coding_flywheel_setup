#!/usr/bin/env bats

load '../test_helper'

setup() {
    common_setup
    
    unset TARGET_USER TARGET_HOME ACFS_BIN_DIR ACFS_STATE_FILE ACFS_HOME
    # A developer shell's nvm/XDG locations would otherwise point the nvm
    # probes at the real ~/.nvm instead of the per-test HOME.
    unset NVM_DIR XDG_CONFIG_HOME
    # Cargo cache/destination overrides belong to each isolated fixture.
    unset CARGO_TARGET_DIR CARGO_INSTALL_ROOT ACFS_SOURCE_REBUILD

    # update.sh logic relies on being sourced or executed
    # We source it.
    # It has a guard at the end `if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then main "$@"; fi`
    # When sourced by bats, this guard prevents main.
    
    # Mock environment for update.sh
    export HOME=$(create_temp_dir)
    export TARGET_HOME="$HOME"
    export UPDATE_LOG_DIR="$HOME/.acfs/logs/updates"
    
    source_lib "update"
    # update.sh looks for a .git checkout and falls back to
    # /data/projects/agentic_coding_flywheel_setup, so an exported test tree
    # (no .git) on a fleet host ran against that host's checkout instead.
    ACFS_REPO_ROOT="$PROJECT_ROOT"
    
    # Mock date
    stub_command "date" "2025-01-01"
}

teardown() {
    # A services test that fails before its own cleanup must not leave an
    # isolated tmux server running on the developer's machine.
    if [[ -n "${ACFS_SVC_TEST_SOCKET:-}" && -n "${ACFS_SVC_TEST_TMUX:-}" ]]; then
        "$ACFS_SVC_TEST_TMUX" -L "$ACFS_SVC_TEST_SOCKET" kill-server >/dev/null 2>&1 || true
        unset ACFS_SVC_TEST_SOCKET ACFS_SVC_TEST_TMUX
    fi
    common_teardown
}

write_update_refresh_checksums_fixture() {
    local output_file="$1"
    local mcp_sha="$2"
    local tool=""
    local tool_sha=""
    local index=1

    printf 'installers:\n' > "$output_file"
    while IFS= read -r tool; do
        if [[ "$tool" == "mcp_agent_mail" ]]; then
            tool_sha="$mcp_sha"
            printf '  %s:\n' "$tool" >> "$output_file"
            printf '    url: "https://raw.githubusercontent.com/Dicklesworthstone/mcp_agent_mail_rust/refs/heads/main/install.sh"\n' >> "$output_file"
            printf '    sha256: "%s"\n' "$tool_sha" >> "$output_file"
        else
            printf -v tool_sha '%064d' "$index"
            printf '  %s:\n' "$tool" >> "$output_file"
            printf '    url: "https://example.com/%s/install.sh"\n' "$tool" >> "$output_file"
            printf '    sha256: "%s"\n' "$tool_sha" >> "$output_file"
        fi
        index=$((index + 1))
    done < <(update_required_checksum_tools)
}

@test "update required checksum tools cover the security installer registry" {
    local actual=""
    local expected=""

    actual="$(update_required_checksum_tools | sort)"
    expected="$(bash -c 'source "$1"; printf "%s\n" "${!KNOWN_INSTALLERS[@]}" | sort' _ "$PROJECT_ROOT/scripts/lib/security.sh")"

    if [[ "$actual" != "$expected" ]]; then
        printf 'update_required_checksum_tools is out of sync with KNOWN_INSTALLERS\n' >&2
        printf 'Actual:\n%s\n' "$actual" >&2
        printf 'Expected:\n%s\n' "$expected" >&2
        return 1
    fi
}

@test "checksums metadata validation rejects missing current stack installer" {
    local checksum_file="$HOME/checksums-missing-rch.yaml"
    local tool=""
    local index=1
    local tool_sha=""

    printf 'installers:\n' > "$checksum_file"
    while IFS= read -r tool; do
        [[ "$tool" != "rch" ]] || continue
        printf -v tool_sha '%064d' "$index"
        printf '  %s:\n' "$tool" >> "$checksum_file"
        printf '    url: "https://example.com/%s/install.sh"\n' "$tool" >> "$checksum_file"
        printf '    sha256: "%s"\n' "$tool_sha" >> "$checksum_file"
        index=$((index + 1))
    done < <(update_required_checksum_tools)

    run update_checksums_file_has_required_metadata "$checksum_file"
    assert_failure
}

@test "get_version: detects bun" {
    mkdir -p "$HOME/.bun/bin"
    # Create stub script at location
    cat > "$HOME/.bun/bin/bun" <<EOF
#!/bin/bash
echo "1.0.0"
EOF
    chmod +x "$HOME/.bun/bin/bun"
    
    run get_version "bun"
    assert_output "1.0.0"
}

@test "get_version: detects rust" {
    mkdir -p "$HOME/.cargo/bin"
    cat > "$HOME/.cargo/bin/rustc" <<EOF
#!/bin/bash
echo "rustc 1.75.0 (hash)"
EOF
    chmod +x "$HOME/.cargo/bin/rustc"
    
    run get_version "rust"
    assert_output "1.75.0"
}

@test "get_version: detects source-built stack binaries in cargo bin" {
    mkdir -p "$HOME/.cargo/bin"
    cat > "$HOME/.cargo/bin/aadc" <<'EOF'
#!/bin/bash
echo "aadc 0.1.0"
EOF
    chmod +x "$HOME/.cargo/bin/aadc"

    cat > "$HOME/.cargo/bin/rust_proxy" <<'EOF'
#!/bin/bash
echo "rust_proxy 0.1.0"
EOF
    chmod +x "$HOME/.cargo/bin/rust_proxy"

    run get_version "aadc"
    assert_success
    assert_output "aadc 0.1.0"

    run get_version "rust_proxy"
    assert_success
    assert_output "rust_proxy 0.1.0"
}

@test "get_version: detects ntm via version subcommand" {
    mkdir -p "$HOME/.local/bin"
    cat > "$HOME/.local/bin/ntm" <<'EOF'
#!/bin/bash
case "${1:-}" in
  version)
    echo "ntm version 1.14.0"
    ;;
  --version)
    echo "Error: unknown flag: --version" >&2
    exit 1
    ;;
  *)
    exit 2
    ;;
esac
EOF
    chmod +x "$HOME/.local/bin/ntm"

    run get_version "ntm"
    assert_success
    assert_output "ntm version 1.14.0"
}

@test "get_version: prefers target runtime binaries when HOME differs" {
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER
    unset ACFS_BIN_DIR
    unset ACFS_STATE_FILE
    unset ACFS_HOME

    mkdir -p "$current_home/.bun/bin" "$current_home/.cargo/bin" "$current_home/.local/bin"
    mkdir -p "$target_home/.bun/bin" "$target_home/.cargo/bin" "$target_home/.local/bin"

    cat > "$current_home/.bun/bin/bun" <<'EOF'
#!/usr/bin/env bash
echo "0.9.0"
EOF
    chmod +x "$current_home/.bun/bin/bun"

    cat > "$target_home/.bun/bin/bun" <<'EOF'
#!/usr/bin/env bash
echo "1.3.12"
EOF
    chmod +x "$target_home/.bun/bin/bun"

    cat > "$current_home/.cargo/bin/rustc" <<'EOF'
#!/usr/bin/env bash
echo "rustc 1.70.0 (old)"
EOF
    chmod +x "$current_home/.cargo/bin/rustc"

    cat > "$target_home/.cargo/bin/rustc" <<'EOF'
#!/usr/bin/env bash
echo "rustc 1.88.0 (target)"
EOF
    chmod +x "$target_home/.cargo/bin/rustc"

    cat > "$current_home/.local/bin/uv" <<'EOF'
#!/usr/bin/env bash
echo "uv 0.10.0"
EOF
    chmod +x "$current_home/.local/bin/uv"

    cat > "$target_home/.local/bin/uv" <<'EOF'
#!/usr/bin/env bash
echo "uv 0.11.6"
EOF
    chmod +x "$target_home/.local/bin/uv"

    run get_version "bun"
    assert_success
    assert_output "1.3.12"

    run get_version "rust"
    assert_success
    assert_output "1.88.0"

    run get_version "uv"
    assert_success
    assert_output "0.11.6"
}

@test "get_version: handles unknown" {
    run get_version "nonexistent"
    assert_output "unknown"
}

@test "update_target_home: ignores slash TARGET_HOME and uses passwd resolution" {
    local resolved_home
    resolved_home="$(create_temp_dir)"

    export TARGET_HOME="/"
    export HOME="/"

    update_getent_passwd_entry() {
        if [[ "${1:-}" == "tester" ]]; then
            printf 'tester:x:1000:1000::%s:/bin/bash\n' "$resolved_home"
            return 0
        fi
        return 2
    }

    run update_target_home "tester"
    assert_success
    assert_output "$resolved_home"
}

@test "update_target_home: ignores stale TARGET_HOME and uses passwd resolution" {
    local resolved_home
    local stale_home
    resolved_home="$(create_temp_dir)"
    stale_home="$BATS_TEST_TMPDIR/stale-target-home"
    mkdir -p "$stale_home"

    export TARGET_HOME="$stale_home"
    export HOME="$stale_home"

    update_getent_passwd_entry() {
        if [[ "${1:-}" == "tester" ]]; then
            printf 'tester:x:1000:1000::%s:/bin/bash\n' "$resolved_home"
            return 0
        fi
        return 2
    }

    run update_target_home "tester"
    assert_success
    assert_output "$resolved_home"
}

@test "update_target_home: current HOME fallback cannot override explicit TARGET_HOME" {
    local current_home
    local target_home

    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export TARGET_USER="tester"
    export TARGET_HOME="$target_home"
    export HOME="$current_home"

    update_current_user() {
        printf 'tester\n'
    }

    update_getent_passwd_entry() {
        return 2
    }

    run update_target_home "tester"
    assert_success
    assert_output "$target_home"

    export TARGET_HOME="$current_home"
    run update_target_home "tester"
    assert_success
    assert_output "$current_home"
}

@test "update.sh: source-time HOME repair does not make stale TARGET_HOME explicit" {
    local current_user
    local current_home
    local stale_home

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    [[ -n "$current_user" ]] || fail "Unable to resolve current user"
    current_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    [[ -n "$current_home" && -d "$current_home" ]] || fail "Unable to resolve current user home"

    stale_home="$BATS_TEST_TMPDIR/stale-source-home"
    mkdir -p "$stale_home"

    run env TARGET_USER="$current_user" TARGET_HOME="$stale_home" HOME="$stale_home" bash -c 'source "$1"; printf "HOME=%s target=%s\n" "$HOME" "$(update_target_home "$TARGET_USER")"' _ "$PROJECT_ROOT/scripts/lib/update.sh"
    assert_success
    assert_output "HOME=$current_home target=$current_home"
}

@test "update.sh: source-time HOME repair prefers TARGET_USER passwd over stale TARGET_HOME" {
    local current_user
    local current_home
    local caller_home
    local stale_home

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    [[ -n "$current_user" ]] || fail "Unable to resolve current user"
    current_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    [[ -n "$current_home" && -d "$current_home" ]] || fail "Unable to resolve current user home"

    caller_home="$(create_temp_dir)"
    stale_home="$BATS_TEST_TMPDIR/stale-source-target-home"
    mkdir -p "$stale_home"

    run env TARGET_USER="$current_user" TARGET_HOME="$stale_home" HOME="$caller_home" bash -c 'source "$1"; printf "HOME=%s target=%s\n" "$HOME" "$(update_target_home "$TARGET_USER")"' _ "$PROJECT_ROOT/scripts/lib/update.sh"
    assert_success
    assert_output "HOME=$current_home target=$current_home"
}

@test "update.sh: source-time HOME repair fails closed for unresolved target with stale TARGET_HOME" {
    local stale_home
    stale_home="$(create_temp_dir)"

    run env TARGET_USER="missinguser" TARGET_HOME="$stale_home" HOME="$stale_home" bash -c 'source "$1"; printf "HOME=%s target=%s\n" "$HOME" "$(update_target_home "$TARGET_USER" 2>/dev/null || true)"' _ "$PROJECT_ROOT/scripts/lib/update.sh"
    assert_success
    assert_output "HOME=$stale_home target="
}

@test "update_target_home: rejects invalid fallback usernames" {
    export TARGET_HOME="/"
    export HOME="/"

    getent() {
        return 2
    }

    run update_target_home "../bad-user"
    assert_failure
}

@test "update_target_home: fails closed when valid user home is unresolved" {
    export TARGET_HOME="/"
    export HOME="/"

    update_getent_passwd_entry() {
        return 2
    }

    run update_target_home "missinguser"
    assert_failure
}

@test "update_target_home: fails closed for unresolved target with stale TARGET_HOME" {
    local stale_home
    stale_home="$(create_temp_dir)"

    export TARGET_USER="missinguser"
    export TARGET_HOME="$stale_home"
    export HOME="$stale_home"

    update_current_user() {
        printf 'calleruser\n'
    }

    update_getent_passwd_entry() {
        return 2
    }

    run update_target_home "missinguser"
    assert_failure
    assert_output ""
}

@test "update.sh: sources under set -u without HOME" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"

    run env -i PATH="/usr/bin:/bin" bash -c 'set -euo pipefail; source "$1"; printf "home=%s\nlog=%s\n" "${HOME:-}" "$UPDATE_LOG_DIR"' _ "$update"
    assert_success
    refute_output --partial "unbound variable"
    assert_output --partial ".acfs/logs/updates"

    run grep -F 'if [[ -n "${HOME:-}" ]]; then' "$update"
    assert_success
}

@test "install.sh: read-only module listing tolerates unset HOME" {
    run env -i PATH="/usr/bin:/bin" bash "$PROJECT_ROOT/install.sh" --list-modules
    assert_success
    refute_output --partial "unbound variable"
    assert_output --partial "base.filesystem"
}

@test "install.sh: ref flags reject empty equals-form values" {
    run env -i PATH="/usr/bin:/bin" bash "$PROJECT_ROOT/install.sh" --print-plan --ref=
    assert_failure
    assert_output --partial "--ref requires a ref"

    run env -i PATH="/usr/bin:/bin" bash "$PROJECT_ROOT/install.sh" --print-plan --checksums-ref=
    assert_failure
    assert_output --partial "--checksums-ref requires a ref"
}

@test "install.sh: ref flags reject unsafe git ref syntax" {
    run env -i PATH="/usr/bin:/bin" bash "$PROJECT_ROOT/install.sh" --print-plan "--ref=bad;touch"
    assert_failure
    assert_output --partial "--ref contains unsafe ref characters"

    run env -i PATH="/usr/bin:/bin" bash "$PROJECT_ROOT/install.sh" --print-plan "--checksums-ref=feature/../main"
    assert_failure
    assert_output --partial "--checksums-ref has invalid git ref syntax"

    run env -i PATH="/usr/bin:/bin" ACFS_REF="bad ref" bash "$PROJECT_ROOT/install.sh" --print-plan
    assert_failure
    assert_output --partial "ACFS_REF contains unsafe ref characters"
}

@test "install.sh: Ubuntu upgrade state override does not use RETURN trap" {
    local installer="$PROJECT_ROOT/install.sh"

    run bash -c 'sed -n "/^run_ubuntu_upgrade_phase()/,/^restore_previous_acfs_state_file()/p" "$1" | grep -F "trap "' _ "$installer"
    assert_failure

    run bash -c 'sed -n "/^run_ubuntu_upgrade_phase()/,/^restore_previous_acfs_state_file()/p" "$1" | grep -F "restore_previous_acfs_state_file \"\$had_state_file\" \"\$previous_state_file\"" | wc -l' _ "$installer"
    assert_success
    [[ "$output" -ge 10 ]] || fail "expected explicit ACFS_STATE_FILE restores in Ubuntu upgrade exits"
}

@test "install.sh: Supabase release installer does not use RETURN trap cleanup" {
    local installer="$PROJECT_ROOT/install.sh"

    run bash -c 'sed -n "/^install_supabase_cli_release()/,/^}/p" "$1" | grep -F "trap "' _ "$installer"
    assert_failure

    run bash -c 'sed -n "/^install_supabase_cli_release()/,/^}/p" "$1" | grep -F "cleanup_supabase_cli_release_temp \"\$tmp_dir\" \"\$tmp_tgz\" \"\$tmp_checksums\"" | wc -l' _ "$installer"
    assert_success
    [[ "$output" -ge 8 ]] || fail "expected explicit Supabase temp cleanup before every installer exit"
}

@test "update_has_nvm_node: requires executable node binary" {
    local node_bin="$HOME/.nvm/versions/node/v99.0.0/bin"

    mkdir -p "$node_bin"
    touch "$node_bin/node"

    run update_has_nvm_node
    assert_failure

    chmod +x "$node_bin/node"
    run update_has_nvm_node
    assert_success
}

@test "update_nvm_node_bin_dir: picks newest executable node binary" {
    local older_bin="$HOME/.nvm/versions/node/v20.11.1/bin"
    local newer_bin="$HOME/.nvm/versions/node/v99.0.0/bin"

    mkdir -p "$older_bin" "$newer_bin"
    cat > "$older_bin/node" <<'EOF'
#!/usr/bin/env bash
echo older node
EOF
    chmod +x "$older_bin/node"
    touch "$newer_bin/node"

    run update_nvm_node_bin_dir
    assert_success
    assert_output "$older_bin"

    chmod +x "$newer_bin/node"
    run update_nvm_node_bin_dir
    assert_success
    assert_output "$newer_bin"
}

@test "update_preferred_user_bin_dir: falls back to target home when HOME differs" {
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER
    unset ACFS_BIN_DIR
    unset ACFS_STATE_FILE
    unset ACFS_HOME

    run update_preferred_user_bin_dir
    assert_success
    assert_output "$target_home/.local/bin"
}

@test "update_preferred_user_bin_dir: ignores relative ACFS_BIN_DIR and falls back to target home" {
    local current_home
    local target_home
    local cwd
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    cwd="$(create_temp_dir)"

    mkdir -p "$cwd/relative/bin"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER
    export ACFS_BIN_DIR="relative/bin"
    unset ACFS_STATE_FILE
    unset ACFS_HOME

    pushd "$cwd" >/dev/null
    run update_preferred_user_bin_dir
    popd >/dev/null

    assert_success
    assert_output "$target_home/.local/bin"
}

@test "update_preferred_user_bin_dir: parses bin_dir from state without jq" {
    local current_home
    local target_home
    local state_file
    local sed_path
    local head_path
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    state_file="$BATS_TEST_TMPDIR/update-state.json"
    sed_path="$(command -v sed)"
    head_path="$(command -v head)"

    cat > "$state_file" <<EOF
{"bin_dir":"$target_home/custom-bin"}
EOF

    update_system_binary_path() {
        case "${1:-}" in
            sed) printf '%s\n' "$sed_path" ;;
            head) printf '%s\n' "$head_path" ;;
            *) return 1 ;;
        esac
    }

    export HOME="$current_home"
    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$target_home"
    export ACFS_STATE_FILE="$state_file"
    unset ACFS_BIN_DIR
    unset ACFS_HOME

    run update_preferred_user_bin_dir
    assert_success
    assert_output "$target_home/custom-bin"
}

@test "update_preferred_user_bin_dir: ignores PATH-poisoned jq" {
    local current_home
    local target_home
    local state_file
    local fake_path
    local marker
    local original_path="${PATH-}"
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    state_file="$BATS_TEST_TMPDIR/update-state-path-poisoned-jq.json"
    fake_path="$(create_temp_dir)"
    marker="$BATS_TEST_TMPDIR/update-fake-jq-used"

    cat > "$state_file" <<EOF
{"bin_dir":"$target_home/custom-bin"}
EOF
    cat > "$fake_path/jq" <<EOF
#!/usr/bin/env bash
: > "$marker"
printf '%s\n' "$target_home/poison-bin"
EOF
    chmod +x "$fake_path/jq"

    export HOME="$current_home"
    export PATH="$fake_path:/usr/bin:/bin"
    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$target_home"
    export ACFS_STATE_FILE="$state_file"
    unset ACFS_BIN_DIR
    unset ACFS_HOME

    run update_preferred_user_bin_dir
    PATH="${original_path:-/usr/bin:/bin}"
    assert_success
    assert_output "$target_home/custom-bin"
    [[ ! -e "$marker" ]] || fail "update_preferred_user_bin_dir used PATH-poisoned jq"
}

@test "update_preferred_user_bin_dir: clamps multiline state bin_dir" {
    local current_home
    local target_home
    local state_file
    local jq_candidate=""

    for jq_candidate in /usr/bin/jq /bin/jq /usr/local/bin/jq; do
        [[ -x "$jq_candidate" ]] && break
        jq_candidate=""
    done
    [[ -n "$jq_candidate" ]] || skip "system jq required"

    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    state_file="$BATS_TEST_TMPDIR/update-state-multiline-bin-dir.json"

    cat > "$state_file" <<EOF
{"bin_dir":"$target_home/custom-bin\n$target_home/poison-bin"}
EOF

    export HOME="$current_home"
    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$target_home"
    export ACFS_STATE_FILE="$state_file"
    unset ACFS_BIN_DIR
    unset ACFS_HOME

    run update_preferred_user_bin_dir
    assert_success
    assert_output "$target_home/custom-bin"
}

@test "update_preferred_user_bin_dir: does not fall back to current HOME for different unresolved target" {
    local current_home
    current_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"
    unset ACFS_BIN_DIR
    unset ACFS_STATE_FILE
    unset ACFS_HOME

    getent() {
        return 2
    }

    run update_preferred_user_bin_dir
    assert_failure
}

@test "update_default_user_bin_dir: does not fall back to current HOME for different unresolved target" {
    local current_home
    current_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"

    getent() {
        return 2
    }

    run update_default_user_bin_dir
    assert_failure
}

@test "update_binary_path: ignores current-shell-only PATH entries" {
    init_stub_dir

    local current_home
    local target_home
    local tool_name="acfs-test-update-tool"
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER
    unset ACFS_BIN_DIR
    unset ACFS_STATE_FILE
    unset ACFS_HOME
    mkdir -p "$target_home/.local/bin"

    cat > "$STUB_DIR/$tool_name" <<'EOF'
#!/usr/bin/env bash
echo "current-shell-only"
EOF
    chmod +x "$STUB_DIR/$tool_name"
    export PATH="$STUB_DIR:/usr/bin:/bin"

    run update_binary_path "$tool_name"
    assert_failure

    cat > "$target_home/.local/bin/$tool_name" <<'EOF'
#!/usr/bin/env bash
echo "target-home"
EOF
    chmod +x "$target_home/.local/bin/$tool_name"

    run update_binary_path "$tool_name"
    assert_success
    assert_output "$target_home/.local/bin/$tool_name"
}

@test "update_curl: ignores shell function curl" {
    local curl_marker="${BATS_TEST_TMPDIR}/update-curl-poison.marker"

    curl() {
        : > "$curl_marker"
        return 42
    }

    run update_curl "https://127.0.0.1:9/"

    assert_failure
    [[ "$status" -ne 42 ]]
    [[ "$status" -ne 127 ]]
    [[ ! -e "$curl_marker" ]]
}

@test "update_sha256_file: ignores shell function sha256sum" {
    local probe_file="${BATS_TEST_TMPDIR}/update-sha-probe"
    local expected

    printf '%s' "real-content" > "$probe_file"
    expected="$(update_sha256_file "$probe_file")"

    sha256sum() {
        printf 'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff  %s\n' "$1"
    }

    run update_sha256_file "$probe_file"

    assert_success
    assert_output "$expected"
    refute_output "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
}

@test "refresh_checksums: uses trusted update_curl helper" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"

    run grep -F "if update_curl \\" "$update"
    assert_success

    run grep -F 'if [[ "$fetched_valid" != "true" ]] && update_curl --connect-timeout 5 --max-time 30 -o "$tmp_checksums" "$raw_url" 2>/dev/null; then' "$update"
    assert_success

    run grep -F 'curl "${_refresh_curl_args[@]}" -o "$tmp_checksums"' "$update"
    assert_failure

    run grep -F 'CHECKSUMS_URL=' "$update"
    assert_failure
}

@test "refresh_checksums: ignores PATH-poisoned coreutils before security load" {
    local runtime_home
    local calls_file
    local checksums_file
    runtime_home="$(create_temp_dir)"
    calls_file="$BATS_TEST_TMPDIR/refresh-poisoned-coreutils-calls.log"
    checksums_file="$runtime_home/.acfs/checksums.yaml"

    mkdir -p "$runtime_home/.acfs"
    export HOME="$runtime_home"
    export TARGET_HOME="$runtime_home"
    unset TARGET_USER
    export ACFS_HOME="$runtime_home/.acfs"
    export ACFS_CHECKSUMS_REF="main"

    update_curl() {
        local output_file=""
        local url="${*: -1}"
        local i=1

        while [[ $i -le $# ]]; do
            if [[ "${!i}" == "-o" ]]; then
                local next=$((i + 1))
                output_file="${!next}"
                break
            fi
            ((i += 1))
        done

        printf '%s\n' "$url" >> "$calls_file"
        case "$url" in
            https://api.github.com/repos/*/contents/checksums.yaml?ref=main)
                write_update_refresh_checksums_fixture "$output_file" "4444444444444444444444444444444444444444444444444444444444444444"
                return 0
                ;;
            *)
                return 1
                ;;
        esac
    }

    date() { printf '%s\n' "poisoned-date"; return 90; }
    mkdir() { printf '%s\n' "poisoned-mkdir" >&2; return 91; }
    dirname() { printf '%s\n' "poisoned-dirname" >&2; return 92; }
    mktemp() { printf '%s\n' "poisoned-mktemp" >&2; return 93; }
    grep() { printf '%s\n' "poisoned-grep" >&2; return 94; }
    mv() { printf '%s\n' "poisoned-mv" >&2; return 95; }
    chmod() { printf '%s\n' "poisoned-chmod" >&2; return 96; }
    rm() { printf '%s\n' "poisoned-rm" >&2; return 97; }

    run refresh_checksums true
    unset -f date mkdir dirname mktemp grep mv chmod rm

    assert_success

    run grep -F 'api.github.com/repos/Dicklesworthstone/agentic_coding_flywheel_setup/contents/checksums.yaml?ref=main' "$calls_file"
    assert_success

    run grep -F '4444444444444444444444444444444444444444444444444444444444444444' "$checksums_file"
    assert_success
}

@test "refresh_checksums: prefers GitHub API over raw CDN" {
    local runtime_home
    local calls_file
    local checksums_file
    runtime_home="$(create_temp_dir)"
    calls_file="$BATS_TEST_TMPDIR/refresh-api-calls.log"
    checksums_file="$runtime_home/.acfs/checksums.yaml"

    mkdir -p "$runtime_home/.acfs"
    export HOME="$runtime_home"
    export TARGET_HOME="$runtime_home"
    unset TARGET_USER
    export ACFS_HOME="$runtime_home/.acfs"
    export ACFS_CHECKSUMS_REF="main"

    update_curl() {
        local output_file=""
        local url="${*: -1}"
        local i=1

        while [[ $i -le $# ]]; do
            if [[ "${!i}" == "-o" ]]; then
                local next=$((i + 1))
                output_file="${!next}"
                break
            fi
            ((i += 1))
        done

        printf '%s\n' "$url" >> "$calls_file"
        case "$url" in
            https://api.github.com/repos/*/contents/checksums.yaml?ref=main)
                write_update_refresh_checksums_fixture "$output_file" "2222222222222222222222222222222222222222222222222222222222222222"
                return 0
                ;;
            https://raw.githubusercontent.com/*)
                return 22
                ;;
            *)
                return 1
                ;;
        esac
    }

    run refresh_checksums true
    assert_success

    run grep -F 'api.github.com/repos/Dicklesworthstone/agentic_coding_flywheel_setup/contents/checksums.yaml?ref=main' "$calls_file"
    assert_success

    run grep -F 'raw.githubusercontent.com' "$calls_file"
    assert_failure

    run grep -F 'mcp_agent_mail_rust/refs/heads/main/install.sh' "$checksums_file"
    assert_success
}

@test "refresh_checksums: git-checkout install writes state cache, never the tracked file" {
    local runtime_home
    local checksums_file
    local cache_file
    runtime_home="$(create_temp_dir)"
    checksums_file="$runtime_home/.acfs/checksums.yaml"
    cache_file="$runtime_home/.local/state/acfs/checksums.remote.yaml"

    mkdir -p "$runtime_home/.acfs"
    export HOME="$runtime_home"
    export TARGET_HOME="$runtime_home"
    unset TARGET_USER XDG_STATE_HOME
    export ACFS_HOME="$runtime_home/.acfs"
    export ACFS_CHECKSUMS_REF="main"

    # Make the runtime ACFS home a git checkout with a tracked checksums.yaml
    printf 'installers: {}\n# tracked-sentinel\n' > "$checksums_file"
    git -C "$runtime_home/.acfs" init -q
    git -C "$runtime_home/.acfs" -c user.email=t@t -c user.name=t add checksums.yaml
    git -C "$runtime_home/.acfs" -c user.email=t@t -c user.name=t commit -qm init

    update_curl() {
        local output_file=""
        local url="${*: -1}"
        local i=1
        while [[ $i -le $# ]]; do
            if [[ "${!i}" == "-o" ]]; then
                local next=$((i + 1))
                output_file="${!next}"
                break
            fi
            ((i += 1))
        done
        case "$url" in
            https://api.github.com/repos/*/contents/checksums.yaml?ref=main)
                write_update_refresh_checksums_fixture "$output_file" "6666666666666666666666666666666666666666666666666666666666666666"
                return 0
                ;;
            *)
                return 1
                ;;
        esac
    }

    run refresh_checksums true
    assert_success

    # Tracked file untouched (work tree stays clean)
    run grep -F 'tracked-sentinel' "$checksums_file"
    assert_success
    run git -C "$runtime_home/.acfs" status --porcelain
    assert_output ""

    # Remote ledger landed in the state cache instead
    run grep -F '6666666666666666666666666666666666666666666666666666666666666666' "$cache_file"
    assert_success

    # Resolver prefers the fresh cache over the tracked file
    run update_resolve_checksums_file
    assert_output "$cache_file"
}

@test "refresh_checksums: cache-busts raw fallback when GitHub API fails" {
    local runtime_home
    local calls_file
    local checksums_file
    runtime_home="$(create_temp_dir)"
    calls_file="$BATS_TEST_TMPDIR/refresh-raw-calls.log"
    checksums_file="$runtime_home/.acfs/checksums.yaml"

    mkdir -p "$runtime_home/.acfs"
    export HOME="$runtime_home"
    export TARGET_HOME="$runtime_home"
    unset TARGET_USER
    export ACFS_HOME="$runtime_home/.acfs"
    export ACFS_CHECKSUMS_REF="feature/ref"

    update_curl() {
        local output_file=""
        local url="${*: -1}"
        local i=1

        while [[ $i -le $# ]]; do
            if [[ "${!i}" == "-o" ]]; then
                local next=$((i + 1))
                output_file="${!next}"
                break
            fi
            ((i += 1))
        done

        printf '%s\n' "$url" >> "$calls_file"
        case "$url" in
            https://api.github.com/*)
                return 22
                ;;
            https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/feature/ref/checksums.yaml?cb=*)
                write_update_refresh_checksums_fixture "$output_file" "3333333333333333333333333333333333333333333333333333333333333333"
                return 0
                ;;
            *)
                return 1
                ;;
        esac
    }

    run refresh_checksums true
    assert_success

    run grep -F 'api.github.com/repos/Dicklesworthstone/agentic_coding_flywheel_setup/contents/checksums.yaml?ref=feature/ref' "$calls_file"
    assert_success

    run grep -E 'raw.githubusercontent.com/.*/feature/ref/checksums.yaml\?cb=[0-9]+' "$calls_file"
    assert_success

    run grep -F '3333333333333333333333333333333333333333333333333333333333333333' "$checksums_file"
    assert_success
}

@test "refresh_checksums: falls back to raw CDN when GitHub API content is invalid" {
    local runtime_home
    local calls_file
    local checksums_file
    runtime_home="$(create_temp_dir)"
    calls_file="$BATS_TEST_TMPDIR/refresh-invalid-api-calls.log"
    checksums_file="$runtime_home/.acfs/checksums.yaml"

    mkdir -p "$runtime_home/.acfs"
    export HOME="$runtime_home"
    export TARGET_HOME="$runtime_home"
    unset TARGET_USER
    export ACFS_HOME="$runtime_home/.acfs"
    export ACFS_CHECKSUMS_REF="main"

    update_curl() {
        local output_file=""
        local url="${*: -1}"
        local i=1

        while [[ $i -le $# ]]; do
            if [[ "${!i}" == "-o" ]]; then
                local next=$((i + 1))
                output_file="${!next}"
                break
            fi
            ((i += 1))
        done

        printf '%s\n' "$url" >> "$calls_file"
        case "$url" in
            https://api.github.com/repos/*/contents/checksums.yaml?ref=main)
                printf '%s\n' '{"message":"not raw yaml"}' > "$output_file"
                return 0
                ;;
            https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/main/checksums.yaml?cb=*)
                write_update_refresh_checksums_fixture "$output_file" "5555555555555555555555555555555555555555555555555555555555555555"
                return 0
                ;;
            *)
                return 1
                ;;
        esac
    }

    run refresh_checksums true
    assert_success

    run grep -F 'api.github.com/repos/Dicklesworthstone/agentic_coding_flywheel_setup/contents/checksums.yaml?ref=main' "$calls_file"
    assert_success

    run grep -E 'raw.githubusercontent.com/.*/main/checksums.yaml\?cb=[0-9]+' "$calls_file"
    assert_success

    run grep -F '5555555555555555555555555555555555555555555555555555555555555555' "$checksums_file"
    assert_success
}

@test "refresh_checksums: refuses to replace cache with malformed installer metadata" {
    local runtime_home
    local calls_file
    local checksums_file
    runtime_home="$(create_temp_dir)"
    calls_file="$BATS_TEST_TMPDIR/refresh-malformed-calls.log"
    checksums_file="$runtime_home/.acfs/checksums.yaml"

    mkdir -p "$runtime_home/.acfs"
    printf '%s\n' "cached-good-checksums" > "$checksums_file"
    export HOME="$runtime_home"
    export TARGET_HOME="$runtime_home"
    unset TARGET_USER
    export ACFS_HOME="$runtime_home/.acfs"
    export ACFS_CHECKSUMS_REF="main"

    update_curl() {
        local output_file=""
        local url="${*: -1}"
        local i=1

        while [[ $i -le $# ]]; do
            if [[ "${!i}" == "-o" ]]; then
                local next=$((i + 1))
                output_file="${!next}"
                break
            fi
            ((i += 1))
        done

        printf '%s\n' "$url" >> "$calls_file"
        case "$url" in
            https://api.github.com/repos/*/contents/checksums.yaml?ref=main)
                cat > "$output_file" <<'EOF'
installers:
  mcp_agent_mail:
    url: "https://raw.githubusercontent.com/Dicklesworthstone/mcp_agent_mail_rust/refs/heads/main/install.sh"
    sha256: "not-a-sha"
EOF
                return 0
                ;;
            https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/main/checksums.yaml?cb=*)
                cat > "$output_file" <<'EOF'
installers:
  mcp_agent_mail:
    url: "https://raw.githubusercontent.com/Dicklesworthstone/mcp_agent_mail_rust/refs/heads/main/install.sh"
    sha256: "also-not-a-sha"
EOF
                return 0
                ;;
            *)
                return 1
                ;;
        esac
    }

    run refresh_checksums true
    assert_failure

    run grep -F 'api.github.com/repos/Dicklesworthstone/agentic_coding_flywheel_setup/contents/checksums.yaml?ref=main' "$calls_file"
    assert_success

    run grep -E 'raw.githubusercontent.com/.*/main/checksums.yaml\?cb=[0-9]+' "$calls_file"
    assert_success

    assert_equal "$(cat "$checksums_file")" "cached-good-checksums"
}

@test "legacy per-file refresh hash comparisons use trusted update_sha256_file helper" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"

    run grep -F 'repo_sec_hash=$(update_sha256_file "$repo_security" 2>/dev/null) || true' "$update"
    assert_success

    run grep -F 'installed_sec_hash=$(update_sha256_file "$installed_security" 2>/dev/null) || true' "$update"
    assert_success

    # Complete bootstrap handoffs no longer decide admission from one
    # updater hash. The retained per-file refresh helpers still use the
    # trusted resolver; full generation integrity has executable coverage.
    run grep -F 'sha256sum "$repo_security"' "$update"
    assert_failure

    run grep -F 'sha256sum "$installed_security"' "$update"
    assert_failure
}

@test "update_binary_path: ignores relative ACFS_BIN_DIR shim when target bin exists" {
    local current_home
    local target_home
    local cwd
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    cwd="$(create_temp_dir)"

    mkdir -p "$cwd/relative/bin" "$target_home/.local/bin"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER
    export ACFS_BIN_DIR="relative/bin"
    unset ACFS_STATE_FILE
    unset ACFS_HOME
    export PATH="/usr/bin:/bin"

    cat > "$cwd/relative/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "wrong-relative-gh"
EOF
    chmod +x "$cwd/relative/bin/gh"

    cat > "$target_home/.local/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "target-gh"
EOF
    chmod +x "$target_home/.local/bin/gh"

    pushd "$cwd" >/dev/null
    run update_binary_path "gh"
    popd >/dev/null

    assert_success
    assert_output "$target_home/.local/bin/gh"
}

@test "update_binary_path: finds target gcloud in google-cloud-sdk bin" {
    init_stub_dir

    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER
    unset ACFS_BIN_DIR
    unset ACFS_STATE_FILE
    unset ACFS_HOME
    mkdir -p "$target_home/google-cloud-sdk/bin"

    cat > "$STUB_DIR/gcloud" <<'EOF'
#!/usr/bin/env bash
echo "current-shell-gcloud"
EOF
    chmod +x "$STUB_DIR/gcloud"
    export PATH="$STUB_DIR:/usr/bin:/bin"

    cat > "$target_home/google-cloud-sdk/bin/gcloud" <<'EOF'
#!/usr/bin/env bash
echo "target-gcloud"
EOF
    chmod +x "$target_home/google-cloud-sdk/bin/gcloud"

    run update_binary_path "gcloud"
    assert_success
    assert_output "$target_home/google-cloud-sdk/bin/gcloud"
}

@test "update_binary_path: does not fall back to current HOME for different unresolved target" {
    local current_home
    current_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"
    unset ACFS_BIN_DIR
    unset ACFS_STATE_FILE
    unset ACFS_HOME
    mkdir -p "$current_home/.local/bin"

    getent() {
        return 2
    }

    cat > "$current_home/.local/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "wrong-home-gh"
EOF
    chmod +x "$current_home/.local/bin/gh"

    run update_binary_path "gh"
    assert_failure
}

@test "update_tool_binary_path: prefers target atuin over current HOME" {
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER
    unset ACFS_BIN_DIR
    unset ACFS_STATE_FILE
    unset ACFS_HOME
    mkdir -p "$current_home/.atuin/bin" "$target_home/.atuin/bin"

    cat > "$current_home/.atuin/bin/atuin" <<'EOF'
#!/usr/bin/env bash
echo "current-home"
EOF
    chmod +x "$current_home/.atuin/bin/atuin"

    cat > "$target_home/.atuin/bin/atuin" <<'EOF'
#!/usr/bin/env bash
echo "target-home"
EOF
    chmod +x "$target_home/.atuin/bin/atuin"

    run update_tool_binary_path "atuin"
    assert_success
    assert_output "$target_home/.atuin/bin/atuin"
}

@test "update_tool_binary_path: does not fall back to current HOME atuin for different unresolved target" {
    local current_home
    current_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"
    unset ACFS_BIN_DIR
    unset ACFS_STATE_FILE
    unset ACFS_HOME
    mkdir -p "$current_home/.atuin/bin"

    getent() {
        return 2
    }

    cat > "$current_home/.atuin/bin/atuin" <<'EOF'
#!/usr/bin/env bash
echo "wrong-home-atuin"
EOF
    chmod +x "$current_home/.atuin/bin/atuin"

    run update_tool_binary_path "atuin"
    assert_failure
}

@test "capture_version: tracks changes" {
    mkdir -p "$HOME/.bun/bin"
    
    # Before
    cat > "$HOME/.bun/bin/bun" <<EOF
#!/bin/bash
echo "1.0.0"
EOF
    chmod +x "$HOME/.bun/bin/bun"
    
    capture_version_before "bun"
    assert_equal "${VERSION_BEFORE[bun]}" "1.0.0"
    
    # After (update)
    cat > "$HOME/.bun/bin/bun" <<EOF
#!/bin/bash
echo "1.0.1"
EOF
    chmod +x "$HOME/.bun/bin/bun"
    
    capture_version_after "bun"
    assert_equal "${VERSION_AFTER[bun]}" "1.0.1"
}

@test "update_cargo_tools: preserves native freshness unless force is requested" {
    mkdir -p "$HOME/.cargo/bin"
    
    # Mock cargo
    local log_file="$HOME/cargo.log"
    cat > "$HOME/.cargo/bin/cargo" <<EOF
#!/bin/bash
echo "\$@" >> "$log_file"
EOF
    chmod +x "$HOME/.cargo/bin/cargo"
    
    # Mock existing tools so update_cargo_tools attempts update
    # ast-grep needs to exist in PATH or .cargo/bin
    touch "$HOME/.cargo/bin/ast-grep"
    chmod +x "$HOME/.cargo/bin/ast-grep"
    
    # Mock get_version for ast-grep
    # We need ast-grep in PATH for get_version
    export PATH="$HOME/.cargo/bin:$PATH"
    cat > "$HOME/.cargo/bin/ast-grep" <<EOF
#!/bin/bash
echo "0.1.0"
EOF
    chmod +x "$HOME/.cargo/bin/ast-grep"
    
    # Run update
    UPDATE_RUNTIME=true
    run update_cargo_tools
    assert_success
    
    # Healthy installed tools retain Cargo's unchanged-package check and a
    # persistent target directory rather than rebuilding with every update.
    run cat "$log_file"
    assert_output --partial "install ast-grep --locked"
    assert_output --partial "--target-dir $HOME/.cache/acfs/cargo-targets/ast-grep"
    refute_output --partial "--force"

    FORCE_MODE=true
    run update_cargo_tools
    assert_success
    run cat "$log_file"
    assert_output --partial "--force"
}

@test "update.sh: runtime resolver gates avoid inherited PATH leaks" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"

    run grep -F 'cargo_bin="$(update_rust_binary_path cargo 2>/dev/null || true)"' "$update"
    assert_success

    run grep -F 'bun_bin="$(update_binary_path bun 2>/dev/null || true)"' "$update"
    assert_success

    run grep -F 'rustup_bin="$(update_rust_binary_path rustup 2>/dev/null || true)"' "$update"
    assert_success

    run grep -F 'uv_bin="$(update_binary_path uv 2>/dev/null || true)"' "$update"
    assert_success

    run grep -F 'if [[ ! -e "$registry_binary" && ! -L "$registry_binary" ]] && ! update_binary_exists "$binary_name"; then' "$update"
    assert_success

    # meta_skill's pinned installer verifies a release archive and never builds
    # from source, so Linux ARM64 is not refused up front (v0.2.3 ships one).
    run grep -F 'meta_skill has no checksum-anchored Linux ARM64 install source' "$update"
    assert_failure

    run grep -F 'cargo install --git https://github.com/Dicklesworthstone/meta_skill' "$update"
    assert_failure

    run grep -F 'run_cmd "Update $tool" update_run_cargo_registry_install "$tool" "$binary_name" "$cargo_bin"' "$update"
    assert_success

    run grep -F 'run_cmd "Update $tool" "$cargo_bin" install "$tool" --locked --force' "$update"
    assert_failure

    run grep -F 'bun_runtime_home="$(update_runtime_shell_home 2>/dev/null || true)"' "$update"
    assert_success

    run grep -F 'if output=$(update_run_bounded_in_target_context "$bun_bin" install -g --trust "$pkg" 2>&1); then' "$update"
    assert_success

    run grep -F 'output=$("$bun_bin" install -g --trust "$pkg" 2>&1)' "$update"
    assert_failure

    run grep -F 'run_cmd "Antigravity CLI" update_native_tool_and_verify "$agy_bin" "${UPDATE_CMD_TIMEOUT:-1800}" update' "$update"
    assert_success

    run grep -F 'run_cmd_bun_with_retry "Wrangler (Cloudflare)" update_bun_cloud_package "$bun_bin" wrangler@latest' "$update"
    assert_success

    run grep -F 'run_cmd_bun_with_retry "Vercel CLI" update_bun_cloud_package "$bun_bin" vercel@latest' "$update"
    assert_success

    run grep -F 'run_cmd_bun_with_retry "Gemini CLI" update_run_in_target_context "" "$bun_bin" install -g --trust @google/gemini-cli@latest' "$update"
    assert_failure

    run grep -F 'run_cmd_bun_with_retry "Wrangler (Cloudflare)" "$bun_bin" install -g --trust wrangler@latest' "$update"
    assert_failure

    run grep -F 'run_cmd_bun_with_retry "Vercel CLI" "$bun_bin" install -g --trust vercel@latest' "$update"
    assert_failure

    run grep -F 'update_run_verified_installer_or_existing_on_transient "Meta Skill" ms ms ms --easy-mode || true' "$update"
    assert_success

    run grep -F 'update_run_verified_installer_or_existing_on_transient "CASS Memory" cm cm cm --easy-mode --verify || true' "$update"
    assert_success

    run grep -F 'update_run_verified_installer_or_existing_on_transient "DCG" dcg dcg dcg --easy-mode || true' "$update"
    assert_success

    run grep -F 'run_cmd "Meta Skill" update_run_verified_installer ms --easy-mode' "$update"
    assert_failure

    run grep -F 'run_cmd "CASS Memory" update_run_verified_installer cm --easy-mode --verify' "$update"
    assert_failure

    run grep -F 'run_cmd "DCG" update_run_verified_installer dcg --easy-mode' "$update"
    assert_failure

    run grep -F 'run_cmd "Supabase CLI" update_run_in_target_context "ACFS_PRIMARY_BIN_DIR=$supabase_primary_bin" bash -c "$(supabase_release_update_script)"' "$update"
    assert_success

    run grep -F 'run_cmd "Supabase CLI" env "ACFS_PRIMARY_BIN_DIR=$supabase_primary_bin" bash -c "$(supabase_release_update_script)"' "$update"
    assert_failure

    # AADC already uses its reviewed release adapter; the former unpinned
    # Cargo route must not return while source-tool maintenance evolves.
    run grep -F 'run_cmd "AADC" update_run_aadc_installer' "$update"
    assert_success

    run grep -F 'run_cmd "AADC" update_run_cargo_git_source_install https://github.com/Dicklesworthstone/aadc.git aadc' "$update"
    assert_failure

    run grep -F 'run_cmd "Rust Proxy" update_run_cargo_git_source_install https://github.com/Dicklesworthstone/rust_proxy.git rust_proxy' "$update"
    assert_success

    run grep -F 'run_cmd "AADC" bash -c' "$update"
    assert_failure

    run grep -F 'run_cmd "Rust Proxy" bash -c' "$update"
    assert_failure

    run grep -F 'run_cmd "DCG Hook" update_run_maintenance_in_target_context hook "$dcg_bin" install --force' "$update"
    assert_success

    run grep -F 'update_run_verified_installer_or_existing_on_transient "NTM" ntm ntm ntm' "$update"
    assert_success

    run grep -F 'update_run_verified_installer_or_existing_on_transient "Meta Skill" ms ms ms --easy-mode' "$update"
    assert_success

    run grep -F '"$target_home/.atuin/bin/atuin"' "$update"
    assert_success

    run grep -F '$HOME/.bun/bin/bun' "$update"
    assert_failure

    run grep -F 'command -v "$binary_name"' "$update"
    assert_failure
}

@test "supabase release updater uses trusted curl and SHA helpers" {
    local script=""

    script="$(supabase_release_update_script)"

    [[ "$script" == *"supabase_system_binary_path() {"* ]]
    [[ "$script" == *'SUPABASE_CURL_BIN="$(supabase_system_binary_path curl 2>/dev/null || true)"'* ]]
    [[ "$script" == *'supabase_curl -o "$tmp_tgz"'* ]]
    [[ "$script" == *'supabase_curl -o "$tmp_checksums"'* ]]
    [[ "$script" == *'actual_sha="$(supabase_sha256_file "$tmp_tgz")"'* ]]
    [[ "$script" != *'command -v curl'* ]]
    [[ "$script" != *'sha256sum "$tmp_tgz"'* ]]
    [[ "$script" != *'shasum -a 256 "$tmp_tgz"'* ]]
}

setup_jfp_stack_selection() {
    local module="${1:-stack.jeffreysprompts}"
    source_lib "state"
    mkdir -p "$HOME/.acfs" "$HOME/.local/bin"
    jq -n --arg module "$module" '
        {mode:"safe",module_selection:{schema_version:1,selected_modules:[$module]}}
    ' > "$HOME/.acfs/state.json"
    state_load_module_selection "$HOME/.acfs/state.json"
    state_validate_module_selection_catalog_file "$PROJECT_ROOT/scripts/generated/manifest_index.sh"
    UPDATE_MODULE_SELECTION_READY=true
    UPDATE_DISTRO_FAMILY=ubuntu
    UPDATE_STACK=true
    UPDATE_LOG_FILE="$HOME/update.log"
    QUIET=true VERBOSE=false DRY_RUN=false FORCE_MODE=false
    ABORT_ON_FAILURE=false
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    # This dispatcher fixture substitutes the verified download/install
    # boundary; selection, holds, binary lookup and run_cmd remain real.
    update_require_security() { return 0; }
    update_run_verified_installer() { printf '%s\n' "$*" >> "$HOME/installer-calls"; }
}

@test "update_stack JFP: selected missing tool is repaired by force without adding other tools" {
    setup_jfp_stack_selection
    FORCE_MODE=true
    run update_stack
    assert_success
    [[ -f "$HOME/installer-calls" ]]
    [[ "$(cat "$HOME/installer-calls")" == jfp ]]
}

@test "update_stack JFP: ordinary missing tool reports how to repair it" {
    setup_jfp_stack_selection
    run update_stack
    assert_success
    [[ ! -e "$HOME/installer-calls" ]]
    grep -F 'JeffreysPrompts' "$UPDATE_LOG_FILE"
    grep -F 'not installed (use --force to install)' "$UPDATE_LOG_FILE"
}

@test "update_stack JFP: existing selected tool keeps its ordinary update path" {
    setup_jfp_stack_selection
    printf '#!/bin/bash\nexit 0\n' > "$HOME/.local/bin/jfp"
    chmod +x "$HOME/.local/bin/jfp"
    run update_stack
    assert_success
    [[ "$(cat "$HOME/installer-calls")" == jfp ]]
}

@test "update_stack JFP: force preserves omission even when the binary exists" {
    setup_jfp_stack_selection stack.beads_rust
    FORCE_MODE=true
    printf '#!/bin/bash\nexit 0\n' > "$HOME/.local/bin/jfp"
    chmod +x "$HOME/.local/bin/jfp"
    run update_stack
    assert_success
    [[ "$(cat "$HOME/installer-calls")" == br ]]
}

@test "update_stack JFP: force honors a hold before repairing a missing tool" {
    setup_jfp_stack_selection
    write_active_hold jfp
    FORCE_MODE=true
    update_stack
    [[ ! -e "$HOME/installer-calls" ]]
    [[ "$HELD_COUNT" == 1 ]]
    grep -F 'henry' "$UPDATE_LOG_FILE"
}

@test "update_stack JFP: forced preview reports the selected repair without executing it" {
    setup_jfp_stack_selection
    FORCE_MODE=true DRY_RUN=true
    run update_stack
    assert_success
    [[ ! -e "$HOME/installer-calls" ]]
    grep -F 'dry-run: update_run_verified_installer jfp' "$UPDATE_LOG_FILE"
}

@test "update_stack continues after Meta Skill retry exhaustion" {
    update_ensure_minisign() { return 0; }  # the minisign gate (#375) has its own tests
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    UPDATE_STACK=true
    ABORT_ON_FAILURE=false
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    declare -gA KNOWN_INSTALLERS=([mcp_agent_mail]="https://example.test/install-am.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "abc123"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_run_logged_passthrough() { return 0; }
    update_source_stack_lib() { return 1; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_binary_exists() { return 1; }
    update_run_verified_installer() {
        case "${1:-}" in
            ms)
                printf '%s\n' "download failed: rate limit exceeded" >&2
                return 7
                ;;
            apr)
                : > "$HOME/apr-ran"
                return 0
                ;;
            *)
                return 0
                ;;
        esac
    }
    update_run_verified_installer_with_env() { return 0; }
    update_run_slb_verified_install() { return 0; }
    update_run_fsfs_installer() { return 0; }

    run update_stack
    assert_success
    assert_output --partial "[fail] Meta Skill"
    [[ -f "$HOME/apr-ran" ]]
}

@test "update_stack records MCP Agent Mail target-home failure and continues" {
    # main validates scope before dispatch. Inject the per-tool home failure
    # afterward so this still exercises continuation past an Agent Mail error.
    update_load_module_selection
    update_ensure_minisign() { return 0; }  # the minisign gate (#375) has its own tests
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    UPDATE_STACK=true
    ABORT_ON_FAILURE=false
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    declare -gA KNOWN_INSTALLERS=([mcp_agent_mail]="https://example.test/install-am.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "abc123"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_target_user() { printf '%s\n' "missinguser"; }
    update_target_home() { return 1; }
    update_run_logged_passthrough() {
        : > "$HOME/mcp-agent-mail-installer-ran"
        return 0
    }
    update_source_stack_lib() { return 0; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_binary_exists() { return 1; }
    update_run_verified_installer() {
        case "${1:-}" in
            apr)
                : > "$HOME/apr-ran"
                ;;
        esac
        return 0
    }
    update_run_verified_installer_or_existing_on_transient() { return 0; }
    update_run_verified_installer_with_env() { return 0; }
    update_run_slb_verified_install() { return 0; }
    update_run_fsfs_installer() { return 0; }

    run update_stack
    assert_success
    assert_output --partial "[fail] MCP Agent Mail"
    [[ ! -f "$HOME/mcp-agent-mail-installer-ran" ]]
    [[ -f "$HOME/apr-ran" ]]
}

@test "update_stack skips upstream MCP Agent Mail setup and owns service readiness" {
    update_ensure_minisign() { return 0; }  # the minisign gate (#375) has its own tests
    local mode_file="$HOME/mcp-agent-mail-installer-mode"

    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    UPDATE_STACK=true
    ABORT_ON_FAILURE=false
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    declare -gA KNOWN_INSTALLERS=([mcp_agent_mail]="https://example.test/install-am.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "abc123"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_run_logged_passthrough() {
        printf '%s\n' "$*" > "$HOME/mcp-agent-mail-passthrough.args"
        stat -c '%a' "${7:-}" > "$mode_file"
        return 0
    }
    update_source_stack_lib() { return 0; }
    _stack_repair_agent_mail_cli_symlink() { return 0; }
    _stack_configure_agent_mail_service() { return 0; }
    _stack_wait_for_agent_mail_health() { return 0; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_binary_exists() { return 1; }
    update_run_verified_installer() { return 0; }
    update_run_verified_installer_with_env() { return 0; }
    update_run_slb_verified_install() { return 0; }
    update_run_fsfs_installer() { return 0; }

    run update_stack
    assert_success
    local passthrough_args
    passthrough_args="$(cat "$HOME/mcp-agent-mail-passthrough.args")"
    [[ "$passthrough_args" == update_run_in_target_context* ]]
    [[ "$passthrough_args" == *"AM_INSTALL_SKIP_MCP_SETUP=1"* ]]
    [[ "$passthrough_args" == *"AM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1"* ]]
    # Ubuntu 26.04 installs GNU timeout as gnutimeout; its plain timeout is uutils.
    [[ "$passthrough_args" =~ \ /usr/bin/(gnu)?timeout\ --signal=KILL\ [1-9][0-9]*\  ]]
    [[ "$passthrough_args" == *"/bash "* ]]
    [[ "$(cat "$mode_file")" == "755" ]]
}

# Shared fixture for the MCP Agent Mail hold/minisign tests: every stack step
# other than Agent Mail is stubbed out, and Agent Mail's download/service
# steps drop marker files so the tests can prove they never ran.
_setup_stack_agent_mail_gate_fixture() {
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    UPDATE_STACK=true
    ABORT_ON_FAILURE=false
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0
    HELD_COUNT=0
    UPDATE_HELD_TOOLS=()
    UPDATE_MINISIGN_STATUS=""

    declare -gA KNOWN_INSTALLERS=([mcp_agent_mail]="https://example.test/install-am.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "abc123"; }
    verify_checksum() {
        : > "$HOME/mcp-agent-mail-downloaded"
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_run_logged_passthrough() {
        : > "$HOME/mcp-agent-mail-installer-ran"
        return 0
    }
    update_source_stack_lib() { return 0; }
    _stack_repair_agent_mail_cli_symlink() { return 0; }
    _stack_configure_agent_mail_service() {
        : > "$HOME/mcp-agent-mail-service-refreshed"
        return 0
    }
    _stack_wait_for_agent_mail_health() { return 0; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_binary_exists() { return 1; }
    update_run_verified_installer() {
        case "${1:-}" in
            apr) : > "$HOME/apr-ran" ;;
            caam) : > "$HOME/caam-ran" ;;
        esac
        return 0
    }
    update_run_verified_installer_or_existing_on_transient() { return 0; }
    update_run_verified_installer_with_target_tmpdir_or_existing_on_transient() { return 0; }
    update_run_verified_installer_with_env() { return 0; }
    update_run_slb_verified_install() { return 0; }
    update_run_fsfs_installer() { return 0; }
}

@test "update_stack honors an active MCP Agent Mail hold before any download or service action (#377)" {
    _setup_stack_agent_mail_gate_fixture
    update_ensure_minisign() { return 0; }
    update_tool_hold_details() {
        UPDATE_LAST_HOLD_DETAILS=""
        UPDATE_LAST_HOLD_TOOL=""
        if [[ "${1:-}" == "mcp_agent_mail" ]]; then
            UPDATE_LAST_HOLD_DETAILS="version current, owner ops, reason 'stale pin', expires 2099-01-01"
            UPDATE_LAST_HOLD_TOOL="mcp_agent_mail"
            return 0
        fi
        return 1
    }

    # Call directly (not via `run`) so the counters mutated by update_stack
    # are visible to the assertions.
    update_stack > "$HOME/stack.out" 2>&1 || true
    local output
    output="$(cat "$HOME/stack.out")"

    [[ ! -f "$HOME/mcp-agent-mail-downloaded" ]]
    [[ ! -f "$HOME/mcp-agent-mail-installer-ran" ]]
    [[ ! -f "$HOME/mcp-agent-mail-service-refreshed" ]]
    [[ -f "$HOME/apr-ran" ]]
    [[ -f "$HOME/caam-ran" ]]
    grep -qF "[skip] MCP Agent Mail - HELD: version current, owner ops, reason 'stale pin', expires 2099-01-01" "$UPDATE_LOG_FILE"
    [[ "$output" != *"[fail] MCP Agent Mail"* ]]
    [[ "$output" != *"[fail] CAAM"* ]]
    [[ "$HELD_COUNT" -eq 1 ]]
    [[ "${UPDATE_HELD_TOOLS[*]}" == "mcp_agent_mail" ]]
}

@test "update_stack fails MCP Agent Mail and CAAM loudly when minisign is missing and cannot be installed (#375)" {
    _setup_stack_agent_mail_gate_fixture
    update_tool_hold_details() { UPDATE_LAST_HOLD_DETAILS=""; UPDATE_LAST_HOLD_TOOL=""; return 1; }
    update_system_binary_path() {
        [[ "${1:-}" != minisign ]] || return 1
        _update_early_system_binary_path "$@"
    }
    update_sudo_prefix() { return 1; }

    run update_stack
    assert_success
    assert_output --partial "[fail] MCP Agent Mail"
    assert_output --partial "[fail] CAAM"
    assert_output --partial "minisign is required to verify release signatures but is not installed"
    assert_output --partial "install -y minisign"
    [[ ! -f "$HOME/mcp-agent-mail-downloaded" ]]
    [[ ! -f "$HOME/mcp-agent-mail-installer-ran" ]]
    [[ ! -f "$HOME/caam-ran" ]]
    [[ -f "$HOME/apr-ran" ]]
}

@test "update_stack installs minisign through the package manager before the Agent Mail installer runs (#375)" {
    _setup_stack_agent_mail_gate_fixture
    update_tool_hold_details() { UPDATE_LAST_HOLD_DETAILS=""; UPDATE_LAST_HOLD_TOOL=""; return 1; }
    # minisign "appears" in /usr/bin only after the stubbed package install;
    # every other lookup keeps the real system-path behavior.
    update_system_binary_path() {
        local candidate=""
        if [[ "${1:-}" == "minisign" ]]; then
            [[ -f "$HOME/minisign-installed" ]] || return 1
            printf '%s\n' "/usr/bin/minisign"
            return 0
        fi
        for candidate in "/usr/bin/$1" "/bin/$1" "/usr/sbin/$1" "/sbin/$1"; do
            [[ -x "$candidate" ]] || continue
            printf '%s\n' "$candidate"
            return 0
        done
        return 1
    }
    update_sudo_prefix() { local -n _ref="$1"; _ref=(); return 0; }
    stub_command "apt-get" ""
    run_cmd_sudo_with_retry_status() {
        printf '%s\n' "$*" > "$HOME/minisign-install.args"
        : > "$HOME/minisign-installed"
        return 0
    }

    run update_stack
    assert_success
    [[ -f "$HOME/minisign-install.args" ]]
    grep -q "install -y minisign" "$HOME/minisign-install.args"
    [[ -f "$HOME/mcp-agent-mail-downloaded" ]]
    [[ -f "$HOME/mcp-agent-mail-installer-ran" ]]
    [[ -f "$HOME/caam-ran" ]]
    grep -qF "Success: MCP Agent Mail" "$UPDATE_LOG_FILE"
    run grep -qF "[fail] MCP Agent Mail" "$UPDATE_LOG_FILE"
    assert_failure
}

@test "update_stack runs CASS through target tmpdir fallback and continues on failure" {
    update_ensure_minisign() { return 0; }  # the minisign gate (#375) has its own tests
    local calls_file="$HOME/verified-installer-calls"

    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    UPDATE_STACK=true
    ABORT_ON_FAILURE=false
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    declare -gA KNOWN_INSTALLERS=([mcp_agent_mail]="https://example.test/install-am.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "abc123"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_run_logged_passthrough() { return 0; }
    update_source_stack_lib() { return 0; }
    _stack_repair_agent_mail_cli_symlink() { return 0; }
    _stack_configure_agent_mail_service() { return 0; }
    _stack_wait_for_agent_mail_health() { return 0; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_binary_exists() { return 1; }
    update_run_verified_installer() {
        printf 'plain:%s\n' "$*" >> "$calls_file"
        return 0
    }
    update_run_verified_installer_with_env() {
        printf 'env:%s\n' "$*" >> "$calls_file"
        return 0
    }
    update_run_verified_installer_with_target_tmpdir_or_existing_on_transient() {
        printf 'tmp-existing:%s\n' "$*" >> "$calls_file"
        return 1
    }
    update_run_verified_installer_or_existing_on_transient() {
        printf 'existing:%s\n' "$*" >> "$calls_file"
        return 1
    }
    update_run_slb_verified_install() { return 0; }
    update_run_fsfs_installer() { return 0; }

    run update_stack
    assert_success
    run grep -Fx "tmp-existing:CASS cass cass cass --easy-mode --verify" "$calls_file"
    assert_success
    run grep -Fx "existing:CASS Memory cm cm cm --easy-mode --verify" "$calls_file"
    assert_success
    run grep -Fx "plain:cm --easy-mode --verify" "$calls_file"
    assert_failure
    run grep -Fx "plain:cass --easy-mode --verify" "$calls_file"
    assert_failure
}

# remote_compilation_helper#93: RCH_SKIP_SKILL=1 must reach the rch installer
# as an explicit env assignment (sudo drops the caller's environment when the
# installer runs for another user), and nothing changes when it is unset or
# not "1".
@test "update_stack forwards RCH_SKIP_SKILL=1 to the rch installer only when set to 1" {
    update_ensure_minisign() { return 0; }  # the minisign gate (#375) has its own tests
    local calls_file="$HOME/verified-installer-calls"
    local value=""

    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    UPDATE_STACK=true
    ABORT_ON_FAILURE=false
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    declare -gA KNOWN_INSTALLERS=([mcp_agent_mail]="https://example.test/install-am.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "abc123"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_run_logged_passthrough() { return 0; }
    update_source_stack_lib() { return 1; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_binary_exists() { return 1; }
    update_run_verified_installer() {
        printf 'plain:%s\n' "$*" >> "$calls_file"
        return 0
    }
    update_run_verified_installer_with_env() {
        printf 'env:%s\n' "$*" >> "$calls_file"
        return 0
    }
    update_run_verified_installer_with_target_tmpdir_or_existing_on_transient() { return 0; }
    update_run_verified_installer_or_existing_on_transient() { return 0; }
    update_run_slb_verified_install() { return 0; }
    update_run_fsfs_installer() { return 0; }

    export RCH_SKIP_SKILL=1
    run update_stack
    assert_success
    run grep -Fx "env:rch RCH_SKIP_SKILL=1 --easy-mode" "$calls_file"
    assert_success
    run grep -Fx "plain:rch --easy-mode" "$calls_file"
    assert_failure

    for value in "" 0 true; do
        : > "$calls_file"
        if [[ -n "$value" ]]; then export RCH_SKIP_SKILL="$value"; else unset RCH_SKIP_SKILL; fi
        run update_stack
        assert_success
        run grep -Fx "plain:rch --easy-mode" "$calls_file"
        assert_success
        run grep -F "RCH_SKIP_SKILL" "$calls_file"
        assert_failure
    done
    unset RCH_SKIP_SKILL
}

@test "update_stack honors abort-on-failure for MCP Agent Mail target-home failure" {
    # Preserve the validated scope before simulating loss of home resolution
    # inside the selected tool, as in the normal main-to-dispatch lifecycle.
    update_load_module_selection
    update_ensure_minisign() { return 0; }  # the minisign gate (#375) has its own tests
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    UPDATE_STACK=true
    ABORT_ON_FAILURE=true
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    declare -gA KNOWN_INSTALLERS=([mcp_agent_mail]="https://example.test/install-am.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "abc123"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_target_user() { printf '%s\n' "missinguser"; }
    update_target_home() { return 1; }
    update_run_logged_passthrough() {
        : > "$HOME/mcp-agent-mail-installer-ran"
        return 0
    }
    update_source_stack_lib() { return 0; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_binary_exists() { return 1; }
    update_run_verified_installer() {
        case "${1:-}" in
            apr)
                : > "$HOME/apr-ran"
                ;;
        esac
        return 0
    }
    # NTM and its launch policy come first; keep them out of the way so the run
    # reaches the Agent Mail failure under test.
    update_run_verified_installer_or_existing_on_transient() { return 0; }
    # shellcheck disable=SC2329  # update_stack calls it
    update_configure_ntm_policy() { return 0; }
    update_run_verified_installer_with_env() { return 0; }
    update_run_slb_verified_install() { return 0; }
    update_run_fsfs_installer() { return 0; }

    run update_stack
    assert_failure
    assert_output --partial "[fail] MCP Agent Mail"
    assert_output --partial "Aborting due to failure (--abort-on-failure)"
    [[ ! -f "$HOME/mcp-agent-mail-installer-ran" ]]
    [[ ! -f "$HOME/apr-ran" ]]
}

@test "update_stack honors abort-on-failure for MCP Agent Mail installer failure" {
    update_ensure_minisign() { return 0; }  # the minisign gate (#375) has its own tests
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    UPDATE_STACK=true
    ABORT_ON_FAILURE=true
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    declare -gA KNOWN_INSTALLERS=([mcp_agent_mail]="https://example.test/install-am.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "abc123"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_run_logged_passthrough() {
        : > "$HOME/mcp-agent-mail-installer-ran"
        return 17
    }
    update_source_stack_lib() { return 0; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_binary_exists() { return 1; }
    update_run_verified_installer() {
        case "${1:-}" in
            apr)
                : > "$HOME/apr-ran"
                ;;
        esac
        return 0
    }
    # NTM and its launch policy come first; keep them out of the way so the run
    # reaches the Agent Mail installer failure under test.
    update_run_verified_installer_or_existing_on_transient() { return 0; }
    update_configure_ntm_policy() { return 0; }
    update_run_verified_installer_with_env() { return 0; }
    update_run_slb_verified_install() { return 0; }
    update_run_fsfs_installer() { return 0; }

    run update_stack

    assert_failure
    assert_output --partial "[fail] MCP Agent Mail"
    assert_output --partial "installer failed"
    assert_output --partial "Aborting due to failure (--abort-on-failure)"
    [[ -f "$HOME/mcp-agent-mail-installer-ran" ]]
    [[ ! -f "$HOME/apr-ran" ]]
}

@test "incomplete bootstrap preserves dirty tracked files even when they match upstream history" {
    local temp_root
    local seed_repo
    local origin_repo
    local work_repo
    local intermediate_commit
    local local_head
    local remote_head

    temp_root="$(create_temp_dir)"
    seed_repo="$temp_root/seed"
    origin_repo="$temp_root/origin.git"
    work_repo="$temp_root/work"

    mkdir -p "$seed_repo/scripts/lib"
    git -C "$seed_repo" init -b main >/dev/null
    git -C "$seed_repo" config user.email test@example.invalid
    git -C "$seed_repo" config user.name "ACFS Test"
    printf "base-update\n" > "$seed_repo/scripts/lib/update.sh"
    git -C "$seed_repo" add scripts/lib/update.sh
    git -C "$seed_repo" commit -m base >/dev/null

    git clone --bare "$seed_repo" "$origin_repo" >/dev/null 2>&1
    git clone "$origin_repo" "$work_repo" >/dev/null 2>&1
    git -C "$seed_repo" remote add origin "$origin_repo"

    printf "intermediate-update\n" > "$seed_repo/scripts/lib/update.sh"
    git -C "$seed_repo" add scripts/lib/update.sh
    git -C "$seed_repo" commit -m intermediate >/dev/null
    intermediate_commit="$(git -C "$seed_repo" rev-parse HEAD)"
    git -C "$seed_repo" push origin main >/dev/null 2>&1

    printf "final-update\n" > "$seed_repo/scripts/lib/update.sh"
    git -C "$seed_repo" add scripts/lib/update.sh
    git -C "$seed_repo" commit -m final >/dev/null
    git -C "$seed_repo" push origin main >/dev/null 2>&1

    git -C "$work_repo" fetch origin main >/dev/null 2>&1
    git -C "$work_repo" show "$intermediate_commit:scripts/lib/update.sh" > "$work_repo/scripts/lib/update.sh"

    ACFS_REPO_ROOT="$work_repo"
    ACFS_HOME="$HOME/.acfs"
    mkdir -p "$ACFS_HOME/scripts/lib"
    printf "previous-update\n" > "$ACFS_HOME/scripts/lib/update.sh"
    UPDATE_LOG_FILE="/dev/null"
    UPDATE_SELF=true
    ACFS_SELF_UPDATE_DONE=false
    DRY_RUN=false
    ACFS_VERSION_DISPLAY="vtest"
    NO_COLOR=1
    RED="" GREEN="" YELLOW="" CYAN="" BOLD="" DIM="" NC=""

    log_item() { printf "%s|%s|%s\n" "$1" "$2" "${3:-}"; }
    is_expected_acfs_origin_url() { [[ "$1" == "$origin_repo" ]]; }
    update_target_home() { printf "%s\n" "$HOME"; }
    sync_acfs_deployed() { : > "$HOME/unexpected-deployment"; return 90; }
    sync_acfs_global_wrapper() { : > "$HOME/unexpected-wrapper"; return 91; }

    local_head="$(git -C "$work_repo" rev-parse HEAD)"
    remote_head="$(git -C "$work_repo" rev-parse origin/main)"

    run update_acfs_self
    assert_failure
    assert_output --partial "missing or nonregular Git source: scripts/generated/internal_checksums.sh"

    [[ "$(git -C "$work_repo" rev-parse HEAD)" == "$local_head" ]]
    [[ "$local_head" != "$remote_head" ]]
    [[ "$(cat "$work_repo/scripts/lib/update.sh")" == "intermediate-update" ]]
    [[ -n "$(git -C "$work_repo" status --porcelain --untracked-files=no)" ]]
    [[ "$(cat "$ACFS_HOME/scripts/lib/update.sh")" == previous-update ]]
    [[ ! -e "$ACFS_HOME/.update-runtime/current" ]]
    [[ ! -e "$HOME/unexpected-deployment" ]]
    [[ ! -e "$HOME/unexpected-wrapper" ]]
}

@test "self-update leaves a copy of ACFS outside its own folder alone and names the option" {
    ACFS_REPO_ROOT="$(create_temp_dir)"
    printf "local-bytes\n" > "$ACFS_REPO_ROOT/VERSION"
    UPDATE_LOG_FILE="/dev/null"
    UPDATE_SELF=true
    ACFS_SELF_UPDATE_DONE=false
    BOOTSTRAP_SELF_UPDATE=false
    DRY_RUN=false

    log_item() { printf "%s|%s|%s\n" "$1" "$2" "${3:-}"; }

    run update_acfs_self
    assert_success
    assert_output --partial "skip|ACFS self-update|"
    assert_output --partial "$ACFS_REPO_ROOT is not a complete Git checkout"
    assert_output --partial "run once: acfs update --bootstrap-self-update"
    [[ ! -e "$ACFS_REPO_ROOT/.git" ]]
    [[ "$(cat "$ACFS_REPO_ROOT/VERSION")" == "local-bytes" ]]
}

@test "self-update preserves incomplete-bootstrap files without explicit opt-in" {
    local temp_root
    local seed_repo
    local origin_repo
    local work_repo

    temp_root="$(create_temp_dir)"
    seed_repo="$temp_root/seed"
    origin_repo="$temp_root/origin.git"
    work_repo="$temp_root/work"

    mkdir -p "$seed_repo" "$work_repo"
    git -C "$seed_repo" init -b main >/dev/null
    git -C "$seed_repo" config user.email test@example.invalid
    git -C "$seed_repo" config user.name "ACFS Test"
    printf "remote-bytes\n" > "$seed_repo/colliding-file"
    git -C "$seed_repo" add colliding-file
    git -C "$seed_repo" commit -m base >/dev/null
    git clone --bare "$seed_repo" "$origin_repo" >/dev/null 2>&1

    git -C "$work_repo" init -b main >/dev/null
    git -C "$work_repo" remote add origin "$origin_repo"
    printf "local-bytes\n" > "$work_repo/colliding-file"

    ACFS_REPO_ROOT="$work_repo"
    UPDATE_LOG_FILE="/dev/null"
    UPDATE_SELF=true
    ACFS_SELF_UPDATE_DONE=false
    BOOTSTRAP_SELF_UPDATE=false
    DRY_RUN=false
    NO_COLOR=1
    RED="" GREEN="" YELLOW="" CYAN="" BOLD="" DIM="" NC=""

    is_expected_acfs_origin_url() { [[ "$1" == "$origin_repo" ]]; }
    log_item() { printf "%s|%s|%s\n" "$1" "$2" "${3:-}"; }

    run update_acfs_self
    assert_success
    assert_output --partial "skip|ACFS self-update|$work_repo is not a complete Git checkout"
    assert_output --partial "run once: acfs update --bootstrap-self-update"
    [[ "$(cat "$work_repo/colliding-file")" == "local-bytes" ]]

    run git -C "$work_repo" rev-parse HEAD
    assert_failure
}

@test "explicit bootstrap opt-in does not publish an incomplete runtime" {
    local temp_root
    local seed_repo
    local origin_repo
    local work_repo

    temp_root="$(create_temp_dir)"
    seed_repo="$temp_root/seed"
    origin_repo="$temp_root/origin.git"
    work_repo="$temp_root/work"

    mkdir -p "$seed_repo" "$work_repo"
    git -C "$seed_repo" init -b main >/dev/null
    git -C "$seed_repo" config user.email test@example.invalid
    git -C "$seed_repo" config user.name "ACFS Test"
    printf "remote-bytes\n" > "$seed_repo/colliding-file"
    git -C "$seed_repo" add colliding-file
    git -C "$seed_repo" commit -m base >/dev/null
    git clone --bare "$seed_repo" "$origin_repo" >/dev/null 2>&1

    git -C "$work_repo" init -b main >/dev/null
    git -C "$work_repo" remote add origin "$origin_repo"
    printf "local-bytes\n" > "$work_repo/colliding-file"

    ACFS_REPO_ROOT="$work_repo"
    UPDATE_LOG_FILE="/dev/null"
    UPDATE_SELF=true
    ACFS_SELF_UPDATE_DONE=false
    BOOTSTRAP_SELF_UPDATE=true
    DRY_RUN=false
    ACFS_VERSION_DISPLAY="vtest"
    NO_COLOR=1
    RED="" GREEN="" YELLOW="" CYAN="" BOLD="" DIM="" NC=""

    is_expected_acfs_origin_url() { [[ "$1" == "$origin_repo" ]]; }
    update_target_home() { printf "%s\n" "$HOME"; }
    sync_acfs_deployed() { : > "$HOME/unexpected-deployment"; return 90; }
    log_item() { printf "%s|%s|%s\n" "$1" "$2" "${3:-}"; }

    run update_acfs_self
    assert_failure
    assert_output --partial "missing or nonregular Git source: scripts/generated/internal_checksums.sh"
    [[ "$(cat "$work_repo/colliding-file")" == "local-bytes" ]]
    [[ ! -e "$HOME/.acfs/.update-runtime/current" ]]
    [[ ! -e "$HOME/unexpected-deployment" ]]

    run git -C "$work_repo" rev-parse --verify HEAD
    assert_failure
}

@test "apt_lock_is_held: uses plain fuser when accessible" {
    init_stub_dir
    local lockfile="$HOME/dpkg.lock"
    local fuser_log="$HOME/fuser.log"
    : > "$lockfile"

    cat > "$STUB_DIR/fuser" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$fuser_log"
exit 0
EOF
    chmod +x "$STUB_DIR/fuser"

    update_system_binary_path() {
        case "${1:-}" in
            fuser) printf '%s\n' "$STUB_DIR/fuser" ;;
            *) command -v -- "${1:-}" 2>/dev/null || return 1 ;;
        esac
    }

    run apt_lock_is_held "$lockfile"
    assert_success

    run cat "$fuser_log"
    assert_output --partial "$lockfile"
}

@test "apt_lock_is_held: falls back to sudo -n without prompting" {
    init_stub_dir
    local lockfile="$HOME/dpkg.lock"
    local sudo_log="$HOME/sudo.log"
    : > "$lockfile"

    cat > "$STUB_DIR/fuser" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$STUB_DIR/fuser"

    cat > "$STUB_DIR/sudo" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$sudo_log"
if [[ "\$1" == "-n" ]]; then
  exit 0
fi
exit 1
EOF
    chmod +x "$STUB_DIR/sudo"

    update_system_binary_path() {
        case "${1:-}" in
            fuser) printf '%s\n' "$STUB_DIR/fuser" ;;
            sudo) printf '%s\n' "$STUB_DIR/sudo" ;;
            *) command -v -- "${1:-}" 2>/dev/null || return 1 ;;
        esac
    }

    run apt_lock_is_held "$lockfile"
    assert_success

    run cat "$sudo_log"
    assert_output --partial "-n $STUB_DIR/fuser $lockfile"
}

@test "update root helpers use resolved noninteractive sudo" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"

    run grep -F 'sudo_bin="$(get_sudo 2>/dev/null || true)"' "$update"
    assert_success
    run grep -F '_sudo_prefix_ref=("$sudo_bin" -n "$env_bin" "PATH=$UPDATE_PRIVILEGED_PATH")' "$update"
    assert_success
    run grep -F 'run_cmd "$desc" "${sudo_cmd[@]}" "$@"' "$update"
    assert_success
    run grep -F 'run_cmd_with_retry_status "$desc" "${sudo_cmd[@]}" "$@"' "$update"
    assert_success
    run grep -F 'run_cmd_attempt_with_retry "$desc" "${sudo_cmd[@]}" "$@"' "$update"
    assert_success
    run grep -F '"${sudo_cmd[@]}" "${_apt_env[@]}" apt-get update -qq' "$update"
    assert_success
    run grep -F '"${sudo_cmd[@]}" chmod -x "$apt_hook"' "$update"
    assert_success
    run grep -F '"${sudo_cmd[@]}" env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 dpkg --configure -a' "$update"
    assert_success
}

@test "update privileged command discovery excludes caller and locally managed paths" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"
    local resolver_body

    [[ "$(sed -n '1p' "$update")" == '#!/bin/bash' ]]
    resolver_body="$(declare -f update_system_binary_path)"
    [[ "$resolver_body" == *'/usr/bin/$name'* ]]
    [[ "$resolver_body" == *'/usr/sbin/$name'* ]]
    [[ "$resolver_body" != *'/usr/local/bin/$name'* ]]
    [[ "$resolver_body" != *'/usr/local/sbin/$name'* ]]
    [[ "$resolver_body" != *'command -v'* ]]
}

@test "update root PATH setup keeps target-user bins out of privileged execution" {
    [[ "$EUID" -eq 0 ]] || skip "root-only PATH invariant"

    local poisoned_home="$BATS_TEST_TMPDIR/target-home"
    mkdir -p "$poisoned_home/.local/bin"
    HOME="$poisoned_home"
    ACFS_BIN_DIR="$poisoned_home/.local/bin"
    PATH="$poisoned_home/.local/bin:/usr/bin:/bin"

    ensure_path

    [[ "$PATH" == "$UPDATE_PRIVILEGED_PATH" ]]
    [[ "$PATH" != *"$poisoned_home"* ]]
}

@test "wait_for_apt_lock: uses trusted fuser resolver instead of caller PATH" {
    init_stub_dir
    local empty_path="$HOME/empty-path"
    local log_file="$HOME/update.log"
    local old_path="$PATH"
    mkdir -p "$empty_path"
    : > "$log_file"

    QUIET=true
    DIM=""
    NC=""

    update_system_binary_path() {
        case "${1:-}" in
            fuser) printf '%s\n' "$STUB_DIR/fuser" ;;
            *) return 1 ;;
        esac
    }

    apt_lock_is_held() {
        return 1
    }

    apt_lock_holder_details() {
        return 1
    }

    log_to_file() {
        printf '%s\n' "$*" >> "$log_file"
    }

    log_item() {
        :
    }

    PATH="$empty_path"
    run wait_for_apt_lock 1
    PATH="$old_path"

    assert_success
    run grep -F "fuser not available" "$log_file"
    assert_failure
}

@test "fix_apt_issues: fails when interrupted dpkg repair fails" {
    init_stub_dir
    export PATH="$STUB_DIR:$PATH"
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0

    cat > "$STUB_DIR/ls" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  /var/lib/dpkg/updates/*) exit 0 ;;
  *) exit 1 ;;
esac
EOF
    chmod +x "$STUB_DIR/ls"

    cat > "$STUB_DIR/dpkg" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  --configure)
    echo "dpkg repair failed" >&2
    exit 27
    ;;
  -l)
    exit 0
    ;;
esac
exit 0
EOF
    chmod +x "$STUB_DIR/dpkg"

    update_sudo_prefix() {
        local -n _sudo_prefix_ref="$1"
        _sudo_prefix_ref=()
    }

    run fix_apt_issues

    assert_failure
    assert_output --partial "[fail] dpkg repair"
    assert_output --partial "dpkg --configure -a failed (exit 27)"
    run grep -F "dpkg output: dpkg repair failed" "$UPDATE_LOG_FILE"
    assert_success
}

@test "fix_apt_issues: fails when broken dependency repair fails" {
    init_stub_dir
    export PATH="$STUB_DIR:$PATH"
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0

    cat > "$STUB_DIR/dpkg" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  -l)
    exit 0
    ;;
esac
exit 0
EOF
    chmod +x "$STUB_DIR/dpkg"

    cat > "$STUB_DIR/apt-get" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  check)
    echo "broken dependencies" >&2
    exit 1
    ;;
  -f)
    echo "fix install failed" >&2
    exit 42
    ;;
esac
exit 0
EOF
    chmod +x "$STUB_DIR/apt-get"

    update_sudo_prefix() {
        local -n _sudo_prefix_ref="$1"
        _sudo_prefix_ref=()
    }

    run fix_apt_issues

    assert_failure
    assert_output --partial "[fail] apt repair"
    assert_output --partial "apt-get -f install failed (exit 42)"
    run grep -F "apt-get -f output: fix install failed" "$UPDATE_LOG_FILE"
    assert_success
}

@test "update_prepare_apt_for_installers: a tool's own apt-get waits for the package lock" {
    [[ -d /etc/apt/apt.conf.d ]] || skip "needs apt"
    [[ ! -e /etc/apt/apt.conf.d/50-acfs-lock-timeout ]] || skip "ACFS already set up apt here"
    DRY_RUN=false
    UPDATE_LOG_FILE="$HOME/update.log"
    # Stands in for sudo: keeps the lock setting, and leaves this machine alone.
    fixture_root() {
        if [[ "$*" == "tee /etc/apt/apt.conf.d/50-acfs-lock-timeout" ]]; then
            cat > "$HOME/lock-timeout.conf"
        fi
    }
    update_sudo_prefix() {
        local -n prefix="$1"
        prefix=(fixture_root)
    }

    update_prepare_apt_for_installers

    # apt itself reads the file, so a typo in the option name fails here.
    run env APT_CONFIG="$HOME/lock-timeout.conf" apt-config dump DPkg::Lock::Timeout
    assert_success
    assert_output 'DPkg::Lock::Timeout "600";'
}

@test "update_apt: skips apt update and upgrade when repair fails" {
    init_stub_dir
    export PATH="$STUB_DIR:$PATH"
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    UPDATE_APT=true
    ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0

    cat > "$STUB_DIR/apt-get" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$HOME/apt-get-called"
exit 0
EOF
    chmod +x "$STUB_DIR/apt-get"

    update_prepare_apt_for_installers() { :; }
    check_apt_lock() { return 0; }
    fix_apt_issues() {
        update_finish_cmd_fail "apt repair" "synthetic repair failure"
        return 1
    }
    check_reboot_required() {
        : > "$HOME/reboot-check-called"
    }

    run update_apt

    assert_success
    assert_output --partial "[fail] apt repair"
    [[ ! -f "$HOME/apt-get-called" ]]
    [[ ! -f "$HOME/reboot-check-called" ]]
}

setup_apt_transaction_fixture() {
    init_stub_dir
    export PATH="$STUB_DIR:$PATH"
    export APT_TRACE="$HOME/apt.trace"
    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_APT=true
    DRY_RUN=false
    QUIET=true
    UPDATE_LOG_FILE="$HOME/update.log"
    update_prepare_apt_for_installers() { :; }
    check_apt_lock() { return 0; }
    fix_apt_issues() { return 0; }
    check_reboot_required() { :; }
    update_sudo_prefix() {
        local -n prefix="$1"
        prefix=()
    }
    cat > "$STUB_DIR/apt" <<'EOF'
#!/usr/bin/env bash
echo inventory >> "$APT_TRACE"
printf '%s\n' 'Listing...' "${INVENTORY_ROW:-}"
exit "${INVENTORY_RC:-0}"
EOF
    cat > "$STUB_DIR/apt-get" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$APT_TRACE"
case "$1" in
    update) exit "${REFRESH_RC:-0}" ;;
    upgrade)
        if [[ " $* " == *" --fix-missing "* ]]; then exit "${FALLBACK_RC:-0}"; fi
        exit "${UPGRADE_RC:-0}"
        ;;
    autoremove) exit 0 ;;
    *) exit 2 ;;
esac
EOF
    chmod +x "$STUB_DIR/apt" "$STUB_DIR/apt-get"
}

@test "update_apt: a failed refresh stops inventory, upgrade and autoremove" {
    setup_apt_transaction_fixture
    export REFRESH_RC=100
    update_apt
    [[ "$FAIL_COUNT" == 1 ]]
    [[ "$(wc -l < "$APT_TRACE")" -eq 1 ]]
    grep -q '^update ' "$APT_TRACE"
}

@test "update_apt: failed inventory is a failure even if apt printed package rows" {
    setup_apt_transaction_fixture
    export INVENTORY_RC=100 INVENTORY_ROW='partial/stable 2 amd64 [upgradable from: 1]'
    update_apt
    [[ "$FAIL_COUNT" == 1 ]]
    [[ "$(tail -n 1 "$APT_TRACE")" == inventory ]]
    grep -Fq 'could not list upgradable packages' "$UPDATE_LOG_FILE"
}

@test "update_apt: a successful empty inventory permits cleanup" {
    setup_apt_transaction_fixture
    update_apt
    [[ "$FAIL_COUNT" == 0 ]]
    [[ "$(tail -n 1 "$APT_TRACE")" == 'autoremove -y' ]]
    grep -Fq 'all packages up to date' "$UPDATE_LOG_FILE"
}

@test "update_apt: autoremove waits for a successful fallback upgrade" {
    setup_apt_transaction_fixture
    export INVENTORY_ROW='one/stable 2 amd64 [upgradable from: 1]'
    export UPGRADE_RC=100 FALLBACK_RC=100
    update_apt
    [[ "$FAIL_COUNT" == 1 ]]
    [[ "$(tail -n 1 "$APT_TRACE")" == 'upgrade -y --fix-missing '* ]]
    export FALLBACK_RC=0
    FAIL_COUNT=0
    update_apt
    [[ "$FAIL_COUNT" == 0 ]]
    [[ "$(tail -n 1 "$APT_TRACE")" == 'autoremove -y' ]]
}

@test "update_require_security: sources repo-local scripts/lib/security.sh" {
    local repo_root
    local marker_file

    repo_root="$(create_temp_dir)"
    marker_file="$repo_root/security-sourced.marker"

    mkdir -p "$repo_root/scripts/lib"
    cat > "$repo_root/scripts/lib/security.sh" <<EOF
#!/usr/bin/env bash
load_checksums() {
    : > "$marker_file"
    return 0
}
EOF
    chmod +x "$repo_root/scripts/lib/security.sh"

    export ACFS_BIN_DIR="$repo_root/missing-bin"
    export ACFS_HOME="$repo_root/missing-home"
    export ACFS_REPO_ROOT="$repo_root"
    export CHECKSUMS_LOCAL="$repo_root/checksums.yaml"
    UPDATE_SECURITY_READY=false

    refresh_checksums() {
        return 0
    }

    run update_require_security
    assert_success
    [[ -f "$marker_file" ]]
}

@test "update_require_security: reconciles stale installer URLs from checksums.yaml" {
    local runtime_home
    local rust_url
    local python_url
    local expected_sha
    runtime_home="$(create_temp_dir)"
    rust_url="https://raw.githubusercontent.com/Dicklesworthstone/mcp_agent_mail_rust/refs/heads/main/install.sh"
    python_url="https://raw.githubusercontent.com/Dicklesworthstone/mcp_agent_mail/main/install.sh"
    expected_sha="2222222222222222222222222222222222222222222222222222222222222222"

    mkdir -p "$runtime_home/.local/bin" "$runtime_home/.acfs"

    cat > "$runtime_home/.local/bin/security.sh" <<EOF
#!/usr/bin/env bash
declare -gA KNOWN_INSTALLERS=([mcp_agent_mail]="$python_url")
declare -gA LOADED_CHECKSUMS=()

load_checksums() {
    local file="\${CHECKSUMS_FILE:-}"
    local line=""
    LOADED_CHECKSUMS=()

    [[ -r "\$file" ]] || return 1
    while IFS= read -r line || [[ -n "\$line" ]]; do
        if [[ "\$line" == *sha256:* ]]; then
            local sha="\${line#*sha256:}"
            sha="\${sha//\\"/}"
            sha="\${sha//[[:space:]]/}"
            LOADED_CHECKSUMS[mcp_agent_mail]="\${sha,,}"
            return 0
        fi
    done < "\$file"

    return 1
}

get_checksum() {
    printf '%s\\n' "\${LOADED_CHECKSUMS[\$1]:-}"
}
EOF
    chmod +x "$runtime_home/.local/bin/security.sh"

    cat > "$runtime_home/.acfs/checksums.yaml" <<EOF
installers:
  mcp_agent_mail:
    url: "$rust_url"
    sha256: "$expected_sha"
EOF

    export HOME="$runtime_home"
    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$runtime_home"
    export TEST_UPDATE_TARGET_HOME="$runtime_home"
    export ACFS_BIN_DIR="$runtime_home/.local/bin"
    export ACFS_HOME="$runtime_home/.acfs"
    export UPDATE_LOG_FILE="$runtime_home/update.log"
    unset ACFS_REPO_ROOT
    UPDATE_SECURITY_READY=false

    refresh_checksums() {
        return 0
    }

    update_getent_passwd_entry() {
        if [[ "${1:-}" == "acfstestuser" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$TEST_UPDATE_TARGET_HOME"
            return 0
        fi
        return 1
    }

    update_require_security

    [[ "${KNOWN_INSTALLERS[mcp_agent_mail]}" == "$rust_url" ]]
    [[ "$(get_checksum mcp_agent_mail)" == "$expected_sha" ]]
}

@test "update_sync_known_installer_urls_from_checksums: ignores non-associative installer maps" {
    local checksums_file
    checksums_file="$HOME/checksums.yaml"

    cat > "$checksums_file" <<'EOF'
installers:
  mcp_agent_mail:
    url: "https://raw.githubusercontent.com/Dicklesworthstone/mcp_agent_mail_rust/refs/heads/main/install.sh"
    sha256: "2222222222222222222222222222222222222222222222222222222222222222"
EOF

    declare -ga KNOWN_INSTALLERS=()

    run update_sync_known_installer_urls_from_checksums "$checksums_file"
    assert_success

    run declare -p KNOWN_INSTALLERS
    assert_success
    assert_output --partial "declare -a"
}

@test "update_sync_known_installer_urls_from_checksums: accepts quoted and unquoted urls" {
    local checksums_file
    checksums_file="$HOME/checksums.yaml"

    cat > "$checksums_file" <<'EOF'
installers:
  double_quoted:
    url: "https://example.com/double.sh"
    sha256: "2222222222222222222222222222222222222222222222222222222222222222"
  single_quoted:
    url: 'https://example.com/single.sh'
    sha256: "3333333333333333333333333333333333333333333333333333333333333333"
  unquoted:
    url: https://example.com/unquoted.sh
    sha256: "4444444444444444444444444444444444444444444444444444444444444444"
EOF

    declare -gA KNOWN_INSTALLERS=(
        [double_quoted]="https://example.invalid/old-double.sh"
        [single_quoted]="https://example.invalid/old-single.sh"
        [unquoted]="https://example.invalid/old-unquoted.sh"
    )

    update_sync_known_installer_urls_from_checksums "$checksums_file"
    assert_equal "$?" "0"

    assert_equal "${KNOWN_INSTALLERS[double_quoted]}" "https://example.com/double.sh"
    assert_equal "${KNOWN_INSTALLERS[single_quoted]}" "https://example.com/single.sh"
    assert_equal "${KNOWN_INSTALLERS[unquoted]}" "https://example.com/unquoted.sh"
}

@test "install.sh checksum parser normalizes uppercase sha256 values" {
    local installer="$PROJECT_ROOT/install.sh"
    local upper_sha="ABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCD"
    local lower_sha="abcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcd"

    eval "$(sed -n '/^acfs_parse_checksums_content()/,/^}$/p' "$installer")"

    declare -gA ACFS_UPSTREAM_URLS=()
    declare -gA ACFS_UPSTREAM_SHA256=()

    acfs_parse_checksums_content "$(cat <<EOF
installers:
  example:
    url: https://example.com/install.sh
    sha256: '$upper_sha'
EOF
)"

    assert_equal "${ACFS_UPSTREAM_URLS[example]}" "https://example.com/install.sh"
    assert_equal "${ACFS_UPSTREAM_SHA256[example]}" "$lower_sha"
}

@test "install.sh checksum parser preserves state on malformed reload" {
    local installer="$PROJECT_ROOT/install.sh"
    local original_sha="2222222222222222222222222222222222222222222222222222222222222222"

    eval "$(sed -n '/^acfs_parse_checksums_content()/,/^}$/p' "$installer")"

    declare -gA ACFS_UPSTREAM_URLS=()
    declare -gA ACFS_UPSTREAM_SHA256=()

    acfs_parse_checksums_content "$(cat <<EOF
installers:
  example:
    url: https://example.com/install.sh
    sha256: "$original_sha"
EOF
)"

    assert_equal "${ACFS_UPSTREAM_URLS[example]}" "https://example.com/install.sh"
    assert_equal "${ACFS_UPSTREAM_SHA256[example]}" "$original_sha"

    run acfs_parse_checksums_content "$(cat <<'EOF'
# Looks superficially like checksums.yaml but has no valid hashes.
installers:
  example:
    url: https://malformed.example.com/install.sh
    sha256: "not-a-sha"
EOF
)"
    assert_failure

    assert_equal "${ACFS_UPSTREAM_URLS[example]}" "https://example.com/install.sh"
    assert_equal "${ACFS_UPSTREAM_SHA256[example]}" "$original_sha"
}

@test "install.sh verifier stops when checksum metadata fails to load" {
    local installer="$PROJECT_ROOT/install.sh"

    eval "$(sed -n '/^acfs_run_verified_upstream_script_as_target_with_env()/,/^}$/p' "$installer")"

    declare -gA ACFS_UPSTREAM_URLS=()
    declare -gA ACFS_UPSTREAM_SHA256=()

    acfs_load_upstream_checksums() {
        return 42
    }

    log_error() { :; }

    run acfs_run_verified_upstream_script_as_target_with_env example bash ""
    assert_equal "$status" "42"
    assert_output ""
}

@test "install.sh install_checksums_yaml rejects malformed dedicated-ref content" {
    local installer="$PROJECT_ROOT/install.sh"
    local dest="$BATS_TEST_TMPDIR/checksums.yaml"

    eval "$(sed -n '/^install_checksums_yaml()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_parse_checksums_content()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_required_upstream_tools()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_validate_upstream_checksums()/,/^}$/p' "$installer")"

    export ACFS_CHECKSUMS_REF="main"
    export ACFS_REF_INPUT="older-install-ref"
    export ACFS_CHECKSUMS_RAW="https://raw.githubusercontent.com/example/acfs/main"
    declare -gA ACFS_UPSTREAM_URLS=()
    declare -gA ACFS_UPSTREAM_SHA256=()

    acfs_fetch_fresh_checksums_via_api() {
        cat <<'EOF'
# Superficially plausible, but not valid installer checksum metadata.
installers:
  atuin:
    url: https://example.com/atuin.sh
    sha256: "not-a-sha"
EOF
    }
    acfs_fetch_url_content() { return 1; }
    log_error() { printf '%s\n' "$*" >&2; }

    run install_checksums_yaml "$dest"
    assert_failure
    assert_output --partial "Fetched checksums.yaml from ref 'main' failed validation"
    [[ ! -e "$dest" ]]
}

@test "install.sh install_checksums_yaml writes valid dedicated-ref content" {
    local installer="$PROJECT_ROOT/install.sh"
    local dest="$BATS_TEST_TMPDIR/checksums.yaml"

    eval "$(sed -n '/^install_checksums_yaml()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_parse_checksums_content()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_required_upstream_tools()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_validate_upstream_checksums()/,/^}$/p' "$installer")"

    export ACFS_CHECKSUMS_REF="main"
    export ACFS_REF_INPUT="older-install-ref"
    export ACFS_CHECKSUMS_RAW="https://raw.githubusercontent.com/example/acfs/main"
    declare -gA ACFS_UPSTREAM_URLS=()
    declare -gA ACFS_UPSTREAM_SHA256=()

    acfs_fetch_fresh_checksums_via_api() {
        local tool
        local index=1
        printf 'installers:\n'
        while IFS= read -r tool; do
            printf '  %s:\n' "$tool"
            printf '    url: "https://example.com/%s/install.sh"\n' "$tool"
            printf '    sha256: "%064d"\n' "$index"
            index=$((index + 1))
        done < <(acfs_required_upstream_tools)
    }
    acfs_fetch_url_content() { return 1; }
    acfs_early_sudo_binary_path() { return 1; }
    acfs_early_system_binary_path() {
        case "${1:-}" in
            mkdir) command -v mkdir ;;
            tee) command -v tee ;;
            *) return 1 ;;
        esac
    }
    log_error() { printf '%s\n' "$*" >&2; }

    run install_checksums_yaml "$dest"
    assert_success
    assert_output ""
    run grep -F 'mcp_agent_mail:' "$dest"
    assert_success
}

@test "install.sh preserves exact dedicated-ref checksum bytes through API and raw fallback (#504)" {
    local installer="${ACFS_INSTALLER_TEST_SOURCE:-$PROJECT_ROOT/install.sh}"
    local fixture="$BATS_TEST_TMPDIR/upstream-checksums.yaml"
    local dest="$BATS_TEST_TMPDIR/installed-checksums.yaml"
    local fetch_path ending

    eval "$(sed -n '/^install_checksums_yaml()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_fetch_fresh_checksums_via_api()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_fetch_url_content()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_parse_checksums_content()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_required_upstream_tools()/,/^}$/p' "$installer")"
    eval "$(sed -n '/^acfs_validate_upstream_checksums()/,/^}$/p' "$installer")"
    ACFS_CHECKSUMS_REF=main
    ACFS_REF_INPUT=older-install-ref
    ACFS_REPO_OWNER=example
    ACFS_REPO_NAME=acfs
    ACFS_CURL_RETRY_DELAYS=(0)
    declare -gA ACFS_UPSTREAM_URLS=()
    declare -gA ACFS_UPSTREAM_SHA256=()

    acfs_curl() {
        if [[ "$fetch_path" == raw && "$1" == -H ]]; then
            # A failed API may have already emitted a partial response; none
            # of it may contaminate the successful raw fallback.
            printf 'partial API response'
            return 22
        fi
        cat "$fixture"
    }
    acfs_resolve_ref_sha() { ACFS_RESOLVED_REF_SHA=0123456789012345678901234567890123456789; }
    acfs_cache_buster_suffix() { :; }
    acfs_early_sudo_binary_path() { return 1; }
    acfs_early_system_binary_path() { command -v "$1"; }
    log_detail() { :; }
    log_info() { :; }
    log_error() { printf '%s\n' "$*" >&2; }

    for fetch_path in api raw; do
        for ending in '' $'\n' $'\n\n\n' $'\r\n'; do
            # Real required-tool metadata, with controlled trailing bytes.
            write_update_refresh_checksums_fixture "$fixture" "$(printf '%064d' 1)"
            printf '# provenance fixture%s' "$ending" >> "$fixture"
            run install_checksums_yaml "$dest"
            assert_success
            assert_output ""
            run cmp "$fixture" "$dest"
            assert_success
        done
    done
}

@test "install.sh does not replace installed checksums after both fetch routes fail (#504)" {
    local installer="${ACFS_INSTALLER_TEST_SOURCE:-$PROJECT_ROOT/install.sh}"
    local dest="$BATS_TEST_TMPDIR/installed-checksums.yaml"
    printf 'previous trusted metadata\n' > "$dest"
    cp "$dest" "$dest.before"
    eval "$(sed -n '/^install_checksums_yaml()/,/^}$/p' "$installer")"
    ACFS_CHECKSUMS_REF=main
    ACFS_REF_INPUT=older-install-ref
    ACFS_REPO_OWNER=example
    ACFS_REPO_NAME=acfs
    acfs_fetch_fresh_checksums_via_api() { printf 'partial API'; return 22; }
    acfs_fetch_url_content() { printf 'partial raw'; return 28; }
    acfs_resolve_ref_sha() { return 1; }
    acfs_cache_buster_suffix() { :; }
    log_error() { printf '%s\n' "$*" >&2; }

    run install_checksums_yaml "$dest"
    assert_failure
    assert_output --partial "Failed to fetch checksums.yaml"
    run cmp "$dest.before" "$dest"
    assert_success
}

@test "install.sh verified installer wrapper stages cached bytes and preserves the runner contract" {
    local installer="$PROJECT_ROOT/install.sh"
    local url="https://example.com/example/install.sh"
    local expected_sha="1111111111111111111111111111111111111111111111111111111111111111"
    local installer_body='verified staged installer bytes'
    # Not named staged_installer: the wrapper's own local of that name would
    # shadow it inside the acfs_stage_verified_installer stub.
    local staged_installer_fixture="$BATS_TEST_TMPDIR/staged-installer"
    local stage_args_file="$BATS_TEST_TMPDIR/stage-args"
    local stage_cache_file="$BATS_TEST_TMPDIR/stage-cache"
    local runner_args_file="$BATS_TEST_TMPDIR/runner-args"
    local ran_content="$BATS_TEST_TMPDIR/ran-installer"
    local cleanup_args_file="$BATS_TEST_TMPDIR/cleanup-args"
    local live_fetch_marker="$BATS_TEST_TMPDIR/live-fetch-called"
    local trusted_tools_dir="$BATS_TEST_TMPDIR/trusted-capacity-tools"
    local trusted_df="$trusted_tools_dir/df"
    local trusted_awk="$trusted_tools_dir/awk"
    local trusted_df_args_file="$BATS_TEST_TMPDIR/trusted-df-args"
    local trusted_awk_args_file="$BATS_TEST_TMPDIR/trusted-awk-args"
    local shell_function_marker="$BATS_TEST_TMPDIR/capacity-shell-function-called"
    local tmpdir_seen_marker="$BATS_TEST_TMPDIR/tmpdir-existed-during-run"
    local warn_file="$BATS_TEST_TMPDIR/wrapper-warnings"
    local target_tmpdir=""
    local -a stage_args=()
    local -a runner_args=()
    local -a cleanup_args=()
    local -a trusted_df_args=()
    local -a trusted_awk_args=()

    printf '%s' "$installer_body" > "$staged_installer_fixture"
    mkdir -p "$HOME/explicit-installer-cache" "$trusted_tools_dir"
    export ACFS_VERIFIED_INSTALLER_CACHE="$HOME/explicit-installer-cache"
    export TEST_ACFS_TRUSTED_DF_ARGS_FILE="$trusted_df_args_file"
    export TEST_ACFS_TRUSTED_AWK_ARGS_FILE="$trusted_awk_args_file"

    cat > "$trusted_df" <<'EOF'
#!/usr/bin/env bash
printf '%s\0' "$@" > "$TEST_ACFS_TRUSTED_DF_ARGS_FILE"
[[ "$#" -eq 2 && "$1" == "-Pk" && "$2" == "/tmp" ]] || exit 64
printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
printf 'mock 4096 1 1024 1%% /tmp\n'
EOF
    cat > "$trusted_awk" <<'EOF'
#!/usr/bin/env bash
printf '%s\0' "$@" > "$TEST_ACFS_TRUSTED_AWK_ARGS_FILE"
[[ "$#" -eq 1 && "$1" == 'NR==2{print $4}' ]] || exit 64
IFS= read -r _header || exit 65
IFS=' ' read -r _filesystem _blocks _used available _rest || exit 66
[[ "$available" =~ ^[0-9]+$ ]] || exit 67
printf '%s\n' "$available"
EOF
    chmod +x "$trusted_df" "$trusted_awk"

    source_lib "security"
    eval "$(sed -n '/^acfs_run_verified_upstream_script_as_target_with_env()/,/^}$/p' "$installer")"

    declare -gA ACFS_UPSTREAM_URLS=([example]="$url")
    declare -gA ACFS_UPSTREAM_SHA256=([example]="$expected_sha")

    acfs_load_upstream_checksums() { return 0; }
    df() {
        : > "$shell_function_marker"
        return 98
    }
    awk() {
        : > "$shell_function_marker"
        return 98
    }
    acfs_early_system_binary_path() {
        case "${1:-}" in
            df) printf '%s\n' "$trusted_df" ;;
            awk) printf '%s\n' "$trusted_awk" ;;
            mkdir) printf '/bin/mkdir\n' ;;
            mktemp) printf '/usr/bin/mktemp\n' ;;
            rm) printf '/usr/bin/rm\n' ;;
            *) return 1 ;;
        esac
    }
    _acfs_install_asset_has_symlink_component_under_prefix() { return 1; }
    run_as_target() { "$@"; }
    acfs_stage_verified_installer() {
        local output_name="$1"

        printf '%s\0' "$@" > "$stage_args_file"
        printf '%s' "${ACFS_VERIFIED_INSTALLER_CACHE:-}" > "$stage_cache_file"
        printf -v "$output_name" '%s' "$staged_installer_fixture"
    }
    acfs_fetch_url_content() {
        printf 'acfs_fetch_url_content\n' >> "$live_fetch_marker"
        return 97
    }
    acfs_fetch_fresh_checksums_via_api() {
        printf 'acfs_fetch_fresh_checksums_via_api\n' >> "$live_fetch_marker"
        return 97
    }
    verify_checksum() {
        printf 'verify_checksum\n' >> "$live_fetch_marker"
        return 97
    }
    run_as_target_runner() {
        local directory=""
        printf '%s\0' "$@" > "$runner_args_file"
        cat > "$ran_content"
        for directory in "$TARGET_HOME/.cache" "$TARGET_HOME/.cache/acfs" \
            "$TARGET_HOME/.cache/acfs/installer-tmp" "${3#TMPDIR=}"; do
            [[ -d "$directory" && ! -L "$directory" ]] || return 91
            [[ "$(stat -c '%u:%a' "$directory")" == "$(id -u):700" ]] || return 92
        done
        : > "$tmpdir_seen_marker"
        return "${TEST_RUNNER_STATUS:-0}"
    }
    _acfs_remove_temp_files() {
        printf '%s\0' "$@" > "$cleanup_args_file"
    }
    log_detail() { :; }
    log_error() { :; }
    log_warn() { printf '%s\n' "$*" >> "$warn_file"; }
    run_wrapper_with_umask() (
        umask "$1"
        shift
        acfs_run_verified_upstream_script_as_target_with_env "$@"
    )

    run run_wrapper_with_umask 002 \
        example bash "CACHE_TOKEN=cache-token" --dest "$HOME/cache target" --yes
    assert_success
    assert_output ""

    mapfile -d '' -t stage_args < "$stage_args_file"
    assert_equal "${#stage_args[@]}" "4"
    assert_equal "${stage_args[0]}" "staged_installer"
    assert_equal "${stage_args[1]}" "$url"
    assert_equal "${stage_args[2]}" "$expected_sha"
    assert_equal "${stage_args[3]}" "example"
    assert_equal "$(<"$stage_cache_file")" "$ACFS_VERIFIED_INSTALLER_CACHE"

    mapfile -d '' -t runner_args < "$runner_args_file"
    assert_equal "${#runner_args[@]}" "9"
    assert_equal "${runner_args[0]}" "env"
    assert_equal "${runner_args[1]}" "CACHE_TOKEN=cache-token"
    [[ "${runner_args[2]}" == "TMPDIR=$TARGET_HOME/.cache/acfs/installer-tmp/acfs."* ]]
    target_tmpdir="${runner_args[2]#TMPDIR=}"
    # bd-uxt8q: the per-run TMPDIR exists for the installer and is gone after.
    [[ -e "$tmpdir_seen_marker" ]]
    [[ ! -e "$target_tmpdir" ]] || fail "low-space TMPDIR left behind: $target_tmpdir"
    [[ -d "$TARGET_HOME/.cache/acfs/installer-tmp" ]]
    [[ ! -e "$warn_file" ]] || fail "unexpected cleanup warning: $(<"$warn_file")"
    assert_equal "${runner_args[3]}" "bash"
    assert_equal "${runner_args[4]}" "-s"
    assert_equal "${runner_args[5]}" "--"
    assert_equal "${runner_args[6]}" "--dest"
    assert_equal "${runner_args[7]}" "$HOME/cache target"
    assert_equal "${runner_args[8]}" "--yes"
    assert_equal "$(<"$ran_content")" "$installer_body"

    mapfile -d '' -t cleanup_args < "$cleanup_args_file"
    assert_equal "${#cleanup_args[@]}" "1"
    assert_equal "${cleanup_args[0]}" "$staged_installer_fixture"
    [[ ! -e "$live_fetch_marker" ]]
    [[ ! -e "$shell_function_marker" ]]

    mapfile -d '' -t trusted_df_args < "$trusted_df_args_file"
    assert_equal "${#trusted_df_args[@]}" "2"
    assert_equal "${trusted_df_args[0]}" "-Pk"
    assert_equal "${trusted_df_args[1]}" "/tmp"

    mapfile -d '' -t trusted_awk_args < "$trusted_awk_args_file"
    assert_equal "${#trusted_awk_args[@]}" "1"
    assert_equal "${trusted_awk_args[0]}" 'NR==2{print $4}'

    # A repeated ordinary-umask install retains the same safe parent contract
    # and receives a distinct private per-run directory.
    local first_tmpdir="$target_tmpdir"
    run run_wrapper_with_umask 022 example bash "CACHE_TOKEN=cache-token" --yes
    assert_success
    mapfile -d '' -t runner_args < "$runner_args_file"
    target_tmpdir="${runner_args[2]#TMPDIR=}"
    [[ "$target_tmpdir" != "$first_tmpdir" ]]
    [[ ! -e "$target_tmpdir" ]]

    # A failing installer keeps its status and reason; its TMPDIR still goes.
    rm -f "$tmpdir_seen_marker"
    TEST_RUNNER_STATUS=9
    ACFS_LAST_MODULE_FAILURE_REASON=""
    local failed_status=0
    acfs_run_verified_upstream_script_as_target_with_env \
        example bash "CACHE_TOKEN=cache-token" --yes || failed_status=$?
    assert_equal "$failed_status" "9"
    assert_equal "$ACFS_LAST_MODULE_FAILURE_REASON" "installer execution"
    mapfile -d '' -t runner_args < "$runner_args_file"
    target_tmpdir="${runner_args[2]#TMPDIR=}"
    [[ -e "$tmpdir_seen_marker" ]]
    [[ ! -e "$target_tmpdir" ]] || fail "failed run left its TMPDIR behind: $target_tmpdir"
    [[ ! -e "$warn_file" ]] || fail "unexpected cleanup warning: $(<"$warn_file")"
}

@test "install.sh verified installer wrapper fails closed when cache staging fails" {
    local installer="$PROJECT_ROOT/install.sh"
    local url="https://example.com/example/install.sh"
    local expected_sha="2222222222222222222222222222222222222222222222222222222222222222"
    local stage_args_file="$BATS_TEST_TMPDIR/stage-failure-args"
    local live_fetch_marker="$BATS_TEST_TMPDIR/stage-failure-live-fetch"
    local runner_marker="$BATS_TEST_TMPDIR/stage-failure-runner"
    local cleanup_marker="$BATS_TEST_TMPDIR/stage-failure-cleanup"
    local capacity_probe_marker="$BATS_TEST_TMPDIR/stage-failure-capacity-probe"
    local -a stage_args=()

    mkdir -p "$HOME/explicit-installer-cache"
    export ACFS_VERIFIED_INSTALLER_CACHE="$HOME/explicit-installer-cache"

    source_lib "security"
    eval "$(sed -n '/^acfs_run_verified_upstream_script_as_target_with_env()/,/^}$/p' "$installer")"

    declare -gA ACFS_UPSTREAM_URLS=([example]="$url")
    declare -gA ACFS_UPSTREAM_SHA256=([example]="$expected_sha")

    acfs_load_upstream_checksums() { return 0; }
    acfs_early_system_binary_path() {
        : > "$capacity_probe_marker"
        acfs_security_system_binary_path "$1"
    }
    acfs_stage_verified_installer() {
        printf '%s\0' "$@" > "$stage_args_file"
        return 73
    }
    acfs_fetch_url_content() {
        : > "$live_fetch_marker"
        return 0
    }
    acfs_fetch_fresh_checksums_via_api() {
        : > "$live_fetch_marker"
        return 0
    }
    verify_checksum() {
        : > "$live_fetch_marker"
        return 0
    }
    run_as_target_runner() {
        : > "$runner_marker"
        return 0
    }
    _acfs_remove_temp_files() {
        : > "$cleanup_marker"
    }
    log_detail() { :; }
    log_error() { :; }

    run acfs_run_verified_upstream_script_as_target_with_env example bash "" --yes
    assert_equal "$status" "73"
    assert_output ""

    mapfile -d '' -t stage_args < "$stage_args_file"
    assert_equal "${#stage_args[@]}" "4"
    assert_equal "${stage_args[0]}" "staged_installer"
    assert_equal "${stage_args[1]}" "$url"
    assert_equal "${stage_args[2]}" "$expected_sha"
    assert_equal "${stage_args[3]}" "example"
    [[ ! -e "$live_fetch_marker" ]]
    [[ ! -e "$runner_marker" ]]
    [[ ! -e "$cleanup_marker" ]]
    [[ -e "$capacity_probe_marker" ]]
}

@test "update_require_security: does not probe bogus repo path when ACFS_REPO_ROOT is unset" {
    export ACFS_BIN_DIR="$HOME/missing-bin"
    unset ACFS_REPO_ROOT
    export CHECKSUMS_LOCAL="$HOME/checksums.yaml"
    UPDATE_SECURITY_READY=false

    refresh_checksums() {
        return 0
    }

    run update_require_security
    assert_failure
    assert_output --partial "$ACFS_BIN_DIR/security.sh"
    assert_output --partial "$HOME/.acfs/scripts/lib/security.sh"
    refute_output --partial "    - /scripts/lib/security.sh"

    # An unusable custom ACFS_HOME is neither probed nor replaced by the default.
    export ACFS_HOME="$HOME/missing-home"
    run update_require_security
    assert_failure
    assert_output --partial "$ACFS_BIN_DIR/security.sh"
    refute_output --partial "$ACFS_HOME/scripts/lib/security.sh"
    refute_output --partial "$HOME/.acfs/scripts/lib/security.sh"
    refute_output --partial "    - /scripts/lib/security.sh"
}

@test "update_run_logged_passthrough streams command output and writes update log" {
    QUIET=false
    UPDATE_LOG_FILE="$HOME/update.log"

    run update_run_logged_passthrough bash -c 'echo installer detail; echo installer warning >&2'
    assert_success
    assert_output --partial "installer detail"
    assert_output --partial "installer warning"

    run grep -F -- "----- COMMAND:" "$UPDATE_LOG_FILE"
    assert_success
    run grep -F "installer detail" "$UPDATE_LOG_FILE"
    assert_success
    run grep -F "installer warning" "$UPDATE_LOG_FILE"
    assert_success
}

@test "update_run_logged_passthrough keeps quiet console quiet but logs output" {
    QUIET=true
    UPDATE_LOG_FILE="$HOME/update.log"

    run update_run_logged_passthrough bash -c 'echo quiet detail; echo quiet warning >&2'
    assert_success
    refute_output --partial "quiet detail"
    refute_output --partial "quiet warning"

    run grep -F "quiet detail" "$UPDATE_LOG_FILE"
    assert_success
    run grep -F "quiet warning" "$UPDATE_LOG_FILE"
    assert_success
}

@test "update_run_logged_passthrough preserves command failure status" {
    QUIET=true
    UPDATE_LOG_FILE="$HOME/update.log"

    run update_run_logged_passthrough bash -c 'echo failing detail; exit 7'
    [[ "$status" -eq 7 ]]
    run grep -F "failing detail" "$UPDATE_LOG_FILE"
    assert_success
}

@test "update_atuin: falls back to reinstall after failed self-update" {
    # The updater only trusts target-home installs (never a bare PATH entry),
    # so the fake atuin lives where a real one would: ~/.atuin/bin.
    local atuin_dir="$HOME/.atuin/bin"
    mkdir -p "$atuin_dir"
    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    YES_MODE=false
    ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    cat > "$atuin_dir/atuin" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  --help)
    echo "self-update"
    ;;
  self-update)
    echo "curl: (28) operation timed out" >&2
    exit 1
    ;;
  --version)
    echo "atuin 1.0.0"
    ;;
  *)
    echo "atuin 1.0.0"
    ;;
esac
EOF
    chmod +x "$atuin_dir/atuin"

    update_require_security() {
        return 0
    }

    update_run_verified_installer() {
        : > "$HOME/atuin-reinstall-ran"
        return 0
    }

    update_atuin

    [[ -f "$HOME/atuin-reinstall-ran" ]]
    [[ "$SUCCESS_COUNT" -eq 1 ]]
    [[ "$FAIL_COUNT" -eq 0 ]]
}

@test "update_atuin: prefers dedicated updater and skips setup installer" {
    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
    export ACFS_BIN_DIR="$HOME/.local/bin"
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    YES_MODE=false
    ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    mkdir -p "$HOME/.atuin/bin" "$HOME/.local/bin"
    cat > "$HOME/.atuin/bin/atuin" <<'EOF'
#!/usr/bin/env bash
echo "atuin 18.17.1"
EOF
    cat > "$HOME/.atuin/bin/atuin-update" <<EOF
#!/usr/bin/env bash
touch "$HOME/atuin-dedicated-updater-ran"
EOF
    chmod +x "$HOME/.atuin/bin/atuin" "$HOME/.atuin/bin/atuin-update"

    update_run_verified_installer() {
        : > "$HOME/atuin-setup-installer-ran"
        return 1
    }

    update_atuin

    [[ -f "$HOME/atuin-dedicated-updater-ran" ]]
    [[ ! -e "$HOME/atuin-setup-installer-ran" ]]
    [[ "$FAIL_COUNT" -eq 0 ]]
}

@test "update_disable_atuin_agent_integrations: removes only Atuin harness hooks" {
    mkdir -p "$HOME/.codex" "$HOME/.claude" "$HOME/.pi/agent/extensions"
    cat > "$HOME/.codex/hooks.json" <<'EOF'
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "^Bash$",
        "hooks": [
          {"type": "command", "command": "dcg --mode strict"},
          {"type": "command", "command": "atuin hook codex"}
        ]
      }
    ],
    "PostToolUse": [
      {"matcher": "^Bash$", "hooks": [{"type": "command", "command": "/home/test/.atuin/bin/atuin hook codex"}]}
    ]
  }
}
EOF
    cat > "$HOME/.claude/settings.json" <<'EOF'
{
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash", "hooks": [{"type": "command", "command": "atuin hook claude-code"}]}
    ],
    "Notification": [
      {"hooks": [{"type": "command", "command": "notify-send done"}]}
    ]
  }
}
EOF
    cat > "$HOME/.pi/agent/extensions/atuin.ts" <<'EOF'
import { execFile } from "node:child_process";
export default function atuin(pi: any): void {
  pi.on("tool_result", () => execFile("atuin", ["history", "start"]));
}
EOF

    run update_disable_atuin_agent_integrations "$HOME"
    assert_success

    run jq -r '.hooks.PreToolUse[0].hooks[0].command' "$HOME/.codex/hooks.json"
    assert_success
    assert_output "dcg --mode strict"
    run jq -e '[.. | objects | .command? // empty | select(test("atuin[[:space:]]+hook"))] | length == 0' "$HOME/.codex/hooks.json" "$HOME/.claude/settings.json"
    assert_success
    run jq -r '.hooks.Notification[0].hooks[0].command' "$HOME/.claude/settings.json"
    assert_success
    assert_output "notify-send done"
    run grep -F "Atuin integration intentionally disabled by ACFS" "$HOME/.pi/agent/extensions/atuin.ts"
    assert_success
    run grep -F 'execFile(' "$HOME/.pi/agent/extensions/atuin.ts"
    assert_failure
}

@test "update_repair_atuin_install: uses target atuin as shim source when HOME differs" {
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER
    export ACFS_BIN_DIR="$target_home/custom-bin"
    mkdir -p "$current_home/.atuin/bin" "$target_home/.atuin/bin"

    cat > "$current_home/.atuin/bin/atuin" <<'EOF'
#!/usr/bin/env bash
echo "current-home"
EOF
    chmod +x "$current_home/.atuin/bin/atuin"

    cat > "$target_home/.atuin/bin/atuin" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "atuin 18.14.1"
else
  echo "target-home"
fi
EOF
    chmod +x "$target_home/.atuin/bin/atuin"

    run update_repair_atuin_install
    assert_success

    [[ -x "$ACFS_BIN_DIR/atuin" ]]
    [[ -x "$target_home/.local/bin/atuin" ]]
    [[ ! -L "$ACFS_BIN_DIR/atuin" ]]
    [[ ! -L "$target_home/.local/bin/atuin" ]]

    run "$ACFS_BIN_DIR/atuin" --version
    assert_success
    assert_output "atuin 18.14.1"

    run "$ACFS_BIN_DIR/atuin" search cargo
    assert_success
    assert_output "target-home"

    run env CODEX_THREAD_ID=test "$ACFS_BIN_DIR/atuin" history start
    assert_success
    assert_output ""

    run bash -c 'printf "%*s" 131072 "" | "$1" hook install codex' _ "$ACFS_BIN_DIR/atuin"
    assert_success
    assert_output ""
}

@test "update_repair_atuin_install: normalizes custom and local shims" {
    export ACFS_BIN_DIR="$HOME/custom-bin"
    mkdir -p "$HOME/.atuin/bin"

    cat > "$HOME/.atuin/bin/atuin" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "atuin 18.14.1"
else
  echo "atuin 18.14.1"
fi
EOF
    chmod +x "$HOME/.atuin/bin/atuin"

    run update_repair_atuin_install
    assert_success

    [[ -x "$ACFS_BIN_DIR/atuin" ]]
    [[ -x "$HOME/.local/bin/atuin" ]]
    [[ ! -L "$ACFS_BIN_DIR/atuin" ]]
    [[ ! -L "$HOME/.local/bin/atuin" ]]

    run "$ACFS_BIN_DIR/atuin" --version
    assert_success
    assert_output "atuin 18.14.1"

    run env CODEX_THREAD_ID=test "$HOME/.local/bin/atuin" history end atuin-agent-history-disabled
    assert_success
    assert_output ""
}

@test "update_repair_atuin_install: does not repair from current HOME for different unresolved target" {
    local current_home
    current_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"
    export ACFS_BIN_DIR="$current_home/custom-bin"
    mkdir -p "$current_home/.atuin/bin" "$ACFS_BIN_DIR"

    getent() {
        return 2
    }

    cat > "$current_home/.atuin/bin/atuin" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "atuin 18.14.1"
else
  echo "wrong-home-atuin"
fi
EOF
    chmod +x "$current_home/.atuin/bin/atuin"

    run update_repair_atuin_install
    assert_failure
    [[ ! -e "$ACFS_BIN_DIR/atuin" ]]
}

@test "update_repair_zoxide_install: normalizes custom shim to target local bin" {
    export ACFS_BIN_DIR="$HOME/custom-bin"
    mkdir -p "$HOME/.local/bin" "$ACFS_BIN_DIR"

    cat > "$HOME/.local/bin/zoxide" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "zoxide 0.9.9"
else
  echo "zoxide 0.9.9"
fi
EOF
    chmod +x "$HOME/.local/bin/zoxide"

    cat > "$ACFS_BIN_DIR/zoxide" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "zoxide 0.9.8"
else
  echo "stale-custom-copy"
fi
EOF
    chmod +x "$ACFS_BIN_DIR/zoxide"

    run update_repair_zoxide_install
    assert_success

    [[ -L "$ACFS_BIN_DIR/zoxide" ]]

    run readlink "$ACFS_BIN_DIR/zoxide"
    assert_output "$HOME/.local/bin/zoxide"
}

@test "update_repair_uv_install: normalizes custom shim to target local bin" {
    export ACFS_BIN_DIR="$HOME/custom-bin"
    mkdir -p "$HOME/.local/bin" "$ACFS_BIN_DIR"

    cat > "$HOME/.local/bin/uv" <<'EOF'
#!/usr/bin/env bash
echo "uv 0.8.0"
EOF
    chmod +x "$HOME/.local/bin/uv"

    cat > "$HOME/.local/bin/uvx" <<'EOF'
#!/usr/bin/env bash
echo "uvx 0.8.0"
EOF
    chmod +x "$HOME/.local/bin/uvx"

    cat > "$ACFS_BIN_DIR/uv" <<'EOF'
#!/usr/bin/env bash
echo "uv 0.7.0"
EOF
    chmod +x "$ACFS_BIN_DIR/uv"

    run update_repair_uv_install
    assert_success

    [[ -L "$ACFS_BIN_DIR/uv" ]]
    [[ -L "$ACFS_BIN_DIR/uvx" ]]

    run readlink "$ACFS_BIN_DIR/uv"
    assert_output "$HOME/.local/bin/uv"

    run readlink "$ACFS_BIN_DIR/uvx"
    assert_output "$HOME/.local/bin/uvx"
}

@test "acfs.zshrc: does not load Atuin shell hooks" {
    local zshrc="$PROJECT_ROOT/acfs/zsh/acfs.zshrc"

    run grep -F 'source "$HOME/.atuin/bin/env"' "$zshrc"
    assert_failure

    run grep -F 'eval "$("$_ACFS_ATUIN_BIN" init zsh)"' "$zshrc"
    assert_failure

    run grep -F 'atuin-search' "$zshrc"
    assert_failure
}

@test "acfs.zshrc: keeps Atuin behind the guarded shim" {
    local zshrc="$PROJECT_ROOT/acfs/zsh/acfs.zshrc"

    run grep -F '_ACFS_ATUIN_BIN' "$zshrc"
    assert_failure

    run grep -F 'guarded shim in ~/.local/bin' "$zshrc"
    assert_success

    run grep -F 'bindkey -e' "$zshrc"
    assert_success
}

@test "Atuin manifest metadata requires guarded shim" {
    local manifest="$PROJECT_ROOT/acfs.manifest.yaml"
    local manifest_index="$PROJECT_ROOT/scripts/generated/manifest_index.sh"
    local install_tools="$PROJECT_ROOT/scripts/generated/install_tools.sh"
    local web_manifest="$PROJECT_ROOT/apps/web/lib/generated/manifest-modules.ts"

    run grep -F 'description: Atuin CLI with guarded agent-safe shim' "$manifest"
    assert_success

    run grep -F 'command: "test -x ~/.atuin/bin/atuin && test -x \"${ACFS_BIN_DIR:-$HOME/.local/bin}/atuin\"' "$manifest"
    assert_success

    run grep -F 'grep -Fq \"agent hook integration disabled by ACFS\" \"${ACFS_BIN_DIR:-$HOME/.local/bin}/atuin\"' "$manifest"
    assert_success

    run grep -F '# acfs-summary: install Atuin guard wrapper' "$manifest"
    assert_success

    run grep -F "['tools.atuin']=\"Atuin CLI with guarded agent-safe shim\"" "$manifest_index"
    assert_success

    run grep -F "agent hook integration disabled by ACFS" "$manifest_index"
    assert_success

    run grep -F 'dry-run: install: install Atuin guard wrapper' "$install_tools"
    assert_success

    run grep -F 'description: "Atuin CLI with guarded agent-safe shim"' "$web_manifest"
    assert_success

    run grep -F 'Atuin shell history (Ctrl-R superpowers)' "$manifest" "$manifest_index" "$web_manifest"
    assert_failure
}

@test "Atuin guard wrappers recognize Antigravity agent contexts" {
    local agent_contexts='claude|codex|cod|cc|agy|antigravity|agy-locked|gmi|gemini|bun|node'

    run grep -F "$agent_contexts" "$PROJECT_ROOT/acfs.manifest.yaml"
    assert_success

    run grep -F "$agent_contexts" "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F "$agent_contexts" "$PROJECT_ROOT/scripts/generated/install_tools.sh"
    assert_success

    run grep -F "$agent_contexts" "$PROJECT_ROOT/scripts/lib/update.sh"
    assert_success
}

@test "Atuin guard wrappers read the parent name from /proc, not a ps scan" {
    # `ps -p` walks every /proc entry: ~0.8 s per typed command on a busy host.
    local f
    for f in acfs.manifest.yaml install.sh scripts/generated/install_tools.sh scripts/lib/update.sh; do
        run grep -F 'IFS= read -r parent_comm < "/proc/${PPID:-0}/comm"' "$PROJECT_ROOT/$f"
        assert_success
    done
}

@test "update_write_atuin_guard_wrapper: history hooks run for a shell parent, skip for an agent parent" {
    local bin_dir="$HOME/bin" real="$HOME/real-atuin" wrapper="$HOME/bin/atuin"
    mkdir -p "$bin_dir"
    printf '#!/usr/bin/env bash\necho "REAL $*"\n' > "$real"
    chmod +x "$real"

    update_write_atuin_guard_wrapper "$wrapper" "$real"
    [[ -x "$wrapper" ]]

    local clean_env=(env -u CODEX_CI -u CODEX_THREAD_ID -u CLAUDE_PROJECT_DIR -u AGENT_NAME)

    # Parent is a plain shell: the history hook reaches the real binary.
    run bash -c '"$@"; true' _ "${clean_env[@]}" "$wrapper" history start -- ls
    assert_success
    assert_output "REAL history start -- ls"

    # Agent env var: skipped without touching the real binary.
    run env CLAUDE_PROJECT_DIR=/x "$wrapper" history end -- ls
    assert_success
    assert_output ""

    # Parent process named like an agent (Linux comm comes from the exec'd name).
    [[ -r /proc/self/comm ]] || skip "parent-name detection by comm is Linux-only"
    ln -s "$(command -v bash)" "$bin_dir/claude"
    run "$bin_dir/claude" -c '"$@"; true' _ "${clean_env[@]}" "$wrapper" history start -- ls
    assert_success
    assert_output ""

    # Non-history commands always pass through.
    run "$bin_dir/claude" -c '"$@"; true' _ "${clean_env[@]}" "$wrapper" search foo
    assert_success
    assert_output "REAL search foo"
}

@test "sync_acfs_zsh_loader: removes duplicate local override sourcing" {
    cat > "$HOME/.zshrc" <<'EOF'
# ACFS loader
source "$HOME/.acfs/zsh/acfs.zshrc"

# User overrides live here forever
  [ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"
EOF

    run sync_acfs_zsh_loader
    assert_success

    run cat "$HOME/.zshrc"
    refute_output --partial '[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"'
    assert_output --partial 'source "$HOME/.acfs/zsh/acfs.zshrc"'
}

@test "sync_acfs_zsh_loader: leaves non-ACFS zshrc untouched" {
    cat > "$HOME/.zshrc" <<'EOF'
# custom zshrc
[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"
EOF

    run sync_acfs_zsh_loader
    assert_success

    run cat "$HOME/.zshrc"
    assert_output --partial '[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"'
    refute_output --partial 'source "$HOME/.acfs/zsh/acfs.zshrc"'
}

@test "sync_acfs_zsh_loader: ignores commented ACFS loader references" {
    cat > "$HOME/.zshrc" <<'EOF'
# source "$HOME/.acfs/zsh/acfs.zshrc"
[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"
EOF

    run sync_acfs_zsh_loader
    assert_success

    run cat "$HOME/.zshrc"
    assert_output --partial '[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"'
}

@test "_update_sed_literal: keeps parentheses literal in sed BRE replacements" {
    local literal='export PATH="$HOME/(weird)[bin]*.^$|\end:$PATH"'
    local escaped

    escaped="$(_update_sed_literal "$literal")"

    run bash -c 'printf "%s\n" "$1" | sed "s|^$2$|replaced|"' _ "$literal" "$escaped"
    assert_success
    assert_output "replaced"
}

@test "sync_acfs_profile_paths: upgrades legacy ACFS login PATH line" {
    cat > "$HOME/.profile" <<'EOF'
# ~/.profile: executed by bash for login shells

# User binary paths
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
EOF

    run sync_acfs_profile_paths
    assert_success

    run cat "$HOME/.profile"
    assert_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
    refute_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"'
}

@test "sync_acfs_zprofile_paths: upgrades legacy ACFS zsh login PATH line" {
    cat > "$HOME/.zprofile" <<'EOF'
# ~/.zprofile: executed by zsh for login shells

# User binary paths
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
EOF

    run sync_acfs_zprofile_paths
    assert_success

    run cat "$HOME/.zprofile"
    assert_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
    refute_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"'
}

@test "sync_acfs_profile_paths: creates missing profile with Atuin login PATH" {
    [[ ! -e "$HOME/.profile" ]]

    run sync_acfs_profile_paths
    assert_success

    run cat "$HOME/.profile"
    assert_output --partial '# ~/.profile: executed by bash for login shells'
    assert_output --partial '# User binary paths'
    assert_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
}

@test "sync_acfs_zprofile_paths: creates missing zprofile with Atuin login PATH" {
    [[ ! -e "$HOME/.zprofile" ]]

    run sync_acfs_zprofile_paths
    assert_success

    run cat "$HOME/.zprofile"
    assert_output --partial '# ~/.zprofile: executed by zsh for login shells'
    assert_output --partial '# User binary paths'
    assert_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
}

@test "sync_acfs_profile_paths: adds Atuin login PATH when custom profile lacks it" {
    cat > "$HOME/.profile" <<'EOF'
# custom login profile
export PATH="$HOME/.local/bin:/opt/custom/bin:$PATH"
EOF

    run sync_acfs_profile_paths
    assert_success

    run cat "$HOME/.profile"
    assert_output --partial '# custom login profile'
    assert_output --partial 'export PATH="$HOME/.local/bin:/opt/custom/bin:$PATH"'
    assert_output --partial '# Added by ACFS - user binary paths'
    assert_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
}

@test "sync_acfs_profile_paths: ignores commented Atuin mention when repairing login PATH" {
    cat > "$HOME/.profile" <<'EOF'
# .atuin/bin appears in this comment but not in the active PATH
# export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
export PATH="$HOME/.local/bin:/opt/custom/bin:$PATH"
EOF

    run sync_acfs_profile_paths
    assert_success

    run cat "$HOME/.profile"
    assert_output --partial '# .atuin/bin appears in this comment but not in the active PATH'
    assert_output --partial '# export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"'
    assert_output --partial '# Added by ACFS - user binary paths'
    assert_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
}

@test "sync_acfs_zprofile_paths: adds Atuin login PATH when custom zprofile lacks it" {
    cat > "$HOME/.zprofile" <<'EOF'
# custom zsh login profile
export PATH="$HOME/.local/bin:/opt/custom/bin:$PATH"
EOF

    run sync_acfs_zprofile_paths
    assert_success

    run cat "$HOME/.zprofile"
    assert_output --partial '# custom zsh login profile'
    assert_output --partial 'export PATH="$HOME/.local/bin:/opt/custom/bin:$PATH"'
    assert_output --partial '# Added by ACFS - user binary paths'
    assert_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
}

@test "sync_acfs_zprofile_paths: ignores commented Atuin mention when repairing login PATH" {
    cat > "$HOME/.zprofile" <<'EOF'
# .atuin/bin appears in this comment but not in the active PATH
# export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
export PATH="$HOME/.local/bin:/opt/custom/bin:$PATH"
EOF

    run sync_acfs_zprofile_paths
    assert_success

    run cat "$HOME/.zprofile"
    assert_output --partial '# .atuin/bin appears in this comment but not in the active PATH'
    assert_output --partial '# export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"'
    assert_output --partial '# Added by ACFS - user binary paths'
    assert_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'
}

@test "sync_acfs_profile_paths: respects TARGET_HOME when HOME differs" {
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER

    cat > "$current_home/.profile" <<'EOF'
# current profile
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
EOF

    cat > "$target_home/.profile" <<'EOF'
# target profile
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
EOF

    run sync_acfs_profile_paths
    assert_success

    run cat "$target_home/.profile"
    assert_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'

    run cat "$current_home/.profile"
    refute_output --partial '.atuin/bin'
}

@test "sync_acfs_profile_paths: does not touch current HOME for unresolved explicit target" {
    local current_home
    current_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"

    cat > "$current_home/.profile" <<'EOF'
# current profile
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
EOF

    getent() {
        return 2
    }

    run sync_acfs_profile_paths
    assert_failure
    assert_output --partial "Unable to resolve the target installation's module selection"

    run cat "$current_home/.profile"
    refute_output --partial '.atuin/bin'
}

@test "sync_acfs_zprofile_paths: respects TARGET_HOME when HOME differs" {
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER

    cat > "$current_home/.zprofile" <<'EOF'
# current zprofile
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
EOF

    cat > "$target_home/.zprofile" <<'EOF'
# target zprofile
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
EOF

    run sync_acfs_zprofile_paths
    assert_success

    run cat "$target_home/.zprofile"
    assert_output --partial 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"'

    run cat "$current_home/.zprofile"
    refute_output --partial '.atuin/bin'
}

@test "sync_acfs_zsh_loader: respects TARGET_HOME when HOME differs" {
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER

    cat > "$current_home/.zshrc" <<'EOF'
# current zshrc
source "$HOME/.acfs/zsh/acfs.zshrc"
[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"
EOF

    cat > "$target_home/.zshrc" <<'EOF'
# target zshrc
source "$HOME/.acfs/zsh/acfs.zshrc"
[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"
EOF

    run sync_acfs_zsh_loader
    assert_success

    run cat "$target_home/.zshrc"
    refute_output --partial '[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"'

    run cat "$current_home/.zshrc"
    assert_output --partial '[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"'
}

@test "cleanup_legacy_git_safety_guard: preserves scripts referenced by other profiles" {
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER

    mkdir -p "$current_home/.claude/hooks" "$target_home/.claude/hooks"
    printf 'current\n' > "$current_home/.claude/hooks/git_safety_guard.sh"
    printf 'target\n' > "$target_home/.claude/hooks/git_safety_guard.sh"

    # Admission is exercised through the real gate in test_update_deployment.py.
    # Even an admitted migration must preserve scripts used by other profiles.
    update_legacy_git_safety_guard_replacement_ready() { return 0; }
    run cleanup_legacy_git_safety_guard
    assert_success

    [[ -f "$current_home/.claude/hooks/git_safety_guard.sh" ]]
    [[ -f "$target_home/.claude/hooks/git_safety_guard.sh" ]]
}

@test "cleanup_legacy_git_safety_guard: detects only real Claude hook commands" {
    local settings_file
    command -v jq >/dev/null 2>&1 || skip "jq required for Claude settings parsing"

    settings_file="$BATS_TEST_TMPDIR/settings.json"

    cat > "$settings_file" <<'EOF'
{
  "notes": "git_safety_guard was replaced by DCG",
  "hooks": {
    "PreToolUse": []
  }
}
EOF
    run update_claude_settings_has_legacy_git_safety_guard_hook "$settings_file"
    assert_failure

    cat > "$settings_file" <<'EOF'
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "/home/ubuntu/.claude/hooks/git_safety_guard.sh"
          }
        ]
      }
    ]
  }
}
EOF
    run update_claude_settings_has_legacy_git_safety_guard_hook "$settings_file"
    assert_success
}

@test "cleanup_legacy_git_safety_guard: removes only legacy command hook entries" {
    local target_home
    local settings_file
    command -v jq >/dev/null 2>&1 || skip "jq required for Claude settings cleanup"

    target_home="$(create_temp_dir)"
    settings_file="$target_home/.claude/settings.json"

    export HOME="$target_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER

    mkdir -p "$(dirname "$settings_file")"
    cat > "$settings_file" <<'EOF'
{
  "notes": "git_safety_guard was replaced by DCG",
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "description": "old git_safety_guard docs, not a command",
        "hooks": [
          {
            "type": "command",
            "command": "dcg guard --source claude"
          },
          {
            "type": "command",
            "command": "/home/ubuntu/.claude/hooks/git_safety_guard.sh"
          }
        ]
      }
    ]
  }
}
EOF

    # This case isolates JSON migration after replacement admission succeeds;
    # the real health probe and refusal paths are exercised in the Python suite.
    update_legacy_git_safety_guard_replacement_ready() { return 0; }
    run cleanup_legacy_git_safety_guard
    assert_success

    run jq -r '.notes' "$settings_file"
    assert_success
    assert_output "git_safety_guard was replaced by DCG"

    run jq -r '.hooks.PreToolUse[0].description' "$settings_file"
    assert_success
    assert_output "old git_safety_guard docs, not a command"

    run jq -r '.hooks.PreToolUse[0].hooks | length' "$settings_file"
    assert_success
    assert_output "1"

    run jq -r '.hooks.PreToolUse[0].hooks[0].command' "$settings_file"
    assert_success
    assert_output "dcg guard --source claude"
}

@test "cleanup_legacy_bv_alias: respects TARGET_HOME when HOME differs" {
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER

    cat > "$current_home/.zshrc.local" <<'EOF'
alias bv="current"
EOF

    cat > "$target_home/.zshrc.local" <<'EOF'
alias bv="target"
EOF

    run cleanup_legacy_bv_alias
    assert_success

    run cat "$current_home/.zshrc.local"
    assert_output --partial 'alias bv="current"'

    run cat "$target_home/.zshrc.local"
    refute_output --partial 'alias bv='
}

@test "cleanup_legacy_bv_alias: ignores commented legacy bv examples" {
    local target_home
    target_home="$(create_temp_dir)"

    export HOME="$target_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER

    cat > "$target_home/.zshrc.local" <<'EOF'
# alias bv="old"
# if [ -x "$HOME/.local/bin/bv" ]; then
#   alias bv="$HOME/.local/bin/bv"
# fi
alias keep_me="true"
EOF

    run cleanup_legacy_bv_alias
    assert_success

    run cat "$target_home/.zshrc.local"
    assert_output --partial '# alias bv="old"'
    assert_output --partial '# if [ -x "$HOME/.local/bin/bv" ]; then'
    assert_output --partial 'alias keep_me="true"'
}

@test "cleanup_legacy_bv_alias: removes indented legacy bv alias block" {
    local target_home
    target_home="$(create_temp_dir)"

    export HOME="$target_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER

    cat > "$target_home/.zshrc.local" <<'EOF'
before=1
  if [ -x "$HOME/.local/bin/bv" ]; then
    alias bv="$HOME/.local/bin/bv"
  fi
after=1
EOF

    run cleanup_legacy_bv_alias
    assert_success

    run cat "$target_home/.zshrc.local"
    assert_output --partial 'before=1'
    assert_output --partial 'after=1'
    refute_output --partial 'alias bv='
    refute_output --partial '.local/bin/bv'
}

@test "cleanup_legacy_br_alias: respects TARGET_HOME when HOME differs" {
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER

    mkdir -p "$current_home/.acfs/zsh" "$target_home/.acfs/zsh"
    cat > "$current_home/.acfs/zsh/acfs.zshrc" <<'EOF'
alias br='bun run dev'
EOF

    cat > "$target_home/.acfs/zsh/acfs.zshrc" <<'EOF'
alias br='bun run dev'
EOF

    run cleanup_legacy_br_alias
    assert_success

    run cat "$current_home/.acfs/zsh/acfs.zshrc"
    assert_output --partial "alias br='bun run dev'"

    run grep -n "^alias br='bun run dev'$" "$target_home/.acfs/zsh/acfs.zshrc"
    assert_failure

    run cat "$target_home/.acfs/zsh/acfs.zshrc"
    assert_output --partial "# alias br='bun run dev'"
}

@test "generated install_shell: uses minimal loader and Atuin-aware login paths" {
    local generated="$PROJECT_ROOT/scripts/generated/install_shell.sh"

    run grep -F 'loader="$(acfs_zsh_loader_source_line "$acfs_root" "$HOME")"' "$generated"
    assert_success

    run bash -c 'source "$1" --selection-only && acfs_zsh_loader_source_line "$HOME/.acfs" "$HOME"' _ "$PROJECT_ROOT/scripts/lib/state.sh"
    assert_success
    assert_output 'source "$HOME/.acfs/zsh/acfs.zshrc"'

    run grep -F 'acfs_zshrc_is_managed_loader() {' "$generated"
    assert_success

    run grep -F 'source "${ACFS_LIB_DIR:-$HOME/.acfs/scripts/lib}/user.sh"' "$generated"
    assert_success

    run grep -F 'set_default_shell' "$generated"
    assert_success

    run grep -F "grep -q 'ACFS externally-managed shell handoff' ~/.bashrc" "$generated"
    assert_failure

    run grep -F 'grep -q "ACFS loader" ~/.zshrc' "$generated"
    assert_failure

    run grep -F 'echo '\''[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"'\'' >> ~/.zshrc' "$generated"
    assert_failure

    run grep -F 'export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH"' "$generated"
    assert_success

    run grep -F 'grep -Fxq "$legacy_profile_path_line"' "$generated"
    assert_success
}

@test "generated install_cloud: preserves wrangler bun shim fallback" {
    local generated="$PROJECT_ROOT/scripts/generated/install_cloud.sh"

    run grep -F 'command -v node >/dev/null 2>&1' "$generated"
    assert_success

    run grep -F 'exec "$HOME/.bun/bin/bun" x wrangler@latest "$@"' "$generated"
    assert_success

    run grep -F 'acfs_install_executable_into_primary_bin "$wrapper_tmp" "wrangler"' "$generated"
    assert_success
}

@test "generated installers: reject invalid TARGET_HOME and ACFS_BIN_DIR" {
    local generated="$PROJECT_ROOT/scripts/generated/install_all.sh"
    local doctor_checks="$PROJECT_ROOT/scripts/generated/doctor_checks.sh"

    run grep -F '_acfs_validate_target_user "${TARGET_USER}" "TARGET_USER" || exit 1' "$generated"
    assert_success

    run grep -F '[[ "${TARGET_HOME}" == "/" ]]' "$generated"
    assert_success

    run grep -F "Invalid TARGET_HOME for '\${TARGET_USER}': \${TARGET_HOME:-<empty>} (must be an absolute path and cannot be '/')" "$generated"
    assert_success

    run grep -F '[[ "$_acfs_current_home" != "/" ]]' "$generated"
    assert_success

    run grep -F '_ACFS_EXPLICIT_TARGET_HOME="${TARGET_HOME:-}"' "$generated"
    assert_success

    run grep -F '_ACFS_RESOLVED_TARGET_HOME="$(_acfs_resolve_target_home "${TARGET_USER}" "$_ACFS_EXPLICIT_TARGET_HOME" || true)"' "$generated"
    assert_success

    run grep -F 'acfs_generated_target_user_exists() {' "$generated"
    assert_success

    run grep -F 'acfs_generated_default_home_for_new_user() {' "$generated"
    assert_success

    run grep -F 'if [[ -z "$_ACFS_RESOLVED_TARGET_HOME" ]] && [[ $EUID -eq 0 ]] && ! acfs_generated_target_user_exists "${TARGET_USER}"; then' "$generated"
    assert_success

    run grep -F '_ACFS_RESOLVED_TARGET_HOME="$(acfs_generated_default_home_for_new_user "${TARGET_USER}" 2>/dev/null || true)"' "$generated"
    assert_success

    run grep -F 'if [[ -n "$_ACFS_EXPLICIT_TARGET_HOME" ]] && [[ "$_ACFS_EXPLICIT_TARGET_HOME" == /* ]] && [[ "$_ACFS_EXPLICIT_TARGET_HOME" != "/" ]]; then' "$generated"
    assert_success

    run grep -F '_ACFS_RESOLVED_TARGET_HOME="$_ACFS_EXPLICIT_TARGET_HOME"' "$generated"
    assert_success

    run grep -F '_ACFS_RESOLVED_TARGET_HOME="$_acfs_current_home"' "$generated"
    assert_success

    run grep -F 'TARGET_HOME="${HOME%/}"' "$generated"
    assert_failure

    run grep -F '{ [[ -z "$_ACFS_EXPLICIT_TARGET_HOME" ]] || [[ "$_acfs_current_home" == "$_ACFS_EXPLICIT_TARGET_HOME" ]]; }' "$generated"
    assert_success

    run grep -F "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: \${ACFS_BIN_DIR:-<empty>})" "$generated"
    assert_success

    # Doctor checks resolve the account in the shared verifier, so run one: a
    # bad identity or bin directory must be refused before the probe runs.
    local current_user="" passwd_home="" caller_home="" other_home="" bin_dir=""
    current_user="$(id -un)"
    passwd_home="$(getent passwd "$current_user" | cut -d: -f6)"
    caller_home="$(create_temp_dir)"
    other_home="$(create_temp_dir)"

    run_generated_check() {
        local home="$1" user="$2" target_home="$3" target_bin="$4" account_lookup="${5:-real}"
        run env -i PATH="/usr/bin:/bin" HOME="$home" bash --noprofile --norc -c '
            source "$1"
            TARGET_USER="$2" TARGET_HOME="$3" ACFS_BIN_DIR="$4" MODE=vibe
            if [[ "$5" == no-entry ]]; then
                _acfs_getent_passwd_entry() { return 1; }
            fi
            run_manifest_check_command target_user "echo PROBE_RAN HOME=\$HOME" 10
        ' _ "$doctor_checks" "$user" "$target_home" "$target_bin" "$account_lookup"
    }

    run_generated_check "$caller_home" "$current_user" "$other_home" ""
    assert_success
    assert_output "PROBE_RAN HOME=$passwd_home"

    run_generated_check "$caller_home" "Bad User" "$other_home" ""
    assert_failure
    assert_output --partial "Invalid TARGET_USER 'Bad User'"
    refute_output --partial "PROBE_RAN"

    run_generated_check "$caller_home" acfs-no-such-account / ""
    assert_failure
    assert_output --partial "Invalid TARGET_HOME for 'acfs-no-such-account': / (must be an absolute path and cannot be '/')"
    refute_output --partial "PROBE_RAN"

    run_generated_check "$caller_home" acfs-no-such-account "$other_home" ""
    assert_failure
    assert_output --partial "Invalid TARGET_HOME for 'acfs-no-such-account'"
    refute_output --partial "PROBE_RAN"

    for bin_dir in relative/bin /; do
        run_generated_check "$caller_home" "$current_user" "" "$bin_dir"
        assert_failure
        assert_output --partial "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: $bin_dir)"
        refute_output --partial "PROBE_RAN"
    done

    # Without a passwd entry the caller's own HOME counts only if it is a real
    # home and TARGET_HOME does not name another one. Root always uses /root.
    if [[ "$current_user" != root ]]; then
        run_generated_check "$caller_home" "$current_user" "" "" no-entry
        assert_success
        assert_output "PROBE_RAN HOME=$caller_home"

        run_generated_check / "$current_user" "" "" no-entry
        assert_failure
        assert_output --partial "Invalid TARGET_HOME for '$current_user'"
        refute_output --partial "PROBE_RAN"

        run_generated_check "$caller_home" "$current_user" "$other_home" "" no-entry
        assert_failure
        assert_output --partial "Invalid TARGET_HOME for '$current_user'"
        refute_output --partial "PROBE_RAN"
    fi
}

@test "scripts/preflight.sh: resolves identity and passwd data via trusted helpers" {
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"

    run grep -F 'id_bin="$(preflight_system_binary_path id 2>/dev/null || true)"' "$preflight"
    assert_success

    run grep -F 'whoami_bin="$(preflight_system_binary_path whoami 2>/dev/null || true)"' "$preflight"
    assert_success

    run grep -F 'done < <(preflight_getent_passwd_entry 2>/dev/null || true)' "$preflight"
    assert_success

    run grep -F 'passwd_entry="$(preflight_getent_passwd_entry "$user" 2>/dev/null || true)"' "$preflight"
    assert_success

    run grep -F 'current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"' "$preflight"
    assert_failure

    run grep -F 'getent passwd "$user"' "$preflight"
    assert_failure
}

@test "scripts/lib/smoke_test.sh: validates bin dirs via trusted passwd helpers" {
    local smoke_lib="$PROJECT_ROOT/scripts/lib/smoke_test.sh"

    run grep -F 'if [[ -z "$user" ]]; then' "$smoke_lib"
    assert_success

    run grep -F 'done < <(_smoke_getent_passwd_entry 2>/dev/null || true)' "$smoke_lib"
    assert_success

    run grep -F 'done < <(getent passwd 2>/dev/null || true)' "$smoke_lib"
    assert_failure
}

@test "scripts/lib/github_api.sh: validates bin dirs via trusted passwd helpers" {
    local github_api="$PROJECT_ROOT/scripts/lib/github_api.sh"

    run grep -F '_github_api_system_binary_path() {' "$github_api"
    assert_success

    run grep -F '_github_api_getent_passwd_entry() {' "$github_api"
    assert_success

    run grep -F 'done < <(_github_api_getent_passwd_entry 2>/dev/null || true)' "$github_api"
    assert_success

    run grep -F 'done < <(getent passwd 2>/dev/null || true)' "$github_api"
    assert_failure
}

@test "services-setup and wrappers parse passwd homes via helpers" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"
    local global_wrapper="$PROJECT_ROOT/scripts/acfs-global"

    run grep -F 'services_setup_passwd_home_from_entry() {' "$services_setup"
    assert_success

    run grep -F 'home="$(services_setup_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"' "$services_setup"
    assert_success

    run grep -F 'done < <(services_setup_getent_passwd_entry 2>/dev/null || true)' "$services_setup"
    assert_success

    run grep -F 'cut -d: -f6' "$services_setup"
    assert_failure

    run grep -F 'awk -F: -v u=' "$services_setup"
    assert_failure

    run grep -F 'done < <(getent_passwd_entry 2>/dev/null || true)' "$update_wrapper"
    assert_success

    run grep -F 'done < <(getent_passwd_entry 2>/dev/null || true)' "$global_wrapper"
    assert_success

    run grep -F 'cut -d: -f6' "$update_wrapper"
    assert_failure

    run grep -F 'cut -d: -f6' "$global_wrapper"
    assert_failure
}

@test "auxiliary libs parse passwd homes via helpers" {
    local support="$PROJECT_ROOT/scripts/lib/support.sh"
    local status_lib="$PROJECT_ROOT/scripts/lib/status.sh"
    local info="$PROJECT_ROOT/scripts/lib/info.sh"
    local dashboard="$PROJECT_ROOT/scripts/lib/dashboard.sh"
    local export_config="$PROJECT_ROOT/scripts/lib/export-config.sh"
    local cheatsheet="$PROJECT_ROOT/scripts/lib/cheatsheet.sh"
    local continue_lib="$PROJECT_ROOT/scripts/lib/continue.sh"
    local changelog_lib="$PROJECT_ROOT/scripts/lib/changelog.sh"
    local notifications_lib="$PROJECT_ROOT/scripts/lib/notifications.sh"
    local notify_lib="$PROJECT_ROOT/scripts/lib/notify.sh"
    local webhook_lib="$PROJECT_ROOT/scripts/lib/webhook.sh"
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local doctor_fix_lib="$PROJECT_ROOT/scripts/lib/doctor_fix.sh"
    local user_lib="$PROJECT_ROOT/scripts/lib/user.sh"

    run grep -F 'support_passwd_home_from_entry() {' "$support"
    assert_success

    run grep -F 'done < <(support_getent_passwd_entry 2>/dev/null || true)' "$support"
    assert_success

    run grep -F '_status_passwd_home_from_entry() {' "$status_lib"
    assert_success

    run grep -F 'done < <(_status_getent_passwd_entry 2>/dev/null || true)' "$status_lib"
    assert_success

    run grep -F 'info_passwd_home_from_entry() {' "$info"
    assert_success

    run grep -F 'done < <(info_getent_passwd_entry 2>/dev/null || true)' "$info"
    assert_success

    run grep -F 'dashboard_passwd_home_from_entry() {' "$dashboard"
    assert_success

    run grep -F 'done < <(dashboard_getent_passwd_entry 2>/dev/null || true)' "$dashboard"
    assert_success

    run grep -F 'export_passwd_home_from_entry() {' "$export_config"
    assert_success

    run grep -F 'done < <(export_getent_passwd_entry 2>/dev/null || true)' "$export_config"
    assert_success

    run grep -F 'cheatsheet_passwd_home_from_entry() {' "$cheatsheet"
    assert_success

    run grep -F 'done < <(cheatsheet_getent_passwd_entry 2>/dev/null || true)' "$cheatsheet"
    assert_success

    run grep -F 'continue_passwd_home_from_entry() {' "$continue_lib"
    assert_success

    run grep -F 'continue_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true' "$continue_lib"
    assert_success

    run grep -F 'changelog_passwd_home_from_entry() {' "$changelog_lib"
    assert_success

    run grep -F 'changelog_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true' "$changelog_lib"
    assert_success

    run grep -F 'notifications_passwd_home_from_entry() {' "$notifications_lib"
    assert_success

    run grep -F 'notifications_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true' "$notifications_lib"
    assert_success

    run grep -F '_acfs_notify_passwd_home_from_entry() {' "$notify_lib"
    assert_success

    run grep -F '_acfs_notify_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true' "$notify_lib"
    assert_success

    run grep -F 'webhook_passwd_home_from_entry() {' "$webhook_lib"
    assert_success

    run grep -F 'webhook_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true' "$webhook_lib"
    assert_success

    run grep -F '_stack_passwd_home_from_entry() {' "$stack_lib"
    assert_success

    run grep -F '_stack_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true' "$stack_lib"
    assert_success

    run grep -F '_acfs_doctor_passwd_home_from_entry() {' "$doctor_lib"
    assert_success

    run grep -F '_acfs_doctor_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true' "$doctor_lib"
    assert_success

    run grep -F 'doctor_fix_passwd_home_from_entry() {' "$doctor_fix_lib"
    assert_success

    run grep -F 'doctor_fix_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true' "$doctor_fix_lib"
    assert_success

    run grep -F 'user_passwd_home_from_entry() {' "$user_lib"
    assert_success

    run grep -F 'user_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true' "$user_lib"
    assert_success

    run grep -nE 'cut -d: -f6' "$support" "$status_lib" "$info" "$dashboard" "$export_config" "$cheatsheet" "$continue_lib" "$changelog_lib" "$notifications_lib" "$notify_lib" "$webhook_lib" "$stack_lib" "$doctor_lib" "$doctor_fix_lib" "$user_lib"
    assert_failure

    run grep -nE 'awk -F: -v u=|awk -F: -v user=' "$doctor_lib" "$doctor_fix_lib" "$user_lib"
    assert_failure
}

@test "services-setup: probes custom and ACFS bin dirs for target-user commands" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"

    run grep -F "services_setup_validate_target_user() {" "$services_setup"
    assert_success

    run grep -F 'services_setup_validate_target_user "$TARGET_USER" || return 1' "$services_setup"
    assert_success

    run grep -F 'local target_path_prefix="$primary_bin_dir:$TARGET_HOME/.local/bin:$TARGET_HOME/.acfs/bin:$TARGET_HOME/.cargo/bin:$TARGET_HOME/.bun/bin:$TARGET_HOME/.atuin/bin:$TARGET_HOME/go/bin"' "$services_setup"
    assert_success

    run grep -F 'run_as_user env ACFS_TARGET_PATH_PREFIX="$target_path_prefix" bash -c' "$services_setup"
    assert_success

    run grep -F '"$TARGET_HOME/.acfs/bin/$name"' "$services_setup"
    assert_success

    run grep -F "printf '/home/%s\n' \"\$current_user\"" "$services_setup"
    assert_failure

    run grep -F "printf '/home/%s' \"\$user\"" "$services_setup"
    assert_failure

    run grep -F "printf '/home/%s\n' \"\$current_user\"" "$preflight"
    assert_failure

    run grep -F "printf '/home/%s\n' \"\$target_user\"" "$preflight"
    assert_failure
}

@test "services-setup: PostgreSQL service start uses noninteractive sudo" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"

    run grep -F 'sudo_cmd=("$sudo_bin" -n)' "$services_setup"
    assert_success

    run grep -F 'if ! "${sudo_cmd[@]}" "$systemctl_bin" start postgresql; then' "$services_setup"
    assert_success

    run grep -F 'if ! "${sudo_cmd[@]}" "$systemctl_bin" enable postgresql; then' "$services_setup"
    assert_success

    run grep -F 'Could not start PostgreSQL without prompting for sudo' "$services_setup"
    assert_success
}

@test "services-setup: run_as_user ignores function-poisoned whoami on same-user fast path" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local current_user
    local current_home

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    if [[ "$current_user" == "root" ]]; then
        current_home="/root"
    else
        current_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    fi
    current_home="${current_home%/}"
    mkdir -p "$current_home/.local/bin"

    eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_valid_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_getent_passwd_entry()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_bin_dir_for_home()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_resolve_current_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^run_as_user()/,/^}$/p' "$services_setup")"

    export TARGET_USER="$current_user"
    export TARGET_HOME="$current_home"
    export HOME="$current_home"
    export ACFS_BIN_DIR="$current_home/.local/bin"

    whoami() {
        printf 'poisoned-user\n'
    }

    sudo() {
        echo 'sudo should not run' >&2
        return 1
    }

    run run_as_user bash -c 'printf "%s\n" "$HOME"'
    assert_success
    assert_output "$current_home"
}

@test "services-setup: privilege handoff ignores function-poisoned system commands" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local stub_dir
    local safe_sudo
    local marker
    local env_bin
    local bash_bin
    local sh_bin
    stub_dir="$(create_temp_dir)"
    safe_sudo="$stub_dir/sudo"
    marker="$stub_dir/poisoned"
    env_bin="$(command -v env)"
    bash_bin="$(command -v bash)"
    sh_bin="$(command -v sh)"
    export TEST_SERVICES_ENV_BIN="$env_bin"
    export TEST_SERVICES_BASH_BIN="$bash_bin"
    export TEST_SERVICES_SH_BIN="$sh_bin"
    export TEST_SERVICES_SAFE_SUDO="$safe_sudo"
    export TEST_SERVICES_POISON_MARKER="$marker"

    cat > "$safe_sudo" <<'EOF'
#!/usr/bin/env bash
printf 'safe-sudo:%s\n' "$*"
EOF
    chmod +x "$safe_sudo"

    eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_valid_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_bin_dir_for_home()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^run_as_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^run_as_user_shell()/,/^}$/p' "$services_setup")"

    log_error() {
        printf '%s\n' "$*" >&2
    }

    services_setup_resolve_current_user() {
        printf 'calleruser\n'
    }

    services_setup_system_binary_path() {
        case "${1:-}" in
            env) printf '%s\n' "$TEST_SERVICES_ENV_BIN" ;;
            bash) printf '%s\n' "$TEST_SERVICES_BASH_BIN" ;;
            sh) printf '%s\n' "$TEST_SERVICES_SH_BIN" ;;
            sudo) printf '%s\n' "$TEST_SERVICES_SAFE_SUDO" ;;
            runuser|su) return 1 ;;
            *) return 1 ;;
        esac
    }

    env() {
        printf 'env\n' > "$TEST_SERVICES_POISON_MARKER"
        return 99
    }
    sudo() {
        printf 'sudo\n' > "$TEST_SERVICES_POISON_MARKER"
        return 99
    }
    runuser() {
        printf 'runuser\n' > "$TEST_SERVICES_POISON_MARKER"
        return 99
    }
    su() {
        printf 'su\n' > "$TEST_SERVICES_POISON_MARKER"
        return 99
    }

    export TARGET_USER="acfsuser"
    export TARGET_HOME="$stub_dir/home"
    export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    mkdir -p "$ACFS_BIN_DIR"

    run run_as_user printf ok
    assert_success
    assert_output --partial "safe-sudo:-n -u acfsuser -H"
    [[ ! -e "$marker" ]] || fail "function-poisoned command executed: $(<"$marker")"

    run run_as_user_shell 'printf ok'
    assert_success
    assert_output --partial "safe-sudo:-n -u acfsuser -H"
    [[ ! -e "$marker" ]] || fail "function-poisoned command executed: $(<"$marker")"
}

@test "services-setup: run_as_user normalizes env/bash infrastructure argv" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local target_home
    local fake_env
    local fake_bash
    local marker
    local env_bin
    local bash_bin
    local sh_bin

    target_home="$(create_temp_dir)"
    fake_env="$target_home/.local/bin/env"
    fake_bash="$target_home/.local/bin/bash"
    marker="$target_home/poisoned"
    env_bin="$(command -v env)"
    bash_bin="$(command -v bash)"
    sh_bin="$(command -v sh)"
    mkdir -p "$(dirname "$fake_bash")"
    export TEST_SERVICES_TARGET_HOME="$target_home"
    export TEST_SERVICES_MARKER="$marker"
    export TEST_SERVICES_ENV_BIN="$env_bin"
    export TEST_SERVICES_BASH_BIN="$bash_bin"
    export TEST_SERVICES_SH_BIN="$sh_bin"

    cat > "$fake_env" <<'EOF'
#!/bin/sh
printf 'fake-env\n' > "$TEST_SERVICES_MARKER"
exit 99
EOF
    chmod +x "$fake_env"

    cat > "$fake_bash" <<'EOF'
#!/usr/bin/env bash
printf 'fake-bash\n' > "$TEST_SERVICES_MARKER"
exit 99
EOF
    chmod +x "$fake_bash"

    eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_valid_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_bin_dir_for_home()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^run_as_user()/,/^}$/p' "$services_setup")"

    log_error() {
        printf '%s\n' "$*" >&2
    }

    services_setup_resolve_current_user() {
        printf 'acfsuser\n'
    }

    services_setup_system_binary_path() {
        case "${1:-}" in
            env) printf '%s\n' "$TEST_SERVICES_ENV_BIN" ;;
            bash) printf '%s\n' "$TEST_SERVICES_BASH_BIN" ;;
            sh) printf '%s\n' "$TEST_SERVICES_SH_BIN" ;;
            sudo|runuser|su) return 1 ;;
            *) command -v -- "${1:-}" 2>/dev/null || return 1 ;;
        esac
    }

    env() {
        printf 'env\n' > "$TEST_SERVICES_MARKER"
        return 99
    }
    bash() {
        printf 'bash\n' > "$TEST_SERVICES_MARKER"
        return 99
    }
    sh() {
        printf 'sh\n' > "$TEST_SERVICES_MARKER"
        return 99
    }

    export TARGET_USER="acfsuser"
    export TARGET_HOME="$target_home"
    export ACFS_BIN_DIR="$target_home/.local/bin"
    export PATH="$target_home/.local/bin:$PATH"

    run run_as_user env TEST_SERVICES_FLAG=ok bash -c 'printf "%s" "$TEST_SERVICES_FLAG"'
    assert_success
    assert_output "ok"
    [[ ! -e "$marker" ]] || fail "function or PATH-poisoned helper executed: $(<"$marker")"
}

@test "services-setup: init_target_context repairs stale TARGET_HOME from trusted passwd data" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local test_current_user
    local test_trusted_home
    local test_stale_home
    local stale_bun
    local trusted_bun
    local env_home_output

    test_current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    test_trusted_home="$(create_temp_dir)"
    test_stale_home="$(create_temp_dir)"
    stale_bun="$test_stale_home/.local/bin/bun"
    trusted_bun="$test_trusted_home/.local/bin/bun"
    mkdir -p "$test_trusted_home/.local/bin" "$test_trusted_home/.acfs" "$test_stale_home/.local/bin" "$test_stale_home/.acfs"
    touch "$stale_bun" "$trusted_bun"
    chmod +x "$stale_bun" "$trusted_bun"

    eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_valid_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_passwd_home_from_entry()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_bin_dir_for_home()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^find_user_bin()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^init_target_context()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_load_module_selection()/,/^}$/p' "$services_setup")"
    ACFS_SYSTEM_STATE_FILE="$BATS_TEST_TMPDIR/no-system-checkpoint"
    eval "$(sed -n '/^run_as_user()/,/^}$/p' "$services_setup")"

    log_error() {
        printf '%s\n' "$*" >&2
    }

    services_setup_resolve_current_user() {
        printf '%s\n' "$test_current_user"
    }

    services_setup_getent_passwd_entry() {
        if [[ -z "${1:-}" ]]; then
            printf '%s:x:1000:1000::%s:/bin/bash\n' "$test_current_user" "$test_trusted_home"
            printf 'stale-user:x:1001:1001::%s:/bin/bash\n' "$test_stale_home"
            return 0
        fi
        if [[ "${1:-}" == "$test_current_user" ]]; then
            printf '%s:x:1000:1000::%s:/bin/bash\n' "$test_current_user" "$test_trusted_home"
            return 0
        fi
        return 1
    }

    export TARGET_USER="$test_current_user"
    export TARGET_HOME="$test_stale_home"
    export HOME="$test_stale_home"
    export ACFS_BIN_DIR="$test_stale_home/.local/bin"
    export ACFS_HOME="$test_stale_home/.acfs"
    export BUN_BIN="$stale_bun"
    _SERVICES_SETUP_ENV_HOME="$test_stale_home"

    init_target_context

    [[ "$TARGET_HOME" == "$test_trusted_home" ]] || {
        printf 'TARGET_HOME was not repaired: %s\n' "$TARGET_HOME" >&2
        return 1
    }
    [[ "$ACFS_BIN_DIR" != "$test_stale_home/.local/bin" ]] || {
        printf 'ACFS_BIN_DIR still points at stale home\n' >&2
        return 1
    }
    [[ "$ACFS_HOME" == "$test_trusted_home/.acfs" ]] || {
        printf 'ACFS_HOME was not repaired: %s\n' "$ACFS_HOME" >&2
        return 1
    }
    [[ "$BUN_BIN" == "$trusted_bun" ]] || {
        printf 'BUN_BIN was not repaired: %s\n' "$BUN_BIN" >&2
        return 1
    }

    env_home_output="$(run_as_user bash -c 'printf "%s\n" "$HOME"')"
    [[ "$env_home_output" == "$test_trusted_home" ]] || {
        printf 'run_as_user HOME was not repaired: %s\n' "$env_home_output" >&2
        return 1
    }
}

@test "services-setup: init_target_context ignores explicit other-user TARGET_HOME" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local target_home
    local stale_home
    local caller_home
    local stale_bun
    local target_bun
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    caller_home="$(create_temp_dir)"
    stale_bun="$stale_home/.local/bin/bun"
    target_bun="$target_home/.local/bin/bun"

    mkdir -p "$target_home/.local/bin" "$target_home/.acfs" "$stale_home/.local/bin" "$stale_home/.acfs"
    touch "$stale_bun" "$target_bun"
    chmod +x "$stale_bun" "$target_bun"

    eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_valid_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_passwd_home_from_entry()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_bin_dir_for_home()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^find_user_bin()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^init_target_context()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_load_module_selection()/,/^}$/p' "$services_setup")"
    ACFS_SYSTEM_STATE_FILE="$BATS_TEST_TMPDIR/no-system-checkpoint"

    log_error() {
        printf '%s\n' "$*" >&2
    }

    services_setup_getent_passwd_entry() {
        if [[ -z "${1:-}" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$target_home"
            printf 'stale-user:x:1001:1001::%s:/bin/bash\n' "$stale_home"
            return 0
        fi
        if [[ "${1:-}" == "acfstestuser" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$target_home"
            return 0
        fi
        return 1
    }

    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$stale_home"
    export HOME="$caller_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"
    export ACFS_HOME="$stale_home/.acfs"
    export BUN_BIN="$stale_bun"
    _SERVICES_SETUP_ENV_HOME="$caller_home"

    init_target_context

    [[ "$TARGET_HOME" == "$target_home" ]] || {
        printf 'TARGET_HOME was not repaired: %s\n' "$TARGET_HOME" >&2
        return 1
    }
    [[ "$ACFS_BIN_DIR" != "$stale_home/.local/bin" ]] || {
        printf 'ACFS_BIN_DIR still points at stale home\n' >&2
        return 1
    }
    [[ "$ACFS_HOME" == "$target_home/.acfs" ]] || {
        printf 'ACFS_HOME was not repaired: %s\n' "$ACFS_HOME" >&2
        return 1
    }
    [[ "$BUN_BIN" == "$target_bun" ]] || {
        printf 'BUN_BIN was not repaired: %s\n' "$BUN_BIN" >&2
        return 1
    }
}

@test "services-setup: init_target_context fails closed for unresolved target with explicit TARGET_HOME" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local stale_home

    stale_home="$(create_temp_dir)"
    mkdir -p "$stale_home/.local/bin" "$stale_home/.acfs"

    eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_valid_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_passwd_home_from_entry()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_bin_dir_for_home()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^find_user_bin()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^init_target_context()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_load_module_selection()/,/^}$/p' "$services_setup")"
    ACFS_SYSTEM_STATE_FILE="$BATS_TEST_TMPDIR/no-system-checkpoint"

    log_error() {
        printf '%s\n' "$*" >&2
    }

    services_setup_resolve_current_user() {
        printf 'calleruser\n'
    }

    services_setup_getent_passwd_entry() {
        return 1
    }

    export TARGET_USER="missinguser"
    export TARGET_HOME="$stale_home"
    export HOME="$stale_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"
    export ACFS_HOME="$stale_home/.acfs"

    run init_target_context
    assert_failure
    assert_output --partial "Unable to determine home directory for user: missinguser"
}

@test "services-setup: init_target_context honors explicit TARGET_HOME for current target without passwd" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local caller_home
    local stale_home

    caller_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    mkdir -p "$caller_home/.local/bin" "$stale_home/.local/bin" "$stale_home/.acfs"

    eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_valid_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_target_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_passwd_home_from_entry()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_validate_bin_dir_for_home()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^find_user_bin()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^init_target_context()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_load_module_selection()/,/^}$/p' "$services_setup")"
    ACFS_SYSTEM_STATE_FILE="$BATS_TEST_TMPDIR/no-system-checkpoint"

    log_error() {
        printf '%s\n' "$*" >&2
    }

    services_setup_resolve_current_user() {
        printf 'calleruser\n'
    }

    services_setup_getent_passwd_entry() {
        return 1
    }

    export TARGET_USER="calleruser"
    export TARGET_HOME="$stale_home"
    export HOME="$caller_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"
    export ACFS_HOME="$stale_home/.acfs"

    init_target_context
    [[ "$TARGET_HOME" == "$stale_home" ]] || {
        printf 'TARGET_HOME did not preserve explicit same-user home: %s\n' "$TARGET_HOME" >&2
        return 1
    }
}

@test "diagnostic helpers: prepend primary ACFS bin dir and ~/.acfs/bin" {
    local doctor="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local info="$PROJECT_ROOT/scripts/lib/info.sh"
    local status_lib="$PROJECT_ROOT/scripts/lib/status.sh"
    local export_config="$PROJECT_ROOT/scripts/lib/export-config.sh"
    local smoke="$PROJECT_ROOT/scripts/lib/smoke_test.sh"
    local update="$PROJECT_ROOT/scripts/lib/update.sh"

    # /usr/local/go/bin is where the official Go tarball lands (lang.go check).
    run grep -F 'local system_path_prefix="/usr/local/sbin:/usr/local/bin:/usr/local/go/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"' "$doctor"
    assert_success
    run grep -F 'local current_path="${PATH:-$system_path_prefix}"' "$doctor"
    assert_success
    run grep -F 'local seen_path=":$current_path:"' "$doctor"
    assert_success
    run grep -F 'seen_path="${seen_path}${dir}:"' "$doctor"
    assert_success
    run grep -F 'local primary_bin_dir="${ACFS_BIN_DIR:-$primary_home/.local/bin}"' "$doctor"
    assert_success
    run grep -F 'target_path="$target_path_prefix${PATH:+:$PATH}"' "$doctor"
    assert_success
    run grep -F 'local -a target_path_entries=()' "$doctor"
    assert_success
    run grep -F '"$_acfs_doctor_current_home/google-cloud-sdk/bin"' "$doctor"
    assert_success
    run grep -F "Invalid TARGET_USER '\${target_user:-<empty>}' (expected: lowercase user name like 'ubuntu')" "$doctor"
    assert_success
    run grep -F 'target_home="/home/$target_user"' "$doctor"
    assert_failure
    run grep -F '"$sudo_bin" -n "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" PATH="$system_path_prefix" "$bash_bin" -e -o pipefail -c "$cmd"' "$doctor"
    assert_success
    run grep -F 'export PATH="$prefix${current_path:+:$current_path}"' "$doctor"
    assert_success

    run grep -F 'update_sanitize_abs_nonroot_path() {' "$update"
    assert_success
    run grep -F 'local system_path_prefix="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"' "$update"
    assert_success
    run grep -F 'local current_path="${PATH:-$system_path_prefix}"' "$update"
    assert_success
    run grep -F 'local seen_path=":$current_path:"' "$update"
    assert_success
    run grep -F 'sanitized_primary_bin="$(update_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "${HOME:-}" 2>/dev/null || true)"' "$update"
    assert_success
    run grep -F '$HOME/google-cloud-sdk/bin' "$update"
    assert_success
    run grep -F '$target_home/google-cloud-sdk/bin/$tool' "$update"
    assert_success
    run grep -F 'path_prefix=$(IFS=:; echo "${path_entries[*]}")' "$update"
    assert_success
    run grep -F 'local current_state_file=""' "$update"
    assert_success
    run grep -F 'local acfs_home_state_file=""' "$update"
    assert_success
    run grep -F 'local target_state_file=""' "$update"
    assert_success
    run grep -F 'local explicit_bin_dir=""' "$update"
    assert_success
    run grep -F 'local explicit_state_file=""' "$update"
    assert_success
    run grep -F 'local sanitized_acfs_home=""' "$update"
    assert_success
    run grep -F '$current_state_file' "$update"
    assert_success
    run grep -F 'explicit_bin_dir="$(update_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$target_home" 2>/dev/null || true)"' "$update"
    assert_success
    run grep -F 'explicit_state_file="$(update_sanitize_abs_nonroot_path "${ACFS_STATE_FILE:-}" 2>/dev/null || true)"' "$update"
    assert_success
    run grep -F 'sanitized_acfs_home="$(update_sanitize_abs_nonroot_path "${ACFS_HOME:-}" 2>/dev/null || true)"' "$update"
    assert_success
    run grep -F 'user_bin="$(update_default_user_bin_dir 2>/dev/null || true)"' "$update"
    assert_success
    run grep -F 'local -a candidates=()' "$update"
    assert_success
    run grep -F 'configured_bin="$(update_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$target_home" 2>/dev/null || true)"' "$update"
    assert_success
    run grep -F '[[ -n "$target_home" ]] && preferred_src="$target_home/.atuin/bin/atuin"' "$update"
    assert_success
    run grep -F "printf '/home/%s\n'" "$update"
    assert_failure
    run grep -F '$HOME/.atuin/bin/atuin' "$update"
    assert_failure
    run grep -F "printf '%s\n' \"\$HOME/.local/bin\"" "$update"
    assert_failure
    run grep -F '"${ACFS_HOME:-}/state.json"' "$update"
    assert_failure
    run grep -F 'target_state_file="$target_home/.acfs/state.json"' "$update"
    assert_success
    run grep -F 'export PATH="$prefix${current_path:+:$current_path}"' "$update"
    assert_success
    run grep -F 'export PATH="${prefix}:$PATH"' "$update"
    assert_failure

    run grep -F 'primary_bin_dir="$(info_preferred_bin_dir "$base_home" 2>/dev/null || true)"' "$info"
    assert_success
    run grep -F '[[ -n "$primary_bin_dir" ]] || primary_bin_dir="$base_home/.local/bin"' "$info"
    assert_success
    run grep -F '"$base_home/.acfs/bin"' "$info"
    assert_success

    run grep -F 'primary_bin_dir="$(_status_preferred_bin_dir "$base_home" 2>/dev/null || true)"' "$status_lib"
    assert_success
    run grep -F '[[ -n "$primary_bin_dir" ]] || primary_bin_dir="$base_home/.local/bin"' "$status_lib"
    assert_success
    run grep -F '"$base_home/.acfs/bin"' "$status_lib"
    assert_success

    run grep -F 'local primary_bin_dir="${ACFS_BIN_DIR:-$target_home/.local/bin}"' "$export_config"
    assert_success
    run grep -F '"$target_home/.acfs/bin"' "$export_config"
    assert_success

    run grep -F '_smoke_prepend_user_paths "$_SMOKE_TARGET_HOME"' "$smoke"
    assert_success
    run grep -F 'primary_bin_dir="$(_smoke_preferred_bin_dir "$base_home" 2>/dev/null || true)"' "$smoke"
    assert_success
    run grep -F '[[ -n "$primary_bin_dir" ]] || primary_bin_dir="$base_home/.local/bin"' "$smoke"
    assert_success

    run grep -F '"$HOME/.acfs/bin"' "$update"
    assert_success
}

@test "wrappers and nightly update sanitize invalid path env" {
    local nightly="$PROJECT_ROOT/scripts/lib/nightly_update.sh"
    local global_wrapper="$PROJECT_ROOT/scripts/acfs-global"
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"

    run grep -F 'sanitize_abs_nonroot_path()' "$nightly"
    assert_success
    run grep -F 'HOME="$(resolve_current_home)" || {' "$nightly"
    assert_success
    run grep -F 'ACFS_STATE_FILE="$(sanitize_abs_nonroot_path "${ACFS_STATE_FILE:-}" 2>/dev/null || true)"' "$nightly"
    assert_success
    run grep -F 'ACFS_SYSTEM_STATE_FILE="$(sanitize_abs_nonroot_path "${ACFS_SYSTEM_STATE_FILE:-/var/lib/acfs/state.json}" 2>/dev/null || true)"' "$nightly"
    assert_success
    run grep -F 'ACFS_BIN_DIR="$(sanitize_abs_nonroot_path "${ACFS_BIN_DIR:-}" 2>/dev/null || true)"' "$nightly"
    assert_success

    run grep -F 'sanitize_abs_nonroot_path()' "$global_wrapper"
    assert_success
    run grep -F 'resolve_current_home()' "$global_wrapper"
    assert_success
    run grep -F 'ACFS_STATE_FILE="$(sanitize_abs_nonroot_path "${ACFS_STATE_FILE:-}" 2>/dev/null || true)"' "$global_wrapper"
    assert_success
    run grep -F 'ACFS_SYSTEM_STATE_FILE="$(sanitize_abs_nonroot_path "${ACFS_SYSTEM_STATE_FILE:-}" 2>/dev/null || true)"' "$global_wrapper"
    assert_success
    run grep -F 'ACFS_BIN_DIR="$(sanitize_abs_nonroot_path "${ACFS_BIN_DIR:-}" 2>/dev/null || true)"' "$global_wrapper"
    assert_success
    run grep -F 'state_bin_dir="$(read_validated_bin_dir_from_state_file "$ACFS_STATE_FILE" "$runtime_target_home" 2>/dev/null || true)"' "$global_wrapper"
    assert_success
    run grep -F 'ACFS_BIN_DIR="${state_bin_dir:-}"' "$global_wrapper"
    assert_success
    run grep -F 'current_home="$(resolve_current_home 2>/dev/null || true)"' "$global_wrapper"
    assert_success
    run grep -F '[[ -n "$sanitized_state_file" ]] && env_args+=("ACFS_STATE_FILE=$sanitized_state_file")' "$global_wrapper"
    assert_success
    run grep -F '[[ -n "$sanitized_system_state_file" ]] && env_args+=("ACFS_SYSTEM_STATE_FILE=$sanitized_system_state_file")' "$global_wrapper"
    assert_success
    run grep -F '[[ -n "$sanitized_target_home" ]] && env_args+=("HOME=$sanitized_target_home" "TARGET_HOME=$sanitized_target_home")' "$global_wrapper"
    assert_success

    run grep -F 'sanitize_abs_nonroot_path()' "$update_wrapper"
    assert_success
    run grep -F 'resolve_current_home()' "$update_wrapper"
    assert_success
    run grep -F 'ACFS_STATE_FILE="$(sanitize_abs_nonroot_path "${ACFS_STATE_FILE:-}" 2>/dev/null || true)"' "$update_wrapper"
    assert_success
    run grep -F 'ACFS_SYSTEM_STATE_FILE="$(sanitize_abs_nonroot_path "${ACFS_SYSTEM_STATE_FILE:-}" 2>/dev/null || true)"' "$update_wrapper"
    assert_success
    run grep -F 'ACFS_BIN_DIR="$(sanitize_abs_nonroot_path "${ACFS_BIN_DIR:-}" 2>/dev/null || true)"' "$update_wrapper"
    assert_success
    run grep -F 'state_bin_dir="$(read_validated_bin_dir_from_state_file "$ACFS_STATE_FILE" "$runtime_target_home" 2>/dev/null || true)"' "$update_wrapper"
    assert_success
    run grep -F 'ACFS_BIN_DIR="${state_bin_dir:-}"' "$update_wrapper"
    assert_success
    run grep -F 'current_home="$(resolve_current_home 2>/dev/null || true)"' "$update_wrapper"
    assert_success
    run grep -F '[[ -n "$sanitized_state_file" ]] && env_args+=("ACFS_STATE_FILE=$sanitized_state_file")' "$update_wrapper"
    assert_success
    run grep -F '[[ -n "$sanitized_system_state_file" ]] && env_args+=("ACFS_SYSTEM_STATE_FILE=$sanitized_system_state_file")' "$update_wrapper"
    assert_success
    run grep -F '[[ -n "$sanitized_target_home" ]] && env_args+=("HOME=$sanitized_target_home" "TARGET_HOME=$sanitized_target_home")' "$update_wrapper"
    assert_success
}

setup_nightly_update_identity_stubs() {
    init_stub_dir

    cat > "$STUB_DIR/id" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    cat > "$STUB_DIR/getent" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
    cat > "$STUB_DIR/nproc" <<'EOF'
#!/usr/bin/env bash
printf '128\n'
EOF
    cat > "$STUB_DIR/df" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == "--output=avail /" ]]; then
    printf 'Avail\n10485760\n'
else
    exec /usr/bin/df "$@"
fi
EOF
    cat > "$STUB_DIR/awk" <<'EOF'
#!/usr/bin/env bash
case "${*: -1}" in
    /proc/loadavg) printf '0.01\n' ;;
    *) exec /usr/bin/awk "$@" ;;
esac
EOF
    chmod +x "$STUB_DIR/id" "$STUB_DIR/getent" "$STUB_DIR/nproc" "$STUB_DIR/df" "$STUB_DIR/awk"
    printf '%s\n' "$STUB_DIR:/usr/bin:/bin"
}

@test "nightly update state readers ignore PATH-poisoned jq" {
    local nightly="$PROJECT_ROOT/scripts/lib/nightly_update.sh"
    local nightly_path
    local fake_bin
    local marker
    local root_home
    local target_home
    local poison_home
    local system_state

    root_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    poison_home="$(create_temp_dir)"
    fake_bin="$(create_temp_dir)"
    marker="$BATS_TEST_TMPDIR/nightly-fake-jq-used"
    system_state="$root_home/system-state.json"

    mkdir -p \
        "$root_home/.acfs/scripts/lib" \
        "$target_home/.acfs/scripts/lib" \
        "$target_home/.acfs/logs/updates" \
        "$target_home/.local/bin" \
        "$poison_home/.acfs/scripts/lib" \
        "$poison_home/.acfs/logs/updates" \
        "$poison_home/.local/bin"

    cat > "$system_state" <<EOF
{
  "target_home": "$target_home",
  "bin_dir": "$target_home/.local/bin"
}
EOF
    cat > "$fake_bin/jq" <<EOF
#!/usr/bin/env bash
: > "$marker"
case "\$*" in
    *target_home*) printf '%s\n' "$poison_home" ;;
    *bin_dir*) printf '%s\n' "$poison_home/.local/bin" ;;
    *) printf '%s\n' "$poison_home" ;;
esac
EOF
    cat > "$target_home/.local/bin/acfs-update" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--help" ]]; then
  printf '%s\n' 'Usage: acfs-update [--no-self-update]'
  exit 0
fi
printf 'REAL_NIGHTLY HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    cat > "$poison_home/.local/bin/acfs-update" <<'EOF'
#!/usr/bin/env bash
printf 'POISON_NIGHTLY HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    chmod +x "$fake_bin/jq" "$target_home/.local/bin/acfs-update" "$poison_home/.local/bin/acfs-update"

    nightly_path="$(setup_nightly_update_identity_stubs)"
    run env -i PATH="$fake_bin:$nightly_path" HOME="$root_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash "$nightly"

    assert_success
    assert_output --partial "Running: $target_home/.local/bin/acfs-update --yes --quiet --no-self-update"
    assert_output --partial "REAL_NIGHTLY HOME=$target_home TARGET_HOME=$target_home ACFS_HOME=$target_home/.acfs"
    refute_output --partial "POISON_NIGHTLY"
    [[ ! -e "$marker" ]]
}

@test "nightly update state readers clamp multiline jq strings" {
    local nightly="$PROJECT_ROOT/scripts/lib/nightly_update.sh"
    local jq_candidate=""
    local state_file
    local target_home

    for jq_candidate in /usr/bin/jq /bin/jq /usr/local/bin/jq; do
        [[ -x "$jq_candidate" ]] && break
        jq_candidate=""
    done
    [[ -n "$jq_candidate" ]] || skip "system jq required"

    target_home="$(create_temp_dir)"
    state_file="$BATS_TEST_TMPDIR/nightly-state-multiline.json"
    mkdir -p "$target_home/.local/bin"
    cat > "$state_file" <<EOF
{"target_home":"$target_home\n/tmp/poisoned-home","bin_dir":"$target_home/.local/bin\n/tmp/poisoned-bin"}
EOF

    run bash -s -- "$nightly" "$state_file" "$target_home" <<'EOF_NIGHTLY_MULTILINE_STATE'
script="$1"
state_file="$2"
target_home="$3"

eval "$(sed -n '/^sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
eval "$(sed -n '/^system_binary_path()/,/^}$/p' "$script")"
eval "$(sed -n '/^read_state_string_from_file()/,/^}$/p' "$script")"
eval "$(sed -n '/^read_bin_dir_from_state_file()/,/^}$/p' "$script")"
eval "$(sed -n '/^read_target_home_from_state_file()/,/^}$/p' "$script")"

set -euo pipefail
[[ "$(read_bin_dir_from_state_file "$state_file")" == "$target_home/.local/bin" ]]
[[ "$(read_target_home_from_state_file "$state_file")" == "$target_home" ]]
EOF_NIGHTLY_MULTILINE_STATE
    assert_success
}

@test "nightly update honors explicit system state and repairs target runtime home" {
    local nightly="$PROJECT_ROOT/scripts/lib/nightly_update.sh"
    local nightly_path
    local root_home
    local target_home
    local system_state

    root_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    system_state="$root_home/system-state.json"

    mkdir -p \
        "$root_home/.acfs/scripts/lib" \
        "$target_home/.acfs/scripts/lib" \
        "$target_home/.acfs/logs/updates" \
        "$target_home/.local/bin"

    cat > "$root_home/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$target_home/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$system_state" <<EOF
{
  "target_home": "$target_home",
  "bin_dir": "$target_home/.local/bin"
}
EOF
    cat > "$target_home/.local/bin/acfs-update" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--help" ]]; then
  printf '%s\n' 'Usage: acfs-update [--no-self-update]'
  exit 0
fi
printf 'CHILD_HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    chmod +x "$target_home/.local/bin/acfs-update"

    nightly_path="$(setup_nightly_update_identity_stubs)"
    run env -i PATH="$nightly_path" HOME="$root_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash "$nightly"

    assert_success
    assert_output --partial "Running: $target_home/.local/bin/acfs-update --yes --quiet --no-self-update"
    assert_output --partial "CHILD_HOME=$target_home TARGET_HOME=$target_home ACFS_HOME=$target_home/.acfs"
    [[ -f "$target_home/.acfs/logs/updates/nightly-2025-01-01.log" ]]
}

@test "nightly update prefers live target-home updater over stale persisted bin dir" {
    local nightly="$PROJECT_ROOT/scripts/lib/nightly_update.sh"
    local nightly_path
    local root_home
    local target_home
    local stale_home
    local system_state

    root_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    system_state="$root_home/system-state.json"

    mkdir -p         "$root_home/.acfs/scripts/lib"         "$target_home/.acfs/bin"         "$target_home/.acfs/scripts/lib"         "$target_home/.acfs/logs/updates"         "$stale_home/.local/bin"

    cat > "$root_home/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$target_home/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$system_state" <<EOF
{
  "target_home": "$target_home",
  "bin_dir": "$stale_home/.local/bin"
}
EOF
    cat > "$target_home/.acfs/bin/acfs-update" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--help" ]]; then
  printf '%s\n' 'Usage: acfs-update [--no-self-update]'
  exit 0
fi
printf 'LIVE_HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    cat > "$stale_home/.local/bin/acfs-update" <<'EOF'
#!/usr/bin/env bash
printf 'STALE_HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    chmod +x "$target_home/.acfs/bin/acfs-update" "$stale_home/.local/bin/acfs-update"

    nightly_path="$(setup_nightly_update_identity_stubs)"
    run env -i PATH="$nightly_path" HOME="$root_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash "$nightly"

    assert_success
    assert_output --partial "Running: $target_home/.acfs/bin/acfs-update --yes --quiet --no-self-update"
    refute_output --partial "STALE_HOME="
    assert_output --partial "LIVE_HOME=$target_home TARGET_HOME=$target_home ACFS_HOME=$target_home/.acfs"
    [[ -f "$target_home/.acfs/logs/updates/nightly-2025-01-01.log" ]]
}

@test "nightly update falls back to target home binaries when system state omits bin dir" {
    local nightly="$PROJECT_ROOT/scripts/lib/nightly_update.sh"
    local nightly_path
    local root_home
    local target_home
    local system_state

    root_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    system_state="$root_home/system-state.json"

    mkdir -p \
        "$root_home/.acfs/scripts/lib" \
        "$target_home/.acfs/bin" \
        "$target_home/.acfs/scripts/lib" \
        "$target_home/.acfs/logs/updates"

    cat > "$root_home/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$target_home/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$system_state" <<EOF
{
  "target_home": "$target_home"
}
EOF
    cat > "$target_home/.acfs/bin/acfs-update" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--help" ]]; then
  printf '%s\n' 'Usage: acfs-update [--no-self-update]'
  exit 0
fi
printf 'CHILD_HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    chmod +x "$target_home/.acfs/bin/acfs-update"

    nightly_path="$(setup_nightly_update_identity_stubs)"
    run env -i PATH="$nightly_path" HOME="$root_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash "$nightly"

    assert_success
    assert_output --partial "Running: $target_home/.acfs/bin/acfs-update --yes --quiet --no-self-update"
    assert_output --partial "CHILD_HOME=$target_home TARGET_HOME=$target_home ACFS_HOME=$target_home/.acfs"
    [[ -f "$target_home/.acfs/logs/updates/nightly-2025-01-01.log" ]]
}

@test "nightly update honors explicit TARGET_HOME over stale system state" {
    local nightly="$PROJECT_ROOT/scripts/lib/nightly_update.sh"
    local nightly_path
    local root_home
    local target_home
    local stale_home
    local system_state

    root_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    system_state="$root_home/system-state.json"

    mkdir -p         "$root_home/.acfs/scripts/lib"         "$target_home/.acfs/scripts/lib"         "$target_home/.acfs/logs/updates"         "$target_home/.local/bin"         "$stale_home/.acfs/scripts/lib"         "$stale_home/.acfs/logs/updates"         "$stale_home/.local/bin"

    cat > "$root_home/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$target_home/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$stale_home/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$system_state" <<EOF
{
  "target_home": "$stale_home",
  "bin_dir": "$stale_home/.local/bin"
}
EOF
    cat > "$target_home/.local/bin/acfs-update" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--help" ]]; then
  printf '%s\n' 'Usage: acfs-update [--no-self-update]'
  exit 0
fi
printf 'LIVE_NIGHTLY HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    cat > "$stale_home/.local/bin/acfs-update" <<'EOF'
#!/usr/bin/env bash
printf 'STALE_NIGHTLY HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    chmod +x "$target_home/.local/bin/acfs-update" "$stale_home/.local/bin/acfs-update"

    nightly_path="$(setup_nightly_update_identity_stubs)"
    run env -i PATH="$nightly_path" HOME="$root_home" TARGET_HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash "$nightly"

    assert_success
    assert_output --partial "Running: $target_home/.local/bin/acfs-update --yes --quiet --no-self-update"
    refute_output --partial "STALE_NIGHTLY"
    assert_output --partial "LIVE_NIGHTLY HOME=$target_home TARGET_HOME=$target_home ACFS_HOME=$target_home/.acfs"
    [[ -f "$target_home/.acfs/logs/updates/nightly-2025-01-01.log" ]]
}

@test "acfs-update wrapper honors explicit TARGET_HOME over stale system state" {
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"
    local wrapper_dir
    local root_home
    local target_home
    local stale_home
    local system_state
    local current_user

    wrapper_dir="$(create_temp_dir)"
    root_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    system_state="$BATS_TEST_TMPDIR/update-wrapper-system-state.json"
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p "$target_home/.acfs/scripts/lib" "$stale_home/.acfs/scripts/lib"
    cp "$update_wrapper" "$wrapper_dir/acfs-update"
    chmod +x "$wrapper_dir/acfs-update"

    cat > "$target_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'LIVE_SCRIPT HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    cat > "$stale_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'STALE_SCRIPT HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    chmod +x "$target_home/.acfs/scripts/lib/update.sh" "$stale_home/.acfs/scripts/lib/update.sh"

    cat > "$system_state" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$stale_home"
}
EOF

    run env HOME="$root_home" TARGET_HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash "$wrapper_dir/acfs-update"

    assert_success
    refute_output --partial "STALE_SCRIPT"
    assert_output --partial "LIVE_SCRIPT HOME=$target_home TARGET_HOME=$target_home ACFS_HOME=$target_home/.acfs"
}

@test "acfs-update dispatch validation rejects current user with mismatched target home" {
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"
    local current_user
    local target_home
    local stale_home
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"

    eval "$(sed -n '/^sanitize_abs_nonroot_path()/,/^}$/p' "$update_wrapper")"
    eval "$(sed -n '/^is_valid_username()/,/^}$/p' "$update_wrapper")"
    eval "$(sed -n '/^validated_target_user_for_dispatch()/,/^}$/p' "$update_wrapper")"

    resolve_current_user() {
        printf '%s\n' "$TEST_CURRENT_USER"
    }

    resolve_home_for_user() {
        if [[ "${1:-}" == "$TEST_CURRENT_USER" ]]; then
            printf '%s\n' "$TEST_TARGET_HOME"
            return 0
        fi
        return 1
    }

    export TEST_CURRENT_USER="$current_user"
    export TEST_TARGET_HOME="$target_home"
    export TEST_STALE_HOME="$stale_home"
    export HOME="$TEST_STALE_HOME"

    run validated_target_user_for_dispatch "$TEST_CURRENT_USER" "$TEST_STALE_HOME"
    assert_failure

    run validated_target_user_for_dispatch "$TEST_CURRENT_USER" "$TEST_TARGET_HOME"
    assert_success
    assert_output "$TEST_CURRENT_USER"
}

@test "acfs-global dispatch validation rejects current user with mismatched target home" {
    local global_wrapper="$PROJECT_ROOT/scripts/acfs-global"
    local current_user
    local target_home
    local stale_home
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"

    eval "$(sed -n '/^sanitize_abs_nonroot_path()/,/^}$/p' "$global_wrapper")"
    eval "$(sed -n '/^is_valid_username()/,/^}$/p' "$global_wrapper")"
    eval "$(sed -n '/^validated_target_user_for_dispatch()/,/^}$/p' "$global_wrapper")"

    resolve_current_user() {
        printf '%s\n' "$TEST_CURRENT_USER"
    }

    resolve_home_for_user() {
        if [[ "${1:-}" == "$TEST_CURRENT_USER" ]]; then
            printf '%s\n' "$TEST_TARGET_HOME"
            return 0
        fi
        return 1
    }

    export TEST_CURRENT_USER="$current_user"
    export TEST_TARGET_HOME="$target_home"
    export TEST_STALE_HOME="$stale_home"
    export HOME="$TEST_STALE_HOME"

    run validated_target_user_for_dispatch "$TEST_CURRENT_USER" "$TEST_STALE_HOME"
    assert_failure

    run validated_target_user_for_dispatch "$TEST_CURRENT_USER" "$TEST_TARGET_HOME"
    assert_success
    assert_output "$TEST_CURRENT_USER"
}

@test "acfs-update wrapper resolves non-current owner home after owner discovery" {
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"
    local target_home
    target_home="$(create_temp_dir)"
    export TEST_UPDATE_WRAPPER_TARGET_HOME="$target_home"

    mkdir -p "$target_home/.acfs/scripts/lib"
    touch "$target_home/.acfs/scripts/lib/update.sh"

    eval "$(sed -n '/^sanitize_abs_nonroot_path()/,/^}$/p' "$update_wrapper")"
    eval "$(sed -n '/^is_valid_username()/,/^}$/p' "$update_wrapper")"
    eval "$(sed -n '/^find_update_script_for_home()/,/^}$/p' "$update_wrapper")"
    eval "$(sed -n '/^find_update_script_for_user()/,/^}$/p' "$update_wrapper")"

    validated_target_user_for_dispatch() {
        return 1
    }

    resolve_current_user() {
        printf 'caller\n'
    }

    current_home_matches_update_install() {
        return 1
    }

    resolve_home_for_user() {
        if [[ "${1:-}" == "acfsuser" ]]; then
            printf '%s\n' "$TEST_UPDATE_WRAPPER_TARGET_HOME"
            return 0
        fi
        return 1
    }

    unset TARGET_HOME

    run find_update_script_for_user "acfsuser"
    assert_success
    assert_output "$target_home/.acfs/scripts/lib/update.sh"
}

@test "acfs global wrapper resolves non-current owner home after owner discovery" {
    local global_wrapper="$PROJECT_ROOT/scripts/acfs-global"
    local target_home
    target_home="$(create_temp_dir)"
    export TEST_GLOBAL_WRAPPER_TARGET_HOME="$target_home"

    mkdir -p "$target_home/.local/bin"
    touch "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    eval "$(sed -n '/^sanitize_abs_nonroot_path()/,/^}$/p' "$global_wrapper")"
    eval "$(sed -n '/^is_valid_username()/,/^}$/p' "$global_wrapper")"
    eval "$(sed -n '/^find_acfs_bin_for_home()/,/^}$/p' "$global_wrapper")"
    eval "$(sed -n '/^find_acfs_bin()/,/^}$/p' "$global_wrapper")"

    validated_target_user_for_dispatch() {
        return 1
    }

    resolve_current_user() {
        printf 'caller\n'
    }

    current_home_matches_acfs_install() {
        return 1
    }

    resolve_home_for_user() {
        if [[ "${1:-}" == "acfsuser" ]]; then
            printf '%s\n' "$TEST_GLOBAL_WRAPPER_TARGET_HOME"
            return 0
        fi
        return 1
    }

    unset TARGET_HOME

    run find_acfs_bin "acfsuser"
    assert_success
    assert_output "$target_home/.local/bin/acfs"
}

@test "global wrappers clamp multiline state strings from jq" {
    local label
    local wrapper
    local state_file
    local target_home
    local jq_candidate=""

    for jq_candidate in /usr/bin/jq /bin/jq /usr/local/bin/jq; do
        [[ -x "$jq_candidate" ]] && break
        jq_candidate=""
    done
    [[ -n "$jq_candidate" ]] || skip "system jq required"

    target_home="$(create_temp_dir)"
    state_file="$BATS_TEST_TMPDIR/global-wrapper-multiline-state.json"
    mkdir -p "$target_home/.local/bin"
    cat > "$state_file" <<EOF
{"target_home":"$target_home\n/tmp/poisoned-home","bin_dir":"$target_home/.local/bin\n/tmp/poisoned-bin"}
EOF

    while IFS='|' read -r label wrapper; do
        run bash -s -- "$wrapper" "$state_file" "$target_home" <<'EOF_WRAPPER_MULTILINE_STATE'
script="$1"
state_file="$2"
target_home="$3"

eval "$(sed -n '/^sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
eval "$(sed -n '/^system_binary_path()/,/^}$/p' "$script")"
eval "$(sed -n '/^read_state_string()/,/^}$/p' "$script")"
eval "$(sed -n '/^read_target_home_from_state_file()/,/^}$/p' "$script")"
eval "$(sed -n '/^read_bin_dir_from_state_file()/,/^}$/p' "$script")"

set -euo pipefail
[[ "$(read_target_home_from_state_file "$state_file")" == "$target_home" ]]
[[ "$(read_bin_dir_from_state_file "$state_file")" == "$target_home/.local/bin" ]]
EOF_WRAPPER_MULTILINE_STATE
        assert_success "$label wrapper leaked a multiline state value"
    done <<EOF
acfs-update|$PROJECT_ROOT/scripts/acfs-update
acfs-global|$PROJECT_ROOT/scripts/acfs-global
EOF
}

@test "acfs-update wrapper only promotes system state homes with an update script" {
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"
    local stale_home

    stale_home="$(create_temp_dir)"
    mkdir -p "$stale_home/.acfs"

    ACFS_SYSTEM_STATE_FILE="$stale_home/.acfs/state.json"
    resolve_target_home_from_state_hint() { printf '%s\n' "$stale_home"; }
    find_update_script_for_home() { return 1; }
    eval "$(sed -n '/^resolve_live_system_state_home()/,/^}/p' "$update_wrapper")"

    run resolve_live_system_state_home
    assert_failure
}

@test "acfs-update wrapper prefers valid HOME install over stale live system state" {
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"
    local wrapper_dir
    local target_home
    local stale_home
    local system_state
    local current_user

    wrapper_dir="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    system_state="$BATS_TEST_TMPDIR/update-wrapper-live-stale-system-state.json"
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p "$target_home/.acfs/scripts/lib" "$stale_home/.acfs/scripts/lib"
    cp "$update_wrapper" "$wrapper_dir/acfs-update"
    chmod +x "$wrapper_dir/acfs-update"

    cat > "$target_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$target_home"
}
EOF
    cat > "$system_state" <<EOF
{
  "target_home": "$stale_home"
}
EOF
    cat > "$target_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'LIVE_HOME_INSTALL HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    cat > "$stale_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'STALE_SYSTEM_STATE HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    chmod +x "$target_home/.acfs/scripts/lib/update.sh" "$stale_home/.acfs/scripts/lib/update.sh"

    run env HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash "$wrapper_dir/acfs-update" --no-self-update

    assert_success
    refute_output --partial "STALE_SYSTEM_STATE"
    assert_output --partial "LIVE_HOME_INSTALL HOME=$target_home TARGET_HOME=$target_home ACFS_HOME=$target_home/.acfs"
}

@test "acfs global wrapper honors explicit TARGET_HOME over stale system state" {
    local global_wrapper="$PROJECT_ROOT/scripts/acfs-global"
    local wrapper_dir
    local root_home
    local target_home
    local stale_home
    local system_state
    local current_user

    wrapper_dir="$(create_temp_dir)"
    root_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    system_state="$BATS_TEST_TMPDIR/global-wrapper-system-state.json"
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p "$target_home/.local/bin" "$target_home/.acfs" "$stale_home/.local/bin" "$stale_home/.acfs"
    cp "$global_wrapper" "$wrapper_dir/acfs"
    chmod +x "$wrapper_dir/acfs"

    cat > "$target_home/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'LIVE_ACFS HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    cat > "$stale_home/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'STALE_ACFS HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    chmod +x "$target_home/.local/bin/acfs" "$stale_home/.local/bin/acfs"

    cat > "$system_state" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$stale_home"
}
EOF

    run env HOME="$root_home" TARGET_HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash "$wrapper_dir/acfs"

    assert_success
    refute_output --partial "STALE_ACFS"
    assert_output --partial "LIVE_ACFS HOME=$target_home TARGET_HOME=$target_home ACFS_HOME=$target_home/.acfs"
}

@test "acfs global wrapper prefers valid HOME install over stale live system state" {
    local global_wrapper="$PROJECT_ROOT/scripts/acfs-global"
    local wrapper_dir
    local target_home
    local stale_home
    local system_state
    local current_user

    wrapper_dir="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    system_state="$BATS_TEST_TMPDIR/global-wrapper-live-stale-system-state.json"
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p "$target_home/.local/bin" "$target_home/.acfs" "$stale_home/.local/bin" "$stale_home/.acfs"
    cp "$global_wrapper" "$wrapper_dir/acfs"
    chmod +x "$wrapper_dir/acfs"

    cat > "$target_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$target_home"
}
EOF
    cat > "$system_state" <<EOF
{
  "target_home": "$stale_home"
}
EOF
    cat > "$target_home/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'LIVE_HOME_ACFS HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    cat > "$stale_home/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'STALE_SYSTEM_ACFS HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    chmod +x "$target_home/.local/bin/acfs" "$stale_home/.local/bin/acfs"

    run env HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash "$wrapper_dir/acfs"

    assert_success
    refute_output --partial "STALE_SYSTEM_ACFS"
    assert_output --partial "LIVE_HOME_ACFS HOME=$target_home TARGET_HOME=$target_home ACFS_HOME=$target_home/.acfs"
}

@test "global wrappers repair stale ACFS env before cross-user re-exec" {
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"
    local global_wrapper="$PROJECT_ROOT/scripts/acfs-global"
    local wrapper=""
    local function_body=""
    local target_home
    local stale_home
    local fake_sudo
    local label

    for wrapper in "$update_wrapper" "$global_wrapper"; do
        label="${wrapper##*/}"
        target_home="$(create_temp_dir)"
        stale_home="$(create_temp_dir)"
        fake_sudo="$BATS_TEST_TMPDIR/$label-sudo"

        mkdir -p "$target_home/.acfs" "$stale_home/.acfs"
        cat > "$target_home/.acfs/state.json" <<EOF
{
  "target_user": "acfstestuser",
  "target_home": "$target_home"
}
EOF
        cat > "$stale_home/.acfs/state.json" <<EOF
{
  "target_user": "staleuser",
  "target_home": "$stale_home"
}
EOF
        cat > "$fake_sudo" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@"
EOF
        chmod +x "$fake_sudo"

        if [[ "$wrapper" == "$update_wrapper" ]]; then
            function_body="$(sed -n '/^leave_private_folder()/,/^}/p; /^exec_as_target_user()/,/^}/p' "$wrapper")"
        else
            function_body="$(sed -n '/^    leave_private_folder()/,/^    }/p; /^    exec_as_target_user()/,/^    }/p' "$wrapper")"
        fi

        run env -i \
            PATH="/usr/bin:/bin" \
            TARGET_HOME="$target_home" \
            ACFS_HOME="$stale_home/.acfs" \
            ACFS_STATE_FILE="$stale_home/.acfs/state.json" \
            ACFS_SYSTEM_STATE_FILE="$stale_home/.acfs/state.json" \
            TEST_FAKE_SUDO="$fake_sudo" \
            TEST_FUNCTION_BODY="$function_body" \
            bash -c '
                set -euo pipefail
                # acfs-global sets these in the enclosing main() before the call.
                requested_command=""
                _acfs_explicit_state_file=""
                eval "$TEST_FUNCTION_BODY"
                sanitize_abs_nonroot_path() {
                    local path_value="${1:-}"
                    [[ -n "$path_value" ]] || return 1
                    path_value="${path_value%/}"
                    [[ -n "$path_value" ]] || return 1
                    [[ "$path_value" == /* ]] || return 1
                    [[ "$path_value" != "/" ]] || return 1
                    printf "%s\n" "$path_value"
                }
                resolve_current_user() {
                    printf "root\n"
                }
                is_valid_username() {
                    [[ "${1:-}" =~ ^[a-z_][a-z0-9._-]*$ ]]
                }
                validate_target_user_or_die() {
                    is_valid_username "${1:-}" || exit 77
                }
                state_file_matches_target_home() {
                    [[ "${1:-}" == "$TARGET_HOME/.acfs/state.json" ]] && [[ "${2:-}" == "$TARGET_HOME" ]]
                }
                system_binary_path() {
                    case "${1:-}" in
                        env) printf "/usr/bin/env\n" ;;
                        sudo) printf "%s\n" "$TEST_FAKE_SUDO" ;;
                        runuser) return 1 ;;
                        *) return 1 ;;
                    esac
                }
                exec_as_target_user acfstestuser bash /tmp/acfs-child
            '
        assert_success
        assert_output --partial "HOME=$target_home"
        assert_output --partial "TARGET_HOME=$target_home"
        assert_output --partial "ACFS_HOME=$target_home/.acfs"
        assert_output --partial "ACFS_STATE_FILE=$target_home/.acfs/state.json"
        refute_output --partial "ACFS_HOME=$stale_home/.acfs"
        refute_output --partial "ACFS_STATE_FILE=$stale_home/.acfs/state.json"
        refute_output --partial "ACFS_SYSTEM_STATE_FILE=$stale_home/.acfs/state.json"
    done
}

@test "global wrappers use noninteractive sudo for cross-user re-exec" {
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"
    local global_wrapper="$PROJECT_ROOT/scripts/acfs-global"

    run grep -F 'exec "$sudo_bin" -n -u "$user" -H "${cmd_with_env[@]}"' "$update_wrapper"
    assert_success
    run grep -F 'if ! "$sudo_bin" -n -u "$user" -H "$true_bin" 2>/dev/null; then' "$update_wrapper"
    assert_success
    run grep -F 'passwordless sudo is required to run acfs-update as' "$update_wrapper"
    assert_success

    run grep -F 'exec "$sudo_bin" -n -u "$user" -H "${cmd_with_env[@]}"' "$global_wrapper"
    assert_success
    run grep -F 'if ! "$sudo_bin" -n -u "$user" -H "$true_bin" 2>/dev/null; then' "$global_wrapper"
    assert_success
    run grep -F 'passwordless sudo is required to run acfs as' "$global_wrapper"
    assert_success
    run grep -F 'sudo -n -u <user> -H -- \"$0\" [args...]' "$global_wrapper"
    assert_success
}

@test "doctor.sh: exec helper forwards resolved target context after env cleanup" {
    local target_home
    local child_script
    target_home="$(create_temp_dir)"

    mkdir -p "$target_home/.acfs" "$target_home/.local/bin"
    child_script="$target_home/update-child.sh"
    cat > "$child_script" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_USER=%s\n' "${TARGET_USER:-}"
printf 'TARGET_HOME=%s\n' "${TARGET_HOME:-}"
printf 'ACFS_HOME=%s\n' "${ACFS_HOME:-}"
printf 'ACFS_BIN_DIR=%s\n' "${ACFS_BIN_DIR:-}"
printf 'HOME=%s\n' "${HOME:-}"
EOF
    chmod +x "$child_script"

    run env PROJECT_ROOT="$PROJECT_ROOT" bash -c '
        set -euo pipefail
        doctor_lib="$1"
        child_script="$2"
        target_home="$3"

        eval "$(sed -n "/^_acfs_doctor_sanitize_abs_nonroot_path()/,/^}$/p" "$doctor_lib")"
        eval "$(sed -n "/^_acfs_doctor_assign_abs_nonroot_path()/,/^}$/p" "$doctor_lib")"
        eval "$(sed -n "/^_acfs_doctor_system_binary_path()/,/^}$/p" "$doctor_lib")"
        eval "$(sed -n "/^_acfs_doctor_acfs_home_for_home()/,/^}$/p" "$doctor_lib")"
        eval "$(sed -n "/^_acfs_doctor_acfs_home_matches_home()/,/^}$/p" "$doctor_lib")"
        eval "$(sed -n "/^_acfs_doctor_exec_bash_script()/,/^}$/p" "$doctor_lib")"
        # Doctor sets these for every run; this is the default runtime.
        _acfs_doctor_custom_root="" _acfs_doctor_custom_home=""
        _acfs_doctor_custom_user_was_inferred=false

        export HOME="$target_home"
        export TARGET_USER="tester"
        export TARGET_HOME="$target_home"
        export ACFS_HOME="$target_home/.acfs"
        export ACFS_BIN_DIR="$target_home/.local/bin"
        _acfs_doctor_original_home="$target_home"
        _ACFS_DOCTOR_ENV_ACFS_HOME="$target_home/.acfs"
        unset _ACFS_DOCTOR_ENV_TARGET_USER _ACFS_DOCTOR_ENV_TARGET_HOME _ACFS_DOCTOR_ENV_BIN_DIR

        _acfs_doctor_exec_bash_script "$child_script"
    ' _ "$PROJECT_ROOT/scripts/lib/doctor.sh" "$child_script" "$target_home"

    assert_success
    assert_output --partial "TARGET_USER=tester"
    assert_output --partial "TARGET_HOME=$target_home"
    assert_output --partial "ACFS_HOME=$target_home/.acfs"
    assert_output --partial "ACFS_BIN_DIR=$target_home/.local/bin"
    assert_output --partial "HOME=$target_home"
}

@test "ACFS home resolvers honor explicit TARGET_HOME over stale system state" {
    local current_home
    local target_home
    local stale_home
    local system_state
    local label
    local script
    local func
    local expected

    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    system_state="$BATS_TEST_TMPDIR/resolver-system-state.json"

    mkdir -p "$current_home" "$target_home/.acfs" "$stale_home/.acfs"
    printf 'live\n' > "$target_home/.acfs/VERSION"
    printf 'stale\n' > "$stale_home/.acfs/VERSION"
    printf '{}\n' > "$target_home/.acfs/state.json"
    printf '{}\n' > "$stale_home/.acfs/state.json"
    printf '# live\n' > "$target_home/.acfs/CHANGELOG.md"
    printf '# stale\n' > "$stale_home/.acfs/CHANGELOG.md"

    cat > "$system_state" <<EOF
{
  "target_home": "$stale_home"
}
EOF

    while IFS='|' read -r label script func expected; do
        run env -i PATH="/usr/bin:/bin" HOME="$current_home" TARGET_HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash -c 'source "$1" >/dev/null 2>&1; func="$2"; "$func"' _ "$script" "$func"
        assert_success
        assert_output "$expected"
    done <<EOF
status|$PROJECT_ROOT/scripts/lib/status.sh|_status_resolve_acfs_home|$target_home/.acfs
dashboard|$PROJECT_ROOT/scripts/lib/dashboard.sh|dashboard_resolve_acfs_home|$target_home/.acfs
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|resolve_acfs_home|$target_home/.acfs
support|$PROJECT_ROOT/scripts/lib/support.sh|support_resolve_acfs_home|$target_home/.acfs
cheatsheet|$PROJECT_ROOT/scripts/lib/cheatsheet.sh|cheatsheet_resolve_acfs_home|$target_home/.acfs
continue|$PROJECT_ROOT/scripts/lib/continue.sh|get_install_state_file|$target_home/.acfs/state.json
changelog|$PROJECT_ROOT/scripts/lib/changelog.sh|resolve_changelog_acfs_home|$target_home/.acfs
EOF
}

@test "target home resolvers honor explicit TARGET_HOME over stale system state" {
    local current_home
    local target_home
    local stale_home
    local system_state
    local label
    local script
    local func

    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    system_state="$BATS_TEST_TMPDIR/target-home-resolver-system-state.json"

    mkdir -p "$current_home" "$target_home/.acfs" "$stale_home/.acfs"
    printf '{}\n' > "$target_home/.acfs/state.json"
    printf '{}\n' > "$stale_home/.acfs/state.json"

    cat > "$system_state" <<EOF
{
  "target_home": "$stale_home"
}
EOF

    while IFS='|' read -r label script func; do
        run env -i PATH="/usr/bin:/bin" HOME="$current_home" TARGET_HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash -c 'source "$1" >/dev/null 2>&1; func="$2"; "$func" "$3"' _ "$script" "$func" "$target_home/.acfs/state.json"
        assert_success
        assert_output "$target_home"
    done <<EOF
status|$PROJECT_ROOT/scripts/lib/status.sh|_status_resolve_target_home
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|resolve_target_home
support|$PROJECT_ROOT/scripts/lib/support.sh|support_resolve_target_home
info|$PROJECT_ROOT/scripts/lib/info.sh|info_resolve_target_home
EOF
}

@test "context builders and info paths honor explicit TARGET_HOME over stale system state" {
    local current_home
    local target_home
    local stale_home
    local system_state

    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    system_state="$BATS_TEST_TMPDIR/context-builder-system-state.json"

    mkdir -p "$current_home" "$target_home/.acfs" "$stale_home/.acfs"
    printf 'live\n' > "$target_home/.acfs/VERSION"
    printf 'stale\n' > "$stale_home/.acfs/VERSION"
    printf '{}\n' > "$target_home/.acfs/state.json"
    printf '{}\n' > "$stale_home/.acfs/state.json"

    cat > "$system_state" <<EOF
{
  "target_home": "$stale_home"
}
EOF

    run env -i PATH="/usr/bin:/bin" HOME="$current_home" TARGET_HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash -c 'source "$1" >/dev/null 2>&1; printf "data_home=%s\nstate_file=%s\ntarget_home=%s\n" "$(info_get_data_home 2>/dev/null || true)" "$(info_get_install_state_file 2>/dev/null || true)" "$(info_resolve_target_home "$(info_get_install_state_file 2>/dev/null || true)" 2>/dev/null || true)"' _ "$PROJECT_ROOT/scripts/lib/info.sh"
    assert_success
    assert_output --partial "data_home=$target_home/.acfs"
    assert_output --partial "state_file=$target_home/.acfs/state.json"
    assert_output --partial "target_home=$target_home"

    run env -i PATH="/usr/bin:/bin" HOME="$current_home" TARGET_HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash -c 'source "$1" >/dev/null 2>&1; dashboard_prepare_context >/dev/null 2>&1; printf "%s\n" "${_DASHBOARD_RESOLVED_TARGET_HOME:-}"' _ "$PROJECT_ROOT/scripts/lib/dashboard.sh"
    assert_success
    assert_output "$target_home"

    run env -i PATH="/usr/bin:/bin" HOME="$current_home" TARGET_HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash -c 'source "$1" >/dev/null 2>&1; support_initialize_context >/dev/null 2>&1; printf "%s\n" "${SUPPORT_TARGET_HOME:-}"' _ "$PROJECT_ROOT/scripts/lib/support.sh"
    assert_success
    assert_output "$target_home"

    run env -i PATH="/usr/bin:/bin" HOME="$current_home" TARGET_HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash -c 'source "$1" >/dev/null 2>&1; cheatsheet_prepare_context >/dev/null 2>&1; printf "%s\n" "${_CHEATSHEET_RESOLVED_TARGET_HOME:-}"' _ "$PROJECT_ROOT/scripts/lib/cheatsheet.sh"
    assert_success
    assert_output "$target_home"
}

@test "current HOME install resolvers beat stale system state" {
    local target_home
    local stale_home
    local system_state
    local label
    local script
    local func
    local expected

    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    system_state="$BATS_TEST_TMPDIR/current-home-stale-system-state.json"

    mkdir -p "$target_home/.acfs/onboard" "$stale_home/.acfs/onboard"
    cat > "$target_home/.acfs/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$target_home"
}
EOF
    cat > "$stale_home/.acfs/state.json" <<EOF
{
  "target_user": "staleuser",
  "target_home": "$stale_home"
}
EOF
    printf 'live\n' > "$target_home/.acfs/VERSION"
    printf 'stale\n' > "$stale_home/.acfs/VERSION"
    printf '# live\n' > "$target_home/.acfs/CHANGELOG.md"
    printf '# stale\n' > "$stale_home/.acfs/CHANGELOG.md"

    cat > "$system_state" <<EOF
{
  "target_home": "$stale_home"
}
EOF

    while IFS='|' read -r label script func expected; do
        run env -i PATH="/usr/bin:/bin" HOME="$target_home" ACFS_SYSTEM_STATE_FILE="$system_state" bash -c '
            source "$1" >/dev/null 2>&1
            target_home="$2"
            system_state="$3"
            label="$4"
            func="$5"

            case "$label" in
                status)
                    _STATUS_CURRENT_HOME="$target_home"
                    _STATUS_DEFAULT_ACFS_HOME="$target_home/.acfs"
                    _STATUS_SYSTEM_STATE_WAS_EXPLICIT=true
                    _STATUS_SYSTEM_STATE_FILE="$system_state"
                    _STATUS_RESOLVED_ACFS_HOME=""
                    _status_resolve_current_user() { printf "tester\n"; }
                    _status_home_for_user() { [[ "${1:-}" == "tester" ]] && printf "%s\n" "$target_home"; }
                    ;;
                info)
                    _INFO_CURRENT_HOME="$target_home"
                    _INFO_DEFAULT_ACFS_HOME="$target_home/.acfs"
                    _INFO_SYSTEM_STATE_WAS_EXPLICIT=true
                    _INFO_SYSTEM_STATE_FILE="$system_state"
                    _INFO_RESOLVED_ACFS_HOME=""
                    info_resolve_current_user() { printf "tester\n"; }
                    info_home_for_user() { [[ "${1:-}" == "tester" ]] && printf "%s\n" "$target_home"; }
                    ;;
                support)
                    _SUPPORT_CURRENT_HOME="$target_home"
                    _SUPPORT_DEFAULT_ACFS_HOME="$target_home/.acfs"
                    SUPPORT_SYSTEM_STATE_WAS_EXPLICIT=true
                    SUPPORT_SYSTEM_STATE_FILE="$system_state"
                    support_resolve_current_user() { printf "tester\n"; }
                    support_home_for_user() { [[ "${1:-}" == "tester" ]] && printf "%s\n" "$target_home"; }
                    ;;
                dashboard)
                    _DASHBOARD_CURRENT_HOME="$target_home"
                    _DASHBOARD_DEFAULT_ACFS_HOME="$target_home/.acfs"
                    _DASHBOARD_SYSTEM_STATE_WAS_EXPLICIT=true
                    _DASHBOARD_SYSTEM_STATE_FILE="$system_state"
                    _DASHBOARD_RESOLVED_ACFS_HOME=""
                    dashboard_resolve_current_user() { printf "tester\n"; }
                    dashboard_home_for_user() { [[ "${1:-}" == "tester" ]] && printf "%s\n" "$target_home"; }
                    ;;
                export-config)
                    _EXPORT_CURRENT_HOME="$target_home"
                    _EXPORT_DEFAULT_ACFS_HOME="$target_home/.acfs"
                    _EXPORT_SYSTEM_STATE_WAS_EXPLICIT=true
                    _EXPORT_SYSTEM_STATE_FILE="$system_state"
                    _EXPORT_RESOLVED_ACFS_HOME=""
                    export_resolve_current_user() { printf "tester\n"; }
                    home_for_user() { [[ "${1:-}" == "tester" ]] && printf "%s\n" "$target_home"; }
                    ;;
                cheatsheet)
                    _CHEATSHEET_CURRENT_HOME="$target_home"
                    _CHEATSHEET_DEFAULT_ACFS_HOME="$target_home/.acfs"
                    _CHEATSHEET_SYSTEM_STATE_WAS_EXPLICIT=true
                    _CHEATSHEET_SYSTEM_STATE_FILE="$system_state"
                    _CHEATSHEET_RESOLVED_ACFS_HOME=""
                    cheatsheet_resolve_current_user() { printf "tester\n"; }
                    cheatsheet_home_for_user() { [[ "${1:-}" == "tester" ]] && printf "%s\n" "$target_home"; }
                    ;;
                onboard)
                    _ONBOARD_CURRENT_HOME="$target_home"
                    _ONBOARD_DEFAULT_ACFS_HOME="$target_home/.acfs"
                    _ONBOARD_SYSTEM_STATE_FILE="$system_state"
                    _ONBOARD_ACFS_HOME=""
                    _ONBOARD_ACFS_HOME_SOURCE=""
                    _ONBOARD_RUNTIME_HOME=""
                    _ONBOARD_RUNTIME_HOME_SOURCE=""
                    onboard_resolve_current_user() { printf "tester\n"; }
                    onboard_home_for_user() { [[ "${1:-}" == "tester" ]] && printf "%s\n" "$target_home"; }
                    onboard_probe_current_home() {
                        _ONBOARD_ACFS_HOME="$(onboard_resolve_acfs_home 2>/dev/null || true)"
                        onboard_resolve_runtime_home >/dev/null 2>&1 || true
                        printf "%s|%s\n" "${_ONBOARD_ACFS_HOME:-}" "${_ONBOARD_RUNTIME_HOME:-}"
                    }
                    ;;
                continue)
                    _CONTINUE_CURRENT_HOME="$target_home"
                    _CONTINUE_DEFAULT_ACFS_HOME="$target_home/.acfs"
                    _CONTINUE_SYSTEM_STATE_FILE="$system_state"
                    _CONTINUE_STATE_FILE=""
                    _CONTINUE_EXPLICIT_ACFS_HOME=""
                    _CONTINUE_EXPLICIT_TARGET_HOME_RAW=""
                    _CONTINUE_EXPLICIT_TARGET_USER_RAW=""
                    continue_resolve_current_user() { printf "tester\n"; }
                    home_for_user() { [[ "${1:-}" == "tester" ]] && printf "%s\n" "$target_home"; }
                    ;;
                changelog)
                    _CHANGELOG_CURRENT_HOME="$target_home"
                    _CHANGELOG_DEFAULT_ACFS_HOME="$target_home/.acfs"
                    _CHANGELOG_ACFS_HOME="$target_home/.acfs"
                    _CHANGELOG_SYSTEM_STATE_WAS_EXPLICIT=true
                    _CHANGELOG_SYSTEM_STATE_FILE="$system_state"
                    _CHANGELOG_RESOLVED_ACFS_HOME=""
                    changelog_resolve_current_user() { printf "tester\n"; }
                    changelog_home_for_user() { [[ "${1:-}" == "tester" ]] && printf "%s\n" "$target_home"; }
                    ;;
                smoke)
                    _SMOKE_CURRENT_USER="tester"
                    _SMOKE_CURRENT_HOME="$target_home"
                    _SMOKE_DEFAULT_ACFS_HOME="$target_home/.acfs"
                    _SMOKE_SYSTEM_STATE_FILE="$system_state"
                    _smoke_resolve_current_user() { printf "tester\n"; }
                    _smoke_home_for_user() { [[ "${1:-}" == "tester" ]] && printf "%s\n" "$target_home"; }
                    ;;
            esac

            "$func"
        ' _ "$script" "$target_home" "$system_state" "$label" "$func"
        assert_success
        assert_output "$expected"
    done <<EOF
status|$PROJECT_ROOT/scripts/lib/status.sh|_status_resolve_acfs_home|$target_home/.acfs
info|$PROJECT_ROOT/scripts/lib/info.sh|info_get_data_home|$target_home/.acfs
support|$PROJECT_ROOT/scripts/lib/support.sh|support_resolve_acfs_home|$target_home/.acfs
dashboard|$PROJECT_ROOT/scripts/lib/dashboard.sh|dashboard_resolve_acfs_home|$target_home/.acfs
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|resolve_acfs_home|$target_home/.acfs
cheatsheet|$PROJECT_ROOT/scripts/lib/cheatsheet.sh|cheatsheet_resolve_acfs_home|$target_home/.acfs
onboard|$PROJECT_ROOT/packages/onboard/onboard.sh|onboard_probe_current_home|$target_home/.acfs|$target_home
continue|$PROJECT_ROOT/scripts/lib/continue.sh|get_install_state_file|$target_home/.acfs/state.json
changelog|$PROJECT_ROOT/scripts/lib/changelog.sh|resolve_changelog_acfs_home|$target_home/.acfs
smoke|$PROJECT_ROOT/scripts/lib/smoke_test.sh|_smoke_resolve_bootstrap_state_file|$target_home/.acfs/state.json
EOF
}

@test "doctor refuses a stale caller ACFS_HOME when resolving install state" {
    local current_user
    local target_home
    local stale_home
    local stale_user
    local reason
    local resolve_state='
        eval "$(sed -n "1,/^export ACFS_HOME$/p" "$1")"
        printf "TARGET_USER=%s\nTARGET_HOME=%s\nACFS_HOME=%s\n" "$TARGET_USER" "$TARGET_HOME" "$ACFS_HOME"
    '

    current_user="$(id -un)"
    target_home="$(getent passwd "$current_user" | cut -d: -f6)"
    stale_home="$(create_temp_dir)"

    # A complete runtime, so only the identity in its checkpoint can refuse it.
    mkdir -p "$stale_home/.acfs/bin" "$stale_home/.acfs/scripts/lib"
    cp "$PROJECT_ROOT/scripts/lib/doctor.sh" "$stale_home/.acfs/bin/acfs"
    chmod 755 "$stale_home/.acfs" "$stale_home/.acfs/bin" "$stale_home/.acfs/bin/acfs" \
        "$stale_home/.acfs/scripts" "$stale_home/.acfs/scripts/lib"

    # Neither a deleted account nor another installation of the same account.
    while IFS='|' read -r stale_user reason; do
        cat > "$stale_home/.acfs/state.json" <<EOF
{
  "target_user": "$stale_user",
  "target_home": "$stale_home"
}
EOF
        chmod 644 "$stale_home/.acfs/state.json"

        run env -i PATH="/usr/bin:/bin" HOME="$target_home" TARGET_USER="$current_user" TARGET_HOME="$target_home" ACFS_HOME="$stale_home/.acfs" \
            bash -c "$resolve_state" _ "$PROJECT_ROOT/scripts/lib/doctor.sh" </dev/null
        assert_failure
        assert_output --partial "acfs: cannot use custom runtime checkpoint $stale_home/.acfs/state.json: "
        assert_output --partial "$reason"
        refute_output --partial "TARGET_USER="
    done <<EOF
acfs-no-such-account|name not found: 'acfs-no-such-account'
$current_user|custom runtime target home does not match the account
EOF

    run env -i PATH="/usr/bin:/bin" HOME="$target_home" TARGET_USER="$current_user" TARGET_HOME="$target_home" ACFS_HOME="$target_home/.acfs" \
        bash -c "$resolve_state" _ "$PROJECT_ROOT/scripts/lib/doctor.sh"
    assert_success
    assert_output "TARGET_USER=$current_user
TARGET_HOME=$target_home
ACFS_HOME=$target_home/.acfs"
}

@test "home-to-user helpers ignore PATH-poisoned id/whoami/getent shims" {
    local current_user
    local current_home
    local fake_home
    local fake_bin
    local label
    local script
    local func
    local current_home_var

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    if [[ "$current_user" == "root" ]]; then
        current_home="/root"
    else
        current_home="$(getent passwd "$current_user" | cut -d: -f6)"
    fi
    current_home="${current_home%/}"

    fake_home="$(create_temp_dir)"
    fake_bin="$BATS_TEST_TMPDIR/path-poison-bin"
    mkdir -p "$fake_home/.local/bin" "$fake_bin"

    cat > "$fake_bin/id" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "-un" ]]; then
    printf 'poisoned-user\n'
    exit 0
fi
exit 2
EOF
    cat > "$fake_bin/whoami" <<'EOF'
#!/usr/bin/env bash
printf 'poisoned-user\n'
EOF
    cat > "$fake_bin/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]]; then
    printf 'poisoned-user:x:1000:1000::%s:/bin/bash\n' "$fake_home"
    exit 0
fi
exit 2
EOF
    chmod +x "$fake_bin/id" "$fake_bin/whoami" "$fake_bin/getent"

    while IFS='|' read -r label script func current_home_var; do
        run env -i PATH="$fake_bin:/usr/bin:/bin" HOME="$fake_home" bash -s -- "$script" "$label" "$func" "$current_home" "$current_home_var" <<'EOF_HELPER'
script="$1"
label="$2"
func="$3"
current_home="$4"
current_home_var="$5"
case "$label" in
    status)
        eval "$(sed -n "/^_status_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^_status_system_binary_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^_status_resolve_current_user()/,/^}$/p" "$script")"
        eval "$(sed -n "/^_status_read_user_for_home()/,/^}$/p" "$script")"
        ;;
    support)
        eval "$(sed -n "/^support_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^support_system_binary_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^support_resolve_current_user()/,/^}$/p" "$script")"
        eval "$(sed -n "/^support_read_user_for_home()/,/^}$/p" "$script")"
        ;;
    info)
        eval "$(sed -n "/^info_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^info_system_binary_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^info_resolve_current_user()/,/^}$/p" "$script")"
        eval "$(sed -n "/^info_read_user_for_home()/,/^}$/p" "$script")"
        ;;
    export-config)
        eval "$(sed -n "/^export_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^export_system_binary_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^export_resolve_current_user()/,/^}$/p" "$script")"
        eval "$(sed -n "/^read_user_for_home()/,/^}$/p" "$script")"
        ;;
    dashboard)
        eval "$(sed -n "/^dashboard_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^dashboard_system_binary_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^dashboard_resolve_current_user()/,/^}$/p" "$script")"
        eval "$(sed -n "/^dashboard_read_user_for_home()/,/^}$/p" "$script")"
        ;;
    cheatsheet)
        eval "$(sed -n "/^cheatsheet_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^cheatsheet_system_binary_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^cheatsheet_resolve_current_user()/,/^}$/p" "$script")"
        eval "$(sed -n "/^cheatsheet_read_user_for_home()/,/^}$/p" "$script")"
        ;;
esac
export "$current_home_var=$current_home"
"$func" "$current_home"
EOF_HELPER
        assert_success
        assert_output "$current_user"
    done <<EOF
status|$PROJECT_ROOT/scripts/lib/status.sh|_status_read_user_for_home|_STATUS_CURRENT_HOME
support|$PROJECT_ROOT/scripts/lib/support.sh|support_read_user_for_home|_SUPPORT_CURRENT_HOME
info|$PROJECT_ROOT/scripts/lib/info.sh|info_read_user_for_home|_INFO_CURRENT_HOME
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|read_user_for_home|_EXPORT_CURRENT_HOME
dashboard|$PROJECT_ROOT/scripts/lib/dashboard.sh|dashboard_read_user_for_home|_DASHBOARD_CURRENT_HOME
cheatsheet|$PROJECT_ROOT/scripts/lib/cheatsheet.sh|cheatsheet_read_user_for_home|_CHEATSHEET_CURRENT_HOME
EOF
}

@test "bin-dir validators ignore PATH-poisoned getent passwd streams" {
    local current_user
    local current_home
    local fake_home
    local fake_bin
    local fake_bin_dir
    local label
    local script
    local func

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    if [[ "$current_user" == "root" ]]; then
        current_home="/root"
    else
        current_home="$(getent passwd "$current_user" | cut -d: -f6)"
    fi
    current_home="${current_home%/}"

    fake_home="$(create_temp_dir)"
    fake_bin_dir="$current_home/.local/bin"
    fake_bin="$BATS_TEST_TMPDIR/validate-path-poison-bin"
    mkdir -p "$fake_bin"

    cat > "$fake_bin/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]]; then
    printf 'poisoned-user:x:1000:1000::%s:/bin/bash\n' "$fake_home"
    exit 0
fi
exit 2
EOF
    chmod +x "$fake_bin/getent"

    while IFS='|' read -r label script func; do
        run env -i PATH="$fake_bin:/usr/bin:/bin" HOME="$current_home" bash -s -- "$script" "$label" "$func" "$fake_bin_dir" "$current_home" <<'EOF_VALIDATOR'
script="$1"
label="$2"
func="$3"
fake_bin_dir="$4"
current_home="$5"
case "$label" in
    status)
        eval "$(sed -n "/^_status_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^_status_system_binary_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^_status_validate_bin_dir_for_home()/,/^}$/p" "$script")"
        ;;
    info)
        eval "$(sed -n "/^info_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^info_system_binary_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^info_validate_bin_dir_for_home()/,/^}$/p" "$script")"
        ;;
    export-config)
        eval "$(sed -n "/^export_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^export_system_binary_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^export_validate_bin_dir_for_home()/,/^}$/p" "$script")"
        ;;
    cheatsheet)
        eval "$(sed -n "/^cheatsheet_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^cheatsheet_system_binary_path()/,/^}$/p" "$script")"
        eval "$(sed -n "/^cheatsheet_validate_bin_dir_for_home()/,/^}$/p" "$script")"
        ;;
esac
"$func" "$fake_bin_dir" "$current_home"
EOF_VALIDATOR
        assert_success
        assert_output "$fake_bin_dir"
    done <<EOF
status|$PROJECT_ROOT/scripts/lib/status.sh|_status_validate_bin_dir_for_home
info|$PROJECT_ROOT/scripts/lib/info.sh|info_validate_bin_dir_for_home
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|export_validate_bin_dir_for_home
cheatsheet|$PROJECT_ROOT/scripts/lib/cheatsheet.sh|cheatsheet_validate_bin_dir_for_home
EOF
}


@test "continue state-file scan ignores PATH-poisoned getent output" {
    local safe_home
    local poisoned_home
    local safe_bin
    local poison_bin

    safe_home="$(create_temp_dir)"
    poisoned_home="$(create_temp_dir)"
    safe_bin="$BATS_TEST_TMPDIR/continue-safe-bin"
    poison_bin="$BATS_TEST_TMPDIR/continue-poison-bin"

    mkdir -p "$safe_home/.acfs" "$poisoned_home/.acfs" "$safe_bin" "$poison_bin"
    printf '{}\n' > "$safe_home/.acfs/state.json"
    printf '{}\n' > "$poisoned_home/.acfs/state.json"

    cat > "$safe_bin/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]]; then
    printf 'safe-user:x:1000:1000::%s:/bin/bash\n' "$safe_home"
    exit 0
fi
exit 2
EOF
    cat > "$poison_bin/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]]; then
    printf 'poisoned-user:x:1000:1000::%s:/bin/bash\n' "$poisoned_home"
    exit 0
fi
exit 2
EOF
    chmod +x "$safe_bin/getent" "$poison_bin/getent"

    run env -i PATH="$poison_bin:/usr/bin:/bin" SAFE_BIN="$safe_bin" bash -s -- "$PROJECT_ROOT/scripts/lib/continue.sh" <<'EOF_CONTINUE_SCAN'
script="$1"
eval "$(sed -n "/^find_scanned_install_state_file()/,/^}$/p" "$script")"
continue_system_binary_path() {
    local name="${1:-}"
    [[ "$name" == "getent" ]] || return 1
    printf '%s\n' "$SAFE_BIN/getent"
}
find_scanned_install_state_file
EOF_CONTINUE_SCAN
    assert_success
    assert_output "$safe_home/.acfs/state.json"
}

@test "support environment summary ignores PATH-poisoned whoami fallback" {
    local current_user
    local current_home
    local fake_bin
    local bundle_dir
    local acfs_home
    local jq_real

    jq_real="$(command -v jq 2>/dev/null || true)"
    [[ -n "$jq_real" ]] || skip "jq required"

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    if [[ "$current_user" == "root" ]]; then
        current_home="/root"
    else
        current_home="$(getent passwd "$current_user" | cut -d: -f6)"
    fi
    current_home="${current_home%/}"

    fake_bin="$BATS_TEST_TMPDIR/support-path-poison-bin"
    bundle_dir="$(create_temp_dir)"
    acfs_home="$(create_temp_dir)/.acfs"
    mkdir -p "$fake_bin" "$bundle_dir" "$acfs_home"

    cat > "$fake_bin/whoami" <<'EOF'
#!/usr/bin/env bash
printf 'poisoned-user\n'
EOF
    cat > "$fake_bin/jq" <<EOF
#!/usr/bin/env bash
exec "$jq_real" "\$@"
EOF
    chmod +x "$fake_bin/whoami" "$fake_bin/jq"
    printf '0.0.0-test\n' > "$acfs_home/VERSION"

    run env -i PATH="$fake_bin:/usr/bin:/bin" HOME="$current_home" SHELL="/bin/bash" bash -s -- "$PROJECT_ROOT/scripts/lib/support.sh" "$bundle_dir" "$acfs_home" <<'EOF_SUPPORT_ENV'
script="$1"
bundle_dir="$2"
acfs_home="$3"
record_bundle_file() { :; }
log_warn() { :; }
eval "$(sed -n "/^support_system_binary_path()/,/^}$/p" "$script")"
eval "$(sed -n "/^support_resolve_current_user()/,/^}$/p" "$script")"
eval "$(sed -n "/^capture_env_summary()/,/^}$/p" "$script")"
_SUPPORT_CURRENT_HOME="$HOME"
_SUPPORT_ACFS_HOME="$acfs_home"
SUPPORT_TARGET_HOME="$HOME"
SUPPORT_TARGET_USER=""
capture_env_summary "$bundle_dir"
jq -r '.user' "$bundle_dir/environment.json"
EOF_SUPPORT_ENV
    assert_success
    # 182507fe: the summary never collects the username, so a PATH-poisoned
    # whoami result cannot reach the bundle in any field.
    assert_output "<REDACTED:user>"
    run grep -F 'poisoned-user' "$bundle_dir/environment.json"
    assert_failure
}

@test "dashboard serve banner ignores PATH-poisoned whoami fallback" {
    local current_user
    local current_home
    local fake_bin
    local acfs_home
    local port

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    if [[ "$current_user" == "root" ]]; then
        current_home="/root"
    else
        current_home="$(getent passwd "$current_user" | cut -d: -f6)"
    fi
    current_home="${current_home%/}"

    fake_bin="$BATS_TEST_TMPDIR/dashboard-path-poison-bin"
    acfs_home="$(create_temp_dir)/.acfs"
    port=18080
    mkdir -p "$fake_bin" "$acfs_home/dashboard"
    printf '<html></html>\n' > "$acfs_home/dashboard/index.html"

    cat > "$fake_bin/whoami" <<'EOF'
#!/usr/bin/env bash
printf 'poisoned-user\n'
EOF
    cat > "$fake_bin/hostname" <<'EOF'
#!/usr/bin/env bash
printf '203.0.113.9\n'
EOF
    cat > "$fake_bin/lsof" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    cat > "$fake_bin/python3" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$fake_bin/whoami" "$fake_bin/hostname" "$fake_bin/lsof" "$fake_bin/python3"

    run env -i PATH="$fake_bin:/usr/bin:/bin" HOME="$current_home" bash -s -- "$PROJECT_ROOT/scripts/lib/dashboard.sh" "$acfs_home" "$port" "$fake_bin" <<'EOF_DASHBOARD_SERVE'
script="$1"
acfs_home="$2"
port="$3"
fake_bin="$4"
validate_port() { return 0; }
dashboard_generate() { return 0; }
eval "$(sed -n "/^dashboard_system_binary_path()/,/^}$/p" "$script")"
eval "$(sed -n "/^dashboard_resolve_current_user()/,/^}$/p" "$script")"
eval "$(sed -n "/^dashboard_serve()/,/^}$/p" "$script")"
dashboard_system_binary_path() {
    local name="${1:-}"
    case "$name" in
        python3)
            printf '%s/python3\n' "$fake_bin"
            return 0
            ;;
        lsof)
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
_DASHBOARD_ACFS_HOME="$acfs_home"
_DASHBOARD_RESOLVED_TARGET_USER=""
dashboard_serve --port "$port"
EOF_DASHBOARD_SERVE
    assert_success
    [[ "$output" == *"${current_user}@"* ]]
    [[ "$output" != *"poisoned-user@"* ]]
    [[ "$output" != *"203.0.113.9"* ]]
}

@test "dashboard validate_port treats numeric input as decimal" {
    local dashboard="$PROJECT_ROOT/scripts/lib/dashboard.sh"

    run bash -c '
        source "$1"
        set -euo pipefail
        validate_port 8
        validate_port 08
        validate_port 00080
        ! validate_port 0
        ! validate_port 00000
        ! validate_port 65536
        ! validate_port 999999
        ! validate_port abc
    ' _ "$dashboard"

    assert_success
}

@test "dashboard system binary resolver rejects pathlike names" {
    local dashboard="$PROJECT_ROOT/scripts/lib/dashboard.sh"

    run bash -c '
        source "$1"
        set -euo pipefail
        ! dashboard_system_binary_path "."
        ! dashboard_system_binary_path ".."
        ! dashboard_system_binary_path "../bin/sh"
        ! dashboard_system_binary_path "/bin/sh"
        ! dashboard_system_binary_path "sh name"
    ' _ "$dashboard"

    assert_success
}

@test "top-level system binary resolvers reject pathlike names" {
    local label
    local script
    local func

    while IFS='|' read -r label script func; do
        run bash -s -- "$script" "$func" <<'EOF_TOP_LEVEL_RESOLVERS_REJECT_PATHS'
script="$1"
func="$2"
eval "$(sed -n "/^${func}()/,/^}$/p" "$script")"
set -euo pipefail
! "$func" "."
! "$func" ".."
! "$func" "../bin/sh"
! "$func" "/bin/sh"
! "$func" "sh name"
EOF_TOP_LEVEL_RESOLVERS_REJECT_PATHS
        assert_success "$label resolver accepted a pathlike name"
    done <<EOF
preflight|$PROJECT_ROOT/scripts/preflight.sh|preflight_system_binary_path
services-setup|$PROJECT_ROOT/scripts/services-setup.sh|services_setup_system_binary_path
install-workflow|$PROJECT_ROOT/scripts/install-acfs-workflow.sh|workflow_system_binary_path
EOF
}

@test "factory workflow repository_dispatch ssh_target enables disposable real-host runs" {
    local workflow="$PROJECT_ROOT/.github/workflows/installer-factory-e2e.yml"

    run grep -F 'DISPATCH_SSH_TARGET:' "$workflow"
    assert_success
    run grep -F 'github.event.client_payload.ssh_target' "$workflow"
    assert_success
    run grep -F 'effective_ssh_target=' "$workflow"
    assert_success
    run grep -F 'effective_ssh_target:-' "$workflow"
    assert_success
    run grep -F 'ACFS_FACTORY_RUNNER' "$workflow"
    assert_success
    run grep -F "default: \"\"" "$workflow"
    assert_success
    run grep -F 'Leave blank to use ACFS_FACTORY_RUNNER or ubuntu-latest.' "$workflow"
    assert_success
    run grep -F 'QEMU backend requires /dev/kvm' "$workflow"
    assert_success
    run grep -A1 -F 'ACFS_FACTORY_SSH_TARGET:' "$workflow"
    assert_success
    assert_output --partial 'required: false'
    run grep -A1 -F 'ACFS_FACTORY_SSH_PRIVATE_KEY:' "$workflow"
    assert_success
    assert_output --partial 'required: false'
    run grep -F 'real-host factory E2E requires client_payload.ssh_target or ACFS_FACTORY_SSH_TARGET' "$workflow"
    assert_success
    run grep -F 'Skipping real-host factory E2E' "$workflow"
    assert_failure
    run grep -F 'qemu-factory-e2e-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}' "$workflow"
    assert_success
    run grep -F 'factory-e2e-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}' "$workflow"
    assert_success
    run grep -F 'tests/artifacts/qemu-factory-e2e"' "$workflow"
    assert_failure
    run grep -F 'tests/artifacts' "$workflow"
    assert_success
    refute_output --partial 'path: tests/artifacts'
    assert_output --partial 'tests/artifacts/qemu-factory-e2e-${{ github.run_id }}-${{ github.run_attempt }}'
    assert_output --partial 'tests/artifacts/factory-e2e-${{ github.run_id }}-${{ github.run_attempt }}'
    run grep -F 'if-no-files-found: warn' "$workflow"
    assert_success
    assert_output --partial 'if-no-files-found: warn'
}

@test "qemu factory keeps generated SSH private key outside uploaded artifacts" {
    local qemu_script="$PROJECT_ROOT/tests/vm/test_factory_install_qemu.sh"

    run grep -F 'KEY_DIR="${ACFS_QEMU_KEY_DIR:-}"' "$qemu_script"
    assert_success
    run grep -F 'ssh_key="$KEY_DIR/root_ssh_key"' "$qemu_script"
    assert_success
    run grep -F 'path_is_within "$KEY_DIR" "$ARTIFACTS_DIR"' "$qemu_script"
    assert_success
    run grep -F 'path_is_within "$KEY_DIR" "$REPO_ROOT"' "$qemu_script"
    assert_success
    run grep -F 'private SSH keys are not committed or uploaded as artifacts' "$qemu_script"
    assert_success
    run grep -F 'private SSH keys are not uploaded as artifacts' "$qemu_script"
    assert_success
    run grep -F 'ssh_key="$ARTIFACTS_DIR/root_ssh_key"' "$qemu_script"
    assert_failure

    run bash "$qemu_script" --key-dir "$PROJECT_ROOT/tests/artifacts/private-keys"
    assert_failure
    assert_output --partial "private SSH keys are not committed or uploaded as artifacts"
}

@test "factory harness redacts diagnostic artifacts before local upload" {
    local harness="$PROJECT_ROOT/tests/vm/test_factory_install_ubuntu.sh"

    run grep -F 'redact_factory_artifacts()' "$harness"
    assert_success
    # Redaction reads the target user's installed library, whatever the username.
    run grep -F 'local target_home="/home/$ACFS_FACTORY_TARGET_USERNAME"' "$harness"
    assert_success
    run grep -F 'support_lib="$target_home/.acfs/scripts/lib/support.sh"' "$harness"
    assert_success
    run grep -F '/home/ubuntu/' "$harness"
    assert_failure
    run grep -F 'tar -czf "$archive" -C "$FACTORY_REDACTED_ARTIFACT_DIR" .' "$harness"
    assert_success
    run grep -F 'redact_local_factory_artifacts()' "$harness"
    assert_success
    run grep -F 'redact_bundle "$ARTIFACTS_DIR"' "$harness"
    assert_success
    run grep -F -- '--exclude="$archive"' "$harness"
    assert_failure
    run grep -F '"$target_home/.acfs/logs/."' "$harness"
    assert_success
}

@test "remaining direct system binary resolvers reject pathlike names" {
    local label
    local script
    local func

    while IFS='|' read -r label script func; do
        run bash -s -- "$script" "$func" <<'EOF_DIRECT_RESOLVERS_REJECT_PATHS'
script="$1"
func="$2"
eval "$(sed -n "/^${func}()/,/^}$/p" "$script")"
set -euo pipefail
! "$func" "."
! "$func" ".."
! "$func" "../bin/sh"
! "$func" "/bin/sh"
! "$func" "sh name"
EOF_DIRECT_RESOLVERS_REJECT_PATHS
        assert_success "$label resolver accepted a pathlike name"
    done <<EOF
install-early|$PROJECT_ROOT/install.sh|acfs_early_system_binary_path
onboard|$PROJECT_ROOT/packages/onboard/onboard.sh|onboard_system_binary_path
autofix|$PROJECT_ROOT/scripts/lib/autofix.sh|autofix_system_binary_path
changelog|$PROJECT_ROOT/scripts/lib/changelog.sh|changelog_system_binary_path
context|$PROJECT_ROOT/scripts/lib/context.sh|context_system_binary_path
error-tracking|$PROJECT_ROOT/scripts/lib/error_tracking.sh|error_tracking_system_binary_path
github-api|$PROJECT_ROOT/scripts/lib/github_api.sh|_github_api_system_binary_path
nightly-update|$PROJECT_ROOT/scripts/lib/nightly_update.sh|system_binary_path
os-detect|$PROJECT_ROOT/scripts/lib/os_detect.sh|os_detect_system_binary_path
security|$PROJECT_ROOT/scripts/lib/security.sh|acfs_security_system_binary_path
supabase-update|$PROJECT_ROOT/scripts/lib/update.sh|supabase_system_binary_path
user|$PROJECT_ROOT/scripts/lib/user.sh|user_system_binary_path
EOF
}

@test "target binary resolvers reject pathlike names" {
    local label
    local script
    local func

    while IFS='|' read -r label script func; do
        run bash -s -- "$script" "$func" <<'EOF_TARGET_RESOLVERS_REJECT_PATHS'
script="$1"
func="$2"
eval "$(sed -n "/^${func}()/,/^}$/p" "$script")"
set -euo pipefail
! "$func" "."
! "$func" ".."
! "$func" "../bin/sh"
! "$func" "/bin/sh"
! "$func" "sh name"
EOF_TARGET_RESOLVERS_REJECT_PATHS
        assert_success "$label resolver accepted a pathlike name"
    done <<EOF
install|$PROJECT_ROOT/install.sh|binary_path
preflight|$PROJECT_ROOT/scripts/preflight.sh|preflight_binary_path
services-setup|$PROJECT_ROOT/scripts/services-setup.sh|find_user_bin
onboard|$PROJECT_ROOT/packages/onboard/onboard.sh|onboard_runtime_binary_path
stack|$PROJECT_ROOT/scripts/lib/stack.sh|_stack_target_command_path
update|$PROJECT_ROOT/scripts/lib/update.sh|update_binary_path
doctor|$PROJECT_ROOT/scripts/lib/doctor.sh|doctor_binary_path
github-api|$PROJECT_ROOT/scripts/lib/github_api.sh|_github_api_binary_path
info|$PROJECT_ROOT/scripts/lib/info.sh|info_binary_path
smoke|$PROJECT_ROOT/scripts/lib/smoke_test.sh|_smoke_binary_path
status|$PROJECT_ROOT/scripts/lib/status.sh|_status_binary_path
EOF
}

@test "command existence helpers reject pathlike names" {
    local label
    local script
    local func

    while IFS='|' read -r label script func; do
        run bash -s -- "$script" "$func" <<'EOF_COMMAND_EXISTS_REJECTS_PATHS'
script="$1"
func="$2"
eval "$(sed -n "/^${func}()/,/^}$/p" "$script")"
set -euo pipefail
! "$func"
! "$func" "."
! "$func" ".."
! "$func" "../bin/sh"
! "$func" "/bin/sh"
! "$func" "sh name"
EOF_COMMAND_EXISTS_REJECTS_PATHS
        assert_success "$label command-exists helper accepted a pathlike name"
    done <<EOF
install|$PROJECT_ROOT/install.sh|command_exists
install-helpers|$PROJECT_ROOT/scripts/lib/install_helpers.sh|command_exists
install-helpers-target|$PROJECT_ROOT/scripts/lib/install_helpers.sh|command_exists_as_target
services-setup-target|$PROJECT_ROOT/scripts/services-setup.sh|user_command_exists
stack|$PROJECT_ROOT/scripts/lib/stack.sh|_stack_command_exists
update|$PROJECT_ROOT/scripts/lib/update.sh|cmd_exists
EOF
}

@test "dashboard serve uses trusted resolver for subprocesses" {
    local dashboard="$PROJECT_ROOT/scripts/lib/dashboard.sh"

    run grep -F 'command -v hostname' "$dashboard"
    assert_failure
    run grep -F 'command -v lsof' "$dashboard"
    assert_failure
    run grep -F 'command -v python3' "$dashboard"
    assert_failure
    run grep -F 'command -v python ' "$dashboard"
    assert_failure
}

@test "dashboard state parser ignores PATH-poisoned jq" {
    local dashboard="$PROJECT_ROOT/scripts/lib/dashboard.sh"
    local fake_bin
    local marker
    local state_file

    fake_bin="$BATS_TEST_TMPDIR/dashboard-fake-jq-bin"
    marker="$BATS_TEST_TMPDIR/dashboard-fake-jq-used"
    state_file="$BATS_TEST_TMPDIR/dashboard-state.json"
    mkdir -p "$fake_bin"
    cat > "$fake_bin/jq" <<EOF
#!/usr/bin/env bash
printf '/tmp/poisoned-home\n'
: > "$marker"
EOF
    chmod +x "$fake_bin/jq"
    cat > "$state_file" <<'EOF'
{"target_home":"/tmp/real-home","target_user":"realuser"}
EOF

    run env -i PATH="$fake_bin:/usr/bin:/bin" HOME="$HOME" bash -c '
        source "$1"
        set -euo pipefail
        [[ "$(dashboard_read_state_string "$2" target_home)" == "/tmp/real-home" ]]
        [[ ! -e "$3" ]]
    ' _ "$dashboard" "$state_file" "$marker"

    assert_success
}

@test "info and status system binary resolvers reject pathlike names" {
    local info="$PROJECT_ROOT/scripts/lib/info.sh"
    local status="$PROJECT_ROOT/scripts/lib/status.sh"

    run bash -c '
        source "$1"
        source "$2"
        set -euo pipefail
        ! info_system_binary_path "."
        ! info_system_binary_path ".."
        ! info_system_binary_path "../bin/sh"
        ! info_system_binary_path "/bin/sh"
        ! info_system_binary_path "sh name"
        ! _status_system_binary_path "."
        ! _status_system_binary_path ".."
        ! _status_system_binary_path "../bin/sh"
        ! _status_system_binary_path "/bin/sh"
        ! _status_system_binary_path "sh name"
    ' _ "$info" "$status"

    assert_success
}

@test "info and status state parsers ignore PATH-poisoned jq" {
    local info="$PROJECT_ROOT/scripts/lib/info.sh"
    local status="$PROJECT_ROOT/scripts/lib/status.sh"
    local fake_bin
    local marker
    local state_file

    fake_bin="$BATS_TEST_TMPDIR/info-status-fake-jq-bin"
    marker="$BATS_TEST_TMPDIR/info-status-fake-jq-used"
    state_file="$BATS_TEST_TMPDIR/info-status-state.json"
    mkdir -p "$fake_bin"
    cat > "$fake_bin/jq" <<EOF
#!/usr/bin/env bash
printf '/tmp/poisoned-home\n'
: > "$marker"
EOF
    chmod +x "$fake_bin/jq"
    cat > "$state_file" <<'EOF'
{"target_home":"/tmp/real-home","target_user":"realuser","bin_dir":"/tmp/real-home/.local/bin","last_updated":"2026-05-05T00:00:00Z"}
EOF

    run env -i PATH="$fake_bin:/usr/bin:/bin" HOME="$HOME" bash -c '
        source "$1"
        source "$2"
        set -euo pipefail
        [[ "$(info_read_state_string "$3" target_home)" == "/tmp/real-home" ]]
        [[ "$(_status_read_state_string "$3" target_home)" == "/tmp/real-home" ]]
        [[ "$(_status_read_last_update_ts "$3")" == "2026-05-05T00:00:00Z" ]]
        [[ ! -e "$4" ]]
    ' _ "$info" "$status" "$state_file" "$marker"

    assert_success
}

@test "info and status JSON helpers use trusted jq resolver" {
    local info="$PROJECT_ROOT/scripts/lib/info.sh"
    local status="$PROJECT_ROOT/scripts/lib/status.sh"

    run grep -F 'command -v jq' "$info" "$status"
    assert_failure
}

@test "read-only helper system binary resolvers reject pathlike names" {
    local label
    local script
    local func

    while IFS='|' read -r label script func; do
        run bash -s -- "$script" "$func" <<'EOF_RESOLVER_REJECTS_PATHS'
script="$1"
func="$2"
eval "$(sed -n "/^${func}()/,/^}$/p" "$script")"
set -euo pipefail
! "$func" "."
! "$func" ".."
! "$func" "../bin/sh"
! "$func" "/bin/sh"
! "$func" "sh name"
EOF_RESOLVER_REJECTS_PATHS
        assert_success "$label resolver accepted a pathlike name"
    done <<EOF
support|$PROJECT_ROOT/scripts/lib/support.sh|support_system_binary_path
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|export_system_binary_path
cheatsheet|$PROJECT_ROOT/scripts/lib/cheatsheet.sh|cheatsheet_system_binary_path
continue|$PROJECT_ROOT/scripts/lib/continue.sh|continue_system_binary_path
EOF
}

@test "read-only helper state parsers ignore PATH-poisoned jq" {
    local fake_bin
    local marker
    local state_file
    local label
    local script
    local resolver
    local parser

    fake_bin="$BATS_TEST_TMPDIR/readonly-helper-fake-jq-bin"
    marker="$BATS_TEST_TMPDIR/readonly-helper-fake-jq-used"
    state_file="$BATS_TEST_TMPDIR/readonly-helper-state.json"
    mkdir -p "$fake_bin"
    cat > "$fake_bin/jq" <<EOF
#!/usr/bin/env bash
printf '/tmp/poisoned-home\n'
: > "$marker"
EOF
    chmod +x "$fake_bin/jq"
    cat > "$state_file" <<'EOF'
{"target_home":"/tmp/real-home","target_user":"realuser"}
EOF

    while IFS='|' read -r label script resolver parser; do
        run env -i PATH="$fake_bin:/usr/bin:/bin" HOME="$HOME" bash -s -- "$script" "$resolver" "$parser" "$state_file" "$marker" <<'EOF_READONLY_STATE'
script="$1"
resolver="$2"
parser="$3"
state_file="$4"
marker="$5"
eval "$(sed -n "/^${resolver}()/,/^}$/p" "$script")"
eval "$(sed -n "/^${parser}()/,/^}$/p" "$script")"
set -euo pipefail
[[ "$("$parser" "$state_file" target_home)" == "/tmp/real-home" ]]
[[ ! -e "$marker" ]]
EOF_READONLY_STATE
        assert_success "$label parser used PATH-poisoned jq"
    done <<EOF
support|$PROJECT_ROOT/scripts/lib/support.sh|support_system_binary_path|support_read_state_string
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|export_system_binary_path|read_state_string_from_file
cheatsheet|$PROJECT_ROOT/scripts/lib/cheatsheet.sh|cheatsheet_system_binary_path|cheatsheet_read_state_string
continue|$PROJECT_ROOT/scripts/lib/continue.sh|continue_system_binary_path|read_state_string_from_state
EOF
}

@test "read-only helper JSON parsers use trusted jq resolver" {
    local support="$PROJECT_ROOT/scripts/lib/support.sh"
    local export_config="$PROJECT_ROOT/scripts/lib/export-config.sh"
    local cheatsheet="$PROJECT_ROOT/scripts/lib/cheatsheet.sh"
    local continue_script="$PROJECT_ROOT/scripts/lib/continue.sh"

    run grep -F 'command -v jq' "$support" "$export_config" "$cheatsheet" "$continue_script"
    assert_failure
}

@test "doctor and smoke system binary resolvers reject pathlike names" {
    local label
    local script
    local func

    while IFS='|' read -r label script func; do
        run bash -s -- "$script" "$func" <<'EOF_DOCTOR_RESOLVER_REJECTS_PATHS'
script="$1"
func="$2"
eval "$(sed -n "/^${func}()/,/^}$/p" "$script")"
set -euo pipefail
! "$func" "."
! "$func" ".."
! "$func" "../bin/sh"
! "$func" "/bin/sh"
! "$func" "sh name"
EOF_DOCTOR_RESOLVER_REJECTS_PATHS
        assert_success "$label resolver accepted a pathlike name"
    done <<EOF
doctor|$PROJECT_ROOT/scripts/lib/doctor.sh|_acfs_doctor_system_binary_path
doctor-fix|$PROJECT_ROOT/scripts/lib/doctor_fix.sh|doctor_fix_system_binary_path
smoke|$PROJECT_ROOT/scripts/lib/smoke_test.sh|_smoke_system_binary_path
EOF
}

@test "doctor JSON string helper ignores PATH-poisoned jq" {
    local doctor="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local fake_bin
    local marker
    local state_file

    fake_bin="$BATS_TEST_TMPDIR/doctor-fake-jq-bin"
    marker="$BATS_TEST_TMPDIR/doctor-fake-jq-used"
    state_file="$BATS_TEST_TMPDIR/doctor-state.json"
    mkdir -p "$fake_bin"
    cat > "$fake_bin/jq" <<EOF
#!/usr/bin/env bash
printf '/tmp/poisoned-home\n'
: > "$marker"
EOF
    chmod +x "$fake_bin/jq"
    cat > "$state_file" <<'EOF'
{"target_home":"/tmp/real-home","target_user":"realuser","bin_dir":"/tmp/real-home/.local/bin"}
EOF

    run env -i PATH="$fake_bin:/usr/bin:/bin" HOME="$HOME" bash -s -- "$doctor" "$state_file" "$marker" <<'EOF_DOCTOR_JSON_HELPER'
script="$1"
state_file="$2"
marker="$3"
eval "$(sed -n '/^_acfs_doctor_system_binary_path()/,/^}$/p' "$script")"
eval "$(sed -n '/^_acfs_doctor_read_json_string_key()/,/^}$/p' "$script")"
set -euo pipefail
[[ "$(_acfs_doctor_read_json_string_key "$state_file" target_home)" == "/tmp/real-home" ]]
[[ "$(_acfs_doctor_read_json_string_key "$state_file" target_user)" == "realuser" ]]
[[ ! -e "$marker" ]]
EOF_DOCTOR_JSON_HELPER

    assert_success
}

@test "doctor state bootstrap uses trusted JSON helper for target context" {
    local doctor="$PROJECT_ROOT/scripts/lib/doctor.sh"

    run grep -F 'TARGET_USER="$(jq -r' "$doctor"
    assert_failure
    run grep -F 'TARGET_HOME="$(jq -r' "$doctor"
    assert_failure
    run grep -F 'ACFS_BIN_DIR="$(jq -r' "$doctor"
    assert_failure
}

@test "doctor startup metadata batches one real JSON parse per state file" {
    local doctor="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local fixture="$BATS_TEST_TMPDIR/doctor-batched-state"
    mkdir -p "$fixture"
    printf '%s\n' '{"target_user":"tester","target_home":"/home/tester","bin_dir":"/home/tester/.local/bin","mode":"safe"}' > "$fixture/first.json"
    printf '%s\n' '{"target_user":"second","target_home":"/home/second","bin_dir":"/home/second/.local/bin","mode":"vibe"}' > "$fixture/second.json"
    cat > "$fixture/jq" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' parsed >> "$ACFS_TEST_STATE_PARSES"
exec /usr/bin/jq "$@"
EOF
    chmod +x "$fixture/jq"
    run env -i PATH=/usr/bin:/bin HOME="$HOME" ACFS_TEST_STATE_PARSES="$fixture/parses" bash -s -- "$doctor" "$fixture" <<'EOF'
set -euo pipefail
doctor="$1"; fixture="$2"
eval "$(sed -n '/^_acfs_doctor_read_json_string_key()/,/^}$/p' "$doctor")"
eval "$(sed -n '/^_acfs_doctor_assign_state_string()/,/^}$/p' "$doctor")"
_acfs_doctor_system_binary_path() { [[ "$1" == jq ]] && printf '%s\n' "$fixture/jq"; }
_ACFS_DOCTOR_STATE_PATHS=(); _ACFS_DOCTOR_STATE_VALUES=()
value=""
for state in first second; do
    for key in target_user target_home bin_dir mode; do
        _acfs_doctor_assign_state_string value "$fixture/$state.json" "$key"
        [[ -n "$value" ]]
    done
done
[[ "$(wc -l < "$fixture/parses")" -eq 2 ]]
_acfs_doctor_assign_state_string value "$fixture/first.json" target_user
[[ "$value" == tester ]]
_acfs_doctor_assign_state_string value "$fixture/second.json" target_home
[[ "$value" == /home/second ]]
[[ "$(wc -l < "$fixture/parses")" -eq 2 ]]
EOF
    assert_success
}

@test "doctor startup metadata preserves per-key results for unusual and legacy state" {
    local doctor="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local fixture="$BATS_TEST_TMPDIR/doctor-state-values"
    mkdir -p "$fixture"
    python3 - "$fixture" <<'PY'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
values = ["tester", "", "null", None, 3, False, [], {}, " leading \tvalue\n\n", "one\ntwo", "caf\u00e9", "prefix\u0000suffix", "$(touch never-execute)"]
for number, value in enumerate(values):
    (root / (str(number) + '.json')).write_text(json.dumps(dict.fromkeys(['target_user', 'target_home', 'bin_dir', 'mode'], value)))
(root / 'stream.json').write_text('{"target_user":"first"}\n{"target_user":"second"}\n')
(root / 'legacy.json').write_text('{"target_user":"legacy", "target_home":"/home/legacy", broken}')
PY
    run env -i PATH=/usr/bin:/bin HOME="$HOME" bash -s -- "$doctor" "$fixture" <<'EOF'
set -euo pipefail
doctor="$1"; fixture="$2"
eval "$(sed -n '/^_acfs_doctor_system_binary_path()/,/^}$/p' "$doctor")"
eval "$(sed -n '/^_acfs_doctor_read_json_string_key()/,/^}$/p' "$doctor")"
eval "$(sed -n '/^_acfs_doctor_assign_state_string()/,/^}$/p' "$doctor")"
_ACFS_DOCTOR_STATE_PATHS=(); _ACFS_DOCTOR_STATE_VALUES=()
for state in "$fixture"/*.json; do
    for key in target_user target_home bin_dir mode; do
        expected="$(_acfs_doctor_read_json_string_key "$state" "$key" || true)"
        actual=previous; result=0
        _acfs_doctor_assign_state_string actual "$state" "$key" || result=$?
        [[ "$actual" == "$expected" ]] || { printf '%s\n' "Mismatch: $state $key"; exit 1; }
        if [[ -n "$expected" ]]; then [[ "$result" -eq 0 ]]; else [[ "$result" -eq 1 ]]; fi
    done
done
EOF
    assert_success
}

@test "doctor startup metadata keeps optional jq fallback and refuses evaluated destinations" {
    local doctor="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local state="$BATS_TEST_TMPDIR/doctor-no-jq.json"
    printf '%s\n' '{"target_user":"legacy", "target_home":"/home/legacy"}' > "$state"
    run env -i PATH=/usr/bin:/bin HOME="$HOME" bash -s -- "$doctor" "$state" <<'EOF'
set -euo pipefail
doctor="$1"; state="$2"
eval "$(sed -n '/^_acfs_doctor_read_json_string_key()/,/^}$/p' "$doctor")"
eval "$(sed -n '/^_acfs_doctor_assign_state_string()/,/^}$/p' "$doctor")"
_acfs_doctor_system_binary_path() { case "$1" in jq) return 1;; sed|head) printf '/usr/bin/%s\n' "$1";; esac; }
_ACFS_DOCTOR_STATE_PATHS=(); _ACFS_DOCTOR_STATE_VALUES=()
expected="$(_acfs_doctor_read_json_string_key "$state" target_user)"
value=previous
_acfs_doctor_assign_state_string value "$state" target_user
[[ "$value" == "$expected" ]]
result=0; _acfs_doctor_assign_state_string value "$state.missing" target_user || result=$?
[[ "$result" -eq 1 && -z "$value" ]]
marker="$state.evaluated"
bad='value[$(printf bad > "'"$marker"'")]'
result=0; _acfs_doctor_assign_state_string "$bad" "$state" target_user || result=$?
[[ "$result" -eq 2 && ! -e "$marker" ]]
result=0; _acfs_doctor_assign_state_string _acfs_state_value "$state" target_user || result=$?
[[ "$result" -eq 2 ]]
EOF
    assert_success
}

@test "doctor startup metadata ignores PATH-poisoned jq during the batched read" {
    local doctor="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local fixture="$BATS_TEST_TMPDIR/doctor-state-poison"
    mkdir -p "$fixture/bin"
    printf '%s\n' '{"target_user":"tester","target_home":"/home/tester","bin_dir":"/home/tester/.local/bin","mode":"safe"}' > "$fixture/state.json"
    cat > "$fixture/bin/jq" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' used > "$ACFS_TEST_POISON"
EOF
    chmod +x "$fixture/bin/jq"
    run env -i PATH="$fixture/bin:/usr/bin:/bin" HOME="$HOME" ACFS_TEST_POISON="$fixture/poisoned" bash -s -- "$doctor" "$fixture" <<'EOF'
set -euo pipefail
doctor="$1"; fixture="$2"
eval "$(sed -n '/^_acfs_doctor_system_binary_path()/,/^}$/p' "$doctor")"
eval "$(sed -n '/^_acfs_doctor_read_json_string_key()/,/^}$/p' "$doctor")"
eval "$(sed -n '/^_acfs_doctor_assign_state_string()/,/^}$/p' "$doctor")"
_ACFS_DOCTOR_STATE_PATHS=(); _ACFS_DOCTOR_STATE_VALUES=()
value=""
_acfs_doctor_assign_state_string value "$fixture/state.json" target_user
[[ "$value" == tester && ! -e "$fixture/poisoned" ]]
EOF
    assert_success
}

@test "dashboard generate failure clears cleanup RETURN trap under set -u" {
    local acfs_home
    local fake_info
    local test_home

    acfs_home="$(create_temp_dir)/.acfs"
    fake_info="$(create_temp_dir)/info.sh"
    test_home="$(create_temp_dir)"
    mkdir -p "$acfs_home/dashboard"

    cat > "$fake_info" <<'EOF'
#!/usr/bin/env bash
exit 7
EOF
    chmod +x "$fake_info"

    run env -i PATH="/usr/bin:/bin" HOME="$test_home" ACFS_HOME="$acfs_home" bash -s -- "$PROJECT_ROOT/scripts/lib/dashboard.sh" "$fake_info" "$acfs_home" <<'EOF_DASHBOARD_TRAP'
set -euo pipefail
script="$1"
fake_info="$2"
acfs_home="$3"

source "$script"
set -euo pipefail

find_info_script() {
    printf '%s\n' "$fake_info"
}

dashboard_prepare_context() {
    _DASHBOARD_ACFS_HOME="$acfs_home"
}

dashboard_generate --force >/dev/null 2>&1 || true
source /dev/null
trap -p RETURN
EOF_DASHBOARD_TRAP

    assert_success
    assert_output ""
}

@test "username helpers and wrappers allow dotted usernames and validate before re-exec" {
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"
    local global_wrapper="$PROJECT_ROOT/scripts/acfs-global"
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local onboard="$PROJECT_ROOT/packages/onboard/onboard.sh"

    run grep -F '[[ "$username" =~ ^[a-z_][a-z0-9._-]*$ ]]' "$update_wrapper"
    assert_success

    run grep -F '[[ "$username" =~ ^[a-z_][a-z0-9._-]*$ ]]' "$global_wrapper"
    assert_success

    run grep -F "validate_target_user_or_die \"\$user\"" "$update_wrapper"
    assert_success

    run grep -F "validate_target_user_or_die \"\$user\"" "$global_wrapper"
    assert_success

    run grep -F '[[ "$username" =~ ^[a-z_][a-z0-9._-]*$ ]]' "$preflight"
    assert_success

    run grep -F '[[ "$user" =~ ^[a-z_][a-z0-9._-]*$ ]]' "$services_setup"
    assert_success

    run grep -F 'onboard_passwd_home_from_entry() {' "$onboard"
    assert_success

    run grep -F 'home_candidate="$(onboard_lookup_passwd_home "$user" 2>/dev/null || true)"' "$onboard"
    assert_success

    run grep -F 'home_candidate="$(onboard_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"' "$onboard"
    assert_success

    run grep -F 'done < <(onboard_getent_passwd_entry 2>/dev/null || true)' "$onboard"
    assert_success

    run grep -F 'jq_bin="$(onboard_system_binary_path jq 2>/dev/null || true)"' "$onboard"
    assert_success

    run grep -F 'sed_bin="$(onboard_system_binary_path sed 2>/dev/null || true)"' "$onboard"
    assert_success

    run grep -F 'cut -d: -f6' "$onboard"
    assert_failure

    run grep -F 'awk -F: -v u=' "$onboard"
    assert_failure

    run grep -F "printf '/home/%s\n' \"\$user\"" "$onboard"
    assert_failure
}

@test "onboard_home_for_user prefers passwd home over stale cached current home" {
    local onboard="$PROJECT_ROOT/packages/onboard/onboard.sh"
    local passwd_home
    local stale_home

    passwd_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"

    eval "$(sed -n '/^onboard_sanitize_abs_nonroot_path()/,/^}$/p' "$onboard")"
    eval "$(sed -n '/^onboard_passwd_home_from_entry()/,/^}$/p' "$onboard")"
    eval "$(sed -n '/^onboard_lookup_passwd_home()/,/^}$/p' "$onboard")"
    eval "$(sed -n '/^onboard_home_for_user()/,/^}$/p' "$onboard")"

    onboard_resolve_current_user() { printf 'tester\n'; }
    onboard_getent_passwd_entry() {
        if [[ "${1:-}" == "tester" ]]; then
            printf 'tester:x:1000:1000::%s:/bin/bash\n' "$passwd_home"
            return 0
        fi
        return 1
    }

    _ONBOARD_CURRENT_HOME="$stale_home"
    export HOME="$stale_home"

    run onboard_home_for_user "tester"
    assert_success
    assert_output "$passwd_home"

    onboard_getent_passwd_entry() { return 1; }

    run onboard_home_for_user "tester"
    assert_success
    assert_output "$stale_home"
}

@test "stack run-as-user helper validates target context and preserves repaired env" {
    local stack="$PROJECT_ROOT/scripts/lib/stack.sh"

    run grep -F '_stack_validate_target_user "$target_user" || return 1' "$stack"
    assert_success
    run grep -F 'printf -v target_path_prefix_q' "$stack"
    assert_success
    run grep -F 'wrapped_cmd+=" export PATH=$target_path_prefix_q:$system_path_prefix:\$PATH; set -o pipefail; cd \"\$HOME\" || exit 1; $cmd"' "$stack"
    assert_success
}

@test "stack run-as-user treats target PATH as inert shell data" {
    local marker="$BATS_TEST_TMPDIR/stack-path-pwn"
    local poisoned_home="$BATS_TEST_TMPDIR/home-\$(printf pwn > $marker)"

    mkdir -p "$poisoned_home/.local/bin"
    export HOME="$poisoned_home"
    export TARGET_HOME="$poisoned_home"
    export ACFS_BIN_DIR="$poisoned_home/.local/bin"
    unset TARGET_USER

    source_lib "stack"
    _stack_resolve_current_user() {
        printf 'ubuntu\n'
    }

    run _stack_run_as_user "printf 'ok\n'"
    assert_success
    assert_output "ok"
    [[ ! -e "$marker" ]] || fail "_stack_run_as_user executed target PATH as shell source"
}

@test "stack fallback CASS installer uses target-owned TMPDIR" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"
    local test_umask="" directory="" created_tmpdir=""

    run grep -F '_stack_run_verified_installer_with_target_tmpdir "$tool" --easy-mode --verify' "$stack_lib"
    assert_success

    source_lib "security"
    source_lib "stack"
    _stack_run_as_user() (
        umask "$test_umask"
        HOME="$TARGET_HOME" bash -c "$1"
    )
    for test_umask in 002 022; do
        TARGET_HOME="$BATS_TEST_TMPDIR/stack-umask-$test_umask"
        mkdir -m 700 "$TARGET_HOME"
        run _stack_prepare_target_installer_tmpdir cass
        assert_success
        created_tmpdir="$output"
        [[ "$created_tmpdir" == "$TARGET_HOME/.cache/acfs/installer-tmp/cass."* ]]
        for directory in "$TARGET_HOME/.cache" "$TARGET_HOME/.cache/acfs" \
            "$TARGET_HOME/.cache/acfs/installer-tmp" "$created_tmpdir"; do
            [[ "$(stat -c '%u:%a' "$directory")" == "$(id -u):700" ]]
        done
    done
}

@test "stack helpers can trust explicitly resolved TARGET_HOME for doctor/update repairs" {
    source_lib "stack"

    local target_home="$BATS_TEST_TMPDIR/target-home"
    local target_am="$target_home/mcp_agent_mail/am"
    mkdir -p "$(dirname "$target_am")"
    cat > "$target_am" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$target_am"

    export TARGET_USER="ubuntu"
    export TARGET_HOME="$target_home"
    export ACFS_BIN_DIR="/home/ubuntu/.local/bin"
    export ACFS_STACK_TRUST_TARGET_HOME=true

    run _stack_agent_mail_cli_path
    assert_success
    assert_output "$target_am"
}

@test "stack MCP Agent Mail installer skips upstream setup and waits on ACFS service" {
    source_lib "stack"

    local args_file="$BATS_TEST_TMPDIR/mcp-agent-mail-installer.args"
    local target_home="$BATS_TEST_TMPDIR/target-home"
    mkdir -p "$target_home"

    export TARGET_USER="$(id -un)"
    export TARGET_HOME="$target_home"
    export ACFS_STACK_TRUST_TARGET_HOME=true

    _stack_tool_ready() { return 1; }
    _stack_is_installed() {
        [[ -f "$target_home/.installed-am" ]]
    }
    _stack_run_verified_installer_with_env() {
        printf '%s\n' "$*" > "$args_file"
        : > "$target_home/.installed-am"
        return 0
    }
    _stack_repair_agent_mail_cli_symlink() { return 0; }
    _stack_configure_agent_mail_service() {
        : > "$target_home/.configured-agent-mail-service"
        return 0
    }
    _stack_wait_for_agent_mail_health() {
        : > "$target_home/.waited-agent-mail-health"
        return 0
    }

    run install_mcp_agent_mail
    assert_success
    grep -Fq "mcp_agent_mail AM_INSTALL_SKIP_MCP_SETUP=1" "$args_file"
    grep -Fq "AM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1" "$args_file"
    grep -Fq -- "--dest $target_home/mcp_agent_mail --yes" "$args_file"
    [[ -f "$target_home/.configured-agent-mail-service" ]]
    [[ -f "$target_home/.waited-agent-mail-health" ]]
}

@test "stack SLB installer leaves the Go PATH to acfs.zshrc instead of editing ~/.zshrc" {
    local stack="$PROJECT_ROOT/scripts/lib/stack.sh"

    # ef833d97 dropped the ~/.zshrc probe/append: acfs.zshrc already exports
    # $HOME/go/bin, so stack.sh must not read or rewrite the user's ~/.zshrc.
    run grep -F 'export PATH="$HOME/go/bin:$PATH"' "$PROJECT_ROOT/acfs/zsh/acfs.zshrc"
    assert_success

    run grep -F 'zshrc' "$stack"
    assert_failure

    run grep -F "grep -q 'export PATH=.*\$HOME/go/bin' ~/.zshrc" "$stack"
    assert_failure
}

@test "run-as-user helper libs reject invalid TARGET_USER before sudo" {
    export TARGET_USER="../bad user"
    export TARGET_HOME="/home/tester"
    export ACFS_BIN_DIR="/home/tester/.local/bin"

    source_lib "stack"
    spy_command "sudo"
    run _stack_run_as_user env
    assert_failure
    assert_output --partial "Invalid TARGET_USER '../bad user'"
    [[ ! -s "$STUB_DIR/sudo.log" ]] || fail "_stack_run_as_user should not invoke sudo for invalid TARGET_USER"
}

@test "helper home resolvers ignore stale explicit TARGET_HOME" {
    local current_user
    local resolved_home
    local stale_home
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    [[ -n "$current_user" ]] || fail "Unable to resolve current user"
    resolved_home="$(getent passwd "$current_user" | cut -d: -f6)"
    [[ -n "$resolved_home" && -d "$resolved_home" ]] || fail "Unable to resolve current user home"
    stale_home="$BATS_TEST_TMPDIR/stale-target-home"
    mkdir -p "$stale_home"

    export TARGET_USER="$current_user"
    export TARGET_HOME="$stale_home"
    export HOME="$stale_home"

    source_lib "stack"
    run _stack_target_home "$current_user"
    assert_success
    assert_output "$resolved_home"
}

@test "helper target-home resolvers do not let current HOME override explicit TARGET_HOME without passwd" {
    local current_home
    local target_home

    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    export TARGET_USER="tester"
    export TARGET_HOME="$target_home"
    export HOME="$current_home"
    unset ACFS_BIN_DIR ACFS_INITIAL_ENV_HOME _UPDATE_INITIAL_ENV_HOME SUDO_USER

    source_lib "stack"
    _stack_resolve_current_user() { printf 'tester\n'; }
    _stack_getent_passwd_entry() { return 2; }
    run _stack_target_home "tester"
    assert_success
    assert_output "$target_home"

    export TARGET_HOME="$current_home"
    run _stack_target_home "tester"
    assert_success
    assert_output "$current_home"
    export TARGET_HOME="$target_home"

    source_lib "autofix"
    autofix_resolve_current_user() { printf 'tester\n'; }
    autofix_lookup_passwd_home() { return 1; }
    run autofix_runtime_home
    assert_success
    assert_output "$target_home"
}

@test "helper home resolvers ignore pre-repair HOME after update.sh fixes HOME" {
    local current_user
    local resolved_home
    local stale_home

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    [[ -n "$current_user" ]] || fail "Unable to resolve current user"
    resolved_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    [[ -n "$resolved_home" && -d "$resolved_home" ]] || fail "Unable to resolve current user home"
    stale_home="$BATS_TEST_TMPDIR/stale-initial-env-home"
    mkdir -p "$stale_home/.local/bin"

    export TARGET_USER="$current_user"
    export TARGET_HOME="$stale_home"
    export HOME="$resolved_home"
    export ACFS_INITIAL_ENV_HOME="$stale_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"

    source_lib "stack"
    run _stack_target_home "$current_user"
    assert_success
    assert_output "$resolved_home"

    source_lib "autofix"
    run autofix_runtime_home
    assert_success
    assert_output "$resolved_home"
}

@test "helper home resolvers prefer TARGET_USER passwd over stale TARGET_HOME and ACFS_BIN_DIR" {
    local current_user
    local resolved_home
    local caller_home
    local stale_home

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    [[ -n "$current_user" ]] || fail "Unable to resolve current user"
    resolved_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    [[ -n "$resolved_home" && -d "$resolved_home" ]] || fail "Unable to resolve current user home"
    caller_home="$(create_temp_dir)"
    stale_home="$BATS_TEST_TMPDIR/stale-target-home-with-bin"
    mkdir -p "$stale_home/.local/bin"

    export TARGET_USER="$current_user"
    export TARGET_HOME="$stale_home"
    export HOME="$caller_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"

    source_lib "stack"
    run _stack_target_home "$current_user"
    assert_success
    assert_output "$resolved_home"

    source_lib "autofix"
    run autofix_runtime_home
    assert_success
    assert_output "$resolved_home"
}

@test "autofix runtime homes fail closed for unresolved target with stale TARGET_HOME" {
    local stale_home

    stale_home="$(create_temp_dir)"
    export TARGET_USER="missinguser"
    export TARGET_HOME="$stale_home"
    export HOME="$stale_home"
    unset SUDO_USER

    source_lib "autofix"
    source_lib "autofix_existing"

    autofix_resolve_current_user() {
        printf 'calleruser\n'
    }

    autofix_lookup_passwd_home() {
        return 1
    }

    run autofix_runtime_home
    assert_failure
    assert_output ""

    run autofix_existing_runtime_home
    assert_failure
    assert_output ""
}

@test "helper home resolvers prefer root home over stale explicit TARGET_HOME" {
    local stale_home
    stale_home="$BATS_TEST_TMPDIR/stale-root-target-home"
    mkdir -p "$stale_home/.local/bin"

    export TARGET_USER="root"
    export TARGET_HOME="$stale_home"
    export HOME="$stale_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"

    run env TARGET_USER="root" TARGET_HOME="$stale_home" HOME="$stale_home" ACFS_BIN_DIR="$stale_home/.local/bin" bash -c 'source "$1"; printf "%s\n" "$HOME"' _ "$PROJECT_ROOT/scripts/lib/update.sh"
    assert_success
    assert_output "/root"

    run update_target_home "root"
    assert_success
    assert_output "/root"

    source_lib "stack"
    run _stack_target_home "root"
    assert_success
    assert_output "/root"

    source_lib "autofix"
    run autofix_runtime_home
    assert_success
    assert_output "/root"

    source_lib "github_api"
    run _github_api_runtime_home
    assert_success
    assert_output "/root"
}

@test "helper home resolvers ignore function-poisoned passwd and identity shims" {
    local current_user
    local current_home
    local poisoned_home

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    [[ "$current_user" != "root" ]] || skip "requires non-root current user"
    current_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    current_home="${current_home%/}"
    poisoned_home="$(create_temp_dir)"

    export TARGET_USER=""
    export TARGET_HOME=""
    export HOME="$current_home"

    getent() {
        if [[ "$1" == "passwd" && "$2" == "$current_user" ]]; then
            printf '%s:x:1000:1000::%s:/bin/bash\n' "$current_user" "$poisoned_home"
            return 0
        fi
        command getent "$@"
    }

    id() {
        if [[ "$1" == "-un" ]]; then
            printf 'poisoned-user\n'
            return 0
        fi
        command id "$@"
    }

    whoami() {
        printf 'poisoned-user\n'
    }

    source_lib "stack"
    run _stack_target_home "$current_user"
    assert_success
    assert_output "$current_home"
}

@test "run-as-user helper libs ignore function-poisoned whoami on same-user fast path" {
    local current_user
    local current_home

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    [[ "$current_user" != "root" ]] || skip "requires non-root current user"
    current_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    current_home="${current_home%/}"
    mkdir -p "$current_home/.local/bin"

    export TARGET_USER="$current_user"
    export TARGET_HOME="$current_home"
    export HOME="$current_home"
    export ACFS_BIN_DIR="$current_home/.local/bin"

    whoami() {
        printf 'poisoned-user\n'
    }

    source_lib "stack"
    spy_command "sudo"
    run _stack_run_as_user 'printf "%s\n" "$HOME"'
    assert_success
    assert_output "$current_home"
    [[ ! -s "$STUB_DIR/sudo.log" ]] || fail "_stack_run_as_user should not invoke sudo for same-user fast path"
}

@test "run-as-user helper libs ignore function-poisoned privilege helpers" {
    local target_home
    local safe_sudo
    local bash_bin
    local marker

    target_home="$(create_temp_dir)"
    safe_sudo="$target_home/safe-sudo"
    bash_bin="$(command -v bash)"
    marker="$target_home/poisoned"
    mkdir -p "$target_home/.local/bin"
    export TARGET_USER="acfsuser"
    export TARGET_HOME="$target_home"
    export ACFS_BIN_DIR="$target_home/.local/bin"
    export TEST_PRIV_TARGET_HOME="$target_home"
    export TEST_PRIV_SAFE_SUDO="$safe_sudo"
    export TEST_PRIV_BASH_BIN="$bash_bin"
    export TEST_PRIV_MARKER="$marker"

    cat > "$safe_sudo" <<'EOF'
#!/usr/bin/env bash
printf 'safe-sudo:%s\n' "$*"
EOF
    chmod +x "$safe_sudo"

    bash() {
        printf 'bash\n' > "$TEST_PRIV_MARKER"
        return 99
    }
    sudo() {
        printf 'sudo\n' > "$TEST_PRIV_MARKER"
        return 99
    }
    runuser() {
        printf 'runuser\n' > "$TEST_PRIV_MARKER"
        return 99
    }
    su() {
        printf 'su\n' > "$TEST_PRIV_MARKER"
        return 99
    }

    source_lib "stack"
    _stack_resolve_current_user() { printf 'calleruser\n'; }
    _stack_target_home() { printf '%s\n' "$TEST_PRIV_TARGET_HOME"; }
    _stack_target_bin_dir() { printf '%s\n' "$TEST_PRIV_TARGET_HOME/.local/bin"; }
    _stack_system_binary_path() {
        case "${1:-}" in
            bash) printf '%s\n' "$TEST_PRIV_BASH_BIN" ;;
            sudo) printf '%s\n' "$TEST_PRIV_SAFE_SUDO" ;;
            runuser|su) return 1 ;;
            *) command -v -- "${1:-}" 2>/dev/null || return 1 ;;
        esac
    }
    run _stack_run_as_user "printf ok"
    assert_success
    assert_output --partial "safe-sudo:-n -u acfsuser -H"
    [[ ! -e "$marker" ]] || fail "_stack_run_as_user executed function-poisoned helper: $(<"$marker")"
}

@test "helper bin-dir selectors ignore function-poisoned getent passwd streams" {
    local current_user
    local current_home
    local fake_home
    local fake_bin_dir

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    current_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    current_home="${current_home%/}"
    fake_home="$(create_temp_dir)"
    fake_bin_dir="$fake_home/.local/bin"
    mkdir -p "$fake_bin_dir" "$current_home/.local/bin"

    export TARGET_USER="$current_user"
    export TARGET_HOME="$current_home"
    export HOME="$current_home"
    export ACFS_BIN_DIR="$fake_bin_dir"

    getent() {
        if [[ "$1" == "passwd" ]]; then
            printf 'poisoned-user:x:1000:1000::%s:/bin/bash\n' "$fake_home"
            return 0
        fi
        command getent "$@"
    }

    source_lib "stack"
    run _stack_target_bin_dir "$current_user"
    assert_success
    assert_output "$current_home/.local/bin"
}

@test "services-setup: resolve_home_dir prefers current HOME over guessed standard path" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local resolved_home
    resolved_home="$(create_temp_dir)"

    eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_resolve_current_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_getent_passwd_entry()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$services_setup")"

    export HOME="$resolved_home"

    services_setup_resolve_current_user() {
        printf 'tester\n'
    }

    services_setup_getent_passwd_entry() {
        return 1
    }

    run resolve_home_dir "tester"
    assert_success
    assert_output "$resolved_home"
}

@test "services-setup: resolve_home_dir does not let current HOME override explicit target home" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local current_home
    local target_home

    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_resolve_current_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_getent_passwd_entry()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$services_setup")"

    export HOME="$current_home"

    services_setup_resolve_current_user() {
        printf 'tester\n'
    }

    services_setup_getent_passwd_entry() {
        return 1
    }

    run resolve_home_dir "tester" "$target_home"
    assert_failure

    run resolve_home_dir "tester" "$current_home"
    assert_success
    assert_output "$current_home"
}

@test "services-setup: resolve_current_home fails closed when HOME is invalid and passwd lookup fails" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"

    eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_resolve_current_user()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_getent_passwd_entry()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_passwd_home_from_entry()/,/^}$/p' "$services_setup")"
    eval "$(sed -n '/^services_setup_resolve_current_home()/,/^}$/p' "$services_setup")"

    export HOME="relative-home"

    services_setup_resolve_current_user() {
        printf 'tester\n'
    }

    services_setup_getent_passwd_entry() {
        return 1
    }

    run services_setup_resolve_current_home
    assert_failure
    assert_output ""
}

@test "remaining helpers: resolve_current_home prefers passwd home over mismatched absolute HOME" {
    local current_user
    local passwd_home
    local poisoned_home
    local failures=""
    local label
    local script
    local func

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    passwd_home="$(create_temp_dir)"
    poisoned_home="$(create_temp_dir)"
    mkdir -p "$passwd_home" "$poisoned_home"
    export ACFS_TEST_CURRENT_USER="$current_user"
    export ACFS_TEST_PASSWD_HOME="$passwd_home"

    getent() {
        if [[ "${1:-}" == "passwd" ]] && [[ "${2:-}" == "$ACFS_TEST_CURRENT_USER" ]]; then
            printf '%s:x:1000:1000::%s:/bin/bash\n' "$ACFS_TEST_CURRENT_USER" "$ACFS_TEST_PASSWD_HOME"
            return 0
        fi
        return 2
    }

    id() {
        if [[ "${1:-}" == "-un" ]]; then
            printf '%s\n' "$ACFS_TEST_CURRENT_USER"
            return 0
        fi
        command id "$@"
    }

    whoami() {
        printf '%s\n' "$ACFS_TEST_CURRENT_USER"
    }

    while IFS='|' read -r label script func; do
        [[ -n "$label" ]] || continue

        case "$label" in
            preflight)
                local preflight_bin_dir="$BATS_TEST_TMPDIR/preflight-bin"
                mkdir -p "$preflight_bin_dir"
                cat > "$preflight_bin_dir/id" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "-un" ]]; then
    echo "$current_user"
    exit 0
fi
exit 2
EOF
                cat > "$preflight_bin_dir/whoami" <<EOF
#!/usr/bin/env bash
echo "$current_user"
EOF
                cat > "$preflight_bin_dir/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    echo "$current_user:x:1000:1000::$passwd_home:/bin/bash"
    exit 0
fi
if [[ "\${1:-}" == "passwd" ]] && [[ -z "\${2:-}" ]]; then
    echo "$current_user:x:1000:1000::$passwd_home:/bin/bash"
    exit 0
fi
exit 2
EOF
                chmod +x "$preflight_bin_dir/id" "$preflight_bin_dir/whoami" "$preflight_bin_dir/getent"
                eval "$(sed -n '/^preflight_sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^preflight_system_binary_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^preflight_getent_passwd_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^resolve_current_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$script")"
                eval "$(sed -n '/^resolve_current_home()/,/^}$/p' "$script")"
                preflight_system_binary_path() {
                    local name="${1:-}"
                    [[ -n "$name" ]] || return 1
                    echo "$preflight_bin_dir/$name"
                }
                ;;
            services-setup)
                local services_bin_dir="$BATS_TEST_TMPDIR/services-setup-bin"
                mkdir -p "$services_bin_dir"
                cat > "$services_bin_dir/id" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "-un" ]]; then
    printf '%s\n' "$current_user"
    exit 0
fi
exit 2
EOF
                cat > "$services_bin_dir/whoami" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$current_user"
EOF
                cat > "$services_bin_dir/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    printf '%s:x:1000:1000::%s:/bin/bash\n' "$current_user" "$passwd_home"
    exit 0
fi
exit 2
EOF
                chmod +x "$services_bin_dir/id" "$services_bin_dir/whoami" "$services_bin_dir/getent"
                eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^services_setup_resolve_current_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^services_setup_getent_passwd_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^services_setup_passwd_home_from_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^services_setup_resolve_current_home()/,/^}$/p' "$script")"
                services_setup_system_binary_path() {
                    local name="${1:-}"
                    [[ -n "$name" ]] || return 1
                    printf '%s/%s\n' "$services_bin_dir" "$name"
                }
                ;;
            notifications)
                local notifications_bin_dir="$BATS_TEST_TMPDIR/notifications-bin"
                mkdir -p "$notifications_bin_dir"
                cat > "$notifications_bin_dir/id" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "-un" ]]; then
    printf '%s\n' "$current_user"
    exit 0
fi
exit 2
EOF
                cat > "$notifications_bin_dir/whoami" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$current_user"
EOF
                cat > "$notifications_bin_dir/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    printf '%s:x:1000:1000::%s:/bin/bash\n' "$current_user" "$passwd_home"
    exit 0
fi
exit 2
EOF
                chmod +x "$notifications_bin_dir/id" "$notifications_bin_dir/whoami" "$notifications_bin_dir/getent"
                eval "$(sed -n '/^notifications_sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^notifications_system_binary_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^notifications_resolve_current_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^notifications_getent_passwd_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^notifications_passwd_home_from_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^notifications_resolve_current_home()/,/^}$/p' "$script")"
                notifications_system_binary_path() {
                    local name="${1:-}"
                    [[ -n "$name" ]] || return 1
                    printf '%s/%s\n' "$notifications_bin_dir" "$name"
                }
                ;;
            notify)
                local notify_bin_dir="$BATS_TEST_TMPDIR/notify-bin"
                mkdir -p "$notify_bin_dir"
                cat > "$notify_bin_dir/id" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "-un" ]]; then
    printf '%s\n' "$current_user"
    exit 0
fi
exit 2
EOF
                cat > "$notify_bin_dir/whoami" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$current_user"
EOF
                cat > "$notify_bin_dir/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    printf '%s:x:1000:1000::%s:/bin/bash\n' "$current_user" "$passwd_home"
    exit 0
fi
exit 2
EOF
                chmod +x "$notify_bin_dir/id" "$notify_bin_dir/whoami" "$notify_bin_dir/getent"
                eval "$(sed -n '/^_acfs_notify_sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_notify_system_binary_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_notify_resolve_current_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_notify_getent_passwd_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_notify_passwd_home_from_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_notify_resolve_current_home()/,/^}$/p' "$script")"
                _acfs_notify_system_binary_path() {
                    local name="${1:-}"
                    [[ -n "$name" ]] || return 1
                    printf '%s/%s\n' "$notify_bin_dir" "$name"
                }
                ;;
            webhook)
                local webhook_bin_dir="$BATS_TEST_TMPDIR/webhook-bin"
                mkdir -p "$webhook_bin_dir"
                cat > "$webhook_bin_dir/id" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "-un" ]]; then
    printf '%s\n' "$current_user"
    exit 0
fi
exit 2
EOF
                cat > "$webhook_bin_dir/whoami" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$current_user"
EOF
                cat > "$webhook_bin_dir/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    printf '%s:x:1000:1000::%s:/bin/bash\n' "$current_user" "$passwd_home"
    exit 0
fi
exit 2
EOF
                chmod +x "$webhook_bin_dir/id" "$webhook_bin_dir/whoami" "$webhook_bin_dir/getent"
                eval "$(sed -n '/^webhook_sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^webhook_system_binary_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^webhook_resolve_current_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^webhook_getent_passwd_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^webhook_passwd_home_from_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^webhook_resolve_current_home()/,/^}$/p' "$script")"
                webhook_system_binary_path() {
                    local name="${1:-}"
                    [[ -n "$name" ]] || return 1
                    printf '%s/%s\n' "$webhook_bin_dir" "$name"
                }
                ;;
            doctor)
                local doctor_bin_dir="$BATS_TEST_TMPDIR/doctor-bin"
                mkdir -p "$doctor_bin_dir"
                cat > "$doctor_bin_dir/id" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "-un" ]]; then
    printf '%s\n' "$current_user"
    exit 0
fi
exit 2
EOF
                cat > "$doctor_bin_dir/whoami" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$current_user"
EOF
                cat > "$doctor_bin_dir/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    printf '%s:x:1000:1000::%s:/bin/bash\n' "$current_user" "$passwd_home"
    exit 0
fi
exit 2
EOF
                chmod +x "$doctor_bin_dir/id" "$doctor_bin_dir/whoami" "$doctor_bin_dir/getent"
                eval "$(sed -n '/^_acfs_doctor_sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_doctor_assign_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_doctor_system_binary_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_doctor_resolve_current_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_doctor_getent_passwd_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_doctor_passwd_home_from_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_acfs_doctor_resolve_current_home()/,/^}$/p' "$script")"
                _acfs_doctor_system_binary_path() {
                    local name="${1:-}"
                    [[ -n "$name" ]] || return 1
                    printf '%s/%s\n' "$doctor_bin_dir" "$name"
                }
                ;;
            doctor-fix)
                local doctor_fix_bin_dir="$BATS_TEST_TMPDIR/doctor-fix-bin"
                mkdir -p "$doctor_fix_bin_dir"
                cat > "$doctor_fix_bin_dir/id" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "-un" ]]; then
    printf '%s\n' "$current_user"
    exit 0
fi
exit 2
EOF
                cat > "$doctor_fix_bin_dir/whoami" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$current_user"
EOF
                cat > "$doctor_fix_bin_dir/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    printf '%s:x:1000:1000::%s:/bin/bash\n' "$current_user" "$passwd_home"
    exit 0
fi
exit 2
EOF
                chmod +x "$doctor_fix_bin_dir/id" "$doctor_fix_bin_dir/whoami" "$doctor_fix_bin_dir/getent"
                eval "$(sed -n '/^doctor_fix_sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^doctor_fix_is_valid_username()/,/^}$/p' "$script")"
                eval "$(sed -n '/^doctor_fix_system_binary_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^doctor_fix_getent_passwd_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^doctor_fix_current_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^doctor_fix_passwd_home_from_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^doctor_fix_resolve_home_for_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^doctor_fix_resolve_current_home()/,/^}$/p' "$script")"
                doctor_fix_system_binary_path() {
                    local name="${1:-}"
                    [[ -n "$name" ]] || return 1
                    printf '%s/%s\n' "$doctor_fix_bin_dir" "$name"
                }
                ;;
            nightly-update)
                local nightly_bin_dir="$BATS_TEST_TMPDIR/nightly-update-bin"
                mkdir -p "$nightly_bin_dir"
                cat > "$nightly_bin_dir/id" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "-un" ]]; then
    printf '%s\n' "$current_user"
    exit 0
fi
exit 2
EOF
                cat > "$nightly_bin_dir/whoami" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$current_user"
EOF
                cat > "$nightly_bin_dir/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    printf '%s:x:1000:1000::%s:/bin/bash\n' "$current_user" "$passwd_home"
    exit 0
fi
exit 2
EOF
                chmod +x "$nightly_bin_dir/id" "$nightly_bin_dir/whoami" "$nightly_bin_dir/getent"
                eval "$(sed -n '/^sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^system_binary_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^resolve_current_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^getent_passwd_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^passwd_home_from_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^resolve_current_home()/,/^}$/p' "$script")"
                system_binary_path() {
                    local name="${1:-}"
                    [[ -n "$name" ]] || return 1
                    printf '%s/%s\n' "$nightly_bin_dir" "$name"
                }
                ;;
            smoke)
                local smoke_bin_dir="$BATS_TEST_TMPDIR/smoke-bin"
                mkdir -p "$smoke_bin_dir"
                cat > "$smoke_bin_dir/id" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "-un" ]]; then
    printf '%s\\n' "$current_user"
    exit 0
fi
exit 2
EOF
                cat > "$smoke_bin_dir/whoami" <<EOF
#!/usr/bin/env bash
printf '%s\\n' "$current_user"
EOF
                cat > "$smoke_bin_dir/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    printf '%s:x:1000:1000::%s:/bin/bash\\n' "$current_user" "$passwd_home"
    exit 0
fi
exit 2
EOF
                chmod +x "$smoke_bin_dir/id" "$smoke_bin_dir/whoami" "$smoke_bin_dir/getent"
                eval "$(sed -n '/^_smoke_sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_smoke_system_binary_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_smoke_getent_passwd_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_smoke_resolve_current_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_smoke_passwd_home_from_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^_smoke_resolve_current_home()/,/^}$/p' "$script")"
                _smoke_system_binary_path() {
                    local name="${1:-}"
                    [[ -n "$name" ]] || return 1
                    printf '%s/%s\n' "$smoke_bin_dir" "$name"
                }
                ;;
            state)
                local state_bin_dir="$BATS_TEST_TMPDIR/state-bin"
                mkdir -p "$state_bin_dir"
                cat > "$state_bin_dir/id" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "-un" ]]; then
    printf '%s\n' "$current_user"
    exit 0
fi
exit 2
EOF
                cat > "$state_bin_dir/whoami" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$current_user"
EOF
                cat > "$state_bin_dir/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    printf '%s:x:1000:1000::%s:/bin/bash\n' "$current_user" "$passwd_home"
    exit 0
fi
exit 2
EOF
                chmod +x "$state_bin_dir/id" "$state_bin_dir/whoami" "$state_bin_dir/getent"
                eval "$(sed -n '/^state_sanitize_abs_nonroot_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^state_system_binary_path()/,/^}$/p' "$script")"
                eval "$(sed -n '/^state_resolve_current_user()/,/^}$/p' "$script")"
                eval "$(sed -n '/^state_getent_passwd_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^state_passwd_home_from_entry()/,/^}$/p' "$script")"
                eval "$(sed -n '/^state_resolve_current_home()/,/^}$/p' "$script")"
                state_system_binary_path() {
                    local name="${1:-}"
                    [[ -n "$name" ]] || return 1
                    printf '%s/%s\n' "$state_bin_dir" "$name"
                }
                ;;
        esac

        HOME="$poisoned_home"
        run "$func"
        if [[ "$status" -ne 0 ]] || [[ "$output" != "$passwd_home" ]]; then
            printf -v failures '%s%s: status=%s output=%s\n' "$failures" "$label" "$status" "$output"
        fi
    done <<EOF
preflight|$PROJECT_ROOT/scripts/preflight.sh|resolve_current_home
services-setup|$PROJECT_ROOT/scripts/services-setup.sh|services_setup_resolve_current_home
notifications|$PROJECT_ROOT/scripts/lib/notifications.sh|notifications_resolve_current_home
notify|$PROJECT_ROOT/scripts/lib/notify.sh|_acfs_notify_resolve_current_home
webhook|$PROJECT_ROOT/scripts/lib/webhook.sh|webhook_resolve_current_home
doctor|$PROJECT_ROOT/scripts/lib/doctor.sh|_acfs_doctor_resolve_current_home
doctor-fix|$PROJECT_ROOT/scripts/lib/doctor_fix.sh|doctor_fix_resolve_current_home
nightly-update|$PROJECT_ROOT/scripts/lib/nightly_update.sh|resolve_current_home
smoke|$PROJECT_ROOT/scripts/lib/smoke_test.sh|_smoke_resolve_current_home
state|$PROJECT_ROOT/scripts/lib/state.sh|state_resolve_current_home
EOF

    if [[ -n "$failures" ]]; then
        printf '%s' "$failures" >&2
        return 1
    fi
}

@test "state: resolve_current_home fails closed when HOME is invalid and passwd lookup fails" {
    local state_lib="$PROJECT_ROOT/scripts/lib/state.sh"

    eval "$(sed -n '/^state_sanitize_abs_nonroot_path()/,/^}$/p' "$state_lib")"
    eval "$(sed -n '/^state_passwd_home_from_entry()/,/^}$/p' "$state_lib")"
    eval "$(sed -n '/^state_resolve_current_home()/,/^}$/p' "$state_lib")"

    export HOME="relative-home"

    getent() {
        return 2
    }

    id() {
        if [[ "${1:-}" == "-un" ]]; then
            printf 'tester\n'
            return 0
        fi
        command id "$@"
    }

    whoami() {
        printf 'tester\n'
    }

    run state_resolve_current_home
    assert_failure
    assert_output ""
}

@test "notification runtime homes prefer TARGET_USER passwd over stale TARGET_HOME" {
    local stale_home
    local target_home
    local failures=""

    stale_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    while IFS='|' read -r label script runtime_func; do
        [[ -n "$label" ]] || continue

        if ! bash -c '
            set -euo pipefail
            label="$1"
            script="$2"
            runtime_func="$3"
            stale_home="$4"
            target_home="$5"

            case "$label" in
                notifications)
                    eval "$(sed -n "/^notifications_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^notifications_resolve_current_user()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^notifications_getent_passwd_entry()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^notifications_passwd_home_from_entry()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^notifications_resolve_current_home()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^notifications_runtime_home()/,/^}$/p" "$script")"
                    notifications_resolve_current_user() { printf "calleruser\n"; }
                    notifications_getent_passwd_entry() {
                        if [[ "${1:-}" == "targetuser" ]]; then
                            printf "targetuser:x:1000:1000::%s:/bin/bash\n" "$target_home"
                            return 0
                        fi
                        return 1
                    }
                    ;;
                notify)
                    eval "$(sed -n "/^_acfs_notify_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^_acfs_notify_resolve_current_user()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^_acfs_notify_getent_passwd_entry()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^_acfs_notify_passwd_home_from_entry()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^_acfs_notify_resolve_current_home()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^_acfs_notify_runtime_home()/,/^}$/p" "$script")"
                    _acfs_notify_resolve_current_user() { printf "calleruser\n"; }
                    _acfs_notify_getent_passwd_entry() {
                        if [[ "${1:-}" == "targetuser" ]]; then
                            printf "targetuser:x:1000:1000::%s:/bin/bash\n" "$target_home"
                            return 0
                        fi
                        return 1
                    }
                    ;;
                webhook)
                    eval "$(sed -n "/^webhook_sanitize_abs_nonroot_path()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^webhook_resolve_current_user()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^webhook_getent_passwd_entry()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^webhook_passwd_home_from_entry()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^webhook_resolve_current_home()/,/^}$/p" "$script")"
                    eval "$(sed -n "/^webhook_runtime_home()/,/^}$/p" "$script")"
                    webhook_resolve_current_user() { printf "calleruser\n"; }
                    webhook_getent_passwd_entry() {
                        if [[ "${1:-}" == "targetuser" ]]; then
                            printf "targetuser:x:1000:1000::%s:/bin/bash\n" "$target_home"
                            return 0
                        fi
                        return 1
                    }
                    ;;
            esac

            export TARGET_USER="targetuser"
            export TARGET_HOME="$stale_home"
            export HOME="$stale_home"
            resolved="$("$runtime_func")"
            [[ "$resolved" == "$target_home" ]] || {
                printf "%s passwd mode resolved %s, expected %s\n" "$label" "$resolved" "$target_home" >&2
                exit 1
            }

            export TARGET_USER="bad/user"
            resolved="$("$runtime_func" 2>/dev/null || true)"
            [[ -z "$resolved" ]] || {
                printf "%s invalid mode resolved %s\n" "$label" "$resolved" >&2
                exit 1
            }

            export TARGET_USER="missinguser"
            resolved="$("$runtime_func" 2>/dev/null || true)"
            [[ -z "$resolved" ]] || {
                printf "%s unresolved mode resolved %s\n" "$label" "$resolved" >&2
                exit 1
            }
        ' _ "$label" "$script" "$runtime_func" "$stale_home" "$target_home"; then
            printf -v failures '%s%s failed\n' "$failures" "$label"
        fi
    done <<EOF
notifications|$PROJECT_ROOT/scripts/lib/notifications.sh|notifications_runtime_home
notify|$PROJECT_ROOT/scripts/lib/notify.sh|_acfs_notify_runtime_home
webhook|$PROJECT_ROOT/scripts/lib/webhook.sh|webhook_runtime_home
EOF

    if [[ -n "$failures" ]]; then
        printf '%s' "$failures" >&2
        return 1
    fi
}

@test "notification source-time paths fail closed for unresolved target user" {
    local stale_home
    local notify_script="$PROJECT_ROOT/scripts/lib/notify.sh"
    local notifications_script="$PROJECT_ROOT/scripts/lib/notifications.sh"

    stale_home="$(create_temp_dir)"

    run env TARGET_USER="missinguser" TARGET_HOME="$stale_home" HOME="$stale_home" bash -c 'source "$1"; printf "runtime=%s state=%s\n" "${_ACFS_NOTIFY_RUNTIME_HOME:-}" "${_ACFS_NOTIFY_STATE_DIR:-}"' _ "$notify_script"
    assert_success
    assert_output "runtime= state="

    run env TARGET_USER="missinguser" TARGET_HOME="$stale_home" HOME="$stale_home" bash -c 'source "$1" status >/dev/null || true; printf "runtime=%s dir=%s file=%s\n" "${_ACFS_NOTIFICATIONS_RUNTIME_HOME:-}" "${ACFS_CONFIG_DIR:-}" "${ACFS_CONFIG_FILE:-}"' _ "$notifications_script"
    assert_success
    assert_output "runtime= dir= file="
}

@test "preflight: resolve_current_home fails closed when HOME is invalid and passwd lookup fails" {
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"

    eval "$(sed -n '/^preflight_sanitize_abs_nonroot_path()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_is_valid_username()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_system_binary_path()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_getent_passwd_entry()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_user()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_home()/,/^}$/p' "$preflight")"

    export HOME="relative-home"

    preflight_system_binary_path() {
        return 1
    }

    run resolve_current_home
    assert_failure
    assert_output ""
}

@test "preflight: resolve_install_target_home fails closed for different unresolved target" {
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"

    eval "$(sed -n '/^preflight_sanitize_abs_nonroot_path()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_is_valid_username()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_system_binary_path()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_getent_passwd_entry()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_user()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_home()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_install_target_home()/,/^}$/p' "$preflight")"

    export HOME="$(create_temp_dir)"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"

    resolve_current_user() {
        printf 'tester\n'
    }

    preflight_getent_passwd_entry() {
        return 1
    }

    run resolve_install_target_home
    assert_failure
    assert_output ""
}

@test "preflight: resolve_install_target_home prefers target user passwd home over stale TARGET_HOME" {
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"
    local stale_home
    local target_home

    eval "$(sed -n '/^preflight_sanitize_abs_nonroot_path()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_is_valid_username()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_getent_passwd_entry()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_user()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_home()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_install_target_home()/,/^}$/p' "$preflight")"

    stale_home="$(create_temp_dir)"
    trusted_home="$(create_temp_dir)"
    export HOME="$stale_home"
    export TARGET_USER="targetuser"
    export TARGET_HOME="$stale_home"
    export TEST_PREFLIGHT_TARGET_HOME="$trusted_home"

    resolve_current_user() {
        printf 'calleruser\n'
    }

    preflight_getent_passwd_entry() {
        if [[ "${1:-}" == "targetuser" ]]; then
            printf 'targetuser:x:1000:1000::%s:/bin/bash\n' "$TEST_PREFLIGHT_TARGET_HOME"
            return 0
        fi
        return 1
    }

    run resolve_install_target_home
    assert_success
    assert_output "$trusted_home"
}

@test "preflight: resolve_install_target_home rejects invalid TARGET_USER before TARGET_HOME" {
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"
    local target_home

    eval "$(sed -n '/^preflight_sanitize_abs_nonroot_path()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_is_valid_username()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_install_target_home()/,/^}$/p' "$preflight")"

    target_home="$(create_temp_dir)"
    export TARGET_USER="bad/user"
    export TARGET_HOME="$target_home"

    run resolve_install_target_home
    assert_failure
    assert_output ""
}

@test "preflight: resolve_install_target_home fails closed for unresolved target with stale TARGET_HOME" {
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"
    local stale_home

    eval "$(sed -n '/^preflight_sanitize_abs_nonroot_path()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_is_valid_username()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_getent_passwd_entry()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_user()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_home()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_install_target_home()/,/^}$/p' "$preflight")"

    stale_home="$(create_temp_dir)"
    export HOME="$stale_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="$stale_home"

    resolve_current_user() {
        printf 'calleruser\n'
    }

    preflight_getent_passwd_entry() {
        return 1
    }

    run resolve_install_target_home
    assert_failure
    assert_output ""
}

@test "preflight: resolve_install_target_home honors explicit TARGET_HOME for current target without passwd" {
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"
    local caller_home
    local stale_home

    eval "$(sed -n '/^preflight_sanitize_abs_nonroot_path()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_is_valid_username()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_getent_passwd_entry()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_user()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_home()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_install_target_home()/,/^}$/p' "$preflight")"

    caller_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    export HOME="$caller_home"
    export TARGET_USER="calleruser"
    export TARGET_HOME="$stale_home"

    resolve_current_user() {
        printf 'calleruser\n'
    }

    preflight_getent_passwd_entry() {
        return 1
    }

    run resolve_install_target_home
    assert_success
    assert_output "$stale_home"

    export TARGET_HOME="$caller_home"

    run resolve_install_target_home
    assert_success
    assert_output "$caller_home"
}

@test "preflight: binary helper ignores stale other-user ACFS_BIN_DIR" {
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"
    local current_home
    local target_home
    local tool_name="acfs-preflight-test-tool"

    eval "$(sed -n '/^preflight_sanitize_abs_nonroot_path()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_is_valid_username()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_system_binary_path()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_getent_passwd_entry()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_user()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_validate_bin_dir_for_home()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_home_dir()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_current_home()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^resolve_install_target_home()/,/^}$/p' "$preflight")"
    eval "$(sed -n '/^preflight_binary_path()/,/^}$/p' "$preflight")"

    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    mkdir -p "$current_home/.local/bin" "$target_home/.local/bin"
    printf '#!/usr/bin/env bash\nexit 0\n' > "$current_home/.local/bin/$tool_name"
    printf '#!/usr/bin/env bash\nexit 0\n' > "$target_home/.local/bin/$tool_name"
    chmod +x "$current_home/.local/bin/$tool_name" "$target_home/.local/bin/$tool_name"

    export HOME="$current_home"
    export TARGET_HOME="$target_home"
    unset TARGET_USER
    export ACFS_BIN_DIR="$current_home/.local/bin"

    run preflight_binary_path "$tool_name"
    assert_success
    assert_output "$target_home/.local/bin/$tool_name"
}

@test "run-as-user helper libs reject unresolved TARGET_HOME before sudo" {
    export TARGET_USER="missinguser"
    export TARGET_HOME=""
    export ACFS_BIN_DIR="/home/tester/.local/bin"

    getent() {
        return 2
    }

    source_lib "stack"
    spy_command "sudo"
    run _stack_run_as_user env
    assert_failure
    assert_output --partial "Invalid TARGET_HOME for 'missinguser': <empty>"
    [[ ! -s "$STUB_DIR/sudo.log" ]] || fail "_stack_run_as_user should not invoke sudo for unresolved TARGET_HOME"
}

@test "github_api runtime home ignores stale TARGET_HOME and falls back to existing HOME" {
    source_lib "github_api"

    local runtime_home
    local stale_home
    runtime_home="$(create_temp_dir)"
    stale_home="$BATS_TEST_TMPDIR/stale-runtime-home"
    mkdir -p "$stale_home"

    export TARGET_HOME="$stale_home"
    export HOME="$runtime_home"

    run _github_api_runtime_home
    assert_success
    assert_output "$runtime_home"
}

@test "github_api runtime home prefers non-root TARGET_USER home over caller HOME" {
    source_lib "github_api"

    local current_user
    local current_home
    local caller_home

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    [[ -n "$current_user" ]] || fail "Unable to resolve current user"
    [[ "$current_user" != "root" ]] || skip "requires non-root current user"
    current_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    [[ -n "$current_home" && -d "$current_home" ]] || fail "Unable to resolve current user home"
    caller_home="$(create_temp_dir)"

    export TARGET_USER="$current_user"
    export TARGET_HOME=""
    export HOME="$caller_home"

    run _github_api_runtime_home
    assert_success
    assert_output "$current_home"
}

@test "github_api runtime home fails closed for unresolved TARGET_USER with stale TARGET_HOME" {
    source_lib "github_api"

    local stale_home
    stale_home="$(create_temp_dir)"

    export TARGET_USER="missinguser"
    export TARGET_HOME="$stale_home"
    export HOME="$stale_home"

    _github_api_getent_passwd_entry() {
        return 1
    }

    run _github_api_runtime_home
    assert_failure
    assert_output ""
}

@test "ubuntu upgrade target home fails closed for unresolved target with stale TARGET_HOME" {
    source_lib "ubuntu_upgrade"

    local stale_home
    stale_home="$(create_temp_dir)"

    export TARGET_USER="missinguser"
    export TARGET_HOME="$stale_home"
    export HOME="$stale_home"

    ubuntu_lookup_passwd_home() {
        return 1
    }

    ubuntu_resolve_current_user() {
        printf 'calleruser\n'
    }

    run ubuntu_resolve_target_home "missinguser"
    assert_failure
    assert_output ""
}

@test "update init honors explicit TARGET_HOME for early runtime paths" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"
    local current_home
    local target_home

    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    run env -i PATH="/usr/bin:/bin" HOME="$current_home" TARGET_HOME="$target_home" bash -c '
        source "$1" >/dev/null 2>&1
        printf "HOME=%s\nUPDATE_LOG_DIR=%s\nCHECKSUMS_LOCAL=%s\n" "$HOME" "$UPDATE_LOG_DIR" "$CHECKSUMS_LOCAL"
    ' _ "$update"

    assert_success
    assert_output --partial "HOME=$target_home"
    assert_output --partial "UPDATE_LOG_DIR=$target_home/.acfs/logs/updates"
    assert_output --partial "CHECKSUMS_LOCAL=$target_home/.acfs/checksums.yaml"
}

@test "agent mail resolvers avoid system am fallback" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local doctor_fix_lib="$PROJECT_ROOT/scripts/lib/doctor_fix.sh"
    local installer="$PROJECT_ROOT/install.sh"

    run grep -nE 'command -v am' "$stack_lib" "$doctor_lib" "$doctor_fix_lib" "$installer"
    assert_failure

    run grep -nE '"/(usr/local/bin|usr/bin|bin|snap/bin)/am"' "$stack_lib" "$doctor_lib" "$doctor_fix_lib"
    assert_failure

    run grep -F 'resolve_target_am() {' "$installer"
    assert_success

    run grep -F 'doctor_agent_mail_cli_path() {' "$doctor_lib"
    assert_success

    run grep -F 'doctor_fix_agent_mail_cli_path() {' "$doctor_fix_lib"
    assert_success
}

@test "install and update deploy all acfs doctor-dispatched runtime scripts" {
    local installer="$PROJECT_ROOT/install.sh"
    local update="$PROJECT_ROOT/scripts/lib/update.sh"
    local install_asset_line
    local update_pair
    local -a install_asset_lines=(
        'install_asset "acfs/tmux/tmux.conf" "$ACFS_HOME/tmux/tmux.conf"'
        'install_asset "packages/onboard/onboard.sh" "$ACFS_HOME/onboard/onboard.sh"'
        'install_asset "scripts/completions/_acfs" "$ACFS_HOME/completions/_acfs"'
        'install_asset "scripts/completions/acfs.bash" "$ACFS_HOME/completions/acfs.bash"'
        'install_asset "acfs.manifest.yaml" "$ACFS_HOME/acfs.manifest.yaml"'
        'install_asset "scripts/lib/logging.sh" "$ACFS_HOME/scripts/lib/logging.sh"'
        'install_asset "scripts/lib/output.sh" "$ACFS_HOME/scripts/lib/output.sh"'
        'install_asset "scripts/lib/gum_ui.sh" "$ACFS_HOME/scripts/lib/gum_ui.sh"'
        'install_asset "scripts/lib/progress.sh" "$ACFS_HOME/scripts/lib/progress.sh"'
        'install_asset "scripts/lib/install_helpers.sh" "$ACFS_HOME/scripts/lib/install_helpers.sh"'
        'install_asset "scripts/lib/module_selector.sh" "$ACFS_HOME/scripts/lib/module_selector.sh"'
        'install_asset "scripts/lib/stack.sh" "$ACFS_HOME/scripts/lib/stack.sh"'
        'install_asset "scripts/lib/contract.sh" "$ACFS_HOME/scripts/lib/contract.sh"'
        'install_asset "scripts/lib/security.sh" "$ACFS_HOME/scripts/lib/security.sh"'
        'install_asset "scripts/lib/github_api.sh" "$ACFS_HOME/scripts/lib/github_api.sh"'
        'install_asset "scripts/lib/tools.sh" "$ACFS_HOME/scripts/lib/tools.sh"'
        'install_asset "scripts/lib/autofix.sh" "$ACFS_HOME/scripts/lib/autofix.sh"'
        'install_asset "scripts/lib/doctor_fix.sh" "$ACFS_HOME/scripts/lib/doctor_fix.sh"'
        'install_asset "scripts/lib/doctor.sh" "$ACFS_HOME/scripts/lib/doctor.sh"'
        'install_asset "scripts/lib/acfs-services.sh" "$ACFS_HOME/scripts/lib/acfs-services.sh"'
        'install_asset "scripts/lib/nightly_update.sh" "$ACFS_HOME/scripts/lib/nightly_update.sh"'
        'install_asset "scripts/lib/nightly_update.sh" "$ACFS_HOME/scripts/nightly-update.sh"'
        'install_asset "scripts/lib/update.sh" "$ACFS_HOME/scripts/lib/update.sh"'
        'install_asset "scripts/lib/session.sh" "$ACFS_HOME/scripts/lib/session.sh"'
        'install_asset "scripts/lib/continue.sh" "$ACFS_HOME/scripts/lib/continue.sh"'
        'install_asset "scripts/lib/info.sh" "$ACFS_HOME/scripts/lib/info.sh"'
        'install_asset "scripts/lib/status.sh" "$ACFS_HOME/scripts/lib/status.sh"'
        'install_asset "scripts/lib/changelog.sh" "$ACFS_HOME/scripts/lib/changelog.sh"'
        'install_asset "scripts/lib/export-config.sh" "$ACFS_HOME/scripts/lib/export-config.sh"'
        'install_asset "scripts/lib/cheatsheet.sh" "$ACFS_HOME/scripts/lib/cheatsheet.sh"'
        'install_asset "scripts/lib/webhook.sh" "$ACFS_HOME/scripts/lib/webhook.sh"'
        'install_asset "scripts/lib/notify.sh" "$ACFS_HOME/scripts/lib/notify.sh"'
        'install_asset "scripts/lib/notifications.sh" "$ACFS_HOME/scripts/lib/notifications.sh"'
        'install_asset "scripts/lib/dashboard.sh" "$ACFS_HOME/scripts/lib/dashboard.sh"'
        'install_asset "scripts/lib/support.sh" "$ACFS_HOME/scripts/lib/support.sh"'
        'install_asset "scripts/generate-root-agents-md.sh" "$ACFS_HOME/bin/flywheel-update-agents-md"'
        'install_asset "scripts/services-setup.sh" "$ACFS_HOME/scripts/services-setup.sh"'
        'install_asset "scripts/agent-readiness-audit.sh" "$ACFS_HOME/scripts/agent-readiness-audit.sh"'
        'install_asset "packages/manifest/src/agent-readiness-audit.ts" "$ACFS_HOME/packages/manifest/src/agent-readiness-audit.ts"'
        'install_asset "packages/manifest/src/agent-profile-rehearsal.ts" "$ACFS_HOME/packages/manifest/src/agent-profile-rehearsal.ts"'
        'install_asset "packages/manifest/src/binary-architecture.ts" "$ACFS_HOME/packages/manifest/src/binary-architecture.ts"'
        'install_asset "scripts/lib/newproj.sh" "$ACFS_HOME/scripts/lib/newproj.sh"'
        'install_asset "scripts/lib/newproj_agents.sh" "$ACFS_HOME/scripts/lib/newproj_agents.sh"'
        'install_asset "scripts/lib/newproj_detect.sh" "$ACFS_HOME/scripts/lib/newproj_detect.sh"'
        'install_asset "scripts/lib/newproj_errors.sh" "$ACFS_HOME/scripts/lib/newproj_errors.sh"'
        'install_asset "scripts/lib/newproj_logging.sh" "$ACFS_HOME/scripts/lib/newproj_logging.sh"'
        'install_asset "scripts/lib/newproj_screens.sh" "$ACFS_HOME/scripts/lib/newproj_screens.sh"'
        'install_asset "scripts/lib/newproj_tui.sh" "$ACFS_HOME/scripts/lib/newproj_tui.sh"'
        'install_asset "scripts/lib/newproj_screens/$screen" "$ACFS_HOME/scripts/lib/newproj_screens/$screen"'
    )
    local -a update_pairs=(
        '"acfs/tmux/tmux.conf:tmux/tmux.conf"'
        '"packages/onboard/onboard.sh:onboard/onboard.sh"'
        '"scripts/completions/_acfs:completions/_acfs"'
        '"scripts/completions/acfs.bash:completions/acfs.bash"'
        '"acfs.manifest.yaml:acfs.manifest.yaml"'
        '"scripts/lib/logging.sh:scripts/lib/logging.sh"'
        '"scripts/lib/output.sh:scripts/lib/output.sh"'
        '"scripts/lib/gum_ui.sh:scripts/lib/gum_ui.sh"'
        '"scripts/lib/progress.sh:scripts/lib/progress.sh"'
        '"scripts/lib/install_helpers.sh:scripts/lib/install_helpers.sh"'
        '"scripts/lib/module_selector.sh:scripts/lib/module_selector.sh"'
        '"scripts/lib/stack.sh:scripts/lib/stack.sh"'
        '"scripts/lib/contract.sh:scripts/lib/contract.sh"'
        '"scripts/lib/security.sh:scripts/lib/security.sh"'
        '"scripts/lib/github_api.sh:scripts/lib/github_api.sh"'
        '"scripts/lib/tools.sh:scripts/lib/tools.sh"'
        '"scripts/lib/autofix.sh:scripts/lib/autofix.sh"'
        '"scripts/lib/doctor_fix.sh:scripts/lib/doctor_fix.sh"'
        '"scripts/lib/doctor.sh:scripts/lib/doctor.sh"'
        '"scripts/lib/doctor.sh:bin/acfs"'
        '"scripts/lib/acfs-services.sh:scripts/lib/acfs-services.sh"'
        '"scripts/acfs-update:bin/acfs-update"'
        '"scripts/generate-root-agents-md.sh:bin/flywheel-update-agents-md"'
        '"scripts/lib/nightly_update.sh:scripts/lib/nightly_update.sh"'
        '"scripts/lib/nightly_update.sh:scripts/nightly-update.sh"'
        '"scripts/lib/update.sh:scripts/lib/update.sh"'
        '"scripts/lib/session.sh:scripts/lib/session.sh"'
        '"scripts/lib/continue.sh:scripts/lib/continue.sh"'
        '"scripts/lib/info.sh:scripts/lib/info.sh"'
        '"scripts/lib/status.sh:scripts/lib/status.sh"'
        '"scripts/lib/changelog.sh:scripts/lib/changelog.sh"'
        '"scripts/lib/export-config.sh:scripts/lib/export-config.sh"'
        '"scripts/lib/cheatsheet.sh:scripts/lib/cheatsheet.sh"'
        '"scripts/lib/webhook.sh:scripts/lib/webhook.sh"'
        '"scripts/lib/notify.sh:scripts/lib/notify.sh"'
        '"scripts/lib/notifications.sh:scripts/lib/notifications.sh"'
        '"scripts/lib/dashboard.sh:scripts/lib/dashboard.sh"'
        '"scripts/lib/support.sh:scripts/lib/support.sh"'
        '"scripts/services-setup.sh:scripts/services-setup.sh"'
        '"scripts/agent-readiness-audit.sh:scripts/agent-readiness-audit.sh"'
        '"packages/manifest/src/agent-readiness-audit.ts:packages/manifest/src/agent-readiness-audit.ts"'
        '"packages/manifest/src/agent-profile-rehearsal.ts:packages/manifest/src/agent-profile-rehearsal.ts"'
        '"packages/manifest/src/binary-architecture.ts:packages/manifest/src/binary-architecture.ts"'
        '"scripts/lib/newproj.sh:scripts/lib/newproj.sh"'
        '"scripts/lib/newproj_agents.sh:scripts/lib/newproj_agents.sh"'
        '"scripts/lib/newproj_detect.sh:scripts/lib/newproj_detect.sh"'
        '"scripts/lib/newproj_errors.sh:scripts/lib/newproj_errors.sh"'
        '"scripts/lib/newproj_logging.sh:scripts/lib/newproj_logging.sh"'
        '"scripts/lib/newproj_screens.sh:scripts/lib/newproj_screens.sh"'
        '"scripts/lib/newproj_tui.sh:scripts/lib/newproj_tui.sh"'
        '"scripts/lib/newproj_screens/screen_agents_preview.sh:scripts/lib/newproj_screens/screen_agents_preview.sh"'
        '"scripts/lib/newproj_screens/screen_confirmation.sh:scripts/lib/newproj_screens/screen_confirmation.sh"'
        '"scripts/lib/newproj_screens/screen_directory.sh:scripts/lib/newproj_screens/screen_directory.sh"'
        '"scripts/lib/newproj_screens/screen_features.sh:scripts/lib/newproj_screens/screen_features.sh"'
        '"scripts/lib/newproj_screens/screen_progress.sh:scripts/lib/newproj_screens/screen_progress.sh"'
        '"scripts/lib/newproj_screens/screen_project_name.sh:scripts/lib/newproj_screens/screen_project_name.sh"'
        '"scripts/lib/newproj_screens/screen_success.sh:scripts/lib/newproj_screens/screen_success.sh"'
        '"scripts/lib/newproj_screens/screen_tech_stack.sh:scripts/lib/newproj_screens/screen_tech_stack.sh"'
        '"scripts/lib/newproj_screens/screen_welcome.sh:scripts/lib/newproj_screens/screen_welcome.sh"'
    )

    for install_asset_line in "${install_asset_lines[@]}"; do
        run grep -F "$install_asset_line" "$installer"
        assert_success
    done

    for update_pair in "${update_pairs[@]}"; do
        run grep -F "$update_pair" "$update"
        assert_success
    done

    run grep -F '"/data/projects/agentic_coding_flywheel_setup/scripts/lib/stack.sh"' "$update"
    assert_success
    run grep -F 'bin/acfs|bin/acfs-update|bin/flywheel-update-agents-md|onboard/onboard.sh|scripts/generated/*.sh|scripts/lib/*.sh|scripts/nightly-update.sh|scripts/services-setup.sh|scripts/agent-readiness-audit.sh)' "$update"
    assert_success
    run grep -F 'for generated_script in "$ACFS_REPO_ROOT/scripts/generated/"*.sh; do' "$update"
    assert_success
    run grep -F 'for lesson_file in "$ACFS_REPO_ROOT/acfs/onboard/lessons/"*.md; do' "$update"
    assert_success
    run grep -F 'sync_acfs_global_wrapper' "$update"
    assert_success
}

@test "acfs services uses the daemon manager contract across CLI surfaces" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local doctor="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local zsh_completion="$PROJECT_ROOT/scripts/completions/_acfs"

    run bash "$services" --help
    assert_success
    assert_output --partial "agent-mail      native service or am fallback               [default 127.0.0.1:8765]"
    assert_output --partial "cm              cm serve (CASS Memory server)               [default 127.0.0.1:8766]"

    run grep -F 'services|svc)' "$doctor"
    assert_success
    run grep -F '_acfs_doctor_find_lib_script "acfs-services.sh"' "$doctor"
    assert_success
    run grep -F "'services:Manage Agent Mail, CM, and CASS daemons'" "$zsh_completion"
    assert_success
    run grep -F "'services:Configure services (alias for services-setup)'" "$zsh_completion"
    assert_failure
}

@test "installed acfs dispatcher keeps services separate from services-setup" {
    local installed_home="$HOME/.acfs"
    mkdir -p "$installed_home/bin" "$installed_home/scripts/lib"
    cp "$PROJECT_ROOT/scripts/lib/doctor.sh" "$installed_home/bin/acfs"
    cp "$PROJECT_ROOT/scripts/lib/acfs-services.sh" "$installed_home/scripts/lib/acfs-services.sh"
    chmod +x "$installed_home/bin/acfs" "$installed_home/scripts/lib/acfs-services.sh"

    run env HOME="$HOME" ACFS_HOME="$installed_home" bash "$installed_home/bin/acfs" services --help
    assert_success
    assert_output --partial "ACFS Services — Unified background daemon management"
    refute_output --partial "ACFS services-setup"
}

@test "acfs services rejects shell syntax in endpoint configuration" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local fake_bin="$BATS_TEST_TMPDIR/acfs-services-bin"
    local marker="$BATS_TEST_TMPDIR/acfs-services-injected"
    local tool=""
    mkdir -p "$fake_bin"

    for tool in am cm cass tmux; do
        printf '#!/usr/bin/env bash\nexit 0\n' > "$fake_bin/$tool"
        chmod +x "$fake_bin/$tool"
    done

    run env PATH="$fake_bin:/usr/bin:/bin" \
        ACFS_AGENT_MAIL_HOST="127.0.0.1;touch:$marker" \
        bash "$services" start --dry-run
    assert_failure
    assert_output --partial "is not a valid host name or IP address"
    [[ ! -e "$marker" ]] || fail "endpoint configuration executed shell syntax"
}

@test "acfs services --help anywhere prints usage and never starts or stops (#484)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    # `stop --help` used to drop the flag and stop every service. The command
    # handlers are stubbed, so a regression records ACTED instead of touching
    # real daemons.
    run "$BASH" -c '
        source "$1"
        for fn in cmd_start cmd_stop cmd_status cmd_restart cmd_repair cmd_drift cmd_logs; do
            eval "$fn() { echo ACTED:$fn; }"
        done
        for args in "stop --help" "start --help" "--dry-run stop -h" "restart cass --help" \
            "repair --help" "drift --robot --help" "logs agent-mail --help" "status -h"; do
            status=0
            # shellcheck disable=SC2086
            main $args || status=$?
            echo "[$args] status=$status"
        done
    ' _ "$services"
    assert_success
    refute_output --partial "ACTED:"
    [[ "$(grep -c '^Usage: acfs services <command> \[options\]$' <<< "$output")" -eq 8 ]]
    [[ "$(grep -c 'status=0$' <<< "$output")" -eq 8 ]]
}

@test "acfs services start/stop/status refuse arguments instead of acting on everything" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    run "$BASH" -c '
        source "$1"
        cmd_start() { echo ACTED:cmd_start; }
        cmd_stop() { echo ACTED:cmd_stop; }
        cmd_status() { echo ACTED:cmd_status; }
        for args in "stop cass" "start agent-mail" "status cm"; do
            status=0
            # shellcheck disable=SC2086
            main $args || status=$?
            echo "[$args] status=$status"
        done
    ' _ "$services"
    assert_success
    refute_output --partial "ACTED:"
    assert_output --partial "'stop' takes no arguments (got: cass)"
    assert_output --partial "[stop cass] status=1"
    assert_output --partial "[start agent-mail] status=1"
    assert_output --partial "[status cm] status=1"
}

@test "services setup keeps cloud access tokens out of child argv" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"

    run env SERVICES_SETUP_PATH="$services_setup" "$BASH" -c '
        set -euo pipefail
        export TARGET_USER="acfs-test"
        export TARGET_HOME="/tmp/acfs-token-argv-test"
        export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
        export VERCEL_TOKEN="vercel-secret-sentinel"
        export SUPABASE_ACCESS_TOKEN="supabase-secret-sentinel"
        export CLOUDFLARE_API_TOKEN="cloudflare-secret-sentinel"
        source "$SERVICES_SETUP_PATH"
        ACFS_HOME="$TARGET_HOME/.acfs"
        ACFS_SYSTEM_STATE_FILE="$TARGET_HOME/no-system-checkpoint"
        unset ACFS_STATE_FILE

        HAS_GUM=false
        SERVICE_STATUS[vercel]="installed"
        SERVICE_STATUS[supabase]="installed"
        SERVICE_STATUS[wrangler]="installed"
        find_user_bin() { printf "/usr/bin/true\n"; }
        services_setup_system_binary_path() {
            [[ "$1" == "bash" ]] || return 1
            printf "/bin/bash\n"
        }
        gum_box() { :; }
        gum_error() { printf "error:%s\n" "$*" >&2; }
        gum_success() { :; }
        gum_confirm() { return 0; }
        read() { printf "unexpected read\n" >&2; return 99; }
        check_vercel_status() { SERVICE_STATUS[vercel]="configured"; }
        check_supabase_status() { SERVICE_STATUS[supabase]="configured"; }
        run_as_user() {
            local arg=""
            local token="" expected="" provider=""
            for arg in "$@"; do
                case "$arg" in
                    *vercel-secret-sentinel*|*supabase-secret-sentinel*|*cloudflare-secret-sentinel*)
                        printf "secret leaked in argv\n" >&2
                        return 91
                        ;;
                esac
                printf "arg=<%s>\n" "$arg"
            done
            # The real child reads the piped token before it exits. A stub
            # that exits without reading races printf under pipefail and can
            # report SIGPIPE as a rejected credential. Validate the actual
            # stdin transport while leaving the prompt-read poison in place.
            if [[ "${1:-}" == "/bin/bash" && "${2:-}" == "-c" ]]; then
                case "${3:-}" in
                    *"export VERCEL_TOKEN="*) expected="$VERCEL_TOKEN"; provider=vercel ;;
                    *"export CLOUDFLARE_API_TOKEN="*) expected="$CLOUDFLARE_API_TOKEN"; provider=cloudflare ;;
                    *) return 92 ;;
                esac
            elif [[ "${1:-}" == "/usr/bin/true" && "${2:-}" == "login" && "${3:-}" == "--no-browser" ]]; then
                expected="$SUPABASE_ACCESS_TOKEN"; provider=supabase
            fi
            if [[ -n "$provider" ]]; then
                IFS= builtin read -r token || return 93
                [[ "$token" == "$expected" ]] || return 94
                printf "stdin-token=%s\n" "$provider"
                return 0
            fi
            if [[ "${1:-}" == "/usr/bin/true" && "${2:-}" == "whoami" ]]; then
                return 1
            fi
            return 0
        }

        setup_vercel
        setup_supabase
        setup_wrangler
    '

    assert_success
    refute_output --partial "secret leaked in argv"
    refute_output --partial "unexpected read"
    refute_output --partial "login --token"
    refute_output --partial 'env CLOUDFLARE_API_TOKEN='
    assert_output --partial 'exec "$0" whoami'
    assert_output --partial 'arg=<login>'
    assert_output --partial 'arg=<--no-browser>'
    assert_output --partial 'stdin-token=vercel'
    assert_output --partial 'stdin-token=supabase'

    run grep -F 'run_as_user env CLOUDFLARE_API_TOKEN=' "$services_setup"
    assert_failure
    run grep -F 'export CLOUDFLARE_API_TOKEN="$acfs_tok"' "$services_setup"
    assert_success
}

@test "services setup maps standalone --yes to safe batch setup" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"

    run env SERVICES_SETUP_PATH="$services_setup" bash -c '
        source "$SERVICES_SETUP_PATH"
        maybe_run_cli_action --yes
        init_target_context() { :; }
        check_all_status() { :; }
        setup_all_unconfigured() { printf "batch-called\n"; }
        run_cli_action
        printf "action=%s noninteractive=%s\n" "$SERVICES_SETUP_ACTION" "$SERVICES_SETUP_NONINTERACTIVE"
    '
    assert_success
    assert_output --partial "batch-called"
    assert_output --partial "action=setup-all noninteractive=true"

    run grep -F 'requires interactive OAuth; skipping in --yes mode' "$services_setup"
    assert_success
    run grep -F 'requires interactive device authentication; skipping in --yes mode' "$services_setup"
    assert_success
}


# Scope fixtures use real checkpoint parsing/status/setup functions with inert
# provider executables and an isolated home. No live credentials or providers
# are accessed, even when these tests run against the pre-scope implementation.
services_setup_scope_fixture() {
    command -v jq >/dev/null 2>&1 || skip "jq required for services scope fixtures"
    SERVICES_SCOPE_HOME="$BATS_TEST_TMPDIR/services-scope"
    mkdir -p "$SERVICES_SCOPE_HOME/.acfs" "$SERVICES_SCOPE_HOME/.local/bin"
}

services_setup_scope_select() {
    jq -n --arg home "$SERVICES_SCOPE_HOME" --arg user "$(command id -un)" --args '
        {target_home:$home,target_user:$user,mode:"safe",
         module_selection:{schema_version:1,selected_modules:$ARGS.positional,requested_modules:[]}}
    ' "$@" > "$SERVICES_SCOPE_HOME/.acfs/state.json"
}

services_setup_scope_binary() {
    local name="$1"
    cat > "$SERVICES_SCOPE_HOME/.local/bin/$name" <<'EOF_SCOPE_BINARY'
#!/bin/bash
printf '%s\n' "$0 $*" >> "$HOME/provider-executed"
exit 0
EOF_SCOPE_BINARY
    chmod +x "$SERVICES_SCOPE_HOME/.local/bin/$name"
}

services_setup_scope_run() {
    run env -i PATH=/usr/bin:/bin \
        SERVICES_SETUP_PATH="$PROJECT_ROOT/scripts/services-setup.sh" \
        SERVICES_SCOPE_HOME="$SERVICES_SCOPE_HOME" \
        HOME="$SERVICES_SCOPE_HOME" \
        /bin/bash -c '
        source "$SERVICES_SETUP_PATH"
        TARGET_USER="$(/usr/bin/id -un)"
        TARGET_HOME="$SERVICES_SCOPE_HOME"
        HOME="$TARGET_HOME"
        ACFS_HOME="$TARGET_HOME/.acfs"
        ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
        ACFS_SYSTEM_STATE_FILE="$TARGET_HOME/no-system-checkpoint"
        unset ACFS_STATE_FILE
        export TARGET_USER TARGET_HOME HOME ACFS_HOME ACFS_BIN_DIR ACFS_SYSTEM_STATE_FILE
        HAS_GUM=false
        SERVICES_SETUP_NONINTERACTIVE=true
        services_setup_getent_passwd_entry() {
            [[ -z "${1:-}" || "$1" == "$TARGET_USER" ]] || return 1
            printf "%s:x:%s:%s::%s:/bin/bash\n" "$TARGET_USER" "$EUID" "$EUID" "$TARGET_HOME"
        }
        find_user_bin() {
            printf "%s\n" "$1" >> "$TARGET_HOME/lookups"
            [[ -x "$ACFS_BIN_DIR/$1" ]] || return 1
            printf "%s\n" "$ACFS_BIN_DIR/$1"
        }
        user_command_exists() {
            find_user_bin "$1" >/dev/null
        }
        source /dev/stdin
    ' <<< "$1"
}

@test "services setup scope omits installed tools from status probes and credential reads" {
    services_setup_scope_fixture
    services_setup_scope_select agents.codex
    local tool
    for tool in codex claude agy gemini dcg vercel supabase wrangler psql; do
        services_setup_scope_binary "$tool"
    done

    services_setup_scope_run '
        check_all_status
        [[ "${SERVICE_STATUS[codex]}" == installed ]]
        for service in claude antigravity gemini dcg vercel supabase wrangler postgres; do
            [[ "${SERVICE_STATUS[$service]}" == not_selected ]]
        done
        services_setup_credential_status_json |
            /usr/bin/jq -e "[.services[].service] == [\"codex\"]" >/dev/null
    '
    assert_success
    [[ ! -e "$SERVICES_SCOPE_HOME/provider-executed" ]]
    [[ "$(cat "$SERVICES_SCOPE_HOME/lookups")" == codex ]]
}

@test "services setup scope rejects invalid and foreign checkpoints before any tool lookup" {
    services_setup_scope_fixture
    services_setup_scope_select agents.codex
    local valid_state="$SERVICES_SCOPE_HOME/valid-state.json"
    cp "$SERVICES_SCOPE_HOME/.acfs/state.json" "$valid_state"
    local invalid
    for invalid in malformed foreign_home foreign_user unknown empty duplicate bad_mode bad_requested; do
        case "$invalid" in
            malformed) printf '{invalid\n' > "$SERVICES_SCOPE_HOME/.acfs/state.json" ;;
            foreign_home) jq '.target_home = "/home/not-this-installation"' "$valid_state" > "$SERVICES_SCOPE_HOME/.acfs/state.json" ;;
            foreign_user) jq '.target_user = "anotheruser"' "$valid_state" > "$SERVICES_SCOPE_HOME/.acfs/state.json" ;;
            unknown) jq '.module_selection.selected_modules = ["agents.unknown"]' "$valid_state" > "$SERVICES_SCOPE_HOME/.acfs/state.json" ;;
            empty) jq '.module_selection.selected_modules = []' "$valid_state" > "$SERVICES_SCOPE_HOME/.acfs/state.json" ;;
            duplicate) jq '.module_selection.selected_modules += ["agents.codex"]' "$valid_state" > "$SERVICES_SCOPE_HOME/.acfs/state.json" ;;
            bad_mode) jq '.mode = "unsafe"' "$valid_state" > "$SERVICES_SCOPE_HOME/.acfs/state.json" ;;
            bad_requested) jq '.module_selection.requested_modules = ["agents.claude"]' "$valid_state" > "$SERVICES_SCOPE_HOME/.acfs/state.json" ;;
        esac
        services_setup_scope_run 'init_target_context'
        assert_failure
        assert_output --partial "no service probes or configuration changes were made"
        [[ ! -e "$SERVICES_SCOPE_HOME/lookups" ]] || fail "tool looked up for $invalid"
        [[ ! -e "$SERVICES_SCOPE_HOME/provider-executed" ]]
    done
}

@test "services setup scope keeps no-checkpoint legacy inventory but rejects missing custom policy" {
    services_setup_scope_fixture
    services_setup_scope_run '
        services_setup_load_module_selection
        [[ "$_SERVICES_SETUP_SELECTION_MODE" == legacy ]]
        services_setup_credential_status_json |
            /usr/bin/jq -e "[.services[].service] == [\"claude\",\"codex\",\"antigravity\",\"gemini\",\"vercel\",\"supabase\",\"wrangler\"]" >/dev/null
        ACFS_STATE_FILE="$TARGET_HOME/missing-custom.json"
        if check_all_status; then exit 91; fi
        [[ "$_SERVICES_SETUP_SELECTION_MODE" == invalid ]]
    '
    assert_success
    [[ ! -e "$SERVICES_SCOPE_HOME/lookups" ]]
}

@test "services setup scope configures a native agent subset without PostgreSQL or Bun" {
    services_setup_scope_fixture
    services_setup_scope_select agents.codex
    services_setup_scope_binary codex
    services_setup_scope_binary wrangler
    services_setup_scope_binary psql
    services_setup_scope_run '
        maybe_run_cli_action --yes
        run_cli_action
        [[ -z "$BUN_BIN" ]]
        [[ "${SERVICE_STATUS[postgres]}" == not_selected ]]
    '
    assert_success
    assert_output --partial "requires interactive device authentication; skipping in --yes mode"
    refute_output --partial "PostgreSQL not installed"
    [[ ! -e "$SERVICES_SCOPE_HOME/provider-executed" ]]
    run grep -E "^(psql|wrangler|claude|dcg)$" "$SERVICES_SCOPE_HOME/lookups"
    assert_failure

    # Selected-but-missing services must still make batch setup fail.
    services_setup_scope_select cloud.vercel
    services_setup_scope_run '
        maybe_run_cli_action --yes
        run_cli_action
    '
    assert_failure
    assert_output --partial "Vercel was selected but is not installed"
}

@test "services setup scope blocks every omitted configuration action before lookup" {
    services_setup_scope_fixture
    services_setup_scope_select base.system
    services_setup_scope_run '
        for action in setup_claude setup_codex setup_antigravity setup_gemini setup_vercel setup_supabase setup_wrangler setup_postgres configure_dcg; do
            if "$action"; then printf "unexpected success: %s\n" "$action"; exit 91; fi
        done
        services_setup_credential_status_json | /usr/bin/jq -e ".services == []" >/dev/null
    '
    assert_success
    [[ ! -e "$SERVICES_SCOPE_HOME/lookups" ]]
    [[ ! -e "$SERVICES_SCOPE_HOME/provider-executed" ]]
}


@test "services setup scope rereads narrowed policy before acting on a menu snapshot" {
    services_setup_scope_fixture
    services_setup_scope_select agents.codex
    services_setup_scope_binary codex
    services_setup_scope_run '
        services_setup_load_module_selection
        services_setup_service_is_selected codex
        /usr/bin/jq ".module_selection.selected_modules = [\"base.system\"]" \
            "$TARGET_HOME/.acfs/state.json" > "$TARGET_HOME/narrowed.json"
        /usr/bin/cp "$TARGET_HOME/narrowed.json" "$TARGET_HOME/.acfs/state.json"
        if setup_codex; then exit 91; fi
    '
    assert_success
    assert_output --partial "outside the saved installation selection"
    [[ ! -e "$SERVICES_SCOPE_HOME/lookups" ]]
    [[ ! -e "$SERVICES_SCOPE_HOME/provider-executed" ]]
}

@test "services setup scope configures DCG packs without probing or changing omitted Claude" {
    services_setup_scope_fixture
    services_setup_scope_select stack.dcg
    services_setup_scope_binary dcg
    services_setup_scope_binary claude
    mkdir -p "$SERVICES_SCOPE_HOME/.claude"
    printf '%s\n' '{"hooks":{"PreToolUse":[{"type":"command","command":"dcg guard --source claude"}]}}' \
        > "$SERVICES_SCOPE_HOME/.claude/settings.json"
    cp "$SERVICES_SCOPE_HOME/.claude/settings.json" "$SERVICES_SCOPE_HOME/claude-before.json"

    services_setup_scope_run '
        SERVICES_SETUP_NONINTERACTIVE=false
        gum_confirm() { return 0; }
        select_dcg_packs() { printf "database cloud\n"; }
        configure_dcg
        check_dcg_status
        [[ "${SERVICE_STATUS[dcg]}" == installed ]]
    '
    assert_success
    cmp "$SERVICES_SCOPE_HOME/claude-before.json" "$SERVICES_SCOPE_HOME/.claude/settings.json"
    [[ ! -e "$SERVICES_SCOPE_HOME/provider-executed" ]]
    run grep -Fx claude "$SERVICES_SCOPE_HOME/lookups"
    assert_failure
    run grep -F '"database",' "$SERVICES_SCOPE_HOME/.config/dcg/config.toml"
    assert_success
    run grep -F '"cloud",' "$SERVICES_SCOPE_HOME/.config/dcg/config.toml"
    assert_success
}

@test "services setup scope requires both modules for explicit Claude guard installation" {
    services_setup_scope_fixture
    services_setup_scope_binary dcg
    services_setup_scope_binary claude
    local module
    for module in stack.dcg agents.claude; do
        services_setup_scope_select "$module"
        services_setup_scope_run '
            maybe_run_cli_action --install-claude-guard
            run_cli_action
        '
        assert_failure
        assert_output --partial "outside the saved installation selection"
        [[ ! -e "$SERVICES_SCOPE_HOME/provider-executed" ]]
    done
}

@test "services setup scope filters both interactive menus and propagates metadata failure" {
    services_setup_scope_fixture
    services_setup_scope_select agents.codex
    services_setup_scope_binary codex
    services_setup_scope_run '
        gum_choose() {
            printf "%s\n" "$@" > "$TARGET_HOME/plain-menu"
            printf "Refresh\n"
        }
        show_menu
        HAS_GUM=true
        gum() {
            case "$1" in
                filter) /usr/bin/cat > "$TARGET_HOME/gum-menu"; printf "Refresh\n" ;;
                table) /usr/bin/cat >/dev/null ;;
                *) : ;;
            esac
        }
        show_menu
        services_setup_credential_status_json() { return 2; }
        if check_all_status; then exit 91; fi
    '
    assert_success
    local menu
    for menu in plain-menu gum-menu; do
        run grep -F "Codex CLI" "$SERVICES_SCOPE_HOME/$menu"
        assert_success
        run grep -E "Claude Code|DCG|Vercel|Supabase|Wrangler|PostgreSQL|Gemini|Antigravity" "$SERVICES_SCOPE_HOME/$menu"
        assert_failure
    done
}

@test "services setup scope refuses omitted credential requirements before reading files" {
    services_setup_scope_fixture
    services_setup_scope_select agents.codex
    services_setup_scope_run '
        services_setup_credential_file_state() {
            printf "read\n" >> "$TARGET_HOME/credential-read"
            printf "missing\n"
        }
        maybe_run_cli_action --credential-status --require claude
        services_setup_credential_status_json
    '
    assert_equal "$status" 2
    assert_output --partial '"error":"required_service_outside_selection"'
    [[ ! -e "$SERVICES_SCOPE_HOME/credential-read" ]]
}

@test "services setup scope carries custom checkpoint and explicit bin directory literally to children" {
    services_setup_scope_fixture
    services_setup_scope_select agents.codex
    cp "$SERVICES_SCOPE_HOME/.acfs/state.json" "$SERVICES_SCOPE_HOME/custom safe.json"
    mkdir -p "$SERVICES_SCOPE_HOME/custom bin"
    cat > "$SERVICES_SCOPE_HOME/custom bin/context" <<'EOF_SCOPE_CONTEXT'
#!/bin/bash
printf '%s\n' "$ACFS_BIN_DIR" "$ACFS_STATE_FILE" "$HOME"
EOF_SCOPE_CONTEXT
    chmod +x "$SERVICES_SCOPE_HOME/custom bin/context"
    services_setup_scope_run '
        ACFS_BIN_DIR="$TARGET_HOME/custom bin"
        ACFS_STATE_FILE="$TARGET_HOME/custom safe.json"
        init_target_context
        run_as_user "$ACFS_BIN_DIR/context"
    '
    assert_success
    assert_output "$SERVICES_SCOPE_HOME/custom bin
$SERVICES_SCOPE_HOME/custom safe.json
$SERVICES_SCOPE_HOME"
}

@test "services setup scope reports DCG pack write failure through conditional dispatch" {
    services_setup_scope_fixture
    services_setup_scope_select stack.dcg
    services_setup_scope_binary dcg
    services_setup_scope_run '
        SERVICES_SETUP_NONINTERACTIVE=false
        gum_confirm() { return 0; }
        select_dcg_packs() { printf "database\n"; }
        # Use real filesystem failures for mkdir and tee, under the same
        # conditional call pattern as menus and batch setup.
        printf "blocked\n" > "$TARGET_HOME/.config"
        if configure_dcg; then exit 91; fi
    '
    assert_success
    assert_output --partial "Could not create DCG config directory"
    refute_output --partial "DCG config written"

    SERVICES_SCOPE_HOME="$BATS_TEST_TMPDIR/services-scope-tee"
    mkdir -p "$SERVICES_SCOPE_HOME/.acfs" "$SERVICES_SCOPE_HOME/.local/bin" \
        "$SERVICES_SCOPE_HOME/.config/dcg/config.toml"
    services_setup_scope_select stack.dcg
    services_setup_scope_binary dcg
    services_setup_scope_run '
        SERVICES_SETUP_NONINTERACTIVE=false
        gum_confirm() { return 0; }
        select_dcg_packs() { printf "database\n"; }
        if configure_dcg; then exit 91; fi
    '
    assert_success
    assert_output --partial "Could not write DCG config"
    refute_output --partial "DCG config written"
}

@test "installer sudoers staging is argv-only and fail-closed on missing visudo" {
    local installer="$PROJECT_ROOT/install.sh"
    local helper=""

    helper="$(sed -n '/^acfs_install_sudoers_dropin() {$/,/^}$/p' "$installer")"
    [[ -n "$helper" ]] || fail "sudoers helper not found"
    [[ "$helper" == *'acfs_early_system_binary_path visudo'* ]]
    [[ "$helper" == *'"/etc/sudoers.d/.${destination_name}.XXXXXX"'* ]]
    [[ "$helper" == *'if [[ -z "$mktemp_bin" || -z "$chmod_bin" || -z "$mv_bin" || -z "$rm_bin" || -z "$tee_bin" || -z "$visudo_bin" ]]'* ]]
    [[ "$helper" == *'"${sudo_prefix[@]}" "$mktemp_bin"'* ]]
    [[ "$helper" == *'"${sudo_prefix[@]}" "$tee_bin" -- "$staged_file"'* ]]
    [[ "$helper" == *'"$visudo_bin" -c -f "$staged_file"'* ]]
    [[ "$helper" == *'"$mv_bin" -f -- "$staged_file" "$destination"'* ]]
    [[ "$helper" == *'destination_name="${destination#/etc/sudoers.d/}"'* ]]
    [[ "$helper" == *'"$destination_name" == *[!A-Za-z0-9._-]*'* ]]
    [[ "$helper" != *'${TMPDIR'* ]]
    [[ "$helper" != *'"$install_bin"'* ]]
    [[ "$helper" != *'try_step_eval'* ]]

    run grep -F 'acfs_install_sudoers_dropin' "$installer"
    assert_success
    run grep -F "printf '%s ALL=(ALL) NOPASSWD:ALL" "$installer"
    assert_failure
}

@test "installer peer fixes preserve failure and trusted-path contracts" {
    local installer="$PROJECT_ROOT/install.sh"
    local base_block=""
    local stack_block=""
    local config_helper=""
    local config_merge_helper=""

    base_block="$(sed -n '/^ensure_base_deps() {$/,/^}$/p' "$installer")"
    [[ "$base_block" == *'acfs_early_system_binary_path pacman'* ]]
    [[ "$base_block" == *'"$pacman_bin" -Qq'* ]]
    [[ "$base_block" != *'if ! pacman -Qq'* ]]

    stack_block="$(sed -n '/^install_stack_phase() {$/,/^}$/p' "$installer")"
    [[ "$stack_block" == *'if [[ "$stack_phase_rc" -ne 0 ]]'* ]]
    [[ "$stack_block" == *'return "$stack_phase_rc"'* ]]

    config_helper="$(sed -n '/^acfs_resolve_existing_config_write_path() {$/,/^}$/p' "$installer")"
    [[ "$config_helper" == *'acfs_early_system_binary_path readlink'* ]]
    [[ "$config_helper" == *'"$readlink_bin" -f -- "$path"'* ]]
    config_merge_helper="$(sed -n '/^acfs_merge_existing_json_config_as_target() {$/,/^}$/p' "$installer")"
    [[ "$config_merge_helper" == *'acfs_early_system_binary_path mktemp'* ]]
    [[ "$config_merge_helper" == *'run_as_target "$mktemp_bin" "${write_path}.tmp.XXXXXX"'* ]]
    [[ "$config_merge_helper" == *'run_as_target "$mv_bin" -f -- "$temp_path" "$write_path"'* ]]
    # Code, not the comment that names the anti-pattern, must avoid .tmp.$$.
    [[ "$(grep -v '^[[:space:]]*#' <<< "$config_merge_helper")" != *'.tmp.$$'* ]]
    run grep -F 'readlink -f "$claude_settings_file" 2>/dev/null || printf' "$installer"
    assert_failure
    run grep -F 'tmp_settings="${claude_settings_write_path}.tmp.$$"' "$installer"
    assert_failure
}

@test "installer bootstrap checksum ignores PATH-poisoned hash tools" {
    local installer="$PROJECT_ROOT/install.sh"
    local fixture="$BATS_TEST_TMPDIR/checksum-fixture"
    local poison_dir="$BATS_TEST_TMPDIR/checksum-poison-bin"
    local poison_marker="$BATS_TEST_TMPDIR/checksum-poison-used"
    local resolver_helper=""
    local checksum_helper=""

    resolver_helper="$(sed -n '/^acfs_early_system_binary_path() {$/,/^}$/p' "$installer")"
    checksum_helper="$(sed -n '/^acfs_calculate_file_sha256() {$/,/^}$/p' "$installer")"
    [[ -n "$resolver_helper" && -n "$checksum_helper" ]]

    mkdir -p "$poison_dir"
    printf 'abc' > "$fixture"
    for tool in sha256sum shasum; do
        cat > "$poison_dir/$tool" <<EOF
#!/usr/bin/env bash
: > "$poison_marker"
printf '%064d  poison\n' 0
EOF
        chmod +x "$poison_dir/$tool"
    done

    eval "$resolver_helper"
    eval "$checksum_helper"
    export PATH="$poison_dir:$PATH"

    run acfs_calculate_file_sha256 "$fixture"
    assert_success
    assert_output 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
    [[ ! -e "$poison_marker" ]] || fail "PATH-poisoned checksum tool was executed"

    [[ "$checksum_helper" == *'acfs_early_system_binary_path sha256sum'* ]]
    [[ "$checksum_helper" == *'acfs_early_system_binary_path shasum'* ]]
    [[ "$checksum_helper" == *'^[0-9A-Fa-f]{64}$'* ]]
    [[ "$checksum_helper" != *'command_exists sha256sum'* ]]
    [[ "$checksum_helper" != *'sha256sum "$file_path" |'* ]]
    [[ "$checksum_helper" != *'shasum -a 256 "$file_path" |'* ]]
}

@test "installer enforces its documented Bash 4.4 minimum" {
    local installer="$PROJECT_ROOT/install.sh"
    local guard=""

    guard="$(sed -n '/^# Bash version guard/,/^# Enable shell tracing/p' "$installer")"
    [[ "$guard" == *'${BASH_VERSINFO[0]:-0}" -lt 4'* ]]
    [[ "$guard" == *'${BASH_VERSINFO[1]:-0}" -lt 4'* ]]
    [[ "$guard" == *'${BASH_VERSINFO[1]:-0}" -ge 4'* ]]
    [[ "$guard" == *'*.sh) _acfs_can_reexec=true'* ]]
    [[ "$guard" == *'pipe directly to the newer interpreter'* ]]
    [[ "$guard" != *'_acfs_cand_major'* ]]
}

@test "installer retry loops sleep once between attempts and never after exhaustion" {
    local installer_retry=""
    local security_retry=""
    local retry_body=""

    installer_retry="$(sed -n '/^acfs_curl_with_retry() {$/,/^}$/p' "$PROJECT_ROOT/install.sh")"
    security_retry="$(sed -n '/^acfs_download_to_file() {$/,/^}$/p' "$PROJECT_ROOT/scripts/lib/security.sh")"

    for retry_body in "$installer_retry" "$security_retry"; do
        [[ "$retry_body" == *'if (( attempt + 1 >= max_attempts ))'* ]]
        [[ "$retry_body" == *'delay="${ACFS_CURL_RETRY_DELAYS[$((attempt + 1))]}"'* ]]
        [[ "$retry_body" == *'delay="$server_delay"'* ]]
        [[ "$(grep -c 'sleep "\$delay"' <<< "$retry_body")" -eq 1 ]]
        [[ "$retry_body" != *'sleep "$server_delay"'* ]]
    done
    [[ "$installer_retry" == *'return "$exit_code"'* ]]
    [[ "$security_retry" == *'return "$status"'* ]]
}

@test "support redaction and generated-file staging fail closed portably" {
    local support="$PROJECT_ROOT/scripts/lib/support.sh"
    local private_key_redactor=""
    local bundle_redactor=""
    local scratch_allocator=""
    local hook="$PROJECT_ROOT/scripts/hooks/pre-commit"
    local fixture="$BATS_TEST_TMPDIR/private-key.log"
    local original_key=$'-----BEGIN PRIVATE KEY-----\nfixture-private-key-body\n-----END PRIVATE KEY-----\npublic diagnostic'

    private_key_redactor="$(sed -n '/^redact_private_key_blocks() {$/,/^}$/p' "$support")"
    bundle_redactor="$(sed -n '/^redact_bundle() {$/,/^}$/p' "$support")"
    scratch_allocator="$(sed -n '/^support_redaction_tempfile() {$/,/^}$/p' "$support")"
    [[ "$private_key_redactor" == *'tmp_file=$(support_redaction_tempfile "$file") || return 1'* ]]
    [[ "$scratch_allocator" == *'mktemp "${file}.redacted.XXXXXX"'* ]]
    [[ "$private_key_redactor" == *'return 1'* ]]
    [[ "$private_key_redactor" != *'|| return 0'* ]]
    [[ "$bundle_redactor" == *'if ! redact_file "$file"'* ]]

    printf '%s\n' "$original_key" > "$fixture"
    run bash -c 'source "$1"; SUPPORT_REDACTION_TEMP_DIR="$3/missing-parent"; redact_private_key_blocks "$2"' \
        _ "$support" "$fixture" "$BATS_TEST_TMPDIR"
    assert_failure
    assert_equal "$(<"$fixture")" "$original_key"
    run bash -c 'source "$1"; unset SUPPORT_REDACTION_TEMP_DIR; redact_private_key_blocks "$2"' \
        _ "$support" "$fixture"
    assert_success
    assert_equal "$(<"$fixture")" $'<REDACTED:private_key>\npublic diagnostic'

    run grep -F 'if ! redact_bundle "$bundle_dir"' "$support"
    assert_success
    run grep -F "before_hash=\$(md5sum \"\$file\" 2>/dev/null | awk '{print \$1}') || return 0" "$support"
    assert_failure

    run grep -F 'xargs -r' "$hook"
    assert_failure
    run grep -F 'while IFS= read -r generated_file' "$hook"
    assert_success
}

@test "preflight buffers TOON output before falling back to JSON" {
    local preflight="$PROJECT_ROOT/scripts/preflight.sh"

    run grep -F 'local toon_output=""' "$preflight"
    assert_success
    run grep -F "if toon_output=\"\$(printf '%s\\n' \"\$toon_json\" | tru --encode)\"; then" "$preflight"
    assert_success
    run grep -F "printf '%s\\n' \"\$toon_output\"" "$preflight"
    assert_success
    run grep -F "printf '%s\\n' \"\$toon_json\"" "$preflight"
    assert_success
    run grep -F 'emit_json_summary | tru --encode' "$preflight"
    assert_failure
    run grep -F 'tru --encode || printf' "$preflight"
    assert_failure
}

@test "password setup hides secrets without hiding chpasswd diagnostics" {
    local installer_block=""
    local user_block=""

    installer_block="$(sed -n '/local chpasswd_xtrace_was_on=0/,+8p' "$PROJECT_ROOT/install.sh")"
    user_block="$(sed -n '/local chpasswd_xtrace_was_on=0/,+8p' "$PROJECT_ROOT/scripts/lib/user.sh")"

    for password_block in "$installer_block" "$user_block"; do
        [[ "$password_block" == *'set +x'* ]]
        [[ "$password_block" == *'chpasswd || chpasswd_rc=$?'* ]]
        [[ "$password_block" == *'[[ "$chpasswd_rc" -eq 0 ]]'* ]]
        [[ "$password_block" != *'} 2>/dev/null'* ]]
    done
}

@test "verified installer staging rejects shared non-sticky directories fail-closed" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"
    local helper=""

    helper="$(sed -n '/^update_create_target_readable_temp_file() {$/,/^}$/p' "$update")"
    [[ "$helper" == *'-z "$stat_bin"'* ]]
    [[ "$helper" == *"-c '%a'"* ]]
    [[ "$helper" == *'dir_mode_value=$((8#$dir_mode))'* ]]
    [[ "$helper" == *'(dir_mode_value & 0022) != 0'* ]]
    [[ "$helper" == *'! -k "$tmpdir_candidate"'* ]]
    [[ "$helper" == *'if [[ "$dir_uid" != "0" && "$dir_uid" != "$EUID" ]]'* ]]
    [[ "$helper" == *'! -f "$tmp_file" || -L "$tmp_file" || "$file_uid" != "$EUID"'* ]]
    [[ "$helper" != *"-c '%A'"* ]]
}

@test "services setup recognizes quoted and chained DCG command tokens" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local regex=""

    regex="$(sed -n "s/^[[:space:]]*local dcg_command_pattern='\\(.*\\)'$/\\1/p" "$services_setup" | head -n 1)"
    [[ -n "$regex" ]] || fail "DCG command regex not found"
    run jq -n \
        --arg re "$regex" \
        --arg bare 'dcg test "$CLAUDE_TOOL_INPUT"' \
        --arg quoted '"/home/acfs/.local/bin/dcg" test' \
        --arg chained 'prepare && dcg; finish' \
        --arg unrelated '/home/acfs/bin/dcg_notify.sh' \
        '$bare | test($re) and ($quoted | test($re)) and ($chained | test($re)) and (($unrelated | test($re)) | not)'
    assert_success
    assert_output "true"
}

@test "agy atomic writes preserve config symlinks and mode before replace" {
    local launcher="$PROJECT_ROOT/scripts/lib/agy_locked.py"
    local writer=""

    writer="$(sed -n '/^def write_text_if_changed(path, value, mode=None):$/,/^def write_json_if_changed/p' "$launcher")"
    [[ "$writer" == *'if path.is_symlink():'* ]]
    [[ "$writer" == *'path = path.resolve(strict=True)'* ]]
    [[ "$writer" == *'except (OSError, RuntimeError) as exc:'* ]]
    [[ "$writer" == *'tempfile.NamedTemporaryFile('* ]]
    [[ "$writer" == *'dir=path.parent'* ]]
    [[ "$writer" == *'delete=False'* ]]
    [[ "$writer" == *'os.fsync(tmp_file.fileno())'* ]]
    [[ "$writer" == *'os.fchmod(tmp_file.fileno(), mode)'* ]]
    [[ "$writer" == *'os.replace(tmp_path, path)'* ]]
    [[ "$writer" == *'tmp_path.unlink()'* ]]
}

# Refreshing the launchers primes Antigravity's settings, and the launcher only
# does that when the deployed ACFS runtime can read the saved policy.
deploy_agy_policy_runtime() {
    mkdir -p "$HOME/.acfs/scripts/lib" "$HOME/.acfs/scripts/generated"
    cp "$PROJECT_ROOT/scripts/lib/state.sh" "$HOME/.acfs/scripts/lib/"
    cp "$PROJECT_ROOT/scripts/generated/manifest_index.sh" "$HOME/.acfs/scripts/generated/"
    export ACFS_SYSTEM_STATE_FILE="$HOME/no-system-state.json"
}

@test "agy launcher refresh preserves the real binary across wrapper revisions" {
    local target_bin="$HOME/.local/bin"
    deploy_agy_policy_runtime
    mkdir -p "$target_bin"
    printf '%s\n' "real-antigravity-v1" > "$target_bin/agy-real"
    chmod +x "$target_bin/agy-real"
    printf '%s\n' \
        '#!/usr/bin/env python3' \
        '"""Launch Antigravity CLI with ACFS pinned defaults and dcg guard wiring."""' \
        'print("old wrapper")' > "$target_bin/agy"
    chmod +x "$target_bin/agy"

    DRY_RUN=false
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_preferred_user_bin_dir() { printf '%s\n' "$target_bin"; }
    log_item() { :; }
    update_run_in_target_context() { shift; "$@"; }

    run update_install_agy_locked_launchers
    assert_success
    [[ "$(< "$target_bin/agy-real")" == "real-antigravity-v1" ]]
    [[ -s "$HOME/.gemini/antigravity-cli/settings.json" ]]
    run cmp -s "$PROJECT_ROOT/scripts/lib/agy_locked.py" "$target_bin/agy"
    assert_success
}

@test "agy launcher refresh promotes a newly updated real binary" {
    local target_bin="$HOME/.local/bin"
    deploy_agy_policy_runtime
    mkdir -p "$target_bin"
    printf '%s\n' "real-antigravity-v1" > "$target_bin/agy-real"
    printf '%s\n' "real-antigravity-v2" > "$target_bin/agy"
    chmod +x "$target_bin/agy-real" "$target_bin/agy"

    DRY_RUN=false
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_preferred_user_bin_dir() { printf '%s\n' "$target_bin"; }
    log_item() { :; }
    update_run_in_target_context() { shift; "$@"; }

    run update_install_agy_locked_launchers
    assert_success
    [[ "$(< "$target_bin/agy-real")" == "real-antigravity-v2" ]]
    run cmp -s "$PROJECT_ROOT/scripts/lib/agy_locked.py" "$target_bin/agy"
    assert_success
}

@test "acfs services start propagates an unhealthy existing session" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    run bash -c '
        source "$1"
        set +e
        _initialize_bins() { :; }
        _require_tmux() { :; }
        _session_exists() { return 0; }
        cmd_repair() { return 0; }
        cmd_status() { return 23; }
        cmd_start
    ' _ "$services"
    assert_failure 23
    assert_output --partial "repairing any service that is not running"
}

@test "acfs services reuses an external owner without requiring am or failing stop" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    run bash -c '
        source "$1"
        set +e
        _initialize_bins() {
            _AM_BIN=""
            _CM_BIN="/usr/bin/true"
            _CASS_BIN="/usr/bin/true"
            _CURL_BIN="/usr/bin/true"
        }
        _require_tmux() { :; }
        _session_exists() { return 1; }
        _agent_mail_is_healthy() { return 0; }
        _native_agent_mail_unit_available() { return 1; }
        _native_agent_mail_is_active() { return 1; }
        _validate_http_endpoints() { :; }
        _DRY_RUN=true
        cmd_start || exit $?
        _DRY_RUN=false
        cmd_stop
    ' _ "$services"

    assert_success
    refute_output --partial "Missing binary: am"
    assert_output --partial "Would reuse or start Agent Mail"
    assert_output --partial "it was left untouched"
}

@test "acfs services socket probe includes the requested host" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local fake_lsof="$BATS_TEST_TMPDIR/acfs-services-lsof"
    local lsof_args="$BATS_TEST_TMPDIR/acfs-services-lsof-args"

    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" > "$ACFS_TEST_LSOF_ARGS"\nexit 1\n' > "$fake_lsof"
    chmod +x "$fake_lsof"

    run env ACFS_TEST_LSOF_ARGS="$lsof_args" bash -c '
        source "$1"
        set +e
        _LSOF_BIN="$2"
        _SS_BIN=""
        _port_is_listening 127.0.0.2 8766
    ' _ "$services" "$fake_lsof"
    assert_failure

    run cat "$lsof_args"
    assert_success
    assert_output --partial "-iTCP@127.0.0.2:8766"
}

@test "sync_acfs_deployed deploys install-time runtime assets and executable modes" {
    local temp_root
    local repo_root
    local deployed_home
    local log_file

    temp_root="$(create_temp_dir)"
    repo_root="$temp_root/repo"
    deployed_home="$HOME/.acfs"
    log_file="$temp_root/update.log"

    mkdir -p \
        "$repo_root/acfs/onboard/lessons" \
        "$repo_root/acfs/tmux" \
        "$repo_root/packages/onboard" \
        "$repo_root/scripts/completions" \
        "$repo_root/scripts/generated" \
        "$repo_root/scripts/lib/newproj_screens" \
        "$deployed_home"

    printf "tmux-runtime\n" > "$repo_root/acfs/tmux/tmux.conf"
    printf "lesson-runtime\n" > "$repo_root/acfs/onboard/lessons/00_welcome.md"
    printf "#!/usr/bin/env bash\nprintf 'onboard-runtime\\n'\n" > "$repo_root/packages/onboard/onboard.sh"
    printf "manifest-runtime\n" > "$repo_root/acfs.manifest.yaml"
    printf "zsh-completion-runtime\n" > "$repo_root/scripts/completions/_acfs"
    printf "bash-completion-runtime\n" > "$repo_root/scripts/completions/acfs.bash"
    printf "#!/usr/bin/env bash\nprintf 'agents-runtime\\n'\n" > "$repo_root/scripts/generate-root-agents-md.sh"
    printf "#!/usr/bin/env bash\nprintf 'generated-runtime\\n'\n" > "$repo_root/scripts/generated/install_stack.sh"
    printf "output-runtime\n" > "$repo_root/scripts/lib/output.sh"
    printf "gum-runtime\n" > "$repo_root/scripts/lib/gum_ui.sh"
    printf "progress-runtime\n" > "$repo_root/scripts/lib/progress.sh"
    printf "install-helpers-runtime\n" > "$repo_root/scripts/lib/install_helpers.sh"
    printf "github-api-runtime\n" > "$repo_root/scripts/lib/github_api.sh"
    printf "tools-runtime\n" > "$repo_root/scripts/lib/tools.sh"
    printf "notify-runtime\n" > "$repo_root/scripts/lib/notify.sh"
    printf "newproj-runtime\n" > "$repo_root/scripts/lib/newproj.sh"
    printf "screen-runtime\n" > "$repo_root/scripts/lib/newproj_screens/screen_welcome.sh"

    ACFS_REPO_ROOT="$repo_root"
    ACFS_HOME="$deployed_home"
    UPDATE_LOG_FILE="$log_file"
    DRY_RUN=false

    update_runtime_acfs_home() { printf '%s\n' "$deployed_home"; }
    update_target_home() { printf '%s\n' "$HOME"; }

    run sync_acfs_deployed
    assert_success

    run cat "$deployed_home/tmux/tmux.conf"
    assert_success
    assert_output "tmux-runtime"
    run cat "$deployed_home/onboard/lessons/00_welcome.md"
    assert_success
    assert_output "lesson-runtime"
    run cat "$deployed_home/acfs.manifest.yaml"
    assert_success
    assert_output "manifest-runtime"
    run cat "$deployed_home/completions/_acfs"
    assert_success
    assert_output "zsh-completion-runtime"
    run cat "$deployed_home/completions/acfs.bash"
    assert_success
    assert_output "bash-completion-runtime"
    run cat "$deployed_home/scripts/lib/output.sh"
    assert_success
    assert_output "output-runtime"
    run cat "$deployed_home/scripts/lib/gum_ui.sh"
    assert_success
    assert_output "gum-runtime"
    run cat "$deployed_home/scripts/lib/progress.sh"
    assert_success
    assert_output "progress-runtime"
    run cat "$deployed_home/scripts/lib/install_helpers.sh"
    assert_success
    assert_output "install-helpers-runtime"
    run cat "$deployed_home/scripts/lib/github_api.sh"
    assert_success
    assert_output "github-api-runtime"
    run cat "$deployed_home/scripts/lib/tools.sh"
    assert_success
    assert_output "tools-runtime"
    run cat "$deployed_home/scripts/lib/notify.sh"
    assert_success
    assert_output "notify-runtime"
    run cat "$deployed_home/scripts/lib/newproj.sh"
    assert_success
    assert_output "newproj-runtime"
    run cat "$deployed_home/scripts/lib/newproj_screens/screen_welcome.sh"
    assert_success
    assert_output "screen-runtime"
    run cat "$deployed_home/bin/flywheel-update-agents-md"
    assert_success
    assert_output --partial "agents-runtime"
    run cat "$deployed_home/scripts/generated/install_stack.sh"
    assert_success
    assert_output --partial "generated-runtime"

    [[ -x "$deployed_home/onboard/onboard.sh" ]]
    [[ -x "$deployed_home/bin/flywheel-update-agents-md" ]]
    [[ -x "$deployed_home/scripts/generated/install_stack.sh" ]]
    [[ -x "$deployed_home/scripts/lib/output.sh" ]]
    [[ -x "$deployed_home/scripts/lib/install_helpers.sh" ]]
    [[ -x "$deployed_home/scripts/lib/github_api.sh" ]]
    [[ -x "$deployed_home/scripts/lib/newproj_screens/screen_welcome.sh" ]]

    run grep -F "Synced acfs/onboard/lessons/00_welcome.md -> $deployed_home/onboard/lessons/00_welcome.md" "$log_file"
    assert_success
}

@test "runtime mode repair precedes scoped deployment into safe paths" {
    local temp_root repo_root deployed_home
    mode_of() { stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"; }

    temp_root="$(create_temp_dir)"
    repo_root="$temp_root/repo"
    deployed_home="$HOME/.acfs"
    mkdir -p "$repo_root/scripts/lib" "$deployed_home/scripts/lib" "$deployed_home/.git/objects"

    # What a self-managed checkout looks like after `git pull` under a
    # per-user-group umask of 0002.
    umask 002
    printf "inventory-runtime\n" > "$repo_root/scripts/lib/swarm_inventory.sh"
    printf "probe-runtime\n" > "$deployed_home/scripts/lib/swarm_fleet_probe.sh"
    printf "#!/usr/bin/env bash\n" > "$deployed_home/install.sh"
    printf "ref: refs/heads/main\n" > "$deployed_home/.git/HEAD"
    chmod 664 "$deployed_home/scripts/lib/swarm_fleet_probe.sh" "$deployed_home/.git/HEAD"
    chmod 666 "$deployed_home/install.sh"
    chmod 775 "$deployed_home" "$deployed_home/scripts" "$deployed_home/scripts/lib" \
        "$deployed_home/.git" "$deployed_home/.git/objects"

    ACFS_REPO_ROOT="$repo_root"
    UPDATE_LOG_FILE="$temp_root/update.log"
    DRY_RUN=false
    update_runtime_acfs_home() { printf '%s\n' "$deployed_home"; }
    update_target_home() { printf '%s\n' "$HOME"; }

    # Scope validation refuses a shared-writable deployment. Test the mode
    # repair primitive explicitly before retrying deployment with safe paths.
    run sync_acfs_deployed
    assert_failure
    [[ "$(mode_of "$deployed_home")" == "775" ]]
    [[ ! -e "$deployed_home/scripts/lib/swarm_inventory.sh" ]]

    run update_normalize_runtime_modes "$deployed_home"
    assert_success
    run sync_acfs_deployed
    assert_success

    [[ "$(mode_of "$deployed_home/scripts/lib/swarm_fleet_probe.sh")" == "644" ]]
    [[ "$(mode_of "$deployed_home/scripts/lib/swarm_inventory.sh")" == "755" ]]
    [[ "$(mode_of "$deployed_home/install.sh")" == "644" ]]
    [[ "$(mode_of "$deployed_home")" == "755" ]]
    [[ "$(mode_of "$deployed_home/scripts")" == "755" ]]
    [[ "$(mode_of "$deployed_home/scripts/lib")" == "755" ]]
    # git owns its own metadata; it is left exactly as it was.
    [[ "$(mode_of "$deployed_home/.git")" == "775" ]]
    [[ "$(mode_of "$deployed_home/.git/HEAD")" == "664" ]]
    run grep -F "Removed group/other write from" "$temp_root/update.log"
    assert_success
}

@test "update_normalize_runtime_modes leaves modes alone in dry-run and outside a runtime home" {
    local temp_root runtime
    mode_of() { stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"; }

    temp_root="$(create_temp_dir)"
    runtime="$temp_root/acfs"
    # Only the file below is writable by others, whatever the caller's umask.
    umask 022
    mkdir -p "$runtime/scripts"
    printf "x\n" > "$runtime/scripts/a.sh"
    chmod 664 "$runtime/scripts/a.sh"
    UPDATE_LOG_FILE="$temp_root/update.log"

    DRY_RUN=true
    update_normalize_runtime_modes "$runtime"
    [[ "$(mode_of "$runtime/scripts/a.sh")" == "664" ]]
    run grep -F "Would remove group/other write from 1 path(s) under $runtime" "$UPDATE_LOG_FILE"
    assert_success

    DRY_RUN=false
    HOME="$runtime" update_normalize_runtime_modes "$runtime"
    [[ "$(mode_of "$runtime/scripts/a.sh")" == "664" ]]
    ln -s "$runtime" "$temp_root/acfs-link"
    update_normalize_runtime_modes "$temp_root/acfs-link"
    [[ "$(mode_of "$runtime/scripts/a.sh")" == "664" ]]

    update_normalize_runtime_modes "$runtime"
    [[ "$(mode_of "$runtime/scripts/a.sh")" == "644" ]]
}

@test "update_normalize_runtime_modes as root repairs only a root-owned runtime" {
    [[ "$EUID" -eq 0 ]] || skip "needs root (root must not chmod inside a user-writable tree)"
    local temp_root user_runtime root_runtime other_uid
    mode_of() { stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"; }

    temp_root="$(create_temp_dir)"
    user_runtime="$temp_root/user-acfs"
    root_runtime="$temp_root/root-acfs"
    umask 022
    mkdir -p "$user_runtime/scripts" "$root_runtime/scripts"
    : > "$user_runtime/scripts/a.sh"
    : > "$root_runtime/scripts/a.sh"
    chmod 664 "$user_runtime/scripts/a.sh" "$root_runtime/scripts/a.sh"
    other_uid=65534
    chown -R "$other_uid" "$user_runtime"
    UPDATE_LOG_FILE="$temp_root/update.log"
    DRY_RUN=false

    update_normalize_runtime_modes "$user_runtime"
    [[ "$(mode_of "$user_runtime/scripts/a.sh")" == "664" ]]
    run grep -F "Skipped runtime mode repair under $user_runtime as root (owner uid $other_uid)" "$UPDATE_LOG_FILE"
    assert_success

    update_normalize_runtime_modes "$root_runtime"
    [[ "$(mode_of "$root_runtime/scripts/a.sh")" == "644" ]]
}

@test "update_normalize_runtime_modes fixes more paths than one chmod batch and keeps .git with a trailing slash" {
    local temp_root runtime i
    mode_of() { stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"; }

    temp_root="$(create_temp_dir)"
    runtime="$temp_root/acfs"
    umask 022
    mkdir -p "$runtime/cache" "$runtime/.git"
    for ((i = 0; i < 1200; i++)); do
        : > "$runtime/cache/f$i"
    done
    printf 'ref: refs/heads/main\n' > "$runtime/.git/HEAD"
    chmod 664 "$runtime"/cache/* "$runtime/.git/HEAD"
    UPDATE_LOG_FILE="$temp_root/update.log"
    DRY_RUN=false

    update_normalize_runtime_modes "$runtime/"

    run grep -F "Removed group/other write from 1200 path(s) under $runtime" "$UPDATE_LOG_FILE"
    assert_success
    [[ "$(mode_of "$runtime/cache/f0")" == "644" ]]
    [[ "$(mode_of "$runtime/cache/f1199")" == "644" ]]
    [[ "$(mode_of "$runtime/.git/HEAD")" == "664" ]]
}

@test "deployment syncs current immutable runtime assets and executable modes" {
    local temp_root
    local seed_repo
    local origin_repo
    local work_repo
    local deployed_home
    local log_file

    temp_root="$(create_temp_dir)"
    seed_repo="$temp_root/seed"
    origin_repo="$temp_root/origin.git"
    work_repo="$temp_root/work"
    deployed_home="$HOME/.acfs"
    log_file="$temp_root/update.log"

    mkdir -p "$seed_repo/scripts/lib" "$deployed_home/scripts/lib" "$deployed_home/bin"
    git -C "$seed_repo" init -b main >/dev/null
    git -C "$seed_repo" config user.email test@example.invalid
    git -C "$seed_repo" config user.name "ACFS Test"
    printf "#!/usr/bin/env bash\nprintf 'fresh-acfs-doctor\\n'\n" > "$seed_repo/scripts/lib/doctor.sh"
    printf "fresh-stack-lib\n" > "$seed_repo/scripts/lib/stack.sh"
    git -C "$seed_repo" add scripts/lib/doctor.sh scripts/lib/stack.sh
    git -C "$seed_repo" commit -m base >/dev/null

    git clone --bare "$seed_repo" "$origin_repo" >/dev/null 2>&1
    git clone "$origin_repo" "$work_repo" >/dev/null 2>&1

    ACFS_REPO_ROOT="$work_repo"
    ACFS_HOME="$deployed_home"
    UPDATE_LOG_FILE="$log_file"
    UPDATE_SELF=true
    ACFS_SELF_UPDATE_DONE=false
    DRY_RUN=false
    BOOTSTRAP_SELF_UPDATE=false
    ACFS_VERSION_DISPLAY="vtest"
    NO_COLOR=1
    RED="" GREEN="" YELLOW="" CYAN="" BOLD="" DIM="" NC=""

    update_runtime_acfs_home() { printf '%s\n' "$deployed_home"; }
    update_target_home() { printf '%s\n' "$HOME"; }
    log_item() { printf "%s|%s|%s\n" "$1" "$2" "${3:-}"; }

    local source_ref
    source_ref="$(git -C "$work_repo" rev-parse HEAD)"
    run sync_acfs_deployed "$source_ref"
    assert_success
    run cat "$deployed_home/scripts/lib/stack.sh"
    assert_success
    assert_output "fresh-stack-lib"
    run "$deployed_home/bin/acfs"
    assert_success
    assert_output "fresh-acfs-doctor"
    [[ -x "$deployed_home/bin/acfs" ]]
    run grep -F "Synced $source_ref:scripts/lib/stack.sh -> $deployed_home/scripts/lib/stack.sh" "$log_file"
    assert_success
}

@test "deployment copies immutable CHANGELOG.md where acfs changelog reads it" {
    local temp_root
    local seed_repo
    local origin_repo
    local work_repo
    local deployed_home
    local log_file

    temp_root="$(create_temp_dir)"
    seed_repo="$temp_root/seed"
    origin_repo="$temp_root/origin.git"
    work_repo="$temp_root/work"
    deployed_home="$HOME/.acfs"
    log_file="$temp_root/update.log"

    # Neither install.sh nor update.sh used to deploy it, so `acfs changelog`
    # failed with "CHANGELOG.md not found" on every install.
    mkdir -p "$seed_repo" "$deployed_home"
    git -C "$seed_repo" init -b main >/dev/null
    git -C "$seed_repo" config user.email test@example.invalid
    git -C "$seed_repo" config user.name "ACFS Test"
    printf '# Changelog\n\n## [0.0.1] - 2026-01-01\n' > "$seed_repo/CHANGELOG.md"
    git -C "$seed_repo" add CHANGELOG.md
    git -C "$seed_repo" commit -m base >/dev/null

    git clone --bare "$seed_repo" "$origin_repo" >/dev/null 2>&1
    git clone "$origin_repo" "$work_repo" >/dev/null 2>&1

    ACFS_REPO_ROOT="$work_repo"
    ACFS_HOME="$deployed_home"
    UPDATE_LOG_FILE="$log_file"
    UPDATE_SELF=true
    ACFS_SELF_UPDATE_DONE=false
    DRY_RUN=false
    BOOTSTRAP_SELF_UPDATE=false
    ACFS_VERSION_DISPLAY="vtest"
    NO_COLOR=1
    RED="" GREEN="" YELLOW="" CYAN="" BOLD="" DIM="" NC=""

    update_runtime_acfs_home() { printf '%s\n' "$deployed_home"; }
    update_target_home() { printf '%s\n' "$HOME"; }
    log_item() { printf "%s|%s|%s\n" "$1" "$2" "${3:-}"; }

    local source_ref
    source_ref="$(git -C "$work_repo" rev-parse HEAD)"
    run sync_acfs_deployed "$source_ref"
    assert_success
    run cmp -s "$seed_repo/CHANGELOG.md" "$deployed_home/CHANGELOG.md"
    assert_success
    run grep -F "Synced $source_ref:CHANGELOG.md -> $deployed_home/CHANGELOG.md" "$log_file"
    assert_success
}

@test "fetched deployment preserves dirty checkout and keeps every runtime file pinned" {
    local temp_root
    local seed_repo
    local origin_repo
    local work_repo
    local deployed_home
    local log_file
    local local_head
    local selected_head
    local global_wrapper_path

    temp_root="$(create_temp_dir)"
    seed_repo="$temp_root/seed"
    origin_repo="$temp_root/origin.git"
    work_repo="$temp_root/work"
    deployed_home="$HOME/.acfs"
    log_file="$temp_root/update.log"
    global_wrapper_path="$temp_root/global-wrapper"

    mkdir -p "$seed_repo/scripts/lib" "$seed_repo/scripts/generated" "$deployed_home/bin" "$deployed_home/scripts/lib" "$deployed_home/scripts/generated"
    git -C "$seed_repo" init -b main >/dev/null
    git -C "$seed_repo" config user.email test@example.invalid
    git -C "$seed_repo" config user.name "ACFS Test"
    printf "#!/usr/bin/env bash\nprintf 'base-global-acfs\\n'\n" > "$seed_repo/scripts/acfs-global"
    printf "#!/usr/bin/env bash\nprintf 'base-acfs-doctor\\n'\n" > "$seed_repo/scripts/lib/doctor.sh"
    printf "base-update\n" > "$seed_repo/scripts/lib/update.sh"
    printf "base-stack-lib\n" > "$seed_repo/scripts/lib/stack.sh"
    printf "base-generated\n" > "$seed_repo/scripts/generated/install_stack.sh"
    git -C "$seed_repo" add scripts/acfs-global scripts/lib/doctor.sh scripts/lib/update.sh scripts/lib/stack.sh scripts/generated/install_stack.sh
    git -C "$seed_repo" commit -m base >/dev/null

    git clone --bare "$seed_repo" "$origin_repo" >/dev/null 2>&1
    git clone "$origin_repo" "$work_repo" >/dev/null 2>&1
    git -C "$seed_repo" remote add origin "$origin_repo"

    printf "#!/usr/bin/env bash\nprintf 'remote-global-acfs\\n'\n" > "$seed_repo/scripts/acfs-global"
    printf "#!/usr/bin/env bash\nprintf 'remote-acfs-doctor\\n'\n" > "$seed_repo/scripts/lib/doctor.sh"
    printf "remote-stack-lib\n" > "$seed_repo/scripts/lib/stack.sh"
    printf "remote-generated\n" > "$seed_repo/scripts/generated/install_stack.sh"
    git -C "$seed_repo" add scripts/acfs-global scripts/lib/doctor.sh scripts/lib/stack.sh scripts/generated/install_stack.sh
    git -C "$seed_repo" commit -m "remote runtime update" >/dev/null
    git -C "$seed_repo" push origin main >/dev/null 2>&1
    selected_head="$(git -C "$seed_repo" rev-parse HEAD)"

    printf "local-dirty-update\n" > "$work_repo/scripts/lib/update.sh"
    printf "#!/usr/bin/env bash\nprintf 'stale-acfs-doctor\\n'\n" > "$deployed_home/bin/acfs"
    chmod 644 "$deployed_home/bin/acfs"
    printf "stale-stack-lib\n" > "$deployed_home/scripts/lib/stack.sh"
    printf "stale-generated\n" > "$deployed_home/scripts/generated/install_stack.sh"
    local_head="$(git -C "$work_repo" rev-parse HEAD)"

    ACFS_REPO_ROOT="$work_repo"
    ACFS_HOME="$deployed_home"
    UPDATE_LOG_FILE="$log_file"
    UPDATE_SELF=true
    ACFS_SELF_UPDATE_DONE=false
    DRY_RUN=false
    BOOTSTRAP_SELF_UPDATE=false
    ACFS_VERSION_DISPLAY="vtest"
    NO_COLOR=1
    RED="" GREEN="" YELLOW="" CYAN="" BOLD="" DIM="" NC=""

    is_expected_acfs_origin_url() { [[ "$1" == "$origin_repo" ]]; }
    update_runtime_acfs_home() { printf '%s\n' "$deployed_home"; }
    update_target_home() { printf '%s\n' "$HOME"; }
    log_item() { printf "%s|%s|%s\n" "$1" "$2" "${3:-}"; }

    # Exercise the immutable per-file deployment boundary. Admission and
    # same-PID execution require the complete fixtures in deployment tests.
    sync_fetched_runtime() {
        local source_ref
        source_ref="$(update_bootstrap_fetch_revision)" || return $?
        [[ "$source_ref" == "$selected_head" ]] || return 1
        update_bootstrap_advance_checkout "$source_ref" || return $?
        sync_acfs_deployed "$source_ref" || return $?
        sync_acfs_global_wrapper "$source_ref" "$global_wrapper_path"
    }
    run sync_fetched_runtime
    assert_success
    assert_output --partial "warn|ACFS checkout|preserving branch and tracked modifications"
    [[ "$(git -C "$work_repo" rev-parse HEAD)" == "$local_head" ]]
    [[ "$(bash "$work_repo/scripts/lib/doctor.sh")" == "base-acfs-doctor" ]]
    [[ "$(cat "$work_repo/scripts/lib/stack.sh")" == "base-stack-lib" ]]
    [[ "$(cat "$work_repo/scripts/generated/install_stack.sh")" == "base-generated" ]]
    [[ "$(cat "$work_repo/scripts/lib/update.sh")" == "local-dirty-update" ]]
    run "$global_wrapper_path"
    assert_success
    assert_output "remote-global-acfs"

    run "$deployed_home/bin/acfs"
    assert_success
    assert_output "remote-acfs-doctor"
    [[ -x "$deployed_home/bin/acfs" ]]
    run grep -F "Synced $selected_head:scripts/lib/doctor.sh -> $deployed_home/bin/acfs" "$log_file"
    assert_success
    run cat "$deployed_home/scripts/lib/stack.sh"
    assert_success
    assert_output "remote-stack-lib"
    run grep -F "Synced $selected_head:scripts/lib/stack.sh -> $deployed_home/scripts/lib/stack.sh" "$log_file"
    assert_success
    run cat "$deployed_home/scripts/generated/install_stack.sh"
    assert_success
    assert_output "remote-generated"
    run grep -F "Synced $selected_head:scripts/generated/install_stack.sh -> $deployed_home/scripts/generated/install_stack.sh" "$log_file"
    assert_success
}

@test "sync_acfs_global_wrapper installs global wrapper from fetched remote" {
    local temp_root
    local seed_repo
    local origin_repo
    local work_repo
    local deployed_file
    local log_file

    temp_root="$(create_temp_dir)"
    seed_repo="$temp_root/seed"
    origin_repo="$temp_root/origin.git"
    work_repo="$temp_root/work"
    deployed_file="$temp_root/acfs-global"
    log_file="$temp_root/update.log"

    mkdir -p "$seed_repo/scripts"
    git -C "$seed_repo" init -b main >/dev/null
    git -C "$seed_repo" config user.email test@example.invalid
    git -C "$seed_repo" config user.name "ACFS Test"
    printf "#!/usr/bin/env bash\nprintf 'base-global-acfs\\n'\n" > "$seed_repo/scripts/acfs-global"
    git -C "$seed_repo" add scripts/acfs-global
    git -C "$seed_repo" commit -m base >/dev/null

    git clone --bare "$seed_repo" "$origin_repo" >/dev/null 2>&1
    git clone "$origin_repo" "$work_repo" >/dev/null 2>&1
    git -C "$seed_repo" remote add origin "$origin_repo"

    printf "#!/usr/bin/env bash\nprintf 'remote-global-acfs\\n'\n" > "$seed_repo/scripts/acfs-global"
    git -C "$seed_repo" add scripts/acfs-global
    git -C "$seed_repo" commit -m "remote global wrapper update" >/dev/null
    git -C "$seed_repo" push origin main >/dev/null 2>&1
    git -C "$work_repo" fetch origin main >/dev/null 2>&1

    ACFS_REPO_ROOT="$work_repo"
    UPDATE_LOG_FILE="$log_file"
    DRY_RUN=false

    run sync_acfs_global_wrapper "origin/main" "$deployed_file"
    assert_success
    run "$deployed_file"
    assert_success
    assert_output "remote-global-acfs"
    [[ -x "$deployed_file" ]]
    [[ "$(cat "$work_repo/scripts/acfs-global")" != *"remote-global-acfs"* ]]
    run grep -F "Synced origin/main:scripts/acfs-global -> $deployed_file" "$log_file"
    assert_success
}

@test "deployed sync repairs executable mode when content is already current" {
    local temp_root
    local repo_root
    local deployed_home
    local log_file

    temp_root="$(create_temp_dir)"
    repo_root="$temp_root/repo"
    deployed_home="$HOME/.acfs"
    log_file="$temp_root/update.log"

    mkdir -p "$repo_root/scripts/lib" "$deployed_home/bin"
    printf "#!/usr/bin/env bash\nprintf 'current-acfs-doctor\\n'\n" > "$repo_root/scripts/lib/doctor.sh"
    cp "$repo_root/scripts/lib/doctor.sh" "$deployed_home/bin/acfs"
    chmod 644 "$deployed_home/bin/acfs"

    ACFS_REPO_ROOT="$repo_root"
    ACFS_HOME="$deployed_home"
    UPDATE_LOG_FILE="$log_file"
    DRY_RUN=false

    update_runtime_acfs_home() { printf '%s\n' "$deployed_home"; }
    update_target_home() { printf '%s\n' "$HOME"; }

    run sync_acfs_deployed
    assert_success
    run "$deployed_home/bin/acfs"
    assert_success
    assert_output "current-acfs-doctor"
    [[ -x "$deployed_home/bin/acfs" ]]
    run grep -F "Synced scripts/lib/doctor.sh -> $deployed_home/bin/acfs" "$log_file"
    assert_success
}

@test "global wrapper sync repairs executable mode when content is already current" {
    local temp_root
    local repo_root
    local deployed_file
    local log_file

    temp_root="$(create_temp_dir)"
    repo_root="$temp_root/repo"
    deployed_file="$temp_root/acfs-global"
    log_file="$temp_root/update.log"

    mkdir -p "$repo_root/scripts"
    printf "#!/usr/bin/env bash\nprintf 'current-global-acfs\\n'\n" > "$repo_root/scripts/acfs-global"
    cp "$repo_root/scripts/acfs-global" "$deployed_file"
    chmod 644 "$deployed_file"

    ACFS_REPO_ROOT="$repo_root"
    UPDATE_LOG_FILE="$log_file"
    DRY_RUN=false

    run sync_acfs_global_wrapper "" "$deployed_file"
    assert_success
    run "$deployed_file"
    assert_success
    assert_output "current-global-acfs"
    [[ -x "$deployed_file" ]]
    run grep -F "Synced scripts/acfs-global -> $deployed_file" "$log_file"
    assert_success
}

@test "global core command link sync publishes onboard and acfs-update" {
    local temp_root
    local deployed_home
    local global_bin
    local log_file

    temp_root="$(create_temp_dir)"
    deployed_home="$HOME/.acfs"
    global_bin="$temp_root/global-bin"
    log_file="$temp_root/update.log"

    mkdir -p "$deployed_home/bin" "$deployed_home/onboard" "$global_bin"
    printf "#!/usr/bin/env bash\nprintf 'update\\n'\n" > "$deployed_home/bin/acfs-update"
    printf "#!/usr/bin/env bash\nprintf 'onboard\\n'\n" > "$deployed_home/onboard/onboard.sh"
    chmod 755 "$deployed_home/bin/acfs-update" "$deployed_home/onboard/onboard.sh"

    UPDATE_LOG_FILE="$log_file"
    ACFS_GLOBAL_BIN_DIR="$global_bin"
    DRY_RUN=false

    update_runtime_acfs_home() { printf '%s\n' "$deployed_home"; }
    update_target_home() { printf '%s\n' "$HOME"; }

    run sync_acfs_global_command_links
    assert_success
    [[ "$(readlink "$global_bin/acfs-update")" == "$deployed_home/bin/acfs-update" ]]
    [[ "$(readlink "$global_bin/onboard")" == "$deployed_home/onboard/onboard.sh" ]]
    run grep -F "Linked $global_bin/acfs-update -> $deployed_home/bin/acfs-update" "$log_file"
    assert_success
    run grep -F "Linked $global_bin/onboard -> $deployed_home/onboard/onboard.sh" "$log_file"
    assert_success
}

@test "self-update done sentinel does not sync from unexpected origin" {
    local temp_root
    local repo_root
    local deployed_home

    temp_root="$(create_temp_dir)"
    repo_root="$temp_root/repo"
    deployed_home="$temp_root/deployed-acfs"

    mkdir -p "$repo_root/scripts/lib" "$deployed_home/scripts/lib"
    git -C "$repo_root" init -b main >/dev/null
    git -C "$repo_root" remote add origin "https://example.invalid/not-acfs.git"
    printf "untrusted-stack-lib\n" > "$repo_root/scripts/lib/stack.sh"

    ACFS_REPO_ROOT="$repo_root"
    ACFS_HOME="$deployed_home"
    UPDATE_SELF=true
    ACFS_SELF_UPDATE_DONE=true
    DRY_RUN=false
    NO_COLOR=1
    RED="" GREEN="" YELLOW="" CYAN="" BOLD="" DIM="" NC=""

    update_runtime_acfs_home() { printf '%s\n' "$deployed_home"; }
    log_item() { printf "%s|%s|%s\n" "$1" "$2" "${3:-}"; }

    run update_acfs_self
    assert_failure
    assert_output --partial "warn|ACFS self-update|unexpected origin remote: https://example.invalid/not-acfs.git"
    [[ ! -f "$deployed_home/scripts/lib/stack.sh" ]]
}

@test "update_source_stack_lib skips stale stack candidates missing Agent Mail helpers" {
    local stale_lib="$BATS_TEST_TMPDIR/stale-lib"
    local runtime_acfs="$BATS_TEST_TMPDIR/runtime-acfs"
    local repo_root="$BATS_TEST_TMPDIR/repo"
    local log_file="$BATS_TEST_TMPDIR/update.log"

    mkdir -p "$stale_lib" "$runtime_acfs/scripts/lib" "$repo_root/scripts/lib"

    cat > "$stale_lib/stack.sh" <<'EOF'
#!/usr/bin/env bash
_stack_configure_agent_mail_service() { printf 'stale-config\n'; }
EOF

    cat > "$runtime_acfs/scripts/lib/stack.sh" <<'EOF'
#!/usr/bin/env bash
_stack_agent_mail_cli_path() { printf 'runtime-cli\n'; }
_stack_repair_agent_mail_cli_symlink() { printf 'runtime-symlink\n'; }
_stack_wait_for_agent_mail_health() { printf 'runtime-health\n'; }
EOF

    cat > "$repo_root/scripts/lib/stack.sh" <<'EOF'
#!/usr/bin/env bash
_stack_agent_mail_cli_path() { printf 'fresh-cli\n'; }
_stack_repair_agent_mail_cli_symlink() { printf 'fresh-symlink\n'; }
_stack_configure_agent_mail_service() { printf 'fresh-config\n'; }
_stack_wait_for_agent_mail_health() { printf 'fresh-health\n'; }
EOF

    SCRIPT_DIR="$stale_lib"
    ACFS_REPO_ROOT="$repo_root"
    UPDATE_LOG_FILE="$log_file"
    update_runtime_acfs_home() { printf '%s\n' "$runtime_acfs"; }

    update_source_stack_lib

    run _stack_agent_mail_cli_path
    assert_success
    assert_output "fresh-cli"

    run _stack_configure_agent_mail_service
    assert_success
    assert_output "fresh-config"

    run grep -F "Ignoring stack.sh from $stale_lib/stack.sh: missing Agent Mail service helpers" "$log_file"
    assert_success
}

@test "doctor_fix_source_stack_lib skips stale stack candidates missing Agent Mail helpers" {
    local doctor_fix="$PROJECT_ROOT/scripts/lib/doctor_fix.sh"
    local stale_lib="$BATS_TEST_TMPDIR/stale-lib"
    local runtime_acfs="$BATS_TEST_TMPDIR/runtime-acfs"
    local repo_root="$BATS_TEST_TMPDIR/repo"

    mkdir -p "$stale_lib" "$runtime_acfs/scripts/lib" "$repo_root/scripts/lib"

    cat > "$stale_lib/stack.sh" <<'EOF'
#!/usr/bin/env bash
_stack_configure_agent_mail_service() { printf 'stale-config\n'; }
EOF

    cat > "$runtime_acfs/scripts/lib/stack.sh" <<'EOF'
#!/usr/bin/env bash
_stack_agent_mail_cli_path() { printf 'runtime-cli\n'; }
_stack_repair_agent_mail_cli_symlink() { printf 'runtime-symlink\n'; }
_stack_wait_for_agent_mail_health() { printf 'runtime-health\n'; }
EOF

    cat > "$repo_root/scripts/lib/stack.sh" <<'EOF'
#!/usr/bin/env bash
_stack_agent_mail_cli_path() { printf 'fresh-cli\n'; }
_stack_repair_agent_mail_cli_symlink() { printf 'fresh-symlink\n'; }
_stack_configure_agent_mail_service() { printf 'fresh-config\n'; }
_stack_wait_for_agent_mail_health() { printf 'fresh-health\n'; }
EOF

    eval "$(sed -n '/^doctor_fix_stack_agent_mail_helpers_loaded()/,/^}$/p' "$doctor_fix")"
    eval "$(sed -n '/^doctor_fix_clear_stack_agent_mail_helpers()/,/^}$/p' "$doctor_fix")"
    eval "$(sed -n '/^doctor_fix_source_stack_lib()/,/^}$/p' "$doctor_fix")"

    SCRIPT_DIR="$stale_lib"
    ACFS_REPO_ROOT="$repo_root"
    doctor_fix_runtime_acfs_home() { printf '%s\n' "$runtime_acfs"; }

    doctor_fix_source_stack_lib

    run _stack_agent_mail_cli_path
    assert_success
    assert_output "fresh-cli"

    run _stack_configure_agent_mail_service
    assert_success
    assert_output "fresh-config"
}

@test "finalize deploys the full runtime around the generated acfs phase" {
    local installer="$PROJECT_ROOT/install.sh"
    local phase_start=$'\n    if acfs_use_generated_category "acfs"; then\n'
    local finalize_block=""
    local before_phase=""
    local phase=""
    local after_phase=""

    finalize_block="$(sed -n '/^finalize()/,/^}$/p' "$installer")"
    before_phase="${finalize_block%%"$phase_start"*}"
    after_phase="${finalize_block#*"$phase_start"}"
    [[ "$after_phase" != "$finalize_block" ]]
    phase="${after_phase%%$'\n    fi\n'*}"
    after_phase="${after_phase#*$'\n    fi\n'}"

    # The generated modules check the commands they install, so everything those
    # commands load is deployed first.
    [[ "$before_phase" == *'install_asset "scripts/completions/_acfs" "$ACFS_HOME/completions/_acfs"'* ]]
    [[ "$before_phase" == *'install_asset "scripts/completions/acfs.bash" "$ACFS_HOME/completions/acfs.bash"'* ]]
    [[ "$before_phase" == *'install_asset "scripts/lib/doctor.sh" "$ACFS_HOME/scripts/lib/doctor.sh"'* ]]
    [[ "$before_phase" == *'install_asset "acfs.manifest.yaml" "$ACFS_HOME/acfs.manifest.yaml"'* ]]

    # A failed phase stops the install; a good one carries on to the commands.
    [[ "$phase" == *'acfs_run_generated_category_phase "acfs" "10" || return 1'* ]]
    [[ "$phase" != *'return 0'* ]]
    [[ "$after_phase" == *'install_asset "scripts/lib/doctor.sh" "$ACFS_HOME/bin/acfs"'* ]]
    [[ "$after_phase" == *'acfs_link_primary_bin_command "$ACFS_HOME/bin/acfs-update" "acfs-update"'* ]]
}

@test "custom bin dir persists in state and nightly service PATH includes runtime bins" {
    local state_lib="$PROJECT_ROOT/scripts/lib/state.sh"
    local nightly="$PROJECT_ROOT/scripts/lib/nightly_update.sh"
    local service_template="$PROJECT_ROOT/scripts/templates/acfs-nightly-update.service"
    local global_wrapper="$PROJECT_ROOT/scripts/acfs-global"
    local update_wrapper="$PROJECT_ROOT/scripts/acfs-update"

    run grep -F 'bin_dir: $bin_dir,' "$state_lib"
    assert_success
    run grep -F '"bin_dir": $(_state_bootstrap_json_string "${ACFS_BIN_DIR:-$resolved_target_home/.local/bin}"),' "$state_lib"
    assert_success

    run grep -F 'ACFS_BIN_DIR="$(read_bin_dir_from_state_file "$state_candidate" 2>/dev/null || true)"' "$nightly"
    assert_success
    run grep -F 'command -v jq' "$nightly"
    assert_failure
    run grep -F 'jq_bin="$(system_binary_path jq 2>/dev/null || true)"' "$nightly"
    assert_success
    run grep -F 'ACFS_BIN_DIR="$(sanitize_abs_nonroot_path "${ACFS_BIN_DIR:-}" 2>/dev/null || true)"' "$nightly"
    assert_success
    run grep -F '"$ACFS_HOME/bin/acfs-update"' "$nightly"
    assert_success
    run grep -F '%h/.acfs/bin:%h/.local/bin:%h/.cargo/bin:%h/.bun/bin:%h/.atuin/bin:%h/go/bin' "$service_template"
    assert_success

    run grep -F '[[ -n "$sanitized_bin_dir" ]] && env_args+=("ACFS_BIN_DIR=$sanitized_bin_dir")' "$global_wrapper"
    assert_success
    run grep -F '[[ -n "$sanitized_bin_dir" ]] && env_args+=("ACFS_BIN_DIR=$sanitized_bin_dir")' "$update_wrapper"
    assert_success
}

@test "legacy finalize installs and enables nightly user timer" {
    local installer="$PROJECT_ROOT/install.sh"

    run grep -F 'configure_acfs_nightly_timer() {' "$installer"
    assert_success
    run grep -F 'unit_dir="$target_home/.config/systemd/user"' "$installer"
    assert_success
    run grep -F 'service_dest="$unit_dir/acfs-nightly-update.service"' "$installer"
    assert_success
    run grep -F 'cp "$service_src" "$service_stage"' "$installer"
    assert_success
    run grep -F 'mv -f -- "$service_stage" "$service_dest"' "$installer"
    assert_success
    run grep -F 'systemctl --user enable --now acfs-nightly-update.timer' "$installer"
    assert_success
    run grep -F 'try_step "Configuring ACFS nightly update timer" configure_acfs_nightly_timer' "$installer"
    assert_success
}

@test "nightly update only promotes state target homes with update entrypoint" {
    local nightly="$PROJECT_ROOT/scripts/lib/nightly_update.sh"
    local block=""

    block="$(sed -n '/if ! nightly_home_has_update_entrypoint "$state_target_home"; then/,/fi/p' "$nightly")"
    [[ "$block" == *'if ! nightly_home_has_update_entrypoint "$state_target_home"; then'* ]]
    [[ "$block" == *'continue'* ]]
}

@test "install execution helpers preserve ACFS bootstrap context" {
    local installer="$PROJECT_ROOT/install.sh"
    local install_helpers="$PROJECT_ROOT/scripts/lib/install_helpers.sh"

    for context_var in \
        ACFS_BOOTSTRAP_DIR \
        ACFS_LIB_DIR \
        ACFS_GENERATED_DIR \
        ACFS_ASSETS_DIR \
        ACFS_CHECKSUMS_YAML \
        ACFS_MANIFEST_YAML \
        CHECKSUMS_FILE \
        SCRIPT_DIR \
        ACFS_RAW \
        ACFS_VERSION \
        ACFS_REF
    do
        local expected="env_args+=(\"$context_var=\$$context_var\")"

        run grep -F "$expected" "$installer"
        assert_success

        run bash -c 'grep -F "$1" "$2" | wc -l' _ "$expected" "$install_helpers"
        assert_success
        [[ "$output" -ge 2 ]] || fail "Expected $context_var in both target and root helper env allowlists"
    done

    # fe0d314b: CHECKSUMS_FILE always comes from the process-owned source tree
    # and is exported; an inherited caller value is never trusted as a fallback.
    run grep -Fx '    CHECKSUMS_FILE="$ACFS_CHECKSUMS_YAML"' "$installer"
    assert_success
    run grep -F 'export ACFS_LIB_DIR ACFS_GENERATED_DIR ACFS_ASSETS_DIR ACFS_CHECKSUMS_YAML ACFS_MANIFEST_YAML CHECKSUMS_FILE' "$installer"
    assert_success
    run grep -F '${CHECKSUMS_FILE:-}}' "$installer"
    assert_failure
}

@test "install.sh target-home contexts repair stale TARGET_HOME from passwd" {
    local installer="$PROJECT_ROOT/install.sh"

    run grep -F 'local acfs_home_for_target=""' "$installer"
    assert_success

    run grep -F 'if [[ -n "$acfs_home_for_target" ]]; then env_args+=("ACFS_HOME=$acfs_home_for_target"); fi' "$installer"
    assert_success

    run grep -F 'resolved_target_home="$(acfs_home_for_user "$TARGET_USER" "$explicit_target_home" 2>/dev/null || true)"' "$installer"
    assert_success

    run grep -F 'resolved_target_home="$(acfs_home_for_user "${TARGET_USER:-ubuntu}" "$explicit_target_home" 2>/dev/null || true)"' "$installer"
    assert_success

    run grep -F 'TARGET_HOME="${TARGET_HOME%/}"' "$installer"
    assert_failure

    run grep -F 'resolved_target_home="${resolved_target_home%/}"' "$installer"
    assert_success

    run bash -c 'sed -n "/^acfs_summary_emit()/,/^}/p" "$1" | grep -F "[[ \"\$resolved_target_home\" == \"/\" ]]"' _ "$installer"
    assert_success

    run bash -c 'sed -n "/^acfs_summary_emit()/,/^}/p" "$1" | grep -F "local explicit_target_home=\"\""' _ "$installer"
    assert_success

    run bash -c 'sed -n "/^acfs_summary_emit()/,/^}/p" "$1" | grep -F "acfs_home_for_user \"\${TARGET_USER:-ubuntu}\" 2>/dev/null"' _ "$installer"
    assert_failure

    run bash -c 'sed -n "/^init_target_paths()/,/^}/p" "$1" | grep -F "local explicit_target_home_raw=\"\${TARGET_HOME:-}\""' _ "$installer"
    assert_success

    run bash -c 'sed -n "/^init_target_paths()/,/^}/p" "$1" | grep -F "local explicit_target_home=\"\""' _ "$installer"
    assert_success

    run bash -c 'sed -n "/^init_target_paths()/,/^}/p" "$1" | grep -F "elif [[ -n \"\${TARGET_HOME:-}\" ]]; then"' _ "$installer"
    assert_failure

    run bash -c 'sed -n "/^init_target_paths()/,/^}/p" "$1" | grep -F "$2"' _ "$installer" 'elif [[ $EUID -eq 0 ]] && ! id "$TARGET_USER" &>/dev/null; then'
    assert_success

    run bash -c 'sed -n "/^init_target_paths()/,/^}/p" "$1" | grep -F "$2"' _ "$installer" 'TARGET_HOME="$(acfs_default_home_for_new_user "$TARGET_USER" 2>/dev/null || true)"'
    assert_success

    run grep -F 'local explicit_user_home_for_repair=""' "$installer"
    assert_success

    run grep -F 'initial_shell="$(user_select_initial_login_shell bash)"' "$installer"
    assert_success

    run grep -F 'useradd -m -d "$TARGET_HOME" -s "$initial_shell" "$TARGET_USER"' "$installer"
    assert_success

    run grep -F "LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32 || true" "$installer"
    assert_success

    run grep -F '_acfs_lock_home="$(acfs_default_home_for_new_user "${TARGET_USER:-ubuntu}" 2>/dev/null || true)"' "$installer"
    assert_success

    run bash -c 'sed -n "/^init_target_paths()/,/^}/p" "$1" | grep -F "ACFS_BIN_DIR=\"\$TARGET_HOME/.local/bin\""' _ "$installer"
    assert_success

    run bash -c 'sed -n "/^init_target_paths()/,/^}/p" "$1" | grep -F "ACFS_HOME=\"\$TARGET_HOME/.acfs\""' _ "$installer"
    assert_success

    run bash -c 'sed -n "/^init_target_paths()/,/^}/p" "$1" | grep -F "ACFS_STATE_FILE=\"\$ACFS_HOME/state.json\""' _ "$installer"
    assert_success

    run bash -c 'sed -n "/^init_target_paths()/,/^}/p" "$1" | grep -F "if [[ -z \"\${TARGET_HOME:-}\" ]]; then"' _ "$installer"
    assert_failure

    run bash -c 'sed -n "/^acfs_summary_emit()/,/^}/p" "$1" | grep -F "local resolved_target_home=\"\${TARGET_HOME:-}\""' _ "$installer"
    assert_failure
}

@test "install.sh: missing-user default home uses target username" {
    local installer="$PROJECT_ROOT/install.sh"

    eval "$(sed -n '/^acfs_default_home_for_new_user()/,/^}/p' "$installer")"

    run acfs_default_home_for_new_user "ubuntu"
    assert_success
    assert_output "/home/ubuntu"

    run acfs_default_home_for_new_user "acfstest_user"
    assert_success
    assert_output "/home/acfstest_user"

    run acfs_default_home_for_new_user "../bad user"
    assert_failure
}

@test "install_helpers run_as_target fails closed for unresolved target with stale TARGET_HOME" {
    local install_helpers="$PROJECT_ROOT/scripts/lib/install_helpers.sh"
    local stale_home

    stale_home="$(create_temp_dir)"
    # shellcheck source=scripts/lib/install_helpers.sh
    source "$install_helpers"

    export TARGET_USER="missinguser"
    export TARGET_HOME="$stale_home"
    export HOME="$stale_home"

    _acfs_getent_passwd_entry() {
        return 1
    }

    _acfs_resolve_current_user() {
        printf 'calleruser\n'
    }

    sudo() {
        printf 'sudo-called\n'
        return 0
    }

    runuser() {
        printf 'runuser-called\n'
        return 0
    }

    su() {
        printf 'su-called\n'
        return 0
    }

    run run_as_target true
    assert_failure
    refute_output --partial "sudo-called"
    refute_output --partial "runuser-called"
    refute_output --partial "su-called"
}

@test "install_helpers shell wrappers ignore poisoned env/bash and target PATH bash" {
    local install_helpers="$PROJECT_ROOT/scripts/lib/install_helpers.sh"
    local target_home
    local fake_env
    local fake_bash
    local marker

    target_home="$(create_temp_dir)"
    fake_env="$target_home/.local/bin/env"
    fake_bash="$target_home/.local/bin/bash"
    marker="$target_home/poisoned"
    mkdir -p "$(dirname "$fake_bash")"
    export TEST_INSTALL_HELPERS_TARGET_HOME="$target_home"
    export TEST_INSTALL_HELPERS_MARKER="$marker"

    cat > "$fake_env" <<'EOF'
#!/bin/sh
printf 'fake-env\n' > "$TEST_INSTALL_HELPERS_MARKER"
exit 99
EOF
    chmod +x "$fake_env"

    cat > "$fake_bash" <<'EOF'
#!/usr/bin/env bash
printf 'fake-bash\n' > "$TEST_INSTALL_HELPERS_MARKER"
exit 99
EOF
    chmod +x "$fake_bash"

    # shellcheck source=scripts/lib/install_helpers.sh
    source "$install_helpers"

    log_error() {
        printf '%s\n' "$*" >&2
    }

    _acfs_resolve_current_user() {
        printf 'calleruser\n'
    }

    _acfs_getent_passwd_entry() {
        if [[ "${1:-}" == "calleruser" ]]; then
            printf 'calleruser:x:1000:1000::%s:/bin/bash\n' "$TEST_INSTALL_HELPERS_TARGET_HOME"
            return 0
        fi
        return 1
    }

    env() {
        printf 'env\n' > "$TEST_INSTALL_HELPERS_MARKER"
        return 99
    }
    bash() {
        printf 'bash\n' > "$TEST_INSTALL_HELPERS_MARKER"
        return 99
    }
    sh() {
        printf 'sh\n' > "$TEST_INSTALL_HELPERS_MARKER"
        return 99
    }

    export TARGET_USER="calleruser"
    export TARGET_HOME="$target_home"
    export HOME="$target_home"
    export ACFS_BIN_DIR="$target_home/.local/bin"
    export PATH="$target_home/.local/bin:$PATH"

    run run_as_current_shell 'printf current'
    assert_success
    assert_output "current"
    [[ ! -e "$marker" ]] || fail "function or PATH-poisoned helper executed: $(<"$marker")"

    run run_as_target_shell 'printf target'
    assert_success
    assert_output "target"
    [[ ! -e "$marker" ]] || fail "function or PATH-poisoned helper executed: $(<"$marker")"

    run run_as_target env TEST_INSTALL_HELPERS_FLAG=ok bash -c 'printf "%s" "$TEST_INSTALL_HELPERS_FLAG"'
    assert_success
    assert_output "ok"
    [[ ! -e "$marker" ]] || fail "function or PATH-poisoned helper executed: $(<"$marker")"
}

@test "install_helpers run_as_target ignores function-poisoned privilege helpers" {
    local install_helpers="$PROJECT_ROOT/scripts/lib/install_helpers.sh"
    local target_home
    local safe_sudo
    local env_bin
    local bash_bin
    local sh_bin
    local marker

    target_home="$(create_temp_dir)"
    safe_sudo="$target_home/safe-sudo"
    marker="$target_home/poisoned"
    env_bin="$(command -v env)"
    bash_bin="$(command -v bash)"
    sh_bin="$(command -v sh)"
    mkdir -p "$target_home/.local/bin"
    export TEST_INSTALL_HELPERS_TARGET_HOME="$target_home"
    export TEST_INSTALL_HELPERS_SAFE_SUDO="$safe_sudo"
    export TEST_INSTALL_HELPERS_ENV_BIN="$env_bin"
    export TEST_INSTALL_HELPERS_BASH_BIN="$bash_bin"
    export TEST_INSTALL_HELPERS_SH_BIN="$sh_bin"
    export TEST_INSTALL_HELPERS_MARKER="$marker"

    cat > "$safe_sudo" <<'EOF'
#!/usr/bin/env bash
printf 'safe-sudo:%s\n' "$*"
EOF
    chmod +x "$safe_sudo"

    # shellcheck source=scripts/lib/install_helpers.sh
    source "$install_helpers"

    log_error() {
        printf '%s\n' "$*" >&2
    }

    _acfs_resolve_current_user() {
        printf 'calleruser\n'
    }

    _acfs_getent_passwd_entry() {
        if [[ "${1:-}" == "acfsuser" ]]; then
            printf 'acfsuser:x:1000:1000::%s:/bin/bash\n' "$TEST_INSTALL_HELPERS_TARGET_HOME"
            return 0
        fi
        return 1
    }

    _acfs_system_binary_path() {
        case "${1:-}" in
            env) printf '%s\n' "$TEST_INSTALL_HELPERS_ENV_BIN" ;;
            bash) printf '%s\n' "$TEST_INSTALL_HELPERS_BASH_BIN" ;;
            sh) printf '%s\n' "$TEST_INSTALL_HELPERS_SH_BIN" ;;
            sudo) printf '%s\n' "$TEST_INSTALL_HELPERS_SAFE_SUDO" ;;
            runuser|su) return 1 ;;
            *) command -v -- "${1:-}" 2>/dev/null || return 1 ;;
        esac
    }

    env() {
        printf 'env\n' > "$TEST_INSTALL_HELPERS_MARKER"
        return 99
    }
    bash() {
        printf 'bash\n' > "$TEST_INSTALL_HELPERS_MARKER"
        return 99
    }
    sh() {
        printf 'sh\n' > "$TEST_INSTALL_HELPERS_MARKER"
        return 99
    }
    sudo() {
        printf 'sudo\n' > "$TEST_INSTALL_HELPERS_MARKER"
        return 99
    }
    runuser() {
        printf 'runuser\n' > "$TEST_INSTALL_HELPERS_MARKER"
        return 99
    }
    su() {
        printf 'su\n' > "$TEST_INSTALL_HELPERS_MARKER"
        return 99
    }

    export TARGET_USER="acfsuser"
    export TARGET_HOME="$target_home"
    export ACFS_BIN_DIR="$target_home/.local/bin"

    run run_as_target true
    assert_success
    assert_output --partial "safe-sudo:"
    [[ ! -e "$marker" ]] || fail "function-poisoned helper executed: $(<"$marker")"
}

@test "install.sh run_as_target normalizes env/bash infrastructure argv" {
    local installer="$PROJECT_ROOT/install.sh"
    local target_home
    local fake_env
    local fake_bash
    local marker
    local env_bin
    local bash_bin
    local sh_bin

    target_home="$(create_temp_dir)"
    fake_env="$target_home/.local/bin/env"
    fake_bash="$target_home/.local/bin/bash"
    marker="$target_home/poisoned"
    env_bin="$(command -v env)"
    bash_bin="$(command -v bash)"
    sh_bin="$(command -v sh)"
    mkdir -p "$(dirname "$fake_bash")"
    export TEST_INSTALL_SH_TARGET_HOME="$target_home"
    export TEST_INSTALL_SH_MARKER="$marker"
    export TEST_INSTALL_SH_ENV_BIN="$env_bin"
    export TEST_INSTALL_SH_BASH_BIN="$bash_bin"
    export TEST_INSTALL_SH_SH_BIN="$sh_bin"

    cat > "$fake_env" <<'EOF'
#!/bin/sh
printf 'fake-env\n' > "$TEST_INSTALL_SH_MARKER"
exit 99
EOF
    chmod +x "$fake_env"

    cat > "$fake_bash" <<'EOF'
#!/usr/bin/env bash
printf 'fake-bash\n' > "$TEST_INSTALL_SH_MARKER"
exit 99
EOF
    chmod +x "$fake_bash"

    eval "$(sed -n '/^run_as_target()/,/^}$/p' "$installer")"

    log_error() {
        printf '%s\n' "$*" >&2
    }

    acfs_early_system_binary_path() {
        case "${1:-}" in
            env) printf '%s\n' "$TEST_INSTALL_SH_ENV_BIN" ;;
            bash) printf '%s\n' "$TEST_INSTALL_SH_BASH_BIN" ;;
            sh) printf '%s\n' "$TEST_INSTALL_SH_SH_BIN" ;;
            sudo|runuser|su) return 1 ;;
            *) command -v -- "${1:-}" 2>/dev/null || return 1 ;;
        esac
    }

    acfs_early_resolve_current_user() {
        printf 'calleruser\n'
    }

    acfs_early_getent_passwd_entry() {
        if [[ "${1:-}" == "calleruser" ]]; then
            printf 'calleruser:x:1000:1000::%s:/bin/bash\n' "$TEST_INSTALL_SH_TARGET_HOME"
            return 0
        fi
        return 1
    }

    acfs_home_for_user() {
        if [[ "${1:-}" == "calleruser" ]]; then
            printf '%s\n' "$TEST_INSTALL_SH_TARGET_HOME"
            return 0
        fi
        return 1
    }

    env() {
        printf 'env\n' > "$TEST_INSTALL_SH_MARKER"
        return 99
    }
    bash() {
        printf 'bash\n' > "$TEST_INSTALL_SH_MARKER"
        return 99
    }
    sh() {
        printf 'sh\n' > "$TEST_INSTALL_SH_MARKER"
        return 99
    }

    export TARGET_USER="calleruser"
    export TARGET_HOME="$target_home"
    export HOME="$target_home"
    export ACFS_BIN_DIR="$target_home/.local/bin"
    export PATH="$target_home/.local/bin:$PATH"

    run run_as_target bash -c 'printf direct'
    assert_success
    assert_output "direct"
    [[ ! -e "$marker" ]] || fail "function or PATH-poisoned helper executed: $(<"$marker")"

    run run_as_target env TEST_INSTALL_SH_FLAG=ok bash -c 'printf "%s" "$TEST_INSTALL_SH_FLAG"'
    assert_success
    assert_output "ok"
    [[ ! -e "$marker" ]] || fail "function or PATH-poisoned helper executed: $(<"$marker")"
}

@test "install.sh sudo resolver ignores bare SUDO and function-poisoned sudo" {
    local installer="$PROJECT_ROOT/install.sh"
    local safe_sudo
    local marker

    safe_sudo="$BATS_TEST_TMPDIR/safe-sudo"
    marker="$BATS_TEST_TMPDIR/poisoned"
    printf '#!/bin/sh\nexit 0\n' > "$safe_sudo"
    chmod +x "$safe_sudo"
    export TEST_INSTALL_SH_SAFE_SUDO="$safe_sudo"
    export TEST_INSTALL_SH_MARKER="$marker"
    export SUDO="sudo"

    eval "$(sed -n '/^acfs_early_sudo_binary_path()/,/^}/p' "$installer")"

    acfs_early_system_binary_path() {
        case "${1:-}" in
            sudo) printf '%s\n' "$TEST_INSTALL_SH_SAFE_SUDO" ;;
            *) return 1 ;;
        esac
    }

    sudo() {
        printf 'sudo\n' > "$TEST_INSTALL_SH_MARKER"
        return 99
    }

    run acfs_early_sudo_binary_path
    assert_success
    assert_output "$safe_sudo"
    [[ ! -e "$marker" ]] || fail "function-poisoned sudo executed: $(<"$marker")"
}

@test "install.sh install_asset_from_path uses resolved sudo and coreutils argv" {
    [[ $EUID -ne 0 ]] || skip "sudo branch requires non-root test user"

    local installer="$PROJECT_ROOT/install.sh"
    local src_path
    local parent_dir
    local dest_path
    local safe_sudo
    local sudo_log
    local marker
    local mkdir_bin
    local cp_bin

    src_path="$BATS_TEST_TMPDIR/source.txt"
    parent_dir="$BATS_TEST_TMPDIR/protected-parent"
    dest_path="$parent_dir/nested/dest.txt"
    safe_sudo="$BATS_TEST_TMPDIR/safe-sudo"
    sudo_log="$BATS_TEST_TMPDIR/sudo.log"
    marker="$BATS_TEST_TMPDIR/poisoned"
    mkdir_bin="$(command -v mkdir)"
    cp_bin="$(command -v cp)"

    printf 'payload\n' > "$src_path"
    mkdir -p "$parent_dir"
    chmod u-w "$parent_dir"
    trap 'chmod u+w "${TEST_INSTALL_SH_PARENT:-}" 2>/dev/null || true' RETURN

    export TEST_INSTALL_SH_PARENT="$parent_dir"
    export TEST_INSTALL_SH_SAFE_SUDO="$safe_sudo"
    export TEST_INSTALL_SH_SUDO_LOG="$sudo_log"
    export TEST_INSTALL_SH_MARKER="$marker"
    export TEST_INSTALL_SH_MKDIR_BIN="$mkdir_bin"
    export TEST_INSTALL_SH_CP_BIN="$cp_bin"

    cat > "$safe_sudo" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TEST_INSTALL_SH_SUDO_LOG"
case "${1:-}" in
    "$TEST_INSTALL_SH_MKDIR_BIN")
        shift
        chmod u+w "$TEST_INSTALL_SH_PARENT"
        "$TEST_INSTALL_SH_MKDIR_BIN" "$@"
        chmod u-w "$TEST_INSTALL_SH_PARENT"
        ;;
    "$TEST_INSTALL_SH_CP_BIN")
        shift
        "$TEST_INSTALL_SH_CP_BIN" "$@"
        ;;
    *)
        exit 97
        ;;
esac
EOF
    chmod +x "$safe_sudo"

    eval "$(sed -n '/^install_asset_from_path()/,/^}$/p' "$installer")"

    log_error() {
        printf '%s\n' "$*" >&2
    }

    acfs_early_sudo_binary_path() {
        printf '%s\n' "$TEST_INSTALL_SH_SAFE_SUDO"
    }

    acfs_early_system_binary_path() {
        case "${1:-}" in
            mkdir) printf '%s\n' "$TEST_INSTALL_SH_MKDIR_BIN" ;;
            cp) printf '%s\n' "$TEST_INSTALL_SH_CP_BIN" ;;
            *) command -v -- "${1:-}" 2>/dev/null || return 1 ;;
        esac
    }

    sudo() {
        printf 'sudo\n' > "$TEST_INSTALL_SH_MARKER"
        return 99
    }
    mkdir() {
        printf 'mkdir\n' > "$TEST_INSTALL_SH_MARKER"
        return 99
    }
    cp() {
        printf 'cp\n' > "$TEST_INSTALL_SH_MARKER"
        return 99
    }

    run install_asset_from_path "$src_path" "$dest_path"
    assert_success
    run cat "$dest_path"
    assert_success
    assert_output "payload"
    run grep -F "$safe_sudo" "$sudo_log"
    assert_failure
    run grep -F "$mkdir_bin -p $parent_dir/nested" "$sudo_log"
    assert_success
    run grep -F "$cp_bin $src_path $dest_path" "$sudo_log"
    assert_success
    [[ ! -e "$marker" ]] || fail "function-poisoned helper executed: $(<"$marker")"
}

@test "install.sh: target install checks avoid inherited PATH leaks" {
    local installer="$PROJECT_ROOT/install.sh"

    run grep -F 'binary_path() {' "$installer"
    assert_success

    run grep -F 'if acfs_legacy_module_selected "shell.zsh" && ! binary_installed "zsh"; then' "$installer"
    assert_success

    run grep -F 'if acfs_legacy_module_selected "lang.go" && ! acfs_should_skip_module "lang.go"; then' "$installer"
    assert_success

    run grep -F 'executable="$(binary_path go 2>/dev/null)" || executable="/usr/local/go/bin/go"' "$installer"
    assert_success

    run grep -F 'elif acfs_should_skip_module "lang.uv"; then' "$installer"
    assert_success

    run grep -F 'elif acfs_should_skip_module "tools.atuin"; then' "$installer"
    assert_success

    run grep -F 'elif acfs_should_skip_module "tools.zoxide"; then' "$installer"
    assert_success

    run grep -F 'if binary_installed "gum"; then' "$installer"
    assert_success

    run grep -F 'if binary_installed "gh"; then' "$installer"
    assert_success

    run grep -F 'if ! binary_installed "lazygit"; then' "$installer"
    assert_success

    run grep -F 'if ! binary_installed "lazydocker"; then' "$installer"
    assert_success

    run grep -F 'elif acfs_postgres_ready; then' "$installer"
    assert_success

    run grep -F 'elif acfs_should_skip_module "tools.vault"; then' "$installer"
    assert_success

    run grep -F 'binary_installed go || missing_lang+=(go)' "$installer"
    assert_success

    run grep -F 'gh_bin="$(binary_path gh 2>/dev/null || true)"' "$installer"
    assert_success

    run grep -F 'psql_bin="$(acfs_early_system_binary_path psql 2>/dev/null || true)"' "$installer"
    assert_success

    run grep -F 'elif binary_installed "vault"; then' "$installer"
    assert_success

    run grep -F 'export PATH="${ACFS_BIN_DIR:-$HOME/.local/bin}:$HOME/.local/bin:$HOME/.acfs/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$HOME/go/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin"' "$installer"
    assert_success

    run grep -F 'run_as_target env "ACFS_AGENT_MAIL_TARGET_DIR=$target_dir" bash -c' "$installer"
    assert_success

    run grep -F 'am_src="$ACFS_AGENT_MAIL_TARGET_DIR/am"' "$installer"
    assert_success

    run grep -F '"$am_bin" migrate >>"$fallback_log_file" 2>&1' "$installer"
    assert_failure

    run grep -F '"$am_bin" serve-http --no-tui --host 127.0.0.1 --port 8765 --path "$am_mcp_path"' "$installer"
    assert_success

    run grep -F "if run_as_target bash -c 'set -euo pipefail" "$installer"
    assert_success

    run grep -F 'if ! command_exists zsh; then' "$installer"
    assert_failure

    run grep -F 'if ! command_exists go; then' "$installer"
    assert_failure

    run grep -F 'if command_exists gum; then' "$installer"
    assert_failure

    run grep -F 'if command_exists gh; then' "$installer"
    assert_failure

    run grep -F 'if ! command_exists lazygit; then' "$installer"
    assert_failure

    run grep -F 'if ! command_exists lazydocker; then' "$installer"
    assert_failure

    run grep -F 'elif command_exists psql; then' "$installer"
    assert_failure

    run grep -F 'elif command_exists vault; then' "$installer"
    assert_failure

    run grep -F 'command_exists go || missing_lang+=("go")' "$installer"
    assert_failure

    # install.sh must not embed this machine's tool version output. When a
    # tool is absent the old `|| echo gh` fallback grepped for the bare name,
    # which matches ordinary words ("preflight"), so skip absent tools.
    local version_tool version_line
    for version_tool in gh psql vault; do
        version_line="$("$version_tool" --version 2>/dev/null | head -1 || true)"
        [[ -n "$version_line" ]] || continue
        run grep -F "$version_line" "$installer"
        assert_failure
    done

    run grep -F 'command -v uv &>/dev/null' "$installer"
    assert_failure

    run grep -F 'command -v atuin &>/dev/null' "$installer"
    assert_failure

    run grep -F 'command -v zoxide &>/dev/null' "$installer"
    assert_failure
}

@test "install.sh: run_as_target same-user branch confines cd to subshell" {
    local installer="$PROJECT_ROOT/install.sh"

    run bash -c 'sed -n "/^run_as_target()/,/^}/p" "$1" | grep -E "^        \\($"' _ "$installer"
    assert_success

    run bash -c 'sed -n "/^run_as_target()/,/^}/p" "$1" | grep -F "            if ! cd \"\$user_home\"; then"' _ "$installer"
    assert_success

    run bash -c 'sed -n "/^run_as_target()/,/^}/p" "$1" | grep -F "            \"\$env_bin\" \"\${env_args[@]}\" \"\${command_argv[@]}\""' _ "$installer"
    assert_success

    run bash -c 'sed -n "/^run_as_target()/,/^}/p" "$1" | grep -E "^        if ! cd \"\\$user_home\"; then$"' _ "$installer"
    assert_failure

    run bash -c 'sed -n "/^run_as_target()/,/^}/p" "$1" | grep -E "^        \"\\$env_bin\" \"\\$\\{env_args\\[@\\]\\}\" \"\\$\\{command_argv\\[@\\]\\}\"$"' _ "$installer"
    assert_failure
}

@test "install.sh: retired Gemini trust files are not created" {
    local installer="$PROJECT_ROOT/install.sh"

    run grep -F 'jq -n --arg home "$1"' "$installer"
    assert_failure

    run grep -F '{"/data/projects": "TRUST_FOLDER", ($home): "TRUST_FOLDER"}' "$installer"
    assert_failure

    run grep -F '{"/data/projects": "TRUST_FOLDER", "$TARGET_HOME": "TRUST_FOLDER"}' "$installer"
    assert_failure
}

@test "install.sh: DCG hook installer passes target paths as argv/env data" {
    local installer="$PROJECT_ROOT/install.sh"
    local try_step_line="try_step_optional \"Installing DCG hook\" \\"
    local env_line="env \"TARGET_USER=\$TARGET_USER\" \"TARGET_HOME=\$TARGET_HOME\" \\"

    run grep -F "$try_step_line" "$installer"
    assert_success

    run grep -F "$env_line" "$installer"
    assert_success

    run grep -F '"$ACFS_HOME/scripts/services-setup.sh" --install-claude-guard --yes' "$installer"
    assert_success

    run grep -F 'try_step_eval "Installing DCG hook"' "$installer"
    assert_failure

    run grep -F "TARGET_USER='\$TARGET_USER' TARGET_HOME='\$TARGET_HOME'" "$installer"
    assert_failure
}

@test "install.sh: resolves target user and shell via trusted helpers" {
    local installer="$PROJECT_ROOT/install.sh"

    run grep -F '_ACFS_DETECTED_USER="$(acfs_early_resolve_current_user 2>/dev/null || true)"' "$installer"
    assert_success

    run grep -F 'passwd_entry="$(acfs_early_getent_passwd_entry "$user" 2>/dev/null || true)"' "$installer"
    assert_success

    run grep -F 'current_user="$(acfs_early_resolve_current_user 2>/dev/null || true)"' "$installer"
    assert_success

    run grep -F 'try_step "Setting zsh as default shell" set_default_shell || return 1' "$installer"
    assert_success

    run grep -F 'user_login_shell_configured "$TARGET_USER"' "$installer"
    assert_success

    run grep -F '_ACFS_DETECTED_USER="${SUDO_USER:-$(whoami)}"' "$installer"
    assert_failure

    run grep -F 'passwd_entry="$(getent passwd "$user" 2>/dev/null || true)"' "$installer"
    assert_failure

    run grep -F 'current_shell=$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f7 || true)' "$installer"
    assert_failure
}

@test "install.sh: current HOME fallback cannot override explicit TARGET_HOME" {
    local installer="$PROJECT_ROOT/install.sh"
    local current_home
    local target_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"

    eval "$(sed -n '/^acfs_home_for_user()/,/^}$/p' "$installer")"

    acfs_early_getent_passwd_entry() {
        return 1
    }

    acfs_early_resolve_current_user() {
        printf 'acfstestuser\n'
    }

    export HOME="$current_home"

    run acfs_home_for_user "acfstestuser" "$target_home"
    assert_failure

    run acfs_home_for_user "acfstestuser" "$current_home"
    assert_success
    assert_output "$current_home"

    run acfs_home_for_user "acfstestuser"
    assert_success
    assert_output "$current_home"
}

@test "packages/manifest generator emits trusted passwd and identity helpers" {
    local generator="$PROJECT_ROOT/packages/manifest/src/generate.ts"

    run grep -F 'acfs_generated_getent_passwd_entry() {' "$generator"
    assert_success

    run grep -F 'acfs_generated_passwd_home_from_entry() {' "$generator"
    assert_success

    run grep -F '_ACFS_DETECTED_USER="\${SUDO_USER:-\$(whoami)}"' "$generator"
    assert_failure

    run grep -F 'cut -d: -f6' "$generator"
    assert_failure

    run grep -F 'current_user="$(acfs_generated_resolve_current_user 2>/dev/null || true)"' "$generator"
    assert_success
}

@test "packages/manifest generator preserves explicit TARGET_HOME against stale HOME fallback" {
    local generator="$PROJECT_ROOT/packages/manifest/src/generate.ts"

    run grep -F '_ACFS_EXPLICIT_TARGET_HOME="\${TARGET_HOME:-}"' "$generator"
    assert_success

    # In the TS template literal, `$_NAME` (no brace) is not interpolated, so the
    # source carries it unescaped; the emitted bash is the same either way.
    run grep -F '_ACFS_RESOLVED_TARGET_HOME="$(_acfs_resolve_target_home "\${TARGET_USER}" "$_ACFS_EXPLICIT_TARGET_HOME" || true)"' "$generator"
    assert_success

    run grep -F '{ [[ -z "$_ACFS_EXPLICIT_TARGET_HOME" ]] || [[ "$_acfs_current_home" == "$_ACFS_EXPLICIT_TARGET_HOME" ]]; }' "$generator"
    assert_success

    run grep -F '_ACFS_RESOLVED_TARGET_HOME="$(_acfs_resolve_target_home "${TARGET_USER}" "$_ACFS_EXPLICIT_TARGET_HOME" || true)"' "$PROJECT_ROOT/scripts/generated/install_stack.sh"
    assert_success

    # Doctor checks pass the caller's TARGET_HOME on as given, and the shared
    # verifier decides; "reject invalid TARGET_HOME" runs the generated result.
    run grep -F 'export TARGET_USER="${TARGET_USER:-ubuntu}" TARGET_HOME="${TARGET_HOME:-}"' "$generator"
    assert_success

    run grep -F 'acfs_run_verification_shell "$run_as" "$cmd" "$timeout_seconds" </dev/null' "$generator"
    assert_success

    run grep -F 'target_home="$explicit_target_home"' "$generator"
    assert_failure
}

@test "acfs.manifest inline shell blocks use trusted passwd and identity helpers" {
    local manifest="$PROJECT_ROOT/acfs.manifest.yaml"

    run grep -F 'acfs_generated_getent_passwd_entry "${TARGET_USER:-ubuntu}"' "$manifest"
    assert_success

    run grep -F 'acfs_generated_passwd_home_from_entry "$_acfs_passwd_entry"' "$manifest"
    assert_success

    run grep -F 'current_user="$(acfs_generated_resolve_current_user 2>/dev/null || true)"' "$manifest"
    assert_success

    run grep -F '_acfs_passwd_entry="$(getent passwd "${TARGET_USER:-ubuntu}" 2>/dev/null || true)"' "$manifest"
    assert_failure

    run grep -F 'target_home="$(printf '\''%s\n'\'' "$_acfs_passwd_entry" | cut -d: -f6)"' "$manifest"
    assert_failure

    run grep -F 'passwd_entry="$(getent passwd "$(whoami)" 2>/dev/null || true)"' "$manifest"
    assert_failure

    run grep -F 'sudo chsh -s "$zsh_path" "$(whoami)"' "$manifest"
    assert_failure
}

@test "acfs.manifest inline shell blocks preserve explicit TARGET_HOME against stale HOME fallback" {
    local manifest="$PROJECT_ROOT/acfs.manifest.yaml"

    run grep -F 'explicit_target_home="${TARGET_HOME:-}"' "$manifest"
    assert_success

    run grep -F '{ [[ -z "$explicit_target_home" ]] || [[ "$current_home" == "$explicit_target_home" ]]; }' "$manifest"
    assert_success

    run grep -F 'target_home="$current_home"' "$manifest"
    assert_success

    run grep -F 'target_home="${HOME%/}"' "$manifest"
    assert_failure
}

@test "install.sh: binary_path ignores current-shell-only PATH entries" {
    local installer="$PROJECT_ROOT/install.sh"

    init_stub_dir

    # shellcheck disable=SC1090
    eval "$(sed -n '/^binary_path()/,/^}$/p' "$installer")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^binary_installed()/,/^}$/p' "$installer")"

    export TARGET_HOME="$HOME/target-home"
    export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    mkdir -p "$ACFS_BIN_DIR"

    cat > "$STUB_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
echo "current-shell-only-tool"
EOF
    chmod +x "$STUB_DIR/current-shell-only-tool"
    export PATH="$STUB_DIR:/usr/bin:/bin"

    run binary_path "current-shell-only-tool"
    assert_failure

    cat > "$ACFS_BIN_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
echo "target-local-tool"
EOF
    chmod +x "$ACFS_BIN_DIR/current-shell-only-tool"

    run binary_path "current-shell-only-tool"
    assert_success
    assert_output "$ACFS_BIN_DIR/current-shell-only-tool"

    run binary_installed "current-shell-only-tool"
    assert_success
}

@test "install.sh: smoke helper ignores current-shell-only PATH entries" {
    local installer="$PROJECT_ROOT/install.sh"

    init_stub_dir
    source_lib "install_helpers"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_smoke_target_path()/,/^}$/p' "$installer")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_smoke_run_as_target()/,/^}$/p' "$installer")"

    export TARGET_USER="tester"
    export TARGET_HOME="$HOME/target-home"
    export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    mkdir -p "$ACFS_BIN_DIR"

    cat > "$STUB_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
echo "current-shell-only-tool"
EOF
    chmod +x "$STUB_DIR/current-shell-only-tool"
    export PATH="$STUB_DIR:/usr/bin:/bin"

    run_as_target() {
        "$@"
    }

    run _smoke_run_as_target "command -v current-shell-only-tool >/dev/null && current-shell-only-tool --help >/dev/null 2>&1"
    assert_failure

    cat > "$ACFS_BIN_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--help" ]]; then
  exit 0
fi
exit 0
EOF
    chmod +x "$ACFS_BIN_DIR/current-shell-only-tool"

    run _smoke_run_as_target "command -v current-shell-only-tool >/dev/null && current-shell-only-tool --help >/dev/null 2>&1"
    assert_success
}

@test "smoke_test.sh: binary helper ignores current-shell-only PATH entries" {
    local smoke="$PROJECT_ROOT/scripts/lib/smoke_test.sh"

    init_stub_dir

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_smoke_preferred_bin_dir()/,/^}$/p' "$smoke")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_smoke_binary_path()/,/^}$/p' "$smoke")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_smoke_binary_exists()/,/^}$/p' "$smoke")"

    export TARGET_HOME="$HOME/target-home"
    export _SMOKE_TARGET_HOME="$TARGET_HOME"
    export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    mkdir -p "$ACFS_BIN_DIR"

    cat > "$STUB_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
echo "current-shell-only-tool"
EOF
    chmod +x "$STUB_DIR/current-shell-only-tool"
    export PATH="$STUB_DIR:/usr/bin:/bin"

    run _smoke_binary_path "current-shell-only-tool"
    assert_failure

    run _smoke_binary_exists "current-shell-only-tool"
    assert_failure

    cat > "$ACFS_BIN_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
echo "target-local-tool"
EOF
    chmod +x "$ACFS_BIN_DIR/current-shell-only-tool"

    run _smoke_binary_path "current-shell-only-tool"
    assert_success
    assert_output "$ACFS_BIN_DIR/current-shell-only-tool"

    run _smoke_binary_exists "current-shell-only-tool"
    assert_success
}

@test "smoke_test.sh: shell check delegates approval to shared account policy" {
    local smoke="$PROJECT_ROOT/scripts/lib/smoke_test.sh"
    eval "$(sed -n '/^_smoke_login_shell_configured() (/ ,/^)/p' "$smoke")"
    eval "$(sed -n '/^_check_shell() {$/,/^}$/p' "$smoke")"
    _SMOKE_TARGET_USER="policy-target"
    user_login_shell_configured() { [[ "$1" == policy-target ]]; }
    _smoke_pass() { printf 'PASS: %s\n' "$1"; }
    _smoke_fail() { printf 'FAIL: %s\n' "$1"; }

    run _check_shell
    assert_success
    assert_output --partial "PASS: Shell: verified login-shell configuration"
}

@test "smoke_test.sh: unapproved zsh-like path is a critical failure" {
    local smoke="$PROJECT_ROOT/scripts/lib/smoke_test.sh"
    eval "$(sed -n '/^_check_shell() {$/,/^}$/p' "$smoke")"
    _SMOKE_TARGET_USER="policy-target"
    _smoke_login_shell_configured() { return 1; }
    _smoke_getent_passwd_entry() { printf 'policy-target:x:1000:1000::/home/policy-target:/usr/sbin/zsh\n'; }
    _smoke_passwd_shell_from_entry() { printf '/usr/sbin/zsh\n'; }
    _smoke_is_externally_managed_user() { return 1; }
    _smoke_pass() { printf 'PASS: %s\n' "$1"; }
    _smoke_fail() { printf 'FAIL: %s\n' "$1"; }

    run _check_shell
    assert_failure
    assert_output --partial "FAIL: Shell: login configuration is not verified (/usr/sbin/zsh)"
    refute_output --partial "PASS:"
}

@test "smoke_test.sh: unverified externally managed shell is a critical failure" {
    local smoke="$PROJECT_ROOT/scripts/lib/smoke_test.sh"
    eval "$(sed -n '/^_check_shell() {$/,/^}$/p' "$smoke")"
    _SMOKE_TARGET_USER="policy-target"
    _smoke_login_shell_configured() { return 1; }
    _smoke_getent_passwd_entry() { printf 'policy-target:x:1000:1000::/home/policy-target:/bin/fish\n'; }
    _smoke_passwd_shell_from_entry() { printf '/bin/fish\n'; }
    _smoke_is_externally_managed_user() { return 0; }
    _smoke_pass() { printf 'PASS: %s\n' "$1"; }
    _smoke_fail() { printf 'FAIL: %s\n' "$1"; }

    run _check_shell
    assert_failure
    assert_output --partial "FAIL: Shell: externally managed login configuration is not verified"
    refute_output --partial "PASS:"
}

smoke_scope_fixture() {
    local mode="$1"
    shift
    local smoke="$PROJECT_ROOT/scripts/lib/smoke_test.sh"
    ACFS_BLUE=1 source "$smoke"
    _SMOKE_TARGET_USER="$(id -un)"
    _SMOKE_TARGET_HOME="$HOME"
    export ACFS_STATE_FILE="$HOME/.acfs/state.json"
    mkdir -p "$HOME/.acfs" "$HOME/.local/bin"
    jq -n --arg mode "$mode" --arg user "$_SMOKE_TARGET_USER" --arg home "$HOME" \
        --args '{mode:$mode,target_user:$user,target_home:$home,
                 module_selection:{schema_version:1,selected_modules:$ARGS.positional}}' \
        "$@" > "$ACFS_STATE_FILE"
    _smoke_binary_exists() {
        printf 'PROBE:%s\n' "$1"
        [[ -x "$_SMOKE_TARGET_HOME/.local/bin/$1" ]]
    }
}

smoke_unselected_probe_sentinels() {
    _check_user() { printf 'UNEXPECTED:user\n'; }
    _check_shell() { printf 'UNEXPECTED:shell\n'; }
    _check_sudo() { printf 'UNEXPECTED:sudo\n'; }
    _check_workspace() { printf 'UNEXPECTED:workspace\n'; }
    _check_ntm() { printf 'UNEXPECTED:ntm\n'; }
    _check_onboard() { printf 'UNEXPECTED:onboard\n'; }
    _check_agent_mail() { printf 'UNEXPECTED:agent-mail\n'; }
    _check_postgres() { printf 'UNEXPECTED:postgres\n'; }
}

@test "smoke_test.sh: scoped Codex checks omit unrelated probes and preserve caller PATH" {
    smoke_scope_fixture safe agents.codex
    smoke_unselected_probe_sentinels
    printf '#!/usr/bin/env bash\nexit 0\n' > "$HOME/.local/bin/codex"
    chmod +x "$HOME/.local/bin/codex"
    smoke_run_with_path_check() {
        local original_path="$PATH" result=0
        run_smoke_test || result=$?
        [[ "$PATH" == "$original_path" ]] || return 99
        return "$result"
    }

    run smoke_run_with_path_check
    assert_success
    assert_output --partial "Agents: codex"
    assert_output --partial "Languages: not selected"
    assert_output --partial "1/1 critical passed"
    refute_output --partial "UNEXPECTED:"
    refute_output --partial "PROBE:claude"
    refute_output --partial "PROBE:agy"
    refute_output --partial "PROBE:bun"
    refute_output --partial "PROBE:slb"
    refute_output --partial "Run 'onboard'"
}

@test "smoke_test.sh: a missing selected agent cannot be masked by an unrelated installed agent" {
    smoke_scope_fixture safe agents.codex
    smoke_unselected_probe_sentinels
    printf '#!/usr/bin/env bash\nexit 0\n' > "$HOME/.local/bin/claude"
    chmod +x "$HOME/.local/bin/claude"

    run run_smoke_test
    assert_failure
    assert_output --partial "Agents: missing codex"
    assert_output --partial "0/1 critical passed, 1 failed"
    refute_output --partial "PROBE:claude"
    refute_output --partial "Installation successful"
    refute_output --partial "UNEXPECTED:"
}

@test "smoke_test.sh: a missing selected NTM fails with a targeted installer repair" {
    smoke_scope_fixture safe stack.ntm
    _smoke_binary_path() { return 1; }

    run run_smoke_test
    assert_failure
    assert_output --partial "NTM: not found"
    assert_output --partial "--force-reinstall --only stack.ntm"
    assert_output --partial "0/1 critical passed, 1 failed"
    refute_output --partial "PROBE:"
    refute_output --partial "Selected smoke checks passed"
}

@test "smoke_test.sh: every selected coding agent is checked including Antigravity launcher companions" {
    local module command commands
    for module in agents.claude agents.codex agents.gemini agents.antigravity agents.opencode agents.omp agents.grok stack.pi_agent_rust; do
        case "$module" in
            agents.antigravity) commands="agy agy-locked agy-real" ;;
            stack.pi_agent_rust) commands=pi ;;
            *) commands="${module#agents.}" ;;
        esac
        smoke_scope_fixture safe "$module"
        for command in $commands; do
            printf '#!/usr/bin/env bash\nexit 0\n' > "$HOME/.local/bin/$command"
            chmod +x "$HOME/.local/bin/$command"
        done
        _smoke_load_module_selection
        run _check_agents
        assert_success
        for command in $commands; do
            assert_output --partial "PROBE:$command"
        done

        # Keep the file and remove only its executable permission to exercise
        # absence without deleting either the fixture or any prior evidence.
        chmod -x "$HOME/.local/bin/${commands##* }"
        run _check_agents
        assert_failure
        assert_output --partial "Agents: missing ${commands##* }"
    done
}

@test "smoke_test.sh: invalid or mismatched saved intent fails before every diagnostic probe" {
    smoke_scope_fixture safe agents.codex
    smoke_unselected_probe_sentinels
    local payload checkpoint index=0
    for payload in \
        '{"module_selection":null}' \
        '{"module_selection":{"schema_version":1,"selected_modules":[]}}' \
        '{"module_selection":{"schema_version":1,"selected_modules":["agents.unknown"]}}' \
        '{"module_selection":{"schema_version":1,"selected_modules":["agents.codex","agents.codex"]}}' \
        '{"mode":"unsafe"}' \
        '{"target_home":"/different-home","target_user":"somebody-else"}' \
        '{broken'; do
        index=$((index + 1))
        checkpoint="$HOME/invalid-$index.json"
        if [[ "$payload" != '{broken' ]]; then
            # Keep identity valid while testing malformed scope, so a rejected
            # checkpoint proves its selection was parsed, not just its owner.
            payload="$(jq -cn --arg home "$HOME" --arg user "$_SMOKE_TARGET_USER" \
                --argjson overrides "$payload" \
                '{mode:"safe",target_home:$home,target_user:$user,
                  module_selection:{schema_version:1,selected_modules:["agents.codex"]}} * $overrides')"
        fi
        printf '%s\n' "$payload" > "$checkpoint"
        ACFS_STATE_FILE="$checkpoint"
        run run_smoke_test
        assert_failure
        assert_output --partial "Saved installation selection"
        refute_output --partial "PROBE:"
        refute_output --partial "UNEXPECTED:"
        [[ "$(cat "$checkpoint")" == "$payload" ]]
    done
    ACFS_STATE_FILE="$HOME/missing-checkpoint.json"
    run run_smoke_test
    assert_failure
    assert_output --partial "Saved installation selection"
    refute_output --partial "PROBE:"
    refute_output --partial "UNEXPECTED:"

    ln -s "$HOME/.acfs/state.json" "$HOME/linked-checkpoint.json"
    ACFS_STATE_FILE="$HOME/linked-checkpoint.json"
    run run_smoke_test
    assert_failure
    assert_output --partial "Saved installation selection"
    refute_output --partial "PROBE:"
    refute_output --partial "UNEXPECTED:"
}

@test "smoke_test.sh: scoped checks require the adjacent catalog and never execute its shell contents" {
    smoke_scope_fixture safe agents.codex
    local runtime="$HOME/smoke-runtime"
    mkdir -p "$runtime/lib" "$runtime/generated"
    cp "$PROJECT_ROOT/scripts/lib/smoke_test.sh" "$PROJECT_ROOT/scripts/lib/state.sh" "$runtime/lib/"
    ACFS_BLUE=1 source "$runtime/lib/smoke_test.sh"
    _SMOKE_TARGET_USER="$(id -un)"
    _SMOKE_TARGET_HOME="$HOME"
    smoke_unselected_probe_sentinels

    run run_smoke_test
    assert_failure
    assert_output --partial "Saved installation selection"
    refute_output --partial "PROBE:"
    refute_output --partial "UNEXPECTED:"

    cp "$PROJECT_ROOT/scripts/generated/manifest_index.sh" "$runtime/generated/manifest_index.sh"
    printf '\nprintf "executed\\n" > %q\n' "$HOME/catalog-executed" >> "$runtime/generated/manifest_index.sh"
    run _smoke_load_module_selection
    assert_success
    [[ ! -e "$HOME/catalog-executed" ]]
}

@test "smoke_test.sh: custom checkpoints cannot replace an explicit target user or home" {
    smoke_scope_fixture safe agents.codex
    local target_user="$_SMOKE_TARGET_USER" state_user state_home mismatch
    local checkpoint="$HOME/custom-checkpoint.json"
    for mismatch in user home; do
        state_user="$target_user"
        state_home="$HOME"
        if [[ "$mismatch" == user ]]; then
            state_user=somebody-else
        else
            state_home="$HOME/different-home"
        fi
        jq --arg user "$state_user" --arg home "$state_home" \
            '.target_user = $user | .target_home = $home' \
            "$HOME/.acfs/state.json" > "$checkpoint"
        run bash -c '
            TARGET_USER="$2"
            TARGET_HOME="$3"
            ACFS_STATE_FILE="$4"
            ACFS_BLUE=1 source "$1"
            _smoke_binary_exists() { printf "PROBE:%s\n" "$1"; return 0; }
            run_smoke_test
        ' _ "$PROJECT_ROOT/scripts/lib/smoke_test.sh" "$target_user" "$HOME" "$checkpoint"
        assert_failure
        assert_output --partial "Saved installation selection"
        refute_output --partial "PROBE:"
    done
}

@test "smoke_test.sh: strict-shell failures report the summary and restore caller PATH" {
    smoke_scope_fixture safe agents.codex
    run bash -c '
        set -euo pipefail
        ACFS_BLUE=1 source "$1"
        _SMOKE_TARGET_HOME="$2"
        _SMOKE_TARGET_USER="$3"
        _smoke_binary_exists() { return 1; }
        original_path="$PATH"
        trap '\''[[ "$PATH" == "$original_path" ]] || { printf "PATH_CHANGED\n"; exit 99; }'\'' EXIT
        run_smoke_test
        printf "UNEXPECTED_SUCCESS\n"
    ' _ "$PROJECT_ROOT/scripts/lib/smoke_test.sh" "$HOME" "$_SMOKE_TARGET_USER"
    assert_failure
    [[ "$status" -eq 1 ]]
    assert_output --partial "Agents: missing codex"
    assert_output --partial "0/1 critical passed, 1 failed"
    refute_output --partial "PATH_CHANGED"
    refute_output --partial "UNEXPECTED_SUCCESS"
}

@test "smoke_test.sh: selection reads preserve the caller state policy and lock ownership" {
    smoke_scope_fixture safe agents.codex
    source "$PROJECT_ROOT/scripts/lib/state.sh"
    ACFS_STATE_SELECTION_MODE=scoped
    ACFS_STATE_SELECTED_MODULES=(agents.claude)
    ACFS_STATE_REQUESTED_MODULES=(agents.claude)
    ACFS_STATE_INSTALL_MODE=vibe
    _ACFS_STATE_LOCKED=true
    _ACFS_STATE_LOCK_DEPTH=2
    _ACFS_STATE_LOCK_OWNER_PID="$BASHPID"
    _ACFS_STATE_LOCK_FILE="$HOME/caller-state.lock"
    local before after
    before="$(declare -p ACFS_STATE_SELECTION_MODE ACFS_STATE_SELECTED_MODULES \
        ACFS_STATE_REQUESTED_MODULES ACFS_STATE_INSTALL_MODE _ACFS_STATE_LOCKED \
        _ACFS_STATE_LOCK_DEPTH _ACFS_STATE_LOCK_OWNER_PID _ACFS_STATE_LOCK_FILE)"
    _smoke_load_module_selection
    after="$(declare -p ACFS_STATE_SELECTION_MODE ACFS_STATE_SELECTED_MODULES \
        ACFS_STATE_REQUESTED_MODULES ACFS_STATE_INSTALL_MODE _ACFS_STATE_LOCKED \
        _ACFS_STATE_LOCK_DEPTH _ACFS_STATE_LOCK_OWNER_PID _ACFS_STATE_LOCK_FILE)"
    [[ "$before" == "$after" ]]
    [[ "$_SMOKE_INSTALL_MODE" == safe ]]
    [[ "${_SMOKE_SELECTED_MODULES[*]}" == agents.codex ]]
}

@test "smoke_test.sh: saved safe mode checks sudo membership without requiring passwordless access" {
    smoke_scope_fixture safe users.ubuntu
    export SMOKE_FIXTURE_USER="$_SMOKE_TARGET_USER"
    export SMOKE_SUDO_TRACE="$HOME/sudo-invocations"
    cat > "$HOME/mock-sudo" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SMOKE_SUDO_TRACE"
exit 1
EOF
    cat > "$HOME/mock-id" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    -un) printf '%s\n' "$SMOKE_FIXTURE_USER" ;;
    -nG) printf '%s sudo wheel\n' "$SMOKE_FIXTURE_USER" ;;
    *) exit 1 ;;
esac
EOF
    chmod +x "$HOME/mock-sudo" "$HOME/mock-id"
    MODE=vibe
    _smoke_load_module_selection
    _smoke_system_binary_path() {
        case "$1" in
            sudo|id) printf '%s/mock-%s\n' "$HOME" "$1" ;;
            *) command -v "$1" ;;
        esac
    }
    run _check_sudo
    assert_success
    assert_output --partial "safe mode"
    [[ ! -e "$SMOKE_SUDO_TRACE" ]]

    _SMOKE_INSTALL_MODE=vibe
    run _check_sudo
    assert_failure
    [[ "$(cat "$SMOKE_SUDO_TRACE")" == '-n true' ]]
}

@test "cheatsheet.sh: prepend_user_paths prefers ACFS bin and skips missing dirs" {
    local cheatsheet="$PROJECT_ROOT/scripts/lib/cheatsheet.sh"
    local test_home
    local expected_path=""

    test_home="$(create_temp_dir)"
    mkdir -p "$test_home/custom-bin" "$test_home/.acfs/bin" "$test_home/google-cloud-sdk/bin"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^cheatsheet_sanitize_abs_nonroot_path()/,/^}$/p' "$cheatsheet")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^cheatsheet_prepend_user_paths()/,/^}$/p' "$cheatsheet")"

    export ACFS_BIN_DIR="$test_home/custom-bin"
    PATH="/usr/bin:/bin"
    cheatsheet_prepend_user_paths "$test_home"

    expected_path="$test_home/custom-bin:$test_home/.acfs/bin:$test_home/google-cloud-sdk/bin:/usr/bin:/bin"
    [ "$PATH" = "$expected_path" ]
}

@test "cheatsheet.sh: parse_zshrc sees tools installed only in ACFS bins" {
    local cheatsheet="$PROJECT_ROOT/scripts/lib/cheatsheet.sh"
    local test_home
    local zshrc

    test_home="$(create_temp_dir)"
    zshrc="$test_home/acfs.zshrc"
    mkdir -p "$test_home/.acfs/bin" "$test_home/google-cloud-sdk/bin"

    cat > "$test_home/.acfs/bin/am" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    cat > "$test_home/google-cloud-sdk/bin/gcloud" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$test_home/.acfs/bin/am" "$test_home/google-cloud-sdk/bin/gcloud"

    cat > "$zshrc" <<'EOF'
# --- Agents ---
command -v am &>/dev/null && alias amserve='am serve-http'
command -v gcloud &>/dev/null && alias gbq='gcloud bq'
EOF

    # shellcheck disable=SC1090
    eval "$(sed -n '/^cheatsheet_sanitize_abs_nonroot_path()/,/^}$/p' "$cheatsheet")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^cheatsheet_prepend_user_paths()/,/^}$/p' "$cheatsheet")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^normalize_category()/,/^}$/p' "$cheatsheet")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^infer_category()/,/^}$/p' "$cheatsheet")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^cheatsheet_parse_zshrc()/,/^}$/p' "$cheatsheet")"

    export ACFS_BIN_DIR=""
    export CHEATSHEET_DELIM=$'	'
    PATH="/usr/bin:/bin"
    cheatsheet_prepend_user_paths "$test_home"

    run cheatsheet_parse_zshrc "$zshrc"

    assert_success
    assert_output --partial $'Agents	amserve	am serve-http	alias'
    assert_output --partial $'gbq	gcloud bq	alias'
}

@test "info.sh: prepend_user_paths preserves primary bin priority" {
    local info_lib="$PROJECT_ROOT/scripts/lib/info.sh"
    local test_home
    local expected_path=""

    test_home="$(create_temp_dir)"
    mkdir -p "$test_home/custom-bin" "$test_home/.acfs/bin" "$test_home/google-cloud-sdk/bin"

    info_preferred_bin_dir() { printf '%s\n' "$ACFS_BIN_DIR"; }
    # shellcheck disable=SC1090
    eval "$(sed -n '/^info_prepend_user_paths()/,/^}$/p' "$info_lib")"

    export ACFS_BIN_DIR="$test_home/custom-bin"
    PATH="/usr/bin:/bin"
    info_prepend_user_paths "$test_home"

    expected_path="$test_home/custom-bin:$test_home/.acfs/bin:$test_home/google-cloud-sdk/bin:/usr/bin:/bin"
    [ "$PATH" = "$expected_path" ]
}

@test "status.sh: prepend_user_paths preserves primary bin priority" {
    local status_lib="$PROJECT_ROOT/scripts/lib/status.sh"
    local test_home
    local expected_path=""

    test_home="$(create_temp_dir)"
    mkdir -p "$test_home/custom-bin" "$test_home/.acfs/bin" "$test_home/google-cloud-sdk/bin"

    _status_preferred_bin_dir() { printf '%s\n' "$ACFS_BIN_DIR"; }
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_status_prepend_user_paths()/,/^}$/p' "$status_lib")"

    export ACFS_BIN_DIR="$test_home/custom-bin"
    PATH="/usr/bin:/bin"
    _status_prepend_user_paths "$test_home"

    expected_path="$test_home/custom-bin:$test_home/.acfs/bin:$test_home/google-cloud-sdk/bin:/usr/bin:/bin"
    [ "$PATH" = "$expected_path" ]
}

@test "export-config.sh: augment_path_for_target_user preserves primary bin priority" {
    local export_config="$PROJECT_ROOT/scripts/lib/export-config.sh"
    local test_home
    local expected_path=""

    test_home="$(create_temp_dir)"
    mkdir -p "$test_home/custom-bin" "$test_home/.acfs/bin" "$test_home/google-cloud-sdk/bin"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^augment_path_for_target_user()/,/^}$/p' "$export_config")"

    export TARGET_HOME="$test_home"
    export ACFS_BIN_DIR="$test_home/custom-bin"
    PATH="/usr/bin:/bin"
    augment_path_for_target_user

    expected_path="$test_home/custom-bin:$test_home/.acfs/bin:$test_home/google-cloud-sdk/bin:/usr/bin:/bin"
    [ "$PATH" = "$expected_path" ]
}

@test "smoke_test.sh: prepend_user_paths preserves primary bin priority" {
    local smoke_lib="$PROJECT_ROOT/scripts/lib/smoke_test.sh"
    local test_home
    local expected_path=""

    test_home="$(create_temp_dir)"
    mkdir -p "$test_home/custom-bin" "$test_home/.acfs/bin" "$test_home/google-cloud-sdk/bin"

    _smoke_preferred_bin_dir() { printf '%s\n' "$ACFS_BIN_DIR"; }
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_smoke_prepend_user_paths()/,/^}$/p' "$smoke_lib")"

    export ACFS_BIN_DIR="$test_home/custom-bin"
    PATH="/usr/bin:/bin"
    _smoke_prepend_user_paths "$test_home"

    expected_path="$test_home/custom-bin:$test_home/.acfs/bin:$test_home/google-cloud-sdk/bin:/usr/bin:/bin"
    [ "$PATH" = "$expected_path" ]
}

@test "info.sh: binary helper ignores current-shell-only PATH entries" {
    local info_lib="$PROJECT_ROOT/scripts/lib/info.sh"

    init_stub_dir

    # shellcheck disable=SC1090
    eval "$(sed -n '/^info_binary_path()/,/^}$/p' "$info_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^info_binary_exists()/,/^}$/p' "$info_lib")"

    export TARGET_HOME="$HOME/target-home"
    export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    mkdir -p "$ACFS_BIN_DIR"

    cat > "$STUB_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
echo "current-shell-only-tool"
EOF
    chmod +x "$STUB_DIR/current-shell-only-tool"
    export PATH="$STUB_DIR:/usr/bin:/bin"

    run info_binary_path "current-shell-only-tool"
    assert_failure

    run info_binary_exists "current-shell-only-tool"
    assert_failure

    cat > "$ACFS_BIN_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
echo "target-local-tool"
EOF
    chmod +x "$ACFS_BIN_DIR/current-shell-only-tool"

    run info_binary_path "current-shell-only-tool"
    assert_success
    assert_output "$ACFS_BIN_DIR/current-shell-only-tool"

    run info_binary_exists "current-shell-only-tool"
    assert_success
}

@test "update.sh: ensure_path dedupes primary bin and restores system PATH when empty" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"
    local test_home="$BATS_TEST_TMPDIR/update-home"
    local expected_path=""
    mkdir -p "$test_home/.local/bin" "$test_home/.acfs/bin" "$test_home/google-cloud-sdk/bin"

    run env -u TARGET_HOME -u ACFS_BIN_DIR HOME="$test_home" PATH="/usr/bin:/bin" bash -c 'source "$1"; ACFS_BIN_DIR=""; PATH=""; ensure_path; printf "%s\n" "$PATH"' _ "$update"
    assert_success

    expected_path="$test_home/.local/bin:$test_home/.acfs/bin:$test_home/google-cloud-sdk/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
    [ "$output" = "$expected_path" ]
}

@test "update.sh: ensure_path ignores relative ACFS_BIN_DIR when PATH is empty" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"
    local test_home="$BATS_TEST_TMPDIR/update-home-relative"
    local cwd="$BATS_TEST_TMPDIR/update-relative-cwd"
    local expected_path=""
    mkdir -p "$test_home/.local/bin" "$test_home/.acfs/bin" "$test_home/google-cloud-sdk/bin" "$cwd/relative/bin"

    run env -u TARGET_HOME -u ACFS_BIN_DIR HOME="$test_home" PATH="/usr/bin:/bin" bash -c 'cd "$3"; source "$1"; ACFS_BIN_DIR="relative/bin"; PATH=""; ensure_path; printf "%s\n" "$PATH"' _ "$update" unused "$cwd"
    assert_success

    expected_path="$test_home/.local/bin:$test_home/.acfs/bin:$test_home/google-cloud-sdk/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
    [ "$output" = "$expected_path" ]
}

@test "doctor.sh: defaults ACFS_SYSTEM_STATE_FILE to system state path" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local test_home

    test_home="$(create_temp_dir)"
    mkdir -p "$test_home"

    unset TARGET_USER TARGET_HOME ACFS_HOME ACFS_STATE_FILE ACFS_SYSTEM_STATE_FILE ACFS_BIN_DIR
    export HOME="$test_home"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_sanitize_abs_nonroot_path()/,/^}$/p' "$doctor_lib")"
    eval "$(sed -n '/^_acfs_doctor_assign_abs_nonroot_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_system_binary_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_resolve_current_user()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_getent_passwd_entry()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_passwd_home_from_entry()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_resolve_current_home()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_current_home="\$(_acfs_doctor_resolve_current_home/,/^export TARGET_HOME ACFS_HOME ACFS_STATE_FILE ACFS_SYSTEM_STATE_FILE ACFS_BIN_DIR$/p' "$doctor_lib")"

    [[ "$ACFS_SYSTEM_STATE_FILE" == "/var/lib/acfs/state.json" ]]
}

@test "doctor.sh: Vault config check requires active VAULT_ADDR assignment" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local test_home
    local zshrc_local

    doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    test_home="$(create_temp_dir)"
    zshrc_local="$test_home/.zshrc.local"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_shell_has_active_assignment()/,/^}$/p' "$doctor_lib")"

    cat > "$zshrc_local" <<'EOF'
# export VAULT_ADDR="https://vault.example"
alias keep_me="true"
EOF
    run _acfs_doctor_shell_has_active_assignment "$zshrc_local" "VAULT_ADDR"
    assert_failure

    cat > "$zshrc_local" <<'EOF'
export VAULT_ADDR=""
EOF
    run _acfs_doctor_shell_has_active_assignment "$zshrc_local" "VAULT_ADDR"
    assert_failure

    cat > "$zshrc_local" <<'EOF'
  export VAULT_ADDR="https://vault.example"
EOF
    run _acfs_doctor_shell_has_active_assignment "$zshrc_local" "VAULT_ADDR"
    assert_success
}

@test "shell auth helpers reject placeholder tokens" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local auth_file="$BATS_TEST_TMPDIR/auth.json"
    local env_file="$BATS_TEST_TMPDIR/auth.env"

    cat > "$auth_file" <<'JSON'
{
  "token": "your-token-here",
  "accessToken": "your_token_here"
}
JSON

    # shellcheck disable=SC1090
    eval "$(sed -n '/^normalize_config_value()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^is_placeholder_secret()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^has_usable_secret()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^json_file_has_usable_jq_value()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^json_file_has_usable_string_key()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^strip_shell_inline_comment()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^read_configured_var_from_file()/,/^}$/p' "$doctor_lib")"

    run has_usable_secret "your-token-here"
    assert_failure
    run json_file_has_usable_string_key "$auth_file" "token" "accessToken"
    assert_failure
    if command -v jq >/dev/null 2>&1; then
        run json_file_has_usable_jq_value "$auth_file" '[.token, .accessToken] | .[]? | strings'
        assert_failure
    fi
    run has_usable_secret "your-gemini-api-key"
    assert_failure

    cat > "$env_file" <<'EOF'
GEMINI_API_KEY="YOUR_GEMINI_API_KEY" # replace me
EOF
    run read_configured_var_from_file "GEMINI_API_KEY" "$env_file"
    assert_success
    assert_output "YOUR_GEMINI_API_KEY"
    local configured_value="$output"
    run has_usable_secret "$configured_value"
    assert_failure

    cat > "$env_file" <<'EOF'
GEMINI_API_KEY=real#hash
EOF
    run read_configured_var_from_file "GEMINI_API_KEY" "$env_file"
    assert_success
    assert_output "real#hash"

    cat > "$auth_file" <<'JSON'
{
  "token": "real-token"
}
JSON
    run json_file_has_usable_string_key "$auth_file" "token"
    assert_success

    # shellcheck disable=SC1090
    eval "$(sed -n '/^services_setup_normalize_config_value()/,/^}$/p' "$services_setup")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^services_setup_is_placeholder_secret()/,/^}$/p' "$services_setup")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^services_setup_has_usable_secret()/,/^}$/p' "$services_setup")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^json_file_has_usable_string_key()/,/^}$/p' "$services_setup")"

    run services_setup_has_usable_secret "your_vercel_token"
    assert_failure
    run json_file_has_usable_string_key "$auth_file" "token"
    assert_success
}

@test "doctor.sh cloud auth checks scan fallback files after placeholders" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local test_auth_home="$BATS_TEST_TMPDIR/auth-home"
    local supabase_primary="$test_auth_home/.supabase/access-token"
    local supabase_fallback="$test_auth_home/.config/supabase/access-token"
    local vercel_primary="$test_auth_home/.config/vercel/auth.json"
    local vercel_fallback="$test_auth_home/.vercel/auth.json"

    mkdir -p "$(dirname "$supabase_primary")" "$(dirname "$supabase_fallback")" \
        "$(dirname "$vercel_primary")" "$(dirname "$vercel_fallback")"
    printf '%s\n' 'your_supabase_access_token' > "$supabase_primary"
    printf '%s\n' 'real-supabase-credential' > "$supabase_fallback"
    printf '%s\n' '{"token":"your_vercel_token"}' > "$vercel_primary"
    printf '%s\n' '{"token":"real-vercel-credential"}' > "$vercel_fallback"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^normalize_config_value()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^is_placeholder_secret()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^has_usable_secret()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^json_file_has_usable_jq_value()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^json_file_has_usable_string_key()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^check_supabase_auth()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^check_vercel_auth()/,/^}$/p' "$doctor_lib")"

    doctor_runtime_home() { printf '%s\n' "$test_auth_home"; }
    doctor_binary_path() {
        case "${1:-}" in
            supabase|vercel) printf '/bin/true\n' ;;
            *) return 1 ;;
        esac
    }
    default_auth_config_files() { return 0; }
    get_configured_secret() { return 1; }
    get_cached_result() { return 1; }
    cache_result() { :; }
    run_with_timeout() { return 1; }
    check() { printf '%s=%s:%s\n' "$1" "$3" "$4"; }
    DEEP_CHECK_TIMEOUT=1

    run check_supabase_auth
    assert_success
    assert_output --partial "deep.cloud.supabase_auth=pass:access-token file present"

    run check_vercel_auth
    assert_success
    assert_output --partial "deep.cloud.vercel_auth=pass:auth file present"
}

@test "doctor.sh: Claude hook status requires real hook command entries" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local settings_file
    local pattern

    command -v jq >/dev/null 2>&1 || skip "jq required for Claude settings parsing"

    settings_file="$BATS_TEST_TMPDIR/claude-settings.json"
    pattern='(^|[[:space:]/])dcg([[:space:]]|$)'

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_claude_settings_has_command_hook()/,/^}$/p' "$doctor_lib")"

    cat > "$settings_file" <<'EOF'
{
  "notes": "dcg should be installed",
  "hooks": {
    "PreToolUse": []
  }
}
EOF
    run _acfs_doctor_claude_settings_has_command_hook "$settings_file" "$pattern"
    assert_failure

    cat > "$settings_file" <<'EOF'
{
  "hooks": {
    "PreToolUse": [
      {
        "type": "command",
        "command": "dcg guard --source claude"
      }
    ]
  }
}
EOF
    run _acfs_doctor_claude_settings_has_command_hook "$settings_file" "$pattern"
    assert_success

    cat > "$settings_file" <<'EOF'
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "/home/ubuntu/.local/bin/dcg guard --source claude"
          }
        ]
      }
    ]
  }
}
EOF
    run _acfs_doctor_claude_settings_has_command_hook "$settings_file" "$pattern"
    assert_success
}

@test "stack hook checks do not accept raw settings text matches" {
    grep -q "_stack_claude_settings_has_command_hook()" "$PROJECT_ROOT/scripts/lib/stack.sh"
    grep -q "claude_settings_has_command_hook()" "$PROJECT_ROOT/scripts/services-setup.sh"

    run grep -q 'grep -q "claude-post-compact-reminder"' "$PROJECT_ROOT/scripts/lib/stack.sh"
    assert_failure

    run grep -q 'grep -q "dcg"' "$PROJECT_ROOT/scripts/services-setup.sh"
    assert_failure

    run grep -q 'grep -q "dcg" "\$settings"' "$PROJECT_ROOT/scripts/generated/install_stack.sh"
    assert_failure

    run grep -q 'grep -q "claude-post-compact-reminder" "\$settings"' "$PROJECT_ROOT/scripts/generated/install_stack.sh"
    assert_failure
}

@test "stack hook parsers use trusted jq resolver" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local generated_stack="$PROJECT_ROOT/scripts/generated/install_stack.sh"
    local settings_file
    local fake_bin
    local marker
    local system_jq=""
    local candidate

    for candidate in /usr/bin/jq /bin/jq /usr/local/bin/jq /usr/local/sbin/jq /usr/sbin/jq /sbin/jq; do
        if [[ -x "$candidate" ]]; then
            system_jq="$candidate"
            break
        fi
    done
    [[ -n "$system_jq" ]] || skip "system jq required for hook parser trust test"

    run grep -F 'command -v jq >/dev/null 2>&1 || return 1' "$stack_lib" "$services_setup" "$generated_stack"
    assert_failure
    run grep -F 'jq -e --arg pattern' "$stack_lib" "$services_setup" "$generated_stack"
    assert_failure

    settings_file="$BATS_TEST_TMPDIR/claude-settings.json"
    fake_bin="$BATS_TEST_TMPDIR/fake-jq-bin"
    marker="$BATS_TEST_TMPDIR/fake-jq-used"
    mkdir -p "$fake_bin"
    cat > "$fake_bin/jq" <<EOF
#!/usr/bin/env bash
: > "$marker"
exit 0
EOF
    chmod +x "$fake_bin/jq"
    cat > "$settings_file" <<'EOF'
{
  "notes": "dcg appears only in non-hook text",
  "hooks": {
    "PreToolUse": []
  }
}
EOF

    run env PATH="$fake_bin:/usr/bin:/bin" bash -s -- "$stack_lib" "$services_setup" "$settings_file" "$marker" <<'EOF_HOOK_PARSERS_TRUSTED_JQ'
stack_lib="$1"
services_setup="$2"
settings_file="$3"
marker="$4"
pattern='(^|[[:space:]/])dcg([[:space:]]|$)'

# shellcheck source=/dev/null
source "$stack_lib"
# shellcheck source=/dev/null
source "$services_setup"
set -euo pipefail
! _stack_claude_settings_has_command_hook "$settings_file" "$pattern"
! claude_settings_has_command_hook "$settings_file" "$pattern"
[[ ! -e "$marker" ]]
EOF_HOOK_PARSERS_TRUSTED_JQ
    assert_success
}

@test "services-setup DCG hook cleanup ignores PATH-poisoned core helpers" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local target_home
    local settings_file
    local fake_bin
    local marker
    local system_jq=""
    local candidate
    local helper

    for candidate in /usr/bin/jq /bin/jq /usr/local/bin/jq /usr/local/sbin/jq /usr/sbin/jq /sbin/jq; do
        if [[ -x "$candidate" ]]; then
            system_jq="$candidate"
            break
        fi
    done
    [[ -n "$system_jq" ]] || skip "system jq required for DCG cleanup trust test"

    target_home="$BATS_TEST_TMPDIR/services-setup-dcg-home"
    settings_file="$target_home/.claude/settings.json"
    fake_bin="$BATS_TEST_TMPDIR/services-setup-poison-bin"
    marker="$BATS_TEST_TMPDIR/services-setup-poison-used"
    mkdir -p "$target_home/.claude" "$target_home/.local/bin" "$fake_bin"

    for helper in dirname mktemp tee mv rm; do
        cat > "$fake_bin/$helper" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$helper" > "$marker"
exit 99
EOF
        chmod +x "$fake_bin/$helper"
    done

    cat > "$settings_file" <<'EOF'
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "dcg guard --source claude"
          },
          {
            "type": "command",
            "command": "echo keep"
          }
        ]
      }
    ]
  }
}
EOF

    run env PATH="$fake_bin:/usr/bin:/bin" bash -s -- \
        "$services_setup" "$target_home" "$settings_file" "$marker" "$system_jq" <<'EOF_DCG_CLEANUP_TRUSTED_HELPERS'
set -euo pipefail

services_setup="$1"
target_home="$2"
settings_file="$3"
marker="$4"
system_jq="$5"

# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_valid_target_user()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_validate_target_user()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_getent_passwd_entry()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_validate_bin_dir_for_home()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_resolve_current_user()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^run_as_user()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^remove_dcg_hook_from_settings()/,/^}$/p' "$services_setup")"

log_error() {
    printf '%s\n' "$*" >&2
}
gum_warn() {
    printf '%s\n' "$*" >&2
}
gum_detail() {
    printf '%s\n' "$*" >&2
}

cat() {
    printf '%s\n' "cat" > "$marker"
    return 99
}
dirname() {
    printf '%s\n' "dirname" > "$marker"
    return 99
}
rm() {
    printf '%s\n' "rm" > "$marker"
    return 99
}

export TARGET_USER
TARGET_USER="$(id -un)"
export TARGET_HOME="$target_home"
export HOME="$target_home"
export ACFS_BIN_DIR="$target_home/.local/bin"

remove_dcg_hook_from_settings "$settings_file"
[[ ! -e "$marker" ]]
"$system_jq" -e '(.hooks.PreToolUse | length == 1) and (.hooks.PreToolUse[0].hooks | length == 1) and (.hooks.PreToolUse[0].hooks[0].command == "echo keep")' "$settings_file" >/dev/null
EOF_DCG_CLEANUP_TRUSTED_HELPERS
    assert_success
}

@test "services-setup DCG pack config ignores PATH-poisoned core helpers" {
    local services_setup="$PROJECT_ROOT/scripts/services-setup.sh"
    local target_home
    local fake_bin
    local marker
    local helper

    target_home="$BATS_TEST_TMPDIR/services-setup-dcg-config-home"
    fake_bin="$BATS_TEST_TMPDIR/services-setup-dcg-config-poison-bin"
    marker="$BATS_TEST_TMPDIR/services-setup-dcg-config-poison-used"
    mkdir -p "$target_home/.local/bin" "$fake_bin"

    cat > "$target_home/.local/bin/dcg" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$target_home/.local/bin/dcg"

    for helper in mkdir tee; do
        cat > "$fake_bin/$helper" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$helper" > "$marker"
exit 99
EOF
        chmod +x "$fake_bin/$helper"
    done

    run env PATH="$fake_bin:/usr/bin:/bin" bash -s -- \
        "$services_setup" "$target_home" "$marker" "$PROJECT_ROOT/scripts/lib" <<'EOF_DCG_CONFIG_TRUSTED_HELPERS'
set -euo pipefail

services_setup="$1"
target_home="$2"
marker="$3"
ACFS_LIB_DIR="$4"
ACFS_HOME="$target_home/.acfs"
ACFS_SYSTEM_STATE_FILE="$target_home/no-system-checkpoint"
unset ACFS_STATE_FILE

# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_sanitize_abs_nonroot_path()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_valid_target_user()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_validate_target_user()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_system_binary_path()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_getent_passwd_entry()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_validate_bin_dir_for_home()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_resolve_current_user()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^run_as_user()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_load_module_selection()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_service_module()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_service_is_selected()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^services_setup_require_selected_service()/,/^}$/p' "$services_setup")"
# shellcheck disable=SC1090
eval "$(sed -n '/^configure_dcg()/,/^}$/p' "$services_setup")"

log_error() {
    printf '%s\n' "$*" >&2
}
gum_box() {
    :
}
gum_confirm() {
    return 0
}
gum_detail() {
    printf '%s\n' "$*" >&2
}
gum_error() {
    printf '%s\n' "$*" >&2
}
gum_success() {
    printf '%s\n' "$*" >&2
}
gum_warn() {
    printf '%s\n' "$*" >&2
}

cleanup_stale_dcg_hook() {
    :
}
dcg_hook_registered() {
    return 1
}
find_user_bin() {
    case "${1:-}" in
        dcg) printf '%s\n' "$target_home/.local/bin/dcg" ;;
        *) return 1 ;;
    esac
}
select_dcg_packs() {
    printf '%s\n' "database cloud"
}
user_command_exists() {
    return 1
}

export TARGET_USER
TARGET_USER="$(id -un)"
export TARGET_HOME="$target_home"
export HOME="$target_home"
export ACFS_BIN_DIR="$target_home/.local/bin"
export SERVICES_SETUP_NONINTERACTIVE="false"

configure_dcg
[[ ! -e "$marker" ]]
grep -F '    "database",' "$target_home/.config/dcg/config.toml" >/dev/null
grep -F '    "cloud",' "$target_home/.config/dcg/config.toml" >/dev/null
EOF_DCG_CONFIG_TRUSTED_HELPERS
    assert_success
}

@test "legacy stack RCH installer keeps daemon and fleet setup active" {
    run grep -F '_stack_run_installer "$tool" --easy-mode' "$PROJECT_ROOT/scripts/lib/stack.sh"
    assert_success
}

@test "stack FrankenSearch release resolution ignores shell function curl" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"
    local curl_marker="${BATS_TEST_TMPDIR}/stack-curl-poison.marker"

    # shellcheck disable=SC1090
    source "$stack_lib"

    unset ACFS_FSFS_VERSION
    log_detail() { :; }
    curl() {
        : > "$curl_marker"
        return 42
    }
    _stack_system_curl() {
        case "$*" in
            *"releases?per_page=10"*)
                printf '%s\n' \
                    '    "tag_name": "v1.2.5",' \
                    '    "tag_name": "v1.2.4",'
                ;;
            *"v1.2.5"*.sha256*)
                return 22
                ;;
            *"v1.2.4"*.sha256*)
                printf '%s  %s\n' \
                    "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef" \
                    "fsfs-lite-1.2.4-x86_64-unknown-linux-musl.tar.xz"
                ;;
            *"releases/latest"*)
                printf '%s\n' "https://github.com/Dicklesworthstone/frankensearch/releases/tag/v1.2.5"
                ;;
            *)
                return 1
                ;;
        esac
    }

    run _stack_resolve_fsfs_artifact_contract "x86_64-unknown-linux-musl"

    assert_success
    assert_output --partial "v1.2.4"
    assert_output --partial "https://github.com/Dicklesworthstone/frankensearch/releases/download/v1.2.4/fsfs-lite-1.2.4-x86_64-unknown-linux-musl.tar.xz"
    assert_output --partial "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
    [[ ! -e "$curl_marker" ]]
}

@test "stack fsfs Linux lite artifacts skip semantic model provisioning" {
    # shellcheck disable=SC1090
    source "$PROJECT_ROOT/scripts/lib/stack.sh"
    export ACFS_FSFS_VERSION=v1.13.0
    local test_fsfs_arch target
    local test_fsfs_checksum="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
    uname() {
        case "$1" in
            -s) printf '%s\n' Linux ;;
            -m) printf '%s\n' "$test_fsfs_arch" ;;
            *) return 1 ;;
        esac
    }
    _stack_system_curl() { printf '%s  fsfs.tar.xz\n' "$test_fsfs_checksum"; }
    log_detail() { printf '%s\n' "$*"; }

    # Match upstream's profile contract: the artifact URL never enables lite
    # mode, and attempting to provision models with a lite binary fails.
    cat > "$HOME/fsfs-installer-fixture.sh" <<'EOF_FSFS_LITE'
#!/usr/bin/env bash
set -euo pipefail
printf 'arg=%s\n' "$@"
lite=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --lite) lite=1; shift ;;
        --version|--artifact-url|--checksum|--dest) shift 2 ;;
        *) shift ;;
    esac
done
if [[ "$lite" -eq 0 ]]; then
    : > "$HOME/model-provisioning-attempt"
    printf '%s\n' 'lite fsfs cannot load the requested semantic models' >&2
    exit 17
fi
EOF_FSFS_LITE
    _stack_run_verified_installer() {
        [[ "$1" == fsfs ]] || return 2
        shift
        /bin/bash "$HOME/fsfs-installer-fixture.sh" "$@"
    }

    for test_fsfs_arch in x86_64 amd64 aarch64 arm64; do
        case "$test_fsfs_arch" in
            x86_64|amd64) target=x86_64-unknown-linux-musl ;;
            aarch64|arm64) target=aarch64-unknown-linux-musl ;;
        esac
        run _stack_run_fsfs_installer --easy-mode --verify --dest "$HOME/custom fsfs bin"

        assert_success
        assert_output --partial $'arg=--easy-mode\narg=--verify\narg=--dest\n'"arg=$HOME/custom fsfs bin"
        assert_output --partial $'arg=--lite\narg=--version\narg=v1.13.0'
        assert_output --partial "arg=https://github.com/Dicklesworthstone/frankensearch/releases/download/v1.13.0/fsfs-lite-1.13.0-${target}.tar.xz"
        assert_output --partial $'arg=--checksum\n'"arg=$test_fsfs_checksum"
        assert_output --partial "keyword-only search (--lite)"
        refute_output --partial "arg=--from-source"
        [[ ! -e "$HOME/model-provisioning-attempt" ]]
    done
}

@test "stack fsfs non-Linux path preserves installer arguments without selecting lite" {
    # shellcheck disable=SC1090
    source "$PROJECT_ROOT/scripts/lib/stack.sh"
    uname() { printf '%s\n' Darwin; }
    _stack_fsfs_linux_target_triple() { echo UNEXPECTED_TARGET_RESOLUTION; return 1; }
    _stack_resolve_fsfs_artifact_contract() { echo UNEXPECTED_RELEASE_RESOLUTION; return 1; }
    _stack_run_verified_installer() { printf 'arg=%s\n' "$@"; }

    run _stack_run_fsfs_installer --easy-mode --verify --dest "$HOME/custom fsfs bin"

    assert_success
    assert_output $'arg=fsfs\narg=--easy-mode\narg=--verify\narg=--dest\n'"arg=$HOME/custom fsfs bin"
}

@test "stack fsfs missing or invalid artifact checksum refuses installer execution" {
    # shellcheck disable=SC1090
    source "$PROJECT_ROOT/scripts/lib/stack.sh"
    export ACFS_FSFS_VERSION=v1.13.0
    local test_fsfs_checksum
    uname() { case "$1" in -s) echo Linux ;; -m) echo x86_64 ;; esac; }
    _stack_system_curl() { printf '%s\n' "$test_fsfs_checksum"; }
    log_warn() { printf '%s\n' "$*"; }
    log_detail() { :; }
    _stack_run_verified_installer() { : > "$HOME/unexpected-fsfs-installer"; }

    for test_fsfs_checksum in "" not-a-sha256; do
        run _stack_run_fsfs_installer --easy-mode

        assert_failure
        assert_output --partial "Unable to resolve a FrankenSearch lite artifact with a checksum"
        [[ ! -e "$HOME/unexpected-fsfs-installer" ]]
    done
}

@test "stack fsfs unsupported Linux architecture refuses resolution and installer execution" {
    # shellcheck disable=SC1090
    source "$PROJECT_ROOT/scripts/lib/stack.sh"
    uname() { case "$1" in -s) echo Linux ;; -m) echo riscv64 ;; esac; }
    _stack_system_curl() { : > "$HOME/unexpected-fsfs-network"; }
    _stack_run_verified_installer() { : > "$HOME/unexpected-fsfs-installer"; }
    log_warn() { printf '%s\n' "$*"; }

    run _stack_run_fsfs_installer --easy-mode

    assert_failure
    assert_output --partial "FrankenSearch Linux binary artifact unavailable for this architecture"
    [[ ! -e "$HOME/unexpected-fsfs-network" ]]
    [[ ! -e "$HOME/unexpected-fsfs-installer" ]]
}

@test "stack Agent Mail wait uses absolute system curl and the shared bounded probe" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"
    local curl_marker="${BATS_TEST_TMPDIR}/stack-agent-mail-curl-poison.marker"
    local system_curl="${BATS_TEST_TMPDIR}/stack-agent-mail-system-curl"
    export ACFS_TEST_SYSTEM_CURL_MARKER="${BATS_TEST_TMPDIR}/stack-agent-mail-system-curl.marker"

    # shellcheck disable=SC1090
    source "$stack_lib"

    _stack_curl() {
        : > "$curl_marker"
        return 42
    }
    cat > "$system_curl" <<'CURL_EOF'
#!/usr/bin/env bash
printf '%s\n' "${@: -1}" >> "$ACFS_TEST_SYSTEM_CURL_MARKER"
case "${@: -1}" in
    */health/liveness|*/healthz) exit 0 ;;
    */health/readiness|*/health) printf '%s\n' '{"status":"ready"}' ;;
    *) exit 1 ;;
esac
CURL_EOF
    chmod +x "$system_curl"
    _stack_system_binary_path() {
        [[ "$1" == curl ]] || return 1
        printf '%s\n' "$system_curl"
    }

    run _stack_wait_for_agent_mail_health

    assert_success
    [[ ! -e "$curl_marker" ]]
    run cat "$ACFS_TEST_SYSTEM_CURL_MARKER"
    assert_output --partial "/health/liveness"
    assert_output --partial "/health/readiness"
    # Loading the service helper must not pollute the updater's shell.
    ! declare -F acfs_agent_mail_health_probe >/dev/null
}

@test "stack Agent Mail target shell snippets use a local curl wrapper" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"

    run grep -F 'stack_service_curl() {' "$stack_lib"
    assert_success

    run grep -nE '(^|[[:space:]])curl -fsS --max-time (5|10) http://127\.0\.0\.1:8765/health' "$stack_lib"
    assert_failure

    run grep -nE '(^|[[:space:]])_stack_curl -fsS --max-time (5|10) http://127\.0\.0\.1:8765/health' "$stack_lib"
    assert_failure
}

@test "Agent Mail installer health checks do not use bare curl" {
    local installer="$PROJECT_ROOT/install.sh"
    local manifest="$PROJECT_ROOT/acfs.manifest.yaml"
    local generated_stack="$PROJECT_ROOT/scripts/generated/install_stack.sh"

    run grep -F 'agent_mail_service_curl() {' "$installer"
    assert_success

    run grep -F 'agent_mail_service_curl() {' "$manifest"
    assert_success

    run grep -F 'agent_mail_service_curl() {' "$generated_stack"
    assert_success

    run grep -nE '(^|[[:space:]])curl -fsS --max-time (5|10) http://127\.0\.0\.1:8765/health' "$installer" "$manifest" "$generated_stack"
    assert_failure
}

@test "smoke Agent Mail health check uses system curl helper" {
    local smoke_lib="$PROJECT_ROOT/scripts/lib/smoke_test.sh"

    run grep -F '_smoke_system_curl() {' "$smoke_lib"
    assert_success

    run grep -F '_smoke_system_binary_path curl' "$smoke_lib"
    assert_success

    run grep -nE '(^|[[:space:]])curl -fsS --max-time 5 http://127\.0\.0\.1:8765/health' "$smoke_lib"
    assert_failure
}

@test "doctor Agent Mail health checks use system curl helper" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor_fix.sh"

    run grep -F 'doctor_fix_system_curl() {' "$doctor_lib"
    assert_success

    run grep -F 'doctor_fix_system_binary_path curl' "$doctor_lib"
    assert_success

    run grep -nE '(^|[[:space:]])doctor_fix_curl -fsS --max-time 5 http://127\.0\.0\.1:8765/health' "$doctor_lib"
    assert_failure
}

@test "status update check uses system curl helper" {
    local status_lib="$PROJECT_ROOT/scripts/lib/status.sh"

    run grep -F '_status_system_curl() {' "$status_lib"
    assert_success

    run grep -F '_status_system_binary_path curl' "$status_lib"
    assert_success

    run grep -F '_status_system_curl -fsSL --connect-timeout 2 --max-time 5' "$status_lib"
    assert_success

    run grep -nE '(^|[[:space:]])timeout 5 curl -fsSL' "$status_lib"
    assert_failure

    run grep -nE '(^|[[:space:]])curl[[:space:]]+-fsSL' "$status_lib"
    assert_failure
}

@test "stack verified installer command quotes inline env assignment values" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_stack_run_verified_installer_with_env()/,/^}$/p' "$stack_lib")"

    declare -gA KNOWN_INSTALLERS=([test_tool]="https://example.test/install.sh")
    _stack_require_security() { return 0; }
    get_checksum() { printf '%s\n' "abc123"; }
    log_warn() { printf '%s\n' "$*" >&2; }
    _stack_run_as_user() { printf '%s\n' "$1"; }
    STACK_SCRIPT_DIR="/tmp/acfs stack's dir"

    run _stack_run_verified_installer_with_env "test_tool" "TEST_ENV=ok;touch /tmp/acfs-pwned" "--flag"
    assert_success
    assert_output --partial "TEST_ENV=ok\\;touch\\ /tmp/acfs-pwned"
    refute_output --partial "TEST_ENV=ok;touch /tmp/acfs-pwned"
    assert_output --partial "source /tmp/acfs\\ stack\\'s\\ dir/security.sh; "
    # The verified bytes are staged and run from a file (ea1489f5), never piped.
    assert_output --partial "fetch_and_run_with_runner bash https://example.test/install.sh abc123 test_tool --flag"
    refute_output --partial "| bash"

    run _stack_run_verified_installer_with_env "test_tool" $'FIRST_ENV=one\nSECOND_ENV=two words' "--flag"
    assert_success
    assert_output --partial "FIRST_ENV=one SECOND_ENV=two\\ words fetch_and_run_with_runner bash"
}

@test "stack verified installer runs only with the recorded checksum" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"
    local security_dir="$BATS_TEST_TMPDIR/stack-security"
    local installer="$BATS_TEST_TMPDIR/installer.sh"
    local recorded="" ran="$BATS_TEST_TMPDIR/installer-ran"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_stack_run_verified_installer_with_env()/,/^}$/p' "$stack_lib")"

    # The real verifier; only its two network calls are replaced.
    mkdir -p "$security_dir"
    printf 'printf "%%s" "$*" > %q\n' "$ran" > "$installer"
    cat > "$security_dir/security.sh" <<SECURITY
source "$PROJECT_ROOT/scripts/lib/security.sh"
acfs_download_to_file() { command cp "$installer" "\$2"; }
acfs_refresh_loaded_checksums_from_remote() { return 1; }
SECURITY

    declare -gA KNOWN_INSTALLERS=([test_tool]="https://example.test/install.sh")
    _stack_require_security() { return 0; }
    get_checksum() { printf '%s\n' "$recorded"; }
    log_warn() { printf '%s\n' "$*" >&2; }
    _stack_run_as_user() { bash -c "$1"; }
    STACK_SCRIPT_DIR="$security_dir"

    recorded="0000000000000000000000000000000000000000000000000000000000000000"
    run _stack_run_verified_installer_with_env "test_tool" "" "--flag"
    assert_failure
    assert_output --partial "Checksum mismatch"
    [[ ! -e "$ran" ]]

    recorded="$(sha256sum "$installer" | cut -d' ' -f1)"
    run _stack_run_verified_installer_with_env "test_tool" "" "--flag"
    assert_success
    [[ "$(cat "$ran")" == "--flag" ]]
}

@test "stack Agent Mail unit escapes dynamic systemd values" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"

    run grep -F 'systemd_unit_path_escape() {' "$stack_lib"
    assert_success

    run grep -F 'value="${value//%/%%}"' "$stack_lib"
    assert_success

    run grep -F 'value="${value//\$/\$\$}"' "$stack_lib"
    assert_success

    run grep -Fx 'WorkingDirectory=$storage_root' "$stack_lib"
    assert_failure

    run grep -Fx 'WorkingDirectory=$storage_root_unit' "$stack_lib"
    assert_success

    run grep -Fx 'Environment=STORAGE_ROOT=$storage_root' "$stack_lib"
    assert_failure

    run grep -Fx 'Environment=$storage_root_env' "$stack_lib"
    assert_success

    run grep -F 'ExecStart=$am_bin serve-http' "$stack_lib"
    assert_failure

    run grep -F 'ExecStart=${am_bin_exec} serve-http' "$stack_lib"
    assert_success

    run grep -F 'ExecStartPre=${am_bin_exec} migrate' "$stack_lib"
    assert_failure

    # Only the comment explaining the ban may name --takeover; code must not use it.
    run bash -c 'grep -v "^[[:space:]]*#" "$1" | grep -F -- "--takeover"' _ "$stack_lib"
    assert_failure
}

@test "install.sh Agent Mail unit escapes dynamic systemd values" {
    local installer="$PROJECT_ROOT/install.sh"

    run grep -F 'systemd_unit_path_escape() {' "$installer"
    assert_success

    run grep -F 'value="${value//%/%%}"' "$installer"
    assert_success

    run grep -F 'value="${value//\$/\$\$}"' "$installer"
    assert_success

    run grep -Fx 'WorkingDirectory=$storage_root' "$installer"
    assert_failure

    run grep -Fx 'WorkingDirectory=$storage_root_unit' "$installer"
    assert_success

    run grep -Fx 'Environment=STORAGE_ROOT=$storage_root' "$installer"
    assert_failure

    run grep -Fx 'Environment=$storage_root_env' "$installer"
    assert_success

    run grep -F 'ExecStart=$am_bin serve-http' "$installer"
    assert_failure

    run grep -F 'ExecStart=${am_bin_exec} serve-http' "$installer"
    assert_success

    run grep -F 'ExecStartPre=${am_bin_exec} migrate' "$installer"
    assert_failure
}

@test "stack Agent Mail service migrates fallback runtime to managed service" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"

    run grep -F 'agent_mail_endpoint_ready() {' "$stack_lib"
    assert_success

    run grep -F 'if agent_mail_endpoint_ready && ! systemctl --user is-active --quiet agent-mail.service >/dev/null 2>&1; then' "$stack_lib"
    assert_failure

    # The removed healthy-external-runtime branch reset the failed unit and
    # skipped the restart. reset-failed is legitimate only inside
    # clear_runtime_mask (GH #328), after the runtime mask has been removed.
    run bash -c 'grep -c -F "systemctl --user reset-failed agent-mail.service >/dev/null 2>&1 || true" "$1"' _ "$stack_lib"
    assert_output "1"
    run bash -c 'sed -n "/^clear_runtime_mask() {$/,/^}$/p" "$1" | grep -c -F "systemctl --user reset-failed agent-mail.service >/dev/null 2>&1 || true"' _ "$stack_lib"
    assert_output "1"

    run grep -F 'healthy existing runtime detected; skipping managed service restart' "$stack_lib"
    assert_failure

    run grep -F 'stop_agent_mail_fallback' "$stack_lib"
    assert_success

    run grep -F 'stop_agent_mail_fallback || exit 1' "$stack_lib"
    assert_success

    run grep -F 'systemctl --user show agent-mail.service -p MainPID --value' "$stack_lib"
    assert_success

    run grep -F '[[ "$victim_pid" =~ ^[1-9][0-9]*$ ]] || return 0' "$stack_lib"
    assert_success

    run grep -F '[[ "$victim_args" =~ (^|[[:space:]])serve-http([[:space:]]|$) ]] || return 1' "$stack_lib"
    assert_success

    run grep -F '[[ "$victim_args" =~ (^|[[:space:]])--port(=|[[:space:]]+)8765([[:space:]]|$) ]] || return 1' "$stack_lib"
    assert_success

    run grep -F 'kill -9 "$victim_pid"' "$stack_lib"
    assert_failure

    run grep -F 'systemctl --user restart agent-mail.service' "$stack_lib"
    assert_success
}

# The fixture installer publishes no command, and the updater rejects such an
# install. test_update_pin_failures.py covers that check; these tests cover how
# the installer is staged and started.
_skip_post_install_verification() {
    # shellcheck disable=SC2329  # the updater calls it
    update_verify_tool_or_rollback() { return 0; }
}

# Inspect the real interpreter prefix rather than pretending the target runner
# receives bare bash. A missing deadline or an untrusted interpreter must fail
# these mocks before they accept an environment or a staged installer path.
_assert_update_verified_installer_runner() {
    [[ $# -ge 5 ]] || return 1
    [[ "$1" == "$(update_system_binary_path timeout)" ]] || return 1
    [[ "$2" == --signal=KILL ]] || return 1
    [[ "$3" == "${UPDATE_CMD_TIMEOUT:-1800}" && "$3" =~ ^[1-9][0-9]*$ ]] || return 1
    [[ "$4" == "$(update_system_binary_path bash)" ]] || return 1
    [[ -f "$5" && -r "$5" && ! -L "$5" ]]
}

@test "update verified installer env assignment values are argv-safe data" {
    source_lib "security"
    _skip_post_install_verification
    declare -gA KNOWN_INSTALLERS=([test_tool]="https://example.test/install.sh")
    UPDATE_CMD_TIMEOUT=17

    update_require_security() { return 0; }
    # A well-formed digest: the updater refuses anything but 64 hex chars.
    get_checksum() { printf '%s\n' "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_run_in_target_context() {
        local env_assignment="$1"
        shift
        if [[ "$1" != "$(update_system_binary_path timeout)" ]]; then
            "$@"
            return $?
        fi
        _assert_update_verified_installer_runner "$@" || return 1
        printf 'env=%s\n' "$env_assignment"
        printf 'timeout=%s\n' "$1"
        printf 'deadline=%s\n' "$3"
        printf 'interpreter=%s\n' "$4"
        shift 4
        printf 'script=%s\n' "$1"
        printf 'arg=%s\n' "$2"
    }

    run update_run_verified_installer_with_env "test_tool" "TEST_ENV=ok; touch /tmp/acfs pwned" "--flag"
    assert_success
    assert_output --partial "env=TEST_ENV=ok; touch /tmp/acfs pwned"
    assert_output --partial "timeout=$(update_system_binary_path timeout)"
    assert_output --partial "deadline=17"
    assert_output --partial "interpreter=$(update_system_binary_path bash)"
    assert_output --partial "arg=--flag"
}

@test "update verified installer accepts multiple env assignments" {
    source_lib "security"
    _skip_post_install_verification
    declare -gA KNOWN_INSTALLERS=([test_tool]="https://example.test/install.sh")
    UPDATE_CMD_TIMEOUT=17

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_run_in_target_context() {
        local env_assignment="$1"
        shift
        if [[ "$1" != "$(update_system_binary_path timeout)" ]]; then
            "$@"
            return $?
        fi
        _assert_update_verified_installer_runner "$@" || return 1
        printf 'env=%s\n' "$env_assignment"
        printf 'timeout=%s\n' "$1"
        printf 'deadline=%s\n' "$3"
        printf 'interpreter=%s\n' "$4"
        shift 4
        printf 'script=%s\n' "$1"
        printf 'arg=%s\n' "$2"
    }

    run update_run_verified_installer_with_env "test_tool" $'FIRST_ENV=one\nSECOND_ENV=two words' "--flag"
    assert_success
    assert_output --partial "env=FIRST_ENV=one"
    assert_output --partial "SECOND_ENV=two words"
    assert_output --partial "timeout=$(update_system_binary_path timeout)"
    assert_output --partial "deadline=17"
    assert_output --partial "interpreter=$(update_system_binary_path bash)"
    assert_output --partial "arg=--flag"
}

@test "update verified installer rejects invalid env assignment names" {
    declare -gA KNOWN_INSTALLERS=([test_tool]="https://example.test/install.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"; }

    run update_run_verified_installer_with_env "test_tool" "TEST-ENV=value" "--flag"
    assert_failure
    assert_output --partial "Invalid inline env assignment"
}

@test "update verified installer temp script is target-readable" {
    source_lib "security"
    _skip_post_install_verification
    local mode_file="$BATS_TEST_TMPDIR/verified-installer-mode"
    local path_file="$BATS_TEST_TMPDIR/verified-installer-path"
    local private_tmp="$BATS_TEST_TMPDIR/private-tmp"
    declare -gA KNOWN_INSTALLERS=([test_tool]="https://example.test/install.sh")
    UPDATE_CMD_TIMEOUT=17
    mkdir -p "$private_tmp"
    export TMPDIR="$private_tmp"

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_run_in_target_context() {
        case "${2:-}" in
            test)
                [[ "${3:-}" == "-r" ]] || return 1
                [[ "${4:-}" != "$private_tmp/"* ]]
                return $?
                ;;
            "$(update_system_binary_path timeout)")
                shift
                _assert_update_verified_installer_runner "$@" || return 1
                shift 4
                printf '%s\n' "$1" > "$path_file"
                stat -c '%a' "$1" > "$mode_file"
                [[ -r "$1" ]]
                return $?
                ;;
        esac
        return 1
    }

    run update_run_verified_installer_with_env "test_tool" "" "--flag"
    assert_success

    run cat "$path_file"
    assert_success
    [[ "$output" != "$private_tmp/"* ]]
    [[ "$output" == */acfs-update-test_tool.* ]]
    run cat "$mode_file"
    assert_success
    assert_output "755"
}

@test "update verified installer temp script ignores untrusted temp overrides" {
    source_lib "security"
    _skip_post_install_verification
    local path_file="$BATS_TEST_TMPDIR/verified-installer-fallback-path"
    local private_tmp="$BATS_TEST_TMPDIR/private-tmp"
    local override_tmp="$BATS_TEST_TMPDIR/override-tmp"
    declare -gA KNOWN_INSTALLERS=([test_tool]="https://example.test/install.sh")
    UPDATE_CMD_TIMEOUT=17
    mkdir -p "$private_tmp" "$override_tmp"
    export TMPDIR="$private_tmp"
    export ACFS_UPDATE_TMPDIR="$override_tmp"

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_run_in_target_context() {
        case "${2:-}" in
            test)
                [[ "${3:-}" == "-r" ]] || return 1
                # Any readable path will do: the updater, not this fixture, has
                # to keep the installer out of the overrides.
                [[ -r "${4:-}" ]]
                return $?
                ;;
            "$(update_system_binary_path timeout)")
                shift
                _assert_update_verified_installer_runner "$@" || return 1
                shift 4
                printf '%s\n' "$1" > "$path_file"
                [[ "$1" == /tmp/acfs-update-test_tool.* || "$1" == /var/tmp/acfs-update-test_tool.* ]]
                return $?
                ;;
        esac
        return 1
    }

    run update_run_verified_installer_with_env "test_tool" "" "--flag"
    assert_success

    run cat "$path_file"
    assert_success
    [[ "$output" != "$private_tmp/"* ]]
    [[ "$output" != "$override_tmp/"* ]]
    [[ "$output" == /tmp/acfs-update-test_tool.* || "$output" == /var/tmp/acfs-update-test_tool.* ]]
}

@test "update special MCP Agent Mail installer uses target-readable temp helper" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"

    run grep -F 'tmp_install="$(update_create_target_readable_temp_file "acfs-install-am" 2>/dev/null)"' "$update"
    assert_success
    run grep -F 'candidate_dirs+=("/tmp" "/var/tmp")' "$update"
    assert_success
    run grep -F 'candidate_dirs+=("${ACFS_UPDATE_TMPDIR:-}")' "$update"
    assert_failure
    run grep -F 'candidate_dirs+=("${TMPDIR:-}")' "$update"
    assert_failure
    run grep -F 'mktemp "${TMPDIR:-/tmp}/acfs-install-am.XXXXXX"' "$update"
    assert_failure
}

_setup_update_target_tmpdir_stubs() {
    TEST_TARGET_HOME="$BATS_TEST_TMPDIR/target-home"
    TEST_PREPARED_FILE="$BATS_TEST_TMPDIR/prepared-tmpdir"
    TEST_INSTALLER_ARGS="$BATS_TEST_TMPDIR/installer-args"
    TEST_RM_ARGS="$BATS_TEST_TMPDIR/rm-args"
    TEST_INSTALLER_STATUS=0
    mkdir -m 700 "$TEST_TARGET_HOME"
    source_lib "security"

    update_target_user() { printf '%s\n' "tester"; }
    update_target_home() { printf '%s\n' "$TEST_TARGET_HOME"; }
    update_run_in_target_context() {
        [[ "${1:-}" == "" ]] || return 1
        shift
        if [[ "${1:-}" == /*/rm ]]; then
            printf '%s\n' "${*:2}" > "$TEST_RM_ARGS"
        fi
        HOME="$TEST_TARGET_HOME" "$@"
    }
    update_run_verified_installer_with_env() {
        local tmpdir="${2#TMPDIR=}"
        printf '%s\n' "$*" > "$TEST_INSTALLER_ARGS"
        printf '%s\n' "$tmpdir" > "$TEST_PREPARED_FILE"
        [[ -d "$tmpdir" && ! -L "$tmpdir" ]] || return 91
        [[ "$(stat -c '%u:%a' "$tmpdir")" == "$(id -u):700" ]] || return 92
        : > "$tmpdir/installer-artifact"
        return "$TEST_INSTALLER_STATUS"
    }
}

@test "update verified installer with target tmpdir prepares target-owned TMPDIR" {
    _setup_update_target_tmpdir_stubs

    run update_run_verified_installer_with_target_tmpdir "cass" "--easy-mode" "--verify"
    assert_success

    local prepared_tmpdir
    prepared_tmpdir="$(cat "$TEST_PREPARED_FILE")"
    [[ "$prepared_tmpdir" == "$TEST_TARGET_HOME/.cache/acfs/installer-tmp/cass."* ]]
    [[ "$(cat "$TEST_INSTALLER_ARGS")" == "cass TMPDIR=$prepared_tmpdir --easy-mode --verify" ]]
    [[ "$(stat -c '%u:%a' "$TEST_TARGET_HOME/.cache/acfs/installer-tmp")" == "$(id -u):700" ]]
    # bd-uxt8q: the exact per-run directory is removed as the target user.
    [[ "$(cat "$TEST_RM_ARGS")" == "-rf --one-file-system -- $prepared_tmpdir" ]]
    [[ ! -e "$prepared_tmpdir" ]]
}

@test "update verified installer with target tmpdir removes TMPDIR without masking a failure" {
    _setup_update_target_tmpdir_stubs
    TEST_INSTALLER_STATUS=95

    run update_run_verified_installer_with_target_tmpdir "cass" "--easy-mode" "--verify"
    assert_failure 95
    [[ "$status" -eq 95 ]]
    local prepared_tmpdir
    prepared_tmpdir="$(cat "$TEST_PREPARED_FILE")"
    [[ "$(cat "$TEST_RM_ARGS")" == "-rf --one-file-system -- $prepared_tmpdir" ]]
    [[ ! -e "$prepared_tmpdir" ]]
}

# GH #451: every verified installer, not only cass, runs with a private TMPDIR
# that is gone when the installer returns. These use the real staging helper.
_setup_verified_installer_private_tmpdir() {
    TEST_TARGET_HOME="$BATS_TEST_TMPDIR/private-tmp-home"
    TEST_INSTALLER_ENV="$BATS_TEST_TMPDIR/installer-env"
    TEST_INSTALLER_STATUS=0
    UPDATE_CMD_TIMEOUT=17
    mkdir -m 700 "$TEST_TARGET_HOME"
    source_lib "security"
    declare -gA KNOWN_INSTALLERS=([test_tool]="https://example.test/install.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"; }
    verify_checksum() { printf '%s\n' '#!/usr/bin/env bash' 'exit 0'; }
    update_snapshot_tool_binary() { return 0; }
    update_verify_tool_or_rollback() { return 0; }
    update_target_user() { printf '%s\n' "tester"; }
    update_target_home() { printf '%s\n' "$TEST_TARGET_HOME"; }
    update_run_in_target_context() {
        local env_assignment="$1"
        shift
        if [[ "$1" == "$(update_system_binary_path timeout)" \
            && "${4:-}" == "$(update_system_binary_path bash)" ]]; then
            _assert_update_verified_installer_runner "$@" || return 1
            shift 4
            [[ "${2:-}" == --flag ]] || return 1
            printf '%s\n' "$env_assignment" > "$TEST_INSTALLER_ENV"
            # Leave scratch behind, as installers with broken cleanup do.
            local tmpdir=""
            tmpdir="$(sed -n 's/^TMPDIR=//p' <<< "$env_assignment")"
            [[ -z "$tmpdir" ]] || { mkdir -p "$tmpdir/leftover" && : > "$tmpdir/leftover/download.tar.gz"; }
            return "$TEST_INSTALLER_STATUS"
        fi
        HOME="$TEST_TARGET_HOME" "$@"
    }
}

@test "verified installer runs every tool in a private TMPDIR and removes it afterwards (#451)" {
    _setup_verified_installer_private_tmpdir

    run update_run_verified_installer_with_env "test_tool" "INSTALL_DIR=/opt/x" "--flag"
    assert_success

    local used_tmpdir=""
    used_tmpdir="$(sed -n 's/^TMPDIR=//p' "$TEST_INSTALLER_ENV")"
    [[ "$used_tmpdir" == "$TEST_TARGET_HOME/.cache/acfs/installer-tmp/test_tool."* ]]
    grep -qx 'INSTALL_DIR=/opt/x' "$TEST_INSTALLER_ENV"
    [[ ! -e "$used_tmpdir" ]]
    # Only this run's directory goes; the shared parent stays.
    [[ -d "$TEST_TARGET_HOME/.cache/acfs/installer-tmp" ]]
}

@test "verified installer removes its private TMPDIR without masking a failure (#451)" {
    _setup_verified_installer_private_tmpdir
    TEST_INSTALLER_STATUS=7

    run update_run_verified_installer_with_env "test_tool" "" "--flag"
    assert_failure 7

    local used_tmpdir=""
    used_tmpdir="$(sed -n 's/^TMPDIR=//p' "$TEST_INSTALLER_ENV")"
    [[ "$used_tmpdir" == "$TEST_TARGET_HOME/.cache/acfs/installer-tmp/test_tool."* ]]
    [[ ! -e "$used_tmpdir" ]]
}

@test "verified installer keeps a caller-supplied TMPDIR and leaves it for the caller (#451)" {
    _setup_verified_installer_private_tmpdir
    local caller_tmp="$BATS_TEST_TMPDIR/caller-tmp"
    mkdir -p "$caller_tmp"

    run update_run_verified_installer_with_env "test_tool" "TMPDIR=$caller_tmp" "--flag"
    assert_success

    [[ "$(grep -c '^TMPDIR=' "$TEST_INSTALLER_ENV")" == 1 ]]
    grep -qx "TMPDIR=$caller_tmp" "$TEST_INSTALLER_ENV"
    [[ -f "$caller_tmp/leftover/download.tar.gz" ]]
    [[ ! -d "$TEST_TARGET_HOME/.cache/acfs/installer-tmp" ]]
}

@test "verified installer still runs when no private TMPDIR can be made (#451)" {
    _setup_verified_installer_private_tmpdir
    update_target_home() { return 1; }

    run update_run_verified_installer_with_env "test_tool" "" "--flag"
    assert_success
    run grep -c '^TMPDIR=' "$TEST_INSTALLER_ENV"
    assert_output "0"
}

# Without a private TMPDIR, the log line must name the TMPDIR the installer
# really gets: root running it for another user goes through sudo, which drops
# TMPDIR, so "inherits TMPDIR=..." would be wrong there (#451).
@test "no-private-TMPDIR log line names the TMPDIR the installer actually gets (#451)" {
    _setup_verified_installer_private_tmpdir
    update_target_home() { return 1; }
    local operator_tmp="$BATS_TEST_TMPDIR/operator-tmp"
    local current="" sudo_present=""
    update_current_user() { printf '%s\n' "$current"; }
    update_system_binary_path() {
        [[ "$1" == sudo && "$sudo_present" == true ]] || return 1
        printf '%s\n' /usr/bin/sudo
    }

    # Root updating another user's install: sudo switches users.
    current=root sudo_present=true
    UPDATE_LOG_FILE="$BATS_TEST_TMPDIR/update-sudo.log"
    [[ -z "$(TMPDIR="$operator_tmp" update_private_installer_tmpdir test_tool "")" ]]
    grep -qF "No private TMPDIR for the test_tool installer; it runs as tester through sudo, which does not pass TMPDIR on" "$UPDATE_LOG_FILE"
    if grep -qF "inherits" "$UPDATE_LOG_FILE"; then
        fail "sudo case claims the installer inherits TMPDIR: $(cat "$UPDATE_LOG_FILE")"
    fi

    # The target user updating its own install: TMPDIR passes straight through.
    current=tester sudo_present=true
    UPDATE_LOG_FILE="$BATS_TEST_TMPDIR/update-same-user.log"
    [[ -z "$(TMPDIR="$operator_tmp" update_private_installer_tmpdir test_tool "")" ]]
    grep -qF "No private TMPDIR for the test_tool installer; it inherits TMPDIR=$operator_tmp" "$UPDATE_LOG_FILE"

    # No sudo: runuser switches users and keeps TMPDIR.
    current=root sudo_present=false
    UPDATE_LOG_FILE="$BATS_TEST_TMPDIR/update-runuser.log"
    [[ -z "$(TMPDIR="$operator_tmp" update_private_installer_tmpdir test_tool "")" ]]
    grep -qF "No private TMPDIR for the test_tool installer; it inherits TMPDIR=$operator_tmp" "$UPDATE_LOG_FILE"
}

# The Agent Mail installer runs outside update_run_verified_installer_with_env,
# so it needs the same private TMPDIR, removed on success and on failure.
@test "update_stack runs the Agent Mail installer in a private TMPDIR and removes it (#451)" {
    update_ensure_minisign() { return 0; }  # the minisign gate (#375) has its own tests
    local env_file="$HOME/am-installer-env"
    local status=""

    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    UPDATE_STACK=true
    ABORT_ON_FAILURE=false
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"

    declare -gA KNOWN_INSTALLERS=([mcp_agent_mail]="https://example.test/install-am.sh")

    update_require_security() { return 0; }
    get_checksum() { printf '%s\n' "abc123"; }
    verify_checksum() {
        printf '%s\n' '#!/usr/bin/env bash'
        printf '%s\n' 'exit 0'
    }
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_run_logged_passthrough() {
        # $1 is update_run_in_target_context, $2 the installer's env assignment.
        printf '%s\n' "$2" > "$env_file"
        local tmpdir=""
        tmpdir="$(sed -n 's/^TMPDIR=//p' <<< "$2")"
        [[ -z "$tmpdir" ]] || { mkdir -p "$tmpdir/mcp-agent-mail-install.ABC" && : > "$tmpdir/am-sqlite-fallback.sql"; }
        return "$TEST_AM_INSTALLER_STATUS"
    }
    update_source_stack_lib() { return 0; }
    _stack_repair_agent_mail_cli_symlink() { return 0; }
    _stack_configure_agent_mail_service() { return 0; }
    _stack_wait_for_agent_mail_health() { return 0; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_binary_exists() { return 1; }
    update_run_verified_installer() { return 0; }
    update_run_verified_installer_with_env() { return 0; }
    update_run_slb_verified_install() { return 0; }
    update_run_fsfs_installer() { return 0; }

    for status in 0 1; do
        TEST_AM_INSTALLER_STATUS="$status"
        SUCCESS_COUNT=0
        FAIL_COUNT=0
        SKIP_COUNT=0
        : > "$env_file"
        run update_stack
        assert_success

        grep -qx 'AM_INSTALL_SKIP_MCP_SETUP=1' "$env_file"
        grep -qx 'AM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1' "$env_file"
        local used_tmpdir=""
        used_tmpdir="$(sed -n 's/^TMPDIR=//p' "$env_file")"
        [[ "$used_tmpdir" == "$HOME/.cache/acfs/installer-tmp/mcp_agent_mail."* ]] || fail "status $status: TMPDIR=$used_tmpdir"
        [[ ! -e "$used_tmpdir" ]] || fail "status $status: $used_tmpdir was left behind"
        [[ -d "$HOME/.cache/acfs/installer-tmp" ]]
    done
    # The last pass failed: still reported as an installer failure.
    assert_output --partial "installer failed"
}

_run_stack_cass_target_tmpdir() {
    local installer_status="$1"
    TARGET_HOME="$BATS_TEST_TMPDIR/stack-target-home"
    TEST_STACK_SEEN="$BATS_TEST_TMPDIR/stack-seen-tmpdir"
    TEST_STACK_INSTALLER_STATUS="$installer_status"
    (umask 077; mkdir -p "$TARGET_HOME/.cache/acfs/installer-tmp/cass.KEEP01")
    : > "$TARGET_HOME/.cache/acfs/installer-tmp/cass.KEEP01/other-run"

    source_lib "security"
    source_lib "stack"
    _stack_run_as_user() { HOME="$TARGET_HOME" bash -c "$1"; }
    _stack_run_verified_installer_with_env() {
        local tmpdir="${2#TMPDIR=}"
        printf '%s\n' "$tmpdir" > "$TEST_STACK_SEEN"
        [[ -d "$tmpdir" ]] && : > "$tmpdir/build-artifact"
        return "$TEST_STACK_INSTALLER_STATUS"
    }

    run _stack_run_verified_installer_with_target_tmpdir "cass" --easy-mode --verify
}

@test "stack cass target tmpdir is removed after a successful install" {
    _run_stack_cass_target_tmpdir 0
    assert_success

    local seen
    seen="$(cat "$TEST_STACK_SEEN")"
    [[ "$seen" == "$TARGET_HOME/.cache/acfs/installer-tmp/cass."* && "$seen" != */cass.KEEP01 ]]
    [[ ! -e "$seen" ]] || fail "per-run TMPDIR left behind: $seen"
    [[ -f "$TARGET_HOME/.cache/acfs/installer-tmp/cass.KEEP01/other-run" ]]
}

@test "stack cass target tmpdir is removed after a failed install without masking status" {
    _run_stack_cass_target_tmpdir 7
    assert_failure 7

    local seen
    seen="$(cat "$TEST_STACK_SEEN")"
    [[ "$seen" == "$TARGET_HOME/.cache/acfs/installer-tmp/cass."* && "$seen" != */cass.KEEP01 ]]
    [[ ! -e "$seen" ]] || fail "per-run TMPDIR left behind: $seen"
    [[ -f "$TARGET_HOME/.cache/acfs/installer-tmp/cass.KEEP01/other-run" ]]
}

@test "stack target tmpdir cleanup refuses paths outside its template" {
    TARGET_HOME="$BATS_TEST_TMPDIR/stack-refuse-home"
    local parent="$TARGET_HOME/.cache/acfs/installer-tmp"
    mkdir -p "$parent/cass.ABC123" "$parent/other.ABC123" "$TARGET_HOME/victim"
    : > "$TARGET_HOME/victim/keep"
    ln -s "$TARGET_HOME/victim" "$parent/cass.LINK01"
    source_lib "stack"
    _stack_run_as_user() { bash -c "$1"; }

    local candidate
    for candidate in "$parent" "$parent/other.ABC123" "$parent/cass." "$parent/cass.ABC123/.." \
        "$parent/cass.LINK01" "$TARGET_HOME/victim" ""; do
        run _stack_remove_target_installer_tmpdir "cass" "$candidate"
        assert_failure
    done
    [[ -d "$parent/other.ABC123" && -d "$parent/cass.ABC123" ]]
    [[ -L "$parent/cass.LINK01" && -f "$TARGET_HOME/victim/keep" ]]

    run _stack_remove_target_installer_tmpdir "cass" "$parent/cass.ABC123"
    assert_success
    [[ ! -e "$parent/cass.ABC123" && -d "$parent" ]]
}

@test "update target tmpdir cleanup refuses paths outside its template" {
    _setup_update_target_tmpdir_stubs
    local parent="$TEST_TARGET_HOME/.cache/acfs/installer-tmp"
    mkdir -p "$parent" "$TEST_TARGET_HOME/victim"
    ln -s "$TEST_TARGET_HOME/victim" "$parent/cass.LINK01"

    local escaped
    local attempt=0
    for escaped in \
        "$parent" \
        "$parent/other.ABC123" \
        "$parent/cass.ABC123/.." \
        "$parent/cass.LINK01" \
        "$TEST_TARGET_HOME"; do
        attempt=$((attempt + 1))
        TEST_RM_ARGS="$BATS_TEST_TMPDIR/rm-args-$attempt"
        run update_remove_target_installer_tmpdir "cass" "$escaped"
        assert_failure
        [[ ! -e "$TEST_RM_ARGS" ]] || fail "removed a path outside the TMPDIR template: $escaped"
    done
}

@test "update verified installer with target tmpdir skips transient failure when existing cass is healthy" {
    local attempts_file="$HOME/cass-update-attempts"

    mkdir -p "$HOME/.local/bin"
    cat > "$HOME/.local/bin/cass" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  printf 'cass 0.4.2\n'
else
  printf 'cass 0.4.2\n'
fi
EOF
    chmod +x "$HOME/.local/bin/cass"

    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    ABORT_ON_FAILURE=false
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    update_run_verified_installer_with_target_tmpdir() {
        local attempts=0
        if [[ -f "$attempts_file" ]]; then
            attempts="$(cat "$attempts_file")"
        fi
        attempts=$((attempts + 1))
        printf '%s\n' "$attempts" > "$attempts_file"
        echo "Error: you have exceeded GitHub's API rate limit. Please try again later." >&2
        return 7
    }

    update_run_verified_installer_with_target_tmpdir_or_existing_on_transient "CASS" cass cass cass --easy-mode --verify

    [[ "$(cat "$attempts_file")" == "1" ]]
    [[ "$SUCCESS_COUNT" -eq 0 ]]
    [[ "$SKIP_COUNT" -eq 1 ]]
    [[ "$FAIL_COUNT" -eq 0 ]]
}

@test "update verified installer with target tmpdir fails when installer exits zero but cass is missing" {
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    ABORT_ON_FAILURE=false
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    update_run_verified_installer_with_target_tmpdir() {
        return 0
    }
    update_binary_path() {
        return 1
    }
    get_version() {
        printf 'unknown\n'
    }

    run update_run_verified_installer_with_target_tmpdir_or_existing_on_transient "CASS" cass cass cass --easy-mode --verify

    assert_failure
    run grep -F "Failed: CASS - installer completed but cass verification failed" "$UPDATE_LOG_FILE"
    assert_success
}

@test "update verified installer fails when installer exits zero but binary is missing" {
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    ABORT_ON_FAILURE=false
    ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    update_run_verified_installer() {
        return 0
    }
    update_binary_path() {
        return 1
    }
    get_version() {
        printf 'unknown\n'
    }

    run update_run_verified_installer_or_existing_on_transient "Meta Skill" ms ms ms --easy-mode

    assert_failure
    run grep -F "Failed: Meta Skill - installer completed but ms verification failed" "$UPDATE_LOG_FILE"
    assert_success
}

@test "update PCR installer uses install repair path and verifies doctor state" {
    local hook_script="$HOME/.local/bin/claude-post-compact-reminder"
    local call_log="$HOME/pcr-calls.log"

    update_run_verified_installer() {
        printf '%s\n' "$*" >> "$call_log"
        if [[ "$1" == "pcr" && "$2" == "--yes" ]]; then
            mkdir -p "$(dirname "$hook_script")"
            printf '#!/usr/bin/env bash\nexit 0\n' > "$hook_script"
            chmod +x "$hook_script"
            return 0
        fi
        if [[ "$1" == "pcr" && "$2" == "--doctor" && "$3" == "--json" ]]; then
            [[ -x "$hook_script" ]]
            return $?
        fi
        return 1
    }

    run update_run_pcr_installer_and_verify "$hook_script"
    assert_success

    run cat "$call_log"
    assert_success
    assert_output --partial "pcr --yes"
    assert_output --partial "pcr --doctor --json"
    refute_output --partial "pcr --update"
}

@test "update PCR installer fails if the hook is still missing after install" {
    local hook_script="$HOME/.local/bin/claude-post-compact-reminder"

    update_run_verified_installer() {
        return 0
    }

    run update_run_pcr_installer_and_verify "$hook_script"
    assert_failure
    assert_output --partial "PCR installer completed but hook is missing or not executable"
}

@test "update cargo git source installer delegates through target context" {
    update_rust_binary_path() { printf '%s\n' "$HOME/.cargo/bin/cargo"; }
    update_run_rust_in_target_context() {
        printf 'cmd=%s\n' "$1"
        printf 'mode=%s %s %s\n' "$2" "$3" "$4"
        printf 'script=%s\n' "$5"
        printf 'sentinel=%s\n' "$6"
        printf 'repo=%s\n' "$7"
        printf 'binary=%s\n' "$8"
        printf 'cargo=%s\n' "$9"
        printf 'force=%s\n' "${13}"
    }

    FORCE_MODE=true
    run update_run_cargo_git_source_install "https://example.test/tool.git" "tool-bin"
    assert_success
    assert_output --partial "cmd=$(update_system_binary_path bash)"
    assert_output --partial "mode=--noprofile --norc -c"
    assert_output --partial "sentinel=_"
    assert_output --partial "repo=https://example.test/tool.git"
    assert_output --partial "binary=tool-bin"
    assert_output --partial "cargo=$HOME/.cargo/bin/cargo"
    assert_output --partial "force=true"
}

@test "update cargo git source installer honors an active hold before any clone (#357)" {
    write_active_hold rust_proxy
    update_run_in_target_context() { echo "BUILD RAN"; }

    run update_run_cargo_git_source_install "https://example.test/rust_proxy.git" "rust_proxy"

    [[ "$status" -eq 93 ]]
    assert_output --partial "SKIPPED (hold): rust_proxy"
    refute_output --partial "BUILD RAN"
}

# Fake git/cargo for the source-build script. The revision file allows a test
# to move upstream without changing the installed binary or its receipt.
write_fake_source_build_tools() {
    local sha="$1"
    export FAKE_SRC_BIN="$BATS_TEST_TMPDIR/fakebin"
    mkdir -p "$FAKE_SRC_BIN" "$HOME/.cargo/bin" "$HOME/.cache/acfs/source-builds"
    printf '%s\n' "$sha" > "$FAKE_SRC_BIN/revision"
    cat > "$FAKE_SRC_BIN/git" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    ls-remote) printf '%s\tHEAD\n' "$(cat "$FAKE_SRC_BIN/revision")" ;;
    clone) mkdir -p "${@: -1}" ;;
    rev-parse) cat "$FAKE_SRC_BIN/revision" ;;
    *) echo "unexpected git $*" >&2; exit 1 ;;
esac
EOF
    printf '#!/usr/bin/env bash\necho "CARGO INVOKED"\nexit 1\n' > "$FAKE_SRC_BIN/cargo"
    chmod +x "$FAKE_SRC_BIN/git" "$FAKE_SRC_BIN/cargo"
    printf '#!/bin/sh\nprintf "source tool 1.0.0\\n"\n' > "$HOME/.cargo/bin/tool-bin"
    chmod +x "$HOME/.cargo/bin/tool-bin"
    update_run_in_target_context() { shift; PATH="$FAKE_SRC_BIN:$PATH" "$@"; }
    update_rust_binary_path() {
        [[ "$1" == cargo ]] || return 1
        printf '%s\n' "$FAKE_SRC_BIN/cargo"
    }
}

write_successful_source_build_cargo() {
    cat > "$FAKE_SRC_BIN/cargo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == build && "$2" == --release && "$3" == --target-dir ]]
echo "CARGO INVOKED"
mkdir -p "$4/release"
printf '#!/bin/sh\nprintf "source tool 2.0.0\\n"\n' > "$4/release/tool-bin"
chmod +x "$4/release/tool-bin"
EOF
}

@test "update cargo source maintenance installs into the selected Cargo home" {
    write_fake_source_build_tools 1111111111111111111111111111111111111111
    write_successful_source_build_cargo
    export CARGO_HOME="$HOME/custom cargo"

    run update_run_cargo_git_source_install "https://example.test/tool.git" "tool-bin"

    assert_success
    [[ -x "$CARGO_HOME/bin/tool-bin" ]] || fail "source binary was not installed into CARGO_HOME"
    run "$CARGO_HOME/bin/tool-bin" --version
    assert_success
    assert_output "source tool 2.0.0"
    run "$HOME/.cargo/bin/tool-bin" --version
    assert_success
    assert_output "source tool 1.0.0"
}

@test "update cargo git source installer does not trust a legacy bare commit stamp" {
    write_fake_source_build_tools aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
    printf '%s\n' aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa > "$HOME/.cache/acfs/source-builds/tool-bin.commit"

    run update_run_cargo_git_source_install "https://example.test/tool.git" "tool-bin"

    assert_failure
    assert_output --partial "CARGO INVOKED"
}

@test "update cargo git source receipt skips healthy unchanged builds but honors force and new revisions" {
    write_fake_source_build_tools 1111111111111111111111111111111111111111
    write_successful_source_build_cargo

    run update_run_cargo_git_source_install "https://example.test/tool.git" "tool-bin"
    assert_success
    assert_output --partial "CARGO INVOKED"

    # A verified unchanged install skips even when another build would fail.
    printf '#!/usr/bin/env bash\necho "CARGO INVOKED"\nexit 1\n' > "$FAKE_SRC_BIN/cargo"
    run update_run_cargo_git_source_install "https://example.test/tool.git" "tool-bin"
    assert_success
    refute_output --partial "CARGO INVOKED"

    FORCE_MODE=true
    run update_run_cargo_git_source_install "https://example.test/tool.git" "tool-bin"
    assert_failure
    assert_output --partial "CARGO INVOKED"
    FORCE_MODE=false

    ACFS_SOURCE_REBUILD=1 run update_run_cargo_git_source_install "https://example.test/tool.git" "tool-bin"
    assert_failure
    assert_output --partial "CARGO INVOKED"

    # The installed version remains 2.0.0, but upstream's commit has changed.
    printf '%s\n' 2222222222222222222222222222222222222222 > "$FAKE_SRC_BIN/revision"
    run update_run_cargo_git_source_install "https://example.test/tool.git" "tool-bin"
    assert_failure
    assert_output --partial "CARGO INVOKED"
}

@test "update fsfs installer uses Linux lite release artifact args" {
    unset VERSION OWNER REPO ARTIFACT_URL CHECKSUM CHECKSUM_URL
    export ACFS_FSFS_VERSION=v1.2.5
    uname() { printf '%s\n' Linux; }
    update_fsfs_linux_target_triple() { printf '%s\n' "x86_64-unknown-linux-musl"; }
    update_resolve_fsfs_artifact_contract() {
        printf '%s\n%s\n%s\n' \
            "v1.2.5" \
            "https://github.com/Dicklesworthstone/frankensearch/releases/download/v1.2.5/fsfs-lite-1.2.5-x86_64-unknown-linux-musl.tar.xz" \
            "e82922dc1e3fad90e4b4fc145853f9c30b821c51ef4496a16b4f93d39da6b01a"
    }
    log_to_file() { :; }
    update_run_verified_installer() {
        printf 'arg=%s\n' "$@"
    }

    run update_run_fsfs_installer --easy-mode

    assert_success
    assert_output --partial "arg=fsfs"
    assert_output --partial "arg=--easy-mode"
    assert_output --partial "arg=--lite"
    assert_output --partial "arg=--version"
    assert_output --partial "arg=v1.2.5"
    assert_output --partial "arg=--artifact-url"
    assert_output --partial "arg=https://github.com/Dicklesworthstone/frankensearch/releases/download/v1.2.5/fsfs-lite-1.2.5-x86_64-unknown-linux-musl.tar.xz"
    assert_output --partial "arg=--checksum"
    assert_output --partial "arg=e82922dc1e3fad90e4b4fc145853f9c30b821c51ef4496a16b4f93d39da6b01a"
}

@test "update fsfs Linux lite profile preserves verify and custom destination" {
    unset VERSION OWNER REPO ARTIFACT_URL CHECKSUM CHECKSUM_URL
    uname() { printf '%s\n' Linux; }
    update_fsfs_linux_target_triple() { printf '%s\n' "aarch64-unknown-linux-musl"; }
    update_resolve_fsfs_artifact_contract() {
        printf '%s\n' "v1.2.5" \
            "https://github.com/Dicklesworthstone/frankensearch/releases/download/v1.2.5/fsfs-lite-1.2.5-aarch64-unknown-linux-musl.tar.xz" \
            "e82922dc1e3fad90e4b4fc145853f9c30b821c51ef4496a16b4f93d39da6b01a"
    }
    log_to_file() { :; }
    update_run_verified_installer() { printf 'arg=%s\n' "$@"; }

    run update_run_fsfs_installer --verify --dest "$HOME/custom fsfs bin"

    assert_success
    assert_output --partial $'arg=--verify\narg=--dest\n'"arg=$HOME/custom fsfs bin"
    assert_output --partial $'arg=--lite\narg=--version\narg=v1.2.5'
    assert_output --partial "fsfs-lite-1.2.5-aarch64-unknown-linux-musl.tar.xz"
    refute_output --partial "arg=--from-source"
}

@test "update fsfs non-Linux path preserves installer arguments without selecting lite" {
    unset VERSION OWNER REPO ARTIFACT_URL CHECKSUM CHECKSUM_URL
    uname() { printf '%s\n' Darwin; }
    update_fsfs_linux_target_triple() { echo UNEXPECTED_TARGET_RESOLUTION; return 1; }
    update_resolve_fsfs_artifact_contract() { echo UNEXPECTED_RELEASE_RESOLUTION; return 1; }
    update_run_verified_installer() { printf 'arg=%s\n' "$@"; }

    run update_run_fsfs_installer --easy-mode --verify --dest "$HOME/custom fsfs bin"

    assert_success
    assert_output $'arg=fsfs\narg=--easy-mode\narg=--verify\narg=--dest\n'"arg=$HOME/custom fsfs bin"
}

@test "update fsfs explicit source artifact offline and release choices bypass managed selection" {
    unset VERSION OWNER REPO ARTIFACT_URL CHECKSUM CHECKSUM_URL
    uname() { printf '%s\n' Linux; }
    update_fsfs_linux_target_triple() { echo UNEXPECTED_TARGET_RESOLUTION; return 1; }
    update_resolve_fsfs_artifact_contract() { echo UNEXPECTED_RELEASE_RESOLUTION; return 1; }
    update_run_verified_installer() { printf 'arg=%s\n' "$@"; }
    local selector

    # Forwarding only: the real verified installer still validates combinations,
    # including rejecting --verify when no signed prebuilt archive is selected.
    for selector in --from-source --offline; do
        run update_run_fsfs_installer "$selector" --verify
        assert_success
        assert_output $'arg=fsfs\n'"arg=$selector"$'\narg=--verify'
    done
    for selector in --artifact-url --version --checksum --checksum-url; do
        run update_run_fsfs_installer "$selector" custom-value --verify
        assert_success
        assert_output $'arg=fsfs\n'"arg=$selector"$'\narg=custom-value\narg=--verify'
    done
    run update_run_fsfs_installer --from-source --lite
    assert_success
    assert_output $'arg=fsfs\narg=--from-source\narg=--lite'
}

@test "update fsfs environment selectors preserve the verified installer path" {
    unset VERSION OWNER REPO ARTIFACT_URL CHECKSUM CHECKSUM_URL
    uname() { printf '%s\n' Linux; }
    update_fsfs_linux_target_triple() { echo UNEXPECTED_TARGET_RESOLUTION; return 1; }
    update_resolve_fsfs_artifact_contract() { echo UNEXPECTED_RELEASE_RESOLUTION; return 1; }
    update_run_verified_installer() { echo UNEXPECTED_ENVIRONMENT_FILTERING; return 1; }
    update_run_verified_installer_with_env() {
        printf 'tool=%s\nenv=%s\n' "$1" "$2"
        shift 2
        printf 'arg=%s\n' "$@"
        return 23
    }
    local selector

    for selector in VERSION OWNER REPO ARTIFACT_URL CHECKSUM CHECKSUM_URL; do
        export "$selector=custom-value"
        run update_run_fsfs_installer --verify
        unset "$selector"
        [[ "$status" -eq 23 ]]
        assert_output $'tool=fsfs\nenv='"$selector=custom-value"$'\narg=--verify'
    done
    export VERSION=v1.2.5 CHECKSUM=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
    run update_run_fsfs_installer --verify --dest "$HOME/custom fsfs bin"
    [[ "$status" -eq 23 ]]
    assert_output $'tool=fsfs\nenv=VERSION=v1.2.5\nCHECKSUM='"$CHECKSUM"$'\narg=--verify\narg=--dest\n'"arg=$HOME/custom fsfs bin"
}

@test "update fsfs rejects multiline environment selectors before installer or resolution" {
    unset VERSION OWNER REPO ARTIFACT_URL CHECKSUM CHECKSUM_URL
    update_resolve_fsfs_artifact_contract() { echo UNEXPECTED_RELEASE_RESOLUTION; return 1; }
    update_run_verified_installer() { echo UNEXPECTED_INSTALLER; return 0; }
    update_run_verified_installer_with_env() { echo UNEXPECTED_INSTALLER; return 0; }
    local invalid

    for invalid in $'v1.2.5\nCHECKSUM=unrequested' $'v1.2.5\runrequested'; do
        export VERSION="$invalid"
        run update_run_fsfs_installer --verify
        assert_failure
        assert_output "FrankenSearch VERSION override must contain a single line"
    done
}

@test "update fsfs artifact contract falls back when latest checksum is not ready" {
    unset ACFS_FSFS_VERSION
    log_to_file() { :; }
    update_curl() {
        case "$*" in
            *"releases?per_page=10"*)
                printf '%s\n' \
                    '    "tag_name": "v1.2.5",' \
                    '    "tag_name": "v1.2.4",'
                ;;
            *"v1.2.5"*.sha256*)
                return 22
                ;;
            *"v1.2.4"*.sha256*)
                printf '%s  %s\n' \
                    "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef" \
                    "fsfs-lite-1.2.4-x86_64-unknown-linux-musl.tar.xz"
                ;;
            *"releases/latest"*)
                printf '%s\n' "https://github.com/Dicklesworthstone/frankensearch/releases/tag/v1.2.5"
                ;;
            *)
                return 1
                ;;
        esac
    }

    run update_resolve_fsfs_artifact_contract "x86_64-unknown-linux-musl"

    assert_success
    assert_output --partial "v1.2.4"
    assert_output --partial "https://github.com/Dicklesworthstone/frankensearch/releases/download/v1.2.4/fsfs-lite-1.2.4-x86_64-unknown-linux-musl.tar.xz"
    assert_output --partial "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
}

@test "update fsfs version resolver falls back to release redirect" {
    unset ACFS_FSFS_VERSION
    update_curl() {
        case "$*" in
            *api.github.com*) return 22 ;;
            *releases/latest*) printf '%s\n' "https://github.com/Dicklesworthstone/frankensearch/releases/tag/v1.2.5" ;;
            *) return 1 ;;
        esac
    }

    run update_resolve_fsfs_latest_version

    assert_success
    assert_output "v1.2.5"
}

@test "update fsfs version resolver rejects malformed override" {
    export ACFS_FSFS_VERSION="../v1.2.5"

    run update_resolve_fsfs_latest_version

    assert_failure
}

@test "generated verified installer guards avoid PATH-dependent grep" {
    local generated_dir="$PROJECT_ROOT/scripts/generated"

    run grep -R "declare -p KNOWN_INSTALLERS 2>/dev/null | grep -q 'declare -A'" "$generated_dir"
    assert_failure

    run grep -R -F 'known_installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null || true)"' "$generated_dir"
    assert_success
}

@test "installer shell command builders quote dynamic paths and installer inputs" {
    local stack_lib="$PROJECT_ROOT/scripts/lib/stack.sh"

    run grep -F "_stack_run_as_user \"mkdir -p '\$dir'" "$stack_lib"
    assert_failure

    run grep -F "printf -v destination_q '%q' \"\$destination\"" "$stack_lib"
    assert_success
}

@test "installer recovery suggestions use stable module selectors" {
    local installer="$PROJECT_ROOT/install.sh"
    local smoke_lib="$PROJECT_ROOT/scripts/lib/smoke_test.sh"

    run grep -E '(Fix:|re-run:|Re-run:|Install bun first:).*--only-phase' "$installer" "$smoke_lib"
    assert_failure

    run grep -F 'acfs_smoke_install_fix_command "${selected_lang_modules[@]}"' "$installer"
    assert_success

    run grep -F 'acfs_smoke_install_fix_command "${selected_agent_modules[@]}"' "$installer"
    assert_success

    run grep -F 'acfs_smoke_install_fix_command stack.ntm' "$installer"
    assert_success

    run grep -F 'acfs_smoke_install_fix_command acfs.onboard' "$installer"
    assert_success

    run grep -F 'acfs_smoke_install_fix_command stack.mcp_agent_mail' "$installer"
    assert_success

    run grep -F -- '--force-reinstall --only stack.ntm' "$smoke_lib"
    assert_success
}

@test "doctor tool recovery hints use manifest-bound ACFS reinstall commands" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local module=""

    run grep -E '(Re-run:|re-run:|Install:).*raw\.githubusercontent\.com/.*/install.*\.sh.*\|[[:space:]]*(bash|sh)' "$doctor_lib"
    assert_failure

    for module in \
        tools.zoxide \
        network.tailscale \
        stack.ntm \
        stack.slb \
        stack.ultimate_bug_scanner \
        stack.beads_viewer \
        stack.cass \
        stack.cm \
        stack.caam \
        stack.ru \
        stack.beads_rust \
        stack.meta_skill \
        stack.rch; do
        run grep -F "fix_for_module $module" "$doctor_lib"
        assert_success
    done
}

@test "install.sh: smoke fix command preserves pinned ref" {
    local installer="$PROJECT_ROOT/install.sh"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^acfs_smoke_install_fix_command()/,/^}$/p' "$installer")"

    ACFS_REPO_OWNER="Dicklesworthstone"
    ACFS_REPO_NAME="agentic_coding_flywheel_setup"
    ACFS_COMMIT_SHA_FULL="abc1234"
    ACFS_REF_INPUT="feature/test"

    run acfs_smoke_install_fix_command "stack.ntm"
    assert_success
    assert_output --partial "https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/abc1234/install.sh"
    assert_output --partial "bash -s -- --yes --force-reinstall --only stack.ntm --ref abc1234"

    unset ACFS_COMMIT_SHA_FULL
    ACFS_REF_INPUT="feature/test"

    run acfs_smoke_install_fix_command "stack.ntm"
    assert_success
    assert_output --partial "https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/feature/test/install.sh"
    assert_output --partial "bash -s -- --yes --force-reinstall --only stack.ntm --ref feature/test"

    ACFS_REF_INPUT="main"
    run acfs_smoke_install_fix_command "stack.ntm"
    assert_success
    assert_output --partial "https://agent-flywheel.com/install"
    assert_output --partial "--ref main"
}

@test "doctor.sh: state mode is validated before sudo policy and fix suggestions" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_normalize_mode()/,/^}$/p' "$doctor_lib")"

    run _acfs_doctor_normalize_mode "safe"
    assert_success
    assert_output "safe"

    run _acfs_doctor_normalize_mode "safe --skip-cloud"
    assert_failure

    run grep -F 'ACFS_MODE="$(_acfs_doctor_normalize_mode "${ACFS_MODE:-}" 2>/dev/null || true)"' "$doctor_lib"
    assert_success

    run grep -F 'ACFS_MODE="${ACFS_MODE:-vibe}"' "$doctor_lib"
    assert_success
}

@test "doctor.sh: manifest check runner ignores poisoned env and bash functions" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local target_home="$BATS_TEST_TMPDIR/doctor-target-home"
    local output_file="$BATS_TEST_TMPDIR/doctor-manifest-check.out"
    local marker="$BATS_TEST_TMPDIR/poisoned-command.marker"
    local output_q

    mkdir -p "$target_home"
    printf -v output_q '%q' "$output_file"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_sanitize_abs_nonroot_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_system_binary_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_run_bounded()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_passwd_home_from_entry()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_doctor_run_manifest_check()/,/^}$/p' "$doctor_lib")"

    _acfs_doctor_getent_passwd_entry() {
        printf 'tester:x:1000:1000::%s:/bin/bash\n' "$target_home"
    }
    _acfs_doctor_resolve_current_user() {
        printf 'tester\n'
    }
    _acfs_doctor_validate_bin_dir_for_home() {
        return 1
    }
    log_error() {
        printf '%s\n' "$*" >&2
    }
    env() {
        printf 'env\n' > "$marker"
        return 127
    }
    bash() {
        printf 'bash\n' > "$marker"
        return 127
    }

    TARGET_USER="tester"
    TARGET_HOME="$target_home"
    ACFS_BIN_DIR=""
    DEEP_CHECK_TIMEOUT=15

    run _doctor_run_manifest_check target_user "printf '%s\n' \"\$TARGET_USER:\$TARGET_HOME\" > $output_q"
    assert_success
    [[ ! -e "$marker" ]] || fail "poisoned shell function executed: $(<"$marker")"
    [[ "$(<"$output_file")" == "tester:$target_home" ]] || fail "manifest check did not run in target context"

    run _doctor_run_manifest_check target_user 'false; true'
    assert_failure
}

@test "doctor.sh: fix suggestions do not emit malicious pinned refs from state" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    TARGET_USER=doctor_target
    TARGET_HOME="$BATS_TEST_TMPDIR/doctor-target"
    local fixture_state_file="$TARGET_HOME/.acfs/state.json"
    mkdir -p "$TARGET_HOME/.acfs"
    ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    ACFS_STATE_FILE="$fixture_state_file"

    cat > "$fixture_state_file" <<'EOF'
{
  "pinned_ref": "main\"; touch /tmp/acfs-pwned #"
}
EOF

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_assign_abs_nonroot_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_validate_bin_dir_for_home()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_system_binary_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_load_module_selection()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_normalize_mode()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_normalize_ref()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^build_fix_suggestion()/,/^}$/p' "$doctor_lib")"

    _acfs_doctor_find_lib_script() { printf '%s/scripts/lib/%s\n' "$PROJECT_ROOT" "$1"; }
    _acfs_doctor_find_project_path() {
        [[ "${1:-}" == "state.json" ]] || return 1
        printf '%s\n' "$fixture_state_file"
    }

    ACFS_MODE="safe --skip-cloud"
    doctor_load_module_selection
    run build_fix_suggestion "stack.ntm"
    assert_success
    assert_output --partial "--mode vibe"
    refute_output --partial "ACFS_REF="
    refute_output --partial "touch /tmp/acfs-pwned"
    assert_output --partial "--ref main"

    cat > "$fixture_state_file" <<'EOF'
{
  "pinned_ref": "abc1234"
}
EOF

    ACFS_MODE="safe"
    doctor_load_module_selection
    run build_fix_suggestion "stack.ntm"
    assert_success
    assert_output --partial "https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/abc1234/install.sh"
    assert_output --partial "bash -s -- --yes --force-reinstall --mode safe --only stack.ntm --ref abc1234"
    refute_output --partial "ACFS_REF="

    cat > "$fixture_state_file" <<'EOF'
{
  "pinned_ref": "-bad-ref"
}
EOF

    doctor_load_module_selection
    run build_fix_suggestion "stack.ntm"
    assert_success
    assert_output --partial "curl -fsSL https://agent-flywheel.com/install | env "
    assert_output --partial "--ref main"
}

@test "doctor.sh: passwd target home repairs stale inherited TARGET_HOME" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local test_current_user
    local test_trusted_home
    local test_stale_home

    test_current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    test_trusted_home="$(create_temp_dir)"
    test_stale_home="$(create_temp_dir)"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_assign_abs_nonroot_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_passwd_home_from_entry()/,/^}$/p' "$doctor_lib")"

    _acfs_doctor_getent_passwd_entry() {
        if [[ "${1:-}" == "$test_current_user" ]]; then
            printf '%s:x:1000:1000::%s:/bin/bash\n' "$test_current_user" "$test_trusted_home"
            return 0
        fi
        return 1
    }

    _acfs_doctor_resolve_current_user() {
        printf '%s\n' "$test_current_user"
    }

    TARGET_USER="$test_current_user"
    TARGET_HOME="$test_stale_home"
    _ACFS_DOCTOR_ENV_TARGET_HOME="$test_stale_home"
    _acfs_doctor_current_home="$test_stale_home"
    # Doctor sets this for every run; empty means the default runtime.
    _acfs_doctor_custom_root=""

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_resolved_target_home=""/,/^unset _acfs_doctor_resolved_target_home$/p' "$doctor_lib")"

    [[ "$TARGET_HOME" == "$test_trusted_home" ]] || {
        printf 'doctor TARGET_HOME was not repaired: %s\n' "$TARGET_HOME" >&2
        return 1
    }
}

@test "doctor.sh: explicit unresolved TARGET_USER is not replaced by installed state" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local stale_home

    stale_home="$(create_temp_dir)"

    run env \
        TARGET_USER="missinguser" \
        TARGET_HOME="$stale_home" \
        HOME="$stale_home" \
        PATH="/usr/bin:/bin" \
        bash -c 'source <(sed "$ d" "$1"); printf "TARGET_USER=%s TARGET_HOME=%s ACFS_HOME=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "${ACFS_HOME:-}"' _ "$doctor_lib"
    assert_success
    assert_output "TARGET_USER=missinguser TARGET_HOME= ACFS_HOME="
}

@test "doctor manifest checks and fresh-vps heuristic repair stale TARGET_HOME" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local os_detect_lib="$PROJECT_ROOT/scripts/lib/os_detect.sh"

    run grep -F 'local explicit_target_home=""' "$doctor_lib"
    assert_success
    run grep -F 'local resolved_target_home=""' "$doctor_lib"
    assert_success
    run grep -F 'explicit_target_home="$target_home"' "$doctor_lib"
    assert_success
    run grep -F 'resolved_target_home="$(_acfs_doctor_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"' "$doctor_lib"
    assert_success
    run grep -F 'target_home="${resolved_target_home%/}"' "$doctor_lib"
    assert_success
    run grep -E '^[[:space:]]+target_home="\$explicit_target_home"' "$doctor_lib"
    assert_failure
    run grep -F '{ [[ -z "$explicit_target_home" ]] || [[ "$current_home" == "$explicit_target_home" ]]; }' "$doctor_lib"
    assert_success
    run grep -F 'target_home="${target_home%/}"' "$doctor_lib"
    assert_failure
    run grep -F 'if [[ -z "$target_home" ]]; then' "$doctor_lib"
    assert_failure

    run grep -F 'resolved_target_home="$(os_detect_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"' "$os_detect_lib"
    assert_success
    run grep -F 'target_home="${resolved_target_home%/}"' "$os_detect_lib"
    assert_success
    run grep -F 'local explicit_target_home="${TARGET_HOME:-}"' "$os_detect_lib"
    assert_success
    run grep -F 'current_home="${HOME%/}"' "$os_detect_lib"
    assert_success
    run grep -F '{ [[ -z "$explicit_target_home" ]] || [[ "$current_home" == "$explicit_target_home" ]]; }' "$os_detect_lib"
    assert_success
    run grep -F 'resolved_target_home="$explicit_target_home"' "$os_detect_lib"
    assert_success
    run grep -E '^[[:space:]]+target_home="\$explicit_target_home"' "$os_detect_lib"
    assert_failure
    run grep -E '^[[:space:]]+target_home="\$\{TARGET_HOME:-\}"' "$os_detect_lib"
    assert_failure
}

@test "doctor manifest checks do not let current HOME override explicit TARGET_HOME" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local target_home
    local stale_home

    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"

    eval "$(sed -n '/^_acfs_doctor_system_binary_path()/,/^}$/p' "$doctor_lib")"
    eval "$(sed -n '/^_acfs_doctor_run_bounded()/,/^}$/p' "$doctor_lib")"
    eval "$(sed -n '/^_doctor_run_manifest_check()/,/^}/p' "$doctor_lib")"
    DEEP_CHECK_TIMEOUT=15

    _acfs_doctor_sanitize_abs_nonroot_path() {
        local path_value="${1:-}"
        [[ -n "$path_value" ]] || return 1
        path_value="${path_value%/}"
        [[ -n "$path_value" ]] || return 1
        [[ "$path_value" == /* ]] || return 1
        [[ "$path_value" != "/" ]] || return 1
        printf '%s\n' "$path_value"
    }

    _acfs_doctor_getent_passwd_entry() {
        return 1
    }

    _acfs_doctor_resolve_current_user() {
        printf 'acfstestuser\n'
    }

    _acfs_doctor_validate_bin_dir_for_home() {
        return 1
    }

    log_error() {
        printf '%s\n' "$*" >&2
    }

    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$target_home"
    export _acfs_doctor_current_home="$stale_home"

    run _doctor_run_manifest_check current 'printf "TARGET_HOME=%s\n" "$TARGET_HOME"'
    assert_success
    assert_output "TARGET_HOME=$target_home"

    export TARGET_HOME="$stale_home"
    run _doctor_run_manifest_check current 'printf "TARGET_HOME=%s\n" "$TARGET_HOME"'
    assert_success
    assert_output "TARGET_HOME=$stale_home"
}

@test "fresh-vps heuristic does not let current HOME override explicit TARGET_HOME" {
    local os_detect_lib="$PROJECT_ROOT/scripts/lib/os_detect.sh"
    local target_home
    local stale_home

    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    printf '# default ubuntu profile\n' >"$target_home/.bashrc"
    printf '# ACFS managed profile\n' >"$stale_home/.bashrc"

    run bash -c '
        set -euo pipefail
        os_detect_lib="$1"
        target_home="$2"
        stale_home="$3"

        eval "$(sed -n "/^is_fresh_vps()/,/^}/p" "$os_detect_lib")"

        os_detect_getent_passwd_entry() {
            return 1
        }

        os_detect_resolve_current_user() {
            printf "acfstestuser\n"
        }

        log_detail() {
            :
        }

        command() {
            if [[ "${1:-}" == "-v" && "${2:-}" == "git" ]]; then
                return 1
            fi
            builtin command "$@"
        }

        dpkg() {
            local i
            for ((i = 0; i < 600; i++)); do
                printf "pkg\n"
            done
        }

        export TARGET_USER="acfstestuser"
        export TARGET_HOME="$target_home"
        export HOME="$stale_home"

        is_fresh_vps
    ' _ "$os_detect_lib" "$target_home" "$stale_home"
    assert_success

    run bash -c '
        set -euo pipefail
        os_detect_lib="$1"
        stale_home="$2"

        eval "$(sed -n "/^is_fresh_vps()/,/^}/p" "$os_detect_lib")"

        os_detect_getent_passwd_entry() {
            return 1
        }

        os_detect_resolve_current_user() {
            printf "acfstestuser\n"
        }

        log_detail() {
            :
        }

        command() {
            if [[ "${1:-}" == "-v" && "${2:-}" == "git" ]]; then
                return 1
            fi
            builtin command "$@"
        }

        dpkg() {
            local i
            for ((i = 0; i < 600; i++)); do
                printf "pkg\n"
            done
        }

        export TARGET_USER="acfstestuser"
        export TARGET_HOME="$stale_home"
        export HOME="$stale_home"

        is_fresh_vps
    ' _ "$os_detect_lib" "$stale_home"
    assert_failure
}

@test "read-only context helpers repair stale TARGET_HOME for current target user" {
    local current_user
    local current_home
    local stale_home
    local label
    local script
    local prepare_cmd
    local target_var
    local failures=""

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    current_home="$(command getent passwd "$current_user" 2>/dev/null | cut -d: -f6)"
    [[ -n "$current_user" && -n "$current_home" ]] || skip "Could not resolve current user home"
    stale_home="$(create_temp_dir)"

    while IFS='|' read -r label script prepare_cmd target_var; do
        [[ -n "$label" ]] || continue
        run env \
            TARGET_USER="$current_user" \
            TARGET_HOME="$stale_home" \
            HOME="$stale_home" \
            PATH="/usr/bin:/bin" \
            bash -c '
                set -euo pipefail
                source "$1"
                eval "$2"
                printf "%s\n" "${!3}"
            ' _ "$script" "$prepare_cmd" "$target_var"

        if [[ "$status" -ne 0 || "$output" != "$current_home" ]]; then
            printf -v failures '%s%s: status=%s output=%s\n' "$failures" "$label" "$status" "$output"
        fi
    done <<EOF
status|$PROJECT_ROOT/scripts/lib/status.sh|_status_prepare_context|TARGET_HOME
info|$PROJECT_ROOT/scripts/lib/info.sh|info_prepare_context|TARGET_HOME
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|prepare_target_context|TARGET_HOME
smoke|$PROJECT_ROOT/scripts/lib/smoke_test.sh|:|_SMOKE_TARGET_HOME
EOF

    if [[ -n "$failures" ]]; then
        printf '%s' "$failures" >&2
        return 1
    fi
}

@test "read-only explicit target resolvers fail closed for unresolved target user with stale TARGET_HOME" {
    local stale_home
    local label
    local script
    local func
    local failures=""

    stale_home="$(create_temp_dir)"

    while IFS='|' read -r label script func; do
        [[ -n "$label" ]] || continue
        run env \
            TARGET_USER="missinguser" \
            TARGET_HOME="$stale_home" \
            HOME="$stale_home" \
            PATH="/usr/bin:/bin" \
            bash -c '
                set -euo pipefail
                source "$1" >/dev/null
                "$2"
            ' _ "$script" "$func"

        if [[ "$status" -eq 0 || -n "$output" ]]; then
            printf -v failures '%s%s: status=%s output=%s\n' "$failures" "$label" "$status" "$output"
        fi
    done <<EOF
status|$PROJECT_ROOT/scripts/lib/status.sh|_status_resolve_explicit_target_home
support|$PROJECT_ROOT/scripts/lib/support.sh|support_resolve_explicit_target_home
cheatsheet|$PROJECT_ROOT/scripts/lib/cheatsheet.sh|cheatsheet_resolve_explicit_target_home
continue|$PROJECT_ROOT/scripts/lib/continue.sh|continue_resolve_explicit_target_home
changelog|$PROJECT_ROOT/scripts/lib/changelog.sh|changelog_resolve_explicit_target_home
info|$PROJECT_ROOT/scripts/lib/info.sh|info_resolve_explicit_target_home
dashboard|$PROJECT_ROOT/scripts/lib/dashboard.sh|dashboard_resolve_explicit_target_home
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|resolve_explicit_target_home
onboard|$PROJECT_ROOT/packages/onboard/onboard.sh|onboard_resolve_explicit_runtime_home
EOF

    if [[ -n "$failures" ]]; then
        printf '%s' "$failures" >&2
        return 1
    fi
}

@test "sourced current-home helpers prefer passwd home over stale HOME" {
    local current_user
    local current_home
    local stale_home
    local label
    local script
    local target_var
    local failures=""

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    current_home="$(command getent passwd "$current_user" 2>/dev/null | cut -d: -f6)"
    [[ -n "$current_user" && -n "$current_home" ]] || skip "Could not resolve current user home"
    stale_home="$(create_temp_dir)"

    while IFS='|' read -r label script target_var; do
        [[ -n "$label" ]] || continue
        run env \
            TARGET_USER="$current_user" \
            TARGET_HOME="$stale_home" \
            HOME="$stale_home" \
            PATH="/usr/bin:/bin" \
            bash -c '
                set -euo pipefail
                source "$1" >/dev/null
                printf "%s\n" "${!2}"
            ' _ "$script" "$target_var"

        if [[ "$status" -ne 0 || "$output" != "$current_home" ]]; then
            printf -v failures '%s%s: status=%s output=%s\n' "$failures" "$label" "$status" "$output"
        fi
    done <<EOF
support|$PROJECT_ROOT/scripts/lib/support.sh|_SUPPORT_CURRENT_HOME
status|$PROJECT_ROOT/scripts/lib/status.sh|_STATUS_CURRENT_HOME
dashboard|$PROJECT_ROOT/scripts/lib/dashboard.sh|_DASHBOARD_CURRENT_HOME
info|$PROJECT_ROOT/scripts/lib/info.sh|_INFO_CURRENT_HOME
continue|$PROJECT_ROOT/scripts/lib/continue.sh|_CONTINUE_CURRENT_HOME
cheatsheet|$PROJECT_ROOT/scripts/lib/cheatsheet.sh|_CHEATSHEET_CURRENT_HOME
changelog|$PROJECT_ROOT/scripts/lib/changelog.sh|_CHANGELOG_CURRENT_HOME
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|_EXPORT_CURRENT_HOME
smoke|$PROJECT_ROOT/scripts/lib/smoke_test.sh|_SMOKE_CURRENT_HOME
EOF

    if [[ -n "$failures" ]]; then
        printf '%s' "$failures" >&2
        return 1
    fi
}

@test "read-only helper home_for_user functions prefer passwd over stale current home" {
    local passwd_home
    local stale_home
    local label
    local script
    local sanitize_func
    local passwd_func
    local home_func
    local current_func
    local getent_func
    local current_home_var
    local expected_output
    local failures=""

    passwd_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    expected_output="${passwd_home}"$'\n'"${stale_home}"

    while IFS='|' read -r label script sanitize_func passwd_func home_func current_func getent_func current_home_var; do
        [[ -n "$label" ]] || continue

        run env HOME="$stale_home" PATH="/usr/bin:/bin" bash -s -- \
            "$script" "$sanitize_func" "$passwd_func" "$home_func" \
            "$current_func" "$getent_func" "$current_home_var" \
            "$passwd_home" "$stale_home" <<'EOF'
set -euo pipefail

script="$1"
sanitize_func="$2"
passwd_func="$3"
home_func="$4"
current_func="$5"
getent_func="$6"
current_home_var="$7"
passwd_home="$8"
stale_home="$9"

export ACFS_TEST_CURRENT_USER="tester"
export ACFS_TEST_PASSWD_HOME="$passwd_home"

eval "$(sed -n "/^${sanitize_func}()/,/^}$/p" "$script")"
eval "$(sed -n "/^${passwd_func}()/,/^}$/p" "$script")"
eval "$(sed -n "/^${home_func}()/,/^}$/p" "$script")"
eval "${current_func}() { printf '%s\n' \"\$ACFS_TEST_CURRENT_USER\"; }"
eval "${getent_func}() { if [[ \"\${1:-}\" == \"\$ACFS_TEST_CURRENT_USER\" ]]; then printf '%s:x:1000:1000::%s:/bin/bash\n' \"\$ACFS_TEST_CURRENT_USER\" \"\$ACFS_TEST_PASSWD_HOME\"; return 0; fi; return 1; }"

printf -v "$current_home_var" '%s' "$stale_home"
"$home_func" "$ACFS_TEST_CURRENT_USER"

eval "${getent_func}() { return 1; }"
"$home_func" "$ACFS_TEST_CURRENT_USER"
EOF

        if [[ "$status" -ne 0 || "$output" != "$expected_output" ]]; then
            printf -v failures '%s%s: status=%s output=%s\n' "$failures" "$label" "$status" "$output"
        fi
    done <<EOF
support|$PROJECT_ROOT/scripts/lib/support.sh|support_sanitize_abs_nonroot_path|support_passwd_home_from_entry|support_home_for_user|support_resolve_current_user|support_getent_passwd_entry|_SUPPORT_CURRENT_HOME
status|$PROJECT_ROOT/scripts/lib/status.sh|_status_sanitize_abs_nonroot_path|_status_passwd_home_from_entry|_status_home_for_user|_status_resolve_current_user|_status_getent_passwd_entry|_STATUS_CURRENT_HOME
info|$PROJECT_ROOT/scripts/lib/info.sh|info_sanitize_abs_nonroot_path|info_passwd_home_from_entry|info_home_for_user|info_resolve_current_user|info_getent_passwd_entry|_INFO_CURRENT_HOME
continue|$PROJECT_ROOT/scripts/lib/continue.sh|continue_sanitize_abs_nonroot_path|continue_passwd_home_from_entry|home_for_user|continue_resolve_current_user|continue_getent_passwd_entry|_CONTINUE_CURRENT_HOME
changelog|$PROJECT_ROOT/scripts/lib/changelog.sh|changelog_sanitize_abs_nonroot_path|changelog_passwd_home_from_entry|changelog_home_for_user|changelog_resolve_current_user|changelog_getent_passwd_entry|_CHANGELOG_CURRENT_HOME
export-config|$PROJECT_ROOT/scripts/lib/export-config.sh|export_sanitize_abs_nonroot_path|export_passwd_home_from_entry|home_for_user|export_resolve_current_user|export_getent_passwd_entry|_EXPORT_CURRENT_HOME
EOF

    if [[ -n "$failures" ]]; then
        printf '%s' "$failures" >&2
        return 1
    fi
}

@test "doctor.sh: ensure_path restores system PATH when empty" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local test_home="$BATS_TEST_TMPDIR/doctor-home"
    local expected_path=""
    mkdir -p "$test_home/.local/bin" "$test_home/.acfs/bin" "$test_home/google-cloud-sdk/bin"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_sanitize_abs_nonroot_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_system_binary_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_getent_passwd_entry()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_passwd_home_from_entry()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_validate_bin_dir_for_home()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^ensure_path()/,/^}$/p' "$doctor_lib")"

    export TARGET_HOME="$test_home"
    export ACFS_BIN_DIR=""
    _acfs_doctor_current_home="$test_home"
    # shellcheck disable=SC2123
    PATH=""
    ensure_path

    expected_path="$test_home/.local/bin:$test_home/.acfs/bin:$test_home/google-cloud-sdk/bin:/usr/local/sbin:/usr/local/bin:/usr/local/go/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
    [ "$PATH" = "$expected_path" ]
}

@test "doctor.sh: runtime path includes hardened system PATH once when PATH is empty" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local test_home="$BATS_TEST_TMPDIR/doctor-runtime-home"
    local original_path="${PATH-}"
    mkdir -p "$test_home/.local/bin" "$test_home/.acfs/bin" "$test_home/google-cloud-sdk/bin"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_sanitize_abs_nonroot_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_runtime_home()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_runtime_path()/,/^}$/p' "$doctor_lib")"

    export TARGET_HOME="$test_home"
    export ACFS_HOME=""
    export ACFS_BIN_DIR=""
    _acfs_doctor_current_home="$test_home"
    # shellcheck disable=SC2123
    PATH=""

    run doctor_runtime_path
    PATH="${original_path:-/usr/bin:/bin}"
    assert_success
    [ "$output" = "$test_home/.local/bin:$test_home/.acfs/bin:$test_home/.bun/bin:$test_home/.cargo/bin:$test_home/.atuin/bin:$test_home/go/bin:$test_home/google-cloud-sdk/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin" ]
}

@test "update.sh: target path includes google cloud sdk bin and hardened system PATH" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"
    local target_home="$BATS_TEST_TMPDIR/update-target-home"
    mkdir -p "$target_home"

    run env HOME="$target_home" PATH="/usr/bin:/bin" /bin/bash -c 'source "$1"; ACFS_BIN_DIR=""; PATH=""; update_target_path "$2"' _ "$update" "$target_home"
    assert_success
    [ "$output" = "$target_home/.local/bin:$target_home/.acfs/bin:$target_home/.bun/bin:$target_home/.cargo/bin:$target_home/.atuin/bin:$target_home/go/bin:$target_home/google-cloud-sdk/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin" ]
}

@test "update.sh: run_in_target_context rejects unresolved target_home before sudo" {
    local sudo_log="$BATS_TEST_TMPDIR/update-sudo.log"
    : > "$sudo_log"

    export TARGET_USER="missinguser"
    export TARGET_HOME="/"

    getent() {
        return 2
    }

    sudo() {
        echo "sudo-called=$*" >> "$sudo_log"
        return 0
    }

    run update_run_in_target_context "" printf unreachable
    assert_failure
    assert_output --partial "Unable to resolve TARGET_HOME for 'missinguser'; export TARGET_HOME explicitly"

    run cat "$sudo_log"
    assert_success
    assert_output ""
}

@test "doctor.sh: binary helper ignores current-shell-only PATH entries" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"

    init_stub_dir

    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_binary_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_binary_exists()/,/^}$/p' "$doctor_lib")"

    doctor_runtime_home() {
        printf '%s\n' "$TARGET_HOME"
    }

    export TARGET_HOME="$HOME/target-home"
    export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    mkdir -p "$ACFS_BIN_DIR"

    cat > "$STUB_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
echo "current-shell-only-tool"
EOF
    chmod +x "$STUB_DIR/current-shell-only-tool"
    export PATH="$STUB_DIR:/usr/bin:/bin"

    run doctor_binary_path "current-shell-only-tool"
    assert_failure

    run doctor_binary_exists "current-shell-only-tool"
    assert_failure

    cat > "$ACFS_BIN_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
echo "target-local-tool"
EOF
    chmod +x "$ACFS_BIN_DIR/current-shell-only-tool"

    run doctor_binary_path "current-shell-only-tool"
    assert_success
    assert_output "$ACFS_BIN_DIR/current-shell-only-tool"

    run doctor_binary_exists "current-shell-only-tool"
    assert_success
}

@test "doctor.sh: check_command ignores current-shell-only PATH entries" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"

    init_stub_dir

    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_system_binary_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^_acfs_doctor_run_bounded()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_binary_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_binary_exists()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_version_probe()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^get_version_line()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_report_version_failure()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_skip_unselected_check()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^check_command()/,/^}$/p' "$doctor_lib")"

    doctor_runtime_home() {
        printf '%s\n' "$TARGET_HOME"
    }

    check() {
        printf '%s|%s|%s|%s|%s\n' "$1" "$2" "$3" "${4:-}" "${5:-}"
    }

    export TARGET_HOME="$HOME/target-home"
    export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    ACFS_STATE_SELECTION_MODE=legacy
    DOCTOR_VERSION_TIMEOUT=2
    mkdir -p "$ACFS_BIN_DIR"

    cat > "$STUB_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "current-shell-only-tool 9.9.9"
  exit 0
fi
echo "current-shell-only-tool"
EOF
    chmod +x "$STUB_DIR/current-shell-only-tool"
    export PATH="$STUB_DIR:/usr/bin:/bin"

    run check_command "test.id" "Tool Label" "current-shell-only-tool" "fix me"
    assert_success
    assert_output 'test.id|Tool Label|fail|not found|fix me'

    cat > "$ACFS_BIN_DIR/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "target-local-tool 1.2.3"
  exit 0
fi
echo "target-local-tool"
EOF
    chmod +x "$ACFS_BIN_DIR/current-shell-only-tool"

    run check_command "test.id" "Tool Label" "current-shell-only-tool" "fix me"
    assert_success
    assert_output 'test.id|Tool Label (target-local-tool 1.2.3)|pass|installed|'
}

@test "doctor.sh: agent mail CLI helper ignores current-shell am and direct install without shim" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"

    init_stub_dir

    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_binary_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_agent_mail_cli_path()/,/^}$/p' "$doctor_lib")"

    doctor_runtime_home() {
        printf '%s\n' "$TARGET_HOME"
    }

    export TARGET_HOME="$HOME/target-home"
    export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    mkdir -p "$TARGET_HOME/mcp_agent_mail" "$ACFS_BIN_DIR"

    cat > "$STUB_DIR/am" <<'EOF'
#!/usr/bin/env bash
echo "current-shell am"
EOF
    chmod +x "$STUB_DIR/am"
    export PATH="$STUB_DIR:/usr/bin:/bin"

    cat > "$TARGET_HOME/mcp_agent_mail/am" <<'EOF'
#!/usr/bin/env bash
echo "direct install"
EOF
    chmod +x "$TARGET_HOME/mcp_agent_mail/am"

    run doctor_agent_mail_cli_path
    # A fleet host may already have a legitimate system-wide am. The
    # contract excludes the caller's PATH and the unshimmed checkout, not
    # the fixed trusted system directories. Never execute any real am here.
    if [[ "$status" -eq 0 ]]; then
        case "$output" in
            /usr/local/bin/am|/usr/local/sbin/am|/usr/bin/am|/bin/am|/usr/sbin/am|/sbin/am|/snap/bin/am)
                [[ -x "$output" ]] || fail "resolved system am is not executable"
                ;;
            *) fail "resolved an untrusted or unshimmed am: $output" ;;
        esac
    else
        assert_failure
        assert_output ""
    fi

    cat > "$ACFS_BIN_DIR/am" <<'EOF'
#!/usr/bin/env bash
echo "target shim"
EOF
    chmod +x "$ACFS_BIN_DIR/am"

    run doctor_agent_mail_cli_path
    assert_success
    assert_output "$ACFS_BIN_DIR/am"
}

@test "doctor.sh: agent mail doctor check uses target CLI instead of current-shell am" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"

    init_stub_dir

    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_binary_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^doctor_agent_mail_cli_path()/,/^}$/p' "$doctor_lib")"
    # shellcheck disable=SC1090
    eval "$(sed -n '/^agent_mail_doctor_check_json()/,/^}$/p' "$doctor_lib")"

    doctor_runtime_home() {
        printf '%s\n' "$TARGET_HOME"
    }

    run_with_timeout() {
        local _timeout="$1"
        local _description="$2"
        shift 2
        "$@"
    }

    export DEEP_CHECK_TIMEOUT=5
    export TARGET_HOME="$HOME/target-home"
    export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    mkdir -p "$ACFS_BIN_DIR"

    cat > "$STUB_DIR/am" <<'EOF'
#!/usr/bin/env bash
: > "$HOME/global-am-used"
echo '{"healthy":false,"source":"global"}'
EOF
    chmod +x "$STUB_DIR/am"
    export PATH="$STUB_DIR:/usr/bin:/bin"

    cat > "$ACFS_BIN_DIR/am" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "doctor" && "${2:-}" == "check" && "${3:-}" == "--json" ]]; then
  echo '{"healthy":true,"source":"target"}'
  exit 0
fi
exit 1
EOF
    chmod +x "$ACFS_BIN_DIR/am"

    run agent_mail_doctor_check_json
    assert_success
    assert_output '{"healthy":true,"source":"target"}'
    [[ ! -f "$HOME/global-am-used" ]]
}

@test "doctor.sh: default Agent Mail stack check ignores mailbox doctor failures after service proof" {
    local doctor_lib="$PROJECT_ROOT/scripts/lib/doctor.sh"
    local checks="$BATS_TEST_TMPDIR/checks.out"
    local doctor_called="$BATS_TEST_TMPDIR/agent-mail-doctor-called"

    init_stub_dir

    cat > "$STUB_DIR/curl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *"/health/readiness"*|*"/health"*)
    printf '%s\n' '{"status":"ready"}'
    ;;
esac
exit 0
EOF
    cat > "$STUB_DIR/id" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "-u" ]]; then
  printf '1000\n'
  exit 0
fi
exit 1
EOF
    cat > "$STUB_DIR/systemctl" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--user" && "${2:-}" == "show-environment" ]]; then
  exit 0
fi
if [[ "${1:-}" == "--user" && "${2:-}" == "is-active" && "${3:-}" == "--quiet" && "${4:-}" == "agent-mail.service" ]]; then
  exit 0
fi
exit 1
EOF
    chmod +x "$STUB_DIR/curl" "$STUB_DIR/id" "$STUB_DIR/systemctl"

    # shellcheck disable=SC1090
    eval "$(sed -n '/^check_stack()/,/^}$/p' "$doctor_lib")"

    section() { :; }
    check_command() { :; }
    blank_line() { :; }
    check_dcg_hook_status() {
        check "stack.dcg" "DCG" "pass" "installed"
    }
    check() {
        printf '%s|%s|%s|%s|%s\n' "${1:-}" "${2:-}" "${3:-}" "${4:-}" "${5:-}" >> "$checks"
    }
    doctor_binary_path() {
        case "${1:-}" in
            am|ubs|bv|cass|ru) printf '%s/%s\n' "$STUB_DIR" "$1" ;;
            *) return 1 ;;
        esac
    }
    doctor_binary_exists() {
        [[ "${1:-}" == "cass" ]]
    }
    doctor_agent_mail_cli_path() {
        printf '%s/am\n' "$STUB_DIR"
    }
    get_version_line() {
        printf 'am 0.2.51\n'
    }
    fix_for_module() {
        printf 'fix %s\n' "${1:-}"
    }
    _acfs_doctor_system_binary_path() {
        case "${1:-}" in
            curl|id|systemctl) printf '%s/%s\n' "$STUB_DIR" "$1" ;;
            *) return 1 ;;
        esac
    }
    doctor_runtime_home() {
        printf '%s\n' "$TARGET_HOME"
    }
    agent_mail_doctor_check_json() {
        : > "$doctor_called"
        printf '{"healthy":false}\n'
    }

    export TARGET_HOME="$HOME/target-home"
    export DEEP_MODE=false

    run check_stack
    assert_success

    run grep -F 'stack.mcp_agent_mail|MCP Agent Mail (am 0.2.51)|pass|service healthy|' "$checks"
    assert_success
    [[ ! -f "$doctor_called" ]]
}

@test "update_retry_max_attempts: defaults malformed values and clamps zero" {
    unset ACFS_UPDATE_RETRY_MAX_ATTEMPTS
    run update_retry_max_attempts
    assert_success
    assert_output "3"

    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=bogus
    run update_retry_max_attempts
    assert_success
    assert_output "3"

    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=0
    run update_retry_max_attempts
    assert_success
    assert_output "1"

    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=2
    run update_retry_max_attempts
    assert_success
    assert_output "2"

    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=08
    run update_retry_max_attempts
    assert_success
    assert_output "8"

    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=999
    run update_retry_max_attempts
    assert_success
    assert_output "20"
}

@test "update_retry_sleep_seconds: defaults malformed values and preserves zero override" {
    unset ACFS_UPDATE_RETRY_SLEEP_SECONDS
    run update_retry_sleep_seconds 3
    assert_success
    assert_output "6"

    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=bogus
    run update_retry_sleep_seconds 3
    assert_success
    assert_output "6"

    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=-1
    run update_retry_sleep_seconds 3
    assert_success
    assert_output "6"

    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
    run update_retry_sleep_seconds 3
    assert_success
    assert_output "0"

    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=08
    run update_retry_sleep_seconds 3
    assert_success
    assert_output "8"

    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=9999
    run update_retry_sleep_seconds 3
    assert_success
    assert_output "300"
}

@test "update_retry_sleep_seconds: normalizes direct attempt argument before fallback" {
    unset ACFS_UPDATE_RETRY_SLEEP_SECONDS

    run update_retry_sleep_seconds 08
    assert_success
    assert_output "16"

    run update_retry_sleep_seconds 9999
    assert_success
    assert_output "40"

    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=bogus
    run update_retry_sleep_seconds 9999
    assert_success
    assert_output "40"
}

@test "update_run_command_capture_with_retry: malformed retry sleep still retries transient failure" {
    init_stub_dir
    export PATH="$STUB_DIR:$PATH"
    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=2
    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=bogus
    UPDATE_LOG_FILE="$HOME/update.log"

    cat > "$STUB_DIR/transient-capture" <<'EOF'
#!/usr/bin/env bash
attempts_file="$HOME/transient-capture-attempts"
attempts=0
if [[ -f "$attempts_file" ]]; then
  attempts="$(cat "$attempts_file")"
fi
attempts=$((attempts + 1))
printf '%s\n' "$attempts" > "$attempts_file"
if [[ "$attempts" -eq 1 ]]; then
  echo "download failed: rate limit exceeded" >&2
  exit 7
fi
exit 0
EOF
    chmod +x "$STUB_DIR/transient-capture"

    sleep() {
        printf '%s\n' "$1" > "$HOME/capture-sleep"
    }

    run update_run_command_capture_with_retry "captured command" transient-capture

    assert_success
    [[ "$(cat "$HOME/transient-capture-attempts")" == "2" ]]
    [[ "$(cat "$HOME/capture-sleep")" == "2" ]]
}

@test "update_run_command_capture_with_retry: zero retry max still runs once and fails" {
    init_stub_dir
    export PATH="$STUB_DIR:$PATH"
    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=0
    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
    UPDATE_LOG_FILE="$HOME/update.log"

    cat > "$STUB_DIR/fail-capture" <<'EOF'
#!/usr/bin/env bash
attempts_file="$HOME/capture-attempts"
attempts=0
if [[ -f "$attempts_file" ]]; then
  attempts="$(cat "$attempts_file")"
fi
attempts=$((attempts + 1))
printf '%s\n' "$attempts" > "$attempts_file"
echo "ordinary failure" >&2
exit 7
EOF
    chmod +x "$STUB_DIR/fail-capture"

    run update_run_command_capture_with_retry "captured command" fail-capture

    [[ "$status" -eq 7 ]]
    [[ "$(cat "$HOME/capture-attempts")" == "1" ]]
}

@test "run_cmd_attempt_with_retry: zero retry max still runs once and fails" {
    init_stub_dir
    export PATH="$STUB_DIR:$PATH"
    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=0
    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0

    cat > "$STUB_DIR/fail-retry" <<'EOF'
#!/usr/bin/env bash
attempts_file="$HOME/retry-attempts"
attempts=0
if [[ -f "$attempts_file" ]]; then
  attempts="$(cat "$attempts_file")"
fi
attempts=$((attempts + 1))
printf '%s\n' "$attempts" > "$attempts_file"
echo "ordinary failure" >&2
exit 9
EOF
    chmod +x "$STUB_DIR/fail-retry"

    run run_cmd_attempt_with_retry "zero max fallback" fail-retry

    [[ "$status" -eq 9 ]]
    [[ "$(cat "$HOME/retry-attempts")" == "1" ]]
}

@test "run_cmd_bun_with_retry: honors configured retry max and sleep" {
    init_stub_dir
    export PATH="$STUB_DIR:$PATH"
    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=2
    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    cat > "$STUB_DIR/fail-bun" <<'EOF'
#!/usr/bin/env bash
attempts_file="$HOME/bun-retry-attempts"
attempts=0
if [[ -f "$attempts_file" ]]; then
  attempts="$(cat "$attempts_file")"
fi
attempts=$((attempts + 1))
printf '%s\n' "$attempts" > "$attempts_file"
echo "download failed: rate limit exceeded" >&2
exit 7
EOF
    chmod +x "$STUB_DIR/fail-bun"

    sleep() {
        printf '%s\n' "$1" >> "$HOME/bun-retry-sleeps"
    }

    run_cmd_bun_with_retry "Bun transient command" fail-bun

    [[ "$(cat "$HOME/bun-retry-attempts")" == "2" ]]
    [[ "$(cat "$HOME/bun-retry-sleeps")" == "0" ]]
    [[ "$SUCCESS_COUNT" -eq 0 ]]
    [[ "$FAIL_COUNT" -eq 1 ]]
}

@test "update_agents: Codex fallback failure honors abort-on-failure" {
    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    FORCE_MODE=false
    ABORT_ON_FAILURE=true
    UPDATE_AGENTS=true
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    update_target_user() { printf 'tester\n'; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_binary_path() {
        case "${1:-}" in
            bun) printf '%s\n' "$HOME/.local/bin/bun" ;;
            *) return 1 ;;
        esac
    }
    update_binary_exists() {
        [[ "${1:-}" == "codex" ]]
    }
    get_version() { printf 'unknown\n'; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_run_in_target_context() {
        local attempts_file="$HOME/codex-update-attempts"
        local attempts=0
        if [[ -f "$attempts_file" ]]; then
            attempts="$(cat "$attempts_file")"
        fi
        attempts=$((attempts + 1))
        printf '%s\n' "$attempts" > "$attempts_file"
        echo "codex install failed" >&2
        return 17
    }
    sleep() { :; }

    run update_agents

    assert_failure
    assert_output --partial "Aborting due to failure (--abort-on-failure)"
    [[ "$(cat "$HOME/codex-update-attempts")" == "3" ]]
}

setup_missing_bun_update_fixture() {
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    FORCE_MODE=false
    ABORT_ON_FAILURE=false
    UPDATE_AGENTS=true
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    update_target_user() { printf 'tester\n'; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_binary_path() { return 1; }
    get_version() { printf 'unknown\n'; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_run_in_target_context() {
        printf '%s\n' "$*" >> "$HOME/agent-update-calls"
    }
}

@test "update_agents: missing Bun without Codex is one Codex skip line" {
    setup_missing_bun_update_fixture
    update_binary_exists() { return 1; }

    run update_agents

    [[ "$(grep -c 'Bun not installed' "$HOME/update.log")" == "1" ]]
    [[ "$(grep -c 'Codex CLI' "$HOME/update.log")" == "1" ]]
    grep -q '\[skip\] Codex CLI - not installed; Bun not installed either' "$HOME/update.log"
    run grep -q '\[fail\]' "$HOME/update.log"
    assert_failure
}

@test "update_agents: missing Bun with Codex installed is one Codex failure line" {
    setup_missing_bun_update_fixture
    update_binary_exists() { [[ "${1:-}" == "codex" ]]; }

    run update_agents

    [[ "$(grep -c 'Bun not installed' "$HOME/update.log")" == "1" ]]
    [[ "$(grep -c 'Codex CLI' "$HOME/update.log")" == "1" ]]
    grep -q '\[fail\] Codex CLI - Bun not installed (required for Codex updates)' "$HOME/update.log"
    [[ ! -f "$HOME/agent-update-calls" ]] || ! grep -q 'codex' "$HOME/agent-update-calls"
}

setup_opencode_update_fixture() {
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    FORCE_MODE=false
    ABORT_ON_FAILURE=false
    UPDATE_AGENTS=true
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0
    mkdir -p "$HOME/.local/bin"

    update_target_user() { printf 'tester\n'; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_binary_exists() { [[ "${1:-}" == "opencode" ]]; }
    update_binary_path() {
        [[ "${1:-}" == "opencode" ]] && printf '%s\n' "$HOME/.local/bin/opencode"
    }
    update_system_binary_path() {
        if [[ "${1:-}" == timeout ]]; then
            printf '/usr/bin/timeout\n'
        else
            _update_early_system_binary_path "$@"
        fi
    }
    get_version() { printf 'unknown\n'; }
    capture_version_before() { :; }
    capture_version_after() { return 1; }
    update_run_in_target_context() {
        shift
        printf '%s\n' "$*" >> "$HOME/opencode-calls"
    }
}

@test "update_agents: OpenCode behind an Omarchy mise wrapper is skipped, not upgraded" {
    setup_opencode_update_fixture
    printf '#!/bin/bash\nmise use -g --quiet "opencode" || exit 1\nexec mise x "opencode" -- "opencode" "$@"\n' \
        > "$HOME/.local/bin/opencode"

    run update_agents

    # Other agent maintenance may prepare the target bin directory. The
    # mise-owned OpenCode command itself must never be invoked for an upgrade.
    if [[ -f "$HOME/opencode-calls" ]]; then
        run grep -F -- "$HOME/.local/bin/opencode" "$HOME/opencode-calls"
        assert_failure
    fi
    grep -q "\[skip\] OpenCode - managed by a mise wrapper" "$HOME/update.log"
}

@test "update_agents: OpenCode upgrade runs under a hard timeout" {
    setup_opencode_update_fixture
    printf '#!/bin/bash\necho opencode\n' > "$HOME/.local/bin/opencode"

    run update_agents

    grep -qx "/usr/bin/timeout --kill-after=30s 600 $HOME/.local/bin/opencode upgrade" "$HOME/opencode-calls"
}

@test "update_zoxide: retries transient reinstall failures before succeeding" {
    init_stub_dir
    export PATH="$STUB_DIR:$PATH"
    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=2
    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    YES_MODE=false
    ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    # update_tool_binary_path never consults PATH; it looks in the target
    # home's bin dirs, so the stub must live there rather than on PATH.
    mkdir -p "$HOME/.local/bin"
    cat > "$HOME/.local/bin/zoxide" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "zoxide 0.9.9"
else
  echo "zoxide 0.9.9"
fi
EOF
    chmod +x "$HOME/.local/bin/zoxide"

    update_require_security() {
        return 0
    }

    update_run_verified_installer() {
        local attempts_file="$HOME/zoxide-attempts"
        local attempts=0
        if [[ -f "$attempts_file" ]]; then
            attempts="$(cat "$attempts_file")"
        fi
        attempts=$((attempts + 1))
        printf '%s\n' "$attempts" > "$attempts_file"
        if [[ "$attempts" -lt 2 ]]; then
            echo "download failed: rate limit exceeded" >&2
            return 1
        fi
        return 0
    }

    update_zoxide

    [[ "$(cat "$HOME/zoxide-attempts")" == "2" ]]
    [[ "$SUCCESS_COUNT" -eq 1 ]]
    [[ "$FAIL_COUNT" -eq 0 ]]
}

@test "update_zoxide: skips transient reinstall failure when existing binary remains healthy" {
    init_stub_dir
    export PATH="$STUB_DIR:$PATH"
    export ACFS_UPDATE_RETRY_MAX_ATTEMPTS=1
    export ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
    QUIET=true
    VERBOSE=false
    DRY_RUN=false
    YES_MODE=false
    ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/update.log"
    SUCCESS_COUNT=0
    FAIL_COUNT=0
    SKIP_COUNT=0

    # update_tool_binary_path never consults PATH; it looks in the target
    # home's bin dirs, so the stub must live there rather than on PATH.
    mkdir -p "$HOME/.local/bin"
    cat > "$HOME/.local/bin/zoxide" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "zoxide 0.9.9"
else
  echo "zoxide 0.9.9"
fi
EOF
    chmod +x "$HOME/.local/bin/zoxide"

    update_require_security() {
        return 0
    }

    update_run_verified_installer() {
        : > "$HOME/zoxide-installer-ran"
        echo "Error: you have exceeded GitHub's API rate limit. Please try again later." >&2
        return 1
    }

    update_zoxide

    # A "not installed" skip would satisfy the counts below without ever
    # attempting the reinstall.
    [[ -f "$HOME/zoxide-installer-ran" ]]
    [[ "$SUCCESS_COUNT" -eq 0 ]]
    [[ "$SKIP_COUNT" -eq 1 ]]
    [[ "$FAIL_COUNT" -eq 0 ]]
}

@test "update uses retry/fallback paths for transient apt and uv failures" {
    local update="$PROJECT_ROOT/scripts/lib/update.sh"

    run grep -F 'run_cmd_sudo_attempt_with_retry "apt upgrade"' "$update"
    assert_success
    run grep -F 'apt-get upgrade -y --fix-missing' "$update"
    assert_success
    run grep -F 'run_cmd_attempt_with_retry "uv self-update"' "$update"
    assert_success
    run grep -F 'update_run_verified_installer_with_shell_repair "uv verified installer fallback" "uv" update_repair_uv_install' "$update"
    assert_success
}


@test "update_preferred_user_bin_dir: ignores stale other-user ACFS_BIN_DIR" {
    local current_home
    local target_home
    local stale_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"

    mkdir -p "$stale_home/.local/bin"

    export HOME="$current_home"
    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$target_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"
    export TEST_UPDATE_TARGET_HOME="$target_home"
    unset ACFS_STATE_FILE
    unset ACFS_HOME

    update_getent_passwd_entry() {
        if [[ "${1:-}" == "acfstestuser" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$TEST_UPDATE_TARGET_HOME"
            return 0
        fi
        if [[ -z "${1:-}" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$TEST_UPDATE_TARGET_HOME"
            printf 'other:x:1001:1001::%s:/bin/bash\n' "$stale_home"
            return 0
        fi
        return 1
    }

    run update_preferred_user_bin_dir
    assert_success
    assert_output "$target_home/.local/bin"
}

@test "update_binary_path: ignores stale other-user ACFS_BIN_DIR when target binary exists" {
    local current_home
    local target_home
    local stale_home
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"

    mkdir -p "$target_home/.local/bin" "$stale_home/.local/bin"

    export HOME="$current_home"
    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$target_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"
    export TEST_UPDATE_TARGET_HOME="$target_home"
    unset ACFS_STATE_FILE
    unset ACFS_HOME

    cat > "$stale_home/.local/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "stale-home-gh"
EOF
    chmod +x "$stale_home/.local/bin/gh"

    cat > "$target_home/.local/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "target-home-gh"
EOF
    chmod +x "$target_home/.local/bin/gh"

    update_getent_passwd_entry() {
        if [[ "${1:-}" == "acfstestuser" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$TEST_UPDATE_TARGET_HOME"
            return 0
        fi
        if [[ -z "${1:-}" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$TEST_UPDATE_TARGET_HOME"
            printf 'other:x:1001:1001::%s:/bin/bash\n' "$stale_home"
            return 0
        fi
        return 1
    }

    run update_binary_path "gh"
    assert_success
    assert_output "$target_home/.local/bin/gh"
}

@test "update.sh: target path ignores stale other-user ACFS_BIN_DIR" {
    local target_home
    local stale_home
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"

    mkdir -p "$target_home/.local/bin" "$target_home/.acfs/bin" "$target_home/google-cloud-sdk/bin" "$stale_home/.local/bin"

    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$target_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"
    PATH="/usr/bin:/bin"

    getent() {
        if [[ "$1" == "passwd" && -z "${2:-}" ]]; then
            printf 'ubuntu:x:1000:1000::%s:/bin/bash\n' "$target_home"
            printf 'other:x:1001:1001::%s:/bin/bash\n' "$stale_home"
            return 0
        fi
        command getent "$@"
    }

    run update_target_path "$target_home"
    assert_success
    [[ "$output" == "$target_home/.local/bin:"* ]]
    refute_output --partial "$stale_home/.local/bin"
}

@test "update_require_security: ignores stale other-user ACFS_BIN_DIR" {
    local current_home
    local target_home
    local stale_home
    local target_marker
    local stale_marker
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    target_marker="$BATS_TEST_TMPDIR/target-security.marker"
    stale_marker="$BATS_TEST_TMPDIR/stale-security.marker"

    mkdir -p "$target_home/.local/bin" "$stale_home/.local/bin"

    cat > "$target_home/.local/bin/security.sh" <<EOF
#!/usr/bin/env bash
load_checksums() {
    : > "$target_marker"
    return 0
}
EOF
    chmod +x "$target_home/.local/bin/security.sh"

    cat > "$stale_home/.local/bin/security.sh" <<EOF
#!/usr/bin/env bash
load_checksums() {
    : > "$stale_marker"
    return 0
}
EOF
    chmod +x "$stale_home/.local/bin/security.sh"

    export HOME="$current_home"
    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$target_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"
    export ACFS_HOME="$current_home/missing-acfs"
    export TEST_UPDATE_TARGET_HOME="$target_home"
    unset ACFS_REPO_ROOT
    export CHECKSUMS_LOCAL="$current_home/checksums.yaml"
    UPDATE_SECURITY_READY=false

    refresh_checksums() {
        return 0
    }

    update_getent_passwd_entry() {
        if [[ "${1:-}" == "acfstestuser" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$TEST_UPDATE_TARGET_HOME"
            return 0
        fi
        if [[ -z "${1:-}" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$TEST_UPDATE_TARGET_HOME"
            printf 'other:x:1001:1001::%s:/bin/bash\n' "$stale_home"
            return 0
        fi
        return 1
    }

    run update_require_security
    assert_success
    [[ -f "$target_marker" ]]
    [[ ! -e "$stale_marker" ]]
}


@test "update_runtime_primary_bin_dir: fails closed for different unresolved target" {
    local current_home
    current_home="$(create_temp_dir)"

    mkdir -p "$current_home/.local/bin"

    export HOME="$current_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"
    export ACFS_BIN_DIR="$current_home/.local/bin"

    getent() {
        return 2
    }

    run update_runtime_primary_bin_dir
    assert_failure
}

@test "update_runtime_acfs_home: fails closed for different unresolved target" {
    local current_home
    current_home="$(create_temp_dir)"

    mkdir -p "$current_home/.acfs"

    export HOME="$current_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"
    export ACFS_HOME="$current_home/.acfs"

    getent() {
        return 2
    }

    run update_runtime_acfs_home
    assert_failure
}

@test "update_require_security: does not fall back to current HOME when different target is unresolved" {
    local current_home
    local bin_marker
    local acfs_marker
    current_home="$(create_temp_dir)"
    bin_marker="$BATS_TEST_TMPDIR/current-bin-security.marker"
    acfs_marker="$BATS_TEST_TMPDIR/current-acfs-security.marker"

    mkdir -p "$current_home/.local/bin" "$current_home/.acfs/scripts/lib"

    cat > "$current_home/.local/bin/security.sh" <<EOF
#!/usr/bin/env bash
load_checksums() {
    : > "$bin_marker"
    return 0
}
EOF
    chmod +x "$current_home/.local/bin/security.sh"

    cat > "$current_home/.acfs/scripts/lib/security.sh" <<EOF
#!/usr/bin/env bash
load_checksums() {
    : > "$acfs_marker"
    return 0
}
EOF
    chmod +x "$current_home/.acfs/scripts/lib/security.sh"

    export HOME="$current_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"
    export ACFS_BIN_DIR="$current_home/.local/bin"
    export ACFS_HOME="$current_home/.acfs"
    unset ACFS_REPO_ROOT
    export CHECKSUMS_LOCAL="$current_home/checksums.yaml"
    UPDATE_SECURITY_READY=false

    refresh_checksums() {
        return 0
    }

    getent() {
        return 2
    }

    run update_require_security
    assert_failure
    [[ ! -e "$bin_marker" ]]
    [[ ! -e "$acfs_marker" ]]
}

@test "refresh_checksums: does not fall back to current HOME when different target is unresolved" {
    local current_home
    local curl_marker
    current_home="$(create_temp_dir)"
    curl_marker="$BATS_TEST_TMPDIR/refresh-curl.marker"

    mkdir -p "$current_home/.acfs"

    export HOME="$current_home"
    export TARGET_USER="missinguser"
    export TARGET_HOME="/"
    export ACFS_HOME="$current_home/.acfs"
    export CHECKSUMS_LOCAL="$current_home/fallback-checksums.yaml"

    curl() {
        : > "$curl_marker"
        return 0
    }

    getent() {
        return 2
    }

    run refresh_checksums true
    assert_failure
    [[ ! -e "$curl_marker" ]]
    [[ ! -e "$current_home/.acfs/checksums.yaml" ]]
    [[ ! -e "$CHECKSUMS_LOCAL" ]]
}

@test "install.sh: authorized_keys merge subprocess avoids top-level local" {
    local merge_block=""

    merge_block="$(awk '/try_step "Merging SSH authorized_keys"/,/^        . --/ { print }' "$PROJECT_ROOT/install.sh")"

    [[ -n "$merge_block" ]]
    [[ "$merge_block" != *"local last_char"* ]]
    [[ "$merge_block" != *"tr -d ' '"* ]]
    [[ "$merge_block" == *'last_char=""'* ]]
    [[ "$merge_block" == *'tr -d " "'* ]]
    [[ "$merge_block" == *'printf "\n" >> "$dst"'* ]]
}

@test "fd close helpers do not redirect installer stderr permanently" {
    run grep -R -n -E 'exec [0-9]+>&- 2>/dev/null|exec \\{[^}]+\\}>&- 2>/dev/null' "$PROJECT_ROOT/install.sh" "$PROJECT_ROOT/scripts/lib" "$PROJECT_ROOT/scripts/tests" "$PROJECT_ROOT/packages/onboard/onboard.sh"
    assert_failure

    run grep -F '{ exec 200>&-; } 2>/dev/null || true' "$PROJECT_ROOT/scripts/lib/state.sh"
    assert_success

    run grep -F '{ exec {ACFS_LOG_ORIGINAL_STDERR_FD}>&-; } 2>/dev/null || true' "$PROJECT_ROOT/scripts/lib/logging.sh"
    assert_success

    run grep -F '{ exec {fd}>&-; } 2>/dev/null || true' "$PROJECT_ROOT/packages/onboard/onboard.sh"
    assert_success

    run grep -F '{ exec {lock_handle}>&-; } 2>/dev/null || true' "$PROJECT_ROOT/packages/onboard/onboard.sh"
    assert_success
}

@test "state.sh: root installs can initialize state before missing target user exists" {
    run grep -F 'if [[ $EUID -eq 0 ]]; then' "$PROJECT_ROOT/scripts/lib/state.sh"
    assert_success

    run grep -F 'printf '"'"'/home/%s\n'"'"' "$target_user"' "$PROJECT_ROOT/scripts/lib/state.sh"
    assert_success
}

@test "doctor.sh: supplemental manifest checks carry generated helpers into child shell" {
    run grep -F 'if [[ "$cmd" == *"acfs_generated_"* ]]; then' "$PROJECT_ROOT/scripts/lib/doctor.sh"
    assert_success

    run grep -F 'cmd="${helper_prelude}"$'\''\n'\''"${cmd}"' "$PROJECT_ROOT/scripts/lib/doctor.sh"
    assert_success

    run grep -F '""|\#*|test|' "$PROJECT_ROOT/scripts/lib/doctor.sh"
    assert_success
}

@test "vm test runner avoids zsh status and dcg pipe alias regressions" {
    run grep -F 'menu_status=\$?' "$PROJECT_ROOT/tests/vm/test_runner.sh"
    assert_success

    run grep -F 'dcg_output=\$(dcg test \"git reset --hard\" 2>&1 || true)' "$PROJECT_ROOT/tests/vm/test_runner.sh"
    assert_success

    run grep -F 'dcg test \"git reset --hard\" | grep' "$PROJECT_ROOT/tests/vm/test_runner.sh"
    assert_failure
}

@test "onboard: no-arg noninteractive menu exits with TTY error" {
    local home_dir
    home_dir="$(create_temp_dir)"
    mkdir -p "$home_dir/.acfs"

    run bash -c 'HOME="$1" ACFS_HOME="$1/.acfs" ACFS_PROGRESS_FILE="$1/progress.json" ACFS_LESSONS_DIR="$2/acfs/onboard/lessons" timeout 5s "$2/packages/onboard/onboard.sh" </dev/null' _ "$home_dir" "$PROJECT_ROOT"
    assert_failure
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Interactive menu requires a TTY"* ]]
}

@test "git_safety_guard audit falls back when git rejects bind-mount ownership" {
    run grep -F 'git -C "$SCRIPT_DIR/../.." rev-parse --show-toplevel 2>/dev/null' "$PROJECT_ROOT/scripts/tests/audit_git_safety_guard_removal.sh"
    assert_success

    run grep -F 'REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"' "$PROJECT_ROOT/scripts/tests/audit_git_safety_guard_removal.sh"
    assert_success
}

@test "install.sh: legacy full-stack phase installs beads_rust before beads_viewer" {
    local br_line
    local bv_line

    run grep -F 'Installing Beads Rust" acfs_run_verified_upstream_script_as_target "br" "bash"' "$PROJECT_ROOT/install.sh"
    assert_success

    br_line="$(grep -n 'Installing Beads Rust" acfs_run_verified_upstream_script_as_target "br" "bash"' "$PROJECT_ROOT/install.sh" | head -1 | cut -d: -f1)"
    bv_line="$(grep -n 'Installing Beads Viewer" acfs_run_verified_upstream_script_as_target "bv" "bash"' "$PROJECT_ROOT/install.sh" | head -1 | cut -d: -f1)"

    [[ -n "$br_line" ]]
    [[ -n "$bv_line" ]]
    (( br_line < bv_line ))
}

@test "install.sh: install-wide lock is explicitly released during cleanup" {
    run grep -F 'acfs_remember_install_lock "$_acfs_lock_fd" "$_acfs_lock_file"' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'acfs_release_install_lock' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'flock -u 199 2>/dev/null || true' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F '{ exec 199>&-; } 2>/dev/null || true' "$PROJECT_ROOT/install.sh"
    assert_success
}

@test "install.sh: completion summary reconnects with the ACFS SSH key" {
    run grep -F 'target_ssh_command="ssh -i ~/.ssh/acfs_ed25519 ${TARGET_USER}@YOUR_SERVER_IP"' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F '     $target_ssh_command")' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'target_ssh_command="ssh ${TARGET_USER}@YOUR_SERVER_IP"' "$PROJECT_ROOT/install.sh"
    assert_failure

    run grep -F 'echo -e "     ${GRAY}ssh ${TARGET_USER}@YOUR_SERVER_IP${NC}"' "$PROJECT_ROOT/install.sh"
    assert_failure
}

@test "install.sh: password-only root summary includes macOS key repair" {
    run grep -F 'target_user_ssh_repair_command="cat ~/.ssh/acfs_ed25519.pub | ssh ${TARGET_USER}@YOUR_SERVER_IP' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'This uses the $TARGET_USER account and does not ask for the VPS root password.' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'Passwordless sudo for $TARGET_USER is not a login password.' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'If you only have the VPS root password or that cannot connect, use the root fallback:' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'This asks for the VPS root password once, then installs your local' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'ssh-copy-id is optional and only works if you know the $TARGET_USER Linux account password:' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'ssh-copy-id -i ~/.ssh/acfs_ed25519.pub ${TARGET_USER}@YOUR_SERVER_IP' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'cat ~/.ssh/acfs_ed25519.pub | ssh root@YOUR_SERVER_IP' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'if ! grep -qxF' "$PROJECT_ROOT/install.sh"
    assert_success
    [[ "$output" == *'acfs_pubkey'* ]]

    run grep -F '\\\"\\\$acfs_pubkey\\\"' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F "printf -v target_ssh_dir_for_summary_q '%q' \"\$target_ssh_dir_for_summary\"" "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'test ! -L $target_ssh_dir_for_summary_q' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'tail -c 1 $target_authorized_keys_for_summary_q' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'local target_ssh_remote_command_q="$target_ssh_remote_command"' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F "printf -v target_ssh_remote_command_q \"'%s'\" \"\$target_ssh_remote_command_q\"" "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'ssh root@YOUR_SERVER_IP $target_ssh_remote_command_q' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'grep -qw 10' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'test ! -L $target_home_for_summary/.ssh' "$PROJECT_ROOT/install.sh"
    assert_failure

    run grep -F '&& cat >> $target_home_for_summary/.ssh/authorized_keys' "$PROJECT_ROOT/install.sh"
    assert_failure

    run grep -F 'ssh_key_warning_section' "$PROJECT_ROOT/install.sh"
    assert_success
}

@test "Agent Mail readiness waits tolerate slow service startup" {
    run grep -F 'local am_max_wait=240' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'active_max_wait=30' "$PROJECT_ROOT/install.sh"
    assert_success

    run grep -F 'local max_wait=240' "$PROJECT_ROOT/scripts/lib/stack.sh"
    assert_success

    run grep -F 'max_wait=240' "$PROJECT_ROOT/acfs.manifest.yaml"
    assert_success
}

@test "new tools E2E reports beads probe setup failures accurately" {
    local bv_block=""

    run grep -F 'isolated br probe workspace setup failed; see $LOG_FILE' "$PROJECT_ROOT/tests/e2e/test_new_tools_e2e.sh"
    assert_success

    run grep -F 'br binary not found; bv robot probe requires beads_rust' "$PROJECT_ROOT/tests/e2e/test_new_tools_e2e.sh"
    assert_success

    run grep -F 'mktemp failed while creating isolated bv probe workspace' "$PROJECT_ROOT/tests/e2e/test_new_tools_e2e.sh"
    assert_failure

    bv_block="$(awk '/Testing beads_viewer/,/Testing AI agent binaries/ { print }' "$PROJECT_ROOT/tests/e2e/test_new_tools_e2e.sh")"
    [[ -n "$bv_block" ]]
    [[ "$bv_block" != *"return 1"* ]]
}

@test "user.sh: SSH prompt does not append duplicate root public keys" {
    run grep -F 'if grep -Fxq "$pubkey" "$authorized_keys" 2>/dev/null; then' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'SSH key already present; not adding duplicate' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success
}

@test "user.sh: SSH fallback guidance uses idempotent key commands" {
    run grep -F 'cat ~/.ssh/acfs_ed25519.pub | ssh ${target}@YOUR_SERVER_IP' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'If that cannot connect, use the root fallback:' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_failure

    run grep -F 'If you only have the VPS root password or that cannot connect,' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'passwordless sudo is not a login password.' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'The root fallback asks for the VPS root password once.' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'ssh-copy-id is optional and only works if you know the ${target}' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F "printf -v target_ssh_dir_q '%q' \"\$target_ssh_dir\"" "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'tail -c 1 $target_authorized_keys_q' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'local root_remote_command_q="$root_remote_command"' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F "printf -v root_remote_command_q \"'%s'\" \"\$root_remote_command_q\"" "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'ssh root@YOUR_SERVER_IP $root_remote_command_q' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'if ! grep -qxF' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success
    [[ "$output" == *'acfs_pubkey'* ]]
    [[ "$output" == *'$target_authorized_keys_q'* ]]

    run grep -F '\\\"\\\$acfs_pubkey\\\"' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'tail -c 1 ${target_home}/.ssh/authorized_keys' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_failure

    run grep -F 'cat >> ${target_home}/.ssh/authorized_keys' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_failure

    run grep -F "echo 'your-key-here' >> ~/.ssh/authorized_keys" "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_failure
}

@test "user.sh: SSH prompt refuses symlinked key paths" {
    run grep -F 'Refusing to manage SSH keys: $authorized_keys_dir is a symlink' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success

    run grep -F 'Refusing to manage SSH keys: $authorized_keys is a symlink' "$PROJECT_ROOT/scripts/lib/user.sh"
    assert_success
}

# ---- SLB preservation (#329) ------------------------------------------------

_slb_test_setup() {
    SLB_VERIFIED_CALLS_FILE="$HOME/slb_verified_calls"
    SLB_VERIFIED_EXIT=0
    : > "$SLB_VERIFIED_CALLS_FILE"

    update_run_in_target_context() {
        shift
        "$@"
    }
    update_run_verified_installer_with_env() {
        local tool="${1:-}"
        local env_assignment="${2:-}"
        local install_dir="${env_assignment#INSTALL_DIR=}"

        printf 'tool=%s env=%s\n' "$tool" "$env_assignment" >> "$SLB_VERIFIED_CALLS_FILE"
        [[ "$SLB_VERIFIED_EXIT" -eq 0 ]] || return "$SLB_VERIFIED_EXIT"
        [[ "$tool" == "slb" && "$env_assignment" == INSTALL_DIR=* ]] || return 97
        mkdir -p "$install_dir"
        printf '%s\n' "verified-installer-binary" > "$install_dir/slb"
        chmod +x "$install_dir/slb"
    }
    update_preferred_user_bin_dir() { printf '%s\n' "$HOME/.local/bin"; }
    update_target_user() { id -un; }
    update_target_home() { printf '%s\n' "$HOME"; }
    update_sudo_prefix() { return 98; }
    log_to_file() { :; }
}

_slb_install_fixture_binary() {
    mkdir -p "$HOME/go/bin"
    printf '%s\n' "$1" > "$HOME/go/bin/slb"
    chmod +x "$HOME/go/bin/slb"
    update_binary_path() { printf '%s\n' "$HOME/go/bin/slb"; }
}

@test "slb update uses the verified installer when no binary is installed" {
    _slb_test_setup
    update_binary_path() { return 1; }

    run update_run_slb_verified_install
    assert_success

    run cat "$SLB_VERIFIED_CALLS_FILE"
    assert_output "tool=slb env=INSTALL_DIR=$HOME/.local/bin"
    [[ -x "$HOME/.local/bin/slb" ]]
    [[ "$(< "$HOME/.local/bin/.slb.acfs-sha256")" == "$(update_sha256_file "$HOME/.local/bin/slb")" ]]
}

@test "slb verified update preserves an existing binary with no sidecar" {
    _slb_test_setup
    _slb_install_fixture_binary "audited-binary-v1"

    run update_run_slb_verified_install
    assert_success
    assert_output --partial "preserving existing binary"
    assert_output --partial "ACFS_FORCE_SLB_UPDATE=1"

    # Zero verified-installer calls.
    run cat "$SLB_VERIFIED_CALLS_FILE"
    assert_output ""
}

@test "slb verified update preserves a binary that differs from the sidecar hash" {
    _slb_test_setup
    _slb_install_fixture_binary "operator-replaced-binary"
    printf '%s\n' "0000000000000000000000000000000000000000000000000000000000000000" \
        > "$HOME/go/bin/.slb.acfs-sha256"

    run update_run_slb_verified_install
    assert_success
    assert_output --partial "preserving existing binary"

    run cat "$SLB_VERIFIED_CALLS_FILE"
    assert_output ""
}

@test "slb verified update refreshes the exact ACFS-managed binary path" {
    _slb_test_setup
    _slb_install_fixture_binary "acfs-built-binary"
    update_sha256_file "$HOME/go/bin/slb" > "$HOME/go/bin/.slb.acfs-sha256"

    run update_run_slb_verified_install
    assert_success

    run cat "$SLB_VERIFIED_CALLS_FILE"
    assert_output "tool=slb env=INSTALL_DIR=$HOME/go/bin"
    [[ "$(< "$HOME/go/bin/.slb.acfs-sha256")" == "$(update_sha256_file "$HOME/go/bin/slb")" ]]
}

@test "slb verified update force override backs up the exact replaced binary" {
    _slb_test_setup
    _slb_install_fixture_binary "audited-binary-v1"
    export ACFS_FORCE_SLB_UPDATE=1

    run update_run_slb_verified_install
    unset ACFS_FORCE_SLB_UPDATE
    assert_success
    assert_output --partial "slb.acfs-bak"

    run cat "$SLB_VERIFIED_CALLS_FILE"
    assert_output "tool=slb env=INSTALL_DIR=$HOME/go/bin"
    [[ "$(< "$HOME/go/bin/slb.acfs-bak")" == "audited-binary-v1" ]]
}

@test "slb verified update propagates verifier failure without recording ownership" {
    _slb_test_setup
    update_binary_path() { return 1; }
    SLB_VERIFIED_EXIT=42

    run update_run_slb_verified_install
    assert_failure 42
    [[ ! -e "$HOME/.local/bin/.slb.acfs-sha256" ]]
}

@test "slb verified update refuses a symlinked sidecar before replacement" {
    _slb_test_setup
    _slb_install_fixture_binary "audited-binary-v1"
    printf '%s\n' "do-not-overwrite" > "$HOME/sidecar-target"
    ln -s "$HOME/sidecar-target" "$HOME/go/bin/.slb.acfs-sha256"
    export ACFS_FORCE_SLB_UPDATE=1

    run update_run_slb_verified_install
    unset ACFS_FORCE_SLB_UPDATE
    assert_failure
    assert_output --partial "Refusing unsafe SLB checksum sidecar"
    [[ "$(< "$HOME/sidecar-target")" == "do-not-overwrite" ]]
    [[ ! -e "$HOME/go/bin/slb.acfs-bak" ]]
    [[ ! -s "$SLB_VERIFIED_CALLS_FILE" ]]
}

@test "slb update has no moving-branch source checkout lane" {
    run grep -F 'git clone --depth 1 https://github.com/Dicklesworthstone/simultaneous_launch_button.git' \
        "$PROJECT_ROOT/scripts/lib/update.sh"
    assert_failure

    run grep -F 'update_run_verified_installer_with_env slb "INSTALL_DIR=$install_dir"' \
        "$PROJECT_ROOT/scripts/lib/update.sh"
    assert_success
}

# ============================================================
# Per-tool version holds & post-install rollback (issue #357)
# ============================================================

write_active_hold() {
    local tool="${1:-br}"
    mkdir -p "$HOME/.acfs"
    export ACFS_HOLDS_FILE="$HOME/.acfs/holds.yaml"
    cat > "$ACFS_HOLDS_FILE" <<EOF
holds:
  ${tool}:
    held_version: "0.4.1"
    owner: "henry"
    reason: "0.5.2 cannot read beads DBs"
    expiry: "2099-01-02"
EOF
}

@test "holds: verified installer skips a held tool with owner/reason/expiry named" {
    write_active_hold br

    run update_run_verified_installer_with_env br ""
    [[ "$status" -eq 93 ]]
    assert_output --partial "SKIPPED (hold): br"
    assert_output --partial "henry"
    assert_output --partial "0.5.2 cannot read beads DBs"
    assert_output --partial "2099-01-02"
}

@test "holds: expired hold warns and the update proceeds past the hold check" {
    mkdir -p "$HOME/.acfs"
    export ACFS_HOLDS_FILE="$HOME/.acfs/holds.yaml"
    cat > "$ACFS_HOLDS_FILE" <<'EOF'
holds:
  br:
    held_version: "0.4.1"
    owner: "henry"
    reason: "old regression"
    expiry: "2020-01-01"
EOF

    run update_run_verified_installer_with_env br ""
    [[ "$status" -ne 93 ]]
    assert_output --partial "hold expired"
}

@test "holds: run_cmd counts a held tool as skip+held, not failure" {
    write_active_hold br
    SUCCESS_COUNT=0; SKIP_COUNT=0; FAIL_COUNT=0; HELD_COUNT=0; UPDATE_HELD_TOOLS=()

    run_cmd "Beads Rust" update_run_verified_installer br

    [[ "$FAIL_COUNT" -eq 0 ]]
    [[ "$SKIP_COUNT" -eq 1 ]]
    [[ "$HELD_COUNT" -eq 1 ]]
    [[ "${UPDATE_HELD_TOOLS[*]}" == "br" ]]
}

@test "holds: run_cmd --verbose still counts a held tool as skip+held (issue #434)" {
    write_active_hold br
    SUCCESS_COUNT=0; SKIP_COUNT=0; FAIL_COUNT=0; HELD_COUNT=0; UPDATE_HELD_TOOLS=()
    VERBOSE=true; QUIET=false; ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/verbose-update.log"
    : > "$UPDATE_LOG_FILE"

    run_cmd "Beads Rust" update_run_verified_installer br

    [[ "$FAIL_COUNT" -eq 0 ]]
    [[ "$SKIP_COUNT" -eq 1 ]]
    [[ "$HELD_COUNT" -eq 1 ]]
    [[ "${UPDATE_HELD_TOOLS[*]}" == "br" ]]
    # The command's own output still reaches the log.
    grep -q "SKIPPED (hold): br" "$UPDATE_LOG_FILE"
}

@test "run_cmd --verbose: streams to the log and keeps success/failure accounting" {
    SUCCESS_COUNT=0; SKIP_COUNT=0; FAIL_COUNT=0
    VERBOSE=true; QUIET=false; ABORT_ON_FAILURE=false
    UPDATE_LOG_FILE="$HOME/verbose-update.log"
    : > "$UPDATE_LOG_FILE"
    say_and_fail() { echo "about to fail"; return 7; }

    run_cmd "ok step" echo "verbose ok output"
    run_cmd "bad step" say_and_fail

    [[ "$SUCCESS_COUNT" -eq 1 ]]
    [[ "$FAIL_COUNT" -eq 1 ]]
    grep -q "verbose ok output" "$UPDATE_LOG_FILE"
    grep -q "about to fail" "$UPDATE_LOG_FILE"
    grep -q "Failed: bad step (exit code: 7)" "$UPDATE_LOG_FILE"
}

@test "holds: or_existing_on_transient wrapper reports held tool as skip" {
    write_active_hold dcg
    SUCCESS_COUNT=0; SKIP_COUNT=0; FAIL_COUNT=0; HELD_COUNT=0; UPDATE_HELD_TOOLS=()

    update_run_verified_installer_or_existing_on_transient "DCG" dcg dcg dcg

    [[ "$FAIL_COUNT" -eq 0 ]]
    [[ "$SKIP_COUNT" -eq 1 ]]
    [[ "$HELD_COUNT" -eq 1 ]]
    [[ "${UPDATE_HELD_TOOLS[*]}" == "dcg" ]]
}

@test "rollback: failed smoke check restores the retained previous binary" {
    # The setup() for this file stubs `date`; these tests need real epochs.
    date() { /bin/date "$@"; }
    local fake_dir="$HOME/fakebin"
    mkdir -p "$fake_dir"
    unset XDG_STATE_HOME

    printf '#!/usr/bin/env bash\necho "goodtool 1.0.0"\n' > "$fake_dir/goodtool"
    chmod +x "$fake_dir/goodtool"

    update_tool_binary_path() { printf '%s\n' "$fake_dir/goodtool"; }

    update_snapshot_tool_binary goodtool
    [[ -f "$fake_dir/goodtool.prev" ]]

    # Simulate the installer replacing the binary with one that cannot run.
    printf '#!/usr/bin/env bash\nexit 1\n' > "$fake_dir/goodtool"
    chmod +x "$fake_dir/goodtool"

    run update_verify_tool_or_rollback goodtool
    assert_failure
    assert_output --partial "POST-INSTALL VERIFICATION FAILED"
    assert_output --partial "ROLLED BACK"

    # Previous binary restored and functional again.
    run "$fake_dir/goodtool" --version
    assert_success
    assert_output "goodtool 1.0.0"

    # Failure recorded with a backoff count so the nightly does not retry-loop.
    local state_file="$HOME/.local/state/acfs/update-rollback.state"
    [[ -f "$state_file" ]]
    run grep -c '^goodtool 1 ' "$state_file"
    assert_output "1"
}

@test "rollback: healthy smoke check clears the failure state and keeps .prev" {
    # The setup() for this file stubs `date`; these tests need real epochs.
    date() { /bin/date "$@"; }
    local fake_dir="$HOME/fakebin"
    mkdir -p "$fake_dir" "$HOME/.local/state/acfs"
    unset XDG_STATE_HOME
    printf 'goodtool 3 1700000000\n' > "$HOME/.local/state/acfs/update-rollback.state"

    printf '#!/usr/bin/env bash\necho "goodtool 2.0.0"\n' > "$fake_dir/goodtool"
    chmod +x "$fake_dir/goodtool"

    update_tool_binary_path() { printf '%s\n' "$fake_dir/goodtool"; }

    update_snapshot_tool_binary goodtool
    run update_verify_tool_or_rollback goodtool
    assert_success

    # Previous binary retained for manual rollback, state cleared.
    [[ -f "$fake_dir/goodtool.prev" ]]
    run grep -c '^goodtool ' "$HOME/.local/state/acfs/update-rollback.state"
    assert_output "0"
}

@test "rollback backoff: recent verification failure suppresses the retry, --force overrides" {
    # The setup() for this file stubs `date`; these tests need real epochs.
    date() { /bin/date "$@"; }
    mkdir -p "$HOME/.local/state/acfs"
    unset XDG_STATE_HOME
    printf 'br 3 %s\n' "$(/bin/date +%s)" > "$HOME/.local/state/acfs/update-rollback.state"

    FORCE_MODE=false
    run update_tool_rollback_backoff_details br
    assert_success

    update_tool_rollback_backoff_details br || true
    [[ "$UPDATE_LAST_BACKOFF_DETAILS" == *"failed 3 time(s)"* ]]
    [[ "$UPDATE_LAST_BACKOFF_DETAILS" == *"--force"* ]]

    FORCE_MODE=true
    run update_tool_rollback_backoff_details br
    assert_failure
    FORCE_MODE=false
}

@test "rollback backoff: an old failure no longer suppresses updates" {
    # The setup() for this file stubs `date`; these tests need real epochs.
    date() { /bin/date "$@"; }
    mkdir -p "$HOME/.local/state/acfs"
    unset XDG_STATE_HOME
    # 1 failure => 1 day of backoff; 10 days ago is well past it.
    printf 'br 1 %s\n' "$(( $(/bin/date +%s) - 10 * 86400 ))" > "$HOME/.local/state/acfs/update-rollback.state"

    FORCE_MODE=false
    run update_tool_rollback_backoff_details br
    assert_failure
}

_backoff_installer_fixture() {
    # The setup() for this file stubs `date`; these tests need real epochs.
    date() { /bin/date "$@"; }
    mkdir -p "$HOME/.local/state/acfs"
    unset XDG_STATE_HOME
    export ACFS_HOLDS_FILE="$HOME/.acfs/holds.yaml"
    FORCE_MODE=false
    BACKOFF_OLD_SHA="$(printf 'a%.0s' {1..64})"
    BACKOFF_NEW_SHA="$(printf 'b%.0s' {1..64})"
    # No network: checksums "load" as the pin under test, and a download
    # attempt is reported instead of made.
    update_require_security() { UPDATE_SECURITY_READY=true; return 0; }
    get_checksum() { printf '%s\n' "$BACKOFF_PINNED_SHA"; }
    verify_checksum() { echo "VERIFY $3 $2" >&2; return 1; }
    declare -gA KNOWN_INSTALLERS=([br]="https://example.invalid/br/install.sh")
}

@test "rollback backoff: verified installer returns the backoff exit code" {
    _backoff_installer_fixture
    BACKOFF_PINNED_SHA="$BACKOFF_OLD_SHA"
    printf 'br 2 %s %s\n' "$(/bin/date +%s)" "$BACKOFF_OLD_SHA" > "$HOME/.local/state/acfs/update-rollback.state"

    run update_run_verified_installer_with_env br ""
    [[ "$status" -eq 94 ]]
    assert_output --partial "SKIPPED (rollback backoff)"
    refute_output --partial "VERIFY"
}

@test "rollback backoff: a newly pinned installer is tried at once" {
    _backoff_installer_fixture
    BACKOFF_PINNED_SHA="$BACKOFF_NEW_SHA"
    printf 'br 9 %s %s\n' "$(/bin/date +%s)" "$BACKOFF_OLD_SHA" > "$HOME/.local/state/acfs/update-rollback.state"

    run update_run_verified_installer_with_env br ""
    [[ "$status" -ne 94 ]]
    refute_output --partial "SKIPPED (rollback backoff)"
    assert_output --partial "VERIFY br $BACKOFF_NEW_SHA"
}

@test "rollback backoff: same pin keeps it, a new pin lifts it, an unknown pin keeps it" {
    _backoff_installer_fixture
    printf 'csctf 9 %s %s\n' "$(/bin/date +%s)" "$BACKOFF_OLD_SHA" > "$HOME/.local/state/acfs/update-rollback.state"

    run update_tool_rollback_backoff_details csctf "$BACKOFF_OLD_SHA"
    assert_success
    run update_tool_rollback_backoff_details csctf "$BACKOFF_NEW_SHA"
    assert_failure
    # Callers that cannot name the pin (the claude parent-shell check) keep
    # the plain time-based backoff.
    run update_tool_rollback_backoff_details csctf
    assert_success
    run update_tool_rollback_backoff_details csctf "not-a-sha"
    assert_success
}

@test "rollback backoff: a failure recorded before pins were tracked is retried once a pin is known" {
    _backoff_installer_fixture
    printf 'csctf 9 %s\n' "$(/bin/date +%s)" > "$HOME/.local/state/acfs/update-rollback.state"

    run update_tool_rollback_backoff_details csctf "$BACKOFF_NEW_SHA"
    assert_failure
    run update_tool_rollback_backoff_details csctf
    assert_success
    update_tool_rollback_backoff_details csctf || true
    [[ "$UPDATE_LAST_BACKOFF_DETAILS" == *"failed 9 time(s)"* ]]
}

@test "rollback: a failed verification records the installer pin it failed with" {
    _backoff_installer_fixture
    local state_file="$HOME/.local/state/acfs/update-rollback.state"

    update_rollback_state_record_failure csctf "$BACKOFF_OLD_SHA"
    update_rollback_state_record_failure csctf "$BACKOFF_NEW_SHA"
    run grep -E "^csctf 2 [0-9]+ $BACKOFF_NEW_SHA\$" "$state_file"
    assert_success

    # Anything that is not a sha256 is not stored as one.
    update_rollback_state_record_failure ntm "../../etc"
    run grep -E '^ntm 1 [0-9]+$' "$state_file"
    assert_success
}

@test "rollback backoff: a new upstream release lifts it; the same, an unknown or an unrecorded release keeps it" {
    _backoff_installer_fixture
    local state_file="$HOME/.local/state/acfs/update-rollback.state"
    update_tool_latest_release_tag() {
        echo asked >> "$HOME/tag-lookups"
        [[ -n "$BACKOFF_LATEST_TAG" ]] && printf '%s\n' "$BACKOFF_LATEST_TAG"
    }
    printf 'xf 6 %s %s v0.4.2\n' "$(/bin/date +%s)" "$BACKOFF_OLD_SHA" > "$state_file"

    BACKOFF_LATEST_TAG=v0.4.2
    run update_tool_rollback_backoff_details xf "$BACKOFF_OLD_SHA"
    assert_success
    BACKOFF_LATEST_TAG=v0.4.3
    run update_tool_rollback_backoff_details xf "$BACKOFF_OLD_SHA"
    assert_failure
    # A lookup that fails (offline, rate limited) lifts nothing.
    BACKOFF_LATEST_TAG=""
    run update_tool_rollback_backoff_details xf "$BACKOFF_OLD_SHA"
    assert_success
    [[ "$(wc -l < "$HOME/tag-lookups")" -eq 3 ]]

    # No recorded release, or a backoff that already ran out: upstream is not asked.
    BACKOFF_LATEST_TAG=v9.9.9
    printf 'xf 6 %s %s\n' "$(/bin/date +%s)" "$BACKOFF_OLD_SHA" > "$state_file"
    run update_tool_rollback_backoff_details xf "$BACKOFF_OLD_SHA"
    assert_success
    printf 'xf 1 %s %s v0.4.2\n' "$(( $(/bin/date +%s) - 10 * 86400 ))" "$BACKOFF_OLD_SHA" > "$state_file"
    run update_tool_rollback_backoff_details xf "$BACKOFF_OLD_SHA"
    assert_failure
    [[ "$(wc -l < "$HOME/tag-lookups")" -eq 3 ]]
}

@test "rollback backoff: a tool fixed by a new release behind an unchanged installer is retried" {
    # xf v0.4.3 fixed ts2's glibc failure with a byte-identical install.sh,
    # so the pin never changed and ts2 stayed backed off.
    _backoff_installer_fixture
    BACKOFF_PINNED_SHA="$BACKOFF_OLD_SHA"
    update_tool_latest_release_tag() { printf 'v0.4.3\n'; }
    printf 'br 6 %s %s v0.4.2\n' "$(/bin/date +%s)" "$BACKOFF_OLD_SHA" > "$HOME/.local/state/acfs/update-rollback.state"

    run update_run_verified_installer_with_env br ""
    [[ "$status" -ne 94 ]]
    refute_output --partial "SKIPPED (rollback backoff)"
    assert_output --partial "VERIFY br $BACKOFF_OLD_SHA"
}

@test "rollback: a failed verification records the release that was latest" {
    _backoff_installer_fixture
    local state_file="$HOME/.local/state/acfs/update-rollback.state"

    update_rollback_state_record_failure xf "$BACKOFF_OLD_SHA" v0.4.2
    run grep -E "^xf 1 [0-9]+ $BACKOFF_OLD_SHA v0\.4\.2\$" "$state_file"
    assert_success
    # The tag is the fifth field, so an unknown pin gets a placeholder...
    update_rollback_state_record_failure rano "" v0.2.0
    run grep -E '^rano 1 [0-9]+ - v0\.2\.0$' "$state_file"
    assert_success
    # ...which still counts as a different pin once one is known.
    run update_tool_rollback_backoff_details rano "$BACKOFF_NEW_SHA"
    assert_failure
    # Anything that is not a plain tag is not stored.
    update_rollback_state_record_failure ntm "$BACKOFF_OLD_SHA" 'v1 x;y'
    run grep -E "^ntm 1 [0-9]+ $BACKOFF_OLD_SHA\$" "$state_file"
    assert_success
}

@test "rollback: the release tag comes from the installer repo's releases/latest redirect" {
    declare -gA KNOWN_INSTALLERS=(
        [xf]="https://raw.githubusercontent.com/Dicklesworthstone/xf/main/install.sh"
        [claude]="https://claude.ai/install.sh"
        [norel]="https://raw.githubusercontent.com/someone/norel/main/install.sh"
        [odd]="https://raw.githubusercontent.com/someone/odd/main/install.sh"
        [down]="https://raw.githubusercontent.com/someone/down/main/install.sh"
    )
    update_curl() {
        case "${*: -1}" in
            https://github.com/Dicklesworthstone/xf/releases/latest)
                printf 'https://github.com/Dicklesworthstone/xf/releases/tag/v0.4.3' ;;
            https://github.com/someone/norel/releases/latest)
                printf 'https://github.com/someone/norel/releases' ;;
            https://github.com/someone/odd/releases/latest)
                printf 'https://github.com/someone/odd/releases/tag/v1%%20x' ;;
            *) return 22 ;;
        esac
    }

    run update_tool_latest_release_tag xf
    assert_success
    assert_output "v0.4.3"
    # Not a GitHub raw installer, no release yet, an odd tag, a failed request.
    for tool in claude norel odd down; do
        run update_tool_latest_release_tag "$tool"
        assert_failure
        assert_output ""
    done
}

# ============================================================
# Unmanaged atuin init cleanup (issue #359 item 3)
# ============================================================

@test "cleanup_unmanaged_atuin_init: comments the stock line once the managed loader owns atuin" {
    sed --version >/dev/null 2>&1 || skip "GNU sed required (fleet target)"

    mkdir -p "$HOME/.acfs/zsh"
    cat > "$HOME/.zshrc" <<'EOF'
# user zshrc
source "$HOME/.acfs/zsh/acfs.zshrc"
eval "$(atuin init zsh)"
EOF
    cat > "$HOME/.acfs/zsh/acfs.zshrc" <<'EOF'
if [[ -z "${ACFS_NO_ATUIN_INIT:-}" ]] && command -v atuin &>/dev/null; then
  eval "$(atuin init zsh ${=ACFS_ATUIN_INIT_FLAGS:-})"
fi
EOF

    update_runtime_shell_home() { printf '%s\n' "$HOME"; }

    run cleanup_unmanaged_atuin_init
    assert_success

    run grep -c '^# eval "\$(atuin init zsh)"' "$HOME/.zshrc"
    assert_output "1"
    run grep -c '^eval "\$(atuin init zsh)"' "$HOME/.zshrc"
    assert_output "0"
    # The managed loader line is untouched.
    run grep -c 'source "\$HOME/.acfs/zsh/acfs.zshrc"' "$HOME/.zshrc"
    assert_output "1"
}

@test "cleanup_unmanaged_atuin_init: leaves ~/.zshrc alone when the managed loader lacks atuin init" {
    mkdir -p "$HOME/.acfs/zsh"
    cat > "$HOME/.zshrc" <<'EOF'
eval "$(atuin init zsh)"
EOF
    printf '# no atuin here\n' > "$HOME/.acfs/zsh/acfs.zshrc"

    update_runtime_shell_home() { printf '%s\n' "$HOME"; }

    run cleanup_unmanaged_atuin_init
    assert_success
    run grep -c '^eval "\$(atuin init zsh)"' "$HOME/.zshrc"
    assert_output "1"
}

@test "cleanup_unmanaged_atuin_init: preserves a customized atuin init invocation" {
    mkdir -p "$HOME/.acfs/zsh"
    cat > "$HOME/.zshrc" <<'EOF'
eval "$(atuin init zsh --disable-up-arrow)"
EOF
    printf 'eval "$(atuin init zsh)"\n' > "$HOME/.acfs/zsh/acfs.zshrc"

    update_runtime_shell_home() { printf '%s\n' "$HOME"; }

    run cleanup_unmanaged_atuin_init
    assert_success
    run grep -c -- '--disable-up-arrow' "$HOME/.zshrc"
    assert_output "1"
    run grep -c '^#' "$HOME/.zshrc"
    assert_output "0"
}

# ============================================================
# Post-install smoke probes (issue #378)
# ============================================================
# The smoke check must never roll back a healthy binary because its CLI
# rejects `--version`; only a binary that cannot run is "broken".

write_smoke_fake_binary() {
    local path="$1"
    local body="$2"
    printf '#!/usr/bin/env bash\n%s\n' "$body" > "$path"
    chmod +x "$path"
}

@test "smoke probe table: fsfs uses the version subcommand, mdwb and pfr use --help" {
    run update_tool_smoke_probe fsfs
    assert_success
    assert_output "version"

    run update_tool_smoke_probe mdwb
    assert_success
    assert_output "--help"

    run update_tool_smoke_probe pfr
    assert_success
    assert_output "--help"

    run update_tool_smoke_probe ntm
    assert_success
    assert_output ""
}

@test "smoke check: fsfs-style CLI that rejects --version passes via its declared probe" {
    local bin="$HOME/fsfs"
    write_smoke_fake_binary "$bin" '
case "${1:-}" in
    version) echo "fsfs 1.8.0 (frankensearch 1.8.0)"; exit 0 ;;
    *) echo "Error: InvalidConfig { field: \"cli.flag\", value: \"$1\", reason: \"unknown flag; valid commands: search|version\" }" >&2; exit 2 ;;
esac'

    update_tool_smoke_check fsfs "$bin"
    [[ "$UPDATE_LAST_SMOKE_VERDICT" == "healthy" ]]
    [[ "$UPDATE_LAST_SMOKE_DETAIL" == *"version"* ]]
}

@test "smoke check: undeclared Click-style CLI falls back from --version to --help" {
    local bin="$HOME/clicktool"
    write_smoke_fake_binary "$bin" '
case "${1:-}" in
    --help) echo "Usage: clicktool [OPTIONS] COMMAND"; exit 0 ;;
    *) echo "Usage: clicktool [OPTIONS] COMMAND"; echo "Try '"'"'clicktool --help'"'"' for help."; echo "Error: No such option: $1"; exit 2 ;;
esac'

    update_tool_smoke_check clicktool "$bin"
    [[ "$UPDATE_LAST_SMOKE_VERDICT" == "healthy" ]]
    [[ "$UPDATE_LAST_SMOKE_DETAIL" == *"--help"* ]]
}

@test "smoke check: pfr is probed with --help, never --doctor" {
    local bin="$HOME/pfr"
    write_smoke_fake_binary "$bin" '
case "${1:-}" in
    --help) echo "Usage: pfr [options]"; exit 0 ;;
    --doctor) echo "ghostty not found in PATH" >&2; exit 1 ;;
    *) echo "pfr: unknown option: $1" >&2; exit 2 ;;
esac'

    update_tool_smoke_check pfr "$bin"
    [[ "$UPDATE_LAST_SMOKE_VERDICT" == "healthy" ]]
    [[ "$UPDATE_LAST_SMOKE_DETAIL" == *"--help"* ]]
    [[ "$UPDATE_LAST_SMOKE_DETAIL" != *"--doctor"* ]]
}

@test "smoke check: a binary that rejects every probe as unknown is unsupported, not broken" {
    local bin="$HOME/oddtool"
    write_smoke_fake_binary "$bin" 'echo "error: unexpected argument '"'"'${1:-}'"'"' found" >&2; echo "Usage: oddtool <SUBCOMMAND>" >&2; exit 2'

    run update_tool_smoke_check oddtool "$bin"
    assert_failure
    update_tool_smoke_check oddtool "$bin" || true
    [[ "$UPDATE_LAST_SMOKE_VERDICT" == "unsupported" ]]
    [[ "$UPDATE_LAST_SMOKE_DETAIL" == *"update_tool_smoke_probe"* ]]
}

@test "smoke check: a crashing binary (traceback, no usage line) is broken" {
    local bin="$HOME/brokentool"
    write_smoke_fake_binary "$bin" 'echo "Traceback (most recent call last):" >&2; echo "ModuleNotFoundError: No module named click" >&2; exit 1'

    update_tool_smoke_check brokentool "$bin" || true
    [[ "$UPDATE_LAST_SMOKE_VERDICT" == "broken" ]]
    [[ "$UPDATE_LAST_SMOKE_DETAIL" == *"without a usage-style rejection"* ]]
}

@test "smoke check: death by signal is broken even when stderr mentions usage" {
    local bin="$HOME/segvtool"
    write_smoke_fake_binary "$bin" 'echo "Usage: segvtool" >&2; kill -SEGV $$'

    update_tool_smoke_check segvtool "$bin" || true
    [[ "$UPDATE_LAST_SMOKE_VERDICT" == "broken" ]]
    [[ "$UPDATE_LAST_SMOKE_DETAIL" == *"killed by signal"* ]]
}

@test "smoke check: a missing interpreter (exit 127) is broken" {
    local bin="$HOME/noloader"
    printf '#!/nonexistent/interpreter\n' > "$bin"
    chmod +x "$bin"

    update_tool_smoke_check noloader "$bin" || true
    [[ "$UPDATE_LAST_SMOKE_VERDICT" == "broken" ]]
}

@test "smoke check: probes run with stdin detached so a TUI cannot block verification" {
    local bin="$HOME/ttytool"
    write_smoke_fake_binary "$bin" '
case "${1:-}" in
    --version) if read -r -t 2 line; then echo "got input"; exit 3; fi; echo "ttytool 1.0"; exit 0 ;;
    *) exit 2 ;;
esac'

    # Process-substitution redirect (not a pipe) keeps the function in this
    # shell so the verdict global is visible afterwards.
    update_tool_smoke_check ttytool "$bin" < <(printf 'interactive input\n')
    [[ "$UPDATE_LAST_SMOKE_VERDICT" == "healthy" ]]
}

@test "smoke exit status classifier: 124/126/127 and signals are fatal, usage codes are not" {
    update_smoke_exit_status_is_fatal 124
    update_smoke_exit_status_is_fatal 126
    update_smoke_exit_status_is_fatal 127
    update_smoke_exit_status_is_fatal 139
    run update_smoke_exit_status_is_fatal 0
    assert_failure
    run update_smoke_exit_status_is_fatal 1
    assert_failure
    run update_smoke_exit_status_is_fatal 2
    assert_failure
    run update_smoke_exit_status_is_fatal 64
    assert_failure
    run update_smoke_exit_status_is_fatal 101
    assert_failure
    run update_smoke_exit_status_is_fatal abc
    assert_failure
}

@test "smoke output classifier: recognises common parser rejections and not tracebacks" {
    update_smoke_output_indicates_probe_rejected "Usage: tool [OPTIONS]"
    update_smoke_output_indicates_probe_rejected "Error: No such option: --version"
    update_smoke_output_indicates_probe_rejected "reason: \"unknown flag; valid commands: search\""
    update_smoke_output_indicates_probe_rejected "error: unexpected argument '--version' found"
    update_smoke_output_indicates_probe_rejected "tool: unrecognized option '--version'"
    update_smoke_output_indicates_probe_rejected "Try 'tool --help' for more information."
    run update_smoke_output_indicates_probe_rejected "Traceback (most recent call last):"
    assert_failure
    run update_smoke_output_indicates_probe_rejected "thread 'main' panicked at src/main.rs:1:1"
    assert_failure
    run update_smoke_output_indicates_probe_rejected ""
    assert_failure
}

@test "verify-or-rollback: unsupported probe keeps the new binary and records no backoff" {
    export XDG_STATE_HOME="$HOME/.local/state"
    mkdir -p "$HOME/bin"
    local bin="$HOME/bin/oddtool"
    write_smoke_fake_binary "$bin" 'echo old'
    update_tool_binary_path() { printf '%s\n' "$HOME/bin/oddtool"; }
    update_snapshot_tool_binary oddtool
    [[ -f "$bin.prev" ]]
    write_smoke_fake_binary "$bin" 'echo "Usage: oddtool <SUBCOMMAND>" >&2; exit 2'

    run update_verify_tool_or_rollback oddtool
    assert_success
    [[ "$output" == *"VERIFICATION UNAVAILABLE"* ]]
    [[ "$output" != *"ROLLED BACK"* ]]
    grep -q 'Usage: oddtool' "$bin"
    [[ -f "$bin.prev" ]]
    run update_rollback_state_lookup oddtool
    assert_failure
}

@test "verify-or-rollback: a broken binary is rolled back and put in backoff" {
    export XDG_STATE_HOME="$HOME/.local/state"
    mkdir -p "$HOME/bin"
    local bin="$HOME/bin/brokentool"
    write_smoke_fake_binary "$bin" 'echo old'
    update_tool_binary_path() { printf '%s\n' "$HOME/bin/brokentool"; }
    update_snapshot_tool_binary brokentool
    [[ -f "$bin.prev" ]]
    write_smoke_fake_binary "$bin" 'echo "Traceback (most recent call last):" >&2; exit 1'

    run update_verify_tool_or_rollback brokentool
    assert_failure
    [[ "$output" == *"VERIFICATION FAILED"* ]]
    [[ "$output" == *"ROLLED BACK"* ]]
    grep -q 'echo old' "$bin"
    [[ ! -f "$bin.prev" ]]
    update_rollback_state_lookup brokentool
}

@test "verify-or-rollback: the backoff entry names the pin and the release that failed" {
    # The setup() for this file stubs `date`; the entry needs a real epoch.
    date() { /bin/date "$@"; }
    export XDG_STATE_HOME="$HOME/.local/state"
    mkdir -p "$HOME/bin"
    local bin="$HOME/bin/brokentool" sha=""
    sha="$(printf 'c%.0s' {1..64})"
    write_smoke_fake_binary "$bin" 'echo "Traceback (most recent call last):" >&2; exit 1'
    update_tool_binary_path() { printf '%s\n' "$HOME/bin/brokentool"; }
    update_tool_latest_release_tag() { [[ "$1" == brokentool ]] && printf 'v1.2.3\n'; }

    run update_verify_tool_or_rollback brokentool "$sha"
    assert_failure
    run grep -E "^brokentool 1 [0-9]+ $sha v1\.2\.3\$" "$XDG_STATE_HOME/acfs/update-rollback.state"
    assert_success
}

@test "verify-or-rollback: a healthy fsfs-style install clears a previous backoff" {
    export XDG_STATE_HOME="$HOME/.local/state"
    mkdir -p "$HOME/bin"
    local bin="$HOME/bin/fsfs"
    write_smoke_fake_binary "$bin" '[[ "${1:-}" == "version" ]] && { echo "fsfs 1.8.0"; exit 0; }; echo "unknown flag" >&2; exit 2'
    update_tool_binary_path() { printf '%s\n' "$HOME/bin/fsfs"; }
    UPDATE_ROLLBACK_PREV_PATH=""
    UPDATE_ROLLBACK_BIN_PATH=""
    update_rollback_state_record_failure fsfs
    update_rollback_state_lookup fsfs

    run update_verify_tool_or_rollback fsfs
    assert_success
    [[ "$output" != *"VERIFICATION"* ]]
    run update_rollback_state_lookup fsfs
    assert_failure
}

# ============================================================
# acfs services: preflight, pane repair, and running-binary drift
# (issues #381, #382, #383)
# ============================================================

_svc_selection_fixture() {
    export ACFS_STATE_FILE="$BATS_TEST_TMPDIR/service-selection.json"
    local owner=""
    owner="$(id -un)"
    jq -n --arg home "$HOME" --arg user "$owner" --args \
        '{target_home:$home,target_user:$user,mode:"safe",module_selection:{schema_version:1,selected_modules:$ARGS.positional}}' \
        "$@" > "$ACFS_STATE_FILE"
}

@test "acfs services selection: CASS-only start does not require or probe omitted services" {
    _svc_selection_fixture stack.cass
    run bash -c '
        source "$1"
        _initialize_bins() {
            _TMUX_BIN=/usr/bin/true; _CURL_BIN=""; _AM_BIN=""; _CM_BIN=""; _CASS_BIN=/usr/bin/true
        }
        _session_exists() { return 1; }
        _agent_mail_is_healthy() { echo UNSELECTED_AGENT_MAIL_PROBE >&2; return 1; }
        _native_agent_mail_unit_available() { echo UNSELECTED_AGENT_MAIL_UNIT >&2; return 1; }
        _port_is_listening() { echo UNSELECTED_PORT_PROBE >&2; return 1; }
        ACFS_AGENT_MAIL_HOST="bad host"; ACFS_CM_PORT=invalid
        main start --dry-run
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    assert_success
    assert_output --partial "cass:"
    refute_output --partial "UNSELECTED_"
    refute_output --partial "Missing binary:"
    refute_output --partial "cm:"
}

@test "acfs services selection: status and drift inspect only the saved services" {
    _svc_selection_fixture stack.cass
    run bash -c '
        source "$1"
        _initialize_bins() { _TMUX_BIN=/usr/bin/true; }
        _session_exists() { return 0; }
        _pane_service_is_running() { [[ "$1" == cass ]] || { echo UNSELECTED_PANE >&2; return 1; }; }
        _agent_mail_is_healthy() { echo UNSELECTED_HTTP >&2; return 1; }
        _native_agent_mail_is_active() { echo UNSELECTED_NATIVE >&2; return 1; }
        _port_is_listening() { echo UNSELECTED_PORT >&2; return 1; }
        _service_binary_drift() { printf "%s|ok|current\n" "$1"; }
        cmd_status && cmd_drift --robot
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    assert_success
    assert_output --partial "cass|ok|current"
    refute_output --partial "UNSELECTED_"
    refute_output --partial "agent-mail|"
    refute_output --partial "cm|"
}

@test "acfs services selection: explicit excluded targets fail before any probes" {
    _svc_selection_fixture stack.cass
    run bash -c '
        source "$1"
        _initialize_bins() { echo PROBED; }
        for operation in restart repair logs; do
            status=0
            main "$operation" cm || status=$?
            [[ "$status" != 0 ]] || exit 31
        done
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    assert_success
    assert_output --partial "not selected"
    refute_output --partial "PROBED"
}

@test "acfs services selection: invalid or foreign custom checkpoints block all service operations" {
    _svc_selection_fixture stack.cass
    local valid="$BATS_TEST_TMPDIR/service-selection-valid.json"
    cp "$ACFS_STATE_FILE" "$valid"
    run bash -c '
        source "$1"
        _initialize_bins() { echo PROBED; }
        valid="$2"
        for variant in missing malformed foreign unknown symlink; do
            export ACFS_STATE_FILE="${valid}.${variant}"
            case "$variant" in
                malformed) printf "{" > "$ACFS_STATE_FILE" ;;
                foreign) jq ".target_user = \"another-account\"" "$valid" > "$ACFS_STATE_FILE" ;;
                unknown) jq ".module_selection.selected_modules = [\"stack.unknown_tool\"]" "$valid" > "$ACFS_STATE_FILE" ;;
                symlink) ln -s "$valid" "$ACFS_STATE_FILE" ;;
            esac
            for operation in start stop status restart repair drift logs; do
                status=0
                main "$operation" || status=$?
                [[ "$status" != 0 ]] || { echo "ACCEPTED:$variant:$operation"; exit 32; }
            done
        done
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh" "$valid"
    assert_success
    refute_output --partial "PROBED"
    refute_output --partial "ACCEPTED:"
}

@test "acfs services selection: installations without daemons need no service tools" {
    _svc_selection_fixture agents.codex
    run bash -c '
        source "$1"
        _initialize_bins() { echo PROBED; return 1; }
        for operation in start stop status restart repair drift logs; do
            main "$operation" || exit 33
        done
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    assert_success
    assert_output --partial "No background services are selected"
    refute_output --partial "PROBED"
}

@test "acfs services selection: missing selected binaries remain actionable failures" {
    _svc_selection_fixture stack.cass
    run bash -c '
        source "$1"
        _initialize_bins() { _TMUX_BIN=/usr/bin/true; _CASS_BIN=""; }
        _session_exists() { return 1; }
        main start --dry-run
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    assert_failure
    assert_output --partial "Missing binary: cass"
    refute_output --partial "Missing binary: am"
    refute_output --partial "Missing binary: cm"
}

@test "acfs services selection: custom checkpoint overrides default service scope" {
    _svc_selection_fixture stack.cass
    mkdir -p "$HOME/.acfs"
    jq '.module_selection.selected_modules = ["stack.cm"]' "$ACFS_STATE_FILE" > "$HOME/.acfs/state.json"
    run bash -c '
        source "$1"
        _initialize_bins() { _TMUX_BIN=/usr/bin/true; }
        _service_binary_drift() { printf "%s|ok|current\n" "$1"; }
        cmd_drift --robot
        ACFS_STATE_FILE="$HOME/.acfs/state.json"
        cmd_drift --robot
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    assert_success
    assert_output $'cass|ok|current\ncm|ok|current'
}

@test "acfs services restart preserves a failed start exit status" {
    run bash -c '
        source "$1"
        _initialize_bins() { _TMUX_BIN=/usr/bin/true; }
        _native_agent_mail_is_active() { return 0; }
        _preflight_services() { return 0; }
        cmd_stop() { return 0; }
        cmd_start() { return 23; }
        cmd_restart
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    assert_failure 23
    [[ "$status" -eq 23 ]] || fail "restart did not preserve the failed start exit status"
    assert_output --partial "start exit 23"
}

@test "acfs services selection: native Agent Mail lifecycle works without tmux or other daemons" {
    _svc_selection_fixture stack.mcp_agent_mail
    local systemctl_fixture="$BATS_TEST_TMPDIR/native-service-systemctl"
    export ACFS_SVC_TEST_NATIVE_STATE="$BATS_TEST_TMPDIR/native-state"
    export ACFS_SVC_TEST_NATIVE_CALLS="$BATS_TEST_TMPDIR/native-calls"
    cat > "$systemctl_fixture" <<'NATIVE_UNIT'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$ACFS_SVC_TEST_NATIVE_CALLS"
case "$*" in
    '--user start agent-mail.service'|'--user restart agent-mail.service')
        printf 'running\n' > "$ACFS_SVC_TEST_NATIVE_STATE" ;;
    '--user stop agent-mail.service')
        printf 'stopped\n' > "$ACFS_SVC_TEST_NATIVE_STATE" ;;
    *) exit 71 ;;
esac
NATIVE_UNIT
    chmod +x "$systemctl_fixture"
    run bash -c '
        source "$1"
        unit_fixture="$2"
        _initialize_bins() {
            _TMUX_BIN=""; _CURL_BIN=/usr/bin/true; _SYSTEMCTL_BIN="$unit_fixture"
            _JOURNALCTL_BIN=/usr/bin/true; _AM_BIN=""; _CM_BIN=""; _CASS_BIN=""
        }
        _agent_mail_is_healthy() { [[ -f "$ACFS_SVC_TEST_NATIVE_STATE" && "$(< "$ACFS_SVC_TEST_NATIVE_STATE")" == running ]]; }
        _native_agent_mail_unit_available() { return 0; }
        _native_agent_mail_is_active() { _agent_mail_is_healthy; }
        _wait_for_agent_mail() { _agent_mail_is_healthy; }
        _port_is_listening() { return 1; }
        _report_binary_drift() { return 0; }
        cmd_start || exit 41
        cmd_status || exit 42
        printf "stopped\n" > "$ACFS_SVC_TEST_NATIVE_STATE"
        cmd_repair || exit 43
        cmd_restart || exit 44
        printf "stopped\n" > "$ACFS_SVC_TEST_NATIVE_STATE"
        cmd_restart || exit 47
        main logs --dry-run || exit 45
        _DRY_RUN=false
        cmd_stop || exit 46
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh" "$systemctl_fixture"
    assert_success
    assert_output --partial "All selected services are ready"
    assert_output --partial "Would follow journalctl logs"
    refute_output --partial "tmux is not installed"
    run cat "$ACFS_SVC_TEST_NATIVE_CALLS"
    assert_success
    assert_output $'--user start agent-mail.service\n--user start agent-mail.service\n--user restart agent-mail.service\n--user restart agent-mail.service\n--user stop agent-mail.service'
}

@test "acfs services selection: stop preserves excluded services and unknown panes" {
    _svc_selection_fixture stack.cass
    local tmux_fixture="$BATS_TEST_TMPDIR/service-selection-tmux"
    export ACFS_SVC_TEST_CALLS="$BATS_TEST_TMPDIR/service-selection-tmux-calls"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "$ACFS_SVC_TEST_CALLS"\n' > "$tmux_fixture"
    chmod +x "$tmux_fixture"
    run bash -c '
        source "$1"
        fixture_tmux="$2"
        _initialize_bins() { _TMUX_BIN="$fixture_tmux"; }
        _session_exists() { return 0; }
        _native_agent_mail_is_active() { echo UNSELECTED_NATIVE; return 0; }
        _agent_mail_is_healthy() { echo UNSELECTED_HTTP; return 0; }
        _get_pane_ids() { printf "%%1\n%%2\n%%3\n%%9\n"; }
        _pane_id_for_service() {
            case "$1" in agent-mail) printf "%%1\n" ;; cm) printf "%%2\n" ;; cass) printf "%%3\n" ;; esac
        }
        _pane_service_is_running() { return 1; }
        cmd_stop
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh" "$tmux_fixture"
    assert_success
    refute_output --partial "UNSELECTED_"
    run cat "$ACFS_SVC_TEST_CALLS"
    assert_success
    assert_output "send-keys -t %3 C-c"
}

@test "acfs services selection: whole restart preserves omitted services and the shared session" {
    _svc_selection_fixture stack.cass
    run bash -c '
        source "$1"
        _initialize_bins() { _TMUX_BIN=/usr/bin/true; _CASS_BIN=/usr/bin/true; _CURL_BIN=""; }
        _native_agent_mail_is_active() { echo UNSELECTED_NATIVE; return 0; }
        cmd_stop() { echo STOPPED_WHOLE_SESSION; return 1; }
        cmd_start() { echo STARTED_WHOLE_SESSION; return 1; }
        _restart_one_service() { printf "RESTARTED:%s\n" "$1"; }
        cmd_status() { return 0; }
        cmd_restart
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    assert_success
    assert_output --partial "RESTARTED:cass"
    refute_output --partial "UNSELECTED_"
    refute_output --partial "WHOLE_SESSION"
    refute_output --partial "RESTARTED:cm"
    refute_output --partial "RESTARTED:agent-mail"
}

@test "acfs services selection: native-only repair leaves an unrelated tmux layout alone" {
    _svc_selection_fixture stack.mcp_agent_mail
    local tmux_fixture="$BATS_TEST_TMPDIR/native-repair-unrelated-tmux"
    export ACFS_SVC_TEST_CALLS="$BATS_TEST_TMPDIR/native-repair-tmux-calls"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "$ACFS_SVC_TEST_CALLS"\n' > "$tmux_fixture"
    chmod +x "$tmux_fixture"
    run bash -c '
        source "$1"
        fixture_tmux="$2"
        _initialize_bins() { _TMUX_BIN="$fixture_tmux"; _SYSTEMCTL_BIN=/usr/bin/true; }
        _agent_mail_is_healthy() { return 1; }
        _native_agent_mail_unit_available() { return 0; }
        _session_exists() { return 0; }
        _wait_for_service_ready() { [[ "$1" == agent-mail ]]; }
        cmd_repair
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh" "$tmux_fixture"
    assert_success
    assert_output --partial "Starting native Agent Mail user service"
    [[ ! -e "$ACFS_SVC_TEST_CALLS" ]] || fail "native-only repair changed the unrelated tmux session"
}

@test "acfs services selection: inactive native restart refuses external endpoint owners" {
    _svc_selection_fixture stack.mcp_agent_mail
    local systemctl_fixture="$BATS_TEST_TMPDIR/external-owner-systemctl"
    export ACFS_SVC_TEST_CALLS="$BATS_TEST_TMPDIR/external-owner-systemctl-calls"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "$ACFS_SVC_TEST_CALLS"\n' > "$systemctl_fixture"
    chmod +x "$systemctl_fixture"
    run bash -c '
        source "$1"
        unit_fixture="$2"
        _initialize_bins() { _TMUX_BIN=""; _SYSTEMCTL_BIN="$unit_fixture"; _CURL_BIN=/usr/bin/true; }
        _native_agent_mail_unit_available() { return 0; }
        _native_agent_mail_is_active() { return 1; }
        _agent_mail_is_healthy() { return "$health"; }
        _port_is_listening() { [[ "$health" == 1 ]]; }
        for health in 0 2 1; do
            status=0
            cmd_restart || status=$?
            [[ "$status" != 0 ]] || exit 48
        done
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh" "$systemctl_fixture"
    assert_success
    assert_output --partial "owned by another listener"
    [[ ! -e "$ACFS_SVC_TEST_CALLS" ]] || fail "restart touched an inactive unit despite an external endpoint owner"
}

@test "acfs services selection: targeted CASS maintenance ignores other selected service endpoints" {
    _svc_selection_fixture stack.mcp_agent_mail stack.cm stack.cass
    run bash -c '
        source "$1"
        _initialize_bins() { _TMUX_BIN=/usr/bin/true; _CASS_BIN=/usr/bin/true; _CURL_BIN=""; }
        _session_exists() { return 0; }
        _native_agent_mail_is_active() { echo UNRELATED_NATIVE_PROBE; return 0; }
        _agent_mail_is_healthy() { echo UNRELATED_HTTP_PROBE; return 0; }
        ACFS_AGENT_MAIL_HOST="bad host"; ACFS_CM_PORT=invalid
        main restart cass --dry-run || exit 49
        main repair cass --dry-run || exit 50
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    assert_success
    assert_output --partial "Would restart: cass"
    assert_output --partial "Would relaunch these services if they are not running: cass"
    refute_output --partial "UNRELATED_"
    refute_output --partial "not a valid"
}

# Build a self-contained fixture: an isolated tmux server (its own socket, so a
# test can never touch a live session) plus fake am/cm/cass binaries that exec
# a non-shell process, exactly like a real service pane.
_svc_fixture() {
    local dir="$BATS_TEST_TMPDIR/svcfix"
    local tmux_bin=""
    local name=""

    tmux_bin="$(command -v tmux 2>/dev/null || true)"
    [[ -n "$tmux_bin" ]] || return 1

    mkdir -p "$dir"
    export ACFS_SVC_TEST_SOCKET="acfs-bats-$$-${BATS_TEST_NUMBER:-0}"
    export ACFS_SVC_TEST_TMUX="$tmux_bin"
    # Pin the panes' shell and skip any user tmux.conf: with the developer's
    # SHELL=zsh and the test's empty HOME, zsh-newuser-install reads one
    # keystroke and eats the first byte of the command typed into the pane.
    printf '#!/usr/bin/env bash\nexec env SHELL=/bin/bash %q -f /dev/null -L %q "$@"\n' \
        "$tmux_bin" "$ACFS_SVC_TEST_SOCKET" > "$dir/tmux"
    chmod +x "$dir/tmux"

    for name in am cm cass; do
        {
            printf '#!/usr/bin/env bash\n'
            printf 'if [[ "${1:-}" == "--version" ]]; then echo "%s 9.9.9"; exit 0; fi\n' "$name"
            printf 'exec sleep 100000\n'
        } > "$dir/$name"
        chmod +x "$dir/$name"
    done

    export SVCFIX="$dir"
    return 0
}

# Shared stub preamble: real tmux (isolated), fake binaries, and health probes
# that report Agent Mail and the CM port as up so the tests exercise pane
# lifecycle rather than HTTP.
_svc_stub_preamble() {
    cat <<'STUBS'
_initialize_bins() {
    _TMUX_BIN="$SVCFIX/tmux"
    _CURL_BIN="/usr/bin/curl"
    _SS_BIN=""; _LSOF_BIN=""; _SYSTEMCTL_BIN=""; _JOURNALCTL_BIN=""
    _AM_BIN="$SVCFIX/am"; _CM_BIN="$SVCFIX/cm"; _CASS_BIN="$SVCFIX/cass"
}
# The liveness check and the startup wait share this probe.
acfs_agent_mail_health_probe() { return 0; }
_native_agent_mail_unit_available() { return 1; }
_native_agent_mail_is_active() { return 1; }
_port_is_listening() { return 0; }
_validate_http_endpoints() { return 0; }
_report_binary_drift() { return 0; }
# The pid of a running service. Its pane's pid is the shell around it, which
# stays the same when the service is restarted.
_svc_pid() {
    local shell_pid="" _
    for _ in {1..20}; do
        _pane_service_is_running "$1" && break
        sleep 0.5
    done
    shell_pid="$("$_TMUX_BIN" display-message -t "$(_pane_id_for_service "$1")" -p '#{pane_pid}')"
    pgrep -P "$shell_pid"
}
STUBS
}

@test "acfs services start repairs a dead service pane without touching live panes (#383)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    _svc_fixture || skip "tmux is not installed"

    run bash -c "
        source \"\$1\"
        set +e
        $(_svc_stub_preamble)
        cmd_start >/dev/null 2>&1 || { echo 'INITIAL_START_FAILED'; exit 1; }

        cm_pane=\"\$(_pane_id_for_service cm)\"
        cass_pane=\"\$(_pane_id_for_service cass)\"
        cm_pid_before=\"\$(_svc_pid cm)\"

        # Kill only the cass process; its pane survives at a shell prompt.
        cass_shell=\"\$(\"\$_TMUX_BIN\" display-message -t \"\$cass_pane\" -p '#{pane_pid}')\"
        pkill -P \"\$cass_shell\" >/dev/null 2>&1
        sleep 2
        _pane_service_is_running cass && { echo 'CASS_STILL_RUNNING'; exit 1; }

        cmd_start >/dev/null 2>&1
        rc=\$?
        sleep 2
        cm_pid_after=\"\$(_svc_pid cm)\"
        _pane_service_is_running cass && echo 'CASS_REPAIRED'
        _pane_service_is_running cm && echo 'CM_STILL_RUNNING'
        [[ -n \"\$cm_pid_before\" && \"\$cm_pid_before\" == \"\$cm_pid_after\" ]] && echo 'CM_PANE_UNTOUCHED'
        [[ \"\$cm_pane\" == \"\$(_pane_id_for_service cm)\" ]] && echo 'CM_PANE_ID_STABLE'
        echo \"START_RC=\$rc\"
        \"\$_TMUX_BIN\" kill-server >/dev/null 2>&1
    " _ "$services"

    assert_output --partial "CASS_REPAIRED"
    assert_output --partial "CM_STILL_RUNNING"
    assert_output --partial "CM_PANE_UNTOUCHED"
    assert_output --partial "CM_PANE_ID_STABLE"
    assert_output --partial "START_RC=0"
    refute_output --partial "INITIAL_START_FAILED"
}

@test "acfs services restart <service> restarts only the named service (#383)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    _svc_fixture || skip "tmux is not installed"

    run bash -c "
        source \"\$1\"
        set +e
        $(_svc_stub_preamble)
        cmd_start >/dev/null 2>&1 || { echo 'INITIAL_START_FAILED'; exit 1; }
        cm_pid_before=\"\$(_svc_pid cm)\"
        cass_pid_before=\"\$(_svc_pid cass)\"

        cmd_restart cass >/dev/null 2>&1
        echo \"RESTART_RC=\$?\"
        sleep 2
        cm_pid_after=\"\$(_svc_pid cm)\"
        cass_pid_after=\"\$(_svc_pid cass)\"
        _pane_service_is_running cass && echo 'CASS_RUNNING'
        [[ -n \"\$cass_pid_before\" && -n \"\$cass_pid_after\" && \"\$cass_pid_before\" != \"\$cass_pid_after\" ]] && echo 'CASS_RESTARTED'
        _pane_service_is_running cm && echo 'CM_RUNNING'
        [[ -n \"\$cm_pid_before\" && \"\$cm_pid_before\" == \"\$cm_pid_after\" ]] && echo 'CM_UNTOUCHED'
        \"\$_TMUX_BIN\" kill-server >/dev/null 2>&1
    " _ "$services"

    assert_output --partial "RESTART_RC=0"
    assert_output --partial "CASS_RUNNING"
    assert_output --partial "CASS_RESTARTED"
    assert_output --partial "CM_RUNNING"
    assert_output --partial "CM_UNTOUCHED"
}

@test "acfs services start reports an existing healthy session without relaunching anything (#383)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    _svc_fixture || skip "tmux is not installed"

    run bash -c "
        source \"\$1\"
        set +e
        $(_svc_stub_preamble)
        cmd_start >/dev/null 2>&1 || { echo 'INITIAL_START_FAILED'; exit 1; }
        cmd_start 2>&1
        echo \"SECOND_START_RC=\$?\"
        \"\$_TMUX_BIN\" kill-server >/dev/null 2>&1
    " _ "$services"

    assert_output --partial "already running; nothing to repair"
    assert_output --partial "SECOND_START_RC=0"
    refute_output --partial "Relaunched"
}

@test "acfs services restart preflights binaries before stopping anything (#382)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    run bash -c '
        source "$1"
        set +e
        _initialize_bins() {
            _TMUX_BIN="/usr/bin/true"
            _CURL_BIN="/usr/bin/true"
            _AM_BIN=""; _CM_BIN=""; _CASS_BIN=""
        }
        _agent_mail_is_healthy() { return 0; }
        _native_agent_mail_unit_available() { return 1; }
        _native_agent_mail_is_active() { return 1; }
        _session_exists() { return 0; }
        _pane_service_is_running() { return 0; }
        cmd_stop() { echo "STOP_WAS_CALLED"; }
        cmd_start() { echo "START_WAS_CALLED"; }
        cmd_restart
        echo "RC=$?"
    ' _ "$services"

    assert_output --partial "Missing binary: cm"
    assert_output --partial "Missing binary: cass"
    assert_output --partial "no service was stopped and nothing changed"
    assert_output --partial "RC=1"
    refute_output --partial "STOP_WAS_CALLED"
    refute_output --partial "START_WAS_CALLED"
}

@test "acfs services restart refuses a binary that cannot be executed (#382)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local broken="$BATS_TEST_TMPDIR/broken-cass"

    printf '#!/nonexistent/interpreter\n' > "$broken"
    chmod +x "$broken"

    run bash -c '
        source "$1"
        set +e
        broken_cass="$2"
        _initialize_bins() {
            _TMUX_BIN="/usr/bin/true"
            _CURL_BIN="/usr/bin/true"
            _AM_BIN="/usr/bin/true"; _CM_BIN="/usr/bin/true"; _CASS_BIN="$broken_cass"
        }
        _agent_mail_is_healthy() { return 0; }
        _native_agent_mail_unit_available() { return 1; }
        _native_agent_mail_is_active() { return 1; }
        _session_exists() { return 0; }
        _pane_service_is_running() { return 0; }
        cmd_stop() { echo "STOP_WAS_CALLED"; }
        cmd_start() { echo "START_WAS_CALLED"; }
        cmd_restart
        echo "RC=$?"
    ' _ "$services" "$broken"

    assert_output --partial "cass is not runnable"
    assert_output --partial "RC=1"
    refute_output --partial "STOP_WAS_CALLED"
}

# Exercise the actual targeted restart up to its first state change. Only the
# service manager and, in the missing-watchdog case, timer discovery are faked.
_run_service_smoke_restart() {
    run env HOME="$BATS_TEST_TMPDIR" ACFS_SVC_SMOKE_TIMEOUT="$1" ACFS_PROBE_FIXTURE="$BATS_TEST_TMPDIR" \
        /bin/bash -c '
        source "$1"
        _initialize_bins() { _TMUX_BIN=/usr/bin/true; _CM_BIN="$ACFS_PROBE_FIXTURE/cm"; }
        _session_exists() { return 0; }
        _stop_pane_service() { printf "%s\n" "$1" > "$ACFS_PROBE_FIXTURE/stopped"; }
        _repair_service_pane() { :; }
        _wait_for_service_ready() { :; }
        cmd_status() { :; }
        if [[ "$2" == missing ]]; then
            eval "real_$(declare -f _system_binary_path)"
            _system_binary_path() { [[ "$1" != timeout ]] && real__system_binary_path "$1"; }
        fi
        cmd_restart cm
    ' _ "$PROJECT_ROOT/scripts/lib/acfs-services.sh" "${2:-}"
}

@test "acfs services restart leaves a service running when verification is unavailable" {
    printf '#!/bin/bash\ntouch "$ACFS_PROBE_FIXTURE/probed"\n' > "$BATS_TEST_TMPDIR/cm"
    chmod +x "$BATS_TEST_TMPDIR/cm"
    _run_service_smoke_restart 1 missing
    assert_failure
    assert_output --partial 'Could not verify cm'
    assert_output --partial 'GNU timeout'
    refute_output --partial 'cm is not runnable'
    local duration
    for duration in 0 0.0s --help; do
        _run_service_smoke_restart "$duration"
        assert_failure
        assert_output --partial 'ACFS_SVC_SMOKE_TIMEOUT must be a positive duration'
    done
    [[ ! -e "$BATS_TEST_TMPDIR/probed" && ! -e "$BATS_TEST_TMPDIR/stopped" ]]
}

@test "acfs services restart stops an orphaned smoke writer before touching the running service" {
    cat > "$BATS_TEST_TMPDIR/cm" <<'PY'
#!/usr/bin/python3
import os, signal, time
from pathlib import Path
ready = Path(os.environ["ACFS_PROBE_FIXTURE"]) / "writer"
if os.fork() == 0:
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    ready.write_text(Path("/proc/self/stat").read_text())
    time.sleep(12)
    os._exit(0)
while not ready.exists():
    time.sleep(.01)
print("cm version 1")
PY
    chmod +x "$BATS_TEST_TMPDIR/cm"
    _run_service_smoke_restart 1
    assert_failure
    assert_output --partial 'no service was stopped'
    [[ ! -e "$BATS_TEST_TMPDIR/stopped" && -s "$BATS_TEST_TMPDIR/writer" ]]
    /usr/bin/python3 - "$BATS_TEST_TMPDIR/writer" <<'PY'
import sys, time
from pathlib import Path
saved = Path(sys.argv[1]).read_text().split()
stat = Path("/proc", saved[0], "stat")
for _ in range(40):
    try:
        live = stat.read_text().split()
    except FileNotFoundError:
        break
    if live[2] == "Z" or live[21] != saved[21]:
        break
    time.sleep(.025)
else:
    raise SystemExit("restart left the TERM-resistant smoke writer running")
PY
}

@test "acfs services restart drains verbose rejected probes and preserves native failures" {
    cat > "$BATS_TEST_TMPDIR/cm" <<'SH'
#!/bin/bash
printf 'unknown flag: %s\n' "$1" >&2
/usr/bin/head -c 1048576 /dev/zero | /usr/bin/tr '\000' x
exit 2
SH
    chmod +x "$BATS_TEST_TMPDIR/cm"
    _run_service_smoke_restart 3s
    assert_success
    assert_output --partial 'treating it as runnable'
    [[ "$(cat "$BATS_TEST_TMPDIR/stopped")" == cm ]]

    printf '#!/bin/bash\nexit 137\n' > "$BATS_TEST_TMPDIR/cm"
    _run_service_smoke_restart 3s
    assert_failure
    assert_output --partial 'exit 137'
    assert_output --partial 'no service was stopped'
}

@test "acfs services preflight accepts a binary whose probes are unsupported (#378 verdicts)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local quirky="$BATS_TEST_TMPDIR/quirky-cm"

    printf '#!/usr/bin/env bash\necho "unknown flag: $1" >&2\nexit 2\n' > "$quirky"
    chmod +x "$quirky"

    run bash -c '
        source "$1"
        set +e
        _binary_smoke_verdict "$2"
        echo "VERDICT=$_SMOKE_VERDICT"
        _CM_BIN="$2"
        _preflight_service_binary cm
        echo "PREFLIGHT_RC=$?"
    ' _ "$services" "$quirky"

    assert_output --partial "VERDICT=unsupported"
    assert_output --partial "PREFLIGHT_RC=0"
}

@test "acfs services preflight classifies a crashing binary as broken (#378 verdicts)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local crasher="$BATS_TEST_TMPDIR/crashing-cm"

    printf '#!/usr/bin/env bash\necho "Traceback (most recent call last)" >&2\nexit 1\n' > "$crasher"
    chmod +x "$crasher"

    run bash -c '
        source "$1"
        set +e
        _binary_smoke_verdict "$2"
        echo "VERDICT=$_SMOKE_VERDICT"
        _CM_BIN="$2"
        _preflight_service_binary cm
        echo "PREFLIGHT_RC=$?"
    ' _ "$services" "$crasher"

    assert_output --partial "VERDICT=broken"
    assert_output --partial "PREFLIGHT_RC=1"
}

@test "acfs services resolves managed binaries outside the caller's PATH (#382)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local bindir="$BATS_TEST_TMPDIR/hidden-bin"

    mkdir -p "$bindir"
    printf '#!/usr/bin/env bash\nexit 0\n' > "$bindir/cass"
    chmod +x "$bindir/cass"

    run env ACFS_BIN_DIR="$bindir" PATH="/usr/bin:/bin" bash -c '
        source "$1"
        set +e
        _user_binary_path cass
    ' _ "$services"

    assert_success
    assert_output "$bindir/cass"
}

@test "acfs services drift flags a service running a deleted executable (#381)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    run bash -c '
        source "$1"
        set +e
        _CASS_BIN="/home/u/.local/bin/cass"
        _AM_BIN=""; _CM_BIN=""
        _proc_fs_available() { return 0; }
        _service_process_pid() { [[ "$1" == "cass" ]] && printf "4242\n"; }
        _proc_exe_path() { _EXE_DELETED=true; _EXE_PATH="/home/u/.local/bin/cass"; return 0; }
        _file_sha256() {
            case "$1" in
                /proc/*) printf "%064d\n" 1 ;;
                *)       printf "%064d\n" 2 ;;
            esac
        }
        _short_sha() { printf "abc123abc123\n"; }
        _service_binary_drift cass
    ' _ "$services"

    assert_success
    assert_output --partial "cass|stale|"
    assert_output --partial "pid 4242 runs a deleted executable"
    assert_output --partial "installed: /home/u/.local/bin/cass"
}

@test "acfs services drift flags a replaced binary by inode identity (#381)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    run bash -c '
        source "$1"
        set +e
        _CASS_BIN="/home/u/.local/bin/cass"
        _proc_fs_available() { return 0; }
        _service_process_pid() { printf "77\n"; }
        _proc_exe_path() { _EXE_DELETED=false; _EXE_PATH="/home/u/.local/bin/cass"; return 0; }
        _file_identity() { case "$1" in /proc/*) printf "1:100\n" ;; *) printf "1:200\n" ;; esac; }
        _file_sha256() {
            case "$1" in
                /proc/*) printf "%064d\n" 1 ;;
                *)       printf "%064d\n" 2 ;;
            esac
        }
        _short_sha() { printf "deadbeefcafe\n"; }
        _service_binary_drift cass
    ' _ "$services"

    assert_success
    assert_output --partial "cass|stale|"
    assert_output --partial "sha256 deadbeefcafe"
}

@test "acfs services drift reports ok when the running executable is the installed one (#381)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    run bash -c '
        source "$1"
        set +e
        _CM_BIN="/home/u/.local/bin/cm"
        _proc_fs_available() { return 0; }
        _service_process_pid() { printf "88\n"; }
        _proc_exe_path() { _EXE_DELETED=false; _EXE_PATH="/home/u/.local/bin/cm"; return 0; }
        _file_identity() { printf "1:100\n"; }
        _service_binary_drift cm
    ' _ "$services"

    assert_success
    assert_output --partial "cm|ok|pid 88 runs /home/u/.local/bin/cm"
}

@test "acfs services drift compares content when a republished binary has a new inode (#490)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local dir="$BATS_TEST_TMPDIR/republish"

    mkdir -p "$dir"
    printf 'am 0.3.39 bytes\n' > "$dir/installed-am"
    printf 'am 0.3.39 bytes\n' > "$dir/old-cli"
    printf 'am 0.3.38 bytes\n' > "$dir/older-cli"

    run bash -c '
        source "$1"
        set +e
        dir="$2"
        _AM_BIN="$dir/installed-am"
        _proc_fs_available() { return 0; }
        _service_process_pid() { printf "1347\n"; }
        _file_identity() { case "$1" in /proc/*) printf "1:1357345\n" ;; *) printf "1:529764\n" ;; esac; }
        # Hash the file the fake service runs wherever the code reads /proc/<pid>/exe.
        eval "$(declare -f _file_sha256 | sed "1s/_file_sha256/_real_file_sha256/")"
        _file_sha256() { case "$1" in /proc/*) _real_file_sha256 "$RUNNING" ;; *) _real_file_sha256 "$1" ;; esac; }
        for running in old-cli older-cli; do
            for gone in false true; do
                RUNNING="$dir/$running"
                _proc_exe_path() { _EXE_DELETED=$gone; _EXE_PATH="$RUNNING"; return 0; }
                printf "%s deleted=%s: " "$running" "$gone"
                _service_binary_drift agent-mail
            done
        done
    ' _ "$services" "$dir"

    assert_success
    assert_output --partial "old-cli deleted=false: agent-mail|ok|pid 1347 runs identical content (sha256 "
    assert_output --partial ") via $dir/old-cli"
    assert_output --partial "old-cli deleted=true: agent-mail|ok|pid 1347 runs identical content (sha256 "
    assert_output --partial ") via deleted $dir/old-cli"
    assert_output --partial "older-cli deleted=false: agent-mail|stale|pid 1347 runs $dir/older-cli"
    assert_output --partial "older-cli deleted=true: agent-mail|stale|pid 1347 runs a deleted executable ($dir/older-cli)"
}

@test "acfs services hashes reject failed commands and malformed digests" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local hash_command="$BATS_TEST_TMPDIR/hash-command"
    local digest="" tool="" result=""
    printf -v digest '%064d' 1

    cat > "$hash_command" <<'EOF'
#!/usr/bin/env bash
case "$ACFS_TEST_HASH_RESULT" in
    valid)         printf '%064d  fixture\n' 1 ;;
    empty-failure) exit 1 ;;
    valid-failure) printf '%064d  fixture\n' 1; exit 1 ;;
    malformed)     printf '%s  fixture\n' 'not-a-digest' ;;
esac
EOF
    chmod +x "$hash_command"

    for tool in sha256sum shasum; do
        for result in valid empty-failure valid-failure malformed; do
            run env ACFS_TEST_HASH_RESULT="$result" bash -c '
                source "$1"
                set +e
                HASH_COMMAND="$2"
                HASH_TOOL="$3"
                _system_binary_path() {
                    [[ "$1" == "$HASH_TOOL" ]] || return 1
                    printf "%s\n" "$HASH_COMMAND"
                }
                _file_sha256 /fixture
            ' _ "$services" "$hash_command" "$tool"

            if [[ "$result" == valid ]]; then
                assert_success
                assert_output "$digest"
            else
                assert_failure
                assert_output ""
            fi
        done
    done
}

@test "acfs services drift reports unknown when either content hash is unavailable" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local missing="" gone=""

    run bash -c '
        source "$1"
        set +e
        _AM_BIN="/home/u/.local/bin/am"
        _proc_fs_available() { return 0; }
        _service_process_pid() { printf "1347\n"; }
        _proc_exe_path() { _EXE_DELETED=$gone; _EXE_PATH="/home/u/old-am"; return 0; }
        _file_identity() { case "$1" in /proc/*) printf "1:100\n" ;; *) printf "1:200\n" ;; esac; }
        _file_sha256() {
            case "$1" in
                /proc/*) [[ "$missing" != running && "$missing" != both ]] || return 1 ;;
                *)       [[ "$missing" != installed && "$missing" != both ]] || return 1 ;;
            esac
            printf "%064d\n" 1
        }
        for missing in running installed both; do
            for gone in false true; do
                printf "missing=%s deleted=%s: " "$missing" "$gone"
                _service_binary_drift agent-mail
            done
        done
    ' _ "$services"

    assert_success
    [ "${#lines[@]}" -eq 6 ]
    for missing in running installed both; do
        for gone in false true; do
            assert_output --partial "missing=$missing deleted=$gone: agent-mail|unknown|cannot compare content"
        done
    done
    refute_output --partial "|stale|"
    refute_output --partial "|ok|"
}

@test "acfs services drift reports not-running and unknown states without procfs (#381)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    run bash -c '
        source "$1"
        set +e
        _proc_fs_available() { return 0; }
        _service_process_pid() { return 1; }
        _service_binary_drift cass
        _service_process_pid() { printf "9\n"; }
        _proc_fs_available() { return 1; }
        _service_binary_drift cass
    ' _ "$services"

    assert_success
    assert_output --partial "cass|not-running|no live process"
    assert_output --partial "cass|unknown|no procfs on this platform"
}

@test "acfs services status warns loudly about running-binary drift (#381)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    run bash -c '
        source "$1"
        set +e
        _service_binary_drift() {
            case "$1" in
                cass) printf "cass|stale|pid 42 runs a deleted executable\n" ;;
                *)    printf "%s|not-running|no live process\n" "$1" ;;
            esac
        }
        _report_binary_drift
        echo "RC=$?"
    ' _ "$services"

    assert_output --partial "Running-binary drift"
    assert_output --partial "cass: pid 42 runs a deleted executable"
    assert_output --partial "acfs services restart cass"
    assert_output --partial "RC=1"
}

@test "acfs services drift --robot prints one machine-readable line per service (#381)" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"

    run bash -c '
        source "$1"
        set +e
        _initialize_bins() { _TMUX_BIN="/usr/bin/true"; }
        _service_binary_drift() { printf "%s|not-running|no live process\n" "$1"; }
        cmd_drift --robot
        echo "RC=$?"
    ' _ "$services"

    assert_output --partial "agent-mail|not-running|no live process"
    assert_output --partial "cm|not-running|no live process"
    assert_output --partial "cass|not-running|no live process"
    assert_output --partial "RC=0"
}

@test "acfs services human drift does not claim unknown comparisons are current" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local scenario=""

    for scenario in unknown-only mixed stale; do
        run bash -c '
            source "$1"
            set +e
            SCENARIO="$2"
            _load_service_selection() {
                _SERVICE_SELECTION_MODE=scoped
                _SELECTED_SERVICES=(agent-mail)
                if [[ "$SCENARIO" != unknown-only ]]; then
                    _SELECTED_SERVICES+=(cm cass)
                fi
                return 0
            }
            _initialize_bins() { return 0; }
            _service_binary_drift() {
                case "$1" in
                    agent-mail) printf "agent-mail|unknown|cannot read executable content\n" ;;
                    cm) printf "cm|ok|pid 7 runs the installed binary\n" ;;
                    cass)
                        if [[ "$SCENARIO" == stale ]]; then
                            printf "cass|stale|pid 42 runs different content\n"
                        else
                            printf "cass|not-running|no live process\n"
                        fi
                        ;;
                esac
            }
            cmd_drift
        ' _ "$services" "$scenario"

        assert_failure
        assert_output --partial "Running-binary comparison incomplete"
        assert_output --partial "agent-mail: cannot read executable content"
        refute_output --partial "Every running ACFS-managed service is executing its installed binary."
        refute_output --partial "acfs services restart agent-mail"
        refute_output --partial "acfs services restart cm"
        if [[ "$scenario" == stale ]]; then
            assert_output --partial "Running-binary drift"
            assert_output --partial "cass: pid 42 runs different content"
            assert_output --partial "acfs services restart cass"
        else
            refute_output --partial "acfs services restart"
            refute_output --partial "Running-binary drift:"
        fi
    done
}

@test "acfs services robot drift preserves unknown and stale exit semantics" {
    local services="$PROJECT_ROOT/scripts/lib/acfs-services.sh"
    local scenario=""

    for scenario in unknown stale; do
        run bash -c '
            source "$1"
            set +e
            SCENARIO="$2"
            _load_service_selection() {
                _SERVICE_SELECTION_MODE=scoped
                _SELECTED_SERVICES=(agent-mail cm cass)
            }
            _initialize_bins() { return 0; }
            _service_binary_drift() {
                case "$1" in
                    agent-mail) printf "agent-mail|unknown|cannot read executable content\n" ;;
                    cm) printf "cm|ok|pid 7 runs the installed binary\n" ;;
                    cass)
                        if [[ "$SCENARIO" == stale ]]; then
                            printf "cass|stale|pid 42 runs different content\n"
                        else
                            printf "cass|not-running|no live process\n"
                        fi
                        ;;
                esac
            }
            cmd_drift --robot
        ' _ "$services" "$scenario"

        [ "${#lines[@]}" -eq 3 ]
        assert_output --partial "agent-mail|unknown|cannot read executable content"
        assert_output --partial "cm|ok|pid 7 runs the installed binary"
        refute_output --partial "acfs services restart"
        if [[ "$scenario" == stale ]]; then
            [ "$status" -eq 1 ]
            assert_output --partial "cass|stale|pid 42 runs different content"
        else
            assert_success
            assert_output --partial "cass|not-running|no live process"
        fi
    done
}

@test "acfs doctor runs the managed-service drift check (#381)" {
    local doctor="$PROJECT_ROOT/scripts/lib/doctor.sh"

    run grep -F '"$bash_bin" --noprofile --norc -p "$service_manager" drift --robot' "$doctor"
    assert_success

    run grep -F 'check_service_binary_drift' "$doctor"
    assert_success
}

@test "acfs update reports managed services still running a replaced binary (#381)" {
    local fake_home="$BATS_TEST_TMPDIR/acfs-home"

    mkdir -p "$fake_home/scripts/lib"
    printf '#!/usr/bin/env bash\nprintf "cass|stale|pid 42 runs a deleted executable\\n"\nprintf "cm|ok|pid 43 runs /home/u/.local/bin/cm\\n"\n' \
        > "$fake_home/scripts/lib/acfs-services.sh"
    chmod +x "$fake_home/scripts/lib/acfs-services.sh"

    run bash -c '
        source "$1"
        set +e
        fake_home="$2"
        update_runtime_acfs_home() { printf "%s\n" "$fake_home"; }
        DRY_RUN=false
        update_report_service_binary_drift
        echo "RC=$?"
    ' _ "$PROJECT_ROOT/scripts/lib/update.sh" "$fake_home"

    assert_output --partial "Updated tools are installed but not live"
    assert_output --partial "cass: pid 42 runs a deleted executable"
    assert_output --partial "acfs services restart cass"
    assert_output --partial "RC=0"
    refute_output --partial "cm: pid 43"
}

# A fake acfs-services.sh for #464: `drift --robot` reports cm and cass stale
# until `restart <svc>` flips that service to ok; restarts are recorded.
_write_drift_restart_fake() {
    local fake_home="$1"
    local restart_rc="${2:-0}"
    mkdir -p "$fake_home/scripts/lib"
    cat > "$fake_home/scripts/lib/acfs-services.sh" <<EOF
#!/usr/bin/env bash
state_dir="$fake_home"
case "\$1" in
    drift)
        for s in agent-mail cm cass; do
            if [[ "\$s" == agent-mail || -e "\$state_dir/restarted-\$s" ]]; then
                printf '%s|ok|pid 1 runs /home/u/.local/bin/%s\n' "\$s" "\$s"
            else
                printf '%s|stale|pid 42 runs a deleted executable (%s)\n' "\$s" "\$s"
            fi
        done
        ;;
    restart)
        printf '%s\n' "\$2" >> "\$state_dir/restart-calls"
        [[ $restart_rc -eq 0 ]] || exit $restart_rc
        : > "\$state_dir/restarted-\$2"
        ;;
esac
EOF
    chmod +x "$fake_home/scripts/lib/acfs-services.sh"
}

_run_drift_report() {
    local fake_acfs_home="$1"
    local fake_target_home="${fake_acfs_home%/*}"
    run env HOME="$fake_target_home" TARGET_HOME="$fake_target_home" ACFS_HOME="$fake_acfs_home" bash -c '
        source "$1"
        set +e
        fake_home="$2"
        update_runtime_acfs_home() { printf "%s\n" "$fake_home"; }
        DRY_RUN=false
        update_report_service_binary_drift
        echo "RC=$?"
    ' _ "$PROJECT_ROOT/scripts/lib/update.sh" "$fake_acfs_home"
}

@test "drift report restarts only the stale services named in ACFS_UPDATE_RESTART_SERVICES (#464)" {
    local fake_home="$BATS_TEST_TMPDIR/acfs-home-464/.acfs"
    _write_drift_restart_fake "$fake_home"

    ACFS_UPDATE_RESTART_SERVICES="cm, agent-mail cm" _run_drift_report "$fake_home"

    assert_output --partial "cm: pid 42 runs a deleted executable (cm)"
    assert_output --partial "cass: pid 42 runs a deleted executable (cass)"
    assert_output --partial "Restarted cm; it now runs the installed binary"
    refute_output --partial "Restarted cass"
    refute_output --partial "Restarted agent-mail"
    # cass is still stale and not opted in, so the manual guidance stays.
    assert_output --partial "acfs services restart cass"
    assert_output --partial "RC=0"
    # agent-mail was listed but is current; cm was listed twice.
    [[ "$(cat "$fake_home/restart-calls")" == "cm" ]]
}

@test "drift report restarts nothing without ACFS_UPDATE_RESTART_SERVICES (#464)" {
    local fake_home="$BATS_TEST_TMPDIR/acfs-home-464-unset"
    _write_drift_restart_fake "$fake_home"

    unset ACFS_UPDATE_RESTART_SERVICES
    _run_drift_report "$fake_home"

    assert_output --partial "Updated tools are installed but not live"
    assert_output --partial "ACFS_UPDATE_RESTART_SERVICES=<names>"
    refute_output --partial "Restarted"
    [[ ! -e "$fake_home/restart-calls" ]]
}

@test "drift report names an unknown ACFS_UPDATE_RESTART_SERVICES entry and restarts nothing for it (#464)" {
    local fake_home="$BATS_TEST_TMPDIR/acfs-home-464-unknown"
    _write_drift_restart_fake "$fake_home"

    ACFS_UPDATE_RESTART_SERVICES="cmm" _run_drift_report "$fake_home"

    assert_output --partial "ignoring unknown service 'cmm' (managed: agent-mail cm cass)"
    [[ ! -e "$fake_home/restart-calls" ]]
}

@test "drift report says when an opted-in restart fails (#464)" {
    local fake_home="$BATS_TEST_TMPDIR/acfs-home-464-fail/.acfs"
    _write_drift_restart_fake "$fake_home" 3

    ACFS_UPDATE_RESTART_SERVICES="cass" _run_drift_report "$fake_home"

    assert_output --partial "Restart of cass failed (exit 3); it still runs the old binary"
    assert_output --partial "RC=0"
}

@test "acfs update skips the drift report during a dry run (#381)" {
    run bash -c '
        source "$1"
        set +e
        update_runtime_acfs_home() { echo "SHOULD_NOT_BE_CALLED" >&2; printf "/nonexistent\n"; }
        DRY_RUN=true
        update_report_service_binary_drift
        echo "RC=$?"
    ' _ "$PROJECT_ROOT/scripts/lib/update.sh"

    assert_output --partial "RC=0"
    refute_output --partial "SHOULD_NOT_BE_CALLED"
}

@test "update.sh: UBS installs never wire agent hooks (#400) or add a second ast-grep" {
    # --easy-mode auto-accepts the UBS installer's hook prompts. Run from $HOME
    # by the nightly, that reinstalled the legacy git_safety_guard the update
    # had just removed and rewrote ~/.claude/settings.json with
    # $CLAUDE_PROJECT_DIR-relative paths every night. ACFS owns agent hooks.
    local update="$PROJECT_ROOT/scripts/lib/update.sh"

    # ACFS builds ast-grep with Cargo. The UBS installer runs without
    # ~/.cargo/bin on PATH, so on fresh machines it put its own older copy in
    # ~/.local/bin, and `acfs update` then failed on the shadowed one.
    # Every route that runs the UBS installer has to opt out of both.
    local route calls
    for route in install.sh scripts/lib/{update,doctor_fix,stack}.sh; do
        calls="$(grep -E 'ubs"? .*--easy-mode' "$PROJECT_ROOT/$route")"
        [[ -n "$calls" ]]
        run grep -vF -e '--easy-mode --skip-hooks --skip-ast-grep' <<< "$calls"
        assert_failure
    done
    run grep -F "'--easy-mode' '--skip-hooks' '--skip-ast-grep'" \
        "$PROJECT_ROOT/scripts/generated/install_stack.sh"
    assert_success
}

@test "acfs origin check: insteadOf-injected credentials are accepted but never logged" {
    local tokened="https://x-access-token:gho_FAKE0000000000000000000000000000000@github.com/Dicklesworthstone/agentic_coding_flywheel_setup.git"

    run acfs_strip_url_userinfo "$tokened"
    assert_success
    assert_output "https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup.git"

    run is_expected_acfs_origin_url "$tokened"
    assert_success

    run is_expected_acfs_origin_url "https://x-access-token:gho_FAKE@example.com/Dicklesworthstone/agentic_coding_flywheel_setup.git"
    assert_failure

    run acfs_strip_url_userinfo "git@github.com:Dicklesworthstone/agentic_coding_flywheel_setup.git"
    assert_output "git@github.com:Dicklesworthstone/agentic_coding_flywheel_setup.git"
}

_tmpdir_probe_under_file_size_limit() {
    ulimit -f 64
    update_tmpdir_accepts_writes "$1"
}

@test "tmpdir: probe rejects a dir that takes mktemp but refuses the write" {
    local dir
    dir="$(create_temp_dir)"

    run update_tmpdir_accepts_writes "$dir"
    assert_success

    # A file-size limit stands in for a spent tmpfs usrquota: mktemp still
    # succeeds, then the write fails, as /tmp did for ubuntu on fmd.
    run _tmpdir_probe_under_file_size_limit "$dir"
    assert_failure
    [ -z "$(ls -A "$dir")" ]

    run update_tmpdir_accepts_writes "$dir/missing"
    assert_failure
}

@test "tmpdir: a TMPDIR that takes a test write is kept" {
    local dir
    dir="$(create_temp_dir)"
    export TMPDIR="$dir"

    update_ensure_writable_tmpdir 2>"$HOME/tmpdir.err"

    [ "$TMPDIR" = "$dir" ]
    [ -z "$UPDATE_TMPDIR_SWITCH_NOTE" ]
    [ ! -s "$HOME/tmpdir.err" ]
    [ -z "$(ls -A "$dir")" ]
}

@test "tmpdir: a TMPDIR that refuses writes moves the run to the first fallback that takes one" {
    local bad good
    bad="$(create_temp_dir)"
    good="$(create_temp_dir)"
    update_tmpdir_accepts_writes() { [[ "$1" == "$good" ]]; }
    export TMPDIR="$bad" ACFS_UPDATE_TMPDIR="$good"

    update_ensure_writable_tmpdir 2>"$HOME/tmpdir.err"

    [ "$TMPDIR" = "$good" ]
    [[ "$UPDATE_TMPDIR_SWITCH_NOTE" == "TMPDIR $bad refuses writes"*"using $good for this run" ]]
    grep -qF "TMPDIR $bad refuses writes" "$HOME/tmpdir.err"
}

@test "tmpdir: with no other fallback the run moves to the home cache" {
    local bad saved_umask actual_umask directory
    bad="$(create_temp_dir)"
    update_tmpdir_accepts_writes() { [[ "$1" == "$HOME/.cache/acfs/tmp" ]]; }
    unset ACFS_UPDATE_TMPDIR
    export TMPDIR="$bad"

    saved_umask="$(umask)"
    umask 002
    update_ensure_writable_tmpdir 2>/dev/null
    actual_umask="$(umask)"
    umask "$saved_umask"

    [ "$TMPDIR" = "$HOME/.cache/acfs/tmp" ]
    [ -d "$HOME/.cache/acfs/tmp" ]
    [[ "$actual_umask" == 0002 ]]
    for directory in "$HOME/.cache" "$HOME/.cache/acfs" "$TMPDIR"; do
        [[ "$(stat -c '%u:%a' "$directory")" == "$(id -u):700" ]]
    done
    # This earlier fallback must not poison authenticated staging's ancestry.
    source_lib "security"
    run acfs_prepare_installer_tmpdir "$HOME" mcp_agent_mail
    assert_success
    [[ "$output" == "$HOME/.cache/acfs/installer-tmp/mcp_agent_mail."* ]]
    [[ "$(stat -c '%u:%a' "$output")" == "$(id -u):700" ]]
}

@test "tmpdir: when nothing takes a write TMPDIR stays and the run warns" {
    local bad
    bad="$(create_temp_dir)"
    update_tmpdir_accepts_writes() { return 1; }
    unset ACFS_UPDATE_TMPDIR
    export TMPDIR="$bad"

    run update_ensure_writable_tmpdir
    assert_success
    assert_output --partial "no fallback took a test write"

    update_ensure_writable_tmpdir 2>/dev/null
    [ "$TMPDIR" = "$bad" ]
    [ -z "$UPDATE_TMPDIR_SWITCH_NOTE" ]
}

@test "tmpdir: dry-run never writes a probe" {
    local probed="$HOME/probed"
    update_tmpdir_accepts_writes() { touch "$probed"; return 1; }
    export DRY_RUN=true TMPDIR="$(create_temp_dir)"

    update_ensure_writable_tmpdir

    [ ! -e "$probed" ]
}

# A head that refuses its first write, like /tmp at a spent per-user tmpfs
# quota (mktemp succeeds, the data write fails), then behaves normally.
_staging_head_refusing_first_write() {
    local real_head stub_dir
    real_head="$(update_system_binary_path head)"
    stub_dir="$(create_temp_dir)"
    STAGING_HEAD_CALLS="$stub_dir/calls"
    : > "$STAGING_HEAD_CALLS"
    STAGING_FAKE_HEAD="$stub_dir/head"
    printf '#!/bin/bash\nn=$(wc -l < "%s")\necho x >> "%s"\n[[ "$n" -ge 1 ]] || exit 1\nexec "%s" "$@"\n' \
        "$STAGING_HEAD_CALLS" "$STAGING_HEAD_CALLS" "$real_head" > "$STAGING_FAKE_HEAD"
    chmod 0755 "$STAGING_FAKE_HEAD"
    eval "$(declare -f update_system_binary_path | sed '1s/update_system_binary_path/_staging_real_binary_path/')"
    update_system_binary_path() {
        if [[ "$1" == head ]]; then printf '%s\n' "$STAGING_FAKE_HEAD"; else _staging_real_binary_path "$@"; fi
    }
}

# These probes must use the real system temp roots, but their bytes must
# survive the test. Supply only the cleanup transport: it accepts the exact
# rm contract and moves this test's owned files into its private HOME. The
# caller must still request cleanup and leave no original temp pathname.
_staging_retain_removed_files() {
    export STAGING_RETAIN_PREFIX="$1"
    export STAGING_RETAIN_DIR="$HOME/staging-retained"
    export STAGING_REAL_MV STAGING_REAL_STAT
    STAGING_REAL_MV="$(update_system_binary_path mv)"
    STAGING_REAL_STAT="$(update_system_binary_path stat)"
    mkdir -p "$STAGING_RETAIN_DIR"
    local retaining_rm="$HOME/retaining-rm"
    cat > "$retaining_rm" <<'EOF'
#!/bin/bash
set -euo pipefail
[[ $# -eq 3 && "$1" == -f && "$2" == -- ]] || exit 64
file="$3"
case "$file" in
    /tmp/"$STAGING_RETAIN_PREFIX".*|/var/tmp/"$STAGING_RETAIN_PREFIX".*) ;;
    *) exit 65 ;;
esac
[[ -e "$file" || -L "$file" ]] || exit 0
[[ -f "$file" && ! -L "$file" ]] || exit 66
[[ "$("$STAGING_REAL_STAT" -c %u -- "$file")" == "$EUID" ]] || exit 67
destination="$STAGING_RETAIN_DIR/${file##*/}"
[[ ! -e "$destination" && ! -L "$destination" ]] || exit 68
"$STAGING_REAL_MV" -n -- "$file" "$destination"
[[ ! -e "$file" && ! -L "$file" ]]
EOF
    chmod 0755 "$retaining_rm"
    eval "$(declare -f update_system_binary_path | sed '1s/update_system_binary_path/_staging_cleanup_real_binary_path/')"
    update_system_binary_path() {
        if [[ "$1" == rm ]]; then printf '%s\n' "$HOME/retaining-rm"; else _staging_cleanup_real_binary_path "$@"; fi
    }
}

@test "verified installer staging: /tmp that takes mktemp but refuses the write falls back to /var/tmp" {
    [[ ! -L /tmp && -d /var/tmp && -k /var/tmp ]] || skip "needs a real /tmp and a sticky /var/tmp"
    local prefix="acfs-bats-stage-$$" file=""
    _staging_head_refusing_first_write
    _staging_retain_removed_files "$prefix"
    update_run_in_target_context() { shift; "$@"; }

    file="$(update_create_target_readable_temp_file "$prefix")"

    [[ "$file" == /var/tmp/"$prefix".* && -f "$file" && ! -s "$file" ]] || fail "got: $file"
    "$(update_system_binary_path rm)" -f -- "$file"
    [[ -z "$(compgen -G "/tmp/$prefix.*")$(compgen -G "/var/tmp/$prefix.*")" ]] || fail "probe file left behind"
    local -a retained=("$STAGING_RETAIN_DIR"/"$prefix".*)
    [[ "${#retained[@]}" -eq 2 && -f "${retained[0]}" && -f "${retained[1]}" ]] || fail "both probe files must be retained"
}

@test "verified installer staging: fails closed when no system temp dir takes the write" {
    local prefix="acfs-bats-stage-full-$$" out="" rc=0
    _staging_retain_removed_files "$prefix"
    update_run_in_target_context() { shift; "$@"; }

    out="$(ulimit -f 64; update_create_target_readable_temp_file "$prefix" 2>/dev/null)" || rc=$?

    [[ "$rc" -ne 0 && -z "$out" ]] || fail "rc=$rc out=$out"
    [[ -z "$(compgen -G "/tmp/$prefix.*")$(compgen -G "/var/tmp/$prefix.*")" ]] || fail "probe file left behind"
    local -a retained=("$STAGING_RETAIN_DIR"/"$prefix".*)
    [[ "${#retained[@]}" -eq 2 && -f "${retained[0]}" && -f "${retained[1]}" ]] || fail "both failed-write probes must be retained"
}

# The Version header names the git checkout; fleet nightlies run the deployed
# ~/.acfs copy, so the header also says whether that copy matches.
_provenance_fixture() {
    PROV_REPO="$(create_temp_dir)/checkout"
    PROV_DEPLOYED="$(create_temp_dir)/acfs"
    mkdir -p "$PROV_REPO/scripts/lib" "$PROV_DEPLOYED/scripts/lib"
    printf '#!/usr/bin/env bash\necho current\n' > "$PROV_REPO/scripts/lib/update.sh"
    git -C "$PROV_REPO" init -q
    git -C "$PROV_REPO" add scripts/lib/update.sh
    git -C "$PROV_REPO" -c user.name=t -c user.email=t@example.invalid commit -q -m init
    ACFS_REPO_ROOT="$PROV_REPO"
}

@test "update log runtime line: a deployed copy matching the checkout commit says so" {
    _provenance_fixture
    cp "$PROV_REPO/scripts/lib/update.sh" "$PROV_DEPLOYED/scripts/lib/update.sh"
    SCRIPT_DIR="$PROV_DEPLOYED/scripts/lib"

    run update_runtime_provenance_line
    assert_success
    assert_output "Runtime: $PROV_DEPLOYED (deployed copy; update.sh matches that commit)"
}

@test "update log runtime line: a stale deployed copy is called out" {
    _provenance_fixture
    printf '#!/usr/bin/env bash\necho older\n' > "$PROV_DEPLOYED/scripts/lib/update.sh"
    SCRIPT_DIR="$PROV_DEPLOYED/scripts/lib"

    run update_runtime_provenance_line
    assert_success
    assert_output --partial "update.sh differs from that commit"
    assert_output --partial "a self-updating acfs update deploys it"

    # A working-tree edit does not count: the Version line names HEAD.
    cp "$PROV_DEPLOYED/scripts/lib/update.sh" "$PROV_REPO/scripts/lib/update.sh"
    run update_runtime_provenance_line
    assert_output --partial "differs from that commit"
}

@test "update log runtime line: running from the checkout itself adds no line" {
    _provenance_fixture
    SCRIPT_DIR="$PROV_REPO/scripts/lib"

    run update_runtime_provenance_line
    assert_failure
    assert_output ""
}

@test "update log runtime line: init_logging writes it under Version" {
    _provenance_fixture
    printf '#!/usr/bin/env bash\necho older\n' > "$PROV_DEPLOYED/scripts/lib/update.sh"
    SCRIPT_DIR="$PROV_DEPLOYED/scripts/lib"
    UPDATE_LOG_DIR="$(create_temp_dir)"
    ACFS_VERSION_DISPLAY="v0.10.0+abc1234"
    update_is_read_only_mode() { return 1; }

    init_logging

    run grep -A1 '^Version: v0.10.0+abc1234$' "$UPDATE_LOG_FILE"
    assert_success
    assert_output --partial "Runtime: $PROV_DEPLOYED (deployed copy; update.sh differs from that commit"
}

# Release metadata and installer execution are fixtures. Hashing, target-user
# command execution, pathname checks and the no-op decision use real code.
_asb_current_fixture() {
    unset DEST ASB_SYSTEM ASB_VERSION ASB_UNSAFE_MAIN ACFS_VERIFIED_INSTALLER_CACHE
    FORCE_MODE=false
    DRY_RUN=false
    ASB_TEST_TAG=v1.2.3
    ASB_TEST_PAGE=""
    ASB_TEST_PIN=9069cd335b79bab7047271bbabb2ba018423a3a4fb95916c4ee9d5f11582bd94
    ASB_TEST_MANIFEST_RC=0
    ASB_TEST_SECURITY_RC=0
    ASB_TEST_INSTALL_RC=0
    ASB_TEST_PUBLISH=false
    ASB_TEST_HELD=false
    ASB_TEST_BACKOFF=false
    mkdir -p "$HOME/.local/bin"
    printf '#!/usr/bin/env bash\nprintf executed >> "$HOME/asb-payload-ran"\nprintf "asb 1.2.3\\n"\n' > "$HOME/asb-release"
    chmod 0755 "$HOME/asb-release"
    cp "$HOME/asb-release" "$HOME/.local/bin/asb"
    _asb_current_manifest
    : > "$HOME/asb-requests"
    : > "$HOME/asb-installs"
    : > "$HOME/asb-security"
    declare -gA KNOWN_INSTALLERS=([asb]="https://raw.githubusercontent.com/Dicklesworthstone/agent_settings_backup_script/main/install.sh")
    # Keep all filesystem operations confined even when Bats is run as root.
    update_target_home() { printf '%s\n' "$HOME"; }
    update_require_security() {
        printf 'security\n' >> "$HOME/asb-security"
        return "$ASB_TEST_SECURITY_RC"
    }
    get_checksum() { printf '%s\n' "$ASB_TEST_PIN"; }
    update_tool_hold_details() {
        [[ "$ASB_TEST_HELD" == true ]] || return 1
        UPDATE_LAST_HOLD_TOOL=asb
        UPDATE_LAST_HOLD_DETAILS="owner=operator reason=maintenance"
    }
    update_rollback_state_lookup() { return 1; }
    update_tool_rollback_backoff_details() {
        [[ "$ASB_TEST_BACKOFF" == true ]] || return 1
        UPDATE_LAST_BACKOFF_DETAILS="recent failed installation"
    }
    update_curl() {
        local url="${*: -1}"
        printf '%s\n' "$url" >> "$HOME/asb-requests"
        case "$url" in
            'https://github.com/Dicklesworthstone/agent_settings_backup_script/releases/latest')
                printf '%s\n' "${ASB_TEST_PAGE:-https://github.com/Dicklesworthstone/agent_settings_backup_script/releases/tag/$ASB_TEST_TAG}"
                ;;
            "https://github.com/Dicklesworthstone/agent_settings_backup_script/releases/download/$ASB_TEST_TAG/asb-checksums.txt")
                cat "$HOME/asb-manifest"
                return "$ASB_TEST_MANIFEST_RC"
                ;;
            *) return 22 ;;
        esac
    }
    update_run_verified_installer() {
        printf 'legacy' >> "$HOME/asb-installs"
        printf ' <%s>' "$@" >> "$HOME/asb-installs"
        printf '\n' >> "$HOME/asb-installs"
        return "$ASB_TEST_INSTALL_RC"
    }
    update_run_verified_installer_with_env() {
        printf 'pinned' >> "$HOME/asb-installs"
        printf ' <%s>' "$@" >> "$HOME/asb-installs"
        printf '\n' >> "$HOME/asb-installs"
        if [[ "$ASB_TEST_PUBLISH" == true && "$ASB_TEST_INSTALL_RC" == 0 ]]; then
            cp "$HOME/asb-release" "$HOME/.local/bin/asb"
            chmod 0755 "$HOME/.local/bin/asb"
        fi
        return "$ASB_TEST_INSTALL_RC"
    }
    log_to_file() { printf '%s\n' "$*" >> "$HOME/asb-log"; }
}

_asb_current_manifest() {
    local digest=""
    digest="$(sha256sum < "$HOME/asb-release")"
    printf '%s  asb\n' "${digest%% *}" > "$HOME/asb-manifest"
}

@test "ASB current release: repeated identical updates fetch only metadata and never execute the script" {
    _asb_current_fixture
    local before="" iteration=""
    before="$(stat -c '%i:%Y:%s' "$HOME/.local/bin/asb")"
    for iteration in 1 2 3; do
        update_run_asb_installer
        [[ "$UPDATE_LAST_CURRENT_DETAILS" == "already v1.2.3; installed release checksum verified" ]]
    done
    [[ ! -s "$HOME/asb-installs" && ! -e "$HOME/asb-payload-ran" ]]
    [[ "$(stat -c '%i:%Y:%s' "$HOME/.local/bin/asb")" == "$before" ]]
    [[ "$(wc -l < "$HOME/asb-requests")" -eq 6 ]]
}

@test "ASB current release: missing installation is installed once and then verified without installation" {
    _asb_current_fixture
    mv "$HOME/.local/bin/asb" "$HOME/asb-missing-retained"
    ASB_TEST_PUBLISH=true
    update_run_asb_installer
    [[ -z "$UPDATE_LAST_CURRENT_DETAILS" ]]
    update_run_asb_installer
    [[ -n "$UPDATE_LAST_CURRENT_DETAILS" ]]
    [[ "$(cat "$HOME/asb-installs")" == 'pinned <asb> <ASB_VERSION=v1.2.3>' ]]
    [[ ! -e "$HOME/asb-payload-ran" ]]
}

@test "ASB current release: altered script reporting the same version is repaired before execution" {
    _asb_current_fixture
    printf '# altered after installation\n' >> "$HOME/.local/bin/asb"
    ASB_TEST_PUBLISH=true
    update_run_asb_installer
    [[ -z "$UPDATE_LAST_CURRENT_DETAILS" ]]
    [[ ! -e "$HOME/asb-payload-ran" ]]
    cmp "$HOME/asb-release" "$HOME/.local/bin/asb"
    update_run_asb_installer
    [[ -n "$UPDATE_LAST_CURRENT_DETAILS" ]]
    [[ "$(wc -l < "$HOME/asb-installs")" -eq 1 ]]
}

@test "ASB current release: changed release manifest at the same tag invalidates the no-op" {
    _asb_current_fixture
    printf '# republished release payload\n' >> "$HOME/asb-release"
    _asb_current_manifest
    ASB_TEST_PUBLISH=true
    update_run_asb_installer
    [[ -z "$UPDATE_LAST_CURRENT_DETAILS" ]]
    cmp "$HOME/asb-release" "$HOME/.local/bin/asb"
    update_run_asb_installer
    [[ -n "$UPDATE_LAST_CURRENT_DETAILS" ]]
    [[ "$(wc -l < "$HOME/asb-installs")" -eq 1 ]]
}

@test "ASB current release: actual upgrade installs the freshly resolved exact tag" {
    _asb_current_fixture
    ASB_TEST_TAG=v1.2.4
    printf '#!/usr/bin/env bash\nprintf "asb 1.2.4\\n"\n' > "$HOME/asb-release"
    _asb_current_manifest
    ASB_TEST_PUBLISH=true
    update_run_asb_installer
    [[ "$(cat "$HOME/asb-installs")" == 'pinned <asb> <ASB_VERSION=v1.2.4>' ]]
    update_run_asb_installer
    [[ "$UPDATE_LAST_CURRENT_DETAILS" == "already v1.2.4; installed release checksum verified" ]]
    [[ "$(wc -l < "$HOME/asb-installs")" -eq 1 ]]
}

@test "ASB current release: malformed duplicate or missing manifest entries never authorize a skip" {
    _asb_current_fixture
    ASB_TEST_INSTALL_RC=37
    local valid="" entry=""
    valid="$(cat "$HOME/asb-manifest")"
    for entry in "$valid"$'\n'"$valid" "bad  asb" "${valid/asb/other-tool}" "$valid extra-field" ""; do
        printf '%s\n' "$entry" > "$HOME/asb-manifest"
        run update_run_asb_installer
        [[ "$status" -eq 37 ]]
    done
    [[ "$(wc -l < "$HOME/asb-installs")" -eq 5 ]]
    [[ ! -e "$HOME/asb-payload-ran" ]]
}

@test "ASB current release: failed metadata transfer cannot accept a valid partial response" {
    _asb_current_fixture
    ASB_TEST_MANIFEST_RC=22
    ASB_TEST_INSTALL_RC=37
    run update_run_asb_installer
    [[ "$status" -eq 37 ]]
    [[ "$(cat "$HOME/asb-installs")" == 'pinned <asb> <ASB_VERSION=v1.2.3>' ]]
}

@test "ASB current release: release redirect must identify a valid tag in the canonical repository" {
    _asb_current_fixture
    ASB_TEST_INSTALL_RC=37
    local page=""
    for page in \
        'https://github.com/other/asb/releases/tag/v1.2.3' \
        'https://github.com/Dicklesworthstone/agent_settings_backup_script/releases/tag/v1.2.3/extra' \
        'https://github.com/Dicklesworthstone/agent_settings_backup_script/releases/tag/main'; do
        ASB_TEST_PAGE="$page"
        run update_run_asb_installer
        [[ "$status" -eq 37 ]]
    done
    [[ "$(wc -l < "$HOME/asb-requests")" -eq 3 ]]
    [[ "$(wc -l < "$HOME/asb-installs")" -eq 3 ]]
    [[ "$(head -1 "$HOME/asb-installs")" == 'legacy <asb>' ]]
}

@test "ASB current release: explicit version selects its manifest and survives a real install" {
    _asb_current_fixture
    ASB_VERSION=1.2.3
    update_run_asb_installer
    [[ -n "$UPDATE_LAST_CURRENT_DETAILS" && ! -s "$HOME/asb-installs" ]]
    [[ "$(wc -l < "$HOME/asb-requests")" -eq 1 ]]
    printf '# corrupt\n' >> "$HOME/.local/bin/asb"
    update_run_asb_installer
    [[ -z "$UPDATE_LAST_CURRENT_DETAILS" ]]
    [[ "$(cat "$HOME/asb-installs")" == 'pinned <asb> <ASB_VERSION=v1.2.3>' ]]
}

@test "ASB current release: force reinstalls identical bytes and dry-run is side effect free" {
    _asb_current_fixture
    FORCE_MODE=true
    update_run_asb_installer
    [[ -z "$UPDATE_LAST_CURRENT_DETAILS" ]]
    [[ "$(cat "$HOME/asb-installs")" == 'pinned <asb> <ASB_VERSION=v1.2.3>' ]]
    [[ "$(wc -l < "$HOME/asb-requests")" -eq 1 ]]
    DRY_RUN=true
    UPDATE_LAST_CURRENT_DETAILS="stale earlier result"
    update_run_asb_installer
    [[ -z "$UPDATE_LAST_CURRENT_DETAILS" ]]
    [[ "$(wc -l < "$HOME/asb-installs")" -eq 1 ]]
    [[ "$(wc -l < "$HOME/asb-requests")" -eq 1 ]]
    [[ "$(wc -l < "$HOME/asb-security")" -eq 1 ]]
}

@test "ASB current release: holds including forced runs and rollback backoff precede release requests" {
    _asb_current_fixture
    ASB_TEST_HELD=true
    FORCE_MODE=true
    run update_run_asb_installer
    [[ "$status" -eq "$UPDATE_EXIT_HELD" ]]
    assert_output --partial "owner=operator reason=maintenance"
    ASB_TEST_HELD=false
    FORCE_MODE=false
    ASB_TEST_BACKOFF=true
    run update_run_asb_installer
    [[ "$status" -eq "$UPDATE_EXIT_ROLLBACK_BACKOFF" ]]
    [[ ! -s "$HOME/asb-requests" && ! -s "$HOME/asb-installs" && ! -s "$HOME/asb-security" ]]
}

@test "ASB current release: unavailable security and malformed installer pins remain failures" {
    _asb_current_fixture
    ASB_TEST_SECURITY_RC=1
    run update_run_asb_installer
    [[ "$status" -eq 1 ]]
    ASB_TEST_SECURITY_RC=0
    local pin=""
    for pin in "" 'malformed'; do
        ASB_TEST_PIN="$pin"
        run update_run_asb_installer
        [[ "$status" -eq "$UPDATE_EXIT_CHECKSUM" ]]
    done
    [[ ! -s "$HOME/asb-requests" && ! -s "$HOME/asb-installs" ]]
}

@test "ASB current release: an unreviewed installer pin or URL always uses the verified installer" {
    _asb_current_fixture
    ASB_TEST_INSTALL_RC=37
    local reviewed="$ASB_TEST_PIN"
    ASB_TEST_PIN="$(printf 'a%.0s' {1..64})"
    run update_run_asb_installer
    [[ "$status" -eq 37 ]]
    ASB_TEST_PIN="$reviewed"
    KNOWN_INSTALLERS[asb]='https://example.invalid/asb/install.sh'
    run update_run_asb_installer
    [[ "$status" -eq 37 ]]
    [[ ! -s "$HOME/asb-requests" && "$(wc -l < "$HOME/asb-installs")" -eq 2 ]]
}

@test "ASB current release: custom unsafe offline and unknown requests retain the original installer path" {
    _asb_current_fixture
    ASB_TEST_INSTALL_RC=37
    local name=""
    for name in DEST ASB_SYSTEM ASB_UNSAFE_MAIN ACFS_VERIFIED_INSTALLER_CACHE; do
        printf -v "$name" '%s' 1
        run update_run_asb_installer
        [[ "$status" -eq 37 ]]
        unset "$name"
    done
    run update_run_asb_installer --force
    [[ "$status" -eq 37 ]]
    [[ ! -s "$HOME/asb-requests" && "$(wc -l < "$HOME/asb-installs")" -eq 5 ]]
    [[ "$(tail -1 "$HOME/asb-installs")" == 'legacy <asb> <--force>' ]]
}

@test "ASB current release: mode drift and symlink destinations are delegated for repair or refusal" {
    _asb_current_fixture
    local mode=""
    for mode in 0644 0700 0775; do
        chmod "$mode" "$HOME/.local/bin/asb"
        update_run_asb_installer
        [[ -z "$UPDATE_LAST_CURRENT_DETAILS" ]]
    done
    chmod 0755 "$HOME/.local/bin/asb"
    mv "$HOME/.local/bin/asb" "$HOME/asb-symlink-retained"
    ln -s "$HOME/asb-symlink-retained" "$HOME/.local/bin/asb"
    update_run_asb_installer
    [[ -z "$UPDATE_LAST_CURRENT_DETAILS" ]]
    [[ "$(wc -l < "$HOME/asb-installs")" -eq 4 ]]
    [[ -L "$HOME/.local/bin/asb" && ! -e "$HOME/asb-payload-ran" ]]
}

@test "ASB current release: writable and symlink parents do not authorize a no-op" {
    _asb_current_fixture
    chmod 0777 "$HOME/.local/bin"
    update_run_asb_installer
    [[ -z "$UPDATE_LAST_CURRENT_DETAILS" ]]
    chmod 0755 "$HOME/.local/bin"
    mv "$HOME/.local" "$HOME/local-retained"
    ln -s "$HOME/local-retained" "$HOME/.local"
    update_run_asb_installer
    [[ -z "$UPDATE_LAST_CURRENT_DETAILS" && "$(wc -l < "$HOME/asb-installs")" -eq 2 ]]
}

@test "ASB current release: missing runtime prerequisites cannot become a successful skip" {
    _asb_current_fixture
    mkdir -p "$HOME/asb-runtime"
    ln -s /bin/bash "$HOME/asb-runtime/bash"
    update_target_path() { printf '%s\n' "$HOME/.local/bin:$HOME/asb-runtime"; }
    ASB_TEST_INSTALL_RC=37
    run update_run_asb_installer
    [[ "$status" -eq 37 ]]
    [[ ! -e "$HOME/asb-payload-ran" ]]
}

@test "ASB current release: payload format and FIFO destinations retain upstream refusal" {
    _asb_current_fixture
    ASB_TEST_INSTALL_RC=37
    printf '#!/bin/sh\nexit 0\n' > "$HOME/asb-release"
    cp "$HOME/asb-release" "$HOME/.local/bin/asb"
    _asb_current_manifest
    run update_run_asb_installer
    [[ "$status" -eq 37 ]]
    mv "$HOME/.local/bin/asb" "$HOME/asb-fifo-retained"
    mkfifo -m 0755 "$HOME/.local/bin/asb"
    run update_run_asb_installer
    [[ "$status" -eq 37 ]]
    [[ "$(wc -l < "$HOME/asb-installs")" -eq 2 && -p "$HOME/.local/bin/asb" ]]
}

@test "ASB current release: no-op can inspect payload directories that prohibit writes" {
    _asb_current_fixture
    chmod 0555 "$HOME/.local" "$HOME/.local/bin"
    update_run_asb_installer
    chmod 0755 "$HOME/.local" "$HOME/.local/bin"
    [[ -n "$UPDATE_LAST_CURRENT_DETAILS" && ! -s "$HOME/asb-installs" ]]
}

@test "ASB current release: an untrusted target PATH Bash is never executed for a no-op" {
    _asb_current_fixture
    printf '#!/bin/sh\nprintf executed >> "$HOME/asb-untrusted-bash-ran"\nprintf 5\n' > "$HOME/.local/bin/bash"
    chmod 0755 "$HOME/.local/bin/bash"
    update_run_asb_installer
    [[ -z "$UPDATE_LAST_CURRENT_DETAILS" && ! -e "$HOME/asb-untrusted-bash-ran" ]]
    [[ "$(wc -l < "$HOME/asb-installs")" -eq 1 ]]
}

@test "ASB current release: the trusted Bash probe does not source caller startup hooks" {
    _asb_current_fixture
    printf 'printf executed >> "$HOME/asb-bash-startup-ran"\n' > "$HOME/asb-bash-startup"
    export BASH_ENV="$HOME/asb-bash-startup"
    update_run_asb_installer
    unset BASH_ENV
    [[ -n "$UPDATE_LAST_CURRENT_DETAILS" && ! -s "$HOME/asb-installs" ]]
    [[ ! -e "$HOME/asb-bash-startup-ran" ]]
}

@test "ASB current release: run_cmd counts verified no-ops as skipped and clears stale results" {
    _asb_current_fixture
    QUIET=true
    SUCCESS_COUNT=0
    SKIP_COUNT=0
    FAIL_COUNT=0
    run_cmd "ASB" update_run_asb_installer
    [[ "$SUCCESS_COUNT" -eq 0 && "$SKIP_COUNT" -eq 1 && "$FAIL_COUNT" -eq 0 ]]
    run_cmd "Ordinary success" true
    [[ "$SUCCESS_COUNT" -eq 1 && "$SKIP_COUNT" -eq 1 && "$FAIL_COUNT" -eq 0 ]]
}

@test "update commands and smoke probes stop before native execution without a GNU deadline" {
    local marker="$BATS_TEST_TMPDIR/native-started"
    update_system_binary_path() {
        case "$1" in
            timeout) return 1 ;;
            sh) printf '%s\n' /bin/sh ;;
            *) return 1 ;;
        esac
    }
    update_run_in_target_context() { shift; "$@"; }

    local rc=0
    _run_bounded /usr/bin/touch "$marker" || rc=$?
    [[ "$rc" -eq 127 && ! -e "$marker" ]]
    rc=0
    update_run_bounded_in_target_context /usr/bin/touch "$marker" || rc=$?
    [[ "$rc" -eq 127 && ! -e "$marker" ]]
    run update_run_smoke_probe /usr/bin/touch "$marker"
    [[ "$status" -eq 126 && ! -e "$marker" ]]
    run _run_bounded printf '%s' ok
    [[ "$status" -eq 0 && "$output" == "ok" ]]

    local supabase_script
    rc=0
    supabase_script="$(supabase_release_update_script)"
    output="$(/bin/bash -c "$supabase_script" 2>&1)" || rc=$?
    [[ "$rc" -eq 127 && "$output" == *"GNU timeout required"* ]]
}

@test "update deadlines preserve successful external commands and native smoke status" {
    update_run_in_target_context() { shift; "$@"; }
    run _run_bounded /bin/sh -c 'exit 13'
    [[ "$status" -eq 13 ]]
    run update_run_bounded_in_target_context /bin/sh -c 'exit 14'
    [[ "$status" -eq 14 ]]
    run update_run_smoke_probe /bin/sh -c 'printf ready; exit 15'
    [[ "$status" -eq 15 && "$output" == "ready" ]]
}
