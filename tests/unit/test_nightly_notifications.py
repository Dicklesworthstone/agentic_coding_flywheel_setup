#!/usr/bin/env python3
"""Tests for ntfy delivery from systemd oneshot nightly updates and agent hooks.

Run: python3 -m unittest discover -s tests/unit -p test_nightly_notifications.py -v
Nothing leaves this machine: the nightly tests replace curl, and the agent
tests deliver to a server on 127.0.0.1.
"""
import fcntl
import http.server
import json
import os
from pathlib import Path
import queue
import subprocess
import tempfile
import threading
import unittest

ROOT = Path(__file__).resolve().parents[2]
NOTIFICATIONS = ROOT / "scripts/lib/notifications.sh"
NOTIFY = ROOT / "scripts/lib/notify.sh"
NIGHTLY = ROOT / "scripts/lib/nightly_update.sh"


class NightlyNotificationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="acfs-notify-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.curl = self.root / "fake-curl"
        self.marker = self.root / "delivered"
        self.curl.write_text(
            '#!/usr/bin/env bash\n'
            'sleep 0.15\n'
            'printf "%s\\n" "$*" >> "$DELIVERY_MARKER"\n'
        )
        self.curl.chmod(0o755)
        self.env = {
            **os.environ,
            "HOME": str(self.root),
            "TARGET_HOME": str(self.root),
            "ACFS_NTFY_ENABLED": "true",
            "ACFS_NTFY_TOPIC": "test-topic",
            "ACFS_NTFY_SERVER": "https://ntfy.invalid",
            "ACFS_NTFY_DEBOUNCE_SECONDS": "0",
            "DELIVERY_MARKER": str(self.marker),
            "FAKE_CURL": str(self.curl),
        }

    def run_notify(self, script, **env):
        result = subprocess.run(
            ["bash", "-c", script, "test", str(NOTIFY), str(self.curl)],
            env={**self.env, **env},
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            timeout=5,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    def test_sync_update_success_completes_delivery_before_return(self):
        # The caller must not return before the curl child has finished.
        self.run_notify(
            'source "$1"; '
            '_acfs_notify_system_binary_path() { '
            '  if [[ "$1" == curl ]]; then printf "%s\\n" "$FAKE_CURL"; '
            '  else command -v "$1"; fi; '
            '}; '
            'ACFS_NTFY_SYNC=true; acfs_notify_update_success'
        )
        self.assertTrue(self.marker.exists(), "notification was still in flight")
        delivered = self.marker.read_text()
        self.assertIn("Title: ACFS Update Complete", delivered)
        self.assertIn("https://ntfy.invalid/test-topic", delivered)

    def test_message_starting_with_at_sign_is_sent_as_text(self):
        # curl reads "-d @name" from the file called name.
        self.run_notify(
            'source "$1"; '
            '_acfs_notify_system_binary_path() { '
            '  if [[ "$1" == curl ]]; then printf "%s\\n" "$FAKE_CURL"; '
            '  else command -v "$1"; fi; '
            '}; '
            'ACFS_NTFY_SYNC=true; acfs_notify "Title" "@/etc/hostname"'
        )
        self.assertIn("--data-raw @/etc/hostname", self.marker.read_text())

    def test_sync_update_failure_is_best_effort(self):
        self.curl.write_text('#!/usr/bin/env bash\nexit 22\n')
        self.run_notify(
            'source "$1"; '
            '_acfs_notify_system_binary_path() { '
            '  if [[ "$1" == curl ]]; then printf "%s\\n" "$FAKE_CURL"; '
            '  else command -v "$1"; fi; '
            '}; '
            'ACFS_NTFY_SYNC=true; acfs_notify_update_failure "partial failure"'
        )

    def prepare_nightly(self):
        """Execute the complete wrapper with inert updates and host probes."""
        self.acfs = self.root / ".acfs"
        self.updater = self.acfs / "bin/acfs-update"
        self.updater.parent.mkdir(parents=True)
        self.updater.write_text(
            '#!/usr/bin/env bash\n'
            'if [[ "${1:-}" == --help ]]; then echo --no-self-update; exit 0; fi\n'
            'printf "ran\\n" >> "$FIXTURE/updates"\n'
            'if [[ "${FIXTURE_SIGNAL:-}" == TERM ]]; then kill -TERM "$PPID"; fi\n'
            'exit "${FIXTURE_UPDATE_RC:-0}"\n'
        )
        self.updater.chmod(0o755)
        notify = self.acfs / "scripts/lib/notify.sh"
        notify.parent.mkdir(parents=True)
        notify.write_text(NOTIFY.read_text() + r'''
_acfs_notify_system_binary_path() {
    if [[ "$1" == curl ]]; then printf '%s\n' "$FAKE_CURL"
    else command -v "$1"; fi
}
''')
        mocks = self.root / "mocks.sh"
        mocks.write_text(r'''
nproc() { printf '8\n'; }
awk() {
    if [[ "${2:-}" == /proc/loadavg ]]; then printf '%s\n' "${FIXTURE_LOAD:-0.5}"
    else command awk "$@"; fi
}
df() { printf 'Avail\n8388608\n'; }
date() {
    if [[ "${1:-}" == +%Y-%m-%d-%H%M%S && -n "${FIXTURE_TIMESTAMP:-}" ]]; then
        printf '%s\n' "$FIXTURE_TIMESTAMP"
    else command date "$@"; fi
}
find() { return 0; }
rm() { printf 'unexpected cleanup\n' >&2; return 99; }
mkdir() {
    if [[ "${FIXTURE_LOG_FAILURE:-false}" == true && "${2:-}" == "$ACFS_HOME/logs/updates" ]]; then
        return 72
    fi
    command mkdir "$@"
}
mktemp() {
    if [[ "$1" == "$ACFS_HOME/nightly-update.state."* ]]; then
        if [[ "${FIXTURE_STATE_WRITE_FAILURE:-false}" == true ||
              ( "${FIXTURE_STATE_WRITE_FAILURE:-false}" == after-update && -e "$FIXTURE/updates" ) ]]; then
            return 71
        fi
    fi
    command mktemp "$@"
}
''')
        self.env.update({
            "ACFS_HOME": str(self.acfs),
            "ACFS_STATE_FILE": str(self.acfs / "state.json"),
            "ACFS_SYSTEM_STATE_FILE": str(self.root / "no-system-state.json"),
            "ACFS_BIN_DIR": str(self.updater.parent),
            "ACFS_NIGHTLY_MAX_RETRIES": "0",
            "ACFS_NIGHTLY_RETRY_DELAY_SECONDS": "1",
            "ACFS_NIGHTLY_SELF_UPDATE": "false",
            "ACFS_NIGHTLY_HELP_TIMEOUT_SECONDS": "1",
            "BASH_ENV": str(mocks),
            "FIXTURE": str(self.root),
        })
        self.env.pop("TARGET_USER", None)

    def run_nightly(self, rc=0, **env):
        # Use a file, not captured pipes: an asynchronous notification must not
        # look synchronous merely because its child keeps stdout open.
        output = self.root / "wrapper-output"
        with output.open("w") as stream:
            result = subprocess.run(
                ["bash", str(NIGHTLY)], env={**self.env, **env},
                stdout=stream, stderr=subprocess.STDOUT, timeout=10,
            )
        self.assertEqual(result.returncode, rc, output.read_text())
        return output.read_text()

    def assert_delivery(self, title, detail=""):
        self.assertTrue(self.marker.exists(), "wrapper exited without delivering its result")
        deliveries = self.marker.read_text().splitlines()
        self.assertEqual(len(deliveries), 1, deliveries)
        self.assertIn(f"Title: ACFS Update {title}", deliveries[0])
        self.assertIn(detail, deliveries[0])

    def test_wrapper_success_waits_for_one_delivery(self):
        self.prepare_nightly()
        self.run_nightly()
        self.assert_delivery("Complete")

    def test_wrapper_partial_failure_delivers_once_and_preserves_status(self):
        self.prepare_nightly()
        self.run_nightly(rc=2, FIXTURE_UPDATE_RC="2")
        self.assert_delivery("Failed", "partial failure")

    def test_wrapper_failure_delivers_once_and_preserves_status(self):
        self.prepare_nightly()
        self.run_nightly(rc=23, FIXTURE_UPDATE_RC="23")
        self.assert_delivery("Failed", "exit code 23")

    def test_missing_updater_notifies_before_exiting(self):
        self.prepare_nightly()
        self.updater.chmod(0o644)
        self.run_nightly(rc=1)
        self.assert_delivery("Failed", "locating acfs-update")
        self.assertFalse((self.root / "updates").exists())

    def test_log_setup_failure_notifies_without_starting_update(self):
        self.prepare_nightly()
        self.run_nightly(rc=72, FIXTURE_LOG_FAILURE="true")
        self.assert_delivery("Failed", "preparing nightly log")
        self.assertFalse((self.root / "updates").exists())
        self.assertFalse((self.acfs / "nightly-update.state").exists())

    def test_unwritable_log_is_rejected_before_asynchronous_tee(self):
        self.prepare_nightly()
        (self.acfs / "logs/updates/nightly-fixed.log").mkdir(parents=True)
        self.run_nightly(rc=1, FIXTURE_TIMESTAMP="fixed")
        self.assert_delivery("Failed", "preparing nightly log")
        self.assertFalse((self.root / "updates").exists())
        self.assertFalse((self.acfs / "nightly-update.state").exists())

    def test_health_state_write_failure_notifies_without_starting_update(self):
        self.prepare_nightly()
        self.run_nightly(rc=1, FIXTURE_STATE_WRITE_FAILURE="true")
        self.assert_delivery("Failed", "persisting nightly health state")
        self.assertFalse((self.root / "updates").exists())

    def test_final_health_state_write_failure_never_notifies_success(self):
        self.prepare_nightly()
        self.run_nightly(rc=1, FIXTURE_STATE_WRITE_FAILURE="after-update")
        self.assert_delivery("Failed", "persisting nightly health state")
        self.assertTrue((self.root / "updates").exists())

    def test_final_health_state_write_failure_keeps_updater_failure_status(self):
        self.prepare_nightly()
        self.run_nightly(
            rc=23,
            FIXTURE_UPDATE_RC="23",
            FIXTURE_STATE_WRITE_FAILURE="after-update",
        )
        self.assert_delivery("Failed", "persisting nightly health state")
        self.assertTrue((self.root / "updates").exists())

    def test_invalid_health_state_notifies_without_replacing_evidence(self):
        self.prepare_nightly()
        state = self.acfs / "nightly-update.state"
        state.write_text("invalid health record\n")
        self.run_nightly(rc=1)
        self.assert_delivery("Failed", "reading nightly health state")
        self.assertEqual(state.read_text(), "invalid health record\n")
        self.assertFalse((self.root / "updates").exists())

    def test_signal_notifies_once_and_keeps_signal_status(self):
        self.prepare_nightly()
        self.run_nightly(rc=143, FIXTURE_SIGNAL="TERM")
        self.assert_delivery("Failed", "exit code 143")

    def test_resource_deferral_does_not_send_failure_or_success(self):
        self.prepare_nightly()
        self.run_nightly(FIXTURE_LOAD="12")
        self.assertFalse(self.marker.exists())
        self.assertFalse((self.root / "updates").exists())

    def test_lock_contention_does_not_notify_or_overwrite_running_health(self):
        self.prepare_nightly()
        state = self.acfs / "nightly-update.state"
        state.write_text("another invocation owns this record\n")
        fd = os.open(self.acfs, os.O_RDONLY | os.O_DIRECTORY)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            self.run_nightly()
        finally:
            os.close(fd)
        self.assertFalse(self.marker.exists())
        self.assertEqual(state.read_text(), "another invocation owns this record\n")
        self.assertFalse((self.root / "updates").exists())

    def test_failing_options_probe_notifies_without_running_update(self):
        self.prepare_nightly()
        self.updater.write_text(
            '#!/usr/bin/env bash\n'
            'if [[ "$1" == --help ]]; then echo "bootstrap checksum mismatch" >&2; exit 27; fi\n'
            'printf "ran\\n" >> "$FIXTURE/updates"\n'
        )
        output = self.run_nightly(rc=1)
        self.assert_delivery("Failed", "checking acfs-update options")
        self.assertIn("bootstrap checksum mismatch", output)
        self.assertFalse((self.root / "updates").exists())

    def test_older_updater_without_self_update_option_remains_usable(self):
        self.prepare_nightly()
        self.updater.write_text(
            '#!/usr/bin/env bash\n'
            'if [[ "$1" == --help ]]; then echo "Usage: acfs-update --yes --quiet"; exit 0; fi\n'
            'printf "%s\\n" "$*" >> "$FIXTURE/updates"\n'
        )
        self.run_nightly()
        self.assert_delivery("Complete")
        self.assertEqual((self.root / "updates").read_text(), "--yes --quiet\n")

    def test_invalid_options_deadline_cannot_disable_the_bound(self):
        self.prepare_nightly()
        self.run_nightly(rc=1, ACFS_NIGHTLY_HELP_TIMEOUT_SECONDS="0")
        self.assert_delivery("Failed", "checking acfs-update options")
        self.assertFalse((self.root / "updates").exists())

    def test_term_resistant_options_probe_is_bounded_and_notified(self):
        self.prepare_nightly()
        self.updater.write_text(
            '#!/usr/bin/env bash\n'
            'if [[ "$1" == --help ]]; then trap "" TERM; sleep 4; exit 0; fi\n'
            'printf "ran\\n" >> "$FIXTURE/updates"\n'
        )
        self.run_nightly(rc=1)
        self.assert_delivery("Failed", "checking acfs-update options")
        self.assertFalse((self.root / "updates").exists())

    def test_orphaned_options_output_cannot_outlive_the_deadline(self):
        self.prepare_nightly()
        self.updater.write_text(
            '#!/usr/bin/env bash\n'
            'if [[ "$1" == --help ]]; then (trap "" TERM; sleep 4) & exit 0; fi\n'
            'printf "ran\\n" >> "$FIXTURE/updates"\n'
        )
        self.run_nightly(rc=1)
        self.assert_delivery("Failed", "checking acfs-update options")
        self.assertFalse((self.root / "updates").exists())

    def test_invalid_checkpoint_is_inert_before_notification_loading(self):
        self.prepare_nightly()
        self.run_nightly(rc=1, ACFS_STATE_FILE="relative.json")
        self.assertFalse(self.marker.exists())
        self.assertFalse((self.acfs / "logs").exists())
        self.assertFalse((self.root / "updates").exists())

    def test_failed_delivery_does_not_mask_updater_failure(self):
        self.prepare_nightly()
        self.curl.write_text('#!/usr/bin/env bash\nexit 22\n')
        self.run_nightly(rc=23, FIXTURE_UPDATE_RC="23")


class AgentNotificationTests(unittest.TestCase):
    """'acfs notifications agents': the hooks it writes are run as an agent runs
    them, and the system's own curl delivers to a server on this machine."""

    PAYLOAD = json.dumps({
        "message": "SECRET question", "last_assistant_message": "SECRET reply",
        "tool_input": {"command": "SECRET command"},
    })

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="acfs-agents-test-")
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name).resolve() / "home dir"
        self.project = self.home / "my-project"
        self.project.mkdir(parents=True)
        self.claude = self.home / ".claude/settings.json"
        self.codex = self.home / ".codex/hooks.json"
        for settings in (self.claude, self.codex):
            settings.parent.mkdir()

        self.received = received = queue.Queue()

        class Ntfy(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                body = self.rfile.read(int(self.headers["Content-Length"])).decode()
                received.put((self.path, self.headers["Title"], body, str(self.headers)))
                self.send_response(200)
                self.end_headers()

            def log_message(self, *_args):
                pass

        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Ntfy)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.config = self.home / ".config/acfs/config.yaml"
        self.config.parent.mkdir(parents=True)
        self.configure(enabled="true", port=server.server_port)

        kept = {key: value for key, value in os.environ.items()
                if not key.startswith("ACFS_") and key not in
                ("TARGET_USER", "CLAUDE_CONFIG_DIR", "CODEX_HOME", "CLAUDE_PROJECT_DIR")}
        self.env = {**kept, "HOME": str(self.home), "TARGET_HOME": str(self.home)}

    def configure(self, enabled, port=1):
        self.config.write_text(
            f"ntfy_enabled: {enabled}\nntfy_topic: agents-topic\n"
            f"ntfy_server: http://127.0.0.1:{port}\n")

    def agents(self, action, rc=0):
        result = subprocess.run(
            ["bash", str(NOTIFICATIONS), "agents", action], env=self.env,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120)
        self.assertEqual(result.returncode, rc, result.stdout)
        return result.stdout

    def hook(self, settings, event, matcher=None):
        groups = json.loads(settings.read_text())["hooks"][event]
        found = [hook["command"] for group in groups for hook in group["hooks"]
                 if "agent-event" in hook["command"]
                 and (matcher is None or matcher in group["matcher"].split("|"))]
        self.assertEqual(len(found), 1, groups)
        return found[0]

    def fire(self, command, cwd=None, **env):
        result = subprocess.run(
            ["sh", "-c", command], cwd=cwd or self.project, env={**self.env, **env},
            input=self.PAYLOAD, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            timeout=120)
        self.assertEqual((result.returncode, result.stdout, result.stderr), (0, "", ""))

    def fire_and_wait(self, command, **options):
        """The hook only ends when its message has arrived, so its absence is certain."""
        self.fire(command, ACFS_NTFY_SYNC="true", ACFS_NTFY_DEBOUNCE_SECONDS="3600", **options)

    def assert_message(self, title, agent):
        try:
            path, sent_title, body, headers = self.received.get(timeout=60)
        except queue.Empty:
            self.fail(f"no message arrived, expected {title!r} from {agent}")
        self.assertEqual((path, sent_title), ("/agents-topic", title))
        self.assertIn(f"Agent: {agent}", body)
        self.assertNotIn("SECRET", body + headers)

    def assert_no_message(self):
        self.assertTrue(self.received.empty())

    def test_each_hook_delivers_its_message_without_the_conversation(self):
        self.agents("on")
        self.fire(self.hook(self.claude, "Notification", "idle_prompt"),
                  cwd=self.home, CLAUDE_PROJECT_DIR=str(self.project))
        self.assert_message("Task Complete: my-project", "Claude Code")
        self.fire(self.hook(self.claude, "Notification", "permission_prompt"))
        self.assert_message("Human Needed: my-project", "Claude Code")
        # The same folder and kind, but another agent: it isn't held back.
        self.fire(self.hook(self.codex, "Stop"))
        self.assert_message("Task Complete: my-project", "Codex")
        self.fire(self.hook(self.codex, "PermissionRequest"))
        self.assert_message("Human Needed: my-project", "Codex")

    def test_repeats_are_held_back_per_project(self):
        self.agents("on")
        stop = self.hook(self.codex, "Stop")
        self.fire_and_wait(stop)
        self.assert_message("Task Complete: my-project", "Codex")
        self.fire_and_wait(stop)
        self.assert_no_message()
        other = self.home / "other"
        other.mkdir()
        self.fire_and_wait(stop, cwd=other)
        self.assert_message("Task Complete: other", "Codex")

    def test_disabled_notifications_send_nothing_and_cannot_be_turned_on(self):
        self.agents("on")
        stop = self.hook(self.codex, "Stop")
        before = self.codex.read_text()
        self.configure(enabled="false")
        self.fire_and_wait(stop)
        self.assert_no_message()
        self.assertIn("acfs notifications enable", self.agents("on", rc=1))
        self.assertEqual(self.codex.read_text(), before)

    def test_a_hook_whose_script_is_gone_stays_silent(self):
        self.agents("on")
        stop = self.hook(self.codex, "Stop")
        self.fire(stop.replace("notifications.sh", "gone.sh"))

    def test_on_and_off_leave_other_settings_and_hooks_alone(self):
        own = {
            "model": "opus", "hooks": {
                "Notification": [{"matcher": "", "hooks": [{"type": "command", "command": "mine"}]}],
                "Stop": [{"hooks": [{"type": "command", "command": "mine too"}]}],
                "SessionStart": [],
            },
        }
        dotfiles = self.home / "dotfiles.json"
        dotfiles.write_text(json.dumps(own))
        dotfiles.chmod(0o644)
        self.claude.symlink_to(dotfiles)
        self.codex.write_text(json.dumps(own))

        self.agents("on")
        on = json.loads(dotfiles.read_text())
        self.assertTrue(self.claude.is_symlink())
        self.assertEqual(dotfiles.stat().st_mode & 0o777, 0o644)
        self.assertEqual(on["model"], "opus")
        # Codex trusts a hook by its position, so the person's own stay first.
        for settings, event in ((self.claude, "Notification"), (self.codex, "Stop")):
            self.assertEqual(json.loads(settings.read_text())["hooks"][event][0], own["hooks"][event][0])

        first = (self.claude.read_text(), self.codex.read_text())
        self.agents("on")
        self.assertEqual((self.claude.read_text(), self.codex.read_text()), first)

        self.agents("off")
        self.assertEqual(json.loads(self.claude.read_text()), own)
        self.assertEqual(json.loads(self.codex.read_text()), own)
        self.assertEqual(sorted(path.name for path in self.codex.parent.iterdir()), ["hooks.json"])

    def test_off_does_not_rewrite_settings_without_our_hooks(self):
        text = '{"hooks":{"Stop":[]},   "model":"opus"}'
        self.claude.write_text(text)
        self.agents("off")
        self.assertEqual(self.claude.read_text(), text)
        self.assertFalse(self.codex.exists())

    def test_settings_that_cannot_be_read_are_left_alone(self):
        for text in ('{"hooks": {}, // a comment\n}', '[]', '{"hooks": []}'):
            with self.subTest(text=text):
                self.claude.write_text(text)
                output = self.agents("on", rc=1)
                self.assertIn(str(self.claude), output)
                self.assertEqual(self.claude.read_text(), text)
                # One broken file doesn't keep the other agent from being set up.
                self.hook(self.codex, "Stop")

    def test_status_says_what_is_on_and_skips_an_agent_that_is_not_there(self):
        self.codex.parent.rmdir()
        self.assertIn("Claude Code: off", self.agents("status"))
        output = self.agents("on")
        self.assertIn("Claude Code: on", output)
        self.assertIn("Codex: not set up", output)
        self.assertFalse(self.codex.parent.exists())
        self.assertIn("Claude Code: on", self.agents("status"))


if __name__ == "__main__":
    unittest.main()
