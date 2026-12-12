#!/usr/bin/env python3
"""Regression tests for ntfy delivery from systemd oneshot nightly updates.

Run: python3 -m unittest discover -s tests/unit -p test_nightly_notifications.py -v
All network traffic is replaced by a disposable curl executable.
"""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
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
            'printf "%s\\n" "$*" > "$DELIVERY_MARKER"\n'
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

    def test_nightly_enables_sync_for_every_outcome(self):
        wrapper = NIGHTLY.read_text()
        self.assertIn(
            "(ACFS_NTFY_SYNC=true; acfs_notify_update_success)", wrapper
        )
        self.assertEqual(
            wrapper.count("(ACFS_NTFY_SYNC=true; acfs_notify_update_failure"),
            2,
            "partial and total failure must both finish delivery",
        )


if __name__ == "__main__":
    unittest.main()
