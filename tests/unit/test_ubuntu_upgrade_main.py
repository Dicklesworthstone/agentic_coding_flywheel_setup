#!/usr/bin/env python3
"""Actual main()/loader orchestration with host-changing callees replaced.

Defaults to this checkout's complete install.sh. Explicit partial-checkout
ACFS_INSTALLER_MAIN_TEST_SOURCE and ACFS_INSTALLER_LOADER_TEST_SOURCE overrides
must be reported as snapshot tests, never whole-installer execution. No package
manager, reboot, or live release discovery is invoked. Temporary lock files are
real; their directories and all evidence are retained.
"""
from __future__ import annotations
import os
import hashlib
from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
MAIN = Path(os.environ.get('ACFS_INSTALLER_MAIN_TEST_SOURCE', ROOT / 'install.sh'))
LOADER = Path(os.environ.get('ACFS_INSTALLER_LOADER_TEST_SOURCE', ROOT / 'install.sh'))
PHASE = Path(os.environ.get('ACFS_INSTALLER_TEST_SOURCE', ROOT / 'install.sh'))
POLICY = Path(os.environ.get('ACFS_UPGRADE_POLICY_TEST_SOURCE', ROOT / 'scripts/lib/ubuntu_upgrade.sh'))


def definition(text, name):
    for opening, closing in (('{', '}'), ('(', ')')):
        found = re.search(r'^' + re.escape(name) + r'\(\) ' + re.escape(opening) +
                          r'\n.*?^' + re.escape(closing), text, re.M | re.S)
        if found:
            return found[0]
    raise ValueError('Missing actual installer function: ' + name)


def definitions(text, required, optional=()):
    return '\n'.join(definition(text, name) for name in required) + '\n' + '\n'.join(
        definition(text, name) for name in optional if re.search(r'^' + name + r'\(\)', text, re.M))


class MainUpgradeOrderTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = definitions(MAIN.read_text(), ['main'], ['acfs_lock_target_home',
            'acfs_record_continue_outcome', 'acfs_legacy_module_selected',
            'acfs_validate_ubuntu_target', 'acfs_ubuntu_upgrade_requested',
            'acfs_guard_ubuntu_install_checkpoint', 'acfs_load_installation_selection',
            'acfs_checkpoint_jq_ready', 'acfs_install_checkpoint_jq', 'acfs_print_checkpoint_jq_recovery',
            'acfs_apply_saved_installation_selection', 'acfs_preview_installation_selection'])

    def run_main(self, *, overrides=None, arguments=(), extra='', uid=None):
        root = Path(tempfile.mkdtemp(prefix='acfs-main-order-'))
        root.chmod(0o755)
        home = root / 'home'
        home.mkdir(mode=0o700)
        if uid is not None:
            os.chown(home, uid, uid)
        prelude = r'''
set -euo pipefail
exec 3>&1
# install.sh declares these before anything else.
declare -ag ACFS_PHASE_FAILURES=() ACFS_MODULE_FAILURES=()
trace() { printf 'EVENT:%s\n' "$*" >&3; }
log_error() { printf 'ERROR:%s\n' "$*" >&2; }
log_fatal() { log_error "$@"; exit 1; }
log_info() { :; }; log_debug() { :; }; log_detail() { :; }
log_warn() { printf 'WARN:%s\n' "$*" >&2; }
source() {
    if [[ "$1" == /etc/os-release ]]; then
        [[ "$TEST_OS_STATUS" == 0 ]] || return "$TEST_OS_STATUS"
        ID="$TEST_OS"; VERSION_ID=24.04; return 0
    fi
    builtin source "$@"
}
parse_args() { trace parse; }
acfs_require_ref_arg_value() { :; }
normalize_read_only_modes() { :; }
acfs_normalize_verified_installer_cache_configuration() { :; }
fetch_commit_sha() { trace ref; ACFS_COMMIT_SHA_FULL=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; }
print_pinned_ref() { trace pin; }
bootstrap_repo_archive() { trace archive; ACFS_BOOTSTRAP_DIR="$TEST_ROOT/archive"; }
acfs_run_verified_bootstrap_installer() { trace verified_child; return "$TEST_CHILD_STATUS"; }
detect_environment() { trace environment; }
acfs_read_upgrade_checkpoint() {
    trace "checkpoint:$1:$2"
    [[ "$TEST_CHECKPOINT_STATUS" == 0 ]] || return "$TEST_CHECKPOINT_STATUS"
    printf '%s\n' "$TEST_STAGE"
}
acfs_remember_install_lock() { trace install_lock; }
source_generated_installers() { trace generated; }
acfs_apply_legacy_skips() { :; }
acfs_apply_profile() { trace profile; return "$TEST_SELECTION_STATUS"; }
acfs_resolve_selection() { trace selection; ACFS_EFFECTIVE_PLAN=(base.system); return "$TEST_SELECTION_STATUS"; }
acfs_interactive_module_selector() { trace interactive; ACFS_EFFECTIVE_PLAN=(base.system); return "$TEST_SELECTION_STATUS"; }
list_modules() { trace list; }
print_execution_plan() { trace plan; }
print_installer_sources() { trace sources; }
print_summary() { trace summary; }
_state_acquire_lock() { :; }
state_backup_and_remove() { trace mut:reset; }
ensure_root() { trace root; if [[ "$TEST_ROOT_STATUS" != 0 ]]; then exit "$TEST_ROOT_STATUS"; fi; }
validate_target_user() { trace user; if [[ "$TEST_USER_STATUS" != 0 ]]; then exit "$TEST_USER_STATUS"; fi; }
init_target_paths() { trace paths; ACFS_STATE_FILE="${ACFS_STATE_FILE:-$ACFS_HOME/state.json}"; }
ensure_ubuntu() { trace supported_os; }
acfs_require_readable_checkout() { :; }
run_ubuntu_upgrade_phase() {
    trace upgrade
    for argument in "$@"; do trace "upgrade_arg:$argument"; done
    if [[ "$TEST_UPGRADE_EXITS" == true ]]; then trace reboot_requested; exit "$TEST_UPGRADE_STATUS"; fi
    return "$TEST_UPGRADE_STATUS"
}
install_gum_early() {
    if [[ "$DRY_RUN" != true && "$PRINT_MODE" != true ]]; then trace mut:gum; fi
}
print_banner() { trace banner; }
run_autofix_checks() {
    if [[ "$DRY_RUN" != true && "$PRINT_MODE" != true ]]; then trace mut:autofix; fi
}
run_preflight_checks() { trace preflight; return 0; }
acfs_early_sudo_binary_path() { trace unexpected_sudo; return 1; }
acfs_early_system_binary_path() {
    case "$1" in
        curl|jq|git) [[ "$TEST_MISSING_TOOLS" != true ]] || return 1; printf '/usr/bin/%s\n' "$1" ;;
        apt-get) printf 'fixture_apt\n' ;;
        pacman) printf 'fixture_pacman\n' ;;
        *) return 1 ;;
    esac
}
fixture_apt() { trace "mut:apt:$*"; }
fixture_pacman() { trace "mut:pacman:$*"; }
prepare_apt_for_installers() { trace mut:apt-settings; }
ubuntu_wait_for_packages() { :; }
acfs_log_init() { trace logs; }
ensure_base_deps() { trace mut:base; }
run_as_root_shell() { :; }
# These fixtures exercise main ordering, not system/user policy deployment.
# Policy-specific tests below and in test_resume_state_gate replace these
# boundaries with production functions and private filesystem/account fixtures.
acfs_reconcile_saved_sudo_policy() { :; }
acfs_install_agy_policy_runtime() { :; }
acfs_configure_ntm_policy() { :; }
state_ensure_valid() { trace normal_state; }
confirm_resume() { trace normal_install_ready; exit 0; }
'''
        settings = dict(
            TEST_ROOT=str(root), TARGET_HOME=str(home), ACFS_HOME=str(home / '.acfs'),
            TARGET_USER='ubuntu', SCRIPT_DIR=str(root), BOOTSTRAP_ARCHIVE_PATH='',
            YES_MODE='true', DRY_RUN='false', PRINT_MODE='false', PRINT_PLAN_MODE='false',
            LIST_MODULES='false', PIN_REF_MODE='false', RESET_STATE_ONLY='false',
            SKIP_PREFLIGHT='false', SKIP_UBUNTU_UPGRADE='false', ACFS_CLI_PROFILE='',
            ACFS_EXPLICIT_TARGETED_SELECTION='false', TARGET_UBUNTU_VERSION='26.04',
            TARGET_UBUNTU_VERSION_EXPLICIT='false', ACFS_REF='main',
            ACFS_CHECKSUMS_REF='main', ACFS_DISTRO_FAMILY='ubuntu',
            ACFS_REPO_OWNER='fixture', ACFS_REPO_NAME='fixture', YELLOW='', NC='',
            TEST_OS='ubuntu', TEST_OS_STATUS='0', TEST_STAGE='not_started',
            TEST_CHECKPOINT_STATUS='0', TEST_UPGRADE_STATUS='0', TEST_UPGRADE_EXITS='false',
            TEST_SELECTION_STATUS='0', TEST_ROOT_STATUS='0', TEST_USER_STATUS='0',
            TEST_MISSING_TOOLS='false', TEST_CHILD_STATUS='0')
        settings.update(overrides or {})
        if settings['RESET_STATE_ONLY'] == 'true':
            (home / '.acfs').mkdir(mode=0o700)
            (home / '.acfs/state.json').write_text('{"evidence":"keep"}')
        assignments = '\n'.join(f'{key}={shlex.quote(value)}' for key, value in settings.items())
        invocation = 'main ' + ' '.join(map(shlex.quote, arguments))
        script = '\n'.join([prelude, assignments, self.source, extra, invocation])
        path = root / 'test-script.sh'
        path.write_text(script)
        # Linux refuses a single argument over 128 KiB, and main plus a long
        # fixture gets there, so Bash reads the same script from the file. The limit
        # only ends a hang: main starts jq often, and jq 1.6 takes 50 ms each time.
        result = subprocess.run(['/bin/bash', '-p', '-c', f'eval "$(<{shlex.quote(str(path))})"'],
                                text=True, capture_output=True,
                                timeout=60, user=uid, group=uid, start_new_session=True,
                                env={'PATH': '/usr/bin:/bin', 'HOME': str(home)})
        events = [line[6:] for line in result.stdout.splitlines() if line.startswith('EVENT:')]
        return result, events, root

    def assert_no_mutation(self, result, events):
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(any(e.startswith('mut:') for e in events), events)
        self.assertNotIn('normal_install_ready', events)

    def test_upgrade_precedes_all_package_helpers(self):
        result, events, _ = self.run_main(overrides={'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(events.count('upgrade'), 1, events)
        for event in events:
            if event.startswith('mut:'):
                self.assertLess(events.index('upgrade'), events.index(event), events)
        self.assertIn('normal_install_ready', events)

    @unittest.skipUnless(os.geteuid() == 0, 'switches accounts')
    def test_a_checkout_the_target_account_cannot_read_stops_before_any_change(self):
        source = definitions(MAIN.read_text(), [
            'acfs_early_system_binary_path', 'acfs_require_readable_checkout'])
        root = Path(tempfile.mkdtemp(prefix='acfs-checkout-'))
        library = root / 'my acfs/scripts/lib/user.sh'
        library.parent.mkdir(parents=True)
        library.touch()
        for mode, account, code in ((0o755, 'nobody', 0), (0o700, 'nobody', 1),
                                    (0o700, 'not-created-yet', 1), (0o700, 'root', 0)):
            with self.subTest(mode=oct(mode), account=account):
                root.chmod(mode)
                result, events, _ = self.run_main(
                    overrides={'SCRIPT_DIR': str(root / 'my acfs'), 'TARGET_USER': account},
                    extra=source)
                self.assertEqual(result.returncode, code, result.stdout + result.stderr)
                if code:
                    self.assert_no_mutation(result, events)
                    self.assertNotIn('upgrade', events)
                    self.assertIn(rf'cp -rT {root}/my\ acfs /opt/acfs', result.stderr)

    def test_checkpoint_parser_is_acquired_after_approval_and_checked_before_state(self):
        fixture = r'''
acfs_early_system_binary_path() {
    case "$1" in
        jq) [[ -f "$TEST_ROOT/acquired" ]] && printf '/usr/bin/jq\n' ;;
        apt-get) printf 'fixture_apt\n' ;;
        *) return 1 ;;
    esac
}
acfs_early_sudo_binary_path() { printf 'fixture_sudo\n'; }
fixture_sudo() { "$@"; }
fixture_apt() {
    [[ -f "$TEST_ROOT/approved" ]] || return 91
    # The cache probe captures command output. Keep the invocation trace in a
    # separate file so the test can also check that a cache hit skips update.
    printf '%s\n' "$*" >> "$TEST_ROOT/apt-calls"
    if [[ " $* " == *" --no-download "* ]]; then
        if [[ "$TEST_ACQUIRE" == cached_ok ]]; then
            touch "$TEST_ROOT/acquired"
            return 0
        fi
        printf 'required archive is missing\n' >&2
        return 100
    fi
    if [[ " $* " == *" update "* && "$TEST_ACQUIRE" == cached_empty ]]; then
        echo "mirror refresh failed" >&2
        return 42
    fi
    if [[ " $* " == *" install "* ]]; then
        if [[ "$TEST_ACQUIRE" == failed ]]; then echo "package mirror unavailable" >&2; return 42; fi
        [[ "$TEST_ACQUIRE" != ok ]] || touch "$TEST_ROOT/acquired"
    fi
}
confirm_or_exit() { trace approved; touch "$TEST_ROOT/approved"; }
confirm_resume() { return 1; }
state_init() { trace state_init; printf 'approved\n' > "$ACFS_STATE_FILE"; }
ensure_base_deps() { trace base; exit 0; }
'''
        for outcome in ("ok", "failed", "no_binary", "cached_ok", "cached_empty"):
            with self.subTest(outcome=outcome):
                result, events, root = self.run_main(overrides={"TEST_ACQUIRE": outcome}, extra=fixture)
                calls = (root / "apt-calls").read_text().splitlines()
                self.assertIn("--no-download --reinstall install", calls[0])
                self.assertTrue(calls[0].endswith(" jq"))
                expected_calls = {"cached_ok": 1, "cached_empty": 2}.get(outcome, 3)
                self.assertEqual(len(calls), expected_calls, calls)
                if len(calls) > 1:
                    self.assertIn(" update ", calls[1])
                if len(calls) > 2:
                    self.assertIn("--reinstall install", calls[2])
                    self.assertNotIn("--no-download", calls[2])
                self.assertEqual(events.count("approved"), 1, events)
                checkpoint = root / "home/.acfs/state.json"
                if outcome in ("ok", "cached_ok"):
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertLess(events.index("approved"), events.index("normal_state"), events)
                    self.assertEqual(checkpoint.read_text(), "approved\n")
                else:
                    self.assertNotEqual(result.returncode, 0)
                    self.assertFalse(checkpoint.exists())
                    self.assertNotIn("normal_state", events)
                    self.assertNotIn("base", events)
                    self.assertIn("  apt-get update && apt-get install --reinstall jq", result.stderr.splitlines())
                    if outcome == "cached_empty":
                        self.assertIn("required archive is missing", result.stderr)
                    if outcome == "failed":
                        self.assertIn("package mirror unavailable", result.stderr)

    def test_saved_checkpoint_without_either_parser_is_preserved_before_package_changes(self):
        extra = r'''
log_info() { printf '%s\n' "$*" >&2; }
mkdir -p "$ACFS_HOME"
printf '%s\n' '{"evidence":"keep"}' > "$ACFS_HOME/state.json"
state_load_module_selection() { trace unexpected_decode; return 1; }
'''
        for family, repair in (("ubuntu", "apt-get update && apt-get install --reinstall jq"),
                               ("arch", "pacman -Syu jq")):
            with self.subTest(family=family):
                result, events, root = self.run_main(
                    overrides={"TEST_MISSING_TOOLS": "true", "TEST_OS": family, "ACFS_DISTRO_FAMILY": family},
                    extra=extra)
                self.assert_no_mutation(result, events)
                self.assertNotIn("unexpected_decode", events)
                self.assertIn("  " + repair, result.stderr.splitlines())
                self.assertEqual((root / "home/.acfs/state.json").read_text(), '{"evidence":"keep"}\n')

    def test_sudo_asks_before_the_first_check_that_runs_as_root(self):
        # On Omarchy no base package is missing, so nothing had asked for the
        # password, and every install ended at a check that isn't allowed to ask.
        extra = definition(MAIN.read_text(), 'acfs_bootstrap_sudo_preflight') + r'''
acfs_resolve_selection() { ACFS_EFFECTIVE_PLAN=("$TEST_PLAN"); ACFS_GENERATED_SELECTION_READY=true; }
should_run_module() { [[ "$1" == "$TEST_PLAN" ]]; }
confirm_resume() { return 0; }
ensure_base_deps() { trace base; }
acfs_early_sudo_binary_path() { printf 'fixture_sudo\n'; }
acfs_bootstrap_has_terminal() { [[ "$TEST_SUDO" != no-terminal ]]; }
fixture_sudo() {
    [[ "$*" == -v ]] || return 1
    trace password
    [[ "$TEST_SUDO" != wrong ]] || return 1
    TEST_SUDO=remembered
}
run_as_root_shell() { [[ "$TEST_SUDO" == remembered ]]; }
acfs_verify_phase() {
    if acfs_legacy_module_selected base.system; then run_as_root_shell : || return 1; fi
    trace checked
    exit 0
}
'''
        for sudo, plan, status, expected in (
                ('asks', 'base.system', 0, ['base', 'password', 'checked']),
                ('remembered', 'base.system', 0, ['base', 'checked']),
                ('wrong', 'base.system', 1, ['base', 'password']),
                ('no-terminal', 'base.system', 1, ['base']),
                ('no-terminal', 'agents.claude', 0, ['base', 'checked'])):
            with self.subTest(sudo=sudo, plan=plan):
                result, events, _ = self.run_main(
                    overrides={'TEST_SUDO': sudo, 'TEST_PLAN': plan, 'ACFS_DISTRO_FAMILY': 'arch',
                               'TEST_OS': 'arch'},
                    extra=extra, uid=65534 if os.geteuid() == 0 else None)
                self.assertEqual(result.returncode, status, result.stdout + result.stderr)
                self.assertEqual([event for event in events if event in ('base', 'password', 'checked')],
                                 expected, events)
                if sudo == 'no-terminal' and status:
                    self.assertIn('with no terminal it cannot ask for one', result.stderr)

    def test_only_terminal_decisions_report_continuation_outcomes(self):
        # Exercise the actual main branches, replacing package work and the
        # receipt sink. A zero exit on a read-only path cannot complete an attempt.
        extra = r'''
ACFS_INSTALL_ATTEMPT=install-attempt.0123456789
ONLY_MODULES=(base.system)
ONLY_PHASES=()
SUDO=""
confirm_resume() { return "$TEST_RESUME"; }
acfs_verify_phase() { :; }
run_phase() { :; }
acfs_verify_installation() { :; }
run_smoke_test() { :; }
acfs_report_success_if_clean() { :; }
acfs_update_saved_resume_command() { :; }
acfs_install_terminal_exit_status() { return "$TEST_TERMINAL"; }
acfs_record_continue_outcome() { trace "outcome:$1"; }
rm() {
    if [[ "$*" == "-f /etc/update-motd.d/00-acfs-upgrade" ]]; then trace login-message-cleared
    else command rm "$@"; fi
}
'''
        for resume, terminal, preview, status, outcomes in (
                ('0', '0', 'false', 0, ['outcome:completed']),
                ('0', '2', 'false', 2, []),
                ('2', '0', 'false', 0, ['outcome:declined']),
                ('3', '0', 'false', 1, []),
                ('0', '0', 'true', 0, [])):
            with self.subTest(resume=resume, terminal=terminal, preview=preview):
                result, events, _ = self.run_main(overrides={
                    'TEST_RESUME': resume, 'TEST_TERMINAL': terminal, 'PRINT_PLAN_MODE': preview,
                    'TEST_MISSING_TOOLS': 'false'}, extra=extra)
                self.assertEqual(result.returncode, status, result.stderr)
                self.assertEqual([e for e in events if e.startswith('outcome:')], outcomes)
                # Only a clean install ends the login message about it.
                self.assertEqual('login-message-cleared' in events, outcomes == ['outcome:completed'], events)

    def test_targeted_workspace_smoke_gates_completion_on_target_access(self):
        installer = MAIN.read_text()
        extra = '\n'.join([
            'builtin source ' + shlex.quote(str(ROOT / 'scripts/lib/install_helpers.sh')),
            'builtin source ' + shlex.quote(str(ROOT / 'scripts/generated/manifest_index.sh')),
            definitions(installer, [
                'parse_args', 'append_comma_or_space_separated', 'run_smoke_test',
                'acfs_legacy_module_selected', 'acfs_install_run_has_failures',
                'acfs_report_success_if_clean', 'acfs_update_saved_resume_command',
                'acfs_install_terminal_exit_status', 'acfs_stop_if_strict']),
            r'''
ACFS_MANIFEST_INDEX_LOADED=true
ACFS_PHASE_FAILURES=() ACFS_MODULE_FAILURES=()
MODE=safe SUDO="" SKIP_POSTGRES=false SKIP_CLOUD=false SKIP_VAULT=false
confirm_resume() { return 0; }
acfs_verify_phase() { :; }
run_phase() { trace "phase:$1"; }
state_update_smoke_pending() { trace "smoke-state:$1/$2"; }
acfs_verify_installation() { :; }
acfs_summary_emit() { trace "$1"; }
acfs_record_continue_outcome() { trace "outcome:$1"; }
mkdir "$TARGET_HOME/projects"
chmod "$TEST_WORKSPACE_MODE" "$TARGET_HOME/projects"
_smoke_run_as_target() {
    trace "probe:$1"
    # Rebase the real permission test into a directory owned by this unprivileged user.
    [[ "$1" == *'/data/projects'* ]] || return 1
    (cd "$TARGET_HOME" && /bin/bash -c "${1//\/data\/projects/projects}")
}
''',
        ])
        for selector in (('--only', 'base.filesystem'), ('--only-phase', '3')):
            for permissions, status in (('0500', 1), ('0600', 1), ('0700', 0)):
                with self.subTest(selector=selector, permissions=permissions):
                    result, events, _ = self.run_main(
                        arguments=(*selector, '--no-deps'),
                        overrides={'TEST_MISSING_TOOLS': 'false', 'TEST_WORKSPACE_MODE': permissions},
                        extra=extra, uid=65534 if os.geteuid() == 0 else None)
                    self.assertEqual(result.returncode, status, result.stderr)
                    probes = [e for e in events if e.startswith('probe:')]
                    self.assertEqual(len(probes), 1, events)
                    self.assertIn('/data/projects', probes[0])
                    self.assertIn('Agents: not selected', result.stderr)
                    self.assertIn('1/1 critical passed' if status == 0 else '1 critical failed', result.stderr)
                    pending = 'smoke-state:/base.filesystem'
                    saved = 'smoke-state:base.filesystem/' + ('base.filesystem' if status else '')
                    self.assertLess(events.index(pending), events.index('phase:user_setup'))
                    self.assertLess(events.index(probes[0]), events.index(saved))
                    self.assertEqual('success' in events, status == 0, events)
                    self.assertEqual('outcome:completed' in events, status == 0, events)

    def test_smoke_checkpoint_write_errors_block_completion(self):
        installer = MAIN.read_text()
        extra = definitions(installer, [
            'acfs_install_run_has_failures', 'acfs_report_success_if_clean',
            'acfs_update_saved_resume_command', 'acfs_install_terminal_exit_status',
            'acfs_stop_if_strict']) + r'''
ACFS_PHASE_FAILURES=() ACFS_MODULE_FAILURES=()
SKIP_POSTGRES=true SUDO=""
confirm_resume() { return 0; }
acfs_verify_phase() { :; }
acfs_legacy_module_selected() { [[ "$1" == base.filesystem ]]; }
state_update_smoke_pending() {
    if [[ -z "$1" ]]; then trace reserve; [[ "$TEST_FAIL_WRITE" != reserve ]]
    else trace save; [[ "$TEST_FAIL_WRITE" != save ]]; fi
}
run_phase() { trace "phase:$1"; }
acfs_verify_installation() { :; }
run_smoke_test() { trace smoke; }
acfs_summary_emit() { trace "$1"; }
acfs_record_continue_outcome() { trace "outcome:$1"; }
'''
        for failure in ('reserve', 'save'):
            with self.subTest(failure=failure):
                result, events, _ = self.run_main(
                    overrides={'TEST_MISSING_TOOLS': 'false', 'TEST_FAIL_WRITE': failure},
                    extra=extra)
                self.assertNotEqual(result.returncode, 0, result.stderr)
                self.assertIn('reserve', events)
                self.assertEqual('phase:finalize' in events, failure == 'save', events)
                self.assertEqual('smoke' in events, failure == 'save', events)
                self.assertNotIn('success', events)
                self.assertNotIn('outcome:completed', events)

    def test_declined_fresh_install_never_reaches_base_dependencies(self):
        # On Arch, ensure_base_deps' first package install is a full
        # `pacman -Syu`; an interactive user who declines must not get it.
        for family in ('ubuntu', 'arch'):
            with self.subTest(family=family):
                result, events, _ = self.run_main(
                    overrides={'YES_MODE': 'false', 'ACFS_DISTRO_FAMILY': family},
                    extra='confirm_resume() { trace fresh_install; return 1; }\n'
                          'confirm_or_exit() { trace confirm_declined; exit 0; }')
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('confirm_declined', events)
                for event in ('mut:apt-settings', 'mut:gum', 'mut:base'):
                    self.assertNotIn(event, events)

    def test_package_setup_requires_approved_checkpoint(self):
        scenarios = {
            'failed preflight': 'run_preflight_checks() { return 1; }',
            'aborted resume': 'confirm_resume() { return 2; }',
            'failed scope write': 'confirm_resume() { return 0; }\n'
                                  'state_record_module_selection() { return 1; }',
        }
        for scenario, failure in scenarios.items():
            with self.subTest(scenario=scenario):
                result, events, _ = self.run_main(extra=failure)
                self.assertEqual(result.returncode, 0 if scenario == 'aborted resume' else 1,
                                 result.stderr)
                for event in ('mut:apt-settings', 'mut:gum', 'mut:base'):
                    self.assertNotIn(event, events)

    def test_early_gum_install_respects_resolved_cli_selection(self):
        selection = [
            'builtin source ' + shlex.quote(str(ROOT / 'scripts/lib/install_helpers.sh')),
            'builtin source ' + shlex.quote(str(ROOT / 'scripts/generated/manifest_index.sh')),
            'confirm_resume() { return 0; }',
            'ensure_base_deps() { trace mut:base; exit 0; }',
        ]
        for module in ('base.filesystem', 'cli.modern'):
            with self.subTest(module=module):
                result, events, _ = self.run_main(extra='\n'.join([
                    *selection, f'ONLY_MODULES=({module})']))
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('mut:base', events)
                self.assertEqual('mut:gum' in events, module == 'cli.modern')

    def test_explicit_platform_mismatch_stops_before_install_mutations(self):
        # Use the real manifest and selection resolver: SRPS is Ubuntu-only.
        # Its generated family guard deliberately skips it on ordinary Arch
        # installs, but a user's direct request cannot be a successful no-op.
        source_selection = '\n'.join([
            'builtin source ' + shlex.quote(str(ROOT / 'scripts/lib/install_helpers.sh')),
            'builtin source ' + shlex.quote(str(ROOT / 'scripts/generated/manifest_index.sh')),
            'ONLY_MODULES=(stack.srps)',
        ])
        for dependency_mode in ('false', 'true'):
            with self.subTest(no_deps=dependency_mode):
                result, events, _ = self.run_main(
                    overrides={'TEST_OS': 'arch', 'ACFS_DISTRO_FAMILY': 'arch'},
                    extra=source_selection + '\nNO_DEPS=' + dependency_mode)
                self.assert_no_mutation(result, events)
                self.assertIn('stack.srps was explicitly requested but is not supported', result.stderr)
                self.assertIn('Supported families: ubuntu', result.stderr)

    def test_base_dependencies_follow_confirmation(self):
        for resume_status, gate in (('1', 'confirm_accepted'), ('0', 'resume_accepted')):
            with self.subTest(gate=gate):
                result, events, _ = self.run_main(
                    overrides={'YES_MODE': 'false', 'ACFS_DISTRO_FAMILY': 'arch'},
                    extra=f'confirm_resume() {{ trace resume_prompt; '
                          f'[[ {resume_status} == 0 ]] && trace resume_accepted; return {resume_status}; }}\n'
                          'confirm_or_exit() { trace confirm_accepted; }\n'
                          'state_init() { trace state_init; }\n'
                          'ensure_base_deps() { trace mut:base; exit 0; }')
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('mut:base', events)
                self.assertLess(events.index(gate), events.index('mut:apt-settings'), events)
                self.assertLess(events.index('mut:apt-settings'), events.index('mut:gum'), events)
                self.assertLess(events.index('mut:gum'), events.index('mut:base'), events)

    def test_failed_upgrade_never_reaches_package_helpers(self):
        for code in ('1', '2', '17'):
            with self.subTest(code=code):
                result, events, _ = self.run_main(overrides={
                    'TARGET_UBUNTU_VERSION_EXPLICIT': 'true', 'TEST_UPGRADE_STATUS': code})
                self.assert_no_mutation(result, events)

    def test_scheduled_reboot_stops_before_normal_bootstrap(self):
        result, events, _ = self.run_main(overrides={
            'TARGET_UBUNTU_VERSION_EXPLICIT': 'true', 'TEST_UPGRADE_EXITS': 'true'})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('reboot_requested', events)
        self.assertFalse(any(e.startswith('mut:') for e in events), events)

    def test_all_active_and_failed_stages_block_every_mutating_mode(self):
        for stage in ('initializing', 'upgrading', 'awaiting_reboot', 'resumed', 'step_complete', 'error'):
            for mode in ({}, {'SKIP_UBUNTU_UPGRADE': 'true'},
                         {'ACFS_EXPLICIT_TARGETED_SELECTION': 'true'}, {'RESET_STATE_ONLY': 'true'}):
                with self.subTest(stage=stage, mode=mode):
                    result, events, root = self.run_main(overrides={'TEST_STAGE': stage, **mode})
                    self.assert_no_mutation(result, events)
                    self.assertNotIn('install_lock', events)
                    if mode.get('RESET_STATE_ONLY') == 'true':
                        self.assertEqual((root / 'home/.acfs/state.json').read_text(), '{"evidence":"keep"}')

    def test_unreadable_and_unknown_checkpoints_block_mutations(self):
        for changes in ({'TEST_CHECKPOINT_STATUS': '1'}, {'TEST_STAGE': 'unknown'}, {'TEST_STAGE': ''}):
            result, events, _ = self.run_main(overrides=changes)
            self.assert_no_mutation(result, events)

    def test_stale_home_cannot_redirect_install_or_reset_to_another_checkpoint(self):
        paths = definition(MAIN.read_text(), 'init_target_paths') + r'''
acfs_home_for_user() { printf '%s\n' "$HOME"; }
TARGET_HOME="$TEST_ROOT/stale"
ACFS_HOME="$TARGET_HOME/.acfs"
mkdir -p "$ACFS_HOME" "$HOME/.acfs"
printf 'original target evidence\n' > "$HOME/.acfs/state.json"
'''
        for state_override in ('', 'ACFS_STATE_FILE="$TARGET_HOME/custom.json"'):
            for reset in ('true', 'false'):
                with self.subTest(state_override=state_override, reset=reset):
                    result, events, root = self.run_main(
                        overrides={'RESET_STATE_ONLY': reset}, extra=paths + state_override)
                    self.assert_no_mutation(result, events)
                    self.assertIn('conflicts with the resolved target home', result.stderr)
                    self.assertNotIn('install_lock', events)
                    self.assertEqual((root / 'home/.acfs/state.json').read_text(),
                                     'original target evidence\n')

    def test_stale_home_without_a_checkpoint_override_uses_resolved_target(self):
        paths = definition(MAIN.read_text(), 'init_target_paths') + r'''
acfs_home_for_user() { printf '%s\n' "$HOME"; }
TARGET_HOME="$TEST_ROOT/stale"
unset ACFS_HOME ACFS_STATE_FILE
'''
        result, events, _ = self.run_main(extra=paths)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('normal_install_ready', events)

    def test_pre_upgrade_checkpoint_requires_the_actual_resume_path(self):
        for mode in ({}, {'SKIP_UBUNTU_UPGRADE': 'true'}, {'ACFS_EXPLICIT_TARGETED_SELECTION': 'true'},
                     {'RESET_STATE_ONLY': 'true'}):
            result, events, _ = self.run_main(overrides={'TEST_STAGE': 'pre_upgrade_reboot', **mode})
            self.assert_no_mutation(result, events)
        result, events, _ = self.run_main(overrides={
            'TEST_STAGE': 'pre_upgrade_reboot', 'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(events.count('upgrade'), 1)

    def test_explicit_target_is_honored_for_narrow_module_and_phase_requests(self):
        for flag, value in (('--only', 'agents.claude'), ('--only-phase', '6')):
            args = (flag, value, '--target-ubuntu=26.04', '--mode', 'safe', '--skip', 'cloud.vercel')
            result, events, _ = self.run_main(overrides={
                'ACFS_EXPLICIT_TARGETED_SELECTION': 'true', 'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'}, arguments=args)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(events.count('upgrade'), 1)
            self.assertEqual([e[12:] for e in events if e.startswith('upgrade_arg:')], list(args))

    def test_implicit_narrow_repair_skips_upgrade_but_not_checkpoint_gate(self):
        result, events, _ = self.run_main(overrides={'ACFS_EXPLICIT_TARGETED_SELECTION': 'true'})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn('upgrade', events)
        self.assertIn('checkpoint:/var/lib/acfs/state.json:26.04', events)
        self.assertIn('normal_install_ready', events)

    def test_skip_wins_over_explicit_target_but_not_checkpoint_gate(self):
        result, events, _ = self.run_main(overrides={'SKIP_UBUNTU_UPGRADE': 'true', 'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn('upgrade', events)
        self.assertIn('checkpoint:/var/lib/acfs/state.json:26.04', events)

    def test_readonly_modes_do_not_require_healthy_checkpoint_or_start_upgrade(self):
        for flag in ('LIST_MODULES', 'PRINT_PLAN_MODE', 'DRY_RUN', 'PRINT_MODE'):
            with self.subTest(flag=flag):
                result, events, _ = self.run_main(overrides={flag: 'true', 'TEST_CHECKPOINT_STATUS': '1'})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertNotIn('upgrade', events)
                self.assertFalse(any(e.startswith(('mut:', 'checkpoint:')) for e in events), events)
                if flag == 'PRINT_MODE':
                    self.assertIn('sources', events)
                    self.assertNotIn('preflight', events)

    def test_invalid_targets_stop_before_network_or_environment_loading(self):
        for target in ('25.10', '', '24.04.1', '26.10', '$(touch never)', '26.04\n', '026.04'):
            with self.subTest(target=target):
                result, events, _ = self.run_main(overrides={'TARGET_UBUNTU_VERSION': target, 'SCRIPT_DIR': ''})
                self.assert_no_mutation(result, events)
                self.assertEqual(events, ['parse'])

    def test_system_checkpoint_path_cannot_be_redirected_by_environment(self):
        result, events, _ = self.run_main(overrides={'ACFS_RESUME_DIR': '/untrusted', 'ACFS_STATE_FILE': '/untrusted/state', 'TEST_STAGE': 'upgrading'})
        self.assert_no_mutation(result, events)
        self.assertIn('checkpoint:/var/lib/acfs/state.json:26.04', events)

    def test_nonubuntu_does_not_interpret_ubuntu_checkpoints(self):
        extra = r'''
acfs_early_system_binary_path() {
    case "$1" in
        jq) [[ -f "$TEST_ROOT/jq-installed" ]] && printf '/usr/bin/jq\n' ;;
        pacman) printf 'fixture_pacman\n' ;;
        *) return 1 ;;
    esac
}
acfs_early_sudo_binary_path() { printf 'fixture_sudo\n'; }
fixture_sudo() { "$@"; }
# The package lists are old, and the mirrors no longer have what they name.
fixture_pacman() {
    trace "mut:pacman:$*"
    [[ "$1" == -Syu ]] || { printf 'error: failed retrieving file: 404\n' >&2; return 1; }
    touch "$TEST_ROOT/jq-installed"
}
confirm_or_exit() { trace approved; }
'''
        result, events, _ = self.run_main(
            overrides={'TEST_OS': 'arch', 'ACFS_DISTRO_FAMILY': 'arch', 'TEST_CHECKPOINT_STATUS': '1'}, extra=extra)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(any(e.startswith('checkpoint:') for e in events))
        self.assertIn('mut:pacman:-Syu --noconfirm jq', events)
        self.assertLess(events.index('approved'), events.index('mut:pacman:-Syu --noconfirm jq'))

    def test_unreadable_or_empty_os_identity_blocks_before_mutations(self):
        for setting in ({'TEST_OS_STATUS': '1'}, {'TEST_OS': ''}):
            result, events, _ = self.run_main(overrides=setting)
            self.assert_no_mutation(result, events)

    def test_bad_module_selection_never_starts_an_upgrade(self):
        result, events, _ = self.run_main(overrides={'TEST_SELECTION_STATUS': '1'})
        self.assert_no_mutation(result, events)
        self.assertNotIn('upgrade', events)

    def run_empty_selection(self, *, overrides=None, arguments=()):
        installer = MAIN.read_text()
        helpers = (ROOT / 'scripts/lib/install_helpers.sh').read_text()
        actual_selection = '\n'.join([
            'declare -a ONLY_MODULES=() ONLY_PHASES=() SKIP_MODULES=() ACFS_EFFECTIVE_PLAN=()',
            'NO_DEPS=false',
            'ACFS_MANIFEST_INDEX_LOADED=true',
            'builtin source ' + shlex.quote(str(ROOT / 'scripts/generated/manifest_index.sh')),
            definitions(installer, ['parse_args', 'append_comma_or_space_separated']),
            definitions(helpers, ['acfs_normalize_only_phases', 'acfs_resolve_selection']),
            'confirm_resume() { trace normal_install_ready; return 1; }',
            'confirm_or_exit() { trace confirmed; }',
            'state_init() { trace state_init; }',
            'ensure_base_deps() { trace mut:base; exit 0; }',
        ])
        excluded = ','.join(('acfs.workspace', 'acfs.onboard', 'acfs.update',
                             'acfs.nightly', 'acfs.doctor'))
        return self.run_main(overrides=overrides,
            arguments=('--only-phase', '10', '--skip', excluded, *arguments),
            extra=actual_selection)

    def test_empty_real_selection_stops_before_upgrade_packages_or_state(self):
        for upgrade in ('false', 'true'):
            with self.subTest(upgrade=upgrade):
                result, events, root = self.run_empty_selection(
                    overrides={'TARGET_UBUNTU_VERSION_EXPLICIT': upgrade})
                self.assert_no_mutation(result, events)
                self.assertIn('No modules selected', result.stderr)
                self.assertNotIn('upgrade', events)
                self.assertNotIn('normal_state', events)
                self.assertNotIn('state_init', events)
                self.assertFalse((root / 'home/.acfs/state.json').exists())

    def test_empty_real_selection_retains_readonly_inspection(self):
        for flag in ('--list-modules', '--print-plan', '--dry-run', '--print'):
            with self.subTest(flag=flag):
                result, events, root = self.run_empty_selection(arguments=(flag,))
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertFalse(any(e.startswith('mut:') for e in events), events)
                self.assertNotIn('upgrade', events)
                self.assertNotIn('state_init', events)
                self.assertFalse((root / 'home/.acfs/state.json').exists())

    def test_empty_real_selection_retains_explicit_state_reset(self):
        result, events, _ = self.run_empty_selection(
            overrides={'RESET_STATE_ONLY': 'true'}, arguments=('--reset-state',))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual([e for e in events if e.startswith('mut:')], ['mut:reset'])
        self.assertNotIn('upgrade', events)
        self.assertNotIn('state_init', events)
        self.assertNotIn('normal_install_ready', events)

    def test_root_and_user_validation_failures_do_not_run_gum_or_autofix(self):
        for flag in ('TEST_ROOT_STATUS', 'TEST_USER_STATUS'):
            result, events, _ = self.run_main(overrides={flag: '1'})
            self.assert_no_mutation(result, events)
            self.assertNotIn('upgrade', events)

    def test_streamed_parent_still_delegates_only_to_verified_child(self):
        for code in ('0', '17'):
            result, events, _ = self.run_main(overrides={'SCRIPT_DIR': '', 'TEST_CHILD_STATUS': code})
            self.assertEqual(result.returncode, int(code), result.stderr)
            self.assertEqual(events, ['parse', 'ref', 'archive', 'verified_child'])

    def test_completed_checkpoint_allows_normal_upgrade_decision(self):
        for explicit in ('false', 'true'):
            result, events, _ = self.run_main(overrides={
                'TEST_STAGE': 'completed', 'TARGET_UBUNTU_VERSION_EXPLICIT': explicit})
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(events.count('upgrade'), int(explicit == 'true'))

    def test_profile_selection_does_not_become_an_implicit_targeted_repair(self):
        for explicit in ('false', 'true'):
            result, events, _ = self.run_main(overrides={
                'ACFS_CLI_PROFILE': 'minimal', 'TARGET_UBUNTU_VERSION_EXPLICIT': explicit})
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn('profile', events)
            self.assertEqual(events.count('upgrade'), int(explicit == 'true'))

    def test_preflight_skip_does_not_skip_upgrade_or_checkpoint_checks(self):
        result, events, _ = self.run_main(overrides={
            'SKIP_PREFLIGHT': 'true', 'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('upgrade', events)
        self.assertIn('checkpoint:/var/lib/acfs/state.json:26.04', events)
        self.assertNotIn('preflight', events)


class IntegratedUpgradeFlowTests(unittest.TestCase):
    """Connect actual main, phase, loader, graph and jq state reads.

    The shell runs only in isolated temporary directories. OS identity,
    package acquisition, upgrade lock, preflight and release execution remain
    explicit test doubles; no live OS upgrade or whole-installer run is claimed.
    """
    run_main = MainUpgradeOrderTests.run_main
    assert_no_mutation = MainUpgradeOrderTests.assert_no_mutation

    @classmethod
    def setUpClass(cls):
        cls.source = definitions(MAIN.read_text(), ['main'], ['acfs_lock_target_home',
            'acfs_validate_ubuntu_target', 'acfs_ubuntu_upgrade_requested',
            'acfs_guard_ubuntu_install_checkpoint', 'acfs_load_installation_selection',
            'acfs_checkpoint_jq_ready', 'acfs_install_checkpoint_jq', 'acfs_print_checkpoint_jq_recovery',
            'acfs_apply_saved_installation_selection', 'acfs_preview_installation_selection'])
        source = PHASE.read_text()
        cls.phase = definitions(source, ['run_ubuntu_upgrade_phase',
            'release_ubuntu_upgrade_lock_if_acquired', 'restore_previous_acfs_state_file'])
        reader = definition(source, 'acfs_read_upgrade_checkpoint')
        if re.search(r'^acfs_read_upgrade_checkpoint_root\(\)', source, re.M):
            reader += '\n' + definition(source, 'acfs_read_upgrade_checkpoint_root')
        cls.reader = reader.replace('acfs_read_upgrade_checkpoint()', '_fixture_read_checkpoint()', 1)
        cls.loader = definition(LOADER.read_text(), '_source_ubuntu_upgrade_lib')
        cls.policy = definitions(POLICY.read_text(), ['ubuntu_get_version_number', 'ubuntu_version_gte',
            'ubuntu_validate_upgrade_versions', 'ubuntu_get_next_version_hardcoded',
            'ubuntu_calculate_upgrade_path'])

    def integrated(self, *, version='24.04', state=None, options=None, extra='', arguments=(), uid=None):
        setup = r'''
mkdir -p "$TEST_ROOT/recovery" "$TEST_ROOT/policy/scripts/lib"
chmod 700 "$TEST_ROOT/recovery"
ACFS_RESUME_DIR="$TEST_ROOT/recovery"
ACFS_LIB_DIR="$TEST_ROOT/policy/scripts/lib"
ACFS_TRUSTED_INTERNAL_SOURCE_ROOT="$TEST_ROOT/policy"
source() {
    if [[ "$1" == /etc/os-release ]]; then
        ID="$TEST_OS"; VERSION_ID="$TEST_VERSION"; return 0
    fi
    builtin source "$@"
}
acfs_read_upgrade_checkpoint() {
    trace "real_checkpoint:$1:$2"
    case "$1" in
        /var/lib/acfs/state.json|"$ACFS_RESUME_DIR/state.json") ;;
        *) trace unexpected_state_path; return 1 ;;
    esac
    _fixture_read_checkpoint "$ACFS_RESUME_DIR/state.json" "$2"
}
acfs_early_system_binary_path() {
    case "$1" in
        jq|curl|git|stat|mkdir) printf '/usr/bin/%s\n' "$1" ;;
        apt-get) echo fixture_apt ;;
        *) return 1 ;;
    esac
}
ubuntu_get_version_string() { printf '%s\n' "$TEST_VERSION"; }
upgrade_acquire_lock() { trace upgrade_lock; return 0; }
upgrade_release_lock() { trace upgrade_unlock; }
ubuntu_prepare_eol_repositories() { trace eol_prepare; }
ubuntu_preflight_checks() { trace upgrade_preflight; return 0; }
state_update() { trace checkpoint_update; }
state_ensure_valid() { trace state_validate; }
state_load() { [[ -f "$ACFS_STATE_FILE" ]] && cat "$ACFS_STATE_FILE"; }
state_init() { trace state_init; printf '{"schema_version":3}\n' > "$ACFS_STATE_FILE"; }
ubuntu_start_upgrade_sequence() {
    trace "release_target:$UBUNTU_TARGET_VERSION:$UBUNTU_TARGET_VERSION_NUM"
    trace "release_hops:$(ubuntu_calculate_upgrade_path | tr '\n' ',')"
    for arg in "$@"; do trace "release_arg:$arg"; done
    return 0
}
'''
        # Store the real graph definitions in a file read by the actual loader.
        setup += '\ncat > "$ACFS_LIB_DIR/ubuntu_upgrade.sh" <<\'FIXTURE_POLICY\'\n' + self.policy + '\nFIXTURE_POLICY\n'
        if state is not None:
            setup += '\nprintf %s ' + shlex.quote(state) + ' > "$ACFS_RESUME_DIR/state.json"\n'
            setup += 'chmod 600 "$ACFS_RESUME_DIR/state.json"\n'
        return self.run_main(overrides={'TEST_VERSION': version, 'TEST_MISSING_TOOLS': 'false', **(options or {})},
            extra='\n'.join([self.reader, self.phase, self.loader, setup, extra]), arguments=arguments, uid=uid)

    def test_default_preserves_supported_lts_and_continues_install(self):
        for version in ('22.04', '24.04'):
            with self.subTest(version=version):
                result, events, _ = self.integrated(version=version)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('normal_install_ready', events)
                self.assertNotIn('upgrade_lock', events)
                self.assertNotIn('upgrade_preflight', events)
                self.assertFalse(any(e.startswith('release_target:') for e in events), events)

    def test_explicit_old_lts_upgrade_precedes_normal_installs(self):
        for version, hops in (('22.04', '24.04,26.04,'), ('24.04', '26.04,'), ('25.10', '26.04,')):
            with self.subTest(version=version):
                result, events, _ = self.integrated(version=version,
                    options={'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('release_target:26.04:2604', events)
                self.assertIn('release_hops:' + hops, events)
                self.assertFalse(any(e.startswith('mut:') for e in events), events)
                self.assertNotIn('normal_install_ready', events)

    def test_supported_destination_continues_normal_install_without_distribution_changes(self):
        for version, target in (('26.04','26.04'), ('24.04','24.04'), ('26.04','24.04')):
            result, events, _ = self.integrated(version=version, options={
                'TARGET_UBUNTU_VERSION': target, 'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'})
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn('normal_install_ready', events)
            self.assertNotIn('upgrade_lock', events)
            self.assertFalse(any(e.startswith('release_target:') for e in events))

    def test_explicit_narrow_upgrade_keeps_exact_resume_arguments(self):
        args = ('--only', 'lang.bun', '--skip', 'cloud.vercel', '--mode', 'safe', '--ref',
                'a' * 40, '--target-ubuntu=26.04', '--verified-installer-cache', '/cache path')
        result, events, _ = self.integrated(options={'ACFS_EXPLICIT_TARGETED_SELECTION': 'true',
            'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'}, arguments=args)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('release_target:26.04:2604', events)
        self.assertEqual([e[12:] for e in events if e.startswith('release_arg:')][1:], list(args))
        self.assertFalse(any(e.startswith('mut:') for e in events))

    def test_readable_real_active_checkpoint_blocks_skip_and_narrow_repairs(self):
        state = '{"schema_version":3,"ubuntu_upgrade":{"enabled":true,"current_stage":"upgrading","target_version":"26.04"}}'
        for options in ({}, {'SKIP_UBUNTU_UPGRADE':'true'}, {'ACFS_EXPLICIT_TARGETED_SELECTION':'true'}):
            result, events, root = self.integrated(state=state, options=options)
            self.assert_no_mutation(result, events)
            self.assertEqual((root / 'recovery/state.json').read_text(), state)
            self.assertNotIn('install_lock', events)

    def test_malformed_real_checkpoint_blocks_before_any_state_repair(self):
        for state in ('{broken', '{}', 'null', '{"schema_version":999}'):
            result, events, root = self.integrated(state=state)
            self.assert_no_mutation(result, events)
            self.assertEqual((root / 'recovery/state.json').read_text(), state)
            self.assertNotIn('state_validate', events)

    def test_local_archive_cannot_begin_upgrade_or_normal_package_install(self):
        result, events, _ = self.integrated(options={
            'ACFS_LOCAL_ARCHIVE_SOURCE':'true', 'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'})
        self.assert_no_mutation(result, events)
        self.assertNotIn('upgrade_lock', events)

    def test_recovery_state_changed_after_main_guard_is_not_bypassed(self):
        extra = r'''upgrade_acquire_lock() {
    trace upgrade_lock
    printf '%s' '{"schema_version":3,"ubuntu_upgrade":{"enabled":true,"current_stage":"upgrading","target_version":"26.04"}}' > "$ACFS_STATE_FILE"
}'''
        result, events, root = self.integrated(extra=extra,
            options={'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'})
        self.assert_no_mutation(result, events)
        self.assertIn('upgrade_unlock', events)
        self.assertIn('upgrading', (root / 'recovery/state.json').read_text())

    def test_actual_library_source_failure_cannot_be_masked_by_loader_or_main(self):
        result, events, _ = self.integrated(extra='printf "return 17\\n" > "$ACFS_LIB_DIR/ubuntu_upgrade.sh"',
            options={'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'})
        self.assert_no_mutation(result, events)
        self.assertNotIn('upgrade_lock', events)

    def test_release_executor_failure_stops_main_and_preserves_checkpoint(self):
        state = '{"schema_version":3,"ubuntu_upgrade":{"enabled":false,"current_stage":"not_started"}}'
        result, events, root = self.integrated(state=state,
            options={'TARGET_UBUNTU_VERSION_EXPLICIT': 'true'},
            extra='ubuntu_start_upgrade_sequence() { trace release_failed; return 17; }')
        self.assert_no_mutation(result, events)
        self.assertIn('upgrade_unlock', events)
        self.assertEqual((root / 'recovery/state.json').read_text(), state)

    def test_nonubuntu_path_does_not_apply_ubuntu_release_policy(self):
        result, events, _ = self.integrated(options={'TEST_OS':'arch', 'ACFS_DISTRO_FAMILY':'arch'})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('normal_install_ready', events)
        self.assertFalse(any(e.startswith(('real_checkpoint:', 'release_target:')) for e in events))


class PolicyLoadingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.function = definition(LOADER.read_text(), '_source_ubuntu_upgrade_lib')

    def load(self, body='printf "POLICY_LOADED\\n"\nreturn 0\n', *, marker='', mismatch=False, symlink=False, conditional=True):
        root = Path(tempfile.mkdtemp(prefix='acfs-policy-load-'))
        lib = root / 'scripts/lib'
        lib.mkdir(parents=True)
        target = lib / 'ubuntu_upgrade.sh'
        if symlink:
            external = root / 'redirected.sh'
            external.write_text(body)
            target.symlink_to(external)
        else:
            target.write_text(body)
        script = '\n'.join([
            'set -euo pipefail', 'log_error() { printf "%s\\n" "$*" >&2; }',
            'ACFS_LIB_DIR=' + shlex.quote(str(lib)),
            'ACFS_TRUSTED_INTERNAL_SOURCE_ROOT=' + shlex.quote(str(root) if not mismatch else '/different'),
            'export ACFS_UBUNTU_UPGRADE_LOADED=' + shlex.quote(marker), self.function,
            'if _source_ubuntu_upgrade_lib; then echo ACCEPTED; else echo REFUSED; exit 1; fi'
            if conditional else '_source_ubuntu_upgrade_lib; echo ACCEPTED'])
        return subprocess.run(['/bin/bash', '-p', '-c', script], capture_output=True, text=True, timeout=5)

    def test_loads_successful_verified_policy(self):
        result = self.load()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('POLICY_LOADED', result.stdout)

    def test_source_failure_is_not_converted_to_success_in_a_conditional(self):
        for code in (1, 2, 17):
            result = self.load(f'return {code}\n')
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn('ACCEPTED', result.stdout)

    def test_syntax_error_is_refused(self):
        result = self.load('broken() {\n')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('ACCEPTED', result.stdout)

    def test_inherited_markers_neither_skip_loading_nor_hide_failure(self):
        for marker in ('1', 'true', 'forged'):
            result = self.load(marker=marker)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn('POLICY_LOADED', result.stdout)
            self.assertNotEqual(self.load('return 1\n', marker=marker).returncode, 0)

    def test_verified_root_mismatch_cannot_be_overridden_by_marker(self):
        result = self.load(marker='1', mismatch=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('POLICY_LOADED', result.stdout)

    def test_symlinked_policy_is_not_sourced(self):
        result = self.load(symlink=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('POLICY_LOADED', result.stdout)

    def test_nonconditional_source_failure_also_stops(self):
        self.assertNotEqual(self.load('return 1\n', conditional=False).returncode, 0)


class ActualUpgradeArgumentsTests(MainUpgradeOrderTests):
    """Exercise the real CLI parser and main upgrade decision together."""

    def test_reboot_receives_reviewed_selection_instead_of_picker_inputs(self):
        parser = definition(MAIN.read_text(), 'parse_args')
        selector = (ROOT / 'scripts/lib/module_selector.sh').read_text()
        builder = definitions(selector, ['acfs_build_reviewed_upgrade_args', 'acfs_append_selection_args'])
        picker = r'''
acfs_interactive_module_selector() {
    trace interactive
    MODE=safe
    ACFS_SELECTED_PROFILE=''
    ONLY_MODULES=(tools.reviewed)
    ONLY_PHASES=()
    SKIP_MODULES=(tools.unchecked)
    SKIP_TAGS=() SKIP_CATEGORIES=()
    ACFS_MODULES_IN_ORDER=(tools.reviewed tools.unchecked)
    ACFS_EFFECTIVE_PLAN=(tools.reviewed)
    # The manifest index declares these maps in a real run; undeclared, bash
    # reads a module id subscript as arithmetic and aborts.
    declare -gA ACFS_MODULE_TAGS=() ACFS_MODULE_CATEGORY=()
}
'''
        args = ('--target-ubuntu=26.04', '--interactive', '--profile=vibe', '--skip-cloud',
                '--verified-installer-cache', 'cache with spaces', '--resume')
        result, events, _ = self.run_main(
            arguments=args, extra='\n'.join([parser, builder, picker]),
            overrides={'YES_MODE': 'false', 'TEST_UPGRADE_EXITS': 'true'})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('interactive', events)
        self.assertIn('reboot_requested', events)
        self.assertEqual([e.removeprefix('upgrade_arg:') for e in events if e.startswith('upgrade_arg:')],
                         ['--target-ubuntu=26.04', '--verified-installer-cache', 'cache with spaces',
                          '--resume', '--interactive-resume', '--mode', 'safe',
                          '--only', 'tools.reviewed', '--skip', 'tools.unchecked'])

    def test_reviewed_legacy_installs_and_smoke_checks_observe_each_cloud_choice(self):
        installer = definitions(MAIN.read_text(), ['parse_args', 'acfs_legacy_module_selected',
                                                   'install_cloud_db_legacy_cloud', 'run_smoke_test'])
        helpers = (ROOT / 'scripts/lib/install_helpers.sh').read_text()
        edges = r'''
acfs_interactive_module_selector() {
    ACFS_GENERATED_SELECTION_READY=true
    declare -gA ACFS_EFFECTIVE_RUN=([db.postgres18]=1 [tools.vault]=1)
    ACFS_EFFECTIVE_PLAN=(db.postgres18 tools.vault)
    if [[ -n "$TEST_CLOUD" ]]; then
        ACFS_EFFECTIVE_RUN["$TEST_CLOUD"]=1
        ACFS_EFFECTIVE_PLAN+=("$TEST_CLOUD")
    fi
}
confirm_resume() { return 0; }
acfs_legacy_module_is_required() { return 1; }
try_step() { trace "install:$1"; return 1; }
binary_installed() { trace "verify:$1"; }
acfs_postgres_ready() { trace verify:postgres; }
ensure_base_deps() {
    ACFS_BIN_DIR="$TARGET_HOME/.local/bin"
    mkdir -p "$TARGET_HOME/.bun/bin"
    touch "$TARGET_HOME/.bun/bin/bun"
    chmod +x "$TARGET_HOME/.bun/bin/bun"
    install_cloud_db_legacy_cloud
    run_smoke_test
    exit $?
}
'''
        for cloud in ('cloud.supabase', ''):
            with self.subTest(cloud=cloud):
                result, events, _ = self.run_main(
                    arguments=('--interactive', '--skip-cloud', '--skip-postgres', '--skip-vault'),
                    extra='\n'.join([installer, definition(helpers, 'should_run_module'), edges]),
                    overrides={'YES_MODE': 'false', 'TEST_CLOUD': cloud})
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                expected_installs = ['install:Installing supabase'] if cloud else []
                self.assertEqual([e for e in events if e.startswith('install:')], expected_installs)
                expected_probes = ['verify:postgres', 'verify:vault']
                if cloud:
                    expected_probes.append('verify:supabase')
                self.assertEqual([e for e in events if e.startswith('verify:')], expected_probes)

    def test_reviewed_resume_requires_a_terminal_unless_yes_is_explicit(self):
        parser = definition(MAIN.read_text(), 'parse_args')
        for args, unattended in (
                (('--interactive-resume',), False),
                (('--interactive-resume', '--yes'), True),
                (('-y', '--interactive-resume'), True)):
            with self.subTest(args=args):
                result, events, _ = self.run_main(arguments=args, extra=parser,
                                                  overrides={'YES_MODE': 'false'})
                self.assertNotIn('interactive', events)
                if unattended:
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertIn('normal_install_ready', events)
                else:
                    self.assert_no_mutation(result, events)
                    self.assertIn('needs an interactive terminal', result.stderr)

    def test_actual_target_and_skip_argument_orders(self):
        parser = definition(MAIN.read_text(), 'parse_args')
        cases = (((), False), (('--target-ubuntu=26.04',), True),
                 (('--target-ubuntu', '26.04'), True),
                 (('--skip-ubuntu-upgrade', '--target-ubuntu=26.04'), False),
                 (('--target-ubuntu=26.04', '--skip-ubuntu-upgrade'), False))
        for args, requested in cases:
            with self.subTest(args=args):
                result, events, _ = self.run_main(arguments=args, extra=parser)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(events.count('upgrade'), int(requested), events)
                self.assertIn('normal_install_ready', events)
                self.assertIn('checkpoint:/var/lib/acfs/state.json:26.04', events)


class PrivilegedCheckpointReadTests(unittest.TestCase):
    """Real sudo/stat/jq and root-only files in a disposable Linux container.

    The fixture adapter changes only the fixed system path to a fresh retained
    directory. Run as root with passwordless sudo for UID 1000 in that container.
    Never configure sudo or install packages on the test runner's live host.
    """

    @classmethod
    def setUpClass(cls):
        if os.geteuid() != 0 or not Path('/.dockerenv').exists():
            raise RuntimeError('This real-sudo suite requires a disposable Linux container as root')
        cls.source = definitions(MAIN.read_text(), ['acfs_early_system_binary_path',
            'acfs_early_sudo_binary_path', 'acfs_read_upgrade_checkpoint',
            'acfs_read_upgrade_checkpoint_root', 'acfs_ubuntu_upgrade_requested',
            'acfs_guard_ubuntu_install_checkpoint'])

    def read_as_sudo_user(self, stage=None, *, kind='regular', hidden=True, guard=False):
        root = Path(tempfile.mkdtemp(prefix='acfs-sudo-checkpoint-'))
        root.chmod(0o755)
        parent = root / 'state'
        parent.mkdir(mode=0o700 if hidden else 0o755)
        checkpoint = parent / 'state.json'
        if stage is not None:
            body = '{broken' if kind == 'malformed' else (
                '{"schema_version":3,"ubuntu_upgrade":{"enabled":true,"current_stage":"'
                + stage + '","target_version":"26.04"}}')
            checkpoint.write_text(body)
            checkpoint.chmod(0o666 if kind == 'writable' else 0o600)
            if kind == 'hardlink':
                os.link(checkpoint, parent / 'retained-link')
            elif kind == 'symlink':
                checkpoint.rename(parent / 'retained-original')
                checkpoint.symlink_to(parent / 'retained-original')
        before = [(str(p), p.lstat().st_ino, p.lstat().st_mode,
                   hashlib.sha256(p.read_bytes()).hexdigest()) for p in parent.iterdir()]
        script = '\n'.join(['set -euo pipefail',
            'log_error() { printf "%s\\n" "$*" >&2; }; log_info() { :; }',
            'TARGET_UBUNTU_VERSION=26.04; TARGET_UBUNTU_VERSION_EXPLICIT=false',
            self.source.replace('/var/lib/acfs/state.json', str(checkpoint)),
            'acfs_guard_ubuntu_install_checkpoint' if guard else
            'acfs_read_upgrade_checkpoint ' + shlex.quote(str(checkpoint)) + ' 26.04'])
        (root / 'read.sh').write_text(script)
        result = subprocess.run(['/bin/bash', '-p', '-c', script], text=True,
            capture_output=True, timeout=10, user=1000, group=1000,
            env={'PATH':'/usr/bin:/bin', 'HOME':str(root), 'SUDO':'/untrusted/sudo',
                 'ACFS_STATE_FILE':'/untrusted/state', 'ACFS_RESUME_DIR':'/untrusted',
                 'BASH_ENV':'/untrusted/hook'})
        after = [(str(p), p.lstat().st_ino, p.lstat().st_mode,
                  hashlib.sha256(p.read_bytes()).hexdigest()) for p in parent.iterdir()]
        self.assertEqual(before, after, 'Checkpoint evidence changed')
        return result

    def test_nonroot_reads_completed_and_absent_root_only_state(self):
        for hidden in (False, True):
            for stage in ('completed', None):
                with self.subTest(hidden=hidden, stage=stage):
                    result = self.read_as_sudo_user(stage, hidden=hidden)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(result.stdout.strip(), stage or 'not_started')

    def test_active_state_is_read_and_unsafe_state_is_refused(self):
        result = self.read_as_sudo_user('upgrading')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), 'upgrading')
        for kind in ('malformed', 'writable', 'hardlink', 'symlink'):
            with self.subTest(kind=kind):
                result = self.read_as_sudo_user('completed', kind=kind)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_nonroot_normal_install_guard_accepts_terminal_and_blocks_active_state(self):
        for stage, accepted in ((None, True), ('completed', True), ('upgrading', False),
                                ('awaiting_reboot', False), ('pre_upgrade_reboot', False)):
            with self.subTest(stage=stage):
                result = self.read_as_sudo_user(stage, guard=True)
                self.assertEqual(result.returncode == 0, accepted, result.stdout + result.stderr)
        result = self.read_as_sudo_user('completed', kind='malformed', guard=True)
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main(verbosity=2)
