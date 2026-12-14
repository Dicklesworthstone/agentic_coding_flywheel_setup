#!/usr/bin/env python3
"""Exercise admission through the real Bash/jq CLI; no agents or services run."""
import json
import os
from pathlib import Path
import pwd
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
PLANNER = ROOT / "scripts/lib/swarm_plan.sh"


def healthy_status():
    return {
        "schema_version": 1, "status": "pass",
        "host": {"status": "pass", "cpu_count": 64, "load_1m": 8,
                 "mem_available_kb": 134217728, "swap_total_kb": 8388608,
                 "swap_free_kb": 8388608, "memory_psi_some_avg60": 0.05,
                 "memory_psi_full_avg60": 0.01, "warnings": []},
        "probes": {
            "agent_mail": {"status": "pass", "available": True, "healthy": True},
            "beads": {"status": "pass", "available": True, "ready_count": 12,
                      "in_progress_count": 0},
            "bv": {"status": "pass", "available": True, "robot_ok": True},
            "rch": {"status": "pass", "available": True, "status_json_ok": True,
                    "queue_json_ok": True, "queue_depth": 0, "active_build_count": 0,
                    "workers_total": 8, "workers_healthy": 8, "workers_busy": 0,
                    "workers_offline": 0, "slots_total": 32, "slots_available": 24,
                    "pressure_warning_count": 0, "stale_worker_count": 0},
            "ntm": {"status": "pass", "available": True, "robot_status_ok": True,
                    "tmux_available": True, "tmux_session_count": 2},
        },
    }


def healthy_capacity():
    return {
        "schema_version": 1, "status": "pass",
        "capacity": {"recommended_agent_count": 44, "safe_agent_count": 64,
                     "max_agent_count": 80},
        "profile_check": {"status": "pass"}, "recommendations": [],
    }


@unittest.skipUnless(shutil.which("bash") and shutil.which("jq"), "requires Bash and jq")
class SwarmAdmissionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="acfs-admission-")
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.status = healthy_status()
        self.capacity = healthy_capacity()
        self.state = self.directory / ".acfs/state.json"
        self.state.parent.mkdir()
        self.env = dict(os.environ, HOME=str(self.directory), TARGET_HOME=str(self.directory),
                        TARGET_USER=pwd.getpwuid(os.geteuid()).pw_name, ACFS_HOME=str(self.state.parent),
                        ACFS_STATE_FILE="", ACFS_SYSTEM_STATE_FILE=str(self.directory / "system.json"))

    def run_plan(self, agents=10, human=False, profile="balanced"):
        status_file = self.directory / "status.json"
        status_file.write_text(json.dumps(self.status), encoding="utf-8")
        capacity_file = self.directory / "capacity.json"
        capacity_file.write_text(json.dumps(self.capacity), encoding="utf-8")
        collector = self.directory / "capacity.sh"
        collector.write_text('#!/bin/bash\ncat -- "$ACFS_TEST_CAPACITY_FILE"\n', encoding="utf-8")
        env = dict(self.env, ACFS_SWARM_CAPACITY_SCRIPT=str(collector),
                   ACFS_TEST_CAPACITY_FILE=str(capacity_file))
        result = subprocess.run(
            ["bash", str(PLANNER), "--status-file", str(status_file), "--agents", str(agents),
             "--profile", profile] + ([] if human else ["--json"]),
            env=env, capture_output=True, text=True, timeout=15, check=False,
        )
        self.assertEqual(result.stderr, "", result.stderr)
        if human:
            return result.returncode, result.stdout
        report = json.loads(result.stdout)
        self.assertEqual(result.returncode, report["exit_code"])
        self.assertTrue(report["safety"]["read_only"])
        self.assertFalse(report["safety"]["launches_agents"])
        return result.returncode, report

    def assert_wait(self, report):
        self.assertEqual(report["quiesce_advisory"]["recommendation"], "wait")
        self.assertFalse(report["launch_profile"]["recommended"])
        for field in ("command", "agent_count", "label", "mix"):
            self.assertIsNone(report["launch_profile"][field], field)
        self.assertIsNone(report["recommended_agents"])
        self.assertIsNone(report["quiesce_advisory"]["recommended_agents"])
        self.assertIn(report["recommendation"], ("block", "defer_or_reduce"))
        self.assertTrue(report["quiesce_advisory"]["reasons"])
        for example in report["examples"]:
            self.assertNotIn(example["recommendation"], ("launch", "launch_with_review"))

    def test_healthy_launch_and_mix(self):
        for profile, counts in (("balanced", [4, 4, 2]), ("codex-heavy", [2, 6, 2]),
                                ("review-heavy", [3, 3, 4]), ("docs-heavy", [2, 2, 6])):
            with self.subTest(profile=profile):
                code, report = self.run_plan(profile=profile)
                self.assertEqual(code, 0)
                self.assertEqual(report["recommendation"], "launch")
                self.assertEqual(report["launch_profile"]["agent_count"], 10)
                self.assertEqual(sum(report["launch_profile"]["mix"].values()), 10)
                self.assertEqual(report["launch_profile"]["mix"], dict(zip(("cc", "cod", "agy"), counts)))
                self.assertTrue(report["launch_profile"]["not_executed"])

    def test_selected_agent_mix_honors_scope_and_weighted_rounding(self):
        custom = self.directory / "chosen checkpoint.json"
        self.env["ACFS_STATE_FILE"] = str(custom)
        self.state.write_text("unrelated canonical checkpoint")
        cases = [
            (["codex"], "balanced", 10, [0, 10, 0]),
            (["claude"], "docs-heavy", 10, [10, 0, 0]),
            (["antigravity"], "codex-heavy", 10, [0, 0, 10]),
            (["claude", "codex"], "codex-heavy", 10, [3, 7, 0]),
            (["claude", "antigravity"], "balanced", 10, [7, 0, 3]),
            (["codex", "antigravity"], "docs-heavy", 10, [0, 3, 7]),
            (["claude", "codex"], "review-heavy", 1, [0, 1, 0]),
        ]
        for agents, profile, count, expected in cases:
            with self.subTest(agents=agents, profile=profile):
                custom.write_text(json.dumps({
                    "mode": "safe", "target_home": str(self.directory), "target_user": self.env["TARGET_USER"],
                    "module_selection": {"schema_version": 1,
                        "selected_modules": ["stack.ntm", *("agents." + name for name in agents)]},
                }))
                code, report = self.run_plan(agents=count, profile=profile)
                self.assertEqual(code, 0, report)
                self.assertEqual(report["inputs"]["agent_selection"]["mode"], "safe")
                mix = dict(zip(("cc", "cod", "agy"), expected))
                self.assertEqual(report["launch_profile"]["mix"], mix)
                for flag, number in mix.items():
                    self.assertIn(f"--{flag}={number}", report["launch_profile"]["command"].split())

    def test_invalid_or_empty_launch_scope_blocks_before_live_probes(self):
        marker = self.directory / "probe-ran"
        probe = self.directory / "unexpected.sh"
        probe.write_text('echo unexpected > "$HOME/probe-ran"\nexit 90\n')
        self.env.update(ACFS_SWARM_STATUS_SCRIPT=str(probe), ACFS_SWARM_CAPACITY_SCRIPT=str(probe))
        for state, reason in (
            ('{"mode":"safe","mode":"vibe"}', "Cannot validate"),
            ('{"mode":"safe","target_user":"another-account"}', "Cannot validate"),
            ('{"mode":"safe","module_selection":{"schema_version":1,"selected_modules":["agents.unknown"]}}',
             "Cannot validate"),
            ('{"mode":"safe","module_selection":{"schema_version":1,"selected_modules":["agents.claude"]}}',
             "NTM is outside"),
            ('{"mode":"safe","module_selection":{"schema_version":1,"selected_modules":["stack.ntm"]}}',
             "No native swarm provider"),
        ):
            with self.subTest(state=state):
                self.state.write_text(state)
                result = subprocess.run(["bash", str(PLANNER), "--agents", "2", "--json"],
                    env=self.env, capture_output=True, text=True, timeout=15)
                self.assertEqual(result.returncode, 2)
                report = json.loads(result.stdout)
                self.assert_wait(report)
                self.assertEqual(report["checks"][0]["id"], "agent_selection")
                self.assertIn(reason, report["recommended_action"])
                self.assertFalse(marker.exists())
                self.assertEqual(self.state.read_text(), state)

    def test_high_load_waits_without_command(self):
        self.status["host"]["load_1m"] = 80
        code, report = self.run_plan()
        self.assertEqual(code, 1)
        self.assert_wait(report)

    def test_low_and_zero_memory_wait(self):
        for available in (2097152, 0):
            with self.subTest(available=available):
                self.status["host"]["mem_available_kb"] = available
                code, report = self.run_plan()
                self.assertEqual(code, 1)
                self.assert_wait(report)

    def test_swap_headroom_boundaries_and_swapless_host(self):
        for total, free, expected in ((1000, 101, 0), (1000, 100, 1),
                                      (1000, 0, 1), (0, 0, 0)):
            with self.subTest(total=total, free=free):
                self.status["host"].update(swap_total_kb=total, swap_free_kb=free)
                code, report = self.run_plan()
                self.assertEqual(code, expected)
                pressure = next(c for c in report["checks"] if c["id"] == "host_pressure")
                self.assertEqual(pressure["status"], "warn" if expected else "pass")
                if expected:
                    self.assert_wait(report)
                    self.assertIn("Swap", pressure["summary"])
                    self.assertEqual(report["safe_agents"], 64, "live pressure must not rewrite static sizing")
                else:
                    self.assertEqual(report["recommendation"], "launch")

    def test_memory_psi_thresholds_wait_without_launch_advice(self):
        for full, expected in ((0.99, 0), (1, 1), (9.99, 1), (10, 2), (100, 2)):
            with self.subTest(full=full):
                self.status["host"].update(memory_psi_some_avg60=full,
                                           memory_psi_full_avg60=full)
                code, report = self.run_plan()
                self.assertEqual(code, expected)
                pressure = next(c for c in report["checks"] if c["id"] == "host_pressure")
                self.assertEqual(pressure["status"], {0: "pass", 1: "warn", 2: "fail"}[expected])
                if expected:
                    self.assert_wait(report)
                    self.assertIn("memory pressure", pressure["summary"].lower())
                    self.assertTrue(any("memory_psi_full_avg60=" in d for d in pressure["details"]))
                else:
                    self.assertEqual(report["recommendation"], "launch")

    def test_known_severe_psi_remains_a_failure_with_missing_swap(self):
        self.status["host"].update(swap_free_kb=None, memory_psi_some_avg60=20,
                                   memory_psi_full_avg60=10)
        code, report = self.run_plan()
        self.assertEqual(code, 2)
        self.assert_wait(report)
        pressure = next(c for c in report["checks"] if c["id"] == "host_pressure")
        self.assertEqual(pressure["status"], "fail")
        self.assertIn("memory pressure", pressure["summary"].lower())

    def test_high_some_psi_alone_does_not_imply_full_stall(self):
        self.status["host"].update(memory_psi_some_avg60=70, memory_psi_full_avg60=0.01)
        code, report = self.run_plan()
        self.assertEqual(code, 0)
        self.assertEqual(report["recommendation"], "launch")

    def test_memory_pressure_human_output_has_no_spawn(self):
        for host_change in ({"swap_total_kb": 1000, "swap_free_kb": 100},
                            {"memory_psi_some_avg60": 1, "memory_psi_full_avg60": 1},
                            {"memory_psi_some_avg60": 10, "memory_psi_full_avg60": 10}):
            with self.subTest(host_change=host_change):
                self.status = healthy_status()
                self.status["host"].update(host_change)
                code, text = self.run_plan(human=True)
                self.assertIn(code, (1, 2))
                self.assertNotIn("ntm spawn", text)
                self.assertNotIn("Launch command", text)

    def test_stale_work_waits(self):
        self.status["probes"]["beads"]["stale_in_progress_count"] = 1
        code, report = self.run_plan()
        self.assertEqual(code, 1)
        self.assert_wait(report)

    def test_explicit_zero_safe_capacity_never_falls_back_to_maximum(self):
        self.capacity["capacity"]["safe_agent_count"] = 0
        code, report = self.run_plan()
        self.assertEqual(code, 2)
        self.assert_wait(report)

    def test_missing_safe_capacity_uses_legacy_maximum(self):
        del self.capacity["capacity"]["safe_agent_count"]
        code, report = self.run_plan()
        self.assertEqual(code, 0)
        self.assertEqual(report["safe_agents"], 80)

    def test_zero_recommended_capacity_waits(self):
        self.capacity["capacity"]["recommended_agent_count"] = 0
        code, report = self.run_plan()
        self.assertEqual(code, 1)
        self.assert_wait(report)

    def test_capacity_failure_cannot_be_overridden_by_profile_pass(self):
        self.capacity["status"] = "fail"
        code, report = self.run_plan()
        self.assertEqual(code, 2)
        self.assert_wait(report)

    def test_capacity_warning_survives_profile_pass(self):
        self.capacity["status"] = "warn"
        code, report = self.run_plan()
        self.assertEqual(code, 1)
        self.assertEqual(report["recommendation"], "launch_with_review")
        self.assertEqual(report["quiesce_advisory"]["recommendation"], "proceed")
        self.assertEqual(report["quiesce_advisory"]["recommended_agents"], 10)
        self.assertEqual(report["quiesce_advisory"]["reasons"], report["warnings"])

    def test_reviewable_warnings_do_not_invent_a_smaller_launch_size(self):
        for probe, change, check in (
            ("beads", {"in_progress_count": 1}, "active_work"),
            ("agent_mail", {"status": "warn", "healthy": False}, "coordination_health"),
            ("rch", {"queue_depth": 1, "slots_available": 10}, "rch_pressure"),
        ):
            with self.subTest(check=check):
                self.status = healthy_status()
                self.status["probes"][probe].update(change)
                code, report = self.run_plan()
                self.assertEqual(code, 1)
                self.assertEqual(report["recommendation"], "launch_with_review")
                self.assertEqual(report["recommended_agents"], 10)
                self.assertEqual(report["quiesce_advisory"]["recommendation"], "proceed")
                self.assertEqual(report["quiesce_advisory"]["recommended_agents"], 10)
                self.assertEqual(report["quiesce_advisory"]["reasons"], report["warnings"])
                self.assertIn("review", report["quiesce_advisory"]["action"].lower())
                self.assertTrue(any(c["id"] == check and c["status"] == "warn"
                                    for c in report["checks"]))

    def test_busy_rch_scales_down_to_free_slots(self):
        self.status["probes"]["rch"].update(queue_depth=7, slots_available=4)
        code, report = self.run_plan()
        self.assertEqual(code, 1)
        self.assertEqual(report["launch_profile"]["agent_count"], 4)
        self.assertEqual(report["quiesce_advisory"]["recommendation"], "scale_down")

    def test_rch_slots_cannot_raise_host_recommendation(self):
        self.capacity["capacity"]["recommended_agent_count"] = 3
        self.status["probes"]["rch"].update(queue_depth=1, slots_available=8)
        code, report = self.run_plan()
        self.assertEqual(code, 1)
        self.assertEqual(report["recommended_agents"], 3)
        self.assertEqual(report["launch_profile"]["agent_count"], 3)

    def test_zero_slots_wait_even_without_reported_queue(self):
        for queued in (0, 3):
            with self.subTest(queued=queued):
                self.status["probes"]["rch"].update(queue_depth=queued, slots_available=0)
                code, report = self.run_plan()
                self.assertEqual(code, 1)
                self.assert_wait(report)

    def test_failed_queue_probe_waits(self):
        self.status["probes"]["rch"]["queue_json_ok"] = False
        code, report = self.run_plan()
        self.assertEqual(code, 1)
        self.assert_wait(report)

    def test_stale_worker_telemetry_waits(self):
        self.status["probes"]["rch"]["stale_worker_count"] = 1
        code, report = self.run_plan()
        self.assertEqual(code, 1)
        self.assert_wait(report)

    def test_hard_coordination_block(self):
        self.status["probes"]["agent_mail"]["available"] = False
        code, report = self.run_plan()
        self.assertEqual(code, 2)
        self.assert_wait(report)

    def test_waiting_human_output_has_no_spawn(self):
        self.status["host"]["load_1m"] = 100
        code, text = self.run_plan(human=True)
        self.assertEqual(code, 1)
        self.assertIn("Wait before launching", text)
        self.assertNotIn("ntm spawn", text)
        self.assertNotIn("Launch command", text)


if __name__ == "__main__":
    unittest.main()
