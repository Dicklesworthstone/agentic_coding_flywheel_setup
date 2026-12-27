"""Custom installation roots retain policy through public maintenance entrypoints.

The wrapper, updater, checkpoint reader, hold reader, and bootstrap publisher
are production code. Fixtures contain no network installer or package-manager
payload. A failed case keeps its folder, including the competing default
installation; a passed one is removed.
"""
import hashlib
import json
import os
from pathlib import Path
import pwd
import shutil
import subprocess
import tempfile
import unittest

import test_update_deployment as deployment


ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path(os.environ.get("ACFS_UPDATE_TEST_LIBRARY", ROOT / "scripts/lib/update.sh"))


class CustomRootMaintenanceTests(deployment.RemovesPassedCases):
    @classmethod
    def setUpClass(cls):
        if os.name != "posix" or not Path("/proc/self/fd").is_dir():
            raise unittest.SkipTest("requires Linux, Bash, and system Python")
        cls.user = pwd.getpwuid(os.geteuid()).pw_name
        cls.artifacts = Path(tempfile.mkdtemp(prefix="acfs-custom-root-"))
        print("Custom root artifacts:", cls.artifacts, flush=True)

    def setUp(self):
        self.base = self.case_folder("case-", self.artifacts)
        self.home = self.base / "target home"
        self.custom = self.home / "custom runtime"
        self.default = self.home / ".acfs"
        self.custom.mkdir(parents=True, mode=0o700)
        self.default.mkdir(mode=0o700)
        self.state = self.custom / "state.json"
        self.document = {
            "schema_version": 3, "target_user": self.user, "target_home": str(self.home),
            "mode": "safe", "module_selection": {
                "schema_version": 1, "selected_modules": ["acfs.update", "lang.bun"],
                "requested_modules": ["lang.bun"],
            },
        }
        self.state.write_text(json.dumps(self.document))
        self.state.chmod(0o600)
        competing = dict(self.document, mode="vibe", module_selection={
            "schema_version": 1, "selected_modules": ["agents.claude"],
        })
        (self.default / "state.json").write_text(json.dumps(competing))
        self.sentinel = self.default / "untouched"
        self.sentinel.write_text("separate installation\n")
        self.wrapper = self.custom / "bin/acfs-update"
        for relative in ("scripts/lib/update.sh", "scripts/lib/state.sh", "scripts/lib/progress.sh",
                         "scripts/lib/security.sh", "scripts/lib/holds.sh",
                         "scripts/generated/manifest_index.sh", "acfs.manifest.yaml", "VERSION"):
            source = SOURCE if relative == "scripts/lib/update.sh" else ROOT / relative
            destination = self.custom / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(source.read_bytes())
            destination.chmod(0o644)
        self.wrapper.parent.mkdir()
        self.wrapper.write_bytes((ROOT / "scripts/acfs-update").read_bytes())
        self.wrapper.chmod(0o755)
        self.env = {
            "PATH": "/usr/bin:/bin", "HOME": str(self.home), "TARGET_HOME": str(self.home),
            "ACFS_HOME": str(self.custom), "NO_COLOR": "1", "ACFS_INTERACTIVE": "false",
            "ACFS_SYSTEM_STATE_FILE": str(self.base / "absent-system.json"),
            "ACFS_GLOBAL_BIN_DIR": str(self.base / "global-bin"),
            "ACFS_PROCWATCH_ENABLED": "false",
        }

    def run_command(self, command, *, env=None, code=0):
        result = subprocess.run(command, env=self.env | (env or {}), text=True,
                                capture_output=True, timeout=25)
        if code is not None:
            self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        return result

    def library(self, body, *, env=None, code=0):
        # Root's production target-home rule is deliberately /root. Only this
        # read-only/library fixture substitutes its own account metadata.
        harness = 'source "$1"\n'
        if os.geteuid() == 0:
            harness += 'update_target_home() { printf "%s\\n" "$TARGET_HOME"; }\n'
        return self.run_command(["/bin/bash", "--noprofile", "--norc", "-c", harness + body,
                                 "custom-root-fixture", str(SOURCE)], env=env, code=code)

    def assert_default_preserved(self):
        self.assertEqual(self.sentinel.read_text(), "separate installation\n")
        self.assertEqual(sorted(p.name for p in self.default.iterdir()), ["state.json", "untouched"])
        self.assertEqual(json.loads((self.default / "state.json").read_text())["mode"], "vibe")

    def install_acfs_commands(self):
        if os.geteuid() == 0:
            self.skipTest("actual same-account entrypoints require nonroot; root uses its fixed /root home")
        # install.sh deploys the authored Doctor as bin/acfs and links the
        # primary command to it. Exercise that exact command, both directly
        # and through the actual global dispatcher, with a competing runtime.
        for runtime in (self.custom, self.default):
            for relative in ("scripts/lib/update.sh", "scripts/lib/state.sh", "scripts/lib/progress.sh",
                             "scripts/lib/security.sh", "scripts/lib/holds.sh",
                             "scripts/generated/manifest_index.sh", "scripts/generated/doctor_checks.sh",
                             "acfs.manifest.yaml", "VERSION"):
                source = SOURCE if relative == "scripts/lib/update.sh" else ROOT / relative
                destination = runtime / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                destination.write_bytes(source.read_bytes())
                destination.chmod(0o644)
            command = runtime / "bin/acfs"
            command.parent.mkdir(parents=True, exist_ok=True)
            command.write_bytes((ROOT / "scripts/lib/doctor.sh").read_bytes())
            command.chmod(0o755)
        self.acfs = self.custom / "bin/acfs"
        self.primary_acfs = self.home / ".local/bin/acfs"
        self.primary_acfs.parent.mkdir(parents=True, exist_ok=True)
        self.primary_acfs.symlink_to(self.acfs)
        self.global_acfs = self.base / "global-bin/acfs"
        self.global_acfs.parent.mkdir()
        self.global_acfs.write_bytes((ROOT / "scripts/acfs-global").read_bytes())
        self.global_acfs.chmod(0o755)
        self.default_before = self.runtime_snapshot(self.default)

    @staticmethod
    def runtime_snapshot(runtime):
        return {str(path.relative_to(runtime)): (
            path.lstat().st_mode,
            os.readlink(path) if path.is_symlink() else
            hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None,
        ) for path in runtime.rglob("*")}

    def assert_competing_runtime_preserved(self):
        self.assertEqual(self.runtime_snapshot(self.default), self.default_before)

    def install_scope_probes(self):
        self.probes = self.base / "tool-probes"
        for name, directory in (("bun", self.home / ".bun/bin"), ("claude", self.home / ".local/bin")):
            directory.mkdir(parents=True, exist_ok=True)
            binary = directory / name
            binary.write_text('#!/bin/bash\nprintf "%s\\n" "${0##*/}" >> "$ACFS_CUSTOM_PROBE_LOG"\nprintf "1.2.3\\n"\n')
            binary.chmod(0o755)
        self.env["ACFS_CUSTOM_PROBE_LOG"] = str(self.probes)

    def test_installed_acfs_and_global_update_use_the_actual_custom_runtime(self):
        self.install_acfs_commands()
        before = self.state.read_bytes()
        for command in (self.acfs, self.primary_acfs, self.global_acfs):
            for root in (str(self.custom), ""):
                with self.subTest(command=command, root=root):
                    result = self.run_command(["/bin/bash", str(command), "update", "--check-runtime"],
                                              env={"ACFS_HOME": root})
                    self.assertIn("deployed module-selection libraries are available", result.stdout)
        self.assertEqual(self.state.read_bytes(), before)
        self.assert_competing_runtime_preserved()

    def test_global_update_preserves_saved_scope_and_custom_hold(self):
        self.install_acfs_commands()
        (self.custom / "holds.yaml").write_text(
            'holds:\n  bun:\n    held_version: "current"\n    owner: "fixture"\n'
            '    reason: "custom root maintenance freeze"\n    expiry: "2999-12-31"\n')
        before = self.state.read_bytes()
        for root in (str(self.custom), ""):
            with self.subTest(root=root):
                result = self.run_command(["/bin/bash", str(self.global_acfs), "update", "--no-self-update",
                                           "--dry-run", "--yes", "--force"], env={"ACFS_HOME": root, "MODE": "vibe"})
                self.assertIn("custom root maintenance freeze", result.stdout)
                self.assertIn("1 held", result.stdout)
                self.assertNotIn("Claude Code (install)", result.stdout)
                self.assertNotIn("NTM", result.stdout)
        self.assertFalse((self.custom / "logs").exists())
        self.assertEqual(self.state.read_bytes(), before)
        self.assert_competing_runtime_preserved()

    def test_actual_global_doctor_honors_custom_scope_and_saved_safe_mode(self):
        self.install_acfs_commands()
        self.install_scope_probes()
        before = self.state.read_bytes()
        result = self.run_command(["/bin/bash", str(self.global_acfs), "doctor", "--json"],
                                  env={"ACFS_MODE": "vibe"}, code=None)
        report = json.loads(result.stdout)
        checks = {check["id"]: check for check in report["checks"]}
        self.assertEqual(report["mode"], "safe")
        self.assertEqual(checks["tool.bun"]["status"], "pass")
        self.assertEqual(checks["agent.claude"]["status"], "skip")
        self.assertEqual(set(self.probes.read_text().splitlines()), {"bun"})
        self.assertEqual(self.state.read_bytes(), before)
        self.assert_competing_runtime_preserved()

    def test_doctor_checks_the_custom_shell_asset_and_its_active_loader(self):
        self.install_acfs_commands()
        self.document["module_selection"].update(
            selected_modules=["shell.omz"], requested_modules=["shell.omz"])
        self.state.write_text(json.dumps(self.document))
        (self.custom / "zsh").mkdir()
        (self.custom / "zsh/acfs.zshrc").write_text("# custom configuration\n")
        loader = self.home / ".zshrc"
        loader.write_text('source "$HOME/.acfs/zsh/acfs.zshrc"\n')
        for active in (False, True):
            with self.subTest(active=active):
                if active:
                    self.library('update_load_module_selection && acfs_zsh_loader_source_line "$ACFS_HOME" "$HOME" > "$HOME/.zshrc"')
                before = loader.read_bytes()
                report = self.run_command(["/bin/bash", str(self.acfs), "doctor", "--json"], code=None)
                checks = {item["id"]: item for item in json.loads(report.stdout)["checks"]}
                self.assertIn("config.acfs_zshrc", checks, report.stderr)
                self.assertEqual(checks["config.acfs_zshrc"]["status"], "pass")
                self.assertEqual(checks["shell.acfs_sourced"]["status"], "pass" if active else "warn")
                self.assertEqual(loader.read_bytes(), before)
                self.assert_competing_runtime_preserved()

    def test_global_and_installed_commands_preserve_external_checkpoint_without_runtime_state(self):
        self.install_acfs_commands()
        self.install_scope_probes()
        external = self.base / "selected checkpoint.json"
        self.state.rename(external)
        before = external.read_bytes()
        for command in (self.acfs, self.global_acfs):
            with self.subTest(command=command):
                env = {"ACFS_STATE_FILE": str(external), "ACFS_HOME": ""}
                result = self.run_command(["/bin/bash", str(command), "update", "--check-runtime"], env=env)
                self.assertIn("deployed module-selection libraries are available", result.stdout)
                result = self.run_command(["/bin/bash", str(command), "doctor", "--json"], env=env, code=None)
                report = json.loads(result.stdout)
                self.assertEqual(report["mode"], "safe")
                checks = {check["id"]: check for check in report["checks"]}
                self.assertEqual(checks["tool.bun"]["status"], "pass")
                self.assertEqual(checks["agent.claude"]["status"], "skip")
        self.assertFalse(self.state.exists())
        self.assertEqual(external.read_bytes(), before)
        self.assertEqual(set(self.probes.read_text().splitlines()), {"bun"})
        self.assert_competing_runtime_preserved()

    def test_invalid_scope_stops_actual_doctor_before_probes_or_repairs(self):
        self.install_acfs_commands()
        self.install_scope_probes()
        self.document["module_selection"]["selected_modules"] = []
        self.state.write_text(json.dumps(self.document))
        before = self.state.read_bytes()
        for command in (self.acfs, self.global_acfs):
            with self.subTest(command=command):
                result = self.run_command(["/bin/bash", str(command), "doctor", "--json", "--fix"], code=1)
                report = json.loads(result.stdout)
                self.assertEqual([check["id"] for check in report["checks"]], ["config.module_selection"])
                self.assertEqual(report["checks"][0]["status"], "fail")
                self.assertEqual(report["fixes"]["applied"], 0)
        self.assertFalse(self.probes.exists())
        self.assertEqual(self.state.read_bytes(), before)
        self.assert_competing_runtime_preserved()

    def test_global_and_installed_commands_reject_invalid_explicit_checkpoint_without_fallback(self):
        self.install_acfs_commands()
        missing = self.base / "missing.json"
        malformed = self.base / "malformed.json"
        malformed.write_text('{"target_home":')
        foreign = self.base / "foreign.json"
        foreign.write_text(json.dumps(self.document | {"target_home": str(self.base / "another home")}))
        linked = self.base / "linked.json"
        linked.symlink_to(self.state)
        directory = self.base / "directory.json"
        directory.mkdir()
        oversized = self.base / "oversized.json"
        oversized.write_text(" " * (1024 * 1024 + 1))
        before = self.state.read_bytes()
        for checkpoint in (missing, malformed, foreign, linked, directory, oversized):
            for command in (self.acfs, self.global_acfs):
                with self.subTest(checkpoint=checkpoint, command=command):
                    result = self.run_command(["/bin/bash", str(command), "update", "--check-runtime"],
                                              env={"ACFS_STATE_FILE": str(checkpoint)}, code=1)
                    self.assertIn(str(checkpoint), result.stderr)
                    self.assertNotIn("deployed module-selection libraries are available", result.stdout)
        self.assertEqual(self.state.read_bytes(), before)
        self.assert_competing_runtime_preserved()

    def test_installed_and_global_commands_keep_relocated_suffix_with_stale_home(self):
        self.install_acfs_commands()
        nested = self.home / "relocated"
        nested.mkdir()
        relocated = nested / ".acfs"
        self.custom.rename(relocated)
        # Preserve the original primary link for inspection, then install the
        # normal finalization link pointing at the relocated runtime.
        self.primary_acfs.rename(self.primary_acfs.with_name("retained-acfs"))
        self.primary_acfs.symlink_to(relocated / "bin/acfs")
        self.custom = relocated
        self.state = relocated / "state.json"
        self.acfs = relocated / "bin/acfs"
        for command in (self.acfs, self.global_acfs):
            with self.subTest(command=command):
                result = self.run_command(["/bin/bash", str(command), "update", "--check-runtime"],
                                          env={"ACFS_HOME": str(relocated), "HOME": str(nested)})
                self.assertIn("deployed module-selection libraries are available", result.stdout)
        self.state.rename(self.base / "retained-relocated-state.json")
        for command in (self.acfs, self.global_acfs):
            with self.subTest(missing_state=True, command=command):
                result = self.run_command(["/bin/bash", str(command), "update", "--check-runtime"],
                                          env={"ACFS_HOME": str(relocated)}, code=1)
                self.assertIn(str(self.state), result.stderr)
        self.assert_competing_runtime_preserved()

    def test_direct_reader_retains_mode_scope_and_default_hold_file(self):
        result = self.library(r'''
update_load_module_selection
printf 'ROOT=%s\nMODE=%s\nSCOPE=%s\nHOLDS=%s\n' "$ACFS_HOME" "$MODE" \
    "${ACFS_STATE_SELECTED_MODULES[*]}" "$ACFS_HOLDS_FILE"
state_module_is_selected lang.bun
! state_module_is_selected agents.claude
''')
        self.assertIn(f"ROOT={self.custom}\nMODE=safe\nSCOPE=acfs.update lang.bun\n", result.stdout)
        self.assertIn(f"HOLDS={self.custom / 'holds.yaml'}\n", result.stdout)
        self.assert_default_preserved()

    def test_public_deployed_wrapper_help_and_runtime_check(self):
        if os.geteuid() == 0:
            self.skipTest("actual public entrypoint uses root's fixed /root; library/receipt cases cover isolated root fixtures")
        before = self.state.read_bytes()
        for entrypoint in (self.wrapper, self.custom / "scripts/lib/update.sh"):
            for arguments in (("--help",), ("--check-runtime",)):
                with self.subTest(entrypoint=entrypoint, arguments=arguments):
                    result = self.run_command(["/bin/bash", str(entrypoint), *arguments])
                    self.assertIn("ACFS", result.stdout)
        self.assertEqual(self.state.read_bytes(), before)
        self.assert_default_preserved()

    def test_custom_root_trailing_slash_keeps_the_same_installation(self):
        result = self.library('update_load_module_selection\nprintf "ROOT=%s MODE=%s\\n" "$ACFS_HOME" "$MODE"\n',
                              env={"ACFS_HOME": str(self.custom) + "/"})
        self.assertIn(f"ROOT={self.custom} MODE=safe", result.stdout)
        if os.geteuid() != 0:
            self.run_command(["/bin/bash", str(self.wrapper), "--check-runtime"],
                             env={"ACFS_HOME": str(self.custom) + "/"})
        self.assert_default_preserved()

    def test_public_primary_bin_symlink_discovers_root_without_environment_override(self):
        if os.geteuid() == 0:
            self.skipTest("actual public entrypoint uses root's fixed /root")
        primary = self.home / ".local/bin/acfs-update"
        primary.parent.mkdir(parents=True)
        primary.symlink_to(self.wrapper)
        result = self.run_command(["/bin/bash", str(primary), "--check-runtime"], env={"ACFS_HOME": ""})
        self.assertIn("deployed module-selection libraries are available", result.stdout)
        self.assert_default_preserved()

    def test_relocated_root_named_acfs_is_not_treated_as_account_default(self):
        if os.geteuid() == 0:
            self.skipTest("actual public entrypoint uses root's fixed /root")
        nested = self.home / "relocated"
        nested.mkdir()
        relocated = nested / ".acfs"
        self.custom.rename(relocated)
        self.custom = relocated
        self.state = relocated / "state.json"
        self.wrapper = relocated / "bin/acfs-update"
        self.env["ACFS_HOME"] = str(relocated)
        for override, caller_home in ((str(relocated), self.home), ("", self.home), (str(relocated), nested)):
            with self.subTest(override=override, caller_home=caller_home):
                result = self.run_command(["/bin/bash", str(self.wrapper), "--check-runtime"],
                                          env={"ACFS_HOME": override, "HOME": str(caller_home)})
                self.assertIn("deployed module-selection libraries are available", result.stdout)
        result = self.library('update_load_module_selection\nprintf "ROOT=%s MODE=%s\\n" "$ACFS_HOME" "$MODE"\n')
        self.assertIn(f"ROOT={relocated} MODE=safe", result.stdout)
        self.assert_default_preserved()

    def test_caller_default_is_discarded_without_discarding_target_scope(self):
        caller = self.base / "caller home"
        (caller / ".acfs").mkdir(parents=True)
        (caller / ".acfs/state.json").write_text('{"module_selection":false}')
        result = self.library(r'''
update_current_user() { printf 'caller\n'; }
update_target_home() { printf '%s\n' "$TARGET_HOME"; }
update_load_module_selection
printf 'ROOT=%s MODE=%s\n' "$ACFS_HOME" "$MODE"
state_module_is_selected agents.claude
! state_module_is_selected lang.bun
''', env={"HOME": str(caller), "TARGET_USER": self.user, "ACFS_HOME": str(caller / ".acfs")})
        self.assertIn(f"ROOT={self.default} MODE=vibe", result.stdout)
        self.assert_default_preserved()

    def test_default_root_without_checkpoint_keeps_legacy_compatibility(self):
        (self.default / "state.json").rename(self.base / "retained-default-state.json")
        result = self.library('update_load_module_selection\nprintf "SCOPE=%s\\n" "$ACFS_STATE_SELECTION_MODE"\n',
                              env={"ACFS_HOME": str(self.default)})
        self.assertIn("SCOPE=legacy", result.stdout)

    def configure_shell(self):
        self.document["module_selection"]["selected_modules"] += [
            "shell.omz", "shell.zsh", "tools.atuin", "stack.beads_rust", "stack.beads_viewer",
        ]
        self.state.write_text(json.dumps(self.document))
        for root in (self.custom, self.default):
            (root / "zsh").mkdir()
            (root / "zsh/acfs.zshrc").write_text("alias br='bun run dev'\neval \"$(atuin init zsh)\"\n")
        self.source_zshrc = self.base / "source/acfs/zsh/acfs.zshrc"
        self.source_zshrc.parent.mkdir(parents=True)
        self.source_zshrc.write_text("# refreshed setup\neval \"$(atuin init zsh)\"\n")
        self.env["TEST_SHELL_REPO"] = str(self.base / "source")
        self.default_before = self.runtime_snapshot(self.default)

    def test_custom_shell_maintenance_never_edits_the_default_installation_or_loader(self):
        self.configure_shell()
        loader = ('# ACFS loader\nsource "$HOME/.acfs/zsh/acfs.zshrc"\n'
                  '[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"\n'
                  'eval "$(atuin init zsh)"\n')
        (self.home / ".zshrc").write_text(loader)
        (self.home / ".zshrc.local").write_text("alias bv='beads_viewer'\n")
        self.library(r'''
ACFS_REPO_ROOT="$TEST_SHELL_REPO"
cleanup_legacy_br_alias
cleanup_legacy_bv_alias
sync_acfs_zsh_loader
cleanup_unmanaged_atuin_init
sync_acfs_zshrc
''')
        self.assertEqual(self.runtime_snapshot(self.default), self.default_before)
        self.assertEqual((self.custom / "zsh/acfs.zshrc").read_bytes(), self.source_zshrc.read_bytes())
        self.assertEqual((self.home / ".zshrc").read_text(), loader)
        self.assertEqual((self.home / ".zshrc.local").read_text(), "alias bv='beads_viewer'\n")

    def test_custom_shell_cleanup_recognizes_only_the_active_quoted_loader(self):
        self.configure_shell()
        self.library(r'''
update_load_module_selection
acfs_zsh_loader_source_line "$ACFS_HOME" "$TARGET_HOME" > "$TARGET_HOME/.zshrc"
cat >> "$TARGET_HOME/.zshrc" <<'EOF'
[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"
eval "$(atuin init zsh)"
export KEEP_USER_SETTING=yes
EOF
cleanup_legacy_br_alias
sync_acfs_zsh_loader
cleanup_unmanaged_atuin_init
''')
        self.assertEqual(self.runtime_snapshot(self.default), self.default_before)
        custom = (self.custom / "zsh/acfs.zshrc").read_text()
        self.assertNotIn("alias br='bun run dev'", custom.splitlines())
        loader = (self.home / ".zshrc").read_text()
        self.assertIn(str(self.custom), loader)
        self.assertIn("export KEEP_USER_SETTING=yes", loader)
        self.assertNotIn(".zshrc.local", loader)
        self.assertNotIn('eval "$(atuin init zsh)"', loader.splitlines())

    def test_logging_uses_accepted_custom_root(self):
        result = self.library('update_load_module_selection\ninit_logging\nprintf "LOG=%s\\n" "$UPDATE_LOG_FILE"\n')
        self.assertIn(f"LOG={self.custom / 'logs/updates'}/", result.stdout)
        self.assertEqual(len(list((self.custom / "logs/updates").iterdir())), 1)
        self.assert_default_preserved()

    def test_actual_wrapper_maintenance_honors_only_the_custom_root_hold(self):
        if os.geteuid() == 0:
            self.skipTest("actual public entrypoint uses root's fixed /root")
        (self.custom / "holds.yaml").write_text(
            'holds:\n  bun:\n    held_version: "current"\n    owner: "fixture"\n'
            '    reason: "custom root maintenance freeze"\n    expiry: "2999-12-31"\n')
        before = self.state.read_bytes()
        result = self.run_command(["/bin/bash", str(self.wrapper), "--no-self-update", "--dry-run", "--yes", "--force"])
        self.assertIn("custom root maintenance freeze", result.stdout)
        self.assertIn("1 held", result.stdout)
        self.assertNotIn("Claude Code (install)", result.stdout)
        self.assertNotIn("NTM", result.stdout)
        self.assertFalse((self.custom / "logs").exists())
        self.assertEqual(self.state.read_bytes(), before)
        self.assert_default_preserved()

    def test_invalid_explicit_roots_never_fall_back_to_default_policy(self):
        aliases = self.base / "root-link"
        aliases.symlink_to(self.custom, target_is_directory=True)
        cases = ["relative-root", "/", str(self.base / "absent"), str(aliases),
                 str(self.home / ".." / "target home" / "custom runtime")]
        for root in cases:
            with self.subTest(root=root):
                result = self.library("update_load_module_selection\n", env={"ACFS_HOME": root}, code=None)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                result = self.run_command(["/bin/bash", str(self.wrapper), "--check-runtime"],
                                          env={"ACFS_HOME": root}, code=None)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assert_default_preserved()

    def test_bad_checkpoint_refuses_before_admission_can_repair_permissions(self):
        variants = {
            "malformed": '{"module_selection":',
            "wrong-home": json.dumps(self.document | {"target_home": str(self.base / "elsewhere")}),
            "wrong-user": json.dumps(self.document | {"target_user": "another_account"}),
            "bad-mode": json.dumps(self.document | {"mode": "unsafe"}),
            "bad-scope": json.dumps(self.document | {"module_selection": {"schema_version": 1, "selected_modules": []}}),
        }
        for name, content in variants.items():
            with self.subTest(name=name):
                self.state.write_text(content)
                result = self.library(r'''
update_normalize_runtime_modes() { printf 'MUTATED\n'; }
update_bootstrap_admit
''', code=None)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertNotIn("MUTATED", result.stdout)
                self.assert_default_preserved()

    def test_missing_and_symlinked_custom_checkpoint_are_not_legacy(self):
        retained = self.custom / "retained-state.json"
        self.state.rename(retained)
        for linked in (False, True):
            with self.subTest(linked=linked):
                if linked:
                    self.state.symlink_to(retained)
                result = self.library("update_load_module_selection\n", code=None)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                result = self.run_command(["/bin/bash", str(self.wrapper), "--check-runtime"], code=None)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assert_default_preserved()

    def test_real_root_to_account_handoff_preserves_explicit_checkpoint_and_custom_suffix(self):
        if os.geteuid() != 0:
            self.skipTest("real account handoff requires root; no privilege simulation substitutes for it")
        if not shutil.which("runuser"):
            self.skipTest("real account handoff requires runuser")
        accounts = [account for account in pwd.getpwall()
                    if account.pw_uid != 0 and account.pw_dir.startswith("/")
                    and account.pw_dir != "/" and Path(account.pw_dir).is_dir()]
        if not accounts:
            self.skipTest("requires an existing nonroot account with an existing home")
        account = accounts[0]
        nested = self.base / "outside-account-home"
        nested.mkdir(mode=0o755)
        relocated = nested / ".acfs"
        self.custom.rename(relocated)
        self.custom = relocated
        self.state = relocated / "state.json"
        self.wrapper = relocated / "bin/acfs-update"
        self.document.update(target_user=account.pw_name, target_home=account.pw_dir)
        self.state.write_text(json.dumps(self.document))
        for parent in (self.artifacts, self.base, nested):
            parent.chmod(0o755)
        for directory, _, filenames in os.walk(relocated):
            os.chown(directory, account.pw_uid, account.pw_gid)
            for name in filenames:
                os.chown(Path(directory) / name, account.pw_uid, account.pw_gid)
        env = {
            "HOME": str(nested), "TARGET_HOME": account.pw_dir,
            "TARGET_USER": account.pw_name, "ACFS_HOME": str(relocated),
        }
        # Real runuser executes the complete updater as this existing account.
        result = self.run_command(["/bin/bash", str(self.wrapper), "--check-runtime"], env=env)
        self.assertIn("deployed module-selection libraries are available", result.stdout)
        result = self.run_command(
            ["/bin/bash", str(self.wrapper), "--no-self-update", "--dry-run", "--yes"], env=env)
        self.assertIn(f"User: {account.pw_name}\n", result.stdout)
        self.assertNotIn("Claude Code", result.stdout)
        explicit = self.base / "missing explicit checkpoint.json"
        result = self.run_command(
            ["/bin/bash", str(self.wrapper), "--no-self-update", "--dry-run", "--yes"],
            env=env | {"ACFS_STATE_FILE": str(explicit)}, code=None)
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(str(explicit), result.stderr)
        self.assertFalse((relocated / "logs").exists())
        self.assertEqual(self.state.read_bytes(), json.dumps(self.document).encode())
        self.assert_default_preserved()


class CustomRootBootstrapTests(deployment.RemovesPassedCases):
    @classmethod
    def setUpClass(cls):
        deployment.BootstrapHandoffTests.setUpClass()
        cls.artifacts = deployment.BootstrapHandoffTests.artifacts

    def setUp(self):
        self.fixture = deployment.BootstrapHandoffTests("runTest")
        self.fixture.setUp()
        self.folders += self.fixture.folders
        self.addCleanup(self.fixture.stop_processes)
        fixture = self.fixture
        self.default = fixture.acfs
        custom = fixture.home / "custom runtime"
        fixture.acfs.rename(custom)
        fixture.acfs = custom
        fixture.state = custom / "state.json"
        fixture.env.update(ACFS_HOME=str(custom), ACFS_STATE_FILE=str(fixture.state))
        self.default.mkdir(mode=0o700)
        self.sentinel = self.default / "scripts/lib/update.sh"
        self.sentinel.parent.mkdir(parents=True)
        self.sentinel.write_text("default installation must stay unchanged\n")

    def test_prepare_activate_and_entry_publish_only_inside_accepted_root(self):
        fixture = self.fixture
        previous = fixture.old_runtime()
        checkpoint = fixture.state.read_bytes()
        generation = fixture.prepare()
        self.assertEqual(generation.parent, fixture.acfs / ".update-runtime")
        receipt = json.loads((generation / ".bootstrap.json").read_text())
        self.assertEqual(receipt["acfs_home"], str(fixture.acfs))
        fixture.activate(generation)
        fixture.call("entry", generation, fixture.home, fixture.user)
        self.assertEqual(previous.read_bytes(), (generation / "scripts/lib/update.sh").read_bytes())
        self.assertEqual(fixture.state.read_bytes(), checkpoint)
        self.assertEqual(self.sentinel.read_text(), "default installation must stay unchanged\n")
        self.assertFalse((self.default / ".update-runtime").exists())

    def test_generation_cannot_be_rebound_to_another_root_of_same_account(self):
        fixture = self.fixture
        generation = fixture.prepare()
        other = fixture.home / "another runtime"
        other.mkdir(mode=0o700)
        (other / "state.json").write_bytes(fixture.state.read_bytes())
        store = other / ".update-runtime"
        store.mkdir(mode=0o700)
        copied = store / generation.name
        shutil.copytree(generation, copied)
        result = fixture.call("inspect", copied, fixture.home, fixture.user,
                              ACFS_HOME=str(other), code=None)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("receipt does not match the target identity", result.stderr)
        self.assertFalse((store / "current").exists())
        self.assertEqual(self.sentinel.read_text(), "default installation must stay unchanged\n")


if __name__ == "__main__":
    unittest.main()
