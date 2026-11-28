#!/usr/bin/env bash
# claude-code-web-setup.sh - prebuilt ACFS tools for cloud agent environments
#
# A lightweight, alternate ACFS install path for the disposable VMs behind
# Claude Code cloud sessions (claude.ai/code). install.sh provisions a
# long-lived VPS: a target user, shell theming, an optional Ubuntu upgrade,
# systemd services. None of that fits a cloud session VM, which runs as root,
# already ships Rust/Go/Bun/uv, and is snapshotted after its setup script
# runs. This script installs only prebuilt, hash-pinned flywheel bundles from
# the public mirror. It never runs upstream installers or builds from source.
#
# Use it as the environment's "Setup script" (environment settings dialog):
#
#   #!/bin/bash
#   (
#   acfs_cloud_setup="$(curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 5 --max-time 20 -A 'acfs (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)' -H 'Accept-Encoding: identity' https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/main/scripts/claude-code-web-setup.sh)" || { printf '%s\n' 'ACFS cloud bootstrap download failed; tools were not installed. Check network access and retry.' >&2; exit 0; }
#   printf '%s\n' "$acfs_cloud_setup" | bash
#   )
#
# or paste this whole file into the field. Network access "Full" is recommended
# (or Custom allowing raw.githubusercontent.com and downloads.agent-flywheel.com).
# Locked-down networks retain existing tools and report unavailable downloads.
#
# Repository owners can separately run --install-codex-guidance from a Git
# checkout to add a portable reference to the tool guide without installing tools.
#
# Contract with the cloud environment
# (https://code.claude.com/docs/en/cloud-environments#setup-scripts):
#   - Default setup exits 0 so a missing tool does not prevent session startup.
#     Required setup returns failure when any selected tool or the guide fails.
#   - Installers run in parallel under a per-installer timeout so the whole
#     run stays under the ~5 minute limit for the environment to be cached.
#   - Leaves nothing running: background processes do not survive the
#     snapshot, so Agent Mail is registered as a stdio MCP server that Claude
#     Code spawns itself instead of an HTTP daemon.
#   - Writes a managed block into ~/.claude/CLAUDE.md, which cloud sessions
#     load as user instructions, listing what was installed and how to use it.
#
# Environment overrides (all optional):
#   ACFS_CLOUD_AGENT     claude (default), codex or generic; selects the guide
#   ACFS_CLOUD_ROOT      writable absolute data root (default: $HOME); in Codex
#                        mode a custom root also holds the explicitly loaded guide
#   ACFS_CLOUD_SKILL_DIR optional absolute repository skill directory for Codex
#   ACFS_CLOUD_TOOLS     space-separated subset of tools to install
#                        (default: br bv am ubs cass cm ms ast-grep jsm jfp)
#                        Selecting ubs also includes its ast-grep dependency.
#   ACFS_CLOUD_TIMEOUT   whole tool job timeout in seconds (default: 180, max: 180)
#   ACFS_CLOUD_REQUIRED  1 = require every selected tool and the generated guide
#   ACFS_CLOUD_REINSTALL 1 = reinstall tools that are already on PATH
#   ACFS_REF             ACFS git ref that supplies cloud-mirror.json (default: main)

ACFS_REF="${ACFS_REF:-main}"
ACFS_RAW="https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/${ACFS_REF}"
ACFS_CLOUD_SCRIPT_URL="${ACFS_RAW}/scripts/claude-code-web-setup.sh"
ACFS_CLOUD_DEFAULT_TOOLS="br bv am ubs cass cm ms ast-grep jsm jfp"
ACFS_CLOUD_ROOT="${ACFS_CLOUD_ROOT:-$HOME}"
ACFS_CLOUD_SKILL_DIR="${ACFS_CLOUD_SKILL_DIR:-}"
ACFS_CLOUD_STATE_DIR="${ACFS_CLOUD_ROOT}/.acfs/cloud"
ACFS_CLOUD_BIN_DIR="${ACFS_CLOUD_ROOT}/.local/bin"
ACFS_CLOUD_REQUIRED="${ACFS_CLOUD_REQUIRED:-0}"
ACFS_CLOUD_AGENT="${ACFS_CLOUD_AGENT:-claude}"
ACFS_CLOUD_GUIDE="${CLAUDE_CONFIG_DIR:-${HOME}/.claude}/CLAUDE.md"
if [[ "$ACFS_CLOUD_AGENT" == codex ]]; then
    ACFS_CLOUD_GUIDE="${CODEX_HOME:-${HOME}/.codex}/AGENTS.md"
    if [[ "$ACFS_CLOUD_ROOT" != "$HOME" ]]; then
        # Hosted CODEX_HOME may be a read-only runtime mount. Keep its config
        # intact; the Start skill explicitly loads this environment-local guide.
        ACFS_CLOUD_GUIDE="$ACFS_CLOUD_ROOT/.codex/AGENTS.md"
    fi
elif [[ "$ACFS_CLOUD_AGENT" == generic ]]; then
    # Other harnesses load this guide explicitly; never change their config
    # or assume they discover another provider's instruction directory.
    ACFS_CLOUD_GUIDE="$ACFS_CLOUD_STATE_DIR/AGENTS.md"
fi
# Repository skills are read from later tasks with different working directories.
[[ "$ACFS_CLOUD_GUIDE" == /* ]] || ACFS_CLOUD_GUIDE="$PWD/$ACFS_CLOUD_GUIDE"
ACFS_CLOUD_GUIDE_BEGIN="<!-- BEGIN ACFS CLOUD TOOLS (managed by claude-code-web-setup.sh) -->"
ACFS_CLOUD_GUIDE_END="<!-- END ACFS CLOUD TOOLS -->"
# Columns: tool | manifest key | primary binary. All bundles are public.
ACFS_CLOUD_TOOL_TABLE="
br|br|br
bv|bv|bv
am|am|am
ubs|ubs|ubs
cass|cass|cass
cm|cm|cm
ms|ms|ms
ast-grep|ast-grep|ast-grep
jsm|jsm|jsm
jfp|jfp|jfp
"

cloud_step() { printf '\033[34m[acfs-cloud] %s\033[0m\n' "$*" >&2; }
cloud_detail() { printf '\033[90m    %s\033[0m\n' "$*" >&2; }
cloud_ok() { printf '\033[32m    %s\033[0m\n' "$*" >&2; }
cloud_warn() { printf '\033[33m    %s\033[0m\n' "$*" >&2; }

cloud_tool_field() {
    # $1 = tool, $2 = field number (1-based) in ACFS_CLOUD_TOOL_TABLE
    # Keep the fixed metadata lookup inside Bash. Guide discovery calls it for
    # every tool, including missing ones; a pipeline needlessly forks each time.
    local tool key binary
    while IFS='|' read -r tool key binary; do
        [[ "$tool" == "$1" ]] || continue
        case "$2" in
            1) printf '%s\n' "$tool" ;;
            2) printf '%s\n' "$key" ;;
            3) printf '%s\n' "$binary" ;;
        esac
        return 0
    done <<< "$ACFS_CLOUD_TOOL_TABLE"
    return 0
}

cloud_record() {
    # $1 = tool, $2 = ok|fail, $3 = detail
    printf '%s|%s\n' "$2" "$3" > "$ACFS_CLOUD_WORK/status/$1"
}

cloud_find_binary() {
    # Honor the caller's chosen tools before looking in private install paths.
    PATH="$ACFS_CLOUD_BIN_DIR:$PATH:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/go/bin" \
        command -v "$1" 2>/dev/null
}

cloud_run_bounded() {
    # Nested GNU timeout instances create separate process groups. Killing the
    # outer group can therefore leave a version probe orphaned. A Linux child
    # subreaper keeps every orphan owned by this invocation, including children
    # that started another process group/session. Never signal unrelated PIDs.
    # Match cloud_find_binary's discovery order, including private fallbacks.
    PATH="$ACFS_CLOUD_BIN_DIR:$PATH:$HOME/.cargo/bin:$HOME/.bun/bin:$HOME/go/bin" \
        python3 - "$@" <<'PY'
import ctypes, os, pathlib, shutil, signal, subprocess, sys, time
_, duration, grace, mode, value, *arguments = sys.argv
duration, grace = float(duration), float(grace)
if not (0 < duration <= 180 and 0 < grace <= 2):
    raise ValueError('Invalid process deadline')
if arguments and (mode != 'mcp-add' or len(arguments) != 1):
    raise ValueError('Unsupported bounded operation arguments')
storage_root = arguments[0] if arguments else ''
if storage_root and not os.path.isabs(storage_root):
    raise ValueError('MCP storage root must be absolute')
# Build the permitted commands independently of the supplied selector. Version
# probes may execute only the same fixed tool names resolved on the active PATH,
# never an arbitrary path with a matching basename or an environment-table row.
tools = ('br', 'bv', 'am', 'ubs', 'cass', 'cm', 'ms', 'ast-grep', 'jsm', 'jfp')
operations = [('job', tool, ['bash', '-c', 'set -uo pipefail; cloud_install_tool_job "$1"', '_', tool])
              for tool in tools]
operations.extend(('recover', tool, ['bash', '-c', 'set -uo pipefail; cloud_promote_tool recover "$1"', '_', tool])
                  for tool in tools)
operations.extend(('rollback', tool, ['bash', '-c', 'set -uo pipefail; cloud_promote_tool rollback "$1"', '_', tool])
                  for tool in tools)
operations.extend(('inspect', tool, ['bash', '-c', 'set -uo pipefail; cloud_promote_tool inspect "$1"', '_', tool])
                  for tool in tools)
for name in (*tools, 'mcp-agent-mail'):
    binary = shutil.which(name)
    if binary is not None:
        operations.append(('version', binary, [binary, '--version']))
# MCP setup can also leave detached helpers behind. Permit only the two fixed
# registration operations, with the optional storage root passed as data to
# --env, never as a command or an additional CLI option.
claude = shutil.which('claude')
if claude is not None:
    operations.append(('mcp-get', claude, [claude, 'mcp', 'get', 'mcp-agent-mail']))
    server = shutil.which('am')
    if server is not None:
        storage_args = ['--env', 'STORAGE_ROOT=' + storage_root] if storage_root else []
        operations.append(('mcp-add', claude, [claude, 'mcp', 'add', '--scope', 'user',
                                             'mcp-agent-mail', *storage_args, '--', server, 'serve-stdio']))
for operation, selector, argv in operations:
    if (mode, value) == (operation, selector):
        command = argv
        break
else:
    raise ValueError('Unsupported bounded operation')
def proc_status(path):
    return dict(line.split(':', 1) for line in path.read_text().splitlines() if ':' in line)
# Hosted sandboxes can expose a procfs mounted by an outer PID namespace.
# Its task IDs and children list then differ from getpid()/waitpid() IDs.
# Some supported kernels also omit the optional task/children interface.
# Establish the procfs identity and namespace depth before launching anything.
own_status = proc_status(pathlib.Path('/proc/self/status'))
proc_pid = int(own_status['Pid'])
namespace_pids = [int(pid) for pid in own_status.get('NSpid', str(proc_pid)).split()]
if namespace_pids[-1] != os.getpid():
    raise ValueError('Cannot resolve supervisor PID namespace')
namespace_depth = len(namespace_pids)
children_path = pathlib.Path('/proc/self/task') / str(proc_pid) / 'children'
has_children_list = children_path.exists()
def children():
    try:
        # waitid distinguishes an empty child set without reaping anything.
        # Most successful probes leave no children; avoid scanning a shared
        # host's /proc for every one of those checks.
        os.waitid(os.P_ALL, 0, os.WEXITED | os.WNOHANG | os.WNOWAIT)
    except ChildProcessError:
        return []
    if has_children_list:
        candidates = [pathlib.Path('/proc') / pid for pid in children_path.read_text().split()]
    else:
        candidates = (path for path in pathlib.Path('/proc').iterdir() if path.name.isdecimal())
    owned = []
    for path in candidates:
        try:
            status = proc_status(path / 'status')
        except (OSError, UnicodeError):
            # Unrelated/inaccessible or concurrently exiting /proc entries do
            # not invalidate the census of this supervisor's own children.
            continue
        if status.get('PPid', '').strip() != str(proc_pid):
            continue
        pids = [int(pid) for pid in status.get('NSpid', status['Pid']).split()]
        if len(pids) < namespace_depth:
            raise ValueError('Cannot resolve owned child PID namespace')
        owned.append(pids[namespace_depth - 1])
    return owned
children()
libc = ctypes.CDLL(None, use_errno=True)
if libc.prctl(36, 1, 0, 0, 0) != 0:  # PR_SET_CHILD_SUBREAPER
    raise OSError(ctypes.get_errno(), 'Could not enable child-process supervision')
process = subprocess.Popen(command, start_new_session=True)
timed_out = False
def send(pids, sig):
    # Only this single-threaded parent reaps these direct children. Their PIDs
    # cannot be reused between enumeration and signalling while unreaped.
    for pid in pids:
        try:
            os.kill(pid, sig)
        except ProcessLookupError:
            pass
def reap(pids, flags):
    for pid in pids:
        try:
            waited, status = os.waitpid(pid, flags)
        except ChildProcessError:
            continue
        if waited == process.pid:
            process.returncode = os.waitstatus_to_exitcode(status)
try:
    try:
        code = process.wait(timeout=duration)
    except subprocess.TimeoutExpired:
        timed_out, code = True, 124
finally:
    # A successful parent may also have left background children. Preserve the
    # original TERM grace, then kill/reap survivors and any newly adopted child.
    deadline, signalled = time.monotonic() + grace, set()
    while pids := children():
        send([pid for pid in pids if pid not in signalled], signal.SIGTERM)
        signalled.update(pids)
        reap(pids, os.WNOHANG)
        if time.monotonic() >= deadline:
            break
        time.sleep(0.01)
    while pids := children():
        send(pids, signal.SIGKILL)
        reap(pids, 0)
sys.exit(124 if timed_out else (code if code >= 0 else 128 - code))
PY
}

# Exported job functions are invoked in the timeout-controlled child Bash.
# shellcheck disable=SC2329
cloud_link_onto_path() {
    # The generated guide guarantees only this install directory on PATH.
    # A later task need not inherit Cargo/Bun/Go paths from the setup shell.
    local bin="$1" path target="$ACFS_CLOUD_BIN_DIR/$1" deadline="${2:-}"
    path="$(cloud_find_binary "$bin")" || return 1
    [[ "$path" == /* ]] || path="$PWD/$path"
    if [[ "$path" == "$target" ]]; then
        cloud_version "$bin" "$deadline" >/dev/null
        return $?
    fi
    # Publish ownership before the alias becomes visible, so an interrupted
    # adoption can retry and later refresh without leaving an unowned link.
    # Share the promotion lock with bundle installs and recovery.
    python3 - "$path" "$target" "$ACFS_CLOUD_STATE_DIR" "$ACFS_CLOUD_WORK" <<'PY' || return 1
import fcntl, json, os, pathlib, stat, sys
source, target, state, work = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]), pathlib.Path(sys.argv[4])
try:
    if any(parent.is_symlink() for parent in target.parents):
        raise ValueError('Symlink in binary directory; existing files preserved: ' + str(target))
    tool = 'am' if target.name == 'mcp-agent-mail' else target.name
    lock_path = state / 'transactions' / (tool + '.lock')
    if any(parent.is_symlink() for parent in [lock_path, *lock_path.parents]):
        raise ValueError('Symlink in alias lock path; existing files preserved: ' + str(lock_path))
    lock_path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with os.fdopen(os.open(lock_path, os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600), 'w') as lock:
        info = os.fstat(lock.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
            raise ValueError('Unsafe alias ownership lock')
        # Guide discovery also adopts unselected binaries, outside a tool
        # job. Never let lock contention consume its remaining probe budget.
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        # Never overwrite a destination installed by another job between
        # discovery and adoption, or replace a user-created link.
        if target.exists() or target.is_symlink():
            raise FileExistsError('Existing binary destination retained: ' + str(target))
        record = state / 'aliases' / (target.name + '.json')
        if any(parent.is_symlink() for parent in [record, *record.parents]):
            raise ValueError('Symlink in alias ownership path; existing files preserved: ' + str(record))
        previous = None
        if record.exists():
            info = record.stat()
            if not stat.S_ISREG(info.st_mode):
                raise ValueError('Unsafe alias ownership file: ' + str(record))
            previous = record.read_bytes()
            saved = json.loads(previous)
            if saved.get('schema') != 1 or saved.get('path') != str(target):
                raise ValueError('Unrecognized alias ownership file: ' + str(record))
        record.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        alias = target.with_name('.' + target.name + '.' + work.name + '.alias')
        os.symlink(source, alias)
        info = alias.lstat()
        # Snapshots can be restored onto a different filesystem. Preserve the
        # link's value and metadata, without persisting device/inode identity.
        fields = ('st_mode', 'st_uid', 'st_gid', 'st_size', 'st_mtime_ns')
        owned = {'schema': 1, 'path': str(target), 'source': source,
                 'identity': {field: getattr(info, field) for field in fields}}
        candidate = record.with_name('.' + record.name + '.' + work.name + '.tmp')
        with os.fdopen(os.open(candidate, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'w') as output:
            json.dump(owned, output)
            output.flush()
            os.fsync(output.fileno())
        if any(parent.is_symlink() for parent in [record, *record.parents]):
            raise ValueError('Alias ownership path changed; candidate retained')
        if previous is None:
            os.link(candidate, record)
        else:
            if record.read_bytes() != previous:
                raise ValueError('Alias ownership changed concurrently; candidate retained')
            os.replace(candidate, record)
        if any(parent.is_symlink() for parent in target.parents):
            raise ValueError('Binary directory changed; candidate retained')
        # Exclusive hard-link publication keeps the staged symlink identity
        # and cannot clobber a destination that appeared during preparation.
        # Retain both candidates for diagnosis, as with bundle transactions.
        os.link(alias, target, follow_symlinks=False)
except Exception as error:
    print(str(error), file=sys.stderr)
    sys.exit(1)
PY
    cloud_version "$bin" "$deadline" >/dev/null
}

cloud_version() {
    local bin="$1" path deadline="${2:-}" duration=5
    local -a probe_status
    if [[ -n "$deadline" ]]; then
        # Leave room for timeout's kill-after grace inside the guide budget.
        duration=$(( deadline - SECONDS - 1 ))
        (( duration > 0 )) || return 1
        (( duration > 5 )) && duration=5
    fi
    # Staged and installed checks must execute the exact file being verified.
    # The supervisor rejects it if name lookup would select a fallback path.
    path="${3:-}"
    if [[ -z "$path" ]]; then
        path="$(cloud_find_binary "$bin")" || return 1
    fi
    # Keep a noisy or broken CLI from filling the setup shell's memory or
    # writing an unbounded version string into the summary and retained logs.
    cloud_run_bounded "$duration" 1 version "$path" </dev/null 2>&1 | python3 -c '
import sys
limit = 64 * 1024
data = sys.stdin.buffer.read(limit + 1)
if len(data) > limit:
    sys.exit("Version probe exceeded 64 KiB of output")
if not data.strip() or b"\x00" in data:
    sys.exit("Version probe returned no usable version")
sys.stdout.buffer.write(data.strip().splitlines()[0] + b"\n")
'
    probe_status=("${PIPESTATUS[@]}")
    (( probe_status[0] == 0 )) || return "${probe_status[0]}"
    return "${probe_status[1]}"
}

# Keep the pending replacement description until installed-path probes pass.
# Recovery runs before warm reuse, so a killed multi-file refresh cannot leave
# one new executable paired with old helpers and then be called "installed".
# shellcheck disable=SC2329
cloud_promote_tool() {
    python3 - "$1" "$2" "$ACFS_CLOUD_WORK" "$ACFS_CLOUD_ROOT/.local" "$ACFS_CLOUD_STATE_DIR" <<'PY'
import fcntl, hashlib, json, os, pathlib, re, shutil, signal, stat, subprocess, sys
mode, tool, work, prefix, state = sys.argv[1:]
work, prefix, state = pathlib.Path(work), pathlib.Path(prefix), pathlib.Path(state)
bins = ['am', 'mcp-agent-mail'] if tool == 'am' else [tool]
fields = ('st_mode', 'st_uid', 'st_gid', 'st_size', 'st_mtime_ns')
def reject_links(path, leaf=True):
    if any(parent.is_symlink() for parent in ([path] if leaf else []) + list(path.parents)):
        raise ValueError('symlink in destination: ' + str(path))
def fingerprint(path):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return None
    digest = None
    if stat.S_ISREG(info.st_mode):
        # Hash only the observed file, without following a replacement link.
        # A content identity survives snapshot copies where inodes change;
        # checking the open descriptor also detects edits during the read.
        identity = ('st_dev', 'st_ino', *fields)
        digest = hashlib.sha256()
        with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW), 'rb') as source:
            opened = os.fstat(source.fileno())
            if any(getattr(opened, field) != getattr(info, field) for field in identity):
                raise ValueError('Bundle file changed while reading: ' + str(path))
            remaining = info.st_size
            while remaining:
                data = source.read(min(1024 * 1024, remaining))
                if not data:
                    raise ValueError('Bundle file shortened while reading: ' + str(path))
                digest.update(data)
                remaining -= len(data)
            current = path.lstat()
            if source.read(1) or any(getattr(current, field) != getattr(info, field) for field in identity):
                raise ValueError('Bundle file changed while reading: ' + str(path))
        digest = digest.hexdigest()
    return {'identity': {field: getattr(info, field) for field in fields},
            'link': os.readlink(path) if stat.S_ISLNK(info.st_mode) else None,
            'sha256': digest}
def safe_name(name):
    path = pathlib.PurePosixPath(name)
    return (isinstance(name, str) and name == path.as_posix() and not path.is_absolute()
            and '..' not in path.parts and (name in ['bin/' + b for b in bins]
            or (tool == 'ubs' and name.startswith('share/ubs/modules/'))))
def artifact(name, transaction, suffix):
    target = prefix / name
    return target.with_name('.' + target.name + '.' + transaction + suffix)
def interrupt(signum, frame):
    raise InterruptedError('tool refresh interrupted; recovering prior installation')
signal.signal(signal.SIGTERM, interrupt)
try:
    if mode not in ('recover', 'install', 'rollback', 'inspect') or tool not in ('br', 'bv', 'am', 'ubs', 'cass', 'cm', 'ms', 'ast-grep', 'jsm', 'jfp'):
        raise ValueError('Unsupported bundle promotion')
    directory = state / 'transactions'
    reject_links(directory)
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    lock_path = directory / (tool + '.lock')
    reject_links(lock_path)
    with os.fdopen(os.open(lock_path, os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600), 'w') as lock:
        info = os.fstat(lock.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
            raise ValueError('Unsafe bundle promotion lock')
        # A terminated job has released its lock before immediate rollback.
        # Never wait for (or undo) a different setup that acquired it meanwhile.
        # Ordinary recovery/install waits remain inside the whole-job deadline.
        fcntl.flock(lock, fcntl.LOCK_EX | (fcntl.LOCK_NB if mode in ('rollback', 'inspect') else 0))
        journal = directory / (tool + '.json')
        reject_links(journal)
        journal_bytes = None
        if journal.exists():
            info = journal.stat()
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                raise ValueError('Unsafe bundle recovery metadata')
            journal_bytes = journal.read_bytes()
        def save(record):
            global journal_bytes
            candidate = journal.with_name('.' + journal.name + '.' + work.name + '.' + record['state'] + '.tmp')
            content = (json.dumps(record, sort_keys=True) + '\n').encode()
            with os.fdopen(os.open(candidate, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'wb') as output:
                output.write(content)
                output.flush()
                os.fsync(output.fileno())
            reject_links(journal)
            if (journal.read_bytes() if journal.exists() else None) != journal_bytes:
                raise ValueError('Bundle recovery metadata changed concurrently; candidate retained')
            os.replace(candidate, journal)
            journal_bytes = content
        def validate(record):
            if (record.get('schema') != 1 or record.get('tool') != tool or record.get('prefix') != str(prefix)
                    or record.get('state') not in ('pending', 'committed', 'rolled-back')
                    or not re.fullmatch(r'acfs-cloud\.[A-Za-z0-9]{6}', record.get('transaction', ''))):
                raise ValueError('Invalid bundle recovery metadata')
            entries = record.get('files')
            if not isinstance(entries, list) or not entries:
                raise ValueError('Invalid bundle recovery files')
            names = []
            for entry in entries:
                name = entry.get('name')
                if not isinstance(name, str) or not safe_name(name) or name in names:
                    raise ValueError('Unsafe bundle recovery path')
                names.append(name)
                for key in ('before', 'after'):
                    saved = entry.get(key)
                    if saved is None and key == 'before':
                        continue
                    if (not isinstance(saved, dict) or set(saved) != {'identity', 'link', 'sha256'}
                            or set(saved.get('identity', {})) != set(fields)
                            or any(type(value) is not int for value in saved['identity'].values())
                            or not ((stat.S_ISREG(saved['identity']['st_mode']) and saved['link'] is None
                                     and isinstance(saved['sha256'], str)
                                     and re.fullmatch(r'[a-f0-9]{64}', saved['sha256'])) or
                                    (key == 'before' and stat.S_ISLNK(saved['identity']['st_mode'])
                                     and isinstance(saved['link'], str) and saved['sha256'] is None))):
                        raise ValueError('Invalid bundle recovery identity')
            if not all('bin/' + binary in names for binary in bins):
                raise ValueError('Incomplete bundle recovery metadata')
        def recover(record):
            validate(record)
            if record['state'] != 'pending':
                return
            conflicts = []
            for entry in reversed(record['files']):
                target = prefix / entry['name']
                reject_links(target, leaf=False)
                current = fingerprint(target)
                if current == entry['before']:
                    continue
                if current != entry['after']:
                    conflicts.append(str(target))
                    continue
                if entry['before'] is not None:
                    backup = artifact(entry['name'], record['transaction'], '.before')
                    reject_links(backup, leaf=False)
                    if fingerprint(backup) != entry['before']:
                        raise ValueError('Prior bundle file changed; backup retained: ' + str(backup))
                    os.replace(backup, target)
                else:
                    candidate = artifact(entry['name'], record['transaction'], '.tmp')
                    if candidate.exists() or candidate.is_symlink():
                        raise ValueError('Recovery candidate already exists; installed file retained: ' + str(target))
                    os.replace(target, candidate)
            if conflicts:
                raise ValueError('Bundle files changed concurrently; existing files and recovery metadata retained: ' + ', '.join(conflicts))
            record['state'] = 'rolled-back'
            save(record)
            print('Recovered prior ' + tool + ' installation after incomplete refresh', file=sys.stderr)
        def installed_version():
            versions = []
            for binary in bins:
                target = prefix / 'bin' / binary
                reject_links(target, leaf=False)
                result = subprocess.run(['bash', '-c', 'cloud_version "$1" "" "$2"', '_', binary, str(target)],
                                        capture_output=True, text=True)
                if result.returncode or not result.stdout.strip():
                    raise ValueError('installed binary verification failed: ' + binary)
                versions.append(result.stdout.strip().splitlines()[0])
            return versions[0]
        if mode == 'inspect':
            # A failed refresh can leave a working installation. Verify the
            # actual task-shell executables while holding the promotion lock.
            # Never recover another run's transaction just to write a guide.
            if journal_bytes is not None:
                previous = json.loads(journal_bytes)
                validate(previous)
                if previous['state'] == 'pending':
                    raise ValueError('Bundle recovery is still pending')
            print(installed_version())
            sys.exit(0)
        if journal_bytes is not None:
            previous = json.loads(journal_bytes)
            if mode != 'rollback' or previous.get('transaction') == work.name:
                recover(previous)
        if mode in ('recover', 'rollback'):
            sys.exit(0)
        stage = work / (tool + '-stage')
        names = sorted(path.relative_to(stage).as_posix() for path in stage.rglob('*') if not path.is_dir())
        if not names or not all(safe_name(name) for name in names) or not all('bin/' + binary in names for binary in bins):
            raise ValueError('Invalid staged bundle files')
        record = {'schema': 1, 'tool': tool, 'prefix': str(prefix), 'transaction': work.name, 'state': 'pending', 'files': []}
        # Validate the entire destination set before making any replacement.
        for name in names:
            target = prefix / name
            reject_links(stage / name)
            reject_links(target, leaf=False)
            before = fingerprint(target)
            if before is not None:
                if stat.S_ISLNK(before['identity']['st_mode']):
                    alias = state / 'aliases' / (target.name + '.json')
                    reject_links(alias)
                    # First publication retains an exclusive hard-linked
                    # candidate; this metadata is read, never truncated.
                    owned = json.loads(alias.read_text()) if alias.is_file() else {}
                    if (name not in ['bin/' + binary for binary in bins] or owned.get('schema') != 1
                            or owned.get('path') != str(target) or owned.get('source') != before['link']
                            or owned.get('identity') != before['identity']):
                        raise ValueError('symlink in destination is not an unchanged ACFS-created alias: ' + str(target))
                elif not stat.S_ISREG(before['identity']['st_mode']):
                    raise ValueError('non-file destination: ' + str(target))
            record['files'].append({'name': name, 'before': before})
        for entry in record['files']:
            target = prefix / entry['name']
            target.parent.mkdir(parents=True, exist_ok=True)
            reject_links(target, leaf=False)
            if fingerprint(target) != entry['before']:
                raise ValueError('Bundle destination changed concurrently; existing file retained: ' + str(target))
            candidate = artifact(entry['name'], work.name, '.tmp')
            with candidate.open('xb'):
                pass
            shutil.copy2(stage / entry['name'], candidate)
            entry['after'] = fingerprint(candidate)
            if entry['before'] is not None:
                os.link(target, artifact(entry['name'], work.name, '.before'), follow_symlinks=False)
        save(record)
        try:
            for entry in record['files']:
                target = prefix / entry['name']
                reject_links(target, leaf=False)
                if fingerprint(target) != entry['before']:
                    raise ValueError('Bundle destination changed concurrently; existing file retained: ' + str(target))
                os.replace(artifact(entry['name'], work.name, '.tmp'), target)
            version = installed_version()
            record['state'] = 'committed'
            save(record)
        except Exception:
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
            record['state'] = 'pending'
            recover(record)
            raise
        print(version)
except Exception as error:
    print(str(error), file=sys.stderr)
    sys.exit(1)
PY
}

# shellcheck disable=SC2329
cloud_install_tool_job() {
    local tool="$1" rc bin version log="$ACFS_CLOUD_STATE_DIR/logs/$1.log"
    bin="$(cloud_tool_field "$tool" 3)"
    if ! cloud_promote_tool recover "$tool" >>"$log" 2>&1; then
        cloud_record "$tool" fail "bundle recovery failed: $(tail -n 1 "$log"); see $log"
        return 0
    fi
    if [[ "${ACFS_CLOUD_REINSTALL:-0}" != "1" ]] && version="$(cloud_version "$bin")" && { [[ "$tool" != am ]] || cloud_version mcp-agent-mail >/dev/null; }; then
        if ! cloud_link_onto_path "$bin" || { [[ "$tool" == am ]] && ! cloud_link_onto_path mcp-agent-mail; }; then
            cloud_record "$tool" fail "existing binary could not be linked onto PATH"
            return 0
        fi
        cloud_record "$tool" ok "$version (already installed)"
        return 0
    fi
    python3 - "$tool" "$ACFS_CLOUD_WORK" "$ACFS_CLOUD_ROOT/.local" >>"$log" 2>&1 <<'PY'
import fcntl, hashlib, json, os, pathlib, re, shutil, stat, subprocess, sys, tarfile, zipfile
tool, work, prefix = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
blocked_hosts = []
try:
    def download(url, target, max_time=60):
        if not url.startswith('https://'):
            raise ValueError('HTTPS required')
        result = subprocess.run(['curl', '-q', '-fsSL', '-A', 'acfs (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)',
                                 '-H', 'Accept-Encoding: identity', '--proto', '=https', '--proto-redir', '=https',
                                 '--connect-timeout', '5', '--max-time', str(max_time), '-w', '%{http_connect}',
                                 '-o', str(target), url], stdout=subprocess.PIPE, text=True, check=False)
        if result.returncode and result.stdout.strip() in ('403', '407'):
            host = url.split('/')[2]
            diagnostic = host + ' is blocked by this environment\'s network access level (set Full or allow it in Custom)'
            blocked_hosts.append(diagnostic)
            print(diagnostic, flush=True)
        return result.returncode == 0
    # Existing tools return before this phase, so a warm rerun needs no
    # network. Missing tools share one fetch inside their whole-job budget.
    # Hold the lock only for the manifest; bundle downloads remain parallel.
    manifest_path, failed = work / 'cloud-mirror.json', work / 'manifest-download-error'
    with (work / 'manifest.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if failed.exists():
            raise ValueError(failed.read_text())
        if not manifest_path.exists():
            attempted = work / 'manifest-download-started'
            if attempted.exists():
                # A killed lock holder cannot publish its failure. Do not
                # let a waiter repeat the request in its remaining budget.
                raise ValueError('cloud-mirror.json download was interrupted; rerun setup to retry')
            with attempted.open('x'):
                pass
            candidate = work / ('cloud-mirror.' + tool + '.partial')
            if not download(os.environ['ACFS_RAW'] + '/cloud-mirror.json', candidate, max_time=20):
                message = 'Could not fetch cloud-mirror.json; new installs require Full network access or a Custom allowlist'
                failed.write_text(message)
                raise ValueError(message)
            # A failed/interrupted transfer never becomes the shared manifest.
            os.link(candidate, manifest_path)
    manifest = json.loads(manifest_path.read_text())
    if manifest['schema'] != 1 or manifest['platform'] != 'linux-x86_64':
        raise ValueError('unsupported mirror schema/platform')
    entry = manifest['tools'][tool]
    base, relative = manifest['base_url'], entry['file']
    if not re.fullmatch(r'https://[A-Za-z0-9.-]+(?::[0-9]+)?(?:/[A-Za-z0-9_.-]+)*', base):
        raise ValueError('invalid HTTPS mirror URL')
    if not re.fullmatch(r'[A-Za-z0-9_./-]+', relative) or relative.startswith('/') or '..' in relative.split('/'):
        raise ValueError('invalid bundle path')
    if not re.fullmatch(r'[a-f0-9]{64}', entry['sha256']):
        raise ValueError('invalid bundle checksum')
    expected_bins = ['am', 'mcp-agent-mail'] if tool == 'am' else [tool]
    if entry['bins'] != expected_bins:
        raise ValueError('unexpected bundle binaries')
    archive = work / (tool + '.tar.gz')
    fallback = False
    expected_sha = entry['sha256']
    if not download(base.rstrip('/') + '/' + relative, archive):
        print('Mirror unreachable: use Full or Custom allowing downloads.agent-flywheel.com. Trying pinned public release.', flush=True)
        source = entry.get('fallback', entry.get('source', {}))
        if source.get('format', 'upstream') not in ('upstream', 'acfs-overlay'):
            raise ValueError('unsupported public fallback format')
        if not re.fullmatch(r'[a-f0-9]{64}', source.get('sha256', '')):
            raise ValueError('no pinned public release fallback')
        if source.get('format') == 'acfs-overlay' and source['sha256'] != entry['sha256']:
            raise ValueError('public overlay checksum must match mirror bundle')
        if not download(source['url'], archive):
            raise ValueError('mirror and public release blocked/unavailable; select Full network access')
        expected_sha, fallback = source['sha256'], True
    digest = hashlib.sha256()
    with archive.open('rb') as downloaded:
        for chunk in iter(lambda: downloaded.read(1024 * 1024), b''):
            digest.update(chunk)
    if digest.hexdigest() != expected_sha:
        raise ValueError('bundle checksum mismatch; not extracted')
    stage = work / (tool + '-stage')
    stage.mkdir()
    if fallback and source.get('format', 'upstream') == 'upstream':
        # Stream the verified release directly to private staging. Large tools
        # may be installing in parallel on a memory-constrained worker.
        name = source['asset']
        (stage / 'bin').mkdir()
        sizes = {}
        def stage_binary(path, size, open_source):
            binary = pathlib.PurePosixPath(path).name
            if binary in sizes:
                raise ValueError('upstream archive missing/duplicating ' + binary)
            if size < 0 or size > 512 * 1024 * 1024:
                raise ValueError('upstream binary expands beyond 512 MiB: ' + path)
            if sum(sizes.values()) + size > 1024 * 1024 * 1024:
                raise ValueError('upstream binary payloads expand beyond 1 GiB')
            dest = stage / 'bin' / binary
            with open_source() as inp, dest.open('xb') as out:
                shutil.copyfileobj(inp, out, length=1024 * 1024)
                if out.tell() != size:
                    raise ValueError('upstream binary size mismatch: ' + path)
            dest.chmod(0o755)
            sizes[binary] = size
        if name.endswith('.zip'):
            with zipfile.ZipFile(archive) as z:
                for m in z.infolist():
                    if not m.is_dir() and pathlib.PurePosixPath(m.filename).name in expected_bins:
                        if stat.S_IFMT(m.external_attr >> 16) not in (0, stat.S_IFREG):
                            raise ValueError('upstream binary is not a regular file: ' + m.filename)
                        stage_binary(m.filename, m.file_size, lambda m=m: z.open(m))
        elif name.endswith(('.tar.gz', '.tar.xz')):
            with tarfile.open(archive, 'r:*') as t:
                for m in t:
                    if m.isfile() and pathlib.PurePosixPath(m.name).name in expected_bins:
                        stage_binary(m.name, m.size, lambda m=m: t.extractfile(m))
        elif len(expected_bins) == 1:
            stage_binary(expected_bins[0], archive.stat().st_size, lambda: archive.open('rb'))
        for binary in expected_bins:
            if binary not in sizes:
                raise ValueError('upstream archive missing/duplicating ' + binary)
    else:
        with tarfile.open(archive, 'r:gz') as tar:
            members = tar.getmembers()
            seen = set()
            total = 0
            for member in members:
                path = pathlib.PurePosixPath(member.name)
                allowed = member.name in ['bin/' + b for b in expected_bins] or (tool == 'ubs' and member.name.startswith('share/ubs/modules/'))
                if not allowed or path.is_absolute() or '..' in path.parts or not member.isfile() or member.name in seen:
                    raise ValueError('unsafe archive member: ' + member.name)
                seen.add(member.name)
                total += member.size
                if total > 1024 * 1024 * 1024:
                    raise ValueError('bundle expands beyond 1 GiB')
            if not all('bin/' + b in seen for b in expected_bins):
                raise ValueError('bundle missing expected binaries')
            for member in members:
                dest = stage / member.name
                dest.parent.mkdir(parents=True, exist_ok=True)
                with dest.open('xb') as out:
                    shutil.copyfileobj(tar.extractfile(member), out)
                dest.chmod(0o755 if member.name.startswith('bin/') or member.name.endswith('.sh') else 0o644)
    # Use the same bounded probe as warm reuse and final activation. A staged
    # CLI can exit successfully while a detached helper still holds stderr.
    probe_env = {**os.environ, 'ACFS_CLOUD_BIN_DIR': str(stage / 'bin')}
    for binary in expected_bins:
        result = subprocess.run(['bash', '-c', 'cloud_version "$1" "" "$2"', '_', binary, str(stage / 'bin' / binary)],
                                env=probe_env, capture_output=True, text=True)
        if result.returncode == 132:
            raise ValueError('prebuilt release uses CPU instructions unavailable on this VM (SIGILL)')
        if result.returncode:
            raise ValueError(result.stderr.strip() or f'{binary} --version failed (exit {result.returncode})')
        print(result.stdout.strip(), flush=True)
    if fallback and tool == 'ubs':
        if source.get('format', 'upstream') == 'acfs-overlay':
            print('UBS complete public fallback: bundled modules/helpers are ready for offline scans.', flush=True)
        else:
            print('UBS public-release fallback: modules download on first scan; mirror bundles include them.', flush=True)
except Exception as error:
    print('; '.join([*blocked_hosts, str(error)]), file=sys.stderr)
    sys.exit(1)
PY
    rc=$?
    if [[ $rc -eq 0 ]]; then
        if version="$(cloud_promote_tool install "$tool" 2>>"$log")"; then
            cloud_record "$tool" ok "$version (verified prebuilt)"
        else
            cloud_record "$tool" fail "bundle activation failed: $(tail -n 1 "$log"); see $log"
        fi
    else
        cloud_record "$tool" fail "$(tail -n 1 "$log"); see $log; no source build attempted"
    fi
    return 0
}

cloud_install_tool() {
    # Bound the entire job, including existing/final binary probes and any
    # descendant process groups they create, not only downloads.
    local tool="$1" rc status="" detail log="$ACFS_CLOUD_STATE_DIR/logs/$1.log"
    : > "$log"
    cloud_run_bounded "$ACFS_CLOUD_TIMEOUT" 2 job "$tool"
    rc=$?
    if [[ -f "$ACFS_CLOUD_WORK/status/$tool" ]]; then
        IFS='|' read -r status detail < "$ACFS_CLOUD_WORK/status/$tool" || status=""
    fi
    if [[ $rc -ne 0 || "$status" != ok ]]; then
        # The supervisor has reaped this job and all its descendants. Restore
        # its interrupted replacement now, before the always-successful setup
        # hands control to a cloud task. A killed promotion child is recorded
        # as a failure even though its enclosing Bash job exits zero. Missing
        # or incomplete status is also insufficient to leave a pending bundle.
        # Keep the original failure even when rollback succeeds. Recovery is
        # separately bounded, in parallel with other jobs, and never waits on
        # another setup's promotion lock or rolls back its transaction.
        if ! cloud_run_bounded 5 1 rollback "$tool" >>"$log" 2>&1; then
            printf '%s\n' 'Immediate recovery did not complete; retained backups and recovery metadata for the next setup.' >>"$log"
        fi
    fi
    if [[ $rc -eq 124 || $rc -eq 137 ]]; then
        cloud_record "$tool" fail "download/install timed out after ${ACFS_CLOUD_TIMEOUT}s (see $log)"
    elif [[ $rc -ne 0 || ( "$status" != ok && "$status" != fail ) ]]; then
        cloud_record "$tool" fail "tool job failed (exit $rc); see $log; no source build attempted"
    fi
}

cloud_register_agent_mail() {
    # Register Agent Mail with Claude Code as a stdio MCP server so each
    # session spawns it on demand; nothing has to survive the VM snapshot.
    local server claude_bin legacy storage_root="" config="$HOME/.claude.json"
    server="$(cloud_find_binary am)" || return 1
    claude_bin="$(command -v claude 2>/dev/null)" || return 1
    legacy="$(cloud_find_binary mcp-agent-mail)" || return 1
    [[ -n "${CLAUDE_CONFIG_DIR:-}" ]] && config="$CLAUDE_CONFIG_DIR/.claude.json"
    # `claude mcp get` can print a custom registration's environment values.
    # Restrict this diagnostic file before any command writes to it.
    (umask 077; : > "$ACFS_CLOUD_STATE_DIR/logs/mcp.log") || return 1
    chmod 600 "$ACFS_CLOUD_STATE_DIR/logs/mcp.log" || return 1
    # Migrate only the exact user-scope entry emitted by earlier ACFS setup.
    # That release defaults to HTTP, so launching it without args as stdio
    # never connected. Preserve every other field/entry and retain a backup.
    if ! python3 - "$config" "$legacy" "$server" "$ACFS_CLOUD_WORK" >>"$ACFS_CLOUD_STATE_DIR/logs/mcp.log" 2>&1 <<'PY'
import json, os, pathlib, stat, sys
path, legacy, server, work = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3], pathlib.Path(sys.argv[4])
def reject_links():
    if any(parent.is_symlink() for parent in [path, *path.parents]):
        raise ValueError('Symlink in Claude config path; existing configuration preserved')
reject_links()
if path.is_file():
    snapshot = path.stat()
    original = path.read_bytes()
    config = json.loads(original)
    entry = config.get('mcpServers', {}).get('mcp-agent-mail', {})
    if entry.get('command') == legacy and entry.get('args', []) == [] and entry.get('type', 'stdio') == 'stdio':
        (work / 'claude.json.before-stdio-fix').write_bytes(original)
        (work / 'claude.json.before-stdio-fix').chmod(0o600)
        entry['command'], entry['args'] = server, ['serve-stdio']
        updated = path.with_name(path.name + '.acfs-' + work.name + '.tmp')
        # The config can contain credentials: restrict its temporary candidate
        # at creation, before writing any bytes, regardless of the caller's umask.
        with os.fdopen(os.open(updated, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'w') as output:
            output.write(json.dumps(config, indent=2) + '\n')
            output.flush()
            os.fsync(output.fileno())
        owner = updated.stat()
        if (owner.st_uid, owner.st_gid) != (snapshot.st_uid, snapshot.st_gid):
            os.chown(updated, snapshot.st_uid, snapshot.st_gid)
        updated.chmod(stat.S_IMODE(snapshot.st_mode))
        reject_links()
        current = path.stat()
        fields = ('st_dev', 'st_ino', 'st_mtime_ns', 'st_ctime_ns', 'st_size', 'st_mode', 'st_uid', 'st_gid')
        if any(getattr(current, field) != getattr(snapshot, field) for field in fields) or path.read_bytes() != original:
            raise ValueError('Config changed concurrently; registration retained, candidate saved')
        os.replace(updated, path)
        print('Migrated legacy ACFS registration to am serve-stdio; backup retained in ' + str(work))
PY
    then
        cloud_warn "Could not migrate legacy Agent Mail registration; inspect logs/mcp.log"
        return 1
    fi
    # Keep custom registrations; repair only the legacy ACFS command above.
    if cloud_run_bounded 5 1 mcp-get "$claude_bin" </dev/null >>"$ACFS_CLOUD_STATE_DIR/logs/mcp.log" 2>&1; then
        ACFS_CLOUD_MCP_DETAIL="Existing Agent Mail MCP registration retained; see logs/mcp.log"
        return 0
    fi
    if [[ "$ACFS_CLOUD_ROOT" != "$HOME" || -n "${STORAGE_ROOT:-}" || -n "${XDG_DATA_HOME:-}" ]]; then
        # A later task's MCP child does not inherit setup-field overrides.
        # Persist the same archive used by the CLI guide, including overrides
        # when tools install under HOME. Leave existing registrations and
        # database credentials alone.
        storage_root="${STORAGE_ROOT:-${XDG_DATA_HOME:-$ACFS_CLOUD_ROOT/.local/share}/mcp-agent-mail/git_mailbox_repo}"
        [[ "$storage_root" == /* ]] || storage_root="$PWD/$storage_root"
        # AM's startup database probe needs its parent directories to exist.
        # Prepare only the archive directory, without touching existing data
        # or following links into a different installation.
        python3 - "$storage_root" >>"$ACFS_CLOUD_STATE_DIR/logs/mcp.log" 2>&1 <<'PY' || return 1
import pathlib, sys
path = pathlib.Path(sys.argv[1])
if any(parent.is_symlink() for parent in [path, *path.parents]):
    raise ValueError('Symlink in Agent Mail storage path; existing files preserved')
path.mkdir(mode=0o700, parents=True, exist_ok=True)
PY
    fi
    ACFS_CLOUD_MCP_DETAIL="Registered Agent Mail as the stdio MCP server 'mcp-agent-mail'"
    cloud_run_bounded 10 1 mcp-add "$claude_bin" "$storage_root" </dev/null >>"$ACFS_CLOUD_STATE_DIR/logs/mcp.log" 2>&1
}

cloud_agent_mail_storage_env() {
    # A setup-field override may be absent in a later task, just like PATH.
    # Capture its absolute default while preserving an explicit task override.
    local storage_root="${STORAGE_ROOT:-}" data_root
    if [[ -n "$storage_root" ]]; then
        [[ "$storage_root" == /* ]] || storage_root="$PWD/$storage_root"
        printf 'STORAGE_ROOT=${STORAGE_ROOT:-%s}' "$(printf '%q' "$storage_root")"
    else
        data_root="${XDG_DATA_HOME:-$ACFS_CLOUD_ROOT/.local/share}"
        [[ "$data_root" == /* ]] || data_root="$PWD/$data_root"
        printf 'STORAGE_ROOT=${STORAGE_ROOT:-${XDG_DATA_HOME:-%s}/mcp-agent-mail/git_mailbox_repo}' "$(printf '%q' "$data_root")"
    fi
}

cloud_tool_guide_line() {
    case "$1" in
        br) printf '%s\n' '- `br` (beads_rust): issue tracker in `.beads/`. `br ready --json`, `br show <id>`, `br update <id> --status in_progress`, `br close <id> --reason "..."`, then `br sync --flush-only` and commit `.beads/`.' ;;
        bv) printf '%s\n' '- `bv` (beads_viewer): graph-aware triage over beads. Use ONLY `--robot-*` flags (bare `bv` opens a blocking TUI): `bv --robot-triage`, `bv --robot-next`, `bv --robot-plan`.' ;;
        am)
            printf '%s\n' "- \`am\` / \`mcp-agent-mail\` (Agent Mail): agent messaging and file reservations. MCP registration status is in \`$ACFS_CLOUD_STATE_DIR/setup.log\`. Use MCP when connected; otherwise use the CLI workflow below."
            local am_command=am
            if [[ "$ACFS_CLOUD_ROOT" != "$HOME" || -n "${STORAGE_ROOT:-}" || -n "${XDG_DATA_HOME:-}" ]]; then
                am_command="$(cloud_agent_mail_storage_env) am"
            fi
            cat <<'GUIDE'

  From the repository root, start one session for this task. Replace the program and model placeholders with your actual agent identifiers. Keep the returned identity for subsequent commands; the captured session JSON can contain a private registration token.

  ```bash
  am_project="$(pwd -P)"
GUIDE
            printf '  am_session="$(%s macros start-session --project "$am_project" --program "<your-agent>" --model "<your-model>" --json)" &&\n' "$am_command"
            cat <<'GUIDE'
  am_agent="$(printf '%s\n' "$am_session" | python3 -c 'import json, sys; print(json.load(sys.stdin)["agent"]["name"])')" &&
GUIDE
            printf '  %s robot inbox --project "$am_project" --agent "$am_agent" --include-bodies --json\n' "$am_command"
            cat <<'GUIDE'
  ```

  Before editing, reserve only the paths you need; replace the example path and task ID. Read both `granted` and `conflicts` before proceeding. Reservations coordinate agents sharing this mailbox; separate cloud VMs do not share it automatically.

  ```bash
GUIDE
            printf '  %s file_reservations reserve "$am_project" "$am_agent" "path/to/file" --reason "<task-id>"\n' "$am_command"
            cat <<'GUIDE'
  ```

  After finishing the edit, release only your reservation for that path:

  ```bash
GUIDE
            printf '  %s file_reservations release "$am_project" "$am_agent" --paths "path/to/file"\n' "$am_command"
            cat <<'GUIDE'
  ```

  Use `am mail send --help` for message arguments and `am robot inbox --help` for inbox filters. Reuse existing mailbox configuration and preserve DATABASE_URL. No service launch or restart is needed for these CLI operations.
GUIDE
            ;;
        ast-grep) printf '%s\n' '- `ast-grep`: structural code search used by UBS. Use this name because Linux may have an unrelated `sg` command.' ;;
        ubs)
            printf '%s\n' '- `ubs` (Ultimate Bug Scanner): scan changed files before every commit. Default exit 0 can include warnings; read the report. Add `--ci --fail-on-warning` when warnings must fail the check.'
            if [[ -d "$ACFS_CLOUD_ROOT/.local/share/ubs/modules" ]]; then
                # The complete bundle lives with this installation. HOME or
                # XDG_DATA_HOME may select another, unpopulated module cache.
                printf '  Use these bundled modules for offline scans; replace the example file path:\n\n  ```bash\n  ubs --module-dir=%s path/to/changed-file\n  ```\n' \
                    "$(printf '%q' "$ACFS_CLOUD_ROOT/.local/share/ubs/modules")"
            else
                printf '%s\n' '  Run `ubs <changed files>`; this upstream-only installation downloads modules on first use.'
            fi
            ;;
        cass) printf '%s\n' '- `cass` (session search): `cass search "query" --robot --limit 5`. Always pass `--robot` or `--json`; bare `cass` opens a TUI.' ;;
        cm) printf '%s\n' '- `cm` (CASS Memory): `cm context "<task>" --json` before starting work to pull relevant procedural memory.' ;;
        ms) printf '%s\n' '- `ms` (meta_skill): in a writable project, initialize local state once with `ms init --robot`, then index your skill directory with `ms index <skill-directory> --robot` and search with `ms search "query" --robot`. Reuse existing `.ms`, `MS_ROOT` or `MS_CONFIG` state; with configured overrides, skip this initialization recipe. Local initialization preserves an existing `.ms`; do not add `--global` or `--force`.' ;;
        jsm) printf '%s\n' '- `jsm` (jeffreys-skills.md): skill manager; `jsm list`, `jsm install <skill>`, `jsm --help`.' ;;
        jfp) printf '%s\n' '- `jfp` (JeffreysPrompts): prompt library CLI; `jfp --help`. Skill installs go through `jsm`.' ;;
    esac
}

cloud_write_guide() {
    local tool tool_bin status detail block rerun_config="" profile_name="" profile_path="" mail_data recovery_duration
    # Remaining-tool discovery includes final alias probes; cap the whole
    # phase so slow existing binaries cannot exceed the snapshot window.
    local probe_deadline=$(( SECONDS + 60 ))
    local -a installed=() missing=() refresh_failures=() unverified=()
    # Cover every known tool, not just this run's selection, so a partial
    # re-run does not drop tools installed earlier from the guide.
    for tool in $ACFS_CLOUD_DEFAULT_TOOLS; do
        if [[ -f "$ACFS_CLOUD_WORK/status/$tool" ]]; then
            IFS='|' read -r status detail < "$ACFS_CLOUD_WORK/status/$tool"
            if [[ "$status" == fail && "${ACFS_CLOUD_REINSTALL:-0}" == 1 && -x "$ACFS_CLOUD_BIN_DIR/$tool" ]] &&
                [[ "$tool" != am || -x "$ACFS_CLOUD_BIN_DIR/mcp-agent-mail" ]]; then
                # Each binary already has its own five-second probe deadline.
                # Allow a multi-binary bundle to use the remaining guide budget.
                recovery_duration=$(( probe_deadline - SECONDS - 1 ))
                if (( recovery_duration > 0 )) && cloud_run_bounded "$recovery_duration" 1 inspect "$tool" >>"$ACFS_CLOUD_STATE_DIR/logs/$tool.log" 2>&1; then
                    # The operation still failed, including in required mode.
                    # Only the guide's availability list uses this result.
                    status=ok
                    refresh_failures+=("- \`$tool\`: $detail")
                else
                    unverified+=("- \`$tool\`: $detail")
                    continue
                fi
            fi
        elif tool_bin="$(cloud_tool_field "$tool" 3)" && cloud_find_binary "$tool_bin" >/dev/null; then
            recovery_duration=$(( probe_deadline - SECONDS - 1 ))
            (( recovery_duration > 0 )) || continue
            (( recovery_duration > 5 )) && recovery_duration=5
            # Partial selections also discover existing tools for the guide.
            # Recover their interrupted updates before advertising them, under
            # the same remaining discovery budget (including lock waits).
            if ! cloud_run_bounded "$recovery_duration" 1 recover "$tool" >>"$ACFS_CLOUD_STATE_DIR/logs/$tool.log" 2>&1; then
                status="fail"
                detail="bundle recovery failed; see $ACFS_CLOUD_STATE_DIR/logs/$tool.log"
            elif ! cloud_version "$tool_bin" "$probe_deadline" >/dev/null || { [[ "$tool" == am ]] && ! cloud_version mcp-agent-mail "$probe_deadline" >/dev/null; }; then
                continue
            elif cloud_link_onto_path "$tool_bin" "$probe_deadline" && { [[ "$tool" != am ]] || cloud_link_onto_path mcp-agent-mail "$probe_deadline"; }; then
                status="ok"
            else
                status="fail"
                detail="existing binary could not be linked onto PATH"
            fi
        else
            continue
        fi
        if [[ "$status" == "ok" ]]; then
            installed+=("$(cloud_tool_guide_line "$tool")")
        else
            missing+=("- \`$tool\`: $detail")
        fi
    done

    block="$ACFS_CLOUD_GUIDE_BEGIN"$'\n'
    block+="# Agent Flywheel tools (ACFS cloud setup)"$'\n\n'
    block+="This VM was provisioned by the ACFS cloud setup script for $ACFS_CLOUD_AGENT"$'\n'
    block+="(https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)."$'\n'
    # Fences preserve literal backticks in valid paths/refs; an inline code
    # span would end early even when the shell metacharacter is escaped.
    block+=$'In each task shell, run:\n\n```bash\n'
    block+="export PATH=$(printf '%q' "$ACFS_CLOUD_BIN_DIR"):\$PATH JSM_DISABLE_SELF_UPDATE=1"$'\n```\n\n'
    block+=$'JSM_DISABLE_SELF_UPDATE=1 keeps ordinary JSM commands from replacing the manifest-pinned executable. This changes only the task shell, not your saved JSM preferences. Use the verified cloud setup to refresh pinned tools; do not run jsm update or enable automatic self-updates in this environment.\n\n'
    if [[ "$ACFS_CLOUD_ROOT" != "$HOME" ]]; then
        block+=$'For CASS search data and CASS Memory in this writable data root, run in each task shell:\n\n```bash\n'
        block+=$'if [[ -z "${XDG_DATA_HOME:-}" ]]; then\n'
        block+="    export CASS_DATA_DIR=\${CASS_DATA_DIR:-$(printf '%q' "$ACFS_CLOUD_ROOT/.local/share/coding-agent-search")}"$'\n'
        block+="    export CASS_MEMORY_HOME=\${CASS_MEMORY_HOME:-$(printf '%q' "$ACFS_CLOUD_ROOT/.cass-memory")}"$'\n'
        block+=$'fi\n```\n\n'
        block+=$'These preserve existing tool overrides and an explicit XDG_DATA_HOME. Any configured state paths must be writable. HOME and provider configuration stay unchanged.\n\n'
        block+=$'For JFP\'s prompt cache in this writable data root, run:\n\n```bash\n'
        block+="export JFP_HOME=\${JFP_HOME:-$(printf '%q' "$ACFS_CLOUD_ROOT")}"$'\n```\n\n'
        block+=$'This preserves an existing JFP_HOME. If XDG_CONFIG_HOME is set, JFP uses it instead; that directory must also be writable.\n\n'
        block+=$'For JSM state with a read-only HOME and no configured profile, prefix each CLI command as shown (replace --help with your subcommand):\n\n```bash\n'
        block+="XDG_CONFIG_HOME=\${XDG_CONFIG_HOME:-$(printf '%q' "$ACFS_CLOUD_ROOT/.config")} XDG_DATA_HOME=\${XDG_DATA_HOME:-$(printf '%q' "$ACFS_CLOUD_ROOT/.local/share")} XDG_CACHE_HOME=\${XDG_CACHE_HOME:-$(printf '%q' "$ACFS_CLOUD_ROOT/.cache")} JSM_DISABLE_SELF_UPDATE=1 jsm --help"$'\n```\n\n'
        block+=$'Reuse existing JSM configuration. These command-scoped defaults preserve explicit XDG paths and leave HOME and the parent shell unchanged. JSM_PROFILE_ROOT, when set, takes precedence and must be writable. Configuration and cache paths do not redirect skill installation targets: inspect jsm config show and select writable skill directories supported by your provider before installing. Skill discovery and premium access still require their own checks.\n\n'
    fi
    if [[ "$ACFS_CLOUD_ROOT" != "$HOME" || -n "${STORAGE_ROOT:-}" || -n "${XDG_DATA_HOME:-}" ]]; then
        block+=$'For Agent Mail, keep the setup-selected mailbox in later tasks by prefixing each CLI command as shown (replace --help with your subcommand):\n\n```bash\n'
        block+="$(cloud_agent_mail_storage_env) am --help"$'\n```\n\n'
        block+=$'If Agent Mail is already configured, reuse its existing configuration. These command-scoped defaults retain the setup-selected archive, including a setup-relative path resolved from that directory. An explicit task STORAGE_ROOT still wins; XDG_DATA_HOME selects the archive when setup did not choose a STORAGE_ROOT. The commands do not change the parent shell\'s STORAGE_ROOT, DATABASE_URL, HOME or provider configuration. Existing configured state paths must be writable.\n\n'
    fi
    if [[ ${#installed[@]} -gt 0 ]]; then
        block+="$(printf '%s\n' "${installed[@]}")"$'\n'
    else
        block+="- (none installed)"$'\n'
    fi
    if [[ ${#missing[@]} -gt 0 ]]; then
        block+=$'\n'"Not installed at setup time:"$'\n\n'
        block+="$(printf '%s\n' "${missing[@]}")"$'\n'
    fi
    if [[ ${#refresh_failures[@]} -gt 0 ]]; then
        block+=$'\nRefresh failed, but the installed commands still pass their version checks:\n\n'
        block+="$(printf '%s\n' "${refresh_failures[@]}")"$'\n'
    fi
    if [[ ${#unverified[@]} -gt 0 ]]; then
        block+=$'\nRefresh failed and the remaining commands could not be verified:\n\n'
        block+="$(printf '%s\n' "${unverified[@]}")"$'\n'
    fi
    block+=$'\n'"Setup log: \`$ACFS_CLOUD_STATE_DIR/setup.log\` (per-tool logs in \`$ACFS_CLOUD_STATE_DIR/logs/\`)."
    block+=$'\n\nRe-run:\n\n```bash\n'
    # Setup-field overrides need not survive into a later task shell. Keep
    # the configured provider profile so repairs update the same instructions.
    if [[ "$ACFS_CLOUD_AGENT" == claude && -n "${CLAUDE_CONFIG_DIR:-}" ]]; then
        profile_name="CLAUDE_CONFIG_DIR"
        profile_path="$CLAUDE_CONFIG_DIR"
    elif [[ "$ACFS_CLOUD_AGENT" == codex && -n "${CODEX_HOME:-}" ]]; then
        profile_name="CODEX_HOME"
        profile_path="$CODEX_HOME"
    fi
    if [[ -n "$profile_name" ]]; then
        # Relative configuration paths refer to this setup directory, even
        # when the copied rerun is executed from another task's directory.
        [[ "$profile_path" == /* ]] || profile_path="$PWD/$profile_path"
        rerun_config="$profile_name=$(printf '%q' "$profile_path") "
    fi
    # Reuse the selected mailbox when setup-only state overrides vanished,
    # regardless of where the tools were installed. Retain which setting
    # selected it, so regenerating the guide is stable. These affect only
    # the setup child; never persist DATABASE_URL.
    if [[ -n "${STORAGE_ROOT:-}" ]]; then
        rerun_config+="$(cloud_agent_mail_storage_env) "
    elif [[ -n "${XDG_DATA_HOME:-}" ]]; then
        mail_data="$XDG_DATA_HOME"
        [[ "$mail_data" == /* ]] || mail_data="$PWD/$mail_data"
        rerun_config+="XDG_DATA_HOME=\${XDG_DATA_HOME:-$(printf '%q' "$mail_data")} "
    fi
    if [[ "$ACFS_CLOUD_REQUIRED" == 1 ]]; then
        rerun_config+="ACFS_CLOUD_REQUIRED=1 "
    fi
    # Buffer the complete successful bootstrap before executing any bytes.
    # The subshell contains the temporary variable and preserves curl failure.
    block+="( acfs_cloud_setup=\"\$(curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 5 --max-time 20 -A 'acfs (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)' -H 'Accept-Encoding: identity' $(printf '%q' "$ACFS_CLOUD_SCRIPT_URL"))\" && printf '%s\\n' \"\$acfs_cloud_setup\" | ${rerun_config}ACFS_REF=$(printf '%q' "$ACFS_REF") ACFS_CLOUD_SKILL_DIR=$(printf '%q' "$ACFS_CLOUD_SKILL_DIR") ACFS_CLOUD_ROOT=$(printf '%q' "$ACFS_CLOUD_ROOT") ACFS_CLOUD_TOOLS=$(printf '%q' "$ACFS_CLOUD_TOOLS") ACFS_CLOUD_TIMEOUT=$ACFS_CLOUD_TIMEOUT ACFS_CLOUD_AGENT=$ACFS_CLOUD_AGENT bash )"$'\n```\n'
    if [[ "$ACFS_CLOUD_AGENT" == codex ]]; then
        block+=$'\nUse Agent Mail as a CLI when it appears in the installed tool list. Hosted Codex MCP registration is not configured by this script.\n'
    elif [[ "$ACFS_CLOUD_AGENT" == generic ]]; then
        block+=$'\nLoad this guide explicitly in your agent instructions. Agent Mail is a CLI; provider MCP registration is not configured.\n'
    fi
    block+="$ACFS_CLOUD_GUIDE_END"

    printf '%s\n' "$block" > "$ACFS_CLOUD_WORK/tool-guide.md"
    if ! python3 - "$ACFS_CLOUD_GUIDE" "$ACFS_CLOUD_WORK" "$ACFS_CLOUD_GUIDE_BEGIN" "$ACFS_CLOUD_GUIDE_END" <<'PY'
# ACFS atomic tool guide: never truncate the live instructions or follow links.
import os, pathlib, stat, sys
path, work = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
begin, end = sys.argv[3:]
try:
    def reject_links():
        if any(parent.is_symlink() for parent in [path, *path.parents]):
            raise ValueError('Symlink in instruction path; existing instructions preserved')
    reject_links()
    snapshot = path.stat() if path.exists() else None
    if snapshot and not stat.S_ISREG(snapshot.st_mode):
        raise ValueError('Instruction destination is not a regular file')
    original = path.read_bytes() if snapshot else b''
    if snapshot:
        with os.fdopen(os.open(work / 'instructions-before-update', os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'wb') as backup:
            backup.write(original)
    kept, inside = [], False
    for line in original.decode('utf-8').splitlines(keepends=True):
        marker = line.rstrip('\r\n')
        if marker == begin:
            if inside:
                raise ValueError('Unbalanced ACFS guide markers')
            inside = True
        elif marker == end:
            if not inside:
                raise ValueError('Unbalanced ACFS guide markers')
            inside = False
        elif not inside:
            kept.append(line)
    if inside:
        raise ValueError('Unbalanced ACFS guide markers')
    while kept and not kept[-1].strip():
        kept.pop()
    preserved = ''.join(kept)
    if preserved and not preserved.endswith('\n'):
        preserved += '\n'
    content = (preserved + ('\n' if preserved else '')).encode() + (work / 'tool-guide.md').read_bytes()
    path.parent.mkdir(parents=True, exist_ok=True)
    reject_links()
    candidate = path.with_name('.' + path.name + '.acfs-' + work.name + '.tmp')
    with os.fdopen(os.open(candidate, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'wb') as output:
        output.write(content)
        output.flush()
        os.fsync(output.fileno())
    if snapshot:
        owner = candidate.stat()
        if (owner.st_uid, owner.st_gid) != (snapshot.st_uid, snapshot.st_gid):
            os.chown(candidate, snapshot.st_uid, snapshot.st_gid)
        candidate.chmod(stat.S_IMODE(snapshot.st_mode))
        reject_links()
        current = path.stat()
        fields = ('st_dev', 'st_ino', 'st_mtime_ns', 'st_ctime_ns', 'st_size', 'st_mode', 'st_uid', 'st_gid')
        if any(getattr(current, field) != getattr(snapshot, field) for field in fields) or path.read_bytes() != original:
            raise ValueError('Instructions changed while preparing the guide; candidate retained at ' + str(candidate))
        os.replace(candidate, path)
    else:
        # Exclusive creation cannot replace instructions that appeared meanwhile.
        # Retain the private candidate, like the rest of this run's staging.
        os.link(candidate, path)
except Exception as error:
    print(str(error), file=sys.stderr)
    sys.exit(1)
PY
    then
        cloud_warn "Could not publish the tool guide; existing instructions preserved. New guide: $ACFS_CLOUD_WORK/tool-guide.md"
        return 1
    fi
}

cloud_write_codex_skill() {
    [[ "$ACFS_CLOUD_AGENT" == codex && -n "$ACFS_CLOUD_SKILL_DIR" ]] || return 0
    # A saved environment Start skill was absent from a fresh hosted task's
    # catalog. Write the documented repository skill format; hosted catalog
    # loading is not guaranteed, so the guide remains usable by explicit path.
    # Never replace an existing skill, even one with the same name.
    if ! python3 - "$ACFS_CLOUD_SKILL_DIR" "$ACFS_CLOUD_GUIDE" "$ACFS_CLOUD_BIN_DIR" "$ACFS_CLOUD_STATE_DIR" "$ACFS_CLOUD_WORK" <<'PY'
import os, pathlib, shlex, sys
directory, guide, bins, state, work = sys.argv[1:]
if not pathlib.Path(guide).is_file():
    raise ValueError('Tool guide is missing; repository skill was not created')
content = '''---
name: acfs-cloud-tools
description: Use when starting coding work in this cloud repository, choosing tasks, or using Beads, Beads Viewer, Agent Mail, UBS, CASS, memory or skills. Load the installed flywheel tool guide and configure PATH; do not reinstall tools.
---

# ACFS cloud tools

Read the generated tool guide at {guide} and setup results at {log}.
In every task shell, run:

```bash
export PATH={bins}:"$PATH" JSM_DISABLE_SELF_UPDATE=1
```

Check `br --version`, `bv --version`, `ubs --version` and `jsm --version`.
Follow the guide's robot/JSON commands and use the repository's existing Beads tracker.
For a custom data root, follow the guide's CASS_DATA_DIR, CASS_MEMORY_HOME and JFP_HOME exports in each task shell; preserve existing overrides and keep any XDG_DATA_HOME/XDG_CONFIG_HOME writable.
Before using Agent Mail with a read-only HOME, follow the guide's command-scoped STORAGE_ROOT recipe; reuse existing configuration and preserve DATABASE_URL.
Before using JSM with a read-only HOME, follow the guide's command-scoped XDG recipe; reuse existing configuration and check skill installation targets separately.
Keep JSM_DISABLE_SELF_UPDATE=1 in each task shell so ordinary JSM commands retain the manifest-pinned executable; use verified cloud setup for tool refreshes.
Before using MS, follow the guide's local initialization and indexing steps in a writable project; reuse existing .ms/MS_ROOT/MS_CONFIG state.
Do not run the full VPS installer or build tools from source.
Agent Mail is available as a CLI; this skill does not configure hosted MCP.
'''.format(guide=shlex.quote(guide), log=shlex.quote(str(pathlib.Path(state) / 'setup.log')), bins=shlex.quote(bins))
path = pathlib.Path(directory) / 'SKILL.md'
def reject_links():
    if any(parent.is_symlink() for parent in [path, *path.parents]):
        raise ValueError('Symlink in repository skill path; existing files preserved: ' + str(path))
reject_links()
path.parent.mkdir(parents=True, exist_ok=True)
reject_links()
def check_existing():
    if path.is_symlink() or not path.is_file() or path.read_text() != content:
        raise ValueError('Existing repository skill retained unchanged: ' + str(path))
if path.exists():
    # Reuse a matching snapshot without needing directory write permission.
    check_existing()
else:
    # Publish a complete skill exclusively, just like a newly created guide.
    # An interrupted write leaves a private candidate, so setup can retry.
    candidate = path.with_name('.' + path.name + '.acfs-' + pathlib.Path(work).name + '.tmp')
    with os.fdopen(os.open(candidate, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'w', encoding='utf-8') as output:
        output.write(content)
        output.flush()
        os.fsync(output.fileno())
    reject_links()
    try:
        os.link(candidate, path)
    except FileExistsError:
        check_existing()
print('Repository skill for Codex: ' + str(path))
PY
    then
        cloud_warn "Could not create the Codex repository skill; use the generated guide explicitly"
        return 1
    fi
}

cloud_main() {
    set -uo pipefail
    local started tool bin status detail pid selected=" " needs_ast_grep=0 has_ast_grep=0
    local failed=0
    local -a pids=() tools=() requested=()
    started=$(date +%s)
    case "$ACFS_CLOUD_AGENT" in
        claude|codex|generic) ;;
        *) cloud_warn "ACFS_CLOUD_AGENT must be claude or codex or generic"; return 1 ;;
    esac
    ACFS_CLOUD_TOOLS="${ACFS_CLOUD_TOOLS:-$ACFS_CLOUD_DEFAULT_TOOLS}"
    # Split only on whitespace, never on checkout filenames matching a glob.
    # Flatten newlines because read otherwise stops after the first line.
    IFS=$' \t\n' read -r -a tools <<< "${ACFS_CLOUD_TOOLS//$'\n'/ }"
    ACFS_CLOUD_TIMEOUT="${ACFS_CLOUD_TIMEOUT:-180}"
    if [[ ! "$ACFS_CLOUD_TIMEOUT" =~ ^([1-9]|[1-9][0-9]|1[0-7][0-9]|180)$ ]]; then
        cloud_warn "ACFS_CLOUD_TIMEOUT must be an integer from 1 to 180"
        return 1
    fi
    if [[ "$(uname -s)-$(uname -m)" != "Linux-x86_64" ]]; then
        cloud_warn "Cloud bundles support Linux x86_64 only"
        return 1
    fi
    for bin in python3 curl timeout; do
        command -v "$bin" >/dev/null || { cloud_warn "Required command missing: $bin"; return 1; }
    done
    # Resolve the runtime dependency during setup, through the same pinned
    # bundle path. A UBS-only subset must not defer a GitHub download until
    # the agent's first scan, when network access may already be restricted.
    for tool in "${tools[@]}"; do
        [[ "$tool" == ubs ]] && needs_ast_grep=1
        [[ "$tool" == ast-grep ]] && has_ast_grep=1
    done
    if [[ "$needs_ast_grep" == 1 && "$has_ast_grep" == 0 ]]; then
        tools+=(ast-grep)
        ACFS_CLOUD_TOOLS+=" ast-grep"
        cloud_detail "Including ast-grep, required by UBS"
    fi
    ACFS_CLOUD_WORK="$(mktemp -d "${TMPDIR:-/tmp}/acfs-cloud.XXXXXX")" || return 1
    if ! mkdir -p "$ACFS_CLOUD_STATE_DIR/logs" "$ACFS_CLOUD_BIN_DIR" "$ACFS_CLOUD_WORK/status"; then
        cloud_warn "Cannot write the install directories; choose a writable ACFS_CLOUD_ROOT"
        return 1
    fi
    export PATH="$ACFS_CLOUD_BIN_DIR:$PATH"
    export ACFS_RAW ACFS_CLOUD_WORK ACFS_CLOUD_ROOT ACFS_CLOUD_STATE_DIR ACFS_CLOUD_BIN_DIR ACFS_CLOUD_TIMEOUT ACFS_CLOUD_TOOL_TABLE
    export -f cloud_install_tool_job cloud_promote_tool cloud_version cloud_run_bounded cloud_find_binary cloud_tool_field cloud_link_onto_path cloud_record

    cloud_step "ACFS cloud setup: $ACFS_CLOUD_TOOLS"
    cloud_detail "ACFS ref: $ACFS_REF, whole tool job timeout: ${ACFS_CLOUD_TIMEOUT}s"

    if (( ${#tools[@]} == 0 )); then
        cloud_warn "No cloud tools selected"
        failed=1
    fi
    for tool in "${tools[@]}"; do
        bin="$(cloud_tool_field "$tool" 3)"
        if [[ -z "$bin" ]]; then
            cloud_warn "Unknown tool '$tool' (known: $ACFS_CLOUD_DEFAULT_TOOLS)"
            failed=1
            continue
        fi
        [[ "$selected" == *" $tool "* ]] && continue
        selected+="$tool "
        requested+=("$tool")
        cloud_detail "Installing $tool"
        cloud_install_tool "$tool" &
        pids+=("$!")
    done
    for pid in "${pids[@]}"; do
        wait "$pid" 2>/dev/null || failed=1
    done

    if [[ "$ACFS_CLOUD_AGENT" == claude && -f "$ACFS_CLOUD_WORK/status/am" ]] && IFS='|' read -r status detail < "$ACFS_CLOUD_WORK/status/am" && [[ "$status" == "ok" ]]; then
        if cloud_register_agent_mail; then
            cloud_detail "$ACFS_CLOUD_MCP_DETAIL"
        else
            cloud_warn "Could not register Agent Mail with Claude Code (am CLI still works)"
        fi
    fi

    if cloud_write_guide; then
        cloud_write_codex_skill
    else
        failed=1
        cloud_warn "Guide publication failed; no new repository skill was created"
    fi
    if [[ "$ACFS_CLOUD_AGENT" == codex && -s "$(dirname "$ACFS_CLOUD_GUIDE")/AGENTS.override.md" ]]; then
        cloud_warn "Existing AGENTS.override.md takes precedence. Add a reference to $ACFS_CLOUD_GUIDE in your Start skill."
    fi

    cloud_step "Summary ($(( $(date +%s) - started ))s)"
    for tool in "${requested[@]}"; do
        if [[ ! -f "$ACFS_CLOUD_WORK/status/$tool" ]] || ! IFS='|' read -r status detail < "$ACFS_CLOUD_WORK/status/$tool"; then
            cloud_warn "$tool did not report a completed installation"
            failed=1
        elif [[ "$status" == "ok" ]]; then
            cloud_ok "$(printf '%-5s %s' "$tool" "$detail")"
        else
            failed=1
            cloud_warn "$(printf '%-5s %s' "$tool" "$detail")"
        fi
    done
    cloud_detail "Guide for $ACFS_CLOUD_AGENT: $ACFS_CLOUD_GUIDE; logs: $ACFS_CLOUD_STATE_DIR/logs/"
    cloud_detail "Retained staging: $ACFS_CLOUD_WORK"
    return "$failed"
}

if (( $# )); then
    if [[ $# != 1 || "$1" != --install-codex-guidance ]]; then
        cloud_warn "Usage: bash claude-code-web-setup.sh [--install-codex-guidance]"
        exit 2
    fi
    # Only this separate owner action writes repository instructions.
    project_root="$(git rev-parse --show-toplevel)" || exit 1
    python3 - "$project_root" <<'PY'
import fcntl, os, pathlib, stat, subprocess, sys

block = b'''<!-- BEGIN ACFS CODEX PROJECT GUIDANCE -->
When this checkout contains `.acfs-cloud/.codex/AGENTS.md` at its Git root,
read that guide before using the installed cloud tools. In each task shell run:

```bash
acfs_cloud_root="$(git rev-parse --show-toplevel)/.acfs-cloud"
if [[ -r "$acfs_cloud_root/.codex/AGENTS.md" ]]; then
    export PATH="$acfs_cloud_root/.local/bin:$PATH" JSM_DISABLE_SELF_UPDATE=1
fi
```

Use the guide's per-tool configuration and inspect `.acfs-cloud/.acfs/cloud/setup.log`
at the Git root for missing tools. When the guide is absent, continue with the
repository's usual tools.
<!-- END ACFS CODEX PROJECT GUIDANCE -->
'''
begin, end = block.splitlines()[0], block.splitlines()[-1]
try:
    root = pathlib.Path(sys.argv[1])
    directory = os.open(root, os.O_RDONLY | os.O_DIRECTORY)
    # Serialize concurrent installations without leaving a lock file in Git.
    fcntl.flock(directory, fcntl.LOCK_EX | fcntl.LOCK_NB)
    override = root / 'AGENTS.override.md'
    name = 'AGENTS.override.md' if os.path.lexists(override) else 'AGENTS.md'
    ignored = subprocess.run(['git', '-C', root, 'check-ignore', '--quiet', '--', name])
    if ignored.returncode != 1:
        raise ValueError(f'Cannot publish {name} across checkouts. Check Git ignore rules for that path.')
    flags = os.O_RDWR | os.O_APPEND | os.O_NOFOLLOW | os.O_NONBLOCK
    if os.path.lexists(root / name):
        entry = (root / name).lstat()
        if not stat.S_ISREG(entry.st_mode) or entry.st_nlink != 1:
            raise ValueError(f'{name} must be a regular file with one link.')
    else:
        flags |= os.O_CREAT | os.O_EXCL
    with os.fdopen(os.open(name, flags, 0o644, dir_fd=directory), 'r+b', buffering=0) as file:
        info = os.fstat(file.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
            raise ValueError(f'{name} must be a regular file with one link.')
        original = file.read(32769)
        if b'\x00' in original:
            raise ValueError(f'Existing {name} contains binary data.')
        if name == 'AGENTS.override.md' and not original.strip() and (root / 'AGENTS.md').exists():
            raise ValueError('Populating an empty override could hide existing AGENTS.md instructions.')
        if begin in original or end in original:
            if original.count(begin) == original.count(end) == 1 and block in original[:32768].replace(b'\r\n', b'\n'):
                print(f'{name} already includes the cloud guide.')
                sys.exit(0)
            raise ValueError(f'Existing ACFS project guidance in {name} differs. Review it before retrying.')
        newline = b'\r\n' if b'\r\n' in original else b'\n'
        separator = (newline if original.endswith(b'\n') else newline * 2) if original else b''
        addition = separator + block.replace(b'\n', newline)
        if info.st_size + len(addition) > 32768:
            raise ValueError(f'Appending the guide exceeds the default 32 KiB Codex project instruction budget. Review {name} first.')
        original.decode('utf-8')
        current = os.stat(name, dir_fd=directory, follow_symlinks=False)
        if (current.st_dev, current.st_ino, current.st_ctime_ns) != (info.st_dev, info.st_ino, info.st_ctime_ns):
            raise ValueError(f'{name} changed during setup. Review it before retrying.')
        if file.write(addition) != len(addition):
            raise OSError(f'Incomplete append to {name}. Review the file before retrying.')
        os.fsync(file.fileno())
        if not os.path.samestat(os.stat(name, dir_fd=directory, follow_symlinks=False), info):
            raise ValueError(f'{name} was replaced during setup. Review the current file.')
        if name == 'AGENTS.md' and os.path.lexists(override):
            raise ValueError('An AGENTS.override.md appeared during setup. Review the effective instructions.')
    print(f'Added Codex cloud guidance to {root / name}. Review and commit it to share it with fresh checkouts.')
except (OSError, ValueError) as error:
    sys.exit(f'Could not install project guidance: {error}')
PY
    exit $?
fi

case "$ACFS_CLOUD_REQUIRED" in
    0|1) ;;
    *) cloud_warn "ACFS_CLOUD_REQUIRED must be 0 or 1"; exit 1 ;;
esac
if [[ "$ACFS_CLOUD_ROOT" != /* || "$ACFS_CLOUD_ROOT" == / ]]; then
    cloud_warn "ACFS_CLOUD_ROOT must be an absolute directory other than /"
    exit "$ACFS_CLOUD_REQUIRED"
fi
if [[ "$ACFS_CLOUD_AGENT" == codex && -n "$ACFS_CLOUD_SKILL_DIR" && ( "$ACFS_CLOUD_SKILL_DIR" != /* || "$ACFS_CLOUD_SKILL_DIR" == / ) ]]; then
    cloud_warn "ACFS_CLOUD_SKILL_DIR must be an absolute directory other than /"
    exit "$ACFS_CLOUD_REQUIRED"
fi
if ! command -v python3 >/dev/null; then
    cloud_warn "Required command missing: python3"
    exit "$ACFS_CLOUD_REQUIRED"
fi
# Validate log destinations before tee or a job truncates an existing file.
# The same guard covers setup.log, every tool log and private MCP diagnostics.
if ! python3 - "$ACFS_CLOUD_STATE_DIR" "$ACFS_CLOUD_DEFAULT_TOOLS" <<'PY'
import pathlib, sys
state = pathlib.Path(sys.argv[1])
paths = [state / 'setup.log', *(state / 'logs' / (tool + '.log') for tool in [*sys.argv[2].split(), 'mcp'])]
for path in paths:
    if any(parent.is_symlink() for parent in [path, *path.parents]) or (path.exists() and (not path.is_file() or path.stat().st_nlink != 1)):
        print('Unsafe cloud log destination; existing files preserved: ' + str(path), file=sys.stderr)
        sys.exit(1)
PY
then
    exit "$ACFS_CLOUD_REQUIRED"
fi
if ! mkdir -p "$ACFS_CLOUD_STATE_DIR"; then
    cloud_warn "Cannot write $ACFS_CLOUD_STATE_DIR; choose a writable ACFS_CLOUD_ROOT"
    exit "$ACFS_CLOUD_REQUIRED"
fi
# Capture both the actual installer result and failures persisting the log.
set -o pipefail
( cloud_main "$@" ) 2>&1 | tee "$ACFS_CLOUD_STATE_DIR/setup.log" >&2 || exit "$ACFS_CLOUD_REQUIRED"
exit 0
