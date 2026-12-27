#!/usr/bin/env bash
# shellcheck disable=SC1091
# ============================================================
# ACFS Installer - Security Verification Library
# Provides checksum verification and HTTPS enforcement
#
# NOTE: This file is intended to be *sourced* by other scripts. Do not enable
# global strict mode here, since it would leak `set -euo pipefail` into callers.
# When executed directly, strict mode is enabled in the entrypoint below.
# ============================================================

_acfs_security_source="${BASH_SOURCE[0]}"
_acfs_security_source_dir="."
case "$_acfs_security_source" in
    */*) _acfs_security_source_dir="${_acfs_security_source%/*}" ;;
esac
SECURITY_SCRIPT_DIR="$(cd "$_acfs_security_source_dir" && pwd -P)"
unset _acfs_security_source _acfs_security_source_dir

# Ensure we have logging functions available
if [[ -z "${ACFS_BLUE:-}" ]]; then
    # shellcheck source=logging.sh
    source "$SECURITY_SCRIPT_DIR/logging.sh" 2>/dev/null || true
fi

# Fallback logging if logging.sh was not sourced or failed to load
if ! declare -f log_success &>/dev/null; then
    log_success() { printf "OK: %s\n" "$1" >&2; }
    log_error()   { printf "ERROR: %s\n" "$1" >&2; }
    log_info()    { printf "INFO: %s\n" "$1" >&2; }
    log_warn()    { printf "WARN: %s\n" "$1" >&2; }
    log_step()    { printf "[%s] %s\n" "$1" "$2" >&2; }
    log_detail()  { printf "  %s\n" "$1" >&2; }
    log_fatal()   { printf "FATAL: %s\n" "$1" >&2; exit 1; }
fi

# Color aliases for backward compatibility (used by display functions below)
# Respects NO_COLOR standard via logging.sh's ACFS_* variables.
# Use ${var-default} (not ${var:-default}) to preserve empty strings.
# Related: bd-39ye
CYAN="${ACFS_BLUE-\033[0;36m}"
DIM="${ACFS_GRAY-\033[0;90m}"
NC="${ACFS_NC-\033[0m}"
RED="${ACFS_RED-\033[0;31m}"
GREEN="${ACFS_GREEN-\033[0;32m}"
YELLOW="${ACFS_YELLOW-\033[0;33m}"

# ============================================================
# Configuration
# ============================================================

ACFS_REPO_OWNER="${ACFS_REPO_OWNER:-Dicklesworthstone}"
ACFS_REPO_NAME="${ACFS_REPO_NAME:-agentic_coding_flywheel_setup}"
ACFS_CHECKSUMS_REF="${ACFS_CHECKSUMS_REF:-main}"

acfs_security_system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
    if [[ "$name" == timeout ]]; then
        acfs_gnu_timeout_path
        return $?
    fi
    case "$name" in
        .|..)
            return 1
            ;;
        *[!A-Za-z0-9._+-]*)
            return 1
            ;;
    esac

    for candidate in \
        "/usr/bin/$name" \
        "/bin/$name" \
        "/usr/local/bin/$name" \
        "/usr/local/sbin/$name" \
        "/usr/sbin/$name" \
        "/sbin/$name"
    do
        if [[ -x "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    return 1
}

acfs_security_curl_binary_path() {
    acfs_security_system_binary_path curl
}

acfs_security_required_binary_path() {
    local name="${1:-}"
    local path=""

    path="$(acfs_security_system_binary_path "$name" 2>/dev/null || true)"
    if [[ -z "$path" ]]; then
        log_error "No trusted $name binary available"
        return 127
    fi

    printf '%s\n' "$path"
}

acfs_security_hash_tool() {
    local sha256sum_bin=""
    local shasum_bin=""

    sha256sum_bin="$(acfs_security_system_binary_path sha256sum 2>/dev/null || true)"
    if [[ -n "$sha256sum_bin" ]]; then
        printf 'sha256sum:%s\n' "$sha256sum_bin"
        return 0
    fi

    shasum_bin="$(acfs_security_system_binary_path shasum 2>/dev/null || true)"
    if [[ -n "$shasum_bin" ]]; then
        printf 'shasum:%s\n' "$shasum_bin"
        return 0
    fi

    return 1
}

acfs_security_mktemp() {
    local mktemp_bin=""

    mktemp_bin="$(acfs_security_required_binary_path mktemp)" || return $?
    if [[ "$#" -gt 0 ]]; then
        "$mktemp_bin" "$@"
    else
        "$mktemp_bin"
    fi
}

# Private temp file in a system temp directory rather than caller-controlled
# TMPDIR, so a privileged caller can hand it to the target user. /tmp is often
# a tmpfs with per-user quotas (systemd 256+ usrquota): once a user's share is
# spent every write there fails with EDQUOT while df still shows free space,
# and every verified installer failed. Use the first directory that takes a
# test write of PROBE_BYTES (default 1 MiB); the file is returned empty.
ACFS_SECURITY_SYSTEM_TMP_DIRS=(/tmp /var/tmp)
acfs_security_system_mktemp() {
    local name="${1:-}" probe_bytes="${2:-1048576}" dir="" file="" head_bin=""

    [[ "$name" == *XXXXXX && "$name" != */* ]] || return 1
    [[ "$probe_bytes" =~ ^[0-9]{1,9}$ ]] || return 1
    head_bin="$(acfs_security_required_binary_path head 2>/dev/null)" || head_bin=""
    for dir in "${ACFS_SECURITY_SYSTEM_TMP_DIRS[@]}"; do
        [[ -d "$dir" && -w "$dir" ]] || continue
        file="$(acfs_security_mktemp "$dir/$name" 2>/dev/null)" || continue
        if [[ -z "$head_bin" ]] || "$head_bin" -c "$probe_bytes" /dev/zero > "$file" 2>/dev/null; then
            if : > "$file"; then
                printf '%s\n' "$file"
                return 0
            fi
        fi
        _acfs_remove_temp_files "$file"
    done
    return 1
}

acfs_security_cat_file() {
    local cat_bin=""
    local file="${1:-}"

    [[ -r "$file" ]] || {
        log_error "Cannot read file: $file"
        return 1
    }

    cat_bin="$(acfs_security_required_binary_path cat)" || return $?
    "$cat_bin" "$file"
}

acfs_security_mkdir_p() {
    local mkdir_bin=""
    local dir="${1:-}"

    [[ -n "$dir" ]] || return 1
    mkdir_bin="$(acfs_security_required_binary_path mkdir)" || return $?
    "$mkdir_bin" -p "$dir"
}

# Allocate upstream scratch and authenticated release staging with one contract.
# RUNNER and its optional prefix arguments must execute argv as the target user
# with HOME set to TARGET_HOME. Never repair with elevated privileges. The Python
# child owns its umask, all directory descriptors, and the entire allocation;
# splitting this into mkdir/chmod/mktemp calls would reopen replacement races.
# Usage: acfs_prepare_installer_tmpdir HOME TOOL [RUNNER [ARG ...]]
acfs_prepare_installer_tmpdir() {
    local staging_home="${1:-}" staging_tool="${2:-}"
    local staging_python="" staging_timeout=""
    [[ $# -ge 2 ]] || {
        log_error "Installer staging requires a target home and tool name"
        return 1
    }
    shift 2
    staging_python="$(acfs_security_required_binary_path python3)" || return $?
    staging_timeout="$(acfs_security_required_binary_path timeout)" || return $?
    "$@" "$staging_timeout" --signal=KILL 15 "$staging_python" -I - \
        "$staging_home" "$staging_tool" <<'ACFS_INSTALLER_STAGING_PY'
import errno
import grp
import os
import pwd
import re
import secrets
import stat
import sys


class UnsafeStaging(ValueError):
    pass


home, tool = sys.argv[1:]
uid = os.geteuid()
gid = os.getegid()
held = []
flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC


def identity(info):
    # Directory size/timestamps change during legitimate concurrent allocation.
    return (info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_gid)


def refuse(path, reason, info=None, recovery=None):
    observed = (f"uid={info.st_uid}, gid={info.st_gid}, "
                f"mode={stat.S_IMODE(info.st_mode):04o}" if info else
                "uid=unknown, gid=unknown, mode=unknown")
    expected = (f"a real directory owned by uid {uid}, with no group/other write; "
                "system ancestors must be owned by root or that uid")
    if recovery is None:
        recovery = ("Stop concurrent installers and inspect this exact component and its parent; "
                    "restore a real directory with the expected owner and permissions, then retry. "
                    "Do not recursively chmod/chown or follow a symlink to repair it.")
    raise UnsafeStaging(f"Installer staging refused {path!r}: {reason} ({observed}); "
                        f"expected {expected}. Recovery: {recovery}")


def named_info(parent, name, path):
    try:
        return os.stat(name, dir_fd=parent, follow_symlinks=False)
    except OSError as error:
        refuse(path, f"cannot inspect component: {error.strerror}")


def fence():
    # Recheck every retained descriptor AND its name relative to its retained
    # parent. A renamed parent cannot redirect a child check to another tree.
    for node in held:
        current = os.fstat(node["fd"])
        if identity(current) != node["identity"]:
            refuse(node["path"], "directory ownership, permissions or identity changed", current)
        if node["parent"] is not None:
            named = named_info(node["parent"], node["name"], node["path"])
            if identity(named) != identity(current):
                refuse(node["path"], "directory path was replaced during validation", named)


def private_group():
    # Only migrate the old user-private-group layout. A matching effective gid
    # alone is insufficient: it may be a deliberately shared primary group.
    try:
        account = pwd.getpwuid(uid)
        group = grp.getgrgid(gid)
        return (account.pw_gid == gid and group.gr_name == account.pw_name
                and not (set(group.gr_mem) - {account.pw_name})
                and not any(other.pw_uid != uid and other.pw_gid == gid
                            for other in pwd.getpwall()))
    except (KeyError, OSError):
        return False


def has_shared_acl(fd, path, info):
    # A named-user/default ACL can deliberately share a UPG-owned directory.
    # Changing its mask would revoke that sharing, so do not migrate it.
    for attribute in ("system.posix_acl_access", "system.posix_acl_default"):
        try:
            if os.getxattr(fd, attribute):
                return True
        except OSError as error:
            if error.errno not in (errno.ENODATA, errno.ENOTSUP, errno.EOPNOTSUPP):
                refuse(path, f"cannot inspect sharing ACL: {error.strerror}", info)
    return False


def open_directory(parent, name, path, role, create=False, exclusive=False):
    created = False
    try:
        before = os.stat(name, dir_fd=parent, follow_symlinks=False)
        if exclusive:
            raise FileExistsError(path)
    except FileNotFoundError:
        if not create:
            refuse(path, "required ancestor does not exist")
        fence()
        try:
            os.mkdir(name, 0o700, dir_fd=parent)
            created = True
        except FileExistsError:
            if exclusive:
                raise
        except OSError as error:
            refuse(path, f"cannot create private directory: {error.strerror}")
        before = named_info(parent, name, path)
    except FileExistsError:
        raise
    except OSError as error:
        refuse(path, f"cannot inspect component: {error.strerror}")
    if not stat.S_ISDIR(before.st_mode):
        kind = "symlink component" if stat.S_ISLNK(before.st_mode) else "non-directory component"
        refuse(path, kind, before)
    allowed_owners = (0, uid) if role == "system" else (uid,)
    if before.st_uid not in allowed_owners:
        refuse(path, "foreign ownership; no permissions were changed", before)
    try:
        fd = os.open(name, flags, dir_fd=parent)
    except OSError as error:
        refuse(path, f"cannot open component without following symlinks: {error.strerror}", before)
    node = {"fd": fd, "name": name, "path": path, "parent": parent,
            "identity": identity(before)}
    held.append(node)
    current = os.fstat(fd)
    if identity(current) != identity(before):
        refuse(path, "directory path was replaced while opening", current)
    mode = stat.S_IMODE(current.st_mode)
    # A root-owned sticky system temp directory protects an owned child from
    # other users' rename/unlink. Never extend this exception to HOME or cache.
    sticky_system_tmp = (role == "system" and path in ("/tmp", "/var/tmp")
                         and current.st_uid == 0 and mode == 0o1777)
    if mode & 0o022 and not sticky_system_tmp:
        dedicated = role in ("acfs", "installer-tmp")
        repairable = (dedicated and not created and current.st_gid == gid
                      and mode & 0o020 and not mode & 0o7002 and private_group()
                      and not has_shared_acl(fd, path, current))
        if not repairable:
            recovery = ("This component is shared or outside ACFS's private staging directories; "
                        "ACFS left its permissions unchanged. Ask its owner to review sharing and "
                        "remove group/other write only if it is intended to be private, or use a "
                        "private, non-symlinked home/cache. Retry after that deliberate repair.")
            refuse(path, "group/other-writable ancestor is not eligible for scoped repair", current,
                   recovery)
        # The parent is already safe. Pin the object before and after fchmod;
        # never chmod a pathname that a group writer could substitute.
        fence()
        tightened = mode & ~0o022
        os.fchmod(fd, tightened)
        after = os.fstat(fd)
        expected = (current.st_dev, current.st_ino, stat.S_IFDIR | tightened,
                    current.st_uid, current.st_gid)
        if identity(after) != expected:
            refuse(path, "directory changed during scoped permission repair", after)
        node["identity"] = identity(after)
        fence()
        print(f"Installer staging: tightened owned ACFS directory {path!r} "
              f"(uid={uid}, gid={gid}, mode={mode:04o} -> {tightened:04o}); "
              "shared home/cache permissions were not changed.", file=sys.stderr)
    if created and mode != 0o700:
        refuse(path, "new staging directory is not private (0700)", current)
    fence()
    return fd


try:
    if (home != os.environ.get("HOME") or not home.startswith("/") or home == "/"
            or os.path.normpath(home) != home or any(char in home for char in "\r\n\x00")):
        refuse(home, "invalid target home; it must be canonical, absolute and match the target HOME")
    if not re.fullmatch(r"[A-Za-z0-9._+-]+", tool) or tool in (".", ".."):
        refuse(home, "invalid installer tool name")
    # Isolated process only: callers retain their umask, including 002.
    os.umask(0o077)
    parent = open_directory(None, "/", "/", "system")
    path = ""
    parts = home.split("/")[1:]
    for index, part in enumerate(parts):
        path += "/" + part
        parent = open_directory(parent, part, path,
                                "home" if index == len(parts) - 1 else "system")
    for part, role in ((".cache", "cache"), ("acfs", "acfs"), ("installer-tmp", "installer-tmp")):
        path += "/" + part
        parent = open_directory(parent, part, path, role, create=True)
    for attempt in range(16):
        name = tool + "." + secrets.token_hex(16)
        try:
            open_directory(parent, name, path + "/" + name, "run", create=True, exclusive=True)
            break
        except FileExistsError:
            continue
    else:
        refuse(path, "could not allocate an exclusive private staging directory")
    fence()
    print(path + "/" + name)
except UnsafeStaging as error:
    print(error, file=sys.stderr)
    sys.exit(1)
except OSError as error:
    component = held[-1]["path"] if held else home
    info = os.fstat(held[-1]["fd"]) if held else None
    try:
        refuse(component, f"filesystem operation failed: {error.strerror}", info)
    except UnsafeStaging as diagnostic:
        print(diagnostic, file=sys.stderr)
    sys.exit(1)
finally:
    for node in reversed(held):
        os.close(node["fd"])
ACFS_INSTALLER_STAGING_PY
}

acfs_security_sort_lines() {
    local sort_bin=""

    sort_bin="$(acfs_security_required_binary_path sort)" || return $?
    # Locale-independent ordering so a maintainer laptop (en_US.UTF-8) and the
    # systemd monitor (no locale) produce byte-identical checksums.yaml.
    LC_ALL=C "$sort_bin"
}

acfs_security_date() {
    local date_bin=""

    date_bin="$(acfs_security_required_binary_path date)" || return $?
    "$date_bin" "$@"
}

# Check if running in interactive mode
# Returns 0 if interactive, 1 if non-interactive
_acfs_is_interactive() {
    [[ "${ACFS_INTERACTIVE:-true}" == "true" ]] || return 1

    # Prefer /dev/tty so curl|bash (stdin is a pipe) can still prompt safely.
    if [[ -e /dev/tty ]] && (exec 3<>/dev/tty) 2>/dev/null; then
        return 0
    fi

    [[ -t 0 ]]
}

# curl defaults: enforce HTTPS (including redirects) when supported
ACFS_CURL_BIN=""
ACFS_CURL_BASE_ARGS=()
# Honest client identity for every ACFS download: name this project, never
# borrow another product's or company's crawler User-Agent.
ACFS_HTTP_USER_AGENT='acfs (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)'

acfs_security_configure_curl() {
    local curl_help=""

    ACFS_CURL_BIN="$(acfs_security_curl_binary_path 2>/dev/null || true)"
    # Pin executable bytes, not an HTTP compression envelope. Asking for the
    # identity representation also keeps download-size limits on those bytes.
    ACFS_CURL_BASE_ARGS=(-q -A "$ACFS_HTTP_USER_AGENT" -H 'Accept-Encoding: identity' --connect-timeout 30 --max-time 300 -fsSL)

    if [[ -n "$ACFS_CURL_BIN" ]] && curl_help="$("$ACFS_CURL_BIN" --help all 2>/dev/null)" && [[ "$curl_help" == *"--proto"* ]]; then
        ACFS_CURL_BASE_ARGS=(-q -A "$ACFS_HTTP_USER_AGENT" -H 'Accept-Encoding: identity' --proto '=https' --proto-redir '=https' --connect-timeout 30 --max-time 300 -fsSL)
    fi
}

acfs_security_configure_curl

acfs_curl() {
    if [[ -z "$ACFS_CURL_BIN" || ! -x "$ACFS_CURL_BIN" ]]; then
        acfs_security_configure_curl
        if [[ -z "$ACFS_CURL_BIN" || ! -x "$ACFS_CURL_BIN" ]]; then
            log_error "No trusted curl binary available"
            return 127
        fi
    fi

    "$ACFS_CURL_BIN" "${ACFS_CURL_BASE_ARGS[@]}" "$@"
}

# Automatic retries for transient network errors (fast total budget).
ACFS_CURL_RETRY_DELAYS=(0 5 15)

acfs_is_retryable_curl_exit_code() {
    local exit_code="${1:-0}"
    case "$exit_code" in
        6|7|28|35|52|56) return 0 ;; # DNS/connect/timeout/SSL/empty reply/recv error
        *) return 1 ;;
    esac
}

# Decide whether an HTTP status is worth retrying.
#
# curl collapses EVERY HTTP >= 400 into exit code 22, so the exit code alone
# cannot tell a rate limit from a genuine 404. Retrying on bare 22 would hammer
# a missing URL forever; refusing to retry 22 - the behaviour before this change
# - treats a rate limit as PERMANENT, which is backwards, since rate limiting is
# the most retryable failure there is. A real client install died this way:
# raw.githubusercontent.com answered 429 and the install never started.
#
# Retry: 429 (rate limited), 503 (unavailable), 502/504 (transient gateway).
# Fatal: 404 and 403 - retrying cannot change the answer.
acfs_is_retryable_http_status() {
    local http_status="${1:-0}"
    case "$http_status" in
        429|503|502|504) return 0 ;;
        *) return 1 ;;
    esac
}

# Seconds to wait per the server's Retry-After header, echoed on stdout.
# Empty when absent or unusable. Honouring the server's own number is both
# politer and more effective than guessing, and it is what lifts a 429 soonest.
# Supports the delta-seconds form; an HTTP-date form is ignored deliberately
# rather than mis-parsed into a wrong delay.
acfs_retry_after_seconds() {
    local headers_file="${1:-}"
    [[ -s "$headers_file" ]] || return 0
    local value=""
    value="$(grep -i '^retry-after:' "$headers_file" 2>/dev/null | tail -1 \
        | sed 's/^[Rr]etry-[Aa]fter:[[:space:]]*//; s/[[:space:]]*$//' || true)"
    [[ "$value" =~ ^[0-9]+$ ]] || return 0
    # Clamp so a hostile or absurd header cannot stall an install indefinitely.
    (( value > 300 )) && value=300
    printf '%s' "$value"
}

# Bound on a body decoded because the server ignored the identity request.
ACFS_DOWNLOAD_MAX_DECODED_BYTES="${ACFS_DOWNLOAD_MAX_DECODED_BYTES:-16777216}"

# Print the content coding of the final response in a curl -D dump. With -L the
# dump holds every hop; only the last status block describes the saved body.
acfs_response_content_encoding() {
    local headers_file="${1:-}"
    [[ -s "$headers_file" ]] || return 0
    awk '
        { line = $0; sub(/\r$/, "", line) }
        line ~ /^HTTP\// { encoding = "" }
        tolower(line) ~ /^content-encoding:/ {
            sub(/^[^:]*:[ \t]*/, "", line)
            sub(/[ \t]+$/, "", line)
            encoding = tolower(line)
        }
        END { print encoding }
    ' "$headers_file"
}

# acfs_curl asks for identity, but a CDN can still answer from a cached gzip
# object: antigravity.google did on ~1 in 6 fetches (2026-10-12), so its pin
# looked like it flapped between two installers. Pins cover the decoded
# representation, so undo a declared gzip coding in place and refuse any other.
acfs_decode_content_encoding() {
    local headers_file="$1"
    local body_file="$2"
    local name="${3:-download}"
    local encoding="" gzip_bin="" head_bin="" mv_bin="" decoded="" size=""
    local decoded_ok=false

    encoding="$(acfs_response_content_encoding "$headers_file")" || return 1
    case "$encoding" in
        ""|identity) return 0 ;;
        gzip|x-gzip) ;;
        *)
            log_error "$name: server sent Content-Encoding '$encoding' instead of identity bytes"
            return 1
            ;;
    esac

    gzip_bin="$(acfs_security_required_binary_path gzip)" || return 1
    head_bin="$(acfs_security_required_binary_path head)" || return 1
    mv_bin="$(acfs_security_required_binary_path mv)" || return 1
    decoded="$(acfs_security_mktemp "${body_file}.decoded.XXXXXX")" || return 1

    # The subshell owns pipefail so a corrupt body fails here, not the caller.
    if ( set -o pipefail
         "$gzip_bin" -dc < "$body_file" \
             | "$head_bin" -c "$((ACFS_DOWNLOAD_MAX_DECODED_BYTES + 1))" > "$decoded" ); then
        decoded_ok=true
    fi
    size="$(acfs_security_file_size "$decoded" 2>/dev/null || echo 0)"
    if (( size > ACFS_DOWNLOAD_MAX_DECODED_BYTES )); then
        log_error "$name: gzip-coded response decodes past ${ACFS_DOWNLOAD_MAX_DECODED_BYTES} bytes"
    elif [[ "$decoded_ok" != true ]]; then
        log_error "$name: server declared gzip coding but the body did not decode"
    elif "$mv_bin" -f -- "$decoded" "$body_file"; then
        log_info "$name: decoded an unrequested gzip response to its identity bytes"
        return 0
    fi
    _acfs_remove_temp_files "$decoded"
    return 1
}

acfs_is_github_download_url() {
    local url="${1:-}"
    local authority=""
    local host=""

    [[ "$url" == https://* ]] || return 1
    authority="${url#https://}"
    authority="${authority%%[/?#]*}"
    [[ -n "$authority" && "$authority" != *"@"* ]] || return 1
    host="${authority%%:*}"
    host="${host,,}"
    case "$host" in
        github.com|api.github.com|codeload.github.com|raw.githubusercontent.com)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# Download URL to a file with retries.
# Arguments:
#   $1 - URL
#   $2 - Output path
#   $3 - Name (for logging)
# Returns: 0 on success, curl exit code on failure
#
# For GitHub URLs, uses github_fetch_with_backoff for rate limit handling.
# Related: bd-1lug
acfs_download_to_file() {
    local url="$1"
    local output_path="$2"
    local name="${3:-$url}"
    local output_dir="${output_path%/*}"

    if [[ "$output_dir" == "$output_path" ]]; then
        output_dir="."
    elif [[ -z "$output_dir" ]]; then
        output_dir="/"
    fi

    # Ensure parent dir exists
    acfs_security_mkdir_p "$output_dir" || return $?

    # Metadata maintenance can retain all evidence without loading the normal
    # GitHub retry helper (which has its own cleanup). A failed single attempt
    # stays failed, and both response headers and any partial body survive.
    if [[ "${ACFS_SECURITY_RETAIN_TEMP_FILES:-false}" == "true" ]]; then
        local retained_headers="${output_path}.headers" retained_raw="${output_path}.wire" retained_status=0 retained_cat_bin=""
        # Sidecars share the random body's private parent and fixed suffixes:
        # reviewers can recover the exact response for a hashed body without
        # trusting a pathname embedded in remote data. Never overwrite evidence.
        ( umask 077; set -o noclobber; : > "$retained_headers" ) || return 1
        if [[ ! -e "$output_path" ]]; then
            ( umask 077; set -o noclobber; : > "$output_path" ) || return 1
        fi
        printf 'Retaining download headers: %s\n' "$retained_headers" >&2
        if acfs_curl -A "$ACFS_HTTP_USER_AGENT" \
            --proto '=https' --proto-redir '=https' \
            --connect-timeout 15 --max-time 45 --max-filesize 1048576 \
            "$url" -o "$output_path" -D "$retained_headers"; then
            retained_status=0
        else
            retained_status=$?
        fi
        # Content-Encoding decoding replaces output_path. Keep curl's response
        # entity too, including partial bodies on failed transfers. Curl has
        # already removed HTTP transfer framing; .wire retains content coding.
        retained_cat_bin="$(acfs_security_required_binary_path cat)" || return 1
        ( umask 077; set -o noclobber; "$retained_cat_bin" "$output_path" > "$retained_raw" ) || return 1
        printf 'Retaining raw response: %s\n' "$retained_raw" >&2
        (( retained_status == 0 )) || return "$retained_status"
        acfs_decode_content_encoding "$retained_headers" "$output_path" "$name"
        return $?
    fi

    # Use GitHub-specific backoff only for an exact approved GitHub origin.
    if acfs_is_github_download_url "$url"; then
        # Load github_api.sh if not already loaded
        if ! declare -f github_fetch_with_backoff &>/dev/null; then
            local github_lib="$SECURITY_SCRIPT_DIR/github_api.sh"
            if [[ -r "$github_lib" ]]; then
                # shellcheck source=github_api.sh
                source "$github_lib"
            fi
        fi

        # Use backoff if available, fallback to standard fetch
        if declare -f github_fetch_with_backoff &>/dev/null; then
            github_fetch_with_backoff "$url" "$output_path" "$name"
            return $?
        fi
    fi

    # Standard retry logic for non-GitHub URLs
    local max_attempts="${#ACFS_CURL_RETRY_DELAYS[@]}"
    if (( max_attempts == 0 )); then
        ACFS_CURL_RETRY_DELAYS=(0 5 15)
        max_attempts="${#ACFS_CURL_RETRY_DELAYS[@]}"
    fi

    local retries=$((max_attempts - 1))
    local attempt delay status=0

    for ((attempt=0; attempt<max_attempts; attempt++)); do
        # Capture response headers alongside the body so an HTTP failure can be
        # classified by STATUS rather than by curl's catch-all exit 22.
        local hdr_file=""
        hdr_file="$(mktemp "${TMPDIR:-/tmp}/acfs-hdr.XXXXXX" 2>/dev/null || true)"

        if [[ -n "$hdr_file" ]]; then
            acfs_curl "$url" -o "$output_path" -D "$hdr_file"
        else
            acfs_curl "$url" -o "$output_path"
        fi
        status=$?

        if (( status == 0 )); then
            if [[ -n "$hdr_file" ]] && ! acfs_decode_content_encoding "$hdr_file" "$output_path" "$name"; then
                _acfs_remove_temp_files "$hdr_file"
                return 1
            fi
            (( attempt > 0 )) && log_info "Succeeded on retry ${attempt} for fetching ${name}"
            [[ -n "$hdr_file" ]] && _acfs_remove_temp_files "$hdr_file"
            return 0
        fi

        local retryable=1
        local server_delay=""
        local http_status=""
        if acfs_is_retryable_curl_exit_code "$status"; then
            retryable=0
        elif (( status == 22 )) && [[ -n "$hdr_file" ]]; then
            # curl exit 22 == "HTTP >= 400". Read the actual status line to tell
            # a retryable 429/503 from a fatal 404/403.
            http_status="$(grep -oE '^HTTP/[0-9.]+ [0-9]{3}' "$hdr_file" 2>/dev/null \
                | tail -1 | awk '{print $2}' || true)"
            if [[ -n "$http_status" ]] && acfs_is_retryable_http_status "$http_status"; then
                retryable=0
                server_delay="$(acfs_retry_after_seconds "$hdr_file")"
            elif [[ -n "$http_status" ]]; then
                log_error "HTTP ${http_status} for ${name} is not retryable"
            fi
        fi

        [[ -n "$hdr_file" ]] && _acfs_remove_temp_files "$hdr_file"

        if (( retryable != 0 )); then
            return "$status"
        fi
        if (( attempt + 1 >= max_attempts )); then
            break
        fi

        delay="${ACFS_CURL_RETRY_DELAYS[$((attempt + 1))]}"
        if [[ -n "$server_delay" ]]; then
            delay="$server_delay"
            log_info "Retry $((attempt + 1))/${retries} for fetching ${name} after HTTP ${http_status} (honouring Retry-After: ${delay}s)..."
        else
            log_info "Retry $((attempt + 1))/${retries} for fetching ${name} (waiting ${delay}s)..."
        fi
        sleep "$delay"
    done

    log_error "Failed to download $name after $max_attempts attempts (exit code $status)"
    return "$status"
}

# BEGIN ACFS GROK COMMAND HELPERS
# The generator embeds this exact block in Grok's child-shell checks. Keep it
# self-contained: the updater runs the same functions as the target user.
# This checks command ownership, not the authenticity of the downloaded binary.
acfs_gnu_timeout_path() {
    # Ubuntu 26.04's uutils timeout cannot KILL TERM-resistant descendants.
    local version=""
    if [[ -x /usr/bin/gnutimeout ]]; then
        builtin printf '%s\n' /usr/bin/gnutimeout
    elif [[ -x /usr/bin/timeout ]] && version="$(LC_ALL=C /usr/bin/timeout --version 2>/dev/null)" \
        && [[ "$version" == 'timeout (GNU coreutils) '* ]]; then
        builtin printf '%s\n' /usr/bin/timeout
    else
        return 1
    fi
}

acfs_grok_payload_path() {
    local arch=""
    [[ "${HOME:-}" == /* && "$HOME" != / ]] || return 1
    [[ "$(/usr/bin/uname -s)" == Linux ]] || return 1
    arch="$(/usr/bin/uname -m)" || return 1
    case "$arch" in
        x86_64|amd64) arch=x86_64 ;;
        aarch64|arm64) arch=aarch64 ;;
        *) return 1 ;;
    esac
    printf '%s/.grok/downloads/grok-linux-%s\n' "${HOME%/}" "$arch"
}

# Grok's own self-updater keeps each release beside the installer's payload as
# grok-<version>-linux-<arch> and repoints ~/.grok/bin to it. A command bound to
# one of those regular files is still Grok's: it neither conflicts with the
# installer nor stops Grok from being ready. Nothing here executes the file.
acfs_grok_is_self_update_payload() {
    local candidate="${1:-}" payload="" resolved="" dir="" arch=""
    [[ -n "$candidate" ]] || return 1
    payload="$(acfs_grok_payload_path)" || return 1
    arch="${payload##*/grok-linux-}"
    resolved="$(/usr/bin/readlink -e -- "$candidate")" || return 1
    dir="$(/usr/bin/readlink -m -- "${payload%/*}")" || return 1
    [[ "${resolved%/*}" == "$dir" && -f "$resolved" && -x "$resolved" ]] || return 1
    [[ "${resolved##*/}" =~ ^grok-[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9._]+)?-linux-${arch}$ ]]
}

acfs_grok_check() {
    local mode="${1:-ready}" payload="" primary_bin="" record="" record_size="" timeout_bin=""
    local cursor_dir="" candidate="" name="" resolved="" expected=""
    local -a cursor_dirs=() bin_dirs=()
    case "$mode" in preflight|ready) ;; *) return 1 ;; esac
    payload="$(acfs_grok_payload_path)" || {
        printf 'Grok CLI: cannot determine the target Linux payload path.\n' >&2
        return 1
    }
    primary_bin="${ACFS_BIN_DIR:-$HOME/.local/bin}"
    [[ "$primary_bin" == /* && "$primary_bin" != / ]] || return 1

    # The verified installer uses a clean environment, whereas an existing
    # Cursor session may use either override. Check all relevant records so a
    # discarded environment selector cannot authorize replacing its commands.
    cursor_dirs=("$HOME/.cursor")
    [[ -z "${CURSOR_CONFIG_DIR:-}" ]] || cursor_dirs+=("$CURSOR_CONFIG_DIR")
    [[ -z "${XDG_CONFIG_HOME:-}" ]] || cursor_dirs+=("$XDG_CONFIG_HOME/cursor")
    for cursor_dir in "${cursor_dirs[@]}"; do
        if [[ "$cursor_dir" != /* ]]; then
            printf 'Grok CLI: Cursor configuration path must be absolute before installation.\n' >&2
            return 1
        fi
        record="$cursor_dir/grok-switch.json"
        [[ -e "$record" || -L "$record" ]] || continue
        # A switch record is never permission to take a command name. Only a
        # readable, bounded, explicitly inactive record allows normal binding
        # checks; unknown/new states require owner review too. Do not print its
        # contents or execute a command selected by it.
        if [[ ! -f "$record" || ! -r "$record" || -L "$record" ]]; then
            printf 'Grok CLI: cannot safely read Cursor switch state; existing commands were preserved.\n' >&2
            return 1
        fi
        record_size="$(/usr/bin/stat -c %s -- "$record" 2>/dev/null)" || return 1
        if [[ ! "$record_size" =~ ^[0-9]+$ ]] || (( record_size > 65536 )); then
            printf 'Grok CLI: invalid Cursor switch record; existing commands were preserved.\n' >&2
            return 1
        fi
        timeout_bin="$(acfs_gnu_timeout_path)" || return 1
        if ! "$timeout_bin" --kill-after=1s 2s /usr/bin/jq -e -s '
            length == 1 and (.[0] | type == "object" and .schema == 1 and .state == "inactive")
        ' "$record" >/dev/null 2>&1; then
            printf 'Grok CLI: Cursor switch is active, pending, or unrecognized. Switch back to Grok in Cursor and retry; existing commands were preserved.\n' >&2
            return 1
        fi
    done

    if [[ -L "$payload" || ( -e "$payload" && ! -f "$payload" ) ]]; then
        printf 'Grok CLI: expected payload is not a regular file; refusing command replacement.\n' >&2
        return 1
    fi
    bin_dirs=("$primary_bin" "$HOME/.local/bin" "$HOME/.grok/bin")
    # Both pinned and deployed installers may add links here when their bin
    # directory is absent from PATH. Inspect it only when the target can write
    # there; normal unprivileged users cannot replace these system commands.
    [[ ! -w /usr/local/bin ]] || bin_dirs+=(/usr/local/bin)
    for cursor_dir in "${bin_dirs[@]}"; do
        for name in grok agent; do
            candidate="$cursor_dir/$name"
            [[ -e "$candidate" || -L "$candidate" ]] || continue
            # A broken link to this exact payload is repairable. A dangling
            # link to any other program still owns its name and must survive.
            if [[ "$mode" == preflight && -L "$candidate" && ! -e "$payload" ]]; then
                resolved="$(/usr/bin/readlink -m -- "$candidate")" || return 1
                expected="$(/usr/bin/readlink -m -- "$payload")" || return 1
                [[ "$resolved" != "$expected" ]] || continue
            fi
            if [[ -f "$candidate" && "$candidate" -ef "$payload" ]] \
                || acfs_grok_is_self_update_payload "$candidate"; then
                continue
            fi
            printf 'Grok CLI: command conflict at %s; ACFS will not run or replace it. Switch back to Grok in Cursor or resolve the command ownership first.\n' "$candidate" >&2
            return 1
        done
    done
    [[ "$mode" == ready ]] || return 0
    resolved="$(builtin command -v grok 2>/dev/null)" || resolved=""
    if [[ ! -f "$payload" || ! -x "$payload" || "$resolved" != /* || ! -f "$resolved" ]] \
        || { [[ ! "$resolved" -ef "$payload" ]] && ! acfs_grok_is_self_update_payload "$resolved"; }; then
        printf 'Grok CLI: grok does not resolve to the installed Grok payload; installation is not ready.\n' >&2
        return 1
    fi
    return 0
}
# END ACFS GROK COMMAND HELPERS

# Checksums file location.
# Prefer the repo-root checksums.yaml based on this script's location.
# Security: Always use absolute paths to prevent path traversal attacks.
DEFAULT_CHECKSUMS_FILE="$SECURITY_SCRIPT_DIR/../../checksums.yaml"

# Resolve to absolute path to prevent working directory manipulation
if [[ -r "$DEFAULT_CHECKSUMS_FILE" ]]; then
    # Use trusted realpath if available, otherwise use cd/pwd to get absolute path.
    _acfs_security_realpath_bin="$(acfs_security_system_binary_path realpath 2>/dev/null || true)"
    if [[ -n "$_acfs_security_realpath_bin" ]]; then
        DEFAULT_CHECKSUMS_FILE="$("$_acfs_security_realpath_bin" "$DEFAULT_CHECKSUMS_FILE")"
    else
        _acfs_security_checksums_dir="${DEFAULT_CHECKSUMS_FILE%/*}"
        _acfs_security_checksums_base="${DEFAULT_CHECKSUMS_FILE##*/}"
        DEFAULT_CHECKSUMS_FILE="$(cd "$_acfs_security_checksums_dir" && pwd -P)/$_acfs_security_checksums_base"
    fi
    unset _acfs_security_realpath_bin _acfs_security_checksums_dir _acfs_security_checksums_base
    CHECKSUMS_FILE="${CHECKSUMS_FILE:-$DEFAULT_CHECKSUMS_FILE}"
else
    # If default not found and CHECKSUMS_FILE not set, use absolute path to repo root
    # Never fall back to relative path as it could be manipulated
    if [[ -z "${CHECKSUMS_FILE:-}" ]]; then
        # Try to find checksums.yaml relative to ACFS_REPO_ROOT if available
        if [[ -n "${ACFS_REPO_ROOT:-}" && -r "${ACFS_REPO_ROOT}/checksums.yaml" ]]; then
            CHECKSUMS_FILE="${ACFS_REPO_ROOT}/checksums.yaml"
        else
            # No checksums file found - will be handled at verification time
            CHECKSUMS_FILE=""
        fi
    fi
fi

# Known installer URLs and their expected checksums
# Format: URL|SHA256 (computed from the install script content)
# These are reference checksums - actual scripts may change
declare -gA KNOWN_INSTALLERS=(
    # Third-party installers are pinned to a release tag or commit, so the
    # bytes behind each URL never change. The vendors' own URLs (bun.sh/install,
    # sh.rustup.rs, install.ohmyz.sh, astral.sh/uv/install.sh, .../latest/...)
    # serve new bytes whenever upstream edits the script, and every such edit
    # failed the pin closed, stopping fresh installs, until someone reviewed it.
    # To upgrade one, change its version or commit here, then regenerate and
    # review checksums.yaml (README: "Security Verification").
    # antigravity, claude and grok publish no immutable installer URL; jfp is
    # first-party, like the Dicklesworthstone entries the monitor republishes.
    [aadc]="https://raw.githubusercontent.com/Dicklesworthstone/aadc/v0.2.0/install.sh"
    [antigravity]="https://antigravity.google/cli/install.sh"
    [bun]="https://raw.githubusercontent.com/oven-sh/bun/e550f2c36a8946a989dd2a5ea6ed5b4f2e204952/src/runtime/cli/install.sh"
    [claude]="https://claude.ai/install.sh"
    [uv]="https://astral.sh/uv/0.13.9/install.sh"
    [rust]="https://raw.githubusercontent.com/rust-lang/rustup/1.29.3/rustup-init.sh"
    [nvm]="https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh"
    [ohmyzsh]="https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/f5d571c66d43c47e4e3b47df2fcd0b07c20f0c5a/tools/install.sh"
    [omp]="https://raw.githubusercontent.com/can1357/oh-my-pi/32731e147ec44eac28f8a1314a64273d30424696/scripts/install.sh"
    [opencode]="https://raw.githubusercontent.com/anomalyco/opencode/3be039593a9a2cbe44f9578e37ac2bd789768262/install"
    [grok]="https://x.ai/cli/install.sh"
    [zoxide]="https://raw.githubusercontent.com/ajeetdsouza/zoxide/ce469159012efac2c4e005c6023e7f730ba65047/install.sh"
    [atuin]="https://github.com/atuinsh/atuin/releases/download/v18.25.1/atuin-installer.sh"
    [ntm]="https://raw.githubusercontent.com/Dicklesworthstone/ntm/main/install.sh"
    [mcp_agent_mail]="https://raw.githubusercontent.com/Dicklesworthstone/mcp_agent_mail_rust/refs/heads/main/install.sh"
    [ubs]="https://raw.githubusercontent.com/Dicklesworthstone/ultimate_bug_scanner/main/install.sh"
    [bv]="https://raw.githubusercontent.com/Dicklesworthstone/beads_viewer/main/install.sh"
    [cass]="https://raw.githubusercontent.com/Dicklesworthstone/coding_agent_session_search/main/install.sh"
    [cm]="https://raw.githubusercontent.com/Dicklesworthstone/cass_memory_system/main/install.sh"
    [caam]="https://raw.githubusercontent.com/Dicklesworthstone/coding_agent_account_manager/main/install.sh"
    [slb]="https://raw.githubusercontent.com/Dicklesworthstone/simultaneous_launch_button/main/scripts/install.sh"
    [dcg]="https://raw.githubusercontent.com/Dicklesworthstone/destructive_command_guard/main/install.sh"
    [ru]="https://raw.githubusercontent.com/Dicklesworthstone/repo_updater/main/install.sh"
    [apr]="https://raw.githubusercontent.com/Dicklesworthstone/automated_plan_reviser_pro/main/install.sh"
    [ms]="https://raw.githubusercontent.com/Dicklesworthstone/meta_skill/main/scripts/install.sh"
    [pt]="https://raw.githubusercontent.com/Dicklesworthstone/process_triage/main/install.sh"
    [srps]="https://raw.githubusercontent.com/Dicklesworthstone/system_resource_protection_script/main/install.sh"
    [xf]="https://raw.githubusercontent.com/Dicklesworthstone/xf/main/install.sh"
    [giil]="https://raw.githubusercontent.com/Dicklesworthstone/giil/main/install.sh"
    [csctf]="https://raw.githubusercontent.com/Dicklesworthstone/chat_shared_conversation_to_file/main/install.sh"
    [jfp]="https://jeffreysprompts.com/install-cli.sh"
    [br]="https://raw.githubusercontent.com/Dicklesworthstone/beads_rust/main/install.sh"
    [brenner_bot]="https://raw.githubusercontent.com/Dicklesworthstone/brenner_bot/main/install.sh"
    [rch]="https://raw.githubusercontent.com/Dicklesworthstone/remote_compilation_helper/main/install.sh"
    [tru]="https://raw.githubusercontent.com/Dicklesworthstone/toon_rust/main/install.sh"
    [rano]="https://raw.githubusercontent.com/Dicklesworthstone/rano/main/install.sh"
    [mdwb]="https://raw.githubusercontent.com/Dicklesworthstone/markdown_web_browser/main/install.sh"
    [s2p]="https://raw.githubusercontent.com/Dicklesworthstone/source_to_prompt_tui/main/install.sh"
    [gemini_patch]="https://raw.githubusercontent.com/Dicklesworthstone/misc_coding_agent_tips_and_scripts/main/fix-gemini-cli-ebadf-crash.sh"
    [fsfs]="https://raw.githubusercontent.com/Dicklesworthstone/frankensearch/refs/heads/main/install.sh"
    [sbh]="https://raw.githubusercontent.com/Dicklesworthstone/storage_ballast_helper/main/scripts/install.sh"
    [casr]="https://raw.githubusercontent.com/Dicklesworthstone/cross_agent_session_resumer/main/install.sh"
    [dsr]="https://raw.githubusercontent.com/Dicklesworthstone/doodlestein_self_releaser/main/install.sh"
    [asb]="https://raw.githubusercontent.com/Dicklesworthstone/agent_settings_backup_script/main/install.sh"
    [pcr]="https://raw.githubusercontent.com/Dicklesworthstone/post_compact_reminder/main/install-post-compact-reminder.sh"
    [ee]="https://raw.githubusercontent.com/Dicklesworthstone/eidetic_engine_cli/main/install.sh"
    [fmd]="https://raw.githubusercontent.com/Dicklesworthstone/franken_markdown/main/install.sh"
    [pi]="https://raw.githubusercontent.com/Dicklesworthstone/pi_agent_rust/main/install.sh"
    [pfr]="https://raw.githubusercontent.com/Dicklesworthstone/power_failure_resumer/main/install.sh"
)
declare -ga ACFS_SECURITY_REQUIRED_INSTALLERS=("${!KNOWN_INSTALLERS[@]}")

# Bind AADC's installer and updater to the same reviewed release artifacts.
# An explicit artifact URL makes the upstream installer fail on a missing
# download instead of compiling a source checkout or installing Rust nightly.
# These hashes are from v0.2.0's published SHA256SUMS, not a mutable latest URL.
# Usage: local -a aadc_release_args=(); acfs_aadc_release_args aadc_release_args
acfs_aadc_release_args() {
    # Reserve this helper's locals so a nameref cannot shadow the output array.
    [[ "${1:-}" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ && "$1" != _acfs_aadc_* ]] || return 1
    local -n _acfs_aadc_args_ref="$1"
    _acfs_aadc_args_ref=()
    local _acfs_aadc_uname="" _acfs_aadc_platform="" _acfs_aadc_arch="" _acfs_aadc_asset="" _acfs_aadc_sha=""
    _acfs_aadc_uname="$(acfs_security_system_binary_path uname)" || return 1
    _acfs_aadc_platform="$("$_acfs_aadc_uname" -s)" || return 1
    _acfs_aadc_arch="$("$_acfs_aadc_uname" -m)" || return 1
    case "$_acfs_aadc_platform/$_acfs_aadc_arch" in
        Linux/x86_64|Linux/amd64)
            _acfs_aadc_asset=aadc-linux-amd64.tar.xz
            _acfs_aadc_sha=aae532dfba82fe013b39fe6cd7f6a7241a2efefd45a54ccb8572f54710c26d07
            ;;
        Linux/aarch64|Linux/arm64)
            _acfs_aadc_asset=aadc-linux-arm64.tar.xz
            _acfs_aadc_sha=33e10bb4ce964f3b07fceff3c53b324029f214390516dcb4a578a7ceba695f00
            ;;
        Darwin/x86_64|Darwin/amd64)
            _acfs_aadc_asset=aadc-darwin-amd64.tar.xz
            _acfs_aadc_sha=8b230e7b460ada2c6d76960636d6309f53b4801e8af619760576d6a6426fc825
            ;;
        Darwin/arm64|Darwin/aarch64)
            _acfs_aadc_asset=aadc-darwin-arm64.tar.xz
            _acfs_aadc_sha=ab07bd848f91aca9a8f57e9619a0bde01884ee1735d88d78fcc120803b317d9d
            ;;
        *)
            printf 'AADC has no reviewed release artifact for %s/%s; source compilation was not started.\n' \
                "$_acfs_aadc_platform" "$_acfs_aadc_arch" >&2
            return 1
            ;;
    esac
    _acfs_aadc_args_ref=(--version v0.2.0
        --artifact-url "https://github.com/Dicklesworthstone/aadc/releases/download/v0.2.0/$_acfs_aadc_asset"
        --checksum "$_acfs_aadc_sha")
}

# The installer and updater share these reviewed standalone TUI releases.
# Keep the version, platform-specific URL and hash together: no mutable latest
# endpoint or separately refreshed checksum can authorize a different artifact.
# Usage: local -a release=(); acfs_lazytui_release lazygit release
# The output array contains version, artifact URL, and SHA256, in that order.
acfs_lazytui_release() {
    [[ "${2:-}" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ && "$2" != _acfs_lazytui_* ]] || return 1
    local -n _acfs_lazytui_result="$2"
    _acfs_lazytui_result=()
    local _acfs_lazytui_tool="${1:-}" _acfs_lazytui_version="" _acfs_lazytui_sha=""
    local _acfs_lazytui_uname="" _acfs_lazytui_platform="" _acfs_lazytui_arch=""
    _acfs_lazytui_uname="$(acfs_security_system_binary_path uname)" || return 1
    _acfs_lazytui_platform="$("$_acfs_lazytui_uname" -s)" || return 1
    _acfs_lazytui_arch="$("$_acfs_lazytui_uname" -m)" || return 1
    case "$_acfs_lazytui_platform/$_acfs_lazytui_arch" in
        Linux/x86_64) _acfs_lazytui_arch=x86_64 ;;
        Linux/aarch64|Linux/arm64) _acfs_lazytui_arch=arm64 ;;
        *)
            printf 'No reviewed %s release for %s/%s.\n' \
                "$_acfs_lazytui_tool" "$_acfs_lazytui_platform" "$_acfs_lazytui_arch" >&2
            return 1
            ;;
    esac
    case "$_acfs_lazytui_tool/$_acfs_lazytui_arch" in
        lazygit/x86_64)
            _acfs_lazytui_version=0.44.1
            _acfs_lazytui_sha=84682f4ad5a449d0a3ffbc8332200fe8651aee9dd91dcd8d87197ba6c2450dbc
            ;;
        lazygit/arm64)
            _acfs_lazytui_version=0.44.1
            _acfs_lazytui_sha=26a435f47b691325c086dad2f84daa6556df5af8efc52b6ed624fa657605c976
            ;;
        lazydocker/x86_64)
            _acfs_lazytui_version=0.23.3
            _acfs_lazytui_sha=1f3c7037326973b85cb85447b2574595103185f8ed067b605dd43cc201bc8786
            ;;
        lazydocker/arm64)
            _acfs_lazytui_version=0.23.3
            _acfs_lazytui_sha=ae7bed0309289396d396b8502b2d78d153a4f8ce8add042f655332241e7eac31
            ;;
        *) printf 'Unknown standalone TUI: %s\n' "$_acfs_lazytui_tool" >&2; return 1 ;;
    esac
    _acfs_lazytui_result=("$_acfs_lazytui_version"
        "https://github.com/jesseduffield/$_acfs_lazytui_tool/releases/download/v$_acfs_lazytui_version/${_acfs_lazytui_tool}_${_acfs_lazytui_version}_Linux_${_acfs_lazytui_arch}.tar.gz"
        "$_acfs_lazytui_sha")
}

# The reviewed official ast-grep build, kept together like the TUI releases
# above. Compiling it instead takes many minutes and can run a small server
# out of memory. The glibc 2.34 it needs is older than Ubuntu 22.04's.
# Usage: local -a release=(); acfs_ast_grep_release release
# The output array contains version, archive URL, and SHA256, in that order.
# It fails where no build has been reviewed; Cargo compiles ast-grep there.
acfs_ast_grep_release() {
    [[ "${1:-}" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ && "$1" != _acfs_ast_grep_* ]] || return 1
    local -n _acfs_ast_grep_result="$1"
    _acfs_ast_grep_result=()
    local _acfs_ast_grep_version=0.51.4 _acfs_ast_grep_arch="" _acfs_ast_grep_sha=""
    local _acfs_ast_grep_uname="" _acfs_ast_grep_platform=""
    _acfs_ast_grep_uname="$(acfs_security_system_binary_path uname)" || return 1
    _acfs_ast_grep_platform="$("$_acfs_ast_grep_uname" -s)/$("$_acfs_ast_grep_uname" -m)" || return 1
    case "$_acfs_ast_grep_platform" in
        Linux/x86_64)
            _acfs_ast_grep_arch=x86_64
            _acfs_ast_grep_sha=d45e3e09868fe7feda84a8d3ea507529c651b5a251e4a39b628a4030180b02e1
            ;;
        Linux/aarch64|Linux/arm64)
            _acfs_ast_grep_arch=aarch64
            _acfs_ast_grep_sha=f69f77886e2facaf1ef953566f2dc50cbdc8a6ee0f491d77bbb213443fc7113b
            ;;
        *) return 1 ;;
    esac
    _acfs_ast_grep_result=("$_acfs_ast_grep_version"
        "https://github.com/ast-grep/ast-grep/releases/download/$_acfs_ast_grep_version/app-$_acfs_ast_grep_arch-unknown-linux-gnu.zip"
        "$_acfs_ast_grep_sha")
}

# Print the program that puts that release in place, for
# bash -c "$program" acfs-ast-grep <folder> <version> <URL> <SHA256>
# It is text because the installer and the updater run it as the target user,
# where no ACFS function exists. Everything is checked in a private folder
# beside the destination, so a failure leaves the installed copy alone and the
# final renames cannot leave half a file. sg is a small starter for ast-grep.
acfs_ast_grep_install_program() {
    cat <<'PROGRAM'
set -euo pipefail
export PATH="/usr/bin:/bin:$PATH"
bin_dir="$1" version="$2" url="$3" sha256="$4"
mkdir -p -- "$bin_dir"
stage="$(mktemp -d -- "$bin_dir/.ast-grep.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
curl -q -fsSL --proto "=https" --proto-redir "=https" --connect-timeout 10 --max-time 300 --retry 3 \
    -A "agentic_coding_flywheel_setup-agent (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)" \
    --output "$stage/release.zip" "$url"
if ! printf "%s  %s\n" "$sha256" "$stage/release.zip" | sha256sum --check --status; then
    printf "ast-grep %s: the download does not match its reviewed checksum.\n" "$version" >&2
    exit 1
fi
for name in ast-grep sg; do
    unzip -p "$stage/release.zip" "$name" > "$stage/$name"
    chmod 0755 "$stage/$name"
done
reported="$(timeout 20 "$stage/ast-grep" --version)"
if [[ "$reported" != "ast-grep $version" ]]; then
    printf "ast-grep %s: the downloaded program reports \"%s\".\n" "$version" "$reported" >&2
    exit 1
fi
for name in ast-grep sg; do
    mv -fT -- "$stage/$name" "$bin_dir/$name"
done
PROGRAM
}

# ============================================================
# Checksum Verification Policy
# ============================================================
#
# ACFS fails closed on checksum mismatch: scripts are NOT executed unless the
# downloaded bytes match checksums.yaml exactly.

# ============================================================
# HTTPS Enforcement
# ============================================================

# Check if a URL is HTTPS
is_https() {
    local url="$1"
    [[ "$url" =~ ^https:// ]]
}

# Enforce HTTPS - fail if URL is not HTTPS
enforce_https() {
    local url="$1"
    local name="${2:-unknown}"

    if ! is_https "$url"; then
        log_error "Security Error: URL for '$name' is not HTTPS"
        printf "  URL: %s\n" "$url" >&2
        printf "  All installer URLs must use HTTPS.\n" >&2
        return 1
    fi
    return 0
}

# ============================================================
# Checksum Verification
# ============================================================

# Calculate SHA256 of a file
# Arguments:
#   $1 - File path
calculate_file_sha256() {
    local filepath="$1"
    local hash_tool=""
    local tool_name=""
    local tool_path=""
    local output=""
    local hash=""

    if [[ ! -r "$filepath" ]]; then
        log_error "Cannot read file for checksum: $filepath"
        return 1
    fi

    if ! hash_tool="$(acfs_security_hash_tool)"; then
        log_error "No SHA256 tool available"
        return 1
    fi

    tool_name="${hash_tool%%:*}"
    tool_path="${hash_tool#*:}"

    case "$tool_name" in
        sha256sum)
            output="$("$tool_path" "$filepath")" || return 1
            ;;
        shasum)
            output="$("$tool_path" -a 256 "$filepath")" || return 1
            ;;
        *)
            log_error "Unsupported SHA256 tool: $tool_name"
            return 1
            ;;
    esac

    read -r hash _ <<< "$output"
    [[ -n "$hash" ]] || return 1
    printf '%s\n' "$hash"
}

# Calculate SHA256 from stdin
# Usage: printf 'content' | calculate_sha256
calculate_sha256() {
    local hash_tool=""
    local tool_name=""
    local tool_path=""
    local output=""
    local hash=""

    if ! hash_tool="$(acfs_security_hash_tool)"; then
        log_error "No SHA256 tool available"
        return 1
    fi

    tool_name="${hash_tool%%:*}"
    tool_path="${hash_tool#*:}"

    case "$tool_name" in
        sha256sum)
            output="$("$tool_path")" || return 1
            ;;
        shasum)
            output="$("$tool_path" -a 256)" || return 1
            ;;
        *)
            log_error "Unsupported SHA256 tool: $tool_name"
            return 1
            ;;
    esac

    read -r hash _ <<< "$output"
    [[ -n "$hash" ]] || return 1
    printf '%s\n' "$hash"
}

_acfs_remove_temp_files() {
    local path
    local rm_bin=""

    if [[ "${ACFS_SECURITY_RETAIN_TEMP_FILES:-false}" == "true" ]]; then
        for path in "$@"; do
            [[ -z "$path" ]] || printf 'Retaining security metadata file: %s\n' "$path" >&2
        done
        return 0
    fi

    rm_bin="$(acfs_security_system_binary_path rm 2>/dev/null || true)"
    [[ -n "$rm_bin" ]] || return 0

    for path in "$@"; do
        [[ -n "$path" ]] && "$rm_bin" -f -- "$path" 2>/dev/null || true
    done
}

acfs_security_file_size() {
    local file="${1:-}"
    local output=""
    local wc_bin=""

    [[ -r "$file" ]] || return 1
    wc_bin="$(acfs_security_required_binary_path wc)" || return $?
    output="$("$wc_bin" -c < "$file")" || return 1
    output="${output//[[:space:]]/}"
    [[ -n "$output" ]] || return 1
    printf '%s\n' "$output"
}

# Files consumed as checksum-policy evidence are intentionally small.  Copy a
# bounded view through a retained descriptor so later validation can prove that
# the path still names the same bytes.  This is separate from the installer
# cache snapshot helper below because checksum evidence must remain bound until
# the final report/candidate bytes are emitted.
ACFS_CHECKSUMS_YAML_MAX_BYTES=1048576
ACFS_CHECKSUM_REPORT_MAX_BYTES=4194304

acfs_security_close_fd() {
    local fd="${1:-}"

    [[ "$fd" =~ ^[0-9]+$ ]] || return 0
    # Scope error suppression to this close; a bare exec redirection would
    # permanently disconnect the caller's stderr.
    { exec {fd}<&-; } 2>/dev/null || true
}

acfs_security_release_bound_snapshot() {
    local snapshot="${1:-}"
    local identity_fd="${2:-}"

    acfs_security_close_fd "$identity_fd"
    [[ -n "$snapshot" ]] && _acfs_remove_temp_files "$snapshot"
}

acfs_security_copy_fd_bounded() {
    local source_fd="$1"
    local max_bytes="$2"
    local destination="$3"
    local copied_size=""
    local head_bin=""
    local timeout_bin=""
    local copy_limit=0

    [[ "$source_fd" =~ ^[0-9]+$ ]] || return 1
    [[ "$max_bytes" =~ ^[1-9][0-9]*$ ]] || return 1
    [[ -n "$destination" ]] || return 1

    head_bin="$(acfs_security_required_binary_path head)" || return $?
    timeout_bin="$(acfs_security_system_binary_path timeout 2>/dev/null || true)"
    copy_limit=$((max_bytes + 1))

    # GNU timeout is available on the target Ubuntu hosts.  A bounded head of
    # an already-open regular descriptor remains safe on maintainer platforms
    # that do not expose timeout in a trusted system path.
    if [[ -n "$timeout_bin" ]]; then
        "$timeout_bin" 5 "$head_bin" -c "$copy_limit" <&"$source_fd" > "$destination" || return 1
    else
        "$head_bin" -c "$copy_limit" <&"$source_fd" > "$destination" || return 1
    fi

    copied_size="$(acfs_security_file_size "$destination")" || return 1
    [[ "$copied_size" =~ ^[0-9]+$ ]] || return 1
    (( copied_size <= max_bytes )) || return 1
}

# BSD fdescfs exposes /dev/fd entries with their own inode identity.  Compare
# the actual open handles with fstat there instead of treating those entries
# as Linux's symlinks.  Keep the native Bash path on hosts where it works.
acfs_security_fd_matches_path() {
    local source_file="$1"
    local identity_fd="$2"
    local comparison_fd="${3:-$2}"
    local perl_bin=""

    [[ "$identity_fd" =~ ^[0-9]+$ && "$comparison_fd" =~ ^[0-9]+$ ]] || return 1
    [[ -f "$source_file" && ! -L "$source_file" && -r "$source_file" ]] || return 1
    if [[ -f "/dev/fd/$identity_fd" && -f "/dev/fd/$comparison_fd" ]] \
        && [[ "$source_file" -ef "/dev/fd/$identity_fd" ]] \
        && [[ "/dev/fd/$comparison_fd" -ef "/dev/fd/$identity_fd" ]]; then
        return 0
    fi

    perl_bin="$(acfs_security_system_binary_path perl)" || return 1
    "$perl_bin" -MFcntl=:mode -e '
        my @held = stat(STDIN);
        open my $other, "<&=3" or exit 1;
        my @other = stat($other);
        my @path = lstat($ARGV[0]);
        exit 1 unless @held && @other && @path;
        exit 1 unless S_ISREG($held[2]) && S_ISREG($other[2]) && S_ISREG($path[2]);
        exit 1 unless $held[0] == $path[0] && $held[1] == $path[1];
        exit 1 unless $held[0] == $other[0] && $held[1] == $other[1];
    ' "$source_file" <&"$identity_fd" 3<&"$comparison_fd"
}

# Snapshot a regular, non-symlink policy file while retaining an identity file
# descriptor.  Output variables are assigned only after every check succeeds.
acfs_security_open_bound_snapshot() {
    local source_file="$1"
    local max_bytes="$2"
    local temp_template="$3"
    local label="$4"
    local snapshot_var="$5"
    local identity_fd_var="$6"
    local digest_var="$7"
    local snapshot=""
    local digest=""
    local identity_fd=""
    local -n snapshot_out="$snapshot_var"
    local -n identity_fd_out="$identity_fd_var"
    local -n digest_out="$digest_var"

    if [[ ! -f "$source_file" || -L "$source_file" || ! -r "$source_file" ]]; then
        log_error "$label must be a readable regular non-symlink file: $source_file"
        return 1
    fi
    [[ "$max_bytes" =~ ^[1-9][0-9]*$ ]] || {
        log_error "Invalid size policy for $label"
        return 1
    }

    if ! exec {identity_fd}< "$source_file"; then
        log_error "Unable to open $label: $source_file"
        return 1
    fi
    if ! acfs_security_fd_matches_path "$source_file" "$identity_fd"; then
        log_error "$label changed identity while it was opened: $source_file"
        acfs_security_close_fd "$identity_fd"
        return 1
    fi

    snapshot="$(acfs_security_mktemp "$temp_template" 2>/dev/null || true)"
    if [[ -z "$snapshot" ]]; then
        log_error "Unable to create a private snapshot for $label"
        acfs_security_close_fd "$identity_fd"
        return 1
    fi
    if ! acfs_security_copy_fd_bounded "$identity_fd" "$max_bytes" "$snapshot"; then
        log_error "$label could not be copied within the $max_bytes-byte policy limit"
        acfs_security_release_bound_snapshot "$snapshot" "$identity_fd"
        return 1
    fi
    digest="$(calculate_file_sha256 "$snapshot" 2>/dev/null || true)"
    if [[ ! "$digest" =~ ^[0-9a-f]{64}$ ]]; then
        log_error "Unable to hash the private snapshot for $label"
        acfs_security_release_bound_snapshot "$snapshot" "$identity_fd"
        return 1
    fi
    if ! acfs_security_fd_matches_path "$source_file" "$identity_fd"; then
        log_error "$label changed identity while it was snapshotted: $source_file"
        acfs_security_release_bound_snapshot "$snapshot" "$identity_fd"
        return 1
    fi

    snapshot_out="$snapshot"
    identity_fd_out="$identity_fd"
    digest_out="$digest"
}

# Reopen a retained path and prove that it is still the same inode and bytes as
# its private snapshot.  This closes the parse/use race before trusted output is
# released to the caller.
acfs_security_bound_snapshot_is_current() {
    local source_file="$1"
    local identity_fd="$2"
    local expected_digest="$3"
    local max_bytes="$4"
    local label="$5"
    local verification_fd=""
    local verification_snapshot=""
    local verification_digest=""

    [[ "$identity_fd" =~ ^[0-9]+$ ]] || return 1
    [[ "$expected_digest" =~ ^[0-9a-f]{64}$ ]] || return 1
    if [[ ! -f "$source_file" || -L "$source_file" || ! -r "$source_file" ]]; then
        log_error "$label is no longer a readable regular non-symlink file: $source_file"
        return 1
    fi
    if ! exec {verification_fd}< "$source_file"; then
        log_error "Unable to reopen $label: $source_file"
        return 1
    fi
    if ! acfs_security_fd_matches_path "$source_file" "$identity_fd" "$verification_fd"; then
        log_error "$label changed identity during validation: $source_file"
        acfs_security_close_fd "$verification_fd"
        return 1
    fi

    verification_snapshot="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-checksum-recheck.XXXXXX" 2>/dev/null || true)"
    if [[ -z "$verification_snapshot" ]] \
        || ! acfs_security_copy_fd_bounded "$verification_fd" "$max_bytes" "$verification_snapshot"; then
        log_error "Unable to re-snapshot $label within policy bounds"
        acfs_security_close_fd "$verification_fd"
        [[ -n "$verification_snapshot" ]] && _acfs_remove_temp_files "$verification_snapshot"
        return 1
    fi
    verification_digest="$(calculate_file_sha256 "$verification_snapshot" 2>/dev/null || true)"
    _acfs_remove_temp_files "$verification_snapshot"

    if [[ "$verification_digest" != "$expected_digest" ]] \
        || ! acfs_security_fd_matches_path "$source_file" "$identity_fd" "$verification_fd"; then
        log_error "$label changed bytes or identity during validation: $source_file"
        acfs_security_close_fd "$verification_fd"
        return 1
    fi

    acfs_security_close_fd "$verification_fd"
    return 0
}

acfs_installer_cache_snapshot_regular_file() {
    local source_file="$1"
    local max_bytes="$2"
    local temp_template="$3"
    local error_code="$4"
    local name="$5"
    local label="$6"
    local snapshot=""
    local snapshot_size=""
    local head_bin=""
    local timeout_bin=""
    local copy_limit=0

    if [[ ! -f "$source_file" || -L "$source_file" || ! -r "$source_file" ]]; then
        acfs_offline_pack_error "$error_code" "$name" "$label is not a regular readable non-symlink file"
        return 1
    fi
    [[ "$max_bytes" =~ ^[1-9][0-9]*$ ]] || return 1

    snapshot="$(acfs_security_mktemp "$temp_template" 2>/dev/null)" || {
        acfs_offline_pack_error "$error_code" "$name" "failed to create a private snapshot for $label"
        return 1
    }
    head_bin="$(acfs_security_required_binary_path head 2>/dev/null || true)"
    timeout_bin="$(acfs_security_required_binary_path timeout 2>/dev/null || true)"
    copy_limit=$((max_bytes + 1))
    if [[ -z "$head_bin" || -z "$timeout_bin" ]] \
        || ! "$timeout_bin" 5 "$head_bin" -c "$copy_limit" -- "$source_file" > "$snapshot"; then
        acfs_offline_pack_error "$error_code" "$name" "failed to snapshot $label within policy bounds"
        _acfs_remove_temp_files "$snapshot"
        return 1
    fi

    snapshot_size="$(acfs_security_file_size "$snapshot" 2>/dev/null || true)"
    if [[ ! "$snapshot_size" =~ ^[0-9]+$ || "$snapshot_size" -gt "$max_bytes" ]]; then
        acfs_offline_pack_error "$error_code" "$name" "$label exceeds the $max_bytes-byte policy limit"
        _acfs_remove_temp_files "$snapshot"
        return 1
    fi

    printf '%s\n' "$snapshot"
}

acfs_installer_cache_verify_bound_file() {
    local pack_root="$1"
    local rel_path="$2"
    local expected_sha256="$3"
    local max_bytes="$4"
    local error_code="$5"
    local name="$6"
    local source_file="$pack_root/$rel_path"
    local snapshot=""
    local actual_sha256=""

    if [[ ! "$expected_sha256" =~ ^[0-9a-f]{64}$ ]] \
        || [[ ! -f "$source_file" || -L "$source_file" || ! -r "$source_file" ]]; then
        acfs_offline_pack_error "$error_code" "$name" "$rel_path is missing, unsafe, or lacks a valid declared hash"
        return 1
    fi
    if ! acfs_offline_pack_artifact_is_contained "$pack_root" "$source_file"; then
        acfs_offline_pack_error "pack_path_escape" "$name" "$rel_path resolves outside the cache"
        return 1
    fi

    snapshot="$(
        acfs_installer_cache_snapshot_regular_file \
            "$source_file" "$max_bytes" "/tmp/acfs-cache-bound-file.XXXXXX" \
            "$error_code" "$name" "$rel_path"
    )" || return 1
    actual_sha256="$(calculate_file_sha256 "$snapshot")" || {
        _acfs_remove_temp_files "$snapshot"
        acfs_offline_pack_error "$error_code" "$name" "failed to checksum the private $rel_path snapshot"
        return 1
    }
    _acfs_remove_temp_files "$snapshot"

    if [[ "$actual_sha256" != "$expected_sha256" ]]; then
        acfs_offline_pack_error "$error_code" "$name" "$rel_path does not match its manifest.json hash"
        return 1
    fi
}

acfs_offline_pack_requested() {
    [[ -n "${ACFS_VERIFIED_INSTALLER_CACHE:-}" ]]
}

acfs_offline_pack_error() {
    local code="$1"
    local name="$2"
    local detail="$3"

    log_error "installer_cache_refused code=$code tool=$name"
    printf "  Detail: %s\n" "$detail" >&2
}

acfs_offline_pack_jq_bin() {
    acfs_security_required_binary_path jq
}

acfs_offline_pack_current_arch() {
    local raw_arch=""
    local uname_bin=""

    uname_bin="$(acfs_security_required_binary_path uname)" || return $?
    raw_arch="$("$uname_bin" -m)" || return 1

    case "$raw_arch" in
        amd64|x64) printf 'x86_64\n' ;;
        arm64) printf 'aarch64\n' ;;
        *) printf '%s\n' "$raw_arch" ;;
    esac
}

acfs_offline_pack_current_ubuntu_version() {
    local os_release="/etc/os-release"
    local line=""
    local os_id=""
    local version_id=""

    [[ -r "$os_release" ]] || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        case "$line" in
            ID=*)
                os_id="${line#ID=}"
                os_id="${os_id%\"}"
                os_id="${os_id#\"}"
                ;;
            VERSION_ID=*)
                version_id="${line#VERSION_ID=}"
                version_id="${version_id%\"}"
                version_id="${version_id#\"}"
                ;;
        esac
    done < "$os_release"

    [[ "$os_id" == "ubuntu" && "$version_id" =~ ^[0-9]+\.[0-9]+$ ]] || return 1
    printf '%s\n' "$version_id"
}

acfs_offline_pack_current_manifest_file() {
    local manifest_file="${ACFS_MANIFEST_YAML:-}"
    local default_manifest="$SECURITY_SCRIPT_DIR/../../acfs.manifest.yaml"

    if [[ -n "$manifest_file" && -r "$manifest_file" ]]; then
        printf '%s\n' "$manifest_file"
        return 0
    fi
    if [[ -r "$default_manifest" ]]; then
        printf '%s\n' "$default_manifest"
        return 0
    fi

    return 1
}

acfs_offline_pack_locate() {
    local configured="${ACFS_VERIFIED_INSTALLER_CACHE:-}"
    local name="$1"
    local pack_root=""

    if [[ -z "$configured" ]]; then
        acfs_offline_pack_error "pack_missing_manifest" "$name" "ACFS_VERIFIED_INSTALLER_CACHE is empty"
        return 1
    fi

    case "$configured" in
        /*) ;;
        *) configured="$PWD/$configured" ;;
    esac
    configured="${configured%/}"

    # An explicit cache root is authoritative. Only apply the parent-directory
    # convenience when that directory has no manifest of its own; otherwise a
    # nested directory appearing later could shadow the operator-selected root.
    if [[ -e "$configured/manifest.json" || -L "$configured/manifest.json" ]]; then
        pack_root="$configured"
    elif [[ -d "$configured/acfs-installer-cache" ]]; then
        pack_root="$configured/acfs-installer-cache"
    else
        pack_root="$configured"
    fi

    if [[ ! -f "$pack_root/manifest.json" || -L "$pack_root/manifest.json" || ! -r "$pack_root/manifest.json" ]]; then
        acfs_offline_pack_error "pack_missing_manifest" "$name" "manifest.json is absent under $pack_root"
        return 1
    fi
    if ! acfs_offline_pack_artifact_is_contained "$pack_root" "$pack_root/manifest.json"; then
        acfs_offline_pack_error "pack_path_escape" "$name" "manifest.json resolves outside the cache"
        return 1
    fi
    printf '%s\t%s\n' "$pack_root" "$pack_root/manifest.json"
}

acfs_offline_pack_path_is_safe() {
    local rel_path="${1:-}"

    case "$rel_path" in
        ""|.|..|/*|./*|../*|*/..|*"/../"*|*"/./"*|*"//"*|*$'\\'*|*"/"|*[[:cntrl:]]*|*$'\n'*|*$'\r'*|*$'\t'*)
            return 1
            ;;
    esac

    return 0
}

acfs_offline_pack_resolve_existing_path() {
    local path="${1:-}"
    local realpath_bin=""
    local dir=""
    local base=""

    [[ -n "$path" && -e "$path" ]] || return 1

    realpath_bin="$(acfs_security_system_binary_path realpath 2>/dev/null || true)"
    if [[ -n "$realpath_bin" ]]; then
        "$realpath_bin" -e -- "$path" 2>/dev/null || "$realpath_bin" -- "$path" 2>/dev/null
        return $?
    fi

    if [[ -d "$path" ]]; then
        (cd "$path" 2>/dev/null && pwd -P)
        return $?
    fi

    case "$path" in
        */*)
            dir="${path%/*}"
            base="${path##*/}"
            ;;
        *)
            dir="."
            base="$path"
            ;;
    esac

    (cd "$dir" 2>/dev/null && printf '%s/%s\n' "$(pwd -P)" "$base")
}

acfs_offline_pack_artifact_is_contained() {
    local pack_root="${1:-}"
    local artifact_file="${2:-}"
    local pack_root_real=""
    local artifact_real=""

    pack_root_real="$(acfs_offline_pack_resolve_existing_path "$pack_root" 2>/dev/null || true)"
    artifact_real="$(acfs_offline_pack_resolve_existing_path "$artifact_file" 2>/dev/null || true)"

    [[ -n "$pack_root_real" && "$pack_root_real" != "/" ]] || return 1
    [[ -n "$artifact_real" ]] || return 1
    [[ "$artifact_real" == "$pack_root_real/"* ]]
}

acfs_offline_pack_validate_manifest() {
    local pack_root="$1"
    local manifest_file="$2"
    local name="$3"
    local jq_bin=""
    local schema=""
    local schema_version=""
    local pack_mode=""
    local pack_scope=""
    local policy=""
    local expires_at=""
    local expires_epoch=""
    local now_epoch=""
    local arch=""
    local ubuntu_version=""
    local checksums_declared=""
    local checksums_actual=""
    local pack_checksums_actual=""
    local current_checksums_snapshot=""
    local pack_checksums_snapshot=""
    local manifest_declared=""
    local manifest_actual=""
    local pack_manifest_actual=""
    local current_manifest=""
    local current_manifest_snapshot=""
    local pack_manifest_snapshot=""
    local provenance_builder_env_declared=""
    local provenance_source_index_declared=""

    jq_bin="$(acfs_offline_pack_jq_bin)" || {
        acfs_offline_pack_error "pack_malformed_manifest" "$name" "jq is required to read manifest.json"
        return 1
    }

    if ! "$jq_bin" -e . "$manifest_file" >/dev/null 2>&1; then
        acfs_offline_pack_error "pack_malformed_manifest" "$name" "manifest.json is not valid JSON"
        return 1
    fi

    if ! "$jq_bin" -e '
        (type == "object") and
        (.schema | type == "string") and
        (.schemaVersion | type == "number" and floor == .) and
        (.generatedBy == "acfs installer-cache build") and
        (.generatedAt | type == "string" and length > 0) and
        (.expiresAt | type == "string" and length > 0) and
        (.staleAfterDays | type == "number" and floor == . and . > 0) and
        (.packMode | type == "string") and
        (.packScope | type == "string") and
        (.acfs | type == "object") and
        (.acfs.manifestSha256 | type == "string" and test("^[0-9a-f]{64}$")) and
        (.acfs.checksumsYamlSha256 | type == "string" and test("^[0-9a-f]{64}$")) and
        (.acfs.provenanceBuilderEnvSha256 | type == "string" and test("^[0-9a-f]{64}$")) and
        (.acfs.provenanceSourceIndexSha256 | type == "string" and test("^[0-9a-f]{64}$")) and
        (.targets | type == "array" and length == 1) and
        (all(.targets[];
            (.os == "ubuntu") and
            (.version | type == "string" and test("^[0-9]+\\.[0-9]+$")) and
            (.architecture == "x86_64" or .architecture == "aarch64")
        )) and
        (.modules | type == "array" and length > 0) and
        (all(.modules[];
            (.id | type == "string" and test("^[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_]*)*$")) and
            (.coverage == "entrypoint_cached") and
            (.verifiedInstallerKey | type == "string" and test("^[a-z][a-z0-9_]*$")) and
            (.verifiedInstallerRunner == "bash" or .verifiedInstallerRunner == "sh") and
            (.verifiedInstallerArgsRaw | type == "string" and ((test("[[:cntrl:]]")) | not))
        )) and
        (([.modules[].id] | length) == ([.modules[].id] | unique | length)) and
        (.artifacts | type == "array") and
        ((.artifacts | length) == (.modules | length)) and
        (all(.artifacts[];
            (.id == "\(.moduleId):\(.verifiedInstallerKey)") and
            (.moduleId | type == "string" and test("^[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_]*)*$")) and
            (.kind == "verified_installer_entrypoint") and
            (.verifiedInstallerKey | type == "string" and test("^[a-z][a-z0-9_]*$")) and
            ((.path | type) == "string") and
            (.path as $p |
                ($p | startswith("artifacts/")) and
                (($p | contains("\\")) | not) and
                (($p | test("[[:cntrl:]]")) | not) and
                ($p | split("/") | all(. != "" and . != "." and . != ".."))
            ) and
            ((.sourceUrl | type) == "string") and
            (.sourceUrl as $u |
                ($u | startswith("https://")) and
                (($u | contains("@")) | not) and
                (($u | contains("?")) | not) and
                (($u | contains("#")) | not) and
                (($u | contains("\\")) | not) and
                (($u | test("[[:space:]]")) | not) and
                (($u | test("[[:cntrl:]]")) | not)
            ) and
            (.sha256 | type == "string" and test("^[0-9a-f]{64}$")) and
            (.sizeBytes | type == "number" and floor == . and . >= 0 and . <= 16777216) and
            (.architecture == "x86_64" or .architecture == "aarch64")
        )) and
        (([.artifacts[].id] | length) == ([.artifacts[].id] | unique | length)) and
        (([.artifacts[].path] | length) == ([.artifacts[].path] | unique | length)) and
        (. as $root |
            all($root.artifacts[]; . as $artifact |
                any($root.modules[];
                    .id == $artifact.moduleId and
                    .verifiedInstallerKey == $artifact.verifiedInstallerKey
                )
            ) and
            all($root.modules[]; . as $pack_module |
                ([$root.artifacts[] |
                    select(
                        .moduleId == $pack_module.id and
                        .verifiedInstallerKey == $pack_module.verifiedInstallerKey
                    )
                ] | length) == 1
            ) and
            all($root.artifacts[]; .architecture == $root.targets[0].architecture)
        ) and
        (.failures | type == "array" and length == 0) and
        (.policy | type == "object") and
        (.policy.entrypointFetchMode == "cache_required") and
        (.policy.executionNetworkMode == "required") and
        (.policy.transitiveClosure == "not_bundled") and
        (.policy.bootstrap == "not_bundled") and
        (.policy.verifiedInstallerPolicy | type == "string") and
        (.policy.partialPackPolicy == "refuse_unless_best_effort_diagnostic")
    ' "$manifest_file" >/dev/null 2>&1; then
        acfs_offline_pack_error "pack_malformed_manifest" "$name" "manifest.json is missing required cache security fields or contains duplicate identities"
        return 1
    fi

    schema="$("$jq_bin" -r '.schema // empty' "$manifest_file")"
    schema_version="$("$jq_bin" -r '.schemaVersion // empty' "$manifest_file")"
    if [[ "$schema" != "acfs.verified-installer-entrypoint-cache.v1" || "$schema_version" != "1" ]]; then
        acfs_offline_pack_error "pack_schema_unsupported" "$name" "unsupported schema=${schema:-missing} schemaVersion=${schema_version:-missing}"
        return 1
    fi

    pack_mode="$("$jq_bin" -r '.packMode' "$manifest_file")"
    if [[ "$pack_mode" != "entrypoint-cache" ]]; then
        acfs_offline_pack_error "pack_unbundled_required_module" "$name" "packMode=$pack_mode cannot satisfy a required installer entrypoint cache"
        return 1
    fi

    pack_scope="$("$jq_bin" -r '.packScope' "$manifest_file")"
    if [[ "$pack_scope" != "verified_installer_entrypoints" ]]; then
        acfs_offline_pack_error "pack_unbundled_required_module" "$name" "packScope=$pack_scope is not a verified installer entrypoint cache"
        return 1
    fi

    policy="$("$jq_bin" -r '.policy.verifiedInstallerPolicy // empty' "$manifest_file")"
    if [[ "$policy" != "must_match_checksums_yaml" ]]; then
        acfs_offline_pack_error "pack_checksums_mismatch" "$name" "verifiedInstallerPolicy must be must_match_checksums_yaml"
        return 1
    fi

    expires_at="$("$jq_bin" -r '.expiresAt // empty' "$manifest_file")"
    expires_epoch="$(acfs_security_date -u -d "$expires_at" +%s 2>/dev/null || true)"
    now_epoch="$(acfs_security_date -u +%s 2>/dev/null || true)"
    if [[ -z "$expires_at" || -z "$expires_epoch" || -z "$now_epoch" || "$now_epoch" -gt "$expires_epoch" ]]; then
        acfs_offline_pack_error "pack_expired" "$name" "expiresAt=${expires_at:-missing}"
        return 1
    fi

    arch="$(acfs_offline_pack_current_arch)" || {
        acfs_offline_pack_error "pack_arch_unsupported" "$name" "unable to determine current architecture"
        return 1
    }
    ubuntu_version="$(acfs_offline_pack_current_ubuntu_version 2>/dev/null || true)"
    if [[ -z "$ubuntu_version" ]]; then
        acfs_offline_pack_error "pack_ubuntu_unsupported" "$name" "unable to determine Ubuntu VERSION_ID"
        return 1
    fi
    if ! "$jq_bin" -e --arg ubuntuVersion "$ubuntu_version" '
        any(.targets[]; .os == "ubuntu" and .version == $ubuntuVersion)
    ' "$manifest_file" >/dev/null; then
        acfs_offline_pack_error "pack_ubuntu_unsupported" "$name" "Ubuntu $ubuntu_version is not listed in targets[]"
        return 1
    fi
    if ! "$jq_bin" -e --arg arch "$arch" --arg ubuntuVersion "$ubuntu_version" '
        any(.targets[]; .os == "ubuntu" and .architecture == $arch and .version == $ubuntuVersion)
    ' "$manifest_file" >/dev/null; then
        acfs_offline_pack_error "pack_arch_unsupported" "$name" "architecture $arch is not cached for Ubuntu $ubuntu_version"
        return 1
    fi

    checksums_declared="$("$jq_bin" -r '.acfs.checksumsYamlSha256' "$manifest_file")"
    if [[ -z "$checksums_declared" || -z "${CHECKSUMS_FILE:-}" || ! -f "${CHECKSUMS_FILE:-}" || -L "${CHECKSUMS_FILE:-}" || ! -r "${CHECKSUMS_FILE:-}" ]]; then
        acfs_offline_pack_error "pack_checksums_mismatch" "$name" "current checksums.yaml is unavailable for pack comparison"
        return 1
    fi
    if [[ ! -f "$pack_root/checksums.yaml" || -L "$pack_root/checksums.yaml" || ! -r "$pack_root/checksums.yaml" ]]; then
        acfs_offline_pack_error "pack_checksums_mismatch" "$name" "pack copy of checksums.yaml is missing"
        return 1
    fi
    if ! acfs_offline_pack_artifact_is_contained "$pack_root" "$pack_root/checksums.yaml"; then
        acfs_offline_pack_error "pack_path_escape" "$name" "pack copy of checksums.yaml resolves outside the cache"
        return 1
    fi
    current_checksums_snapshot="$(
        acfs_installer_cache_snapshot_regular_file \
            "$CHECKSUMS_FILE" 8388608 "/tmp/acfs-current-checksums.XXXXXX" \
            "pack_checksums_mismatch" "$name" "current checksums.yaml"
    )" || return 1
    pack_checksums_snapshot="$(
        acfs_installer_cache_snapshot_regular_file \
            "$pack_root/checksums.yaml" 8388608 "/tmp/acfs-cache-checksums.XXXXXX" \
            "pack_checksums_mismatch" "$name" "cached checksums.yaml"
    )" || {
        _acfs_remove_temp_files "$current_checksums_snapshot"
        return 1
    }
    checksums_actual="$(calculate_file_sha256 "$current_checksums_snapshot")" || {
        _acfs_remove_temp_files "$current_checksums_snapshot" "$pack_checksums_snapshot"
        acfs_offline_pack_error "pack_checksums_mismatch" "$name" "failed to checksum current checksums.yaml snapshot"
        return 1
    }
    pack_checksums_actual="$(calculate_file_sha256 "$pack_checksums_snapshot")" || {
        _acfs_remove_temp_files "$current_checksums_snapshot" "$pack_checksums_snapshot"
        acfs_offline_pack_error "pack_checksums_mismatch" "$name" "failed to checksum cached checksums.yaml snapshot"
        return 1
    }
    _acfs_remove_temp_files "$current_checksums_snapshot" "$pack_checksums_snapshot"
    if [[ "$checksums_actual" != "$checksums_declared" ]]; then
        acfs_offline_pack_error "pack_checksums_mismatch" "$name" "cache was built with a different checksums.yaml"
        return 1
    fi
    if [[ "$pack_checksums_actual" != "$checksums_declared" ]]; then
        acfs_offline_pack_error "pack_checksums_mismatch" "$name" "pack copy of checksums.yaml does not match manifest"
        return 1
    fi

    manifest_declared="$("$jq_bin" -r '.acfs.manifestSha256' "$manifest_file")"
    if [[ ! -f "$pack_root/acfs.manifest.yaml" || -L "$pack_root/acfs.manifest.yaml" || ! -r "$pack_root/acfs.manifest.yaml" ]] \
        || ! acfs_offline_pack_artifact_is_contained "$pack_root" "$pack_root/acfs.manifest.yaml"; then
        acfs_offline_pack_error "pack_malformed_manifest" "$name" "pack copy of acfs.manifest.yaml is missing or unsafe"
        return 1
    fi
    current_manifest="$(acfs_offline_pack_current_manifest_file 2>/dev/null || true)"
    if [[ -z "$current_manifest" || ! -f "$current_manifest" || -L "$current_manifest" ]]; then
        acfs_offline_pack_error "pack_malformed_manifest" "$name" "current acfs.manifest.yaml is unavailable for cache comparison"
        return 1
    fi
    pack_manifest_snapshot="$(
        acfs_installer_cache_snapshot_regular_file \
            "$pack_root/acfs.manifest.yaml" 8388608 "/tmp/acfs-cache-manifest-yaml.XXXXXX" \
            "pack_malformed_manifest" "$name" "cached acfs.manifest.yaml"
    )" || return 1
    current_manifest_snapshot="$(
        acfs_installer_cache_snapshot_regular_file \
            "$current_manifest" 8388608 "/tmp/acfs-current-manifest-yaml.XXXXXX" \
            "pack_malformed_manifest" "$name" "current acfs.manifest.yaml"
    )" || {
        _acfs_remove_temp_files "$pack_manifest_snapshot"
        return 1
    }
    pack_manifest_actual="$(calculate_file_sha256 "$pack_manifest_snapshot")" || {
        _acfs_remove_temp_files "$pack_manifest_snapshot" "$current_manifest_snapshot"
        acfs_offline_pack_error "pack_malformed_manifest" "$name" "failed to checksum cached acfs.manifest.yaml snapshot"
        return 1
    }
    manifest_actual="$(calculate_file_sha256 "$current_manifest_snapshot")" || {
        _acfs_remove_temp_files "$pack_manifest_snapshot" "$current_manifest_snapshot"
        acfs_offline_pack_error "pack_malformed_manifest" "$name" "failed to checksum current acfs.manifest.yaml snapshot"
        return 1
    }
    _acfs_remove_temp_files "$pack_manifest_snapshot" "$current_manifest_snapshot"
    if [[ "$pack_manifest_actual" != "$manifest_declared" ]]; then
        acfs_offline_pack_error "pack_malformed_manifest" "$name" "pack copy of acfs.manifest.yaml does not match manifest.json"
        return 1
    fi
    if [[ "$manifest_actual" != "$manifest_declared" ]]; then
        acfs_offline_pack_error "pack_malformed_manifest" "$name" "cache was built with a different acfs.manifest.yaml"
        return 1
    fi

    provenance_builder_env_declared="$("$jq_bin" -r '.acfs.provenanceBuilderEnvSha256' "$manifest_file")"
    provenance_source_index_declared="$("$jq_bin" -r '.acfs.provenanceSourceIndexSha256' "$manifest_file")"
    acfs_installer_cache_verify_bound_file \
        "$pack_root" "provenance/builder-env.json" "$provenance_builder_env_declared" \
        8388608 "pack_malformed_manifest" "$name" || return 1
    acfs_installer_cache_verify_bound_file \
        "$pack_root" "provenance/source-index.json" "$provenance_source_index_declared" \
        8388608 "pack_malformed_manifest" "$name" || return 1

    return 0
}

acfs_offline_pack_verify_artifact() {
    local url="$1"
    local expected_sha256="$2"
    local name="$3"
    local pack_info=""
    local pack_root=""
    local manifest_source=""
    local manifest_snapshot=""
    local status=0

    pack_info="$(acfs_offline_pack_locate "$name")" || return 1
    pack_root="${pack_info%%$'\t'*}"
    manifest_source="${pack_info#*$'\t'}"
    manifest_snapshot="$(
        acfs_installer_cache_snapshot_regular_file \
            "$manifest_source" \
            8388608 \
            "/tmp/acfs-installer-cache-manifest.XXXXXX" \
            "pack_malformed_manifest" \
            "$name" \
            "manifest.json"
    )" || return 1

    _acfs_offline_pack_verify_artifact_snapshot \
        "$pack_root" "$manifest_snapshot" "$url" "$expected_sha256" "$name" || status=$?
    _acfs_remove_temp_files "$manifest_snapshot"
    return "$status"
}

_acfs_offline_pack_verify_artifact_snapshot() {
    local pack_root="$1"
    local manifest_file="$2"
    local url="$3"
    local expected_sha256="$4"
    local name="$5"
    local jq_bin=""
    local arch=""
    local artifact_tsv=""
    local key_count=""
    local module_id=""
    local rel_path=""
    local artifact_sha=""
    local size_bytes=""
    local artifact_file=""
    local artifact_snapshot=""
    local actual_sha=""
    local actual_size=""
    local copy_limit=0
    local head_bin=""
    local timeout_bin=""
    local emit_status=0

    acfs_offline_pack_validate_manifest "$pack_root" "$manifest_file" "$name" || return 1

    jq_bin="$(acfs_offline_pack_jq_bin)" || return 1
    arch="$(acfs_offline_pack_current_arch)" || return 1
    if ! artifact_tsv="$("$jq_bin" -r --arg key "$name" --arg url "$url" --arg sha "$expected_sha256" --arg arch "$arch" '
        [
            .artifacts[]?
            | select(.kind == "verified_installer_entrypoint" and .verifiedInstallerKey == $key)
            | select(.sourceUrl == $url)
            | select(.sha256 == $sha)
            | select(.architecture == $arch)
        ]
        | first // empty
        | if type == "object" then [.moduleId, .path, .sha256, (.sizeBytes | tostring)] | @tsv else empty end
    ' "$manifest_file")"; then
        acfs_offline_pack_error "pack_malformed_manifest" "$name" "failed to resolve cached entrypoint"
        return 1
    fi

    if [[ -z "$artifact_tsv" ]]; then
        if ! key_count="$("$jq_bin" -r --arg key "$name" '[.artifacts[] | select(.verifiedInstallerKey == $key)] | length' "$manifest_file")"; then
            acfs_offline_pack_error "pack_malformed_manifest" "$name" "failed to inspect cached entrypoint identities"
            return 1
        fi
        if [[ "$key_count" == "0" ]]; then
            acfs_offline_pack_error "pack_unbundled_required_module" "$name" "no cached entrypoint has verifiedInstallerKey=$name"
        else
            acfs_offline_pack_error "pack_checksums_mismatch" "$name" "no artifact matches the requested URL, sha256, and architecture"
        fi
        return 1
    fi

    IFS=$'\t' read -r module_id rel_path artifact_sha size_bytes <<< "$artifact_tsv"
    if ! "$jq_bin" -e --arg moduleId "$module_id" --arg key "$name" '
        any(.modules[]; .id == $moduleId and .coverage == "entrypoint_cached" and .verifiedInstallerKey == $key)
    ' "$manifest_file" >/dev/null; then
        acfs_offline_pack_error "pack_unbundled_required_module" "$name" "module $module_id is not marked entrypoint_cached for verifiedInstallerKey=$name"
        return 1
    fi

    if ! acfs_offline_pack_path_is_safe "$rel_path"; then
        acfs_offline_pack_error "pack_path_escape" "$name" "artifact path is unsafe: $rel_path"
        return 1
    fi

    artifact_file="$pack_root/$rel_path"
    if [[ ! -f "$artifact_file" ]]; then
        acfs_offline_pack_error "pack_unbundled_required_module" "$name" "artifact file is missing or unsafe: $rel_path"
        return 1
    fi
    if ! acfs_offline_pack_artifact_is_contained "$pack_root" "$artifact_file"; then
        acfs_offline_pack_error "pack_path_escape" "$name" "artifact path resolves outside the pack: $rel_path"
        return 1
    fi
    if [[ -L "$artifact_file" ]]; then
        acfs_offline_pack_error "pack_unbundled_required_module" "$name" "artifact file is missing or unsafe: $rel_path"
        return 1
    fi

    if [[ ! "$size_bytes" =~ ^[0-9]+$ ]] || (( size_bytes > 16777216 )); then
        acfs_offline_pack_error "pack_hash_mismatch" "$name" "artifact $rel_path exceeds the 16 MiB installer-entrypoint limit"
        return 1
    fi

    # The pack can live on removable or otherwise shared storage. Snapshot the
    # artifact into a private file before verification so a concurrent rename
    # cannot swap different bytes into the later stdout read (TOCTOU).
    artifact_snapshot="$(acfs_security_system_mktemp "acfs-installer-cache-artifact.XXXXXX" "$((size_bytes + 1))")" || {
        acfs_offline_pack_error "pack_hash_mismatch" "$name" "failed to create a private snapshot for $rel_path"
        return 1
    }
    head_bin="$(acfs_security_required_binary_path head 2>/dev/null || true)"
    timeout_bin="$(acfs_security_required_binary_path timeout 2>/dev/null || true)"
    copy_limit=$((size_bytes + 1))
    if [[ -z "$head_bin" || -z "$timeout_bin" ]] \
        || ! "$timeout_bin" 5 "$head_bin" -c "$copy_limit" -- "$artifact_file" > "$artifact_snapshot"; then
        acfs_offline_pack_error "pack_hash_mismatch" "$name" "failed to snapshot artifact $rel_path"
        _acfs_remove_temp_files "$artifact_snapshot"
        return 1
    fi

    actual_sha="$(calculate_file_sha256 "$artifact_snapshot")" || {
        acfs_offline_pack_error "pack_hash_mismatch" "$name" "failed to checksum artifact $rel_path"
        _acfs_remove_temp_files "$artifact_snapshot"
        return 1
    }
    if [[ "$artifact_sha" != "$expected_sha256" ]]; then
        acfs_offline_pack_error "pack_checksums_mismatch" "$name" "manifest sha256 for $rel_path does not match checksums.yaml"
        _acfs_remove_temp_files "$artifact_snapshot"
        return 1
    fi
    if [[ "$actual_sha" != "$expected_sha256" ]]; then
        acfs_offline_pack_error "pack_hash_mismatch" "$name" "artifact $rel_path does not match expected sha256"
        _acfs_remove_temp_files "$artifact_snapshot"
        return 1
    fi

    actual_size="$(acfs_security_file_size "$artifact_snapshot")" || {
        acfs_offline_pack_error "pack_hash_mismatch" "$name" "failed to measure artifact $rel_path"
        _acfs_remove_temp_files "$artifact_snapshot"
        return 1
    }
    if [[ "$actual_size" != "$size_bytes" ]]; then
        acfs_offline_pack_error "pack_hash_mismatch" "$name" "artifact $rel_path changed while it was snapshotted"
        _acfs_remove_temp_files "$artifact_snapshot"
        return 1
    fi

    log_detail "installer_cache_hit tool=$name module=$module_id artifact=$rel_path"
    log_success "Verified cached installer entrypoint: $name"
    acfs_security_cat_file "$artifact_snapshot" || emit_status=$?
    _acfs_remove_temp_files "$artifact_snapshot"
    return "$emit_status"
}

# Fetch content and calculate checksum (using temp file)
fetch_checksum() {
    local url="$1"
    local evidence_dir="${2:-}"

    if ! enforce_https "$url"; then
        return 1
    fi

    # Create safe temp file
    local tmp_file
    if [[ -n "$evidence_dir" ]]; then
        [[ "${ACFS_SECURITY_RETAIN_TEMP_FILES:-false}" == "true" \
            && -d "$evidence_dir" && ! -L "$evidence_dir" ]] || return 1
        tmp_file="$evidence_dir/body"
        ( umask 077; set -o noclobber; : > "$tmp_file" ) || return 1
    else
        tmp_file="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-fetch.XXXXXX")" || {
            log_error "Failed to create temp file"
            return 1
        }
    fi

    local status=0
    local file_sha256=""

    if ! acfs_download_to_file "$url" "$tmp_file" "$url"; then
        log_error "Failed to fetch $url"
        status=1
    elif ! file_sha256=$(calculate_file_sha256 "$tmp_file"); then
        log_error "Failed to checksum $url"
        status=1
    else
        printf '%s\n' "$file_sha256"
    fi

    _acfs_remove_temp_files "$tmp_file"
    return "$status"
}

# Verify URL content against expected checksum
#
# Downloads to a temporary file, verifies the checksum, and if valid,
# prints the content to stdout. This ensures binary safety (no null byte stripping)
# and verification before execution.
#
# Arguments:
#   $1 - URL
#   $2 - Expected SHA256
#   $3 - Name (for logging)
verify_checksum() {
    local url="$1"
    local expected_sha256="$2"
    local name="${3:-installer}"
    local fresh_tmp_file=""
    ACFS_LAST_MODULE_FAILURE_REASON=""

    if ! enforce_https "$url"; then
        return 1
    fi

    if acfs_offline_pack_requested; then
        local offline_status=0
        acfs_offline_pack_verify_artifact "$url" "$expected_sha256" "$name" || offline_status=$?
        if [[ "$offline_status" -eq 0 ]]; then
            return 0
        fi
        # Supplying a cache is an explicit capability constraint: never turn a
        # missing or invalid cached entrypoint into an ambient live fetch.
        return "$offline_status"
    fi

    # Create safe temp file
    local tmp_file
    tmp_file="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-verify.XXXXXX")" || {
        log_error "Failed to create temp file for $name"
        return 1
    }

    local status=0
    local verified_file=""

    if ! acfs_download_to_file "$url" "$tmp_file" "$name"; then
        log_error "Security Error: Failed to fetch $name"
        # Human-meaningful category for install_helpers.sh's per-module
        # failure summary -- never a raw curl exit code or HTTP status.
        ACFS_LAST_MODULE_FAILURE_REASON="network"
        status=1
    fi

    local actual_sha256=""
    if [[ "$status" -eq 0 ]] && ! actual_sha256=$(calculate_file_sha256 "$tmp_file"); then
        log_error "Security Error: Failed to checksum $name"
        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
        status=1
    fi

    if [[ "$status" -eq 0 && "$actual_sha256" != "$expected_sha256" ]]; then
        local refreshed_expected_sha256=""
        local refreshed_url="$url"
        local refreshed_actual_sha256=""

        if acfs_refresh_loaded_checksums_from_remote; then
            refreshed_expected_sha256="$(get_checksum "$name")"
            refreshed_url="${KNOWN_INSTALLERS[$name]:-$url}"

            if [[ -n "$refreshed_expected_sha256" ]]; then
                if [[ "$refreshed_url" == "$url" && "$actual_sha256" == "$refreshed_expected_sha256" ]]; then
                    log_success "Verified with refreshed checksums: $name"
                    verified_file="$tmp_file"
                fi

                # Retrying the identical URL against the identical rejected
                # pin cannot repair stale metadata. Only a changed contract
                # justifies another download; matching refreshed metadata can
                # already accept the original exact bytes above.
                if [[ -z "$verified_file" && ( "$refreshed_url" != "$url" || "$refreshed_expected_sha256" != "$expected_sha256" ) ]]; then
                    fresh_tmp_file="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-verify.XXXXXX" 2>/dev/null)" || fresh_tmp_file=""
                    if [[ -n "$fresh_tmp_file" ]] && acfs_download_to_file "$refreshed_url" "$fresh_tmp_file" "$name"; then
                        refreshed_actual_sha256="$(calculate_file_sha256 "$fresh_tmp_file")" || refreshed_actual_sha256=""
                        if [[ -n "$refreshed_actual_sha256" && "$refreshed_actual_sha256" == "$refreshed_expected_sha256" ]]; then
                            log_success "Verified with refreshed checksums: $name"
                            verified_file="$fresh_tmp_file"
                        fi
                    fi
                fi

                expected_sha256="$refreshed_expected_sha256"
                url="$refreshed_url"
                [[ -n "$refreshed_actual_sha256" ]] && actual_sha256="$refreshed_actual_sha256"
            fi
        fi

        # A trusted GitHub owner is not a substitute for checksum metadata.
        # Consistent bytes across downloads may only prove CDN consistency; the
        # installer still needs a matching checked-in or freshly loaded checksum.

        if [[ -z "$verified_file" ]]; then
            log_error "Security Error: Checksum mismatch for $name"
            ACFS_LAST_MODULE_FAILURE_REASON="checksum"
            printf "  Expected: %s\n" "$expected_sha256" >&2
            printf "  Actual:   %s\n" "$actual_sha256" >&2
            printf "  URL: %s\n" "$url" >&2
            printf "  Refusing to execute unverified installer script.\n" >&2
            printf "  Fix:\n" >&2
            if [[ "${ACFS_CHECKSUMS_REMOTE_REFRESHED:-false}" == "true" && "${ACFS_CHECKSUMS_REF:-main}" != "main" ]]; then
                # A branch or an explicit --checksums-ref can simply be behind
                # main, so the pin that was re-checked is not the newest one.
                printf "    - End users: ACFS already re-checked this installer against checksums.yaml at ref %s,\n" "$ACFS_CHECKSUMS_REF" >&2
                printf "      and that pin does not match either. That ref can be behind main, so retry with\n" >&2
                printf "      --checksums-ref main (for acfs update: ACFS_CHECKSUMS_REF=main). If main does not\n" >&2
                printf "      match either, the PUBLISHED pin is stale and there is nothing to repair locally.\n" >&2
                printf "      Hold the tool until a new pin is published:\n" >&2
            elif [[ "${ACFS_CHECKSUMS_REMOTE_REFRESHED:-false}" == "true" ]]; then
                printf "    - End users: ACFS already re-checked this installer against the newest published\n" >&2
                printf "      checksums.yaml (ref: %s), and that pin does not match either, so retrying now or\n" "${ACFS_CHECKSUMS_REF:-main}" >&2
                printf "      --checksums-ref main will not help. Upstream changed its installer and the PUBLISHED\n" >&2
                printf "      pin is stale; there is nothing to repair locally. A new pin is published after the\n" >&2
                printf "      changed installer has been checked. Hold the tool until then:\n" >&2
            else
                printf "    - End users: ACFS could not load the newest published checksums.yaml (ref: %s) to\n" "${ACFS_CHECKSUMS_REF:-main}" >&2
                printf "      re-check this pin, so a refreshed pin may already exist. Retry when GitHub is\n" >&2
                printf "      reachable. If the mismatch persists, the PUBLISHED pin is stale. Hold the tool until\n" >&2
                printf "      it is refreshed:\n" >&2
            fi
            printf "        acfs hold %s --reason \"stale installer pin\" --expiry YYYY-MM-DD\n" "$name" >&2
            printf "      and report it at https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues\n" >&2
            printf "    - Maintainers: regenerate checksums.yaml with:\n" >&2
            printf "        ./scripts/lib/security.sh --update-checksums > /tmp/acfs-checksums.candidate.yaml\n" >&2
            printf "        diff -u checksums.yaml /tmp/acfs-checksums.candidate.yaml   # review, then copy over\n" >&2
            status=1
        fi
    elif [[ "$status" -eq 0 ]]; then
        log_success "Verified: $name"
        verified_file="$tmp_file"
    fi

    if [[ "$status" -eq 0 ]]; then
        # Return the verified content (verbatim bytes) on stdout.
        acfs_security_cat_file "$verified_file"
        status=$?
    fi

    _acfs_remove_temp_files "$tmp_file" "$fresh_tmp_file"
    return "$status"
}

# Stage a fully verified installer in a target-readable, read-only file.
#
# The caller supplies the name of a variable that receives the staging path and
# must remove that exact file with _acfs_remove_temp_files after execution. The
# file lives in a trusted system temp directory rather than caller-controlled
# TMPDIR so a privileged caller can safely hand it to the target user.
#
# Arguments:
#   $1 - Output variable name
#   $2 - URL
#   $3 - Expected SHA256
#   $4 - Name (for logging)
acfs_stage_verified_installer() {
    local staging_output_name="${1:-}"
    local url="${2:-}"
    local expected_sha256="${3:-}"
    local name="${4:-installer}"
    local staging_file=""
    local chmod_bin=""
    local verify_status=0

    if [[ ! "$staging_output_name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
        log_error "Invalid output variable for verified installer staging"
        return 1
    fi
    if ! printf -v "$staging_output_name" '%s' ""; then
        log_error "Unable to initialize verified installer staging output"
        return 1
    fi

    if [[ -z "$expected_sha256" ]]; then
        log_error "Security Error: Missing checksum for $name"
        ACFS_LAST_MODULE_FAILURE_REASON="checksum"
        return 1
    fi

    staging_file="$(acfs_security_system_mktemp "acfs-verified-installer.XXXXXX")" || {
        log_error "Failed to create verified installer staging file for $name (no system temp dir took a test write: full or over a per-user quota?)"
        ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
        return 1
    }
    if [[ -z "$staging_file" ]]; then
        log_error "Verified installer staging returned an empty path for $name"
        ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
        return 1
    fi

    if verify_checksum "$url" "$expected_sha256" "$name" > "$staging_file"; then
        :
    else
        verify_status=$?
        _acfs_remove_temp_files "$staging_file"
        return "$verify_status"
    fi

    if chmod_bin="$(acfs_security_required_binary_path chmod)"; then
        :
    else
        verify_status=$?
        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"
        _acfs_remove_temp_files "$staging_file"
        return "$verify_status"
    fi
    if ! "$chmod_bin" 0444 "$staging_file"; then
        log_error "Failed to make verified installer staging readable for $name"
        ACFS_LAST_MODULE_FAILURE_REASON="environment setup"
        _acfs_remove_temp_files "$staging_file"
        return 1
    fi

    printf -v "$staging_output_name" '%s' "$staging_file"
}

# Execute a fully staged verified installer with a trusted shell interpreter.
# Arguments:
#   $1 - Runner (bash or sh)
#   $2 - URL
#   $3 - Expected SHA256
#   $4 - Name (for logging)
#   $@ - Additional args to pass to the installer
fetch_and_run_with_runner() {
    if [[ $# -lt 4 ]]; then
        log_error "fetch_and_run_with_runner requires runner, URL, checksum, and name"
        return 1
    fi

    local runner="${1:-}"
    local url="${2:-}"
    local expected_sha256="${3:-}"
    local name="${4:-installer}"
    local runner_bin=""
    local verified_installer_file=""
    local status=0
    shift 4 || true
    local args=("$@")

    case "$runner" in
        bash|sh) ;;
        *)
            log_error "Unsupported verified installer runner: ${runner:-<empty>}"
            return 1
            ;;
    esac

    if ! enforce_https "$url"; then
        return 1
    fi

    if [[ -z "$expected_sha256" ]]; then
        log_error "Security Error: Missing checksum for $name"
        printf "  URL: %s\n" "$url" >&2
        printf "  Refusing to execute unverified installer script.\n" >&2
        printf "  Fix:\n" >&2
        printf "    - End users: update ACFS to refresh checksums.yaml (re-run install.sh / update scripts)\n" >&2
        printf "    - Maintainers: regenerate checksums.yaml with:\n" >&2
        printf "        ./scripts/lib/security.sh --update-checksums > checksums.yaml\n" >&2
        return 1
    fi

    runner_bin="$(acfs_security_required_binary_path "$runner")" || return $?
    acfs_stage_verified_installer verified_installer_file "$url" "$expected_sha256" "$name" || return $?

    if "$runner_bin" "$verified_installer_file" "${args[@]}"; then
        status=0
    else
        status=$?
    fi

    _acfs_remove_temp_files "$verified_installer_file"
    return "$status"
}

# Fetch and run with Bash after complete verification and staging.
fetch_and_run() {
    local url="$1"
    local expected_sha256="${2:-}"
    local name="${3:-installer}"
    shift 3 || true

    fetch_and_run_with_runner bash "$url" "$expected_sha256" "$name" "$@"
}

# ============================================================
# Fetch and Run with Recovery (bead anq)
# ============================================================

# Fetch and run installer with checksum mismatch recovery
#
# Unlike fetch_and_run(), this function handles checksum mismatches
# gracefully by calling handle_checksum_mismatch() which can:
#   - Skip the tool (return 0)
#   - Abort installation (return 1)
#
# NOTE: Mismatched scripts are not executed. To install updated scripts, regenerate checksums.yaml.
#
# Arguments:
#   $1 - URL to fetch
#   $2 - Expected SHA256 checksum
#   $3 - Tool name (for display and classification)
#   $@ - Additional args to pass to the installer
#
# Environment:
#   ACFS_INTERACTIVE - "true" for prompts, "false" for auto-handling
#   ACFS_BATCH_CHECKSUMS - "true" to defer to batch handler
#
# Returns:
#   0 - Success (installed or skipped)
#   1 - Failure (abort or error)
#
fetch_and_run_with_recovery() {
    local url="$1"
    local expected_sha256="${2:-}"
    local name="${3:-installer}"
    local bash_bin=""
    shift 3 || true
    local args=("$@")

    if ! enforce_https "$url"; then
        return 1
    fi

    if [[ -z "$expected_sha256" ]]; then
        log_error "Security Error: Missing checksum for $name"
        printf "  URL: %s\n" "$url" >&2
        printf "  Refusing to execute unverified installer script.\n" >&2
        printf "  Fix:\n" >&2
        printf "    - End users: update ACFS to refresh checksums.yaml (re-run install.sh / update scripts)\n" >&2
        printf "    - Maintainers: regenerate checksums.yaml with:\n" >&2
        printf "        ./scripts/lib/security.sh --update-checksums > checksums.yaml\n" >&2
        return 1
    fi

    bash_bin="$(acfs_security_required_binary_path bash)" || return $?

    # Create safe temp file
    local tmp_file
    tmp_file="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-recovery.XXXXXX")" || {
        log_error "Failed to create temp file for $name"
        return 1
    }

    local status=0

    # Fetch content to file with retries
    if ! acfs_download_to_file "$url" "$tmp_file" "$name"; then
        log_error "Error: Failed to fetch $name"
        status=1
    fi

    # Calculate actual checksum
    local actual_sha256=""
    if [[ "$status" -eq 0 ]] && ! actual_sha256=$(calculate_file_sha256 "$tmp_file"); then
        log_error "Error: Failed to calculate checksum for $name"
        status=1
    fi

    # Check for mismatch
    if [[ "$status" -eq 0 && "$actual_sha256" != "$expected_sha256" ]]; then
        # Call mismatch handler
        handle_checksum_mismatch "$name" "$expected_sha256" "$actual_sha256" "$url"
        local mismatch_result=$?

        case $mismatch_result in
            0)
                # Skip - tool was skipped, continue installation
                log_info "Skipped: $name (checksum mismatch)"
                status=0
                ;;
            1)
                # Abort - user or policy chose to abort
                status=1
                ;;
            *)
                log_error "Error: Unexpected checksum mismatch handler result for $name: $mismatch_result"
                status=1
                ;;
        esac
    elif [[ "$status" -eq 0 ]]; then
        log_success "Verified: $name"
        # Run the installer
        "$bash_bin" "$tmp_file" "${args[@]}"
        status=$?
    fi

    _acfs_remove_temp_files "$tmp_file"
    return "$status"
}

# ============================================================
# Print Mode Support
# ============================================================

# Print all upstream URLs that will be fetched
print_upstream_urls() {
    echo ""
    printf "${CYAN}Upstream Installers${NC}\n"
    echo "============================================================"
    echo ""
    echo "The following scripts will be downloaded and executed:"
    echo ""

    for name in "${!KNOWN_INSTALLERS[@]}"; do
        local url="${KNOWN_INSTALLERS[$name]}"
        printf "  %-20s %s\n" "$name:" "$url"
    done | acfs_security_sort_lines

    echo ""
    printf "${DIM}All URLs use HTTPS for secure transport.${NC}\n"
    echo ""
}

# Print URLs with current checksums (for updating checksums.yaml)
print_current_checksums() {
    local had_failure=false
    local tmp_output=""

    tmp_output="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-checksums-out.XXXXXX" 2>/dev/null)" || tmp_output=""

    if [[ -z "$tmp_output" ]]; then
        echo "ERROR: unable to create temp file for checksums output" >&2
        return 1
    fi

    # Progress info to stderr (not part of YAML output)
    echo "" >&2
    printf "${CYAN}Generating checksums.yaml...${NC}\n" >&2
    echo "" >&2

    {
        # YAML output to stdout
        echo "# checksums.yaml - Auto-generated $(acfs_security_date -Iseconds)"
        echo "# Run: ./scripts/lib/security.sh --update-checksums"
        echo ""
        echo "installers:"
    } >"$tmp_output"

    local -a installer_names=()
    local name=""
    for name in "${!KNOWN_INSTALLERS[@]}"; do
        installer_names+=("$name")
    done
    if [[ ${#installer_names[@]} -gt 0 ]]; then
        mapfile -t installer_names < <(printf '%s\n' "${installer_names[@]}" | acfs_security_sort_lines)
    fi

    local wrote_entry=false
    for name in "${installer_names[@]}"; do
        local url="${KNOWN_INSTALLERS[$name]}"
        local sha256

        printf "  Fetching %s... " "$name" >&2
        sha256=$(fetch_checksum "$url") || {
            echo "FAILED" >&2
            had_failure=true
            continue
        }

        if [[ ! "$sha256" =~ ^[0-9a-f]{64}$ ]]; then
            echo "FAILED (invalid hash format)" >&2
            had_failure=true
            continue
        fi
        echo "done" >&2

        {
            if [[ "$wrote_entry" == "true" ]]; then
                echo ""
            fi
            echo "  $name:"
            echo "    url: \"$url\""
            echo "    sha256: \"$sha256\""
        } >>"$tmp_output"
        wrote_entry=true
    done

    if [[ "$had_failure" == "true" ]]; then
        _acfs_remove_temp_files "$tmp_output"
        echo "ERROR: one or more installer checksums failed to fetch; refusing to emit incomplete checksums.yaml" >&2
        return 1
    fi

    local emit_status=0
    acfs_security_cat_file "$tmp_output" || emit_status=$?
    _acfs_remove_temp_files "$tmp_output"
    return "$emit_status"
}

# ============================================================
# Checksums File Management
# ============================================================

acfs_strict_checksums_error() {
    local file="$1"
    local line_number="$2"
    local detail="$3"

    if [[ "$line_number" =~ ^[1-9][0-9]*$ ]]; then
        log_error "Non-canonical checksums policy at $file:$line_number: $detail"
    else
        log_error "Non-canonical checksums policy at $file: $detail"
    fi
}

# Parse only the byte shape emitted by --update-checksums.  This strict parser
# is for automated security decisions; load_checksums below intentionally stays
# permissive for interactive installer compatibility.
#
# Arguments:
#   $1 - checksums.yaml snapshot
#   $2 - name of associative-array output for URLs
#   $3 - name of associative-array output for SHA256 values
acfs_load_checksums_strict() {
    local file="$1"
    local urls_var="$2"
    local checksums_var="$3"
    local LC_ALL=C
    local line=""
    local line_number=0
    local state="timestamp_header"
    local current_tool=""
    local previous_tool=""
    local url=""
    local url_path=""
    local checksum=""
    local tool=""
    local expected_count=0
    local timestamp_header_pattern='^# checksums\.yaml - Auto-generated [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(Z|[+-][0-9]{2}:[0-9]{2})$'
    local file_size=""
    local tr_bin=""
    local cmp_bin=""
    local tail_bin=""
    local last_byte=""
    local nul_stripped=""
    # Callers commonly name their result arrays parsed_urls/parsed_checksums.
    # Bash namerefs resolve dynamically: staging under those same names would
    # shadow the caller and erase the result during the transactional commit.
    local -A _acfs_strict_staged_urls=()
    local -A _acfs_strict_staged_checksums=()
    local -n output_urls="$urls_var"
    local -n output_checksums="$checksums_var"

    if [[ ! -f "$file" || -L "$file" || ! -r "$file" ]]; then
        acfs_strict_checksums_error "$file" 0 "expected a readable regular non-symlink file"
        return 1
    fi
    file_size="$(acfs_security_file_size "$file" 2>/dev/null || true)"
    if [[ ! "$file_size" =~ ^[0-9]+$ ]] || (( file_size > ACFS_CHECKSUMS_YAML_MAX_BYTES )); then
        acfs_strict_checksums_error "$file" 0 "file exceeds the checksum-policy size limit"
        return 1
    fi

    # Bash variables cannot represent NUL bytes, so detect them before the
    # line parser rather than letting `read` silently erase security-relevant
    # input.  The parser may only consume the exact bytes it validates.
    tr_bin="$(acfs_security_required_binary_path tr)" || return $?
    cmp_bin="$(acfs_security_required_binary_path cmp)" || return $?
    nul_stripped="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-checksums-no-nul.XXXXXX" 2>/dev/null || true)"
    if [[ -z "$nul_stripped" ]] \
        || ! LC_ALL=C "$tr_bin" -d '\000' < "$file" > "$nul_stripped" \
        || ! "$cmp_bin" -s "$file" "$nul_stripped"; then
        [[ -n "$nul_stripped" ]] && _acfs_remove_temp_files "$nul_stripped"
        acfs_strict_checksums_error "$file" 0 "NUL bytes or an unreadable byte stream are forbidden"
        return 1
    fi
    _acfs_remove_temp_files "$nul_stripped"
    tail_bin="$(acfs_security_required_binary_path tail)" || return $?
    if ! last_byte="$("$tail_bin" -c 1 < "$file" 2>/dev/null)" || [[ -n "$last_byte" ]]; then
        acfs_strict_checksums_error "$file" 0 "file must end with exactly the generated newline boundary"
        return 1
    fi

    # shellcheck disable=SC2094
    while IFS= read -r line || [[ -n "$line" ]]; do
        line_number=$((line_number + 1))
        if [[ "$line" =~ [[:cntrl:]] ]]; then
            acfs_strict_checksums_error "$file" "$line_number" "control characters are forbidden"
            return 1
        fi

        case "$state" in
            timestamp_header)
                if [[ ! "$line" =~ $timestamp_header_pattern ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "expected the generated timestamp header"
                    return 1
                fi
                state="command_header"
                ;;
            command_header)
                if [[ "$line" != '# Run: ./scripts/lib/security.sh --update-checksums' ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "expected the canonical regeneration command"
                    return 1
                fi
                state="header_separator"
                ;;
            header_separator)
                if [[ -n "$line" ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "expected one empty line after the header"
                    return 1
                fi
                state="root"
                ;;
            root)
                if [[ "$line" != "installers:" ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "expected the sole top-level installers mapping"
                    return 1
                fi
                state="tool"
                ;;
            tool)
                if [[ ! "$line" =~ ^'  '([a-z][a-z0-9_]*):$ ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "expected a two-space-indented lowercase installer key"
                    return 1
                fi
                current_tool="${BASH_REMATCH[1]}"
                if [[ -n "$previous_tool" && ! "$current_tool" > "$previous_tool" ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "installer keys must be unique and byte-sorted"
                    return 1
                fi
                previous_tool="$current_tool"
                state="url"
                ;;
            url)
                if [[ "$line" != '    url: "'*'"' ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "expected an exactly quoted url field"
                    return 1
                fi
                url="${line#'    url: "'}"
                url="${url%\"}"
                if [[ "$url" != https://* ]] \
                    || [[ "$url" == *[[:space:]]* ]] \
                    || [[ "$url" == *\"* ]] \
                    || [[ "$url" == *\\* ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "installer URLs must be unambiguous HTTPS scalars"
                    return 1
                fi
                # Curl normalizes raw dot segments before fetching. A literal
                # trusted-owner prefix must never classify a different path.
                # Fragments and queries are not path components; exclude them
                # before removing the HTTPS authority, in that order.
                url_path="${url%%#*}"
                url_path="${url_path%%\?*}"
                url_path="${url_path#https://}"
                if [[ "$url_path" == */* ]]; then
                    url_path="/${url_path#*/}"
                else
                    url_path=""
                fi
                case "$url_path/" in
                    */./*|*/../*)
                        acfs_strict_checksums_error "$file" "$line_number" "installer URL paths must not contain dot segments"
                        return 1
                        ;;
                esac
                # Trusted-owner paths use a literal canonical spelling. This
                # deliberately excludes percent escapes without asserting how
                # every upstream server interprets encoded path components.
                if [[ "$url" == https://raw.githubusercontent.com/Dicklesworthstone/* \
                    && "$url_path" == *%* ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "trusted-owner installer URL paths must not contain percent escapes"
                    return 1
                fi
                _acfs_strict_staged_urls["$current_tool"]="$url"
                state="sha256"
                ;;
            sha256)
                if [[ "$line" != '    sha256: "'*'"' ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "expected an exactly quoted sha256 field"
                    return 1
                fi
                checksum="${line#'    sha256: "'}"
                checksum="${checksum%\"}"
                if [[ ! "$checksum" =~ ^[0-9a-f]{64}$ ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "sha256 must be exactly 64 lowercase hexadecimal characters"
                    return 1
                fi
                _acfs_strict_staged_checksums["$current_tool"]="$checksum"
                state="separator_or_eof"
                ;;
            separator_or_eof)
                if [[ -n "$line" ]]; then
                    acfs_strict_checksums_error "$file" "$line_number" "expected one empty line between installer entries"
                    return 1
                fi
                state="tool"
                ;;
            *)
                acfs_strict_checksums_error "$file" "$line_number" "internal parser state is invalid"
                return 1
                ;;
        esac
    done < "$file"

    if [[ "$state" != "separator_or_eof" ]]; then
        acfs_strict_checksums_error "$file" 0 "file is truncated, empty, or has a trailing separator"
        return 1
    fi

    expected_count="${#ACFS_SECURITY_REQUIRED_INSTALLERS[@]}"
    if (( ${#_acfs_strict_staged_urls[@]} != expected_count || ${#_acfs_strict_staged_checksums[@]} != expected_count )); then
        acfs_strict_checksums_error "$file" 0 "installer set does not exactly match the required security-policy set"
        return 1
    fi
    for tool in "${ACFS_SECURITY_REQUIRED_INSTALLERS[@]}"; do
        if [[ -z "${_acfs_strict_staged_urls[$tool]:-}" || -z "${_acfs_strict_staged_checksums[$tool]:-}" ]]; then
            acfs_strict_checksums_error "$file" 0 "required installer is missing: $tool"
            return 1
        fi
    done

    # Transactional commit: malformed input never partially replaces caller
    # state that may already contain a previously trusted policy.
    output_urls=()
    output_checksums=()
    for tool in "${!_acfs_strict_staged_urls[@]}"; do
        output_urls["$tool"]="${_acfs_strict_staged_urls[$tool]}"
        output_checksums["$tool"]="${_acfs_strict_staged_checksums[$tool]}"
    done
    return 0
}

# Load checksums from YAML file (simple parser)
# shellcheck disable=SC2120  # $1 is optional with default
load_checksums() {
    local file="${1:-$CHECKSUMS_FILE}"
    local current_tool=""
    local in_installers=false
    local installers_indent=0
    local tool_indent=""
    local tool=""
    local -A parsed_checksums=()
    local -A parsed_installers=()
    # Use ACFS colors if available, preserving empty-string NO_COLOR behavior.
    local warn_color="${ACFS_YELLOW-\033[0;33m}"
    local nc_color="${ACFS_NC-\033[0m}"

    if [[ ! -r "$file" ]]; then
        printf "${warn_color}Warning:${nc_color} Checksums file not found: %s\n" "$file" >&2
        return 1
    fi

    # Lightweight YAML parsing for our specific format:
    #
    # installers:
    #   tool_name:
    #     url: "https://..."
    #     sha256: "0123...abcd"
    #
    # Rules:
    # - Only read entries under the top-level "installers:" mapping.
    # - Tool keys are detected as a mapping key with an empty value (e.g. "  bun:").
    # - Accept SHA256 values with or without quotes, and allow uppercase hex.
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"

        # Skip comments and empty lines
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ -z "${line//[[:space:]]/}" ]] && continue

        local indent="${line%%[^ ]*}"
        local indent_len="${#indent}"

        if [[ "$in_installers" == "false" ]]; then
            if [[ "$line" =~ ^[[:space:]]*installers:[[:space:]]*$ ]]; then
                in_installers=true
                installers_indent="$indent_len"
                tool_indent=""
                current_tool=""
            fi
            continue
        fi

        # Stop parsing when leaving the installers section.
        if (( indent_len <= installers_indent )); then
            in_installers=false
            tool_indent=""
            current_tool=""
            continue
        fi

        # Match tool name (a mapping key line like "  bun:")
        if [[ "$line" =~ ^[[:space:]]*([[:alnum:]_-]+):[[:space:]]*$ ]]; then
            if [[ -z "$tool_indent" ]]; then
                tool_indent="$indent_len"
            fi

            if (( indent_len == tool_indent )); then
                current_tool="${BASH_REMATCH[1]}"
                continue
            fi
        fi

        # Match url value for the current tool — override KNOWN_INSTALLERS so
        # stale URLs baked into an older security.sh are corrected when
        # checksums.yaml is refreshed from GitHub. Accept quoted or unquoted
        # YAML scalars, matching install.sh's bootstrap parser.
        if [[ -n "$current_tool" ]] && [[ "$line" =~ ^[[:space:]]*url:[[:space:]]*(.*)$ ]]; then
            local url_value="${BASH_REMATCH[1]}"
            url_value="${url_value%%#*}"
            url_value="${url_value%"${url_value##*[![:space:]]}"}"
            url_value="${url_value#"${url_value%%[![:space:]]*}"}"
            url_value="${url_value%\"}"
            url_value="${url_value#\"}"
            url_value="${url_value%\'}"
            url_value="${url_value#\'}"

            if [[ "$url_value" =~ ^https://[^[:space:]]+$ ]]; then
                parsed_installers["$current_tool"]="$url_value"
            fi
        fi

        # Match sha256 value for the current tool.
        if [[ -n "$current_tool" ]] && [[ "$line" =~ ^[[:space:]]*sha256:[[:space:]]*(.*)$ ]]; then
            local checksum_value="${BASH_REMATCH[1]}"
            checksum_value="${checksum_value%%#*}"
            checksum_value="${checksum_value%"${checksum_value##*[![:space:]]}"}"
            checksum_value="${checksum_value#"${checksum_value%%[![:space:]]*}"}"
            checksum_value="${checksum_value%\"}"
            checksum_value="${checksum_value#\"}"
            checksum_value="${checksum_value%\'}"
            checksum_value="${checksum_value#\'}"

            if [[ "$checksum_value" =~ ^[0-9A-Fa-f]{64}$ ]]; then
                parsed_checksums["$current_tool"]="${checksum_value,,}"
            fi
        fi
    done < "$file"

    if [[ ${#parsed_checksums[@]} -eq 0 ]]; then
        printf "${warn_color}Warning:${nc_color} No valid installer checksums found in: %s\n" "$file" >&2
        return 1
    fi

    # Commit parsed data only after validating that the new file has usable
    # checksum entries, so a malformed refresh cannot erase previous state.
    LOADED_CHECKSUMS=()
    for tool in "${!parsed_checksums[@]}"; do
        LOADED_CHECKSUMS["$tool"]="${parsed_checksums[$tool]}"
        if [[ -n "${parsed_installers[$tool]:-}" ]]; then
            KNOWN_INSTALLERS["$tool"]="${parsed_installers[$tool]}"
        fi
    done

    return 0
}

# Get checksum for a tool
get_checksum() {
    local tool="$1"
    echo "${LOADED_CHECKSUMS[$tool]:-}"
}

# Associative array to store loaded checksums
declare -gA LOADED_CHECKSUMS=()
declare -g ACFS_CHECKSUMS_REMOTE_REFRESHED=false

acfs_checksums_file_looks_valid() {
    local file="$1"
    local line=""
    local current_tool=""
    local in_installers=false
    local installers_indent=0
    local tool_indent=""
    local tool=""
    local -A parsed_checksums=()
    local -A parsed_installers=()

    [[ -r "$file" ]] || return 1

    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"

        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ -z "${line//[[:space:]]/}" ]] && continue

        local indent="${line%%[^ ]*}"
        local indent_len="${#indent}"

        if [[ "$in_installers" == "false" ]]; then
            if [[ "$line" =~ ^[[:space:]]*installers:[[:space:]]*$ ]]; then
                in_installers=true
                installers_indent="$indent_len"
                tool_indent=""
                current_tool=""
            fi
            continue
        fi

        if (( indent_len <= installers_indent )); then
            in_installers=false
            tool_indent=""
            current_tool=""
            continue
        fi

        if [[ "$line" =~ ^[[:space:]]*([[:alnum:]_-]+):[[:space:]]*$ ]]; then
            if [[ -z "$tool_indent" ]]; then
                tool_indent="$indent_len"
            fi

            if (( indent_len == tool_indent )); then
                current_tool="${BASH_REMATCH[1]}"
                continue
            fi
        fi

        [[ -n "$current_tool" ]] || continue

        if [[ "$line" =~ ^[[:space:]]*url:[[:space:]]*(.*)$ ]]; then
            local url_value="${BASH_REMATCH[1]}"
            url_value="${url_value%%#*}"
            url_value="${url_value%"${url_value##*[![:space:]]}"}"
            url_value="${url_value#"${url_value%%[![:space:]]*}"}"
            url_value="${url_value%\"}"
            url_value="${url_value#\"}"
            url_value="${url_value%\'}"
            url_value="${url_value#\'}"

            if [[ "$url_value" =~ ^https://[^[:space:]]+$ ]]; then
                parsed_installers["$current_tool"]="$url_value"
            fi
            continue
        fi

        if [[ "$line" =~ ^[[:space:]]*sha256:[[:space:]]*(.*)$ ]]; then
            local checksum_value="${BASH_REMATCH[1]}"
            checksum_value="${checksum_value%%#*}"
            checksum_value="${checksum_value%"${checksum_value##*[![:space:]]}"}"
            checksum_value="${checksum_value#"${checksum_value%%[![:space:]]*}"}"
            checksum_value="${checksum_value%\"}"
            checksum_value="${checksum_value#\"}"
            checksum_value="${checksum_value%\'}"
            checksum_value="${checksum_value#\'}"

            if [[ "$checksum_value" =~ ^[0-9A-Fa-f]{64}$ ]]; then
                parsed_checksums["$current_tool"]="${checksum_value,,}"
            fi
        fi
    done < "$file"

    for tool in "${ACFS_SECURITY_REQUIRED_INSTALLERS[@]}"; do
        if [[ -z "${parsed_installers[$tool]:-}" ]] || [[ -z "${parsed_checksums[$tool]:-}" ]]; then
            return 1
        fi
    done

    return 0
}

acfs_fetch_fresh_checksums_to_file() {
    local dest="$1"
    local cache_buster=""
    local api_url="https://api.github.com/repos/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/contents/checksums.yaml?ref=${ACFS_CHECKSUMS_REF}"
    cache_buster="$(acfs_security_date +%s 2>/dev/null || printf '0')"
    local raw_url="https://raw.githubusercontent.com/${ACFS_REPO_OWNER}/${ACFS_REPO_NAME}/${ACFS_CHECKSUMS_REF}/checksums.yaml?cb=${cache_buster}"

    : > "$dest" 2>/dev/null || {
        log_detail "Unable to initialize temporary checksums file: $dest"
        return 1
    }

    if acfs_curl \
        -H "Accept: application/vnd.github.raw" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        "$api_url" \
        -o "$dest" 2>/dev/null; then
        if acfs_checksums_file_looks_valid "$dest"; then
            return 0
        fi
        log_detail "GitHub API returned unexpected checksums.yaml content"
    else
        log_detail "GitHub API fetch for checksums.yaml failed"
    fi

    if acfs_download_to_file "$raw_url" "$dest" "checksums.yaml"; then
        if acfs_checksums_file_looks_valid "$dest"; then
            return 0
        fi
        log_detail "Raw checksums.yaml fetch returned unexpected content"
    else
        log_detail "Raw checksums.yaml fetch failed"
    fi

    return 1
}

acfs_refresh_loaded_checksums_from_remote() {
    if [[ "$ACFS_CHECKSUMS_REMOTE_REFRESHED" == "true" ]]; then
        return 0
    fi

    local refreshed_file=""
    refreshed_file="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-checksums-refresh.XXXXXX" 2>/dev/null)" || refreshed_file=""
    if [[ -z "$refreshed_file" ]]; then
        log_detail "Unable to create temp file for refreshed checksums"
        return 1
    fi

    if ! acfs_fetch_fresh_checksums_to_file "$refreshed_file"; then
        _acfs_remove_temp_files "$refreshed_file"
        return 1
    fi

    if ! load_checksums "$refreshed_file"; then
        _acfs_remove_temp_files "$refreshed_file"
        return 1
    fi

    ACFS_CHECKSUMS_REMOTE_REFRESHED=true
    _acfs_remove_temp_files "$refreshed_file"
    return 0
}

# ============================================================
# Checksum Mismatch Batching
# Related: agentic_coding_flywheel_setup-4jr
# ============================================================

# Array to collect checksum mismatches during verification phase
# Format: "tool|url|expected|actual"
declare -g -a CHECKSUM_MISMATCHES=()

# Record a checksum mismatch for later batched handling
#
# Arguments:
#   $1 - Tool name
#   $2 - URL
#   $3 - Expected checksum
#   $4 - Actual checksum
#
record_checksum_mismatch() {
    local tool="$1"
    local url="$2"
    local expected="$3"
    local actual="$4"

    CHECKSUM_MISMATCHES+=("$tool|$url|$expected|$actual")
}

# Clear all recorded mismatches
clear_checksum_mismatches() {
    CHECKSUM_MISMATCHES=()
}

# Get count of recorded mismatches
count_checksum_mismatches() {
    echo "${#CHECKSUM_MISMATCHES[@]}"
}

# Check if any mismatches were recorded
has_checksum_mismatches() {
    [[ ${#CHECKSUM_MISMATCHES[@]} -gt 0 ]]
}

# Handle all checksum mismatches with batched prompts
#
# Instead of prompting for each mismatch, this function:
#   1. Collects all mismatches first (via record_checksum_mismatch)
#   2. Presents ONE decision prompt with S/A options (fail closed)
#   3. Handles non-interactive mode based on tool classification
#
# Environment:
#   ACFS_INTERACTIVE - "true" for interactive, "false" for non-interactive
#   ACFS_STRICT_MODE - "true" treats all mismatches as critical
#
# Returns:
#   0 - User chose to skip mismatched tools (or no mismatches)
#   1 - User chose to abort (or critical tool mismatch in non-interactive)
#
handle_all_checksum_mismatches() {
    if ! has_checksum_mismatches; then
        return 0  # No mismatches, all good
    fi

    local mismatch_count
    mismatch_count="$(count_checksum_mismatches)"

    if [[ "${ACFS_STRICT_MODE:-false}" == "true" ]]; then
        echo "" >&2
        printf "${RED}Security Error:${NC} Checksum mismatches detected (strict mode). Aborting.\n" >&2
        echo "" >&2
        for entry in "${CHECKSUM_MISMATCHES[@]}"; do
            IFS="|" read -r tool url expected actual <<< "$entry"
            printf "  ${RED}[mismatch]${NC} %s\n" "$tool" >&2
            printf "      Expected: %.16s...\n" "$expected" >&2
            printf "      Actual:   %.16s...\n" "$actual" >&2
            printf "      URL: %s\n" "$url" >&2
            echo "" >&2
        done
        return 1
    fi

    # Source tools.sh for CRITICAL vs RECOMMENDED classification
    local tools_lib="${SECURITY_SCRIPT_DIR}/tools.sh"
    if [[ -r "$tools_lib" ]]; then
        # shellcheck source=tools.sh
        source "$tools_lib"
    fi

    # Non-interactive mode handling
    if ! _acfs_is_interactive; then
        _handle_mismatches_noninteractive
        return $?
    fi

    # Interactive mode: display mismatches and prompt
    echo "" >&2
    printf "${YELLOW}============================================================${NC}\n" >&2
    printf "${YELLOW}  Checksum Mismatches Detected: %s installer(s)${NC}\n" "$mismatch_count" >&2
    printf "${YELLOW}============================================================${NC}\n" >&2
    echo "" >&2
    echo "The following installers have changed since checksums.yaml was generated:" >&2
    echo "" >&2

    local has_critical=false
    local critical_tools=()
    local recommended_tools=()

    for entry in "${CHECKSUM_MISMATCHES[@]}"; do
        IFS="|" read -r tool url expected actual <<< "$entry"

        local classification="recommended"
        if declare -f is_critical_tool &>/dev/null && is_critical_tool "$tool"; then
            classification="critical"
            has_critical=true
            critical_tools+=("$tool")
        else
            recommended_tools+=("$tool")
        fi

        local classification_label
        if [[ "$classification" == "critical" ]]; then
            classification_label="${RED}[CRITICAL]${NC}"
        else
            classification_label="${YELLOW}[optional]${NC}"
        fi

        echo -e "  $classification_label $tool:" >&2
        printf "      Expected: %.16s...\n" "$expected" >&2
        printf "      Actual:   %.16s...\n" "$actual" >&2
        printf "      URL: %s\n" "$url" >&2
        echo "" >&2
    done

    echo "This usually means upstream scripts were updated (normal)." >&2
    echo "In rare cases, it could indicate a security issue." >&2
    echo "" >&2

    if [[ "$has_critical" == "true" ]]; then
        printf "${RED}ABORTING: %s CRITICAL tool(s) have checksum mismatches.${NC}\n" "${#critical_tools[@]}" >&2
        printf "ACFS will not run unverified CRITICAL installers.\n" >&2
        printf "Fix: update ACFS/checksums.yaml (or pin ACFS_REF to a known-good version) and re-run.\n" >&2
        return 1
    fi

    echo "Options:" >&2
    echo "  [S] Skip mismatched tools, install everything else" >&2
    echo "  [A] Abort installation" >&2
    echo "" >&2

    local choice
    if [[ -t 0 ]]; then
        read -r -p "Choice [s/A]: " choice < /dev/tty
    elif [[ -r /dev/tty ]]; then
        read -r -p "Choice [s/A]: " choice < /dev/tty
    else
        choice=""
    fi

    case "${choice,,}" in
        s|skip)
            # Add all mismatched tools to SKIPPED_TOOLS
            for entry in "${CHECKSUM_MISMATCHES[@]}"; do
                IFS="|" read -r tool url _ _ <<< "$entry"
                if declare -f record_skipped_tool &>/dev/null; then
                    record_skipped_tool "$tool" "Checksum mismatch (user chose to skip)" "$url"
                else
                    SKIPPED_TOOLS+=("$tool")
                fi
            done
            clear_checksum_mismatches
            return 0
            ;;
        a|abort|"")
            printf "${RED}Installation aborted by user.${NC}\n" >&2
            return 1
            ;;
        *)
            printf "Invalid choice. Aborting for safety.\n" >&2
            return 1
            ;;
    esac
}

# Internal: Handle mismatches in non-interactive mode
#
# Rules:
#   - CRITICAL tool mismatch → abort
#   - RECOMMENDED tool mismatch → auto-skip with warning
#
_handle_mismatches_noninteractive() {
    local has_critical=false
    local critical_names=()

    echo "" >&2
    printf "${YELLOW}Checksum mismatches detected (non-interactive mode):${NC}\n" >&2
    echo "" >&2

    for entry in "${CHECKSUM_MISMATCHES[@]}"; do
        IFS="|" read -r tool url expected actual <<< "$entry"

        local is_crit=false
        if [[ "${ACFS_STRICT_MODE:-false}" == "true" ]]; then
            is_crit=true
        elif declare -f is_critical_tool &>/dev/null && is_critical_tool "$tool"; then
            is_crit=true
        fi

        if [[ "$is_crit" == "true" ]]; then
            printf "  ${RED}[CRITICAL]${NC} %s - checksum mismatch\n" "$tool" >&2
            has_critical=true
            critical_names+=("$tool")
        else
            printf "  ${YELLOW}[skipping]${NC} %s - checksum mismatch\n" "$tool" >&2
            if declare -f record_skipped_tool &>/dev/null; then
                record_skipped_tool "$tool" "Checksum mismatch (auto-skipped in non-interactive mode)" "$url"
            else
                SKIPPED_TOOLS+=("$tool")
            fi
        fi
    done

    echo "" >&2

    if [[ "$has_critical" == "true" ]]; then
        printf "${RED}ABORTING: Critical tools have checksum mismatches: %s${NC}\n" "${critical_names[*]}" >&2
        printf "Cannot proceed safely without verified critical installers.\n" >&2
        return 1
    fi

    printf "${GREEN}Proceeding with installation (non-critical mismatches skipped).${NC}\n" >&2
    clear_checksum_mismatches
    return 0
}

# ============================================================
# Per-Tool Checksum Mismatch Handler
# Related: agentic_coding_flywheel_setup-anq
# ============================================================

# Handle a single checksum mismatch with skip/abort options
#
# This function provides immediate per-tool handling when not using
# batch mode (handle_all_checksum_mismatches).
#
# Arguments:
#   $1 - Tool name
#   $2 - Expected checksum
#   $3 - Actual checksum
#   $4 - URL
#
# Environment:
#   ACFS_INTERACTIVE - "true" for interactive, "false" for non-interactive
#   ACFS_BATCH_CHECKSUMS - "true" to record for batch handling instead
#
# Returns:
#   0 - Skip this tool, continue installation
#   1 - Abort installation
#
handle_checksum_mismatch() {
    local tool="$1"
    local expected="$2"
    local actual="$3"
    local url="$4"

    if [[ "${ACFS_STRICT_MODE:-false}" == "true" ]]; then
        printf "${RED}Security Error:${NC} Checksum mismatch for %s (strict mode)\n" "$tool" >&2
        printf "  Expected: %s\n" "$expected" >&2
        printf "  Actual:   %s\n" "$actual" >&2
        printf "  URL: %s\n" "$url" >&2
        return 1
    fi

    # If batch mode is enabled, record and skip (fail closed)
    if [[ "${ACFS_BATCH_CHECKSUMS:-false}" == "true" ]]; then
        record_checksum_mismatch "$tool" "$url" "$expected" "$actual"
        return 0
    fi

    # Source tools.sh for classification if not already loaded
    local tools_lib="${SECURITY_SCRIPT_DIR}/tools.sh"
    if ! declare -f is_critical_tool &>/dev/null && [[ -r "$tools_lib" ]]; then
        # shellcheck source=tools.sh
        source "$tools_lib"
    fi

    local is_critical=false
    if declare -f is_critical_tool &>/dev/null && is_critical_tool "$tool"; then
        is_critical=true
    fi

    # Non-interactive mode
    if ! _acfs_is_interactive; then
        if [[ "$is_critical" == "true" ]]; then
            echo -e "${RED}CRITICAL tool $tool has checksum mismatch - aborting${NC}" >&2
            return 1  # Abort
        else
            echo -e "${YELLOW}Skipping $tool (checksum mismatch, non-interactive)${NC}" >&2
            if declare -f record_skipped_tool &>/dev/null; then
                record_skipped_tool "$tool" "Checksum mismatch (auto-skipped)" "$url"
            else
                SKIPPED_TOOLS+=("$tool")
            fi
            return 0  # Skip
        fi
    fi

    # Interactive mode: show details and prompt
    echo "" >&2
    printf "${YELLOW}━━━ Checksum Mismatch: %s ━━━${NC}\n" "$tool" >&2
    echo "" >&2

    local classification_label
    if [[ "$is_critical" == "true" ]]; then
        classification_label="${RED}[CRITICAL]${NC}"
    else
        classification_label="${YELLOW}[optional]${NC}"
    fi

    printf "  Tool: %b %s\n" "$classification_label" "$tool" >&2
    printf "  Expected: %.16s...\n" "$expected" >&2
    printf "  Actual:   %.16s...\n" "$actual" >&2
    printf "  URL: %s\n" "$url" >&2
    echo "" >&2
    echo "This usually means the upstream script was updated." >&2
    echo "" >&2

    if [[ "$is_critical" == "true" ]]; then
        printf "${RED}ABORTING:${NC} %s is CRITICAL and its installer checksum changed.\n" "$tool" >&2
        printf "Update ACFS/checksums.yaml and re-run to proceed safely.\n" >&2
        return 1
    fi

    echo "Options:" >&2
    echo "  [S] Skip this tool" >&2
    echo "  [A] Abort installation" >&2
    echo "" >&2

    local choice
    if [[ -t 0 ]]; then
        read -r -p "Choice [s/A]: " choice < /dev/tty
    elif [[ -r /dev/tty ]]; then
        read -r -p "Choice [s/A]: " choice < /dev/tty
    else
        choice=""
    fi

    case "${choice,,}" in
        s|skip)
            if declare -f record_skipped_tool &>/dev/null; then
                record_skipped_tool "$tool" "Checksum mismatch (user chose to skip)" "$url"
            else
                SKIPPED_TOOLS+=("$tool")
            fi
            return 0  # Skip
            ;;
        a|abort|"")
            echo -e "${RED}Installation aborted by user.${NC}" >&2
            return 1  # Abort
            ;;
        *)
            echo "Invalid choice. Aborting for safety." >&2
            return 1  # Abort
            ;;
    esac
}

# Check installer and record mismatch if found
#
# Arguments:
#   $1 - Tool name
#   $2 - URL (optional, uses KNOWN_INSTALLERS if not provided)
#   $3 - Expected checksum (optional, uses LOADED_CHECKSUMS if not provided)
#
# Returns:
#   0 - Checksum matches
#   1 - Checksum mismatch (recorded for later batched handling)
#   2 - Fetch error
#
check_installer_checksum() {
    local tool="$1"
    local url="${2:-${KNOWN_INSTALLERS[$tool]:-}}"
    local expected="${3:-${LOADED_CHECKSUMS[$tool]:-}}"

    if [[ -z "$url" ]]; then
        echo "Warning: No URL for tool $tool" >&2
        return 2
    fi

    if [[ -z "$expected" ]]; then
        echo "Warning: No expected checksum for $tool" >&2
        return 2
    fi

    local actual
    actual=$(fetch_checksum "$url" 2>/dev/null) || {
        echo "Warning: Failed to fetch $tool from $url" >&2
        return 2
    }

    if [[ "$actual" != "$expected" ]]; then
        record_checksum_mismatch "$tool" "$url" "$expected" "$actual"
        return 1
    fi

    return 0
}

# ============================================================
# Verification Report
# ============================================================

# Verify all known installers and report
verify_all_installers() {
    local all_pass=true
    local verified=0
    local failed=0

    echo ""
    printf "${CYAN}Verifying Installer Integrity${NC}\n"
    echo "============================================================"
    echo ""

    for name in "${!KNOWN_INSTALLERS[@]}"; do
        local url="${KNOWN_INSTALLERS[$name]}"
        local expected="${LOADED_CHECKSUMS[$name]:-}"

        printf "  %-20s " "$name"

        if [[ -z "$expected" ]]; then
            echo -e "${RED}[fail]${NC} no checksum recorded"
            ((failed += 1))
            all_pass=false
            continue
        fi

        local actual
        actual=$(fetch_checksum "$url" 2>/dev/null) || {
            echo -e "${RED}[fail]${NC} fetch error"
            ((failed += 1))
            all_pass=false
            continue
        }

        if [[ "$actual" == "$expected" ]]; then
            echo -e "${GREEN}[ok]${NC}"
            ((verified += 1))
        else
            echo -e "${RED}[fail]${NC} checksum changed"
            ((failed += 1))
            all_pass=false
        fi
    done

    echo ""
    echo "------------------------------------------------------------"
    echo -e "Verified: $verified, Failed: $failed"

    if [[ "$all_pass" == "true" ]]; then
        echo -e "${GREEN}All installer checksums verified.${NC}"
        return 0
    else
        echo -e "${YELLOW}Some checksums failed or changed.${NC}"
        echo "This may indicate:"
        echo "  - Upstream scripts were updated (normal)"
        echo "  - Potential security issue (rare)"
        echo ""
        echo "To update checksums after review:"
        echo "  ./scripts/lib/security.sh --update-checksums > /tmp/acfs-checksums.candidate.yaml"
        echo "  diff -u checksums.yaml /tmp/acfs-checksums.candidate.yaml   # review, then copy over"
        return 1
    fi
}

# Verify the exact strict policy supplied by the caller and output a versioned
# JSON evidence object.  The caller is responsible for snapshotting/binding the
# checksums policy before invoking this networked phase.
#
# Arguments:
#   $1 - SHA256 of the exact checksums.yaml snapshot
#   $2 - name of associative array containing installer URLs
#   $3 - name of associative array containing expected SHA256 values
verify_all_installers_json() {
    local checksums_digest="$1"
    local urls_var="$2"
    local checksums_var="$3"
    local -n verification_urls="$urls_var"
    local -n verification_checksums="$checksums_var"
    local timestamp=""
    local -a matches=()
    local -a mismatches=()
    local -a errors=()
    local -a skipped=()
    local -a installer_names=()
    local total=0
    local name=""
    local evidence_root="" mkdir_bin=""

    [[ "$checksums_digest" =~ ^[0-9a-f]{64}$ ]] || {
        log_error "Cannot emit checksum evidence without a bound checksums.yaml digest"
        return 1
    }
    timestamp="$(acfs_security_date -u +"%Y-%m-%dT%H:%M:%SZ")" || return 1

    # Keep first observations, not a later re-fetch. This is a private sidecar
    # to the existing strict report, so neither its schema nor the external
    # authorization tuple changes. The monitor supplies a fresh private TMPDIR.
    if [[ "${ACFS_SECURITY_RETAIN_TEMP_FILES:-false}" == "true" ]]; then
        evidence_root="$(acfs_security_mktemp -d "${TMPDIR:-/tmp}/acfs-observations.XXXXXX")" || return 1
        mkdir_bin="$(acfs_security_required_binary_path mkdir)" || return 1
        printf 'Retaining checksum observation evidence: %s\n' "$evidence_root" >&2
    fi

    _json_escape() {
        local s="$1"
        s="${s//\\/\\\\}"
        s="${s//\"/\\\"}"
        s="${s//$'\n'/\\n}"
        s="${s//$'\r'/\\r}"
        s="${s//$'\t'/\\t}"
        # shellcheck disable=SC1003
        s="$(printf '%s' "$s" | tr '\000-\037' ' ')"
        printf '%s' "$s"
    }

    installer_names=("${!verification_urls[@]}")
    if (( ${#installer_names[@]} > 0 )); then
        mapfile -t installer_names < <(printf '%s\n' "${installer_names[@]}" | acfs_security_sort_lines)
    fi

    for name in "${installer_names[@]}"; do
        local url="${verification_urls[$name]:-}"
        local expected="${verification_checksums[$name]:-}"
        local actual=""
        local fetch_error=""
        local tmp_err=""
        local evidence_dir="" body_digest="" wire_digest="" headers_digest="" observation_status="error"
        total=$((total + 1))

        if [[ -z "$url" || -z "$expected" ]]; then
            skipped+=("{\"name\":\"$(_json_escape "$name")\",\"url\":\"$(_json_escape "$url")\",\"reason\":\"policy entry is incomplete\"}")
            continue
        fi

        if [[ -n "$evidence_root" ]]; then
            # Strict policy names are path components, never paths.
            [[ "$name" =~ ^[a-z][a-z0-9_]*$ ]] || return 1
            evidence_dir="$evidence_root/$name"
            "$mkdir_bin" -m 700 -- "$evidence_dir" || return 1
            tmp_err="$(acfs_security_mktemp "$evidence_dir/fetch-stderr.XXXXXX")" || return 1
        else
            tmp_err="$(acfs_security_mktemp 2>/dev/null || true)"
        fi
        if [[ -n "$tmp_err" ]]; then
            if actual="$(fetch_checksum "$url" "$evidence_dir" 2>"$tmp_err")"; then
                :
            else
                fetch_error="$(acfs_security_cat_file "$tmp_err" 2>/dev/null || true)"
                [[ -n "$fetch_error" ]] || fetch_error="unknown error fetching checksum"
            fi
            _acfs_remove_temp_files "$tmp_err"
        elif ! actual="$(fetch_checksum "$url" 2>/dev/null)"; then
            fetch_error="unknown error fetching checksum (private stderr capture unavailable)"
        fi

        # Bound error evidence so a hostile upstream cannot inflate the JSON
        # artifact without limit through diagnostics.
        fetch_error="${fetch_error:0:2048}"
        if [[ -n "$evidence_dir" ]]; then
            body_digest="$(calculate_file_sha256 "$evidence_dir/body" 2>/dev/null || true)"
            wire_digest="$(calculate_file_sha256 "$evidence_dir/body.wire" 2>/dev/null || true)"
            headers_digest="$(calculate_file_sha256 "$evidence_dir/body.headers" 2>/dev/null || true)"
            if [[ -z "$fetch_error" && "$actual" =~ ^[0-9a-f]{64}$ ]]; then
                observation_status="observed"
            fi
            ( umask 077; set -o noclobber
              printf '{"schema":"acfs.installer-download-evidence.v1","name":"%s","url":"%s","expected":"%s","actual":"%s","status":"%s","bodySha256":"%s","wireSha256":"%s","headersSha256":"%s"}\n' \
                "$(_json_escape "$name")" "$(_json_escape "$url")" "$expected" \
                "$(_json_escape "$actual")" "$observation_status" "$body_digest" "$wire_digest" "$headers_digest" \
                > "$evidence_dir/metadata.json"
            ) || return 1
        fi
        if [[ -n "$fetch_error" ]]; then
            errors+=("{\"name\":\"$(_json_escape "$name")\",\"url\":\"$(_json_escape "$url")\",\"error\":\"$(_json_escape "$fetch_error")\"}")
        elif [[ ! "$actual" =~ ^[0-9a-f]{64}$ ]]; then
            errors+=("{\"name\":\"$(_json_escape "$name")\",\"url\":\"$(_json_escape "$url")\",\"error\":\"upstream fetch did not produce a lowercase SHA256 digest\"}")
        elif [[ "$actual" == "$expected" ]]; then
            matches+=("{\"name\":\"$(_json_escape "$name")\",\"url\":\"$(_json_escape "$url")\",\"checksum\":\"$expected\"}")
        else
            mismatches+=("{\"name\":\"$(_json_escape "$name")\",\"url\":\"$(_json_escape "$url")\",\"expected\":\"$expected\",\"actual\":\"$actual\"}")
        fi
    done

    printf '{"schema":"acfs.installer-checksum-verification.v1","schemaVersion":1,"timestamp":"%s","checksumsYamlSha256":"%s","total":%d,"matches":[' \
        "$timestamp" "$checksums_digest" "$total"
    local first=true
    local item=""
    for item in "${matches[@]}"; do
        if [[ "$first" == "true" ]]; then first=false; else printf ','; fi
        printf '%s' "$item"
    done
    printf '],"mismatches":['
    first=true
    for item in "${mismatches[@]}"; do
        if [[ "$first" == "true" ]]; then first=false; else printf ','; fi
        printf '%s' "$item"
    done
    printf '],"errors":['
    first=true
    for item in "${errors[@]}"; do
        if [[ "$first" == "true" ]]; then first=false; else printf ','; fi
        printf '%s' "$item"
    done
    printf '],"skipped":['
    first=true
    for item in "${skipped[@]}"; do
        if [[ "$first" == "true" ]]; then first=false; else printf ','; fi
        printf '%s' "$item"
    done
    printf ']}\n'

    if (( ${#mismatches[@]} > 0 || ${#errors[@]} > 0 || ${#skipped[@]} > 0 )); then
        return 1
    fi
    return 0
}

# Validate report structure and bind every partition entry back to the exact
# strict checksums policy.  Associative outputs are committed transactionally.
acfs_validate_installer_checksum_report() {
    local report_file="$1"
    local urls_var="$2"
    local checksums_var="$3"
    local checksums_digest="$4"
    local matches_var="$5"
    local mismatch_expected_var="$6"
    local mismatch_actual_var="$7"
    local errors_var="$8"
    local skipped_var="$9"
    local -n policy_urls="$urls_var"
    local -n policy_checksums="$checksums_var"
    local -n output_matches="$matches_var"
    local -n output_mismatch_expected="$mismatch_expected_var"
    local -n output_mismatch_actual="$mismatch_actual_var"
    local -n output_errors="$errors_var"
    local -n output_skipped="$skipped_var"
    local -A parsed_matches=()
    local -A parsed_mismatch_expected=()
    local -A parsed_mismatch_actual=()
    local -A parsed_errors=()
    local -A parsed_skipped=()
    local -A seen=()
    local jq_bin=""
    local cmp_bin=""
    local canonical_report=""
    local report_digest=""
    local report_total=""
    local name=""
    local url=""
    local checksum=""
    local expected=""
    local actual=""
    local tool=""

    [[ "$checksums_digest" =~ ^[0-9a-f]{64}$ ]] || return 1
    if [[ ! -f "$report_file" || -L "$report_file" || ! -r "$report_file" ]]; then
        log_error "Checksum verification report must be a readable regular non-symlink file"
        return 1
    fi
    jq_bin="$(acfs_security_required_binary_path jq)" || return $?
    cmp_bin="$(acfs_security_required_binary_path cmp)" || return $?

    # Require jq's compact, single-document encoding.  In addition to making
    # evidence reproducible, byte equality with a re-serialization rejects all
    # duplicate-key forms (including empty-container/full-container collisions
    # that a leaf-only stream cannot distinguish).
    canonical_report="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-checksum-report-canonical.XXXXXX" 2>/dev/null || true)"
    if [[ -z "$canonical_report" ]] \
        || ! "$jq_bin" -c . "$report_file" > "$canonical_report" 2>/dev/null \
        || ! "$cmp_bin" -s "$report_file" "$canonical_report"; then
        [[ -n "$canonical_report" ]] && _acfs_remove_temp_files "$canonical_report"
        log_error "Checksum verification report is not canonical single-document JSON"
        return 1
    fi
    _acfs_remove_temp_files "$canonical_report"

    # jq normally applies last-key-wins semantics.  Streaming first preserves
    # repeated leaf paths so duplicate JSON keys cannot hide evidence.
    if ! "$jq_bin" --stream -s -e '
        map(select(length == 2) | (.[0] | @json)) as $paths
        | ($paths | length) == ($paths | unique | length)
    ' "$report_file" >/dev/null 2>&1; then
        log_error "Checksum verification report is invalid JSON or contains duplicate keys"
        return 1
    fi

    if ! "$jq_bin" -e '
        def exact_keys($wanted): type == "object" and keys == $wanted;
        def good_name: type == "string" and test("^[a-z][a-z0-9_]*$");
        def good_url: type == "string" and test("^https://[^[:space:]]+$");
        def good_hash: type == "string" and test("^[0-9a-f]{64}$");
        exact_keys(["checksumsYamlSha256", "errors", "matches", "mismatches", "schema", "schemaVersion", "skipped", "timestamp", "total"])
        and .schema == "acfs.installer-checksum-verification.v1"
        and .schemaVersion == 1
        and (.timestamp | type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$"))
        and (.checksumsYamlSha256 | good_hash)
        and (.total | type == "number" and floor == . and . >= 0)
        and (.matches | type == "array")
        and (.mismatches | type == "array")
        and (.errors | type == "array")
        and (.skipped | type == "array")
        and all(.matches[]; exact_keys(["checksum", "name", "url"]) and (.name | good_name) and (.url | good_url) and (.checksum | good_hash))
        and all(.mismatches[]; exact_keys(["actual", "expected", "name", "url"]) and (.name | good_name) and (.url | good_url) and (.expected | good_hash) and (.actual | good_hash))
        and all(.errors[]; exact_keys(["error", "name", "url"]) and (.name | good_name) and (.url | good_url) and (.error | type == "string" and length > 0))
        and all(.skipped[]; exact_keys(["name", "reason", "url"]) and (.name | good_name) and (.url | good_url) and (.reason | type == "string" and length > 0))
        and .total == ((.matches | length) + (.mismatches | length) + (.errors | length) + (.skipped | length))
        and (([.matches, .mismatches, .errors, .skipped] | add | map(.name)) as $names
            | ($names | length) == ($names | unique | length))
    ' "$report_file" >/dev/null 2>&1; then
        log_error "Checksum verification report does not match schema v1"
        return 1
    fi

    report_digest="$("$jq_bin" -r '.checksumsYamlSha256' "$report_file")" || return 1
    report_total="$("$jq_bin" -r '.total' "$report_file")" || return 1
    if [[ "$report_digest" != "$checksums_digest" ]] \
        || [[ ! "$report_total" =~ ^[0-9]+$ ]] \
        || (( report_total != ${#policy_checksums[@]} )); then
        log_error "Checksum verification report is not bound to the current checksums policy"
        return 1
    fi

    while IFS=$'\t' read -r name url checksum; do
        [[ -n "$name" ]] || continue
        if [[ -n "${seen[$name]:-}" ]] \
            || [[ "${policy_urls[$name]:-}" != "$url" ]] \
            || [[ "${policy_checksums[$name]:-}" != "$checksum" ]]; then
            log_error "Checksum verification match is not bound to policy entry: $name"
            return 1
        fi
        seen["$name"]="match"
        parsed_matches["$name"]="$checksum"
    done < <("$jq_bin" -r '.matches[] | [.name, .url, .checksum] | @tsv' "$report_file")

    while IFS=$'\t' read -r name url expected actual; do
        [[ -n "$name" ]] || continue
        if [[ -n "${seen[$name]:-}" ]] \
            || [[ "${policy_urls[$name]:-}" != "$url" ]] \
            || [[ "${policy_checksums[$name]:-}" != "$expected" ]]; then
            log_error "Checksum verification mismatch is not bound to policy entry: $name"
            return 1
        fi
        seen["$name"]="mismatch"
        parsed_mismatch_expected["$name"]="$expected"
        parsed_mismatch_actual["$name"]="$actual"
    done < <("$jq_bin" -r '.mismatches[] | [.name, .url, .expected, .actual] | @tsv' "$report_file")

    while IFS=$'\t' read -r name url; do
        [[ -n "$name" ]] || continue
        if [[ -n "${seen[$name]:-}" ]] || [[ "${policy_urls[$name]:-}" != "$url" ]]; then
            log_error "Checksum verification error is not bound to policy entry: $name"
            return 1
        fi
        seen["$name"]="error"
        parsed_errors["$name"]="error"
    done < <("$jq_bin" -r '.errors[] | [.name, .url] | @tsv' "$report_file")

    while IFS=$'\t' read -r name url; do
        [[ -n "$name" ]] || continue
        if [[ -n "${seen[$name]:-}" ]] || [[ "${policy_urls[$name]:-}" != "$url" ]]; then
            log_error "Checksum verification skip is not bound to policy entry: $name"
            return 1
        fi
        seen["$name"]="skipped"
        parsed_skipped["$name"]="skipped"
    done < <("$jq_bin" -r '.skipped[] | [.name, .url] | @tsv' "$report_file")

    for tool in "${!policy_checksums[@]}"; do
        if [[ -z "${seen[$tool]:-}" ]]; then
            log_error "Checksum verification report omits policy entry: $tool"
            return 1
        fi
    done

    output_matches=()
    output_mismatch_expected=()
    output_mismatch_actual=()
    output_errors=()
    output_skipped=()
    for tool in "${!parsed_matches[@]}"; do output_matches["$tool"]="${parsed_matches[$tool]}"; done
    for tool in "${!parsed_mismatch_expected[@]}"; do
        output_mismatch_expected["$tool"]="${parsed_mismatch_expected[$tool]}"
        output_mismatch_actual["$tool"]="${parsed_mismatch_actual[$tool]}"
    done
    for tool in "${!parsed_errors[@]}"; do output_errors["$tool"]="${parsed_errors[$tool]}"; done
    for tool in "${!parsed_skipped[@]}"; do output_skipped["$tool"]="${parsed_skipped[$tool]}"; done
    return 0
}

# Run the networked verifier against a byte-stable strict policy, validate its
# own evidence, then emit JSON only after the source policy passes a final
# identity/hash fence.
acfs_verify_all_installers_json_from_file() {
    local checksums_file="$1"
    local checksums_snapshot=""
    local checksums_fd=""
    local checksums_digest=""
    local report_file=""
    local verify_status=0
    local -A strict_urls=()
    local -A strict_checksums=()
    local -A report_matches=()
    local -A report_mismatch_expected=()
    local -A report_mismatch_actual=()
    local -A report_errors=()
    local -A report_skipped=()

    if ! acfs_security_open_bound_snapshot \
        "$checksums_file" "$ACFS_CHECKSUMS_YAML_MAX_BYTES" \
        "${TMPDIR:-/tmp}/acfs-checksums-policy.XXXXXX" "checksums policy" \
        checksums_snapshot checksums_fd checksums_digest; then
        return 1
    fi
    if ! acfs_load_checksums_strict "$checksums_snapshot" strict_urls strict_checksums; then
        acfs_security_release_bound_snapshot "$checksums_snapshot" "$checksums_fd"
        return 1
    fi

    report_file="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-checksum-report.XXXXXX" 2>/dev/null || true)"
    if [[ -z "$report_file" ]]; then
        log_error "Unable to create a private checksum verification report"
        acfs_security_release_bound_snapshot "$checksums_snapshot" "$checksums_fd"
        return 1
    fi
    if verify_all_installers_json "$checksums_digest" strict_urls strict_checksums > "$report_file"; then
        verify_status=0
    else
        verify_status=$?
    fi

    if ! acfs_validate_installer_checksum_report \
        "$report_file" strict_urls strict_checksums "$checksums_digest" \
        report_matches report_mismatch_expected report_mismatch_actual report_errors report_skipped; then
        _acfs_remove_temp_files "$report_file"
        acfs_security_release_bound_snapshot "$checksums_snapshot" "$checksums_fd"
        return 1
    fi
    if ! acfs_security_bound_snapshot_is_current \
        "$checksums_file" "$checksums_fd" "$checksums_digest" \
        "$ACFS_CHECKSUMS_YAML_MAX_BYTES" "checksums policy"; then
        _acfs_remove_temp_files "$report_file"
        acfs_security_release_bound_snapshot "$checksums_snapshot" "$checksums_fd"
        return 1
    fi

    acfs_security_cat_file "$report_file" || verify_status=1
    _acfs_remove_temp_files "$report_file"
    acfs_security_release_bound_snapshot "$checksums_snapshot" "$checksums_fd"
    return "$verify_status"
}

# Deferral is never inferred from candidate bytes: each withheld tool must be
# a unique mismatch in the already validated, complete report.
acfs_collect_checksum_deferrals() {
    local -n observed_mismatches="$1"
    local -n deferred_mismatches="$2"
    local tool=""
    shift 2
    deferred_mismatches=()
    for tool in "$@"; do
        if [[ ! "$tool" =~ ^[A-Za-z0-9_.-]+$ || -z "${observed_mismatches[$tool]+present}" \
            || -n "${deferred_mismatches[$tool]+present}" ]]; then
            log_error "Invalid, duplicate or unobserved deferred mismatch: $tool"
            return 1
        fi
        deferred_mismatches["$tool"]=1
    done
}

# Validate, without network access, that a reviewed candidate changes exactly
# the selected mismatch set observed in a bound verification report. Omitting
# optional trailing deferred names retains the strict full-set contract. On success stdout
# is the exact private snapshot of CANDIDATE, suitable for an atomic install.
acfs_validate_checksum_candidate() {
    local current_file="${1:-}"
    local candidate_file="${2:-}"
    local report_file="${3:-}"
    local current_snapshot="" current_fd="" current_digest=""
    local candidate_snapshot="" candidate_fd="" candidate_digest=""
    local report_snapshot="" report_fd="" report_digest=""
    local tool=""
    local -A current_urls=() current_checksums=()
    local -A candidate_urls=() candidate_checksums=()
    local -A report_matches=()
    local -A report_mismatch_expected=()
    local -A report_mismatch_actual=()
    local -A report_errors=()
    local -A report_skipped=()
    local -A deferred=()
    local -a deferred_names=()

    if (( $# < 3 )); then
        log_error "Checksum candidate validation requires three paths"
        return 1
    fi
    shift 3
    deferred_names=("$@")

    if [[ -e "$current_file" && -e "$candidate_file" && "$current_file" -ef "$candidate_file" ]] \
        || [[ -e "$current_file" && -e "$report_file" && "$current_file" -ef "$report_file" ]] \
        || [[ -e "$candidate_file" && -e "$report_file" && "$candidate_file" -ef "$report_file" ]]; then
        log_error "Current policy, candidate, and report must be distinct files (hard-link aliases are forbidden)"
        return 1
    fi

    if ! acfs_security_open_bound_snapshot \
        "$current_file" "$ACFS_CHECKSUMS_YAML_MAX_BYTES" \
        "${TMPDIR:-/tmp}/acfs-checksums-current.XXXXXX" "current checksums policy" \
        current_snapshot current_fd current_digest; then
        return 1
    fi
    if ! acfs_security_open_bound_snapshot \
        "$candidate_file" "$ACFS_CHECKSUMS_YAML_MAX_BYTES" \
        "${TMPDIR:-/tmp}/acfs-checksums-candidate.XXXXXX" "checksum candidate" \
        candidate_snapshot candidate_fd candidate_digest; then
        acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
        return 1
    fi
    if ! acfs_security_open_bound_snapshot \
        "$report_file" "$ACFS_CHECKSUM_REPORT_MAX_BYTES" \
        "${TMPDIR:-/tmp}/acfs-checksum-evidence.XXXXXX" "checksum verification report" \
        report_snapshot report_fd report_digest; then
        acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
        acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
        return 1
    fi

    if ! acfs_load_checksums_strict "$current_snapshot" current_urls current_checksums \
        || ! acfs_load_checksums_strict "$candidate_snapshot" candidate_urls candidate_checksums \
        || ! acfs_validate_installer_checksum_report \
            "$report_snapshot" current_urls current_checksums "$current_digest" \
            report_matches report_mismatch_expected report_mismatch_actual report_errors report_skipped; then
        acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
        acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
        acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
        return 1
    fi

    if (( ${#report_errors[@]} > 0 || ${#report_skipped[@]} > 0 )); then
        log_error "Checksum candidate cannot be authorized from a report containing errors or skipped installers"
        acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
        acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
        acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
        return 1
    fi

    if ! acfs_collect_checksum_deferrals report_mismatch_actual deferred "${deferred_names[@]}"; then
        acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
        acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
        acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
        return 1
    fi

    for tool in "${!current_checksums[@]}"; do
        if [[ "${candidate_urls[$tool]:-}" != "${current_urls[$tool]}" ]]; then
            log_error "Checksum candidate changes installer URL or set: $tool"
            acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
            acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
            acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
            return 1
        fi

        if [[ -n "${report_matches[$tool]+present}" ]]; then
            if [[ "${candidate_checksums[$tool]:-}" != "${current_checksums[$tool]}" ]]; then
                log_error "Checksum candidate changes a report-matched installer: $tool"
                acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
                acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
                acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
                return 1
            fi
        elif [[ -n "${report_mismatch_actual[$tool]+present}" ]]; then
            # Unselected mismatches remain pinned; they are not reclassified as
            # matches and the original report remains the authorization evidence.
            if [[ -n "${deferred[$tool]+present}" ]]; then
                if [[ "${report_mismatch_expected[$tool]}" == "${current_checksums[$tool]}" ]] \
                    && [[ "${candidate_checksums[$tool]}" == "${current_checksums[$tool]}" ]]; then
                    continue
                fi
                log_error "Checksum candidate changes a deferred mismatch: $tool"
                acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
                acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
                acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
                return 1
            fi
            if [[ "${report_mismatch_expected[$tool]}" != "${current_checksums[$tool]}" ]] \
                || [[ "${candidate_checksums[$tool]:-}" != "${report_mismatch_actual[$tool]}" ]] \
                || [[ "${candidate_checksums[$tool]}" == "${current_checksums[$tool]}" ]]; then
                log_error "Checksum candidate does not exactly apply the observed mismatch: $tool"
                acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
                acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
                acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
                return 1
            fi
        else
            log_error "Checksum report has no decisive match/mismatch observation for: $tool"
            acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
            acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
            acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
            return 1
        fi
    done

    if ! acfs_security_bound_snapshot_is_current \
            "$current_file" "$current_fd" "$current_digest" "$ACFS_CHECKSUMS_YAML_MAX_BYTES" "current checksums policy" \
        || ! acfs_security_bound_snapshot_is_current \
            "$candidate_file" "$candidate_fd" "$candidate_digest" "$ACFS_CHECKSUMS_YAML_MAX_BYTES" "checksum candidate" \
        || ! acfs_security_bound_snapshot_is_current \
            "$report_file" "$report_fd" "$report_digest" "$ACFS_CHECKSUM_REPORT_MAX_BYTES" "checksum verification report"; then
        acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
        acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
        acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
        return 1
    fi

    acfs_security_cat_file "$candidate_snapshot" || {
        acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
        acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
        acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
        return 1
    }
    acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd"
    acfs_security_release_bound_snapshot "$candidate_snapshot" "$candidate_fd"
    acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd"
    return 0
}

# Construct a candidate from the first bound report, without another download.
# Use retained descriptors and the same validator as publication; neither an
# incomplete report nor a later change to a source file can authorize output.
acfs_build_checksum_candidate() (
    local current_file="${1:-}" report_file="${2:-}"
    local current_snapshot="" current_fd="" current_digest=""
    local report_snapshot="" report_fd="" report_digest="" candidate="" validated=""
    local tool="" checksum="" wrote_entry=false
    local -A build_urls=() build_checksums=() build_matches=() build_mismatch_expected=() build_mismatch_actual=()
    local -A build_errors=() build_skipped=() deferred=()
    local -a names=() deferred_names=()
    if (( $# < 2 )); then
        log_error "Checksum candidate construction requires policy and report"
        return 1
    fi
    shift 2
    deferred_names=("$@")
    trap 'acfs_security_release_bound_snapshot "$report_snapshot" "$report_fd";
          acfs_security_release_bound_snapshot "$current_snapshot" "$current_fd";
          if [[ -n "$candidate" ]]; then _acfs_remove_temp_files "$candidate"; fi;
          if [[ -n "$validated" ]]; then _acfs_remove_temp_files "$validated"; fi' EXIT
    if [[ -e "$current_file" && -e "$report_file" && "$current_file" -ef "$report_file" ]]; then
        log_error "Current policy and report must be distinct files"
        return 1
    fi
    acfs_security_open_bound_snapshot "$current_file" "$ACFS_CHECKSUMS_YAML_MAX_BYTES" \
        "${TMPDIR:-/tmp}/acfs-build-current.XXXXXX" "current checksums policy" \
        current_snapshot current_fd current_digest || return 1
    acfs_security_open_bound_snapshot "$report_file" "$ACFS_CHECKSUM_REPORT_MAX_BYTES" \
        "${TMPDIR:-/tmp}/acfs-build-report.XXXXXX" "checksum verification report" \
        report_snapshot report_fd report_digest || return 1
    acfs_load_checksums_strict "$current_snapshot" build_urls build_checksums || return 1
    acfs_validate_installer_checksum_report "$report_snapshot" build_urls build_checksums "$current_digest" \
        build_matches build_mismatch_expected build_mismatch_actual build_errors build_skipped || return 1
    if (( ${#build_errors[@]} > 0 || ${#build_skipped[@]} > 0 )); then
        log_error "Checksum candidate cannot be built from errors or skipped installers"
        return 1
    fi
    acfs_collect_checksum_deferrals build_mismatch_actual deferred "${deferred_names[@]}" || return 1
    candidate="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-build-candidate.XXXXXX")" || return 1
    for tool in "${!build_checksums[@]}"; do names+=("$tool"); done
    mapfile -t names < <(printf '%s\n' "${names[@]}" | acfs_security_sort_lines)
    {
        printf '# checksums.yaml - Auto-generated %s\n' "$(acfs_security_date -Iseconds)"
        printf '# Run: ./scripts/lib/security.sh --update-checksums\n\ninstallers:\n'
        for tool in "${names[@]}"; do
            checksum="${build_checksums[$tool]}"
            if [[ -n "${build_mismatch_actual[$tool]+present}" && -z "${deferred[$tool]+present}" ]]; then
                checksum="${build_mismatch_actual[$tool]}"
            fi
            if [[ "$wrote_entry" == "true" ]]; then printf '\n'; fi
            printf '  %s:\n    url: "%s"\n    sha256: "%s"\n' "$tool" "${build_urls[$tool]}" "$checksum"
            wrote_entry=true
        done
    } > "$candidate" || return 1
    acfs_security_bound_snapshot_is_current "$current_file" "$current_fd" "$current_digest" \
        "$ACFS_CHECKSUMS_YAML_MAX_BYTES" "current checksums policy" || return 1
    acfs_security_bound_snapshot_is_current "$report_file" "$report_fd" "$report_digest" \
        "$ACFS_CHECKSUM_REPORT_MAX_BYTES" "checksum verification report" || return 1
    validated="$(acfs_security_mktemp "${TMPDIR:-/tmp}/acfs-build-validated.XXXXXX")" || return 1
    acfs_validate_checksum_candidate "$current_file" "$candidate" "$report_file" \
        "${deferred_names[@]}" > "$validated" || return 1
    # Check the original handles again after validation, before emitting bytes.
    acfs_security_bound_snapshot_is_current "$current_file" "$current_fd" "$current_digest" \
        "$ACFS_CHECKSUMS_YAML_MAX_BYTES" "current checksums policy" || return 1
    acfs_security_bound_snapshot_is_current "$report_file" "$report_fd" "$report_digest" \
        "$ACFS_CHECKSUM_REPORT_MAX_BYTES" "checksum verification report" || return 1
    acfs_security_cat_file "$validated"
)

# Describe an explicit subset of external first observations for human review.
# This is an offline, read-only operation: it neither grants authorization nor
# changes pins. The v2 digest binds only the selected exact tuples, while the
# review also records the complete policy/report bindings used to validate them.
acfs_review_checksum_subset() (
    local current_file="${1:-}" report_file="${2:-}"
    local review_current_snapshot="" review_current_fd="" review_current_digest=""
    local review_report_snapshot="" review_report_fd="" review_report_digest=""
    local jq_bin="" tool="" selected_json="" selected_csv=""
    local authorization_input="" authorization_digest="" authorization_line="" review_json=""
    local -A review_urls=() review_checksums=() review_matches=()
    local -A review_mismatch_expected=() review_mismatch_actual=() review_errors=() review_skipped=()
    local -A selected_tools=()

    if (( $# < 3 )); then
        log_error "Checksum subset review requires policy, report, and at least one external mismatch"
        return 1
    fi
    shift 2
    trap 'acfs_security_release_bound_snapshot "$review_report_snapshot" "$review_report_fd";
          acfs_security_release_bound_snapshot "$review_current_snapshot" "$review_current_fd"' EXIT
    if [[ -e "$current_file" && -e "$report_file" && "$current_file" -ef "$report_file" ]]; then
        log_error "Current policy and report must be distinct files"
        return 1
    fi
    acfs_security_open_bound_snapshot "$current_file" "$ACFS_CHECKSUMS_YAML_MAX_BYTES" \
        "${TMPDIR:-/tmp}/acfs-review-current.XXXXXX" "current checksums policy" \
        review_current_snapshot review_current_fd review_current_digest || return 1
    acfs_security_open_bound_snapshot "$report_file" "$ACFS_CHECKSUM_REPORT_MAX_BYTES" \
        "${TMPDIR:-/tmp}/acfs-review-report.XXXXXX" "checksum verification report" \
        review_report_snapshot review_report_fd review_report_digest || return 1
    acfs_load_checksums_strict "$review_current_snapshot" review_urls review_checksums || return 1
    acfs_validate_installer_checksum_report "$review_report_snapshot" review_urls review_checksums "$review_current_digest" \
        review_matches review_mismatch_expected review_mismatch_actual review_errors review_skipped || return 1
    if (( ${#review_errors[@]} > 0 || ${#review_skipped[@]} > 0 )); then
        log_error "Checksum subset cannot be reviewed from errors or skipped installers"
        return 1
    fi
    for tool in "${!review_mismatch_actual[@]}"; do
        if [[ "${review_mismatch_actual[$tool]}" == "${review_mismatch_expected[$tool]}" ]]; then
            log_error "Checksum report labels a matching observation as a mismatch: $tool"
            return 1
        fi
    done
    for tool in "$@"; do
        if [[ ! "$tool" =~ ^[a-z][a-z0-9_]*$ ]] || [[ -n "${selected_tools[$tool]+present}" ]]; then
            log_error "Checksum subset contains an invalid or duplicate name: $tool"
            return 1
        fi
        if [[ -z "${review_mismatch_actual[$tool]+present}" ]]; then
            log_error "Checksum subset must select an observed mismatch: $tool"
            return 1
        fi
        case "${review_urls[$tool]}" in
            https://raw.githubusercontent.com/Dicklesworthstone/*)
                log_error "Checksum subset may select only external-owner installers: $tool"
                return 1
                ;;
        esac
        selected_tools["$tool"]=1
    done

    jq_bin="$(acfs_security_required_binary_path jq)" || return $?
    selected_json="$(printf '%s\n' "$@" | "$jq_bin" -Rsc 'split("\n")[:-1] | sort')" || return 1
    authorization_input="$("$jq_bin" -cS --argjson selected "$selected_json" '
        {schema:"acfs.external-checksum-authorization.v2", scope:"subset",
         observations:(.mismatches
           | map(select(.name as $name | $selected | index($name)) | {actual,expected,name,url})
           | sort_by(.name))}
    ' "$review_report_snapshot")" || return 1
    authorization_digest="$(printf '%s\n' "$authorization_input" | calculate_sha256)" || return 1
    [[ "$authorization_digest" =~ ^[0-9a-f]{64}$ ]] || return 1
    selected_csv="$(printf '%s\n' "$selected_json" | "$jq_bin" -r 'join(",")')" || return 1
    authorization_line="authorize-subset:$authorization_digest:$selected_csv"
    # Names and the digest are ASCII; include the terminating LF in the same
    # byte limit enforced on the monitor's owner-only authorization file.
    if (( ${#authorization_line} + 1 > 4096 )); then
        log_error "Checksum subset authorization line exceeds the 4096-byte limit"
        return 1
    fi
    review_json="$("$jq_bin" -cS --argjson selected "$selected_json" \
        --argjson authorization "$authorization_input" --arg digest "$authorization_digest" \
        --arg authorization_line "$authorization_line" \
        --arg policy "$review_current_digest" --arg report "$review_report_digest" '
        {schema:"acfs.external-checksum-review.v1", scope:"subset", selected:$selected,
         deferred_external:(.mismatches
           | map(select(.url | startswith("https://raw.githubusercontent.com/Dicklesworthstone/") | not)
                 | select(.name as $name | $selected | index($name) | not) | .name) | sort),
         observations:$authorization.observations, authorization_digest:$digest,
         authorization_line:$authorization_line,
         checksums_yaml_sha256:$policy, verification_report_sha256:$report}
    ' "$review_report_snapshot")" || return 1

    # Nothing reaches stdout before both original handles pass the final fence.
    acfs_security_bound_snapshot_is_current "$current_file" "$review_current_fd" "$review_current_digest" \
        "$ACFS_CHECKSUMS_YAML_MAX_BYTES" "current checksums policy" || return 1
    acfs_security_bound_snapshot_is_current "$report_file" "$review_report_fd" "$review_report_digest" \
        "$ACFS_CHECKSUM_REPORT_MAX_BYTES" "checksum verification report" || return 1
    printf '%s\n' "$review_json"
)


# Validate policy/report snapshots with the canonical Bash parsers. This helper
# receives only private snapshots made by the evidence reader, never installer
# contents or shell fragments from the evidence bundle.
_acfs_validate_checksum_evidence_policy_report() (
    local policy_file="$1" report_file="$2" policy_digest="$3" tool=""
    local -A evidence_urls=() evidence_checksums=() evidence_matches=()
    local -A evidence_expected=() evidence_actual=() evidence_errors=() evidence_skipped=()
    acfs_load_checksums_strict "$policy_file" evidence_urls evidence_checksums || return 1
    acfs_validate_installer_checksum_report "$report_file" evidence_urls evidence_checksums "$policy_digest" \
        evidence_matches evidence_expected evidence_actual evidence_errors evidence_skipped || return 1
    if (( ${#evidence_errors[@]} > 0 || ${#evidence_skipped[@]} > 0 )); then
        log_error "Checksum evidence requires a complete observation without errors or skipped installers"
        return 1
    fi
    for tool in "${!evidence_actual[@]}"; do
        if [[ "${evidence_actual[$tool]}" == "${evidence_expected[$tool]}" ]]; then
            log_error "Checksum evidence labels a matching observation as a mismatch"
            return 1
        fi
    done
)

# Offline evidence review has a different trust boundary from a live download:
# the caller must supply the report/index hashes recorded independently by the
# monitor. Python's descriptor-relative, nonblocking opens avoid stat/open FIFO
# races; the existing strict Bash parsers still own policy/report semantics.
# Keep this reader independent of the publication monitor and its state writes.
_acfs_checksum_evidence() {
    local evidence_python="" evidence_bash="" evidence_jq=""
    evidence_python="$(acfs_security_required_binary_path python3)" || return $?
    evidence_bash="$(acfs_security_required_binary_path bash)" || return $?
    evidence_jq="$(acfs_security_required_binary_path jq)" || return $?
    "$evidence_python" -I - "$SECURITY_SCRIPT_DIR/security.sh" "$evidence_bash" "$evidence_jq" "$@" <<'ACFS_CHECKSUM_EVIDENCE_PY'
import gzip
import hashlib
import io
import json
import os
import re
import signal
import stat
import subprocess
import sys
import tempfile
import zlib

POLICY_LIMIT = 1048576
REPORT_LIMIT = 4194304
INDEX_LIMIT = 1048576
METADATA_LIMIT = 16384
BODY_LIMIT = 16777216
WIRE_LIMIT = 1048576
HEADERS_LIMIT = 1048576
DIAGNOSTIC_LIMIT = 1048576
FIXED_FILES = ("body", "body.wire", "body.headers", "metadata.json")
METADATA_KEYS = {
    "schema", "name", "url", "expected", "actual", "status",
    "bodySha256", "wireSha256", "headersSha256",
}
INDEX_KEYS = {"schema", "verificationReportSha256", "checksumsYamlSha256", "observations"}
HEX = re.compile(r"[0-9a-f]{64}")
NAME = re.compile(r"[a-z][a-z0-9_]*")
DIAGNOSTIC = re.compile(r"fetch-stderr\.[A-Za-z0-9]{6}")
LIBRARY, BASH, JQ = sys.argv[1:4]
CLEAN_ENV = {
    "PATH": "/usr/bin:/bin:/usr/local/bin", "HOME": "/",
    "LANG": "C", "LC_ALL": "C", "NO_COLOR": "1",
}
os.umask(0o077)


class EvidenceError(Exception):
    pass


def require(condition, message):
    if not condition:
        raise EvidenceError(message)


def absolute_path(value):
    require(bool(value) and "\n" not in value and "\r" not in value
            and ".." not in value.split("/"), "Invalid evidence path")
    return os.path.abspath(value)


def identity(info):
    return info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_gid


def file_identity(info):
    return identity(info) + (info.st_nlink, info.st_size,
                             info.st_mtime_ns, info.st_ctime_ns)


def check_file(info, limit, private):
    require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1,
            "Evidence input must be a single-link regular file")
    require(info.st_size <= limit, "Evidence input exceeds its size limit")
    if private:
        require(info.st_uid == os.geteuid() and stat.S_IMODE(info.st_mode) == 0o600,
                "Retained evidence file must be owned by the reviewer with mode 0600")


def check_private_directory(info):
    require(stat.S_ISDIR(info.st_mode) and info.st_uid == os.geteuid()
            and stat.S_IMODE(info.st_mode) == 0o700,
            "Retained evidence directory must be owned by the reviewer with mode 0700")


def run_local(arguments, data=None, workspace=None, pass_fds=()):
    env = dict(CLEAN_ENV)
    if workspace is not None:
        env["TMPDIR"] = workspace
    process = subprocess.Popen(arguments, stdin=subprocess.PIPE,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                               env=env, start_new_session=True, pass_fds=pass_fds)
    try:
        output, _ = process.communicate(data, timeout=30)
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        process.communicate()
        raise EvidenceError("Offline evidence parser exceeded its deadline") from None
    require(process.returncode == 0, "Offline evidence schema/policy validation failed")
    return output


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, "Evidence JSON contains a duplicate key")
        result[key] = value
    return result


def parse_canonical(data):
    value = json.loads(data, object_pairs_hook=unique_object,
                       parse_constant=lambda _: (_ for _ in ()).throw(
                           EvidenceError("Evidence JSON contains a non-finite number")))
    require(run_local([JQ, "-c", "."], data) == data,
            "Evidence JSON must be one canonical compact document with a final newline")
    require(isinstance(value, dict), "Evidence JSON must be an object")
    return value


def read_fd(fd, limit, destination=None):
    os.lseek(fd, 0, os.SEEK_SET)
    digest = hashlib.sha256()
    size = 0
    chunks = [] if destination is None else None
    while True:
        chunk = os.read(fd, min(65536, limit + 1 - size))
        if not chunk:
            break
        size += len(chunk)
        require(size <= limit, "Evidence input grew past its size limit")
        digest.update(chunk)
        if destination is None:
            chunks.append(chunk)
        else:
            view = memoryview(chunk)
            while view:
                written = os.write(destination, view)
                require(written > 0, "Could not retain an evidence snapshot")
                view = view[written:]
    return digest.hexdigest(), size, b"".join(chunks) if chunks is not None else None


class EvidenceReader:
    """Held originals plus private snapshots, reusable by the export operation."""

    def __init__(self):
        require(all(hasattr(os, flag) for flag in
                    ("O_NOFOLLOW", "O_DIRECTORY", "O_NONBLOCK", "O_CLOEXEC")),
                "Safe evidence review requires descriptor-relative POSIX file access")
        self.directories = {}
        self.sources = []
        self.members = {}
        self.workspace = None
        self.dir_flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
        self.file_flags = os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW | os.O_CLOEXEC

    def directory(self, path, private=False):
        path = absolute_path(path)
        if path not in self.directories:
            parent = None if path == "/" else self.directory(os.path.dirname(path))
            fd = os.open(path if parent is None else os.path.basename(path),
                         self.dir_flags, **({} if parent is None else {"dir_fd": parent["fd"]}))
            info = os.fstat(fd)
            self.directories[path] = {
                "path": path, "fd": fd, "initial": info, "parent": parent,
                "private": False, "entries": None,
            }
        directory = self.directories[path]
        if private:
            check_private_directory(os.fstat(directory["fd"]))
            directory["private"] = True
        return directory

    def watch_directory(self, directory, expected=None):
        names = sorted(os.listdir(directory["fd"]))
        if expected is not None:
            require(names == sorted(expected), "Evidence directory membership does not match the report")
        directory["entries"] = names
        return names

    def take(self, path, relative, limit, private=True):
        path = absolute_path(path)
        parent = self.directory(os.path.dirname(path))
        fd = os.open(os.path.basename(path), self.file_flags, dir_fd=parent["fd"])
        source = {"fd": fd, "parent": parent, "name": os.path.basename(path),
                  "private": private, "limit": limit, "snapshot_fd": None}
        self.sources.append(source)
        before = os.fstat(fd)
        check_file(before, limit, private)
        source["initial"] = before
        if relative is None:
            # Fetch stderr is an unbound diagnostic, not an indexed observation.
            # Hold its descriptor for metadata checks, but never copy or display it.
            return source
        require(relative not in self.members, "Duplicate evidence package member")
        snapshot = os.path.join(self.workspace, relative)
        os.makedirs(os.path.dirname(snapshot), mode=0o700, exist_ok=True)
        snapshot_fd = os.open(snapshot, os.O_RDWR | os.O_CREAT | os.O_EXCL | os.O_CLOEXEC, 0o600)
        source["snapshot_fd"] = snapshot_fd
        source["snapshot"] = snapshot
        digest, size, _ = read_fd(fd, limit, snapshot_fd)
        require(file_identity(os.fstat(fd)) == file_identity(before),
                "Evidence changed while it was being snapshotted")
        source["sha256"] = digest
        source["size"] = size
        source["snapshot_initial"] = os.fstat(snapshot_fd)
        self.members[relative] = source
        return source

    def data(self, member):
        digest, size, data = read_fd(member["snapshot_fd"], member["limit"])
        require(digest == member["sha256"] and size == member["size"],
                "Private evidence snapshot changed")
        return data

    def fence(self):
        # Reopen through retained directory descriptors, then check all ancestors.
        # Replacing a parent cannot redirect a leaf read or escape this final fence.
        for source in self.sources:
            check_file(os.fstat(source["fd"]), source["limit"], source["private"])
            require(file_identity(os.fstat(source["fd"])) == file_identity(source["initial"]),
                    "Evidence source changed after validation")
            reopened = os.open(source["name"], self.file_flags, dir_fd=source["parent"]["fd"])
            try:
                info = os.fstat(reopened)
                check_file(info, source["limit"], source["private"])
                require(file_identity(info) == file_identity(source["initial"]),
                        "Evidence source path changed identity")
                if source["snapshot_fd"] is not None:
                    digest, size, _ = read_fd(reopened, source["limit"])
                    require(digest == source["sha256"] and size == source["size"]
                            and file_identity(os.fstat(reopened)) == file_identity(info),
                            "Evidence source bytes changed after validation")
                    self.data(source)
                    require(file_identity(os.fstat(source["snapshot_fd"]))
                            == file_identity(source["snapshot_initial"]),
                            "Private evidence snapshot changed identity")
            finally:
                os.close(reopened)
        for directory in self.directories.values():
            info = os.fstat(directory["fd"])
            require(identity(info) == identity(directory["initial"]),
                    "Evidence directory changed identity")
            parent = directory["parent"]
            if parent is not None:
                actual = os.stat(os.path.basename(directory["path"]),
                                 dir_fd=parent["fd"], follow_symlinks=False)
                require(identity(actual) == identity(info), "Evidence directory path was replaced")
            if directory["private"]:
                check_private_directory(info)
            if directory["entries"] is not None:
                require(file_identity(info) == file_identity(directory["initial"])
                        and sorted(os.listdir(directory["fd"])) == directory["entries"],
                        "Evidence directory changed during validation")

    def close(self):
        for source in self.sources:
            if source["snapshot_fd"] is not None:
                os.close(source["snapshot_fd"])
            os.close(source["fd"])
        for directory in reversed(list(self.directories.values())):
            os.close(directory["fd"])


def scratch_directory(reader, protected_paths):
    protected = {os.path.dirname(path) for path in protected_paths[:3]}
    protected.add(protected_paths[3])
    configured = os.environ.get("TMPDIR")
    candidates = [configured] if configured else ["/tmp", "/var/tmp"]
    for candidate in candidates:
        candidate = absolute_path(candidate)
        require(not any(parent != "/" and
                        (candidate == parent or candidate.startswith(parent + "/"))
                        for parent in protected),
                "Evidence scratch directory must be outside the input evidence tree")
        directory = reader.directory(candidate)
        info = os.fstat(directory["fd"])
        system_temporary = (candidate in ("/tmp", "/var/tmp") and info.st_uid == 0
                            and stat.S_IMODE(info.st_mode) == 0o1777)
        if not system_temporary:
            check_private_directory(info)
        try:
            workspace = tempfile.TemporaryDirectory(prefix="acfs-evidence-review.", dir=candidate)
        except OSError:
            if configured:
                raise
            continue
        # Do not trust a directory path that was replaced during allocation.
        actual = os.stat(candidate, follow_symlinks=False)
        require(identity(actual) == identity(info), "Evidence scratch directory was replaced")
        return workspace
    raise EvidenceError("No safe evidence scratch directory is available")


def validate_encoding(reader, body, wire, headers, name):
    encoding = b""
    for line in reader.data(headers).split(b"\n"):
        line = line.removesuffix(b"\r")
        if line.startswith(b"HTTP/"):
            encoding = b""
        if line.lower().startswith(b"content-encoding:"):
            encoding = line.split(b":", 1)[1].strip(b" \t").lower()
    if encoding in (b"", b"identity"):
        require(body["sha256"] == wire["sha256"] and body["size"] == wire["size"],
                "Identity response entity does not match its decoded body")
        return "identity"
    require(encoding in (b"gzip", b"x-gzip"), "Unsupported response content encoding")
    try:
        with gzip.GzipFile(fileobj=io.BytesIO(reader.data(wire))) as stream:
            decoded = stream.read(BODY_LIMIT + 1)
    except (OSError, EOFError, zlib.error):
        raise EvidenceError("Retained gzip response is corrupt") from None
    require(len(decoded) <= BODY_LIMIT, "Retained gzip response exceeds the decoded body limit")
    require(len(decoded) == body["size"]
            and hashlib.sha256(decoded).hexdigest() == body["sha256"],
            "Retained gzip response does not decode to the observed body")
    return encoding.decode("ascii")


def collect_evidence(reader, paths, report_anchor, index_anchor):
    policy_path, report_path, index_path, observations_path = paths
    require(HEX.fullmatch(report_anchor) is not None and HEX.fullmatch(index_anchor) is not None,
            "Published report and evidence-index SHA256 anchors are required")
    policy = reader.take(policy_path, "checksums.yaml", POLICY_LIMIT, private=False)
    report = reader.take(report_path, "verification-report.json", REPORT_LIMIT)
    index = reader.take(index_path, "evidence-index.json", INDEX_LIMIT)
    require(report["sha256"] == report_anchor, "Verification report differs from its published SHA256")
    require(index["sha256"] == index_anchor, "Evidence index differs from its published SHA256")
    report_json = parse_canonical(reader.data(report))
    index_json = parse_canonical(reader.data(index))
    strict_program = (
        'set -euo pipefail\n'
        'source "$1"\n'
        '_acfs_validate_checksum_evidence_policy_report "$2" "$3" "$4"\n'
    )
    # Pin the pathname inputs consumed by the Bash parsers to a directory FD.
    # Their scratch files live separately, leaving snapshot membership stable.
    parser_tmp = os.path.join(reader.workspace, "parser-tmp")
    os.mkdir(parser_tmp, 0o700)
    workspace_fd = os.open(reader.workspace, reader.dir_flags)
    try:
        workspace_before = os.fstat(workspace_fd)
        workspace_names = sorted(os.listdir(workspace_fd))
        descriptor_root = "/proc/self/fd/" + str(workspace_fd)
        require(identity(os.stat(descriptor_root)) == identity(workspace_before),
                "Bound evidence parsing requires directory descriptor paths")

        def snapshot_inputs_current():
            for member in (policy, report, index):
                info = os.stat(os.path.basename(member["snapshot"]), dir_fd=workspace_fd,
                               follow_symlinks=False)
                require(file_identity(info) == file_identity(member["snapshot_initial"])
                        and file_identity(os.fstat(member["snapshot_fd"]))
                        == file_identity(member["snapshot_initial"]),
                        "Policy/report snapshot pathname changed during parsing")
                reader.data(member)

        snapshot_inputs_current()
        run_local([BASH, "--noprofile", "--norc", "-c", strict_program, "acfs-evidence-policy",
                   LIBRARY, descriptor_root + "/checksums.yaml",
                   descriptor_root + "/verification-report.json", policy["sha256"]],
                  workspace=descriptor_root + "/parser-tmp", pass_fds=(workspace_fd,))
        snapshot_inputs_current()
        require(file_identity(os.fstat(workspace_fd)) == file_identity(workspace_before)
                and sorted(os.listdir(workspace_fd)) == workspace_names,
                "Snapshot directory changed during policy/report parsing")
    finally:
        os.close(workspace_fd)
    require(set(index_json) == INDEX_KEYS
            and index_json["schema"] == "acfs.installer-download-evidence-index.v1"
            and index_json["verificationReportSha256"] == report_anchor
            and index_json["checksumsYamlSha256"] == policy["sha256"]
            and isinstance(index_json["observations"], list),
            "Evidence index does not match its schema or policy/report bindings")
    rows = [dict(name=row["name"], url=row["url"], expected=row["checksum"], actual=row["checksum"])
            for row in report_json["matches"]] + report_json["mismatches"]
    rows.sort(key=lambda row: row["name"])
    require(len(index_json["observations"]) == len(rows), "Evidence index omits or adds observations")
    expected_names = [row["name"] for row in rows]
    require(all(NAME.fullmatch(name) for name in expected_names)
            and len(set(expected_names)) == len(expected_names),
            "Invalid or duplicate observation name")
    observations = reader.directory(observations_path, private=True)
    reader.watch_directory(observations, expected_names)
    metadata_rows = []
    encodings = {}
    for row, indexed in zip(rows, index_json["observations"]):
        name = row["name"]
        require(isinstance(indexed, dict) and set(indexed) == METADATA_KEYS
                and all(isinstance(value, str) for value in indexed.values())
                and indexed["schema"] == "acfs.installer-download-evidence.v1"
                and indexed["status"] == "observed"
                and all(indexed[key] == row[key] for key in ("name", "url", "expected", "actual"))
                and indexed["bodySha256"] == row["actual"]
                and all(HEX.fullmatch(indexed[key]) for key in
                        ("bodySha256", "wireSha256", "headersSha256")),
                "Evidence index has invalid, unsorted, or unbound observation metadata")
        tool_path = os.path.join(observations_path, name)
        tool_dir = reader.directory(tool_path, private=True)
        names = reader.watch_directory(tool_dir)
        diagnostics = [entry for entry in names if entry not in FIXED_FILES]
        require(set(FIXED_FILES).issubset(names) and len(diagnostics) <= 1
                and all(DIAGNOSTIC.fullmatch(entry) for entry in diagnostics),
                "Unexpected or missing files in an observation directory")
        for entry in diagnostics:
            reader.take(os.path.join(tool_path, entry), None, DIAGNOSTIC_LIMIT)
        prefix = "observations/" + name + "/"
        metadata = reader.take(os.path.join(tool_path, "metadata.json"),
                               prefix + "metadata.json", METADATA_LIMIT)
        metadata_json = parse_canonical(reader.data(metadata))
        require(metadata_json == indexed, "Observation sidecar differs from the anchored index")
        body = reader.take(os.path.join(tool_path, "body"), prefix + "body", BODY_LIMIT)
        wire = reader.take(os.path.join(tool_path, "body.wire"), prefix + "body.wire", WIRE_LIMIT)
        headers = reader.take(os.path.join(tool_path, "body.headers"),
                              prefix + "body.headers", HEADERS_LIMIT)
        require(headers["size"] > 0 and body["sha256"] == indexed["bodySha256"]
                and wire["sha256"] == indexed["wireSha256"]
                and headers["sha256"] == indexed["headersSha256"],
                "Retained observation bytes differ from the anchored index")
        encodings[name] = validate_encoding(reader, body, wire, headers, name)
        metadata_rows.append(metadata_json)
    # Reconstruct exactly what the monitor indexed. Object order is preserved;
    # a reordered metadata sidecar must not silently become equivalent evidence.
    reconstructed = {
        "schema": "acfs.installer-download-evidence-index.v1",
        "verificationReportSha256": report_anchor,
        "checksumsYamlSha256": policy["sha256"],
        "observations": metadata_rows,
    }
    reconstructed_bytes = (json.dumps(reconstructed, ensure_ascii=False,
                                      separators=(",", ":"), allow_nan=False) + "\n").encode("utf-8")
    require(run_local([JQ, "-c", "."], reconstructed_bytes) == reader.data(index),
            "Retained sidecars do not reproduce the exact anchored evidence index")
    return {
        "schema": "acfs.checksum-evidence-review.v1",
        "integrity_verified": True, "trust_decision": "not_assessed", "authorization_granted": False,
        "verification_report_sha256": report_anchor, "download_evidence_index_sha256": index_anchor,
        "checksums_yaml_sha256": policy["sha256"], "total": len(rows),
        "matches": len(report_json["matches"]), "mismatches": len(report_json["mismatches"]),
        "content_encoding_verified": True, "content_encodings": encodings,
        "observations": metadata_rows,
    }


def write_private_member(directory_fd, name, data):
    fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC,
                 0o600, dir_fd=directory_fd)
    try:
        view = memoryview(data)
        while view:
            written = os.write(fd, view)
            require(written > 0, "Could not write private evidence export")
            view = view[written:]
        os.fsync(fd)
    finally:
        os.close(fd)


def export_evidence(reader, paths, report_anchor, index_anchor, summary, destination):
    destination = absolute_path(destination)
    protected = {os.path.dirname(path) for path in paths[:3]}
    protected.add(paths[3])
    require(not any(destination == parent or destination.startswith(parent + "/")
                    for parent in protected),
            "Export destination must be outside the original evidence tree")
    writer = EvidenceReader()
    verifier = EvidenceReader()
    try:
        parent = writer.directory(os.path.dirname(destination), private=True)
        # mkdir is the exclusive reservation: existing files, directories and
        # dangling links all fail without overwriting or adopting anything.
        reader.fence()
        os.mkdir(os.path.basename(destination), 0o700, dir_fd=parent["fd"])
        root = writer.directory(destination, private=True)
        directories = {"": root}
        for relative, member in reader.members.items():
            parts = relative.split("/")
            prefix = ""
            directory = root
            for part in parts[:-1]:
                next_prefix = prefix + "/" + part if prefix else part
                if next_prefix not in directories:
                    os.mkdir(part, 0o700, dir_fd=directory["fd"])
                    directories[next_prefix] = writer.directory(
                        os.path.join(destination, next_prefix), private=True)
                prefix = next_prefix
                directory = directories[prefix]
            # Copy from the held, hashed snapshot, never reopen an original
            # pathname. No unbound diagnostics are included in members.
            write_private_member(directory["fd"], parts[-1], reader.data(member))
        for directory in directories.values():
            os.fsync(directory["fd"])
        writer.fence()
        reader.fence()
        exported_paths = [
            os.path.join(destination, name) for name in
            ("checksums.yaml", "verification-report.json", "evidence-index.json", "observations")
        ]
        with scratch_directory(verifier, exported_paths) as workspace:
            verifier.workspace = workspace
            copied_summary = collect_evidence(verifier, exported_paths, report_anchor, index_anchor)
            require(copied_summary == summary, "Exported evidence differs from the verified source")
            verifier.fence()
            for member in verifier.members.values():
                check_file(os.fstat(member["fd"]), member["limit"], private=True)
            writer.fence()
            reader.fence()
            # This descriptor is informative, never an authority source. Its
            # creation is last; an interrupted export can leave a private
            # incomplete directory but cannot emit a successful result.
            descriptor = {
                "schema": "acfs.checksum-evidence-bundle.v1",
                "verification_report_sha256": report_anchor,
                "download_evidence_index_sha256": index_anchor,
                "checksums_yaml_sha256": summary["checksums_yaml_sha256"],
                "trust_decision": "not_assessed", "authorization_granted": False,
                "limitations": [
                    "Supply report and index digests from the original issue independently.",
                    "Hash continuity does not establish upstream provenance or installer safety.",
                    "Raw headers may contain private cookies and signed redirect URLs.",
                    "Unbound fetch-stderr diagnostics are excluded.",
                ],
            }
            write_private_member(root["fd"], "bundle.json",
                                 (json.dumps(descriptor, separators=(",", ":")) + "\n").encode())
            os.fsync(root["fd"])
            verifier.fence()
            writer.fence()
            reader.fence()
        return {**summary, "exported": True, "export_path": destination}
    finally:
        verifier.close()
        writer.close()


def main():
    operation = sys.argv[4] if len(sys.argv) > 4 else ""
    require((operation == "verify" and len(sys.argv) == 11)
            or (operation == "export" and len(sys.argv) == 12),
            "Evidence review requires POLICY REPORT INDEX OBSERVATIONS REPORT_SHA256 INDEX_SHA256"
            " and an explicit destination for export")
    paths = [absolute_path(value) for value in sys.argv[5:9]]
    report_anchor, index_anchor = sys.argv[9:11]
    require(HEX.fullmatch(report_anchor) is not None and HEX.fullmatch(index_anchor) is not None,
            "Published report and evidence-index SHA256 anchors are required")
    reader = EvidenceReader()
    try:
        reader.directory(paths[3], private=True)
        with scratch_directory(reader, paths) as workspace:
            reader.workspace = workspace
            summary = collect_evidence(reader, paths, report_anchor, index_anchor)
            reader.fence()
            if operation == "export":
                summary = export_evidence(reader, paths, report_anchor, index_anchor, summary, sys.argv[11])
            output = json.dumps(summary, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
    finally:
        reader.close()
    print(output)


try:
    main()
except EvidenceError as error:
    print("Checksum evidence verification failed: " + str(error), file=sys.stderr)
    sys.exit(1)
except (OSError, ValueError, TypeError, KeyError, RecursionError):
    # Never echo raw responses, headers, credentials, or attacker-controlled paths.
    print("Checksum evidence verification failed: invalid or inaccessible bounded evidence", file=sys.stderr)
    sys.exit(1)
ACFS_CHECKSUM_EVIDENCE_PY
}

acfs_verify_checksum_evidence() {
    _acfs_checksum_evidence verify "$@"
}

acfs_export_checksum_evidence() {
    _acfs_checksum_evidence export "$@"
}

# ============================================================
# CLI Interface
# ============================================================

usage() {
    cat << 'EOF'
security.sh - ACFS Installer Security Verification

Usage:
  security.sh [command] [options]

Commands:
  --print                                      Print all upstream URLs
  --update-checksums                           Generate checksums.yaml content
  --verify                                     Verify all installers against saved checksums
  --validate-checksum-candidate CURRENT CANDIDATE REPORT [DEFERRED_TOOL...]
                                               Prove candidate equals the observed mismatch set
                                               (deferred mismatches must keep their current pin)
  --build-checksum-candidate CURRENT REPORT [DEFERRED_TOOL...]
                                               Build candidate from bound observations, offline
  --review-checksum-subset CURRENT REPORT TOOL...
                                               Review selected external mismatches, offline
                                               (emits review data; does not authorize or write pins)
  --verify-checksum-evidence POLICY REPORT INDEX OBSERVATIONS REPORT_SHA256 INDEX_SHA256
                                               Verify retained evidence against published hashes,
                                               offline; does not authorize or execute installers
  --export-checksum-evidence POLICY REPORT INDEX OBSERVATIONS REPORT_SHA256 INDEX_SHA256 DESTINATION
                                               Export exact verified bytes to a new private directory
  --checksum URL                               Calculate SHA256 of a URL
  --help                                       Show this help

Options:
  --json               Output in JSON format (use with --verify)
  --retain-temp-files  Retain metadata downloads, headers and snapshots for this
                       invocation; one bounded fetch attempt per installer.
                       Supported with checksum/update/verify/candidate/review commands.
                       JSON verification additionally retains private per-tool
                       body/raw/header evidence under TMPDIR/acfs-observations.*.

Examples:
  ./security.sh --print
  ./security.sh --update-checksums > /tmp/acfs-checksums.candidate.yaml   # never redirect onto checksums.yaml:
                                                                        # the shell truncates it before this runs,
                                                                        # so any fetch error leaves it empty
  ./security.sh --verify
  ./security.sh --verify --json
  ./security.sh --validate-checksum-candidate checksums.yaml /tmp/candidate.yaml /tmp/verification.json > /tmp/validated.yaml
  ./security.sh --review-checksum-subset checksums.yaml /tmp/verification.json atuin uv
  ./security.sh --checksum https://bun.sh/install
  ./security.sh --update-checksums --retain-temp-files > /tmp/acfs-checksums.retained.candidate.yaml
EOF
}

main() {
    local json_output=false
    local ACFS_SECURITY_RETAIN_TEMP_FILES=false
    local -a command_args=()
    local arg

    for arg in "$@"; do
        if [[ "$arg" == "--retain-temp-files" ]]; then
            if [[ "$ACFS_SECURITY_RETAIN_TEMP_FILES" == "true" ]]; then
                echo "Duplicate --retain-temp-files option" >&2
                return 1
            fi
            ACFS_SECURITY_RETAIN_TEMP_FILES=true
        else
            command_args+=("$arg")
        fi
    done
    set -- "${command_args[@]}"

    if [[ "$ACFS_SECURITY_RETAIN_TEMP_FILES" == "true" ]]; then
        case "${1:-}" in
            --update-checksums|--verify|--validate-checksum-candidate|--build-checksum-candidate|--review-checksum-subset|--checksum) ;;
            *)
                echo "--retain-temp-files requires a checksum metadata command" >&2
                return 1
                ;;
        esac
    fi

    # Parse --json flag if present
    for arg in "$@"; do
        if [[ "$arg" == "--json" ]]; then
            json_output=true
        fi
    done

    case "${1:-}" in
        --print)
            print_upstream_urls
            ;;
        --update-checksums)
            if [[ "$#" -ne 1 ]]; then
                echo "Usage: security.sh --update-checksums [--retain-temp-files]" >&2
                return 1
            fi
            print_current_checksums
            ;;
        --verify)
            if [[ "$json_output" == "true" ]]; then
                if [[ "$#" -ne 2 || "${2:-}" != "--json" ]]; then
                    echo "Usage: security.sh --verify --json" >&2
                    return 1
                fi
                acfs_verify_all_installers_json_from_file "$CHECKSUMS_FILE"
            else
                if [[ "$#" -ne 1 ]]; then
                    echo "Usage: security.sh --verify [--json]" >&2
                    return 1
                fi
                load_checksums
                verify_all_installers
            fi
            ;;
        --validate-checksum-candidate)
            if [[ "$#" -lt 4 ]]; then
                echo "Usage: security.sh --validate-checksum-candidate CURRENT CANDIDATE REPORT [DEFERRED_TOOL...]" >&2
                return 1
            fi
            shift
            acfs_validate_checksum_candidate "$@"
            ;;
        --build-checksum-candidate)
            if [[ "$#" -lt 3 ]]; then
                echo "Usage: security.sh --build-checksum-candidate CURRENT REPORT [DEFERRED_TOOL...]" >&2
                return 1
            fi
            shift
            acfs_build_checksum_candidate "$@"
            ;;
        --review-checksum-subset)
            if [[ "$#" -lt 4 ]]; then
                echo "Usage: security.sh --review-checksum-subset CURRENT REPORT TOOL..." >&2
                return 1
            fi
            shift
            acfs_review_checksum_subset "$@"
            ;;
        --verify-checksum-evidence)
            if [[ "$#" -ne 7 ]]; then
                echo "Usage: security.sh --verify-checksum-evidence POLICY REPORT INDEX OBSERVATIONS REPORT_SHA256 INDEX_SHA256" >&2
                return 1
            fi
            shift
            acfs_verify_checksum_evidence "$@"
            ;;
        --export-checksum-evidence)
            if [[ "$#" -ne 8 ]]; then
                echo "Usage: security.sh --export-checksum-evidence POLICY REPORT INDEX OBSERVATIONS REPORT_SHA256 INDEX_SHA256 DESTINATION" >&2
                return 1
            fi
            shift
            acfs_export_checksum_evidence "$@"
            ;;
        --checksum)
            if [[ "$#" -ne 2 || -z "${2:-}" ]]; then
                echo "Usage: security.sh --checksum URL" >&2
                return 1
            fi
            fetch_checksum "$2"
            ;;
        --help|-h)
            usage
            ;;
        "")
            usage
            ;;
        *)
            echo "Unknown command: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
}

# Run if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    set -euo pipefail
    main "$@"
fi
