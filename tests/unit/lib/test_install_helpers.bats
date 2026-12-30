#!/usr/bin/env bats

load '../test_helper'

setup() {
    common_setup
    source_lib "logging"
    source_lib "install_helpers"
    
    # Mock manifest data
    export ACFS_MANIFEST_INDEX_LOADED=true
    
    # We must unset arrays first to avoid "cannot assign to element of array" if re-declaring types?
    unset ACFS_MODULES_IN_ORDER ACFS_MODULE_PHASE ACFS_MODULE_DEFAULT ACFS_MODULE_CATEGORY ACFS_MODULE_DEPS ACFS_MODULE_TAGS
    
    ACFS_MODULES_IN_ORDER=("mod1" "mod2" "mod3")
    declare -gA ACFS_MODULE_PHASE=( ["mod1"]="1" ["mod2"]="2" ["mod3"]="3" )
    declare -gA ACFS_MODULE_DEFAULT=( ["mod1"]="1" ["mod2"]="1" ["mod3"]="0" )
    declare -gA ACFS_MODULE_CATEGORY=( ["mod1"]="base" ["mod2"]="lang" ["mod3"]="tools" )
    declare -gA ACFS_MODULE_DEPS=()
    declare -gA ACFS_MODULE_TAGS=()
    
    # Selection globals (reset)
    ONLY_MODULES=()
    ONLY_PHASES=()
    SKIP_MODULES=()
    SKIP_TAGS=()
    SKIP_CATEGORIES=()
    ACFS_SAVED_SELECTION_ACTIVE=false
    ACFS_SAVED_SELECTION_MODULES=()
    ACFS_SAVED_REQUESTED_MODULES=()
    
    # Stub sudo for run_as_target
    stub_command "sudo" "" 0
}

teardown() {
    common_teardown
}

use_spy_sudo() {
    spy_command "sudo"
    export ACFS_TEST_SUDO_BIN="$STUB_DIR/sudo"

    _acfs_system_binary_path() {
        local name="${1:-}"
        local candidate=""

        [[ -n "$name" ]] || return 1

        if [[ "$name" == "sudo" && -n "${ACFS_TEST_SUDO_BIN:-}" && -x "$ACFS_TEST_SUDO_BIN" ]]; then
            printf '%s\n' "$ACFS_TEST_SUDO_BIN"
            return 0
        fi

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
}

@test "a module shell that inherits the installer's logging markers still has log functions" {
    local color
    for color in '' '\033[0;90m'; do
        run env _ACFS_LOGGING_SH_LOADED=1 ACFS_BLUE="$color" ACFS_GRAY="$color" ACFS_NC="$color" bash -c '
            set -euo pipefail
            source "$1"
            log_detail "Installing the parser"
            [[ "$ACFS_GRAY" == "$2" ]] || printf "The color choice changed\n"
        ' _ "$PROJECT_ROOT/scripts/lib/install_helpers.sh" "$color"
        assert_success
        assert_output --partial "Installing the parser"
        refute_output --partial "The color choice changed"
    done
}

@test "system binary resolver excludes locally managed prefixes" {
    local resolver_body
    resolver_body="$(declare -f _acfs_system_binary_path)"

    [[ "$resolver_body" == *'/usr/bin/$name'* ]]
    [[ "$resolver_body" == *'/usr/sbin/$name'* ]]
    [[ "$resolver_body" != *'/usr/local/bin/$name'* ]]
    [[ "$resolver_body" != *'/usr/local/sbin/$name'* ]]
}

@test "acfs_flag_bool: parses boolean values" {
    export TEST_VAR="true"
    run acfs_flag_bool "TEST_VAR"
    assert_output "1"
    
    export TEST_VAR="False"
    run acfs_flag_bool "TEST_VAR"
    assert_output "0"
    
    export TEST_VAR="1"
    run acfs_flag_bool "TEST_VAR"
    assert_output "1"
    
    export TEST_VAR="invalid"
    run acfs_flag_bool "TEST_VAR"
    # Output contains warning
    assert_output --partial "Ignoring invalid"
}

@test "acfs_resolve_selection: default selection" {
    acfs_resolve_selection
    
    # mod1 (default=1) should be selected
    if [[ -z "${ACFS_EFFECTIVE_RUN[mod1]}" ]]; then fail "mod1 not selected"; fi
    # mod3 (default=0) should NOT be selected
    if [[ -n "${ACFS_EFFECTIVE_RUN[mod3]}" ]]; then fail "mod3 selected"; fi
}

@test "acfs_resolve_selection: --only module" {
    ONLY_MODULES=("mod3")
    acfs_resolve_selection
    
    if [[ -z "${ACFS_EFFECTIVE_RUN[mod3]}" ]]; then fail "mod3 not selected"; fi
    if [[ -n "${ACFS_EFFECTIVE_RUN[mod1]}" ]]; then fail "mod1 selected"; fi
}

@test "acfs_resolve_selection: explicit unsupported roots fail with and without dependencies" {
    declare -gA ACFS_MODULE_FAMILIES=( ["mod3"]="ubuntu" )
    ACFS_DISTRO_FAMILY=arch
    ONLY_MODULES=("mod3")

    local dependency_mode
    for dependency_mode in false true; do
        NO_DEPS="$dependency_mode"
        run acfs_resolve_selection
        assert_failure
        assert_output --partial "mod3 was explicitly requested but is not supported on the arch distro family"
        assert_output --partial "Supported families: ubuntu"
    done
}

@test "acfs_resolve_selection: supported explicit roots retain dependencies and ordering" {
    declare -gA ACFS_MODULE_FAMILIES=( ["mod3"]="ubuntu arch" )
    ACFS_DISTRO_FAMILY=arch
    ACFS_MODULE_DEPS["mod3"]="mod2"
    ONLY_MODULES=("mod3")

    acfs_resolve_selection

    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod2 mod3"
    assert_equal "${ACFS_PLAN_REASON[mod3]}" "explicitly requested"
}

@test "acfs_resolve_selection: platform-specific defaults phases and saved scope remain portable" {
    declare -gA ACFS_MODULE_FAMILIES=( ["mod1"]="ubuntu" ["mod3"]="ubuntu" )
    ACFS_DISTRO_FAMILY=arch
    acfs_resolve_selection
    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod1 mod2"

    ONLY_PHASES=("3")
    acfs_resolve_selection
    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod3"
    assert_equal "${ACFS_PLAN_REASON[mod3]}" "phase 3"

    ONLY_PHASES=()
    ACFS_SAVED_SELECTION_ACTIVE=true
    ACFS_SAVED_SELECTION_MODULES=("mod1" "mod3")
    ACFS_SAVED_REQUESTED_MODULES=("mod3")
    acfs_resolve_selection
    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod1 mod3"
    assert_equal "${ACFS_PLAN_REASON[mod3]}" "explicitly requested"
}

@test "acfs_resolve_selection: --skip module" {
    SKIP_MODULES=("mod1")
    acfs_resolve_selection
    
    if [[ -n "${ACFS_EFFECTIVE_RUN[mod1]}" ]]; then fail "mod1 selected"; fi
    if [[ -z "${ACFS_EFFECTIVE_RUN[mod2]}" ]]; then fail "mod2 not selected"; fi
}

@test "acfs_resolve_selection: --only and --skip same module fails" {
    ONLY_MODULES=("mod1")
    SKIP_MODULES=("mod1")

    if acfs_resolve_selection 2>/dev/null; then
        fail "selection should fail when a directly requested module is also skipped"
    fi
}

@test "acfs_resolve_selection: --only-phase can skip a selected module" {
    ONLY_PHASES=("1")
    SKIP_MODULES=("mod1")

    acfs_resolve_selection

    if [[ -n "${ACFS_EFFECTIVE_RUN[mod1]}" ]]; then fail "mod1 selected"; fi
}

@test "acfs_resolve_selection: module and phase roots form a union with dependencies" {
    ONLY_MODULES=("mod1")
    ONLY_PHASES=("3")
    ACFS_MODULE_DEPS["mod3"]="mod2"

    acfs_resolve_selection

    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod1 mod2 mod3"
    assert_equal "${ACFS_PLAN_REASON[mod1]}" "explicitly requested"
    assert_equal "${ACFS_PLAN_REASON[mod2]}" "dependency of mod3"
    assert_equal "${ACFS_PLAN_REASON[mod3]}" "phase 3"
}

@test "acfs_resolve_selection: explicit module reason wins when a phase overlaps" {
    ONLY_MODULES=("mod3")
    ONLY_PHASES=("3")

    acfs_resolve_selection

    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod3"
    assert_equal "${ACFS_PLAN_REASON[mod3]}" "explicitly requested"
}

@test "acfs_resolve_selection: mixed roots validate phases and dependency conflicts" {
    ONLY_MODULES=("mod1")
    ONLY_PHASES=("999")
    if acfs_resolve_selection 2>/dev/null; then
        fail "an explicit module must not hide an invalid phase"
    fi

    ONLY_PHASES=("3")
    ACFS_MODULE_DEPS["mod3"]="mod2"
    SKIP_MODULES=("mod2")
    if acfs_resolve_selection 2>/dev/null; then
        fail "phase dependencies must not bypass an explicit skip"
    fi
}

@test "acfs_resolve_selection: mixed roots allow phase exclusions but reject explicit conflicts" {
    ONLY_MODULES=("mod1")
    ONLY_PHASES=("2" "3")
    SKIP_MODULES=("mod3")

    acfs_resolve_selection
    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod1 mod2"

    SKIP_MODULES=("mod1")
    if acfs_resolve_selection 2>/dev/null; then
        fail "an explicit module must not also be skipped"
    fi
}

@test "acfs_resolve_selection: saved selection excludes defaults and retains required roots" {
    ACFS_SAVED_SELECTION_ACTIVE=true
    ACFS_SAVED_SELECTION_MODULES=("mod1" "mod3")
    ACFS_SAVED_REQUESTED_MODULES=("mod3")

    acfs_resolve_selection

    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod1 mod3"
    assert_equal "${ACFS_PLAN_REASON[mod1]}" "saved installation"
    assert_equal "${ACFS_PLAN_REASON[mod3]}" "explicitly requested"
    acfs_module_explicitly_selected mod3
    ! acfs_module_explicitly_selected mod1
    acfs_selection_filters_active
}

@test "acfs_resolve_selection: saved incidental modules remain optional" {
    ACFS_SAVED_SELECTION_ACTIVE=true
    ACFS_SAVED_SELECTION_MODULES=("mod3")

    acfs_resolve_selection

    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod3"
    ! acfs_module_explicitly_selected mod3
}

@test "acfs_resolve_selection: invalid saved scope never falls back to defaults" {
    ACFS_SAVED_SELECTION_ACTIVE=true
    if acfs_resolve_selection 2>/dev/null; then
        fail "empty saved scope must not select defaults"
    fi
    ACFS_SAVED_SELECTION_MODULES=("missing")
    if acfs_resolve_selection 2>/dev/null; then
        fail "unknown saved module must not be ignored"
    fi
    ACFS_SAVED_SELECTION_MODULES=("mod1")
    ACFS_SAVED_REQUESTED_MODULES=("mod3")
    if acfs_resolve_selection 2>/dev/null; then
        fail "a required root must belong to saved scope"
    fi
}

@test "acfs_resolve_selection: deliberate module selection overrides the saved implicit default" {
    ACFS_SAVED_SELECTION_ACTIVE=true
    ACFS_SAVED_SELECTION_MODULES=("mod3")
    ACFS_SAVED_REQUESTED_MODULES=("mod3")
    ONLY_MODULES=("mod2")

    acfs_resolve_selection

    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod2"
    assert_equal "${ACFS_PLAN_REASON[mod2]}" "explicitly requested"
}

@test "acfs_resolve_selection: saved scope preserves exact scope while enforcing skip conflicts and explicit expansion" {
    ACFS_SAVED_SELECTION_ACTIVE=true
    ACFS_SAVED_SELECTION_MODULES=("mod3")
    ACFS_MODULE_DEPS["mod3"]="mod1"

    local warn_out=""
    warn_out="$(acfs_resolve_selection 2>&1)"
    acfs_resolve_selection
    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod3"
    [[ "$warn_out" == *"outside the saved installation"* ]]

    SKIP_MODULES=("mod1")
    if acfs_resolve_selection 2>/dev/null; then
        fail "saved scope must not bypass dependency conflicts"
    fi

    SKIP_MODULES=()
    ONLY_MODULES=("mod3")
    acfs_resolve_selection
    assert_equal "${ACFS_EFFECTIVE_PLAN[*]}" "mod1 mod3"
    assert_equal "${ACFS_PLAN_REASON[mod1]}" "dependency of mod3"
}

@test "run_as_current_shell: executes command" {
    run run_as_current_shell "echo 'hello world'"
    assert_success
    assert_output "hello world"
}

@test "run_as_target_shell: calls run_as_target" {
    # Override function
    run_as_target() {
        echo "run_as_target called with: $*"
    }
    
    local out
    out=$(run_as_target_shell "echo test")
    
    # Check key parts instead of exact string to avoid expansion hell.
    # The shell source must be a fixed wrapper; command data is passed as $1.
    if [[ "$out" != *"run_as_target called with: "* ]]; then
        fail "Did not call run_as_target with env-backed bash path"
    fi
    if [[ "$out" != *" ACFS_BASH_BIN="* ]]; then
        fail "Did not pass bash path as env data"
    fi
    if [[ "$out" != *"/bash -c "* ]]; then
        fail "Did not call bash -c"
    fi
    if [[ "$out" != *'_acfs_primary_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"'* ]]; then
        fail "Did not compute primary bin from runtime HOME"
    fi
    if [[ "$out" != *'export PATH="${_acfs_primary_bin}:$HOME/.local/bin:$HOME/.acfs/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$HOME/go/bin:$PATH"'* ]]; then
        fail "Did not export user tool PATH"
    fi
    if [[ "$out" != *'eval "$1" _ echo test'* ]]; then
        fail "Did not pass command as argv data"
    fi
}

@test "run_as_current_shell: treats ACFS_BIN_DIR as inert PATH data" {
    local marker="$BATS_TEST_TMPDIR/current-shell-path-injection"
    export ACFS_BIN_DIR="\$(printf pwn > '$marker')"

    run run_as_current_shell "printf 'ok\n'"
    assert_success
    assert_output "ok"
    [[ ! -e "$marker" ]] || fail "ACFS_BIN_DIR command substitution executed"
}

@test "run_as_current_shell: resolves HOME-relative tool paths" {
    export HOME="$BATS_TEST_TMPDIR/home"
    export PATH="/usr/bin:/bin"
    mkdir -p "$HOME/.cargo/bin"
    cat > "$HOME/.cargo/bin/acfs-home-path-tool" <<'EOF'
#!/usr/bin/env bash
printf 'home-path-ok\n'
EOF
    chmod +x "$HOME/.cargo/bin/acfs-home-path-tool"

    run run_as_current_shell "acfs-home-path-tool"
    assert_success
    assert_output "home-path-ok"
}

@test "run_as_current_shell stdin mode treats ACFS_BIN_DIR as inert PATH data" {
    local marker="$BATS_TEST_TMPDIR/current-shell-stdin-path-injection"
    local out
    export ACFS_BIN_DIR="\$(printf pwn > '$marker')"

    out="$(printf "printf 'ok\\n'\n" | run_as_current_shell)"
    [[ "$out" == "ok" ]] || fail "Expected ok, got: $out"
    [[ ! -e "$marker" ]] || fail "ACFS_BIN_DIR command substitution executed"
}

@test "run_as_target_shell: treats ACFS_BIN_DIR as inert PATH data" {
    local marker="$BATS_TEST_TMPDIR/target-shell-path-injection"
    export ACFS_BIN_DIR="\$(printf pwn > '$marker')"

    run_as_target() {
        "$@"
    }

    run run_as_target_shell "printf 'ok\n'"
    assert_success
    assert_output "ok"
    [[ ! -e "$marker" ]] || fail "ACFS_BIN_DIR command substitution executed"
}

@test "run_as_root_shell: sudo path passes command as argv and keeps ACFS_BIN_DIR inert" {
    [[ "$EUID" -ne 0 ]] || skip "sudo path is bypassed when tests run as root"

    local marker="$BATS_TEST_TMPDIR/root-shell-path-injection"
    local fake_sudo="$BATS_TEST_TMPDIR/fake-sudo"
    export CAPTURE_FILE="$BATS_TEST_TMPDIR/root-shell-sudo-argv.txt"
    export ACFS_BIN_DIR="\$(printf pwn > '$marker')"
    export FAKE_DISCOVERED_SUDO="$fake_sudo"

    cat > "$fake_sudo" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$CAPTURE_FILE"
if [[ "${1:-}" == "-n" ]]; then
    shift
fi
exec "$@"
EOF
    chmod +x "$fake_sudo"

    _acfs_system_binary_path() {
        case "${1:-}" in
            sudo) printf '%s\n' "$FAKE_DISCOVERED_SUDO" ;;
            env) printf '/usr/bin/env\n' ;;
            bash) printf '/bin/bash\n' ;;
            *) return 1 ;;
        esac
    }

    run run_as_root_shell "printf 'root-ok\n'"
    assert_success
    assert_output "root-ok"
    [[ ! -e "$marker" ]] || fail "ACFS_BIN_DIR command substitution executed"

    local -a argv=()
    mapfile -t argv < "$CAPTURE_FILE"
    local wrapper=""
    local command_arg=""
    local idx
    [[ "${argv[0]:-}" == "-n" ]] || fail "Expected noninteractive sudo (-n), got: ${argv[*]}"
    for idx in "${!argv[@]}"; do
        if [[ "${argv[$idx]}" == "-c" ]]; then
            wrapper="${argv[$((idx + 1))]:-}"
            command_arg="${argv[$((idx + 3))]:-}"
            break
        fi
    done

    [[ "$wrapper" == *'eval "$1"'* ]] || fail "Expected sudo shell wrapper to eval argv command, got: $wrapper"
    [[ "$wrapper" == *'export PATH="/usr/sbin:/usr/bin:/sbin:/bin"'* ]] || fail "Expected a system-only root PATH, got: $wrapper"
    [[ "$wrapper" != *'_acfs_primary_bin'* ]] || fail "Root wrapper included target-user PATH setup: $wrapper"
    [[ "$wrapper" != *"root-ok"* ]] || fail "Command was embedded in sudo shell wrapper: $wrapper"
    [[ "$command_arg" == "printf 'root-ok\n'" ]] || fail "Expected command as argv data, got: $command_arg"
}

@test "run_as_root_shell: a root step knows the distribution, though sudo clears the environment" {
    [[ "$EUID" -ne 0 ]] || skip "sudo path is bypassed when tests run as root"

    export FAKE_DISCOVERED_SUDO="$BATS_TEST_TMPDIR/fake-sudo"
    cat > "$FAKE_DISCOVERED_SUDO" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == "-n" ]] || exit 90
shift
exec /usr/bin/env -i "$@"
EOF
    chmod +x "$FAKE_DISCOVERED_SUDO"
    _acfs_system_binary_path() {
        case "${1:-}" in
            sudo) printf '%s\n' "$FAKE_DISCOVERED_SUDO" ;;
            env) printf '/usr/bin/env\n' ;;
            bash) printf '/bin/bash\n' ;;
            *) return 1 ;;
        esac
    }

    # utils.mdwb's own step: apt on Ubuntu, nothing on Arch.
    local step='[[ "${ACFS_DISTRO_FAMILY:-ubuntu}" == arch ]] || echo apt'
    export ACFS_DISTRO_FAMILY=arch
    run run_as_root_shell "$step"
    assert_success
    assert_output ""
    out="$(printf '%s\n' "$step" | run_as_root_shell)"
    [[ -z "$out" ]] || fail "The step piped in took Arch for Ubuntu"
    ACFS_DISTRO_FAMILY=ubuntu
    run run_as_root_shell "$step"
    assert_output "apt"
}

@test "run_as_root_shell: sudo stdin path is noninteractive" {
    [[ "$EUID" -ne 0 ]] || skip "sudo path is bypassed when tests run as root"

    local fake_sudo="$BATS_TEST_TMPDIR/fake-sudo-stdin"
    local out
    export CAPTURE_FILE="$BATS_TEST_TMPDIR/root-shell-sudo-stdin-argv.txt"
    export FAKE_DISCOVERED_SUDO="$fake_sudo"

    cat > "$fake_sudo" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$CAPTURE_FILE"
if [[ "${1:-}" == "-n" ]]; then
    shift
fi
exec "$@"
EOF
    chmod +x "$fake_sudo"

    _acfs_system_binary_path() {
        case "${1:-}" in
            sudo) printf '%s\n' "$FAKE_DISCOVERED_SUDO" ;;
            env) printf '/usr/bin/env\n' ;;
            bash) printf '/bin/bash\n' ;;
            *) return 1 ;;
        esac
    }

    out="$(printf "printf 'stdin-ok\\n'\n" | run_as_root_shell)"
    [[ "$out" == "stdin-ok" ]] || fail "Expected stdin-ok, got: $out"

    local -a argv=()
    mapfile -t argv < "$CAPTURE_FILE"
    [[ "${argv[0]:-}" == "-n" ]] || fail "Expected noninteractive sudo (-n), got: ${argv[*]}"
}

@test "run_as_root_shell: discovered sudo path is noninteractive" {
    [[ "$EUID" -ne 0 ]] || skip "sudo path is bypassed when tests run as root"

    local fake_sudo="$BATS_TEST_TMPDIR/fake-discovered-sudo"
    local inherited_sudo="$BATS_TEST_TMPDIR/inherited-sudo"
    local inherited_sudo_marker="$BATS_TEST_TMPDIR/inherited-sudo-ran"
    export CAPTURE_FILE="$BATS_TEST_TMPDIR/root-shell-discovered-sudo-argv.txt"
    export FAKE_DISCOVERED_SUDO="$fake_sudo"
    export INHERITED_SUDO_MARKER="$inherited_sudo_marker"
    export SUDO="$inherited_sudo"

    cat > "$fake_sudo" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$CAPTURE_FILE"
if [[ "${1:-}" == "-n" ]]; then
    shift
fi
exec "$@"
EOF
    chmod +x "$fake_sudo"
    cat > "$inherited_sudo" <<'EOF'
#!/usr/bin/env bash
printf 'unexpected\n' > "$INHERITED_SUDO_MARKER"
exit 99
EOF
    chmod +x "$inherited_sudo"

    _acfs_system_binary_path() {
        case "${1:-}" in
            sudo) printf '%s\n' "$FAKE_DISCOVERED_SUDO" ;;
            env) printf '/usr/bin/env\n' ;;
            bash) printf '/bin/bash\n' ;;
            *) return 1 ;;
        esac
    }

    run run_as_root_shell "printf 'discovered-ok\n'"
    assert_success
    assert_output "discovered-ok"
    [[ ! -e "$inherited_sudo_marker" ]] || fail "run_as_root_shell trusted inherited SUDO"

    local -a argv=()
    mapfile -t argv < "$CAPTURE_FILE"
    [[ "${argv[0]:-}" == "-n" ]] || fail "Expected noninteractive sudo (-n), got: ${argv[*]}"
}

@test "run_as_target_shell stdin mode treats ACFS_BIN_DIR as inert PATH data" {
    local marker="$BATS_TEST_TMPDIR/target-shell-stdin-path-injection"
    local out
    export ACFS_BIN_DIR="\$(printf pwn > '$marker')"

    run_as_target() {
        "$@"
    }

    out="$(printf "printf 'ok\\n'\n" | run_as_target_shell)"
    [[ "$out" == "ok" ]] || fail "Expected ok, got: $out"
    [[ ! -e "$marker" ]] || fail "ACFS_BIN_DIR command substitution executed"
}

@test "run_as_target: extends PATH for target-user non-login shells" {
    export TARGET_USER="testuser"
    export TARGET_HOME="/home/testuser"
    export ACFS_BIN_DIR="/home/testuser/.local/bin"

    _acfs_getent_passwd_entry() {
        if [[ "${1:-}" == "testuser" ]]; then
            printf 'testuser:x:1000:1000::/home/testuser:/bin/bash\n'
            return 0
        fi
        return 1
    }

    use_spy_sudo

    run run_as_target env
    assert_success

    local captured
    captured="$(cat "$STUB_DIR/sudo.log")"
    [[ "$captured" == *"PATH=/home/testuser/.local/bin:/home/testuser/.local/bin:/home/testuser/.acfs/bin:/home/testuser/.cargo/bin:/home/testuser/.bun/bin:/home/testuser/.atuin/bin:/home/testuser/go/bin:"* ]] \
        || fail "Expected run_as_target to extend PATH for target-user bins, got: $captured"
}

@test "run_as_target: target-user PATH includes /usr/local/bin even when the caller PATH is OS-only (#386)" {
    export TARGET_USER="testuser"
    export TARGET_HOME="/home/testuser"
    export ACFS_BIN_DIR="/home/testuser/.local/bin"

    _acfs_getent_passwd_entry() {
        if [[ "${1:-}" == "testuser" ]]; then
            printf 'testuser:x:1000:1000::/home/testuser:/bin/bash\n'
            return 0
        fi
        return 1
    }

    use_spy_sudo

    # install.sh sanitizes its own PATH to the OS-owned directories before
    # any module runs; verify steps such as stack.slb's `slb --help` must
    # still find binaries that upstream installers place in /usr/local/bin.
    local captured
    PATH="/usr/sbin:/usr/bin:/sbin:/bin" run run_as_target env
    assert_success
    captured="$(cat "$STUB_DIR/sudo.log")"
    [[ "$captured" == *"/home/testuser/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin:/usr/sbin:/usr/bin:/sbin:/bin "* ]] \
        || fail "Expected the system prefix (with /usr/local/bin) before the inherited PATH, got: $captured"
}

@test "run_as_target_runner clears ambient startup hooks and ACFS context" {
    local current_user
    local current_home
    local startup_hook="$BATS_TEST_TMPDIR/bash-env-hook"
    local startup_marker="$BATS_TEST_TMPDIR/bash-env-ran"
    local verified_script="$BATS_TEST_TMPDIR/verified-installer.sh"

    current_user="$(command id -un)"
    current_home="$(_acfs_resolve_target_home "$current_user")"
    export TARGET_USER="$current_user"
    export TARGET_HOME="$current_home"
    export BASH_ENV="$startup_hook"
    export ENV="$startup_hook"
    export ACFS_RAW="https://attacker.invalid/source"
    export ACFS_REF="attacker-ref"
    export ACFS_BIN_DIR="$BATS_TEST_TMPDIR/poisoned-bin"
    mkdir -p "$ACFS_BIN_DIR"

    cat > "$startup_hook" <<EOF
printf 'executed\n' > '$startup_marker'
EOF
    cat > "$verified_script" <<'EOF'
printf 'path=%s\n' "$PATH"
printf 'ru=%s\n' "${RU_NON_INTERACTIVE:-missing}"
printf 'bash_env=%s\n' "${BASH_ENV:-missing}"
printf 'acfs_raw=%s\n' "${ACFS_RAW:-missing}"
EOF

    run run_as_target_runner env RU_NON_INTERACTIVE=1 bash "$verified_script"
    assert_success
    # Fixed PATH = sudo secure_path: root-owned system prefixes only (no
    # caller entries, no user-writable dirs), but /usr/local/{s,}bin present
    # so an installer's `command -v` sees what `make install` produced (#386).
    assert_output --partial "path=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
    assert_output --partial "ru=1"
    assert_output --partial "bash_env=missing"
    assert_output --partial "acfs_raw=missing"
    [[ ! -e "$startup_marker" ]] || fail "BASH_ENV executed before the verified installer"
}

@test "run_as_target_runner strips loader controls before its first external command" {
    local helpers="$PROJECT_ROOT/scripts/lib/install_helpers.sh"

    run /bin/bash --noprofile --norc -c '
        set -euo pipefail
        source "$1"
        [[ "$(/usr/bin/uname -s)" == "Linux" ]] || exit 0

        target_user="$(/usr/bin/id -un)"
        target_home="$(_acfs_resolve_target_home "$target_user")"
        export TARGET_USER="$target_user" TARGET_HOME="$target_home"

        export LD_TRACE_LOADED_OBJECTS=1
        if ! output="$(
            printf '\''%s\n'\'' '\''printf "%s|%s|%s\\n" runner-ok "$TARGET_USER" "$TARGET_HOME"'\'' |
                run_as_target_runner bash -s -- 2>&1
        )"; then
            unset LD_TRACE_LOADED_OBJECTS
            printf "%s\n" "$output" >&2
            exit 1
        fi
        unset LD_TRACE_LOADED_OBJECTS

        [[ "$output" == "runner-ok|$target_user|$target_home" ]]
    ' _ "$helpers"

    assert_success
}

@test "run_as_target_runner preserves verified runner failure status" {
    local current_user
    local current_home
    local status

    current_user="$(command id -un)"
    current_home="$(_acfs_resolve_target_home "$current_user")"
    export TARGET_USER="$current_user"
    export TARGET_HOME="$current_home"

    if printf 'exit 23\n' | run_as_target_runner bash -s --; then
        fail "expected verified runner failure"
    else
        status=$?
    fi

    [[ "$status" -eq 23 ]]
}

@test "run_as_target_runner rejects explicit hook injection and interpreter options" {
    local current_user
    local current_home
    local verified_script="$BATS_TEST_TMPDIR/verified-installer.sh"

    current_user="$(command id -un)"
    current_home="$(_acfs_resolve_target_home "$current_user")"
    export TARGET_USER="$current_user"
    export TARGET_HOME="$current_home"
    printf 'printf ok\\n\n' > "$verified_script"

    run run_as_target_runner env BASH_ENV="$BATS_TEST_TMPDIR/attacker" bash "$verified_script"
    assert_failure
    assert_output --partial "Refusing unapproved clean runner environment variable: BASH_ENV"

    run run_as_target_runner bash -c 'printf pwned'
    assert_failure
    assert_output --partial "requires a regular, non-symlink absolute script file"

    run run_as_target_runner python "$verified_script"
    assert_failure
    assert_output --partial "Refusing unapproved clean target runner: python"
}

@test "installer target-user runners use noninteractive sudo" {
    local helpers="$PROJECT_ROOT/scripts/lib/install_helpers.sh"
    local installer="$PROJECT_ROOT/install.sh"

    run grep -F '"$sudo_bin" -n -u "$user" "$env_bin" "${env_args[@]}" "$sh_bin"' "$helpers"
    assert_success

    run grep -F '"$sudo_bin" -n -u "$user" "$env_bin" "${env_args[@]}" "$sh_bin"' "$installer"
    assert_success

    run grep -F 'postgres_runner=("$postgres_sudo_bin" -n -u postgres -H)' "$installer"
    assert_success
}

@test "installer upgrade setup requires root instead of prompting for sudo" {
    local installer="$PROJECT_ROOT/install.sh"
    local phase

    # Since bf205c78 the upgrade phase refuses non-root up front, so it can
    # never block on a sudo password prompt; it may only advise sudo in logs.
    phase="$(awk '/^run_ubuntu_upgrade_phase\(\) \{/{f=1} f{print} f&&/^\}/{exit}' "$installer")"
    [[ -n "$phase" ]]
    grep -qF 'if [[ $EUID -ne 0 ]]; then' <<<"$phase"
    grep -qF 'Ubuntu auto-upgrade requires running the installer as root' <<<"$phase"

    run grep -nE '(sudo|\$SUDO)' <<<"$(grep -vE '^[[:space:]]*(#|log_)' <<<"$phase")"
    assert_failure
    assert_output ""
}

@test "run_as_target: passwd home overrides stale TARGET_HOME and home-scoped bin dir" {
    local target_home
    local stale_home
    local captured

    target_home="$(create_temp_dir)"
    stale_home="$(create_temp_dir)"
    mkdir -p "$target_home/.local/bin" "$target_home/.acfs" "$stale_home/.local/bin" "$stale_home/.acfs"

    export TARGET_USER="acfstestuser"
    export TARGET_HOME="$stale_home"
    export ACFS_BIN_DIR="$stale_home/.local/bin"
    export ACFS_HOME="$stale_home/.acfs"

    _acfs_getent_passwd_entry() {
        if [[ "${1:-}" == "acfstestuser" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$target_home"
            return 0
        fi
        return 1
    }

    use_spy_sudo

    run run_as_target env
    assert_success

    captured="$(cat "$STUB_DIR/sudo.log")"
    [[ "$captured" == *"HOME=$target_home"* ]] || fail "Expected passwd target HOME, got: $captured"
    [[ "$captured" == *"TARGET_HOME=$target_home"* ]] || fail "Expected passwd TARGET_HOME, got: $captured"
    [[ "$captured" == *"ACFS_BIN_DIR=$target_home/.local/bin"* ]] || fail "Expected repaired ACFS_BIN_DIR, got: $captured"
    [[ "$captured" == *"ACFS_HOME=$target_home/.acfs"* ]] || fail "Expected repaired ACFS_HOME, got: $captured"
    [[ "$captured" != *"$stale_home"* ]] || fail "Stale home leaked into target environment: $captured"
}

@test "run_as_target: slash TARGET_HOME is not used as a stale-home rewrite prefix" {
    local target_home
    local captured

    target_home="$(create_temp_dir)"
    mkdir -p "$target_home/.local/bin" "$target_home/.acfs"

    export TARGET_USER="acfstestuser"
    export TARGET_HOME="/"
    export ACFS_BIN_DIR="/usr/local/bin"
    export ACFS_HOME="/opt/acfs"

    _acfs_getent_passwd_entry() {
        if [[ "${1:-}" == "acfstestuser" ]]; then
            printf 'acfstestuser:x:1000:1000::%s:/bin/bash\n' "$target_home"
            return 0
        fi
        return 1
    }

    use_spy_sudo

    run run_as_target env
    assert_success

    captured="$(cat "$STUB_DIR/sudo.log")"
    [[ "$captured" == *"HOME=$target_home"* ]] || fail "Expected passwd target HOME, got: $captured"
    [[ "$captured" == *"TARGET_HOME=$target_home"* ]] || fail "Expected passwd TARGET_HOME, got: $captured"
    [[ "$captured" == *"ACFS_BIN_DIR=/usr/local/bin"* ]] || fail "Slash TARGET_HOME rewrote ACFS_BIN_DIR: $captured"
    [[ "$captured" == *"ACFS_HOME=/opt/acfs"* ]] || fail "Slash TARGET_HOME rewrote ACFS_HOME: $captured"
}

@test "primary bin helpers fail clearly without HOME or ACFS_BIN_DIR" {
    run env -i PATH="/usr/bin:/bin" bash -c 'set -euo pipefail; source "$1"; source "$2"; acfs_link_primary_bin_command /tmp/source cmd' _ "$PROJECT_ROOT/scripts/lib/logging.sh" "$PROJECT_ROOT/scripts/lib/install_helpers.sh"
    assert_failure
    assert_output --partial "ACFS_BIN_DIR must be an absolute path"
    refute_output --partial "unbound variable"

    run env -i PATH="/usr/bin:/bin" bash -c 'set -euo pipefail; source "$1"; source "$2"; acfs_install_executable_into_primary_bin /tmp/source cmd' _ "$PROJECT_ROOT/scripts/lib/logging.sh" "$PROJECT_ROOT/scripts/lib/install_helpers.sh"
    assert_failure
    assert_output --partial "ACFS_BIN_DIR must be an absolute path"
    refute_output --partial "unbound variable"
}

@test "run_as_target: preserves ACFS bootstrap context for generated child shells" {
    export TARGET_USER="testuser"
    export TARGET_HOME="/home/testuser"
    export ACFS_HOME="/home/testuser/.acfs"
    export ACFS_BIN_DIR="/home/testuser/.local/bin"
    export ACFS_BOOTSTRAP_DIR="/tmp/acfs-bootstrap"
    export ACFS_LIB_DIR="/tmp/acfs-bootstrap/scripts/lib"
    export ACFS_GENERATED_DIR="/tmp/acfs-bootstrap/scripts/generated"
    export ACFS_ASSETS_DIR="/tmp/acfs-bootstrap/acfs"
    export ACFS_CHECKSUMS_YAML="/tmp/acfs-bootstrap/checksums.yaml"
    export ACFS_MANIFEST_YAML="/tmp/acfs-bootstrap/acfs.manifest.yaml"
    export CHECKSUMS_FILE="/tmp/acfs-bootstrap/checksums.yaml"
    export ACFS_REF="main"

    _acfs_getent_passwd_entry() {
        if [[ "${1:-}" == "testuser" ]]; then
            printf 'testuser:x:1000:1000::/home/testuser:/bin/bash\n'
            return 0
        fi
        return 1
    }

    use_spy_sudo

    run run_as_target env
    assert_success

    local captured
    captured="$(cat "$STUB_DIR/sudo.log")"
    [[ "$captured" == *"ACFS_BOOTSTRAP_DIR=/tmp/acfs-bootstrap"* ]] || fail "Missing ACFS_BOOTSTRAP_DIR: $captured"
    [[ "$captured" == *"ACFS_LIB_DIR=/tmp/acfs-bootstrap/scripts/lib"* ]] || fail "Missing ACFS_LIB_DIR: $captured"
    [[ "$captured" == *"ACFS_GENERATED_DIR=/tmp/acfs-bootstrap/scripts/generated"* ]] || fail "Missing ACFS_GENERATED_DIR: $captured"
    [[ "$captured" == *"ACFS_ASSETS_DIR=/tmp/acfs-bootstrap/acfs"* ]] || fail "Missing ACFS_ASSETS_DIR: $captured"
    [[ "$captured" == *"ACFS_CHECKSUMS_YAML=/tmp/acfs-bootstrap/checksums.yaml"* ]] || fail "Missing ACFS_CHECKSUMS_YAML: $captured"
    [[ "$captured" == *"ACFS_MANIFEST_YAML=/tmp/acfs-bootstrap/acfs.manifest.yaml"* ]] || fail "Missing ACFS_MANIFEST_YAML: $captured"
    [[ "$captured" == *"CHECKSUMS_FILE=/tmp/acfs-bootstrap/checksums.yaml"* ]] || fail "Missing CHECKSUMS_FILE: $captured"
    [[ "$captured" == *"ACFS_REF=main"* ]] || fail "Missing ACFS_REF: $captured"
}

@test "run_as_target: primes safe agent settings with unexported validated policy" {
    [[ "$EUID" -ne 0 ]] || skip "isolated same-account fixture requires a nonroot account"
    TARGET_USER="$(/usr/bin/id -un)"
    TARGET_HOME="$BATS_TEST_TMPDIR/agent home"
    ACFS_STATE_FILE="$TARGET_HOME/custom checkpoint.json"
    MODE=safe
    export -n MODE ACFS_STATE_FILE
    mkdir -p "$TARGET_HOME"
    _acfs_getent_passwd_entry() {
        printf '%s:x:%s:%s::%s:/bin/bash\n' "$TARGET_USER" "$EUID" "$(/usr/bin/id -g)" "$TARGET_HOME"
    }

    run run_as_target /usr/bin/python3 "$PROJECT_ROOT/scripts/lib/agy_locked.py" --acfs-prime-settings
    assert_success
    run /usr/bin/jq -e '.toolPermission == "request-review" and .agentMode == "" and .enableTerminalSandbox == true' \
        "$TARGET_HOME/.gemini/antigravity-cli/settings.json"
    assert_success
    [[ -f "$TARGET_HOME/.gemini/config/hooks/dcg-antigravity-hook.py" ]]

    # The explicit checkpoint is transported independently of the mode.
    run run_as_target /bin/bash -p -c 'printf "%s\n" "$ACFS_STATE_FILE"'
    assert_success
    assert_output "$ACFS_STATE_FILE"
}

@test "run_as_target: invalid agent priming context stops before executing a command" {
    local marker="$BATS_TEST_TMPDIR/invalid-agent-policy-command"
    MODE=unsupported
    run run_as_target /usr/bin/touch "$marker"
    assert_failure
    [[ ! -e "$marker" ]]

    MODE=safe
    ACFS_STATE_FILE=relative-checkpoint.json
    run run_as_target /usr/bin/touch "$marker"
    assert_failure
    [[ ! -e "$marker" ]]
}

@test "install.sh run_as_target: actual installer runner preserves safe priming policy" {
    [[ "$EUID" -ne 0 ]] || skip "isolated same-account fixture requires a nonroot account"
    local source_file="${ACFS_INSTALLER_POLICY_TEST_SOURCE:-$PROJECT_ROOT/install.sh}"
    local runner
    runner="$(sed -n '/^run_as_target() {$/,/^}$/p' "$source_file")"
    [[ -n "$runner" ]] || fail "Installer runner was not extracted"
    eval "$runner"
    TARGET_USER="$(/usr/bin/id -un)"
    TARGET_HOME="$BATS_TEST_TMPDIR/installer agent home"
    MODE=safe
    ACFS_STATE_FILE="$TARGET_HOME/custom checkpoint.json"
    export -n MODE ACFS_STATE_FILE
    mkdir -p "$TARGET_HOME"
    # Account-home metadata is inert; the installer-owned runner, env argv,
    # and real launcher execute unchanged. No helper runner is substituted.
    acfs_early_system_binary_path() { _acfs_system_binary_path "$@"; }
    acfs_early_getent_passwd_entry() {
        printf '%s:x:%s:%s::%s:/bin/bash\n' "$TARGET_USER" "$EUID" "$(/usr/bin/id -g)" "$TARGET_HOME"
    }
    acfs_early_resolve_current_user() { /usr/bin/id -un; }

    run run_as_target /usr/bin/python3 "$PROJECT_ROOT/scripts/lib/agy_locked.py" --acfs-prime-settings
    assert_success
    run /usr/bin/jq -e '.toolPermission == "request-review" and .agentMode == ""' \
        "$TARGET_HOME/.gemini/antigravity-cli/settings.json"
    assert_success
    run run_as_target /bin/bash -p -c 'printf "%s\n" "$ACFS_STATE_FILE"'
    assert_success
    assert_output "$ACFS_STATE_FILE"

    local marker="$BATS_TEST_TMPDIR/invalid-installer-policy-command"
    MODE=unsupported
    run run_as_target /usr/bin/touch "$marker"
    assert_failure
    [[ ! -e "$marker" ]]
    MODE=safe
    ACFS_STATE_FILE=relative-checkpoint.json
    run run_as_target /usr/bin/touch "$marker"
    assert_failure
    [[ ! -e "$marker" ]]
}

@test "_acfs_resolve_target_home: fails closed when NSS cannot resolve another user" {
    stub_command "getent" "" 2
    export HOME="$BATS_TEST_TMPDIR/current-home"

    run _acfs_resolve_target_home "missinguser"
    assert_failure
    assert_output ""
}

@test "_acfs_resolve_target_home: ignores slash passwd homes and falls back to current HOME" {
    local current_user
    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null)"
    export HOME="$BATS_TEST_TMPDIR/current-home"
    mkdir -p "$HOME"

    _acfs_getent_passwd_entry() {
        if [[ "${1:-}" == "$current_user" ]]; then
            printf '%s\n' "$current_user:x:1000:1000::/:/bin/bash"
            return 0
        fi
        return 2
    }

    run _acfs_resolve_target_home "$current_user"
    assert_success
    assert_output "$HOME"
}

@test "_acfs_resolve_target_home: current HOME fallback cannot override explicit target home" {
    local current_user
    local current_home
    local target_home

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null)"
    current_home="$(create_temp_dir)"
    target_home="$(create_temp_dir)"
    export HOME="$current_home"

    _acfs_getent_passwd_entry() {
        return 2
    }

    run _acfs_resolve_target_home "$current_user" "$target_home"
    assert_failure
    assert_output ""

    run _acfs_resolve_target_home "$current_user" "$current_home"
    assert_success
    assert_output "$current_home"
}

@test "_acfs_resolve_target_home: rejects slash HOME for current user when passwd resolution is unavailable" {
    local current_user
    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null)"
    export HOME="/"

    _acfs_getent_passwd_entry() {
        return 2
    }

    run _acfs_resolve_target_home "$current_user"
    assert_failure
    assert_output ""
}

@test "run_as_target: fails closed when target home cannot be resolved" {
    export TARGET_USER="missinguser"
    unset TARGET_HOME ACFS_BIN_DIR ACFS_HOME
    stub_command "getent" "" 2
    use_spy_sudo

    run run_as_target env
    assert_failure
    assert_output --partial "Invalid TARGET_HOME for 'missinguser': <empty>"

    if [[ -f "$STUB_DIR/sudo.log" ]] && [[ -s "$STUB_DIR/sudo.log" ]]; then
        fail "run_as_target should not invoke sudo when TARGET_HOME cannot be resolved"
    fi
}

@test "run_as_target: rejects slash TARGET_HOME override" {
    export TARGET_USER="testuser"
    export TARGET_HOME="/"
    use_spy_sudo

    run run_as_target env
    assert_failure
    assert_output --partial "Invalid TARGET_HOME for 'testuser': /"

    if [[ -f "$STUB_DIR/sudo.log" ]] && [[ -s "$STUB_DIR/sudo.log" ]]; then
        fail "run_as_target should not invoke sudo when TARGET_HOME is '/'"
    fi
}

@test "run_as_target: rejects invalid TARGET_USER before sudo" {
    export TARGET_USER="../bad user"
    export TARGET_HOME="/home/testuser"
    use_spy_sudo

    run run_as_target env
    assert_failure
    assert_output --partial "Invalid TARGET_USER '../bad user'"

    if [[ -f "$STUB_DIR/sudo.log" ]] && [[ -s "$STUB_DIR/sudo.log" ]]; then
        fail "run_as_target should not invoke sudo for invalid TARGET_USER"
    fi
}

@test "_acfs_resolve_target_home: ignores function-poisoned passwd and identity shims" {
    local current_user=""
    local current_home=""

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null)"
    [[ -n "$current_user" ]] || skip "Could not resolve current user"
    [[ "$current_user" != "root" ]] || skip "Test requires a non-root current user"

    current_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    [[ -n "$current_home" ]] || skip "Could not resolve current home from passwd"
    export HOME="$current_home"

    getent() {
        printf '%s\n' 'poisoned:x:0:0::/tmp/poisoned:/bin/bash'
    }
    id() {
        printf '%s\n' 'poisoned'
    }
    whoami() {
        printf '%s\n' 'poisoned'
    }

    run _acfs_resolve_target_home "$current_user"
    assert_success
    assert_output "$current_home"
}

@test "run_as_target: ignores function-poisoned whoami on same-user fast path" {
    local current_user=""
    local current_home=""

    current_user="$(command id -un 2>/dev/null || command whoami 2>/dev/null)"
    [[ -n "$current_user" ]] || skip "Could not resolve current user"
    [[ "$current_user" != "root" ]] || skip "Test requires a non-root current user"

    current_home="$(command getent passwd "$current_user" | cut -d: -f6)"
    [[ -n "$current_home" ]] || skip "Could not resolve current home from passwd"

    export TARGET_USER="$current_user"
    export TARGET_HOME="$current_home"
    unset ACFS_BIN_DIR ACFS_HOME

    whoami() {
        printf '%s\n' 'poisoned'
    }

    use_spy_sudo

    run run_as_target env
    assert_success
    assert_output --partial "HOME=$current_home"

    if [[ -f "$STUB_DIR/sudo.log" ]] && [[ -s "$STUB_DIR/sudo.log" ]]; then
        fail "run_as_target should not invoke sudo on the same-user fast path"
    fi
}

@test "run_as_target: same-user fast path preserves caller directory" {
    local caller_dir="$BATS_TEST_TMPDIR/caller"
    local target_home="$BATS_TEST_TMPDIR/target home"
    local after_pwd=""
    local status=0

    mkdir -p "$caller_dir" "$target_home"

    export TARGET_USER="testuser"
    export TARGET_HOME="$target_home"
    unset ACFS_BIN_DIR ACFS_HOME

    _acfs_resolve_current_user() {
        printf 'testuser\n'
    }

    _acfs_getent_passwd_entry() {
        if [[ "${1:-}" == "testuser" ]]; then
            printf 'testuser:x:1000:1000::%s:/bin/bash\n' "$target_home"
            return 0
        fi
        return 1
    }

    cd "$caller_dir" || fail "failed to enter caller dir"
    run_as_target true || status=$?
    after_pwd="$(pwd -P)"
    cd "$PROJECT_ROOT" || true

    [[ "$status" -eq 0 ]] || fail "run_as_target failed with status $status"
    [[ "$after_pwd" == "$caller_dir" ]] || fail "run_as_target leaked cwd: $after_pwd"
}

@test "acfs_ensure_primary_bin_dir: rejects invalid ACFS_BIN_DIR before mkdir" {
    export TARGET_USER="testuser"
    export TARGET_HOME="/home/testuser"
    export ACFS_BIN_DIR="relative/bin"
    use_spy_sudo

    run_as_target() {
        echo "run_as_target invoked"
        return 0
    }

    run acfs_ensure_primary_bin_dir
    assert_failure
    assert_output --partial "ACFS_BIN_DIR must be an absolute path and cannot be '/'"
    refute_output --partial "run_as_target invoked"

    if [[ -f "$STUB_DIR/sudo.log" ]] && [[ -s "$STUB_DIR/sudo.log" ]]; then
        fail "acfs_ensure_primary_bin_dir should not invoke sudo for invalid ACFS_BIN_DIR"
    fi
}

@test "acfs_ensure_primary_bin_dir: does not use current HOME when TARGET_HOME is unresolved" {
    export TARGET_USER="missinguser"
    unset TARGET_HOME
    export HOME="$(create_temp_dir)"
    export ACFS_BIN_DIR="/usr/local/bin"

    use_spy_sudo
    stub_command "getent" "" 2
    stub_command "id" "otheruser" 0
    stub_command "whoami" "otheruser" 0

    run acfs_ensure_primary_bin_dir
    assert_failure
    assert_output --partial "Invalid TARGET_HOME for 'missinguser'"

    if [[ -f "$STUB_DIR/sudo.log" ]] && [[ -s "$STUB_DIR/sudo.log" ]]; then
        fail "acfs_ensure_primary_bin_dir should not invoke sudo when TARGET_HOME cannot be resolved"
    fi
}

@test "_acfs_run_root_bin_command: rejects bare command names" {
    run _acfs_run_root_bin_command mkdir -p "$BATS_TEST_TMPDIR/root-bin"

    assert_failure
    assert_output --partial "Root primary bin command must be an absolute trusted path"
}

@test "primary bin helpers resolve trusted coreutils before root-owned writes" {
    local calls_file="$BATS_TEST_TMPDIR/primary-bin-root-calls.log"

    export TARGET_USER="testuser"
    export TARGET_HOME="/home/testuser"
    export ACFS_BIN_DIR="/usr/local/bin"

    _acfs_system_binary_path() {
        case "${1:-}" in
            mkdir|ln|install)
                printf '/trusted/%s\n' "$1"
                return 0
                ;;
        esac
        return 1
    }

    _acfs_run_root_bin_command() {
        printf '%s\n' "$*" >> "$calls_file"
        return 0
    }

    run acfs_link_primary_bin_command /tmp/source-tool tool
    assert_success

    run acfs_install_executable_into_primary_bin /tmp/source-tool installed-tool
    assert_success

    local calls
    calls="$(cat "$calls_file")"
    [[ "$calls" == *"/trusted/mkdir -p /usr/local/bin"* ]] || fail "mkdir was not trusted: $calls"
    [[ "$calls" == *"/trusted/ln -sf /tmp/source-tool /usr/local/bin/tool"* ]] || fail "ln was not trusted: $calls"
    [[ "$calls" == *"/trusted/install -m 0755 /tmp/source-tool /usr/local/bin/installed-tool"* ]] || fail "install was not trusted: $calls"
    [[ "$calls" != *$'\n'"mkdir "* ]] || fail "bare mkdir leaked into root helper: $calls"
    [[ "$calls" != *$'\n'"ln "* ]] || fail "bare ln leaked into root helper: $calls"
    [[ "$calls" != *$'\n'"install "* ]] || fail "bare install leaked into root helper: $calls"
}

@test "_acfs_force_reinstall_enabled: returns 0 when true" {
    export ACFS_FORCE_REINSTALL="true"
    run _acfs_force_reinstall_enabled
    assert_success
}

@test "_acfs_force_reinstall_enabled: returns 1 when false" {
    export ACFS_FORCE_REINSTALL="false"
    run _acfs_force_reinstall_enabled
    assert_failure
}

# -------------------------------------------------
# Skip-if-installed tests (bd-1eop)
# -------------------------------------------------

@test "acfs_module_is_installed: returns false when no check defined" {
    # Clear installed_check arrays
    unset ACFS_MODULE_INSTALLED_CHECK ACFS_MODULE_INSTALLED_CHECK_RUN_AS
    declare -gA ACFS_MODULE_INSTALLED_CHECK=()
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=()

    run acfs_module_is_installed "mod1"
    assert_failure
}

@test "acfs_module_is_installed: returns true when check succeeds" {
    unset ACFS_MODULE_INSTALLED_CHECK ACFS_MODULE_INSTALLED_CHECK_RUN_AS
    declare -gA ACFS_MODULE_INSTALLED_CHECK=( ["mod1"]="true" )
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=( ["mod1"]="current" )

    run acfs_module_is_installed "mod1"
    assert_success
}

@test "acfs_module_is_installed: returns false when check fails" {
    unset ACFS_MODULE_INSTALLED_CHECK ACFS_MODULE_INSTALLED_CHECK_RUN_AS
    declare -gA ACFS_MODULE_INSTALLED_CHECK=( ["mod1"]="false" )
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=( ["mod1"]="current" )

    run acfs_module_is_installed "mod1"
    assert_failure
}

@test "tools.ast_grep: an unrelated sg binary cannot satisfy the presence or version check" {
    source "$PROJECT_ROOT/scripts/generated/manifest_index.sh"
    local bin="$BATS_TEST_TMPDIR/group-tools"
    mkdir -p "$bin"
    ln -s /bin/true "$bin/sg"
    # Probe only these commands, regardless of the developer's installed tools.
    acfs_run_verification_shell() {
        [[ "$1" == target_user ]] || return 1
        PATH="$bin" /bin/bash --noprofile --norc -c "$2"
    }

    run acfs_module_is_installed tools.ast_grep
    assert_failure
    run acfs_verify_module_commands tools.ast_grep
    assert_failure
    ln -s /bin/true "$bin/ast-grep"
    run acfs_module_is_installed tools.ast_grep
    assert_success
    run acfs_verify_module_commands tools.ast_grep
    assert_success
}

@test "acfs_should_skip_module: skips installed modules" {
    unset ACFS_MODULE_INSTALLED_CHECK ACFS_MODULE_INSTALLED_CHECK_RUN_AS
    declare -gA ACFS_MODULE_INSTALLED_CHECK=( ["mod1"]="true" )
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=( ["mod1"]="current" )
    declare -gA ACFS_MODULE_VERIFY_COUNT=( ["mod1"]="1" )
    declare -gA ACFS_MODULE_VERIFY_COMMAND=( ["mod1.0"]="true" )
    declare -gA ACFS_MODULE_VERIFY_RUN_AS=( ["mod1"]="current" )
    export ACFS_FORCE_REINSTALL=false

    run acfs_should_skip_module "mod1"
    assert_success  # 0 means should skip
}

@test "acfs_should_skip_module: does not skip when force reinstall" {
    unset ACFS_MODULE_INSTALLED_CHECK ACFS_MODULE_INSTALLED_CHECK_RUN_AS
    declare -gA ACFS_MODULE_INSTALLED_CHECK=( ["mod1"]="true" )
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=( ["mod1"]="current" )
    export ACFS_FORCE_REINSTALL=true

    run acfs_should_skip_module "mod1"
    assert_failure  # 1 means do not skip (install)
}

@test "acfs_should_skip_module: requires live verification even when presence check passes" {
    declare -gA ACFS_MODULE_INSTALLED_CHECK=( ["mod1"]="true" )
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=( ["mod1"]="current" )
    declare -gA ACFS_MODULE_VERIFY_COUNT=( ["mod1"]="1" )
    declare -gA ACFS_MODULE_VERIFY_COMMAND=( ["mod1.0"]="false" )
    declare -gA ACFS_MODULE_VERIFY_RUN_AS=( ["mod1"]="current" )
    ACFS_FORCE_REINSTALL=false

    run acfs_should_skip_module mod1
    assert_failure

    ACFS_MODULE_VERIFY_COMMAND[mod1.0]="true"
    run acfs_should_skip_module mod1
    assert_success

    unset ACFS_MODULE_VERIFY_COUNT
    run acfs_should_skip_module mod1
    assert_failure
}

@test "acfs_run_verification_shell: mode and distro survive cleared transports and reach children" {
    # These are transport boundaries, not evidence of a privilege transition.
    # The actual guardian and native check still run with GNU timeout.
    run_as_root_shell() {
        printf 'context:root\n'
        /usr/bin/env -i PATH=/usr/bin:/bin /bin/bash --noprofile --norc -p -c "$1"
    }
    run_as_target_shell() {
        printf 'context:target_user\n'
        /usr/bin/env -i PATH=/usr/bin:/bin /bin/bash --noprofile --norc -p -c "$1"
    }
    run_as_current_shell() {
        printf 'context:current\n'
        /usr/bin/env -i PATH=/usr/bin:/bin /bin/bash --noprofile --norc -p -c "$1"
    }

    local mode family context expected
    local check_cmd='printf "shell:%s:%s\n" "$MODE" "$ACFS_DISTRO_FAMILY"; /bin/bash -p -c '\''printf "child:%s:%s\n" "$MODE" "$ACFS_DISTRO_FAMILY"'\'''
    for mode in safe vibe; do
        MODE="$mode"
        export -n MODE
        for family in ubuntu arch; do
            ACFS_DISTRO_FAMILY="$family"
            export -n ACFS_DISTRO_FAMILY
            for context in root target_user current; do
                run acfs_run_verification_shell "$context" "$check_cmd"
                assert_success
                printf -v expected 'context:%s\nshell:%s:%s\nchild:%s:%s' "$context" "$mode" "$family" "$mode" "$family"
                assert_output "$expected"
            done
        done
    done
}

@test "acfs_run_verification_shell: nonroot Arch sudo transport checks the actual managed policy" {
    [[ "$EUID" -ne 0 ]] || skip "sudo path is bypassed when tests run as root"
    source "$PROJECT_ROOT/scripts/generated/manifest_index.sh"
    local policy_dir="$BATS_TEST_TMPDIR/sudoers.d"
    mkdir -p "$policy_dir"
    printf 'ubuntu ALL=(ALL) NOPASSWD:ALL\n' > "$policy_dir/90-acfs"
    chmod 0440 "$policy_dir/90-acfs"
    export TARGET_USER=ubuntu
    MODE=safe
    ACFS_DISTRO_FAMILY=arch
    export -n MODE ACFS_DISTRO_FAMILY
    export ACFS_TEST_SUDO_BIN="$BATS_TEST_TMPDIR/cleared-sudo"
    cat > "$ACFS_TEST_SUDO_BIN" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == -n ]] || exit 90
shift
exec /usr/bin/env -i PATH=/usr/bin:/bin "$@"
EOF
    chmod +x "$ACFS_TEST_SUDO_BIN"
    _acfs_system_binary_path() {
        case "$1" in
            sudo) printf '%s\n' "$ACFS_TEST_SUDO_BIN" ;;
            *) printf '/usr/bin/%s\n' "$1" ;;
        esac
    }
    # Only account ownership is modeled; real sudo argv construction, the
    # cleared environment, deadline shells, and authored policy check run.
    local check_cmd='stat() { local result; result=$(/usr/bin/stat "$@") || return; printf "0:%s\n" "${result#*:}"; }; '
    local policy_check="${ACFS_MODULE_VERIFY_COMMAND[users.ubuntu.2]}"
    check_cmd+="${policy_check//\/etc\/sudoers.d/$policy_dir}"
    run acfs_run_verification_shell root "$check_cmd"
    assert_failure
    [[ "$(cat "$policy_dir/90-acfs")" == 'ubuntu ALL=(ALL) NOPASSWD:ALL' ]]

    chmod 0640 "$policy_dir/90-acfs"
    printf 'ubuntu ALL=(ALL) PASSWD:ALL\n' > "$policy_dir/90-acfs"
    chmod 0440 "$policy_dir/90-acfs"
    run acfs_run_verification_shell root "$check_cmd"
    assert_success
}

@test "acfs_run_verification_shell: authored user check honors safe and preserves vibe failures" {
    source "$PROJECT_ROOT/scripts/generated/manifest_index.sh"
    # Define the account boundary inside the authored shell; never exercise
    # the host account or sudoers, while using the shipped mode predicate.
    local check_cmd='runuser() { printf "passwordless check\n"; return 41; }; '
    check_cmd+="${ACFS_MODULE_VERIFY_COMMAND[users.ubuntu.1]}"
    run_as_root_shell() {
        /usr/bin/env -i PATH=/usr/bin:/bin /bin/bash --noprofile --norc -p -c "$1"
    }

    MODE=safe
    export -n MODE
    run acfs_run_verification_shell root "$check_cmd"
    assert_success
    assert_output ""

    MODE=vibe
    run acfs_run_verification_shell root "$check_cmd"
    assert_equal "$status" 41
    assert_output "passwordless check"
}

@test "acfs_run_verification_shell: invalid mode fails before entering any transport" {
    local marker="$BATS_TEST_TMPDIR/invalid-mode-transport"
    run_as_root_shell() { touch "$marker"; }
    run_as_target_shell() { touch "$marker"; }
    run_as_current_shell() { touch "$marker"; }
    MODE=unsupported
    export -n MODE
    local context
    for context in root target_user current; do
        run acfs_run_verification_shell "$context" true
        assert_failure
        [[ ! -e "$marker" ]] || fail "Invalid mode reached $context transport"
    done
}

@test "acfs_run_verification_shell: invalid distro fails before entering any transport" {
    local marker="$BATS_TEST_TMPDIR/invalid-distro-transport"
    run_as_root_shell() { touch "$marker"; }
    run_as_target_shell() { touch "$marker"; }
    run_as_current_shell() { touch "$marker"; }
    MODE=safe
    ACFS_DISTRO_FAMILY='arch; printf unsafe'
    export -n ACFS_DISTRO_FAMILY
    local context
    for context in root target_user current; do
        run acfs_run_verification_shell "$context" true
        assert_failure
        [[ ! -e "$marker" ]] || fail "Invalid distro reached $context transport"
    done
}

@test "installer deadlines prefer the GNU alias and refuse a uutils-only system" {
    local bin="$BATS_TEST_TMPDIR/deadline-bin" resolver=""
    mkdir -p "$bin"
    # Redirect the shipped resolver's /usr/bin lookups inside this test only.
    resolver="$(declare -f _acfs_system_binary_path)"
    eval "${resolver//\/usr\/bin\//"$bin/"}"
    printf '#!/bin/sh\nprintf "timeout (uutils coreutils) 0.10.0\\n"\n' > "$bin/timeout"
    chmod +x "$bin/timeout"
    run _acfs_system_binary_path timeout
    assert_failure
    [[ -z "$output" ]]

    printf '#!/bin/sh\nprintf "timeout (GNU coreutils) 9.7\\n"\n' > "$bin/timeout"
    run _acfs_system_binary_path timeout
    assert_success
    [[ "$output" == "$bin/timeout" ]]

    touch "$bin/gnutimeout"
    chmod +x "$bin/gnutimeout"
    run _acfs_system_binary_path timeout
    assert_success
    [[ "$output" == "$bin/gnutimeout" ]]
}

# Use the real timeout and strict-shell runners. The fixture scales only the
# declared 120-second production allowance to keep a regression test short;
# its TERM-resistant child still exercises timeout's real kill escalation.
setup_verification_deadline_fixture() {
    export ACFS_VERIFY_FIXTURE_ROOT="$BATS_TEST_TMPDIR/verification"
    export ACFS_VERIFY_FIXTURE_SOURCE="$PROJECT_ROOT"
    ACFS_VERIFY_REAL_TIMEOUT="$(_acfs_system_binary_path timeout)" || return 1
    mkdir -p "$ACFS_VERIFY_FIXTURE_ROOT"
    # The timeout and hanging-tool fixtures also run in the root context. A
    # non-root caller reaches it through run_as_root_shell's sudo allow-list,
    # which deliberately drops ACFS_VERIFY_FIXTURE_ROOT (#507), so each script
    # carries its own absolute fixture path instead of reading the environment.
    local fixture_root_assignment
    printf -v fixture_root_assignment 'ACFS_VERIFY_FIXTURE_ROOT=%q\n' "$ACFS_VERIFY_FIXTURE_ROOT"
    {
        printf '#!/usr/bin/env bash\nset -euo pipefail\n%s' "$fixture_root_assignment"
        printf 'real_timeout=%q\n' "$ACFS_VERIFY_REAL_TIMEOUT"
        cat <<'EOF'
printf '%s\n' "$1 $2" >> "$ACFS_VERIFY_FIXTURE_ROOT/timeouts"
[[ "$1" == --kill-after=2s && "$2" == 120s ]] || exit 98
shift 2
printf '%s\n' "$BASHPID" > "$ACFS_VERIFY_FIXTURE_ROOT/timeout-pid"
duration=0.3s
[[ "${ACFS_VERIFY_FIXTURE_INTERRUPT:-false}" != true ]] || duration=7s
exec "$real_timeout" --kill-after=0.3s "$duration" "$@"
EOF
    } > "$ACFS_VERIFY_FIXTURE_ROOT/timeout"
    {
        printf '#!/usr/bin/env bash\n%s' "$fixture_root_assignment"
        cat <<'EOF'
trap '' TERM
while read -r key value; do
    if [[ "$key" == Pid: ]]; then
        printf '%s\n' "$value" > "$ACFS_VERIFY_FIXTURE_ROOT/probe-pid"
        break
    fi
done < /proc/self/status
(
    while read -r key value; do
        if [[ "$key" == Pid: ]]; then
            printf '%s\n' "$value" > "$ACFS_VERIFY_FIXTURE_ROOT/child-pid"
            break
        fi
    done < /proc/self/status
    printf 'started\n' > "$ACFS_VERIFY_FIXTURE_ROOT/started"
    # A broken implementation must fail the test without leaving an infinite
    # fixture behind. This is far longer than the scaled 0.3s probe deadline.
    fixture_end=$((SECONDS + 6))
    while (( SECONDS < fixture_end )); do /bin/sleep 0.05; done
) &
wait
EOF
    } > "$ACFS_VERIFY_FIXTURE_ROOT/hanging-tool"
    cat > "$ACFS_VERIFY_FIXTURE_ROOT/runner" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
# DSR can export its own log functions without their private array state.
# Initialize the repository's real logging in this standalone strict child.
unset -f log_error log_warn log_detail
unset _ACFS_LOGGING_SH_LOADED
source "$ACFS_VERIFY_FIXTURE_SOURCE/scripts/lib/logging.sh"
source "${ACFS_VERIFY_FIXTURE_HELPERS:-$ACFS_VERIFY_FIXTURE_SOURCE/scripts/lib/install_helpers.sh}"
if [[ "$1" == generated ]]; then
    # Load the actual generated installer before installing the fixture's
    # account transport and scaled timeout below.
    source "$ACFS_VERIFY_FIXTURE_SOURCE/scripts/generated/install_${2%%.*}.sh"
fi
_acfs_system_binary_path() {
    if [[ "$1" == timeout ]]; then
        [[ "${ACFS_VERIFY_FIXTURE_NO_TIMEOUT:-false}" != true ]] || return 1
        printf '%s/timeout\n' "$ACFS_VERIFY_FIXTURE_ROOT"
        return 0
    fi
    local candidate
    for candidate in "/usr/bin/$1" "/bin/$1" "/usr/sbin/$1" "/sbin/$1"; do
        if [[ -x "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}
# This is an identity fixture, not evidence of a real privilege transition.
run_as_target() { HOME="$ACFS_VERIFY_FIXTURE_ROOT/target-home" "$@"; }
run_as_root_shell() { _run_shell_with_strict_mode "$1" "$(_acfs_privileged_path_export_source)"; }
ACFS_MANIFEST_INDEX_LOADED=true
ACFS_FORCE_REINSTALL=false
declare -A ACFS_MODULE_INSTALLED_CHECK=([fixture]="$2")
declare -A ACFS_MODULE_INSTALLED_CHECK_RUN_AS=([fixture]="${3:-current}")
declare -A ACFS_MODULE_VERIFY_COUNT=([fixture]=2)
declare -A ACFS_MODULE_VERIFY_COMMAND=([fixture.0]="$2" [fixture.1]='touch "$ACFS_VERIFY_FIXTURE_ROOT/later-check"')
declare -A ACFS_MODULE_VERIFY_RUN_AS=([fixture]="${3:-current}")
result=0
case "$1" in
    generated)
        SCRIPT_DIR="$ACFS_VERIFY_FIXTURE_SOURCE"
        MODE=safe TARGET_USER=fixture TARGET_HOME="$ACFS_VERIFY_FIXTURE_ROOT/target-home"
        export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
        ACFS_GENERATED_SELECTION_READY=true
        if [[ "$3" != excluded ]]; then ACFS_EFFECTIVE_RUN["$2"]=1; fi
        if [[ "$3" == requested ]]; then ACFS_PLAN_REASON["$2"]="explicitly requested"; fi
        record_skipped_tool() { printf 'skipped:%s:%s\n' "$1" "$2"; }
        "acfs_generated_install_${2//./_}" || result=$?
        ;;
    present) acfs_module_is_installed fixture || result=$? ;;
    verify) acfs_verify_module fixture || result=$? ;;
    skip) acfs_should_skip_module fixture || result=$? ;;
    command) acfs_run_verification_command "${3:-current}" /bin/bash -c 'exit 41' || result=$? ;;
    interrupt)
        ACFS_VERIFY_FIXTURE_INTERRUPT=true acfs_run_verification_shell current "$2" &
        probe_runner_pid=$!
        for (( attempt=0; attempt<200; attempt++ )); do
            [[ ! -s "$ACFS_VERIFY_FIXTURE_ROOT/started" ]] || break
            /bin/sleep 0.01
        done
        [[ -s "$ACFS_VERIFY_FIXTURE_ROOT/started" ]] || exit 99
        # Signal from the same PID namespace as timeout. The /proc PID files
        # below are for read-only liveness assertions by the test harness.
        IFS= read -r timeout_pid < "$ACFS_VERIFY_FIXTURE_ROOT/timeout-pid"
        kill -TERM "$timeout_pid"
        wait "$probe_runner_pid" || result=$?
        ;;
    nvm)
        for function_name in _target_has_nvm_node _target_latest_nvm_node_bin _ensure_target_nvm_node; do
            eval "$(sed -n "/^${function_name}() {$/,/^}/p" "$ACFS_VERIFY_FIXTURE_SOURCE/install.sh")"
        done
        TARGET_HOME="$ACFS_VERIFY_FIXTURE_ROOT/target-home"
        TARGET_USER=fixture
        try_step() { shift; "$@"; }
        acfs_run_verified_upstream_script_as_target() {
            [[ "$*" == 'nvm bash' ]] || return 98
            touch "$ACFS_VERIFY_FIXTURE_ROOT/nvm-installer-attempted"
        }
        try_step_optional() {
            touch "$ACFS_VERIFY_FIXTURE_ROOT/node-installer-attempted"
            if [[ "${ACFS_VERIFY_FIXTURE_REPAIR:-false}" == true ]]; then
                printf '#!/bin/sh\nprintf "v22.0.0\\n"\n' > "$TARGET_HOME/.nvm/versions/node/v22.0.0/bin/node"
            fi
            # nvm can return 11 after a working Node has been installed.
            return 11
        }
        _ensure_target_nvm_node || result=$?
        ;;
    argv)
        acfs_run_verification_command target_user "$ACFS_VERIFY_FIXTURE_ROOT/quoted tool" \
            'literal; $(touch "$ACFS_VERIFY_FIXTURE_ROOT/injected")' || result=$?
        ;;
    stdin)
        acfs_verify_module fixture || result=$?
        IFS= read -r remaining
        printf 'remaining:%s\n' "$remaining"
        ;;
    phase)
        source "$ACFS_VERIFY_FIXTURE_SOURCE/scripts/lib/state.sh"
        ACFS_HOME="$ACFS_VERIFY_FIXTURE_ROOT/state"
        ACFS_STATE_FILE="$ACFS_HOME/state.json"
        ACFS_MODULE_FAILURES=()
        acfs_verify_phase() { acfs_verify_module fixture; }
        state_init
        run_phase languages 'Language verification' true || result=$?
        state_is_phase_completed languages && exit 99
        ;;
esac
printf 'returned:%s\n' "$result"
exit "$result"
EOF
    chmod +x "$ACFS_VERIFY_FIXTURE_ROOT/timeout" "$ACFS_VERIFY_FIXTURE_ROOT/hanging-tool" "$ACFS_VERIFY_FIXTURE_ROOT/runner"
}

assert_verification_fixture_stopped() {
    local pid_file pid state attempt
    for pid_file in probe-pid child-pid; do
        pid="$(cat "$ACFS_VERIFY_FIXTURE_ROOT/$pid_file")"
        for (( attempt=0; attempt<50; attempt++ )); do
            state="$(awk '{print $3}' "/proc/$pid/stat" 2>/dev/null || true)"
            [[ -n "$state" && "$state" != Z ]] || break
            /bin/sleep 0.01
        done
        if [[ -n "$state" && "$state" != Z ]]; then
            fail "Timed-out probe still running: $pid ($state)"
            return 1
        fi
    done
}

@test "acfs_verify_module: bounds a TERM-resistant check before later checks" {
    setup_verification_deadline_fixture

    run "$ACFS_VERIFY_REAL_TIMEOUT" --kill-after=0.2s 8s "$ACFS_VERIFY_FIXTURE_ROOT/runner" verify \
        '"$ACFS_VERIFY_FIXTURE_ROOT/hanging-tool" & wait'
    [[ -f "$ACFS_VERIFY_FIXTURE_ROOT/started" ]]
    assert_equal "$status" 1
    assert_output --partial 'returned:1'
    [[ ! -e "$ACFS_VERIFY_FIXTURE_ROOT/later-check" ]]
    [[ "$(cat "$ACFS_VERIFY_FIXTURE_ROOT/timeouts")" == '--kill-after=2s 120s' ]]
    assert_verification_fixture_stopped
}

@test "generated installers bound post-install verification and preserve module failure policy" {
    setup_verification_deadline_fixture
    local home="$ACFS_VERIFY_FIXTURE_ROOT/target-home"
    mkdir -p "$home/.cargo/bin" "$home/.bun/bin" "$home/.local/bin" "$home/.acfs/scripts/lib"
    # Only the package managers and the installed executables are fixtures.
    # Module selection, the generated functions and their verify shells are real.
    # Without a ready-made ast-grep, its module turns to Cargo.
    printf 'acfs_ast_grep_release() { return 1; }\n' > "$home/.acfs/scripts/lib/security.sh"
    ln -s /bin/true "$home/.cargo/bin/cargo"
    ln -s /bin/true "$home/.bun/bin/bun"
    ln -s "$ACFS_VERIFY_FIXTURE_ROOT/hanging-tool" "$home/.local/bin/ast-grep"
    ln -s "$ACFS_VERIFY_FIXTURE_ROOT/hanging-tool" "$home/.local/bin/vercel"

    local -a runner=("$ACFS_VERIFY_REAL_TIMEOUT" --kill-after=0.2s 8s "$ACFS_VERIFY_FIXTURE_ROOT/runner" generated)
    run "${runner[@]}" tools.ast_grep excluded
    assert_success
    assert_output --partial 'Skipping tools.ast_grep (not selected)'
    DRY_RUN=true run "${runner[@]}" tools.ast_grep selected
    assert_success
    assert_output --partial 'dry-run: verify: ast-grep --version'
    [[ ! -e "$ACFS_VERIFY_FIXTURE_ROOT/timeouts" && ! -e "$ACFS_VERIFY_FIXTURE_ROOT/started" ]]

    run "${runner[@]}" tools.ast_grep selected
    assert_equal "$status" 1
    assert_output --partial 'tools.ast_grep: verify failed: ast-grep --version'
    assert_verification_fixture_stopped

    run "${runner[@]}" cloud.vercel selected
    assert_success
    assert_output --partial 'skipped:cloud.vercel:verify failed: vercel --version'
    assert_verification_fixture_stopped

    run "${runner[@]}" cloud.vercel requested
    assert_equal "$status" 1
    assert_output --partial 'explicitly requested via --only'
    assert_verification_fixture_stopped
    [[ "$(wc -l < "$ACFS_VERIFY_FIXTURE_ROOT/timeouts")" -eq 3 ]]
}

@test "acfs_run_verification_heredoc: shows what a check says only when it fails" {
    run_as_target_shell() { /usr/bin/env -i PATH=/usr/bin:/bin /bin/bash --noprofile --norc -p -c "$1"; }
    export TMPDIR="$BATS_TEST_TMPDIR/tmp"
    mkdir "$TMPDIR"

    run acfs_run_verification_heredoc target_user <<'CHECK'
echo "a whole help page"
echo "and a note" >&2
CHECK
    assert_success
    assert_output ''

    run acfs_run_verification_heredoc target_user <<'CHECK'
echo "a whole help page"
echo "the reason" >&2
exit 3
CHECK
    assert_equal "$status" 3
    assert_output $'a whole help page\nthe reason'
    [[ -z "$(ls -A "$TMPDIR")" ]]
}

@test "acfs_run_verification_shell: interruption kills a resistant check and its child" {
    setup_verification_deadline_fixture

    run "$ACFS_VERIFY_REAL_TIMEOUT" --kill-after=0.2s 15s "$ACFS_VERIFY_FIXTURE_ROOT/runner" interrupt \
        '"$ACFS_VERIFY_FIXTURE_ROOT/hanging-tool" & wait'
    assert_equal "$status" 137
    assert_output --partial 'returned:137'
    assert_verification_fixture_stopped
}

@test "acfs_module_is_installed: bounds hanging presence checks in every execution context" {
    setup_verification_deadline_fixture
    local context check
    # Expand the path now: the root context's environment does not carry it.
    printf -v check 'exec %q' "$ACFS_VERIFY_FIXTURE_ROOT/hanging-tool"
    for context in current root target_user; do
        run "$ACFS_VERIFY_REAL_TIMEOUT" --kill-after=0.2s 8s "$ACFS_VERIFY_FIXTURE_ROOT/runner" present \
            "$check" "$context"
        assert_equal "$status" 137
        assert_output --partial 'returned:137'
        assert_verification_fixture_stopped
    done
    [[ "$(wc -l < "$ACFS_VERIFY_FIXTURE_ROOT/timeouts")" == 3 ]]
}

@test "acfs_verify_module: fails closed when the trusted timeout is unavailable" {
    setup_verification_deadline_fixture
    export ACFS_VERIFY_FIXTURE_NO_TIMEOUT=true

    run "$ACFS_VERIFY_FIXTURE_ROOT/runner" verify \
        'touch "$ACFS_VERIFY_FIXTURE_ROOT/unbounded-check"'
    assert_equal "$status" 1
    assert_output --partial 'returned:1'
    [[ ! -e "$ACFS_VERIFY_FIXTURE_ROOT/unbounded-check" ]]
    [[ ! -e "$ACFS_VERIFY_FIXTURE_ROOT/later-check" ]]
}

@test "acfs_run_verification_command: preserves native failure status in the target context" {
    setup_verification_deadline_fixture

    run "$ACFS_VERIFY_FIXTURE_ROOT/runner" command '' target_user
    assert_equal "$status" 41
    assert_output --partial 'returned:41'
}

@test "acfs_run_verification_command: preserves literal argv and the target environment" {
    setup_verification_deadline_fixture
    cat > "$ACFS_VERIFY_FIXTURE_ROOT/quoted tool" <<'EOF'
#!/usr/bin/env bash
[[ "$HOME" == "$ACFS_VERIFY_FIXTURE_ROOT/target-home" ]] || exit 42
[[ $# -eq 1 ]] || exit 43
printf 'argument:%s\n' "$1"
EOF
    chmod +x "$ACFS_VERIFY_FIXTURE_ROOT/quoted tool"

    run "$ACFS_VERIFY_FIXTURE_ROOT/runner" argv '' target_user
    assert_success
    assert_output --partial 'argument:literal; $(touch "$ACFS_VERIFY_FIXTURE_ROOT/injected")'
    assert_output --partial 'returned:0'
    [[ ! -e "$ACFS_VERIFY_FIXTURE_ROOT/injected" ]]
}

@test "acfs_verify_module: preserves helpers embedded in the authored check" {
    setup_verification_deadline_fixture

    run "$ACFS_VERIFY_FIXTURE_ROOT/runner" verify '
        fixture_manifest_helper() {
            [[ "$HOME" == "$ACFS_VERIFY_FIXTURE_ROOT/target-home" ]] || return 42
            printf "ready\n" > "$ACFS_VERIFY_FIXTURE_ROOT/embedded-helper"
        }
        fixture_manifest_helper
    ' target_user
    assert_success
    [[ "$(cat "$ACFS_VERIFY_FIXTURE_ROOT/embedded-helper")" == ready ]]
    [[ -f "$ACFS_VERIFY_FIXTURE_ROOT/later-check" ]]
}

@test "acfs_verify_module: checks cannot consume the installer's input" {
    setup_verification_deadline_fixture
    printf 'remaining-installer-input\n' > "$ACFS_VERIFY_FIXTURE_ROOT/input"

    run bash -c '"$ACFS_VERIFY_FIXTURE_ROOT/runner" stdin "read -r stolen" < "$ACFS_VERIFY_FIXTURE_ROOT/input"'
    assert_equal "$status" 1
    assert_output --partial 'remaining:remaining-installer-input'
    assert_output --partial 'returned:1'
    [[ ! -e "$ACFS_VERIFY_FIXTURE_ROOT/later-check" ]]
}

@test "run_phase: a timed-out verifier never creates a completed checkpoint" {
    setup_verification_deadline_fixture

    run "$ACFS_VERIFY_REAL_TIMEOUT" --kill-after=0.2s 15s "$ACFS_VERIFY_FIXTURE_ROOT/runner" phase \
        'exec "$ACFS_VERIFY_FIXTURE_ROOT/hanging-tool"'
    assert_equal "$status" 1
    assert_output --partial 'returned:1'
    jq -e '.failed_phase == "languages" and (.completed_phases | index("languages")) == null' \
        "$ACFS_VERIFY_FIXTURE_ROOT/state/state.json"
}

@test "_ensure_target_nvm_node: repairs a hung Node instead of hanging again during recovery" {
    setup_verification_deadline_fixture
    export ACFS_VERIFY_FIXTURE_REPAIR=true
    local node_bin="$ACFS_VERIFY_FIXTURE_ROOT/target-home/.nvm/versions/node/v22.0.0/bin"
    mkdir -p "$node_bin"
    cp "$ACFS_VERIFY_FIXTURE_ROOT/hanging-tool" "$node_bin/node"

    run "$ACFS_VERIFY_REAL_TIMEOUT" --kill-after=0.2s 15s "$ACFS_VERIFY_FIXTURE_ROOT/runner" nvm ''
    assert_success
    assert_output --partial 'returned:0'
    [[ -f "$ACFS_VERIFY_FIXTURE_ROOT/nvm-installer-attempted" ]]
    [[ -f "$ACFS_VERIFY_FIXTURE_ROOT/node-installer-attempted" ]]
    [[ "$(wc -l < "$ACFS_VERIFY_FIXTURE_ROOT/timeouts")" == 2 ]]
    assert_verification_fixture_stopped
}

@test "_ensure_target_nvm_node: rejects a hung Node left by a failed repair" {
    setup_verification_deadline_fixture
    local node_bin="$ACFS_VERIFY_FIXTURE_ROOT/target-home/.nvm/versions/node/v22.0.0/bin"
    mkdir -p "$node_bin"
    cp "$ACFS_VERIFY_FIXTURE_ROOT/hanging-tool" "$node_bin/node"

    run "$ACFS_VERIFY_REAL_TIMEOUT" --kill-after=0.2s 15s "$ACFS_VERIFY_FIXTURE_ROOT/runner" nvm ''
    assert_equal "$status" 1
    assert_output --partial 'returned:1'
    [[ -f "$ACFS_VERIFY_FIXTURE_ROOT/nvm-installer-attempted" ]]
    [[ -f "$ACFS_VERIFY_FIXTURE_ROOT/node-installer-attempted" ]]
    [[ "$(wc -l < "$ACFS_VERIFY_FIXTURE_ROOT/timeouts")" == 2 ]]
    assert_verification_fixture_stopped
}

@test "acfs_verify_module: earlier failed command cannot be hidden by a successful command" {
    declare -gA ACFS_MODULE_VERIFY_COUNT=( ["mod1"]="2" )
    declare -gA ACFS_MODULE_VERIFY_COMMAND=( ["mod1.0"]=$'false\ntrue' ["mod1.1"]="true" )
    declare -gA ACFS_MODULE_VERIFY_RUN_AS=( ["mod1"]="current" )

    run acfs_verify_module mod1
    assert_failure
}

@test "acfs_should_skip_module: authored verification accepts healthy alternate layouts" {
    declare -gA ACFS_MODULE_INSTALLED_CHECK=( ["mod1"]="false" )
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=( ["mod1"]="current" )
    export ACFS_TEST_RELOCATED_TOOL="$BATS_TEST_TMPDIR/alternate/tool"
    mkdir -p "${ACFS_TEST_RELOCATED_TOOL%/*}"
    printf '#!/bin/sh\nexit 0\n' > "$ACFS_TEST_RELOCATED_TOOL"
    chmod +x "$ACFS_TEST_RELOCATED_TOOL"
    acfs_verify_authored_module() { "$ACFS_TEST_RELOCATED_TOOL" --version; }
    ACFS_FORCE_REINSTALL=false

    run acfs_should_skip_module mod1
    assert_success

    ACFS_FORCE_REINSTALL=true
    run acfs_should_skip_module mod1
    assert_failure

    ACFS_FORCE_REINSTALL=false
    printf '#!/bin/sh\nexit 1\n' > "$ACFS_TEST_RELOCATED_TOOL"
    run acfs_should_skip_module mod1
    assert_failure

    acfs_verify_authored_module() { return 127; }
    run acfs_should_skip_module mod1
    assert_failure
}

@test "acfs_verify_module: dependency repair is observed despite force reinstall" {
    export ACFS_TEST_DEPENDENCY="$BATS_TEST_TMPDIR/dependency-ready"
    declare -gA ACFS_MODULE_VERIFY_COUNT=( ["mod1"]="1" )
    declare -gA ACFS_MODULE_VERIFY_COMMAND=( ["mod1.0"]='test -f "$ACFS_TEST_DEPENDENCY"' )
    declare -gA ACFS_MODULE_VERIFY_RUN_AS=( ["mod1"]="current" )
    ACFS_FORCE_REINSTALL=true

    run acfs_verify_module mod1
    assert_failure

    touch "$ACFS_TEST_DEPENDENCY"
    run acfs_verify_module mod1
    assert_success
}

@test "acfs_verify_module: authored readiness can extend manifest checks without recursion" {
    export ACFS_TEST_DEPENDENCY="$BATS_TEST_TMPDIR/service-ready"
    declare -gA ACFS_MODULE_VERIFY_COUNT=( ["mod1"]="1" )
    declare -gA ACFS_MODULE_VERIFY_COMMAND=( ["mod1.0"]="true" )
    declare -gA ACFS_MODULE_VERIFY_RUN_AS=( ["mod1"]="current" )
    acfs_verify_authored_module() {
        [[ "$1" == "mod1" ]] || return 2
        acfs_verify_module_commands "$1" && test -f "$ACFS_TEST_DEPENDENCY"
    }

    run acfs_verify_module mod1
    assert_failure
    touch "$ACFS_TEST_DEPENDENCY"
    run acfs_verify_module mod1
    assert_success

    ACFS_MODULE_VERIFY_COMMAND[mod1.0]="false"
    run acfs_verify_module mod1
    assert_failure
}

@test "acfs_verify_module: unhandled authored check falls back and unexpected status fails closed" {
    declare -gA ACFS_MODULE_VERIFY_COUNT=( ["mod1"]="1" )
    declare -gA ACFS_MODULE_VERIFY_COMMAND=( ["mod1.0"]="true" )
    declare -gA ACFS_MODULE_VERIFY_RUN_AS=( ["mod1"]="current" )
    acfs_verify_authored_module() { return 2; }

    run acfs_verify_module mod1
    assert_success

    acfs_verify_authored_module() { return 127; }
    run acfs_verify_module mod1
    assert_failure
}

@test "acfs_verify_module: uses authored contexts and fails when privileged execution fails" {
    declare -gA ACFS_MODULE_VERIFY_COUNT=( ["mod1"]="1" )
    declare -gA ACFS_MODULE_VERIFY_COMMAND=( ["mod1.0"]="fixture-check" )
    declare -gA ACFS_MODULE_VERIFY_RUN_AS=( ["mod1"]="root" )
    export ACFS_TEST_VERIFY_CONTEXT="$BATS_TEST_TMPDIR/verify-context"
    run_as_root_shell() { printf 'root:%s\n' "$1" >> "$ACFS_TEST_VERIFY_CONTEXT"; return 1; }
    run_as_target_shell() { printf 'target:%s\n' "$1" >> "$ACFS_TEST_VERIFY_CONTEXT"; }

    run acfs_verify_module mod1
    assert_failure
    [[ "$(cat "$ACFS_TEST_VERIFY_CONTEXT")" == root:*fixture-check* ]]

    ACFS_MODULE_VERIFY_RUN_AS[mod1]="target_user"
    run acfs_verify_module mod1
    assert_success
    [[ "$(tail -n 1 "$ACFS_TEST_VERIFY_CONTEXT")" == target:*fixture-check* ]]

    ACFS_MODULE_VERIFY_RUN_AS[mod1]="invalid"
    run acfs_verify_module mod1
    assert_failure
}

@test "acfs_verify_phase_modules: validates required and explicitly selected optional modules" {
    ACFS_EFFECTIVE_PLAN=(mod1 mod2 mod3)
    declare -gA ACFS_MODULE_PHASE=( ["mod1"]="5" ["mod2"]="5" ["mod3"]="6" )
    declare -gA ACFS_MODULE_OPTIONAL=( ["mod1"]="0" ["mod2"]="1" ["mod3"]="0" )
    declare -gA ACFS_MODULE_VERIFY_COUNT=( ["mod1"]="1" ["mod2"]="1" ["mod3"]="1" )
    declare -gA ACFS_MODULE_VERIFY_COMMAND=( ["mod1.0"]="true" ["mod2.0"]="false" ["mod3.0"]="false" )
    declare -gA ACFS_MODULE_VERIFY_RUN_AS=( ["mod1"]="current" ["mod2"]="current" ["mod3"]="current" )

    run acfs_verify_phase_modules 5
    assert_success
    run acfs_verify_phase_modules 6
    assert_failure

    ACFS_PLAN_REASON[mod2]="explicitly requested"
    run acfs_verify_phase_modules 5
    assert_failure

    ACFS_MODULE_VERIFY_COMMAND[mod2.0]="true"
    run acfs_verify_phase_modules 5
    assert_success
}

@test "acfs_verify_phase_modules: excludes unsupported distro modules and unselected modules" {
    ACFS_EFFECTIVE_PLAN=(mod1)
    declare -gA ACFS_MODULE_PHASE=( ["mod1"]="5" ["mod2"]="5" )
    declare -gA ACFS_MODULE_OPTIONAL=( ["mod1"]="0" ["mod2"]="0" )
    declare -gA ACFS_MODULE_FAMILIES=( ["mod1"]="ubuntu" )
    declare -gA ACFS_MODULE_VERIFY_COUNT=( ["mod1"]="1" ["mod2"]="1" )
    declare -gA ACFS_MODULE_VERIFY_COMMAND=( ["mod1.0"]="false" ["mod2.0"]="false" )
    declare -gA ACFS_MODULE_VERIFY_RUN_AS=( ["mod1"]="current" ["mod2"]="current" )
    ACFS_DISTRO_FAMILY=arch

    run acfs_verify_phase_modules 5
    assert_success
}

@test "acfs_module_is_installed: respects run_as target_user" {
    unset ACFS_MODULE_INSTALLED_CHECK ACFS_MODULE_INSTALLED_CHECK_RUN_AS
    declare -gA ACFS_MODULE_INSTALLED_CHECK=( ["mod1"]="true" )
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=( ["mod1"]="target_user" )

    # Mock run_as_target to just pass through to bash
    # Note: We need to export the function for subshells
    run_as_target() {
        "$@"
    }
    export -f run_as_target

    run acfs_module_is_installed "mod1"
    assert_success
}

@test "install.sh: --help names every option the installer accepts" {
    local help="" option="" count=0
    help="$(bash "$PROJECT_ROOT/install.sh" --help)"
    local -a missing=()
    while IFS= read -r option; do
        count=$((count + 1))
        grep -qE -- "(^|[ ,])${option}([ ,]|\$)" <<< "$help" || missing+=("$option")
    done < <(sed -n '/^parse_args() {$/,/^}$/p' "$PROJECT_ROOT/install.sh" \
        | grep -E '^ {12}--?[a-z|=*-]+\)$' | tr -d ' )' | tr '|' '\n' | grep -- '^--' | grep -v '=' | sort -u)
    [[ "$count" -gt 30 ]] || fail "Only $count options found"
    [[ ${#missing[@]} -eq 0 ]] || fail "Not in --help: ${missing[*]}"
}

@test "install.sh: an ordinary install handles every module that is on by default" {
    # Its phases are written out by hand, so a module they never name is saved
    # as selected and never set up.
    source "$PROJECT_ROOT/scripts/generated/manifest_index.sh"
    local code=""
    code="$(grep -vE '^[[:space:]]*#' "$PROJECT_ROOT/install.sh")"
    local module="" count=0
    local -a missing=()
    for module in "${ACFS_MODULES_IN_ORDER[@]}"; do
        [[ "${ACFS_MODULE_DEFAULT[$module]}" == "1" ]] || continue
        count=$((count + 1))
        grep -qE "(^|[^A-Za-z0-9_.])${module//./\\.}([^A-Za-z0-9_.]|\$)" <<< "$code" || missing+=("$module")
    done
    [[ "$count" -gt 50 ]] || fail "Only $count default modules found"
    [[ ${#missing[@]} -eq 0 ]] || fail "Never handled: ${missing[*]}"
}

@test "install_cli_tools: an ordinary install sets up SSH keepalive with the manifest's installer" {
    source "$PROJECT_ROOT/scripts/generated/manifest_index.sh"
    local function_name=""
    for function_name in acfs_legacy_module_selected acfs_legacy_module_is_required \
        acfs_try_module_step acfs_run_manifest_module acfs_run_manifest_installer install_cli_tools; do
        eval "$(sed -n "/^${function_name}() {\$/,/^}\$/p" "$PROJECT_ROOT/install.sh")"
    done
    set_phase() { :; }
    log_step() { :; }
    log_detail() { :; }
    log_success() { :; }
    log_warn() { printf 'WARN %s\n' "$*"; }
    try_step() { fail "SSH keepalive is optional"; }
    try_step_optional() { printf 'step: %s\n' "$1"; shift; "$@"; }
    acfs_should_skip_module() { [[ -f "$BATS_TEST_TMPDIR/ready" ]]; }
    acfs_generated_install_network_ssh_keepalive() {
        printf 'keepalive installer ran\n'
        return "${KEEPALIVE_STATUS:-0}"
    }
    should_run_module() { [[ "$1" == "$SELECTED" ]]; }
    ACFS_GENERATED_SELECTION_READY=true

    SELECTED=network.ssh_keepalive
    run install_cli_tools
    assert_success
    assert_output "step: Configuring SSH keepalive
keepalive installer ran"

    # Its failure doesn't stop the phase.
    KEEPALIVE_STATUS=1 run install_cli_tools
    assert_success
    assert_output --partial "keepalive installer ran"

    touch "$BATS_TEST_TMPDIR/ready"
    run install_cli_tools
    assert_success
    assert_output ""
    rm "$BATS_TEST_TMPDIR/ready"

    SELECTED=none
    run install_cli_tools
    assert_success
    assert_output ""

    # The generated phases run it themselves.
    SELECTED=network.ssh_keepalive
    acfs_use_generated_category() { [[ "$1" == network ]]; }
    acfs_run_generated_category_phase() { printf 'generated phase: %s\n' "$1"; }
    run install_cli_tools
    assert_success
    assert_output "generated phase: network"
}

@test "acfs.workspace: the installer starts no tmux server, the agents command opens the windows" {
    export WORKSPACE="$BATS_TEST_TMPDIR/workspace"
    mkdir -p "$WORKSPACE/bin" "$WORKSPACE/home"
    cat > "$WORKSPACE/bin/tmux" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$WORKSPACE/tmux-calls"
[[ "$1" != attach || -f "$WORKSPACE/session" ]]
EOF
    chmod +x "$WORKSPACE/bin/tmux"

    # Up to the next installer: a here-document inside has its own closing brace.
    eval "$(awk '/^acfs_generated_install_/ { inside = /_acfs_workspace\(/ } inside' \
        "$PROJECT_ROOT/scripts/generated/install_acfs.sh")"
    acfs_require_contract() { :; }
    acfs_generated_ensure_selection() { :; }
    should_run_module() { :; }
    log_step() { :; }
    log_success() { :; }
    in_workspace() {
        sed "s#/data/projects#$WORKSPACE/projects#g" \
            | HOME="$WORKSPACE/home" PATH="$WORKSPACE/bin:$PATH" bash -euo pipefail -s
    }
    run_as_target_shell() { in_workspace; }
    acfs_run_verification_heredoc() { in_workspace; }

    run acfs_generated_install_acfs_workspace
    assert_success
    [[ -d "$WORKSPACE/projects/my_first_project/.git" ]] || fail "No project folder"
    [[ ! -e "$WORKSPACE/tmux-calls" ]] || fail "The installer used tmux: $(cat "$WORKSPACE/tmux-calls")"

    # A second run keeps the one alias.
    run acfs_generated_install_acfs_workspace
    assert_success
    [[ "$(grep -c '^alias agents=' "$WORKSPACE/home/.zshrc.local")" == 1 ]] || fail "Alias missing or repeated"

    printf 'shopt -s expand_aliases\nsource "$HOME/.zshrc.local"\nagents\n' > "$WORKSPACE/use"
    HOME="$WORKSPACE/home" PATH="$WORKSPACE/bin:$PATH" bash "$WORKSPACE/use"
    local folder="$WORKSPACE/projects/my_first_project"
    run cat "$WORKSPACE/tmux-calls"
    assert_output "attach -t agents
new-session -s agents -n welcome -c $folder ; send-keys cat ~/.acfs/workspace-instructions.txt Enter ; new-window -d -n claude -c $folder ; new-window -d -n codex -c $folder ; new-window -d -n agy -c $folder"

    # With the session open, it only reattaches.
    touch "$WORKSPACE/session"
    rm "$WORKSPACE/tmux-calls"
    HOME="$WORKSPACE/home" PATH="$WORKSPACE/bin:$PATH" bash "$WORKSPACE/use"
    run cat "$WORKSPACE/tmux-calls"
    assert_output "attach -t agents"

    # The quick reference matches the keys and numbers ACFS gives tmux.
    grep -qx 'set -g prefix C-a' "$PROJECT_ROOT/acfs/tmux/tmux.conf"
    grep -qx 'set -g base-index 1' "$PROJECT_ROOT/acfs/tmux/tmux.conf"
    run cat "$WORKSPACE/home/.acfs/workspace-instructions.txt"
    assert_output --partial "1:welcome"
    assert_output --partial "4:agy"
    refute_output --partial "Ctrl-b"
}

@test "install_tailscale: repairs an existing client's service without reinstalling" {
    source_lib tailscale
    export ACFS_TAILSCALE_FIXTURE="$BATS_TEST_TMPDIR/tailscale"
    mkdir -p "$ACFS_TAILSCALE_FIXTURE"
    tailscale() { [[ "$1" == version ]] && printf '1.0.0\n'; }
    _tailscale_has_systemd() { return 0; }
    _tailscale_get_sudo() { printf '\n'; }
    acfs_arch_pkg_install() { touch "$ACFS_TAILSCALE_FIXTURE/reinstalled"; return 1; }
    systemctl() {
        case "$1" in
            is-enabled) test -f "$ACFS_TAILSCALE_FIXTURE/enabled" ;;
            is-active) test -f "$ACFS_TAILSCALE_FIXTURE/active" ;;
            enable)
                [[ "$*" == 'enable --now tailscaled' ]] || return 1
                printf 'enabled\n' >> "$ACFS_TAILSCALE_FIXTURE/service-actions"
                touch "$ACFS_TAILSCALE_FIXTURE/enabled" "$ACFS_TAILSCALE_FIXTURE/active"
                ;;
            *) return 1 ;;
        esac
    }

    run install_tailscale
    assert_success
    [[ ! -e "$ACFS_TAILSCALE_FIXTURE/reinstalled" ]]
    [[ -f "$ACFS_TAILSCALE_FIXTURE/active" ]]

    run install_tailscale
    assert_success
    [[ "$(wc -l < "$ACFS_TAILSCALE_FIXTURE/service-actions")" == 1 ]]
}

@test "install_tailscale: denied privilege remains failed until service setup recovers" {
    source_lib tailscale
    export ACFS_TAILSCALE_FIXTURE="$BATS_TEST_TMPDIR/tailscale"
    export ACFS_TAILSCALE_PRIVILEGE_ALLOWED=false
    mkdir -p "$ACFS_TAILSCALE_FIXTURE"
    tailscale() { [[ "$1" == version ]] && printf '1.0.0\n'; }
    _tailscale_has_systemd() { return 0; }
    _tailscale_get_sudo() { printf 'tailscale_fixture_sudo\n'; }
    tailscale_fixture_sudo() {
        [[ "$ACFS_TAILSCALE_PRIVILEGE_ALLOWED" == true ]] || return 1
        "$@"
    }
    systemctl() {
        case "$1" in
            is-enabled|is-active) test -f "$ACFS_TAILSCALE_FIXTURE/service-ready" ;;
            enable) touch "$ACFS_TAILSCALE_FIXTURE/service-ready" ;;
            *) return 1 ;;
        esac
    }

    run install_tailscale
    assert_failure
    [[ ! -e "$ACFS_TAILSCALE_FIXTURE/service-ready" ]]
    export ACFS_TAILSCALE_PRIVILEGE_ALLOWED=true
    run install_tailscale
    assert_success
    [[ -f "$ACFS_TAILSCALE_FIXTURE/service-ready" ]]
}

@test "install_tailscale: a successful service command must produce a running service" {
    source_lib tailscale
    tailscale() { [[ "$1" == version ]] && printf '1.0.0\n'; }
    _tailscale_has_systemd() { return 0; }
    _tailscale_get_sudo() { printf '\n'; }
    systemctl() { [[ "$1" == enable ]]; }

    run install_tailscale
    assert_failure
    assert_output --partial 'still not enabled and active'
}

@test "install_tailscale: verifies the executable and preserves hosts without systemd" {
    source_lib tailscale
    export ACFS_TAILSCALE_FIXTURE="$BATS_TEST_TMPDIR/tailscale"
    mkdir -p "$ACFS_TAILSCALE_FIXTURE"
    ACFS_DISTRO_FAMILY=arch
    _tailscale_has_systemd() { return 1; }
    _tailscale_get_sudo() { printf '\n'; }
    tailscale() {
        test -f "$ACFS_TAILSCALE_FIXTURE/client-ready" || return 1
        [[ "$1" == version ]] && printf '1.0.0\n'
    }
    acfs_arch_pkg_install() {
        [[ "$1" == tailscale ]] || return 1
        touch "$ACFS_TAILSCALE_FIXTURE/client-ready"
    }
    systemctl() { touch "$ACFS_TAILSCALE_FIXTURE/systemd-called"; return 1; }

    run install_tailscale
    assert_success
    [[ -f "$ACFS_TAILSCALE_FIXTURE/client-ready" ]]
    [[ ! -e "$ACFS_TAILSCALE_FIXTURE/systemd-called" ]]
}

@test "acfs_module_is_installed: target_user checks include ACFS user PATH prefix" {
    unset ACFS_MODULE_INSTALLED_CHECK ACFS_MODULE_INSTALLED_CHECK_RUN_AS
    declare -gA ACFS_MODULE_INSTALLED_CHECK=( ["mod1"]="command -v br" )
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=( ["mod1"]="target_user" )

    export CAPTURE_FILE="$BATS_TEST_TMPDIR/run_as_target_args.txt"
    run_as_target() {
        printf '%s\n' "$*" > "$CAPTURE_FILE"
        return 0
    }
    export -f run_as_target

    run acfs_module_is_installed "mod1"
    assert_success

    local captured
    captured="$(cat "$CAPTURE_FILE")"
    [[ "$captured" == *'_acfs_primary_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"'* ]] \
        || fail "Expected target-user installed check to compute runtime primary bin, got: $captured"
    [[ "$captured" == *'export PATH="${_acfs_primary_bin}:$HOME/.local/bin:$HOME/.acfs/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/.atuin/bin:$HOME/go/bin:$PATH"'* ]] \
        || fail "Expected target-user installed check to extend PATH, got: $captured"
    [[ "$captured" == *' --kill-after=2s 120s '* ]] \
        || fail "Expected target-user installed check to enforce its deadline, got: $captured"
    [[ "$captured" == *'command\ -v\ br'* ]] \
        || fail "Expected target-user installed check to pass its command as quoted data, got: $captured"
}

@test "acfs_module_is_installed: target_user checks fail closed without run_as_target" {
    unset ACFS_MODULE_INSTALLED_CHECK ACFS_MODULE_INSTALLED_CHECK_RUN_AS
    declare -gA ACFS_MODULE_INSTALLED_CHECK=( ["mod1"]="command -v false-positive-tool" )
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=( ["mod1"]="target_user" )

    export TARGET_USER="ubuntu"
    export TARGET_HOME="$BATS_TEST_TMPDIR/target-home"
    export ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    mkdir -p "$ACFS_BIN_DIR" "$BATS_TEST_TMPDIR/global-bin"

    cat > "$BATS_TEST_TMPDIR/global-bin/false-positive-tool" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$BATS_TEST_TMPDIR/global-bin/false-positive-tool"
    export PATH="$BATS_TEST_TMPDIR/global-bin:/usr/bin:/bin"

    unset -f run_as_target

    run acfs_module_is_installed "mod1"
    assert_failure
}

@test "acfs_module_is_installed: root checks fail closed without sudo" {
    unset ACFS_MODULE_INSTALLED_CHECK ACFS_MODULE_INSTALLED_CHECK_RUN_AS
    declare -gA ACFS_MODULE_INSTALLED_CHECK=( ["mod1"]="command -v false-positive-root-tool" )
    declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=( ["mod1"]="root" )
    local original_path="$PATH"

    mkdir -p "$BATS_TEST_TMPDIR/global-bin"
    cat > "$BATS_TEST_TMPDIR/global-bin/bash" <<'EOF'
#!/usr/bin/env bash
exec /bin/bash "$@"
EOF
    chmod +x "$BATS_TEST_TMPDIR/global-bin/bash"

    cat > "$BATS_TEST_TMPDIR/global-bin/false-positive-root-tool" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$BATS_TEST_TMPDIR/global-bin/false-positive-root-tool"
    export PATH="$BATS_TEST_TMPDIR/global-bin"

    run acfs_module_is_installed "mod1"
    export PATH="$original_path"
    assert_failure
}
