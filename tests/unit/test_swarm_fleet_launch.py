#!/usr/bin/env python3
"""Fleet execution contracts, real filesystem/child-process tests; no live VPSes."""
import copy
import importlib.util
import ipaddress
import json
import os
from pathlib import Path
import pwd
import shlex
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "swarm-fleet-launch.py"
spec = importlib.util.spec_from_file_location("fleet_launch", SCRIPT)
fleet = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fleet)


def host(index=1):
    return {"id": f"worker-{index}", "host": f"worker-{index}.example.com", "user": "ubuntu", "port": 22,
            "request": {"repo": "/data/projects/myapp", "session": "wave-one",
                        "receipt": "/home/ubuntu/receipts/wave-one.json", "profile": "balanced",
                        "workload": "standard", "accept_warnings": False,
                        "agents": [{"agent_name": f"Agent{index}", "agent_type": "claude"}]}}


def specification(count=2):
    return {"schema": fleet.SPEC_SCHEMA, "hosts": [host(i) for i in range(1, count + 1)]}


def launch_policy(request, revision=1):
    """Opaque host evidence, using the native policy's canonical digest contract."""
    providers = fleet.requested_providers(request)
    policy = {"project": request["repo"], "mode": "safe", "providers": providers,
              "bindings": {provider: {"mode": "safe", "command": provider} for provider in providers},
              "binaries": {provider: {"sha256": "b" * 64} for provider in providers},
              "model": "fixture-model-" + str(revision),
              "private": "HOST_POLICY_SECRET_\u03bb", "snapshot_bytes_sha256": "a" * 64}
    raw = json.dumps({"schema": fleet.AGENT_POLICY_SCHEMA, "policy": policy},
                     sort_keys=True, separators=(",", ":"), ensure_ascii=True, allow_nan=False).encode("utf-8")
    sha = fleet.digest(raw)
    return {"schema": fleet.AGENT_POLICY_SCHEMA, "sha256": sha,
            "config_path": "/home/ubuntu/.config/ntm/.acfs-swarm-" + sha + ".toml",
            "preview_config_path": "/home/ubuntu/.config/ntm/config.toml", "policy": policy}


def bound_host(selected):
    result = copy.deepcopy(selected)
    result["request"]["launch_policy"] = launch_policy(result["request"])
    return result


def bound_plan(plan):
    result = copy.deepcopy(plan)
    result["spec"]["hosts"] = [bound_host(selected) for selected in result["spec"]["hosts"]]
    return result


def native_response(selected, mode, pane="%42"):
    req = copy.deepcopy(selected["request"])
    if mode == "preview" and "launch_policy" not in req and "antigravity_policy" not in req:
        req["launch_policy"] = launch_policy(req)
    result = {"schema": fleet.NATIVE_SCHEMA, "request": req, "starts_agents": mode == "launch",
              "work_dispatched": False, "authentication_verified": False, "agent_mail_registered": False,
              "review_sha256": fleet.native_hash(req)}
    if mode == "preview":
        result.update(status="preview", admission={"status": "pass", "recommendation": "launch",
                                                   "recommended_agents": 32, "safe_agents": 32})
    else:
        result.update(status="ready", reconciled_only=mode == "reconcile", targets=[{
            "slot": i, **agent, "pane": "%" + str(int(pane[1:]) + i - 1), "pane_pid": str(200 + i),
            "server_pid": "100", "session_id": "$3", "session_created": "1789000000",
        } for i, agent in enumerate(req["agents"], 1)])
    return result


class FixtureTransport:
    """An inert native-launch protocol peer; calls are recorded verbatim."""
    def __init__(self, transform=None):
        self.calls = []
        self.transform = transform

    def __call__(self, selected, mode):
        self.calls.append((selected["id"], mode))
        result = native_response(selected, mode)
        if self.transform:
            result = self.transform(selected, mode, result)
        if isinstance(result, Exception):
            raise result
        if isinstance(result, tuple):
            return result
        return 0, fleet.encoded(result)


class RemoteShellFixture:
    """Execute generated SSH command bodies with an ordinary non-login PATH."""
    def __init__(self, root):
        self.root = root
        self.home = root / "home with spaces ' $(touch SHOULD_NOT_RUN)"
        self.lib = self.home / ".acfs/scripts/lib"
        self.lib.mkdir(parents=True)
        self.bins = {name: self.home / directory for name, directory in
                     (("ntm", ".local/bin"), ("codex", ".bun/bin"), ("br", ".cargo/bin"))}
        for name, directory in self.bins.items():
            directory.mkdir(parents=True, exist_ok=True)
            path = directory / name
            path.write_text("#!/usr/bin/python3 -I\nimport json,os,shutil,sys\n"
                            "print(json.dumps({'argv':sys.argv[1:],'path':os.environ['PATH'],"
                            "'tools':{name:shutil.which(name) for name in ('ntm','codex','br')}}))\n")
            path.chmod(0o755)
        (self.lib / "swarm_launch.sh").write_text('#!/bin/bash\nexec ntm "$@"\n')
        # Loading a login profile is not an acceptable way to find installed tools.
        for name in (".profile", ".bash_profile", ".bashrc", ".zprofile", ".zshrc", "poison-env"):
            (self.home / name).write_text('printf touched > "$HOME/profile-loaded"\nexit 93\n')
        self.env = {"HOME": str(self.home), "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8",
                    "BASH_ENV": str(self.home / "poison-env")}
        self.identity = {}
        if os.geteuid() == 0:
            account = pwd.getpwnam("nobody")
            self.identity = {"user": account.pw_uid, "group": account.pw_gid, "extra_groups": []}
            for path in [root, *root.rglob("*")]:
                os.chown(path, account.pw_uid, account.pw_gid)

    def run(self, command):
        return subprocess.run(["/bin/bash", "--noprofile", "--norc", "-p", "-c", command],
                              cwd=self.root, env=self.env, capture_output=True, text=True,
                              timeout=15, **self.identity)


class FleetTests(unittest.TestCase):
    def setUp(self):
        # Retain fixtures on failure/success for inspection; no destructive cleanup.
        self.directory = Path(tempfile.mkdtemp(prefix="acfs-fleet-launch-test-"))
        self.state = self.directory / "launch"
        self.spec = specification()
        self.plan = fleet.build_plan(self.spec, b"reviewed host keys\n", b"private key\n", self.state, 360)
        self.bound = bound_plan(self.plan)
        self.approval = fleet.digest(fleet.encoded(self.bound))

    def run_fleet(self, mode="preview", invoke=None, approval=None):
        return fleet.execute(self.plan, mode, self.approval if approval is None else approval,
                             invoke or FixtureTransport())

    def test_preview_all_hosts_runs_admission_only_and_writes_nothing(self):
        peer = FixtureTransport()
        result, code = self.run_fleet(invoke=peer)
        self.assertEqual(code, 0)
        self.assertEqual(result["status"], "preview")
        self.assertFalse(result["starts_agents"])
        self.assertEqual(result["requested_new_agents"], 2)
        self.assertEqual(peer.calls, [("worker-1", "preview"), ("worker-2", "preview")])
        self.assertFalse(self.state.exists())

    def test_successful_fleet_launch_records_private_intents_before_each_remote_operation(self):
        def verify(selected, mode, result):
            if mode == "launch":
                intent = json.loads((self.state / "intent.json").read_text())
                attempt = json.loads((self.state / (selected["id"] + ".attempt.json")).read_text())
                self.assertEqual(intent["plan"], self.bound)
                self.assertEqual(attempt, fleet.host_intent(self.bound, selected))
                self.assertFalse((self.state / (selected["id"] + ".result.json")).exists())
            return result
        peer = FixtureTransport(verify)
        result, code = self.run_fleet("launch", peer)
        self.assertEqual(code, 0)
        self.assertEqual(result["status"], "ready")
        self.assertEqual(peer.calls, [("worker-1", "preview"), ("worker-2", "preview"),
                                     ("worker-1", "launch"), ("worker-2", "launch")])
        self.assertEqual(stat.S_IMODE(self.state.stat().st_mode), 0o700)
        for item in self.state.iterdir():
            self.assertEqual(stat.S_IMODE(item.stat().st_mode), 0o600)
        self.assertEqual(len(list(self.state.iterdir())), 5)

    def test_malformed_or_missing_approval_never_opens_a_remote_connection(self):
        for approval in (None, "not-a-digest", True, ""):
            peer = FixtureTransport()
            with self.assertRaisesRegex(fleet.Refused, "approval_mismatch"):
                fleet.execute(self.plan, "launch", approval, peer)
            self.assertEqual(peer.calls, [])
            self.assertFalse(self.state.exists())

    def test_preview_failure_on_any_host_prevents_all_launches_and_all_state_writes(self):
        peer = FixtureTransport(lambda h, m, r: (2, b"private-token") if h["id"] == "worker-2" else r)
        report, code = self.run_fleet("launch", peer)
        self.assertEqual(code, 1)
        self.assertEqual(report["status"], "blocked")
        self.assertTrue(all(mode == "preview" for _, mode in peer.calls))
        self.assertFalse(self.state.exists())
        self.assertNotIn("private-token", json.dumps(report))

    def test_uncertain_first_launch_stops_later_hosts_and_retains_attempt(self):
        peer = FixtureTransport(lambda h, m, r: fleet.Refused("ssh_timeout") if m == "launch" else r)
        report, code = self.run_fleet("launch", peer)
        self.assertEqual(code, 1)
        self.assertEqual(report["status"], "unconfirmed")
        self.assertEqual(report["hosts"][1]["status"], "not_attempted")
        self.assertTrue((self.state / "worker-1.attempt.json").exists())
        self.assertFalse((self.state / "worker-2.attempt.json").exists())
        self.assertNotIn(("worker-2", "launch"), peer.calls)

    def test_partial_second_launch_retains_first_confirmed_session_without_rollback(self):
        peer = FixtureTransport(lambda h, m, r: (255, b"lost response") if h["id"] == "worker-2" and m == "launch" else r)
        report, code = self.run_fleet("launch", peer)
        self.assertEqual(code, 1)
        self.assertEqual(report["hosts"][0]["status"], "ready")
        self.assertTrue((self.state / "worker-1.result.json").exists())
        self.assertTrue((self.state / "worker-2.attempt.json").exists())
        self.assertFalse((self.state / "worker-2.result.json").exists())

    def test_existing_state_never_relaunches_or_previews(self):
        self.run_fleet("launch")
        before = {p.name: p.read_bytes() for p in self.state.iterdir()}
        for mode in ("preview", "launch"):
            peer = FixtureTransport()
            with self.assertRaisesRegex(fleet.Refused, "state_already_exists"):
                self.run_fleet(mode, peer)
            self.assertEqual(peer.calls, [])
        self.assertEqual(before, {p.name: p.read_bytes() for p in self.state.iterdir()})

    def test_concurrent_state_creation_is_not_overwritten_after_admission(self):
        def collide(h, mode, result):
            if h["id"] == "worker-2":
                self.state.mkdir(mode=0o700)
                (self.state / "owner.txt").write_text("other operation")
            return result
        peer = FixtureTransport(collide)
        with self.assertRaises(FileExistsError):
            self.run_fleet("launch", peer)
        self.assertEqual((self.state / "owner.txt").read_text(), "other operation")
        self.assertFalse((self.state / "intent.json").exists())
        self.assertTrue(all(m == "preview" for _, m in peer.calls))

    def test_cancellation_after_intent_never_advertises_later_launch(self):
        peer = FixtureTransport(lambda h, m, r: fleet.Interrupted(signal.SIGINT) if m == "launch" else r)
        with self.assertRaises(fleet.Interrupted):
            self.run_fleet("launch", peer)
        self.assertTrue((self.state / "worker-1.attempt.json").exists())
        self.assertFalse((self.state / "worker-2.attempt.json").exists())

    def test_spec_and_host_key_identity_state_location_and_timeout_are_approval_bound(self):
        variants = []
        for key, value in (("known_hosts_sha256", "a" * 64), ("identity_sha256", "b" * 64),
                           ("state_directory", str(self.directory / "other")), ("timeout_seconds", 300)):
            candidate = copy.deepcopy(self.plan)
            candidate[key] = value
            variants.append(candidate)
        candidate = copy.deepcopy(self.plan)
        candidate["spec"]["hosts"][0]["request"]["agents"][0]["agent_type"] = "codex"
        variants.append(candidate)
        for variant in variants:
            with self.assertRaisesRegex(fleet.Refused, "approval_mismatch"):
                fleet.execute(variant, "launch", self.approval, FixtureTransport())
        self.assertFalse(self.state.exists())

    def test_plan_detaches_input_and_preserves_explicit_order(self):
        self.spec["hosts"][0]["request"]["agents"][0]["agent_name"] = "changed"
        self.assertEqual(self.plan["spec"]["hosts"][0]["request"]["agents"][0]["agent_name"], "Agent1")
        reversed_spec = specification()
        reversed_spec["hosts"].reverse()
        self.assertNotEqual(self.plan, fleet.build_plan(reversed_spec, b"reviewed host keys\n", b"private key\n", self.state, 360))

    def test_mixed_provider_original_slots_are_preserved(self):
        self.spec["hosts"][0]["request"]["agents"] = [
            {"agent_name": "Coder", "agent_type": "codex"}, {"agent_name": "Reviewer", "agent_type": "claude"}]
        self.plan = fleet.build_plan(self.spec, b"hosts", b"key", self.state, 360)
        self.bound = bound_plan(self.plan)
        self.approval = fleet.digest(fleet.encoded(self.bound))
        report, code = self.run_fleet("launch")
        self.assertEqual(code, 0)
        self.assertEqual([t["agent_name"] for t in report["hosts"][0]["targets"]], ["Coder", "Reviewer"])

    def test_reports_do_not_echo_endpoints_paths_ssh_keys_or_raw_diagnostics(self):
        def private(h, m, r):
            r["private"] = "SECRET-RAW-PAYLOAD"
            r["launch_command"] = "touch /tmp/SHOULD-NOT-EXECUTE"
            return r
        report, code = self.run_fleet("launch", FixtureTransport(private))
        self.assertEqual(code, 0)
        text = json.dumps(report)
        for forbidden in ("example.com", "/home/ubuntu", "/data/projects", "private key", "SECRET-RAW", "SHOULD-NOT"):
            self.assertNotIn(forbidden, text)


    def test_all_provider_rosters_bind_preview_and_launch_to_reviewed_policy(self):
        for providers in (("claude",), ("codex",), ("antigravity",),
                          ("codex", "claude", "claude"), ("codex", "antigravity", "claude")):
            with self.subTest(providers=providers):
                self.setUp()
                self.spec = specification(1)
                self.spec["hosts"][0]["request"]["agents"] = [
                    {"agent_name": "Provider" + str(i), "agent_type": provider}
                    for i, provider in enumerate(providers)]
                self.plan = fleet.build_plan(self.spec, b"hosts", b"key", self.state, 360)
                self.bound = bound_plan(self.plan)
                self.approval = fleet.digest(fleet.encoded(self.bound))
                preview, code = self.run_fleet()
                self.assertEqual((code, preview["plan_sha256"]), (0, self.approval))
                self.assertNotEqual(self.approval, fleet.digest(fleet.encoded(self.plan)))
                request = self.bound["spec"]["hosts"][0]["request"]
                self.assertEqual(request["launch_policy"]["policy"]["providers"],
                                 sorted({"agy" if p == "antigravity" else p for p in providers}))
                row = preview["hosts"][0]
                self.assertEqual(row["native_review_sha256"], fleet.native_hash(request))
                self.assertEqual(row["launch_policy_sha256"], request["launch_policy"]["sha256"])
                report, code = self.run_fleet("launch")
                self.assertEqual((code, report["status"]), (0, "ready"))
                saved = json.loads((self.state / "intent.json").read_text())
                self.assertEqual(saved["plan"], self.bound)

    def test_base_plan_or_wrong_valid_digest_cannot_authorize_any_provider_launch(self):
        for approval in (fleet.digest(fleet.encoded(self.plan)), "0" * 64):
            peer = FixtureTransport()
            with self.subTest(approval=approval), self.assertRaisesRegex(fleet.Refused, "approval_mismatch"):
                self.run_fleet("launch", peer, approval)
            self.assertEqual(peer.calls, [("worker-1", "preview"), ("worker-2", "preview")])
            self.assertFalse(self.state.exists())

    def test_claude_and_codex_policy_drift_blocks_all_spawns(self):
        for provider in ("claude", "codex"):
            with self.subTest(provider=provider):
                self.spec = specification()
                for selected in self.spec["hosts"]:
                    selected["request"]["agents"][0]["agent_type"] = provider
                self.plan = fleet.build_plan(self.spec, b"hosts", b"key", self.state, 360)
                self.bound = bound_plan(self.plan)
                self.approval = fleet.digest(fleet.encoded(self.bound))
                def changed(selected, mode, result):
                    result["request"]["launch_policy"] = launch_policy(result["request"], revision=2)
                    result["review_sha256"] = fleet.native_hash(result["request"])
                    return result
                peer = FixtureTransport(changed)
                with self.assertRaisesRegex(fleet.Refused, "approval_mismatch"):
                    self.run_fleet("launch", peer)
                self.assertEqual(peer.calls, [("worker-1", "preview"), ("worker-2", "preview")])
                self.assertFalse(self.state.exists())


class AntigravityFleetTests(unittest.TestCase):
    run_fleet = FleetTests.run_fleet

    def setUp(self):
        FleetTests.setUp(self)
        self.spec["hosts"][0]["request"]["agents"] = [
            {"agent_name": "Reviewer", "agent_type": "claude"},
            {"agent_name": "Builder", "agent_type": "antigravity"},
            {"agent_name": "Tester", "agent_type": "codex"}]
        self.spec["hosts"][1]["request"]["agents"][0]["agent_type"] = "antigravity"
        self.plan = fleet.build_plan(self.spec, b"reviewed host keys\n", b"private key\n", self.state, 360)
        self.bound = bound_plan(self.plan)
        self.approval = fleet.digest(fleet.encoded(self.bound))

    def test_preview_binds_host_evidence_without_mutating_spec_or_exposing_private_policy(self):
        before = fleet.encoded(self.plan)
        peer = FixtureTransport()
        report, code = self.run_fleet(invoke=peer)
        self.assertEqual((code, report["status"]), (0, "preview"))
        self.assertEqual(report["plan_sha256"], self.approval)
        self.assertNotEqual(self.approval, fleet.digest(before))
        self.assertEqual(fleet.encoded(self.plan), before)
        self.assertFalse(self.state.exists())
        for row, selected in zip(report["hosts"], self.bound["spec"]["hosts"]):
            self.assertEqual(row["native_review_sha256"], fleet.native_hash(selected["request"]))
            self.assertEqual(row["launch_policy_sha256"], selected["request"]["launch_policy"]["sha256"])
        for private in ("HOST_POLICY_SECRET", "/home/ubuntu", "/data/projects", "fixture-model", "config_path"):
            self.assertNotIn(private, json.dumps(report))

    def test_launch_records_bound_requests_before_spawn_and_preserves_three_provider_slots(self):
        def verify(selected, mode, result):
            if mode == "launch":
                saved = json.loads((self.state / "intent.json").read_text())
                self.assertEqual(saved["plan"], self.bound)
                attempt = json.loads((self.state / (selected["id"] + ".attempt.json")).read_text())
                self.assertEqual(attempt["request_sha256"], fleet.native_hash(selected["request"]))
                argv = fleet.native_argv(selected["request"], "launch")
                self.assertEqual(argv[argv.index("--expect-sha256") + 1], attempt["request_sha256"])
                self.assertNotIn("HOST_POLICY_SECRET", " ".join(argv))
            return result
        peer = FixtureTransport(verify)
        report, code = self.run_fleet("launch", peer)
        self.assertEqual((code, report["status"]), (0, "ready"))
        self.assertEqual(report["plan_sha256"], self.approval)
        self.assertEqual([(t["slot"], t["agent_type"]) for t in report["hosts"][0]["targets"]],
                         [(1, "claude"), (2, "antigravity"), (3, "codex")])
        self.assertEqual(peer.calls, [("worker-1", "preview"), ("worker-2", "preview"),
                                     ("worker-1", "launch"), ("worker-2", "launch")])

    def test_changed_host_policy_after_review_blocks_all_spawns_and_state_creation(self):
        preview, _ = self.run_fleet()
        def changed(selected, mode, result):
            result["request"]["launch_policy"] = launch_policy(result["request"], revision=2)
            result["review_sha256"] = fleet.native_hash(result["request"])
            return result
        peer = FixtureTransport(changed)
        with self.assertRaisesRegex(fleet.Refused, "approval_mismatch"):
            self.run_fleet("launch", peer, preview["plan_sha256"])
        self.assertEqual(peer.calls, [("worker-1", "preview"), ("worker-2", "preview")])
        self.assertFalse(self.state.exists())

    def test_base_plan_hash_does_not_authorize_guarded_launch(self):
        peer = FixtureTransport()
        with self.assertRaisesRegex(fleet.Refused, "approval_mismatch"):
            self.run_fleet("launch", peer, fleet.digest(fleet.encoded(self.plan)))
        self.assertTrue(all(mode == "preview" for _, mode in peer.calls))
        self.assertFalse(self.state.exists())

    def test_invalid_host_evidence_is_never_approved_or_published(self):
        for mutation in ("missing", "digest", "config", "relative", "extra", "wrong_schema", "old_review", "base_request"):
            def corrupt(selected, mode, result):
                req = result["request"]
                policy = req["launch_policy"]
                if mutation == "missing":
                    req.pop("launch_policy")
                elif mutation == "digest":
                    policy["policy"]["model"] = "changed-without-rebinding"
                elif mutation == "config":
                    policy["config_path"] = "/home/ubuntu/.config/ntm/config.toml"
                elif mutation == "relative":
                    policy["preview_config_path"] = "../config.toml"
                elif mutation == "extra":
                    policy["command"] = "NEVER_EXECUTE"
                elif mutation == "wrong_schema":
                    policy["schema"] = "other"
                elif mutation == "base_request":
                    req["agents"].reverse()
                result["review_sha256"] = fleet.native_hash(req if mutation != "old_review" else selected["request"])
                return result
            peer = FixtureTransport(corrupt)
            with self.subTest(mutation=mutation):
                report, code = self.run_fleet("launch", peer)
                self.assertEqual((code, report["status"], report["plan_sha256"]), (1, "blocked", None))
                self.assertTrue(all(mode == "preview" for _, mode in peer.calls))
                self.assertFalse(self.state.exists())

    def test_changed_launch_reply_keeps_uncertain_attempt_and_stops_later_hosts(self):
        def changed(selected, mode, result):
            if mode == "launch":
                result["request"]["launch_policy"] = launch_policy(result["request"], revision=2)
                result["review_sha256"] = fleet.native_hash(result["request"])
            return result
        peer = FixtureTransport(changed)
        report, code = self.run_fleet("launch", peer)
        self.assertEqual((code, report["status"]), (1, "unconfirmed"))
        self.assertTrue((self.state / "worker-1.attempt.json").exists())
        self.assertFalse((self.state / "worker-1.result.json").exists())
        self.assertFalse((self.state / "worker-2.attempt.json").exists())
        self.assertNotIn(("worker-2", "launch"), peer.calls)

    def test_individually_bounded_policies_cannot_overflow_the_combined_journal(self):
        def oversized(selected, mode, result):
            policy = result["request"]["launch_policy"]
            policy["policy"]["private"] = "x" * (fleet.LIMIT // 2 + 1)
            raw = json.dumps({"schema": fleet.AGENT_POLICY_SCHEMA, "policy": policy["policy"]},
                             sort_keys=True, separators=(",", ":"), ensure_ascii=True, allow_nan=False).encode("utf-8")
            policy["sha256"] = fleet.digest(raw)
            policy["config_path"] = "/home/ubuntu/.config/ntm/.acfs-swarm-" + policy["sha256"] + ".toml"
            result["review_sha256"] = fleet.native_hash(result["request"])
            self.assertLess(len(fleet.encoded(result)), fleet.LIMIT)
            return result
        for mode in ("preview", "launch"):
            peer = FixtureTransport(oversized)
            with self.subTest(mode=mode), self.assertRaisesRegex(fleet.Refused, "state_size_limit"):
                self.run_fleet(mode, peer)
            self.assertEqual(peer.calls, [("worker-1", "preview"), ("worker-2", "preview")])
            self.assertFalse(self.state.exists())

    def test_canonical_provider_and_host_generated_policy_are_required(self):
        fleet.validate_spec(self.spec)
        candidate = copy.deepcopy(self.spec)
        candidate["hosts"][0]["request"]["agents"][1]["agent_type"] = "agy"
        with self.assertRaisesRegex(fleet.Refused, "invalid_agent"):
            fleet.validate_spec(candidate)
        with self.assertRaisesRegex(fleet.Refused, "invalid_native_request"):
            fleet.validate_spec(self.bound["spec"])
        fleet.validate_plan(self.bound, require_policy=True)
        with self.assertRaisesRegex(fleet.Refused, "native_agent_policy_missing"):
            fleet.validate_plan(self.plan, require_policy=True)
        candidate = copy.deepcopy(self.bound)
        candidate["spec"]["hosts"][1]["request"]["agents"][0]["agent_type"] = "claude"
        with self.assertRaisesRegex(fleet.Refused, "native_agent_policy_provider_mismatch"):
            fleet.validate_plan(candidate, require_policy=True)
        with self.assertRaisesRegex(fleet.Refused, "native_agent_policy_missing"):
            fleet.native_argv(self.plan["spec"]["hosts"][0]["request"], "launch")
        with self.assertRaisesRegex(fleet.Refused, "native_agent_policy_missing"), fleet.new_state(self.plan):
            pass
        self.assertFalse(self.state.exists())


class ValidationTests(unittest.TestCase):
    def test_no_inventory_target_totals_or_implicit_launch_selection(self):
        for value in ({"schema_version": 1, "allocations": []}, {"schema": fleet.SPEC_SCHEMA, "hosts": []},
                      {"schema": fleet.SPEC_SCHEMA, "hosts": [host()], "agents": 25}):
            with self.assertRaises(fleet.Refused):
                fleet.validate_spec(value)

    def test_endpoint_and_identity_validation(self):
        variants = [("host", "-oProxyCommand=touch"), ("host", "user@host"), ("host", "https://host"),
                    ("host", "LOCALHOST"), ("host", "bad\nhost"), ("host", "127.1"), ("host", "0.0.0.0"),
                    ("host", "fe80::1%eth0"), ("port", True), ("port", 0), ("port", 65536),
                    ("user", "root"), ("user", "ubuntu -o bad"), ("id", "../bad")]
        for key, value in variants:
            candidate = specification(1)
            candidate["hosts"][0][key] = value
            with self.subTest(key=key, value=value), self.assertRaises(fleet.Refused):
                fleet.validate_spec(candidate)
        for address in ("localhost", "127.0.0.1", "::1", "192.0.2.1", "worker-a.example.com"):
            candidate = specification(1)
            candidate["hosts"][0]["host"] = address
            fleet.validate_spec(candidate)

    def test_duplicate_host_different_user_port_and_ipv4_mapped_alias_rejected(self):
        for addresses in (("worker.example.com", "worker.example.com"), ("127.0.0.1", str(ipaddress.ip_address("::ffff:7f00:1")))):
            candidate = specification()
            candidate["hosts"][0]["host"], candidate["hosts"][1]["host"] = addresses
            candidate["hosts"][1].update(user="other", port=2222)
            with self.assertRaisesRegex(fleet.Refused, "duplicate_endpoint"):
                fleet.validate_spec(candidate)

    def test_duplicate_agent_names_across_hosts_are_rejected_case_insensitively(self):
        candidate = specification()
        candidate["hosts"][1]["request"]["agents"][0]["agent_name"] = "agent1"
        with self.assertRaisesRegex(fleet.Refused, "duplicate_fleet_agent"):
            fleet.validate_spec(candidate)

    def test_strict_native_request_paths_names_providers_and_limits(self):
        for key, value in (("repo", "/"), ("repo", "relative"), ("receipt", "/home/../other"),
                           ("repo", "/double//slash"), ("receipt", "/tmp/file\x00"),
                           ("session", "--option"), ("session", "prefix--option"),
                           ("profile", "unknown"), ("workload", "unknown"), ("accept_warnings", "true"),
                           ("agents", []), ("agents", [{"agent_name": "A", "agent_type": "agy"}])):
            candidate = specification(1)
            candidate["hosts"][0]["request"][key] = value
            with self.subTest(key=key, value=value), self.assertRaises(fleet.Refused):
                fleet.validate_spec(candidate)
        with self.assertRaises(fleet.Refused):
            fleet.validate_spec(specification(17))
        candidate = specification(16)
        for i, h in enumerate(candidate["hosts"]):
            h["request"]["agents"] = [{"agent_name": f"Agent{i}_{j}", "agent_type": "claude"} for j in range(32)]
        with self.assertRaisesRegex(fleet.Refused, "fleet_agent_limit"):
            fleet.validate_spec(candidate)

    def test_json_duplicate_decoded_keys_unicode_and_complexity_bounds(self):
        for raw in (b'{"a":1,"a":2}', b'{"a":1,"\\u0061":2}', b'{"a":NaN}', b'{"a":1e999}',
                    b'{"a":"\\ud800"}', b'{} {}', b'\xff', b'[' * 34 + b'0' + b']' * 34,
                    b' ' * (fleet.LIMIT + 1)):
            with self.subTest(raw=raw[:60]), self.assertRaises(fleet.Refused):
                fleet.decode(raw)
        self.assertEqual(fleet.decode(b'{"a":{"x":1},"b":{"x":2}}'), {"a": {"x": 1}, "b": {"x": 2}})

    def test_native_preview_cannot_hide_reused_receipts_or_missing_admission(self):
        for key, value in (("status", "ready"), ("reconciled_only", True), ("starts_agents", True),
                           ("review_sha256", "0" * 64), ("admission", {}), ("work_dispatched", True)):
            peer = FixtureTransport(lambda h, m, r: {**r, key: value})
            self.assertEqual(fleet.remote_result(host(), "preview", peer)["status"], "unconfirmed")

    def test_warning_and_capacity_limits_are_never_overridden_implicitly(self):
        for admission in ({"status": "warn", "recommendation": "launch_with_review", "recommended_agents": 2, "safe_agents": 2},
                          {"status": "pass", "recommendation": "wait", "recommended_agents": 2, "safe_agents": 2},
                          {"status": "pass", "recommendation": "launch", "recommended_agents": 0, "safe_agents": 2},
                          {"status": "pass", "recommendation": "launch", "recommended_agents": True, "safe_agents": 2}):
            peer = FixtureTransport(lambda h, m, r: {**r, "admission": admission})
            self.assertEqual(fleet.remote_result(host(), "preview", peer)["status"], "unconfirmed")
        selected = host()
        selected["request"]["accept_warnings"] = True
        peer = FixtureTransport(lambda h, m, r: {**r, "admission": {"status": "warn", "recommendation": "launch_with_review", "recommended_agents": 2, "safe_agents": 2}})
        self.assertEqual(fleet.remote_result(selected, "preview", peer)["status"], "admitted")

    def test_ready_requires_exact_request_original_native_targets_and_flags(self):
        variants = [("starts_agents", "true"), ("request", {}), ("work_dispatched", True),
                    ("original_launch_verified", False), ("recovery_provenance", {}), ("targets", []),
                    ("review_sha256", "f" * 64)]
        for key, value in variants:
            peer = FixtureTransport(lambda h, m, r: {**r, key: value})
            self.assertEqual(fleet.remote_result(bound_host(host()), "launch", peer)["status"], "unconfirmed")
        for key, value in (("slot", True), ("agent_name", "Other"), ("agent_type", "codex"),
                           ("pane", "%x"), ("pane_pid", "-1"), ("session_id", "$bad")):
            def mutate(h, m, r):
                r["targets"][0][key] = value
                return r
            self.assertEqual(fleet.remote_result(bound_host(host()), "launch", FixtureTransport(mutate))["status"], "unconfirmed")

    def test_duplicate_panes_and_changed_sessions_are_refused(self):
        selected = host()
        selected["request"]["agents"].append({"agent_name": "Other", "agent_type": "codex"})
        selected = bound_host(selected)
        for key in ("pane", "session_id"):
            def change(h, m, r):
                r["targets"][1][key] = r["targets"][0][key] if key == "pane" else "$9"
                return r
            self.assertEqual(fleet.remote_result(selected, "launch", FixtureTransport(change))["status"], "unconfirmed")


    def test_fresh_launch_without_valid_policy_never_reaches_transport(self):
        for provider in ("claude", "codex", "antigravity"):
            for missing in ("absent", "legacy", "wrong_providers"):
                selected = host()
                selected["request"]["agents"][0]["agent_type"] = provider
                if missing != "absent":
                    key = "antigravity_policy" if missing == "legacy" else "launch_policy"
                    selected["request"][key] = launch_policy(selected["request"])
                    if missing == "wrong_providers":
                        selected["request"][key]["policy"]["providers"] = []
                peer = FixtureTransport()
                fleet.NEW_LAUNCH_ATTEMPTED = False
                with self.subTest(provider=provider, policy=missing):
                    result = fleet.remote_result(selected, "launch", peer)
                    self.assertEqual(result["status"], "unconfirmed")
                    self.assertEqual(peer.calls, [])
                    self.assertFalse(fleet.NEW_LAUNCH_ATTEMPTED)
                    with self.assertRaises(fleet.Refused):
                        fleet.native_argv(selected["request"], "launch")

    def test_rehashed_policy_requires_exact_providers_mode_bindings_and_binaries(self):
        selected = host()
        selected["request"]["agents"] = [
            {"agent_name": "Builder", "agent_type": "codex"},
            {"agent_name": "Designer", "agent_type": "antigravity"},
            {"agent_name": "Reviewer", "agent_type": "claude"}]
        mutations = ("missing_provider", "extra_provider", "duplicate_provider", "unsorted_providers",
                     "alias_provider", "not_a_list", "missing_binding", "extra_binding", "invalid_bindings",
                     "missing_binary", "extra_binary", "invalid_binaries", "invalid_mode")
        for mutation in mutations:
            def corrupt(h, mode, result):
                envelope = result["request"]["launch_policy"]
                policy = envelope["policy"]
                if mutation == "missing_provider":
                    policy["providers"].pop()
                elif mutation == "extra_provider":
                    policy["providers"].append("other")
                elif mutation == "duplicate_provider":
                    policy["providers"].append("codex")
                elif mutation == "unsorted_providers":
                    policy["providers"].reverse()
                elif mutation == "alias_provider":
                    policy["providers"][0] = "antigravity"
                elif mutation == "not_a_list":
                    policy["providers"] = "agy,claude,codex"
                elif mutation == "missing_binding":
                    policy["bindings"].pop("claude")
                elif mutation == "extra_binding":
                    policy["bindings"]["other"] = {}
                elif mutation == "invalid_bindings":
                    policy["bindings"] = []
                elif mutation == "missing_binary":
                    policy["binaries"].pop("codex")
                elif mutation == "extra_binary":
                    policy["binaries"]["other"] = {}
                elif mutation == "invalid_binaries":
                    policy["binaries"] = []
                else:
                    policy["mode"] = "unknown"
                raw = json.dumps({"schema": fleet.AGENT_POLICY_SCHEMA, "policy": policy},
                                 sort_keys=True, separators=(",", ":"), ensure_ascii=True,
                                 allow_nan=False).encode("utf-8")
                envelope["sha256"] = fleet.digest(raw)
                envelope["config_path"] = "/home/ubuntu/.config/ntm/.acfs-swarm-" + envelope["sha256"] + ".toml"
                result["review_sha256"] = fleet.native_hash(result["request"])
                return result
            with self.subTest(mutation=mutation):
                result = fleet.remote_result(selected, "preview", FixtureTransport(corrupt))
                self.assertEqual((result["status"], result["code"]),
                                 ("unconfirmed", "native_agent_policy_provider_mismatch"))



class FilesAndProcessTests(unittest.TestCase):
    def setUp(self):
        self.directory = Path(tempfile.mkdtemp(prefix="acfs-fleet-io-test-"))

    def test_input_limits_no_follow_and_private_permissions(self):
        file = self.directory / "data"
        file.write_bytes(b"content")
        file.chmod(0o600)
        self.assertEqual(fleet.read_input(file), b"content")
        file.chmod(0o644)
        with self.assertRaises(fleet.Refused):
            fleet.read_input(file)
        self.assertEqual(fleet.read_input(file, private=False), b"content")
        link = self.directory / "link"
        link.symlink_to(file)
        with self.assertRaises(OSError):
            fleet.read_input(link, private=False)
        fifo = self.directory / "fifo"
        os.mkfifo(fifo)
        with self.assertRaises(fleet.Refused):
            fleet.read_input(fifo)
        file.chmod(0o600)
        file.write_bytes(b"x" * (fleet.LIMIT + 1))
        with self.assertRaises(fleet.Refused):
            fleet.read_input(file)
        file.write_bytes(b"content")
        os.link(file, self.directory / "hardlink")
        with self.assertRaises(fleet.Refused):
            fleet.read_input(file)

    def test_directory_paths_refuse_links_and_writable_parents(self):
        (self.directory / "alias").symlink_to(self.directory)
        for path in (self.directory / "alias",):
            with self.assertRaises(OSError):
                with fleet.directory_fd(path):
                    self.fail("symlink accepted")
        self.directory.chmod(0o777)
        with self.assertRaises(fleet.Refused):
            with fleet.directory_fd(self.directory):
                self.fail("writable parent accepted")

    def test_durable_publication_is_create_only_and_private(self):
        with fleet.directory_fd(self.directory) as fd:
            fleet.publish(fd, "evidence.json", {"ok": True})
            with self.assertRaises(FileExistsError):
                fleet.publish(fd, "evidence.json", {"ok": False})
        self.assertEqual(json.loads((self.directory / "evidence.json").read_text()), {"ok": True})
        self.assertEqual(stat.S_IMODE((self.directory / "evidence.json").stat().st_mode), 0o600)

    def test_ssh_argv_disables_ambient_configuration_and_quotes_all_remote_values(self):
        selected = host()
        selected["request"]["repo"] = "/data/space ' $(touch never)"
        selected = bound_host(selected)
        with tempfile.TemporaryFile() as known, tempfile.TemporaryFile() as identity:
            args = fleet.ssh_argv(selected, "launch", known.fileno(), identity.fileno())
        self.assertEqual(args[:6], ["/usr/bin/ssh", "-F", "/dev/null", "-T", "-n", "-o"])
        for option in ("BatchMode=yes", "StrictHostKeyChecking=yes", "ForwardAgent=no", "ProxyCommand=none",
                       "ProxyJump=none", "ControlMaster=no", "PermitLocalCommand=no", "SendEnv=-*", "IdentitiesOnly=yes"):
            self.assertIn(option, args)
        self.assertEqual(args[-2], selected["host"])
        self.assertIn("--noprofile --norc -p", args[-1])
        self.assertIn("test ! -L", args[-1])
        import shlex
        tail = args[-1].split('"$HOME/.acfs/scripts/lib/swarm_launch.sh" ', 3)[-1]
        self.assertEqual(shlex.split(tail), fleet.native_argv(selected["request"], "launch"))
        self.assertNotIn("--launch", fleet.native_argv(selected["request"], "reconcile"))

    def test_remote_launch_routes_find_managed_tools_without_loading_profiles(self):
        remote = RemoteShellFixture(self.directory)
        selected = host()
        selected["request"]["repo"] = "/data/project with 'quotes' $(touch NEVER)"
        selected = bound_host(selected)
        for mode in ("preview", "launch", "reconcile"):
            with self.subTest(mode=mode), tempfile.TemporaryFile() as known, tempfile.TemporaryFile() as identity:
                command = fleet.ssh_argv(selected, mode, known.fileno(), identity.fileno())[-1]
                result = remote.run(command)
                self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                value = json.loads(result.stdout)
                self.assertEqual(value["argv"], fleet.native_argv(selected["request"], mode))
                self.assertEqual(value["tools"], {name: str(path / name) for name, path in remote.bins.items()})
                self.assertEqual(value["path"].split(":"),
                                 [str(remote.bins[name]) for name in ("ntm", "codex", "br")]
                                 + ["/usr/local/bin", "/usr/bin", "/bin"])
        self.assertFalse((remote.home / "profile-loaded").exists())
        self.assertFalse((remote.root / "SHOULD_NOT_RUN").exists())
        self.assertFalse((remote.root / "NEVER").exists())

    def test_real_native_preview_launch_and_reconcile_with_nonlogin_path(self):
        from test_swarm_launch import FIXTURE, SCRIPT as native_script, install_launch_policy
        root, repo, lib = self.directory, self.directory / "repo", self.directory / "lib"
        repo.mkdir()
        lib.mkdir()
        bin_dir = root / "home/.local/bin"
        bin_dir.mkdir(parents=True)
        environment = {"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "LAUNCH_TEST_ROOT": str(root)}
        for name in ("ntm", "tmux", "swarm_plan.sh"):
            path = bin_dir / name
            path.write_text(FIXTURE)
            path.chmod(0o755)
        (lib / "swarm_plan.sh").write_text("#!/bin/bash\nexec " + shlex.quote(str(bin_dir / "swarm_plan.sh")) + ' "$@"\n')
        _, state = install_launch_policy(root, lib, bin_dir, environment)
        shutil.copyfile(native_script, lib / "swarm_launch.sh")
        installed = root / "home/.acfs/scripts/lib"
        shutil.copytree(lib, installed)
        shutil.copytree(root / "generated", installed.parent / "generated")
        identity = {}
        if os.geteuid() == 0:
            account = pwd.getpwnam("nobody")
            identity = {"user": account.pw_uid, "group": account.pw_gid, "extra_groups": []}
            saved = json.loads(state.read_text())
            saved["target_user"] = environment["TARGET_USER"] = account.pw_name
            state.write_text(json.dumps(saved))
            for path in [root, *root.rglob("*")]:
                os.chown(path, account.pw_uid, account.pw_gid)
        selected = host()
        selected["request"].update(repo=str(repo), session="project", receipt=str(root / "intent.json"))
        for mode in ("preview", "launch", "reconcile"):
            with tempfile.TemporaryFile() as known, tempfile.TemporaryFile() as key:
                command = fleet.ssh_argv(selected, mode, known.fileno(), key.fileno())[-1]
                result = subprocess.run(["/bin/bash", "--noprofile", "--norc", "-p", "-c", command],
                                        cwd=root, env=environment, capture_output=True, text=True,
                                        timeout=30, **identity)
                self.assertEqual(result.returncode, 0, mode + ": " + result.stdout + result.stderr)
                value = json.loads(result.stdout)
                self.assertEqual(value["status"], "preview" if mode == "preview" else "ready")
                if mode == "preview":
                    selected["request"] = value["request"]
                    self.assertFalse((root / "intent.json").exists())
                    self.assertFalse((root / "spawned").exists())
                else:
                    self.assertEqual(value["targets"][0]["agent_type"], "claude")
        calls = [json.loads(line) for line in (root / "calls").read_text().splitlines()]
        self.assertEqual(sum(name == "ntm" and "--dry-run" not in args and
                             any(arg.startswith("--robot-spawn=") for arg in args) for name, args in calls), 1)

    def test_transport_holds_private_snapshots_not_mutable_input_paths(self):
        def inspect(argv, timeout, env):
            key_path = argv[argv.index("-i") + 1]
            known_path = next(v.split("=", 1)[1] for v in argv if v.startswith("UserKnownHostsFile="))
            self.assertEqual(Path(key_path).read_bytes(), b"PRIVATE IDENTITY")
            self.assertEqual(Path(known_path).read_bytes(), b"KNOWN HOSTS")
            self.assertEqual(stat.S_IMODE(Path(key_path).stat().st_mode), 0o600)
            self.assertNotIn("BASH_ENV", env)
            self.assertNotIn("OPENAI_API_KEY", env)
            return 0, b"{}"
        with fleet.transport(b"KNOWN HOSTS", b"PRIVATE IDENTITY", 30, runner=inspect, ssh=sys.executable) as invoke:
            self.assertEqual(invoke(host(), "preview"), (0, b"{}"))

    def test_real_child_reads_snapshots_when_process_and_procfs_pids_differ(self):
        child = ("import json,sys; from pathlib import Path; "
                 "print(json.dumps([(Path(p).read_text(), Path(p).stat().st_mode & 511) "
                 "for p in sys.argv[1:]]))")
        def inspect(argv, timeout, env):
            key = argv[argv.index("-i") + 1]
            known = next(v.split("=", 1)[1] for v in argv if v.startswith("UserKnownHostsFile="))
            # The child inherits no snapshot FD. It must reopen the controller's
            # actual procfs entry, with the same private modes and exact bytes.
            return fleet.capture([sys.executable, "-I", "-c", child, known, key], timeout, env)
        with patch.object(fleet.os, "getpid", return_value=2147483647):
            with fleet.transport(b"PINNED HOSTS", b"PINNED KEY", 5, runner=inspect, ssh=sys.executable) as invoke:
                code, raw = invoke(host(), "preview")
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(raw), [["PINNED HOSTS", 0o600], ["PINNED KEY", 0o600]])

    def test_snapshot_path_refuses_missing_or_malformed_procfs(self):
        with tempfile.TemporaryFile() as snapshot:
            for pid in ("", "0", "../1", "/proc/1", "1/fd", "1\n", "9" * 21):
                with self.subTest(pid=pid), patch.object(fleet.os, "readlink", return_value=pid):
                    with self.assertRaisesRegex(fleet.Refused, "^procfs_snapshot_unavailable$"):
                        fleet.private_snapshot_path(snapshot.fileno())
            for operation in ("readlink", "stat"):
                with self.subTest(operation=operation), patch.object(
                        fleet.os, operation, side_effect=PermissionError("sensitive system detail")):
                    with self.assertRaisesRegex(fleet.Refused, "^procfs_snapshot_unavailable$"):
                        fleet.private_snapshot_path(snapshot.fileno())

    def test_snapshot_path_rejects_another_file_and_nonprivate_descriptors(self):
        with tempfile.TemporaryFile() as snapshot, tempfile.TemporaryFile() as other:
            closed_fd = snapshot.fileno()
            with patch.object(fleet.os, "stat", return_value=os.fstat(other.fileno())):
                with self.assertRaisesRegex(fleet.Refused, "^procfs_snapshot_unavailable$"):
                    fleet.private_snapshot_path(snapshot.fileno())
            os.fchmod(snapshot.fileno(), 0o640)
            with self.assertRaisesRegex(fleet.Refused, "^procfs_snapshot_unavailable$"):
                fleet.private_snapshot_path(snapshot.fileno())
        for fd in (-1, closed_fd, True, "3"):
            with self.subTest(fd=fd), self.assertRaisesRegex(fleet.Refused, "^procfs_snapshot_unavailable$"):
                fleet.private_snapshot_path(fd)

    def test_real_capture_collects_exit_and_stdout_but_never_exposes_stderr(self):
        code, output = fleet.capture([sys.executable, "-c", "import sys; print('response'); print('SECRET', file=sys.stderr); sys.exit(7)"], 3, {})
        self.assertEqual((code, output), (7, b"response\n"))

    def test_real_capture_closes_stdin_and_ignores_inherited_loader_hooks(self):
        code, output = fleet.capture([sys.executable, "-c", "import sys; print(len(sys.stdin.read()))"], 3, {})
        self.assertEqual((code, output), (0, b"0\n"))

    def test_real_capture_counts_both_streams_together(self):
        source = "import os,time; os.write(1,b'x'*600000); os.write(2,b'y'*600000); time.sleep(5)"
        with self.assertRaisesRegex(fleet.Refused, "ssh_output_limit"):
            fleet.capture([sys.executable, "-c", source], 3, {})

    def test_real_capture_timeout_kills_descendant_with_delayed_write(self):
        marker = self.directory / "must-not-be-created"
        child = "import time; from pathlib import Path; time.sleep(.8); Path(" + repr(str(marker)) + ").write_text('bad')"
        source = "import subprocess,sys; subprocess.Popen([sys.executable,'-c'," + repr(child) + "]); sys.exit(0)"
        started = time.monotonic()
        with self.assertRaisesRegex(fleet.Refused, "ssh_timeout"):
            fleet.capture([sys.executable, "-c", source], .15, {})
        self.assertLess(time.monotonic() - started, 2)
        time.sleep(.9)
        self.assertFalse(marker.exists())

    def test_cli_help_and_rejection_never_require_openssh_or_contact_hosts(self):
        result = subprocess.run([sys.executable, "-B", str(SCRIPT), "--help"], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0)
        self.assertIn("live remote admission", result.stdout)
        result = subprocess.run([sys.executable, "-B", str(SCRIPT), "--ssh", "/tmp/evil"], capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)


if __name__ == "__main__":
    unittest.main()
