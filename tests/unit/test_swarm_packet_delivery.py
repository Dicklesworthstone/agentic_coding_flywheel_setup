"""Real Bash/Python delivery entry point with executable NTM/tmux/br fixtures."""
import hashlib
import json
import os
from pathlib import Path
import shlex
import stat
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/lib/swarm_packet.sh"

FIXTURE = r'''#!/usr/bin/env python3
import hashlib, json, os, pathlib, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
root = pathlib.Path(os.environ["FIXTURE_ROOT"])
mode = os.environ.get("FIXTURE_MODE", "ok")
agent_type = os.environ.get("FIXTURE_AGENT_TYPE", "claude")
with (root / "calls.jsonl").open("a") as f:
    f.write(json.dumps([name, args]) + "\n")
if name == "br":
    assert args == ["ready", "--json"], args
    ready = root / "ready.json"
    if mode == "project-boards":
        board = pathlib.Path(os.environ.get("BEADS_DIR", pathlib.Path.cwd() / ".beads"))
        assert not any(os.environ.get(key) for key in ("BEADS_DB", "BD_DB", "BD_DATABASE", "BEADS_JSONL", "BEADS_CACHE_DIR"))
        ready = board / "ready.json"
    if ready.exists():
        print(ready.read_text())
    else:
        print(json.dumps([] if mode == "closed" else [{"id": "bd-work", "status": "open"}]))
    sys.exit(0)
if name == "tmux":
    assert args[:5] == ["display-message", "-p", "-t", "%42", "#{session_name}\t#{pane_id}\t#{pane_current_path}\t#{pane_dead}\t#{pane_current_command}"], args
    cwd = str(root / "repo") if mode != "wrong-repo" else str(root)
    command = os.environ.get("FIXTURE_NATIVE_COMMAND", "agy-real" if agent_type == "antigravity" else agent_type)
    print("project\t%42\t" + cwd + "\t0\t" + ("bash" if mode == "stale-title" else command))
    sys.exit(0)
assert name == "ntm"
if args[0].startswith("--robot-send-receipt="):
    assert args == ["--robot-send-receipt=work-one", "--robot-format=json"], args
    store = root / "ntm-operation.json"
    if not store.exists():
        print(json.dumps({"success": False, "error_code": "NOT_FOUND"}))
        sys.exit(1)
    recorded = json.loads(store.read_text())
    print(json.dumps({"success": True, "session": "project", "operation": recorded["operation"], "outcome": recorded}))
    sys.exit(0)
assert "--robot-send=project" in args, args
assert "--panes=%42" in args and "--type=" + agent_type in args and "--msg-file=-" in args, args
assert "--robot-format=json" in args and "--no-cass" in args and "--with-memory=false" in args, args
payload = sys.stdin.buffer.read()
assert payload == (root / "expected-prompt").read_bytes()
if "--dry-run" in args:
    assert not any(a.startswith("--op-id=") for a in args)
    if mode == "unsupported":
        print("Unknown option", file=sys.stderr)
        sys.exit(2)
    preview = {"success": True, "session": "project", "dry_run": True, "blocked": False,
               "successful": [], "failed": [], "would_send_to": ["1"]}
    if mode == "shell": preview["would_send_to"] = []
    if mode == "broad": preview["would_send_to"] = ["1", "2"]
    if mode == "injection": preview["cm_injection"] = {"enabled": True, "tokens_added": 10}
    changed_ready = root / "after-preview-ready.json"
    if changed_ready.exists():
        (root / "ready.json").write_bytes(changed_ready.read_bytes())
    print(json.dumps(preview))
    sys.exit(0)
assert "--op-id=work-one" in args and "--dry-run" not in args
response = {"success": True, "session": "project", "targets": ["1"], "successful": ["1"], "failed": [],
            "operation": {"operation_id": "work-one", "status": "completed",
                          "payload_sha256": hashlib.sha256(payload).hexdigest(), "payload_bytes": len(payload),
                          "admissions": [{"target": "1", "state": "submitted"}]}}
if mode == "digest-mismatch": response["operation"]["payload_sha256"] = "0" * 64
if mode == "failed": response["successful"] = []
if mode == "no-operation": del response["operation"]
if mode != "missing-receipt": (root / "ntm-operation.json").write_text(json.dumps(response))
if mode in ("lost-response", "missing-receipt"):
    print("secret-raw-output", file=sys.stderr)
    sys.exit(1)
print(json.dumps(response))
'''


class DeliveryTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="acfs-delivery-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.repo = self.root / "repo"
        self.repo.mkdir()
        self.bin = self.root / "bin"
        self.bin.mkdir()
        # Prefer the target platform's standard-library interpreter over any
        # developer virtualenv startup hooks; the production path still resolves python3.
        if Path("/usr/bin/python3").is_file():
            (self.bin / "python3").symlink_to("/usr/bin/python3")
        for name in ("ntm", "tmux", "br"):
            path = self.bin / name
            path.write_text(FIXTURE)
            path.chmod(0o755)
        self.env = dict(os.environ, PATH=str(self.bin) + os.pathsep + os.environ["PATH"], FIXTURE_ROOT=str(self.root))
        self.packet = self.root / "packet.json"
        self.receipt = self.root / "receipt.json"
        self.prompt = "# ACFS Swarm Startup Packet\n\nImplement bd-work; literal $(touch should-not-exist).\n"
        self.report = {"schema_version": 1, "status": "pass", "repository": {"path": str(self.repo)},
                       "bead": {"id": "bd-work", "status": "open"},
                       "output": {"truncated": False}, "packet_markdown": self.prompt}
        self.write_packet()

    def write_packet(self):
        self.packet.write_text(json.dumps(self.report), encoding="utf-8")
        (self.root / "expected-prompt").write_bytes(self.report["packet_markdown"].encode())
        self.hash = hashlib.sha256(self.packet.read_bytes()).hexdigest()

    def calls(self):
        path = self.root / "calls.jsonl"
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def send_count(self):
        return sum(name == "ntm" and "--robot-send=project" in args and "--dry-run" not in args
                   for name, args in self.calls())

    def invoke(self, send=False, mode="ok", extra=()):
        env = dict(self.env, FIXTURE_MODE=mode)
        args = ["bash", str(SCRIPT), "--deliver", str(self.packet), "--repo", str(self.repo),
                "--session", "project", "--pane", "%42", "--agent-type", "claude",
                "--operation-id", "work-one", "--receipt", str(self.receipt)]
        if send:
            args += ["--expect-sha256", self.hash, "--send"]
        result = subprocess.run(args + list(extra), env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.stderr, "", result.stderr)
        return result.returncode, json.loads(result.stdout)

    def test_preview_has_no_tool_calls_or_writes(self):
        code, report = self.invoke()
        self.assertEqual(code, 0)
        self.assertEqual(report["status"], "preview")
        self.assertEqual(report["request"]["packet_sha256"], self.hash)
        self.assertIn("--expect-sha256", shlex.split(report["send_command"]))
        self.assertEqual(self.calls(), [])
        self.assertFalse(self.receipt.exists())
        self.assertFalse(report["sends_prompt"])

    def test_submit_exact_prompt_and_private_receipt(self):
        code, report = self.invoke(send=True)
        self.assertEqual((code, report["status"]), (0, "submitted"), report)
        self.assertTrue(report["sends_prompt"])
        self.assertFalse(report["agent_execution_verified"])
        self.assertEqual(self.send_count(), 1)
        self.assertEqual(stat.S_IMODE(self.receipt.stat().st_mode), 0o600)
        self.assertNotIn(self.prompt, self.receipt.read_text())
        self.assertFalse((self.repo / "should-not-exist").exists())
        self.assertEqual([name for name, _ in self.calls()], ["br", "tmux", "ntm", "br", "tmux", "ntm"])

    def test_completed_retry_queries_receipt_without_sending(self):
        self.invoke(send=True)
        saved = self.receipt.read_bytes()
        code, report = self.invoke(send=True)
        self.assertEqual((code, report["status"]), (0, "submitted"), report)
        self.assertTrue(report["reconciled_only"])
        self.assertFalse(report["sends_prompt"])
        self.assertEqual(self.send_count(), 1)
        self.assertEqual(self.receipt.read_bytes(), saved)

    def test_antigravity_alias_delivers_and_reconciles_with_canonical_receipt(self):
        self.env["FIXTURE_AGENT_TYPE"] = "antigravity"
        code, report = self.invoke(extra=("--agent-type", "agy"))
        self.assertEqual((code, report["status"]), (0, "preview"), report)
        self.assertEqual(report["request"]["agent_type"], "antigravity")
        self.assertIn("--type=antigravity", report["ntm_argv"])
        self.assertEqual(self.calls(), [])
        code, report = self.invoke(send=True, extra=("--agent-type", "agy"))
        self.assertEqual((code, report["status"]), (0, "submitted"), report)
        self.assertEqual(json.loads(self.receipt.read_text())["request"]["agent_type"], "antigravity")
        saved = self.receipt.read_bytes()
        before = len(self.calls())
        code, report = self.invoke(send=True, extra=("--agent-type", "antigravity"))
        self.assertEqual((code, report["status"]), (0, "submitted"), report)
        self.assertTrue(report["reconciled_only"])
        self.assertFalse(report["sends_prompt"])
        self.assertEqual(self.calls()[before:], [["ntm", ["--robot-send-receipt=work-one", "--robot-format=json"]]])
        self.assertEqual(self.send_count(), 1)
        self.assertEqual(self.receipt.read_bytes(), saved)

    def test_antigravity_delivery_accepts_native_agy_but_not_wrappers_or_other_agents(self):
        self.env["FIXTURE_AGENT_TYPE"] = "antigravity"
        for command in ("python3", "node", "bash", "codex", "antigravity", "agy-locked"):
            with self.subTest(command=command):
                self.env["FIXTURE_NATIVE_COMMAND"] = command
                code, report = self.invoke(send=True, extra=("--agent-type", "antigravity"))
                self.assertEqual(code, 2, report)
                self.assertFalse(self.receipt.exists())
                self.assertEqual(self.send_count(), 0)
        self.env["FIXTURE_NATIVE_COMMAND"] = "agy"
        code, report = self.invoke(send=True, extra=("--agent-type", "antigravity"))
        self.assertEqual((code, report["status"]), (0, "submitted"), report)
        self.assertEqual(self.send_count(), 1)

    def test_lost_response_reconciles_recorded_submission(self):
        code, report = self.invoke(send=True, mode="lost-response")
        self.assertEqual((code, report["status"]), (1, "unconfirmed"))
        self.assertNotIn("secret-raw-output", json.dumps(report))
        code, report = self.invoke(send=True)
        self.assertEqual((code, report["status"]), (0, "submitted"), report)
        self.assertEqual(self.send_count(), 1)

    def test_missing_upstream_receipt_never_resends(self):
        self.invoke(send=True, mode="missing-receipt")
        code, report = self.invoke(send=True)
        self.assertEqual((code, report["status"]), (1, "unconfirmed"))
        self.assertTrue(report["reconciled_only"])
        self.assertEqual(self.send_count(), 1)

    def test_foreign_ready_board_cannot_authorize_delivery(self):
        local = self.repo / ".beads"
        foreign = self.root / "other" / ".beads"
        local.mkdir()
        foreign.mkdir(parents=True)
        self.env.update({k: str(foreign) for k in
                         ("BEADS_DIR", "BEADS_DB", "BD_DB", "BD_DATABASE", "BEADS_JSONL", "BEADS_CACHE_DIR")})
        ready = json.dumps([{"id": "bd-work", "status": "open"}])
        (foreign / "ready.json").write_text(ready)
        (local / "ready.json").write_text("[]")
        code, report = self.invoke(send=True, mode="project-boards")
        self.assertEqual(code, 2)
        self.assertIn("ready queue", report["error"])
        self.assertFalse(self.receipt.exists())
        self.assertEqual(self.send_count(), 0)
        (foreign / "ready.json").write_text("[]")
        (local / "ready.json").write_text(ready)
        code, report = self.invoke(send=True, mode="project-boards")
        self.assertEqual(code, 0, report)
        self.assertEqual(self.send_count(), 1)

    def test_live_closed_bead_blocks_before_receipt(self):
        code, report = self.invoke(send=True, mode="closed")
        self.assertEqual(code, 2)
        self.assertIn("ready queue", report["error"])
        self.assertFalse(self.receipt.exists())
        self.assertEqual(self.send_count(), 0)

    def test_claims_blockers_and_malformed_readiness_never_start_work(self):
        for fields in ({"assignee": "ExistingAgent"}, {"assignee": False}, {"assignee": []},
                       {"assignee": " "}, {"blocked": True}, {"blocked": "false"},
                       {"blocked_by": ["bd-parent"]}, {"blocked_by": ""}, {"blocked_by": None},
                       {"status": "in_progress"}):
            with self.subTest(fields=fields):
                (self.root / "ready.json").write_text(json.dumps([{"id": "bd-work", "status": "open", **fields}]))
                code, report = self.invoke(send=True)
                self.assertEqual(code, 2, report)
                self.assertIn("ready queue", report["error"])
                self.assertFalse(self.receipt.exists())
                self.assertEqual(self.send_count(), 0)
        self.assertTrue(all(name == "br" for name, _ in self.calls()))

    def test_conflicting_duplicate_ids_do_not_mask_claimed_or_closed_work(self):
        for second in ({"id": "bd-work", "status": "closed"},
                       {"id": "bd-work", "status": "in_progress", "assignee": "ExistingAgent"},
                       {"id": "bd-work", "status": "open"}):
            with self.subTest(second=second):
                (self.root / "ready.json").write_text(json.dumps([{"id": "bd-work", "status": "open"}, second]))
                code, report = self.invoke(send=True)
                self.assertEqual(code, 2, report)
                self.assertIn("ambiguous", report["error"])
                self.assertFalse(self.receipt.exists())
        self.assertTrue(all(name == "br" for name, _ in self.calls()))

    def test_claim_or_block_during_preview_is_rechecked_before_intent(self):
        for index, fields in enumerate(({"assignee": "ExistingAgent"}, {"blocked": True}, {"status": "closed"})):
            with self.subTest(fields=fields):
                (self.root / "ready.json").write_text('[{"id":"bd-work","status":"open"}]')
                (self.root / "after-preview-ready.json").write_text(json.dumps([
                    {"id": "bd-work", "status": "open", **fields}]))
                code, report = self.invoke(send=True)
                self.assertEqual(code, 2, report)
                self.assertIn("ready queue", report["error"])
                self.assertFalse(self.receipt.exists())
                self.assertEqual(self.send_count(), 0)
                self.assertEqual(len(self.calls()), (index + 1) * 4)
        self.assertEqual([name for name, _ in self.calls()], ["br", "tmux", "ntm", "br"] * 3)

    def test_null_and_empty_ownership_do_not_block_unclaimed_work(self):
        (self.root / "ready.json").write_text('[{"id":"bd-work","status":"open","assignee":null}]')
        (self.root / "after-preview-ready.json").write_text('[{"id":"bd-work","status":"open","assignee":"","blocked_by":[]}]')
        code, report = self.invoke(send=True)
        self.assertEqual((code, report["status"]), (0, "submitted"), report)
        self.assertEqual(self.send_count(), 1)

    def test_completed_receipt_reconciliation_ignores_later_task_ownership(self):
        self.assertEqual(self.invoke(send=True)[0], 0)
        saved = self.receipt.read_bytes()
        before = len(self.calls())
        (self.root / "ready.json").write_text('[{"id":"bd-work","status":"closed","assignee":"ExistingAgent"}]')
        code, report = self.invoke(send=True)
        self.assertEqual((code, report["status"]), (0, "submitted"), report)
        self.assertTrue(report["reconciled_only"])
        self.assertFalse(report["sends_prompt"])
        self.assertEqual(self.calls()[before:], [["ntm", ["--robot-send-receipt=work-one", "--robot-format=json"]]])
        self.assertEqual(self.send_count(), 1)
        self.assertEqual(self.receipt.read_bytes(), saved)

    def test_wrong_repository_blocks_before_dry_run(self):
        code, _ = self.invoke(send=True, mode="wrong-repo")
        self.assertEqual(code, 2)
        self.assertFalse(self.receipt.exists())
        self.assertFalse(any(name == "ntm" for name, _ in self.calls()))

    def test_shell_with_stale_agent_title_is_not_a_delivery_target(self):
        code, _ = self.invoke(send=True, mode="stale-title")
        self.assertEqual(code, 2)
        self.assertEqual(self.send_count(), 0)
        self.assertFalse(self.receipt.exists())

    def test_shell_broad_unsupported_and_context_injection_block(self):
        for mode in ("shell", "broad", "unsupported", "injection"):
            with self.subTest(mode=mode):
                code, _ = self.invoke(send=True, mode=mode)
                self.assertEqual(code, 2)
                self.assertFalse(self.receipt.exists())
                self.assertEqual(self.send_count(), 0)

    def test_ambiguous_outcome_does_not_claim_success(self):
        code, report = self.invoke(send=True, mode="digest-mismatch")
        self.assertEqual((code, report["status"]), (1, "unconfirmed"))
        self.assertTrue(self.receipt.exists())

    def test_absent_durable_operation_is_not_success(self):
        code, report = self.invoke(send=True, mode="no-operation")
        self.assertEqual((code, report["status"]), (1, "unconfirmed"))

    def test_failed_admission_is_not_success(self):
        code, report = self.invoke(send=True, mode="failed")
        self.assertEqual((code, report["status"]), (1, "unconfirmed"))

    def test_preview_hash_required_and_changed_packet_rejected(self):
        code, _ = self.invoke(extra=("--send",))
        self.assertEqual(code, 2)
        code, _ = self.invoke(send=True, extra=("--expect-sha256", "0" * 64))
        self.assertEqual(code, 2)
        self.assertEqual(self.calls(), [])

    def test_different_request_cannot_reuse_receipt(self):
        self.invoke(send=True)
        before = len(self.calls())
        code, _ = self.invoke(send=True, extra=("--operation-id", "different"))
        self.assertEqual(code, 2)
        self.assertEqual(len(self.calls()), before)
        self.assertEqual(self.send_count(), 1)

    def test_truncated_packet_not_delivered(self):
        self.report["output"]["truncated"] = True
        self.write_packet()
        code, _ = self.invoke(send=True)
        self.assertEqual(code, 2)
        self.assertEqual(self.calls(), [])

    def test_duplicate_keys_rejected_before_tools(self):
        self.packet.write_text('{"schema_version":0,' + json.dumps(self.report)[1:])
        code, _ = self.invoke()
        self.assertEqual(code, 2)
        self.assertEqual(self.calls(), [])

    def test_existing_user_file_not_overwritten(self):
        self.receipt.write_text("user work")
        self.receipt.chmod(0o600)
        code, _ = self.invoke(send=True)
        self.assertEqual(code, 2)
        self.assertEqual(self.receipt.read_text(), "user work")
        self.assertEqual(self.calls(), [])

    def test_receipt_symlink_is_not_followed(self):
        target = self.root / "keep"
        target.write_text("untouched")
        self.receipt.symlink_to(target)
        code, _ = self.invoke(send=True)
        self.assertEqual(code, 2)
        self.assertEqual(target.read_text(), "untouched")
        self.assertEqual(self.calls(), [])

    def test_real_generator_output_can_be_delivered(self):
        (self.repo / "AGENTS.md").write_text("Use current project policy.\n")
        (self.repo / "README.md").write_text("Demo project\n")
        bead = self.root / "bead.json"
        bead.write_text(json.dumps({"id": "bd-work", "title": "Implement core", "status": "open", "priority": 1}))
        generated = subprocess.run(["bash", str(SCRIPT), "--json", "--repo", str(self.repo),
            "--bead-file", str(bead), "--no-live-context"], capture_output=True, text=True, timeout=30)
        self.assertEqual(generated.returncode, 0, generated.stderr)
        self.report = json.loads(generated.stdout)
        self.write_packet()
        code, report = self.invoke(send=True)
        self.assertEqual((code, report["status"]), (0, "submitted"), report)


if __name__ == "__main__":
    unittest.main()
