#!/usr/bin/env python3
"""Exercise installer attachment and early apt under a real controlling terminal.

Only the shipped function bodies are loaded. Package, key and repository writes
are inert fixtures; flock, tail, the PTY and GNU timeout run for real. Fixtures
are retained, and every test-owned process is reaped.
"""
from __future__ import annotations

import errno
import fcntl
import json
import os
from pathlib import Path
import pty
import re
import select
import shlex
import shutil
import signal
import subprocess
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path(os.environ.get("ACFS_INSTALLER_TEST_SOURCE", ROOT / "install.sh"))


def definition(name: str, source: Path = SOURCE) -> str:
    match = re.search(r"^" + re.escape(name) + r"\(\) \{\n.*?^\}",
                      source.read_text(), re.M | re.S)
    if not match:
        raise ValueError(f"Missing production function: {name}")
    return match[0]


def initializer(name: str) -> str:
    match = re.search(r"^" + re.escape(name) + r"=.*$", SOURCE.read_text(), re.M)
    if not match:
        raise ValueError(f"Missing production initializer: {name}")
    return match[0]


def gnu_timeout() -> str | None:
    """Return a GNU timeout, looked up in the installer's order, or None.

    Ubuntu 26.04's default timeout is uutils, whose --kill-after reaches only
    the direct child, so the installer's binary resolvers pick GNU coreutils
    (installed there as gnutimeout). Fixtures that stand in for those resolvers
    must hand on the same binary or they test a deadline production never uses.
    The installer checks only /usr/bin/timeout after gnutimeout; this accepts a
    GNU timeout anywhere on PATH so the suite also runs on development machines.
    """
    if os.access("/usr/bin/gnutimeout", os.X_OK):
        return "/usr/bin/gnutimeout"
    candidate = shutil.which("timeout")
    if candidate is None:
        return None
    try:
        version = subprocess.run([candidate, "--version"], capture_output=True, text=True,
                                 timeout=5, env={**os.environ, "LC_ALL": "C"}).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    return candidate if version.startswith("timeout (GNU coreutils) ") else None


class ContinuationReceiptTests(unittest.TestCase):
    def test_receipt_is_private_single_use_and_bound_to_its_attempt(self):
        # Exercise the literal production path without touching host recovery
        # state. The installer already requires Linux for Ubuntu recovery.
        bwrap = shutil.which("bwrap")
        if not bwrap:
            self.skipTest("requires bubblewrap for a disposable root filesystem")
        args = [bwrap, "--unshare-user", "--uid", "0", "--gid", "0",
                "--ro-bind", "/", "/", "--tmpfs", "/var/lib", "--dev", "/dev",
                "--proc", "/proc", "--chdir", "/"]
        probe = subprocess.run([*args, "/bin/true"], capture_output=True)
        if probe.returncode:
            self.skipTest("disposable root namespace unavailable")
        script = definition("acfs_record_continue_outcome") + r'''
set -eu
root=/var/lib/acfs
mkdir -m 755 "$root"
ACFS_INSTALL_ATTEMPT=install-attempt.0123456789
attempt="$root/$ACFS_INSTALL_ATTEMPT"
mkdir -m 700 "$attempt"
acfs_record_continue_outcome completed
cmp "$attempt/outcome" <(printf 'completed\n')
[[ "$(stat -c %a "$attempt/outcome")" == 600 ]]
if acfs_record_continue_outcome declined; then exit 12; fi
cmp "$attempt/outcome" <(printf 'completed\n')
mkdir -m 700 "$root/install-attempt.abcdefghij"
ACFS_INSTALL_ATTEMPT=install-attempt.abcdefghij acfs_record_continue_outcome declined
cmp "$root/install-attempt.abcdefghij/outcome" <(printf 'declined\n')
mkdir -m 777 "$root/install-attempt.XXXXXXXXXX"
if ACFS_INSTALL_ATTEMPT=install-attempt.XXXXXXXXXX acfs_record_continue_outcome completed; then exit 13; fi
ln -s "$attempt" "$root/install-attempt.abcdefghik"
if ACFS_INSTALL_ATTEMPT=install-attempt.abcdefghik acfs_record_continue_outcome completed; then exit 14; fi
if ACFS_INSTALL_ATTEMPT=../outside acfs_record_continue_outcome completed; then exit 15; fi
'''
        result = subprocess.run([*args, "/bin/bash", "-c", script],
                                capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr)


class InstallerTerminalTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="acfs-terminal-test-"))
        self.child = None
        self.terminal = None
        self.output = b""
        self.addCleanup(self.stop_child)

    def start(self, body: str):
        pid, terminal = pty.fork()
        if pid == 0:
            os.chdir(self.root)
            os.execv("/bin/bash", ["bash", "--noprofile", "--norc", "-c",
                                   "set -euo pipefail\n" + body])
        self.child, self.terminal = pid, terminal

    def drain(self, duration=0.1):
        deadline = time.monotonic() + duration
        while time.monotonic() < deadline:
            ready, _, _ = select.select([self.terminal], [], [],
                                         max(0, deadline - time.monotonic()))
            if not ready:
                break
            try:
                chunk = os.read(self.terminal, 65536)
            except OSError as error:
                if error.errno != errno.EIO:
                    raise
                break
            if not chunk:
                break
            self.output += chunk

    def finish(self, timeout=5):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            self.drain()
            pid, status = os.waitpid(self.child, os.WNOHANG)
            if pid:
                self.child = None
                self.drain()
                return os.waitstatus_to_exitcode(status), self.output.decode(errors="replace")
        self.fail("Installer terminal function did not finish:\n" + self.output.decode(errors="replace"))

    def stop_child(self):
        if self.child is not None:
            try:
                os.killpg(self.child, signal.SIGKILL)
            except ProcessLookupError:
                pass
            os.waitpid(self.child, 0)
            self.child = None
        if self.terminal is not None:
            os.close(self.terminal)
            self.terminal = None

    def attach(self, lock_path, *, parent_descriptor=True):
        log_dir = self.root / "logs"
        log_dir.mkdir()
        (log_dir / "install-current.log").write_text("installer progress\n")
        parent_fd = self.root / "parent-fd"
        self.start("\n".join([
            definition("acfs_latest_install_log"),
            definition("acfs_attach_to_running_install"),
            'log_info() { printf "%s\\n" "$*"; }',
            f"exec 197>{shlex.quote(str(parent_fd))}" if parent_descriptor else "exec 197>&-",
            f"acfs_attach_to_running_install {shlex.quote(str(lock_path))} {shlex.quote(str(log_dir))}",
            'printf "parent descriptor preserved\\n" >&197' if parent_descriptor else ":",
            'printf "WATCHER_RETURNED\\n"',
        ]))
        return parent_fd

    def test_attach_finishes_after_real_lock_release_without_taking_parent_fd(self):
        lock_path = self.root / "install.lock"
        lock_path.write_text("lock evidence\n")
        with lock_path.open("r+") as held:
            fcntl.flock(held, fcntl.LOCK_EX)
            parent_fd = self.attach(lock_path)
            # Wait for actual startup before measuring contention. A loaded
            # runner may take longer than a fixed 300 ms just to start Bash.
            deadline = time.monotonic() + 3
            while b"Following live install output" not in self.output and time.monotonic() < deadline:
                self.drain()
            self.assertIn(b"Following live install output", self.output)
            self.drain(0.3)
            self.assertNotIn(b"WATCHER_RETURNED", self.output)
            observed = os.waitpid(self.child, os.WNOHANG)
            if observed[0]:
                self.child = None
            self.assertEqual(observed, (0, 0))
            fcntl.flock(held, fcntl.LOCK_UN)
            status, output = self.finish()
        self.assertEqual(status, 0, output)
        self.assertIn("The running installer has finished", output)
        self.assertIn("WATCHER_RETURNED", output)
        self.assertEqual(lock_path.read_text(), "lock evidence\n")
        self.assertEqual(parent_fd.read_text(), "parent descriptor preserved\n")

    def test_attach_detects_lock_already_released_before_first_poll(self):
        lock_path = self.root / "install.lock"
        lock_path.touch()
        self.attach(lock_path, parent_descriptor=False)
        status, output = self.finish(timeout=3)
        self.assertEqual(status, 0, output)
        self.assertIn("The running installer has finished", output)

    def hold_install_lock(self, lock_path):
        import subprocess

        holder = subprocess.Popen([
            "/bin/bash", "-c",
            'exec 199>>"$1"; flock -x 199; printf "locked\\n"; exec sleep 30',
            "lock-holder", str(lock_path),
        ], stdout=subprocess.PIPE, start_new_session=True)

        def stop_holder():
            if holder.poll() is None:
                holder.terminate()
            holder.wait(timeout=3)
            holder.stdout.close()

        self.addCleanup(stop_holder)
        self.assertTrue(select.select([holder.stdout], [], [], 3)[0], "lock holder did not start")
        self.assertEqual(holder.stdout.readline(), b"locked\n")
        return holder

    def prepare_continue(self):
        state = self.root / "state.json"
        state.write_text(json.dumps({"current_phase": "agents", "current_step": "install Codex"}))
        logs = self.root / "logs"
        logs.mkdir()
        log = logs / "install-current.log"
        log.write_text("initial installer output\n")
        lock = self.root / ".install.lock"
        lock.write_text("lock evidence\n")
        command = "\n".join([
            f"export ACFS_HOME={shlex.quote(str(self.root))}",
            f"export ACFS_STATE_FILE={shlex.quote(str(state))}",
            f'source {shlex.quote(str(ROOT / "scripts/lib/continue.sh"))}',
            "is_upgrade_service_running() { return 1; }",
            "is_installer_running() { return 1; }",
            "main",
        ])
        return state, log, lock, command

    def test_continue_after_crash_offers_resume_without_following_dead_log(self):
        _, _, lock, command = self.prepare_continue()
        holder = self.hold_install_lock(lock)
        holder.kill()
        holder.wait(timeout=5)
        self.start(command)
        status, output = self.finish(timeout=15)
        self.assertEqual(status, 0, output)
        self.assertIn("Installation interrupted", output)
        self.assertIn("agents", output)
        self.assertIn("--resume", output)
        self.assertNotIn("Showing live output", output)
        self.assertEqual(lock.read_text(), "lock evidence\n")

    def test_continue_drains_live_log_then_reports_terminal_checkpoint(self):
        state, log, lock, command = self.prepare_continue()
        holder = self.hold_install_lock(lock)
        self.start(command)
        deadline = time.monotonic() + 15
        while b"initial installer output" not in self.output and time.monotonic() < deadline:
            self.drain()
        self.assertIn(b"initial installer output", self.output)
        with log.open("a") as stream:
            stream.write("last installer output\n")
        state.write_text(json.dumps({"completed_phases": ["finalize"]}))
        holder.terminate()
        holder.wait(timeout=5)
        status, output = self.finish(timeout=15)
        self.assertEqual(status, 0, output)
        self.assertIn("last installer output", output)
        self.assertIn("Installation completed successfully!", output)

    def test_attach_finishes_after_interrupted_installer_releases_lock(self):
        lock_path = self.root / "install.lock"
        lock_path.write_text("lock evidence\n")
        holder = self.hold_install_lock(lock_path)
        self.attach(lock_path)
        self.drain(0.3)
        self.assertNotIn(b"WATCHER_RETURNED", self.output)
        with lock_path.open("r+") as contender:
            with self.assertRaises(BlockingIOError):
                fcntl.flock(contender, fcntl.LOCK_EX | fcntl.LOCK_NB)
        holder.terminate()
        self.assertEqual(holder.wait(timeout=3), -signal.SIGTERM)
        status, output = self.finish()
        self.assertEqual(status, 0, output)
        self.assertIn("The running installer has finished", output)
        self.assertEqual(lock_path.read_text(), "lock evidence\n")
        with lock_path.open("r+") as contender:
            fcntl.flock(contender, fcntl.LOCK_EX | fcntl.LOCK_NB)

    def test_log_lines_keep_their_color_through_tee_without_starting_gum(self):
        colors = re.search(r"^RED='' .*?^export ACFS_RED=[^\n]*$", SOURCE.read_text(), re.M | re.S)
        self.assertIsNotNone(colors, "The installer's color block was not found")
        body = "\n".join([
            colors[0],
            # A library that sets the same variables must keep the decision.
            "export _ACFS_LOGGING_SH_LOADED=1",
            f"source {shlex.quote(str(ROOT / 'scripts/lib/security.sh'))}",
            *(definition(name) for name in ("log_step", "log_detail", "log_success",
                                            "log_warn", "log_error", "log_section")),
            "HAS_GUM=true",
            "gum() { printf 'GUM STARTED\\n' >&2; }",
            # The plumbing of acfs_log_init.
            f"exec 2> >(tee {shlex.quote(str(self.root / 'log'))} >&2)",
            "log_step 4/9 'Installing CLI tools...'",
            r"log_detail 'C:\new %s'",
            "log_success Done",
            "log_warn Careful",
            "log_error Broken",
            "log_section Summary",
            "sleep 0.3",
        ])
        plain = ("[4/9] Installing CLI tools...\n    → C:\\new %s\n✓ Done\n"
                 "⚠ Careful\n✖ Broken\n\n═══ Summary ═══\n")

        self.start("unset NO_COLOR\n" + body)
        status, output = self.finish()
        output = output.replace("\r\n", "\n")
        self.assertEqual(status, 0, output)
        self.assertEqual(re.sub(r"\x1b\[[0-9;]*m", "", output), plain)
        for line in ("\x1b[0;34m[4/9]\x1b[0m Installing", "\x1b[0;90m    → C:",
                     "\x1b[0;32m✓ Done\x1b[0m", "\x1b[0;33m⚠ Careful\x1b[0m",
                     "\x1b[0;31m✖ Broken\x1b[0m"):
            self.assertIn(line, output)

        # Neither a file nor NO_COLOR gets escape codes.
        for environment in ({}, {"NO_COLOR": "1"}):
            result = subprocess.run(
                ["/bin/bash", "--noprofile", "--norc", "-c", "set -euo pipefail\n" + body],
                env={"PATH": os.environ["PATH"], **environment},
                capture_output=True, text=True, timeout=10,
            )
            self.assertEqual((result.returncode, result.stderr), (0, plain))

    def test_gum_can_draw_the_question_while_stderr_goes_into_the_log(self):
        # Like the real one: the question goes to stderr, and only to a terminal.
        # Omarchy ships gum, so people there waited in front of an empty screen.
        body = "\n".join([
            definition("confirm_or_exit"),
            "DRY_RUN=false YES_MODE=false HAS_GUM=true MODE=vibe",
            "gum() { if [[ -t 2 ]]; then printf '%s\\n' \"$2\" >&2; fi; read -r _; }",
            # The plumbing of acfs_log_init.
            f"exec 2> >(tee {shlex.quote(str(self.root / 'log'))} >&2)",
            "confirm_or_exit",
            "echo CONFIRMED",
        ])
        self.start(body)
        deadline = time.monotonic() + 5
        while b"Proceed with ACFS install?" not in self.output and time.monotonic() < deadline:
            self.drain()
        self.assertIn(b"Proceed with ACFS install? (mode=vibe)", self.output)
        os.write(self.terminal, b"y\n")
        status, output = self.finish()
        self.assertEqual(status, 0, output)
        self.assertIn("CONFIRMED", output)

    def test_generated_password_reaches_the_operator_but_not_the_install_log(self):
        # In safe mode the password is what keeps other programs from sudo.
        block = re.search(r"^ *# Print password for the operator.*?^ *echo \"\" >&2\n.*?^ *echo \"\" >&2$",
                          SOURCE.read_text(), re.M | re.S)
        self.assertIsNotNone(block, "The installer's password message was not found")
        body = "\n".join([
            "set -euo pipefail",
            "export _ACFS_LOGGING_SH_LOADED=1",
            "BLUE='' YELLOW='' GRAY='' NC=''",
            *(definition(name) for name in ("log_detail", "log_warn", "acfs_log_init")),
            f"source {shlex.quote(str(ROOT / 'scripts/lib/logging.sh'))}",
            # autofix.sh replaces log_warn in the same way.
            "log_warn() { printf 'WARN: %s\\n' \"$*\" >&2; }",
            f"acfs_log_init {shlex.quote(str(self.root / 'logs'))}",
            "TARGET_USER=somebody user_password='pa55/word+x='",
            block[0],
            "echo 'after the password' >&2",
            "sleep 0.3",
        ])

        def check(output):
            self.assertIn("Generated password for 'somebody': pa55/word+x=", output)
            logs = list((self.root / "logs").glob("install-*.log"))
            self.assertTrue(logs)
            for log in logs:
                self.assertIn("after the password", log.read_text())
                self.assertNotIn("pa55", log.read_text())
                self.assertEqual(log.stat().st_mode & 0o777, 0o600)
                log.rename(log.with_suffix(".seen"))

        self.start(body)
        status, output = self.finish()
        self.assertEqual(status, 0, output)
        check(output)

        result = subprocess.run(["/bin/bash", "--noprofile", "--norc", "-c", body],
                                env={"PATH": os.environ["PATH"]}, start_new_session=True,
                                capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        check(result.stderr)

    def test_attach_noninteractive_prints_recovery_command_without_following(self):
        import subprocess

        lock_path = self.root / "install.lock"
        holder = self.hold_install_lock(lock_path)
        log_dir = self.root / "logs"
        log_dir.mkdir()
        (log_dir / "install-current.log").write_text("installer progress\n")
        script = "\n".join([
            definition("acfs_latest_install_log"),
            definition("acfs_attach_to_running_install"),
            'log_info() { printf "%s\\n" "$*"; }',
            'tail() { printf "UNEXPECTED_TAIL\\n"; return 97; }',
            f"acfs_attach_to_running_install {shlex.quote(str(lock_path))} {shlex.quote(str(log_dir))}",
        ])
        result = subprocess.run(["/bin/bash", "-c", script], capture_output=True, text=True, timeout=3)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn(f"tail -f {log_dir}/install-current.log", result.stdout)
        self.assertNotIn("UNEXPECTED_TAIL", result.stdout)
        self.assertIsNone(holder.poll())

    def attach_signal_probe(self, watched_signal):
        import subprocess

        lock_path = self.root / "install.lock"
        holder = self.hold_install_lock(lock_path)
        log_dir = self.root / "logs"
        log_dir.mkdir()
        (log_dir / "install-current.log").write_text("installer progress\n")
        tail_pid_path = self.root / "tail-pid"
        script = "\n".join([
            definition("acfs_latest_install_log"),
            definition("acfs_attach_to_running_install"),
            definition("_acfs_signal_handler"),
            definition("_acfs_bootstrap_signal_exit"),
            'log_info() { printf "%s\\n" "$*"; }',
            f'tail() {{ printf "%s\\n" "$BASHPID" > {shlex.quote(str(tail_pid_path))}; exec /usr/bin/tail "$@"; }}',
            "trap '_acfs_signal_handler INT' INT",
            "trap '_acfs_signal_handler TERM' TERM",
            "trap '_acfs_signal_handler HUP' HUP",
            f"acfs_attach_to_running_install {shlex.quote(str(lock_path))} {shlex.quote(str(log_dir))}",
        ])
        pid, terminal = pty.fork()
        if pid == 0:
            # A shell in SSH/tmux normally outlives its installer. Keep this
            # PTY session leader alive after the watcher exits so its SIGHUP
            # cannot conceal an orphan tail. Become a subreaper to collect
            # that tail even when exercising the unfixed implementation.
            import ctypes
            ctypes.CDLL(None).prctl(36, 1, 0, 0, 0)
            worker = subprocess.Popen(["/bin/bash", "-c", script])
            tail_pid = None
            exit_code = 1
            try:
                deadline = time.monotonic() + 3
                while time.monotonic() < deadline:
                    if tail_pid_path.exists() and tail_pid_path.read_text().strip():
                        tail_pid = int(tail_pid_path.read_text())
                        break
                    time.sleep(0.02)
                if tail_pid is None:
                    raise RuntimeError("tail did not start")
                worker.send_signal(watched_signal)
                status = worker.wait(timeout=4)
                # GNU tail --pid checks at its ordinary one-second interval.
                deadline = time.monotonic() + 2
                tail_exited = False
                while time.monotonic() < deadline:
                    try:
                        reaped, _ = os.waitpid(tail_pid, os.WNOHANG)
                    except ChildProcessError:
                        # A watcher that reaps its own tail is also correct.
                        try:
                            os.kill(tail_pid, 0)
                        except ProcessLookupError:
                            tail_exited = True
                            break
                    else:
                        if reaped:
                            tail_exited = True
                            break
                    time.sleep(0.02)
                print(f"WATCHER_SIGNAL_STATUS={status}", flush=True)
                print(f"TAIL_EXITED={tail_exited}", flush=True)
                exit_code = 0
            finally:
                if worker.poll() is None:
                    worker.kill()
                    worker.wait()
                if tail_pid is not None:
                    try:
                        os.kill(tail_pid, signal.SIGTERM)
                    except ProcessLookupError:
                        pass
                    try:
                        os.waitpid(tail_pid, 0)
                    except ChildProcessError:
                        pass
                os._exit(exit_code)
        self.child, self.terminal = pid, terminal
        status, output = self.finish(timeout=10)
        self.assertEqual(status, 0, output)
        self.assertIn(f"WATCHER_SIGNAL_STATUS={128 + watched_signal}", output)
        self.assertIn("TAIL_EXITED=True", output)
        self.assertIsNone(holder.poll(), "stopping the watcher must not stop the installer")
        with lock_path.open("r+") as contender:
            with self.assertRaises(BlockingIOError):
                fcntl.flock(contender, fcntl.LOCK_EX | fcntl.LOCK_NB)

    def test_attach_interrupt_cleans_up_tail_without_stopping_installer(self):
        self.attach_signal_probe(signal.SIGINT)

    def test_attach_termination_cleans_up_tail_without_stopping_installer(self):
        self.attach_signal_probe(signal.SIGTERM)

    def test_attach_hangup_cleans_up_tail_without_stopping_installer(self):
        self.attach_signal_probe(signal.SIGHUP)

    def gum(self, *, failure="", dry_run=False, sudo_identity_fixture=False,
            setsid_available=True, sleep_available=True, mktemp_available=True,
            detached=False, interrupt_signal=None, pid_only=False, monitor_mode=False,
            parent_kill_fails=False):
        function_source = definition("install_gum_early")
        helpers = []
        for helper in ("acfs_run_early_apt", "acfs_wait_early_apt"):
            if re.search(r"^" + helper + r"\(\) \{", SOURCE.read_text(), re.M):
                helpers.append(definition(helper))
                if helper == "acfs_wait_early_apt":
                    helpers.append(initializer("ACFS_EARLY_APT_ACTIVE"))
        if pid_only:
            helpers.extend(definition(helper) for helper in (
                "cleanup", "acfs_bootstrap_dir_is_owned_temp", "acfs_file_is_owned_temp",
                "acfs_remember_install_lock", "acfs_release_install_lock",
            ))
        if sudo_identity_fixture and os.geteuid() == 0:
            # Root-only user namespaces cannot switch to another UID. Exercise
            # sudo command ordering with a test-only identity substitution; this
            # fixture does not establish a real privilege transition.
            guard = "if [[ $EUID -ne 0 ]]; then"
            self.assertEqual(function_source.count(guard), 1)
            function_source = function_source.replace(guard, "if [[ 1000 -ne 0 ]]; then")
        timeout_bin = gnu_timeout()
        self.assertIsNotNone(timeout_bin, "GNU timeout (gnutimeout on Ubuntu 26.04) is required")
        setsid_bin = shutil.which("setsid")
        self.assertIsNotNone(setsid_bin, "setsid is required")
        env_bin = shutil.which("env")
        self.assertIsNotNone(env_bin, "env is required")
        apt = self.root / "apt-fixture"
        events = self.root / "apt-events"
        timeouts = self.root / "timeout-args"
        timeout_wrapper = self.root / "timeout-fixture"
        timeout_wrapper.write_text("#!/usr/bin/env bash\n" + r'''
set -euo pipefail
/usr/bin/python3 -c 'import json, sys
with open(sys.argv[1], "a") as stream:
    stream.write(json.dumps(sys.argv[2:]) + "\n")
' "$TEST_TIMEOUT_ARGS" "$@"
options=()
while [[ "$1" == -* ]]; do
    case "$1" in
        --foreground) options+=("$1") ;;
        --kill-after=10) options+=(--kill-after=0.2) ;;
        *) exit 98 ;;
    esac
    shift
done
[[ "$1" == 300 ]] || exit 98
shift
# Match the apt operation as an argv element. The guardian's multiline shell
# source is one argument and must not be mistaken for an operation name.
operation=""
for argument in "$@"; do
    case "$argument" in
        update|install)
            [[ -z "$operation" ]] || exit 98
            operation="$argument"
            ;;
    esac
done
case "$operation" in
    update) test_duration="$TEST_TIMEOUT_UPDATE_DURATION" ;;
    install) test_duration="$TEST_TIMEOUT_INSTALL_DURATION" ;;
    *) exit 98 ;;
esac
# Scale only durations supplied by production. In particular, do not invent a
# kill-after grace period that would conceal a missing production escalation.
exec "$TEST_REAL_TIMEOUT_BIN" "${options[@]}" "$test_duration" "$@"
''')
        timeout_wrapper.chmod(0o755)
        apt.write_text("#!/usr/bin/python3\n" + r'''
import errno, os, signal, subprocess, sys, termios, time
from pathlib import Path
events = Path(os.environ["TEST_APT_EVENTS"])
operation = "install" if "install" in sys.argv else "update"
if operation == "install":
    Path(os.environ["TEST_APT_PGID"]).write_text(str(os.getpgrp()))
with events.open("a") as stream:
    stream.write(operation + ":started\n")
signal.signal(signal.SIGTTOU, signal.SIG_DFL)
try:
    fd = os.open("/dev/tty", os.O_RDWR)
except OSError as error:
    if error.errno != errno.ENXIO:
        raise
    terminal = "detached"
else:
    # This stops background process groups even when TOSTOP is disabled.
    termios.tcsetattr(fd, termios.TCSANOW, termios.tcgetattr(fd))
    os.close(fd)
    terminal = "terminal-ok"
with events.open("a") as stream:
    stream.write(operation + ":" + terminal + "\n")
if os.environ.get("DEBIAN_FRONTEND") != "noninteractive":
    sys.exit(43)
if os.fstat(0).st_rdev != os.stat("/dev/null").st_rdev:
    sys.exit(44)
if os.environ["TEST_APT_FAILURE"] == operation:
    sys.exit(42)
if os.environ["TEST_APT_FAILURE"] == "install-output" and operation == "install":
    print("Unable to locate package fixture-gum", file=sys.stderr, flush=True)
    sys.exit(42)
if os.environ["TEST_APT_FAILURE"] == "timeout":
    time.sleep(10)
if os.environ["TEST_APT_FAILURE"] == "ignore-term" and operation == "install":
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    time.sleep(6)
    with events.open("a") as stream:
        stream.write("install:survived-timeout\n")
if os.environ["TEST_APT_FAILURE"] in (
    "descendant", "interrupt", "resistant-descendant", "interrupt-resistant"
) and operation == "install":
    # A helper keeps apt's captured stdout open. Some helpers also ignore TERM;
    # timeout must retain its KILL escalation even after apt itself exits.
    child = """
import fcntl, os, signal, sys, time
from pathlib import Path
events = Path(sys.argv[1])
resistant = os.environ["TEST_APT_FAILURE"] in ("resistant-descendant", "interrupt-resistant")
def terminated(signum, frame):
    with events.open('a') as stream:
        stream.write('terminated\\n')
    sys.exit(0)
signal.signal(signal.SIGTERM, signal.SIG_IGN if resistant else terminated)
Path(os.environ["TEST_APT_CHILD_PID"]).write_text(str(os.getpid()))
events.write_text('started\\n')
lock_path = os.environ.get("TEST_INSTALL_LOCK")
lock_reported = False
deadline = time.monotonic() + 6
while time.monotonic() < deadline:
    if lock_path:
        # Probe from the live helper itself: zombie-only process groups must
        # not be mistaken for work that still needs the installer lock.
        with open(lock_path, "r+") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                if not lock_reported:
                    Path(os.environ["TEST_LOCK_EVENTS"]).write_text('contended\\n')
                    lock_reported = True
            else:
                with open(os.environ["TEST_LOCK_EVENTS"], "a") as stream:
                    stream.write('released-while-child-live\\n')
                fcntl.flock(lock, fcntl.LOCK_UN)
    time.sleep(0.01)
with events.open('a') as stream:
    stream.write('completed\\n')
"""
    if os.environ["TEST_APT_FAILURE"] in ("resistant-descendant", "interrupt-resistant"):
        def terminated(signum, frame):
            with events.open("a") as stream:
                stream.write("install:terminated\n")
            # Abrupt apt exit must leave the resistant helper to production
            # supervision, not subprocess.run's exception cleanup in this fixture.
            os._exit(128 + signum)
        signal.signal(signal.SIGTERM, terminated)
    subprocess.run([sys.executable, "-c", child, os.environ["TEST_APT_CHILD_EVENTS"]], check=False)
''')
        apt.chmod(0o755)
        fixture_commands = {
            "curl": "printf 'fixture-key\\n'\n",
            "gpg": "cat >/dev/null\n",
            "mkdir": ":\n",
            "tee": "cat >/dev/null\n",
            "mktemp": r'''
# Production must pin its private capture to a trusted root, not inherit TMPDIR.
[[ $# -eq 1 && "$1" == /tmp/acfs-early-apt.* ]] || exit 96
exec /usr/bin/python3 -c 'import os, tempfile
fd, path = tempfile.mkstemp(prefix="early-apt-output-", dir=os.environ["TEST_FIXTURE_DIR"])
os.close(fd)
print(path)
'
''',
            "rm": r'''
# Retain test artifacts while recording the production cleanup request.
printf '%s\n' "$*" >> "$TEST_CAPTURE_CLEANUP"
''',
            "sudo": r'''
# This is a signal-transparent exec fixture, not a real privilege transition.
# Authentication happens before detaching, including when stdin is null.
if [[ "$TEST_SUDO_DETACHED" == true ]]; then
    # The detached success case models cached/noninteractive authorization.
    # Requiring /dev/tty here made that existing case fail on every non-root
    # runner before apt started; root runners never invoked this fixture.
    /usr/bin/python3 -c 'import errno, os, sys
try:
    fd = os.open("/dev/tty", os.O_RDWR)
except OSError as error:
    if error.errno != errno.ENXIO:
        raise
else:
    os.close(fd)
    sys.exit(97)
' || exit 97
    printf 'detached-cached-authorization\n' >> "$TEST_SUDO_EVENTS"
else
/usr/bin/python3 -c 'import os, sys; fd = os.open("/dev/tty", os.O_RDWR); sys.exit(os.tcgetpgrp(fd) != os.getpgrp())' || exit 97
printf 'foreground-terminal\n' >> "$TEST_SUDO_EVENTS"
fi
unset DEBIAN_FRONTEND
exec "$@"
''',
        }
        for name, content in fixture_commands.items():
            fixture = self.root / ("fixture-" + name)
            fixture.write_text("#!/usr/bin/env bash\nset -euo pipefail\n" + content)
            fixture.chmod(0o755)
        # A setup update must not hit the shortened deadline intended for a
        # later install fault, especially when the test host is under load.
        # The fixture's helpers block for 6 s, so they always outlast it.
        install_duration = "2" if interrupt_signal is None else "4"
        body = "\n".join([
            *helpers,
            function_source,
            definition("_acfs_signal_handler"),
            definition("_acfs_bootstrap_signal_exit"),
            "trap '_acfs_signal_handler INT' INT",
            "trap '_acfs_signal_handler TERM' TERM",
            "trap '_acfs_signal_handler HUP' HUP",
            f"export TEST_APT_EVENTS={shlex.quote(str(events))}",
            f"export TEST_APT_PGID={shlex.quote(str(self.root / 'apt-pgid'))}",
            f"export TEST_APT_CHILD_EVENTS={shlex.quote(str(self.root / 'apt-child-events'))}",
            f"export TEST_APT_CHILD_PID={shlex.quote(str(self.root / 'apt-child-pid'))}",
            f"export TEST_INSTALL_LOCK={shlex.quote(str(self.root / 'install.lock') if pid_only else '')}",
            f"export TEST_LOCK_EVENTS={shlex.quote(str(self.root / 'apt-lock-events'))}",
            f"export TEST_INTERRUPT_EVENTS={shlex.quote(str(self.root / 'interruption-events'))}",
            f"export TEST_CAPTURE_CLEANUP={shlex.quote(str(self.root / 'capture-cleanup-events'))}",
            f"export TEST_APT_FAILURE={shlex.quote(failure)}",
            f"export TEST_TIMEOUT_ARGS={shlex.quote(str(timeouts))}",
            f"export TEST_REAL_TIMEOUT_BIN={shlex.quote(timeout_bin)}",
            f"export TEST_TIMEOUT_UPDATE_DURATION={'0.4' if failure == 'timeout' else '2'}",
            f"export TEST_TIMEOUT_INSTALL_DURATION={install_duration}",
            f"TEST_TIMEOUT_WRAPPER={shlex.quote(str(timeout_wrapper))}",
            f"TEST_APT_BIN={shlex.quote(str(apt))}",
            f"TEST_SETSID_BIN={shlex.quote(setsid_bin)}",
            f"TEST_ENV_BIN={shlex.quote(env_bin)}",
            f"export TEST_SUDO_EVENTS={shlex.quote(str(self.root / 'sudo-events'))}",
            f"export TEST_SUDO_DETACHED={'true' if detached else 'false'}",
            f"export TEST_FIXTURE_DIR={shlex.quote(str(self.root))}",
            f"TEST_SETSID_AVAILABLE={'true' if setsid_available else 'false'}",
            f"TEST_SLEEP_AVAILABLE={'true' if sleep_available else 'false'}",
            f"TEST_MKTEMP_AVAILABLE={'true' if mktemp_available else 'false'}",
            f"TEST_MONITOR_MODE={'true' if monitor_mode else 'false'}",
            f"DRY_RUN={'true' if dry_run else 'false'}",
            r'''
# Exercise the shipped EXIT cleanup against a real install-wide lock. Only
# its state-storage callback and unrelated logging are controlled fixtures.
BOOTSTRAP_ARCHIVE_FD=""
ACFS_BOOTSTRAP_SUPERVISOR=true
ACFS_INSTALL_RUN_CONFIRMED=0
ACFS_CLEANUP_ACTIVE=false
_ACFS_SIGNAL_RECEIVED=""
log_error() { :; }
log_warn() { :; }
acfs_log_close() { :; }
state_mark_interrupted() { printf '%s\n' "$_ACFS_SIGNAL_RECEIVED" >> "$TEST_INTERRUPT_EVENTS"; }
exec 199>>"$TEST_INSTALL_LOCK"
flock -n 199
acfs_remember_install_lock 199 "$TEST_INSTALL_LOCK"
ACFS_INSTALL_OWNS_CHECKPOINT=true
trap cleanup EXIT
''' if pid_only else ":",
            # A sudo exec can make the privileged helper unsignalable by the
            # caller. The child Bash ignores this function; EOF must cancel it.
            "kill() { return 1; }" if parent_kill_fails else ":",
            r'''
ACFS_DISTRO_FAMILY=ubuntu
HAS_GUM=false
ACFS_EARLY_CURL_ARGS=()
_acfs_os_release_field() { printf '24.04\n'; }
acfs_early_sudo_binary_path() { printf '%s/fixture-sudo\n' "$TEST_FIXTURE_DIR"; }
acfs_early_system_binary_path() {
    case "$1" in
        gum) return 1 ;;
        apt-get) printf '%s\n' "$TEST_APT_BIN" ;;
        timeout) printf '%s\n' "$TEST_TIMEOUT_WRAPPER" ;;
        setsid)
            [[ "$TEST_SETSID_AVAILABLE" == true ]] || return 1
            printf '%s\n' "$TEST_SETSID_BIN"
            ;;
        env) printf '%s\n' "$TEST_ENV_BIN" ;;
        bash) printf '/bin/bash\n' ;;
        sleep)
            [[ "$TEST_SLEEP_AVAILABLE" == true ]] || return 1
            printf '/bin/sleep\n'
            ;;
        mktemp)
            [[ "$TEST_MKTEMP_AVAILABLE" == true ]] || return 1
            printf '%s/fixture-mktemp\n' "$TEST_FIXTURE_DIR"
            ;;
        *) printf '%s/fixture-%s\n' "$TEST_FIXTURE_DIR" "$1" ;;
    esac
}
if [[ "$TEST_MONITOR_MODE" == true ]]; then
    set -m
fi
install_gum_early
printf 'HAS_GUM=%s\n' "$HAS_GUM"
if [[ "$TEST_MONITOR_MODE" == true ]]; then
    [[ $- == *m* ]]
    printf 'JOB_CONTROL_RESTORED=true\n'
fi
''',
        ])
        if interrupt_signal is not None or failure == "resistant-descendant":
            return self.gum_process_probe(
                body, interrupt_signal,
                resistant_child=failure in ("resistant-descendant", "interrupt-resistant"),
                pid_only=pid_only,
            )
        if detached:
            import subprocess

            result = subprocess.run(
                ["/bin/bash", "-c", "set -euo pipefail\n" + body],
                stdin=subprocess.DEVNULL, capture_output=True, text=True,
                start_new_session=True, timeout=5,
            )
            status, output = result.returncode, result.stdout + result.stderr
        else:
            self.start(body)
            status, output = self.finish(timeout=15)
        self.assertEqual(status, 0, output)
        return output, events.read_text() if events.exists() else "", timeouts

    def gum_process_probe(self, body, watched_signal, *, resistant_child=False, pid_only=False):
        pid, terminal = pty.fork()
        if pid == 0:
            import ctypes

            # Keep the terminal's session leader alive after cancellation, as
            # SSH/tmux would, and reap any orphaned fixture descendants. Closing
            # the PTY must not mask missing installer cleanup.
            ctypes.CDLL(None).prctl(36, 1, 0, 0, 0)
            ready_read, ready_write = os.pipe()
            worker = os.fork()
            if worker == 0:
                os.close(ready_write)
                os.setpgid(0, 0)
                os.read(ready_read, 1)
                os.close(ready_read)
                os.execv("/bin/bash", ["bash", "-c", "set -euo pipefail\n" + body])
            os.close(ready_read)
            os.setpgid(worker, worker)
            signal.signal(signal.SIGTTOU, signal.SIG_IGN)
            os.tcsetpgrp(0, worker)
            os.write(ready_write, b"1")
            os.close(ready_write)
            apt_group = None
            apt_child = None
            child_status = None
            worker_status = None
            group_exited = False
            result = 1
            try:
                pgid_file = self.root / "apt-pgid"
                child_events = self.root / "apt-child-events"
                deadline = time.monotonic() + 3
                while time.monotonic() < deadline:
                    if child_events.exists() and "started\n" in child_events.read_text():
                        apt_group = int(pgid_file.read_text())
                        apt_child = int((self.root / "apt-child-pid").read_text())
                        break
                    time.sleep(0.02)
                if apt_group is None or apt_group in (os.getpgrp(), worker):
                    raise RuntimeError("detached apt helper did not become ready")
                if watched_signal is not None:
                    if pid_only:
                        # A service manager/operator may target the installer
                        # PID alone. Its children must be cancelled by production.
                        os.kill(worker, watched_signal)
                    else:
                        # Deliver exactly the foreground-group signal a terminal
                        # would send, without signalling detached apt ourselves.
                        os.killpg(worker, watched_signal)
                # A signal must end the install well before its own time limit
                # would. Without one, that limit has to pass first.
                deadline = time.monotonic() + (2 if watched_signal is not None else 5)
                while time.monotonic() < deadline:
                    while True:
                        try:
                            reaped, status = os.waitpid(-1, os.WNOHANG)
                        except ChildProcessError:
                            break
                        if not reaped:
                            break
                        if reaped == worker:
                            worker_status = os.waitstatus_to_exitcode(status)
                        if reaped == apt_child:
                            child_status = os.waitstatus_to_exitcode(status)
                    try:
                        os.killpg(apt_group, 0)
                    except ProcessLookupError:
                        group_exited = True
                    if worker_status is not None and group_exited:
                        break
                    time.sleep(0.02)
                print(f"INSTALLER_SIGNAL_STATUS={worker_status}", flush=True)
                print(f"APT_GROUP_EXITED={group_exited}", flush=True)
                print(f"APT_CHILD_STATUS={child_status}", flush=True)
                result = 0
            finally:
                # Readiness can fail after apt starts but before its helper
                # publishes its marker. Still clean up that owned detached group.
                if apt_group is None and (self.root / "apt-pgid").exists():
                    recorded_group = int((self.root / "apt-pgid").read_text())
                    if recorded_group > 1 and recorded_group not in (os.getpgrp(), worker):
                        apt_group = recorded_group
                for group in (worker, apt_group):
                    if group is not None:
                        try:
                            os.killpg(group, signal.SIGKILL)
                        except ProcessLookupError:
                            pass
                # Reap test-owned children even when the baseline fails the
                # assertions, so a negative control cannot leak package fixtures.
                while True:
                    try:
                        os.waitpid(-1, 0)
                    except ChildProcessError:
                        break
                os._exit(result)
        self.child, self.terminal = pid, terminal
        status, output = self.finish(timeout=15)
        self.assertEqual(status, 0, output)
        expected_status = 128 + watched_signal if watched_signal is not None else 0
        self.assertIn(f"INSTALLER_SIGNAL_STATUS={expected_status}", output)
        self.assertIn("APT_GROUP_EXITED=True", output)
        self.assertNotIn("HAS_GUM=true", output)
        if resistant_child:
            self.assertIn(f"APT_CHILD_STATUS={-signal.SIGKILL}", output)
            self.assertEqual((self.root / "apt-child-events").read_text(), "started\n")
            self.assertIn("install:terminated\n", (self.root / "apt-events").read_text())
        else:
            self.assertEqual((self.root / "apt-child-events").read_text(), "started\nterminated\n")
        if pid_only:
            self.assertEqual((self.root / "apt-lock-events").read_text(), "contended\n")
            expected_signal = signal.Signals(watched_signal).name.removeprefix("SIG")
            self.assertEqual((self.root / "interruption-events").read_text(), expected_signal + "\n")
            with (self.root / "install.lock").open("r+") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                fcntl.flock(lock, fcntl.LOCK_UN)
        return output, (self.root / "apt-events").read_text(), self.root / "timeout-args"

    def test_early_apt_fd_allocation_failure_reaps_spawned_child_before_returning(self):
        finished = self.root / "allocation-child-finished"
        released_early = self.root / "allocation-lock-released-early"
        lock_path = self.root / "allocation.lock"
        child = r'''
import fcntl, os, select, sys, time
from pathlib import Path
# Keep a failing negative control bounded even if no EOF arrives.
if not select.select([0], [], [], 2)[0] or os.read(0, 1) != b"":
    sys.exit(97)
time.sleep(0.2)
with open(sys.argv[2], "r+") as lock:
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        pass
    else:
        Path(sys.argv[3]).write_text("released before child finished\n")
        fcntl.flock(lock, fcntl.LOCK_UN)
Path(sys.argv[1]).write_text("finished\n")
'''
        child_command = shlex.join([
            "/usr/bin/python3", "-c", child, str(finished), str(lock_path), str(released_early),
        ])
        self.start("\n".join([
            initializer("ACFS_EARLY_APT_ACTIVE"),
            definition("acfs_wait_early_apt"),
            f"exec 9>{shlex.quote(str(lock_path))}",
            "flock -n 9",
            # Bash can spawn process substitution before discovering that a
            # dynamically allocated descriptor (>=10) exceeds this limit.
            "ulimit -n 10",
            "wrapper_status=0",
            f"acfs_wait_early_apt '' /bin/false /bin/false {child_command} || wrapper_status=$?",
            'printf "WRAPPER_STATUS=%s\\n" "$wrapper_status"',
            f"if [[ -f {shlex.quote(str(finished))} ]]; then",
            "    printf 'CHILD_FINISHED_AT_RETURN=true\\n'",
            "else",
            "    printf 'CHILD_FINISHED_AT_RETURN=false\\n'",
            "fi",
            "flock -u 9",
            # A broken implementation may return early. Retain observations
            # above, then reap its fixture so the negative control cannot leak.
            "wait",
        ]))
        status, output = self.finish()
        self.assertEqual(status, 0, output)
        wrapper_status = re.search(r"WRAPPER_STATUS=(\d+)", output)
        self.assertIsNotNone(wrapper_status, output)
        self.assertNotEqual(int(wrapper_status[1]), 0, output)
        self.assertIn("CHILD_FINISHED_AT_RETURN=true", output)
        self.assertEqual(finished.read_text(), "finished\n")
        self.assertFalse(released_early.exists(), output)

    def test_signal_handler_rejects_inherited_early_apt_ownership(self):
        attempted_signals = self.root / "forged-signal-attempts"
        unrelated_fd = self.root / "unrelated-descriptor"
        self.start("\n".join([
            "export ACFS_EARLY_APT_ACTIVE=true ACFS_EARLY_APT_PID=2147483647",
            "export ACFS_EARLY_APT_CONTROL_FD=197 ACFS_EARLY_APT_SIGNAL=TERM ACFS_EARLY_APT_SIGNAL_COUNT=0",
            initializer("ACFS_EARLY_APT_ACTIVE"),
            definition("_acfs_signal_handler"),
            definition("_acfs_bootstrap_signal_exit"),
            f"TEST_SIGNAL_ATTEMPTS={shlex.quote(str(attempted_signals))}",
            'kill() { printf "%s\\n" "$*" >> "$TEST_SIGNAL_ATTEMPTS"; }',
            "ACFS_CLEANUP_ACTIVE=false; ACFS_BOOTSTRAP_CHILD_STATE=QUIESCENT",
            f"exec 197>{shlex.quote(str(unrelated_fd))}",
            "trap 'printf \"descriptor preserved\\n\" >&197' EXIT",
            "_acfs_signal_handler TERM",
            "printf 'SIGNAL_HANDLER_RETURNED\\n'",
        ]))
        status, output = self.finish()
        self.assertEqual(status, 143, output)
        self.assertNotIn("SIGNAL_HANDLER_RETURNED", output)
        self.assertFalse(attempted_signals.exists())
        self.assertEqual(unrelated_fd.read_text(), "descriptor preserved\n")

    def test_early_gum_apt_detaches_from_controlling_terminal(self):
        output, events, timeouts = self.gum()
        self.assertIn("HAS_GUM=true", output)
        self.assertEqual(events, "update:started\nupdate:detached\ninstall:started\ninstall:detached\n")
        calls = [json.loads(call) for call in timeouts.read_text().splitlines()]
        self.assertEqual(len(calls), 2)
        self.assertTrue(all(call[:2] == ["--kill-after=10", "300"] for call in calls), calls)

    def test_early_gum_detached_noninteractive_bootstrap_succeeds(self):
        output, events, _ = self.gum(detached=True)
        self.assertIn("HAS_GUM=true", output)
        self.assertEqual(events, "update:started\nupdate:detached\ninstall:started\ninstall:detached\n")
        if os.geteuid() != 0:
            self.assertEqual((self.root / "sudo-events").read_text().splitlines(),
                             ["detached-cached-authorization"] * 5)

    def test_early_gum_simulated_nonroot_sudo_keeps_terminal_and_restores_environment(self):
        output, events, _ = self.gum(sudo_identity_fixture=True)
        self.assertIn("HAS_GUM=true", output)
        self.assertIn("install:detached", events)
        sudo_events = (self.root / "sudo-events").read_text().splitlines()
        self.assertEqual(sudo_events, ["foreground-terminal"] * 5)

    def test_early_gum_restores_monitor_mode_and_keeps_sudo_in_foreground(self):
        output, _, _ = self.gum(sudo_identity_fixture=True, monitor_mode=True)
        self.assertIn("HAS_GUM=true", output)
        self.assertIn("JOB_CONTROL_RESTORED=true", output)
        self.assertEqual((self.root / "sudo-events").read_text().splitlines(), ["foreground-terminal"] * 5)

    def test_early_gum_update_failure_stops_before_install(self):
        output, events, _ = self.gum(failure="update")
        self.assertIn("HAS_GUM=false", output)
        self.assertNotIn("install:started", events)

    def test_early_gum_install_failure_keeps_optional_fallback(self):
        output, events, _ = self.gum(failure="install")
        self.assertIn("HAS_GUM=false", output)
        self.assertIn("install:detached", events)

    def test_early_gum_install_failure_preserves_captured_diagnostics(self):
        output, events, _ = self.gum(failure="install-output")
        self.assertIn("HAS_GUM=false", output)
        self.assertIn("install:detached", events)
        self.assertIn("Charm repository may be unavailable or package not found", output)

    def test_early_gum_timeout_still_bounds_hanging_package_manager(self):
        output, events, _ = self.gum(failure="timeout")
        self.assertIn("HAS_GUM=false", output)
        self.assertIn("update:detached", events)
        self.assertNotIn("install:started", events)

    def test_early_gum_timeout_reaches_child_retaining_captured_output(self):
        output, events, _ = self.gum(failure="descendant")
        self.assertIn("HAS_GUM=false", output)
        self.assertIn("install:detached", events)
        self.assertEqual((self.root / "apt-child-events").read_text(), "started\nterminated\n")

    def test_early_gum_timeout_kills_package_manager_that_ignores_term(self):
        output, events, _ = self.gum(failure="ignore-term")
        self.assertIn("HAS_GUM=false", output)
        self.assertIn("install:detached", events)
        self.assertNotIn("install:survived-timeout", events)

    def test_early_gum_timeout_kills_resistant_child_after_apt_exits(self):
        output, events, _ = self.gum(failure="resistant-descendant")
        self.assertIn("HAS_GUM=false", output)
        self.assertIn("install:detached", events)

    def test_early_gum_terminal_interrupt_kills_resistant_child_after_apt_exits(self):
        self.gum(failure="interrupt-resistant", interrupt_signal=signal.SIGINT)

    def test_early_gum_terminal_interrupt_cleans_up_detached_apt_group(self):
        self.gum(failure="interrupt", interrupt_signal=signal.SIGINT)

    def test_early_gum_terminal_hangup_cleans_up_detached_apt_group(self):
        self.gum(failure="interrupt", interrupt_signal=signal.SIGHUP)

    def test_early_gum_sudo_terminal_interrupt_cleans_up_detached_apt_group(self):
        self.gum(failure="interrupt", sudo_identity_fixture=True, interrupt_signal=signal.SIGINT)

    def test_early_gum_pid_interrupt_reaps_children_before_unlocking(self):
        self.gum(failure="interrupt-resistant", interrupt_signal=signal.SIGINT, pid_only=True)

    def test_early_gum_pid_termination_reaps_children_before_unlocking(self):
        self.gum(failure="interrupt-resistant", interrupt_signal=signal.SIGTERM, pid_only=True)

    def test_early_gum_pid_hangup_reaps_children_before_unlocking(self):
        self.gum(failure="interrupt-resistant", interrupt_signal=signal.SIGHUP, pid_only=True)

    def test_early_gum_sudo_pid_termination_reaps_children_before_unlocking(self):
        self.gum(failure="interrupt-resistant", interrupt_signal=signal.SIGTERM,
                 sudo_identity_fixture=True, pid_only=True, parent_kill_fails=True)
        self.assertEqual((self.root / "sudo-events").read_text().splitlines(), ["foreground-terminal"] * 5)

    def test_early_gum_missing_session_tool_keeps_optional_fallback(self):
        output, events, timeouts = self.gum(setsid_available=False)
        self.assertIn("HAS_GUM=false", output)
        self.assertEqual(events, "")
        self.assertFalse(timeouts.exists())

    def test_early_gum_missing_guardian_sleep_keeps_optional_fallback(self):
        output, events, timeouts = self.gum(sleep_available=False)
        self.assertIn("HAS_GUM=false", output)
        self.assertEqual(events, "")
        self.assertFalse(timeouts.exists())

    def test_early_gum_missing_capture_mktemp_keeps_optional_fallback(self):
        output, events, timeouts = self.gum(mktemp_available=False)
        self.assertIn("HAS_GUM=false", output)
        self.assertEqual(events, "")
        self.assertFalse(timeouts.exists())

    def test_early_gum_dry_run_never_calls_package_manager(self):
        output, events, timeouts = self.gum(dry_run=True)
        self.assertIn("HAS_GUM=false", output)
        self.assertEqual(events, "")
        self.assertFalse(timeouts.exists())


class EarlyTimeoutResolverTests(unittest.TestCase):
    """install.sh's own resolver, used before install_helpers.sh is loaded."""

    def test_early_deadlines_prefer_the_gnu_alias_and_refuse_a_uutils_only_system(self):
        # The gum tests above replace this resolver, so check its timeout
        # branch directly, as test_install_helpers.bats does for the shared
        # copy: redirect its /usr/bin lookups into a private directory.
        resolver = definition("acfs_early_system_binary_path")
        self.assertIn("/usr/bin/gnutimeout", resolver)
        root = Path(tempfile.mkdtemp(prefix="acfs-early-timeout-"))
        self.addCleanup(shutil.rmtree, root, True)
        resolver = resolver.replace("/usr/bin/", str(root) + "/")
        timeout, gnu = root / "timeout", root / "gnutimeout"

        def resolve():
            result = subprocess.run(
                ["/bin/bash", "--noprofile", "--norc", "-c",
                 resolver + "\nacfs_early_system_binary_path timeout\n"],
                capture_output=True, text=True, timeout=10, env={"PATH": "/usr/bin:/bin"})
            return result.returncode, result.stdout

        timeout.write_text('#!/bin/sh\nprintf "timeout (uutils coreutils) 0.10.0\\n"\n')
        timeout.chmod(0o755)
        code, output = resolve()
        self.assertNotEqual(code, 0)
        self.assertEqual(output, "")

        timeout.write_text('#!/bin/sh\nprintf "timeout (GNU coreutils) 9.7\\n"\n')
        self.assertEqual(resolve(), (0, f"{timeout}\n"))

        gnu.write_text("#!/bin/sh\nexit 0\n")
        gnu.chmod(0o755)
        self.assertEqual(resolve(), (0, f"{gnu}\n"))


class InstallerSmokeTests(unittest.TestCase):
    """Real bounded probe processes and production smoke selection/exit logic."""

    @classmethod
    def setUpClass(cls):
        # Reap test-owned descendants even if their probe exits before them.
        import ctypes
        if ctypes.CDLL(None).prctl(36, 1, 0, 0, 0) != 0:
            raise RuntimeError("Linux child-subreaper support is required")

    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="acfs-smoke-test-"))
        self.target = self.root / "target's home; literal"
        self.bin = self.target / ".local/bin"
        self.bin.mkdir(parents=True)
        self.addCleanup(self.stop_probes)
        self.environment = {
            "PATH": "/usr/bin:/bin", "HOME": str(self.root),
            "TARGET_HOME": str(self.target), "ACFS_BIN_DIR": str(self.bin),
            "TEST_SMOKE_ROOT": str(self.root),
        }
        real_timeout = gnu_timeout()
        self.assertIsNotNone(real_timeout, "GNU timeout (gnutimeout on Ubuntu 26.04) is required")
        self.timeout = self.root / "timeout"
        self.timeout.write_text("#!/bin/bash\n" + r'''
set -euo pipefail
[[ "$1" == --kill-after=2s && "$2" == 120s ]] || exit 98
printf '%s\n' "$1 $2" >> "$TEST_SMOKE_ROOT/deadlines"
printf '%s\n' "$$" > "$TEST_SMOKE_ROOT/timeout.pid"
shift 2
# Scale only the production allowance/grace, retaining real GNU timeout,
# its process group, and the production guardian and strict child shells.
''' + f'exec {shlex.quote(real_timeout)} --kill-after=0.2s 0.3s "$@"\n')
        self.timeout.chmod(0o755)

    def stop_probes(self):
        for path in self.root.glob("*.pid"):
            pid = int(path.read_text())
            try:
                if path.name == "timeout.pid":
                    os.killpg(pid, signal.SIGKILL)
                else:
                    os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            try:
                os.waitpid(pid, 0)
            except ChildProcessError:
                pass

    def runner(self, body, *, selected=(), stdin="", missing_timeout=False):
        helpers = ROOT / "scripts/lib/install_helpers.sh"
        script = "\n".join([
            "set -euo pipefail",
            *(definition(name, helpers) for name in (
                "_acfs_user_path_export_source", "run_as_target_shell",
                "acfs_run_verification_shell", "acfs_selection_filters_active",
                "should_run_module",
            )),
            *(definition(name) for name in (
                "_smoke_target_path", "_smoke_run_as_target", "run_smoke_test",
                "acfs_legacy_module_selected", "acfs_smoke_install_fix_command",
            )),
            r'''
# Only identity is a fixture; shell execution and timeout remain real.
run_as_target() { HOME="$TARGET_HOME" "$@"; }
log_error() { printf '%s\n' "$*" >&2; }
_acfs_system_binary_path() {
    if [[ "$1" == timeout ]]; then
        [[ "$TEST_MISSING_TIMEOUT" != true ]] || return 1
        printf '%s/timeout\n' "$TEST_SMOKE_ROOT"
    elif [[ -x "/usr/bin/$1" ]]; then
        printf '/usr/bin/%s\n' "$1"
    else
        return 1
    fi
}
acfs_early_system_binary_path() { printf /bin/true; }
acfs_early_getent_passwd_entry() { printf 'tester:x:1000:1000::/home/tester:/bin/zsh'; }
user_login_shell_configured() { return 0; }
user_select_login_shell() { printf /bin/zsh; }
binary_installed() {
    printf '%s\n' "$1" >> "$TEST_SMOKE_ROOT/presence-probes"
    [[ -x "$ACFS_BIN_DIR/$1" ]]
}
acfs_postgres_ready() { printf 'postgres\n' >> "$TEST_SMOKE_ROOT/presence-probes"; return 1; }
acfs_legacy_module_is_required() { return 1; }
TARGET_USER=tester
MODE=vibe
SKIP_POSTGRES=false SKIP_VAULT=false SKIP_CLOUD=false
declare -a ONLY_MODULES=() ONLY_PHASES=() SKIP_MODULES=(excluded-fixture-module)
declare -A ACFS_EFFECTIVE_RUN=()
''',
            *(f"ACFS_EFFECTIVE_RUN[{shlex.quote(module)}]=1" for module in selected),
            body,
        ])
        (self.root / "runner.sh").write_text(script)
        environment = dict(self.environment, TEST_MISSING_TIMEOUT=str(missing_timeout).lower())
        process = subprocess.Popen(
            ["/bin/bash", "-p", "-c", script], text=True, env=environment,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            start_new_session=True)
        try:
            output, errors = process.communicate(stdin, timeout=4)
        except subprocess.TimeoutExpired:
            self.stop_probes()
            os.killpg(process.pid, signal.SIGKILL)
            output, errors = process.communicate(timeout=2)
            self.fail("Smoke probe exceeded the fixture deadline:\n" + output + errors)
        (self.root / "output.log").write_text(output + errors)
        return subprocess.CompletedProcess(process.args, process.returncode, output, errors)

    def binary(self, name, body="exit 0\n"):
        path = self.bin / name
        path.write_text("#!/bin/bash\n" + body)
        path.chmod(0o755)
        return path

    def hanging_binary(self, name, *, resistant_parent=True):
        path = self.bin / name
        path.write_text("#!/usr/bin/python3\n" + f"RESISTANT_PARENT={resistant_parent!r}\n" + r'''
import os, signal, time
from pathlib import Path
root = Path(os.environ["TEST_SMOKE_ROOT"])
(root / "probe.pid").write_text(str(os.getpid()))
if RESISTANT_PARENT:
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
if os.fork() == 0:
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    (root / "descendant.pid").write_text(str(os.getpid()))
    (root / "started").write_text("started\n")
    time.sleep(8)
    os._exit(0)
time.sleep(8)
''')
        path.chmod(0o755)

    def assert_probes_stopped(self):
        self.assertTrue((self.root / "started").exists(), "real probe never started")
        for name in ("probe.pid", "descendant.pid"):
            pid = int((self.root / name).read_text())
            deadline = time.monotonic() + 1
            while time.monotonic() < deadline:
                try:
                    reaped, _ = os.waitpid(pid, os.WNOHANG)
                except ChildProcessError:
                    reaped = 0
                if reaped or not Path(f"/proc/{pid}").exists():
                    break
                time.sleep(0.01)
            else:
                self.fail(f"Smoke probe process {pid} survived its deadline")
        self.assertIn("--kill-after=2s 120s", (self.root / "deadlines").read_text())

    def test_smoke_probe_preserves_success_native_failure_and_strict_failure(self):
        for command, expected in (("printf ready", 0), ("exit 37", 37),
                                  ("false; printf unexpected", 1)):
            with self.subTest(command=command):
                result = self.runner(f"_smoke_run_as_target {shlex.quote(command)}")
                self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
                self.assertEqual(result.stdout, "ready" if expected == 0 else "")

    def test_smoke_probe_cannot_consume_remaining_installer_input(self):
        result = self.runner(r'''
status=0
_smoke_run_as_target 'read -r stolen' || status=$?
IFS= read -r remaining
printf 'status:%s remaining:%s\n' "$status" "$remaining"
''', stdin="remaining-installer-input\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "status:1 remaining:remaining-installer-input\n")

    def test_smoke_probe_preserves_target_home_and_literal_search_path(self):
        self.binary("target-tool", 'printf "home:%s\\n" "$HOME"\n')
        current_bin = self.root / "current-bin"
        current_bin.mkdir()
        current_only = current_bin / "caller-only-tool"
        current_only.write_text("#!/bin/bash\nexit 0\n")
        current_only.chmod(0o755)
        self.environment["PATH"] = str(current_bin) + ":/usr/bin:/bin"
        result = self.runner("_smoke_run_as_target 'target-tool; ! command -v caller-only-tool'")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stdout, f"home:{self.target}\n")

    def test_smoke_probe_fails_closed_without_trusted_timeout(self):
        result = self.runner("_smoke_run_as_target 'printf should-not-run'", missing_timeout=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")
        self.assertFalse((self.root / "deadlines").exists())

    def test_smoke_help_deadline_stops_resistant_parent_and_descendant(self):
        self.hanging_binary("ntm")
        result = self.runner("_smoke_run_as_target 'command -v ntm >/dev/null && ntm --help'")
        self.assertEqual(result.returncode, 137, result.stdout + result.stderr)
        self.assert_probes_stopped()

    def test_smoke_help_deadline_stops_descendant_after_parent_exits(self):
        self.hanging_binary("ntm", resistant_parent=False)
        result = self.runner("_smoke_run_as_target 'command -v ntm >/dev/null && ntm --help'")
        self.assertEqual(result.returncode, 137, result.stdout + result.stderr)
        self.assert_probes_stopped()

    def test_smoke_only_checks_selected_agents_languages_and_cloud_tools(self):
        for name in ("codex", "uv", "vercel"):
            self.binary(name)
        result = self.runner("run_smoke_test", selected=("agents.codex", "lang.uv", "cloud.vercel"))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("2/2 critical passed, 0 warnings", result.stderr)
        self.assertIn("Agents: codex", result.stderr)
        self.assertIn("Cloud CLIs: vercel", result.stderr)
        self.assertNotIn("missing", result.stderr)
        self.assertEqual((self.root / "presence-probes").read_text(), "vercel\n")
        self.assertFalse((self.root / "deadlines").exists(), "deselected tools must not run")

    def test_smoke_records_only_failed_members_of_grouped_checks(self):
        self.binary("codex")
        self.binary("uv")
        result = self.runner(r'''
if run_smoke_test; then exit 10; fi
printf '%s\n' "${ACFS_SMOKE_FAILED_MODULES[@]}"
''', selected=("agents.claude", "agents.codex", "agents.antigravity", "lang.bun", "lang.uv"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertCountEqual(result.stdout.splitlines(), ["agents.claude", "agents.antigravity", "lang.bun"])

    def test_checkpoint_retains_smoke_obligations_across_narrow_repairs(self):
        state = ROOT / "scripts/lib/state.sh"
        result = self.runner("source " + shlex.quote(str(state)) + " --selection-only\n" + r'''
TARGET_USER="$(id -un)"
ACFS_STATE_FILE="$TEST_SMOKE_ROOT/state.json"
printf '%s\n' '{"completed_phases":["agents","finalize"],"partial_phases":[]}' > "$ACFS_STATE_FILE"
state_update_smoke_pending "" "agents.codex agents.claude lang.uv"
state_has_required_failures
# The phase's own verifier can complete while a terminal obligation survives.
state_phase_reconcile agents previous
state_has_required_failures
# A verified language cannot clear either untested agent in an interrupted run.
state_update_smoke_pending "lang.uv" ""
jq -e '.pending_smoke_modules == ["agents.claude","agents.codex"]' "$ACFS_STATE_FILE"
# Repeat the failed check, then successfully repair only that agent.
state_update_smoke_pending "agents.claude agents.codex" "agents.claude agents.codex"
state_update_smoke_pending "agents.codex" ""
jq -e '.pending_smoke_modules == ["agents.claude"] and .partial_phases == ["post_install"]' "$ACFS_STATE_FILE"
state_has_required_failures
# An unrelated failed phase must outlive the final successful smoke.
state_update '.partial_phases += ["filesystem"]'
state_update_smoke_pending "agents.claude" ""
jq -e 'has("pending_smoke_modules") == false and .partial_phases == ["filesystem"]' "$ACFS_STATE_FILE"
state_has_required_failures
''')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_smoke_selected_missing_agent_still_fails_with_selected_repair_only(self):
        result = self.runner("run_smoke_test", selected=("agents.claude",))
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("Agents: missing claude", result.stderr)
        self.assertIn("0/1 critical passed, 1 critical failed", result.stderr)
        self.assertIn("--only agents.claude", result.stderr)
        self.assertNotIn("--only agents.codex", result.stderr)
        self.assertNotIn("--only agents.antigravity", result.stderr)

    def test_smoke_accepts_uv_in_its_default_directory_with_custom_primary_bin(self):
        standard_bin = self.target / ".local/bin"
        standard_bin.mkdir(parents=True, exist_ok=True)
        uv = standard_bin / "uv"
        uv.write_text("#!/bin/bash\nexit 0\n")
        uv.chmod(0o755)
        custom_bin = self.target / "custom-bin"
        custom_bin.mkdir()
        self.environment["ACFS_BIN_DIR"] = str(custom_bin)
        result = self.runner("run_smoke_test", selected=("lang.uv",))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("1/1 critical passed, 0 warnings", result.stderr)

    def test_smoke_runs_selected_onboard_runtime_check_in_the_target_account(self):
        self.binary("onboard", r'''
[[ "$#" == 1 && "$1" == --check-runtime ]] || exit 43
printf '%s\n' "$HOME" > "$TEST_SMOKE_ROOT/onboard-home"
''')
        result = self.runner("run_smoke_test", selected=("acfs.onboard",))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((self.root / "onboard-home").read_text(), f"{self.target}\n")
        self.assertIn("Onboard: available", result.stderr)
        self.assertIn("1/1 critical passed, 0 warnings", result.stderr)

    def test_smoke_rejects_an_executable_but_broken_onboard(self):
        self.binary("onboard", "exit 37\n")
        result = self.runner(r'''
if run_smoke_test; then exit 10; fi
printf '%s\n' "${ACFS_SMOKE_FAILED_MODULES[@]}"
''', selected=("acfs.onboard",))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stdout, "acfs.onboard\n")
        self.assertIn("Onboard: missing or nonfunctional", result.stderr)
        self.assertIn("--only acfs.onboard", result.stderr)
        self.assertIn("0/1 critical passed, 1 critical failed", result.stderr)

    def test_smoke_onboard_runtime_check_stops_a_resistant_descendant(self):
        self.hanging_binary("onboard", resistant_parent=False)
        result = self.runner("run_smoke_test", selected=("acfs.onboard",))
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("Onboard: missing or nonfunctional", result.stderr)
        self.assert_probes_stopped()

    def test_smoke_never_executes_an_omitted_onboard(self):
        self.binary("onboard", 'printf unexpected > "$TEST_SMOKE_ROOT/onboard-probe"\nexit 37\n')
        result = self.runner("run_smoke_test")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Onboard: not selected", result.stderr)
        self.assertFalse((self.root / "onboard-probe").exists())
        self.assertFalse((self.root / "deadlines").exists())

    def test_smoke_selected_optional_cloud_failure_remains_a_warning(self):
        result = self.runner("run_smoke_test", selected=("cloud.vercel",))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Cloud CLIs: missing vercel (optional)", result.stderr)
        self.assertIn("0/0 critical passed, 1 warnings", result.stderr)
        self.assertEqual((self.root / "presence-probes").read_text(), "vercel\n")

    def test_smoke_agent_mail_systemctl_probe_is_bounded(self):
        self.binary("am")
        self.hanging_binary("systemctl", resistant_parent=False)
        result = self.runner("run_smoke_test", selected=("stack.mcp_agent_mail",))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Agent Mail: installed but service is not running", result.stderr)
        self.assertIn("0/0 critical passed, 1 warnings", result.stderr)
        self.assert_probes_stopped()

    def test_smoke_selected_unhealthy_ntm_fails_terminal_verdict(self):
        self.binary("ntm", "exit 37\n")
        result = self.runner("run_smoke_test", selected=("stack.ntm",))
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("NTM: not working", result.stderr)
        self.assertIn("0/1 critical passed, 1 critical failed", result.stderr)

    def test_smoke_stack_help_checks_use_manifest_module_ids(self):
        bindings = {
            "ntm": "stack.ntm", "ubs": "stack.ultimate_bug_scanner",
            "bv": "stack.beads_viewer", "cass": "stack.cass",
            "cm": "stack.cm", "caam": "stack.caam", "slb": "stack.slb",
        }
        for tool, module in bindings.items():
            with self.subTest(module=module):
                probe_log = self.root / "tool-probes"
                previous = probe_log.read_text().splitlines() if probe_log.exists() else []
                self.binary(tool, f"printf '%s\\n' {shlex.quote(tool)} >> \"$TEST_SMOKE_ROOT/tool-probes\"\n")
                result = self.runner("run_smoke_test", selected=(module,))
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                expected = previous + [tool] * (2 if tool == "ntm" else 1)
                self.assertEqual(probe_log.read_text().splitlines(), expected)


if __name__ == "__main__":
    unittest.main(verbosity=2)
