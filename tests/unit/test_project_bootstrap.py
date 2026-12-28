"""Exercise the real newproj entrypoint and generated projects without third-party dependencies."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/lib/newproj.sh"
BASH = shutil.which("bash")


class BootstrapTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="acfs-bootstrap-test-")
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name).resolve()
        self.target = self.base / "project with spaces"
        self.env = os.environ.copy()
        self.env.update({"ACFS_PROJECTS_DIR": str(self.base), "PYTHONDONTWRITEBYTECODE": "1"})

    def run_cli(self, *args, ok=True, env=None):
        result = subprocess.run([BASH, str(SCRIPT), *map(str, args)], env=env or self.env, text=True, capture_output=True, timeout=60)
        if ok:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout)
        return result

    def plan(self, *args):
        return json.loads(self.run_cli("--plan", "demo", self.target, *args).stdout)

    def save(self, plan):
        path = self.base / "reviewed.json"
        path.write_text(json.dumps(plan))
        return path

    def test_plan_is_deterministic_and_creates_nothing(self):
        first = self.plan("--preset", "first-project")
        self.assertEqual(first, self.plan("--preset", "first-project"))
        self.assertFalse(self.target.exists())
        self.assertEqual(list(self.base.iterdir()), [])
        self.assertTrue(all(value is False for value in first["effects"].values()))
        for entry in first["files"]:
            self.assertEqual(entry["sha256"], hashlib.sha256(entry["content"].encode()).hexdigest())

    def test_python_project_is_runnable_without_installing_dependencies(self):
        plan = self.plan("--preset", "first-project")
        result = json.loads(self.run_cli("--apply", self.save(plan), "--yes").stdout)
        self.assertEqual(result["status"], "created")
        check = subprocess.run(["sh", str(self.target / "scripts/check.sh")], text=True, capture_output=True)
        self.assertEqual(check.returncode, 0, check.stderr)
        self.assertIn("Ran 3 tests", check.stderr)
        branch = subprocess.check_output(["git", "-C", str(self.target), "symbolic-ref", "HEAD"], text=True)
        self.assertEqual(branch.strip(), "refs/heads/main")
        self.assertEqual(subprocess.check_output(["git", "-C", str(self.target), "diff", "--cached", "--name-only"]), b"")
        self.assertEqual(subprocess.check_output(["git", "-C", str(self.target), "remote"]), b"")
        state = self.target / plan["state_file"]
        self.assertEqual(state.stat().st_mode & 0o777, 0o600)
        self.assertEqual(json.loads(state.read_text())["status"], "complete")
        self.assertFalse((self.target / ".claude").exists())

    def test_only_explicitly_requested_files_are_created(self):
        plan = self.plan("--with", "readme")
        self.run_cli("--apply", self.save(plan), "--yes")
        files = sorted(str(p.relative_to(self.target)) for p in self.target.rglob("*") if p.is_file())
        self.assertEqual(files, [".acfs/bootstrap-state.json", "README.md"])
        self.assertEqual(plan["commands"], [])

    def test_typescript_starter_source_executes_and_uses_bun_tests(self):
        plan = self.plan("--preset", "first-project", "--stack", "typescript")
        self.run_cli("--apply", self.save(plan), "--yes")
        package = json.loads((self.target / "package.json").read_text())
        self.assertEqual(package["scripts"]["test"], "bun test")
        node = shutil.which("node")
        if not node:
            self.skipTest("Node required to execute generated TypeScript source; Bun is not emulated")
        program = 'import assert from "node:assert/strict"; import {stripTypeScriptTypes} from "node:module"; import {readFileSync} from "node:fs"; const source=stripTypeScriptTypes(readFileSync(process.argv[1],"utf8")); const {greet}=await import("data:text/javascript,"+encodeURIComponent(source)); assert.equal(greet("world"),"Hello, world!"); assert.equal(greet(" Ada "),"Hello, Ada!"); assert.throws(()=>greet(" "));'
        result = subprocess.run([node, "--input-type=module", "-e", program, str(self.target / "src/app.ts")], capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.target / "package-lock.json").exists())

    def test_rust_starter_builds_offline_and_preserves_reviewed_lockfile(self):
        if not shutil.which("cargo"):
            self.skipTest("native Cargo toolchain unavailable")
        # The package name is a keyword and the project is inside a workspace.
        (self.base / "Cargo.toml").write_text('[workspace]\nmembers = []\n')
        plan = json.loads(self.run_cli("--plan", "Self", self.target, "--preset", "first-project", "--stack", "rust").stdout)
        saved = self.save(plan)
        self.run_cli("--apply", saved, "--yes")
        self.assertIn("rust-toolchain.toml", (self.target / "AGENTS.md").read_text())
        lockfile = self.target / "Cargo.lock"
        before = lockfile.read_bytes()
        result = subprocess.run(["sh", str(self.target / "scripts/check.sh")], cwd=self.base, env=self.env,
                                capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("3 passed", result.stdout)
        self.assertEqual(lockfile.read_bytes(), before)
        subprocess.run(["git", "check-ignore", "-q", "target/debug"], cwd=self.target, check=True)
        self.run_cli("--apply", saved, "--yes", "--resume")

    def test_go_starter_builds_without_workspace_or_downloads(self):
        go = shutil.which("go")
        if not go or not subprocess.run([go, "version"], capture_output=True).stdout.startswith(b"go version go"):
            self.skipTest("native Go toolchain unavailable")
        plan = json.loads(self.run_cli("--plan", "v1", self.target, "--preset", "first-project", "--stack", "go").stdout)
        saved = self.save(plan)
        self.run_cli("--apply", saved, "--yes")
        before = (self.target / "go.mod").read_bytes()
        env = {**self.env, "GOWORK": str(self.base / "absent-workspace"), "GOTOOLCHAIN": "go99.0.0",
               "GOPROXY": "http://127.0.0.1:1", "GOSUMDB": "invalid"}
        result = subprocess.run(["sh", str(self.target / "scripts/check.sh")], cwd=self.base, env=env,
                                capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("example.com/project-v1", result.stdout)
        self.assertEqual((self.target / "go.mod").read_bytes(), before)
        self.assertFalse((self.target / "go.sum").exists())
        self.run_cli("--apply", saved, "--yes", "--resume")

    def test_apply_requires_explicit_confirmation(self):
        path = self.save(self.plan("--with", "readme"))
        self.run_cli("--apply", path, ok=False)
        self.assertFalse(self.target.exists())

    def test_apply_does_not_accept_unreviewed_overrides(self):
        path = self.save(self.plan("--with", "readme"))
        self.run_cli("--apply", path, "--yes", "--stack", "typescript", ok=False)
        self.assertFalse(self.target.exists())

    def test_tampered_content_or_commands_never_execute(self):
        for field in ("content", "command", "path", "extra"):
            with self.subTest(field=field):
                plan = self.plan("--with", "readme")
                if field == "content":
                    plan["files"][0]["content"] = "unreviewed code"
                elif field == "command":
                    plan["commands"] = [{"id": "git-init", "argv": ["sh", "-c", "touch marker"]}]
                elif field == "path":
                    plan["files"][0]["path"] = "../outside"
                else:
                    plan["unreviewed"] = True
                # Even recomputing a digest must not turn a plan into arbitrary code execution.
                unsigned = {k: v for k, v in plan.items() if k != "plan_id"}
                plan["plan_id"] = hashlib.sha256(json.dumps(unsigned, sort_keys=True, ensure_ascii=True, separators=(",", ":")).encode()).hexdigest()
                self.run_cli("--apply", self.save(plan), "--yes", ok=False)
                self.assertFalse(self.target.exists())

    def test_existing_contents_are_never_overwritten(self):
        plan = self.plan("--with", "readme")
        self.target.mkdir()
        valuable = self.target / "README.md"
        valuable.write_text("user work")
        self.run_cli("--apply", self.save(plan), "--yes", ok=False)
        self.assertEqual(valuable.read_text(), "user work")
        self.assertFalse((self.target / ".acfs").exists())

    def test_empty_existing_directory_is_bound_to_its_identity(self):
        self.target.mkdir()
        plan = self.plan("--with", "readme")
        self.target.rename(self.base / "moved")
        self.target.mkdir()
        self.run_cli("--apply", self.save(plan), "--yes", ok=False)
        self.assertEqual(list(self.target.iterdir()), [])

    def git_directory_change_fixture(self, change):
        """Use real Git; inject a concurrent filesystem change after init."""
        executable = shutil.which("git")
        self.assertIsNotNone(executable)
        bin_dir = self.base / "git-tools"
        bin_dir.mkdir()
        script = bin_dir / "git"
        script.write_text("#!" + shutil.which("python3") + "\n" + '''import os, pathlib, subprocess, sys
result = subprocess.run([os.environ["ACFS_TEST_REAL_GIT"], *sys.argv[1:]], check=False)
if result.returncode:
    sys.exit(result.returncode)
log = pathlib.Path(os.environ["ACFS_TEST_GIT_CALLS"])
with log.open("a") as stream:
    stream.write("git init completed\\n")
target = pathlib.Path(os.environ["ACFS_TEST_PROJECT"])
retained = pathlib.Path(os.environ["ACFS_TEST_RETAINED"])
change = os.environ["ACFS_TEST_DIRECTORY_CHANGE"]
if change == "parent":
    target.parent.rename(retained)
    target.parent.mkdir()
    target.mkdir()
elif change in ("replace", "symlink"):
    target.rename(retained)
    if change == "symlink":
        target.symlink_to(retained, target_is_directory=True)
    else:
        target.mkdir()
if change != "symlink":
    (target / "concurrent-work.txt").write_text("unrelated user work\\n")
''')
        script.chmod(0o755)
        retained = self.base / "retained-directory"
        self.env.update({"PATH": str(bin_dir) + os.pathsep + self.env["PATH"],
                         "ACFS_TEST_REAL_GIT": executable,
                         "ACFS_TEST_GIT_CALLS": str(self.base / "git-calls"),
                         "ACFS_TEST_PROJECT": str(self.target),
                         "ACFS_TEST_RETAINED": str(retained),
                         "ACFS_TEST_DIRECTORY_CHANGE": change})
        return retained

    def test_directory_replacement_after_last_command_is_not_reported_complete(self):
        retained = self.git_directory_change_fixture("replace")
        plan = self.plan("--with", "git,readme")
        path = self.save(plan)
        failed = self.run_cli("--apply", path, "--yes", ok=False)
        self.assertIn("project directory", failed.stderr)
        self.assertIn("nothing was removed", failed.stderr)
        state = json.loads((retained / plan["state_file"]).read_text())
        self.assertEqual(state["status"], "failed")
        self.assertEqual(state["completed_commands"], ["git-init"])
        self.assertEqual(sorted(p.name for p in self.target.iterdir()), ["concurrent-work.txt"])
        self.assertEqual((self.target / "concurrent-work.txt").read_text(), "unrelated user work\n")

        # Restore the original directory without deleting either project.
        replacement = self.base / "retained-replacement"
        self.target.rename(replacement)
        retained.rename(self.target)
        result = json.loads(self.run_cli("--apply", path, "--yes", "--resume").stdout)
        self.assertEqual(result["status"], "resumed")
        self.assertEqual((self.base / "git-calls").read_text(), "git init completed\n")
        self.assertEqual((replacement / "concurrent-work.txt").read_text(), "unrelated user work\n")

    def test_project_symlink_added_during_apply_stops_later_tool_commands(self):
        log = self.br_fixture()
        retained = self.git_directory_change_fixture("symlink")
        plan = self.plan("--with", "git,beads,readme")
        failed = self.run_cli("--apply", self.save(plan), "--yes", ok=False)
        self.assertIn("project directory", failed.stderr)
        self.assertFalse(log.exists(), "do not initialize Beads through a replaced project path")
        self.assertTrue(self.target.is_symlink())
        self.assertFalse((retained / ".beads").exists())
        self.assertEqual(json.loads((retained / plan["state_file"]).read_text())["status"], "failed")

    def test_ancestor_replacement_during_apply_stops_later_tool_commands(self):
        parent = self.base / "workspace"
        parent.mkdir()
        self.target = parent / "project"
        log = self.br_fixture()
        retained = self.git_directory_change_fixture("parent")
        plan = self.plan("--with", "git,beads,readme")
        failed = self.run_cli("--apply", self.save(plan), "--yes", ok=False)
        self.assertIn("project directory", failed.stderr)
        self.assertFalse(log.exists())
        self.assertEqual((self.target / "concurrent-work.txt").read_text(), "unrelated user work\n")
        original = retained / self.target.name
        self.assertFalse((original / ".beads").exists())
        self.assertEqual(json.loads((original / plan["state_file"]).read_text())["status"], "failed")

    def test_concurrent_contents_do_not_change_project_directory_identity(self):
        self.git_directory_change_fixture("contents")
        path = self.save(self.plan("--with", "git,readme"))
        result = json.loads(self.run_cli("--apply", path, "--yes").stdout)
        self.assertEqual(result["status"], "created")
        self.assertEqual((self.target / "concurrent-work.txt").read_text(), "unrelated user work\n")
        self.assertTrue((self.target / "README.md").is_file())

    def test_existing_empty_directory_can_be_populated(self):
        self.target.mkdir()
        path = self.save(self.plan("--with", "readme"))
        self.run_cli("--apply", path, "--yes")
        self.assertTrue((self.target / "README.md").exists())

    def test_target_symlink_is_rejected(self):
        outside = self.base / "outside"
        outside.mkdir()
        self.target.symlink_to(outside, target_is_directory=True)
        self.run_cli("--plan", "demo", self.target, "--with", "readme", ok=False)
        self.assertEqual(list(outside.iterdir()), [])

    def test_git_environment_cannot_redirect_initialization(self):
        path = self.save(self.plan("--with", "git,readme"))
        env = self.env.copy()
        env.update({"GIT_DIR": str(self.base / "outside.git"), "GIT_WORK_TREE": str(self.base), "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "init.defaultBranch", "GIT_CONFIG_VALUE_0": "wrong"})
        self.run_cli("--apply", path, "--yes", env=env)
        self.assertFalse((self.base / "outside.git").exists())
        self.assertTrue((self.target / ".git").is_dir())

    def test_missing_selected_tool_fails_before_creating_project(self):
        path = self.save(self.plan("--with", "git,readme"))
        bin_dir = self.base / "bin"
        bin_dir.mkdir()
        (bin_dir / "python3").symlink_to(shutil.which("python3"))
        env = {**self.env, "PATH": str(bin_dir)}
        result = self.run_cli("--apply", path, "--yes", ok=False, env=env)
        self.assertIn("required executable is missing: git", result.stderr)
        self.assertFalse(self.target.exists())

    def test_explicit_selection_and_feature_dependencies_are_required(self):
        for options in ([], ["--with", "unknown"], ["--with", "readme,readme"], ["--with", "ci"]):
            self.run_cli("--plan", "demo", self.target, *options, ok=False)
            self.assertFalse(self.target.exists())

    def test_duplicate_json_keys_and_non_regular_plans_are_rejected(self):
        path = self.base / "bad.json"
        path.write_text('{"project":{},"project":{}}')
        self.run_cli("--apply", path, "--yes", ok=False)
        fifo = self.base / "pipe"
        os.mkfifo(fifo)
        self.run_cli("--apply", fifo, "--yes", ok=False)
        self.assertFalse(self.target.exists())

    def test_invalid_project_names_are_rejected_without_writes(self):
        for name in ("../escape", "-option", "has space", "$(touch marker)", "x" * 65):
            self.run_cli("--plan", name, self.target, "--with", "readme", ok=False)
        self.assertEqual(list(self.base.iterdir()), [])

    def br_fixture(self, failure=""):
        bin_dir = self.base / "tools"
        bin_dir.mkdir()
        script = bin_dir / "br"
        script.write_text("#!" + shutil.which("python3") + "\n" + '''import json, os, pathlib, sys
log = pathlib.Path(os.environ["BOOTSTRAP_TEST_LOG"])
with log.open("a") as stream:
    stream.write(json.dumps(sys.argv[1:]) + "\\n")
beads = pathlib.Path(".beads")
if sys.argv[1:] == ["init"]:
    failure = os.environ.get("BOOTSTRAP_TEST_FAILURE", "")
    if failure == "before":
        sys.exit(19)
    beads.mkdir(exist_ok=True)
    (beads / "beads.db").write_text("fixture, not a real Beads database")
    if failure == "after":
        sys.exit(20)
elif sys.argv[1:] == ["ready", "--json"]:
    if not (beads / "beads.db").is_file():
        sys.exit(21)
    print("[]")
else:
    sys.exit(22)
''')
        script.chmod(0o755)
        self.env.update({"PATH": str(bin_dir) + os.pathsep + self.env["PATH"], "BOOTSTRAP_TEST_LOG": str(self.base / "tool.log"), "BOOTSTRAP_TEST_FAILURE": failure})
        return self.base / "tool.log"

    def assert_tool_cancellation(self, signum, *, whole_group=False):
        """Interrupt the real CLI while a detached tool and its child can write."""
        log = self.br_fixture()
        original_path = self.env["PATH"]
        real_git = shutil.which("git", path=original_path)
        tools = self.base / "interrupt-tools"
        tools.mkdir()
        script = tools / "git"
        script.write_text("#!" + shutil.which("python3") + "\n" + '''import json, os, pathlib, signal, subprocess, sys, time
base = pathlib.Path(os.environ["BOOTSTRAP_INTERRUPT_FIXTURE"])
for signum in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
    signal.signal(signum, signal.SIG_IGN)
def wait_for(path):
    deadline = time.monotonic() + 10
    while not path.exists():
        if time.monotonic() >= deadline:
            sys.exit(97)
        time.sleep(0.01)
if sys.argv[1:] == ["--fixture-child"]:
    (base / "child-ready").touch()
    wait_for(base / "release")
    (base / "late-child-write").write_text("descendant survived cancellation")
    sys.exit(0)
child = subprocess.Popen([sys.executable, __file__, "--fixture-child"])
wait_for(base / "child-ready")
(base / "identities.json").write_text(json.dumps({"parent": os.getpid(), "child": child.pid, "group": os.getpgrp()}))
(base / "ready").touch()
wait_for(base / "release")
child.wait()
(base / "late-tool-write").write_text("tool survived cancellation")
os.execv(os.environ["BOOTSTRAP_REAL_GIT"], [os.environ["BOOTSTRAP_REAL_GIT"], *sys.argv[1:]])
''')
        script.chmod(0o755)
        self.env.update({"PATH": str(tools) + os.pathsep + original_path,
                         "BOOTSTRAP_INTERRUPT_FIXTURE": str(tools), "BOOTSTRAP_REAL_GIT": real_git})
        plan = self.plan("--with", "git,beads,readme")
        path = self.save(plan)
        process = subprocess.Popen([BASH, str(SCRIPT), "--apply", str(path), "--yes"],
                                   env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   text=True, start_new_session=True)
        identities = None
        try:
            deadline = time.monotonic() + 5
            while not (tools / "ready").exists() and time.monotonic() < deadline:
                self.assertIsNone(process.poll(), "bootstrap exited before the tool started")
                time.sleep(0.01)
            self.assertTrue((tools / "ready").exists(), "detached tool did not start")
            identities = json.loads((tools / "identities.json").read_text())
            self.assertNotEqual(identities["group"], process.pid)
            files = {entry["path"]: ((self.target / entry["path"]).read_bytes(),
                                    (self.target / entry["path"]).stat().st_ino) for entry in plan["files"]}
            if whole_group:
                os.killpg(process.pid, signum)
            else:
                process.send_signal(signum)
            process.wait(timeout=5)
            # Any surviving child is now free to mutate the project. Waiting
            # for its exit avoids a timing-based assertion about missing files.
            (tools / "release").touch()
            output, errors = process.communicate(timeout=5)

            def running(pid):
                result = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)],
                                        capture_output=True, text=True, timeout=2)
                status = result.stdout.strip()
                return bool(status) and not status.startswith("Z")

            deadline = time.monotonic() + 3
            while any(running(identities[key]) for key in ("parent", "child")) and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertFalse(any(running(identities[key]) for key in ("parent", "child")),
                             "owned tool processes survived cancellation")
            self.assertEqual(process.returncode, 128 + signum, output + errors)
            self.assertIn('"status": "cancelled"', errors)
            self.assertIn("--resume", errors)
            self.assertFalse((tools / "late-child-write").exists())
            self.assertFalse((tools / "late-tool-write").exists())
            self.assertFalse((self.target / ".git").exists())
            self.assertFalse(log.exists(), "cancellation must prevent the later Beads command")
            state = json.loads((self.target / plan["state_file"]).read_text())
            self.assertEqual(state["status"], "failed")
            self.assertEqual(state["completed_commands"], [])
            self.assertEqual(state["completed_files"], [entry["path"] for entry in plan["files"]])

            self.env["PATH"] = original_path
            resumed = json.loads(self.run_cli("--apply", path, "--yes", "--resume").stdout)
            self.assertEqual(resumed["completed_commands"], ["git-init", "beads-init"])
            self.assertEqual(files, {name: ((self.target / name).read_bytes(), (self.target / name).stat().st_ino)
                                     for name in files})
            self.assertEqual(json.loads((self.target / plan["state_file"]).read_text())["status"], "complete")
        finally:
            # Also release a fixture whose readiness was delayed beyond the
            # test deadline; a failed assertion must not leave it waiting.
            (tools / "release").touch()
            if identities is None and (tools / "ready").exists():
                identities = json.loads((tools / "identities.json").read_text())
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGKILL)
            if identities is not None:
                try:
                    os.killpg(identities["group"], signal.SIGKILL)
                except ProcessLookupError:
                    pass
            process.communicate(timeout=5)

    def test_hangup_quiesces_detached_tool_group_and_preserves_resumable_state(self):
        self.assert_tool_cancellation(signal.SIGHUP, whole_group=True)

    def test_pid_termination_quiesces_term_resistant_descendants_before_resume(self):
        self.assert_tool_cancellation(signal.SIGTERM)

    def test_pid_interrupt_cancels_without_running_later_bootstrap_commands(self):
        self.assert_tool_cancellation(signal.SIGINT)

    def assert_tool_capture_failure(self, *, overflow):
        """Output bounds and deadlines must stop the whole mutating tool group."""
        log = self.br_fixture()
        original_path = self.env["PATH"]
        tools = self.base / "capture-tools"
        tools.mkdir()
        script = tools / "git"
        script.write_text("#!" + shutil.which("python3") + "\n" + '''import json, os, pathlib, signal, subprocess, sys, time
base = pathlib.Path(os.environ["BOOTSTRAP_CAPTURE_FIXTURE"])
for signum in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
    signal.signal(signum, signal.SIG_IGN)
def wait_for(path):
    deadline = time.monotonic() + 45
    while not path.exists():
        if time.monotonic() >= deadline:
            sys.exit(97)
        time.sleep(0.01)
if sys.argv[1:] == ["--fixture-child"]:
    (base / "child-ready").touch()
    wait_for(base / "release")
    (base / "late-child-write").write_text("descendant survived the capture failure")
    sys.exit(0)
child = subprocess.Popen([sys.executable, __file__, "--fixture-child"])
wait_for(base / "child-ready")
(base / "identities.json").write_text(json.dumps({"parent": os.getpid(), "child": child.pid, "group": os.getpgrp()}))
(base / "ready").touch()
if os.environ["BOOTSTRAP_CAPTURE_MODE"] == "overflow":
    # stderr stays private and must never backpressure the stdout reader.
    for _ in range(17):
        os.write(2, b"SECRET_FROM_TOOL_DIAGNOSTIC" * 4096)
        chunk = memoryview(b"x" * 65536)
        while chunk:
            chunk = chunk[os.write(1, chunk):]
else:
    # A resistant descendant keeps the output pipe open after its leader exits.
    # The original 30-second deadline must still cover this inherited writer.
    sys.exit(0)
wait_for(base / "release")
child.wait()
(base / "late-tool-write").write_text("tool survived the capture failure")
''')
        script.chmod(0o755)
        self.env.update({"PATH": str(tools) + os.pathsep + original_path,
                         "BOOTSTRAP_CAPTURE_FIXTURE": str(tools),
                         "BOOTSTRAP_CAPTURE_MODE": "overflow" if overflow else "deadline"})
        plan = self.plan("--with", "git,beads,readme")
        path = self.save(plan)
        started = time.monotonic()
        process = subprocess.Popen([BASH, str(SCRIPT), "--apply", str(path), "--yes"],
                                   env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   text=True, start_new_session=True)
        identities = None
        try:
            deadline = time.monotonic() + 5
            while not (tools / "ready").exists() and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertTrue((tools / "ready").exists(), "detached tool did not start")
            identities = json.loads((tools / "identities.json").read_text())
            files = {entry["path"]: ((self.target / entry["path"]).read_bytes(),
                                    (self.target / entry["path"]).stat().st_ino) for entry in plan["files"]}
            # Overflow must fail as bytes arrive, before the tool exits or its
            # deadline elapses. The deadline case uses the real production 30s.
            process.wait(timeout=5 if overflow else 35)
            elapsed = time.monotonic() - started
            (tools / "release").touch()
            output, errors = process.communicate(timeout=5)
            self.assertEqual(process.returncode, 1, output + errors)
            self.assertIn("response exceeds 1 MiB" if overflow else "timed out after 30", errors)
            self.assertNotIn("SECRET_FROM_TOOL_DIAGNOSTIC", output + errors)
            if not overflow:
                self.assertGreaterEqual(elapsed, 29)
                self.assertLess(elapsed, 35)

            def running(pid):
                result = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)],
                                        capture_output=True, text=True, timeout=2)
                status = result.stdout.strip()
                return bool(status) and not status.startswith("Z")

            deadline = time.monotonic() + 3
            while any(running(identities[key]) for key in ("parent", "child")) and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertFalse(any(running(identities[key]) for key in ("parent", "child")))
            self.assertFalse((tools / "late-child-write").exists())
            self.assertFalse((tools / "late-tool-write").exists())
            self.assertFalse(log.exists(), "capture failure must prevent the later Beads command")
            self.assertIn("--resume", errors)
            state = json.loads((self.target / plan["state_file"]).read_text())
            self.assertEqual(state["status"], "failed")
            self.assertEqual(state["completed_commands"], [])
            self.assertEqual(state["completed_files"], [entry["path"] for entry in plan["files"]])

            self.env["PATH"] = original_path
            resumed = json.loads(self.run_cli("--apply", path, "--yes", "--resume").stdout)
            self.assertEqual(resumed["completed_commands"], ["git-init", "beads-init"])
            self.assertEqual(files, {name: ((self.target / name).read_bytes(), (self.target / name).stat().st_ino)
                                     for name in files})
            self.assertEqual(json.loads((self.target / plan["state_file"]).read_text())["status"], "complete")
        finally:
            (tools / "release").touch()
            if identities is None and (tools / "ready").exists():
                identities = json.loads((tools / "identities.json").read_text())
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGKILL)
            if identities is not None:
                try:
                    os.killpg(identities["group"], signal.SIGKILL)
                except ProcessLookupError:
                    pass
            process.communicate(timeout=5)

    def test_tool_output_overflow_stops_before_exit_and_preserves_resume(self):
        self.assert_tool_capture_failure(overflow=True)

    def test_tool_deadline_kills_resistant_descendants_and_preserves_resume(self):
        self.assert_tool_capture_failure(overflow=False)

    def test_beads_is_opt_in_and_all_tool_effects_are_reviewable(self):
        log = self.br_fixture()
        plan = self.plan("--preset", "first-project", "--beads")
        self.assertFalse(log.exists(), "planning must not execute br")
        self.assertEqual([c["argv"] for c in plan["commands"]], [["git", "init", "--template=", "--initial-branch=main", "."], ["br", "init"]])
        self.assertEqual(plan["commands"][1]["writes"], [".beads/"])
        self.run_cli("--apply", self.save(plan), "--yes")
        self.assertEqual([json.loads(s) for s in log.read_text().splitlines()], [["init"], ["ready", "--json"]])
        self.assertIn("br ready --json", (self.target / "AGENTS.md").read_text())
        self.assertIn("until I approve", (self.target / "FIRST_AGENT_PROMPT.md").read_text())

    def test_resume_completes_failed_tool_without_reinitializing_git_or_overwriting_files(self):
        log = self.br_fixture("before")
        plan = self.plan("--preset", "first-project", "--beads")
        path = self.save(plan)
        failure = self.run_cli("--apply", path, "--yes", ok=False)
        self.assertIn("nothing was removed", failure.stderr)
        state = json.loads((self.target / plan["state_file"]).read_text())
        self.assertEqual(state["completed_commands"], ["git-init"])
        self.assertEqual(state["status"], "failed")
        files = {entry["path"]: (self.target / entry["path"]).stat().st_ino for entry in plan["files"]}
        git_head = (self.target / ".git/HEAD").stat().st_ino
        self.env["BOOTSTRAP_TEST_FAILURE"] = ""
        result = json.loads(self.run_cli("--apply", path, "--yes", "--resume").stdout)
        self.assertEqual(result["status"], "resumed")
        self.assertEqual(result["completed_commands"], ["git-init", "beads-init"])
        self.assertEqual((self.target / ".git/HEAD").stat().st_ino, git_head)
        self.assertEqual(files, {p: (self.target / p).stat().st_ino for p in files})
        self.assertEqual(len(log.read_text().splitlines()), 3)

    def test_resume_recovers_tool_completion_before_checkpoint(self):
        log = self.br_fixture("after")
        path = self.save(self.plan("--with", "git,beads,readme"))
        self.run_cli("--apply", path, "--yes", ok=False)
        self.env["BOOTSTRAP_TEST_FAILURE"] = ""
        self.run_cli("--apply", path, "--yes", "--resume")
        calls = [json.loads(s) for s in log.read_text().splitlines()]
        self.assertEqual(calls.count(["init"]), 1, "do not reinitialize an already-created database")
        self.assertIn(["ready", "--json"], calls)

    def test_short_write_does_not_leave_a_starter_file_that_blocks_resume(self):
        plan = self.plan("--with", "agents,readme")
        path = self.save(plan)
        # Limit only the embedded Python process, after Bash has prepared its
        # larger here-document. The kernel permits the checkpoint and writes
        # a prefix of AGENTS.md before returning EFBIG.
        entry = next(f for f in plan["files"] if f["path"] == "AGENTS.md")
        limit = len(entry["content"].encode()) - 1
        python = self.base / "python3"
        python.write_text(f"""#!{sys.executable}
import os, resource, signal, sys
resource.setrlimit(resource.RLIMIT_FSIZE, ({limit}, {limit}))
signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
os.execv(sys.executable, [sys.executable, *sys.argv[1:]])
""")
        python.chmod(0o755)
        limited = {**self.env, "PATH": str(self.base) + os.pathsep + self.env["PATH"]}
        failed = self.run_cli("--apply", path, "--yes", env=limited, ok=False)
        self.assertIn("File too large", failed.stderr)
        self.assertEqual(json.loads((self.target / plan["state_file"]).read_text())["status"], "failed")
        self.assertFalse((self.target / entry["path"]).exists())
        result = json.loads(self.run_cli("--apply", path, "--yes", "--resume").stdout)
        self.assertEqual(result["status"], "resumed")
        for expected in plan["files"]:
            actual = self.target / expected["path"]
            self.assertEqual(actual.read_bytes(), expected["content"].encode())
            self.assertEqual(actual.stat().st_mode & 0o777, int(expected["mode"], 8))

    def test_resume_checks_all_existing_files_before_creating_missing_ones(self):
        self.br_fixture("before")
        plan = self.plan("--preset", "first-project", "--beads")
        path = self.save(plan)
        self.run_cli("--apply", path, "--yes", ok=False)
        missing = self.target / "README.md"
        missing.rename(self.base / "saved-readme")
        changed = self.target / "src/app.py"
        changed.write_text("user work")
        self.env["BOOTSTRAP_TEST_FAILURE"] = ""
        self.run_cli("--apply", path, "--yes", "--resume", ok=False)
        self.assertFalse(missing.exists())
        self.assertEqual(changed.read_text(), "user work")

    def test_resume_can_finish_missing_files_with_matching_checkpoint(self):
        self.br_fixture("before")
        path = self.save(self.plan("--preset", "first-project", "--beads"))
        self.run_cli("--apply", path, "--yes", ok=False)
        missing = self.target / "src/app.py"
        expected = missing.read_bytes()
        missing.rename(self.base / "saved-app")
        self.env["BOOTSTRAP_TEST_FAILURE"] = ""
        self.run_cli("--apply", path, "--yes", "--resume")
        self.assertEqual(missing.read_bytes(), expected)

    def test_completed_resume_does_not_repeat_tool_commands(self):
        log = self.br_fixture()
        path = self.save(self.plan("--with", "git,beads,readme"))
        self.run_cli("--apply", path, "--yes")
        before = log.read_bytes()
        self.run_cli("--apply", path, "--yes", "--resume")
        self.assertEqual(log.read_bytes(), before)

    def test_resume_rejects_foreign_or_forged_checkpoint(self):
        path = self.save(self.plan("--with", "readme"))
        self.run_cli("--apply", path, "--yes")
        checkpoint = self.target / ".acfs/bootstrap-state.json"
        original = json.loads(checkpoint.read_text())
        for change in ({"plan_id": "wrong"}, {"completed_commands": ["unreviewed-command"]}, {"directory_identity": {"device": 0, "inode": 0}}):
            checkpoint.write_text(json.dumps({**original, **change}))
            self.run_cli("--apply", path, "--yes", "--resume", ok=False)
        self.assertEqual((self.target / "README.md").read_text().splitlines()[0], "# demo")

    def test_resume_rejects_symlinked_sources_and_tool_metadata(self):
        self.br_fixture("before")
        path = self.save(self.plan("--preset", "first-project", "--beads"))
        self.run_cli("--apply", path, "--yes", ok=False)
        source = self.target / "src"
        moved = self.base / "moved-src"
        source.rename(moved)
        source.symlink_to(moved, target_is_directory=True)
        self.run_cli("--apply", path, "--yes", "--resume", ok=False)
        source.unlink()
        moved.rename(source)
        config = self.target / ".git/config"
        config.rename(self.base / "saved-config")
        config.symlink_to(self.base / "saved-config")
        self.run_cli("--apply", path, "--yes", "--resume", ok=False)

    def test_beads_requires_an_explicit_git_selection(self):
        self.run_cli("--plan", "demo", self.target, "--with", "readme", "--beads", ok=False)
        self.assertFalse(self.target.exists())

    def test_resume_without_checkpoint_does_not_claim_an_existing_project(self):
        self.target.mkdir()
        path = self.save(self.plan("--with", "readme"))
        (self.target / "important.txt").write_text("existing work")
        self.run_cli("--apply", path, "--yes", "--resume", ok=False)
        self.assertEqual(sorted(p.name for p in self.target.iterdir()), ["important.txt"])


class ToolCaptureTests(unittest.TestCase):
    """Exercise the shipped capture function with real pipe-producing children."""

    def setUp(self):
        source = SCRIPT.read_text().split("<<'ACFS_BOOTSTRAP_PY'\n", 1)[1].split("\nACFS_BOOTSTRAP_PY\n", 1)[0]
        # Load the CLI's definitions without its entrypoint or signal handlers.
        # This also checks the actual imports used by the standalone program.
        definitions = source.rsplit("\nfor cancellation_signal in CANCELLATION_SIGNALS:", 1)[0]
        self.runtime = {"__name__": "newproj_capture_test"}
        exec(compile(definitions, str(SCRIPT), "exec"), self.runtime)

    def capture(self, program, **options):
        return self.runtime["capture_tool"](sys.executable, ["-I", "-c", program],
                                            os.environ.copy(), **options)

    def test_exact_response_limit_preserves_binary_output_and_exit_status(self):
        # Large private stderr must never be retained or block stdout; its size
        # is not part of the public-response limit because it goes to /dev/null.
        program = """import os, sys
sys.stderr.buffer.write(b'PRIVATE_TOOL_DIAGNOSTIC' * 100000)
sys.stdout.buffer.write(bytes(range(256)) * 4096)
sys.exit(17)
"""
        status, output = self.capture(program, check=False)
        self.assertEqual(status, 17)
        self.assertEqual(output, bytes(range(256)) * 4096)
        with self.assertRaisesRegex(ValueError, r"failed \(exit 17\)"):
            self.capture(program)

    def test_response_limit_is_enforced_even_when_exit_status_is_unchecked(self):
        with self.assertRaisesRegex(ValueError, "response exceeds 1 MiB"):
            self.capture("import sys; sys.stdout.buffer.write(b'x' * (1024 * 1024 + 1))", check=False)

    def test_failed_exit_kills_descendants_even_when_they_close_captured_pipes(self):
        base = Path(tempfile.mkdtemp(prefix="acfs-newproj-exit-failure-"))
        child = f"""import pathlib, signal, time
base = pathlib.Path({str(base)!r})
signal.signal(signal.SIGTERM, signal.SIG_IGN)
(base / 'ready').touch()
deadline = time.monotonic() + 10
while not (base / 'release').exists():
    if time.monotonic() >= deadline:
        raise SystemExit(97)
    time.sleep(0.01)
(base / 'late-write').write_text('mutation after failed command')
"""
        parent = f"""import json, os, pathlib, subprocess, sys, time
base = pathlib.Path({str(base)!r})
child = subprocess.Popen([sys.executable, '-I', '-c', {child!r}],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
(base / 'identities.json').write_text(json.dumps({{'child': child.pid, 'group': os.getpgrp()}}))
deadline = time.monotonic() + 5
while not (base / 'ready').exists():
    if time.monotonic() >= deadline:
        raise SystemExit(98)
    time.sleep(0.01)
raise SystemExit(17)
"""
        identities = None
        try:
            with self.assertRaisesRegex(ValueError, r"failed \(exit 17\)"):
                self.capture(parent)
            identities = json.loads((base / "identities.json").read_text())
            (base / "release").touch()

            def running():
                result = subprocess.run(["ps", "-o", "stat=", "-p", str(identities["child"])],
                                        capture_output=True, text=True, timeout=2)
                status = result.stdout.strip()
                return bool(status) and not status.startswith("Z")

            deadline = time.monotonic() + 3
            while running() and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertFalse(running(), "descendant survived its failed leader")
            self.assertFalse((base / "late-write").exists(), "descendant mutated the partial project after failure")
        finally:
            (base / "release").touch()
            if identities is None and (base / "identities.json").exists():
                identities = json.loads((base / "identities.json").read_text())
            if identities is not None:
                try:
                    os.killpg(identities["group"], signal.SIGKILL)
                except ProcessLookupError:
                    pass

    def test_input_and_output_are_pumped_concurrently_without_losing_bytes(self):
        data = bytes(range(256)) * 8192
        status, output = self.capture("""import hashlib, sys
sys.stdout.buffer.write(b'x' * (512 * 1024))
sys.stdout.buffer.flush()
data = sys.stdin.buffer.read()
sys.stdout.buffer.write(hashlib.sha256(data).hexdigest().encode())
""", data=data)
        self.assertEqual(status, 0)
        self.assertEqual(output, b"x" * (512 * 1024) + hashlib.sha256(data).hexdigest().encode())

    def test_empty_or_early_closed_stdin_does_not_replace_the_tool_result(self):
        for data in (None, b"", b"input" * 100000):
            with self.subTest(input_size=None if data is None else len(data)):
                status, output = self.capture("import os; os.close(0); print('ready')", data=data)
                self.assertEqual((status, output), (0, b"ready\n"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
