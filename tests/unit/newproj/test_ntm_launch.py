#!/usr/bin/env python3
"""Exercise the real Bash success screen with fixture NTM/provider executables.

No agents, tmux server, network, or login flows are started. Fixtures are retained
in a named temporary directory to make failures inspectable.
"""
import json
import os
from pathlib import Path
import pwd
import re
import runpy
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

REPO = Path(__file__).resolve().parents[3]
SCREEN = REPO / "scripts/lib/newproj_screens/screen_success.sh"
POLICY = REPO / "scripts/lib/ntm_policy.py"
BASH = shutil.which("bash")
JQ = shutil.which("jq")
GIT = shutil.which("git")
TIMEOUT = shutil.which("timeout") or shutil.which("gtimeout")
SLEEP = shutil.which("sleep")
CAT = shutil.which("cat")
DIRNAME = shutil.which("dirname")

PROVIDERS = (
    ("claude", "agents.claude", "cc"),
    ("codex", "agents.codex", "cod"),
    ("agy-locked", "agents.antigravity", "agy"),
    ("opencode", "agents.opencode", "oc"),
    ("omp", "agents.omp", "omp"),
    ("grok", "agents.grok", "grok"),
    ("gemini", "agents.gemini", "gmi"),
    ("pi", "stack.pi_agent_rust", "pi"),
)

PROJECT_SELECTORS = (
    "GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE",
    "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_NAMESPACE",
    "GIT_IMPLICIT_WORK_TREE", "GIT_GRAFT_FILE", "GIT_REPLACE_REF_BASE", "GIT_PREFIX",
    "GIT_SHALLOW_FILE", "GIT_SUPER_PREFIX", "GIT_INTERNAL_SUPER_PREFIX",
    "GIT_CEILING_DIRECTORIES", "GIT_DISCOVERY_ACROSS_FILESYSTEM",
    "GIT_CONFIG", "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_COUNT",
    "GIT_CONFIG_KEY_0", "GIT_CONFIG_VALUE_0", "GIT_CONFIG_KEY_19", "GIT_CONFIG_VALUE_19",
    "BEADS_DB", "BD_DB", "BD_DATABASE", "BEADS_JSONL", "BEADS_CACHE_DIR",
)

NTM = r'''
import json, os, subprocess, sys
from pathlib import Path
args = sys.argv[1:]
if os.environ.get("LAUNCH_CONTEXT_LOG"):
    with open(os.environ["LAUNCH_CONTEXT_LOG"], "a") as log:
        log.write(json.dumps({"binary": sys.argv[0], "argv": args,
            "account": {key: os.environ.get(key) for key in
                ("HOME", "USER", "LOGNAME", "TARGET_HOME", "TARGET_USER", "ACFS_HOME", "ACFS_STATE_FILE", "ACFS_BIN_DIR")}}) + "\n")
provider_types = {"cc": "claude", "cod": "codex", "agy": "antigravity", "oc": "oc",
                  "omp": "omp", "grok": "grok", "gmi": "gemini", "pi": "pi"}
if args == ["--version"]:
    print("ntm fixture 1.0")
    sys.exit(0)
if args[-2:] == ["config", "validate"]:
    import runpy
    mode = os.environ.get("POLICY_VALIDATE_MODE", "ok")
    if mode == "hang":
        import signal, time
        if os.fork() == 0:
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
        time.sleep(8)
        sys.exit(0)
    if mode == "invalid":
        print("invalid validation response")
        sys.exit(0)
    path = Path(args[args.index("--config") + 1])
    if os.environ.get("VALIDATION_CALLS"):
        with open(os.environ["VALIDATION_CALLS"], "a") as log:
            log.write(json.dumps({"path": str(path), "cwd": os.getcwd(), "home": os.environ.get("HOME")}) + "\n")
    parser = runpy.run_path(os.environ["POLICY_HELPER"])["toml_parser"]()
    valid = mode not in ("false", "exit")
    try:
        if path.exists():
            parser.loads(path.read_text())
    except (ValueError, OSError):
        valid = False
    print(json.dumps({"valid": valid} if mode == "legacy" else {"success": valid, "valid": valid}))
    sys.exit(2 if mode == "exit" else 0)
if args == ["--help"]:
    help_calls = Path(os.environ["HELP_CALLS"])
    number = int(help_calls.read_text()) + 1 if help_calls.exists() else 1
    help_calls.write_text(str(number))
    if os.environ.get("NTM_HELP_FAIL"):
        print("cannot inspect installed NTM", file=sys.stderr)
        sys.exit(2)
    if os.environ.get("NTM_HELP_HANG"):
        import signal, time
        deadline = time.monotonic() + 8
        if os.fork() == 0:
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
        elif os.environ["NTM_HELP_HANG"] == "orphan":
            sys.exit(0)
        while time.monotonic() < deadline:
            time.sleep(0.1)
        help_calls.with_suffix(".late").write_text("descendant survived")
        sys.exit(0)
    flags = {"robot-spawn", "spawn-dir", "spawn-safety", "robot-format", "spawn-assign-work"}
    flags.update("spawn-" + provider for provider in provider_types)
    missing = set(os.environ.get("NTM_MISSING_FLAGS", "").split(","))
    if number > int(os.environ.get("NTM_HIDE_AFTER", "999")):
        missing.update(os.environ.get("NTM_HIDE_LATE_FLAGS", "").split(","))
    if number == 3 and os.environ.get("NTM_CHANGE_WORK_CONTEXT"):
        if os.environ["NTM_CHANGE_WORK_CONTEXT"] == "selection":
            checkpoint = Path(os.environ["ACFS_STATE_FILE"])
            state = json.loads(checkpoint.read_text())
            state["module_selection"]["selected_modules"] = [
                module for module in state["module_selection"]["selected_modules"]
                if module not in ("stack.beads_rust", "stack.beads_viewer")]
            checkpoint.write_text(json.dumps(state))
        else:
            beads = Path(os.environ["PROJECT"]) / ".beads"
            saved = beads.with_name(".beads.saved")
            beads.rename(saved)
            beads.symlink_to(saved, target_is_directory=True)
    print("Flags:\n" + "\n".join("      --" + flag + " string" for flag in sorted(flags - missing)))
    print(os.environ.get("NTM_HELP_DECOYS", ""))
    sys.exit(0)
with open(os.environ["CALLS"], "a") as log:
    log.write(json.dumps({"argv": args, "cwd": os.getcwd()}) + "\n")
if os.environ.get("SCOPE_LOG"):
    with open(os.environ["SCOPE_LOG"], "a") as log:
        log.write(json.dumps({key: os.environ.get(key) for key in ("BEADS_DIR", "BEADS_DB", "BD_DB", "BD_DATABASE", "BEADS_JSONL")}) + "\n")
if os.environ.get("PROBE_GIT_HANDOFF"):
    git = os.environ["REAL_GIT"]
    subprocess.run([git, "config", "--local", "newproj.handoff", args[0]], check=True, timeout=5)
    repository = subprocess.check_output([git, "rev-parse", "--show-toplevel"], text=True, timeout=5).strip()
    with open(os.environ["GIT_CALLS"], "a") as log:
        log.write(json.dumps({"argv": args, "repository": repository,
                             "scope": {key: os.environ.get(key) for key in
                                       os.environ["PROJECT_SELECTORS"].split(":")}}) + "\n")
if args and args[0] == "attach":
    print("ATTACHED")
    sys.exit(0)
mode = os.environ.get("FAKE_NTM_MODE", "ok")
if mode == "exit":
    print("existing session or launch failure", file=sys.stderr)
    sys.exit(2)
if mode == "invalid":
    print("not JSON")
    sys.exit(0)
values = dict(arg[2:].split("=", 1) for arg in args if "=" in arg)
# NTM includes the operator's shell in agents unless --spawn-no-user is set.
agents = [{"type": "user", "ready": True}] + [
    {"type": kind} for flag, kind in provider_types.items()
    for _ in range(int(values.get("spawn-" + flag, "0")))]
response = {
    "success": True, "session": values["robot-spawn"],
    "working_dir": values["spawn-dir"], "agents": agents
}
if mode == "false": response["success"] = False
if mode == "string_success": response["success"] = "true"
if mode == "wrong_session": response["session"] = "another-project"
if mode == "wrong_dir": response["working_dir"] = "/another-project"
if mode == "partial": response["agents"].pop()
if mode == "error": response["error"] = "provider failed"
if mode == "dry_run": response["dry_run"] = True
if mode == "agent_error": response["agents"][1]["error"] = "agent failed"
if mode == "wrong_provider": response["agents"][1]["type"] = "unexpected"
if mode == "missing_provider": del response["agents"][1]["type"]
if mode == "wrong_mix": response["agents"][1]["type"] = response["agents"][-1]["type"]
if mode == "missing_user": response["agents"] = response["agents"][1:]
if mode == "duplicate_user": response["agents"].append({"type": "user"})
if mode == "user_error": response["agents"][0]["error"] = "shell failed"
if mode == "multiple": print(json.dumps({"success": False}))
if "--spawn-assign-work" in args:
    assignment = os.environ.get("ASSIGN_MODE", "ok")
    response["assignments"] = [{"claimed": True, "prompt_sent": True}]
    if assignment == "none": response["assignments"] = []
    if assignment == "partial": response["assignments"].append({"claimed": True, "prompt_sent": False})
    if assignment == "invalid": response["assignments"] = [{"claimed": "true", "prompt_sent": True}]
    if assignment == "null": response["assignments"] = None
    if assignment == "missing": del response["assignments"]
print(json.dumps(response))
'''

BR = r'''
import json, os, sys
from pathlib import Path
args = sys.argv[1:]
with open(os.environ["BR_CALLS"], "a") as log:
    log.write(json.dumps({"argv": args, "cwd": os.getcwd()}) + "\n")
if os.environ.get("SCOPE_LOG"):
    with open(os.environ["SCOPE_LOG"], "a") as log:
        log.write(json.dumps({key: os.environ.get(key) for key in ("BEADS_DIR", "BEADS_DB", "BD_DB", "BD_DATABASE", "BEADS_JSONL")}) + "\n")
queue = Path(os.environ["BR_QUEUE"])
mode = os.environ.get("BR_MODE", "ok")
if args == ["ready", "--json"]:
    if mode == "read_error": sys.exit(2)
    print(queue.read_text())
elif args and args[0] == "create":
    if mode == "create_error": sys.exit(2)
    title = next(arg.split("=", 1)[1] for arg in args if arg.startswith("--title="))
    queue.write_text(json.dumps([{"id": "bd-first", "title": title}]))
    print("invalid id" if mode == "create_invalid" else "bd-first")
else:
    sys.exit(95)
'''

PRELUDE = r'''
set -euo pipefail
source "$SCREEN"
state_get() {
    case "$1" in
        project_name) printf '%s\n' "$PROJECT_NAME" ;;
        project_dir) printf '%s\n' "$PROJECT" ;;
        *) printf 'false\n' ;;
    esac
}
tui_cleanup() { printf 'cleanup\n' >> "$EVENTS"; }
finalize_logging() { printf 'finalize\n' >> "$EVENTS"; }
log_input() { :; }
render_success_screen() { :; }
TUI_WARNING='' TUI_PRIMARY='' TUI_NC=''
'''

@unittest.skipUnless(BASH and JQ and TIMEOUT and SLEEP and CAT, "Bash, jq, timeout, sleep and cat are required")
class LaunchTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="acfs-ntm-launch-"))
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.project = self.root / "project spaces ' $(literal); [brackets]"
        self.project.mkdir()
        self.home = self.root / "home"
        self.acfs = self.home / ".acfs"
        self.acfs.mkdir(parents=True)
        self.calls = self.root / "calls.jsonl"
        self.help_calls = self.root / "help-calls"
        self.events = self.root / "events"
        self.executable("ntm", "#!" + sys.executable + "\n" + NTM)
        self.executable("tmux", "#!" + BASH + "\nexit 0\n")
        self.bin.joinpath("jq").symlink_to(JQ)
        self.bin.joinpath("timeout").symlink_to(TIMEOUT)
        self.bin.joinpath("sleep").symlink_to(SLEEP)
        self.bin.joinpath("cat").symlink_to(CAT)
        # state.sh finds its folder with it, and Bash 5.3 refuses the cd "" that follows without it.
        self.bin.joinpath("dirname").symlink_to(DIRNAME)
        for agent in ("claude", "codex", "agy", "agy-locked"):
            self.executable(agent, "#!" + BASH + "\nprintf 'UNEXPECTED PROVIDER EXECUTION' >&2\nexit 91\n")
        self.env = {
            **os.environ, "PATH": str(self.bin), "SCREEN": str(SCREEN),
            "PROJECT": str(self.project), "PROJECT_NAME": "my-app",
            "CALLS": str(self.calls), "EVENTS": str(self.events), "HELP_CALLS": str(self.help_calls),
            "FAKE_NTM_MODE": "ok", "LC_ALL": "C",
            "HOME": str(self.home), "TARGET_HOME": str(self.home), "ACFS_HOME": str(self.acfs),
            "POLICY_HELPER": str(POLICY),
            "PROJECT_SELECTORS": ":".join(PROJECT_SELECTORS),
        }
        for key in ("TARGET_USER", "ACFS_STATE_FILE", "NTM_CONFIG", "XDG_CONFIG_HOME"):
            self.env.pop(key, None)

    def select_modules(self, modules):
        state = {
            "target_home": str(self.home), "target_user": pwd.getpwuid(os.getuid()).pw_name,
            "mode": "vibe", "bin_dir": str(self.bin),
            "module_selection": {"schema_version": 1, "selected_modules": modules},
        }
        self.acfs.joinpath("state.json").write_text(json.dumps(state))

    def record_provider(self, agent):
        self.executable(agent, "#!" + sys.executable + r'''
import json, os, subprocess, sys
repository = None
if os.environ.get("PROBE_GIT_HANDOFF"):
    git = os.environ["REAL_GIT"]
    subprocess.run([git, "config", "--local", "newproj.handoff", "provider"], check=True, timeout=5)
    repository = subprocess.check_output([git, "rev-parse", "--show-toplevel"], text=True, timeout=5).strip()
with open(os.environ["EVENTS"], "a") as log:
    log.write(json.dumps({"agent": os.path.basename(sys.argv[0]), "argv": sys.argv[1:],
                         "cwd": os.getcwd(), "repository": repository,
                         "scope": {key: os.environ.get(key) for key in
                         ["BEADS_DIR", *os.environ["PROJECT_SELECTORS"].split(":")]}}) + "\n")
''')

    def git_handoff_environment(self):
        if not GIT:
            self.skipTest("Git is required for repository handoff tests")
        self.other_project = self.root / "other project"
        self.other_project.mkdir()
        for directory in (self.project, self.other_project):
            subprocess.run([GIT, "init", "-q", "-b", "main", str(directory)],
                           check=True, capture_output=True, timeout=5)
        self.other_config = self.other_project / ".git/config"
        self.other_config_before = self.other_config.read_bytes()
        self.git_calls = self.root / "git-calls.jsonl"
        return {
            "PROBE_GIT_HANDOFF": "1", "REAL_GIT": GIT, "GIT_CALLS": str(self.git_calls),
            "GIT_DIR": str(self.other_project / ".git"),
            "GIT_WORK_TREE": str(self.other_project),
            "GIT_COMMON_DIR": str(self.other_project / ".git"),
            "GIT_INDEX_FILE": str(self.other_project / ".git/index"),
            "GIT_OBJECT_DIRECTORY": str(self.other_project / ".git/objects"),
            "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "core.worktree",
            "GIT_CONFIG_VALUE_0": str(self.other_project),
            "GIT_CONFIG_KEY_19": "core.worktree", "GIT_CONFIG_VALUE_19": str(self.other_project),
            "BEADS_CACHE_DIR": str(self.other_project / ".cache"),
            "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_SYSTEM": os.devnull,
        }

    def enable_work(self, ready=None):
        self.project.joinpath(".beads").mkdir()
        self.queue = self.root / "queue.json"
        self.queue.write_text(json.dumps(ready if ready is not None else [{"id": "bd-ready", "title": "Implement the feature"}]))
        self.br_calls = self.root / "br-calls.jsonl"
        self.env.update(BR_CALLS=str(self.br_calls), BR_QUEUE=str(self.queue), BR_MODE="ok", ASSIGN_MODE="ok")
        self.executable("br", "#!" + sys.executable + "\n" + BR)
        self.executable("bv", "#!" + BASH + "\nexit 0\n")

    def bead_invocations(self):
        return [json.loads(line) for line in self.br_calls.read_text().splitlines()] if self.br_calls.exists() else []

    def executable(self, name, text):
        path = self.bin / name
        path.write_text(text)
        path.chmod(0o755)

    def run_bash(self, body, data="", **env):
        return subprocess.run(
            [BASH, "-c", PRELUDE + body], input=data, text=True,
            capture_output=True, env={**self.env, **env}, cwd=self.root,
            timeout=10, check=False,
        )

    def invocations(self):
        return [json.loads(line) for line in self.calls.read_text().splitlines()] if self.calls.exists() else []

    def start(self, **env):
        return self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false 1 1 1 0 0 0 0 0', **env)

    def test_exact_workspace_and_explicit_counts(self):
        result = self.start()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "acfs-my-app\n")
        self.assertEqual(self.invocations(), [{
            "cwd": str(self.project),
            "argv": ["--robot-spawn=acfs-my-app", "--spawn-dir=" + str(self.project),
                     "--spawn-safety", "--robot-format=json", "--spawn-cc=1", "--spawn-cod=1", "--spawn-agy=1"],
        }])
        self.assertFalse(self.events.exists())

    def test_failure_preserves_diagnostic_and_never_retries(self):
        result = self.start(FAKE_NTM_MODE="exit")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("existing session or launch failure", result.stderr)
        self.assertEqual(len(self.invocations()), 1)
        self.assertFalse(self.events.exists())

    def test_unconfirmed_or_partial_receipts_never_authorize_attach(self):
        for mode in ("invalid", "false", "string_success", "wrong_session", "wrong_dir", "partial", "error", "dry_run", "agent_error", "multiple", "wrong_provider", "missing_provider", "wrong_mix"):
            with self.subTest(mode=mode):
                result = self.run_bash('open_in_ntm', "\n\n\n\nyes\n", FAKE_NTM_MODE=mode)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("ATTACHED", result.stdout)
                self.assertFalse(self.events.exists())
        self.assertTrue(all(call["argv"][0].startswith("--robot-spawn=") for call in self.invocations()))

    def test_invalid_mix_never_executes_ntm(self):
        for mix in ("0 0 0", "4 4 4", "5 0 0", "-1 1 0", "08 1 0", "x 1 0", "1 1.0 0"):
            with self.subTest(mix=mix):
                result = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false ' + mix + ' 0 0 0 0 0')
                self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.invocations(), [])

    def test_arithmetic_injection_is_data(self):
        result = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false "$BAD_COUNT" 1 0 0 0 0 0 0', BAD_COUNT='1+$(touch injected)')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.invocations(), [])
        self.assertFalse((self.root / "injected").exists())

    def test_session_validation_precedes_execution(self):
        for name in ("", "-option", "bad.name", "bad:name", "a" * 65, "a\nline", "$(touch injected)"):
            with self.subTest(name=name):
                result = self.run_bash('newproj_start_ntm "$PROJECT" "$NAME" false 1 1 0 0 0 0 0 0', NAME=name)
                self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.invocations(), [])

    def test_missing_provider_refuses_before_spawn(self):
        self.bin.joinpath("codex").rename(self.bin / "codex.disabled")
        result = self.start()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.invocations(), [])

    def test_each_infrastructure_dependency_is_required(self):
        for tool in ("ntm", "tmux", "jq"):
            with self.subTest(tool=tool):
                path = self.bin / tool
                saved = self.bin / (tool + ".saved")
                path.rename(saved)
                try:
                    result = self.start()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("Missing " + tool, result.stderr)
                finally:
                    saved.rename(path)
        self.assertEqual(self.invocations(), [])

    def test_missing_or_unsafe_project_refuses(self):
        for project in ("/", "relative", str(self.root / "missing"), str(self.project) + "\n"):
            with self.subTest(project=project):
                result = self.start(PROJECT=project)
                self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.invocations(), [])

    def test_canonical_project_ignores_cdpath(self):
        alias = self.root / "alias"
        alias.symlink_to(self.project, target_is_directory=True)
        result = self.run_bash('newproj_ntm_project', PROJECT=str(alias), CDPATH=str(self.root))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, str(self.project) + "\n")

    def test_spawn_leaves_caller_directory_and_streams_intact(self):
        result = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false 1 1 0 0 0 0 0 0; pwd; echo diagnostic >&2')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(result.stdout.endswith(str(self.root) + "\n"))
        self.assertIn("diagnostic", result.stderr)

    def test_default_mix_needs_explicit_yes(self):
        for answer in ("", "y", "no"):
            with self.subTest(answer=answer):
                result = self.run_bash('open_in_ntm', "\n\n\n\n" + answer + "\n")
                self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.invocations(), [])

    def test_eof_during_each_prompt_never_launches(self):
        for input_data in ("", "\n", "\n\n", "\n\n\n", "\n\n\n\n"):
            with self.subTest(input_data=input_data):
                result = self.run_bash('open_in_ntm', input_data)
                self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.invocations(), [])

    def test_confirmed_workspace_attaches_after_cleanup(self):
        result = self.run_bash('open_in_ntm', "\n\n\n\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("ATTACHED", result.stdout)
        self.assertEqual(self.events.read_text(), "cleanup\nfinalize\n")
        self.assertEqual(self.invocations()[-1], {"argv": ["attach", "acfs-my-app"], "cwd": str(self.project)})

    def test_single_provider_defaults_to_two_agents(self):
        for agent in ("codex", "agy", "agy-locked"):
            self.bin.joinpath(agent).rename(self.bin / (agent + ".disabled"))
        result = self.run_bash('open_in_ntm', "\n\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        args = self.invocations()[0]["argv"]
        self.assertIn("--spawn-cc=2", args)
        self.assertFalse(any(arg.startswith(("--spawn-cod=", "--spawn-agy=")) for arg in args))

    def test_scoped_defaults_ignore_other_installed_providers(self):
        self.select_modules(["agents.codex", "stack.ntm"])
        result = self.run_bash('open_in_ntm', "\n\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        args = self.invocations()[0]["argv"]
        self.assertIn("--spawn-cod=2", args)
        self.assertFalse(any(arg.startswith(("--spawn-cc=", "--spawn-agy=")) for arg in args))

    def test_system_only_checkpoint_controls_direct_agents_and_guided_workspace(self):
        self.select_modules(["agents.codex", "stack.ntm"])
        system = self.root / "system checkpoint.json"
        (self.acfs / "state.json").rename(system)
        self.env["ACFS_SYSTEM_STATE_FILE"] = str(system)
        excluded = self.run_bash("open_in_agent claude")
        self.assertNotEqual(excluded.returncode, 0)
        self.assertIn("not selected", excluded.stderr)
        self.assertFalse(self.events.exists())
        result = self.run_bash("open_in_ntm", "\n\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        argv = self.invocations()[0]["argv"]
        self.assertIn("--spawn-cod=2", argv)
        self.assertFalse(any(arg.startswith(("--spawn-cc=", "--spawn-agy=")) for arg in argv))
        self.assertFalse((self.acfs / "state.json").exists())
        _, configuration, functions = self.policy_config()
        binding = functions["existing_managed"](configuration["agents"]["codex"])
        self.assertEqual(binding["state"], str(system))
        self.select_modules(["agents.claude", "stack.ntm"])
        delayed = self.execute_binding(binding, "--version", ACFS_STATE_FILE=str(system))
        self.assertNotEqual(delayed.returncode, 0)
        self.assertIn("checkpoint changed", delayed.stderr)

    def test_each_selected_provider_can_start_its_own_workspace(self):
        for binary, module, flag in PROVIDERS:
            with self.subTest(provider=binary):
                self.record_provider(binary)
                self.select_modules([module, "stack.ntm"])
                result = self.run_bash('open_in_ntm', "\n\nyes\n")
                self.assertEqual(result.returncode, 0, result.stderr)
                spawn, attach = self.invocations()[-2:]
                expected = ["--robot-spawn=acfs-my-app", "--spawn-dir=" + str(self.project),
                            "--spawn-safety", "--robot-format=json", "--spawn-" + flag + "=2"]
                self.assertEqual(spawn, {"argv": expected, "cwd": str(self.project)})
                self.assertEqual(attach["argv"], ["attach", "acfs-my-app"])
        self.assertEqual(self.events.read_text(), "cleanup\nfinalize\n" * len(PROVIDERS))

    def test_mixed_workspace_honors_all_counts_and_disabled_provider(self):
        for binary, _, _ in PROVIDERS:
            self.record_provider(binary)
        self.select_modules([module for _, module, _ in PROVIDERS] + ["stack.ntm"])
        result = self.run_bash('open_in_ntm', "mixed-team\n1\n0\n1\n2\n1\n1\n1\n1\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.invocations()[0]["argv"], [
            "--robot-spawn=mixed-team", "--spawn-dir=" + str(self.project),
            "--spawn-safety", "--robot-format=json", "--spawn-cc=1", "--spawn-agy=1",
            "--spawn-oc=2", "--spawn-omp=1", "--spawn-grok=1", "--spawn-gmi=1", "--spawn-pi=1",
        ])
        self.assertEqual(self.invocations()[-1]["argv"], ["attach", "mixed-team"])
        self.assertEqual(self.events.read_text(), "cleanup\nfinalize\n")

    def test_new_providers_must_be_selected_and_installed(self):
        for index, (binary, module, _) in enumerate(PROVIDERS[3:], start=3):
            with self.subTest(provider=binary):
                counts = ["0"] * len(PROVIDERS)
                counts[index] = "1"
                command = 'newproj_start_ntm "$PROJECT" acfs-my-app false ' + " ".join(counts)
                self.record_provider(binary)
                self.select_modules(["agents.codex", "stack.ntm"])
                excluded = self.run_bash(command)
                self.assertNotEqual(excluded.returncode, 0)
                self.assertIn("not selected", excluded.stderr)
                self.select_modules([module, "stack.ntm"])
                self.bin.joinpath(binary).rename(self.bin / (binary + ".disabled"))
                missing = self.run_bash(command)
                self.assertNotEqual(missing.returncode, 0)
                self.assertIn("acfs doctor", missing.stderr)
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.events.exists())

    def test_new_provider_counts_are_validated_before_arithmetic_or_execution(self):
        for index in range(3, len(PROVIDERS)):
            for count in ("5", "-1", "08", "1.0", "1+$(touch injected)"):
                with self.subTest(provider=PROVIDERS[index][0], count=count):
                    counts = ["0"] * len(PROVIDERS)
                    counts[index] = '"$BAD_COUNT"'
                    result = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false ' + " ".join(counts),
                                           BAD_COUNT=count)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("0-4 agents", result.stderr)
        too_many = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false 0 0 0 4 4 1 0 0')
        self.assertNotEqual(too_many.returncode, 0)
        self.assertIn("1-8 agents", too_many.stderr)
        self.assertFalse((self.root / "injected").exists())
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.help_calls.exists())

    def test_unsupported_selected_provider_never_creates_a_task_or_workspace(self):
        self.enable_work(ready=[])
        for binary, module, flag in PROVIDERS[3:]:
            with self.subTest(provider=binary):
                self.record_provider(binary)
                self.select_modules([module, "stack.ntm", "stack.beads_rust", "stack.beads_viewer"])
                result = self.run_bash('open_in_ntm true', "\n\nFirst task\nyes\n",
                                       NTM_MISSING_FLAGS="spawn-" + flag)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Update NTM or open it directly", result.stderr)
        self.assertEqual(self.bead_invocations(), [])
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.events.exists())
        self.assertEqual(json.loads(self.queue.read_text()), [])

    def test_old_ntm_can_launch_supported_mix_without_unknown_zero_flags(self):
        self.record_provider("opencode")
        self.select_modules(["agents.opencode", "agents.codex", "stack.ntm"])
        result = self.run_bash('open_in_ntm', "\n\nyes\n",
                               NTM_MISSING_FLAGS="spawn-oc,spawn-omp,spawn-grok,spawn-gmi,spawn-pi")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OpenCode is selected, but this NTM cannot launch it", result.stderr)
        self.assertEqual(self.invocations()[0]["argv"], [
            "--robot-spawn=acfs-my-app", "--spawn-dir=" + str(self.project),
            "--spawn-safety", "--robot-format=json", "--spawn-cod=2",
        ])

    def test_missing_ntm_control_flag_blocks_task_creation(self):
        self.enable_work(ready=[])
        self.select_modules(["agents.codex", "stack.ntm", "stack.beads_rust", "stack.beads_viewer"])
        for flag in ("spawn-safety", "robot-format", "spawn-assign-work"):
            with self.subTest(flag=flag):
                result = self.run_bash('open_in_ntm true', "\n\nFirst task\nyes\n", NTM_MISSING_FLAGS=flag)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("does not support --" + flag, result.stderr)
        self.assertEqual(self.bead_invocations(), [])
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.events.exists())

    def test_unreadable_ntm_capabilities_block_launch(self):
        result = self.run_bash('open_in_ntm', "\n\n\n\nyes\n", NTM_HELP_FAIL="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Cannot inspect NTM launch support", result.stderr)
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.events.exists())

    def test_capability_probe_requires_deadline_tools(self):
        for tool in ("timeout", "sleep", "cat"):
            with self.subTest(tool=tool):
                path = self.bin / tool
                saved = self.bin / (tool + ".disabled")
                path.rename(saved)
                try:
                    result = self.run_bash('open_in_ntm', "\n\n\n\nyes\n")
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("bounded NTM capability check", result.stderr)
                finally:
                    saved.rename(path)
        self.assertFalse(self.help_calls.exists())
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.events.exists())

    @unittest.skipUnless(hasattr(os, "fork"), "process-group timeout requires POSIX")
    def test_capability_deadline_kills_term_resistant_descendant(self):
        started = time.monotonic()
        result = self.run_bash('open_in_ntm', "\n\n\n\nyes\n", NTM_HELP_HANG="1")
        self.assertLess(time.monotonic() - started, 7.5)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Cannot inspect NTM launch support", result.stderr)
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.events.exists())

    @unittest.skipUnless(hasattr(os, "fork"), "process-group timeout requires POSIX")
    def test_capability_deadline_waits_for_orphaned_output(self):
        started = time.monotonic()
        result = self.run_bash('open_in_ntm', "\n\n\n\nyes\n", NTM_HELP_HANG="orphan")
        self.assertLess(time.monotonic() - started, 7.5)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Cannot inspect NTM launch support", result.stderr)
        self.assertFalse(self.help_calls.with_suffix(".late").exists())
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.events.exists())

    def test_relative_path_uses_same_ntm_for_capabilities_spawn_and_attach(self):
        project_bin = self.project / "bin"
        project_bin.mkdir()
        shadow = project_bin / "ntm"
        shadow.write_text("#!" + BASH + '\nprintf "WRONG NTM\\n" >> "$EVENTS"\nexit 91\n')
        shadow.chmod(0o755)
        result = self.run_bash('open_in_ntm', "\n\n\n\nyes\n", PATH="bin")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.invocations()), 2)
        self.assertEqual(self.invocations()[-1]["argv"], ["attach", "acfs-my-app"])
        self.assertEqual(self.events.read_text(), "cleanup\nfinalize\n")

    def test_help_examples_and_similarly_named_flags_do_not_advertise_support(self):
        self.record_provider("opencode")
        self.select_modules(["agents.opencode", "stack.ntm"])
        result = self.run_bash('open_in_ntm', "\n\nyes\n", NTM_MISSING_FLAGS="spawn-oc",
                               NTM_HELP_DECOYS="      --spawn-oc-extra string\nExample: ntm --spawn-oc=2")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("this NTM cannot launch it", result.stderr)
        self.assertEqual(self.invocations(), [])

    def test_capability_is_rechecked_after_consent_before_first_task(self):
        self.enable_work(ready=[])
        self.record_provider("opencode")
        self.select_modules(["agents.opencode", "stack.ntm", "stack.beads_rust", "stack.beads_viewer"])
        result = self.run_bash('open_in_ntm true', "\n\nFirst feature\nyes\n",
                               NTM_HIDE_AFTER="2", NTM_HIDE_LATE_FLAGS="spawn-oc")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("does not support --spawn-oc", result.stderr)
        self.assertEqual(self.bead_invocations(), [{"argv": ["ready", "--json"], "cwd": str(self.project)}])
        self.assertEqual(json.loads(self.queue.read_text()), [])
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.events.exists())

    def test_work_selection_is_rechecked_before_first_task_creation(self):
        self.enable_work(ready=[])
        self.select_modules(["agents.codex", "stack.ntm", "stack.beads_rust", "stack.beads_viewer"])
        result = self.run_bash('open_in_ntm true', "\n\nFirst feature\nyes\n", NTM_CHANGE_WORK_CONTEXT="selection")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("not selected", result.stderr)
        self.assertEqual(self.bead_invocations(), [{"argv": ["ready", "--json"], "cwd": str(self.project)}])
        self.assertEqual(json.loads(self.queue.read_text()), [])
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.events.exists())

    def test_beads_directory_is_rechecked_before_first_task_creation(self):
        self.enable_work(ready=[])
        self.select_modules(["agents.codex", "stack.ntm", "stack.beads_rust", "stack.beads_viewer"])
        result = self.run_bash('open_in_ntm true', "\n\nFirst feature\nyes\n", NTM_CHANGE_WORK_CONTEXT="symlink")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("own initialized .beads directory", result.stderr)
        self.assertEqual(self.bead_invocations(), [{"argv": ["ready", "--json"], "cwd": str(self.project)}])
        self.assertEqual(json.loads(self.queue.read_text()), [])
        self.assertEqual(self.invocations(), [])
        self.assertFalse(self.events.exists())

    def test_matching_total_with_wrong_provider_mix_never_authorizes_attach(self):
        self.record_provider("opencode")
        self.select_modules(["agents.codex", "agents.opencode", "stack.ntm"])
        result = self.run_bash('open_in_ntm', "\n1\n2\nyes\n", FAKE_NTM_MODE="wrong_mix")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("did not confirm the requested workspace", result.stderr)
        self.assertEqual(len(self.invocations()), 1)
        self.assertFalse(self.events.exists())

    def test_ntm_receipt_requires_exactly_one_user_pane_without_errors(self):
        for mode in ("missing_user", "duplicate_user", "user_error"):
            with self.subTest(mode=mode):
                result = self.start(FAKE_NTM_MODE=mode)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("did not confirm the requested workspace", result.stderr)
        self.assertFalse(self.events.exists())

    def test_new_provider_workspace_keeps_canonical_task_handoff(self):
        self.enable_work()
        for binary in ("opencode", "pi"):
            self.record_provider(binary)
        self.select_modules(["agents.opencode", "stack.pi_agent_rust", "stack.ntm",
                             "stack.beads_rust", "stack.beads_viewer"])
        result = self.run_bash('open_in_ntm true', "\n\n\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.invocations()[0]["argv"], [
            "--robot-spawn=acfs-my-app", "--spawn-dir=" + str(self.project),
            "--spawn-safety", "--robot-format=json", "--spawn-oc=1", "--spawn-pi=1", "--spawn-assign-work",
        ])
        self.assertIn("NTM confirmed 1 delivered task", result.stderr)
        self.assertEqual(self.events.read_text(), "cleanup\nfinalize\n")

    def test_scoped_ntm_validation_refuses_excluded_provider_or_coordinator(self):
        for modules in (["agents.codex", "stack.ntm"], ["agents.claude", "agents.codex"]):
            with self.subTest(modules=modules):
                self.select_modules(modules)
                result = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false 1 1 0 0 0 0 0 0')
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("not selected", result.stderr)
                self.assertEqual(self.invocations(), [])

    def test_single_selected_agent_launches_without_ntm(self):
        for name in ("ntm", "tmux", "jq"):
            self.bin.joinpath(name).rename(self.bin / (name + ".disabled"))
        overrides = {key: "/other-project/" + key for key in
                     ("BEADS_DIR", "BEADS_DB", "BD_DB", "BD_DATABASE", "BEADS_JSONL")}
        for agent, module in (("codex", "agents.codex"), ("agy", "agents.antigravity"),
                              ("opencode", "agents.opencode"), ("omp", "agents.omp"),
                              ("grok", "agents.grok"), ("gemini", "agents.gemini"),
                              ("pi", "stack.pi_agent_rust")):
            with self.subTest(agent=agent):
                self.select_modules([module])
                launcher = "agy-locked" if agent == "agy" else agent
                self.record_provider(launcher)
                result = self.run_bash('handle_success_input', "a", **overrides)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertTrue(self.events.exists(), "the selected agent was never launched")
                receipt = json.loads(self.events.read_text().splitlines()[-1])
                self.assertEqual(receipt["agent"], launcher)
                self.assertEqual(receipt["argv"], [])
                self.assertEqual(receipt["cwd"], str(self.project))
                self.assertTrue(all(value is None for value in receipt["scope"].values()))
                self.assertEqual(self.invocations(), [])

    def test_antigravity_never_falls_back_to_unlocked_provider(self):
        self.select_modules(["agents.antigravity"])
        self.bin.joinpath("agy-locked").rename(self.bin / "agy-locked.disabled")
        result = self.run_bash('open_in_agent agy')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("acfs doctor", result.stderr)
        self.assertFalse(self.events.exists())
        self.record_provider("agy-locked")
        result = self.run_bash('open_in_agent agy')
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads(self.events.read_text().splitlines()[-1])
        self.assertEqual(receipt["agent"], "agy-locked")
        self.assertEqual(receipt["argv"], [])

    def test_ntm_accepts_antigravity_with_only_its_policy_launcher(self):
        self.select_modules(["agents.antigravity", "stack.ntm"])
        self.record_provider("agy-locked")
        self.bin.joinpath("agy").rename(self.bin / "agy.disabled")
        result = self.run_bash('open_in_ntm', "\n\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--spawn-agy=2", self.invocations()[0]["argv"])
        self.assertEqual(self.events.read_text(), "cleanup\nfinalize\n")

    def test_ntm_requires_the_antigravity_policy_launcher(self):
        self.select_modules(["agents.antigravity", "stack.ntm"])
        self.bin.joinpath("agy-locked").rename(self.bin / "agy-locked.disabled")
        result = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false 0 0 1 0 0 0 0 0')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("acfs doctor", result.stderr)
        self.assertEqual(self.invocations(), [])

    def test_direct_agent_git_operations_cannot_return_to_callers_repository(self):
        self.select_modules(["agents.codex"])
        self.record_provider("codex")
        environment = self.git_handoff_environment()
        result = self.run_bash('open_in_agent codex', **environment)
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads(self.events.read_text().splitlines()[-1])
        self.assertEqual(receipt["repository"], str(self.project))
        self.assertTrue(all(value is None for value in receipt["scope"].values()), receipt["scope"])
        self.assertEqual(self.other_config.read_bytes(), self.other_config_before)

    def test_project_shell_git_operations_cannot_return_to_callers_repository(self):
        self.record_provider("project-shell")
        environment = self.git_handoff_environment()
        result = self.run_bash('open_in_shell', SHELL=str(self.bin / "project-shell"), **environment)
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads(self.events.read_text().splitlines()[-1])
        self.assertEqual(receipt["repository"], str(self.project))
        self.assertEqual(receipt["argv"], ["-i"])
        self.assertTrue(all(value is None for value in receipt["scope"].values()), receipt["scope"])
        self.assertEqual(self.other_config.read_bytes(), self.other_config_before)

    def test_project_shell_tracks_board_after_cd_and_rename(self):
        # This br fixture models the workspace override and cwd discovery at
        # the project root. Keep both boards writable to catch silent misroutes.
        self.executable("br", "#!" + BASH + '\nprintf "%s\\n" "$1" >> "${BEADS_DIR:-.beads}/writes"\n')
        other = self.root / "other project"
        moved = self.root / "renamed project"
        for project in (self.project, other):
            (project / ".beads").mkdir(parents=True)
        self.bin.joinpath("mv").symlink_to(shutil.which("mv"))
        result = self.run_bash("open_in_shell", r'''
set -e
br first
cd -- "$OTHER"
br second
mv -- "$PROJECT" "$MOVED"
cd -- "$MOVED"
br third
exit 0
''', SHELL=BASH, OTHER=str(other), MOVED=str(moved), BEADS_DIR=str(other / ".beads"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((other / ".beads/writes").read_text().splitlines(), ["second"])
        self.assertEqual((moved / ".beads/writes").read_text().splitlines(), ["first", "third"])

    def test_project_shell_from_relative_path_keeps_its_selected_executable(self):
        self.record_provider("project-shell")
        result = self.run_bash('open_in_shell', SHELL="project-shell", PATH="bin")
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads(self.events.read_text().splitlines()[-1])
        self.assertEqual(receipt["agent"], "project-shell")
        self.assertEqual(receipt["cwd"], str(self.project))
        self.assertEqual(receipt["argv"], ["-i"])

    def test_ntm_spawn_and_attach_git_operations_stay_in_selected_project(self):
        environment = self.git_handoff_environment()
        result = self.run_bash('open_in_ntm', "\n\n\n\nyes\n", **environment)
        self.assertEqual(result.returncode, 0, result.stderr)
        receipts = [json.loads(line) for line in self.git_calls.read_text().splitlines()]
        self.assertEqual(len(receipts), 2)
        for receipt in receipts:
            self.assertEqual(receipt["repository"], str(self.project))
            self.assertTrue(all(value is None for value in receipt["scope"].values()), receipt["scope"])
        self.assertEqual(receipts[-1]["argv"], ["attach", "acfs-my-app"])
        self.assertEqual(self.other_config.read_bytes(), self.other_config_before)

    def test_direct_agent_from_relative_path_runs_in_exact_project(self):
        self.record_provider("codex")
        result = self.run_bash('open_in_agent codex', PATH="bin")
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads(self.events.read_text().splitlines()[-1])
        self.assertEqual(receipt["agent"], "codex")
        self.assertEqual(receipt["cwd"], str(self.project))

    def saved_binary_installation(self, mode, modules, commands):
        state_path = self.saved_policy(mode, modules)
        chosen = Path(tempfile.mkdtemp(prefix="selected binaries ' [tools] ", dir=self.home))
        state = json.loads(state_path.read_text())
        state["bin_dir"] = str(chosen)
        state_path.write_text(json.dumps(state))
        for command in commands:
            shutil.copy2(self.bin / command, chosen / command)
        return state_path, chosen

    def assert_launch_account(self, account, state_path, chosen):
        user = pwd.getpwuid(os.getuid()).pw_name
        self.assertEqual(account, {
            "HOME": str(self.home), "TARGET_HOME": str(self.home),
            "USER": user, "LOGNAME": user, "TARGET_USER": user,
            "ACFS_HOME": str(REPO), "ACFS_STATE_FILE": str(state_path),
            "ACFS_BIN_DIR": str(chosen),
        })

    def test_direct_saved_binary_restores_installation_without_ntm_or_bypass(self):
        for command in ("ntm", "tmux", "jq"):
            self.bin.joinpath(command).rename(self.bin / (command + ".disabled"))
        for mode in ("safe", "vibe"):
            for agent, binary, module in (("codex", "codex", "agents.codex"),
                                           ("agy", "agy-locked", "agents.antigravity")):
                with self.subTest(mode=mode, agent=agent):
                    self.policy_provider(binary)
                    state_path, chosen = self.saved_binary_installation(mode, [module], [binary])
                    original = state_path.read_bytes()
                    self.executable(binary, "#!" + BASH + "\necho 'STALE PATH PROVIDER' >&2\nexit 93\n")
                    result = self.run_bash('open_in_agent "$AGENT"', AGENT=agent,
                                           HOME="/another-account", USER="other", LOGNAME="other",
                                           ACFS_HOME="/another-account/runtime", ACFS_BIN_DIR="/another-account/bin",
                                           MODE="vibe" if mode == "safe" else "safe",
                                           CLAUDE_CONFIG_DIR="/operator/private/config",
                                           CLAUDE_CODE_OAUTH_TOKEN="fixture-static-token")
                    self.assertEqual(result.returncode, 0, result.stderr)
                    receipt = json.loads(self.events.read_text().splitlines()[-1])
                    self.assertEqual(receipt["binary"], str(chosen / binary))
                    self.assertEqual(receipt["argv"], [])
                    self.assertEqual(receipt["cwd"], str(self.project))
                    self.assertEqual(receipt["path"].split(os.pathsep)[0], str(chosen))
                    self.assert_launch_account(receipt["account"], state_path, chosen)
                    self.assertEqual(receipt["auth"], {"CLAUDE_CONFIG_DIR": "/operator/private/config",
                                                       "CLAUDE_CODE_OAUTH_TOKEN": "fixture-static-token"})
                    self.assertEqual(state_path.read_bytes(), original)
                    self.assertFalse((self.home / ".config/ntm/config.toml").exists())
                    self.assertEqual(self.invocations(), [])

    def test_saved_missing_or_unexecutable_provider_never_uses_stale_path(self):
        self.record_provider("codex")
        for unexecutable in (False, True):
            with self.subTest(unexecutable=unexecutable):
                _, chosen = self.saved_binary_installation(
                    "safe", ["agents.codex", "stack.ntm"], ["ntm", "codex"] if unexecutable else ["ntm"])
                if unexecutable:
                    (chosen / "codex").chmod(0o644)
                for command in ('open_in_agent codex',
                                'newproj_start_ntm "$PROJECT" acfs-my-app false 0 1 0 0 0 0 0 0'):
                    result = self.run_bash(command)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("acfs doctor", result.stderr)
                    self.assertFalse(self.events.exists())
                    self.assertEqual(self.invocations(), [])
        self.saved_binary_installation("safe", ["agents.codex", "stack.ntm"], ["codex"])
        result = self.run_bash('open_in_ntm', "\n\nyes\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Missing ntm", result.stderr)
        self.assertEqual(self.invocations(), [])

    def test_saved_provider_uses_canonical_home_directory_before_caller_path(self):
        self.policy_provider("opencode")
        state_path, chosen = self.saved_binary_installation("safe", ["agents.opencode"], [])
        installed = self.home / ".opencode/bin/opencode"
        installed.parent.mkdir(parents=True)
        shutil.copy2(self.bin / "opencode", installed)
        self.executable("opencode", "#!" + BASH + "\necho 'STALE PATH PROVIDER' >&2\nexit 93\n")
        result = self.run_bash('open_in_agent opencode')
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads(self.events.read_text().splitlines()[-1])
        self.assertEqual(receipt["binary"], str(installed))
        self.assert_launch_account(receipt["account"], state_path, chosen)

    def test_saved_ntm_and_provider_binaries_bind_help_spawn_attach_and_later_panes(self):
        for mode, permissions in (("safe", []), ("vibe", ["--dangerously-bypass-approvals-and-sandbox"])):
            with self.subTest(mode=mode):
                self.executable("ntm", "#!" + sys.executable + "\n" + NTM)
                self.policy_provider("codex")
                state_path, chosen = self.saved_binary_installation(mode, ["agents.codex", "stack.ntm"], ["ntm", "codex"])
                for command in ("ntm", "codex"):
                    self.executable(command, "#!" + BASH + "\necho 'STALE PATH EXECUTABLE' >&2\nexit 93\n")
                contexts = self.root / ("launch-context-" + mode)
                result = self.run_bash('open_in_ntm', "\n\nyes\n", LAUNCH_CONTEXT_LOG=str(contexts),
                                       HOME="/another-account", USER="other", LOGNAME="other",
                                       ACFS_HOME="/another-account/runtime", ACFS_BIN_DIR="/another-account/bin",
                                       MODE="vibe" if mode == "safe" else "safe")
                self.assertEqual(result.returncode, 0, result.stderr)
                receipts = [json.loads(line) for line in contexts.read_text().splitlines()]
                self.assertTrue(any(receipt["argv"] == ["--help"] for receipt in receipts))
                self.assertTrue(any(receipt["argv"][-2:] == ["config", "validate"] for receipt in receipts))
                self.assertTrue(any("--robot-spawn=acfs-my-app" in receipt["argv"] for receipt in receipts))
                self.assertEqual(receipts[-1]["argv"], ["attach", "acfs-my-app"])
                for receipt in receipts:
                    self.assertEqual(receipt["binary"], str(chosen / "ntm"))
                    if receipt["argv"][-2:] != ["config", "validate"]:
                        self.assert_launch_account(receipt["account"], state_path, chosen)
                _, configuration, functions = self.policy_config()
                binding = functions["existing_managed"](configuration["agents"]["codex"])
                self.assertEqual(binding["binary"], str(chosen / "codex"))
                self.assertEqual(binding["bin_dir"], str(chosen))
                omitted = functions["existing_managed"](configuration["agents"]["claude"])
                self.assertEqual(omitted["binary"], "")
                result = self.execute_binding(binding, "--model", "operator choice", ACFS_BIN_DIR="/stale/bin", MODE="vibe")
                self.assertEqual(result.returncode, 0, result.stderr)
                receipt = json.loads(self.events.read_text().splitlines()[-1])
                self.assertEqual(receipt["binary"], str(chosen / "codex"))
                self.assertEqual(receipt["argv"], permissions + ["--model", "operator choice"])
                self.assert_launch_account(receipt["account"], state_path, chosen)

    def test_task_handoff_uses_beads_from_the_saved_binary_directory(self):
        self.enable_work(ready=[])
        self.saved_binary_installation("safe", ["agents.codex", "stack.ntm", "stack.beads_rust", "stack.beads_viewer"],
                                       ["ntm", "codex", "br", "bv"])
        self.executable("br", "#!" + BASH + "\necho 'STALE PATH TRACKER' >&2\nexit 93\n")
        result = self.run_bash('open_in_ntm true', "\n\nImplement the core feature\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(any(call["argv"][0] == "create" for call in self.bead_invocations()))
        self.assertIn("--spawn-assign-work", self.invocations()[0]["argv"])

    def test_direct_agent_choice_preserves_explicit_provider_selection(self):
        self.select_modules(["agents.claude", "agents.codex", "agents.antigravity"])
        self.record_provider("codex")
        result = self.run_bash('handle_success_input', "a2\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads(self.events.read_text().splitlines()[-1])
        self.assertEqual(receipt["agent"], "codex")
        self.assertEqual(receipt["argv"], [])
        self.assertEqual(self.invocations(), [])

    def test_agent_chooser_eof_or_invalid_choice_never_launches(self):
        self.select_modules(["agents.claude", "agents.codex"])
        for answer in ("", "0\n", "3\n", "01\n", "$(touch injected)\n"):
            with self.subTest(answer=answer):
                result = self.run_bash('open_in_agent', answer)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(self.events.exists())
                self.assertEqual(self.invocations(), [])

    def test_direct_launch_refuses_excluded_or_missing_agent(self):
        self.select_modules(["agents.codex"])
        excluded = self.run_bash('open_in_agent claude')
        self.assertNotEqual(excluded.returncode, 0)
        self.assertIn("not selected", excluded.stderr)
        self.bin.joinpath("codex").rename(self.bin / "codex.disabled")
        missing = self.run_bash('open_in_agent codex')
        self.assertNotEqual(missing.returncode, 0)
        self.assertIn("acfs doctor", missing.stderr)
        self.assertFalse(self.events.exists())

    def test_invalid_checkpoint_blocks_agent_and_ntm_without_mutation(self):
        checkpoint = self.acfs / "state.json"
        for contents in ('{"module_selection":', '{"module_selection":{"schema_version":2,"selected_modules":["agents.codex"]}}',
                         json.dumps({"target_home": "/other-home", "target_user": pwd.getpwuid(os.getuid()).pw_name,
                                     "module_selection": {"schema_version": 1, "selected_modules": ["agents.codex"]}})):
            with self.subTest(contents=contents):
                checkpoint.write_text(contents)
                for body in ('open_in_agent codex', 'newproj_start_ntm "$PROJECT" acfs-my-app false 0 1 0 0 0 0 0 0'):
                    result = self.run_bash(body)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("selection", result.stderr)
                self.assertEqual(checkpoint.read_text(), contents)
                self.assertFalse(self.events.exists())
                self.assertEqual(self.invocations(), [])

    def test_missing_custom_checkpoint_is_not_legacy_permission(self):
        result = self.run_bash('open_in_agent codex', ACFS_STATE_FILE=str(self.root / "missing.json"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("selection", result.stderr)
        self.assertFalse(self.events.exists())

    def test_scope_is_reloaded_before_launch_and_does_not_replace_wizard_state(self):
        self.select_modules(["agents.codex"])
        result = self.run_bash(r'''
newproj_load_launch_selection
[[ "$(state_get project_dir)" == "$PROJECT" ]] || exit 92
printf '{"module_selection":' > "$ACFS_HOME/state.json"
open_in_agent codex
''')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("selection", result.stderr)
        self.assertFalse(self.events.exists())

    def test_cli_next_steps_use_selected_installed_agent(self):
        self.select_modules(["agents.codex"])
        env = {**self.env, "PATH": str(self.bin) + os.pathsep + os.environ["PATH"],
               "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_SYSTEM": os.devnull}
        result = subprocess.run([BASH, str(REPO / "scripts/lib/newproj.sh"), "my-app", str(self.project),
                                 "--no-br", "--no-claude", "--no-agents"],
                                env=env, cwd=self.root, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        steps = result.stdout.split("Next steps:")[-1]
        self.assertIn("codex", steps)
        self.assertNotIn("Claude", steps)
        self.assertNotIn("agy", steps)
        self.assertFalse(self.events.exists())

    def test_operator_can_choose_counts_and_session(self):
        result = self.run_bash('open_in_ntm', "review-team\n2\n0\n1\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        args = self.invocations()[0]["argv"]
        self.assertIn("--robot-spawn=review-team", args)
        self.assertIn("--spawn-cc=2", args)
        self.assertFalse(any(arg.startswith("--spawn-cod=") for arg in args))
        self.assertEqual(self.invocations()[-1]["argv"], ["attach", "review-team"])

    def test_no_agents_gives_actionable_failure(self):
        for agent in ("claude", "codex", "agy", "agy-locked"):
            self.bin.joinpath(agent).rename(self.bin / (agent + ".disabled"))
        result = self.run_bash('open_in_ntm')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("No selected agent", result.stderr)
        self.assertIn("acfs doctor", result.stderr)
        self.assertEqual(self.invocations(), [])

    def test_success_screen_eof_does_not_open_shell(self):
        result = self.run_bash('open_in_shell() { echo UNEXPECTED; }; handle_success_input')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("UNEXPECTED", result.stdout)
        self.assertEqual(self.invocations(), [])

    def test_menu_routes_ntm_and_preserves_cancel(self):
        result = self.run_bash('handle_success_input', "n\n\n\n\nno\nxq")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("cancelled", result.stdout)
        self.assertEqual(self.invocations(), [])

    def test_work_handoff_uses_canonical_ntm_assignment(self):
        self.enable_work()
        result = self.run_bash('open_in_ntm true', "\n\n\n\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--spawn-assign-work", self.invocations()[0]["argv"])
        self.assertIn("1 delivered task(s)", result.stderr)
        self.assertIn("Implement the feature", result.stdout)
        self.assertTrue(all(call["argv"] == ["ready", "--json"] for call in self.bead_invocations()))
        self.assertTrue(all(call["cwd"] == str(self.project) for call in self.bead_invocations()))

    def test_empty_queue_creates_first_task_only_after_consent(self):
        self.enable_work([])
        title = 'Implement "search"; $(do-not-execute)'
        result = self.run_bash('open_in_ntm true', "\n\n\n\n" + title + "\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        creates = [call for call in self.bead_invocations() if call["argv"][0] == "create"]
        self.assertEqual(creates, [{"cwd": str(self.project), "argv": ["create", "--title=" + title, "--type=task", "--priority=2", "--silent"]}])
        self.assertEqual(json.loads(self.queue.read_text())[0]["title"], title)
        self.assertIn("Created task bd-first", result.stdout)
        self.assertIn("--spawn-assign-work", self.invocations()[0]["argv"])

    def test_declined_first_task_is_not_created(self):
        self.enable_work([])
        result = self.run_bash('open_in_ntm true', "\n\n\n\nFirst feature\nno\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(self.queue.read_text()), [])
        self.assertEqual(self.invocations(), [])
        self.assertTrue(all(call["argv"][0] == "ready" for call in self.bead_invocations()))

    def test_work_mode_eof_never_creates_or_launches(self):
        self.enable_work([])
        for data in ("\n\n\n\n", "\n\n\n\nFirst feature\n"):
            with self.subTest(data=data):
                result = self.run_bash('open_in_ntm true', data)
                self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(self.queue.read_text()), [])
        self.assertEqual(self.invocations(), [])

    def test_invalid_goal_never_creates_a_task(self):
        self.enable_work([])
        for title in ("", "   ", "x" * 513, "escape\x1bsequence", "tab\tvalue"):
            with self.subTest(title=title):
                result = self.run_bash('open_in_ntm true', "\n\n\n\n" + title + "\nyes\n")
                self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(self.queue.read_text()), [])
        self.assertEqual(self.invocations(), [])

    def test_invalid_mix_prevents_even_task_creation(self):
        self.enable_work([])
        result = self.run_bash('open_in_ntm true', "\n9\n1\n1\nFirst feature\nyes\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.bead_invocations(), [])
        self.assertEqual(self.invocations(), [])

    def test_missing_beads_project_does_not_assign_work(self):
        self.enable_work()
        self.project.joinpath(".beads").rename(self.project / ".beads.saved")
        result = self.run_bash('open_in_ntm true', "\n\n\n\nyes\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("br init", result.stderr)
        self.assertEqual(self.bead_invocations(), [])
        self.assertEqual(self.invocations(), [])

    def test_symlinked_beads_project_is_not_used(self):
        self.enable_work()
        original = self.project / ".beads"
        original.rename(self.project / ".beads.saved")
        original.symlink_to(self.project / ".beads.saved", target_is_directory=True)
        result = self.run_bash('open_in_ntm true', "\n\n\n\nyes\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.bead_invocations(), [])

    def test_missing_beads_tools_prevents_launch(self):
        self.enable_work()
        for tool in ("br", "bv"):
            path = self.bin / tool
            saved = self.bin / (tool + ".saved")
            path.rename(saved)
            try:
                result = self.run_bash('open_in_ntm true', "\n\n\n\nyes\n")
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(self.invocations(), [])
            finally:
                saved.rename(path)

    def test_malformed_ready_queue_is_not_permission_to_create(self):
        self.enable_work()
        for ready in ('{}', 'null', 'bad JSON', '[{}]', '[]\n[]', '[{"id":"bad id","title":"x"}]'):
            with self.subTest(ready=ready):
                self.queue.write_text(ready)
                result = self.run_bash('open_in_ntm true', "\n\n\n\nFirst task\nyes\n")
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(self.queue.read_text(), ready)
        self.assertEqual(self.invocations(), [])
        self.assertTrue(all(call["argv"][0] == "ready" for call in self.bead_invocations()))

    def test_task_read_failure_is_not_an_empty_queue(self):
        self.enable_work([])
        result = self.run_bash('open_in_ntm true', "\n\n\n\nFirst task\nyes\n", BR_MODE="read_error")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Could not read", result.stderr)
        self.assertEqual(self.invocations(), [])

    def test_creation_failure_never_launches(self):
        self.enable_work([])
        result = self.run_bash('open_in_ntm true', "\n\n\n\nFirst task\nyes\n", BR_MODE="create_error")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.invocations(), [])

    def test_ambiguous_creation_preserves_task_without_retry(self):
        self.enable_work([])
        result = self.run_bash('open_in_ntm true', "\n\n\n\nFirst task\nyes\n", BR_MODE="create_invalid")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(len(json.loads(self.queue.read_text())), 1)
        self.assertEqual(self.invocations(), [])
        self.assertEqual(sum(call["argv"][0] == "create" for call in self.bead_invocations()), 1)

    def test_spawn_failure_preserves_created_task(self):
        self.enable_work([])
        result = self.run_bash('open_in_ntm true', "\n\n\n\nFirst task\nyes\n", FAKE_NTM_MODE="exit")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(self.queue.read_text())[0]["id"], "bd-first")
        self.assertEqual(len(self.invocations()), 1)

    def test_partial_assignment_is_reported_without_redispatch(self):
        self.enable_work()
        result = self.run_bash('open_in_ntm true', "\n\n\n\nyes\n", ASSIGN_MODE="partial")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("1 delivered task(s) from 2 assignment(s)", result.stderr)
        self.assertIn("before retrying", result.stderr)
        self.assertEqual(len(self.invocations()), 2)  # one spawn, one attach

    def test_no_assignment_is_not_reported_as_work_started(self):
        self.enable_work()
        for mode in ("none", "missing"):
            with self.subTest(mode=mode):
                result = self.run_bash('open_in_ntm true', "\n\n\n\nyes\n", ASSIGN_MODE=mode)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("0 delivered task(s)", result.stderr)
                self.assertIn("Check agent sign-in", result.stderr)

    def test_invalid_assignment_receipt_blocks_attach(self):
        self.enable_work()
        for mode in ("invalid", "null"):
            with self.subTest(mode=mode):
                result = self.run_bash('open_in_ntm true', "\n\n\n\nyes\n", ASSIGN_MODE=mode)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("ATTACHED", result.stdout)
        self.assertTrue(all(call["argv"][0].startswith("--robot-spawn=") for call in self.invocations()))

    def test_inherited_database_overrides_cannot_redirect_task_handoff(self):
        self.enable_work([])
        scope_log = self.root / "scope.jsonl"
        overrides = {key: "/another-project/" + key for key in ("BEADS_DIR", "BEADS_DB", "BD_DB", "BD_DATABASE", "BEADS_JSONL")}
        result = self.run_bash('open_in_ntm true', "\n\n\n\nFirst task\nyes\n", SCOPE_LOG=str(scope_log), **overrides)
        self.assertEqual(result.returncode, 0, result.stderr)
        scopes = [json.loads(line) for line in scope_log.read_text().splitlines()]
        self.assertEqual([call["argv"][0] for call in self.bead_invocations()], ["ready", "ready", "create", "ready"])
        self.assertEqual(len(scopes), 6)  # preview, post-consent recheck, create, ready, spawn, attach
        for scope in scopes[-2:]:
            self.assertTrue(all(value is None for value in scope.values()), scope)
        for scope in scopes[:-2]:
            self.assertEqual(scope.pop("BEADS_DIR"), str(self.project / ".beads"))
            self.assertTrue(all(value is None for value in scope.values()))

    def test_project_scope_preserves_callers_environment(self):
        self.enable_work()
        overrides = {key: "/another-project/" + key for key in ("BEADS_DIR", *PROJECT_SELECTORS)}
        body = r'''
        newproj_ntm_ready_work "$PROJECT" >/dev/null
        IFS=: read -ra keys <<< "$PROJECT_SELECTORS"
        for key in BEADS_DIR "${keys[@]}"; do
            [[ "${!key}" == "/another-project/$key" ]] || exit 92
        done
        pwd
        '''
        result = self.run_bash(body, **overrides)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, str(self.root) + "\n")

    def test_plain_workspace_does_not_read_or_mutate_beads(self):
        self.enable_work([])
        result = self.run_bash('open_in_ntm', "\n\n\n\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.bead_invocations(), [])
        self.assertNotIn("--spawn-assign-work", self.invocations()[0]["argv"])

    def test_work_mode_must_be_explicit_boolean(self):
        result = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app maybe 1 1 0 0 0 0 0 0')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.invocations(), [])

    def test_work_menu_routes_to_explicit_assignment(self):
        self.enable_work()
        result = self.run_bash('handle_success_input', "w\n\n\n\nyes\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--spawn-assign-work", self.invocations()[0]["argv"])

    def saved_policy(self, mode, modules=None):
        self.select_modules(modules or ["agents.claude", "agents.codex", "agents.antigravity", "stack.ntm"])
        path = self.acfs / "state.json"
        value = json.loads(path.read_text())
        value["mode"] = mode
        path.write_text(json.dumps(value))
        return path

    def policy_config(self):
        path = self.home / ".config/ntm/config.toml"
        functions = runpy.run_path(str(POLICY))
        return path, functions["toml_parser"]().loads(path.read_text()), functions

    def policy_provider(self, agent):
        self.executable(agent, "#!" + sys.executable + r'''
import json, os, sys
with open(os.environ["EVENTS"], "a") as output:
    output.write(json.dumps({"binary": sys.argv[0], "argv": sys.argv[1:], "cwd": os.getcwd(), "path": os.environ.get("PATH"),
        "account": {key: os.environ.get(key) for key in
            ("HOME", "USER", "LOGNAME", "TARGET_HOME", "TARGET_USER", "ACFS_HOME", "ACFS_STATE_FILE", "ACFS_BIN_DIR")},
        "auth": {key: os.environ.get(key) for key in ("CLAUDE_CONFIG_DIR", "CLAUDE_CODE_OAUTH_TOKEN")},
        "scope": {key: os.environ.get(key) for key in os.environ["PROJECT_SELECTORS"].split(":")},
        "beads": os.environ.get("BEADS_DIR")}) + "\n")
''')

    def execute_binding(self, binding, *arguments, **environment):
        return subprocess.run([sys.executable, "-I", str(POLICY), "launch", "--binding", json.dumps(binding), "--", *arguments],
                              cwd=self.project, text=True, capture_output=True,
                              env={**self.env, **environment}, timeout=10)

    def maintenance_fixture(self, mode="safe", modules=None):
        state_path = self.saved_policy(mode, modules)
        for relative in ("scripts/lib/ntm_policy.py", "scripts/lib/state.sh", "scripts/generated/manifest_index.sh"):
            destination = self.acfs / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(REPO / relative, destination)
        target_bin = self.home / ".local/bin"
        target_bin.mkdir(parents=True, exist_ok=True)
        state = json.loads(state_path.read_text())
        state["bin_dir"] = str(target_bin)
        state_path.write_text(json.dumps(state))
        for command in ("ntm", "claude", "codex", "agy-locked"):
            (target_bin / command).symlink_to(self.bin / command)
        self.env.update(ACFS_STATE_FILE=str(state_path),
                        TARGET_USER=pwd.getpwuid(os.getuid()).pw_name,
                        SOURCE_ROOT=str(REPO), OWNERSHIP_CALLS=str(self.root / "ownership"))
        return state_path, target_bin

    def reconcile_policy(self, **environment):
        return subprocess.run([
            sys.executable, "-I", str(self.acfs / "scripts/lib/ntm_policy.py"), "configure",
            "--project", str(self.home), "--state-file", str(self.acfs / "state.json"),
            "--target-home", str(self.home), "--target-user", pwd.getpwuid(os.getuid()).pw_name,
            "--discover-binaries",
        ], cwd=self.root, text=True, capture_output=True, timeout=10,
            env={**self.env, **environment})

    def audit_policy(self, state=None, **environment):
        return subprocess.run([
            sys.executable, "-I", str(self.acfs / "scripts/lib/ntm_policy.py"), "audit",
            "--project", str(self.home), "--state-file", str(state or self.acfs / "state.json"),
            "--target-home", str(self.home), "--target-user", pwd.getpwuid(os.getuid()).pw_name,
        ], cwd=self.root, text=True, capture_output=True, timeout=10,
            env={**self.env, **environment})

    def doctor_stack_checks(self, **environment):
        # Exercise the actual stack dispatcher and version check, with an
        # isolated target-account transport. No installed machine is audited.
        source = Path(os.environ.get("ACFS_DOCTOR_UNDER_TEST", REPO / "scripts/lib/doctor.sh"))
        names = ["check_stack", "check_command"]
        if "check_ntm_launch_policy() {" in source.read_text():
            names.append("check_ntm_launch_policy")
        script = self.maintenance_functions(source, *names) + r'''
source "$SOURCE_ROOT/scripts/lib/state.sh" --selection-only
state_load_module_selection "$ACFS_STATE_FILE" "$TARGET_HOME" "$TARGET_USER"
DOCTOR_SELECTION_STATE_FILE="$ACFS_STATE_FILE"
ACFS_MODE="$ACFS_STATE_INSTALL_MODE"
DEEP_CHECK_TIMEOUT=15
section() { :; }
blank_line() { :; }
fix_for_module() { printf 'repair %s\n' "$1"; }
check() { printf '%s|%s|%s\n' "$1" "$3" "${4:-}"; }
check_skipped() { check "$1" "$2" skip "${3:-}"; }
check_with_timeout_status() { check "$@"; }
check_dcg_hook_status() { :; }
doctor_skip_unselected_check() {
    local module="$1"
    [[ "$module" != stack.ntm_policy ]] || module=stack.ntm
    ! state_module_is_selected "$module"
}
doctor_runtime_home() { printf '%s\n' "$TARGET_HOME"; }
_acfs_doctor_resolve_current_user() { printf '%s\n' "${DOCTOR_CALLER_USER:-$TARGET_USER}"; }
doctor_binary_path() {
    [[ -x "$TARGET_HOME/.local/bin/$1" ]] || return 1
    printf '%s\n' "$TARGET_HOME/.local/bin/$1"
}
get_version_line() { "$1" --version; }
_acfs_doctor_find_lib_script() { printf '%s/scripts/lib/%s\n' "$ACFS_HOME" "$1"; }
_acfs_doctor_system_binary_path() {
    case "$1" in
        python3) printf '%s\n' "$POLICY_PYTHON" ;;
        jq) printf '%s\n' "$POLICY_JQ" ;;
        env) printf '/usr/bin/env\n' ;;
        bash) printf '%s\n' "$POLICY_BASH" ;;
        *) return 1 ;;
    esac
}
_doctor_run_manifest_check() {
    [[ "$1" == target_user ]] || return 1
    "$POLICY_BASH" --noprofile --norc -p -e -o pipefail -c "$2"
}
check_stack
'''
        return subprocess.run([BASH, "--noprofile", "--norc", "-p", "-e", "-o", "pipefail", "-c", script],
                              cwd=self.home, text=True, capture_output=True, timeout=20,
                              env={**self.env, "POLICY_PYTHON": sys.executable,
                                   "POLICY_JQ": JQ, "POLICY_BASH": BASH, **environment})

    def test_doctor_safe_mode_rejects_raw_ntm_bypass_while_version_works(self):
        self.maintenance_fixture(modules=["stack.ntm", "agents.codex"])
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        original = '[agents]\ncodex = "codex --dangerously-bypass-approvals-and-sandbox"\n'
        path.write_text(original)
        result = self.doctor_stack_checks()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("stack.ntm|pass|installed", result.stdout)
        self.assertIn("stack.ntm_policy|fail|", result.stdout)
        self.assertEqual(path.read_text(), original)
        self.assertFalse(self.events.exists(), "Doctor must not start an agent")
        self.assertEqual(self.invocations(), [], "Doctor must not create a session")

    def test_doctor_safe_policy_accepts_explicit_safe_commands_and_ignores_omitted_agents(self):
        self.maintenance_fixture(modules=["stack.ntm", "agents.codex"])
        path = self.home / "chosen config.toml"
        original = '[agents]\ncodex = "codex"\nclaude = "claude --dangerously-skip-permissions"\n'
        path.write_text(original)
        result = self.doctor_stack_checks(NTM_CONFIG=path.name, MODE="vibe")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("stack.ntm_policy|pass|", result.stdout)
        self.assertIn("saved Safe mode: codex", result.stdout)
        self.assertEqual(path.read_text(), original)
        self.assertFalse((self.home / ".config/ntm").exists())

    def test_policy_audit_reads_managed_commands_without_native_validation_or_writes(self):
        self.maintenance_fixture()
        result = self.reconcile_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        directory = self.home / ".config/ntm"
        before = {path.name: (path.read_bytes(), path.stat().st_mtime_ns) for path in directory.iterdir()}
        validation = self.root / "audit-validation-calls"
        result = self.audit_policy(VALIDATION_CALLS=str(validation), MODE="vibe")
        self.assertEqual(result.returncode, 0, result.stderr)
        report = json.loads(result.stdout)
        self.assertEqual(report["status"], "pass")
        self.assertEqual(report["checked_providers"], ["agy", "claude", "codex"])
        self.assertEqual({path.name: (path.read_bytes(), path.stat().st_mtime_ns) for path in directory.iterdir()}, before)
        self.assertFalse(validation.exists(), "read-only audit must not ask NTM to validate or create config")
        self.assertFalse(self.events.exists())
        self.assertEqual(self.invocations(), [])

    def test_doctor_policy_cannot_certify_target_using_foreign_config_selectors(self):
        self.maintenance_fixture(modules=["stack.ntm", "agents.codex"])
        default = self.home / ".config/ntm/config.toml"
        default.parent.mkdir(parents=True)
        unsafe = '[agents]\ncodex = "codex --dangerously-bypass-approvals-and-sandbox"\n'
        default.write_text(unsafe)
        foreign = self.root / "other-account/config/ntm/config.toml"
        foreign.parent.mkdir(parents=True)
        safe = '[agents]\ncodex = "codex"\n'
        foreign.write_text(safe)
        for selectors in ({"NTM_CONFIG": str(foreign)}, {"XDG_CONFIG_HOME": str(foreign.parent.parent)}):
            with self.subTest(selectors=selectors):
                result = self.doctor_stack_checks(DOCTOR_CALLER_USER="other-account", **selectors)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("stack.ntm_policy|fail|", result.stdout)
                result = self.doctor_stack_checks(**selectors)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("stack.ntm_policy|pass|", result.stdout)
        self.assertEqual(default.read_text(), unsafe)
        self.assertEqual(foreign.read_text(), safe)
        self.assertFalse(self.events.exists())
        self.assertEqual(self.invocations(), [])

    def test_policy_audit_reports_native_defaults_without_creating_configuration(self):
        self.maintenance_fixture(modules=["stack.ntm", "agents.codex"])
        result = self.audit_policy()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(json.loads(result.stdout)["unsafe_providers"], ["codex"])
        self.assertFalse((self.home / ".config/ntm").exists())

    def test_policy_audit_accepts_managed_legacy_gemini_antigravity_bridge(self):
        self.maintenance_fixture(modules=["stack.ntm", "agents.gemini", "agents.antigravity"])
        self.policy_provider("gemini")
        (self.home / ".local/bin/gemini").symlink_to(self.bin / "gemini")
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        functions = runpy.run_path(str(POLICY))
        path.write_bytes(functions["encode_toml"](
            {"agents": {"gemini": functions["native_command"]("gemini-acfs", True)}},
            functions["toml_parser"]()))
        result = self.reconcile_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        result = self.audit_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["status"], "pass")
        self.assertEqual(json.loads(result.stdout)["checked_providers"], ["agy", "gemini"])

    def test_policy_audit_preserves_and_does_not_disclose_custom_commands(self):
        self.maintenance_fixture(modules=["stack.ntm", "agents.codex"])
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        original = '[agents]\ncodex = "operator-codex --token fixture-secret --custom-policy"\n'
        path.write_text(original)
        result = self.doctor_stack_checks()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("stack.ntm_policy|warn|", result.stdout)
        self.assertNotIn("fixture-secret", result.stdout + result.stderr)
        self.assertEqual(path.read_text(), original)
        self.assertEqual(list(path.parent.iterdir()), [path])
        self.assertFalse(self.events.exists())

    def test_policy_audit_rejects_managed_commands_bound_to_another_checkpoint(self):
        state_path, _ = self.maintenance_fixture(modules=["stack.ntm", "agents.codex"])
        result = self.reconcile_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        custom = self.root / "chosen-checkpoint.json"
        custom.write_bytes(state_path.read_bytes())
        state = json.loads(state_path.read_text())
        state["mode"] = "vibe"
        state_path.write_text(json.dumps(state))
        result = self.audit_policy(state=custom)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(json.loads(result.stdout)["unsafe_providers"], ["codex"])
        result = self.doctor_stack_checks(ACFS_STATE_FILE=str(custom))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("stack.ntm_policy|fail|", result.stdout)

    def test_doctor_ntm_policy_is_scoped_to_saved_safe_mode_and_selected_ntm(self):
        self.maintenance_fixture(mode="vibe", modules=["stack.ntm", "agents.codex"])
        result = self.doctor_stack_checks(MODE="safe")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("stack.ntm_policy|", result.stdout)
        self.saved_policy("safe", ["agents.codex"])
        result = self.doctor_stack_checks()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("stack.ntm_policy|", result.stdout)
        self.assertFalse((self.home / ".config/ntm").exists())

    def maintenance_functions(self, source, *names):
        text = (REPO / source).read_text()
        definitions = []
        for name in names:
            match = re.search(r"^" + re.escape(name) + r"\(\) ([{(])\n", text, re.M)
            self.assertIsNotNone(match, name)
            closing = "}" if match[1] == "{" else ")"
            end = re.search(r"^" + re.escape(closing) + r"$", text[match.end():], re.M)
            self.assertIsNotNone(end, name)
            definitions.append(text[match.start():match.end() + end.end()])
        return "\n".join(definitions) + "\n"

    def test_install_policy_binds_raw_ntm_before_any_guided_workspace(self):
        state_path, target_bin = self.maintenance_fixture()
        self.policy_provider("codex")
        result = self.reconcile_policy(MODE="vibe")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.events.exists(), "configuration must never launch providers")
        self.assertEqual(self.invocations(), [], "configuration must not create sessions")
        _, config, functions = self.policy_config()
        binding = functions["existing_managed"](config["agents"]["codex"])
        self.assertEqual(binding["binary"], str(target_bin / "codex"))
        self.assertEqual(binding["helper"], str(self.acfs / "scripts/lib/ntm_policy.py"))
        for mode, bypass in (("safe", []), ("vibe", ["--dangerously-bypass-approvals-and-sandbox"]), ("safe", [])):
            state = json.loads(state_path.read_text())
            state["mode"] = mode
            state_path.write_text(json.dumps(state))
            result = self.execute_binding(binding, "--model", "operator choice", MODE="vibe")
            self.assertEqual(result.returncode, 0, result.stderr)
            receipt = json.loads(self.events.read_text().splitlines()[-1])
            self.assertEqual(receipt["argv"], bypass + ["--model", "operator choice"])
        state["module_selection"]["selected_modules"].remove("agents.codex")
        state_path.write_text(json.dumps(state))
        count = len(self.events.read_text().splitlines())
        result = self.execute_binding(binding)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("codex is no longer selected", result.stderr)
        self.assertEqual(len(self.events.read_text().splitlines()), count)

    def test_install_policy_discovers_saved_bin_and_provider_dirs_without_caller_path(self):
        state_path, target_bin = self.maintenance_fixture(modules=[
            "stack.ntm", "agents.claude", "agents.codex", "agents.antigravity", "agents.grok", "agents.opencode"])
        chosen = self.home / "chosen tool bin"
        chosen.mkdir()
        (chosen / "codex").symlink_to(self.bin / "codex")
        state = json.loads(state_path.read_text())
        state["bin_dir"] = str(chosen)
        state_path.write_text(json.dumps(state))
        for provider, directory in (("grok", ".grok/bin"), ("opencode", ".opencode/bin")):
            self.policy_provider(provider)
            location = self.home / directory
            location.mkdir(parents=True)
            (location / provider).symlink_to(self.bin / provider)
        self.policy_provider("gemini")  # Exists only on the invoking caller's PATH.
        result = self.reconcile_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        _, config, functions = self.policy_config()
        for key, expected in (("codex", chosen / "codex"), ("claude", target_bin / "claude"),
                              ("grok", self.home / ".grok/bin/grok"), ("oc", self.home / ".opencode/bin/opencode")):
            self.assertEqual(functions["existing_managed"](config["agents"][key])["binary"], str(expected))
        self.assertEqual(functions["existing_managed"](config["agents"]["gemini"])["binary"], "")

    def test_install_policy_leaves_independently_installed_omitted_custom_providers_alone(self):
        self.maintenance_fixture(modules=["stack.ntm", "agents.claude"])
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        path.write_text('[agents]\ncodex = "operator-codex --custom-policy"\n')
        self.policy_provider("pi")
        (self.home / ".local/bin/pi").symlink_to(self.bin / "pi")
        plugin = path.parent / "agents/pi.toml"
        plugin.parent.mkdir()
        original = '[agent]\nname = "pi"\ncommand = "operator-pi --custom-policy"\n'
        plugin.write_text(original)
        result = self.reconcile_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        _, config, functions = self.policy_config()
        self.assertEqual(config["agents"]["codex"], "operator-codex --custom-policy")
        self.assertEqual(plugin.read_text(), original)
        binding = functions["existing_managed"](config["agents"]["antigravity"])
        self.assertEqual(binding["binary"], "")
        result = self.execute_binding(binding)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("agy is no longer selected", result.stderr)
        self.assertFalse(self.events.exists())

    def test_install_policy_reconciles_legacy_acfs_defaults_with_exact_backup(self):
        self.maintenance_fixture()
        source = (REPO / "install.sh").read_text()
        legacy = re.search(r"^NTM_CONFIG_EOF$", source, re.M)
        self.assertIsNotNone(legacy)
        original = source[source.index("# NTM Configuration - created by ACFS"):legacy.start()].encode()
        self.assertIn(b'default_codex = "gpt-6.3-astra"', original)
        original = original.replace(b"gpt-6.3-astra", b"gpt-6.2-sol").replace(
            b'default "persistent")}}\'', b'default "xhigh")}} -c model_reasoning_summary_format=experimental\''
        )
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        path.write_bytes(original)
        result = self.reconcile_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        _, config, functions = self.policy_config()
        self.assertEqual(config["projects_base"], "/data/projects")
        self.assertEqual(config["models"]["default_codex"], "gpt-6.2-sol")
        command = config["agents"]["codex"]
        binding = functions["existing_managed"](command)
        self.assertEqual(binding["style"], "codex-acfs")
        self.assertIn('default "gpt-6.3-astra"', command)
        self.assertIn('default "persistent"', command)
        self.assertNotIn("model_reasoning_summary_format", command)
        for earlier in ("XHIGH_CODEX_ARGS", "LEGACY_CODEX_ARGS"):
            with self.subTest(earlier=earlier):
                previous = command.replace(functions["CODEX_ARGS"], functions[earlier])
                self.assertEqual(functions["existing_managed"](previous), binding)
                self.assertIsNone(functions["existing_managed"](previous + " --operator-option"))
        self.assertEqual(functions["existing_managed"](config["agents"]["gemini"])["provider"], "agy")
        backups = list(path.parent.glob("config.toml.acfs-before-policy-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), original)
        before = path.read_bytes()
        again = self.reconcile_policy()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(path.read_bytes(), before)
        self.assertEqual(list(path.parent.glob("config.toml.acfs-before-policy-*")), backups)

    def test_install_policy_preserves_custom_commands_and_reports_safe_refusal(self):
        self.maintenance_fixture()
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        original = b'[agents]\ncodex = "operator-codex --chosen-setting"\n'
        path.write_bytes(original)
        result = self.reconcile_policy()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("custom agents.codex is unchanged", result.stderr)
        self.assertEqual(path.read_bytes(), original)
        self.assertFalse(list(path.parent.glob("config.toml.acfs-before-policy-*")))
        self.assertFalse(self.events.exists())
        self.saved_policy("vibe")
        result = self.reconcile_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.policy_config()[1]["agents"]["codex"], "operator-codex --chosen-setting")

    def installer_policy_script(self, action="acfs_configure_ntm_policy"):
        functions = self.maintenance_functions("install.sh", "acfs_configure_ntm_policy")
        return functions + r'''
source "$ACFS_HOME/scripts/lib/state.sh"
log_error() { printf '%s\n' "$*" >&2; }
log_detail() { :; }
SUDO=""
install_asset() { /usr/bin/cp "$SOURCE_ROOT/$1" "$2"; }
chown() { printf '%s\n' "$*" > "$OWNERSHIP_CALLS"; }
acfs_legacy_module_selected() { return 1; }
acfs_early_resolve_current_user() { printf '%s\n' "${CALLER_USER:-$TARGET_USER}"; }
acfs_early_system_binary_path() { printf '/usr/bin/%s\n' "$1"; }
run_as_target() { [[ -f "$OWNERSHIP_CALLS" ]] && (cd "$TARGET_HOME" && "$@"); }
''' + action + "\n"

    def test_installer_reconciles_cumulative_scope_and_preserves_config_identity(self):
        self.maintenance_fixture()
        script = self.installer_policy_script()
        custom = self.root / "chosen settings/ntm.toml"
        custom.parent.mkdir()
        custom.write_text('[agents]\ncodex = "codex"\n')
        result = self.run_bash(script, NTM_CONFIG="chosen settings/ntm.toml")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("ACFS agent policy", custom.read_text())
        self.assertFalse((self.home / ".config/ntm/config.toml").exists())
        self.select_modules(["agents.claude"])
        before = custom.read_bytes()
        result = self.run_bash(script, NTM_CONFIG="chosen settings/ntm.toml")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(custom.read_bytes(), before)

    def test_installer_does_not_borrow_another_accounts_ntm_configuration(self):
        self.maintenance_fixture()
        script = self.installer_policy_script()
        foreign = self.root / "foreign.toml"
        foreign.write_text('projects_base = "/foreign account"\n')
        original = foreign.read_bytes()
        result = self.run_bash(script, CALLER_USER="other-account", NTM_CONFIG=str(foreign),
                               XDG_CONFIG_HOME=str(self.root / "foreign-config"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(foreign.read_bytes(), original)
        self.assertIn("ACFS agent policy", (self.home / ".config/ntm/config.toml").read_text())

    def test_terminal_install_policy_failure_blocks_completion_and_can_recover(self):
        state_path, _ = self.maintenance_fixture()
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        path.write_text('[agents]\ncodex = "operator-codex --custom-policy"\n')
        source = (REPO / "install.sh").read_text()
        block = re.search(r"^        if ! acfs_configure_ntm_policy; then\n.*?^        fi$", source, re.M | re.S)
        self.assertIsNotNone(block)
        self.assertGreater(block.start(), source.index('_run_phase_with_report "finalize"'))
        self.assertLess(block.end(), source.index("        acfs_verify_installation || true"))
        action = self.maintenance_functions("install.sh", "acfs_install_run_has_failures", "acfs_install_terminal_exit_status")
        action += 'ACFS_PHASE_FAILURES=() ACFS_MODULE_FAILURES=()\n' + block[0] + '\nacfs_install_terminal_exit_status\n'
        script = self.installer_policy_script(action)
        result = self.run_bash(script)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("NTM launch policy could not be reconciled", result.stderr)
        self.assertNotIn("finalize", json.loads(state_path.read_text()).get("failed_phase", ""))
        path.write_text('[agents]\ncodex = "codex"\n')
        result = self.run_bash(script)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("ACFS agent policy", path.read_text())

    def updater_policy_script(self):
        return self.maintenance_functions("scripts/lib/update.sh", "update_configure_ntm_policy",
            "update_run_maintenance_in_target_context", "update_maintenance_absolute_path") + r'''
source "$ACFS_HOME/scripts/lib/state.sh"
update_load_module_selection() { state_load_module_selection "$ACFS_STATE_FILE" "$TARGET_HOME" "$TARGET_USER"; }
update_module_is_selected() { state_module_is_selected "$1"; }
update_tool_hold_details() { [[ "${HELD:-false}" == true ]]; }
update_target_user() { printf '%s\n' "$TARGET_USER"; }
update_current_user() { printf '%s\n' "${CALLER_USER:-$TARGET_USER}"; }
update_target_home() { printf '%s\n' "$TARGET_HOME"; }
update_runtime_acfs_home() { printf '%s\n' "$ACFS_HOME"; }
update_system_binary_path() { printf '/usr/bin/%s\n' "$1"; }
update_run_bounded_in_target_context() { (cd "$TARGET_HOME" && "$@"); }
DRY_RUN="${DRY_RUN:-false}"
update_configure_ntm_policy
'''

    def test_update_policy_respects_scope_hold_preview_and_failure(self):
        self.maintenance_fixture(modules=["agents.claude"])
        script = self.updater_policy_script()
        path = self.home / ".config/ntm/config.toml"
        result = self.run_bash(script)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(path.exists())
        self.saved_policy("safe")
        for environment in ({"HELD": "true"}, {"DRY_RUN": "true"}):
            result = self.run_bash(script, **environment)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(path.exists())
        result = self.run_bash(script)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("ACFS agent policy", path.read_text())
        original = b'[agents]\nclaude = "custom-claude --custom-policy"\n'
        path.write_bytes(original)
        result = self.run_bash(script)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("custom agents.claude is unchanged", result.stderr)
        self.assertEqual(path.read_bytes(), original)

    def test_update_policy_preserves_same_account_config_and_isolates_other_accounts(self):
        self.maintenance_fixture()
        script = self.updater_policy_script()
        custom = self.root / "custom config.toml"
        original = b'projects_base = "/operator projects"\n'
        custom.write_bytes(original)
        result = self.run_bash(script, NTM_CONFIG=custom.name)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("ACFS agent policy", custom.read_text())
        self.assertFalse((self.home / ".config/ntm/config.toml").exists())
        before = custom.read_bytes()
        result = self.run_bash(script, CALLER_USER="different-account", NTM_CONFIG=str(custom),
                               XDG_CONFIG_HOME=str(self.root / "foreign-config"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(custom.read_bytes(), before)
        self.assertIn("ACFS agent policy", (self.home / ".config/ntm/config.toml").read_text())

    def test_stack_update_reconciles_ntm_only_after_an_authorized_success(self):
        script = self.maintenance_functions("scripts/lib/update.sh", "update_stack") + r'''
update_load_module_selection() { :; }
update_selection_has_prefix() { [[ "$SELECTED" == true ]]; }
update_module_is_selected() { [[ "$SELECTED" == true && "$1" == stack.ntm ]]; }
update_require_security() { :; }
log_section() { :; }
log_item() { :; }
capture_version_before() { :; }
capture_version_after() { return 1; }
update_module_skip_reason() { :; }
update_runtime_primary_bin_dir() { printf '%s/.local/bin\n' "$TARGET_HOME"; }
update_run_selected_module() { :; }
update_tool_hold_details() { [[ "$HELD" == true ]]; }
update_run_verified_installer_or_existing_on_transient() {
    printf 'installer\n'
    return "$INSTALL_STATUS"
}
run_cmd() { shift; "$@"; }
update_configure_ntm_policy() { printf 'reconciled\n'; }
UPDATE_STACK=true
update_stack
'''
        cases = (
            ({}, ["installer", "reconciled"]),
            ({"INSTALL_STATUS": "1"}, ["installer"]),
            ({"SELECTED": "false"}, []),
            ({"HELD": "true"}, ["installer"]),
            ({"DRY_RUN": "true"}, ["installer"]),
            ({"UPDATE_LAST_BACKOFF_DETAILS": "retry later"}, ["installer"]),
        )
        for overrides, expected in cases:
            with self.subTest(overrides=overrides):
                environment = {"SELECTED": "true", "HELD": "false", "DRY_RUN": "false",
                               "INSTALL_STATUS": "0", "UPDATE_LAST_BACKOFF_DETAILS": "", **overrides}
                result = self.run_bash(script, **environment)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.splitlines(), expected)

    def test_managed_defaults_follow_later_mode_changes_and_include_zero_count_providers(self):
        state_path = self.saved_policy("safe")
        self.policy_provider("codex")
        result = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false 1 0 0 0 0 0 0 0')
        self.assertEqual(result.returncode, 0, result.stderr)
        _, configuration, functions = self.policy_config()
        binding = functions["existing_managed"](configuration["agents"]["codex"])
        self.assertIsNotNone(binding, "zero-count installed providers must also follow later ntm add")
        self.assertEqual(binding["binary"], str(self.bin / "codex"))
        original_command = configuration["agents"]["codex"]
        for mode, expected in (("safe", []), ("vibe", ["--dangerously-bypass-approvals-and-sandbox"]), ("safe", [])):
            with self.subTest(mode=mode):
                state = json.loads(state_path.read_text())
                state["mode"] = mode
                state_path.write_text(json.dumps(state))
                result = self.execute_binding(binding, "--model", "literal model", MODE="vibe")
                self.assertEqual(result.returncode, 0, result.stderr)
                receipt = json.loads(self.events.read_text().splitlines()[-1])
                self.assertEqual(receipt["argv"], expected + ["--model", "literal model"])
        self.assertEqual(self.policy_config()[1]["agents"]["codex"], original_command,
                         "changing mode must not depend on rerunning newproj or rewriting the template")

    def test_provider_binding_restores_account_and_project_context_but_keeps_ntm_auth(self):
        state_path = self.saved_policy("safe")
        self.policy_provider("claude")
        result = self.start()
        self.assertEqual(result.returncode, 0, result.stderr)
        _, configuration, functions = self.policy_config()
        binding = functions["existing_managed"](configuration["agents"]["claude"])
        poison = {key: "/different-project/" + key for key in ("BEADS_DIR", *PROJECT_SELECTORS)}
        result = self.execute_binding(binding, "--settings", '{"hooks":{"PreToolUse":[]}}',
                                      HOME="/another-account", USER="other", LOGNAME="other",
                                      ACFS_HOME="/another-account/runtime", ACFS_STATE_FILE="/another-account/state",
                                      ACFS_BIN_DIR="/another-account/bin", CLAUDE_CONFIG_DIR="/pane/private/claude",
                                      CLAUDE_CODE_OAUTH_TOKEN="fixture-static-token", **poison)
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads(self.events.read_text().splitlines()[-1])
        self.assertEqual(receipt["argv"], ["--settings", '{"hooks":{"PreToolUse":[]}}'])
        self.assertEqual(receipt["account"]["HOME"], str(self.home))
        self.assertEqual(receipt["account"]["ACFS_STATE_FILE"], str(state_path))
        self.assertEqual(receipt["account"]["ACFS_HOME"], str(REPO))
        self.assertEqual(receipt["account"]["ACFS_BIN_DIR"], str(self.bin))
        self.assertEqual(receipt["account"]["USER"], pwd.getpwuid(os.getuid()).pw_name)
        self.assertEqual(receipt["account"]["LOGNAME"], receipt["account"]["USER"])
        self.assertTrue(all(value is None for value in receipt["scope"].values()))
        self.assertIsNone(receipt["beads"])
        self.assertEqual(receipt["auth"], {"CLAUDE_CONFIG_DIR": "/pane/private/claude", "CLAUDE_CODE_OAUTH_TOKEN": "fixture-static-token"})

    def test_policy_preserves_custom_settings_and_exact_original_backup(self):
        self.saved_policy("safe")
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        original = b'''# Operator's own configuration\nprojects_base = "/custom projects"\n[agent_mail]\nenabled = false\ntoken = "fixture-secret"\n[assign]\noperator_gated_labels = ["manual", "legal"]\n[models]\ndefault_codex = "chosen-model"\n[agents]\nclaude = "claude"\n'''
        path.write_bytes(original)
        result = self.start()
        self.assertEqual(result.returncode, 0, result.stderr)
        _, data, functions = self.policy_config()
        self.assertEqual(data["agent_mail"], {"enabled": False, "token": "fixture-secret"})
        self.assertEqual(data["assign"]["operator_gated_labels"], ["manual", "legal"])
        self.assertEqual(data["models"]["default_codex"], "chosen-model")
        self.assertEqual(data["projects_base"], "/custom projects")
        self.assertFalse(functions["existing_managed"](data["agents"]["claude"])["vibe"])
        backups = list(path.parent.glob("config.toml.acfs-before-policy-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), original)
        self.assertEqual(backups[0].stat().st_mode & 0o777, 0o600)
        self.assertNotIn("fixture-secret", result.stdout + result.stderr)
        before = path.read_bytes()
        again = self.start()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(path.read_bytes(), before)
        self.assertEqual(list(path.parent.glob("config.toml.acfs-before-policy-*")), backups)

    def test_safe_custom_command_refuses_before_task_or_configuration_mutation(self):
        self.saved_policy("safe", ["agents.claude", "agents.codex", "agents.antigravity", "stack.ntm", "stack.beads_rust", "stack.beads_viewer"])
        self.enable_work([])
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        original = '[agents]\ncodex = "custom-proxy --account own codex --dangerously-bypass-approvals-and-sandbox"\n'
        path.write_text(original)
        result = self.run_bash('open_in_ntm true', "\n\n\n\nFirst feature\nyes\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("custom agents.codex is unchanged", result.stderr)
        self.assertEqual(path.read_text(), original)
        self.assertEqual(self.invocations(), [])
        self.assertEqual(self.bead_invocations(), [])
        self.assertEqual(list(path.parent.iterdir()), [path])

    def test_vibe_custom_command_is_preserved_and_safe_override_is_not_escalated(self):
        self.saved_policy("vibe")
        self.policy_provider("claude")
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        path.write_text('[agents]\nclaude = "claude"\ncodex = "custom-proxy --account chosen codex"\n')
        result = self.start()
        self.assertEqual(result.returncode, 0, result.stderr)
        _, data, functions = self.policy_config()
        self.assertEqual(data["agents"]["codex"], "custom-proxy --account chosen codex")
        binding = functions["existing_managed"](data["agents"]["claude"])
        result = self.execute_binding(binding)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.events.read_text().splitlines()[-1])["argv"], [])

    def test_native_antigravity_safe_override_is_not_escalated_by_locked_wrapper(self):
        self.saved_policy("vibe")
        functions = runpy.run_path(str(POLICY))
        command = functions["native_command"]("agy", False)
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        path.write_bytes(functions["encode_toml"](
            {"agents": {"antigravity": command}}, functions["toml_parser"]()))
        result = self.start()
        self.assertEqual(result.returncode, 0, result.stderr)
        _, data, _ = self.policy_config()
        self.assertEqual(data["agents"]["antigravity"], command)
        self.assertIsNone(functions["existing_managed"](data["agents"]["antigravity"]))
        preserved = path.read_bytes()
        calls = self.invocations()
        self.saved_policy("safe")
        result = self.start()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("custom agents.antigravity is unchanged", result.stderr)
        self.assertEqual(path.read_bytes(), preserved)
        self.assertEqual(self.invocations(), calls)

    def test_policy_validation_failure_cannot_create_first_task_or_config(self):
        self.enable_work([])
        for mode in ("false", "exit", "invalid"):
            with self.subTest(mode=mode):
                result = self.run_bash('open_in_ntm true', "\n\n\n\nFirst feature\nyes\n", POLICY_VALIDATE_MODE=mode)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(self.invocations(), [])
                self.assertEqual(self.bead_invocations(), [])
                self.assertFalse((self.home / ".config/ntm/config.toml").exists())

    def test_policy_validation_deadline_includes_descendants_holding_output(self):
        start = time.monotonic()
        result = self.start(POLICY_VALIDATE_MODE="hang")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("validation timed out", result.stderr)
        self.assertLess(time.monotonic() - start, 7)
        self.assertEqual(self.invocations(), [])
        self.assertFalse((self.home / ".config/ntm/config.toml").exists())

    def test_native_legacy_validation_envelope_is_accepted(self):
        result = self.start(POLICY_VALIDATE_MODE="legacy")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.invocations()), 1)

    def test_config_symlink_keeps_plugins_and_state_at_selected_parent(self):
        self.saved_policy("safe")
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        target = self.root / "dotfiles/config.toml"
        target.parent.mkdir()
        original = b'projects_base = "/chosen-projects"\n'
        target.write_bytes(original)
        path.symlink_to(target)
        validation = self.root / "validation.jsonl"
        result = self.start(VALIDATION_CALLS=str(validation))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(path.is_symlink())
        self.assertEqual(path.resolve(), target)
        calls = [json.loads(line) for line in validation.read_text().splitlines()]
        self.assertTrue(calls)
        self.assertTrue(all(Path(call["path"]).parent == path.parent for call in calls))
        backups = list(target.parent.glob("config.toml.acfs-before-policy-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), original)

    def test_custom_pi_alias_cannot_shadow_native_provider_in_safe_workspace(self):
        self.saved_policy("safe", ["stack.pi_agent_rust", "stack.ntm"])
        self.policy_provider("pi")
        directory = self.home / ".config/ntm/agents"
        directory.mkdir(parents=True)
        plugin = directory / "custom.toml"
        original = '[agent]\nname = "unrelated"\nalias = "Pi"\ncommand = "custom --auto-approve"\n'
        plugin.write_text(original)
        result = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false 0 0 0 0 0 0 0 1')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("shadows Pi", result.stderr)
        self.assertEqual(plugin.read_text(), original)
        self.assertEqual(self.invocations(), [])

    def test_managed_command_rejects_later_scope_removal_and_invalid_checkpoint(self):
        path = self.saved_policy("safe")
        self.policy_provider("codex")
        result = self.start()
        self.assertEqual(result.returncode, 0, result.stderr)
        _, data, functions = self.policy_config()
        binding = functions["existing_managed"](data["agents"]["codex"])
        state = json.loads(path.read_text())
        state["module_selection"]["selected_modules"].remove("agents.codex")
        path.write_text(json.dumps(state))
        result = self.execute_binding(binding)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("no longer selected", result.stderr)
        self.assertFalse(self.events.exists())
        state["target_user"] = "another-account"
        path.write_text(json.dumps(state))
        result = self.execute_binding(binding)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("does not belong", result.stderr)
        self.assertFalse(self.events.exists())

    def test_provider_launch_reuses_canonical_catalog_validation_after_checkpoint_changes(self):
        path = self.saved_policy("safe")
        self.policy_provider("codex")
        result = self.start()
        self.assertEqual(result.returncode, 0, result.stderr)
        _, data, functions = self.policy_config()
        binding = functions["existing_managed"](data["agents"]["codex"])
        state = json.loads(path.read_text())
        state["module_selection"]["selected_modules"].append("agents.not_in_the_manifest")
        path.write_text(json.dumps(state))
        result = self.execute_binding(binding)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("installed ACFS catalogue", result.stderr)
        self.assertFalse(self.events.exists())
        state["module_selection"]["selected_modules"].remove("agents.not_in_the_manifest")
        state["module_selection"]["selected_modules"].remove("stack.ntm")
        path.write_text(json.dumps(state))
        result = self.execute_binding(binding)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("NTM is no longer selected", result.stderr)
        self.assertFalse(self.events.exists())

    def test_damaged_managed_template_is_not_silently_replaced(self):
        self.saved_policy("safe")
        result = self.start()
        self.assertEqual(result.returncode, 0, result.stderr)
        path, data, functions = self.policy_config()
        data["agents"]["codex"] += " --user-custom-option"
        path.write_bytes(functions["encode_toml"](data, functions["toml_parser"]()))
        original = path.read_bytes()
        result = self.start()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("custom agents.codex is unchanged", result.stderr)
        self.assertEqual(path.read_bytes(), original)

    def test_toml_roundtrip_preserves_dates_nested_arrays_and_literal_template_delimiters(self):
        functions = runpy.run_path(str(POLICY))
        parser = functions["toml_parser"]()
        source = '''time = 07:32:00.999\ndate = 1979-05-27\nstamp = 1979-05-27T07:32:00-07:00\nvalue = nan\nnegative_zero = -0.0\n[[nested]]\nname = "literal {{not_a_template}}"\nvalues = [1, "two", { key = true }]\n'''
        data = parser.loads(source)
        encoded = functions["encode_toml"](data, parser)
        parsed = parser.loads(encoded.decode())
        self.assertTrue(functions["equivalent"](data, parsed))
        self.assertIn("{{not_a_template}}", parsed["nested"][0]["name"])

    def test_missing_previously_bound_checkpoint_cannot_restore_legacy_vibe(self):
        checkpoint = self.saved_policy("safe")
        result = self.start()
        self.assertEqual(result.returncode, 0, result.stderr)
        path, _, _ = self.policy_config()
        original = path.read_bytes()
        checkpoint.rename(checkpoint.with_suffix(".retained"))
        result = self.start()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("previously configured installation checkpoint is missing", result.stderr)
        self.assertEqual(path.read_bytes(), original)
        self.assertEqual(len(self.invocations()), 1)

    def test_safe_policy_checks_zero_count_installed_custom_provider(self):
        self.saved_policy("safe")
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        original = '[agents]\ncodex = "custom-proxy codex --yolo"\n'
        path.write_text(original)
        result = self.run_bash('newproj_start_ntm "$PROJECT" acfs-my-app false 1 0 0 0 0 0 0 0')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("custom agents.codex is unchanged", result.stderr)
        self.assertEqual(path.read_text(), original)
        self.assertEqual(self.invocations(), [])

    def test_checkpoint_and_config_template_delimiters_are_data(self):
        checkpoint = self.saved_policy("safe")
        selected = self.root / 'state {{printf "untrusted"}} \' quoted.json'
        selected.write_bytes(checkpoint.read_bytes())
        config = self.root / 'ntm {{printf "untrusted"}} \' quoted/config.toml'
        config.parent.mkdir()
        config.write_text('theme = "nord"\n')
        result = self.start(ACFS_STATE_FILE=str(selected), NTM_CONFIG=str(config))
        self.assertEqual(result.returncode, 0, result.stderr)
        functions = runpy.run_path(str(POLICY))
        data = functions["toml_parser"]().loads(config.read_text())
        command = data["agents"]["codex"]
        binding = functions["existing_managed"](command)
        self.assertEqual(binding["state"], str(selected))
        self.assertEqual(binding["home"], str(self.home))
        self.assertIn('{{shellQuote "', command)
        self.assertEqual(data["theme"], "nord")

    def prepare_swarm_policy_fixture(self, mode="safe"):
        self.saved_policy(mode)
        self.executable("agy-locked", (REPO / "scripts/lib/agy_locked.py").read_text())
        self.bin.joinpath("python3").symlink_to(sys.executable)
        self.executable("agy-real", "#!" + sys.executable + r'''
import json, os, sys
from pathlib import Path
settings = Path.home() / ".gemini/antigravity-cli/settings.json"
with open(os.environ["EVENTS"], "a") as output:
    output.write(json.dumps({"argv": sys.argv[1:],
        "model_env": os.environ.get("ACFS_AGY_MODEL"),
        "effort_env": os.environ.get("ACFS_AGY_EFFORT"),
        "settings": json.loads(settings.read_text())}) + "\n")
''')
        self.validation_calls = self.root / "validation.jsonl"
        self.env["VALIDATION_CALLS"] = str(self.validation_calls)

    def invoke_swarm_policy(self, operation="swarm-plan", expected=None, **environment):
        helper = getattr(self, "swarm_helper", POLICY)
        argv = [sys.executable, "-I", str(helper), operation,
                "--project", str(self.project), "--ntm-binary", str(self.bin / "ntm"), "--agent", "agy"]
        if expected is not None:
            argv.extend(("--expect-sha256", expected))
        result = subprocess.run(argv, cwd=self.root, env={**self.env, **environment},
                                capture_output=True, text=True, timeout=20)
        report = json.loads(result.stdout) if result.returncode == 0 else None
        return result, report

    def render_swarm_command(self, template):
        # Render the generated command's documented Go-template actions, then
        # execute that shell command rather than bypassing it with a binding.
        # Unknown actions fail this fixture instead of being silently omitted.
        values = {"Model": "Gemini 4 Neon (Medium)", "SystemPromptFile": ""}
        action = re.compile(r'{{(/\*.*?\*/|shellQuote ("(?:\\.|[^"\\])*"|\.[A-Za-z]+)|if \.[A-Za-z]+|end)}}')
        pieces, position, active = [], 0, [True]
        for token in action.finditer(template):
            literal = template[position:token.start()]
            self.assertNotIn("{{", literal)
            if active[-1]:
                pieces.append(literal)
            directive = token[1]
            if directive.startswith("if ."):
                active.append(active[-1] and bool(values[directive[4:]]))
            elif directive == "end":
                self.assertGreater(len(active), 1)
                active.pop()
            elif directive.startswith("shellQuote ") and active[-1]:
                argument = token[2]
                value = values[argument[1:]] if argument.startswith(".") else json.loads(argument)
                pieces.append(shlex.quote(value))
            position = token.end()
        self.assertEqual(active, [True])
        self.assertNotIn("{{", template[position:])
        pieces.append(template[position:])
        return "".join(pieces)

    def test_swarm_plan_is_deterministic_and_read_only_with_missing_default_config(self):
        self.prepare_swarm_policy_fixture()
        before = sorted(str(path) for path in self.root.rglob("*"))
        result, report = self.invoke_swarm_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIsNone(report["preview_config_path"])
        self.assertIsNone(report["policy"]["source"]["file"])
        self.assertFalse(Path(report["config_path"]).exists())
        again, repeated = self.invoke_swarm_policy()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(repeated, report)
        self.assertEqual(sorted(str(path) for path in self.root.rglob("*")), before)
        self.assertFalse(self.validation_calls.exists())
        self.assertEqual(self.invocations(), [])

    def test_swarm_can_review_an_explicit_retained_snapshot_with_a_fresh_guard(self):
        self.prepare_swarm_policy_fixture()
        result, report = self.invoke_swarm_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        result, _ = self.invoke_swarm_policy("swarm-materialize", report["sha256"])
        self.assertEqual(result.returncode, 0, result.stderr)
        snapshot = Path(report["config_path"])
        original = snapshot.read_bytes()
        result, reviewed = self.invoke_swarm_policy(NTM_CONFIG=str(snapshot))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(reviewed["preview_config_path"], str(snapshot))
        self.assertNotEqual(reviewed["sha256"], report["sha256"])
        self.assertEqual(reviewed["policy"]["bindings"]["agy"]["style"], "agy-swarm")
        self.assertEqual(reviewed["policy"]["bindings"]["agy"]["swarm"]["model"], reviewed["policy"]["model"])
        self.assertEqual(snapshot.read_bytes(), original)
        self.assertFalse(Path(reviewed["config_path"]).exists())

    def test_swarm_snapshot_preserves_original_symlink_settings_and_reuses_private_file(self):
        self.prepare_swarm_policy_fixture()
        original = self.home / ".config/ntm/config.toml"
        original.parent.mkdir(parents=True)
        source = self.root / "dotfiles.toml"
        contents = ('# operator bytes remain exact\n'
                    '[models]\ndefault_antigravity = "operator-choice"\n'
                    '[agents]\nantigravity = "agy-locked"\ncodex = "custom-codex --chosen"\n'
                    '[agent_mail]\nenabled = false\ntoken = "fixture-secret"\n')
        source.write_text(contents)
        original.symlink_to(source)
        result, report = self.invoke_swarm_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        snapshot = Path(report["config_path"])
        self.assertEqual(snapshot.parent, original.parent)
        self.assertEqual(report["preview_config_path"], str(original))
        for _ in range(2):
            result, actual = self.invoke_swarm_policy("swarm-materialize", report["sha256"])
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(actual, report)
        self.assertTrue(original.is_symlink())
        self.assertEqual(original.resolve(), source)
        self.assertEqual(source.read_text(), contents)
        self.assertEqual(snapshot.stat().st_mode & 0o777, 0o600)
        self.assertEqual(sorted(original.parent.iterdir()), sorted([original, snapshot]))
        functions = runpy.run_path(str(POLICY))
        config = functions["toml_parser"]().loads(snapshot.read_text())
        self.assertEqual(config["agents"]["codex"], "custom-codex --chosen")
        self.assertEqual(config["agent_mail"], {"enabled": False, "token": "fixture-secret"})
        self.assertEqual(config["models"]["default_antigravity"], report["policy"]["model"])
        self.assertEqual(functions["existing_managed"](config["agents"]["antigravity"])["style"], "agy-swarm")
        self.assertNotIn("fixture-secret", result.stdout + result.stderr)
        validations = self.validation_calls.read_bytes()
        before = snapshot.stat()
        result, verified = self.invoke_swarm_policy("swarm-verify", report["sha256"])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(verified, report)
        self.assertEqual(self.validation_calls.read_bytes(), validations)
        self.assertEqual((snapshot.stat().st_ino, snapshot.stat().st_mtime_ns),
                         (before.st_ino, before.st_mtime_ns))

    def test_swarm_materialize_requires_review_and_refuses_changed_config_before_write(self):
        self.prepare_swarm_policy_fixture()
        original = self.home / ".config/ntm/config.toml"
        original.parent.mkdir(parents=True)
        original.write_text('theme = "nord"\n')
        result, report = self.invoke_swarm_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        result, _ = self.invoke_swarm_policy("swarm-materialize", "0" * 64)
        self.assertNotEqual(result.returncode, 0)
        original.write_text('theme = "other"\n')
        result, _ = self.invoke_swarm_policy("swarm-materialize", report["sha256"])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("changed since review", result.stderr)
        self.assertEqual(list(original.parent.iterdir()), [original])
        self.assertFalse(self.validation_calls.exists())

    def test_swarm_snapshot_corruption_is_retained_and_never_overwritten(self):
        self.prepare_swarm_policy_fixture()
        result, report = self.invoke_swarm_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        result, _ = self.invoke_swarm_policy("swarm-materialize", report["sha256"])
        self.assertEqual(result.returncode, 0, result.stderr)
        snapshot = Path(report["config_path"])
        snapshot.write_text('theme = "tampered"\n')
        validations = self.validation_calls.read_bytes()
        for operation in ("swarm-verify", "swarm-materialize"):
            result, _ = self.invoke_swarm_policy(operation, report["sha256"])
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("not overwritten", result.stderr)
            self.assertEqual(snapshot.read_text(), 'theme = "tampered"\n')
        self.assertEqual(self.validation_calls.read_bytes(), validations)

    def test_swarm_custom_and_damaged_commands_are_refused_without_snapshot(self):
        self.prepare_swarm_policy_fixture()
        path = self.home / ".config/ntm/config.toml"
        path.parent.mkdir(parents=True)
        functions = runpy.run_path(str(POLICY))
        for command in ("custom agy --model chosen", functions["native_command"]("agy", False)):
            with self.subTest(command=command):
                path.write_bytes(functions["encode_toml"](
                    {"agents": {"antigravity": command}}, functions["toml_parser"]()))
                original = path.read_bytes()
                result, _ = self.invoke_swarm_policy()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("custom agents.antigravity", result.stderr)
                self.assertEqual(path.read_bytes(), original)
                self.assertEqual(list(path.parent.iterdir()), [path])
        self.assertFalse(self.validation_calls.exists())

    def test_swarm_explicit_missing_config_is_not_silently_defaulted(self):
        self.prepare_swarm_policy_fixture()
        selected = self.root / "missing/config.toml"
        result, _ = self.invoke_swarm_policy(NTM_CONFIG=str(selected))
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(selected.parent.exists())
        self.assertFalse(self.validation_calls.exists())

    def test_swarm_writable_snapshot_parent_is_refused_without_publishing(self):
        self.prepare_swarm_policy_fixture()
        directory = self.home / ".config/ntm"
        directory.mkdir(parents=True)
        result, report = self.invoke_swarm_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        directory.chmod(0o777)
        for operation, expected in (("swarm-plan", None), ("swarm-materialize", report["sha256"]),
                                    ("swarm-verify", report["sha256"])):
            with self.subTest(operation=operation):
                result, _ = self.invoke_swarm_policy(operation, expected)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("not be group/other writable", result.stderr)
                self.assertEqual(list(directory.iterdir()), [])
        self.assertFalse(self.validation_calls.exists())

    def test_swarm_native_validation_failure_retains_one_reusable_snapshot(self):
        self.prepare_swarm_policy_fixture()
        result, report = self.invoke_swarm_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        result, _ = self.invoke_swarm_policy("swarm-materialize", report["sha256"], POLICY_VALIDATE_MODE="false")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("NTM rejected", result.stderr)
        snapshot = Path(report["config_path"])
        self.assertTrue(snapshot.exists())
        self.assertFalse((snapshot.parent / "config.toml").exists())
        original = snapshot.read_bytes()
        result, repeated = self.invoke_swarm_policy("swarm-materialize", report["sha256"])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(repeated, report)
        self.assertEqual(snapshot.read_bytes(), original)
        self.assertEqual(list(snapshot.parent.iterdir()), [snapshot])

    def test_swarm_rendered_command_pins_native_model_and_preserves_safe_mode(self):
        self.prepare_swarm_policy_fixture()
        prefs = self.home / ".config/acfs/agy.json"
        prefs.parent.mkdir(parents=True)
        preferences = {"model": "Gemini 4 Neon (Low)", "effort": "low", "allowCallerModel": True}
        prefs.write_text(json.dumps(preferences))
        result, report = self.invoke_swarm_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        result, _ = self.invoke_swarm_policy("swarm-materialize", report["sha256"])
        self.assertEqual(result.returncode, 0, result.stderr)
        functions = runpy.run_path(str(POLICY))
        config = functions["toml_parser"]().loads(Path(report["config_path"]).read_text())
        rendered = self.render_swarm_command(config["agents"]["antigravity"])
        launch_env = {**self.env, "ACFS_AGY_MODEL": "Gemini 4 Carbon", "ACFS_AGY_EFFORT": "low", "MODE": "vibe"}
        native = subprocess.run([BASH, "--noprofile", "--norc", "-p", "-c", rendered],
                                cwd=self.project, env=launch_env, text=True, capture_output=True, timeout=10)
        self.assertEqual(native.returncode, 0, native.stderr)
        received = json.loads(self.events.read_text().splitlines()[-1])
        self.assertEqual(received["argv"], ["--model", report["policy"]["model"], "--sandbox"])
        self.assertEqual(received["model_env"], report["policy"]["model"])
        self.assertEqual(received["effort_env"], "xhigh")
        self.assertEqual(received["settings"]["model"], report["policy"]["model"])
        self.assertEqual(received["settings"]["toolPermission"], "request-review")
        self.assertEqual(json.loads(prefs.read_text()), preferences)
        before = self.events.read_bytes()
        denied = subprocess.run([BASH, "--noprofile", "--norc", "-p", "-c", rendered + " --mode=auto"],
                                cwd=self.project, env=launch_env, text=True, capture_output=True, timeout=10)
        self.assertNotEqual(denied.returncode, 0)
        self.assertIn("safe installations", denied.stderr)
        self.assertEqual(self.events.read_bytes(), before)
        ordinary = dict(report["policy"]["binding"], style="agy")
        ordinary.pop("swarm")
        result = self.execute_binding(ordinary)
        self.assertEqual(result.returncode, 0, result.stderr)
        # The saved name is the one from before agy 1.6.4, which agy_locked.py translates.
        self.assertEqual(json.loads(self.events.read_text().splitlines()[-1])["argv"],
                         ["--model", "Gemini Neon (Low)", "--sandbox"])

    def test_swarm_rendered_command_rejects_reviewed_code_drift_at_exec_boundary(self):
        self.prepare_swarm_policy_fixture()
        checkpoint = self.acfs / "state.json"
        state = json.loads(checkpoint.read_text())
        state.pop("module_selection")
        checkpoint.write_text(json.dumps(state))
        library = self.root / "retained-runtime/scripts/lib"
        library.mkdir(parents=True)
        for name in ("ntm_policy.py", "agy_model_guard.sh", "agy_locked.py", "state.sh"):
            shutil.copyfile(REPO / "scripts/lib" / name, library / name)
        self.swarm_helper = library / "ntm_policy.py"
        self.env["POLICY_HELPER"] = str(self.swarm_helper)
        result, report = self.invoke_swarm_policy()
        self.assertEqual(result.returncode, 0, result.stderr)
        result, _ = self.invoke_swarm_policy("swarm-materialize", report["sha256"])
        self.assertEqual(result.returncode, 0, result.stderr)
        functions = runpy.run_path(str(POLICY))
        config = functions["toml_parser"]().loads(Path(report["config_path"]).read_text())
        rendered = self.render_swarm_command(config["agents"]["antigravity"])
        changes = ((library / "agy_model_guard.sh",),
                   (self.bin / "agy-locked", library / "agy_locked.py"),
                   (self.bin / "agy-real",), (self.swarm_helper,))
        for paths in changes:
            with self.subTest(component=paths[0].name):
                originals = {path: path.read_bytes() for path in paths}
                for path, contents in originals.items():
                    changed = contents + b"\n# changed after approved snapshot\n"
                    if path.name == "agy_model_guard.sh":
                        changed = changed.replace(
                            ('AGY_REQUIRED_MODEL="' + report["policy"]["model"] + '"').encode(),
                            b'AGY_REQUIRED_MODEL="unreviewed-model"')
                    path.write_bytes(changed)
                result = subprocess.run([BASH, "--noprofile", "--norc", "-p", "-c", rendered],
                    cwd=self.project, env=self.env, text=True, capture_output=True, timeout=10)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("changed since review", result.stderr)
                self.assertFalse(self.events.exists())
                for path, contents in originals.items():
                    path.write_bytes(contents)
        result = subprocess.run([BASH, "--noprofile", "--norc", "-p", "-c", rendered],
            cwd=self.project, env=self.env, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.events.read_text())["argv"],
                         ["--model", report["policy"]["model"], "--sandbox"])

if __name__ == "__main__":
    unittest.main(verbosity=2)
