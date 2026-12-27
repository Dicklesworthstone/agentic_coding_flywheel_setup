#!/usr/bin/env bats
#
# Issue #476: `--skip acfs.nightly` removed the module from the plan, but the
# legacy finalize phase still installed and enabled the nightly update timer
# through its own hardcoded path. finalize now asks the same selection verdict
# as module dispatch (acfs_finalize_nightly_timer) and records an explicit
# opt-out for doctor. These tests exercise the shipped function bodies
# extracted from install.sh, in the style of test_only_module_failure.bats.

setup() {
    PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
    INSTALL_SH="$PROJECT_ROOT/install.sh"

    eval "$(sed -n '/^acfs_legacy_module_selected() {$/,/^}$/p' "$INSTALL_SH")"
    eval "$(sed -n '/^acfs_finalize_nightly_timer() {$/,/^}$/p' "$INSTALL_SH")"
    [[ "$(type -t acfs_legacy_module_selected)" == "function" ]]
    [[ "$(type -t acfs_finalize_nightly_timer)" == "function" ]]

    # Selection state as install_helpers.sh leaves it after planning.
    ONLY_MODULES=()
    SKIP_MODULES=()
    declare -gA ACFS_EFFECTIVE_RUN=()
    declare -gA ACFS_PLAN_EXCLUDE_REASON=()
    acfs_selection_filters_active() {
        [[ ${#ONLY_MODULES[@]} -gt 0 || ${#SKIP_MODULES[@]} -gt 0 ]]
    }
    should_run_module() { [[ -n "${ACFS_EFFECTIVE_RUN[$1]:-}" ]]; }

    TIMER_CONFIGURED=0
    STATE_SKIPS=()
    DETAILS=""
    try_step() { shift; "$@"; }
    configure_acfs_nightly_timer() { TIMER_CONFIGURED=$((TIMER_CONFIGURED + 1)); }
    state_tool_skip() { STATE_SKIPS+=("$1"); }
    log_detail() { DETAILS+="$*"$'\n'; }
}

@test "default install (no selection filters) configures the nightly timer" {
    acfs_finalize_nightly_timer

    [ "$TIMER_CONFIGURED" -eq 1 ]
    [ "${#STATE_SKIPS[@]}" -eq 0 ]
}

@test "--skip acfs.nightly does not configure the timer and records the opt-out (#476)" {
    SKIP_MODULES=(acfs.nightly)
    ACFS_EFFECTIVE_RUN=([acfs.update]=1 [acfs.doctor]=1)
    ACFS_PLAN_EXCLUDE_REASON=([acfs.nightly]="explicitly skipped")

    acfs_finalize_nightly_timer

    [ "$TIMER_CONFIGURED" -eq 0 ]
    [ "${#STATE_SKIPS[@]}" -eq 1 ]
    [ "${STATE_SKIPS[0]}" = "acfs.nightly" ]
    [[ "$DETAILS" == *"Skipping ACFS nightly update timer (acfs.nightly: explicitly skipped)"* ]]
}

@test "a skipped tag or category that covers acfs.nightly is also an opt-out (#476)" {
    local reason=""
    for reason in "skipped tag maintenance" "skipped category acfs"; do
        TIMER_CONFIGURED=0
        STATE_SKIPS=()
        SKIP_MODULES=(placeholder)
        ACFS_PLAN_EXCLUDE_REASON=([acfs.nightly]="$reason")

        acfs_finalize_nightly_timer

        [ "$TIMER_CONFIGURED" -eq 0 ]
        [ "${STATE_SKIPS[*]}" = "acfs.nightly" ]
    done
}

@test "--only without acfs.nightly leaves the timer and the skip record alone" {
    ONLY_MODULES=(lang.go)
    ACFS_EFFECTIVE_RUN=([lang.go]=1)
    ACFS_PLAN_EXCLUDE_REASON=([acfs.nightly]="not selected")

    acfs_finalize_nightly_timer

    [ "$TIMER_CONFIGURED" -eq 0 ]
    [ "${#STATE_SKIPS[@]}" -eq 0 ]
    [[ "$DETAILS" == *"(acfs.nightly: not selected)"* ]]
}

@test "--only acfs.nightly configures the timer" {
    ONLY_MODULES=(acfs.nightly)
    ACFS_EFFECTIVE_RUN=([acfs.update]=1 [acfs.nightly]=1)

    acfs_finalize_nightly_timer

    [ "$TIMER_CONFIGURED" -eq 1 ]
    [ "${#STATE_SKIPS[@]}" -eq 0 ]
}

@test "a timer configuration failure still fails finalize" {
    configure_acfs_nightly_timer() { return 7; }

    run acfs_finalize_nightly_timer
    [ "$status" -eq 1 ]
}

@test "finalize reaches the timer only through the selection-aware helper" {
    local finalize_body=""
    finalize_body="$(sed -n '/^finalize() {$/,/^}$/p' "$INSTALL_SH")"
    [[ "$finalize_body" == *"acfs_finalize_nightly_timer || return 1"* ]]
    [[ "$finalize_body" != *"configure_acfs_nightly_timer"* ]]
}

nightly_deployment_fixture() {
    local suffix="${1:-}"
    TARGET_USER=ubuntu
    TARGET_HOME="$BATS_TEST_TMPDIR/account home$suffix"
    ACFS_HOME="$BATS_TEST_TMPDIR/custom runtime$suffix"
    ACFS_STATE_FILE="$BATS_TEST_TMPDIR/checkpoints$suffix/accepted.json"
    ACFS_BIN_DIR="$BATS_TEST_TMPDIR/commands$suffix"
    NIGHTLY_FIXTURE_BIN="$BATS_TEST_TMPDIR/fixture-bin"
    NIGHTLY_TRACE="$BATS_TEST_TMPDIR/systemctl.trace"
    NIGHTLY_SYSTEMD=available
    NIGHTLY_FAILURE=""
    UNIT_DIR="$TARGET_HOME/.config/systemd/user"
    SERVICE_UNIT="$UNIT_DIR/acfs-nightly-update.service"

    mkdir -p "$TARGET_HOME" "$ACFS_HOME/scripts/templates" \
        "${ACFS_STATE_FILE%/*}" "$ACFS_BIN_DIR" "$NIGHTLY_FIXTURE_BIN" \
        "$BATS_TEST_TMPDIR/empty-bin" "$UNIT_DIR/acfs-nightly-update.service.d"
    cp "$PROJECT_ROOT/scripts/templates/acfs-nightly-update.service" "$ACFS_HOME/scripts/templates/"
    cp "$PROJECT_ROOT/scripts/templates/acfs-nightly-update.timer" "$ACFS_HOME/scripts/templates/"
    printf '{}\n' > "$ACFS_STATE_FILE"
    printf '[Service]\nNice=10\n' > "$UNIT_DIR/acfs-nightly-update.service.d/operator.conf"
    cat > "$ACFS_HOME/scripts/nightly-update.sh" <<'WRAPPER'
#!/bin/bash
printf '%s\0' "$HOME" "$TARGET_USER" "$TARGET_HOME" "$ACFS_HOME" \
    "$ACFS_STATE_FILE" "$ACFS_BIN_DIR" "$PATH" > "$ACFS_HOME/received-context"
WRAPPER
    cat > "$NIGHTLY_FIXTURE_BIN/systemctl" <<'SYSTEMCTL'
#!/bin/bash
printf '%s\n' "$*" >> "$NIGHTLY_TRACE"
if [[ "$*" == '--user show-environment' && "$NIGHTLY_SYSTEMD" == unavailable ]]; then exit 1; fi
if [[ "$*" == "--user $NIGHTLY_FAILURE" ]]; then exit 43; fi
exit 0
SYSTEMCTL
    chmod 755 "$NIGHTLY_FIXTURE_BIN/systemctl"

    # Execute the real deployment body with only the account switch and live
    # manager replaced. The unit templates and all file operations are real.
    eval "$(sed -n '/^configure_acfs_nightly_timer() {$/,/^}$/p' "$INSTALL_SH")"
    run_as_target() {
        [[ "$1" == bash ]] || return 91
        shift
        local fixture_path="$NIGHTLY_FIXTURE_BIN:/usr/bin:/bin"
        if [[ "$NIGHTLY_SYSTEMD" == missing ]]; then fixture_path="$BATS_TEST_TMPDIR/empty-bin"; fi
        env -i HOME="${NIGHTLY_RUNNER_HOME:-$TARGET_HOME}" TARGET_USER="$TARGET_USER" \
            TARGET_HOME="$TARGET_HOME" ACFS_HOME="$ACFS_HOME" \
            ACFS_STATE_FILE="$ACFS_STATE_FILE" ACFS_BIN_DIR="$ACFS_BIN_DIR" \
            PATH="$fixture_path" NIGHTLY_TRACE="$NIGHTLY_TRACE" \
            NIGHTLY_SYSTEMD="$NIGHTLY_SYSTEMD" NIGHTLY_FAILURE="$NIGHTLY_FAILURE" \
            /bin/bash "$@"
    }
    log_error() { printf '%s\n' "$*" >&2; }
    log_warn() { printf '%s\n' "$*" >&2; }
    log_detail() { printf '%s\n' "$*" >&2; }
}

@test "nightly deployment binds the accepted runtime, checkpoint, account and command directory" {
    nightly_deployment_fixture

    run configure_acfs_nightly_timer
    [ "$status" -eq 0 ]
    grep -Fx "Environment=\"ACFS_HOME=$ACFS_HOME\"" "$SERVICE_UNIT"
    grep -Fx "Environment=\"ACFS_STATE_FILE=$ACFS_STATE_FILE\"" "$SERVICE_UNIT"
    grep -Fx "Environment=\"ACFS_BIN_DIR=$ACFS_BIN_DIR\"" "$SERVICE_UNIT"
    grep -Fx "Environment=\"TARGET_HOME=$TARGET_HOME\"" "$SERVICE_UNIT"
    grep -Fx 'Environment="TARGET_USER=ubuntu"' "$SERVICE_UNIT"
    grep -Fx "Environment=\"HOME=$TARGET_HOME\"" "$SERVICE_UNIT"
    grep -Fx "ExecStart=/bin/bash -- \"$ACFS_HOME/scripts/nightly-update.sh\"" "$SERVICE_UNIT"
    grep -Fx 'ExecStart=' "$SERVICE_UNIT"
    grep -Fx 'UMask=0022' "$SERVICE_UNIT"
    grep -Fx 'TimeoutStartSec=7200' "$SERVICE_UNIT"
    grep -Fx 'Restart=no' "$SERVICE_UNIT"
    grep -Fx 'Environment=ACFS_NIGHTLY_SELF_UPDATE=false' "$SERVICE_UNIT"
    cmp "$ACFS_HOME/scripts/templates/acfs-nightly-update.timer" "$UNIT_DIR/acfs-nightly-update.timer"
    [ "$(cat "$UNIT_DIR/acfs-nightly-update.service.d/operator.conf")" = $'[Service]\nNice=10' ]
    [ "$(stat -c %a "$SERVICE_UNIT")" = 644 ]
    [ "$(stat -c %a "$ACFS_HOME/scripts/nightly-update.sh")" = 755 ]
    [ "$(cat "$NIGHTLY_TRACE")" = $'--user show-environment\n--user daemon-reload\n--user enable --now acfs-nightly-update.timer\n--user is-enabled acfs-nightly-update.timer' ]
}

@test "nightly deployment quotes literal paths for systemd and delivers the exact accepted context" {
    local special=' space "quote" back\slash %h $HOME ${HOME}'
    special+=" apostrophe'"
    nightly_deployment_fixture "$special"

    run configure_acfs_nightly_timer
    [ "$status" -eq 0 ]
    # Check the supported unit syntax with systemds own offline parser when
    # available. verify neither contacts a live manager nor starts the unit.
    # A copy, because systemd 249 (Ubuntu 22.04) finds no unit in a folder
    # with these characters in its own name.
    if command -v systemd-analyze >/dev/null 2>&1; then
        mkdir -p "$BATS_TEST_TMPDIR/verify"
        cp "$SERVICE_UNIT" "$BATS_TEST_TMPDIR/verify/"
        run systemd-analyze verify --man=no "$BATS_TEST_TMPDIR/verify/${SERVICE_UNIT##*/}"
        [ "$status" -eq 0 ]
    fi

    run python3 - "$SERVICE_UNIT" "$TARGET_HOME" "$ACFS_HOME" "$ACFS_STATE_FILE" "$ACFS_BIN_DIR" <<'PY'
from pathlib import Path
import json
import shlex
import subprocess
import sys

unit, home, runtime, checkpoint, binary_dir = sys.argv[1:]
environment = {}
commands = []
for line in Path(unit).read_text().splitlines():
    if line.startswith('Environment='):
        assignment = line.split('=', 1)[1]
        # The generated whole-assignment quotes use the shared JSON/C escapes
        # for quotes and backslashes. Environment expands %% but never dollars.
        if assignment.startswith('"'):
            assignment = json.loads(assignment).replace('%%', '%')
        name, value = assignment.split('=', 1)
        environment[name] = value
    elif line == 'ExecStart=':
        commands.clear()
    elif line.startswith('ExecStart='):
        commands.append(shlex.split(line.split('=', 1)[1]))
assert len(commands) == 1, commands
argv = [value.replace('%%', '%').replace('$$', '$') for value in commands[0]]
assert argv == ['/bin/bash', '--', runtime + '/scripts/nightly-update.sh'], argv
subprocess.run(argv, env=environment, check=True)
received = (Path(runtime) / 'received-context').read_bytes().decode().split('\0')
assert received[:6] == [home, 'ubuntu', home, runtime, checkpoint, binary_dir], received
assert received[6].split(':')[:2] == [binary_dir, runtime + '/bin'], received[6]
assert environment['ACFS_NIGHTLY_SELF_UPDATE'] == 'false'
PY
    [ "$status" -eq 0 ]
}

@test "reinstalling the nightly unit replaces its owned binding without accumulating commands" {
    nightly_deployment_fixture
    configure_acfs_nightly_timer
    local before="$(sha256sum "$SERVICE_UNIT")"

    run configure_acfs_nightly_timer
    [ "$status" -eq 0 ]
    [ "$(sha256sum "$SERVICE_UNIT")" = "$before" ]
    [ "$(grep -c '^ExecStart=/bin/bash -- ' "$SERVICE_UNIT")" -eq 1 ]
    [ "$(cat "$UNIT_DIR/acfs-nightly-update.service.d/operator.conf")" = $'[Service]\nNice=10' ]
}

@test "nightly deployment rejects control characters before installing or enabling a unit" {
    nightly_deployment_fixture
    local name value control
    for name in TARGET_HOME ACFS_HOME ACFS_STATE_FILE ACFS_BIN_DIR; do
        value="${!name}"
        for control in $'\n' $'\r' $'\t' $'\033' $'\177'; do
            printf -v "$name" '%s%s' "$value" "$control"
            run configure_acfs_nightly_timer
            [ "$status" -ne 0 ]
            [[ "$output" == *"invalid "*"for the nightly service"* ]]
            [ ! -e "$SERVICE_UNIT" ]
        done
        printf -v "$name" '%s' "$value"
    done
    ! grep -q 'daemon-reload\|enable --now' "$NIGHTLY_TRACE"
}

@test "nightly deployment refuses missing or relative accepted checkpoint paths" {
    nightly_deployment_fixture
    for ACFS_STATE_FILE in '' relative.json /; do
        run configure_acfs_nightly_timer
        [ "$status" -ne 0 ]
        [[ "$output" == *"invalid state_file for the nightly service"* ]]
        [ ! -e "$SERVICE_UNIT" ]
    done
    ! grep -q 'daemon-reload\|enable --now' "$NIGHTLY_TRACE"
}

@test "nightly deployment refuses a runner using a different account home" {
    nightly_deployment_fixture
    NIGHTLY_RUNNER_HOME="$BATS_TEST_TMPDIR/other-account"
    run configure_acfs_nightly_timer
    [ "$status" -ne 0 ]
    [[ "$output" == *"invalid target identity"* ]]
    [ ! -e "$SERVICE_UNIT" ]
    ! grep -q 'daemon-reload\|enable --now' "$NIGHTLY_TRACE"
}

@test "nightly deployment refuses absent, non-file and symlink checkpoints without fallback" {
    nightly_deployment_fixture
    local accepted="$ACFS_STATE_FILE" checkpoint
    mkdir -p "$TARGET_HOME/.acfs"
    cp "$accepted" "$TARGET_HOME/.acfs/state.json"
    ln -s "$accepted" "$BATS_TEST_TMPDIR/linked-checkpoint.json"
    for checkpoint in "$BATS_TEST_TMPDIR/missing.json" "${accepted%/*}" "$BATS_TEST_TMPDIR/linked-checkpoint.json"; do
        ACFS_STATE_FILE="$checkpoint"
        run configure_acfs_nightly_timer
        [ "$status" -ne 0 ]
        [[ "$output" == *"cannot read accepted nightly checkpoint"* ]]
        [ ! -e "$SERVICE_UNIT" ]
    done
    ! grep -q 'daemon-reload\|enable --now' "$NIGHTLY_TRACE"
}

@test "nightly deployment refuses a checkpoint unreadable by the target runner" {
    # The account boundary is inert in this fixture. Root can read mode 000,
    # so a privileged test process cannot model an ordinary users access here.
    [ "$EUID" -ne 0 ] || skip "requires an unprivileged fixture process"
    nightly_deployment_fixture
    chmod 000 "$ACFS_STATE_FILE"
    run configure_acfs_nightly_timer
    [ "$status" -ne 0 ]
    [[ "$output" == *"cannot read accepted nightly checkpoint"* ]]
    [ ! -e "$SERVICE_UNIT" ]
    [ "$(stat -c %a "$ACFS_STATE_FILE")" = 0 ]
    ! grep -q 'daemon-reload\|enable --now' "$NIGHTLY_TRACE"
}

@test "nightly deployment preserves an existing unit when staging or installation fails" {
    nightly_deployment_fixture
    printf '[Service]\nExecStart=/bin/true\n' > "$SERVICE_UNIT"
    local before="$(sha256sum "$SERVICE_UNIT")" failed_command
    for failed_command in cp mv; do
        cat > "$NIGHTLY_FIXTURE_BIN/$failed_command" <<'FAIL'
#!/bin/bash
exit 77
FAIL
        chmod 755 "$NIGHTLY_FIXTURE_BIN/$failed_command"
        run configure_acfs_nightly_timer
        [ "$status" -eq 77 ]
        [ "$(sha256sum "$SERVICE_UNIT")" = "$before" ]
        ! grep -q 'daemon-reload\|enable --now' "$NIGHTLY_TRACE"
        # Keep the fault artifact, but restore this executable boundary before
        # exercising the next independent failure.
        mv "$NIGHTLY_FIXTURE_BIN/$failed_command" "$NIGHTLY_FIXTURE_BIN/$failed_command.failed"
    done
}

@test "nightly deployment propagates manager reload and activation failures" {
    nightly_deployment_fixture
    for NIGHTLY_FAILURE in daemon-reload 'enable --now acfs-nightly-update.timer' 'is-enabled acfs-nightly-update.timer'; do
        run configure_acfs_nightly_timer
        [ "$status" -eq 43 ]
        [[ "$output" == *"Failed to enable ACFS nightly update timer"* ]]
    done
}

@test "nightly deployment preserves masked units and unrelated user drop-ins" {
    nightly_deployment_fixture
    ln -s /dev/null "$SERVICE_UNIT"
    run configure_acfs_nightly_timer
    [ "$status" -ne 0 ]
    [[ "$output" == *"refusing unsafe nightly unit path"* ]]
    [ "$(readlink "$SERVICE_UNIT")" = /dev/null ]
    [ "$(cat "$UNIT_DIR/acfs-nightly-update.service.d/operator.conf")" = $'[Service]\nNice=10' ]
    ! grep -q 'daemon-reload\|enable --now' "$NIGHTLY_TRACE"
}

@test "nightly deployment retains the systemd-unavailable skip behavior" {
    nightly_deployment_fixture
    for NIGHTLY_SYSTEMD in unavailable missing; do
        run configure_acfs_nightly_timer
        [ "$status" -eq 0 ]
        [[ "$output" == *"Skipping ACFS nightly update timer because user systemd is unavailable"* ]]
        [ ! -e "$SERVICE_UNIT" ]
    done
    ! grep -q 'daemon-reload\|enable --now' "$NIGHTLY_TRACE"
}
