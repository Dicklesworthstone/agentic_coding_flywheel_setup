"""Exercise integrity-aware updater no-ops with isolated, retained fixtures.

Receipt tests invoke the real Bash entrypoint, target runner and filesystem
validation. Agent Mail orchestration tests substitute release discovery and
service operations: they prove installation/reconciliation decisions, not
cryptographic authenticity. Signed-manifest verification is tested separately.
RCH tests use real version probes and installer checksum verification with
inert local payloads, release transport, and an installer that records drains.
Cargo tests keep the real target runner, deadlines and filesystem operations;
inert Git/Cargo executables model upstream revisions and native install tracking.
No package manager, external network, real tool installation or service runs.
"""
from contextlib import contextmanager
import errno
import fcntl
import hashlib
import io
import json
import os
from pathlib import Path
import pwd
import select
import shlex
import stat
import struct
import subprocess
import tarfile
import tempfile
import time
import unittest
from urllib.parse import unquote, urlsplit


ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path(os.environ.get("ACFS_UPDATE_TEST_LIBRARY", ROOT / "scripts/lib/update.sh"))

COMMON = r'''
source "$UPDATE_TEST_LIBRARY"
HOME="$TEST_HOME"
TARGET_HOME="$TEST_HOME"
TARGET_USER="$TEST_USER"
UPDATE_LOG_FILE="$TEST_ROOT/update.log"
DRY_RUN=false FORCE_MODE=false QUIET=true VERBOSE=false ABORT_ON_FAILURE=false
RED='' GREEN='' YELLOW='' CYAN='' BOLD='' DIM='' NC=''
SUCCESS_COUNT=0 SKIP_COUNT=0 FAIL_COUNT=0
# The fixture home belongs to the actual caller. Keep the real target runner,
# but isolate passwd-home resolution from this machine's real installation.
update_target_home() { printf '%s\n' "$TEST_HOME"; }
'''

AGENT_MAIL_FIXTURE = r'''
source "$REPO_ROOT/scripts/lib/security.sh"
# Keep the real admission gate available to tests that exercise rejection of
# installer revisions outside the explicitly reviewed release adapter.
fixture_production_release_resolver="$(declare -f update_agent_mail_release_contract)"
UPDATE_SECURITY_READY=true
ACFS_HOLDS_FILE="$TEST_ROOT/holds.yaml"
FORCE_MODE="${TEST_FORCE:-false}"
DRY_RUN="${TEST_DRY_RUN:-false}"
UPDATE_CMD_TIMEOUT=10
PIN="$TEST_PIN"
KNOWN_INSTALLERS[mcp_agent_mail]="https://fixture.invalid/reviewed/install.sh"
get_checksum() { printf '%s\n' "$PIN"; }
update_require_security() { return 0; }
acfs_refresh_loaded_checksums_from_remote() {
    [[ "${TEST_REFRESH_PIN:-false}" == true ]] || return 1
    PIN="$TEST_ACTUAL_PIN"
}
acfs_download_to_file() {
    [[ "$1" == "${KNOWN_INSTALLERS[mcp_agent_mail]}" ]] || return 1
    printf 'installer-download\n' >> "$TEST_ROOT/events"
    cat "$TEST_ROOT/installer.sh" > "$2"
}
# Substitute transport only: production staging, signed-metadata hash binding,
# archive parsing, installed-file comparisons, and kernel locking remain real.
update_download_release_file() {
    local kind='' source=''
    case "$1" in
        "$TEST_ARTIFACT_URL") kind=archive; source="$TEST_ROOT/release.tar.xz" ;;
        "${TEST_ARTIFACT_URL%/*}/SHA256SUMS") kind=manifest; source="$TEST_ROOT/SHA256SUMS" ;;
        "${TEST_ARTIFACT_URL%/*}/SHA256SUMS.minisig") kind=signature; source="$TEST_ROOT/SHA256SUMS.minisig" ;;
        *) return 22 ;;
    esac
    printf '%s-download\n' "$kind" >> "$TEST_ROOT/events"
    [[ "${TEST_RELEASE_FILE_UNAVAILABLE:-}" != "$kind" ]] || return 22
    cat "$source" > "$2"
}
update_create_target_readable_temp_file() { mktemp "$TEST_ROOT/stage.XXXXXX"; }
update_private_installer_tmpdir() { printf '%s\n' "$TEST_ROOT/private-tmp"; }
update_remove_target_installer_tmpdir() { :; }
# Preserve all shell-created staging files as diagnostic fixtures.
rm() { :; }

# This is the deliberate trust-fixture boundary. It supplies an already
# authenticated contract; these orchestration tests do not claim to test a
# Minisign signature. Script pin verification and receipt validation are real.
update_agent_mail_release_contract() {
    local -n fixture_release="$1"
    fixture_release=()
    printf 'resolve-release\n' >> "$TEST_ROOT/events"
    [[ "${TEST_CONTRACT_UNAVAILABLE:-false}" != true ]] || return 1
    local contract
    contract="$(/usr/bin/jq -c --arg url "$2" --arg pin "$3" \
        '.installer={url:$url,sha256:$pin}' "$TEST_ROOT/release-contract.json")" || return 1
    fixture_release=("$contract" "$TEST_RELEASE_TAG" "$TEST_ARTIFACT_URL" "$TEST_ARCHIVE_SHA")
}

update_source_stack_lib() { return 0; }
_stack_repair_agent_mail_cli_symlink() {
    printf 'repair-alias\n' >> "$TEST_ROOT/events"
    mkdir -p "$TEST_HOME/.local/bin"
    ln -sf "$TEST_HOME/mcp_agent_mail/am" "$TEST_HOME/.local/bin/am"
}
_stack_configure_agent_mail_service() {
    printf 'reconcile-service\n' >> "$TEST_ROOT/events"
    [[ "${TEST_SERVICE_HOLD:-false}" != true ]] || return 75
    [[ -x "$TEST_HOME/mcp_agent_mail/am" && -x "$TEST_HOME/mcp_agent_mail/mcp-agent-mail" ]] || return 1
    [[ "${TEST_SERVICE_FAILURE:-false}" != true ]] || return 1
    if [[ ! -f "$TEST_ROOT/healthy" || -f "$TEST_ROOT/unit-change" ]] \
        || ! cmp -s "$TEST_ROOT/running-image" "$TEST_HOME/mcp_agent_mail/mcp-agent-mail"; then
        printf 'restart-service\n' >> "$TEST_ROOT/events"
        cp "$TEST_HOME/mcp_agent_mail/mcp-agent-mail" "$TEST_ROOT/running-image"
        touch "$TEST_ROOT/healthy"
        if [[ -f "$TEST_ROOT/unit-change" ]]; then
            mv "$TEST_ROOT/unit-change" "$TEST_ROOT/unit-applied"
        fi
    fi
}
_stack_wait_for_agent_mail_health() {
    printf 'check-health\n' >> "$TEST_ROOT/events"
    [[ -f "$TEST_ROOT/healthy" ]]
}
'''

FIXTURE_INSTALLER = r'''#!/bin/bash
set -euo pipefail
printf 'install\n' >> "$TEST_ROOT/events"
printf '%s\n' "$@" > "$TEST_ROOT/installer-arguments"
dest=''
force=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dest) dest="$2"; shift 2 ;;
        --version|--artifact-url|--checksum) shift 2 ;;
        --force) force=true; shift ;;
        --yes|--no-service|--offline) shift ;;
        *) printf 'unexpected fixture installer argument: %s\n' "$1" >&2; exit 90 ;;
    esac
done
[[ "$dest" == "$TEST_HOME/mcp_agent_mail" ]] || exit 91
# The reviewed upstream installer probes existing executables for information
# unless --force is supplied. Model that behavior so a receipt-drift repair
# would actually execute a corrupted binary if ACFS omitted this argument.
if [[ "$force" != true ]]; then
    for existing in "$dest/mcp-agent-mail" "$dest/am"; do
        if [[ -x "$existing" ]]; then
            "$existing" --version >/dev/null 2>&1 || true
        fi
    done
fi
[[ "${TEST_INSTALLER_FAIL:-}" != before ]] || exit 17
mkdir -p "$dest"
lock="$dest/.mcp-agent-mail-install.lock.$(id -u).d"
if [[ ! -e "$lock" && ! -L "$lock" ]]; then
    mkdir -m 700 "$lock"
fi
[[ -d "$lock" && ! -L "$lock" && "$(stat -c %a "$lock")" == 700 ]] || exit 19
exec 8< "$lock"
flock -n -x 8 || exit 18
transaction="$dest/.mcp-agent-mail-install-transaction.active"
if [[ -e "$transaction" || -L "$transaction" ]]; then
    mv "$transaction" "$dest/fixture-recovered-transaction"
fi
cp "$TEST_ROOT/release/mcp-agent-mail" "$dest/mcp-agent-mail"
chmod 755 "$dest/mcp-agent-mail"
if [[ "${TEST_INSTALLER_MISSING_CLI:-false}" == true ]]; then
    if [[ -e "$dest/am" ]]; then mv "$dest/am" "$dest/am.not-installed"; fi
else
    cp "$TEST_ROOT/release/am" "$dest/am"
    chmod 755 "$dest/am"
fi
[[ "${TEST_INSTALLER_FAIL:-}" != after ]] || exit 23
'''


REAL_AGENT_MAIL_COMMAND_LINKS = r'''
# Link-specific cases use the real stack helper and account runner while keeping
# the service fixture. Isolate only passwd-home resolution from the real host.
fixture_service_helpers="$(declare -f _stack_configure_agent_mail_service _stack_wait_for_agent_mail_health)"
ACFS_BLUE=fixture
source "$REPO_ROOT/scripts/lib/stack.sh"
eval "$fixture_service_helpers"
_stack_target_home() { printf '%s\n' "$TEST_HOME"; }
log_warn() { printf '%s\n' "$*" >&2; }
'''


class IdempotencyFixture(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if os.name != "posix" or not Path("/bin/bash").is_file():
            raise unittest.SkipTest("requires Bash and a POSIX filesystem")
        cls.artifacts = Path(tempfile.mkdtemp(prefix="acfs-update-idempotency-"))
        print("Updater idempotency artifacts:", cls.artifacts, flush=True)

    def setUp(self):
        self.base = Path(tempfile.mkdtemp(prefix="case-", dir=self.artifacts))
        self.home = self.base / "target home"
        self.home.mkdir(mode=0o700)
        self.install = self.home / "mcp_agent_mail"
        self.install.mkdir(mode=0o755)
        self.server = self.install / "mcp-agent-mail"
        self.cli = self.install / "am"
        self.server.write_text('#!/bin/bash\nprintf "mcp-agent-mail 0.3.40\\n"\n')
        self.cli.write_text('#!/bin/bash\nprintf "am 0.3.40\\n"\n')
        for binary in (self.server, self.cli):
            binary.chmod(0o755)
        self.receipt_dir = self.home / ".local/state/acfs/verified-installs"
        self.receipt = self.receipt_dir / "mcp_agent_mail.json"
        self.contract = {
            "tool": "mcp_agent_mail",
            "installer_url": "https://fixture.invalid/reviewed/install.sh",
            "installer_sha256": "1" * 64,
            "release_tag": "v0.3.40",
            "target": "x86_64-unknown-linux-gnu",
            "manifest_sha256": "2" * 64,
            "signature_sha256": "3" * 64,
            "archive_sha256": "4" * 64,
        }
        self.env = {
            "PATH": "/usr/bin:/bin", "HOME": str(self.home),
            "TARGET_HOME": str(self.home), "TEST_HOME": str(self.home),
            "TEST_ROOT": str(self.base), "TEST_USER": pwd.getpwuid(os.geteuid()).pw_name,
            "UPDATE_TEST_LIBRARY": str(SOURCE), "REPO_ROOT": str(ROOT),
            "TMPDIR": str(self.base), "NO_COLOR": "1", "ACFS_INTERACTIVE": "false",
        }

    def shell(self, body, *, code=0, **env):
        result = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-c", COMMON + body],
            env=self.env | env, text=True, capture_output=True, timeout=30,
        )
        if code is not None:
            self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        return result

    def receipt_call(self, mode, *, contract=None, files=None, tool="mcp_agent_mail", code=0):
        contract = self.contract if contract is None else contract
        serialized = json.dumps(contract, sort_keys=True, separators=(",", ":"))
        files = [self.server, self.cli] if files is None else files
        arguments = ["update_release_receipt", mode, tool, serialized]
        if mode == "write":
            # These low-level filesystem tests explicitly supply fixture
            # expectations, including deliberately unsafe types/modes. They
            # test path validation, not independent release authenticity.
            # Updater tests below obtain expectations from archive members.
            arguments[1] = "write-verified"
            arguments.append(json.dumps(self.fixture_inventory(files)))
        command = shlex.join([*arguments, *(str(path) for path in files)])
        return self.shell(command, code=code)

    def fixture_inventory(self, files):
        expected = []
        for path in files:
            try:
                digest = hashlib.sha256(Path(path).read_bytes()).hexdigest()
                mode = stat.S_IMODE(Path(path).stat().st_mode)
            except OSError:
                # Keep nonexistent/invalid paths as inputs to the production
                # validator so the shell helper must refuse them itself.
                digest, mode = "0" * 64, 0o755
            expected.append({"path": str(path), "mode": mode, "sha256": digest})
        return expected

    def assert_receipt_refused(self, *, mode="match", **kwargs):
        result = self.receipt_call(mode, code=None, **kwargs)
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)


class RuntimeModeNormalizationTests(IdempotencyFixture):
    """Repair only private runtime objects, with all replaced paths retained."""

    def setUp(self):
        super().setUp()
        self.runtime = self.home / ".acfs"
        self.runtime.mkdir(mode=0o755)

    def runtime_file(self, path, mode=0o666):
        path.write_text("retained runtime fixture\n")
        path.chmod(mode)
        return path

    def normalize(self, runtime=None):
        return self.shell(r'''
log_to_file() { printf '%s\n' "$*" >&2; }
update_normalize_runtime_modes "$TEST_RUNTIME_ROOT"
''', TEST_RUNTIME_ROOT=str(self.runtime if runtime is None else runtime))

    def assert_skipped(self, result, component):
        # The shell API is deliberately best effort. A refusal must be visible
        # even though it does not change the surrounding updater's exit status.
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(str(component), result.stderr)
        self.assertIn("incomplete", result.stderr.lower())

    def runtime_source(self):
        text = SOURCE.read_text()
        marker = "<<'ACFS_RUNTIME_MODES_PY'\n"
        self.assertIn(marker, text)
        return text.split(marker, 1)[1].split("\nACFS_RUNTIME_MODES_PY\n", 1)[0]

    def test_world_writable_and_special_directories_preserve_their_subtrees(self):
        unsafe = []
        for mode in (0o777, 0o1775, 0o2775):
            directory = self.runtime / f"shared-{mode:04o}"
            directory.mkdir(mode=0o755)
            directory.chmod(mode)
            payload = self.runtime_file(directory / "shared-script.sh")
            unsafe.append((directory, payload, mode))
        private = self.runtime_file(self.runtime / "private-script.sh", 0o664)
        result = self.normalize()
        for directory, payload, mode in unsafe:
            with self.subTest(mode=f"{mode:04o}"):
                self.assertEqual(stat.S_IMODE(directory.stat().st_mode), mode)
                self.assertEqual(stat.S_IMODE(payload.stat().st_mode), 0o666)
                self.assert_skipped(result, directory)
        self.assertEqual(stat.S_IMODE(private.stat().st_mode), 0o644)

    def test_hardlinked_files_do_not_change_the_alias_outside_the_runtime(self):
        payload = self.runtime_file(self.runtime / "linked-script.sh")
        outside = self.base / "outside-script.sh"
        os.link(payload, outside)
        private = self.runtime_file(self.runtime / "private-script.sh", 0o664)
        result = self.normalize()
        self.assertEqual(stat.S_IMODE(payload.stat().st_mode), 0o666)
        self.assertEqual(stat.S_IMODE(outside.stat().st_mode), 0o666)
        self.assertEqual(payload.stat().st_nlink, 2)
        self.assertEqual(outside.read_text(), "retained runtime fixture\n")
        self.assertEqual(stat.S_IMODE(private.stat().st_mode), 0o644)
        self.assert_skipped(result, payload)

    def test_symlink_above_runtime_cannot_redirect_permission_repairs(self):
        payload = self.runtime_file(self.runtime / "script.sh")
        alias = self.base / "home-alias"
        alias.symlink_to(self.home, target_is_directory=True)
        result = self.normalize(alias / self.runtime.name)
        self.assertEqual(stat.S_IMODE(payload.stat().st_mode), 0o666)
        self.assertTrue(alias.is_symlink())
        self.assert_skipped(result, alias)

    def test_symlinked_runtime_root_is_diagnosed_and_preserved(self):
        payload = self.runtime_file(self.runtime / "script.sh")
        alias = self.home / "runtime-alias"
        alias.symlink_to(self.runtime, target_is_directory=True)
        result = self.normalize(alias)
        self.assertEqual(stat.S_IMODE(payload.stat().st_mode), 0o666)
        self.assertTrue(alias.is_symlink())
        self.assert_skipped(result, alias)

    def test_writable_ancestor_is_not_repaired_or_used_for_traversal(self):
        payload = self.runtime_file(self.runtime / "script.sh")
        self.home.chmod(0o775)
        result = self.normalize()
        self.assertEqual(stat.S_IMODE(self.home.stat().st_mode), 0o775)
        self.assertEqual(stat.S_IMODE(payload.stat().st_mode), 0o666)
        self.assert_skipped(result, self.home)

    def test_symlink_leaves_never_change_external_files_or_directories(self):
        outside = self.base / "outside-runtime"
        outside.mkdir(mode=0o755)
        outside.chmod(0o777)
        payload = self.runtime_file(outside / "script.sh")
        (self.runtime / "directory-link").symlink_to(outside, target_is_directory=True)
        (self.runtime / "file-link").symlink_to(payload)
        private = self.runtime_file(self.runtime / "private-script.sh", 0o664)
        self.normalize()
        self.assertEqual(stat.S_IMODE(outside.stat().st_mode), 0o777)
        self.assertEqual(stat.S_IMODE(payload.stat().st_mode), 0o666)
        self.assertEqual(stat.S_IMODE(private.stat().st_mode), 0o644)
        self.assertTrue((self.runtime / "directory-link").is_symlink())
        self.assertTrue((self.runtime / "file-link").is_symlink())

    def test_actual_foreign_owned_runtime_is_refused_without_traversal(self):
        # This is a real foreign UID, not a modeled stat result. The candidate
        # helper must reject it before enumeration or any chmod is attempted.
        foreign = Path("/etc")
        before = foreign.stat()
        if before.st_uid == os.geteuid():
            self.skipTest("requires a readable directory owned by a different UID")
        program = f'''
import os, sys
def forbidden(*args, **kwargs):
    raise AssertionError("unexpected foreign traversal or mutation")
os.scandir = os.fchmod = forbidden
sys.argv = ["acfs-runtime-modes", {str(foreign)!r}, "false"]
exec(compile({self.runtime_source()!r}, "update.sh:ACFS_RUNTIME_MODES_PY", "exec"))
'''
        result = subprocess.run(["/usr/bin/python3", "-I", "-c", program],
                                env=self.env, text=True, capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn(str(foreign), result.stdout)
        self.assertIn(f"uid={before.st_uid}", result.stdout)
        self.assertIn("foreign-owned", result.stdout)
        self.assertNotIn("unexpected foreign traversal or mutation", result.stdout + result.stderr)
        after = foreign.stat()
        self.assertEqual((after.st_uid, after.st_mode, after.st_mtime_ns),
                         (before.st_uid, before.st_mode, before.st_mtime_ns))

    def test_only_runtime_root_git_metadata_is_pruned(self):
        root_git = self.runtime / ".git"
        root_git.mkdir(mode=0o755)
        root_git.chmod(0o775)
        root_head = self.runtime_file(root_git / "HEAD", 0o664)
        nested = self.runtime / "nested"
        nested.mkdir(mode=0o755)
        nested_git = nested / ".git"
        nested_git.mkdir(mode=0o755)
        nested_head = self.runtime_file(nested_git / "HEAD", 0o664)
        self.normalize()
        self.assertEqual(stat.S_IMODE(root_git.stat().st_mode), 0o775)
        self.assertEqual(stat.S_IMODE(root_head.stat().st_mode), 0o664)
        self.assertEqual(stat.S_IMODE(nested_head.stat().st_mode), 0o644)

    def test_named_or_default_acl_blocks_permission_changes(self):
        if not hasattr(os, "setxattr"):
            self.skipTest("requires POSIX ACL extended attributes")
        for kind, attribute in (("file", "system.posix_acl_access"),
                                ("directory", "system.posix_acl_access"),
                                ("directory", "system.posix_acl_default")):
            with self.subTest(kind=kind, acl=attribute):
                component = self.runtime / (kind + "-" + attribute)
                if kind == "file":
                    self.runtime_file(component, 0o664)
                    permissions = (6, 6, 4, 6, 4)
                else:
                    component.mkdir(mode=0o755)
                    component.chmod(0o775)
                    permissions = (7, 7, 5, 7, 5)
                acl = struct.pack("<I", 2) + b"".join(
                    struct.pack("<HHI", tag, permission, identifier)
                    for (tag, identifier), permission in zip(
                        ((1, 0xffffffff), (2, os.geteuid()), (4, 0xffffffff),
                         (16, 0xffffffff), (32, 0xffffffff)), permissions)
                )
                try:
                    os.setxattr(component, attribute, acl)
                except OSError as error:
                    if error.errno in (errno.ENOTSUP, errno.EOPNOTSUPP):
                        self.skipTest("fixture filesystem does not support POSIX ACLs")
                    raise
                before = component.stat()
                result = self.normalize()
                self.assert_skipped(result, component)
                self.assertEqual(component.stat().st_mode, before.st_mode)
                self.assertEqual(os.getxattr(component, attribute), acl)

    def test_modeled_shared_group_membership_preserves_directory_and_file_modes(self):
        directory = self.runtime / "shared-group"
        directory.mkdir(mode=0o755)
        directory.chmod(0o775)
        payload = self.runtime_file(directory / "script.sh")
        top_file = self.runtime_file(self.runtime / "shared-file.sh", 0o664)
        # Only the NSS membership result is modeled. UID/GID, paths, modes,
        # descriptor identity and fchmod all use the real filesystem.
        program = f'''
import grp, sys
original = grp.getgrgid
def shared_group(gid):
    group = original(gid)
    return grp.struct_group((group.gr_name, group.gr_passwd, group.gr_gid,
                             list(group.gr_mem) + ["another-group-member"]))
grp.getgrgid = shared_group
sys.argv = ["acfs-runtime-modes", {str(self.runtime)!r}, "false"]
exec(compile({self.runtime_source()!r}, "update.sh:ACFS_RUNTIME_MODES_PY", "exec"))
'''
        result = subprocess.run(["/usr/bin/python3", "-I", "-c", program],
                                env=self.env, text=True, capture_output=True, timeout=15)
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(str(directory), result.stdout + result.stderr)
        self.assertIn(str(top_file), result.stdout + result.stderr)
        self.assertEqual(stat.S_IMODE(directory.stat().st_mode), 0o775)
        self.assertEqual(stat.S_IMODE(payload.stat().st_mode), 0o666)
        self.assertEqual(stat.S_IMODE(top_file.stat().st_mode), 0o664)

    def replacing_runtime_path(self, kind):
        payload = self.runtime_file(self.runtime / "script.sh", 0o664)
        outside = self.base / "outside-runtime"
        outside.mkdir(mode=0o755)
        victim = self.runtime_file(outside / "script.sh")
        original = payload.stat()
        ready_read, ready_write = os.pipe()
        resume_read, resume_write = os.pipe()
        program = f'''
import os, sys
ready, resume = {ready_write}, {resume_read}
triggered = False
def barrier(fd):
    global triggered
    info = os.fstat(fd)
    if not triggered and (info.st_dev, info.st_ino) == {(original.st_dev, original.st_ino)!r}:
        triggered = True
        os.write(ready, b"ready")
        if os.read(resume, 1) != b"x":
            raise RuntimeError("replacement harness did not resume")
original_open, original_fchmod = os.open, os.fchmod
def intercepted_open(path, flags, *args, **kwargs):
    fd = original_open(path, flags, *args, **kwargs)
    if {kind!r} == "ancestor":
        barrier(fd)
    return fd
def intercepted_fchmod(fd, mode):
    if {kind!r} == "file":
        barrier(fd)
    return original_fchmod(fd, mode)
os.open, os.fchmod = intercepted_open, intercepted_fchmod
sys.argv = ["acfs-runtime-modes", {str(self.runtime)!r}, "false"]
exec(compile({self.runtime_source()!r}, "update.sh:ACFS_RUNTIME_MODES_PY", "exec"))
'''
        process = subprocess.Popen(
            ["/usr/bin/python3", "-I", "-c", program], env=self.env,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            pass_fds=(ready_write, resume_read),
        )
        os.close(ready_write)
        os.close(resume_read)
        try:
            ready, _, _ = select.select([ready_read], [], [], 5)
            self.assertTrue(ready, "production helper never reached the replacement barrier")
            signal = os.read(ready_read, 5)
            if signal != b"ready":
                stdout, stderr = process.communicate(timeout=5)
                self.fail("helper exited before replacement: " + stdout + stderr)
            component = payload if kind == "file" else self.runtime
            component.rename(self.base / "preserved-original")
            component.symlink_to(victim if kind == "file" else outside,
                                 target_is_directory=(kind == "ancestor"))
            os.write(resume_write, b"x")
            stdout, stderr = process.communicate(timeout=10)
            self.assertNotEqual(process.returncode, 0, stdout + stderr)
            self.assertIn(str(component), stdout + stderr)
            self.assertIn("incomplete", (stdout + stderr).lower())
            self.assertTrue(component.is_symlink())
            self.assertEqual(stat.S_IMODE(victim.stat().st_mode), 0o666)
            self.assertEqual(victim.read_text(), "retained runtime fixture\n")
        finally:
            os.close(ready_read)
            os.close(resume_write)
            if process.poll() is None:
                process.kill()
                process.communicate()

    def test_concurrent_file_replacement_cannot_chmod_symlink_target(self):
        self.replacing_runtime_path("file")

    def test_concurrent_ancestor_replacement_cannot_redirect_runtime_repairs(self):
        self.replacing_runtime_path("ancestor")


class InstallerStagingTests(unittest.TestCase):
    """Real filesystem staging checks; preserve fixtures and replaced paths.

    Race tests run the exact embedded production Python. Test-side barriers
    change syscall scheduling while a separate process replaces directories;
    no ownership, identity, or permission result is mocked.
    """

    @classmethod
    def setUpClass(cls):
        if os.name != "posix" or not Path("/bin/bash").is_file():
            raise unittest.SkipTest("requires Bash and a POSIX filesystem")
        cls.artifacts = Path(tempfile.mkdtemp(prefix="acfs-installer-staging-", dir="/tmp"))
        print("Installer staging artifacts:", cls.artifacts, flush=True)

    def setUp(self):
        self.base = Path(tempfile.mkdtemp(prefix="case-", dir=self.artifacts))
        self.home = self.base / "target home"
        self.home.mkdir(mode=0o700)
        self.env = {
            "PATH": "/usr/bin:/bin", "HOME": str(self.home),
            "TARGET_HOME": str(self.home), "REPO_ROOT": str(ROOT),
            "TEST_ROOT": str(self.base), "NO_COLOR": "1", "ACFS_INTERACTIVE": "false",
        }

    def shell(self, body, **env):
        return subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-c",
             'source "$REPO_ROOT/scripts/lib/security.sh"\n' + body],
            env=self.env | env, text=True, capture_output=True, timeout=15,
        )

    def prepare(self, home=None, *, mask="002"):
        home = self.home if home is None else home
        return self.shell(
            'umask "$TEST_UMASK"\nacfs_prepare_installer_tmpdir "$HOME" cass\n',
            HOME=str(home), TARGET_HOME=str(home), TEST_UMASK=mask,
        )

    def assert_private_path(self, path, home):
        self.assertEqual(path.parent, home / ".cache/acfs/installer-tmp")
        self.assertTrue(path.name.startswith("cass."), path)
        for component in (home / ".cache", home / ".cache/acfs",
                          home / ".cache/acfs/installer-tmp", path):
            info = component.lstat()
            self.assertTrue(stat.S_ISDIR(info.st_mode), component)
            self.assertEqual(info.st_uid, os.geteuid(), component)
            self.assertEqual(stat.S_IMODE(info.st_mode), 0o700, component)

    def assert_refused(self, result, component, *, mode=None):
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stdout, "", result.stdout + result.stderr)
        self.assertIn(str(component), result.stderr)
        if mode is not None:
            self.assertIn(f"{mode:04o}", result.stderr)
        self.assertRegex(result.stderr.lower(), r"inspect|repair|recover|chmod")

    def cache_tree(self, home=None):
        home = self.home if home is None else home
        parent = home
        for name in (".cache", "acfs", "installer-tmp"):
            parent = parent / name
            parent.mkdir(mode=0o755)
            parent.chmod(0o755)
        return parent

    @staticmethod
    def staging_source():
        return (ROOT / "scripts/lib/security.sh").read_text().split(
            "<<'ACFS_INSTALLER_STAGING_PY'\n", 1
        )[1].split("\nACFS_INSTALLER_STAGING_PY", 1)[0]

    def test_fresh_staging_is_private_under_002_and_022_without_changing_caller_umask(self):
        for mask in ("002", "022"):
            with self.subTest(umask=mask):
                home = self.base / ("home-" + mask)
                home.mkdir(mode=0o700)
                result = self.shell(r'''
umask "$TEST_UMASK"
before="$(umask)"
acfs_prepare_installer_tmpdir "$HOME" cass || exit $?
[[ "$(umask)" == "$before" ]] || exit 89
''', HOME=str(home), TARGET_HOME=str(home), TEST_UMASK=mask)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assert_private_path(Path(result.stdout.strip()), home)

    def test_repeated_staging_allocates_distinct_private_directories_and_preserves_previous_run(self):
        first = self.prepare()
        self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
        first_dir = Path(first.stdout.strip())
        sentinel = first_dir / "other-run-data"
        sentinel.write_text("keep\n")
        second = self.prepare(mask="022")
        self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
        second_dir = Path(second.stdout.strip())
        self.assertNotEqual(first_dir, second_dir)
        self.assert_private_path(first_dir, self.home)
        self.assert_private_path(second_dir, self.home)
        self.assertEqual(sentinel.read_text(), "keep\n")

    def test_notification_debounce_cannot_seed_unsafe_staging_ancestors(self):
        for mask in ("002", "022"):
            with self.subTest(umask=mask):
                home = self.base / ("notify-" + mask)
                home.mkdir(mode=0o700)
                result = self.shell(r'''
source "$REPO_ROOT/scripts/lib/notify.sh"
umask "$TEST_UMASK"
before="$(umask)"
_acfs_notify_debounce_allowed staging-regression || exit 95
[[ -f "$HOME/.cache/acfs/notify/staging-regression.ts" ]] || exit 96
acfs_prepare_installer_tmpdir "$HOME" cass || exit $?
[[ "$(umask)" == "$before" ]] || exit 97
''', HOME=str(home), TARGET_HOME=str(home), TEST_UMASK=mask)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assert_private_path(Path(result.stdout.strip()), home)
                self.assertEqual(stat.S_IMODE((home / ".cache/acfs/notify").stat().st_mode), 0o700)

    def test_owned_0775_acfs_directories_are_tightened_with_visible_diagnostics(self):
        parent = self.cache_tree()
        dedicated = (parent.parent, parent)
        for directory in dedicated:
            directory.chmod(0o775)
        sentinel = parent / "existing-cache-data"
        sentinel.write_text("keep\n")
        result = self.prepare()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        for directory in dedicated:
            self.assertEqual(stat.S_IMODE(directory.stat().st_mode), 0o755)
            self.assertIn(str(directory), result.stderr)
        self.assertIn("0775", result.stderr)
        self.assertEqual(stat.S_IMODE((self.home / ".cache").stat().st_mode), 0o755)
        self.assertEqual(sentinel.read_text(), "keep\n")
        repeated = self.prepare()
        self.assertEqual(repeated.returncode, 0, repeated.stdout + repeated.stderr)
        self.assertNotIn("0775", repeated.stderr)

    def test_general_home_and_cache_0775_are_refused_without_permission_changes(self):
        for kind in ("home", "cache"):
            with self.subTest(component=kind):
                home = self.base / kind
                home.mkdir(mode=0o700)
                component = home if kind == "home" else home / ".cache"
                if kind == "cache":
                    component.mkdir(mode=0o755)
                component.chmod(0o775)
                result = self.prepare(home)
                self.assert_refused(result, component, mode=0o775)
                self.assertIn(str(os.geteuid()), result.stderr)
                self.assertEqual(stat.S_IMODE(component.stat().st_mode), 0o775)
                self.assertFalse((home / ".cache/acfs").exists())

    def test_world_writable_and_shared_special_mode_acfs_directories_are_not_repaired(self):
        for mode in (0o777, 0o1775, 0o2775):
            with self.subTest(mode=f"{mode:04o}"):
                home = self.base / f"home-{mode:04o}"
                home.mkdir(mode=0o700)
                parent = self.cache_tree(home)
                component = parent.parent
                component.chmod(mode)
                result = self.prepare(home)
                self.assert_refused(result, component, mode=mode)
                self.assertEqual(stat.S_IMODE(component.stat().st_mode), mode)
                self.assertEqual(list(parent.iterdir()), [])

    def test_foreign_owned_home_is_refused_without_creating_or_chmodding_anything(self):
        # /etc is an actual foreign-owned directory for unprivileged callers,
        # not a mocked stat result. No write can succeed there in this test.
        foreign = Path("/etc")
        before = foreign.stat()
        if before.st_uid == os.geteuid():
            self.skipTest("requires a real readable directory owned by a different UID")
        result = self.prepare(foreign)
        self.assert_refused(result, foreign, mode=stat.S_IMODE(before.st_mode))
        self.assertIn(str(before.st_uid), result.stderr)
        self.assertIn(str(os.geteuid()), result.stderr)
        after = foreign.stat()
        self.assertEqual((after.st_uid, after.st_mode, after.st_mtime_ns),
                         (before.st_uid, before.st_mode, before.st_mtime_ns))

    def test_named_or_default_posix_acl_prevents_automatic_permission_repair(self):
        if not hasattr(os, "setxattr"):
            self.skipTest("requires POSIX ACL extended attributes")
        # Linux POSIX ACL xattr version 2: owner, named user, owning group,
        # mask, other. Use a mapped UID even in single-UID user namespaces;
        # the presence of a named ACL must disable automatic mask changes.
        acl = struct.pack("<I", 2) + b"".join(
            struct.pack("<HHI", tag, permissions, identifier)
            for tag, permissions, identifier in (
                (1, 7, 0xffffffff), (2, 7, os.geteuid()),
                (4, 5, 0xffffffff), (16, 7, 0xffffffff), (32, 5, 0xffffffff),
            )
        )
        for attribute in ("system.posix_acl_access", "system.posix_acl_default"):
            with self.subTest(acl=attribute):
                home = self.base / attribute
                home.mkdir(mode=0o700)
                component = self.cache_tree(home).parent
                component.chmod(0o775)
                try:
                    os.setxattr(component, attribute, acl)
                except OSError as error:
                    if error.errno in (errno.ENOTSUP, errno.EOPNOTSUPP):
                        self.skipTest("fixture filesystem does not support POSIX ACLs")
                    raise
                result = self.prepare(home)
                self.assert_refused(result, component, mode=0o775)
                self.assertEqual(stat.S_IMODE(component.stat().st_mode), 0o775)
                self.assertEqual(os.getxattr(component, attribute), acl)

    def test_shared_primary_group_membership_disables_automatic_repair(self):
        component = self.cache_tree().parent
        component.chmod(0o775)
        # Simulate only the NSS group database: actual filesystem ownership,
        # descriptor identity, mode checks and chmod behavior stay real.
        program = f'''
import grp, sys
original = grp.getgrgid
def shared_group(gid):
    group = original(gid)
    return grp.struct_group((group.gr_name, group.gr_passwd, group.gr_gid,
                             list(group.gr_mem) + ["another-group-member"]))
grp.getgrgid = shared_group
sys.argv = ["acfs-installer-staging", {str(self.home)!r}, "cass"]
exec(compile({self.staging_source()!r}, "security.sh:ACFS_INSTALLER_STAGING_PY", "exec"))
'''
        result = subprocess.run(["/usr/bin/python3", "-I", "-c", program],
                                env=self.env, text=True, capture_output=True, timeout=15)
        self.assert_refused(result, component, mode=0o775)
        self.assertEqual(stat.S_IMODE(component.stat().st_mode), 0o775)

    def test_symlink_in_every_home_or_cache_component_is_refused(self):
        for index, names in enumerate(((), (".cache",), (".cache", "acfs"),
                                       (".cache", "acfs", "installer-tmp"))):
            with self.subTest(component=names):
                home = self.base / f"home-{index}"
                home.mkdir(mode=0o700)
                parent = self.cache_tree(home)
                component = home.joinpath(*names)
                saved = self.base / f"preserved-{index}"
                component.rename(saved)
                component.symlink_to(saved, target_is_directory=True)
                marker = saved / "operator-data"
                marker.write_text("keep\n")
                result = self.prepare(home)
                self.assert_refused(result, component)
                self.assertTrue(component.is_symlink())
                self.assertEqual(marker.read_text(), "keep\n")
                self.assertFalse(any(child.name.startswith("cass.") for child in parent.iterdir()))

    def test_symlink_above_home_is_refused_instead_of_being_resolved(self):
        actual = self.base / "actual-parent"
        actual.mkdir(mode=0o700)
        home = actual / "home"
        home.mkdir(mode=0o700)
        alias = self.base / "alias-parent"
        alias.symlink_to(actual, target_is_directory=True)
        result = self.prepare(alias / "home")
        self.assert_refused(result, alias)
        self.assertFalse((home / ".cache").exists())

    def test_regular_file_and_fifo_components_fail_promptly_and_are_preserved(self):
        for kind in ("regular", "fifo"):
            with self.subTest(component=kind):
                home = self.base / kind
                home.mkdir(mode=0o700)
                component = home / ".cache"
                if kind == "regular":
                    component.write_text("keep\n")
                else:
                    os.mkfifo(component, 0o600)
                result = self.prepare(home)
                self.assert_refused(result, component)
                if kind == "regular":
                    self.assertEqual(component.read_text(), "keep\n")
                else:
                    self.assertTrue(stat.S_ISFIFO(component.lstat().st_mode))

    def test_unreadable_component_reports_its_exact_path_and_permissions(self):
        component = self.home / ".cache"
        component.mkdir(mode=0o700)
        component.chmod(0o000)
        try:
            probe = os.open(component, os.O_RDONLY | os.O_DIRECTORY)
        except PermissionError:
            pass
        else:
            os.close(probe)
            self.skipTest("runtime can bypass directory permission bits")
        result = self.prepare()
        self.assert_refused(result, component, mode=0o000)
        self.assertEqual(stat.S_IMODE(component.stat().st_mode), 0o000)

    def test_target_runner_prefix_is_preserved_and_used_for_creation(self):
        result = self.shell(r'''
staging_runner() {
    [[ "$1" == "literal argument" && "$2" == "" ]] || return 87
    shift 2
    printf 'runner-called\n' > "$TEST_ROOT/runner"
    HOME="$TARGET_HOME" "$@"
}
acfs_prepare_installer_tmpdir "$TARGET_HOME" cass staging_runner "literal argument" ""
''', HOME=str(self.base), TARGET_HOME=str(self.home))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assert_private_path(Path(result.stdout.strip()), self.home)
        self.assertEqual((self.base / "runner").read_text(), "runner-called\n")

    def test_handwritten_install_update_and_doctor_paths_use_the_same_private_contract(self):
        entries = {
            "stack": r'''
source "$REPO_ROOT/scripts/lib/stack.sh"
_stack_run_as_user() { bash -c "$1"; }
_stack_prepare_target_installer_tmpdir cass
''',
            "update": r'''
source "$REPO_ROOT/scripts/lib/update.sh"
update_target_user() { id -un; }
update_target_home() { printf '%s\n' "$HOME"; }
update_run_in_target_context() { shift; "$@"; }
update_prepare_target_installer_tmpdir cass
''',
            "doctor": r'''
source "$REPO_ROOT/scripts/lib/doctor_fix.sh"
doctor_fix_require_security() { :; }
doctor_fix_runtime_home() { printf '%s\n' "$HOME"; }
doctor_fix_run_in_runtime_context() { shift; "$@"; }
doctor_fix_prepare_target_installer_tmpdir cass
''',
        }
        for entry, script in entries.items():
            for mask in ("002", "022"):
                with self.subTest(entry=entry, umask=mask):
                    home = self.base / f"{entry}-{mask}"
                    home.mkdir(mode=0o700)
                    result = self.shell('umask "$TEST_UMASK"\n' + script,
                                        HOME=str(home), TARGET_HOME=str(home), TEST_UMASK=mask)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assert_private_path(Path(result.stdout.strip()), home)

    def test_release_download_sets_private_umask_after_target_account_handoff(self):
        curl = self.base / "fixture-curl"
        curl.write_text(r'''#!/bin/sh
printf '%s\n' "$@" > "$TEST_ROOT/curl-argv"
umask > "$TEST_ROOT/curl-umask"
while [ "$#" -gt 0 ]; do
    if [ "$1" = --output ]; then
        printf 'release fixture\n' > "$2"
        exit 0
    fi
    shift
done
exit 92
''')
        curl.chmod(0o700)
        result = self.shell(r'''
source "$REPO_ROOT/scripts/lib/update.sh"
update_system_binary_path() {
    case "$1" in
        curl) printf '%s\n' "$TEST_ROOT/fixture-curl" ;;
        sh) printf '%s\n' /bin/sh ;;
        timeout) printf '%s\n' /usr/bin/timeout ;;
        *) return 1 ;;
    esac
}
update_run_in_target_context() {
    [[ "$1" == "" ]] || return 93
    shift
    # Model an account-switch policy replacing the parent's mask. The
    # production download command must set its mask inside this boundary.
    (umask 002; "$@")
}
umask 022
update_download_release_file https://fixture.invalid/release "$TEST_ROOT/release" 1048576 || exit $?
[[ "$(umask)" == 0022 ]] || exit 94
''')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((self.base / "release").read_text(), "release fixture\n")
        self.assertEqual(stat.S_IMODE((self.base / "release").stat().st_mode), 0o600)
        self.assertEqual(int((self.base / "curl-umask").read_text().strip(), 8), 0o077)
        argv = (self.base / "curl-argv").read_text().splitlines()
        self.assertEqual(argv[argv.index("--proto") + 1], "=https")
        self.assertEqual(argv[argv.index("--proto-redir") + 1], "=https")
        self.assertEqual(argv[argv.index("--max-filesize") + 1], "1048576")
        self.assertEqual(argv[-1], "https://fixture.invalid/release")

    def racing_prepare(self, *, operation, replacement):
        parent = self.cache_tree()
        component = parent.parent
        if operation == "fchmod":
            component.chmod(0o775)
        victim = self.base / "unrelated-directory"
        victim.mkdir(mode=0o775)
        victim.chmod(0o775)
        sentinel = victim / "operator-data"
        sentinel.write_text("keep\n")
        original = component.stat()
        source = self.staging_source()
        ready_read, ready_write = os.pipe()
        resume_read, resume_write = os.pipe()
        harness = f'''
import os, sys
ready, resume = {ready_write}, {resume_read}
triggered = False
def barrier():
    global triggered
    triggered = True
    os.write(ready, b"ready")
    if os.read(resume, 1) != b"x":
        raise RuntimeError("race harness did not resume")
original_open, original_fchmod = os.open, os.fchmod
def intercepted_open(path, flags, *args, **kwargs):
    fd = original_open(path, flags, *args, **kwargs)
    if {operation!r} == "open" and not triggered:
        info = os.fstat(fd)
        if (info.st_dev, info.st_ino) == {(original.st_dev, original.st_ino)!r}:
            barrier()
    return fd
def intercepted_fchmod(fd, mode):
    if {operation!r} == "fchmod" and not triggered:
        info = os.fstat(fd)
        if (info.st_dev, info.st_ino) == {(original.st_dev, original.st_ino)!r}:
            barrier()
    return original_fchmod(fd, mode)
os.open, os.fchmod = intercepted_open, intercepted_fchmod
sys.argv = ["acfs-installer-staging", {str(self.home)!r}, "cass"]
exec(compile({source!r}, "security.sh:ACFS_INSTALLER_STAGING_PY", "exec"))
'''
        process = subprocess.Popen(
            ["/usr/bin/python3", "-I", "-c", harness], env=self.env,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            pass_fds=(ready_write, resume_read),
        )
        os.close(ready_write)
        os.close(resume_read)
        try:
            ready, _, _ = select.select([ready_read], [], [], 5)
            self.assertTrue(ready, "production helper never reached the race barrier")
            signal = os.read(ready_read, 5)
            if signal != b"ready":
                stdout, stderr = process.communicate(timeout=5)
                self.fail("helper exited before the race barrier: " + stdout + stderr)
            component.rename(self.base / "preserved-open-directory")
            if replacement == "symlink":
                component.symlink_to(victim, target_is_directory=True)
            else:
                component.mkdir(mode=0o755)
            os.write(resume_write, b"x")
            stdout, stderr = process.communicate(timeout=10)
            result = subprocess.CompletedProcess(process.args, process.returncode, stdout, stderr)
            self.assert_refused(result, component)
            self.assertEqual(stat.S_IMODE(victim.stat().st_mode), 0o775)
            self.assertEqual(sentinel.read_text(), "keep\n")
            self.assertEqual(list(victim.iterdir()), [sentinel])
        finally:
            os.close(ready_read)
            os.close(resume_write)
            if process.poll() is None:
                process.kill()
                process.communicate()

    def test_concurrent_symlink_replacement_after_open_is_refused(self):
        self.racing_prepare(operation="open", replacement="symlink")

    def test_concurrent_same_mode_directory_replacement_after_open_is_refused(self):
        self.racing_prepare(operation="open", replacement="directory")

    def test_concurrent_replacement_during_owned_permission_repair_cannot_chmod_target(self):
        self.racing_prepare(operation="fchmod", replacement="symlink")


class ReleaseReceiptTests(IdempotencyFixture):
    def test_no_receipt_does_not_adopt_matching_version_strings(self):
        self.assert_receipt_refused()
        self.assertFalse(self.receipt.exists())

    def test_verified_receipt_matches_across_repeated_processes_without_rewriting(self):
        self.receipt_call("write")
        original = self.receipt.read_bytes()
        before = self.receipt.stat()
        for _ in range(3):
            self.receipt_call("match")
        after = self.receipt.stat()
        self.assertEqual(self.receipt.read_bytes(), original)
        self.assertEqual((after.st_ino, after.st_mtime_ns), (before.st_ino, before.st_mtime_ns))
        self.assertEqual(stat.S_IMODE(after.st_mode), 0o600)
        self.assertEqual(after.st_uid, os.geteuid())
        self.assertEqual(stat.S_IMODE(self.receipt_dir.stat().st_mode), 0o700)

    def test_changed_release_metadata_invalidates_same_version(self):
        self.receipt_call("write")
        changes = {
            "manifest_sha256": "5" * 64,
            "signature_sha256": "6" * 64,
            "installer_sha256": "7" * 64,
            "installer_url": "https://fixture.invalid/new-reviewed/install.sh",
            "archive_sha256": "8" * 64,
            "target": "aarch64-unknown-linux-gnu",
            "release_tag": "v0.3.41",
        }
        for field, value in changes.items():
            with self.subTest(field=field):
                self.assert_receipt_refused(contract=self.contract | {field: value})

    def test_modified_server_is_rejected_despite_identical_reported_version(self):
        self.receipt_call("write")
        with self.server.open("a") as stream:
            stream.write("# modified bytes, same --version response\n")
        self.assertEqual(subprocess.check_output([self.server, "--version"], text=True),
                         "mcp-agent-mail 0.3.40\n")
        self.assert_receipt_refused()

    def test_modified_cli_is_rejected(self):
        self.receipt_call("write")
        with self.cli.open("a") as stream:
            stream.write("# changed launcher\n")
        self.assert_receipt_refused()

    def test_missing_server_or_cli_is_rejected(self):
        self.receipt_call("write")
        for path in (self.server, self.cli):
            with self.subTest(file=path.name):
                saved = path.with_suffix(".missing")
                path.rename(saved)
                try:
                    self.assert_receipt_refused()
                finally:
                    saved.rename(path)

    def test_missing_or_extra_required_inventory_is_rejected(self):
        self.receipt_call("write")
        self.assert_receipt_refused(files=[self.server])
        self.assert_receipt_refused(files=[])
        extra = self.install / "extra-helper"
        extra.write_bytes(self.cli.read_bytes())
        extra.chmod(0o755)
        self.assert_receipt_refused(files=[self.server, self.cli, extra])

    def test_replacement_with_identical_bytes_and_modes_is_current(self):
        self.receipt_call("write")
        replacement = self.install / "replacement"
        replacement.write_bytes(self.server.read_bytes())
        replacement.chmod(0o755)
        replacement.replace(self.server)
        self.receipt_call("match")

    def test_changed_file_permissions_are_rejected(self):
        self.receipt_call("write")
        for mode in (0o644, 0o700, 0o775, 0o777):
            with self.subTest(mode=oct(mode)):
                self.server.chmod(mode)
                try:
                    self.assert_receipt_refused()
                finally:
                    self.server.chmod(0o755)

    def test_group_or_world_writable_installed_files_cannot_be_recorded(self):
        for mode in (0o775, 0o777):
            with self.subTest(mode=oct(mode)):
                self.server.chmod(mode)
                self.assert_receipt_refused(mode="write")
                self.assertFalse(self.receipt.exists())

    def test_writable_install_directory_invalidates_receipt(self):
        self.receipt_call("write")
        self.install.chmod(0o777)
        self.assert_receipt_refused()
        self.assert_receipt_refused(mode="write")

    def test_symlinked_installed_payload_is_not_receipted(self):
        self.receipt_call("write")
        saved = self.install / "server-original"
        self.server.rename(saved)
        self.server.symlink_to(saved)
        self.assert_receipt_refused()
        self.assert_receipt_refused(mode="write")
        self.assertEqual(saved.read_bytes(), b'#!/bin/bash\nprintf "mcp-agent-mail 0.3.40\\n"\n')

    def test_symlinked_install_parent_is_not_receipted(self):
        self.receipt_call("write")
        relocated = self.home / "relocated-install"
        self.install.rename(relocated)
        self.install.symlink_to(relocated, target_is_directory=True)
        self.assert_receipt_refused()
        self.assert_receipt_refused(mode="write")

    def test_invalid_receipt_is_data_never_executed(self):
        self.receipt_call("write")
        marker = self.base / "receipt-executed"
        invalid = (
            "{}", "[]", "null", '{"schema":999}',
            '{"schema":1,"files":[]}',
            f"touch {shlex.quote(str(marker))}\n",
        )
        for text in invalid:
            with self.subTest(receipt=text):
                self.receipt.write_text(text)
                self.assert_receipt_refused()
                self.assertFalse(marker.exists())

    def test_insecure_receipt_permissions_fail_closed(self):
        self.receipt_call("write")
        for mode in (0o666, 0o664):
            with self.subTest(mode=oct(mode)):
                self.receipt.chmod(mode)
                self.assert_receipt_refused()
        self.receipt.chmod(0o600)
        self.receipt_call("match")

    def test_receipt_schema_must_be_integer_and_json_fields_unique(self):
        self.receipt_call("write")
        original = json.loads(self.receipt.read_text())
        for schema in (True, 1.0, 2, "1"):
            with self.subTest(schema=schema):
                self.receipt.write_text(json.dumps(original | {"schema": schema}))
                self.assert_receipt_refused()
        raw = json.dumps(original)
        self.receipt.write_text('{"schema":1,' + raw[1:])
        self.assert_receipt_refused()

    def test_hard_linked_receipt_or_payload_cannot_be_trusted(self):
        self.receipt_call("write")
        os.link(self.receipt, self.base / "linked-receipt")
        self.assert_receipt_refused()
        self.assert_receipt_refused(mode="write")

    def test_hard_linked_payload_cannot_be_recorded(self):
        os.link(self.server, self.base / "linked-server")
        self.assert_receipt_refused(mode="write")
        self.assertFalse(self.receipt.exists())

    def test_noncanonical_duplicate_or_external_inventory_is_rejected(self):
        self.receipt_call("write")
        outside = self.base / "outside-binary"
        outside.write_bytes(self.server.read_bytes())
        outside.chmod(0o755)
        inventories = (
            [self.server, self.server],
            [str(self.install) + "/../mcp_agent_mail/am", self.server],
            [outside, self.cli],
            ["mcp_agent_mail/am", self.server],
        )
        for paths in inventories:
            with self.subTest(paths=paths):
                self.assert_receipt_refused(mode="write", files=paths)
                self.assert_receipt_refused(files=paths)

    def test_symlinked_receipt_never_reads_or_overwrites_target(self):
        self.receipt_call("write")
        victim = self.base / "outside-receipt"
        self.receipt.rename(victim)
        original = victim.read_bytes()
        self.receipt.symlink_to(victim)
        self.assert_receipt_refused()
        self.assert_receipt_refused(mode="write")
        self.assertEqual(victim.read_bytes(), original)
        self.assertTrue(self.receipt.is_symlink())

    def test_symlinked_state_parent_never_writes_outside_home(self):
        local = self.home / ".local"
        local.mkdir(mode=0o755)
        outside = self.base / "outside-state"
        outside.mkdir(mode=0o700)
        (local / "state").symlink_to(outside, target_is_directory=True)
        self.assert_receipt_refused(mode="write")
        self.assertEqual(list(outside.iterdir()), [])

    def test_writable_receipt_directory_rejects_existing_receipt(self):
        self.receipt_call("write")
        self.receipt_dir.chmod(0o777)
        self.assert_receipt_refused()
        self.assert_receipt_refused(mode="write")

    def test_tool_name_cannot_escape_receipt_directory(self):
        for tool in ("", ".", "..", "../victim", "a/b", "a\nb", "/tmp/victim"):
            with self.subTest(tool=tool):
                self.assert_receipt_refused(mode="write", tool=tool)
        self.assertFalse(self.receipt.exists())

    def test_invalidation_disables_reuse_until_new_successful_write(self):
        self.receipt_call("write")
        self.receipt_call("invalidate")
        self.assert_receipt_refused()
        self.receipt_call("write")
        self.receipt_call("match")

    def test_failed_write_cannot_certify_missing_files(self):
        self.server.rename(self.install / "server-not-installed")
        self.assert_receipt_refused(mode="write")
        self.assertFalse(self.receipt.exists())

    def test_empty_or_invalid_contract_cannot_create_receipt(self):
        for contract in ({}, [], None, "not a release", 17):
            with self.subTest(contract=contract):
                # Pass JSON literally so None can mean JSON null here.
                command = shlex.join(["update_release_receipt", "write-verified", "mcp_agent_mail",
                                      json.dumps(contract),
                                      json.dumps(self.fixture_inventory([self.server, self.cli])),
                                      str(self.server), str(self.cli)])
                result = self.shell(command, code=None)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(self.receipt.exists())


class VerifiedReleaseReceiptTests(IdempotencyFixture):
    """Receipt publication must compare against independent release evidence."""

    def expected_inventory(self):
        return [{"path": str(path), "mode": 0o755,
                 "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
                for path in (self.server, self.cli)]

    def write_verified(self, expected, *, files=None, code=0):
        files = [self.server, self.cli] if files is None else files
        command = shlex.join([
            "update_release_receipt", "write-verified", "mcp_agent_mail",
            json.dumps(self.contract), json.dumps(expected),
            *(str(path) for path in files),
        ])
        return self.shell(command, code=code)

    def test_archive_bound_inventory_can_be_published_and_reused(self):
        expected = self.expected_inventory()
        self.write_verified(expected)
        self.receipt_call("match")
        self.assertEqual(json.loads(self.receipt.read_text())["files"], expected)

    def test_unchecked_write_mode_is_not_an_available_receipt_api(self):
        command = shlex.join(["update_release_receipt", "write", "mcp_agent_mail",
                              json.dumps(self.contract), str(self.server), str(self.cli)])
        result = self.shell(command, code=None)
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(self.receipt.exists())

    def test_check_verified_requires_no_prior_receipt_and_does_not_publish_one(self):
        expected = self.expected_inventory()
        command = shlex.join([
            "update_release_receipt", "check-verified", "mcp_agent_mail",
            json.dumps(self.contract), json.dumps(expected), str(self.server), str(self.cli),
        ])
        self.shell(command)
        self.assertFalse(self.receipt_dir.exists())
        with self.cli.open("a") as stream:
            stream.write("# changed before service reconciliation\n")
        result = self.shell(command, code=None)
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(self.receipt_dir.exists())

    def test_same_version_replacement_after_evidence_capture_cannot_be_blessed(self):
        expected = self.expected_inventory()
        with self.cli.open("a") as stream:
            stream.write("# independently built binary with identical version output\n")
        result = self.write_verified(expected, code=None)
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(self.receipt.exists())

    def test_verified_inventory_requires_exact_digest_and_mode_for_every_path(self):
        expected = self.expected_inventory()
        variants = (
            [expected[0] | {"sha256": "f" * 64}, expected[1]],
            [expected[0] | {"mode": 0o700}, expected[1]],
            [expected[0]],
            [expected[0], expected[0]],
            [expected[0], expected[1], expected[1]],
            [expected[0] | {"path": str(self.install / "other")}, expected[1]],
        )
        for inventory in variants:
            with self.subTest(inventory=inventory):
                result = self.write_verified(inventory, code=None)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertFalse(self.receipt.exists())

    def test_invalid_expected_inventory_never_falls_back_to_observed_bytes(self):
        expected = self.expected_inventory()
        invalid = (
            None, {}, [], "not an inventory", [None],
            [expected[0] | {"mode": True}, expected[1]],
            [expected[0] | {"mode": "755"}, expected[1]],
            [expected[0] | {"sha256": "invalid"}, expected[1]],
        )
        for inventory in invalid:
            with self.subTest(inventory=inventory):
                result = self.write_verified(inventory, code=None)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertFalse(self.receipt.exists())

    def test_failed_verified_write_does_not_replace_existing_receipt(self):
        expected = self.expected_inventory()
        self.write_verified(expected)
        previous = self.receipt.read_bytes()
        with self.server.open("a") as stream:
            stream.write("# changed after verified release inventory was calculated\n")
        result = self.write_verified(expected, code=None)
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.receipt.read_bytes(), previous)
        self.assert_receipt_refused()


class AgentMailLockTests(IdempotencyFixture):
    """Coordinate with upstream's native lock without mocks or real services."""

    def setUp(self):
        super().setUp()
        self.lock = self.install / f".mcp-agent-mail-install.lock.{os.geteuid()}.d"
        self.env["TEST_LOCK_AUTHORITY"] = str(self.lock)

    def test_acquisition_blocks_independent_flock_until_confirmed_release(self):
        self.shell(r'''
update_agent_mail_lock_acquire "$TEST_HOME" || exit 90
update_agent_mail_lock_check || exit 91
exec 7< "$TEST_LOCK_AUTHORITY"
if flock -n -x 7; then exit 92; fi
exec 7<&-
update_agent_mail_lock_release || exit 93
flock -n -x "$TEST_LOCK_AUTHORITY" /bin/true || exit 94
[[ -z "${UPDATE_AGENT_MAIL_LOCK_PID:-}" && -z "${UPDATE_AGENT_MAIL_LOCK_READ_FD:-}" \
   && -z "${UPDATE_AGENT_MAIL_LOCK_WRITE_FD:-}" && -z "${UPDATE_AGENT_MAIL_LOCK_HOME:-}" ]] || exit 95
''')
        self.assertEqual(stat.S_IMODE(self.lock.stat().st_mode), 0o700)

    def test_competing_upstream_flock_returns_busy_without_stealing_authority(self):
        self.lock.mkdir(mode=0o700)
        identity = self.lock.stat().st_ino
        fd = os.open(self.lock, os.O_RDONLY | os.O_DIRECTORY)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            self.shell('update_agent_mail_lock_acquire "$TEST_HOME"', code=75)
        finally:
            fcntl.flock(fd, fcntl.LOCK_UN)
            os.close(fd)
        self.assertEqual(self.lock.stat().st_ino, identity)
        self.assertEqual(stat.S_IMODE(self.lock.stat().st_mode), 0o700)

    def test_missing_destination_is_distinct_from_current_or_unsafe_installation(self):
        self.install.rename(self.home / "preserved-installation")
        self.shell('update_agent_mail_lock_acquire "$TEST_HOME"', code=3)
        self.assertFalse(self.install.exists())
        self.assertFalse(self.receipt.exists())

    def test_nonprivate_symlinked_or_non_directory_authority_is_refused(self):
        target = self.install / "outside-authority"
        target.mkdir(mode=0o700)
        for kind in ("nonprivate", "writable", "symlink", "regular", "fifo"):
            with self.subTest(authority=kind):
                if kind in ("nonprivate", "writable"):
                    self.lock.mkdir(mode=0o700)
                    self.lock.chmod(0o755 if kind == "nonprivate" else 0o777)
                elif kind == "symlink":
                    self.lock.symlink_to(target, target_is_directory=True)
                elif kind == "regular":
                    self.lock.write_text("not a lock directory\n")
                else:
                    os.mkfifo(self.lock, 0o600)
                self.shell('update_agent_mail_lock_acquire "$TEST_HOME"', code=1)
                self.lock.rename(self.install / ("preserved-" + kind))
        self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o700)
        self.assertEqual(list(target.iterdir()), [])

    def test_pending_regular_and_dangling_transaction_markers_are_reported_under_lock(self):
        self.shell(r'''
update_agent_mail_lock_acquire "$TEST_HOME" || exit 90
transaction="$TEST_HOME/mcp_agent_mail/.mcp-agent-mail-install-transaction.active"
printf 'pending\n' > "$transaction"
status=0
update_agent_mail_lock_check || status=$?
[[ "$status" == 2 ]] || exit 91
mv "$transaction" "$TEST_ROOT/preserved-transaction"
update_agent_mail_lock_check || exit 92
ln -s "$TEST_ROOT/missing-transaction" "$transaction"
status=0
update_agent_mail_lock_check || status=$?
[[ "$status" == 2 ]] || exit 93
update_agent_mail_lock_release || exit 94
''')

    def test_replaced_lock_inode_is_rejected_and_old_inode_is_unlocked(self):
        self.shell(r'''
update_agent_mail_lock_acquire "$TEST_HOME" || exit 90
mv "$TEST_LOCK_AUTHORITY" "$TEST_ROOT/preserved-held-authority"
mkdir -m 700 "$TEST_LOCK_AUTHORITY"
status=0
update_agent_mail_lock_check || status=$?
[[ "$status" == 1 ]] || exit 91
update_agent_mail_lock_release || true
flock -n -x "$TEST_ROOT/preserved-held-authority" /bin/true || exit 92
[[ -z "${UPDATE_AGENT_MAIL_LOCK_PID:-}" ]] || exit 93
''')

    def test_replaced_destination_is_rejected_without_locking_new_destination(self):
        self.shell(r'''
update_agent_mail_lock_acquire "$TEST_HOME" || exit 90
mv "$TEST_HOME/mcp_agent_mail" "$TEST_HOME/preserved-held-installation"
mkdir -m 755 "$TEST_HOME/mcp_agent_mail"
status=0
update_agent_mail_lock_check || status=$?
[[ "$status" == 1 ]] || exit 91
update_agent_mail_lock_release || true
[[ ! -e "$TEST_LOCK_AUTHORITY" ]] || exit 92
''')

    def test_parent_exit_unlocks_even_while_a_spawned_child_remains_alive(self):
        release = self.base / "background-child-release"
        os.mkfifo(release, 0o600)
        fd = None
        try:
            self.shell(r'''
update_agent_mail_lock_acquire "$TEST_HOME" || exit 90
/bin/bash --noprofile --norc -c 'read -r < "$1"' acfs-lock-child "$TEST_CHILD_RELEASE" \
    >/dev/null 2>&1 &
printf '%s\n' "$!" > "$TEST_ROOT/background-child-pid"
# Deliberately exit without calling release. Only caller EOF can unlock.
''', TEST_CHILD_RELEASE=str(release))
            child_pid = int((self.base / "background-child-pid").read_text())
            os.kill(child_pid, 0)
            fd = os.open(self.lock, os.O_RDONLY | os.O_DIRECTORY)
            deadline = time.monotonic() + 3
            acquired = False
            while time.monotonic() < deadline:
                try:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    acquired = True
                    break
                except BlockingIOError:
                    time.sleep(0.02)
            self.assertTrue(acquired, "a background child retained the installer lock after updater exit")
            os.kill(child_pid, 0)
        finally:
            if fd is not None:
                os.close(fd)
            # The intentionally long-lived fixture exits only after the test
            # releases it. No timing assumption determines whether it is alive.
            writer = os.open(release, os.O_RDWR | os.O_NONBLOCK)
            try:
                os.write(writer, b"release\n")
            finally:
                os.close(writer)


class AgentMailUpdaterTests(IdempotencyFixture):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        if not Path("/usr/bin/jq").is_file():
            raise unittest.SkipTest("requires jq, as does the release-contract resolver")

    def setUp(self):
        super().setUp()
        self.release = self.base / "release"
        self.release.mkdir()
        (self.base / "private-tmp").mkdir(mode=0o700)
        self.installer = self.base / "installer.sh"
        self.installer.write_text(FIXTURE_INSTALLER)
        self.installer.chmod(0o700)
        self.archive = self.base / "release.tar.xz"
        self.write_release("0.3.40")
        (self.base / "running-image").write_bytes(self.server.read_bytes())
        (self.base / "healthy").touch()

    def write_release(self, version):
        self.release_tag = "v" + version
        for name in ("am", "mcp-agent-mail"):
            path = self.release / name
            path.write_text(f'#!/bin/bash\nprintf "{name} {version}\\n"\n')
            path.chmod(0o755)
        self.artifact_url = ("https://github.com/Dicklesworthstone/mcp_agent_mail_rust/releases/download/" + self.release_tag
                             + "/mcp-agent-mail-x86_64-unknown-linux-musl.tar.xz")
        # The resolver stub supplies an authenticated contract. The updater
        # still verifies these actual archive bytes and their member inventory.
        self.write_archive()
        self.archive_sha = hashlib.sha256(self.archive.read_bytes()).hexdigest()
        self.manifest = self.base / "SHA256SUMS"
        self.signature = self.base / "SHA256SUMS.minisig"
        self.manifest.write_text(f"{self.archive_sha}  {self.artifact_url.rsplit('/', 1)[-1]}\n")
        # This is not a cryptographic acceptance test: release resolution is
        # stubbed above. Exact metadata transport/hash binding remains real.
        self.signature.write_text(f"fixture signature bound to {self.release_tag}\n")
        self.release_contract = {
            "adapter": "agent-mail-minisign-v2",
            "installer": {},
            "release": {"tag": self.release_tag, "artifact": self.artifact_url,
                        "sha256": self.archive_sha,
                        "manifest": hashlib.sha256(self.manifest.read_bytes()).hexdigest(),
                        "signature": hashlib.sha256(self.signature.read_bytes()).hexdigest(),
                        "key": "fixture-only-key"},
            "platform": "Linux/x86_64",
            "options": ["--yes", "--no-service", "--force", "--offline", "AM_INSTALL_SKIP_MCP_SETUP=1", "AM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1"],
        }
        self.save_release_contract()

    def write_archive(self, members=None):
        if members is None:
            members = []
            for name in ("am", "mcp-agent-mail"):
                payload = (self.release / name).read_bytes()
                member = tarfile.TarInfo(name)
                member.mode = 0o755
                member.size = len(payload)
                members.append((member, payload))
        with tarfile.open(self.archive, "w:xz") as archive:
            for member, payload in members:
                archive.addfile(member, io.BytesIO(payload) if member.isfile() else None)

    @property
    def lock_authority(self):
        return self.install / f".mcp-agent-mail-install.lock.{os.geteuid()}.d"

    @contextmanager
    def hold_upstream_lock(self):
        """Use the same inode and native flock as the reviewed installer."""
        fd = os.open(self.lock_authority, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            yield
        finally:
            fcntl.flock(fd, fcntl.LOCK_UN)
            os.close(fd)

    def save_release_contract(self):
        (self.base / "release-contract.json").write_text(json.dumps(self.release_contract))

    def bind_archive_to_fixture_contract(self):
        self.archive_sha = hashlib.sha256(self.archive.read_bytes()).hexdigest()
        self.manifest.write_text(f"{self.archive_sha}  {self.artifact_url.rsplit('/', 1)[-1]}\n")
        self.release_contract["release"]["sha256"] = self.archive_sha
        self.release_contract["release"]["manifest"] = hashlib.sha256(
            self.manifest.read_bytes()
        ).hexdigest()
        self.save_release_contract()

    def agent_mail(self, *, before="", **env):
        pin = hashlib.sha256(self.installer.read_bytes()).hexdigest()
        fixture_env = {
            "TEST_PIN": pin, "TEST_ACTUAL_PIN": pin,
            "TEST_RELEASE_TAG": self.release_tag,
            "TEST_ARTIFACT_URL": self.artifact_url,
            "TEST_ARCHIVE_SHA": self.archive_sha,
        } | env
        body = AGENT_MAIL_FIXTURE + before + r'''
update_agent_mail "${TEST_MINISIGN_READY:-true}"
printf 'COUNTS=%s,%s,%s,%s\n' "$SUCCESS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT" "$HELD_COUNT"
'''
        return self.shell(body, **fixture_env)

    def events(self):
        path = self.base / "events"
        return path.read_text().splitlines() if path.exists() else []

    def assert_umask_staging_cycle(self, mask):
        before = f"umask {mask}\n" + r'''
trap 'umask > "$TEST_ROOT/final-umask"' EXIT
'''
        first = self.agent_mail(before=before)
        self.assertIn("COUNTS=1,0,0,0", first.stdout, first.stdout + first.stderr)
        arguments = (self.base / "installer-arguments").read_text().splitlines()
        artifact = arguments[arguments.index("--artifact-url") + 1]
        archive = Path(unquote(urlsplit(artifact).path))
        for component in (self.home / ".cache", self.home / ".cache/acfs",
                          self.home / ".cache/acfs/installer-tmp", archive.parent):
            self.assertEqual(stat.S_IMODE(component.stat().st_mode), 0o700, component)
            self.assertEqual(component.stat().st_uid, os.geteuid(), component)
        for evidence in (archive, archive.parent / "SHA256SUMS",
                         archive.parent / "SHA256SUMS.minisig"):
            # The transport stub is an ordinary shell cat. This therefore
            # exercises the production staging scope's restrictive umask.
            self.assertEqual(stat.S_IMODE(evidence.stat().st_mode), 0o600, evidence)
        self.assertEqual(int((self.base / "final-umask").read_text().strip(), 8), int(mask, 8))
        for _ in range(2):
            repeated = self.agent_mail(before=before)
            self.assertIn("COUNTS=0,1,0,0", repeated.stdout, repeated.stdout + repeated.stderr)
            self.assertEqual(int((self.base / "final-umask").read_text().strip(), 8), int(mask, 8))
        self.assertEqual(self.events().count("archive-download"), 1)
        self.assertEqual(self.events().count("install"), 1)

    def test_authenticated_staging_and_repeated_updates_work_under_umask_002(self):
        self.assert_umask_staging_cycle("002")

    def test_authenticated_staging_and_repeated_updates_work_under_umask_022(self):
        self.assert_umask_staging_cycle("022")

    def test_authenticated_staging_repairs_owned_0775_acfs_directories(self):
        cache = self.home / ".cache"
        cache.mkdir(mode=0o755)
        acfs = cache / "acfs"
        parent = acfs / "installer-tmp"
        acfs.mkdir(mode=0o775)
        parent.mkdir(mode=0o775)
        for directory in (acfs, parent):
            directory.chmod(0o775)
        sentinel = parent / "other-update-data"
        sentinel.write_text("keep\n")
        result = self.agent_mail(before="umask 002\n")
        self.assertIn("COUNTS=1,0,0,0", result.stdout, result.stdout + result.stderr)
        for directory in (acfs, parent):
            self.assertEqual(stat.S_IMODE(directory.stat().st_mode), 0o755)
            self.assertIn(str(directory), result.stderr)
        self.assertEqual(sentinel.read_text(), "keep\n")
        repeated = self.agent_mail(before="umask 002\n")
        self.assertIn("COUNTS=0,1,0,0", repeated.stdout, repeated.stdout + repeated.stderr)
        self.assertEqual(self.events().count("archive-download"), 1)

    def test_unsafe_shared_cache_reports_exact_component_before_release_download(self):
        cache = self.home / ".cache"
        cache.mkdir(mode=0o775)
        cache.chmod(0o775)
        result = self.agent_mail(before="umask 002\n")
        self.assertIn("COUNTS=0,0,1,0", result.stdout, result.stdout + result.stderr)
        self.assertIn(str(cache), result.stderr)
        self.assertIn("0775", result.stderr)
        self.assertIn(str(os.geteuid()), result.stderr)
        self.assertRegex(result.stderr.lower(), r"inspect|repair|recover|chmod")
        self.assertEqual(stat.S_IMODE(cache.stat().st_mode), 0o775)
        self.assertFalse((cache / "acfs").exists())
        for event in ("archive-download", "manifest-download", "signature-download", "install"):
            self.assertNotIn(event, self.events())
        self.assertFalse(self.receipt.exists())

    def test_repeated_identical_updates_download_and_install_only_once(self):
        self.assertFalse(self.receipt.exists())
        first = self.agent_mail()
        self.assertIn("COUNTS=1,0,0,0", first.stdout)
        for _ in range(3):
            result = self.agent_mail()
            self.assertIn("COUNTS=0,1,0,0", result.stdout)
        events = self.events()
        self.assertEqual(events.count("resolve-release"), 4)
        self.assertEqual(events.count("installer-download"), 1)
        self.assertEqual(events.count("archive-download"), 1)
        self.assertEqual(events.count("install"), 1)
        self.assertEqual(events.count("reconcile-service"), 4)
        self.assertEqual(events.count("check-health"), 4)
        self.assertNotIn("restart-service", events)

    def test_first_install_is_bound_to_exact_resolved_release_and_artifact(self):
        self.agent_mail()
        arguments = (self.base / "installer-arguments").read_text().splitlines()
        artifact = arguments[arguments.index("--artifact-url") + 1]
        self.assertEqual(urlsplit(artifact).scheme, "file")
        self.assertEqual(Path(unquote(urlsplit(artifact).path)).name,
                         self.artifact_url.rsplit("/", 1)[-1])
        self.assertEqual(arguments, ["--dest", str(self.install), "--yes", "--no-service", "--force",
                                     "--version", self.release_tag,
                                     "--artifact-url", artifact,
                                     "--checksum", self.archive_sha, "--offline"])
        self.assertTrue(self.receipt.is_file())

    def test_changed_signed_manifest_reinstalls_same_reported_version(self):
        self.agent_mail()
        # The authenticated manifest changes while the selected artifact stays
        # identical. Its newly staged bytes must agree with the new contract.
        self.manifest.write_bytes(self.manifest.read_bytes() + b"\n")
        self.release_contract["release"]["manifest"] = hashlib.sha256(
            self.manifest.read_bytes()
        ).hexdigest()
        self.save_release_contract()
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("installer-download"), 2)
        self.assertEqual(self.events().count("install"), 2)
        self.assertNotIn("restart-service", self.events())

    def test_changed_installer_pin_reinstalls_before_reuse(self):
        self.agent_mail()
        with self.installer.open("a") as stream:
            stream.write("# newly reviewed installer bytes\n")
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 2)

    def test_old_receipt_without_archive_member_proof_cannot_authorize_no_op(self):
        self.agent_mail()
        previous = json.loads(self.receipt.read_text())
        previous["contract"]["adapter"] = "agent-mail-minisign-v1"
        self.receipt.write_text(json.dumps(previous))
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 2)
        self.assertEqual(self.events().count("archive-download"), 2)
        current = json.loads(self.receipt.read_text())
        self.assertEqual(current["contract"]["adapter"], "agent-mail-minisign-v2")

    def test_changed_pin_during_verification_does_not_mint_old_contract_receipt(self):
        self.agent_mail()
        old_pin = hashlib.sha256(self.installer.read_bytes()).hexdigest()
        with self.installer.open("a") as stream:
            stream.write("# approved pin refreshed during verification\n")
        self.agent_mail(TEST_FORCE="true", TEST_PIN=old_pin, TEST_REFRESH_PIN="true")
        receipt = json.loads(self.receipt.read_text())
        self.assertTrue(receipt.get("invalidated"), receipt)
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 3)

    def test_changed_server_is_repaired_before_any_untrusted_version_probe(self):
        self.agent_mail()
        marker = self.base / "untrusted-server-executed"
        self.server.write_text('#!/bin/bash\ntouch ' + shlex.quote(str(marker))
                               + '\nprintf "mcp-agent-mail 0.3.40\\n"\n')
        self.agent_mail()
        self.assertEqual(self.server.read_bytes(), (self.release / "mcp-agent-mail").read_bytes())
        self.assertFalse(marker.exists())
        self.assertEqual(self.events().count("install"), 2)
        self.assertNotIn("restart-service", self.events())

    def test_changed_cli_is_repaired_before_any_untrusted_version_probe(self):
        self.agent_mail()
        marker = self.base / "untrusted-cli-executed"
        self.cli.write_text('#!/bin/bash\ntouch ' + shlex.quote(str(marker))
                            + '\nprintf "am 0.3.40\\n"\n')
        self.agent_mail()
        self.assertEqual(self.cli.read_bytes(), (self.release / "am").read_bytes())
        self.assertFalse(marker.exists())
        self.assertEqual(self.events().count("install"), 2)

    def test_missing_server_and_cli_each_trigger_repair(self):
        self.agent_mail()
        for path in (self.server, self.cli):
            with self.subTest(file=path.name):
                path.rename(path.with_suffix(".missing"))
                self.agent_mail()
                self.assertEqual(path.read_bytes(), (self.release / path.name).read_bytes())
        self.assertEqual(self.events().count("install"), 3)
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 3)

    def test_force_reinstalls_but_does_not_restart_identical_healthy_service(self):
        self.agent_mail()
        result = self.agent_mail(TEST_FORCE="true")
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertEqual(self.events().count("install"), 2)
        self.assertNotIn("restart-service", self.events())
        self.assertIn("--force", (self.base / "installer-arguments").read_text().splitlines())

    def test_real_operator_hold_blocks_release_download_install_and_service_even_with_force(self):
        self.agent_mail()
        before = self.events()
        (self.base / "holds.yaml").write_text(
            'holds:\n  mcp_agent_mail:\n    held_version: "0.3.40"\n'
            '    owner: "operator"\n    reason: "reservation repair in progress"\n'
            '    expiry: ""\n'
        )
        result = self.agent_mail(TEST_FORCE="true")
        self.assertIn("COUNTS=0,1,0,1", result.stdout)
        self.assertEqual(self.events(), before)
        self.assertIn("reservation repair in progress", (self.base / "update.log").read_text())

    def test_failed_first_install_does_not_create_reusable_receipt(self):
        result = self.agent_mail(TEST_INSTALLER_FAIL="after")
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertFalse(self.receipt.exists())
        self.assertNotIn("reconcile-service", self.events())
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 2)

    def test_failed_reinstall_invalidates_previous_receipt_even_when_bytes_still_match(self):
        self.agent_mail()
        result = self.agent_mail(TEST_FORCE="true", TEST_INSTALLER_FAIL="before")
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        receipt = json.loads(self.receipt.read_text())
        self.assertTrue(receipt.get("invalidated"), receipt)
        self.assertEqual(self.events().count("reconcile-service"), 1)
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 3)

    def test_post_installer_same_version_replacement_is_not_receipted_or_executed(self):
        result = self.agent_mail(before=r'''
update_run_logged_passthrough() {
    local status=0
    "$@" || status=$?
    if [[ "$status" == 0 ]]; then
        for payload in am mcp-agent-mail; do
            printf '\n# independently built same-version replacement\ntouch "$TEST_ROOT/untrusted-payload-executed"\n' \
                >> "$TEST_HOME/mcp_agent_mail/$payload"
        done
    fi
    return "$status"
}
''')
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertFalse(self.receipt.exists())
        self.assertFalse((self.base / "untrusted-payload-executed").exists())
        self.assertNotIn("repair-alias", self.events())
        self.assertNotIn("reconcile-service", self.events())
        self.assertNotIn("check-health", self.events())
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 2)
        self.assertEqual(self.events().count("reconcile-service"), 2)
        self.assertEqual(self.server.read_bytes(), (self.release / "mcp-agent-mail").read_bytes())

    def test_upstream_directory_lock_blocks_no_op_and_service_actions(self):
        self.agent_mail()
        previous_events = self.events()
        previous_receipt = self.receipt.read_bytes()
        with self.hold_upstream_lock():
            result = self.agent_mail()
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        during = self.events()[len(previous_events):]
        for event in ("installer-download", "archive-download", "install", "repair-alias",
                      "reconcile-service", "check-health"):
            self.assertNotIn(event, during)
        self.assertEqual(self.receipt.read_bytes(), previous_receipt)
        recovered = self.agent_mail()
        self.assertIn("COUNTS=0,1,0,0", recovered.stdout)
        self.assertEqual(self.events().count("install"), 1)

    def test_reconciliation_and_health_checks_hold_the_real_upstream_lock(self):
        hook = r'''
assert_destination_lock_held() {
    local lock="$TEST_HOME/mcp_agent_mail/.mcp-agent-mail-install.lock.$(id -u).d"
    exec 7< "$lock" || return 1
    if flock -n -x 7; then
        printf 'unlocked-service-action\n' >> "$TEST_ROOT/events"
        exec 7<&-
        return 1
    fi
    exec 7<&-
}
_stack_configure_agent_mail_service() {
    assert_destination_lock_held || return 1
    printf 'reconcile-service\n' >> "$TEST_ROOT/events"
}
_stack_wait_for_agent_mail_health() {
    assert_destination_lock_held || return 1
    printf 'check-health\n' >> "$TEST_ROOT/events"
}
'''
        first = self.agent_mail(before=hook)
        second = self.agent_mail(before=hook)
        self.assertIn("COUNTS=1,0,0,0", first.stdout)
        self.assertIn("COUNTS=0,1,0,0", second.stdout)
        self.assertEqual(self.events().count("reconcile-service"), 2)
        self.assertEqual(self.events().count("check-health"), 2)
        self.assertNotIn("unlocked-service-action", self.events())

    def test_writable_or_symlinked_lock_authority_stops_before_service(self):
        self.agent_mail()
        previous_events = self.events()
        self.lock_authority.chmod(0o755)
        bad_mode = self.agent_mail()
        self.assertIn("COUNTS=0,0,1,0", bad_mode.stdout)
        preserved = self.install / "preserved-lock-authority"
        self.lock_authority.rename(preserved)
        self.lock_authority.symlink_to(preserved, target_is_directory=True)
        bad_link = self.agent_mail()
        self.assertIn("COUNTS=0,0,1,0", bad_link.stdout)
        during = self.events()[len(previous_events):]
        for event in ("installer-download", "archive-download", "install", "repair-alias",
                      "reconcile-service", "check-health"):
            self.assertNotIn(event, during)
        self.assertEqual(stat.S_IMODE(preserved.stat().st_mode), 0o755)
        self.assertTrue(self.lock_authority.is_symlink())

    def test_missing_kernel_lock_capability_cannot_turn_receipt_into_no_op(self):
        self.agent_mail()
        previous_events = self.events()
        result = self.agent_mail(before=r'''
eval "$(declare -f update_system_binary_path | sed '1s/update_system_binary_path/fixture_system_binary_path/')"
update_system_binary_path() {
    case "$1" in flock|python3) return 1 ;; esac
    fixture_system_binary_path "$@"
}
''')
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        for event in ("install", "repair-alias", "reconcile-service", "check-health"):
            self.assertNotIn(event, self.events()[len(previous_events):])

    def test_transaction_appearing_after_installer_exit_blocks_receipt_and_service(self):
        result = self.agent_mail(before=r'''
update_run_logged_passthrough() {
    local status=0
    "$@" || status=$?
    if [[ "$status" == 0 ]]; then
        printf 'competing installation started a transaction\n' \
            > "$TEST_HOME/mcp_agent_mail/.mcp-agent-mail-install-transaction.active"
    fi
    return "$status"
}
''')
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertFalse(self.receipt.exists())
        self.assertNotIn("repair-alias", self.events())
        self.assertNotIn("reconcile-service", self.events())
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 2)
        self.assertTrue((self.install / "fixture-recovered-transaction").is_file())

    def test_transaction_appearing_after_receipt_match_is_rechecked_before_service(self):
        self.agent_mail()
        before = self.events()
        result = self.agent_mail(before=r'''
eval "$(declare -f update_release_receipt | sed '1s/update_release_receipt/fixture_release_receipt/')"
update_release_receipt() {
    local status=0
    fixture_release_receipt "$@" || status=$?
    if [[ "$1" == match && "$status" == 0 ]]; then
        printf 'transaction appeared before reconciliation\n' \
            > "$TEST_HOME/mcp_agent_mail/.mcp-agent-mail-install-transaction.active"
    fi
    return "$status"
}
''')
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        for event in ("install", "repair-alias", "reconcile-service", "check-health"):
            self.assertNotIn(event, self.events()[len(before):])
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 2)
        self.assertTrue((self.install / "fixture-recovered-transaction").is_file())

    def test_archive_bytes_must_match_authenticated_release_checksum(self):
        self.archive.write_bytes(b"untrusted archive with a forged same-version payload\n")
        result = self.agent_mail()
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertNotIn("install", self.events())
        self.assertNotIn("reconcile-service", self.events())
        self.assertFalse(self.receipt.exists())

    def test_staged_archive_url_must_match_the_authenticated_release_contract(self):
        self.release_contract["release"]["artifact"] = self.artifact_url.replace(
            "/v0.3.40/", "/v0.3.39/"
        )
        self.save_release_contract()
        result = self.agent_mail()
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertNotIn("install", self.events())
        self.assertNotIn("reconcile-service", self.events())
        self.assertFalse(self.receipt.exists())

    def test_staged_manifest_and_signature_must_match_resolved_authentic_metadata(self):
        for path in (self.manifest, self.signature):
            with self.subTest(file=path.name):
                original = path.read_bytes()
                path.write_bytes(original + b"replacement between discovery and staging\n")
                try:
                    result = self.agent_mail()
                    self.assertIn("COUNTS=0,0,1,0", result.stdout)
                    self.assertNotIn("install", self.events())
                    self.assertNotIn("reconcile-service", self.events())
                    self.assertFalse(self.receipt.exists())
                finally:
                    path.write_bytes(original)

    def test_archive_and_metadata_transport_failure_cannot_bless_installed_files(self):
        for kind in ("archive", "manifest", "signature"):
            with self.subTest(file=kind):
                result = self.agent_mail(TEST_RELEASE_FILE_UNAVAILABLE=kind)
                self.assertIn("COUNTS=0,0,1,0", result.stdout)
                self.assertNotIn("install", self.events())
                self.assertNotIn("reconcile-service", self.events())
                self.assertFalse(self.receipt.exists())

    def test_installed_payload_must_match_archive_members_not_only_version(self):
        members = []
        for name in ("am", "mcp-agent-mail"):
            payload = (self.release / name).read_bytes() + b"# different legitimate archive build\n"
            member = tarfile.TarInfo(name)
            member.mode = 0o755
            member.size = len(payload)
            members.append((member, payload))
        self.write_archive(members)
        self.bind_archive_to_fixture_contract()
        # The inert installer deliberately publishes the different release/
        # bytes. Matching versions and successful exit cannot authorize them.
        result = self.agent_mail()
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertEqual(self.events().count("install"), 1)
        self.assertNotIn("repair-alias", self.events())
        self.assertNotIn("reconcile-service", self.events())
        self.assertFalse(self.receipt.exists())

    def test_ambiguous_missing_or_unsafe_archive_members_are_rejected(self):
        payloads = {name: (self.release / name).read_bytes() for name in ("am", "mcp-agent-mail")}

        def member(name, payload=b"", kind=tarfile.REGTYPE, target=""):
            info = tarfile.TarInfo(name)
            info.mode = 0o755
            info.type = kind
            info.linkname = target
            info.size = len(payload) if kind == tarfile.REGTYPE else 0
            return info, payload

        normal = [member(name, payload) for name, payload in payloads.items()]
        variants = {
            "duplicate": normal + [member("am", payloads["am"])],
            "alias_duplicate": normal + [member("./am", payloads["am"])],
            "missing_server": [normal[0]],
            "traversal": normal + [member("../unexpected", b"outside installation\n")],
            "symlink": [member("am", kind=tarfile.SYMTYPE, target="mcp-agent-mail"), normal[1]],
            "hardlink": [member("am", kind=tarfile.LNKTYPE, target="mcp-agent-mail"), normal[1]],
        }
        for kind, entries in variants.items():
            with self.subTest(archive=kind):
                self.write_archive(entries)
                self.bind_archive_to_fixture_contract()
                result = self.agent_mail()
                self.assertIn("COUNTS=0,0,1,0", result.stdout)
                self.assertNotIn("install", self.events())
                self.assertNotIn("reconcile-service", self.events())
                self.assertFalse(self.receipt.exists())

    def test_pending_transaction_is_recovered_before_no_op_is_allowed(self):
        self.agent_mail()
        transaction = self.install / ".mcp-agent-mail-install-transaction.active"
        transaction.write_text("interrupted verified installation\n")
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 2)
        self.assertTrue((self.install / "fixture-recovered-transaction").is_file())

    def test_dangling_transaction_marker_also_disables_no_op(self):
        self.agent_mail()
        transaction = self.install / ".mcp-agent-mail-install-transaction.active"
        transaction.symlink_to(self.install / "missing-transaction")
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 2)
        self.assertTrue((self.install / "fixture-recovered-transaction").is_symlink())

    def test_success_exit_with_missing_payload_does_not_create_receipt(self):
        result = self.agent_mail(TEST_INSTALLER_MISSING_CLI="true")
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertFalse(self.receipt.exists())
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 2)

    def test_unhealthy_service_is_reconciled_on_installation_no_op(self):
        self.agent_mail()
        (self.base / "healthy").rename(self.base / "health-lost")
        result = self.agent_mail()
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events().count("install"), 1)
        self.assertEqual(self.events().count("reconcile-service"), 2)
        self.assertEqual(self.events().count("restart-service"), 1)
        self.assertTrue((self.base / "healthy").exists())

    def test_changed_unit_is_reconciled_on_installation_no_op(self):
        self.agent_mail()
        (self.base / "unit-change").touch()
        self.agent_mail()
        self.agent_mail()
        self.assertEqual(self.events().count("install"), 1)
        self.assertEqual(self.events().count("restart-service"), 1)
        self.assertTrue((self.base / "unit-applied").exists())

    def test_actual_upgrade_installs_and_restarts_once_then_becomes_no_op(self):
        self.agent_mail()
        self.write_release("0.3.41")
        self.agent_mail()
        result = self.agent_mail()
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events().count("installer-download"), 2)
        self.assertEqual(self.events().count("install"), 2)
        self.assertEqual(self.events().count("restart-service"), 1)
        self.assertEqual(self.server.read_bytes(), (self.release / "mcp-agent-mail").read_bytes())

    def test_unavailable_release_contract_falls_back_to_verified_installer(self):
        for _ in range(2):
            self.agent_mail(TEST_CONTRACT_UNAVAILABLE="true")
        self.assertEqual(self.events().count("install"), 2)
        self.assertEqual(self.events().count("installer-download"), 2)
        self.assertFalse(self.receipt.exists())
        arguments = (self.base / "installer-arguments").read_text().splitlines()
        self.assertEqual(arguments, ["--dest", str(self.install), "--yes", "--no-service", "--force"])

    def test_unreviewed_installer_revision_cannot_reuse_an_existing_release_receipt(self):
        official_url = (
            "https://raw.githubusercontent.com/Dicklesworthstone/"
            "mcp_agent_mail_rust/refs/heads/main/install.sh"
        )
        approved_url = "KNOWN_INSTALLERS[mcp_agent_mail]=" + shlex.quote(official_url) + "\n"
        # Establish release evidence through the documented trust fixture. A
        # later checksum approval alone must not grant adapter compatibility.
        first = self.agent_mail(before=approved_url)
        self.assertIn("COUNTS=1,0,0,0", first.stdout, first.stdout + first.stderr)
        previous = json.loads(self.receipt.read_text())
        self.assertEqual(previous["contract"]["installer"]["url"], official_url)
        with self.installer.open("a") as stream:
            stream.write("# newly approved script without an adapter review\n")
        revised_pin = hashlib.sha256(self.installer.read_bytes()).hexdigest()
        self.assertNotEqual(previous["contract"]["installer"]["sha256"], revised_pin)
        real_resolver = approved_url + r'''
eval "$fixture_production_release_resolver"
update_tool_latest_release_tag() {
    printf 'unreviewed-release-lookup\n' >> "$TEST_ROOT/events"
    return 99
}
update_curl() {
    printf 'unreviewed-metadata-download\n' >> "$TEST_ROOT/events"
    return 99
}
'''
        for _ in range(2):
            result = self.agent_mail(before=real_resolver)
            self.assertIn("COUNTS=1,0,0,0", result.stdout, result.stdout + result.stderr)
            self.assertTrue(json.loads(self.receipt.read_text()).get("invalidated"))
        events = self.events()
        self.assertEqual(events.count("installer-download"), 3)
        self.assertEqual(events.count("install"), 3)
        # Only the first, authenticated fixture contract staged release files.
        for kind in ("archive", "manifest", "signature"):
            self.assertEqual(events.count(kind + "-download"), 1)
        self.assertNotIn("unreviewed-release-lookup", events)
        self.assertNotIn("unreviewed-metadata-download", events)
        arguments = (self.base / "installer-arguments").read_text().splitlines()
        self.assertEqual(arguments, ["--dest", str(self.install), "--yes", "--no-service", "--force"])

    def test_force_cannot_bypass_installer_checksum_failure(self):
        self.agent_mail()
        result = self.agent_mail(TEST_FORCE="true", TEST_PIN="0" * 64)
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertEqual(self.events().count("installer-download"), 2)
        self.assertEqual(self.events().count("install"), 1)
        self.assertEqual(self.events().count("reconcile-service"), 1)

    def test_service_opt_out_is_preserved_on_verified_installation_no_op(self):
        self.agent_mail()
        result = self.agent_mail(TEST_SERVICE_HOLD="true")
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertEqual(self.events().count("install"), 1)
        self.assertNotIn("restart-service", self.events())
        self.assertIn("local opt-out", (self.base / "update.log").read_text())

    def test_service_failure_is_reported_even_when_installation_is_current(self):
        self.agent_mail()
        result = self.agent_mail(TEST_SERVICE_FAILURE="true")
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertEqual(self.events().count("install"), 1)
        self.assertIn("service setup/readiness failed", result.stdout)

    def test_dry_run_and_missing_minisign_never_download_or_touch_service(self):
        dry = self.agent_mail(TEST_DRY_RUN="true")
        self.assertIn("COUNTS=0,1,0,0", dry.stdout)
        missing = self.agent_mail(TEST_MINISIGN_READY="false")
        self.assertIn("COUNTS=0,0,1,0", missing.stdout)
        self.assertEqual(self.events(), [])
        self.assertFalse(self.receipt.exists())

    def test_missing_server_command_link_is_repaired_on_payload_no_op_without_restart(self):
        self.agent_mail(before=REAL_AGENT_MAIL_COMMAND_LINKS)
        server_link = self.home / ".local/bin/mcp-agent-mail"
        self.assertTrue(server_link.is_symlink())
        server_link.rename(self.base / "server-command-link-before-repair")
        result = self.agent_mail(before=REAL_AGENT_MAIL_COMMAND_LINKS)
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(server_link.readlink(), self.server)
        self.assertEqual(self.events().count("installer-download"), 1)
        self.assertEqual(self.events().count("install"), 1)
        self.assertEqual(self.events().count("reconcile-service"), 2)
        self.assertNotIn("restart-service", self.events())

    def test_changed_command_links_are_repaired_in_both_bin_directories_on_no_op(self):
        configured = self.home / "operator command bin"
        self.agent_mail(before=REAL_AGENT_MAIL_COMMAND_LINKS, ACFS_BIN_DIR=str(configured))
        for index, directory in enumerate((configured, self.home / ".local/bin")):
            for name in ("am", "mcp-agent-mail"):
                link = directory / name
                link.rename(self.base / f"previous-link-{index}-{name}")
                # Cover an existing wrong target and a dangling target.
                link.symlink_to(self.server if name == "am" else self.base / "absent-command")
        result = self.agent_mail(before=REAL_AGENT_MAIL_COMMAND_LINKS, ACFS_BIN_DIR=str(configured))
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        for directory in (configured, self.home / ".local/bin"):
            for name in ("am", "mcp-agent-mail"):
                self.assertEqual((directory / name).readlink(), self.install / name)
        self.assertEqual(self.events().count("installer-download"), 1)
        self.assertEqual(self.events().count("install"), 1)
        self.assertNotIn("restart-service", self.events())

    def test_blocked_server_command_link_reports_failure_before_service_reconciliation(self):
        self.agent_mail(before=REAL_AGENT_MAIL_COMMAND_LINKS)
        server_link = self.home / ".local/bin/mcp-agent-mail"
        server_link.rename(self.base / "server-command-link-before-obstruction")
        server_link.mkdir()
        sentinel = server_link / "operator-data"
        sentinel.write_text("preserve this directory\n")
        result = self.agent_mail(before=REAL_AGENT_MAIL_COMMAND_LINKS)
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertIn("command link repair failed", result.stdout)
        self.assertIn("Unable to repair Agent Mail command link", result.stderr)
        self.assertEqual(sentinel.read_text(), "preserve this directory\n")
        self.assertFalse((server_link / "mcp-agent-mail").exists())
        self.assertEqual(self.events().count("installer-download"), 1)
        self.assertEqual(self.events().count("install"), 1)
        self.assertEqual(self.events().count("reconcile-service"), 1)
        self.assertNotIn("restart-service", self.events())
        # Once the obstruction is removed, the same verified payload can be
        # reconciled successfully without another archive or installer fetch.
        server_link.rename(self.base / "preserved-obstructing-directory")
        recovered = self.agent_mail(before=REAL_AGENT_MAIL_COMMAND_LINKS)
        self.assertIn("COUNTS=0,1,0,0", recovered.stdout)
        self.assertEqual(server_link.readlink(), self.server)
        self.assertEqual(self.events().count("install"), 1)
        self.assertEqual(self.events().count("reconcile-service"), 2)


RCH_FIXTURE = r'''
source "$REPO_ROOT/scripts/lib/security.sh"
UPDATE_SECURITY_READY=true
ACFS_HOLDS_FILE="$TEST_ROOT/holds.yaml"
FORCE_MODE="${TEST_FORCE:-false}"
DRY_RUN="${TEST_DRY_RUN:-false}"
UPDATE_CMD_TIMEOUT=10 UPDATE_SMOKE_TIMEOUT=1
KNOWN_INSTALLERS[rch]="https://raw.githubusercontent.com/Dicklesworthstone/remote_compilation_helper/main/install.sh"
get_checksum() { printf '%s\n' "$TEST_PIN"; }
update_require_security() { return 0; }
acfs_refresh_loaded_checksums_from_remote() { return 1; }
update_curl() {
    [[ "${!#}" == https://github.com/Dicklesworthstone/remote_compilation_helper/releases/latest ]] || return 90
    printf 'release-lookup\n' >> "$TEST_ROOT/events"
    [[ "${TEST_RELEASE_FAIL:-false}" != true ]] || return 7
    printf 'https://github.com/Dicklesworthstone/remote_compilation_helper/releases/tag/%s\n' "$TEST_RELEASE_TAG"
}
acfs_download_to_file() {
    [[ "$1" == "${KNOWN_INSTALLERS[rch]}" ]] || return 91
    printf 'installer-download\n' >> "$TEST_ROOT/events"
    cat "$TEST_ROOT/installer.sh" > "$2"
}
update_create_target_readable_temp_file() { mktemp "$TEST_ROOT/stage.XXXXXX"; }
update_private_installer_tmpdir() { printf '%s\n' "$TEST_ROOT/private-tmp"; }
update_remove_target_installer_tmpdir() { :; }
# Keep captures and staging files as diagnostic fixtures. Target execution,
# installed-path resolution, smoke deadlines and checksum checks remain real.
rm() { :; }
'''

RCH_FIXTURE_INSTALLER = r'''#!/bin/bash
set -euo pipefail
printf 'install\ndrain\n' >> "$TEST_ROOT/events"
printf '%s\n' "$@" > "$TEST_ROOT/installer-arguments"
printf '%s\n' "${RCH_SKIP_SKILL-<unset>}" "${VERSION-<unset>}" > "$TEST_ROOT/installer-environment"
printf '%s\n' "${RCH_INSTALL_DIR-<unset>}" "${RCH_SKIP_FLEET_SYNC-<unset>}" > "$TEST_ROOT/installer-context"
[[ "${TEST_INSTALLER_FAIL:-false}" != true ]] || exit 17
install_dir="${RCH_INSTALL_DIR:-$HOME/.local/bin}"
[[ "$install_dir" == /* ]] || install_dir="$PWD/$install_dir"
# Every destination belongs to this retained fixture, including selector tests.
[[ "$install_dir" == "$TEST_HOME/"* ]] || exit 92
mkdir -p -- "$install_dir"
for binary in rch rchd rch-wkr; do
    if [[ "$binary" == rch-wkr && "${RCH_SKIP_FLEET_SYNC:-}" == 1 \
        && ! -e "$TEST_ROOT/rch-release/$binary" && ! -L "$TEST_ROOT/rch-release/$binary" ]]; then
        continue
    fi
    cp "$TEST_ROOT/rch-release/$binary" "$install_dir/$binary.fixture"
    chmod 755 "$install_dir/$binary.fixture"
    mv -f -- "$install_dir/$binary.fixture" "$install_dir/$binary"
done
case "${TEST_INSTALLER_MISSING:-}" in
    rchd|rch-wkr)
        # Keep the displaced payload for diagnosis instead of deleting it.
        mv -- "$install_dir/$TEST_INSTALLER_MISSING" "$install_dir/$TEST_INSTALLER_MISSING.withheld"
        ;;
    "") ;;
    *) exit 93 ;;
esac
case "${TEST_INSTALLER_NONEXEC:-}" in
    rchd|rch-wkr) chmod 644 "$install_dir/$TEST_INSTALLER_NONEXEC" ;;
    "") ;;
    *) exit 94 ;;
esac
if [[ "${TEST_INSTALLER_BROKEN:-false}" == true ]]; then
    printf '#!/bin/bash\nexit 23\n' > "$install_dir/rch"
fi
'''

RCH_DROPPED_AMBIENT_ENV = r'''
# Model sudo env_reset while retaining the production account runner and its
# explicit env assignments. Caller variables are not necessarily installer
# variables; inline assignments must still arrive after the transport boundary.
fixture_target_runner="$(declare -f update_run_in_target_context)"
eval "${fixture_target_runner/update_run_in_target_context ()/rch_fixture_target_runner ()}"
update_run_in_target_context() {
    (
        unset RCH_INSTALL_DIR RCH_SKIP_FLEET_SYNC VERSION ACFS_VERIFIED_INSTALLER_CACHE
        rch_fixture_target_runner "$@"
    )
}
'''

RCH_MAIN_FIXTURE = r'''
# Keep main, summary, finalization and the nightly health writer real. These
# unrelated maintenance components must not touch the machine running tests.
# A retained historical updater may live outside the checkout; its supporting
# nightly API still comes from this test's explicit repository fixture.
SCRIPT_DIR="$REPO_ROOT/scripts/lib"
for fn in ensure_path update_bootstrap_admit update_load_module_selection \
    update_ensure_writable_tmpdir update_acfs_self init_logging \
    update_procwatch_start update_procwatch_stop update_prepare_sudo update_ensure_jq_available \
    cleanup_legacy_git_safety_guard cleanup_legacy_br_alias cleanup_legacy_bv_alias \
    cleanup_unmanaged_atuin_init cleanup_logged_password update_bun update_nvm update_agents update_cloud update_rust \
    update_cargo_tools update_uv update_go update_shell \
    update_root_agents_md update_report_service_binary_drift; do
    eval "$fn() { :; }"
done
QUIET="${TEST_MAIN_QUIET:-true}"
update_apt() {
    if [[ "${TEST_OTHER_SUCCESS:-false}" == true ]]; then
        run_cmd 'Other fixture component' /usr/bin/true
    fi
}
fixture_repair() { printf 'unexpected repair\n' >> "$TEST_ROOT/repairs"; return 1; }
update_stack() {
    case "${TEST_MAIN_DISPATCH:-plain}" in
        plain) run_cmd RCH update_run_verified_installer rch --easy-mode ;;
        shell) update_run_verified_installer_with_shell_repair RCH rch fixture_repair --easy-mode ;;
        existing) update_run_verified_installer_or_existing_on_transient RCH rch rch rch --easy-mode ;;
        tmpdir) update_run_verified_installer_with_target_tmpdir_or_existing_on_transient RCH rch rch rch --easy-mode ;;
        claude) run_cmd_claude_update ;;
        native94) run_cmd 'Native exit 94' /bin/bash -c 'exit 94' ;;
        *) return 92 ;;
    esac
    printf 'COUNTS=%s,%s,%s,%s,%s\n' "$SUCCESS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT" "$HELD_COUNT" "${BACKOFF_COUNT:-0}"
}
update_root_agents_md() { printf 'after-rch\n' >> "$TEST_ROOT/later-step"; }
'''


class RchUpdaterTests(IdempotencyFixture):
    """Issue #530: skip unchanged releases and reject incomplete upgrades."""

    def setUp(self):
        super().setUp()
        self.bin = self.home / ".local/bin"
        self.bin.mkdir(parents=True)
        self.release = self.base / "rch-release"
        self.release.mkdir()
        (self.base / "private-tmp").mkdir(mode=0o700)
        self.installer = self.base / "installer.sh"
        self.installer.write_text(RCH_FIXTURE_INSTALLER)
        self.write_release("2.1.37")
        for name in ("rch", "rchd", "rch-wkr"):
            self.write_binary(self.bin / name, "2.1.37")

    def write_binary(self, path, version, *, output=None, status=0, delay=0):
        if output is None:
            output = f"{path.name} {version}"
        script = r'''#!/bin/bash
printf '%s\t%s\t%s\t%s\n' "${0##*/}" "$HOME" "$EUID" "$*" >> "$TEST_ROOT/probes"
printf '%s\n' "$0" >> "$TEST_ROOT/probe-paths"
[[ $# -eq 1 && "$1" == --version ]] || exit 99
'''
        if delay:
            script += "sleep " + shlex.quote(str(delay)) + "\n"
        script += "printf '%s\\n' " + shlex.quote(output) + f"\nexit {status}\n"
        path.write_text(script)
        path.chmod(0o755)

    def write_release(self, version):
        self.release_tag = "v" + version
        for name in ("rch", "rchd", "rch-wkr"):
            self.write_binary(self.release / name, version)

    def rch(self, *, before="", installer_env=None, arguments=("--easy-mode",), stack=False, **env):
        fixture_env = {
            "TEST_PIN": hashlib.sha256(self.installer.read_bytes()).hexdigest(),
            "TEST_RELEASE_TAG": self.release_tag,
        } | env
        if stack:
            # Only RCH belongs to this fixture installation. Use the real stack
            # dispatch and wrapper so an unguarded call cannot pass the test.
            before += r'''
UPDATE_STACK=true
update_load_module_selection() { return 0; }
update_selection_has_prefix() { return 0; }
update_module_is_selected() { [[ "$1" == stack.rch ]]; }
update_module_skip_reason() { printf 'not selected for this fixture'; }
'''
            command = "update_stack"
        elif installer_env is None:
            command = shlex.join(["run_cmd", "RCH", "update_run_verified_installer", "rch", *arguments])
        else:
            command = shlex.join(["run_cmd", "RCH", "update_run_verified_installer_with_env",
                                  "rch", installer_env, *arguments])
        return self.shell(RCH_FIXTURE + before + "\n" + command + r'''
printf 'COUNTS=%s,%s,%s,%s\n' "$SUCCESS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT" "$HELD_COUNT"
printf 'PIN_FAILURES=%s\n' "${#UPDATE_PIN_FAILURES[@]}"
''', **fixture_env)

    def rch_main(self, *arguments, before="", dispatch="plain", quiet=True, other_success=False, **env):
        # security.sh defines its own main; preserve the actual updater CLI
        # while loading the verified-installer transport fixtures.
        body = 'fixture_updater_main="$(declare -f main)"\n' + RCH_FIXTURE
        body += '\neval "$fixture_updater_main"\n' + RCH_MAIN_FIXTURE + before + "\n"
        body += shlex.join(["main", "--yes", "--no-self-update", *arguments])
        return self.shell(body, code=None, **{
            "TEST_PIN": hashlib.sha256(self.installer.read_bytes()).hexdigest(),
            "TEST_RELEASE_TAG": self.release_tag, "TEST_MAIN_DISPATCH": dispatch,
            "TEST_MAIN_QUIET": str(quiet).lower(), "TEST_OTHER_SUCCESS": str(other_success).lower(),
            **env,
        })

    def seed_nightly_history(self):
        acfs = self.home / ".acfs"
        acfs.mkdir(exist_ok=True)
        now = int(time.time())
        fields = list(map(str, (1, "skipped", "load", now - 60, now - 7 * 86400,
                               now - 4 * 86400, time.strftime("%Y-%m-%d", time.gmtime(now - 86400)),
                               4, 1, 0)))
        (acfs / "nightly-update.state").write_text("\t".join(fields) + "\n")
        return fields

    def nightly_health(self):
        result = self.shell(r'''
source "$REPO_ROOT/scripts/lib/nightly_update.sh"
acfs_nightly_health_report "$HOME/.acfs/nightly-update.state"
''')
        level, _, payload = result.stdout.rstrip("\n").split("\t", 2)
        report = json.loads(payload)
        self.assertEqual(level, report["health"])
        return report

    def assert_nightly_failure_preserves_history(self, previous):
        fields = (self.home / ".acfs/nightly-update.state").read_text().rstrip("\n").split("\t")
        self.assertEqual(fields[1:3], ["failed", "update"])
        self.assertEqual(fields[4:8], previous[4:8])
        report = self.nightly_health()
        self.assertEqual((report["health"], report["code"]), ("warn", "failed"))
        self.assertEqual(report["state"]["last_success_epoch"], int(previous[4]))
        self.assertEqual(report["state"]["skipped_nights"], 4)

    def events(self):
        path = self.base / "events"
        return path.read_text().splitlines() if path.exists() else []

    def assert_family_failure(self, result, role, *, destination=None):
        destination = self.bin if destination is None else destination
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        # A healthy new client must not be downgraded to compensate for a
        # failed companion; that would not restore the running process family.
        self.assertEqual((destination / "rch").read_bytes(), (self.release / "rch").read_bytes())
        log = (self.base / "update.log").read_text()
        self.assertIn("VERIFICATION FAILED", log)
        self.assertIn(role, log)
        self.assertNotIn("Success: RCH", log)
        self.assertNotIn("ROLLED BACK", log)
        state = (self.home / ".local/state/acfs/update-rollback.state").read_text().split()
        self.assertEqual(state[0], "rch")
        self.assertGreater(int(state[1]), 0)
        self.assertEqual(state[3:], [hashlib.sha256(self.installer.read_bytes()).hexdigest(),
                                    self.release_tag])

    def test_repeated_unchanged_release_never_installs_drains_or_stages_a_binary(self):
        stale = self.bin / "rch.tmp.previous"
        stale.write_bytes(b"existing staged client retained for diagnosis\n")
        before = {path.name: (path.read_bytes(), path.stat().st_mtime_ns) for path in self.bin.iterdir()}
        for _ in range(2):
            result = self.rch()
            self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events(), ["release-lookup", "release-lookup"])
        self.assertEqual({path.name: (path.read_bytes(), path.stat().st_mtime_ns)
                          for path in self.bin.iterdir()}, before)
        self.assertEqual(list(self.base.glob("stage.*")), [])
        probes = (self.base / "probes").read_text().splitlines()
        self.assertEqual(probes, [f"{name}\t{self.home}\t{os.geteuid()}\t--version"
                                  for _ in range(2) for name in ("rch", "rchd", "rch-wkr")])
        self.assertIn("Skipped: RCH", (self.base / "update.log").read_text())

    def test_clean_build_stamps_and_optional_v_prefixes_match(self):
        for name in ("rch", "rchd", "rch-wkr"):
            self.write_binary(self.bin / name, "", output=f"{name} v2.1.37 (commit abcdef123456)")
        result = self.rch(TEST_RELEASE_TAG="2.1.37")
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events(), ["release-lookup"])

    def test_unchanged_release_repairs_mixed_clean_builds_before_allowing_a_noop(self):
        for worker_output in ("rch-wkr 2.1.37 (commit fedcba654321)", "rch-wkr 2.1.37"):
            with self.subTest(worker_output=worker_output):
                for role in ("rch", "rchd", "rch-wkr"):
                    self.write_binary(self.bin / role, "", output=f"{role} 2.1.37 (commit abcdef123456)")
                self.write_binary(self.bin / "rch-wkr", "", output=worker_output)
                before = self.events().count("install")
                result = self.rch()
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)
                self.assertEqual(self.events().count("drain"), before + 1)
                for role in ("rch", "rchd", "rch-wkr"):
                    self.assertEqual((self.bin / role).read_bytes(), (self.release / role).read_bytes())
                result = self.rch()
                self.assertIn("COUNTS=0,1,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)

    def test_actual_release_change_installs_once_then_becomes_a_noop(self):
        self.write_release("2.1.38")
        result = self.rch()
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertEqual(self.events().count("install"), 1)
        self.assertEqual(self.events().count("drain"), 1)
        self.assertEqual((self.base / "installer-arguments").read_text().splitlines(), ["--easy-mode"])
        # VERSION would suppress upstream's no-downgrade guard. A comparison
        # must not silently turn a normal update into a forced release install.
        self.assertEqual((self.base / "installer-environment").read_text().splitlines(),
                         ["<unset>", "<unset>"])
        for name in ("rch", "rchd", "rch-wkr"):
            self.assertEqual((self.bin / name).read_bytes(), (self.release / name).read_bytes())
        result = self.rch()
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events().count("install"), 1)

    def test_failed_companion_version_probe_cannot_be_hidden_by_matching_stdout(self):
        for role in ("rchd", "rch-wkr"):
            for status in (23, 127, 139):
                with self.subTest(role=role, status=status):
                    self.write_release("2.1.38")
                    self.write_binary(self.release / role, "2.1.38", status=status)
                    result = self.rch(TEST_FORCE="true")
                    self.assert_family_failure(result, role)
                    self.assertTrue((self.bin / "rch.prev").is_file())
        probes = (self.base / "probes").read_text().splitlines()
        self.assertTrue(all(line.split("\t")[-1] == "--version" for line in probes))

    def test_missing_or_nonexecutable_companion_rejects_zero_exit_installer(self):
        for role in ("rchd", "rch-wkr"):
            for defect in ("TEST_INSTALLER_MISSING", "TEST_INSTALLER_NONEXEC"):
                with self.subTest(role=role, defect=defect):
                    self.write_release("2.1.38")
                    result = self.rch(TEST_FORCE="true", **{defect: role})
                    self.assert_family_failure(result, role)
                    if defect == "TEST_INSTALLER_MISSING":
                        self.assertFalse((self.bin / role).exists())
                        self.assertTrue((self.bin / (role + ".withheld")).is_file())
                    else:
                        self.assertFalse(os.access(self.bin / role, os.X_OK))

    def test_mixed_installed_release_versions_are_failure_even_when_every_binary_runs(self):
        for role in ("rchd", "rch-wkr"):
            with self.subTest(role=role):
                self.write_release("2.1.38")
                self.write_binary(self.release / role, "2.1.37")
                result = self.rch(TEST_FORCE="true")
                self.assert_family_failure(result, role)
                self.assertEqual((self.bin / role).read_bytes(), (self.release / role).read_bytes())

    def test_coherent_source_build_stamps_are_accepted_after_an_actual_install(self):
        for stamp in ("abcdef123456-dirty", "abcdef123456-overlay-" + "a" * 64):
            with self.subTest(stamp=stamp):
                self.write_release("2.1.38")
                for role in ("rch", "rchd", "rch-wkr"):
                    self.write_binary(self.release / role, "", output=f"{role} v2.1.38 (commit {stamp})")
                result = self.rch(TEST_FORCE="true")
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertFalse((self.home / ".local/state/acfs/update-rollback.state").exists())
                for role in ("rch", "rchd", "rch-wkr"):
                    self.assertEqual((self.bin / role).read_bytes(), (self.release / role).read_bytes())

    def test_mixed_source_build_stamps_are_not_a_coherent_installation(self):
        self.write_release("2.1.38")
        for role in ("rch", "rchd", "rch-wkr"):
            self.write_binary(self.release / role, "", output=f"{role} 2.1.38 (commit abcdef123456-dirty)")
        self.write_binary(self.release / "rch-wkr", "", output="rch-wkr 2.1.38 (commit abcdef123456)")
        result = self.rch()
        self.assert_family_failure(result, "rch-wkr")

    def test_companion_probe_timeout_fails_without_help_or_service_fallbacks(self):
        self.write_release("2.1.38")
        self.write_binary(self.release / "rchd", "2.1.38", delay=5)
        result = self.rch()
        self.assert_family_failure(result, "rchd")
        self.assertIn("124", (self.base / "update.log").read_text())
        daemon_probes = [line for line in (self.base / "probes").read_text().splitlines()
                         if line.startswith("rchd\t")]
        self.assertEqual(daemon_probes, [f"rchd\t{self.home}\t{os.geteuid()}\t--version"])

    def test_failed_family_backs_off_without_another_drain_and_new_release_retries(self):
        self.write_release("2.1.38")
        self.write_binary(self.release / "rch-wkr", "2.1.38", status=127)
        self.assert_family_failure(self.rch(), "rch-wkr")
        self.assertEqual(self.events().count("drain"), 1)
        result = self.rch()
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertIn("BACKOFF:", (self.base / "update.log").read_text())
        self.assertEqual(self.events().count("installer-download"), 1)
        self.assertEqual(self.events().count("drain"), 1)
        self.write_release("2.1.39")
        result = self.rch()
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertEqual(self.events().count("drain"), 2)
        self.assertEqual((self.home / ".local/state/acfs/update-rollback.state").read_text(), "")
        result = self.rch()
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events().count("drain"), 2)

    def test_force_can_repair_same_release_after_family_verification_failure(self):
        self.write_release("2.1.38")
        self.write_binary(self.release / "rchd", "2.1.38", status=127)
        self.assert_family_failure(self.rch(), "rchd")
        self.write_release("2.1.38")
        result = self.rch(TEST_FORCE="true")
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertEqual(self.events().count("drain"), 2)
        self.assertEqual((self.home / ".local/state/acfs/update-rollback.state").read_text(), "")

    def test_backoff_keeps_real_nightly_health_failed_until_a_new_release_repairs_rch(self):
        previous = self.seed_nightly_history()
        self.write_release("2.1.38")
        self.write_binary(self.release / "rchd", "2.1.38", status=127)
        failed = self.rch_main(other_success=True)
        self.assertEqual(failed.returncode, 2, failed.stdout + failed.stderr)
        self.assert_nightly_failure_preserves_history(previous)
        self.assertEqual(self.events().count("drain"), 1)

        deferred = self.rch_main()
        self.assertEqual(deferred.returncode, 1, deferred.stdout + deferred.stderr)
        self.assertIn("COUNTS=0,1,0,0,1", deferred.stdout)
        self.assertIn("RCH", deferred.stdout)
        self.assertIn("post-install verification failed", deferred.stdout)
        self.assert_nightly_failure_preserves_history(previous)
        self.assertEqual(self.events().count("installer-download"), 1)
        self.assertEqual(self.events().count("install"), 1)
        self.assertEqual(self.events().count("drain"), 1)
        self.assertEqual((self.bin / "rchd").read_bytes(), (self.release / "rchd").read_bytes())

        self.write_release("2.1.39")
        repaired = self.rch_main()
        self.assertEqual(repaired.returncode, 0, repaired.stdout + repaired.stderr)
        self.assertIn("COUNTS=1,0,0,0,0", repaired.stdout)
        report = self.nightly_health()
        self.assertEqual((report["health"], report["code"]), ("pass", "success"))
        self.assertEqual(report["state"]["skipped_nights"], 0)
        self.assertGreater(report["state"]["last_success_epoch"], int(previous[4]))
        self.assertEqual(self.events().count("drain"), 2)
        self.assertEqual((self.home / ".local/state/acfs/update-rollback.state").read_text(), "")

    def test_backoff_with_other_success_is_partial_failure_and_force_can_recover(self):
        previous = self.seed_nightly_history()
        self.write_release("2.1.38")
        self.write_binary(self.release / "rch-wkr", "2.1.38", status=127)
        failed = self.rch_main()
        self.assertEqual(failed.returncode, 1, failed.stdout + failed.stderr)
        for quiet in (False, True):
            with self.subTest(quiet=quiet):
                deferred = self.rch_main(quiet=quiet, other_success=True)
                self.assertEqual(deferred.returncode, 2, deferred.stdout + deferred.stderr)
                self.assertIn("COUNTS=1,1,0,0,1", deferred.stdout)
                self.assertIn("RCH", deferred.stdout)
                self.assertIn("post-install verification failed", deferred.stdout)
                self.assertNotIn("All updates completed successfully", deferred.stdout)
                self.assert_nightly_failure_preserves_history(previous)
                self.assertEqual(self.events().count("drain"), 1)
        self.write_release("2.1.38")
        repaired = self.rch_main("--force")
        self.assertEqual(repaired.returncode, 0, repaired.stdout + repaired.stderr)
        self.assertEqual(self.nightly_health()["health"], "pass")
        self.assertEqual(self.events().count("drain"), 2)

    def test_each_backoff_reporter_counts_deferred_failure_without_install_or_repair(self):
        for dispatch in ("plain", "shell", "existing", "tmpdir", "claude"):
            with self.subTest(dispatch=dispatch):
                previous = self.seed_nightly_history()
                tool = "claude" if dispatch == "claude" else "rch"
                before = r'''
KNOWN_INSTALLERS[claude]="${KNOWN_INSTALLERS[rch]}"
update_rollback_state_record_failure "$TEST_BACKOFF_TOOL" "$TEST_PIN" "$TEST_RELEASE_TAG"
'''
                result = self.rch_main(before=before, dispatch=dispatch, TEST_BACKOFF_TOOL=tool)
                self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
                self.assertIn("COUNTS=0,1,0,0,1", result.stdout)
                self.assertIn("Claude Code" if tool == "claude" else "RCH", result.stdout)
                self.assertIn("post-install verification failed", result.stdout)
                self.assert_nightly_failure_preserves_history(previous)
        self.assertEqual(self.events().count("installer-download"), 0)
        self.assertEqual(self.events().count("install"), 0)
        self.assertEqual(self.events().count("drain"), 0)
        self.assertFalse((self.base / "repairs").exists())

    def test_abort_on_backoff_stops_later_steps_and_preserves_nightly_warning(self):
        previous = self.seed_nightly_history()
        result = self.rch_main("--abort-on-failure", before=r'''
update_rollback_state_record_failure rch "$TEST_PIN" "$TEST_RELEASE_TAG"
''')
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("Aborting due to unresolved verification failure (--abort-on-failure)", result.stdout)
        self.assertIn("RCH", result.stdout)
        self.assertFalse((self.base / "later-step").exists())
        self.assert_nightly_failure_preserves_history(previous)
        self.assertEqual(self.events().count("drain"), 0)

    def test_holds_and_unchanged_release_remain_successful_intentional_skips(self):
        for held in (False, True):
            with self.subTest(held=held):
                self.seed_nightly_history()
                if held:
                    (self.base / "holds.yaml").write_text(
                        'holds:\n  rch:\n    held_version: "2.1.37"\n'
                        '    owner: "operator"\n    reason: "builds in progress"\n    expiry: ""\n')
                result = self.rch_main()
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn(f"COUNTS=0,1,0,{int(held)},0", result.stdout)
                self.assertEqual(self.nightly_health()["health"], "pass")
        self.assertEqual(self.events().count("drain"), 0)

    def test_native_exit_94_is_failure_without_backoff_classification(self):
        previous = self.seed_nightly_history()
        result = self.rch_main(dispatch="native94", before='UPDATE_LAST_BACKOFF_DETAILS="stale prior failure"\n')
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("COUNTS=0,0,1,0,0", result.stdout)
        self.assertIn("Failed: Native exit 94 (exit code: 94)", (self.base / "update.log").read_text())
        self.assertNotIn("post-install verification failed", result.stdout)
        self.assert_nightly_failure_preserves_history(previous)
        self.assertEqual(self.events(), [])

    def test_nearby_versions_and_prerelease_or_build_suffixes_are_not_truncated(self):
        for version in ("2.1.370", "2.1.37-rc.1", "2.1.37+local"):
            with self.subTest(version=version):
                self.write_binary(self.bin / "rch", version)
                before = self.events().count("install")
                result = self.rch()
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)

    def test_missing_client_daemon_or_worker_preserves_the_repair_path(self):
        for name in ("rch", "rchd", "rch-wkr"):
            with self.subTest(binary=name):
                (self.bin / name).rename(self.base / f"{name}.missing")
                before = self.events().count("install")
                result = self.rch()
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)
                self.assertTrue((self.bin / name).is_file())

    def test_absent_optional_worker_does_not_drain_repeatedly_when_fleet_sync_is_disabled(self):
        # Upstream accepts a release without rch-wkr only with this exact flag.
        (self.bin / "rch-wkr").rename(self.base / "rch-wkr.not-installed")
        (self.release / "rch-wkr").rename(self.base / "rch-wkr.not-in-release")
        for _ in range(2):
            result = self.rch(RCH_SKIP_FLEET_SYNC="1")
            self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events(), ["release-lookup", "release-lookup"])
        self.assertFalse((self.bin / "rch-wkr").exists())
        self.assertEqual(set((self.base / "probe-paths").read_text().splitlines()),
                         {str(self.bin / "rch"), str(self.bin / "rchd")})
        result = self.rch(TEST_FORCE="true", RCH_SKIP_FLEET_SYNC="1")
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertEqual(self.events().count("install"), 1)
        self.assertFalse((self.bin / "rch-wkr").exists())

    def test_workerless_release_upgrade_verifies_client_and_daemon_then_becomes_noop(self):
        self.write_release("2.1.38")
        (self.bin / "rch-wkr").rename(self.base / "worker.not-installed")
        (self.release / "rch-wkr").rename(self.base / "worker.not-published")
        result = self.rch(RCH_SKIP_FLEET_SYNC="1")
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertFalse((self.bin / "rch-wkr").exists())
        self.assertEqual(set((self.base / "probe-paths").read_text().splitlines()),
                         {str(self.bin / "rch"), str(self.bin / "rchd")})
        result = self.rch(RCH_SKIP_FLEET_SYNC="1")
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events().count("drain"), 1)

    def test_present_worker_cannot_disappear_during_a_fleet_disabled_upgrade(self):
        self.write_release("2.1.38")
        result = self.rch(RCH_SKIP_FLEET_SYNC="1", TEST_INSTALLER_MISSING="rch-wkr")
        self.assert_family_failure(result, "rch-wkr")
        self.assertFalse((self.bin / "rch-wkr").exists())
        self.assertTrue((self.bin / "rch-wkr.withheld").is_file())

    def test_new_optional_worker_must_work_when_the_installer_publishes_one(self):
        self.write_release("2.1.38")
        (self.bin / "rch-wkr").rename(self.base / "worker.not-installed")
        self.write_binary(self.release / "rch-wkr", "2.1.38", status=127)
        result = self.rch(RCH_SKIP_FLEET_SYNC="1")
        self.assert_family_failure(result, "rch-wkr")
        self.assertTrue((self.bin / "rch-wkr").is_file())

    def test_worker_is_required_unless_fleet_sync_flag_is_exactly_one(self):
        for value in ("", "0", "true"):
            with self.subTest(value=value):
                (self.bin / "rch-wkr").rename(self.base / f"rch-wkr.absent-{value or 'empty'}")
                before = self.events().count("install")
                result = self.rch(RCH_SKIP_FLEET_SYNC=value)
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)
                self.assertTrue((self.bin / "rch-wkr").is_file())

    def test_optional_worker_still_requires_repair_when_present_but_unusable(self):
        worker = self.bin / "rch-wkr"
        for kind in ("different-version", "not-executable", "dangling-link"):
            with self.subTest(kind=kind):
                self.write_binary(worker, "2.1.36" if kind == "different-version" else "2.1.37")
                if kind == "not-executable":
                    worker.chmod(0o644)
                elif kind == "dangling-link":
                    worker.rename(self.base / "rch-wkr.before-link")
                    worker.symlink_to(self.base / "missing-worker-payload")
                before = self.events().count("install")
                result = self.rch(RCH_SKIP_FLEET_SYNC="1")
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)
                self.assertEqual(worker.read_bytes(), (self.release / "rch-wkr").read_bytes())
                self.assertFalse(worker.is_symlink())

    def test_mismatched_daemon_or_worker_does_not_skip_with_a_current_client(self):
        for name in ("rchd", "rch-wkr"):
            with self.subTest(binary=name):
                self.write_binary(self.bin / name, "2.1.36")
                before = self.events().count("install")
                result = self.rch()
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)

    def test_unrecognized_or_dirty_version_output_cannot_authorize_a_noop(self):
        for output in ("", "unknown", "rch 2.1.37 unexpected", "rch 2.1.37\nwarning",
                       "rch 2.1.37 (commit abcdef123456-dirty)"):
            with self.subTest(output=output):
                self.write_binary(self.bin / "rch", "", output=output)
                before = self.events().count("install")
                result = self.rch()
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)

    def test_failed_version_probe_does_not_trust_matching_stdout(self):
        for status in (1, 124):
            with self.subTest(status=status):
                self.write_binary(self.bin / "rch", "2.1.37", status=status)
                before = self.events().count("install")
                result = self.rch()
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)

    def test_unavailable_or_unrecognized_latest_release_preserves_installer_behavior(self):
        for env in ({"TEST_RELEASE_FAIL": "true"}, {"TEST_RELEASE_TAG": ""},
                    {"TEST_RELEASE_TAG": "latest"}):
            with self.subTest(env=env):
                before = self.events().count("install")
                result = self.rch(**env)
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)

    def test_force_reinstalls_an_unchanged_release(self):
        result = self.rch(TEST_FORCE="true")
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertEqual(self.events(), ["installer-download", "install", "drain"])

    def test_stack_skip_skill_setting_is_preserved_for_real_updates(self):
        result = self.rch(stack=True, RCH_SKIP_SKILL="1")
        self.assertRegex(result.stdout, r"COUNTS=0,[1-9][0-9]*,0,0")
        self.assertEqual(self.events(), ["release-lookup"])
        self.assertIn("Skipped: RCH", (self.base / "update.log").read_text())
        result = self.rch(stack=True, RCH_SKIP_SKILL="1", TEST_FORCE="true")
        self.assertRegex(result.stdout, r"COUNTS=1,[0-9]+,0,0")
        self.assertEqual((self.base / "installer-environment").read_text().splitlines(),
                         ["1", "<unset>"])
        self.assertEqual((self.base / "installer-arguments").read_text().splitlines(), ["--easy-mode"])
        self.assertEqual(self.events().count("install"), 1)

    def test_explicit_installer_options_and_environment_keep_the_install_path(self):
        cases = (
            {"arguments": ("--easy-mode", "--version", "v2.1.37")},
            {"installer_env": "VERSION=v2.1.37"},
            {"VERSION": "v2.1.37"},
            {"RCH_CONFIG_DIR": "/fixture/custom"},
        )
        for kwargs in cases:
            with self.subTest(kwargs=kwargs):
                before = self.events().count("install")
                result = self.rch(**kwargs)
                self.assertIn("COUNTS=1,0,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before + 1)

    def test_current_absolute_and_relative_custom_installations_do_not_drain(self):
        for relative in (False, True):
            with self.subTest(relative=relative):
                custom = self.home / ("relative rch bin" if relative else "custom bin $(touch injected)")
                custom.mkdir()
                for name in ("rch", "rchd", "rch-wkr"):
                    self.write_binary(custom / name, "2.1.37")
                # A different PATH copy must not decide whether this destination
                # needs installation, and shell metacharacters remain path data.
                self.write_binary(self.bin / "rch", "2.1.36")
                selector = str(custom.relative_to(self.home)) if relative else str(custom)
                before = self.events().count("install")
                result = self.rch(RCH_INSTALL_DIR=selector)
                self.assertIn("COUNTS=0,1,0,0", result.stdout)
                self.assertEqual(self.events().count("install"), before)
        self.assertFalse((self.home / "injected").exists())
        self.assertNotIn(str(self.bin / "rch"), (self.base / "probe-paths").read_text().splitlines())

    def test_missing_custom_install_is_repaired_without_snapshotting_the_default_decoy(self):
        custom = self.home / "missing custom bin"
        original = (self.bin / "rch").read_bytes()
        result = self.rch(installer_env=f"RCH_INSTALL_DIR={custom}")
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        for name in ("rch", "rchd", "rch-wkr"):
            self.assertEqual((custom / name).read_bytes(), (self.release / name).read_bytes())
        self.assertEqual((self.bin / "rch").read_bytes(), original)
        self.assertFalse((self.bin / "rch.prev").exists())
        self.assertEqual(set((self.base / "probe-paths").read_text().splitlines()),
                         {str(custom / name) for name in ("rch", "rchd", "rch-wkr")})

    def test_custom_upgrade_is_verified_at_its_destination_despite_a_healthy_default_copy(self):
        custom = self.home / "custom upgrade"
        custom.mkdir()
        for name in ("rch", "rchd", "rch-wkr"):
            self.write_binary(custom / name, "2.1.36")
        original = (self.bin / "rch").read_bytes()
        result = self.rch(installer_env=f"RCH_SKIP_SKILL=1\nRCH_INSTALL_DIR={custom}")
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        for name in ("rch", "rchd", "rch-wkr"):
            self.assertEqual((custom / name).read_bytes(), (self.release / name).read_bytes())
        self.assertTrue((custom / "rch.prev").is_file())
        self.assertEqual((self.bin / "rch").read_bytes(), original)
        self.assertFalse((self.bin / "rch.prev").exists())
        self.assertEqual(set((self.base / "probe-paths").read_text().splitlines()),
                         {str(custom / name) for name in ("rch", "rchd", "rch-wkr")})
        result = self.rch(installer_env=f"RCH_INSTALL_DIR={custom}")
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events().count("install"), 1)

    def test_custom_upgrade_checks_companions_without_probing_healthy_default_copies(self):
        custom = self.home / "custom family"
        custom.mkdir()
        self.write_release("2.1.38")
        for role in ("rch", "rchd", "rch-wkr"):
            self.write_binary(custom / role, "2.1.36")
            self.write_binary(self.bin / role, "2.1.38")
        original_defaults = {role: (self.bin / role).read_bytes()
                             for role in ("rch", "rchd", "rch-wkr")}
        self.write_binary(self.release / "rchd", "2.1.38", status=127)
        result = self.rch(installer_env=f"RCH_INSTALL_DIR={custom}")
        self.assert_family_failure(result, "rchd", destination=custom)
        for role, original in original_defaults.items():
            self.assertEqual((self.bin / role).read_bytes(), original)
            self.assertFalse((self.bin / (role + ".prev")).exists())
        paths = set((self.base / "probe-paths").read_text().splitlines())
        self.assertIn(str(custom / "rchd"), paths)
        self.assertTrue(paths <= {str(custom / role) for role in ("rch", "rchd", "rch-wkr")})

    def test_fresh_install_requires_complete_family_without_a_rollback_candidate(self):
        custom = self.home / "fresh incomplete family"
        result = self.rch(installer_env=f"RCH_INSTALL_DIR={custom}", TEST_INSTALLER_MISSING="rchd")
        self.assert_family_failure(result, "rchd", destination=custom)
        self.assertFalse((custom / "rch.prev").exists())
        self.assertFalse((self.bin / "rch.prev").exists())
        self.assertTrue((custom / "rchd.withheld").is_file())
        paths = set((self.base / "probe-paths").read_text().splitlines())
        self.assertTrue(paths <= {str(custom / role) for role in ("rch", "rchd", "rch-wkr")})

    def test_broken_custom_upgrade_restores_custom_client_without_touching_default_copy(self):
        custom = self.home / "custom rollback"
        custom.mkdir()
        for name in ("rch", "rchd", "rch-wkr"):
            self.write_binary(custom / name, "2.1.36")
        original_custom = (custom / "rch").read_bytes()
        original_default = (self.bin / "rch").read_bytes()
        result = self.rch(installer_env=f"RCH_INSTALL_DIR={custom}", TEST_INSTALLER_BROKEN="true")
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertEqual((custom / "rch").read_bytes(), original_custom)
        self.assertEqual((self.bin / "rch").read_bytes(), original_default)
        self.assertFalse((self.bin / "rch.prev").exists())
        paths = set((self.base / "probe-paths").read_text().splitlines())
        self.assertIn(str(custom / "rch"), paths)
        self.assertTrue(paths <= {str(custom / role) for role in ("rch", "rchd", "rch-wkr")})
        self.assertIn(f"ROLLED BACK rch: restored {custom}/rch", (self.base / "update.log").read_text())
        self.assertIn("RCH installation still requires repair", (self.base / "update.log").read_text())

    def test_client_rollback_does_not_claim_to_repair_a_broken_daemon(self):
        original_client = (self.bin / "rch").read_bytes()
        self.write_release("2.1.38")
        self.write_binary(self.release / "rchd", "2.1.38", status=127)
        result = self.rch(TEST_INSTALLER_BROKEN="true")
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertEqual((self.bin / "rch").read_bytes(), original_client)
        for role in ("rchd", "rch-wkr"):
            self.assertEqual((self.bin / role).read_bytes(), (self.release / role).read_bytes())
            self.assertFalse((self.bin / (role + ".prev")).exists())
        log = (self.base / "update.log").read_text()
        self.assertIn("ROLLED BACK rch: restored", log)
        self.assertIn("RCH installation still requires repair", log)
        self.assertNotIn("Success: RCH", log)

    def test_transport_dropped_fleet_flag_cannot_hide_a_missing_required_worker(self):
        (self.bin / "rch-wkr").rename(self.base / "rch-wkr.before-transport")
        result = self.rch(before=RCH_DROPPED_AMBIENT_ENV, RCH_SKIP_FLEET_SYNC="1")
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertEqual((self.base / "installer-context").read_text().splitlines(), ["<unset>", "<unset>"])
        self.assertTrue((self.bin / "rch-wkr").is_file())

    def test_transport_dropped_custom_directory_cannot_hide_stale_default_binaries(self):
        custom = self.home / "caller-only destination"
        custom.mkdir()
        for name in ("rch", "rchd", "rch-wkr"):
            self.write_binary(custom / name, "2.1.37")
        self.write_binary(self.bin / "rch", "2.1.36")
        result = self.rch(before=RCH_DROPPED_AMBIENT_ENV, RCH_INSTALL_DIR=str(custom))
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertEqual((self.bin / "rch").read_bytes(), (self.release / "rch").read_bytes())
        self.assertEqual((self.base / "installer-context").read_text().splitlines(), ["<unset>", "<unset>"])
        self.assertFalse((custom / "rch.prev").exists())

    def test_inline_destination_and_fleet_flag_survive_transport_environment_reset(self):
        custom = self.home / "inline destination"
        custom.mkdir()
        for name in ("rch", "rchd"):
            self.write_binary(custom / name, "2.1.37")
        self.write_binary(self.bin / "rch", "2.1.36")
        result = self.rch(
            before=RCH_DROPPED_AMBIENT_ENV,
            installer_env=f"RCH_INSTALL_DIR={custom}\nRCH_SKIP_FLEET_SYNC=1\nRCH_SKIP_SKILL=1",
            RCH_INSTALL_DIR=str(self.home / "discarded caller directory"), RCH_SKIP_FLEET_SYNC="0",
        )
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events(), ["release-lookup"])
        self.assertEqual(set((self.base / "probe-paths").read_text().splitlines()),
                         {str(custom / "rch"), str(custom / "rchd")})
        self.assertFalse((custom / "rch-wkr").exists())

    def test_transport_dropped_version_selector_does_not_force_a_same_release_install(self):
        result = self.rch(before=RCH_DROPPED_AMBIENT_ENV, VERSION="v2.1.36")
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events(), ["release-lookup"])

    def test_controller_offline_cache_is_enforced_even_when_target_transport_drops_it(self):
        cache = self.base / "offline-cache"
        cache.mkdir()
        result = self.rch(before=RCH_DROPPED_AMBIENT_ENV, ACFS_VERIFIED_INSTALLER_CACHE=str(cache))
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertEqual(self.events(), [])
        self.assertFalse((self.base / "probes").exists())
        log = (self.base / "update.log").read_text()
        self.assertIn("pack_missing_manifest", log)
        self.assertNotIn("Skipped: RCH", log)

    def test_target_home_source_checkout_is_left_to_the_installer(self):
        (self.home / "Cargo.toml").write_text('[workspace]\n')
        result = self.rch()
        self.assertIn("COUNTS=1,0,0,0", result.stdout)
        self.assertEqual(self.events(), ["installer-download", "install", "drain"])

    def test_hold_and_preview_stop_before_release_or_binary_probes(self):
        result = self.rch(TEST_DRY_RUN="true")
        self.assertIn("COUNTS=0,1,0,0", result.stdout)
        self.assertEqual(self.events(), [])
        self.assertFalse((self.base / "probes").exists())
        (self.base / "holds.yaml").write_text(
            'holds:\n  rch:\n    held_version: "2.1.37"\n'
            '    owner: "operator"\n    reason: "builds in progress"\n    expiry: ""\n'
        )
        result = self.rch(TEST_FORCE="true")
        self.assertIn("COUNTS=0,1,0,1", result.stdout)
        self.assertEqual(self.events(), [])
        self.assertFalse((self.base / "probes").exists())

    def test_invalid_pin_blocks_noop_and_force_cannot_bypass_real_checksum_failure(self):
        result = self.rch(TEST_PIN="invalid")
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertIn("PIN_FAILURES=1", result.stdout)
        self.assertEqual(self.events(), [])
        result = self.rch(TEST_FORCE="true", TEST_PIN="0" * 64)
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertIn("PIN_FAILURES=1", result.stdout)
        self.assertEqual(self.events(), ["installer-download"])

    def test_failed_installer_is_reported_as_a_failure_after_release_change(self):
        self.write_release("2.1.38")
        result = self.rch(TEST_INSTALLER_FAIL="true")
        self.assertIn("COUNTS=0,0,1,0", result.stdout)
        self.assertEqual(self.events().count("install"), 1)
        self.assertIn("Failed: RCH (exit code: 17)", (self.base / "update.log").read_text())


CARGO_FIXTURE = r"""
import json
import os
from pathlib import Path
import sys
import time

root = Path(FIXTURE_ROOT)
args = sys.argv[1:]
command = Path(sys.argv[0]).name

def safe(value):
    path = Path(value)
    if not path.is_absolute() or not path.resolve().is_relative_to(root.resolve()):
        raise RuntimeError("fixture refused path outside its retained directory: " + str(path))
    return path

def events():
    path = root / "cargo-events.jsonl"
    return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

def event(kind, **values):
    values.update(kind=kind, uid=os.geteuid(), home=os.environ.get("HOME"),
                  cwd=os.getcwd(), args=args, cargo_home=os.environ.get("CARGO_HOME"),
                  cargo_install_root=os.environ.get("CARGO_INSTALL_ROOT"),
                  cargo_target_dir=os.environ.get("CARGO_TARGET_DIR"),
                  rch_enabled=os.environ.get("RCH_ENABLED"))
    with (root / "cargo-events.jsonl").open("a") as stream:
        stream.write(json.dumps(values) + "\n")

def payload(path, name, version, token, *, status=0):
    path = safe(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    program = '''#!/usr/bin/python3
import json, os, sys, time
from pathlib import Path
root = Path(%r)
token = %r
with (root / "cargo-events.jsonl").open("a") as stream:
    stream.write(json.dumps({"kind": "probe", "uid": os.geteuid(),
        "home": os.environ.get("HOME"), "cwd": os.getcwd(),
        "path": sys.argv[0], "args": sys.argv[1:], "token": token}) + "\\n")
if sys.argv[1:] != ["--version"]:
    sys.exit(90)
# Block for longer than the 30 seconds an updater call gets in these tests, so
# that waiting for it always fails, however slow the machine is.
if (root / ("hang-" + token)).exists():
    time.sleep(60)
if (root / ("detach-" + token)).exists():
    pid = os.fork()
    if pid == 0:
        os.setsid()
        deadline = time.monotonic() + 60
        while not (root / "release-detached").exists() and time.monotonic() < deadline:
            time.sleep(0.02)
        (root / ("detached-finished-" + str(os.getpid()))).write_text("finished")
        os._exit(0)
    with (root / "detached-pids").open("a") as stream:
        stream.write(str(pid) + "\\n")
if (root / "fail-at-installed-path").exists() and Path(sys.argv[0]).parent.name == "bin":
    sys.exit(18)
if (root / ("unhealthy-" + token)).exists():
    sys.exit(17)
if (root / ("empty-" + token)).exists():
    sys.exit(0)
if (root / ("mutate-" + token)).exists():
    binary = Path(sys.argv[0])
    if not binary.resolve().is_relative_to(root.resolve()):
        sys.exit(91)
    with binary.open("a") as stream:
        stream.write("\\n# changed during version probe\\n")
if %r:
    sys.exit(%r)
print(%r)
''' % (str(root), token, status, status, name + " " + version)
    path.write_text(program)
    path.chmod(0o755)

if command == "rm":
    for value in args:
        if not value.startswith("-"):
            safe(value)
    event("retained-cleanup")
elif command == "git":
    if args and args[0] == "-C":
        os.chdir(safe(args[1]))
        args = args[2:]
    if args and args[0] == "ls-remote":
        event("ls-remote")
        if (root / "fail-remote").exists():
            sys.exit(18)
        print((root / "remote-revision").read_text().strip() + "\tHEAD")
    elif args and args[0] == "clone":
        destination = safe(args[-1])
        repo = args[-2]
        if repo not in ("https://fixture.invalid/rust_proxy.git",
                        "https://fixture.invalid/mirror/rust_proxy.git",
                        "https://fixture.invalid/caut.git",
                        "https://github.com/Dicklesworthstone/rust_proxy.git",
                        "https://github.com/Dicklesworthstone/coding_agent_usage_tracker.git"):
            raise RuntimeError("unexpected repository: " + repo)
        destination.mkdir(parents=True)
        name = "caut" if "caut" in repo or "coding_agent_usage_tracker" in repo else "rust_proxy"
        revision_file = root / "clone-revision"
        if not revision_file.exists():
            revision_file = root / "remote-revision"
        metadata = {"repo": repo, "name": name,
                    "revision": revision_file.read_text().strip()}
        (destination / "fixture-source.json").write_text(json.dumps(metadata))
        (destination / "rust-toolchain.toml").write_text('[toolchain]\nchannel = "nightly-fixture"\n')
        event("clone", destination=str(destination), **metadata)
    elif args == ["rev-parse", "HEAD"]:
        print(json.loads((Path.cwd() / "fixture-source.json").read_text())["revision"])
    else:
        raise RuntimeError("unexpected Git operation: " + repr(args))
elif command == "cargo" and args == ["--version"]:
    version = root / "cargo-version"
    print(version.read_text().strip() if version.exists() else "cargo 1.100.0 (fixture)")
elif command == "cargo" and args and args[0] == "install":
    crate = args[1]
    name = {"du-dust": "dust", "tealdeer": "tldr"}.get(crate, crate)
    # The test supplies Cargo's expected destination independently of the
    # updater's config parser, so a parser bug cannot validate itself.
    configured = root / "registry-config-root"
    install = safe(os.environ.get("CARGO_INSTALL_ROOT")
                   or (configured.read_text().strip() if configured.exists() else None)
                   or os.environ.get("CARGO_HOME")
                   or str(Path(os.environ["HOME"]) / ".cargo"))
    target = safe(args[args.index("--target-dir") + 1] if "--target-dir" in args
                  else os.environ.get("CARGO_TARGET_DIR") or str(Path.cwd() / "target"))
    event("install", crate=crate, install=str(install), target=str(target))
    if (root / "fail-registry-install").exists():
        sys.exit(23)
    metadata = install / "fixture-installed.json"
    versions = json.loads(metadata.read_text()) if metadata.exists() else {}
    latest = (root / "registry-version").read_text().strip()
    # Model Cargo's documented native freshness contract, not updater logic:
    # identical tracked package + binaries does no compilation without --force.
    if "--force" in args or versions.get(crate) != latest or not (install / "bin" / name).exists():
        token = "registry-" + str(sum(item["kind"] == "compile" for item in events()) + 1)
        event("compile", crate=crate, install=str(install), target=str(target), token=token)
        target.mkdir(parents=True, exist_ok=True)
        (target / "fixture-artifact").write_text(latest)
        payload(install / "bin" / name, name, latest, token,
                status=19 if (root / "bad-registry-candidate").exists() else 0)
        if (root / "missing-registry-candidate").exists():
            binary = install / "bin" / name
            binary.rename(binary.with_name(binary.name + ".retained-" + token))
        versions[crate] = latest
        metadata.write_text(json.dumps(versions))
elif command == "cargo" and args and args[0] == "build":
    checkout = safe(Path.cwd())
    metadata = json.loads((checkout / "fixture-source.json").read_text())
    if not (checkout / "rust-toolchain.toml").is_file():
        raise RuntimeError("source build lost its repository toolchain context")
    target = safe(args[args.index("--target-dir") + 1] if "--target-dir" in args
                  else os.environ.get("CARGO_TARGET_DIR") or str(checkout / "target"))
    target.mkdir(parents=True, exist_ok=True)
    marker = target / "fixture-artifact"
    token = "source-" + str(sum(item["kind"] == "build" for item in events()) + 1)
    event("build", target=str(target), warm=marker.exists(), token=token, **metadata)
    marker.write_text(metadata["revision"])
    if (root / "hang-build").exists():
        time.sleep(30)
    if (root / "fail-build").exists():
        sys.exit(23)
    # Cargo uplifts a Linux executable from release/deps with a hard link.
    # Keep that real filesystem shape: treating build outputs as independent
    # installed files would reject every successful native source build.
    output = target / "release" / metadata["name"]
    artifact = output.parent / "deps" / (metadata["name"] + "-" + token)
    payload(artifact, metadata["name"], "0.1.0", token,
            status=19 if (root / "bad-candidate").exists() else 0)
    if output.exists():
        output.rename(output.with_name(output.name + ".previous-" + token))
    os.link(artifact, output)
    if (root / "candidate-mode").exists():
        (target / "release" / metadata["name"]).chmod(int((root / "candidate-mode").read_text(), 8))
else:
    raise RuntimeError("unexpected fixture command: " + repr([command, *args]))
"""


class CargoUpdaterTests(IdempotencyFixture):
    """Issue #531: unchanged packages stay idle and failed builds keep their cache."""

    def setUp(self):
        super().setUp()
        self.artifacts.chmod(0o755)
        self.base.chmod(0o755)
        self.work = self.base / "invoking directory"
        self.work.mkdir()
        self.cargo_home = self.home / ".cargo"
        self.bin = self.cargo_home / "bin"
        self.bin.mkdir(parents=True)
        local_bin = self.home / ".local/bin"
        local_bin.mkdir(parents=True)
        self.program = "#!/usr/bin/python3\nFIXTURE_ROOT = " + repr(str(self.base)) + "\n" + CARGO_FIXTURE
        for path in (self.bin / "cargo", local_bin / "git", local_bin / "rm"):
            self.write_executable(path, self.program)
        (self.base / "remote-revision").write_text("a" * 40 + "\n")
        (self.base / "registry-version").write_text("1.0.0\n")
        self.seed_binary(self.bin / "ast-grep", "1.0.0", "seed-registry")
        self.seed_binary(self.bin / "rust_proxy", "0.1.0", "seed-source")
        (self.cargo_home / "fixture-installed.json").write_text(json.dumps({"ast-grep": "1.0.0"}))
        self.write_selection(["tools.ast_grep", "utils.rust_proxy"])
        self.invocation = 0

    def write_executable(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        path.chmod(0o755)

    def seed_binary(self, path, version, token):
        # Use the same inert payload format as the Cargo boundary without
        # invoking a tool or changing the production updater.
        program = "#!/usr/bin/python3\nimport json, os, sys\nfrom pathlib import Path\n"
        program += "root = Path(" + repr(str(self.base)) + ")\n"
        program += "token = " + repr(token) + "\n"
        program += '''with (root / "cargo-events.jsonl").open("a") as stream:
    stream.write(json.dumps({"kind": "probe", "uid": os.geteuid(),
        "home": os.environ.get("HOME"), "cwd": os.getcwd(), "path": sys.argv[0],
        "args": sys.argv[1:], "token": token}) + "\\n")
if sys.argv[1:] != ["--version"]:
    sys.exit(90)
if (root / ("unhealthy-" + token)).exists():
    sys.exit(17)
'''
        program += "print(" + repr(path.name + " " + version) + ")\n"
        self.write_executable(path, program)

    def write_selection(self, modules, *, user=None):
        directory = self.home / ".acfs"
        directory.mkdir(exist_ok=True)
        (directory / "state.json").write_text(json.dumps({
            "target_home": str(self.home), "target_user": user or self.env["TEST_USER"],
            "module_selection": {"schema_version": 1, "selected_modules": modules},
        }))

    def shell(self, body, *, code=0, **env):
        self.invocation += 1
        setup = r'''
UPDATE_RUNTIME=true UPDATE_STACK=true
FORCE_MODE="${TEST_FORCE:-false}" DRY_RUN="${TEST_DRY_RUN:-false}"
# Leave room for normal clone/build/verification around a one-second health
# deadline. A deliberately hung version command sleeps fifteen seconds, so
# the eight-second assertions distinguish that probe from the build budget.
UPDATE_CMD_TIMEOUT="${TEST_TIMEOUT:-12}" UPDATE_SMOKE_TIMEOUT=1
ACFS_HOLDS_FILE="$TEST_HOME/.acfs/holds.yaml"
update_require_security() { return 0; }
# These tests cover Cargo, which compiles ast-grep only on a machine for which
# no ready-made release has been reviewed.
update_ast_grep_release() { return 1; }
# Captured logs and temporary source trees are retained for diagnosis.
rm() { :; }
'''
        result = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-c", COMMON + setup + body +
             "\nprintf 'COUNTS=%s,%s,%s\\n' \"$SUCCESS_COUNT\" \"$SKIP_COUNT\" \"$FAIL_COUNT\"\n"],
            env=self.env | env, cwd=self.work, text=True, capture_output=True, timeout=30,
        )
        (self.base / f"invocation-{self.invocation}.stdout").write_text(result.stdout)
        (self.base / f"invocation-{self.invocation}.stderr").write_text(result.stderr)
        if code is not None:
            self.assertEqual(result.returncode, code, result.stdout + result.stderr + "\nArtifacts: " + str(self.base))
        return result

    def source_update(self, *, repo="https://fixture.invalid/rust_proxy.git", binary="rust_proxy",
                      before="", stack=False, **env):
        command = "update_stack" if stack else shlex.join(
            ["run_cmd", "Cargo source fixture", "update_run_cargo_git_source_install", repo, binary])
        return self.shell(before + "\n" + command, **env)

    def events(self, kind=None):
        path = self.base / "cargo-events.jsonl"
        values = [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []
        return [value for value in values if kind is None or value["kind"] == kind]

    def assert_success(self, result):
        self.assertRegex(result.stdout, r"COUNTS=\d+,\d+,0", result.stdout + result.stderr)

    def test_registry_native_freshness_skips_compilation_and_new_version_builds_once(self):
        self.assert_success(self.shell("update_cargo_tools"))
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(self.events("compile"), [])
        self.assertEqual(len(self.events("install")), 2)
        self.assertTrue(all("--force" not in item["args"] and "--locked" in item["args"]
                            for item in self.events("install")))
        (self.base / "registry-version").write_text("1.1.0\n")
        self.assert_success(self.shell("update_cargo_tools"))
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertEqual(Path(self.events("compile")[0]["target"]),
                         self.home / ".cache/acfs/cargo-targets/ast-grep")

    def test_registry_explicit_force_repairs_an_unchanged_broken_install(self):
        (self.base / "unhealthy-seed-registry").write_text("broken fixture\n")
        self.assert_success(self.shell("update_cargo_tools", TEST_FORCE="true"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertIn("--force", self.events("install")[0]["args"])
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)

    def test_registry_repairs_broken_native_noop_without_forcing_healthy_updates(self):
        (self.base / "unhealthy-seed-registry").write_text("tracked executable no longer works\n")
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertIn("--force", self.events("install")[0]["args"])
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertNotIn("--force", self.events("install")[-1]["args"])

    def test_registry_empty_version_does_not_authorize_a_healthy_noop(self):
        self.write_executable(self.bin / "ast-grep", "#!/bin/sh\nexit 0\n")
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertIn("--force", self.events("install")[0]["args"])

    def test_registry_post_install_probe_reports_broken_new_release(self):
        (self.base / "registry-version").write_text("1.1.0\n")
        (self.base / "bad-registry-candidate").write_text("installer succeeds but executable fails\n")
        result = self.shell("update_cargo_tools")
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertEqual(len(self.events("compile")), 1)
        self.assertIn("Failed: Update ast-grep", (self.base / "update.log").read_text())

    def test_registry_post_install_probe_rejects_missing_executable(self):
        (self.base / "registry-version").write_text("1.1.0\n")
        (self.base / "missing-registry-candidate").write_text("installer leaves no executable\n")
        result = self.shell("update_cargo_tools")
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertEqual(len(self.events("install")), 1)
        self.assertFalse((self.bin / "ast-grep").exists())

    def test_registry_post_install_probe_has_its_own_short_deadline(self):
        (self.base / "registry-version").write_text("1.1.0\n")
        (self.base / "hang-registry-1").write_text("version command hangs\n")
        start = time.monotonic()
        result = self.shell("update_cargo_tools")
        self.assertLess(time.monotonic() - start, 15)
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertEqual(len(self.events("install")), 1)
        self.assertIn("exit code: 124", (self.base / "update.log").read_text())

    def test_registry_failed_native_install_is_not_retried_or_reported_as_healthy(self):
        previous = (self.bin / "ast-grep").read_bytes()
        (self.base / "fail-registry-install").write_text("Cargo failed\n")
        result = self.shell("update_cargo_tools")
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertEqual(len(self.events("install")), 1)
        self.assertEqual(self.events("compile"), [])
        self.assertEqual((self.bin / "ast-grep").read_bytes(), previous)

    def test_registry_binary_discovery_does_not_require_cargo(self):
        (self.bin / "cargo").rename(self.bin / "cargo.retained")
        result = self.shell('update_binary_exists ast-grep || exit 1\n'
                            'printf "RESOLVED=%s\\n" "$(update_rust_binary_path ast-grep)"')
        self.assertIn("RESOLVED=" + str(self.bin / "ast-grep"), result.stdout)
        self.assertEqual(self.events("install"), [])

    def test_registry_shadow_check_has_its_own_short_deadline(self):
        shadow = self.home / ".local/bin/ast-grep"
        self.write_executable(shadow, "#!/usr/bin/python3\nimport time\ntime.sleep(60)\n")
        start = time.monotonic()
        result = self.shell("update_cargo_tools")
        self.assertLess(time.monotonic() - start, 15)
        self.assertIn("COUNTS=1,0,1", result.stdout)
        self.assertEqual(self.events("compile"), [])
        self.assertIn("shadows the update", (self.base / "update.log").read_text())

    def registry_config_install(self, install, *, token="configured-registry"):
        self.seed_binary(install / "bin/ast-grep", "1.0.0", token)
        (install / "fixture-installed.json").write_text(json.dumps({"ast-grep": "1.0.0"}))
        (self.base / "registry-config-root").write_text(str(install) + "\n")
        (self.base / ("unhealthy-" + token)).write_text("configured executable is broken\n")

    def test_registry_checks_configured_root_instead_of_healthy_default_copy(self):
        configured = self.home / "configured registry tools"
        self.registry_config_install(configured)
        (self.cargo_home / "config.toml").write_text('[install]\nroot = "configured registry tools"\n')
        previous = (self.bin / "ast-grep").read_bytes()
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertEqual(Path(self.events("install")[0]["install"]), configured)
        self.assertIn("--force", self.events("install")[0]["args"])
        self.assertEqual((self.bin / "ast-grep").read_bytes(), previous)

    def test_registry_repairs_configured_unexecutable_without_default_copy(self):
        configured = self.home / "configured registry tools"
        self.registry_config_install(configured)
        (self.cargo_home / "config.toml").write_text('[install]\nroot = "configured registry tools"\n')
        (self.bin / "ast-grep").rename(self.bin / "ast-grep.retained-default")
        (configured / "bin/ast-grep").chmod(0o644)
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertIn("--force", self.events("install")[0]["args"])
        self.assertEqual(stat.S_IMODE((configured / "bin/ast-grep").stat().st_mode), 0o755)

    def test_registry_legacy_config_and_environment_install_root_precedence(self):
        configured = self.home / "legacy registry tools"
        self.registry_config_install(configured)
        (self.cargo_home / "config").write_text('[install]\nroot = "legacy registry tools"\n')
        (self.cargo_home / "config.toml").write_text('[install]\nroot = "ignored registry tools"\n')
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertIn("--force", self.events("install")[-1]["args"])
        override = self.work / "environment registry tools"
        self.registry_config_install(override, token="environment-registry")
        self.assert_success(self.shell("update_cargo_tools", CARGO_INSTALL_ROOT="environment registry tools"))
        self.assertEqual(len(self.events("compile")), 2)
        self.assertEqual(Path(self.events("install")[-1]["install"]), override)
        self.assertIn("--force", self.events("install")[-1]["args"])

    def test_registry_broken_legacy_config_symlink_uses_toml_config(self):
        (self.cargo_home / "config").symlink_to(self.cargo_home / "missing-legacy-config")
        (self.cargo_home / "config.toml").write_text('[install]\nroot = "./configured registry tools"\n')
        configured = self.home / "configured registry tools"
        self.registry_config_install(configured)
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertEqual(Path(self.events("install")[0]["install"]), configured)

    def test_registry_relative_cargo_home_reads_its_own_install_root(self):
        custom = self.work / "custom cargo"
        self.write_executable(custom / "bin/cargo", self.program)
        configured = self.work / "custom registry tools"
        self.registry_config_install(configured)
        (custom / "config.toml").write_text('[install]\nroot = "./custom registry tools"\n')
        self.assert_success(self.shell("update_cargo_tools", CARGO_HOME="custom cargo"))
        self.assertEqual(len(self.events("compile")), 1)
        operation = self.events("install")[0]
        self.assertEqual(Path(operation["cargo_home"]), custom)
        self.assertEqual(Path(operation["install"]), configured)
        self.assertIn("--force", operation["args"])

    def test_registry_cargo_home_ancestor_configs_override_global_without_hiding_parse_errors(self):
        custom = self.work / "custom cargo"
        self.write_executable(custom / "bin/cargo", self.program)
        (custom / "config.toml").write_text('[install]\nroot = "./global registry tools"\n')
        parent_config = self.work / ".cargo/config.toml"
        parent_config.parent.mkdir()
        parent_root = self.home / "parent registry tools"
        parent_config.write_text('[install]\nroot = ' + json.dumps(str(parent_root)) + '\n')
        self.registry_config_install(parent_root)
        self.assert_success(self.shell("update_cargo_tools", CARGO_HOME="custom cargo"))
        self.assertEqual(Path(self.events("install")[-1]["install"]), parent_root)
        self.assertIn("--force", self.events("install")[-1]["args"])

        nested_config = custom / ".cargo/config.toml"
        nested_config.parent.mkdir()
        nested_root = self.home / "nested registry tools"
        nested_config.write_text('[install]\nroot = ' + json.dumps(str(nested_root)) + '\n')
        self.registry_config_install(nested_root, token="nested-registry")
        self.assert_success(self.shell("update_cargo_tools", CARGO_HOME="custom cargo"))
        self.assertEqual(Path(self.events("install")[-1]["install"]), nested_root)
        self.assertEqual(len(self.events("compile")), 2)

        (custom / "config.toml").write_text('[install]\nroot = 7\n')
        self.assert_success(self.shell("update_cargo_tools", CARGO_HOME="custom cargo"))
        self.assertEqual(len(self.events("compile")), 2)
        self.assertNotIn("--force", self.events("install")[-1]["args"])
        (custom / "config.toml").write_text('[install]\nroot = "one"\nroot = "two"\n')
        result = self.shell("update_cargo_tools", CARGO_HOME="custom cargo")
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertEqual(len(self.events("install")), 3)

    def test_registry_install_root_includes_keep_value_origin_and_override_order(self):
        (self.base / "cargo-version").write_text("cargo 1.94.0 (fixture)\n")
        nested = self.cargo_home / "includes"
        nested.mkdir()
        (nested / "first.toml").write_text('[install]\nroot = "./first tools"\n')
        (nested / "second.toml").write_text('[install]\nroot = "./second tools"\n')
        config = self.cargo_home / "config.toml"
        config.write_text('include = ["includes/first.toml", "includes/second.toml", '
                          '{ path = "missing.toml", optional = true }]\n')
        configured = self.cargo_home / "second tools"
        self.registry_config_install(configured)
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertEqual(Path(self.events("install")[-1]["install"]), configured)
        self.assertIn("--force", self.events("install")[-1]["args"])
        with config.open("a") as stream:
            stream.write('[install]\nroot = "top level tools"\n')
        override = self.home / "top level tools"
        self.registry_config_install(override, token="top-level-registry")
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 2)
        self.assertEqual(Path(self.events("install")[-1]["install"]), override)

    def test_registry_bare_included_install_root_is_relative_to_target_working_directory(self):
        nested = self.cargo_home / "includes"
        nested.mkdir()
        (nested / "root.toml").write_text('[install]\nroot = "bare registry tools"\n')
        (self.cargo_home / "config.toml").write_text('include = ["includes/root.toml"]\n')
        configured = self.home / "bare registry tools"
        self.registry_config_install(configured)
        self.assert_success(self.shell("update_cargo_tools"))
        self.assertEqual(len(self.events("compile")), 1)
        self.assertEqual(Path(self.events("install")[0]["install"]), configured)
        self.assertIn("--force", self.events("install")[0]["args"])

    def test_registry_optional_parent_cannot_hide_missing_required_descendant(self):
        (self.cargo_home / "config.toml").write_text(
            'include = [{ path = "optional.toml", optional = true }]\n')
        (self.cargo_home / "optional.toml").write_text('include = ["missing-required.toml"]\n')
        result = self.shell("update_cargo_tools")
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertEqual(self.events("install"), [])

    def test_registry_invalid_or_cyclic_config_never_runs_cargo(self):
        configs = ('[install]\nroot = 7\n', '[install]\nroot = "one"\nroot = "two"\n',
                   'include = ["missing-required.toml"]\n', 'include = ["config.toml"]\n')
        for contents in configs:
            with self.subTest(config=contents):
                (self.cargo_home / "config.toml").write_text(contents)
                result = self.shell("update_cargo_tools")
                self.assertIn("COUNTS=0,0,1", result.stdout)
                self.assertEqual(self.events("install"), [])

    def test_registry_include_on_older_cargo_cannot_authorize_wrong_destination(self):
        (self.cargo_home / "config.toml").write_text('include = ["included.toml"]\n')
        (self.cargo_home / "included.toml").write_text('[install]\nroot = "ignored by old Cargo"\n')
        for version in ("cargo 1.92.0 (fixture)", "cargo 1.93.0 (fixture)",
                        "cargo 1.94.0-nightly (fixture)", "unknown-cargo-version"):
            with self.subTest(version=version):
                (self.base / "cargo-version").write_text(version + "\n")
                result = self.shell("update_cargo_tools")
                self.assertIn("COUNTS=0,0,1", result.stdout)
                self.assertEqual(self.events("install"), [])

    def test_source_same_revision_skips_clone_and_build_after_verified_install(self):
        self.assert_success(self.source_update())
        installed = self.bin / "rust_proxy"
        build = self.events("build")[0]
        candidate = Path(build["target"]) / "release/rust_proxy"
        artifact = candidate.parent / "deps" / ("rust_proxy-" + build["token"])
        self.assertTrue(candidate.samefile(artifact))
        self.assertEqual(candidate.stat().st_nlink, 2)
        self.assertEqual(installed.stat().st_nlink, 1)
        self.assertFalse(installed.samefile(candidate))
        previous = (installed.read_bytes(), installed.stat().st_mtime_ns)
        self.assert_success(self.source_update())
        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("clone")), 1)
        self.assertEqual(len(self.events("build")), 1)
        self.assertEqual((installed.read_bytes(), installed.stat().st_mtime_ns), previous)
        self.assertEqual(build["rch_enabled"], "0")
        self.assertEqual(Path(build["target"]), self.home / ".cache/acfs/cargo-targets/rust_proxy")
        self.assertFalse(Path(build["target"]).is_relative_to(Path(build["cwd"])))

    def test_source_new_revision_with_identical_semver_builds_once_then_skips(self):
        self.assert_success(self.source_update())
        previous = (self.bin / "rust_proxy").read_bytes()
        (self.base / "remote-revision").write_text("b" * 40 + "\n")
        self.assert_success(self.source_update())
        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("build")), 2)
        self.assertEqual(self.events("build")[-1]["revision"], "b" * 40)
        self.assertNotEqual((self.bin / "rust_proxy").read_bytes(), previous)

    def test_source_records_actual_clone_revision_when_remote_advances_during_update(self):
        (self.base / "clone-revision").write_text("b" * 40 + "\n")
        self.assert_success(self.source_update())
        self.assertEqual(self.events("build")[0]["revision"], "b" * 40)
        (self.base / "remote-revision").write_text("b" * 40 + "\n")
        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("build")), 1)

    def test_restrictive_build_umask_still_installs_executable_mode_and_then_skips(self):
        (self.base / "candidate-mode").write_text("0700\n")
        self.assert_success(self.source_update(before="umask 077"))
        self.assertEqual(stat.S_IMODE((self.bin / "rust_proxy").stat().st_mode), 0o755)
        target = Path(self.events("build")[0]["target"])
        self.assertEqual(stat.S_IMODE((target / "release/rust_proxy").stat().st_mode), 0o700)
        self.assert_success(self.source_update(before="umask 077"))
        self.assertEqual(len(self.events("build")), 1)

    def test_unsafe_managed_cache_is_rejected_without_build_or_permission_changes(self):
        target = self.home / ".cache/acfs/cargo-targets/rust_proxy"
        target.parent.mkdir(parents=True)
        outside = self.base / "outside-managed-cache"
        outside.mkdir()
        sentinel = outside / "operator-file"
        sentinel.write_text("preserve operator data\n")
        unchanged = (outside.stat().st_mode, outside.stat().st_uid, sentinel.read_bytes())
        target.symlink_to(outside, target_is_directory=True)
        result = self.source_update()
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertTrue(target.is_symlink())
        self.assertEqual(os.readlink(target), str(outside))
        self.assertEqual((outside.stat().st_mode, outside.stat().st_uid, sentinel.read_bytes()), unchanged)
        target.rename(target.with_name("retained-rejected-symlink"))
        target.mkdir(mode=0o775)
        target.chmod(0o775)
        previous_mode = target.stat().st_mode
        result = self.source_update()
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertEqual(target.stat().st_mode, previous_mode)
        self.assertEqual(self.events("clone"), [])
        self.assertEqual(self.events("build"), [])

    def test_source_receipt_binds_repository_and_cargo_destination(self):
        self.assert_success(self.source_update())
        self.assert_success(self.source_update(repo="https://fixture.invalid/mirror/rust_proxy.git"))
        self.assertEqual(len(self.events("build")), 2)
        custom = self.work / "other Cargo home"
        self.write_executable(custom / "bin/cargo", self.program)
        self.seed_binary(custom / "bin/rust_proxy", "0.1.0", "custom-source")
        self.assert_success(self.source_update(repo="https://fixture.invalid/mirror/rust_proxy.git",
                                               CARGO_HOME=str(custom)))
        self.assert_success(self.source_update(repo="https://fixture.invalid/mirror/rust_proxy.git",
                                               CARGO_HOME=str(custom)))
        self.assertEqual(len(self.events("build")), 3)
        self.assertEqual(self.events("build")[-1]["cargo_home"], str(custom))

    def test_legacy_commit_stamp_does_not_prove_installed_binary_identity(self):
        stamp = self.home / ".cache/acfs/source-builds/rust_proxy.commit"
        stamp.parent.mkdir(parents=True)
        stamp.write_text("a" * 40 + "\n")
        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("build")), 1)

    def test_both_source_force_controls_rebuild_an_unchanged_revision(self):
        self.assert_success(self.source_update())
        self.assert_success(self.source_update(TEST_FORCE="true"))
        self.assert_success(self.source_update(ACFS_SOURCE_REBUILD="1"))
        self.assertEqual(len(self.events("build")), 3)

    def test_source_drift_is_repaired_before_untrusted_binary_can_authorize_skip(self):
        self.assert_success(self.source_update())
        self.seed_binary(self.bin / "rust_proxy", "0.1.0", "drifted-source")
        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("build")), 2)
        self.assertFalse(any(item["token"] == "drifted-source" for item in self.events("probe")))

    def test_source_installed_hardlink_is_repaired_without_probing_or_changing_its_alias(self):
        self.assert_success(self.source_update())
        installed = self.bin / "rust_proxy"
        original = installed.read_bytes()
        token = self.events("build")[-1]["token"]
        previous_probes = sum(item["token"] == token for item in self.events("probe"))
        alias = self.base / "retained-installed-hardlink"
        os.link(installed, alias)
        self.assertEqual(installed.stat().st_nlink, 2)

        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("build")), 2)
        self.assertEqual(sum(item["token"] == token for item in self.events("probe")), previous_probes)
        self.assertEqual(installed.stat().st_nlink, 1)
        self.assertFalse(installed.samefile(alias))
        self.assertEqual(alias.read_bytes(), original)
        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("build")), 2)

    def test_source_health_failure_or_empty_output_rebuilds_matching_bytes(self):
        self.assert_success(self.source_update())
        for kind in ("unhealthy", "empty"):
            with self.subTest(kind=kind):
                token = self.events("build")[-1]["token"]
                (self.base / (kind + "-" + token)).write_text("unhealthy fixture\n")
                count = len(self.events("build"))
                self.assert_success(self.source_update())
                self.assertEqual(len(self.events("build")), count + 1)

    def test_source_health_probe_deadline_does_not_stall_repair(self):
        self.assert_success(self.source_update())
        token = self.events("build")[-1]["token"]
        (self.base / ("hang-" + token)).write_text("blocked probe\n")
        started = time.monotonic()
        self.assert_success(self.source_update())
        self.assertLess(time.monotonic() - started, 15)
        self.assertEqual(len(self.events("build")), 2)

    def test_full_stack_bounds_hanging_existing_version_before_source_repair(self):
        self.assert_success(self.source_update(stack=True))
        token = self.events("build")[-1]["token"]
        (self.base / ("hang-" + token)).write_text("blocked old version command\n")
        started = time.monotonic()
        self.assert_success(self.source_update(stack=True))
        self.assertLess(time.monotonic() - started, 15)
        self.assertEqual(len(self.events("build")), 2)
        self.assertIn("Version before [rust_proxy]: unknown", (self.base / "update.log").read_text())

    def test_detached_version_stdout_writer_cannot_stall_healthy_stack_noop(self):
        self.assert_success(self.source_update(stack=True))
        installed = self.bin / "rust_proxy"
        previous = (installed.read_bytes(), installed.stat().st_mtime_ns)
        token = self.events("build")[-1]["token"]
        (self.base / ("detach-" + token)).write_text("hold inherited output descriptors\n")
        try:
            started = time.monotonic()
            self.assert_success(self.source_update(stack=True))
            self.assertLess(time.monotonic() - started, 15)
            self.assertEqual(len(self.events("build")), 1)
            self.assertEqual((installed.read_bytes(), installed.stat().st_mtime_ns), previous)
            self.assertGreaterEqual(len((self.base / "detached-pids").read_text().splitlines()), 3)
        finally:
            # Release only these fixture children through their own retained
            # control file; do not signal an unverified or possibly reused PID.
            (self.base / "release-detached").write_text("release fixture children\n")
            pids_file = self.base / "detached-pids"
            pids = pids_file.read_text().splitlines() if pids_file.exists() else []
            deadline = time.monotonic() + 1
            while time.monotonic() < deadline and any(
                    not (self.base / ("detached-finished-" + pid)).exists() for pid in pids):
                time.sleep(0.02)

    def test_mutating_version_probe_cannot_create_or_reuse_source_receipt(self):
        (self.base / "mutate-source-1").write_text("mutate freshly installed bytes\n")
        result = self.source_update()
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("build")), 2)
        (self.base / "mutate-source-2").write_text("mutate previously verified bytes\n")
        self.assert_success(self.source_update())
        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("build")), 3)

    def test_failed_source_build_preserves_cache_and_old_binary_for_next_attempt(self):
        previous = (self.bin / "rust_proxy").read_bytes()
        failure = self.base / "fail-build"
        failure.write_text("failed build\n")
        result = self.source_update()
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertEqual((self.bin / "rust_proxy").read_bytes(), previous)
        target = Path(self.events("build")[0]["target"])
        self.assertTrue((target / "fixture-artifact").is_file())
        failure.rename(self.base / "resolved-build-failure")
        self.assert_success(self.source_update())
        self.assertTrue(self.events("build")[-1]["warm"])
        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("build")), 2)

    def test_source_timeout_preserves_cache_and_does_not_claim_currency_in_stack(self):
        previous = (self.bin / "rust_proxy").read_bytes()
        failure = self.base / "hang-build"
        failure.write_text("blocked build\n")
        # The build needs time to start and leave its artifact in the cache.
        result = self.source_update(stack=True, TEST_TIMEOUT="5")
        self.assertRegex(result.stdout, r"COUNTS=\d+,\d+,1")
        self.assertEqual((self.bin / "rust_proxy").read_bytes(), previous)
        log = (self.base / "update.log").read_text()
        self.assertIn("exit code: 124", log)
        self.assertNotIn("Rust Proxy already up to date", log)
        target = Path(self.events("build")[0]["target"])
        self.assertTrue((target / "fixture-artifact").is_file())
        failure.rename(self.base / "resolved-build-timeout")
        self.assert_success(self.source_update())
        self.assertTrue(self.events("build")[-1]["warm"])

    def test_failed_published_source_probe_restores_binary_and_receipt(self):
        self.assert_success(self.source_update())
        installed = self.bin / "rust_proxy"
        receipt = self.home / ".cache/acfs/source-builds/rust_proxy.json"
        original = (installed.read_bytes(), installed.stat().st_ino, receipt.read_bytes())
        (self.base / "fail-at-installed-path").touch()
        result = self.source_update(TEST_FORCE="true")
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertEqual((installed.read_bytes(), installed.stat().st_ino, receipt.read_bytes()), original)
        self.assertFalse(list(self.bin.glob(".acfs-source-*")))

    def test_failed_first_source_install_leaves_no_active_command(self):
        installed = self.bin / "rust_proxy"
        installed.rename(self.base / "original-rust-proxy")
        (self.base / "fail-at-installed-path").touch()
        result = self.source_update(TEST_FORCE="true")
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertFalse(installed.exists())
        self.assertFalse((self.home / ".cache/acfs/source-builds/rust_proxy.json").exists())
        self.assertFalse(list(self.bin.glob(".acfs-source-*")))

    def test_unhealthy_source_candidate_cannot_create_a_reusable_receipt(self):
        failure = self.base / "bad-candidate"
        failure.write_text("broken build output\n")
        installed = self.bin / "rust_proxy"
        original = installed.read_bytes()
        result = self.source_update()
        self.assertEqual(installed.read_bytes(), original)
        self.assertIn("COUNTS=0,0,1", result.stdout)
        result = self.source_update()
        self.assertIn("COUNTS=0,0,1", result.stdout)
        self.assertEqual(len(self.events("build")), 2)
        failure.rename(self.base / "resolved-candidate-failure")
        self.assert_success(self.source_update())
        self.assert_success(self.source_update())
        self.assertEqual(len(self.events("build")), 3)

    def test_same_account_relative_cargo_home_and_cache_are_anchored_before_home_handoff(self):
        custom = self.work / "custom cargo"
        self.write_executable(custom / "bin/cargo", self.program)
        self.seed_binary(custom / "bin/rust_proxy", "0.1.0", "custom-source")
        env = {"CARGO_HOME": "custom cargo", "CARGO_TARGET_DIR": "custom target"}
        self.assert_success(self.source_update(**env))
        self.assert_success(self.source_update(**env))
        build = self.events("build")[0]
        self.assertEqual(build["cargo_home"], str(custom))
        self.assertEqual(Path(build["target"]), self.work / "custom target")
        self.assertEqual(len(self.events("build")), 1)
        self.assertFalse((self.home / "custom cargo").exists())
        self.assertFalse((self.home / "custom target").exists())

    def test_registry_preserves_explicit_install_root_and_persistent_cache(self):
        previous = (self.bin / "ast-grep").read_bytes()
        env = {"CARGO_INSTALL_ROOT": "registry installs", "CARGO_TARGET_DIR": "registry cache"}
        self.assert_success(self.shell("update_cargo_tools", **env))
        self.assert_success(self.shell("update_cargo_tools", **env))
        self.assertEqual(len(self.events("compile")), 1)
        install = self.events("install")[-1]
        self.assertEqual(Path(install["install"]), self.work / "registry installs")
        self.assertEqual(Path(install["target"]), self.work / "registry cache")
        self.assertEqual((self.bin / "ast-grep").read_bytes(), previous)

    def test_cross_account_updates_ignore_callers_cargo_roots_and_cache(self):
        if os.geteuid() != 0 or not any(Path(path).is_file() for path in ("/usr/sbin/runuser", "/usr/bin/runuser")):
            self.skipTest("requires root and runuser for the real account boundary")
        try:
            target = pwd.getpwnam("nobody")
        except KeyError:
            self.skipTest("requires an existing nobody account")
        self.write_selection(["tools.ast_grep", "utils.rust_proxy"], user=target.pw_name)
        for path in [self.base, *self.base.rglob("*")]:
            os.chown(path, target.pw_uid, target.pw_gid)
        caller = self.base / "caller-private"
        caller.mkdir(mode=0o700)
        env = {"TEST_USER": target.pw_name, "CARGO_HOME": str(caller / "cargo"),
               "CARGO_INSTALL_ROOT": str(caller / "install"),
               "CARGO_TARGET_DIR": str(caller / "target"), "XDG_CACHE_HOME": str(caller / "cache")}
        result = self.shell("update_cargo_tools\nrun_cmd 'Cargo source fixture' "
                            "update_run_cargo_git_source_install https://fixture.invalid/rust_proxy.git rust_proxy",
                            **env)
        self.assert_success(result)
        operations = self.events("install") + self.events("build")
        self.assertEqual(len(operations), 2)
        for operation in operations:
            self.assertEqual(operation["uid"], target.pw_uid)
            self.assertEqual(operation["home"], str(self.home))
            self.assertIsNone(operation["cargo_home"])
            self.assertIsNone(operation["cargo_install_root"])
            self.assertTrue(Path(operation["target"]).is_relative_to(self.home))
        self.assertEqual(list(caller.iterdir()), [])

    def test_holds_and_preview_do_not_build_or_replace_cargo_tools(self):
        previous = (self.bin / "rust_proxy").read_bytes()
        holds = self.home / ".acfs/holds.yaml"
        holds.write_text("holds:\n" + "".join(
            f'  {name}:\n    held_version: "current"\n    owner: "operator"\n'
            '    reason: "retain fixture"\n    expiry: "2999-12-31"\n'
            for name in ("ast-grep", "rust_proxy")))
        self.assert_success(self.shell("update_cargo_tools", TEST_FORCE="true"))
        self.assert_success(self.source_update(TEST_FORCE="true"))
        holds.rename(self.home / ".acfs/resolved-holds.yaml")
        self.assert_success(self.shell("update_cargo_tools", TEST_DRY_RUN="true"))
        self.assert_success(self.source_update(TEST_DRY_RUN="true"))
        self.assertEqual(self.events("install"), [])
        self.assertEqual(self.events("clone"), [])
        self.assertEqual(self.events("build"), [])
        self.assertEqual((self.bin / "rust_proxy").read_bytes(), previous)


if __name__ == "__main__":
    unittest.main()
