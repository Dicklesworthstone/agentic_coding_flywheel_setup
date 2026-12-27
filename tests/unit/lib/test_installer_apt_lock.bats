#!/usr/bin/env bats
# ============================================================
# Unit tests for installer APT lock timeout handling (bd-9blsl)
# ============================================================

load '../test_helper'

setup() {
    common_setup
}

teardown() {
    common_teardown
}

# Locks the file the way apt and dpkg do, for so many seconds.
hold_lock() {
    python3 -c '
import fcntl, sys, time
lock = open(sys.argv[1], "w")
fcntl.lockf(lock, fcntl.LOCK_EX)
open(sys.argv[1] + ".held", "w").close()
time.sleep(float(sys.argv[2]))
' "$1" "$2" 3>&- &
    until [[ -e "$1.held" ]]; do sleep 0.05; done
}

@test "installer: waits until another program has released the package locks" {
    [[ -r /proc/locks ]] || skip "needs /proc/locks"
    local lock="$BATS_TEST_TMPDIR/lock"
    hold_lock "$lock" 3
    # stat stands in for apt's lock files, which only root can hold.
    run env LOCK="$lock" bash -c '
        set -euo pipefail
        log_info() { printf "%s\n" "$*"; }; log_detail() { log_info "$@"; }; log_warn() { log_info "$@"; }
        stat() { command stat -c %i "$LOCK"; }
        eval "$(sed -n "/^ubuntu_packages_locked() {/,/^}/p; /^ubuntu_wait_for_packages() {/,/^}/p" scripts/lib/ubuntu_upgrade.sh)"
        ubuntu_packages_locked || { echo "the held lock went unnoticed"; exit 1; }
        ubuntu_wait_for_packages
        ! ubuntu_packages_locked || { echo "went on too early"; exit 1; }
        ubuntu_wait_for_packages
    '
    assert_success
    [[ "${lines[0]}" == "Ubuntu is installing its own updates"* ]]
    [[ "${lines[1]}" == "Ubuntu's updates are done" ]]
    [ "${#lines[@]}" -eq 2 ]
}

@test "preflight: Ubuntu's own updates are no reason to stop" {
    [[ -r /proc/locks ]] || skip "needs /proc/locks"
    local lock="$BATS_TEST_TMPDIR/lock" check='
        set -euo pipefail
        preflight_system_binary_path() { echo "/usr/bin/$1"; }
        pass() { echo "pass: $1"; }; warn() { echo "warn: $1"; }; fail() { echo "fail: $1"; }
        stat() { command stat -c %i "$LOCK"; }
        eval "$(sed -n "/^check_apt_lock() {/,/^}/p" scripts/preflight.sh)"
        check_apt_lock
    '
    hold_lock "$lock" 2
    run env LOCK="$lock" bash -c "$check"
    assert_success
    assert_output "warn: Ubuntu is installing updates right now"

    wait
    run env LOCK="$lock" bash -c "$check"
    assert_success
    assert_output "pass: APT: No locks detected"
}

@test "installer: waits for the package locks before it installs jq" {
    local calls="$BATS_TEST_TMPDIR/calls"
    run env CALLS="$calls" bash -c '
        set -euo pipefail
        ACFS_DISTRO_FAMILY=ubuntu
        log_info() { :; }; log_error() { :; }
        acfs_early_sudo_binary_path() { echo env; }
        acfs_early_system_binary_path() { echo fake_apt; }
        acfs_checkpoint_jq_ready() { :; }
        ubuntu_wait_for_packages() { echo wait >> "$CALLS"; }
        env() { "$@"; }
        fake_apt() { echo apt >> "$CALLS"; }
        eval "$(sed -n "/^acfs_install_checkpoint_jq() {/,/^}/p" install.sh)"
        acfs_install_checkpoint_jq
    '
    assert_success
    [[ "$(< "$calls")" == $'wait\napt' ]]
}

@test "installer: ensure_base_deps passes DPkg::Lock::Timeout=600 to apt-get" {
    local fake_bin="$BATS_TEST_TMPDIR/fake_bin"
    mkdir -p "$fake_bin"
    local log_file="$BATS_TEST_TMPDIR/apt_calls.log"

    cat > "$fake_bin/apt-get" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "$log_file"
exit 0
EOF
    chmod +x "$fake_bin/apt-get"
    cat > "$fake_bin/sudo" <<'EOF'
#!/bin/bash
exec "$@"
EOF
    chmod +x "$fake_bin/sudo"

    run env PATH="$fake_bin:$PATH" DRY_RUN="false" FAKE_SUDO="$fake_bin/sudo" bash -c '
        acfs_early_system_binary_path() { echo "$1"; }
        acfs_early_sudo_binary_path() { echo "$FAKE_SUDO"; }
        set_phase() { :; }
        log_step() { :; }
        log_detail() { :; }
        try_step() { shift; "$@"; }
        acfs_use_generated_category() { return 1; }
        acfs_ensure_system_toml_parser() { :; }
        eval "$(sed -n "/^acfs_legacy_module_selected() {/,/^}/p" install.sh)"
        eval "$(sed -n "/^ensure_base_deps() {/,/^}/p" install.sh)"
        ensure_base_deps
    '
    assert_success

    # Verify both update and install calls used -o DPkg::Lock::Timeout=600
    run grep -F "DPkg::Lock::Timeout=600" "$log_file"
    assert_success
    [ "$(grep -c "DPkg::Lock::Timeout=600" "$log_file")" -ge 2 ]
}

@test "installer: canonical manifest apt-get commands wait for the dpkg lock" {
    run bash -c '
        invocations=$(
            sed "s/command -v apt-get//g" "$1" | \
                grep -Ev "^[[:space:]]*(#|skip_message:)" | \
                tr ";|&" "\n" | \
                grep -E "(^|[[:space:]\"-])apt-get([[:space:]]|$)" || true
        )
        count=$(printf "%s\n" "$invocations" | grep -c "apt-get" || true)
        if [[ "$count" -lt 10 ]]; then
            echo "Expected at least 10 apt-get invocations, found $count"
            exit 2
        fi
        printf "%s\n" "$invocations" | grep -v "DPkg::Lock::Timeout=600" || true
    ' _ "$PROJECT_ROOT/acfs.manifest.yaml"
    assert_success
    assert_output ""
}

@test "installer: gum outer timeout leaves time to operate after lock acquisition" {
    local timeout_log="$BATS_TEST_TMPDIR/gum_timeout_calls.log"
    local apt_log="$BATS_TEST_TMPDIR/gum_apt_calls.log"
    local fake_bin="$BATS_TEST_TMPDIR/gum_bin"
    local real_timeout
    real_timeout="$(command -v timeout)"
    mkdir -p "$fake_bin"

    # The parent supervisor execs its command, so these are executable fixtures
    # rather than shell functions. All package/repository operations are inert;
    # Bash, env, setsid and GNU timeout execute normally.
    cat > "$fake_bin/fixture-command" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "${0##*/}" in
    curl) printf 'fixture-key\n' ;;
    gpg|tee) cat >/dev/null ;;
    mkdir|rm) : ;; # Retain the test-owned output file for inspection.
    mktemp)
        [[ $# -eq 1 && "$1" == /tmp/acfs-early-apt.* ]] || exit 98
        exec /usr/bin/mktemp "$TEST_FIXTURE_BIN/output.XXXXXXXX"
        ;;
    sudo) exec "$@" ;;
    timeout)
        [[ "$1" == --kill-after=10 && "$2" == 300 ]] || exit 98
        printf '%s\n' "$2" >> "$TEST_TIMEOUT_LOG"
        exec "$TEST_REAL_TIMEOUT" "$@"
        ;;
    apt-get)
        [[ "${DEBIAN_FRONTEND:-}" == noninteractive ]] || exit 97
        printf '%s\n' "$*" >> "$TEST_APT_LOG"
        [[ "$*" == *"DPkg::Lock::Timeout=120"* ]] || exit 98
        ;;
    *) exit 99 ;;
esac
EOF
    chmod +x "$fake_bin/fixture-command"
    local fixture_name
    for fixture_name in curl gpg tee mkdir rm mktemp sudo timeout apt-get; do
        ln -s fixture-command "$fake_bin/$fixture_name"
    done

    # Exercise the actual bootstrap function with inert commands. This checks
    # the timeout and lock-wait budgets independently of sudo/session ordering.
    run env TEST_TIMEOUT_LOG="$timeout_log" TEST_APT_LOG="$apt_log" \
        TEST_FIXTURE_BIN="$fake_bin" TEST_REAL_TIMEOUT="$real_timeout" \
        TMPDIR="$BATS_TEST_TMPDIR" bash -c '
        set -euo pipefail
        ACFS_DISTRO_FAMILY=ubuntu
        ACFS_EARLY_CURL_ARGS=()
        DRY_RUN=false
        PRINT_MODE=false
        HAS_GUM=false
        _acfs_os_release_field() { printf "24.04\n"; }
        acfs_early_system_binary_path() {
            case "$1" in
                gum) return 1 ;;
                bash|env|sleep|setsid) command -v "$1" ;;
                *) printf "%s/%s\n" "$TEST_FIXTURE_BIN" "$1" ;;
            esac
        }
        acfs_early_sudo_binary_path() { printf "%s/sudo\n" "$TEST_FIXTURE_BIN"; }
        eval "$(sed -n "/^acfs_wait_early_apt() {/,/^}/p" install.sh)"
        eval "$(sed -n "/^acfs_run_early_apt() {/,/^}/p" install.sh)"
        eval "$(sed -n "/^install_gum_early() {/,/^}/p" install.sh)"
        install_gum_early
        [[ "$HAS_GUM" == true ]]
    '
    assert_success
    [ "$(grep -c '^300$' "$timeout_log")" -eq 2 ]
    [ "$(wc -l < "$timeout_log")" -eq 2 ]
    [ "$(grep -c 'DPkg::Lock::Timeout=120 update ' "$apt_log")" -eq 1 ]
    [ "$(grep -c 'DPkg::Lock::Timeout=120 install ' "$apt_log")" -eq 1 ]
    [ "$(wc -l < "$apt_log")" -eq 2 ]
}

@test "installer: Agent Mail service migration never hard-kills a live owner" {
    run grep -F 'kill -9 "$existing_pid"' install.sh acfs.manifest.yaml
    assert_failure

    run grep -F 'did not stop after SIGTERM; refusing a hard kill' install.sh acfs.manifest.yaml
    assert_success

    run grep -F 'systemctl --user show agent-mail.service -p MainPID --value' install.sh acfs.manifest.yaml
    assert_success
}

@test "installer: install_github_cli passes DPkg::Lock::Timeout=600 to apt-get" {
    local fake_bin="$BATS_TEST_TMPDIR/fake_bin"
    mkdir -p "$fake_bin"
    local log_file="$BATS_TEST_TMPDIR/apt_calls.log"

    cat > "$fake_bin/apt-get" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "$log_file"
exit 0
EOF
    chmod +x "$fake_bin/apt-get"

    run env PATH="$fake_bin:$PATH" DRY_RUN="false" SUDO="" bash -c '
        log_detail() { :; }
        eval "$(sed -n "/^install_github_cli() {/,/^}/p" install.sh)"
        install_github_cli
    '
    assert_success

    run grep -F "DPkg::Lock::Timeout=600" "$log_file"
    assert_success
}

@test "installer: all apt-get invocations in install.sh pass DPkg::Lock::Timeout=600" {
    # Scan install.sh for any apt-get command lines (excluding comments, echo/printf logs, dry-run echoes, and command existence checks)
    run bash -c '
        grep -w "apt-get" install.sh | \
            grep -v "^[[:space:]]*#" | \
            grep -v "^[[:space:]]*\[\[" | \
            grep -v "echo " | \
            grep -v "printf " | \
            grep -v "command -v" | \
            grep -v "acfs_early_system_binary_path" | \
            grep -v "dry-run:" | \
            grep -v "log_warn" | \
            grep -v "log_error" | \
            grep -v "DPkg::Lock::Timeout=600" || true
    '
    assert_success
    assert_output ""
}

@test "installer: sourced apt libraries pass DPkg::Lock::Timeout=600" {
    run bash -c '
        grep "apt-get" \
            scripts/lib/autofix_unattended.sh \
            scripts/lib/doctor_fix.sh \
            scripts/lib/gum_ui.sh \
            scripts/lib/tailscale.sh \
            scripts/lib/ubuntu_upgrade.sh | \
            grep -v "^[^:]*:[[:space:]]*#" | \
            grep -v "log_" | \
            grep -v "doctor_fix_log" | \
            grep -v "pgrep" | \
            grep -v "command -v" | \
            grep -v "binary_path" | \
            grep -v "DPkg::Lock::Timeout=600" || true
    '
    assert_success
    assert_output ""
}
