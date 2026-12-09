#!/usr/bin/env python3
"""Real Bash progress-state tests with explicit filesystem/helper fixtures.

Progress tests use helper fixtures. CLI tests run Git only in private local
repositories; no installer, provider or network is used. Temporary fixtures
are retained for inspection. Run with Python's unittest runner or directly.
"""
import json
import os
from pathlib import Path
import pwd
import resource
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "scripts/lib/newproj_screens/screen_progress.sh"
BASH = shutil.which("bash")
BEADS_SELECTORS = ("BEADS_DIR", "BEADS_DB", "BD_DB", "BD_DATABASE", "BEADS_JSONL", "BEADS_CACHE_DIR")

HARNESS = r'''
set -euo pipefail
source "$ERROR_SCRIPT"
source "$SCRIPT"
declare -A values=(
    [project_dir]="$PROJECT" [project_name]=myapp [tech_stack]=python
    [agents_md_custom]="" [enable_agents]=true [enable_br]=true
    [enable_claude]=true [enable_ubsignore]=true
)
state_get() { printf '%s\n' "${values[$1]:-}"; }
log_info() { :; }
log_warn() { printf '%s\n' "$*" >&2; }
newproj_tty_printf() { printf "$@" >&2; }
render_progress_screen_best_effort() { :; }
begin_project_creation() { WIZARD_TRANSACTION_ACTIVE=true; }
suspend_project_creation_cleanup() { WIZARD_TRANSACTION_ACTIVE=false; }
commit_project_creation() { WIZARD_TRANSACTION_ACTIVE=false; }
rollback_project_creation() { echo ROLLBACK >> "$EVENTS"; return 97; }
# Any active legacy cleanup trap is a test failure, even when Bash exits under
# errexit or a signal interrupts the next external helper.
trap 'if [[ "${WIZARD_TRANSACTION_ACTIVE:-false}" == true ]]; then echo CLEANUP >> "$EVENTS"; fi' EXIT
try_create_directory() { mkdir -p -- "$1"; }
try_git_init() { mkdir -- "$1/.git"; }
try_br_init() { mkdir -- "$1/.beads"; }
try_write_file() {
    [[ ! -e "$1" && ! -L "$1" ]] || return 19
    mkdir -p -- "$(dirname -- "$1")"
    (set -o noclobber; printf '%s' "$2" > "$1")
}
newproj_has_existing_claude_settings() { [[ -f "$1/.claude/settings.local.json" ]]; }
generate_agents_md() { printf '# Reviewed policy for %s\n' "$1"; }
# A command fixture counts side effects without changing production code.
original_execute_step=$(declare -f execute_step)
eval "${original_execute_step/execute_step/original_execute_step}"
FAIL_STEP=create_gitignore
execute_step() {
    printf '%s\n' "$1" >> "$EVENTS"
    if [[ "$1" == "$FAIL_STEP" ]]; then return 23; fi
    original_execute_step "$1"
}
'''

@unittest.skipUnless(BASH, "Bash is required")
class RecoveryTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="acfs-progress-"))
        self.project = self.root / "project ' quoted; [literal]"
        self.events = self.root / "events"
        self.env = {**os.environ, "SCRIPT": str(SCRIPT), "PROJECT": str(self.project),
                    "ERROR_SCRIPT": str(ROOT / "scripts/lib/newproj_errors.sh"),
                    "EVENTS": str(self.events), "ACFS_TEST_MODE": "1"}

    def run_shell(self, body, data=""):
        result = subprocess.run([BASH, "-c", HARNESS + body], env=self.env,
                                input=data, text=True, capture_output=True,
                                cwd=self.root, timeout=10, start_new_session=True)
        return result

    def events_read(self):
        return self.events.read_text().splitlines() if self.events.exists() else []

    def assert_success(self, result):
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("ROLLBACK", self.events_read())
        self.assertNotIn("CLEANUP", self.events_read())

    def test_failure_retains_completed_files(self):
        result = self.run_shell('if run_creation; then exit 91; fi')
        self.assert_success(result)
        self.assertTrue((self.project / "README.md").is_file())
        self.assertTrue((self.project / ".git").is_dir())
        self.assertIn("Project preserved", result.stderr)

    def test_retry_continues_without_recreating_completed_work(self):
        result = self.run_shell('''
            if run_creation; then exit 91; fi
            printf 'my own work' > "$PROJECT/user.txt"
            FAIL_STEP=''
            run_creation
            [[ "${STEP_STATUS[finalize]}" == success ]]
        ''')
        self.assert_success(result)
        self.assertEqual(self.events_read().count("create_dir"), 1)
        self.assertEqual(self.events_read().count("init_git"), 1)
        self.assertEqual(self.events_read().count("create_readme"), 1)
        self.assertEqual(self.events_read().count("create_gitignore"), 2)
        self.assertEqual((self.project / "user.txt").read_text(), "my own work")

    def test_repeated_failures_keep_the_same_completed_steps(self):
        result = self.run_shell('''
            for attempt in 1 2 3; do if run_creation; then exit 91; fi; done
            FAIL_STEP=''
            run_creation
        ''')
        self.assert_success(result)
        self.assertEqual(self.events_read().count("create_readme"), 1)
        self.assertEqual(self.events_read().count("create_gitignore"), 4)

    def test_completed_run_is_not_replayed(self):
        result = self.run_shell("FAIL_STEP=''; run_creation; run_creation")
        self.assert_success(result)
        self.assertEqual(self.events_read().count("finalize"), 1)

    def test_replacement_directory_cannot_inherit_completed_steps(self):
        result = self.run_shell(r'''
if run_creation; then exit 91; fi
mv -- "$PROJECT" "$PROJECT-retained"
mkdir -- "$PROJECT"
printf 'replacement user work' > "$PROJECT/user.txt"
before=$(wc -l < "$EVENTS")
FAIL_STEP=''
if run_creation; then exit 92; fi
[[ "$(wc -l < "$EVENTS")" == "$before" ]]
''')
        self.assert_success(result)
        self.assertEqual((self.project / "user.txt").read_text(), "replacement user work")
        self.assertEqual({p.name for p in self.project.iterdir()}, {"user.txt"})
        self.assertTrue(Path(str(self.project) + "-retained", "README.md").is_file())

    def test_missing_directory_is_not_silently_recreated_during_retry(self):
        result = self.run_shell(r'''
if run_creation; then exit 91; fi
mv -- "$PROJECT" "$PROJECT-retained"
before=$(wc -l < "$EVENTS")
FAIL_STEP=''
if run_creation; then exit 92; fi
[[ "$(wc -l < "$EVENTS")" == "$before" ]]
''')
        self.assert_success(result)
        self.assertFalse(self.project.exists())
        self.assertTrue(Path(str(self.project) + "-retained", "README.md").is_file())

    def test_linked_replacement_does_not_receive_unfinished_steps(self):
        result = self.run_shell(r'''
if run_creation; then exit 91; fi
mv -- "$PROJECT" "$PROJECT-retained"
mkdir -- "$PROJECT-outside"
ln -s -- "$PROJECT-outside" "$PROJECT"
before=$(wc -l < "$EVENTS")
FAIL_STEP=''
if run_creation; then exit 92; fi
[[ "$(wc -l < "$EVENTS")" == "$before" ]]
''')
        self.assert_success(result)
        self.assertTrue(self.project.is_symlink())
        self.assertEqual(list(Path(str(self.project) + "-outside").iterdir()), [])

    def test_completed_project_replacement_is_not_reported_ready(self):
        result = self.run_shell(r'''
FAIL_STEP=''
run_creation
mv -- "$PROJECT" "$PROJECT-retained"
mkdir -- "$PROJECT"
if run_creation; then exit 92; fi
''')
        self.assert_success(result)
        self.assertEqual(list(self.project.iterdir()), [])

    def test_restoring_original_directory_allows_retry(self):
        result = self.run_shell(r'''
if run_creation; then exit 91; fi
mv -- "$PROJECT" "$PROJECT-retained"
mkdir -- "$PROJECT"
printf 'other work' > "$PROJECT/user.txt"
FAIL_STEP=''
if run_creation; then exit 92; fi
mv -- "$PROJECT" "$PROJECT-replacement"
mv -- "$PROJECT-retained" "$PROJECT"
run_creation
[[ "${STEP_STATUS[finalize]}" == success ]]
''')
        self.assert_success(result)
        self.assertTrue((self.project / "README.md").is_file())
        self.assertTrue((self.project / "AGENTS.md").is_file())
        self.assertEqual(Path(str(self.project) + "-replacement", "user.txt").read_text(), "other work")
        self.assertEqual(self.events_read().count("create_readme"), 1)

    def test_edits_inside_original_directory_remain_valid_on_retry(self):
        result = self.run_shell(r'''
if run_creation; then exit 91; fi
printf 'my edited readme' > "$PROJECT/README.md"
FAIL_STEP=''
run_creation
''')
        self.assert_success(result)
        self.assertEqual((self.project / "README.md").read_text(), "my edited readme")

    def test_directory_replaced_by_a_step_stops_before_the_next_step(self):
        result = self.run_shell(r'''
try_git_init() {
    mkdir -- "$1/.git"
    mv -- "$1" "$1-retained"
    mkdir -- "$1"
}
FAIL_STEP=''
if run_creation; then exit 92; fi
''')
        self.assert_success(result)
        self.assertEqual(list(self.project.iterdir()), [])
        self.assertTrue(Path(str(self.project) + "-retained", ".git").is_dir())

    def test_linked_parent_is_rejected_before_directory_creation(self):
        result = self.run_shell(r'''
mkdir -- "$PROJECT-outside"
ln -s -- "$PROJECT-outside" "$PROJECT-parent"
values[project_dir]="$PROJECT-parent/new"
PROJECT="$PROJECT-parent/new"
FAIL_STEP=''
if run_creation; then exit 92; fi
''')
        self.assert_success(result)
        self.assertEqual(list(Path(str(self.project) + "-outside").iterdir()), [])

    def test_initial_directory_link_is_rejected_before_git_init(self):
        result = self.run_shell(r'''
mkdir -- "$PROJECT-outside"
ln -s -- "$PROJECT-outside" "$PROJECT"
FAIL_STEP=''
if run_creation; then exit 92; fi
''')
        self.assert_success(result)
        self.assertTrue(self.project.is_symlink())
        self.assertEqual(list(Path(str(self.project) + "-outside").iterdir()), [])
        self.assertNotIn("init_git", self.events_read())

    def test_closed_directory_reference_never_authorizes_rebinding(self):
        result = self.run_shell(r'''
if run_creation; then exit 91; fi
[[ "${CREATION_DIRECTORY_FD:-}" =~ ^[0-9]+$ ]]
exec {CREATION_DIRECTORY_FD}<&-
before=$(wc -l < "$EVENTS")
FAIL_STEP=''
if run_creation; then exit 92; fi
[[ "$(wc -l < "$EVENTS")" == "$before" ]]
''')
        self.assert_success(result)

    def test_directory_reference_open_cannot_block_on_a_substituted_fifo(self):
        result = self.run_shell(r'''
try_create_directory() { mkfifo -- "$1"; }
FAIL_STEP=''
if run_creation; then exit 92; fi
''')
        self.assert_success(result)
        self.assertTrue(stat.S_ISFIFO(self.project.stat().st_mode))
        self.assertNotIn("create_readme", self.events_read())

    def test_changed_settings_do_not_mutate_partial_project(self):
        for setting in ("project_name", "tech_stack", "agents_md_custom", "enable_agents",
                        "enable_br", "enable_claude", "enable_ubsignore"):
            with self.subTest(setting=setting):
                result = self.run_shell(f'''
                    if run_creation; then exit 91; fi
                    before=$(wc -l < "$EVENTS")
                    values[{setting}]=changed
                    if run_creation; then exit 92; fi
                    [[ "$(wc -l < "$EVENTS")" == "$before" ]]
                ''')
                self.assert_success(result)
                self.assertIn("different settings", result.stderr)

    def test_restoring_original_settings_allows_retry(self):
        result = self.run_shell('''
            if run_creation; then exit 91; fi
            values[tech_stack]=rust
            if run_creation; then exit 92; fi
            values[tech_stack]=python
            FAIL_STEP=''
            run_creation
        ''')
        self.assert_success(result)
        self.assertTrue((self.project / "AGENTS.md").is_file())

    def test_different_directory_does_not_remove_original(self):
        result = self.run_shell('''
            if run_creation; then exit 91; fi
            values[project_dir]="$PROJECT-other"
            FAIL_STEP=''
            run_creation
        ''')
        self.assert_success(result)
        self.assertTrue((self.project / "README.md").is_file())
        self.assertTrue(Path(str(self.project) + "-other", "AGENTS.md").is_file())

    def test_optional_skip_is_not_replayed_on_later_retry(self):
        result = self.run_shell('''
            try_br_init() { return 2; }
            FAIL_STEP=create_claude
            if run_creation; then exit 91; fi
            [[ "${STEP_STATUS[init_br]}" == skipped ]]
            FAIL_STEP=''
            run_creation
        ''')
        self.assert_success(result)
        self.assertEqual(self.events_read().count("init_br"), 1)

    def test_policy_generator_failure_is_not_written_as_success(self):
        result = self.run_shell('''
            FAIL_STEP=''
            generate_agents_md() { printf 'partial policy'; return 7; }
            if run_creation; then exit 91; fi
            [[ "${STEP_STATUS[create_agents]}" == error ]]
        ''')
        self.assert_success(result)
        self.assertFalse((self.project / "AGENTS.md").exists())

    def test_unknown_step_is_an_error(self):
        result = self.run_shell('''
            if original_execute_step unknown_step; then exit 91; fi
            [[ "${STEP_STATUS[unknown_step]}" == error ]]
        ''')
        self.assert_success(result)

    def test_finalize_never_stages_or_commits_user_work(self):
        result = self.run_shell('''
            FAIL_STEP=''
            git() { echo GIT >> "$EVENTS"; return 0; }
            run_creation
        ''')
        self.assert_success(result)
        self.assertNotIn("GIT", self.events_read())

    def test_errexit_does_not_activate_legacy_cleanup(self):
        result = self.run_shell('run_creation')
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue((self.project / "README.md").exists())
        self.assertNotIn("CLEANUP", self.events_read())

    def test_menu_retry_preserves_state_and_navigation_stdout(self):
        result = self.run_shell('''
            handle_progress_input
            FAIL_STEP=''
            handle_progress_input
        ''', "r")
        self.assert_success(result)
        self.assertEqual(result.stdout, "success\n")
        self.assertEqual(self.events_read().count("create_readme"), 1)

    def test_menu_back_and_quit_do_not_rollback(self):
        for key, code in (("b", 1), ("q", 2), ("\x1b", 2), ("", 2)):
            with self.subTest(key=key):
                result = self.run_shell(f'''
                    result=0
                    handle_progress_input || result=$?
                    [[ "$result" == {code} ]]
                ''', key)
                self.assert_success(result)
                self.assertEqual(result.stdout, "")

    def test_request_serialization_is_unambiguous_and_inert(self):
        result = self.run_shell(r'''
            values[agents_md_custom]=$'a\nb\n$(touch INJECTED)'
            first=$(creation_request)
            values[agents_md_custom]='a b $(touch INJECTED)'
            second=$(creation_request)
            [[ "$first" != "$second" && ! -e INJECTED ]]
        ''')
        self.assert_success(result)

@unittest.skipUnless(BASH and Path("/usr/bin/git").is_file(), "Bash and Git are required")
class CLIInitialCommitTests(unittest.TestCase):
    """Keep unrelated staged and untracked files out of automatic commits."""

    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="acfs-newproj-commit-"))
        self.home = self.root / "home"
        self.home.mkdir()
        self.project = self.root / "project spaces ' [literal]"
        self.bin = self.root / "bin"
        self.bin.mkdir()
        template = self.root / "empty-git-template"
        template.mkdir()
        self.config = self.home / "gitconfig"
        self.config.write_text('[user]\n name = Fixture User\n email = fixture@example.invalid\n'
                               '[commit]\n gpgsign = false\n')
        self.env = {key: value for key, value in os.environ.items()
                    if not key.startswith("GIT_") and key not in ("ACFS_HOME", "ACFS_STATE_FILE", "MODE")}
        self.env.update(HOME=str(self.home), GIT_CONFIG_GLOBAL=str(self.config),
                        GIT_CONFIG_NOSYSTEM="1", GIT_TEMPLATE_DIR=str(template),
                        GIT_TERMINAL_PROMPT="0", ACFS_TEST_MODE="1",
                        PATH=str(self.bin) + os.pathsep + os.environ["PATH"],
                        ACFS_TEST_INJECT_WORK="0", ACFS_TEST_GIT_FAILURE="",
                        ACFS_TEST_EXISTING_AGENTS="0")
        wrapper = self.bin / "git"
        wrapper.write_text("#!" + sys.executable + "\n" + r'''
import os, subprocess, sys
from pathlib import Path
args = sys.argv[1:]
if args and args[0] == os.environ.get("ACFS_TEST_GIT_FAILURE"):
    sys.exit(23)
result = subprocess.run(["/usr/bin/git", *args], timeout=10, check=False)
if args and args[0] == "init" and result.returncode == 0 and os.environ["ACFS_TEST_INJECT_WORK"] == "1":
    Path("concurrent-untracked.txt").write_text("unreviewed user work\n")
    Path("concurrent-staged.txt").write_text("already staged user work\n")
    subprocess.run(["/usr/bin/git", "add", "--", "concurrent-staged.txt"], timeout=10, check=True)
    Path("concurrent-staged.txt").write_text("unstaged edit after staging\n")
if args and args[0] == "init" and result.returncode == 0 and os.environ["ACFS_TEST_EXISTING_AGENTS"] == "1":
    Path("AGENTS.md").write_text("existing user instructions\n")
if args and args[0] == "init" and result.returncode == 0 and os.environ.get("ACFS_TEST_COLLISION"):
    path = Path(os.environ["ACFS_TEST_COLLISION"])
    path.parent.mkdir(parents=True, exist_ok=True)
    kind = os.environ["ACFS_TEST_COLLISION_KIND"]
    if kind == "file":
        path.write_text("concurrent user work\n")
    elif kind == "symlink":
        path.symlink_to(os.environ["ACFS_TEST_COLLISION_TARGET"])
    elif kind == "hardlink":
        os.link(os.environ["ACFS_TEST_COLLISION_TARGET"], path)
    elif kind == "fifo":
        os.mkfifo(path)
    else:
        raise AssertionError("unknown collision fixture")
if args and args[0] == "init" and result.returncode == 0 and os.environ.get("ACFS_TEST_REPLACE_ROOT") == "1":
    project = Path.cwd()
    project.rename(str(project) + "-retained")
    project.mkdir()
    (project / "other-user-work.txt").write_text("replacement project contents\n")
sys.exit(result.returncode)
''')
        wrapper.chmod(0o700)

    def create(self, *options, with_beads=False, environment=None):
        flags = [] if with_beads else ["--no-br"]
        return subprocess.run([BASH, str(ROOT / "scripts/lib/newproj.sh"), "myapp",
                               str(self.project), *flags, *options], env=environment or self.env,
                              cwd=self.root, text=True, capture_output=True, timeout=10)

    def git(self, *args, check=True):
        return subprocess.run(["/usr/bin/git", "-C", str(self.project), *args],
                              env=self.env, text=True, capture_output=True, timeout=10, check=check)

    def committed(self):
        return set(self.git("ls-tree", "-r", "--name-only", "HEAD").stdout.splitlines())

    def existing_project(self, name):
        """A real repository with both staged and unstaged work to preserve."""
        directory = self.root / name
        directory.mkdir()
        subprocess.run(["/usr/bin/git", "-C", str(directory), "init", "-b", "main"], env=self.env,
                       capture_output=True, text=True, timeout=10, check=True)
        for name in ("README.md", ".gitignore", ".ubsignore"):
            (directory / name).write_text("original " + name + "\n")
        for args in (("add", "."), ("commit", "-m", "Existing project")):
            subprocess.run(["/usr/bin/git", "-C", str(directory), *args], env=self.env,
                           capture_output=True, text=True, timeout=10, check=True)
        (directory / ".gitignore").write_text("staged existing work\n")
        subprocess.run(["/usr/bin/git", "-C", str(directory), "add", "--", ".gitignore"],
                       env=self.env, capture_output=True, timeout=10, check=True)
        (directory / "README.md").write_text("uncommitted work in the existing project\n")
        (directory / ".gitignore").write_text("unstaged edit after staging\n")
        return directory

    @staticmethod
    def repository_bytes(directory):
        return {str(path.relative_to(directory)): path.read_bytes()
                for path in directory.rglob("*") if path.is_file()}

    def assert_user_work_preserved(self):
        self.assertEqual((self.project / "concurrent-untracked.txt").read_text(), "unreviewed user work\n")
        self.assertEqual((self.project / "concurrent-staged.txt").read_text(), "unstaged edit after staging\n")
        self.assertEqual(self.git("show", ":concurrent-staged.txt").stdout, "already staged user work\n")
        self.assertEqual(self.git("diff", "--cached", "--name-only").stdout.splitlines(),
                         ["concurrent-staged.txt"])
        self.assertEqual(self.git("ls-files", "--others", "--exclude-standard").stdout.splitlines(),
                         ["concurrent-untracked.txt"])

    def test_normal_initial_commit_contains_generated_files(self):
        result = self.create()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.committed(), {"README.md", ".gitignore", ".ubsignore", "AGENTS.md"})
        self.assertTrue((self.project / ".claude/settings.local.json").is_file())
        self.assertTrue((self.project / ".claude/commands").is_dir())
        self.assertEqual(self.git("check-ignore", ".claude/settings.local.json").returncode, 0)

    def installation_checkpoint(self, path, mode, **fields):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({"mode": mode, "target_home": str(self.home),
                                    "target_user": pwd.getpwuid(os.geteuid()).pw_name, **fields}))

    def claude_permissions(self):
        return json.loads((self.project / ".claude/settings.local.json").read_text())["permissions"]

    def assert_review_required(self):
        permissions = self.claude_permissions()
        self.assertEqual(permissions.get("defaultMode"), "default")
        self.assertEqual(permissions.get("allow"), [])

    def test_safe_installation_keeps_new_project_tool_approvals(self):
        self.installation_checkpoint(self.home / ".acfs/state.json", "safe")
        self.env["MODE"] = "vibe"  # A stale install environment is not saved policy.
        result = self.create()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assert_review_required()
        self.assertNotIn(".claude/settings.local.json", self.committed())

    def test_vibe_and_pre_checkpoint_installations_keep_existing_project_defaults(self):
        for mode in (None, "vibe"):
            with self.subTest(mode=mode):
                self.project = self.root / ("project-" + str(mode))
                if mode is not None:
                    self.installation_checkpoint(self.home / ".acfs/state.json", mode)
                result = self.create()
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.claude_permissions(), {"allow": ["Read", "Edit", "Write", "Bash"]})

    def test_custom_checkpoint_precedence_and_target_binding_control_new_project_permissions(self):
        self.installation_checkpoint(self.home / ".acfs/state.json", "vibe")
        selected_home = self.root / "selected-installation"
        selected_file = self.root / "selected-state.json"
        self.installation_checkpoint(selected_home / "state.json", "safe")
        self.installation_checkpoint(selected_file, "safe")
        for selector, path in (("ACFS_HOME", selected_home), ("ACFS_STATE_FILE", selected_file)):
            with self.subTest(selector=selector):
                self.project = self.root / ("project-" + selector)
                result = self.create(environment=self.env | {selector: str(path), "MODE": "vibe"})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assert_review_required()

        self.installation_checkpoint(selected_file, "vibe", target_home=str(self.root / "other-account"))
        self.project = self.root / "foreign-checkpoint-project"
        result = self.create(environment=self.env | {"ACFS_STATE_FILE": str(selected_file)})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assert_review_required()
        self.assertIn("using safe", result.stderr.lower())

    def test_system_only_installation_applies_its_safe_mode_to_project_settings(self):
        system_file = self.root / "system" / "state.json"
        self.installation_checkpoint(system_file, "safe")
        result = self.create(environment=self.env | {"ACFS_SYSTEM_STATE_FILE": str(system_file)})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assert_review_required()

    def test_valid_system_only_scoped_vibe_install_keeps_its_selected_policy(self):
        system_file = self.root / "system" / "state.json"
        self.installation_checkpoint(system_file, "vibe", module_selection={
            "schema_version": 1, "selected_modules": ["agents.claude"]})
        result = self.create(environment=self.env | {"ACFS_SYSTEM_STATE_FILE": str(system_file)})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.claude_permissions(), {"allow": ["Read", "Edit", "Write", "Bash"]})

    def test_custom_runtime_cannot_widen_an_active_safe_home_checkpoint(self):
        self.installation_checkpoint(self.home / ".acfs/state.json", "safe")
        runtime = self.root / "runtime"
        self.installation_checkpoint(runtime / "state.json", "vibe")
        result = self.create(environment=self.env | {"ACFS_HOME": str(runtime)})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assert_review_required()

    def test_ambiguous_or_invalid_scoped_checkpoint_cannot_grant_tool_approvals(self):
        path = self.home / ".acfs/state.json"
        path.parent.mkdir()
        for label, contents in {
            "duplicate-mode": '{"mode":"safe","mode":"vibe"}',
            "future-schema": '{"schema_version":999,"mode":"vibe"}',
            "invalid-selection": '{"mode":"vibe","module_selection":{"schema_version":1,"selected_modules":[]}}',
            "unknown-module": '{"mode":"vibe","module_selection":{"schema_version":1,"selected_modules":["unknown.module"]}}',
        }.items():
            with self.subTest(checkpoint=label):
                self.project = self.root / ("project-" + label)
                path.write_text(contents)
                result = self.create()
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assert_review_required()

    def test_invalid_or_missing_selected_checkpoint_never_grants_tool_approvals(self):
        fixtures = {
            "malformed": "{not valid JSON", "unknown-mode": '{"mode":"unknown"}',
            "unbound": '{"mode":"vibe"}', "array": "[]", "missing": None,
        }
        for label, content in fixtures.items():
            with self.subTest(checkpoint=label):
                selected_file = self.root / (label + ".json")
                if content is not None:
                    selected_file.write_text(content)
                self.project = self.root / ("project-" + label)
                result = self.create(environment=self.env | {"ACFS_STATE_FILE": str(selected_file)})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assert_review_required()

    def test_unsafe_checkpoint_objects_do_not_block_or_grant_tool_approvals(self):
        real_state = self.root / "vibe-state.json"
        self.installation_checkpoint(real_state, "vibe")
        for kind in ("symlink", "fifo", "directory"):
            with self.subTest(kind=kind):
                selected_file = self.root / (kind + "-state")
                if kind == "symlink":
                    selected_file.symlink_to(real_state)
                elif kind == "fifo":
                    os.mkfifo(selected_file)
                else:
                    selected_file.mkdir()
                self.project = self.root / ("project-" + kind)
                result = self.create(environment=self.env | {"ACFS_STATE_FILE": str(selected_file)})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assert_review_required()
                self.assertTrue(selected_file.is_symlink() if kind == "symlink" else selected_file.exists())

    def test_tui_creates_the_same_mode_aware_settings_and_preserves_existing_choices(self):
        environment = self.env | {"NEWPROJ_LIB_DIR": str(ROOT / "scripts/lib")}
        for mode in ("safe", "vibe"):
            with self.subTest(mode=mode):
                self.installation_checkpoint(self.home / ".acfs/state.json", mode)
                self.project = self.root / ("tui-" + mode)
                self.project.mkdir()
                result = subprocess.run([BASH, "-c", '''
set -euo pipefail
source "$NEWPROJ_LIB_DIR/newproj_screens.sh"
source "$NEWPROJ_SCREENS_DIR/screen_progress.sh"
state_set project_dir "$PROJECT"
state_set project_name myapp
log_info() { :; }
render_progress_screen_best_effort() { :; }
execute_step create_claude
[[ "${STEP_STATUS[create_claude]}" == success ]]
'''], env=environment | {"PROJECT": str(self.project)}, cwd=self.root,
                    text=True, capture_output=True, timeout=10)
                self.assertEqual(result.returncode, 0, result.stderr)
                if mode == "safe":
                    self.assert_review_required()
                else:
                    self.assertEqual(self.claude_permissions(), {"allow": ["Read", "Edit", "Write", "Bash"]})

        settings = self.project / ".claude/settings.local.json"
        original = '{"permissions":{"allow":["Bash(git status)"]},"userChoice":true}\n'
        settings.write_text(original)
        self.installation_checkpoint(self.home / ".acfs/state.json", "safe")
        result = subprocess.run([BASH, "-c", '''
set -euo pipefail
source "$NEWPROJ_LIB_DIR/newproj_screens.sh"
source "$NEWPROJ_SCREENS_DIR/screen_progress.sh"
state_set project_dir "$PROJECT"
state_set project_name myapp
log_info() { :; }
render_progress_screen_best_effort() { :; }
execute_step create_claude
[[ "${STEP_STATUS[create_claude]}" == success ]]
'''], env=environment | {"PROJECT": str(self.project)}, cwd=self.root,
            text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(settings.read_text(), original)

    def test_concurrent_generated_files_are_never_overwritten(self):
        for index, name in enumerate(("README.md", ".gitignore", ".ubsignore")):
            with self.subTest(path=name):
                self.project = self.root / ("concurrent-file-" + str(index))
                environment = self.env | {"ACFS_TEST_COLLISION": name, "ACFS_TEST_COLLISION_KIND": "file"}
                result = self.create(environment=environment)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual((self.project / name).read_text(), "concurrent user work\n")
                self.assertIn("Partial project left at:", result.stderr)
                self.assertNotIn("Project myapp ready", result.stdout)
                self.assertNotEqual(self.git("rev-parse", "--verify", "HEAD", check=False).returncode, 0)

    def test_linked_outputs_cannot_overwrite_outside_files(self):
        cases = [(name, "symlink") for name in
                 ("README.md", ".gitignore", ".ubsignore", "AGENTS.md", ".claude/settings.local.json")]
        cases += [(name, "hardlink") for name in ("README.md", ".gitignore", ".ubsignore")]
        for index, (name, kind) in enumerate(cases):
            with self.subTest(path=name, kind=kind):
                self.project = self.root / ("linked-output-" + str(index))
                outside = self.root / ("existing-outside-" + str(index))
                outside.write_text("existing work outside the new project\n")
                environment = self.env | {"ACFS_TEST_COLLISION": name, "ACFS_TEST_COLLISION_KIND": kind,
                                          "ACFS_TEST_COLLISION_TARGET": str(outside)}
                result = self.create(environment=environment)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(outside.read_text(), "existing work outside the new project\n")
                self.assertTrue((self.project / name).exists())
                self.assertNotIn("Project myapp ready", result.stdout)
                self.assertNotEqual(self.git("rev-parse", "--verify", "HEAD", check=False).returncode, 0)

    def test_fifo_outputs_fail_without_blocking_or_removing_them(self):
        for index, name in enumerate(("README.md", ".gitignore", ".ubsignore", "AGENTS.md",
                                      ".claude/settings.local.json")):
            with self.subTest(path=name):
                self.project = self.root / ("fifo-output-" + str(index))
                environment = self.env | {"ACFS_TEST_COLLISION": name, "ACFS_TEST_COLLISION_KIND": "fifo"}
                result = self.create(environment=environment)
                self.assertNotEqual(result.returncode, 0)
                self.assertTrue(stat.S_ISFIFO((self.project / name).stat().st_mode))
                self.assertNotIn("Project myapp ready", result.stdout)

    def test_linked_claude_directories_do_not_create_outside_entries(self):
        for index, name in enumerate((".claude", ".claude/commands")):
            with self.subTest(path=name):
                self.project = self.root / ("linked-directory-" + str(index))
                outside = self.root / ("outside-directory-" + str(index))
                outside.mkdir()
                (outside / "user.txt").write_text("retained user work\n")
                environment = self.env | {"ACFS_TEST_COLLISION": name, "ACFS_TEST_COLLISION_KIND": "symlink",
                                          "ACFS_TEST_COLLISION_TARGET": str(outside)}
                result = self.create(environment=environment)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual({path.name for path in outside.iterdir()}, {"user.txt"})
                self.assertEqual((outside / "user.txt").read_text(), "retained user work\n")
                self.assertNotIn("Project myapp ready", result.stdout)

    def test_existing_claude_settings_are_preserved_outside_initial_commit(self):
        for index, name in enumerate((".claude/settings.local.json", ".claude/settings.toml")):
            with self.subTest(path=name):
                self.project = self.root / ("existing-settings-" + str(index))
                environment = self.env | {"ACFS_TEST_COLLISION": name, "ACFS_TEST_COLLISION_KIND": "file"}
                result = self.create(environment=environment)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual((self.project / name).read_text(), "concurrent user work\n")
                self.assertNotIn(name, self.committed())
                self.assertTrue((self.project / ".claude/commands").is_dir())

    def test_replaced_project_stops_before_writes_or_commit(self):
        result = self.create(environment=self.env | {"ACFS_TEST_REPLACE_ROOT": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual({path.name for path in self.project.iterdir()}, {"other-user-work.txt"})
        self.assertEqual((self.project / "other-user-work.txt").read_text(), "replacement project contents\n")
        retained = Path(str(self.project) + "-retained")
        self.assertTrue((retained / ".git").is_dir())
        self.assertFalse((retained / "README.md").exists())
        self.assertIn("Partial project left at: " + str(retained), result.stderr)
        self.assertNotIn("Project myapp ready", result.stdout)

    def test_linked_project_or_parent_is_rejected_before_git_init(self):
        for parent_link in (False, True):
            with self.subTest(parent_link=parent_link):
                outside = self.root / ("initial-outside-" + str(parent_link))
                outside.mkdir()
                link = self.root / ("initial-link-" + str(parent_link))
                link.symlink_to(outside, target_is_directory=True)
                self.project = link / "new-project" if parent_link else link
                result = self.create()
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(list(outside.iterdir()), [])
                self.assertTrue(link.is_symlink())
                self.assertNotIn("Project myapp ready", result.stdout)

    def test_second_run_leaves_the_completed_project_unchanged(self):
        first = self.create()
        self.assertEqual(first.returncode, 0, first.stderr)
        before = self.repository_bytes(self.project)
        second = self.create()
        self.assertNotEqual(second.returncode, 0)
        self.assertEqual(self.repository_bytes(self.project), before)
        self.assertNotIn("Project myapp ready", second.stdout)

    def test_relative_nested_project_path_remains_supported(self):
        parent = self.root / "existing parent"
        parent.mkdir()
        self.project = parent / "new project"
        result = subprocess.run([BASH, str(ROOT / "scripts/lib/newproj.sh"), "myapp",
                                 "existing parent/new project", "--no-br"],
                                env=self.env, cwd=self.root, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.project / "README.md").read_text(), "# myapp\n")
        self.assertEqual(self.committed(), {"README.md", ".gitignore", ".ubsignore", "AGENTS.md"})

    def test_existing_empty_current_directory_remains_supported(self):
        self.project.mkdir()
        result = subprocess.run([BASH, str(ROOT / "scripts/lib/newproj.sh"), "myapp", ".", "--no-br"],
                                env=self.env, cwd=self.project, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.project / "README.md").read_text(), "# myapp\n")
        self.assertEqual(self.committed(), {"README.md", ".gitignore", ".ubsignore", "AGENTS.md"})

    def test_repository_selectors_do_not_commit_another_project(self):
        existing = self.existing_project("existing-repository")
        before = self.repository_bytes(existing)
        environment = self.env | {"GIT_DIR": str(existing / ".git"),
                                  "GIT_WORK_TREE": str(existing)}
        result = self.create("--no-agents", "--no-claude", environment=environment)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.repository_bytes(existing), before,
                         "newproj changed an unrelated repository or its uncommitted work")
        self.assertTrue((self.project / ".git").is_dir())
        self.assertEqual(self.committed(), {"README.md", ".gitignore", ".ubsignore"})
        self.assertEqual(self.git("show", "HEAD:README.md").stdout, "# myapp\n")

    def test_git_local_state_and_injected_configuration_are_isolated(self):
        for selector in ("GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_COMMON_DIR",
                         "GIT_CONFIG", "GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS"):
            with self.subTest(selector=selector):
                existing = self.existing_project("existing-" + selector)
                self.project = self.root / ("new-" + selector)
                before = self.repository_bytes(existing)
                values = {
                    "GIT_INDEX_FILE": str(existing / ".git/index"),
                    "GIT_OBJECT_DIRECTORY": str(existing / ".git/objects"),
                    "GIT_COMMON_DIR": str(existing / ".git"),
                    "GIT_CONFIG": str(existing / ".git/config"),
                    "GIT_CONFIG_COUNT": "1",
                    "GIT_CONFIG_PARAMETERS": "'core.bare=true'",
                }
                environment = self.env | {selector: values[selector]}
                if selector == "GIT_CONFIG_COUNT":
                    environment.update(GIT_CONFIG_KEY_0="core.worktree", GIT_CONFIG_VALUE_0=str(existing))
                result = self.create("--no-agents", "--no-claude", environment=environment)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.repository_bytes(existing), before)
                self.assertEqual(self.committed(), {"README.md", ".gitignore", ".ubsignore"})
                self.assertEqual(self.git("show", "HEAD:README.md").stdout, "# myapp\n")

    def test_tui_git_initialization_is_local_without_changing_caller_environment(self):
        existing = self.existing_project("existing-tui-repository")
        before = self.repository_bytes(existing)
        self.project.mkdir()
        environment = self.env | {"GIT_DIR": str(existing / ".git"),
                                  "GIT_WORK_TREE": str(existing),
                                  "GIT_INDEX_FILE": str(existing / ".git/index"),
                                  "GIT_OBJECT_DIRECTORY": str(existing / ".git/objects"),
                                  "ERROR_SCRIPT": str(ROOT / "scripts/lib/newproj_errors.sh"),
                                  "PROJECT": str(self.project), "EXISTING": str(existing)}
        result = subprocess.run([BASH, "-c", '''
set -eu
source "$ERROR_SCRIPT"
try_git_init "$PROJECT"
[[ "$GIT_DIR" == "$EXISTING/.git" && "$GIT_WORK_TREE" == "$EXISTING" ]]
[[ "$GIT_INDEX_FILE" == "$EXISTING/.git/index" && "$GIT_OBJECT_DIRECTORY" == "$EXISTING/.git/objects" ]]
'''], env=environment, cwd=self.root, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.repository_bytes(existing), before)
        self.assertTrue((self.project / ".git").is_dir())
        self.assertEqual(self.git("branch", "--show-current").stdout.strip(), "main")

    def test_concurrent_work_is_not_staged_or_committed(self):
        self.env["ACFS_TEST_INJECT_WORK"] = "1"
        result = self.create()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.committed(), {"README.md", ".gitignore", ".ubsignore", "AGENTS.md"})
        self.assert_user_work_preserved()

    def test_skipped_features_do_not_expand_commit_scope(self):
        self.env["ACFS_TEST_INJECT_WORK"] = "1"
        result = self.create("--no-agents", "--no-claude")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.committed(), {"README.md", ".gitignore", ".ubsignore"})
        self.assert_user_work_preserved()

    def test_global_ignore_rules_are_respected(self):
        self.env["ACFS_TEST_INJECT_WORK"] = "1"
        ignore = self.root / "global-ignore"
        ignore.write_text("AGENTS.md\n.ubsignore\n.claude/\n")
        with self.config.open("a") as config:
            config.write('[core]\n excludesFile = "' + str(ignore) + '"\n')
        result = self.create()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.committed(), {"README.md", ".gitignore"})
        self.assertTrue((self.project / "AGENTS.md").is_file())
        self.assert_user_work_preserved()

    def test_failed_commit_keeps_untracked_work_out_of_index(self):
        self.env.update(ACFS_TEST_INJECT_WORK="1", ACFS_TEST_GIT_FAILURE="commit")
        result = self.create()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Partial project left at:", result.stderr)
        self.assertTrue((self.project / "README.md").is_file())
        staged = self.git("diff", "--cached", "--name-only").stdout.splitlines()
        self.assertIn("concurrent-staged.txt", staged)
        self.assertNotIn("concurrent-untracked.txt", staged)
        self.assertNotEqual(self.git("rev-parse", "--verify", "HEAD", check=False).returncode, 0)

    def test_missing_identity_does_not_stage_unrelated_work(self):
        self.env["ACFS_TEST_INJECT_WORK"] = "1"
        self.config.write_text("[commit]\n gpgsign = false\n")
        result = self.create()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Git user not configured", result.stdout)
        self.assertNotIn("concurrent-untracked.txt", self.git("diff", "--cached", "--name-only").stdout.splitlines())
        self.assertNotEqual(self.git("rev-parse", "--verify", "HEAD", check=False).returncode, 0)

    def test_failed_git_init_preserves_partial_project(self):
        self.env["ACFS_TEST_GIT_FAILURE"] = "init"
        result = self.create()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Partial project left at:", result.stderr)
        self.assertTrue(self.project.is_dir())
        self.assertFalse((self.project / ".git").exists())

    def test_all_generated_files_ignored_does_not_commit_user_index(self):
        self.env["ACFS_TEST_INJECT_WORK"] = "1"
        ignore = self.root / "global-ignore"
        ignore.write_text("README.md\n.gitignore\n.ubsignore\nAGENTS.md\n.claude/\n")
        with self.config.open("a") as config:
            config.write('[core]\n excludesFile = "' + str(ignore) + '"\n')
        result = self.create()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotEqual(self.git("rev-parse", "--verify", "HEAD", check=False).returncode, 0)
        self.assert_user_work_preserved()

    def test_existing_agents_file_is_preserved_outside_initial_commit(self):
        self.env.update(ACFS_TEST_INJECT_WORK="1", ACFS_TEST_EXISTING_AGENTS="1")
        result = self.create()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.project / "AGENTS.md").read_text(), "existing user instructions\n")
        self.assertNotIn("AGENTS.md", self.committed())
        self.assertNotIn("AGENTS.md", self.git("diff", "--cached", "--name-only").stdout.splitlines())

    def test_git_inspection_and_staging_errors_do_not_report_success(self):
        for command in ("check-ignore", "add", "diff"):
            with self.subTest(command=command):
                self.project = self.root / ("failure-" + command)
                self.env["ACFS_TEST_GIT_FAILURE"] = command
                result = self.create()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Partial project left at:", result.stderr)
                self.assertNotIn("Project myapp ready", result.stdout)
                self.assertTrue((self.project / "README.md").is_file())

    def test_beads_initial_commit_includes_only_known_shareable_outputs(self):
        # Model br's generated files without touching any real tracker.
        br = self.bin / "br"
        br.write_text("#!" + sys.executable + "\n" + r'''
from pathlib import Path
directory = Path(".beads")
directory.mkdir()
(directory / ".gitignore").write_text("*.db\n")
for name in ("config.yaml", "metadata.json", "issues.jsonl", "README.md", "beads.db", "user-notes.txt"):
    (directory / name).write_text("fixture\n")
''')
        br.chmod(0o700)
        result = self.create(with_beads=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.committed(), {"README.md", ".gitignore", ".ubsignore", "AGENTS.md",
                                           ".beads/.gitignore", ".beads/config.yaml", ".beads/metadata.json",
                                           ".beads/issues.jsonl", ".beads/README.md"})
        self.assertEqual((self.project / ".beads/user-notes.txt").read_text(), "fixture\n")
        self.assertEqual((self.project / ".beads/beads.db").read_text(), "fixture\n")

    def install_beads_scope_fixture(self):
        """Exercise the real launch boundary with a directory-aware br fixture."""
        br = self.bin / "br"
        br.write_text("#!" + sys.executable + "\n" + r'''
import json, os, sys
from pathlib import Path
assert sys.argv[1:] in (["init"], ["ready", "--json"]), sys.argv
keys = ("BEADS_DIR", "BEADS_DB", "BD_DB", "BD_DATABASE", "BEADS_JSONL", "BEADS_CACHE_DIR")
Path(os.environ["ACFS_TEST_BEADS_SCOPE"]).write_text(json.dumps({
    "cwd": str(Path.cwd()), "selectors": {key: os.environ.get(key) for key in keys},
    "actor": os.environ.get("BR_ACTOR"), "output": os.environ.get("BR_OUTPUT_FORMAT"),
}))
if os.environ.get("ACFS_TEST_BEADS_FAIL") == "1":
    sys.exit(23)
# Like real br init, BEADS_DIR controls the new workspace independently of cwd.
directory = Path(os.environ.get("BEADS_DIR", ".beads"))
if sys.argv[1] == "ready":
    assert (directory / "beads.db").is_file()
    print("[]")
    sys.exit(0)
directory.mkdir()
(directory / ".gitignore").write_text("*.db\n")
(directory / "metadata.json").write_text('{"database":"beads.db","jsonl_export":"issues.jsonl"}\n')
(directory / "config.yaml").write_text("# new project\n")
(directory / "issues.jsonl").write_text("")
(directory / "beads.db").write_text("controlled tracker\n")
''')
        br.chmod(0o700)
        scope = self.root / "beads-scope.json"
        self.env.update(ACFS_TEST_BEADS_SCOPE=str(scope), BR_ACTOR="fixture-agent", BR_OUTPUT_FORMAT="json")
        return scope

    def test_beads_selectors_cannot_redirect_cli_initialization(self):
        scope = self.install_beads_scope_fixture()
        for selector in BEADS_SELECTORS:
            with self.subTest(selector=selector):
                self.project = self.root / ("cli-" + selector)
                outside = self.root / ("outside-" + selector)
                outside.mkdir()
                (outside / "user-work.txt").write_text("existing tracker work\n")
                before = self.repository_bytes(outside)
                environment = self.env | {selector: str(outside / "redirected")}
                result = self.create("--no-agents", "--no-claude", with_beads=True, environment=environment)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertTrue((self.project / ".beads/beads.db").is_file())
                self.assertEqual(self.repository_bytes(outside), before)
                observation = json.loads(scope.read_text())
                self.assertEqual(observation["cwd"], str(self.project))
                self.assertEqual(observation["selectors"], dict.fromkeys(BEADS_SELECTORS))
                self.assertEqual((observation["actor"], observation["output"]), ("fixture-agent", "json"))
                self.assertIn(".beads/issues.jsonl", self.committed())
                self.assertNotIn(".beads/beads.db", self.committed())

    def test_tui_beads_initialization_preserves_callers_environment_on_success_and_failure(self):
        scope = self.install_beads_scope_fixture()
        outside = self.root / "retained-tracker"
        outside.mkdir()
        (outside / "user-work.txt").write_text("existing tracker work\n")
        before = self.repository_bytes(outside)
        for fail in ("0", "1"):
            with self.subTest(failure=fail):
                self.project = self.root / ("tui-" + fail)
                self.project.mkdir()
                overrides = {key: str(outside / key) for key in BEADS_SELECTORS}
                environment = self.env | overrides | {
                    "ERROR_SCRIPT": str(ROOT / "scripts/lib/newproj_errors.sh"),
                    "PROJECT": str(self.project), "OUTSIDE": str(outside), "ACFS_TEST_BEADS_FAIL": fail,
                }
                result = subprocess.run([BASH, "-c", r'''
set -eu
source "$ERROR_SCRIPT"
status=0
try_br_init "$PROJECT" || status=$?
if [[ "$ACFS_TEST_BEADS_FAIL" == 1 ]]; then [[ $status == 2 ]]; else [[ $status == 0 ]]; fi
for key in BEADS_DIR BEADS_DB BD_DB BD_DATABASE BEADS_JSONL BEADS_CACHE_DIR; do
    [[ "${!key}" == "$OUTSIDE/$key" ]]
done
[[ "$BR_ACTOR" == fixture-agent && "$BR_OUTPUT_FORMAT" == json ]]
'''], env=environment, cwd=self.root, text=True, capture_output=True, timeout=10)
                self.assertEqual(result.returncode, 0, result.stderr)
                observation = json.loads(scope.read_text())
                self.assertEqual(observation["cwd"], str(self.project))
                self.assertEqual(observation["selectors"], dict.fromkeys(BEADS_SELECTORS))
                self.assertEqual((self.project / ".beads/beads.db").is_file(), fail == "0")
                self.assertEqual(self.repository_bytes(outside), before)

    def test_reviewed_bootstrap_drops_all_beads_database_aliases(self):
        scope = self.install_beads_scope_fixture()
        outside = self.root / "reviewed-outside"
        outside.mkdir()
        (outside / "user-work.txt").write_text("existing tracker work\n")
        before = self.repository_bytes(outside)
        environment = self.env | {key: str(outside / key) for key in BEADS_SELECTORS}
        plan = subprocess.run([BASH, str(ROOT / "scripts/lib/newproj.sh"), "--plan", "demo",
                               str(self.project), "--with", "git,beads"], env=environment,
                              cwd=self.root, text=True, capture_output=True, timeout=10)
        self.assertEqual(plan.returncode, 0, plan.stderr)
        plan_path = self.root / "reviewed-plan.json"
        plan_path.write_text(plan.stdout)
        result = subprocess.run([BASH, str(ROOT / "scripts/lib/newproj.sh"), "--apply",
                                 str(plan_path), "--yes"], env=environment, cwd=self.root,
                                text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["completed_commands"], ["git-init", "beads-init"])
        self.assertTrue((self.project / ".beads/beads.db").is_file())
        self.assertEqual(self.repository_bytes(outside), before)
        observation = json.loads(scope.read_text())
        self.assertEqual(observation["cwd"], str(self.project))
        self.assertEqual(observation["selectors"], dict.fromkeys(BEADS_SELECTORS))


@unittest.skipUnless(BASH, "Bash is required")
class FileWriterTests(unittest.TestCase):
    """Exercise the actual writer, including linked paths and failed writes."""

    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="acfs-writer-"))
        self.project = self.root / "project"
        self.project.mkdir()
        self.target = self.project / "new file.txt"
        self.env = {**os.environ, "ERROR_SCRIPT": str(ROOT / "scripts/lib/newproj_errors.sh"),
                    "TARGET": str(self.target), "PROJECT": str(self.project),
                    "RECEIPT": str(self.root / "tracked"), "ACFS_TEST_MODE": "1",
                    "CONTENT": "first line\nsecond line with ' quotes and λ\n\n"}

    def write(self, setup="", *, target=None, limit=None):
        if target is not None:
            self.env["TARGET"] = str(target)
        script = r'''
set -euo pipefail
source "$ERROR_SCRIPT"
log_debug() { :; }
log_info() { :; }
log_error() { :; }
log_file_op() { :; }
begin_project_creation "$PROJECT"
''' + setup + r'''
status=0
try_write_file "$TARGET" "$CONTENT" || status=$?
printf '%s\0' "${WIZARD_CREATED_FILES[@]}" > "$RECEIPT"
exit "$status"
'''
        def constrain_file():
            resource.setrlimit(resource.RLIMIT_FSIZE, (limit, limit))
        return subprocess.run([BASH, "-c", script], env=self.env, cwd=self.project,
                              text=True, capture_output=True, timeout=10, check=False,
                              preexec_fn=constrain_file if limit is not None else None)

    def tracked(self):
        return {os.fsdecode(p) for p in (self.root / "tracked").read_bytes().split(b"\0") if p}

    def test_nested_content_and_umask_are_preserved(self):
        target = self.project / "spaces ' [x]\nline" / "nested" / "file.txt"
        result = self.write("umask 027\n", target=target)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(target.read_bytes(), self.env["CONTENT"].encode())
        self.assertEqual(target.stat().st_mode & 0o777, 0o640)
        self.assertEqual(self.tracked(), {str(target), str(target.parent), str(target.parent.parent)})
        self.assertFalse(self.project.as_posix() in self.tracked())

    def test_relative_target_and_empty_content(self):
        self.env["CONTENT"] = ""
        result = self.write(target=Path("relative") / "empty.txt")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.project / "relative/empty.txt").read_bytes(), b"")
        self.assertEqual(self.tracked(), {"relative", "relative/empty.txt"})

    def test_permissive_umask_does_not_grant_other_users_write_access(self):
        target = self.project / "new-directory/file.txt"
        result = self.write("umask 000\n", target=target)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(target.stat().st_mode & 0o777, 0o644)
        self.assertEqual(target.parent.stat().st_mode & 0o777, 0o755)

    def test_writer_does_not_change_callers_umask(self):
        result = self.write("umask 027\nexpected_umask=$(umask)\n"
                            "trap '[[ $(umask) == \"$expected_umask\" ]] || exit 93' EXIT\n")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_existing_file_is_not_overwritten(self):
        self.target.write_bytes(b"user data")
        result = self.write()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Refusing to overwrite existing file", result.stderr)
        self.assertEqual(self.target.read_bytes(), b"user data")
        self.assertEqual(self.tracked(), set())

    def test_dangling_leaf_is_not_followed(self):
        outside = self.root / "outside-new"
        self.target.symlink_to(outside)
        result = self.write()
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.target.is_symlink())
        self.assertFalse(outside.exists())
        self.assertEqual(self.tracked(), set())

    def test_existing_symlink_and_hardlink_targets_are_preserved(self):
        outside = self.root / "outside-data"
        outside.write_bytes(b"retained user data")
        for kind in ("symlink", "hardlink"):
            with self.subTest(kind=kind):
                target = self.project / kind
                if kind == "symlink":
                    target.symlink_to(outside)
                else:
                    os.link(outside, target)
                result = self.write(target=target)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(outside.read_bytes(), b"retained user data")
                self.assertEqual(self.tracked(), set())

    def test_symlink_parent_never_creates_outside_file(self):
        outside = self.root / "outside-directory"
        outside.mkdir()
        link = self.project / "linked"
        link.symlink_to(outside, target_is_directory=True)
        result = self.write(target=link / "nested/file.txt")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(list(outside.iterdir()), [])
        self.assertEqual(self.tracked(), set())

    def test_symlink_then_dotdot_is_not_lexically_collapsed(self):
        outside = self.root / "outside-directory"
        outside.mkdir()
        link = self.project / "linked"
        link.symlink_to(outside, target_is_directory=True)
        result = self.write(target=str(link) + "/../escaped.txt")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / "escaped.txt").exists())
        self.assertFalse((self.project / "escaped.txt").exists())

    def test_fifo_is_refused_without_blocking(self):
        os.mkfifo(self.target)
        result = self.write()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.tracked(), set())

    def test_concurrent_file_is_not_overwritten(self):
        # Insert a real competing write at content delivery. For the Bash
        # writer this is after its existence check; the Python delegate waits
        # for the same competing write before trying its exclusive open.
        self.env["RACE_MARKER"] = str(self.root / "race-injected")
        result = self.write(r'''
printf() {
    if [[ "$1" == '%s' && "${2:-}" == "$CONTENT" ]]; then
        builtin printf 'concurrent user data' > "$TARGET"
        : > "$RACE_MARKER"
    fi
    builtin printf "$@"
}
python3() {
    for ((attempt=0; attempt<200; attempt++)); do
        [[ -f "$RACE_MARKER" ]] && break
        sleep 0.01
    done
    [[ -f "$RACE_MARKER" ]] || return 91
    command python3 "$@"
}
''')
        self.assertTrue((self.root / "race-injected").is_file())
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.target.read_bytes(), b"concurrent user data")
        self.assertEqual(self.tracked(), set())

    def test_missing_python_refuses_before_creating_directories(self):
        result = self.write(r'''
command() {
    if [[ "$1" == -v && "${2:-}" == python3 ]]; then return 1; fi
    builtin command "$@"
}
''', target=self.project / "missing/child.txt")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.project / "missing").exists())

    def test_failed_write_preserves_partial_file_and_never_reports_success(self):
        self.env["CONTENT"] = "x" * 4096
        result = self.write("trap '' XFSZ\n", limit=512)
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.target.is_file())
        self.assertLessEqual(self.target.stat().st_size, 512)
        self.assertEqual(self.tracked(), set())

    def progress(self, body):
        # Keep the existing step/renderer fixtures; substitute only the real
        # file writer so recovery tests cannot hide its filesystem behavior.
        env = {**self.env, "SCRIPT": str(SCRIPT), "EVENTS": str(self.root / "events"),
               "OUTSIDE": str(self.root / "outside-policy")}
        script = 'source "$ERROR_SCRIPT"\nactual_writer=$(declare -f try_write_file)\n'
        script += HARNESS + '\neval "$actual_writer"\n' + body
        return subprocess.run([BASH, "-c", script], env=env, cwd=self.root,
                              text=True, capture_output=True, timeout=10, check=False)

    def test_actual_writer_allows_resume_without_rewriting_completed_readme(self):
        result = self.progress(r'''
run_creation && exit 91
before=$(stat -c '%i' "$PROJECT/README.md")
FAIL_STEP=''
run_creation
[[ "$(stat -c '%i' "$PROJECT/README.md")" == "$before" ]]
[[ "${STEP_STATUS[finalize]}" == success ]]
''')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertTrue((self.project / "AGENTS.md").is_file())
        self.assertNotIn("CLEANUP", (self.root / "events").read_text())

    def test_actual_writer_rejects_redirected_policy_during_resume(self):
        result = self.progress(r'''
FAIL_STEP=create_agents
run_creation && exit 91
ln -s "$OUTSIDE" "$PROJECT/AGENTS.md"
FAIL_STEP=''
if run_creation; then exit 92; fi
[[ "${STEP_STATUS[create_agents]}" == error ]]
[[ -f "$PROJECT/README.md" && ! -e "$OUTSIDE" ]]
''')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.root / "outside-policy").exists())
        self.assertTrue((self.project / "AGENTS.md").is_symlink())
        self.assertNotIn("CLEANUP", (self.root / "events").read_text())

    def test_actual_writer_cannot_complete_a_replacement_project(self):
        result = self.progress(r'''
run_creation && exit 91
mv -- "$PROJECT" "$PROJECT-retained"
mkdir -- "$PROJECT"
FAIL_STEP=''
if run_creation; then exit 92; fi
''')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(list(self.project.iterdir()), [])
        self.assertTrue(Path(str(self.project) + "-retained", "README.md").is_file())


if __name__ == "__main__":
    unittest.main(verbosity=2)
