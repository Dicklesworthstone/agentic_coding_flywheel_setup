"""Exercise real updater/verification functions with inert downloaded scripts.

Network acquisition and installed-tool discovery are fixtures. Pin-classification
tests stub binary snapshots; rollback tests use real snapshots and filesystem
restoration. SHA256 verification, metadata recovery, shell execution, background
status propagation, retry dispatch and final summaries run the repository code.
No system packages, real agent installations or external services are touched.
"""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import signal
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]

COMMON = r'''
source "$UPDATE_TEST_LIBRARY"
source "$REPO_ROOT/scripts/lib/security.sh"
DRY_RUN=false
FORCE_MODE=false
VERBOSE="${TEST_VERBOSE:-false}"
QUIET="${TEST_QUIET:-true}"
ABORT_ON_FAILURE=false
UPDATE_LOG_FILE="$TEST_ROOT/update.log"
RED='' GREEN='' YELLOW='' CYAN='' BOLD='' DIM='' NC=''
SUCCESS_COUNT=0 SKIP_COUNT=0 FAIL_COUNT=0
UPDATE_SECURITY_READY=true
ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
ACFS_UPDATE_RETRY_MAX_ATTEMPTS=3
PIN="$TEST_PIN"
KNOWN_INSTALLERS[claude]="https://fixture.invalid/TLS/installer.sh"
update_require_security() { return 0; }
get_checksum() { printf '%s\n' "$PIN"; }
update_tool_hold_details() { return 1; }
update_tool_rollback_backoff_details() { return 1; }
update_is_linux_arm64() { return 1; }
update_snapshot_tool_binary() { printf 'snapshot\n' >> "$TEST_ROOT/events"; }
update_verify_tool_or_rollback() { printf 'smoke\n' >> "$TEST_ROOT/events"; }
update_create_target_readable_temp_file() { mktemp "$TEST_ROOT/stage.XXXXXX"; }
update_run_in_target_context() { shift; "$@"; }
# Preserve temporary fixture files for inspection after each run.
rm() { :; }
acfs_download_to_file() {
    printf 'download\n' >> "$TEST_ROOT/events"
    if [[ "${TEST_NETWORK_FAIL:-false}" == true ]]; then
        printf 'curl: (7) Connection refused\n' >&2
        return 7
    fi
    if [[ "$1" == *'/new.sh' ]]; then
        cat "$TEST_ROOT/new-installer.sh" > "$2"
    else
        cat "$TEST_ROOT/installer.sh" > "$2"
    fi
}
acfs_refresh_loaded_checksums_from_remote() {
    printf 'refresh\n' >> "$TEST_ROOT/events"
    case "${TEST_REFRESH:-same}" in
        same) return 0 ;;
        fail) return 1 ;;
        accept) PIN="$TEST_ACTUAL" ;;
        new-url) PIN="$TEST_NEW_ACTUAL"; KNOWN_INSTALLERS[claude]="https://fixture.invalid/new.sh" ;;
        wrong-new-pin) PIN=$(printf '%064d' 2) ;;
    esac
}
result() {
    printf 'COUNTS=%s,%s,%s,%s\n' "$SUCCESS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT" "${#UPDATE_PIN_FAILURES[@]}"
}
'''


class PinFailureTests(unittest.TestCase):
    def setUp(self):
        self.base = Path(tempfile.mkdtemp(prefix="acfs-pin-test-"))
        self.script = b'#!/bin/bash\nprintf "execute\\n" >> "$TEST_ROOT/events"\nexit "${TEST_INSTALLER_EXIT:-0}"\n'
        self.new_script = self.script + b'# refreshed entrypoint\n'
        (self.base / "installer.sh").write_bytes(self.script)
        (self.base / "new-installer.sh").write_bytes(self.new_script)
        self.actual = hashlib.sha256(self.script).hexdigest()
        self.env = {
            "PATH": "/usr/bin:/bin", "HOME": str(self.base),
            "TARGET_HOME": str(self.base), "TEST_ROOT": str(self.base),
            "REPO_ROOT": str(ROOT), "TMPDIR": str(self.base),
            "UPDATE_TEST_LIBRARY": os.environ.get("ACFS_UPDATE_TEST_LIBRARY", str(ROOT / "scripts/lib/update.sh")),
            "NO_COLOR": "1", "ACFS_INTERACTIVE": "false",
            "TEST_ACTUAL": self.actual, "TEST_PIN": "1" * 64,
            "TEST_NEW_ACTUAL": hashlib.sha256(self.new_script).hexdigest(),
        }

    def shell(self, body, *, code=0, **env):
        result = subprocess.run(["/bin/bash", "--noprofile", "--norc", "-c", COMMON + body],
                                env=self.env | env, text=True, capture_output=True, timeout=25)
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def events(self):
        path = self.base / "events"
        return path.read_text().splitlines() if path.exists() else []

    def test_valid_pin_returns_exact_downloaded_bytes(self):
        self.shell('verify_checksum "${KNOWN_INSTALLERS[claude]}" "$PIN" claude > "$TEST_ROOT/verified"',
                   TEST_PIN=self.actual)
        self.assertEqual((self.base / "verified").read_bytes(), self.script)
        self.assertEqual(self.events(), ["download"])

    def test_identical_refreshed_pin_is_not_downloaded_twice(self):
        output = self.shell('rc=0; verify_checksum "${KNOWN_INSTALLERS[claude]}" "$PIN" claude > "$TEST_ROOT/verified" || rc=$?; '
                            'printf "RC=%s REASON=%s\\n" "$rc" "$ACFS_LAST_MODULE_FAILURE_REASON"')
        self.assertIn("RC=1 REASON=checksum", output)
        self.assertEqual(self.events(), ["download", "refresh"])
        self.assertEqual((self.base / "verified").read_bytes(), b"")

    def test_new_pin_can_accept_original_bytes_without_a_second_download(self):
        self.shell('verify_checksum "${KNOWN_INSTALLERS[claude]}" "$PIN" claude > "$TEST_ROOT/verified"',
                   TEST_REFRESH="accept")
        self.assertEqual(self.events(), ["download", "refresh"])
        self.assertEqual((self.base / "verified").read_bytes(), self.script)

    def test_changed_url_uses_new_contract_and_verifies_exact_bytes(self):
        self.shell('verify_checksum "${KNOWN_INSTALLERS[claude]}" "$PIN" claude > "$TEST_ROOT/verified"',
                   TEST_REFRESH="new-url")
        self.assertEqual(self.events(), ["download", "refresh", "download"])
        self.assertEqual((self.base / "verified").read_bytes(), self.new_script)

    def test_changed_but_still_wrong_pin_remains_fail_closed(self):
        self.shell('verify_checksum "${KNOWN_INSTALLERS[claude]}" "$PIN" claude > "$TEST_ROOT/verified"',
                   code=1, TEST_REFRESH="wrong-new-pin")
        self.assertEqual(self.events(), ["download", "refresh", "download"])
        self.assertEqual((self.base / "verified").read_bytes(), b"")

    def test_failed_metadata_refresh_never_executes_or_retries(self):
        self.shell('update_run_verified_installer claude latest', code=95, TEST_REFRESH="fail")
        self.assertEqual(self.events(), ["download", "refresh"])

    def test_missing_and_invalid_pins_fail_before_download_or_snapshot(self):
        for pin in ("", "not-a-hash", "0" * 63, "f" * 65, " "+self.actual):
            with self.subTest(pin=pin):
                output = self.shell('update_run_verified_installer claude latest', code=95, TEST_PIN=pin)
                self.assertIn("checksums.yaml", output)
        self.assertEqual(self.events(), [])

    def test_verified_script_executes_then_runs_smoke_check(self):
        self.shell('update_run_verified_installer claude latest', TEST_PIN=self.actual)
        self.assertEqual(self.events(), ["download", "snapshot", "execute", "smoke"])

    def test_installer_exit_95_cannot_impersonate_a_pin_refusal(self):
        self.shell('update_run_verified_installer claude latest', code=1,
                   TEST_PIN=self.actual, TEST_INSTALLER_EXIT="95")
        self.assertEqual(self.events(), ["download", "snapshot", "execute"])

    def test_prior_checksum_reason_cannot_classify_a_network_failure(self):
        output = self.shell('ACFS_LAST_MODULE_FAILURE_REASON=checksum; rc=0; '
                            'update_run_verified_installer claude latest || rc=$?; '
                            'printf "RC=%s REASON=%s\\n" "$rc" "$ACFS_LAST_MODULE_FAILURE_REASON"',
                            TEST_NETWORK_FAIL="true")
        self.assertIn("RC=1 REASON=network", output)
        self.assertEqual(self.events(), ["download"])

    def test_run_cmd_tracks_pin_failure_across_console_and_pipeline_modes(self):
        for quiet, verbose in (("true", "true"), ("false", "true"), ("true", "false"), ("false", "false")):
            with self.subTest(quiet=quiet, verbose=verbose):
                output = self.shell('run_cmd "fixture tool" update_run_verified_installer claude latest; result; print_summary',
                                    TEST_QUIET=quiet, TEST_VERBOSE=verbose)
                self.assertIn("COUNTS=0,0,1,1", output)
                self.assertIn("CHECKSUM BLOCKED: 1 update(s)", output)
                self.assertNotIn("All updates completed successfully!", output)
        self.assertEqual(self.events().count("download"), 4)
        self.assertNotIn("snapshot", self.events())

    def test_unrelated_exit_95_is_an_ordinary_failure(self):
        output = self.shell('run_cmd "ordinary command" /bin/bash -c "exit 95"; result; print_summary')
        self.assertIn("COUNTS=0,0,1,0", output)
        self.assertNotIn("CHECKSUM BLOCKED", output)

    def test_failed_update_names_githubs_exhausted_hourly_limit(self):
        limit = '{"resources":{"core":{"limit":60,"remaining":%d,"reset":1798360083}}}'
        explain = ('TZ=UTC; export TZ; update_curl() { printf "asked\\n" >> "$TEST_ROOT/events"; '
                   'printf "%s\\n" "$TEST_LIMIT"; return "${TEST_CURL_EXIT:-0}"; }; '
                   'FAIL_COUNT="$TEST_FAILED"; update_explain_github_limit; echo END')
        output = self.shell(explain, TEST_FAILED="5", TEST_LIMIT=limit % 0)
        self.assertIn("GitHub's hourly limit", output)
        self.assertIn("Run acfs-update again after 08:28 UTC.", output)
        for case in ({"TEST_FAILED": "5", "TEST_LIMIT": limit % 12},
                     {"TEST_FAILED": "5", "TEST_LIMIT": "<html>busy</html>"},
                     {"TEST_FAILED": "5", "TEST_LIMIT": "", "TEST_CURL_EXIT": "28"}):
            with self.subTest(case=case):
                self.assertEqual(self.shell(explain, **case), "END\n")
        self.assertEqual(self.events(), ["asked"] * 4)
        # A run without failures doesn't ask at all.
        self.assertEqual(self.shell(explain, TEST_FAILED="0", TEST_LIMIT=limit % 0), "END\n")
        self.assertEqual(self.events(), ["asked"] * 4)

    def test_capture_retry_does_not_treat_pin_url_as_transient(self):
        self.shell('update_run_command_capture_with_retry "fixture" update_run_verified_installer claude latest', code=95)
        self.assertEqual(self.events(), ["download", "refresh"])

    def test_capture_retry_still_recovers_real_transient_network_failure(self):
        output = self.shell(r'''
            failures=0
            acfs_download_to_file() {
                printf 'download\n' >> "$TEST_ROOT/events"
                failures=$((failures + 1))
                if [[ $failures -lt 3 ]]; then printf 'curl: (7) Connection refused\n' >&2; return 7; fi
                cat "$TEST_ROOT/installer.sh" > "$2"
            }
            update_run_command_capture_with_retry "fixture" update_run_verified_installer claude latest
        ''', TEST_PIN=self.actual)
        self.assertEqual(self.events(), ["download", "download", "download", "snapshot", "execute", "smoke"])

    def test_existing_binary_does_not_turn_pin_refusal_into_a_skip(self):
        output = self.shell(r'''
            update_binary_path() { printf '%s\n' /bin/true; }
            get_version() { printf '1.0.0\n'; }
            rc=0
            update_run_verified_installer_or_existing_on_transient fixture claude claude claude latest || rc=$?
            printf 'RC=%s\n' "$rc"
            result
        ''')
        self.assertIn("RC=95", output)
        self.assertIn("COUNTS=0,0,1,1", output)
        self.assertEqual(self.events(), ["download", "refresh"])

    def test_target_tmpdir_wrapper_preserves_pin_classification(self):
        output = self.shell(r'''
            update_prepare_target_installer_tmpdir() { printf '%s\n' "$TEST_ROOT"; }
            update_binary_path() { printf '%s\n' /bin/true; }
            get_version() { printf '1.0.0\n'; }
            rc=0
            update_run_verified_installer_with_target_tmpdir_or_existing_on_transient fixture claude claude claude latest || rc=$?
            printf 'RC=%s\n' "$rc"
            result
        ''')
        self.assertIn("RC=95", output)
        self.assertIn("COUNTS=0,0,1,1", output)
        self.assertEqual(self.events(), ["download", "refresh"])

    def agent_body(self):
        return r'''
            UPDATE_AGENTS=true
            update_binary_path() { [[ "$1" == claude ]] && printf '%s\n' /bin/true; }
            update_binary_exists() { return 1; }
            capture_version_before() { return 0; }
            capture_version_after() { return 1; }
            update_install_agy_locked_launchers() { return 0; }
            update_agents
            printf 'FAILURES=%s PINS=%s\n' "$FAIL_COUNT" "${#UPDATE_PIN_FAILURES[@]}"
            print_summary
        '''

    def test_real_claude_update_path_never_reinstalls_a_refused_pin(self):
        for quiet, verbose in (("true", "false"), ("false", "false"), ("true", "true"), ("false", "true")):
            with self.subTest(quiet=quiet, verbose=verbose):
                output = self.shell(self.agent_body(), TEST_QUIET=quiet, TEST_VERBOSE=verbose)
                self.assertIn("FAILURES=1 PINS=1", output)
                self.assertIn("CHECKSUM BLOCKED", output)
                self.assertNotIn("Claude Code (reinstall)", output)
        self.assertEqual(self.events().count("download"), 4)
        self.assertEqual(self.events().count("refresh"), 4)
        self.assertNotIn("execute", self.events())

    def test_non_pin_claude_error_retains_existing_reinstall_fallback(self):
        output = self.shell(self.agent_body(), TEST_PIN=self.actual, TEST_INSTALLER_EXIT="7")
        self.assertIn("FAILURES=1 PINS=0", output)
        self.assertEqual(self.events().count("execute"), 2)
        self.assertNotIn("CHECKSUM BLOCKED", output)

    def test_success_after_refreshed_metadata_is_not_counted_as_pin_failure(self):
        output = self.shell('run_cmd "fixture" update_run_verified_installer claude latest; result; print_summary',
                            TEST_REFRESH="accept")
        self.assertIn("COUNTS=1,0,0,0", output)
        self.assertNotIn("CHECKSUM BLOCKED", output)

    def test_dry_run_makes_no_downloads_or_pin_claims(self):
        output = self.shell('DRY_RUN=true; run_cmd "fixture" update_run_verified_installer claude latest; '
                            'run_cmd_claude_update; printf "PINS=%s\\n" "${#UPDATE_PIN_FAILURES[@]}"')
        self.assertIn("PINS=0", output)
        self.assertEqual(self.events(), [])

    def test_hold_and_backoff_short_circuit_before_metadata_or_network(self):
        for function, status in (("update_tool_hold_details", 93), ("update_tool_rollback_backoff_details", 94)):
            with self.subTest(function=function):
                self.shell(function + '() { return 0; }; update_run_verified_installer claude latest', code=status)
        self.assertEqual(self.events(), [])

    def test_summary_names_distinct_pin_failures_in_quiet_mode_and_log(self):
        output = self.shell('update_finish_cmd_pin_failure "Claude Code"; update_finish_cmd_pin_failure "Grok CLI"; '
                            'update_finish_cmd_pin_failure "Claude Code"; result; print_summary')
        self.assertIn("COUNTS=0,0,2,2", output)
        self.assertIn("CHECKSUM BLOCKED: 2 update(s)", output)
        self.assertIn("checksums.yaml", output)
        log = (self.base / "update.log").read_text()
        self.assertIn("CHECKSUM BLOCKED: Claude Code", log)
        self.assertIn("CHECKSUM BLOCKED: Grok CLI", log)

    def test_abort_on_failure_reports_pin_reason_before_exiting(self):
        output = self.shell('ABORT_ON_FAILURE=true; run_cmd fixture update_run_verified_installer claude latest; '
                            'printf "UNREACHABLE\\n"', code=1)
        self.assertIn("CHECKSUM BLOCKED", output)
        self.assertIn("checksums.yaml", output)
        self.assertNotIn("UNREACHABLE", output)
        self.assertNotIn("execute", self.events())

    def test_healthy_tool_does_not_clear_prior_pin_failures(self):
        output = self.shell('update_finish_cmd_pin_failure "Claude Code"; run_cmd healthy /bin/true; result; print_summary')
        self.assertIn("COUNTS=1,0,1,1", output)
        self.assertIn("CHECKSUM BLOCKED: 1 update(s)", output)
        self.assertIn("Partial failure", output)


ROLLBACK_COMMON = r'''
source "$UPDATE_TEST_LIBRARY"
source "$REPO_ROOT/scripts/lib/security.sh"
DRY_RUN=false FORCE_MODE=false ABORT_ON_FAILURE=false
VERBOSE="${TEST_VERBOSE:-false}" QUIET="${TEST_QUIET:-true}"
UPDATE_LOG_FILE="$TEST_ROOT/update.log"
RED='' GREEN='' YELLOW='' CYAN='' BOLD='' DIM='' NC=''
SUCCESS_COUNT=0 SKIP_COUNT=0 FAIL_COUNT=0
UPDATE_SECURITY_READY=true
UPDATE_SMOKE_TIMEOUT=2
ACFS_UPDATE_RETRY_SLEEP_SECONDS=0
ACFS_UPDATE_RETRY_MAX_ATTEMPTS=3
KNOWN_INSTALLERS["$TEST_TOOL"]='https://fixture.invalid/installer.sh'
update_require_security() { return 0; }
get_checksum() { printf '%s\n' "$TEST_PIN"; }
update_tool_hold_details() { return 1; }
update_tool_latest_release_tag() { printf '%s\n' 'v2.0.0'; }
update_tool_binary_path() {
    [[ -x "$TEST_ROOT/bin/fixturetool" && ! -d "$TEST_ROOT/bin/fixturetool" ]] || return 1
    printf '%s\n' "$TEST_ROOT/bin/fixturetool"
}
update_binary_path() { update_tool_binary_path "$@"; }
update_create_target_readable_temp_file() { mktemp "$TEST_ROOT/stage.XXXXXX"; }
update_private_installer_tmpdir() { return 0; }
update_run_in_target_context() { shift; "$@"; }
acfs_download_to_file() {
    printf 'download\n' >> "$TEST_ROOT/events"
    cat "$TEST_ROOT/installer.sh" > "$2"
}
acfs_refresh_loaded_checksums_from_remote() { return 1; }
# Keep the verified script and capture files; all binary fixture versions are
# also retained separately even when the real rollback replaces a broken file.
rm() { :; }
'''


class RollbackFailureTests(unittest.TestCase):
    def fixture(self, action="broken", installer_exit=17, *, initial=True,
                command="direct", expected=17, transient=False, pin=None, tool="fixturetool",
                verbose=False, quiet=True):
        base = Path(tempfile.mkdtemp(prefix="acfs-rollback-test-"))
        (base / "bin").mkdir()
        (base / "originals").mkdir()
        versions = {
            "old": b'#!/bin/bash\nprintf "fixturetool 1.0.0\\n"\n',
            "healthy": b'#!/bin/bash\nprintf "fixturetool 2.0.0\\n"\n',
            "broken": b'#!/bin/bash\nprintf "missing runtime dependency\\n" >&2\nexit 1\n',
            "unsupported": b'#!/bin/bash\nprintf "Usage: fixturetool OTHER\\n" >&2\nexit 2\n',
        }
        for name, data in versions.items():
            path = base / "originals" / name
            path.write_bytes(data)
            path.chmod(0o755)
        active = base / "bin/fixturetool"
        if initial:
            active.write_bytes(versions["old"])
            active.chmod(0o755)
        original_inode = active.stat().st_ino if initial else None
        installer = br'''#!/bin/bash
set -eu
printf 'execute\n' >> "$TEST_ROOT/events"
case "$TEST_ACTION" in
    broken|healthy|unsupported)
        cp "$TEST_ROOT/originals/$TEST_ACTION" "$TEST_ROOT/bin/fixturetool" ;;
    nonexec)
        cp "$TEST_ROOT/originals/healthy" "$TEST_ROOT/bin/fixturetool"
        chmod 0644 "$TEST_ROOT/bin/fixturetool" ;;
    missing|directory|dangling)
        if [[ -e "$TEST_ROOT/bin/fixturetool" || -L "$TEST_ROOT/bin/fixturetool" ]]; then
            mv "$TEST_ROOT/bin/fixturetool" "$TEST_ROOT/installer-displaced"
        fi
        if [[ "$TEST_ACTION" == directory ]]; then mkdir "$TEST_ROOT/bin/fixturetool"; fi
        if [[ "$TEST_ACTION" == dangling ]]; then
            ln -s "$TEST_ROOT/missing-payload" "$TEST_ROOT/bin/fixturetool"
        fi ;;
    unchanged) : ;;
    *) exit 99 ;;
esac
if [[ "$TEST_TRANSIENT" == true ]]; then printf 'curl: (7) Connection refused\n' >&2; fi
exit "$TEST_INSTALLER_EXIT"
'''
        (base / "installer.sh").write_bytes(installer)
        actual_pin = hashlib.sha256(installer).hexdigest()
        env = {
            "PATH": "/usr/bin:/bin", "HOME": str(base), "TARGET_HOME": str(base),
            "XDG_STATE_HOME": str(base / "state"), "TMPDIR": str(base),
            "REPO_ROOT": str(ROOT), "TEST_ROOT": str(base), "NO_COLOR": "1",
            "ACFS_INTERACTIVE": "false", "TEST_ACTION": action,
            "TEST_TOOL": tool,
            "TEST_VERBOSE": str(verbose).lower(), "TEST_QUIET": str(quiet).lower(),
            "TEST_INSTALLER_EXIT": str(installer_exit), "TEST_TRANSIENT": str(transient).lower(),
            "TEST_PIN": actual_pin if pin is None else pin,
            "UPDATE_TEST_LIBRARY": os.environ.get("ACFS_UPDATE_TEST_LIBRARY", str(ROOT / "scripts/lib/update.sh")),
        }
        commands = {
            "direct": 'update_run_verified_installer "$TEST_TOOL"',
            "captured": 'update_run_command_capture_with_retry fixture update_run_verified_installer "$TEST_TOOL"',
            "consumer": 'update_run_verified_installer_or_existing_on_transient fixture "$TEST_TOOL" fixturetool fixturetool',
            "summary": 'run_cmd "fixture tool" update_run_verified_installer "$TEST_TOOL"; print_summary',
        }
        body = ROLLBACK_COMMON + '\nrc=0\n' + commands[command] + r''' || rc=$?
printf 'COUNTS=%s,%s,%s\n' "$SUCCESS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT"
exit "$rc"
'''
        result = subprocess.run(["/bin/bash", "--noprofile", "--norc", "-c", body],
                                env=env, text=True, capture_output=True, timeout=15)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, expected, output + "\nArtifacts: " + str(base))
        return base, active, versions, actual_pin, original_inode, output

    def assert_restored(self, fixture):
        base, active, versions, pin, _, output = fixture
        self.assertTrue(active.is_file(), output)
        self.assertEqual(active.read_bytes(), versions["old"], output)
        self.assertTrue(os.access(active, os.X_OK))
        probe = subprocess.run([str(active), "--version"], capture_output=True, text=True, timeout=2)
        self.assertEqual((probe.returncode, probe.stdout), (0, "fixturetool 1.0.0\n"))
        state = (base / "state/acfs/update-rollback.state").read_text().split()
        self.assertEqual(state[0:2], ["fixturetool", "1"])
        self.assertEqual(state[3:], [pin, "v2.0.0"])
        self.assertIn("ROLLED BACK", (base / "update.log").read_text())

    def test_nonzero_installer_recovers_each_damaged_binary_and_preserves_status(self):
        for action in ("broken", "nonexec", "missing"):
            with self.subTest(action=action):
                self.assert_restored(self.fixture(action))

    def test_zero_exit_installer_recovers_each_damaged_binary_and_fails(self):
        for action in ("broken", "nonexec", "missing"):
            with self.subTest(action=action):
                self.assert_restored(self.fixture(action, 0, expected=1))

    def test_nonzero_installer_keeps_healthy_binary_and_original_error(self):
        for action in ("unchanged", "healthy"):
            with self.subTest(action=action):
                base, active, versions, _, inode, output = self.fixture(action)
                self.assertEqual(active.read_bytes(), versions["old" if action == "unchanged" else "healthy"])
                self.assertEqual((base / "bin/fixturetool.prev").read_bytes(), versions["old"])
                self.assertFalse((base / "state/acfs/update-rollback.state").exists())
                self.assertNotIn("ROLLED BACK", output)
                if action == "unchanged": self.assertEqual(active.stat().st_ino, inode)

    def test_healthy_success_keeps_manual_rollback_copy(self):
        base, active, versions, _, _, _ = self.fixture("healthy", 0, expected=0)
        self.assertEqual(active.read_bytes(), versions["healthy"])
        self.assertEqual((base / "bin/fixturetool.prev").read_bytes(), versions["old"])
        self.assertFalse((base / "state/acfs/update-rollback.state").exists())

    def test_unsupported_smoke_probe_does_not_trigger_rollback_or_backoff(self):
        for status in (0, 17):
            with self.subTest(status=status):
                base, active, versions, _, _, output = self.fixture("unsupported", status, expected=status)
                self.assertEqual(active.read_bytes(), versions["unsupported"])
                self.assertEqual((base / "bin/fixturetool.prev").read_bytes(), versions["old"])
                self.assertFalse((base / "state/acfs/update-rollback.state").exists())
                if status == 0: self.assertIn("VERIFICATION UNAVAILABLE", output)

    def test_fresh_zero_exit_install_requires_a_working_command(self):
        for action in ("unchanged", "nonexec", "directory", "dangling", "broken"):
            with self.subTest(action=action):
                base, active, _, pin, _, output = self.fixture(action, 0, initial=False, expected=1)
                self.assertFalse((base / "bin/fixturetool.prev").exists())
                state = (base / "state/acfs/update-rollback.state").read_text().split()
                self.assertEqual(state[0:2], ["fixturetool", "1"])
                self.assertEqual(state[3:], [pin, "v2.0.0"])
                self.assertIn("POST-INSTALL VERIFICATION FAILED", output)
                self.assertIn("No previous fixturetool binary retained", output)
                self.assertNotIn("ROLLED BACK", output)
                self.assertEqual((base / "events").read_text().splitlines(), ["download", "execute"])
                if action == "unchanged": self.assertFalse(active.exists())
                if action == "nonexec": self.assertFalse(os.access(active, os.X_OK))
                if action == "directory": self.assertTrue(active.is_dir())
                if action == "dangling": self.assertTrue(active.is_symlink())

    def test_fresh_healthy_install_passes_without_a_rollback_copy(self):
        base, active, versions, _, _, output = self.fixture("healthy", 0, initial=False, expected=0)
        self.assertEqual(active.read_bytes(), versions["healthy"])
        self.assertFalse((base / "bin/fixturetool.prev").exists())
        self.assertFalse((base / "state/acfs/update-rollback.state").exists())
        self.assertNotIn("VERIFICATION FAILED", output)

    def test_fresh_installer_failure_preserves_its_original_exit_status(self):
        base, active, _, _, _, _ = self.fixture("unchanged", 17, initial=False, expected=17)
        self.assertFalse(active.exists())
        self.assertFalse((base / "bin/fixturetool.prev").exists())
        self.assertFalse((base / "state/acfs/update-rollback.state").exists())

    def test_fresh_missing_command_is_failure_in_every_summary_mode(self):
        for quiet, verbose in ((True, True), (False, True), (True, False), (False, False)):
            with self.subTest(quiet=quiet, verbose=verbose):
                base, active, _, _, _, output = self.fixture(
                    "unchanged", 0, initial=False, command="summary", expected=0,
                    tool="br", quiet=quiet, verbose=verbose,
                )
                self.assertFalse(active.exists())
                self.assertIn("COUNTS=0,0,1", output)
                self.assertNotIn("All updates completed successfully!", output)
                self.assertIn("POST-INSTALL VERIFICATION FAILED for br", (base / "update.log").read_text())

    def test_fresh_missing_command_cannot_be_retried_into_a_backoff_skip(self):
        for command in ("captured", "consumer"):
            with self.subTest(command=command):
                base, active, _, _, _, output = self.fixture(
                    "unchanged", 0, initial=False, command=command, expected=1, transient=True,
                )
                self.assertFalse(active.exists())
                self.assertEqual((base / "events").read_text().splitlines(), ["download", "execute"])
                self.assertNotIn("BACKOFF:", output)
                if command == "consumer": self.assertIn("COUNTS=0,0,1", output)

    def test_shell_function_installer_retains_its_no_binary_exception(self):
        base, active, versions, _, inode, _ = self.fixture("unchanged", tool="nvm")
        self.assertEqual(active.read_bytes(), versions["old"])
        self.assertEqual(active.stat().st_ino, inode)
        self.assertFalse((base / "bin/fixturetool.prev").exists())
        self.assertFalse((base / "state/acfs/update-rollback.state").exists())

    def test_fresh_shell_function_install_retains_its_explicit_no_binary_exception(self):
        base, active, _, _, _, output = self.fixture(
            "unchanged", 0, initial=False, expected=0, tool="nvm",
        )
        self.assertFalse(active.exists())
        self.assertFalse((base / "bin/fixturetool.prev").exists())
        self.assertFalse((base / "state/acfs/update-rollback.state").exists())
        self.assertNotIn("VERIFICATION FAILED", output)

    def test_directory_at_restore_target_cannot_absorb_backup_or_report_success(self):
        for status in (0, 17):
            with self.subTest(status=status):
                base, active, versions, _, _, output = self.fixture("directory", status, expected=status or 1)
                self.assertTrue(active.is_dir())
                self.assertEqual(list(active.iterdir()), [])
                self.assertEqual((base / "bin/fixturetool.prev").read_bytes(), versions["old"])
                self.assertIn("ROLLBACK FAILED", output)
                self.assertNotIn("ROLLED BACK:", output)

    def test_upstream_checksum_exit_cannot_impersonate_refusal_after_damage(self):
        fixture = self.fixture("broken", 95, expected=1)
        self.assert_restored(fixture)
        self.assertNotIn("CHECKSUM BLOCKED", fixture[-1])

    def test_pin_refusal_never_snapshots_or_executes(self):
        base, active, versions, _, inode, _ = self.fixture(pin="1" * 64, expected=95)
        self.assertEqual(active.read_bytes(), versions["old"])
        self.assertEqual(active.stat().st_ino, inode)
        self.assertFalse((base / "bin/fixturetool.prev").exists())
        self.assertEqual((base / "events").read_text().splitlines(), ["download"])

    def test_transient_output_cannot_retry_failed_recovery_into_backoff_skip(self):
        for command, expected in (("captured", 17), ("consumer", 1)):
            with self.subTest(command=command):
                base, active, versions, _, _, output = self.fixture("directory", command=command,
                                                                  expected=expected, transient=True)
                self.assertTrue(active.is_dir())
                self.assertEqual((base / "bin/fixturetool.prev").read_bytes(), versions["old"])
                self.assertEqual((base / "events").read_text().splitlines(), ["download", "execute"])
                self.assertIn("ROLLBACK FAILED", (base / "update.log").read_text())
                self.assertNotIn("BACKOFF:", output)
                if command == "consumer": self.assertIn("COUNTS=0,0,1", output)


class SharedRollbackSafetyTests(unittest.TestCase):
    """Exercise shared recovery with ordinary tools, never upstream installers.

    Account transitions are explicitly a fixture on positive paths. The denial
    cases retain the real target runner, and must never fall back to the caller.
    """

    def setUp(self):
        self.base = Path(tempfile.mkdtemp(prefix="acfs-shared-rollback-"))
        (self.base / "bin").mkdir()
        self.active = self.base / "bin/fixturetool"
        self.backup = self.base / "bin/fixturetool.prev"
        self.old = b'#!/bin/bash\nprintf "fixturetool 1.0.0\\n"\n'
        self.broken = b'#!/bin/bash\nprintf "missing runtime dependency\\n" >&2\nexit 1\n'
        self.active.write_bytes(self.old)
        self.active.chmod(0o755)
        (self.base / "broken").write_bytes(self.broken)
        (self.base / "broken").chmod(0o755)
        self.victim = self.base / "unrelated file"
        self.victim.write_bytes(b"unrelated data must survive\n")
        self.victim_bytes = self.victim.read_bytes()
        self.installer = self.base / "installer.sh"
        self.write_installer("")
        self.env = {
            "PATH": "/usr/bin:/bin", "HOME": str(self.base),
            "TARGET_HOME": str(self.base), "TEST_ROOT": str(self.base),
            "XDG_STATE_HOME": str(self.base / "state"), "TMPDIR": str(self.base),
            "REPO_ROOT": str(ROOT), "NO_COLOR": "1", "ACFS_INTERACTIVE": "false",
            "TEST_TOOL": "fixturetool",
            "UPDATE_TEST_LIBRARY": os.environ.get("ACFS_UPDATE_TEST_LIBRARY", str(ROOT / "scripts/lib/update.sh")),
        }
        self.shell_count = 0

    def write_installer(self, body):
        self.installer.write_text('#!/bin/bash\nset -eu\nprintf "execute\\n" >> "$TEST_ROOT/events"\n'
                                  + body + "\n")

    def shell(self, body, *, code=0, timeout=15, **env):
        # Save the production runner before the existing acquisition/account
        # boundary fixture replaces it. Denial cases restore it explicitly.
        prefix = r'''
source "$UPDATE_TEST_LIBRARY"
real_target_runner="$(declare -f update_run_in_target_context)"
real_tool_resolver="$(declare -f update_tool_binary_path)"
real_binary_resolver="$(declare -f update_binary_path)"
''' + ROLLBACK_COMMON
        self.shell_count += 1
        output_path = self.base / f"shell-{self.shell_count}.log"
        with output_path.open("w") as output_file:
            process = subprocess.Popen(
                ["/bin/bash", "--noprofile", "--norc", "-c", prefix + body],
                env=self.env | {"TEST_PIN": hashlib.sha256(self.installer.read_bytes()).hexdigest()} | env,
                stdout=output_file, stderr=subprocess.STDOUT, start_new_session=True,
            )
            try:
                process.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                # The baseline lacks an installer deadline. Kill only this
                # fixture's session group, retaining all files and output.
                os.killpg(process.pid, signal.SIGKILL)
                process.wait(timeout=3)
                self.fail(f"fixture exceeded {timeout}s; artifacts: {self.base}")
        output = output_path.read_text()
        self.assertEqual(process.returncode, code, output + f"\nArtifacts: {self.base}")
        return output

    def events(self):
        path = self.base / "events"
        return path.read_text().splitlines() if path.exists() else []

    def assert_no_successful_rollback(self, output):
        self.assertNotIn("ROLLED BACK", output)
        log = self.base / "update.log"
        if log.exists():
            self.assertNotIn("ROLLED BACK", log.read_text())

    ASB_CONTEXT = r'''
eval "$real_target_runner"
eval "$real_tool_resolver"
eval "$real_binary_resolver"
TARGET_USER="$(update_current_user)"
# Redirect only home metadata; execution keeps the real same-account runner.
update_target_home() { printf '%s\n' "$TEST_ROOT"; }
'''

    def prepare_asb_destination(self):
        default = self.base / ".local/bin/asb"
        default.parent.mkdir(parents=True)
        default.write_text('#!/bin/bash\nprintf "default-decoy\\n" >> "$TEST_ROOT/events"\nprintf "asb 1.0.0\\n"\n')
        default.chmod(0o755)
        payload = self.base / "asb-payload"
        payload.write_text('#!/bin/bash\nprintf "asb-probe:%s\\n" "$0" >> "$TEST_ROOT/events"\nprintf "asb 2.0.0\\n"\n')
        payload.chmod(0o755)
        return default, payload

    def test_asb_custom_destinations_use_the_target_home_and_actual_payload(self):
        default, payload = self.prepare_asb_destination()
        original_default = default.read_bytes()
        self.write_installer('destination="${DEST:-$HOME/.local/bin}"\nmkdir -p "$destination"\n'
                             'cp "$TEST_ROOT/asb-payload" "$destination/asb"')
        for value, destination in ((str(self.base / "absolute custom bin"), self.base / "absolute custom bin"),
                                   ("relative custom bin", self.base / "relative custom bin")):
            with self.subTest(destination=value):
                output = self.shell(self.ASB_CONTEXT + r'''
update_run_asb_installer
printf 'FOUND=%s\n' "$(update_tool_binary_path asb)"
''', TEST_TOOL="asb", DEST=value)
                self.assertIn(f"FOUND={destination}/asb", output)
                self.assertEqual((destination / "asb").read_bytes(), payload.read_bytes())
                self.assertIn(f"asb-probe:{destination}/asb", self.events())
                self.assertEqual(default.read_bytes(), original_default)
                self.assertFalse(default.with_name("asb.prev").exists())
                self.assertNotIn("default-decoy", self.events())

    def test_missing_asb_custom_destination_cannot_borrow_a_default_command(self):
        default, _ = self.prepare_asb_destination()
        before = default.read_bytes()
        output = self.shell(self.ASB_CONTEXT + 'update_run_asb_installer\n',
                            code=1, TEST_TOOL="asb", DEST=str(self.base / "missing custom bin"))
        self.assertIn("POST-INSTALL VERIFICATION FAILED for asb", output)
        self.assertEqual(default.read_bytes(), before)
        self.assertFalse(default.with_name("asb.prev").exists())
        self.assertNotIn("default-decoy", self.events())

    def test_broken_asb_custom_destination_cannot_borrow_a_default_command(self):
        default, _ = self.prepare_asb_destination()
        before = default.read_bytes()
        self.write_installer('mkdir -p "$DEST"\ncp "$TEST_ROOT/broken" "$DEST/asb"')
        output = self.shell(self.ASB_CONTEXT + 'update_run_asb_installer\n',
                            code=1, TEST_TOOL="asb", DEST=str(self.base / "broken custom bin"))
        self.assertIn("POST-INSTALL VERIFICATION FAILED for asb", output)
        self.assertEqual(default.read_bytes(), before)
        self.assertFalse(default.with_name("asb.prev").exists())
        self.assertNotIn("default-decoy", self.events())

    def test_asb_destination_removed_by_target_transport_uses_the_target_default(self):
        default, payload = self.prepare_asb_destination()
        custom = self.base / "caller custom bin/asb"
        custom.parent.mkdir()
        custom.write_text('#!/bin/bash\nprintf "caller-decoy\\n" >> "$TEST_ROOT/events"\n')
        custom.chmod(0o755)
        original_custom = custom.read_bytes()
        self.write_installer('destination="${DEST:-$HOME/.local/bin}"\nmkdir -p "$destination"\n'
                             'cp "$TEST_ROOT/asb-payload" "$destination/asb"')
        output = self.shell(self.ASB_CONTEXT + r'''
# Model a transport that removes DEST; the native runner still executes the
# installer and lookup in the same target environment and working directory.
update_run_in_target_context() (
    unset DEST
    eval "$real_target_runner"
    update_run_in_target_context "$@"
)
update_run_asb_installer
printf 'FOUND=%s\n' "$(update_tool_binary_path asb)"
''', TEST_TOOL="asb", DEST=str(custom.parent))
        self.assertIn(f"FOUND={default}", output)
        self.assertEqual(default.read_bytes(), payload.read_bytes())
        self.assertEqual(custom.read_bytes(), original_custom)
        self.assertNotIn("caller-decoy", self.events())

    def test_asb_custom_destination_rolls_back_its_own_payload(self):
        default, payload = self.prepare_asb_destination()
        original_default = default.read_bytes()
        custom = self.base / "retained custom bin/asb"
        custom.parent.mkdir()
        custom.write_bytes(payload.read_bytes())
        custom.chmod(0o755)
        self.write_installer('cp "$TEST_ROOT/broken" "$DEST/asb"')
        output = self.shell(self.ASB_CONTEXT + 'update_run_asb_installer\n',
                            code=1, TEST_TOOL="asb", DEST=str(custom.parent))
        self.assertIn("ROLLED BACK: restored previous asb binary", output)
        self.assertEqual(custom.read_bytes(), payload.read_bytes())
        self.assertEqual(default.read_bytes(), original_default)
        self.assertFalse(default.with_name("asb.prev").exists())
        self.assertNotIn("default-decoy", self.events())

    def test_claude_changed_installer_pin_lifts_rollback_backoff(self):
        output = self.shell(r'''
update_tool_latest_release_tag() { return 1; }
update_rollback_state_record_failure claude "$(printf '1%.0s' {1..64})"
run_cmd_claude_update
printf 'COUNTS=%s,%s,%s\n' "$SUCCESS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT"
''', TEST_TOOL="claude")
        self.assertEqual(self.events(), ["download", "execute"])
        self.assertIn("COUNTS=1,0,0", output)
        self.assertEqual(self.active.read_bytes(), self.old)
        self.assertEqual((self.base / "state/acfs/update-rollback.state").read_text(), "")

    def test_claude_unchanged_installer_pin_stays_in_rollback_backoff(self):
        output = self.shell(r'''
update_tool_latest_release_tag() { return 1; }
update_rollback_state_record_failure claude "$TEST_PIN"
run_cmd_claude_update
printf 'COUNTS=%s,%s,%s\n' "$SUCCESS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT"
''', TEST_TOOL="claude")
        self.assertEqual(self.events(), [])
        self.assertIn("COUNTS=0,1,0", output)
        self.assertFalse(self.backup.exists())
        self.assertEqual(self.active.read_bytes(), self.old)

    def test_claude_force_retries_unchanged_installer_pin(self):
        output = self.shell(r'''
update_tool_latest_release_tag() { return 1; }
update_rollback_state_record_failure claude "$TEST_PIN"
FORCE_MODE=true
run_cmd_claude_update
printf 'COUNTS=%s,%s,%s\n' "$SUCCESS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT"
''', TEST_TOOL="claude")
        self.assertEqual(self.events(), ["download", "execute"])
        self.assertIn("COUNTS=1,0,0", output)
        self.assertEqual(self.active.read_bytes(), self.old)

    def assert_refreshed_failure_stays_backed_off(self, *, changed_url):
        self.write_installer('cp "$TEST_ROOT/broken" "$TEST_ROOT/bin/fixturetool"\nexit 17')
        executed_sha = hashlib.sha256(self.installer.read_bytes()).hexdigest()
        (self.base / "obsolete-installer.sh").write_text('#!/bin/bash\nexit 23\n')
        output = self.shell(r'''
accepted_pin="$TEST_PIN"
TEST_PIN="$(printf '1%.0s' {1..64})"
acfs_refresh_loaded_checksums_from_remote() {
    printf 'refresh\n' >> "$TEST_ROOT/events"
    TEST_PIN="$accepted_pin"
    if [[ "$TEST_CHANGED_URL" == true ]]; then
        KNOWN_INSTALLERS[fixturetool]='https://fixture.invalid/replacement.sh'
    fi
}
acfs_download_to_file() {
    printf 'download\n' >> "$TEST_ROOT/events"
    if [[ "$TEST_CHANGED_URL" == true && "$1" != */replacement.sh ]]; then
        cat "$TEST_ROOT/obsolete-installer.sh" > "$2"
    else
        cat "$TEST_ROOT/installer.sh" > "$2"
    fi
}
update_run_verified_installer fixturetool
''', code=17, TEST_CHANGED_URL="true" if changed_url else "false")
        expected_events = ["download", "refresh"] + (["download"] if changed_url else []) + ["execute"]
        self.assertEqual(self.events(), expected_events)
        self.assertIn("ROLLED BACK", output)
        self.assertEqual(self.active.read_bytes(), self.old)
        state_path = self.base / "state/acfs/update-rollback.state"
        first_state = state_path.read_text()
        self.assertEqual(first_state.split()[3], executed_sha)

        output = self.shell('update_run_verified_installer fixturetool\n', code=94)
        self.assertIn("SKIPPED (rollback backoff)", output)
        self.assertEqual(self.events(), expected_events)
        self.assertEqual(state_path.read_text(), first_state)
        self.assertEqual(self.active.read_bytes(), self.old)

    def test_refreshed_pin_records_executed_installer_and_suppresses_repeat_damage(self):
        self.assert_refreshed_failure_stays_backed_off(changed_url=False)

    def test_refreshed_url_records_replacement_installer_and_suppresses_repeat_damage(self):
        self.assert_refreshed_failure_stays_backed_off(changed_url=True)

    def test_unavailable_staged_installer_digest_prevents_execution_and_snapshot(self):
        output = self.shell(r'''
real_hash_function="$(declare -f calculate_file_sha256)"
eval "${real_hash_function/calculate_file_sha256/fixture_calculate_file_sha256}"
calculate_file_sha256() {
    [[ "$1" != "$TEST_ROOT"/stage.* ]] || return 1
    fixture_calculate_file_sha256 "$@"
}
update_run_verified_installer fixturetool
''', code=1)
        self.assertIn("Cannot hash verified installer", output)
        self.assertEqual(self.events(), ["download"])
        self.assertFalse(self.backup.exists())
        self.assertEqual(self.active.read_bytes(), self.old)

    def test_snapshot_refuses_symlink_backup_without_overwriting_its_target(self):
        self.backup.symlink_to(self.victim)
        output = self.shell('update_snapshot_tool_binary fixturetool\n'
                            'printf "PREV=%s\\n" "${UPDATE_ROLLBACK_PREV_PATH:-}"\n')
        self.assertEqual(self.victim.read_bytes(), self.victim_bytes)
        self.assertTrue(self.backup.is_symlink())
        self.assertIn("PREV=\n", output)
        self.assertEqual(self.active.read_bytes(), self.old)

    def test_snapshot_refuses_directory_backup_without_creating_a_child(self):
        self.backup.mkdir()
        output = self.shell('update_snapshot_tool_binary fixturetool\n'
                            'printf "PREV=%s\\n" "${UPDATE_ROLLBACK_PREV_PATH:-}"\n')
        self.assertEqual(list(self.backup.iterdir()), [])
        self.assertIn("PREV=\n", output)

    def test_snapshot_replaces_hardlinked_backup_without_changing_its_peer(self):
        os.link(self.victim, self.backup)
        self.shell('update_snapshot_tool_binary fixturetool\n'
                   '[[ -n "${UPDATE_ROLLBACK_PREV_PATH:-}" ]]\n')
        self.assertEqual(self.victim.read_bytes(), self.victim_bytes)
        self.assertEqual(self.backup.read_bytes(), self.old)
        self.assertNotEqual(self.backup.stat().st_ino, self.victim.stat().st_ino)

    def test_failed_staged_snapshot_preserves_the_previous_backup(self):
        retained = b"retained earlier backup\n"
        self.backup.write_bytes(retained)
        failing_cp = self.base / "failing-cp"
        failing_cp.write_text('#!/bin/bash\nprintf "incomplete copy\\n" > "${!#}"\nexit 23\n')
        failing_cp.chmod(0o755)
        output = self.shell(r'''
update_system_binary_path() {
    if [[ "$1" == cp ]]; then printf '%s\n' "$TEST_ROOT/failing-cp";
    elif [[ -x "/usr/bin/$1" ]]; then printf '/usr/bin/%s\n' "$1";
    else printf '/bin/%s\n' "$1"; fi
}
update_snapshot_tool_binary fixturetool
printf 'PREV=%s\n' "${UPDATE_ROLLBACK_PREV_PATH:-}"
''')
        self.assertEqual(self.backup.read_bytes(), retained)
        self.assertEqual(self.active.read_bytes(), self.old)
        self.assertIn("PREV=\n", output)

    def test_late_backup_symlink_is_neither_restored_nor_executed(self):
        decoy = self.base / "decoy"
        decoy.write_text('#!/bin/bash\nprintf "decoy\\n" >> "$TEST_ROOT/events"\nexit 0\n')
        decoy.chmod(0o755)
        output = self.shell(r'''
update_snapshot_tool_binary fixturetool
mv "$TEST_ROOT/bin/fixturetool.prev" "$TEST_ROOT/retained-original"
ln -s "$TEST_ROOT/decoy" "$TEST_ROOT/bin/fixturetool.prev"
cp "$TEST_ROOT/broken" "$TEST_ROOT/bin/fixturetool"
update_verify_tool_or_rollback fixturetool "$TEST_PIN"
''', code=1)
        self.assertTrue(self.backup.is_symlink())
        self.assertFalse(self.active.is_symlink())
        self.assertEqual(self.active.read_bytes(), self.broken)
        self.assertEqual((self.base / "retained-original").read_bytes(), self.old)
        self.assertNotIn("decoy", self.events())
        self.assertIn("ROLLBACK FAILED", output)
        self.assert_no_successful_rollback(output)

    def test_changed_backup_bytes_are_rejected_before_restoration_or_probe(self):
        output = self.shell(r'''
update_snapshot_tool_binary fixturetool
printf '#!/bin/bash\nprintf "decoy\\n" >> "$TEST_ROOT/events"\nexit 0\n' > "$TEST_ROOT/bin/fixturetool.prev"
cp "$TEST_ROOT/broken" "$TEST_ROOT/bin/fixturetool"
update_verify_tool_or_rollback fixturetool "$TEST_PIN"
''', code=1)
        self.assertEqual(self.active.read_bytes(), self.broken)
        self.assertNotIn("decoy", self.events())
        self.assertIn("ROLLBACK FAILED", output)
        self.assert_no_successful_rollback(output)

    def test_restore_refuses_substituted_destination_symlink_without_touching_peer(self):
        self.victim.write_bytes(self.broken)
        self.victim.chmod(0o755)
        output = self.shell(r'''
update_snapshot_tool_binary fixturetool
mv "$TEST_ROOT/bin/fixturetool" "$TEST_ROOT/displaced-original"
ln -s "$TEST_ROOT/unrelated file" "$TEST_ROOT/bin/fixturetool"
update_verify_tool_or_rollback fixturetool "$TEST_PIN"
''', code=1)
        self.assertTrue(self.active.is_symlink())
        self.assertEqual(self.victim.read_bytes(), self.broken)
        self.assertEqual(self.backup.read_bytes(), self.old)
        self.assertIn("ROLLBACK FAILED", output)
        self.assert_no_successful_rollback(output)

    def test_snapshot_and_restore_mutations_cross_the_target_runner_boundary(self):
        # Only system utility discovery and the account transition are fixtures.
        # The real snapshot/restore commands execute; wrappers record the env
        # supplied by the target boundary before delegating to the host utility.
        commands = self.base / "commands"
        commands.mkdir()
        for command in ("cp", "mv"):
            path = commands / command
            path.write_text('#!/bin/bash\n'
                            f'printf "{command}:%s\\n" "${{TEST_TARGET_CONTEXT:-caller}}" >> "$TEST_ROOT/mutations"\n'
                            f'exec /bin/{command} "$@"\n')
            path.chmod(0o755)
        self.shell(r'''
update_system_binary_path() {
    case "$1" in
        cp|mv) printf '%s/commands/%s\n' "$TEST_ROOT" "$1" ;;
        *) if [[ -x "/usr/bin/$1" ]]; then printf '/usr/bin/%s\n' "$1"; else printf '/bin/%s\n' "$1"; fi ;;
    esac
}
update_run_in_target_context() { shift; TEST_TARGET_CONTEXT=target "$@"; }
update_snapshot_tool_binary fixturetool
[[ -n "${UPDATE_ROLLBACK_PREV_PATH:-}" ]] || exit 98
printf 'snapshot-complete\n' >> "$TEST_ROOT/mutations"
cp "$TEST_ROOT/broken" "$TEST_ROOT/bin/fixturetool"
update_verify_tool_or_rollback fixturetool "$TEST_PIN"
''', code=1)
        records = (self.base / "mutations").read_text().splitlines() if (self.base / "mutations").exists() else []
        self.assertIn("cp:target", records)
        self.assertIn("mv:target", records)
        self.assertIn("snapshot-complete", records)
        self.assertIn("mv:target", records[records.index("snapshot-complete") + 1:])
        self.assertTrue(all(record.endswith(":target") for record in records if record != "snapshot-complete"), records)
        self.assertEqual(self.active.read_bytes(), self.old)

    def test_unavailable_real_target_account_does_not_snapshot_as_the_caller(self):
        output = self.shell(r'''
eval "$real_target_runner"
update_target_user() { printf '%s\n' acfs_fixture_unavailable_account; }
update_target_home() { printf '%s\n' "$TARGET_HOME"; }
update_snapshot_tool_binary fixturetool
printf 'PREV=%s\n' "${UPDATE_ROLLBACK_PREV_PATH:-}"
''')
        self.assertFalse(self.backup.exists())
        self.assertEqual(self.active.read_bytes(), self.old)
        self.assertIn("PREV=\n", output)

    def test_unavailable_real_target_account_does_not_restore_as_the_caller(self):
        output = self.shell(r'''
update_snapshot_tool_binary fixturetool
cp "$TEST_ROOT/broken" "$TEST_ROOT/bin/fixturetool"
eval "$real_target_runner"
update_target_user() { printf '%s\n' acfs_fixture_unavailable_account; }
update_target_home() { printf '%s\n' "$TARGET_HOME"; }
update_verify_tool_or_rollback fixturetool "$TEST_PIN"
''', code=1)
        self.assertEqual(self.active.read_bytes(), self.broken)
        self.assertEqual(self.backup.read_bytes(), self.old)
        self.assertIn("ROLLBACK FAILED", output)
        self.assert_no_successful_rollback(output)

    def test_relative_command_symlink_recovers_its_payload_and_keeps_the_link(self):
        payload_dir = self.base / "payload directory"
        payload_dir.mkdir()
        payload = payload_dir / "tool"
        self.active.rename(payload)
        self.active.symlink_to("../payload directory/tool")
        self.write_installer('cp "$TEST_ROOT/broken" "$TEST_ROOT/bin/fixturetool"\nexit 17')
        output = self.shell('update_run_verified_installer fixturetool\n', code=17)
        self.assertTrue(self.active.is_symlink())
        self.assertEqual(os.readlink(self.active), "../payload directory/tool")
        self.assertEqual(payload.read_bytes(), self.old)
        self.assertEqual(self.active.read_bytes(), self.old)
        self.assertFalse(self.backup.exists())
        self.assertIn("ROLLED BACK", output)

    def test_restored_wrapper_cannot_claim_recovery_while_its_payload_is_broken(self):
        payload = self.base / "wrapper-payload"
        payload.write_bytes(self.old)
        payload.chmod(0o755)
        wrapper = b'#!/bin/bash\nexec "$TEST_ROOT/wrapper-payload" "$@"\n'
        self.active.write_bytes(wrapper)
        self.write_installer('cp "$TEST_ROOT/broken" "$TEST_ROOT/wrapper-payload"\nexit 17')
        output = self.shell('update_run_verified_installer fixturetool\n', code=17)
        self.assertEqual(self.active.read_bytes(), wrapper)
        self.assertEqual(payload.read_bytes(), self.broken)
        self.assertIn("ROLLBACK FAILED", output)
        self.assert_no_successful_rollback(output)
        state = (self.base / "state/acfs/update-rollback.state").read_text().split()
        self.assertEqual(state[:2], ["fixturetool", "1"])

    def test_zero_and_invalid_deadlines_fail_before_acquisition_or_snapshot(self):
        for duration in ("0", "0.0s", "-1", "invalid", "1ms",
                         "0." + "0" * 400 + "1s", "9" * 400 + "d"):
            with self.subTest(duration=duration):
                self.shell('update_run_verified_installer fixturetool\n', code=1,
                           UPDATE_CMD_TIMEOUT=duration)
                self.assertEqual(self.events(), [])
                self.assertFalse(self.backup.exists())
                self.assertEqual(self.active.read_bytes(), self.old)

    def test_missing_timeout_or_bash_fails_before_acquisition_or_snapshot(self):
        for missing in ("timeout", "bash"):
            with self.subTest(missing=missing):
                self.shell(r'''
update_system_binary_path() {
    [[ "$1" != "$TEST_MISSING_SYSTEM_COMMAND" ]] || return 1
    if [[ -x "/usr/bin/$1" ]]; then printf '/usr/bin/%s\n' "$1"; else printf '/bin/%s\n' "$1"; fi
}
update_run_verified_installer fixturetool
''', code=1, TEST_MISSING_SYSTEM_COMMAND=missing)
                self.assertEqual(self.events(), [])
                self.assertFalse(self.backup.exists())

    def test_positive_fractional_deadline_bounds_the_actual_installer(self):
        self.write_installer('sleep 2\nprintf "finished\\n" >> "$TEST_ROOT/events"')
        self.shell('update_run_verified_installer fixturetool\n', code=137, UPDATE_CMD_TIMEOUT="0.2s")
        self.assertEqual(self.events(), ["download", "execute"])
        self.assertEqual(self.active.read_bytes(), self.old)

    def test_native_installer_exit_statuses_still_propagate(self):
        for native_status, expected in ((124, 124), (137, 137), (95, 1)):
            with self.subTest(native_status=native_status):
                self.write_installer(f"exit {native_status}")
                output = self.shell('update_run_verified_installer fixturetool\n', code=expected,
                                    UPDATE_CMD_TIMEOUT="2s")
                self.assertNotIn("CHECKSUM BLOCKED", output)
                self.assertEqual(self.active.read_bytes(), self.old)

    @staticmethod
    def process_is_running(pid):
        try:
            state = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[0]
        except (FileNotFoundError, ProcessLookupError):
            return False
        return state not in ("Z", "X")

    def assert_deadline_stops_descendants_before_recovery(self, parent_ignores_term, *, claude=False):
        # The restored tool records whether the installer child is still alive
        # when recovery probes it. A zombie is finished and cannot mutate files.
        self.old = br'''#!/bin/bash
if [[ -r "$TEST_ROOT/child.pid" ]]; then
    read -r child_pid < "$TEST_ROOT/child.pid"
    if [[ -r "/proc/$child_pid/stat" ]]; then
        read -r child_stat < "/proc/$child_pid/stat"
        child_state="${child_stat##*) }"
        case "$child_state" in Z\ *|X\ *) ;; *) printf 'child-alive-at-restore\n' >> "$TEST_ROOT/events" ;; esac
    fi
fi
printf 'fixturetool 1.0.0\n'
'''
        self.active.write_bytes(self.old)
        child = self.base / "child.sh"
        child.write_text('#!/bin/bash\ntrap "" TERM\nprintf "%s\\n" "$BASHPID" > "$TEST_ROOT/child.pid"\n'
                         'sleep 2\nprintf "late-child-write\\n" >> "$TEST_ROOT/events"\n'
                         'cp "$TEST_ROOT/broken" "$TEST_ROOT/bin/fixturetool"\n')
        child.chmod(0o755)
        trap = "trap '' TERM" if parent_ignores_term else "trap 'exit 0' TERM"
        self.write_installer(trap + '\ncp "$TEST_ROOT/broken" "$TEST_ROOT/bin/fixturetool"\n'
                             '/bin/bash "$TEST_ROOT/child.sh" &\nwait\n')
        try:
            if claude:
                # The generic ceiling deliberately exceeds Claude's limit.
                # Its old outer timer killed only the verifier shell, leaving
                # the installer group alive and skipping rollback altogether.
                output = self.shell(r'''
status=0
_run_claude_installer_with_timeout 1 || status=$?
printf 'CLAUDE_STATUS=%s\n' "$status"
''', timeout=10, TEST_TOOL="claude", UPDATE_CMD_TIMEOUT="10s")
            else:
                output = self.shell('update_run_verified_installer fixturetool\n', code=137,
                                    timeout=10, UPDATE_CMD_TIMEOUT="1s")
            pid = int((self.base / "child.pid").read_text())
            self.assertFalse(self.process_is_running(pid), f"installer child {pid} survived recovery")
            # Observe past the child's scheduled write, including the case in
            # which a TERM-handling parent exited while its child survived.
            time.sleep(1.2)
            self.assertEqual(self.events(), ["download", "execute"])
            self.assertEqual(self.active.read_bytes(), self.old)
            self.assertIn("ROLLED BACK", output)
            if claude:
                self.assertIn("CLAUDE_STATUS=137", output)
        finally:
            pid_file = self.base / "child.pid"
            if pid_file.exists():
                pid = int(pid_file.read_text())
                if self.process_is_running(pid):
                    os.kill(pid, signal.SIGKILL)

    def test_deadline_kills_term_resistant_parent_and_child_before_recovery(self):
        self.assert_deadline_stops_descendants_before_recovery(parent_ignores_term=True)

    def test_deadline_kills_child_even_when_parent_would_exit_on_term(self):
        self.assert_deadline_stops_descendants_before_recovery(parent_ignores_term=False)

    def test_claude_limit_kills_term_resistant_descendants_before_recovery(self):
        self.assert_deadline_stops_descendants_before_recovery(parent_ignores_term=True, claude=True)

    def test_claude_limit_kills_child_even_when_parent_would_exit_on_term(self):
        self.assert_deadline_stops_descendants_before_recovery(parent_ignores_term=False, claude=True)

    def test_claude_limit_rejects_invalid_values_before_acquisition(self):
        for duration in ("0", "0.0s", "-1", "invalid", "1ms", "9" * 400 + "d"):
            with self.subTest(duration=duration):
                self.shell('_run_claude_installer_with_timeout "$TEST_DURATION"\n', code=1,
                           TEST_TOOL="claude", TEST_DURATION=duration)
                self.assertEqual(self.events(), [])
                self.assertFalse(self.backup.exists())
                self.assertEqual(self.active.read_bytes(), self.old)

    def test_claude_limit_preserves_arguments_statuses_and_other_tool_deadline(self):
        for native_status, expected in ((0, 0), (17, 17), (124, 124), (137, 137), (95, 1)):
            with self.subTest(native_status=native_status):
                self.write_installer('[[ "$#" == 1 && "$1" == latest ]] || exit 88\n'
                                     f'exit {native_status}')
                output = self.shell(r'''
status=0
_run_claude_installer_with_timeout 2s || status=$?
printf 'STATUS=%s GENERIC_LIMIT=%s\n' "$status" "$UPDATE_CMD_TIMEOUT"
''', TEST_TOOL="claude", UPDATE_CMD_TIMEOUT="10s")
                self.assertIn(f"STATUS={expected} GENERIC_LIMIT=10s", output)
                self.assertNotIn("CHECKSUM BLOCKED", output)
                self.assertEqual(self.active.read_bytes(), self.old)


    def test_claude_native_statuses_do_not_claim_unproved_timeout_or_elapsed_time(self):
        for native_status in (124, 125, 137):
            with self.subTest(native_status=native_status):
                self.write_installer(f'exit {native_status}')
                self.shell(r'''
run_cmd_claude_update || true
run_cmd "Claude Code (reinstall)" _run_claude_installer_with_timeout 2s
''', TEST_TOOL="claude", CLAUDE_INSTALLER_TIMEOUT="2s", UPDATE_CMD_TIMEOUT="10s")
                log = (self.base / "update.log").read_text()
                self.assertIn(f"exit code: {native_status}", log)
                self.assertIn("installer execution limit: 2s", log)
                self.assertNotIn("TIMEOUT", log)
                self.assertNotIn(">=", log)

    def test_claude_output_capture_does_not_wait_for_inherited_descriptors(self):
        child = self.base / "capture-child.sh"
        child.write_text(r'''#!/bin/bash
for ((attempt=0; attempt<150; attempt++)); do
    if [[ -e "$TEST_ROOT/returned-$TEST_CASE" ]]; then
        printf 'released\n' > "$TEST_ROOT/child-done-$TEST_CASE"
        exit 0
    fi
    sleep 0.02
done
printf 'capture waited for child\n' > "$TEST_ROOT/capture-blocked-$TEST_CASE"
printf 'expired\n' > "$TEST_ROOT/child-done-$TEST_CASE"
''')
        self.write_installer('/bin/bash "$TEST_ROOT/capture-child.sh" &\nexit 0')
        for case, quiet, verbose in (("capture", "true", "false"), ("stream", "false", "true")):
            with self.subTest(case=case):
                output = self.shell(r'''
QUIET="$TEST_QUIET" VERBOSE="$TEST_VERBOSE"
run_cmd_claude_update
printf 'returned\n' > "$TEST_ROOT/returned-$TEST_CASE"
printf 'COUNTS=%s,%s,%s\n' "$SUCCESS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT"
''', TEST_TOOL="claude", TEST_CASE=case, TEST_QUIET=quiet, TEST_VERBOSE=verbose)
                done = self.base / f"child-done-{case}"
                for _ in range(200):
                    if done.exists():
                        break
                    time.sleep(0.02)
                self.assertTrue(done.exists(), f"capture child did not finish; artifacts: {self.base}")
                self.assertEqual(done.read_text(), "released\n")
                self.assertFalse((self.base / f"capture-blocked-{case}").exists())
                self.assertIn("COUNTS=1,0,0", output)

    def test_claude_reinstall_cannot_overlap_a_timed_out_installer(self):
        child = self.base / "retry-child.sh"
        child.write_text(r'''#!/bin/bash
trap '' TERM
printf '%s\n' "$BASHPID" >> "$TEST_ROOT/children"
sleep 3
printf 'late-child-write\n' >> "$TEST_ROOT/events"
cp "$TEST_ROOT/broken" "$TEST_ROOT/bin/fixturetool"
''')
        self.write_installer(r'''
if [[ -r "$TEST_ROOT/children" ]]; then
    while read -r child_pid; do
        if [[ -r "/proc/$child_pid/stat" ]]; then
            read -r child_stat < "/proc/$child_pid/stat"
            child_state="${child_stat##*) }"
            case "$child_state" in Z\ *|X\ *) ;; *) printf 'overlapping-installers\n' >> "$TEST_ROOT/events" ;; esac
        fi
    done < "$TEST_ROOT/children"
fi
/bin/bash "$TEST_ROOT/retry-child.sh" &
wait
''')
        output = self.shell(r'''
UPDATE_AGENTS=true
update_binary_path() { [[ "$1" == claude ]] && printf '%s\n' "$TEST_ROOT/bin/fixturetool"; }
update_binary_exists() { return 1; }
capture_version_before() { return 0; }
capture_version_after() { return 1; }
update_install_agy_locked_launchers() { return 0; }
update_agents
printf 'SUCCESS=%s FAILURES=%s PINS=%s\n' "$SUCCESS_COUNT" "$FAIL_COUNT" "${#UPDATE_PIN_FAILURES[@]}"
''', timeout=15, TEST_TOOL="claude", CLAUDE_INSTALLER_TIMEOUT="1", UPDATE_CMD_TIMEOUT="10s")
        pids = [int(pid) for pid in (self.base / "children").read_text().splitlines()]
        self.assertEqual(len(pids), 2)
        self.assertTrue(all(not self.process_is_running(pid) for pid in pids))
        time.sleep(2.2)
        self.assertEqual(self.events(), ["download", "execute", "download", "execute"])
        self.assertEqual(self.active.read_bytes(), self.old)
        self.assertIn("SUCCESS=0 FAILURES=1 PINS=0", output)


AGENT_MAIL_DEADLINE_COMMON = ROLLBACK_COMMON + r'''
UPDATE_STACK=true
ABORT_ON_FAILURE="${TEST_ABORT:-false}"
DRY_RUN="${TEST_DRY_RUN:-false}"
update_ensure_minisign() { return 0; }
update_target_user() { printf '%s\n' fixture; }
update_target_home() { printf '%s\n' "$HOME"; }
update_run_in_target_context() (
    local assignment="" assignments="$1"
    shift
    while IFS= read -r assignment; do
        [[ -z "$assignment" ]] || export "$assignment"
    done <<< "$assignments"
    TEST_TARGET_CONTEXT=target "$@"
)
update_private_installer_tmpdir() {
    printf 'private-tmp\n' >> "$TEST_ROOT/events"
    mktemp -d "$TEST_ROOT/private.XXXXXX"
}
update_remove_target_installer_tmpdir() {
    [[ "$1" == mcp_agent_mail ]] || return 97
    # The child and its sleep process retain this lock until they exit. Probe
    # the owned resource, not /proc/<pid>: /proc may expose a different PID
    # namespace from the one in which Bash reports BASHPID.
    if [[ -r "$TEST_ROOT/child.pid" ]] && ! flock -n "$TEST_ROOT/child.lock" true; then
        printf 'child-alive-at-cleanup\n' >> "$TEST_ROOT/events"
    fi
    printf 'tmp-cleanup\n' >> "$TEST_ROOT/events"
    # Retain the fixture contents while observing the real cleanup call/order.
    mv -- "$2" "$2.retained"
}
rm() {
    local path=""
    for path in "$@"; do
        if [[ "$path" == "$TEST_ROOT"/stage.* && -f "$path" ]]; then
            printf 'script-cleanup\n' >> "$TEST_ROOT/events"
            mv -- "$path" "$path.retained"
        fi
    done
}
update_source_stack_lib() { return 0; }
_stack_repair_agent_mail_cli_symlink() { printf 'repair\n' >> "$TEST_ROOT/events"; }
_stack_configure_agent_mail_service() { printf 'configure\n' >> "$TEST_ROOT/events"; }
_stack_wait_for_agent_mail_health() { printf 'health\n' >> "$TEST_ROOT/events"; }
# Agent Mail uses the real dispatch, verifier, logging, interpreter and timeout.
# Only APR retains run_cmd to mark continued execution; unrelated updates do
# not spend the fixture's watchdog budget logging dozens of inert commands.
fixture_run_cmd_definition="$(declare -f run_cmd)"
eval "${fixture_run_cmd_definition/run_cmd ()/agent_mail_fixture_run_cmd ()}"
run_cmd() {
    if [[ "$1" == APR ]]; then agent_mail_fixture_run_cmd "$@"; fi
    return 0
}
capture_version_before() { :; }
capture_version_after() { return 1; }
update_binary_exists() { return 1; }
update_run_verified_installer() {
    if [[ "$1" == apr ]]; then printf 'apr\n' >> "$TEST_ROOT/events"; fi
    return 0
}
update_run_verified_installer_with_env() { return 0; }
update_run_verified_installer_or_existing_on_transient() { return 0; }
update_run_verified_installer_with_target_tmpdir_or_existing_on_transient() { return 0; }
update_run_slb_verified_install() { return 0; }
update_run_fsfs_installer() { return 0; }
'''


class AgentMailDeadlineTests(unittest.TestCase):
    """Run Agent Mail's real update branch with a verified, inert installer.

    Account switching, private-directory removal and service operations are
    fixture boundaries. Interpreter lifetime, descendants, verification,
    argument/environment forwarding and failure accounting run as production.
    """

    def setUp(self):
        self.base = Path(tempfile.mkdtemp(prefix="acfs-agent-mail-deadline-"))
        self.installer = self.base / "installer.sh"
        self.env = {
            "PATH": "/usr/bin:/bin", "HOME": str(self.base),
            "TARGET_HOME": str(self.base), "TEST_ROOT": str(self.base),
            "REPO_ROOT": str(ROOT), "TMPDIR": str(self.base),
            "TEST_TOOL": "mcp_agent_mail", "NO_COLOR": "1",
            "ACFS_INTERACTIVE": "false", "UPDATE_CMD_TIMEOUT": "5s",
            "UPDATE_TEST_LIBRARY": os.environ.get("ACFS_UPDATE_TEST_LIBRARY", str(ROOT / "scripts/lib/update.sh")),
        }
        self.shell_count = 0
        self.write_installer("")

    def write_installer(self, body):
        self.installer.write_text(r'''#!/bin/bash
set -eu
printf 'execute\n' >> "$TEST_ROOT/events"
printf '%s\n' "$AM_INSTALL_SKIP_MCP_SETUP" "$AM_INSTALL_SKIP_REMOTE_HTTP_READINESS" \
    "$TMPDIR" "$TEST_TARGET_CONTEXT" "$(stat -c %a "$0")" "$@" > "$TEST_ROOT/context"
if IFS= read -r caller_input; then
    printf 'stdin-open\n' >> "$TEST_ROOT/events"
else
    printf 'stdin-closed\n' >> "$TEST_ROOT/events"
fi
''' + body + "\n")

    def shell(self, setup="", *, code=0, **env):
        self.shell_count += 1
        output_path = self.base / f"shell-{self.shell_count}.log"
        command = (AGENT_MAIL_DEADLINE_COMMON + setup + '\nupdate_stack\n'
                   'printf "FAILURES=%s\\n" "$FAIL_COUNT"\nprint_summary\n')
        with output_path.open("w") as output_file:
            process = subprocess.Popen(
                ["/bin/bash", "--noprofile", "--norc", "-c", command],
                env=self.env | {"TEST_PIN": hashlib.sha256(self.installer.read_bytes()).hexdigest()} | env,
                stdin=subprocess.PIPE, stdout=output_file, stderr=subprocess.STDOUT,
                start_new_session=True,
            )
            try:
                process.communicate(input=b"caller input must not reach the installer\n", timeout=15)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.communicate(timeout=3)
                self.fail(f"Agent Mail fixture exceeded 15s; artifacts: {self.base}")
        output = output_path.read_text()
        self.assertEqual(process.returncode, code, output + f"\nArtifacts: {self.base}")
        return output

    def events(self):
        path = self.base / "events"
        return path.read_text().splitlines() if path.exists() else []

    def assert_failed_without_service_changes(self, output, *, aborted=False):
        events = self.events()
        self.assertIn("tmp-cleanup", events)
        self.assertIn("script-cleanup", events)
        self.assertNotIn("stdin-open", events)
        for operation in ("repair", "configure", "health"):
            self.assertNotIn(operation, events)
        self.assertIn("installer failed (exit 137)", output)
        self.assertNotIn("Success: MCP Agent Mail", (self.base / "update.log").read_text())
        if aborted:
            self.assertNotIn("apr", events)
            self.assertIn("Aborting due to failure (--abort-on-failure)", output)
        else:
            self.assertGreater(events.index("apr"), events.index("script-cleanup"))
            self.assertIn("FAILURES=1", output)
            self.assertIn("Partial failure", output)

    def test_success_preserves_target_environment_arguments_stdin_and_cleanup(self):
        output = self.shell()
        context = (self.base / "context").read_text().splitlines()
        self.assertEqual(context[:2], ["1", "1"])
        self.assertEqual(context[3:], ["target", "755", "--dest", str(self.base / "mcp_agent_mail"),
                                      "--yes", "--no-service", "--force"])
        self.assertFalse(Path(context[2]).exists())
        self.assertTrue(Path(context[2] + ".retained").is_dir())
        self.assertEqual(self.events(), ["download", "private-tmp", "execute", "stdin-closed",
                                         "script-cleanup", "tmp-cleanup", "repair", "configure", "health", "apr"])
        self.assertIn("FAILURES=0", output)

    def test_fractional_deadline_fails_without_service_changes_and_continues_stack(self):
        self.write_installer('sleep 2\nprintf "finished\\n" >> "$TEST_ROOT/events"')
        output = self.shell(UPDATE_CMD_TIMEOUT="0.2s")
        self.assert_failed_without_service_changes(output)
        self.assertNotIn("finished", self.events())

    def test_deadline_cleans_up_before_abort_on_failure(self):
        self.write_installer('sleep 2\nprintf "finished\\n" >> "$TEST_ROOT/events"')
        output = self.shell(code=1, UPDATE_CMD_TIMEOUT="0.2s", TEST_ABORT="true")
        self.assert_failed_without_service_changes(output, aborted=True)

    def test_invalid_deadlines_fail_before_download_or_temporary_directory(self):
        for duration in ("0", "0.0s", "-1", "invalid", "1ms",
                         "0." + "0" * 400 + "1s", "9" * 400 + "d"):
            with self.subTest(duration=duration):
                output = self.shell(UPDATE_CMD_TIMEOUT=duration)
                self.assertIn("cannot enforce verified installer deadline", output)
                self.assertIn("FAILURES=1", output)
                self.assertTrue(all(event == "apr" for event in self.events()), self.events())
                self.assertEqual(list(self.base.glob("stage.*")), [])

    def test_missing_trusted_timeout_or_bash_fails_before_download(self):
        for missing in ("timeout", "bash"):
            with self.subTest(missing=missing):
                output = self.shell(r'''
# Validate the real checkpoint and module scope before injecting a missing
# interpreter at the installer-deadline boundary exercised by this test.
update_load_module_selection
update_system_binary_path() {
    [[ "$1" != "$TEST_MISSING_SYSTEM_COMMAND" ]] || return 1
    if [[ -x "/usr/bin/$1" ]]; then printf '/usr/bin/%s\n' "$1"; else printf '/bin/%s\n' "$1"; fi
}
''', TEST_MISSING_SYSTEM_COMMAND=missing)
                self.assertIn("trusted timeout and bash are required", output)
                self.assertIn("FAILURES=1", output)
                self.assertTrue(all(event == "apr" for event in self.events()), self.events())

    def test_dry_run_does_not_require_or_execute_installer_deadline(self):
        output = self.shell(UPDATE_CMD_TIMEOUT="0", TEST_DRY_RUN="true")
        self.assertEqual(self.events(), [])
        self.assertIn("FAILURES=0", output)

    def assert_deadline_stops_descendants_before_cleanup(self, parent_ignores_term):
        child = self.base / "child.sh"
        child.write_text('#!/bin/bash\ntrap "" TERM\nexec 8> "$TEST_ROOT/child.lock"\nflock -x 8\n'
                         'printf "%s\\n" "$BASHPID" > "$TEST_ROOT/child.pid"\n'
                         'sleep 2\nprintf "late-child-write\\n" >> "$TEST_ROOT/events"\n')
        trap = "trap '' TERM" if parent_ignores_term else "trap 'exit 0' TERM"
        self.write_installer(trap + '\n/bin/bash "$TEST_ROOT/child.sh" &\nwait\n')
        try:
            output = self.shell(UPDATE_CMD_TIMEOUT="1s")
            self.assert_failed_without_service_changes(output)
            self.assertTrue((self.base / "child.pid").exists(), "child never reached its lifetime lock")
            with (self.base / "child.lock").open("r") as lifetime_lock:
                fcntl.flock(lifetime_lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            time.sleep(1.2)
            self.assertNotIn("child-alive-at-cleanup", self.events())
            self.assertNotIn("late-child-write", self.events())
        finally:
            pid_file = self.base / "child.pid"
            if pid_file.exists():
                pid = int(pid_file.read_text())
                try:
                    os.kill(pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass

    def test_deadline_kills_term_resistant_parent_and_child_before_cleanup(self):
        self.assert_deadline_stops_descendants_before_cleanup(parent_ignores_term=True)

    def test_deadline_kills_child_even_when_parent_would_exit_on_term(self):
        self.assert_deadline_stops_descendants_before_cleanup(parent_ignores_term=False)


GROK_UPDATE_CONTEXT = COMMON + r'''
KNOWN_INSTALLERS[grok]='https://fixture.invalid/grok-installer.sh'
update_target_user() { printf '%s\n' fixture; }
update_current_user() { printf '%s\n' "${TEST_CURRENT_USER:-fixture}"; }
update_target_home() { printf '%s\n' "$TARGET_HOME"; }
update_preferred_user_bin_dir() { printf '%s\n' "$ACFS_BIN_DIR"; }
update_private_installer_tmpdir() { return 0; }
update_tool_latest_release_tag() { return 1; }
# Host account switching is the boundary fixture. Commands, environment
# isolation, bounded execution, and ownership checks still run the real code.
update_run_in_target_context() {
    shift
    (
        cd "$TARGET_HOME" || exit 1
        export HOME="$TARGET_HOME"
        export PATH="$ACFS_BIN_DIR:$HOME/.grok/bin:/usr/bin:/bin"
        "$@"
    )
}
'''


GROK_MANIFEST_CONTEXT = r'''
source "$REPO_ROOT/scripts/generated/doctor_checks.sh"
source "$REPO_ROOT/scripts/generated/manifest_index.sh"
# Use a fixture account without creating or changing a real system user.
run_as_target() { "$@"; }
_acfs_resolve_target_home() { printf '%s\n' "$TARGET_HOME"; }
acfs_generated_resolve_current_user() { printf '%s\n' "$TARGET_USER"; }
export PATH="$ACFS_BIN_DIR:$HOME/.grok/bin:/usr/bin:/bin"
for operation in installed skip resume; do
    status=1
    case "$operation" in
        installed) if acfs_module_is_installed agents.grok; then status=0; fi ;;
        skip) if acfs_should_skip_module agents.grok; then status=0; fi ;;
        resume) if acfs_verify_module_commands agents.grok; then status=0; fi ;;
    esac
    printf '%s=%s\n' "$operation" "$status"
done
found=false
for entry in "${MANIFEST_CHECKS[@]}"; do
    IFS=$'\t' read -r id desc cmd req_flag run_as <<< "$entry"
    [[ "$id" == agents.grok ]] || continue
    found=true
    cmd="$(printf '%b' "$cmd")"
    status=0
    run_manifest_check_command "$run_as" "$cmd" || status=$?
    printf 'doctor=%s\n' "$status"
done
[[ "$found" == true ]]
'''


class GrokOwnershipTests(unittest.TestCase):
    """Command identity is a prerequisite to execution, not payload provenance.

    The executable fixtures deliberately print plausible versions. A decoy
    therefore passes the old version/help probe, but must never be invoked by
    the ownership guard or accepted as a working Grok installation.
    """

    def setUp(self):
        self.base = Path(tempfile.mkdtemp(prefix="acfs-grok-ownership-"))
        self.home = self.base / "target home"
        self.bin = self.home / ".local/bin"
        self.bin.mkdir(parents=True)
        machine = os.uname().machine
        arch = {"x86_64": "x86_64", "amd64": "x86_64",
                "aarch64": "aarch64", "arm64": "aarch64"}.get(machine)
        if os.uname().sysname != "Linux" or arch is None:
            self.skipTest("Grok ownership fixtures require a supported Linux architecture")
        self.payload = self.home / ".grok/downloads" / f"grok-linux-{arch}"
        self.decoy = self.base / "cursor-shim"
        self.program(self.decoy, "decoy")
        self.installer = self.base / "installer.sh"
        self.write_installer("")
        self.env = {
            "PATH": f"{self.bin}:/usr/bin:/bin", "HOME": str(self.home),
            "TARGET_HOME": str(self.home), "TARGET_USER": "fixture",
            "ACFS_BIN_DIR": str(self.bin), "TEST_ROOT": str(self.base),
            "REPO_ROOT": str(ROOT), "TMPDIR": str(self.base),
            "XDG_STATE_HOME": str(self.base / "state"),
            "UPDATE_TEST_LIBRARY": os.environ.get("ACFS_UPDATE_TEST_LIBRARY", str(ROOT / "scripts/lib/update.sh")),
            "NO_COLOR": "1", "ACFS_INTERACTIVE": "false",
            "TEST_PIN": hashlib.sha256(self.installer.read_bytes()).hexdigest(),
        }

    def program(self, path, event):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("#!/bin/bash\n"
                        f"printf '{event}:%s\\n' \"$*\" >> {shlex.quote(str(self.base / 'events'))}\n"
                        "printf 'grok fixture 1.0.0\\n'\n")
        path.chmod(0o755)

    def write_installer(self, commands):
        self.installer.write_text("#!/bin/bash\nset -eu\n"
                                  f"printf 'execute\\n' >> {shlex.quote(str(self.base / 'events'))}\n"
                                  + commands + "\n")

    def install_payload(self, *, bind=True, directory=None):
        self.program(self.payload, "payload")
        if bind:
            return self.bind(self.payload, directory=directory)
        return self.payload

    def bind(self, target, *, directory=None, name="grok", relative=False):
        directory = directory or self.bin
        directory.mkdir(parents=True, exist_ok=True)
        link = directory / name
        link.symlink_to(os.path.relpath(target, directory) if relative else target)
        return link

    def switch_record(self, state="active", *, directory=None):
        directory = directory or self.home / ".cursor"
        directory.mkdir(parents=True, exist_ok=True)
        path = directory / "grok-switch.json"
        path.write_text(json.dumps({"schema": 1, "state": state}))
        return path

    def shell(self, body, *, code=0, context="security", real_recovery=False, **env):
        prefix = {
            "security": 'set -euo pipefail\nsource "$REPO_ROOT/scripts/lib/security.sh"\n',
            "update": GROK_UPDATE_CONTEXT,
            "manifest": 'set -euo pipefail\n',
        }[context]
        if real_recovery:
            # Retain the real recovery functions before COMMON installs its
            # acquisition-order event stubs. Only these tests exercise actual
            # snapshots and restoration; all host/network boundaries stay fake.
            prefix = r'''
source "$UPDATE_TEST_LIBRARY"
grok_recovery_source="$(declare -f update_snapshot_tool_binary update_verify_tool_or_rollback)"
''' + prefix + '\neval "$grok_recovery_source"\n'
        result = subprocess.run(["/bin/bash", "--noprofile", "--norc", "-c", prefix + body],
                                env=self.env | env, text=True, capture_output=True, timeout=25)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, code, output + "\nArtifacts: " + str(self.base))
        return output

    def events(self):
        path = self.base / "events"
        return path.read_text().splitlines() if path.exists() else []

    def test_fresh_preflight_allows_install_but_does_not_claim_readiness(self):
        self.shell("acfs_grok_check preflight")
        self.shell("acfs_grok_check ready", code=1)
        self.assertEqual(self.events(), [])

    def test_bound_payload_passes_without_running_a_version_probe(self):
        self.install_payload(bind=False)
        self.bind(self.payload, relative=True)
        self.switch_record("inactive")
        self.shell("acfs_grok_check preflight; acfs_grok_check ready")
        self.assertEqual(self.events(), [])

    def test_custom_primary_bin_and_home_with_spaces_are_supported(self):
        custom_bin = self.home / "custom tools/bin"
        self.install_payload(directory=custom_bin)
        self.shell("acfs_grok_check preflight; acfs_grok_check ready",
                   ACFS_BIN_DIR=str(custom_bin), PATH=f"{custom_bin}:/usr/bin:/bin")
        self.assertEqual(self.events(), [])

    def test_unrelated_grok_is_not_executed_or_replaced(self):
        self.install_payload(bind=False)
        link = self.bind(self.decoy)
        self.shell("acfs_grok_check preflight", code=1)
        self.shell("acfs_grok_check ready", code=1)
        self.assertEqual(link.readlink(), self.decoy)
        self.assertEqual(self.events(), [])

    def test_conflicting_agent_command_blocks_before_install(self):
        self.install_payload()
        link = self.bind(self.decoy, name="agent")
        self.shell("acfs_grok_check preflight", code=1)
        self.assertEqual(link.readlink(), self.decoy)
        self.assertEqual(self.events(), [])

    def self_update_payload(self, directory=None, name=None):
        directory = directory or self.payload.parent
        path = directory / (name or self.payload.name.replace("grok-linux-", "grok-1.0.92-linux-"))
        self.program(path, "self-update-payload")
        return path

    def test_grok_self_update_layout_is_owned_and_ready(self):
        # `grok update` leaves grok-<version>-linux-<arch> beside the installer
        # payload and repoints ~/.grok/bin; the fleet ran this layout nightly.
        self.install_payload(bind=False)
        release = self.self_update_payload()
        grok_bin = self.home / ".grok/bin"
        self.bind(release, directory=grok_bin, relative=True)
        self.bind(release, directory=grok_bin, name="agent", relative=True)
        self.bind(release)
        self.shell("acfs_grok_check preflight; acfs_grok_check ready")
        self.assertEqual(self.events(), [])

    def test_self_update_name_outside_grok_downloads_is_a_conflict(self):
        self.install_payload(bind=False)
        release = self.self_update_payload(directory=self.base / "elsewhere")
        link = self.bind(release)
        self.shell("acfs_grok_check preflight", code=1)
        self.shell("acfs_grok_check ready", code=1)
        self.assertEqual(link.readlink(), release)
        self.assertEqual(self.events(), [])

    def test_foreign_program_inside_grok_downloads_is_a_conflict(self):
        self.install_payload(bind=False)
        foreign = self.self_update_payload(name="cursor-agent")
        link = self.bind(foreign, name="agent")
        self.shell("acfs_grok_check preflight", code=1)
        self.assertEqual(link.readlink(), foreign)
        self.assertEqual(self.events(), [])

    def test_dangling_grok_link_is_not_treated_as_an_empty_slot(self):
        link = self.bind(self.base / "missing-cursor-shim")
        self.shell("acfs_grok_check preflight", code=1)
        self.assertEqual(link.readlink(), self.base / "missing-cursor-shim")
        self.assertEqual(self.events(), [])

    def test_payload_symlink_cannot_establish_command_identity(self):
        self.payload.parent.mkdir(parents=True)
        self.payload.symlink_to(self.decoy)
        self.bind(self.payload)
        self.shell("acfs_grok_check ready", code=1)
        self.assertEqual(self.events(), [])

    def test_payload_without_command_binding_is_not_ready(self):
        self.install_payload(bind=False)
        self.shell("acfs_grok_check ready", code=1)
        self.assertEqual(self.events(), [])

    def test_pending_cursor_switch_blocks_even_with_correct_payload_link(self):
        self.install_payload()
        self.switch_record("pending")
        self.shell("acfs_grok_check preflight", code=1)
        self.shell("acfs_grok_check ready", code=1)
        self.assertEqual(self.events(), [])

    def test_ambiguous_cursor_record_blocks_without_touching_commands(self):
        self.install_payload()
        record = self.switch_record("active")
        record.write_text('{"schema":1,"state":')
        self.shell("acfs_grok_check preflight", code=1)
        self.assertEqual(record.read_text(), '{"schema":1,"state":')
        self.assertEqual(self.events(), [])

    def test_skip_resume_and_generated_doctor_accept_bound_payload(self):
        self.install_payload()
        output = self.shell(GROK_MANIFEST_CONTEXT, context="manifest")
        for operation in ("installed", "skip", "resume", "doctor"):
            self.assertIn(f"{operation}=0", output)
        self.assertEqual(self.events(), ["payload:--version"] * 3)

    def test_skip_resume_and_generated_doctor_reject_competing_command(self):
        self.install_payload(bind=False)
        self.bind(self.decoy)
        output = self.shell(GROK_MANIFEST_CONTEXT, context="manifest")
        for operation in ("installed", "skip", "resume", "doctor"):
            self.assertIn(f"{operation}=1", output)
        self.assertEqual(self.events(), [])

    def test_explicit_generated_install_rejects_conflict_before_acquisition(self):
        self.bind(self.decoy)
        self.shell(r'''
            source "$REPO_ROOT/scripts/generated/install_agents.sh"
            run_as_target() { "$@"; }
            acfs_require_contract() { return 0; }
            acfs_generated_ensure_selection() { return 0; }
            should_run_module() { return 0; }
            acfs_module_explicitly_selected() { return 0; }
            acfs_security_init() { printf 'acquisition\n' >> "$TEST_ROOT/events"; return 1; }
            acfs_generated_install_agents_grok
        ''', code=1, context="manifest")
        self.assertEqual(self.events(), [])

    def test_updater_rejects_conflict_before_download_snapshot_or_execution(self):
        self.install_payload(bind=False)
        self.bind(self.decoy)
        output = self.shell('run_cmd "Grok CLI" update_run_verified_installer grok; result', context="update")
        self.assertIn("COUNTS=0,0,1,0", output)
        self.assertEqual(self.events(), [])

    def test_updater_same_account_honors_configured_cursor_switch(self):
        custom = self.base / "custom cursor"
        self.switch_record(directory=custom)
        self.shell("update_run_verified_installer grok", code=1, context="update",
                   CURSOR_CONFIG_DIR=str(custom))
        self.assertEqual(self.events(), [])

    def test_updater_other_account_does_not_inherit_callers_cursor_switch(self):
        custom = self.base / "caller cursor"
        self.switch_record(directory=custom)
        self.install_payload()
        self.shell("update_run_verified_installer grok", context="update",
                   CURSOR_CONFIG_DIR=str(custom), TEST_CURRENT_USER="other")
        self.assertEqual(self.events(), ["download", "snapshot", "execute", "smoke"])

    def test_updater_successful_installer_cannot_claim_competing_command(self):
        self.install_payload()
        grok = self.bin / "grok"
        self.write_installer(f"mv -- {shlex.quote(str(grok))} {shlex.quote(str(self.base / 'previous-link'))}\n"
                             f"ln -s -- {shlex.quote(str(self.decoy))} {shlex.quote(str(grok))}")
        pin = hashlib.sha256(self.installer.read_bytes()).hexdigest()
        output = self.shell('run_cmd "Grok CLI" update_run_verified_installer grok; result',
                            context="update", real_recovery=True, TEST_PIN=pin)
        self.assertIn("COUNTS=0,0,1,0", output)
        self.assertEqual(self.events(), ["download", "execute"])
        self.assertEqual(grok.readlink(), self.decoy)
        self.assertTrue(Path(str(self.payload) + ".prev").is_file())
        self.assertNotIn("ROLLED BACK", (self.base / "update.log").read_text())

    def check_payload_recovery(self, damage):
        grok = self.install_payload()
        original = self.payload.read_bytes()
        self.write_installer(damage)
        pin = hashlib.sha256(self.installer.read_bytes()).hexdigest()
        output = self.shell('run_cmd "Grok CLI" update_run_verified_installer grok; result; '
                            'update_check_grok_command ready',
                            context="update", real_recovery=True, TEST_PIN=pin)
        self.assertIn("COUNTS=0,0,1,0", output)
        self.assertEqual(self.payload.read_bytes(), original)
        self.assertTrue(os.access(self.payload, os.X_OK))
        self.assertEqual(grok.readlink(), self.payload)
        self.assertIn("ROLLED BACK", (self.base / "update.log").read_text())
        self.assertEqual(self.events(), ["download", "execute", "payload:--version"])

    def test_updater_restores_genuine_payload_that_lost_executable_mode(self):
        self.check_payload_recovery(f"chmod 0644 -- {shlex.quote(str(self.payload))}")

    def test_updater_restores_missing_payload_without_replacing_command_link(self):
        self.check_payload_recovery(f"mv -- {shlex.quote(str(self.payload))} "
                                    f"{shlex.quote(str(self.base / 'displaced-payload'))}")

    def test_updater_snapshot_does_not_follow_existing_backup_symlink(self):
        self.install_payload()
        backup = Path(str(self.payload) + ".prev")
        backup.symlink_to(self.decoy)
        original_decoy = self.decoy.read_bytes()
        output = self.shell('update_snapshot_tool_binary grok; '
                            'printf "SNAPSHOT=%s\\n" "$UPDATE_ROLLBACK_PREV_PATH"',
                            context="update", real_recovery=True)
        self.assertIn("SNAPSHOT=\n", output)
        self.assertEqual(backup.readlink(), self.decoy)
        self.assertEqual(self.decoy.read_bytes(), original_decoy)
        self.assertEqual(self.events(), [])

    def test_updater_rejects_relative_config_from_newline_caller_directory(self):
        caller_dir = self.base / "caller\nworkspace"
        caller_dir.mkdir()
        for selector in ("CURSOR_CONFIG_DIR", "XDG_CONFIG_HOME"):
            with self.subTest(selector=selector):
                self.shell('cd -- "$TEST_CALLER_DIR"\n'
                           'update_grok_target_env > "$TEST_ROOT/grok-target-env"',
                           code=1, context="update", TEST_CALLER_DIR=str(caller_dir),
                           **{selector: "config"})
                self.assertEqual((self.base / "grok-target-env").read_bytes(), b"")
        self.assertEqual(self.events(), [])

    def test_updater_rejects_raw_config_selector_with_trailing_newline(self):
        for selector in ("CURSOR_CONFIG_DIR", "XDG_CONFIG_HOME"):
            with self.subTest(selector=selector):
                self.shell('update_grok_target_env > "$TEST_ROOT/grok-target-env"',
                           code=1, context="update", **{selector: str(self.base / "config") + "\n"})
                self.assertEqual((self.base / "grok-target-env").read_bytes(), b"")
        self.assertEqual(self.events(), [])

    def test_updater_version_probe_never_executes_competing_grok(self):
        self.install_payload(bind=False)
        self.bind(self.decoy)
        output = self.shell("get_version grok", context="update")
        self.assertIn("unknown", output)
        self.assertEqual(self.events(), [])

    def test_updater_checksum_refusal_remains_distinct_from_ownership_failure(self):
        self.install_payload()
        output = self.shell('run_cmd "Grok CLI" update_run_verified_installer grok; result',
                            context="update", TEST_PIN="1" * 64)
        self.assertIn("COUNTS=0,0,1,1", output)
        self.assertEqual(self.events(), ["download", "refresh"])


class OpenCodeRepairTests(unittest.TestCase):
    """Run the agent dispatcher and real pin, account, smoke, and rollback code."""

    INSTALLER = r'''#!/bin/bash
set -eu
printf 'install:%s\n' "$*" >> "$TEST_ROOT/events"
# The pinned installer consults the active command before installing, and
# normally modifies shell startup files unless explicitly told not to.
if command -v opencode >/dev/null && [[ "$(opencode --version)" == 1.2.3 ]]; then
    exit 0
fi
[[ "$*" == --no-modify-path ]] || echo changed >> "$HOME/.bashrc"
mkdir -p "$HOME/.opencode/bin"
[[ "${TEST_ACTION:-}" != missing ]] || exit 0
cp "$TEST_ROOT/replacement" "$HOME/.opencode/bin/opencode"
chmod 755 "$HOME/.opencode/bin/opencode"
'''

    def setUp(self):
        self.base = Path(tempfile.mkdtemp(prefix="acfs-opencode-repair-"))
        self.home = self.base / "target home"
        self.acfs = self.home / ".acfs"
        self.acfs.mkdir(parents=True)
        self.payload = self.home / ".opencode/bin/opencode"
        self.command = self.home / "custom tools/opencode"
        (self.base / "installer.sh").write_text(self.INSTALLER)
        self.program(self.base / "replacement", r'''
case "${TEST_ACTION:-}" in
    broken) exit 42 ;;
    empty) exit 0 ;;
    hung) exec sleep 30 ;;
esac
printf '1.2.3\n'
''')

    @staticmethod
    def program(path, body):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("#!/bin/bash\n" + body + "\n")
        path.chmod(0o755)

    def dispatch(self, module="agents.opencode", **env):
        state = self.acfs / "state.json"
        state.write_text(json.dumps({
            "schema_version": 3, "mode": "safe", "target_user": "fixture",
            "target_home": str(self.home), "bin_dir": str(self.command.parent),
            "module_selection": {"schema_version": 1, "selected_modules": [module]},
        }))
        original = state.read_bytes()
        body = r'''
source "$UPDATE_TEST_LIBRARY"
real_helpers="$(declare -f update_run_in_target_context update_snapshot_tool_binary update_verify_tool_or_rollback update_tool_hold_details)"
''' + COMMON + r'''
eval "$real_helpers"
source "$REPO_ROOT/scripts/lib/state.sh"
_UPDATE_MANIFEST_INDEX="$REPO_ROOT/scripts/generated/manifest_index.sh"
update_current_user() { printf 'fixture\n'; }
update_getent_passwd_entry() { printf 'fixture:x:2001:2001:Fixture:%s:/bin/bash\n' "$TARGET_HOME"; }
KNOWN_INSTALLERS[opencode]="https://fixture.invalid/opencode.sh"
FORCE_MODE="${TEST_FORCE:-true}"
DRY_RUN="${TEST_DRY_RUN:-false}"
UPDATE_CMD_TIMEOUT=3
UPDATE_SMOKE_TIMEOUT=0.5
update_agents
result
'''
        result = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-c", body],
            env={
                "PATH": "/usr/bin:/bin", "HOME": str(self.home), "TARGET_USER": "fixture",
                "TARGET_HOME": str(self.home), "TEST_ROOT": str(self.base),
                "TMPDIR": str(self.base), "REPO_ROOT": str(ROOT),
                "TEST_PIN": hashlib.sha256(self.INSTALLER.encode()).hexdigest(),
                "UPDATE_TEST_LIBRARY": os.environ.get("ACFS_UPDATE_TEST_LIBRARY", str(ROOT / "scripts/lib/update.sh")),
            } | env, text=True, capture_output=True, cwd=self.base, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(state.read_bytes(), original)
        return result.stdout + result.stderr

    def events(self):
        path = self.base / "events"
        return path.read_text().splitlines() if path.exists() else []

    def test_force_binds_verified_payload_to_checkpoint_command_without_shell_edits(self):
        self.assertIn("COUNTS=1,5,0,0", self.dispatch())
        self.assertTrue(self.command.is_symlink())
        self.assertTrue(self.command.samefile(self.payload))
        self.assertEqual(subprocess.check_output(["opencode", "--version"], text=True,
                         env={"PATH": str(self.command.parent) + ":/usr/bin:/bin"}), "1.2.3\n")
        self.assertFalse((self.home / ".bashrc").exists())
        self.assertEqual(self.events(), ["download", "install:--no-modify-path"])

    def test_native_upgrade_restores_missing_public_command(self):
        self.program(self.payload, 'echo "$*" >> "$TEST_ROOT/events"\necho 1.2.3')
        self.assertIn("COUNTS=1,5,0,0", self.dispatch(TEST_FORCE="false"))
        self.assertTrue(self.command.samefile(self.payload))
        self.assertEqual(self.events().count("upgrade"), 1)
        self.assertNotIn("download", self.events())

    def test_force_replaces_broken_payload_without_launching_it(self):
        self.program(self.payload, 'echo old >> "$TEST_ROOT/events"\nexit 42')
        self.command.parent.mkdir()
        self.command.symlink_to(self.payload)
        self.assertIn("COUNTS=1,5,0,0", self.dispatch())
        self.assertTrue(self.command.samefile(self.payload))
        self.assertEqual(self.command.read_bytes(), (self.base / "replacement").read_bytes())
        self.assertEqual(self.events(), ["download", "install:--no-modify-path"])

    def test_force_cannot_report_an_unchanged_old_payload_as_reinstalled(self):
        self.program(self.payload, 'echo 0.9.0')
        before = self.payload.read_bytes()
        self.assertIn("COUNTS=0,5,1,0", self.dispatch(TEST_ACTION="missing"))
        self.assertEqual(self.payload.read_bytes(), before)
        self.assertFalse(self.command.is_symlink())
        self.assertIn("did not replace", (self.base / "update.log").read_text())

    def test_native_status_95_is_not_a_pin_refusal(self):
        self.program(self.payload, 'if [[ "$1" == upgrade ]]; then exit 95; fi\necho 1.2.3')
        self.assertIn("COUNTS=0,5,1,0", self.dispatch(TEST_FORCE="false"))
        self.assertFalse(self.command.is_symlink())
        self.assertEqual(self.events(), [])

    def test_force_does_not_certify_a_different_path_or_overwrite_a_collision(self):
        for case in ("other", "directory", "file", "link", "mise"):
            with self.subTest(case=case):
                self.setUp()
                other = self.home / ".local/bin/opencode"
                self.program(other, 'echo unrelated >> "$TEST_ROOT/events"\necho 1.2.3')
                if case == "directory":
                    self.command.mkdir(parents=True)
                if case == "link":
                    self.command.parent.mkdir()
                    self.command.symlink_to(other)
                if case in ("file", "mise"):
                    self.program(self.command, 'echo unrelated >> "$TEST_ROOT/events"\n' +
                                 ("exec mise x opencode" if case == "mise" else "echo 1.2.3"))
                output = self.dispatch(TEST_ACTION="missing")
                self.assertIn("COUNTS=0,6,0,0" if case == "mise" else "COUNTS=0,5,1,0", output)
                self.assertNotIn("unrelated", self.events())
                if case != "other":
                    self.assertEqual(self.events(), [])
                self.assertFalse(self.payload.exists())
                self.assertFalse(other.with_name("opencode.prev").exists())

    def test_failed_version_probe_restores_prior_payload_and_binding(self):
        for mode in ("broken", "empty", "hung"):
            with self.subTest(mode=mode):
                self.setUp()
                self.program(self.payload, 'echo 1.0.0')
                previous = self.payload.read_bytes()
                self.command.parent.mkdir()
                self.command.symlink_to(self.payload)
                self.assertIn("COUNTS=0,5,1,0", self.dispatch(TEST_ACTION=mode))
                self.assertIn("ROLLED BACK opencode", (self.base / "update.log").read_text())
                self.assertEqual(self.command.read_bytes(), previous)

    def test_selection_hold_preview_and_pin_refusal_precede_installation(self):
        for policy in ("excluded", "held", "preview", "pin"):
            with self.subTest(policy=policy):
                self.setUp()
                if policy == "held":
                    (self.acfs / "holds.yaml").write_text('holds:\n  opencode:\n    reason: "maintenance freeze"\n')
                output = self.dispatch(
                    "acfs.update" if policy == "excluded" else "agents.opencode",
                    TEST_DRY_RUN=str(policy == "preview").lower(),
                    **({"TEST_PIN": "1" * 64} if policy == "pin" else {}))
                self.assertIn({"excluded": "COUNTS=0,0,0,0", "pin": "COUNTS=0,5,1,1"}.get(
                    policy, "COUNTS=0,6,0,0"), output)
                self.assertEqual(self.events(), ["download", "refresh"] if policy == "pin" else [])
                self.assertFalse(self.command.parent.exists())
                self.assertFalse(self.payload.exists())


class ClaudeMigrationTests(unittest.TestCase):
    """The real agent dispatcher must retain Bun Claude until native readiness.

    Acquisition is file-backed and package operations are inert executables.
    Verification, the target HOME, command bindings and recovery are real. The
    target account is the current account with an isolated passwd-home fixture;
    these cases do not claim privileged account-switching coverage.
    """

    def fixture(self, *, binding="local", action="healthy", installer_exit=0,
                security=True, hold=False, backoff=False, dry_run=False, pin=None, cleanup_exit=0):
        base = Path(tempfile.mkdtemp(prefix="acfs-claude-migration-"))
        home, caller = base / "target", base / "caller"
        for folder in (home / ".local/bin", home / ".bun/bin", caller):
            folder.mkdir(parents=True, exist_ok=True)
        package = home / ".bun/install/global/node_modules/@anthropic-ai/claude-code"
        package.mkdir(parents=True)
        old = package / "cli.js"
        old.write_text('#!/bin/bash\nprintf "Claude Code 1.0.0 (Bun)\\n"\n')
        old.chmod(0o755)
        bun_command = home / ".bun/bin/claude"
        bun_command.symlink_to(old)
        native = home / ".local/bin/claude"
        active = bun_command
        if binding == "local":
            native.symlink_to(bun_command)
            active = native
        elif binding == "custom":
            active = home / "custom/bin/claude"
            active.parent.mkdir(parents=True)
            active.symlink_to(bun_command)
        bun = home / ".bun/bin/bun"
        bun.write_text(r'''#!/bin/bash
set -eu
if [[ "$*" == 'remove -g @anthropic-ai/claude-code' ]]; then
    printf 'remove:%s:%s\n' "$HOME" "${BUN_INSTALL:-unset}" >> "$TEST_ROOT/events"
    [[ "$TEST_CLEANUP_EXIT" == 0 ]] || exit "$TEST_CLEANUP_EXIT"
    mv "$HOME/.bun/install/global/node_modules/@anthropic-ai/claude-code" "$TEST_ROOT/retired-package"
elif [[ "${1:-}" == --version ]]; then
    printf '1.4.4\n'
fi
''')
        bun.chmod(0o755)
        payload = base / "native-payload"
        payload.write_text(r'''#!/bin/bash
printf 'native-probe:%s\n' "$HOME" >> "$TEST_ROOT/events"
if [[ "$TEST_ACTION" == broken ]]; then exit 17; fi
printf 'Claude Code 2.0.0 (native)\n'
''')
        payload.chmod(0o755)
        installer = base / "installer.sh"
        installer.write_text(r'''#!/bin/bash
set -eu
printf 'install:%s\n' "$HOME" >> "$TEST_ROOT/events"
if [[ "$TEST_ACTION" != unchanged ]]; then
    mkdir -p "$HOME/.local/share/claude/versions"
    cp "$TEST_ROOT/native-payload" "$HOME/.local/share/claude/versions/2.0.0"
    if [[ -e "$HOME/.local/bin/claude" || -L "$HOME/.local/bin/claude" ]]; then
        mv "$HOME/.local/bin/claude" "$TEST_ROOT/installer-displaced-command"
    fi
    ln -s "$HOME/.local/share/claude/versions/2.0.0" "$HOME/.local/bin/claude"
fi
exit "$TEST_INSTALLER_EXIT"
''')
        digest = hashlib.sha256(installer.read_bytes()).hexdigest()
        env = {
            "PATH": "/usr/bin:/bin", "HOME": str(caller), "TARGET_HOME": str(home),
            "TEST_HOME": str(home), "TEST_ROOT": str(base), "TMPDIR": str(base),
            "ACFS_HOME": str(home / ".acfs"), "ACFS_BIN_DIR": str(active.parent if binding == "custom" else native.parent),
            "REPO_ROOT": str(ROOT), "NO_COLOR": "1", "ACFS_INTERACTIVE": "false",
            "UPDATE_TEST_LIBRARY": os.environ.get("ACFS_UPDATE_TEST_LIBRARY", str(ROOT / "scripts/lib/update.sh")),
            "TEST_PIN": digest if pin is None else pin,
            "TEST_ACTION": action, "TEST_INSTALLER_EXIT": str(installer_exit),
            "TEST_SECURITY": str(security).lower(), "TEST_HOLD": str(hold).lower(),
            "TEST_BACKOFF": str(backoff).lower(),
            "TEST_DRY_RUN": str(dry_run).lower(), "TEST_CLEANUP_EXIT": str(cleanup_exit),
        }
        script = r'''
set -euo pipefail
source "$UPDATE_TEST_LIBRARY"
source "$REPO_ROOT/scripts/lib/security.sh"
UPDATE_AGENTS=true FORCE_MODE=true DRY_RUN="$TEST_DRY_RUN"
QUIET=true VERBOSE=false ABORT_ON_FAILURE=false
UPDATE_LOG_FILE="$TEST_ROOT/update.log"
UPDATE_CMD_TIMEOUT=5 UPDATE_SMOKE_TIMEOUT=2
update_target_home() { printf '%s\n' "$TEST_HOME"; }
update_require_security() { [[ "$TEST_SECURITY" == true ]]; }
get_checksum() { printf '%s\n' "$TEST_PIN"; }
KNOWN_INSTALLERS[claude]='https://fixture.invalid/installer.sh'
update_tool_hold_details() {
    [[ "$TEST_HOLD" == true ]] || return 1
    UPDATE_LAST_HOLD_TOOL=claude UPDATE_LAST_HOLD_DETAILS='fixture hold'
}
update_tool_rollback_backoff_details() {
    [[ "$TEST_BACKOFF" == true ]] || return 1
    UPDATE_LAST_BACKOFF_TOOL=claude UPDATE_LAST_BACKOFF_DETAILS='fixture backoff'
}
update_tool_latest_release_tag() { printf 'v2.0.0\n'; }
update_private_installer_tmpdir() { return 0; }
update_create_target_readable_temp_file() { mktemp "$TEST_ROOT/stage.XXXXXX"; }
acfs_download_to_file() { cat "$TEST_ROOT/installer.sh" > "$2"; }
acfs_refresh_loaded_checksums_from_remote() { return 1; }
# Retain captures and downloaded scripts. Package retirement is a fixture move.
rm() { :; }
# Exercise the actual Claude dispatch/run_cmd path without updating other agents.
original_run_cmd="$(declare -f run_cmd)"
eval "${original_run_cmd/run_cmd ()/migration_run_cmd ()}"
run_cmd() {
    if [[ "$1" == 'Claude Code'* ]]; then migration_run_cmd "$@"; fi
}
update_binary_exists() { return 1; }
update_install_agy_locked_launchers() { return 0; }
capture_version_before() { :; }
capture_version_after() { return 1; }
update_agents
printf 'COUNTS=%s,%s,%s\n' "$SUCCESS_COUNT" "$FAIL_COUNT" "${#UPDATE_PIN_FAILURES[@]}"
printf 'ACTIVE=%s\n' "$(update_binary_path claude 2>/dev/null || true)"
'''
        result = subprocess.run(["/bin/bash", "--noprofile", "--norc", "-c", script],
                                env=env, text=True, capture_output=True, timeout=30)
        output = result.stdout + result.stderr
        (base / "result.log").write_text(output)
        self.assertEqual(result.returncode, 0, output)
        return base, home, active, output

    def assert_original_works(self, home, active):
        result = subprocess.run([str(active), "--version"], capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("1.0.0 (Bun)", result.stdout)
        self.assertTrue((home / ".bun/install/global/node_modules/@anthropic-ai/claude-code/cli.js").exists())

    def test_checksum_refusal_preserves_package_and_active_binding(self):
        for binding in ("local", "bun", "custom"):
            with self.subTest(binding=binding):
                base, home, active, output = self.fixture(binding=binding, pin="1" * 64)
                self.assert_original_works(home, active)
                self.assertIn("CHECKSUM BLOCKED", output)
                self.assertFalse((base / "events").exists())

    def test_missing_security_preserves_existing_installation(self):
        base, home, active, _ = self.fixture(security=False)
        self.assert_original_works(home, active)
        self.assertFalse((base / "events").exists())

    def test_hold_preserves_existing_installation(self):
        base, home, active, _ = self.fixture(hold=True)
        self.assert_original_works(home, active)
        self.assertFalse((base / "events").exists())

    def test_backoff_preserves_existing_installation(self):
        base, home, active, _ = self.fixture(backoff=True)
        self.assert_original_works(home, active)
        self.assertFalse((base / "events").exists())
        self.assertIn("BACKOFF: fixture backoff", (base / "update.log").read_text())

    def test_executed_installer_cannot_impersonate_hold_or_backoff(self):
        for installer_exit in (93, 94):
            with self.subTest(installer_exit=installer_exit):
                base, home, active, output = self.fixture(action="broken", installer_exit=installer_exit)
                self.assert_original_works(home, active)
                self.assertNotIn("remove:", (base / "events").read_text())
                self.assertIn("[fail] Claude Code", output)
                self.assertNotIn("HELD:", output)
                self.assertNotIn("BACKOFF:", output)

    def test_failed_installer_restores_command_even_after_rebinding(self):
        for binding in ("local", "bun"):
            with self.subTest(binding=binding):
                base, home, active, output = self.fixture(binding=binding, installer_exit=17)
                self.assert_original_works(home, active)
                self.assertNotIn("remove:", (base / "events").read_text())
                self.assertIn("[fail] Claude Code", output)
                if binding == "bun":
                    self.assertFalse((home / ".local/bin/claude").exists())

    def test_broken_native_restores_working_bun_command(self):
        base, home, active, _ = self.fixture(action="broken")
        self.assert_original_works(home, active)
        self.assertNotIn("remove:", (base / "events").read_text())

    def test_noop_installer_cannot_remove_bun_or_claim_native_success(self):
        base, home, active, output = self.fixture(action="unchanged")
        self.assert_original_works(home, active)
        self.assertNotIn("remove:", (base / "events").read_text())
        self.assertIn("[fail] Claude Code", output)

    def test_success_verifies_native_before_target_context_cleanup(self):
        for binding in ("local", "bun", "custom"):
            with self.subTest(binding=binding):
                base, home, active, output = self.fixture(binding=binding)
                events = (base / "events").read_text().splitlines()
                removal = f"remove:{home}:{home}/.bun"
                self.assertIn(removal, events)
                self.assertLess(events.index(f"install:{home}"), events.index(removal))
                self.assertLess(events.index(f"native-probe:{home}"), events.index(removal))
                self.assertTrue((home / ".local/bin/claude").is_file())
                if binding == "custom":
                    self.assertEqual(active.resolve(), (home / ".local/bin/claude").resolve())
                self.assertNotIn("[fail] Claude Code", output)

    def test_cleanup_failure_keeps_native_and_old_package(self):
        base, home, _, output = self.fixture(cleanup_exit=17)
        self.assertTrue((home / ".local/bin/claude").is_file())
        self.assertTrue((home / ".bun/bin/claude").is_file())
        self.assertNotIn("[fail] Claude Code", output)
        self.assertIn("retained", (base / "update.log").read_text())

    def test_dry_run_does_not_install_remove_or_rebind(self):
        base, home, active, _ = self.fixture(dry_run=True)
        self.assert_original_works(home, active)
        self.assertFalse((base / "events").exists())
        self.assertEqual(list(home.glob(".acfs-claude-migration.*")), [])


class AgentMailReleaseContractTests(unittest.TestCase):
    """Verify actual release signatures with inert metadata transport.

    These immutable bytes came from the v0.3.40 GitHub release's SHA256SUMS
    and SHA256SUMS.minisig assets. No installer or release archive is fetched
    or executed. Crypto tests use the production public key and real Minisign;
    only the explicitly named manifest-syntax test bypasses signature checks.
    Set ACFS_TEST_MINISIGN to a local Minisign executable when it is not on PATH.
    """

    INSTALLER_URL = (
        "https://raw.githubusercontent.com/Dicklesworthstone/"
        "mcp_agent_mail_rust/refs/heads/main/install.sh"
    )
    INSTALLER_SHA = "3de2d65db5405432e56e28eddfd5046226fc8d2bedf53b7fb56a003aa9e88454"
    RELEASE_BASE = "https://github.com/Dicklesworthstone/mcp_agent_mail_rust/releases/download"
    PUBLIC_KEY = "RWTQGPeLsnm9G7VFdFWkkcRi3wJK/PqsYxWC+oLNN74W9IjBxRU1Xu70"
    MANIFEST = b"""4a2dfd568feffd235b7c2fe296138849e8c3c444561ec0d00f462b1a28fd6ef9  mcp-agent-mail-x86_64-pc-windows-msvc.zip
f07fec3c5cbf1664f8ee0bef0a4913c48e6ff1bd9a970c468ebd3653228ec6ee  mcp-agent-mail-x86_64-unknown-linux-gnu.tar.xz
f8381f01927805427b8f9f40b9033c7e4a2a68853b22bc258035a2b6392b9780  mcp-agent-mail-aarch64-unknown-linux-gnu.tar.xz
cd7784066ced9e53f52d20cd5785f5c785c05cd5a2d214a3165348eb67703c56  mcp-agent-mail-x86_64-unknown-linux-musl.tar.xz
9b410ac2ee38e25754efdf246cec69ea46ab9b88ea73aac01267ad38bf73a066  mcp-agent-mail-aarch64-apple-darwin.tar.xz
62a869ddde88adb51c7b65bb8185095a8a5bf01d097c66d30d0f327e0a8247dd  mcp-agent-mail-x86_64-apple-darwin.tar.xz
"""
    SIGNATURE = b"""untrusted comment: signature from minisign secret key
RUTQGPeLsnm9G40TN8B6XjKSQlqdAjqFXVp9Q7Rgi7POtAia3YyL9y230BuY37nh1sTqrarYVCMAkwwoVkBVp2wXK8UPYPrTCgU=
trusted comment: mcp_agent_mail_rust v0.3.40 SHA256SUMS
2o2SmHUoKOAoYJvU6w2yU7Arq7ltXAzBJIg7ReMbgAfH5Sn93HW3zVWHnOOfSSB8UbgUt82lLXLUPJ9a7AXKAA==
"""
    SHELL = r'''
source "$UPDATE_TEST_LIBRARY"
VERSION="$TEST_VERSION"
UPDATE_LOG_FILE="$TEST_ROOT/update.log"
update_system_binary_path() {
    case "$1" in
        minisign)
            [[ "$TEST_MINISIGN_AVAILABLE" == true ]] || return 1
            if [[ "$TEST_MANIFEST_SYNTAX_ONLY" == true ]]; then
                printf '%s\n' "$TEST_ROOT/syntax-verifier"
            else
                printf '%s\n' "$TEST_MINISIGN"
            fi
            ;;
        uname|getconf) printf '%s\n' "$TEST_ROOT/$1" ;;
        *) _update_early_system_binary_path "$@" ;;
    esac
}
update_create_target_readable_temp_file() {
    mktemp "$TEST_ROOT/$1.XXXXXX"
}
update_tool_latest_release_tag() {
    [[ "$1" == mcp_agent_mail ]] || return 1
    printf 'latest\n' >> "$TEST_EVENTS"
    printf '%s\n' "$TEST_LATEST"
}
update_curl() {
    local url="${!#}"
    printf '%s\n' "$url" >> "$TEST_EVENTS"
    case "$url" in
        https://github.com/Dicklesworthstone/mcp_agent_mail_rust/releases/download/*/SHA256SUMS)
            [[ "$TEST_NETWORK_FAIL" != manifest ]] || return 7
            cat -- "$TEST_MANIFEST"
            ;;
        https://github.com/Dicklesworthstone/mcp_agent_mail_rust/releases/download/*/SHA256SUMS.minisig)
            [[ "$TEST_NETWORK_FAIL" != signature ]] || return 7
            cat -- "$TEST_SIGNATURE"
            ;;
        *) return 64 ;;
    esac
}
# Keep staged evidence without replacing crypto, hashing, or manifest parsing.
rm() { :; }
release=(stale-contract stale-tag stale-url stale-hash)
rc=0
update_agent_mail_release_contract release "$TEST_INSTALLER_URL" "$TEST_INSTALLER_SHA" || rc=$?
printf 'RC=%s\nCOUNT=%s\n' "$rc" "${#release[@]}"
if (( ${#release[@]} )); then printf '%s\n' "${release[@]}"; fi
'''

    @classmethod
    def setUpClass(cls):
        minisign = os.environ.get("ACFS_TEST_MINISIGN") or shutil.which("minisign")
        if not minisign or not os.access(minisign, os.X_OK):
            raise unittest.SkipTest("real Minisign required; set ACFS_TEST_MINISIGN")
        cls.minisign = str(Path(minisign).resolve())

    def setUp(self):
        self.base = Path(tempfile.mkdtemp(prefix="acfs-agent-mail-contract-"))
        self.calls = 0
        (self.base / "SHA256SUMS").write_bytes(self.MANIFEST)
        (self.base / "SHA256SUMS.minisig").write_bytes(self.SIGNATURE)
        uname = self.base / "uname"
        uname.write_text('#!/bin/bash\ncase "$1" in\n'
                         '-s) printf "%s\\n" "$TEST_PLATFORM" ;;\n'
                         '-m) printf "%s\\n" "$TEST_ARCH" ;;\n'
                         '*) exit 1 ;;\nesac\n')
        uname.chmod(0o755)
        getconf = self.base / "getconf"
        getconf.write_text('#!/bin/bash\n[[ "$1" == GNU_LIBC_VERSION && -n "$TEST_GLIBC" ]] || exit 1\n'
                           'printf "glibc %s\\n" "$TEST_GLIBC"\n')
        getconf.chmod(0o755)
        syntax_verifier = self.base / "syntax-verifier"
        syntax_verifier.write_text("#!/bin/bash\n# Syntax test boundary only.\nexit 0\n")
        syntax_verifier.chmod(0o755)
        self.env = {
            "PATH": "/usr/bin:/bin", "HOME": str(self.base),
            "TARGET_HOME": str(self.base), "TEST_ROOT": str(self.base),
            "UPDATE_TEST_LIBRARY": os.environ.get("ACFS_UPDATE_TEST_LIBRARY", str(ROOT / "scripts/lib/update.sh")),
            "NO_COLOR": "1", "ACFS_INTERACTIVE": "false",
            "TEST_INSTALLER_URL": self.INSTALLER_URL, "TEST_INSTALLER_SHA": self.INSTALLER_SHA,
            "TEST_MANIFEST": str(self.base / "SHA256SUMS"),
            "TEST_SIGNATURE": str(self.base / "SHA256SUMS.minisig"),
            "TEST_VERSION": "v0.3.40", "TEST_LATEST": "v0.3.40",
            "TEST_PLATFORM": "Linux", "TEST_ARCH": "x86_64", "TEST_GLIBC": "2.39",
            "TEST_NETWORK_FAIL": "", "TEST_MINISIGN": self.minisign,
            "TEST_MINISIGN_AVAILABLE": "true", "TEST_MANIFEST_SYNTAX_ONLY": "false",
        }

    def contract(self, **env):
        self.calls += 1
        events_path = self.base / f"events-{self.calls}"
        result = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-c", self.SHELL],
            env=self.env | {"TEST_EVENTS": str(events_path)} | env,
            text=True, capture_output=True, timeout=20,
        )
        (self.base / f"result-{self.calls}.log").write_text(result.stdout + result.stderr)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        lines = result.stdout.splitlines()
        self.assertGreaterEqual(len(lines), 2, result.stdout + result.stderr)
        self.assertTrue(lines[0].startswith("RC="), result.stdout)
        self.assertTrue(lines[1].startswith("COUNT="), result.stdout)
        status, count = int(lines[0][3:]), int(lines[1][6:])
        values = lines[2:]
        self.assertEqual(len(values), count, result.stdout)
        events = events_path.read_text().splitlines() if events_path.exists() else []
        if status:
            # A failed lookup must clear an earlier caller-owned contract.
            self.assertEqual(values, [], result.stdout)
        else:
            self.assertEqual(count, 4, result.stdout)
        return status, values, events

    def variant(self, name, content):
        path = self.base / name
        path.write_bytes(content)
        return str(path)

    def test_real_signed_release_binds_installer_platform_and_exact_metadata(self):
        self.assertEqual(hashlib.sha256(self.MANIFEST).hexdigest(),
                         "c9ee4661ed6618273d5e3eadb5e5c3f59bf206c0d4cdda7c3c7949452d6c738e")
        self.assertEqual(hashlib.sha256(self.SIGNATURE).hexdigest(),
                         "1b8b99469499d056caacaa4c9345e269041cc4089de4b8608f045d8c91ad68e3")
        musl = ("x86_64-unknown-linux-musl", "cd7784066ced9e53f52d20cd5785f5c785c05cd5a2d214a3165348eb67703c56")
        glibc = ("x86_64-unknown-linux-gnu", "f07fec3c5cbf1664f8ee0bef0a4913c48e6ff1bd9a970c468ebd3653228ec6ee")
        for arch, libc, (target, digest) in (
            ("x86_64", "2.35", glibc), ("x86_64", "2.28", glibc), ("x86_64", "2.27", musl), ("x86_64", "", musl),
            ("aarch64", "2.39", ("aarch64-unknown-linux-gnu",
                                 "f8381f01927805427b8f9f40b9033c7e4a2a68853b22bc258035a2b6392b9780")),
        ):
            with self.subTest(arch=arch, libc=libc):
                status, values, events = self.contract(TEST_ARCH=arch, TEST_GLIBC=libc)
                self.assertEqual(status, 0)
                url = f"{self.RELEASE_BASE}/v0.3.40/mcp-agent-mail-{target}.tar.xz"
                self.assertEqual(values[1:], ["v0.3.40", url, digest])
                record = json.loads(values[0])
                self.assertEqual(record["adapter"], "agent-mail-minisign-v2")
                self.assertEqual(record["installer"], {"url": self.INSTALLER_URL, "sha256": self.INSTALLER_SHA})
                self.assertEqual(record["release"], {
                    "tag": "v0.3.40", "artifact": url, "sha256": digest,
                    "manifest": hashlib.sha256(self.MANIFEST).hexdigest(),
                    "signature": hashlib.sha256(self.SIGNATURE).hexdigest(), "key": self.PUBLIC_KEY,
                })
                self.assertEqual(record["platform"], f"Linux/{arch}")
                self.assertEqual(record["options"], ["--yes", "--no-service", "--force", "--offline", "AM_INSTALL_SKIP_MCP_SETUP=1",
                                                     "AM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1"])
                self.assertEqual(events, [f"{self.RELEASE_BASE}/v0.3.40/SHA256SUMS",
                                          f"{self.RELEASE_BASE}/v0.3.40/SHA256SUMS.minisig"])

    def test_identical_signed_metadata_produces_identical_contract_on_repeated_runs(self):
        first = self.contract()
        second = self.contract()
        self.assertEqual(first[0], 0)
        self.assertEqual(second, first)

    def test_shipped_installer_pin_resolves_a_real_signed_release(self):
        # Exercise the installed metadata boundary instead of copying another
        # approved pin into this fixture. A checksum refresh must not silently
        # disable authenticated staging and release receipts for every update.
        metadata = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-c", r'''
source "$REPO_ROOT/scripts/lib/security.sh"
load_checksums "$REPO_ROOT/checksums.yaml" || exit 1
printf '%s\n%s\n' "${KNOWN_INSTALLERS[mcp_agent_mail]}" "$(get_checksum mcp_agent_mail)"
'''],
            env=self.env | {"REPO_ROOT": str(ROOT)},
            text=True, capture_output=True, timeout=10,
        )
        self.assertEqual(metadata.returncode, 0, metadata.stdout + metadata.stderr)
        installer_url, installer_sha = metadata.stdout.splitlines()
        self.assertEqual(installer_url, self.INSTALLER_URL)
        self.assertRegex(installer_sha, r"^[0-9a-f]{64}$")

        status, values, events = self.contract(
            TEST_INSTALLER_URL=installer_url, TEST_INSTALLER_SHA=installer_sha,
            TEST_VERSION="",
        )
        self.assertEqual(status, 0, "Shipped Agent Mail installer pin has no reviewed release adapter")
        self.assertEqual(values[1:], [
            "v0.3.40",
            f"{self.RELEASE_BASE}/v0.3.40/mcp-agent-mail-x86_64-unknown-linux-gnu.tar.xz",
            "f07fec3c5cbf1664f8ee0bef0a4913c48e6ff1bd9a970c468ebd3653228ec6ee",
        ])
        record = json.loads(values[0])
        self.assertEqual(record["installer"], {"url": installer_url, "sha256": installer_sha})
        self.assertEqual(record["release"]["manifest"], hashlib.sha256(self.MANIFEST).hexdigest())
        self.assertEqual(record["release"]["signature"], hashlib.sha256(self.SIGNATURE).hexdigest())
        self.assertEqual(events, ["latest", f"{self.RELEASE_BASE}/v0.3.40/SHA256SUMS",
                                  f"{self.RELEASE_BASE}/v0.3.40/SHA256SUMS.minisig"])

    def test_version_without_prefix_and_latest_resolution_select_the_signed_tag(self):
        for version in ("0.3.40", ""):
            with self.subTest(version=version):
                status, values, events = self.contract(TEST_VERSION=version)
                self.assertEqual(status, 0)
                self.assertEqual(values[1], "v0.3.40")
                self.assertEqual(events.count("latest"), 0 if version else 1)

    def test_real_verifier_rejects_changed_manifest_signature_and_trusted_comment(self):
        variants = (
            ("manifest", self.MANIFEST.replace(b"f07fec", b"a07fec", 1), "TEST_MANIFEST"),
            ("signature", self.SIGNATURE.replace(b"2o2SmH", b"3o2SmH", 1), "TEST_SIGNATURE"),
            ("truncated", b"\n".join(self.SIGNATURE.splitlines()[:3]) + b"\n", "TEST_SIGNATURE"),
            ("other-product", self.SIGNATURE.replace(b"mcp_agent_mail_rust", b"other_product"), "TEST_SIGNATURE"),
            ("changed-tag", self.SIGNATURE.replace(b"v0.3.40", b"v0.3.41"), "TEST_SIGNATURE"),
        )
        for name, content, selector in variants:
            with self.subTest(name=name):
                status, _, events = self.contract(**{selector: self.variant(name, content)})
                self.assertNotEqual(status, 0)
                self.assertEqual(len(events), 2)

    def test_authentic_signature_cannot_be_replayed_as_another_requested_release(self):
        for version in ("v0.3.41", "v0.4.0", "v0.3.40-rc.1"):
            with self.subTest(version=version):
                status, _, events = self.contract(TEST_VERSION=version)
                self.assertNotEqual(status, 0)
                self.assertEqual(events, [f"{self.RELEASE_BASE}/{version}/SHA256SUMS",
                                          f"{self.RELEASE_BASE}/{version}/SHA256SUMS.minisig"])

    def test_missing_empty_or_unavailable_metadata_never_returns_a_contract(self):
        empty = self.variant("empty", b"")
        for name, overrides, fetch_count in (
            ("manifest-network", {"TEST_NETWORK_FAIL": "manifest"}, 1),
            ("signature-network", {"TEST_NETWORK_FAIL": "signature"}, 2),
            ("manifest-missing", {"TEST_MANIFEST": str(self.base / "missing-manifest")}, 1),
            ("signature-missing", {"TEST_SIGNATURE": str(self.base / "missing-signature")}, 2),
            ("manifest-empty", {"TEST_MANIFEST": empty}, 2),
            ("signature-empty", {"TEST_SIGNATURE": empty}, 2),
        ):
            with self.subTest(name=name):
                status, _, events = self.contract(**overrides)
                self.assertNotEqual(status, 0)
                self.assertEqual(len(events), fetch_count)

    def test_unreviewed_pin_or_installer_url_declines_before_release_lookup(self):
        for overrides in (
            {"TEST_INSTALLER_SHA": ""}, {"TEST_INSTALLER_SHA": "f" * 64},
            {"TEST_INSTALLER_URL": self.INSTALLER_URL.replace("/refs/heads/main/", "/main/")},
            {"TEST_INSTALLER_URL": "https://example.invalid/installer.sh"},
        ):
            with self.subTest(overrides=overrides):
                status, _, events = self.contract(TEST_VERSION="", **overrides)
                self.assertNotEqual(status, 0)
                self.assertEqual(events, [])

    def test_unreviewed_pin_explains_the_verified_upstream_fallback(self):
        unknown_pin = "f" * 64
        status, _, events = self.contract(TEST_INSTALLER_SHA=unknown_pin, TEST_VERSION="")
        self.assertNotEqual(status, 0)
        self.assertEqual(events, [])
        log = (self.base / "update.log").read_text()
        self.assertIn(f"release adapter has not reviewed installer SHA-256 {unknown_pin}", log)
        self.assertIn("using the independently verified upstream installer", log)
        self.assertIn("Maintainers must review the adapter before enabling release reuse", log)

    def test_offline_and_custom_installer_contracts_decline_before_metadata_fetch(self):
        overrides = {
            "OWNER": "other-owner", "REPO": "other-repository",
            "ARTIFACT_URL": "https://example.invalid/archive", "CHECKSUM": "a" * 64,
            "CHECKSUM_URL": "https://example.invalid/checksum",
            "SIGSTORE_BUNDLE_URL": "https://example.invalid/bundle", "DEST": "/custom/dest",
            "ACFS_VERIFIED_INSTALLER_CACHE": "/custom/cache", "AM_INSTALL_LOCK_FILE": "/custom/lock",
            "AM_LINK_DIR": "/custom/bin", "PYTHON_MIGRATION_MARKER": "/custom/migrated",
            "PYTHON_MIGRATION_SKIP_MARKER": "/custom/skipped", "AM_OFFLINE": "1",
            "AM_INSTALL_LINUX_LIBC": "musl",
        }
        for variable, value in overrides.items():
            with self.subTest(variable=variable):
                status, _, events = self.contract(TEST_VERSION="", **{variable: value})
                self.assertNotEqual(status, 0)
                self.assertEqual(events, [])

    def test_legacy_or_malformed_release_versions_keep_the_upstream_verification_path(self):
        for version in ("v0.3.30", "v0.2.99", "../../release", "v0.3.40/extra", "v0.3.40\n", "v1234567.1.1"):
            with self.subTest(version=version):
                status, _, events = self.contract(TEST_VERSION=version)
                self.assertNotEqual(status, 0)
                self.assertEqual(events, [])

    def test_missing_minisign_or_unsupported_platform_declines_without_metadata(self):
        for overrides in ({"TEST_MINISIGN_AVAILABLE": "false"},
                          {"TEST_PLATFORM": "Darwin"}, {"TEST_ARCH": "riscv64"}):
            with self.subTest(overrides=overrides):
                status, _, events = self.contract(**overrides)
                self.assertNotEqual(status, 0)
                self.assertEqual(events, [])

    def test_manifest_syntax_rejects_ambiguous_assets_with_explicit_verifier_stub(self):
        """Parser coverage only; mutated manifests are not claimed authentic."""
        asset = b"mcp-agent-mail-x86_64-unknown-linux-gnu.tar.xz"
        line = next(line for line in self.MANIFEST.splitlines() if line.endswith(asset))
        malformed = (
            self.MANIFEST + line + b"\n",
            self.MANIFEST + line.replace(asset, b"./" + asset) + b"\n",
            self.MANIFEST + line.replace(asset, b"*" + asset) + b"\n",
            self.MANIFEST.replace(line, line + b" extra-field"),
            self.MANIFEST.replace(line, b"g" * 64 + b"  " + asset),
            self.MANIFEST.replace(line, b"a" * 63 + b"  " + asset),
            b"a" * 64 + b"  unrelated-archive.tar.xz\n",
        )
        for index, content in enumerate(malformed):
            with self.subTest(case=index):
                status, _, _ = self.contract(TEST_MANIFEST_SYNTAX_ONLY="true",
                                             TEST_MANIFEST=self.variant(f"syntax-{index}", content))
                self.assertNotEqual(status, 0)



class MissingRuntimeRepairTests(unittest.TestCase):
    """Repair selected tools through real dispatch, pins and executable probes."""

    COMMAND = r'''#!/bin/bash
set -eu
printf 'command:%s:%s\n' "${0##*/}" "$*" >> "$TEST_ROOT/events"
if [[ "${0##*/}" == bun ]]; then
    case "$*" in
        'install -g --trust vercel@latest')
            cp "$TEST_ROOT/fixture-command" "$BUN_INSTALL/bin/vercel"
            chmod 0755 "$BUN_INSTALL/bin/vercel"
            exit 0 ;;
        'pm bin -g')
            printf '%s\n' "$BUN_INSTALL/bin"
            exit 0 ;;
    esac
fi
if [[ "${0##*/}" == rustup && "${1:-}" == run ]]; then
    [[ "${2:-}" == nightly && "${RUSTUP_AUTO_INSTALL:-}" == 0 ]] || exit 17
    [[ "${TEST_NIGHTLY_PRESENT:-true}" == true ]] || exit 18
    shift 2
    exec "$@"
fi
if [[ "${0##*/}" == rustup && "${1:-}" == toolchain && "${2:-}" == list ]]; then
    printf 'stable-fixture\n'
    exit 0
fi
printf 'fixture 1.0.0\n'
exit "${TEST_PROBE_EXIT:-0}"
'''

    INSTALLER = r'''#!/bin/bash
set -eu
printf 'install:%s\n' "$TEST_RUNTIME" >> "$TEST_ROOT/events"
printf '%s\n' "$@" > "$TEST_ROOT/args-$TEST_RUNTIME"
printf 'HOME=%s\nCARGO_HOME=%s\nRUSTUP_HOME=%s\nRUSTUP_TOOLCHAIN=%s\nUV_INSTALL_DIR=%s\nUV_NO_MODIFY_PATH=%s\nUV_UNMANAGED_INSTALL=%s\n' \
    "$HOME" "${CARGO_HOME:-}" "${RUSTUP_HOME:-}" "${RUSTUP_TOOLCHAIN:-}" \
    "${UV_INSTALL_DIR:-}" "${UV_NO_MODIFY_PATH:-}" "${UV_UNMANAGED_INSTALL:-}" \
    > "$TEST_ROOT/context-$TEST_RUNTIME"
printf 'ATUIN_NO_MODIFY_PATH=%s\n' "${ATUIN_NO_MODIFY_PATH:-}" >> "$TEST_ROOT/context-$TEST_RUNTIME"
[[ "${TEST_INSTALLER_EXIT:-0}" == 0 ]] || exit "$TEST_INSTALLER_EXIT"
[[ "${TEST_PAYLOAD:-good}" != missing ]] || exit 0
case "$TEST_RUNTIME" in
    bun) install_bin="$BUN_INSTALL/bin"; commands=(bun) ;;
    uv) install_bin="$UV_INSTALL_DIR"; commands=(uv uvx) ;;
    rust) install_bin="$CARGO_HOME/bin"; commands=(rustup cargo rustc) ;;
    atuin) install_bin="$HOME/.atuin/bin"; commands=(atuin) ;;
    zoxide) install_bin="$HOME/.local/bin"; commands=(zoxide) ;;
    *) exit 19 ;;
esac
mkdir -p "$install_bin"
for command_name in "${commands[@]}"; do
    cat "$TEST_ROOT/fixture-command" > "$install_bin/$command_name"
    chmod 0755 "$install_bin/$command_name"
done
'''

    SETUP = r'''
eval "$runtime_target_runner"
ACFS_REPO_ROOT="$REPO_ROOT"
_UPDATE_STATE_LIBRARY="$REPO_ROOT/scripts/lib/state.sh"
_UPDATE_MANIFEST_INDEX="$REPO_ROOT/scripts/generated/manifest_index.sh"
FORCE_MODE="${TEST_FORCE:-true}"
DRY_RUN="${TEST_DRY_RUN:-false}"
UPDATE_RUNTIME="${TEST_UPDATE_RUNTIME:-true}"
UPDATE_CMD_TIMEOUT=3
update_current_user() { printf '%s\n' "$TEST_CURRENT_USER"; }
update_getent_passwd_entry() {
    [[ "$1" == fixture ]] || return 1
    printf 'fixture:x:2001:2001:Fixture:%s:/bin/bash\n' "$TARGET_HOME"
}
# Keep execution in this fixture's account. For the cross-account case only
# the privilege transport is substituted; the real target command environment
# and cwd are still used, and caller identity outside that transport is intact.
if [[ "$TEST_CURRENT_USER" != fixture ]]; then
    update_run_in_target_context() (
        update_current_user() { printf 'fixture\n'; }
        eval "$runtime_target_runner"
        update_run_in_target_context "$@"
    )
fi
# Never discover or update real host runtimes. Installed fixture executables
# must still exist and run; the fresh-install rollback stub alone is not proof.
update_binary_path() {
    local candidate=""
    for candidate in "${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}/$1" \
        "$TARGET_HOME/.bun/bin/$1" "$TARGET_HOME/.cargo/bin/$1"; do
        [[ -x "$candidate" && ! -d "$candidate" ]] || continue
        printf '%s\n' "$candidate"
        return 0
    done
    return 1
}
update_private_installer_tmpdir() { return 0; }
capture_version_before() { VERSION_BEFORE["$1"]=fixture; }
capture_version_after() { return 1; }
for runtime in bun uv rust atuin zoxide; do
    KNOWN_INSTALLERS[$runtime]="https://fixture.invalid/$runtime.sh"
done
'''

    ALL_RUNTIMES = r'''
for runtime in bun uv rust; do
    export TEST_RUNTIME="$runtime"
    "update_$runtime"
done
result
'''

    SHELL_TOOLS = r'''
for runtime in atuin zoxide; do
    export TEST_RUNTIME="$runtime"
    update_run_selected_module "tools.$runtime" "update_$runtime"
done
result
'''

    def setUp(self):
        # Retain inert scripts, logs and resulting binaries for diagnosis.
        self.base = Path(tempfile.mkdtemp(prefix="acfs-runtime-repair-"))
        self.home = self.base / "target home"
        self.acfs = self.home / ".acfs"
        self.acfs.mkdir(parents=True)
        (self.base / "installer.sh").write_text(self.INSTALLER)
        (self.base / "fixture-command").write_text(self.COMMAND)
        actual = hashlib.sha256(self.INSTALLER.encode()).hexdigest()
        self.env = {
            "PATH": "/usr/bin:/bin", "HOME": str(self.home),
            "TARGET_USER": "fixture", "TARGET_HOME": str(self.home),
            "TEST_CURRENT_USER": "fixture", "TEST_ROOT": str(self.base),
            "REPO_ROOT": str(ROOT), "TMPDIR": str(self.base),
            "UPDATE_TEST_LIBRARY": os.environ.get(
                "ACFS_UPDATE_TEST_LIBRARY", str(ROOT / "scripts/lib/update.sh")),
            "TEST_PIN": actual, "TEST_ACTUAL": actual, "TEST_NEW_ACTUAL": actual,
            "NO_COLOR": "1", "ACFS_INTERACTIVE": "false",
        }
        self.selection("lang.bun", "lang.uv", "lang.rust")

    def selection(self, *modules):
        (self.acfs / "state.json").write_text(json.dumps({
            "schema_version": 3, "target_user": "fixture",
            "target_home": str(self.home),
            "module_selection": {"schema_version": 1, "selected_modules": list(modules)},
        }))

    def shell(self, body=None, **env):
        prefix = r'''
source "$UPDATE_TEST_LIBRARY"
runtime_target_runner="$(declare -f update_run_in_target_context)"
runtime_shared_verifier="$(declare -f update_verify_tool_or_rollback)"
runtime_binary_lookup="$(declare -f update_binary_path)"
runtime_tool_lookup="$(declare -f update_tool_binary_path)"
''' + COMMON + self.SETUP
        result = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-c", prefix + (body or self.ALL_RUNTIMES)],
            env=self.env | env, cwd=self.base, text=True, capture_output=True, timeout=120,
        )
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output + "\nArtifacts: " + str(self.base))
        return output

    def events(self):
        path = self.base / "events"
        return path.read_text().splitlines() if path.exists() else []

    def context(self, tool):
        return dict(line.split("=", 1) for line in
                    (self.base / f"context-{tool}").read_text().splitlines())

    def test_force_installs_and_verifies_all_selected_missing_runtimes(self):
        output = self.shell()
        self.assertIn("COUNTS=3,0,0,0", output)
        self.assertEqual([event for event in self.events() if event.startswith("install:")],
                         ["install:bun", "install:uv", "install:rust"])
        for tool in ("bun", "uv", "cargo", "rustc"):
            self.assertIn(f"command:{tool}:--version", self.events())
        self.assertEqual((self.base / "args-rust").read_text().splitlines(),
                         ["-y", "--default-toolchain", "nightly", "--no-modify-path"])

    def test_scoped_repairs_ignore_external_bun_and_uv(self):
        self.selection("lang.bun", "lang.uv")
        marker = self.base / "external-probe"
        for directory, tool in ((".local/bin", "bun"), (".cargo/bin", "uv")):
            binary = self.home / directory / tool
            binary.parent.mkdir(parents=True, exist_ok=True)
            binary.write_text("#!/bin/sh\necho called >> \"$TEST_ROOT/external-probe\"\n")
            binary.chmod(0o755)

        def verify_manifest(expected):
            check = r'''
source "$REPO_ROOT/scripts/generated/manifest_index.sh"
export PATH="$TARGET_HOME/.bun/bin:${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}:$TARGET_HOME/.cargo/bin:$PATH"
for module in lang.bun lang.uv; do
    if eval "${ACFS_MODULE_INSTALLED_CHECK[$module]}"; then
        printf 'PRESENT:%s\n' "$module"
        eval "${ACFS_MODULE_VERIFY_COMMAND[$module.0]}" || exit 8
    fi
done
'''
            output = self.shell(check)
            self.assertEqual([line for line in output.splitlines() if line.startswith("PRESENT:")], expected)

        verify_manifest([])
        body = 'eval "$runtime_binary_lookup"; eval "$runtime_tool_lookup"; eval "$runtime_shared_verifier"\n' + self.ALL_RUNTIMES
        self.assertIn("COUNTS=0,2,0,0", self.shell(body, TEST_FORCE="false"))
        self.assertIn("COUNTS=0,2,0,0", self.shell(body, TEST_DRY_RUN="true"))
        self.assertEqual(self.events(), [])
        self.assertIn("COUNTS=0,0,2,0", self.shell(body, TEST_PAYLOAD="missing"))
        self.assertIn("COUNTS=2,0,0,0", self.shell(body))
        self.assertTrue((self.home / ".bun/bin/bun").is_file())
        self.assertTrue((self.home / ".local/bin/uv").is_file())
        self.assertIn("COUNTS=2,0,0,0", self.shell(body, TEST_FORCE="false"))
        verify_manifest(["PRESENT:lang.bun", "PRESENT:lang.uv"])
        self.assertFalse(marker.exists())

    def test_shared_verifier_preserves_fresh_rust_toolchain_readiness(self):
        self.selection("lang.rust")
        output = self.shell('eval "$runtime_shared_verifier"\n' + self.ALL_RUNTIMES)
        self.assertIn("COUNTS=1,0,0,0", output)
        for tool in ("cargo", "rustc"):
            self.assertIn(f"command:{tool}:--version", self.events())
        self.assertNotIn("smoke", self.events())
        self.assertFalse((self.home / ".cargo/bin/rust").exists())

    def test_shared_verifier_does_not_accept_missing_rust_toolchain(self):
        self.selection("lang.rust")
        output = self.shell('eval "$runtime_shared_verifier"\n' + self.ALL_RUNTIMES,
                            TEST_PAYLOAD="missing")
        self.assertIn("COUNTS=0,0,1,0", output)
        self.assertNotIn("smoke", self.events())
        self.assertFalse(any(event.startswith("command:") for event in self.events()))

    def test_shared_verifier_does_not_accept_rust_without_nightly(self):
        self.selection("lang.rust")
        output = self.shell('eval "$runtime_shared_verifier"\n' + self.ALL_RUNTIMES,
                            TEST_NIGHTLY_PRESENT="false")
        self.assertIn("COUNTS=0,0,1,0", output)
        self.assertNotIn("smoke", self.events())
        self.assertTrue(any(event.startswith("command:rustup:run nightly ") for event in self.events()))
        self.assertFalse(any(event.startswith("command:cargo:") for event in self.events()))

    def test_normal_update_preserves_skip_for_absent_runtimes(self):
        self.assertIn("COUNTS=0,3,0,0", self.shell(TEST_FORCE="false"))
        self.assertEqual(self.events(), [])

    def test_force_never_provisions_runtimes_outside_saved_selection(self):
        self.selection("stack.ntm")
        self.assertIn("COUNTS=0,0,0,0", self.shell())
        self.assertEqual(self.events(), [])

    def test_category_selection_still_disables_runtime_repair(self):
        self.assertIn("COUNTS=0,0,0,0", self.shell(TEST_UPDATE_RUNTIME="false"))
        self.assertEqual(self.events(), [])

    def test_dry_run_never_downloads_or_probes_missing_runtimes(self):
        self.assertIn("COUNTS=0,3,0,0", self.shell(TEST_DRY_RUN="true"))
        self.assertEqual(self.events(), [])

    def test_successful_installer_without_payload_is_a_failure(self):
        self.assertIn("COUNTS=0,0,3,0", self.shell(TEST_PAYLOAD="missing"))
        self.assertEqual(self.events().count("smoke"), 3)
        self.assertFalse(any(event.startswith("command:") for event in self.events()))

    def test_runtime_probe_exit_95_is_not_a_checksum_refusal(self):
        self.assertIn("COUNTS=0,0,3,0", self.shell(TEST_PROBE_EXIT="95"))
        self.assertEqual(self.events().count("smoke"), 3)

    def test_native_installer_failure_is_not_reclassified_as_a_pin_failure(self):
        self.assertIn("COUNTS=0,0,3,0", self.shell(TEST_INSTALLER_EXIT="95"))
        self.assertNotIn("smoke", self.events())
        self.assertFalse(any(event.startswith("command:") for event in self.events()))

    def test_checksum_blocks_remain_visible_for_each_runtime(self):
        self.assertIn("COUNTS=0,0,3,3", self.shell(TEST_PIN="1" * 64))
        self.assertEqual(self.events().count("download"), 3)
        self.assertFalse(any(event.startswith("install:") for event in self.events()))

    def test_force_still_honors_holds_before_downloading(self):
        output = self.shell(r'''
update_tool_hold_details() {
    UPDATE_LAST_HOLD_TOOL="$1"
    UPDATE_LAST_HOLD_DETAILS='owner=fixture reason=maintenance'
    return 0
}
''' + self.ALL_RUNTIMES)
        self.assertIn("COUNTS=0,3,0,0", output)
        self.assertEqual(self.events(), [])

    def test_missing_nightly_cannot_be_reported_as_usable_rust(self):
        self.selection("lang.rust")
        self.assertIn("COUNTS=0,0,1,0", self.shell(TEST_NIGHTLY_PRESENT="false"))

    def test_force_repairs_nightly_when_rustup_already_exists(self):
        self.selection("lang.rust")
        bin_dir = self.home / ".cargo/bin"
        bin_dir.mkdir(parents=True)
        for tool in ("rustup", "cargo", "rustc"):
            binary = bin_dir / tool
            binary.write_text(self.COMMAND)
            binary.chmod(0o755)
        output = self.shell('export TEST_RUNTIME=rust; update_rust; result')
        self.assertIn("COUNTS=3,0,0,0", output)
        self.assertIn("command:rustup:update nightly", self.events())
        self.assertNotIn("install:rust", self.events())

    def test_existing_rust_hold_blocks_native_updates_and_forced_nightly_repair(self):
        self.selection("lang.rust")
        bin_dir = self.home / ".cargo/bin"
        bin_dir.mkdir(parents=True)
        for tool in ("rustup", "cargo", "rustc"):
            binary = bin_dir / tool
            binary.write_text(self.COMMAND)
            binary.chmod(0o755)
        output = self.shell(r'''
update_tool_hold_details() {
    [[ "$1" == rust ]] || return 1
    UPDATE_LAST_HOLD_TOOL=rust
    UPDATE_LAST_HOLD_DETAILS='owner=fixture reason=maintenance'
    return 0
}
update_rust
result
printf 'HELD=%s\n' "$HELD_COUNT"
''')
        self.assertIn("COUNTS=0,1,0,0", output)
        self.assertIn("HELD=1", output)
        self.assertEqual(self.events(), [])

    def test_uv_repairs_the_configured_bin_without_disabling_self_update(self):
        self.selection("lang.uv")
        bin_dir = self.home / "custom bin"
        self.assertIn("COUNTS=1,0,0,0", self.shell(
            ACFS_BIN_DIR=str(bin_dir), UV_UNMANAGED_INSTALL=str(self.base / "caller bin")))
        self.assertEqual(self.context("uv")["UV_INSTALL_DIR"], str(bin_dir))
        self.assertEqual(self.context("uv")["UV_NO_MODIFY_PATH"], "1")
        self.assertEqual(self.context("uv")["UV_UNMANAGED_INSTALL"], "")
        self.assertTrue((bin_dir / "uv").is_file())

    def test_same_account_relative_rust_homes_keep_the_callers_directory(self):
        self.selection("lang.rust")
        self.assertIn("COUNTS=1,0,0,0", self.shell(
            CARGO_HOME="custom cargo", RUSTUP_HOME="custom rustup"))
        self.assertEqual(self.context("rust")["CARGO_HOME"], str(self.base / "custom cargo"))
        self.assertEqual(self.context("rust")["RUSTUP_HOME"], str(self.base / "custom rustup"))
        self.assertTrue((self.base / "custom cargo/bin/cargo").is_file())

    def test_cross_account_repair_ignores_the_callers_rust_homes(self):
        self.selection("lang.rust")
        foreign_cargo = self.base / "caller cargo"
        self.assertIn("COUNTS=1,0,0,0", self.shell(
            TEST_CURRENT_USER="operator", CARGO_HOME=str(foreign_cargo),
            RUSTUP_HOME=str(self.base / "caller rustup"), RUSTUP_TOOLCHAIN="caller-toolchain"))
        self.assertEqual(self.context("rust")["CARGO_HOME"], str(self.home / ".cargo"))
        self.assertEqual(self.context("rust")["RUSTUP_HOME"], str(self.home / ".rustup"))
        self.assertEqual(self.context("rust")["RUSTUP_TOOLCHAIN"], "")
        self.assertFalse(foreign_cargo.exists())

    def test_repaired_bun_can_install_the_selected_cloud_dependency(self):
        self.selection("lang.bun", "cloud.vercel")
        output = self.shell(r'''
export TEST_RUNTIME=bun
update_bun
update_cloud
printf 'OUTCOME=%s,%s\n' "$SUCCESS_COUNT" "$FAIL_COUNT"
''')
        self.assertIn("OUTCOME=2,0", output)
        self.assertIn("command:bun:install -g --trust vercel@latest", self.events())
        self.assertIn("command:vercel:--version", self.events())
        self.assertEqual([event for event in self.events() if event.startswith("install:")],
                         ["install:bun"])

    def test_force_repairs_selected_missing_shell_tools_and_guarded_launchers(self):
        self.selection("tools.atuin", "tools.zoxide")
        output = self.shell(self.SHELL_TOOLS)
        self.assertIn("COUNTS=2,0,0,0", output)
        self.assertEqual([event for event in self.events() if event.startswith("install:")],
                         ["install:atuin", "install:zoxide"])
        for tool in ("atuin", "zoxide"):
            self.assertIn(f"command:{tool}:--version", self.events())
        wrapper = self.home / ".local/bin/atuin"
        self.assertIn("agent hook integration disabled by ACFS", wrapper.read_text())
        self.assertFalse(wrapper.is_symlink())
        # An agent's history hook must be absorbed by the real generated
        # launcher, while ordinary commands still reach the installed payload.
        before = self.events()
        result = subprocess.run(
            [str(wrapper), "history", "start"], env=self.env | {"CODEX_THREAD_ID": "fixture"},
            text=True, capture_output=True, timeout=5,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.events(), before)

    def test_normal_update_keeps_missing_shell_tools_absent(self):
        self.selection("tools.atuin", "tools.zoxide")
        self.assertIn("COUNTS=0,2,0,0", self.shell(self.SHELL_TOOLS, TEST_FORCE="false"))
        self.assertEqual(self.events(), [])

    def test_force_shell_repairs_do_not_expand_saved_selection(self):
        self.selection("tools.zoxide")
        self.assertIn("COUNTS=1,1,0,0", self.shell(self.SHELL_TOOLS))
        self.assertEqual([event for event in self.events() if event.startswith("install:")],
                         ["install:zoxide"])
        self.assertFalse((self.home / ".atuin").exists())

    def test_force_shell_repair_dry_run_preserves_files_and_skips_downloads(self):
        self.selection("tools.atuin", "tools.zoxide")
        checkpoint = self.acfs / "state.json"
        before = checkpoint.read_bytes()
        self.assertIn("COUNTS=0,2,0,0", self.shell(self.SHELL_TOOLS, TEST_DRY_RUN="true"))
        self.assertEqual(self.events(), [])
        self.assertEqual(checkpoint.read_bytes(), before)
        self.assertFalse((self.home / ".atuin").exists())
        self.assertFalse((self.home / ".local").exists())

    def test_missing_shell_tool_repair_honors_holds_before_download(self):
        self.selection("tools.atuin", "tools.zoxide")
        output = self.shell(r'''
update_tool_hold_details() {
    UPDATE_LAST_HOLD_TOOL="$1"
    UPDATE_LAST_HOLD_DETAILS='owner=fixture reason=maintenance'
    return 0
}
''' + self.SHELL_TOOLS)
        self.assertIn("COUNTS=0,2,0,0", output)
        self.assertEqual(self.events(), [])

    def test_forced_shell_repair_without_verification_is_a_failure(self):
        self.selection("tools.atuin", "tools.zoxide")
        output = self.shell("update_require_security() { return 1; }\n" + self.SHELL_TOOLS)
        self.assertIn("COUNTS=0,0,2,0", output)
        self.assertEqual(self.events(), [])

    def test_atuin_repair_refuses_the_agent_aware_installer(self):
        self.selection("tools.atuin")
        output = self.shell('KNOWN_INSTALLERS[atuin]="https://setup.atuin.sh"\n' + self.SHELL_TOOLS)
        self.assertIn("COUNTS=0,1,1,0", output)
        self.assertEqual(self.events(), [])

    def test_missing_shell_payload_is_not_a_successful_repair(self):
        self.selection("tools.atuin", "tools.zoxide")
        self.assertIn("COUNTS=0,0,2,0", self.shell(self.SHELL_TOOLS, TEST_PAYLOAD="missing"))
        self.assertEqual([event for event in self.events() if event.startswith("install:")],
                         ["install:atuin", "install:zoxide"])
        self.assertFalse(any(event.startswith("command:") for event in self.events()))

    def test_failed_shell_probe_is_not_success_or_a_checksum_refusal(self):
        self.selection("tools.atuin", "tools.zoxide")
        self.assertIn("COUNTS=0,0,2,0", self.shell(self.SHELL_TOOLS, TEST_PROBE_EXIT="95"))

    def test_shell_checksum_refusal_blocks_install_and_post_install_repair(self):
        self.selection("tools.atuin", "tools.zoxide")
        self.assertIn("COUNTS=0,0,2,2", self.shell(self.SHELL_TOOLS, TEST_PIN="1" * 64))
        self.assertEqual(self.events().count("download"), 2)
        self.assertFalse(any(event.startswith("install:") for event in self.events()))
        self.assertFalse((self.home / ".atuin").exists())
        self.assertFalse((self.home / ".local").exists())

    def test_checksum_refusal_cannot_be_hidden_by_repairing_an_existing_payload(self):
        self.selection("tools.atuin")
        binary = self.home / ".atuin/bin/atuin"
        binary.parent.mkdir(parents=True)
        binary.write_text(self.COMMAND)
        binary.chmod(0o755)
        output = self.shell(self.SHELL_TOOLS, TEST_PIN="1" * 64)
        self.assertIn("COUNTS=0,1,1,1", output)
        self.assertIn("CHECKSUM BLOCKED", output)
        self.assertFalse((self.home / ".local/bin/atuin").exists())
        self.assertFalse(any(event.startswith("install:") for event in self.events()))

    def test_atuin_guard_repair_failure_remains_a_failure_with_working_binary(self):
        self.selection("tools.atuin")
        config = self.home / ".codex/hooks.json"
        config.parent.mkdir()
        config.write_text('{"hooks":')
        output = self.shell(self.SHELL_TOOLS)
        self.assertIn("COUNTS=0,1,1,0", output)
        self.assertIn("post-install repair failed", output)
        self.assertTrue((self.home / ".atuin/bin/atuin").is_file())
        self.assertEqual(config.read_text(), '{"hooks":')

    def test_shell_repair_uses_target_home_and_configured_command_directory(self):
        self.selection("tools.atuin", "tools.zoxide")
        custom_bin = self.home / "custom bin"
        output = self.shell(
            self.SHELL_TOOLS, ACFS_BIN_DIR=str(custom_bin), TEST_CURRENT_USER="operator",
            ATUIN_NO_MODIFY_PATH="0",
        )
        self.assertIn("COUNTS=2,0,0,0", output)
        self.assertEqual(self.context("atuin")["HOME"], str(self.home))
        self.assertEqual(self.context("atuin")["ATUIN_NO_MODIFY_PATH"], "1")
        self.assertIn("agent hook integration disabled by ACFS", (custom_bin / "atuin").read_text())
        self.assertEqual((custom_bin / "zoxide").resolve(), self.home / ".local/bin/zoxide")

    def test_shell_repair_preserves_command_directory_collisions_and_fails(self):
        custom_bin = self.home / "custom bin"
        for tool in ("atuin", "zoxide"):
            with self.subTest(tool=tool):
                self.selection(f"tools.{tool}")
                collision = custom_bin / tool
                collision.mkdir(parents=True)
                marker = collision / "user-data"
                marker.write_text("preserve this directory\n")
                output = self.shell(self.SHELL_TOOLS, ACFS_BIN_DIR=str(custom_bin))
                self.assertIn("COUNTS=0,1,1,0", output)
                self.assertIn("post-install repair failed", output)
                self.assertEqual(marker.read_text(), "preserve this directory\n")
                self.assertEqual(list(collision.iterdir()), [marker])

    def test_atuin_repair_cannot_replace_its_payload_with_a_recursive_wrapper(self):
        self.selection("tools.atuin")
        payload_dir = self.home / ".atuin/bin"
        output = self.shell(self.SHELL_TOOLS, ACFS_BIN_DIR=str(payload_dir))
        self.assertIn("COUNTS=0,1,1,0", output)
        self.assertIn("post-install repair failed", output)
        self.assertEqual((payload_dir / "atuin").read_text(), self.COMMAND)

    def test_zoxide_repair_preserves_payload_when_custom_bin_aliases_its_directory(self):
        self.selection("tools.zoxide")
        payload_dir = self.home / ".local/bin"
        payload_dir.mkdir(parents=True)
        custom_bin = self.home / "custom bin"
        custom_bin.symlink_to(payload_dir, target_is_directory=True)
        output = self.shell(self.SHELL_TOOLS, ACFS_BIN_DIR=str(custom_bin))
        self.assertIn("COUNTS=1,1,0,0", output)
        self.assertTrue(custom_bin.is_symlink())
        payload = payload_dir / "zoxide"
        self.assertFalse(payload.is_symlink())
        self.assertEqual(payload.read_text(), self.COMMAND)
        self.assertIn("command:zoxide:--version", self.events())

    def test_zoxide_repair_checks_directory_identity_after_creating_custom_path(self):
        self.selection("tools.zoxide")
        new_parent = self.home / "not-created-yet"
        custom_bin = new_parent / "../.local/bin"
        self.assertFalse(new_parent.exists())
        output = self.shell(self.SHELL_TOOLS, ACFS_BIN_DIR=str(custom_bin))
        self.assertIn("COUNTS=1,1,0,0", output)
        self.assertTrue(new_parent.is_dir())
        payload = self.home / ".local/bin/zoxide"
        self.assertFalse(payload.is_symlink())
        self.assertEqual(payload.read_text(), self.COMMAND)
        self.assertEqual(custom_bin.resolve(), payload.parent)
        self.assertIn("command:zoxide:--version", self.events())

    def test_shell_category_dispatch_repairs_the_selected_tool(self):
        self.selection("tools.atuin")
        output = self.shell(r'''
export TEST_RUNTIME=atuin
update_shell
result
''')
        self.assertIn("install:atuin", self.events())
        self.assertFalse(any(event == "install:zoxide" for event in self.events()))
        # Skipped: OMZ, its theme, its plugins, zoxide, LazyGit and LazyDocker.
        self.assertIn("COUNTS=1,6,0,0", output)

    def test_disabled_shell_category_never_repairs_missing_tools(self):
        self.selection("tools.atuin", "tools.zoxide")
        output = self.shell(r'''
UPDATE_SHELL=false
update_shell
result
''')
        self.assertIn("COUNTS=0,0,0,0", output)
        self.assertEqual(self.events(), [])

class MissingShellFrameworkRepairTests(unittest.TestCase):
    """Repair the selected shell through real pins, target runners and Git clones."""

    COMMAND = MissingRuntimeRepairTests.COMMAND
    SETUP = MissingRuntimeRepairTests.SETUP + r'''
KNOWN_INSTALLERS[ohmyzsh]="https://fixture.invalid/ohmyzsh.sh"
'''
    ALL_RUNTIMES = r'''
update_run_selected_module shell.omz update_omz
update_run_selected_module shell.omz update_p10k
update_run_selected_module shell.omz update_zsh_plugins
result
'''
    INSTALLER = r'''#!/bin/bash
set -eu
printf 'install:ohmyzsh\n' >> "$TEST_ROOT/events"
printf '%s\n' "$@" > "$TEST_ROOT/args-ohmyzsh"
for name in HOME ZSH ZSH_CUSTOM ZDOTDIR CHSH RUNZSH KEEP_ZSHRC REPO REMOTE BRANCH GIT_DIR GH_TOKEN; do
    printf '%s=%s\n' "$name" "${!name:-}"
done > "$TEST_ROOT/context-ohmyzsh"
[[ "${TEST_INSTALLER_EXIT:-0}" == 0 ]] || exit "$TEST_INSTALLER_EXIT"
[[ "${TEST_PAYLOAD:-good}" != missing ]] || exit 0
mkdir -p "$ZSH/lib"
printf '# fixture Oh-My-Zsh startup\n' > "$ZSH/oh-my-zsh.sh"
[[ "${TEST_PAYLOAD:-good}" != unreadable ]] || chmod 000 "$ZSH/oh-my-zsh.sh"
# Match the upstream keep-zshrc contract: preserve existing configuration,
# including at ZDOTDIR, and only seed a missing file.
dotdir="${ZDOTDIR:-$HOME}"
mkdir -p "$dotdir"
if [[ ! -e "$dotdir/.zshrc" || "$KEEP_ZSHRC" != yes ]]; then
    printf 'export ZSH=%s\n' "$ZSH" > "$dotdir/.zshrc"
fi
'''
    selection = MissingRuntimeRepairTests.selection
    shell = MissingRuntimeRepairTests.shell
    events = MissingRuntimeRepairTests.events
    context = MissingRuntimeRepairTests.context

    def setUp(self):
        MissingRuntimeRepairTests.setUp(self)
        self.selection("shell.omz")
        self.omz = self.home / ".oh-my-zsh"
        self.custom = self.omz / "custom"
        self.repositories = self.base / "repositories"
        self.publishers = {
            "romkatv/powerlevel10k.git": "powerlevel10k.zsh-theme",
            "zsh-users/zsh-autosuggestions.git": "zsh-autosuggestions.zsh",
            "zsh-users/zsh-syntax-highlighting.git": "zsh-syntax-highlighting.zsh",
        }
        for repository, payload in self.publishers.items():
            self.publish(repository, payload)
        self.git_config()
        self.original_rc = "# user's shell configuration\nexport USER_CHOICE=preserve\n"
        (self.home / ".zshrc").write_text(self.original_rc)

    def publish(self, repository, payload):
        path = self.repositories / repository
        path.mkdir(parents=True)
        (path / payload).write_text("# fixture shell payload\n")
        for arguments in (("init", "-q", "--initial-branch=main"), ("add", "."),
                          ("commit", "-q", "-m", "Fixture shell payload")):
            result = subprocess.run(
                ["/usr/bin/git", "-c", "user.name=ACFS Fixture", "-c",
                 "user.email=fixture@example.invalid", *arguments],
                cwd=path, env={"PATH": "/usr/bin:/bin", "HOME": str(self.home),
                               "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"},
                text=True, capture_output=True, timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return path

    def git_config(self, extra=""):
        # Only acquisition is redirected. The real Git binary, clone validation,
        # target cwd/environment and atomic publication all run unchanged.
        (self.home / ".gitconfig").write_text(
            f'[url "{self.repositories.as_uri()}/"]\n'
            '    insteadOf = https://github.com/\n'
            '[protocol "file"]\n    allow = always\n' + extra)

    def ready_omz(self):
        (self.omz / "lib").mkdir(parents=True)
        (self.omz / "oh-my-zsh.sh").write_text("# existing shell framework\n")

    def test_force_repairs_framework_theme_and_only_manifest_plugins(self):
        output = self.shell()
        self.assertIn("COUNTS=4,0,0,0", output)
        self.assertEqual(self.events().count("download"), 1)
        self.assertEqual(self.events().count("install:ohmyzsh"), 1)
        self.assertTrue((self.omz / "oh-my-zsh.sh").is_file())
        self.assertTrue((self.custom / "themes/powerlevel10k/powerlevel10k.zsh-theme").is_file())
        for plugin in ("zsh-autosuggestions", "zsh-syntax-highlighting"):
            self.assertTrue((self.custom / f"plugins/{plugin}/{plugin}.zsh").is_file())
        for plugin in ("zsh-completions", "zsh-history-substring-search"):
            self.assertFalse((self.custom / "plugins" / plugin).exists())
        self.assertEqual((self.home / ".zshrc").read_text(), self.original_rc)
        self.assertFalse((self.home / ".zshrc.pre-oh-my-zsh").exists())
        self.assertEqual((self.base / "args-ohmyzsh").read_text().splitlines(),
                         ["--unattended", "--keep-zshrc"])
        context = self.context("ohmyzsh")
        self.assertEqual((context["CHSH"], context["RUNZSH"], context["KEEP_ZSHRC"]),
                         ("no", "no", "yes"))
        self.assertEqual(list(self.custom.glob("*/.acfs-shell.*")), [])

    def test_normal_update_and_dry_run_do_not_provision_missing_shell(self):
        for flags in ({"TEST_FORCE": "false"}, {"TEST_DRY_RUN": "true"}):
            with self.subTest(flags=flags):
                self.assertIn("COUNTS=0,3,0,0", self.shell(**flags))
                self.assertEqual(self.events(), [])
                self.assertFalse(self.omz.exists())

    def test_saved_selection_and_category_disable_forced_shell_provisioning(self):
        self.selection("tools.zoxide")
        self.assertIn("COUNTS=0,3,0,0", self.shell())
        self.selection("shell.omz")
        self.assertIn("COUNTS=0,0,0,0", self.shell('UPDATE_SHELL=false\nupdate_shell\nresult'))
        self.assertEqual(self.events(), [])
        self.assertFalse(self.omz.exists())

    def test_full_shell_dispatch_repairs_selected_framework(self):
        output = self.shell("update_shell\nresult")
        # The full dispatcher also repairs profile/loader files; their success
        # count is independent of the four missing framework components.
        # Skipped: Atuin, zoxide, LazyGit and LazyDocker.
        self.assertRegex(output, r"COUNTS=\d+,4,0,0")
        self.assertTrue((self.omz / "oh-my-zsh.sh").is_file())
        self.assertTrue((self.custom / "themes/powerlevel10k/powerlevel10k.zsh-theme").is_file())
        for plugin in ("zsh-autosuggestions", "zsh-syntax-highlighting"):
            self.assertTrue((self.custom / f"plugins/{plugin}/{plugin}.zsh").is_file())

    def test_both_framework_hold_names_block_install_and_dependent_directories(self):
        for held in ("omz", "ohmyzsh"):
            with self.subTest(held=held):
                output = self.shell(r'''
update_tool_hold_details() {
    [[ "$1" == "$TEST_HELD" ]] || return 1
    UPDATE_LAST_HOLD_TOOL="$1"
    UPDATE_LAST_HOLD_DETAILS='owner=fixture reason=maintenance'
}
''' + self.ALL_RUNTIMES + 'printf "HELD=%s\\n" "$HELD_COUNT"\n', TEST_HELD=held)
                self.assertIn("HELD=1", output)
                self.assertIn("COUNTS=0,4,0,0", output)
                self.assertEqual(self.events(), [])
                self.assertFalse(self.omz.exists())

    def test_component_holds_preserve_other_selected_repairs(self):
        self.ready_omz()
        output = self.shell(r'''
update_tool_hold_details() {
    case "$1" in p10k|zsh-autosuggestions) ;; *) return 1 ;; esac
    UPDATE_LAST_HOLD_TOOL="$1"
    UPDATE_LAST_HOLD_DETAILS='owner=fixture reason=maintenance'
}
''' + self.ALL_RUNTIMES)
        self.assertIn("COUNTS=1,3,0,0", output)
        self.assertFalse((self.custom / "themes/powerlevel10k").exists())
        self.assertFalse((self.custom / "plugins/zsh-autosuggestions").exists())
        self.assertTrue((self.custom / "plugins/zsh-syntax-highlighting/.git").is_dir())

    def test_checksum_refusal_blocks_framework_and_dependent_clones(self):
        output = self.shell(TEST_PIN="1" * 64)
        self.assertIn("COUNTS=0,3,1,1", output)
        self.assertEqual(self.events(), ["download", "refresh"])
        self.assertFalse(self.omz.exists())

    def test_empty_successful_installer_is_failure_and_cannot_block_later_repair(self):
        output = self.shell(TEST_PAYLOAD="missing")
        self.assertIn("COUNTS=0,3,1,0", output)
        self.assertFalse(self.omz.exists())
        self.assertIn("COUNTS=4,0,0,0", self.shell())

    @unittest.skipIf(os.geteuid() == 0, "root can read mode-000 fixtures; covered as ordinary user")
    def test_unreadable_framework_payload_fails_before_dependent_clones(self):
        self.assertIn("COUNTS=0,3,1,0", self.shell(TEST_PAYLOAD="unreadable"))
        self.assertFalse(self.custom.exists())

    def test_installer_native_exit_95_remains_ordinary_failure(self):
        self.assertIn("COUNTS=0,3,1,0", self.shell(TEST_INSTALLER_EXIT="95"))
        self.assertFalse(self.omz.exists())

    def test_framework_path_collision_is_preserved_without_download(self):
        self.omz.symlink_to(self.base / "uncreated-user-directory", target_is_directory=True)
        output = self.shell()
        self.assertIn("COUNTS=0,3,1,0", output)
        self.assertTrue(self.omz.is_symlink())
        self.assertEqual(self.events(), [])

    def test_component_file_collision_is_preserved_while_other_repairs_continue(self):
        self.ready_omz()
        theme = self.custom / "themes/powerlevel10k"
        theme.parent.mkdir(parents=True)
        theme.write_text("preserve user data\n")
        self.assertIn("COUNTS=2,1,1,0", self.shell())
        self.assertEqual(theme.read_text(), "preserve user data\n")
        self.assertTrue((self.custom / "plugins/zsh-autosuggestions/.git").is_dir())

    def test_invalid_clone_stays_staged_and_force_can_retry(self):
        self.ready_omz()
        invalid = self.publish("invalid-theme.git", "README.md")
        self.git_config(f'[url "{invalid.as_uri()}"]\n'
                        '    insteadOf = https://github.com/romkatv/powerlevel10k.git\n')
        output = self.shell("update_p10k\nresult")
        self.assertIn("COUNTS=0,0,1,0", output)
        self.assertFalse((self.custom / "themes/powerlevel10k").exists())
        stages = list((self.custom / "themes").glob(".acfs-shell.*/tree/README.md"))
        self.assertEqual(len(stages), 1)
        self.git_config()
        self.assertIn("COUNTS=1,0,0,0", self.shell("update_p10k\nresult"))
        self.assertTrue(stages[0].exists())

    def test_same_account_relative_shell_paths_are_resolved_before_changing_cwd(self):
        config = self.base / "custom dotfiles"
        config.mkdir()
        (config / ".zshrc").write_text(self.original_rc)
        output = self.shell(ZSH="custom omz", ZSH_CUSTOM="custom plugins", ZDOTDIR="custom dotfiles")
        self.assertIn("COUNTS=4,0,0,0", output)
        self.assertEqual(self.context("ohmyzsh")["ZSH"], str(self.base / "custom omz"))
        self.assertEqual(self.context("ohmyzsh")["ZDOTDIR"], str(config))
        self.assertTrue((self.base / "custom plugins/themes/powerlevel10k/.git").is_dir())
        self.assertFalse(self.omz.exists())
        self.assertEqual((config / ".zshrc").read_text(), self.original_rc)

    def test_cross_account_repair_ignores_operator_shell_and_git_selectors(self):
        output = self.shell(
            TEST_CURRENT_USER="operator", ZSH=str(self.base / "operator omz"),
            ZSH_CUSTOM=str(self.base / "operator plugins"), ZDOTDIR=str(self.base / "operator dotfiles"),
            GIT_DIR=str(self.base / "operator git"), GIT_CONFIG_GLOBAL="/dev/null", GH_TOKEN="operator-token",  # ubs:ignore[py.security.hardcoded-secrets] Synthetic token tests cross-account environment isolation.
        )
        self.assertIn("COUNTS=4,0,0,0", output)
        context = self.context("ohmyzsh")
        self.assertEqual(context["HOME"], str(self.home))
        self.assertEqual(context["ZSH"], str(self.omz))
        self.assertEqual((context["ZDOTDIR"], context["GIT_DIR"], context["GH_TOKEN"]), ("", "", ""))
        for name in ("operator omz", "operator plugins", "operator dotfiles", "operator git"):
            self.assertFalse((self.base / name).exists())

    def test_installer_cannot_inherit_source_redirection_or_shell_startup_hooks(self):
        hook = self.base / "operator startup.sh"
        hook.write_text('printf "startup-hook\\n" >> "$TEST_ROOT/events"\n')
        output = self.shell(r'''
export BASH_ENV="$TEST_ROOT/operator startup.sh"
export REPO=operator/other REMOTE=https://fixture.invalid/other.git BRANCH=other
export GIT_DIR="$TEST_ROOT/operator repository"
''' + self.ALL_RUNTIMES)
        self.assertIn("COUNTS=4,0,0,0", output)
        self.assertNotIn("startup-hook", self.events())
        context = self.context("ohmyzsh")
        self.assertEqual((context["REPO"], context["REMOTE"], context["BRANCH"], context["GIT_DIR"]),
                         ("", "", "", ""))



class AntigravityRepairTests(unittest.TestCase):
    """Exercise forced native repair, real pins, staging, guards and recovery."""

    INSTALLER = r'''#!/bin/bash
set -eu
printf 'installer\n' >> "$TEST_ROOT/events"
[[ $# == 2 && "$1" == --dir ]] || exit 31
target_bin="$2"
printf '%s\n' "$target_bin" > "$TEST_ROOT/vendor-dir"
printf '%s\n' "$HOME" > "$TEST_ROOT/vendor-home"
# Match the pinned vendor's existing-file no-op and native install handoff.
if [[ -f "$target_bin/agy" ]]; then
    printf 'vendor-noop\n' >> "$TEST_ROOT/events"
    exit 0
fi
if [[ -f "$TEST_LIVE_BIN/agy" ]]; then
    printf 'live-command-retained\n' >> "$TEST_ROOT/events"
fi
mkdir -p "$target_bin"
case "${TEST_INSTALLER_MODE:-good}" in
    missing) exit 0 ;;
    wrapper) cp "$TEST_ROOT/launcher" "$target_bin/agy" ;;
    symlink) ln -s "$TEST_ROOT/payload" "$target_bin/agy"; exit 0 ;;
    broken) printf '#!/bin/sh\nexit 127\n' > "$target_bin/agy" ;;
    empty) printf '#!/bin/sh\nexit 0\n' > "$target_bin/agy" ;;
    *) cp "$TEST_ROOT/payload" "$target_bin/agy" ;;
esac
chmod 0755 "$target_bin/agy"
[[ "${TEST_INSTALLER_MODE:-good}" != partial-failure ]] || exit 42
"$target_bin/agy" install --dir "$target_bin" || true
'''

    PAYLOAD = r'''#!/bin/sh
printf 'payload:%s:%s\n' "$HOME" "$*" >> "$TEST_ROOT/events"
if [ "${TEST_PROBE_PIN_STATUS:-false}" = true ] && [ "$0" = "$TEST_LIVE_BIN/agy-real" ]; then
    exit 95
fi
case " $* " in
    *" --version "*) printf 'agy-native-repaired 2.0.0\n'; exit 0 ;;
    *) exit 29 ;;
esac
'''

    SETUP = r'''
eval "$agy_target_runner"
eval "$agy_shared_verifier"
eval "$agy_snapshot"
eval "$agy_hold_lookup"
source "$REPO_ROOT/scripts/lib/state.sh"
ACFS_REPO_ROOT="$REPO_ROOT"
_UPDATE_STATE_LIBRARY="$REPO_ROOT/scripts/lib/state.sh"
_UPDATE_MANIFEST_INDEX="$REPO_ROOT/scripts/generated/manifest_index.sh"
FORCE_MODE="${TEST_FORCE:-true}"
DRY_RUN="${TEST_DRY_RUN:-false}"
UPDATE_CMD_TIMEOUT=3
UPDATE_SMOKE_TIMEOUT=2
update_current_user() { printf 'fixture\n'; }
update_getent_passwd_entry() {
    [[ "$1" == fixture ]] || return 1
    printf 'fixture:x:2001:2001:Fixture:%s:/bin/bash\n' "$TARGET_HOME"
}
capture_version_before() { VERSION_BEFORE["$1"]=fixture; }
capture_version_after() { return 1; }
update_remove_target_installer_tmpdir() { :; }
KNOWN_INSTALLERS[antigravity]="https://fixture.invalid/antigravity.sh"
if [[ "${TEST_PRIME_FAILURE:-false}" == true || "${TEST_TAMPER_BACKUP:-false}" == true ]]; then
    update_run_bounded_in_target_context() {
        if [[ " $* " == *" --acfs-prime-settings "* ]]; then
            if [[ "${TEST_TAMPER_BACKUP:-false}" == true ]]; then
                mv "$recovery_dir/original/agy-real" "$recovery_dir/original/saved-agy-real"
                ln -s "$TEST_ROOT/payload" "$recovery_dir/original/agy-real"
            fi
            return 47
        fi
        ( eval "$agy_bounded_runner"; update_run_bounded_in_target_context "$@" )
    }
fi
update_agents
result
if [[ "${TEST_VERIFY_MANIFEST:-false}" == true ]]; then
    source "$REPO_ROOT/scripts/generated/manifest_index.sh"
    export ACFS_BIN_DIR="$TEST_LIVE_BIN"
    eval "${ACFS_MODULE_INSTALLED_CHECK[agents.antigravity]}" || exit 11
    eval "${ACFS_MODULE_VERIFY_COMMAND[agents.antigravity.0]}" || exit 12
    printf 'MANIFEST_READY\n'
fi
'''

    def setUp(self):
        self.base = Path(tempfile.mkdtemp(prefix="acfs-agy-repair-"))
        self.home = self.base / "target home"
        self.acfs = self.home / ".acfs"
        self.acfs.mkdir(parents=True)
        self.bin = self.home / ".local/bin"
        self.launcher = (ROOT / "scripts/lib/agy_locked.py").read_bytes()
        (self.base / "launcher").write_bytes(self.launcher)
        (self.base / "installer.sh").write_text(self.INSTALLER)
        (self.base / "payload").write_text(self.PAYLOAD)
        (self.base / "payload").chmod(0o755)
        self.select("agents.antigravity")
        digest = hashlib.sha256(self.INSTALLER.encode()).hexdigest()
        self.env = {
            "PATH": "/usr/bin:/bin", "HOME": str(self.home),
            "TARGET_USER": "fixture", "TARGET_HOME": str(self.home),
            "TEST_ROOT": str(self.base), "REPO_ROOT": str(ROOT),
            "TMPDIR": str(self.base), "TEST_PIN": digest, "TEST_ACTUAL": digest,
            "TEST_NEW_ACTUAL": digest, "NO_COLOR": "1", "ACFS_INTERACTIVE": "false",
            "UPDATE_TEST_LIBRARY": os.environ.get(
                "ACFS_UPDATE_TEST_LIBRARY", str(ROOT / "scripts/lib/update.sh")),
        }

    def select(self, *modules):
        (self.acfs / "state.json").write_text(json.dumps({
            "schema_version": 3, "mode": "safe", "target_user": "fixture",
            "target_home": str(self.home), "bin_dir": str(self.bin),
            "module_selection": {"schema_version": 1, "selected_modules": list(modules)},
        }))

    def seed(self, *, native=None, raw=False):
        self.bin.mkdir(parents=True, exist_ok=True)
        if raw:
            (self.bin / "agy").write_text("#!/bin/sh\nprintf 'old-native 1.0.0\\n'\n")
            (self.bin / "agy").chmod(0o755)
        else:
            for name in ("agy", "agy-locked", "gmi"):
                (self.bin / name).write_bytes(self.launcher + b"\n# retained previous launcher\n")
                (self.bin / name).chmod(0o755)
        if native is not None:
            (self.bin / "agy-real").write_text(native)
            (self.bin / "agy-real").chmod(0o755)

    def snapshot(self):
        return {name: ((self.bin / name).read_bytes(), (self.bin / name).stat().st_mode)
                if (self.bin / name).is_file() else None
                for name in ("agy", "agy-real", "agy-locked", "gmi")}

    def events(self):
        path = self.base / "events"
        return path.read_text().splitlines() if path.exists() else []

    def shell(self, **env):
        prefix = r'''
source "$UPDATE_TEST_LIBRARY"
agy_target_runner="$(declare -f update_run_in_target_context)"
agy_shared_verifier="$(declare -f update_verify_tool_or_rollback)"
agy_snapshot="$(declare -f update_snapshot_tool_binary)"
agy_hold_lookup="$(declare -f update_tool_hold_details)"
agy_bounded_runner="$(declare -f update_run_bounded_in_target_context)"
'''
        result = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-c", prefix + COMMON + self.SETUP],
            env=self.env | {"TEST_LIVE_BIN": str(self.bin)} | env,
            cwd=self.base, text=True, capture_output=True, timeout=30,
        )
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output + "\nArtifacts: " + str(self.base))
        return output

    def assert_repaired(self):
        output = self.shell(TEST_VERIFY_MANIFEST="true")
        self.assertIn("COUNTS=1,5,0,0", output)
        self.assertIn("MANIFEST_READY", output)
        self.assertEqual((self.bin / "agy-real").read_text(), self.PAYLOAD)
        for name in ("agy", "agy-locked", "gmi"):
            self.assertEqual((self.bin / name).read_bytes(), self.launcher)
        self.assertIn("live-command-retained", self.events())
        self.assertNotIn("vendor-noop", self.events())
        vendor_dir = Path((self.base / "vendor-dir").read_text().strip())
        vendor_home = Path((self.base / "vendor-home").read_text().strip())
        self.assertEqual(vendor_dir.parent, vendor_home.parent)
        self.assertEqual(vendor_dir.name, "candidate")
        self.assertEqual(vendor_home.name, "vendor-home")
        self.assertTrue(vendor_home.is_relative_to(self.home / ".cache/acfs/installer-tmp"))
        self.assertTrue(any(event.startswith(f"payload:{self.home}:")
                            and "--version" in event for event in self.events()))
        self.assertFalse((self.home / ".bashrc").exists())
        self.assertFalse((self.home / ".zshrc").exists())

    def test_force_repairs_missing_native_beside_surviving_guarded_commands(self):
        self.seed()
        self.assert_repaired()

    def test_force_repairs_broken_native_in_checkpoint_custom_bin(self):
        self.bin = self.home / "custom commands"
        self.select("agents.antigravity")
        self.seed(native="#!/bin/sh\nexit 127\n")
        unrelated = self.home / ".local/bin"
        unrelated.mkdir(parents=True)
        for name in ("agy", "agy-real"):
            path = unrelated / name
            path.write_text("#!/bin/sh\necho foreign >> \"$TEST_ROOT/events\"\n")
            path.chmod(0o755)
        previous = {path: path.read_bytes() for path in unrelated.iterdir()}
        self.assert_repaired()
        self.assertEqual({path: path.read_bytes() for path in unrelated.iterdir()}, previous)
        self.assertNotIn("foreign", self.events())

    def test_force_does_not_migrate_old_raw_agy_over_the_repaired_native(self):
        self.seed(raw=True)
        self.assert_repaired()

    def test_rejected_candidates_leave_existing_command_files_untouched(self):
        for mode in ("missing", "broken", "empty", "wrapper", "symlink", "partial-failure"):
            with self.subTest(mode=mode):
                self.setUp()
                self.seed(native="#!/bin/sh\nprintf 'old-native 1.0.0\\n'\n")
                previous = self.snapshot()
                output = self.shell(TEST_INSTALLER_MODE=mode)
                self.assertIn("COUNTS=0,5,1,0", output)
                self.assertEqual(self.snapshot(), previous)
                self.assertIn("live-command-retained", self.events())

    def test_checksum_refusal_preserves_commands_and_is_reported_as_a_pin_failure(self):
        self.seed(native="#!/bin/sh\nprintf 'old-native 1.0.0\\n'\n")
        previous = self.snapshot()
        output = self.shell(TEST_PIN="1" * 64)
        self.assertIn("COUNTS=0,5,1,1", output)
        self.assertEqual(self.snapshot(), previous)
        self.assertNotIn("installer", self.events())
        self.assertFalse(any(event.startswith("payload:") for event in self.events()))

    def test_failed_guard_refresh_restores_prior_present_and_absent_commands(self):
        for native in (None, "#!/bin/sh\nprintf 'old-native 1.0.0\\n'\n"):
            with self.subTest(had_native=native is not None):
                self.setUp()
                self.seed(native=native)
                previous = self.snapshot()
                output = self.shell(TEST_PRIME_FAILURE="true")
                self.assertIn("COUNTS=0,5,1,0", output)
                self.assertEqual(self.snapshot(), previous)
                self.assertIn("prior command files restored", (self.base / "update.log").read_text())

    def test_native_probe_exit_95_is_an_ordinary_repair_failure(self):
        self.seed(native="#!/bin/sh\nprintf 'old-native 1.0.0\\n'\n")
        previous = self.snapshot()
        output = self.shell(TEST_PROBE_PIN_STATUS="true")
        self.assertIn("COUNTS=0,5,1,0", output)
        self.assertEqual(self.snapshot(), previous)

    def test_changed_retained_backup_is_never_followed_or_published(self):
        self.seed(native="#!/bin/sh\nprintf 'old-native 1.0.0\\n'\n")
        output = self.shell(TEST_TAMPER_BACKUP="true")
        self.assertIn("COUNTS=0,5,1,0", output)
        self.assertFalse((self.bin / "agy-real").is_symlink())
        self.assertIn("recovery refuses changed retained file", (self.base / "update.log").read_text())
        self.assertIn("command recovery was incomplete", (self.base / "update.log").read_text())

    def test_force_repair_honors_scope_hold_and_dry_run_before_acquisition(self):
        for policy in ("excluded", "held", "dry-run"):
            with self.subTest(policy=policy):
                self.setUp()
                self.seed(native="#!/bin/sh\nexit 127\n")
                previous = self.snapshot()
                if policy == "excluded":
                    self.select("acfs.update")
                elif policy == "held":
                    (self.acfs / "holds.yaml").write_text(
                        'holds:\n  antigravity:\n    held_version: "current"\n'
                        '    owner: "operator"\n    reason: "keep version"\n'
                        '    expiry: "2999-12-31"\n')
                output = self.shell(TEST_DRY_RUN=str(policy == "dry-run").lower())
                expected_skips = 0 if policy == "excluded" else 6
                self.assertIn(f"COUNTS=0,{expected_skips},0,0", output)
                self.assertEqual(self.snapshot(), previous)
                self.assertEqual(self.events(), [])
                self.assertFalse((self.home / ".cache/acfs/installer-tmp").exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
