#!/usr/bin/env python3
"""Exercise runtime verification and agent setup through installed Onboard."""

import errno
import json
import os
from pathlib import Path
import pty
import pwd
import re
import select
import shutil
import signal
import stat
import subprocess
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parents[2]


class InstalledOnboard:
    def __init__(self, *, custom_bin=False, linked=True, checkpoint=True, omit=()):
        self.root = Path(tempfile.mkdtemp(prefix="acfs-onboard-runtime-"))
        self.home = self.root / "target home"
        self.runtime = self.home / ".acfs"
        self.bin = self.home / ("custom bin" if custom_bin else ".local/bin")
        self.bin.mkdir(parents=True)
        self.user = pwd.getpwuid(os.getuid()).pw_name
        assets = {
            "packages/onboard/onboard.sh": "onboard/onboard.sh",
            "scripts/lib/state.sh": "scripts/lib/state.sh",
            "scripts/lib/progress.sh": "scripts/lib/progress.sh",
            "scripts/lib/gum_ui.sh": "scripts/lib/gum_ui.sh",
            "scripts/lib/logging.sh": "scripts/lib/logging.sh",
            "scripts/services-setup.sh": "scripts/services-setup.sh",
            "scripts/generated/manifest_index.sh": "scripts/generated/manifest_index.sh",
        }
        for source, relative in assets.items():
            if relative in omit:
                continue
            destination = self.runtime / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / source, destination)
        self.entrypoint = self.runtime / "onboard/onboard.sh"
        self.entrypoint.chmod(0o755)
        self.command = self.bin / "onboard"
        if linked:
            self.command.symlink_to(self.entrypoint)
        else:
            # The generated installer publishes a copy before finalize
            # replaces it with the authored link into the deployed runtime.
            shutil.copy2(self.entrypoint, self.command)
        self.lessons = self.runtime / "onboard/lessons"
        if "lessons" not in omit:
            self.lessons.mkdir()
            (self.lessons / "00_welcome.md").write_text("# Welcome\nStart here.\n")
            (self.lessons / "07_workflow.md").write_text("# Workflow\nUse the installed tools.\n")
        self.state = self.runtime / "state.json"
        self.policy = {
            "schema_version": 3,
            "target_user": self.user,
            "target_home": str(self.home),
            "mode": "safe",
            "bin_dir": str(self.bin),
            "module_selection": {
                "schema_version": 1,
                "selected_modules": ["acfs.onboard"],
            },
        }
        if checkpoint:
            self.state.write_text(json.dumps(self.policy))
            self.state.chmod(0o600)
        self.environment = {
            "PATH": f"{self.bin}:/usr/bin:/bin",
            "HOME": str(self.home),
            "TARGET_HOME": str(self.home),
            "TARGET_USER": self.user,
            "ACFS_HOME": str(self.runtime),
            "ACFS_BIN_DIR": str(self.bin),
            "ACFS_SYSTEM_STATE_FILE": str(self.root / "absent-system-state.json"),
            "TERM": "dumb",
            "NO_COLOR": "1",
            "LC_ALL": "C.UTF-8",
            "ACFS_LOCAL_PROGRESS": "off",
        }

    def select_agents(self, *modules):
        self.policy["module_selection"]["selected_modules"] = ["acfs.onboard", *modules]
        self.state.write_text(json.dumps(self.policy))

    def install_agent_sentinel(self, command):
        binary = self.bin / command
        binary.write_text(
            '#!/bin/sh\n'
            'printf "unexpected provider execution\\n" >&2\n'
            'printf "%s\\n" "$0" >> "$HOME/provider-executed"\n'
            'exit 99\n'
        )
        binary.chmod(0o755)

    def install_core_lessons(self):
        for name in (
            "04_agents_login.md", "05_ntm_core.md",
            "06_ntm_command_palette.md", "07_flywheel_loop.md",
        ):
            shutil.copy2(ROOT / "acfs/onboard/lessons" / name, self.lessons / name)
        # Keep stable lesson 7 unique in this fixture's installed curriculum.
        (self.lessons / "07_workflow.md").rename(self.lessons / "50_workflow.md")

    def snapshot(self):
        result = {}
        for path in (self.root, *sorted(self.root.rglob("*"))):
            metadata = path.lstat()
            value = None
            if path.is_symlink():
                value = os.readlink(path)
            elif path.is_file():
                value = path.read_bytes()
            result[str(path.relative_to(self.root))] = (
                stat.S_IFMT(metadata.st_mode), stat.S_IMODE(metadata.st_mode),
                metadata.st_mtime_ns, value,
            )
        return result


class OnboardRuntimeTests(unittest.TestCase):
    def run_readonly(self, fixture, *arguments):
        before = fixture.snapshot()
        result = subprocess.run(
            [str(fixture.command), *arguments], cwd=fixture.root,
            env=fixture.environment, stdin=subprocess.DEVNULL,
            text=True, capture_output=True, timeout=12,
        )
        self.assertEqual(fixture.snapshot(), before,
                         "Onboard verification changed files:\n" + result.stdout + result.stderr)
        return result

    def assert_ready(self, fixture):
        result = self.run_readonly(fixture, "--check-runtime")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Onboarding runtime is ready (2 lessons).", result.stdout)

    def assert_broken(self, fixture, message):
        result = self.run_readonly(fixture, "--check-runtime")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn(message, result.stderr)
        help_result = self.run_readonly(fixture, "--help")
        self.assertEqual(help_result.returncode, 0, help_result.stdout + help_result.stderr)
        self.assertIn("ACFS Onboarding Tutorial", help_result.stdout)

    def test_curriculum_tracks_selected_tools_without_renumbering_or_losing_progress(self):
        fixture = InstalledOnboard()
        for name in ("02_ssh_basics.md", "03_tmux_basics.md", "09_ru.md",
                     "17_rch.md", "18_wa.md", "41_pi.md"):
            shutil.copy2(ROOT / "acfs/onboard/lessons" / name, fixture.lessons / name)
        # Deliberately omit the RCH binary. A selected tool's tutorial should
        # remain available when the operator needs to learn or repair it.
        fixture.select_agents("stack.rch")
        progress = fixture.runtime / "onboard_progress.json"

        def run(*args):
            return subprocess.run([str(fixture.command), *args], cwd=fixture.root,
                                  env=fixture.environment, stdin=subprocess.DEVNULL,
                                  text=True, capture_output=True, timeout=20)

        unavailable = run("9")
        self.assertNotEqual(unavailable.returncode, 0)
        self.assertIn("stack.ru", unavailable.stderr)
        self.assertFalse(progress.exists())
        # Old progress used indexes into [0, 2, 3, 7, 9, 17, 18, 41].
        progress.write_text(json.dumps({"version": 1, "completed": [4, 5],
                                        "current": 4, "started_at": "2025-01-01T00:00:00Z"}))
        listing = run("list")
        self.assertEqual(listing.returncode, 0, listing.stderr)
        self.assertIn("1/4 lessons", listing.stdout)
        self.assertIn("Remote Compilation Helper", listing.stdout)
        self.assertNotIn("Multi-Repo Mastery", listing.stdout)
        self.assertNotIn("WezTerm Automata", listing.stdout)
        self.assertEqual(json.loads(progress.read_text())["completed"], [9, 17])

        ssh = run("2")
        self.assertEqual(ssh.returncode, 0, ssh.stderr)
        self.assertIn("onboard 7", ssh.stdout)
        self.assertNotIn("onboard 3", ssh.stdout)
        self.assertEqual(json.loads(progress.read_text())["completed"], [9, 17])

        fixture.select_agents("stack.ru")
        listing = run("status")
        self.assertEqual(listing.returncode, 0, listing.stderr)
        self.assertIn("1/4 lessons", listing.stdout)
        self.assertIn("Multi-Repo Mastery", listing.stdout)
        self.assertNotIn("Remote Compilation Helper", listing.stdout)
        # Unscoped legacy installs still expose every shipped lesson.
        fixture.state.unlink()
        listing = run("status")
        self.assertEqual(listing.returncode, 0, listing.stderr)
        self.assertIn("2/8 lessons", listing.stdout)
        self.assertIn("WezTerm Automata", listing.stdout)

    def test_help_lists_saved_curriculum_and_remains_read_only_for_recovery(self):
        fixture = InstalledOnboard()
        for name in ("09_ru.md", "17_rch.md"):
            shutil.copy2(ROOT / "acfs/onboard/lessons" / name, fixture.lessons / name)
        fixture.select_agents("stack.rch")
        result = self.run_readonly(fixture, "--help")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("17 - RCH:", result.stdout)
        self.assertNotIn("9 - RU:", result.stdout)

        fixture.state.write_text("{")
        result = self.run_readonly(fixture, "help")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("complete lesson catalog for recovery", result.stderr)
        self.assertIn("9 - RU:", result.stdout)
        self.assertIn("17 - RCH:", result.stdout)

        fixture.state.unlink()
        result = self.run_readonly(fixture, "-h")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("9 - RU:", result.stdout)
        self.assertIn("17 - RCH:", result.stdout)

    def test_actual_installed_commands_verify_minimal_scope_in_both_bin_layouts(self):
        for custom_bin in (False, True):
            for linked in (False, True):
                with self.subTest(custom_bin=custom_bin, linked=linked):
                    fixture = InstalledOnboard(custom_bin=custom_bin, linked=linked)
                    self.assert_ready(fixture)
                    self.assertFalse((fixture.runtime / "onboard_progress.json").exists())
                    self.assertFalse((fixture.runtime / "local_progress.json").exists())

    def test_verification_preserves_malformed_progress_and_existing_milestones(self):
        fixture = InstalledOnboard(custom_bin=True)
        (fixture.runtime / "onboard_progress.json").write_text('{"completed":')
        (fixture.runtime / "local_progress.json").write_text('{"events":["unchanged"]}')
        self.assert_ready(fixture)

    def test_missing_state_runtime_fails_with_and_without_a_checkpoint(self):
        for checkpoint in (False, True):
            with self.subTest(checkpoint=checkpoint):
                fixture = InstalledOnboard(checkpoint=checkpoint, omit=("scripts/lib/state.sh",))
                self.assert_broken(fixture, "runtime")

    def test_missing_catalog_fails_with_and_without_a_checkpoint(self):
        for checkpoint in (False, True):
            with self.subTest(checkpoint=checkpoint):
                fixture = InstalledOnboard(checkpoint=checkpoint,
                                           omit=("scripts/generated/manifest_index.sh",))
                self.assert_broken(fixture, "catalogue")

    def test_damaged_catalog_is_parsed_as_data_even_without_saved_scope(self):
        for catalog in ('ACFS_MODULES_IN_ORDER=(\n',
                        'ACFS_MODULES_IN_ORDER=(\n  "agents.codex"\n)\n',
                        'touch "$HOME/catalog-executed"\n'):
            with self.subTest(catalog=catalog):
                fixture = InstalledOnboard(checkpoint=False)
                (fixture.runtime / "scripts/generated/manifest_index.sh").write_text(catalog)
                self.assert_broken(fixture, "catalogue")
                self.assertFalse((fixture.home / "catalog-executed").exists())

    def test_missing_or_empty_lesson_directory_fails(self):
        for empty_directory in (False, True):
            with self.subTest(empty_directory=empty_directory):
                fixture = InstalledOnboard(omit=("lessons",))
                if empty_directory:
                    fixture.lessons.mkdir()
                self.assert_broken(fixture, "No onboarding lessons")

    def test_each_discovered_lesson_must_be_a_readable_nonempty_file(self):
        for damage in ("empty", "dangling-link", "directory"):
            with self.subTest(damage=damage):
                fixture = InstalledOnboard()
                damaged = fixture.lessons / "08_damaged.md"
                if damage == "empty":
                    damaged.touch()
                elif damage == "dangling-link":
                    damaged.symlink_to(fixture.root / "missing-lesson.md")
                else:
                    damaged.mkdir()
                self.assert_broken(fixture, "lesson is missing, unreadable, or empty")

    def test_invalid_saved_scope_fails_without_repairing_progress(self):
        for invalid in ('{"module_selection":',
                        json.dumps({"module_selection": {"schema_version": 9,
                                                         "selected_modules": ["acfs.onboard"]}})):
            with self.subTest(invalid=invalid):
                fixture = InstalledOnboard()
                fixture.state.write_text(invalid)
                (fixture.runtime / "onboard_progress.json").write_text("malformed progress")
                self.assert_broken(fixture, "Saved onboarding selection is invalid")

    def test_explicit_checkpoint_validates_the_saved_target_without_default_fallback(self):
        fixture = InstalledOnboard(custom_bin=True)
        custom_state = fixture.home / "custom-checkpoint.json"
        custom_state.write_text(json.dumps(fixture.policy))
        fixture.environment["ACFS_STATE_FILE"] = str(custom_state)
        self.assert_ready(fixture)
        foreign_policy = dict(fixture.policy, target_home=str(fixture.root / "another home"))
        custom_state.write_text(json.dumps(foreign_policy))
        self.assert_broken(fixture, "Saved onboarding selection is invalid")

    def test_legacy_install_without_checkpoint_still_checks_runtime_and_lessons(self):
        fixture = InstalledOnboard(checkpoint=False)
        self.assert_ready(fixture)
        self.assertFalse(fixture.state.exists())

    def test_info_counts_the_lessons_onboard_offers(self):
        def info(fixture):
            result = subprocess.run(
                ["bash", str(fixture.runtime / "scripts/lib/info.sh"), "--json"], cwd=fixture.root,
                env=fixture.environment, stdin=subprocess.DEVNULL,
                text=True, capture_output=True, timeout=30,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            onboard = json.loads(result.stdout)["onboard"]
            return onboard["lessons_completed"], onboard["total_lessons"], onboard["next_lesson"]

        fixture = InstalledOnboard()
        shutil.copy2(ROOT / "scripts/lib/info.sh", fixture.runtime / "scripts/lib/info.sh")
        (fixture.lessons / "09_ru.md").write_text("# Repo Updater\n")
        (fixture.lessons / "10_dcg.md").write_text("# Command Guard\n")
        # Lesson 9 was completed before ru was left out of this installation.
        (fixture.runtime / "onboard_progress.json").write_text(
            json.dumps({"completed": [0, 7, 9], "current": 7}))
        self.assertEqual(info(fixture), (2, 2, "All complete!"))
        fixture.policy["module_selection"]["selected_modules"] = ["acfs.onboard", "stack.dcg"]
        fixture.state.write_text(json.dumps(fixture.policy))
        self.assertEqual(info(fixture), (2, 3, "Lesson 10 - Command Guard"))
        # Without a saved selection, everything is offered.
        fixture.state.unlink()
        self.assertEqual(info(fixture), (3, 4, "Lesson 10 - Command Guard"))

    def test_runtime_check_rejects_extra_arguments_without_changing_files(self):
        fixture = InstalledOnboard()
        result = self.run_readonly(fixture, "--check-runtime", "reset")
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn("does not accept additional arguments", result.stderr)


@unittest.skipIf(os.geteuid() == 0, "target-owned agent binaries are intentionally ignored as root")
class OnboardAgentSetupTests(unittest.TestCase):
    AGENTS = (
        ("agents.opencode", "opencode", "OpenCode", "opencode auth login"),
        ("agents.omp", "omp", "oh-my-pi", "local models may need no"),
        ("agents.grok", "grok", "Grok CLI", "grok login --device-auth"),
        ("stack.pi_agent_rust", "pi", "Pi Agent", "local models may need no login"),
    )

    def run_screen(self, fixture, *, inputs="", setup="", command="show_auth_flow"):
        before = fixture.snapshot()
        result = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-c",
             'source "$1"\nset -euo pipefail\nhas_gum() { return 1; }\n'
             'clear() { :; }\n' + setup + "\n" + command,
             "onboard-agent-setup-test", str(fixture.command)],
            cwd=fixture.root, env=fixture.environment, input=inputs,
            text=True, capture_output=True, timeout=15,
        )
        self.assertEqual(fixture.snapshot(), before,
                         "Reviewing setup changed files:\n" + result.stdout + result.stderr)
        self.assertNotIn("unexpected provider execution", result.stdout + result.stderr)
        return result

    def test_selected_optional_agents_are_visible_and_actionable_without_probes(self):
        for module, command, name, guidance in self.AGENTS:
            with self.subTest(agent=command):
                fixture = InstalledOnboard(custom_bin=True)
                fixture.select_agents(module)
                fixture.install_agent_sentinel(command)
                result = self.run_screen(fixture, inputs="1\n\nm\n")
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn(f"[1] Review {name} setup", result.stdout)
                self.assertIn(f"To review {name} provider and model setup", result.stdout)
                self.assertIn(guidance, result.stdout)
                self.assertIn("setup unverified", result.stdout)
                self.assertNotIn(f"Authenticate {name}", result.stdout)
                self.assertNotIn("No installed services currently need authentication", result.stdout)

    def test_missing_selected_agents_are_not_reported_as_installed_or_configured(self):
        for module, command, name, _ in self.AGENTS:
            with self.subTest(agent=command):
                fixture = InstalledOnboard(custom_bin=True)
                fixture.select_agents(module)
                result = self.run_screen(
                    fixture, command=f'show_auth_flow; printf "STATUS:%s\\n" "$(get_auth_status_code {command})"',
                )
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn(name, result.stdout)
                self.assertIn("STATUS:2", result.stdout)
                self.assertNotIn(f"[1] Review {name} setup", result.stdout)
                self.assertNotIn("Progress:", result.stdout)

    def test_gemini_uses_passive_metadata_and_keeps_unknown_auth_unverified(self):
        for key, expected_state, expected_status in (
            (None, "missing", 1),
            ("your_gemini_api_key", "placeholder", 1),
            ("fixture-api-value-never-print", "shell_configured", 0),
        ):
            with self.subTest(state=expected_state):
                fixture = InstalledOnboard(custom_bin=True)
                fixture.select_agents("agents.gemini")
                fixture.install_agent_sentinel("gemini")
                if key is not None:
                    fixture.environment["GEMINI_API_KEY"] = key
                result = self.run_screen(fixture)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn("Gemini CLI", result.stdout)
                self.assertIn(f"gemini: state={expected_state}", result.stdout)
                self.assertIn("authentication=unverified", result.stdout)
                self.assertIn(f"Progress: {int(expected_status == 0)}/1 services configured or checked", result.stdout)
                if expected_status == 1:
                    self.assertIn("[1] Gemini CLI", result.stdout)
                else:
                    self.assertNotIn("[1] Gemini CLI", result.stdout)
                if key is not None:
                    self.assertNotIn(key, result.stdout + result.stderr)

        fixture = InstalledOnboard(omit=("scripts/services-setup.sh",))
        fixture.select_agents("agents.gemini")
        fixture.install_agent_sentinel("gemini")
        result = self.run_screen(fixture, inputs="1\n\nm\n")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Credential sources unavailable", result.stdout)
        self.assertIn("[1] Review Gemini CLI setup", result.stdout)
        self.assertIn("explicitly selected legacy agent", result.stdout)
        self.assertIn("does not prove that a provider accepts", result.stdout)

    def test_excluded_agents_remain_unprobed_and_custom_checkpoint_controls_the_menu(self):
        fixture = InstalledOnboard(custom_bin=True)
        fixture.select_agents("agents.gemini", *(agent[0] for agent in self.AGENTS))
        for _, command, _, _ in self.AGENTS:
            fixture.install_agent_sentinel(command)
        fixture.install_agent_sentinel("gemini")
        custom_policy = dict(fixture.policy, module_selection={
            "schema_version": 1, "selected_modules": ["acfs.onboard", "stack.pi_agent_rust"],
        })
        custom_state = fixture.home / "chosen checkpoint.json"
        custom_state.write_text(json.dumps(custom_policy))
        fixture.environment["ACFS_STATE_FILE"] = str(custom_state)
        # These settings are data, never commands to execute during a review.
        (fixture.home / ".zshrc.local").write_text(
            'touch "$HOME/shell-startup-executed"\nexport GEMINI_API_KEY="private-excluded-value"\n'
        )
        pi_config = fixture.home / ".pi/agent/settings.json"
        pi_config.parent.mkdir(parents=True)
        pi_config.write_text(json.dumps({
            "apiKeyCommand": 'touch "$HOME/credential-command-executed"',
        }))
        result = self.run_screen(fixture, inputs="1\n\nm\n")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("[1] Review Pi Agent setup", result.stdout)
        for name in ("Gemini CLI", "OpenCode", "oh-my-pi", "Grok CLI"):
            self.assertNotIn(name, result.stdout)
        self.assertNotIn("private-excluded-value", result.stdout + result.stderr)
        rejected = self.run_screen(fixture, command="show_auth_service gemini")
        self.assertEqual(rejected.returncode, 1)
        self.assertIn("not selected for this installation", rejected.stderr)

    def test_custom_checkpoint_bin_directory_controls_the_actual_setup_screen(self):
        fixture = InstalledOnboard(custom_bin=True)
        fixture.select_agents("stack.pi_agent_rust")
        fixture.install_agent_sentinel("pi")
        chosen_state = fixture.home / "chosen checkpoint.json"
        chosen_state.write_text(json.dumps(fixture.policy))
        fixture.environment["ACFS_STATE_FILE"] = str(chosen_state)
        fixture.environment["PATH"] = "/usr/bin:/bin"
        fixture.environment.pop("ACFS_BIN_DIR")
        # Invoking the installed command by absolute path must still find the
        # agent in its selected checkpoint's bin, without relying on PATH.
        competing_policy = dict(fixture.policy, bin_dir=str(fixture.home / "other bin"))
        fixture.state.write_text(json.dumps(competing_policy))
        result = self.run_screen(fixture, inputs="1\n\nm\n")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("[1] Review Pi Agent setup", result.stdout)
        self.assertIn("does not execute credential commands", result.stdout)

    def test_selected_checkpoint_never_borrows_a_competing_or_foreign_bin_directory(self):
        for selected_bin in (None, "foreign"):
            with self.subTest(selected_bin=selected_bin):
                fixture = InstalledOnboard(custom_bin=True)
                fixture.select_agents("stack.pi_agent_rust")
                fixture.install_agent_sentinel("pi")
                chosen_policy = dict(fixture.policy)
                if selected_bin is None:
                    chosen_policy.pop("bin_dir")
                else:
                    foreign_bin = fixture.root / "foreign home/.local/bin"
                    foreign_bin.mkdir(parents=True)
                    shutil.copy2(fixture.bin / "pi", foreign_bin / "pi")
                    chosen_policy["bin_dir"] = str(foreign_bin)
                chosen_state = fixture.home / "chosen checkpoint.json"
                chosen_state.write_text(json.dumps(chosen_policy))
                fixture.environment["ACFS_STATE_FILE"] = str(chosen_state)
                fixture.environment["ACFS_SYSTEM_STATE_FILE"] = str(fixture.state)
                fixture.environment["PATH"] = "/usr/bin:/bin"
                fixture.environment.pop("ACFS_BIN_DIR")
                result = self.run_screen(fixture, command='''
show_auth_flow
printf 'STATUS:%s\\n' "$(get_auth_status_code pi)"
''')
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn("Pi Agent", result.stdout)
                self.assertIn("STATUS:2", result.stdout)
                self.assertNotIn("[1] Review Pi Agent setup", result.stdout)

    def test_invalid_checkpoint_cannot_render_or_dispatch_agent_setup(self):
        fixture = InstalledOnboard(custom_bin=True)
        fixture.select_agents("stack.pi_agent_rust")
        fixture.install_agent_sentinel("pi")
        fixture.state.write_text('{"module_selection":')
        for command in ("show_auth_flow", "show_auth_service pi"):
            with self.subTest(command=command):
                result = self.run_screen(fixture, command=command)
                self.assertEqual(result.returncode, 1)
                self.assertIn("Saved onboarding selection is invalid", result.stderr)
                self.assertNotIn("Review Pi Agent setup", result.stdout)

    def test_direct_setup_instructions_remain_display_only_for_existing_services(self):
        fixture = InstalledOnboard(custom_bin=True)
        fixture.select_agents("cli.modern")
        fixture.install_agent_sentinel("gh")
        result = self.run_screen(fixture, command="show_auth_service github")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Authenticate GitHub", result.stdout)
        self.assertIn("gh auth login", result.stdout)

    def test_legacy_service_roster_is_preserved(self):
        fixture = InstalledOnboard(checkpoint=False)
        for _, command, _, _ in self.AGENTS:
            fixture.install_agent_sentinel(command)
        fixture.install_agent_sentinel("gemini")
        # Make the eight historical services unavailable without running real
        # machine services; the selected-agent roster is still the real code.
        result = self.run_screen(fixture, setup='onboard_runtime_binary_path() { return 1; }')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Claude Code", result.stdout)
        self.assertIn("Codex CLI", result.stdout)
        for name in ("Gemini CLI", "OpenCode", "oh-my-pi", "Grok CLI", "Pi Agent"):
            self.assertNotIn(name, result.stdout)

    def test_gum_selection_dispatches_review_action_without_claiming_authentication(self):
        for module, command, name, guidance in self.AGENTS:
            with self.subTest(agent=command):
                fixture = InstalledOnboard(custom_bin=True)
                fixture.select_agents(module)
                fixture.install_agent_sentinel(command)
                choices = fixture.root / "gum-choices.txt"
                choices.write_text(f"🔎 Review {name} setup\n📋 [m] Back to menu\n")
                fixture.environment["ONBOARD_TEST_GUM_CHOICES"] = str(choices)
                # Only the terminal selector is simulated. The real menu must
                # render the action and dispatch it using its exact label.
                result = self.run_screen(fixture, setup='''
has_gum() { return 0; }
exec 3<"$ONBOARD_TEST_GUM_CHOICES"
gum() {
    case "$1" in
        style) printf '%s\\n' "${@: -1}" ;;
        choose)
            local item answer
            local -a options=()
            while IFS= read -r item; do options+=("$item"); done
            # The real gum draws the menu on stderr.
            printf 'GUM_MENU:%s\\n' "${options[@]}" >&2
            IFS= read -r answer <&3 || return 1
            for item in "${options[@]}"; do
                if [[ "$item" == "$answer" ]]; then printf '%s\\n' "$answer"; return 0; fi
            done
            return 1
            ;;
        confirm) printf 'GUM_CONFIRM:%s\\n' "$*" >&2 ;;
        *) return 1 ;;
    esac
}
''')
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn(f"Review {name} setup", result.stdout)
                self.assertIn(guidance, result.stdout)
                self.assertIn("GUM_CONFIRM:confirm --affirmative Back to status", result.stderr)
                self.assertIn(f"GUM_MENU:🔎 Review {name} setup", result.stderr)
                self.assertNotIn("I've authenticated", result.stdout + result.stderr)

    def test_ctrl_c_in_the_gum_menu_quits_and_escape_redraws(self):
        # gum reads Ctrl+C as a key and exits 130. Esc exits 1.
        for gum_status, answer in ((130, "q"), (1, "invalid")):
            with self.subTest(gum_status=gum_status):
                fixture = InstalledOnboard()
                result = self.run_screen(fixture, command="show_menu_gum", setup=f'''
has_gum() {{ return 0; }}
gum() {{ [[ "$1" == choose ]] || return 0; cat >/dev/null; return {gum_status}; }}
''')
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertEqual(result.stdout.splitlines()[-1], answer, result.stdout + result.stderr)

    def test_installed_command_reaches_pi_setup_and_returns_to_main_menu_in_a_terminal(self):
        fixture = InstalledOnboard(custom_bin=True)
        fixture.select_agents("stack.pi_agent_rust")
        fixture.install_agent_sentinel("pi")
        checkpoint_before = fixture.state.read_bytes()
        terminal, child_terminal = pty.openpty()
        process = subprocess.Popen(
            [str(fixture.command)], cwd=fixture.root, env=fixture.environment,
            stdin=child_terminal, stdout=child_terminal, stderr=child_terminal,
            start_new_session=True,
        )
        os.close(child_terminal)
        transcript = bytearray()
        position = 0

        def expect(text):
            nonlocal position
            expected = text.encode()
            deadline = time.monotonic() + 10
            while True:
                match = transcript.find(expected, position)
                if match != -1:
                    position = match + len(expected)
                    return
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    self.fail(f"Terminal never displayed {text!r}:\n{transcript.decode(errors='replace')}")
                if not select.select([terminal], [], [], remaining)[0]:
                    continue
                try:
                    chunk = os.read(terminal, 65536)
                except OSError as error:
                    if error.errno != errno.EIO:
                        raise
                    chunk = b""
                self.assertTrue(chunk, f"Onboard exited before {text!r}:\n{transcript.decode(errors='replace')}")
                transcript.extend(chunk)
                self.assertLess(len(transcript), 1024 * 1024, "Onboard stopped consuming input")

        try:
            expect("Choose [")
            os.write(terminal, b"a\n")
            expect("[1] Review Pi Agent setup")
            expect("Choose:")
            os.write(terminal, b"1\n")
            expect("does not execute credential commands")
            expect("Press Enter to return")
            os.write(terminal, b"\n")
            expect("Choose:")
            os.write(terminal, b"m\n")
            expect("Choose [")
            os.write(terminal, b"q\n")
            expect("Happy coding!")
            self.assertEqual(process.wait(timeout=5), 0)
        finally:
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait(timeout=5)
            os.close(terminal)
        self.assertEqual(fixture.state.read_bytes(), checkpoint_before)
        self.assertFalse((fixture.home / "provider-executed").exists())


@unittest.skipIf(os.geteuid() == 0, "target-owned agent binaries are intentionally ignored as root")
class OnboardLessonPolicyTests(unittest.TestCase):
    AGENTS = (
        ("agents.claude", "claude", "Claude Code"),
        ("agents.codex", "codex", "Codex CLI"),
        ("agents.antigravity", "agy-locked", "Antigravity CLI"),
        ("agents.gemini", "gemini", "Gemini CLI"),
        ("agents.opencode", "opencode", "OpenCode"),
        ("agents.omp", "omp", "oh-my-pi"),
        ("agents.grok", "grok", "Grok CLI"),
        ("stack.pi_agent_rust", "pi", "Pi Agent"),
    )

    def fixture(self, *modules, checkpoint=True):
        fixture = InstalledOnboard(custom_bin=True, checkpoint=checkpoint)
        fixture.install_core_lessons()
        if checkpoint:
            fixture.select_agents(*modules)
        for _, command, _ in self.AGENTS:
            fixture.install_agent_sentinel(command)
        for command in ("acfs", "ntm", "caam", "br", "bv", "cm", "ubs", "agy"):
            fixture.install_agent_sentinel(command)
        # Presence is inspected; neither shell startup nor provider credential
        # hooks may run while reading a lesson.
        (fixture.home / ".zshrc.local").write_text('touch "$HOME/startup-executed"\n')
        config = fixture.home / ".pi/agent/settings.json"
        config.parent.mkdir(parents=True)
        config.write_text(json.dumps({"apiKeyCommand": 'touch "$HOME/credential-executed"'}))
        return fixture

    def run_lesson(self, fixture, number):
        before = fixture.state.read_bytes() if fixture.state.exists() else None
        result = subprocess.run(
            [str(fixture.command), str(number)], cwd=fixture.root,
            env=fixture.environment, stdin=subprocess.DEVNULL,
            text=True, capture_output=True, timeout=15,
        )
        result.stdout = re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", result.stdout)
        self.assertEqual(fixture.state.read_bytes() if fixture.state.exists() else None, before)
        for marker in ("provider-executed", "startup-executed", "credential-executed"):
            self.assertFalse((fixture.home / marker).exists(), marker)
        self.assertNotIn("unexpected provider execution", result.stdout + result.stderr)
        return result

    def assert_safe_commands(self, output):
        for flag in ("--dangerously-skip-permissions", "--dangerously-bypass-approvals-and-sandbox",
                     "--yolo", "--always-approve", "--auto-approve"):
            self.assertNotIn(flag, output)

    def test_actual_safe_codex_only_lesson_never_teaches_omitted_agents_or_bypass(self):
        fixture = self.fixture("agents.codex")
        fixture.environment.update(MODE="vibe", ACFS_MODE="vibe")
        result = self.run_lesson(fixture, 4)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Saved installation mode: safe", result.stdout)
        self.assertIn("Codex CLI setup", result.stdout)
        self.assertIn("login --device-auth", result.stdout)
        self.assertIn("provider setup is unverified", result.stdout)
        for name in ("Claude Code", "Antigravity CLI", "Gemini CLI", "caam", "three agents"):
            self.assertNotIn(name, result.stdout)
        self.assert_safe_commands(result.stdout)

    def test_all_selected_providers_get_setup_and_caam_only_covers_supported_selected_agents(self):
        fixture = self.fixture(*(module for module, _, _ in self.AGENTS), "stack.caam")
        result = self.run_lesson(fixture, 4)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        for _, command, name in self.AGENTS:
            self.assertIn(f"{name} setup", result.stdout)
            self.assertIn(command, result.stdout)
        for provider in ("claude", "codex", "agy", "gemini", "opencode", "grok"):
            self.assertIn(f" backup {provider} my-main-account", result.stdout)
        for provider in ("omp", "pi"):
            self.assertNotIn(f" backup {provider} ", result.stdout)
        self.assertIn("agy-locked", result.stdout)
        self.assertIn("does not execute credential commands", result.stdout)
        self.assert_safe_commands(result.stdout)

    def test_each_optional_agent_is_a_complete_standalone_selected_workflow(self):
        for module, command, name in self.AGENTS[3:]:
            with self.subTest(agent=command):
                fixture = self.fixture(module)
                for number in (4, 5, 6, 7):
                    result = self.run_lesson(fixture, number)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertIn(name, result.stdout)
                    for excluded in ("Claude Code", "Codex CLI", "Antigravity CLI"):
                        self.assertNotIn(excluded, result.stdout)
                    self.assertNotIn("ntm spawn", result.stdout)
                    self.assertNotIn("ntm send", result.stdout)
                    self.assertNotIn("caam", result.stdout)
                    self.assert_safe_commands(result.stdout)

    def test_selected_ntm_uses_existing_guided_policy_gate_without_invented_provider_flags(self):
        for mode in ("safe", "vibe"):
            with self.subTest(mode=mode):
                fixture = self.fixture("stack.pi_agent_rust", "stack.ntm")
                fixture.policy["mode"] = mode
                fixture.state.write_text(json.dumps(fixture.policy))
                for number in (5, 7):
                    result = self.run_lesson(fixture, number)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertIn(f"Saved installation mode: {mode}", result.stdout)
                    self.assertIn('newproj my-first-project "$HOME/projects/my-first-project" --interactive', result.stdout)
                    self.assertIn("[n] Start a multi-agent", result.stdout)
                    self.assertIn("installed NTM's actual", result.stdout)
                    self.assertIn("ACFS_STATE_FILE=", result.stdout)
                    self.assertIn("skip the creation command", result.stdout)
                    self.assertIn("detach back to the tutorial shell", result.stdout)
                    self.assertNotRegex(result.stdout, r"--(?:cc|cod|agy|gmi|pi|oc|omp|grok)=")
                    self.assert_safe_commands(result.stdout)
                palette = self.run_lesson(fixture, 6)
                self.assertEqual(palette.returncode, 0, palette.stdout + palette.stderr)
                self.assertIn(" palette", palette.stdout)
                self.assertIn("send onboard-practice", palette.stdout)

    def test_omitted_stack_tools_do_not_appear_in_first_project_practice(self):
        fixture = self.fixture("agents.codex")
        result = self.run_lesson(fixture, 7)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("NTM is not selected", result.stdout)
        self.assertIn("[a] Open in a coding", result.stdout)
        self.assertIn("Codex CLI", result.stdout)
        for command in ("br ready", "bv --robot-triage", "cm context", "caam backup", "ubs ."):
            self.assertNotIn(command, result.stdout)

    def test_selected_workflow_helpers_are_available_without_executing_them(self):
        fixture = self.fixture("agents.codex", "stack.beads_rust", "stack.beads_viewer",
                               "stack.cm", "stack.ultimate_bug_scanner", "stack.caam")
        result = self.run_lesson(fixture, 7)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        for command in ("br ready --json", "bv --robot-triage", "cm context", "ubs .",
                        "caam backup codex my-main-account"):
            self.assertIn(command, result.stdout)
        self.assertLess(result.stdout.index('cd "$HOME/projects/my-first-project"'),
                        result.stdout.index("bv --robot-triage"))

    def test_missing_acfs_or_ntm_keeps_the_available_direct_agent_path(self):
        for missing in ("acfs", "ntm"):
            with self.subTest(missing=missing):
                fixture = self.fixture("agents.codex", "stack.ntm")
                (fixture.bin / missing).chmod(0o600)
                result = self.run_lesson(fixture, 5)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertNotIn("[n] Start", result.stdout)
                self.assertNotIn("ntm send", result.stdout)
                if missing == "acfs":
                    self.assertIn("Open Codex CLI", result.stdout)
                    self.assertNotIn("newproj my-first-project", result.stdout)
                else:
                    self.assertIn("[a] Open in a coding", result.stdout)

    def test_custom_checkpoint_controls_mode_agents_and_rendered_launch_binding(self):
        fixture = self.fixture("agents.claude", "stack.ntm")
        custom = dict(fixture.policy, mode="vibe", module_selection={
            "schema_version": 1,
            "selected_modules": ["acfs.onboard", "agents.antigravity", "stack.ntm"],
        })
        chosen = fixture.home / "chosen checkpoint.json"
        chosen.write_text(json.dumps(custom))
        fixture.environment["ACFS_STATE_FILE"] = str(chosen)
        fixture.environment["PATH"] = "/usr/bin:/bin"
        fixture.environment.pop("ACFS_BIN_DIR")
        for number in (4, 5, 7):
            result = self.run_lesson(fixture, number)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("Saved installation mode: vibe", result.stdout)
            self.assertIn("Antigravity CLI", result.stdout)
            self.assertNotIn("Claude Code", result.stdout)
            self.assertIn(str(chosen).replace(" ", "\\ "), result.stdout)
            self.assertIn("custom\\ bin", result.stdout)

    def test_missing_agent_launcher_is_not_replaced_with_raw_antigravity(self):
        fixture = self.fixture("agents.antigravity", "stack.ntm")
        (fixture.bin / "agy-locked").chmod(0o600)
        result = self.run_lesson(fixture, 4)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("selected, but its launch command is unavailable", result.stdout)
        self.assertNotIn("Antigravity CLI setup", result.stdout)
        result = self.run_lesson(fixture, 5)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("newproj my-first-project", result.stdout)
        self.assertNotIn("agy-locked", result.stdout)
        self.assertIn("No selected agent launch command is available", result.stdout)

    def test_antigravity_without_zsh_uses_only_locked_launcher_guidance(self):
        fixture = self.fixture("agents.antigravity")
        result = self.run_lesson(fixture, 4)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("agy-locked", result.stdout)
        self.assertIn("without relying on a shell alias", result.stdout)
        self.assertNotIn("Run agy", result.stdout)
        self.assertNotIn("`agy`", result.stdout)
        self.assertNotIn("Zsh session", result.stdout)

    def test_no_agents_selected_does_not_offer_backup_or_session_launch(self):
        fixture = self.fixture("stack.ntm", "stack.caam")
        for number in (4, 5, 7):
            result = self.run_lesson(fixture, number)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("No coding agent is selected", result.stdout)
            self.assertNotIn("newproj my-first-project", result.stdout)
            self.assertNotIn("caam backup", result.stdout)

    def test_legacy_roster_is_retained_without_assuming_optional_providers(self):
        fixture = self.fixture(checkpoint=False)
        result = self.run_lesson(fixture, 4)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Installation mode: vibe (legacy default)", result.stdout)
        for name in ("Claude Code", "Codex CLI", "Antigravity CLI"):
            self.assertIn(name, result.stdout)
        for name in ("Gemini CLI", "OpenCode", "oh-my-pi", "Grok CLI", "Pi Agent"):
            self.assertNotIn(name, result.stdout)

    def test_existing_legacy_checkpoint_without_mode_uses_conservative_fallback(self):
        fixture = self.fixture("agents.codex")
        fixture.policy.pop("mode")
        fixture.policy.pop("module_selection")
        fixture.state.write_text(json.dumps(fixture.policy))
        result = self.run_lesson(fixture, 4)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Installation mode: safe (conservative fallback", result.stdout)
        self.assert_safe_commands(result.stdout)

    def test_incomplete_template_cannot_leak_stale_unconditional_commands(self):
        for content in (
            "# Old agent lesson\nclaude --dangerously-skip-permissions\n",
            "# Incomplete\n<!-- acfs:onboard:agents:start -->\nclaude --dangerously-skip-permissions\n",
            "# Duplicate\n<!-- acfs:onboard:agents:start -->\n<!-- acfs:onboard:agents:end -->\n"
            "<!-- acfs:onboard:agents:start -->\nclaude --dangerously-skip-permissions\n",
        ):
            with self.subTest(content=content):
                fixture = self.fixture("agents.codex")
                (fixture.lessons / "04_agents_login.md").write_text(content)
                result = self.run_lesson(fixture, 4)
                self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
                self.assertIn("acfs update --repair-runtime", result.stderr)
                self.assertNotIn("dangerously", result.stdout)
                self.assertNotIn("Codex CLI setup", result.stdout)
                before = fixture.snapshot()
                check = subprocess.run(
                    [str(fixture.command), "--check-runtime"], cwd=fixture.root,
                    env=fixture.environment, stdin=subprocess.DEVNULL,
                    text=True, capture_output=True, timeout=15,
                )
                self.assertEqual(check.returncode, 1, check.stdout + check.stderr)
                self.assertIn("acfs update --repair-runtime", check.stderr)
                self.assertEqual(fixture.snapshot(), before)

    def test_complete_template_ending_without_a_newline_is_rendered(self):
        fixture = self.fixture("agents.codex")
        (fixture.lessons / "04_agents_login.md").write_text(
            "# Agent commands\n<!-- acfs:onboard:agents:start -->\n"
            "Web fallback content\n<!-- acfs:onboard:agents:end -->"
        )
        result = self.run_lesson(fixture, 4)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Codex CLI setup", result.stdout)
        self.assertNotIn("Web fallback content", result.stdout)

    def test_damaged_or_foreign_selection_fails_before_progress_or_rendering(self):
        for policy in ("malformed", "foreign", "duplicate_mode", "duplicate_selection", "unsupported_schema"):
            with self.subTest(policy=policy):
                fixture = self.fixture("agents.codex")
                if policy == "foreign":
                    fixture.policy["target_home"] = str(fixture.root / "different home")
                    fixture.state.write_text(json.dumps(fixture.policy))
                elif policy == "duplicate_mode":
                    fixture.state.write_text(json.dumps(fixture.policy)[:-1] + ',"mode":"vibe"}')
                elif policy == "duplicate_selection":
                    fixture.state.write_text(json.dumps(fixture.policy)[:-1] + ',"module_selection":'
                                             + json.dumps(fixture.policy["module_selection"]) + '}')
                elif policy == "unsupported_schema":
                    fixture.policy["schema_version"] = 999
                    fixture.state.write_text(json.dumps(fixture.policy))
                else:
                    fixture.state.write_text('{"module_selection":')
                result = self.run_lesson(fixture, 4)
                self.assertEqual(result.returncode, 1)
                self.assertNotIn("Codex CLI setup", result.stdout)
                self.assertFalse((fixture.runtime / "onboard_progress.json").exists())


if __name__ == "__main__":
    unittest.main()
