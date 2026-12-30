#!/usr/bin/env bats

# Doctor distro-family behaviour (#384, #385)
#
# Two layers used to disagree with install.sh about the same facts on
# Arch/Omarchy:
#   #384 the safe-mode sudo check tested for Debian's `sudo` group, so a
#        healthy Arch install (which grants through `wheel`) always FAILed.
#   #385 doctor warned about stack.srps, which install.sh skips by design
#        because SRPS's upstream installer is apt-only.
#
# doctor.sh ends in `main "$@"`, so it cannot be sourced directly. The tests
# below strip that final line to load the function definitions alone, and
# assert the file still ends that way so the technique fails loudly rather
# than silently testing nothing.

load '../test_helper'

setup() {
    common_setup
    DOCTOR_SH="$PROJECT_ROOT/scripts/lib/doctor.sh"
    [[ -f "$DOCTOR_SH" ]] || fail "doctor.sh not found at $DOCTOR_SH"
}

teardown() {
    common_teardown
}

# Load doctor.sh's function definitions without executing its entrypoint.
load_doctor_functions() {
    local last_line=""
    last_line="$(tail -n 1 "$DOCTOR_SH")"
    [[ "$last_line" == 'main "$@"' ]] \
        || fail "doctor.sh no longer ends in 'main \"\$@\"' (got: $last_line)"
    # shellcheck disable=SC1090
    source <(sed '$d' "$DOCTOR_SH") >/dev/null 2>&1 || true
}

# ============================================================
# #384 — safe-mode sudo entitlement
# ============================================================

@test "sudo entitlement passes when the sudoers policy lists an entitlement" {
    load_doctor_functions

    local bin_dir="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$bin_dir"
    # `sudo -ln true` exits 0: the user has an entitlement, whatever group
    # the distro grants it through.
    printf '#!/usr/bin/env bash\nexit 0\n' > "$bin_dir/sudo"
    # `id -nG` deliberately reports NEITHER admin group, so a pass here can
    # only come from the behavioural test.
    printf '#!/usr/bin/env bash\necho "someone docker"\n' > "$bin_dir/id"
    chmod +x "$bin_dir/sudo" "$bin_dir/id"

    run _acfs_doctor_has_sudo_entitlement "$bin_dir/sudo" "$bin_dir/id" "$(command -v grep)"
    [ "$status" -eq 0 ]
}

@test "sudo entitlement falls back to wheel membership on Arch" {
    load_doctor_functions

    local bin_dir="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$bin_dir"
    # Listing itself requires authentication, so the behavioural test cannot
    # answer; this is the case that used to FAIL on every Arch install.
    printf '#!/usr/bin/env bash\nexit 1\n' > "$bin_dir/sudo"
    printf '#!/usr/bin/env bash\necho "ericziko wheel docker"\n' > "$bin_dir/id"
    chmod +x "$bin_dir/sudo" "$bin_dir/id"

    run _acfs_doctor_has_sudo_entitlement "$bin_dir/sudo" "$bin_dir/id" "$(command -v grep)"
    [ "$status" -eq 0 ]
}

@test "sudo entitlement still accepts the Debian sudo group" {
    load_doctor_functions

    local bin_dir="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$bin_dir"
    printf '#!/usr/bin/env bash\nexit 1\n' > "$bin_dir/sudo"
    printf '#!/usr/bin/env bash\necho "ubuntu sudo docker"\n' > "$bin_dir/id"
    chmod +x "$bin_dir/sudo" "$bin_dir/id"

    run _acfs_doctor_has_sudo_entitlement "$bin_dir/sudo" "$bin_dir/id" "$(command -v grep)"
    [ "$status" -eq 0 ]
}

@test "sudo entitlement fails when neither the policy nor a group grants it" {
    load_doctor_functions

    local bin_dir="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$bin_dir"
    printf '#!/usr/bin/env bash\nexit 1\n' > "$bin_dir/sudo"
    printf '#!/usr/bin/env bash\necho "nobody docker"\n' > "$bin_dir/id"
    chmod +x "$bin_dir/sudo" "$bin_dir/id"

    run _acfs_doctor_has_sudo_entitlement "$bin_dir/sudo" "$bin_dir/id" "$(command -v grep)"
    [ "$status" -ne 0 ]
}

@test "sudo entitlement fails when sudo is not installed at all" {
    load_doctor_functions

    run _acfs_doctor_has_sudo_entitlement "" "$(command -v id)" "$(command -v grep)"
    [ "$status" -ne 0 ]
}

@test "the remediation hint names the admin group this distro actually uses" {
    load_doctor_functions

    _ACFS_DOCTOR_IS_ARCH_FAMILY=true
    run _acfs_doctor_admin_group_name
    [ "$status" -eq 0 ]
    [ "$output" = "wheel" ]

    _ACFS_DOCTOR_IS_ARCH_FAMILY=false
    run _acfs_doctor_admin_group_name
    [ "$status" -eq 0 ]
    [ "$output" = "sudo" ]
}

# ============================================================
# #385 — manifest-declared distro-family applicability
# ============================================================

@test "the manifest declares stack.srps as ubuntu-only" {
    run grep -E "^    families: \[ubuntu\]$" "$PROJECT_ROOT/acfs.manifest.yaml"
    [ "$status" -eq 0 ]
}

@test "both generated indexes carry the family gate for stack.srps" {
    for generated in scripts/generated/manifest_index.sh scripts/generated/doctor_checks.sh; do
        run grep -F "['stack.srps']=\"ubuntu\"" "$PROJECT_ROOT/$generated"
        [ "$status" -eq 0 ]
    done
}

@test "doctor skips a module the manifest does not apply to this family" {
    load_doctor_functions
    declare -gA ACFS_MODULE_FAMILIES=( ['stack.srps']="ubuntu" )

    ACFS_DISTRO_FAMILY=arch run _acfs_doctor_module_applies_to_family "stack.srps"
    [ "$status" -ne 0 ]

    ACFS_DISTRO_FAMILY=ubuntu run _acfs_doctor_module_applies_to_family "stack.srps"
    [ "$status" -eq 0 ]
}

@test "doctor keeps checking modules with no declared family restriction" {
    load_doctor_functions
    declare -gA ACFS_MODULE_FAMILIES=( ['stack.srps']="ubuntu" )

    ACFS_DISTRO_FAMILY=arch run _acfs_doctor_module_applies_to_family "stack.cass"
    [ "$status" -eq 0 ]
}

@test "doctor checks every module when no family map was generated" {
    load_doctor_functions
    unset ACFS_MODULE_FAMILIES

    ACFS_DISTRO_FAMILY=arch run _acfs_doctor_module_applies_to_family "stack.srps"
    [ "$status" -eq 0 ]
}

@test "a full doctor run reports SKIP for stack.srps on arch and checks it on ubuntu" {
    if [[ -z "${ACFS_RUN_DOCTOR_TESTS:-}" ]]; then
        skip "Doctor tests disabled (set ACFS_RUN_DOCTOR_TESTS=1 to enable)"
    fi
    command -v jq &>/dev/null || skip "jq not available"

    local arch_status ubuntu_status
    arch_status="$(ACFS_DISTRO_FAMILY=arch NO_CACHE=true bash "$DOCTOR_SH" --json 2>/dev/null \
        | jq -r '[.checks[]? | select(.id | startswith("stack.srps")) | .status] | unique | join(",")')"
    [ "$arch_status" = "skip" ]

    ubuntu_status="$(ACFS_DISTRO_FAMILY=ubuntu NO_CACHE=true bash "$DOCTOR_SH" --json 2>/dev/null \
        | jq -r '[.checks[]? | select(.id | startswith("stack.srps")) | .status] | unique | join(",")')"
    [ -n "$ubuntu_status" ]
    [ "$ubuntu_status" != "skip" ]
}

@test "install.sh gates stack.srps on the manifest, not a hardcoded family" {
    # The two layers drifted apart in #385. Installing through the manifest's
    # own installer leaves only one of them.
    run grep -i 'srps' "$PROJECT_ROOT/install.sh"
    [[ "$output" == *'acfs_run_manifest_module "stack.srps"'* ]]
    [[ "$output" != *"ACFS_DISTRO_FAMILY"* && "$output" != *"verified_upstream"* ]]

    run bash -c "sed -n '/^acfs_run_manifest_module() {/,/^}/p' '$PROJECT_ROOT/install.sh' | grep -F 'acfs_module_supports_family \"\$module_id\"'"
    [ "$status" -eq 0 ]
}

@test "install.sh has its own step for every module, since Arch uses no other" {
    local module missing=""
    # shellcheck source=/dev/null
    source "$PROJECT_ROOT/scripts/generated/manifest_index.sh"
    [ "${#ACFS_MODULES_IN_ORDER[@]}" -gt 70 ]
    for module in "${ACFS_MODULES_IN_ORDER[@]}"; do
        # The cloud CLIs share one loop: acfs_legacy_module_selected "cloud.$cli".
        [[ "$module" == cloud.* ]] && module='cloud.$cli'
        grep -qF -e "acfs_legacy_module_selected \"$module\"" \
            -e "acfs_run_manifest_module \"$module\"" \
            -e "should_run_module \"$module\"" "$PROJECT_ROOT/install.sh" || missing+=" $module"
    done
    [ -z "$missing" ] || { echo "no step for:$missing"; false; }
}

@test "acfs_module_supports_family reads the generated family map" {
    source_lib "install_helpers"
    declare -gA ACFS_MODULE_FAMILIES=( ['stack.srps']="ubuntu" )

    run acfs_module_supports_family "stack.srps" "ubuntu"
    [ "$status" -eq 0 ]

    run acfs_module_supports_family "stack.srps" "arch"
    [ "$status" -ne 0 ]

    # A module with no entry applies everywhere.
    run acfs_module_supports_family "stack.cass" "arch"
    [ "$status" -eq 0 ]

    # A multi-family declaration matches any listed family.
    ACFS_MODULE_FAMILIES['stack.demo']="ubuntu arch"
    run acfs_module_supports_family "stack.demo" "arch"
    [ "$status" -eq 0 ]
}

@test "acfs_module_supports_family does not invent a restriction without a map" {
    source_lib "install_helpers"
    unset ACFS_MODULE_FAMILIES

    run acfs_module_supports_family "stack.srps" "arch"
    [ "$status" -eq 0 ]
}

# ============================================================
# #477 — core-tool fix hints follow the distro family
# ============================================================

# Run check_core_tools with every check stubbed out and print one
# "<check id>|<fix hint>" line per tool it checks.
core_tool_hints() {
    load_doctor_functions
    section() { :; }
    blank_line() { :; }
    check_bun_global_bin_dir() { :; }
    check_cosign_version() { :; }
    fix_for_module() { printf 'module:%s' "$1"; }
    check_command() { printf '%s|%s\n' "$1" "$4"; }
    _ACFS_DOCTOR_IS_ARCH_FAMILY="$1"
    check_core_tools
}

@test "core-tool fix hints use pacman package names on Arch (#477)" {
    local hints=""
    hints="$(core_tool_hints true)"

    [[ "$hints" == *$'tool.gh|sudo pacman -S --needed github-cli\n'* ]]
    [[ "$hints" == *$'tool.git_lfs|sudo pacman -S --needed git-lfs\n'* ]]
    [[ "$hints" == *$'tool.rsync|sudo pacman -S --needed rsync\n'* ]]
    [[ "$hints" == *$'tool.strace|sudo pacman -S --needed strace\n'* ]]
    [[ "$hints" == *$'tool.lsof|sudo pacman -S --needed lsof\n'* ]]
    [[ "$hints" == *$'tool.zstd|sudo pacman -S --needed zstd\n'* ]]
    [[ "$hints" == *$'tool.dig|sudo pacman -S --needed bind\n'* ]]
    [[ "$hints" == *$'tool.nc|sudo pacman -S --needed openbsd-netcat\n'* ]]

    # No core-tool hint may tell an Arch user to run apt.
    run grep -E 'apt(-get)? ' <<<"$hints"
    [ "$status" -eq 1 ]
}

@test "core-tool fix hints keep Debian package names on Ubuntu (#477)" {
    local hints=""
    hints="$(core_tool_hints false)"

    [[ "$hints" == *$'tool.gh|sudo apt install gh\n'* ]]
    [[ "$hints" == *$'tool.git_lfs|sudo apt install git-lfs\n'* ]]
    [[ "$hints" == *$'tool.dig|sudo apt install dnsutils\n'* ]]
    [[ "$hints" == *$'tool.nc|sudo apt install netcat-openbsd\n'* ]]

    run grep -F 'pacman' <<<"$hints"
    [ "$status" -eq 1 ]
}

# The SSH server and Tailscale hints printed apt commands (or a reinstall that
# the apt-only network.tailscale module now refuses) on Arch.
network_hints() {
    load_doctor_functions
    fix_for_module() { printf 'module:%s' "$1"; }
    _ACFS_DOCTOR_IS_ARCH_FAMILY="$1"
    printf 'install|%s\n' "$(doctor_ssh_server_install_hint)"
    printf 'start|%s\n' "$(doctor_ssh_server_start_hint)"
    printf 'tailscale|%s\n' "$(doctor_tailscale_install_hint)"
}

@test "SSH server and Tailscale hints use pacman and Arch unit names on Arch (#477)" {
    local hints=""
    hints="$(network_hints true)"

    [[ "$hints" == *$'install|sudo pacman -S --needed openssh && sudo systemctl enable --now sshd\n'* ]]
    [[ "$hints" == *$'start|sudo systemctl enable --now sshd\n'* ]]
    [[ "$hints" == *'tailscale|sudo pacman -S --needed tailscale && sudo systemctl enable --now tailscaled'* ]]

    run grep -E 'apt(-get)? |module:' <<<"$hints"
    [ "$status" -eq 1 ]
}

@test "SSH server and Tailscale hints keep the Debian commands on Ubuntu (#477)" {
    local hints=""
    hints="$(network_hints false)"

    [[ "$hints" == *$'install|sudo apt-get -o DPkg::Lock::Timeout=120 install -y openssh-server && sudo systemctl enable --now ssh\n'* ]]
    [[ "$hints" == *$'start|sudo systemctl enable --now ssh\n'* ]]
    [[ "$hints" == *'tailscale|module:network.tailscale'* ]]

    run grep -F 'pacman' <<<"$hints"
    [ "$status" -eq 1 ]
}

@test "check_cloud prints its SSH server and Tailscale hints through the distro-aware helpers (#477)" {
    local body="" tailscale_body=""
    body="$(sed -n '/^check_cloud() {$/,/^}$/p' "$DOCTOR_SH")"
    [[ -n "$body" ]] || fail "check_cloud not found"
    tailscale_body="$(sed -n '/^check_tailscale() {$/,/^}$/p' "$DOCTOR_SH")"
    [[ -n "$tailscale_body" ]] || fail "check_tailscale not found"

    [[ "$body" == *'    check_tailscale'* ]]
    [[ "$tailscale_body" == *'"Install: $(doctor_tailscale_install_hint)"'* ]]
    [[ "$body" == *'"$(doctor_ssh_server_start_hint)"'* ]]
    [[ "$body" == *'"$(doctor_ssh_server_install_hint)"'* ]]
    run grep -E 'apt-get|enable --now ssh"' <<<"$body"
    [ "$status" -eq 1 ]
}
