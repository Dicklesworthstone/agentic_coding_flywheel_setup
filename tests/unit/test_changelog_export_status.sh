#!/usr/bin/env bash
# shellcheck disable=SC1091
# ============================================================
# Targeted regression tests for changelog, export-config, and
# status output handling.
# Usage: bash tests/unit/test_changelog_export_status.sh
# Dashboard only: bash tests/unit/test_changelog_export_status.sh --dashboard-only
# ============================================================
set -euo pipefail
# install.sh creates the runtime with this umask; the wrappers and the doctor
# refuse a group-writable one, which Ubuntu's usual 0002 would produce here.
umask 022

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CHANGELOG_SH="$REPO_ROOT/scripts/lib/changelog.sh"
EXPORT_CONFIG_SH="$REPO_ROOT/scripts/lib/export-config.sh"
STATUS_SH="$REPO_ROOT/scripts/lib/status.sh"
INFO_SH="$REPO_ROOT/scripts/lib/info.sh"
SUPPORT_SH="$REPO_ROOT/scripts/lib/support.sh"
CHEATSHEET_SH="$REPO_ROOT/scripts/lib/cheatsheet.sh"
DASHBOARD_SH="$REPO_ROOT/scripts/lib/dashboard.sh"
DOCTOR_SH="$REPO_ROOT/scripts/lib/doctor.sh"
CONTINUE_SH="$REPO_ROOT/scripts/lib/continue.sh"
STATE_SH="$REPO_ROOT/scripts/lib/state.sh"
SMOKE_TEST_SH="$REPO_ROOT/scripts/lib/smoke_test.sh"
ONBOARD_SH="$REPO_ROOT/packages/onboard/onboard.sh"
SERVICES_SETUP_SH="$REPO_ROOT/scripts/services-setup.sh"
PREFLIGHT_SH="$REPO_ROOT/scripts/preflight.sh"
NOTIFY_SH="$REPO_ROOT/scripts/lib/notify.sh"
WEBHOOK_SH="$REPO_ROOT/scripts/lib/webhook.sh"
NOTIFICATIONS_SH="$REPO_ROOT/scripts/lib/notifications.sh"
AUTOFIX_SH="$REPO_ROOT/scripts/lib/autofix.sh"
AUTOFIX_EXISTING_SH="$REPO_ROOT/scripts/lib/autofix_existing.sh"
UBUNTU_UPGRADE_SH="$REPO_ROOT/scripts/lib/ubuntu_upgrade.sh"
STACK_SH="$REPO_ROOT/scripts/lib/stack.sh"
GITHUB_API_SH="$REPO_ROOT/scripts/lib/github_api.sh"
NIGHTLY_UPDATE_SH="$REPO_ROOT/scripts/lib/nightly_update.sh"
TEST_INSTALL_ARTIFACTS_SH="$REPO_ROOT/tests/vm/test_install_artifacts.sh"

source "$REPO_ROOT/tests/vm/lib/test_harness.sh"

TEST_HOME=""
TEST_ACFS=""
TEST_REPO=""
TEST_INSTALL_HELPERS=""
TEST_MANIFEST_INDEX=""
TEST_ROOT_HOME=""
TEST_INSTALLED_ACFS=""
TEST_TARGET_HOME=""
TEST_FAKE_BIN=""
TEST_INSTALLED_HELPERS=""
TEST_INSTALLED_MANIFEST_INDEX=""
TEST_SYSTEM_STATE_FILE=""
TEST_DEV_REPO=""
RELATIVE_HOME=""
STALE_HOME=""
TEST_POISONED_ACFS_HOME=""

setup_mock_env() {
    TEST_HOME="$(mktemp -d)"
    TEST_ACFS="$TEST_HOME/.acfs"
    TEST_REPO="$TEST_HOME/mock-repo"
    mkdir -p "$TEST_ACFS" "$TEST_REPO"

    cat > "$TEST_ACFS/state.json" <<'JSON'
{
  "mode": "vibe \"quoted\"",
  "target_user": "tester",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
JSON

    printf '1.2.3 "beta"\n' > "$TEST_ACFS/VERSION"

    cat > "$TEST_REPO/CHANGELOG.md" <<'EOF'
# Changelog

## [1.2.3] - 2026-03-10

### Fixed
- Fixed "quoted" Windows path C:\temp
  Continued detail with	tab data

## [1.2.2] - 2026-03-01

### Added
- Legacy entry that should be filtered by the current state timestamp
EOF

    TEST_INSTALL_HELPERS="$TEST_HOME/mock_install_helpers.sh"
    TEST_MANIFEST_INDEX="$TEST_HOME/mock_manifest_index.sh"

    cat > "$TEST_INSTALL_HELPERS" <<EOF
#!/usr/bin/env bash
acfs_module_is_installed() {
    [[ "\${TARGET_USER:-}" == "tester" ]] || return 1
    [[ "\${TARGET_HOME:-}" == "$TEST_HOME" ]] || return 1

    case "\$1" in
        alpha|'module "beta" \\\\ path') return 0 ;;
        *) return 1 ;;
    esac
}
EOF
    chmod +x "$TEST_INSTALL_HELPERS"

    cat > "$TEST_MANIFEST_INDEX" <<'EOF'
#!/usr/bin/env bash
ACFS_MODULES_IN_ORDER=(
  "alpha"
  "module \"beta\" \\\\ path"
  "gamma"
)
ACFS_MANIFEST_INDEX_LOADED=true
EOF
    chmod +x "$TEST_MANIFEST_INDEX"
}

write_fake_command() {
    local path="$1"
    local output="$2"
    cat > "$path" <<EOF
#!/usr/bin/env bash
echo '$output'
EOF
    chmod +x "$path"
}

setup_installed_layout_env() {
    setup_mock_env

    TEST_ROOT_HOME="$TEST_HOME/root-home"
    TEST_INSTALLED_ACFS="$TEST_HOME/installed/.acfs"
    TEST_TARGET_HOME="$TEST_HOME/users/tester"
    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    TEST_INSTALLED_HELPERS="$TEST_HOME/installed_helpers.sh"
    TEST_INSTALLED_MANIFEST_INDEX="$TEST_HOME/installed_manifest_index.sh"

    mkdir -p \
        "$TEST_ROOT_HOME" \
        "$TEST_INSTALLED_ACFS/bin" \
        "$TEST_INSTALLED_ACFS/scripts/lib" \
        "$TEST_INSTALLED_ACFS/scripts/generated" \
        "$TEST_INSTALLED_ACFS/onboard/lessons" \
        "$TEST_TARGET_HOME/.oh-my-zsh" \
        "$TEST_TARGET_HOME/.local/bin" \
        "$TEST_TARGET_HOME/.bun/bin" \
        "$TEST_TARGET_HOME/.cargo/bin" \
        "$TEST_TARGET_HOME/go/bin" \
        "$TEST_TARGET_HOME/.atuin/bin" \
        "$TEST_FAKE_BIN"

    # install.sh publishes the doctor as an executable bin/acfs.
    cp "$DOCTOR_SH" "$TEST_INSTALLED_ACFS/bin/acfs"
    chmod 755 "$TEST_INSTALLED_ACFS/bin/acfs"
    cp "$STATUS_SH" "$TEST_INSTALLED_ACFS/scripts/lib/status.sh"
    cp "$CHANGELOG_SH" "$TEST_INSTALLED_ACFS/scripts/lib/changelog.sh"
    cp "$EXPORT_CONFIG_SH" "$TEST_INSTALLED_ACFS/scripts/lib/export-config.sh"
    cp "$INFO_SH" "$TEST_INSTALLED_ACFS/scripts/lib/info.sh"
    cp "$SUPPORT_SH" "$TEST_INSTALLED_ACFS/scripts/lib/support.sh"
    cp "$CONTINUE_SH" "$TEST_INSTALLED_ACFS/scripts/lib/continue.sh"
    cp "$REPO_ROOT/scripts/lib/state.sh" "$TEST_INSTALLED_ACFS/scripts/lib/state.sh"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF
    printf '2.0.0\n' > "$TEST_INSTALLED_ACFS/VERSION"

    cat > "$TEST_INSTALLED_ACFS/CHANGELOG.md" <<'EOF'
# Changelog

## [2.0.0] - 2026-03-10

### Fixed
- Installed-layout root discovery now works correctly

## [1.9.0] - 2026-02-01

### Added
- Older entry that should be filtered out by last_updated
EOF
    printf '# Installed Lesson\n' > "$TEST_INSTALLED_ACFS/onboard/lessons/01_intro.md"

    cat > "$TEST_INSTALLED_HELPERS" <<EOF
#!/usr/bin/env bash
acfs_module_is_installed() {
    [[ "\${TARGET_USER:-}" == "tester" ]] || return 1
    [[ "\${TARGET_HOME:-}" == "$TEST_TARGET_HOME" ]] || return 1

    case "\$1" in
        alpha|'module "beta" \\\\ path') return 0 ;;
        *) return 1 ;;
    esac
}
EOF
    chmod +x "$TEST_INSTALLED_HELPERS"

    cat > "$TEST_INSTALLED_MANIFEST_INDEX" <<'EOF'
#!/usr/bin/env bash
ACFS_MODULES_IN_ORDER=(
  "alpha"
  "module \"beta\" \\\\ path"
  "gamma"
)
ACFS_MANIFEST_INDEX_LOADED=true
EOF
    chmod +x "$TEST_INSTALLED_MANIFEST_INDEX"

    cat > "$TEST_FAKE_BIN/getent" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == "passwd" ]] && [[ "\$2" == "tester" ]]; then
    echo "tester:x:1000:1000::${TEST_TARGET_HOME}:/bin/bash"
    exit 0
fi
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    cat > "$TEST_FAKE_BIN/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/pgrep"

    cat > "$TEST_FAKE_BIN/systemctl" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/systemctl"

    write_fake_command "$TEST_TARGET_HOME/.local/bin/zsh" "zsh 5.9"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/git" "git version 2.43.0"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/tmux" "tmux 3.4"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/rg" "ripgrep 14.1.0"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/claude" "claude 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/codex" "codex 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/agy" "agy 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/gemini" "gemini 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/uv" "uv 0.8.0"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/rustc" "rustc 1.85.0"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/ntm" "ntm 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.bun/bin/bun" "1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.cargo/bin/cargo" "cargo 1.85.0"
    write_fake_command "$TEST_TARGET_HOME/go/bin/go" "go version go1.24.0 linux/amd64"
}

# The installed fixture is a runtime outside its target home's ~/.acfs. Since
# 923ee2e3 the doctor runs one only when its checkpoint names a real account and
# either that account's own home or a home the caller names in HOME or TARGET_HOME.
# Callers with another HOME therefore pass TARGET_HOME.
bind_installed_state_to_current_user() {
    local current_user=""
    current_user="$(id -un)"
    jq --arg user "$current_user" '.target_user = $user' \
        "$TEST_INSTALLED_ACFS/state.json" > "$TEST_INSTALLED_ACFS/state.json.tmp" \
        && mv "$TEST_INSTALLED_ACFS/state.json.tmp" "$TEST_INSTALLED_ACFS/state.json"
}

setup_cross_home_bin_dir_env() {
    setup_installed_layout_env

    STALE_HOME="$TEST_HOME/users/staleuser"
    mkdir -p "$STALE_HOME/.local/bin"

    cat > "$TEST_FAKE_BIN/getent" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\$#" -eq 1 ]]; then
    echo "tester:x:1000:1000::${TEST_TARGET_HOME}:/bin/bash"
    echo "staleuser:x:1001:1001::${STALE_HOME}:/bin/bash"
    exit 0
fi
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "tester" ]]; then
    echo "tester:x:1000:1000::${TEST_TARGET_HOME}:/bin/bash"
    exit 0
fi
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "staleuser" ]]; then
    echo "staleuser:x:1001:1001::${STALE_HOME}:/bin/bash"
    exit 0
fi
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"
}

setup_poisoned_acfs_home() {
    TEST_POISONED_ACFS_HOME="$TEST_HOME/poisoned/.acfs"
    mkdir -p "$TEST_POISONED_ACFS_HOME/onboard/lessons" "$TEST_POISONED_ACFS_HOME/zsh" "$TEST_POISONED_ACFS_HOME/logs"

    cat > "$TEST_POISONED_ACFS_HOME/state.json" <<'JSON'
{
  "mode": "poison",
  "target_user": "tester",
  "target_home": "/poison/home",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z",
  "current_phase": { "id": "poison" },
  "current_step": "Poisoned state"
}
JSON
    printf '9.9.9\n' > "$TEST_POISONED_ACFS_HOME/VERSION"

    cat > "$TEST_POISONED_ACFS_HOME/CHANGELOG.md" <<'EOF'
# Changelog

## [9.9.9] - 2030-01-01

### Added
- Poisoned entry
EOF
    printf '# Poison Lesson\n' > "$TEST_POISONED_ACFS_HOME/onboard/lessons/01_poison.md"
    cat > "$TEST_POISONED_ACFS_HOME/zsh/acfs.zshrc" <<'EOF'
alias poisoned='trap'
EOF
    printf 'poison install log\n' > "$TEST_POISONED_ACFS_HOME/logs/install-poison.log"
}

setup_system_state_only_env() {
    setup_installed_layout_env

    TEST_SYSTEM_STATE_FILE="$TEST_HOME/system-state/state.json"
    mkdir -p "$(dirname "$TEST_SYSTEM_STATE_FILE")"
    mv "$TEST_INSTALLED_ACFS/state.json" "$TEST_INSTALLED_ACFS/state.user.bak"

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools",
  "skipped_tools": ["ntm", "bv"]
}
EOF
}

setup_system_state_target_home_env() {
    setup_mock_env

    TEST_ROOT_HOME="$TEST_HOME/root-home"
    TEST_TARGET_HOME="$TEST_HOME/custom-home"
    TEST_INSTALLED_ACFS="$TEST_TARGET_HOME/.acfs"
    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    TEST_SYSTEM_STATE_FILE="$TEST_HOME/system-state/state.json"
    TEST_INSTALLED_HELPERS="$TEST_HOME/installed_helpers.sh"
    TEST_INSTALLED_MANIFEST_INDEX="$TEST_HOME/installed_manifest_index.sh"

    mkdir -p \
        "$TEST_ROOT_HOME" \
        "$TEST_INSTALLED_ACFS/scripts/lib" \
        "$TEST_INSTALLED_ACFS/onboard/lessons" \
        "$TEST_TARGET_HOME/.oh-my-zsh" \
        "$TEST_TARGET_HOME/.local/bin" \
        "$TEST_TARGET_HOME/.bun/bin" \
        "$TEST_TARGET_HOME/.cargo/bin" \
        "$TEST_TARGET_HOME/go/bin" \
        "$TEST_TARGET_HOME/.atuin/bin" \
        "$TEST_FAKE_BIN" \
        "$(dirname "$TEST_SYSTEM_STATE_FILE")"

    cp "$REPO_ROOT/scripts/lib/state.sh" "$TEST_INSTALLED_ACFS/scripts/lib/state.sh"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<'JSON'
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "/placeholder/overridden/by/system/state",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
JSON
    printf '2.0.0\n' > "$TEST_INSTALLED_ACFS/VERSION"

    cat > "$TEST_INSTALLED_ACFS/CHANGELOG.md" <<'EOF'
# Changelog

## [2.0.0] - 2026-03-10

### Fixed
- System-state target_home fallback now finds the real install
EOF

    printf '# Installed Lesson\n' > "$TEST_INSTALLED_ACFS/onboard/lessons/01_intro.md"

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF

    cat > "$TEST_INSTALLED_HELPERS" <<EOF
#!/usr/bin/env bash
acfs_module_is_installed() {
    [[ "\${TARGET_USER:-}" == "tester" ]] || return 1
    [[ "\${TARGET_HOME:-}" == "$TEST_TARGET_HOME" ]] || return 1

    case "\$1" in
        alpha|'module "beta" \\\\ path') return 0 ;;
        *) return 1 ;;
    esac
}
EOF
    chmod +x "$TEST_INSTALLED_HELPERS"

    cat > "$TEST_INSTALLED_MANIFEST_INDEX" <<'EOF'
#!/usr/bin/env bash
ACFS_MODULES_IN_ORDER=(
  "alpha"
  "module \"beta\" \\\\ path"
  "gamma"
)
ACFS_MANIFEST_INDEX_LOADED=true
EOF
    chmod +x "$TEST_INSTALLED_MANIFEST_INDEX"

    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    cat > "$TEST_FAKE_BIN/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/pgrep"

    cat > "$TEST_FAKE_BIN/systemctl" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/systemctl"

    write_fake_command "$TEST_TARGET_HOME/.local/bin/zsh" "zsh 5.9"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/git" "git version 2.43.0"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/tmux" "tmux 3.4"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/rg" "ripgrep 14.1.0"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/claude" "claude 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/codex" "codex 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/agy" "agy 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/gemini" "gemini 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/uv" "uv 0.8.0"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/rustc" "rustc 1.85.0"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/ntm" "ntm 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.bun/bin/bun" "1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.cargo/bin/cargo" "cargo 1.85.0"
    write_fake_command "$TEST_TARGET_HOME/go/bin/go" "go version go1.24.0 linux/amd64"
}

setup_system_state_target_home_only_env() {
    setup_system_state_target_home_env

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_home": "$TEST_TARGET_HOME",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF
}

poison_installed_target_user() {
    local stale_user="${1:-stale-user}"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "$stale_user",
  "target_home": "/placeholder/overridden/by/system/state",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF
}

setup_relative_home_trap() {
    RELATIVE_HOME="relative-home"
    STALE_HOME="$TEST_HOME/$RELATIVE_HOME"
    mkdir -p "$STALE_HOME/.acfs"
}

cleanup_mock_env() {
    if [[ -n "$TEST_HOME" ]] && [[ -d "$TEST_HOME" ]]; then
        rm -rf "$TEST_HOME"
    fi
}

test_changelog_json_is_valid() {
    setup_mock_env

    local output
    output=$(ACFS_HOME="$TEST_ACFS" ACFS_REPO="$TEST_REPO" bash "$CHANGELOG_SH" --all --json)

    if printf '%s\n' "$output" | jq -e '.changes | length == 2' >/dev/null 2>&1; then
        harness_pass "changelog JSON stays valid with quotes, backslashes, and tabs"
    else
        harness_fail "changelog JSON stays valid with quotes, backslashes, and tabs"
    fi

    cleanup_mock_env
}

# The real CHANGELOG.md links each version and uses "--" before the date; the
# parser missed those dates and stamped every entry with today's.
test_changelog_reads_dates_from_linked_headers() {
    setup_mock_env

    cat > "$TEST_REPO/CHANGELOG.md" <<'EOF'
# Changelog

## [9.9.0](https://example.com/compare/v9.8.0...v9.9.0) -- 2020-02-03

### Added
- A linked release

## [9.8.0] - 2019-01-02

### Fixed
- A plain release
EOF

    local output
    output=$(ACFS_HOME="$TEST_ACFS" ACFS_REPO="$TEST_REPO" bash "$CHANGELOG_SH" --all --json)

    if printf '%s\n' "$output" | jq -e '[.changes[] | [.version, .date]] == [["9.9.0","2020-02-03"],["9.8.0","2019-01-02"]]' >/dev/null 2>&1; then
        harness_pass "changelog reads dates from linked version headers"
    else
        harness_fail "changelog reads dates from linked version headers" "$output"
    fi

    cleanup_mock_env
}

test_changelog_rejects_invalid_duration() {
    setup_mock_env

    local output=""
    local exit_code=0
    output=$(ACFS_HOME="$TEST_ACFS" ACFS_REPO="$TEST_REPO" bash "$CHANGELOG_SH" --since nonsense 2>&1) || exit_code=$?

    if [[ "$exit_code" -ne 0 ]] && [[ "$output" == *"invalid duration"* ]]; then
        harness_pass "changelog rejects malformed --since values"
    else
        harness_fail "changelog rejects malformed --since values" "exit=$exit_code output=$output"
    fi

    cleanup_mock_env
}

# Regression for #376: the documented duration forms (30d, 2w, 1m, bare days)
# crashed with "10#30d: value too great for base"; ISO dates are also accepted.
test_changelog_accepts_documented_since_forms() {
    setup_mock_env

    local value=""
    local output=""
    local exit_code=0
    local all_ok=true
    local failure_detail=""

    for value in 30d 7D 2w 1m 30 0d; do
        exit_code=0
        output=$(ACFS_HOME="$TEST_ACFS" ACFS_REPO="$TEST_REPO" bash "$CHANGELOG_SH" --since "$value" 2>&1) || exit_code=$?
        if [[ "$exit_code" -ne 0 ]] || [[ "$output" == *"value too great for base"* ]] || [[ "$output" != *"Changes since:"* ]]; then
            all_ok=false
            failure_detail="value=$value exit=$exit_code output=$output"
            break
        fi
    done

    if [[ "$all_ok" == "true" ]]; then
        exit_code=0
        output=$(ACFS_HOME="$TEST_ACFS" ACFS_REPO="$TEST_REPO" bash "$CHANGELOG_SH" --since 2026-03-05 2>&1) || exit_code=$?
        if [[ "$exit_code" -ne 0 ]] || [[ "$output" != *"Changes since: 2026-03-05"* ]]; then
            all_ok=false
            failure_detail="value=2026-03-05 exit=$exit_code output=$output"
        fi
    fi

    if [[ "$all_ok" == "true" ]]; then
        for value in 2026-13-01 1x d7; do
            exit_code=0
            output=$(ACFS_HOME="$TEST_ACFS" ACFS_REPO="$TEST_REPO" bash "$CHANGELOG_SH" --since "$value" 2>&1) || exit_code=$?
            if [[ "$exit_code" -eq 0 ]] || [[ "$output" != *"invalid duration"* ]] || [[ "$output" == *"value too great for base"* ]]; then
                all_ok=false
                failure_detail="value=$value exit=$exit_code output=$output"
                break
            fi
        done
    fi

    if [[ "$all_ok" == "true" ]]; then
        harness_pass "changelog accepts documented --since forms (Nd/Nw/Nm/days/ISO date)"
    else
        harness_fail "changelog accepts documented --since forms (Nd/Nw/Nm/days/ISO date)" "$failure_detail"
    fi

    cleanup_mock_env
}

test_services_setup_prefers_target_home_libs_under_root_home() {
    setup_mock_env

    local root_home="$TEST_HOME/root-home"
    local target_home="$TEST_HOME/target-home"
    local output=""

    mkdir -p \
        "$root_home/.acfs/scripts/lib" \
        "$target_home/.acfs/scripts/lib" \
        "$target_home/.acfs/scripts/generated"

    cp "$SERVICES_SETUP_SH" "$target_home/.acfs/scripts/services-setup.sh"
    cp "$REPO_ROOT/scripts/lib/state.sh" "$target_home/.acfs/scripts/lib/"
    cp "$REPO_ROOT/scripts/generated/manifest_index.sh" "$target_home/.acfs/scripts/generated/"

    cat > "$root_home/.acfs/scripts/lib/logging.sh" <<'EOF'
#!/usr/bin/env bash
log_error() { echo "ROOT_LOG_ERROR:$*"; }
log_info() { :; }
log_warn() { :; }
log_success() { :; }
EOF

    cat > "$root_home/.acfs/scripts/lib/gum_ui.sh" <<'EOF'
#!/usr/bin/env bash
HAS_GUM=false
ACFS_ACCENT=x
ACFS_PINK=x
ACFS_MUTED=x
ACFS_TEAL=x
ACFS_PRIMARY=x
ACFS_SUCCESS=x
ACFS_ERROR=x
print_compact_banner() { :; }
gum_detail() { :; }
gum_error() { echo "ROOT_GUM_ERROR:$*"; }
gum_warn() { :; }
gum_confirm() { return 1; }
gum_completion() { :; }
EOF

    cat > "$target_home/.acfs/scripts/lib/logging.sh" <<'EOF'
#!/usr/bin/env bash
log_error() { echo "TARGET_LOG_ERROR:$*"; }
log_info() { :; }
log_warn() { :; }
log_success() { :; }
EOF

    cat > "$target_home/.acfs/scripts/lib/gum_ui.sh" <<'EOF'
#!/usr/bin/env bash
HAS_GUM=false
ACFS_ACCENT=x
ACFS_PINK=x
ACFS_MUTED=x
ACFS_TEAL=x
ACFS_PRIMARY=x
ACFS_SUCCESS=x
ACFS_ERROR=x
print_compact_banner() { :; }
gum_detail() { :; }
gum_error() { echo "TARGET_GUM_ERROR:$*"; }
gum_warn() { :; }
gum_confirm() { return 1; }
gum_completion() { :; }
EOF

    output=$(HOME="$root_home" TARGET_HOME="$target_home" TARGET_USER="$(whoami)" \
        bash "$target_home/.acfs/scripts/services-setup.sh" --install-claude-guard --yes 2>&1 || true)

    if [[ "$output" == *"TARGET_GUM_ERROR:DCG not installed. Run the main installer first."* ]] \
        && [[ "$output" != *"ROOT_GUM_ERROR:"* ]]; then
        harness_pass "services-setup prefers target-home libs under root home"
    else
        harness_fail "services-setup prefers target-home libs under root home" "$output"
    fi

    cleanup_mock_env
}

test_services_setup_runs_target_user_commands_with_target_home() {
    setup_mock_env

    local root_home="$TEST_HOME/root-home"
    local target_home="$TEST_HOME/target-home"
    local output=""

    mkdir -p \
        "$root_home/.acfs/scripts/lib" \
        "$target_home/.acfs/scripts/lib" \
        "$target_home/.acfs/scripts/generated" \
        "$target_home/.local/bin" \
        "$target_home/.claude"

    cp "$SERVICES_SETUP_SH" "$target_home/.acfs/scripts/services-setup.sh"
    cp "$REPO_ROOT/scripts/lib/state.sh" "$target_home/.acfs/scripts/lib/"
    cp "$REPO_ROOT/scripts/generated/manifest_index.sh" "$target_home/.acfs/scripts/generated/"

    cat > "$target_home/.acfs/scripts/lib/logging.sh" <<'EOF'
#!/usr/bin/env bash
log_error() { echo "TARGET_LOG_ERROR:$*"; }
log_info() { :; }
log_warn() { :; }
log_success() { :; }
EOF

    cat > "$target_home/.acfs/scripts/lib/gum_ui.sh" <<'EOF'
#!/usr/bin/env bash
HAS_GUM=false
ACFS_ACCENT=x
ACFS_PINK=x
ACFS_MUTED=x
ACFS_TEAL=x
ACFS_PRIMARY=x
ACFS_SUCCESS=x
ACFS_ERROR=x
print_compact_banner() { :; }
gum_box() { :; }
gum_detail() { :; }
gum_error() { echo "TARGET_GUM_ERROR:$*"; }
gum_warn() { :; }
gum_success() { :; }
gum_confirm() { return 1; }
gum_completion() { :; }
EOF

    cat > "$target_home/.local/bin/claude" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    cat > "$target_home/.local/bin/dcg" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
    install)
        mkdir -p "$HOME/.claude"
        printf '{"hook":"dcg"}\n' > "$HOME/.claude/settings.json"
        printf '%s\n' "$HOME" >> "${TARGET_HOME}/dcg-home.log"
        exit 0
        ;;
    doctor)
        printf '%s\n' "$HOME" >> "${TARGET_HOME}/dcg-home.log"
        exit 0
        ;;
    *)
        exit 0
        ;;
esac
EOF
    chmod +x "$target_home/.local/bin/claude" "$target_home/.local/bin/dcg"

    output=$(HOME="$root_home" TARGET_HOME="$target_home" TARGET_USER="$(whoami)" \
        PATH="$target_home/.local/bin:/usr/bin:/bin" \
        bash "$target_home/.acfs/scripts/services-setup.sh" --install-claude-guard --yes 2>&1 || true)

    if [[ -f "$target_home/.claude/settings.json" ]] \
        && [[ ! -f "$root_home/.claude/settings.json" ]] \
        && [[ -f "$target_home/dcg-home.log" ]] \
        && grep -Fxq "$target_home" "$target_home/dcg-home.log" \
        && ! grep -Fxq "$root_home" "$target_home/dcg-home.log"; then
        harness_pass "services-setup runs target-user commands with target HOME"
    else
        harness_fail "services-setup runs target-user commands with target HOME" "$output"
    fi

    cleanup_mock_env
}

test_services_setup_rejects_invalid_target_user_before_sudo() {
    setup_mock_env

    local root_home="$TEST_HOME/root-home"
    local target_home="$TEST_HOME/target-home"
    local fake_bin="$TEST_HOME/fake-bin"
    local sudo_log="$TEST_HOME/sudo.log"
    local output=""

    mkdir -p "$root_home" "$target_home" "$fake_bin"

    cat > "$fake_bin/sudo" <<EOF
#!/usr/bin/env bash
printf 'sudo-called\n' >> "$sudo_log"
exit 0
EOF
    chmod +x "$fake_bin/sudo"

    output=$(HOME="$root_home" TARGET_HOME="$target_home" PATH="$fake_bin:/usr/bin:/bin" \
        bash -c 'source "$1"; TARGET_USER="../bad user"; run_as_user env' _ "$SERVICES_SETUP_SH" 2>&1 || true)

    if [[ "$output" == *"Invalid TARGET_USER '../bad user'"* ]] \
        && [[ ! -s "$sudo_log" ]]; then
        harness_pass "services-setup rejects invalid TARGET_USER before sudo"
    else
        harness_fail "services-setup rejects invalid TARGET_USER before sudo" "$output"
    fi

    cleanup_mock_env
}

test_services_setup_globals_are_initialized_under_set_u() {
    setup_mock_env

    local output=""
    output=$(bash -c '
        set -u
        load_services_setup() { source "$1"; }
        load_services_setup "$1"
        printf "services=%s\n" "${#SERVICE_STATUS[@]}"
    ' _ "$SERVICES_SETUP_SH" 2>&1 || true)

    if [[ "$output" == "services=0" ]]; then
        harness_pass "services-setup initializes SERVICE_STATUS safely under set -u"
    else
        harness_fail "services-setup initializes SERVICE_STATUS safely under set -u" "$output"
    fi

    cleanup_mock_env
}

test_services_setup_repairs_stale_explicit_target_home_from_passwd() {
    setup_mock_env

    local stale_home="$TEST_HOME/stale-target-home"
    local trusted_home="$TEST_HOME/trusted-target-home"
    local output=""

    mkdir -p "$stale_home" "$trusted_home"

    output=$(HOME="$stale_home" TARGET_HOME="$stale_home" TRUSTED_TARGET_HOME="$trusted_home" \
        bash -c '
            set -euo pipefail
            source "$1"
            TARGET_USER="tester"
            ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
            resolve_home_dir() { printf "%s" "$TRUSTED_TARGET_HOME"; }
            find_user_bin() { return 1; }
            init_target_context
            printf "%s\n" "$TARGET_HOME"
        ' _ "$SERVICES_SETUP_SH" 2>&1 || true)

    if [[ "$output" == "$trusted_home" ]]; then
        harness_pass "services-setup repairs stale explicit TARGET_HOME from passwd"
    else
        harness_fail "services-setup repairs stale explicit TARGET_HOME from passwd" "$output"
    fi

    cleanup_mock_env
}

test_services_setup_setup_flows_tolerate_unset_status_keys() {
    setup_mock_env

    local target_home="$TEST_HOME/setup-status-target"
    local output=""
    mkdir -p "$target_home/.bun/bin"
    ln -sf /bin/true "$target_home/.bun/bin/vercel"
    ln -sf /bin/true "$target_home/.bun/bin/wrangler"

    output=$(bash -c '
        set -eu
        source "$1"
        TARGET_USER="$(whoami)"
        TARGET_HOME="$2"
        BUN_BIN=/bin/true
        HAS_GUM=false
        # Consent to the simulated Wrangler login so every setup branch runs.
        gum_confirm() { return 0; }
        gum_box() { :; }
        gum_detail() { :; }
        gum_error() { :; }
        gum_warn() { :; }
        gum_success() { :; }
        find_user_bin() { printf "/bin/true\n"; }
        run_as_user() { return 0; }
        check_claude_status() { SERVICE_STATUS[claude]=configured; }
        check_codex_status() { SERVICE_STATUS[codex]=configured; }
        check_antigravity_status() { SERVICE_STATUS[antigravity]=configured; }
        check_gemini_status() { SERVICE_STATUS[gemini]=configured; }
        check_vercel_status() { SERVICE_STATUS[vercel]=configured; }
        check_supabase_status() { SERVICE_STATUS[supabase]=configured; }
        check_wrangler_status() { SERVICE_STATUS[wrangler]=configured; }
        unset VERCEL_TOKEN SUPABASE_ACCESS_TOKEN CLOUDFLARE_API_TOKEN
        setup_claude <<< ""
        setup_codex <<< ""
        setup_antigravity <<< ""
        setup_gemini <<< ""
        setup_vercel <<< ""
        setup_supabase <<< ""
        setup_wrangler <<< ""
        for service in claude codex antigravity gemini vercel supabase wrangler; do
            [[ "${SERVICE_STATUS[$service]:-unknown}" == configured ]] || exit 1
        done
        printf "setup-ok\n"
    ' _ "$SERVICES_SETUP_SH" "$target_home" 2>&1 || true)

    if [[ "$output" == *"setup-ok"* ]]; then
        harness_pass "services-setup setup flows tolerate unset SERVICE_STATUS keys under set -u"
    else
        harness_fail "services-setup setup flows tolerate unset SERVICE_STATUS keys under set -u" "$output"
    fi

    cleanup_mock_env
}


test_services_setup_find_user_bin_checks_system_paths() {
    local output=""

    if output=$(SERVICES_SETUP_SH="$SERVICES_SETUP_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
export TARGET_USER="ubuntu"
export TARGET_HOME="$tmp_dir/target-home"
export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
mkdir -p "$TARGET_HOME"
# shellcheck source=/dev/null
source "$SERVICES_SETUP_SH"

if out="$(find_user_bin bash 2>/dev/null)"; then
    printf 'path=%s\n' "$out"
else
    printf 'rc=%s\n' "$?"
fi
EOF
    ); then
        if [[ "$output" == "/usr/bin/bash" || "$output" == "/bin/bash" || "$output" == path=/usr/bin/bash || "$output" == path=/bin/bash ]]; then
            harness_pass "services-setup find_user_bin checks system paths"
        else
            harness_fail "services-setup find_user_bin checks system paths" "$output"
        fi
    else
        harness_fail "services-setup find_user_bin checks system paths"
    fi
}


test_services_setup_repairs_invalid_bun_bin_from_target_user_paths() {
    local output=""

    if output=$(SERVICES_SETUP_SH="$SERVICES_SETUP_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
target_home="$tmp_dir/target-home"
mkdir -p "$target_home/.local/bin"
cat > "$target_home/.local/bin/bun" <<'SCRIPT'
#!/usr/bin/env bash
exit 0
SCRIPT
chmod +x "$target_home/.local/bin/bun"
# init_target_context honors an explicit TARGET_HOME only for the calling
# user, so name the caller instead of assuming the tests run as `ubuntu`.
export TARGET_USER="$(id -un)"
export TARGET_HOME="$target_home"
export ACFS_BIN_DIR="$target_home/.local/bin"
export BUN_BIN="$target_home/.bun/bin/bun"
# shellcheck source=/dev/null
source "$SERVICES_SETUP_SH"

if ! init_target_context; then
    printf 'init-failed\n'
    exit 1
fi

if [[ "$BUN_BIN" == "$target_home/.local/bin/bun" ]]; then
    printf 'resolved\n'
else
    printf 'bun=%s\n' "$BUN_BIN"
fi
EOF
    ); then
        if [[ "$output" == "resolved" ]]; then
            harness_pass "services-setup repairs invalid BUN_BIN from target-user paths"
        else
            harness_fail "services-setup repairs invalid BUN_BIN from target-user paths" "$output"
        fi
    else
        harness_fail "services-setup repairs invalid BUN_BIN from target-user paths"
    fi
}

test_services_setup_cloud_clis_use_find_user_bin() {
    local output=""

    if output=$(SERVICES_SETUP_SH="$SERVICES_SETUP_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
target_home="$tmp_dir/target-home"
mkdir -p "$target_home/.local/bin"
for tool in vercel wrangler; do
    cat > "$target_home/.local/bin/$tool" <<'SCRIPT'
#!/usr/bin/env bash
exit 0
SCRIPT
    chmod +x "$target_home/.local/bin/$tool"
done
export TARGET_USER="ubuntu"
export TARGET_HOME="$target_home"
export ACFS_BIN_DIR="$target_home/.local/bin"
export BUN_BIN="/bin/true"
# shellcheck source=/dev/null
source "$SERVICES_SETUP_SH"

HAS_GUM=false
gum_confirm() { return 0; }
gum_box() { :; }
gum_detail() { :; }
gum_error() { printf 'error:%s\n' "$*"; }
gum_warn() { :; }
gum_success() { :; }
read() { return 0; }
run_as_user() { return 1; }

check_vercel_status
check_wrangler_status
printf 'statuses=%s,%s\n' "${SERVICE_STATUS[vercel]:-missing}" "${SERVICE_STATUS[wrangler]:-missing}"

run_as_user() {
    printf '%s\n' "$1" >> "$target_home/run.log"
    return 0
}

# The stubbed login stores no credentials, so each setup now (correctly)
# reports failure afterwards; the sourced script's errexit must not stop the
# run before both CLIs were invoked from the target home.
setup_vercel </dev/null || true
setup_wrangler </dev/null || true

if [[ -f "$target_home/run.log" ]]; then
    cat "$target_home/run.log"
fi
EOF
    ); then
        if [[ "$output" == *"statuses=installed,installed"* ]]             && [[ "$output" == *"/target-home/.local/bin/vercel"* ]]             && [[ "$output" == *"/target-home/.local/bin/wrangler"* ]]             && [[ "$output" != *"error:Vercel CLI not installed"* ]]             && [[ "$output" != *"error:Wrangler (Cloudflare) CLI not installed"* ]]; then
            harness_pass "services-setup cloud CLIs resolve via find_user_bin"
        else
            harness_fail "services-setup cloud CLIs resolve via find_user_bin" "$output"
        fi
    else
        harness_fail "services-setup cloud CLIs resolve via find_user_bin"
    fi
}

test_services_setup_help_wins_over_action_flags() {
    # `--help` used to be recorded as just another action, so a later flag
    # replaced it: `--help --install-claude-guard` installed the DCG hook.
    setup_mock_env

    local output="" failures=""
    output=$(HOME="$TEST_HOME" bash -c '
        set -euo pipefail
        source "$1"
        init_target_context() { echo "ACTED:init_target_context"; }
        configure_dcg() { echo "ACTED:configure_dcg"; }
        services_setup_credential_status_json() { echo "ACTED:credential_status"; }
        check_all_status() { echo "ACTED:check_all_status"; }
        setup_all_unconfigured() { echo "ACTED:setup_all"; }
        for args in "--help --install-claude-guard" "--install-claude-guard -h" \
            "--help --credential-status" "--yes --help" "--require --help --credential-status" \
            "--help --bogus"; do
            SERVICES_SETUP_ACTION=""
            SERVICES_SETUP_NONINTERACTIVE="false"
            # shellcheck disable=SC2086 # split the case into words on purpose
            maybe_run_cli_action $args
            run_cli_action
            echo "[$args] done"
        done
    ' _ "$SERVICES_SETUP_SH" 2>&1 || true)

    [[ "$output" != *"ACTED:"* ]] || failures+=" acted"
    [[ "$(grep -c '^ACFS services-setup$' <<< "$output")" == "6" ]] || failures+=" help-count"
    [[ "$output" == *"[--help --bogus] done"* ]] || failures+=" incomplete"

    if [[ -z "$failures" ]]; then
        harness_pass "services-setup --help wins over action flags in any order (#484)"
    else
        harness_fail "services-setup --help wins over action flags in any order (#484)" \
            "failures:$failures output=$output"
    fi

    cleanup_mock_env
}

test_stack_is_installed_handles_unknown_tool_under_set_u() {
    local output=""

    if output=$(STACK_SH="$STACK_SH" bash <<'EOF'
set -u
export TARGET_USER="ubuntu"
export TARGET_HOME="/tmp/acfs-stack-test-home"
# shellcheck source=/dev/null
source "$STACK_SH"

if _stack_is_installed "does_not_exist"; then
    printf 'rc=0\n'
else
    printf 'rc=%s\n' "$?"
fi
EOF
    ); then
        if [[ "$output" == "rc=1" ]]; then
            harness_pass "stack helper returns false for unknown tool under set -u"
        else
            harness_fail "stack helper returns false for unknown tool under set -u" "$output"
        fi
    else
        harness_fail "stack helper returns false for unknown tool under set -u"
    fi
}

test_stack_is_installed_ignores_current_shell_only_path_entries() {
    local output=""

    if output=$(STACK_SH="$STACK_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
target_home="$tmp_dir/target-home"
global_bin="$tmp_dir/global-bin"
mkdir -p "$target_home/.local/bin" "$global_bin"
cat > "$global_bin/current-shell-only-tool" <<'SCRIPT'
#!/usr/bin/env bash
echo current-shell-only-tool
SCRIPT
chmod +x "$global_bin/current-shell-only-tool"
export PATH="$global_bin:${PATH:-/usr/bin:/bin}"
export TARGET_USER="ubuntu"
export TARGET_HOME="$target_home"
export ACFS_BIN_DIR="$target_home/.local/bin"
# shellcheck source=/dev/null
source "$STACK_SH"
STACK_COMMANDS[ntm]="current-shell-only-tool"

if _stack_is_installed "ntm"; then
    printf 'rc=0\n'
else
    printf 'rc=%s\n' "$?"
fi
EOF
    ); then
        if [[ "$output" == "rc=1" ]]; then
            harness_pass "stack helper ignores current-shell-only PATH entries"
        else
            harness_fail "stack helper ignores current-shell-only PATH entries" "$output"
        fi
    else
        harness_fail "stack helper ignores current-shell-only PATH entries"
    fi
}

test_stack_target_has_command_finds_target_user_local_claude() {
    local output=""

    if output=$(STACK_SH="$STACK_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
target_home="$tmp_dir/target-home"
mkdir -p "$target_home/.local/bin"
cat > "$target_home/.local/bin/claude" <<'SCRIPT'
#!/usr/bin/env bash
echo claude
SCRIPT
chmod +x "$target_home/.local/bin/claude"
export PATH="/usr/bin:/bin"
export TARGET_USER="ubuntu"
export TARGET_HOME="$target_home"
export ACFS_BIN_DIR="$target_home/.local/bin"
export ACFS_STACK_TRUST_TARGET_HOME=true
# shellcheck source=/dev/null
source "$STACK_SH"

resolved="$(_stack_target_command_path "claude" 2>/dev/null || true)"
if [[ "$resolved" == "$target_home/.local/bin/claude" ]] && _stack_target_has_command "claude"; then
    printf 'rc=0 path=%s\n' "$resolved"
else
    printf 'rc=%s path=%s\n' "$?" "$resolved"
fi
EOF
    ); then
        if [[ "$output" == "rc=0 path="*"/target-home/.local/bin/claude" ]]; then
            harness_pass "stack helper finds target-user local claude binary"
        else
            harness_fail "stack helper finds target-user local claude binary" "$output"
        fi
    else
        harness_fail "stack helper finds target-user local claude binary"
    fi
}

test_stack_target_home_ignores_invalid_explicit_target_home_before_passwd_fallback() {
    local output=""

    if output=$(STACK_SH="$STACK_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
stale_home="$tmp_dir/missing-target-home"
missing_current_home="$tmp_dir/missing-current-home"
target_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
resolved_home="$(getent passwd "$target_user" 2>/dev/null | awk -F: 'NR == 1 { print $6 }')"
if [[ -z "$resolved_home" && -r /etc/passwd ]]; then
    resolved_home="$(awk -F: -v user="$target_user" '$1 == user { print $6; exit }' /etc/passwd)"
fi
export PATH="/usr/bin:/bin"
export HOME="$missing_current_home"
export TARGET_USER="$target_user"
export TARGET_HOME="$stale_home"
# shellcheck source=/dev/null
source "$STACK_SH"

if [[ -z "$target_user" || -z "$resolved_home" || ! -d "$resolved_home" ]]; then
    printf 'rc=skip missing-current-passwd-context\n'
elif resolved="$(_stack_target_home 2>/dev/null)"; then
    if [[ "$resolved" == "$resolved_home" ]]; then
        printf 'rc=0 path=%s\n' "$resolved"
    else
        printf 'rc=mismatch path=%s expected=%s\n' "$resolved" "$resolved_home"
    fi
else
    printf 'rc=%s\n' "$?"
fi
EOF
    ); then
        if [[ "$output" == "rc=0 path="* ]]; then
            harness_pass "stack target_home ignores invalid explicit TARGET_HOME before passwd fallback"
        else
            harness_fail "stack target_home ignores invalid explicit TARGET_HOME before passwd fallback" "$output"
        fi
    else
        harness_fail "stack target_home ignores invalid explicit TARGET_HOME before passwd fallback"
    fi
}

test_stack_target_command_path_ignores_other_user_home_bin_dir_override() {
    local output=""

    if output=$(STACK_SH="$STACK_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
target_home="$tmp_dir/target-home"
stale_home="$tmp_dir/stale-home"
fake_bin="$tmp_dir/fake-bin"
mkdir -p "$target_home/.local/bin" "$stale_home/.local/bin" "$fake_bin"
cat > "$fake_bin/getent" <<GETENT
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\$#" -eq 1 ]]; then
    printf '%s\n' "tester:x:1000:1000::${target_home}:/bin/bash"
    printf '%s\n' "staleuser:x:1001:1001::${stale_home}:/bin/bash"
    exit 0
fi
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "tester" ]]; then
    printf '%s\n' "tester:x:1000:1000::${target_home}:/bin/bash"
    exit 0
fi
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "staleuser" ]]; then
    printf '%s\n' "staleuser:x:1001:1001::${stale_home}:/bin/bash"
    exit 0
fi
exit 2
GETENT
cat > "$target_home/.local/bin/claude" <<'SCRIPT'
#!/usr/bin/env bash
exit 0
SCRIPT
cat > "$stale_home/.local/bin/claude" <<'SCRIPT'
#!/usr/bin/env bash
exit 0
SCRIPT
chmod +x "$fake_bin/getent" "$target_home/.local/bin/claude" "$stale_home/.local/bin/claude"
export PATH="$fake_bin:/usr/bin:/bin"
export TARGET_USER="tester"
export TARGET_HOME="$target_home"
export ACFS_BIN_DIR="$stale_home/.local/bin"
# shellcheck source=/dev/null
source "$STACK_SH"

resolved="$(_stack_target_command_path claude 2>/dev/null || true)"
if [[ "$resolved" == "$target_home/.local/bin/claude" ]]; then
    printf 'source=live\n'
else
    printf 'path=%s\n' "$resolved"
fi
EOF
    ); then
        if [[ "$output" == "source=live" ]]; then
            harness_pass "stack target command path ignores other-user home bin-dir override"
        else
            harness_fail "stack target command path ignores other-user home bin-dir override" "$output"
        fi
    else
        harness_fail "stack target command path ignores other-user home bin-dir override"
    fi
}

test_stack_target_home_prefers_current_home_over_current_shell_only_getent() {
    local output=""

    if output=$(STACK_SH="$STACK_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
current_home="$tmp_dir/current-home"
stale_home="$tmp_dir/stale-home"
fake_bin="$tmp_dir/fake-bin"
mkdir -p "$current_home" "$stale_home" "$fake_bin"
cat > "$fake_bin/getent" <<GETENT
#!/usr/bin/env bash
if [[ "\${1:-}" == "passwd" ]] && [[ "\${2:-}" == "$current_user" ]]; then
    printf '%s\n' "$current_user:x:1000:1000::${stale_home}:/bin/bash"
    exit 0
fi
exit 2
GETENT
chmod +x "$fake_bin/getent"
export PATH="$fake_bin:/usr/bin:/bin"
export TARGET_USER="$current_user"
unset TARGET_HOME || true
export HOME="$current_home"
# shellcheck source=/dev/null
source "$STACK_SH"

resolved="$(_stack_target_home "$current_user" 2>/dev/null || true)"
if [[ "$resolved" == "$current_home" ]]; then
    printf 'source=current-home\n'
else
    printf 'path=%s\n' "$resolved"
fi
EOF
    ); then
        if [[ "$output" == "source=current-home" ]]; then
            harness_pass "stack target_home prefers current HOME over current-shell-only getent"
        else
            harness_fail "stack target_home prefers current HOME over current-shell-only getent" "$output"
        fi
    else
        harness_fail "stack target_home prefers current HOME over current-shell-only getent"
    fi
}

test_stack_agent_mail_cli_path_ignores_current_shell_only_am() {
    local output=""

    if output=$(STACK_SH="$STACK_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
target_home="$tmp_dir/target-home"
global_bin="$tmp_dir/global-bin"
mkdir -p "$target_home/.local/bin" "$global_bin"
cat > "$global_bin/am" <<'SCRIPT'
#!/usr/bin/env bash
echo am
SCRIPT
chmod +x "$global_bin/am"
export PATH="$global_bin:/usr/bin:/bin"
export TARGET_USER="ubuntu"
export TARGET_HOME="$target_home"
export ACFS_BIN_DIR="$target_home/.local/bin"
export ACFS_STACK_TRUST_TARGET_HOME=true
# shellcheck source=/dev/null
source "$STACK_SH"

if cli_path="$(_stack_agent_mail_cli_path 2>/dev/null)"; then
    printf 'rc=0 path=%s\n' "$cli_path"
else
    printf 'rc=%s\n' "$?"
fi
EOF
    ); then
        if [[ "$output" == "rc=1" ]]; then
            harness_pass "stack agent mail cli path ignores current-shell-only am"
        else
            harness_fail "stack agent mail cli path ignores current-shell-only am" "$output"
        fi
    else
        harness_fail "stack agent mail cli path ignores current-shell-only am"
    fi
}

test_stack_agent_mail_ready_ignores_current_shell_only_am() {
    local output=""

    if output=$(STACK_SH="$STACK_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
target_home="$tmp_dir/target-home"
global_bin="$tmp_dir/global-bin"
mkdir -p "$target_home/.local/bin" "$global_bin"
cat > "$global_bin/am" <<'SCRIPT'
#!/usr/bin/env bash
echo am
SCRIPT
chmod +x "$global_bin/am"
cat > "$target_home/.local/bin/curl" <<'SCRIPT'
#!/usr/bin/env bash
case "$*" in
    *"/health")
        printf '%s\n' '{"status":"ready"}'
        exit 0
        ;;
    *)
        exit 0
        ;;
esac
SCRIPT
chmod +x "$target_home/.local/bin/curl"
cat > "$target_home/.local/bin/systemctl" <<'SCRIPT'
#!/usr/bin/env bash
exit 0
SCRIPT
chmod +x "$target_home/.local/bin/systemctl"
export PATH="$global_bin:/usr/bin:/bin"
export HOME="$target_home"
export TARGET_USER="ubuntu"
export TARGET_HOME="$target_home"
export ACFS_BIN_DIR="$target_home/.local/bin"
export ACFS_STACK_TRUST_TARGET_HOME=true
# shellcheck source=/dev/null
source "$STACK_SH"
_stack_run_as_user() {
    HOME="$TARGET_HOME" \
    ACFS_BIN_DIR="$ACFS_BIN_DIR" \
    PATH="$ACFS_BIN_DIR:${PATH:-/usr/bin:/bin}" \
    bash -c "$1"
}

if _stack_agent_mail_ready; then
    printf 'rc=0\n'
else
    printf 'rc=%s\n' "$?"
fi
EOF
    ); then
        if [[ "$output" == "rc=1" ]]; then
            harness_pass "stack agent mail ready ignores current-shell-only am"
        else
            harness_fail "stack agent mail ready ignores current-shell-only am" "$output"
        fi
    else
        harness_fail "stack agent mail ready ignores current-shell-only am"
    fi
}

test_stack_run_as_user_prefers_system_bins_over_current_shell_path() {
    local output=""

    if output=$(STACK_SH="$STACK_SH" bash <<'EOF'
set -u
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
target_home="$tmp_dir/target-home"
global_bin="$tmp_dir/global-bin"
current_user="$(id -un)"
mkdir -p "$target_home/.local/bin" "$global_bin"
cat > "$global_bin/curl" <<'SCRIPT'
#!/usr/bin/env bash
echo POISONED_CURL
SCRIPT
chmod +x "$global_bin/curl"
export PATH="$global_bin:/usr/bin:/bin"
export TARGET_USER="$current_user"
export TARGET_HOME="$target_home"
export ACFS_BIN_DIR="$target_home/.local/bin"
# shellcheck source=/dev/null
source "$STACK_SH"
resolved_curl="$(_stack_run_as_user 'command -v curl' 2>/dev/null || true)"
curl_banner="$(_stack_run_as_user 'curl --version 2>&1 | head -n1' 2>/dev/null || true)"
pwd_output="$(_stack_run_as_user pwd 2>/dev/null || true)"
printf 'curl=%s\nbanner=%s\npwd=%s\n' "$resolved_curl" "$curl_banner" "$pwd_output"
EOF
    ); then
        if [[ "$output" == *$'curl='* ]] \
            && [[ "$output" != *"banner=POISONED_CURL"* ]] \
            && [[ "$output" != *"/global-bin/curl"* ]] \
            && [[ "$output" == *$'pwd='* ]] \
            && [[ "$output" == *"pwd="*"/target-home"* ]]; then
            harness_pass "stack run-as-user prefers system bins over current-shell PATH"
        else
            harness_fail "stack run-as-user prefers system bins over current-shell PATH" "$output"
        fi
    else
        harness_fail "stack run-as-user prefers system bins over current-shell PATH"
    fi
}

test_notify_uses_target_home_for_config_and_state_when_home_is_relative() {
    setup_mock_env

    local target_home="$TEST_HOME/notify-target"
    mkdir -p "$target_home/.config/acfs"

    cat > "$target_home/.config/acfs/config.yaml" <<'EOF'
ntfy_topic: target-topic
EOF

    local output=""
    output=$(cd "$TEST_HOME" && HOME="relative-home" TARGET_HOME="$target_home" \
        bash -c '
            log_warn() { :; }
            log_detail() { :; }
            unset _ACFS_NOTIFY_SH_LOADED
            source "$1"
            printf "topic=%s\n" "$(_acfs_notify_config_read ntfy_topic)"
            printf "state=%s\n" "${_ACFS_NOTIFY_STATE_DIR:-}"
        ' _ "$NOTIFY_SH" 2>&1)

    if [[ "$output" == *"topic=target-topic"* ]] \
        && [[ "$output" == *"state=$target_home/.cache/acfs/notify"* ]]; then
        harness_pass "notify uses target_home for config and state when HOME is relative"
    else
        harness_fail "notify uses target_home for config and state when HOME is relative" "$output"
    fi

    cleanup_mock_env
}

test_notify_header_helpers_sanitize_control_characters() {
    setup_mock_env

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$TEST_HOME" \
        bash -c '
            log_warn() { :; }
            log_detail() { :; }
            unset _ACFS_NOTIFY_SH_LOADED
            source "$1"
            printf "title=<%s>\n" "$(_acfs_notify_header_value "$2" "")"
            printf "priority=<%s>\n" "$(_acfs_notify_priority_value "$3")"
            printf "tags=<%s>\n" "$(_acfs_notify_header_value "$4" "computer,acfs")"
        ' _ "$NOTIFY_SH" $'Agent\nDone' $'urgent\nTitle: hacked' $'computer\nacfs' 2>&1)

    if [[ "$output" == *"title=<Agent Done>"* ]] \
        && [[ "$output" == *"priority=<default>"* ]] \
        && [[ "$output" == *"tags=<computer acfs>"* ]] \
        && [[ "$output" != *"Title: hacked"* ]]; then
        harness_pass "notify header helpers sanitize control characters"
    else
        harness_fail "notify header helpers sanitize control characters" "$output"
    fi

    cleanup_mock_env
}

test_webhook_reads_config_from_target_home_when_home_is_relative() {
    setup_mock_env

    local target_home="$TEST_HOME/webhook-target"
    mkdir -p "$target_home/.config/acfs"

    cat > "$target_home/.config/acfs/config.yaml" <<'EOF'
webhook_url: "https://example.com/hook"
EOF

    local output=""
    output=$(cd "$TEST_HOME" && HOME="relative-home" TARGET_HOME="$target_home" \
        bash -c '
            log_warn() { :; }
            log_detail() { :; }
            unset _ACFS_WEBHOOK_SH_LOADED ACFS_WEBHOOK_URL
            source "$1"
            webhook_read_config
            printf "%s\n" "${ACFS_WEBHOOK_URL:-}"
        ' _ "$WEBHOOK_SH" 2>&1)

    if [[ "$output" == "https://example.com/hook" ]]; then
        harness_pass "webhook reads config from target_home when HOME is relative"
    else
        harness_fail "webhook reads config from target_home when HOME is relative" "$output"
    fi

    cleanup_mock_env
}

test_webhook_payload_rejects_non_ip_public_ip_response() {
    if ! command -v jq >/dev/null 2>&1; then
        harness_warn "jq not available — skipping webhook payload IP sanitization test"
        return 0
    fi

    setup_mock_env

    local fake_bin="$TEST_HOME/fake-bin"
    local output=""
    mkdir -p "$fake_bin"

    cat > "$fake_bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${ACFS_FAKE_CURL_RESPONSE:-}"
EOF
    chmod +x "$fake_bin/curl"

    output=$(cd "$TEST_HOME" && HOME="$TEST_HOME" ACFS_WEBHOOK_URL="https://example.com/hook" \
        ACFS_FAKE_CURL_RESPONSE="<html>temporarily unavailable</html>" \
        bash -c '
            log_warn() { :; }
            log_detail() { :; }
            unset _ACFS_WEBHOOK_SH_LOADED
            source "$1"
            fake_bin="$2"
            webhook_system_binary_path() {
                case "${1:-}" in
                    curl) printf "%s/curl\n" "$fake_bin" ;;
                    jq) command -v jq ;;
                    *) command -v "${1:-}" ;;
                esac
            }
            curl() { printf "%s\n" "198.51.100.77"; }
            webhook_format_payload success "" | jq -r ".ip"
        ' _ "$WEBHOOK_SH" "$fake_bin" 2>&1)

    if [[ "$output" == "unknown" ]]; then
        harness_pass "webhook payload rejects non-IP public IP response"
    else
        harness_fail "webhook payload rejects non-IP public IP response" "$output"
    fi

    cleanup_mock_env
}

test_webhook_public_ip_accepts_valid_ips_only() {
    setup_mock_env

    local fake_bin="$TEST_HOME/fake-bin"
    local output=""
    mkdir -p "$fake_bin"

    cat > "$fake_bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${ACFS_FAKE_CURL_RESPONSE:-}"
EOF
    chmod +x "$fake_bin/curl"

    output=$(cd "$TEST_HOME" && HOME="$TEST_HOME" \
        bash -c '
            log_warn() { :; }
            log_detail() { :; }
            unset _ACFS_WEBHOOK_SH_LOADED
            source "$1"
            fake_bin="$2"
            webhook_system_binary_path() {
                case "${1:-}" in
                    curl) printf "%s/curl\n" "$fake_bin" ;;
                    jq) command -v jq ;;
                    *) command -v "${1:-}" ;;
                esac
            }
            curl() { printf "%s\n" "bad-function-curl"; }
            export ACFS_FAKE_CURL_RESPONSE="203.0.113.9"
            printf "ipv4=%s\n" "$(webhook_public_ip)"
            export ACFS_FAKE_CURL_RESPONSE="2001:db8::1"
            printf "ipv6=%s\n" "$(webhook_public_ip)"
            export ACFS_FAKE_CURL_RESPONSE="bad:feed"
            printf "hex_words=%s\n" "$(webhook_public_ip)"
        ' _ "$WEBHOOK_SH" "$fake_bin" 2>&1)

    if [[ "$output" == *"ipv4=203.0.113.9"* ]] \
        && [[ "$output" == *"ipv6=2001:db8::1"* ]] \
        && [[ "$output" == *"hex_words=unknown"* ]]; then
        harness_pass "webhook public IP accepts valid IPs only"
    else
        harness_fail "webhook public IP accepts valid IPs only" "$output"
    fi

    cleanup_mock_env
}

test_webhook_payload_defaults_missing_summary_timestamp() {
    if ! command -v jq >/dev/null 2>&1; then
        harness_warn "jq not available — skipping webhook timestamp fallback test"
        return 0
    fi

    setup_mock_env

    local fake_bin="$TEST_HOME/fake-bin"
    local summary="$TEST_HOME/summary.json"
    local output=""
    mkdir -p "$fake_bin"

    cat > "$fake_bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "203.0.113.9"
EOF
    chmod +x "$fake_bin/curl"

    cat > "$summary" <<'EOF'
{
  "total_seconds": 7,
  "phases": [],
  "environment": {
    "acfs_version": "test"
  }
}
EOF

    output=$(cd "$TEST_HOME" && HOME="$TEST_HOME" ACFS_WEBHOOK_URL="https://example.com/hook" \
        bash -c '
            log_warn() { :; }
            log_detail() { :; }
            unset _ACFS_WEBHOOK_SH_LOADED
            source "$1"
            fake_bin="$2"
            webhook_system_binary_path() {
                case "${1:-}" in
                    curl) printf "%s/curl\n" "$fake_bin" ;;
                    jq) command -v jq ;;
                    *) command -v "${1:-}" ;;
                esac
            }
            webhook_format_payload success "$3" | jq -r ".timestamp"
        ' _ "$WEBHOOK_SH" "$fake_bin" "$summary" 2>&1)

    if [[ "$output" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T ]]; then
        harness_pass "webhook payload defaults missing summary timestamp"
    else
        harness_fail "webhook payload defaults missing summary timestamp" "$output"
    fi

    cleanup_mock_env
}

test_webhook_generic_payload_reports_phases_and_failure() {
    setup_mock_env

    local summary="$TEST_HOME/failure-summary.json"
    local output=""
    cat > "$summary" <<'EOF'
{"total_seconds": 7, "phases": [{"id": "user_setup"}, {"id": "filesystem"}],
 "failure": {"phase": "agents", "step": "Install Codex", "error": "line with a path", "resume_hint": "x"}}
EOF

    output=$(cd "$TEST_HOME" && HOME="$TEST_HOME" ACFS_WEBHOOK_URL="https://example.com/hook" \
        bash -c '
            log_warn() { :; }
            log_detail() { :; }
            unset _ACFS_WEBHOOK_SH_LOADED
            source "$1"
            webhook_public_ip() { printf "unknown\n"; }
            webhook_format_payload failure "$2"
            ACFS_WEBHOOK_URL="https://discordapp.com/api/webhooks/1/x" webhook_format_payload failure "$2"
        ' _ "$WEBHOOK_SH" "$summary" 2>&1)

    if printf '%s\n' "$output" | jq -es '
        .[0].event == "install_failure" and .[0].phases_completed == 2 and
        .[0].failure == {"phase": "agents", "step": "Install Codex"} and
        (.[0] | has("tools_installed") or has("errors") | not) and
        (.[1] | has("embeds"))' >/dev/null 2>&1; then
        harness_pass "webhook payload reports completed phases and the failed step"
    else
        harness_fail "webhook payload reports completed phases and the failed step" "$output"
    fi

    cleanup_mock_env
}

test_acfs_notify_uses_resolved_curl_path() {
    setup_mock_env

    local fake_bin="$TEST_HOME/fake-bin"
    local capture="$TEST_HOME/notify-curl-args"
    local poisoned="$TEST_HOME/poisoned-curl-used"
    local output=""

    mkdir -p "$fake_bin"

    cat > "$fake_bin/curl" <<'EOF'
#!/usr/bin/env bash
: > "$ACFS_CURL_CAPTURE"
while [[ $# -gt 0 ]]; do
    printf '<%s>\n' "$1" >> "$ACFS_CURL_CAPTURE"
    shift
done
EOF
    chmod +x "$fake_bin/curl"

    output=$(cd "$TEST_HOME" && HOME="$TEST_HOME" ACFS_NTFY_ENABLED=true \
        ACFS_NTFY_TOPIC=cli-topic ACFS_NTFY_SERVER=https://ntfy.example \
        ACFS_CURL_CAPTURE="$capture" ACFS_POISONED_CURL="$poisoned" \
        bash -c '
            unset _ACFS_NOTIFY_SH_LOADED
            source "$1"
            fake_bin="$2"
            _acfs_notify_system_binary_path() {
                if [[ "${1:-}" == "curl" ]]; then
                    printf "%s/curl\n" "$fake_bin"
                    return 0
                fi
                command -v "${1:-}"
            }
            curl() { printf "poisoned\n" > "$ACFS_POISONED_CURL"; }
            acfs_notify "Build Done" "" default
            for _ in {1..20}; do
                [[ -s "$ACFS_CURL_CAPTURE" ]] && break
                sleep 0.1
            done
            printf "capture=%s\npoisoned=%s\n" "$(cat "$ACFS_CURL_CAPTURE" 2>/dev/null || true)" "$(cat "$ACFS_POISONED_CURL" 2>/dev/null || true)"
        ' _ "$NOTIFY_SH" "$fake_bin" 2>&1)

    if [[ "$output" == *"<Title: Build Done>"* ]] \
        && [[ "$output" != *"poisoned=poisoned"* ]]; then
        harness_pass "acfs_notify uses resolved curl path"
    else
        harness_fail "acfs_notify uses resolved curl path" "$output"
    fi

    cleanup_mock_env
}

test_notifications_cli_uses_target_home_when_home_is_relative() {
    setup_mock_env

    local target_home="$TEST_HOME/notifications-target"
    mkdir -p "$target_home/.config/acfs"

    cat > "$target_home/.config/acfs/config.yaml" <<'EOF'
ntfy_enabled: true
ntfy_topic: cli-topic
ntfy_server: https://ntfy.example
EOF

    local output=""
    output=$(cd "$TEST_HOME" && HOME="relative-home" TARGET_HOME="$target_home" \
        bash "$NOTIFICATIONS_SH" status 2>&1)

    if [[ "$output" == *"Topic:         cli-topic"* ]] \
        && [[ "$output" == *"Server:        https://ntfy.example"* ]] \
        && [[ "$output" == *"Config file:   $target_home/.config/acfs/config.yaml"* ]]; then
        harness_pass "notifications CLI uses target_home when HOME is relative"
    else
        harness_fail "notifications CLI uses target_home when HOME is relative" "$output"
    fi

    cleanup_mock_env
}

test_notifications_cli_source_preserves_shell_options() {
    setup_mock_env

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$TEST_HOME" \
        bash -c '
            set +e +u +o pipefail
            source "$1"
            case "$-" in
                *e*) errexit=on ;;
                *) errexit=off ;;
            esac
            case "$-" in
                *u*) nounset=on ;;
                *) nounset=off ;;
            esac
            if [[ -o pipefail ]]; then
                pipefail=on
            else
                pipefail=off
            fi
            printf "errexit=%s nounset=%s pipefail=%s\n" "$errexit" "$nounset" "$pipefail"
        ' _ "$NOTIFICATIONS_SH" 2>&1)

    if [[ "$output" == "errexit=off nounset=off pipefail=off" ]]; then
        harness_pass "notifications CLI source preserves shell options"
    else
        harness_fail "notifications CLI source preserves shell options" "$output"
    fi

    cleanup_mock_env
}

test_notifications_cli_sanitizes_headers_before_curl() {
    setup_mock_env

    local target_home="$TEST_HOME/notifications-target"
    local fake_bin="$TEST_HOME/fake-bin"
    local capture="$TEST_HOME/curl-args"
    local output=""
    local invalid_output=""
    local invalid_status=0
    local headers=""

    mkdir -p "$target_home/.config/acfs" "$fake_bin"

    cat > "$target_home/.config/acfs/config.yaml" <<'EOF'
ntfy_enabled: true
ntfy_topic: cli-topic
ntfy_server: https://ntfy.example
EOF

    cat > "$fake_bin/curl" <<'EOF'
#!/usr/bin/env bash
: > "$ACFS_CURL_CAPTURE"
while [[ $# -gt 0 ]]; do
    printf '<%s>\n' "$1" >> "$ACFS_CURL_CAPTURE"
    shift
done
printf '200'
EOF
    chmod +x "$fake_bin/curl"

    output=$(cd "$TEST_HOME" && HOME="relative-home" TARGET_HOME="$target_home" \
        PATH="$fake_bin:/usr/bin:/bin" ACFS_CURL_CAPTURE="$capture" \
        bash -c '
            source "$1"
            fake_bin="$2"
            notifications_system_binary_path() {
                if [[ "${1:-}" == "curl" ]]; then
                    printf "%s/curl\n" "$fake_bin"
                    return 0
                fi
                command -v "${1:-}"
            }
            cmd_send "$3" "$4" "$5"
        ' _ "$NOTIFICATIONS_SH" "$fake_bin" $'Build\nDone' "" default 2>&1)
    headers="$(cat "$capture" 2>/dev/null || true)"
    : > "$capture"

    invalid_output=$(cd "$TEST_HOME" && HOME="relative-home" TARGET_HOME="$target_home" \
        PATH="$fake_bin:/usr/bin:/bin" ACFS_CURL_CAPTURE="$capture" \
        bash -c '
            source "$1"
            fake_bin="$2"
            notifications_system_binary_path() {
                if [[ "${1:-}" == "curl" ]]; then
                    printf "%s/curl\n" "$fake_bin"
                    return 0
                fi
                command -v "${1:-}"
            }
            cmd_send "$3" "$4" "$5"
        ' _ "$NOTIFICATIONS_SH" "$fake_bin" "Build" "" $'urgent\nTitle: hacked' 2>&1) || invalid_status=$?

    if [[ "$output" == *"Notification sent (HTTP 200)."* ]] \
        && [[ "$headers" == *"<Title: Build Done>"* ]] \
        && [[ "$headers" != *"<Title: hacked>"* ]] \
        && [[ $invalid_status -eq 1 ]] \
        && [[ "$invalid_output" == *"Error: Invalid priority 'urgent Title: hacked'"* ]] \
        && [[ ! -s "$capture" ]]; then
        harness_pass "notifications CLI sanitizes headers before curl"
    else
        harness_fail "notifications CLI sanitizes headers before curl" \
            "output=$output headers=$headers invalid_status=$invalid_status invalid_output=$invalid_output capture=$(cat "$capture" 2>/dev/null || true)"
    fi

    cleanup_mock_env
}

test_notifications_cli_reports_config_write_failure_when_sourced() {
    setup_mock_env

    local target_home="$TEST_HOME/notifications-target"
    local output=""

    mkdir -p "$target_home/.config/acfs"
    cat > "$target_home/.config/acfs/config.yaml" <<'EOF'
ntfy_enabled: true
ntfy_topic: cli-topic
EOF

    output=$(cd "$TEST_HOME" && HOME="$target_home" TARGET_HOME="$target_home" \
        TMPDIR="$TEST_HOME/missing-tmp" bash -c '
            source "$1"
            status=0
            cmd_disable || status=$?
            printf "status=%s\n" "$status"
            cat "$ACFS_CONFIG_FILE"
        ' _ "$NOTIFICATIONS_SH" 2>&1)

    if [[ "$output" == *"Error: Unable to create temporary notification config file."* ]] \
        && [[ "$output" == *"status=1"* ]] \
        && [[ "$output" == *"ntfy_enabled: true"* ]] \
        && [[ "$output" != *"Notifications disabled."* ]]; then
        harness_pass "notifications CLI reports config write failure when sourced"
    else
        harness_fail "notifications CLI reports config write failure when sourced" "$output"
    fi

    cleanup_mock_env
}

test_notifications_cli_keeps_a_last_line_without_a_newline() {
    setup_mock_env

    local target_home="$TEST_HOME/notifications-target"
    local config="$target_home/.config/acfs/config.yaml"
    local output=""

    mkdir -p "$target_home/.config/acfs"
    printf 'ntfy_topic: cli-topic' > "$config"
    output=$(cd "$TEST_HOME" && HOME="$target_home" TARGET_HOME="$target_home" bash -c '
        source "$1"
        _notif_config_write ntfy_priority high
        _notif_config_write ntfy_server https://ntfy.example
    ' _ "$NOTIFICATIONS_SH" 2>&1)

    if [[ "$(cat "$config")" == $'ntfy_topic: cli-topic\nntfy_priority: high\nntfy_server: https://ntfy.example' ]]; then
        harness_pass "notifications CLI keeps a last line that has no newline"
    else
        harness_fail "notifications CLI keeps a last line that has no newline" "$output config=$(cat "$config")"
    fi

    cleanup_mock_env
}

test_notifications_cli_rejects_unsafe_topic_and_server_values() {
    setup_mock_env

    local target_home="$TEST_HOME/notifications-target"
    local output=""

    mkdir -p "$target_home/.config/acfs"
    cat > "$target_home/.config/acfs/config.yaml" <<'EOF'
ntfy_enabled: true
ntfy_topic: cli-topic
ntfy_server: https://ntfy.example
EOF

    output=$(cd "$TEST_HOME" && HOME="$target_home" TARGET_HOME="$target_home" \
        bash -c '
            source "$1"
            topic_status=0
            cmd_set_topic "$2" || topic_status=$?
            server_status=0
            cmd_set_server "$3" || server_status=$?
            printf "topic_status=%s\nserver_status=%s\n" "$topic_status" "$server_status"
            cat "$ACFS_CONFIG_FILE"
        ' _ "$NOTIFICATIONS_SH" $'bad\nntfy_enabled: false' $'https://ntfy.example\nntfy_enabled: false' 2>&1)

    if [[ "$output" == *"Error: Topic must be 1-128 characters"* ]] \
        && [[ "$output" == *"Error: Server URL must be an http(s) base URL"* ]] \
        && [[ "$output" == *"topic_status=1"* ]] \
        && [[ "$output" == *"server_status=1"* ]] \
        && [[ "$output" == *"ntfy_enabled: true"* ]] \
        && [[ "$output" == *"ntfy_topic: cli-topic"* ]] \
        && [[ "$output" == *"ntfy_server: https://ntfy.example"* ]] \
        && [[ "$output" != *"ntfy_enabled: false"* ]]; then
        harness_pass "notifications CLI rejects unsafe topic and server values"
    else
        harness_fail "notifications CLI rejects unsafe topic and server values" "$output"
    fi

    cleanup_mock_env
}

# Shared stub for the notifications CLI tests below: sources the CLI, points
# its curl resolver at a recording fake (the real resolver only trusts system
# paths, so PATH alone cannot intercept it), and runs `main` once per case.
notifications_cli_run_cases() {
    local target_home="$1"
    local fake_bin="$2"
    local capture="$3"
    shift 3

    (cd "$TEST_HOME" && HOME="$target_home" TARGET_HOME="$target_home" \
        ACFS_CURL_CAPTURE="$capture" bash -c '
            source "$1"
            fake_bin="$2"
            shift 2
            notifications_system_binary_path() {
                if [[ "${1:-}" == "curl" ]]; then
                    printf "%s/curl\n" "$fake_bin"
                    return 0
                fi
                command -v "${1:-}"
            }
            case_args=()
            for word in "$@" "|"; do
                if [[ "$word" == "|" ]]; then
                    status=0
                    main "${case_args[@]}" || status=$?
                    printf "[%s] status=%s\n" "${case_args[*]}" "$status"
                    case_args=()
                else
                    case_args+=("$word")
                fi
            done
        ' _ "$NOTIFICATIONS_SH" "$fake_bin" "$@" 2>&1)
}

notifications_cli_write_fakes() {
    local target_home="$1"
    local fake_bin="$2"

    mkdir -p "$target_home/.config/acfs" "$fake_bin"
    cat > "$target_home/.config/acfs/config.yaml" <<'EOF'
ntfy_enabled: true
ntfy_topic: cli-topic
ntfy_server: https://ntfy.example
EOF

    cat > "$fake_bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$ACFS_CURL_CAPTURE"
printf '200'
EOF
    chmod +x "$fake_bin/curl"
}

test_notifications_cli_help_never_sends_or_writes() {
    # #484: `acfs notifications send --help` sent a real notification titled
    # "--help". A help flag anywhere in a subcommand's arguments must print
    # usage and exit 0 without contacting the backend or touching the config.
    setup_mock_env

    local target_home="$TEST_HOME/notifications-target"
    local fake_bin="$TEST_HOME/fake-bin"
    local capture="$TEST_HOME/curl-calls"
    local config_before="" config_after="" output="" failures="" expected=""

    notifications_cli_write_fakes "$target_home" "$fake_bin"
    config_before="$(cat "$target_home/.config/acfs/config.yaml")"

    output="$(notifications_cli_run_cases "$target_home" "$fake_bin" "$capture" \
        send --help "|" send -h "|" send "Build done" --help "|" \
        send "Build done" "All tests passed" high --help "|" \
        test --help "|" enable --help "|" disable -h "|" status --help "|" topic --help "|" \
        set-topic --help "|" set-topic other-topic -h "|" set-server --help "|" \
        set-priority urgent --help)"
    config_after="$(cat "$target_home/.config/acfs/config.yaml")"

    for expected in \
        "[send --help] status=0" "[send -h] status=0" "[send Build done --help] status=0" \
        "[send Build done All tests passed high --help] status=0" "[test --help] status=0" \
        "[enable --help] status=0" "[disable -h] status=0" "[status --help] status=0" \
        "[topic --help] status=0" "[set-topic --help] status=0" \
        "[set-topic other-topic -h] status=0" "[set-server --help] status=0" \
        "[set-priority urgent --help] status=0" \
        "Usage: acfs notifications send [--] <title> [body] [priority]" \
        "Usage: acfs notifications test" "Usage: acfs notifications enable" \
        "Usage: acfs notifications disable" "Usage: acfs notifications set-topic <topic>" \
        "Usage: acfs notifications set-server <url>" \
        "Usage: acfs notifications set-priority <priority>"; do
        [[ "$output" == *"$expected"* ]] || failures+=" missing<$expected>"
    done
    [[ "$output" != *"Sending"* && "$output" != *"Notification sent"* ]] || failures+=" sent"
    [[ ! -e "$capture" ]] || failures+=" curl-called<$(cat "$capture")>"
    [[ "$config_after" == "$config_before" ]] || failures+=" config-changed"

    if [[ -z "$failures" ]]; then
        harness_pass "notifications CLI --help never sends or writes config (#484)"
    else
        harness_fail "notifications CLI --help never sends or writes config (#484)" \
            "failures:$failures output=$output"
    fi

    cleanup_mock_env
}

test_notifications_cli_rejects_stray_options_before_sending() {
    # A malformed send must fail validation before contacting the backend;
    # `--` still lets a title start with '-'.
    setup_mock_env

    local target_home="$TEST_HOME/notifications-target"
    local fake_bin="$TEST_HOME/fake-bin"
    local capture="$TEST_HOME/curl-calls"
    local config_before="" config_after="" output="" failures="" expected="" calls=""

    notifications_cli_write_fakes "$target_home" "$fake_bin"
    config_before="$(cat "$target_home/.config/acfs/config.yaml")"

    output="$(notifications_cli_run_cases "$target_home" "$fake_bin" "$capture" \
        send --title Build "|" send Build body high extra "|" test now "|" \
        enable mytopic "|" set-topic a b "|" send --)"
    config_after="$(cat "$target_home/.config/acfs/config.yaml")"

    for expected in \
        "[send --title Build] status=1" "Unknown option '--title' for 'acfs notifications send'" \
        "[send Build body high extra] status=1" "Too many arguments for 'acfs notifications send'" \
        "[test now] status=1" "[enable mytopic] status=1" "[set-topic a b] status=1" \
        "[send --] status=1"; do
        [[ "$output" == *"$expected"* ]] || failures+=" missing<$expected>"
    done
    [[ ! -e "$capture" ]] || failures+=" curl-called<$(cat "$capture")>"
    [[ "$config_after" == "$config_before" ]] || failures+=" config-changed"

    output="$(notifications_cli_run_cases "$target_home" "$fake_bin" "$capture" \
        send -- --help "-5 tests failed")"
    calls="$(cat "$capture" 2>/dev/null || true)"
    [[ "$output" == *"[send -- --help -5 tests failed] status=0"* ]] || failures+=" dashdash-status"
    [[ "$(printf '%s\n' "$calls" | grep -c .)" == "1" ]] || failures+=" dashdash-calls"
    [[ "$calls" == *"Title: --help"* && "$calls" == *"--data-raw -5 tests failed"* ]] || failures+=" dashdash-args"

    if [[ -z "$failures" ]]; then
        harness_pass "notifications CLI rejects stray options and extra args before sending"
    else
        harness_fail "notifications CLI rejects stray options and extra args before sending" \
            "failures:$failures output=$output calls=$calls"
    fi

    cleanup_mock_env
}

test_notifications_cli_entrypoint_send_help_shows_usage() {
    # The executed script (what `acfs notifications` runs) answers the help
    # query itself. Notifications are disabled here, so the pre-fix code
    # stopped at "not enabled" instead of showing usage, and nothing can
    # reach a backend either way.
    setup_mock_env

    local target_home="$TEST_HOME/notifications-target"
    local output="" status=0

    mkdir -p "$target_home/.config/acfs"
    printf 'ntfy_enabled: false\nntfy_topic: cli-topic\nntfy_server: http://127.0.0.1:9\n' \
        > "$target_home/.config/acfs/config.yaml"

    output=$(cd "$TEST_HOME" && HOME="$target_home" TARGET_HOME="$target_home" \
        bash "$NOTIFICATIONS_SH" send --help 2>&1) || status=$?

    if [[ $status -eq 0 ]] \
        && [[ "$output" == "Usage: acfs notifications send [--] <title> [body] [priority]"* ]] \
        && [[ "$output" != *"not enabled"* ]]; then
        harness_pass "notifications entrypoint: send --help shows usage"
    else
        harness_fail "notifications entrypoint: send --help shows usage" "status=$status output=$output"
    fi

    cleanup_mock_env
}

test_autofix_uses_target_home_for_state_dir_when_home_is_relative() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-target"
    mkdir -p "$target_home"

    local output=""
    output=$(cd "$TEST_HOME" && HOME="relative-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED
            source "$1"
            printf "%s\n" "$ACFS_STATE_DIR"
        ' _ "$AUTOFIX_SH" 2>&1)

    if [[ "$output" == "$target_home/.acfs/autofix" ]]; then
        harness_pass "autofix uses target_home for state dir when HOME is relative"
    else
        harness_fail "autofix uses target_home for state dir when HOME is relative" "$output"
    fi

    cleanup_mock_env
}

test_autofix_repairs_stale_target_home_for_state_dir_from_passwd() {
    setup_mock_env

    local current_user=""
    local passwd_home=""
    local stale_home="$TEST_HOME/autofix-stale-target"
    local output=""

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null || true)"
    if [[ -n "$current_user" ]]; then
        passwd_home="$(command getent passwd "$current_user" 2>/dev/null | cut -d: -f6)"
        passwd_home="${passwd_home%/}"
    fi
    if [[ -z "$current_user" || -z "$passwd_home" || "$passwd_home" != /* || ! -d "$passwd_home" ]]; then
        harness_skip "autofix repairs stale target_home for state dir from passwd" "could not resolve current user home"
        cleanup_mock_env
        return 0
    fi

    mkdir -p "$stale_home"

    output=$(HOME="$stale_home" TARGET_HOME="$stale_home" TARGET_USER="$current_user" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED
            source "$1"
            printf "%s\n" "$ACFS_STATE_DIR"
        ' _ "$AUTOFIX_SH" 2>&1)

    if [[ "$output" == "$passwd_home/.acfs/autofix" ]]; then
        harness_pass "autofix repairs stale target_home for state dir from passwd"
    else
        harness_fail "autofix repairs stale target_home for state dir from passwd" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_detects_target_home_install_when_home_is_relative() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-target"
    mkdir -p "$target_home/.acfs"
    # An empty ~/.acfs is not an installation (see the lock/log-only test).
    printf '{}\n' > "$target_home/.acfs/state.json"

    local output=""
    output=$(cd "$TEST_HOME" && HOME="relative-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            detect_existing_acfs
        ' _ "$AUTOFIX_EXISTING_SH" 2>&1)

    if [[ "$output" == *"$target_home/.acfs"* ]] && [[ "$output" != *"relative-home/.acfs"* ]]; then
        harness_pass "autofix_existing detects target_home install when HOME is relative"
    else
        harness_fail "autofix_existing detects target_home install when HOME is relative" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_ignores_lock_and_log_only_acfs_dir() {
    setup_mock_env

    # An existing target user whose ~/.acfs holds only what install.sh's own
    # lock and an aborted run leave behind: not an installation.
    local target_home="$TEST_HOME/autofix-existing-fresh-target"
    mkdir -p "$target_home/.acfs/logs"
    : > "$target_home/.acfs/.install.lock"
    printf '{}\n' > "$target_home/.acfs/logs/install_summary_20261009_000000.json"

    local detect_script='
        unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
        source "$1"
        detect_existing_acfs
    '
    local fresh_output="" fresh_status=0
    fresh_output=$(cd "$TEST_HOME" && HOME="$target_home" TARGET_HOME="$target_home" \
        bash -c "$detect_script" _ "$AUTOFIX_EXISTING_SH" 2>&1) || fresh_status=$?

    # Any installed content (state, configs) makes it an installation again.
    printf '{}\n' > "$target_home/.acfs/state.json"
    local installed_output="" installed_status=0
    installed_output=$(cd "$TEST_HOME" && HOME="$target_home" TARGET_HOME="$target_home" \
        bash -c "$detect_script" _ "$AUTOFIX_EXISTING_SH" 2>&1) || installed_status=$?

    if [[ $fresh_status -ne 0 && -z "$fresh_output" && $installed_status -eq 0 && "$installed_output" == *"$target_home/.acfs"* ]]; then
        harness_pass "autofix_existing ignores a lock/log-only ~/.acfs but detects installed content"
    else
        harness_fail "autofix_existing ignores a lock/log-only ~/.acfs but detects installed content" \
            "fresh=$fresh_status:'$fresh_output' installed=$installed_status:'$installed_output'"
    fi

    cleanup_mock_env
}

test_autofix_existing_reads_target_home_version_under_root_home() {
    setup_mock_env

    local root_home="$TEST_HOME/root-home"
    local target_home="$TEST_HOME/autofix-existing-version-target"
    mkdir -p "$root_home/.acfs" "$target_home/.acfs"
    printf '0.0.1\n' > "$root_home/.acfs/version"
    printf '9.9.9\n' > "$target_home/.acfs/version"

    local output=""
    output=$(HOME="$root_home" TARGET_HOME="$target_home" PATH="/usr/bin:/bin" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            get_installed_version
        ' _ "$AUTOFIX_EXISTING_SH" 2>&1)

    if [[ "$output" == "9.9.9" ]]; then
        harness_pass "autofix_existing reads target_home version under root home"
    else
        harness_fail "autofix_existing reads target_home version under root home" "$output"
    fi

    # The installer writes VERSION; it outranks an older upgrade's version.
    printf '10.0.0\n' > "$target_home/.acfs/VERSION"
    output=$(HOME="$root_home" TARGET_HOME="$target_home" PATH="/usr/bin:/bin" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            get_installed_version
        ' _ "$AUTOFIX_EXISTING_SH" 2>&1)
    if [[ "$output" == "10.0.0" ]]; then
        harness_pass "autofix_existing reads the VERSION file every install has"
    else
        harness_fail "autofix_existing reads the VERSION file every install has" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_prefers_target_home_over_poisoned_acfs_home() {
    setup_mock_env

    local root_home="$TEST_HOME/root-home"
    local target_home="$TEST_HOME/autofix-existing-poison-target"
    local poisoned_acfs_home="$TEST_HOME/poisoned/.acfs"
    mkdir -p "$root_home" "$target_home/.acfs" "$poisoned_acfs_home"
    printf '8.8.8\n' > "$poisoned_acfs_home/version"
    printf '9.9.9\n' > "$target_home/.acfs/version"

    local output=""
    output=$(HOME="$root_home" TARGET_HOME="$target_home" ACFS_HOME="$poisoned_acfs_home" PATH="/usr/bin:/bin" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            get_installed_version
        ' _ "$AUTOFIX_EXISTING_SH" 2>&1)

    if [[ "$output" == "9.9.9" ]]; then
        harness_pass "autofix_existing prefers target_home over poisoned ACFS_HOME"
    else
        harness_fail "autofix_existing prefers target_home over poisoned ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_backup_preserves_distinct_relative_paths() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-backup-target"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    local backup_dir=""
    backup_dir=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            create_installation_backup
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if [[ -d "$backup_dir/.config/acfs" ]] && [[ -f "$backup_dir/.local/bin/acfs" ]]; then
        harness_pass "autofix_existing backup preserves distinct relative paths"
    else
        harness_fail "autofix_existing backup preserves distinct relative paths" "$backup_dir"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_records_manifest_backups() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-target"
    mkdir -p "$target_home/.acfs/bin" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf '#!/usr/bin/env bash\n' > "$target_home/.acfs/bin/acfs-real"
    chmod +x "$target_home/.acfs/bin/acfs-real"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    ln -s "$target_home/.acfs/bin/acfs-real" "$target_home/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            clean_reinstall >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            jq -c "{reversible: .reversible, backups: .backups}" "$ACFS_CHANGES_FILE"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .reversible == false
        and (.backups | type == "array")
        and (.backups | length > 0)
        and all(.backups[]; (.backup? != null) and (.original? != null))
        and all(.backups[]; ((.checksum // "") | length) > 0)
        and all(.backups[]; ((.path_type // "") | length) > 0)
        and any(.backups[]; .original == "'"$target_home"'/.local/bin/acfs" and .path_type == "symlink")
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean reinstall records manifest backups"
    else
        harness_fail "autofix_existing clean reinstall records manifest backups" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_aborts_when_recording_fails() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-record-fail-target"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            record_change() { return 1; }
            start_autofix_session >/dev/null 2>&1 || exit 1
            if clean_reinstall >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg version_exists "$(test -f "$TARGET_HOME/.acfs/version" && echo yes || echo no)" \
                --arg config_exists "$(test -f "$TARGET_HOME/.config/acfs/settings.toml" && echo yes || echo no)" \
                --arg binary_exists "$(test -f "$TARGET_HOME/.local/bin/acfs" && echo yes || echo no)" \
                --arg state_dir_exists "$(test -d "$TARGET_HOME/.acfs/autofix" && echo yes || echo no)" \
                --arg relocated_state_count "$(find "$TARGET_HOME" -maxdepth 1 -type d -name ".acfs-autofix-clean.*" | wc -l | tr -d " ")" \
                "{result: \$result, version_exists: \$version_exists, config_exists: \$config_exists, binary_exists: \$binary_exists, state_dir_exists: \$state_dir_exists, relocated_state_count: \$relocated_state_count}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .version_exists == "yes"
        and .config_exists == "yes"
        and .binary_exists == "yes"
        and .state_dir_exists == "yes"
        and .relocated_state_count == "0"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean reinstall aborts before deletion when recording fails"
    else
        harness_fail "autofix_existing clean reinstall aborts before deletion when recording fails" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_aborts_when_backup_root_creation_fails() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-backup-root-fail-target"
    local fake_bin="$TEST_HOME/fake-bin"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin" "$fake_bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    cat > "$fake_bin/mkdir" <<EOF
#!/usr/bin/env bash
for arg in "\$@"; do
    if [[ "\$arg" == "$target_home/.acfs-backup-"* ]]; then
        exit 1
    fi
done
exec /bin/mkdir "\$@"
EOF
    chmod +x "$fake_bin/mkdir"

    local output=""
    output=$(PATH="$fake_bin:$PATH" HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            if clean_reinstall >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg version_exists "$(test -f "$TARGET_HOME/.acfs/version" && echo yes || echo no)" \
                --arg config_exists "$(test -f "$TARGET_HOME/.config/acfs/settings.toml" && echo yes || echo no)" \
                --arg binary_exists "$(test -f "$TARGET_HOME/.local/bin/acfs" && echo yes || echo no)" \
                "{result: \$result, version_exists: \$version_exists, config_exists: \$config_exists, binary_exists: \$binary_exists}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .version_exists == "yes"
        and .config_exists == "yes"
        and .binary_exists == "yes"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean reinstall aborts when backup root creation fails"
    else
        harness_fail "autofix_existing clean reinstall aborts when backup root creation fails" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_aborts_when_state_relocation_fails() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-relocate-fail-target"
    local fake_bin="$TEST_HOME/fake-bin"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin" "$fake_bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    cat > "$fake_bin/mv" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == "$target_home/.acfs/autofix" ]]; then
    exit 1
fi
exec /bin/mv "\$@"
EOF
    chmod +x "$fake_bin/mv"

    local output=""
    output=$(PATH="$fake_bin:$PATH" HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        ACFS_STATE_DIR="$target_home/.acfs/autofix" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            if clean_reinstall >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            change_count=$(jq -s "length" "$ACFS_CHANGES_FILE" 2>/dev/null || echo 0)
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg change_count "$change_count" \
                --arg version_exists "$(test -f "$TARGET_HOME/.acfs/version" && echo yes || echo no)" \
                --arg config_exists "$(test -f "$TARGET_HOME/.config/acfs/settings.toml" && echo yes || echo no)" \
                --arg binary_exists "$(test -f "$TARGET_HOME/.local/bin/acfs" && echo yes || echo no)" \
                "{result: \$result, change_count: \$change_count, version_exists: \$version_exists, config_exists: \$config_exists, binary_exists: \$binary_exists}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .change_count == "0"
        and .version_exists == "yes"
        and .config_exists == "yes"
        and .binary_exists == "yes"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean reinstall aborts when state relocation fails"
    else
        harness_fail "autofix_existing clean reinstall aborts when state relocation fails" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_restores_backup_after_artifact_removal_failure() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-restore-artifact-target"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        ACFS_STATE_DIR="$target_home/.acfs/autofix" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f remove_acfs_artifacts | sed '\''1s/remove_acfs_artifacts/original_remove_acfs_artifacts/'\'')"
            remove_acfs_artifacts() {
                original_remove_acfs_artifacts "$@" || return 1
                return 1
            }
            start_autofix_session >/dev/null 2>&1 || exit 1
            if clean_reinstall >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg version_exists "$(test -f "$TARGET_HOME/.acfs/version" && echo yes || echo no)" \
                --arg config_exists "$(test -f "$TARGET_HOME/.config/acfs/settings.toml" && echo yes || echo no)" \
                --arg binary_exists "$(test -f "$TARGET_HOME/.local/bin/acfs" && echo yes || echo no)" \
                --arg state_dir_exists "$(test -d "$TARGET_HOME/.acfs/autofix" && echo yes || echo no)" \
                --arg relocated_state_count "$(find "$TARGET_HOME" -maxdepth 1 -type d -name ".acfs-autofix-clean.*" | wc -l | tr -d " ")" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                --slurpfile undos "$ACFS_UNDOS_FILE" \
                "{result: \$result, version_exists: \$version_exists, config_exists: \$config_exists, binary_exists: \$binary_exists, state_dir_exists: \$state_dir_exists, relocated_state_count: \$relocated_state_count, changes: \$changes, undos: \$undos}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .version_exists == "yes"
        and .config_exists == "yes"
        and .binary_exists == "yes"
        and .state_dir_exists == "yes"
        and .relocated_state_count == "0"
        and (.changes | length == 0)
        and (.undos | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean reinstall restores backup after artifact removal failure"
    else
        harness_fail "autofix_existing clean reinstall restores backup after artifact removal failure" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_preserves_journal_when_artifact_recovery_fails() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-preserve-artifact-journal-target"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        ACFS_STATE_DIR="$target_home/.acfs/autofix" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f remove_acfs_artifacts | sed '\''1s/remove_acfs_artifacts/original_remove_acfs_artifacts/'\'')"
            remove_acfs_artifacts() {
                original_remove_acfs_artifacts "$@" || return 1
                return 1
            }
            autofix_existing_restore_installation_backup() { return 1; }
            start_autofix_session >/dev/null 2>&1 || exit 1
            if clean_reinstall >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg state_dir_exists "$(test -d "$TARGET_HOME/.acfs/autofix" && echo yes || echo no)" \
                --arg relocated_state_count "$(find "$TARGET_HOME" -maxdepth 1 -type d -name ".acfs-autofix-clean.*" | wc -l | tr -d " ")" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                --slurpfile undos "$ACFS_UNDOS_FILE" \
                "{result: \$result, state_dir_exists: \$state_dir_exists, relocated_state_count: \$relocated_state_count, changes: \$changes, undos: \$undos}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .state_dir_exists == "yes"
        and .relocated_state_count == "0"
        and (.changes | length > 0)
        and any(.changes[]; .description == "Clean reinstall - removed existing ACFS installation")
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean reinstall preserves journal when artifact recovery fails"
    else
        harness_fail "autofix_existing clean reinstall preserves journal when artifact recovery fails" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_recovery_preserves_preexisting_journal() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-preserve-journal-target"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        ACFS_STATE_DIR="$target_home/.acfs/autofix" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f remove_acfs_artifacts | sed '\''1s/remove_acfs_artifacts/original_remove_acfs_artifacts/'\'')"
            remove_acfs_artifacts() {
                original_remove_acfs_artifacts "$@" || return 1
                return 1
            }

            start_autofix_session >/dev/null 2>&1 || exit 1
            preexisting_change_id="$(record_change \
                "acfs" \
                "Preexisting change" \
                ":" \
                false \
                "info" \
                "[]" \
                "[]" \
                "[]")" || exit 1
            undo_change "$preexisting_change_id" true true >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true

            start_autofix_session >/dev/null 2>&1 || exit 1
            if clean_reinstall >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true

            jq -nc \
                --arg result "$result" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                --slurpfile undos "$ACFS_UNDOS_FILE" \
                "{result: \$result, changes: \$changes, undos: \$undos}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        (.changes[0].id) as $id
        | .result == "failure"
        and (.changes | length == 1)
        and (.changes[0].description == "Preexisting change")
        and (.undos | length == 2)
        and (([.undos[].status] | sort) == ["applied", "pending"])
        and (([.undos[].undone] | unique) == [$id])
        and ((reduce .undos[] as $undo ({}; .[$undo.undone] = ($undo.status // "applied")) | .[$id]) == "applied")
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean reinstall recovery preserves preexisting journal"
    else
        harness_fail "autofix_existing clean reinstall recovery preserves preexisting journal" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_drop_changes_since_restores_original_journals_on_late_replace_failure() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-drop-journal-target"
    mkdir -p "$target_home/.acfs/autofix"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$target_home/.acfs/autofix" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"

            start_autofix_session >/dev/null 2>&1 || exit 1
            record_change "acfs" "Keep change" ":" false "info" "[]" "[]" "[]" > "$ACFS_STATE_DIR/keep.id" || exit 1
            record_change "acfs" "Drop change" ":" false "info" "[]" "[]" "[]" > "$ACFS_STATE_DIR/drop.id" || exit 1
            keep_id="$(cat "$ACFS_STATE_DIR/keep.id")"
            drop_id="$(cat "$ACFS_STATE_DIR/drop.id")"
            undo_change "$drop_id" true true >/dev/null 2>&1 || exit 1

            before_changes="$(jq -sc . "$ACFS_CHANGES_FILE")"
            before_undos="$(jq -sc . "$ACFS_UNDOS_FILE")"
            before_order="$(printf "%s\n" "${ACFS_CHANGE_ORDER[@]}" | awk "NF" | jq -R . | jq -sc .)"

            real_mv="$(command -v mv)"
            mv() {
                local dest="${@: -1}"
                if [[ "$dest" == "$ACFS_UNDOS_FILE" ]]; then
                    return 1
                fi
                "$real_mv" "$@"
            }

            if autofix_existing_drop_changes_since 1 >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi

            after_changes="$(jq -sc . "$ACFS_CHANGES_FILE")"
            after_undos="$(jq -sc . "$ACFS_UNDOS_FILE")"
            after_order="$(printf "%s\n" "${ACFS_CHANGE_ORDER[@]}" | awk "NF" | jq -R . | jq -sc .)"
            end_autofix_session >/dev/null 2>&1 || true

            jq -nc \
                --arg result "$result" \
                --argjson before_changes "$before_changes" \
                --argjson after_changes "$after_changes" \
                --argjson before_undos "$before_undos" \
                --argjson after_undos "$after_undos" \
                --argjson before_order "$before_order" \
                --argjson after_order "$after_order" \
                "{result: \$result, before_changes: \$before_changes, after_changes: \$after_changes, before_undos: \$before_undos, after_undos: \$after_undos, before_order: \$before_order, after_order: \$after_order}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and (.before_changes == .after_changes)
        and (.before_undos == .after_undos)
        and (.before_order == .after_order)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing drop_changes_since restores original journals on late replace failure"
    else
        harness_fail "autofix_existing drop_changes_since restores original journals on late replace failure" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_backup_uses_unique_dir_when_timestamp_collides() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-backup-collision-target"
    local fake_bin="$TEST_HOME/fake-bin"
    local fixed_stamp="20260415_000000"
    local stale_backup_dir="$target_home/.acfs-backup-$fixed_stamp"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin" "$fake_bin" "$stale_backup_dir"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"
    printf 'stale\n' > "$stale_backup_dir/stale-marker"

    cat > "$fake_bin/date" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "+%Y%m%d_%H%M%S" ]]; then
    printf '20260415_000000\n'
    exit 0
fi
if [[ "${1:-}" == "-Iseconds" ]]; then
    printf '2026-04-15T00:00:00+00:00\n'
    exit 0
fi
exec /bin/date "$@"
EOF
    chmod +x "$fake_bin/date"

    local output=""
    output=$(PATH="$fake_bin:$PATH" HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            backup_dir=$(create_installation_backup) || exit 1
            jq -nc \
                --arg backup_dir "$backup_dir" \
                --arg stale_exists "$(test -f "$2/stale-marker" && echo yes || echo no)" \
                --arg stale_reused "$(if [[ "$backup_dir" == "$2" ]]; then echo yes; else echo no; fi)" \
                --arg manifest_exists "$(test -f "$backup_dir/manifest.json" && echo yes || echo no)" \
                "{backup_dir: \$backup_dir, stale_exists: \$stale_exists, stale_reused: \$stale_reused, manifest_exists: \$manifest_exists}"
        ' _ "$AUTOFIX_EXISTING_SH" "$stale_backup_dir" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .stale_exists == "yes"
        and .stale_reused == "no"
        and .manifest_exists == "yes"
        and (.backup_dir | startswith("'"$target_home"'/.acfs-backup-20260415_000000"))
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing backup uses unique dir when timestamp collides"
    else
        harness_fail "autofix_existing backup uses unique dir when timestamp collides" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_backup_avoids_broken_symlink_collision() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-backup-broken-symlink-target"
    local fake_bin="$TEST_HOME/fake-bin"
    local fixed_stamp="20260415_000001"
    local stale_backup_dir="$target_home/.acfs-backup-$fixed_stamp"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin" "$fake_bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"
    ln -s "$target_home/missing-backup-dir" "$stale_backup_dir"

    cat > "$fake_bin/date" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "+%Y%m%d_%H%M%S" ]]; then
    printf '20260415_000001\n'
    exit 0
fi
if [[ "${1:-}" == "-Iseconds" ]]; then
    printf '2026-04-15T00:00:01+00:00\n'
    exit 0
fi
exec /bin/date "$@"
EOF
    chmod +x "$fake_bin/date"

    local output=""
    output=$(PATH="$fake_bin:$PATH" HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            backup_dir=$(create_installation_backup) || exit 1
            jq -nc \
                --arg backup_dir "$backup_dir" \
                --arg stale_is_symlink "$(test -L "$2" && echo yes || echo no)" \
                --arg stale_reused "$(if [[ "$backup_dir" == "$2" ]]; then echo yes; else echo no; fi)" \
                --arg manifest_exists "$(test -f "$backup_dir/manifest.json" && echo yes || echo no)" \
                "{backup_dir: \$backup_dir, stale_is_symlink: \$stale_is_symlink, stale_reused: \$stale_reused, manifest_exists: \$manifest_exists}"
        ' _ "$AUTOFIX_EXISTING_SH" "$stale_backup_dir" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .stale_is_symlink == "yes"
        and .stale_reused == "no"
        and .manifest_exists == "yes"
        and (.backup_dir | startswith("'"$target_home"'/.acfs-backup-20260415_000001"))
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing backup avoids broken symlink collision"
    else
        harness_fail "autofix_existing backup avoids broken symlink collision" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_backup_fsyncs_manifest_and_parent_dir() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-backup-fsync-target"
    local fsync_log="$TEST_HOME/fsync.log"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            FSYNC_LOG_PATH="$2"
            fsync_file() { printf "file:%s\n" "$1" >> "$FSYNC_LOG_PATH"; return 0; }
            fsync_directory() { printf "dir:%s\n" "$1" >> "$FSYNC_LOG_PATH"; return 0; }
            backup_dir=$(create_installation_backup) || exit 1
            manifest="$backup_dir/manifest.json"
            artifact_backup=$(jq -r --arg original "$TARGET_HOME/.config/acfs" \
                ".backed_up_items[] | select(.original == \$original) | .backup" \
                "$manifest")
            jq -nc \
                --arg parent_synced "$(grep -Fx "dir:$(dirname "$backup_dir")" "$FSYNC_LOG_PATH" >/dev/null 2>&1 && echo yes || echo no)" \
                --arg artifact_synced "$(grep -Fx "dir:$artifact_backup" "$FSYNC_LOG_PATH" >/dev/null 2>&1 && echo yes || echo no)" \
                --arg manifest_synced "$(grep -Fx "file:$manifest" "$FSYNC_LOG_PATH" >/dev/null 2>&1 && echo yes || echo no)" \
                "{parent_synced: \$parent_synced, artifact_synced: \$artifact_synced, manifest_synced: \$manifest_synced}"
        ' _ "$AUTOFIX_EXISTING_SH" "$fsync_log" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .parent_synced == "yes"
        and .artifact_synced == "yes"
        and .manifest_synced == "yes"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing backup fsyncs manifest and parent dir"
    else
        harness_fail "autofix_existing backup fsyncs manifest and parent dir" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_restore_from_backup_fsyncs_restored_path() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-restore-sync-target"
    mkdir -p "$target_home/backups"
    printf 'old\n' > "$target_home/config.toml"
    printf 'restored\n' > "$target_home/backups/config.toml.backup"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            fsync_log="$TARGET_HOME/fsync.log"
            autofix_sync_backup_path() {
                printf "%s\n" "$1" >> "$fsync_log"
                return 0
            }
            # A complete backup record (path_type + checksum) inside an
            # explicit trusted backup root, as the restore contract requires.
            backup_json=$(jq -cn \
                --arg original "$TARGET_HOME/config.toml" \
                --arg backup "$TARGET_HOME/backups/config.toml.backup" \
                --arg checksum "$(calculate_backup_checksum "$TARGET_HOME/backups/config.toml.backup")" \
                "{original: \$original, backup: \$backup, path_type: \"file\", checksum: \$checksum}")
            if autofix_existing_restore_from_backup "$backup_json" "$TARGET_HOME/config.toml" "$TARGET_HOME/backups" >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            jq -nc \
                --arg result "$result" \
                --arg contents "$(cat "$TARGET_HOME/config.toml" 2>/dev/null || true)" \
                --arg fsync_log "$(cat "$fsync_log" 2>/dev/null || true)" \
                "{result: \$result, contents: \$contents, fsync_log: \$fsync_log}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "success"
        and .contents == "restored"
        and (.fsync_log | contains("/config.toml"))
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing restore from backup fsyncs restored path"
    else
        harness_fail "autofix_existing restore from backup fsyncs restored path" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_backup_cleans_partial_dir_after_copy_failure() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-backup-copy-fail-target"
    local fsync_log="$TEST_HOME/fsync.log"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            FSYNC_LOG_PATH="$2"
            cp() {
                local last="${@: -1}"
                if [[ "$last" == "$TARGET_HOME/.acfs-backup-"* ]]; then
                    mkdir -p "$last"
                    return 1
                fi
                command cp "$@"
            }
            fsync_directory() { printf "dir:%s\n" "$1" >> "$FSYNC_LOG_PATH"; return 0; }
            if create_installation_backup >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            jq -nc \
                --arg result "$result" \
                --arg leftover_count "$(find "$TARGET_HOME" -maxdepth 1 -type d -name ".acfs-backup-*" | wc -l | tr -d " ")" \
                --arg parent_synced "$(grep -Fx "dir:$TARGET_HOME" "$FSYNC_LOG_PATH" >/dev/null 2>&1 && echo yes || echo no)" \
                "{result: \$result, leftover_count: \$leftover_count, parent_synced: \$parent_synced}"
        ' _ "$AUTOFIX_EXISTING_SH" "$fsync_log" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .leftover_count == "0"
        and .parent_synced == "yes"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing backup cleans partial dir after copy failure"
    else
        harness_fail "autofix_existing backup cleans partial dir after copy failure" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_artifacts_include_global_wrapper() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-artifacts-target"
    mkdir -p "$target_home"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            autofix_existing_artifacts | jq -R . | jq -s .
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        index("/usr/local/bin/acfs") != null
        and index("'"$target_home"'/.acfs") != null
        and index("'"$target_home"'/.local/bin/acfs") != null
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing artifacts include global wrapper"
    else
        harness_fail "autofix_existing artifacts include global wrapper" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_backup_preserves_symlink_artifacts() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-symlink-backup-target"
    mkdir -p "$target_home/.acfs/bin" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf '#!/usr/bin/env bash\n' > "$target_home/.acfs/bin/acfs-real"
    chmod +x "$target_home/.acfs/bin/acfs-real"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    ln -s "$target_home/.acfs/bin/acfs-real" "$target_home/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            backup_dir=$(create_installation_backup) || exit 1
            original="$TARGET_HOME/.local/bin/acfs"
            backup_path=$(jq -r --arg original "$original" \
                ".backed_up_items[] | select(.original == \$original) | .backup" \
                "$backup_dir/manifest.json")
            path_type=$(jq -r --arg original "$original" \
                ".backed_up_items[] | select(.original == \$original) | .path_type" \
                "$backup_dir/manifest.json")
            jq -nc \
                --arg path_type "$path_type" \
                --arg is_symlink "$(test -L "$backup_path" && echo yes || echo no)" \
                "{path_type: \$path_type, is_symlink: \$is_symlink}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .path_type == "symlink"
        and .is_symlink == "yes"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing backup preserves symlink artifacts"
    else
        harness_fail "autofix_existing backup preserves symlink artifacts" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_handles_broken_symlink_artifacts() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-broken-symlink-target"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    ln -s "$target_home/.acfs/bin/missing-acfs" "$target_home/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            markers=$(detect_existing_acfs | tr " " "\n" | jq -R . | jq -s .)
            if remove_acfs_artifacts >/dev/null 2>&1; then
                remove_result="success"
            else
                remove_result="failure"
            fi
            jq -nc \
                --argjson markers "$markers" \
                --arg remove_result "$remove_result" \
                --arg symlink_exists "$(test -L "$TARGET_HOME/.local/bin/acfs" && echo yes || echo no)" \
                "{markers: \$markers, remove_result: \$remove_result, symlink_exists: \$symlink_exists}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        (.markers | index("'"$target_home"'/.local/bin/acfs")) != null
        and .remove_result == "success"
        and .symlink_exists == "no"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing handles broken symlink artifacts"
    else
        harness_fail "autofix_existing handles broken symlink artifacts" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_shell_configs_records_changes() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-shell-target"
    mkdir -p "$target_home"
    cat > "$target_home/.zshrc" <<'EOF'
# shell config
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_me=1
EOF

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            clean_shell_configs >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg file_contents "$(cat "$TARGET_HOME/.zshrc")" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                "{file_contents: \$file_contents, changes: \$changes}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        (.file_contents | contains("keep_me=1"))
        and (.file_contents | contains(".acfs") | not)
        and (.changes | length == 1)
        and (.changes[0].description | contains("Cleaned ACFS entries from"))
        and (.changes[0].reversible == true)
        and (.changes[0].backups | length == 1)
        and (.changes[0].backups[0].backup != null)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean shell configs records changes"
    else
        harness_fail "autofix_existing clean shell configs records changes" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_shell_configs_preserves_symlinked_config() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-shell-symlink-target"
    local dotfiles_home="$TEST_HOME/dotfiles"
    local real_config="$dotfiles_home/zshrc"
    mkdir -p "$target_home" "$dotfiles_home"
    cat > "$real_config" <<'EOF'
# shell config
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_me=1
EOF
    ln -s "$real_config" "$target_home/.zshrc"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            clean_shell_configs >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg symlink_exists "$(test -L "$TARGET_HOME/.zshrc" && echo yes || echo no)" \
                --arg symlink_target "$(readlink "$TARGET_HOME/.zshrc" 2>/dev/null || true)" \
                --arg file_contents "$(cat "$2")" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                "{symlink_exists: \$symlink_exists, symlink_target: \$symlink_target, file_contents: \$file_contents, changes: \$changes}"
        ' _ "$AUTOFIX_EXISTING_SH" "$real_config" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .symlink_exists == "yes"
        and .symlink_target == "'"$real_config"'"
        and (.file_contents | contains("keep_me=1"))
        and (.file_contents | contains(".acfs") | not)
        and (.changes | length == 1)
        and any(.changes[0].files_affected[]; . == "'"$target_home"'/.zshrc")
        and any(.changes[0].files_affected[]; . == "'"$real_config"'")
        and (.changes[0].backups | length == 1)
        and (.changes[0].backups[0].original == "'"$real_config"'")
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean shell configs preserve symlinked config"
    else
        harness_fail "autofix_existing clean shell configs preserve symlinked config" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_shell_configs_preserves_owner_before_move() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-shell-owner-target"
    local fake_bin="$TEST_HOME/fake-bin"
    local chown_log="$TEST_HOME/chown.log"
    mkdir -p "$target_home" "$fake_bin"
    cat > "$target_home/.zshrc" <<'EOF'
# shell config
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_me=1
EOF

    cat > "$fake_bin/stat" <<EOF
#!/usr/bin/env bash
fmt="\$2"
path="\$3"
if [[ "\$fmt" == "%u:%g" ]]; then
    if [[ "\$path" == "$target_home/.zshrc" ]]; then
        printf '2001:3002\\n'
        exit 0
    fi
    if [[ "\$path" == "$target_home"/.acfs-clean.* ]]; then
        printf '1000:1000\\n'
        exit 0
    fi
fi
exec /usr/bin/stat "\$@"
EOF
    chmod +x "$fake_bin/stat"

    cat > "$fake_bin/chown" <<EOF
#!/usr/bin/env bash
printf '%s\\n' "\$*" > "$chown_log"
exit 0
EOF
    chmod +x "$fake_bin/chown"

    local output=""
    output=$(PATH="$fake_bin:$PATH" HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            clean_shell_configs >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg chown_args "$(cat "$2")" \
                --arg file_contents "$(cat "$TARGET_HOME/.zshrc")" \
                "{chown_args: \$chown_args, file_contents: \$file_contents}"
        ' _ "$AUTOFIX_EXISTING_SH" "$chown_log" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        (.chown_args | startswith("2001:3002 "))
        and (.chown_args | contains(".acfs-clean."))
        and (.file_contents | contains("keep_me=1"))
        and (.file_contents | contains(".acfs") | not)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean shell configs preserves owner before move"
    else
        harness_fail "autofix_existing clean shell configs preserves owner before move" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_shell_configs_restores_file_when_recording_fails() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-shell-record-fail-target"
    mkdir -p "$target_home"
    cat > "$target_home/.zshrc" <<'EOF'
# shell config
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_me=1
EOF

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            record_change() { return 1; }
            if clean_shell_configs >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg file_contents "$(cat "$TARGET_HOME/.zshrc")" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                "{result: \$result, file_contents: \$file_contents, changes: \$changes}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and (.file_contents == "# shell config\n# ACFS PATH\nsource ~/.acfs/zsh/acfs.zshrc\nkeep_me=1")
        and (.changes | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean shell configs restores file when recording fails"
    else
        harness_fail "autofix_existing clean shell configs restores file when recording fails" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_update_path_entries_restores_file_when_recording_fails() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-path-record-fail-target"
    mkdir -p "$target_home"
    cat > "$target_home/.zshrc" <<'EOF'
# shell config
export PATH="$HOME/bin:$PATH"
EOF

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            record_change() { return 1; }
            if update_path_entries >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            jq -nc \
                --arg result "$result" \
                --arg file_contents "$(cat "$TARGET_HOME/.zshrc")" \
                "{result: \$result, file_contents: \$file_contents}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and (.file_contents == "# shell config\nexport PATH=\"$HOME/bin:$PATH\"")
        and (.file_contents | contains("# ACFS PATH") | not)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing update_path_entries restores file when recording fails"
    else
        harness_fail "autofix_existing update_path_entries restores file when recording fails" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_update_path_entries_restores_symlink_target_when_recording_fails() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-path-symlink-record-fail-target"
    local dotfiles_home="$TEST_HOME/dotfiles"
    local real_config="$dotfiles_home/zshrc"
    mkdir -p "$target_home" "$dotfiles_home"
    cat > "$real_config" <<'EOF'
# shell config
export PATH="$HOME/bin:$PATH"
EOF
    ln -s "$real_config" "$target_home/.zshrc"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            record_change() { return 1; }
            if update_path_entries >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            jq -nc \
                --arg result "$result" \
                --arg symlink_exists "$(test -L "$TARGET_HOME/.zshrc" && echo yes || echo no)" \
                --arg symlink_target "$(readlink "$TARGET_HOME/.zshrc" 2>/dev/null || true)" \
                --arg file_contents "$(cat "$2")" \
                "{result: \$result, symlink_exists: \$symlink_exists, symlink_target: \$symlink_target, file_contents: \$file_contents}"
        ' _ "$AUTOFIX_EXISTING_SH" "$real_config" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .symlink_exists == "yes"
        and .symlink_target == "'"$real_config"'"
        and (.file_contents == "# shell config\nexport PATH=\"$HOME/bin:$PATH\"")
        and (.file_contents | contains("# ACFS PATH") | not)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing update path entries restore symlink target on journaling failure"
    else
        harness_fail "autofix_existing update path entries restore symlink target on journaling failure" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_update_path_entries_repairs_legacy_acfs_marker_missing_atuin() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-path-stale-marker-target"
    mkdir -p "$target_home"
    cat > "$target_home/.zshrc" <<'EOF'
# shell config
# ACFS PATH
export PATH="$HOME/.local/bin:$PATH" # ACFS
EOF

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            update_path_entries >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg file_contents "$(cat "$TARGET_HOME/.zshrc")" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                "{file_contents: \$file_contents, changes: \$changes}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        (.file_contents | contains(".atuin/bin"))
        and (.file_contents | contains(".cargo/bin"))
        and (.file_contents | contains("# ACFS PATH"))
        and (.changes | length == 1)
        and (.changes[0].description == "Added PATH entry to '"$target_home"'/.zshrc")
        and (.changes[0].backups | length == 1)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing update_path_entries repairs stale ACFS marker missing Atuin"
    else
        harness_fail "autofix_existing update_path_entries repairs stale ACFS marker missing Atuin" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_update_path_entries_repairs_zprofile_and_ignores_commented_atuin() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-path-zprofile-target"
    mkdir -p "$target_home"
    cat > "$target_home/.zprofile" <<'EOF'
# .atuin/bin appears in this comment but not in the active PATH
# export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
EOF

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            update_path_entries >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg file_contents "$(cat "$TARGET_HOME/.zprofile")" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                "{file_contents: \$file_contents, changes: \$changes}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        (.file_contents | contains("# .atuin/bin appears in this comment"))
        and (.file_contents | contains("# export PATH=\"$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH\""))
        and (.file_contents | contains("export PATH=\"$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$PATH\" # ACFS"))
        and (.changes | length == 1)
        and (.changes[0].description == "Added PATH entry to '"$target_home"'/.zprofile")
        and (.changes[0].backups | length == 1)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing update_path_entries repairs zprofile and ignores commented Atuin"
    else
        harness_fail "autofix_existing update_path_entries repairs zprofile and ignores commented Atuin" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_legacy_config_migration_undo_handles_quoted_paths() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-quote-target-'legacy"
    mkdir -p "$target_home/.acfs"
    printf 'legacy-config\n' > "$target_home/.acfs_config"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            run_migrations "0.9.0" "1.0.0" >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            if acfs_undo_command --all >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            jq -nc \
                --arg result "$result" \
                --arg legacy_exists "$(test -f "$TARGET_HOME/.acfs_config" && echo yes || echo no)" \
                --arg settings_exists "$(test -f "$TARGET_HOME/.acfs/config/settings.toml" && echo yes || echo no)" \
                --arg legacy_contents "$(cat "$TARGET_HOME/.acfs_config" 2>/dev/null || true)" \
                "{result: \$result, legacy_exists: \$legacy_exists, settings_exists: \$settings_exists, legacy_contents: \$legacy_contents}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "success"
        and .legacy_exists == "yes"
        and .settings_exists == "no"
        and .legacy_contents == "legacy-config"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing legacy config migration undo handles quoted paths"
    else
        harness_fail "autofix_existing legacy config migration undo handles quoted paths" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_legacy_config_migration_undo_cleans_created_dirs() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-undo-clean-target"
    local state_dir="$TEST_HOME/autofix-state"
    mkdir -p "$target_home"
    printf 'legacy-config\n' > "$target_home/.acfs_config"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$state_dir" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            run_migrations "0.9.0" "1.0.0" >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            if acfs_undo_command --all >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            jq -nc \
                --arg result "$result" \
                --arg legacy_exists "$(test -f "$TARGET_HOME/.acfs_config" && echo yes || echo no)" \
                --arg settings_exists "$(test -f "$TARGET_HOME/.acfs/config/settings.toml" && echo yes || echo no)" \
                --arg acfs_home_exists "$(test -d "$TARGET_HOME/.acfs" && echo yes || echo no)" \
                --arg config_dir_exists "$(test -d "$TARGET_HOME/.acfs/config" && echo yes || echo no)" \
                --arg local_dir_exists "$(test -d "$TARGET_HOME/.local" && echo yes || echo no)" \
                --arg local_bin_exists "$(test -d "$TARGET_HOME/.local/bin" && echo yes || echo no)" \
                --arg legacy_contents "$(cat "$TARGET_HOME/.acfs_config" 2>/dev/null || true)" \
                "{result: \$result, legacy_exists: \$legacy_exists, settings_exists: \$settings_exists, acfs_home_exists: \$acfs_home_exists, config_dir_exists: \$config_dir_exists, local_dir_exists: \$local_dir_exists, local_bin_exists: \$local_bin_exists, legacy_contents: \$legacy_contents}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "success"
        and .legacy_exists == "yes"
        and .settings_exists == "no"
        and .acfs_home_exists == "no"
        and .config_dir_exists == "no"
        and .local_dir_exists == "no"
        and .local_bin_exists == "no"
        and .legacy_contents == "legacy-config"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing legacy config migration undo cleans created dirs"
    else
        harness_fail "autofix_existing legacy config migration undo cleans created dirs" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_legacy_json_migration_undo_handles_quoted_paths() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-quote-target-'json"
    mkdir -p "$target_home/.acfs"
    printf '{\"legacy\":true}\n' > "$target_home/.acfs/config.json"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            run_migrations "0.9.0" "1.0.0" >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            if acfs_undo_command --all >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            jq -nc \
                --arg result "$result" \
                --arg json_exists "$(test -f "$TARGET_HOME/.acfs/config.json" && echo yes || echo no)" \
                --arg migrated_exists "$(test -f "$TARGET_HOME/.acfs/config.json.migrated" && echo yes || echo no)" \
                --arg json_contents "$(cat "$TARGET_HOME/.acfs/config.json" 2>/dev/null || true)" \
                "{result: \$result, json_exists: \$json_exists, migrated_exists: \$migrated_exists, json_contents: \$json_contents}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "success"
        and .json_exists == "yes"
        and .migrated_exists == "no"
        and .json_contents == "{\"legacy\":true}"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing legacy json migration undo handles quoted paths"
    else
        harness_fail "autofix_existing legacy json migration undo handles quoted paths" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_legacy_config_migration_record_failure_cleans_created_dirs() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-migration-clean-target"
    local state_dir="$TEST_HOME/autofix-state"
    mkdir -p "$target_home"
    printf 'legacy-config\n' > "$target_home/.acfs_config"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$state_dir" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            record_change() { return 1; }
            if run_migrations "0.9.0" "1.0.0" >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg legacy_exists "$(test -f "$TARGET_HOME/.acfs_config" && echo yes || echo no)" \
                --arg acfs_home_exists "$(test -d "$TARGET_HOME/.acfs" && echo yes || echo no)" \
                --arg config_dir_exists "$(test -d "$TARGET_HOME/.acfs/config" && echo yes || echo no)" \
                "{result: \$result, legacy_exists: \$legacy_exists, acfs_home_exists: \$acfs_home_exists, config_dir_exists: \$config_dir_exists}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .legacy_exists == "yes"
        and .acfs_home_exists == "no"
        and .config_dir_exists == "no"
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing legacy config migration failure cleans created dirs"
    else
        harness_fail "autofix_existing legacy config migration failure cleans created dirs" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_run_migrations_rolls_back_earlier_steps_on_late_failure() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-migration-rollback-target"
    local state_dir="$TEST_HOME/autofix-state"
    mkdir -p "$target_home/.acfs"
    printf 'legacy-config\n' > "$target_home/.acfs_config"
    printf '{"legacy":true}\n' > "$target_home/.acfs/config.json"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$state_dir" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f record_change | sed "1s/^record_change/original_record_change/")"
            start_autofix_session >/dev/null 2>&1 || exit 1
            record_attempt=0
            record_change() {
                record_attempt=$((record_attempt + 1))
                if [[ $record_attempt -eq 3 ]]; then
                    return 1
                fi
                original_record_change "$@"
            }
            if run_migrations "0.9.0" "1.0.0" >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg legacy_exists "$(test -f "$TARGET_HOME/.acfs_config" && echo yes || echo no)" \
                --arg settings_exists "$(test -f "$TARGET_HOME/.acfs/config/settings.toml" && echo yes || echo no)" \
                --arg acfs_home_exists "$(test -d "$TARGET_HOME/.acfs" && echo yes || echo no)" \
                --arg config_dir_exists "$(test -d "$TARGET_HOME/.acfs/config" && echo yes || echo no)" \
                --arg json_exists "$(test -f "$TARGET_HOME/.acfs/config.json" && echo yes || echo no)" \
                --arg migrated_exists "$(test -f "$TARGET_HOME/.acfs/config.json.migrated" && echo yes || echo no)" \
                --arg local_dir_exists "$(test -d "$TARGET_HOME/.local" && echo yes || echo no)" \
                --arg local_bin_exists "$(test -d "$TARGET_HOME/.local/bin" && echo yes || echo no)" \
                --arg legacy_contents "$(cat "$TARGET_HOME/.acfs_config" 2>/dev/null || true)" \
                --arg json_contents "$(cat "$TARGET_HOME/.acfs/config.json" 2>/dev/null || true)" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                --slurpfile undos "$ACFS_UNDOS_FILE" \
                "{result: \$result, legacy_exists: \$legacy_exists, settings_exists: \$settings_exists, acfs_home_exists: \$acfs_home_exists, config_dir_exists: \$config_dir_exists, json_exists: \$json_exists, migrated_exists: \$migrated_exists, local_dir_exists: \$local_dir_exists, local_bin_exists: \$local_bin_exists, legacy_contents: \$legacy_contents, json_contents: \$json_contents, changes: \$changes, undos: \$undos}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .legacy_exists == "yes"
        and .settings_exists == "no"
        and .acfs_home_exists == "yes"
        and .config_dir_exists == "no"
        and .json_exists == "yes"
        and .migrated_exists == "no"
        and .local_dir_exists == "no"
        and .local_bin_exists == "no"
        and .legacy_contents == "legacy-config"
        and .json_contents == "{\"legacy\":true}"
        and (.changes | length == 0)
        and (.undos | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing run migrations rolls back earlier steps on late failure"
    else
        harness_fail "autofix_existing run migrations rolls back earlier steps on late failure" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_upgrade_journal_names_what_happened() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-upgrade-journal-target"
    mkdir -p "$target_home/.acfs"
    printf '1.0.0\n' > "$target_home/.acfs/version"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            upgrade_existing_installation "1.0.0" "1.1.0" >/dev/null 2>&1 || exit 1
            upgrade_existing_installation "1.1.0" "1.1.0" >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            jq -s "[.[] | select(.category == \"acfs\") | .description]" "$ACFS_CHANGES_FILE"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        map(select(startswith("Upgraded") or startswith("Installed")))
        == ["Upgraded ACFS from 1.0.0 to 1.1.0", "Installed ACFS 1.1.0 again"]
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing upgrade journal names what happened"
    else
        harness_fail "autofix_existing upgrade journal names what happened" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_upgrade_restores_version_when_path_repair_fails() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-upgrade-path-fail-target"
    mkdir -p "$target_home/.acfs"
    printf '1.0.0\n' > "$target_home/.acfs/version"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            update_path_entries() { return 1; }
            if upgrade_existing_installation "1.0.0" "1.1.0" >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg version_contents "$(cat "$TARGET_HOME/.acfs/version" 2>/dev/null || true)" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                "{result: \$result, version_contents: \$version_contents, changes: \$changes}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .version_contents == "1.0.0"
        and (.changes | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing upgrade restores version when path repair fails"
    else
        harness_fail "autofix_existing upgrade restores version when path repair fails" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_upgrade_recovers_path_failure_under_errexit() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-upgrade-errexit-target"
    local exit_code=0
    mkdir -p "$target_home/.acfs"
    printf '1.0.0\n' > "$target_home/.acfs/version"
    cat > "$target_home/.zshrc" <<'EOF'
# shell config
export PATH="$HOME/bin:$PATH"
EOF

    HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        /bin/bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            record_change() { return 1; }
            set -e
            upgrade_existing_installation "1.0.0" "1.1.0" >/dev/null 2>&1
        ' _ "$AUTOFIX_EXISTING_SH" || exit_code=$?

    local version_contents=""
    local shell_contents=""
    version_contents="$(cat "$target_home/.acfs/version" 2>/dev/null || true)"
    shell_contents="$(cat "$target_home/.zshrc" 2>/dev/null || true)"
    if [[ "$exit_code" -ne 0 ]] \
        && [[ "$version_contents" == "1.0.0" ]] \
        && [[ "$shell_contents" == $'# shell config\nexport PATH="$HOME/bin:$PATH"' ]]; then
        harness_pass "autofix_existing upgrade recovers PATH failure under errexit"
    else
        harness_fail "autofix_existing upgrade recovers PATH failure under errexit" \
            "exit=$exit_code version=$version_contents shell=$shell_contents"
    fi

    cleanup_mock_env
}

test_autofix_existing_upgrade_preserves_journal_when_path_recovery_is_incomplete() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-upgrade-path-incomplete-target"
    local state_dir="$TEST_HOME/autofix-state"
    mkdir -p "$target_home/.acfs"
    printf '0.9.0\n' > "$target_home/.acfs/version"
    printf 'legacy-config\n' > "$target_home/.acfs_config"
    printf '# shell config\n' > "$target_home/.bashrc"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$state_dir" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f record_change | sed '\''1s/record_change/original_record_change/'\'')"
            eval "$(declare -f autofix_existing_restore_from_backup | sed '\''1s/autofix_existing_restore_from_backup/original_autofix_existing_restore_from_backup/'\'')"
            record_change() {
                if [[ "${2:-}" == "Added PATH entry to $TARGET_HOME/.bashrc" ]]; then
                    return 1
                fi
                original_record_change "$@"
            }
            autofix_existing_restore_from_backup() {
                if [[ "${2:-}" == "$TARGET_HOME/.bashrc" ]]; then
                    return 1
                fi
                original_autofix_existing_restore_from_backup "$@"
            }
            start_autofix_session >/dev/null 2>&1 || exit 1
            if upgrade_existing_installation "0.9.0" "1.1.0" >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg legacy_exists "$(test -f "$TARGET_HOME/.acfs_config" && echo yes || echo no)" \
                --arg settings_exists "$(test -f "$TARGET_HOME/.acfs/config/settings.toml" && echo yes || echo no)" \
                --arg version_contents "$(cat "$TARGET_HOME/.acfs/version" 2>/dev/null || true)" \
                --arg bashrc_contents "$(cat "$TARGET_HOME/.bashrc" 2>/dev/null || true)" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                --slurpfile undos "$ACFS_UNDOS_FILE" \
                "{result: \$result, legacy_exists: \$legacy_exists, settings_exists: \$settings_exists, version_contents: \$version_contents, bashrc_contents: \$bashrc_contents, changes: \$changes, undos: \$undos}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .legacy_exists == "yes"
        and .settings_exists == "no"
        and .version_contents == "0.9.0"
        and (.bashrc_contents | contains("# ACFS PATH"))
        and (.changes | length == 2)
        and any(.changes[]; .description == "Migrated legacy config file to new location")
        and any(.changes[]; .description == "Created ~/.local/bin directory for ACFS PATH support")
        and (.undos | length > 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing upgrade preserves journal when path recovery is incomplete"
    else
        harness_fail "autofix_existing upgrade preserves journal when path recovery is incomplete" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_upgrade_write_failure_cleans_new_acfs_home() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-upgrade-write-fail-target"
    local state_dir="$TEST_HOME/autofix-state"
    mkdir -p "$target_home"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$state_dir" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            printf() {
                if [[ "${1:-}" == "%s\n" && "${2:-}" == "1.1.0" ]]; then
                    builtin printf "$@"
                    return 1
                fi
                builtin printf "$@"
            }
            if upgrade_existing_installation "1.0.0" "1.1.0" >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg acfs_home_exists "$(test -d "$TARGET_HOME/.acfs" && echo yes || echo no)" \
                --arg version_exists "$(test -e "$TARGET_HOME/.acfs/version" && echo yes || echo no)" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                "{result: \$result, acfs_home_exists: \$acfs_home_exists, version_exists: \$version_exists, changes: \$changes}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .acfs_home_exists == "no"
        and .version_exists == "no"
        and (.changes | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing upgrade write failure cleans new acfs home"
    else
        harness_fail "autofix_existing upgrade write failure cleans new acfs home" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_upgrade_version_backup_failure_rolls_back_migrations() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-upgrade-version-backup-fail-target"
    local state_dir="$TEST_HOME/autofix-state"
    mkdir -p "$target_home/.acfs"
    printf '0.9.0\n' > "$target_home/.acfs/version"
    printf 'legacy-config\n' > "$target_home/.acfs_config"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$state_dir" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f create_backup | sed '\''1s/^create_backup/original_create_backup/'\'')"
            create_backup() {
                if [[ "${1:-}" == "$TARGET_HOME/.acfs/version" ]]; then
                    return 1
                fi
                original_create_backup "$@"
            }
            start_autofix_session >/dev/null 2>&1 || exit 1
            if upgrade_existing_installation "0.9.0" "1.1.0" >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg legacy_exists "$(test -f "$TARGET_HOME/.acfs_config" && echo yes || echo no)" \
                --arg settings_exists "$(test -f "$TARGET_HOME/.acfs/config/settings.toml" && echo yes || echo no)" \
                --arg local_dir_exists "$(test -d "$TARGET_HOME/.local" && echo yes || echo no)" \
                --arg local_bin_exists "$(test -d "$TARGET_HOME/.local/bin" && echo yes || echo no)" \
                --arg version_contents "$(cat "$TARGET_HOME/.acfs/version" 2>/dev/null || true)" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                --slurpfile undos "$ACFS_UNDOS_FILE" \
                "{result: \$result, legacy_exists: \$legacy_exists, settings_exists: \$settings_exists, local_dir_exists: \$local_dir_exists, local_bin_exists: \$local_bin_exists, version_contents: \$version_contents, changes: \$changes, undos: \$undos}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .legacy_exists == "yes"
        and .settings_exists == "no"
        and .local_dir_exists == "no"
        and .local_bin_exists == "no"
        and .version_contents == "0.9.0"
        and (.changes | length == 0)
        and (.undos | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing upgrade version backup failure rolls back migrations"
    else
        harness_fail "autofix_existing upgrade version backup failure rolls back migrations" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_upgrade_record_failure_rolls_back_migrations_and_path_updates() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-upgrade-rollback-target"
    local state_dir="$TEST_HOME/autofix-state"
    mkdir -p "$target_home"
    printf 'legacy-config\n' > "$target_home/.acfs_config"
    printf '# shell config\n' > "$target_home/.bashrc"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$state_dir" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f record_change | sed '\''1s/record_change/original_record_change/'\'')"
            record_change() {
                if [[ "${2:-}" == "Upgraded ACFS from 0.9.0 to 1.1.0" ]]; then
                    return 1
                fi
                original_record_change "$@"
            }
            start_autofix_session >/dev/null 2>&1 || exit 1
            if upgrade_existing_installation "0.9.0" "1.1.0" >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg legacy_exists "$(test -f "$TARGET_HOME/.acfs_config" && echo yes || echo no)" \
                --arg settings_exists "$(test -f "$TARGET_HOME/.acfs/config/settings.toml" && echo yes || echo no)" \
                --arg acfs_home_exists "$(test -d "$TARGET_HOME/.acfs" && echo yes || echo no)" \
                --arg local_dir_exists "$(test -d "$TARGET_HOME/.local" && echo yes || echo no)" \
                --arg local_bin_exists "$(test -d "$TARGET_HOME/.local/bin" && echo yes || echo no)" \
                --arg bashrc_contents "$(cat "$TARGET_HOME/.bashrc" 2>/dev/null || true)" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                --slurpfile undos "$ACFS_UNDOS_FILE" \
                "{result: \$result, legacy_exists: \$legacy_exists, settings_exists: \$settings_exists, acfs_home_exists: \$acfs_home_exists, local_dir_exists: \$local_dir_exists, local_bin_exists: \$local_bin_exists, bashrc_contents: \$bashrc_contents, changes: \$changes, undos: \$undos}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .legacy_exists == "yes"
        and .settings_exists == "no"
        and .acfs_home_exists == "no"
        and .local_dir_exists == "no"
        and .local_bin_exists == "no"
        and (.bashrc_contents | contains("# ACFS PATH") | not)
        and (.changes | length == 0)
        and (.undos | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing upgrade record failure rolls back migrations and path updates"
    else
        harness_fail "autofix_existing upgrade record failure rolls back migrations and path updates" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_upgrade_record_failure_cleans_new_acfs_home() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-upgrade-clean-home-target"
    local state_dir="$TEST_HOME/autofix-state"
    mkdir -p "$target_home"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$state_dir" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            record_change() { return 1; }
            if upgrade_existing_installation "1.0.0" "1.1.0" >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg acfs_home_exists "$(test -d "$TARGET_HOME/.acfs" && echo yes || echo no)" \
                --arg version_exists "$(test -f "$TARGET_HOME/.acfs/version" && echo yes || echo no)" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                "{result: \$result, acfs_home_exists: \$acfs_home_exists, version_exists: \$version_exists, changes: \$changes}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .acfs_home_exists == "no"
        and .version_exists == "no"
        and (.changes | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing upgrade record failure cleans new acfs home"
    else
        harness_fail "autofix_existing upgrade record failure cleans new acfs home" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_upgrade_restores_version_when_recording_fails() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-upgrade-record-fail-target"
    mkdir -p "$target_home/.acfs"
    printf '1.0.0\n' > "$target_home/.acfs/version"

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            record_change() { return 1; }
            if upgrade_existing_installation "1.0.0" "1.1.0" >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg version_contents "$(cat "$TARGET_HOME/.acfs/version" 2>/dev/null || true)" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                "{result: \$result, version_contents: \$version_contents, changes: \$changes}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .version_contents == "1.0.0"
        and (.changes | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing upgrade restores version when recording fails"
    else
        harness_fail "autofix_existing upgrade restores version when recording fails" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_shell_configs_allows_empty_result() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-shell-empty-target"
    mkdir -p "$target_home"
    cat > "$target_home/.zshrc" <<'EOF'
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
EOF

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            start_autofix_session >/dev/null 2>&1 || exit 1
            clean_shell_configs >/dev/null 2>&1 || exit 1
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg file_contents "$(cat "$TARGET_HOME/.zshrc")" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                "{file_contents: \$file_contents, changes: \$changes}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        (.file_contents == "")
        and (.changes | length == 1)
        and (.changes[0].backups | length == 1)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean shell configs allows empty result"
    else
        harness_fail "autofix_existing clean shell configs allows empty result" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_restores_backup_after_shell_cleanup_failure() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-restore-shell-target"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"
    cat > "$target_home/.bashrc" <<'EOF'
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_bash=1
EOF
    cat > "$target_home/.zshrc" <<'EOF'
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_zsh=1
EOF

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$target_home/.acfs/autofix" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f record_change | sed '\''1s/record_change/original_record_change/'\'')"
            record_change() {
                if [[ "${2:-}" == "Cleaned ACFS entries from $TARGET_HOME/.zshrc" ]]; then
                    return 1
                fi
                original_record_change "$@"
            }
            start_autofix_session >/dev/null 2>&1 || exit 1
            if clean_reinstall >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg version_exists "$(test -f "$TARGET_HOME/.acfs/version" && echo yes || echo no)" \
                --arg config_exists "$(test -f "$TARGET_HOME/.config/acfs/settings.toml" && echo yes || echo no)" \
                --arg binary_exists "$(test -f "$TARGET_HOME/.local/bin/acfs" && echo yes || echo no)" \
                --arg state_dir_exists "$(test -d "$TARGET_HOME/.acfs/autofix" && echo yes || echo no)" \
                --arg relocated_state_count "$(find "$TARGET_HOME" -maxdepth 1 -type d -name ".acfs-autofix-clean.*" | wc -l | tr -d " ")" \
                --arg bashrc_contents "$(cat "$TARGET_HOME/.bashrc" 2>/dev/null || true)" \
                --arg zshrc_contents "$(cat "$TARGET_HOME/.zshrc" 2>/dev/null || true)" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                --slurpfile undos "$ACFS_UNDOS_FILE" \
                "{result: \$result, version_exists: \$version_exists, config_exists: \$config_exists, binary_exists: \$binary_exists, state_dir_exists: \$state_dir_exists, relocated_state_count: \$relocated_state_count, bashrc_contents: \$bashrc_contents, zshrc_contents: \$zshrc_contents, changes: \$changes, undos: \$undos}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .version_exists == "yes"
        and .config_exists == "yes"
        and .binary_exists == "yes"
        and .state_dir_exists == "yes"
        and .relocated_state_count == "0"
        and (.bashrc_contents | contains("# ACFS PATH"))
        and (.zshrc_contents | contains("# ACFS PATH"))
        and (.changes | length == 0)
        and (.undos | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean reinstall restores backup after shell cleanup failure"
    else
        harness_fail "autofix_existing clean reinstall restores backup after shell cleanup failure" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_recovers_shell_failure_under_errexit() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-errexit-target"
    local exit_code=0
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"
    cat > "$target_home/.zshrc" <<'EOF'
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_me=1
EOF

    HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$target_home/.acfs/autofix" \
        /bin/bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f record_change | sed '\''1s/record_change/original_record_change/'\'')"
            record_change() {
                if [[ "${2:-}" == "Cleaned ACFS entries from $TARGET_HOME/.zshrc" ]]; then
                    return 1
                fi
                original_record_change "$@"
            }
            start_autofix_session >/dev/null 2>&1 || exit 1
            set -e
            clean_reinstall >/dev/null 2>&1
        ' _ "$AUTOFIX_EXISTING_SH" || exit_code=$?

    local shell_contents=""
    shell_contents="$(cat "$target_home/.zshrc" 2>/dev/null || true)"
    if [[ "$exit_code" -ne 0 ]] \
        && [[ -f "$target_home/.acfs/version" ]] \
        && [[ -f "$target_home/.config/acfs/settings.toml" ]] \
        && [[ -f "$target_home/.local/bin/acfs" ]] \
        && [[ "$shell_contents" == $'# ACFS PATH\nsource ~/.acfs/zsh/acfs.zshrc\nkeep_me=1' ]]; then
        harness_pass "autofix_existing clean reinstall recovers shell failure under errexit"
    else
        harness_fail "autofix_existing clean reinstall recovers shell failure under errexit" \
            "exit=$exit_code shell=$shell_contents"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_preserves_journal_when_shell_cleanup_recovery_fails() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-preserve-shell-journal-target"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    cat > "$target_home/.bashrc" <<'EOF'
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_bash=1
EOF
    cat > "$target_home/.zshrc" <<'EOF'
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_zsh=1
EOF

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$target_home/.acfs/autofix" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f record_change | sed '\''1s/record_change/original_record_change/'\'')"
            record_change() {
                if [[ "${2:-}" == "Cleaned ACFS entries from $TARGET_HOME/.zshrc" ]]; then
                    return 1
                fi
                original_record_change "$@"
            }
            autofix_existing_restore_installation_backup() { return 1; }
            start_autofix_session >/dev/null 2>&1 || exit 1
            if clean_reinstall >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg state_dir_exists "$(test -d "$TARGET_HOME/.acfs/autofix" && echo yes || echo no)" \
                --arg relocated_state_count "$(find "$TARGET_HOME" -maxdepth 1 -type d -name ".acfs-autofix-clean.*" | wc -l | tr -d " ")" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                --slurpfile undos "$ACFS_UNDOS_FILE" \
                "{result: \$result, state_dir_exists: \$state_dir_exists, relocated_state_count: \$relocated_state_count, changes: \$changes, undos: \$undos}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .state_dir_exists == "yes"
        and .relocated_state_count == "0"
        and (.changes | length > 0)
        and any(.changes[]; .description == "Clean reinstall - removed existing ACFS installation")
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean reinstall preserves journal when shell cleanup recovery fails"
    else
        harness_fail "autofix_existing clean reinstall preserves journal when shell cleanup recovery fails" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_clean_reinstall_preserves_journal_when_shell_file_recovery_is_incomplete() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-clean-preserve-shell-file-target"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin"
    printf 'installed\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    cat > "$target_home/.bashrc" <<'EOF'
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_bash=1
EOF
    cat > "$target_home/.zshrc" <<'EOF'
# ACFS PATH
source ~/.acfs/zsh/acfs.zshrc
keep_zsh=1
EOF

    local output=""
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" ACFS_STATE_DIR="$target_home/.acfs/autofix" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            eval "$(declare -f record_change | sed '\''1s/record_change/original_record_change/'\'')"
            eval "$(declare -f autofix_existing_restore_from_backup | sed '\''1s/autofix_existing_restore_from_backup/original_autofix_existing_restore_from_backup/'\'')"
            record_change() {
                if [[ "${2:-}" == "Cleaned ACFS entries from $TARGET_HOME/.zshrc" ]]; then
                    return 1
                fi
                original_record_change "$@"
            }
            autofix_existing_restore_from_backup() {
                if [[ "${2:-}" == "$TARGET_HOME/.zshrc" ]]; then
                    return 1
                fi
                original_autofix_existing_restore_from_backup "$@"
            }
            start_autofix_session >/dev/null 2>&1 || exit 1
            if clean_reinstall >/dev/null 2>&1; then
                result="success"
            else
                result="failure"
            fi
            end_autofix_session >/dev/null 2>&1 || true
            jq -nc \
                --arg result "$result" \
                --arg version_exists "$(test -f "$TARGET_HOME/.acfs/version" && echo yes || echo no)" \
                --arg config_exists "$(test -f "$TARGET_HOME/.config/acfs/settings.toml" && echo yes || echo no)" \
                --arg binary_exists "$(test -f "$TARGET_HOME/.local/bin/acfs" && echo yes || echo no)" \
                --arg state_dir_exists "$(test -d "$TARGET_HOME/.acfs/autofix" && echo yes || echo no)" \
                --arg relocated_state_count "$(find "$TARGET_HOME" -maxdepth 1 -type d -name ".acfs-autofix-clean.*" | wc -l | tr -d " ")" \
                --arg bashrc_contents "$(cat "$TARGET_HOME/.bashrc" 2>/dev/null || true)" \
                --arg zshrc_contents "$(cat "$TARGET_HOME/.zshrc" 2>/dev/null || true)" \
                --slurpfile changes "$ACFS_CHANGES_FILE" \
                --slurpfile undos "$ACFS_UNDOS_FILE" \
                "{result: \$result, version_exists: \$version_exists, config_exists: \$config_exists, binary_exists: \$binary_exists, state_dir_exists: \$state_dir_exists, relocated_state_count: \$relocated_state_count, bashrc_contents: \$bashrc_contents, zshrc_contents: \$zshrc_contents, changes: \$changes, undos: \$undos}"
        ' _ "$AUTOFIX_EXISTING_SH" 2>/dev/null)

    if printf '%s\n' "$output" | jq -e '
        .result == "failure"
        and .version_exists == "yes"
        and .config_exists == "yes"
        and .binary_exists == "yes"
        and .state_dir_exists == "yes"
        and .relocated_state_count == "0"
        and (.bashrc_contents | contains("# ACFS PATH"))
        and (.zshrc_contents | contains("# ACFS PATH") | not)
        and (.changes | length > 0)
        and any(.changes[]; .description == "Clean reinstall - removed existing ACFS installation")
        and (.undos | length > 0)
    ' >/dev/null 2>&1; then
        harness_pass "autofix_existing clean reinstall preserves journal when shell file recovery is incomplete"
    else
        harness_fail "autofix_existing clean reinstall preserves journal when shell file recovery is incomplete" "$output"
    fi

    cleanup_mock_env
}

test_autofix_existing_remove_artifacts_propagates_rm_failures() {
    setup_mock_env

    local target_home="$TEST_HOME/autofix-existing-rm-target"
    local fake_bin="$TEST_HOME/fake-bin"
    mkdir -p "$target_home/.acfs" "$target_home/.config/acfs" "$target_home/.local/bin" "$fake_bin"
    printf 'version\n' > "$target_home/.acfs/version"
    printf 'config\n' > "$target_home/.config/acfs/settings.toml"
    printf '#!/usr/bin/env bash\n' > "$target_home/.local/bin/acfs"
    chmod +x "$target_home/.local/bin/acfs"

    cat > "$fake_bin/rm" <<EOF
#!/usr/bin/env bash
last="\${@: -1}"
if [[ "\$last" == "$target_home/.config/acfs" ]]; then
    exit 1
fi
exec /bin/rm "\$@"
EOF
    chmod +x "$fake_bin/rm"

    local output=""
    local exit_code=0
    output=$(HOME="$TEST_HOME/root-home" TARGET_HOME="$target_home" PATH="$fake_bin:/usr/bin:/bin" \
        bash -c '
            unset _ACFS_AUTOFIX_SOURCED _ACFS_AUTOFIX_EXISTING_SOURCED
            source "$1"
            remove_acfs_artifacts
        ' _ "$AUTOFIX_EXISTING_SH" 2>&1) || exit_code=$?

    if [[ "$exit_code" -ne 0 ]] && [[ "$output" == *"Failed to remove artifact"* ]]; then
        harness_pass "autofix_existing remove artifacts propagates rm failures"
    else
        harness_fail "autofix_existing remove artifacts propagates rm failures" "$output"
    fi

    cleanup_mock_env
}

test_changelog_defaults_to_last_updated() {
    setup_mock_env

    local output
    output=$(ACFS_HOME="$TEST_ACFS" ACFS_REPO="$TEST_REPO" bash "$CHANGELOG_SH" --json)

    if printf '%s\n' "$output" | jq -e '.changes | (length == 1 and .[0].version == "1.2.3")' >/dev/null 2>&1; then
        harness_pass "changelog defaults to the current state last_updated timestamp"
    else
        harness_fail "changelog defaults to the current state last_updated timestamp"
    fi

    cleanup_mock_env
}

test_changelog_shows_what_the_last_update_brought() {
    # state.json keeps the day of the last installer run (2026-03-10 here).
    setup_mock_env

    local updates="$TEST_ACFS/logs/updates"
    local once="" nightly="" output=""
    mkdir -p "$updates"
    printf 'Updated: 3\nFailed:  0\n\nCompleted: 2026-09-20T04:12:32-04:00\n===\n' > "$updates/2026-09-20-040000.log"
    once=$(ACFS_HOME="$TEST_ACFS" ACFS_REPO="$TEST_REPO" bash "$CHANGELOG_SH" 2>&1)

    # Two runs on the last day count as one. A run that stopped early and one
    # that only failed updated nothing.
    printf 'Updated: 1\nFailed:  2\n\nCompleted: 2026-09-28T04:12:32-04:00\n===\n' > "$updates/2026-09-28-040000.log"
    printf '[04:00:01] Updating apt...\n' > "$updates/2026-09-29-040000.log"
    printf 'Updated: 0\nFailed:  3\n\nCompleted: 2026-09-30T04:09:00-04:00\n===\n' > "$updates/2026-09-30-040000.log"
    printf 'Updated: 3\nFailed:  0\n\nCompleted: 2026-10-01T04:12:32-04:00\n===\n' > "$updates/2026-10-01-040000.log"
    printf 'Updated: 0\nFailed:  0\n\nCompleted: 2026-10-01T09:12:32-04:00\n===\n' > "$updates/2026-10-01-090000.log"
    nightly=$(ACFS_HOME="$TEST_ACFS" ACFS_REPO="$TEST_REPO" bash "$CHANGELOG_SH" 2>&1)

    output="once=$once nightly=$nightly"
    if [[ "$once" == *"Changes since: 2026-03-10"* && "$once" == *"1.2.3"* ]] \
        && [[ "$nightly" == *"Changes since: 2026-09-28"* && "$nightly" == *"No changes in this period"* ]]; then
        harness_pass "changelog shows what the last update brought"
    else
        harness_fail "changelog shows what the last update brought" "$output"
    fi

    cleanup_mock_env
}

test_export_config_json_is_valid() {
    setup_mock_env

    local output
    output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" \
        ACFS_INSTALL_HELPERS_SH="$TEST_INSTALL_HELPERS" \
        ACFS_MANIFEST_INDEX_SH="$TEST_MANIFEST_INDEX" \
        bash "$EXPORT_CONFIG_SH" --json)

    if printf '%s\n' "$output" | jq -e '.settings.mode == "vibe \"quoted\"" and .modules[0] == "alpha" and .modules[1] == "module \"beta\" \\\\ path" and .metadata.acfs_version == "1.2.3 \"beta\""' >/dev/null 2>&1; then
        harness_pass "export-config JSON escapes state, version, and detected module strings correctly"
    else
        harness_fail "export-config JSON escapes state, version, and detected module strings correctly"
    fi

    cleanup_mock_env
}

test_status_rejects_unknown_flags() {
    setup_mock_env

    local output=""
    local exit_code=0
    output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" bash "$STATUS_SH" --bogus 2>&1) || exit_code=$?

    if [[ "$exit_code" -ne 0 ]] && [[ "$output" == *"Unknown option"* ]]; then
        harness_pass "status rejects unknown flags"
    else
        harness_fail "status rejects unknown flags" "exit=$exit_code output=$output"
    fi

    cleanup_mock_env
}

test_status_plain_output_avoids_ansi_when_not_tty() {
    setup_mock_env

    local output
    output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" bash "$STATUS_SH")

    if [[ "$output" == *$'\033['* ]]; then
        harness_fail "status suppresses ANSI codes when stdout is not a TTY" "$output"
    else
        harness_pass "status suppresses ANSI codes when stdout is not a TTY"
    fi

    cleanup_mock_env
}

test_status_reports_last_updated_timestamp() {
    setup_mock_env

    local output
    output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" bash "$STATUS_SH" --json)

    if printf '%s\n' "$output" | jq -e '.last_update == "2026-03-10T12:34:56Z"' >/dev/null 2>&1; then
        harness_pass "status reports last_updated from the current state schema"
    else
        harness_fail "status reports last_updated from the current state schema"
    fi

    cleanup_mock_env
}

test_status_last_update_tracks_completed_update_runs() {
    # state.json only records install/resume time, so a box updated every
    # night reported "last update 115d ago". update.sh ends each run's log
    # with a "Completed:" footer; the newest finished run wins, an unfinished
    # (footerless) newer log and a newer run that updated nothing and failed
    # are skipped, and an older run never beats state.
    setup_mock_env

    local updates_dir="$TEST_ACFS/logs/updates"
    local newer="" older=""
    mkdir -p "$updates_dir"
    printf 'Updated: 3\nFailed:  0\n\nCompleted: 2026-09-30T04:12:32-04:00\n===\n' \
        > "$updates_dir/2026-09-30-040000.log"
    printf '[04:00:01] Updating apt...\n' > "$updates_dir/2026-10-01-040000.log"
    printf 'Updated: 0\nSkipped: 1\nFailed:  3\n\nCompleted: 2026-10-02T04:09:00-04:00\n===\n' \
        > "$updates_dir/2026-10-02-040000.log"
    newer=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" bash "$STATUS_SH" --json)

    mv "$updates_dir/2026-09-30-040000.log" "$updates_dir/2026-01-01-040000.log"
    printf 'Failed:  0\n\nCompleted: 2026-01-01T04:00:00Z\n===\n' > "$updates_dir/2026-01-01-040000.log"
    older=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" bash "$STATUS_SH" --json)

    if printf '%s\n' "$newer" | jq -e '.last_update == "2026-09-30T04:12:32-04:00"' >/dev/null 2>&1 \
        && printf '%s\n' "$older" | jq -e '.last_update == "2026-03-10T12:34:56Z"' >/dev/null 2>&1; then
        harness_pass "status last update reflects the newest completed update run"
    else
        harness_fail "status last update reflects the newest completed update run" \
            "newer=$(printf '%s' "$newer" | jq -c '.last_update' 2>/dev/null) older=$(printf '%s' "$older" | jq -c '.last_update' 2>/dev/null)"
    fi

    cleanup_mock_env
}

test_status_errors_on_malformed_state_json() {
    setup_mock_env
    printf '{ invalid json\n' > "$TEST_ACFS/state.json"

    local output=""
    local exit_code=0
    output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" bash "$STATUS_SH" --json 2>&1) || exit_code=$?

    if [[ "$exit_code" -eq 2 ]] && printf '%s\n' "$output" | jq -e '.errors | index("state file invalid JSON")' >/dev/null 2>&1; then
        harness_pass "status marks malformed state.json as an error"
    else
        harness_fail "status marks malformed state.json as an error" "exit=$exit_code output=$output"
    fi

    cleanup_mock_env
}

test_dashboard_generation_is_atomic_on_failure() {
    setup_mock_env
    TEST_DEV_REPO="$TEST_HOME/dev-repo-failing-dashboard"
    mkdir -p "$TEST_ACFS/dashboard" "$TEST_DEV_REPO/scripts/lib"
    printf 'existing dashboard\n' > "$TEST_ACFS/dashboard/index.html"
    cp "$DASHBOARD_SH" "$TEST_DEV_REPO/scripts/lib/dashboard.sh"
    cat > "$TEST_DEV_REPO/scripts/lib/info.sh" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$TEST_DEV_REPO/scripts/lib/info.sh"

    local output=""
    local exit_code=0
    output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" bash "$TEST_DEV_REPO/scripts/lib/dashboard.sh" generate --force 2>&1) || exit_code=$?
    local current_contents
    current_contents=$(cat "$TEST_ACFS/dashboard/index.html")
    local leftover_tmp
    leftover_tmp=$(find "$TEST_ACFS/dashboard" -maxdepth 1 -name 'index.html.tmp.*' -print -quit 2>/dev/null || true)

    if [[ "$exit_code" -ne 0 ]] && [[ "$current_contents" == "existing dashboard" ]] && [[ -z "$leftover_tmp" ]]; then
        harness_pass "dashboard generation preserves the previous file on failure"
    else
        harness_fail "dashboard generation preserves the previous file on failure" "exit=$exit_code output=$output contents=$current_contents leftover_tmp=$leftover_tmp"
    fi

    cleanup_mock_env
}

test_dashboard_rejects_invalid_ports_before_serving() {
    setup_mock_env
    mkdir -p "$TEST_ACFS/dashboard"
    printf 'existing dashboard\n' > "$TEST_ACFS/dashboard/index.html"

    local output=""
    local exit_code=0
    output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" bash "$DASHBOARD_SH" serve --port not-a-number 2>&1) || exit_code=$?

    if [[ "$exit_code" -ne 0 ]] \
        && [[ "$output" == *"port must be an integer between 1 and 65535"* ]] \
        && [[ "$output" != *"http://localhost:not-a-number"* ]]; then
        harness_pass "dashboard serve rejects invalid ports before printing URLs"
    else
        harness_fail "dashboard serve rejects invalid ports before printing URLs" "exit=$exit_code output=$output"
    fi

    cleanup_mock_env
}

test_dashboard_http_surface() {
    if python3 -B "$REPO_ROOT/tests/unit/test_dashboard_http.py" -v; then
        harness_pass "dashboard serves published HTML without exposing private files"
    else
        harness_fail "dashboard serves published HTML without exposing private files"
    fi
}

test_dashboard_help_does_not_require_target_context() {
    setup_installed_layout_env

    local mode=""
    local output=""
    local exit_code=0
    local failures=""
    local -a dashboard_args=()

    for mode in generate serve; do
        dashboard_args=("$mode" "--help")
        exit_code=0
        output=$(HOME="$TEST_ROOT_HOME" \
            TARGET_USER="ghost" \
            TARGET_HOME="$TEST_HOME/missing-target-home" \
            ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json" \
            PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
            bash "$DASHBOARD_SH" "${dashboard_args[@]}" 2>&1) || exit_code=$?

        if [[ "$exit_code" -ne 0 ]] || [[ "$output" != *"Usage:"* ]] || [[ "$output" == *"refusing to fall back to current HOME"* ]]; then
            printf -v failures '%s%s: exit=%s output=%s\n' "$failures" "$mode" "$exit_code" "$output"
        fi
    done

    if [[ -z "$failures" ]]; then
        harness_pass "dashboard help does not require target context"
    else
        harness_fail "dashboard help does not require target context" "$failures"
    fi

    cleanup_mock_env
}

test_dashboard_prefers_repo_local_info_script() {
    setup_installed_layout_env

    TEST_DEV_REPO="$TEST_HOME/dev-repo"
    mkdir -p "$TEST_DEV_REPO/scripts/lib" "$TEST_INSTALLED_ACFS/scripts/lib"
    cp "$DASHBOARD_SH" "$TEST_DEV_REPO/scripts/lib/dashboard.sh"

    cat > "$TEST_DEV_REPO/scripts/lib/info.sh" <<'EOF'
#!/usr/bin/env bash
printf '<html>repo-local-info</html>\n'
EOF
    chmod +x "$TEST_DEV_REPO/scripts/lib/info.sh"

    cat > "$TEST_INSTALLED_ACFS/scripts/lib/info.sh" <<'EOF'
#!/usr/bin/env bash
printf '<html>installed-info</html>\n'
EOF
    chmod +x "$TEST_INSTALLED_ACFS/scripts/lib/info.sh"

    local output
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" \
        bash "$TEST_DEV_REPO/scripts/lib/dashboard.sh" generate --force)

    if [[ "$output" == *"Dashboard generated:"* ]] \
        && grep -q 'repo-local-info' "$TEST_INSTALLED_ACFS/dashboard/index.html" \
        && ! grep -q 'installed-info' "$TEST_INSTALLED_ACFS/dashboard/index.html"; then
        harness_pass "dashboard prefers repo-local info.sh over installed copy"
    else
        harness_fail "dashboard prefers repo-local info.sh over installed copy" "$output"
    fi

    cleanup_mock_env
}

test_dashboard_uses_installed_layout_under_root_home() {
    setup_installed_layout_env
    setup_poisoned_acfs_home
    cp "$DASHBOARD_SH" "$TEST_INSTALLED_ACFS/scripts/lib/dashboard.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/dashboard.sh" generate --force)

    if [[ "$output" == *"$TEST_INSTALLED_ACFS/dashboard/index.html"* ]] \
        && [[ -f "$TEST_INSTALLED_ACFS/dashboard/index.html" ]] \
        && [[ ! -e "$TEST_ROOT_HOME/.acfs/dashboard/index.html" ]]; then
        harness_pass "dashboard writes to installed layout under root home"
    else
        harness_fail "dashboard writes to installed layout under root home" "$output"
    fi

    cleanup_mock_env
}

test_dashboard_serve_uses_target_user_in_ssh_hint() {
    setup_installed_layout_env
    cp "$DASHBOARD_SH" "$TEST_INSTALLED_ACFS/scripts/lib/dashboard.sh"
    mkdir -p "$TEST_INSTALLED_ACFS/dashboard"
    printf 'existing dashboard\n' > "$TEST_INSTALLED_ACFS/dashboard/index.html"

    cat > "$TEST_FAKE_BIN/python3" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$TEST_FAKE_BIN/python3"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -s -- "$TEST_INSTALLED_ACFS/scripts/lib/dashboard.sh" "$TEST_FAKE_BIN/python3" <<'EOF_DASHBOARD_SERVE_HINT'
script="$1"
fake_python="$2"
source "$script"
dashboard_system_binary_path() {
    case "${1:-}" in
        python3|python)
            printf '%s\n' "$fake_python"
            ;;
        jq)
            [[ -x /usr/bin/jq ]] || return 1
            printf '%s\n' /usr/bin/jq
            ;;
        sed)
            printf '%s\n' /usr/bin/sed
            ;;
        head)
            printf '%s\n' /usr/bin/head
            ;;
        *)
            return 1
            ;;
    esac
}
dashboard_serve --port 9099
EOF_DASHBOARD_SERVE_HINT
    )

    if [[ "$output" == *"ssh -L 9099:localhost:9099 tester@"* ]] \
        && [[ "$output" != *"ssh -L 9099:localhost:9099 $(whoami 2>/dev/null || echo unknown)@"* ]]; then
        harness_pass "dashboard serve uses target user in SSH hint"
    else
        harness_fail "dashboard serve uses target user in SSH hint" "$output"
    fi

    cleanup_mock_env
}

test_dashboard_copy_install_uses_target_home_only_system_state() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_ROOT_HOME/.local/bin" "$TEST_INSTALLED_ACFS/scripts/lib"
    cp "$DASHBOARD_SH" "$TEST_ROOT_HOME/.local/bin/dashboard"
    chmod +x "$TEST_ROOT_HOME/.local/bin/dashboard"

    cat > "$TEST_INSTALLED_ACFS/scripts/lib/info.sh" <<'EOF'
#!/usr/bin/env bash
printf '<html>copied-dashboard-info</html>\n'
EOF
    chmod +x "$TEST_INSTALLED_ACFS/scripts/lib/info.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_ROOT_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" \
        dashboard generate --force 2>&1)

    if [[ "$output" == *"$TEST_INSTALLED_ACFS/dashboard/index.html"* ]] \
        && [[ -f "$TEST_INSTALLED_ACFS/dashboard/index.html" ]] \
        && [[ ! -e "$TEST_ROOT_HOME/.acfs/dashboard/index.html" ]]; then
        harness_pass "copied dashboard uses target_home-only system state"
    else
        harness_fail "copied dashboard uses target_home-only system state" "$output"
    fi

    cleanup_mock_env
}

test_dashboard_repo_local_ignores_poisoned_explicit_acfs_home() {
    setup_system_state_target_home_env
    setup_poisoned_acfs_home

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TEST_DASHBOARD_SCRIPT="$DASHBOARD_SH" \
        bash -lc '
            source "$TEST_DASHBOARD_SCRIPT"
            dashboard_prepare_context
            printf "home=%s\nstate=%s\ntarget=%s\n" "${_DASHBOARD_ACFS_HOME:-}" "$(dashboard_resolve_state_file)" "${_DASHBOARD_RESOLVED_TARGET_HOME:-}"
        ' 2>/dev/null)

    if [[ "$output" == *"home=$TEST_INSTALLED_ACFS"* ]] \
        && [[ "$output" == *"state=$TEST_INSTALLED_ACFS/state.json"* ]] \
        && [[ "$output" == *"target=$TEST_TARGET_HOME"* ]]; then
        harness_pass "dashboard repo-local script ignores poisoned explicit ACFS_HOME"
    else
        harness_fail "dashboard repo-local script ignores poisoned explicit ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_cheatsheet_uses_installed_layout_and_target_path_under_root_home() {
    setup_installed_layout_env
    setup_poisoned_acfs_home
    cp "$CHEATSHEET_SH" "$TEST_INSTALLED_ACFS/scripts/lib/cheatsheet.sh"

    mkdir -p "$TEST_INSTALLED_ACFS/zsh"
    cat > "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" <<'EOF'
if command -v claude >/dev/null 2>&1; then
  alias cc='claude'
fi
alias cod='codex'
EOF

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/cheatsheet.sh" --json)

    if printf '%s\n' "$output" | jq -e --arg zshrc "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" \
        '.source == $zshrc and ([.entries[].name] | index("cc")) != null and ([.entries[].name] | index("cod")) != null' \
        >/dev/null 2>&1; then
        harness_pass "cheatsheet uses installed layout and target-user PATH under root home"
    else
        harness_fail "cheatsheet uses installed layout and target-user PATH under root home" "$output"
    fi

    cleanup_mock_env
}

test_cheatsheet_copy_install_uses_target_home_only_system_state() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_ROOT_HOME/.local/bin" "$TEST_INSTALLED_ACFS/zsh"
    cp "$CHEATSHEET_SH" "$TEST_ROOT_HOME/.local/bin/cheatsheet"
    chmod +x "$TEST_ROOT_HOME/.local/bin/cheatsheet"

    cat > "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" <<'EOF'
if command -v codex >/dev/null 2>&1; then
  alias cod='codex'
fi
EOF
    write_fake_command "$TEST_TARGET_HOME/.local/bin/codex" "codex 1.2.3"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_ROOT_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" \
        cheatsheet --json 2>&1)

    if printf '%s\n' "$output" | jq -e --arg zshrc "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" \
        '.source == $zshrc and ([.entries[].name] | index("cod")) != null' >/dev/null 2>&1; then
        harness_pass "copied cheatsheet uses target_home-only system state"
    else
        harness_fail "copied cheatsheet uses target_home-only system state" "$output"
    fi

    cleanup_mock_env
}


test_cheatsheet_ignores_other_user_home_bin_dir_from_state() {
    setup_cross_home_bin_dir_env
    cp "$CHEATSHEET_SH" "$TEST_INSTALLED_ACFS/scripts/lib/cheatsheet.sh"

    mkdir -p "$TEST_INSTALLED_ACFS/zsh"
    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$STALE_HOME/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
EOF
    cat > "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" <<'EOF'
if command -v claude >/dev/null 2>&1; then
  alias cc='claude'
fi
alias cod='codex'
EOF

    rm -f "$TEST_TARGET_HOME/.local/bin/claude"
    write_fake_command "$STALE_HOME/.local/bin/claude" "claude stale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/cheatsheet.sh" --json)

    if printf '%s\n' "$output" | jq -e --arg zshrc "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" '
        .source == $zshrc and
        ([.entries[].name] | index("cod")) != null and
        ([.entries[].name] | index("cc")) == null
    ' >/dev/null 2>&1; then
        harness_pass "cheatsheet ignores other-user home bin_dir from state"
    else
        harness_fail "cheatsheet ignores other-user home bin_dir from state" "$output"
    fi

    cleanup_mock_env
}

test_cheatsheet_repo_local_ignores_poisoned_explicit_acfs_home() {
    setup_system_state_target_home_env
    setup_poisoned_acfs_home

    mkdir -p "$TEST_INSTALLED_ACFS/zsh"
    cat > "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" <<'EOF'
alias cod='codex'
EOF
    write_fake_command "$TEST_TARGET_HOME/.local/bin/codex" "codex 1.2.3"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$CHEATSHEET_SH" --json)

    if printf '%s\n' "$output" | jq -e --arg zshrc "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" \
        '.source == $zshrc and ([.entries[].name] | index("cod")) != null and ([.entries[].name] | index("poisoned")) == null' \
        >/dev/null 2>&1; then
        harness_pass "cheatsheet repo-local script ignores poisoned explicit ACFS_HOME"
    else
        harness_fail "cheatsheet repo-local script ignores poisoned explicit ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_cheatsheet_repo_local_prefers_system_state_target_user_over_stale_installed_state() {
    setup_system_state_target_home_env
    poison_installed_target_user

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        TEST_CHEATSHEET_SCRIPT="$CHEATSHEET_SH" \
        bash -lc '
            source "$TEST_CHEATSHEET_SCRIPT"
            cheatsheet_prepare_context
            printf "user=%s\nhome=%s\n" "${_CHEATSHEET_RESOLVED_TARGET_USER:-}" "${_CHEATSHEET_RESOLVED_TARGET_HOME:-}"
        ' 2>/dev/null)

    if [[ "$output" == *"user=tester"* ]] \
        && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]; then
        harness_pass "cheatsheet repo-local prefers system-state target_user over stale installed state"
    else
        harness_fail "cheatsheet repo-local prefers system-state target_user over stale installed state" "$output"
    fi

    cleanup_mock_env
}

test_services_setup_find_user_bin_ignores_other_user_home_bin_dir_override() {
    setup_cross_home_bin_dir_env

    local tool_name="services-cross-home-tool"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/$tool_name" "target"
    write_fake_command "$STALE_HOME/.local/bin/$tool_name" "stale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" TARGET_USER="$(id -un 2>/dev/null || whoami 2>/dev/null)" \
        ACFS_BIN_DIR="$STALE_HOME/.local/bin" TEST_SERVICES_SCRIPT="$SERVICES_SETUP_SH" TEST_TOOL_NAME="$tool_name" \
        bash <<'EOF'
set -u
source "$TEST_SERVICES_SCRIPT"
if out="$(find_user_bin "$TEST_TOOL_NAME" 2>/dev/null)"; then
    printf '%s\n' "$out"
else
    printf 'rc=%s\n' "$?"
fi
EOF
)

    if [[ "$output" == "$TEST_TARGET_HOME/.local/bin/$tool_name" ]]; then
        harness_pass "services-setup find_user_bin ignores other-user home bin_dir override"
    else
        harness_fail "services-setup find_user_bin ignores other-user home bin_dir override" "$output"
    fi

    cleanup_mock_env
}

test_services_setup_init_target_context_repairs_stale_other_user_bun_bin() {
    setup_cross_home_bin_dir_env

    write_fake_command "$STALE_HOME/.local/bin/bun" "stale bun"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" TARGET_USER="$(id -un 2>/dev/null || whoami 2>/dev/null)" \
        ACFS_BIN_DIR="$STALE_HOME/.local/bin" BUN_BIN="$STALE_HOME/.local/bin/bun" TEST_SERVICES_SCRIPT="$SERVICES_SETUP_SH" \
        bash <<'EOF'
set -u
source "$TEST_SERVICES_SCRIPT"
if ! init_target_context; then
    printf 'init-failed\n'
    exit 1
fi
printf 'bun=%s\n' "$BUN_BIN"
EOF
)

    if [[ "$output" == "bun=$TEST_TARGET_HOME/.bun/bin/bun" ]]; then
        harness_pass "services-setup init_target_context repairs stale other-user BUN_BIN"
    else
        harness_fail "services-setup init_target_context repairs stale other-user BUN_BIN" "$output"
    fi

    cleanup_mock_env
}

test_github_api_binary_path_ignores_other_user_home_bin_dir_override() {
    setup_cross_home_bin_dir_env

    local tool_name="github-api-cross-home-tool"
    write_fake_command "$STALE_HOME/.local/bin/$tool_name" "stale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" ACFS_BIN_DIR="$STALE_HOME/.local/bin" \
        TEST_GITHUB_API_SCRIPT="$GITHUB_API_SH" TEST_TOOL_NAME="$tool_name" \
        bash <<'EOF'
set -u
source "$TEST_GITHUB_API_SCRIPT"
if out="$(_github_api_binary_path "$TEST_TOOL_NAME" 2>/dev/null)"; then
    printf 'path=%s\n' "$out"
else
    printf 'rc=%s\n' "$?"
fi
EOF
)

    if [[ "$output" == "rc=1" ]]; then
        harness_pass "github_api binary path ignores other-user home bin_dir override"
    else
        harness_fail "github_api binary path ignores other-user home bin_dir override" "$output"
    fi

    cleanup_mock_env
}

test_export_config_augment_path_ignores_other_user_home_bin_dir() {
    setup_cross_home_bin_dir_env

    local tool_name="export-cross-home-tool"
    write_fake_command "$STALE_HOME/.local/bin/$tool_name" "stale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" TARGET_USER="tester" ACFS_BIN_DIR="$STALE_HOME/.local/bin" \
        TEST_EXPORT_SCRIPT="$EXPORT_CONFIG_SH" TEST_TOOL_NAME="$tool_name" \
        bash <<'EOF'
set -u
PATH=/usr/bin:/bin
source "$TEST_EXPORT_SCRIPT"
augment_path_for_target_user
if out="$(command -v "$TEST_TOOL_NAME" 2>/dev/null)"; then
    printf 'path=%s\n' "$out"
else
    printf 'rc=%s\n' "$?"
fi
EOF
)

    if [[ "$output" == "rc=1" ]]; then
        harness_pass "export-config augment_path ignores other-user home bin_dir"
    else
        harness_fail "export-config augment_path ignores other-user home bin_dir" "$output"
    fi

    cleanup_mock_env
}

test_nightly_update_ignores_other_user_home_bin_dir_before_preflight_path() {
    setup_cross_home_bin_dir_env

    local system_state="$TEST_ROOT_HOME/system-state.json"
    mkdir -p \
        "$TEST_ROOT_HOME/.acfs/scripts/lib" \
        "$TEST_TARGET_HOME/.acfs/bin" \
        "$TEST_TARGET_HOME/.acfs/scripts/lib" \
        "$TEST_TARGET_HOME/.acfs/logs/updates"

    cat > "$TEST_ROOT_HOME/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$system_state" <<EOF
{
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$STALE_HOME/.local/bin"
}
EOF
    cat > "$TEST_TARGET_HOME/.acfs/bin/acfs-update" <<'EOF'
#!/usr/bin/env bash
# Model a current acfs-update: nightly passes --no-self-update only when the
# updater's --help advertises it (older updaters reject the unknown flag).
if [[ "${1:-}" == "--help" ]]; then
    printf 'Usage: acfs-update [--yes] [--quiet] [--no-self-update]\n'
    exit 0
fi
printf 'LIVE_HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    cat > "$TEST_TARGET_HOME/.acfs/bin/nproc" <<'EOF'
#!/usr/bin/env bash
printf '999999\n'
EOF
    cat > "$STALE_HOME/.local/bin/df" <<'EOF'
#!/usr/bin/env bash
echo 'STALE_DF_USED' >&2
exit 99
EOF
    chmod +x \
        "$TEST_TARGET_HOME/.acfs/bin/acfs-update" \
        "$TEST_TARGET_HOME/.acfs/bin/nproc" \
        "$STALE_HOME/.local/bin/df"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$system_state" PATH="/usr/bin:/bin" \
        bash "$NIGHTLY_UPDATE_SH" 2>&1 || true)

    if [[ "$output" == *"Running: $TEST_TARGET_HOME/.acfs/bin/acfs-update --yes --quiet --no-self-update"* ]] \
        && [[ "$output" == *"LIVE_HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_TARGET_HOME/.acfs"* ]] \
        && [[ "$output" != *"STALE_DF_USED"* ]]; then
        harness_pass "nightly update ignores other-user home bin_dir before preflight PATH"
    else
        harness_fail "nightly update ignores other-user home bin_dir before preflight PATH" "$output"
    fi

    cleanup_mock_env
}

test_nightly_update_ignores_stale_explicit_target_home_before_preflight_path() {
    setup_cross_home_bin_dir_env

    mkdir -p \
        "$TEST_TARGET_HOME/.acfs/bin" \
        "$TEST_TARGET_HOME/.acfs/scripts/lib" \
        "$TEST_TARGET_HOME/.acfs/logs/updates"

    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/notify.sh" <<'EOF'
acfs_notify_update_success() { :; }
acfs_notify_update_failure() { :; }
EOF
    cat > "$TEST_TARGET_HOME/.acfs/bin/acfs-update" <<'EOF'
#!/usr/bin/env bash
# Model a current acfs-update: nightly passes --no-self-update only when the
# updater's --help advertises it (older updaters reject the unknown flag).
if [[ "${1:-}" == "--help" ]]; then
    printf 'Usage: acfs-update [--yes] [--quiet] [--no-self-update]\n'
    exit 0
fi
printf 'LIVE_HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}"
EOF
    cat > "$TEST_TARGET_HOME/.acfs/bin/nproc" <<'EOF'
#!/usr/bin/env bash
printf '999999\n'
EOF
    cat > "$STALE_HOME/.local/bin/df" <<'EOF'
#!/usr/bin/env bash
echo 'STALE_DF_USED' >&2
exit 99
EOF
    chmod +x \
        "$TEST_TARGET_HOME/.acfs/bin/acfs-update" \
        "$TEST_TARGET_HOME/.acfs/bin/nproc" \
        "$STALE_HOME/.local/bin/df"

    local output=""
    output=$(HOME="$TEST_TARGET_HOME" TARGET_HOME="$STALE_HOME" ACFS_BIN_DIR="$STALE_HOME/.local/bin" PATH="/usr/bin:/bin" \
        bash "$NIGHTLY_UPDATE_SH" 2>&1 || true)

    if [[ "$output" == *"Running: $TEST_TARGET_HOME/.acfs/bin/acfs-update --yes --quiet --no-self-update"* ]] \
        && [[ "$output" == *"LIVE_HOME=$TEST_TARGET_HOME TARGET_HOME=$STALE_HOME"* ]] \
        && [[ "$output" != *"STALE_DF_USED"* ]]; then
        harness_pass "nightly update ignores stale explicit TARGET_HOME before preflight PATH"
    else
        harness_fail "nightly update ignores stale explicit TARGET_HOME before preflight PATH" "$output"
    fi

    cleanup_mock_env
}

test_cheatsheet_lists_only_real_alias_definitions() {
    setup_mock_env

    local zshrc="$TEST_HOME/cheat.zshrc"
    local output=""
    cat > "$zshrc" <<'EOF'
# --- Agents ---
# Older setups used alias ghost='claude' here.
alias br &>/dev/null && unalias br
alias cc='claude --fast'
# --- Bun project helpers ---
alias bi='bun install'
EOF

    output=$(HOME="$TEST_HOME" bash "$CHEATSHEET_SH" --zshrc "$zshrc" --json)

    if printf '%s\n' "$output" | jq -e '[.. | objects | select(.kind? == "alias" or .type? == "alias") | .name] | sort == ["bi","cc"]' >/dev/null 2>&1; then
        harness_pass "cheatsheet lists only real alias definitions"
    else
        harness_fail "cheatsheet lists only real alias definitions" "$output"
    fi

    cleanup_mock_env
}

test_cheatsheet_can_be_sourced_without_running_main() {
    setup_mock_env

    local output=""
    output=$(HOME="$TEST_HOME"         TEST_CHEATSHEET_SCRIPT="$CHEATSHEET_SH"         bash -lc '
            set +e +u
            set +o pipefail
            HOME=relative-home
            set -- --bogus keep
            source "$TEST_CHEATSHEET_SCRIPT"
            if [[ $- == *e* || $- == *u* ]]; then
                printf "bad-shell-flags:%s\n" "$-"
                exit 1
            fi
            if shopt -qo pipefail; then
                printf "bad-shell-flags:pipefail\n"
                exit 1
            fi
            acfs_home_set=unset
            script_dir_set=unset
            acfs_version_set=unset
            has_gum_set=unset
            [[ -v ACFS_HOME ]] && acfs_home_set=set
            [[ -v SCRIPT_DIR ]] && script_dir_set=set
            [[ -v ACFS_VERSION ]] && acfs_version_set=set
            [[ -v HAS_GUM ]] && has_gum_set=set
            printf "%s|%s|%s|%s|%s|%s|%s|%s\n" "$HOME" "$#" "$1" "$2" "$acfs_home_set" "$script_dir_set" "$acfs_version_set" "$has_gum_set"
        ' 2>/dev/null)

    if [[ "$output" == "relative-home|2|--bogus|keep|unset|unset|unset|unset" ]]; then
        harness_pass "cheatsheet can be sourced without leaking install context"
    else
        harness_fail "cheatsheet can be sourced without leaking install context" "$output"
    fi

    cleanup_mock_env
}

test_doctor_entrypoint_dispatches_zsh_only_commands() {
    # These used to exist only in the interactive zsh `acfs` function, so bash,
    # /usr/local/bin/acfs and doctor's own "acfs notifications enable" hint
    # failed with "unknown option".
    local cmd="" output="" failures=""
    for cmd in "landing-plane:Usage: acfs landing-plane" "land:Usage: acfs landing-plane" \
        "provenance:Usage: acfs provenance" "notifications:ACFS Notifications" \
        "notify:ACFS Notifications" "dash:Usage: acfs dashboard"; do
        output="$(bash "$DOCTOR_SH" "${cmd%%:*}" --help 2>&1 | head -n 3)"
        [[ "$output" == *"${cmd#*:}"* ]] || failures+=" ${cmd%%:*}"
    done
    # Read all of it: grep -q stops early, and pipefail then reports doctor's SIGPIPE.
    output="$(bash "$DOCTOR_SH" help 2>&1)"
    if [[ -z "$failures" && "$output" == *landing-plane* ]]; then
        harness_pass "doctor entrypoint dispatches landing-plane, provenance, notifications and dash"
    else
        harness_fail "doctor entrypoint dispatches landing-plane, provenance, notifications and dash" "failed:$failures"
    fi
}

test_doctor_subcommand_help_flags_exit_zero() {
    # `acfs undo --help` errored "Unknown option" and `acfs session --help`
    # printed "Unknown session command" with exit 1. Installed as `acfs`,
    # a bare `acfs --help` printed only doctor's flags instead of the command
    # list that `acfs -h` and the zsh wrapper show.
    local cmd="" output="" failures="" link_dir=""
    for cmd in "undo:Usage: acfs undo" "session:Usage: acfs session"; do
        if ! output="$(bash "$DOCTOR_SH" "${cmd%%:*}" --help 2>&1)" || [[ "$output" != *"${cmd#*:}"* ]]; then
            failures+=" ${cmd%%:*}"
        fi
    done
    setup_mock_env
    link_dir="$TEST_HOME/bin"
    mkdir -p "$link_dir"
    ln -s "$DOCTOR_SH" "$link_dir/acfs"
    output="$(bash "$link_dir/acfs" --help 2>&1)" || failures+=" acfs--help(exit)"
    [[ "$output" == *"Commands:"*"landing-plane"* ]] || failures+=" acfs--help"
    output="$(bash "$link_dir/acfs" doctor --help 2>&1)" || failures+=" acfs-doctor--help(exit)"
    [[ "$output" == "Usage: acfs doctor"* ]] || failures+=" acfs-doctor--help"
    if [[ -z "$failures" ]]; then
        harness_pass "acfs/undo/session --help print the right usage and exit 0"
    else
        harness_fail "acfs/undo/session --help print the right usage and exit 0" "failed:$failures"
    fi

    cleanup_mock_env
}

test_doctor_session_help_anywhere_never_exports() {
    # #484 class: `acfs session export FILE -o OUT --help` warned about the
    # unknown option and still ran the export over OUT, and `acfs session
    # recent --help` silently dropped the flag and exported. A help flag
    # anywhere after the session command must only print usage.
    setup_mock_env

    local fake_bin="$TEST_HOME/fake-bin"
    local marker="$TEST_HOME/cass-called"
    local session_file="$TEST_HOME/session.jsonl"
    local out="$TEST_HOME/exported.json"
    local output="" failures="" case_args=""

    mkdir -p "$fake_bin"
    printf '{"type":"session_meta"}\n' > "$session_file"
    cat > "$fake_bin/cass" <<EOF
#!/usr/bin/env bash
printf 'called\n' >> "$marker"
printf '{"schema_version":1,"session_id":"1","agent":"codex","stats":{"turns":1}}\n'
EOF
    chmod +x "$fake_bin/cass"

    for case_args in "export $session_file --output $out --help" "export $session_file -h" \
        "recent --help" "recent --workspace $TEST_HOME -h" "list --json --help" \
        "export /remote/missing.jsonl --source-id workstation --conversation-id 42 --cass-db $TEST_HOME/archive.db --output $out --help" \
        "recent --cass-db $TEST_HOME/archive.db --cass-data-dir $TEST_HOME/archive --help" \
        "import $session_file --dry-run --help" "show abc --help"; do
        # shellcheck disable=SC2086 # split the case into words on purpose
        if ! output="$(HOME="$TEST_HOME" PATH="$fake_bin:$PATH" bash "$DOCTOR_SH" session $case_args 2>&1)"; then
            failures+=" exit<$case_args>"
        fi
        [[ "$output" == "Usage: acfs session"* ]] || failures+=" usage<$case_args>"
    done
    [[ ! -e "$out" ]] || failures+=" exported"
    [[ ! -e "$marker" ]] || failures+=" cass-called"

    # An unknown `recent` option is now an error instead of being dropped.
    if output="$(HOME="$TEST_HOME" PATH="$fake_bin:$PATH" bash "$DOCTOR_SH" session recent --bogus 2>&1)"; then
        failures+=" recent-bogus-accepted"
    fi
    [[ ! -e "$marker" ]] || failures+=" recent-bogus-exported"

    for case_args in "recent --cass-db" "recent --cass-data-dir --format json"; do
        # shellcheck disable=SC2086 # split the case into words on purpose
        if output="$(HOME="$TEST_HOME" PATH="$fake_bin:$PATH" bash "$DOCTOR_SH" session $case_args 2>&1)"; then
            failures+=" missing-archive-path-accepted<$case_args>"
        fi
    done
    [[ ! -e "$marker" ]] || failures+=" missing-archive-path-exported"

    if [[ -z "$failures" ]]; then
        harness_pass "acfs session <cmd> ... --help prints usage and never exports (#484)"
    else
        harness_fail "acfs session <cmd> ... --help prints usage and never exports (#484)" \
            "failures:$failures output=$output"
    fi

    cleanup_mock_env
}

test_doctor_dispatch_keeps_caller_path() {
    # doctor.sh sources the generated doctor_checks.sh, whose header exports
    # root's /usr/sbin:/usr/bin:/sbin:/bin. Leaked into the dispatcher, that
    # PATH made every helper exec'd afterwards (swarm doctor/status, ...)
    # report per-user tools such as am, br and ntm as unavailable.
    local work="" fake_bin="" fake_status="" seen_path=""
    setup_mock_env
    work="$TEST_HOME"
    fake_bin="$work/user-bin"
    fake_status="$work/fake_swarm_status.sh"
    mkdir -p "$fake_bin"
    cat > "$fake_status" <<EOF
printf '%s\n' "\$PATH" > "$work/seen_path"
printf '{}\n'
EOF
    PATH="$fake_bin:$PATH" ACFS_SWARM_STATUS_SCRIPT="$fake_status" \
        bash "$DOCTOR_SH" swarm doctor --json >/dev/null 2>&1 || true
    seen_path="$(cat "$work/seen_path" 2>/dev/null || true)"
    if [[ ":$seen_path:" == *":$fake_bin:"* ]]; then
        harness_pass "doctor dispatch keeps a non-root caller's PATH for helpers"
    else
        harness_fail "doctor dispatch keeps a non-root caller's PATH for helpers" "helper saw PATH=${seen_path:-<nothing recorded>}"
    fi

    cleanup_mock_env
}

test_doctor_entrypoint_dispatches_helper_commands() {
    setup_mock_env

    local status_output
    status_output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" bash "$DOCTOR_SH" status --short)

    local changelog_output
    changelog_output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" ACFS_REPO="$TEST_REPO" bash "$DOCTOR_SH" changelog --all --json)

    # This test is about dispatch. doctor.sh resolves the invoking user's
    # context from passwd rather than $HOME and refuses a TARGET_HOME for an
    # unknown user (poisoned-context hardening, covered by other tests), so it
    # cannot forward the fixture's "tester" context. Use a context-free module
    # helper here so the module count proves the dispatch and helper wiring.
    local dispatch_helpers="$TEST_HOME/dispatch_install_helpers.sh"
    cat > "$dispatch_helpers" <<'EOF'
acfs_module_is_installed() {
    [[ "$1" == "alpha" || "$1" == 'module "beta" \\ path' ]]
}
EOF
    local export_output
    export_output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" \
        ACFS_INSTALL_HELPERS_SH="$dispatch_helpers" \
        ACFS_MANIFEST_INDEX_SH="$TEST_MANIFEST_INDEX" \
        bash "$DOCTOR_SH" export-config --json)

    if [[ -n "$status_output" ]] \
        && printf '%s\n' "$changelog_output" | jq -e '.changes | length == 2' >/dev/null 2>&1 \
        && printf '%s\n' "$export_output" | jq -e '.modules | length == 2' >/dev/null 2>&1; then
        harness_pass "doctor entrypoint dispatches status, changelog, and export-config"
    else
        harness_fail "doctor entrypoint dispatches status, changelog, and export-config"
    fi

    cleanup_mock_env
}

mark_state_checkpoint_complete() {
    local sf=""
    for sf in "$@"; do
        [[ -f "$sf" ]] || continue
        jq 'del(.current_phase, .current_step) | .completed_phases = ["finalize"]' "$sf" > "$sf.tmp" && mv "$sf.tmp" "$sf"
    done
}

test_status_uses_installed_layout_under_root_home() {
    setup_installed_layout_env
    mark_state_checkpoint_complete "$TEST_INSTALLED_ACFS/state.json"
    setup_poisoned_acfs_home

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/status.sh" --json)

    if printf '%s\n' "$output" | jq -e '.status == "ok" and .last_update == "2026-03-10T12:34:56Z" and (.errors | length == 0)' >/dev/null 2>&1; then
        harness_pass "status resolves installed layout and target-user PATH under root home"
    else
        harness_fail "status resolves installed layout and target-user PATH under root home" "$output"
    fi

    cleanup_mock_env
}

test_status_uses_explicit_target_home_when_state_is_missing() {
    setup_system_state_target_home_env
    rm -f "$TEST_INSTALLED_ACFS/state.json" "$TEST_SYSTEM_STATE_FILE"

    local output=""
    local expected=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="tester"         TARGET_HOME="$TEST_TARGET_HOME"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_STATUS_SCRIPT="$STATUS_SH"         bash -lc '
            source "$TEST_STATUS_SCRIPT"
            _status_prepare_context
            printf "user=%s\nhome=%s\nacfs=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "${_ACFS_HOME:-}"
        ' 2>/dev/null)
    expected=$'user=tester
home='"$TEST_TARGET_HOME"$'
acfs='"$TEST_INSTALLED_ACFS"

    if [[ "$output" == "$expected" ]]; then
        harness_pass "status uses explicit target home when state is missing"
    else
        harness_fail "status uses explicit target home when state is missing" "$output"
    fi

    cleanup_mock_env
}

test_status_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved() {
    setup_installed_layout_env
    rm -f "$TEST_INSTALLED_ACFS/state.json"

    local missing_target_home="$TEST_HOME/missing-target-home"
    local output=""
    local expected=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="ghost"         TARGET_HOME="$missing_target_home"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_STATUS_SCRIPT="$STATUS_SH"         bash -lc '
            source "$TEST_STATUS_SCRIPT"
            _status_prepare_context
            printf "user=%s\nhome=%s\nacfs=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "${_ACFS_HOME:-}"
        ' 2>/dev/null)
    expected=$'user=ghost
home='"$missing_target_home"$'
acfs='

    if [[ "$output" == "$expected" ]]; then
        harness_pass "status does not fall back to current home when explicit target is unresolved"
    else
        harness_fail "status does not fall back to current home when explicit target is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_status_ignores_current_shell_only_binaries() {
    setup_installed_layout_env

    rm -f \
        "$TEST_TARGET_HOME/.local/bin/claude" \
        "$TEST_TARGET_HOME/.local/bin/codex" \
        "$TEST_TARGET_HOME/.local/bin/gemini" \
        "$TEST_TARGET_HOME/.local/bin/ntm"

    write_fake_command "$TEST_FAKE_BIN/claude" "claude 9.9.9"
    write_fake_command "$TEST_FAKE_BIN/codex" "codex 9.9.9"
    write_fake_command "$TEST_FAKE_BIN/agy" "agy 9.9.9"
    write_fake_command "$TEST_FAKE_BIN/gemini" "gemini 9.9.9"
    write_fake_command "$TEST_FAKE_BIN/ntm" "ntm 9.9.9"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TEST_STATUS_SCRIPT="$STATUS_SH" bash -lc '
            source "$TEST_STATUS_SCRIPT"
            _status_prepare_context
            printf "claude=%s\ncodex=%s\nagy=%s\ngemini=%s\nntm=%s\n" \
                "$(_status_binary_path claude 2>/dev/null || true)" \
                "$(_status_binary_path codex 2>/dev/null || true)" \
                "$(_status_binary_path agy 2>/dev/null || true)" \
                "$(_status_binary_path gemini 2>/dev/null || true)" \
                "$(_status_binary_path ntm 2>/dev/null || true)"
        ' 2>/dev/null)

    if [[ "$output" != *"$TEST_FAKE_BIN/claude"* ]] \
        && [[ "$output" != *"$TEST_FAKE_BIN/codex"* ]] \
        && [[ "$output" != *"$TEST_FAKE_BIN/agy"* ]] \
        && [[ "$output" != *"$TEST_FAKE_BIN/gemini"* ]] \
        && [[ "$output" != *"$TEST_FAKE_BIN/ntm"* ]]; then
        harness_pass "status ignores current-shell-only binaries"
    else
        harness_fail "status ignores current-shell-only binaries" "$output"
    fi

    cleanup_mock_env
}

test_status_binary_path_ignores_other_user_home_bin_dir_from_state() {
    setup_cross_home_bin_dir_env

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$STALE_HOME/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
EOF
    write_fake_command "$STALE_HOME/.local/bin/claude" "claude stale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" TEST_STATUS_SCRIPT="$STATUS_SH" bash -lc 'source "$TEST_STATUS_SCRIPT"; _status_prepare_context; _status_binary_path claude' 2>/dev/null)

    if [[ "$output" == "$TEST_TARGET_HOME/.local/bin/claude" ]]; then
        harness_pass "status binary path ignores other-user home bin_dir from state"
    else
        harness_fail "status binary path ignores other-user home bin_dir from state" "$output"
    fi

    cleanup_mock_env
}

test_status_uses_persisted_bin_dir_over_poisoned_env_bin_dir() {
    setup_installed_layout_env

    local custom_bin="$TEST_HOME/custom-bin"
    mkdir -p "$custom_bin"
    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$custom_bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "completed_phases": ["finalize"]
}
EOF

    rm -f "$TEST_TARGET_HOME/.local/bin/claude"
    rm -f "$TEST_TARGET_HOME/.local/bin/codex"
    rm -f "$TEST_TARGET_HOME/.local/bin/gemini"
    rm -f "$TEST_TARGET_HOME/.local/bin/ntm"
    write_fake_command "$custom_bin/claude" "claude 1.2.3"
    write_fake_command "$custom_bin/codex" "codex 1.2.3"
    write_fake_command "$custom_bin/agy" "agy 1.2.3"
    write_fake_command "$custom_bin/gemini" "gemini 1.2.3"
    write_fake_command "$custom_bin/ntm" "ntm 1.2.3"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_BIN_DIR="$TEST_FAKE_BIN" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash "$TEST_INSTALLED_ACFS/scripts/lib/status.sh" --json)

    if printf '%s\n' "$output" | jq -e '
        .status == "ok" and
        ((.warnings | index("missing: claude")) == null)
    ' >/dev/null 2>&1; then
        harness_pass "status prefers persisted bin_dir over poisoned env bin_dir"
    else
        harness_fail "status prefers persisted bin_dir over poisoned env bin_dir" "$output"
    fi

    cleanup_mock_env
}

test_status_prefers_resolved_install_state_over_stale_system_state_for_target_context() {
    setup_installed_layout_env

    TEST_SYSTEM_STATE_FILE="$TEST_HOME/system-state/state.json"
    mkdir -p "$(dirname "$TEST_SYSTEM_STATE_FILE")"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$TEST_TARGET_HOME/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
EOF

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "staleuser",
  "target_home": "$TEST_HOME/users/stale",
  "bin_dir": "$TEST_HOME/stale-bin",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z"
}
EOF

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" TEST_STATUS_SCRIPT="$TEST_INSTALLED_ACFS/scripts/lib/status.sh" bash -lc '
            source "$TEST_STATUS_SCRIPT"
            _status_prepare_context
            printf "user=%s\nhome=%s\nstate=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "$(_status_resolve_state_file)"
        ' 2>/dev/null)

    if [[ "$output" == *"user=tester"* ]] && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]] && [[ "$output" == *"state=$TEST_INSTALLED_ACFS/state.json"* ]]; then
        harness_pass "status prefers resolved install state over stale system state for target context"
    else
        harness_fail "status prefers resolved install state over stale system state for target context" "$output"
    fi

    cleanup_mock_env
}

test_status_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home() {
    setup_system_state_target_home_env

    local stale_home="$TEST_HOME/stale-home"
    mkdir -p "$stale_home"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "staleuser",
  "target_home": "$stale_home",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "staleuser",
  "target_home": "$stale_home",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF

    cat > "$TEST_FAKE_BIN/getent" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == "passwd" ]] && [[ "\$#" -eq 1 ]]; then
    echo "tester:x:1000:1000::${TEST_TARGET_HOME}:/bin/bash"
    echo "staleuser:x:1001:1001::${stale_home}:/bin/bash"
    exit 0
fi
if [[ "\$1" == "passwd" ]] && [[ "\$2" == "tester" ]]; then
    echo "tester:x:1000:1000::${TEST_TARGET_HOME}:/bin/bash"
    exit 0
fi
if [[ "\$1" == "passwd" ]] && [[ "\$2" == "staleuser" ]]; then
    echo "staleuser:x:1001:1001::${stale_home}:/bin/bash"
    exit 0
fi
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         ACFS_HOME="$TEST_INSTALLED_ACFS"         ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_STATUS_SCRIPT="$STATUS_SH"         bash -lc '
            source "$TEST_STATUS_SCRIPT"
            _status_prepare_context
            printf "user=%s\nhome=%s\nstate=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "$(_status_resolve_state_file)"
        ' 2>/dev/null)

    if [[ "$output" != *"user=staleuser"* ]] && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]] && [[ "$output" == *"state=$TEST_INSTALLED_ACFS/state.json"* ]]; then
        harness_pass "status prefers live home-adjacent ACFS path over stale state target_home"
    else
        harness_fail "status prefers live home-adjacent ACFS path over stale state target_home" "$output"
    fi

    cleanup_mock_env
}

test_status_uses_system_state_when_user_state_missing() {
    setup_system_state_only_env
    mark_state_checkpoint_complete "$TEST_SYSTEM_STATE_FILE"

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/status.sh" --json)

    if printf '%s\n' "$output" | jq -e '.status == "ok" and .last_update == "2026-03-10T12:34:56Z" and (.errors | length == 0)' >/dev/null 2>&1; then
        harness_pass "status falls back to system state when user state is missing"
    else
        harness_fail "status falls back to system state when user state is missing" "$output"
    fi

    cleanup_mock_env
}

test_status_uses_system_state_target_home_when_getent_unavailable() {
    setup_system_state_target_home_env
    mark_state_checkpoint_complete "$TEST_INSTALLED_ACFS/state.json" "$TEST_SYSTEM_STATE_FILE"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$STATUS_SH" --json)

    if printf '%s\n' "$output" | jq -e '.status == "ok" and .last_update == "2026-03-10T12:34:56Z" and (.errors | length == 0)' >/dev/null 2>&1; then
        harness_pass "status uses target_home from system state when getent is unavailable"
    else
        harness_fail "status uses target_home from system state when getent is unavailable" "$output"
    fi

    cleanup_mock_env
}

test_status_repo_local_ignores_poisoned_explicit_acfs_home() {
    setup_system_state_target_home_env
    mark_state_checkpoint_complete "$TEST_INSTALLED_ACFS/state.json" "$TEST_SYSTEM_STATE_FILE"
    setup_poisoned_acfs_home

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$STATUS_SH" --json)

    if printf '%s\n' "$output" | jq -e '.status == "ok" and .last_update == "2026-03-10T12:34:56Z" and (.errors | length == 0)' >/dev/null 2>&1; then
        harness_pass "status repo-local script ignores poisoned explicit ACFS_HOME"
    else
        harness_fail "status repo-local script ignores poisoned explicit ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_status_repo_local_prefers_system_state_target_user_over_stale_installed_state() {
    setup_system_state_target_home_env
    poison_installed_target_user

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF

    # Core tools that exist only in tester's home. Status also searches system
    # dirs, so host inventory must not decide the result: assert that these
    # target-home tools are found, not an absolute tool count.
    printf '#!/bin/sh\nexit 0\n' > "$TEST_TARGET_HOME/.cargo/bin/cargo"
    printf '#!/bin/sh\nexit 0\n' > "$TEST_TARGET_HOME/.local/bin/claude"
    chmod +x "$TEST_TARGET_HOME/.cargo/bin/cargo" "$TEST_TARGET_HOME/.local/bin/claude"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" TEST_TARGET_HOME="$TEST_TARGET_HOME" \
        TEST_STATUS_SCRIPT="$STATUS_SH" PATH="/usr/bin:/bin" \
        bash -lc '
            source "$TEST_STATUS_SCRIPT"
            _status_getent_passwd_entry() {
                if [[ "${1:-}" == "tester" ]]; then
                    printf "tester:x:1000:1000::%s:/bin/bash\n" "$TEST_TARGET_HOME"
                    return 0
                fi
                return 2
            }
            status_main --json || true
        ')

    if printf '%s\n' "$output" | jq -e '
        (.status == "ok" or .status == "warn") and
        (.warnings | index("missing: cargo") == null and index("missing: claude") == null) and
        (.errors | length == 0)
    ' >/dev/null 2>&1; then
        harness_pass "status repo-local prefers system-state target_user over stale installed state"
    else
        harness_fail "status repo-local prefers system-state target_user over stale installed state" "$output"
    fi

    cleanup_mock_env
}

test_status_can_be_sourced_without_running_main() {
    setup_mock_env

    local output=""
    output=$(HOME="$TEST_HOME"         TEST_STATUS_SCRIPT="$STATUS_SH"         bash -lc '
            set +e +u
            set +o pipefail
            HOME=relative-home
            set -- --bogus keep
            source "$TEST_STATUS_SCRIPT"
            if [[ $- == *e* || $- == *u* ]]; then
                printf "bad-shell-flags:%s\n" "$-"
                exit 1
            fi
            if shopt -qo pipefail; then
                printf "bad-shell-flags:pipefail\n"
                exit 1
            fi
            script_dir_set=unset
            [[ -v SCRIPT_DIR ]] && script_dir_set=set
            declare -F status_main >/dev/null
            printf "%s|%s|%s|%s|%s\n" "$HOME" "$#" "$1" "$2" "$script_dir_set"
        ' 2>/dev/null)

    if [[ "$output" == "relative-home|2|--bogus|keep|unset" ]]; then
        harness_pass "status can be sourced without leaking script path state"
    else
        harness_fail "status can be sourced without leaking script path state" "$output"
    fi

    cleanup_mock_env
}
test_status_resolves_the_bin_dir_once_per_run() {
    # Each of the 23 tool lookups re-read the state file's bin_dir (~20 ms
    # apiece, most of a ~0.9 s run). The lookups now share one resolution,
    # and a sourcing caller is left without a cached value afterwards.
    setup_mock_env

    local calls_file="$TEST_HOME/bin-dir-calls" output=""
    output=$(HOME="$TEST_HOME" TARGET_HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" TEST_STATUS_SCRIPT="$STATUS_SH" CALLS_FILE="$calls_file" \
        bash -c '
            source "$TEST_STATUS_SCRIPT"
            eval "$(declare -f _status_preferred_bin_dir | sed "1s/_status_preferred_bin_dir/_real_preferred_bin_dir/")"
            _status_preferred_bin_dir() { echo x >> "$CALLS_FILE"; _real_preferred_bin_dir "$@"; }
            status_main --json >/dev/null 2>&1 || true
            printf "cache=[%s|%s]\n" "$_STATUS_BIN_DIR_CACHE_HOME" "$_STATUS_BIN_DIR_CACHE"
        ' 2>/dev/null)

    # One call primes the tool-lookup cache; the other is the one-time PATH
    # setup in _status_prepare_context. Without the cache it was 25.
    local calls=0
    [[ -f "$calls_file" ]] && calls="$(wc -l < "$calls_file" | tr -d ' ')"
    if [[ "$calls" -ge 1 && "$calls" -le 2 && "$output" == "cache=[|]" ]]; then
        harness_pass "status resolves the bin dir once per run and clears it after"
    else
        harness_fail "status resolves the bin dir once per run and clears it after" "calls=$calls output=$output"
    fi

    cleanup_mock_env
}

test_status_ignores_relative_home_state_trap() {
    setup_system_state_target_home_only_env
    setup_relative_home_trap

    cat > "$STALE_HOME/.acfs/state.json" <<'JSON'
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "/trap/home",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z"
}
JSON
    printf '9.9.9\n' > "$STALE_HOME/.acfs/VERSION"

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$RELATIVE_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash "$STATUS_SH" --json)

    if printf '%s\n' "$output" | jq -e '.last_update == "2026-03-10T12:34:56Z" and (.errors | length == 0)' >/dev/null 2>&1; then
        harness_pass "status ignores relative HOME state trap"
    else
        harness_fail "status ignores relative HOME state trap" "$output"
    fi

    cleanup_mock_env
}

test_changelog_uses_installed_layout_under_root_home() {
    setup_installed_layout_env
    setup_poisoned_acfs_home

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/changelog.sh" --json)

    if printf '%s\n' "$output" | jq -e '.changes | (length == 1 and .[0].version == "2.0.0")' >/dev/null 2>&1; then
        harness_pass "changelog uses installed-layout state under root home"
    else
        harness_fail "changelog uses installed-layout state under root home" "$output"
    fi

    cleanup_mock_env
}

test_changelog_uses_system_state_when_user_state_missing() {
    setup_system_state_only_env

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/changelog.sh" --json)

    if printf '%s\n' "$output" | jq -e '.changes | (length == 1 and .[0].version == "2.0.0")' >/dev/null 2>&1; then
        harness_pass "changelog falls back to system state when user state is missing"
    else
        harness_fail "changelog falls back to system state when user state is missing" "$output"
    fi

    cleanup_mock_env
}

test_changelog_uses_system_state_target_home_when_getent_unavailable() {
    setup_system_state_target_home_env

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$CHANGELOG_SH" --json)

    if printf '%s\n' "$output" | jq -e '.changes | (length == 1 and .[0].version == "2.0.0")' >/dev/null 2>&1; then
        harness_pass "changelog uses target_home from system state when getent is unavailable"
    else
        harness_fail "changelog uses target_home from system state when getent is unavailable" "$output"
    fi

    cleanup_mock_env
}


test_changelog_uses_explicit_target_home_when_state_is_missing() {
    setup_system_state_target_home_env
    rm -f "$TEST_SYSTEM_STATE_FILE"

    local output=""
    local expected=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_USER="tester" TARGET_HOME="$TEST_TARGET_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TEST_CHANGELOG_SCRIPT="$CHANGELOG_SH" \
        bash -lc '
            source "$TEST_CHANGELOG_SCRIPT"
            refresh_changelog_paths
            printf "acfs=%s\nstate=%s\nfile=%s\n" "${_CHANGELOG_ACFS_HOME:-}" "$(resolve_changelog_state_file 2>/dev/null || true)" "$(find_changelog 2>/dev/null || true)"
        ' 2>/dev/null)
    expected=$'acfs='"$TEST_TARGET_HOME"$'/.acfs\nstate='"$TEST_TARGET_HOME"$'/.acfs/state.json\nfile='"$TEST_TARGET_HOME"$'/.acfs/CHANGELOG.md'

    if [[ "$output" == "$expected" ]]; then
        harness_pass "changelog uses explicit target home when state is missing"
    else
        harness_fail "changelog uses explicit target home when state is missing" "$output"
    fi

    cleanup_mock_env
}

test_changelog_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved() {
    setup_installed_layout_env

    mkdir -p "$TEST_ROOT_HOME/.acfs"
    cat > "$TEST_ROOT_HOME/.acfs/state.json" <<'JSON'
{
  "target_user": "root",
  "target_home": "/trap/root-home"
}
JSON
    cat > "$TEST_ROOT_HOME/.acfs/CHANGELOG.md" <<'EOF'
# Changelog

## [9.9.9] - 2030-01-01

### Added
- Trap entry
EOF

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_USER="ghost" TARGET_HOME="$TEST_HOME/missing-target-home" \
        ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TEST_CHANGELOG_SCRIPT="$CHANGELOG_SH" \
        bash -lc '
            source "$TEST_CHANGELOG_SCRIPT"
            refresh_changelog_paths
            printf "acfs=%s\nstate=%s\nfile=%s\n" "${_CHANGELOG_ACFS_HOME:-}" "$(resolve_changelog_state_file 2>/dev/null || true)" "$(find_changelog 2>/dev/null || true)"
        ' 2>/dev/null)

    if [[ "$output" == $'acfs=\nstate=\nfile=' ]]; then
        harness_pass "changelog does not fall back to current home when explicit target is unresolved"
    else
        harness_fail "changelog does not fall back to current home when explicit target is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_changelog_repo_local_ignores_poisoned_explicit_acfs_home() {
    setup_system_state_target_home_env
    setup_poisoned_acfs_home

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$CHANGELOG_SH" --json)

    if printf '%s\n' "$output" | jq -e '.changes | (length == 1 and .[0].version == "2.0.0")' >/dev/null 2>&1; then
        harness_pass "changelog repo-local script ignores poisoned explicit ACFS_HOME"
    else
        harness_fail "changelog repo-local script ignores poisoned explicit ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_changelog_ignores_relative_home_trap() {
    setup_system_state_target_home_only_env
    setup_relative_home_trap

    cat > "$STALE_HOME/.acfs/CHANGELOG.md" <<'EOF'
# Changelog

## [9.9.9] - 2030-01-01

### Added
- Trap entry
EOF

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$RELATIVE_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash "$CHANGELOG_SH" --json)

    if printf '%s\n' "$output" | jq -e '.changes | (length == 1 and .[0].version == "2.0.0")' >/dev/null 2>&1; then
        harness_pass "changelog ignores relative HOME trap"
    else
        harness_fail "changelog ignores relative HOME trap" "$output"
    fi

    cleanup_mock_env
}

test_changelog_can_be_sourced_without_leaking_install_context() {
    local output=""

    output=$(HOME='relative-home' bash -c '
        set +e +u
        set +o pipefail
        set -- --bogus keep
        source "'$CHANGELOG_SH'" >/dev/null 2>&1
        errexit=off
        nounset=off
        pipefail_state=off
        acfs_home_set=unset
        acfs_repo_set=unset
        color_set=unset
        [[ $- == *e* ]] && errexit=on
        [[ $- == *u* ]] && nounset=on
        if shopt -qo pipefail 2>/dev/null; then
            pipefail_state=on
        fi
        [[ -v ACFS_HOME ]] && acfs_home_set=set
        [[ -v ACFS_REPO ]] && acfs_repo_set=set
        [[ -v C_RESET ]] && color_set=set
        printf "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n" "$HOME" "$errexit" "$nounset" "$pipefail_state" "$#" "$1" "$2" "$acfs_home_set" "$acfs_repo_set" "$color_set"
    ' 2>/dev/null)

    if [[ "$output" == "relative-home|off|off|off|2|--bogus|keep|unset|unset|unset" ]]; then
        harness_pass "changelog can be sourced without leaking install context"
    else
        harness_fail "changelog can be sourced without leaking install context" "$output"
    fi
}

test_changelog_sourced_helper_uses_cached_current_home_when_runtime_home_is_poisoned() {
    setup_mock_env

    local current_user=""
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    local output=""
    output=$(HOME="$TEST_HOME" CURRENT_USER="$current_user" TEST_CHANGELOG_SCRIPT="$CHANGELOG_SH"         bash -c '
            source "$TEST_CHANGELOG_SCRIPT" >/dev/null 2>&1
            HOME=relative-home
            getent() { return 127; }
            printf "%s\n" "$(changelog_home_for_user "$CURRENT_USER" 2>/dev/null || true)"
        ' 2>/dev/null)

    if [[ "$output" == "$TEST_HOME" ]]; then
        harness_pass "changelog sourced helper uses cached current home when runtime HOME is poisoned"
    else
        harness_fail "changelog sourced helper uses cached current home when runtime HOME is poisoned" "$output"
    fi

    cleanup_mock_env
}

test_export_config_uses_installed_layout_under_root_home() {
    setup_installed_layout_env

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_INSTALL_HELPERS_SH="$TEST_INSTALLED_HELPERS" \
        ACFS_MANIFEST_INDEX_SH="$TEST_INSTALLED_MANIFEST_INDEX" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/export-config.sh" --json)

    if printf '%s\n' "$output" | jq -e '.metadata.acfs_version == "2.0.0" and .settings.mode == "safe" and .tools.bun.version == "1.2.3" and .agents.claude.version == "1.2.3" and (.modules | length == 2)' >/dev/null 2>&1; then
        harness_pass "export-config uses installed-layout state and target-user PATH under root home"
    else
        harness_fail "export-config uses installed-layout state and target-user PATH under root home" "$output"
    fi

    cleanup_mock_env
}

test_export_config_uses_explicit_target_home_when_state_is_missing() {
    setup_system_state_target_home_env
    rm -f "$TEST_INSTALLED_ACFS/state.json" "$TEST_SYSTEM_STATE_FILE"

    local output=""
    local expected=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="tester"         TARGET_HOME="$TEST_TARGET_HOME"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_EXPORT_SCRIPT="$EXPORT_CONFIG_SH"         bash -lc '
            source "$TEST_EXPORT_SCRIPT"
            prepare_target_context
            printf "user=%s\nhome=%s\nacfs=%s\nstate=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "${_EXPORT_ACFS_HOME:-}" "${_EXPORT_STATE_FILE:-}"
        ' 2>/dev/null)
    expected=$'user=tester
home='"$TEST_TARGET_HOME"$'
acfs='"$TEST_INSTALLED_ACFS"$'
state='"$TEST_INSTALLED_ACFS/state.json"

    if [[ "$output" == "$expected" ]]; then
        harness_pass "export-config uses explicit target home when state is missing"
    else
        harness_fail "export-config uses explicit target home when state is missing" "$output"
    fi

    cleanup_mock_env
}

test_export_config_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved() {
    setup_installed_layout_env
    rm -f "$TEST_INSTALLED_ACFS/state.json"

    local missing_target_home="$TEST_HOME/missing-target-home"
    local output=""
    local expected=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="ghost"         TARGET_HOME="$missing_target_home"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_EXPORT_SCRIPT="$EXPORT_CONFIG_SH"         bash -lc '
            source "$TEST_EXPORT_SCRIPT"
            prepare_target_context
            printf "user=%s\nhome=%s\nacfs=%s\nstate=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "${_EXPORT_ACFS_HOME:-}" "${_EXPORT_STATE_FILE:-}"
        ' 2>/dev/null)
    expected=$'user=ghost
home='"$missing_target_home"$'
acfs=
state='

    if [[ "$output" == "$expected" ]]; then
        harness_pass "export-config does not fall back to current home when explicit target is unresolved"
    else
        harness_fail "export-config does not fall back to current home when explicit target is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_export_config_installed_script_ignores_poisoned_explicit_acfs_home() {
    setup_installed_layout_env

    local poisoned_acfs_home="$TEST_HOME/poisoned/.acfs"
    mkdir -p "$poisoned_acfs_home"

    cat > "$poisoned_acfs_home/state.json" <<'JSON'
{
  "mode": "poison",
  "target_user": "tester",
  "target_home": "/poison/home",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z"
}
JSON
    printf '9.9.9\n' > "$poisoned_acfs_home/VERSION"

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$poisoned_acfs_home" \
        ACFS_INSTALL_HELPERS_SH="$TEST_INSTALLED_HELPERS" \
        ACFS_MANIFEST_INDEX_SH="$TEST_INSTALLED_MANIFEST_INDEX" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/export-config.sh" --json)

    if printf '%s\n' "$output" | jq -e '.metadata.acfs_version == "2.0.0" and .settings.mode == "safe" and .tools.bun.version == "1.2.3" and .agents.claude.version == "1.2.3" and (.modules | length == 2)' >/dev/null 2>&1; then
        harness_pass "export-config installed script ignores poisoned explicit ACFS_HOME"
    else
        harness_fail "export-config installed script ignores poisoned explicit ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_export_config_uses_system_state_when_user_state_missing() {
    setup_system_state_only_env

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        ACFS_INSTALL_HELPERS_SH="$TEST_INSTALLED_HELPERS" \
        ACFS_MANIFEST_INDEX_SH="$TEST_INSTALLED_MANIFEST_INDEX" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/export-config.sh" --json)

    if printf '%s\n' "$output" | jq -e '.metadata.acfs_version == "2.0.0" and .settings.mode == "safe" and .tools.bun.version == "1.2.3" and .agents.claude.version == "1.2.3" and (.modules | length == 2)' >/dev/null 2>&1; then
        harness_pass "export-config falls back to system state when user state is missing"
    else
        harness_fail "export-config falls back to system state when user state is missing" "$output"
    fi

    cleanup_mock_env
}

test_export_config_uses_system_state_target_home_when_getent_unavailable() {
    setup_system_state_target_home_env

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        ACFS_INSTALL_HELPERS_SH="$TEST_INSTALLED_HELPERS" ACFS_MANIFEST_INDEX_SH="$TEST_INSTALLED_MANIFEST_INDEX" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$EXPORT_CONFIG_SH" --json)

    if printf '%s\n' "$output" | jq -e '
        .metadata.acfs_version == "2.0.0" and
        (.modules | length) == 2 and
        .modules == ["alpha", "module \"beta\" \\\\ path"] and
        .tools.bun.version == "1.2.3" and
        .agents.claude.version == "1.2.3"
    ' >/dev/null 2>&1; then
        harness_pass "export-config uses target_home from system state when getent is unavailable"
    else
        harness_fail "export-config uses target_home from system state when getent is unavailable" "$output"
    fi

    cleanup_mock_env
}

test_export_config_repo_local_ignores_poisoned_explicit_acfs_home() {
    setup_system_state_target_home_env
    setup_poisoned_acfs_home

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        ACFS_INSTALL_HELPERS_SH="$TEST_INSTALLED_HELPERS" \
        ACFS_MANIFEST_INDEX_SH="$TEST_INSTALLED_MANIFEST_INDEX" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$EXPORT_CONFIG_SH" --json)

    if printf '%s\n' "$output" | jq -e '
        .metadata.acfs_version == "2.0.0" and
        .settings.mode == "safe" and
        (.modules | length) == 2 and
        .modules == ["alpha", "module \"beta\" \\\\ path"] and
        .tools.bun.version == "1.2.3" and
        .agents.claude.version == "1.2.3"
    ' >/dev/null 2>&1; then
        harness_pass "export-config repo-local script ignores poisoned explicit ACFS_HOME"
    else
        harness_fail "export-config repo-local script ignores poisoned explicit ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_export_config_repo_local_prefers_system_state_target_user_over_stale_installed_state() {
    setup_system_state_target_home_env
    poison_installed_target_user

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        ACFS_INSTALL_HELPERS_SH="$TEST_INSTALLED_HELPERS" \
        ACFS_MANIFEST_INDEX_SH="$TEST_INSTALLED_MANIFEST_INDEX" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$EXPORT_CONFIG_SH" --json)

    if printf '%s\n' "$output" | jq -e '
        (.modules | length) == 2 and
        .modules == ["alpha", "module \"beta\" \\\\ path"] and
        .settings.mode == "safe"
    ' >/dev/null 2>&1; then
        harness_pass "export-config repo-local prefers system-state target_user over stale installed state"
    else
        harness_fail "export-config repo-local prefers system-state target_user over stale installed state" "$output"
    fi

    cleanup_mock_env
}

test_export_config_can_be_sourced_without_mutating_caller_env() {
    setup_mock_env

    local output=""
    output=$(HOME="$TEST_HOME"         TEST_EXPORT_CONFIG_SCRIPT="$EXPORT_CONFIG_SH"         bash -lc '
            set +e +u
            set +o pipefail
            HOME=relative-home
            PATH=/usr/bin:/bin
            unset TARGET_HOME TARGET_USER
            set -- --bogus keep
            source "$TEST_EXPORT_CONFIG_SCRIPT"
            if [[ $- == *e* || $- == *u* ]]; then
                printf "bad-shell-flags:%s\n" "$-"
                exit 1
            fi
            if shopt -qo pipefail; then
                printf "bad-shell-flags:pipefail\n"
                exit 1
            fi
            target_home_set=unset
            target_user_set=unset
            acfs_home_set=unset
            script_dir_set=unset
            output_format_set=unset
            output_file_set=unset
            state_file_set=unset
            version_file_set=unset
            helpers_file_set=unset
            manifest_file_set=unset
            [[ -v TARGET_HOME ]] && target_home_set=set
            [[ -v TARGET_USER ]] && target_user_set=set
            [[ -v ACFS_HOME ]] && acfs_home_set=set
            [[ -v SCRIPT_DIR ]] && script_dir_set=set
            [[ -v OUTPUT_FORMAT ]] && output_format_set=set
            [[ -v OUTPUT_FILE ]] && output_file_set=set
            [[ -v STATE_FILE ]] && state_file_set=set
            [[ -v VERSION_FILE ]] && version_file_set=set
            [[ -v INSTALL_HELPERS_FILE ]] && helpers_file_set=set
            [[ -v MANIFEST_INDEX_FILE ]] && manifest_file_set=set
            declare -F export_config_main >/dev/null
            printf "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n" "$HOME" "$#" "$1" "$2" "$PATH" "$target_home_set" "$target_user_set" "$acfs_home_set" "$script_dir_set" "$output_format_set" "$output_file_set" "$state_file_set" "$version_file_set" "$helpers_file_set" "$manifest_file_set"
        ' 2>/dev/null)

    if [[ "$output" == "relative-home|2|--bogus|keep|/usr/bin:/bin|unset|unset|unset|unset|unset|unset|unset|unset|unset|unset" ]]; then
        harness_pass "export-config can be sourced without leaking install context"
    else
        harness_fail "export-config can be sourced without leaking install context" "$output"
    fi

    cleanup_mock_env
}
test_export_config_ignores_relative_home_state_trap() {

    setup_system_state_target_home_only_env
    setup_relative_home_trap

    cat > "$STALE_HOME/.acfs/state.json" <<'JSON'
{
  "mode": "trap",
  "target_user": "tester",
  "target_home": "/trap/home",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z"
}
JSON
    printf '9.9.9\n' > "$STALE_HOME/.acfs/VERSION"

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$RELATIVE_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        ACFS_INSTALL_HELPERS_SH="$TEST_INSTALLED_HELPERS" ACFS_MANIFEST_INDEX_SH="$TEST_INSTALLED_MANIFEST_INDEX" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash "$EXPORT_CONFIG_SH" --json)

    if printf '%s\n' "$output" | jq -e '.metadata.acfs_version == "2.0.0" and .settings.mode == "safe"' >/dev/null 2>&1; then
        harness_pass "export-config ignores relative HOME state trap"
    else
        harness_fail "export-config ignores relative HOME state trap" "$output"
    fi

    cleanup_mock_env
}

test_export_config_does_not_infer_target_home_from_markerless_acfs_home() {
    setup_mock_env

    local bogus_acfs_home="$TEST_HOME/bogus/.acfs"
    mkdir -p "$bogus_acfs_home"

    cat > "$TEST_INSTALL_HELPERS" <<EOF
#!/usr/bin/env bash
acfs_module_is_installed() {
    [[ "\${TARGET_HOME:-}" == "$TEST_HOME/bogus" ]] || return 1
    [[ "\$1" == "alpha" ]]
}
EOF
    chmod +x "$TEST_INSTALL_HELPERS"

    local output=""
    output=$(HOME="relative-home" ACFS_HOME="$bogus_acfs_home" \
        ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json" \
        ACFS_INSTALL_HELPERS_SH="$TEST_INSTALL_HELPERS" ACFS_MANIFEST_INDEX_SH="$TEST_MANIFEST_INDEX" \
        PATH="/usr/bin:/bin" bash "$EXPORT_CONFIG_SH" --json)

    if printf '%s\n' "$output" | jq -e '(.modules | length) == 0' >/dev/null 2>&1; then
        harness_pass "export-config ignores markerless ACFS_HOME target-home inference"
    else
        harness_fail "export-config ignores markerless ACFS_HOME target-home inference" "$output"
    fi

    cleanup_mock_env
}

test_continue_uses_installed_layout_under_root_home() {
    setup_installed_layout_env
    setup_poisoned_acfs_home

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/continue.sh" --status)

    if [[ "$output" == *"Installation in progress"* ]] && [[ "$output" == *"Phase:"*bootstrap* ]]; then
        harness_pass "continue discovers installed-layout state under root home"
    else
        harness_fail "continue discovers installed-layout state under root home" "$output"
    fi

    cleanup_mock_env
}

test_continue_uses_system_state_target_home_when_getent_unavailable() {
    setup_system_state_target_home_env

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TEST_CONTINUE_SCRIPT="$CONTINUE_SH" \
        bash -lc '
            source "$TEST_CONTINUE_SCRIPT"
            get_install_state_file
        ' 2>&1)

    if [[ "$output" == "$TEST_TARGET_HOME/.acfs/state.json" ]]; then
        harness_pass "continue uses target_home from system state when getent is unavailable"
    else
        harness_fail "continue uses target_home from system state when getent is unavailable" "$output"
    fi

    cleanup_mock_env
}


test_continue_uses_explicit_target_home_when_state_is_missing() {
    setup_system_state_target_home_env
    rm -f "$TEST_SYSTEM_STATE_FILE"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_USER="tester" TARGET_HOME="$TEST_TARGET_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TEST_CONTINUE_SCRIPT="$CONTINUE_SH" \
        bash -lc '
            source "$TEST_CONTINUE_SCRIPT"
            get_install_state_file
        ' 2>&1)

    if [[ "$output" == "$TEST_TARGET_HOME/.acfs/state.json" ]]; then
        harness_pass "continue uses explicit target home when state is missing"
    else
        harness_fail "continue uses explicit target home when state is missing" "$output"
    fi

    cleanup_mock_env
}

test_continue_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved() {
    setup_installed_layout_env
    rm -f "$TEST_INSTALLED_ACFS/state.json"

    mkdir -p "$TEST_ROOT_HOME/.acfs"
    cat > "$TEST_ROOT_HOME/.acfs/state.json" <<'JSON'
{
  "target_user": "root",
  "target_home": "/trap/root-home"
}
JSON

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_USER="ghost" TARGET_HOME="$TEST_HOME/missing-target-home" \
        ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TEST_CONTINUE_SCRIPT="$CONTINUE_SH" \
        bash -lc '
            source "$TEST_CONTINUE_SCRIPT"
            printf "%s\n" "$(get_install_state_file 2>/dev/null || true)"
        ' 2>&1)

    if [[ -z "$output" ]]; then
        harness_pass "continue does not fall back to current home when explicit target is unresolved"
    else
        harness_fail "continue does not fall back to current home when explicit target is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_continue_ignores_relative_home_state_trap() {
    setup_system_state_target_home_only_env
    setup_relative_home_trap

    cat > "$STALE_HOME/.acfs/state.json" <<'JSON'
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "/trap/home",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z"
}
JSON

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$RELATIVE_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" TEST_CONTINUE_SCRIPT="$CONTINUE_SH" \
        bash -lc '
            source "$TEST_CONTINUE_SCRIPT"
            get_install_state_file
        ' 2>&1)

    if [[ "$output" == "$TEST_TARGET_HOME/.acfs/state.json" ]]; then
        harness_pass "continue ignores relative HOME state trap"
    else
        harness_fail "continue ignores relative HOME state trap" "$output"
    fi

    cleanup_mock_env
}

test_continue_ignores_generic_install_process_matches() {
    setup_installed_layout_env
    setup_poisoned_acfs_home

    cat > "$TEST_INSTALLED_ACFS/state.json" <<'JSON'
{
  "mode": "safe",
  "target_user": "tester",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
JSON

    cat > "$TEST_FAKE_BIN/pgrep" <<'EOF'
#!/usr/bin/env bash
case "$*" in
    *"bash.*install.sh.*--mode"*|*"bash.*install.sh.*--yes"*|*"bash.*install.sh.*--resume"*|*"bash -s -- .*--resume"*)
    exit 0
    ;;
esac
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/pgrep"

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/continue.sh" --status)

    if [[ "$output" == *"No active installation"* ]] && [[ "$output" != *"Installation in progress"* ]]; then
        harness_pass "continue ignores generic install.sh process matches"
    else
        harness_fail "continue ignores generic install.sh process matches" "$output"
    fi

    cleanup_mock_env
}

test_continue_failed_state_beats_runtime_probe() {
    setup_installed_layout_env
    setup_poisoned_acfs_home

    cat > "$TEST_INSTALLED_ACFS/state.json" <<'JSON'
{
  "mode": "safe",
  "target_user": "tester",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "failed_phase": "agents",
  "failed_step": "install codex"
}
JSON

    cat > "$TEST_FAKE_BIN/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$TEST_FAKE_BIN/pgrep"

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/continue.sh" --status)

    if [[ "$output" == *"Installation failed"* ]] && \
       [[ "$output" == *"install codex"* ]] && \
       [[ "$output" != *"Installation in progress"* ]]; then
        harness_pass "continue failure status beats loose runtime probes"
    else
        harness_fail "continue failure status beats loose runtime probes" "$output"
    fi

    cleanup_mock_env
}

test_continue_failed_state_prints_resume_hint() {
    setup_installed_layout_env
    setup_poisoned_acfs_home

    local resume_cmd="bash ./install.sh --resume --ref 2463b6a6e4338d74502c7bb34cb02ab8ca8e2ad4 --yes"
    cat > "$TEST_INSTALLED_ACFS/state.json" <<JSON
{
  "mode": "safe",
  "target_user": "tester",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "failed_phase": "stack",
  "failed_step": "MCP Agent Mail",
  "resume_hint": "$resume_cmd"
}
JSON

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/continue.sh" --status)

    if [[ "$output" == *"To resume:"* ]] && \
       [[ "$output" == *"$resume_cmd"* ]] && \
       [[ "$output" != *"rerun the installer with --resume"* ]]; then
        harness_pass "continue failed state prints persisted resume hint"
    else
        harness_fail "continue failed state prints persisted resume hint" "$output"
    fi

    cleanup_mock_env
}

test_continue_reports_installed_layout_log_locations() {
    setup_installed_layout_env
    setup_poisoned_acfs_home
    mkdir -p "$TEST_INSTALLED_ACFS/logs"
    printf 'install log\n' > "$TEST_INSTALLED_ACFS/logs/install-20260310.log"

    local output
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/continue.sh" --status)

    if [[ "$output" == *"$TEST_INSTALLED_ACFS/logs/install-20260310.log"* ]]; then
        harness_pass "continue reports installed-layout log paths"
    else
        harness_fail "continue reports installed-layout log paths" "$output"
    fi

    cleanup_mock_env
}

test_continue_live_log_hint_uses_installed_layout_log_dir() {
    setup_installed_layout_env
    setup_poisoned_acfs_home

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash -c '
            source "'"$TEST_INSTALLED_ACFS"'/scripts/lib/continue.sh"
            get_log_root_hint
        ' 2>&1)

    if [[ "$output" == "$TEST_INSTALLED_ACFS/logs" ]]; then
        harness_pass "continue live-log hint uses installed-layout log dir"
    else
        harness_fail "continue live-log hint uses installed-layout log dir" "$output"
    fi

    cleanup_mock_env
}

test_continue_can_be_sourced_without_leaking_install_context() {
    local output=""

    output=$(HOME='relative-home' bash -c '
        set +e +u
        set +o pipefail
        set -- --bogus keep
        source "'$CONTINUE_SH'" >/dev/null 2>&1
        errexit=off
        nounset=off
        pipefail_state=off
        script_dir_set=unset
        log_dir_set=unset
        color_set=unset
        [[ $- == *e* ]] && errexit=on
        [[ $- == *u* ]] && nounset=on
        if shopt -qo pipefail 2>/dev/null; then
            pipefail_state=on
        fi
        [[ -v SCRIPT_DIR ]] && script_dir_set=set
        [[ -v ACFS_LOG_DIR ]] && log_dir_set=set
        [[ -v RED ]] && color_set=set
        printf "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n" "$HOME" "$errexit" "$nounset" "$pipefail_state" "$#" "$1" "$2" "$script_dir_set" "$log_dir_set" "$color_set"
    ' 2>/dev/null)

    if [[ "$output" == "relative-home|off|off|off|2|--bogus|keep|unset|unset|unset" ]]; then
        harness_pass "continue can be sourced without leaking install context"
    else
        harness_fail "continue can be sourced without leaking install context" "$output"
    fi
}

test_continue_sourced_helper_uses_cached_current_home_when_runtime_home_is_poisoned() {
    setup_mock_env

    local current_user=""
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    local output=""
    output=$(HOME="$TEST_HOME" CURRENT_USER="$current_user" TEST_CONTINUE_SCRIPT="$CONTINUE_SH"         bash -c '
            source "$TEST_CONTINUE_SCRIPT" >/dev/null 2>&1
            HOME=relative-home
            getent() { return 127; }
            printf "%s\n" "$(home_for_user "$CURRENT_USER" 2>/dev/null || true)"
        ' 2>/dev/null)

    if [[ "$output" == "$TEST_HOME" ]]; then
        harness_pass "continue sourced helper uses cached current home when runtime HOME is poisoned"
    else
        harness_fail "continue sourced helper uses cached current home when runtime HOME is poisoned" "$output"
    fi

    cleanup_mock_env
}

test_other_sourced_helpers_use_cached_current_home_when_runtime_home_is_poisoned() {
    setup_mock_env

    local current_user=""
    local failures=""

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    while IFS='|' read -r label script func; do
        [[ -n "$label" ]] || continue
        local output=""
        local status=0

        output=$(HOME="$TEST_HOME" CURRENT_USER="$current_user" \
            bash -c '
                script="$1"
                func="$2"
                label="$3"
                shift 3
                set --
                source "$script" >/dev/null 2>&1
                HOME=relative-home
                case "$label" in
                    dashboard)
                        dashboard_getent_passwd_entry() { return 127; }
                        ;;
                    info)
                        info_getent_passwd_entry() { return 127; }
                        ;;
                    support)
                        support_getent_passwd_entry() { return 127; }
                        ;;
                    status)
                        _status_getent_passwd_entry() { return 127; }
                        ;;
                    export)
                        export_getent_passwd_entry() { return 127; }
                        ;;
                    cheatsheet)
                        cheatsheet_getent_passwd_entry() { return 127; }
                        ;;
                    onboard)
                        onboard_lookup_passwd_home() { return 1; }
                        ;;
                    smoke)
                        _smoke_getent_passwd_entry() { return 1; }
                        ;;
                esac
                "$func" "$CURRENT_USER"
            ' _ "$script" "$func" "$label" 2>&1) || status=$?

        if [[ $status -ne 0 ]] || [[ "$output" != "$TEST_HOME" ]]; then
            printf -v failures '%s%s\n' "$failures" "${label}: status=${status} output=${output}"
        fi
    done <<EOF

dashboard|$DASHBOARD_SH|dashboard_home_for_user
info|$INFO_SH|info_home_for_user
support|$SUPPORT_SH|support_home_for_user
status|$STATUS_SH|_status_home_for_user
export|$EXPORT_CONFIG_SH|home_for_user
cheatsheet|$CHEATSHEET_SH|cheatsheet_home_for_user
onboard|$ONBOARD_SH|onboard_home_for_user
smoke|$SMOKE_TEST_SH|_smoke_home_for_user
EOF

    if [[ -z "$failures" ]]; then
        harness_pass "other sourced helpers use cached current home when runtime HOME is poisoned"
    else
        harness_fail "other sourced helpers use cached current home when runtime HOME is poisoned" "$failures"
    fi

    cleanup_mock_env
}

test_continue_scans_nonstandard_homes_via_getent() {
    setup_installed_layout_env

    mkdir -p "$TEST_TARGET_HOME/.acfs"
    cat > "$TEST_TARGET_HOME/.acfs/state.json" <<'JSON'
{
  "mode": "safe",
  "target_user": "tester",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
JSON

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TEST_CONTINUE_SCRIPT="$CONTINUE_SH" TEST_TARGET_HOME="$TEST_TARGET_HOME" \
        bash -lc '
            source "$TEST_CONTINUE_SCRIPT"
            continue_getent_passwd_entry() {
                if [[ "${1:-}" == "tester" ]]; then
                    printf "tester:x:1000:1000::%s:/bin/bash\n" "$TEST_TARGET_HOME"
                    return 0
                fi
                if [[ $# -eq 0 ]]; then
                    printf "tester:x:1000:1000::%s:/bin/bash\n" "$TEST_TARGET_HOME"
                    return 0
                fi
                return 1
            }
            get_install_state_file
        ' 2>&1)

    if [[ "$output" == "$TEST_TARGET_HOME/.acfs/state.json" ]]; then
        harness_pass "continue scans nonstandard homes via getent"
    else
        harness_fail "continue scans nonstandard homes via getent" "$output"
    fi

    cleanup_mock_env
}

test_info_uses_installed_layout_under_root_home() {
    setup_installed_layout_env
    setup_poisoned_acfs_home

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/info.sh" --json)

    if printf '%s\n' "$output" | jq -e \
        '.installation.date == "2026-03-09" and .onboard.total_lessons == 1 and .onboard.next_lesson == "Lesson 1 - Installed Lesson"' \
        >/dev/null 2>&1; then
        harness_pass "info uses installed-layout state and lessons under root home"
    else
        harness_fail "info uses installed-layout state and lessons under root home" "$output"
    fi

    cleanup_mock_env
}

# Onboard records the number in the file name, and the numbers have gaps.
test_info_next_lesson_follows_lesson_file_numbers() {
    setup_installed_layout_env

    local lessons="$TEST_INSTALLED_ACFS/onboard/lessons"
    local progress="$TEST_INSTALLED_ACFS/onboard_progress.json"
    local first="" second="" finished=""
    printf '# Search Lesson\n' > "$lessons/33_search.md"

    printf '{"completed": [], "current": 0}\n' > "$progress"
    first=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/info.sh" --json | jq -r '.onboard.next_lesson')
    printf '{"completed": [1], "current": 33}\n' > "$progress"
    second=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/info.sh" --json | jq -r '.onboard.next_lesson')
    printf '{"completed": [1, 33], "current": 33}\n' > "$progress"
    finished=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/info.sh" --json | jq -r '.onboard.next_lesson')

    if [[ "$first" == "Lesson 1 - Installed Lesson" && "$second" == "Lesson 33 - Search Lesson" && "$finished" == "All complete!" ]]; then
        harness_pass "info's next lesson follows the lesson file numbers"
    else
        harness_fail "info's next lesson follows the lesson file numbers" "$first|$second|$finished"
    fi

    cleanup_mock_env
}

test_info_uses_explicit_target_home_when_state_is_missing() {
    setup_system_state_target_home_env
    rm -f "$TEST_INSTALLED_ACFS/state.json" "$TEST_SYSTEM_STATE_FILE"

    local output=""
    local expected=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="tester"         TARGET_HOME="$TEST_TARGET_HOME"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_INFO_SCRIPT="$INFO_SH"         bash -lc '
            source "$TEST_INFO_SCRIPT"
            info_prepare_context
            printf "user=%s\nhome=%s\nacfs=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "${_INFO_RESOLVED_ACFS_HOME:-}"
        ' 2>/dev/null)
    expected=$'user=tester
home='"$TEST_TARGET_HOME"$'
acfs='"$TEST_INSTALLED_ACFS"

    if [[ "$output" == "$expected" ]]; then
        harness_pass "info uses explicit target home when state is missing"
    else
        harness_fail "info uses explicit target home when state is missing" "$output"
    fi

    cleanup_mock_env
}

test_info_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved() {
    setup_installed_layout_env
    rm -f "$TEST_INSTALLED_ACFS/state.json"

    local missing_target_home="$TEST_HOME/missing-target-home"
    local output=""
    local expected=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="ghost"         TARGET_HOME="$missing_target_home"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_INFO_SCRIPT="$INFO_SH"         bash -lc '
            source "$TEST_INFO_SCRIPT"
            info_prepare_context
            printf "user=%s\nhome=%s\nacfs=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "${_INFO_RESOLVED_ACFS_HOME:-}"
        ' 2>/dev/null)
    expected=$'user=ghost
home='"$missing_target_home"$'
acfs='

    if [[ "$output" == "$expected" ]]; then
        harness_pass "info does not fall back to current home when explicit target is unresolved"
    else
        harness_fail "info does not fall back to current home when explicit target is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_info_uses_system_state_target_home_when_getent_unavailable() {
    setup_system_state_target_home_env

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_TARGET_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$INFO_SH" --json)

    if printf '%s\n' "$output" | jq -e \
        '.installation.date == "2026-03-09" and .onboard.total_lessons == 1 and .onboard.next_lesson == "Lesson 1 - Installed Lesson"' \
        >/dev/null 2>&1; then
        harness_pass "info uses target_home from system state when getent is unavailable"
    else
        harness_fail "info uses target_home from system state when getent is unavailable" "$output"
    fi

    cleanup_mock_env
}

test_info_repo_local_ignores_poisoned_explicit_acfs_home() {
    setup_system_state_target_home_env
    setup_poisoned_acfs_home

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_TARGET_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$INFO_SH" --json)

    if printf '%s\n' "$output" | jq -e \
        '.installation.date == "2026-03-09" and .onboard.total_lessons == 1 and .onboard.next_lesson == "Lesson 1 - Installed Lesson"' \
        >/dev/null 2>&1; then
        harness_pass "info repo-local script ignores poisoned explicit ACFS_HOME"
    else
        harness_fail "info repo-local script ignores poisoned explicit ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_info_repo_local_prefers_system_state_target_user_over_stale_installed_state() {
    setup_system_state_target_home_env
    poison_installed_target_user

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        TEST_INFO_SCRIPT="$INFO_SH" \
        bash -lc '
            source "$TEST_INFO_SCRIPT"
            info_prepare_context
            printf "user=%s\nhome=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}"
        ' 2>/dev/null)

    if [[ "$output" == *"user=tester"* ]] \
        && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]; then
        harness_pass "info repo-local prefers system-state target_user over stale installed state"
    else
        harness_fail "info repo-local prefers system-state target_user over stale installed state" "$output"
    fi

    cleanup_mock_env
}


test_info_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home() {
    setup_system_state_target_home_env

    local stale_home="$TEST_HOME/stale-home"
    mkdir -p "$stale_home"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "staleuser",
  "target_home": "$stale_home",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "staleuser",
  "target_home": "$stale_home",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF

    cat > "$TEST_FAKE_BIN/getent" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == "passwd" ]] && [[ "\$#" -eq 1 ]]; then
    echo "tester:x:1000:1000::${TEST_TARGET_HOME}:/bin/bash"
    echo "staleuser:x:1001:1001::${stale_home}:/bin/bash"
    exit 0
fi
if [[ "\$1" == "passwd" ]] && [[ "\$2" == "tester" ]]; then
    echo "tester:x:1000:1000::${TEST_TARGET_HOME}:/bin/bash"
    exit 0
fi
if [[ "\$1" == "passwd" ]] && [[ "\$2" == "staleuser" ]]; then
    echo "staleuser:x:1001:1001::${stale_home}:/bin/bash"
    exit 0
fi
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         ACFS_HOME="$TEST_INSTALLED_ACFS"         ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_INFO_SCRIPT="$INFO_SH"         bash -lc '
            source "$TEST_INFO_SCRIPT"
            info_prepare_context
            printf "user=%s\nhome=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}"
        ' 2>/dev/null)

    if [[ "$output" != *"user=staleuser"* ]] && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]; then
        harness_pass "info prefers live home-adjacent ACFS path over stale state target_home"
    else
        harness_fail "info prefers live home-adjacent ACFS path over stale state target_home" "$output"
    fi

    cleanup_mock_env
}

test_info_prefers_resolved_install_state_over_stale_system_state_for_target_context() {
    setup_installed_layout_env

    TEST_SYSTEM_STATE_FILE="$TEST_HOME/system-state/state.json"
    mkdir -p "$(dirname "$TEST_SYSTEM_STATE_FILE")"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$TEST_TARGET_HOME/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
EOF

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "staleuser",
  "target_home": "$TEST_HOME/users/stale",
  "bin_dir": "$TEST_HOME/stale-bin",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z"
}
EOF

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" TEST_INFO_SCRIPT="$TEST_INSTALLED_ACFS/scripts/lib/info.sh" bash -lc '
            source "$TEST_INFO_SCRIPT"
            info_prepare_context
            printf "user=%s\nhome=%s\nstate=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "$(info_get_install_state_file)"
        ' 2>/dev/null)

    if [[ "$output" == *"user=tester"* ]] && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]] && [[ "$output" == *"state=$TEST_INSTALLED_ACFS/state.json"* ]]; then
        harness_pass "info prefers resolved install state over stale system state for target context"
    else
        harness_fail "info prefers resolved install state over stale system state for target context" "$output"
    fi

    cleanup_mock_env
}

test_info_can_be_sourced_without_mutating_caller_home() {
    setup_mock_env

    local output=""
    output=$(HOME="$TEST_HOME" \
        TEST_INFO_SCRIPT="$INFO_SH" \
        bash -lc '
            HOME=relative-home
            source "$TEST_INFO_SCRIPT"
            declare -F info_prepare_context >/dev/null
            printf "%s|%s\n" "$HOME" "${ACFS_HOME:-}"
        ' 2>/dev/null)

    if [[ "$output" == "relative-home|" ]]; then
        harness_pass "info can be sourced without leaking ACFS_HOME"
    else
        harness_fail "info can be sourced without leaking ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_info_ignores_relative_home_state_trap() {
    setup_system_state_target_home_only_env
    setup_relative_home_trap

    mkdir -p "$STALE_HOME/.acfs/onboard/lessons"
    cat > "$STALE_HOME/.acfs/state.json" <<'JSON'
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "/trap/home",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z"
}
JSON
    cat > "$STALE_HOME/.acfs/onboard/lessons/01-trap.md" <<'EOF'
# Trap Lesson
EOF

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$RELATIVE_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_TARGET_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" bash "$INFO_SH" --json)

    if printf '%s\n' "$output" | jq -e \
        '.installation.date == "2026-03-09" and .onboard.next_lesson == "Lesson 1 - Installed Lesson"' \
        >/dev/null 2>&1; then
        harness_pass "info ignores relative HOME state trap"
    else
        harness_fail "info ignores relative HOME state trap" "$output"
    fi

    cleanup_mock_env
}

test_info_uses_target_user_path_under_root_home() {
    setup_installed_layout_env
    setup_poisoned_acfs_home

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        TEST_INFO_SCRIPT="$TEST_INSTALLED_ACFS/scripts/lib/info.sh" \
        bash -lc '
            source "$TEST_INFO_SCRIPT"
            info_prepare_context
            info_get_installed_tools_summary
        ' 2>/dev/null)

    if [[ "$output" == "shell:✓|lang:✓|agents:✓|stack:✓" ]]; then
        harness_pass "info augments PATH from target-user install under root home"
    else
        harness_fail "info augments PATH from target-user install under root home" "$output"
    fi

    cleanup_mock_env
}

test_info_summary_ignores_current_shell_only_binaries() {
    setup_mock_env

    local target_home="$TEST_HOME/target-home"
    local runtime_home="$TEST_HOME/runtime-home"
    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    mkdir -p \
        "$runtime_home" \
        "$TEST_FAKE_BIN" \
        "$target_home/.oh-my-zsh" \
        "$target_home/.local/bin" \
        "$target_home/.bun/bin" \
        "$target_home/.cargo/bin" \
        "$target_home/go/bin"

    write_fake_command "$target_home/.local/bin/zsh" "zsh 5.9"
    write_fake_command "$target_home/.bun/bin/bun" "1.2.3"
    write_fake_command "$target_home/.local/bin/uv" "uv 0.8.0"
    write_fake_command "$target_home/.cargo/bin/rustc" "rustc 1.85.0"
    write_fake_command "$target_home/go/bin/go" "go version go1.24.0 linux/amd64"

    write_fake_command "$TEST_FAKE_BIN/claude" "claude 9.9.9"
    write_fake_command "$TEST_FAKE_BIN/codex" "codex 9.9.9"
    write_fake_command "$TEST_FAKE_BIN/gemini" "gemini 9.9.9"
    write_fake_command "$TEST_FAKE_BIN/ntm" "ntm 9.9.9"

    local output=""
    output=$(HOME="$runtime_home" TARGET_HOME="$target_home" ACFS_BIN_DIR="$target_home/.local/bin" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" TEST_INFO_SCRIPT="$INFO_SH" \
        bash -lc 'source "$TEST_INFO_SCRIPT"; info_get_installed_tools_summary' 2>/dev/null)

    if [[ "$output" == shell:✓\|lang:✓\|agents:○\|stack:* ]]; then
        harness_pass "info summary ignores current-shell-only agent binaries"
    else
        harness_fail "info summary ignores current-shell-only agent binaries" "$output"
    fi

    cleanup_mock_env
}

test_info_binary_path_ignores_other_user_home_bin_dir_from_state() {
    setup_cross_home_bin_dir_env

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$STALE_HOME/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
EOF
    write_fake_command "$STALE_HOME/.local/bin/claude" "claude stale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" TEST_INFO_SCRIPT="$INFO_SH" bash -lc 'source "$TEST_INFO_SCRIPT"; info_prepare_context; info_binary_path claude' 2>/dev/null)

    if [[ "$output" == "$TEST_TARGET_HOME/.local/bin/claude" ]]; then
        harness_pass "info binary path ignores other-user home bin_dir from state"
    else
        harness_fail "info binary path ignores other-user home bin_dir from state" "$output"
    fi

    cleanup_mock_env
}

test_info_binary_path_prefers_persisted_bin_dir_over_poisoned_env_bin_dir() {
    setup_installed_layout_env

    local custom_bin="$TEST_HOME/custom-bin"
    mkdir -p "$custom_bin"
    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$custom_bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF

    rm -f "$TEST_TARGET_HOME/.local/bin/claude"
    write_fake_command "$custom_bin/claude" "claude 1.2.3"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" ACFS_BIN_DIR="$TEST_FAKE_BIN" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" TEST_INFO_SCRIPT="$INFO_SH" bash -lc 'source "$TEST_INFO_SCRIPT"; info_prepare_context; info_binary_path claude' 2>/dev/null)

    if [[ "$output" == "$custom_bin/claude" ]]; then
        harness_pass "info binary path prefers persisted bin_dir over poisoned env bin_dir"
    else
        harness_fail "info binary path prefers persisted bin_dir over poisoned env bin_dir" "$output"
    fi

    cleanup_mock_env
}

# environment.json deliberately carries only placeholders for user/home/
# acfs_home (no raw paths or users leave the host), so the bundle cannot show
# which target context it resolved. Check the resolver directly by sourcing
# the same script with the same environment, and check the bundle separately
# for the redaction contract.
# Usage: support_resolved_context <support.sh path> [VAR=value ...]
support_resolved_context() {
    local script="$1"
    shift
    env "$@" bash -c '
        source "$1" >/dev/null 2>&1
        support_initialize_context >/dev/null 2>&1
        printf "%s|%s|%s\n" "${SUPPORT_TARGET_USER:-}" "${SUPPORT_TARGET_HOME:-}" "${_SUPPORT_ACFS_HOME:-}"
    ' _ "$script"
}

# Usage: support_bundle_is_redacted <bundle_dir> — placeholders only, no raw target context.
support_bundle_is_redacted() {
    local bundle_dir="$1"
    [[ -f "$bundle_dir/environment.json" ]] || return 1
    jq -e '.user == "<REDACTED:user>" and .home == "<REDACTED:path>" and .acfs_home == "<REDACTED:path>"' \
        "$bundle_dir/environment.json" >/dev/null 2>&1 || return 1
    ! grep -qF "$TEST_TARGET_HOME" "$bundle_dir/environment.json"
}

test_support_bundle_uses_installed_layout_under_root_home() {
    setup_installed_layout_env
    setup_poisoned_acfs_home

    local output_dir="$TEST_HOME/support-out"
    mkdir -p "$output_dir"

    local archive_path=""
    archive_path=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        bash "$TEST_INSTALLED_ACFS/scripts/lib/support.sh" --output "$output_dir")

    local bundle_dir="$archive_path"
    if [[ "$bundle_dir" == *.tar.gz ]]; then
        bundle_dir="${bundle_dir%.tar.gz}"
    fi

    local resolved=""
    resolved="$(support_resolved_context "$TEST_INSTALLED_ACFS/scripts/lib/support.sh" \
        HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" ACFS_HOME="$TEST_POISONED_ACFS_HOME")"

    if support_bundle_is_redacted "$bundle_dir" \
        && jq -e '.mode == "safe"' "$bundle_dir/state.json" >/dev/null 2>&1 \
        && [[ "$resolved" == "tester|$TEST_TARGET_HOME|$TEST_INSTALLED_ACFS" ]]; then
        harness_pass "support bundle uses installed-layout home and target user under root home"
    else
        harness_fail "support bundle uses installed-layout home and target user under root home" "$archive_path resolved=$resolved"
    fi

    cleanup_mock_env
}

test_support_bundle_uses_system_state_target_home_when_getent_unavailable() {
    setup_system_state_target_home_env

    local output_dir="$TEST_HOME/support-out"
    mkdir -p "$output_dir"

    local archive_path=""
    archive_path=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" SUPPORT_BUNDLE_DOCTOR_TIMEOUT=1 PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$SUPPORT_SH" --output "$output_dir")

    local bundle_dir="$archive_path"
    if [[ "$bundle_dir" == *.tar.gz ]]; then
        bundle_dir="${bundle_dir%.tar.gz}"
    fi

    local resolved=""
    resolved="$(support_resolved_context "$SUPPORT_SH" HOME="$TEST_ROOT_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" PATH="$TEST_FAKE_BIN:/usr/bin:/bin")"

    if support_bundle_is_redacted "$bundle_dir" \
        && [[ -f "$bundle_dir/state.json" ]] \
        && [[ "$resolved" == "tester|$TEST_TARGET_HOME|$TEST_TARGET_HOME/.acfs" ]]; then
        harness_pass "support bundle uses target_home from system state when getent is unavailable"
    else
        harness_fail "support bundle uses target_home from system state when getent is unavailable" "$archive_path resolved=$resolved"
    fi

    cleanup_mock_env
}

test_support_bundle_repo_local_prefers_system_state_target_user_over_stale_installed_state() {
    setup_system_state_target_home_env
    poison_installed_target_user

    local output_dir="$TEST_HOME/support-out"
    mkdir -p "$output_dir"

    local archive_path=""
    archive_path=$(HOME="$TEST_ROOT_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        SUPPORT_BUNDLE_DOCTOR_TIMEOUT=1 \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$SUPPORT_SH" --output "$output_dir")

    local bundle_dir="$archive_path"
    if [[ "$bundle_dir" == *.tar.gz ]]; then
        bundle_dir="${bundle_dir%.tar.gz}"
    fi

    local resolved=""
    resolved="$(support_resolved_context "$SUPPORT_SH" HOME="$TEST_ROOT_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" PATH="$TEST_FAKE_BIN:/usr/bin:/bin")"

    if support_bundle_is_redacted "$bundle_dir" \
        && [[ "$resolved" == "tester|$TEST_TARGET_HOME|"* ]]; then
        harness_pass "support bundle repo-local prefers system-state target_user over stale installed state"
    else
        harness_fail "support bundle repo-local prefers system-state target_user over stale installed state" "$archive_path resolved=$resolved"
    fi

    cleanup_mock_env
}

test_support_can_be_sourced_without_running_main() {
    setup_mock_env

    local output=""
    output=$(HOME="$TEST_HOME"         TEST_SUPPORT_SCRIPT="$SUPPORT_SH"         bash -lc '
            set +e +u
            set +o pipefail
            log_step() { :; }
            log_section() { :; }
            log_detail() { :; }
            log_success() { :; }
            log_warn() { :; }
            log_error() { :; }
            HOME=relative-home
            set -- --bogus keep
            source "$TEST_SUPPORT_SCRIPT"
            if [[ $- == *e* || $- == *u* ]]; then
                printf "bad-shell-flags:%s\n" "$-"
                exit 1
            fi
            if shopt -qo pipefail; then
                printf "bad-shell-flags:pipefail\n"
                exit 1
            fi
            acfs_home_set=unset
            script_dir_set=unset
            [[ -v ACFS_HOME ]] && acfs_home_set=set
            [[ -v SCRIPT_DIR ]] && script_dir_set=set
            declare -F redact_file >/dev/null
            declare -F redact_bundle >/dev/null
            printf "%s|%s|%s|%s|%s|%s\n" "$HOME" "$#" "$1" "$2" "$acfs_home_set" "$script_dir_set"
        ' 2>/dev/null)

    if [[ "$output" == "relative-home|2|--bogus|keep|unset|unset" ]]; then
        harness_pass "support can be sourced without leaking install context"
    else
        harness_fail "support can be sourced without leaking install context" "$output"
    fi

    cleanup_mock_env
}

test_support_bundle_repo_local_ignores_poisoned_explicit_acfs_home() {
    setup_system_state_target_home_env
    setup_poisoned_acfs_home

    local output_dir="$TEST_HOME/support-out"
    mkdir -p "$output_dir"

    local archive_path=""
    archive_path=$(HOME="$TEST_ROOT_HOME" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        SUPPORT_BUNDLE_DOCTOR_TIMEOUT=1 \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$SUPPORT_SH" --output "$output_dir")

    local bundle_dir="$archive_path"
    if [[ "$bundle_dir" == *.tar.gz ]]; then
        bundle_dir="${bundle_dir%.tar.gz}"
    fi

    local resolved=""
    resolved="$(support_resolved_context "$SUPPORT_SH" HOME="$TEST_ROOT_HOME" \
        ACFS_HOME="$TEST_POISONED_ACFS_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin")"

    if support_bundle_is_redacted "$bundle_dir" \
        && jq -e '.mode != "poison"' "$bundle_dir/state.json" >/dev/null 2>&1 \
        && [[ "$resolved" == "tester|$TEST_TARGET_HOME|$TEST_TARGET_HOME/.acfs" ]]; then
        harness_pass "support bundle repo-local script ignores poisoned explicit ACFS_HOME"
    else
        harness_fail "support bundle repo-local script ignores poisoned explicit ACFS_HOME" "$archive_path resolved=$resolved"
    fi

    cleanup_mock_env
}

test_dashboard_repo_local_prefers_system_state_target_user_over_stale_installed_state() {
    setup_system_state_target_home_env
    poison_installed_target_user

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        TEST_DASHBOARD_SCRIPT="$DASHBOARD_SH" \
        bash -lc '
            source "$TEST_DASHBOARD_SCRIPT"
            dashboard_prepare_context
            printf "user=%s\nhome=%s\n" "${_DASHBOARD_RESOLVED_TARGET_USER:-}" "${_DASHBOARD_RESOLVED_TARGET_HOME:-}"
        ' 2>/dev/null)

    if [[ "$output" == *"user=tester"* ]] \
        && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]; then
        harness_pass "dashboard repo-local prefers system-state target_user over stale installed state"
    else
        harness_fail "dashboard repo-local prefers system-state target_user over stale installed state" "$output"
    fi

    cleanup_mock_env
}

test_dashboard_can_be_sourced_without_mutating_caller_env() {
    setup_mock_env

    local output=""
    output=$(HOME="$TEST_HOME" \
        TEST_DASHBOARD_SCRIPT="$DASHBOARD_SH" \
        bash -lc '
            set +e +u
            set +o pipefail
            HOME=relative-home
            set -- --bogus keep
            source "$TEST_DASHBOARD_SCRIPT"
            if [[ $- == *e* || $- == *u* ]]; then
                printf "bad-shell-flags:%s\n" "$-"
                exit 1
            fi
            if shopt -qo pipefail; then
                printf "bad-shell-flags:pipefail\n"
                exit 1
            fi
            declare -F dashboard_prepare_context >/dev/null
            printf "%s|%s|%s|%s|%s\n" "$HOME" "$#" "$1" "$2" "${ACFS_HOME:-}"
        ' 2>/dev/null)

    if [[ "$output" == "relative-home|2|--bogus|keep|" ]]; then
        harness_pass "dashboard can be sourced without leaking ACFS_HOME"
    else
        harness_fail "dashboard can be sourced without leaking ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_dashboard_copy_install_ignores_relative_home_trap() {
    setup_system_state_target_home_only_env
    setup_relative_home_trap

    mkdir -p "$TEST_ROOT_HOME/.local/bin" "$TEST_INSTALLED_ACFS/scripts/lib" "$STALE_HOME/.acfs/scripts/lib"
    cp "$DASHBOARD_SH" "$TEST_ROOT_HOME/.local/bin/dashboard"
    chmod +x "$TEST_ROOT_HOME/.local/bin/dashboard"

    cat > "$TEST_INSTALLED_ACFS/scripts/lib/info.sh" <<'EOF'
#!/usr/bin/env bash
printf '<html>copied-dashboard-info</html>\n'
EOF
    cat > "$STALE_HOME/.acfs/scripts/lib/info.sh" <<'EOF'
#!/usr/bin/env bash
printf '<html>trap-dashboard-info</html>\n'
EOF
    chmod +x "$TEST_INSTALLED_ACFS/scripts/lib/info.sh" "$STALE_HOME/.acfs/scripts/lib/info.sh"

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$RELATIVE_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_ROOT_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" dashboard generate --force 2>&1)

    if [[ "$output" == *"$TEST_INSTALLED_ACFS/dashboard/index.html"* ]] \
        && [[ -f "$TEST_INSTALLED_ACFS/dashboard/index.html" ]] \
        && [[ ! -e "$STALE_HOME/.acfs/dashboard/index.html" ]]; then
        harness_pass "copied dashboard ignores relative HOME trap"
    else
        harness_fail "copied dashboard ignores relative HOME trap" "$output"
    fi

    cleanup_mock_env
}

test_cheatsheet_copy_install_ignores_relative_home_trap() {
    setup_system_state_target_home_only_env
    setup_relative_home_trap

    mkdir -p "$TEST_ROOT_HOME/.local/bin" "$TEST_INSTALLED_ACFS/zsh" "$STALE_HOME/.acfs/zsh"
    cp "$CHEATSHEET_SH" "$TEST_ROOT_HOME/.local/bin/cheatsheet"
    chmod +x "$TEST_ROOT_HOME/.local/bin/cheatsheet"

    cat > "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" <<'EOF'
alias cod='codex'
EOF
    cat > "$STALE_HOME/.acfs/zsh/acfs.zshrc" <<'EOF'
alias trapcmd='echo trap'
EOF
    write_fake_command "$TEST_TARGET_HOME/.local/bin/codex" "codex 1.2.3"

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$RELATIVE_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_ROOT_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" cheatsheet --json 2>&1)

    if printf '%s\n' "$output" | jq -e --arg zshrc "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" \
        '.source == $zshrc and ([.entries[].name] | index("cod")) != null and ([.entries[].name] | index("trapcmd")) == null' \
        >/dev/null 2>&1; then
        harness_pass "copied cheatsheet ignores relative HOME trap"
    else
        harness_fail "copied cheatsheet ignores relative HOME trap" "$output"
    fi

    cleanup_mock_env
}

test_state_library_ignores_relative_home_target_resolution() {
    setup_mock_env

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    mkdir -p "$TEST_FAKE_BIN"
    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    local output=""
    output=$(HOME="relative-home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -c 'source "$1"; unset TARGET_HOME; TARGET_USER="$(id -un 2>/dev/null || whoami 2>/dev/null)"; printf "home=%s\n" "$(state_resolve_target_home)"; printf "state=%s\n" "$(state_get_file)"' _ \
        "$STATE_SH")

    local resolved_home=""
    local state_file=""
    resolved_home="$(printf '%s\n' "$output" | sed -n 's/^home=//p' | head -n 1)"
    state_file="$(printf '%s\n' "$output" | sed -n 's/^state=//p' | head -n 1)"

    if [[ "$resolved_home" == /* ]] && [[ "$resolved_home" != "/" ]] \
        && [[ "$resolved_home" != "relative-home" ]] \
        && [[ "$state_file" == "$resolved_home/.acfs/state.json" ]]; then
        harness_pass "state library ignores relative HOME during target resolution"
    else
        harness_fail "state library ignores relative HOME during target resolution" "$output"
    fi

    cleanup_mock_env
}

test_smoke_test_ignores_relative_home_target_resolution() {
    setup_mock_env

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    mkdir -p "$TEST_FAKE_BIN"
    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    local output=""
    output=$(HOME="relative-home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -c 'source "$1"; printf "target_home=%s\n" "${_SMOKE_TARGET_HOME:-}"' _ \
        "$SMOKE_TEST_SH")

    local resolved_home=""
    resolved_home="$(printf '%s\n' "$output" | sed -n 's/^target_home=//p' | head -n 1)"

    if [[ -z "$resolved_home" ]]; then
        harness_pass "smoke test ignores relative HOME during target resolution"
    elif [[ "$resolved_home" == /* ]] && [[ "$resolved_home" != "/" ]] && [[ "$resolved_home" != "relative-home" ]]; then
        harness_pass "smoke test ignores relative HOME during target resolution"
    else
        harness_fail "smoke test ignores relative HOME during target resolution" "$output"
    fi

    cleanup_mock_env
}

test_smoke_test_does_not_guess_target_home_from_username() {
    setup_mock_env

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    mkdir -p "$TEST_FAKE_BIN"
    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    local output=""
    output=$(HOME="relative-home" TARGET_USER="ghostuser" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -c 'source "$1"; echo "target_home=${_SMOKE_TARGET_HOME:-}"' _ \
        "$SMOKE_TEST_SH")

    if [[ "$output" == "target_home=" ]]; then
        harness_pass "smoke test does not guess target home from username"
    else
        harness_fail "smoke test does not guess target home from username" "$output"
    fi

    cleanup_mock_env
}

test_smoke_test_can_be_sourced_without_leaking_install_context() {
    local output=""

    output=$(HOME='relative-home' PATH='/usr/bin:/bin' bash -c '
        set +e +u
        set -- --bogus keep
        source "'$SMOKE_TEST_SH'" >/dev/null 2>&1
        target_user_set=unset
        target_home_set=unset
        script_dir_set=unset
        counter_set=unset
        [[ -v TARGET_USER ]] && target_user_set=set
        [[ -v TARGET_HOME ]] && target_home_set=set
        [[ -v SCRIPT_DIR ]] && script_dir_set=set
        [[ -v CRITICAL_PASS ]] && counter_set=set
        printf "%s|%s|%s|%s|%s|%s|%s|%s|%s\n" "$HOME" "$#" "$1" "$2" "$PATH" "$target_user_set" "$target_home_set" "$script_dir_set" "$counter_set"
    ' 2>/dev/null)

    if [[ "$output" == "relative-home|2|--bogus|keep|/usr/bin:/bin|unset|unset|unset|unset" ]]; then
        harness_pass "smoke test can be sourced without leaking install context"
    else
        harness_fail "smoke test can be sourced without leaking install context" "$output"
    fi
}

test_smoke_test_run_preserves_caller_path_when_sourced() {
    setup_installed_layout_env

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" TARGET_USER="tester" PATH="/usr/bin:/bin"         bash -c 'source "$1" >/dev/null 2>&1; old_path="$PATH"; run_smoke_test >/dev/null 2>&1 || true; printf "%s\n" "$PATH"' _         "$SMOKE_TEST_SH")

    if [[ "$output" == "/usr/bin:/bin" ]]; then
        harness_pass "smoke test run preserves caller PATH when sourced"
    else
        harness_fail "smoke test run preserves caller PATH when sourced" "$output"
    fi

    cleanup_mock_env
}

test_smoke_binary_path_ignores_other_user_home_bin_dir_from_state() {
    setup_cross_home_bin_dir_env

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$STALE_HOME/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
EOF
    write_fake_command "$STALE_HOME/.local/bin/claude" "claude stale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" TARGET_USER="tester" ACFS_HOME="$TEST_INSTALLED_ACFS" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash -c 'source "$1"; _smoke_binary_path claude' _ "$SMOKE_TEST_SH")

    if [[ "$output" == "$TEST_TARGET_HOME/.local/bin/claude" ]]; then
        harness_pass "smoke binary path ignores other-user home bin_dir from state"
    else
        harness_fail "smoke binary path ignores other-user home bin_dir from state" "$output"
    fi

    cleanup_mock_env
}

test_smoke_binary_path_prefers_persisted_bin_dir_over_poisoned_env_bin_dir() {
    setup_installed_layout_env

    local custom_bin="$TEST_HOME/custom-bin"
    local stale_state_file="$TEST_HOME/stale-smoke-state.json"
    mkdir -p "$custom_bin"
    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$custom_bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF
    cat > "$stale_state_file" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_ROOT_HOME",
  "bin_dir": "$TEST_FAKE_BIN",
  "started_at": "2026-03-01T00:00:00Z",
  "last_updated": "2026-03-02T00:00:00Z"
}
EOF

    rm -f "$TEST_TARGET_HOME/.local/bin/claude"
    write_fake_command "$custom_bin/claude" "claude 1.2.3"
    write_fake_command "$TEST_FAKE_BIN/claude" "claude stale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" TARGET_USER="tester" ACFS_HOME="$TEST_INSTALLED_ACFS" ACFS_STATE_FILE="$stale_state_file" ACFS_BIN_DIR="$TEST_FAKE_BIN" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash -c 'source "$1"; _smoke_binary_path claude' _ "$SMOKE_TEST_SH")

    if [[ "$output" == "$custom_bin/claude" ]]; then
        harness_pass "smoke binary path prefers persisted bin_dir over poisoned env bin_dir"
    else
        harness_fail "smoke binary path prefers persisted bin_dir over poisoned env bin_dir" "$output"
    fi

    cleanup_mock_env
}

test_smoke_installed_script_ignores_poisoned_explicit_acfs_home() {
    setup_installed_layout_env
    setup_poisoned_acfs_home
    cp "$SMOKE_TEST_SH" "$TEST_INSTALLED_ACFS/scripts/lib/smoke_test.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_POISONED_ACFS_HOME" ACFS_BLUE=1 bash -c 'source "$1"; printf "bootstrap=%s\nstate=%s\n" "$(_smoke_resolve_bootstrap_state_file)" "$(_smoke_resolve_state_file)"' _ "$TEST_INSTALLED_ACFS/scripts/lib/smoke_test.sh")

    if [[ "$output" == *"bootstrap=$TEST_INSTALLED_ACFS/state.json"* ]] && [[ "$output" == *"state=$TEST_INSTALLED_ACFS/state.json"* ]]; then
        harness_pass "smoke installed script ignores poisoned explicit ACFS_HOME"
    else
        harness_fail "smoke installed script ignores poisoned explicit ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_smoke_repo_local_ignores_poisoned_explicit_acfs_home() {
    setup_system_state_target_home_env
    setup_poisoned_acfs_home

    local output=""
    output=$(
        HOME="$TEST_ROOT_HOME" \
            ACFS_HOME="$TEST_POISONED_ACFS_HOME" \
            ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
            PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
            bash -c 'source "$1"; printf "bootstrap=%s\nstate=%s\ntarget_user=%s\ntarget_home=%s\nbin=%s\n" "$(_smoke_resolve_bootstrap_state_file)" "$(_smoke_resolve_state_file)" "${_SMOKE_TARGET_USER:-}" "${_SMOKE_TARGET_HOME:-}" "$(_smoke_binary_path claude 2>/dev/null || true)"' \
            _ "$SMOKE_TEST_SH"
    )

    if [[ "$output" == *"bootstrap=$TEST_SYSTEM_STATE_FILE"* ]] \
        && [[ "$output" == *"state=$TEST_INSTALLED_ACFS/state.json"* ]] \
        && [[ "$output" == *"target_user=tester"* ]] \
        && [[ "$output" == *"target_home=$TEST_TARGET_HOME"* ]] \
        && [[ "$output" == *"bin=$TEST_TARGET_HOME/.local/bin/claude"* ]]; then
        harness_pass "smoke repo-local script ignores poisoned explicit ACFS_HOME"
    else
        harness_fail "smoke repo-local script ignores poisoned explicit ACFS_HOME" "$output"
    fi

    cleanup_mock_env
}

test_smoke_prefers_explicit_acfs_home_over_stale_system_state_for_target_context() {
    setup_installed_layout_env

    TEST_SYSTEM_STATE_FILE="$TEST_HOME/system-state/state.json"
    mkdir -p "$(dirname "$TEST_SYSTEM_STATE_FILE")"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$TEST_TARGET_HOME/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
EOF

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "staleuser",
  "target_home": "$TEST_HOME/users/stale",
  "bin_dir": "$TEST_HOME/stale-bin",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z"
}
EOF

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" TEST_SMOKE_SCRIPT="$SMOKE_TEST_SH" bash -lc '
            source "$TEST_SMOKE_SCRIPT"
            printf "user=%s\nhome=%s\nstate=%s\n" "${_SMOKE_TARGET_USER:-}" "${_SMOKE_TARGET_HOME:-}" "$(_smoke_resolve_state_file)"
        ' 2>/dev/null)

    if [[ "$output" == *"user=tester"* ]] && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]] && [[ "$output" == *"state=$TEST_INSTALLED_ACFS/state.json"* ]]; then
        harness_pass "smoke prefers explicit ACFS_HOME over stale system state for target context"
    else
        harness_fail "smoke prefers explicit ACFS_HOME over stale system state for target context" "$output"
    fi

    cleanup_mock_env
}

test_smoke_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home() {
    setup_system_state_target_home_env

    local stale_home="$TEST_HOME/stale-home"
    mkdir -p "$stale_home"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "staleuser",
  "target_home": "$stale_home",
  "bin_dir": "$stale_home/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
EOF

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "staleuser",
  "target_home": "$stale_home",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z"
}
EOF

    cat > "$TEST_FAKE_BIN/getent" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == "passwd" ]] && [[ "\$2" == "tester" ]]; then
    echo "tester:x:1000:1000::${TEST_TARGET_HOME}:/bin/bash"
    exit 0
fi
if [[ "\$1" == "passwd" ]] && [[ "\$2" == "staleuser" ]]; then
    echo "staleuser:x:1001:1001::${stale_home}:/bin/bash"
    exit 0
fi
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         ACFS_HOME="$TEST_INSTALLED_ACFS"         ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_SMOKE_SCRIPT="$SMOKE_TEST_SH"         bash -lc '
            source "$TEST_SMOKE_SCRIPT"
            printf "home=%s\nstate=%s\n" "${_SMOKE_TARGET_HOME:-}" "$(_smoke_resolve_state_file)"
        ' 2>/dev/null)

    if [[ "$output" == *"home=$TEST_TARGET_HOME"* ]] && [[ "$output" == *"state=$TEST_INSTALLED_ACFS/state.json"* ]]; then
        harness_pass "smoke prefers live home-adjacent ACFS path over stale state target_home"
    else
        harness_fail "smoke prefers live home-adjacent ACFS path over stale state target_home" "$output"
    fi

    cleanup_mock_env
}

test_smoke_bootstrap_uses_system_state_target_home_when_getent_unavailable() {
    setup_system_state_target_home_only_env

    local output=""

    output=$(
        HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
            PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
            bash -c 'source "$1"; printf "target_user=%s\ntarget_home=%s\nbinary=%s\n" "${_SMOKE_TARGET_USER:-}" "${_SMOKE_TARGET_HOME:-}" "$(_smoke_binary_path claude 2>/dev/null || true)"' \
            _ "$SMOKE_TEST_SH"
    )

    # The state names a home but no user, and no passwd entry claims that home.
    # Since 1f18b751 the owner of the directory (here, the caller) is not
    # trusted as the target user, so the documented default stands.
    if [[ "$output" == *$'target_user=ubuntu\n'* ]] \
        && [[ "$output" == *"target_home=$TEST_TARGET_HOME"* ]] \
        && [[ "$output" == *"binary=$TEST_TARGET_HOME/.local/bin/claude"* ]]; then
        harness_pass "smoke bootstrap uses system state target_home when getent is unavailable"
    else
        harness_fail "smoke bootstrap uses system state target_home when getent is unavailable" "$output"
    fi

    cleanup_mock_env
}

test_smoke_bootstrap_reads_state_with_poisoned_path() {
    setup_system_state_target_home_env

    local output=""

    output=$(
        HOME="relative-home" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" PATH="/nonexistent" \
            /bin/bash -c 'source "$1" >/dev/null 2>&1; printf "target_user=%s\ntarget_home=%s\n" "${_SMOKE_TARGET_USER:-}" "${_SMOKE_TARGET_HOME:-}"' \
            _ "$SMOKE_TEST_SH"
    )

    if [[ "$output" == *"target_user=tester"* ]] && [[ "$output" == *"target_home=$TEST_TARGET_HOME"* ]]; then
        harness_pass "smoke bootstrap reads state with poisoned path"
    else
        harness_fail "smoke bootstrap reads state with poisoned path" "$output"
    fi

    cleanup_mock_env
}

test_smoke_bootstrap_recovers_local_passwd_when_getent_is_broken() {
    setup_mock_env

    local current_user=""
    local passwd_home=""
    local output=""

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    passwd_home="$(awk -F: -v user="$current_user" '$1 == user { print $6; exit }' /etc/passwd 2>/dev/null || true)"
    passwd_home="${passwd_home%/}"

    if [[ -z "$current_user" ]] || [[ -z "$passwd_home" ]] || [[ "$passwd_home" != /* ]]; then
        harness_fail "smoke bootstrap recovers local passwd when getent is broken" "user=$current_user home=$passwd_home"
        cleanup_mock_env
        return
    fi

    output=$(
        HOME="relative-home" TARGET_USER="$current_user" PATH="/nonexistent" \
            /bin/bash -c 'getent() { return 127; }; source "$1" >/dev/null 2>&1; printf "current=%s\ntarget=%s\n" "${_SMOKE_CURRENT_HOME:-}" "${_SMOKE_TARGET_HOME:-}"' \
            _ "$SMOKE_TEST_SH"
    )

    if [[ "$output" == *"current=$passwd_home"* ]] && [[ "$output" == *"target=$passwd_home"* ]]; then
        harness_pass "smoke bootstrap recovers local passwd when getent is broken"
    else
        harness_fail "smoke bootstrap recovers local passwd when getent is broken" "$output"
    fi

    cleanup_mock_env
}

test_smoke_bootstrap_ignores_poisoned_current_user_env_and_path_tools() {
    setup_mock_env

    local current_user=""
    local passwd_home=""
    local output=""

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    passwd_home="$(awk -F: -v user="$current_user" '$1 == user { print $6; exit }' /etc/passwd 2>/dev/null || true)"
    passwd_home="${passwd_home%/}"

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    mkdir -p "$TEST_FAKE_BIN"

    if [[ -z "$current_user" ]] || [[ -z "$passwd_home" ]] || [[ "$passwd_home" != /* ]]; then
        harness_fail "smoke bootstrap ignores poisoned current user env and path tools" "user=$current_user home=$passwd_home"
        cleanup_mock_env
        return
    fi

    cat > "$TEST_FAKE_BIN/id" <<'EOF'
#!/usr/bin/env bash
printf 'evil\n'
EOF
    cat > "$TEST_FAKE_BIN/whoami" <<'EOF'
#!/usr/bin/env bash
printf 'evil\n'
EOF
    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
printf 'evil:x:9999:9999::/tmp/evil:/bin/false\n'
EOF
    chmod +x "$TEST_FAKE_BIN/id" "$TEST_FAKE_BIN/whoami" "$TEST_FAKE_BIN/getent"

    output=$(
        USER="evil" LOGNAME="evil" HOME="relative-home" TARGET_USER="$current_user" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
            /bin/bash -c 'source "$1" >/dev/null 2>&1; printf "user=%s\ncurrent=%s\ntarget=%s\n" "${_SMOKE_CURRENT_USER:-}" "${_SMOKE_CURRENT_HOME:-}" "${_SMOKE_TARGET_HOME:-}"' \
            _ "$SMOKE_TEST_SH"
    )

    if [[ "$output" == *"user=$current_user"* ]] && [[ "$output" == *"current=$passwd_home"* ]] && [[ "$output" == *"target=$passwd_home"* ]]; then
        harness_pass "smoke bootstrap ignores poisoned current user env and path tools"
    else
        harness_fail "smoke bootstrap ignores poisoned current user env and path tools" "$output"
    fi

    cleanup_mock_env
}

test_runtime_helpers_resolve_current_home_from_passwd_when_home_invalid() {
    setup_mock_env

    local current_user=""
    local passwd_home=""
    local failures=""

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    passwd_home="$TEST_HOME/passwd-home"
    mkdir -p "$passwd_home"

    while IFS='|' read -r label script func; do
        [[ -n "$label" ]] || continue
        local output=""
        local status=0
        output=$(HOME="relative-home" CURRENT_USER="$current_user" PASSWD_HOME="$passwd_home" \
            bash -c '
                script="$1"
                func="$2"
                label="$3"
                shift 3
                set --
                source "$script"
                case "$label" in
                    continue)
                        continue_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                        ;;
                    dashboard)
                        dashboard_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                        ;;
                    info)
                        info_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                        ;;
                    changelog)
                        changelog_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                        ;;
                    onboard)
                        onboard_lookup_passwd_home() {
                            if [[ "${1:-}" == "$CURRENT_USER" ]]; then
                                printf "%s\n" "$PASSWD_HOME"
                                return 0
                            fi
                            return 1
                        }
                        ;;
                esac
                "$func"
            ' _ "$script" "$func" "$label" 2>&1) || status=$?

        if [[ $status -ne 0 ]] || [[ "$output" != "$passwd_home" ]]; then
            failures+="${label}: status=${status} output=${output}"$'\n'
        fi
    done <<EOF
continue|$CONTINUE_SH|continue_resolve_current_home
dashboard|$DASHBOARD_SH|dashboard_resolve_current_home
info|$INFO_SH|info_resolve_current_home
changelog|$CHANGELOG_SH|changelog_resolve_current_home
onboard|$ONBOARD_SH|onboard_resolve_current_home
EOF

    if [[ -z "$failures" ]]; then
        harness_pass "runtime helpers recover current home from passwd when HOME is invalid"
    else
        harness_fail "runtime helpers recover current home from passwd when HOME is invalid" "$failures"
    fi

    cleanup_mock_env
}

test_runtime_helpers_prefer_passwd_home_over_mismatched_absolute_home() {
    setup_mock_env

    local current_user=""
    local passwd_home=""
    local poisoned_home=""
    local failures=""

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    passwd_home="$TEST_HOME/passwd-home"
    poisoned_home="$TEST_HOME/poisoned-home"
    mkdir -p "$passwd_home" "$poisoned_home"

    while IFS='|' read -r label script func; do
        [[ -n "$label" ]] || continue
        local output=""
        local status=0
        output=$(
            HOME="$poisoned_home" CURRENT_USER="$current_user" PASSWD_HOME="$passwd_home" \
                bash -c '
                    script="$1"
                    func="$2"
                    label="$3"
                    shift 3
                    set --
                    source "$script"
                    case "$label" in
                        continue)
                            continue_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                            ;;
                        dashboard)
                            dashboard_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                            ;;
                        info)
                            info_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                            ;;
                        changelog)
                            changelog_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                            ;;
                        support)
                            support_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                            ;;
                        status)
                            _status_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                            ;;
                        export)
                            export_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                            ;;
                        cheatsheet)
                            cheatsheet_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\n" "$CURRENT_USER" "$PASSWD_HOME"; }
                            ;;
                        onboard)
                            onboard_lookup_passwd_home() {
                                if [[ "${1:-}" == "$CURRENT_USER" ]]; then
                                    printf "%s\n" "$PASSWD_HOME"
                                    return 0
                                fi
                                return 1
                            }
                            ;;
                    esac
                    "$func"
                ' _ "$script" "$func" "$label" 2>&1
        ) || status=$?

        if [[ $status -ne 0 ]] || [[ "$output" != "$passwd_home" ]]; then
            printf -v failures '%s%s\n' "$failures" "${label}: status=${status} output=${output}"
        fi
    done <<EOF
continue|$CONTINUE_SH|continue_resolve_current_home
dashboard|$DASHBOARD_SH|dashboard_resolve_current_home
info|$INFO_SH|info_resolve_current_home
changelog|$CHANGELOG_SH|changelog_resolve_current_home
support|$SUPPORT_SH|support_resolve_current_home
status|$STATUS_SH|_status_resolve_current_home
export|$EXPORT_CONFIG_SH|export_resolve_current_home
cheatsheet|$CHEATSHEET_SH|cheatsheet_resolve_current_home
onboard|$ONBOARD_SH|onboard_resolve_current_home
EOF

    if [[ -z "$failures" ]]; then
        harness_pass "runtime helpers prefer passwd home over mismatched absolute HOME"
    else
        harness_fail "runtime helpers prefer passwd home over mismatched absolute HOME" "$failures"
    fi

    cleanup_mock_env
}

test_runtime_helpers_ignore_poisoned_current_user_path_tools() {
    setup_mock_env

    local current_user=""
    local passwd_home=""
    local getent_bin=""
    local failures=""

    if [[ -x /usr/bin/id ]]; then
        current_user="$(/usr/bin/id -un 2>/dev/null || true)"
    elif [[ -x /bin/id ]]; then
        current_user="$(/bin/id -un 2>/dev/null || true)"
    else
        current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    fi

    if [[ -x /usr/bin/getent ]]; then
        getent_bin=/usr/bin/getent
    elif [[ -x /bin/getent ]]; then
        getent_bin=/bin/getent
    else
        getent_bin="$(command -v getent 2>/dev/null || true)"
    fi

    if [[ -n "$getent_bin" ]] && [[ -n "$current_user" ]]; then
        passwd_home="$("$getent_bin" passwd "$current_user" 2>/dev/null | cut -d: -f6)"
    fi
    if [[ -z "$passwd_home" ]] && [[ -n "$current_user" ]] && [[ -r /etc/passwd ]]; then
        passwd_home="$(awk -F: -v u="$current_user" '$1==u{print $6; exit}' /etc/passwd 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]] || [[ -z "$passwd_home" ]]; then
        harness_fail "runtime helpers ignore poisoned current user path tools" "unable to determine current user/passwd home"
        cleanup_mock_env
        return
    fi

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    mkdir -p "$TEST_FAKE_BIN"

    while IFS= read -r tool; do
        [[ -n "$tool" ]] || continue
        cat > "$TEST_FAKE_BIN/$tool" <<'EOF'
#!/usr/bin/env bash
exit 99
EOF
        chmod +x "$TEST_FAKE_BIN/$tool"
    done <<'EOF'
id
whoami
getent
EOF

    while IFS='|' read -r label script func; do
        [[ -n "$label" ]] || continue
        local output=""
        local status=0

        output=$(HOME="relative-home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin"             bash -c 'script="$1"; func="$2"; shift 2; set --; source "$script"; "$func"' _             "$script" "$func" 2>&1) || status=$?

        if [[ $status -ne 0 ]] || [[ "$output" != "$passwd_home" ]]; then
            printf -v failures '%s%s\n' "$failures" "${label}: status=${status} output=${output}"
        fi
    done <<EOF
continue|$CONTINUE_SH|continue_resolve_current_home
dashboard|$DASHBOARD_SH|dashboard_resolve_current_home
info|$INFO_SH|info_resolve_current_home
changelog|$CHANGELOG_SH|changelog_resolve_current_home
support|$SUPPORT_SH|support_resolve_current_home
status|$STATUS_SH|_status_resolve_current_home
export|$EXPORT_CONFIG_SH|export_resolve_current_home
cheatsheet|$CHEATSHEET_SH|cheatsheet_resolve_current_home
onboard|$ONBOARD_SH|onboard_resolve_current_home
EOF

    if [[ -z "$failures" ]]; then
        harness_pass "runtime helpers ignore poisoned current user path tools"
    else
        harness_fail "runtime helpers ignore poisoned current user path tools" "$failures"
    fi

    cleanup_mock_env
}

test_runtime_helpers_fail_closed_when_current_home_unresolved() {
    setup_mock_env

    local failures=""

    while IFS='|' read -r label script func; do
        [[ -n "$label" ]] || continue
        local output=""
        local status=0
        output=$(HOME="relative-home" PATH="/usr/bin:/bin" \
            bash -c '
                script="$1"
                func="$2"
                label="$3"
                shift 3
                set --
                source "$script"
                case "$label" in
                    continue)
                        continue_getent_passwd_entry() { return 1; }
                        ;;
                    dashboard)
                        dashboard_getent_passwd_entry() { return 1; }
                        ;;
                    info)
                        info_getent_passwd_entry() { return 1; }
                        ;;
                    changelog)
                        changelog_getent_passwd_entry() { return 1; }
                        ;;
                    onboard)
                        onboard_lookup_passwd_home() { return 1; }
                        ;;
                esac
                "$func"
            ' _ "$script" "$func" "$label" 2>&1) || status=$?

        if [[ $status -eq 0 ]] || [[ -n "$output" ]]; then
            failures+="${label}: status=${status} output=${output}"$'\n'
        fi
    done <<EOF
continue|$CONTINUE_SH|continue_resolve_current_home
dashboard|$DASHBOARD_SH|dashboard_resolve_current_home
info|$INFO_SH|info_resolve_current_home
changelog|$CHANGELOG_SH|changelog_resolve_current_home
onboard|$ONBOARD_SH|onboard_resolve_current_home
EOF

    if [[ -z "$failures" ]]; then
        harness_pass "runtime helpers fail closed when current home is unresolved"
    else
        harness_fail "runtime helpers fail closed when current home is unresolved" "$failures"
    fi

    cleanup_mock_env
}

test_runtime_helpers_fail_closed_on_invalid_passwd_home_for_target_user() {
    setup_mock_env

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    mkdir -p "$TEST_FAKE_BIN"

    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "passwd" ]] && [[ "${2:-}" == "tester" ]]; then
    echo 'tester:x:1000:1000::relative-home:/bin/bash'
    exit 0
fi
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    local failures=""

    while IFS='|' read -r label script func; do
        [[ -n "$label" ]] || continue
        local output=""
        local status=0
        output=$(HOME="$TEST_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
            bash -c 'script="$1"; func="$2"; shift 2; set --; source "$script"; "$func" tester' _ \
            "$script" "$func" 2>&1) || status=$?

        if [[ $status -eq 0 ]] || [[ -n "$output" ]]; then
            failures+="${label}: status=${status} output=${output}"$'\n'
        fi
    done <<EOF
continue|$CONTINUE_SH|home_for_user
dashboard|$DASHBOARD_SH|dashboard_home_for_user
info|$INFO_SH|info_home_for_user
changelog|$CHANGELOG_SH|changelog_home_for_user
onboard|$ONBOARD_SH|onboard_home_for_user
EOF

    if [[ -z "$failures" ]]; then
        harness_pass "runtime helpers fail closed on invalid passwd homes for target users"
    else
        harness_fail "runtime helpers fail closed on invalid passwd homes for target users" "$failures"
    fi

    cleanup_mock_env
}

test_doctor_dispatches_installed_layout_under_root_home() {

    setup_installed_layout_env

    # No installed code runs for an account that does not exist, or for a home
    # that is neither the account's nor one the caller named (923ee2e3).
    local missing_user="acfs-no-such-account"
    local missing_output="" missing_rc=0 unnamed_output="" unnamed_rc=0
    local refusal="acfs: cannot use custom runtime checkpoint $TEST_INSTALLED_ACFS/state.json: "
    jq --arg user "$missing_user" '.target_user = $user' "$TEST_INSTALLED_ACFS/state.json" > "$TEST_HOME/missing-account.json"
    cp "$TEST_HOME/missing-account.json" "$TEST_INSTALLED_ACFS/state.json"
    missing_output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" version 2>&1) || missing_rc=$?
    bind_installed_state_to_current_user
    unnamed_output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" version 2>&1) || unnamed_rc=$?

    local output
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" version)

    if [[ "$output" == "2.0.0" ]] \
        && [[ "$missing_rc" -ne 0 && "$missing_output" == "$refusal"*"$missing_user"* && "$missing_output" != *"2.0.0"* ]] \
        && [[ "$unnamed_rc" -ne 0 && "$unnamed_output" == "${refusal}custom runtime target home does not match the account" ]]; then
        harness_pass "installed acfs dispatcher finds VERSION and helper tree under root home"
    else
        harness_fail "installed acfs dispatcher finds VERSION and helper tree under root home" \
            "output=$output missing_rc=$missing_rc missing=$missing_output unnamed_rc=$unnamed_rc unnamed=$unnamed_output"
    fi

    cleanup_mock_env
}

test_doctor_ignores_relative_home_state_trap() {
    setup_installed_layout_env
    bind_installed_state_to_current_user
    setup_relative_home_trap

    mkdir -p "$STALE_HOME/.local/bin"
    cat > "$STALE_HOME/.acfs/state.json" <<EOF
{
  "target_user": "$(id -un)",
  "target_home": "$STALE_HOME"
}
EOF
    write_fake_command "$STALE_HOME/.local/bin/claude" "claude stale"

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$RELATIVE_HOME" TARGET_HOME="$TEST_TARGET_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json)

    if printf '%s\n' "$output" | jq -e --arg live_path "$TEST_TARGET_HOME/.local/bin/claude" --arg stale_path "$STALE_HOME/.local/bin/claude" '
        ([.checks[] | select(.id == "agent.path.claude") | .details] | first) == ("native (" + $live_path + ")") and
        ([.checks[] | select(.id == "agent.path.claude") | .details] | first) != ("native (" + $stale_path + ")")
    ' >/dev/null 2>&1; then
        harness_pass "doctor ignores relative HOME state trap"
    else
        harness_fail "doctor ignores relative HOME state trap" "$output"
    fi

    cleanup_mock_env
}

test_doctor_uses_system_state_target_home_when_installed_state_is_stale() {
    setup_system_state_target_home_env

    mkdir -p "$TEST_INSTALLED_ACFS/bin"
    cp "$DOCTOR_SH" "$TEST_INSTALLED_ACFS/bin/acfs"
    chmod +x "$TEST_INSTALLED_ACFS/bin/acfs"

    # A checkpoint whose explicit target_home conflicts fails closed (e1325fbe), and
    # since 923ee2e3 before any check runs, even though system state names this home.
    local refusal="acfs: cannot use custom runtime checkpoint $TEST_INSTALLED_ACFS/state.json: "
    local conflict_output="" conflict_rc=0
    bind_installed_state_to_current_user
    conflict_output=$(HOME="$TEST_TARGET_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json 2>&1) || conflict_rc=$?

    # A historical checkpoint without target_home binds no home, so a caller whose
    # HOME is elsewhere is refused. From the installation's own home it still uses
    # the system-state target_home when the account database has no entry.
    jq 'del(.target_home) | .target_user = "tester"' "$TEST_INSTALLED_ACFS/state.json" > "$TEST_INSTALLED_ACFS/state.json.tmp"         && mv "$TEST_INSTALLED_ACFS/state.json.tmp" "$TEST_INSTALLED_ACFS/state.json"
    local unbound_output="" unbound_rc=0
    unbound_output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json 2>&1) || unbound_rc=$?

    local output=""
    output=$(HOME="$TEST_TARGET_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE"         bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json)

    if [[ "$conflict_rc" -ne 0 && "$conflict_output" == "${refusal}custom runtime target home does not match the account" ]] \
        && [[ "$unbound_rc" -ne 0 && "$unbound_output" == "${refusal}custom runtime requires target_user and target_home" ]] \
        && printf '%s\n' "$output" | jq -e --arg live_path "$TEST_TARGET_HOME/.local/bin/claude" '
        ([.checks[] | select(.id == "agent.path.claude") | .details] | first) == ("native (" + $live_path + ")") and
        ([.checks[] | select(.id == "agent.claude") | .status] | first) == "pass"
    ' >/dev/null 2>&1; then
        harness_pass "doctor prefers system-state target_home over stale installed state"
    else
        harness_fail "doctor prefers system-state target_home over stale installed state" \
            "conflict_rc=$conflict_rc conflict=$conflict_output unbound_rc=$unbound_rc unbound=$unbound_output output=$output"
    fi

    cleanup_mock_env
}

test_doctor_prefers_target_home_over_poisoned_acfs_home() {
    setup_installed_layout_env
    bind_installed_state_to_current_user

    mkdir -p "$TEST_ROOT_HOME/.acfs"
    cat > "$TEST_ROOT_HOME/.acfs/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "other",
  "target_home": "$TEST_ROOT_HOME/.acfs"
}
EOF

    local probe_file="$TEST_HOME/doctor-fix-source.env"
    cat > "$TEST_INSTALLED_ACFS/scripts/lib/doctor_fix.sh" <<EOF
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s\n' "\$HOME" "\${TARGET_HOME:-}" "\${ACFS_HOME:-}" > "$probe_file"
return 0 2>/dev/null || exit 0
EOF
    chmod +x "$TEST_INSTALLED_ACFS/scripts/lib/doctor_fix.sh"

    # Nothing here names the checkpoint's home, so no helper is sourced (923ee2e3).
    local refused_rc=0 refused_output=""
    refused_output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json 2>&1) || refused_rc=$?
    local refused_sourced=false
    [[ ! -e "$probe_file" ]] || refused_sourced=true

    # The checkpoint's home wins over a poisoned ACFS_HOME, and over a poisoned
    # TARGET_HOME or HOME as long as the other one names it.
    HOME="$TEST_ROOT_HOME"         ACFS_HOME="$TEST_ROOT_HOME/.acfs"         TARGET_HOME="$TEST_TARGET_HOME"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json >/dev/null 2>&1 || true
    local output=""
    output="$(cat "$probe_file" 2>/dev/null || true)"
    HOME="$TEST_TARGET_HOME"         ACFS_HOME="$TEST_ROOT_HOME/.acfs"         TARGET_HOME="$TEST_ROOT_HOME"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json >/dev/null 2>&1 || true
    output+=$'\n'"$(cat "$probe_file" 2>/dev/null || true)"

    local expected="HOME=$TEST_ROOT_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS"
    expected+=$'\n'"HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS"

    if [[ "$output" == "$expected" ]] \
        && [[ "$refused_rc" -ne 0 && "$refused_sourced" == false ]] \
        && [[ "$refused_output" == "acfs: cannot use custom runtime checkpoint $TEST_INSTALLED_ACFS/state.json: custom runtime target home does not match the account" ]]; then
        harness_pass "doctor sources doctor_fix with resolved target install context"
    else
        harness_fail "doctor sources doctor_fix with resolved target install context" \
            "output=$output refused_rc=$refused_rc refused_sourced=$refused_sourced refused=$refused_output"
    fi

    cleanup_mock_env
}

test_acfs_wrappers_prefer_passwd_home_over_mismatched_absolute_home() {
    setup_mock_env

    local passwd_home="$TEST_HOME/passwd-home"
    local poisoned_home="$TEST_HOME/poisoned-home"
    local failures=""

    mkdir -p "$passwd_home" "$poisoned_home" "$TEST_HOME/probe"

    while IFS='|' read -r label script_path; do
        [[ -n "$label" ]] || continue
        local sourceable_wrapper="$TEST_HOME/probe/${label}-sourceable.sh"
        local output=""
        local status=0

        sed '$d' "$script_path" > "$sourceable_wrapper"
        chmod +x "$sourceable_wrapper"

        output=$(
            HOME="$poisoned_home" PASSWD_HOME="$passwd_home" SOURCEABLE_WRAPPER="$sourceable_wrapper"                 bash -lc '
set -euo pipefail
source "$SOURCEABLE_WRAPPER"
resolve_current_user() { printf "tester\n"; }
resolve_home_for_user() { printf "%s\n" "$PASSWD_HOME"; }
resolve_current_home
' 2>&1
        ) || status=$?

        if [[ $status -ne 0 ]] || [[ "$output" != "$passwd_home" ]]; then
            printf -v failures '%s%s\n' "$failures" "${label}: status=${status} output=${output}"
        fi
    done <<EOF
acfs-update|$REPO_ROOT/scripts/acfs-update
acfs-global|$REPO_ROOT/scripts/acfs-global
EOF

    if [[ -z "$failures" ]]; then
        harness_pass "acfs wrappers prefer passwd home over mismatched absolute HOME"
    else
        harness_fail "acfs wrappers prefer passwd home over mismatched absolute HOME" "$failures"
    fi

    cleanup_mock_env
}


test_acfs_wrappers_ignore_poisoned_current_user_path_tools() {
    setup_mock_env

    local current_user=""
    local passwd_home=""
    local getent_bin=""
    local failures=""

    if [[ -x /usr/bin/id ]]; then
        current_user="$(/usr/bin/id -un 2>/dev/null || true)"
    elif [[ -x /bin/id ]]; then
        current_user="$(/bin/id -un 2>/dev/null || true)"
    else
        current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"
    fi

    if [[ -x /usr/bin/getent ]]; then
        getent_bin=/usr/bin/getent
    elif [[ -x /bin/getent ]]; then
        getent_bin=/bin/getent
    else
        getent_bin="$(command -v getent 2>/dev/null || true)"
    fi

    if [[ -n "$getent_bin" ]] && [[ -n "$current_user" ]]; then
        passwd_home="$("$getent_bin" passwd "$current_user" 2>/dev/null | cut -d: -f6)"
    fi
    if [[ -z "$passwd_home" ]] && [[ -n "$current_user" ]] && [[ -r /etc/passwd ]]; then
        passwd_home="$(awk -F: -v u="$current_user" '$1==u{print $6; exit}' /etc/passwd 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]] || [[ -z "$passwd_home" ]]; then
        harness_fail "acfs wrappers ignore poisoned current user path tools" "unable to determine current user/passwd home"
        cleanup_mock_env
        return
    fi

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    mkdir -p "$TEST_FAKE_BIN" "$TEST_HOME/probe"

    while IFS= read -r tool; do
        [[ -n "$tool" ]] || continue
        cat > "$TEST_FAKE_BIN/$tool" <<'EOF'
#!/usr/bin/env bash
exit 99
EOF
        chmod +x "$TEST_FAKE_BIN/$tool"
    done <<'EOF'
id
whoami
getent
EOF

    while IFS='|' read -r label script_path; do
        [[ -n "$label" ]] || continue
        local sourceable_wrapper="$TEST_HOME/probe/${label}-sourceable.sh"
        local output=""
        local status=0

        sed '$d' "$script_path" > "$sourceable_wrapper"
        chmod +x "$sourceable_wrapper"

        output=$(
            HOME="relative-home" SOURCEABLE_WRAPPER="$sourceable_wrapper" PATH="$TEST_FAKE_BIN:/usr/bin:/bin"                 bash -lc '
set -euo pipefail
source "$SOURCEABLE_WRAPPER"
resolve_current_home
' 2>&1
        ) || status=$?

        if [[ $status -ne 0 ]] || [[ "$output" != "$passwd_home" ]]; then
            printf -v failures '%s%s\n' "$failures" "${label}: status=${status} output=${output}"
        fi
    done <<EOF
acfs-update|$REPO_ROOT/scripts/acfs-update
acfs-global|$REPO_ROOT/scripts/acfs-global
EOF

    if [[ -z "$failures" ]]; then
        harness_pass "acfs wrappers ignore poisoned current user path tools"
    else
        harness_fail "acfs wrappers ignore poisoned current user path tools" "$failures"
    fi

    cleanup_mock_env
}

test_acfs_system_binary_resolvers_cover_usr_local() {
    local failures=""

    while IFS='|' read -r label script_path function_name variable_name; do
        [[ -n "$label" ]] || continue
        local function_body=""
        function_body="$(
            awk -v fn="$function_name" '
                $0 ~ "^[[:space:]]*" fn "\\(\\)[[:space:]]*\\{" { in_function = 1 }
                in_function { print }
                in_function && $0 ~ "^[[:space:]]*}[[:space:]]*$" { exit }
            ' "$script_path"
        )"
        if [[ -z "$function_body" ]]; then
            printf -v failures '%s%s missing function %s\n' "$failures" "$label" "$function_name"
            continue
        fi
        if ! grep -Fq "\"/usr/local/bin/\$$variable_name\"" <<< "$function_body" \
            || ! grep -Fq "\"/usr/local/sbin/\$$variable_name\"" <<< "$function_body"; then
            printf -v failures '%s%s missing /usr/local system binary candidates in %s\n' "$failures" "$label" "$function_name"
        fi
    done <<EOF
services-setup|$REPO_ROOT/scripts/services-setup.sh|services_setup_system_binary_path|name
install-workflow|$REPO_ROOT/scripts/install-acfs-workflow.sh|workflow_system_binary_path|name
acfs-update|$REPO_ROOT/scripts/acfs-update|system_binary_path|name
stack-lib|$REPO_ROOT/scripts/lib/stack.sh|_stack_system_binary_path|name
changelog-lib|$REPO_ROOT/scripts/lib/changelog.sh|changelog_system_binary_path|name
cheatsheet-lib|$REPO_ROOT/scripts/lib/cheatsheet.sh|cheatsheet_system_binary_path|name
continue-lib|$REPO_ROOT/scripts/lib/continue.sh|continue_system_binary_path|name
dashboard-lib|$REPO_ROOT/scripts/lib/dashboard.sh|dashboard_system_binary_path|name
export-config-lib|$REPO_ROOT/scripts/lib/export-config.sh|export_system_binary_path|name
github-api-lib|$REPO_ROOT/scripts/lib/github_api.sh|_github_api_system_binary_path|name
info-lib|$REPO_ROOT/scripts/lib/info.sh|info_system_binary_path|name
nightly-update-lib|$REPO_ROOT/scripts/lib/nightly_update.sh|system_binary_path|name
notifications-lib|$REPO_ROOT/scripts/lib/notifications.sh|notifications_system_binary_path|name
notify-lib|$REPO_ROOT/scripts/lib/notify.sh|_acfs_notify_system_binary_path|name
smoke-test-lib|$REPO_ROOT/scripts/lib/smoke_test.sh|_smoke_system_binary_path|name
state-lib|$REPO_ROOT/scripts/lib/state.sh|state_system_binary_path|name
status-lib|$REPO_ROOT/scripts/lib/status.sh|_status_system_binary_path|name
support-lib|$REPO_ROOT/scripts/lib/support.sh|support_system_binary_path|name
user-lib|$REPO_ROOT/scripts/lib/user.sh|user_system_binary_path|name
webhook-lib|$REPO_ROOT/scripts/lib/webhook.sh|webhook_system_binary_path|name
ubuntu-upgrade-lib|$REPO_ROOT/scripts/lib/ubuntu_upgrade.sh|ubuntu_system_binary_path|name
EOF

    # Privileged/bootstrap resolvers resolve only from OS-owned prefixes
    # (17718afb, fe0d314b): /usr/local is locally managed and must never be able
    # to shadow the tools these run, often as root. Pinned here so a later
    # "align every resolver" sweep cannot quietly re-add it.
    while IFS='|' read -r label script_path function_name variable_name; do
        [[ -n "$label" ]] || continue
        local function_body=""
        function_body="$(
            awk -v fn="$function_name" '
                $0 ~ "^[[:space:]]*" fn "\\(\\)[[:space:]]*\\{" { in_function = 1 }
                in_function { print }
                in_function && $0 ~ "^[[:space:]]*}[[:space:]]*$" { exit }
            ' "$script_path"
        )"
        if [[ -z "$function_body" ]]; then
            printf -v failures '%s%s missing function %s\n' "$failures" "$label" "$function_name"
            continue
        fi
        if ! grep -Fq "\"/usr/bin/\$$variable_name\"" <<< "$function_body" \
            || grep -Fq '/usr/local/' <<< "$function_body"; then
            printf -v failures '%s%s must resolve only from OS-owned prefixes in %s\n' "$failures" "$label" "$function_name"
        fi
    done <<EOF
install|$REPO_ROOT/install.sh|acfs_early_system_binary_path|name
preflight|$REPO_ROOT/scripts/preflight.sh|preflight_system_binary_path|name
acfs-global|$REPO_ROOT/scripts/acfs-global|system_binary_path|name
onboard|$REPO_ROOT/packages/onboard/onboard.sh|onboard_system_binary_path|name
install-helpers|$REPO_ROOT/scripts/lib/install_helpers.sh|_acfs_system_binary_path|name
update-early-lib|$REPO_ROOT/scripts/lib/update.sh|_update_early_system_binary_path|name
update-system-lib|$REPO_ROOT/scripts/lib/update.sh|update_system_binary_path|name
autofix-lib|$REPO_ROOT/scripts/lib/autofix.sh|autofix_system_binary_path|name
doctor-lib|$REPO_ROOT/scripts/lib/doctor.sh|_acfs_doctor_system_binary_path|name
doctor-fix-lib|$REPO_ROOT/scripts/lib/doctor_fix.sh|doctor_fix_system_binary_path|name
generated-install-all|$REPO_ROOT/scripts/generated/install_all.sh|acfs_generated_system_binary_path|name
generated-doctor-checks|$REPO_ROOT/scripts/generated/doctor_checks.sh|acfs_generated_system_binary_path|name
EOF

    while IFS='|' read -r label script_path function_name variable_name; do
        [[ -n "$label" ]] || continue
        local function_body=""
        function_body="$(
            awk -v fn="$function_name" '
                $0 ~ "^[[:space:]]*" fn "\\(\\)[[:space:]]*\\{" { in_function = 1 }
                in_function { print }
                in_function && $0 ~ "^[[:space:]]*}[[:space:]]*$" { exit }
            ' "$script_path"
        )"
        if [[ -z "$function_body" ]]; then
            printf -v failures '%s%s missing function %s\n' "$failures" "$label" "$function_name"
            continue
        fi
        if ! grep -Fq "\"/usr/local/bin/\$$variable_name\"" <<< "$function_body" \
            || ! grep -Fq "\"/usr/local/sbin/\$$variable_name\"" <<< "$function_body"; then
            printf -v failures '%s%s missing /usr/local command fallback in %s\n' "$failures" "$label" "$function_name"
        fi
    done <<EOF
install-target-lookup|$REPO_ROOT/install.sh|binary_path|name
preflight-target-lookup|$REPO_ROOT/scripts/preflight.sh|preflight_binary_path|name
services-setup-target-lookup|$REPO_ROOT/scripts/services-setup.sh|find_user_bin|name
stack-target-lookup|$REPO_ROOT/scripts/lib/stack.sh|_stack_target_command_path|cmd
update-target-lookup|$REPO_ROOT/scripts/lib/update.sh|update_binary_path|tool
doctor-target-lookup|$REPO_ROOT/scripts/lib/doctor.sh|doctor_binary_path|name
github-api-target-lookup|$REPO_ROOT/scripts/lib/github_api.sh|_github_api_binary_path|name
info-target-lookup|$REPO_ROOT/scripts/lib/info.sh|info_binary_path|name
smoke-target-lookup|$REPO_ROOT/scripts/lib/smoke_test.sh|_smoke_binary_path|name
status-target-lookup|$REPO_ROOT/scripts/lib/status.sh|_status_binary_path|name
onboard-target-lookup|$REPO_ROOT/packages/onboard/onboard.sh|onboard_runtime_binary_path|name
EOF

    if [[ -z "$failures" ]]; then
        harness_pass "acfs system binary resolvers: /usr/local for user tools, OS-owned only for privileged ones"
    else
        harness_fail "acfs system binary resolvers: /usr/local for user tools, OS-owned only for privileged ones" "$failures"
    fi
}

test_selected_system_binary_resolvers_reject_pathlike_names() {
    local failures=""
    local probe_dir="$HARNESS_ARTIFACT_DIR/resolver-probes"
    mkdir -p "$probe_dir"

    while IFS='|' read -r label script_path function_name; do
        [[ -n "$label" ]] || continue
        local function_body=""
        local resolver_output=""
        function_body="$(
            awk -v fn="$function_name" '
                $0 ~ "^[[:space:]]*" fn "\\(\\)[[:space:]]*\\{" { in_function = 1 }
                in_function { print }
                in_function && $0 ~ "^[[:space:]]*}[[:space:]]*$" { exit }
            ' "$script_path"
        )"
        if [[ -z "$function_body" ]]; then
            printf -v failures '%s%s missing function %s\n' "$failures" "$label" "$function_name"
            continue
        fi

        local probe_script="$probe_dir/$label.sh"
        {
            printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' "$function_body"
            cat <<'PROBE'
                for unsafe_name in "." ".." "../bash" "/bin/bash" "bash/../sh" "bash name"; do
                    if "$FUNCTION_NAME" "$unsafe_name" >/dev/null 2>&1; then
                        printf "%s accepted unsafe name: %s\n" "$FUNCTION_NAME" "$unsafe_name" >&2
                        exit 1
                    fi
                done
PROBE
        } > "$probe_script"
        if ! resolver_output="$(
            FUNCTION_NAME="$function_name" bash "$probe_script" 2>&1
        )"; then
            printf -v failures '%s%s accepted pathlike system binary names: %s\n' "$failures" "$label" "$resolver_output"
        fi
    done <<EOF
acfs-update|$REPO_ROOT/scripts/acfs-update|system_binary_path
acfs-global|$REPO_ROOT/scripts/acfs-global|system_binary_path
install-helpers|$REPO_ROOT/scripts/lib/install_helpers.sh|_acfs_system_binary_path
update-early-lib|$REPO_ROOT/scripts/lib/update.sh|_update_early_system_binary_path
update-system-lib|$REPO_ROOT/scripts/lib/update.sh|update_system_binary_path
stack-lib|$REPO_ROOT/scripts/lib/stack.sh|_stack_system_binary_path
notify-lib|$REPO_ROOT/scripts/lib/notify.sh|_acfs_notify_system_binary_path
notifications-lib|$REPO_ROOT/scripts/lib/notifications.sh|notifications_system_binary_path
webhook-lib|$REPO_ROOT/scripts/lib/webhook.sh|webhook_system_binary_path
ubuntu-upgrade-lib|$REPO_ROOT/scripts/lib/ubuntu_upgrade.sh|ubuntu_system_binary_path
generated-install-all|$REPO_ROOT/scripts/generated/install_all.sh|acfs_generated_system_binary_path
generated-doctor-checks|$REPO_ROOT/scripts/generated/doctor_checks.sh|acfs_generated_system_binary_path
EOF

    if [[ -z "$failures" ]]; then
        harness_pass "selected system binary resolvers reject pathlike names"
    else
        harness_fail "selected system binary resolvers reject pathlike names" "$failures"
    fi
}

test_acfs_update_wrapper_uses_system_state_target_home_when_getent_unavailable() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.acfs/scripts/lib" "$TEST_FAKE_BIN"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s SYSTEM_STATE=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${ACFS_SYSTEM_STATE_FILE:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh"

    local tool=""
    for tool in id whoami getent stat jq sed head env bash sudo runuser dirname; do
        cat > "$TEST_FAKE_BIN/$tool" <<EOF
#!/usr/bin/env bash
printf 'poisoned-$tool\n' >&2
exit 99
EOF
        chmod +x "$TEST_FAKE_BIN/$tool"
    done

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" USER="evil" LOGNAME="evil" PATH="$TEST_FAKE_BIN" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        /bin/bash "$TEST_HOME/probe/acfs-update" --dry-run 2>&1)

    if [[ "$output" == "HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS SYSTEM_STATE=$TEST_SYSTEM_STATE_FILE ARG1=--dry-run" ]]; then
        harness_pass "acfs-update wrapper uses system-state target_home when getent is unavailable"
    else
        harness_fail "acfs-update wrapper uses system-state target_home when getent is unavailable" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_repairs_runtime_home_on_direct_exec() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.acfs/scripts/lib"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="$TEST_ROOT_HOME/.acfs/state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs-update" --dry-run 2>&1)

    if [[ "$output" == "HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS ARG1=--dry-run" ]]; then
        harness_pass "acfs-update wrapper repairs runtime home on direct exec"
    else
        harness_fail "acfs-update wrapper repairs runtime home on direct exec" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home() {
    setup_system_state_target_home_env

    local stale_home="$TEST_HOME/stale-home"
    local sourceable_wrapper="$TEST_HOME/probe/acfs-update-sourceable.sh"
    local output=""

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.acfs/scripts/lib" "$stale_home"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"
    sed '$d' "$TEST_HOME/probe/acfs-update" > "$sourceable_wrapper"
    chmod +x "$sourceable_wrapper"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$stale_home"
}
EOF
    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh"

    output=$(env         HOME="$TEST_ROOT_HOME"         ACFS_STATE_FILE="$TEST_TARGET_HOME/.acfs/state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_TARGET_HOME="$TEST_TARGET_HOME"         SOURCEABLE_WRAPPER="$sourceable_wrapper"         bash -lc '
set -euo pipefail
source "$SOURCEABLE_WRAPPER"
getent_passwd_entry() {
    if [[ $# -eq 0 ]]; then
        printf "tester:x:1000:1000::%s:/bin/bash\n" "$TEST_TARGET_HOME"
        return 0
    fi
    if [[ "$1" == "tester" ]]; then
        printf "tester:x:1000:1000::%s:/bin/bash\n" "$TEST_TARGET_HOME"
        return 0
    fi
    return 2
}
resolve_current_user() { printf "tester\n"; }
main --help
' 2>&1)

    if [[ "$output" == "HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS ARG1=--help" ]]; then
        harness_pass "acfs-update wrapper prefers live home-adjacent acfs path over stale state target_home"
    else
        harness_fail "acfs-update wrapper prefers live home-adjacent acfs path over stale state target_home" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_repo_local_prefers_system_state_target_home_over_stale_explicit_env() {
    setup_system_state_target_home_only_env

    local repo_home="$TEST_HOME/repo-local"
    local stale_home="$TEST_HOME/stale-home"

    mkdir -p \
        "$repo_home/scripts/lib" \
        "$stale_home/.acfs"

    cp "$REPO_ROOT/scripts/acfs-update" "$repo_home/scripts/acfs-update"
    chmod +x "$repo_home/scripts/acfs-update"
    : > "$repo_home/acfs.manifest.yaml"

    cat > "$repo_home/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${1:-}"
EOF
    chmod +x "$repo_home/scripts/lib/update.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$stale_home" ACFS_HOME="$stale_home/.acfs" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$repo_home/scripts/acfs-update" --dry-run 2>&1)

    if [[ "$output" == "HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS ARG1=--dry-run" ]]; then
        harness_pass "acfs-update repo-local wrapper prefers system-state target_home over stale explicit env"
    else
        harness_fail "acfs-update repo-local wrapper prefers system-state target_home over stale explicit env" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_passes_bin_dir_from_state() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.acfs/scripts/lib"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    local custom_bin="$TEST_HOME/custom-bin"
    cat > "$TEST_TARGET_HOME/.acfs/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$custom_bin"
}
EOF

    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'ACFS_BIN_DIR=%s TARGET_HOME=%s\n' "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="$TEST_ROOT_HOME/.acfs/state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs-update" --dry-run 2>&1)

    if [[ "$output" == "ACFS_BIN_DIR=$custom_bin TARGET_HOME=$TEST_TARGET_HOME" ]]; then
        harness_pass "acfs-update wrapper passes persisted bin_dir from state"
    else
        harness_fail "acfs-update wrapper passes persisted bin_dir from state" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_prefers_state_bin_dir_over_poisoned_env() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.acfs/scripts/lib"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    local persisted_bin="$TEST_TARGET_HOME/.local/bin"
    local poisoned_bin="$TEST_HOME/poisoned-bin"
    cat > "$TEST_TARGET_HOME/.acfs/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$persisted_bin"
}
EOF

    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'ACFS_BIN_DIR=%s TARGET_HOME=%s\n' "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="$TEST_ROOT_HOME/.acfs/state.json" ACFS_BIN_DIR="$poisoned_bin" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs-update" --dry-run 2>&1)

    if [[ "$output" == "ACFS_BIN_DIR=$persisted_bin TARGET_HOME=$TEST_TARGET_HOME" ]]; then
        harness_pass "acfs-update wrapper prefers persisted bin_dir over poisoned env"
    else
        harness_fail "acfs-update wrapper prefers persisted bin_dir over poisoned env" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_ignores_other_user_home_bin_dir_from_state() {
    setup_cross_home_bin_dir_env

    mkdir -p "$TEST_HOME/probe" "$TEST_INSTALLED_ACFS/scripts/lib"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$STALE_HOME/.local/bin"
}
EOF
    cat > "$TEST_INSTALLED_ACFS/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'ACFS_BIN_DIR=%s TARGET_HOME=%s ARG1=%s\n' "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_INSTALLED_ACFS/scripts/lib/update.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_HOME/probe/acfs-update" --help 2>&1)

    if [[ "$output" == "ACFS_BIN_DIR= TARGET_HOME=$TEST_TARGET_HOME ARG1=--help" ]]; then
        harness_pass "acfs-update wrapper ignores other-user home bin_dir from state"
    else
        harness_fail "acfs-update wrapper ignores other-user home bin_dir from state" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_ignores_other_user_home_env_bin_dir_after_runtime_resolution() {
    setup_cross_home_bin_dir_env

    mkdir -p "$TEST_HOME/probe" "$TEST_INSTALLED_ACFS/scripts/lib"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME"
}
EOF
    cat > "$TEST_INSTALLED_ACFS/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'ACFS_BIN_DIR=%s TARGET_HOME=%s ARG1=%s\n' "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_INSTALLED_ACFS/scripts/lib/update.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" \
        ACFS_BIN_DIR="$STALE_HOME/.local/bin" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_HOME/probe/acfs-update" --help 2>&1)

    if [[ "$output" == "ACFS_BIN_DIR= TARGET_HOME=$TEST_TARGET_HOME ARG1=--help" ]]; then
        harness_pass "acfs-update wrapper ignores other-user home env bin_dir after runtime resolution"
    else
        harness_fail "acfs-update wrapper ignores other-user home env bin_dir after runtime resolution" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_discards_invalid_env_bin_dir_on_direct_exec() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.acfs/scripts/lib"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'ACFS_BIN_DIR=%s TARGET_HOME=%s\n' "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="$TEST_ROOT_HOME/.acfs/state.json" ACFS_BIN_DIR="relative/bin" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs-update" --dry-run 2>&1)

    if [[ "$output" == "ACFS_BIN_DIR= TARGET_HOME=$TEST_TARGET_HOME" ]]; then
        harness_pass "acfs-update wrapper discards invalid env bin_dir on direct exec"
    else
        harness_fail "acfs-update wrapper discards invalid env bin_dir on direct exec" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_discards_invalid_env_state_file_on_direct_exec() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.acfs/scripts/lib"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh"

    local output="" rc=0
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="relative-state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs-update" --dry-run 2>&1) || rc=$?

    if [[ "$rc" -ne 0 ]] \
        && [[ "$output" == *"ACFS_STATE_FILE must name an absolute checkpoint file"* ]] \
        && [[ "$output" != *"ARG1=--dry-run"* ]]; then
        harness_pass "acfs-update wrapper rejects invalid env state file on direct exec"
    else
        harness_fail "acfs-update wrapper rejects invalid env state file on direct exec" "rc=$rc output=$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_ignores_relative_home_state_trap() {
    setup_system_state_target_home_only_env

    local relative_home="relative-home"
    local stale_home="$TEST_HOME/$relative_home"

    mkdir -p \
        "$TEST_HOME/probe" \
        "$TEST_TARGET_HOME/.acfs/scripts/lib" \
        "$stale_home/.acfs/scripts/lib"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=live\n' "${TARGET_HOME:-}"
EOF
    cat > "$stale_home/.acfs/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$stale_home"
}
EOF
    cat > "$stale_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=stale\n' "${TARGET_HOME:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" "$stale_home/.acfs/scripts/lib/update.sh"

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$relative_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs-update" --dry-run 2>&1)

    if [[ "$output" == "TARGET_HOME=$TEST_TARGET_HOME SOURCE=live" ]]; then
        harness_pass "acfs-update wrapper ignores relative HOME state trap"
    else
        harness_fail "acfs-update wrapper ignores relative HOME state trap" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_does_not_guess_current_home_when_target_home_is_unresolved() {
    setup_mock_env

    TEST_ROOT_HOME="$TEST_HOME/root-home"
    TEST_FAKE_BIN="$TEST_HOME/fake-bin"

    mkdir -p "$TEST_ROOT_HOME" "$TEST_FAKE_BIN" "$TEST_HOME/probe"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    local custom_state="$TEST_HOME/system-state.json"
    cat > "$custom_state" <<'JSON'
{
  "target_user": "ubuntu"
}
JSON

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$custom_state" \
        bash "$TEST_HOME/probe/acfs-update" --dry-run 2>&1 || true)

    if [[ "$output" == *"Error: update.sh not found."* ]] \
        && [[ "$output" == *"Run from the repo or install ACFS first."* ]]; then
        harness_pass "acfs-update wrapper does not guess current HOME when target_home is unresolved"
    else
        harness_fail "acfs-update wrapper does not guess current HOME when target_home is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_refuses_stale_explicit_acfs_home_when_system_state_points_to_live_install() {
    setup_mock_env

    TEST_ROOT_HOME="$TEST_HOME/root-home"
    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    local live_home="$TEST_HOME/live-home"
    local stale_home="$TEST_HOME/stale-home"
    local current_user=""
    local system_state="$TEST_HOME/system-state.json"

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p \
        "$TEST_ROOT_HOME" \
        "$TEST_FAKE_BIN" \
        "$live_home/.acfs/scripts/lib" \
        "$stale_home/.acfs/scripts/lib" \
        "$TEST_HOME/probe"

    cat > "$live_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=live ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    cat > "$stale_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=stale ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$live_home/.acfs/scripts/lib/update.sh" "$stale_home/.acfs/scripts/lib/update.sh"

    cat > "$stale_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$stale_home"
}
EOF
    cat > "$system_state" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$live_home"
}
EOF

    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    # Since cff41e56 an explicit ACFS_HOME bound to another home is refused: the
    # stale updater never runs, and neither does a different installation's.
    local output="" rc=0 live_output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$stale_home/.acfs" \
        ACFS_SYSTEM_STATE_FILE="$system_state" \
        /bin/bash "$TEST_HOME/probe/acfs-update" --help 2>&1) || rc=$?
    live_output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$system_state" \
        /bin/bash "$TEST_HOME/probe/acfs-update" --help 2>&1)

    if [[ "$rc" -ne 0 ]] \
        && [[ "$output" == "acfs-update: cannot use custom ACFS_HOME checkpoint $stale_home/.acfs/state.json: custom ACFS_HOME target home does not match the account" ]] \
        && [[ "$live_output" == "TARGET_HOME=$live_home SOURCE=live ARG1=--help" ]]; then
        harness_pass "acfs-update wrapper refuses a stale explicit ACFS_HOME when system state points to live install"
    else
        harness_fail "acfs-update wrapper refuses a stale explicit ACFS_HOME when system state points to live install" "rc=$rc output=$output live=$live_output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_prefers_explicit_acfs_home_over_current_home_when_system_state_is_missing() {
    setup_mock_env

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    local current_home="$TEST_HOME/current-home"
    local explicit_home="$TEST_HOME/explicit-home"
    local current_user=""

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p \
        "$TEST_FAKE_BIN" \
        "$current_home/.acfs/scripts/lib" \
        "$explicit_home/.acfs/scripts/lib" \
        "$TEST_HOME/probe"

    cat > "$current_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$current_home"
}
EOF
    cat > "$explicit_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$explicit_home"
}
EOF
    cat > "$current_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=current ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    cat > "$explicit_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=explicit ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$current_home/.acfs/scripts/lib/update.sh" "$explicit_home/.acfs/scripts/lib/update.sh"

    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    # Since cff41e56 the explicit root must be bound to the account's home or to one
    # the caller names. Bound to neither, it is refused without falling back to the
    # current home's installation; bound to the current home, it wins over it.
    local unbound_output="" unbound_rc=0 output=""
    unbound_output=$(HOME="$current_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$explicit_home/.acfs" \
        ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json" \
        /bin/bash "$TEST_HOME/probe/acfs-update" --help 2>&1) || unbound_rc=$?
    cp "$current_home/.acfs/state.json" "$explicit_home/.acfs/state.json"
    output=$(HOME="$current_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$explicit_home/.acfs" \
        ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json" \
        /bin/bash "$TEST_HOME/probe/acfs-update" --help 2>&1)

    if [[ "$output" == "TARGET_HOME=$current_home SOURCE=explicit ARG1=--help" ]] \
        && [[ "$unbound_rc" -ne 0 ]] \
        && [[ "$unbound_output" == "acfs-update: cannot use custom ACFS_HOME checkpoint $explicit_home/.acfs/state.json: custom ACFS_HOME target home does not match the account" ]]; then
        harness_pass "acfs-update wrapper prefers explicit ACFS_HOME over current home when system state is missing"
    else
        harness_fail "acfs-update wrapper prefers explicit ACFS_HOME over current home when system state is missing" "output=$output unbound_rc=$unbound_rc unbound=$unbound_output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_ignores_poisoned_bin_dir_after_runtime_resolution() {
    setup_mock_env

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    local current_home="$TEST_HOME/current-home"
    local live_home="$TEST_HOME/live-home"
    local stale_bin="$TEST_HOME/stale-bin"
    local current_user=""
    local system_state="$TEST_HOME/system-state.json"

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p \
        "$TEST_FAKE_BIN" \
        "$current_home/.acfs" \
        "$live_home/.acfs/scripts/lib" \
        "$stale_bin" \
        "$TEST_HOME/probe"

    cat > "$current_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$current_home",
  "bin_dir": "$stale_bin"
}
EOF
    cat > "$live_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$live_home"
}
EOF
    cat > "$live_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s ACFS_BIN_DIR=%s ARG1=%s\n' "${TARGET_HOME:-}" "${ACFS_BIN_DIR:-}" "${1:-}"
EOF
    chmod +x "$live_home/.acfs/scripts/lib/update.sh"
    cat > "$system_state" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$live_home"
}
EOF

    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    local output=""
    output=$(HOME="$current_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_BIN_DIR="$stale_bin" \
        ACFS_SYSTEM_STATE_FILE="$system_state" \
        /bin/bash "$TEST_HOME/probe/acfs-update" --help 2>&1)

    if [[ "$output" == "TARGET_HOME=$live_home ACFS_BIN_DIR= ARG1=--help" ]]; then
        harness_pass "acfs-update wrapper ignores poisoned bin_dir after runtime resolution"
    else
        harness_fail "acfs-update wrapper ignores poisoned bin_dir after runtime resolution" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_ignores_stale_system_state_bin_dir_after_runtime_resolution() {
    setup_mock_env

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    local current_home="$TEST_HOME/current-home"
    local stale_home="$TEST_HOME/stale-home"
    local stale_bin="$TEST_HOME/stale-bin"
    local current_user=""
    local system_state="$TEST_HOME/system-state.json"

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p \
        "$TEST_FAKE_BIN" \
        "$current_home/.acfs/scripts/lib" \
        "$stale_bin" \
        "$TEST_HOME/probe"

    cat > "$current_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$current_home"
}
EOF
    cat > "$current_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s ACFS_BIN_DIR=%s ARG1=%s\n' "${TARGET_HOME:-}" "${ACFS_BIN_DIR:-}" "${1:-}"
EOF
    chmod +x "$current_home/.acfs/scripts/lib/update.sh"
    cat > "$system_state" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$stale_home",
  "bin_dir": "$stale_bin"
}
EOF

    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    local output=""
    output=$(HOME="$current_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$system_state" \
        /bin/bash "$TEST_HOME/probe/acfs-update" --help 2>&1)

    if [[ "$output" == "TARGET_HOME=$current_home ACFS_BIN_DIR= ARG1=--help" ]]; then
        harness_pass "acfs-update wrapper ignores stale system-state bin_dir after runtime resolution"
    else
        harness_fail "acfs-update wrapper ignores stale system-state bin_dir after runtime resolution" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_ignores_stale_home_adjacent_target_user() {
    setup_mock_env

    TEST_ROOT_HOME="$TEST_HOME/root-home"
    TEST_TARGET_HOME="$TEST_HOME/custom-home"
    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    local other_home="$TEST_HOME/other-home"
    local tool=""

    mkdir -p \
        "$TEST_ROOT_HOME" \
        "$TEST_TARGET_HOME/.acfs/scripts/lib" \
        "$other_home/.acfs/scripts/lib" \
        "$TEST_HOME/probe" \
        "$TEST_FAKE_BIN"

    cat > "$TEST_TARGET_HOME/.acfs/state.json" <<'JSON'
{
  "target_user": "otheruser"
}
JSON
    cat > "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=live ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    cat > "$other_home/.acfs/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=stale ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/scripts/lib/update.sh" "$other_home/.acfs/scripts/lib/update.sh"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    for tool in id whoami getent stat jq sed head env bash sudo runuser dirname; do
        cat > "$TEST_FAKE_BIN/$tool" <<EOF
#!/usr/bin/env bash
printf 'poisoned-$tool\n' >&2
exit 99
EOF
        chmod +x "$TEST_FAKE_BIN/$tool"
    done

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" USER="evil" LOGNAME="evil" PATH="$TEST_FAKE_BIN" \
        ACFS_STATE_FILE="$TEST_TARGET_HOME/.acfs/state.json" \
        /bin/bash "$TEST_HOME/probe/acfs-update" --help 2>&1)

    if [[ "$output" == "TARGET_HOME=$TEST_TARGET_HOME SOURCE=live ARG1=--help" ]]; then
        harness_pass "acfs-update wrapper ignores stale home-adjacent target_user"
    else
        harness_fail "acfs-update wrapper ignores stale home-adjacent target_user" "$output"
    fi

    cleanup_mock_env
}

test_acfs_update_wrapper_uses_installed_layout_state_context() {
    setup_installed_layout_env

    local current_user=""
    local custom_bin="$TEST_HOME/custom-bin"
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p "$TEST_HOME/probe" "$custom_bin"
    cp "$REPO_ROOT/scripts/acfs-update" "$TEST_HOME/probe/acfs-update"
    chmod +x "$TEST_HOME/probe/acfs-update"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$custom_bin"
}
EOF
    cat > "$TEST_INSTALLED_ACFS/scripts/lib/update.sh" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s STATE=%s BIN=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${ACFS_STATE_FILE:-}" "${ACFS_BIN_DIR:-}" "${1:-}"
EOF
    chmod +x "$TEST_INSTALLED_ACFS/scripts/lib/update.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         bash "$TEST_HOME/probe/acfs-update" --help 2>&1)

    if [[ "$output" == "HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS STATE=$TEST_INSTALLED_ACFS/state.json BIN=$custom_bin ARG1=--help" ]]; then
        harness_pass "acfs-update wrapper uses installed-layout state context"
    else
        harness_fail "acfs-update wrapper uses installed-layout state context" "$output"
    fi

    cleanup_mock_env
}


test_acfs_global_wrapper_uses_system_state_target_home_when_getent_unavailable() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.local/bin" "$TEST_FAKE_BIN"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    cat > "$TEST_TARGET_HOME/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s SYSTEM_STATE=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${ACFS_SYSTEM_STATE_FILE:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/acfs"

    local tool=""
    for tool in id whoami getent stat jq sed head env bash sudo runuser dirname; do
        cat > "$TEST_FAKE_BIN/$tool" <<EOF
#!/usr/bin/env bash
printf 'poisoned-$tool\n' >&2
exit 99
EOF
        chmod +x "$TEST_FAKE_BIN/$tool"
    done

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" USER="evil" LOGNAME="evil" PATH="$TEST_FAKE_BIN" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        /bin/bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS SYSTEM_STATE=$TEST_SYSTEM_STATE_FILE ARG1=version" ]]; then
        harness_pass "global acfs wrapper uses system-state target_home when getent is unavailable"
    else
        harness_fail "global acfs wrapper uses system-state target_home when getent is unavailable" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_repairs_runtime_home_on_direct_exec() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.local/bin"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    cat > "$TEST_TARGET_HOME/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="$TEST_ROOT_HOME/.acfs/state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS ARG1=version" ]]; then
        harness_pass "global acfs wrapper repairs runtime home on direct exec"
    else
        harness_fail "global acfs wrapper repairs runtime home on direct exec" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home() {
    setup_system_state_target_home_env

    local stale_home="$TEST_HOME/stale-home"
    local sourceable_wrapper="$TEST_HOME/probe/acfs-sourceable.sh"
    local output=""

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.local/bin" "$stale_home"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"
    sed '$d' "$TEST_HOME/probe/acfs" > "$sourceable_wrapper"
    chmod +x "$sourceable_wrapper"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$stale_home"
}
EOF
    cat > "$TEST_TARGET_HOME/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/acfs"

    output=$(env         HOME="$TEST_ROOT_HOME"         ACFS_STATE_FILE="$TEST_TARGET_HOME/.acfs/state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_TARGET_HOME="$TEST_TARGET_HOME"         SOURCEABLE_WRAPPER="$sourceable_wrapper"         bash -lc '
set -euo pipefail
source "$SOURCEABLE_WRAPPER"
getent_passwd_entry() {
    if [[ $# -eq 0 ]]; then
        printf "tester:x:1000:1000::%s:/bin/bash\n" "$TEST_TARGET_HOME"
        return 0
    fi
    if [[ "$1" == "tester" ]]; then
        printf "tester:x:1000:1000::%s:/bin/bash\n" "$TEST_TARGET_HOME"
        return 0
    fi
    return 2
}
resolve_current_user() { printf "tester\n"; }
main version
' 2>&1)

    if [[ "$output" == "HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS ARG1=version" ]]; then
        harness_pass "global acfs wrapper prefers live home-adjacent acfs path over stale state target_home"
    else
        harness_fail "global acfs wrapper prefers live home-adjacent acfs path over stale state target_home" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_runs_direct_when_owner_unknown_but_target_home_known() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.local/bin"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    cat > "$TEST_TARGET_HOME/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${1:-}"
EOF
    cat > "$TEST_FAKE_BIN/stat" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "-c" ]] && [[ "$2" == "%U" ]]; then
    printf 'UNKNOWN\n'
    exit 0
fi
exec /usr/bin/stat "$@"
EOF
    cat > "$TEST_FAKE_BIN/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo-called=%s\n' "$*"
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/acfs" "$TEST_FAKE_BIN/stat" "$TEST_FAKE_BIN/sudo"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="$TEST_ROOT_HOME/.acfs/state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS ARG1=version" ]]; then
        harness_pass "global acfs wrapper runs direct when owner is unknown but target_home is known"
    else
        harness_fail "global acfs wrapper runs direct when owner is unknown but target_home is known" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_passes_bin_dir_from_state() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.acfs/bin"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    local custom_bin="$TEST_HOME/custom-bin"
    cat > "$TEST_TARGET_HOME/.acfs/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$custom_bin"
}
EOF

    cat > "$TEST_TARGET_HOME/.acfs/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'ACFS_BIN_DIR=%s TARGET_HOME=%s\n' "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/bin/acfs"

    local output="" explicit_output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs" version 2>&1)
    explicit_output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="$TEST_ROOT_HOME/.acfs/state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "ACFS_BIN_DIR=$custom_bin TARGET_HOME=$TEST_TARGET_HOME" ]] \
        && [[ "$explicit_output" == "ACFS_BIN_DIR= TARGET_HOME=$TEST_TARGET_HOME" ]]; then
        harness_pass "global acfs wrapper passes persisted bin_dir from state"
    else
        harness_fail "global acfs wrapper passes persisted bin_dir from state" "default=[$output] explicit=[$explicit_output]"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_prefers_state_bin_dir_over_poisoned_env() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.acfs/bin"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    local persisted_bin="$TEST_TARGET_HOME/.local/bin"
    local poisoned_bin="$TEST_HOME/poisoned-bin"
    cat > "$TEST_TARGET_HOME/.acfs/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$persisted_bin"
}
EOF

    cat > "$TEST_TARGET_HOME/.acfs/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'ACFS_BIN_DIR=%s TARGET_HOME=%s\n' "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.acfs/bin/acfs"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="" ACFS_BIN_DIR="$poisoned_bin" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "ACFS_BIN_DIR=$persisted_bin TARGET_HOME=$TEST_TARGET_HOME" ]]; then
        harness_pass "global acfs wrapper prefers persisted bin_dir over poisoned env"
    else
        harness_fail "global acfs wrapper prefers persisted bin_dir over poisoned env" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_ignores_other_user_home_bin_dir_from_state() {
    setup_cross_home_bin_dir_env

    mkdir -p "$TEST_HOME/probe" "$TEST_INSTALLED_ACFS/bin"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$STALE_HOME/.local/bin"
}
EOF
    cat > "$TEST_INSTALLED_ACFS/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'ACFS_BIN_DIR=%s TARGET_HOME=%s ARG1=%s\n' "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_INSTALLED_ACFS/bin/acfs"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "ACFS_BIN_DIR= TARGET_HOME=$TEST_TARGET_HOME ARG1=version" ]]; then
        harness_pass "global acfs wrapper ignores other-user home bin_dir from state"
    else
        harness_fail "global acfs wrapper ignores other-user home bin_dir from state" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_ignores_other_user_home_env_bin_dir_after_runtime_resolution() {
    setup_cross_home_bin_dir_env

    mkdir -p "$TEST_HOME/probe" "$TEST_INSTALLED_ACFS/bin"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME"
}
EOF
    cat > "$TEST_INSTALLED_ACFS/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'ACFS_BIN_DIR=%s TARGET_HOME=%s ARG1=%s\n' "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_INSTALLED_ACFS/bin/acfs"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" \
        ACFS_BIN_DIR="$STALE_HOME/.local/bin" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "ACFS_BIN_DIR= TARGET_HOME=$TEST_TARGET_HOME ARG1=version" ]]; then
        harness_pass "global acfs wrapper ignores other-user home env bin_dir after runtime resolution"
    else
        harness_fail "global acfs wrapper ignores other-user home env bin_dir after runtime resolution" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_discards_invalid_env_bin_dir_on_direct_exec() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.local/bin"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    cat > "$TEST_TARGET_HOME/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'ACFS_BIN_DIR=%s TARGET_HOME=%s\n' "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/acfs"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="$TEST_ROOT_HOME/.acfs/state.json" ACFS_BIN_DIR="relative/bin" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "ACFS_BIN_DIR= TARGET_HOME=$TEST_TARGET_HOME" ]]; then
        harness_pass "global acfs wrapper discards invalid env bin_dir on direct exec"
    else
        harness_fail "global acfs wrapper discards invalid env bin_dir on direct exec" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_discards_invalid_env_state_file_on_direct_exec() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_HOME/probe" "$TEST_TARGET_HOME/.local/bin"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    cat > "$TEST_TARGET_HOME/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/acfs"

    local output="" rc=0
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_ROOT_HOME/.acfs" TARGET_HOME="$TEST_ROOT_HOME" \
        ACFS_STATE_FILE="relative-state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs" version 2>&1) || rc=$?

    if [[ "$rc" -ne 0 ]] \
        && [[ "$output" == *"ACFS_STATE_FILE must be an absolute non-root path"* ]] \
        && [[ "$output" != *"ARG1=version"* ]]; then
        harness_pass "global acfs wrapper rejects invalid env state file on direct exec"
    else
        harness_fail "global acfs wrapper rejects invalid env state file on direct exec" "rc=$rc output=$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_ignores_relative_home_state_trap() {
    setup_system_state_target_home_only_env

    local relative_home="relative-home"
    local stale_home="$TEST_HOME/$relative_home"

    mkdir -p \
        "$TEST_HOME/probe" \
        "$TEST_TARGET_HOME/.local/bin" \
        "$stale_home/.acfs" \
        "$stale_home/.local/bin"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    cat > "$TEST_TARGET_HOME/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=live ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    cat > "$stale_home/.acfs/state.json" <<EOF
{
  "target_user": "tester",
  "target_home": "$stale_home"
}
EOF
    cat > "$stale_home/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=stale ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/acfs" "$stale_home/.local/bin/acfs"

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$relative_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "TARGET_HOME=$TEST_TARGET_HOME SOURCE=live ARG1=version" ]]; then
        harness_pass "global acfs wrapper ignores relative HOME state trap"
    else
        harness_fail "global acfs wrapper ignores relative HOME state trap" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_does_not_guess_current_home_when_target_home_is_unresolved() {
    setup_mock_env

    TEST_ROOT_HOME="$TEST_HOME/root-home"
    TEST_FAKE_BIN="$TEST_HOME/fake-bin"

    mkdir -p "$TEST_ROOT_HOME" "$TEST_FAKE_BIN" "$TEST_HOME/probe"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"

    local custom_state="$TEST_HOME/system-state.json"
    cat > "$custom_state" <<'JSON'
{
  "target_user": "ubuntu"
}
JSON

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$custom_state" \
        bash "$TEST_HOME/probe/acfs" version 2>&1 || true)

    if [[ "$output" == *"Unable to determine the ACFS owner automatically."* ]] \
        && [[ "$output" != *"Expected at: $TEST_ROOT_HOME/.local/bin/acfs"* ]] \
        && [[ "$output" != *"user 'ubuntu'"* ]]; then
        harness_pass "global acfs wrapper does not guess current HOME when target_home is unresolved"
    else
        harness_fail "global acfs wrapper does not guess current HOME when target_home is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_refuses_stale_explicit_acfs_home_when_system_state_points_to_live_install() {
    setup_mock_env

    TEST_ROOT_HOME="$TEST_HOME/root-home"
    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    local live_home="$TEST_HOME/live-home"
    local stale_home="$TEST_HOME/stale-home"
    local current_user=""
    local system_state="$TEST_HOME/system-state.json"

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p \
        "$TEST_ROOT_HOME" \
        "$TEST_FAKE_BIN" \
        "$live_home/.local/bin" \
        "$stale_home/.acfs/bin" \
        "$stale_home/.acfs/scripts/lib" \
        "$TEST_HOME/probe"

    cat > "$live_home/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=live ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    # A complete runtime, so only the identity in its checkpoint can refuse it.
    cat > "$stale_home/.acfs/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=stale ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$live_home/.local/bin/acfs" "$stale_home/.acfs/bin/acfs"

    cat > "$stale_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$stale_home"
}
EOF
    cat > "$system_state" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$live_home"
}
EOF

    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    # Since 923ee2e3 an explicit ACFS_HOME bound to another home is refused: the
    # stale acfs never runs, and neither does a different installation's.
    local output="" rc=0 live_output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$stale_home/.acfs" \
        ACFS_SYSTEM_STATE_FILE="$system_state" \
        /bin/bash "$TEST_HOME/probe/acfs" version 2>&1) || rc=$?
    live_output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$system_state" \
        /bin/bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$rc" -ne 0 ]] \
        && [[ "$output" == "acfs: cannot use custom ACFS_HOME checkpoint $stale_home/.acfs/state.json: custom runtime target home does not match the account" ]] \
        && [[ "$live_output" == "TARGET_HOME=$live_home SOURCE=live ARG1=version" ]]; then
        harness_pass "global acfs wrapper refuses a stale explicit ACFS_HOME when system state points to live install"
    else
        harness_fail "global acfs wrapper refuses a stale explicit ACFS_HOME when system state points to live install" "rc=$rc output=$output live=$live_output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_prefers_explicit_acfs_home_over_current_home_when_system_state_is_missing() {
    setup_mock_env

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    local current_home="$TEST_HOME/current-home"
    local explicit_home="$TEST_HOME/explicit-home"
    local current_user=""

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p \
        "$TEST_FAKE_BIN" \
        "$current_home/.acfs" \
        "$current_home/.local/bin" \
        "$explicit_home/.acfs" \
        "$explicit_home/.local/bin" \
        "$TEST_HOME/probe"

    cat > "$current_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$current_home"
}
EOF
    cat > "$explicit_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$explicit_home"
}
EOF
    cat > "$current_home/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=current ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    # The dispatcher runs an explicit root's own bin/acfs, laid out as the
    # installer does it.
    mkdir -p "$explicit_home/.acfs/bin" "$explicit_home/.acfs/scripts/lib"
    cat > "$explicit_home/.acfs/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=explicit ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$current_home/.local/bin/acfs" "$explicit_home/.acfs/bin/acfs"

    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    # Since 923ee2e3 the explicit root must be bound to the account's home or to one
    # the caller names. Bound to neither, it is refused without falling back to the
    # current home's installation; bound to the current home, it wins over it.
    local unbound_output="" unbound_rc=0 output=""
    unbound_output=$(HOME="$current_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$explicit_home/.acfs" \
        ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json" \
        /bin/bash "$TEST_HOME/probe/acfs" version 2>&1) || unbound_rc=$?
    cp "$current_home/.acfs/state.json" "$explicit_home/.acfs/state.json"
    output=$(HOME="$current_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_HOME="$explicit_home/.acfs" \
        ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json" \
        /bin/bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "TARGET_HOME=$current_home SOURCE=explicit ARG1=version" ]] \
        && [[ "$unbound_rc" -ne 0 ]] \
        && [[ "$unbound_output" == "acfs: cannot use custom ACFS_HOME checkpoint $explicit_home/.acfs/state.json: custom runtime target home does not match the account" ]]; then
        harness_pass "global acfs wrapper prefers explicit ACFS_HOME over current home when system state is missing"
    else
        harness_fail "global acfs wrapper prefers explicit ACFS_HOME over current home when system state is missing" "output=$output unbound_rc=$unbound_rc unbound=$unbound_output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_ignores_poisoned_bin_dir_after_runtime_resolution() {
    setup_mock_env

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    local current_home="$TEST_HOME/current-home"
    local live_home="$TEST_HOME/live-home"
    local stale_bin="$TEST_HOME/stale-bin"
    local current_user=""
    local system_state="$TEST_HOME/system-state.json"

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p \
        "$TEST_FAKE_BIN" \
        "$current_home/.acfs" \
        "$live_home/.local/bin" \
        "$live_home/.acfs" \
        "$stale_bin" \
        "$TEST_HOME/probe"

    cat > "$current_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$current_home",
  "bin_dir": "$stale_bin"
}
EOF
    cat > "$live_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$live_home"
}
EOF
    cat > "$live_home/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s ACFS_BIN_DIR=%s ARG1=%s\n' "${TARGET_HOME:-}" "${ACFS_BIN_DIR:-}" "${1:-}"
EOF
    chmod +x "$live_home/.local/bin/acfs"
    cat > "$system_state" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$live_home"
}
EOF

    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    local output=""
    output=$(HOME="$current_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_BIN_DIR="$stale_bin" \
        ACFS_SYSTEM_STATE_FILE="$system_state" \
        /bin/bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "TARGET_HOME=$live_home ACFS_BIN_DIR= ARG1=version" ]]; then
        harness_pass "global acfs wrapper ignores poisoned bin_dir after runtime resolution"
    else
        harness_fail "global acfs wrapper ignores poisoned bin_dir after runtime resolution" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_ignores_stale_system_state_bin_dir_after_runtime_resolution() {
    setup_mock_env

    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    local current_home="$TEST_HOME/current-home"
    local stale_home="$TEST_HOME/stale-home"
    local stale_bin="$TEST_HOME/stale-bin"
    local current_user=""
    local system_state="$TEST_HOME/system-state.json"

    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p \
        "$TEST_FAKE_BIN" \
        "$current_home/.acfs" \
        "$current_home/.local/bin" \
        "$stale_bin" \
        "$TEST_HOME/probe"

    cat > "$current_home/.acfs/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$current_home"
}
EOF
    cat > "$current_home/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s ACFS_BIN_DIR=%s ARG1=%s\n' "${TARGET_HOME:-}" "${ACFS_BIN_DIR:-}" "${1:-}"
EOF
    chmod +x "$current_home/.local/bin/acfs"
    cat > "$system_state" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$stale_home",
  "bin_dir": "$stale_bin"
}
EOF

    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    local output=""
    output=$(HOME="$current_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        ACFS_SYSTEM_STATE_FILE="$system_state" \
        /bin/bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "TARGET_HOME=$current_home ACFS_BIN_DIR= ARG1=version" ]]; then
        harness_pass "global acfs wrapper ignores stale system-state bin_dir after runtime resolution"
    else
        harness_fail "global acfs wrapper ignores stale system-state bin_dir after runtime resolution" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_ignores_stale_home_adjacent_target_user() {
    setup_mock_env

    TEST_ROOT_HOME="$TEST_HOME/root-home"
    TEST_TARGET_HOME="$TEST_HOME/custom-home"
    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    local other_home="$TEST_HOME/other-home"
    local tool=""

    mkdir -p \
        "$TEST_ROOT_HOME" \
        "$TEST_TARGET_HOME/.acfs" \
        "$TEST_TARGET_HOME/.local/bin" \
        "$other_home/.local/bin" \
        "$TEST_HOME/probe" \
        "$TEST_FAKE_BIN"

    cat > "$TEST_TARGET_HOME/.acfs/state.json" <<'JSON'
{
  "target_user": "otheruser"
}
JSON
    cat > "$TEST_TARGET_HOME/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=live ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    cat > "$other_home/.local/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'TARGET_HOME=%s SOURCE=stale ARG1=%s\n' "${TARGET_HOME:-}" "${1:-}"
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/acfs" "$other_home/.local/bin/acfs"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    for tool in id whoami getent stat jq sed head env bash sudo runuser dirname; do
        cat > "$TEST_FAKE_BIN/$tool" <<EOF
#!/usr/bin/env bash
printf 'poisoned-$tool\n' >&2
exit 99
EOF
        chmod +x "$TEST_FAKE_BIN/$tool"
    done

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" USER="evil" LOGNAME="evil" PATH="$TEST_FAKE_BIN" \
        ACFS_STATE_FILE="$TEST_TARGET_HOME/.acfs/state.json" \
        /bin/bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "TARGET_HOME=$TEST_TARGET_HOME SOURCE=live ARG1=version" ]]; then
        harness_pass "global acfs wrapper ignores stale home-adjacent target_user"
    else
        harness_fail "global acfs wrapper ignores stale home-adjacent target_user" "$output"
    fi

    cleanup_mock_env
}

test_acfs_global_wrapper_uses_installed_layout_state_context() {
    setup_installed_layout_env

    local current_user=""
    local custom_bin="$TEST_HOME/custom-bin"
    current_user="$(id -un 2>/dev/null || whoami 2>/dev/null || true)"

    mkdir -p "$TEST_HOME/probe" "$custom_bin"
    cp "$REPO_ROOT/scripts/acfs-global" "$TEST_HOME/probe/acfs"
    chmod +x "$TEST_HOME/probe/acfs"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "target_user": "$current_user",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$custom_bin"
}
EOF
    cat > "$TEST_INSTALLED_ACFS/bin/acfs" <<'EOF'
#!/usr/bin/env bash
printf 'HOME=%s TARGET_HOME=%s ACFS_HOME=%s STATE=%s BIN=%s ARG1=%s\n' "$HOME" "${TARGET_HOME:-}" "${ACFS_HOME:-}" "${ACFS_STATE_FILE:-}" "${ACFS_BIN_DIR:-}" "${1:-}"
EOF
    chmod +x "$TEST_INSTALLED_ACFS/bin/acfs"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         bash "$TEST_HOME/probe/acfs" version 2>&1)

    if [[ "$output" == "HOME=$TEST_TARGET_HOME TARGET_HOME=$TEST_TARGET_HOME ACFS_HOME=$TEST_INSTALLED_ACFS STATE=$TEST_INSTALLED_ACFS/state.json BIN=$custom_bin ARG1=version" ]]; then
        harness_pass "global acfs wrapper uses installed-layout state context"
    else
        harness_fail "global acfs wrapper uses installed-layout state context" "$output"
    fi

    cleanup_mock_env
}


test_doctor_manifest_checks_prefer_system_bins_over_current_shell_path() {
    setup_installed_layout_env
    bind_installed_state_to_current_user

    local sourceable_doctor="$TEST_HOME/sourceable-doctor.sh"
    sed '$d' "$DOCTOR_SH" > "$sourceable_doctor"
    chmod +x "$sourceable_doctor"

    cat > "$TEST_FAKE_BIN/curl" <<'EOF'
#!/usr/bin/env bash
echo POISONED_CURL
EOF
    chmod +x "$TEST_FAKE_BIN/curl"

    local current_user=""
    current_user="$(id -un)"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" CURRENT_USER="$current_user"         TARGET_USER="$current_user" TARGET_HOME="$TEST_TARGET_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS"         ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" ACFS_BIN_DIR="$TEST_TARGET_HOME/.local/bin"         bash -c 'source "$1" >/dev/null 2>&1 || true; TARGET_USER="$CURRENT_USER"; TARGET_HOME="$2"; ACFS_BIN_DIR="$3"; _doctor_run_manifest_check target_user "command -v curl"' _ "$sourceable_doctor" "$TEST_TARGET_HOME" "$TEST_TARGET_HOME/.local/bin")

    if [[ -n "$output" ]] && [[ "$output" != "$TEST_FAKE_BIN/curl" ]] && [[ "$output" != "POISONED_CURL" ]]; then
        harness_pass "doctor manifest checks prefer system bins over current-shell PATH"
    else
        harness_fail "doctor manifest checks prefer system bins over current-shell PATH" "$output"
    fi

    cleanup_mock_env
}

test_doctor_manifest_checks_fail_closed_when_target_home_is_unresolved() {
    setup_installed_layout_env

    local sourceable_doctor="$TEST_HOME/sourceable-doctor.sh"
    sed '$d' "$DOCTOR_SH" > "$sourceable_doctor"
    chmod +x "$sourceable_doctor"

    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
    cat > "$TEST_FAKE_BIN/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo-called=%s\n' "$*"
EOF
    chmod +x "$TEST_FAKE_BIN/getent" "$TEST_FAKE_BIN/sudo"

    # A caller naming an account other than the checkpoint's is refused before any
    # check (923ee2e3); load a valid context, then lose the target underneath it.
    bind_installed_state_to_current_user
    local current_user="" refused_output="" refused_rc=0
    current_user="$(id -un)"
    refused_output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TARGET_USER="missinguser" TARGET_HOME="$TEST_TARGET_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json 2>&1) || refused_rc=$?

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TARGET_USER="$current_user" TARGET_HOME="$TEST_TARGET_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" \
        ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" ACFS_BIN_DIR="$TEST_TARGET_HOME/.local/bin" \
        bash -c 'source "$1" >/dev/null 2>&1 || true; TARGET_USER="missinguser"; TARGET_HOME=""; _doctor_run_manifest_check target_user "printf unreachable\\n"' _ "$sourceable_doctor" 2>&1 || true)

    if [[ "$output" == *"Invalid TARGET_HOME for 'missinguser': <empty> (must be an absolute path and cannot be '/')"* ]] \
        && [[ "$output" != *"sudo-called="* ]] \
        && [[ "$output" != *"unreachable"* ]] \
        && [[ "$refused_rc" -ne 0 ]] \
        && [[ "$refused_output" == "acfs: cannot use custom runtime checkpoint $TEST_INSTALLED_ACFS/state.json: custom runtime belongs to another target account" ]]; then
        harness_pass "doctor manifest checks fail closed when target_home is unresolved"
    else
        harness_fail "doctor manifest checks fail closed when target_home is unresolved" "output=$output refused_rc=$refused_rc refused=$refused_output"
    fi

    cleanup_mock_env
}

test_doctor_manifest_checks_reject_invalid_target_user_before_sudo() {
    setup_installed_layout_env

    local sourceable_doctor="$TEST_HOME/sourceable-doctor.sh"
    sed '$d' "$DOCTOR_SH" > "$sourceable_doctor"
    chmod +x "$sourceable_doctor"

    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
printf 'getent-called=%s\n' "$*"
exit 2
EOF
    cat > "$TEST_FAKE_BIN/runuser" <<'EOF'
#!/usr/bin/env bash
printf 'runuser-called=%s\n' "$*"
EOF
    cat > "$TEST_FAKE_BIN/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo-called=%s\n' "$*"
EOF
    chmod +x "$TEST_FAKE_BIN/getent" "$TEST_FAKE_BIN/runuser" "$TEST_FAKE_BIN/sudo"

    # Since 923ee2e3 the doctor only loads with the checkpoint's own account.
    bind_installed_state_to_current_user
    local current_user=""
    current_user="$(id -un)"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TARGET_USER="$current_user" TARGET_HOME="$TEST_TARGET_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" \
        ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" \
        bash -c 'source "$1" >/dev/null 2>&1 || true; TARGET_USER="../bad user"; TARGET_HOME=""; _doctor_run_manifest_check target_user "printf unreachable\\n"' _ "$sourceable_doctor" 2>&1 || true)

    if [[ "$output" == *"Invalid TARGET_USER '../bad user' (expected: lowercase user name like 'ubuntu')"* ]] \
        && [[ "$output" != *"getent-called="* ]] \
        && [[ "$output" != *"sudo-called="* ]] \
        && [[ "$output" != *"runuser-called="* ]] \
        && [[ "$output" != *"unreachable"* ]]; then
        harness_pass "doctor manifest checks reject invalid target_user before sudo"
    else
        harness_fail "doctor manifest checks reject invalid target_user before sudo" "$output"
    fi

    cleanup_mock_env
}

test_doctor_root_manifest_checks_run_when_target_home_is_unresolved() {
    setup_installed_layout_env

    local sourceable_doctor="$TEST_HOME/sourceable-doctor.sh"
    sed '$d' "$DOCTOR_SH" > "$sourceable_doctor"
    chmod +x "$sourceable_doctor"

    cat > "$TEST_FAKE_BIN/getent" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
    cat > "$TEST_FAKE_BIN/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo-called=%s\n' "$*"
EOF
    chmod +x "$TEST_FAKE_BIN/getent" "$TEST_FAKE_BIN/sudo"

    # Since 923ee2e3 the doctor only loads with the checkpoint's own account.
    bind_installed_state_to_current_user
    local current_user=""
    current_user="$(id -un)"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        TARGET_USER="$current_user" TARGET_HOME="$TEST_TARGET_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" \
        ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" \
        bash -c 'source "$1" >/dev/null 2>&1 || true; TARGET_USER="missinguser"; TARGET_HOME=""; _doctor_run_manifest_check root "printf root-check-ran\\n"' _ "$sourceable_doctor" 2>&1 || true)

    if { [[ "$output" == *'sudo-called=-n env TARGET_USER=missinguser PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin bash -o pipefail -c printf root-check-ran\n'* ]] \
        || [[ "$output" == *"root-check-ran"* ]]; } \
        && [[ "$output" != *"Invalid TARGET_HOME"* ]]; then
        harness_pass "doctor root manifest checks still run when target_home is unresolved"
    else
        harness_fail "doctor root manifest checks still run when target_home is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_doctor_deep_optional_probe_ignores_current_shell_only_path_entries() {
    setup_installed_layout_env
    bind_installed_state_to_current_user

    local sourceable_doctor="$TEST_HOME/sourceable-doctor.sh"
    sed '$d' "$DOCTOR_SH" > "$sourceable_doctor"
    chmod +x "$sourceable_doctor"

    cat > "$TEST_FAKE_BIN/current-shell-only-tool" <<'EOF'
#!/usr/bin/env bash
echo current-shell-only-tool
EOF
    chmod +x "$TEST_FAKE_BIN/current-shell-only-tool"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TARGET_USER="$(id -un)" TARGET_HOME="$TEST_TARGET_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS"         ACFS_STATE_FILE="$TEST_INSTALLED_ACFS/state.json" ACFS_BIN_DIR="$TEST_TARGET_HOME/.local/bin"         bash -c 'source "$1" >/dev/null 2>&1 || true; JSON_MODE=true; PASS_COUNT=0; WARN_COUNT=0; FAIL_COUNT=0; JSON_CHECKS=(); deep_check_optional_probe "deep.test.current_shell_only_tool" "Current-shell-only tool probe" "current-shell-only-tool" "Install it" "current-shell-only-tool --help"; printf "%s\n" "${JSON_CHECKS[0]}"' _ "$sourceable_doctor")

    if [[ "$output" == *'"id":"deep.test.current_shell_only_tool"'* ]]         && [[ "$output" == *'"status":"warn"'* ]]         && [[ "$output" == *'"details":"not installed"'* ]]; then
        harness_pass "doctor deep optional probe ignores current-shell-only PATH entries"
    else
        harness_fail "doctor deep optional probe ignores current-shell-only PATH entries" "$output"
    fi

    cleanup_mock_env
}

test_doctor_agent_checks_use_target_context_under_root_home() {
    setup_installed_layout_env
    bind_installed_state_to_current_user

    mkdir -p \
        "$TEST_INSTALLED_ACFS/zsh" \
        "$TEST_TARGET_HOME/.claude" \
        "$TEST_TARGET_HOME/.oh-my-zsh/custom/themes/powerlevel10k" \
        "$TEST_TARGET_HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions" \
        "$TEST_TARGET_HOME/.oh-my-zsh/custom/plugins/zsh-syntax-highlighting"
    cat > "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" <<'EOF'
alias cc='claude'
alias cod='codex'
agy() { command agy "$@"; }
gmi() { gemini "$@"; }
EOF

    cat > "$TEST_TARGET_HOME/.claude/settings.json" <<'JSON'
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "dcg test \"$CLAUDE_TOOL_INPUT\""
          }
        ]
      }
    ]
  }
}
JSON

    write_fake_command "$TEST_TARGET_HOME/.local/bin/dcg" "dcg 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/rch" "rch 1.2.3"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json)

    if printf '%s\n' "$output" | jq -e --arg native_path "$TEST_TARGET_HOME/.local/bin/claude" '
        ([.checks[] | select(.id == "shell.ohmyzsh") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "shell.p10k") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "shell.plugins.zsh_autosuggestions") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "shell.plugins.zsh_syntax_highlighting") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "agent.alias.cc") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "agent.alias.cod") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "agent.antigravity") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "agent.alias.agy") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "agent.alias.gmi") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "agent.path.claude") | .details] | first) == ("native (" + $native_path + ")") and
        ([.checks[] | select(.id == "stack.dcg") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "stack.rch") | .status] | first) == "pass"
    ' >/dev/null 2>&1; then
        harness_pass "doctor agent checks use installed target context under root home"
    else
        harness_fail "doctor agent checks use installed target context under root home" "$output"
    fi

    cleanup_mock_env
}

test_doctor_deep_agent_auth_uses_target_context_under_root_home() {
    setup_installed_layout_env
    bind_installed_state_to_current_user

    mkdir -p "$TEST_TARGET_HOME/.claude" "$TEST_TARGET_HOME/.codex" "$TEST_TARGET_HOME/.gemini/antigravity-cli" "$TEST_TARGET_HOME/.gemini"

    cat > "$TEST_TARGET_HOME/.claude/.credentials.json" <<'JSON'
{
  "claudeAiOauth": {
    "accessToken": "claude-token"
  }
}
JSON

    cat > "$TEST_TARGET_HOME/.codex/auth.json" <<'JSON'
{
  "tokens": {
    "access_token": "codex-token"
  }
}
JSON

    cat > "$TEST_TARGET_HOME/.gemini/.env" <<'EOF'
GEMINI_API_KEY=gemini-token
EOF

    printf '%s\n' 'antigravity-token' > "$TEST_TARGET_HOME/.gemini/antigravity-cli/antigravity-oauth-token"

    write_fake_command "$TEST_TARGET_HOME/.local/bin/claude" "claude 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/codex" "codex 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/agy" "agy 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/gemini" "gemini 1.2.3"

    cat > "$TEST_FAKE_BIN/curl" <<'EOF'
#!/usr/bin/env bash
printf '200'
EOF
    chmod +x "$TEST_FAKE_BIN/curl"

    cat > "$TEST_FAKE_BIN/gh" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/gh"

    cat > "$TEST_FAKE_BIN/wrangler" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/wrangler"

    cat > "$TEST_FAKE_BIN/vercel" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/vercel"

    cat > "$TEST_FAKE_BIN/supabase" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/supabase"

    cat > "$TEST_FAKE_BIN/vault" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/vault"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --deep --json || true)

    if printf '%s\n' "$output" | jq -e '
        .deep_mode == true and
        ([.checks[] | select(.id == "deep.agent.claude_auth") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "deep.agent.codex_auth") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "deep.agent.antigravity_auth") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "deep.agent.gemini_auth") | .status] | first) == "pass"
    ' >/dev/null 2>&1; then
        harness_pass "doctor deep agent auth uses installed target context under root home"
    else
        harness_fail "doctor deep agent auth uses installed target context under root home" "$output"
    fi

    cleanup_mock_env
}

test_doctor_deep_gemini_auth_finds_target_google_cloud_sdk_bin_under_root_home() {
    setup_installed_layout_env
    bind_installed_state_to_current_user

    mkdir -p "$TEST_TARGET_HOME/.gemini" "$TEST_TARGET_HOME/google-cloud-sdk/bin"
    cat > "$TEST_TARGET_HOME/.gemini/.env" <<'EOF'
GOOGLE_GENAI_USE_VERTEXAI=true
GOOGLE_CLOUD_PROJECT=test-project
GOOGLE_CLOUD_LOCATION=us-central1
EOF

    write_fake_command "$TEST_TARGET_HOME/.local/bin/gemini" "gemini 1.2.3"
    cat > "$TEST_TARGET_HOME/google-cloud-sdk/bin/gcloud" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "auth" && "${2:-}" == "application-default" && "${3:-}" == "print-access-token" ]]; then
    printf '%s\n' 'ya29.test-token'
    exit 0
fi
exit 1
EOF
    chmod +x "$TEST_TARGET_HOME/google-cloud-sdk/bin/gcloud"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --deep --json || true)

    if printf '%s\n' "$output" | jq -e '
        ([.checks[] | select(.id == "deep.agent.gemini_auth") | .status] | first) == "pass"
    ' >/dev/null 2>&1; then
        harness_pass "doctor deep gemini auth finds target google-cloud-sdk bin under root home"
    else
        harness_fail "doctor deep gemini auth finds target google-cloud-sdk bin under root home" "$output"
    fi

    cleanup_mock_env
}

test_doctor_agent_checks_prefer_persisted_bin_dir_over_poisoned_env_bin_dir() {
    setup_installed_layout_env

    local custom_bin="$TEST_HOME/custom-bin"
    local stale_state_file="$TEST_HOME/stale-doctor-state.json"
    local stale_home="$TEST_HOME/users/previous"
    mkdir -p "$custom_bin" "$stale_home"
    mkdir -p "$TEST_INSTALLED_ACFS/zsh"
    mkdir -p "$TEST_TARGET_HOME/.claude"
    mkdir -p "$TEST_TARGET_HOME/.oh-my-zsh/custom/themes/powerlevel10k"
    mkdir -p "$TEST_TARGET_HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions"
    mkdir -p "$TEST_TARGET_HOME/.oh-my-zsh/custom/plugins/zsh-syntax-highlighting"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$custom_bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF
    cat > "$stale_state_file" <<EOF
{
  "mode": "safe",
  "target_user": "$(id -un)",
  "target_home": "$stale_home",
  "bin_dir": "$TEST_FAKE_BIN",
  "started_at": "2026-03-01T00:00:00Z",
  "last_updated": "2026-03-02T00:00:00Z"
}
EOF
    bind_installed_state_to_current_user
    cat > "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" <<'EOF'
alias cc='claude'
alias cod='codex'
agy() { command agy "$@"; }
gmi() { gemini "$@"; }
EOF
    cat > "$TEST_TARGET_HOME/.claude/settings.json" <<'JSON'
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "dcg test \"$CLAUDE_TOOL_INPUT\""
          }
        ]
      }
    ]
  }
}
JSON

    rm -f "$TEST_TARGET_HOME/.local/bin/claude"
    write_fake_command "$custom_bin/claude" "claude 1.2.3"
    write_fake_command "$custom_bin/dcg" "dcg 1.2.3"
    write_fake_command "$custom_bin/rch" "rch 1.2.3"
    write_fake_command "$TEST_FAKE_BIN/claude" "claude stale"
    write_fake_command "$TEST_FAKE_BIN/dcg" "dcg stale"
    write_fake_command "$TEST_FAKE_BIN/rch" "rch stale"

    local output="" foreign_output="" foreign_rc=0
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" ACFS_STATE_FILE="" ACFS_BIN_DIR="$TEST_FAKE_BIN" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json)
    # An explicit checkpoint for another home fails closed before any check runs
    # (923ee2e3; until then the module-selection check reported it).
    foreign_output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" ACFS_STATE_FILE="$stale_state_file" ACFS_BIN_DIR="$TEST_FAKE_BIN" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json 2>&1) || foreign_rc=$?

    if printf '%s\n' "$output" | jq -e --arg custom_path "$custom_bin/claude" --arg stale_path "$TEST_FAKE_BIN/claude" '
        ([.checks[] | select(.id == "agent.path.claude") | .details] | first) == $custom_path and
        ([.checks[] | select(.id == "agent.path.claude") | .details] | first) != $stale_path and
        ([.checks[] | select(.id == "stack.dcg") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "stack.rch") | .status] | first) == "pass"
    ' >/dev/null 2>&1 && [[ "$foreign_rc" -ne 0 ]] \
        && [[ "$foreign_output" == "acfs: cannot use custom runtime checkpoint $stale_state_file: custom runtime target home does not match the account" ]]; then
        harness_pass "doctor agent checks prefer persisted bin_dir over poisoned env bin_dir"
    else
        harness_fail "doctor agent checks prefer persisted bin_dir over poisoned env bin_dir" "output=$output foreign_rc=$foreign_rc foreign=$foreign_output"
    fi

    cleanup_mock_env
}


test_doctor_agent_checks_ignore_other_user_home_bin_dir_from_state() {
    setup_cross_home_bin_dir_env

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$STALE_HOME/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF
    bind_installed_state_to_current_user
    write_fake_command "$STALE_HOME/.local/bin/claude" "claude stale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --json)

    if printf '%s\n' "$output" | jq -e --arg target_path "$TEST_TARGET_HOME/.local/bin/claude" --arg stale_path "$STALE_HOME/.local/bin/claude" '
        (([.checks[] | select(.id == "agent.path.claude") | .details] | first) | contains($target_path)) and
        ((([.checks[] | select(.id == "agent.path.claude") | .details] | first) | contains($stale_path)) | not)
    ' >/dev/null 2>&1; then
        harness_pass "doctor agent checks ignore other-user home bin_dir from state"
    else
        harness_fail "doctor agent checks ignore other-user home bin_dir from state" "$output"
    fi

    cleanup_mock_env
}
test_doctor_deep_optional_probes_use_target_home_under_root_home() {
    setup_installed_layout_env
    bind_installed_state_to_current_user

    cat > "$TEST_TARGET_HOME/.local/bin/asb" <<EOF
#!/usr/bin/env bash
if [[ "\${HOME:-}" != "$TEST_TARGET_HOME" ]]; then
    exit 1
fi
echo "asb ok"
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/asb"

    cat > "$TEST_TARGET_HOME/.local/bin/tailscale" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "status" && "${2:-}" == "--json" ]]; then
    printf '%s\n' '{"BackendState":"Running"}'
    exit 0
fi
exit 1
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/tailscale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_HOME="$TEST_TARGET_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         bash "$TEST_INSTALLED_ACFS/bin/acfs" doctor --deep --json || true)

    if printf '%s\n' "$output" | jq -e '
        .deep_mode == true and
        ([.checks[] | select(.id == "deep.stack.asb") | .status] | first) == "pass" and
        ([.checks[] | select(.id == "network.tailscale") | .status] | first) == "pass"
    ' >/dev/null 2>&1; then
        harness_pass "doctor deep optional probes use installed target HOME under root home"
    else
        harness_fail "doctor deep optional probes use installed target HOME under root home" "$output"
    fi

    cleanup_mock_env
}

test_info_zero_lessons_hides_onboard_prompt_and_explains_state() {
    setup_mock_env

    local empty_lessons_dir
    empty_lessons_dir="$(mktemp -d)"
    local progress_file="$empty_lessons_dir/progress.json"

    local terminal_output
    terminal_output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" ACFS_LESSONS_DIR="$empty_lessons_dir" ACFS_PROGRESS_FILE="$progress_file" \
        bash "$REPO_ROOT/scripts/lib/info.sh")

    local html_output
    html_output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" ACFS_LESSONS_DIR="$empty_lessons_dir" ACFS_PROGRESS_FILE="$progress_file" \
        bash "$REPO_ROOT/scripts/lib/info.sh" --html)

    if [[ "$terminal_output" == *"No lessons available"* ]] \
        && [[ "$terminal_output" != *"Run 'onboard' to continue learning"* ]] \
        && [[ "$html_output" == *"No lessons available."* ]] \
        && [[ "$html_output" != *'<div class="progress-fill">0/0</div>'* ]]; then
        harness_pass "info handles zero lessons without misleading onboarding prompts"
    else
        harness_fail "info handles zero lessons without misleading onboarding prompts" "terminal=$terminal_output html=$html_output"
    fi

    cleanup_mock_env
}

test_info_reads_skipped_tools_without_jq() {
    setup_system_state_only_env

    local output
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        TEST_INFO_SCRIPT="$REPO_ROOT/scripts/lib/info.sh" \
        bash -lc '
            command() {
                if [[ "$1" == "-v" && "$2" == "jq" ]]; then
                    return 1
                fi
                builtin command "$@"
            }
            source "$TEST_INFO_SCRIPT"
            info_get_skipped_tools
        ')

    if [[ "$output" == "ntm, bv" ]]; then
        harness_pass "info reads skipped tools without jq from system state"
    else
        harness_fail "info reads skipped tools without jq from system state" "$output"
    fi

    cleanup_mock_env
}

test_onboard_cli_aliases_work_in_zero_lessons_mode() {
    setup_mock_env
    jq '.mode = "vibe"' "$TEST_ACFS/state.json" > "$TEST_ACFS/state.json.tmp" && mv "$TEST_ACFS/state.json.tmp" "$TEST_ACFS/state.json"

    local empty_lessons_dir
    empty_lessons_dir="$(mktemp -d)"
    local progress_file="$empty_lessons_dir/progress.json"

    local help_output=""
    local help_exit=0
    help_output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" ACFS_LESSONS_DIR="$empty_lessons_dir" ACFS_PROGRESS_FILE="$progress_file" \
        bash "$ONBOARD_SH" help 2>&1) || help_exit=$?

    local list_output=""
    local list_exit=0
    list_output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" ACFS_LESSONS_DIR="$empty_lessons_dir" ACFS_PROGRESS_FILE="$progress_file" \
        bash "$ONBOARD_SH" list 2>&1) || list_exit=$?

    local version_output=""
    local version_exit=0
    version_output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" ACFS_LESSONS_DIR="$empty_lessons_dir" ACFS_PROGRESS_FILE="$progress_file" \
        bash "$ONBOARD_SH" version 2>&1) || version_exit=$?

    if [[ "$help_exit" -eq 0 ]] \
        && [[ "$help_output" == *"ACFS Onboarding Tutorial"* ]] \
        && [[ "$list_exit" -eq 0 ]] \
        && [[ "$list_output" == *"No lessons available"* ]] \
        && [[ "$version_exit" -eq 0 ]] \
        && [[ "$version_output" == onboard\ v* ]]; then
        harness_pass "onboard noun-style aliases work in zero-lessons mode"
    else
        harness_fail "onboard noun-style aliases work in zero-lessons mode" "help_exit=$help_exit list_exit=$list_exit version_exit=$version_exit"
    fi

    cleanup_mock_env
}

test_onboard_repairs_malformed_progress_before_showing_lesson() {
    setup_mock_env
    jq '.mode = "vibe"' "$TEST_ACFS/state.json" > "$TEST_ACFS/state.json.tmp" && mv "$TEST_ACFS/state.json.tmp" "$TEST_ACFS/state.json"

    local progress_file="$TEST_HOME/bad-progress.json"
    printf '{not valid json\n' > "$progress_file"

    local output=""
    local exit_code=0
    output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" ACFS_LESSONS_DIR="$REPO_ROOT/acfs/onboard/lessons" ACFS_PROGRESS_FILE="$progress_file" \
        bash "$ONBOARD_SH" 0 2>&1) || exit_code=$?

    if [[ "$exit_code" -eq 0 ]] && [[ "$output" == *"Welcome to ACFS"* ]]; then
        harness_pass "onboard repairs malformed progress before lesson launch"
    else
        harness_fail "onboard repairs malformed progress before lesson launch" "exit=$exit_code output=$output"
    fi

    cleanup_mock_env
}

test_onboard_accepts_sparse_lesson_numbers() {
    setup_mock_env
    jq '.mode = "vibe"' "$TEST_ACFS/state.json" > "$TEST_ACFS/state.json.tmp" && mv "$TEST_ACFS/state.json.tmp" "$TEST_ACFS/state.json"

    local progress_file="$TEST_HOME/progress.json"

    local output=""
    local exit_code=0
    output=$(HOME="$TEST_HOME" ACFS_HOME="$TEST_ACFS" ACFS_LESSONS_DIR="$REPO_ROOT/acfs/onboard/lessons" ACFS_PROGRESS_FILE="$progress_file" \
        bash "$ONBOARD_SH" 33 2>&1) || exit_code=$?

    if [[ "$exit_code" -eq 0 ]] && [[ "$output" == *"Lesson 33: Hybrid Search with FSFS"* ]]; then
        harness_pass "onboard accepts sparse lesson numbers"
    else
        harness_fail "onboard accepts sparse lesson numbers" "exit=$exit_code output=$output"
    fi

    cleanup_mock_env
}

test_onboard_uses_installed_layout_under_root_home() {
    setup_installed_layout_env

    mkdir -p "$TEST_INSTALLED_ACFS/onboard"
    cp "$ONBOARD_SH" "$TEST_INSTALLED_ACFS/onboard/onboard.sh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/onboard/onboard.sh" status 2>&1)

    if [[ -f "$TEST_INSTALLED_ACFS/onboard_progress.json" ]] \
        && [[ ! -e "$TEST_ROOT_HOME/.acfs/onboard_progress.json" ]] \
        && [[ "$output" != *"No lessons available"* ]] \
        && [[ "$output" != *"$TEST_ROOT_HOME/.acfs/onboard/lessons"* ]]; then
        harness_pass "onboard uses installed layout under root home"
    else
        harness_fail "onboard uses installed layout under root home" "$output"
    fi

    cleanup_mock_env
}

test_onboard_cheatsheet_uses_installed_layout_under_root_home() {
    setup_installed_layout_env

    mkdir -p "$TEST_INSTALLED_ACFS/onboard" "$TEST_INSTALLED_ACFS/zsh" "$TEST_INSTALLED_ACFS/scripts/lib"
    cp "$ONBOARD_SH" "$TEST_INSTALLED_ACFS/onboard/onboard.sh"
    cp "$CHEATSHEET_SH" "$TEST_INSTALLED_ACFS/scripts/lib/cheatsheet.sh"

    cat > "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" <<'EOF'
if command -v claude >/dev/null 2>&1; then
  alias cc='claude'
fi
alias cod='codex'
EOF

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash "$TEST_INSTALLED_ACFS/onboard/onboard.sh" cheatsheet --json)

    if printf '%s\n' "$output" | jq -e --arg zshrc "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" '
        .source == $zshrc and ([.entries[].name] | index("cc")) != null and ([.entries[].name] | index("cod")) != null
    ' >/dev/null 2>&1; then
        harness_pass "onboard cheatsheet uses installed layout under root home"
    else
        harness_fail "onboard cheatsheet uses installed layout under root home" "$output"
    fi

    cleanup_mock_env
}

test_onboard_auth_checks_use_installed_target_home_under_root_home() {
    setup_installed_layout_env

    mkdir -p "$TEST_TARGET_HOME/.claude"
    cat > "$TEST_TARGET_HOME/.claude/.credentials.json" <<'JSON'
{
  "claudeAiOauth": {
    "accessToken": "claude-token"
  }
}
JSON
    write_fake_command "$TEST_TARGET_HOME/.local/bin/claude" "claude 1.2.3"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" PATH="$TEST_TARGET_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -lc 'source "'"$ONBOARD_SH"'" help >/dev/null; check_auth_status claude && status=0 || status=$?; printf "%s\n" "$status"')

    if [[ "$output" == "0" ]]; then
        harness_pass "onboard auth checks use installed target home under root home"
    else
        harness_fail "onboard auth checks use installed target home under root home" "$output"
    fi

    cleanup_mock_env
}

test_onboard_auth_checks_find_target_binaries_outside_current_path() {
    setup_installed_layout_env

    mkdir -p "$TEST_TARGET_HOME/.codex" "$TEST_TARGET_HOME/.gemini/antigravity-cli" \
        "$TEST_TARGET_HOME/.config/gh" "$TEST_TARGET_HOME/.config/vercel" "$TEST_TARGET_HOME/.supabase"

    cat > "$TEST_TARGET_HOME/.codex/auth.json" <<'JSON'
{
  "tokens": {
    "access_token": "codex-token"
  }
}
JSON

    printf '%s\n' 'antigravity-token' > "$TEST_TARGET_HOME/.gemini/antigravity-cli/antigravity-oauth-token"

    cat > "$TEST_TARGET_HOME/.config/gh/hosts.yml" <<'EOF2'
github.com:
    oauth_token: gho_testtoken
    user: octocat
EOF2

    cat > "$TEST_TARGET_HOME/.config/vercel/auth.json" <<'JSON'
{
  "token": "vercel-token"
}
JSON

    printf 'supabase-token\n' > "$TEST_TARGET_HOME/.supabase/access-token"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/codex" "codex 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/agy" "agy 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/gh" "gh 2.60.0"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/vercel" "tester@example.com"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/wrangler" "tester@example.com"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/supabase" "supabase 2.99.0"
    cat > "$TEST_TARGET_HOME/.local/bin/tailscale" <<'EOF2'
#!/usr/bin/env bash
if [[ "${1:-}" == "status" && "${2:-}" == "--json" ]]; then
    printf '%s\n' '{"BackendState":"Running"}'
    exit 0
fi
exit 1
EOF2
    chmod +x "$TEST_TARGET_HOME/.local/bin/tailscale"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash -lc 'source "'"$ONBOARD_SH"'" help >/dev/null; for svc in codex antigravity github vercel supabase cloudflare tailscale; do check_auth_status "$svc" && rc=0 || rc=$?; printf "%s\n" "$svc=$rc"; done')

    if [[ "$output" == *$'codex=0\n'* ]] \
        && [[ "$output" == *$'antigravity=0\n'* ]] \
        && [[ "$output" == *$'github=0\n'* ]] \
        && [[ "$output" == *$'vercel=0\n'* ]] \
        && [[ "$output" == *$'supabase=0\n'* ]] \
        && [[ "$output" == *$'cloudflare=0\n'* ]] \
        && [[ "$output" == *$'tailscale=0'* ]]; then
        harness_pass "onboard auth checks find target binaries outside current PATH"
    else
        harness_fail "onboard auth checks find target binaries outside current PATH" "$output"
    fi

    cleanup_mock_env
}

test_onboard_auth_checks_reject_placeholder_credentials() {
    setup_installed_layout_env

    mkdir -p "$TEST_TARGET_HOME/.claude" "$TEST_TARGET_HOME/.codex" "$TEST_TARGET_HOME/.gemini/antigravity-cli" \
        "$TEST_TARGET_HOME/.config/vercel" "$TEST_TARGET_HOME/.supabase"

    cat > "$TEST_TARGET_HOME/.claude/.credentials.json" <<'JSON'
{
  "claudeAiOauth": {
    "accessToken": "your-token-here"
  }
}
JSON

    cat > "$TEST_TARGET_HOME/.codex/auth.json" <<'JSON'
{
  "tokens": {
    "access_token": "your_token_here"
  },
  "OPENAI_API_KEY": "your_openai_api_key"
}
JSON

    printf '%s\n' 'your-token-here' > "$TEST_TARGET_HOME/.gemini/antigravity-cli/antigravity-oauth-token"

    cat > "$TEST_TARGET_HOME/.config/vercel/auth.json" <<'JSON'
{
  "user": {
    "email": "tester@example.com"
  },
  "token": "your_vercel_token"
}
JSON

    printf '%s\n' 'your_supabase_access_token' > "$TEST_TARGET_HOME/.supabase/access-token"

    write_fake_command "$TEST_TARGET_HOME/.local/bin/claude" "claude 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/codex" "codex 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/agy" "agy 1.2.3"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/vercel" "not logged in"
    write_fake_command "$TEST_TARGET_HOME/.local/bin/supabase" "supabase 2.99.0"

    local output=""
    output=$(env -u CODEX_HOME -u ANTIGRAVITY_HOME -u ANTHROPIC_API_KEY -u OPENAI_API_KEY \
        -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" bash -lc 'source "'"$ONBOARD_SH"'" help >/dev/null; for svc in claude codex antigravity vercel supabase; do check_auth_status "$svc" && rc=0 || rc=$?; printf "%s\n" "$svc=$rc"; done')

    if [[ "$output" == *$'claude=1\n'* ]] \
        && [[ "$output" == *$'codex=1\n'* ]] \
        && [[ "$output" == *$'antigravity=1\n'* ]] \
        && [[ "$output" == *$'vercel=1\n'* ]] \
        && [[ "$output" == *"supabase=1"* ]]; then
        harness_pass "onboard auth checks reject placeholder credentials"
    else
        harness_fail "onboard auth checks reject placeholder credentials" "$output"
    fi

    cleanup_mock_env
}

test_onboard_auth_checks_reject_unresolved_shell_config_credentials() {
    setup_installed_layout_env

    local shell_config="$TEST_TARGET_HOME/.zshrc.local"
    cat > "$shell_config" <<'EOF'
export VERCEL_TOKEN="${VERCEL_TOKEN:-fallback-token}"
EOF

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" TEST_SHELL_CONFIG="$shell_config" \
        bash -lc 'source "'"$ONBOARD_SH"'" help >/dev/null; if get_configured_secret VERCEL_TOKEN "$TEST_SHELL_CONFIG" >/dev/null; then printf "accepted\n"; else printf "rejected\n"; fi')

    if [[ "$output" == "rejected" ]]; then
        harness_pass "onboard auth checks reject unresolved shell config credentials"
    else
        harness_fail "onboard auth checks reject unresolved shell config credentials" "$output"
    fi

    cleanup_mock_env
}

test_onboard_auth_checks_ignore_poisoned_current_path_and_env_bin_dir() {
    setup_installed_layout_env

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$TEST_TARGET_HOME/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF

    cat > "$TEST_FAKE_BIN/gh" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "auth" && "${2:-}" == "status" ]]; then
    exit 0
fi
exit 1
EOF
    chmod +x "$TEST_FAKE_BIN/gh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" ACFS_BIN_DIR="$TEST_FAKE_BIN" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -lc 'source "'"$ONBOARD_SH"'" help >/dev/null; check_auth_status github && status=0 || status=$?; printf "%s\n" "$status"')

    if [[ "$output" != "0" ]]; then
        harness_pass "onboard auth checks ignore poisoned current PATH and env bin_dir"
    else
        harness_fail "onboard auth checks ignore poisoned current PATH and env bin_dir" "$output"
    fi

    cleanup_mock_env
}


test_onboard_auth_checks_ignore_other_user_home_bin_dir_from_state() {
    setup_cross_home_bin_dir_env

    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$TEST_TARGET_HOME",
  "bin_dir": "$STALE_HOME/.local/bin",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF
    cat > "$STALE_HOME/.local/bin/gh" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "auth" && "${2:-}" == "status" ]]; then
    exit 0
fi
exit 1
EOF
    chmod +x "$STALE_HOME/.local/bin/gh"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -lc 'source "'"$ONBOARD_SH"'" help >/dev/null; check_auth_status github && status=0 || status=$?; printf "%s\n" "$status"')

    if [[ "$output" != "0" ]]; then
        harness_pass "onboard auth checks ignore other-user home bin_dir from state"
    else
        harness_fail "onboard auth checks ignore other-user home bin_dir from state" "$output"
    fi

    cleanup_mock_env
}

test_onboard_auth_checks_use_explicit_target_user_when_no_authoritative_runtime_home_exists() {
    setup_cross_home_bin_dir_env

    cat > "$TEST_TARGET_HOME/.local/bin/gh" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "auth" && "${2:-}" == "status" ]]; then
    exit 0
fi
exit 1
EOF
    chmod +x "$TEST_TARGET_HOME/.local/bin/gh"

    local missing_system_state="$TEST_HOME/missing-system-state.json"
    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_USER="tester" TARGET_HOME="" ACFS_SYSTEM_STATE_FILE="$missing_system_state" \
        TEST_TARGET_HOME="$TEST_TARGET_HOME" TEST_ONBOARD_SCRIPT="$ONBOARD_SH" PATH="/usr/bin:/bin" \
        bash -lc '
            source "$TEST_ONBOARD_SCRIPT" help >/dev/null
            onboard_lookup_passwd_home() {
                if [[ "${1:-}" == "tester" ]]; then
                    printf "%s\n" "$TEST_TARGET_HOME"
                    return 0
                fi
                return 1
            }
            check_auth_status github && status=0 || status=$?
            printf "%s\n" "$status"
        ')

    if [[ "$output" == "0" ]]; then
        harness_pass "onboard auth checks use explicit target_user when no authoritative runtime home exists"
    else
        harness_fail "onboard auth checks use explicit target_user when no authoritative runtime home exists" "$output"
    fi

    cleanup_mock_env
}

test_onboard_auth_checks_do_not_fall_back_to_current_home_when_explicit_target_user_is_unresolved() {
    setup_installed_layout_env

    mkdir -p "$TEST_ROOT_HOME/.local/bin"
    cat > "$TEST_ROOT_HOME/.local/bin/gh" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "auth" && "${2:-}" == "status" ]]; then
    exit 0
fi
exit 1
EOF
    chmod +x "$TEST_ROOT_HOME/.local/bin/gh"

    local missing_system_state="$TEST_HOME/missing-system-state.json"
    local output=""
    output=$(HOME="$TEST_ROOT_HOME" TARGET_USER="missinguser" TARGET_HOME=""         ACFS_SYSTEM_STATE_FILE="$missing_system_state" PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         bash -lc 'source "'"$ONBOARD_SH"'" help >/dev/null; check_auth_status github && status=0 || status=$?; printf "%s\n" "$status"')

    if [[ "$output" == "4" ]]; then
        harness_pass "onboard auth checks do not fall back to current home when explicit target_user is unresolved"
    else
        harness_fail "onboard auth checks do not fall back to current home when explicit target_user is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_onboard_antigravity_auth_respects_antigravity_home_override() {
    setup_installed_layout_env

    local antigravity_home="$TEST_TARGET_HOME/custom-antigravity-home"
    mkdir -p "$antigravity_home"
    printf '%s\n' 'antigravity-token' > "$antigravity_home/antigravity-oauth-token"

    write_fake_command "$TEST_TARGET_HOME/.local/bin/agy" "agy 1.2.3"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" ANTIGRAVITY_HOME="$antigravity_home" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -lc 'source "'"$ONBOARD_SH"'" help >/dev/null; check_auth_status antigravity && status=0 || status=$?; printf "%s\n" "$status"')

    if [[ "$output" == "0" ]]; then
        harness_pass "onboard antigravity auth respects ANTIGRAVITY_HOME override"
    else
        harness_fail "onboard antigravity auth respects ANTIGRAVITY_HOME override" "$output"
    fi

    cleanup_mock_env
}

test_onboard_antigravity_auth_rejects_legacy_gemini_credentials_without_agy() {
    setup_installed_layout_env

    mkdir -p "$TEST_TARGET_HOME/.gemini"
    cat > "$TEST_TARGET_HOME/.gemini/google_accounts.json" <<'JSON'
{
  "active": "tester@example.com"
}
JSON

    write_fake_command "$TEST_TARGET_HOME/.local/bin/gemini" "gemini 1.2.3"

    # The shared fixture installs agy. Legacy Gemini credentials must not
    # sign it in (1 = installed, not authenticated); once agy is gone the
    # check must report it missing (2) rather than fall back to Gemini.
    local output=""
    local status_cmd='source "'"$ONBOARD_SH"'" help >/dev/null; check_auth_status antigravity && status=0 || status=$?; printf "%s\n" "$status"'
    output=$(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -lc "$status_cmd")
    rm -f "$TEST_TARGET_HOME/.local/bin/agy"
    output+=" $(HOME="$TEST_ROOT_HOME" ACFS_HOME="$TEST_INSTALLED_ACFS" PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -lc "$status_cmd")"

    if [[ "$output" == "1 2" ]]; then
        harness_pass "onboard antigravity auth rejects legacy Gemini credentials without agy"
    else
        harness_fail "onboard antigravity auth rejects legacy Gemini credentials without agy" "$output"
    fi

    cleanup_mock_env
}

test_onboard_copy_install_uses_system_state_under_root_home() {
    setup_mock_env

    local root_home="$TEST_HOME/root-home"
    local target_home="$TEST_HOME/users/tester"
    local installed_acfs="$target_home/.acfs"
    local system_state="$TEST_HOME/system-state/state.json"

    mkdir -p "$root_home/.local/bin" "$installed_acfs/onboard/lessons" "$installed_acfs/scripts/lib" "$(dirname "$system_state")"
    cp "$ONBOARD_SH" "$root_home/.local/bin/onboard"
    chmod +x "$root_home/.local/bin/onboard"
    cp "$CHEATSHEET_SH" "$installed_acfs/scripts/lib/cheatsheet.sh"

    cat > "$installed_acfs/onboard/lessons/01_intro.md" <<'EOF2'
# Intro

hello
EOF2

    cat > "$system_state" <<EOF2
{
  "target_user": "tester",
  "target_home": "$target_home"
}
EOF2

    local output=""
    output=$(HOME="$root_home" ACFS_SYSTEM_STATE_FILE="$system_state" PATH="$root_home/.local/bin:/usr/bin:/bin" onboard status 2>&1)

    if [[ -f "$installed_acfs/onboard_progress.json" ]] \
        && [[ ! -e "$root_home/.acfs/onboard_progress.json" ]] \
        && [[ "$output" != *"No lessons available"* ]]; then
        harness_pass "copied onboard binary uses system state under root home"
    else
        harness_fail "copied onboard binary uses system state under root home" "$output"
    fi

    cleanup_mock_env
}

test_onboard_copy_install_uses_target_home_only_system_state_under_root_home() {
    setup_system_state_target_home_only_env

    mkdir -p "$TEST_ROOT_HOME/.local/bin" "$TEST_INSTALLED_ACFS/scripts/lib" "$TEST_INSTALLED_ACFS/zsh"
    cp "$ONBOARD_SH" "$TEST_ROOT_HOME/.local/bin/onboard"
    chmod +x "$TEST_ROOT_HOME/.local/bin/onboard"
    cp "$CHEATSHEET_SH" "$TEST_INSTALLED_ACFS/scripts/lib/cheatsheet.sh"

    cat > "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" <<'EOF'
alias cod='codex'
EOF
    write_fake_command "$TEST_TARGET_HOME/.local/bin/codex" "codex 1.2.3"

    local status_output=""
    status_output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_ROOT_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" \
        onboard status 2>&1)

    local cheatsheet_output=""
    cheatsheet_output=$(HOME="$TEST_ROOT_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_ROOT_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" \
        onboard cheatsheet --json 2>&1)

    if [[ -f "$TEST_INSTALLED_ACFS/onboard_progress.json" ]] \
        && [[ ! -e "$TEST_ROOT_HOME/.acfs/onboard_progress.json" ]] \
        && [[ "$status_output" != *"No lessons available"* ]] \
        && printf '%s\n' "$cheatsheet_output" | jq -e --arg zshrc "$TEST_INSTALLED_ACFS/zsh/acfs.zshrc" \
            '.source == $zshrc and ([.entries[].name] | index("cod")) != null' >/dev/null 2>&1; then
        harness_pass "copied onboard uses target_home-only system state under root home"
    else
        harness_fail "copied onboard uses target_home-only system state under root home" "status=$status_output cheatsheet=$cheatsheet_output"
    fi

    cleanup_mock_env
}

test_onboard_repo_local_prefers_system_state_target_user_over_stale_installed_state() {
    setup_system_state_target_home_env
    poison_installed_target_user

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z",
  "current_phase": { "id": "bootstrap" },
  "current_step": "Installing tools"
}
EOF

    local output=""
    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        TEST_TARGET_HOME="$TEST_TARGET_HOME" TEST_ONBOARD_SCRIPT="$ONBOARD_SH" PATH="/usr/bin:/bin" \
        bash -lc '
            source "$TEST_ONBOARD_SCRIPT"
            onboard_lookup_passwd_home() {
                if [[ "${1:-}" == "tester" ]]; then
                    printf "%s\n" "$TEST_TARGET_HOME"
                    return 0
                fi
                return 1
            }
            _ONBOARD_ACFS_HOME="$(onboard_resolve_acfs_home 2>/dev/null || true)"
            onboard_resolve_runtime_home >/dev/null 2>&1 || true
            printf "acfs=%s\nhome=%s\n" "${_ONBOARD_ACFS_HOME:-}" "${_ONBOARD_RUNTIME_HOME:-}"
        ' \
        2>/dev/null)

    if [[ "$output" == *"acfs=$TEST_INSTALLED_ACFS"* ]] \
        && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]; then
        harness_pass "onboard repo-local prefers system-state target_user over stale installed state"
    else
        harness_fail "onboard repo-local prefers system-state target_user over stale installed state" "$output"
    fi

    cleanup_mock_env
}

test_onboard_repo_local_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home() {
    setup_system_state_target_home_env

    local stale_home="$TEST_HOME/stale-home"
    local missing_system_state="$TEST_HOME/missing-system-state.json"
    local output=""

    mkdir -p "$stale_home"
    cat > "$TEST_INSTALLED_ACFS/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$stale_home",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
EOF

    output=$(HOME="$TEST_ROOT_HOME"         ACFS_HOME="$TEST_INSTALLED_ACFS"         ACFS_SYSTEM_STATE_FILE="$missing_system_state"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_ONBOARD_SCRIPT="$ONBOARD_SH"         bash -lc 'source "$TEST_ONBOARD_SCRIPT"; printf "acfs=%s\nhome=%s\n" "${_ONBOARD_ACFS_HOME:-}" "${_ONBOARD_RUNTIME_HOME:-}"'         2>/dev/null)

    if [[ "$output" == *"acfs=$TEST_INSTALLED_ACFS"* ]]         && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]; then
        harness_pass "onboard repo-local prefers live home-adjacent acfs path over stale state target_home"
    else
        harness_fail "onboard repo-local prefers live home-adjacent acfs path over stale state target_home" "$output"
    fi

    cleanup_mock_env
}

test_onboard_repo_local_ignores_stale_explicit_runtime_hints_when_system_state_points_to_live_install() {
    setup_system_state_target_home_env

    local stale_home="$TEST_HOME/stale-home"
    local output=""

    mkdir -p "$stale_home/.acfs/onboard/lessons"
    cat > "$stale_home/.acfs/state.json" <<EOF
{
  "mode": "safe",
  "target_user": "tester",
  "target_home": "$stale_home",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
EOF
    printf '# Poison Lesson\n' > "$stale_home/.acfs/onboard/lessons/01_poison.md"

    output=$(HOME="$TEST_ROOT_HOME" \
        ACFS_HOME="$stale_home/.acfs" \
        TARGET_HOME="$stale_home" \
        ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_FAKE_BIN:/usr/bin:/bin" \
        bash -lc 'source "'"$ONBOARD_SH"'"; printf "acfs=%s\\nhome=%s\\n" "${_ONBOARD_ACFS_HOME:-}" "${_ONBOARD_RUNTIME_HOME:-}"' \
        2>/dev/null)

    if [[ "$output" == *"acfs=$TEST_INSTALLED_ACFS"* ]] \
        && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]; then
        harness_pass "onboard repo-local ignores stale explicit ACFS_HOME and TARGET_HOME when system state points to live install"
    else
        harness_fail "onboard repo-local ignores stale explicit ACFS_HOME and TARGET_HOME when system state points to live install" "$output"
    fi

    cleanup_mock_env
}

test_onboard_can_be_sourced_without_mutating_caller_env() {
    setup_mock_env

    local output=""
    output=$(HOME="$TEST_HOME"         TEST_ONBOARD_SCRIPT="$ONBOARD_SH"         bash -lc '
            set +e +u
            set +o pipefail
            HOME=relative-home
            set -- --bogus keep
            source "$TEST_ONBOARD_SCRIPT"
            if [[ $- == *e* || $- == *u* ]]; then
                printf "bad-shell-flags:%s\n" "$-"
                exit 1
            fi
            if shopt -qo pipefail; then
                printf "bad-shell-flags:pipefail\n"
                exit 1
            fi
            acfs_home_set=unset
            script_path_set=unset
            script_dir_set=unset
            runtime_home_set=unset
            [[ -v ACFS_HOME ]] && acfs_home_set=set
            [[ -v SCRIPT_PATH ]] && script_path_set=set
            [[ -v SCRIPT_DIR ]] && script_dir_set=set
            [[ -v ONBOARD_RUNTIME_HOME ]] && runtime_home_set=set
            declare -F onboard_main >/dev/null
            printf "%s|%s|%s|%s|%s|%s|%s|%s\n" "$HOME" "$#" "$1" "$2" "$acfs_home_set" "$script_path_set" "$script_dir_set" "$runtime_home_set"
        ' 2>/dev/null)

    if [[ "$output" == "relative-home|2|--bogus|keep|unset|unset|unset|unset" ]]; then
        harness_pass "onboard can be sourced without leaking install context"
    else
        harness_fail "onboard can be sourced without leaking install context" "$output"
    fi

    cleanup_mock_env
}

test_onboard_globals_survive_function_scoped_source_under_set_u() {
    setup_mock_env

    local output=""
    output=$(HOME="$TEST_HOME" \
        ACFS_HOME="$TEST_ACFS" \
        ACFS_LESSONS_DIR="$REPO_ROOT/acfs/onboard/lessons" \
        bash -c '
            set -u
            load_onboard() { source "$1"; }
            load_onboard "$1"
            printf "lessons=%s files=%s auth=%s\n" "${#LESSON_TITLES[@]}" "${#LESSON_FILES[@]}" "${#AUTH_SERVICES[@]}"
        ' _ "$ONBOARD_SH" 2>&1 || true)

    if [[ "$output" == lessons=*files=*auth=* ]] && [[ "$output" != *"unbound variable"* ]]; then
        harness_pass "onboard globals survive function-scoped source under set -u"
    else
        harness_fail "onboard globals survive function-scoped source under set -u" "$output"
    fi

    cleanup_mock_env
}

test_onboard_copy_install_ignores_relative_home_trap() {
    setup_system_state_target_home_only_env
    setup_relative_home_trap

    mkdir -p "$TEST_ROOT_HOME/.local/bin" "$STALE_HOME/.acfs/onboard/lessons"
    cp "$ONBOARD_SH" "$TEST_ROOT_HOME/.local/bin/onboard"
    chmod +x "$TEST_ROOT_HOME/.local/bin/onboard"

    cat > "$STALE_HOME/.acfs/onboard/lessons/01_intro.md" <<'EOF'
# Wrong Intro

stale lesson
EOF

    local output=""
    output=$(cd "$TEST_HOME" && HOME="$RELATIVE_HOME" ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE" \
        PATH="$TEST_ROOT_HOME/.local/bin:$TEST_FAKE_BIN:/usr/bin:/bin" \
        onboard status 2>&1)

    if [[ -f "$TEST_INSTALLED_ACFS/onboard_progress.json" ]] \
        && [[ ! -e "$STALE_HOME/.acfs/onboard_progress.json" ]] \
        && [[ "$output" != *"No lessons available"* ]]; then
        harness_pass "copied onboard ignores relative HOME trap"
    else
        harness_fail "copied onboard ignores relative HOME trap" "$output"
    fi

    cleanup_mock_env
}

test_runtime_helpers_do_not_guess_home_paths_from_usernames() {
    local output=""

    output="$( {
        grep -RFn "printf '/home/%s\\n' \"\\\$current_user\"" \
            "$CONTINUE_SH" "$DASHBOARD_SH" "$INFO_SH" "$CHANGELOG_SH" "$EXPORT_CONFIG_SH" \
            "$STATUS_SH" "$SUPPORT_SH" "$CHEATSHEET_SH" "$DOCTOR_SH" \
            "$REPO_ROOT/scripts/lib/doctor_fix.sh" "$NOTIFY_SH" "$NOTIFICATIONS_SH" \
            "$WEBHOOK_SH" "$SMOKE_TEST_SH" "$STATE_SH" "$SERVICES_SETUP_SH" "$PREFLIGHT_SH" "$ONBOARD_SH" 2>/dev/null || true
        grep -RFn 'echo "/home/$user"' \
            "$CONTINUE_SH" "$DASHBOARD_SH" "$INFO_SH" "$CHANGELOG_SH" "$EXPORT_CONFIG_SH" \
            "$STATUS_SH" "$SUPPORT_SH" "$CHEATSHEET_SH" 2>/dev/null || true
        grep -RFn "printf '/home/%s' \"\\\$user\"" "$SERVICES_SETUP_SH" "$ONBOARD_SH" "$AUTOFIX_SH" 2>/dev/null || true
        grep -RFn "printf '/home/%s\\n' \"\\\$TARGET_USER\"" "$STATE_SH" 2>/dev/null || true
        grep -RFn "printf '/home/%s\\n' \"\\\$target_user\"" "$PREFLIGHT_SH" "$UBUNTU_UPGRADE_SH" 2>/dev/null || true
        grep -RFn 'TARGET_HOME="/home/$TARGET_USER"' "$SMOKE_TEST_SH" 2>/dev/null || true
        grep -RFn 'TARGET_HOME="${2:-/home/${TARGET_USER}}"' "$TEST_INSTALL_ARTIFACTS_SH" 2>/dev/null || true
        grep -RFn "printf '/home/%s\\n' \"\\\$target_user\"" "$TEST_INSTALL_ARTIFACTS_SH" 2>/dev/null || true
    } )"

    if [[ -z "$output" ]]; then
        harness_pass "runtime helpers do not guess home paths from usernames"
    else
        harness_fail "runtime helpers do not guess home paths from usernames" "$output"
    fi
}

test_state_driven_helpers_reject_invalid_target_home_from_state() {
    if grep -Fq '[[ "$target_home" != "/" ]] || return 1' "$INFO_SH" \
        && grep -Fq '[[ "$target_home" != "/" ]] || return 1' "$STATUS_SH" \
        && grep -Fq '[[ "$target_home" != "/" ]] || return 1' "$EXPORT_CONFIG_SH" \
        && grep -Fq '[[ "$target_home" != "/" ]] || return 1' "$SUPPORT_SH" \
        && grep -Fq '[[ "$target_home" != "/" ]] || return 1' "$CHANGELOG_SH" \
        && grep -Fq '[[ "$target_home" != "/" ]] || return 1' "$CONTINUE_SH" \
        && grep -Fq 'dashboard_read_target_home_from_state()' "$DASHBOARD_SH" \
        && grep -Fq 'cheatsheet_read_target_home_from_state()' "$CHEATSHEET_SH" \
        && grep -Fq '[[ "$TARGET_HOME" == "/" ]]' "$DOCTOR_SH"; then
        harness_pass "state-driven helpers reject invalid target_home from state"
    else
        harness_fail "state-driven helpers reject invalid target_home from state"
    fi
}


setup_live_home_adjacent_acfs_env() {
    setup_mock_env

    TEST_ROOT_HOME="$TEST_HOME/root-home"
    TEST_TARGET_HOME="$TEST_HOME/custom-home"
    STALE_HOME="$TEST_HOME/stale-home"
    TEST_INSTALLED_ACFS="$TEST_TARGET_HOME/.acfs"
    TEST_FAKE_BIN="$TEST_HOME/fake-bin"
    TEST_SYSTEM_STATE_FILE="$TEST_HOME/system-state/state.json"

    mkdir -p "$TEST_ROOT_HOME" "$TEST_INSTALLED_ACFS" "$STALE_HOME" "$TEST_FAKE_BIN" "$(dirname "$TEST_SYSTEM_STATE_FILE")"

    cat > "$TEST_INSTALLED_ACFS/state.json" <<'JSON'
{
  "mode": "safe",
  "target_user": "tester",
  "started_at": "2026-03-09T08:00:00Z",
  "last_updated": "2026-03-10T12:34:56Z"
}
JSON
    printf '2.0.0\n' > "$TEST_INSTALLED_ACFS/VERSION"

    cat > "$TEST_SYSTEM_STATE_FILE" <<EOF
{
  "mode": "safe",
  "target_user": "staleuser",
  "target_home": "$STALE_HOME",
  "started_at": "2030-01-01T00:00:00Z",
  "last_updated": "2030-01-02T00:00:00Z"
}
EOF

    cat > "$TEST_FAKE_BIN/getent" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == "passwd" ]] && [[ "\$#" -eq 1 ]]; then
    echo "tester:x:1000:1000::${TEST_TARGET_HOME}:/bin/bash"
    echo "staleuser:x:1001:1001::${STALE_HOME}:/bin/bash"
    exit 0
fi
if [[ "\$1" == "passwd" ]] && [[ "\$2" == "tester" ]]; then
    echo "tester:x:1000:1000::${TEST_TARGET_HOME}:/bin/bash"
    exit 0
fi
if [[ "\$1" == "passwd" ]] && [[ "\$2" == "staleuser" ]]; then
    echo "staleuser:x:1001:1001::${STALE_HOME}:/bin/bash"
    exit 0
fi
exit 2
EOF
    chmod +x "$TEST_FAKE_BIN/getent"
}

test_export_config_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home() {
    setup_live_home_adjacent_acfs_env

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         ACFS_HOME="$TEST_INSTALLED_ACFS"         ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_EXPORT_SCRIPT="$EXPORT_CONFIG_SH"         bash -lc '
            source "$TEST_EXPORT_SCRIPT"
            prepare_target_context
            printf "user=%s\nhome=%s\nstate=%s\n" "${TARGET_USER:-}" "${TARGET_HOME:-}" "${_EXPORT_STATE_FILE:-}"
        ' 2>/dev/null)

    if [[ "$output" == *"user=tester"* ]]         && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]         && [[ "$output" == *"state=$TEST_INSTALLED_ACFS/state.json"* ]]; then
        harness_pass "export-config prefers live home-adjacent ACFS path over stale state target_home"
    else
        harness_fail "export-config prefers live home-adjacent ACFS path over stale state target_home" "$output"
    fi

    cleanup_mock_env
}

test_support_bundle_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home() {
    setup_live_home_adjacent_acfs_env

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         ACFS_HOME="$TEST_INSTALLED_ACFS"         ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_SUPPORT_SCRIPT="$SUPPORT_SH"         bash -lc '
            source "$TEST_SUPPORT_SCRIPT"
            support_initialize_context
            printf "user=%s\nhome=%s\nacfs=%s\n" "${SUPPORT_TARGET_USER:-}" "${SUPPORT_TARGET_HOME:-}" "${_SUPPORT_ACFS_HOME:-}"
        ' 2>/dev/null)

    if [[ "$output" == *"user=tester"* ]]         && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]         && [[ "$output" == *"acfs=$TEST_INSTALLED_ACFS"* ]]; then
        harness_pass "support bundle prefers live home-adjacent ACFS path over stale state target_home"
    else
        harness_fail "support bundle prefers live home-adjacent ACFS path over stale state target_home" "$output"
    fi

    cleanup_mock_env
}

test_support_bundle_uses_explicit_target_home_when_state_is_missing() {
    setup_system_state_target_home_env
    rm -f "$TEST_INSTALLED_ACFS/state.json" "$TEST_SYSTEM_STATE_FILE"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="tester"         TARGET_HOME="$TEST_TARGET_HOME"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_SUPPORT_SCRIPT="$SUPPORT_SH"         bash -lc '
            source "$TEST_SUPPORT_SCRIPT"
            if support_initialize_context; then
                printf "status=ok\nuser=%s\nhome=%s\nacfs=%s\n" "${SUPPORT_TARGET_USER:-}" "${SUPPORT_TARGET_HOME:-}" "${_SUPPORT_ACFS_HOME:-}"
            else
                printf "status=failed\n"
            fi
        ' 2>/dev/null)

    if [[ "$output" == *"status=ok"* ]]         && [[ "$output" == *"user=tester"* ]]         && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]         && [[ "$output" == *"acfs=$TEST_INSTALLED_ACFS"* ]]; then
        harness_pass "support bundle uses explicit target home when state is missing"
    else
        harness_fail "support bundle uses explicit target home when state is missing" "$output"
    fi

    cleanup_mock_env
}

test_support_bundle_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved() {
    setup_installed_layout_env
    rm -f "$TEST_INSTALLED_ACFS/state.json"
    mkdir -p "$TEST_ROOT_HOME/.acfs/logs"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="ghost"         TARGET_HOME="$TEST_HOME/missing-target-home"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_SUPPORT_SCRIPT="$SUPPORT_SH"         bash -lc '
            source "$TEST_SUPPORT_SCRIPT"
            if support_initialize_context; then
                printf "status=ok
user=%s
home=%s
acfs=%s
" "${SUPPORT_TARGET_USER:-}" "${SUPPORT_TARGET_HOME:-}" "${_SUPPORT_ACFS_HOME:-}"
            else
                printf "status=failed
user=%s
home=%s
acfs=%s
" "${SUPPORT_TARGET_USER:-}" "${SUPPORT_TARGET_HOME:-}" "${_SUPPORT_ACFS_HOME:-}"
            fi
        ' 2>&1)

    if [[ "$output" == *"status=failed"* ]]         && [[ "$output" == *"refusing to fall back to current HOME"* ]]         && [[ "$output" == *"home="* ]]         && [[ "$output" != *"home=$TEST_ROOT_HOME"* ]]         && [[ "$output" == *"acfs="* ]]         && [[ "$output" != *"acfs=$TEST_ROOT_HOME/.acfs"* ]]; then
        harness_pass "support bundle does not fall back to current home when explicit target is unresolved"
    else
        harness_fail "support bundle does not fall back to current home when explicit target is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_dashboard_uses_explicit_target_home_when_state_is_missing() {
    setup_system_state_target_home_env
    rm -f "$TEST_INSTALLED_ACFS/state.json" "$TEST_SYSTEM_STATE_FILE"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="tester"         TARGET_HOME="$TEST_TARGET_HOME"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_DASHBOARD_SCRIPT="$DASHBOARD_SH"         bash -lc '
            source "$TEST_DASHBOARD_SCRIPT"
            if dashboard_prepare_context; then
                printf "status=ok\nuser=%s\nhome=%s\nacfs=%s\n" "${_DASHBOARD_RESOLVED_TARGET_USER:-}" "${_DASHBOARD_RESOLVED_TARGET_HOME:-}" "${_DASHBOARD_ACFS_HOME:-}"
            else
                printf "status=failed\n"
            fi
        ' 2>/dev/null)

    if [[ "$output" == *"status=ok"* ]]         && [[ "$output" == *"user=tester"* ]]         && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]         && [[ "$output" == *"acfs=$TEST_INSTALLED_ACFS"* ]]; then
        harness_pass "dashboard uses explicit target home when state is missing"
    else
        harness_fail "dashboard uses explicit target home when state is missing" "$output"
    fi

    cleanup_mock_env
}

test_dashboard_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved() {
    setup_installed_layout_env
    rm -f "$TEST_INSTALLED_ACFS/state.json"
    mkdir -p "$TEST_ROOT_HOME/.acfs"
    printf '0.0.0-test
' > "$TEST_ROOT_HOME/.acfs/VERSION"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="ghost"         TARGET_HOME="$TEST_HOME/missing-target-home"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_DASHBOARD_SCRIPT="$DASHBOARD_SH"         bash -lc '
            source "$TEST_DASHBOARD_SCRIPT"
            if dashboard_prepare_context; then
                printf "status=ok
user=%s
home=%s
acfs=%s
" "${_DASHBOARD_RESOLVED_TARGET_USER:-}" "${_DASHBOARD_RESOLVED_TARGET_HOME:-}" "${_DASHBOARD_ACFS_HOME:-}"
            else
                printf "status=failed
user=%s
home=%s
acfs=%s
" "${_DASHBOARD_RESOLVED_TARGET_USER:-}" "${_DASHBOARD_RESOLVED_TARGET_HOME:-}" "${_DASHBOARD_ACFS_HOME:-}"
            fi
        ' 2>&1)

    if [[ "$output" == *"status=failed"* ]]         && [[ "$output" == *"refusing to fall back to current HOME"* ]]         && [[ "$output" == *"home="* ]]         && [[ "$output" != *"home=$TEST_ROOT_HOME"* ]]         && [[ "$output" == *"acfs="* ]]         && [[ "$output" != *"acfs=$TEST_ROOT_HOME/.acfs"* ]]; then
        harness_pass "dashboard does not fall back to current home when explicit target is unresolved"
    else
        harness_fail "dashboard does not fall back to current home when explicit target is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_dashboard_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home() {
    setup_live_home_adjacent_acfs_env

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         ACFS_HOME="$TEST_INSTALLED_ACFS"         ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_DASHBOARD_SCRIPT="$DASHBOARD_SH"         bash -lc '
            source "$TEST_DASHBOARD_SCRIPT"
            dashboard_prepare_context
            printf "user=%s\nhome=%s\nacfs=%s\n" "${_DASHBOARD_RESOLVED_TARGET_USER:-}" "${_DASHBOARD_RESOLVED_TARGET_HOME:-}" "${_DASHBOARD_ACFS_HOME:-}"
        ' 2>/dev/null)

    if [[ "$output" == *"user=tester"* ]]         && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]         && [[ "$output" == *"acfs=$TEST_INSTALLED_ACFS"* ]]; then
        harness_pass "dashboard prefers live home-adjacent ACFS path over stale state target_home"
    else
        harness_fail "dashboard prefers live home-adjacent ACFS path over stale state target_home" "$output"
    fi

    cleanup_mock_env
}

test_cheatsheet_uses_explicit_target_home_when_state_is_missing() {
    setup_system_state_target_home_env
    rm -f "$TEST_INSTALLED_ACFS/state.json" "$TEST_SYSTEM_STATE_FILE"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="tester"         TARGET_HOME="$TEST_TARGET_HOME"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_CHEATSHEET_SCRIPT="$CHEATSHEET_SH"         bash -lc '
            source "$TEST_CHEATSHEET_SCRIPT"
            if cheatsheet_prepare_context; then
                printf "status=ok\nuser=%s\nhome=%s\nacfs=%s\nPATH=%s\n" "${_CHEATSHEET_RESOLVED_TARGET_USER:-}" "${_CHEATSHEET_RESOLVED_TARGET_HOME:-}" "${_CHEATSHEET_ACFS_HOME:-}" "$PATH"
            else
                printf "status=failed\n"
            fi
        ' 2>/dev/null)

    if [[ "$output" == *"status=ok"* ]]         && [[ "$output" == *"user=tester"* ]]         && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]         && [[ "$output" == *"acfs=$TEST_INSTALLED_ACFS"* ]]         && [[ "$output" == *"$TEST_TARGET_HOME/.local/bin"* ]]; then
        harness_pass "cheatsheet uses explicit target home when state is missing"
    else
        harness_fail "cheatsheet uses explicit target home when state is missing" "$output"
    fi

    cleanup_mock_env
}

test_cheatsheet_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved() {
    setup_installed_layout_env
    rm -f "$TEST_INSTALLED_ACFS/state.json"
    mkdir -p "$TEST_ROOT_HOME/.acfs"
    printf '0.0.0-test
' > "$TEST_ROOT_HOME/.acfs/VERSION"

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         TARGET_USER="ghost"         TARGET_HOME="$TEST_HOME/missing-target-home"         ACFS_SYSTEM_STATE_FILE="$TEST_HOME/missing-system-state.json"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_CHEATSHEET_SCRIPT="$CHEATSHEET_SH"         bash -lc '
            source "$TEST_CHEATSHEET_SCRIPT"
            if cheatsheet_prepare_context; then
                printf "status=ok
user=%s
home=%s
acfs=%s
PATH=%s
" "${_CHEATSHEET_RESOLVED_TARGET_USER:-}" "${_CHEATSHEET_RESOLVED_TARGET_HOME:-}" "${_CHEATSHEET_ACFS_HOME:-}" "$PATH"
            else
                printf "status=failed
user=%s
home=%s
acfs=%s
PATH=%s
" "${_CHEATSHEET_RESOLVED_TARGET_USER:-}" "${_CHEATSHEET_RESOLVED_TARGET_HOME:-}" "${_CHEATSHEET_ACFS_HOME:-}" "$PATH"
            fi
        ' 2>&1)

    if [[ "$output" == *"status=failed"* ]]         && [[ "$output" == *"refusing to fall back to current HOME"* ]]         && [[ "$output" == *"home="* ]]         && [[ "$output" != *"home=$TEST_ROOT_HOME"* ]]         && [[ "$output" == *"acfs="* ]]         && [[ "$output" != *"acfs=$TEST_ROOT_HOME/.acfs"* ]]; then
        harness_pass "cheatsheet does not fall back to current home when explicit target is unresolved"
    else
        harness_fail "cheatsheet does not fall back to current home when explicit target is unresolved" "$output"
    fi

    cleanup_mock_env
}

test_cheatsheet_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home() {
    setup_live_home_adjacent_acfs_env

    local output=""
    output=$(HOME="$TEST_ROOT_HOME"         ACFS_HOME="$TEST_INSTALLED_ACFS"         ACFS_SYSTEM_STATE_FILE="$TEST_SYSTEM_STATE_FILE"         PATH="$TEST_FAKE_BIN:/usr/bin:/bin"         TEST_CHEATSHEET_SCRIPT="$CHEATSHEET_SH"         bash -lc '
            source "$TEST_CHEATSHEET_SCRIPT"
            cheatsheet_prepare_context
            printf "user=%s\nhome=%s\nacfs=%s\n" "${_CHEATSHEET_RESOLVED_TARGET_USER:-}" "${_CHEATSHEET_RESOLVED_TARGET_HOME:-}" "${_CHEATSHEET_ACFS_HOME:-}"
        ' 2>/dev/null)

    if [[ "$output" == *"user=tester"* ]]         && [[ "$output" == *"home=$TEST_TARGET_HOME"* ]]         && [[ "$output" == *"acfs=$TEST_INSTALLED_ACFS"* ]]; then
        harness_pass "cheatsheet prefers live home-adjacent ACFS path over stale state target_home"
    else
        harness_fail "cheatsheet prefers live home-adjacent ACFS path over stale state target_home" "$output"
    fi

    cleanup_mock_env
}

run_dashboard_tests() {
    test_dashboard_generation_is_atomic_on_failure || true
    test_dashboard_rejects_invalid_ports_before_serving || true
    test_dashboard_http_surface || true
    test_dashboard_help_does_not_require_target_context || true
    test_dashboard_prefers_repo_local_info_script || true
    test_dashboard_uses_installed_layout_under_root_home || true
    test_dashboard_serve_uses_target_user_in_ssh_hint || true
    test_dashboard_copy_install_uses_target_home_only_system_state || true
    test_dashboard_repo_local_ignores_poisoned_explicit_acfs_home || true
    test_dashboard_repo_local_prefers_system_state_target_user_over_stale_installed_state || true
    test_dashboard_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home || true
    test_dashboard_uses_explicit_target_home_when_state_is_missing || true
    test_dashboard_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved || true
    test_dashboard_can_be_sourced_without_mutating_caller_env || true
    test_dashboard_copy_install_ignores_relative_home_trap || true
}

# Editor contract tests retain their fixtures and invoke the actual status CLI.
# Stand-in tool outputs exercise collector filtering; they are not live NTM proof.
status_protocol_setup() {
    local scenario="$1" tool=""
    PROTOCOL_HOME="$HARNESS_ARTIFACT_DIR/editor/$scenario/home"
    mkdir -p "$PROTOCOL_HOME/.acfs" "$PROTOCOL_HOME/.local/bin"
    printf '1.2.3\n' > "$PROTOCOL_HOME/.acfs/VERSION"
    for tool in zsh git tmux bun cargo go rg claude codex agy gh uv fzf zoxide atuin bat lsd ntm bv br cass cm slb ubs dcg am rch; do
        cat > "$PROTOCOL_HOME/.local/bin/$tool" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' called >> "$ACFS_PROTOCOL_POISON_MARKER"
exit 99
EOF
        chmod +x "$PROTOCOL_HOME/.local/bin/$tool"
    done
}

status_protocol_run() {
    local expected="$1" name="$2" actual=0
    shift 2
    PROTOCOL_OUTPUT="$HARNESS_ARTIFACT_DIR/editor/$name.json"
    env TARGET_USER=acfs_proto_fixture TARGET_HOME="$PROTOCOL_HOME" \
        ACFS_HOME="$PROTOCOL_HOME/.acfs" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/missing-system-state.json" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" \
        bash "$STATUS_SH" "$@" > "$PROTOCOL_OUTPUT" 2> "$PROTOCOL_OUTPUT.stderr" || actual=$?
    [[ "$actual" == "$expected" ]] || return 1
    jq -e '.schema_version == 1 and .kind == "acfs.editor_status" and .read_only == true' "$PROTOCOL_OUTPUT" >/dev/null
}

test_status_editor_complete_snapshot_and_no_mutation() {
    status_protocol_setup complete
    cat > "$PROTOCOL_HOME/.acfs/state.json" <<'JSON'
{"completed_phases":["user_setup","finalize"],"current_phase":null,"failed_phase":null,"mode":"vibe","provider":"hetzner","last_updated":"2026-10-11T10:00:00Z"}
JSON
    cp "$PROTOCOL_HOME/.acfs/state.json" "$PROTOCOL_HOME/state.before"
    if status_protocol_run 0 complete --ide &&
        jq -e '{schema_version, status, install_status: .install.status, phases: .install.completed_phases, provider: .provider.name, sessions: .sessions.status, automatic: .execute_automatically} ==
          {schema_version:1,status:"ok",install_status:"complete",phases:["finalize","user_setup"],provider:"hetzner",sessions:"not_requested",automatic:false} and
          .freshness.cache == "none" and .freshness.state_updated_at == "2026-10-11T10:00:00Z" and
          .generated_at != null and .install.tools_present == 25 and .sessions.session_count == null' "$PROTOCOL_OUTPUT" >/dev/null &&
        cmp -s "$PROTOCOL_HOME/.acfs/state.json" "$PROTOCOL_HOME/state.before" &&
        [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
        harness_pass "editor complete snapshot is passive and preserves state"
    else harness_fail "editor complete snapshot is passive and preserves state"; fi
}

test_status_editor_partial_and_failed_snapshots() {
    local kind="" expected=1
    for kind in partial failed; do
        status_protocol_setup "$kind"
        if [[ "$kind" == partial ]]; then
            printf '%s\n' '{"completed_phases":["user_setup"],"current_phase":"agents"}' > "$PROTOCOL_HOME/.acfs/state.json"
        else
            expected=2
            printf '%s\n' '{"completed_phases":["user_setup"],"failed_phase":"agents","failed_error":"fixture-private-failure-token","api_token":"fixture-private-api-token","provider":"fixture-private-provider-id"}' > "$PROTOCOL_HOME/.acfs/state.json"
        fi
        if status_protocol_run "$expected" "$kind" --ide &&
            jq -e --arg kind "$kind" '.install.status == $kind and
              .next_actions[0].command_id == "diagnose" and .support.creates_files == true and
              .execute_automatically == false and .provider.name == null' "$PROTOCOL_OUTPUT" >/dev/null &&
            ! grep -Fq fixture-private "$PROTOCOL_OUTPUT"; then
            harness_pass "editor $kind snapshot provides redacted advisory recovery"
        else harness_fail "editor $kind snapshot provides redacted advisory recovery"; fi
    done
}

test_status_editor_missing_and_invalid_state() {
    local kind=""
    for kind in missing invalid; do
        status_protocol_setup "$kind"
        [[ "$kind" != invalid ]] || printf 'not-json fixture-private-state\n' > "$PROTOCOL_HOME/.acfs/state.json"
        if status_protocol_run 2 "$kind" --ide &&
            jq -e --arg kind "$kind" '.install.status == $kind and .collectors.install == $kind and .status == "error"' "$PROTOCOL_OUTPUT" >/dev/null &&
            ! grep -Fq fixture-private "$PROTOCOL_OUTPUT"; then
            harness_pass "editor $kind state emits a structured failure"
        else harness_fail "editor $kind state emits a structured failure"; fi
    done
}

test_status_editor_active_phase_beats_prior_completion() {
    status_protocol_setup active-phase
    printf '%s\n' '{"completed_phases":["finalize"],"current_phase":"agents"}' > "$PROTOCOL_HOME/.acfs/state.json"
    if status_protocol_run 1 active-phase --ide &&
        jq -e '.install.status == "partial" and .install.current_phase == "agents"' "$PROTOCOL_OUTPUT" >/dev/null; then
        harness_pass "active install phase takes precedence over prior completion"
    else harness_fail "active install phase takes precedence over prior completion"; fi
}

test_status_recovery_checkpoints_across_formats() {
    status_protocol_setup recovery
    local state="$PROTOCOL_HOME/.acfs/state.json" kind="" status="" expected="" actual="" output=""
    for kind in partial legacy-partial interrupted failed complete legacy-complete; do
        case "$kind" in
            partial) status=partial; expected=1; printf '%s\n' '{"completed_phases":["finalize"],"partial_phases":["agents"]}' > "$state" ;;
            legacy-partial) status=partial; expected=1; printf '%s\n' '{"completed_phases":["finalize"],"partial_phases":{"agents":{"error":"fixture-private"}}}' > "$state" ;;
            interrupted) status=partial; expected=1; printf '%s\n' '{"completed_phases":["finalize"],"interrupted":true}' > "$state" ;;
            failed) status=failed; expected=2; printf '%s\n' '{"completed_phases":["finalize"],"failed_phase":"agents","partial_phases":["agents"]}' > "$state" ;;
            complete) status=complete; expected=0; jq -n '{completed_phases:["finalize"],partial_phases:[],details:("x"*160000)}' > "$state" ;;
            legacy-complete) status=complete; expected=0; printf '%s\n' '{"schema_version":1,"completed_phases":[1,2,3,4,5,6,7,8,9]}' > "$state" ;;
        esac
        actual=0
        output="$(TARGET_USER=acfs_proto_fixture TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
            ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/missing-system-state.json" bash "$STATUS_SH" --json)" || actual=$?
        if [[ "$actual" == "$expected" ]] && jq -e --argjson rc "$expected" \
            '.status == (["ok","warn","error"][$rc])' <<< "$output" >/dev/null &&
            status_protocol_run "$expected" "recovery-$kind" --ide &&
            jq -e --arg status "$status" '.install.status == $status' "$PROTOCOL_OUTPUT" >/dev/null &&
            ! grep -Fq fixture-private "$PROTOCOL_OUTPUT"; then
            harness_pass "both status formats report $kind recovery checkpoint"
        else harness_fail "both status formats report $kind recovery checkpoint"; fi
    done
}

test_status_scoped_tool_health() {
    local state="" output="" expected="" actual=0 scenario="" family=""
    status_protocol_setup scoped-tools
    state="$PROTOCOL_HOME/.acfs/state.json"
    # Limit the tool inventory to the fixture, even on developer machines with
    # real agents in /usr/local/bin. Exercise the full status entry point.
    chmod -x "$PROTOCOL_HOME/.local/bin/"{claude,codex,agy}
    local -a run_status=(env TARGET_USER=acfs_proto_fixture TARGET_HOME="$PROTOCOL_HOME"
        ACFS_HOME="$PROTOCOL_HOME/.acfs" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/missing-system-state.json"
        bash -c 'source "$1"; shift; _status_binary_exists() { [[ -x "$TARGET_HOME/.local/bin/$1" ]]; }; status_main "$@"' _ "$STATUS_SH")
    for scenario in subset selected flywheel agents utilities arch-srps ubuntu-srps unknown malformed foreign legacy; do
        family=ubuntu
        case "$scenario" in
            subset) expected=0; output='{"module_selection":{"schema_version":1,"selected_modules":["base.system"]}}' ;;
            selected) expected=1; output='{"module_selection":{"schema_version":1,"selected_modules":["agents.codex","agents.antigravity"]}}' ;;
            flywheel) expected=1; output='{"module_selection":{"schema_version":1,"selected_modules":["stack.ntm","stack.mcp_agent_mail","stack.caam","stack.beads_rust"]}}' ;;
            agents) expected=1; output='{"module_selection":{"schema_version":1,"selected_modules":["agents.gemini","agents.opencode","agents.omp","agents.grok"]}}' ;;
            utilities) expected=1; output='{"module_selection":{"schema_version":1,"selected_modules":["utils.toon_rust","cloud.wrangler","lang.uv"]}}' ;;
            arch-srps|ubuntu-srps)
                family="${scenario%%-*}"
                expected=1; [[ "$family" != arch ]] || expected=0
                output='{"module_selection":{"schema_version":1,"selected_modules":["stack.srps"]}}' ;;
            unknown) expected=2; output='{"module_selection":{"schema_version":1,"selected_modules":["fake.module"]}}' ;;
            malformed) expected=2; output='{"module_selection":null}' ;;
            foreign) expected=2; output='{"target_user":"foreign_fixture","module_selection":{"schema_version":1,"selected_modules":["base.system"]}}' ;;
            legacy) expected=1; output='{}' ;;
        esac
        jq '.completed_phases=["finalize"]' <<< "$output" > "$state"
        actual=0
        PROTOCOL_OUTPUT="$PROTOCOL_HOME/$scenario.json"
        ACFS_DISTRO_FAMILY="$family" "${run_status[@]}" --json > "$PROTOCOL_OUTPUT" || actual=$?
        if [[ "$actual" == "$expected" ]] &&
           jq -e --arg scenario "$scenario" '
             if $scenario == "subset" then .warnings == [] and .status == "ok"
             elif $scenario == "selected" then (.warnings | sort) == ["missing: agy","missing: codex"]
             elif $scenario == "flywheel" then .warnings == ["missing: caam"]
             elif $scenario == "agents" then (.warnings | sort) == ["missing: gemini","missing: grok","missing: omp","missing: opencode"]
             elif $scenario == "utilities" then (.warnings | sort) == ["missing: toon","missing: wrangler"]
             elif $scenario == "arch-srps" then .status == "ok" and .warnings == []
             elif $scenario == "ubuntu-srps" then .warnings == ["missing: sysmoni"]
             elif $scenario == "legacy" then .warnings == ["missing: claude"]
             else .errors == ["invalid installation module selection"] end' "$PROTOCOL_OUTPUT" >/dev/null &&
           { actual=0; ACFS_DISTRO_FAMILY="$family" "${run_status[@]}" --ide > "$PROTOCOL_OUTPUT.ide" || actual=$?; } &&
           [[ "$actual" == "$expected" ]] &&
           jq -e --argjson rc "$expected" '.status == ["ok","warn","error"][$rc]' "$PROTOCOL_OUTPUT.ide" >/dev/null; then
            harness_pass "status uses $scenario tool expectations in JSON and editor output"
        else harness_fail "status uses $scenario tool expectations in JSON and editor output"; fi
    done
    actual=0
    "${run_status[@]}" --short > "$PROTOCOL_HOME/short" || actual=$?
    [[ "$actual" == 1 && "$(< "$PROTOCOL_HOME/short")" == WARN && ! -e "$PROTOCOL_HOME/tool-called" ]] &&
        harness_pass "short status preserves legacy warnings without invoking tools" ||
        harness_fail "short status preserves legacy warnings without invoking tools"
}

test_status_installed_selected_commands() {
    status_protocol_setup installed-scoped
    local runtime="$PROTOCOL_HOME/.acfs" bindir="$PROTOCOL_HOME/custom-bin" output="" tool=""
    mkdir -p "$runtime/bin" "$runtime/scripts/lib" "$runtime/scripts/generated" "$bindir"
    cp "$DOCTOR_SH" "$runtime/bin/acfs"
    cp "$STATUS_SH" "$STATE_SH" "$runtime/scripts/lib/"
    cp "$REPO_ROOT/scripts/generated/manifest_index.sh" "$runtime/scripts/generated/"
    chmod +x "$runtime/bin/acfs"
    for tool in caam toon; do cp "$PROTOCOL_HOME/.local/bin/ntm" "$bindir/$tool"; done
    jq -n --arg bin "$bindir" '{bin_dir:$bin,completed_phases:["finalize"],
        module_selection:{schema_version:1,selected_modules:["stack.ntm","stack.caam","utils.toon_rust"]}}' > "$runtime/state.json"
    if output="$(env TARGET_USER=acfs_proto_fixture TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$runtime" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" "$runtime/bin/acfs" status --ide)" &&
        jq -e '.status == "ok" and .install.tools_present == 27' <<< "$output" >/dev/null &&
        [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
        harness_pass "installed acfs counts selected commands in a custom bin directory once without launching them"
    else
        harness_fail "installed acfs counts selected commands in a custom bin directory once without launching them" "$output"
    fi
}

test_saved_scope_verification() {
    status_protocol_setup verified-scope
    local state="$PROTOCOL_HOME/.acfs/state.json" scenario="" change="" expected="" code=0
    local report="" progress="" message="" actual=0
    local -a context=(env TARGET_USER=acfs_proto_fixture TARGET_HOME="$PROTOCOL_HOME"
        ACFS_HOME="$PROTOCOL_HOME/.acfs" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/missing-system-state.json")
    local base
    base="$(jq -n --arg home "$PROTOCOL_HOME" '{
        schema_version:3, mode:"safe", target_user:"acfs_proto_fixture", target_home:$home,
        completed_phases:[], partial_phases:[], phase_steps:{},
        scoped_install_attempt:(("a"*64) + ":11111111-2222-4333-8444-555555555555"),
        scoped_install_verified:true,
        module_selection:{schema_version:1,selected_modules:["base.system"],requested_modules:["base.system"]}
    } | .scoped_verified_policy={attempt:.scoped_install_attempt,mode,target_user,target_home,
        selected_modules:["base.system"],requested_modules:["base.system"],phase_attempts:{},
        pinned_ref,pinned_ref_ledger_sha256,source_ledger_sha256}')"
    for scenario in verified finalized-scope unfinished invalidated missing-attempt bad-attempt old-scope old-mode old-phases pending failed-step active; do
        expected=partial; code=1; message="Installation incomplete"
        case "$scenario" in
            verified) change='.'; expected=complete; code=0; message="completed successfully for the saved module selection" ;;
            finalized-scope) change='.completed_phases=["finalize"]'; expected=complete; code=0; message="completed successfully for the saved module selection" ;;
            unfinished) change='.partial_phases=["filesystem"]' ;;
            invalidated) change='.scoped_install_verified=false' ;;
            missing-attempt) change='del(.scoped_install_attempt)' ;;
            bad-attempt) change='.scoped_install_attempt="fixture-private-stale"' ;;
            old-scope) change='.module_selection.requested_modules=[]' ;;
            old-mode) change='.mode="vibe"' ;;
            old-phases) change='.phase_attempts.base_deps=2' ;;
            pending) change='.pending_smoke_modules=["base.filesystem"]' ;;
            failed-step) change='.phase_steps.languages.build={status:"failed",required:true,error:"fixture-private-step"}' ;;
            active) change='.current_phase="filesystem"'; message="Installation in progress" ;;
        esac
        jq "$change" <<< "$base" > "$state" || return 1
        actual=0
        report="$("${context[@]}" bash "$STATUS_SH" --json)" || actual=$?
        progress="$("${context[@]}" bash -c 'source "$1"; is_upgrade_service_running() { return 1; }
            is_installer_running() { return 1; }; main --status' _ "$CONTINUE_SH")" || return 1
        if [[ "$actual" == "$code" ]] &&
            jq -e --argjson code "$code" '.status == ["ok","warn","error"][$code]' <<< "$report" >/dev/null &&
            status_protocol_run "$code" "scoped-$scenario" --ide &&
            jq -e --arg expected "$expected" '.install.status == $expected' "$PROTOCOL_OUTPUT" >/dev/null &&
            [[ "$progress" == *"$message"* && "$progress" != *"Run: onboard"* &&
               "$progress" != *fixture-private* && "$report" != *fixture-private* ]]; then
            harness_pass "status and continue honor $scenario scoped verification"
        else harness_fail "status and continue honor $scenario scoped verification" "$progress"; fi
    done

    jq '.completed_phases=["finalize"] |
        .module_selection.selected_modules += ["shell.zsh","shell.login","acfs.onboard","agents.claude","agents.codex","agents.antigravity"] |
        .scoped_verified_policy.selected_modules = (.module_selection.selected_modules | sort)' <<< "$base" > "$state" || return 1
    progress="$("${context[@]}" bash -c 'source "$1"; is_upgrade_service_running() { return 1; }
        is_installer_running() { return 1; }; main --status' _ "$CONTINUE_SH")" || return 1
    if [[ "$progress" == *"Run: onboard"* && "$progress" == *"Start coding"* ]]; then
        harness_pass "continue offers the installed onboarding and agents after full verification"
    else
        harness_fail "continue offers the installed onboarding and agents after full verification" "$progress"
    fi
}

test_continue_recovery_checkpoints() {
    status_protocol_setup continue-recovery
    local state="$PROTOCOL_HOME/.acfs/state.json" snapshot="" output="" phase=""
    local -a run_continue=(env TARGET_USER=acfs_proto_fixture TARGET_HOME="$PROTOCOL_HOME"
        ACFS_HOME="$PROTOCOL_HOME/.acfs" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/missing-system-state.json"
        bash -c 'source "$1"; is_upgrade_service_running() { return 1; }; is_installer_running() { return 1; }; main --status' _ "$CONTINUE_SH")
    for phase in running partial legacy-partial interrupted first-run complete legacy-complete \
            smoke-running smoke-retry smoke-failed smoke-interrupted smoke-invalid smoke-missing smoke-oversize; do
        case "$phase" in
            running) snapshot='{"completed_phases":["finalize"],"current_phase":{"id":"agents"}}' ;;
            partial) snapshot='{"completed_phases":["finalize"],"partial_phases":["agents"],"resume_hint":"saved retry command"}' ;;
            legacy-partial) snapshot='{"completed_phases":[9],"partial_phases":{"agents":{}}}' ;;
            interrupted) snapshot='{"completed_phases":["finalize"],"interrupted":true}' ;;
            first-run) snapshot='{"completed_phases":["filesystem"]}' ;;
            complete) snapshot='{"completed_phases":["finalize"],"current_phase":null,"partial_phases":[]}' ;;
            legacy-complete) snapshot='{"schema_version":1,"completed_phases":[1,2,3,4,5,6,7,8,9]}' ;;
            smoke-running) snapshot='{"current_phase":"agents","partial_phases":["post_install"],"pending_smoke_modules":["agents.codex"]}' ;;
            smoke-retry) snapshot='{"completed_phases":["finalize"],"partial_phases":["post_install"],"pending_smoke_modules":["lang.uv","agents.claude"],"resume_hint":"bash ./install.sh --only agents.codex --resume"}' ;;
            smoke-failed) snapshot='{"failed_phase":"languages","partial_phases":["post_install"],"pending_smoke_modules":["lang.go"]}' ;;
            smoke-interrupted) snapshot='{"interrupted":true,"pending_smoke_modules":["base.filesystem"]}' ;;
            smoke-invalid) snapshot='{"completed_phases":["finalize"],"pending_smoke_modules":["lang.uv","fixture-private-invalid\nmodule"]}' ;;
            smoke-missing) snapshot='{"completed_phases":["finalize"],"partial_phases":["post_install"]}' ;;
            smoke-oversize) snapshot="$(jq -nc '{completed_phases:["finalize"],pending_smoke_modules:[range(15) | "lang.uv"]}')" ;;
        esac
        printf '%s\n' "$snapshot" > "$state"
        output="$("${run_continue[@]}")"
        case "$phase" in
            running) [[ "$output" == *"Installation in progress"* && "$output" == *"agents"* ]] ;;
            partial) [[ "$output" == *"Installation incomplete"* && "$output" == *"saved retry command"* && "$output" != *"completed successfully"* ]] ;;
            first-run|legacy-partial|interrupted) [[ "$output" == *"Installation incomplete"* && "$output" == *"--resume"* && "$output" != *"completed successfully"* ]] ;;
            complete|legacy-complete) [[ "$output" == *"Installation completed successfully!"* && "$output" != *"Pending post-install checks"* ]] ;;
            smoke-running) [[ "$output" == *"Installation in progress"* && "$output" == *"Pending post-install checks: agents.codex"* && "$output" != *"Resume with"* ]] ;;
            smoke-retry) [[ "$output" == *"Installation incomplete"* && "$output" == *"Pending post-install checks: agents.claude, lang.uv"* &&
                "$output" == *"Include every module"* && "$output" == *"review its selection"* && "$output" == *"--only agents.codex --resume"* ]] ;;
            smoke-failed) [[ "$output" == *"Installation failed"* && "$output" == *"Pending post-install checks: lang.go"* && "$output" == *"using --resume"* ]] ;;
            smoke-interrupted) [[ "$output" == *"Installation incomplete"* && "$output" == *"Pending post-install checks: base.filesystem"* && "$output" == *"using --resume"* ]] ;;
            smoke-invalid|smoke-missing|smoke-oversize) [[ "$output" == *"Installation incomplete"* && "$output" == *"module list is invalid or missing"* &&
                "$output" != *"completed successfully"* && "$output" != *"fixture-private-invalid"* && "$output" != *"lang.uv"* ]] ;;
        esac && harness_pass "continue handles $phase checkpoints after reconnect" ||
            harness_fail "continue handles $phase checkpoints after reconnect" "$output"
    done
}

test_status_editor_live_counts_skip_unrelated_tools() {
    status_protocol_setup live
    printf '%s\n' '{"completed_phases":["finalize"]}' > "$PROTOCOL_HOME/.acfs/state.json"
    cat > "$PROTOCOL_HOME/.local/bin/ntm" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == --robot-status ]] || exit 99
printf '%s\n' '{"session":"fixture-private-session-token"}'
EOF
    cat > "$PROTOCOL_HOME/.local/bin/tmux" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == list-sessions ]] || exit 99
[[ "$3" == $'#S\t#{session_windows}' ]] || exit 99
printf 'fixture private session one\t2\nfixture private session two\t3\n'
EOF
    if status_protocol_run 0 live --ide --live &&
        jq -e '.sessions.status == "ok" and .sessions.ntm_available == true and
          .sessions.session_count == 2 and .sessions.window_count == 5' "$PROTOCOL_OUTPUT" >/dev/null &&
        ! grep -Fq fixture-private "$PROTOCOL_OUTPUT" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
        harness_pass "editor live snapshot reuses NTM/tmux and skips unrelated tools"
    else harness_fail "editor live snapshot reuses NTM/tmux and skips unrelated tools"; fi
}

test_status_editor_advice_is_constant_and_not_executed() {
    status_protocol_setup poisoned
    cat > "$PROTOCOL_HOME/.acfs/state.json" <<'JSON'
{"failed_phase":"fixture-private-phase","current_phase":"fixture-private-current","completed_phases":["user_setup","fixture-private-completed"],"provider":{"token":"fixture-private-provider-token"},"mode":"fixture-private-mode","last_updated":"fixture-private-date","commands":["touch \"$ACFS_PROTOCOL_POISON_MARKER\""],"target_home":"/fixture-private-home"}
JSON
    if status_protocol_run 2 poisoned --ide &&
        jq -e '.install.failed_phase == null and .install.current_phase == null and .install.completed_phases == ["user_setup"] and
          .install.mode == null and .freshness.state_updated_at == null and .redaction.count >= 2 and
          [.commands[].argv] == [["acfs","status","--ide"],["acfs","status","--ide","--live"],["acfs","doctor","--json"],["acfs","support-bundle","--help"]]' "$PROTOCOL_OUTPUT" >/dev/null &&
        ! grep -Fq fixture-private "$PROTOCOL_OUTPUT" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
        harness_pass "editor advice and exposed metadata reject arbitrary state strings"
    else harness_fail "editor advice and exposed metadata reject arbitrary state strings"; fi
}

test_status_editor_options_do_not_affect_legacy_output() {
    status_protocol_setup legacy
    printf '%s\n' '{"completed_phases":["finalize"]}' > "$PROTOCOL_HOME/.acfs/state.json"
    local output="" actual=0
    output="$(TARGET_USER=acfs_proto_fixture TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/missing-system-state.json" bash "$STATUS_SH" --json)" || actual=$?
    if [[ "$actual" == 0 ]] && jq -e '.status == "ok" and .schema_version == null' <<<"$output" >/dev/null; then
        harness_pass "existing status JSON keeps its established shape"
    else harness_fail "existing status JSON keeps its established shape"; fi
    actual=0
    TARGET_USER=acfs_proto_fixture TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" bash "$STATUS_SH" --ide --check-updates > "$PROTOCOL_HOME/rejected.stdout" 2> "$PROTOCOL_HOME/rejected.stderr" || actual=$?
    if [[ "$actual" == 1 && ! -s "$PROTOCOL_HOME/rejected.stdout" ]]; then
        harness_pass "editor mode rejects network update probing"
    else harness_fail "editor mode rejects network update probing"; fi
    actual=0
    bash "$STATUS_SH" --live > "$PROTOCOL_HOME/live-rejected.stdout" 2> "$PROTOCOL_HOME/live-rejected.stderr" || actual=$?
    if [[ "$actual" == 1 && ! -s "$PROTOCOL_HOME/live-rejected.stdout" ]]; then
        harness_pass "live status probes require explicit editor mode"
    else harness_fail "live status probes require explicit editor mode"; fi
}

test_status_editor_missing_dependencies_are_explicit() {
    local dependency="" expected=2
    for dependency in jq timeout; do
        status_protocol_setup "missing-$dependency"
        printf '%s\n' '{"completed_phases":["finalize"]}' > "$PROTOCOL_HOME/.acfs/state.json"
        if [[ "$dependency" == timeout ]]; then expected=1; fi
        local actual=0 output="$HARNESS_ARTIFACT_DIR/editor/missing-$dependency.json"
        (
            export TARGET_USER=acfs_proto_fixture TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs"
            export ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/missing-system-state.json"
            # shellcheck source=../../scripts/lib/status.sh
            source "$STATUS_SH"
            _status_system_binary_path() {
                [[ "$1" != "$dependency" ]] || return 1
                command -v "$1"
            }
            if _status_system_binary_path "$dependency" >/dev/null; then exit 1; fi
            status_main --ide --live
        ) > "$output" 2> "$output.stderr" || actual=$?
        if [[ "$actual" == "$expected" ]] &&
            jq -e --arg dependency "$dependency" 'if $dependency == "jq" then .error == "jq_unavailable" and .status == "error"
              else .sessions.status == "unavailable" and .sessions.session_count == null and .status == "warn" end' "$output" >/dev/null; then
            harness_pass "editor missing $dependency dependency is explicit"
        else harness_fail "editor missing $dependency dependency is explicit"; fi
    done
}

test_status_editor_timeout_counts_stay_unknown() {
    status_protocol_setup timeout
    printf '%s\n' '{"completed_phases":["finalize"]}' > "$PROTOCOL_HOME/.acfs/state.json"
    cat > "$PROTOCOL_HOME/.local/bin/tmux" <<'EOF'
#!/usr/bin/env bash
exec sleep 10
EOF
    local started="$SECONDS" elapsed=0
    if status_protocol_run 1 timeout --ide --live; then
        elapsed=$((SECONDS - started))
        if (( elapsed <= 7 )) && jq -e '.sessions.status == "warn" and .sessions.session_count == null and
            .sessions.window_count == null and .next_actions[0].reason == "session_query_unavailable"' "$PROTOCOL_OUTPUT" >/dev/null; then
            harness_pass "timed-out session query stays bounded and reports unknown counts"
            return
        fi
    fi
    harness_fail "timed-out session query stays bounded and reports unknown counts"
}

test_status_editor_sourced_calls_reset_live_option() {
    status_protocol_setup reset
    printf '%s\n' '{"completed_phases":["finalize"]}' > "$PROTOCOL_HOME/.acfs/state.json"
    cat > "$PROTOCOL_HOME/.local/bin/ntm" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' probe >> "$ACFS_PROTOCOL_POISON_MARKER"
printf '{}\n'
EOF
    cat > "$PROTOCOL_HOME/.local/bin/tmux" <<'EOF'
#!/usr/bin/env bash
printf 'fixture-session\t1\n'
EOF
    if (
        export TARGET_USER=acfs_proto_fixture TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs"
        export ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/missing-system-state.json"
        export ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/probes"
        # shellcheck source=../../scripts/lib/status.sh
        source "$STATUS_SH"
        status_main --ide --live > "$PROTOCOL_HOME/live.json"
        status_main --ide > "$PROTOCOL_HOME/passive.json"
    ) && jq -e '.sessions.status == "not_requested"' "$PROTOCOL_HOME/passive.json" >/dev/null &&
        [[ "$(wc -l < "$PROTOCOL_HOME/probes" | tr -d ' ')" == 1 ]]; then
        harness_pass "sourced editor calls reset live probing between invocations"
    else harness_fail "sourced editor calls reset live probing between invocations"; fi
}

test_status_editor_readme_examples_match_cli_snapshots() {
    if python3 - "$REPO_ROOT/README.md" "$HARNESS_ARTIFACT_DIR/editor" <<'PY'
from pathlib import Path
import json, re, sys
readme = Path(sys.argv[1]).read_text()
examples = [json.loads(line) for line in re.findall(r'^\{"scenario":"(?:complete|partial|failed|live)"[^\n]*\}$', readme, re.M)]
assert len(examples) == 4, "Expected four documented editor snapshots"
for example in examples:
    scenario = example["scenario"]
    payload = json.loads((Path(sys.argv[2]) / (scenario + ".json")).read_text())
    observed = {"scenario": scenario, "status": payload["status"], "install_status": payload["install"]["status"], "sessions_status": payload["sessions"]["status"], "session_count": payload["sessions"]["session_count"]}
    assert observed == example, scenario + " README/CLI drift"
PY
    then harness_pass "documented editor snapshots match actual CLI outputs"
    else harness_fail "documented editor snapshots match actual CLI outputs"; fi
}

run_status_protocol_tests() {
    test_status_editor_complete_snapshot_and_no_mutation
    test_status_editor_partial_and_failed_snapshots
    test_status_editor_missing_and_invalid_state
    test_status_editor_active_phase_beats_prior_completion
    test_status_recovery_checkpoints_across_formats
    test_saved_scope_verification
    test_status_scoped_tool_health
    test_status_installed_selected_commands
    test_continue_recovery_checkpoints
    test_status_editor_live_counts_skip_unrelated_tools
    test_status_editor_advice_is_constant_and_not_executed
    test_status_editor_options_do_not_affect_legacy_output
    test_status_editor_missing_dependencies_are_explicit
    test_status_editor_timeout_counts_stay_unknown
    test_status_editor_sourced_calls_reset_live_option
    test_status_editor_readme_examples_match_cli_snapshots
}

credential_report_setup() {
    status_protocol_setup "$1"
    local tool=""
    for tool in gemini vercel supabase wrangler vault; do
        cat > "$PROTOCOL_HOME/.local/bin/$tool" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' called >> "$ACFS_PROTOCOL_POISON_MARKER"
exit 99
EOF
        chmod +x "$PROTOCOL_HOME/.local/bin/$tool"
    done
}

credential_report_run() {
    local expected="$1" actual=0
    shift
    CREDENTIAL_REPORT_OUTPUT="$PROTOCOL_HOME/report.json"
    env -u CODEX_HOME -u ANTIGRAVITY_HOME -u ACFS_ANTIGRAVITY_VAULT_REF -u XDG_CONFIG_HOME -u XDG_DATA_HOME \
        -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY \
        -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
        TARGET_USER="$(id -un)" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" \
        "$@" bash "$SERVICES_SETUP_SH" --credential-status > "$CREDENTIAL_REPORT_OUTPUT" 2> "$CREDENTIAL_REPORT_OUTPUT.stderr" || actual=$?
    [[ "$actual" == "$expected" ]] || return 1
    jq -e '.kind == "acfs.credential_status" and .read_only == true and
      .safety.provider_validation_performed == false and (.services | length) == 7 and
      all(.services[]; .authentication == "unverified")' "$CREDENTIAL_REPORT_OUTPUT" >/dev/null
}

test_credential_report_optional_missing_is_passive() {
    credential_report_setup credential-missing
    if credential_report_run 0 &&
        jq -e '.status == "pass" and all(.services[]; .state == "missing" and .requirement == "optional")' "$CREDENTIAL_REPORT_OUTPUT" >/dev/null &&
        [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
        harness_pass "offline credential report keeps optional missing services distinct from auth"
    else harness_fail "offline credential report keeps optional missing services distinct from auth"; fi
}

test_credential_report_environment_and_placeholder_states() {
    credential_report_setup credential-env
    mkdir -p "$PROTOCOL_HOME/.config/vercel"
    printf '%s\n' '{"token":"fixture-cached-vercel-secret"}' > "$PROTOCOL_HOME/.config/vercel/auth.json"
    cp "$PROTOCOL_HOME/.config/vercel/auth.json" "$PROTOCOL_HOME/vercel.before"
    if credential_report_run 0 ANTHROPIC_API_KEY=fixture-env-claude-secret VERCEL_TOKEN=your_vercel_token &&
        jq -e '(.services[] | select(.service == "claude") | .state == "shell_configured" and .source == "environment") and
          (.services[] | select(.service == "vercel") | .state == "placeholder" and .source == "environment")' "$CREDENTIAL_REPORT_OUTPUT" >/dev/null &&
        ! grep -Fq fixture- "$CREDENTIAL_REPORT_OUTPUT" &&
        cmp -s "$PROTOCOL_HOME/.config/vercel/auth.json" "$PROTOCOL_HOME/vercel.before"; then
        harness_pass "environment provenance and placeholder shadowing remain redacted"
    else harness_fail "environment provenance and placeholder shadowing remain redacted"; fi
}

test_credential_report_cached_files_and_bad_formats() {
    credential_report_setup credential-files
    mkdir -p "$PROTOCOL_HOME/.codex" "$PROTOCOL_HOME/.supabase" "$PROTOCOL_HOME/.config/.wrangler/config" "$PROTOCOL_HOME/.claude"
    printf '%s\n' '{"tokens":{"access_token":"fixture-codex-cached-secret"}}' > "$PROTOCOL_HOME/.codex/auth.json"
    printf 'fixture-supabase-cached-secret\n' > "$PROTOCOL_HOME/.supabase/access-token"
    printf 'oauth_token = "fixture-wrangler-cached-secret"\n' > "$PROTOCOL_HOME/.config/.wrangler/config/default.toml"
    printf 'invalid-json fixture-private-claude-secret\n' > "$PROTOCOL_HOME/.claude/.credentials.json"
    if credential_report_run 0 &&
        jq -e '(.services[] | select(.service == "codex") | .state == "file_configured") and
          (.services[] | select(.service == "supabase") | .state == "file_configured") and
          (.services[] | select(.service == "claude") | .state == "unknown") and
          (.services[] | select(.service == "wrangler") | .state == "expired")' "$CREDENTIAL_REPORT_OUTPUT" >/dev/null &&
        ! grep -Fq fixture- "$CREDENTIAL_REPORT_OUTPUT" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
        harness_pass "cached credential metadata distinguishes candidates from unreadable formats"
    else harness_fail "cached credential metadata distinguishes candidates from unreadable formats"; fi
}

test_credential_report_requirement_flags_and_nonmutation() {
    credential_report_setup credential-required
    local output="$PROTOCOL_HOME/required.json" actual=0
    env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
        TARGET_USER="$(id -un)" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
        bash "$SERVICES_SETUP_SH" --credential-status --require vercel --require vercel > "$output" 2> "$output.stderr" || actual=$?
    if [[ "$actual" == 1 ]] && jq -e '.status == "warn" and .summary.required_unmet == 1 and
        (.services[] | select(.service == "vercel") | .requirement == "required" and .state == "missing")' "$output" >/dev/null; then
        harness_pass "explicit requirements warn once without configuring a service"
    else harness_fail "explicit requirements warn once without configuring a service"; fi
    local flags=""
    for flags in '--credential-status --yes' '--yes --credential-status' '--credential-status --install-claude-guard' '--require vercel' '--credential-status --require invalid' '--credential-status --unknown'; do
        actual=0
        local -a args=()
        read -r -a args <<< "$flags"
        bash "$SERVICES_SETUP_SH" "${args[@]}" > "$PROTOCOL_HOME/rejected.stdout" 2> "$PROTOCOL_HOME/rejected.stderr" || actual=$?
        if [[ "$actual" != 2 || -s "$PROTOCOL_HOME/rejected.stdout" ]]; then
            harness_fail "credential metadata flags reject setup and invalid requirements"
            return
        fi
    done
    harness_pass "credential metadata flags reject setup and invalid requirements"
}

test_credential_report_required_presence_is_not_authentication() {
    credential_report_setup credential-satisfied
    local output="$PROTOCOL_HOME/required.json" actual=0
    env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
        VERCEL_TOKEN=fixture-required-vercel-secret TARGET_USER="$(id -un)" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" \
        bash "$SERVICES_SETUP_SH" --credential-status --require vercel > "$output" 2> "$output.stderr" || actual=$?
    if [[ "$actual" == 0 ]] && jq -e '.summary.required_unmet == 0 and
        (.services[] | select(.service == "vercel") | .requirement == "required" and .state == "shell_configured" and .authentication == "unverified")' "$output" >/dev/null &&
        ! grep -Fq fixture-required-vercel-secret "$output" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
        harness_pass "required stored candidate passes without claiming verified authentication"
    else harness_fail "required stored candidate passes without claiming verified authentication"; fi
}

test_credential_report_expression_errors_remain_unknown() {
    credential_report_setup credential-shape
    mkdir -p "$PROTOCOL_HOME/.codex"
    printf '%s\n' '{"tokens":"fixture-invalid-token-object"}' > "$PROTOCOL_HOME/.codex/auth.json"
    cp "$PROTOCOL_HOME/.codex/auth.json" "$PROTOCOL_HOME/codex.before"
    if credential_report_run 0 && jq -e '(.services[] | select(.service == "codex") | .state == "unknown" and .source == "file")' "$CREDENTIAL_REPORT_OUTPUT" >/dev/null &&
        ! grep -Fq fixture-invalid-token-object "$CREDENTIAL_REPORT_OUTPUT" &&
        cmp -s "$PROTOCOL_HOME/.codex/auth.json" "$PROTOCOL_HOME/codex.before"; then
        harness_pass "JSON extraction errors stay unknown and preserve credential files"
    else harness_fail "JSON extraction errors stay unknown and preserve credential files"; fi
}

test_credential_report_tracing_does_not_expose_values() {
    credential_report_setup credential-trace
    local output="$PROTOCOL_HOME/trace.json" actual=0
    env -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
        ANTHROPIC_API_KEY=fixture-traced-private-secret TARGET_USER="$(id -un)" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" \
        bash -x "$SERVICES_SETUP_SH" --credential-status > "$output" 2> "$output.stderr" || actual=$?
    if [[ "$actual" == 0 ]] && jq -e '.kind == "acfs.credential_status"' "$output" >/dev/null &&
        ! grep -Fq fixture-traced-private-secret "$output" "$output.stderr" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
        harness_pass "credential collection prevents value leaks under shell tracing"
    else harness_fail "credential collection prevents value leaks under shell tracing"; fi
}

test_credential_report_oversized_files_are_bounded() {
    local fill=""
    for fill in x newline; do
        credential_report_setup "credential-large-$fill"
        mkdir -p "$PROTOCOL_HOME/.supabase"
        python3 - "$PROTOCOL_HOME/.supabase/access-token" "$fill" <<'PY'
from pathlib import Path
import sys
with Path(sys.argv[1]).open("xb") as output:
    output.write((b"\n" if sys.argv[2] == "newline" else b"x") * 1048577)
PY
        if credential_report_run 0 && jq -e '(.services[] | select(.service == "supabase") | .state == "unknown")' "$CREDENTIAL_REPORT_OUTPUT" >/dev/null &&
            [[ "$(wc -c < "$PROTOCOL_HOME/.supabase/access-token" | tr -d ' ')" == 1048577 ]]; then
            harness_pass "oversized $fill credential snapshots stay bounded and unmodified"
        else harness_fail "oversized $fill credential snapshots stay bounded and unmodified"; fi
    done
}

credential_support_setup() {
    credential_report_setup "$1"
    # The source checkout is a custom runtime location. Give support a real
    # target-owned canonical checkpoint without narrowing the legacy scope.
    jq -n --arg user "$(id -un)" --arg home "$PROTOCOL_HOME" \
        '{target_user:$user,target_home:$home,mode:"safe"}' > "$PROTOCOL_HOME/.acfs/state.json"
}

credential_support_run() {
    local expected="$1" acfs_home="${2:-$REPO_ROOT}" actual=0
    shift 2
    CREDENTIAL_SUPPORT_BUNDLE="$PROTOCOL_HOME/bundle"
    mkdir -p "$CREDENTIAL_SUPPORT_BUNDLE"
    env -u ACFS_STATE_FILE -u CODEX_HOME -u ANTIGRAVITY_HOME -u ACFS_ANTIGRAVITY_VAULT_REF \
        -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY \
        -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
        TARGET_USER="$(id -un)" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$acfs_home" \
        ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" "$@" \
        bash -c '
            source "$1"
            SUPPORT_TARGET_USER="$2"; SUPPORT_TARGET_HOME="$3"; _SUPPORT_ACFS_HOME="$4"
            case "${FIXTURE_CONTROL:-}" in
                context) SUPPORT_TARGET_HOME="$3/unresolved-home" ;;
                dependency) support_system_binary_path() { return 1; } ;;
                trace) set -x ;;
            esac
            [[ "${FIXTURE_NO_REDACT:-false}" != true ]] || REDACT=false
            BUNDLE_FILES=()
            result=0
            capture_credential_status_json "$5" || result=$?
            record_bundle_file credential_status.json
            write_manifest "$5"
            write_support_report_index "$5"
            exit "$result"
        ' _ "$SUPPORT_SH" "$(id -un)" "$PROTOCOL_HOME" "$acfs_home" "$CREDENTIAL_SUPPORT_BUNDLE" \
        > "$PROTOCOL_HOME/capture.stdout" 2> "$PROTOCOL_HOME/capture.stderr" || actual=$?
    [[ "$actual" == "$expected" ]]
}

test_credential_support_preserves_states_without_values() {
    credential_support_setup credential-support-real
    mkdir -p "$PROTOCOL_HOME/.codex" "$PROTOCOL_HOME/.gemini/antigravity-cli"
    printf '%s\n' '{"tokens":{"access_token":"fixture-support-codex-secret"}}' > "$PROTOCOL_HOME/.codex/auth.json"
    printf 'fixture-support-antigravity-secret\n' > "$PROTOCOL_HOME/.gemini/antigravity-cli/antigravity-oauth-token"
    cp "$PROTOCOL_HOME/.codex/auth.json" "$PROTOCOL_HOME/auth.before"
    if credential_report_run 0 VERCEL_TOKEN=your_vercel_token ANTHROPIC_API_KEY=fixture-support-env-secret &&
        credential_support_run 0 "$REPO_ROOT" VERCEL_TOKEN=your_vercel_token ANTHROPIC_API_KEY=fixture-support-env-secret \
            FIXTURE_CONTROL=trace FIXTURE_NO_REDACT=true &&
        jq -e --slurpfile direct "$CREDENTIAL_REPORT_OUTPUT" '.services == $direct[0].services and
            .read_only == true and .capture.status == "pass" and .safety.provider_validation_performed == false' \
            "$CREDENTIAL_SUPPORT_BUNDLE/credential_status.json" >/dev/null &&
        jq -e '.files | index("credential_status.json") != null' "$CREDENTIAL_SUPPORT_BUNDLE/manifest.json" >/dev/null &&
        jq -e '.diagnostics.credential_status | .included == true and .source_status == "pass" and
            .paths_redacted == true and .raw_paths_collected == false' "$CREDENTIAL_SUPPORT_BUNDLE/manifest.json" >/dev/null &&
        grep -Fq '[credential_status.json](credential_status.json)' "$CREDENTIAL_SUPPORT_BUNDLE/support-report.md" &&
        ! grep -RFq fixture-support- "$CREDENTIAL_SUPPORT_BUNDLE" &&
        ! grep -Fq fixture-support- "$PROTOCOL_HOME/capture.stderr" &&
        ! grep -RFq "$PROTOCOL_HOME" "$CREDENTIAL_SUPPORT_BUNDLE" &&
        [[ ! -e "$PROTOCOL_HOME/tool-called" ]] && cmp -s "$PROTOCOL_HOME/auth.before" "$PROTOCOL_HOME/.codex/auth.json"; then
        harness_pass "support exports reuse actual credential metadata, with values/paths absent and authentication unverified"
    else harness_fail "support exports reuse actual credential metadata, with values/paths absent and authentication unverified"; fi
}

test_credential_support_context_and_dependency_controls() {
    local mode=""
    for mode in context dependency; do
        credential_support_setup "credential-support-$mode"
        if credential_support_run 1 "$REPO_ROOT" FIXTURE_CONTROL="$mode" &&
            jq -e '.status == "warn" and .capture.status == "warn" and .services == null' \
                "$CREDENTIAL_SUPPORT_BUNDLE/credential_status.json" >/dev/null &&
            ! grep -RFq "$PROTOCOL_HOME" "$CREDENTIAL_SUPPORT_BUNDLE" &&
            [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
            harness_pass "credential support $mode failure avoids fallback credential inspection"
        else harness_fail "credential support $mode failure avoids fallback credential inspection"; fi
    done
}

credential_support_override_reporter() {
    mkdir -p "$PROTOCOL_HOME/installed/scripts"
    {
        printf '#!/usr/bin/env bash\nsource %q\n' "$SERVICES_SETUP_SH"
        cat <<'EOF'
services_setup_credential_status_json() {
[[ -z "${FIXTURE_REPORTER_MARKER:-}" ]] || printf '%s\n' called >> "$FIXTURE_REPORTER_MARKER"
case "$FIXTURE_MODE" in
    extra) jq --arg secret fixture-support-private-secret '.extra=$secret | .services[0].token=$secret' "$FIXTURE_REPORT" ;;
    invalid) jq '.services[0].state="fixture-support-private-secret"' "$FIXTURE_REPORT" ;;
    duplicate) cat "$FIXTURE_REPORT" "$FIXTURE_REPORT" ;;
    failed) printf 'fixture-support-private-secret\n' >&2; cat "$FIXTURE_REPORT"; exit 2 ;;
    timeout) sleep 3; cat "$FIXTURE_REPORT" ;;
    missing-service) jq '.services |= map(select(.service == "codex"))' "$FIXTURE_REPORT" ;;
    duplicate-service) jq '[.services[] | select(.service == "codex")] as $codex | .services=[$codex[0],$codex[0]]' "$FIXTURE_REPORT" ;;
    empty-report) jq '.services=[]' "$FIXTURE_REPORT" ;;
    unexpected-service|unexpected-empty|invalid-selection) cat "$FIXTURE_REPORT" ;;
esac
}
EOF
    } > "$PROTOCOL_HOME/installed/scripts/services-setup.sh"
}

test_credential_support_schema_and_failure_controls() {
    local mode="" expected=1
    for mode in extra invalid duplicate failed timeout; do
        credential_support_setup "credential-support-$mode"
        credential_report_run 0 || { harness_fail "prepare $mode credential source"; continue; }
        credential_support_override_reporter
        expected=1
        [[ "$mode" != extra ]] || expected=0
        if credential_support_run "$expected" "$PROTOCOL_HOME/installed" FIXTURE_MODE="$mode" \
            FIXTURE_REPORT="$CREDENTIAL_REPORT_OUTPUT" SUPPORT_BUNDLE_CREDENTIAL_STATUS_TIMEOUT=1 &&
            jq -e --arg mode "$mode" 'if $mode == "extra" then .capture.status == "pass" and .extra == null and
                all(.services[]; .token == null) else .status == "warn" and .capture.status == "warn" and
                .services == null end' "$CREDENTIAL_SUPPORT_BUNDLE/credential_status.json" >/dev/null &&
            ! grep -RFq fixture-support-private-secret "$CREDENTIAL_SUPPORT_BUNDLE" &&
            ! grep -Fq fixture-support-private-secret "$PROTOCOL_HOME/capture.stderr" &&
            [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
            harness_pass "credential support $mode capture retains only trustworthy metadata"
        else harness_fail "credential support $mode capture retains only trustworthy metadata"; fi
    done
}

test_credential_support_accepts_exact_saved_scope() {
    local scope="" modules="" expected_services=""
    for scope in partial empty; do
        credential_support_setup "credential-support-scope-$scope"
        modules='["agents.codex","cloud.wrangler"]'
        expected_services='["codex","wrangler"]'
        if [[ "$scope" == empty ]]; then
            modules='["acfs.update"]'
            expected_services='[]'
        fi
        jq -n --arg user "$(id -un)" --arg home "$PROTOCOL_HOME" --argjson modules "$modules" \
            '{target_user:$user,target_home:$home,mode:"safe",module_selection:{schema_version:1,selected_modules:$modules}}' \
            > "$PROTOCOL_HOME/.acfs/state.json"
        mkdir -p "$PROTOCOL_HOME/.codex" "$PROTOCOL_HOME/.supabase"
        printf '%s\n' '{"tokens":{"access_token":"fixture-support-scope-codex-secret"}}' > "$PROTOCOL_HOME/.codex/auth.json"
        printf 'fixture-support-scope-omitted-secret\n' > "$PROTOCOL_HOME/.supabase/access-token"
        cp "$PROTOCOL_HOME/.acfs/state.json" "$PROTOCOL_HOME/state.before"
        cp "$PROTOCOL_HOME/.codex/auth.json" "$PROTOCOL_HOME/auth.before"
        cp "$PROTOCOL_HOME/.supabase/access-token" "$PROTOCOL_HOME/omitted.before"
        if credential_support_run 0 "$REPO_ROOT" FIXTURE_CONTROL=trace FIXTURE_NO_REDACT=true &&
            jq -e --argjson expected "$expected_services" '.capture.status == "pass" and .read_only == true and
                ([.services[].service] | sort) == $expected and all(.services[]; .authentication == "unverified")' \
                "$CREDENTIAL_SUPPORT_BUNDLE/credential_status.json" >/dev/null &&
            jq -e '.diagnostics.credential_status | .included == true and .source_status == "pass"' \
                "$CREDENTIAL_SUPPORT_BUNDLE/manifest.json" >/dev/null &&
            cmp -s "$PROTOCOL_HOME/state.before" "$PROTOCOL_HOME/.acfs/state.json" &&
            cmp -s "$PROTOCOL_HOME/auth.before" "$PROTOCOL_HOME/.codex/auth.json" &&
            cmp -s "$PROTOCOL_HOME/omitted.before" "$PROTOCOL_HOME/.supabase/access-token" &&
            ! grep -RFq fixture-support-scope- "$CREDENTIAL_SUPPORT_BUNDLE" &&
            ! grep -Fq fixture-support-scope- "$PROTOCOL_HOME/capture.stderr" &&
            ! grep -RFq "$PROTOCOL_HOME" "$CREDENTIAL_SUPPORT_BUNDLE" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
            harness_pass "support accepts the exact $scope saved credential scope without mutations, secrets or provider calls"
        else harness_fail "support accepts the exact $scope saved credential scope without mutations, secrets or provider calls"; fi
    done
}

test_credential_support_rejects_scope_mismatches_before_export() {
    local mode="" modules="" reason="" reporter_called=""
    for mode in missing-service unexpected-service duplicate-service empty-report unexpected-empty invalid-selection; do
        credential_support_setup "credential-support-$mode"
        credential_report_run 0 || { harness_fail "prepare $mode credential source"; continue; }
        credential_support_override_reporter
        modules='["agents.codex","cloud.wrangler"]'
        reason="credential report schema invalid"
        reporter_called=called
        if [[ "$mode" == unexpected-empty ]]; then
            modules='["acfs.update"]'
        elif [[ "$mode" == invalid-selection ]]; then
            modules='[]'
            reason="credential report failed or timed out"
            reporter_called=""
        fi
        jq -n --arg user "$(id -un)" --arg home "$PROTOCOL_HOME" --argjson modules "$modules" \
            '{target_user:$user,target_home:$home,mode:"safe",module_selection:{schema_version:1,selected_modules:$modules}}' \
            > "$PROTOCOL_HOME/.acfs/state.json"
        cp "$PROTOCOL_HOME/.acfs/state.json" "$PROTOCOL_HOME/state.before"
        : > "$PROTOCOL_HOME/reporter-called"
        if credential_support_run 1 "$PROTOCOL_HOME/installed" FIXTURE_MODE="$mode" \
            FIXTURE_REPORT="$CREDENTIAL_REPORT_OUTPUT" FIXTURE_REPORTER_MARKER="$PROTOCOL_HOME/reporter-called" &&
            jq -e --arg reason "$reason" '.status == "warn" and .capture.status == "warn" and
                .capture.reason == $reason and .services == null' "$CREDENTIAL_SUPPORT_BUNDLE/credential_status.json" >/dev/null &&
            [[ "$(cat "$PROTOCOL_HOME/reporter-called")" == "$reporter_called" ]] &&
            cmp -s "$PROTOCOL_HOME/state.before" "$PROTOCOL_HOME/.acfs/state.json" &&
            ! grep -RFq "$PROTOCOL_HOME" "$CREDENTIAL_SUPPORT_BUNDLE" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
            harness_pass "support rejects $mode using independent saved scope before exporting credential metadata"
        else harness_fail "support rejects $mode using independent saved scope before exporting credential metadata"; fi
    done
}

test_credential_support_is_collected_by_real_bundle_cli() {
    credential_report_setup credential-support-cli
    mkdir -p "$PROTOCOL_HOME/.supabase"
    jq -n --arg user "$(id -un)" --arg home "$PROTOCOL_HOME" \
        '{target_user:$user,target_home:$home,mode:"safe",completed_phases:[]}' > "$PROTOCOL_HOME/.acfs/state.json"
    printf 'fixture-support-cli-secret\n' > "$PROTOCOL_HOME/.supabase/access-token"
    local archive="" bundle=""
    if archive="$(env -u TARGET_USER -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY \
        -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
        HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$REPO_ROOT" \
        ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
        SUPPORT_BUNDLE_DOCTOR_TIMEOUT=1 SUPPORT_BUNDLE_SWARM_STATUS_TIMEOUT=1 \
        SUPPORT_BUNDLE_SWARM_TIMELINE_TIMEOUT=1 SUPPORT_BUNDLE_PROVENANCE_TIMEOUT=1 \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" \
        bash "$SUPPORT_SH" --output "$PROTOCOL_HOME/full-bundle" 2> "$PROTOCOL_HOME/full-bundle.stderr")"; then
        bundle="${archive%.tar.gz}"
        if [[ -f "$archive" ]] && jq -e '(.services[] | select(.service == "supabase") |
            .state == "file_configured" and .authentication == "unverified")' "$bundle/credential_status.json" >/dev/null &&
            jq -e '.diagnostics.credential_status.included == true and
                (.files | index("credential_status.json") != null)' "$bundle/manifest.json" >/dev/null &&
            grep -Fq '[credential_status.json](credential_status.json)' "$bundle/support-report.md" &&
            ! grep -RFq fixture-support-cli-secret "$bundle"; then
            harness_pass "real support-bundle CLI collects and indexes passive credential metadata"
            return
        fi
    fi
    harness_fail "real support-bundle CLI collects and indexes passive credential metadata"
}

credential_doctor_setup() {
    credential_report_setup "$1"
    local fixture_user="${2:-}"
    [[ -n "$fixture_user" ]] || fixture_user="$(id -un)"
    mkdir -p "$PROTOCOL_HOME/.acfs/bin" "$PROTOCOL_HOME/.acfs/scripts/lib" "$PROTOCOL_HOME/.acfs/scripts/generated"
    cp "$SERVICES_SETUP_SH" "$PROTOCOL_HOME/.acfs/scripts/services-setup.sh"
    cp "$REPO_ROOT/scripts/lib/logging.sh" "$REPO_ROOT/scripts/lib/gum_ui.sh" "$REPO_ROOT/scripts/lib/state.sh" "$PROTOCOL_HOME/.acfs/scripts/lib/"
    cp "$REPO_ROOT/scripts/generated/manifest_index.sh" "$PROTOCOL_HOME/.acfs/scripts/generated/"
    cp "$DOCTOR_SH" "$PROTOCOL_HOME/.acfs/bin/acfs"
    # Existing doctor tests source its real definitions without the final main.
    sed '$d' "$DOCTOR_SH" > "$PROTOCOL_HOME/.acfs/scripts/lib/sourceable-doctor.sh"
    jq -n --arg user "$fixture_user" --arg home "$PROTOCOL_HOME" \
        '{target_user:$user,target_home:$home,bin_dir:($home+"/.local/bin"),mode:"safe"}' \
        > "$PROTOCOL_HOME/.acfs/state.json"
}

credential_doctor_run() {
    DOCTOR_CREDENTIAL_OUTPUT="$PROTOCOL_HOME/doctor-credentials.json"
    env -u TARGET_USER -u CODEX_HOME -u ANTIGRAVITY_HOME -u ACFS_ANTIGRAVITY_VAULT_REF -u XDG_CONFIG_HOME -u XDG_DATA_HOME \
        -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY \
        -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
        HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
        ACFS_STATE_FILE="$PROTOCOL_HOME/.acfs/state.json" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" "$@" \
        bash -c '
            source "$1"
            TARGET_HOME="$2"; TARGET_USER="$3"
            JSON_MODE=true; PASS_COUNT=0; WARN_COUNT=0; FAIL_COUNT=0; SKIP_COUNT=0; JSON_CHECKS=()
            case "${FIXTURE_CONTROL:-}" in
                context) TARGET_HOME="$2/missing-home" ;;
                dependency) _acfs_doctor_system_binary_path() { return 1; } ;;
                scoped)
                    source "$ACFS_HOME/scripts/lib/state.sh"
                    state_load_module_selection "$ACFS_STATE_FILE" || exit 1
                    ;;
                trace) set -x ;;
            esac
            check_credential_sources
            print_json
        ' _ "$PROTOCOL_HOME/.acfs/scripts/lib/sourceable-doctor.sh" "$PROTOCOL_HOME" "$(id -un)" \
        > "$DOCTOR_CREDENTIAL_OUTPUT" 2> "$DOCTOR_CREDENTIAL_OUTPUT.stderr"
}

test_credential_doctor_matches_canonical_source_states() {
    credential_doctor_setup credential-doctor-states
    mkdir -p "$PROTOCOL_HOME/.codex" "$PROTOCOL_HOME/.supabase" "$PROTOCOL_HOME/.config/.wrangler/config"
    printf '{invalid fixture-doctor-private-codex\n' > "$PROTOCOL_HOME/.codex/auth.json"
    printf 'fixture-doctor-private-supabase\n' > "$PROTOCOL_HOME/.supabase/access-token"
    printf 'oauth_token="fixture-doctor-private-wrangler"\n' > "$PROTOCOL_HOME/.config/.wrangler/config/default.toml"
    cp "$PROTOCOL_HOME/.supabase/access-token" "$PROTOCOL_HOME/token.before"
    if credential_report_run 0 ANTHROPIC_API_KEY=fixture-doctor-private-env VERCEL_TOKEN=your_vercel_token &&
        credential_doctor_run ANTHROPIC_API_KEY=fixture-doctor-private-env VERCEL_TOKEN=your_vercel_token FIXTURE_CONTROL=trace &&
        jq -e --slurpfile canonical "$CREDENTIAL_REPORT_OUTPUT" '
            .summary == {pass:2,skip:2,warn:3,fail:0} and (.checks | length) == 7 and
            all(.checks[]; . as $check | ($canonical[0].services[] | select($check.id == ("credential.source."+.service))) as $source |
                $check.details == ("state="+$source.state+"; source="+$source.source+"; requirement=optional; authentication=unverified; remediation="+$source.remediation)) and
            (.checks[] | select(.id == "credential.source.gemini") | .status == "skip") and
            (.checks[] | select(.id == "credential.source.vercel") | .status == "warn")
        ' "$DOCTOR_CREDENTIAL_OUTPUT" >/dev/null &&
        ! grep -Fq fixture-doctor-private- "$DOCTOR_CREDENTIAL_OUTPUT" &&
        ! grep -Fq fixture-doctor-private- "$DOCTOR_CREDENTIAL_OUTPUT.stderr" &&
        [[ ! -e "$PROTOCOL_HOME/tool-called" ]] &&
        cmp -s "$PROTOCOL_HOME/token.before" "$PROTOCOL_HOME/.supabase/access-token"; then
        harness_pass "doctor reuses canonical storage states/remediation, optional skips and unverified authentication without values or probes"
    else harness_fail "doctor reuses canonical storage states/remediation, optional skips and unverified authentication without values or probes"; fi
}

test_credential_doctor_limits_probes_to_saved_scope() {
    local module="" expected_probes=""
    for module in agents.codex agents.antigravity acfs.update; do
        credential_doctor_setup "credential-doctor-scope-$module"
        jq -n --arg id "$module" \
            '{module_selection:{schema_version:1,selected_modules:[$id]}}' \
            > "$PROTOCOL_HOME/.acfs/state.json"
        # Observe actual file probes in the child collector. Filtering only
        # its JSON output would still open the omitted providers' stores.
        cat >> "$PROTOCOL_HOME/.acfs/scripts/services-setup.sh" <<'EOF'
services_setup_credential_file_state() {
    printf '%s\n' "$1" >> "$TARGET_HOME/credential-probes"
    printf 'unknown\n'
}
EOF
        : > "$PROTOCOL_HOME/credential-probes"
        expected_probes=""
        [[ "$module" != agents.codex ]] || expected_probes="$PROTOCOL_HOME/.codex/auth.json"
        [[ "$module" != agents.antigravity ]] || expected_probes="$PROTOCOL_HOME/.gemini/antigravity-cli/antigravity-oauth-token"
        if credential_doctor_run FIXTURE_CONTROL=scoped CODEX_HOME="$PROTOCOL_HOME/.codex" &&
            [[ "$(cat "$PROTOCOL_HOME/credential-probes")" == "$expected_probes" ]] &&
            jq -e --arg id "$module" '
                (.checks | length) == 7 and
                all(.checks[]; if (.id == ("credential.source." + ($id | sub("^agents\\."; ""))))
                    then .status == "warn" and (.details | contains("state=unknown"))
                    else .status == "skip" and (.details | contains("not selected")) end)
            ' "$DOCTOR_CREDENTIAL_OUTPUT" >/dev/null; then
            harness_pass "doctor limits credential reads and findings to $module"
        else harness_fail "doctor limits credential reads and findings to $module"; fi
    done
}

test_credential_doctor_capture_controls() {
    local mode=""
    for mode in context dependency extra invalid duplicate failed timeout; do
        credential_doctor_setup "credential-doctor-$mode"
        credential_report_run 0 || { harness_fail "prepare $mode doctor report"; continue; }
        if [[ "$mode" != context && "$mode" != dependency ]]; then
            cat > "$PROTOCOL_HOME/.acfs/scripts/services-setup.sh" <<'EOF'
#!/usr/bin/env bash
services_setup_credential_status_json() {
    case "$FIXTURE_MODE" in
        extra) jq --arg secret fixture-doctor-private-value '.extra=$secret | .services[0].token=$secret' "$FIXTURE_REPORT" ;;
        invalid) jq '.services[0].remediation="fixture-doctor-private-value"' "$FIXTURE_REPORT" ;;
        duplicate) cat "$FIXTURE_REPORT" "$FIXTURE_REPORT" ;;
        failed) printf 'fixture-doctor-private-value\n' >&2; cat "$FIXTURE_REPORT"; return 2 ;;
        timeout) sleep 3; cat "$FIXTURE_REPORT" ;;
    esac
}
EOF
        fi
        if credential_doctor_run FIXTURE_CONTROL="$mode" FIXTURE_MODE="$mode" \
            FIXTURE_REPORT="$CREDENTIAL_REPORT_OUTPUT" ACFS_DOCTOR_CREDENTIAL_TIMEOUT=1 &&
            jq -e --arg mode "$mode" 'if $mode == "extra" then .summary.skip == 7 and (.checks|length)==7
                else .summary.warn == 1 and (.checks|length)==1 and .checks[0].id == "credential.sources" and
                    (.checks[0].details | contains("authentication=unverified")) end' "$DOCTOR_CREDENTIAL_OUTPUT" >/dev/null &&
            ! grep -Fq fixture-doctor-private-value "$DOCTOR_CREDENTIAL_OUTPUT" &&
            ! grep -Fq fixture-doctor-private-value "$DOCTOR_CREDENTIAL_OUTPUT.stderr" &&
            [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
            harness_pass "doctor credential $mode control preserves warning/privacy semantics"
        else harness_fail "doctor credential $mode control preserves warning/privacy semantics"; fi
    done
}

test_credential_doctor_is_in_normal_cli_reports() {
    local mode="" actual=0 output=""
    for mode in json human; do
        # A real account resolves to its passwd home. Keep these complete CLI
        # runs on the synthetic owner whose saved home is this isolated fixture.
        credential_doctor_setup "credential-doctor-cli-$mode" acfs_credential_fixture
        output="$PROTOCOL_HOME/doctor-$mode.output"
        actual=0
        local -a args=(doctor)
        [[ "$mode" != json ]] || args+=(--json)
        env -u TARGET_USER -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY \
            -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
            HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
            ACFS_STATE_FILE="$PROTOCOL_HOME/.acfs/state.json" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
            ACFS_DOCTOR_CI=true VERCEL_TOKEN=your_vercel_token ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" \
            bash "$PROTOCOL_HOME/.acfs/bin/acfs" "${args[@]}" > "$output" 2> "$output.stderr" || actual=$?
        # This incomplete synthetic install may fail other doctor checks. These
        # assertions qualify credential collection, not installation health.
        if [[ "$actual" == 0 || "$actual" == 1 ]] && ! grep -Fq fixture-doctor-private- "$output"; then
            if [[ "$mode" == json ]] && jq -e '[.checks[] | select(.id | startswith("credential.source."))] |
                length == 7 and any(.[]; .id == "credential.source.vercel" and .status == "warn" and
                    (.details | contains("state=placeholder; source=environment; requirement=optional; authentication=unverified")))' "$output" >/dev/null; then
                harness_pass "normal doctor JSON CLI includes credential-source checks"
                continue
            elif [[ "$mode" == human ]] && grep -Fq 'vercel credential source: placeholder' "$output" &&
                grep -Fq 'authentication unverified' "$output"; then
                harness_pass "normal doctor human CLI includes credential-source states and remediation"
                continue
            fi
        fi
        harness_fail "normal doctor $mode CLI includes credential-source checks"
    done
}

run_credential_doctor_tests() {
    test_credential_doctor_matches_canonical_source_states
    test_credential_doctor_limits_probes_to_saved_scope
    test_credential_doctor_capture_controls
    test_credential_doctor_is_in_normal_cli_reports
    test_doctor_manifest_preserves_caller_options_and_path
}

test_doctor_manifest_preserves_caller_options_and_path() {
    local profile="" output=""
    for profile in on off; do
        credential_doctor_setup "credential-doctor-options-$profile"
        mkdir -p "$PROTOCOL_HOME/.acfs/scripts/generated"
        cat > "$PROTOCOL_HOME/.acfs/scripts/generated/doctor_checks.sh" <<'EOF'
#!/usr/bin/env bash
if [[ "$FIXTURE_PROFILE" == on ]]; then
    set +e +u +C
    set +o pipefail
else
    set -e -u -C -o pipefail
fi
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
declare -a MANIFEST_CHECKS=(fixture.keep)
EOF
        output="$(env -u TARGET_USER HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
            ACFS_STATE_FILE="$PROTOCOL_HOME/.acfs/state.json" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
            PATH="$PROTOCOL_HOME/.local/bin:/usr/bin:/bin" FIXTURE_PROFILE="$profile" bash -c '
                if [[ "$FIXTURE_PROFILE" == on ]]; then set -e -u -C -o pipefail; else set +e +u +C; set +o pipefail; fi
                sourceable="$1"
                set -- "keep first" "literal ; \$(false)"
                source "$sourceable"
                e=off; u=off; c=off; p=off
                [[ $- != *e* ]] || e=on
                [[ $- != *u* ]] || u=on
                [[ $- != *C* ]] || c=on
                if shopt -qo pipefail; then p=on; fi
                printf "%s|%s|%s|%s|%s|%s|%s|%s\n" "$e" "$u" "$c" "$p" "$1" "$2" "$MANIFEST_CHECKS_LOADED" "${MANIFEST_CHECKS[0]}"
                [[ "$PATH" == *"/.local/bin:"* ]]
            ' _ "$PROTOCOL_HOME/.acfs/scripts/lib/sourceable-doctor.sh" 2> "$PROTOCOL_HOME/options.stderr")"
        if [[ "$output" == "$profile|$profile|$profile|$profile|keep first|literal ; \$(false)|true|fixture.keep" ]]; then
            harness_pass "doctor preserves $profile caller options, positional args, PATH and global manifest arrays"
        else harness_fail "doctor preserves $profile caller options, positional args, PATH and global manifest arrays" "$output"; fi
    done
}

run_credential_report_tests() {
    test_credential_report_optional_missing_is_passive
    test_credential_report_environment_and_placeholder_states
    test_credential_report_cached_files_and_bad_formats
    test_credential_report_requirement_flags_and_nonmutation
    test_credential_report_required_presence_is_not_authentication
    test_credential_report_expression_errors_remain_unknown
    test_credential_report_tracing_does_not_expose_values
    test_credential_report_oversized_files_are_bounded
}

credential_antigravity_run() {
    local expected="$1" actual=0
    shift
    CREDENTIAL_REPORT_OUTPUT="$PROTOCOL_HOME/antigravity.json"
    env -u ANTIGRAVITY_HOME -u ACFS_ANTIGRAVITY_VAULT_REF \
        -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY \
        -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
        TARGET_USER="$(id -un)" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" \
        "$@" bash -x "$SERVICES_SETUP_SH" --credential-status --require antigravity \
        > "$CREDENTIAL_REPORT_OUTPUT" 2> "$CREDENTIAL_REPORT_OUTPUT.stderr" || actual=$?
    [[ "$actual" == "$expected" ]] || return 1
    jq -e '.kind == "acfs.credential_status" and .read_only == true and
        (.services | length) == 7 and .safety.files_mutated == false and
        .safety.provider_validation_performed == false and
        any(.services[]; .service == "antigravity" and .requirement == "required" and
            .authentication == "unverified")' "$CREDENTIAL_REPORT_OUTPUT" >/dev/null
}

test_credential_antigravity_plaintext_states_and_gemini_separation() {
    local scenario="" state="" source="" expected=1
    for scenario in missing empty placeholder valid legacy-gemini; do
        credential_report_setup "credential-antigravity-$scenario"
        local token="$PROTOCOL_HOME/.gemini/antigravity-cli/antigravity-oauth-token"
        mkdir -p "$(dirname "$token")"
        state=missing; source=none; expected=1
        case "$scenario" in
            empty) : > "$token" ;;
            placeholder) printf 'your-token-here\n' > "$token"; state=placeholder; source="file" ;;
            valid) printf 'fixture-antigravity-private-token\n' > "$token"; state=file_configured; source="file"; expected=0 ;;
            legacy-gemini)
                printf '%s\n' '{"access_token":"fixture-gemini-private-token","expiry_date":4102444800000}' \
                    > "$PROTOCOL_HOME/.gemini/oauth_creds.json"
                ;;
        esac
        [[ ! -e "$token" ]] || cp "$token" "$PROTOCOL_HOME/token.before"
        if credential_antigravity_run "$expected" GEMINI_API_KEY=fixture-gemini-private-env GOOGLE_API_KEY=fixture-google-private-env &&
            jq -e --arg state "$state" --arg source "$source" --argjson unmet "$expected" '
                .summary.required_unmet == $unmet and
                any(.services[]; .service == "antigravity" and .state == $state and .source == $source)' \
                "$CREDENTIAL_REPORT_OUTPUT" >/dev/null &&
            ! grep -Fq 'fixture-' "$CREDENTIAL_REPORT_OUTPUT" "$CREDENTIAL_REPORT_OUTPUT.stderr" &&
            [[ ! -e "$PROTOCOL_HOME/tool-called" ]] &&
            { [[ ! -e "$token" ]] || cmp -s "$token" "$PROTOCOL_HOME/token.before"; }; then
            harness_pass "Antigravity $scenario credentials stay passive, private and separate from Gemini"
        else harness_fail "Antigravity $scenario credentials stay passive, private and separate from Gemini"; fi
    done
}

test_credential_antigravity_home_override_does_not_fall_back() {
    local scenario="" state="" source="" expected=1
    for scenario in missing placeholder valid; do
        credential_report_setup "credential-antigravity-home-$scenario"
        mkdir -p "$PROTOCOL_HOME/.gemini/antigravity-cli" "$PROTOCOL_HOME/custom-agy"
        local default_token="$PROTOCOL_HOME/.gemini/antigravity-cli/antigravity-oauth-token"
        local token="$PROTOCOL_HOME/custom-agy/antigravity-oauth-token"
        printf 'fixture-default-antigravity-private-token\n' > "$default_token"
        cp "$default_token" "$PROTOCOL_HOME/default.before"
        state=missing; source=none; expected=1
        case "$scenario" in
            placeholder) printf 'your-token-here\n' > "$token"; state=placeholder; source="file" ;;
            valid) printf 'fixture-override-antigravity-private-token\n' > "$token"; state=file_configured; source="file"; expected=0 ;;
        esac
        [[ ! -e "$token" ]] || cp "$token" "$PROTOCOL_HOME/token.before"
        if credential_antigravity_run "$expected" ANTIGRAVITY_HOME="$PROTOCOL_HOME/custom-agy" &&
            jq -e --arg state "$state" --arg source "$source" '
                any(.services[]; .service == "antigravity" and .state == $state and .source == $source)' \
                "$CREDENTIAL_REPORT_OUTPUT" >/dev/null &&
            ! grep -Fq 'fixture-' "$CREDENTIAL_REPORT_OUTPUT" "$CREDENTIAL_REPORT_OUTPUT.stderr" &&
            [[ ! -e "$PROTOCOL_HOME/tool-called" ]] &&
            cmp -s "$default_token" "$PROTOCOL_HOME/default.before" &&
            { [[ ! -e "$token" ]] || cmp -s "$token" "$PROTOCOL_HOME/token.before"; }; then
            harness_pass "Antigravity $scenario override controls credential provenance without fallback"
        else harness_fail "Antigravity $scenario override controls credential provenance without fallback"; fi
    done
}

test_credential_antigravity_login_requires_interactive_input() {
    credential_report_setup credential-antigravity-login
    local output="$PROTOCOL_HOME/login.output" actual=0
    env TARGET_HOME="$PROTOCOL_HOME" ANTIGRAVITY_HOME="$PROTOCOL_HOME/custom-agy" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" \
        bash -c '
            set -eu
            source "$1"
            TARGET_HOME="$2"
            find_user_bin() { printf "%s/.local/bin/agy\n" "$TARGET_HOME"; }
            gum_box() { :; }; gum_detail() { :; }; gum_error() { :; }
            gum_warn() { :; }; gum_success() { :; }
            run_as_user() { printf "%s\n" "$@" > "$TARGET_HOME/login-argv"; }
            check_antigravity_status() { SERVICE_STATUS[antigravity]=configured; }
            unset "SERVICE_STATUS[antigravity]"
            SERVICES_SETUP_NONINTERACTIVE=true
            setup_antigravity </dev/null || exit 1
            [[ ! -e "$TARGET_HOME/login-argv" ]] || exit 1
            SERVICES_SETUP_NONINTERACTIVE=false
            if setup_antigravity </dev/null; then exit 1; fi
            [[ ! -e "$TARGET_HOME/login-argv" ]] || exit 1
            setup_antigravity <<< "" || exit 1
            [[ "${SERVICE_STATUS[antigravity]}" == configured ]] || exit 1
        ' _ "$SERVICES_SETUP_SH" "$PROTOCOL_HOME" > "$output" 2> "$output.stderr" || actual=$?
    if [[ "$actual" == 0 && ! -e "$PROTOCOL_HOME/tool-called" ]] &&
        [[ "$(cat "$PROTOCOL_HOME/login-argv")" == "$(printf 'env\nANTIGRAVITY_HOME=%s/custom-agy\n%s/.local/bin/agy' "$PROTOCOL_HOME" "$PROTOCOL_HOME")" ]]; then
        harness_pass "Antigravity setup skips unattended login, refuses EOF and preserves the selected launcher/home"
    else harness_fail "Antigravity setup skips unattended login, refuses EOF and preserves the selected launcher/home"; fi
}

run_credential_antigravity_tests() {
    test_credential_antigravity_plaintext_states_and_gemini_separation
    test_credential_antigravity_home_override_does_not_fall_back
    test_credential_antigravity_login_requires_interactive_input
}

test_credential_report_rejects_multiple_json_documents() {
    local index=0 input="" output="" actual=0
    for input in '{} {"tokens":{"access_token":"fixture-stream-secret"}}' '{"tokens":{"access_token":"fixture-stream-secret"}} {}'; do
        index=$((index + 1))
        credential_report_setup "credential-stream-$index"
        mkdir -p "$PROTOCOL_HOME/.codex"
        printf '%s\n' "$input" > "$PROTOCOL_HOME/.codex/auth.json"
        cp "$PROTOCOL_HOME/.codex/auth.json" "$PROTOCOL_HOME/auth.before"
        output="$PROTOCOL_HOME/stream.json"; actual=0
        env -u OPENAI_API_KEY TARGET_USER="$(id -un)" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
            bash "$SERVICES_SETUP_SH" --credential-status --require codex > "$output" 2> "$output.stderr" || actual=$?
        if [[ "$actual" == 1 ]] && jq -e '.status == "warn" and .summary.required_unmet == 1 and
            (.services[] | select(.service == "codex") | .state == "unknown" and .authentication == "unverified")' "$output" >/dev/null &&
            ! grep -Fq fixture-stream-secret "$output" && cmp -s "$PROTOCOL_HOME/auth.before" "$PROTOCOL_HOME/.codex/auth.json"; then
            harness_pass "credential input stream $index is unknown, redacted and unchanged"
        else harness_fail "credential input stream $index is unknown, redacted and unchanged"; fi
    done
}

test_webhook_rejections_do_not_print_credentials() {
    credential_report_setup webhook-rejection-privacy
    local output="$PROTOCOL_HOME/rejection.stdout" actual=0
    bash -c '
        source "$2"
        source "$1"
        webhook_validate_url "http://fixture-user:fixture-webhook-secret@example.invalid/private-token"
    ' _ "$WEBHOOK_SH" "$REPO_ROOT/scripts/lib/logging.sh" > "$output" 2> "$output.stderr" || actual=$?
    if [[ "$actual" == 1 ]] && grep -Fq 'HTTPS required' "$output.stderr" &&
        ! grep -Fq fixture-webhook-secret "$output.stderr" && ! grep -Fq private-token "$output.stderr"; then
        harness_pass "rejected webhook diagnostics omit credential-bearing URL values"
    else harness_fail "rejected webhook diagnostics omit credential-bearing URL values"; fi
}

run_fresh_input_tests() {
    test_credential_report_rejects_multiple_json_documents
    test_webhook_rejections_do_not_print_credentials
    test_webhook_ip_boundaries_reject_malformed_literals
}

test_webhook_ip_boundaries_reject_malformed_literals() {
    credential_report_setup webhook-ip-boundaries
    local output=""
    cat > "$PROTOCOL_HOME/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$ACFS_FIXTURE_IP"
EOF
    chmod +x "$PROTOCOL_HOME/curl"
    output="$(bash -c '
        source "$1"
        fixture_curl="$2"
        webhook_system_binary_path() {
            if [[ "$1" == curl ]]; then printf "%s\n" "$fixture_curl"; else command -v "$1"; fi
        }
        for ip in "1:2:3:4:5:6:7:8:" "::1:2:3:4:5:6:7:" "18446744073709551616.0.0.1" "256.0.0.1"; do
            ACFS_FIXTURE_IP="$ip"; export ACFS_FIXTURE_IP
            printf "%s\n" "$(webhook_public_ip)"
        done
        ACFS_FIXTURE_IP=203.0.113.7; export ACFS_FIXTURE_IP
        webhook_public_ip
        ACFS_FIXTURE_IP=2001:db8::5; export ACFS_FIXTURE_IP
        webhook_public_ip
    ' _ "$WEBHOOK_SH" "$PROTOCOL_HOME/curl")"
    if [[ "$output" == $'unknown\nunknown\nunknown\nunknown\n203.0.113.7\n2001:db8::5' ]]; then
        harness_pass "webhook IP validation rejects trailing IPv6 colons and overflowing IPv4 octets while retaining valid addresses"
    else harness_fail "webhook IP validation rejects trailing IPv6 colons and overflowing IPv4 octets while retaining valid addresses" "$output"; fi
}

run_credential_support_tests() {
    test_credential_support_preserves_states_without_values
    test_credential_support_context_and_dependency_controls
    test_credential_support_schema_and_failure_controls
    test_credential_support_accepts_exact_saved_scope
    test_credential_support_rejects_scope_mismatches_before_export
    test_credential_support_is_collected_by_real_bundle_cli
}

credential_onboard_setup() {
    credential_report_setup "$1"
    mkdir -p "$PROTOCOL_HOME/.acfs/onboard" "$PROTOCOL_HOME/.acfs/scripts/lib"
    cp "$ONBOARD_SH" "$PROTOCOL_HOME/.acfs/onboard/onboard.sh"
    cp "$SERVICES_SETUP_SH" "$PROTOCOL_HOME/.acfs/scripts/services-setup.sh"
    cp "$REPO_ROOT/scripts/lib/logging.sh" "$REPO_ROOT/scripts/lib/gum_ui.sh" "$PROTOCOL_HOME/.acfs/scripts/lib/"
    cp "$REPO_ROOT/scripts/lib/state.sh" "$PROTOCOL_HOME/.acfs/scripts/lib/state.sh"
}

credential_onboard_run() {
    local expected="$1" name="$2" actual=0
    shift 2
    CREDENTIAL_ONBOARD_OUTPUT="$PROTOCOL_HOME/$name.json"
    env -u CODEX_HOME -u ANTIGRAVITY_HOME -u ACFS_ANTIGRAVITY_VAULT_REF \
        -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY \
        -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
        HOME="$PROTOCOL_HOME" TARGET_USER=acfs_onboard_fixture TARGET_HOME="$PROTOCOL_HOME" \
        ACFS_HOME="$PROTOCOL_HOME/.acfs" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" PATH="$PROTOCOL_HOME/.local/bin:/usr/bin:/bin" \
        "$@" bash "$PROTOCOL_HOME/.acfs/onboard/onboard.sh" credential-status \
        > "$CREDENTIAL_ONBOARD_OUTPUT" 2> "$CREDENTIAL_ONBOARD_OUTPUT.stderr" || actual=$?
    [[ "$actual" == "$expected" ]]
}

test_credential_onboard_cli_uses_real_collector_without_mutation() {
    credential_onboard_setup credential-onboard-cli
    mkdir -p "$PROTOCOL_HOME/.codex" "$PROTOCOL_HOME/.config/vercel" "$PROTOCOL_HOME/.claude"
    printf '%s\n' '{"tokens":{"access_token":"fixture-onboard-cached-secret"}}' > "$PROTOCOL_HOME/.codex/auth.json"
    printf '%s\n' '{"token":"fixture-shadowed-vercel-secret"}' > "$PROTOCOL_HOME/.config/vercel/auth.json"
    printf 'invalid fixture-onboard-malformed-secret\n' > "$PROTOCOL_HOME/.claude/.credentials.json"
    cp "$PROTOCOL_HOME/.codex/auth.json" "$PROTOCOL_HOME/auth.before"
    cp "$PROTOCOL_HOME/.config/vercel/auth.json" "$PROTOCOL_HOME/vercel.before"
    if credential_onboard_run 0 candidate VERCEL_TOKEN=your_vercel_token SUPABASE_ACCESS_TOKEN=fixture-onboard-env-secret &&
        jq -e '.kind == "acfs.credential_status" and .read_only == true and (.services | length) == 7 and
          all(.services[]; .requirement == "optional" and .authentication == "unverified") and
          (.services[] | select(.service == "codex") | .state == "file_configured" and .source == "file" and .remediation == "validate_before_use") and
          (.services[] | select(.service == "supabase") | .state == "shell_configured" and .source == "environment") and
          (.services[] | select(.service == "vercel") | .state == "placeholder" and .remediation == "replace_or_unset_placeholder") and
          (.services[] | select(.service == "claude") | .state == "unknown" and .remediation == "inspect_local_config") and
          (.services[] | select(.service == "gemini") | .state == "missing" and .remediation == "configure_when_needed")' "$CREDENTIAL_ONBOARD_OUTPUT" >/dev/null &&
        ! grep -Fq fixture- "$CREDENTIAL_ONBOARD_OUTPUT" && [[ ! -s "$CREDENTIAL_ONBOARD_OUTPUT.stderr" ]] &&
        cmp -s "$PROTOCOL_HOME/auth.before" "$PROTOCOL_HOME/.codex/auth.json" &&
        cmp -s "$PROTOCOL_HOME/vercel.before" "$PROTOCOL_HOME/.config/vercel/auth.json" &&
        [[ ! -e "$PROTOCOL_HOME/tool-called" && ! -e "$PROTOCOL_HOME/.acfs/onboard_progress.json" && ! -e "$PROTOCOL_HOME/.acfs/local_progress.json" ]]; then
        harness_pass "real onboarding CLI reuses canonical states, redacts values and preserves files/progress without provider probes"
    else harness_fail "real onboarding CLI reuses canonical states, redacts values and preserves files/progress without provider probes"; fi
}

test_credential_onboard_screen_renders_states_and_probes_once() {
    credential_onboard_setup credential-onboard-screen
    mkdir -p "$PROTOCOL_HOME/.codex"
    printf '%s\n' '{"tokens":{"access_token":"fixture-screen-cached-secret"}}' > "$PROTOCOL_HOME/.codex/auth.json"
    local output="$PROTOCOL_HOME/screen.stdout" actual=0
    env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
        VERCEL_TOKEN=your_vercel_token HOME="$PROTOCOL_HOME" TARGET_USER=acfs_onboard_fixture TARGET_HOME="$PROTOCOL_HOME" \
        ACFS_HOME="$PROTOCOL_HOME/.acfs" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" PATH="$PROTOCOL_HOME/.local/bin:/usr/bin:/bin" TERM=dumb \
        bash -c 'source "$1"; show_auth_flow' _ "$PROTOCOL_HOME/.acfs/onboard/onboard.sh" \
        </dev/null > "$output" 2> "$output.stderr" || actual=$?
    # Only the existing GitHub, Vercel and Wrangler checks invoke a provider CLI.
    # Their poisoned commands fail; the new passive collector must add no probe.
    if [[ "$actual" == 0 ]] && grep -Fq 'authentication=unverified' "$output" &&
        grep -Fq 'codex: state=file_configured; source=file; remediation=validate_before_use' "$output" &&
        grep -Fq 'vercel: state=placeholder; source=environment; remediation=replace_or_unset_placeholder' "$output" &&
        grep -Fq 'Validate with a read-only provider command before use.' "$output" &&
        grep -Fq 'services configured or checked' "$output" && ! grep -Fq 'services authenticated' "$output" &&
        ! grep -Fq fixture-screen-cached-secret "$output" && [[ "$(wc -l < "$PROTOCOL_HOME/tool-called" | tr -d ' ')" == 3 ]]; then
        harness_pass "normal auth screen displays canonical guidance, avoids authenticated claims and probes each live service once"
    else harness_fail "normal auth screen displays canonical guidance, avoids authenticated claims and probes each live service once" "exit=$actual"; fi
}

test_credential_onboard_preserves_resolved_home_over_setup_account() {
    credential_onboard_setup credential-onboard-home
    mkdir -p "$PROTOCOL_HOME/.codex"
    printf '%s\n' '{"tokens":{"access_token":"fixture-resolved-home-secret"}}' > "$PROTOCOL_HOME/.codex/auth.json"
    if credential_onboard_run 0 target TARGET_USER="$(id -un)" &&
        jq -e '(.services[] | select(.service == "codex") | .state == "file_configured")' "$CREDENTIAL_ONBOARD_OUTPUT" >/dev/null &&
        ! grep -Fq "$PROTOCOL_HOME" "$CREDENTIAL_ONBOARD_OUTPUT"; then
        harness_pass "onboarding collector preserves resolved fixture home instead of re-resolving the real account home"
    else harness_fail "onboarding collector preserves resolved fixture home instead of re-resolving the real account home"; fi
}

test_credential_onboard_actual_collector_is_private_under_tracing() {
    credential_onboard_setup credential-onboard-real-trace
    mkdir -p "$PROTOCOL_HOME/.codex"
    printf '%s\n' '{"tokens":{"access_token":"fixture-real-trace-file-secret"}}' > "$PROTOCOL_HOME/.codex/auth.json"
    local output="$PROTOCOL_HOME/real-trace.stdout" actual=0
    env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY -u VERCEL_TOKEN -u CLOUDFLARE_API_TOKEN \
        SUPABASE_ACCESS_TOKEN=fixture-real-trace-env-secret HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" \
        ACFS_HOME="$PROTOCOL_HOME/.acfs" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
        ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" PATH="$PROTOCOL_HOME/.local/bin:/usr/bin:/bin" \
        bash -x "$PROTOCOL_HOME/.acfs/onboard/onboard.sh" credential-status > "$output" 2> "$output.stderr" || actual=$?
    if [[ "$actual" == 0 ]] && jq -e '(.services[] | select(.service == "codex") | .state == "file_configured") and
        (.services[] | select(.service == "supabase") | .state == "shell_configured")' "$output" >/dev/null &&
        ! grep -Fq fixture-real-trace-file-secret "$output" "$output.stderr" &&
        ! grep -Fq fixture-real-trace-env-secret "$output" "$output.stderr" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
        harness_pass "actual collector reads file/environment candidates without trace leaks or provider probes"
    else harness_fail "actual collector reads file/environment candidates without trace leaks or provider probes"; fi
}

test_credential_onboard_failure_projection_and_tracing() {
    local mode="" actual=0 output=""
    for mode in extra malformed stream failure source-failure timeout; do
        credential_onboard_setup "credential-onboard-$mode"
        credential_report_run 0 || { harness_fail "prepare $mode onboarding report"; continue; }
        case "$mode" in
            extra) jq '.extra="fixture-hidden-secret" | .services[0].extra="fixture-hidden-secret"' "$CREDENTIAL_REPORT_OUTPUT" > "$PROTOCOL_HOME/payload.json" ;;
            malformed) printf 'invalid fixture-hidden-secret\n' > "$PROTOCOL_HOME/payload.json" ;;
            stream) cat "$CREDENTIAL_REPORT_OUTPUT" "$CREDENTIAL_REPORT_OUTPUT" > "$PROTOCOL_HOME/payload.json" ;;
            *) cp "$CREDENTIAL_REPORT_OUTPUT" "$PROTOCOL_HOME/payload.json" ;;
        esac
        cat > "$PROTOCOL_HOME/.acfs/scripts/services-setup.sh" <<'EOF'
services_setup_credential_status_json() {
    if [[ "$ACFS_CREDENTIAL_FIXTURE_MODE" == timeout ]]; then sleep 30; fi
    cat "$ACFS_CREDENTIAL_FIXTURE_PAYLOAD"
    [[ "$ACFS_CREDENTIAL_FIXTURE_MODE" != failure ]]
}
[[ "$ACFS_CREDENTIAL_FIXTURE_MODE" != source-failure ]] || return 1
EOF
        output="$PROTOCOL_HOME/projected.stdout"; actual=0
        env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY HOME="$PROTOCOL_HOME" TARGET_USER=acfs_onboard_fixture TARGET_HOME="$PROTOCOL_HOME" \
            ACFS_HOME="$PROTOCOL_HOME/.acfs" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
            PATH="$PROTOCOL_HOME/.local/bin:/usr/bin:/bin" ACFS_CREDENTIAL_FIXTURE_MODE="$mode" \
            ACFS_CREDENTIAL_FIXTURE_PAYLOAD="$PROTOCOL_HOME/payload.json" \
            bash -x "$PROTOCOL_HOME/.acfs/onboard/onboard.sh" credential-status > "$output" 2> "$output.stderr" || actual=$?
        if [[ "$mode" == extra && "$actual" == 0 ]] && jq -e '.status == "pass" and (has("extra") | not) and all(.services[]; has("extra") | not)' "$output" >/dev/null &&
            ! grep -Fq fixture-hidden-secret "$output" "$output.stderr"; then
            harness_pass "onboarding projection retains known states while dropping secret-bearing extra fields under tracing"
        elif [[ "$mode" != extra && "$actual" == 2 ]] &&
            jq -e '.status == "error" and .error == "credential_capture_unavailable" and .read_only == true and (has("services") | not)' "$output" >/dev/null &&
            ! grep -Fq fixture-hidden-secret "$output" "$output.stderr"; then
            harness_pass "onboarding $mode capture fails honestly without printing raw data under tracing"
        else harness_fail "onboarding $mode projection and tracing" "exit=$actual"; fi
    done
}

test_credential_onboard_missing_dependency_and_option_controls() {
    local dependency="" output="" actual=0
    for dependency in jq bash timeout; do
        credential_onboard_setup "credential-onboard-no-$dependency"
        output="$PROTOCOL_HOME/dependency.stdout"; actual=0
        env HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
            ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" ACFS_CREDENTIAL_MISSING_DEPENDENCY="$dependency" \
            bash -c '
                source "$1"
                onboard_system_binary_path() {
                    [[ "$1" != "$ACFS_CREDENTIAL_MISSING_DEPENDENCY" ]] || return 1
                    command -v "$1"
                }
                onboard_credential_status_json
            ' _ "$PROTOCOL_HOME/.acfs/onboard/onboard.sh" > "$output" 2> "$output.stderr" || actual=$?
        if [[ "$actual" == 2 ]] && jq -e '.status == "error" and .error == "credential_capture_unavailable"' "$output" >/dev/null; then
            harness_pass "missing trusted $dependency reports unavailable onboarding metadata"
        else harness_fail "missing trusted $dependency reports unavailable onboarding metadata"; fi
    done
    credential_onboard_setup credential-onboard-flags
    actual=0
    HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
        bash "$PROTOCOL_HOME/.acfs/onboard/onboard.sh" credential-status --require codex \
        > "$PROTOCOL_HOME/flags.stdout" 2> "$PROTOCOL_HOME/flags.stderr" || actual=$?
    if [[ "$actual" == 2 && ! -s "$PROTOCOL_HOME/flags.stdout" && ! -e "$PROTOCOL_HOME/.acfs/onboard_progress.json" ]]; then
        harness_pass "onboarding metadata rejects flags before progress or authentication changes"
    else harness_fail "onboarding metadata rejects flags before progress or authentication changes"; fi
}

run_credential_onboard_tests() {
    test_credential_onboard_cli_uses_real_collector_without_mutation
    test_credential_onboard_screen_renders_states_and_probes_once
    test_credential_onboard_preserves_resolved_home_over_setup_account
    test_credential_onboard_actual_collector_is_private_under_tracing
    test_credential_onboard_failure_projection_and_tracing
    test_credential_onboard_missing_dependency_and_option_controls
    test_onboard_lock_retries_are_safe_under_errexit
}

test_onboard_lock_retries_are_safe_under_errexit() {
    credential_onboard_setup credential-onboard-lock-retry
    local output="$PROTOCOL_HOME/lock.stdout" actual=0
    HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
        ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
        bash -c '
            source "$1"
            set -e
            _ONBOARD_DISABLE_FLOCK=true
            ACFS_FIXTURE_LOCK_ATTEMPTS=0
            mkdir() {
                if [[ "$1" == "${PROGRESS_LOCK_FILE}.d" ]]; then
                    ACFS_FIXTURE_LOCK_ATTEMPTS=$((ACFS_FIXTURE_LOCK_ATTEMPTS + 1))
                    if (( ACFS_FIXTURE_LOCK_ATTEMPTS < 3 )); then return 1; fi
                fi
                command mkdir "$@"
            }
            onboard_acquire_progress_lock allocated_lock
            [[ "$allocated_lock" == "dir:$BASHPID" && "$_ONBOARD_ACTIVE_PROGRESS_LOCK" == "$allocated_lock" ]]
            [[ "$(cat "${PROGRESS_LOCK_FILE}.d/pid")" == "$BASHPID" ]]
            printf "attempts=%s; ownership_published=true\n" "$ACFS_FIXTURE_LOCK_ATTEMPTS"
        ' _ "$PROTOCOL_HOME/.acfs/onboard/onboard.sh" > "$output" 2> "$output.stderr" || actual=$?
    if [[ "$actual" == 0 && "$(cat "$output")" == 'attempts=3; ownership_published=true' ]]; then
        harness_pass "real fallback progress lock survives contention under errexit and publishes ownership"
    else harness_fail "real fallback progress lock survives contention under errexit and publishes ownership" "exit=$actual"; fi
}

test_credential_oauth_expiry_file_matrix() {
    local service="" scenario="" document="" expected="" file="" remediation=""
    for service in claude gemini; do
        for scenario in expired future absent null string negative fraction oversized boolean refresh_only refresh_placeholder access_placeholder blank wrong_access wrong_refresh; do
            credential_report_setup "credential-expiry-$service-$scenario"
            case "$scenario" in
                expired) document='{"access_token":"fixture-expiry-access-secret","refresh_token":"fixture-expiry-refresh-secret","expiry_date":0}'; expected=expired ;;
                future) document='{"access_token":"fixture-expiry-access-secret","expiry_date":4102444800000}'; expected=file_configured ;;
                absent) document='{"access_token":"fixture-expiry-access-secret"}'; expected=file_configured ;;
                null) document='{"access_token":"fixture-expiry-access-secret","expiry_date":null}'; expected=file_configured ;;
                string) document='{"access_token":"fixture-expiry-access-secret","expiry_date":"0"}'; expected=unknown ;;
                negative) document='{"access_token":"fixture-expiry-access-secret","expiry_date":-1}'; expected=unknown ;;
                fraction) document='{"access_token":"fixture-expiry-access-secret","expiry_date":0.5}'; expected=unknown ;;
                oversized) document='{"access_token":"fixture-expiry-access-secret","expiry_date":1e30}'; expected=unknown ;;
                boolean) document='{"access_token":"fixture-expiry-access-secret","expiry_date":true}'; expected=unknown ;;
                refresh_only) document='{"refresh_token":"fixture-expiry-refresh-secret","expiry_date":0}'; expected=refresh_required ;;
                refresh_placeholder) document='{"refresh_token":"changeme","expiry_date":0}'; expected=placeholder ;;
                access_placeholder) document='{"access_token":"your-token-here","refresh_token":"fixture-expiry-refresh-secret","expiry_date":0}'; expected=placeholder ;;
                blank) document='{"access_token":" ","refresh_token":" ","expiry_date":0}'; expected=missing ;;
                wrong_access) document='{"access_token":{"token":"fixture-expiry-access-secret"},"expiry_date":0}'; expected=unknown ;;
                wrong_refresh) document='{"access_token":"fixture-expiry-access-secret","refresh_token":42,"expiry_date":0}'; expected=unknown ;;
            esac
            if [[ "$service" == claude ]]; then
                file="$PROTOCOL_HOME/.claude/.credentials.json"
                mkdir -p "$PROTOCOL_HOME/.claude"
                printf '%s' "$document" | jq '{claudeAiOauth:({accessToken:.access_token,refreshToken:.refresh_token} +
                    (if has("expiry_date") then {expiresAt:.expiry_date} else {} end))}' > "$file"
            else
                file="$PROTOCOL_HOME/.gemini/oauth_creds.json"
                mkdir -p "$PROTOCOL_HOME/.gemini"
                printf '%s\n' "$document" > "$file"
            fi
            cp "$file" "$PROTOCOL_HOME/credentials.before"
            case "$expected" in
                expired|refresh_required) remediation=refresh_or_reauthenticate ;;
                unknown) remediation=inspect_local_config ;;
                placeholder) remediation=replace_or_unset_placeholder ;;
                missing) remediation=configure_when_needed ;;
                *) remediation=validate_before_use ;;
            esac
            if credential_report_run 0 && jq -e --arg service "$service" --arg state "$expected" --arg remediation "$remediation" '
                .safety.provider_validation_performed == false and
                (.services[] | select(.service == $service) | .state == $state and .remediation == $remediation and .authentication == "unverified")' \
                "$CREDENTIAL_REPORT_OUTPUT" >/dev/null && ! grep -Fq fixture-expiry- "$CREDENTIAL_REPORT_OUTPUT" "$CREDENTIAL_REPORT_OUTPUT.stderr" &&
                cmp -s "$file" "$PROTOCOL_HOME/credentials.before" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
                harness_pass "$service $scenario reports $expected without credential changes, leaks or provider calls"
            else harness_fail "$service $scenario reports $expected without credential changes, leaks or provider calls"; fi
        done
    done
}

test_credential_oauth_expiry_required_and_environment_precedence() {
    local state="" actual=0 output="" env_value="" expected=""
    for state in expired refresh_required; do
        credential_report_setup "credential-expiry-required-$state"
        mkdir -p "$PROTOCOL_HOME/.gemini"
        if [[ "$state" == expired ]]; then
            printf '%s\n' '{"access_token":"fixture-required-expired-secret","refresh_token":"fixture-required-refresh-secret","expiry_date":0}' > "$PROTOCOL_HOME/.gemini/oauth_creds.json"
        else
            printf '%s\n' '{"refresh_token":"fixture-required-refresh-secret"}' > "$PROTOCOL_HOME/.gemini/oauth_creds.json"
        fi
        output="$PROTOCOL_HOME/required.json"; actual=0
        env -u GEMINI_API_KEY -u GOOGLE_API_KEY TARGET_USER="$(id -un)" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
            bash "$SERVICES_SETUP_SH" --credential-status --require gemini > "$output" 2> "$output.stderr" || actual=$?
        if [[ "$actual" == 1 ]] && jq -e --arg state "$state" '.status == "warn" and .summary.required_unmet == 1 and
            (.services[] | select(.service == "gemini") | .state == $state and .requirement == "required" and .authentication == "unverified")' "$output" >/dev/null &&
            ! grep -Fq fixture-required- "$output"; then
            harness_pass "required $state OAuth candidate cannot claim storage readiness or authentication"
        else harness_fail "required $state OAuth candidate cannot claim storage readiness or authentication"; fi
    done
    credential_report_setup credential-expiry-environment
    mkdir -p "$PROTOCOL_HOME/.gemini"
    printf '%s\n' '{"access_token":"fixture-shadowed-expired-secret","expiry_date":0}' > "$PROTOCOL_HOME/.gemini/oauth_creds.json"
    for env_value in fixture-live-api-candidate your_gemini_api_key; do
        expected=shell_configured
        [[ "$env_value" != your_gemini_api_key ]] || expected=placeholder
        if credential_report_run 0 GEMINI_API_KEY="$env_value" && jq -e --arg state "$expected" '(.services[] | select(.service == "gemini") |
            .state == $state and .source == "environment" and .authentication == "unverified")' "$CREDENTIAL_REPORT_OUTPUT" >/dev/null &&
            ! grep -Fq fixture- "$CREDENTIAL_REPORT_OUTPUT"; then
            harness_pass "exported Gemini $expected takes precedence over expired cached OAuth"
        else harness_fail "exported Gemini $expected takes precedence over expired cached OAuth"; fi
    done
}

test_credential_oauth_lifecycle_agrees_across_consumers() {
    local state="" output="" actual=0
    for state in expired refresh_required; do
        credential_doctor_setup "credential-expiry-consumers-$state"
        mkdir -p "$PROTOCOL_HOME/.claude" "$PROTOCOL_HOME/.gemini"
        if [[ "$state" == expired ]]; then
            printf '%s\n' '{"claudeAiOauth":{"accessToken":"fixture-consumer-access-secret","refreshToken":"fixture-consumer-refresh-secret","expiresAt":0}}' > "$PROTOCOL_HOME/.claude/.credentials.json"
            printf '%s\n' '{"access_token":"fixture-consumer-access-secret","refresh_token":"fixture-consumer-refresh-secret","expiry_date":0}' > "$PROTOCOL_HOME/.gemini/oauth_creds.json"
        else
            printf '%s\n' '{"claudeAiOauth":{"refreshToken":"fixture-consumer-refresh-secret"}}' > "$PROTOCOL_HOME/.claude/.credentials.json"
            printf '%s\n' '{"refresh_token":"fixture-consumer-refresh-secret"}' > "$PROTOCOL_HOME/.gemini/oauth_creds.json"
        fi
        cp "$PROTOCOL_HOME/.claude/.credentials.json" "$PROTOCOL_HOME/claude.before"
        cp "$PROTOCOL_HOME/.gemini/oauth_creds.json" "$PROTOCOL_HOME/gemini.before"
        if ! credential_report_run 0 || ! credential_doctor_run FIXTURE_CONTROL=trace ||
            ! credential_support_run 0 "$REPO_ROOT" FIXTURE_CONTROL=trace FIXTURE_NO_REDACT=true; then
            harness_fail "$state real collector/doctor/support consumer execution"
            continue
        fi
        credential_onboard_setup "credential-expiry-consumers-$state"
        output="$PROTOCOL_HOME/onboard-human.stdout"; actual=0
        env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
            HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
            ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
            bash -c 'source "$1"; show_credential_status' _ "$PROTOCOL_HOME/.acfs/onboard/onboard.sh" \
            > "$output" 2> "$output.stderr" || actual=$?
        if [[ "$actual" == 0 ]] && credential_onboard_run 0 onboard-lifecycle &&
            jq -e --slurpfile canonical "$CREDENTIAL_REPORT_OUTPUT" '.services == $canonical[0].services and .capture.status == "pass"' \
                "$CREDENTIAL_SUPPORT_BUNDLE/credential_status.json" >/dev/null &&
            jq -e --slurpfile canonical "$CREDENTIAL_REPORT_OUTPUT" '.services == $canonical[0].services' "$CREDENTIAL_ONBOARD_OUTPUT" >/dev/null &&
            jq -e --arg state "$state" '.summary == {pass:0,skip:5,warn:2,fail:0} and
                all(.checks[] | select(.id == "credential.source.claude" or .id == "credential.source.gemini");
                    .status == "warn" and (.details | contains("state="+$state)) and (.details | contains("remediation=refresh_or_reauthenticate")))' \
                "$DOCTOR_CREDENTIAL_OUTPUT" >/dev/null &&
            grep -Fq "claude: state=$state; source=file; remediation=refresh_or_reauthenticate" "$output" &&
            grep -Fq 'stored refresh tokens are unverified' "$output" &&
            ! grep -Fq fixture-consumer- "$output" "$output.stderr" "$CREDENTIAL_ONBOARD_OUTPUT" "$DOCTOR_CREDENTIAL_OUTPUT" "$DOCTOR_CREDENTIAL_OUTPUT.stderr" "$PROTOCOL_HOME/capture.stderr" &&
            ! grep -RFq fixture-consumer- "$CREDENTIAL_SUPPORT_BUNDLE" &&
            cmp -s "$PROTOCOL_HOME/claude.before" "$PROTOCOL_HOME/.claude/.credentials.json" &&
            cmp -s "$PROTOCOL_HOME/gemini.before" "$PROTOCOL_HOME/.gemini/oauth_creds.json" &&
            [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
            harness_pass "$state canonical metadata and guidance agree across actual services/doctor/support/onboard without secrets or refreshes"
        else harness_fail "$state canonical metadata and guidance agree across actual services/doctor/support/onboard without secrets or refreshes"; fi
    done
}

run_credential_expiry_tests() {
    test_credential_oauth_expiry_file_matrix
    test_credential_oauth_expiry_required_and_environment_precedence
    test_credential_oauth_lifecycle_agrees_across_consumers
    test_credential_oauth_snapshot_size_and_expiry_share_one_read
    test_credential_oauth_auth_screen_requires_attention
    test_credential_candidates_reject_nul_without_lossy_normalization
    test_credential_remaining_provider_expiry_consumers
    test_credential_normal_status_accepts_exported_candidates
}

test_credential_normal_status_accepts_exported_candidates() {
    credential_report_setup credential-normal-env-ready
    local output="$PROTOCOL_HOME/normal-ready.stdout" actual=0
    env HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
        ANTHROPIC_API_KEY=fixture-normal-claude GEMINI_API_KEY=fixture-normal-gemini \
        bash -c '
            source "$1" >/dev/null || exit 2
            TARGET_HOME="$2"
            check_claude_status() { SERVICE_STATUS[claude]=installed; }
            check_codex_status() { SERVICE_STATUS[codex]=not_installed; }
            check_gemini_status() { SERVICE_STATUS[gemini]=installed; }
            check_vercel_status() { SERVICE_STATUS[vercel]=installed; }
            check_supabase_status() { SERVICE_STATUS[supabase]=installed; }
            check_wrangler_status() { SERVICE_STATUS[wrangler]=installed; }
            check_postgres_status() { SERVICE_STATUS[postgres]=running; }
            check_dcg_status() { SERVICE_STATUS[dcg]=installed; }
            check_all_status
            [[ "${SERVICE_STATUS[claude]}" == configured && "${SERVICE_STATUS[gemini]}" == configured ]]
            [[ "${SERVICE_STATUS[codex]}" == not_installed && "${SERVICE_STATUS[vercel]}" == installed && "${SERVICE_STATUS[postgres]}" == running ]]
        ' _ "$SERVICES_SETUP_SH" "$PROTOCOL_HOME" > "$output" 2> "$output.stderr" || actual=$?
    if [[ "$actual" == 0 ]] && ! grep -Fq fixture-normal- "$output" "$output.stderr"; then
        harness_pass "normal service status accepts canonical exported candidates and preserves absent CLI/database states"
    else harness_fail "normal service status accepts canonical exported candidates and preserves absent CLI/database states" "exit=$actual"; fi
}

test_credential_remaining_provider_expiry_consumers() {
    local service="" state="" file="" output="" actual=0
    for service in codex vercel wrangler; do
        for state in expired refresh_required; do
            credential_doctor_setup "credential-provider-$service-$state"
            case "$service" in
                codex)
                    mkdir -p "$PROTOCOL_HOME/.codex"; file="$PROTOCOL_HOME/.codex/auth.json"
                    if [[ "$state" == expired ]]; then
                        printf '%s\n' '{"tokens":{"access_token":"e30.eyJleHAiOjB9.fixture","refresh_token":"fixture-provider-refresh"}}' > "$file"
                    else printf '%s\n' '{"tokens":{"refresh_token":"fixture-provider-refresh"}}' > "$file"; fi
                    ;;
                vercel)
                    mkdir -p "$PROTOCOL_HOME/.vercel"; file="$PROTOCOL_HOME/.vercel/auth.json"
                    if [[ "$state" == expired ]]; then
                        printf '%s\n' '{"token":"fixture-provider-access","expiresAt":0,"refreshToken":"fixture-provider-refresh"}' > "$file"
                    else printf '%s\n' '{"refreshToken":"fixture-provider-refresh"}' > "$file"; fi
                    ;;
                wrangler)
                    mkdir -p "$PROTOCOL_HOME/.wrangler/config"; file="$PROTOCOL_HOME/.wrangler/config/default.toml"
                    if [[ "$state" == expired ]]; then
                        printf '%s\n' 'oauth_token="fixture-provider-access"' 'expiration_time="2000-01-01T00:00:00Z"' 'refresh_token="fixture-provider-refresh"' > "$file"
                    else printf '%s\n' 'refresh_token="fixture-provider-refresh"' > "$file"; fi
                    ;;
            esac
            cp "$file" "$PROTOCOL_HOME/credential.before"
            if ! credential_report_run 0 || ! credential_doctor_run FIXTURE_CONTROL=trace ||
                ! credential_support_run 0 "$REPO_ROOT" FIXTURE_CONTROL=trace FIXTURE_NO_REDACT=true; then
                harness_fail "$service $state actual consumer execution"; continue
            fi
            credential_onboard_setup "credential-provider-$service-$state"
            output="$PROTOCOL_HOME/normal-status.stdout"; actual=0
            env HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
                bash -c '
                    source "$1" >/dev/null || exit 2
                    TARGET_HOME="$2"
                    check_claude_status() { SERVICE_STATUS[claude]=configured; }
                    check_codex_status() { SERVICE_STATUS[codex]=configured; }
                    check_gemini_status() { SERVICE_STATUS[gemini]=configured; }
                    check_vercel_status() { SERVICE_STATUS[vercel]=configured; }
                    check_supabase_status() { SERVICE_STATUS[supabase]=configured; }
                    check_wrangler_status() { SERVICE_STATUS[wrangler]=configured; }
                    check_postgres_status() { SERVICE_STATUS[postgres]=configured; }
                    check_dcg_status() { SERVICE_STATUS[dcg]=configured; }
                    check_all_status
                    [[ "${SERVICE_STATUS[$3]}" == installed ]]
                    [[ "${SERVICE_STATUS[postgres]}" == configured && "${SERVICE_STATUS[dcg]}" == configured ]]
                ' _ "$SERVICES_SETUP_SH" "$PROTOCOL_HOME" "$service" > "$output" 2> "$output.stderr" || actual=$?
            if [[ "$actual" == 0 ]] && credential_onboard_run 0 provider-lifecycle &&
                jq -e --arg service "$service" --arg state "$state" '.services[] | select(.service == $service) |
                    .state == $state and .remediation == "refresh_or_reauthenticate" and .authentication == "unverified"' "$CREDENTIAL_REPORT_OUTPUT" >/dev/null &&
                jq -e --slurpfile canonical "$CREDENTIAL_REPORT_OUTPUT" '.services == $canonical[0].services' "$CREDENTIAL_ONBOARD_OUTPUT" >/dev/null &&
                jq -e --slurpfile canonical "$CREDENTIAL_REPORT_OUTPUT" '.services == $canonical[0].services' "$CREDENTIAL_SUPPORT_BUNDLE/credential_status.json" >/dev/null &&
                jq -e --arg id "credential.source.$service" --arg state "$state" '.checks[] | select(.id == $id) |
                    .status == "warn" and (.details | contains("state="+$state))' "$DOCTOR_CREDENTIAL_OUTPUT" >/dev/null &&
                cmp -s "$file" "$PROTOCOL_HOME/credential.before" &&
                ! grep -Fq fixture-provider "$output" "$output.stderr" "$CREDENTIAL_REPORT_OUTPUT" "$CREDENTIAL_ONBOARD_OUTPUT" "$DOCTOR_CREDENTIAL_OUTPUT" &&
                ! grep -RFq fixture-provider "$CREDENTIAL_SUPPORT_BUNDLE"; then
                harness_pass "$service $state agrees across real passive/report/doctor/support/onboard and overrides stale normal configured state"
            else harness_fail "$service $state agrees across real passive/report/doctor/support/onboard and overrides stale normal configured state" "exit=$actual"; fi
        done
    done
}

test_credential_candidates_reject_nul_without_lossy_normalization() {
    local service="" file="" output="" actual=0
    for service in codex gemini claude vercel supabase; do
        credential_report_setup "credential-nul-$service"
        case "$service" in
            codex)
                mkdir -p "$PROTOCOL_HOME/.codex"; file="$PROTOCOL_HOME/.codex/auth.json"
                printf '{"tokens":{"access_token":"fixture-nul-secret"}}\0\n' > "$file"
                ;;
            gemini)
                mkdir -p "$PROTOCOL_HOME/.gemini"; file="$PROTOCOL_HOME/.gemini/oauth_creds.json"
                printf '%s\n' '{"access_token":"fixture-nul\u0000secret","expiry_date":4102444800000}' > "$file"
                ;;
            claude)
                mkdir -p "$PROTOCOL_HOME/.claude"; file="$PROTOCOL_HOME/.claude/.credentials.json"
                printf '%s\n' '{"claudeAiOauth":{"refreshToken":"fixture-nul\u0000secret"}}' > "$file"
                ;;
            vercel)
                mkdir -p "$PROTOCOL_HOME/.config/vercel"; file="$PROTOCOL_HOME/.config/vercel/auth.json"
                printf '%s\n' '{"token":"fixture-nul\u0000secret"}' > "$file"
                ;;
            supabase)
                mkdir -p "$PROTOCOL_HOME/.supabase"; file="$PROTOCOL_HOME/.supabase/access-token"
                printf 'fixture-nul\0secret\n' > "$file"
                ;;
        esac
        cp "$file" "$PROTOCOL_HOME/nul.before"
        output="$PROTOCOL_HOME/nul.json"; actual=0
        env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
            TARGET_USER="$(id -un)" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
            ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" \
            bash "$SERVICES_SETUP_SH" --credential-status --require "$service" > "$output" 2> "$output.stderr" || actual=$?
        if [[ "$actual" == 1 && ! -s "$output.stderr" ]] && jq -e --arg service "$service" '.status == "warn" and .summary.required_unmet == 1 and
            (.services[] | select(.service == $service) | .state == "unknown" and .source == "file" and .authentication == "unverified")' "$output" >/dev/null &&
            ! grep -Fq fixture-nul "$output" && cmp -s "$file" "$PROTOCOL_HOME/nul.before" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
            harness_pass "$service raw or escaped NUL credentials remain unknown, unchanged, private and unable to satisfy requirements"
        else harness_fail "$service raw or escaped NUL credentials remain unknown, unchanged, private and unable to satisfy requirements" "exit=$actual"; fi
    done
}

test_credential_oauth_auth_screen_requires_attention() {
    local state="" output="" actual=0
    for state in expired refresh_required; do
        credential_onboard_setup "credential-expiry-auth-screen-$state"
        mkdir -p "$PROTOCOL_HOME/.claude"
        # Make the screen independent of the worker's logged-in Tailscale and
        # Gum installation. All eight CLI dependencies are present but fail
        # their live checks; use the existing basic terminal adapter.
        cp "$PROTOCOL_HOME/.local/bin/gh" "$PROTOCOL_HOME/.local/bin/tailscale"
        if [[ "$state" == expired ]]; then
            printf '%s\n' '{"claudeAiOauth":{"accessToken":"fixture-expired-screen-secret","refreshToken":"fixture-refresh-screen-secret","expiresAt":0}}' > "$PROTOCOL_HOME/.claude/.credentials.json"
        else
            printf '%s\n' '{"claudeAiOauth":{"refreshToken":"fixture-refresh-screen-secret"}}' > "$PROTOCOL_HOME/.claude/.credentials.json"
        fi
        output="$PROTOCOL_HOME/auth-screen.stdout"; actual=0
        env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
            HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
            ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" PATH="$PROTOCOL_HOME/.local/bin:/usr/bin:/bin" \
            ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" TERM=dumb \
            bash -c 'source "$1"; has_gum() { return 1; }; show_auth_flow' _ "$PROTOCOL_HOME/.acfs/onboard/onboard.sh" \
            </dev/null > "$output" 2> "$output.stderr" || actual=$?
        if [[ "$actual" == 0 ]] && grep -Fq "claude: state=$state; source=file; remediation=refresh_or_reauthenticate" "$output" &&
            grep -Fq 'Progress: 0/8 services configured or checked' "$output" && grep -Fq '[2] Claude Code' "$output" &&
            [[ "$(wc -l < "$PROTOCOL_HOME/tool-called" | tr -d ' ')" == 4 ]] &&
            ! grep -Fq fixture-expired-screen-secret "$output" "$output.stderr" &&
            ! grep -Fq fixture-refresh-screen-secret "$output" "$output.stderr"; then
            harness_pass "normal auth screen puts $state installed Claude in attention menu without counting it ready"
        else harness_fail "normal auth screen puts $state installed Claude in attention menu without counting it ready" "exit=$actual"; fi
    done
}

test_credential_oauth_snapshot_size_and_expiry_share_one_read() {
    credential_report_setup credential-expiry-one-snapshot
    local output="$PROTOCOL_HOME/snapshot.stdout" actual=0
    printf '%s\n' '{"access_token":"fixture-first-snapshot-secret","expiry_date":0}' > "$PROTOCOL_HOME/first.json"
    printf '%s\n' '{"access_token":"fixture-second-snapshot-secret","expiry_date":4102444800000}' > "$PROTOCOL_HOME/second.json"
    # The second producer response is beyond the limit. The old preflight-size
    # read accepted it because it measured the first, smaller response instead.
    head -c 1048577 /dev/zero | tr '\0' ' ' >> "$PROTOCOL_HOME/second.json"
    printf '0\n' > "$PROTOCOL_HOME/read-count"
    cat > "$PROTOCOL_HOME/producer-head" <<'EOF'
#!/usr/bin/env bash
count="$(cat "$ACFS_CREDENTIAL_PRODUCER_HOME/read-count")"
count=$((count + 1))
printf '%s\n' "$count" > "$ACFS_CREDENTIAL_PRODUCER_HOME/read-count"
file="$ACFS_CREDENTIAL_PRODUCER_HOME/first.json"
[[ "$count" == 1 ]] || file="$ACFS_CREDENTIAL_PRODUCER_HOME/second.json"
/usr/bin/head -c 1048577 -- "$file"
EOF
    chmod +x "$PROTOCOL_HOME/producer-head"
    ACFS_CREDENTIAL_PRODUCER_HOME="$PROTOCOL_HOME" bash -c '
        source "$1"
        services_setup_system_binary_path() {
            if [[ "$1" == head ]]; then printf "%s/producer-head\n" "$ACFS_CREDENTIAL_PRODUCER_HOME"
            else printf "/usr/bin/%s\n" "$1"; fi
        }
        services_setup_credential_file_state "$2/first.json" "" /usr/bin/jq gemini
    ' _ "$SERVICES_SETUP_SH" "$PROTOCOL_HOME" > "$output" 2> "$output.stderr" || actual=$?
    if [[ "$actual" == 0 && "$(cat "$output")" == expired && "$(cat "$PROTOCOL_HOME/read-count")" == 1 ]] &&
        ! grep -Fq fixture- "$output" "$output.stderr"; then
        harness_pass "credential byte bound and expiry decision use one captured producer snapshot"
    else harness_fail "credential byte bound and expiry decision use one captured producer snapshot" "exit=$actual"; fi
}

test_credential_vault_annotations_and_required_presence() {
    local service="" output="" actual=0 vault_env=""
    for service in claude codex antigravity gemini vercel supabase wrangler; do
        credential_report_setup "credential-vault-$service"
        output="$PROTOCOL_HOME/vault-required.json"; actual=0
        vault_env="ACFS_${service^^}_VAULT_REF"
        env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u GEMINI_API_KEY -u GOOGLE_API_KEY -u VERCEL_TOKEN -u SUPABASE_ACCESS_TOKEN -u CLOUDFLARE_API_TOKEN \
            "$vault_env=vault://secret/fixture-private-vault-path#fixture-private-field" \
            TARGET_USER="$(id -un)" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
            ACFS_PROTOCOL_POISON_MARKER="$PROTOCOL_HOME/tool-called" \
            bash -x "$SERVICES_SETUP_SH" --credential-status --require "$service" > "$output" 2> "$output.stderr" || actual=$?
        if [[ "$actual" == 1 ]] && jq -e --arg service "$service" '.summary.required_unmet == 1 and
            (.services[] | select(.service == $service) | .state == "vault_backed" and .source == "vault" and
                .authentication == "unverified" and .remediation == "resolve_vault_reference")' "$output" >/dev/null &&
            ! grep -Fq fixture-private- "$output" "$output.stderr" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
            harness_pass "$service Vault metadata is redacted and cannot satisfy required credentials"
        else harness_fail "$service Vault metadata is redacted and cannot satisfy required credentials" "exit=$actual"; fi
    done
}

test_credential_vault_metadata_agrees_across_consumers() {
    credential_doctor_setup credential-vault-consumers
    local output="$PROTOCOL_HOME/onboard-vault.stdout" actual=0
    export ACFS_CLAUDE_VAULT_REF='vault://secret/fixture-private-vault-path#fixture-private-field'
    if ! credential_report_run 0 || ! credential_doctor_run FIXTURE_CONTROL=trace ||
        ! credential_support_run 0 "$REPO_ROOT" FIXTURE_CONTROL=trace FIXTURE_NO_REDACT=true; then
        unset ACFS_CLAUDE_VAULT_REF
        harness_fail "Vault actual collector/doctor/support execution"; return
    fi
    credential_onboard_setup credential-vault-consumers
    env HOME="$PROTOCOL_HOME" TARGET_HOME="$PROTOCOL_HOME" ACFS_HOME="$PROTOCOL_HOME/.acfs" \
        ACFS_SYSTEM_STATE_FILE="$PROTOCOL_HOME/no-system-state.json" \
        bash -c 'source "$1"; show_credential_status' _ "$PROTOCOL_HOME/.acfs/onboard/onboard.sh" > "$output" 2> "$output.stderr" || actual=$?
    if [[ "$actual" == 0 ]] && credential_onboard_run 0 onboard-vault &&
        jq -e --slurpfile canonical "$CREDENTIAL_REPORT_OUTPUT" '.services == $canonical[0].services and .capture.status == "pass"' \
            "$CREDENTIAL_SUPPORT_BUNDLE/credential_status.json" >/dev/null &&
        jq -e --slurpfile canonical "$CREDENTIAL_REPORT_OUTPUT" '.services == $canonical[0].services' "$CREDENTIAL_ONBOARD_OUTPUT" >/dev/null &&
        jq -e '.checks[] | select(.id == "credential.source.claude") | .status == "warn" and (.details | contains("state=vault_backed"))' "$DOCTOR_CREDENTIAL_OUTPUT" >/dev/null &&
        grep -Fq 'claude: state=vault_backed; source=vault; remediation=resolve_vault_reference' "$output" &&
        ! grep -Fq fixture-private- "$output" "$output.stderr" "$CREDENTIAL_ONBOARD_OUTPUT" "$DOCTOR_CREDENTIAL_OUTPUT" "$DOCTOR_CREDENTIAL_OUTPUT.stderr" &&
        ! grep -RFq fixture-private- "$CREDENTIAL_SUPPORT_BUNDLE" && [[ ! -e "$PROTOCOL_HOME/tool-called" ]]; then
        harness_pass "Vault canonical metadata agrees across actual services/doctor/support/onboarding without lookup or path leaks"
    else harness_fail "Vault canonical metadata agrees across actual services/doctor/support/onboarding without lookup or path leaks"; fi
    unset ACFS_CLAUDE_VAULT_REF
}

test_credential_codex_home_report_override() {
    credential_report_setup credential-codex-home
    mkdir -p "$PROTOCOL_HOME/custom-codex" "$PROTOCOL_HOME/.codex"
    printf '%s\n' '{"tokens":{"access_token":"fixture-private-codex-key"}}' > "$PROTOCOL_HOME/custom-codex/auth.json"
    printf '%s\n' '{"tokens":{"access_token":"your_token"}}' > "$PROTOCOL_HOME/.codex/auth.json"
    if credential_report_run 0 CODEX_HOME="$PROTOCOL_HOME/custom-codex" &&
        jq -e '.services[] | select(.service == "codex") | .state == "file_configured" and .source == "file"' "$CREDENTIAL_REPORT_OUTPUT" >/dev/null &&
        ! grep -Fq fixture-private- "$CREDENTIAL_REPORT_OUTPUT"; then
        harness_pass "canonical Codex collector honors CODEX_HOME over default cached placeholder"
    else harness_fail "canonical Codex collector honors CODEX_HOME over default cached placeholder"; fi
}

run_credential_vault_tests() {
    test_credential_vault_annotations_and_required_presence
    test_credential_vault_metadata_agrees_across_consumers
    test_credential_codex_home_report_override
}

main() {
    if [[ ( "${1:-}" == "--status-protocol-only" || "${1:-}" == "--ubs-regressions-only" || "${1:-}" == "--credential-report-only" || "${1:-}" == "--credential-antigravity-only" || "${1:-}" == "--credential-support-only" || "${1:-}" == "--credential-doctor-only" || "${1:-}" == "--fresh-input-only" || "${1:-}" == "--credential-onboard-only" || "${1:-}" == "--credential-expiry-only" || "${1:-}" == "--credential-vault-only" ) && -n "${ACFS_STATUS_PROTOCOL_TEST_ARTIFACTS_DIR:-}" ]]; then
        HARNESS_ARTIFACT_DIR="$ACFS_STATUS_PROTOCOL_TEST_ARTIFACTS_DIR"
    fi
    harness_init "ACFS Changelog/Export/Status Tests"

    if [[ "${1:-}" == "--session-dispatch-only" ]]; then
        harness_section "Session command dispatch"
        test_doctor_subcommand_help_flags_exit_zero
        test_doctor_session_help_anywhere_never_exports
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--credential-vault-only" ]]; then
        harness_section "Vault credential metadata integration"
        run_credential_vault_tests
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--credential-expiry-only" ]]; then
        harness_section "OAuth lifecycle integration"
        run_credential_expiry_tests
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--credential-onboard-only" ]]; then
        harness_section "Onboarding credential integration"
        run_credential_onboard_tests
        test_onboard_auth_checks_use_installed_target_home_under_root_home
        test_onboard_auth_checks_find_target_binaries_outside_current_path
        test_onboard_auth_checks_reject_placeholder_credentials
        test_onboard_auth_checks_reject_unresolved_shell_config_credentials
        test_onboard_auth_checks_ignore_poisoned_current_path_and_env_bin_dir
        test_onboard_auth_checks_ignore_other_user_home_bin_dir_from_state
        test_onboard_auth_checks_use_explicit_target_user_when_no_authoritative_runtime_home_exists
        test_onboard_auth_checks_do_not_fall_back_to_current_home_when_explicit_target_user_is_unresolved
        test_onboard_antigravity_auth_respects_antigravity_home_override
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--fresh-input-only" ]]; then
        harness_section "Fresh input-boundary regressions"
        run_fresh_input_tests
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--credential-doctor-only" ]]; then
        harness_section "Doctor credential integration"
        run_credential_doctor_tests
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--credential-support-only" ]]; then
        harness_section "Credential support integration"
        run_credential_support_tests
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--credential-report-only" ]]; then
        harness_section "Offline credential provenance"
        run_credential_report_tests
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--credential-antigravity-only" ]]; then
        harness_section "Antigravity credential provenance"
        run_credential_antigravity_tests
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--ubs-regressions-only" ]]; then
        harness_section "UBS finding regression coverage"
        test_services_setup_setup_flows_tolerate_unset_status_keys || true
        test_continue_failed_state_prints_resume_hint || true
        test_selected_system_binary_resolvers_reject_pathlike_names || true
        run_status_protocol_tests
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--status-protocol-only" ]]; then
        harness_section "Editor status protocol"
        run_status_protocol_tests
        harness_summary
        return
    fi

    if [[ "${1:-}" == "--dashboard-only" ]]; then
        harness_section "Dashboard"
        run_dashboard_tests
        harness_summary
        return
    fi

    if ! command -v jq >/dev/null 2>&1; then
        harness_warn "jq not available — skipping JSON validation tests"
    fi

    harness_section "Changelog"
    test_changelog_json_is_valid || true
    test_changelog_reads_dates_from_linked_headers || true
    test_changelog_defaults_to_last_updated || true
    test_changelog_shows_what_the_last_update_brought || true
    test_changelog_rejects_invalid_duration || true
    test_changelog_accepts_documented_since_forms || true

    harness_section "Editor status protocol"
    run_status_protocol_tests

    harness_section "Services Setup"
    run_credential_report_tests
    run_credential_antigravity_tests
    run_credential_support_tests
    run_credential_doctor_tests
    run_fresh_input_tests
    run_credential_onboard_tests
    run_credential_expiry_tests
    run_credential_vault_tests
    test_services_setup_prefers_target_home_libs_under_root_home || true
    test_services_setup_runs_target_user_commands_with_target_home || true
    test_services_setup_rejects_invalid_target_user_before_sudo || true
    test_services_setup_globals_are_initialized_under_set_u || true
    test_services_setup_repairs_stale_explicit_target_home_from_passwd || true
    test_services_setup_setup_flows_tolerate_unset_status_keys || true
    test_services_setup_find_user_bin_checks_system_paths || true
    test_services_setup_find_user_bin_ignores_other_user_home_bin_dir_override || true
    test_services_setup_repairs_invalid_bun_bin_from_target_user_paths || true
    test_services_setup_init_target_context_repairs_stale_other_user_bun_bin || true
    test_services_setup_cloud_clis_use_find_user_bin || true
    test_services_setup_help_wins_over_action_flags || true

    harness_section "Stack"
    test_stack_is_installed_handles_unknown_tool_under_set_u || true
    test_stack_is_installed_ignores_current_shell_only_path_entries || true
    test_stack_target_has_command_finds_target_user_local_claude || true
    test_stack_target_home_ignores_invalid_explicit_target_home_before_passwd_fallback || true
    test_stack_target_command_path_ignores_other_user_home_bin_dir_override || true
    test_stack_target_home_prefers_current_home_over_current_shell_only_getent || true
    test_stack_agent_mail_cli_path_ignores_current_shell_only_am || true
    test_stack_agent_mail_ready_ignores_current_shell_only_am || true
    test_stack_run_as_user_prefers_system_bins_over_current_shell_path || true

    harness_section "Notification Helpers"
    test_notify_uses_target_home_for_config_and_state_when_home_is_relative || true
    test_notify_header_helpers_sanitize_control_characters || true
    test_webhook_reads_config_from_target_home_when_home_is_relative || true
    test_webhook_payload_rejects_non_ip_public_ip_response || true
    test_webhook_public_ip_accepts_valid_ips_only || true
    test_webhook_payload_defaults_missing_summary_timestamp || true
    test_webhook_generic_payload_reports_phases_and_failure || true
    test_acfs_notify_uses_resolved_curl_path || true
    test_notifications_cli_uses_target_home_when_home_is_relative || true
    test_notifications_cli_source_preserves_shell_options || true
    test_notifications_cli_sanitizes_headers_before_curl || true
    test_notifications_cli_reports_config_write_failure_when_sourced || true
    test_notifications_cli_keeps_a_last_line_without_a_newline || true
    test_notifications_cli_rejects_unsafe_topic_and_server_values || true
    test_notifications_cli_help_never_sends_or_writes || true
    test_notifications_cli_rejects_stray_options_before_sending || true
    test_notifications_cli_entrypoint_send_help_shows_usage || true

    harness_section "Autofix"
    test_autofix_uses_target_home_for_state_dir_when_home_is_relative || true
    test_autofix_repairs_stale_target_home_for_state_dir_from_passwd || true
    test_autofix_existing_detects_target_home_install_when_home_is_relative || true
    test_autofix_existing_ignores_lock_and_log_only_acfs_dir || true
    test_autofix_existing_reads_target_home_version_under_root_home || true
    test_autofix_existing_prefers_target_home_over_poisoned_acfs_home || true
    test_autofix_existing_backup_preserves_distinct_relative_paths || true
    test_autofix_existing_clean_reinstall_records_manifest_backups || true
    test_autofix_existing_clean_reinstall_aborts_when_recording_fails || true
    test_autofix_existing_clean_reinstall_aborts_when_backup_root_creation_fails || true
    test_autofix_existing_clean_reinstall_aborts_when_state_relocation_fails || true
    test_autofix_existing_clean_reinstall_restores_backup_after_artifact_removal_failure || true
    test_autofix_existing_clean_reinstall_preserves_journal_when_artifact_recovery_fails || true
    test_autofix_existing_clean_reinstall_recovery_preserves_preexisting_journal || true
    test_autofix_existing_drop_changes_since_restores_original_journals_on_late_replace_failure || true
    test_autofix_existing_backup_uses_unique_dir_when_timestamp_collides || true
    test_autofix_existing_backup_avoids_broken_symlink_collision || true
    test_autofix_existing_backup_fsyncs_manifest_and_parent_dir || true
    test_autofix_existing_restore_from_backup_fsyncs_restored_path || true
    test_autofix_existing_backup_cleans_partial_dir_after_copy_failure || true
    test_autofix_existing_artifacts_include_global_wrapper || true
    test_autofix_existing_backup_preserves_symlink_artifacts || true
    test_autofix_existing_handles_broken_symlink_artifacts || true
    test_autofix_existing_clean_shell_configs_records_changes || true
    test_autofix_existing_clean_shell_configs_preserves_symlinked_config || true
    test_autofix_existing_clean_shell_configs_preserves_owner_before_move || true
    test_autofix_existing_clean_shell_configs_restores_file_when_recording_fails || true
    test_autofix_existing_update_path_entries_restores_file_when_recording_fails || true
    test_autofix_existing_update_path_entries_restores_symlink_target_when_recording_fails || true
    test_autofix_existing_update_path_entries_repairs_legacy_acfs_marker_missing_atuin || true
    test_autofix_existing_update_path_entries_repairs_zprofile_and_ignores_commented_atuin || true
    test_autofix_existing_legacy_config_migration_undo_handles_quoted_paths || true
    test_autofix_existing_legacy_config_migration_undo_cleans_created_dirs || true
    test_autofix_existing_legacy_json_migration_undo_handles_quoted_paths || true
    test_autofix_existing_legacy_config_migration_record_failure_cleans_created_dirs || true
    test_autofix_existing_run_migrations_rolls_back_earlier_steps_on_late_failure || true
    test_autofix_existing_upgrade_journal_names_what_happened || true
    test_autofix_existing_upgrade_restores_version_when_path_repair_fails || true
    test_autofix_existing_upgrade_recovers_path_failure_under_errexit || true
    test_autofix_existing_upgrade_preserves_journal_when_path_recovery_is_incomplete || true
    test_autofix_existing_upgrade_write_failure_cleans_new_acfs_home || true
    test_autofix_existing_upgrade_version_backup_failure_rolls_back_migrations || true
    test_autofix_existing_upgrade_record_failure_rolls_back_migrations_and_path_updates || true
    test_autofix_existing_upgrade_record_failure_cleans_new_acfs_home || true
    test_autofix_existing_upgrade_restores_version_when_recording_fails || true
    test_autofix_existing_clean_shell_configs_allows_empty_result || true
    test_autofix_existing_clean_reinstall_restores_backup_after_shell_cleanup_failure || true
    test_autofix_existing_clean_reinstall_recovers_shell_failure_under_errexit || true
    test_autofix_existing_clean_reinstall_preserves_journal_when_shell_cleanup_recovery_fails || true
    test_autofix_existing_clean_reinstall_preserves_journal_when_shell_file_recovery_is_incomplete || true
    test_autofix_existing_remove_artifacts_propagates_rm_failures || true

    harness_section "Export Config"
    test_export_config_json_is_valid || true
    test_export_config_uses_installed_layout_under_root_home || true
    test_export_config_uses_explicit_target_home_when_state_is_missing || true
    test_export_config_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved || true
    test_export_config_augment_path_ignores_other_user_home_bin_dir || true
    test_export_config_installed_script_ignores_poisoned_explicit_acfs_home || true
    test_export_config_uses_system_state_when_user_state_missing || true
    test_export_config_uses_system_state_target_home_when_getent_unavailable || true
    test_export_config_repo_local_ignores_poisoned_explicit_acfs_home || true
    test_export_config_repo_local_prefers_system_state_target_user_over_stale_installed_state || true
    test_export_config_can_be_sourced_without_mutating_caller_env || true
    test_export_config_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home || true
    test_export_config_ignores_relative_home_state_trap || true
    test_export_config_does_not_infer_target_home_from_markerless_acfs_home || true

    harness_section "Status"
    test_status_rejects_unknown_flags || true
    test_status_plain_output_avoids_ansi_when_not_tty || true
    test_status_reports_last_updated_timestamp || true
    test_status_last_update_tracks_completed_update_runs || true
    test_status_resolves_the_bin_dir_once_per_run || true
    test_status_errors_on_malformed_state_json || true
    test_status_uses_installed_layout_under_root_home || true
    test_status_uses_explicit_target_home_when_state_is_missing || true
    test_status_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved || true
    test_status_ignores_current_shell_only_binaries || true
    test_status_binary_path_ignores_other_user_home_bin_dir_from_state || true
    test_status_uses_persisted_bin_dir_over_poisoned_env_bin_dir || true
    test_status_prefers_resolved_install_state_over_stale_system_state_for_target_context || true
    test_status_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home || true
    test_status_uses_system_state_when_user_state_missing || true
    test_status_uses_system_state_target_home_when_getent_unavailable || true
    test_status_repo_local_ignores_poisoned_explicit_acfs_home || true
    test_status_repo_local_prefers_system_state_target_user_over_stale_installed_state || true
    test_status_can_be_sourced_without_running_main || true
    test_status_ignores_relative_home_state_trap || true

    harness_section "Changelog Root Context"
    test_changelog_uses_installed_layout_under_root_home || true
    test_changelog_uses_system_state_when_user_state_missing || true
    test_changelog_uses_system_state_target_home_when_getent_unavailable || true
    test_changelog_uses_explicit_target_home_when_state_is_missing || true
    test_changelog_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved || true
    test_changelog_repo_local_ignores_poisoned_explicit_acfs_home || true
    test_changelog_ignores_relative_home_trap || true
    test_changelog_can_be_sourced_without_leaking_install_context || true
    test_changelog_sourced_helper_uses_cached_current_home_when_runtime_home_is_poisoned || true

    harness_section "Continue"
    test_continue_uses_installed_layout_under_root_home || true
    test_continue_uses_system_state_target_home_when_getent_unavailable || true
    test_continue_uses_explicit_target_home_when_state_is_missing || true
    test_continue_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved || true
    test_continue_ignores_relative_home_state_trap || true
    test_continue_ignores_generic_install_process_matches || true
    test_continue_failed_state_beats_runtime_probe || true
    test_continue_failed_state_prints_resume_hint || true
    test_continue_reports_installed_layout_log_locations || true
    test_continue_live_log_hint_uses_installed_layout_log_dir || true
    test_continue_can_be_sourced_without_leaking_install_context || true
    test_continue_sourced_helper_uses_cached_current_home_when_runtime_home_is_poisoned || true
    test_other_sourced_helpers_use_cached_current_home_when_runtime_home_is_poisoned || true
    test_continue_scans_nonstandard_homes_via_getent || true

    harness_section "Dashboard"
    run_dashboard_tests

    harness_section "Cheatsheet"
    test_state_library_ignores_relative_home_target_resolution || true
    test_smoke_test_ignores_relative_home_target_resolution || true
    test_smoke_test_does_not_guess_target_home_from_username || true
    test_smoke_test_can_be_sourced_without_leaking_install_context || true
    test_smoke_test_run_preserves_caller_path_when_sourced || true
    test_smoke_binary_path_prefers_persisted_bin_dir_over_poisoned_env_bin_dir || true
    test_smoke_binary_path_ignores_other_user_home_bin_dir_from_state || true
    test_smoke_installed_script_ignores_poisoned_explicit_acfs_home || true
    test_smoke_repo_local_ignores_poisoned_explicit_acfs_home || true
    test_smoke_prefers_explicit_acfs_home_over_stale_system_state_for_target_context || true
    test_smoke_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home || true
    test_smoke_bootstrap_uses_system_state_target_home_when_getent_unavailable || true
    test_smoke_bootstrap_reads_state_with_poisoned_path || true
    test_smoke_bootstrap_recovers_local_passwd_when_getent_is_broken || true
    test_smoke_bootstrap_ignores_poisoned_current_user_env_and_path_tools || true
    test_cheatsheet_uses_installed_layout_and_target_path_under_root_home || true
    test_cheatsheet_ignores_other_user_home_bin_dir_from_state || true
    test_cheatsheet_copy_install_uses_target_home_only_system_state || true
    test_cheatsheet_repo_local_ignores_poisoned_explicit_acfs_home || true
    test_cheatsheet_repo_local_prefers_system_state_target_user_over_stale_installed_state || true
    test_cheatsheet_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home || true
    test_cheatsheet_lists_only_real_alias_definitions || true
    test_cheatsheet_can_be_sourced_without_running_main || true
    test_cheatsheet_copy_install_ignores_relative_home_trap || true
    test_cheatsheet_uses_explicit_target_home_when_state_is_missing || true
    test_cheatsheet_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved || true

    harness_section "Info / Support / Onboard"
    test_state_driven_helpers_reject_invalid_target_home_from_state || true
    test_runtime_helpers_do_not_guess_home_paths_from_usernames || true
    test_runtime_helpers_resolve_current_home_from_passwd_when_home_invalid || true
    test_runtime_helpers_prefer_passwd_home_over_mismatched_absolute_home || true
    test_runtime_helpers_ignore_poisoned_current_user_path_tools || true
    test_runtime_helpers_fail_closed_when_current_home_unresolved || true
    test_runtime_helpers_fail_closed_on_invalid_passwd_home_for_target_user || true
    test_info_uses_installed_layout_under_root_home || true
    test_info_next_lesson_follows_lesson_file_numbers || true
    test_info_uses_explicit_target_home_when_state_is_missing || true
    test_info_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved || true
    test_info_uses_system_state_target_home_when_getent_unavailable || true
    test_info_repo_local_ignores_poisoned_explicit_acfs_home || true
    test_info_repo_local_prefers_system_state_target_user_over_stale_installed_state || true
    test_info_prefers_resolved_install_state_over_stale_system_state_for_target_context || true
    test_info_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home || true
    test_info_can_be_sourced_without_mutating_caller_home || true
    test_info_ignores_relative_home_state_trap || true
    test_info_uses_target_user_path_under_root_home || true
    test_info_summary_ignores_current_shell_only_binaries || true
    test_info_binary_path_prefers_persisted_bin_dir_over_poisoned_env_bin_dir || true
    test_info_binary_path_ignores_other_user_home_bin_dir_from_state || true
    test_info_zero_lessons_hides_onboard_prompt_and_explains_state || true
    test_info_reads_skipped_tools_without_jq || true
    test_support_bundle_uses_installed_layout_under_root_home || true
    test_support_bundle_uses_system_state_target_home_when_getent_unavailable || true
    test_support_bundle_repo_local_ignores_poisoned_explicit_acfs_home || true
    test_support_bundle_repo_local_prefers_system_state_target_user_over_stale_installed_state || true
    test_support_bundle_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home || true
    test_support_bundle_uses_explicit_target_home_when_state_is_missing || true
    test_support_bundle_does_not_fall_back_to_current_home_when_explicit_target_is_unresolved || true
    test_support_can_be_sourced_without_running_main || true
    test_onboard_cli_aliases_work_in_zero_lessons_mode || true
    test_onboard_repairs_malformed_progress_before_showing_lesson || true
    test_onboard_accepts_sparse_lesson_numbers || true
    test_onboard_uses_installed_layout_under_root_home || true
    test_onboard_cheatsheet_uses_installed_layout_under_root_home || true
    test_onboard_auth_checks_use_installed_target_home_under_root_home || true
    test_onboard_auth_checks_find_target_binaries_outside_current_path || true
    test_onboard_auth_checks_reject_placeholder_credentials || true
    test_onboard_auth_checks_reject_unresolved_shell_config_credentials || true
    test_onboard_auth_checks_ignore_poisoned_current_path_and_env_bin_dir || true
    test_onboard_auth_checks_ignore_other_user_home_bin_dir_from_state || true
    test_onboard_auth_checks_use_explicit_target_user_when_no_authoritative_runtime_home_exists || true
    test_onboard_auth_checks_do_not_fall_back_to_current_home_when_explicit_target_user_is_unresolved || true
    test_onboard_antigravity_auth_respects_antigravity_home_override || true
    test_onboard_antigravity_auth_rejects_legacy_gemini_credentials_without_agy || true
    test_onboard_copy_install_uses_system_state_under_root_home || true
    test_onboard_copy_install_uses_target_home_only_system_state_under_root_home || true
    test_onboard_repo_local_prefers_system_state_target_user_over_stale_installed_state || true
    test_onboard_repo_local_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home || true
    test_onboard_repo_local_ignores_stale_explicit_runtime_hints_when_system_state_points_to_live_install || true
    test_onboard_can_be_sourced_without_mutating_caller_env || true
    test_onboard_globals_survive_function_scoped_source_under_set_u || true
    test_onboard_copy_install_ignores_relative_home_trap || true

    harness_section "Runtime Helper Libs"
    test_github_api_binary_path_ignores_other_user_home_bin_dir_override || true
    test_nightly_update_ignores_other_user_home_bin_dir_before_preflight_path || true
    test_nightly_update_ignores_stale_explicit_target_home_before_preflight_path || true

    harness_section "Entrypoint Dispatch"
    test_doctor_entrypoint_dispatches_helper_commands || true
    test_doctor_entrypoint_dispatches_zsh_only_commands || true
    test_doctor_dispatch_keeps_caller_path || true
    test_doctor_subcommand_help_flags_exit_zero || true
    test_doctor_session_help_anywhere_never_exports || true
    test_doctor_dispatches_installed_layout_under_root_home || true
    test_doctor_ignores_relative_home_state_trap || true
    test_doctor_uses_system_state_target_home_when_installed_state_is_stale || true
    test_doctor_prefers_target_home_over_poisoned_acfs_home || true
    test_acfs_wrappers_prefer_passwd_home_over_mismatched_absolute_home || true
    test_acfs_wrappers_ignore_poisoned_current_user_path_tools || true
    test_acfs_system_binary_resolvers_cover_usr_local || true
    test_selected_system_binary_resolvers_reject_pathlike_names || true
    test_doctor_manifest_checks_prefer_system_bins_over_current_shell_path || true
    test_doctor_manifest_checks_fail_closed_when_target_home_is_unresolved || true
    test_doctor_manifest_checks_reject_invalid_target_user_before_sudo || true
    test_doctor_root_manifest_checks_run_when_target_home_is_unresolved || true
    test_doctor_deep_optional_probe_ignores_current_shell_only_path_entries || true
    test_acfs_update_wrapper_uses_system_state_target_home_when_getent_unavailable || true
    test_acfs_update_wrapper_repairs_runtime_home_on_direct_exec || true
    test_acfs_update_wrapper_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home || true
    test_acfs_update_wrapper_repo_local_prefers_system_state_target_home_over_stale_explicit_env || true
    test_acfs_update_wrapper_passes_bin_dir_from_state || true
    test_acfs_update_wrapper_prefers_state_bin_dir_over_poisoned_env || true
    test_acfs_update_wrapper_discards_invalid_env_bin_dir_on_direct_exec || true
    test_acfs_update_wrapper_discards_invalid_env_state_file_on_direct_exec || true
    test_acfs_update_wrapper_ignores_relative_home_state_trap || true
    test_acfs_update_wrapper_does_not_guess_current_home_when_target_home_is_unresolved || true
    test_acfs_update_wrapper_refuses_stale_explicit_acfs_home_when_system_state_points_to_live_install || true
    test_acfs_update_wrapper_prefers_explicit_acfs_home_over_current_home_when_system_state_is_missing || true
    test_acfs_update_wrapper_ignores_poisoned_bin_dir_after_runtime_resolution || true
    test_acfs_update_wrapper_ignores_stale_system_state_bin_dir_after_runtime_resolution || true
    test_acfs_update_wrapper_ignores_other_user_home_bin_dir_from_state || true
    test_acfs_update_wrapper_ignores_other_user_home_env_bin_dir_after_runtime_resolution || true
    test_acfs_update_wrapper_ignores_stale_home_adjacent_target_user || true
    test_acfs_update_wrapper_uses_installed_layout_state_context || true
    test_acfs_global_wrapper_uses_system_state_target_home_when_getent_unavailable || true
    test_acfs_global_wrapper_repairs_runtime_home_on_direct_exec || true
    test_acfs_global_wrapper_prefers_live_home_adjacent_acfs_path_over_stale_state_target_home || true
    test_acfs_global_wrapper_runs_direct_when_owner_unknown_but_target_home_known || true
    test_acfs_global_wrapper_passes_bin_dir_from_state || true
    test_acfs_global_wrapper_prefers_state_bin_dir_over_poisoned_env || true
    test_acfs_global_wrapper_discards_invalid_env_bin_dir_on_direct_exec || true
    test_acfs_global_wrapper_discards_invalid_env_state_file_on_direct_exec || true
    test_acfs_global_wrapper_ignores_other_user_home_bin_dir_from_state || true
    test_acfs_global_wrapper_ignores_other_user_home_env_bin_dir_after_runtime_resolution || true
    test_acfs_global_wrapper_ignores_relative_home_state_trap || true
    test_acfs_global_wrapper_does_not_guess_current_home_when_target_home_is_unresolved || true
    test_acfs_global_wrapper_refuses_stale_explicit_acfs_home_when_system_state_points_to_live_install || true
    test_acfs_global_wrapper_prefers_explicit_acfs_home_over_current_home_when_system_state_is_missing || true
    test_acfs_global_wrapper_ignores_poisoned_bin_dir_after_runtime_resolution || true
    test_acfs_global_wrapper_ignores_stale_system_state_bin_dir_after_runtime_resolution || true
    test_acfs_global_wrapper_ignores_stale_home_adjacent_target_user || true
    test_acfs_global_wrapper_uses_installed_layout_state_context || true
    test_doctor_agent_checks_use_target_context_under_root_home || true
    test_doctor_agent_checks_prefer_persisted_bin_dir_over_poisoned_env_bin_dir || true
    test_doctor_agent_checks_ignore_other_user_home_bin_dir_from_state || true
    test_doctor_deep_agent_auth_uses_target_context_under_root_home || true
    test_doctor_deep_gemini_auth_finds_target_google_cloud_sdk_bin_under_root_home || true
    test_doctor_deep_optional_probes_use_target_home_under_root_home || true

    harness_summary
}


main "$@"
