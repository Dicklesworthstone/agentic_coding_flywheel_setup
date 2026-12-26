"""Execute the real launch CLI against native-process contract fixtures."""
import hashlib
import json
import os
from pathlib import Path
import pwd
import shlex
import shutil
import stat
import subprocess
import tempfile
import unittest

from test_swarm_plan_admission import healthy_capacity, healthy_status

SCRIPT = Path(__file__).resolve().parents[2] / "scripts/lib/swarm_launch.sh"


def install_launch_policy(root, lib, bin_dir, environment):
    """Use installed policy code with inert provider executables and no logins."""
    for name in ("ntm_policy.py", "agy_model_guard.sh", "agy_locked.py", "state.sh"):
        shutil.copyfile(SCRIPT.with_name(name), lib / name)
    generated = lib.parent / "generated"
    generated.mkdir(exist_ok=True)
    shutil.copyfile(SCRIPT.parent.parent / "generated/manifest_index.sh", generated / "manifest_index.sh")
    shutil.copyfile(SCRIPT.with_name("agy_locked.py"), bin_dir / "agy-locked")
    (bin_dir / "agy-locked").chmod(0o755)
    (bin_dir / "agy-real").write_text("#!/bin/sh\nexit 91\n")
    (bin_dir / "agy-real").chmod(0o755)
    for provider in ("claude", "codex"):
        executable = bin_dir / provider
        executable.write_text("#!/usr/bin/env python3\nimport json, sys\nprint(json.dumps(sys.argv[1:]))\n")
        executable.chmod(0o755)
    home = root / "home"
    state = home / ".acfs/state.json"
    state.parent.mkdir(parents=True)
    user = pwd.getpwuid(os.geteuid()).pw_name
    state.write_text(json.dumps({"target_home": str(home), "target_user": user,
        "bin_dir": str(bin_dir), "mode": "safe", "module_selection": {
            "schema_version": 1, "selected_modules": ["agents.antigravity", "agents.claude", "agents.codex", "stack.ntm"]}}))
    config = home / ".config/ntm/config.toml"
    config.parent.mkdir(parents=True)
    config.write_text('[agents]\nantigravity = "agy-locked"\n'
                      '[models]\ndefault_antigravity = "operator-choice"\n')
    environment.update(HOME=str(home), TARGET_HOME=str(home), TARGET_USER=user,
                       ACFS_STATE_FILE=str(state), ACFS_HOME=str(state.parent))
    for name in ("NTM_CONFIG", "XDG_CONFIG_HOME"):
        environment.pop(name, None)
    return config, state

FIXTURE = r'''#!/usr/bin/env python3
import json, os, pathlib, sys
root = pathlib.Path(os.environ["LAUNCH_TEST_ROOT"])
name, args = pathlib.Path(sys.argv[0]).name, sys.argv[1:]
mode = os.environ.get("LAUNCH_TEST_MODE", "ok")
assert pathlib.Path.cwd() == root / "repo"
with (root / "calls").open("a") as f:
    f.write(json.dumps([name, args]) + "\n")
def flag(prefix):
    return next(a[len(prefix):] for a in args if a.startswith(prefix))
if name == "swarm_plan.sh":
    count = int(args[args.index("--agents") + 1])
    workload = args[args.index("--workload") + 1]
    status = "warn" if mode in ("warn", "wait", "scale") else "fail" if mode == "blocked" else "pass"
    code = {"pass": 0, "warn": 1, "fail": 2}[status]
    response = {"schema_version": 1, "status": status, "exit_code": code, "requested_agents": count,
        "workload": workload, "recommendation": "block" if status == "fail" else "launch_with_review" if status == "warn" else "launch",
        "safe_agents": 32, "recommended_agents": 24,
        "quiesce_advisory": {"recommendation": "wait" if mode == "wait" else "scale_down" if mode == "scale" else "proceed"},
        "checks": [{"id": "host_capacity", "status": status}]}
    if mode == "over-capacity": response["recommended_agents"] = 1
    if mode == "wrong-count": response["requested_agents"] += 1
    if mode == "invalid-checks": response["checks"] = []
    if mode == "mismatched-code": code = 1
    if mode == "bad-plan":
        print('sensitive-probe-output'); sys.exit(0)
    print(json.dumps(response)); sys.exit(code)
if name == "ntm":
    if args[-3:] == ["--json", "config", "validate"]:
        assert args[:1] == ["--config"] and len(args) == 5
        assert pathlib.Path(args[1]).is_file()
        print('{"success":true,"valid":true}'); sys.exit(0)
    assert "--spawn-safety" in args and "--spawn-no-user" in args and "--spawn-wait" in args
    assert "--timeout=60s" in args and "--robot-format=json" in args
    assert not any("assign-work" in a or "robot-send" in a for a in args)
    assert flag("--spawn-dir=") == str(root / "repo")
    session = flag("--robot-spawn=")
    types = ["claude"] * int(flag("--spawn-cc=")) + ["codex"] * int(flag("--spawn-cod="))
    types += ["antigravity"] * int(next((a.split("=", 1)[1] for a in args if a.startswith("--spawn-agy=")), "0"))
    dry = "--dry-run" in args
    agents = [{"pane": "0." + str(i), "type": kind, "ready": not dry, "title": "unused"} for i, kind in enumerate(types)]
    response = {"success": True, "session": session, "working_dir": str(root / "repo"),
        "admission": {"decision": "admit"}, "agents": [] if dry else agents}
    if dry:
        if mode == "existing-session": print('{"success":false}'); sys.exit(1)
        response.update(dry_run=True, would_create=agents)
        if mode == "unsupported": print('unknown flag --spawn-safety', file=sys.stderr); sys.exit(2)
        if mode == "ntm-defer": response["admission"]["decision"] = "defer"
        if mode == "no-ntm-admission": del response["admission"]
        if mode == "extra-agent": response["would_create"].append({"pane":"0.9","type":"codex"})
        if mode == "wrong-project": response["working_dir"] = str(root)
        if mode == "different-project-key": response["effective_project_key"] = str(root)
        if mode == "bad-mix": agents[-1]["type"] = "claude"
        if mode == "dup-pane": agents[-1]["pane"] = agents[0]["pane"]
        if mode == "agy-type-alias": agents[-1]["type"] = "agy"
        if mode in ("tamper-snapshot", "tamper-policy", "tamper-provider") and "--config" in args:
            config = pathlib.Path(args[args.index("--config") + 1])
            if config.name.startswith(".acfs-swarm-"):
                if mode == "tamper-snapshot":
                    config.write_text(config.read_text() + "# changed after admission\n")
                elif mode == "tamper-policy":
                    state = pathlib.Path(os.environ["ACFS_STATE_FILE"])
                    value = json.loads(state.read_text())
                    value["mode"] = "vibe" if value["mode"] == "safe" else "safe"
                    state.write_text(json.dumps(value))
                else:
                    provider = root / "bin/claude"
                    provider.write_text(provider.read_text() + "# changed after admission\n")
    else:
        # The caller must have published a durable private intent before spawning.
        intent = root / "intent.json"
        assert intent.exists() and (intent.stat().st_mode & 0o077) == 0
        assert json.loads(intent.read_text())["request"]["session"] == session
        policy = json.loads(intent.read_text())["request"]["launch_policy"]
        assert args[:2] == ["--config", policy["config_path"]]
        assert policy["policy"]["providers"] == sorted({"agy" if kind == "antigravity" else kind for kind in types})
        config = pathlib.Path(policy["config_path"])
        assert config.stat().st_mode & 0o777 == 0o600
        if "antigravity" in types:
            assert "agy-swarm" in config.read_text()
        (root / "spawned").write_text(json.dumps(agents))
        if mode == "lost-response": print('private-provider-message', file=sys.stderr); sys.exit(1)
        if mode == "not-ready": agents[0]["ready"] = False
        if mode == "failed-spawn": response["success"] = False
        if mode == "malformed-spawn": print('unparseable-private-output'); sys.exit(0)
    print(json.dumps(response)); sys.exit(0)
assert name == "tmux" and args[:3] == ["display-message", "-p", "-t"]
assert (root / "spawned").exists()
target = args[3]
if target.startswith("="):
    assert target.startswith("=project:0.")
    index = int(target.rsplit(".", 1)[1])
else:
    assert target.startswith("%")
    index = int(target[1:]) - 42
agents = json.loads((root / "spawned").read_text())
kind = agents[index]["type"]
if kind == "antigravity":
    kind = os.environ.get("AGY_FOREGROUND", "agy-real")
if mode == "shell-pane": kind = "bash"
cwd = str(root if mode == "pane-wrong-repo" else root / "repo")
server = "999" if mode == "replaced-server" else "500"
pane = "%42" if mode == "aliased-panes" else "%" + str(42 + index)
print("\t".join(["project", "$1", "123456", pane, str(1000 + index), server, cwd, "0", kind]))
'''


class LaunchTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="acfs-launch-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.repo = self.root / "repo"
        self.repo.mkdir()
        self.lib = self.root / "lib"
        self.lib.mkdir()
        self.bin = self.root / "bin"
        self.bin.mkdir()
        if Path("/usr/bin/python3").is_file():
            (self.bin / "python3").symlink_to("/usr/bin/python3")
        self.script = self.lib / "swarm_launch.sh"
        shutil.copyfile(SCRIPT, self.script)
        # The planner is a Bash entrypoint like production; a native fixture
        # implements its contract while all launcher code is copied unchanged.
        for path in (self.bin / "ntm", self.bin / "tmux", self.bin / "swarm_plan.sh"):
            path.write_text(FIXTURE)
            path.chmod(0o755)
        (self.lib / "swarm_plan.sh").write_text('#!/usr/bin/env bash\nexec "' + str(self.bin / "swarm_plan.sh") + '" "$@"\n')
        self.env = dict(os.environ, PATH=str(self.bin) + os.pathsep + os.environ["PATH"], LAUNCH_TEST_ROOT=str(self.root))
        self.config, self.state = install_launch_policy(self.root, self.lib, self.bin, self.env)
        self.receipt = self.root / "intent.json"
        self.args = ["bash", str(self.script), "--repo", str(self.repo), "--session", "project",
            "--agent", "BlueLake:codex", "--agent", "RedFox:claude", "--receipt", str(self.receipt)]

    def calls(self):
        path = self.root / "calls"
        return [json.loads(s) for s in path.read_text().splitlines()] if path.exists() else []

    def count_spawns(self):
        return sum(name == "ntm" and "--dry-run" not in argv
                   and any(arg.startswith("--robot-spawn=") for arg in argv) for name, argv in self.calls())

    def antigravity(self):
        self.args = ["bash", str(self.script), "--repo", str(self.repo), "--session", "project",
            "--agent", "NeonOne:agy", "--agent", "BlueLake:codex", "--agent", "RedFox:claude",
            "--agent", "NeonTwo:antigravity", "--receipt", str(self.receipt)]

    def invoke_antigravity(self, mode="ok", approval=None, extra=()):
        args = [*self.args, *extra]
        if approval is not None:
            args.extend(("--launch", "--expect-sha256", approval))
        result = subprocess.run(args, env=dict(self.env, LAUNCH_TEST_MODE=mode),
            capture_output=True, text=True, timeout=20)
        self.assertEqual(result.stderr, "", result.stderr)
        return result.returncode, json.loads(result.stdout)

    def install_real_planner(self, status, capacity=None):
        # These launch cases request two agents; keep existing sessions from
        # independently requiring scale-down before evaluating memory pressure.
        status["probes"]["ntm"]["tmux_session_count"] = 0
        shutil.copyfile(SCRIPT.with_name("swarm_plan.sh"), self.lib / "swarm_plan.sh")
        for name, snapshot in (("swarm_status.sh", status),
                               ("capacity.sh", healthy_capacity() if capacity is None else capacity)):
            collector = self.lib / name
            collector.write_text("#!/usr/bin/env bash\n"
                + "printf '%s\\n' '" + json.dumps([name, []]) + "' >> \"$LAUNCH_TEST_ROOT/calls\"\n"
                + "cat <<'JSON'\n" + json.dumps(snapshot) + "\nJSON\n", encoding="utf-8")
        self.env.update(ACFS_SWARM_STATUS_SCRIPT=str(self.lib / "swarm_status.sh"),
                        ACFS_SWARM_CAPACITY_SCRIPT=str(self.lib / "capacity.sh"))

    def invoke(self, mode="ok", extra=(), launch=False):
        request = {"repo": str(self.repo), "session": "project", "agents": [
            {"agent_name": "BlueLake", "agent_type": "codex"}, {"agent_name": "RedFox", "agent_type": "claude"}],
            "receipt": str(self.receipt), "profile": "balanced", "workload": "standard", "accept_warnings": "--accept-warnings" in extra}
        args = [*self.args]
        if launch:
            if self.receipt.exists() or self.receipt.is_symlink():
                try:
                    request = json.loads(self.receipt.read_text())["request"]
                except (ValueError, KeyError, TypeError):
                    pass  # The real launcher must reject the retained invalid file.
            else:
                # Collect review evidence without planner/NTM probes, preserving
                # each test's exact command-count and fail-before-probe checks.
                python = shutil.which("python3", path=self.env["PATH"])
                policy = subprocess.run([python, "-I", str(self.lib / "ntm_policy.py"), "swarm-plan",
                    "--project", str(self.repo), "--ntm-binary", str(self.bin / "ntm"),
                    "--agent", "claude", "--agent", "codex"], env=self.env, cwd=self.repo,
                    capture_output=True, text=True, timeout=15)
                if policy.returncode == 0:
                    request["launch_policy"] = json.loads(policy.stdout)
            encoded = (json.dumps({"schema": "acfs.swarm-launch.v1", "request": request}, sort_keys=True,
                ensure_ascii=True, indent=2) + "\n").encode()
            args.extend(("--launch", "--expect-sha256", hashlib.sha256(encoded).hexdigest()))
        result = subprocess.run([*args, *extra], env=dict(self.env, LAUNCH_TEST_MODE=mode),
            capture_output=True, text=True, timeout=15)
        self.assertEqual(result.stderr, "", result.stderr)
        return result.returncode, json.loads(result.stdout)

    def test_every_requested_provider_is_required_by_saved_selection(self):
        for mixed in (False, True):
            for omitted in ("agents.claude", "agents.codex", "stack.ntm"):
                with self.subTest(mixed=mixed, omitted=omitted), LaunchTests() as case:
                    if mixed:
                        case.antigravity()
                    state = json.loads(case.state.read_text())
                    state["module_selection"]["selected_modules"].remove(omitted)
                    case.state.write_text(json.dumps(state))
                    code, report = case.invoke_antigravity()
                    self.assertEqual(code, 2, report)
                    self.assertEqual(case.calls(), [])
                    self.assertFalse(case.receipt.exists())
                    self.assertEqual(list(case.config.parent.glob(".acfs-swarm-*.toml")), [])

    def test_claude_codex_launch_rejects_malformed_and_foreign_checkpoint_before_probes(self):
        for invalid in ("malformed", "foreign-user", "foreign-home", "mode", "unknown-module"):
            with self.subTest(invalid=invalid), LaunchTests() as case:
                state = json.loads(case.state.read_text())
                if invalid == "malformed":
                    case.state.write_text("{broken")
                else:
                    if invalid == "foreign-user":
                        state["target_user"] = "another_account"
                    elif invalid == "foreign-home":
                        state["target_home"] = str(case.root / "foreign")
                    elif invalid == "mode":
                        state["mode"] = "unrecognized"
                    else:
                        state["module_selection"]["selected_modules"].append("agents.unknown")
                    case.state.write_text(json.dumps(state))
                code, report = case.invoke()
                self.assertEqual(code, 2, report)
                self.assertEqual(case.calls(), [])
                self.assertFalse(case.receipt.exists())

    def test_ambiguous_and_unsupported_checkpoints_block_preview_and_existing_panes(self):
        # A pane in an existing tmux session may start after the reviewed
        # checkpoint changes. It must enforce the same rules as a fresh review.
        original = self.state.read_text()
        code, preview = self.invoke()
        self.assertEqual(code, 0, preview)
        binding = preview["request"]["launch_policy"]["policy"]["bindings"]["codex"]
        calls = self.calls()
        config = self.config.read_bytes()
        missing_mode = json.loads(original)
        missing_mode.pop("mode")
        cases = {
            "future schema": '{"schema_version":99,' + original[1:],
            "boolean schema": '{"schema_version":true,' + original[1:],
            "missing mode": json.dumps(missing_mode),
            "duplicate mode": original[:-1] + ',"mode":"vibe"}',
            "duplicate identity": '{"target_user":"other",' + original[1:],
            "duplicate selection": '{"module_selection":{},' + original[1:],
            "nested duplicate": original.replace('"selected_modules":',
                '"selected_modules":["stack.ntm"],"selected_modules":'),
        }
        for name, raw in cases.items():
            with self.subTest(case=name):
                self.state.write_text(raw)
                code, report = self.invoke()
                self.assertEqual(code, 2, report)
                self.assertEqual(self.calls(), calls)
                self.assertFalse(self.receipt.exists())
                self.assertEqual(self.config.read_bytes(), config)
                process = subprocess.run([binding["python"], "-I", binding["helper"], "launch",
                    "--binding", json.dumps(binding), "--", "--version"], env=self.env,
                    cwd=self.repo, text=True, capture_output=True, timeout=10)
                self.assertNotEqual(process.returncode, 0, process.stdout)
                self.assertEqual(process.stdout, "")
                self.assertIn("checkpoint", process.stderr)
                self.assertEqual(self.state.read_text(), raw)

    def test_no_antigravity_request_needs_no_antigravity_runtime(self):
        for path in (self.lib / "agy_model_guard.sh", self.lib / "agy_locked.py",
                     self.bin / "agy-locked", self.bin / "agy-real"):
            path.rename(path.with_name(path.name + ".retained"))
        code, report = self.invoke(launch=True)
        self.assertEqual((code, report["status"]), (0, "ready"), report)
        policy = report["request"]["launch_policy"]["policy"]
        self.assertEqual(policy["providers"], ["claude", "codex"])
        self.assertEqual(sorted(policy["bindings"]), ["claude", "codex"])
        self.assertNotIn("guard", policy)
        self.assertEqual(self.count_spawns(), 1)

    def test_safe_and_vibe_permissions_apply_to_all_requested_provider_bindings(self):
        import runpy
        flags = {"claude": "--dangerously-skip-permissions",
                 "codex": "--dangerously-bypass-approvals-and-sandbox"}
        for mixed in (False, True):
            for mode in ("safe", "vibe"):
                with self.subTest(mixed=mixed, mode=mode), LaunchTests() as case:
                    if mixed:
                        case.antigravity()
                    state = json.loads(case.state.read_text())
                    state["mode"] = mode
                    case.state.write_text(json.dumps(state))
                    case.config.write_text('[agents]\nantigravity = "agy-locked"\n'
                        'claude = "claude --dangerously-skip-permissions"\n'
                        'codex = "codex --dangerously-bypass-approvals-and-sandbox"\n')
                    original = case.config.read_bytes()
                    code, preview = case.invoke_antigravity()
                    self.assertEqual(code, 0, preview)
                    code, report = case.invoke_antigravity(approval=preview["review_sha256"])
                    self.assertEqual((code, report["status"]), (0, "ready"), report)
                    evidence = report["request"]["launch_policy"]
                    helper = runpy.run_path(str(case.lib / "ntm_policy.py"))
                    snapshot = helper["toml_parser"]().loads(Path(evidence["config_path"]).read_text())
                    self.assertEqual(evidence["policy"]["mode"], mode)
                    for provider, flag in flags.items():
                        binding = helper["existing_managed"](snapshot["agents"][provider])
                        self.assertEqual(binding, evidence["policy"]["bindings"][provider])
                        # Execute the actual managed dispatcher into an inert
                        # local executable and inspect argv, never a real agent.
                        process = subprocess.run([binding["python"], "-I", binding["helper"], "launch",
                            "--binding", json.dumps(binding), "--", "--version"], env=case.env,
                            cwd=case.repo, text=True, capture_output=True, timeout=10)
                        self.assertEqual(process.returncode, 0, process.stderr)
                        self.assertEqual(json.loads(process.stdout),
                                         ([flag] if mode == "vibe" else []) + ["--version"])
                    self.assertEqual(case.config.read_bytes(), original)

    def test_system_only_checkpoint_governs_swarm_launch_and_pane_permissions(self):
        system = self.root / "system checkpoint.json"
        self.state.rename(system)
        self.env.pop("ACFS_STATE_FILE")
        self.env["ACFS_SYSTEM_STATE_FILE"] = str(system)
        original = system.read_bytes()
        state = json.loads(original)
        state["module_selection"]["selected_modules"].remove("agents.codex")
        system.write_text(json.dumps(state))
        code, _ = self.invoke()
        self.assertEqual(code, 2)
        self.assertEqual(self.calls(), [])
        self.assertFalse(self.receipt.exists())

        system.write_bytes(original)
        code, preview = self.invoke()
        self.assertEqual(code, 0, preview)
        policy = preview["request"]["launch_policy"]["policy"]
        self.assertEqual(policy["mode"], "safe")
        binding = policy["bindings"]["codex"]
        self.assertEqual(binding["state"], str(system))
        self.assertFalse(binding["legacy"])
        code, launched = self.invoke_antigravity(approval=preview["review_sha256"])
        self.assertEqual((code, launched["status"]), (0, "ready"), launched)
        probe = subprocess.run([binding["python"], "-I", binding["helper"], "launch",
            "--binding", json.dumps(binding), "--", "--version"], env=self.env, cwd=self.repo,
            text=True, capture_output=True, timeout=10)
        self.assertEqual(probe.returncode, 0, probe.stderr)
        self.assertEqual(json.loads(probe.stdout), ["--version"])

        # The pane may start after the operator writes a higher-priority
        # account checkpoint. An old snapshot cannot override that choice.
        self.state.write_text(json.dumps(state))
        delayed = subprocess.run([binding["python"], "-I", binding["helper"], "launch",
            "--binding", json.dumps(binding), "--", "--version"], env=dict(self.env,
                ACFS_STATE_FILE=str(system), ACFS_SYSTEM_STATE_FILE=str(self.root / "stale pane override")),
            cwd=self.repo, text=True, capture_output=True, timeout=10)
        self.assertNotEqual(delayed.returncode, 0)
        self.assertEqual(delayed.stdout, "")
        self.assertIn("checkpoint changed", delayed.stderr)

    def test_explicit_swarm_checkpoint_stays_pinned_when_a_default_exists(self):
        explicit = self.root / "explicit.json"
        explicit.write_bytes(self.state.read_bytes())
        self.state.write_text("{broken")
        self.env["ACFS_STATE_FILE"] = str(explicit)
        code, preview = self.invoke()
        self.assertEqual(code, 0, preview)
        binding = preview["request"]["launch_policy"]["policy"]["bindings"]["codex"]
        self.assertEqual(binding["state"], str(explicit))
        probe = subprocess.run([binding["python"], "-I", binding["helper"], "launch",
            "--binding", json.dumps(binding), "--", "--version"], env=self.env, cwd=self.repo,
            text=True, capture_output=True, timeout=10)
        self.assertEqual(probe.returncode, 0, probe.stderr)
        self.assertEqual(json.loads(probe.stdout), ["--version"])

    def test_swarm_prefers_account_checkpoint_without_falling_through_invalid_policy(self):
        runtime = self.root / "separate runtime"
        runtime.mkdir()
        fallback = runtime / "state.json"
        state = json.loads(self.state.read_bytes())
        fallback.write_text(json.dumps(dict(state, mode="vibe")))
        self.env.pop("ACFS_STATE_FILE")
        self.env.update(ACFS_HOME=str(runtime), ACFS_SYSTEM_STATE_FILE=str(self.root / "no system state"))
        code, preview = self.invoke()
        self.assertEqual(code, 0, preview)
        self.assertEqual(preview["request"]["launch_policy"]["policy"]["mode"], "safe")
        previous_calls = self.calls()
        self.state.write_text("{broken")
        code, _ = self.invoke()
        self.assertEqual(code, 2)
        self.assertEqual(self.calls(), previous_calls)
        self.state.rename(self.state.with_name("retained.json"))
        self.state.symlink_to(self.root / "missing")
        code, _ = self.invoke()
        self.assertEqual(code, 2)
        self.assertEqual(self.calls(), previous_calls)

    def test_missing_canonical_checkpoint_preserves_legacy_vibe(self):
        self.state.rename(self.state.with_name("state.retained.json"))
        code, report = self.invoke()
        self.assertEqual(code, 0, report)
        policy = report["request"]["launch_policy"]["policy"]
        self.assertEqual(policy["mode"], "vibe")
        self.assertTrue(all(binding["legacy"] for binding in policy["bindings"].values()))
        self.assertFalse(self.state.exists())
        self.assertFalse(self.receipt.exists())

    def test_claude_codex_revalidate_after_native_admission_before_creating_intent(self):
        for mutation in ("tamper-snapshot", "tamper-policy", "tamper-provider"):
            with self.subTest(mutation=mutation), LaunchTests() as case:
                code, preview = case.invoke()
                self.assertEqual(code, 0, preview)
                code, report = case.invoke_antigravity(mode=mutation, approval=preview["review_sha256"])
                self.assertEqual(code, 2, report)
                self.assertFalse(case.receipt.exists())
                self.assertEqual(case.count_spawns(), 0)

    def test_claude_codex_policy_changes_invalidate_review_before_native_probes(self):
        for changed in ("state", "config", "claude", "codex"):
            with self.subTest(changed=changed), LaunchTests() as case:
                code, preview = case.invoke()
                self.assertEqual(code, 0, preview)
                path = {"state": case.state, "config": case.config}.get(changed, case.bin / changed)
                path.write_bytes(path.read_bytes() + (b" " if changed == "state" else b"\n# changed\n"))
                before = case.calls()
                code, report = case.invoke_antigravity(approval=preview["review_sha256"])
                self.assertEqual(code, 2, report)
                self.assertEqual(case.calls(), before)
                self.assertFalse(case.receipt.exists())

    def test_modern_and_legacy_receipts_reconcile_without_live_policy(self):
        for legacy in (False, True):
            with self.subTest(legacy=legacy), LaunchTests() as case:
                code, report = case.invoke(launch=True)
                self.assertEqual(code, 0, report)
                snapshot = Path(report["request"]["launch_policy"]["config_path"])
                if legacy:
                    for path in (case.receipt, Path(str(case.receipt) + ".result.json")):
                        value = json.loads(path.read_text())
                        value["request"].pop("launch_policy")
                        path.write_text(json.dumps(value))
                for path in (case.state, case.config, case.lib / "ntm_policy.py", snapshot):
                    path.rename(path.with_name(path.name + ".retained"))
                before = case.calls()
                intent = case.receipt.read_bytes()
                code, report = case.invoke(launch=True)
                self.assertEqual((code, report["status"]), (0, "ready"), report)
                self.assertTrue(report["reconciled_only"])
                self.assertFalse(report["starts_agents"])
                self.assertEqual([name for name, _ in case.calls()[len(before):]], ["tmux", "tmux"])
                self.assertEqual(case.receipt.read_bytes(), intent)
                self.assertEqual(case.count_spawns(), 1)

    def test_saved_policy_coverage_is_checked_before_native_observation(self):
        code, _ = self.invoke(launch=True)
        self.assertEqual(code, 0)
        original = self.receipt.read_text()
        before = self.calls()
        for field in ("providers", "bindings", "binaries"):
            with self.subTest(field=field):
                intent = json.loads(original)
                envelope = intent["request"]["launch_policy"]
                if field == "providers":
                    envelope["policy"][field] = ["claude"]
                else:
                    envelope["policy"][field].pop("codex")
                digest = hashlib.sha256(json.dumps(
                    {"schema": envelope["schema"], "policy": envelope["policy"]},
                    sort_keys=True, separators=(",", ":"), ensure_ascii=True).encode()).hexdigest()
                envelope["sha256"] = digest
                envelope["config_path"] = str(self.config.parent / (".acfs-swarm-" + digest + ".toml"))
                self.receipt.write_text(json.dumps(intent))
                code, report = self.invoke(launch=True)
                self.assertEqual(code, 2, report)
                self.assertEqual(self.calls(), before)
                self.assertEqual(self.count_spawns(), 1)

    def test_preview_checks_admission_but_does_not_start_or_write_receipt(self):
        code, report = self.invoke()
        self.assertEqual((code, report["status"]), (0, "preview"), report)
        self.assertFalse(report["starts_agents"])
        self.assertEqual([n for n, _ in self.calls()], ["swarm_plan.sh", "ntm"])
        self.assertEqual(self.count_spawns(), 0)
        self.assertFalse(self.receipt.exists())
        self.assertIn("--expect-sha256", shlex.split(report["launch_command"]))

    def test_antigravity_preview_and_launch_bind_guarded_config_and_original_slots(self):
        self.antigravity()
        original = self.config.read_bytes()
        code, preview = self.invoke_antigravity()
        self.assertEqual((code, preview["status"]), (0, "preview"), preview)
        policy = preview["request"]["launch_policy"]
        snapshot = Path(policy["config_path"])
        self.assertFalse(snapshot.exists())
        self.assertFalse(self.receipt.exists())
        self.assertEqual(self.config.read_bytes(), original)
        self.assertEqual(preview["ntm_preview_scope"], "topology_and_admission")
        self.assertEqual(preview["preview_ntm_argv"][:3], ["ntm", "--config", str(self.config)])
        self.assertEqual(preview["ntm_argv"][:3], ["ntm", "--config", str(snapshot)])
        self.assertIn("--spawn-agy=2", preview["ntm_argv"])
        self.assertEqual([name for name, _ in self.calls()], ["swarm_plan.sh", "ntm"])
        self.args = [arg.replace("NeonOne:agy", "NeonOne:antigravity") for arg in self.args]
        self.assertEqual(self.invoke_antigravity()[1]["review_sha256"], preview["review_sha256"])
        code, report = self.invoke_antigravity(approval=preview["review_sha256"])
        self.assertEqual((code, report["status"]), (0, "ready"), report)
        self.assertEqual(report["preparation_targets"], ["1:NeonOne:antigravity:%44", "2:BlueLake:codex:%43",
                         "3:RedFox:claude:%42", "4:NeonTwo:antigravity:%45"])
        self.assertEqual(report["request"], preview["request"])
        self.assertEqual(self.config.read_bytes(), original)
        self.assertEqual(snapshot.stat().st_mode & 0o777, 0o600)
        self.assertIn(policy["policy"]["model"], snapshot.read_text())
        self.assertFalse(report["authentication_verified"])
        self.assertFalse(report["work_dispatched"])
        self.assertEqual(self.count_spawns(), 1)
        actual_spawn = next(argv for name, argv in self.calls() if name == "ntm"
                            and "--dry-run" not in argv and "--robot-spawn=project" in argv)
        self.assertEqual(actual_spawn[:2], ["--config", str(snapshot)])

    def test_antigravity_saved_reconciliation_uses_only_recorded_policy_and_native_panes(self):
        self.antigravity()
        code, preview = self.invoke_antigravity()
        self.assertEqual(code, 0, preview)
        code, report = self.invoke_antigravity(approval=preview["review_sha256"])
        self.assertEqual(code, 0, report)
        result = Path(str(self.receipt) + ".result.json")
        before = self.receipt.read_bytes(), result.read_bytes()
        for path in (self.lib / "ntm_policy.py", self.lib / "agy_model_guard.sh", self.config,
                     self.state, self.bin / "agy-locked", self.bin / "agy-real",
                     Path(preview["request"]["launch_policy"]["config_path"])):
            path.rename(path.with_name(path.name + ".retained"))
        start = len(self.calls())
        code, report = self.invoke_antigravity(approval=preview["review_sha256"])
        self.assertEqual((code, report["status"]), (0, "ready"), report)
        self.assertTrue(report["reconciled_only"])
        self.assertEqual([name for name, _ in self.calls()[start:]], ["tmux"] * 4)
        result_process = subprocess.run(["bash", str(self.script), "--reconcile", "--receipt", str(self.receipt)],
            env=self.env, text=True, capture_output=True, timeout=15)
        self.assertEqual(result_process.returncode, 0, result_process.stdout + result_process.stderr)
        self.assertEqual((self.receipt.read_bytes(), result.read_bytes()), before)
        self.assertEqual(self.count_spawns(), 1)

    def test_antigravity_lost_response_never_restarts_or_rechecks_mutable_policy(self):
        self.antigravity()
        code, preview = self.invoke_antigravity()
        self.assertEqual(code, 0, preview)
        code, report = self.invoke_antigravity(mode="lost-response", approval=preview["review_sha256"])
        self.assertEqual((code, report["status"]), (1, "unconfirmed"), report)
        self.assertTrue(self.receipt.exists())
        self.assertNotIn("private-provider-message", json.dumps(report))
        self.config.write_text('[agents]\nantigravity = "custom-provider-command"\n')
        (self.lib / "ntm_policy.py").rename(self.lib / "ntm_policy.py.retained")
        before = self.calls()
        code, report = self.invoke_antigravity(approval=preview["review_sha256"])
        self.assertEqual((code, report["status"]), (1, "unconfirmed"), report)
        self.assertEqual(self.calls(), before)
        self.assertEqual(self.count_spawns(), 1)

    def test_antigravity_review_detects_changed_policy_before_any_lifecycle_call(self):
        for filename in ("config", "state", "ntm_policy.py", "agy_model_guard.sh", "agy-locked", "agy-real"):
            with self.subTest(filename=filename), LaunchTests() as case:
                case.antigravity()
                code, preview = case.invoke_antigravity()
                self.assertEqual(code, 0, preview)
                path = {"config": case.config, "state": case.state,
                        "agy-locked": case.bin / "agy-locked", "agy-real": case.bin / "agy-real"}.get(
                            filename, case.lib / filename)
                path.write_bytes(path.read_bytes() + (b" " if filename == "state" else b"\n# changed after review\n"))
                before = case.calls()
                code, report = case.invoke_antigravity(approval=preview["review_sha256"])
                self.assertEqual(code, 2, report)
                self.assertFalse(case.receipt.exists())
                self.assertEqual(case.calls(), before)
                self.assertEqual(list(case.config.parent.glob(".acfs-swarm-*.toml")), [])

    def test_antigravity_unknown_command_and_upstream_alias_fail_before_intent(self):
        self.antigravity()
        self.config.write_text('[agents]\nantigravity = "custom-agy --flags"\n')
        code, report = self.invoke_antigravity()
        self.assertEqual(code, 2, report)
        self.assertEqual(self.calls(), [])
        self.assertFalse(self.receipt.exists())
        self.config.write_text('[agents]\nantigravity = "agy-locked"\n')
        code, report = self.invoke_antigravity(mode="agy-type-alias")
        self.assertEqual(code, 2, report)
        self.assertEqual(self.count_spawns(), 0)
        self.assertFalse(self.receipt.exists())

    def test_antigravity_reverifies_snapshot_after_ntm_admission(self):
        self.antigravity()
        code, preview = self.invoke_antigravity()
        self.assertEqual(code, 0, preview)
        code, report = self.invoke_antigravity(mode="tamper-snapshot", approval=preview["review_sha256"])
        self.assertEqual(code, 2, report)
        self.assertFalse(self.receipt.exists())
        self.assertEqual(self.count_spawns(), 0)
        snapshot = Path(preview["request"]["launch_policy"]["config_path"])
        self.assertIn("changed after admission", snapshot.read_text())

    def test_antigravity_native_ready_requires_agy_or_agy_real(self):
        for command in ("agy", "agy-real", "antigravity", "agy-locked", "node", "python3", "bash", "codex"):
            with self.subTest(command=command), LaunchTests() as case:
                case.antigravity()
                code, preview = case.invoke_antigravity()
                self.assertEqual(code, 0, preview)
                case.env["AGY_FOREGROUND"] = command
                code, report = case.invoke_antigravity(approval=preview["review_sha256"])
                self.assertEqual((code, report["status"]), (0, "ready") if command in ("agy", "agy-real")
                                 else (1, "unconfirmed"), report)
                self.assertTrue(case.receipt.exists())
                self.assertEqual(case.count_spawns(), 1)

    def test_launch_verifies_native_agents_and_maps_original_slots(self):
        code, report = self.invoke(launch=True)
        self.assertEqual((code, report["status"]), (0, "ready"), report)
        self.assertEqual(report["preparation_targets"], ["1:BlueLake:codex:%43", "2:RedFox:claude:%42"])
        self.assertTrue(report["starts_agents"])
        self.assertFalse(report["work_dispatched"])
        self.assertFalse(report["authentication_verified"])
        self.assertEqual(self.count_spawns(), 1)
        for name in ("intent.json", "intent.json.result.json"):
            self.assertEqual(stat.S_IMODE((self.root / name).stat().st_mode), 0o600)

    def test_repeat_only_verifies_recorded_stable_panes(self):
        self.assertEqual(self.invoke(launch=True)[0], 0)
        intent, result = self.receipt.read_bytes(), (self.root / "intent.json.result.json").read_bytes()
        before = len(self.calls())
        code, report = self.invoke(launch=True)
        self.assertEqual((code, report["status"]), (0, "ready"), report)
        self.assertTrue(report["reconciled_only"])
        self.assertFalse(report["starts_agents"])
        self.assertEqual([n for n, _ in self.calls()[before:]], ["tmux", "tmux"])
        self.assertEqual(self.count_spawns(), 1)
        self.assertEqual(self.receipt.read_bytes(), intent)
        self.assertEqual((self.root / "intent.json.result.json").read_bytes(), result)

    def test_lost_response_never_relaunches_or_adopts_unknown_session(self):
        code, report = self.invoke(launch=True, mode="lost-response")
        self.assertEqual((code, report["status"]), (1, "unconfirmed"), report)
        self.assertNotIn("private-provider", json.dumps(report))
        before = len(self.calls())
        code, report = self.invoke(launch=True)
        self.assertEqual((code, report["status"]), (1, "unconfirmed"), report)
        self.assertEqual(len(self.calls()), before)
        self.assertEqual(self.count_spawns(), 1)

    def test_replaced_session_is_not_trusted_or_relaunched(self):
        self.assertEqual(self.invoke(launch=True)[0], 0)
        code, report = self.invoke(launch=True, mode="replaced-server")
        self.assertEqual((code, report["status"]), (1, "unconfirmed"), report)
        self.assertEqual(self.count_spawns(), 1)

    def test_unready_or_invalid_launch_retains_intent(self):
        for mode in ("not-ready", "failed-spawn", "malformed-spawn", "shell-pane", "pane-wrong-repo", "aliased-panes"):
            with self.subTest(mode=mode):
                # Fresh isolated receipt for each simulated first launch.
                with LaunchTests("test_preview_checks_admission_but_does_not_start_or_write_receipt") as case:
                    code, report = case.invoke(launch=True, mode=mode)
                    self.assertEqual((code, report["status"]), (1, "unconfirmed"), report)
                    self.assertTrue(case.receipt.exists())
                    self.assertEqual(case.count_spawns(), 1)
                    self.assertEqual(case.invoke(launch=True)[1]["status"], "unconfirmed")
                    self.assertEqual(case.count_spawns(), 1)

    def __enter__(self):
        self.setUp()
        return self

    def __exit__(self, *args):
        self.doCleanups()

    def test_warnings_require_explicit_hash_bound_option(self):
        code, _ = self.invoke(mode="warn", launch=True)
        self.assertEqual(code, 2)
        self.assertFalse(self.receipt.exists())
        code, report = self.invoke(mode="warn", launch=True, extra=("--accept-warnings",))
        self.assertEqual((code, report["status"]), (0, "ready"), report)

    def test_pressure_and_malformed_plans_fail_before_ntm_or_receipt(self):
        for mode in ("blocked", "wait", "scale", "over-capacity", "wrong-count", "invalid-checks", "mismatched-code", "bad-plan"):
            with self.subTest(mode=mode):
                code, report = self.invoke(mode=mode, launch=True, extra=("--accept-warnings",))
                self.assertEqual(code, 2, report)
                self.assertFalse(self.receipt.exists())
                self.assertNotIn("sensitive-probe", json.dumps(report))
        self.assertTrue(all(name == "swarm_plan.sh" for name, _ in self.calls()))

    def test_real_planner_healthy_control_reaches_launch(self):
        self.install_real_planner(healthy_status())
        code, report = self.invoke(launch=True)
        self.assertEqual((code, report["status"]), (0, "ready"), report)
        self.assertEqual([name for name, _ in self.calls()][:2], ["swarm_status.sh", "capacity.sh"])
        self.assertEqual(self.count_spawns(), 1)

    def test_real_planner_reviewable_warnings_require_review_then_reach_launch(self):
        for probe, change, warning in (
            ("beads", {"in_progress_count": 1}, "active_work"),
            ("agent_mail", {"status": "warn", "healthy": False}, "coordination_health"),
            ("rch", {"queue_depth": 1, "slots_available": 2}, "rch_pressure"),
        ):
            with self.subTest(warning=warning), LaunchTests() as case:
                status = healthy_status()
                status["probes"][probe].update(change)
                case.install_real_planner(status)
                code, report = case.invoke()
                self.assertEqual(code, 2, report)
                self.assertIn("Admission has warnings", report["error"])
                self.assertEqual([name for name, _ in case.calls()], ["swarm_status.sh", "capacity.sh"])
                self.assertFalse(case.receipt.exists())

                code, preview = case.invoke(extra=("--accept-warnings",))
                self.assertEqual((code, preview["status"]), (0, "preview"), preview)
                self.assertEqual(preview["admission"]["status"], "warn")
                self.assertIn(warning, preview["admission"]["warning_checks"])
                self.assertEqual(preview["admission"]["recommended_agents"], 2)
                self.assertIn("--accept-warnings", shlex.split(preview["launch_command"]))
                self.assertFalse(case.receipt.exists())
                self.assertEqual(case.count_spawns(), 0)

                code, report = case.invoke_antigravity(approval=preview["review_sha256"],
                                                       extra=("--accept-warnings",))
                self.assertEqual((code, report["status"]), (0, "ready"), report)
                self.assertTrue(report["request"]["accept_warnings"])
                self.assertEqual(case.count_spawns(), 1)

    def test_real_planner_changed_pressure_blocks_reviewed_warning_launch(self):
        for source, change in (
            ("beads", {"stale_in_progress_count": 1}),
            ("rch", {"queue_depth": 1, "slots_available": 1}),
            ("rch", {"stale_worker_count": 1}),
            ("capacity", {"recommended_agent_count": 1}),
            ("capacity", {"safe_agent_count": 1}),
        ):
            with self.subTest(source=source, change=change), LaunchTests() as case:
                status = healthy_status()
                status["probes"]["beads"]["in_progress_count"] = 1
                case.install_real_planner(status)
                code, preview = case.invoke(extra=("--accept-warnings",))
                self.assertEqual((code, preview["status"]), (0, "preview"), preview)
                capacity = healthy_capacity()
                if source == "capacity":
                    capacity["capacity"].update(change)
                else:
                    status["probes"][source].update(change)
                case.install_real_planner(status, capacity)
                code, report = case.invoke_antigravity(approval=preview["review_sha256"],
                                                       extra=("--accept-warnings",))
                self.assertEqual(code, 2, report)
                self.assertIn("Launch admission blocked", report["error"])
                self.assertFalse(case.receipt.exists())
                self.assertEqual(case.count_spawns(), 0)

    def test_real_planner_memory_pressure_cannot_be_accepted_as_warning(self):
        for change in ({"swap_total_kb": 1000, "swap_free_kb": 100},
                       {"memory_psi_some_avg60": 1, "memory_psi_full_avg60": 1},
                       {"memory_psi_some_avg60": 10, "memory_psi_full_avg60": 10},
                       {"memory_psi_full_avg60": None}):
            with self.subTest(change=change):
                with LaunchTests("test_real_planner_healthy_control_reaches_launch") as case:
                    status = healthy_status()
                    status["host"].update(change)
                    case.install_real_planner(status)
                    code, report = case.invoke(launch=True, extra=("--accept-warnings",))
                    self.assertEqual(code, 2, report)
                    self.assertIn("Launch admission blocked", report["error"])
                    self.assertFalse(case.receipt.exists())
                    self.assertEqual([name for name, _ in case.calls()], ["swarm_status.sh", "capacity.sh"])
                    self.assertEqual(case.count_spawns(), 0)

    def test_ntm_dry_run_failure_prevents_intent_and_spawn(self):
        for mode in ("existing-session", "unsupported", "ntm-defer", "no-ntm-admission", "extra-agent", "wrong-project",
                     "different-project-key", "bad-mix", "dup-pane"):
            with self.subTest(mode=mode):
                code, report = self.invoke(mode=mode, launch=True)
                self.assertEqual(code, 2, report)
                self.assertFalse(self.receipt.exists())
                self.assertEqual(self.count_spawns(), 0)

    def test_hash_required_and_request_changes_refused_before_probes(self):
        self.assertEqual(self.invoke(extra=("--launch",))[0], 2)
        self.assertEqual(self.invoke(launch=True, extra=("--session", "changed"))[0], 2)
        self.assertEqual(self.invoke(launch=True, extra=("--expect-sha256", "0" * 64))[0], 2)
        self.assertEqual(self.calls(), [])

    def test_mismatched_existing_receipt_is_preserved(self):
        self.assertEqual(self.invoke(launch=True)[0], 0)
        original = self.receipt.read_bytes()
        # A newly reviewed different request still cannot take over an old intent.
        code, _ = self.invoke(extra=("--workload", "heavy"))
        self.assertEqual(code, 2)
        self.assertEqual(self.receipt.read_bytes(), original)
        self.assertEqual(self.count_spawns(), 1)

    def test_existing_user_file_and_result_are_not_overwritten(self):
        self.receipt.write_text("important file")
        self.receipt.chmod(0o600)
        self.assertEqual(self.invoke(launch=True)[0], 2)
        self.assertEqual(self.receipt.read_text(), "important file")
        self.assertEqual(self.calls(), [])

    def test_symlink_receipt_refused(self):
        keep = self.root / "keep"
        keep.write_text("important")
        self.receipt.symlink_to(keep)
        self.assertEqual(self.invoke(launch=True)[0], 2)
        self.assertEqual(keep.read_text(), "important")
        self.assertEqual(self.calls(), [])

    def test_private_result_is_required_on_reconciliation(self):
        self.assertEqual(self.invoke(launch=True)[0], 0)
        (self.root / "intent.json.result.json").chmod(0o644)
        code, report = self.invoke(launch=True)
        self.assertEqual((code, report["status"]), (1, "unconfirmed"))
        self.assertEqual(self.count_spawns(), 1)

    def test_invalid_names_types_counts_and_session_never_probe(self):
        for extra in (("--agent", "RedFox:bash"), ("--agent", "redfox:codex"), ("--session", "bad--label"),
                      ("--agent", "$(touch pwned):claude"), ("--session", "name:0")):
            with self.subTest(extra=extra):
                self.assertEqual(self.invoke(extra=extra)[0], 2)
        # With the two every request has, 33. The refusal has to say where more of them can go.
        code, report = self.invoke(extra=[arg for i in range(31) for arg in ("--agent", f"Extra{i}:codex")])
        self.assertEqual(code, 2)
        self.assertIn("swarm-fleet-launch.py", json.dumps(report))
        self.assertEqual(self.calls(), [])
        self.assertFalse((self.repo / "pwned").exists())

    def test_busy_receipt_directory_fails_without_probes(self):
        import fcntl
        fd = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            code, report = self.invoke(launch=True)
            self.assertEqual(code, 2, report)
            self.assertIn("Another launch", report["error"])
            self.assertEqual(self.calls(), [])
        finally:
            os.close(fd)

    def test_duplicate_json_receipt_is_rejected(self):
        self.receipt.write_text('{"schema":"one","schema":"two"}')
        self.receipt.chmod(0o600)
        self.assertEqual(self.invoke()[0], 2)
        self.assertEqual(self.calls(), [])


if __name__ == "__main__":
    unittest.main()
