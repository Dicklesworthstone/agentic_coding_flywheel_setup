#!/bin/bash
# shellcheck disable=SC1091
# ============================================================
# ACFS Doctor - System Health Check
# Validates that ACFS installation is complete and working
#
# Uses gum for enhanced terminal UI when available
# ============================================================

ACFS_VERSION="${ACFS_VERSION:-0.1.0}"

# A direct root invocation must not resolve or source target-user code before
# the target identity is known and privileges are dropped below.
readonly _ACFS_DOCTOR_PRIVILEGED_PATH="/usr/sbin:/usr/bin:/sbin:/bin"
if [[ "$EUID" -eq 0 ]]; then
    export PATH="$_ACFS_DOCTOR_PRIVILEGED_PATH"
fi

_acfs_doctor_sanitize_abs_nonroot_path() {
    local path_value="${1:-}"

    [[ -n "$path_value" ]] || return 1
    path_value="${path_value%/}"
    [[ -n "$path_value" ]] || return 1
    [[ "$path_value" == /* ]] || return 1
    [[ "$path_value" != "/" ]] || return 1
    printf '%s\n' "$path_value"
}

# Assign in the caller's scope without a command-substitution fork. Keep the
# destination a plain identifier: printf -v must never evaluate array subscripts.
_acfs_doctor_assign_abs_nonroot_path() {
    local _acfs_path_name="${1:-}"
    local _acfs_path_value="${2:-}"
    [[ "$_acfs_path_name" =~ ^[a-zA-Z_][a-zA-Z_0-9]*$ ]] || return 2
    [[ "$_acfs_path_name" != _acfs_path_* ]] || return 2
    _acfs_path_value="${_acfs_path_value%/}"
    if [[ "$_acfs_path_value" == /* && "$_acfs_path_value" != / ]]; then
        # Match the former command substitution exactly, including its removal
        # of trailing newlines. Do not alter embedded path characters.
        _acfs_path_value="${_acfs_path_value%"${_acfs_path_value##*[!$'\n']}"}"
        printf -v "$_acfs_path_name" '%s' "$_acfs_path_value"
    else
        printf -v "$_acfs_path_name" '%s' ""
        return 1
    fi
}

_acfs_doctor_existing_abs_nonroot_dir() {
    local path_value=""

    _acfs_doctor_assign_abs_nonroot_path path_value "${1:-}" || true
    [[ -n "$path_value" ]] || return 1
    [[ -d "$path_value" ]] || return 1
    printf '%s\n' "$path_value"
}

_acfs_doctor_system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
    case "$name" in
        .|..)
            return 1
            ;;
        *[!A-Za-z0-9._+-]*)
            return 1
            ;;
    esac

    # Ubuntu 26.04 ships a uutils timeout that leaves descendants running.
    if [[ "$name" == timeout && -x /usr/bin/gnutimeout ]]; then
        printf '%s\n' /usr/bin/gnutimeout
        return 0
    fi

    for candidate in \
        "/usr/bin/$name" \
        "/bin/$name" \
        "/usr/sbin/$name" \
        "/sbin/$name"
    do
        [[ -x "$candidate" ]] || continue
        if [[ "$name" == timeout && "$(LC_ALL=C "$candidate" --version 2>/dev/null)" != 'timeout (GNU coreutils) '* ]]; then
            continue
        fi
        printf '%s\n' "$candidate"
        return 0
    done

    return 1
}

_acfs_doctor_read_json_string_key() {
    local json_file="${1:-}"
    local key="${2:-}"
    local value=""
    local jq_bin=""
    local sed_bin=""
    local head_bin=""

    [[ -f "$json_file" ]] || return 1
    [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || return 1

    jq_bin="$(_acfs_doctor_system_binary_path jq 2>/dev/null || true)"
    if [[ -n "$jq_bin" ]]; then
        value="$("$jq_bin" -r --arg key "$key" 'select(.[$key] | type == "string") | .[$key]' "$json_file" 2>/dev/null || true)"
    fi

    if [[ -z "$value" ]]; then
        sed_bin="$(_acfs_doctor_system_binary_path sed 2>/dev/null || true)"
        head_bin="$(_acfs_doctor_system_binary_path head 2>/dev/null || true)"
        if [[ -n "$sed_bin" && -n "$head_bin" ]]; then
            value="$("$sed_bin" -n "s/.*\"${key}\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$json_file" 2>/dev/null | "$head_bin" -n 1)"
        fi
    fi

    [[ -n "$value" ]] && [[ "$value" != "null" ]] || return 1
    printf '%s\n' "$value"
}

# Resolve startup metadata in the caller, so a valid state file is parsed only
# once per invocation rather than once per field in a fresh subshell. Keep the
# general reader above for legacy/malformed state and non-startup consumers.
_acfs_doctor_assign_state_string() {
    local _acfs_state_name="${1:-}"
    local _acfs_state_file="${2:-}"
    local _acfs_state_key="${3:-}"
    local _acfs_state_slot=0 _acfs_state_index=0 _acfs_state_offset=0
    local _acfs_state_jq="" _acfs_state_value="" _acfs_state_path=""
    local _acfs_state_found=false
    local -a _acfs_state_fields=()

    [[ "$_acfs_state_name" =~ ^[a-zA-Z_][a-zA-Z_0-9]*$ ]] || return 2
    [[ "$_acfs_state_name" != _acfs_state_* ]] || return 2
    case "$_acfs_state_key" in
        target_user) _acfs_state_slot=0 ;;
        target_home) _acfs_state_slot=1 ;;
        bin_dir) _acfs_state_slot=2 ;;
        mode) _acfs_state_slot=3 ;;
        *) return 2 ;;
    esac
    [[ -f "$_acfs_state_file" ]] || { printf -v "$_acfs_state_name" '%s' ""; return 1; }

    for _acfs_state_path in "${_ACFS_DOCTOR_STATE_PATHS[@]}"; do
        if [[ "$_acfs_state_path" == "$_acfs_state_file" ]]; then
            _acfs_state_found=true
            break
        fi
        _acfs_state_index=$((_acfs_state_index + 1))
    done
    if [[ "$_acfs_state_found" != true ]]; then
        _acfs_state_jq="$(_acfs_doctor_system_binary_path jq 2>/dev/null || true)"
        if [[ -n "$_acfs_state_jq" ]]; then
            while IFS= read -r -d '' _acfs_state_value; do
                _acfs_state_fields+=("$_acfs_state_value")
            done < <("$_acfs_state_jq" -j -s '
                if length == 1 and (.[0] | type) == "object" then
                    .[0] | [.target_user, .target_home, .bin_dir, .mode]
                    | map(if type == "string" then . else "" end)
                    | if all(.[]; contains("\u0000") | not)
                      then .[] | ., "\u0000" else empty end
                else empty end
            ' "$_acfs_state_file" 2>/dev/null)
            # A malformed/streamed document or embedded NUL keeps the exact
            # original per-key reader, including its sed fallback behavior.
            if [[ ${#_acfs_state_fields[@]} -eq 4 ]]; then
                _ACFS_DOCTOR_STATE_PATHS+=("$_acfs_state_file")
                _ACFS_DOCTOR_STATE_VALUES+=("${_acfs_state_fields[@]}")
                _acfs_state_found=true
            fi
        fi
    fi
    if [[ "$_acfs_state_found" == true ]]; then
        _acfs_state_offset=$((_acfs_state_index * 4 + _acfs_state_slot))
        _acfs_state_value="${_ACFS_DOCTOR_STATE_VALUES[$_acfs_state_offset]}"
        # Match command substitution's removal of trailing LF bytes exactly.
        _acfs_state_value="${_acfs_state_value%"${_acfs_state_value##*[!$'\n']}"}"
    fi
    if [[ -z "$_acfs_state_value" || "$_acfs_state_value" == null ]]; then
        _acfs_state_value="$(_acfs_doctor_read_json_string_key "$_acfs_state_file" "$_acfs_state_key" 2>/dev/null || true)"
    fi
    printf -v "$_acfs_state_name" '%s' "$_acfs_state_value"
    [[ -n "$_acfs_state_value" && "$_acfs_state_value" != null ]]
}

_acfs_doctor_normalize_mode() {
    local mode="${1:-}"

    case "$mode" in
        vibe|safe)
            printf '%s\n' "$mode"
            ;;
        *)
            return 1
            ;;
    esac
}

_acfs_doctor_normalize_ref() {
    local ref="${1:-}"

    [[ -n "$ref" ]] || return 1
    ((${#ref} <= 120)) || return 1
    [[ "$ref" =~ ^[A-Za-z0-9._/-]+$ ]] || return 1
    [[ "$ref" != "-"* ]] || return 1
    [[ "$ref" != "@" ]] || return 1
    [[ "$ref" != "." ]] || return 1
    [[ "$ref" != ".." ]] || return 1
    [[ "$ref" != "."* ]] || return 1
    [[ "$ref" != *"." ]] || return 1
    [[ "$ref" != /* ]] || return 1
    [[ "$ref" != */ ]] || return 1
    [[ "$ref" != *//* ]] || return 1
    [[ "$ref" != */.* ]] || return 1
    [[ "$ref" != *..* ]] || return 1
    [[ "$ref" != *@\{* ]] || return 1
    [[ "$ref" != ".lock" ]] || return 1
    [[ "$ref" != *.lock ]] || return 1
    printf '%s\n' "$ref"
}

_acfs_doctor_resolve_current_user() {
    local current_user=""
    local id_bin=""
    local whoami_bin=""

    id_bin="$(_acfs_doctor_system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]]; then
        current_user="$("$id_bin" -un 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]]; then
        whoami_bin="$(_acfs_doctor_system_binary_path whoami 2>/dev/null || true)"
        if [[ -n "$whoami_bin" ]]; then
            current_user="$("$whoami_bin" 2>/dev/null || true)"
        fi
    fi

    [[ -n "$current_user" ]] || return 1
    printf '%s\n' "$current_user"
}

_acfs_doctor_getent_passwd_entry() {
    local user="${1-}"
    local getent_bin=""
    local passwd_entry=""
    local passwd_line=""
    local printed_any=false

    getent_bin="$(_acfs_doctor_system_binary_path getent 2>/dev/null || true)"
    if [[ -z "$user" ]]; then
        if [[ -n "$getent_bin" ]]; then
            while IFS= read -r passwd_line; do
                printf '%s\n' "$passwd_line"
                printed_any=true
            done < <("$getent_bin" passwd 2>/dev/null || true)
            if [[ "$printed_any" == true ]]; then
                return 0
            fi
        fi

        [[ -r /etc/passwd ]] || return 1
        while IFS= read -r passwd_line; do
            printf '%s\n' "$passwd_line"
        done < /etc/passwd
        return 0
    fi

    if [[ -n "$getent_bin" ]]; then
        passwd_entry="$("$getent_bin" passwd "$user" 2>/dev/null || true)"
    fi

    if [[ -z "$passwd_entry" ]] && [[ -r /etc/passwd ]]; then
        while IFS= read -r passwd_line; do
            [[ "${passwd_line%%:*}" == "$user" ]] || continue
            passwd_entry="$passwd_line"
            break
        done < /etc/passwd
    fi

    [[ -n "$passwd_entry" ]] || return 1
    printf '%s\n' "$passwd_entry"
}

_acfs_doctor_passwd_home_from_entry() {
    local passwd_entry="${1:-}"
    local passwd_home=""

    [[ -n "$passwd_entry" ]] || return 1
    IFS=: read -r _ _ _ _ _ passwd_home _ <<< "$passwd_entry"
    _acfs_doctor_assign_abs_nonroot_path passwd_home "$passwd_home" || true
    [[ -n "$passwd_home" ]] || return 1
    printf '%s\n' "$passwd_home"
}

_acfs_doctor_resolve_current_home() {
    local current_user=""
    local home_candidate=""
    local passwd_entry=""
    local passwd_home=""

    _acfs_doctor_assign_abs_nonroot_path home_candidate "${HOME:-}" || true
    current_user="$(_acfs_doctor_resolve_current_user 2>/dev/null || true)"
    if [[ "$current_user" == "root" ]]; then
        printf '/root\n'
        return 0
    fi

    if [[ -n "$current_user" ]]; then
        passwd_entry="$(_acfs_doctor_getent_passwd_entry "$current_user" 2>/dev/null || true)"
        if [[ -n "$passwd_entry" ]]; then
            passwd_home="$(_acfs_doctor_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
            if [[ -n "$passwd_home" ]]; then
                printf '%s\n' "$passwd_home"
                return 0
            fi
        fi
    fi

    [[ -n "$home_candidate" ]] || return 1
    printf '%s\n' "$home_candidate"
}

_acfs_doctor_current_home="$(_acfs_doctor_resolve_current_home 2>/dev/null || true)"
_acfs_doctor_assign_abs_nonroot_path _acfs_doctor_original_home "${HOME:-}" || true
if [[ -n "$_acfs_doctor_original_home" ]]; then
    HOME="$_acfs_doctor_original_home"
    export HOME
elif [[ -n "$_acfs_doctor_current_home" ]]; then
    HOME="$_acfs_doctor_current_home"
    export HOME
fi
_ACFS_DOCTOR_ENV_TARGET_USER="${TARGET_USER:-}"
_ACFS_DOCTOR_ENV_TARGET_USER_WAS_SET=false
if [[ -n "$_ACFS_DOCTOR_ENV_TARGET_USER" ]]; then
    _ACFS_DOCTOR_ENV_TARGET_USER_WAS_SET=true
fi
_acfs_doctor_assign_abs_nonroot_path _ACFS_DOCTOR_ENV_TARGET_HOME "${TARGET_HOME:-}" || true
_acfs_doctor_assign_abs_nonroot_path _ACFS_DOCTOR_ENV_ACFS_HOME "${ACFS_HOME:-}" || true
TARGET_HOME="$_ACFS_DOCTOR_ENV_TARGET_HOME"
_acfs_doctor_assign_abs_nonroot_path ACFS_HOME "${ACFS_HOME:-}" || true
_acfs_doctor_requested_state_file="${ACFS_STATE_FILE:-}"
_acfs_doctor_assign_abs_nonroot_path ACFS_STATE_FILE "${ACFS_STATE_FILE:-}" || true
if [[ -n "$_acfs_doctor_requested_state_file" && -z "$ACFS_STATE_FILE" ]]; then
    printf 'Error: ACFS_STATE_FILE must be an absolute non-root path; refusing to use a different checkpoint\n' >&2
    exit 1
fi
unset _acfs_doctor_requested_state_file
_acfs_doctor_assign_abs_nonroot_path ACFS_SYSTEM_STATE_FILE "${ACFS_SYSTEM_STATE_FILE:-/var/lib/acfs/state.json}" || true
if [[ -z "$ACFS_SYSTEM_STATE_FILE" ]]; then
    ACFS_SYSTEM_STATE_FILE="/var/lib/acfs/state.json"
fi
_acfs_doctor_assign_abs_nonroot_path _ACFS_DOCTOR_ENV_BIN_DIR "${ACFS_BIN_DIR:-}" || true
ACFS_BIN_DIR=""
export TARGET_HOME ACFS_HOME ACFS_STATE_FILE ACFS_SYSTEM_STATE_FILE ACFS_BIN_DIR

# Ensure the doctor is self-contained and doesn't depend on shell rc files
# for PATH setup (e.g., when run from a fresh SSH session or non-zsh shell).
ensure_path() {
    local dir
    local to_add=()
    # /usr/local/go/bin: the official Go tarball install location, which the
    # root-context manifest checks could not see (false FAIL on lang.go).
    local system_path_prefix="/usr/local/sbin:/usr/local/bin:/usr/local/go/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
    local current_path="${PATH:-$system_path_prefix}"
    local seen_path=":$current_path:"
    local primary_home="${TARGET_HOME:-${_acfs_doctor_current_home:-/root}}"
    local primary_bin_dir="${ACFS_BIN_DIR:-$primary_home/.local/bin}"

    if [[ "$EUID" -eq 0 ]]; then
        export PATH="$_ACFS_DOCTOR_PRIVILEGED_PATH"
        return 0
    fi

    primary_bin_dir="$(_acfs_doctor_validate_bin_dir_for_home "$primary_bin_dir" "$primary_home" 2>/dev/null || true)"
    [[ -n "$primary_bin_dir" ]] || primary_bin_dir="$primary_home/.local/bin"

    # Priority order for ACFS tools
    local candidate_dirs=(
        "$primary_bin_dir"
        "$primary_home/.local/bin"
        "$primary_home/.acfs/bin"
        "$primary_home/.bun/bin"
        "$primary_home/.cargo/bin"
        "$primary_home/.atuin/bin"
        "$primary_home/go/bin"
        "$primary_home/google-cloud-sdk/bin"
        "/usr/local/sbin"
        "/usr/local/bin"
        "/usr/sbin"
        "/usr/bin"
        "/sbin"
        "/bin"
        "/snap/bin"
    )

    if [[ -n "${ACFS_HOME:-}" ]]; then
        candidate_dirs=("$ACFS_HOME/bin" "${candidate_dirs[@]}")
    fi

    if [[ -n "${_acfs_doctor_current_home:-}" ]] && [[ "$primary_home" != "$_acfs_doctor_current_home" ]]; then
        candidate_dirs+=(
            "$_acfs_doctor_current_home/.local/bin"
            "$_acfs_doctor_current_home/.acfs/bin"
            "$_acfs_doctor_current_home/.bun/bin"
            "$_acfs_doctor_current_home/.cargo/bin"
            "$_acfs_doctor_current_home/.atuin/bin"
            "$_acfs_doctor_current_home/go/bin"
            "$_acfs_doctor_current_home/google-cloud-sdk/bin"
        )
    fi

    for dir in "${candidate_dirs[@]}"; do
        [[ -d "$dir" ]] || continue
        # Robust PATH check using exact matching to avoid partial substring hits.
        # Track pending additions too so duplicate candidate entries do not get
        # prepended twice when ACFS_BIN_DIR resolves to ~/.local/bin.
        if [[ "$seen_path" != *":$dir:"* ]]; then
            to_add+=("$dir")
            seen_path="${seen_path}${dir}:"
        fi
    done

    if [[ ${#to_add[@]} -gt 0 ]]; then
        local prefix
        prefix=$(IFS=:; echo "${to_add[*]}")
        export PATH="$prefix${current_path:+:$current_path}"
    fi
}
HAS_GUM=false

_acfs_doctor_custom_runtime_identity() {
    local root="$1" checkpoint="$2" python_bin=""
    python_bin="$(_acfs_doctor_system_binary_path python3)" || return 127
    "$python_bin" -I - "$root" "$checkpoint" "${_acfs_doctor_original_home:-}" \
        "${_ACFS_DOCTOR_ENV_TARGET_HOME:-}" "${_ACFS_DOCTOR_ENV_TARGET_USER:-}" <<'ACFS_DOCTOR_CUSTOM_RUNTIME_PY'
import json
import os
import pwd
import re
import stat
import sys

root, checkpoint, caller_home, explicit_home, explicit_user = sys.argv[1:]
FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC

def absolute(path):
    if (not path.startswith("/") or path.startswith("//") or path == "/"
            or os.path.normpath(path) != path or any(ord(c) < 32 for c in path)):
        raise ValueError("runtime and checkpoint paths must be normalized absolute, non-root paths")
    return path

def directory(path, owners=None):
    if path != "/":
        absolute(path)
    fd = os.open("/", FLAGS)
    try:
        parts = path[1:].split("/") if path != "/" else []
        for index, part in enumerate(parts):
            child = os.open(part, FLAGS, dir_fd=fd)
            os.close(fd)
            fd = child
            info = os.fstat(fd)
            if owners is not None and (info.st_uid not in owners or info.st_mode & 0o022 and
                    (index == len(parts) - 1 or not info.st_mode & stat.S_ISVTX)):
                raise ValueError("custom runtime has unsafe ownership or permissions")
        return fd
    except BaseException:
        os.close(fd)
        raise

def pairs(items):
    result = {}
    for key, value in items:
        if key in result:
            raise ValueError("duplicate checkpoint field")
        result[key] = value
    return result

def read_checkpoint(owners=None):
    parent = directory(os.path.dirname(checkpoint), owners)
    try:
        name = os.path.basename(checkpoint)
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=parent)
        with os.fdopen(fd, "rb") as stream:
            before = os.fstat(stream.fileno())
            if not stat.S_ISREG(before.st_mode) or before.st_size > 1024 * 1024:
                raise ValueError("custom runtime requires a regular checkpoint below one MiB")
            if owners is not None and (before.st_uid not in owners or before.st_mode & 0o022):
                raise ValueError("custom runtime checkpoint has unsafe ownership or permissions")
            data = stream.read(1024 * 1024 + 1)
            after = os.fstat(stream.fileno())
            linked = os.stat(name, dir_fd=parent, follow_symlinks=False)
        def identity(info):
            return (info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_gid,
                    info.st_size, info.st_mtime_ns, info.st_ctime_ns, info.st_nlink)
        if (len(data) > 1024 * 1024 or identity(before) != identity(after)
                or (after.st_dev, after.st_ino) != (linked.st_dev, linked.st_ino)):
            raise ValueError("custom runtime checkpoint changed during inspection")
        return data
    finally:
        os.close(parent)

try:
    absolute(root)
    absolute(checkpoint)
    data = read_checkpoint()
    state = json.loads(data, object_pairs_hook=pairs)
    if not isinstance(state, dict):
        raise ValueError("custom runtime checkpoint must be one object")
    user, home = state.get("target_user"), state.get("target_home")
    if (not isinstance(user, str) or not re.fullmatch(r"[a-z_][a-z0-9._-]*", user)
            or not isinstance(home, str)):
        raise ValueError("custom runtime requires target_user and target_home")
    absolute(home)
    account = pwd.getpwnam(user)
    current = pwd.getpwuid(os.geteuid()).pw_name
    if explicit_user and explicit_user != user:
        raise ValueError("custom runtime belongs to another target account")
    if account.pw_dir != home and not (current == user and os.geteuid() != 0
                                     and home in (caller_home, explicit_home)):
        raise ValueError("custom runtime target home does not match the account")
    if root == home or home.startswith(root + "/"):
        raise ValueError("ACFS_HOME cannot contain the target home")
    owners = {0, account.pw_uid}
    for path in (root, home, root + "/scripts/lib"):
        os.close(directory(path, owners))
    if read_checkpoint(owners) != data:
        raise ValueError("custom runtime checkpoint changed during inspection")
    binary_dir = directory(root + "/bin", owners)
    try:
        code = os.stat("acfs", dir_fd=binary_dir, follow_symlinks=False)
        if (not stat.S_ISREG(code.st_mode) or code.st_uid not in owners
                or code.st_mode & 0o022 or not code.st_mode & 0o111):
            raise ValueError("custom runtime acfs entrypoint has unsafe ownership, permissions or type")
    finally:
        os.close(binary_dir)
    print(home)
    print(user)
except (OSError, ValueError, KeyError, TypeError, UnicodeError) as error:
    print("acfs: cannot use custom runtime checkpoint " + checkpoint + ": " + str(error), file=sys.stderr)
    sys.exit(1)
ACFS_DOCTOR_CUSTOM_RUNTIME_PY
}

_acfs_doctor_checkpoint_home_hint() {
    local python_bin=""
    python_bin="$(_acfs_doctor_system_binary_path python3)" || return 1
    "$python_bin" -I - "$1" <<'ACFS_DOCTOR_CHECKPOINT_HINT_PY'
import json
import os
import stat
import sys
path = sys.argv[1]
fd = None
try:
    if not path.startswith("/") or path.startswith("//") or os.path.normpath(path) != path:
        raise ValueError("invalid path")
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
    fd = os.open("/", flags)
    for part in path[1:].split("/")[:-1]:
        child = os.open(part, flags, dir_fd=fd)
        os.close(fd)
        fd = child
    state_fd = os.open(os.path.basename(path), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=fd)
    with os.fdopen(state_fd, "rb") as stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_size > 1024 * 1024:
            raise ValueError("invalid checkpoint")
        data = stream.read(1024 * 1024 + 1)
    if len(data) > 1024 * 1024:
        raise ValueError("invalid checkpoint")
    value = json.loads(data)
    home = value.get("target_home") if isinstance(value, dict) else None
    if not isinstance(home, str) or not home.startswith("/") or any(ord(c) < 32 for c in home):
        raise ValueError("missing home")
    print(home.rstrip("/"))
except (OSError, ValueError, TypeError):
    sys.exit(1)
finally:
    if fd is not None:
        os.close(fd)
ACFS_DOCTOR_CHECKPOINT_HINT_PY
}

_acfs_doctor_runtime_root_is_default() {
    local root="${1%/}" checkpoint="$2" recorded_home="" own_home=""
    local account_entry="" account_home=""
    [[ "$root" == */.acfs ]] || return 1
    account_entry="$(_acfs_doctor_getent_passwd_entry "$(_acfs_doctor_resolve_current_user)" 2>/dev/null || true)"
    account_home="$(_acfs_doctor_passwd_home_from_entry "$account_entry" 2>/dev/null || true)"
    own_home="$(_acfs_doctor_checkpoint_home_hint "$root/state.json" 2>/dev/null || true)"
    # A target's external checkpoint must not relabel the caller's actual
    # default as a custom runtime before the account handoff repairs context.
    if [[ -n "$account_home" && "$root" == "$account_home/.acfs" &&
          ( -z "$own_home" || "$own_home" == "$account_home" ) ]]; then
        return 0
    fi
    recorded_home="$(_acfs_doctor_checkpoint_home_hint "$checkpoint" 2>/dev/null || true)"
    if [[ -n "$recorded_home" && "$root" != "$recorded_home/.acfs" ]]; then
        return 1
    fi
    if [[ -n "$_ACFS_DOCTOR_ENV_TARGET_HOME" && "$root" == "$_ACFS_DOCTOR_ENV_TARGET_HOME/.acfs" ]]; then
        return 0
    fi
    if [[ -n "$_acfs_doctor_original_home" && "$root" == "$_acfs_doctor_original_home/.acfs" &&
          ( -z "$_ACFS_DOCTOR_ENV_TARGET_HOME" || "$_ACFS_DOCTOR_ENV_TARGET_HOME" == "$_acfs_doctor_original_home" ||
            "$recorded_home" == "$_acfs_doctor_original_home" ) ]]; then
        return 0
    fi
    while IFS= read -r account_entry; do
        account_home="$(_acfs_doctor_passwd_home_from_entry "$account_entry" 2>/dev/null || true)"
        [[ -z "$account_home" || "$root" != "$account_home/.acfs" ]] || return 0
    done < <(_acfs_doctor_getent_passwd_entry 2>/dev/null || true)
    return 1
}

# Source gum_ui library if available
_acfs_doctor_source_path="${BASH_SOURCE[0]}"
_acfs_doctor_readlink="$(_acfs_doctor_system_binary_path readlink 2>/dev/null || true)"
if [[ -n "$_acfs_doctor_readlink" ]]; then
    _acfs_doctor_resolved_source="$("$_acfs_doctor_readlink" -f -- "$_acfs_doctor_source_path" 2>/dev/null || true)"
    # Function-loading callers can source a process substitution. Its /dev/fd
    # path is usable, while readlink's synthetic pipe target is not a file.
    if [[ -n "$_acfs_doctor_resolved_source" && -f "$_acfs_doctor_resolved_source" ]]; then
        _acfs_doctor_source_path="$_acfs_doctor_resolved_source"
    fi
fi
SCRIPT_DIR="$(cd "$(dirname "$_acfs_doctor_source_path")" && pwd)"
_acfs_doctor_script_acfs_home=""
case "$SCRIPT_DIR" in
    */.acfs/bin)
        _acfs_doctor_script_acfs_home="${SCRIPT_DIR%/bin}"
        ;;
    */.acfs/scripts/lib)
        _acfs_doctor_script_acfs_home="${SCRIPT_DIR%/scripts/lib}"
        ;;
    */bin)
        # The installer publishes this authored script as bin/acfs and links
        # the primary command to it. A checkout's scripts/lib is not an install.
        if [[ "${_acfs_doctor_source_path##*/}" == acfs ]]; then
            _acfs_doctor_script_acfs_home="${SCRIPT_DIR%/bin}"
        fi
        ;;
esac
_acfs_doctor_assign_abs_nonroot_path _acfs_doctor_script_acfs_home "${_acfs_doctor_script_acfs_home:-}" || true
unset _acfs_doctor_source_path _acfs_doctor_readlink _acfs_doctor_resolved_source

# Bind custom runtime identity before any helper is sourced. The current
# account may explicitly use another HOME; a root-to-user handoff still needs
# the real passwd home. Neither ambient selectors nor a .acfs suffix establish
# this binding, and an explicit checkpoint never falls back to another file.
_acfs_doctor_custom_root=""
_acfs_doctor_custom_home=""
_acfs_doctor_custom_user=""
_acfs_doctor_custom_user_was_inferred=false
_acfs_doctor_candidate_root="${_acfs_doctor_script_acfs_home:-${ACFS_HOME:-}}"
if [[ -n "$_acfs_doctor_candidate_root" ]]; then
    _acfs_doctor_custom_checkpoint="${ACFS_STATE_FILE:-$_acfs_doctor_candidate_root/state.json}"
    if ! _acfs_doctor_runtime_root_is_default "$_acfs_doctor_candidate_root" "$_acfs_doctor_custom_checkpoint"; then
        _acfs_doctor_custom_metadata="$(_acfs_doctor_custom_runtime_identity \
            "$_acfs_doctor_candidate_root" "$_acfs_doctor_custom_checkpoint")" || exit 1
        mapfile -t _acfs_doctor_custom_fields <<< "$_acfs_doctor_custom_metadata"
        [[ ${#_acfs_doctor_custom_fields[@]} == 2 ]] || exit 1
        _acfs_doctor_custom_root="$_acfs_doctor_candidate_root"
        _acfs_doctor_custom_home="${_acfs_doctor_custom_fields[0]}"
        _acfs_doctor_custom_user="${_acfs_doctor_custom_fields[1]}"
        [[ -n "$_ACFS_DOCTOR_ENV_TARGET_USER" ]] || _acfs_doctor_custom_user_was_inferred=true
        _ACFS_DOCTOR_ENV_TARGET_USER="$_acfs_doctor_custom_user"
        _ACFS_DOCTOR_ENV_TARGET_USER_WAS_SET=true
        ACFS_HOME="$_acfs_doctor_custom_root"
        ACFS_STATE_FILE="$_acfs_doctor_custom_checkpoint"
        export ACFS_HOME ACFS_STATE_FILE
    fi
fi
unset _acfs_doctor_candidate_root _acfs_doctor_custom_checkpoint
unset _acfs_doctor_custom_metadata _acfs_doctor_custom_fields

_acfs_doctor_acfs_home_for_home() {
    local base_home="${1:-}"

    _acfs_doctor_assign_abs_nonroot_path base_home "$base_home" || true
    [[ -n "$base_home" ]] || return 1
    printf '%s\n' "$base_home/.acfs"
}

_acfs_doctor_acfs_home_matches_home() {
    local acfs_home="${1:-}"
    local base_home="${2:-}"
    # These are lexical path checks, not filesystem queries. Avoid nested
    # command substitutions here: every helper lookup repeats this predicate,
    # and the extra fork/wait chains dominate startup on a contended host.
    _acfs_doctor_assign_abs_nonroot_path acfs_home "$acfs_home" || true
    _acfs_doctor_assign_abs_nonroot_path base_home "$base_home" || true
    [[ -n "$acfs_home" && -n "$base_home" ]] || return 1
    if [[ -n "$_acfs_doctor_custom_root" && "$acfs_home" == "$_acfs_doctor_custom_root" &&
          "$base_home" == "$_acfs_doctor_custom_home" ]]; then
        return 0
    fi
    [[ "$acfs_home" == "$base_home/.acfs" ]]
}

_acfs_doctor_trusted_lookup_acfs_home() {
    local acfs_home="${ACFS_HOME:-}"

    _acfs_doctor_assign_abs_nonroot_path acfs_home "$acfs_home" || true
    [[ -n "$acfs_home" ]] || return 1

    if [[ -n "$_acfs_doctor_custom_root" && "$acfs_home" == "$_acfs_doctor_custom_root" ]]; then
        printf '%s\n' "$acfs_home"
        return 0
    fi

    if [[ -n "${_acfs_doctor_script_acfs_home:-}" ]]; then
        [[ "$acfs_home" == "$_acfs_doctor_script_acfs_home" ]] || return 1
        printf '%s\n' "$acfs_home"
        return 0
    fi

    if _acfs_doctor_acfs_home_matches_home "$acfs_home" "${_ACFS_DOCTOR_ENV_TARGET_HOME:-}" 2>/dev/null; then
        printf '%s\n' "$acfs_home"
        return 0
    fi

    if _acfs_doctor_acfs_home_matches_home "$acfs_home" "${_acfs_doctor_current_home:-}" 2>/dev/null; then
        printf '%s\n' "$acfs_home"
        return 0
    fi

    return 1
}

_acfs_doctor_trusted_runtime_acfs_home() {
    local acfs_home="${ACFS_HOME:-}"

    _acfs_doctor_assign_abs_nonroot_path acfs_home "$acfs_home" || true
    [[ -n "$acfs_home" ]] || return 1

    if [[ -n "$_acfs_doctor_custom_root" && "$acfs_home" == "$_acfs_doctor_custom_root" ]]; then
        printf '%s\n' "$acfs_home"
        return 0
    fi

    if [[ -n "${_acfs_doctor_script_acfs_home:-}" ]]; then
        [[ "$acfs_home" == "$_acfs_doctor_script_acfs_home" ]] || return 1
        printf '%s\n' "$acfs_home"
        return 0
    fi

    if _acfs_doctor_acfs_home_matches_home "$acfs_home" "${TARGET_HOME:-}" 2>/dev/null; then
        printf '%s\n' "$acfs_home"
        return 0
    fi

    return 1
}

_acfs_doctor_find_project_path() {
    local rel_path="$1"
    local candidate=""
    local trusted_acfs_home=""

    for candidate in \
        "$SCRIPT_DIR/../$rel_path" \
        "$SCRIPT_DIR/../../$rel_path"; do
        if [[ -f "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    # Only resolve fallback homes when the checkout/installed relative paths
    # are absent. Preserve their priority and the existing trusted-home rules.
    trusted_acfs_home="$(_acfs_doctor_trusted_lookup_acfs_home 2>/dev/null || true)"
    for candidate in \
        "${trusted_acfs_home:+$trusted_acfs_home/$rel_path}" \
        "${_acfs_doctor_current_home:+$_acfs_doctor_current_home/.acfs/$rel_path}"; do
        if [[ -f "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    return 1
}

_acfs_doctor_find_lib_script() {
    _acfs_doctor_find_project_path "scripts/lib/$1"
}

_acfs_doctor_find_scripts_script() {
    _acfs_doctor_find_project_path "scripts/$1"
}

_acfs_doctor_exec_bash_script() {
    local script_path="${1:-}"
    local bash_bin=""
    local env_bin=""
    local passthrough_acfs_home=""
    local passthrough_home=""
    local passthrough_target_user=""
    local passthrough_target_home=""
    local passthrough_bin_dir=""
    shift || true

    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$bash_bin" ]]; then
        echo "Error: bash not found" >&2
        return 1
    fi

    _acfs_doctor_assign_abs_nonroot_path passthrough_acfs_home "${ACFS_HOME:-}" || true
    _acfs_doctor_assign_abs_nonroot_path passthrough_target_home "${TARGET_HOME:-}" || true
    passthrough_home="$passthrough_target_home"
    if [[ -z "$passthrough_home" ]]; then
        _acfs_doctor_assign_abs_nonroot_path passthrough_home "${_acfs_doctor_original_home:-}" || true
    fi
    _acfs_doctor_assign_abs_nonroot_path passthrough_bin_dir "${ACFS_BIN_DIR:-}" || true
    passthrough_target_user="${TARGET_USER:-}"
    # Preserve a same-account caller's explicit HOME through helpers whose
    # TARGET_USER option deliberately selects the passwd home. The custom
    # checkpoint has already bound both identity and this home as data.
    if [[ "$_acfs_doctor_custom_user_was_inferred" == true && "$EUID" -ne 0 &&
          "$passthrough_target_user" == "$(_acfs_doctor_resolve_current_user)" ]]; then
        passthrough_target_user=""
    fi
    if [[ -n "$passthrough_acfs_home" ]] && [[ -n "$passthrough_home" ]] && \
       _acfs_doctor_acfs_home_matches_home "$passthrough_acfs_home" "$passthrough_home" 2>/dev/null; then
        env_bin="$(_acfs_doctor_system_binary_path env 2>/dev/null || true)"
        if [[ -n "$env_bin" ]]; then
            exec "$env_bin" \
                HOME="$passthrough_home" \
                ACFS_HOME="$passthrough_acfs_home" \
                TARGET_USER="$passthrough_target_user" \
                TARGET_HOME="$passthrough_target_home" \
                ACFS_BIN_DIR="$passthrough_bin_dir" \
                "$bash_bin" "$script_path" "$@"
        fi
    fi

    exec "$bash_bin" "$script_path" "$@"
}

_acfs_doctor_exec_readiness() {
    local readiness_script=""
    readiness_script="$(_acfs_doctor_find_scripts_script "agent-readiness-audit.sh" 2>/dev/null || true)"
    if [[ -n "$readiness_script" ]]; then
        _acfs_doctor_exec_bash_script "$readiness_script" "$@"
    fi
    echo "Error: agent-readiness-audit.sh not found; update ACFS with: acfs update --bootstrap-self-update (or run the ACFS installer again)" >&2
    return 1
}

_acfs_doctor_shell_has_active_assignment() {
    local file="${1:-}"
    local variable_name="${2:-}"
    [[ -n "$file" && -n "$variable_name" && -f "$file" ]] || return 1

    awk -v variable_name="$variable_name" '
        /^[[:space:]]*#/ { next }
        {
            line=$0
            sub(/^[[:space:]]*export[[:space:]]+/, "", line)
            if (line ~ "^[[:space:]]*" variable_name "[[:space:]]*=") {
                sub("^[[:space:]]*" variable_name "[[:space:]]*=", "", line)
                sub(/[[:space:]]+#.*$/, "", line)
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
                empty_single_quotes=sprintf("%c%c", 39, 39)
                if (line != "" && line != "\"\"" && line != empty_single_quotes) {
                    found=1
                    exit
                }
            }
        }
        END { exit(found ? 0 : 1) }
    ' "$file" 2>/dev/null
}

_acfs_doctor_claude_settings_has_command_hook() {
    local settings_file="${1:-}"
    local command_pattern="${2:-}"

    [[ -n "$settings_file" && -n "$command_pattern" ]] || return 1
    [[ -f "$settings_file" ]] || return 1
    command -v jq >/dev/null 2>&1 || return 1

    jq -e --arg pattern "$command_pattern" '
      def command_hook_matches:
        type == "object"
        and ((.type? // "command") == "command")
        and ((.command? // "") | strings | test($pattern));
      def event_entry_matches:
        if type == "object" and (.hooks? | type) == "array" then
          any(.hooks[]?; command_hook_matches)
        else
          command_hook_matches
        end;
      def hook_event_entries:
        if (.hooks? | type) == "object" then
          .hooks | to_entries[]? | .value | arrays | .[]?
        elif (.hooks? | type) == "array" then
          .hooks[]?
        else
          empty
        end;
      any(hook_event_entries; event_entry_matches)
    ' "$settings_file" >/dev/null 2>&1
}

_acfs_doctor_source_first() {
    local rel_path="$1"
    local candidate=""
    candidate="$(_acfs_doctor_find_lib_script "$rel_path" 2>/dev/null || true)"
    [[ -n "$candidate" ]] || return 1

    # shellcheck source=/dev/null
    source "$candidate"
    return 0
}

if ! type -t log_error >/dev/null 2>&1; then
    log_step() { echo "[*] $*" >&2; }
    log_section() { echo "" >&2; echo "=== $* ===" >&2; }
    log_success() { echo "[OK] $*" >&2; }
    log_error() { echo "[ERROR] $*" >&2; }
    log_warn() { echo "[WARN] $*" >&2; }
    log_info() { echo "    $*" >&2; }
fi

_acfs_doctor_validate_bin_dir_for_home() {
    local bin_dir="${1:-}"
    local base_home="${2:-}"
    local passwd_line=""
    local passwd_home=""
    local hinted_home=""

    _acfs_doctor_assign_abs_nonroot_path bin_dir "$bin_dir" || true
    [[ -n "$bin_dir" ]] || return 1
    _acfs_doctor_assign_abs_nonroot_path base_home "$base_home" || true

    if [[ -n "$base_home" ]] && [[ "$bin_dir" == "$base_home" || "$bin_dir" == "$base_home/"* ]]; then
        printf '%s\n' "$bin_dir"
        return 0
    fi

    case "$bin_dir" in
        */.local/bin) hinted_home="${bin_dir%/.local/bin}" ;;
        */.acfs/bin) hinted_home="${bin_dir%/.acfs/bin}" ;;
        */.bun/bin) hinted_home="${bin_dir%/.bun/bin}" ;;
        */.cargo/bin) hinted_home="${bin_dir%/.cargo/bin}" ;;
        */.atuin/bin) hinted_home="${bin_dir%/.atuin/bin}" ;;
        */go/bin) hinted_home="${bin_dir%/go/bin}" ;;
        */google-cloud-sdk/bin) hinted_home="${bin_dir%/google-cloud-sdk/bin}" ;;
    esac
    _acfs_doctor_assign_abs_nonroot_path hinted_home "$hinted_home" || true
    if [[ -n "$hinted_home" ]] && [[ -n "$base_home" ]] && [[ "$hinted_home" != "$base_home" ]]; then
        return 1
    fi

    while IFS= read -r passwd_line; do
        passwd_home="$(_acfs_doctor_passwd_home_from_entry "$passwd_line" 2>/dev/null || true)"
        [[ -n "$passwd_home" ]] || continue
        [[ -n "$base_home" && "$passwd_home" == "$base_home" ]] && continue
        if [[ "$bin_dir" == "$passwd_home" || "$bin_dir" == "$passwd_home/"* ]]; then
            return 1
        fi
    done < <(_acfs_doctor_getent_passwd_entry 2>/dev/null || true)

    printf '%s\n' "$bin_dir"
}

# Global format options (set by argument parsing)
_DOCTOR_OUTPUT_FORMAT=""
_DOCTOR_SHOW_STATS=false


_acfs_doctor_readiness_dispatch=false
_ACFS_DOCTOR_STATE_PATHS=()
_ACFS_DOCTOR_STATE_VALUES=()
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    case "${1:-}" in
        agent-readiness|agent_readiness|readiness) _acfs_doctor_readiness_dispatch=true ;;
    esac
fi

# Descriptive doctor metadata is irrelevant to the separate readiness command.
# Target identity/state resolution below still runs before it can dispatch.
if [[ "$_acfs_doctor_readiness_dispatch" != true ]]; then
    # Prefer the installed VERSION file when available.
    _acfs_doctor_version_file="$(_acfs_doctor_find_project_path "VERSION" 2>/dev/null || true)"
    if [[ -n "$_acfs_doctor_version_file" ]]; then
        ACFS_VERSION="$(cat "$_acfs_doctor_version_file" 2>/dev/null || echo "$ACFS_VERSION")"
    fi
    unset _acfs_doctor_version_file

    # Prefer the installed state file for mode (vibe/safe) when available.
    ACFS_MODE="$(_acfs_doctor_normalize_mode "${ACFS_MODE:-}" 2>/dev/null || true)"
    _acfs_doctor_installed_state="$(_acfs_doctor_find_project_path "state.json" 2>/dev/null || true)"
    if [[ -n "$_acfs_doctor_custom_root" ]]; then
        _acfs_doctor_installed_state="$ACFS_STATE_FILE"
    fi
    if [[ -z "${ACFS_MODE:-}" ]] && [[ -f "$_acfs_doctor_installed_state" ]]; then
        _acfs_doctor_assign_state_string ACFS_MODE "$_acfs_doctor_installed_state" mode 2>/dev/null || true
        ACFS_MODE="$(_acfs_doctor_normalize_mode "${ACFS_MODE:-}" 2>/dev/null || true)"
    fi
    ACFS_MODE="${ACFS_MODE:-vibe}"
    export ACFS_MODE
    unset _acfs_doctor_installed_state
fi

# Prefer authoritative installed/system state before ambient $HOME/.acfs state.
_acfs_doctor_state_files=()
_acfs_doctor_ambient_state_files=()
_acfs_doctor_installed_state="$(_acfs_doctor_find_project_path "state.json" 2>/dev/null || true)"
if [[ -n "$_acfs_doctor_installed_state" ]]; then
    _acfs_doctor_state_files+=("$_acfs_doctor_installed_state")
fi
if [[ -n "${ACFS_SYSTEM_STATE_FILE:-}" ]]; then
    _acfs_doctor_state_files+=("$ACFS_SYSTEM_STATE_FILE")
fi
_acfs_doctor_trusted_acfs_home="$(_acfs_doctor_trusted_lookup_acfs_home 2>/dev/null || true)"
if [[ -n "$_acfs_doctor_trusted_acfs_home" ]]; then
    _acfs_doctor_state_files+=("$_acfs_doctor_trusted_acfs_home/state.json")
fi
if [[ -n "${ACFS_STATE_FILE:-}" ]]; then
    _acfs_doctor_state_files+=("$ACFS_STATE_FILE")
fi
if [[ -n "${_acfs_doctor_current_home:-}" ]]; then
    _acfs_doctor_ambient_state_files+=("$_acfs_doctor_current_home/.acfs/state.json")
fi

TARGET_USER=""
if [[ "$_ACFS_DOCTOR_ENV_TARGET_USER_WAS_SET" == true ]]; then
    TARGET_USER="$_ACFS_DOCTOR_ENV_TARGET_USER"
fi
if [[ -z "${TARGET_USER:-}" ]]; then
    for _acfs_doctor_state_file in "${_acfs_doctor_state_files[@]}"; do
        [[ -f "$_acfs_doctor_state_file" ]] || continue
        _acfs_doctor_assign_state_string TARGET_USER "$_acfs_doctor_state_file" target_user 2>/dev/null || true
        [[ -n "${TARGET_USER:-}" ]] && break
    done
fi
if [[ -z "${TARGET_USER:-}" ]]; then
    for _acfs_doctor_state_file in "${_acfs_doctor_ambient_state_files[@]}"; do
        [[ -f "$_acfs_doctor_state_file" ]] || continue
        _acfs_doctor_assign_state_string TARGET_USER "$_acfs_doctor_state_file" target_user 2>/dev/null || true
        [[ -n "${TARGET_USER:-}" ]] && break
    done
fi
if [[ -z "${TARGET_USER:-}" ]]; then
    _acfs_current_user="$(_acfs_doctor_resolve_current_user 2>/dev/null || true)"
    if [[ -n "$_acfs_current_user" ]] && [[ "$_acfs_current_user" != "root" ]]; then
        TARGET_USER="$_acfs_current_user"
    fi
    unset _acfs_current_user
fi
if [[ -z "${TARGET_USER:-}" ]] && [[ "$_ACFS_DOCTOR_ENV_TARGET_USER_WAS_SET" != true ]]; then
    TARGET_USER="ubuntu"
fi
if [[ ! "$TARGET_USER" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
    if [[ "$_ACFS_DOCTOR_ENV_TARGET_USER_WAS_SET" != true ]]; then
        TARGET_USER="ubuntu"
    fi
fi

TARGET_HOME=""
if [[ "$_ACFS_DOCTOR_ENV_TARGET_USER_WAS_SET" != true ]]; then
    for _acfs_doctor_state_file in "${_acfs_doctor_state_files[@]}"; do
        [[ -f "$_acfs_doctor_state_file" ]] || continue
        _acfs_doctor_assign_state_string TARGET_HOME "$_acfs_doctor_state_file" target_home 2>/dev/null || true
        if [[ -n "${TARGET_HOME:-}" ]]; then
            TARGET_HOME="$(_acfs_doctor_existing_abs_nonroot_dir "${TARGET_HOME%/}" 2>/dev/null || true)"
        fi
        [[ -n "${TARGET_HOME:-}" ]] && break
    done
    if [[ -z "${TARGET_HOME:-}" ]]; then
        _acfs_doctor_ambient_target_user=""
        for _acfs_doctor_state_file in "${_acfs_doctor_ambient_state_files[@]}"; do
            [[ -f "$_acfs_doctor_state_file" ]] || continue
            _acfs_doctor_assign_state_string _acfs_doctor_ambient_target_user "$_acfs_doctor_state_file" target_user 2>/dev/null || true
            [[ "${_acfs_doctor_ambient_target_user:-}" == "$TARGET_USER" ]] || continue
            _acfs_doctor_assign_state_string TARGET_HOME "$_acfs_doctor_state_file" target_home 2>/dev/null || true
            if [[ -n "${TARGET_HOME:-}" ]]; then
                TARGET_HOME="$(_acfs_doctor_existing_abs_nonroot_dir "${TARGET_HOME%/}" 2>/dev/null || true)"
            fi
            [[ -n "${TARGET_HOME:-}" ]] && break
        done
        unset _acfs_doctor_ambient_target_user
    fi
fi
_acfs_doctor_resolved_target_home=""
if [[ "$TARGET_USER" == "root" ]]; then
    _acfs_doctor_resolved_target_home="/root"
else
    _acfs_passwd_entry="$(_acfs_doctor_getent_passwd_entry "$TARGET_USER" 2>/dev/null || true)"
    if [[ -n "$_acfs_passwd_entry" ]]; then
        _acfs_doctor_resolved_target_home="$(_acfs_doctor_passwd_home_from_entry "$_acfs_passwd_entry" 2>/dev/null || true)"
    elif [[ "$TARGET_USER" == "$(_acfs_doctor_resolve_current_user 2>/dev/null || true)" ]] && [[ -n "${_acfs_doctor_current_home:-}" ]]; then
        _acfs_doctor_resolved_target_home="$_acfs_doctor_current_home"
    fi
    unset _acfs_passwd_entry
fi
if [[ -n "$_acfs_doctor_resolved_target_home" ]]; then
    TARGET_HOME="$_acfs_doctor_resolved_target_home"
fi
if [[ -n "$_acfs_doctor_custom_root" ]]; then
    TARGET_HOME="$_acfs_doctor_custom_home"
fi
unset _acfs_doctor_resolved_target_home

if [[ -z "${TARGET_HOME:-}" ]] && [[ -n "${_ACFS_DOCTOR_ENV_TARGET_HOME:-}" ]] && [[ "$_ACFS_DOCTOR_ENV_TARGET_USER_WAS_SET" != true ]]; then
    TARGET_HOME="$_ACFS_DOCTOR_ENV_TARGET_HOME"
fi
if [[ -n "${TARGET_HOME:-}" ]] && { [[ "$TARGET_HOME" != /* ]] || [[ "$TARGET_HOME" == "/" ]]; }; then
    TARGET_HOME=""
fi
if [[ -z "${TARGET_HOME:-}" ]]; then
    if [[ "$TARGET_USER" == "root" ]]; then
        TARGET_HOME="/root"
    elif [[ -n "${_acfs_doctor_current_home:-}" ]] && [[ "$TARGET_USER" == "$(_acfs_doctor_resolve_current_user 2>/dev/null || true)" ]]; then
        TARGET_HOME="$_acfs_doctor_current_home"
    fi
fi

# Resolve the account home before validating its bin directory. An explicit
# TARGET_USER leaves TARGET_HOME empty until the passwd lookup; validating
# earlier incorrectly rejects that account's own saved bin path.
# Use the same checkpoint priority as the scope loader. An explicit checkpoint
# or the resolved account's canonical checkpoint supplies the bin metadata too.
_acfs_doctor_bin_state_files=("${_acfs_doctor_state_files[@]}")
_acfs_doctor_bin_checkpoint="${ACFS_STATE_FILE:-}"
if [[ -z "$_acfs_doctor_bin_checkpoint" && -n "${TARGET_HOME:-}" ]] &&
   [[ -e "$TARGET_HOME/.acfs/state.json" || -L "$TARGET_HOME/.acfs/state.json" ]]; then
    _acfs_doctor_bin_checkpoint="$TARGET_HOME/.acfs/state.json"
fi
if [[ -n "$_acfs_doctor_bin_checkpoint" ]]; then
    _acfs_doctor_bin_state_files=("$_acfs_doctor_bin_checkpoint")
fi
for _acfs_doctor_state_file in "${_acfs_doctor_bin_state_files[@]}"; do
    [[ -f "$_acfs_doctor_state_file" ]] || continue
    _acfs_doctor_assign_state_string ACFS_BIN_DIR "$_acfs_doctor_state_file" bin_dir 2>/dev/null || true
    # A missing directory is repairable: retain its validated location so a
    # suggested reinstall recreates it instead of changing installation paths.
    ACFS_BIN_DIR="$(_acfs_doctor_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}" 2>/dev/null || true)"
    [[ -n "${ACFS_BIN_DIR:-}" ]] && break
done
if [[ -z "${ACFS_BIN_DIR:-}" && -z "$_acfs_doctor_bin_checkpoint" ]]; then
    _acfs_doctor_ambient_target_user=""
    for _acfs_doctor_state_file in "${_acfs_doctor_ambient_state_files[@]}"; do
        [[ -f "$_acfs_doctor_state_file" ]] || continue
        _acfs_doctor_assign_state_string _acfs_doctor_ambient_target_user "$_acfs_doctor_state_file" target_user 2>/dev/null || true
        [[ "${_acfs_doctor_ambient_target_user:-}" == "$TARGET_USER" ]] || continue
        _acfs_doctor_assign_state_string ACFS_BIN_DIR "$_acfs_doctor_state_file" bin_dir 2>/dev/null || true
        ACFS_BIN_DIR="$(_acfs_doctor_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "${TARGET_HOME:-}" 2>/dev/null || true)"
        [[ -n "${ACFS_BIN_DIR:-}" ]] && break
    done
    unset _acfs_doctor_ambient_target_user
fi
if [[ -z "${ACFS_BIN_DIR:-}" ]]; then
    ACFS_BIN_DIR="$(_acfs_doctor_validate_bin_dir_for_home "$_ACFS_DOCTOR_ENV_BIN_DIR" "${TARGET_HOME:-}" 2>/dev/null || true)"
fi
unset _acfs_doctor_bin_state_files _acfs_doctor_bin_checkpoint

export TARGET_USER
export TARGET_HOME

if [[ -n "$_acfs_doctor_script_acfs_home" ]]; then
    ACFS_HOME="$_acfs_doctor_script_acfs_home"
else
    _acfs_doctor_trusted_acfs_home="$(_acfs_doctor_trusted_runtime_acfs_home 2>/dev/null || true)"
    if [[ -n "$_acfs_doctor_trusted_acfs_home" ]]; then
        ACFS_HOME="$_acfs_doctor_trusted_acfs_home"
    elif [[ -n "${TARGET_HOME:-}" ]]; then
        ACFS_HOME="$(_acfs_doctor_acfs_home_for_home "$TARGET_HOME" 2>/dev/null || true)"
    else
        ACFS_HOME=""
    fi
fi
export ACFS_HOME

_acfs_doctor_reexec_as_target_if_root() {
    [[ "${BASH_SOURCE[0]}" == "${0}" ]] || return 0
    [[ "$EUID" -eq 0 ]] || return 0
    [[ "${TARGET_USER:-root}" != "root" ]] || return 0

    local runuser_bin=""
    local env_bin=""
    local bash_bin=""
    local target_bin=""
    local target_path=""

    if [[ -z "${TARGET_HOME:-}" || "$TARGET_HOME" != /* || "$TARGET_HOME" == "/" || ! -d "$TARGET_HOME" ]]; then
        printf 'Error: refusing to source target-user doctor helpers as root without a verified TARGET_HOME\n' >&2
        exit 1
    fi

    runuser_bin="$(_acfs_doctor_system_binary_path runuser 2>/dev/null || true)"
    env_bin="$(_acfs_doctor_system_binary_path env 2>/dev/null || true)"
    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$runuser_bin" || -z "$env_bin" || -z "$bash_bin" ]]; then
        printf 'Error: refusing to source target-user doctor helpers as root because runuser/env/bash is unavailable\n' >&2
        exit 1
    fi

    target_bin="$(_acfs_doctor_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$TARGET_HOME" 2>/dev/null || true)"
    [[ -n "$target_bin" ]] || target_bin="$TARGET_HOME/.local/bin"
    target_path="$target_bin:$TARGET_HOME/.local/bin:$TARGET_HOME/.acfs/bin:$TARGET_HOME/.cargo/bin:$TARGET_HOME/.bun/bin:$TARGET_HOME/.atuin/bin:$TARGET_HOME/go/bin:$TARGET_HOME/google-cloud-sdk/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"

    # These repair locations belong to the invoking account. After re-exec,
    # helpers see the target identity and cannot distinguish foreign overrides
    # from that user's own configuration. Clear them only at the account switch.
    unset CLAUDE_CONFIG_DIR DATABASE_URL STORAGE_ROOT NTM_CONFIG XDG_CONFIG_HOME XDG_DATA_HOME \
        ACFS_AGY_MODEL ACFS_AGY_EFFORT

    # A root caller's API keys, account stores and launcher overrides cannot
    # establish whether the target account is ready. Rebuild its probe context
    # from the resolved identity and checkpoint, including on direct dispatch.
    local -a readiness_env=()
    if [[ "$_acfs_doctor_readiness_dispatch" == true ]]; then
        readiness_env=(-i ACFS_READINESS_ACCOUNT_HANDOFF=1 "USER=$TARGET_USER" "LOGNAME=$TARGET_USER")
    fi

    exec "$runuser_bin" -u "$TARGET_USER" -- "$env_bin" "${readiness_env[@]}" \
        HOME="$TARGET_HOME" \
        TARGET_USER="$TARGET_USER" \
        TARGET_HOME="$TARGET_HOME" \
        ACFS_HOME="${ACFS_HOME:-}" \
        ACFS_STATE_FILE="${ACFS_STATE_FILE:-}" \
        ACFS_SYSTEM_STATE_FILE="${ACFS_SYSTEM_STATE_FILE:-}" \
        ACFS_BIN_DIR="$target_bin" \
        PATH="$target_path" \
        "$bash_bin" "${BASH_SOURCE[0]}" "$@"
}

_acfs_doctor_reexec_as_target_if_root "$@"

unset _acfs_doctor_trusted_acfs_home
unset _acfs_doctor_script_acfs_home
unset _acfs_doctor_state_files
unset _acfs_doctor_state_file
unset _acfs_doctor_installed_state
unset _ACFS_DOCTOR_ENV_BIN_DIR
unset _ACFS_DOCTOR_ENV_TARGET_HOME
unset _ACFS_DOCTOR_ENV_TARGET_USER
unset _ACFS_DOCTOR_ENV_TARGET_USER_WAS_SET
unset _ACFS_DOCTOR_STATE_PATHS
unset _ACFS_DOCTOR_STATE_VALUES

ensure_path

# Readiness has its own audit/rehearsal implementation and needs no doctor UI,
# autofix state or generated checks. Dispatch only after identity resolution,
# the direct-root privilege drop and PATH setup above. Optional doctor modules
# can otherwise delay or abort both the audit and even rehearsal --help.
if [[ "$_acfs_doctor_readiness_dispatch" == true ]]; then
    shift
    _acfs_doctor_exec_readiness "$@"
    exit $?
fi
unset _acfs_doctor_readiness_dispatch

if command -v gum &>/dev/null; then
    HAS_GUM=true
fi

# Helper libraries may be installed beneath the target user's home. Keep every
# source operation below the direct-root re-exec boundary above.
_acfs_doctor_source_first "output.sh" || true
_acfs_doctor_source_first "progress.sh" || true
_acfs_doctor_source_first "gum_ui.sh" || true

# Source doctor_fix after target-home resolution so its autofix state and
# helper lookups cannot be steered by a stale caller ACFS_HOME.
_acfs_doctor_source_first "doctor_fix.sh" || true

# ============================================================
# Fix Suggestion Builder (bd-31ps.5.2)
# ============================================================
# Builds copy-pasteable fix suggestions that respect the current
# installation context, mode (vibe/safe), and pinned ref when known.
# ============================================================

# Return the saved members of a phase as an installer's --only list. Read
# the deployed index in a subshell so its global arrays stay out of Doctor.
_doctor_selected_phase_modules() (
    local index module
    local -a members=()
    index="$(_acfs_doctor_find_project_path scripts/generated/manifest_index.sh)" || return 1
    # shellcheck source=../generated/manifest_index.sh
    source "$index" || return 1
    for module in "${ACFS_STATE_SELECTED_MODULES[@]}"; do
        [[ -n "${ACFS_MODULE_PHASE[$module]:-}" ]] || return 1
        if [[ "${ACFS_MODULE_PHASE[$module]}" == "$1" ]]; then
            members+=("$module")
        fi
    done
    local IFS=,
    printf '%s' "${members[*]}"
)

# Build a fix suggestion command for a given module
# Usage: build_fix_suggestion <module_id> [--phase <phase_num>]
# Returns: A copy-pasteable install command
build_fix_suggestion() {
    local module_id="$1"
    shift
    local phase_value=""

    # Parse optional --phase argument
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --phase)
                [[ $# -ge 2 ]] || break
                phase_value="$2"
                shift 2
                ;;
            *)
                shift
                ;;
        esac
    done

    # Base URL
    local install_url="https://agent-flywheel.com/install"
    local install_url_q=""

    # Build flags based on current state
    local flags=""
    local -a flag_args=(--yes --force-reinstall)

    # Add mode flag (vibe is default, but explicit is clearer)
    local mode="${ACFS_MODE:-vibe}"
    mode="$(_acfs_doctor_normalize_mode "$mode" 2>/dev/null || true)"
    flag_args+=(--mode "${mode:-vibe}")

    [[ -z "${DOCTOR_SELECTION_ERROR:-}" && "${ACFS_STATE_SELECTION_MODE:-}" != invalid ]] || return 1
    if [[ "${ACFS_STATE_SELECTION_MODE:-legacy}" == scoped ]]; then
        # A repair names only the diagnosed modules. A new --only root would
        # otherwise add omitted prerequisites, and --only-phase would select
        # omitted peers. These flags also work with older pinned installers.
        if [[ -n "$phase_value" ]]; then
            module_id="$(_doctor_selected_phase_modules "$phase_value")" || return 1
        else
            state_module_is_selected "$module_id" || return 0
        fi
        [[ -n "$module_id" ]] || return 0
        flag_args+=(--only "$module_id" --no-deps)
    elif [[ -n "$phase_value" ]]; then
        flag_args+=(--only-phase "$phase_value")
    elif [[ -n "$module_id" ]]; then
        flag_args+=(--only "$module_id")
    fi

    # Bind the repair to the installation Doctor actually checked. A copied
    # command may run in a fresh or administrative shell with unrelated exported
    # hints; the installer's side of the pipeline must carry the resolved target
    # and exact checkpoint rather than rediscovering another account or scope.
    local target_user="${TARGET_USER:-}"
    local target_home=""
    local runtime_dir=""
    local bin_dir=""
    local state_file="${DOCTOR_SELECTION_STATE_FILE:-${ACFS_STATE_FILE:-}}"
    local environment=""
    local -a environment_args=()
    [[ "$target_user" =~ ^[a-z_][a-z0-9._-]*$ ]] || return 1
    _acfs_doctor_assign_abs_nonroot_path target_home "${TARGET_HOME:-}" || return 1
    if [[ -z "$state_file" ]]; then
        state_file="$(_acfs_doctor_find_project_path "state.json" 2>/dev/null || true)"
    fi
    [[ -n "$state_file" ]] || state_file="$target_home/.acfs/state.json"
    _acfs_doctor_assign_abs_nonroot_path state_file "$state_file" || return 1
    # The installer supports custom runtime roots. Preserve Doctor's resolved
    # runtime while applying the same cross-account path rejection as bin
    # destinations: a runtime used only as a foreign source must not relocate
    # the target installation when the suggestion is executed.
    runtime_dir="$(_acfs_doctor_validate_bin_dir_for_home "${ACFS_HOME:-}" "$target_home" 2>/dev/null || true)"
    [[ -n "$runtime_dir" ]] || runtime_dir="$target_home/.acfs"
    bin_dir="$(_acfs_doctor_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$target_home" 2>/dev/null || true)"
    [[ -n "$bin_dir" ]] || bin_dir="$target_home/.local/bin"
    environment_args=(
        "TARGET_USER=$target_user"
        "TARGET_HOME=$target_home"
        "ACFS_HOME=$runtime_dir"
        "ACFS_STATE_FILE=$state_file"
        "ACFS_BIN_DIR=$bin_dir"
        # Match the source fetched above even in a shell configured for a fork.
        "ACFS_REPO_OWNER=Dicklesworthstone"
        "ACFS_REPO_NAME=agentic_coding_flywheel_setup"
        # Let --ref select the installer's normal checksum policy. An unrelated
        # inherited override would otherwise be treated as an explicit pin.
        "ACFS_CHECKSUMS_REF="
    )

    # Use the source captured with the accepted target and module selection.
    # The checkpoint can be atomically replaced while diagnostics are running.
    local pinned_ref=""
    if [[ -n "${DOCTOR_SELECTION_STATE_FILE:-}" ]]; then
        pinned_ref="$(_acfs_doctor_normalize_ref "${DOCTOR_SELECTION_REPAIR_REF:-}" 2>/dev/null || true)"
        if [[ -n "$pinned_ref" && "$pinned_ref" != main ]]; then
            install_url="https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/${pinned_ref}/install.sh"
        fi
    fi
    # Also bind the default explicitly: otherwise an inherited ACFS_REF in the
    # shell running the command can change the source after the initial fetch.
    flag_args+=(--ref "${pinned_ref:-main}")

    printf -v flags '%q ' "${flag_args[@]}"
    flags="${flags% }"
    printf -v install_url_q '%q' "$install_url"
    printf -v environment '%q ' "${environment_args[@]}"

    printf 'curl -fsSL %s | env %sbash -s -- %s\n' "$install_url_q" "$environment" "$flags"
}

# Shorthand for common fix patterns
fix_for_module() {
    local module_id="$1"
    build_fix_suggestion "$module_id"
}

fix_for_phase() {
    local phase_num="$1"
    build_fix_suggestion "" --phase "$phase_num"
}

agent_mail_doctor_check_json() {
    local description="Agent Mail doctor check"
    local result=""
    local am_bin=""

    am_bin="$(doctor_agent_mail_cli_path 2>/dev/null || true)"
    [[ -n "$am_bin" ]] || return 1

    local exit_status=0
    if [[ $# -gt 0 ]]; then
        result="$(run_with_timeout "$DEEP_CHECK_TIMEOUT" "$description" "$am_bin" doctor check --json "$1")" || exit_status=$?
    else
        result="$(run_with_timeout "$DEEP_CHECK_TIMEOUT" "$description" "$am_bin" doctor check --json)" || exit_status=$?
    fi

    if [[ $exit_status -ne 0 ]] || [[ -z "$result" ]] || [[ "$result" == "TIMEOUT" ]]; then
        return 1
    fi

    printf '%s' "$result"
}

agent_mail_doctor_is_healthy() {
    local doctor_json="${1:-}"

    [[ -n "$doctor_json" ]] || return 1

    if command -v jq &>/dev/null; then
        [[ "$(printf '%s' "$doctor_json" | jq -r '.healthy // false' 2>/dev/null)" == "true" ]]
        return $?
    fi

    printf '%s' "$doctor_json" | grep -q '"healthy"[[:space:]]*:[[:space:]]*true'
}

agent_mail_doctor_summary() {
    local doctor_json="${1:-}"
    local summary=""

    [[ -n "$doctor_json" ]] || return 1

    if command -v jq &>/dev/null; then
        summary="$(printf '%s' "$doctor_json" | jq -r '
            [
                .checks[]?
                | select(.status == "fail")
                | "\(.check): \(.detail)"
            ] | join("; ")
        ' 2>/dev/null || true)"
        if [[ -n "$summary" ]]; then
            printf '%s' "$summary"
            return 0
        fi

        summary="$(printf '%s' "$doctor_json" | jq -r '
            [
                .checks[]?
                | select(.status == "warn")
                | "\(.check): \(.detail)"
            ] | join("; ")
        ' 2>/dev/null || true)"
        if [[ -n "$summary" ]]; then
            printf '%s' "$summary"
            return 0
        fi
    fi

    if printf '%s' "$doctor_json" | grep -q '"healthy"[[:space:]]*:[[:space:]]*false'; then
        printf '%s' "doctor check reported unhealthy state"
        return 0
    fi

    return 1
}

# ============================================================
# Manifest-Derived Checks (bd-31ps.5.1)
# ============================================================
# Source generated doctor_checks.sh to get MANIFEST_CHECKS array.
# This provides comprehensive manifest-driven verification for tools
# not already covered by the bespoke check functions below.
# ============================================================
MANIFEST_CHECKS_LOADED=false

# Source at top level (not inside a function) because doctor_checks.sh uses
# "declare -a MANIFEST_CHECKS=(...)" which bash scopes as local inside a
# function.  Top-level sourcing keeps the array globally visible.
_MANIFEST_CHECKS_FILE=""
_MANIFEST_CHECKS_FILE="$(_acfs_doctor_find_project_path "scripts/generated/doctor_checks.sh" 2>/dev/null || true)"

if [[ -n "$_MANIFEST_CHECKS_FILE" ]]; then
    # Save shell options and PATH before sourcing: doctor_checks.sh sets
    # -euo pipefail, and its generated header exports root's PATH. Leaked here,
    # that PATH hid every per-user tool from the helpers dispatched below
    # (swarm doctor reported am/br/ntm unavailable). ensure_path already chose
    # this process's PATH, the privileged one for root.
    # Read each option in this shell. Capturing `set +o` in a command
    # substitution can lose errexit, and replaying its text requires eval.
    _MANIFEST_SAVED_OPTS=()
    while IFS= read -r _MANIFEST_OPTION; do
        if [[ -o "$_MANIFEST_OPTION" ]]; then
            _MANIFEST_SAVED_OPTS+=(-o "$_MANIFEST_OPTION")
        else
            _MANIFEST_SAVED_OPTS+=(+o "$_MANIFEST_OPTION")
        fi
    done < <(compgen -A setopt)
    _MANIFEST_SAVED_PATH="$PATH"

    # shellcheck source=/dev/null
    if source "$_MANIFEST_CHECKS_FILE" 2>/dev/null; then
        MANIFEST_CHECKS_LOADED=true
    fi

    # Restore original shell options and PATH
    for ((_MANIFEST_OPTION_INDEX = 0; _MANIFEST_OPTION_INDEX < ${#_MANIFEST_SAVED_OPTS[@]}; _MANIFEST_OPTION_INDEX += 2)); do
        set "${_MANIFEST_SAVED_OPTS[_MANIFEST_OPTION_INDEX]}" "${_MANIFEST_SAVED_OPTS[_MANIFEST_OPTION_INDEX + 1]}"
    done
    export PATH="$_MANIFEST_SAVED_PATH"
    unset _MANIFEST_SAVED_OPTS _MANIFEST_SAVED_PATH _MANIFEST_OPTION _MANIFEST_OPTION_INDEX
fi
unset _MANIFEST_CHECKS_FILE

# Colors (fallback if gum_ui not loaded)
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
NC='\033[0m'

# Color scheme (Catppuccin Mocha)
ACFS_PRIMARY="${ACFS_PRIMARY:-#89b4fa}"
ACFS_SUCCESS="${ACFS_SUCCESS:-#a6e3a1}"
ACFS_WARNING="${ACFS_WARNING:-#f9e2af}"
ACFS_ERROR="${ACFS_ERROR:-#f38ba8}"
ACFS_MUTED="${ACFS_MUTED:-#6c7086}"
ACFS_ACCENT="${ACFS_ACCENT:-#cba6f7}"
ACFS_TEAL="${ACFS_TEAL:-#94e2d5}"

# Counters
PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0
QUIET_MODE=false

# Skipped tools data (bead qup)
declare -ga SKIPPED_TOOLS_DATA=()

# Output modes
JSON_MODE=false
JSON_CHECKS=()

# Deep mode - run functional tests beyond binary existence
# Related: agentic_coding_flywheel_setup-01s
DEEP_MODE=false

# Fix mode - automatically apply safe fixes
# Related: bd-31ps.6.2
FIX_MODE=false
DRY_RUN_MODE=false
# Options forwarded verbatim to run_doctor_fix (--yes, --prompt, --only ...).
declare -ga FIX_ARGS=()
declare -ga DOCTOR_FIX_OBSERVED_IDS=()
declare -ga DOCTOR_FIX_PENDING_IDS=()
declare -ga DOCTOR_FIX_PENDING_STATUSES=()
declare -ga DOCTOR_FIX_PENDING_HINTS=()
DOCTOR_FIX_SCOPED=false

# Caching for deep checks - skip slow operations that recently passed
# Related: agentic_coding_flywheel_setup-lz1
NO_CACHE=false
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/acfs/doctor"
CACHE_TTL=300  # 5 minutes

# Per-check timeout (prevents indefinite hangs)
# Related: agentic_coding_flywheel_setup-lz1
DEEP_CHECK_TIMEOUT=15  # seconds
DOCTOR_VERSION_TIMEOUT="${DOCTOR_VERSION_TIMEOUT:-2}"

# Print `acfs` CLI help (only used when this script is installed as the `acfs` entrypoint).
print_acfs_help() {
    echo "ACFS - Agentic Coding Flywheel Setup"
    echo ""
    echo "Usage: acfs <command> [options]"
    echo ""
    echo "Commands:"
    echo "  doctor [options]    Check system health and tool status"
    echo "    --json            Output results as JSON"
    echo "    --deep            Run functional tests (auth, connections)"
    echo "  info [options]      Quick system overview (terminal/json/html)"
    echo "  status [options]    Quick one-line health summary"
    echo "  rescue [options]    Read-only first-run recovery advisor"
    echo "  capacity [options]  Estimate safe/recommended agent counts"
    echo "  policy-lint         Lint AGENTS/templates/docs for policy drift"
    echo "  credential-preflight Read-only credential exposure preflight"
    echo "  agent-readiness     Agent CLI, auth file and CAAM profile readiness (--json;"
    echo "                      --rehearse plans isolated profile checks, --run executes)"
    echo "  swarm plan          Queue-aware launch advisor"
    echo "  swarm launch        Explicit admission-checked native agent startup"
    echo "  swarm status        Local swarm/coordination JSON snapshot"
    echo "  swarm doctor        Pre-swarm coordination preflight"
    echo "  swarm simulate      Dry-run 10/25/50 logical-agent harness"
    echo "  swarm assign        Role-aware Beads assignment planner"
    echo "  swarm convergence   Epic success-criteria convergence audit"
    echo "  swarm calibration   Artifact-backed capacity calibration report"
    echo "  swarm inventory     Host inventory, placement, and approved fleet probes"
    echo "  swarm packet        Render per-agent startup packets"
    echo "  provisioning-packet Validate/render provider provisioning packet JSON"
    echo "  installer-cache     Build a verified installer entrypoint cache"
    echo "  coordinate doctor   Alias for swarm doctor"
    echo "  cheatsheet          Command reference (aliases, shortcuts)"
    echo "  changelog [options] Show recent project changes"
    echo "  export-config       Export config for backup/migration"
    echo "  continue [options]  View installation/upgrade progress"
    echo "  dashboard <command> Generate/view a static HTML dashboard (alias: dash)"
    echo "  landing-plane       Read-only end-of-session closeout checklist (alias: land)"
    echo "  provenance          Read-only installed-tool provenance ledger (JSON)"
    echo "  notifications <cmd> Push notifications: enable|disable|test|status|topic|agents|set-server"
    echo "  newproj <name>      Create new project with git, br, claude settings"
    echo "  agents <command>    Manage the flywheel agent guide (ACFS-owned)"
    echo "    update            Regenerate ~/.acfs/docs/flywheel-agent-guide.md"
    echo "    install <target>  Explicitly deploy the guide (never overwrites):"
    echo "                      --codex-global | --workspace | --root |"
    echo "                      --project DIR | --to PATH"
    echo "    path              Print the canonical guide path"
    echo "  undo [--list|ID]    Revert a change recorded by doctor --fix"
    echo "  update [options]    Update ACFS tools to latest versions"
    echo "  hold <tool> --reason \"why\" [--version X] [--expiry DATE]"
    echo "                      Pin one tool out of updates (owner/reason/expiry recorded)"
    echo "  unhold <tool>       Release a version hold"
    echo "  holds               List version holds (also shown in doctor/update output)"
    echo "  services            Manage Agent Mail, CM, and CASS daemons"
    echo "  services-setup      Configure AI agents and cloud services"
    echo "  session <command>   Export/import/share agent sessions"
    echo "  support-bundle      Collect diagnostic data for troubleshooting"
    echo "  version             Show ACFS version"
    echo "  help                Show this help message"
}

resolve_session_lib() {
    local session_script=""
    session_script="$(_acfs_doctor_find_lib_script "session.sh" 2>/dev/null || true)"
    if [[ -n "$session_script" ]]; then
        echo "$session_script"
        return 0
    fi
    return 1
}

print_session_help() {
    echo "Usage: acfs session <command> [options]"
    echo ""
    echo "Commands:"
    echo "  list [--json] [--days N] [--agent NAME] [--limit N]"
    echo "  export <session_path> [--format json|markdown] [--no-sanitize] [--output FILE]"
    echo "    Archive identity: --source-id ID --conversation-id ID [--agent NAME]"
    echo "    Archive location: [--cass-db FILE] [--cass-data-dir DIR]"
    echo "  recent [--workspace PATH] [--format json|markdown] [--cass-db FILE] [--cass-data-dir DIR]"
    echo "  import <file.json> [--dry-run]"
    echo "  convert <native_session_file> --from <claude-code|codex|gemini> --to <claude-code|codex|gemini> [--workspace PATH] [--session-id ID] [--dry-run]"
    echo "  show <id> [--format json|markdown|summary]"
    echo "  list-imported"
    echo ""
    echo "Examples:"
    echo "  acfs session list --days 7"
    echo "  acfs session export ~/.codex/sessions/.../abc.jsonl --output session.json"
    echo "  acfs session export /remote/session.jsonl --source-id workstation --conversation-id 42 --output session.json"
    echo "  acfs session convert ~/.codex/sessions/.../abc.jsonl --from codex --to claude-code --workspace /data/projects/foo"
    echo "  acfs session recent --workspace /data/projects/foo"
    echo "  acfs session import session.json --dry-run"
}

acfs_session_recent() {
    local workspace
    workspace="$(pwd)"
    local format="json"
    local -a archive_options=()

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --workspace)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --workspace requires a path" >&2
                    return 1
                fi
                workspace="$2"
                shift 2
                ;;
            --format)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --format requires a value (json or markdown)" >&2
                    return 1
                fi
                format="$2"
                shift 2
                ;;
            --cass-db|--cass-data-dir)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: $1 requires a path" >&2
                    return 1
                fi
                archive_options+=("$1" "$2")
                shift 2
                ;;
            *)
                echo "Error: unexpected argument for 'acfs session recent': $1" >&2
                echo "Usage: acfs session recent [--workspace PATH] [--format json|markdown] [--cass-db FILE] [--cass-data-dir DIR]" >&2
                return 1
                ;;
        esac
    done

    export_recent_session "$workspace" "$format" "${archive_options[@]}"
}

acfs_session_main() {
    local session_lib
    session_lib="$(resolve_session_lib)" || {
        echo "Error: session.sh not found. Re-run the ACFS installer." >&2
        return 1
    }

    # shellcheck source=/dev/null
    source "$session_lib"

    local subcmd="${1:-}"
    case "$subcmd" in
        help|-h|--help|"")
            print_session_help
            return 0
            ;;
    esac

    # A help request anywhere wins (#484): `acfs session export FILE --help`
    # must print usage, not run the export.
    local arg=""
    for arg in "${@:2}"; do
        case "$arg" in
            -h|--help)
                print_session_help
                return 0
                ;;
        esac
    done

    if ! check_session_deps; then
        return 1
    fi

    case "$subcmd" in
        list)
            shift
            list_sessions "$@"
            ;;
        export)
            shift
            export_session "$@"
            ;;
        recent)
            shift
            acfs_session_recent "$@"
            ;;
        import)
            shift
            import_session "$@"
            ;;
        convert)
            shift
            convert_session_native "$@"
            ;;
        show)
            shift
            show_session "$@"
            ;;
        list-imported)
            shift
            list_imported_sessions "$@"
            ;;
        *)
            echo "Unknown session command: $subcmd" >&2
            print_session_help
            return 1
            ;;
    esac
}

# Print a section header only in human output mode.
section() {
    if [[ "$JSON_MODE" != "true" ]]; then
        if [[ "$HAS_GUM" == "true" ]]; then
            echo ""
            gum style \
                --foreground "$ACFS_PRIMARY" \
                --bold \
                --border-foreground "$ACFS_MUTED" \
                --border normal \
                --padding "0 2" \
                --margin "0 0 1 0" \
                "󰋊 $1"
        else
            echo ""
            printf "${CYAN}━━━ %s ━━━${NC}\n" "$1"
        fi
    fi
}

# Print a blank line only in human output mode.
blank_line() {
    if [[ "$JSON_MODE" != "true" ]]; then
        echo ""
    fi
}

# Escape a string for safe inclusion in JSON (without surrounding quotes).
json_escape() {
    local s="${1:-}"
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    s=${s//$'\n'/\\n}
    s=${s//$'\r'/\\r}
    s=${s//$'\t'/\\t}
    # Strip any remaining raw control bytes (e.g. ANSI escapes that a tool
    # emits in its --version output). JSON forbids literal U+0000-U+001F inside
    # strings, so leaving them in would make jq/consumers reject the output.
    # The escaped \n, \r and \t above are now backslash sequences, not control
    # bytes, so the ranges below deliberately exclude 0x09/0x0A/0x0D.
    s=$(printf '%s' "$s" | LC_ALL=C tr -d '\000-\010\013\014\016-\037') || true
    printf '%s' "$s"
}

# ============================================================
# Timeout and Caching Helpers (bead lz1)
# ============================================================

# Retain a guardian until timeout's kill escalation. Monitoring the command
# directly is insufficient: a wrapper can exit on TERM while its descendants
# keep running and keep a captured output pipe open.
_acfs_doctor_run_bounded() {
    (( $# >= 3 )) || return 1
    local timeout_bin="$1" timeout_secs="$2"
    local bash_bin="" sleep_bin=""
    shift 2

    # A missing timeout or a zero/option-like duration must never turn a
    # diagnostic into an unbounded command. Version checks reach this helper
    # even on partially installed hosts where coreutils may be unavailable.
    [[ -n "$timeout_bin" ]] || return 127
    [[ "$timeout_secs" =~ ^[0-9]+([.][0-9]+)?$ && "$timeout_secs" =~ [1-9] ]] || return 2
    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null)" || return 127
    sleep_bin="$(_acfs_doctor_system_binary_path sleep 2>/dev/null)" || return 127

    # -p prevents BASH_ENV and imported shell functions from changing the
    # guardian. The command's argv remains data, and it keeps its environment.
    "$timeout_bin" -k 5 -- "$timeout_secs" "$bash_bin" --noprofile --norc -p -c '
        set +e
        set +m
        guardian_sleep=$1
        shift
        trap '\''trap "" HUP INT QUIT TERM; while :; do "$guardian_sleep" 1; done'\'' HUP INT QUIT TERM
        "$@" &
        probe_pid=$!
        probe_status=0
        wait "$probe_pid" || probe_status=$?
        exit "$probe_status"
    ' _ "$sleep_bin" "$@" </dev/null
}

# Run a command with timeout, returning special status for timeout
# Usage: run_with_timeout <timeout_seconds> <description> <command> [args...]
# Returns: 0=success, 124=timeout, other=command exit code
# Output: Command stdout (or "TIMEOUT" on timeout)
run_with_timeout() {
    local timeout_secs="$1"
    local description="$2"
    shift 2

    local result timeout_bin=""
    local status=0
    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null)" || return 127
    result=$(_acfs_doctor_run_bounded "$timeout_bin" "$timeout_secs" "$@" 2>&1) || status=$?

    if ((status == 124)); then
        echo "TIMEOUT"
        if [[ "$JSON_MODE" != "true" ]]; then
            # Log timeout warning (non-fatal)
            if [[ "$HAS_GUM" == "true" ]]; then
                gum style --foreground "$ACFS_MUTED" "    ⏱ $description timed out after ${timeout_secs}s" >&2
            else
                echo -e "    ${YELLOW}⏱ $description timed out after ${timeout_secs}s${NC}" >&2
            fi
        fi
        return 124
    fi

    echo "$result"
    return $status
}

# True when the given zshrc actively sources ~/.acfs/zsh/acfs.zshrc
# (comments mentioning it don't count). Mirrors
# doctor_fix_file_has_active_acfs_zshrc_source in doctor_fix.sh.
_acfs_doctor_zshrc_sources_acfs() {
    local file="${1:-}"
    [[ -f "$file" ]] || return 1
    if [[ -n "${_acfs_doctor_custom_root:-}" ]]; then
        acfs_zsh_custom_loader_active "$file" "$_acfs_doctor_custom_root" "$_acfs_doctor_custom_home"
        return $?
    fi
    awk '
        /^[[:space:]]*#/ { next }
        /(^|[[:space:];&|])(source|\.)[[:space:]]+.*\.acfs\/zsh\/acfs\.zshrc/ { found=1; exit }
        END { exit(found ? 0 : 1) }
    ' "$file" 2>/dev/null
}

# Arch-family detection for fix hints (cached after first call).
# ACFS_DISTRO_FAMILY is authoritative when the installer exported it;
# otherwise fall back to /etc/os-release (arch, arch-likes, omarchy).
_acfs_doctor_is_arch_family() {
    if [[ -z "${_ACFS_DOCTOR_IS_ARCH_FAMILY:-}" ]]; then
        _ACFS_DOCTOR_IS_ARCH_FAMILY="false"
        if [[ "${ACFS_DISTRO_FAMILY:-}" == "arch" ]]; then
            _ACFS_DOCTOR_IS_ARCH_FAMILY="true"
        elif [[ -r /etc/os-release ]] && grep -Eq '^(ID_LIKE=.*arch|ID="?(arch|omarchy)"?$)' /etc/os-release 2>/dev/null; then
            _ACFS_DOCTOR_IS_ARCH_FAMILY="true"
        fi
    fi
    [[ "$_ACFS_DOCTOR_IS_ARCH_FAMILY" == "true" ]]
}

# The distro family this doctor run evaluates modules against (#385).
# Uses the installer's verdict when it exported one, otherwise re-derives it
# from /etc/os-release exactly as install.sh does.
_acfs_doctor_distro_family() {
    if [[ -n "${ACFS_DISTRO_FAMILY:-}" ]]; then
        printf '%s' "$ACFS_DISTRO_FAMILY"
    elif _acfs_doctor_is_arch_family; then
        printf 'arch'
    else
        printf 'ubuntu'
    fi
}

# Does a manifest module apply to this distro family? (#385)
#
# Reads the generated ACFS_MODULE_FAMILIES map, which carries the manifest's
# `families` key. A module with no entry applies everywhere, so an older
# generated index (or a manifest that declares nothing) leaves every check
# exactly as it was.
_acfs_doctor_module_applies_to_family() {
    local module_id="$1"
    local families=""
    local family=""
    local candidate=""

    declare -p ACFS_MODULE_FAMILIES >/dev/null 2>&1 || return 0
    families="${ACFS_MODULE_FAMILIES[$module_id]:-}"
    [[ -n "$families" ]] || return 0

    family="$(_acfs_doctor_distro_family)"
    for candidate in $families; do
        [[ "$candidate" == "$family" ]] && return 0
    done
    return 1
}

# Emit a distro-appropriate package install hint.
# Usage: doctor_pkg_install_hint <apt-package> [pacman-package]
# The pacman package name defaults to the apt name; pass the second arg when
# they differ (golang-go/go, gh/github-cli, postgresql-client/postgresql).
doctor_pkg_install_hint() {
    local apt_pkg="$1"
    local pacman_pkg="${2:-$1}"
    if _acfs_doctor_is_arch_family; then
        printf 'sudo pacman -S --needed %s' "$pacman_pkg"
    else
        printf 'sudo apt install %s' "$apt_pkg"
    fi
}

# SSH server hints (#477). Arch packages the server as `openssh` and names the
# unit sshd.service; Debian/Ubuntu use openssh-server and ssh.service.
doctor_ssh_server_install_hint() {
    if _acfs_doctor_is_arch_family; then
        printf 'sudo pacman -S --needed openssh && sudo systemctl enable --now sshd'
    else
        printf 'sudo apt-get -o DPkg::Lock::Timeout=120 install -y openssh-server && sudo systemctl enable --now ssh'
    fi
}

doctor_ssh_server_start_hint() {
    if _acfs_doctor_is_arch_family; then
        printf 'sudo systemctl enable --now sshd'
    else
        printf 'sudo systemctl enable --now ssh'
    fi
}

# Tailscale install hint (#477). The network.tailscale module installs from
# Tailscale's Ubuntu apt repository and refuses non-apt systems, so a reinstall
# command would only print that refusal on Arch; give the pacman route there.
doctor_tailscale_install_hint() {
    if _acfs_doctor_is_arch_family; then
        printf 'sudo pacman -S --needed tailscale && sudo systemctl enable --now tailscaled'
    else
        fix_for_module network.tailscale
    fi
}

# Cache entries are scoped by the runtime home so that e.g. root running
# doctor for different TARGET_USERs (or for itself and a target user) never
# reads another user's cached verdicts (gh_auth etc.).
_doctor_cache_scope_suffix() {
    if [[ -z "${_DOCTOR_CACHE_SCOPE:-}" ]]; then
        local scope_home=""
        scope_home="$(doctor_runtime_home 2>/dev/null || true)"
        [[ -n "$scope_home" ]] || scope_home="${HOME:-/}"
        _DOCTOR_CACHE_SCOPE="$(printf '%s' "$scope_home" | cksum 2>/dev/null | awk '{print $1}')"
        [[ -n "$_DOCTOR_CACHE_SCOPE" ]] || _DOCTOR_CACHE_SCOPE="0"
    fi
    printf '%s' "$_DOCTOR_CACHE_SCOPE"
}

# Store a successful check result in cache
# Usage: cache_result <key> <value>
cache_result() {
    local key="$1"
    local value="$2"

    # Skip if caching disabled
    [[ "$NO_CACHE" == "true" ]] && return 0

    local scoped_key="${key}.$(_doctor_cache_scope_suffix)"
    mkdir -p "$CACHE_DIR"
    # Write via temp + rename so a concurrent doctor run (or a crash) can
    # never leave a truncated cache entry for get_cached_result to trust.
    local tmp_file="$CACHE_DIR/.${scoped_key}.tmp.$$"
    if printf '%s\n' "$value" > "$tmp_file" 2>/dev/null; then
        mv -f "$tmp_file" "$CACHE_DIR/$scoped_key" 2>/dev/null || rm -f "$tmp_file" 2>/dev/null
    else
        rm -f "$tmp_file" 2>/dev/null
    fi
}

# Get a cached result if it exists and is fresh
# Usage: get_cached_result <key>
# Returns: 0 if cache hit, 1 if miss/expired
# Output: Cached value on hit
get_cached_result() {
    local key="$1"
    local cache_file="$CACHE_DIR/${key}.$(_doctor_cache_scope_suffix)"

    # Skip if caching disabled
    [[ "$NO_CACHE" == "true" ]] && return 1

    # Check if cache file exists
    [[ -f "$cache_file" ]] || return 1

    # Check cache age (compatible with both Linux and macOS)
    local file_mtime
    local current_time
    current_time=$(date +%s)

    # Try GNU stat first, fall back to BSD stat
    if file_mtime=$(stat -c %Y "$cache_file" 2>/dev/null); then
        : # GNU stat worked
    elif file_mtime=$(stat -f %m "$cache_file" 2>/dev/null); then
        : # BSD stat worked
    else
        return 1  # Can't determine age, cache miss
    fi

    local age=$((current_time - file_mtime))
    if ((age >= CACHE_TTL)); then
        return 1  # Cache expired
    fi

    cat "$cache_file"
    return 0
}

normalize_config_value() {
    local value="${1-}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"

    if [[ ${#value} -ge 2 ]]; then
        local first_char="${value:0:1}"
        local last_char="${value: -1}"
        if [[ ( "$first_char" == '"' && "$last_char" == '"' ) || ( "$first_char" == "'" && "$last_char" == "'" ) ]]; then
            value="${value:1:${#value}-2}"
            value="${value#"${value%%[![:space:]]*}"}"
            value="${value%"${value##*[![:space:]]}"}"
        fi
    fi

    printf '%s\n' "$value"
}

is_placeholder_secret() {
    local normalized
    normalized="$(normalize_config_value "${1-}")"
    normalized="${normalized,,}"

    case "$normalized" in
        your-token-here|your_token_here|your-token|your_token|your_api_key|your-api-key|your_github_token|your_openai_api_key|your_claude_token|your_vercel_token|your_supabase_access_token|your_cloudflare_api_token|your_gemini_api_key|your-gemini-api-key|your_google_api_key|your_project_id|your_project_location|replace-me|change-me|changeme|"<token>"|"<api-key>"|"<secret>")
            return 0
            ;;
    esac

    return 1
}

has_usable_secret() {
    local normalized
    normalized="$(normalize_config_value "${1-}")"
    [[ -n "${normalized//[[:space:]]/}" ]] && ! is_placeholder_secret "$normalized"
}

json_file_has_usable_jq_value() {
    local file_path="${1:-}"
    local jq_expr="${2:-}"
    local candidate=""

    [[ -s "$file_path" ]] || return 1
    [[ -n "$jq_expr" ]] || return 1
    command -v jq >/dev/null 2>&1 || return 1

    while IFS= read -r candidate; do
        if has_usable_secret "$candidate"; then
            return 0
        fi
    done < <(jq -r "$jq_expr" "$file_path" 2>/dev/null || true)

    return 1
}

json_file_has_usable_string_key() {
    local file_path="${1:-}"
    shift || true

    [[ -s "$file_path" ]] || return 1

    local key=""
    local regex=""
    local line=""
    for key in "$@"; do
        [[ -n "$key" ]] || continue
        regex="\"${key}\"[[:space:]]*:[[:space:]]*\"([^\"]+)\""
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" =~ $regex ]] && has_usable_secret "${BASH_REMATCH[1]}"; then
                return 0
            fi
        done < "$file_path"
    done

    return 1
}

strip_shell_inline_comment() {
    local value="${1-}"
    local quote=""
    local char=""
    local prev=""
    local i

    for (( i = 0; i < ${#value}; i++ )); do
        char="${value:i:1}"

        if [[ -n "$quote" ]]; then
            if [[ "$char" == "\\" ]]; then
                (( i += 1 ))
                continue
            fi
            if [[ "$char" == "$quote" ]]; then
                quote=""
            fi
            continue
        fi

        if [[ "$char" == '"' || "$char" == "'" ]]; then
            quote="$char"
            continue
        fi

        if [[ "$char" == "#" ]]; then
            if (( i == 0 )); then
                printf '%s\n' "${value:0:i}"
                return 0
            fi
            prev="${value:i-1:1}"
            case "$prev" in
                [[:space:]])
                    printf '%s\n' "${value:0:i}"
                    return 0
                    ;;
            esac
        fi
    done

    printf '%s\n' "$value"
}

read_configured_var_from_file() {
    local var_name="$1"
    local file_path="$2"
    [[ -f "$file_path" ]] || return 1

    local line=""
    local regex="^[[:space:]]*(export[[:space:]]+)?${var_name}[[:space:]]*=(.*)$"
    local configured_value=""
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        if [[ "$line" =~ $regex ]]; then
            local value="${BASH_REMATCH[2]}"
            value="$(strip_shell_inline_comment "$value")"
            value="$(normalize_config_value "$value")"
            configured_value="$value"
        fi
    done < "$file_path"

    if [[ -n "${configured_value//[[:space:]]/}" ]]; then
        printf '%s\n' "$configured_value"
        return 0
    fi

    return 1
}

get_configured_value() {
    local var_name="$1"
    shift

    local env_value="${!var_name-}"
    if [[ -n "${env_value//[[:space:]]/}" ]] && ! is_placeholder_secret "$env_value"; then
        normalize_config_value "$env_value"
        return 0
    fi

    local file_path=""
    local configured_value=""
    for file_path in "$@"; do
        configured_value="$(read_configured_var_from_file "$var_name" "$file_path" || true)"
        if [[ -n "${configured_value//[[:space:]]/}" ]] && ! is_placeholder_secret "$configured_value"; then
            printf '%s\n' "$configured_value"
            return 0
        fi
    done

    return 1
}

get_configured_secret() {
    local var_name="$1"
    shift

    local env_value="${!var_name-}"
    if has_usable_secret "$env_value"; then
        normalize_config_value "$env_value"
        return 0
    fi

    local file_path=""
    local configured_value=""
    for file_path in "$@"; do
        configured_value="$(read_configured_var_from_file "$var_name" "$file_path" || true)"
        if has_usable_secret "$configured_value"; then
            printf '%s\n' "$configured_value"
            return 0
        fi
    done

    return 1
}

configured_truthy_value() {
    local var_name="$1"
    shift

    local configured_value=""
    configured_value="$(get_configured_value "$var_name" "$@" || true)"
    case "${configured_value,,}" in
        1|true|yes|on)
            return 0
            ;;
    esac

    return 1
}

doctor_runtime_home() {
    local resolved_home=""

    resolved_home="$(_acfs_doctor_sanitize_abs_nonroot_path "${TARGET_HOME:-}" 2>/dev/null || true)"
    if [[ -z "$resolved_home" ]]; then
        resolved_home="${_acfs_doctor_current_home:-}"
    fi

    if [[ -n "$resolved_home" ]] && [[ "$resolved_home" == /* ]] && [[ "$resolved_home" != "/" ]]; then
        printf '%s\n' "${resolved_home%/}"
    else
        printf '/root\n'
    fi
}

default_auth_config_files() {
    local auth_home=""
    auth_home="$(doctor_runtime_home)"
    printf '%s\n' \
        "$auth_home/.zshrc.local" \
        "$auth_home/.zshrc" \
        "$auth_home/.bashrc" \
        "$auth_home/.profile"
}

# Run a check with cache support
# Usage: check_with_cache <cache_key> <description> <command> [args...]
# Returns: Command exit status (0 = cache hit counts as success)
check_with_cache() {
    local cache_key="$1"
    local description="$2"
    shift 2

    # Try cache first
    local cached
    if cached=$(get_cached_result "$cache_key"); then
        echo "$cached (cached)"
        return 0
    fi

    # Run actual check with timeout
    local result
    local status
    result=$(run_with_timeout "$DEEP_CHECK_TIMEOUT" "$description" "$@")
    status=$?

    # Cache successful results
    if ((status == 0)); then
        cache_result "$cache_key" "$result"
    fi

    echo "$result"
    return $status
}

# Check with [?] (unknown) indicator for timeouts
# This variant of check() handles timeout status specially
# Usage: check_with_timeout_status <id> <label> <status> [details] [fix]
# status can be: pass, warn, fail, timeout
check_with_timeout_status() {
    local id="$1"
    local label="$2"
    local status="$3"
    local details="${4:-}"
    local fix="${5:-}"

    doctor_skip_unselected_check "$id" "$label" && return 0

    # Convert timeout to special handling
    if [[ "$status" == "timeout" ]]; then
        # Timeouts count as warnings for stats (unknown state, not failed)
        ((WARN_COUNT += 1))
        if [[ "$FIX_MODE" == "true" && "$DOCTOR_FIX_SCOPED" == "true" ]]; then
            DOCTOR_FIX_OBSERVED_IDS+=("$id")
        fi

        if [[ "$JSON_MODE" == "true" ]]; then
            local fix_json="null"
            if [[ -n "$fix" ]]; then
                fix_json="\"$(json_escape "$fix")\""
            fi
            JSON_CHECKS+=("{\"id\":\"$(json_escape "$id")\",\"label\":\"$(json_escape "$label")\",\"status\":\"timeout\",\"details\":\"$(json_escape "$details")\",\"fix\":$fix_json}")
            return 0
        fi

        # Display with [?] indicator
        if [[ "$HAS_GUM" == "true" ]]; then
            echo "  $(gum style --foreground "$ACFS_WARNING" --bold "? WAIT") $(gum style "$label")"
            if [[ -n "$fix" ]]; then
                echo "        $(gum style --foreground "$ACFS_MUTED" "Fix:") $(gum style --foreground "$ACFS_ACCENT" --italic "$fix")"
            fi
        else
            echo -e "  ${YELLOW}? WAIT${NC} $label"
            if [[ -n "$fix" ]]; then
                echo -e "        Fix: $fix"
            fi
        fi
        return 0
    fi

    # Delegate to standard check for other statuses
    check "$id" "$label" "$status" "$details" "$fix"
}

# Bind stable doctor IDs to the manifest module that owns the capability. The
# human-facing IDs predate the manifest (tool.bun, stack.ubs, util.tru, etc.), so
# a category-prefix comparison would silently skip selected tools. Unknown
# diagnostics stay active; platform and runtime integrity are not optional
# merely because an install selected fewer tools.
doctor_check_module_id() {
    local id="${1:-}"
    local module=""
    local entry=""
    local manifest_id=""
    local manifest_module=""
    case "$id" in
        identity.passwordless_sudo|identity.sudo|identity.acfs_sudo_policy) module=users.ubuntu ;;
        workspace.data_projects) module=base.filesystem ;;
        shell.zsh) module=shell.zsh ;;
        shell.login_shell) module=shell.login ;;
        shell.ohmyzsh|shell.p10k|shell.plugins.*|shell.acfs_sourced|config.acfs_zshrc|path.ordering)
            module=shell.omz ;;
        shell.lsd_or_eza|shell.fzf|shell.direnv|config.tmux|tool.tmux|tool.rg|tool.gh|tool.git_lfs|tool.rsync|tool.strace|tool.lsof|tool.dig|tool.nc|tool.zstd|tool.minisign|deep.tmux.*|deep.cloud.gh_auth)
            module=cli.modern ;;
        tool.bun|bun.global_bin_dir) module=lang.bun ;;
        tool.uv) module=lang.uv ;;
        tool.cargo) module=lang.rust ;;
        tool.go) module=lang.go ;;
        tool.sg) module=tools.ast_grep ;;
        shell.atuin_daemon) module=tools.atuin ;;
        agent.claude|agent.alias.cc|agent.path.claude|deep.agent.claude_auth)
            module=agents.claude ;;
        agent.codex|agent.alias.cod|deep.agent.codex_auth) module=agents.codex ;;
        agent.antigravity|agent.alias.agy|agent.alias.gmi|deep.agent.antigravity_auth)
            module=agents.antigravity ;;
        deep.agent.gemini_auth) module=agents.gemini ;;
        credential.source.claude|credential.source.codex|credential.source.antigravity|credential.source.gemini)
            module="agents.${id##*.}" ;;
        credential.source.vercel|credential.source.supabase|credential.source.wrangler)
            module="cloud.${id##*.}" ;;
        network.ssh_server|network.ssh_keepalive) module=network.ssh_keepalive ;;
        cloud.vault|deep.cloud.vault_*) module=tools.vault ;;
        cloud.postgres|deep.db.postgres_*) module=db.postgres18 ;;
        deep.cloud.wrangler_auth) module=cloud.wrangler ;;
        deep.cloud.supabase_auth) module=cloud.supabase ;;
        deep.cloud.vercel_auth) module=cloud.vercel ;;
        stack.ntm_policy) module=stack.ntm ;;
        stack.ubs) module=stack.ultimate_bug_scanner ;;
        stack.bv) module=stack.beads_viewer ;;
        symlink.am|services.binary_drift.agent_mail) module=stack.mcp_agent_mail ;;
        services.binary_drift.cm) module=stack.cm ;;
        services.binary_drift.cass) module=stack.cass ;;
        updates.nightly_runs) module=acfs.nightly ;;
        util.tru) module=utils.toon_rust ;;
        util.pt|deep.stack.pt) module=stack.process_triage ;;
        util.rust_proxy|util.rano|util.xf|util.mdwb|util.aadc|util.s2p|util.caut)
            module="utils.${id#util.}" ;;
        deep.stack.fsfs) module=stack.frankensearch ;;
        deep.stack.sbh) module=stack.storage_ballast_helper ;;
        deep.stack.casr) module=stack.cross_agent_session_resumer ;;
        deep.stack.dsr) module=stack.doodlestein_self_releaser ;;
        deep.stack.asb) module=stack.agent_settings_backup ;;
        deep.stack.ee) module=stack.eidetic_engine_cli ;;
        deep.stack.fmd) module=stack.franken_markdown ;;
        deep.stack.pi) module=stack.pi_agent_rust ;;
        deep.stack.pfr) module=stack.power_failure_resumer ;;
        deep.stack.rch|deep.stack.ru|deep.stack.pcr) module="${id#deep.}" ;;
        *)
            # Generated checks already carry their exact module ID, optionally
            # followed by a numeric check suffix. Require membership in the
            # loaded manifest instead of guessing from an arbitrary check ID.
            for entry in "${MANIFEST_CHECKS[@]}"; do
                manifest_id="${entry%%$'\t'*}"
                manifest_module="$manifest_id"
                [[ "$manifest_module" =~ ^(.+)\.[0-9]+$ ]] && manifest_module="${BASH_REMATCH[1]}"
                [[ "$manifest_id" == "$id" || "$manifest_module" == "$id" ]] || continue
                module="$manifest_module"
                break
            done
            ;;
    esac
    [[ -n "$module" ]] || return 1
    printf '%s\n' "$module"
}

# Read the installer's intended scope through the same versioned state parser
# used by updates. Do this after identity resolution and before any diagnostics
# or automatic repair. Optional-install failures in skipped_tools are not a
# selection policy and must never hide a selected tool's failure.
doctor_load_module_selection() {
    DOCTOR_SELECTION_ERROR=""
    DOCTOR_SELECTION_STATE_FILE=""
    DOCTOR_SELECTION_REPAIR_REF=""
    ACFS_STATE_SELECTION_MODE=invalid
    ACFS_STATE_SELECTED_MODULES=()
    local state_script=""
    local state_file=""
    local candidate=""
    local entry=""
    local module=""
    local default_state_file="${TARGET_HOME:+$TARGET_HOME/.acfs/state.json}"
    local -a expected_identity=("${TARGET_HOME:-}" "${TARGET_USER:-}")
    local -a known_modules=()

    state_script="$(_acfs_doctor_find_lib_script "state.sh" 2>/dev/null || true)"
    # shellcheck source=state.sh
    if [[ -z "$state_script" || ! -r "$state_script" ]] ||
       ! source "$state_script" >/dev/null ||
       ! declare -F state_load_module_selection >/dev/null ||
       ! declare -F state_module_is_selected >/dev/null; then
        DOCTOR_SELECTION_ERROR="The deployed state.sh cannot validate module selection; update the ACFS runtime before diagnosing or repairing it"
        return 1
    fi

    # An explicit checkpoint is the policy requested by the caller, even when
    # another installed state exists. Do not fall back from a missing or broken
    # custom file and accidentally diagnose/repair the default installation.
    state_file="${ACFS_STATE_FILE:-}"
    if [[ -z "$state_file" ]]; then
        # The checkpoint belongs to the resolved account, not the directory
        # containing this copy of the runtime. Inspect an existing canonical
        # entry even when it is a directory or dangling symlink: neither may
        # silently fall through to a system checkpoint or legacy full scope.
        if [[ -n "$default_state_file" && ( -e "$default_state_file" || -L "$default_state_file" ) ]]; then
            state_file="$default_state_file"
        else
            state_file="$(_acfs_doctor_find_project_path "state.json" 2>/dev/null || true)"
            if [[ -z "$state_file" ]]; then
                candidate="${ACFS_SYSTEM_STATE_FILE:-}"
                if [[ -n "$candidate" && ( -e "$candidate" || -L "$candidate" ) ]]; then
                    state_file="$candidate"
                fi
            fi
        fi
    fi
    [[ -n "$state_file" ]] || state_file="$default_state_file"
    # Match the updater's identity policy: historical canonical checkpoints
    # may omit identity, but conflicting explicit fields are always errors.
    # A custom, runtime-relative, or system fallback must identify both fields.
    if [[ -n "$default_state_file" && "$state_file" == "$default_state_file" ]]; then
        expected_identity+=(allow-legacy-identity)
    fi
    if ! state_load_module_selection "$state_file" "${expected_identity[@]}"; then
        DOCTOR_SELECTION_ERROR="Saved module selection is invalid, unreadable, or does not belong to the resolved target; no diagnostics or repairs were run. Restore a valid ACFS state file before continuing"
        return 1
    fi
    if [[ "$ACFS_STATE_SELECTION_MODE" == scoped ]]; then
        if [[ "$MANIFEST_CHECKS_LOADED" != true ]] ||
           ! declare -F state_validate_module_selection_catalog >/dev/null; then
            DOCTOR_SELECTION_ERROR="Cannot validate saved module selection against the deployed manifest; update the complete ACFS runtime before diagnosing or repairing it"
            return 1
        fi
        for entry in "${MANIFEST_CHECKS[@]}"; do
            module="${entry%%$'\t'*}"
            [[ "$module" =~ ^(.+)\.[0-9]+$ ]] && module="${BASH_REMATCH[1]}"
            known_modules+=("$module")
        done
        if ! state_validate_module_selection_catalog "${known_modules[@]}"; then
            DOCTOR_SELECTION_ERROR="Saved selection names modules absent from the deployed manifest, or the manifest is empty; no diagnostics or repairs were run. Restore matching ACFS state and runtime files"
            return 1
        fi
    fi
    # Scope and mode are one accepted installation policy. A saved safe-mode
    # checkpoint must not inherit vibe-mode sudo requirements from ambient
    # variables or a different installed checkpoint inspected during startup.
    if [[ -n "${ACFS_STATE_INSTALL_MODE:-}" ]]; then
        ACFS_MODE="$ACFS_STATE_INSTALL_MODE"
        export ACFS_MODE
    fi
    DOCTOR_SELECTION_STATE_FILE="$state_file"
    DOCTOR_SELECTION_REPAIR_REF="${ACFS_STATE_REPAIR_REF:-}"
}

# Return success only when this check was emitted as an intentional skip.
# Keep the original check ID so JSON consumers and scoped repair selectors see
# the same capability, with no misleading install hint or queued mutation.
doctor_skip_unselected_check() {
    local id="$1"
    local label="$2"
    local module=""
    local selected_status=0
    [[ "${ACFS_STATE_SELECTION_MODE:-legacy}" == scoped ]] || return 1
    module="$(doctor_check_module_id "$id")" || return 1
    state_module_is_selected "$module" || selected_status=$?
    if [[ "$selected_status" -eq 0 && "$id" == agent.alias.* ]]; then
        # Agent-only installs need their binaries, not an unselected zsh setup.
        module=shell.omz
        state_module_is_selected "$module" || selected_status=$?
    fi
    [[ "$selected_status" -eq 1 ]] || return 1
    check_skipped "$id" "$label" "not selected during installation ($module)"
    return 0
}

# Optional describes the manifest default, not an explicit installation request.
# A missing optional tool is still worth diagnosing when it belongs to the
# saved scope, and a failed --only request must affect Doctor's exit status.
# Legacy checkpoints retain the caller's historical warning/skip policy.
doctor_optional_failure_status() {
    local id="$1"
    local status="${2:-warn}"
    local module=""
    local requested=""

    if [[ "${ACFS_STATE_SELECTION_MODE:-legacy}" == scoped ]] \
        && module="$(doctor_check_module_id "$id")" \
        && state_module_is_selected "$module"; then
        status=warn
        for requested in "${ACFS_STATE_REQUESTED_MODULES[@]}"; do
            if [[ "$requested" == "$module" ]]; then
                status=fail
                break
            fi
        done
    fi
    printf '%s\n' "$status"
}

# Bespoke optional checks historically skip absent tools. Preserve that for
# legacy installs while providing a manifest-bound repair for selected tools.
check_missing_optional_command() {
    local id="$1"
    local label="$2"
    local status=""
    local module=""
    local fix=""

    doctor_skip_unselected_check "$id" "$label" && return 0
    status="$(doctor_optional_failure_status "$id" skip)"
    if [[ "$status" != skip ]]; then
        module="$(doctor_check_module_id "$id")" || return 1
        fix="$(fix_for_module "$module")"
        check "$id" "$label" "$status" "selected during installation but not installed" "$fix"
    else
        check "$id" "$label" skip "not installed (optional)"
    fi
}

# Check result helper
check() {
    local id="$1"
    local label="$2"
    local status="$3"
    local details="${4:-}"
    local fix="${5:-}"
    local repair_allowed="${6:-true}"

    doctor_skip_unselected_check "$id" "$label" && return 0

    case "$status" in
        pass) ((PASS_COUNT += 1)) ;;
        warn) ((WARN_COUNT += 1)) ;;
        fail) ((FAIL_COUNT += 1)) ;;
        skip) ((SKIP_COUNT += 1)) ;;
    esac

    if [[ "$JSON_MODE" == "true" ]]; then
        local fix_json="null"
        if [[ -n "$fix" ]]; then
            fix_json="\"$(json_escape "$fix")\""
        fi

        JSON_CHECKS+=("{\"id\":\"$(json_escape "$id")\",\"label\":\"$(json_escape "$label")\",\"status\":\"$(json_escape "$status")\",\"details\":\"$(json_escape "$details")\",\"fix\":$fix_json}")
    elif [[ "$HAS_GUM" == "true" ]]; then
        case "$status" in
            pass)
                echo "  $(gum style --foreground "$ACFS_SUCCESS" --bold "✓ PASS") $(gum style --foreground "$ACFS_TEAL" "$label")"
                ;;
            warn)
                echo "  $(gum style --foreground "$ACFS_WARNING" --bold "⚠ WARN") $(gum style "$label")"
                if [[ -n "$fix" ]]; then
                    echo "        $(gum style --foreground "$ACFS_MUTED" "Fix:") $(gum style --foreground "$ACFS_ACCENT" --italic "$fix")"
                fi
                ;;
            fail)
                echo "  $(gum style --foreground "$ACFS_ERROR" --bold "✖ FAIL") $(gum style "$label")"
                if [[ -n "$fix" ]]; then
                    echo "        $(gum style --foreground "$ACFS_MUTED" "Fix:") $(gum style --foreground "$ACFS_ACCENT" --italic "$fix")"
                fi
                ;;
            skip)
                echo "  $(gum style --foreground "$ACFS_MUTED" --bold "○ SKIP") $(gum style --foreground "$ACFS_MUTED" "$label")"
                local _skip_note="${details:-$fix}"
                if [[ -n "$_skip_note" ]]; then
                    echo "        $(gum style --foreground "$ACFS_MUTED" "Note:") $(gum style --foreground "$ACFS_MUTED" --italic "$_skip_note")"
                fi
                ;;
        esac
    else
        case "$status" in
            pass)
                echo -e "  ${GREEN}✓ PASS${NC} $label"
                ;;
            warn)
                echo -e "  ${YELLOW}⚠ WARN${NC} $label"
                if [[ -n "$fix" ]]; then
                    echo -e "        Fix: $fix"
                fi
                ;;
            fail)
                echo -e "  ${RED}✖ FAIL${NC} $label"
                if [[ -n "$fix" ]]; then
                    echo -e "        Fix: $fix"
                fi
                ;;
            skip)
                echo -e "  ${CYAN}○ SKIP${NC} $label"
                if [[ -n "$details" ]]; then
                    echo -e "        Note: $details"
                fi
                ;;
        esac
    fi

    # A scoped repair validates the entire selection against actual findings
    # before changing anything. Keep passing/skipped IDs too: selecting an
    # already healthy check is a valid no-op.
    if [[ "$FIX_MODE" == "true" && "$DOCTOR_FIX_SCOPED" == "true" ]]; then
        DOCTOR_FIX_OBSERVED_IDS+=("$id")
        if [[ "$status" != "pass" && "$status" != "skip" && "$repair_allowed" == "true" ]]; then
            DOCTOR_FIX_PENDING_IDS+=("$id")
            DOCTOR_FIX_PENDING_STATUSES+=("$status")
            DOCTOR_FIX_PENDING_HINTS+=("$fix")
        fi
        return 0
    fi

    # Dispatch fix if --fix mode is enabled
    if [[ "$FIX_MODE" == "true" && "$status" != "pass" && "$repair_allowed" == "true" ]]; then
        doctor_dispatch_fix "$id" "$status" "$fix"
    fi
    # A failed repair is reported in FIX_FAILED; continue diagnostics and
    # finalize the undo session even when the caller has errexit enabled.
    return 0
}

doctor_dispatch_fix() {
    local id="$1" status="$2" fix="${3:-}"
    if type -t dispatch_fix &>/dev/null; then
        local failures_before="${FIX_FAILED:-0}"
        local repair_status=0
        # Keep the dispatcher in this shell so counters and undo records
        # survive. Structured stdout must contain only the final report.
        if [[ "$JSON_MODE" == "true" ]]; then
            dispatch_fix "$id" "$status" "$fix" >&2 || repair_status=$?
        else
            dispatch_fix "$id" "$status" "$fix" || repair_status=$?
        fi
        if [[ "$repair_status" -ne 0 && "${FIX_FAILED:-0}" -eq "$failures_before" ]]; then
            FIX_FAILED=$((failures_before + 1))
            printf 'Error: repair failed for %s (exit %s)\n' "$id" "$repair_status" >&2
        fi
    fi
    return 0
}

doctor_binary_path() {
    local name="${1:-}"
    local runtime_home=""
    local primary_bin_dir=""
    local candidate=""
    local path_dir=""
    local sanitized_dir=""
    local -a candidates=()
    local -a path_entries=()

    [[ -n "$name" ]] || return 1
    case "$name" in
        .|..)
            return 1
            ;;
        *[!A-Za-z0-9._+-]*)
            return 1
            ;;
    esac

    runtime_home="$(doctor_runtime_home)"
    [[ -n "$runtime_home" ]] || return 1

    primary_bin_dir="$(_acfs_doctor_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$runtime_home" 2>/dev/null || true)"
    [[ -n "$primary_bin_dir" ]] || primary_bin_dir="$runtime_home/.local/bin"
    # Match the selected module's installed_check, including its target
    # account. A runnable system binary cannot attest to a missing runtime.
    if [[ "${ACFS_STATE_SELECTION_MODE:-}" == scoped && ( "$name" == bun || "$name" == uv ) ]] \
        && state_module_is_selected "lang.$name"; then
        local -a runtime_paths=("$runtime_home/.bun/bin/bun")
        if [[ "$name" == uv ]]; then
            runtime_paths=("$primary_bin_dir/uv" "$runtime_home/.local/bin/uv")
        fi
        for candidate in "${runtime_paths[@]}"; do
            [[ -f "$candidate" && -x "$candidate" ]] || continue
            printf '%s\n' "$candidate"
            return 0
        done
        return 1
    fi

    if [[ -n "${ACFS_HOME:-}" ]]; then
        candidates+=("$ACFS_HOME/bin/$name")
    fi
    candidates+=(
        "$primary_bin_dir/$name"
        "$runtime_home/.local/bin/$name"
        "$runtime_home/.acfs/bin/$name"
        "$runtime_home/.bun/bin/$name"
        "$runtime_home/.cargo/bin/$name"
        "$runtime_home/.atuin/bin/$name"
        "$runtime_home/.opencode/bin/$name"
        "$runtime_home/.grok/bin/$name"
        "$runtime_home/go/bin/$name"
        "$runtime_home/google-cloud-sdk/bin/$name"
        "$runtime_home/bin/$name"
        "/usr/local/bin/$name"
        "/usr/local/sbin/$name"
        "/usr/bin/$name"
        "/bin/$name"
        "/usr/sbin/$name"
        "/sbin/$name"
        "/snap/bin/$name"
    )

    for candidate in "${candidates[@]}"; do
        [[ -x "$candidate" ]] || continue
        printf '%s\n' "$candidate"
        return 0
    done

    IFS=':' read -r -a path_entries <<< "${PATH:-}"
    for path_dir in "${path_entries[@]}"; do
        sanitized_dir="$(_acfs_doctor_sanitize_abs_nonroot_path "$path_dir" 2>/dev/null || true)"
        [[ -n "$sanitized_dir" ]] || continue
        case "$sanitized_dir" in
            "$runtime_home"|"$runtime_home"/*)
                candidate="$sanitized_dir/$name"
                [[ -x "$candidate" ]] || continue
                printf '%s\n' "$candidate"
                return 0
                ;;
        esac
    done

    return 1
}


doctor_runtime_path() {
    local runtime_home=""
    local primary_bin_dir=""
    local current_path="${PATH:-}"
    local dir=""
    local seen_path=":"
    local path_prefix=""
    local -a path_entries=()

    runtime_home="$(doctor_runtime_home)"
    [[ -n "$runtime_home" ]] || return 1

    primary_bin_dir="$(_acfs_doctor_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$runtime_home" 2>/dev/null || true)"
    [[ -n "$primary_bin_dir" ]] || primary_bin_dir="$runtime_home/.local/bin"

    if [[ -n "${ACFS_HOME:-}" ]]; then
        path_entries+=("$ACFS_HOME/bin")
        seen_path="${seen_path}${ACFS_HOME}/bin:"
    fi

    for dir in \
        "$primary_bin_dir" \
        "$runtime_home/.local/bin" \
        "$runtime_home/.acfs/bin" \
        "$runtime_home/.bun/bin" \
        "$runtime_home/.cargo/bin" \
        "$runtime_home/.atuin/bin" \
        "$runtime_home/go/bin" \
        "$runtime_home/google-cloud-sdk/bin" \
        "/usr/local/sbin" \
        "/usr/local/bin" \
        "/usr/sbin" \
        "/usr/bin" \
        "/sbin" \
        "/bin" \
        "/snap/bin"; do
        case "$seen_path" in
            *":$dir:"*) ;;
            *)
                path_entries+=("$dir")
                seen_path="${seen_path}${dir}:"
                ;;
        esac
    done

    path_prefix=$(IFS=:; echo "${path_entries[*]}")
    printf '%s\n' "$path_prefix${current_path:+:$current_path}"
}

doctor_binary_exists() {
    local resolved=""
    resolved="$(doctor_binary_path "$1" 2>/dev/null || true)"
    [[ -n "$resolved" ]]
}

doctor_agent_mail_cli_path() {
    doctor_binary_path "am"
}
# Try to retrieve a reasonably informative version line for a command without
# assuming it supports `--version`.
doctor_version_probe() {
    if (( $# < 4 )); then
        return 1
    fi

    local cat_bin="" bash_bin=""
    local timeout_bin="$1"
    local timeout_secs="$2"
    local stderr_mode="${3:-discard}"
    shift 3

    [[ -n "$timeout_bin" && -x "$timeout_bin" ]] || return 125
    [[ "$timeout_secs" =~ ^[0-9]+([.][0-9]+)?$ && "$timeout_secs" =~ [1-9] ]] || return 125
    cat_bin="$(_acfs_doctor_system_binary_path cat 2>/dev/null)" || return 125
    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null)" || return 125
    _acfs_doctor_system_binary_path sleep >/dev/null 2>&1 || return 125

    # Preserve the producer's status independently of the caller's pipefail
    # setting. Print the first line with text on it: some tools (mdwb) start
    # their help with a blank line. Drain the rest of the output so successful
    # multiline help does not fail with SIGPIPE. Keep the entire pipeline inside
    # the deadline: a wrapper may exit while its descendants still hold the
    # output pipe open.
    _acfs_doctor_run_bounded "$timeout_bin" "$timeout_secs" \
        "$bash_bin" --noprofile --norc -p -c '
            set +e
            cat_bin=$1
            stderr_mode=$2
            shift 2
            first_text_line() {
                local line=""
                while read -r line || [[ -n "$line" ]]; do
                    [[ "$line" == *[![:space:]]* ]] || continue
                    printf "%s\n" "$line"
                    return
                done
            }
            if [[ "$stderr_mode" == merge ]]; then
                "$@" 2>&1 | { first_text_line || exit $?; "$cat_bin" >/dev/null; }
                probe_status=("${PIPESTATUS[@]}")
            else
                "$@" 2>/dev/null | { first_text_line || exit $?; "$cat_bin" >/dev/null; }
                probe_status=("${PIPESTATUS[@]}")
            fi
            (( probe_status[0] == 0 )) || exit "${probe_status[0]}"
            exit "${probe_status[1]}"
        ' _ "$cat_bin" "$stderr_mode" "$@" 2>/dev/null
}

# A launcher declaring a read-only flag can still be an older or locally
# modified copy. Match the writer deployed alongside Doctor before invoking
# a managed command, just as the agent readiness audit does.
doctor_agy_launchers_match() {
    local writer="" cmp_bin="" launcher=""
    writer="$(_acfs_doctor_find_lib_script agy_locked.py)" || return 1
    cmp_bin="$(_acfs_doctor_system_binary_path cmp)" || return 1
    [[ -f "$writer" && -s "$writer" ]] || return 1
    for launcher in "$@"; do
        [[ -f "$launcher" && -x "$launcher" ]] || return 1
        "$cmp_bin" -s -- "$writer" "$launcher" || return 1
    done
}

# ACFS launchers prime settings and hooks on ordinary invocations. Only newer
# launchers forward an exact --version without writing. Upstream standalone
# binaries also support a read-only --help fallback.
doctor_agy_probe_kind() {
    local binary="$1" header="" LC_ALL=C
    [[ -f "$binary" && -r "$binary" ]] || return 1
    IFS= read -r -n 4096 -d '' header < "$binary" || :
    if [[ -e "${binary%/*}/agy-locked" || -L "${binary%/*}/agy-locked" ||
          ( "$header" == '#!'* && ( "$header" == *'acfs-agy-locked-launcher-v1'* ||
          "$header" == *'Launch Antigravity CLI with ACFS pinned defaults'* ) ) ]]; then
        doctor_agy_launchers_match "$binary" || return 1
        local version_flag_re=$'(^|\n)READ_ONLY_VERSION_FLAG[[:blank:]]*=[[:blank:]]*(\'--version\'|"--version")[[:blank:]]*(\n|$)'
        [[ "$header" =~ $version_flag_re ]] || return 1
        printf '%s\n' managed
    else
        printf '%s\n' standalone
    fi
}

get_version_line() {
    local cmd="$1"
    local exec_path="$cmd"

    if [[ "$cmd" != */* ]]; then
        exec_path="$(doctor_binary_path "$cmd" 2>/dev/null || true)"
        [[ -n "$exec_path" ]] || exec_path="$cmd"
    fi

    local version="" timeout_bin="" argument="" probe_status=1
    local -a version_args=(--version -V version --help)
    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null)" || return 125
    case "${exec_path##*/}" in
        # Use each tool's read-only version convention. In particular, nc's
        # positional arguments are network destinations, not subcommands.
        lsof|minisign|dig) version_args=(-v) ;;
        nc) version_args=(-h) ;;
        tmux) version_args=(-V) ;;
        go) version_args=(version) ;;
        mdwb) version_args=(--help) ;;
        agy|agy-locked)
            local agy_kind=""
            agy_kind="$(doctor_agy_probe_kind "$exec_path")" || return 1
            version_args=(--version)
            [[ "$agy_kind" != standalone ]] || version_args+=(--help)
            ;;
    esac

    for argument in "${version_args[@]}"; do
        probe_status=0
        # UBS has a directory size check that can block --version; bypass it.
        if [[ "${exec_path##*/}" == ubs ]]; then
            version=$(UBS_MAX_DIR_SIZE_MB=10000 doctor_version_probe "$timeout_bin" "$DOCTOR_VERSION_TIMEOUT" merge "$exec_path" "$argument") || probe_status=$?
        elif [[ "${exec_path##*/}" == cargo || "${exec_path##*/}" == rustc || "${exec_path##*/}" == rustup ]]; then
            # Rustup proxies may install an absent active toolchain even for a
            # version probe. Diagnostics must report its absence, not fetch it.
            version=$(RUSTUP_AUTO_INSTALL=0 doctor_version_probe "$timeout_bin" "$DOCTOR_VERSION_TIMEOUT" merge "$exec_path" "$argument") || probe_status=$?
        else
            version=$(doctor_version_probe "$timeout_bin" "$DOCTOR_VERSION_TIMEOUT" merge "$exec_path" "$argument") || probe_status=$?
        fi
        if [[ "$probe_status" -eq 0 && "$version" == *[![:space:]]* ]]; then
            printf '%s' "$version"
            return 0
        fi
        # Do not multiply a hung probe's deadline by trying every fallback,
        # or execute further probes when their transport/runtime is missing.
        case "$probe_status" in
            124|125|126|127|137|143) return "$probe_status" ;;
            0) probe_status=1 ;;
        esac
    done
    return "$probe_status"
}

# A banner alone is not evidence that the command completed. Keep timeouts
# and verification infrastructure failures out of the automatic repair queue.
doctor_report_version_failure() {
    local id="$1" label="$2" probe_status="$3"
    local fix="${4:-}" failure_status="${5:-fail}"
    case "$probe_status" in
        124|137|143)
            check_with_timeout_status "$id" "$label" timeout \
                "version/help check exceeded its ${DOCTOR_VERSION_TIMEOUT}s deadline or was terminated" "$fix"
            ;;
        125)
            check "$id" "$label" warn \
                "version/help verification unavailable (a positive timeout and system bash/cat/sleep are required)" "" false
            ;;
        *)
            if [[ "${FIX_MODE:-false}" == true ]] && declare -F doctor_fix_mark_failed_command >/dev/null; then
                doctor_fix_mark_failed_command "$id"
            fi
            check "$id" "$label" "$failure_status" \
                "installed but version/help verification failed (exit $probe_status)" "$fix"
            ;;
    esac
}

# Check that the target user's command exists and actually starts.
check_command() {
    local id="$1"
    local label="$2"
    local cmd="$3"
    local fix="${4:-}"
    local failure_status="${5:-fail}"
    local cmd_path=""

    doctor_skip_unselected_check "$id" "$label" && return 0

    if [[ "$cmd" == /* ]]; then
        [[ -f "$cmd" && -x "$cmd" ]] && cmd_path="$cmd"
    else
        cmd_path="$(doctor_binary_path "$cmd" 2>/dev/null || true)"
    fi
    if [[ -n "$cmd_path" ]]; then
        local version="" probe_status=0
        version=$(get_version_line "$cmd_path") || probe_status=$?
        if [[ "$probe_status" -eq 0 ]]; then
            check "$id" "$label ($version)" "pass" "installed"
        else
            doctor_report_version_failure "$id" "$label" "$probe_status" "$fix" "$failure_status"
        fi
    else
        check "$id" "$label" "$failure_status" "not found" "$fix"
    fi
}

# Check a command, but treat missing as WARN (optional dependency).
check_optional_command() {
    local id="$1"
    local label="$2"
    local cmd="$3"
    local fix="${4:-}"
    check_command "$id" "$label" "$cmd" "$fix" "$(doctor_optional_failure_status "$id" warn)"
}

# Does the invoking user hold any sudo entitlement? (#384)
#
# Behavioural test first: `sudo -l` asks the sudoers policy what the invoking
# user may run and exits non-zero when they may run nothing, which is correct on
# every distro. `-n` keeps it from prompting, and stdout is discarded because
# only the exit status matters.
#
# Fall back to admin-group membership, because on sudoers configurations that
# require authentication merely to *list*, `-n` makes the behavioural test exit
# non-zero for a user who does have sudo. The group test accepts both
# conventions: Debian/Ubuntu grant through `sudo`, Arch/Omarchy through `wheel`
# — which is what install.sh already does when it adds the user to a group and
# installs the `%wheel` sudoers drop-in on Arch.
_acfs_doctor_has_sudo_entitlement() {
    local sudo_bin="${1:-}"
    local id_bin="${2:-}"
    local grep_bin="${3:-}"

    [[ -n "$sudo_bin" ]] || return 1
    "$sudo_bin" -ln true >/dev/null 2>&1 && return 0

    [[ -n "$id_bin" && -n "$grep_bin" ]] || return 1
    "$id_bin" -nG 2>/dev/null | "$grep_bin" -Eqw 'sudo|wheel'
}

# The administrative group this distro family grants sudo through, used only
# for the remediation hint so it never tells an Arch user to join a group that
# has no meaning there (#384).
_acfs_doctor_admin_group_name() {
    if _acfs_doctor_is_arch_family; then
        printf 'wheel'
    else
        printf 'sudo'
    fi
}

# Check identity
# Read-only: never feed source text to a shell or invoke apt here. Optional paths
# are for isolated fixtures; normal doctor always examines the installed system.
check_ubuntu_archive_suites() {
    local report status="pass" rc=0
    if ! command -v python3 >/dev/null 2>&1; then
        check "system.ubuntu_archive_suites" "Ubuntu archive suites" "warn" "python3 unavailable; sources not inspected"
        return
    fi
    report=$(python3 - "${1:-/etc/os-release}" "${2:-/etc/apt}" <<'ACFS_APT_AUDIT_PY'
import pathlib
import re
import shlex
import sys
from urllib.parse import urlsplit

def audit(os_release, apt):
    problems, entries = [], []
    def error(where, message):
        problems.append(f"{where}: {message}")
    # Parse os-release as data, including quoted values, without executing it.
    metadata = {}
    try:
        for line in os_release.read_text().splitlines():
            if not line.strip() or line.lstrip().startswith('#'):
                continue
            key, value = line.split('=', 1)
            if key in metadata:
                raise ValueError('duplicate release field')
            words = shlex.split(value)
            metadata[key] = words[0] if len(words) == 1 else ''
    except (OSError, ValueError):
        return ['Installed release metadata unreadable or malformed; manual review required'], 1
    if metadata.get('ID') != 'ubuntu':
        return ['Not Ubuntu; archive suite check not applicable'], 3
    release = metadata.get('VERSION_CODENAME', '')
    if not re.fullmatch(r'[a-z]+', release) or metadata.get('UBUNTU_CODENAME', release) != release:
        return ['Installed Ubuntu codename missing or ambiguous; manual review required'], 1

    def official(uri):
        parsed = urlsplit(uri)
        host = parsed.hostname or ''
        # Do not infer Ubuntu ownership from a vendor's suite or /ubuntu path.
        return (parsed.scheme in ('http', 'https', 'mirror+http', 'mirror+https')
                and (host == 'archive.ubuntu.com' or host.endswith('.archive.ubuntu.com')
                     or host in ('security.ubuntu.com', 'ports.ubuntu.com',
                                 'old-releases.ubuntu.com', 'mirrors.ubuntu.com'))
                and parsed.path.rstrip('/') in ('/ubuntu', '/ubuntu-ports', '/mirrors.txt'))

    def record(where, fields, path):
        enabled = fields.get('enabled', 'yes').lower()
        if enabled == 'no':
            return
        if enabled != 'yes':
            raise ValueError('invalid Enabled field')
        for key in ('types', 'uris', 'suites'):
            if not fields.get(key):
                raise ValueError(f'missing {key}')
        if not set(fields['types'].split()) <= {'deb', 'deb-src'}:
            raise ValueError('invalid source type')
        uris = fields['uris'].split()
        for uri in uris:
            parsed = urlsplit(uri)
            if not parsed.scheme:
                raise ValueError('URI missing scheme')
        suites = fields['suites'].split()
        if not fields.get('components') and not all(s.endswith('/') for s in suites):
            raise ValueError('missing components')
        if not any(official(uri) for uri in uris):
            return
        bad = [suite for suite in suites if suite not in
               {release, release + '-updates', release + '-security',
                release + '-backports', release + '-proposed'}]
        if bad:
            error(where, f"enabled Ubuntu suites {', '.join(bad)} disagree with installed {release}")
        entries.append((path.name, where, suites, bool(bad), fields, uris))

    try:
        files = ([apt / 'sources.list'] if (apt / 'sources.list').exists() else [])
        directory = apt / 'sources.list.d'
        if directory.exists():
            files += sorted(p for p in directory.iterdir() if
                            re.fullmatch(r'[A-Za-z0-9_.-]+\.(list|sources)', p.name))
    except OSError:
        return ['Cannot enumerate APT sources; manual review required'], 1
    for path in files:
        try:
            text = path.read_text()
            if path.suffix == '.sources':
                fields, start, last = {}, 1, None
                def flush():
                    if fields:
                        record(f'{path}:{start}', fields, path)
                for number, line in enumerate(text.splitlines() + [''], 1):
                    if not line.strip():
                        flush()
                        fields, start, last = {}, number + 1, None
                    elif line.lstrip().startswith('#'):
                        continue
                    elif line[0].isspace():
                        if last is None:
                            raise ValueError(f'orphan continuation at line {number}')
                        fields[last] += '\n' + line.strip()
                    else:
                        key, sep, value = line.partition(':')
                        key = key.lower()
                        if not sep or not re.fullmatch(r'[a-z][a-z0-9-]*', key) or key in fields:
                            raise ValueError(f'invalid or duplicate field at line {number}')
                        fields[key], last = value.strip(), key
            else:
                for number, line in enumerate(text.splitlines(), 1):
                    line = line.split('#', 1)[0].strip()
                    if not line:
                        continue
                    match = re.fullmatch(r'(deb|deb-src)\s+(?:\[([^\]]*)\]\s+)?(\S+)\s+(\S+)(?:\s+(.*))?', line)
                    if not match:
                        raise ValueError(f'malformed one-line source at line {number}')
                    kind, options, uri, suite, components = match.groups()
                    fields = dict(types=kind, uris=uri, suites=suite, components=components or '')
                    for option in (options or '').split():
                        key, sep, value = option.partition('=')
                        if not sep or not value or key in fields:
                            raise ValueError(f'invalid/duplicate option at line {number}')
                        fields[key.lower()] = value
                    record(f'{path}:{number}', fields, path)
        except (OSError, UnicodeError, ValueError) as exc:
            # No file contents (potential credentials/inline keys) in diagnostics.
            error(path, f'cannot fully inspect source file ({type(exc).__name__}); manual review required')

    # Detect trust disagreements even when the suites themselves are current.
    trust = {}
    for name, where, suites, bad, fields, uris in entries:
        signature = tuple(fields.get(k, '') for k in
                          ('signed-by', 'trusted', 'allow-insecure', 'allow-weak', 'allow-downgrade-to-insecure'))
        for uri in uris:
            if not official(uri):
                continue
            for suite in suites:
                key = (uri.rstrip('/'), suite)
                if key in trust and trust[key][0] != signature:
                    error(where, f'conflicting trust settings for {suite}; also {trust[key][1]}')
                trust[key] = signature, where
    if (any(n == 'ubuntu.sources' and bad for n, _, _, bad, _, _ in entries)
            and any(n == 'ubuntu-acfs-temp.sources' and not bad for n, _, _, bad, _, _ in entries)):
        problems.append('Legacy ACFS upgrade layout detected: old-release ubuntu.sources alongside current-release ubuntu-acfs-temp.sources. Filenames do not authorize removal or replacement.')
    if problems:
        problems.append('Read-only check; no sources changed. Follow docs/operations/ubuntu-upgrade.md#mixed-ubuntu-archive-suites-463; preserve unique entries and trust options. Do not run a global suite substitution.')
    return problems or [f'Inspected {len(entries)} enabled official Ubuntu archive entries; no suite mismatch with {release}. Vendor/custom mirrors require separate verification'], 1 if problems else 0

if __name__ == '__main__':
    messages, status = audit(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]))
    print('\n'.join(messages))
    sys.exit(status)
ACFS_APT_AUDIT_PY
    ) || rc=$?
    case "$rc" in
        0) ;;
        3) status="skip" ;;
        *) status="warn" ;;
    esac
    check "system.ubuntu_archive_suites" "Ubuntu archive suites" "$status" "$report" \
        "Review Ubuntu source suites and recovery guidance: https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/blob/main/docs/operations/ubuntu-upgrade.md#mixed-ubuntu-archive-suites-463"
}

# Inspect only the rule ACFS owns. Other administrator-managed sudo policies
# may still grant passwordless access; this check does not certify those.
_acfs_doctor_managed_sudo_policy_file() {
    if _acfs_doctor_is_arch_family; then
        printf '/etc/sudoers.d/90-acfs\n'
    else
        printf '/etc/sudoers.d/90-ubuntu-acfs\n'
    fi
}

_acfs_doctor_read_managed_sudo_policy() {
    local policy_file="$1" target_user="$2"
    local bash_bin="" env_bin="" stat_bin="" cat_bin="" timeout_bin="" sudo_bin=""
    local -a reader=()
    [[ "$target_user" =~ ^[a-z_][a-z0-9._-]*$ ]] || return 2
    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null || true)"
    env_bin="$(_acfs_doctor_system_binary_path env 2>/dev/null || true)"
    stat_bin="$(_acfs_doctor_system_binary_path stat 2>/dev/null || true)"
    cat_bin="$(_acfs_doctor_system_binary_path cat 2>/dev/null || true)"
    [[ -n "$bash_bin" && -n "$env_bin" && -n "$stat_bin" && -n "$cat_bin" ]] || return 2
    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null)" || return 2
    reader+=("$timeout_bin" --kill-after=1s 5s)
    reader+=("$env_bin" -i PATH=/usr/sbin:/usr/bin:/sbin:/bin "$bash_bin" --noprofile --norc -p -c '
        policy_file=$1 target_user=$2 stat_bin=$3 cat_bin=$4
        # An inaccessible directory is unknown, not evidence of absence.
        [[ -d "${policy_file%/*}" && -x "${policy_file%/*}" ]] || exit 2
        if [[ -L "$policy_file" ]]; then printf "unsafe\n"; exit 0; fi
        if [[ ! -e "$policy_file" ]]; then printf "absent\n"; exit 0; fi
        if [[ ! -f "$policy_file" ]]; then printf "unsafe\n"; exit 0; fi
        metadata=$("$stat_bin" -c "%u:%a:%h" -- "$policy_file") || exit 2
        IFS=: read -r owner permissions links <<< "$metadata"
        [[ "$owner" =~ ^[0-9]+$ && "$permissions" =~ ^[0-7]{3,4}$ && "$links" =~ ^[0-9]+$ ]] || exit 2
        if [[ "$owner" != 0 || "$links" != 1 ]] || (( (8#$permissions & 022) != 0 )); then
            printf "unsafe\n"
            exit 0
        fi
        [[ -r "$policy_file" ]] || exit 2
        content=$("$cat_bin" -- "$policy_file") || exit 2
        case "$content" in
            "$target_user ALL=(ALL) PASSWD:ALL") printf "safe\n" ;;
            "$target_user ALL=(ALL) NOPASSWD:ALL") printf "vibe\n" ;;
            *) printf "custom\n" ;;
        esac
    ' acfs-sudo-policy "$policy_file" "$target_user" "$stat_bin" "$cat_bin")
    "${reader[@]}" 2>/dev/null && return 0
    # A correct safe-mode rule may require authenticated sudo just to read it.
    # Never prompt from Doctor; report unknown when noninteractive access fails.
    sudo_bin="$(_acfs_doctor_system_binary_path sudo 2>/dev/null || true)"
    [[ -n "$sudo_bin" ]] || return 2
    "$sudo_bin" -n "${reader[@]}" 2>/dev/null
}

check_managed_sudo_policy() {
    doctor_skip_unselected_check identity.acfs_sudo_policy "ACFS safe sudo policy" && return 0
    [[ "${ACFS_MODE:-vibe}" == safe ]] || return 0
    local policy_file="" policy="" fix=""
    policy_file="$(_acfs_doctor_managed_sudo_policy_file)"
    fix="Re-run ACFS installer with --mode safe to reconcile its managed sudo rule"
    if ! policy="$(_acfs_doctor_read_managed_sudo_policy "$policy_file" "$TARGET_USER")"; then
        check identity.acfs_sudo_policy "ACFS safe sudo policy" warn \
            "could not inspect $policy_file without an interactive sudo prompt; ACFS policy is unverified" \
            "Inspect $policy_file as an administrator; do not infer password protection from group membership alone"
        return 0
    fi
    case "$policy" in
        absent)
            check identity.acfs_sudo_policy "ACFS safe sudo policy" pass \
                "no ACFS-managed passwordless rule; other sudo policies are not evaluated"
            ;;
        safe)
            check identity.acfs_sudo_policy "ACFS safe sudo policy" pass \
                "ACFS-managed rule requires a password; other sudo policies are not evaluated"
            ;;
        vibe)
            check identity.acfs_sudo_policy "ACFS safe sudo policy" fail \
                "saved safe mode still has an ACFS-managed passwordless sudo rule ($policy_file)" "$fix"
            ;;
        *)
            check identity.acfs_sudo_policy "ACFS safe sudo policy" fail \
                "ACFS-managed sudo rule is custom or has unsafe file metadata ($policy_file); safe mode is not verified" \
                "Inspect $policy_file as an administrator; preserve custom policy before retrying the installer"
            ;;
    esac
}

check_identity() {
    section "Identity"

    # Check user
    local user
    local sudo_bin=""
    local id_bin=""
    local grep_bin=""
    user="$(_acfs_doctor_resolve_current_user 2>/dev/null || true)"
    if [[ "$user" == "$TARGET_USER" ]]; then
        check "identity.user_is_ubuntu" "Logged in as $TARGET_USER" "pass" "whoami=$user"
    else
        check "identity.user_is_ubuntu" "Logged in as $TARGET_USER (currently: $user)" "warn" "whoami=$user" "ssh ${TARGET_USER}@YOUR_SERVER"
    fi

    # A CLI-only subset need not normalize the account or its sudo policy.
    local sudo_check_id=identity.sudo
    [[ "${ACFS_MODE:-vibe}" == vibe ]] && sudo_check_id=identity.passwordless_sudo
    if doctor_skip_unselected_check "$sudo_check_id" "ACFS sudo policy"; then
        blank_line
        return 0
    fi

    # Check sudo configuration (passwordless only required in vibe mode)
    sudo_bin="$(_acfs_doctor_system_binary_path sudo 2>/dev/null || true)"
    if [[ "${ACFS_MODE:-vibe}" == "vibe" ]]; then
        if [[ -n "$sudo_bin" ]] && "$sudo_bin" -n true 2>/dev/null; then
            check "identity.passwordless_sudo" "Passwordless sudo (vibe mode)" "pass"
        else
            check "identity.passwordless_sudo" "Passwordless sudo (vibe mode)" "fail" "requires password" "Re-run ACFS installer with --mode vibe"
        fi
    else
        id_bin="$(_acfs_doctor_system_binary_path id 2>/dev/null || true)"
        grep_bin="$(_acfs_doctor_system_binary_path grep 2>/dev/null || true)"
        if _acfs_doctor_has_sudo_entitlement "$sudo_bin" "$id_bin" "$grep_bin"; then
            check "identity.sudo" "Sudo available (safe mode)" "pass"
        else
            local admin_group=""
            admin_group="$(_acfs_doctor_admin_group_name)"
            check "identity.sudo" "Sudo available (safe mode)" "fail" "sudo unavailable" "Ensure ${TARGET_USER} is in the ${admin_group} group and sudo is installed"
        fi
        check_managed_sudo_policy
    fi

    blank_line
}

# Check workspace
check_workspace() {
    section "Workspace"

    doctor_skip_unselected_check "workspace.data_projects" "/data/projects" && return 0

    if [[ -d "/data/projects" ]] && [[ -w "/data/projects" ]]; then
        check "workspace.data_projects" "/data/projects exists and writable" "pass"
    else
        check "workspace.data_projects" "/data/projects" "fail" "missing or not writable" "sudo mkdir -p /data/projects && sudo chown ${TARGET_USER}:${TARGET_USER} /data/projects"
    fi

    blank_line
}

# The login-shell verdict comes from the installer's own validator in user.sh.
# A validator that is missing, does not parse, or lacks the verifier is a
# runtime deployment problem, not an account problem; reporting it as an
# unapproved shell blamed accounts that were configured correctly (#482).
check_login_shell_policy() {
    doctor_skip_unselected_check "shell.login_shell" "Login shell policy" && return 0
    local user_lib=""
    local verdict=0

    user_lib="$(_acfs_doctor_find_lib_script "user.sh" 2>/dev/null || true)"
    if [[ -z "$user_lib" || ! -f "$user_lib" ]]; then
        check "shell.login_shell" "Login shell policy" "fail" "user.sh validator is not deployed" \
            "Run acfs-update to redeploy the ACFS runtime, then run acfs doctor again"
        return 0
    fi

    (
        # Keep user.sh state changes contained; doctor only needs its read-only
        # account-policy verifier here.
        # shellcheck source=/dev/null
        source "$user_lib" >/dev/null 2>&1 \
            && declare -F user_login_shell_configured >/dev/null \
            || exit 3
        user_login_shell_configured "$TARGET_USER" || exit 1
    ) || verdict=$?

    case "$verdict" in
        0)
            check "shell.login_shell" "Login shell policy" "pass" "approved zsh path verified for $TARGET_USER"
            ;;
        3)
            check "shell.login_shell" "Login shell policy" "fail" \
                "the deployed login-shell validator ($user_lib) failed to load, so the account was not checked" \
                "Run acfs-update to redeploy the ACFS runtime, then run acfs doctor again"
            ;;
        *)
            check "shell.login_shell" "Login shell policy" "fail" \
                "the effective login shell for $TARGET_USER is not an approved, executable zsh path from /etc/shells" \
                "Re-run ACFS shell setup after repairing /etc/shells; for externally managed users, configure the identity provider login shell"
            ;;
    esac
}

# Check shell
check_shell() {
    section "Shell"
    local runtime_home=""
    local zsh_custom=""

    runtime_home="$(doctor_runtime_home)"
    zsh_custom="${ZSH_CUSTOM:-$runtime_home/.oh-my-zsh/custom}"
    local p10k_dir="$zsh_custom/themes/powerlevel10k"
    local plugins_dir="$zsh_custom/plugins"

    # Arch-family installs intentionally skip Oh My Zsh/p10k/plugins and keep
    # the user's existing prompt setup (e.g. Omarchy's starship). Report these
    # as skipped rather than failing.
    local _acfs_arch_shell_ux="false"
    if _acfs_doctor_is_arch_family; then
        _acfs_arch_shell_ux="true"
    fi

    check_command "shell.zsh" "zsh" "zsh" "$(doctor_pkg_install_hint zsh)"

    check_login_shell_policy

    if [[ "$_acfs_arch_shell_ux" == "true" ]]; then
        check "shell.ohmyzsh" "Oh My Zsh" "skip" "not used on Arch-family; existing prompt preserved"
    elif [[ -d "$runtime_home/.oh-my-zsh" ]]; then
        check "shell.ohmyzsh" "Oh My Zsh" "pass"
    else
        check "shell.ohmyzsh" "Oh My Zsh" "fail" "not installed" "$(fix_for_module "shell.omz")"
    fi

    if [[ "$_acfs_arch_shell_ux" == "true" ]]; then
        check "shell.p10k" "Powerlevel10k" "skip" "not used on Arch-family"
    elif [[ -d "$p10k_dir" ]]; then
        check "shell.p10k" "Powerlevel10k" "pass"
    else
        check "shell.p10k" "Powerlevel10k" "warn" "not installed"
    fi

    if [[ "$_acfs_arch_shell_ux" == "true" ]]; then
        check "shell.plugins.zsh_autosuggestions" "zsh-autosuggestions" "skip" "not used on Arch-family"
        check "shell.plugins.zsh_syntax_highlighting" "zsh-syntax-highlighting" "skip" "not used on Arch-family"
    else
        if [[ -d "$plugins_dir/zsh-autosuggestions" ]]; then
            check "shell.plugins.zsh_autosuggestions" "zsh-autosuggestions" "pass"
        else
            check "shell.plugins.zsh_autosuggestions" "zsh-autosuggestions" "warn" "not installed" \
                "git clone https://github.com/zsh-users/zsh-autosuggestions \${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-autosuggestions"
        fi

        if [[ -d "$plugins_dir/zsh-syntax-highlighting" ]]; then
            check "shell.plugins.zsh_syntax_highlighting" "zsh-syntax-highlighting" "pass"
        else
            check "shell.plugins.zsh_syntax_highlighting" "zsh-syntax-highlighting" "warn" "not installed" \
                "git clone https://github.com/zsh-users/zsh-syntax-highlighting \${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-syntax-highlighting"
        fi
    fi

    # Check modern CLI tools
    local lsd_bin=""
    local eza_bin=""
    lsd_bin="$(doctor_binary_path lsd 2>/dev/null || true)"
    eza_bin="$(doctor_binary_path eza 2>/dev/null || true)"
    if [[ -n "$lsd_bin" ]]; then
        check "shell.lsd_or_eza" "lsd" "pass"
    elif [[ -n "$eza_bin" ]]; then
        check "shell.lsd_or_eza" "eza (fallback)" "pass"
    else
        check "shell.lsd_or_eza" "lsd/eza" "warn" "neither installed" "$(doctor_pkg_install_hint lsd)"
    fi

    # Check ids mirror the manifest module ids (tools.*) so installer-backed
    # fix hints ("--only <module>") always reference the emitting check's
    # module. "shell.atuin" was also a nonexistent module id, which made
    # fix_for_module build a reinstall command that installs nothing.
    check_command "tools.atuin" "Atuin" "atuin" "$(fix_for_module "tools.atuin")"
    check_atuin_daemon
    check_command "shell.fzf" "fzf" "fzf" "$(doctor_pkg_install_hint fzf)"
    check_command "tools.zoxide" "zoxide" "zoxide" \
        "Re-run: $(fix_for_module tools.zoxide)"
    check_command "shell.direnv" "direnv" "direnv" "$(doctor_pkg_install_hint direnv)"

    # Managed shell wiring. These ids intentionally match doctor_fix
    # dispatch arms so `acfs doctor --fix --yes` can repair them:
    # config.* -> fix_config_copy, shell.acfs_sourced -> fix_acfs_sourcing,
    # path.* -> fix_path_ordering. Without these checks those headline
    # fixers were unreachable (no check ever emitted their ids).
    local managed_zshrc="$runtime_home/.zshrc"
    local managed_root="${_acfs_doctor_custom_root:-$runtime_home/.acfs}"
    local managed_acfs_zshrc="$managed_root/zsh/acfs.zshrc"
    local managed_tmux_conf="$managed_root/tmux/tmux.conf"

    if [[ ! -d "$managed_root" ]]; then
        check "config.acfs_zshrc" "ACFS zshrc asset" "skip" "no ACFS directory"
        check "config.tmux" "ACFS tmux config asset" "skip" "no ACFS directory"
    else
        if [[ -f "$managed_acfs_zshrc" ]]; then
            check "config.acfs_zshrc" "ACFS zshrc asset" "pass"
        else
            check "config.acfs_zshrc" "ACFS zshrc asset" "warn" \
                "missing zsh/acfs.zshrc in this installation (alias/PATH loader gone)" \
                "Run: acfs update   (or: acfs doctor --fix --yes)"
        fi
        if [[ -f "$managed_tmux_conf" ]]; then
            check "config.tmux" "ACFS tmux config asset" "pass"
        else
            check "config.tmux" "ACFS tmux config asset" "warn" \
                "missing tmux/tmux.conf in this installation" \
                "Run: acfs update   (or: acfs doctor --fix --yes)"
        fi
    fi

    if [[ ! -f "$managed_acfs_zshrc" ]]; then
        check "shell.acfs_sourced" "ACFS sourced from .zshrc" "skip" \
            "acfs.zshrc asset missing (see config.acfs_zshrc)"
    elif _acfs_doctor_zshrc_sources_acfs "$managed_zshrc"; then
        check "shell.acfs_sourced" "ACFS sourced from .zshrc" "pass"
    else
        check "shell.acfs_sourced" "ACFS sourced from .zshrc" "warn" \
            "The .zshrc file does not load this installation's acfs.zshrc (aliases and PATH missing in new shells)" \
            "acfs doctor --fix --yes"
    fi

    # PATH wiring: a sourced acfs.zshrc already manages PATH, so only flag
    # shells with neither the loader nor any ~/.local/bin PATH entry. The
    # marker string mirrors fix_path_ordering in doctor_fix.sh.
    local acfs_path_marker="# ACFS PATH ordering (added by doctor --fix)"
    if [[ ! -d "$managed_root" ]]; then
        # No managed install at all (matches the config.* skips above) —
        # there is no ACFS PATH contract to enforce yet.
        check "path.ordering" "PATH wiring in .zshrc" "skip" "no ~/.acfs directory"
    elif _acfs_doctor_zshrc_sources_acfs "$managed_zshrc" \
       || grep -Fq "$acfs_path_marker" "$managed_zshrc" 2>/dev/null \
       || grep -q '\.local/bin' "$managed_zshrc" 2>/dev/null; then
        check "path.ordering" "PATH wiring in .zshrc" "pass"
    else
        check "path.ordering" "PATH wiring in .zshrc" "warn" \
            "the ~/.zshrc has no ACFS loader and no ~/.local/bin PATH entry" \
            "acfs doctor --fix --yes"
    fi

    blank_line
}

# cosign report. #367 made this version-aware because Agent Mail releases were
# verified with cosign >=v3.1.3 <v4.0.0. Since v0.3.31 the upstream installer
# verifies a minisign signature over SHA256SUMS instead and consults cosign only
# for legacy releases (MINISIGN_TRUST_MIN_VERSION in mcp_agent_mail_rust's
# install.sh); ACFS always installs the current release. Warning every Ubuntu
# 26.04 host, whose cosign package is 2.6.2 with no version stamp ("devel"),
# and advising a manual sudo download no longer protects anything. Report the
# optional tool accurately instead.
check_cosign_version() {
    local cosign_bin=""
    cosign_bin="$(doctor_binary_path cosign 2>/dev/null || true)"

    if [[ -z "$cosign_bin" ]]; then
        check "tool.cosign" "cosign" "skip" "not installed (optional)"
        return 0
    fi

    local cosign_ver="" source_note="" probe_output="" timeout_bin=""
    local probe_status=0
    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"
    if [[ -z "$timeout_bin" ]]; then
        check "tool.cosign" "cosign" "warn" "version check unavailable (timeout is required)"
        return 0
    fi
    probe_output="$(_acfs_doctor_run_bounded "$timeout_bin" "$DOCTOR_VERSION_TIMEOUT" "$cosign_bin" version 2>/dev/null)" || probe_status=$?
    if (( probe_status == 124 || probe_status == 137 )); then
        check_with_timeout_status "tool.cosign" "cosign" "timeout" \
            "version check exceeded its ${DOCTOR_VERSION_TIMEOUT}s deadline"
        return 0
    elif (( probe_status != 0 )); then
        check "tool.cosign" "cosign" "warn" "version check failed (exit $probe_status)"
        return 0
    fi

    cosign_ver="$(printf '%s\n' "$probe_output" \
        | sed -n 's/^GitVersion:[[:space:]]*v\{0,1\}\([0-9][0-9A-Za-z.-]*\).*/\1/p' \
        | head -n1)"
    if [[ ! "$cosign_ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+ ]]; then
        # Distro builds print "GitVersion: devel"; the package version is exact.
        local dpkg_query_bin=""
        dpkg_query_bin="$(doctor_binary_path dpkg-query 2>/dev/null || true)"
        cosign_ver=""
        if [[ -n "$dpkg_query_bin" ]]; then
            cosign_ver="$(_acfs_doctor_run_bounded "$timeout_bin" "$DOCTOR_VERSION_TIMEOUT" "$dpkg_query_bin" -W -f='${Version}' cosign 2>/dev/null)" || probe_status=$?
            if (( probe_status == 124 || probe_status == 137 )); then
                check_with_timeout_status "tool.cosign" "cosign" "timeout" \
                    "package version check exceeded its ${DOCTOR_VERSION_TIMEOUT}s deadline"
                return 0
            elif (( probe_status != 0 )); then
                check "tool.cosign" "cosign" "warn" "package version check failed (exit $probe_status)"
                return 0
            fi
            cosign_ver="${cosign_ver#*:}"
            cosign_ver="${cosign_ver%%-*}"
        fi
        [[ "$cosign_ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] && source_note=", distro package" || cosign_ver=""
    fi

    if [[ -n "$cosign_ver" ]]; then
        check "tool.cosign" "cosign (v$cosign_ver)" "pass" \
            "installed${source_note}; current Agent Mail releases verify with minisign, not cosign"
    else
        check "tool.cosign" "cosign" "pass" \
            "installed (version unknown); current Agent Mail releases verify with minisign, not cosign"
    fi
}

# Resolve a configured daemon.socket_path the way atuin does. atuin >= 18.9
# passes it through shellexpand::full (a leading ~, $VAR and ${VAR}), so
# "~/.local/share/atuin/atuin.sock" names the same socket as the absolute path
# the daemon binds (#460). ~ and HOME are the runtime user's home. Any other
# variable comes from the environment of whichever shell or daemon reads the
# config, which doctor cannot see: rc 1, nothing printed.
# Mirrors doctor_fix_atuin_resolve_socket_path in doctor_fix.sh.
doctor_atuin_resolve_socket_path() {
    local value="${1:-}"
    local home="${2:-}"
    [[ -n "$value" && "$home" == /* ]] || return 1

    # shellcheck disable=SC2088 # matching a literal ~ from the config text
    case "$value" in
        "~") value="$home" ;;
        "~/"*) value="$home/${value:2}" ;;
    esac
    value="${value//'${HOME}'/"$home"}"
    value="${value//'$HOME/'/"$home/"}"
    [[ "$value" != *'$HOME' ]] || value="${value%'$HOME'}$home"
    [[ "$value" != *'$'* ]] || return 1
    printf '%s\n' "$value"
}

# Atuin daemon health (#359 follow-up to #358): compare the configured
# daemon.socket_path against the socket actually bound. A daemon-enabled atuin
# with an unreachable socket passes the bare binary check above while adding
# seconds to every command and silently dropping history -- exactly the state
# the reporter sat in for two days. #358's fix pins socket_path at install;
# this check catches a daemon that predates the pin, ignores it, or died.
check_atuin_daemon() {
    doctor_skip_unselected_check "shell.atuin_daemon" "Atuin daemon" && return 0
    local runtime_home=""
    runtime_home="$(doctor_runtime_home)"
    local config_file="$runtime_home/.config/atuin/config.toml"
    local atuin_bin=""
    atuin_bin="$(doctor_binary_path atuin 2>/dev/null || true)"

    # Missing atuin/config is already reported by the presence check above.
    [[ -n "$atuin_bin" && -f "$config_file" ]] && [[ -r "$config_file" ]] || return 0

    local daemon_enabled=""
    daemon_enabled="$(awk -F'=' '
        /^\[daemon\]/ { in_daemon = 1; next }
        /^\[/ { in_daemon = 0 }
        in_daemon && $1 ~ /^[[:space:]]*enabled[[:space:]]*$/ {
            v = $2
            gsub(/[[:space:]]/, "", v)
            print v
        }
    ' "$config_file" 2>/dev/null | tail -n1)"
    [[ "$daemon_enabled" == "true" ]] || return 0

    local configured_socket=""
    configured_socket="$(awk -F'=' '
        /^\[daemon\]/ { in_daemon = 1; next }
        /^\[/ { in_daemon = 0 }
        in_daemon && $1 ~ /^[[:space:]]*socket_path[[:space:]]*$/ {
            v = $2
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
            gsub(/^"|"$/, "", v)
            print v
        }
    ' "$config_file" 2>/dev/null | tail -n1)"

    if [[ -z "$configured_socket" ]]; then
        check "shell.atuin_daemon" "Atuin daemon socket" "warn" \
            "daemon.enabled is true but socket_path is not pinned; the socket follows TMPDIR and the shell can lose the daemon (#358)" \
            "acfs doctor --fix --yes (pins socket_path under [daemon] in ~/.config/atuin/config.toml and restarts the daemon), or set it by hand"
        return 0
    fi

    # Compare what atuin will actually use, not the literal config text (#460).
    local resolved_socket=""
    if ! resolved_socket="$(doctor_atuin_resolve_socket_path "$configured_socket" "$runtime_home")"; then
        check "shell.atuin_daemon" "Atuin daemon socket" "warn" \
            "socket_path ($configured_socket) depends on environment variables, so the shell and the daemon can resolve different sockets (#358)" \
            "set socket_path under [daemon] in ~/.config/atuin/config.toml to an absolute path, e.g. \"$runtime_home/.local/share/atuin/atuin-daemon.sock\", then restart the atuin daemon"
        return 0
    fi
    local configured_display="$resolved_socket"
    [[ "$resolved_socket" == "$configured_socket" ]] || configured_display="$configured_socket -> $resolved_socket"

    local ss_bin=""
    ss_bin="$(command -v ss 2>/dev/null || true)"
    if [[ -z "$ss_bin" ]]; then
        check "shell.atuin_daemon" "Atuin daemon socket" "skip" "cannot inspect bound unix sockets (ss not available)"
        return 0
    fi

    local bound_sockets=""
    bound_sockets="$("$ss_bin" -xl 2>/dev/null | grep -oE '[^[:space:]]*atuin[^[:space:]]*\.sock[^[:space:]]*' | sort -u || true)"

    if [[ -n "$bound_sockets" ]] && grep -Fxq "$resolved_socket" <<< "$bound_sockets"; then
        check "shell.atuin_daemon" "Atuin daemon socket" "pass" "daemon bound to configured socket ($configured_display)"
    elif [[ -n "$bound_sockets" ]]; then
        local bound_first=""
        bound_first="$(head -n1 <<< "$bound_sockets")"
        # The bracketed pattern matches the daemon's own command line but not
        # a caller whose command line contains this hint (bash -c, ssh, an
        # agent tool wrapper): a plain `pkill -f 'atuin daemon'` killed that
        # shell before the restart half ever ran (#404).
        check "shell.atuin_daemon" "Atuin daemon socket" "warn" \
            "socket mismatch: config=$configured_display bound=$bound_first -- the shell connects to the configured path, so history writes stall against the wrong daemon" \
            "restart the atuin daemon so it binds the configured path: pkill -f '[a]tuin daemon' 2>/dev/null; (setsid atuin daemon >/dev/null 2>&1 &)   (or: acfs doctor --fix --yes)"
    elif [[ -S "$resolved_socket" ]]; then
        check "shell.atuin_daemon" "Atuin daemon socket" "warn" \
            "stale socket: $resolved_socket exists but no daemon is listening (every command pays a failed connect)" \
            "rm -f '$resolved_socket' && (setsid atuin daemon >/dev/null 2>&1 &)"
    else
        check "shell.atuin_daemon" "Atuin daemon socket" "warn" \
            "daemon.enabled is true but no atuin daemon socket is bound (daemon not running)" \
            "(setsid atuin daemon >/dev/null 2>&1 &)  # or run it under a user service"
    fi
}

# Check core tools
# #388: bun resolves its global bin dir as BUN_INSTALL_BIN, then
# BUN_INSTALL/bin, then XDG_CACHE_HOME/.bun/bin, then ~/.cache/.bun/bin. ACFS
# puts ~/.bun/bin on PATH and exports BUN_INSTALL accordingly, but an install
# that ran without it (an older install.sh on a desktop that exports
# XDG_CACHE_HOME, or a hand-run `bun install -g` from a shell without the
# ACFS loader) leaves codex/wrangler/vercel in a directory nothing looks at.
#
# Prints one "<stranded path>\t<package>" line per binary that exists under a
# bun cache-fallback bin dir but not under ~/.bun/bin. The package name comes
# from the symlink target bun writes (../install/global/node_modules/<pkg>/...),
# so the fix can reinstall exactly those packages. Nothing is moved or deleted.
doctor_bun_stranded_global_binaries() {
    local runtime_home=""
    local expected_dir=""
    local -a fallback_dirs=()
    local dir=""
    local seen_dirs=""
    local entry=""
    local name=""
    local target=""
    local scope=""
    local package=""
    local module=""
    local readlink_bin=""

    runtime_home="$(doctor_runtime_home)"
    [[ -n "$runtime_home" ]] || return 1
    expected_dir="$runtime_home/.bun/bin"
    readlink_bin="$(_acfs_doctor_system_binary_path readlink 2>/dev/null || true)"

    if [[ -n "${XDG_CACHE_HOME:-}" && "$XDG_CACHE_HOME" == /* ]]; then
        fallback_dirs+=("${XDG_CACHE_HOME%/}/.bun/bin")
    fi
    fallback_dirs+=("$runtime_home/.cache/.bun/bin")

    for dir in "${fallback_dirs[@]}"; do
        [[ "$dir" != "$expected_dir" ]] || continue
        case ":$seen_dirs:" in *":$dir:"*) continue ;; esac
        seen_dirs+=":$dir"
        [[ -d "$dir" ]] || continue
        for entry in "$dir"/*; do
            [[ -e "$entry" || -L "$entry" ]] || continue
            name="${entry##*/}"
            # bun's own launchers are installed by bun's installer, not `bun install -g`.
            case "$name" in bun|bunx) continue ;; esac
            [[ -x "$entry" ]] || continue
            [[ ! -e "$expected_dir/$name" ]] || continue
            package=""
            if [[ -L "$entry" && -n "$readlink_bin" ]]; then
                target="$("$readlink_bin" "$entry" 2>/dev/null || true)"
                if [[ "$target" == *node_modules/* ]]; then
                    # "@openai/codex/bin/codex.js" -> "@openai/codex";
                    # "wrangler/bin/wrangler.js"   -> "wrangler".
                    target="${target#*node_modules/}"
                    if [[ "$target" == @*/* ]]; then
                        scope="${target%%/*}"
                        target="${target#*/}"
                        package="$scope/${target%%/*}"
                    else
                        package="${target%%/*}"
                    fi
                fi
            fi
            # A binary name is not proof of a registry package: local scripts
            # and packages whose executable has a different name must never
            # become `bun install --trust <guessed-name>`. Require a package
            # recorded in the global-install symlink, and reject option-like
            # names before constructing a command or an automatic repair.
            [[ "$package" =~ ^(@[A-Za-z0-9][A-Za-z0-9._-]*/)?[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || continue
            case "${ACFS_STATE_SELECTION_MODE:-legacy}" in
                legacy) ;;
                scoped)
                    # lang.bun owns the runtime, not every user-installed
                    # global package. A subset repair may reinstall only the
                    # package belonging to another selected manifest module.
                    case "$package" in
                        @openai/codex) module=agents.codex ;;
                        @google/gemini-cli) module=agents.gemini ;;
                        wrangler) module=cloud.wrangler ;;
                        vercel) module=cloud.vercel ;;
                        *) continue ;;
                    esac
                    state_module_is_selected "$module" || continue
                    ;;
                *) return 1 ;;
            esac
            printf '%s\t%s\n' "$entry" "$package"
        done
    done
    return 0
}

check_bun_global_bin_dir() {
    doctor_skip_unselected_check "bun.global_bin_dir" "Bun global binary directory" && return 0
    local bun_bin=""
    local runtime_home=""
    local expected_dir=""
    local stranded=""
    local -a stranded_names=()
    local -a stranded_packages=()
    local path=""
    local package=""
    local resolved_dir=""
    local details=""
    local fix=""
    local timeout_bin=""
    local probe_status=0

    bun_bin="$(doctor_binary_path bun 2>/dev/null || true)"
    if [[ -z "$bun_bin" ]]; then
        check "bun.global_bin_dir" "Bun global bin dir" "skip" "bun not installed"
        return 0
    fi
    runtime_home="$(doctor_runtime_home)"
    expected_dir="$runtime_home/.bun/bin"

    stranded="$(doctor_bun_stranded_global_binaries 2>/dev/null || true)"
    while IFS=$'\t' read -r path package; do
        [[ -n "$path" ]] || continue
        stranded_names+=("${path##*/}")
        case " ${stranded_packages[*]:-} " in
            *" $package "*) ;;
            *) stranded_packages+=("$package") ;;
        esac
    done <<< "$stranded"

    if [[ ${#stranded_names[@]} -gt 0 ]]; then
        details="${#stranded_names[@]} global install(s) outside $expected_dir: ${stranded_names[*]}"
        fix="BUN_INSTALL=\"\$HOME/.bun\" bun install -g --trust ${stranded_packages[*]}   (or: acfs doctor --fix --yes)"
        check "bun.global_bin_dir" "Bun global installs stranded off PATH" "warn" "$details" "$fix"
        return 0
    fi

    # Where a `bun install -g` typed in THIS environment would land. Only
    # meaningful when doctor runs as the account it inspects. Known stranded
    # packages above need no external probe to produce an actionable warning.
    if [[ "$runtime_home" == "${_acfs_doctor_current_home:-}" ]]; then
        timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"
        if [[ -z "$timeout_bin" ]]; then
            check "bun.global_bin_dir" "Bun global bin dir" "warn" "directory check unavailable (timeout is required)"
            return 0
        fi
        resolved_dir="$(HOME="$runtime_home" _acfs_doctor_run_bounded "$timeout_bin" "$DOCTOR_VERSION_TIMEOUT" "$bun_bin" pm -g bin 2>/dev/null)" || probe_status=$?
        if (( probe_status == 124 || probe_status == 137 )); then
            check_with_timeout_status "bun.global_bin_dir" "Bun global bin dir" "timeout" \
                "directory check exceeded its ${DOCTOR_VERSION_TIMEOUT}s deadline"
            return 0
        elif (( probe_status != 0 )); then
            check "bun.global_bin_dir" "Bun global bin dir" "warn" "directory check failed (exit $probe_status)"
            return 0
        fi
        resolved_dir="${resolved_dir##*$'\n'}"
        if [[ "$resolved_dir" != /* ]]; then
            check "bun.global_bin_dir" "Bun global bin dir" "warn" "bun did not report an absolute global binary directory"
            return 0
        fi
    fi

    if [[ -n "$resolved_dir" && "$resolved_dir" != "$expected_dir" ]]; then
        check "bun.global_bin_dir" "Bun global bin dir" "warn" \
            "bun resolves its global bin dir to $resolved_dir, not $expected_dir (BUN_INSTALL is not \$HOME/.bun in this shell, so XDG_CACHE_HOME decides)" \
            "export BUN_INSTALL=\"\$HOME/.bun\"   (the ACFS zshrc does this; make sure it is sourced)"
        return 0
    fi
    check "bun.global_bin_dir" "Bun global bin dir" "pass" "$expected_dir"
}

check_core_tools() {
    section "Core tools"

    check_command "tool.bun" "Bun" "bun" "$(fix_for_module "lang.bun")"
    check_bun_global_bin_dir
    check_command "tool.uv" "uv" "uv" "$(fix_for_module "lang.uv")"
    check_command "tool.cargo" "Cargo (Rust)" "cargo" "$(fix_for_module "lang.rust")"
    check_command "tool.go" "Go" "go" "$(doctor_pkg_install_hint golang-go go)"
    check_command "tool.tmux" "tmux" "tmux" "$(doctor_pkg_install_hint tmux)"
    check_command "tool.rg" "ripgrep" "rg" "$(doctor_pkg_install_hint ripgrep)"
    check_command "tool.gh" "GitHub CLI (gh)" "gh" "$(doctor_pkg_install_hint gh github-cli)"
    check_command "tool.git_lfs" "Git LFS" "git-lfs" "$(doctor_pkg_install_hint git-lfs)"
    check_command "tool.rsync" "rsync" "rsync" "$(doctor_pkg_install_hint rsync)"
    check_command "tool.strace" "strace" "strace" "$(doctor_pkg_install_hint strace)"
    check_command "tool.lsof" "lsof" "lsof" "$(doctor_pkg_install_hint lsof)"
    check_command "tool.zstd" "zstd" "zstd" "$(doctor_pkg_install_hint zstd)"
    check_cosign_version
    # minisign (#375): the MCP Agent Mail (>= 0.3.31) and CAAM (>= 0.1.18)
    # installers verify release signatures with it and fail closed without it.
    check_command "tool.minisign" "minisign (Agent Mail/CAAM release verification)" "minisign" "$(doctor_pkg_install_hint minisign)"
    check_command "tool.dig" "dig (dnsutils)" "dig" "$(doctor_pkg_install_hint dnsutils bind)"
    check_command "tool.nc" "nc (netcat-openbsd)" "nc" "$(doctor_pkg_install_hint netcat-openbsd openbsd-netcat)"
    check_command "tool.sg" "ast-grep" "ast-grep" "cargo install ast-grep --locked"

    blank_line
}

# Check coding agents
check_agents() {
    section "Agents"

    check_command "agent.claude" "Claude Code" "claude" "$(fix_for_module "agents.claude")"
    check_command "agent.codex" "Codex CLI" "codex" "$(fix_for_module "agents.codex")"
    check_command "agent.antigravity" "Antigravity CLI" "agy" "$(fix_for_module "agents.antigravity")"

    # Check aliases are defined in the zshrc
    local alias_fix
    local target_zshrc=""
    alias_fix="$(fix_for_module "shell.omz")"
    target_zshrc="$(_acfs_doctor_find_project_path "zsh/acfs.zshrc" 2>/dev/null || true)"
    if grep -q "^alias cc=" "$target_zshrc" 2>/dev/null; then
        check "agent.alias.cc" "cc alias" "pass"
    else
        check "agent.alias.cc" "cc alias" "warn" "not in zshrc" "$alias_fix"
    fi

    if grep -q "^alias cod=" "$target_zshrc" 2>/dev/null; then
        check "agent.alias.cod" "cod alias" "pass"
    else
        check "agent.alias.cod" "cod alias" "warn" "not in zshrc" "$alias_fix"
    fi

    # agy is defined as an alias or shell function in acfs.zshrc — the
    # Antigravity CLI, successor to the retired gmi/Gemini CLI (the forward path).
    if grep -q "^agy()" "$target_zshrc" 2>/dev/null || grep -q "^alias agy=" "$target_zshrc" 2>/dev/null; then
        check "agent.alias.agy" "agy alias/function" "pass"
    else
        check "agent.alias.agy" "agy alias/function" "warn" "not in zshrc" "$alias_fix"
    fi

    # gmi is defined as an alias or shell function in acfs.zshrc — LEGACY
    # (Gemini CLI retired 2026-06-18; kept only for reading old ~/.gemini/tmp history)
    if grep -q "^gmi()" "$target_zshrc" 2>/dev/null || grep -q "^alias gmi=" "$target_zshrc" 2>/dev/null; then
        check "agent.alias.gmi" "gmi alias/function" "pass"
    else
        check "agent.alias.gmi" "gmi alias/function" "warn" "not in zshrc" "$alias_fix"
    fi

    # Check for PATH conflicts (bead hi7)
    # Claude Code native install should be in ~/.local/bin, not bun/npm
    check_agent_path_conflicts

    blank_line
}

# Check for agent PATH conflicts (bead hi7)
# Native installations should take precedence over package manager versions
check_agent_path_conflicts() {
    doctor_skip_unselected_check "agent.path.claude" "Claude Code path" && return 0
    local doctor_ci="${ACFS_DOCTOR_CI:-false}"
    local expected_native_path=""
    expected_native_path="$(doctor_runtime_home)/.local/bin/claude"

    local claude_path
    claude_path="$(doctor_binary_path claude 2>/dev/null || true)"

    if [[ -z "$claude_path" ]]; then
        return 0  # Not installed, skip
    fi

    # Native install should be in ~/.local/bin
    if [[ "$claude_path" == "$expected_native_path" ]]; then
        check "agent.path.claude" "Claude Code path" "pass" "native ($claude_path)"
    elif [[ "$claude_path" == *".bun"* ]] || [[ "$claude_path" == *"node_modules"* ]]; then
        if [[ "$doctor_ci" == "true" ]]; then
            check "agent.path.claude" "Claude Code path" "pass" "using bun/npm version (expected in CI): $claude_path"
        else
            # Package manager version - warn about potential conflicts
            check "agent.path.claude" "Claude Code path" "warn" \
                "using bun/npm version ($claude_path)" \
                "Switch to native: acfs update --force --agents-only (removes bun version, installs native)"
        fi
    else
        # Some other path - just note it
        check "agent.path.claude" "Claude Code path" "pass" "$claude_path"
    fi
}

# Check DCG hook registration status
check_dcg_hook_status() {
    doctor_skip_unselected_check "stack.dcg" "DCG" && return 0
    if ! doctor_binary_exists "dcg"; then
        check "stack.dcg" "DCG" "$(doctor_optional_failure_status stack.dcg warn)" "not installed" \
            "Re-run: $(fix_for_module stack.dcg)"
        return
    fi

    local version="" probe_status=0
    version=$(get_version_line "dcg") || probe_status=$?
    if [[ "$probe_status" -ne 0 ]]; then
        doctor_report_version_failure "stack.dcg" "DCG" "$probe_status" \
            "Re-run: $(fix_for_module stack.dcg)" "$(doctor_optional_failure_status stack.dcg warn)"
        return 0
    fi

    if ! doctor_binary_exists "claude"; then
        check "stack.dcg" "DCG ($version)" "warn" "Claude Code not found for hook registration" \
            "Install Claude Code, then run: dcg install"
        return
    fi

    local settings_file=""
    local settings_home=""
    local current_user="" config_dir=""
    settings_home="$(doctor_runtime_home)"
    current_user="$(_acfs_doctor_resolve_current_user 2>/dev/null || true)"
    if [[ -n "${CLAUDE_CONFIG_DIR:-}" && -n "$current_user" \
        && "${TARGET_USER:-$current_user}" == "$current_user" ]]; then
        # Match the repair's profile selection. An explicit directory is
        # authoritative even when its settings are absent or unregistered;
        # a hook in an inactive default profile cannot protect this profile.
        case "$CLAUDE_CONFIG_DIR" in
            '~') config_dir="$settings_home" ;;
            \~/*) config_dir="$settings_home/${CLAUDE_CONFIG_DIR#\~/}" ;;
            /*) config_dir="$CLAUDE_CONFIG_DIR" ;;
            *) config_dir="$PWD/$CLAUDE_CONFIG_DIR" ;;
        esac
        config_dir="${config_dir%/}"
        if [[ -z "$config_dir" || "$config_dir" == / || "$config_dir" == *$'\n'* || "$config_dir" == *$'\r'* ]]; then
            check "stack.dcg" "DCG ($version)" "warn" \
                "cannot verify an invalid Claude configuration directory" "" false
            return 0
        fi
        settings_file="$config_dir/settings.json"
    elif [[ -f "$settings_home/.claude/settings.json" ]]; then
        settings_file="$settings_home/.claude/settings.json"
    elif [[ -f "$settings_home/.config/claude/settings.json" ]]; then
        settings_file="$settings_home/.config/claude/settings.json"
    fi

    if [[ -z "$settings_file" || ! -f "$settings_file" ]]; then
        check "stack.dcg" "DCG ($version)" "warn" "hook not registered (settings.json missing)" \
            "Run: dcg install"
        return
    fi

    if _acfs_doctor_claude_settings_has_command_hook "$settings_file" '(^|[[:space:]/])dcg([[:space:]]|$)'; then
        check "stack.dcg" "DCG ($version)" "pass" "installed + hook registered"
    else
        check "stack.dcg" "DCG ($version)" "warn" "binary installed but hook not registered" \
            "Run: dcg install"
    fi
}

# Report credential storage metadata through the same passive collector as
# services setup. These checks do not authenticate, refresh, or invoke providers.
check_credential_sources() {
    local services_script="" runtime_home="" jq_bin="" bash_bin="" timeout_bin=""
    local metadata="" raw="" service="" state="" source="" remediation="" status="" guidance=""
    local -a selected_services=()
    section "Credential sources (authentication unverified)"
    for service in claude codex antigravity gemini vercel supabase wrangler; do
        doctor_skip_unselected_check "credential.source.$service" "$service credential source" && continue
        selected_services+=("$service")
    done
    if [[ ${#selected_services[@]} -eq 0 ]]; then
        blank_line
        return 0
    fi
    services_script="$(_acfs_doctor_find_scripts_script "services-setup.sh" 2>/dev/null || true)"
    runtime_home="$(_acfs_doctor_existing_abs_nonroot_dir "${TARGET_HOME:-}" 2>/dev/null || true)"
    jq_bin="$(_acfs_doctor_system_binary_path jq 2>/dev/null || true)"
    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null || true)"
    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"

    if [[ -z "$services_script" || -z "$runtime_home" || -z "$jq_bin" || -z "$bash_bin" || -z "$timeout_bin" ]] ||
        ! metadata="$(
            set +x
            set -o pipefail
            raw="$("$timeout_bin" -k 1 "${ACFS_DOCTOR_CREDENTIAL_TIMEOUT:-5}" "$bash_bin" -c '
                set +x
                source "$1" >/dev/null || exit 2
                TARGET_HOME="$2"
                shift 2
                services_setup_credential_status_json "$@"
            ' _ "$services_script" "$runtime_home" "${selected_services[@]}" 2>/dev/null)" || exit 1
            printf '%s' "$raw" | "$jq_bin" -ers --arg expected "${selected_services[*]}" '
                def member($allowed): . as $v | $allowed | index($v) != null;
                if length != 1 then error("invalid report count") else .[0] end
                | select(.schema_version == 1 and .kind == "acfs.credential_status" and
                    .read_only == true and .status == "pass" and .summary.required_unmet == 0 and
                    .safety.provider_validation_performed == false and
                    (.services | type) == "array")
                | select(([.services[].service] | sort) == ($expected | split(" ") | sort))
                | select(all(.services[];
                    (.state | member(["missing","placeholder","shell_configured","file_configured","expired","refresh_required","vault_backed","unknown"])) and
                    (.source | member(["none","environment","file","vault"])) and
                    .requirement == "optional" and .authentication == "unverified" and
                    (.remediation | member(["replace_or_unset_placeholder","inspect_local_config","configure_when_needed","validate_before_use","refresh_or_reauthenticate","resolve_vault_reference"]))))
                | .services[] | [.service,.state,.source,.remediation] | @tsv
            ' 2>/dev/null
        )"; then
        check "credential.sources" "Credential source metadata: unknown (authentication unverified)" "warn" \
            "state=unknown; authentication=unverified; capture_failed" \
            "inspect_local_config: run acfs services-setup --credential-status; check collector dependencies and target context"
        return 0
    fi

    while IFS=$'\t' read -r service state source remediation; do
        case "$state" in
            missing) status=skip; guidance="optional; configure this service when needed" ;;
            placeholder) status=warn; guidance="replace or unset the placeholder before using this service" ;;
            unknown) status=warn; guidance="inspect local credential config; storage status is unknown" ;;
            expired|refresh_required) status=warn; guidance="use the provider CLI to refresh or sign in again; stored refresh tokens are unverified" ;;
            vault_backed) status=warn; guidance="resolve the declared Vault reference into the provider environment or credential file, then validate before use" ;;
            *) status=pass; guidance="stored candidate found; validate authentication before use" ;;
        esac
        check "credential.source.$service" "$service credential source: $state ($source; authentication unverified)" "$status" \
            "state=$state; source=$source; requirement=optional; authentication=unverified; remediation=$remediation" \
            "$remediation: $guidance"
    done <<< "$metadata"
    blank_line
}

# Probe Tailscale before interpreting its status body. A failing process can
# still print plausible JSON; neither that body nor an unbounded fallback may
# certify a working install. Login and inconclusive probes remain manual.
check_tailscale() {
    doctor_skip_unselected_check "network.tailscale" "Tailscale" && return 0
    local doctor_ci="${ACFS_DOCTOR_CI:-false}"
    local tailscale_bin="" timeout_bin="" jq_bin="" bash_bin="" cat_bin=""
    local status_body="" backend_state="" probe_status=0
    local failure_status=""
    failure_status="$(doctor_optional_failure_status network.tailscale warn)"
    tailscale_bin="$(doctor_binary_path tailscale 2>/dev/null || true)"

    if [[ -z "$tailscale_bin" ]]; then
        if [[ "$doctor_ci" == true && "${ACFS_STATE_SELECTION_MODE:-legacy}" != scoped ]]; then
            check "network.tailscale" "Tailscale (not installed)" "pass" "ok in CI"
        else
            check "network.tailscale" "Tailscale" "$failure_status" "not installed" \
                "Install: $(doctor_tailscale_install_hint)"
        fi
        return 0
    fi

    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"
    jq_bin="$(_acfs_doctor_system_binary_path jq 2>/dev/null || true)"
    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null || true)"
    cat_bin="$(_acfs_doctor_system_binary_path cat 2>/dev/null || true)"
    if [[ -z "$timeout_bin" || -z "$jq_bin" || -z "$bash_bin" || -z "$cat_bin" ]]; then
        check "network.tailscale" "Tailscale" "fail" \
            "status verification unavailable (system timeout, jq, bash and cat are required)" "" false
        return 0
    fi

    # Preserve the five-second status deadline and the producer's exit code.
    # Keep its output pipe inside the guardian too: a launcher can exit while
    # its descendants retain stdout. The guardian kills the entire pipeline
    # after a further five-second grace, including TERM-resistant children.
    status_body="$(_acfs_doctor_run_bounded "$timeout_bin" 5 \
        "$bash_bin" --noprofile --norc -p -o pipefail -c '
            cat_bin=$1
            shift
            "$@" | "$cat_bin"
        ' _ "$cat_bin" "$tailscale_bin" status --json 2>/dev/null)" || probe_status=$?
    case "$probe_status" in
        0) ;;
        124|137|143)
            check_with_timeout_status "network.tailscale" "Tailscale" timeout \
                "status verification exceeded its 5s deadline or was terminated" \
                "Inspect tailscaled before retrying: sudo systemctl status tailscaled"
            return 0
            ;;
        2|125|126|127)
            check "network.tailscale" "Tailscale" "fail" \
                "status verification unavailable (exit $probe_status); verify system timeout, bash, sleep and the Tailscale executable" "" false
            return 0
            ;;
        *)
            check "network.tailscale" "Tailscale" "$failure_status" \
                "status verification failed (exit $probe_status)" \
                "Inspect tailscaled before retrying: sudo systemctl status tailscaled" false
            return 0
            ;;
    esac

    if ! backend_state="$(printf '%s' "$status_body" | "$jq_bin" -er -s '
        if length == 1 and (.[0] | type) == "object" then
            .[0].BackendState | select(type == "string" and length > 0)
        else empty end
    ' 2>/dev/null)"; then
        check "network.tailscale" "Tailscale" "warn" \
            "invalid status response; connection state could not be verified" "" false
        return 0
    fi

    case "$backend_state" in
        Running)
            check "network.tailscale" "Tailscale" "pass" "connected"
            ;;
        NeedsLogin)
            if [[ "$doctor_ci" == true ]]; then
                check "network.tailscale" "Tailscale (needs login)" "pass" "expected in CI"
            else
                check "network.tailscale" "Tailscale" "warn" "needs login" "Run: sudo tailscale up" false
            fi
            ;;
        *)
            check "network.tailscale" "Tailscale" "warn" "$backend_state" "Run: sudo tailscale up" false
            ;;
    esac
}

# Check cloud tools
check_cloud() {
    section "Cloud/DB"

    local doctor_ci="${ACFS_DOCTOR_CI:-false}"

    check_optional_command "cloud.vault" "Vault" "vault"
    check_optional_command "cloud.postgres" "PostgreSQL" "psql"
    check_optional_command "cloud.wrangler" "Wrangler" "wrangler" "bun install -g --trust wrangler@latest"
    check_optional_command "cloud.supabase" "Supabase CLI" "supabase" "acfs update --cloud-only --force"
    check_optional_command "cloud.vercel" "Vercel CLI" "vercel" "bun install -g --trust vercel@latest"

    check_tailscale

    # The SSH fixers can install and start a network service or rewrite its
    # configuration. A subset install without SSH must never reach either
    # probe or offer either repair, including with --fix --yes.
    if doctor_skip_unselected_check "network.ssh_server" "SSH server"; then
        doctor_skip_unselected_check "network.ssh_keepalive" "SSH keepalive"
        blank_line
        return 0
    fi

    # SSH server installed and running (fixes #161)
    # Fresh installs (WSL, VM, containers) may not have openssh-server
    local sshd_bin=""
    local systemctl_bin=""
    sshd_bin="$(_acfs_doctor_system_binary_path sshd 2>/dev/null || true)"
    systemctl_bin="$(_acfs_doctor_system_binary_path systemctl 2>/dev/null || true)"
    if [[ -n "$sshd_bin" ]] || [[ -f /etc/ssh/sshd_config ]]; then
        if [[ -n "$systemctl_bin" && -d /run/systemd/system ]]; then
            if "$systemctl_bin" is-active --quiet ssh 2>/dev/null || "$systemctl_bin" is-active --quiet sshd 2>/dev/null; then
                check "network.ssh_server" "SSH server" "pass" "installed and running"
            else
                check "network.ssh_server" "SSH server" "warn" "installed but not running" \
                    "$(doctor_ssh_server_start_hint)"
            fi
        else
            check "network.ssh_server" "SSH server" "pass" "installed (no systemd)"
        fi
    else
        if [[ "$doctor_ci" == "true" ]]; then
            check "network.ssh_server" "SSH server (not installed)" "pass" "ok in CI"
        else
            check "network.ssh_server" "SSH server" "warn" "not installed" \
                "$(doctor_ssh_server_install_hint)"
        fi
    fi

    # SSH keepalive configuration (prevents VPN/NAT disconnects)
    # Check both main config and sshd_config.d includes for ClientAliveInterval
    local keepalive_interval=""
    local keepalive_source=""

    # Check main sshd_config (allow leading whitespace, handle commented lines)
    if [[ -f /etc/ssh/sshd_config ]]; then
        keepalive_interval=$(grep -E '^[[:space:]]*ClientAliveInterval[[:space:]]+[0-9]+' /etc/ssh/sshd_config 2>/dev/null | { grep -v '^[[:space:]]*#' || true; } | tail -n1 | awk '{print $2}')
        [[ -n "$keepalive_interval" ]] && keepalive_source="sshd_config"
    fi

    # Check sshd_config.d includes (common on Ubuntu 22.04+)
    if [[ -z "$keepalive_interval" ]] && [[ -d /etc/ssh/sshd_config.d ]]; then
        for conf_file in /etc/ssh/sshd_config.d/*.conf; do
            [[ -f "$conf_file" ]] || continue
            local val
            val=$(grep -E '^[[:space:]]*ClientAliveInterval[[:space:]]+[0-9]+' "$conf_file" 2>/dev/null | { grep -v '^[[:space:]]*#' || true; } | tail -n1 | awk '{print $2}')
            if [[ -n "$val" ]]; then
                keepalive_interval="$val"
                keepalive_source="$(basename "$conf_file")"
                break
            fi
        done
    fi

    keepalive_interval="${keepalive_interval:-0}"
    if [[ "$keepalive_interval" -gt 0 ]] 2>/dev/null; then
        check "network.ssh_keepalive" "SSH keepalive" "pass" "ClientAliveInterval ${keepalive_interval}s (${keepalive_source})"
    else
        if [[ "$doctor_ci" == "true" ]]; then
            check "network.ssh_keepalive" "SSH keepalive (not configured)" "pass" "ok in CI"
        else
            check "network.ssh_keepalive" "SSH keepalive" "warn" "not configured (optional)" "$(fix_for_module "network.ssh_keepalive")"
        fi
    fi

    blank_line
}

# Inspect ordinary `ntm spawn` commands too: a working NTM version does not
# establish that its configuration honors this installation's Safe mode.
# This probe is read-only; custom provider commands require operator review.
check_ntm_launch_policy() {
    [[ "${ACFS_STATE_INSTALL_MODE:-}" == safe ]] || return 0
    state_module_is_selected stack.ntm || return 0
    local ntm_bin=""
    ntm_bin="$(doctor_binary_path ntm 2>/dev/null || true)"
    [[ -n "$ntm_bin" ]] || return 0

    local helper="" python_bin="" jq_bin="" env_bin="" target_home=""
    local label="NTM Safe-mode launch policy"
    helper="$(_acfs_doctor_find_lib_script ntm_policy.py 2>/dev/null || true)"
    python_bin="$(_acfs_doctor_system_binary_path python3 2>/dev/null || true)"
    jq_bin="$(_acfs_doctor_system_binary_path jq 2>/dev/null || true)"
    env_bin="$(_acfs_doctor_system_binary_path env 2>/dev/null || true)"
    target_home="$(doctor_runtime_home)"
    if [[ -z "$helper" || -z "$python_bin" || -z "$jq_bin" || -z "$env_bin" \
        || "${DOCTOR_SELECTION_STATE_FILE:-}" != /* ]]; then
        check stack.ntm_policy "$label" warn \
            "launch policy inspection unavailable (installed policy helper, Python, jq and saved checkpoint required)" "" false
        return 0
    fi

    local -a arguments=("$env_bin" -u BASH_ENV -u ENV)
    if [[ "$(_acfs_doctor_resolve_current_user 2>/dev/null || true)" != "$TARGET_USER" ]]; then
        # The invoking account's selectors cannot describe another user's
        # native NTM configuration, regardless of the privilege transport.
        arguments+=(-u NTM_CONFIG -u XDG_CONFIG_HOME)
    fi
    arguments+=("$python_bin" -I "$helper" audit
        --project "${PWD:-$target_home}" --state-file "$DOCTOR_SELECTION_STATE_FILE"
        --target-home "$target_home" --target-user "$TARGET_USER" --ntm-binary "$ntm_bin")
    local policy_command="" output="" probe_status=0 report_status="" providers="" fix=""
    printf -v policy_command '%q ' "${arguments[@]}"
    output="$(BASH_ENV='' ENV='' _doctor_run_manifest_check target_user "$policy_command" 2>/dev/null)" || probe_status=$?
    case "$probe_status" in
        124|137|143)
            check_with_timeout_status stack.ntm_policy "$label" timeout \
                "launch policy inspection exceeded its ${DEEP_CHECK_TIMEOUT:-15}s deadline or was terminated"
            return 0
            ;;
    esac
    if ! "$jq_bin" -e --argjson exit_status "$probe_status" '
        def providers:
            type == "array" and length == (unique | length)
            and all(.[]; IN("claude", "codex", "agy", "gemini", "grok", "omp", "opencode", "pi"));
        .schema == "acfs.ntm-policy-audit.v1" and .mode == "safe"
        and (.checked_providers | providers)
        and (.unsafe_providers | providers)
        and (.unverified_providers | providers)
        and ((.unsafe_providers - .checked_providers) | length == 0)
        and ((.unverified_providers - .checked_providers) | length == 0)
        and .status == (if (.unsafe_providers | length) > 0 then "fail"
                        elif (.unverified_providers | length) > 0 then "warn"
                        elif (.checked_providers | length) > 0 then "pass" else "skip" end)
        and $exit_status == (if .status == "fail" then 1 else 0 end)
    ' <<< "$output" >/dev/null 2>&1; then
        check stack.ntm_policy "$label" warn \
            "launch policy could not be verified; inspect the selected checkpoint and NTM configuration" "" false
        return 0
    fi
    report_status="$("$jq_bin" -r '.status' <<< "$output")"
    fix="Re-run: $(fix_for_module stack.ntm); review custom NTM commands separately"
    case "$report_status" in
        fail)
            providers="$("$jq_bin" -r '.unsafe_providers | join(", ")' <<< "$output")"
            check stack.ntm_policy "$label" fail \
                "NTM commands do not honor the selected Safe-mode policy: $providers" "$fix" false
            ;;
        warn)
            providers="$("$jq_bin" -r '.unverified_providers | join(", ")' <<< "$output")"
            check stack.ntm_policy "$label" warn \
                "custom or stale NTM provider commands require review: $providers" "$fix" false
            ;;
        pass)
            providers="$("$jq_bin" -r '.checked_providers | join(", ")' <<< "$output")"
            check stack.ntm_policy "$label" pass \
                "selected NTM provider commands honor saved Safe mode: $providers" "" false
            ;;
        skip)
            check_skipped stack.ntm_policy "$label" "no selected installed provider commands to inspect"
            ;;
    esac
}

# Check Agent Flywheel stack
check_stack() {
    local ubs_bin=""
    local bv_path=""
    local am_bin=""
    local ru_bin=""

    section "Agent Flywheel stack"

    check_command "stack.ntm" "NTM" "ntm" \
        "Re-run: $(fix_for_module stack.ntm)"
    check_ntm_launch_policy
    check_command "stack.slb" "SLB" "slb" \
        "Re-run: $(fix_for_module stack.slb)"

    # UBS - custom check
    if doctor_skip_unselected_check "stack.ubs" "UBS"; then
        :
    elif ubs_bin="$(doctor_binary_path ubs 2>/dev/null || true)" && [[ -n "$ubs_bin" ]]; then
        check_command "stack.ubs" "UBS" "$ubs_bin" \
            "Re-run: $(fix_for_module stack.ultimate_bug_scanner)"
    else
        check "stack.ubs" "UBS" "fail" "not found" \
            "Re-run: $(fix_for_module stack.ultimate_bug_scanner)"
    fi

    # Beads Viewer - custom check to detect gcloud 'bv' shadowing
    if doctor_skip_unselected_check "stack.bv" "Beads Viewer"; then
        :
    elif bv_path="$(doctor_binary_path bv 2>/dev/null || true)" && [[ -n "$bv_path" ]]; then
        local version
        # Check if the resolved bv is gcloud's BigQuery Visualizer
        if [[ "$bv_path" == *"google-cloud-sdk"* ]]; then
            check "stack.bv" "Beads Viewer" "fail" "SHADOWED by gcloud bv at $bv_path" \
                "gcloud's 'bv' (BigQuery) is masking beads_viewer. Fix: Ensure ~/.local/bin is before gcloud in PATH, or re-run installer."
        elif version=$(get_version_line "$bv_path"); then
            # Also warn if gcloud's bv exists anywhere in PATH
            local gcloud_bv
            gcloud_bv=$(type -ap bv 2>/dev/null | grep "google-cloud-sdk" | head -1 || true)
            if [[ -n "$gcloud_bv" ]]; then
                check "stack.bv" "Beads Viewer ($version)" "warn" "gcloud bv exists at $gcloud_bv (but correctly shadowed)" \
                    "beads_viewer is correctly prioritized, but gcloud's bv exists. ACFS zshrc handles this."
            else
                check "stack.bv" "Beads Viewer ($version)" "pass" "installed"
            fi
        else
            local bv_probe_status=$?
            doctor_report_version_failure "stack.bv" "Beads Viewer" "$bv_probe_status" \
                "Re-run: $(fix_for_module stack.beads_viewer)"
        fi
    else
        check "stack.bv" "Beads Viewer" "fail" "not found" \
            "Re-run: $(fix_for_module stack.beads_viewer)"
    fi

    # CASS - custom check
    if doctor_skip_unselected_check "stack.cass" "CASS"; then
        :
    elif doctor_binary_exists "cass"; then
        check_command "stack.cass" "CASS" cass "Re-run: $(fix_for_module stack.cass)"
    else
        check "stack.cass" "CASS" "fail" "not found" \
            "Re-run: $(fix_for_module stack.cass)"
    fi

    check_command "stack.cm" "CASS Memory" "cm" \
        "Re-run: $(fix_for_module stack.cm)"
    check_command "stack.caam" "CAAM" "caam" \
        "Re-run: $(fix_for_module stack.caam)"

    # Check MCP Agent Mail
    local am_install_fix am_version am_label
    am_install_fix="Re-run: $(fix_for_module "stack.mcp_agent_mail")"
    am_label="MCP Agent Mail"

    if doctor_skip_unselected_check "stack.mcp_agent_mail" "$am_label"; then
        :
    elif am_bin="$(doctor_agent_mail_cli_path 2>/dev/null || true)" && [[ -n "$am_bin" ]]; then
        local curl_bin=""
        local id_bin=""
        local systemctl_bin=""
        local am_live=false
        local am_ready=false
        local am_readiness_body=""
        local am_readiness_url=""
        local am_version_status=0

        am_version=$(get_version_line "$am_bin") || am_version_status=$?
        am_label="MCP Agent Mail ($am_version)"
        curl_bin="$(_acfs_doctor_system_binary_path curl 2>/dev/null || true)"

        if [[ "$am_version_status" -eq 0 && -n "$curl_bin" ]] && "$curl_bin" -fsS --max-time 10 http://127.0.0.1:8765/health/liveness >/dev/null 2>&1; then
            am_live=true
            local am_ready_attempt=0
            for am_ready_attempt in 1 2 3 4; do
                for am_readiness_url in \
                    http://127.0.0.1:8765/health/readiness \
                    http://127.0.0.1:8765/health
                do
                    am_readiness_body="$("$curl_bin" -fsS --max-time 10 "$am_readiness_url" 2>/dev/null)" || continue
                    if printf '%s\n' "$am_readiness_body" | grep -Eq '"status"[[:space:]]*:[[:space:]]*"ready"([[:space:]]*[,}])'; then
                        am_ready=true
                        break 2
                    fi
                done
                if [[ "$am_ready_attempt" -lt 4 ]]; then
                    sleep 1
                fi
            done
        fi

        if [[ "$am_version_status" -ne 0 ]]; then
            doctor_report_version_failure "stack.mcp_agent_mail" "MCP Agent Mail" "$am_version_status" \
                "$am_install_fix" "$(doctor_optional_failure_status stack.mcp_agent_mail warn)"
        elif [[ "$am_live" != "true" ]]; then
            check "stack.mcp_agent_mail" "$am_label" "warn" "installed but service is not running" "$am_install_fix"
        elif [[ "$am_ready" != "true" ]]; then
            check "stack.mcp_agent_mail" "$am_label" "warn" "service is running but not ready" "$am_install_fix"
        elif {
            id_bin="$(_acfs_doctor_system_binary_path id 2>/dev/null || true)"
            systemctl_bin="$(_acfs_doctor_system_binary_path systemctl 2>/dev/null || true)"
            local am_uid=""
            local am_runtime_dir=""
            # Resolve TARGET_USER's UID, not the current process user's, so split-user
            # installs (running doctor as a different user than the service owner)
            # check the right systemd user bus. Fall back to current user only when
            # TARGET_USER is unset or equals the current user. (#281)
            if [[ -n "$id_bin" ]]; then
                if [[ -n "${TARGET_USER:-}" ]]; then
                    am_uid="$("$id_bin" -u "$TARGET_USER" 2>/dev/null || true)"
                fi
                [[ -z "$am_uid" ]] && am_uid="$("$id_bin" -u 2>/dev/null || true)"
            fi
            [[ -n "$am_uid" ]] && am_runtime_dir="/run/user/$am_uid"
            if [[ -d "$am_runtime_dir" ]]; then
                export XDG_RUNTIME_DIR="$am_runtime_dir"
                if [[ -S "$am_runtime_dir/bus" ]]; then
                    export DBUS_SESSION_BUS_ADDRESS="unix:path=$am_runtime_dir/bus"
                fi
            fi
            # When running doctor as a different user than TARGET_USER, the
            # current-process `systemctl --user` can't see TARGET_USER's session
            # bus — `--machine=TARGET_USER@.host` reaches it via systemd-run.
            local systemctl_user_args=(--user)
            if [[ -n "$systemctl_bin" ]] && [[ -n "${TARGET_USER:-}" ]] \
               && [[ "$TARGET_USER" != "$(${id_bin:-id} -un 2>/dev/null || true)" ]]; then
                systemctl_user_args=(--machine="${TARGET_USER}@.host" --user)
            fi
            # systemctl --user (especially via --machine) goes through D-Bus
            # and can hang on a wedged session bus; cap both probes.
            local am_systemctl_cmd=("$systemctl_bin")
            local am_timeout_bin=""
            am_timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"
            if [[ -n "$am_timeout_bin" ]] && [[ -n "$systemctl_bin" ]]; then
                am_systemctl_cmd=("$am_timeout_bin" 5 "$systemctl_bin")
            fi
            [[ -n "$systemctl_bin" ]] && "${am_systemctl_cmd[@]}" "${systemctl_user_args[@]}" show-environment >/dev/null 2>&1 && \
                ! "${am_systemctl_cmd[@]}" "${systemctl_user_args[@]}" is-active --quiet agent-mail.service >/dev/null 2>&1
        }; then
            check "stack.mcp_agent_mail" "$am_label" "warn" \
                "HTTP endpoint is healthy but agent-mail.service is inactive; rerun install/update to migrate off the fallback launcher" \
                "$am_install_fix"
        elif [[ "$DEEP_MODE" == "true" ]]; then
            local am_global_doctor_json am_project_doctor_json am_project_path am_details
            local am_repair_fix='Run: am doctor drain --json; follow its supervisor stop instructions, re-run drain, then run am doctor repair --yes && am doctor fix --yes only when safe_to_mutate=true'

            # `am doctor check` validates live mailbox/archive state, not just the
            # ACFS install surface. Keep it in --deep so normal installer canaries
            # do not warn on unrelated mailbox hygiene after proving the service.
            am_global_doctor_json="$(agent_mail_doctor_check_json || true)"
            if [[ -z "$am_global_doctor_json" ]]; then
                check "stack.mcp_agent_mail" "$am_label" "warn" \
                    "service healthy but doctor check timed out or returned invalid output" \
                    "$am_repair_fix"
            elif ! agent_mail_doctor_is_healthy "$am_global_doctor_json"; then
                am_details="$(agent_mail_doctor_summary "$am_global_doctor_json")"
                check "stack.mcp_agent_mail" "$am_label" "warn" \
                    "${am_details:-global doctor check reported unhealthy state}" \
                    "$am_repair_fix"
            else
                am_project_path="$(git rev-parse --show-toplevel 2>/dev/null || true)"
                if [[ -n "$am_project_path" ]]; then
                    am_project_doctor_json="$(agent_mail_doctor_check_json "$am_project_path" || true)"
                    if [[ -z "$am_project_doctor_json" ]]; then
                        check "stack.mcp_agent_mail" "$am_label" "warn" \
                            "service healthy but current-project doctor check timed out or returned invalid output" \
                            "$am_repair_fix"
                    elif ! agent_mail_doctor_is_healthy "$am_project_doctor_json"; then
                        am_details="$(agent_mail_doctor_summary "$am_project_doctor_json")"
                        check "stack.mcp_agent_mail" "$am_label" "warn" \
                            "current project unhealthy: ${am_details:-project doctor check reported unhealthy state}" \
                            "$am_repair_fix"
                    else
                        check "stack.mcp_agent_mail" "$am_label" "pass" "service healthy; doctor check OK"
                    fi
                else
                    check "stack.mcp_agent_mail" "$am_label" "pass" "service healthy; doctor check OK"
                fi
            fi
        else
            check "stack.mcp_agent_mail" "$am_label" "pass" "service healthy"
        fi
    elif [[ -d "$(doctor_runtime_home)/mcp_agent_mail" ]]; then
        local runtime_home=""
        runtime_home="$(doctor_runtime_home)"
        if [[ -x "$runtime_home/mcp_agent_mail/am" ]] && ! doctor_agent_mail_cli_path >/dev/null 2>&1; then
            check "symlink.am" "$am_label" "warn" \
                "binary exists at ~/mcp_agent_mail/am but symlink missing from ~/.local/bin/am" \
                "Fix: ln -sf ~/mcp_agent_mail/am ~/.local/bin/am (or run: acfs doctor --fix)"
        else
            check "stack.mcp_agent_mail" "$am_label" "$(doctor_optional_failure_status stack.mcp_agent_mail warn)" \
                "install directory present but am CLI is missing" "$am_install_fix"
        fi
    else
        check "stack.mcp_agent_mail" "$am_label" "$(doctor_optional_failure_status stack.mcp_agent_mail warn)" \
            "not installed" "$am_install_fix"
    fi

    # Check RU (Repo Updater)
    if doctor_skip_unselected_check "stack.ru" "RU (Repo Updater)"; then
        :
    elif ru_bin="$(doctor_binary_path ru 2>/dev/null || true)" && [[ -n "$ru_bin" ]]; then
        check_optional_command "stack.ru" "RU" "$ru_bin" "Re-run: $(fix_for_module stack.ru)"
    else
        check "stack.ru" "RU (Repo Updater)" "$(doctor_optional_failure_status stack.ru warn)" "not installed" \
            "Re-run: $(fix_for_module stack.ru)"
    fi

    # Check beads_rust (br) - local-first issue tracker.
    # Resolve against the target user's install first so a binary that exists
    # only in the invoking shell does not create a false pass.
    local _br_bin=""
    _br_bin="$(doctor_binary_path br 2>/dev/null || true)"
    if doctor_skip_unselected_check "stack.beads_rust" "beads_rust (br)"; then
        :
    elif [[ -n "$_br_bin" ]]; then
        check_optional_command "stack.beads_rust" "beads_rust" "$_br_bin" \
            "Re-run: $(fix_for_module stack.beads_rust)"
    else
        check "stack.beads_rust" "beads_rust (br)" "$(doctor_optional_failure_status stack.beads_rust warn)" "not installed" \
            "Re-run: $(fix_for_module stack.beads_rust)"
    fi

    # Check meta_skill (ms)
    local ms_bin=""
    ms_bin="$(doctor_binary_path ms 2>/dev/null || true)"
    if doctor_skip_unselected_check "stack.meta_skill" "meta_skill"; then
        :
    elif [[ -n "$ms_bin" ]]; then
        check_optional_command "stack.meta_skill" "meta_skill" "$ms_bin" \
            "Re-run: $(fix_for_module stack.meta_skill)"
    else
        # Detect architecture to give the right install advice
        local _ms_arch _ms_os _ms_fix
        _ms_arch="$(uname -m 2>/dev/null || echo unknown)"
        _ms_os="$(uname -s 2>/dev/null || echo unknown)"
        _ms_fix="Re-run: $(fix_for_module stack.meta_skill)"

        # Releases publish checksummed x86_64/aarch64 Linux and macOS archives.
        # aarch64 Linux has been per-release (v0.2.0 and v0.2.3, not v0.2.1-0.2.2);
        # the pinned installer fails closed when the current release lacks it.
        case "${_ms_arch}-${_ms_os}" in
            x86_64-Linux|aarch64-Linux|arm64-Linux|x86_64-Darwin|arm64-Darwin|aarch64-Darwin)
                check "stack.meta_skill" "meta_skill (ms)" "$(doctor_optional_failure_status stack.meta_skill warn)" \
                    "not installed" "$_ms_fix"
                ;;
            *)
                _ms_fix="meta_skill has no checksum-anchored installer for ${_ms_arch}-${_ms_os}; wait for a verified release artifact"
                check "stack.meta_skill" "meta_skill (ms)" "$(doctor_optional_failure_status stack.meta_skill warn)" \
                    "not installed" "$_ms_fix"
                ;;
        esac
    fi

    # Check rch (Remote Compilation Helper)
    # RCH can be installed in several locations: PATH, ~/.local/bin, ~/.cargo/bin, or ~/remote_compilation_helper
    local rch_bin=""
    local runtime_home=""
    runtime_home="$(doctor_runtime_home)"

    rch_bin="$(doctor_binary_path rch 2>/dev/null || true)"
    if [[ -z "$rch_bin" && -x "$runtime_home/remote_compilation_helper/rch" ]]; then
        rch_bin="$runtime_home/remote_compilation_helper/rch"
    fi

    if doctor_skip_unselected_check "stack.rch" "Remote Compilation Helper"; then
        :
    elif [[ -n "$rch_bin" ]] && [[ -x "$rch_bin" ]]; then
        check_optional_command "stack.rch" "rch" "$rch_bin" "Re-run: $(fix_for_module stack.rch)"
    else
        # Also check if RCH config exists (indicates partial/previous install)
        if [[ -f "$runtime_home/.config/rch/config.toml" ]] || [[ -d "$runtime_home/remote_compilation_helper" ]]; then
            check "stack.rch" "rch (Remote Compilation Helper)" "$(doctor_optional_failure_status stack.rch warn)" \
                "config exists but binary not in PATH" "Add rch to PATH or re-run: $(fix_for_module stack.rch)"
        else
            check "stack.rch" "rch (Remote Compilation Helper)" "$(doctor_optional_failure_status stack.rch warn)" "not installed" \
                "Re-run: $(fix_for_module stack.rch)"
        fi
    fi

    # Check wa (WezTerm Automata) - optional
    local wa_bin=""
    wa_bin="$(doctor_binary_path wa 2>/dev/null || true)"
    if doctor_skip_unselected_check "stack.wezterm_automata" "WezTerm Automata"; then
        :
    elif [[ -n "$wa_bin" ]]; then
        check_optional_command "stack.wezterm_automata" "wezterm_automata" "$wa_bin" \
            "$(fix_for_module stack.wezterm_automata)"
    else
        check_missing_optional_command "stack.wezterm_automata" "wezterm_automata (wa)"
    fi

    # Check brenner (Brenner Bot) - optional
    local brenner_bin=""
    brenner_bin="$(doctor_binary_path brenner 2>/dev/null || true)"
    if doctor_skip_unselected_check "stack.brenner_bot" "Brenner Bot"; then
        :
    elif [[ -n "$brenner_bin" ]]; then
        check_optional_command "stack.brenner_bot" "brenner_bot" "$brenner_bin" \
            "$(fix_for_module stack.brenner_bot)"
    else
        check_missing_optional_command "stack.brenner_bot" "brenner_bot"
    fi

    # Check DCG (Destructive Command Guard)
    check_dcg_hook_status

    # Check acfs-nightly-update timer (systemd user unit)
    # Gracefully handle missing systemd user session (curl|bash installs as
    # root don't have a D-Bus session, so systemctl --user always fails).
    if doctor_skip_unselected_check "acfs.nightly" "Nightly auto-update timer"; then
        blank_line
        return 0
    fi
    local _nightly_status="unknown"
    local systemctl_bin=""
    systemctl_bin="$(_acfs_doctor_system_binary_path systemctl 2>/dev/null || true)"
    if [[ -n "$systemctl_bin" && -d /run/systemd/system ]]; then
        # Try to access the user session; if no D-Bus, fall back to checking
        # the unit file exists on disk instead.
        local _target_home=""
        _target_home="$(doctor_runtime_home)"
        local _nightly_unit_file="${_target_home}/.config/systemd/user/acfs-nightly-update.timer"
        # When doctor runs as a different user than TARGET_USER (e.g. root),
        # the current-process `systemctl --user` queries the wrong (or no)
        # instance — reach TARGET_USER's session via --machine. Cap the call:
        # a wedged session bus can hang it indefinitely.
        local _nightly_systemctl_cmd=("$systemctl_bin" --user)
        if [[ -n "${TARGET_USER:-}" ]] \
           && [[ "$TARGET_USER" != "$(id -un 2>/dev/null || true)" ]]; then
            _nightly_systemctl_cmd=("$systemctl_bin" --machine="${TARGET_USER}@.host" --user)
        fi
        local _nightly_timeout_bin=""
        _nightly_timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"
        if [[ -n "$_nightly_timeout_bin" ]]; then
            _nightly_systemctl_cmd=("$_nightly_timeout_bin" 5 "${_nightly_systemctl_cmd[@]}")
        fi
        if "${_nightly_systemctl_cmd[@]}" is-enabled acfs-nightly-update.timer &>/dev/null 2>&1; then
            _nightly_status="enabled"
        elif [[ -f "$_nightly_unit_file" ]]; then
            _nightly_status="unit_exists"
        else
            _nightly_status="missing"
        fi
    else
        _nightly_status="no_systemd"
    fi
    report_nightly_timer_status "$_nightly_status"

    blank_line
}

# Usage: report_nightly_timer_status <enabled|unit_exists|no_systemd|missing>
report_nightly_timer_status() {
    doctor_skip_unselected_check "acfs.nightly" "Nightly auto-update timer" && return 0
    case "${1:-missing}" in
        enabled)
            check "acfs.nightly" "Nightly auto-update timer" "pass" "enabled"
            ;;
        unit_exists)
            check "acfs.nightly" "Nightly auto-update timer" "warn" \
                "unit file exists but timer not enabled (no D-Bus user session?)" \
                "loginctl enable-linger \$(whoami) && systemctl --user enable --now acfs-nightly-update.timer"
            ;;
        no_systemd)
            check "acfs.nightly" "Nightly auto-update timer" "skip" \
                "no systemd or no user session (expected for noninteractive root installs)"
            ;;
        *)
            # An install run with --skip acfs.nightly records the opt-out; an
            # absent timer is then the user's choice, not a defect (#476).
            if [[ "${ACFS_STATE_SELECTION_MODE:-legacy}" != scoped ]] &&
               _doctor_module_skipped_at_install "acfs.nightly"; then
                check "acfs.nightly" "Nightly auto-update timer" "skip" \
                    "not installed (skipped during installation)"
            else
                check "acfs.nightly" "Nightly auto-update timer" "$(doctor_optional_failure_status acfs.nightly warn)" \
                    "not installed (optional)" \
                    "$(fix_for_module "acfs.nightly")"
            fi
            ;;
    esac
}

# ============================================================
# Managed service binary drift (issue #381)
# ============================================================
# A tool update replaces the file on disk while the live service keeps running
# the executable it started with. `cass --version` then reports the new release
# although the running watcher still executes the old code. Delegate the
# comparison to acfs-services.sh, which inspects what each SERVICE runs
# (/proc/<pid>/exe) rather than what the caller's PATH resolves.
check_service_binary_drift() {
    local service_manager="" drift_output="" drift_command=""
    local service="" service_id="" state="" detail="" entry="" module=""
    local env_bin="" bash_bin="" timeout_bin=""
    local target_home="" target_bin="" target_path="" state_file=""
    local selection_status=0 drift_status=0
    local valid=true has_stale=false
    local -a drift_argv=()
    local -A expected_services=() seen_services=()

    service_manager="$(_acfs_doctor_find_lib_script "acfs-services.sh" 2>/dev/null || true)"
    [[ -n "$service_manager" && -r "$service_manager" ]] || return 0

    # Use the already validated installation intent. A small installation
    # with no managed services must not inspect another account's daemons.
    for entry in agent-mail:stack.mcp_agent_mail cm:stack.cm cass:stack.cass; do
        service="${entry%%:*}"
        module="${entry#*:}"
        selection_status=0
        state_module_is_selected "$module" || selection_status=$?
        case "$selection_status" in
            0) expected_services["$service"]=1 ;;
            1) ;;
            *)
                check "services.binary_drift" "Managed service binary inspection" "warn" \
                    "inspection unavailable: installation selection is not valid" "" false
                return 0
                ;;
        esac
    done
    [[ ${#expected_services[@]} -gt 0 ]] || return 0

    env_bin="$(_acfs_doctor_system_binary_path env 2>/dev/null || true)"
    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null || true)"
    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"
    state_file="${DOCTOR_SELECTION_STATE_FILE:-}"
    if [[ -z "$env_bin" || -z "$bash_bin" || -z "$timeout_bin" || "$state_file" != /* ]]; then
        check "services.binary_drift" "Managed service binary inspection" "warn" \
            "inspection unavailable: env, bash, timeout and a validated checkpoint are required" "" false
        return 0
    fi

    target_home="$(doctor_runtime_home)"
    target_bin="$(_acfs_doctor_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$target_home" 2>/dev/null || true)"
    [[ -n "$target_bin" ]] || target_bin="$target_home/.local/bin"
    if ! target_path="$(ACFS_HOME="$target_home/.acfs" PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin doctor_runtime_path)"; then
        check "services.binary_drift" "Managed service binary inspection" "warn" \
            "inspection unavailable: the target command path could not be resolved" "" false
        return 0
    fi

    # Reuse the target-account runner, but never borrow the invoking shell's
    # service manager or tmux socket. Rebind the user bus after entering that
    # account, and pass the exact checkpoint Doctor has already accepted.
    drift_argv=(
        "$env_bin"
        -u BASH_ENV -u ENV -u XDG_RUNTIME_DIR -u DBUS_SESSION_BUS_ADDRESS
        -u DBUS_SESSION_BUS_PID -u DBUS_SYSTEM_BUS_ADDRESS -u DBUS_STARTER_ADDRESS
        -u DBUS_STARTER_BUS_TYPE -u SYSTEMD_BUS_ADDRESS -u SYSTEMD_HOST -u SYSTEMD_MACHINE
        -u TMUX -u TMUX_PANE -u TMUX_TMPDIR
        "PATH=$target_path" "ACFS_BIN_DIR=$target_bin"
        "ACFS_HOME=$target_home/.acfs" "ACFS_STATE_FILE=$state_file"
        "$bash_bin" --noprofile --norc -p -c '
            runtime_dir="/run/user/$EUID"
            if [[ -d "$runtime_dir" && ! -L "$runtime_dir" && -O "$runtime_dir" ]]; then
                export XDG_RUNTIME_DIR="$runtime_dir"
                if [[ -S "$runtime_dir/bus" && ! -L "$runtime_dir/bus" && -O "$runtime_dir/bus" ]]; then
                    export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus"
                fi
            fi
            # Keep capture inside the bounded child. An exited launcher must
            # not leave an orphaned output writer holding Doctor open.
            status=0
            output=$("$@") || status=$?
            printf "%s\n" "$output"
            exit "$status"
        ' acfs-service-context
        "$bash_bin" --noprofile --norc -p "$service_manager" drift --robot
    )
    printf -v drift_command '%q ' "${drift_argv[@]}"
    drift_output="$(BASH_ENV='' ENV='' _doctor_run_manifest_check target_user "$drift_command" 2>/dev/null)" \
        || drift_status=$?

    if [[ "$drift_status" -eq 124 || "$drift_status" -eq 137 || "$drift_status" -eq 143 ]]; then
        check_with_timeout_status "services.binary_drift" "Managed service binary inspection" "timeout" \
            "inspection exceeded its ${DEEP_CHECK_TIMEOUT}s deadline or was terminated"
        return 0
    elif [[ "$drift_status" -ne 0 && "$drift_status" -ne 1 ]]; then
        check "services.binary_drift" "Managed service binary inspection" "warn" \
            "inspection failed (exit $drift_status)" "" false
        return 0
    fi

    # Exit 1 is the service command's documented stale-binary verdict, but it
    # is also used for ordinary errors. Require a complete, consistent report
    # before presenting any restart suggestion.
    while IFS='|' read -r service state detail; do
        case "$service" in
            agent-mail|cm|cass) ;;
            *) valid=false; break ;;
        esac
        if [[ -z "${expected_services[$service]+present}" || -n "${seen_services[$service]+present}" || -z "$detail" ]]; then
            valid=false
            break
        fi
        case "$state" in
            stale) has_stale=true ;;
            ok|not-running|unknown) ;;
            *) valid=false; break ;;
        esac
        seen_services["$service"]=1
    done <<< "$drift_output"
    if [[ "$valid" != true || ${#seen_services[@]} -ne ${#expected_services[@]} ]] \
        || [[ "$drift_status" -eq 1 && "$has_stale" != true ]] \
        || [[ "$drift_status" -eq 0 && "$has_stale" == true ]]; then
        check "services.binary_drift" "Managed service binary inspection" "warn" \
            "inspection returned an invalid or incomplete service report" "" false
        return 0
    fi

    while IFS='|' read -r service state detail; do
        # Doctor report IDs use underscore-separated tokens; service commands
        # retain their canonical hyphenated names (notably agent-mail).
        service_id="${service//-/_}"
        case "$state" in
            stale)
                check "services.binary_drift.$service_id" \
                    "Managed service '$service' is running a replaced binary" \
                    "warn" "$detail" \
                    "Restart just this service at a quiescent moment: acfs services restart $service" false
                ;;
            unknown)
                check "services.binary_drift.$service_id" \
                    "Managed service '$service' binary inspection" \
                    "warn" "$detail" "" false
                ;;
        esac
    done <<< "$drift_output"
    return 0
}

# ============================================================
# Utility Tools Health Checks (bd-2gog)
# ============================================================
# Optional utility tools from the Dicklesworthstone ecosystem.
# These are non-fatal checks (skip status) since utilities are optional.
# ============================================================

check_utilities() {
    local util_bin=""

    section "Utility tools"

    # toon (Token-Optimized Notation; toon_rust, installer key tru)
    util_bin="$(doctor_binary_path toon 2>/dev/null || true)"
    if doctor_skip_unselected_check "util.tru" "toon (token notation)"; then
        :
    elif [[ -n "$util_bin" ]]; then
        check_optional_command "util.tru" "toon" "$util_bin" "$(fix_for_module utils.toon_rust)"
    else
        check_missing_optional_command "util.tru" "toon (token notation)"
    fi

    # rust_proxy (Transparent Proxy Routing)
    util_bin="$(doctor_binary_path rust_proxy 2>/dev/null || true)"
    if doctor_skip_unselected_check "util.rust_proxy" "rust_proxy"; then
        :
    elif [[ -n "$util_bin" ]]; then
        check_optional_command "util.rust_proxy" "rust_proxy" "$util_bin" "$(fix_for_module utils.rust_proxy)"
    else
        check_missing_optional_command "util.rust_proxy" "rust_proxy (proxy routing)"
    fi

    # rano (Network Observer for AI CLIs)
    util_bin="$(doctor_binary_path rano 2>/dev/null || true)"
    if doctor_skip_unselected_check "util.rano" "rano"; then
        :
    elif [[ -n "$util_bin" ]]; then
        check_optional_command "util.rano" "rano" "$util_bin" "$(fix_for_module utils.rano)"
    else
        check_missing_optional_command "util.rano" "rano (network observer)"
    fi

    # xf (X/Twitter Archive Search)
    util_bin="$(doctor_binary_path xf 2>/dev/null || true)"
    if doctor_skip_unselected_check "util.xf" "xf"; then
        :
    elif [[ -n "$util_bin" ]]; then
        check_optional_command "util.xf" "xf" "$util_bin" "$(fix_for_module utils.xf)"
    else
        check_missing_optional_command "util.xf" "xf (X archive search)"
    fi

    # mdwb (Markdown Web Browser)
    util_bin="$(doctor_binary_path mdwb 2>/dev/null || true)"
    if doctor_skip_unselected_check "util.mdwb" "mdwb"; then
        :
    elif [[ -n "$util_bin" ]]; then
        check_optional_command "util.mdwb" "mdwb" "$util_bin" "$(fix_for_module utils.mdwb)"
    else
        check_missing_optional_command "util.mdwb" "mdwb (markdown browser)"
    fi

    # pt (Process Triage)
    util_bin="$(doctor_binary_path pt 2>/dev/null || true)"
    if doctor_skip_unselected_check "util.pt" "Process Triage"; then
        :
    elif [[ -n "$util_bin" ]]; then
        check_optional_command "util.pt" "pt" "$util_bin" "$(fix_for_module stack.process_triage)"
    else
        check_missing_optional_command "util.pt" "pt (process triage)"
    fi

    # aadc (ASCII Diagram Corrector)
    util_bin="$(doctor_binary_path aadc 2>/dev/null || true)"
    if doctor_skip_unselected_check "util.aadc" "ASCII Diagram Corrector"; then
        :
    elif [[ -n "$util_bin" ]]; then
        check_optional_command "util.aadc" "aadc" "$util_bin" "$(fix_for_module utils.aadc)"
    else
        check_missing_optional_command "util.aadc" "aadc (ASCII diagram corrector)"
    fi

    # s2p (Source to Prompt TUI)
    util_bin="$(doctor_binary_path s2p 2>/dev/null || true)"
    if doctor_skip_unselected_check "util.s2p" "Source to Prompt"; then
        :
    elif [[ -n "$util_bin" ]]; then
        check_optional_command "util.s2p" "s2p" "$util_bin" "$(fix_for_module utils.s2p)"
    else
        check_missing_optional_command "util.s2p" "s2p (source to prompt)"
    fi

    # caut (Coding Agent Usage Tracker)
    util_bin="$(doctor_binary_path caut 2>/dev/null || true)"
    if doctor_skip_unselected_check "util.caut" "Coding Agent Usage Tracker"; then
        :
    elif [[ -n "$util_bin" ]]; then
        check_optional_command "util.caut" "caut" "$util_bin" "$(fix_for_module utils.caut)"
    else
        check_missing_optional_command "util.caut" "caut (usage tracker)"
    fi

    blank_line
}

# ============================================================
# Manifest Supplemental Checks (bd-31ps.5.1)
# ============================================================
# Runs manifest-derived checks for tools NOT already covered by the bespoke
# check functions above.  This fills gaps (lazygit, nvm, apr, jfp, pt, srps,
# all utils.*, acfs.*, base.system.*) without duplicating bespoke output.
# ============================================================

# Returns 0 (true) if the given manifest ID is already verified by a bespoke
# check function; 1 (false) if it needs manifest supplemental coverage.
_is_bespoke_covered() {
    local id="$1"

    # Match against the raw check ID (e.g. "stack.beads_rust.1") rather than
    # the stripped module_id.  The previous approach stripped the trailing ".N"
    # via _manifest_module_id and then tested against patterns like
    # "stack.beads_rust.*" which requires a dot after the base — but the
    # stripped module_id ("stack.beads_rust") has no trailing dot so the pattern
    # never matched, causing duplicate/false-negative warnings (#241).

    case "$id" in
        # A generic psql launcher and postgresql.service can both work on an
        # older cluster. Scoped Ubuntu installs also need the manifest's exact
        # server and client package checks. Legacy installs and Arch's pacman
        # path do not promise those versioned Debian packages.
        db.postgres18.1)
            [[ "${ACFS_STATE_SELECTION_MODE:-legacy}" == scoped && "$(_acfs_doctor_distro_family)" == ubuntu ]] || return 0
            return 1
            ;;
        # check_identity
        users.ubuntu|users.ubuntu.*) return 0 ;;
        # check_workspace covers /data/projects, not the target's managed
        # workspace policy template. Keep base.filesystem.2 active.
        base.filesystem.1) return 0 ;;
        acfs.workspace|acfs.workspace.*) return 0 ;;
        # check_shell
        shell|shell.*) return 0 ;;
        # check_core_tools  (cli.modern.* maps to rg, tmux, fzf, gh, etc.)
        cli.modern|cli.modern.*) return 0 ;;
        # check_core_tools covers Cargo readiness, not the required nightly
        # toolchain. Keep lang.rust.2 and future Rust checks active.
        lang.bun|lang.uv|lang.rust|lang.rust.1|lang.go) return 0 ;;
        # check_shell / check_core_tools  (individual tools)
        tools.atuin|tools.zoxide|tools.ast_grep|tools.vault) return 0 ;;
        # The Claude/Codex manifest probes verify the same version/help
        # readiness as check_agents. Antigravity additionally verifies locked
        # settings, launchers and DCG hooks, so keep its manifest check active.
        # Opt-in agents also rely on their authored manifest probes.
        agents.claude|agents.claude.*|agents.codex|agents.codex.*) return 0 ;;
        # check_cloud / check_ssh
        cloud.wrangler|cloud.supabase|cloud.vercel) return 0 ;;
        network.tailscale|network.tailscale.*|network.ssh_keepalive|network.ssh_keepalive.*) return 0 ;;
        # check_stack  (individual stack entries)
        stack.ntm|stack.slb|stack.mcp_agent_mail|stack.mcp_agent_mail.*) return 0 ;;
        stack.ultimate_bug_scanner|stack.ultimate_bug_scanner.*|stack.beads_viewer) return 0 ;;
        stack.beads_rust|stack.beads_rust.*|stack.cass|stack.cm|stack.cm.*|stack.caam) return 0 ;;
        stack.dcg|stack.dcg.*|stack.ru|stack.meta_skill|stack.meta_skill.*) return 0 ;;
        stack.brenner_bot|stack.rch|stack.wezterm_automata) return 0 ;;
        # check_stack  (acfs nightly timer — bespoke handles D-Bus gracefully)
        acfs.nightly) return 0 ;;
        # check_utilities covers these exact manifest probes. Do not suppress
        # the namespace: GIIL, CSCTF, and future utilities rely on their authored
        # manifest checks, and new numbered checks must remain visible too.
        utils.toon_rust|utils.rust_proxy|utils.rano|utils.xf|utils.mdwb|utils.aadc|utils.s2p|utils.caut) return 0 ;;
    esac
    return 1
}

# Extract the manifest module ID from a check ID by stripping trailing ".N".
# e.g., "stack.automated_plan_reviser.1" → "stack.automated_plan_reviser"
# e.g., "tools.lazygit" → "tools.lazygit" (no change)
_manifest_module_id() {
    local id="$1"
    if [[ "$id" =~ ^(.+)\.[0-9]+$ ]]; then
        echo "${BASH_REMATCH[1]}"
    else
        echo "$id"
    fi
}

_doctor_run_manifest_check() {
    local run_as="$1"
    local cmd="$2"
    local target_user="${TARGET_USER:-ubuntu}"
    local target_home="${TARGET_HOME:-}"
    local explicit_target_home=""
    local resolved_target_home=""
    local current_home=""
    local target_path=""
    local env_bin=""
    local bash_bin=""
    local sudo_bin=""
    local runuser_bin=""
    local su_bin=""
    local timeout_bin=""

    explicit_target_home="$target_home"
    if [[ -n "$explicit_target_home" ]]; then
        explicit_target_home="${explicit_target_home%/}"
    fi

    if declare -f _acfs_validate_target_user >/dev/null 2>&1; then
        _acfs_validate_target_user "$target_user" "TARGET_USER" || return 1
    elif [[ -z "$target_user" ]] || [[ ! "$target_user" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
        log_error "Invalid TARGET_USER '${target_user:-<empty>}' (expected: lowercase user name like 'ubuntu')"
        return 1
    fi

    if [[ "$target_user" == "root" ]]; then
        resolved_target_home="/root"
    else
        local passwd_entry=""
        passwd_entry="$(_acfs_doctor_getent_passwd_entry "$target_user" 2>/dev/null || true)"
        if [[ -n "$passwd_entry" ]]; then
            resolved_target_home="$(_acfs_doctor_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"
        elif [[ "$target_user" == "$(_acfs_doctor_resolve_current_user 2>/dev/null || true)" ]]; then
            current_home="$(_acfs_doctor_sanitize_abs_nonroot_path "${_acfs_doctor_current_home:-}" 2>/dev/null || true)"
            if [[ -n "$current_home" ]] && { [[ -z "$explicit_target_home" ]] || [[ "$current_home" == "$explicit_target_home" ]]; }; then
                resolved_target_home="$current_home"
            fi
        fi
    fi
    if [[ -n "$resolved_target_home" ]]; then
        if [[ "$resolved_target_home" == /* ]] && [[ "$resolved_target_home" != "/" ]]; then
            target_home="${resolved_target_home%/}"
        else
            target_home=""
        fi
    fi

    env_bin="$(_acfs_doctor_system_binary_path env 2>/dev/null || true)"
    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$env_bin" || -z "$bash_bin" ]]; then
        log_error "Unable to locate env/bash for manifest check"
        return 1
    fi
    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null)" || return 127
    [[ -n "$timeout_bin" ]] || return 127
    # Supplemental checks execute third-party CLIs and service probes too.
    # Bound the entire transport, including runuser/sudo, so a selected tool
    # cannot hold the health report open or outlive its verification deadline.
    local -a bounded_probe=(_acfs_doctor_run_bounded "$timeout_bin" "${DEEP_CHECK_TIMEOUT:-15}")
    local check_mode="${ACFS_MODE:-vibe}"
    case "$check_mode" in
        safe|vibe) ;;
        *) check_mode="vibe" ;;
    esac

    if [[ "$cmd" == *"acfs_generated_"* ]]; then
        local helper_prelude=""
        helper_prelude="$(declare -f acfs_generated_system_binary_path acfs_generated_resolve_current_user acfs_generated_getent_passwd_entry acfs_generated_passwd_home_from_entry 2>/dev/null || true)"
        if [[ -z "$helper_prelude" ]]; then
            log_error "Generated helper functions are unavailable for manifest check command"
            return 1
        fi
        cmd="${helper_prelude}"$'\n'"${cmd}"
    fi

    # /usr/local/go/bin: the official Go tarball install location, which the
    # root-context manifest checks could not see (false FAIL on lang.go).
    local system_path_prefix="/usr/local/sbin:/usr/local/bin:/usr/local/go/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"

    case "$run_as" in
        target_user)
            if [[ -z "$target_home" ]] || [[ "$target_home" != /* ]] || [[ "$target_home" == "/" ]]; then
                log_error "Invalid TARGET_HOME for '$target_user': ${target_home:-<empty>} (must be an absolute path and cannot be '/')"
                return 1
            fi
            local target_bin=""
            target_bin="$(_acfs_doctor_validate_bin_dir_for_home "${ACFS_BIN_DIR:-}" "$target_home" 2>/dev/null || true)"
            [[ -n "$target_bin" ]] || target_bin="$target_home/.local/bin"
            if [[ -z "$target_bin" ]] || [[ "$target_bin" != /* ]] || [[ "$target_bin" == "/" ]]; then
                log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${target_bin:-<empty>})"
                return 1
            fi
            local dir=""
            local seen_path=":"
            local target_path_prefix=""
            local -a target_path_entries=()
            for dir in \
                "$target_bin" \
                "$target_home/.local/bin" \
                "$target_home/.acfs/bin" \
                "$target_home/.bun/bin" \
                "$target_home/.cargo/bin" \
                "$target_home/.atuin/bin" \
                "$target_home/go/bin" \
                "$target_home/google-cloud-sdk/bin" \
                "/usr/local/sbin" \
                "/usr/local/bin" \
                "/usr/sbin" \
                "/usr/bin" \
                "/sbin" \
                "/bin" \
                "/snap/bin"; do
                case "$seen_path" in
                    *":$dir:"*) ;;
                    *)
                        target_path_entries+=("$dir")
                        seen_path="${seen_path}${dir}:"
                        ;;
                esac
            done
            target_path_prefix=$(IFS=:; echo "${target_path_entries[*]}")
            target_path="$target_path_prefix${PATH:+:$PATH}"
            local -a target_check_argv=("$bash_bin" -c 'cd "$HOME" || exit 1; exec "$@"' _ "$bash_bin" -e -o pipefail -c "$cmd")
            if [[ "$(_acfs_doctor_resolve_current_user 2>/dev/null || true)" == "$target_user" ]]; then
                "${bounded_probe[@]}" "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" TARGET_HOME="$target_home" HOME="$target_home" PATH="$target_path" "${target_check_argv[@]}"
                return $?
            fi
            runuser_bin="$(_acfs_doctor_system_binary_path runuser 2>/dev/null || true)"
            if [[ $EUID -eq 0 && -n "$runuser_bin" ]]; then
                "${bounded_probe[@]}" "$runuser_bin" -u "$target_user" -- "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" TARGET_HOME="$target_home" HOME="$target_home" PATH="$target_path" "${target_check_argv[@]}"
                return $?
            fi
            sudo_bin="$(_acfs_doctor_system_binary_path sudo 2>/dev/null || true)"
            if [[ -n "$sudo_bin" ]]; then
                "${bounded_probe[@]}" "$sudo_bin" -n -u "$target_user" "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" TARGET_HOME="$target_home" HOME="$target_home" PATH="$target_path" "${target_check_argv[@]}"
                return $?
            fi
            su_bin="$(_acfs_doctor_system_binary_path su 2>/dev/null || true)"
            if [[ $EUID -eq 0 && -n "$su_bin" ]]; then
                "${bounded_probe[@]}" "$su_bin" "$target_user" -c "$(printf '%q' "$env_bin") MODE=$(printf '%q' "$check_mode") TARGET_USER=$(printf '%q' "$target_user") TARGET_HOME=$(printf '%q' "$target_home") HOME=$(printf '%q' "$target_home") PATH=$(printf '%q' "$target_path") $(printf '%q ' "${target_check_argv[@]}")"
                return $?
            fi
            return 1
            ;;
        root)
            if [[ $EUID -eq 0 ]]; then
                if [[ -n "$target_home" ]] && [[ "$target_home" == /* ]] && [[ "$target_home" != "/" ]]; then
                    "${bounded_probe[@]}" "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" TARGET_HOME="$target_home" PATH="$system_path_prefix" "$bash_bin" -e -o pipefail -c "$cmd"
                else
                    "${bounded_probe[@]}" "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" PATH="$system_path_prefix" "$bash_bin" -e -o pipefail -c "$cmd"
                fi
                return $?
            fi
            sudo_bin="$(_acfs_doctor_system_binary_path sudo 2>/dev/null || true)"
            local sudo_status=1
            if [[ -n "$sudo_bin" ]]; then
                sudo_status=0
                "${bounded_probe[@]}" "$sudo_bin" -n true >/dev/null 2>&1 || sudo_status=$?
                # A stalled privilege lookup is an inconclusive probe, not a
                # denial that authorizes the read-only unprivileged fallback.
                if [[ "$sudo_status" -eq 124 || "$sudo_status" -eq 137 ]]; then
                    return "$sudo_status"
                fi
            fi
            if [[ "$sudo_status" -eq 0 ]]; then
                if [[ -n "$target_home" ]] && [[ "$target_home" == /* ]] && [[ "$target_home" != "/" ]]; then
                    "${bounded_probe[@]}" "$sudo_bin" -n "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" TARGET_HOME="$target_home" PATH="$system_path_prefix" "$bash_bin" -e -o pipefail -c "$cmd"
                else
                    "${bounded_probe[@]}" "$sudo_bin" -n "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" PATH="$system_path_prefix" "$bash_bin" -e -o pipefail -c "$cmd"
                fi
                return $?
            fi
            # No passwordless sudo (safe mode, or a non-admin shell). These
            # manifest checks are read-only probes of system state (curl/git/
            # jq/gpg versions, PostgreSQL service status), so run them as the
            # current user rather than reporting every one of them as a false
            # FAIL. Tools the target user runs verify as target_user (#461).
            if [[ -n "$target_home" ]] && [[ "$target_home" == /* ]] && [[ "$target_home" != "/" ]]; then
                "${bounded_probe[@]}" "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" TARGET_HOME="$target_home" PATH="$system_path_prefix:$PATH" "$bash_bin" -e -o pipefail -c "$cmd"
            else
                "${bounded_probe[@]}" "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" PATH="$system_path_prefix:$PATH" "$bash_bin" -e -o pipefail -c "$cmd"
            fi
            return $?
            ;;
        current|*)
            if [[ -n "$target_home" ]] && [[ "$target_home" == /* ]] && [[ "$target_home" != "/" ]]; then
                "${bounded_probe[@]}" "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" TARGET_HOME="$target_home" "$bash_bin" -e -o pipefail -c "$cmd"
            else
                "${bounded_probe[@]}" "$env_bin" MODE="$check_mode" TARGET_USER="$target_user" "$bash_bin" -e -o pipefail -c "$cmd"
            fi
            ;;
    esac
}

# Run manifest checks that are NOT already covered by bespoke functions.
# Integrates with the standard check() output (JSON/gum/plain) so the results
# are indistinguishable from hand-written checks.  Failed checks include a
# copy-pasteable fix suggestion using the manifest-bound ACFS installer.
check_manifest_supplemental() {
    [[ "$MANIFEST_CHECKS_LOADED" == "true" ]] || return 0
    [[ ${#MANIFEST_CHECKS[@]} -gt 0 ]] || return 0

    local printed_section=false

    for entry in "${MANIFEST_CHECKS[@]}"; do
        IFS=$'\t' read -r id desc cmd req_flag run_as <<< "$entry"

        # Skip checks already covered by bespoke functions
        _is_bespoke_covered "$id" && continue

        # Print section header on first supplemental check
        if [[ "$printed_section" == "false" ]]; then
            section "Additional Tools (manifest)"
            printed_section=true
        fi

        # Decode printf escapes (\n, \t, \\) embedded by the generator
        cmd="$(printf '%b' "$cmd")"
        run_as="${run_as:-current}"

        # Build a human-readable label from the check command.
        # For most entries the first word is the binary name (curl, lazygit, apr).
        # For shell builtins / operators we fall back to the ID's last segment.
        local tool_name
        tool_name="${cmd%% *}"
        if [[ "$id" == db.postgres18.1 ]]; then
            tool_name="PostgreSQL 18 server and client packages"
        fi
        case "$tool_name" in
            ""|\#*|test|"["|grep|export|command|bash|sh|cd|systemctl|"[["*)
                tool_name="${id%.[0-9]*}"    # strip trailing .N
                tool_name="${tool_name##*.}" # keep last segment
                ;;
            */*)
                # Path like ~/.bun/bin/bun → basename
                tool_name="${tool_name##*/}"
                ;;
        esac

        # Build per-module fix suggestion for failed/warn checks (bd-31ps.5.2)
        local module_id
        module_id=$(_manifest_module_id "$id")

        doctor_skip_unselected_check "$id" "$tool_name" && continue

        # A module the installer skips by design on this distro family must not
        # be warned about with a fix that would skip it again (#385).
        if ! _acfs_doctor_module_applies_to_family "$module_id"; then
            check_skipped "$id" "$tool_name" "not applicable on $(_acfs_doctor_distro_family)"
            continue
        fi

        local fix
        fix="$(fix_for_module "$module_id")"

        if [[ "$module_id" == agents.antigravity ]]; then
            # The manifest invokes agy-locked to resolve the model policy.
            # Check the whole installed family first, including the gmi alias
            # which the ordinary version and authentication checks never run.
            local agy_dir="${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}"
            if ! doctor_agy_launchers_match "$agy_dir/agy-locked" "$agy_dir/agy" "$agy_dir/gmi"; then
                check "$id" "$tool_name" "fail" "Antigravity launchers are missing or do not match the ACFS runtime" "$fix"
                continue
            fi
        fi

        if [[ "$module_id" == lang.rust ]]; then
            # `rustup show` can install a missing active toolchain. Preserve
            # the authored verification while keeping Doctor read-only.
            cmd=$'export RUSTUP_AUTO_INSTALL=0\n'"$cmd"
        fi

        # Execute the check command in the same context the manifest expects.
        local probe_status=0
        _doctor_run_manifest_check "$run_as" "$cmd" &>/dev/null || probe_status=$?
        if [[ "$probe_status" -eq 0 ]]; then
            check "$id" "$tool_name" "pass" "$desc"
        elif [[ "$probe_status" -eq 124 || "$probe_status" -eq 137 ]]; then
            # GNU timeout returns 137 after kill escalation. A killed probe is
            # inconclusive, including one terminated externally: do not claim
            # a healthy tool or automatically reinstall it in --fix mode.
            check_with_timeout_status "$id" "$tool_name" "timeout" \
                "$desc (verification exceeded its ${DEEP_CHECK_TIMEOUT}s deadline or was terminated)" "$fix"
        elif [[ "$req_flag" == "optional" ]]; then
            # Optional tools use "warn" status (not critical failures)
            # Still provide fix suggestion so users know how to install if desired
            check "$id" "$tool_name" "$(doctor_optional_failure_status "$id" warn)" "$desc (optional)" "$fix"
        else
            check "$id" "$tool_name" "fail" "$desc" "$fix"
        fi
    done

    [[ "$printed_section" == "true" ]] && blank_line
}

# ============================================================
# Skipped Tools Display (bead qup)
# ============================================================
# Shows tools the user intentionally skipped during installation.
# These are not failures - they are deliberate choices.

# Load skipped tools from state.json
# Populates SKIPPED_TOOLS_DATA array with "tool:reason" entries
load_skipped_tools() {
    SKIPPED_TOOLS_DATA=()
    local state_file=""
    state_file="$(_acfs_doctor_find_project_path "state.json" 2>/dev/null || true)"

    [[ -f "$state_file" ]] || return 0

    # Use jq if available for reliable parsing
    if command -v jq &>/dev/null; then
        local skipped_json
        skipped_json=$(jq -r '.skipped_tools // empty' "$state_file" 2>/dev/null) || return 0

        # Handle both array format ["tool1","tool2"] and object format {"tool1":"reason"}
        if [[ "$skipped_json" == "["* ]]; then
            # Array format - no reasons stored
            while IFS= read -r tool; do
                [[ -n "$tool" && "$tool" != "null" ]] && SKIPPED_TOOLS_DATA+=("$tool:user choice")
            done < <(jq -r '.skipped_tools[]? // empty' "$state_file" 2>/dev/null)
        elif [[ "$skipped_json" == "{"* ]]; then
            # Object format with reasons
            while IFS= read -r line; do
                [[ -n "$line" ]] && SKIPPED_TOOLS_DATA+=("$line")
            done < <(jq -r '.skipped_tools | to_entries[]? | "\(.key):\(.value)"' "$state_file" 2>/dev/null)
        fi
    else
        # Fallback: basic sed for array format (POSIX-compatible, works on macOS/BSD)
        local skipped
        skipped=$(sed -n 's/.*"skipped_tools"[[:space:]]*:[[:space:]]*\[\([^]]*\)\].*/\1/p' "$state_file" 2>/dev/null | tr -d '", ')
        for tool in $skipped; do
            [[ -n "$tool" ]] && SKIPPED_TOOLS_DATA+=("$tool:user choice")
        done
    fi
}

# True when state.json records <module_id> among the skipped tools.
# Usage: _doctor_module_skipped_at_install <module_id>
_doctor_module_skipped_at_install() {
    local module_id="${1:-}"
    local entry=""

    [[ -n "$module_id" ]] || return 1
    load_skipped_tools
    for entry in "${SKIPPED_TOOLS_DATA[@]}"; do
        [[ "${entry%%:*}" == "$module_id" ]] && return 0
    done
    return 1
}

# Display a skipped tool with [○] indicator
# Usage: check_skipped <id> <label> [reason]
check_skipped() {
    local id="$1"
    local label="$2"
    local reason="${3:-user choice}"

    ((SKIP_COUNT += 1))
    if [[ "$FIX_MODE" == "true" && "$DOCTOR_FIX_SCOPED" == "true" ]]; then
        DOCTOR_FIX_OBSERVED_IDS+=("$id")
    fi

    if [[ "$JSON_MODE" == "true" ]]; then
        JSON_CHECKS+=("{\"id\":\"$(json_escape "$id")\",\"label\":\"$(json_escape "$label")\",\"status\":\"skip\",\"details\":\"$(json_escape "$reason")\",\"fix\":null}")
        return 0
    fi

    if [[ "$HAS_GUM" == "true" ]]; then
        echo "  $(gum style --foreground "$ACFS_MUTED" --bold "○ SKIP") $(gum style --foreground "$ACFS_MUTED" "$label")"
        echo "        $(gum style --foreground "$ACFS_MUTED" --italic "Reason: $reason")"
    else
        echo -e "  ${CYAN}○ SKIP${NC} $label"
        echo -e "        Reason: $reason"
    fi
}

# Show intentionally skipped tools section
show_skipped_tools() {
    load_skipped_tools

    # Skip section if nothing was skipped
    [[ ${#SKIPPED_TOOLS_DATA[@]} -eq 0 ]] && return 0

    section "Intentionally Skipped"

    if [[ "$JSON_MODE" != "true" ]]; then
        if [[ "$HAS_GUM" == "true" ]]; then
            gum style --foreground "$ACFS_MUTED" "  These tools were skipped during installation (not errors)"
        else
            echo -e "  ${CYAN}These tools were skipped during installation (not errors)${NC}"
        fi
        echo ""
    fi

    for entry in "${SKIPPED_TOOLS_DATA[@]}"; do
        local tool="${entry%%:*}"
        local reason="${entry#*:}"
        check_skipped "skipped.$tool" "$tool" "$reason"
    done

    blank_line
}

# ============================================================
# Deep Checks - Functional Tests (bead 01s)
# ============================================================
# These tests go beyond "is the binary installed" to verify
# actual functionality: authentication, connectivity, etc.
#
# Only runs when --deep flag is provided.
# ============================================================

# Deep check counters (separate from main counters for summary)
DEEP_PASS_COUNT=0
DEEP_WARN_COUNT=0
DEEP_FAIL_COUNT=0

# Run all deep/functional checks with formatted output
# Enhanced per bead aqs: Adds counters and summary
# Enhanced per bead lz1: Adds timing
# Usage: run_deep_checks
deep_check_optional_probe() {
    local id="$1"
    local label="$2"
    local binary="$3"
    local fix="$4"
    shift 4
    doctor_skip_unselected_check "$id" "$label" && return 0
    local runtime_home=""
    local binary_path=""
    local runtime_path=""
    runtime_home="$(doctor_runtime_home)"
    binary_path="$(doctor_binary_path "$binary" 2>/dev/null || true)"
    runtime_path="$(doctor_runtime_path 2>/dev/null || true)"

    if [[ -z "$binary_path" || -z "$runtime_path" ]]; then
        check "$id" "$label" "warn" "not installed" "$fix"
        return 0
    fi

    local cache_key="${id//./_}"
    local cached_result=""
    if cached_result=$(get_cached_result "$cache_key"); then
        check "$id" "$label" "pass" "$cached_result (cached)"
        return 0
    fi

    local cmd=""
    local output=""
    local status=0
    local summary=""
    local detail=""
    local last_timeout=false
    local env_bin=""
    local bash_bin=""

    env_bin="$(_acfs_doctor_system_binary_path env 2>/dev/null || true)"
    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$env_bin" || -z "$bash_bin" ]]; then
        check "$id" "$label" "warn" "env/bash unavailable" "$fix"
        return 0
    fi

    for cmd in "$@"; do
        status=0
        output=$(run_with_timeout "$DEEP_CHECK_TIMEOUT" "$label via $cmd" "$env_bin" HOME="$runtime_home" PATH="$runtime_path" "$bash_bin" -o pipefail -c "$cmd") || status=$?

        if ((status == 0)); then
            detail="$(printf '%s\n' "$output" | head -n 1)"
            if [[ -n "$detail" ]]; then
                summary="$cmd: ${detail:0:120}"
            else
                summary="$cmd"
            fi
            cache_result "$cache_key" "$summary"
            check "$id" "$label" "pass" "$summary"
            return 0
        fi

        if ((status == 124 || status == 137 || status == 143)); then
            last_timeout=true
            detail="verification exceeded its deadline or was terminated: $cmd"
            # A fallback version command cannot establish readiness after an
            # operational probe stalled. Keep the result inconclusive and do
            # not cache a pass or authorize a repair from incomplete evidence.
            break
        fi

        if [[ -z "$detail" ]]; then
            detail="$(printf '%s\n' "$output" | head -n 1)"
            [[ -n "$detail" ]] || detail="command failed: $cmd"
        fi
    done

    if [[ "$last_timeout" == "true" ]]; then
        check_with_timeout_status "$id" "$label" "timeout" "$detail" "$fix"
    else
        check "$id" "$label" "warn" "$detail" "$fix"
    fi
}

deep_check_stack_tools() {
    deep_check_optional_probe \
        "deep.stack.rch" \
        "RCH operational probe" \
        "rch" \
        "Run: rch doctor --fix" \
        "rch doctor" \
        "rch status"

    deep_check_optional_probe \
        "deep.stack.pt" \
        "Process Triage operational probe" \
        "pt" \
        "Run: pt check" \
        "pt check" \
        "pt doctor" \
        "pt --help"

    deep_check_optional_probe \
        "deep.stack.fsfs" \
        "FrankenSearch operational probe" \
        "fsfs" \
        "timed out running: fsfs status" \
        "fsfs status" \
        "fsfs version" \
        "fsfs --help"

    deep_check_optional_probe \
        "deep.stack.sbh" \
        "Storage Ballast Helper operational probe" \
        "sbh" \
        "Run: sbh check" \
        "sbh check" \
        "sbh status" \
        "sbh --help"

    deep_check_optional_probe \
        "deep.stack.casr" \
        "CASR provider probe" \
        "casr" \
        "Run: casr providers" \
        "casr providers" \
        "casr list" \
        "casr --help"

    deep_check_optional_probe \
        "deep.stack.dsr" \
        "DSR operational probe" \
        "dsr" \
        "Run: dsr check --all" \
        "dsr doctor" \
        "dsr check --all" \
        "dsr --help"

    deep_check_optional_probe \
        "deep.stack.ru" \
        "Repo Updater operational probe" \
        "ru" \
        "Run: ru doctor" \
        "ru doctor" \
        "ru list" \
        "ru --help"

    deep_check_optional_probe \
        "deep.stack.asb" \
        "Agent Settings Backup operational probe" \
        "asb" \
        "Run: asb list" \
        "asb list" \
        "asb help"

    deep_check_optional_probe \
        "deep.stack.pcr" \
        "Post-Compact Reminder operational probe" \
        "claude-post-compact-reminder" \
        "Reinstall PCR or verify Claude settings registration" \
        "printf '{\"session_id\":\"doctor\",\"source\":\"compact\"}\n' | claude-post-compact-reminder"

    deep_check_optional_probe \
        "deep.stack.ee" \
        "Eidetic Engine operational probe" \
        "ee" \
        "Run: ee doctor --json" \
        "ee doctor --quick" \
        "ee --version" \
        "ee --help"

    deep_check_optional_probe \
        "deep.stack.fmd" \
        "Franken Markdown operational probe" \
        "fmd" \
        "Run: fmd doctor --json" \
        "fmd doctor --json" \
        "fmd --version" \
        "fmd --help"

    deep_check_optional_probe \
        "deep.stack.pi" \
        "Pi Agent operational probe" \
        "pi" \
        "Run: pi --version" \
        "pi --version" \
        "pi --help"

    deep_check_optional_probe \
        "deep.stack.pfr" \
        "Power Failure Resumer operational probe" \
        "pfr" \
        "Run: pfr --doctor --json" \
        "pfr --help"
}

run_deep_checks() {
    section "Deep Checks (Functional Tests)"

    # Track total deep check time (bead lz1)
    local start_time
    start_time=$(date +%s)

    if [[ "$JSON_MODE" != "true" ]]; then
        # Log cache status (bead lz1)
        local cache_status=""
        if [[ "$NO_CACHE" == "true" ]]; then
            cache_status=" (cache disabled)"
        fi
        if [[ "$HAS_GUM" == "true" ]]; then
            gum style --foreground "$ACFS_MUTED" "  Running functional tests...$cache_status"
        else
            echo -e "  ${CYAN}Running functional tests...$cache_status${NC}"
        fi
        echo ""
    fi

    # Capture counts before deep checks to calculate deep-only stats
    local pre_pass=$PASS_COUNT
    local pre_warn=$WARN_COUNT
    local pre_fail=$FAIL_COUNT

    # Agent authentication checks
    deep_check_agent_auth

    # Database connectivity checks
    deep_check_database

    # Cloud CLI checks
    deep_check_cloud

    # tmux responsiveness checks (GitHub issue #20: NTM timeouts / slow tmux)
    deep_check_tmux_performance

    # Network health checks (bead bd-31ps.7.2)
    deep_check_network

    # Notification (ntfy.sh) connectivity check (GitHub issue #131)
    deep_check_notifications

    # Stack tool functional probes for newly integrated tools
    deep_check_stack_tools

    # Calculate deep check specific counts
    DEEP_PASS_COUNT=$((PASS_COUNT - pre_pass))
    DEEP_WARN_COUNT=$((WARN_COUNT - pre_warn))
    DEEP_FAIL_COUNT=$((FAIL_COUNT - pre_fail))
    local deep_total=$((DEEP_PASS_COUNT + DEEP_WARN_COUNT + DEEP_FAIL_COUNT))

    # Calculate elapsed time (bead lz1)
    local end_time elapsed_time
    end_time=$(date +%s)
    elapsed_time=$((end_time - start_time))
    DEEP_CHECK_ELAPSED=$elapsed_time  # Export for JSON output

    # Print deep checks summary
    if [[ "$JSON_MODE" != "true" ]]; then
        echo ""
        if [[ "$HAS_GUM" == "true" ]]; then
            local summary_text=""
            if [[ $DEEP_FAIL_COUNT -eq 0 ]]; then
                summary_text="$(gum style --foreground "$ACFS_SUCCESS" --bold "$DEEP_PASS_COUNT/$deep_total") functional tests passed"
                [[ $DEEP_WARN_COUNT -gt 0 ]] && summary_text="$summary_text $(gum style --foreground "$ACFS_WARNING" "($DEEP_WARN_COUNT warnings)")"
            else
                summary_text="$(gum style --foreground "$ACFS_ERROR" --bold "$DEEP_PASS_COUNT/$deep_total") functional tests passed"
                summary_text="$summary_text $(gum style --foreground "$ACFS_ERROR" "($DEEP_FAIL_COUNT failed)")"
            fi
            echo "  $summary_text $(gum style --foreground "$ACFS_MUTED" "in ${elapsed_time}s")"
        else
            if [[ $DEEP_FAIL_COUNT -eq 0 ]]; then
                echo -e "  ${GREEN}$DEEP_PASS_COUNT/$deep_total${NC} functional tests passed in ${elapsed_time}s"
            else
                echo -e "  ${RED}$DEEP_PASS_COUNT/$deep_total${NC} functional tests passed (${RED}$DEEP_FAIL_COUNT failed${NC}) in ${elapsed_time}s"
            fi
        fi
    fi

    blank_line
}

# Deep check: Agent authentication
# Enhanced per bead 325: Check config files, API keys, and low-cost API checks
deep_check_agent_auth() {
    check_claude_auth
    check_codex_auth
    check_antigravity_auth
    if doctor_binary_path gemini >/dev/null 2>&1 && legacy_gemini_auth_artifact_exists; then
        check_gemini_auth
    fi
}

legacy_gemini_auth_artifact_exists() {
    local auth_home=""
    local gemini_home=""
    auth_home="$(doctor_runtime_home)"
    gemini_home="${GEMINI_CLI_HOME:-$auth_home}"
    [[ -n "${GEMINI_API_KEY:-}" ]] && return 0
    [[ -n "${GOOGLE_API_KEY:-}" ]] && return 0
    [[ -n "${GOOGLE_APPLICATION_CREDENTIALS:-}" ]] && return 0
    [[ -f "$gemini_home/.gemini/.env" ]] && return 0
    [[ -f "$gemini_home/.gemini/google_accounts.json" ]] && return 0
    [[ -f "$gemini_home/.gemini/oauth_creds.json" ]] && return 0
    return 1
}

# A saved credential is meaningful only after the selected agent responds.
# Bound the whole responsiveness probe, including Antigravity's help fallback,
# with the same guardian used by manifest checks. A timeout is inconclusive:
# never continue to a cached credential or queue an automatic reinstall.
doctor_check_agent_auth_binary() {
    local id="$1" label="$2" binary="$3" fix="$4"
    local allow_help="${5:-false}"
    local timeout_bin="" bash_bin="" probe_status=0
    local -a probe=("$binary" --version)

    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"
    if [[ -z "$timeout_bin" ]]; then
        check "$id" "$label" "fail" "bounded binary verification unavailable (timeout is required)" "$fix"
        return 1
    fi
    if [[ "$allow_help" == true ]]; then
        bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null || true)"
        if [[ -z "$bash_bin" ]]; then
            check "$id" "$label" "fail" "bounded binary verification unavailable (bash is required)" "$fix"
            return 1
        fi
        # Pass the absolute executable as data, not shell source. Both attempts
        # share one deadline, and a terminated first attempt is never retried.
        probe=("$bash_bin" --noprofile --norc -p -c '
            "$1" --version
            status=$?
            case "$status" in
                0|124|137|143) exit "$status" ;;
            esac
            "$1" --help
        ' _ "$binary")
    fi

    _acfs_doctor_run_bounded "$timeout_bin" "$DEEP_CHECK_TIMEOUT" "${probe[@]}" &>/dev/null || probe_status=$?
    if [[ "$probe_status" -eq 0 ]]; then
        return 0
    fi
    if [[ "$probe_status" -eq 124 || "$probe_status" -eq 137 || "$probe_status" -eq 143 ]]; then
        check_with_timeout_status "$id" "$label" "timeout" \
            "binary verification exceeded its ${DEEP_CHECK_TIMEOUT}s deadline or was terminated" "$fix"
    else
        check "$id" "$label" "fail" "binary error" "$fix"
    fi
    return 1
}

# check_claude_auth - Thorough Claude Code authentication check
# Returns via check(): pass (auth OK), warn (partial/skipped), fail (auth broken)
# Related: bead 325
# Fixed: Check correct credentials file (.credentials.json, not config.json)
# Fixed: Removed non-existent --print-system-info flag
check_claude_auth() {
    doctor_skip_unselected_check "deep.agent.claude_auth" "Claude authentication" && return 0
    local auth_home=""
    auth_home="$(doctor_runtime_home)"

    local claude_bin=""
    claude_bin="$(doctor_binary_path claude 2>/dev/null || true)"
    if [[ -z "$claude_bin" ]]; then
        check "deep.agent.claude_auth" "Claude Code" "warn" "not installed" "acfs update --force --agents-only"
        return
    fi

    if ! doctor_check_agent_auth_binary "deep.agent.claude_auth" "Claude Code auth" \
        "$claude_bin" "Reinstall: acfs update --force --agents-only"; then
        return 0
    fi

    # Check for credentials file (indicates previous auth)
    # Claude Code stores OAuth credentials in ~/.claude/.credentials.json (note leading dot)
    local creds_file="$auth_home/.claude/.credentials.json"
    if [[ ! -f "$creds_file" ]]; then
        check "deep.agent.claude_auth" "Claude Code auth" "warn" "not authenticated" "Run: claude to authenticate"
        return
    fi

    # Verify OAuth token exists in credentials file
    local has_token=false
    if command -v jq &>/dev/null; then
        # Use jq for reliable JSON parsing
        if json_file_has_usable_jq_value "$creds_file" '.claudeAiOauth.accessToken // empty | strings'; then
            has_token=true
        fi
    else
        # Fallback: require a non-empty string token, not just key presence.
        if json_file_has_usable_string_key "$creds_file" "accessToken"; then
            has_token=true
        fi
    fi

    if [[ "$has_token" == "true" ]]; then
        check "deep.agent.claude_auth" "Claude Code auth" "pass" "OAuth authenticated"
    else
        check "deep.agent.claude_auth" "Claude Code auth" "warn" "credentials file exists but no valid token" "Run: claude to re-authenticate"
    fi
}

# check_codex_auth - Thorough Codex CLI authentication check
# Codex CLI uses OAuth (ChatGPT accounts), NOT OPENAI_API_KEY environment variable.
# Token location: ~/.codex/auth.json (or $CODEX_HOME/auth.json)
# Returns via check(): pass (auth OK), warn (partial/skipped), fail (auth broken)
# Related: bead 325, ua5 (Codex auth documentation fix)
check_codex_auth() {
    doctor_skip_unselected_check "deep.agent.codex_auth" "Codex authentication" && return 0
    local auth_home=""
    auth_home="$(doctor_runtime_home)"

    local codex_bin=""
    codex_bin="$(doctor_binary_path codex 2>/dev/null || true)"
    if [[ -z "$codex_bin" ]]; then
        check "deep.agent.codex_auth" "Codex CLI" "warn" "not installed" "bun install -g --trust @openai/codex@latest"
        return
    fi

    if ! doctor_check_agent_auth_binary "deep.agent.codex_auth" "Codex CLI auth" \
        "$codex_bin" "Reinstall: bun install -g --trust @openai/codex@latest"; then
        return 0
    fi

    # Determine auth.json location (respects CODEX_HOME if set)
    local auth_file="${CODEX_HOME:-$auth_home/.codex}/auth.json"

    # Check if auth.json exists
    if [[ ! -f "$auth_file" ]]; then
        check "deep.agent.codex_auth" "Codex CLI auth" "warn" "not authenticated" "Run: codex login --device-auth"
        return
    fi

    # Check for OAuth tokens (primary auth method)
    # auth.json structure: { "tokens": { "access_token": "..." }, "OPENAI_API_KEY": null|"..." }
    local has_oauth=false
    local has_api_key=false

    # Check for OAuth tokens.access_token (preferred)
    if command -v jq &>/dev/null; then
        # Use jq if available for reliable JSON parsing
        if json_file_has_usable_jq_value "$auth_file" '[.tokens.access_token, .access_token, .accessToken] | .[]? | strings'; then
            has_oauth=true
        fi
        # Check for legacy API key in auth.json
        if json_file_has_usable_jq_value "$auth_file" '.OPENAI_API_KEY // empty | strings'; then
            has_api_key=true
        fi
    else
        # Fallback: require non-empty strings, not just key presence.
        if json_file_has_usable_string_key "$auth_file" "access_token" "accessToken"; then
            has_oauth=true
        fi
        if json_file_has_usable_string_key "$auth_file" "OPENAI_API_KEY"; then
            has_api_key=true
        fi
    fi

    if [[ "$has_oauth" == "true" ]]; then
        check "deep.agent.codex_auth" "Codex CLI auth" "pass" "OAuth authenticated (ChatGPT account)"
    elif [[ "$has_api_key" == "true" ]]; then
        check "deep.agent.codex_auth" "Codex CLI auth" "pass" "API key authenticated (pay-as-you-go)"
    else
        check "deep.agent.codex_auth" "Codex CLI auth" "warn" "not authenticated" "Run: codex login --device-auth"
    fi
}

# check_antigravity_auth - Thorough Antigravity CLI authentication check
# Antigravity stores OAuth state under ~/.gemini/antigravity-cli.
check_antigravity_auth() {
    doctor_skip_unselected_check "deep.agent.antigravity_auth" "Antigravity authentication" && return 0
    local auth_home=""
    auth_home="$(doctor_runtime_home)"

    local agy_bin=""
    agy_bin="$(doctor_binary_path agy 2>/dev/null || true)"
    if [[ -z "$agy_bin" ]]; then
        check "deep.agent.antigravity_auth" "Antigravity CLI" "warn" "not installed" "acfs update --force --agents-only"
        return
    fi

    local agy_kind="" allow_help=false
    if ! agy_kind="$(doctor_agy_probe_kind "$agy_bin")"; then
        check "deep.agent.antigravity_auth" "Antigravity CLI auth" "fail" \
            "cannot verify this launcher read-only" "Run: acfs update --agents-only"
        return 0
    fi
    [[ "$agy_kind" != standalone ]] || allow_help=true
    if ! doctor_check_agent_auth_binary "deep.agent.antigravity_auth" "Antigravity CLI auth" \
        "$agy_bin" "Reinstall: acfs update --force --agents-only" "$allow_help"; then
        return 0
    fi

    local antigravity_home="${ANTIGRAVITY_HOME:-$auth_home/.gemini/antigravity-cli}"
    local token_file="$antigravity_home/antigravity-oauth-token"
    if [[ -s "$token_file" ]]; then
        check "deep.agent.antigravity_auth" "Antigravity CLI auth" "pass" "authenticated"
    else
        check "deep.agent.antigravity_auth" "Antigravity CLI auth" "warn" "not authenticated" "Run: agy to authenticate"
    fi
}

# check_gemini_auth - Thorough Gemini CLI authentication check
# Returns via check(): pass (auth OK), warn (partial/skipped), fail (auth broken)
# Related: bead 325
# Fixed: Check actual Gemini CLI credential files (oauth_creds.json, google_accounts.json)
check_gemini_auth() {
    doctor_skip_unselected_check "deep.agent.gemini_auth" "Gemini authentication" && return 0
    local auth_home=""
    auth_home="$(doctor_runtime_home)"

    local gemini_bin=""
    gemini_bin="$(doctor_binary_path gemini 2>/dev/null || true)"
    if [[ -z "$gemini_bin" ]]; then
        check "deep.agent.gemini_auth" "Gemini CLI" "warn" "not installed" "bun install -g --trust @google/gemini-cli@latest"
        return
    fi

    if ! doctor_check_agent_auth_binary "deep.agent.gemini_auth" "Gemini CLI auth" \
        "$gemini_bin" "Reinstall: bun install -g --trust @google/gemini-cli@latest"; then
        return 0
    fi

    local gemini_home="${GEMINI_CLI_HOME:-$auth_home}"
    local shell_config_files=()
    mapfile -t shell_config_files < <(default_auth_config_files)
    local gemini_config_files=(
        "$gemini_home/.gemini/.env"
        "${shell_config_files[@]}"
    )
    if get_configured_secret "GEMINI_API_KEY" "${gemini_config_files[@]}" >/dev/null; then
        check "deep.agent.gemini_auth" "Gemini CLI auth" "pass" "via GEMINI_API_KEY"
        return
    fi
    if configured_truthy_value "GOOGLE_GENAI_USE_VERTEXAI" "${gemini_config_files[@]}"; then
        if get_configured_secret "GOOGLE_API_KEY" "${gemini_config_files[@]}" >/dev/null; then
            check "deep.agent.gemini_auth" "Gemini CLI auth" "pass" "via GOOGLE_API_KEY (Vertex AI)"
            return
        fi

        local vertex_project=""
        local vertex_location=""
        local service_account_path=""
        local gcloud_bin=""
        vertex_project="$(get_configured_value "GOOGLE_CLOUD_PROJECT" "${gemini_config_files[@]}" || get_configured_value "GOOGLE_CLOUD_PROJECT_ID" "${gemini_config_files[@]}" || true)"
        vertex_location="$(get_configured_value "GOOGLE_CLOUD_LOCATION" "${gemini_config_files[@]}" || true)"
        service_account_path="$(get_configured_value "GOOGLE_APPLICATION_CREDENTIALS" "${gemini_config_files[@]}" || true)"
        gcloud_bin="$(doctor_binary_path gcloud 2>/dev/null || true)"

        if [[ -n "$vertex_project" && -n "$vertex_location" ]]; then
            if [[ -n "$service_account_path" && -f "$service_account_path" ]]; then
                check "deep.agent.gemini_auth" "Gemini CLI auth" "pass" "via GOOGLE_APPLICATION_CREDENTIALS (Vertex AI)"
                return
            fi
            if [[ -n "$gcloud_bin" ]]; then
                local gcloud_status=0
                run_with_timeout 5 "Gemini Vertex AI credentials" "$gcloud_bin" \
                    auth application-default print-access-token >/dev/null 2>&1 || gcloud_status=$?
                if [[ "$gcloud_status" -eq 0 ]]; then
                    check "deep.agent.gemini_auth" "Gemini CLI auth" "pass" "via gcloud ADC (Vertex AI)"
                    return
                elif [[ "$gcloud_status" -eq 124 || "$gcloud_status" -eq 137 || "$gcloud_status" -eq 143 ]]; then
                    check_with_timeout_status "deep.agent.gemini_auth" "Gemini CLI auth" "timeout" \
                        "Vertex AI verification exceeded its 5s deadline or was terminated" \
                        "Check gcloud auth application-default before retrying"
                    return
                fi
            fi
        fi
    fi

    # Gemini CLI also stores browser-login state under ~/.gemini/ (or $GEMINI_CLI_HOME/.gemini).
    local google_accounts_file="$gemini_home/.gemini/google_accounts.json"
    local oauth_creds_file="$gemini_home/.gemini/oauth_creds.json"
    local found_auth=false

    if command -v jq &>/dev/null; then
        local gemini_active=""
        local gemini_access_token=""
        local gemini_refresh_token=""

        if [[ -f "$google_accounts_file" ]]; then
            gemini_active="$(jq -r '.active // empty' "$google_accounts_file" 2>/dev/null || true)"
        fi
        if [[ -f "$oauth_creds_file" ]]; then
            gemini_access_token="$(jq -r '.access_token // empty' "$oauth_creds_file" 2>/dev/null || true)"
            gemini_refresh_token="$(jq -r '.refresh_token // empty' "$oauth_creds_file" 2>/dev/null || true)"
        fi

        if has_usable_secret "$gemini_active" || has_usable_secret "$gemini_access_token" || has_usable_secret "$gemini_refresh_token"; then
            found_auth=true
        fi
    else
        if json_file_has_usable_string_key "$google_accounts_file" "active"; then
            found_auth=true
        fi
        if [[ "$found_auth" == "false" ]] && json_file_has_usable_string_key "$oauth_creds_file" "access_token" "refresh_token"; then
            found_auth=true
        fi
    fi

    if [[ "$found_auth" == "true" ]]; then
        check "deep.agent.gemini_auth" "Gemini CLI auth" "pass" "authenticated"
    else
        check "deep.agent.gemini_auth" "Gemini CLI auth" "warn" "not authenticated" "Set GEMINI_API_KEY (or Vertex AI env vars), then run gemini"
    fi
}

# Deep check: Database connectivity
# Enhanced per bead azw: PostgreSQL connection and role checks
deep_check_database() {
    check_postgres_connection
    check_postgres_role
}

# check_postgres_connection - Test PostgreSQL connectivity
# Related: bead azw
check_postgres_connection() {
    doctor_skip_unselected_check "deep.db.postgres_connect" "PostgreSQL connection" && return 0
    local psql_bin="" timeout_bin="" attempt="" probe_status=0
    local -a connection_args=()

    psql_bin="$(doctor_binary_path psql 2>/dev/null || true)"
    if [[ -z "$psql_bin" ]]; then
        check "deep.db.postgres_connect" "PostgreSQL connection" "warn" "psql not installed" "$(doctor_pkg_install_hint postgresql-client postgresql)"
        return
    fi
    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"
    if [[ -z "$timeout_bin" ]]; then
        check "deep.db.postgres_connect" "PostgreSQL connection" "warn" \
            "connection verification unavailable (system timeout is required)" "" false
        return
    fi

    # Keep the established local connection fallbacks. Disable startup files
    # and password prompts; an inconclusive probe must not become a repair.
    for attempt in localhost socket current; do
        case "$attempt" in
            localhost) connection_args=(-h localhost -U postgres) ;;
            socket) connection_args=(-h /var/run/postgresql -U postgres) ;;
            current) connection_args=() ;;
        esac
        probe_status=0
        _acfs_doctor_run_bounded "$timeout_bin" 5 "$psql_bin" \
            -X -w -v ON_ERROR_STOP=1 "${connection_args[@]}" -c 'SELECT 1' \
            &>/dev/null || probe_status=$?
        case "$probe_status" in
            0)
                case "$attempt" in
                    localhost) check "deep.db.postgres_connect" "PostgreSQL connection" "pass" "localhost:5432" ;;
                    socket) check "deep.db.postgres_connect" "PostgreSQL connection" "pass" "unix socket" ;;
                    current) check "deep.db.postgres_connect" "PostgreSQL connection" "pass" "current user" ;;
                esac
                return
                ;;
            124|137|143)
                check_with_timeout_status "deep.db.postgres_connect" "PostgreSQL connection" "timeout" \
                    "connection verification exceeded its deadline or was terminated" \
                    "Check PostgreSQL connectivity, then rerun acfs doctor --deep"
                return
                ;;
            125|126|127)
                check "deep.db.postgres_connect" "PostgreSQL connection" "warn" \
                    "bounded connection verification unavailable (exit $probe_status)" "" false
                return
                ;;
        esac
    done
    check "deep.db.postgres_connect" "PostgreSQL connection" "warn" \
        "connection failed" "sudo systemctl status postgresql" false
}

# check_postgres_role - Verify target user role exists in PostgreSQL
# Related: bead azw
# pg_roles is readable by any authenticated user. A failed query cannot
# establish absence, so only a successful empty result offers role creation.
check_postgres_role() {
    doctor_skip_unselected_check "deep.db.postgres_role" "PostgreSQL role" && return 0
    local psql_bin="" timeout_bin="" bash_bin="" attempt="" probe_status=0 role_check=""
    local -a connection_args=()
    psql_bin="$(doctor_binary_path psql 2>/dev/null || true)"
    [[ -n "$psql_bin" ]] || return 0

    # Usernames remain string literals, never unquoted SQL identifiers.
    local target_user="${TARGET_USER:-}"
    if [[ -z "$target_user" ]]; then
        check "deep.db.postgres_role" "PostgreSQL role check" "warn" "TARGET_USER not set" "" false
        return
    fi
    if [[ ! "$target_user" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
        check "deep.db.postgres_role" "PostgreSQL role check" "fail" "invalid username format" "" false
        return
    fi
    timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"
    bash_bin="$(_acfs_doctor_system_binary_path bash 2>/dev/null || true)"
    if [[ -z "$timeout_bin" || -z "$bash_bin" ]]; then
        check "deep.db.postgres_role" "PostgreSQL $target_user role" "warn" \
            "role verification unavailable (system timeout and bash are required)" "" false
        return
    fi
    local sql_query="SELECT 1 FROM pg_roles WHERE rolname='$target_user'"

    # Only a successful query can establish whether the role exists. -X
    # prevents psqlrc commands/formatting from changing this read-only probe.
    for attempt in current localhost socket; do
        case "$attempt" in
            current) connection_args=() ;;
            localhost) connection_args=(-h localhost -U postgres) ;;
            socket) connection_args=(-h /var/run/postgresql -U postgres) ;;
        esac
        probe_status=0
        # Capture inside the bounded child so an exited wrapper cannot leave
        # an orphaned stdout writer holding the outer command substitution.
        role_check="$(_acfs_doctor_run_bounded "$timeout_bin" 5 "$bash_bin" --noprofile --norc -p -c '
            probe_status=0
            probe_output=$("$@") || probe_status=$?
            printf "%s" "$probe_output"
            exit "$probe_status"
        ' _ "$psql_bin" -X -w -v ON_ERROR_STOP=1 "${connection_args[@]}" -tAc "$sql_query" \
            2>/dev/null)" || probe_status=$?
        case "$probe_status" in
            0)
                case "$role_check" in
                    1)
                        check "deep.db.postgres_role" "PostgreSQL $target_user role" "pass" "role exists"
                        ;;
                    "")
                        check "deep.db.postgres_role" "PostgreSQL $target_user role" "warn" \
                            "role missing" "sudo -u postgres createuser -s $target_user"
                        ;;
                    *)
                        check "deep.db.postgres_role" "PostgreSQL $target_user role" "warn" \
                            "role query returned an unexpected result; existence is unverified" "" false
                        ;;
                esac
                return
                ;;
            124|137|143)
                check_with_timeout_status "deep.db.postgres_role" "PostgreSQL $target_user role" "timeout" \
                    "role verification exceeded its deadline or was terminated; existence is unverified" \
                    "Check PostgreSQL connectivity, then rerun acfs doctor --deep"
                return
                ;;
            125|126|127)
                check "deep.db.postgres_role" "PostgreSQL $target_user role" "warn" \
                    "bounded role verification unavailable (exit $probe_status); existence is unverified" "" false
                return
                ;;
        esac
    done
    check "deep.db.postgres_role" "PostgreSQL $target_user role" "warn" \
        "role could not be verified (connection or query failed)" \
        "Check PostgreSQL connectivity and authentication, then rerun acfs doctor --deep" false
}

# Deep check: Cloud CLI authentication
# Enhanced per bead azw: Thorough cloud CLI auth checks with proper status handling
# All checks use 10 second timeout to prevent hanging on network issues
deep_check_cloud() {
    check_vault_configured
    check_gh_auth
    check_wrangler_auth
    check_supabase_auth
    check_vercel_auth
}

# Deep check: tmux responsiveness
# Related: GitHub issue #20 (NTM: "context deadline exceeded")
deep_check_tmux_performance() {
    doctor_skip_unselected_check "deep.tmux.present" "tmux performance" && return 0
    local tmux_bin=""

    if ! tmux_bin="$(doctor_binary_path tmux 2>/dev/null || true)" || [[ -z "$tmux_bin" ]]; then
        check "deep.tmux.present" "tmux responsiveness" "warn" "tmux not installed" "$(doctor_pkg_install_hint tmux)"
        return
    fi

    local timeout_secs=5
    local warn_threshold_ms=1000
    local hint="If NTM shows 'context deadline exceeded', tmux may be slow. Try running NTM outside of tmux (fresh SSH session). Diagnose with: time tmux list-sessions; time tmux list-panes -a; ls -la /tmp/tmux-*."
    if [[ -n "${TMUX:-}" ]]; then
        hint="You are currently inside tmux. If NTM is timing out, try running it outside tmux (new SSH session). Diagnose with: time tmux list-sessions; time tmux list-panes -a; ls -la /tmp/tmux-*."
    fi

    _deep_check_tmux_cmd() {
        local id="$1"
        local label="$2"
        shift 2

        local start_ns end_ns elapsed_ms
        start_ns=$(date +%s%N 2>/dev/null || echo "")

        local output status
        output=$(run_with_timeout "$timeout_secs" "$label" "$@")
        status=$?

        end_ns=$(date +%s%N 2>/dev/null || echo "")
        if [[ "$start_ns" =~ ^[0-9]+$ ]] && [[ "$end_ns" =~ ^[0-9]+$ ]]; then
            elapsed_ms=$(((end_ns - start_ns) / 1000000))
        else
            elapsed_ms=-1
        fi

        if ((status == 124)); then
            check_with_timeout_status "$id" "$label" "timeout" "timed out after ${timeout_secs}s" "$hint"
            return 0
        fi

        if ((status != 0)); then
            if echo "$output" | grep -qiE "no server running|failed to connect to server"; then
                check "$id" "$label (no server)" "pass" "no tmux server running"
                return 0
            fi

            local first_line=""
            first_line="$(printf '%s\n' "$output" | head -n 1)"
            [[ -z "$first_line" ]] && first_line="tmux command failed"
            check "$id" "$label" "warn" "$first_line" "$hint"
            return 0
        fi

        local label_with_timing="$label"
        if ((elapsed_ms >= 0)); then
            label_with_timing="$label (${elapsed_ms}ms)"
        fi

        if ((elapsed_ms >= 0)) && ((elapsed_ms >= warn_threshold_ms)); then
            check "$id" "$label_with_timing" "warn" "slow tmux" "$hint"
        else
            check "$id" "$label_with_timing" "pass" "ok"
        fi
        return 0
    }

    _deep_check_tmux_cmd "deep.tmux.list_sessions" "tmux list-sessions responsiveness" "$tmux_bin" list-sessions
    _deep_check_tmux_cmd "deep.tmux.list_panes" "tmux list-panes -a responsiveness" "$tmux_bin" list-panes -a -F '#{pane_id}'
}

# Deep check: Network health
# Related: bead bd-31ps.7.2
# Exposes preflight-style network checks via doctor --deep for ongoing verification.
# Results are WARN (non-fatal) since network issues may be transient.
deep_check_network() {
    check_network_dns
    check_network_github
    check_network_apt_mirror
}

# check_network_dns - DNS resolution check for critical hosts
# Related: bead bd-31ps.7.2
# Tests DNS resolution for hosts required by the installer
check_network_dns() {
    local hosts=(
        "github.com"
        "raw.githubusercontent.com"
    )
    local dns_failures=()
    local dns_ok=true

    for host in "${hosts[@]}"; do
        # Try multiple resolution methods (dig, host, getent)
        local resolved=false
        local dig_bin=""
        local host_bin=""
        local getent_bin=""
        local timeout_bin=""
        local grep_bin=""
        dig_bin="$(_acfs_doctor_system_binary_path dig 2>/dev/null || true)"
        host_bin="$(_acfs_doctor_system_binary_path host 2>/dev/null || true)"
        getent_bin="$(_acfs_doctor_system_binary_path getent 2>/dev/null || true)"
        timeout_bin="$(_acfs_doctor_system_binary_path timeout 2>/dev/null || true)"
        grep_bin="$(_acfs_doctor_system_binary_path grep 2>/dev/null || true)"
        if [[ -n "$dig_bin" && -n "$grep_bin" ]]; then
            if "$dig_bin" +short +time=5 +tries=1 "$host" 2>/dev/null | "$grep_bin" -qE '^[0-9]'; then
                resolved=true
            fi
        fi
        if [[ "$resolved" == "false" && -n "$host_bin" && -n "$timeout_bin" ]]; then
            if "$timeout_bin" 5 "$host_bin" "$host" &>/dev/null; then
                resolved=true
            fi
        fi
        if [[ "$resolved" == "false" && -n "$getent_bin" && -n "$timeout_bin" ]]; then
            if "$timeout_bin" 5 "$getent_bin" hosts "$host" &>/dev/null; then
                resolved=true
            fi
        fi

        if [[ "$resolved" == "false" ]]; then
            dns_failures+=("$host")
            dns_ok=false
        fi
    done

    if [[ "$dns_ok" == "true" ]]; then
        check "deep.network.dns" "DNS resolution" "pass" "all hosts resolved"
    else
        local failed_list
        failed_list=$(IFS=", "; echo "${dns_failures[*]}")
        check "deep.network.dns" "DNS resolution" "warn" "failed: $failed_list" "Check /etc/resolv.conf or network settings"
    fi
}

# check_network_github - GitHub connectivity check
# Related: bead bd-31ps.7.2
# Tests HTTP(S) connectivity to GitHub (critical for installer downloads)
check_network_github() {
    local curl_bin=""
    curl_bin="$(_acfs_doctor_system_binary_path curl 2>/dev/null || true)"
    if [[ -z "$curl_bin" ]]; then
        check "deep.network.github" "GitHub connectivity" "warn" "curl not installed"
        return
    fi

    # Test basic HTTPS connectivity to GitHub
    local http_status
    http_status=$("$curl_bin" -sL --max-time 10 --connect-timeout 5 -o /dev/null -w "%{http_code}" "https://github.com" 2>/dev/null) || http_status="000"

    if [[ "$http_status" == "200" ]] || [[ "$http_status" == "301" ]] || [[ "$http_status" == "302" ]]; then
        check "deep.network.github" "GitHub connectivity" "pass" "github.com reachable (HTTP $http_status)"
    elif [[ "$http_status" == "000" ]]; then
        check "deep.network.github" "GitHub connectivity" "warn" "connection failed" "Check network/firewall settings"
    else
        check "deep.network.github" "GitHub connectivity" "warn" "HTTP $http_status" "Unexpected response; check proxy settings"
    fi

    # Also test raw.githubusercontent.com (used for script downloads)
    http_status=$("$curl_bin" -sL --max-time 10 --connect-timeout 5 -o /dev/null -w "%{http_code}" "https://raw.githubusercontent.com" 2>/dev/null) || http_status="000"

    if [[ "$http_status" == "200" ]] || [[ "$http_status" == "400" ]]; then
        # Note: raw.githubusercontent.com returns 400 on bare request, which is expected
        check "deep.network.github_raw" "GitHub raw content" "pass" "raw.githubusercontent.com reachable"
    elif [[ "$http_status" == "000" ]]; then
        check "deep.network.github_raw" "GitHub raw content" "warn" "connection failed" "Check network/firewall settings"
    else
        check "deep.network.github_raw" "GitHub raw content" "warn" "HTTP $http_status" "Unexpected response"
    fi
}

# Print "<URI><TAB><components>" for every enabled binary ("deb") source:
# one-line entries from sources.list and sources.list.d/*.list (with or without
# "[options]"), then deb822 stanzas from sources.list.d/*.sources, each set in
# file-name order. A stanza whose Enabled: field is one of apt's false values
# (no, false, off, without, disable; any case) is skipped. Read-only text
# parsing; nothing is executed (#462).
_acfs_doctor_apt_source_uris() {
    local apt_dir="${1:-/etc/apt}"
    local -a list_files=() sources_files=()
    local file=""

    [[ -f "$apt_dir/sources.list" ]] && list_files+=("$apt_dir/sources.list")
    for file in "$apt_dir"/sources.list.d/*; do
        [[ -f "$file" ]] || continue
        case "${file##*/}" in
            *.list) list_files+=("$file") ;;
            *.sources) sources_files+=("$file") ;;
        esac
    done

    if [[ ${#list_files[@]} -gt 0 ]]; then
        awk '
            { sub(/#.*/, "") }
            $1 == "deb" {
                i = 2
                if ($i ~ /^\[/) {
                    while (i <= NF && $i !~ /\]$/) i++
                    i++
                }
                if (i > NF) next
                # deb [options] URI suite component...
                comps = ""
                for (k = i + 2; k <= NF; k++) comps = comps " " $k
                print $i "\t" comps
            }
        ' "${list_files[@]}" 2>/dev/null || true
    fi
    if [[ ${#sources_files[@]} -gt 0 ]]; then
        awk '
            function flush(   n, k, u, off) {
                off = tolower(enabled)
                gsub(/[ \t\r]+$/, "", off)
                if (types ~ /(^|[ \t])deb([ \t]|$)/ && off !~ /^(no|false|off|without|disable)$/) {
                    n = split(uris, u, /[ \t]+/)
                    for (k = 1; k <= n; k++) if (u[k] != "") print u[k] "\t " comps
                }
                types = ""; uris = ""; comps = ""; enabled = ""; last = ""
            }
            FNR == 1 { flush() }
            /^[ \t]*#/ { next }
            /^[ \t]*$/ { flush(); next }
            /^[ \t]/ {
                if (last == "uris") uris = uris " " $0
                else if (last == "components") comps = comps " " $0
                next
            }
            {
                key = tolower($0); sub(/:.*/, "", key)
                val = $0; sub(/^[^:]*:[ \t]*/, "", val)
                last = key
                if (key == "types") types = val
                else if (key == "uris") uris = val
                else if (key == "components") comps = val
                else if (key == "enabled") enabled = val
            }
            END { flush() }
        ' "${sources_files[@]}" 2>/dev/null || true
    fi
}

# Choose the distribution archive among the enabled sources: an http(s) URI
# whose path is /ubuntu, /ubuntu-ports or /debian, or a mirror that serves
# Ubuntu's archive under another path (e.g. /ubuntu/packages), recognized by
# the restricted, universe or multiverse components that only Ubuntu's archive
# uses. A regional archive is preferred over a security host (security.* or a
# path ending in /security). Vendor repositories are never chosen. The
# repository base path is kept, so the probe asks for <base>/dists/ (#462).
_acfs_doctor_apt_mirror_url() {
    local uri="" components="" path="" host="" archive="" security=""
    while IFS=$'\t' read -r uri components; do
        case "$uri" in
            http://*|https://*) ;;
            *) continue ;;
        esac
        host="${uri#*://}"
        path="/${host#*/}"
        [[ "$host" == */* ]] || path="/"
        host="${host%%/*}"
        path="${path%/}"
        case "$path" in
            /ubuntu|/ubuntu-ports|/debian) ;;
            *)
                [[ " $components " =~ [[:space:]](restricted|universe|multiverse)[[:space:]] ]] || continue
                ;;
        esac
        if [[ "$host" == security.* || "$path" == */security ]]; then
            [[ -n "$security" ]] || security="${uri%/}"
        else
            archive="${uri%/}"
            break
        fi
    done < <(_acfs_doctor_apt_source_uris "${1:-/etc/apt}")
    printf '%s\n' "${archive:-$security}"
}

# check_network_apt_mirror - APT mirror reachability check
# Related: bead bd-31ps.7.2
# Tests connectivity to the configured APT mirror
check_network_apt_mirror() {
    local apt_dir="${1:-/etc/apt}"
    local curl_bin=""
    curl_bin="$(_acfs_doctor_system_binary_path curl 2>/dev/null || true)"
    if [[ -z "$curl_bin" ]]; then
        return  # Already warned in github check
    fi

    if [[ ! -d "$apt_dir" ]]; then
        check "deep.network.apt_mirror" "APT mirror" "skip" "APT is not configured on this system"
        return
    fi

    local mirror_url=""
    mirror_url="$(_acfs_doctor_apt_mirror_url "$apt_dir")"

    if [[ -z "$mirror_url" ]]; then
        check "deep.network.apt_mirror" "APT mirror" "warn" \
            "could not detect an enabled Ubuntu or Debian archive in $apt_dir/sources.list or $apt_dir/sources.list.d/" \
            "apt-cache policy  # lists the sources apt actually uses"
        return
    fi

    # Test mirror reachability
    local http_status
    http_status=$("$curl_bin" -sL --max-time 10 --connect-timeout 5 -o /dev/null -w "%{http_code}" "${mirror_url}/dists/" 2>/dev/null) || http_status="000"

    local mirror_host="${mirror_url#http*://}"
    mirror_host="${mirror_host%%/*}"

    if [[ "$http_status" == "200" ]] || [[ "$http_status" == "301" ]]; then
        check "deep.network.apt_mirror" "APT mirror" "pass" "$mirror_host reachable"
    elif [[ "$http_status" == "000" ]]; then
        check "deep.network.apt_mirror" "APT mirror" "warn" "$mirror_host unreachable" "Check /etc/apt/sources.list or network"
    else
        check "deep.network.apt_mirror" "APT mirror" "warn" "HTTP $http_status from $mirror_host" "May need to switch mirrors"
    fi
}

# deep_check_notifications - Verify ntfy.sh notification configuration and connectivity
# Related: GitHub issue #131
deep_check_notifications() {
    local runtime_home=""
    runtime_home="$(doctor_runtime_home)"
    local config_file="${runtime_home}/.config/acfs/config.yaml"
    local enabled="" topic="" server=""

    # Read config (same logic as notify.sh)
    if [[ -f "$config_file" ]]; then
        enabled=$(grep -E '^\s*ntfy_enabled\s*:' "$config_file" 2>/dev/null | head -1 | \
                  sed -E 's/^\s*ntfy_enabled\s*:\s*//; s/^["'"'"']//; s/["'"'"']$//' | \
                  sed 's/^[[:space:]]*//; s/[[:space:]]*$//' || true)
        topic=$(grep -E '^\s*ntfy_topic\s*:' "$config_file" 2>/dev/null | head -1 | \
                sed -E 's/^\s*ntfy_topic\s*:\s*//; s/^["'"'"']//; s/["'"'"']$//' | \
                sed 's/^[[:space:]]*//; s/[[:space:]]*$//' || true)
        server=$(grep -E '^\s*ntfy_server\s*:' "$config_file" 2>/dev/null | head -1 | \
                 sed -E 's/^\s*ntfy_server\s*:\s*//; s/^["'"'"']//; s/["'"'"']$//' | \
                 sed 's/^[[:space:]]*//; s/[[:space:]]*$//' || true)
    fi

    # Allow env overrides
    enabled="${ACFS_NTFY_ENABLED:-$enabled}"
    topic="${ACFS_NTFY_TOPIC:-$topic}"
    server="${ACFS_NTFY_SERVER:-$server}"
    server="${server:-https://ntfy.sh}"

    # Check configuration state
    if [[ "$enabled" != "true" ]]; then
        check "deep.notifications.ntfy" "ntfy.sh notifications" "warn" "not enabled" "acfs notifications enable"
        return
    fi

    if [[ -z "$topic" ]]; then
        check "deep.notifications.ntfy" "ntfy.sh notifications" "warn" "enabled but no topic set" "acfs notifications enable"
        return
    fi

    # Topic and enabled are set -- test server connectivity
    local curl_bin=""
    curl_bin="$(_acfs_doctor_system_binary_path curl 2>/dev/null || true)"
    if [[ -z "$curl_bin" ]]; then
        check "deep.notifications.ntfy" "ntfy.sh notifications" "warn" "curl not available" "$(doctor_pkg_install_hint curl)"
        return
    fi

    # HEAD request against the server health endpoint (lightweight)
    local http_code
    http_code=$("$curl_bin" -sL --max-time 5 --connect-timeout 3 -o /dev/null -w "%{http_code}" "${server}/v1/health" 2>/dev/null) || http_code="000"

    if [[ "$http_code" =~ ^2 ]]; then
        check "deep.notifications.ntfy" "ntfy.sh notifications" "pass" "enabled, server reachable (${server})"
    elif [[ "$http_code" == "000" ]]; then
        check "deep.notifications.ntfy" "ntfy.sh notifications" "warn" "server unreachable (${server})" "Check network or acfs notifications set-server <url>"
    else
        check "deep.notifications.ntfy" "ntfy.sh notifications" "warn" "server returned HTTP ${http_code}" "Check server URL: ${server}"
    fi
}

# check_vault_configured - Check if Vault is configured and reachable
# Related: bead azw
check_vault_configured() {
    doctor_skip_unselected_check "deep.cloud.vault_config" "Vault configuration" && return 0
    local auth_home=""
    local vault_bin=""
    auth_home="$(doctor_runtime_home)"

    # Skip if not installed
    if ! vault_bin="$(doctor_binary_path vault 2>/dev/null || true)" || [[ -z "$vault_bin" ]]; then
        check "deep.cloud.vault_status" "Vault" "warn" "not installed" "Install from https://www.vaultproject.io/"
        return
    fi

    # Check if VAULT_ADDR is set (required for vault to work)
    if [[ -z "${VAULT_ADDR:-}" ]]; then
        # Check common config locations
        if _acfs_doctor_shell_has_active_assignment "$auth_home/.zshrc.local" "VAULT_ADDR"; then
            check "deep.cloud.vault_config" "Vault config" "pass" "VAULT_ADDR in ~/.zshrc.local"
        else
            check "deep.cloud.vault_config" "Vault config" "warn" "VAULT_ADDR not set" "export VAULT_ADDR=https://your-vault-server:8200"
        fi
        return
    fi

    # VAULT_ADDR is set, try to connect
    if timeout 10 "$vault_bin" status &>/dev/null; then
        check "deep.cloud.vault_status" "Vault status" "pass" "connected to $VAULT_ADDR"
    else
        check "deep.cloud.vault_status" "Vault status" "warn" "not reachable" "Check VAULT_ADDR and network"
    fi
}

# check_gh_auth - GitHub CLI authentication check
# Related: bead azw
# Enhanced: Caching support (bead lz1)
check_gh_auth() {
    doctor_skip_unselected_check "deep.cloud.gh_auth" "GitHub authentication" && return 0
    local gh_bin=""

    if ! gh_bin="$(doctor_binary_path gh 2>/dev/null || true)" || [[ -z "$gh_bin" ]]; then
        check "deep.cloud.gh_auth" "GitHub CLI" "warn" "not installed" "$(doctor_pkg_install_hint gh github-cli)"
        return
    fi

    # Try cache first for auth status (bead lz1)
    local cached_result
    if cached_result=$(get_cached_result "gh_auth"); then
        check "deep.cloud.gh_auth" "GitHub CLI auth" "pass" "$cached_result (cached)"
        return
    fi

    # Run with timeout
    local result status=0
    result=$(run_with_timeout "$DEEP_CHECK_TIMEOUT" "GitHub CLI auth" "$gh_bin" auth status 2>&1) || status=$?

    if ((status == 124 || status == 137 || status == 143)); then
        check_with_timeout_status "deep.cloud.gh_auth" "GitHub CLI auth" "timeout" "verification exceeded its deadline or was terminated" "Check network, then: gh auth login"
    elif ((status == 0)); then
        # Get the authenticated user for more detail
        local gh_user
        gh_user=$(timeout 5 "$gh_bin" api user --jq '.login' 2>/dev/null) || gh_user="authenticated"
        cache_result "gh_auth" "$gh_user"
        check "deep.cloud.gh_auth" "GitHub CLI auth" "pass" "$gh_user"
    else
        check "deep.cloud.gh_auth" "GitHub CLI auth" "warn" "not authenticated" "gh auth login"
    fi
}

# check_wrangler_auth - Cloudflare Wrangler authentication check
# Related: bead azw
# Enhanced: Caching and timeout support (bead lz1)
check_wrangler_auth() {
    doctor_skip_unselected_check "deep.cloud.wrangler_auth" "Wrangler authentication" && return 0
    local auth_home=""
    local wrangler_bin=""
    auth_home="$(doctor_runtime_home)"

    if ! wrangler_bin="$(doctor_binary_path wrangler 2>/dev/null || true)" || [[ -z "$wrangler_bin" ]]; then
        check "deep.cloud.wrangler_auth" "Wrangler (Cloudflare)" "warn" "not installed" "bun install -g --trust wrangler@latest"
        return
    fi

    # Try cache first (bead lz1)
    local cached_result
    if cached_result=$(get_cached_result "wrangler_auth"); then
        check "deep.cloud.wrangler_auth" "Wrangler (Cloudflare) auth" "pass" "$cached_result (cached)"
        return
    fi

    local shell_config_files=()
    mapfile -t shell_config_files < <(default_auth_config_files)
    if get_configured_secret "CLOUDFLARE_API_TOKEN" "${shell_config_files[@]}" >/dev/null; then
        cache_result "wrangler_auth" "CLOUDFLARE_API_TOKEN"
        check "deep.cloud.wrangler_auth" "Wrangler (Cloudflare) auth" "pass" "CLOUDFLARE_API_TOKEN set"
        return
    fi

    # Run with timeout
    local result status=0
    result=$(run_with_timeout "$DEEP_CHECK_TIMEOUT" "Wrangler auth" "$wrangler_bin" whoami 2>&1) || status=$?

    if ((status == 124 || status == 137 || status == 143)); then
        check_with_timeout_status "deep.cloud.wrangler_auth" "Wrangler (Cloudflare) auth" "timeout" "verification exceeded its deadline or was terminated" "Check network, then set CLOUDFLARE_API_TOKEN or run wrangler login from a browser-capable session"
    elif ((status == 0)); then
        # Extract account info from wrangler whoami output
        local wrangler_account="authenticated"
        if echo "$result" | grep -q "Account ID"; then
            wrangler_account="authenticated"
        fi
        cache_result "wrangler_auth" "$wrangler_account"
        check "deep.cloud.wrangler_auth" "Wrangler (Cloudflare) auth" "pass" "$wrangler_account"
    else
        # A wrangler config file alone does not prove the user is still
        # authenticated, so do not treat it as a pass if `whoami` failed.
        if [[ -f "$auth_home/.wrangler/config/default.toml" ]]; then
            check "deep.cloud.wrangler_auth" "Wrangler (Cloudflare) auth" "warn" "config file present but auth could not be verified" "Set CLOUDFLARE_API_TOKEN or rerun wrangler login from a browser-capable session"
        else
            check "deep.cloud.wrangler_auth" "Wrangler (Cloudflare) auth" "warn" "not authenticated" "Set CLOUDFLARE_API_TOKEN or run wrangler login from a browser-capable session"
        fi
    fi
}

# check_supabase_auth - Supabase CLI authentication check
# Related: bead azw
check_supabase_auth() {
    doctor_skip_unselected_check "deep.cloud.supabase_auth" "Supabase authentication" && return 0
    local auth_home=""
    local supabase_bin=""
    auth_home="$(doctor_runtime_home)"

    if ! supabase_bin="$(doctor_binary_path supabase 2>/dev/null || true)" || [[ -z "$supabase_bin" ]]; then
        check "deep.cloud.supabase_auth" "Supabase CLI" "warn" "not installed" "acfs update --cloud-only --force"
        return
    fi

    # Try cache first (bead lz1)
    local cached_result
    if cached_result=$(get_cached_result "supabase_auth"); then
        check "deep.cloud.supabase_auth" "Supabase CLI auth" "pass" "$cached_result (cached)"
        return
    fi

    # Check for SUPABASE_ACCESS_TOKEN (headless auth)
    local shell_config_files=()
    mapfile -t shell_config_files < <(default_auth_config_files)
    if get_configured_secret "SUPABASE_ACCESS_TOKEN" "${shell_config_files[@]}" >/dev/null; then
        cache_result "supabase_auth" "SUPABASE_ACCESS_TOKEN"
        check "deep.cloud.supabase_auth" "Supabase CLI auth" "pass" "SUPABASE_ACCESS_TOKEN set"
        return
    fi

    local token_file=""
    local token_files=(
        "$auth_home/.supabase/access-token"
        "$auth_home/.config/supabase/access-token"
    )
    for token_file in "${token_files[@]}"; do
        if [[ -f "$token_file" ]]; then
            local token_value=""
            token_value="$(cat "$token_file" 2>/dev/null || true)"
            if has_usable_secret "$token_value"; then
                cache_result "supabase_auth" "access-token file"
                check "deep.cloud.supabase_auth" "Supabase CLI auth" "pass" "access-token file present"
                return
            fi
        fi
    done

    check "deep.cloud.supabase_auth" "Supabase CLI auth" "warn" "not authenticated" "supabase login --token <token> (or set SUPABASE_ACCESS_TOKEN)"
}

# check_vercel_auth - Vercel CLI authentication check
# Related: bead azw
check_vercel_auth() {
    doctor_skip_unselected_check "deep.cloud.vercel_auth" "Vercel authentication" && return 0
    local auth_home=""
    local vercel_bin=""
    auth_home="$(doctor_runtime_home)"

    if ! vercel_bin="$(doctor_binary_path vercel 2>/dev/null || true)" || [[ -z "$vercel_bin" ]]; then
        check "deep.cloud.vercel_auth" "Vercel CLI" "warn" "not installed" "bun install -g --trust vercel@latest"
        return
    fi

    # Try cache first (bead lz1)
    local cached_result
    if cached_result=$(get_cached_result "vercel_auth"); then
        check "deep.cloud.vercel_auth" "Vercel CLI auth" "pass" "$cached_result (cached)"
        return
    fi

    local shell_config_files=()
    mapfile -t shell_config_files < <(default_auth_config_files)
    if get_configured_secret "VERCEL_TOKEN" "${shell_config_files[@]}" >/dev/null; then
        cache_result "vercel_auth" "VERCEL_TOKEN"
        check "deep.cloud.vercel_auth" "Vercel CLI auth" "pass" "VERCEL_TOKEN set"
        return
    fi

    # Run with timeout
    local result status=0
    result=$(run_with_timeout "$DEEP_CHECK_TIMEOUT" "Vercel auth" "$vercel_bin" whoami 2>&1) || status=$?

    if ((status == 124 || status == 137 || status == 143)); then
        check_with_timeout_status "deep.cloud.vercel_auth" "Vercel CLI auth" "timeout" "verification exceeded its deadline or was terminated" "Check network, then run vercel login or set VERCEL_TOKEN"
    elif ((status == 0)); then
        local vercel_user
        vercel_user=$(echo "$result" | head -n1 | tr -d ' ')
        [[ -z "$vercel_user" ]] && vercel_user="authenticated"
        cache_result "vercel_auth" "$vercel_user"
        check "deep.cloud.vercel_auth" "Vercel CLI auth" "pass" "$vercel_user"
    else
        local auth_file=""
        local auth_files=(
            "$auth_home/.config/vercel/auth.json"
            "$auth_home/.vercel/auth.json"
        )
        for auth_file in "${auth_files[@]}"; do
            [[ -f "$auth_file" ]] || continue
            if command -v jq &>/dev/null; then
                if json_file_has_usable_jq_value "$auth_file" '.token // empty | strings'; then
                    cache_result "vercel_auth" "auth file present"
                    check "deep.cloud.vercel_auth" "Vercel CLI auth" "pass" "auth file present"
                    return
                fi
            elif json_file_has_usable_string_key "$auth_file" "token"; then
                cache_result "vercel_auth" "auth file present"
                check "deep.cloud.vercel_auth" "Vercel CLI auth" "pass" "auth file present"
                return
            fi
        done

        check "deep.cloud.vercel_auth" "Vercel CLI auth" "warn" "not authenticated" "vercel login (or set VERCEL_TOKEN)"
    fi
}

# Print summary
print_summary() {
    echo ""

    # Print legend (bead qup)
    local doctor_ci="${ACFS_DOCTOR_CI:-false}"
    if [[ "$doctor_ci" != "true" ]]; then
        if [[ "$HAS_GUM" == "true" ]]; then
            gum style --foreground "$ACFS_MUTED" "  Legend: $(gum style --foreground "$ACFS_SUCCESS" "✓") installed  $(gum style --foreground "$ACFS_MUTED" "○") skipped  $(gum style --foreground "$ACFS_ERROR" "✖") missing  $(gum style --foreground "$ACFS_WARNING" "⚠") warning  $(gum style --foreground "$ACFS_WARNING" "?") timeout"
        else
            echo -e "  Legend: ${GREEN}✓${NC} installed  ${CYAN}○${NC} skipped  ${RED}✖${NC} missing  ${YELLOW}⚠${NC} warning  ${YELLOW}?${NC} timeout"
        fi
        # One-line tally so a human reading the end of the output (or a
        # screenshot) can see the outcome without counting glyphs.
        if [[ "$HAS_GUM" == "true" ]]; then
            gum style --foreground "$ACFS_MUTED" "  Summary: ${PASS_COUNT} passed, ${WARN_COUNT} warnings, ${FAIL_COUNT} failed, ${SKIP_COUNT} skipped"
        else
            echo -e "  Summary: ${GREEN}${PASS_COUNT} passed${NC}, ${YELLOW}${WARN_COUNT} warnings${NC}, ${RED}${FAIL_COUNT} failed${NC}, ${CYAN}${SKIP_COUNT} skipped${NC}"
        fi
    fi
}

# Print JSON output
# Enhanced per bead aqs: Includes deep check summary when --deep is used
print_json() {
    local checks_json
    checks_json=$(printf '%s,' "${JSON_CHECKS[@]}" | sed 's/,$//')

    local os_id="unknown"
    local os_version="unknown"
    if [[ -f /etc/os-release ]]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        os_id="${ID:-unknown}"
        os_version="${VERSION_ID:-unknown}"
    fi

    # Build deep summary JSON if deep mode was used
    local deep_summary_json=""
    if [[ "$DEEP_MODE" == "true" ]]; then
        local deep_total=$((DEEP_PASS_COUNT + DEEP_WARN_COUNT + DEEP_FAIL_COUNT))
        deep_summary_json=",
  \"deep_summary\": {\"pass\": $DEEP_PASS_COUNT, \"warn\": $DEEP_WARN_COUNT, \"fail\": $DEEP_FAIL_COUNT, \"total\": $deep_total, \"elapsed_seconds\": ${DEEP_CHECK_ELAPSED:-0}}"
    fi

    local fixes_json=""
    if [[ "$FIX_MODE" == "true" ]]; then
        local selectors_json="" selector=""
        for selector in "${DOCTOR_FIX_ONLY_SELECTORS[@]}"; do
            [[ -z "$selectors_json" ]] || selectors_json+=","
            selectors_json+="\"$(json_escape "$selector")\""
        done
        local selection_valid=true
        [[ "${1:-0}" -eq 0 ]] || selection_valid=false
        fixes_json=",
  \"fixes\": {\"dry_run\": $DRY_RUN_MODE, \"warning_fixes_enabled\": ${DOCTOR_FIX_YES:-false}, \"selectors\": [$selectors_json], \"selection_valid\": $selection_valid, \"applied\": ${FIX_APPLIED:-0}, \"planned\": ${#FIXES_DRY_RUN[@]}, \"filtered\": ${FIX_FILTERED:-0}, \"declined\": ${FIX_DECLINED:-0}, \"skipped\": ${FIX_SKIPPED:-0}, \"failed\": ${FIX_FAILED:-0}, \"manual\": ${FIX_MANUAL:-0}, \"finalized\": ${DOCTOR_FIX_FINALIZED:-false}}"
    fi

    local json_output
    json_output=$(cat << EOF
{
  "acfs_version": "$(json_escape "$ACFS_VERSION")",
  "timestamp": "$(json_escape "$(date -Iseconds)")",
  "mode": "$(json_escape "${ACFS_MODE:-vibe}")",
  "deep_mode": $DEEP_MODE,
  "user": "$(json_escape "$(_acfs_doctor_resolve_current_user 2>/dev/null || true)")",
  "os": {"id": "$(json_escape "$os_id")", "version": "$(json_escape "$os_version")"},
  "checks": [$checks_json],
  "summary": {"pass": $PASS_COUNT, "skip": $SKIP_COUNT, "warn": $WARN_COUNT, "fail": $FAIL_COUNT}$deep_summary_json$fixes_json
}
EOF
)

    # Use output formatting library if available
    if type -t acfs_format_output &>/dev/null; then
        local resolved_format
        resolved_format=$(acfs_resolve_format "$_DOCTOR_OUTPUT_FORMAT")
        acfs_format_output "$json_output" "$resolved_format" "$_DOCTOR_SHOW_STATS"
    else
        # Fallback: direct JSON output
        printf '%s\n' "$json_output"
    fi
}

# Main
# Surface per-tool version holds and post-install rollback state every doctor
# run (issue #357): a held tool must be reported, never silently skipped, and
# a tool whose fresh install failed verification should be visible here too.
# The nightly wrapper's health record (#448): an always-busy host skipped its
# update night after night while doctor still passed. Same reader as
# `acfs status`, sourced in a subshell and only from a copy carrying the
# health API marker, because older wrappers ran the whole update when sourced.
check_nightly_health() {
    doctor_skip_unselected_check "updates.nightly_runs" "Nightly updates" && return 0
    local state_file="$1" helper="" first_line="" marker="" output=""
    local level="" message="" json="" code="" fix=""
    local runtime_root="" checkpoint="" retry_command="" quoted=""

    [[ -e "$state_file" || -L "$state_file" ]] || return 0
    for helper in "$(_acfs_doctor_find_lib_script "nightly_update.sh" 2>/dev/null)" \
        "$(_acfs_doctor_find_scripts_script "nightly-update.sh" 2>/dev/null)"; do
        [[ -n "$helper" && -f "$helper" && -r "$helper" && ! -L "$helper" ]] || continue
        { IFS= read -r first_line; IFS= read -r marker; } < "$helper" || continue
        [[ "$first_line" == '#!'* && "$marker" == '# ACFS_NIGHTLY_HEALTH_API=1' ]] || continue
        output=$(
            # shellcheck source=/dev/null
            source "$helper" </dev/null >/dev/null 2>&1 || exit 1
            acfs_nightly_health_report "$state_file"
        ) || output=""
        IFS=$'\t' read -r level message json <<< "$output"
        [[ "$json" =~ \"code\":\"([a-z_]+)\" ]] && code="${BASH_REMATCH[1]}"
        case "$code" in
            skipped|retrying|retry_overdue|stale_success)
                runtime_root="$(_acfs_doctor_trusted_runtime_acfs_home 2>/dev/null || true)"
                checkpoint="${DOCTOR_SELECTION_STATE_FILE:-${ACFS_STATE_FILE:-}}"
                if [[ "$runtime_root" == "$(doctor_runtime_home)/.acfs" &&
                      ( -z "$checkpoint" || "$checkpoint" == "$runtime_root/state.json" ) ]]; then
                    retry_command="ACFS_NIGHTLY_MAX_RETRIES=0 ~/.acfs/scripts/nightly-update.sh"
                elif [[ -n "$runtime_root" ]]; then
                    printf -v quoted '%q' "$runtime_root"
                    retry_command="ACFS_HOME=$quoted"
                    if [[ -n "$checkpoint" ]]; then
                        printf -v quoted '%q' "$checkpoint"
                        retry_command+=" ACFS_STATE_FILE=$quoted"
                    fi
                    printf -v quoted '%q' "$runtime_root/scripts/nightly-update.sh"
                    retry_command+=" ACFS_NIGHTLY_MAX_RETRIES=0 $quoted"
                fi
                if [[ -n "$retry_command" ]]; then
                    fix="$retry_command  # resource-checked retry; acfs update --yes skips the load gate"
                fi
                ;;
            invalid_state)
                fix="inspect it, then: mv $state_file $state_file.bad  # the nightly refuses to run past it" ;;
            interrupted|run_overdue)
                fix="journalctl --user -u acfs-nightly-update.service -n 50" ;;
        esac
        case "$level" in
            pass|skip) check "updates.nightly_runs" "Nightly update runs" "$level" "${message#nightly: }"; return 0 ;;
            warn) check "updates.nightly_runs" "Nightly update runs" "warn" "${message#nightly: }" "$fix"; return 0 ;;
        esac
        break
    done
    check "updates.nightly_runs" "Nightly update runs" "warn" \
        "execution record present but no nightly health reader is deployed" \
        "acfs update --yes  # refreshes the ACFS runtime"
}

check_updates_health() {
    section "Updates"

    local holds_script=""
    holds_script="$(_acfs_doctor_find_lib_script "holds.sh" 2>/dev/null || true)"
    if [[ -n "$holds_script" && -f "$holds_script" ]] && ! type -t acfs_holds_tools &>/dev/null; then
        # shellcheck source=/dev/null
        source "$holds_script" 2>/dev/null || true
    fi

    if ! type -t acfs_holds_tools &>/dev/null; then
        check "updates.holds" "Version holds" "skip" "holds.sh not deployed (run acfs-update to sync the runtime)"
    else
        local -a held_tools=()
        local tool=""
        while IFS= read -r tool; do
            [[ -n "$tool" ]] && held_tools+=("$tool")
        done < <(acfs_holds_tools 2>/dev/null || true)

        if [[ ${#held_tools[@]} -eq 0 ]]; then
            check "updates.holds" "Version holds" "pass" "no tools held"
        else
            local details=""
            local hold_rc=0
            local hold_entry="" hold_expiry="" hold_reason="" hold_guidance=""
            for tool in "${held_tools[@]}"; do
                hold_rc=0
                details="$(acfs_holds_active_details "$tool" 2>/dev/null)" || hold_rc=$?
                case "$hold_rc" in
                    0)
                        # An unexpired hold is the user's deliberate choice —
                        # often one this product told them to make (a stale
                        # installer pin, security.sh) — so it is reported, not
                        # flagged, and the hint no longer says to undo it
                        # (#403). Only a hold with no expiry warns: it never
                        # resolves itself and updates skip the tool forever.
                        hold_expiry=""
                        hold_reason=""
                        hold_entry="$(acfs_holds_lookup "$tool" 2>/dev/null || true)"
                        IFS=$'\t' read -r _ _ hold_reason hold_expiry <<< "$hold_entry"
                        hold_guidance=""
                        case "$hold_reason" in
                            *"stale installer pin"*)
                                hold_guidance="; unhold once 'acfs update' no longer reports a checksum mismatch for $tool"
                                ;;
                        esac
                        if [[ -z "$hold_expiry" ]]; then
                            check "updates.holds.$tool" "Hold: $tool" "warn" \
                                "updates skip this tool indefinitely -- $details$hold_guidance" \
                                "give the hold an end date: acfs hold $tool --reason \"...\" --expiry YYYY-MM-DD (or, when no longer needed: acfs unhold $tool)"
                        else
                            check "updates.holds.$tool" "Hold: $tool" "pass" \
                                "updates skip this tool until $hold_expiry -- $details$hold_guidance"
                        fi
                        ;;
                    2)
                        check "updates.holds.$tool" "Hold: $tool" "warn" \
                            "EXPIRED and ignored by updates -- $details" \
                            "acfs unhold $tool (or extend it: acfs hold $tool --reason \"...\" --expiry YYYY-MM-DD)"
                        ;;
                    *)
                        check "updates.holds.$tool" "Hold: $tool" "warn" \
                            "hold entry present but unreadable"
                        ;;
                esac
            done
        fi
    fi

    # Rollback/backoff state written by acfs-update when a fresh install
    # failed its post-install smoke check and the previous binary was kept.
    local runtime_home=""
    runtime_home="$(doctor_runtime_home)"
    local rollback_state="${XDG_STATE_HOME:-$runtime_home/.local/state}/acfs/update-rollback.state"
    local reported_rollback=false
    if [[ -f "$rollback_state" ]]; then
        local rb_tool="" rb_count="" rb_epoch=""
        while read -r rb_tool rb_count rb_epoch; do
            [[ -n "$rb_tool" && "$rb_count" =~ ^[0-9]+$ ]] || continue
            reported_rollback=true
            check "updates.rollback.$rb_tool" "Rollback: $rb_tool" "warn" \
                "post-install verification failed ${rb_count} time(s); the previous binary was restored and nightly retries are backed off" \
                "acfs-update --force  # retry now, or investigate the upstream release"
        done < "$rollback_state"
    fi
    if [[ "$reported_rollback" != "true" ]]; then
        check "updates.rollback" "Post-install rollback" "pass" "no tools rolled back"
    fi

    # A custom installation owns its execution record alongside its runtime,
    # independently of the account home and the checkpoint's own location.
    local runtime_root=""
    runtime_root="$(_acfs_doctor_trusted_runtime_acfs_home 2>/dev/null || true)"
    if [[ -n "$runtime_root" ]]; then
        check_nightly_health "$runtime_root/nightly-update.state"
    fi

    check_runtime_deploy_skew

    blank_line
}

_acfs_doctor_file_sha256() {
    local file="${1:-}"
    [[ -n "$file" && -f "$file" && -r "$file" ]] || return 1
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$file" 2>/dev/null | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$file" 2>/dev/null | awk '{print $1}'
    else
        return 1
    fi
}

# Checkout-vs-deployed runtime skew (issue #360, reusing the #364 checkout
# detection): on a git-checkout install, `acfs-update --no-self-update` (the
# shipped nightly default) updates stack tools while leaving the checkout AND
# the deployed ~/.acfs runtime copies (bin/acfs, bin/acfs-update,
# scripts/lib/*.sh) alone. A checkout that drifts ahead of -- or far behind --
# the deployed runtime produces the mixed state from the field report, where
# `acfs services status` invoked the credential wizard. Detect the
# disagreement and print the exact refresh command.
check_runtime_deploy_skew() {
    local runtime_home=""
    runtime_home="$(doctor_runtime_home)"
    local deployed_root="$runtime_home/.acfs"
    [[ -d "$deployed_root" ]] || return 0

    # Discover a git checkout the way update.sh's repo discovery does.
    local script_root=""
    script_root="$(cd "$SCRIPT_DIR/../.." 2>/dev/null && pwd || true)"
    local checkout_root=""
    local candidate=""
    for candidate in \
        "$script_root" \
        "$deployed_root" \
        "/data/projects/agentic_coding_flywheel_setup" \
        "/dp/agentic_coding_flywheel_setup" \
        "$runtime_home/agentic_coding_flywheel_setup"; do
        [[ -n "$candidate" && -d "$candidate/.git" && -f "$candidate/scripts/lib/update.sh" ]] || continue
        checkout_root="$candidate"
        break
    done

    if [[ -z "$checkout_root" ]]; then
        # Tarball/deployed-only install: nothing to disagree with.
        return 0
    fi

    if [[ "$checkout_root" == "$deployed_root" ]]; then
        check "updates.runtime_skew" "Runtime deploy sync" "pass" "self-managed checkout (~/.acfs is the git checkout)"
        return 0
    fi

    # Compare the runtime files a stale deployment actually bites on.
    local -a skew_pairs=(
        "scripts/lib/update.sh:scripts/lib/update.sh"
        "scripts/lib/doctor.sh:bin/acfs"
        "scripts/acfs-update:bin/acfs-update"
        "scripts/lib/acfs-services.sh:scripts/lib/acfs-services.sh"
    )
    local -a stale_files=()
    local pair="" repo_rel="" deployed_rel="" repo_file="" deployed_file=""
    local repo_sha="" deployed_sha=""
    local hash_available=true
    for pair in "${skew_pairs[@]}"; do
        repo_rel="${pair%%:*}"
        deployed_rel="${pair##*:}"
        repo_file="$checkout_root/$repo_rel"
        deployed_file="$deployed_root/$deployed_rel"
        [[ -f "$repo_file" && -f "$deployed_file" ]] || continue
        repo_sha="$(_acfs_doctor_file_sha256 "$repo_file" 2>/dev/null || true)"
        deployed_sha="$(_acfs_doctor_file_sha256 "$deployed_file" 2>/dev/null || true)"
        if [[ -z "$repo_sha" || -z "$deployed_sha" ]]; then
            hash_available=false
            continue
        fi
        [[ "$repo_sha" == "$deployed_sha" ]] || stale_files+=("$deployed_rel")
    done

    if [[ "$hash_available" != "true" && ${#stale_files[@]} -eq 0 ]]; then
        check "updates.runtime_skew" "Runtime deploy sync" "skip" "no sha256 tool available to compare checkout vs deployed runtime"
        return 0
    fi

    local head_desc=""
    head_desc="$(git -C "$checkout_root" log -1 --format=%h 2>/dev/null || true)"

    if [[ ${#stale_files[@]} -eq 0 ]]; then
        check "updates.runtime_skew" "Runtime deploy sync" "pass" "deployed ~/.acfs runtime matches the checkout at $checkout_root${head_desc:+ (HEAD $head_desc)}"
    else
        check "updates.runtime_skew" "Runtime deploy sync" "warn" \
            "checkout at $checkout_root${head_desc:+ (HEAD $head_desc)} and the deployed ~/.acfs runtime disagree (${#stale_files[@]} file(s): ${stale_files[*]}). The nightly's --no-self-update leaves both the checkout and these deployed copies alone, so stack tools can be current while the control plane is stale" \
            "git -C $checkout_root pull --rebase && acfs-update --shell-only  # refresh the checkout, then redeploy the runtime copies"
    fi
}

main() {
    local invoked_as
    invoked_as="$(basename "${0:-acfs}")"

    # If installed as `acfs`, support the unified CLI subcommands.
    local subcmd="${1:-}"
    case "$subcmd" in
        doctor|check)
            shift
            ;;
        undo)
            # `acfs undo --list | <change-id> | --all` — reverses changes
            # recorded by `acfs doctor --fix`. The command was documented and
            # printed in --fix output but never dispatched, so it fell through
            # to a full doctor run.
            shift
            if ! type -t acfs_undo_command &>/dev/null; then
                echo "Error: undo support unavailable (doctor_fix.sh/autofix.sh not loaded)" >&2
                return 1
            fi
            acfs_undo_command "$@"
            return $?
            ;;
        info|i)
            shift
            local info_script=""
            info_script="$(_acfs_doctor_find_lib_script "info.sh" 2>/dev/null || true)"

            if [[ -n "$info_script" ]]; then
                _acfs_doctor_exec_bash_script "$info_script" "$@"
            fi

            echo "Error: info.sh not found" >&2
            return 1
            ;;
        status)
            shift
            local status_script=""
            status_script="$(_acfs_doctor_find_lib_script "status.sh" 2>/dev/null || true)"

            if [[ -n "$status_script" ]]; then
                _acfs_doctor_exec_bash_script "$status_script" "$@"
            fi

            echo "Error: status.sh not found" >&2
            return 1
            ;;
        rescue|rescue-advisor|first-run-rescue)
            shift
            local rescue_script=""
            rescue_script="$(_acfs_doctor_find_lib_script "rescue.sh" 2>/dev/null || true)"

            if [[ -n "$rescue_script" ]]; then
                _acfs_doctor_exec_bash_script "$rescue_script" "$@"
            fi

            echo "Error: rescue.sh not found" >&2
            return 1
            ;;
        capacity|cap)
            shift
            local capacity_script=""
            capacity_script="$(_acfs_doctor_find_lib_script "capacity.sh" 2>/dev/null || true)"

            if [[ -n "$capacity_script" ]]; then
                _acfs_doctor_exec_bash_script "$capacity_script" "$@"
            fi

            echo "Error: capacity.sh not found" >&2
            return 1
            ;;
        policy-lint|policy_lint)
            shift
            local policy_lint_script=""
            policy_lint_script="$(_acfs_doctor_find_lib_script "policy_lint.sh" 2>/dev/null || true)"

            if [[ -n "$policy_lint_script" ]]; then
                _acfs_doctor_exec_bash_script "$policy_lint_script" "$@"
            fi

            echo "Error: policy_lint.sh not found" >&2
            return 1
            ;;
        credential-preflight|credential_preflight|secrets-preflight|secrets_preflight)
            shift
            local credential_preflight_script=""
            credential_preflight_script="$(_acfs_doctor_find_lib_script "credential_preflight.sh" 2>/dev/null || true)"

            if [[ -n "$credential_preflight_script" ]]; then
                _acfs_doctor_exec_bash_script "$credential_preflight_script" "$@"
            fi

            echo "Error: credential_preflight.sh not found" >&2
            return 1
            ;;
        swarm)
            shift
            local swarm_subcmd="${1:-status}"
            case "$swarm_subcmd" in
                launch)
                    [[ $# -gt 0 ]] && shift
                    local swarm_launch_script=""
                    swarm_launch_script="$(_acfs_doctor_find_lib_script "swarm_launch.sh" 2>/dev/null || true)"

                    if [[ -n "$swarm_launch_script" ]]; then
                        _acfs_doctor_exec_bash_script "$swarm_launch_script" "$@"
                    fi

                    echo "Error: swarm_launch.sh not found" >&2
                    return 1
                    ;;
                plan|advisor)
                    [[ $# -gt 0 ]] && shift
                    local swarm_plan_script=""
                    swarm_plan_script="$(_acfs_doctor_find_lib_script "swarm_plan.sh" 2>/dev/null || true)"

                    if [[ -n "$swarm_plan_script" ]]; then
                        _acfs_doctor_exec_bash_script "$swarm_plan_script" "$@"
                    fi

                    echo "Error: swarm_plan.sh not found" >&2
                    return 1
                    ;;
                status|snapshot)
                    [[ $# -gt 0 ]] && shift
                    local swarm_status_script=""
                    swarm_status_script="$(_acfs_doctor_find_lib_script "swarm_status.sh" 2>/dev/null || true)"

                    if [[ -n "$swarm_status_script" ]]; then
                        _acfs_doctor_exec_bash_script "$swarm_status_script" "$@"
                    fi

                    echo "Error: swarm_status.sh not found" >&2
                    return 1
                    ;;
                doctor|preflight)
                    [[ $# -gt 0 ]] && shift
                    local swarm_doctor_script=""
                    swarm_doctor_script="$(_acfs_doctor_find_lib_script "swarm_doctor.sh" 2>/dev/null || true)"

                    if [[ -n "$swarm_doctor_script" ]]; then
                        _acfs_doctor_exec_bash_script "$swarm_doctor_script" "$@"
                    fi

                    echo "Error: swarm_doctor.sh not found" >&2
                    return 1
                    ;;
                simulate|simulation|dry-run)
                    [[ $# -gt 0 ]] && shift
                    local swarm_simulation_script=""
                    swarm_simulation_script="$(_acfs_doctor_find_lib_script "swarm_simulation.sh" 2>/dev/null || true)"

                    if [[ -n "$swarm_simulation_script" ]]; then
                        _acfs_doctor_exec_bash_script "$swarm_simulation_script" "$@"
                    fi

                    echo "Error: swarm_simulation.sh not found" >&2
                    return 1
                    ;;
                packet|packets|startup-packet)
                    [[ $# -gt 0 ]] && shift
                    local swarm_packet_script=""
                    swarm_packet_script="$(_acfs_doctor_find_lib_script "swarm_packet.sh" 2>/dev/null || true)"

                    if [[ -n "$swarm_packet_script" ]]; then
                        _acfs_doctor_exec_bash_script "$swarm_packet_script" "$@"
                    fi

                    echo "Error: swarm_packet.sh not found" >&2
                    return 1
                    ;;
                assign|assignment|allocate|allocations)
                    [[ $# -gt 0 ]] && shift
                    local swarm_assign_script=""
                    swarm_assign_script="$(_acfs_doctor_find_lib_script "swarm_assign.sh" 2>/dev/null || true)"

                    if [[ -n "$swarm_assign_script" ]]; then
                        _acfs_doctor_exec_bash_script "$swarm_assign_script" "$@"
                    fi

                    echo "Error: swarm_assign.sh not found" >&2
                    return 1
                    ;;
                convergence|converge|audit)
                    [[ $# -gt 0 ]] && shift
                    local swarm_convergence_script=""
                    swarm_convergence_script="$(_acfs_doctor_find_lib_script "swarm_convergence.sh" 2>/dev/null || true)"

                    if [[ -n "$swarm_convergence_script" ]]; then
                        _acfs_doctor_exec_bash_script "$swarm_convergence_script" "$@"
                    fi

                    echo "Error: swarm_convergence.sh not found" >&2
                    return 1
                    ;;
                calibration|calibrate|capacity-calibration)
                    [[ $# -gt 0 ]] && shift
                    local swarm_calibration_script=""
                    swarm_calibration_script="$(_acfs_doctor_find_lib_script "swarm_calibration.sh" 2>/dev/null || true)"

                    if [[ -n "$swarm_calibration_script" ]]; then
                        _acfs_doctor_exec_bash_script "$swarm_calibration_script" "$@"
                    fi

                    echo "Error: swarm_calibration.sh not found" >&2
                    return 1
                    ;;
                inventory|hosts|host-inventory)
                    [[ $# -gt 0 ]] && shift
                    local swarm_inventory_script=""
                    swarm_inventory_script="$(_acfs_doctor_find_lib_script "swarm_inventory.sh" 2>/dev/null || true)"

                    if [[ -n "$swarm_inventory_script" ]]; then
                        _acfs_doctor_exec_bash_script "$swarm_inventory_script" "$@"
                    fi

                    echo "Error: swarm_inventory.sh not found" >&2
                    return 1
                    ;;
                help|-h|--help)
                    echo "Usage: acfs swarm <plan|launch|status|doctor|simulate|packet|assign|convergence|calibration|inventory> [--json]"
                    return 0
                    ;;
                *)
                    echo "Error: unknown swarm subcommand: $swarm_subcmd" >&2
                    echo "Try 'acfs swarm status --help' for usage." >&2
                    return 2
                    ;;
            esac
            ;;
        swarm-plan|swarm_plan)
            shift
            local swarm_plan_script=""
            swarm_plan_script="$(_acfs_doctor_find_lib_script "swarm_plan.sh" 2>/dev/null || true)"

            if [[ -n "$swarm_plan_script" ]]; then
                _acfs_doctor_exec_bash_script "$swarm_plan_script" "$@"
            fi

            echo "Error: swarm_plan.sh not found" >&2
            return 1
            ;;
        swarm-status|swarm_status)
            shift
            local swarm_status_script=""
            swarm_status_script="$(_acfs_doctor_find_lib_script "swarm_status.sh" 2>/dev/null || true)"

            if [[ -n "$swarm_status_script" ]]; then
                _acfs_doctor_exec_bash_script "$swarm_status_script" "$@"
            fi

            echo "Error: swarm_status.sh not found" >&2
            return 1
            ;;
        swarm-simulate|swarm_simulate)
            shift
            local swarm_simulation_script=""
            swarm_simulation_script="$(_acfs_doctor_find_lib_script "swarm_simulation.sh" 2>/dev/null || true)"

            if [[ -n "$swarm_simulation_script" ]]; then
                _acfs_doctor_exec_bash_script "$swarm_simulation_script" "$@"
            fi

            echo "Error: swarm_simulation.sh not found" >&2
            return 1
            ;;
        swarm-packet|swarm_packet)
            shift
            local swarm_packet_script=""
            swarm_packet_script="$(_acfs_doctor_find_lib_script "swarm_packet.sh" 2>/dev/null || true)"

            if [[ -n "$swarm_packet_script" ]]; then
                _acfs_doctor_exec_bash_script "$swarm_packet_script" "$@"
            fi

            echo "Error: swarm_packet.sh not found" >&2
            return 1
            ;;
        swarm-assign|swarm_assign)
            shift
            local swarm_assign_script=""
            swarm_assign_script="$(_acfs_doctor_find_lib_script "swarm_assign.sh" 2>/dev/null || true)"

            if [[ -n "$swarm_assign_script" ]]; then
                _acfs_doctor_exec_bash_script "$swarm_assign_script" "$@"
            fi

            echo "Error: swarm_assign.sh not found" >&2
            return 1
            ;;
        swarm-convergence|swarm_convergence)
            shift
            local swarm_convergence_script=""
            swarm_convergence_script="$(_acfs_doctor_find_lib_script "swarm_convergence.sh" 2>/dev/null || true)"

            if [[ -n "$swarm_convergence_script" ]]; then
                _acfs_doctor_exec_bash_script "$swarm_convergence_script" "$@"
            fi

            echo "Error: swarm_convergence.sh not found" >&2
            return 1
            ;;
        swarm-calibration|swarm_calibration)
            shift
            local swarm_calibration_script=""
            swarm_calibration_script="$(_acfs_doctor_find_lib_script "swarm_calibration.sh" 2>/dev/null || true)"

            if [[ -n "$swarm_calibration_script" ]]; then
                _acfs_doctor_exec_bash_script "$swarm_calibration_script" "$@"
            fi

            echo "Error: swarm_calibration.sh not found" >&2
            return 1
            ;;
        swarm-inventory|swarm_inventory)
            shift
            local swarm_inventory_script=""
            swarm_inventory_script="$(_acfs_doctor_find_lib_script "swarm_inventory.sh" 2>/dev/null || true)"

            if [[ -n "$swarm_inventory_script" ]]; then
                _acfs_doctor_exec_bash_script "$swarm_inventory_script" "$@"
            fi

            echo "Error: swarm_inventory.sh not found" >&2
            return 1
            ;;
        coordinate|coord)
            shift
            local coordinate_subcmd="${1:-doctor}"
            case "$coordinate_subcmd" in
                doctor|preflight)
                    [[ $# -gt 0 ]] && shift
                    ;;
                help|-h|--help)
                    echo "Usage: acfs coordinate doctor [--json]"
                    return 0
                    ;;
                *)
                    echo "Error: unknown coordinate subcommand: $coordinate_subcmd" >&2
                    echo "Try 'acfs coordinate doctor --help' for usage." >&2
                    return 2
                    ;;
            esac

            local swarm_doctor_script=""
            swarm_doctor_script="$(_acfs_doctor_find_lib_script "swarm_doctor.sh" 2>/dev/null || true)"

            if [[ -n "$swarm_doctor_script" ]]; then
                _acfs_doctor_exec_bash_script "$swarm_doctor_script" "$@"
            fi

            echo "Error: swarm_doctor.sh not found" >&2
            return 1
            ;;
        dashboard|dash)
            shift
            local dashboard_script=""
            dashboard_script="$(_acfs_doctor_find_lib_script "dashboard.sh" 2>/dev/null || true)"

            if [[ -n "$dashboard_script" ]]; then
                _acfs_doctor_exec_bash_script "$dashboard_script" "$@"
            fi

            echo "Error: dashboard.sh not found" >&2
            return 1
            ;;
        continue|progress)
            shift
            local continue_script=""
            continue_script="$(_acfs_doctor_find_lib_script "continue.sh" 2>/dev/null || true)"

            if [[ -n "$continue_script" ]]; then
                _acfs_doctor_exec_bash_script "$continue_script" "$@"
            fi

            echo "Error: continue.sh not found" >&2
            return 1
            ;;
        changelog|changes|log)
            shift
            local changelog_script=""
            changelog_script="$(_acfs_doctor_find_lib_script "changelog.sh" 2>/dev/null || true)"

            if [[ -n "$changelog_script" ]]; then
                _acfs_doctor_exec_bash_script "$changelog_script" "$@"
            fi

            echo "Error: changelog.sh not found" >&2
            return 1
            ;;
        export-config|export)
            shift
            local export_config_script=""
            export_config_script="$(_acfs_doctor_find_lib_script "export-config.sh" 2>/dev/null || true)"

            if [[ -n "$export_config_script" ]]; then
                _acfs_doctor_exec_bash_script "$export_config_script" "$@"
            fi

            echo "Error: export-config.sh not found" >&2
            return 1
            ;;
        cheatsheet|cs)
            shift
            local cheatsheet_script=""
            cheatsheet_script="$(_acfs_doctor_find_lib_script "cheatsheet.sh" 2>/dev/null || true)"

            if [[ -n "$cheatsheet_script" ]]; then
                _acfs_doctor_exec_bash_script "$cheatsheet_script" "$@"
            fi

            echo "Error: cheatsheet.sh not found" >&2
            return 1
            ;;
        session|sessions)
            shift
            acfs_session_main "$@"
            return $?
            ;;
        update)
            shift
            local update_script=""
            update_script="$(_acfs_doctor_find_lib_script "update.sh" 2>/dev/null || true)"

            if [[ -n "$update_script" ]]; then
                _acfs_doctor_exec_bash_script "$update_script" "$@"
            fi

            echo "Error: update.sh not found" >&2
            return 1
            ;;
        hold|unhold|holds)
            # Per-tool version holds for the updater (issue #357).
            local holds_action="$subcmd"
            shift
            local holds_script=""
            holds_script="$(_acfs_doctor_find_lib_script "holds.sh" 2>/dev/null || true)"

            if [[ -n "$holds_script" ]]; then
                case "$holds_action" in
                    hold) _acfs_doctor_exec_bash_script "$holds_script" add "$@" ;;
                    unhold) _acfs_doctor_exec_bash_script "$holds_script" remove "$@" ;;
                    holds) _acfs_doctor_exec_bash_script "$holds_script" list "$@" ;;
                esac
            fi

            echo "Error: holds.sh not found (run acfs-update to sync the runtime)" >&2
            return 1
            ;;
        newproj|new-project|new)
            shift
            local newproj_script=""
            newproj_script="$(_acfs_doctor_find_lib_script "newproj.sh" 2>/dev/null || true)"

            if [[ -n "$newproj_script" ]]; then
                _acfs_doctor_exec_bash_script "$newproj_script" "$@"
            fi

            echo "Error: newproj.sh not found" >&2
            return 1
            ;;
        agents|agent-guide)
            shift
            # Manage the ACFS-owned flywheel agent guide. Generation only
            # touches ~/.acfs/docs/flywheel-agent-guide.md; deployment into a
            # real instruction file is explicit and non-overwriting.
            local agents_generator=""
            agents_generator="$(doctor_binary_path flywheel-update-agents-md 2>/dev/null || true)"
            [[ -n "$agents_generator" ]] || agents_generator="$(command -v flywheel-update-agents-md 2>/dev/null || true)"
            if [[ -z "$agents_generator" ]]; then
                echo "Error: flywheel-update-agents-md not found (re-run the ACFS installer)" >&2
                return 1
            fi

            local agents_subcmd="${1:-update}"
            case "$agents_subcmd" in
                update|generate|refresh)
                    [[ $# -gt 0 ]] && shift
                    "$agents_generator" "$@"
                    return $?
                    ;;
                install|deploy)
                    [[ $# -gt 0 ]] && shift
                    "$agents_generator" deploy "$@"
                    return $?
                    ;;
                path)
                    "$agents_generator" path
                    return $?
                    ;;
                help|-h|--help)
                    "$agents_generator" --help
                    return $?
                    ;;
                *)
                    echo "Error: unknown agents subcommand: $agents_subcmd" >&2
                    echo "Usage: acfs agents [update|install <target>|path|help]" >&2
                    return 1
                    ;;
            esac
            ;;
        services|svc)
            shift
            local service_manager=""
            service_manager="$(_acfs_doctor_find_lib_script "acfs-services.sh" 2>/dev/null || true)"

            if [[ -n "$service_manager" ]]; then
                _acfs_doctor_exec_bash_script "$service_manager" "$@"
            fi

            echo "Error: acfs-services.sh not found" >&2
            return 1
            ;;
        services-setup|setup)
            shift
            local services_script=""
            services_script="$(_acfs_doctor_find_scripts_script "services-setup.sh" 2>/dev/null || true)"

            if [[ -n "$services_script" ]]; then
                _acfs_doctor_exec_bash_script "$services_script" "$@"
            fi

            echo "Error: services-setup.sh not found" >&2
            return 1
            ;;
        agent-readiness|agent_readiness|readiness)
            shift
            _acfs_doctor_exec_readiness "$@"
            return $?
            ;;
        support-bundle|bundle)
            shift
            local support_script=""
            support_script="$(_acfs_doctor_find_lib_script "support.sh" 2>/dev/null || true)"

            if [[ -n "$support_script" ]]; then
                _acfs_doctor_exec_bash_script "$support_script" "$@"
            fi

            echo "Error: support.sh not found" >&2
            return 1
            ;;
        provisioning-packet|provider-packet)
            shift
            local provisioning_packet_script=""
            provisioning_packet_script="$(_acfs_doctor_find_lib_script "provisioning_packet.sh" 2>/dev/null || true)"

            if [[ -n "$provisioning_packet_script" ]]; then
                _acfs_doctor_exec_bash_script "$provisioning_packet_script" "$@"
            fi

            echo "Error: provisioning_packet.sh not found" >&2
            return 1
            ;;
        # These were reachable only through the interactive zsh `acfs` function,
        # so bash, /usr/local/bin/acfs, agents and doctor's own fix hints
        # ("acfs notifications enable") hit "unknown option". The scripts are
        # installed and synced like every other lib helper.
        landing-plane|land|closeout)
            shift
            local landing_plane_script=""
            landing_plane_script="$(_acfs_doctor_find_lib_script "landing_plane.sh" 2>/dev/null || true)"

            if [[ -n "$landing_plane_script" ]]; then
                _acfs_doctor_exec_bash_script "$landing_plane_script" "$@"
            fi

            echo "Error: landing_plane.sh not found" >&2
            return 1
            ;;
        provenance|prov)
            shift
            local provenance_script=""
            provenance_script="$(_acfs_doctor_find_lib_script "provenance.sh" 2>/dev/null || true)"

            if [[ -n "$provenance_script" ]]; then
                _acfs_doctor_exec_bash_script "$provenance_script" "$@"
            fi

            echo "Error: provenance.sh not found" >&2
            return 1
            ;;
        notifications|notify)
            shift
            local notifications_script=""
            notifications_script="$(_acfs_doctor_find_lib_script "notifications.sh" 2>/dev/null || true)"

            if [[ -n "$notifications_script" ]]; then
                _acfs_doctor_exec_bash_script "$notifications_script" "$@"
            fi

            echo "Error: notifications.sh not found" >&2
            return 1
            ;;
        installer-cache)
            shift
            local offline_artifact_pack_script=""
            offline_artifact_pack_script="$(_acfs_doctor_find_lib_script "offline_artifact_pack.sh" 2>/dev/null || true)"

            if [[ -n "$offline_artifact_pack_script" ]]; then
                _acfs_doctor_exec_bash_script "$offline_artifact_pack_script" "$@"
            fi

            echo "Error: offline_artifact_pack.sh not found" >&2
            return 1
            ;;
        version|-v|--version)
            local version_file=""
            version_file="$(_acfs_doctor_find_project_path "VERSION" 2>/dev/null || true)"

            if [[ -n "$version_file" ]]; then
                cat "$version_file"
            else
                echo "${ACFS_VERSION:-unknown}"
            fi
            return 0
            ;;
        help|-h)
            print_acfs_help
            return 0
            ;;
        ""|--help)
            # As `acfs`, both mean the command list (like `acfs -h` and the zsh
            # wrapper); run directly as doctor.sh they stay doctor's own.
            if [[ "$invoked_as" == "acfs" ]]; then
                print_acfs_help
                return 0
            fi
            ;;
    esac

    # Parse args
    local fix_scope_requested=false
    local fix_prompt_requested=false
    while [[ $# -gt 0 ]]; do
        case $1 in
            --json)
                JSON_MODE=true
                shift
                ;;
            --format|-f)
                shift
                if [[ -z "${1:-}" || "$1" == -* ]]; then
                    echo "Error: --format requires a value (json or toon)" >&2
                    return 1
                fi
                _DOCTOR_OUTPUT_FORMAT="$1"
                JSON_MODE=true
                shift
                ;;
            --format=*)
                _DOCTOR_OUTPUT_FORMAT="${1#*=}"
                if [[ -z "$_DOCTOR_OUTPUT_FORMAT" ]]; then
                    echo "Error: --format requires a value (json or toon)" >&2
                    return 1
                fi
                JSON_MODE=true
                shift
                ;;
            --toon|-t)
                _DOCTOR_OUTPUT_FORMAT="toon"
                JSON_MODE=true
                shift
                ;;
            --stats)
                _DOCTOR_SHOW_STATS=true
                shift
                ;;
            --deep)
                DEEP_MODE=true
                shift
                ;;
            --quiet|-q)
                # Documented for years, never parsed: exit code only.
                QUIET_MODE=true
                shift
                ;;
            --no-cache)
                NO_CACHE=true
                shift
                ;;
            --fix)
                FIX_MODE=true
                shift
                ;;
            --dry-run)
                DRY_RUN_MODE=true
                shift
                ;;
            # Fix-mode options are forwarded to run_doctor_fix. They used to
            # fall into the catch-all `*) shift` below and vanish, so the
            # `acfs doctor --fix --yes` that every warning-level hint points
            # at applied nothing (#401).
            --yes|-y)
                FIX_ARGS+=("--yes")
                shift
                ;;
            --only)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --only requires a check ID, category, or module:<id>" >&2
                    return 2
                fi
                FIX_ARGS+=("--only" "$2")
                fix_scope_requested=true
                shift 2
                ;;
            --only=*)
                FIX_ARGS+=("$1")
                fix_scope_requested=true
                shift
                ;;
            --prompt)
                FIX_ARGS+=("--prompt")
                fix_prompt_requested=true
                shift
                ;;
            --help|-h)
                echo "Usage: acfs doctor [--json] [--format <fmt>] [--stats] [--deep] [--no-cache] [--fix] [--dry-run] [--yes] [--prompt] [--only <selectors>]"
                echo ""
                echo "Options:"
                echo "  --json           Output results as JSON"
                echo "  --format <fmt>   Output format: json or toon (env: ACFS_OUTPUT_FORMAT, TOON_DEFAULT_FORMAT)"
                echo "  --toon, -t       Shorthand for --format toon"
                echo "  --stats          Show token savings statistics (JSON vs TOON bytes)"
                echo "  --deep      Run functional tests (auth, connections)"
                echo "  --no-cache  Skip cache, run all checks fresh"
                echo "  --fix       Automatically apply safe fixes for failed checks"
                echo "  --dry-run   Preview fixes without applying (use with --fix)"
                echo "  --yes, -y   Also apply fixes for warning-level checks (use with --fix)"
                echo "  --prompt    Confirm each eligible repair at the terminal (requires --fix; add --yes for warnings)"
                echo "  --only <selectors>  Repair only comma-separated categories, exact check IDs, or module:<id> (requires --fix)"
                echo "  --quiet, -q Exit code only (0=healthy, 1=issues); suppresses all output"
                echo ""
                echo "By default, doctor runs quick existence checks only."
                echo "Use --deep for thorough validation including:"
                echo "  - Agent authentication (claude, codex, agy)"
                echo "  - Database connectivity (PostgreSQL)"
                echo "  - Cloud CLI authentication (vault, wrangler, etc.)"
                echo ""
                echo "Deep checks are cached for 5 minutes by default."
                echo "Use --no-cache to force fresh deep checks."
                echo ""
                echo "Fix mode applies safe, reversible fixes for common issues:"
                echo "  - PATH ordering in shell config"
                echo "  - Missing ACFS config files"
                echo "  - Missing symlinks for tools"
                echo "  - Missing zsh plugins"
                echo "Use --dry-run to preview fixes before applying."
                echo "With --only, all checks still run; every selector must match before any repair."
                echo "Bare categories match their checks (path); dotted IDs match exactly (path.ordering)."
                echo "Use module:<id> to select the checks owned by an installed module, including aliases."
                echo "Repeat --only to combine selections. Use --deep to select deep-check IDs."
                echo ""
                echo "Examples:"
                echo "  acfs doctor                   # Quick health check"
                echo "  acfs doctor --deep            # Full functional tests"
                echo "  acfs doctor --deep --no-cache # Force fresh deep checks"
                echo "  acfs doctor --json            # JSON output for tooling"
                echo "  acfs doctor --fix             # Apply safe fixes"
                echo "  acfs doctor --fix --dry-run   # Preview fixes"
                echo "  acfs doctor --fix --yes       # Also apply warning-level fixes"
                echo "  acfs doctor --fix --yes --only path,config --dry-run"
                echo "  acfs doctor --fix --only stack.ntm --json"
                echo "  acfs doctor --fix --dry-run --only module:agents.codex"
                echo "  acfs undo --list              # List changes recorded by --fix"
                echo "  acfs undo --all               # Undo the most recent fix session"
                exit 0
                ;;
            *)
                # Silently dropping unknown flags is what hid #401 for months:
                # a typo or an unforwarded flag looked like a successful run.
                echo "Error: unknown option '$1' (see: acfs doctor --help)" >&2
                return 2
                ;;
        esac
    done

    if [[ "$fix_prompt_requested" == true ]]; then
        if [[ "$FIX_MODE" != true ]]; then
            echo "Error: --prompt requires --fix" >&2
            return 2
        elif ! declare -F doctor_fix_confirm_repair >/dev/null; then
            echo "Error: prompting is unavailable in this doctor_fix.sh; update the ACFS runtime" >&2
            return 2
        fi
    fi
    if [[ "$fix_scope_requested" == "true" && "$FIX_MODE" != "true" ]]; then
        echo "Error: --only requires --fix; it selects repairs, not diagnostic checks" >&2
        return 2
    fi
    if [[ "$fix_scope_requested" == "true" ]] &&
       { ! declare -F doctor_fix_check_selected >/dev/null ||
         ! declare -F doctor_fix_validate_selection >/dev/null; }; then
        echo "Error: targeted repairs are unavailable in this doctor_fix.sh; update the ACFS runtime" >&2
        return 2
    fi

    # --quiet: exit code only. This must precede the banner below, not just
    # the checks — the first cut redirected right before check_identity and
    # the gum banner box still reached stdout. Genuine errors keep stderr.
    if [[ "$QUIET_MODE" == "true" ]]; then
        exec 1>/dev/null
    fi

    # `su <account>` and `sudo -u <account>` keep the caller's folder. Go, find
    # and others refuse to run from one this account can't enter, such as /root,
    # or from a deleted one, and a working tool would be reported as broken.
    if [[ ! -x "${PWD:-}" ]]; then
        cd "$TARGET_HOME" 2>/dev/null || cd /
    fi

    if ! doctor_load_module_selection; then
        # A corrupt scope must not become an apparently healthy empty install,
        # nor authorize --fix to install the default toolset. Report it before
        # initializing the fix session or running any tool probes.
        local requested_fix_mode="$FIX_MODE"
        FIX_MODE=false
        check "config.module_selection" "Saved installation selection" "fail" "$DOCTOR_SELECTION_ERROR"
        FIX_MODE="$requested_fix_mode"
        if [[ "$JSON_MODE" == true ]]; then
            print_json 1
        else
            print_summary
        fi
        return 1
    fi

    local_progress_record_doctor_invoked "$DEEP_MODE" "$FIX_MODE" "$DRY_RUN_MODE" "$JSON_MODE" 2>/dev/null || true

    if [[ "$JSON_MODE" != "true" ]]; then
        local os_pretty="unknown"
        if [[ -f /etc/os-release ]]; then
            # shellcheck disable=SC1091
            . /etc/os-release
            os_pretty="${PRETTY_NAME:-${ID:-unknown} ${VERSION_ID:-unknown}}"
        fi

        if [[ "$HAS_GUM" == "true" ]]; then
            echo ""
            gum style \
                --border rounded \
                --border-foreground "$ACFS_PRIMARY" \
                --padding "1 2" \
                --margin "0 0 1 0" \
                "$(gum style --foreground "$ACFS_ACCENT" --bold '🩺 ACFS Doctor') $(gum style --foreground "$ACFS_MUTED" "v$ACFS_VERSION")

$(gum style --foreground "$ACFS_MUTED" "User:") $(gum style --foreground "$ACFS_TEAL" "$(_acfs_doctor_resolve_current_user 2>/dev/null || true)")  $(gum style --foreground "$ACFS_MUTED" "Mode:") $(gum style --foreground "$ACFS_TEAL" "${ACFS_MODE:-vibe}")
$(gum style --foreground "$ACFS_MUTED" "OS:") $(gum style --foreground "$ACFS_TEAL" "$os_pretty")"
        else
            echo ""
            echo "ACFS Doctor v$ACFS_VERSION"
            echo "User: $(_acfs_doctor_resolve_current_user 2>/dev/null || true)"
            echo "Mode: ${ACFS_MODE:-vibe}"
            echo "OS: $os_pretty"
            echo ""
        fi
    fi

    # Initialize fix mode if enabled
    if [[ "$FIX_MODE" == "true" ]]; then
        if type -t run_doctor_fix &>/dev/null &&
           type -t dispatch_fix &>/dev/null &&
           type -t finalize_doctor_fix &>/dev/null; then
            if [[ "$DRY_RUN_MODE" == "true" ]]; then
                FIX_ARGS+=("--dry-run")
            fi
            local fix_init_status=0
            if [[ "$JSON_MODE" == "true" ]]; then
                run_doctor_fix "${FIX_ARGS[@]}" >&2 || fix_init_status=$?
            else
                run_doctor_fix "${FIX_ARGS[@]}" || fix_init_status=$?
            fi
            # Never repair without the session lock and undo journal that
            # initialization establishes, including on partial failures.
            [[ "$fix_init_status" -eq 0 ]] || return "$fix_init_status"
            if [[ "$fix_scope_requested" == "true" && ${#DOCTOR_FIX_ONLY_SELECTORS[@]} -eq 0 ]]; then
                echo "Error: repair selection was not initialized; no diagnostics or repairs were run" >&2
                finalize_doctor_fix >&2 || true
                return 2
            fi
            DOCTOR_FIX_OBSERVED_IDS=()
            DOCTOR_FIX_PENDING_IDS=()
            DOCTOR_FIX_PENDING_STATUSES=()
            DOCTOR_FIX_PENDING_HINTS=()
            DOCTOR_FIX_SCOPED=false
            if [[ ${#DOCTOR_FIX_ONLY_SELECTORS[@]} -gt 0 ]]; then
                DOCTOR_FIX_SCOPED=true
            fi
        else
            echo "Error: doctor_fix.sh not fully loaded, --fix unavailable" >&2
            return 1
        fi
    fi

    check_identity
    check_ubuntu_archive_suites
    check_workspace
    check_shell
    check_core_tools
    check_agents
    check_credential_sources
    check_cloud
    check_stack
    check_service_binary_drift
    check_utilities
    check_updates_health
    check_manifest_supplemental
    show_skipped_tools

    # Run deep checks if --deep flag was provided
    if [[ "$DEEP_MODE" == "true" ]]; then
        run_deep_checks
    fi

    local fix_selection_status=0
    if [[ "$FIX_MODE" == "true" && "$DOCTOR_FIX_SCOPED" == "true" ]]; then
        doctor_fix_validate_selection "${DOCTOR_FIX_OBSERVED_IDS[@]}" || fix_selection_status=$?
        if [[ "$fix_selection_status" -eq 0 ]]; then
            local repair_index=0
            for ((repair_index = 0; repair_index < ${#DOCTOR_FIX_PENDING_IDS[@]}; repair_index++)); do
                doctor_dispatch_fix "${DOCTOR_FIX_PENDING_IDS[$repair_index]}" \
                    "${DOCTOR_FIX_PENDING_STATUSES[$repair_index]}" \
                    "${DOCTOR_FIX_PENDING_HINTS[$repair_index]}"
            done
        else
            echo "Error: no repairs applied because the selection did not match this diagnostic run" >&2
        fi
    fi

    if [[ "$JSON_MODE" != "true" ]]; then
        print_summary
    fi

    # Finalize fix mode if enabled
    local fix_finalize_status=0
    if [[ "$FIX_MODE" == "true" ]]; then
        if type -t finalize_doctor_fix &>/dev/null; then
            if [[ "$JSON_MODE" == "true" ]]; then
                # Keep stdout a single JSON document; the fix summary is
                # human-oriented text.
                finalize_doctor_fix >&2 || fix_finalize_status=$?
            else
                finalize_doctor_fix || fix_finalize_status=$?
            fi
        else
            echo "Error: doctor fix session finalization is unavailable" >&2
            fix_finalize_status=1
        fi
    fi

    if [[ "$JSON_MODE" == "true" ]]; then
        print_json "$fix_selection_status"
    fi

    [[ "$fix_selection_status" -eq 0 ]] || return "$fix_selection_status"

    # Exit with appropriate code. A --fix run whose fixes failed is not a
    # clean run either, even when no check reported FAIL.
    if [[ $FAIL_COUNT -gt 0 ]] || [[ "${FIX_FAILED:-0}" -gt 0 ]] || [[ "$fix_finalize_status" -ne 0 ]]; then
        exit 1
    fi
    exit 0
}

main "$@"
