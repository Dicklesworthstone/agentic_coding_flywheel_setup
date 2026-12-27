#!/usr/bin/env bats
# ============================================================
# Unit tests for Ubuntu upgrade resume continuation script
# Verifies remote installer staging before root execution (bd-6cwfe)
# ============================================================

load '../test_helper'

setup() {
    common_setup
    source_lib "logging"
    source_lib "state"
    source_lib "ubuntu_upgrade"

    # Provide a stub systemctl in PATH for unprivileged test environments
    local stub_bin="$BATS_TEST_TMPDIR/stub_bin"
    mkdir -p "$stub_bin"
    cat > "$stub_bin/systemctl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$stub_bin/systemctl"
    export PATH="$stub_bin:$PATH"
}

teardown() {
    common_teardown
}

@test "upgrade warning shows the continuation for the actual confirmation mode" {
    ubuntu_get_version_string() { echo "24.04"; }
    ubuntu_calculate_upgrade_path() { echo "26.04"; }
    UBUNTU_TARGET_VERSION=26.04

    YES_MODE=false
    run ubuntu_show_upgrade_warning
    assert_success
    [[ "$output" == *"sudo /bin/bash -p /var/lib/acfs/upgrade_resume.sh --continue-install"* ]]
    [[ "$output" != *"The same command follows it."* ]]
    [[ "$output" == *"can't be undone"*"snapshot"* ]]

    YES_MODE=true
    run ubuntu_show_upgrade_warning
    assert_success
    [[ "$output" == *"can't be undone"*"snapshot"* ]]
    [[ "$output" == *"sudo journalctl -t acfs -o cat -f"*"The same command follows it."* ]]
    [[ "$output" != *"--continue-install"* ]]
}

@test "network check: refused folder listings are not a dead network" {
    # Like most servers of archive.ubuntu.com: files load, "/" and listings get a 403.
    cat > "$BATS_TEST_TMPDIR/stub_bin/curl" <<'EOF'
#!/usr/bin/env bash
case "${!#}" in
    http*/ubuntu/dists/*/InRelease) exit 0 ;;
    *) echo "curl: (22) The requested URL returned error: 403" >&2; exit 22 ;;
esac
EOF
    chmod +x "$BATS_TEST_TMPDIR/stub_bin/curl"

    run ubuntu_check_network
    assert_success
}

@test "network check: a dead network stops the upgrade and says why" {
    cat > "$BATS_TEST_TMPDIR/stub_bin/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl: (6) Could not resolve host: archive.ubuntu.com" >&2
exit 6
EOF
    chmod +x "$BATS_TEST_TMPDIR/stub_bin/curl"

    run ubuntu_check_network
    assert_failure
    [[ "$output" == *"Cannot reach archive.ubuntu.com"*"Could not resolve host"* ]]
}

@test "login message: the frame stays straight in the boot service's C locale" {
    eval "$(declare -f upgrade_update_motd | sed "s|/etc/update-motd.d/00-acfs-upgrade|$BATS_TEST_TMPDIR/motd|")"
    local message=""
    for message in "Upgrading: 22.04 → 24.04" \
        "Rebooting to apply kernel updates → then the upgrade from 22.04 to 24.04 goes on"; do
        LC_ALL=C upgrade_update_motd "$message"
        run python3 - "$BATS_TEST_TMPDIR/motd" <<'EOF'
import re, subprocess, sys
shown = subprocess.run(["bash", sys.argv[1]], capture_output=True, check=True, env={"LC_ALL": "C", "PATH": "/usr/bin:/bin"})
lines = [line for line in re.sub(r"\x1b\[[0-9;]*m", "", shown.stdout.decode()).splitlines() if line]
print("\n".join(lines))
sys.exit({len(line) for line in lines} != {64})
EOF
        assert_success
        [[ "$output" == *"→"*"sudo journalctl -t acfs -o cat -f"* ]]
    done
}

@test "continue_install: template does not contain streaming curl pipe" {
    # Code only: a comment may mention the original curl|bash run.
    run grep -nE '^[^#]*curl[^#]*\|\s*bash' "$PROJECT_ROOT/scripts/lib/ubuntu_upgrade.sh"
    assert_failure
    assert_output ""
}

@test "upgrade_setup_infrastructure: generates continue_install with staging and cleanup trap" {
    local source_dir="$BATS_TEST_TMPDIR/source"
    local resume_dir="$BATS_TEST_TMPDIR/resume_dir"
    mkdir -p "$source_dir/scripts/lib" "$source_dir/scripts/templates" "$resume_dir"
    touch "$source_dir/scripts/lib/upgrade_resume.sh"
    cat > "$source_dir/scripts/templates/acfs-upgrade-resume.service" <<'EOF'
[Unit]
Description=Test Service
[Service]
ExecStart=/bin/true
EOF

    # Stub cp to avoid writing to /etc/systemd/system in unit test
    cp() {
        if [[ "$*" == *"/etc/systemd/system"* ]]; then
            return 0
        fi
        command cp "$@"
    }

    ACFS_RESUME_DIR="$resume_dir" \
    TARGET_USER="root" \
    ACFS_REPO_OWNER="Dicklesworthstone" \
    ACFS_REPO_NAME="agentic_coding_flywheel_setup" \
    ACFS_REF="main" \
    upgrade_setup_infrastructure "$source_dir" "--interactive-resume" "--mode" "vibe"

    source "$resume_dir/continue_context.env"
    [[ "$CONTINUE_REQUIRES_TTY" == true ]]
    local continue_script="$resume_dir/continue_install.sh"
    [[ -f "$continue_script" ]]
    [[ -x "$continue_script" ]]

    # Verify script content
    run grep -F "STAGED_INSTALLER=" "$continue_script"
    assert_success

    run grep -F "trap cleanup_staged_installer" "$continue_script"
    assert_success

    run grep -F "chmod 0444" "$continue_script"
    assert_success

    # Confirmed in a terminal, so the wrapper decides about the login message.
    run grep -F "update-motd.d" "$continue_script"
    assert_failure
}

@test "continue_install: replays the installation checkpoint and arguments from before the upgrade" {
    local source_dir="$BATS_TEST_TMPDIR/source"
    local resume_dir="$BATS_TEST_TMPDIR/resume_dir"
    local marker="$BATS_TEST_TMPDIR/local_installer_executed"
    local install_state="$BATS_TEST_TMPDIR/custom scoped checkpoint.json"
    mkdir -p "$source_dir/scripts/lib" "$source_dir/scripts/templates" "$resume_dir"
    touch "$source_dir/scripts/lib/upgrade_resume.sh"
    touch "$source_dir/scripts/templates/acfs-upgrade-resume.service"

    printf '%s\n' '{"module_selection":{"selected_modules":["agents.codex"]}}' > "$install_state"
    cat > "$source_dir/install.sh" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$ACFS_STATE_FILE" "\$*" > "$marker"
jq -r '.module_selection.selected_modules[]' "\$ACFS_STATE_FILE" >> "$marker"
EOF
    chmod +x "$source_dir/install.sh"

    cp() {
        if [[ "$*" == *"/etc/systemd/system"* ]]; then
            return 0
        fi
        command cp "$@"
    }

    local stage expected_args
    for stage in upgrading pre_upgrade_reboot; do
        printf '{"ubuntu_upgrade":{"current_stage":"%s"}}\n' "$stage" > "$resume_dir/state.json"
        expected_args="--yes --mode vibe"
        [[ "$stage" == pre_upgrade_reboot ]] || expected_args+=" --skip-ubuntu-upgrade"
        ACFS_RESUME_DIR="$resume_dir" \
        ACFS_STATE_FILE="$resume_dir/state.json" \
        ACFS_UPGRADE_INSTALL_STATE_FILE="$install_state" \
        TARGET_USER="root" \
        ACFS_REPO_OWNER="Dicklesworthstone" \
        ACFS_REPO_NAME="agentic_coding_flywheel_setup" \
        ACFS_REF="main" \
        upgrade_setup_infrastructure "$source_dir" "--yes" "--mode" "vibe"

        # The systemd launcher reads this context while the continuation exports
        # its own serialized environment. Both must preserve the same checkpoint.
        source "$resume_dir/continue_context.env"
        [[ "$CONTINUE_ACFS_STATE_FILE" == "$install_state" ]]
        [[ "$CONTINUE_REQUIRES_TTY" == false ]]
        # Reached only after a successful installation (set -e).
        [[ "$(tail -n 1 "$resume_dir/continue_install.sh")" == "rm -f /etc/update-motd.d/00-acfs-upgrade" ]]
        run bash "$resume_dir/continue_install.sh"
        assert_success
        assert_output --partial "Using local installer"

        [[ -f "$marker" ]]
        mapfile -t observed < "$marker"
        [[ "${observed[0]}" == "$install_state" ]]
        [[ "${observed[1]}" == "$expected_args" ]]
        [[ "${observed[2]}" == "agents.codex" ]]
    done
}

@test "continue_install: stages remote installer and executes with bash when local source is missing" {
    local source_dir="$BATS_TEST_TMPDIR/source"
    local resume_dir="$BATS_TEST_TMPDIR/resume_dir"
    local fake_bin="$BATS_TEST_TMPDIR/fake_bin"
    local marker="$BATS_TEST_TMPDIR/remote_installer_executed"
    mkdir -p "$source_dir/scripts/lib" "$source_dir/scripts/templates" "$resume_dir" "$fake_bin"
    touch "$source_dir/scripts/lib/upgrade_resume.sh"
    touch "$source_dir/scripts/templates/acfs-upgrade-resume.service"

    # Fake curl that writes an installer script
    cat > "$fake_bin/curl" <<EOF_CURL
#!/usr/bin/env bash
cat <<'EOF_SCRIPT'
#!/usr/bin/env bash
printf 'remote-executed:%s source:[%s]\n' "\$*" "\${BASH_SOURCE[0]:-}" > "$marker"
EOF_SCRIPT
exit 0
EOF_CURL
    chmod +x "$fake_bin/curl"

    cp() {
        if [[ "$*" == *"/etc/systemd/system"* ]]; then
            return 0
        fi
        command cp "$@"
    }

    ACFS_RESUME_DIR="$resume_dir" \
    TARGET_USER="root" \
    ACFS_REPO_OWNER="Dicklesworthstone" \
    ACFS_REPO_NAME="agentic_coding_flywheel_setup" \
    ACFS_REF="main" \
    ACFS_BOOTSTRAP_ORIGINAL_CHECKSUMS_REF="main" \
    upgrade_setup_infrastructure "$source_dir" "--yes" "--mode" "vibe" "--checksums-ref" "abc1234"

    rm -f "$source_dir/install.sh"

    local system_bash
    system_bash="$(command -v bash)"
    run env PATH="$fake_bin:$PATH" "$system_bash" "$resume_dir/continue_install.sh"
    assert_success
    assert_output --partial "Fetching installer:"

    [[ -f "$marker" ]]
    run cat "$marker"
    # The last --checksums-ref wins: after the reboots the installer uses the
    # checksums the user asked for, not the commit the first run was pinned to.
    assert_output --partial "remote-executed:--yes --mode vibe --checksums-ref abc1234 --skip-ubuntu-upgrade --checksums-ref main source:"
    # install.sh enters curl|bash bootstrap mode only without a script path; a
    # path makes it look for scripts/lib beside the staged file (2026-10-09
    # 24.04->26.04 QEMU run died with "Library directory not found: /tmp/scripts/lib").
    assert_output --partial "source:[]"
}

@test "continue_install: never executes bash if curl fails with partial output" {
    local source_dir="$BATS_TEST_TMPDIR/source"
    local resume_dir="$BATS_TEST_TMPDIR/resume_dir"
    local fake_bin="$BATS_TEST_TMPDIR/fake_bin"
    local marker="$BATS_TEST_TMPDIR/poison_executed"
    mkdir -p "$source_dir/scripts/lib" "$source_dir/scripts/templates" "$resume_dir" "$fake_bin"
    touch "$source_dir/scripts/lib/upgrade_resume.sh"
    touch "$source_dir/scripts/templates/acfs-upgrade-resume.service"

    # Fake curl that writes a partial script and exits with error
    cat > "$fake_bin/curl" <<EOF
#!/usr/bin/env bash
printf 'touch "%s"\n' "$marker"
exit 56
EOF
    chmod +x "$fake_bin/curl"

    cp() {
        if [[ "$*" == *"/etc/systemd/system"* ]]; then
            return 0
        fi
        command cp "$@"
    }

    ACFS_RESUME_DIR="$resume_dir" \
    TARGET_USER="root" \
    ACFS_REPO_OWNER="Dicklesworthstone" \
    ACFS_REPO_NAME="agentic_coding_flywheel_setup" \
    ACFS_REF="main" \
    upgrade_setup_infrastructure "$source_dir" "--yes" "--mode" "vibe"

    rm -f "$source_dir/install.sh"

    local system_bash
    system_bash="$(command -v bash)"
    run env PATH="$fake_bin:$PATH" "$system_bash" "$resume_dir/continue_install.sh"
    assert_failure
    assert_output --partial "Failed to fetch installer"
    assert_output --partial "exit code: 56"

    # Crucial assertion: partial script was never executed
    [[ ! -e "$marker" ]]
}
