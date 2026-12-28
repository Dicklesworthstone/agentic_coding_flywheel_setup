#!/usr/bin/env python3
"""Collect reviewed commit ranges and explicitly import them into local review refs.

Preview contacts the selected hosts but writes nothing. --collect saves private
incremental Git bundles; it never commits, fetches, checks out, merges or pushes
in a project. A separate offline --import preview/apply flow creates new review
refs without changing existing refs, HEAD, the index or the working tree.
Uncommitted files are deliberately not included.
"""
import argparse
import base64
import binascii
from contextlib import contextmanager
import fcntl
import hashlib
import importlib.util
import os
from pathlib import Path
import selectors
import shlex
import signal
import stat
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
_helper = Path(__file__).absolute().with_name("swarm-fleet-launch.py")
if _helper.is_symlink() or not _helper.is_file():
    raise SystemExit("Required trusted sibling swarm-fleet-launch.py is unavailable")
_spec = importlib.util.spec_from_file_location("acfs_collection_fleet", _helper)
fleet = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(fleet)
require, encoded, decode, digest = fleet.require, fleet.encoded, fleet.decode, fleet.digest
SCHEMA = "acfs.swarm-fleet-collection.v1"
SPEC_SCHEMA = "acfs.swarm-fleet-collection-spec.v1"
PINNED_SPEC_SCHEMA = "acfs.swarm-fleet-collection-spec.v2"
RESUME_SCHEMA = "acfs.swarm-fleet-collection-resume.v1"
RESUME_WRITES_STARTED = False
MAX_BUNDLE = 16 * 1024 * 1024
IMPORT_SCHEMA = "acfs.swarm-fleet-import.v1"
IMPORT_STARTED = False
INTEGRATION_SCHEMA = "acfs.swarm-fleet-integration.v1"
RESOLUTIONS_SCHEMA = "acfs.swarm-fleet-resolutions.v1"
INTEGRATION_SCRATCH = None
INTEGRATION_WRITES_STARTED = False

# Fixed read-only program. No executable, ref expression, command or environment
# is supplied by the selection. Git configuration that could start network or
# external diff/filter/fsmonitor helpers is disabled. No worktree is extracted.
REMOTE = r'''import hashlib, json, os, re, selectors, signal, stat, subprocess, sys, time
LIMIT = 1048576
MAX_BUNDLE = 16777216
class Refused(Exception): pass
def need(value, code):
    if not value: raise Refused(code)
def stop(signum, frame): raise Refused("remote_interrupted")
for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP): signal.signal(sig, stop)
def directory(path):
    need(isinstance(path, str) and path.startswith('/') and
         all(p not in ('', '.', '..') for p in path.split('/')[1:]), "unsafe_repository")
    fd = os.open('/', os.O_RDONLY | os.O_DIRECTORY)
    try:
        for part in path.split('/')[1:]:
            child = os.open(part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd)
            os.close(fd); fd = child
            info = os.fstat(fd)
            sticky = info.st_uid == 0 and info.st_mode & stat.S_ISVTX
            need(info.st_uid in (0, os.geteuid()) and (not info.st_mode & 0o022 or sticky), "unsafe_repository")
        need(info.st_uid == os.geteuid() and not info.st_mode & 0o022, "unsafe_repository")
        return fd
    except BaseException:
        os.close(fd)
        raise
ENV = {"PATH":"/usr/bin:/bin", "LANG":"C", "LC_ALL":"C", "HOME":"/nonexistent",
       "GIT_CONFIG_NOSYSTEM":"1", "GIT_CONFIG_GLOBAL":"/dev/null", "GIT_TERMINAL_PROMPT":"0",
       "GIT_OPTIONAL_LOCKS":"0", "GIT_NO_REPLACE_OBJECTS":"1", "GIT_GRAFT_FILE":"/dev/null",
       "GIT_NO_LAZY_FETCH":"1", "GIT_ALLOW_PROTOCOL":""}
OPTIONS = ["-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false",
           "-c", "core.attributesFile=/dev/null", "-c", "diff.external=",
           "-c", "maintenance.auto=false", "-c", "gc.auto=0", "-c", "pack.threads=1"]
def git(args, limit=LIMIT, allowed=(0,), data=b''):
    process = subprocess.Popen(['/usr/bin/git', *OPTIONS, *args], env=ENV,
        stdin=subprocess.PIPE if data else subprocess.DEVNULL,
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True)
    output = bytearray()
    try:
        if data:
            # Only two validated full object IDs are sent, well below PIPE_BUF.
            process.stdin.write(data)
            process.stdin.close()
        with selectors.DefaultSelector() as poll:
            os.set_blocking(process.stdout.fileno(), False)
            poll.register(process.stdout, selectors.EVENT_READ)
            while poll.get_map() or process.poll() is None:
                remaining = deadline - time.monotonic()
                need(remaining > 0, "remote_timeout")
                for key, _ in poll.select(min(remaining, 0.05)):
                    data = os.read(key.fd, 65536)
                    if not data: poll.unregister(key.fileobj)
                    need(len(output) + len(data) <= limit, "remote_size_limit")
                    output.extend(data)
                if not poll.get_map() and process.poll() is None: time.sleep(0.01)
        need(process.returncode in allowed, "git_refused")
        return process.returncode, bytes(output)
    finally:
        try: os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError: pass
        process.wait(timeout=5)
        process.stdout.close()
        if process.stdin is not None: process.stdin.close()
def text(args): return git(args)[1].decode('utf-8', 'strict').rstrip('\n')
def snapshot(repo, base, fd, pinned=None):
    need(text(['rev-parse', '--show-toplevel']) == repo, "repository_root_mismatch")
    need(text(['rev-parse', '--is-shallow-repository']) == 'false', "incomplete_history")
    # Refuse partial clones before any command that needs commit/tree objects.
    for key in ('extensions.partialclone', r'^remote\..*\.promisor$'):
        code, raw = git(['config', '--get-regexp', key], allowed=(0, 1))
        need(code == 1 and not raw, "incomplete_history")
    fmt = text(['rev-parse', '--show-object-format'])
    need(fmt in ('sha1', 'sha256'), "unsupported_object_format")
    width = 40 if fmt == 'sha1' else 64
    need(re.fullmatch('[0-9a-f]{%d}' % width, base), "invalid_base_commit")
    need(text(['rev-parse', '--verify', '--end-of-options', base + '^{commit}']) == base, "invalid_base_commit")
    if pinned is not None:
        need(isinstance(pinned, str) and re.fullmatch('[0-9a-f]{%d}' % width, pinned), "invalid_pinned_commit")
        need(text(['rev-parse', '--verify', '--end-of-options', pinned + '^{commit}']) == pinned, "invalid_pinned_commit")
    head = pinned if pinned is not None else text(['rev-parse', '--verify', 'HEAD^{commit}'])
    need(re.fullmatch('[0-9a-f]{%d}' % width, head), "invalid_head_commit")
    need(git(['merge-base', '--is-ancestor', base, head], allowed=(0, 1))[0] == 0, "base_not_ancestor")
    count = int(text(['rev-list', '--count', base + '..' + head, '--']))
    need(0 <= count <= 10000, "commit_count_limit")
    raw = git(['diff', '--no-ext-diff', '--no-textconv', '--no-renames', '--name-only', '-z', base, head, '--'])[1]
    need(not raw or raw.endswith(b'\0'), "invalid_path_list")
    paths = [p.decode('utf-8', 'strict') for p in raw[:-1].split(b'\0')] if raw else []
    need(len(paths) <= 4096, "changed_path_limit")
    info = os.fstat(fd)
    return {"base_commit":base, "head_commit":head, "object_format":fmt, "commit_count":count,
            "net_changed_paths":paths, "repository_identity":[info.st_dev, info.st_ino]}
try:
    need(os.geteuid() != 0 and os.getuid() == os.geteuid(), "nonroot_user_required")
    request = json.loads(sys.argv[1])
    need(request['mode'] in ('preview', 'collect', 'preview_pinned', 'collect_pinned'), "invalid_operation")
    deadline = time.monotonic() + request['timeout']
    repo, base = request['repo'], request['base_commit']
    pinned = request['head_commit'] if request['mode'].endswith('_pinned') else None
    if request['mode'].endswith('_pinned'):
        need(isinstance(pinned, str) and re.fullmatch('(?:[0-9a-f]{40}|[0-9a-f]{64})', pinned), "invalid_pinned_commit")
    fd = directory(repo)
    try:
        os.fchdir(fd)
        observed = snapshot(repo, base, fd, pinned)
        bundle = b''
        if request['mode'] in ('collect', 'collect_pinned'):
            observed_bytes = (json.dumps(observed, sort_keys=True, ensure_ascii=True, indent=2) + '\n').encode()
            need(hashlib.sha256(observed_bytes).hexdigest() == request['snapshot_sha256'], "reviewed_snapshot_changed")
            if observed['commit_count']:
                if pinned is None:
                    # Live-HEAD mode retains its before/after snapshot contract.
                    bundle = git(['bundle', 'create', '--version=3', '-', 'HEAD', '^' + base], MAX_BUNDLE)[1]
                else:
                    # git bundle needs a named ref; never create or move one in
                    # the source just to export an immutable historical commit.
                    # Excluding base excludes its complete reachable history.
                    # Requiring that exact base is therefore sufficient even
                    # for merges with several excluded boundary ancestors.
                    header = ('# v3 git bundle\n@object-format=' + observed['object_format'] +
                              '\n-' + base + ' reviewed base\n' + pinned + ' HEAD\n\n').encode()
                    revisions = (pinned + '\n^' + base + '\n').encode()
                    pack = git(['pack-objects', '--stdout', '--revs', '--thin', '--delta-base-offset'],
                               MAX_BUNDLE - len(header), data=revisions)[1]
                    bundle = header + pack
        need(snapshot(repo, base, fd, pinned) == observed, "repository_changed_during_read")
        fresh = directory(repo)
        try: need(os.path.samestat(os.fstat(fd), os.fstat(fresh)), "repository_replaced")
        finally: os.close(fresh)
        report = {"schema":"acfs.swarm-fleet-collection.v1", "snapshot":observed,
                  "bundle_bytes":len(bundle), "bundle_sha256":hashlib.sha256(bundle).hexdigest()}
    finally: os.close(fd)
    header = json.dumps(report, sort_keys=True, ensure_ascii=True, separators=(',', ':')).encode()
    need(len(header) <= LIMIT, "remote_size_limit")
    sys.stdout.buffer.write(header + b'\n' + bundle)
except (Refused, OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
    # No paths, source, commit messages or Git stderr cross the failure boundary.
    sys.stderr.write('Fleet Git collection refused; inspect the repository and reviewed range locally.\n')
    sys.exit(2)
'''
POLICY = digest(REMOTE.encode())
# Historical data remains verifiable; it never acquires pinned-mode authority.
LIVE_HEAD_POLICY_V1 = "c5df7ba2edaec7fcb08f383a977f299f55997f59f85185ec25bdf06cacda2bcc"
PINNED_POLICY = digest(REMOTE.encode() + b'\0explicit-pinned-commits-v1')


def oid(value):
    return fleet.matches(r"(?:[0-9a-f]{40}|[0-9a-f]{64})", value)


def selected_hosts(spec, launch, history):
    require(type(spec) is dict and set(spec) == {"schema", "hosts"}
            and spec["schema"] in (SPEC_SCHEMA, PINNED_SPEC_SCHEMA) and type(spec["hosts"]) is list
            and 1 <= len(spec["hosts"]) <= 16, "invalid_collection_selection")
    pinned = spec["schema"] == PINNED_SPEC_SCHEMA
    bases = {}
    for item in spec["hosts"]:
        fields = {"id", "base_commit", "head_commit"} if pinned else {"id", "base_commit"}
        require(type(item) is dict and set(item) == fields
                and fleet.matches(r"[a-z][a-z0-9_-]{0,63}", item["id"])
                and item["id"] not in bases and oid(item["base_commit"]), "invalid_or_duplicate_collection_host")
        if pinned:
            require(oid(item["head_commit"]) and len(item["head_commit"]) == len(item["base_commit"]),
                    "invalid_pinned_commit")
        bases[item["id"]] = item["base_commit"]
    selected = []
    for host, (attempted, targets) in zip(launch["spec"]["hosts"], history):
        if host["id"] in bases:
            require(attempted and targets is not None, "selected_launch_not_confirmed")
            selected.append((host, bases.pop(host["id"])))
    require(not bases, "unknown_collection_host")
    return selected


def validate_snapshot(value, base):
    fields = {"base_commit", "head_commit", "object_format", "commit_count", "net_changed_paths", "repository_identity"}
    require(type(value) is dict and set(value) == fields and value["base_commit"] == base
            and oid(base) and oid(value["head_commit"]), "invalid_git_snapshot")
    fmt = value["object_format"]
    require(fmt in ("sha1", "sha256") and len(base) == len(value["head_commit"]) == (40 if fmt == "sha1" else 64),
            "invalid_git_object_format")
    count, paths, identity = value["commit_count"], value["net_changed_paths"], value["repository_identity"]
    require(type(count) is int and 0 <= count <= 10000 and (count == 0) == (base == value["head_commit"]),
            "invalid_commit_count")
    require(type(paths) is list and len(paths) <= 4096 and all(type(p) is str and 0 < len(p) <= 4096
            and "\x00" not in p and not p.startswith("/")
            and all(c not in ("", ".", "..") for c in p.split("/")) for p in paths)
            and len(set(paths)) == len(paths) and (count > 0 or not paths), "invalid_git_paths")
    require(type(identity) is list and len(identity) == 2
            and all(type(n) is int and n >= 0 for n in identity), "invalid_repository_identity")
    return value


def validate_bundle(raw, snapshot):
    """Check framing, advertised commit and pack checksum, not Git object semantics."""
    require(0 < len(raw) <= MAX_BUNDLE, "bundle_size_limit")
    header, separator, pack = raw.partition(b"\n\n")
    require(separator and len(header) <= fleet.LIMIT and raw.startswith(b"# v3 git bundle\n"), "invalid_bundle_header")
    lines = header.split(b"\n")
    fmt, width = snapshot["object_format"], len(snapshot["head_commit"])
    require(lines[1:2] == [("@object-format=" + fmt).encode()], "bundle_object_format_mismatch")
    refs, prerequisites = [], set()
    for line in lines[2:]:
        if line.startswith(b"-"):
            commit = line[1:].split(b" ", 1)[0]
            require(len(commit) == width and all(c in b"0123456789abcdef" for c in commit)
                    and commit not in prerequisites, "invalid_bundle_prerequisite")
            prerequisites.add(commit)
        else:
            refs.append(line)
    require(refs == [(snapshot["head_commit"] + " HEAD").encode()] and prerequisites,
            "bundle_head_or_prerequisites_mismatch")
    # Merge ranges can have several prerequisite boundary commits, not just base.
    size = width // 2
    require(len(pack) > 12 + size and pack[:4] == b"PACK" and int.from_bytes(pack[4:8], "big") in (2, 3)
            and int.from_bytes(pack[8:12], "big") > 0, "invalid_bundle_pack")
    require(hashlib.new(fmt, pack[:-size]).digest() == pack[-size:], "bundle_pack_checksum_mismatch")


def remote_command(host, base, mode, snapshot, timeout):
    require(mode in ("preview", "collect", "preview_pinned", "collect_pinned") and oid(base), "invalid_collection_operation")
    request = {"repo": host["request"]["repo"], "base_commit": base, "mode": mode,
               "snapshot_sha256": digest(encoded(snapshot)) if snapshot is not None else None, "timeout": timeout}
    if mode.endswith("_pinned"):
        require(type(snapshot) is dict and oid(snapshot.get("head_commit"))
                and len(snapshot["head_commit"]) == len(base), "invalid_pinned_commit")
        request["head_commit"] = snapshot["head_commit"]
    # Program and JSON are separate literal arguments, never interpolated code.
    return "exec python3 -I -c " + shlex.quote(REMOTE) + " " + shlex.quote(encoded(request).decode())


def transport(known, identity, timeout, *, runner=fleet.capture, ssh="/usr/bin/ssh"):
    def invoke(host, base, mode, snapshot=None):
        command = remote_command(host, base, mode, snapshot, timeout)
        def collect_runner(argv, deadline, env):
            return runner([*argv[:-1], command], deadline, env, limit=MAX_BUNDLE + fleet.LIMIT)
        with fleet.transport(known, identity, timeout, runner=collect_runner, ssh=ssh) as call:
            return call(host, "reconcile")
    return invoke


def observe(host, base, mode, invoke, expected=None):
    require(mode in ("preview", "collect", "preview_pinned", "collect_pinned"), "invalid_collection_operation")
    if mode == "preview_pinned":
        require(type(expected) is dict and set(expected) == {"head_commit"} and oid(expected["head_commit"])
                and len(expected["head_commit"]) == len(base), "invalid_pinned_commit")
    code, raw = invoke(host, base, mode, expected)
    require(type(code) is int and code == 0 and type(raw) is bytes, "remote_collection_refused")
    require(len(raw) <= MAX_BUNDLE + fleet.LIMIT, "collection_output_limit")
    header, separator, bundle = raw.partition(b"\n")
    require(separator, "invalid_collection_response")
    value = decode(header)
    require(type(value) is dict and set(value) == {"schema", "snapshot", "bundle_bytes", "bundle_sha256"}
            and value["schema"] == SCHEMA, "invalid_collection_response")
    snapshot = validate_snapshot(value["snapshot"], base)
    require(type(value["bundle_bytes"]) is int and value["bundle_bytes"] == len(bundle)
            and value["bundle_sha256"] == digest(bundle), "bundle_transfer_mismatch")
    if mode in ("preview", "preview_pinned"):
        require(not bundle, "preview_returned_bundle")
        if mode == "preview_pinned":
            require(snapshot["head_commit"] == expected["head_commit"], "reviewed_snapshot_changed")
    else:
        require(encoded(snapshot) == encoded(expected), "reviewed_snapshot_changed")
        if snapshot["commit_count"]:
            validate_bundle(bundle, snapshot)
        else:
            require(not bundle, "unchanged_repository_returned_bundle")
    return snapshot, bundle


def lock(fd):
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        raise fleet.Refused("fleet_operation_in_progress") from None


def read_bundle(fd, name):
    handle = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
    with os.fdopen(handle, "rb") as stream:
        info = os.fstat(stream.fileno())
        require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and info.st_uid == os.geteuid()
                and not info.st_mode & 0o077, "unsafe_bundle_file")
        raw = stream.read(MAX_BUNDLE + 1)
        require(len(raw) <= MAX_BUNDLE, "bundle_size_limit")
        return raw


def publish_bundle(fd, name, raw):
    handle = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=fd)
    with os.fdopen(handle, "wb") as stream:
        stream.write(raw)
        stream.flush()
        os.fsync(stream.fileno())
    os.fsync(fd)


def validate_plan(plan):
    require(type(plan) is dict and set(plan) == {"schema", "policy", "launch_plan_sha256", "launch_evidence_sha256",
            "known_hosts_sha256", "identity_sha256", "output_directory", "output_parent_identity", "timeout_seconds", "hosts"}
            and plan["schema"] == SCHEMA and plan["policy"] in (POLICY, LIVE_HEAD_POLICY_V1, PINNED_POLICY),
            "invalid_collection_plan")
    for name in ("launch_plan_sha256", "launch_evidence_sha256", "known_hosts_sha256", "identity_sha256"):
        require(fleet.matches(r"[0-9a-f]{64}", plan[name]), "invalid_collection_plan_digest")
    fleet.absolute_path(plan["output_directory"])
    parent = plan["output_parent_identity"]
    require(type(parent) is list and len(parent) == 2 and all(type(n) is int and n >= 0 for n in parent),
            "invalid_output_parent_identity")
    require(type(plan["timeout_seconds"]) is int and 1 <= plan["timeout_seconds"] <= 600, "invalid_timeout")
    require(type(plan["hosts"]) is list and 1 <= len(plan["hosts"]) <= 16, "invalid_collection_hosts")
    ids = set()
    for entry in plan["hosts"]:
        require(type(entry) is dict and set(entry) == {"id", "snapshot"}
                and fleet.matches(r"[a-z][a-z0-9_-]{0,63}", entry["id"]) and entry["id"] not in ids,
                "invalid_collection_host")
        ids.add(entry["id"])
        require(type(entry["snapshot"]) is dict, "invalid_git_snapshot")
        validate_snapshot(entry["snapshot"], entry["snapshot"].get("base_commit"))


def pin_preview(value, approval):
    """Project an exactly reviewed preview into immutable ranges, without I/O.

    This is not collection authority or proof of remote provenance. The caller
    must preview the emitted v2 selection and approve that new collection plan.
    Do not carry endpoints, paths or runtime configuration into a selection.
    """
    value = decode(encoded(value))
    fields = {"schema", "status", "remote_read_only", "starts_agents", "sends_prompts",
              "worktree_included", "task_completion_verified", "plan", "plan_sha256"}
    require(type(value) is dict and set(value) in (fields, fields | {"revision_mode"})
            and value["schema"] == SCHEMA and value["status"] == "preview"
            and value["remote_read_only"] is True
            and all(value[k] is False for k in ("starts_agents", "sends_prompts", "worktree_included", "task_completion_verified")),
            "pin_requires_collection_preview")
    plan = value["plan"]
    validate_plan(plan)
    require(fleet.matches(r"[0-9a-f]{64}", approval)
            and approval == value["plan_sha256"] == digest(encoded(plan)), "pin_preview_approval_mismatch")
    if "revision_mode" in value:
        require(value["revision_mode"] == ("pinned" if plan["policy"] == PINNED_POLICY else "live_head"),
                "pin_preview_mode_mismatch")
    return {"schema": PINNED_SPEC_SCHEMA,
            "hosts": [{"id": e["id"], "base_commit": e["snapshot"]["base_commit"],
                       "head_commit": e["snapshot"]["head_commit"]} for e in plan["hosts"]]}


def pin_main(args):
    parser = argparse.ArgumentParser(description="Emit exact base/head selection from a reviewed preview; no network or file writes",
                                     allow_abbrev=False)
    parser.add_argument("--pin-preview", required=True, help="Private saved collection preview JSON, not an intent or final manifest")
    parser.add_argument("--accept-plan", required=True, help="Exact digest of that saved preview; this does not approve collection")
    options = parser.parse_args(args)
    selection = pin_preview(decode(fleet.read_input(options.pin_preview)), options.accept_plan)
    print(encoded(selection).decode(), end="")
    return 0


def verify_at(fd):
    intent = decode(fleet.read_at(fd, "intent.json"))
    require(type(intent) is dict and set(intent) == {"schema", "plan"} and intent["schema"] == SCHEMA,
            "invalid_collection_intent")
    plan = intent["plan"]
    validate_plan(plan)
    manifest = decode(fleet.read_at(fd, "manifest.json"))
    require(type(manifest) is dict and set(manifest) == {"schema", "plan_sha256", "artifacts"}
            and manifest["schema"] == SCHEMA and manifest["plan_sha256"] == digest(encoded(plan))
            and type(manifest["artifacts"]) is list and len(manifest["artifacts"]) == len(plan["hosts"]),
            "invalid_collection_manifest")
    names = {"intent.json", "manifest.json"}
    for entry, artifact in zip(plan["hosts"], manifest["artifacts"]):
        require(type(artifact) is dict and set(artifact) == {"id", "file", "bytes", "sha256"}
                and artifact["id"] == entry["id"] and type(artifact["bytes"]) is int, "invalid_collection_artifact")
        expected = entry["id"] + ".bundle" if entry["snapshot"]["commit_count"] else None
        require(artifact["file"] == expected, "unexpected_collection_filename")
        raw = read_bundle(fd, expected) if expected else b""
        require(artifact["bytes"] == len(raw) and artifact["sha256"] == digest(raw), "artifact_integrity_mismatch")
        if expected:
            names.add(expected)
            validate_bundle(raw, entry["snapshot"])
    require(fleet.names_in(fd) == names, "unexpected_collection_member")
    return {"schema": SCHEMA, "status": "verified", "plan_sha256": manifest["plan_sha256"],
            "hosts": plan["hosts"], "artifacts": manifest["artifacts"], "task_completion_verified": False}


def verify(path):
    with fleet.directory_fd(path, private=True) as fd:
        lock(fd)
        report = verify_at(fd)
        with fleet.directory_fd(path, private=True) as fresh:
            require(os.path.samestat(os.fstat(fd), os.fstat(fresh)), "collection_directory_changed")
        return report


def execute(launch_path, selection, known, identity, output_dir, timeout, approval, invoke):
    require(type(timeout) is int and 1 <= timeout <= 600, "invalid_timeout")
    require(approval is None or fleet.matches(r"[0-9a-f]{64}", approval), "invalid_collection_approval")
    launch_path, output_dir = (Path(os.path.abspath(p)) for p in (launch_path, output_dir))
    require(launch_path != output_dir and launch_path not in output_dir.parents, "output_inside_launch_journal")
    fleet.state_preflight({"state_directory": str(output_dir)})
    with fleet.directory_fd(output_dir.parent) as parent:
        info = os.fstat(parent)
        output_parent = [info.st_dev, info.st_ino]
    with fleet.directory_fd(launch_path, private=True) as source:
        lock(source)
        intent = decode(fleet.read_at(source, "intent.json"))
        require(type(intent) is dict and set(intent) == {"schema", "plan"} and intent["schema"] == fleet.STATE_SCHEMA,
                "invalid_launch_intent")
        launch = intent["plan"]
        fleet.validate_plan(launch)
        require(launch["state_directory"] == str(launch_path) and launch["known_hosts_sha256"] == digest(known)
                and launch["identity_sha256"] == digest(identity), "launch_context_mismatch")
        history, records = fleet.read_history(source, launch)
        def guard():
            fleet.state_unchanged(source, launch, records)
        selected = selected_hosts(selection, launch, history)
        pinned = selection["schema"] == PINNED_SPEC_SCHEMA
        heads = {h["id"]: {"head_commit": h["head_commit"]} for h in selection["hosts"]} if pinned else {}
        entries, errors = [], []
        for host, base in selected:
            guard()
            try:
                snapshot, _ = observe(host, base, "preview_pinned" if pinned else "preview", invoke, heads.get(host["id"]))
                entries.append({"id": host["id"], "snapshot": snapshot})
            except (fleet.Refused, OSError, subprocess.SubprocessError) as exc:
                errors.append({"id": host["id"], "code": str(exc) if isinstance(exc, fleet.Refused) else "remote_unavailable"})
            guard()
        report = {"schema": SCHEMA, "status": "blocked", "remote_read_only": True, "starts_agents": False,
                  "sends_prompts": False, "worktree_included": False, "task_completion_verified": False}
        if errors:
            return {**report, "errors": errors}, 1
        plan = {"schema": SCHEMA, "policy": PINNED_POLICY if pinned else POLICY, "launch_plan_sha256": digest(encoded(launch)),
                "launch_evidence_sha256": digest(encoded({k: digest(v) if v is not None else None for k, v in records.items()})),
                "known_hosts_sha256": digest(known), "identity_sha256": digest(identity),
                "output_directory": str(output_dir), "output_parent_identity": output_parent,
                "timeout_seconds": timeout, "hosts": entries}
        validate_plan(plan)
        require(len(encoded(plan)) <= fleet.LIMIT, "collection_plan_size_limit")
        report.update(status="preview", plan=plan, plan_sha256=digest(encoded(plan)),
                      revision_mode="pinned" if pinned else "live_head")
        if approval is None:
            return report, 0
        require(approval == report["plan_sha256"], "collection_approval_mismatch")
        guard()
        with fleet.directory_fd(output_dir.parent) as parent:
            info = os.fstat(parent)
            require([info.st_dev, info.st_ino] == output_parent, "output_parent_changed")
            os.mkdir(output_dir.name, 0o700, dir_fd=parent)
            os.fsync(parent)
        with fleet.directory_fd(output_dir, private=True) as dest:
            lock(dest)
            fleet.publish(dest, "intent.json", {"schema": SCHEMA, "plan": plan})
            artifacts = []
            for (host, base), entry in zip(selected, entries):
                guard()
                try:
                    _, bundle = observe(host, base, "collect_pinned" if pinned else "collect", invoke, entry["snapshot"])
                except (fleet.Refused, OSError, subprocess.SubprocessError) as exc:
                    report.update(status="partial", artifacts=artifacts,
                                  error={"id": host["id"], "code": str(exc) if isinstance(exc, fleet.Refused) else "remote_unavailable"})
                    return report, 1
                guard()
                with fleet.directory_fd(output_dir, private=True) as fresh:
                    require(os.path.samestat(os.fstat(dest), os.fstat(fresh)), "collection_directory_changed")
                filename = host["id"] + ".bundle" if bundle else None
                if filename:
                    publish_bundle(dest, filename, bundle)
                artifacts.append({"id": host["id"], "file": filename, "bytes": len(bundle), "sha256": digest(bundle)})
            guard()
            fleet.publish(dest, "manifest.json", {"schema": SCHEMA, "plan_sha256": report["plan_sha256"], "artifacts": artifacts})
            verify_at(dest)
            report.update(status="collected", artifacts=artifacts)
            return report, 0


def collection_recovery_inventory(fd, plan, intent_raw):
    """Inspect a retained prefix; never treat corrupt or extra files as absent.

    Before a manifest exists, an intact bundle can establish framing, the
    advertised head and pack checksum, not original transport provenance or
    complete Git object semantics. Fresh resume approval binds these exact bytes.
    """
    names = fleet.names_in(fd)
    expected = {e["id"] + ".bundle" for e in plan["hosts"] if e["snapshot"]["commit_count"]}
    require(names <= expected | {"intent.json", "manifest.json"}, "unexpected_collection_member")
    recorded, artifacts, pending = {"intent.json": intent_raw}, {}, []
    for entry in plan["hosts"]:
        name = entry["id"] + ".bundle" if entry["snapshot"]["commit_count"] else None
        if name and name not in names:
            pending.append(entry["id"])
            continue
        if name:
            require(not pending, "nonprefix_collection_artifacts")
            raw = read_bundle(fd, name)
            validate_bundle(raw, entry["snapshot"])
            recorded[name] = raw
        else:
            # The approved range contains no new history to download. This is
            # NOT a fresh observation that the remote HEAD remains unchanged.
            raw = b""
        artifacts[entry["id"]] = {"id": entry["id"], "file": name, "bytes": len(raw), "sha256": digest(raw)}
    if "manifest.json" in names:
        recorded["manifest.json"] = fleet.read_at(fd, "manifest.json")
        verified = verify_at(fd)
        require(not pending and verified["artifacts"] == [artifacts[e["id"]] for e in plan["hosts"]],
                "collection_changed_during_recovery")
    return recorded, artifacts, pending


def resume_collection(launch_path, selection, known, identity, output_dir, timeout, approval, invoke,
                      resume_approval=None):
    """Preview offline, then explicitly append only missing reviewed artifacts.

    Keep both locks in the original launch-then-collection order. Reuse neither
    mutable remote snapshots nor authority from a different launch or selection.
    The original approval identifies the range; a separate approval authorizes
    continuing from the exact observed local state. All publication is exclusive.
    """
    global RESUME_WRITES_STARTED
    RESUME_WRITES_STARTED = False
    require(type(timeout) is int and 1 <= timeout <= 600, "invalid_timeout")
    require(fleet.matches(r"[0-9a-f]{64}", approval), "resume_requires_original_collection_digest")
    require(resume_approval is None or fleet.matches(r"[0-9a-f]{64}", resume_approval), "invalid_resume_approval")
    launch_path, output_dir = (Path(fleet.absolute_path(str(Path(os.path.abspath(p)))))
                               for p in (launch_path, output_dir))
    require(launch_path != output_dir and launch_path not in output_dir.parents, "output_inside_launch_journal")
    with fleet.directory_fd(launch_path, private=True) as source:
        lock(source)
        launch_intent = decode(fleet.read_at(source, "intent.json"))
        require(type(launch_intent) is dict and set(launch_intent) == {"schema", "plan"}
                and launch_intent["schema"] == fleet.STATE_SCHEMA, "invalid_launch_intent")
        launch = launch_intent["plan"]
        fleet.validate_plan(launch)
        require(launch["state_directory"] == str(launch_path) and launch["known_hosts_sha256"] == digest(known)
                and launch["identity_sha256"] == digest(identity), "launch_context_mismatch")
        history, records = fleet.read_history(source, launch)
        selected = selected_hosts(selection, launch, history)
        evidence = digest(encoded({k: digest(v) if v is not None else None for k, v in records.items()}))
        with fleet.directory_fd(output_dir, private=True) as dest:
            lock(dest)
            intent_raw = fleet.read_at(dest, "intent.json")
            intent = decode(intent_raw)
            require(type(intent) is dict and set(intent) == {"schema", "plan"}
                    and intent["schema"] == SCHEMA, "invalid_collection_intent")
            plan = intent["plan"]
            validate_plan(plan)
            require(digest(encoded(plan)) == approval, "collection_approval_mismatch")
            require(plan["output_directory"] == str(output_dir) and plan["timeout_seconds"] == timeout
                    and plan["known_hosts_sha256"] == digest(known) and plan["identity_sha256"] == digest(identity)
                    and plan["launch_plan_sha256"] == digest(encoded(launch))
                    and plan["launch_evidence_sha256"] == evidence, "collection_resume_context_mismatch")
            require([(h["id"], base) for h, base in selected] ==
                    [(e["id"], e["snapshot"]["base_commit"]) for e in plan["hosts"]], "collection_resume_selection_mismatch")
            pinned = plan["policy"] == PINNED_POLICY
            require(pinned == (selection["schema"] == PINNED_SPEC_SCHEMA), "collection_resume_selection_mismatch")
            if pinned:
                heads = {h["id"]: h["head_commit"] for h in selection["hosts"]}
                require(all(heads[e["id"]] == e["snapshot"]["head_commit"] for e in plan["hosts"]),
                        "collection_resume_selection_mismatch")
            recorded, artifacts, pending = collection_recovery_inventory(dest, plan, intent_raw)
            info = os.fstat(dest)
            directory_identity = [info.st_dev, info.st_ino]

            def guard():
                fleet.state_unchanged(source, launch, records)
                with fleet.directory_fd(output_dir.parent) as parent:
                    info = os.fstat(parent)
                    require([info.st_dev, info.st_ino] == plan["output_parent_identity"], "output_parent_changed")
                with fleet.directory_fd(output_dir, private=True) as current:
                    require(os.path.samestat(os.fstat(dest), os.fstat(current)), "collection_directory_changed")
                require(fleet.names_in(dest) == set(recorded), "collection_changed_during_recovery")
                for name, raw in recorded.items():
                    actual = read_bundle(dest, name) if name.endswith(".bundle") else fleet.read_at(dest, name)
                    require(actual == raw, "collection_changed_during_recovery")

            guard()
            resume_plan = {"schema": RESUME_SCHEMA, "policy": "verified-prefix-create-only-v1",
                           "execution_policy": POLICY,
                           "collection_plan_sha256": approval, "collection_identity": directory_identity,
                           "intent_sha256": digest(intent_raw),
                           "manifest_sha256": digest(recorded["manifest.json"]) if "manifest.json" in recorded else None,
                           "artifacts": [artifacts[e["id"]] for e in plan["hosts"] if e["id"] in artifacts],
                           "pending_hosts": pending}
            report = {"schema": SCHEMA, "status": "verified" if "manifest.json" in recorded else "resume_preview",
                      "plan": plan, "plan_sha256": approval, "resume_plan": resume_plan,
                      "resume_plan_sha256": digest(encoded(resume_plan)), "remote_read_only": True,
                      "network_access": False, "starts_agents": False, "sends_prompts": False,
                      "worktree_included": False, "task_completion_verified": False,
                      "collection_provenance_verified": False, "collection_resume_writes_started": False}
            report["revision_mode"] = "pinned" if pinned else "live_head"
            if resume_approval is None:
                return report, 0
            require(resume_approval == report["resume_plan_sha256"], "collection_resume_approval_mismatch")
            if "manifest.json" in recorded:
                return report, 0
            for (host, base), entry in zip(selected, plan["hosts"]):
                if host["id"] not in pending:
                    continue
                guard()
                report["network_access"] = True
                try:
                    _, bundle = observe(host, base, "collect_pinned" if pinned else "collect", invoke, entry["snapshot"])
                except (fleet.Refused, OSError, subprocess.SubprocessError) as exc:
                    guard()
                    report.update(status="partial",
                                  artifacts=[artifacts[e["id"]] for e in plan["hosts"] if e["id"] in artifacts],
                                  error={"id": host["id"], "code": str(exc) if isinstance(exc, fleet.Refused) else "remote_unavailable"})
                    return report, 1
                guard()
                name = host["id"] + ".bundle"
                RESUME_WRITES_STARTED = report["collection_resume_writes_started"] = True
                publish_bundle(dest, name, bundle)
                recorded[name] = bundle
                artifacts[host["id"]] = {"id": host["id"], "file": name, "bytes": len(bundle), "sha256": digest(bundle)}
            guard()
            ordered = [artifacts[e["id"]] for e in plan["hosts"]]
            manifest = {"schema": SCHEMA, "plan_sha256": approval, "artifacts": ordered}
            RESUME_WRITES_STARTED = report["collection_resume_writes_started"] = True
            fleet.publish(dest, "manifest.json", manifest)
            recorded["manifest.json"] = encoded(manifest)
            guard()
            verify_at(dest)
            guard()
            report.update(status="collected", artifacts=ordered)
            return report, 0


class LocalGit:
    """Bounded local plumbing, with no inherited Git environment or project hooks."""

    def __init__(self, repository, timeout):
        self.repository = repository
        self.deadline = time.monotonic() + timeout
        self.env = {"PATH": "/usr/bin:/bin", "LANG": "C", "LC_ALL": "C", "HOME": "/nonexistent",
                    "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
                    "GIT_TERMINAL_PROMPT": "0", "GIT_OPTIONAL_LOCKS": "0",
                    "GIT_NO_REPLACE_OBJECTS": "1", "GIT_GRAFT_FILE": "/dev/null",
                    "GIT_NO_LAZY_FETCH": "1", "GIT_ALLOW_PROTOCOL": ""}

    def run(self, args, data=b"", allowed=(0,), *, limit=fleet.LIMIT):
        require(type(limit) is int and 1 <= limit <= MAX_BUNDLE, "invalid_local_git_output_limit")
        require(time.monotonic() < self.deadline, "import_git_deadline")
        options = ["core.hooksPath=/dev/null", "core.fsmonitor=false", "core.attributesFile=/dev/null",
                   "diff.external=", "maintenance.auto=false", "gc.auto=0", "pack.threads=1",
                   "core.logAllRefUpdates=false"]
        argv = ["/usr/bin/git", "--no-pager", "-C", str(self.repository)]
        for option in options:
            argv += ["-c", option]
        # Anonymous input avoids shell interpolation, pipe deadlocks, and a
        # second pathname read of a bundle after its integrity was checked.
        with tempfile.TemporaryFile() as source:
            source.write(data)
            source.seek(0)
            process = subprocess.Popen([*argv, *args], env=self.env, stdin=source,
                                       stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                       start_new_session=True)
            output = bytearray()
            try:
                with selectors.DefaultSelector() as poll:
                    os.set_blocking(process.stdout.fileno(), False)
                    poll.register(process.stdout, selectors.EVENT_READ)
                    while poll.get_map() or process.poll() is None:
                        remaining = self.deadline - time.monotonic()
                        require(remaining > 0, "import_git_deadline")
                        for key, _ in poll.select(min(remaining, 0.05)):
                            chunk = os.read(key.fd, 65536)
                            if not chunk:
                                poll.unregister(key.fileobj)
                            require(len(output) + len(chunk) <= limit, "import_git_output_limit")
                            output.extend(chunk)
                        if not poll.get_map() and process.poll() is None:
                            time.sleep(0.01)
                require(process.returncode in allowed, "local_git_refused")
                return process.returncode, bytes(output)
            finally:
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                process.wait(timeout=5)
                process.stdout.close()

    def text(self, args):
        return self.run(args)[1].decode("utf-8", "strict").rstrip("\n")

    def verify_bundle(self, raw):
        # Give Git a seekable snapshot with independent stdin. Some Git versions
        # feed the remainder of a stdin bundle into their prerequisite walk.
        with tempfile.TemporaryFile() as snapshot:
            snapshot.write(raw)
            snapshot.flush()
            self.run(["bundle", "verify", fleet.private_snapshot_path(snapshot.fileno())])


@contextmanager
def import_source(path):
    """Keep the verified artifact bytes and recheck the complete collection."""
    with fleet.directory_fd(path, private=True) as fd:
        lock(fd)
        metadata = {name: fleet.read_at(fd, name) for name in ("intent.json", "manifest.json")}
        verified = verify_at(fd)
        bundles = {}
        for artifact in verified["artifacts"]:
            if artifact["file"] is not None:
                raw = read_bundle(fd, artifact["file"])
                require(len(raw) == artifact["bytes"] and digest(raw) == artifact["sha256"],
                        "collection_changed_during_import")
                bundles[artifact["file"]] = raw
        def guard():
            with fleet.directory_fd(path, private=True) as current:
                require(os.path.samestat(os.fstat(fd), os.fstat(current)), "collection_directory_changed")
            require(fleet.names_in(fd) == set(metadata) | set(bundles), "collection_changed_during_import")
            for name, raw in metadata.items():
                require(fleet.read_at(fd, name) == raw, "collection_changed_during_import")
            for name, raw in bundles.items():
                require(read_bundle(fd, name) == raw, "collection_changed_during_import")
        guard()
        yield verified, bundles, digest(encoded({k: digest(v) for k, v in metadata.items()})), guard
        guard()


def destination_state(git):
    require(git.text(["rev-parse", "--show-toplevel"]) == str(git.repository), "destination_root_mismatch")
    require(git.text(["rev-parse", "--is-shallow-repository"]) == "false", "destination_history_incomplete")
    # No network-on-demand objects or configured relaxations of object checks.
    for key in ("extensions.partialclone", r"^remote\..*\.promisor$", r"^fsck\."):
        code, raw = git.run(["config", "--get-regexp", key], allowed=(0, 1))
        require(code == 1 and not raw, "destination_configuration_not_supported")
    paths = {"repository": str(git.repository),
             "git_directory": git.text(["rev-parse", "--absolute-git-dir"]),
             "common_directory": git.text(["rev-parse", "--path-format=absolute", "--git-common-dir"]),
             "object_directory": git.text(["rev-parse", "--path-format=absolute", "--git-path", "objects"])}
    result = {}
    for name, path in paths.items():
        fleet.absolute_path(path)
        with fleet.directory_fd(path) as fd:
            info = os.fstat(fd)
            result[name] = {"path": path, "identity": [info.st_dev, info.st_ino]}
    require(not os.path.lexists(Path(paths["object_directory"]) / "info/alternates"),
            "borrowed_destination_objects_not_supported")
    result["object_format"] = git.text(["rev-parse", "--show-object-format"])
    require(result["object_format"] in ("sha1", "sha256"), "unsupported_destination_object_format")
    return result


def require_new_ref(git, ref):
    # A dangling symbolic ref is occupied too. Never follow it to a user ref.
    code, _ = git.run(["symbolic-ref", "--quiet", ref], allowed=(0, 1))
    require(code == 1, "review_ref_already_exists")
    code, _ = git.run(["show-ref", "--verify", "--quiet", ref], allowed=(0, 1))
    require(code == 1, "review_ref_already_exists")
    _, head = git.run(["symbolic-ref", "--quiet", "HEAD"], allowed=(0, 1))
    require(head.rstrip(b"\n") != ref.encode(), "review_ref_is_current_head")


def check_imported_history(git, entry):
    snap = entry["snapshot"]
    base, head = snap["base_commit"], snap["head_commit"]
    require(git.text(["cat-file", "-t", head]) == "commit", "imported_head_not_commit")
    git.run(["merge-base", "--is-ancestor", base, head])
    require(git.text(["rev-list", "--count", base + ".." + head, "--"]) == str(snap["commit_count"]),
            "imported_commit_count_mismatch")
    raw = git.run(["diff", "--no-ext-diff", "--no-textconv", "--no-renames", "--name-only", "-z",
                   base, head, "--"])[1]
    expected = b"".join(p.encode() + b"\0" for p in snap["net_changed_paths"])
    require(raw == expected, "imported_changed_paths_mismatch")
    # Walk all reachable objects, not just commits/trees appearing in a net diff.
    git.run(["rev-list", "--objects", "--quiet", "--missing=error", head, "--"])


def review_ref_value(git, ref):
    code, _ = git.run(["symbolic-ref", "--quiet", ref], allowed=(0, 1))
    if code == 0:
        return "symbolic"
    code, raw = git.run(["show-ref", "--verify", ref], allowed=(0, 1, 128))
    if code != 0:
        # --quiet distinguishes a missing ref from malformed/broken ref data;
        # a non-quiet missing ref can return 128 on supported Git versions.
        missing, _ = git.run(["show-ref", "--verify", "--quiet", ref], allowed=(0, 1))
        require(missing == 1, "review_ref_changed_during_check")
        return None
    parts = raw.rstrip(b"\n").split(b" ")
    require(len(parts) == 2 and parts[1] == ref.encode(), "invalid_review_ref")
    value = parts[0].decode("ascii", "strict")
    require(oid(value), "invalid_review_ref")
    return value


def check_review_refs(git, entries, refs):
    """Compare existing refs and history only; absence never authorizes a retry."""
    by_id = {r["id"]: r for r in refs}
    rows, observed = [], {}
    for entry in entries:
        reference = by_id.get(entry["id"])
        row = {"id": entry["id"], "ref": reference["ref"] if reference else None,
               "head_commit": entry["snapshot"]["head_commit"], "status": "unconfirmed"}
        try:
            if reference:
                value = review_ref_value(git, reference["ref"])
                observed[reference["ref"]] = value
                row["status"] = ("missing" if value is None else "symbolic" if value == "symbolic"
                                 else "matched" if value == reference["head_commit"] else "different")
                if row["status"] != "matched":
                    rows.append(row)
                    continue
            check_imported_history(git, entry)
            row["status"] = "matched" if reference else "unchanged"
        except (fleet.Refused, OSError, subprocess.SubprocessError) as exc:
            row.update(status="unconfirmed", code=str(exc) if isinstance(exc, fleet.Refused) else "local_git_unavailable")
        rows.append(row)
    # Detect refs changed during the multi-ref observation. This is not a lock
    # against noncooperating Git writers or a point-in-time transaction snapshot.
    for row in rows:
        if row["ref"] in observed:
            try:
                require(review_ref_value(git, row["ref"]) == observed[row["ref"]], "review_ref_changed_during_check")
            except (fleet.Refused, OSError, subprocess.SubprocessError):
                row.update(status="unconfirmed", code="review_ref_changed_or_unavailable")
    return rows


def import_collection(path, repository, name, hosts, timeout, approval=None, *, check=False):
    global IMPORT_STARTED
    IMPORT_STARTED = False
    require(sys.platform == "linux" and os.geteuid() != 0 and os.getuid() == os.geteuid()
            and not os.environ.get("SUDO_USER"), "import_as_repository_owner_without_sudo")
    require(type(timeout) is int and 1 <= timeout <= 600, "invalid_import_timeout")
    require(fleet.matches(r"[a-z][a-z0-9_-]{0,63}", name), "invalid_review_name")
    require(approval is None or fleet.matches(r"[0-9a-f]{64}", approval), "invalid_import_approval")
    require(type(check) is bool and (not check or approval is not None), "check_requires_original_import_digest")
    require(type(hosts) is list and len(set(hosts)) == len(hosts)
            and all(fleet.matches(r"[a-z][a-z0-9_-]{0,63}", h) for h in hosts), "invalid_import_hosts")
    path, repository = (Path(fleet.absolute_path(str(Path(os.path.abspath(p))))) for p in (path, repository))
    with import_source(path) as (source, bundles, evidence, guard), fleet.directory_fd(repository):
        git = LocalGit(repository, timeout)
        destination = destination_state(git)
        entries = [e for e in source["hosts"] if not hosts or e["id"] in hosts]
        require(entries and (not hosts or len(entries) == len(hosts)), "unknown_import_host")
        artifacts = {a["id"]: a for a in source["artifacts"]}
        refs = [{"id": e["id"], "ref": "refs/acfs/fleet/" + name + "/" + e["id"],
                 "head_commit": e["snapshot"]["head_commit"]}
                for e in entries if e["snapshot"]["commit_count"]]
        plan = {"schema": IMPORT_SCHEMA, "policy": "new-review-refs-strict-git-v1",
                "collection_directory": str(path), "collection_evidence_sha256": evidence,
                "collection_plan_sha256": source["plan_sha256"], "destination": destination,
                "name": name, "hosts": entries, "artifacts": [artifacts[e["id"]] for e in entries],
                "refs": refs, "timeout_seconds": timeout}
        plan_sha = digest(encoded(plan))
        require(approval is None or approval == plan_sha, "import_approval_mismatch")
        # Lock the shared Git directory, so linked worktrees cooperate too.
        with fleet.directory_fd(destination["common_directory"]["path"]) as dest:
            lock(dest)
            require(destination_state(git) == destination, "destination_changed")
            if check:
                require(all(e["snapshot"]["object_format"] == destination["object_format"] for e in entries),
                        "import_object_format_mismatch")
                rows = check_review_refs(git, entries, refs)
                guard()
                require(destination_state(git) == destination, "destination_changed")
                matched = all(row["status"] in ("matched", "unchanged") for row in rows)
                return {"schema": IMPORT_SCHEMA, "status": "matched" if matched else "attention",
                        "plan_sha256": plan_sha, "read_only": True, "network_access": False,
                        "changes_checkout": False, "runs_project_code": False, "import_started": False,
                        "task_completion_verified": False, "import_provenance_verified": False, "hosts": rows}
            for row in refs:
                require_new_ref(git, row["ref"])
            for entry in entries:
                snap, artifact = entry["snapshot"], artifacts[entry["id"]]
                require(snap["object_format"] == destination["object_format"], "import_object_format_mismatch")
                require(git.text(["cat-file", "-t", snap["base_commit"]]) == "commit", "destination_base_missing")
                if artifact["file"]:
                    # Verify every bundle prerequisite before writing any pack.
                    git.verify_bundle(bundles[artifact["file"]])
            guard()
            report = {"schema": IMPORT_SCHEMA, "status": "preview", "plan": plan, "plan_sha256": plan_sha,
                      "network_access": False, "changes_checkout": False, "runs_project_code": False,
                      "task_completion_verified": False, "import_started": False}
            if approval is None:
                return report
            for entry in entries:
                guard()
                require(destination_state(git) == destination, "destination_changed")
                artifact = artifacts[entry["id"]]
                if artifact["file"]:
                    IMPORT_STARTED = report["import_started"] = True
                    pack = bundles[artifact["file"]].partition(b"\n\n")[2]
                    git.run(["index-pack", "--stdin", "--fix-thin", "--strict", "--threads=1",
                             "--max-input-size=" + str(MAX_BUNDLE), "--keep=acfs-fleet-import:" + plan_sha], pack)
                check_imported_history(git, entry)
            guard()
            require(destination_state(git) == destination, "destination_changed")
            for row in refs:
                require_new_ref(git, row["ref"])
            if refs:
                # No existing refs are updated, and symbolic refs cannot redirect
                # a creation. The transaction prepares the whole set together.
                transaction = "start\n" + "".join("create " + r["ref"] + " " + r["head_commit"] + "\n" for r in refs)
                git.run(["update-ref", "--no-deref", "--stdin"], (transaction + "prepare\ncommit\n").encode())
            report["status"] = "imported" if refs else "noop"
            return report


def import_main(args):
    parser = argparse.ArgumentParser(description="Import an offline collection into new review refs; never checkout or merge",
                                     allow_abbrev=False)
    parser.add_argument("--import", dest="collection", required=True)
    parser.add_argument("--repository", required=True, help="Trusted existing local worktree containing the base history")
    parser.add_argument("--name", required=True, help="New review namespace: refs/acfs/fleet/NAME/HOST")
    parser.add_argument("--host", action="append", default=[], help="Select host IDs; default all, original order retained")
    parser.add_argument("--timeout", type=int, default=90, help="Combined Git subprocess budget, 1..600 seconds")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--apply", action="store_true")
    action.add_argument("--check", action="store_true", help="Inspect exact review refs without importing; requires original import digest")
    parser.add_argument("--accept-plan")
    options = parser.parse_args(args)
    require((options.apply or options.check) == (options.accept_plan is not None), "import_requires_exact_approval")
    report = import_collection(options.collection, options.repository, options.name, options.host,
                               options.timeout, options.accept_plan, check=options.check)
    print(encoded(report).decode(), end="")
    return 1 if report["status"] == "attention" else 0


def integration_paths(raw):
    require(not raw or raw.endswith(b"\0"), "invalid_integration_paths")
    paths = [p.decode("utf-8", "strict") for p in raw[:-1].split(b"\0")] if raw else []
    require(len(paths) <= 4096 and len(set(paths)) == len(paths)
            and all(0 < len(p) <= 4096 and not p.startswith("/")
                    and all(c not in ("", ".", "..") for c in p.split("/")) for p in paths),
            "integration_path_limit_or_invalid_path")
    return paths


def builtin_merge_attributes(git, commit):
    """Resolve attribute macros with Git, not a home-grown .gitattributes parser.

    Only the disposable bare repository's index is used. No project checkout,
    destination index, global attributes or configured external driver is read.
    """
    git.run(["read-tree", commit])
    paths = git.run(["ls-files", "-z"])[1]
    raw = git.run(["check-attr", "--cached", "-z", "--stdin", "merge"], paths, limit=MAX_BUNDLE)[1]
    fields = raw.split(b"\0")
    require(fields[-1] == b"" and (len(fields) - 1) % 3 == 0, "invalid_merge_attributes")
    require(all(fields[i + 1] == b"merge" and fields[i + 2] in
                (b"set", b"unset", b"unspecified", b"text", b"binary", b"union")
                for i in range(0, len(fields) - 1, 3)), "external_merge_driver_not_supported")


def resolution_specification(value, evidence, entries):
    """Explicit replacement bytes, never shell commands or mutable Git refs."""
    if value is None:
        return None
    value = decode(encoded(value))  # Bound input size/depth and detach caller data.
    require(type(value) is dict and set(value) == {"schema", "collection_evidence_sha256", "steps"}
            and value["schema"] == RESOLUTIONS_SCHEMA
            and value["collection_evidence_sha256"] == evidence, "invalid_resolution_collection")
    steps = value["steps"]
    require(type(steps) is list and 1 <= len(steps) <= len(entries), "invalid_resolution_steps")
    hosts, seen = {e["id"]: e for e in entries}, set()
    for step in steps:
        require(type(step) is dict and set(step) == {"id", "previous_commit", "head_commit", "conflict_tree", "changes"}
                and fleet.matches(r"[a-z][a-z0-9_-]{0,63}", step["id"])
                and step["id"] in hosts and step["id"] not in seen, "unknown_or_duplicate_resolution_host")
        seen.add(step["id"])
        snap = hosts[step["id"]]["snapshot"]
        require(all(oid(step[k]) and len(step[k]) == len(snap["head_commit"])
                    for k in ("previous_commit", "head_commit", "conflict_tree"))
                and step["head_commit"] == snap["head_commit"], "invalid_resolution_objects")
        changes, paths = step["changes"], set()
        require(type(changes) is list and len(changes) <= 4096, "resolution_change_limit")
        for change in changes:
            require(type(change) is dict and type(change.get("mode")) is str
                    and change["mode"] in ("delete", "100644", "100755", "120000"), "invalid_resolution_mode")
            fields = {"path", "mode"} if change["mode"] == "delete" else {"path", "mode", "content_base64"}
            require(set(change) == fields and type(change["path"]) is str
                    and 0 < len(change["path"]) <= 4096 and "\0" not in change["path"]
                    and not change["path"].startswith("/")
                    and all(c not in ("", ".", "..", ".git") for c in change["path"].split("/"))
                    and change["path"] not in paths, "invalid_or_duplicate_resolution_path")
            paths.add(change["path"])
            if change["mode"] != "delete":
                text = change["content_base64"]
                require(type(text) is str and text.isascii(), "invalid_resolution_content")
                try:
                    raw = base64.b64decode(text, validate=True)
                except (ValueError, binascii.Error):
                    raise fleet.Refused("invalid_resolution_content") from None
                require(base64.b64encode(raw).decode() == text, "noncanonical_resolution_content")
        # Equivalent change/host orderings must produce the same reviewed plan.
        changes.sort(key=lambda c: c["path"].encode())
    steps.sort(key=lambda s: s["id"])
    return value


def resolve_conflict(git, row, step):
    """Apply reviewed bytes only to the scratch index, preserving all other paths."""
    require(all(step[k] == row[k] for k in ("previous_commit", "head_commit", "conflict_tree")),
            "resolution_conflict_changed")
    changes = step["changes"]
    paths = {c["path"] for c in changes}
    require(set(row["conflicted_paths"]) <= paths, "resolution_missing_conflicted_path")
    git.run(["read-tree", row["conflict_tree"]])
    removals, additions, projected = [], [], []
    zero = "0" * len(step["head_commit"])
    for change in changes:
        path, mode = change["path"], change["mode"]
        # Clear every explicitly edited entry first to support file/directory
        # transitions independent of input order. No working file is removed.
        removals.append(("0 " + zero + "\t" + path).encode() + b"\0")
        record = {"path": path, "mode": mode}
        if mode != "delete":
            raw = base64.b64decode(change["content_base64"], validate=True)
            blob = git.run(["hash-object", "-w", "--stdin"], raw)[1].decode().strip()
            require(oid(blob), "invalid_resolution_blob")
            additions.append((mode + " " + blob + "\t" + path).encode() + b"\0")
            record.update(blob=blob, bytes=len(raw), sha256=digest(raw))
        projected.append(record)
    if changes:
        git.run(["update-index", "-z", "--index-info"], b"".join(removals + additions))
    tree = git.text(["write-tree"])
    actual = {}
    index = git.run(["ls-files", "--stage", "-z"])[1]
    require(not index or index.endswith(b"\0"), "invalid_resolution_index")
    for item in index[:-1].split(b"\0") if index else []:
        metadata, separator, path = item.partition(b"\t")
        fields = metadata.split()
        require(separator and len(fields) == 3 and fields[2] == b"0", "invalid_resolution_index")
        actual[path.decode("utf-8", "strict")] = (fields[0].decode(), fields[1].decode())
    for record in projected:
        expected = None if record["mode"] == "delete" else (record["mode"], record["blob"])
        require(actual.get(record["path"]) == expected, "resolution_index_did_not_apply_exactly")
    changed = integration_paths(git.run(["diff", "--no-ext-diff", "--no-textconv", "--no-renames",
                                        "--name-only", "-z", row["conflict_tree"], tree, "--"])[1])
    require(set(changed) <= paths, "resolution_changed_unlisted_path")
    # New attributes may not introduce external merge drivers for later hosts.
    builtin_merge_attributes(git, tree)
    git.run(["read-tree", "--empty"])
    row.update(resolution_sha256=digest(encoded(step)), resolution_changes=projected,
               resolved_tree=tree)
    return tree


def merge_candidate(git, entries, onto, evidence, resolutions=None):
    """Merge in original host order; never use a conflicted tree as a parent."""
    current = onto
    selected = {s["id"]: s for s in resolutions["steps"]} if resolutions else {}
    rows = [{"id": e["id"], "head_commit": e["snapshot"]["head_commit"], "status": "not_attempted"}
            for e in entries]
    for row, entry in zip(rows, entries):
        head = entry["snapshot"]["head_commit"]
        row["previous_commit"] = current
        resolution = selected.get(row["id"])
        if entry["snapshot"]["commit_count"] == 0:
            require(resolution is None, "resolution_for_nonconflicting_host")
            row.update(status="unchanged", result_commit=current)
            continue
        if git.run(["merge-base", "--is-ancestor", head, current], allowed=(0, 1))[0] == 0:
            require(resolution is None, "resolution_for_nonconflicting_host")
            row.update(status="already_contained", result_commit=current)
            continue
        if git.run(["merge-base", "--is-ancestor", current, head], allowed=(0, 1))[0] == 0:
            require(resolution is None, "resolution_for_nonconflicting_host")
            current = head
            row.update(status="fast_forward", result_commit=current)
            continue
        # merge-tree --write-tree arrived in Git 2.38. Ubuntu 22.04 ships 2.34,
        # where it would only fail as an unexplained local_git_refused.
        version = git.text(["--version"]).removeprefix("git version ").split(".")
        require(tuple(int(part) for part in version[:2]) >= (2, 38), "integration_requires_git_2_38")
        code, raw = git.run(["merge-tree", "--write-tree", "--name-only", "-z", "--no-messages",
                             current, head], allowed=(0, 1))
        tree, separator, conflicts = raw.partition(b"\0")
        require(separator and oid(tree.decode("ascii", "strict")), "invalid_merge_tree_response")
        paths = integration_paths(conflicts)
        tree = tree.decode()
        if code == 1:
            # Some logical conflicts have no unmerged file entries. The exit
            # status is authoritative; an empty path list is NOT a clean merge.
            row.update(status="conflict", conflicted_paths=paths, conflict_tree=tree)
            if resolution is None:
                return {"status": "conflict", "steps": rows, "candidate_commit": None, "candidate_tree": None}
            tree = resolve_conflict(git, row, resolution)
        else:
            require(resolution is None, "resolution_for_nonconflicting_host")
            require(not paths, "contradictory_merge_tree_response")
        dates = [git.text(["show", "--no-patch", "--format=%ct", parent]) for parent in (current, head)]
        require(all(fleet.matches(r"[0-9]{1,12}", d) for d in dates), "unsupported_parent_timestamp")
        timestamp = str(max(int(d) for d in dates) + 1) + " +0000"
        git.env.update(GIT_AUTHOR_NAME="ACFS Fleet Integration", GIT_COMMITTER_NAME="ACFS Fleet Integration",
                       GIT_AUTHOR_EMAIL="acfs-fleet@localhost", GIT_COMMITTER_EMAIL="acfs-fleet@localhost",
                       GIT_AUTHOR_DATE=timestamp, GIT_COMMITTER_DATE=timestamp)
        message = "ACFS fleet integration: " + entry["id"] + "\n\nCollection evidence: " + evidence + "\n"
        if resolution is not None:
            # Bind only this step, not the whole specification: later steps
            # reference this commit, so hashing them here would be circular.
            message += "Reviewed resolution: " + row["resolution_sha256"] + "\n"
        current = git.run(["commit-tree", tree, "-p", current, "-p", head], message.encode())[1].decode().strip()
        require(oid(current), "invalid_integration_commit")
        row.update(status="resolved" if resolution is not None else "merged", result_commit=current)
    tree = git.text(["rev-parse", "--verify", current + "^{tree}"])
    paths = integration_paths(git.run(["diff", "--no-ext-diff", "--no-textconv", "--no-renames",
                                       "--name-only", "-z", onto, current, "--"])[1])
    return {"status": "clean", "steps": rows, "candidate_commit": current,
            "candidate_tree": tree, "net_changed_paths": paths}


def verify_candidate_history(git, plan):
    result = plan["result"]
    candidate = result["candidate_commit"]
    require(git.text(["cat-file", "-t", candidate]) == "commit", "integration_candidate_not_commit")
    # Check the actual object bytes, not just the advertised ref/OID or the
    # pathname of an existing loose object. This is not a full repository fsck.
    raw = git.run(["cat-file", "commit", candidate], limit=MAX_BUNDLE)[1]
    object_bytes = b"commit " + str(len(raw)).encode() + b"\0" + raw
    require(hashlib.new(plan["destination"]["object_format"], object_bytes).hexdigest() == candidate,
            "integration_candidate_object_mismatch")
    require(git.text(["rev-parse", "--verify", candidate + "^{tree}"]) == result["candidate_tree"],
            "integration_candidate_tree_mismatch")
    git.run(["rev-list", "--objects", "--quiet", "--missing=error", candidate, "--"])
    for parent in [plan["onto_commit"], *(e["snapshot"]["head_commit"] for e in plan["hosts"])]:
        git.run(["merge-base", "--is-ancestor", parent, candidate])
    paths = integration_paths(git.run(["diff", "--no-ext-diff", "--no-textconv", "--no-renames",
                                       "--name-only", "-z", plan["onto_commit"], candidate, "--"])[1])
    require(paths == result["net_changed_paths"], "integration_candidate_paths_mismatch")


def publish_integration(git, scratch, plan, bundles, artifacts, guard):
    """Copy approved objects, then create only the new candidate ref.

    No source review ref is followed: input heads come from the verified
    collection. Failures may leave objects, but never authorize overwriting refs.
    """
    global INTEGRATION_WRITES_STARTED
    candidate = plan["result"]["candidate_commit"]
    if candidate == plan["onto_commit"]:
        return False
    guard()
    require_new_ref(git, plan["ref"])
    keep = "--keep=acfs-fleet-integration:" + digest(encoded(plan))
    # Preserve the collection's bounded per-host packs. Combining every source
    # history into one giant transfer would multiply the existing bundle limit.
    for entry in plan["hosts"]:
        artifact = artifacts[entry["id"]]
        guard()
        if artifact["file"]:
            INTEGRATION_WRITES_STARTED = True
            pack = bundles[artifact["file"]].partition(b"\n\n")[2]
            git.run(["index-pack", "--stdin", "--fix-thin", "--strict", "--threads=1",
                     "--max-input-size=" + str(MAX_BUNDLE), keep], pack)
        check_imported_history(git, entry)
    if any(step["status"] in ("merged", "resolved") for step in plan["result"]["steps"]):
        # Transfer only synthesized merge objects after all source objects exist.
        revisions = candidate + "\n^" + plan["onto_commit"] + "\n"
        revisions += "".join("^" + e["snapshot"]["head_commit"] + "\n" for e in plan["hosts"])
        pack = scratch.run(["pack-objects", "--stdout", "--revs", "--thin", "--delta-base-offset"],
                           revisions.encode(), limit=MAX_BUNDLE)[1]
        guard()
        INTEGRATION_WRITES_STARTED = True
        git.run(["index-pack", "--stdin", "--fix-thin", "--strict", "--threads=1",
                 "--max-input-size=" + str(MAX_BUNDLE), keep], pack)
    guard()
    verify_candidate_history(git, plan)
    require_new_ref(git, plan["ref"])
    transaction = ("start\ncreate " + plan["ref"] + " " + candidate + "\nprepare\ncommit\n").encode()
    INTEGRATION_WRITES_STARTED = True
    git.run(["update-ref", "--no-deref", "--stdin"], transaction)
    guard()
    require(review_ref_value(git, plan["ref"]) == candidate, "integration_candidate_changed_after_publication")
    return True


def inspect_integration(git, plan):
    """Observe the expected result, without repairing refs or importing objects."""
    reference = plan["ref"]
    candidate = plan["result"]["candidate_commit"]
    noop = candidate == plan["onto_commit"]
    row = {"ref": reference, "expected_commit": None if noop else candidate, "status": "unconfirmed"}
    try:
        value = review_ref_value(git, reference)
        if value is None:
            row["status"] = "unchanged" if noop else "missing"
        elif value == "symbolic":
            row["status"] = "symbolic"
        else:
            row["observed_commit"] = value
            row["status"] = "matched" if not noop and value == candidate else "different"
        if row["status"] in ("matched", "unchanged"):
            for entry in plan["hosts"]:
                check_imported_history(git, entry)
            verify_candidate_history(git, plan)
        require(review_ref_value(git, reference) == value, "integration_ref_changed_during_check")
    except (fleet.Refused, OSError, subprocess.SubprocessError) as exc:
        row.update(status="unconfirmed", code=str(exc) if isinstance(exc, fleet.Refused) else "local_git_unavailable")
    return row


def integrate_collection(path, repository, onto, name, hosts, timeout, approval=None, *, check=False, resolutions=None):
    global INTEGRATION_SCRATCH, INTEGRATION_WRITES_STARTED
    INTEGRATION_SCRATCH = None
    INTEGRATION_WRITES_STARTED = False
    require(sys.platform == "linux" and os.geteuid() != 0 and os.getuid() == os.geteuid()
            and not os.environ.get("SUDO_USER"), "integrate_as_repository_owner_without_sudo")
    require(oid(onto), "integration_requires_full_onto_commit")
    require(fleet.matches(r"[a-z][a-z0-9_-]{0,63}", name), "invalid_integration_name")
    require(type(timeout) is int and 1 <= timeout <= 600, "invalid_integration_timeout")
    require(approval is None or fleet.matches(r"[0-9a-f]{64}", approval), "invalid_integration_approval")
    require(type(check) is bool and (not check or approval is not None), "integration_check_requires_original_digest")
    require(type(hosts) is list and all(fleet.matches(r"[a-z][a-z0-9_-]{0,63}", h) for h in hosts)
            and len(set(hosts)) == len(hosts), "invalid_integration_hosts")
    path, repository = (Path(fleet.absolute_path(str(Path(os.path.abspath(p))))) for p in (path, repository))
    with import_source(path) as (source, bundles, evidence, guard), fleet.directory_fd(repository):
        git = LocalGit(repository, timeout)
        destination = destination_state(git)
        with fleet.directory_fd(destination["common_directory"]["path"]) as dest:
            lock(dest)
            require(destination_state(git) == destination, "destination_changed")
            entries = [e for e in source["hosts"] if not hosts or e["id"] in hosts]
            require(entries and (not hosts or len(entries) == len(hosts)), "unknown_integration_host")
            resolutions = resolution_specification(resolutions, evidence, entries)
            reference = "refs/acfs/integrations/" + name
            if not check:
                require_new_ref(git, reference)
            require(git.text(["cat-file", "-t", onto]) == "commit", "integration_target_not_commit")
            artifacts = {a["id"]: a for a in source["artifacts"]}
            for entry in entries:
                snap = entry["snapshot"]
                require(snap["object_format"] == destination["object_format"], "integration_object_format_mismatch")
                git.run(["merge-base", "--is-ancestor", snap["base_commit"], onto])
                artifact = artifacts[entry["id"]]
                if artifact["file"]:
                    git.verify_bundle(bundles[artifact["file"]])
            guard()
            # All writes before approval are confined to a new private scratch
            # repository. Retain it for inspection, including on interruption.
            root = Path(tempfile.mkdtemp(prefix="acfs-fleet-integration-", dir="/tmp"))
            INTEGRATION_SCRATCH = str(root)
            scratch = LocalGit(root, timeout)
            scratch.deadline = git.deadline
            scratch.env["GIT_ATTR_NOSYSTEM"] = "1"
            scratch.run(["init", "--bare", "--template=", "--initial-branch=acfs-scratch",
                         "--object-format=" + destination["object_format"]])
            with fleet.directory_fd(root / "objects/info") as info:
                publish_bundle(info, "alternates", (destination["object_directory"]["path"] + "\n").encode())
            for entry in entries:
                artifact = artifacts[entry["id"]]
                if artifact["file"]:
                    pack = bundles[artifact["file"]].partition(b"\n\n")[2]
                    scratch.run(["index-pack", "--stdin", "--fix-thin", "--strict", "--threads=1",
                                 "--max-input-size=" + str(MAX_BUNDLE)], pack)
                check_imported_history(scratch, entry)
            for commit in dict.fromkeys([onto, *[e["snapshot"]["head_commit"] for e in entries]]):
                builtin_merge_attributes(scratch, commit)
            scratch.run(["read-tree", "--empty"])
            result = (merge_candidate(scratch, entries, onto, evidence) if resolutions is None else
                      merge_candidate(scratch, entries, onto, evidence, resolutions))
            guard()
            require(destination_state(git) == destination, "destination_changed")
            if not check:
                require_new_ref(git, reference)
            plan = {"schema": INTEGRATION_SCHEMA, "policy": "builtin-sequential-merge-tree-v1",
                    "collection_directory": str(path), "collection_evidence_sha256": evidence,
                    "collection_plan_sha256": source["plan_sha256"], "destination": destination,
                    "git_version": scratch.text(["--version"]), "onto_commit": onto, "ref": reference,
                    "hosts": entries, "timeout_seconds": timeout, "result": result}
            if resolutions is not None:
                plan.update(policy="builtin-sequential-merge-tree-reviewed-resolutions-v2",
                            resolution_spec_sha256=digest(encoded(resolutions)))
            require(len(encoded(plan)) <= fleet.LIMIT, "integration_plan_size_limit")
            report = {"schema": INTEGRATION_SCHEMA, "status": "preview" if result["status"] == "clean" else "conflict",
                    "plan": plan, "plan_sha256": digest(encoded(plan)) if result["status"] == "clean" else None,
                    "scratch_directory": str(root), "destination_writes_started": False,
                    "network_access": False, "changes_checkout": False, "runs_project_code": False,
                    "task_completion_verified": False, "candidate_published": False}
            if approval is None:
                return report
            require(result["status"] == "clean" and approval == report["plan_sha256"], "integration_approval_mismatch")
            def destination_guard():
                guard()
                require(destination_state(git) == destination, "destination_changed")
            if check:
                candidate = inspect_integration(git, plan)
                destination_guard()
                report.update(status="matched" if candidate["status"] in ("matched", "unchanged") else "attention",
                              candidate=candidate, destination_read_only=True, integration_provenance_verified=False)
                return report
            published = publish_integration(git, scratch, plan, bundles, artifacts, destination_guard)
            report.update(status="integrated" if published else "noop", candidate_published=published,
                          destination_writes_started=INTEGRATION_WRITES_STARTED)
            return report


def integration_main(args):
    parser = argparse.ArgumentParser(description="Assess an offline collection as a combined integration candidate",
                                     allow_abbrev=False)
    parser.add_argument("--integrate", dest="collection", required=True)
    parser.add_argument("--repository", required=True)
    parser.add_argument("--onto", required=True, help="Exact full target commit ID; never a moving branch name")
    parser.add_argument("--name", required=True, help="New candidate namespace: refs/acfs/integrations/NAME")
    parser.add_argument("--host", action="append", default=[])
    parser.add_argument("--resolutions", help="Private reviewed JSON replacement bytes for exact reproduced conflicts")
    parser.add_argument("--timeout", type=int, default=90)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--apply", action="store_true", help="Publish the approved clean candidate; never update HEAD or existing refs")
    action.add_argument("--check", action="store_true", help="Check the original candidate without writing destination objects or refs")
    parser.add_argument("--accept-plan", help="Exact integration plan digest, not collection or import approval")
    options = parser.parse_args(args)
    require((options.apply or options.check) == (options.accept_plan is not None), "integration_requires_exact_approval")
    report = integrate_collection(options.collection, options.repository, options.onto,
                                  options.name, options.host, options.timeout, options.accept_plan, check=options.check,
                                  resolutions=decode(fleet.read_input(options.resolutions)) if options.resolutions else None)
    print(encoded(report).decode(), end="")
    return 1 if report["status"] in ("conflict", "attention") else 0


def main(arguments=None):
    args = list(sys.argv[1:] if arguments is None else arguments)
    if "--pin-preview" in args:
        return pin_main(args)
    if "--integrate" in args:
        return integration_main(args)
    if "--import" in args:
        return import_main(args)
    if args[:1] == ["--verify"]:
        require(len(args) == 2, "verify_requires_only_collection_directory")
        print(encoded(verify(args[1])).decode(), end="")
        return 0
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False,
                                     epilog="Freeze reviewed ranges: --pin-preview PREVIEW.json --accept-plan SHA256. "
                                            "Offline review import: --import COLLECTION --repository DIR --name NAME [--apply --accept-plan SHA256]")
    parser.add_argument("--launch-state", required=True)
    parser.add_argument("--bases", required=True, help="Private selection: v1 live HEAD, or v2 exact base/head commits")
    parser.add_argument("--known-hosts", required=True)
    parser.add_argument("--identity-file", required=True)
    parser.add_argument("--output-dir", required=True, help="New private artifact directory; never an existing project")
    parser.add_argument("--timeout", type=int, default=90, help="Per-host operation deadline, 1..600 seconds")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--collect", action="store_true", help="Save reviewed committed changes; no local import or merge")
    action.add_argument("--resume", action="store_true", help="Inspect retained collection offline; append missing bundles only with --accept-resume")
    parser.add_argument("--accept-plan", help="Exact collection preview digest")
    parser.add_argument("--accept-resume", help="Exact offline resume preview digest; requires --resume and original --accept-plan")
    options = parser.parse_args(args)
    require((options.collect or options.resume) == (options.accept_plan is not None), "collection_requires_exact_approval")
    require(options.resume or options.accept_resume is None, "resume_approval_requires_resume")
    known = fleet.read_input(options.known_hosts, private=False)
    identity = fleet.read_input(options.identity_file)
    operation = resume_collection if options.resume else execute
    extra = {"resume_approval": options.accept_resume} if options.resume else {}
    result, code = operation(options.launch_state, decode(fleet.read_input(options.bases)), known, identity,
                             options.output_dir, options.timeout, options.accept_plan,
                             transport(known, identity, options.timeout), **extra)
    print(encoded(result).decode(), end="")
    return code


def cli():
    def stop(signum, _frame):
        raise fleet.Interrupted(signum)
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, stop)
    try:
        return main()
    except (fleet.Refused, OSError, ValueError, subprocess.SubprocessError, fleet.Interrupted) as exc:
        print(encoded({"schema": SCHEMA, "status": "error", "remote_read_only": True,
                       "collection_resume_writes_started": RESUME_WRITES_STARTED,
                       "import_started": IMPORT_STARTED,
                       "integration_scratch": INTEGRATION_SCRATCH,
                       "integration_writes_started": INTEGRATION_WRITES_STARTED,
                       "code": str(exc) if isinstance(exc, fleet.Refused) else "collection_io_or_process_failure"}).decode(), end="")
        return 128 + exc.signum if isinstance(exc, fleet.Interrupted) else 2


if __name__ == "__main__":
    sys.exit(cli())
