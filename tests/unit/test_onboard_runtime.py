#!/usr/bin/env python3
"""Exercise read-only verification through the actual installed Onboard link."""

import json
import os
from pathlib import Path
import pwd
import shutil
import stat
import subprocess
import tempfile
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
        }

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

    def test_runtime_check_rejects_extra_arguments_without_changing_files(self):
        fixture = InstalledOnboard()
        result = self.run_readonly(fixture, "--check-runtime", "reset")
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn("does not accept additional arguments", result.stderr)


if __name__ == "__main__":
    unittest.main()
