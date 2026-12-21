#!/usr/bin/env python3
"""Bind NTM's managed provider commands to the selected ACFS installation.

The original TOML is retained before an atomic update. Only recognized native
defaults or exact commands generated here are managed; arbitrary shell commands
are never rewritten. Provider execution uses Python's standard library and the
installed ACFS state reader.
"""
import argparse
import base64
from collections import namedtuple
from contextlib import contextmanager
import datetime
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import pwd
import re
import signal
import shutil
import stat
import subprocess
import sys
import tempfile
import time

LIMIT = 1024 * 1024
MARKER = "{{/* ACFS agent policy v1 "
SWARM_SCHEMA = "acfs.ntm-swarm-policy.v1"
MODULES = {
    "claude": "agents.claude", "codex": "agents.codex",
    "agy": "agents.antigravity", "gemini": "agents.gemini",
    "grok": "agents.grok", "omp": "agents.omp",
    "opencode": "agents.opencode", "pi": "stack.pi_agent_rust",
}
KEYS = {"claude": "claude", "codex": "codex", "agy": "antigravity",
        "gemini": "gemini", "grok": "grok", "omp": "omp", "opencode": "oc"}
PERMISSIONS = {
    "claude": "--dangerously-skip-permissions",
    "codex": "--dangerously-bypass-approvals-and-sandbox",
    "gemini": "--yolo", "grok": "--always-approve", "omp": "--auto-approve",
}
# Model, effort and persona references must remain actual Go-template actions,
# so NTM's own unsupported-override guards and Claude hook injection still work.
MODEL = "{{if .Model}} --model {{shellQuote .Model}}{{end}}"
PERSONA = "{{if .SystemPromptFile}} --system-prompt-file {{shellQuote .SystemPromptFile}}{{end}}"
CLAUDE_HOOKS = "{{if .ClaudeSettings}} --settings {{shellQuote .ClaudeSettings}}{{end}}"
CODEX_ARGS = ' -m {{shellQuote (.Model | default "gpt-6.3-astra")}} -c model_reasoning_effort={{shellQuote (.ReasoningEffort | default "persistent")}}'
# Earlier shipped Codex arguments, still recognized so maintenance can update them.
XHIGH_CODEX_ARGS = ' -m {{shellQuote (.Model | default "gpt-6.3-astra")}} -c model_reasoning_effort={{shellQuote (.ReasoningEffort | default "xhigh")}}'
LEGACY_CODEX_ARGS = ' -m {{shellQuote (.Model | default "gpt-6.2-sol")}} -c model_reasoning_effort={{shellQuote (.ReasoningEffort | default "xhigh")}} -c model_reasoning_summary_format=experimental'
PI_COMMAND = "pi" + MODEL + "{{if .ReasoningEffort}} --thinking {{shellQuote .ReasoningEffort}}{{end}}{{if .SystemPromptFile}} --append-system-prompt {{shellQuote .SystemPromptFile}}{{end}}"

# style -> (provider, prefix, executable, arguments, permission flag placement)
STYLES = {
    "claude": ("claude", "{{memLimitPrefix}} ", "claude",
               MODEL + ' --effort {{shellQuote (.ReasoningEffort | default "xhigh")}}' + PERSONA, "before"),
    "codex": ("codex", '{{if .SystemPromptFile}}CODEX_SYSTEM_PROMPT="$(/bin/cat {{shellQuote .SystemPromptFile}})" {{end}}',
              "codex", CODEX_ARGS + " --search", "before"),
    "codex-acfs": ("codex", '{{if .SystemPromptFile}}CODEX_SYSTEM_PROMPT="$(cat {{shellQuote .SystemPromptFile}})" {{end}}',
                   "codex", " --search" + CODEX_ARGS, "before"),
    "gemini": ("gemini", "{{if .SystemPromptFile}}GEMINI_SYSTEM_MD={{shellQuote .SystemPromptFile}} {{end}}",
               "gemini", MODEL, "after"),
    "gemini-acfs": ("agy", "", "agy-locked", MODEL, ""),
    "agy": ("agy", "", "{{agyBinary}}",
            ' --model {{shellQuote .Model}}{{if .SystemPromptFile}} --prompt-interactive "$(/bin/cat {{shellQuote .SystemPromptFile}})"{{end}}', "before"),
    "grok": ("grok", "", "grok", MODEL + "{{if .ReasoningEffort}} --effort {{shellQuote .ReasoningEffort}}{{end}}", "before"),
    "omp": ("omp", "", "omp", MODEL + "{{if .ReasoningEffort}} --thinking {{shellQuote .ReasoningEffort}}{{end}}{{if .SystemPromptFile}} --append-system-prompt {{shellQuote .SystemPromptFile}}{{end}}", "before"),
    "opencode": ("opencode", "", "opencode", MODEL, ""),
}
for _provider, _command in (("claude", "claude"), ("codex", "codex"),
                           ("gemini", "gemini"), ("agy", "agy-locked"),
                           ("grok", "grok"), ("omp", "omp"), ("opencode", "opencode")):
    STYLES[_provider + "-simple"] = (_provider, "", _command, "", "before")
# This style is generated only for an explicitly reviewed swarm snapshot.
# Ordinary managed Antigravity commands retain the operator's model defaults.
STYLES["agy-swarm"] = STYLES["agy"]

PROJECT_ENV = {
    "GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE",
    "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_NAMESPACE",
    "GIT_IMPLICIT_WORK_TREE", "GIT_GRAFT_FILE", "GIT_REPLACE_REF_BASE", "GIT_PREFIX",
    "GIT_SHALLOW_FILE", "GIT_SUPER_PREFIX", "GIT_INTERNAL_SUPER_PREFIX",
    "GIT_CEILING_DIRECTORIES", "GIT_DISCOVERY_ACROSS_FILESYSTEM",
    "GIT_CONFIG", "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_COUNT",
    "BEADS_DIR", "BEADS_DB", "BD_DB", "BD_DATABASE", "BEADS_JSONL", "BEADS_CACHE_DIR",
}

class PolicyError(Exception):
    pass

def absolute(value, label):
    if not isinstance(value, str) or not value.startswith("/") or value == "/" or any(ord(c) < 32 or ord(c) == 127 for c in value):
        raise PolicyError(label + " must be an absolute, non-root path without control characters")
    value.encode("utf-8")
    return value

def read_regular(path, missing=False, dir_fd=None):
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW, dir_fd=dir_fd)
    except FileNotFoundError:
        if missing:
            return None
        raise
    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode):
            raise PolicyError("not a regular file: " + str(path))
        data = stream.read(LIMIT + 1)
    if len(data) > LIMIT:
        raise PolicyError("configuration exceeds the one-MiB limit: " + str(path))
    return data, info

def unchanged_file(previous, current):
    if previous is None or current is None:
        return previous is current
    attributes = ("st_dev", "st_ino", "st_mode", "st_uid", "st_gid", "st_mtime_ns")
    return previous[0] == current[0] and all(
        getattr(previous[1], attribute) == getattr(current[1], attribute) for attribute in attributes)

Installation = namedtuple("Installation", "checkpoint mode modules bin_dir")


def installation(binding, require_ntm=True, default_mode=None):
    """Authorize all commands in one review against the same bounded file."""
    home = absolute(binding["home"], "target home")
    state_file = absolute(binding["state"], "checkpoint")
    user = binding["user"]
    if pwd.getpwuid(os.geteuid()).pw_name != user:
        raise PolicyError("the selected installation belongs to a different account")
    canonical = state_file == str(Path(home) / ".acfs/state.json")
    loaded = read_regular(state_file, missing=canonical and binding["legacy"])
    default_bin = str(Path(home) / ".local/bin")
    if loaded is None:
        return Installation(None, "vibe", None, default_bin)

    # Use the same schema, duplicate-field, identity and catalogue checks as
    # readiness. Pass the bytes we will hash for review instead of reopening
    # the pathname. The Python fallback in state.sh needs stdin for its code.
    library = str(Path(__file__).resolve().parent)
    script = r'''
source "$1/state.sh" --selection-only >/dev/null || exit 1
_state_decode_module_selection /dev/fd/3 "$2" "$3" true "$4" 3<&0 || exit 1
if [[ -z "$ACFS_STATE_INSTALL_MODE" && -n "$5" ]]; then
    ACFS_STATE_INSTALL_MODE=$5
fi
case "$ACFS_STATE_INSTALL_MODE" in safe|vibe) ;; *) exit 1 ;; esac
state_validate_module_selection_catalog_file "$1/../generated/manifest_index.sh" || exit 2
printf '%s\n' "$ACFS_STATE_INSTALL_MODE" "$ACFS_STATE_SELECTION_MODE" "${ACFS_STATE_SELECTED_MODULES[@]}"
'''
    try:
        result = subprocess.run(["/bin/bash", "--noprofile", "--norc", "-p", "-c", script,
                                 "acfs-ntm-policy", library, home, user, "true" if canonical else "false",
                                 default_mode or ""],
                                env={"HOME": home, "PATH": "/usr/sbin:/usr/bin:/sbin:/bin"}, input=loaded[0],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=5)
    except subprocess.TimeoutExpired as error:
        raise PolicyError("ACFS checkpoint validation timed out") from error
    if result.returncode == 2:
        raise PolicyError("saved module selection cannot be validated against the installed ACFS catalogue; run acfs doctor")
    fields = result.stdout.decode("utf-8").splitlines()
    if (result.returncode or len(fields) < 2 or fields[0] not in ("safe", "vibe")
            or fields[1] not in ("scoped", "legacy")):
        raise PolicyError("invalid installation checkpoint or it does not belong to the selected account; run acfs doctor")
    modules = frozenset(fields[2:]) if fields[1] == "scoped" else None
    if require_ntm and modules is not None and "stack.ntm" not in modules:
        raise PolicyError("NTM is no longer selected for this installation")
    state = json.loads(loaded[0].decode("utf-8"))
    bin_dir = absolute(state.get("bin_dir") or default_bin, "saved executable directory")
    return Installation(loaded, fields[0], modules, bin_dir)

def require_provider(policy, provider):
    if policy.modules is not None and MODULES[provider] not in policy.modules:
        raise PolicyError(provider + " is no longer selected for this installation")

def toml_parser():
    try:
        import tomllib
        return tomllib
    except ImportError:
        try:
            import tomli
            return tomli
        except ImportError:
            try:
                from pip._vendor import tomli
                return tomli
            except ImportError as error:
                raise PolicyError("NTM policy setup requires Python 3.11+ or an already installed tomli parser; open an agent directly until it is available") from error

def quoted(value):
    return json.dumps(value, ensure_ascii=False).replace("\x7f", "\\u007f")

def toml_value(value):
    if isinstance(value, str):
        return quoted(value)
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return repr(value)
    if isinstance(value, (datetime.datetime, datetime.date, datetime.time)):
        return value.isoformat()
    if isinstance(value, list):
        return "[" + ", ".join(toml_value(v) for v in value) + "]"
    if isinstance(value, dict):
        return "{ " + ", ".join(quoted(k) + " = " + toml_value(v) for k, v in value.items()) + " }"
    raise PolicyError("unsupported TOML value: " + type(value).__name__)

def equivalent(left, right):
    if type(left) is not type(right):
        return False
    if isinstance(left, dict):
        return left.keys() == right.keys() and all(equivalent(left[k], right[k]) for k in left)
    if isinstance(left, list):
        return len(left) == len(right) and all(equivalent(a, b) for a, b in zip(left, right))
    if isinstance(left, float) and math.isnan(left):
        return math.isnan(right)
    return left == right

def encode_toml(data, parser):
    text = "# NTM provider defaults managed by ACFS; original retained beside this file.\n"
    text += "".join(quoted(k) + " = " + toml_value(v) + "\n" for k, v in data.items())
    if not equivalent(data, parser.loads(text)):
        raise PolicyError("cannot preserve NTM configuration values")
    return text.encode("utf-8")

def native_command(style, permissions):
    provider, prefix, executable, suffix, placement = STYLES[style]
    flag = PERMISSIONS.get(provider, "--dangerously-skip-permissions" if provider == "agy" else "") if permissions else ""
    permission = " " + flag if flag and placement else ""
    if style == "agy" and permissions:
        return executable + ' --model {{shellQuote .Model}} --dangerously-skip-permissions{{if .SystemPromptFile}} --prompt-interactive "$(/bin/cat {{shellQuote .SystemPromptFile}})"{{end}}'
    return prefix + executable + (permission if placement == "before" else "") + suffix + (permission if placement == "after" else "")

def shell_literal(value):
    return "{{shellQuote " + quoted(value) + "}}"

def validate_binding(binding):
    expected = {"schema", "home", "user", "state", "runtime", "bin_dir", "legacy", "provider", "binary", "python", "helper", "style", "vibe"}
    if isinstance(binding, dict) and "checkpoint_search" in binding:
        expected.add("checkpoint_search")
        search = binding["checkpoint_search"]
        if not isinstance(search, dict) or set(search) != {"ACFS_HOME", "ACFS_SYSTEM_STATE_FILE"}:
            raise PolicyError("invalid checkpoint search roots")
        for path in search.values():
            absolute(path, "checkpoint search root")
    strict = isinstance(binding, dict) and binding.get("style") == "agy-swarm"
    if strict:
        expected.add("swarm")
    if not isinstance(binding, dict) or set(binding) != expected or type(binding["schema"]) is not int or binding["schema"] != 1:
        raise PolicyError("invalid managed command binding")
    if type(binding["legacy"]) is not bool or type(binding["vibe"]) is not bool:
        raise PolicyError("invalid managed command policy")
    if binding["style"] not in STYLES or binding["provider"] != STYLES[binding["style"]][0]:
        raise PolicyError("invalid managed provider")
    if not isinstance(binding["user"], str) or not re.fullmatch(r"[a-z_][a-z0-9_-]*[$]?", binding["user"]):
        raise PolicyError("invalid target user")
    for key in ("home", "state", "runtime", "bin_dir", "python", "helper"):
        absolute(binding[key], key)
    if binding["binary"]:
        absolute(binding["binary"], "provider executable")
    elif not isinstance(binding["binary"], str):
        raise PolicyError("invalid provider executable")
    if strict:
        swarm = binding["swarm"]
        fields = {"model", "helper_sha256", "guard_sha256", "wrapper_sha256", "native", "native_sha256"}
        if not isinstance(swarm, dict) or set(swarm) != fields:
            raise PolicyError("invalid guarded swarm binding")
        model = swarm["model"]
        if not isinstance(model, str) or not model or len(model) > 512 or any(ord(c) < 32 or ord(c) == 127 for c in model):
            raise PolicyError("invalid guarded swarm model")
        for key in ("helper_sha256", "guard_sha256", "wrapper_sha256", "native_sha256"):
            if not isinstance(swarm[key], str) or not re.fullmatch(r"[0-9a-f]{64}", swarm[key]):
                raise PolicyError("invalid guarded swarm content identity")
        if Path(absolute(swarm["native"], "native Antigravity executable")).name != "agy-real":
            raise PolicyError("guarded swarm requires the reviewed agy-real executable")

def managed_command(binding):
    validate_binding(binding)
    encoded = json.dumps(binding, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    marker = base64.urlsafe_b64encode(encoded.encode()).decode()
    provider, prefix, _, suffix, _ = STYLES[binding["style"]]
    command = (MARKER + marker + " */}}" + prefix + shell_literal(binding["python"]) +
               " -I " + shell_literal(binding["helper"]) + " launch --binding " +
               shell_literal(encoded) + " --" + suffix)
    if provider == "claude":
        command += CLAUDE_HOOKS
    return command

def matches_shipped_command(command, shipped, provider):
    # Match the complete prior Codex command so maintenance can update it
    # without taking ownership of operator-edited templates.
    return command == shipped or (
        provider == "codex" and CODEX_ARGS in shipped
        and any(command == shipped.replace(CODEX_ARGS, earlier, 1)
                for earlier in (XHIGH_CODEX_ARGS, LEGACY_CODEX_ARGS))
    )

def existing_managed(command):
    if not command.startswith(MARKER):
        return None
    close = command.find(" */}}", len(MARKER))
    if close < 0:
        return None
    encoded = command[len(MARKER):close]
    if not re.fullmatch(r"[A-Za-z0-9_=-]+", encoded):
        return None
    try:
        binding = json.loads(base64.urlsafe_b64decode(encoded))
        if not matches_shipped_command(command, managed_command(binding), binding["provider"]):
            return None
        return binding
    except (ValueError, TypeError, KeyError, UnicodeError, PolicyError):
        return None

def recognized(command, key):
    managed = existing_managed(command)
    if managed:
        actual = STYLES[managed["style"]][0]
        if actual == key or key == "gemini" and managed["style"] == "gemini-acfs":
            return managed["style"], managed["vibe"]
        return None
    for style, (provider, _, _, _, _) in STYLES.items():
        if style == "agy-swarm":
            continue
        if provider != key and not (key == "gemini" and style == "gemini-acfs"):
            continue
        for permissions in (False, True):
            # agy-locked follows the checkpoint itself. Converting a native
            # command with approval bypass deliberately removed would restore
            # bypass in Vibe, so keep that explicit override as custom.
            if style == "agy" and not permissions:
                continue
            if matches_shipped_command(command, native_command(style, permissions), provider):
                return style, permissions
    return None

def config_path(args):
    explicit = os.environ.get("NTM_CONFIG")
    if explicit:
        path = explicit
        if path == "~" or path.startswith("~/"):
            path = args.target_home + path[1:]
    else:
        base = os.environ.get("XDG_CONFIG_HOME") or str(Path(args.target_home) / ".config")
        path = str(Path(base) / "ntm/config.toml")
    path = os.path.abspath(os.path.join(args.project, path))
    return Path(absolute(path, "NTM config")), bool(explicit)

def selected_pi_is_safe(path, parser, mode):
    found = []
    plugin_dir = path.parent / "agents"
    if not plugin_dir.exists():
        return
    for candidate in sorted(plugin_dir.glob("*.toml")):
        # NTM loads plugins in filename order; don't infer a safe command from
        # only pi.toml when another plugin file declares the same native name.
        target = candidate.resolve(strict=True)
        parsed = parser.loads(read_regular(target)[0].decode("utf-8"))
        agent = parsed.get("agent", {})
        if not isinstance(agent, dict):
            raise PolicyError("invalid NTM plugin: " + str(candidate))
        name = agent.get("name", candidate.stem)
        alias = agent.get("alias", "")
        if not isinstance(name, str) or not isinstance(alias, str):
            raise PolicyError("invalid NTM plugin identity: " + str(candidate))
        if name.strip().lower() == "pi" or alias.strip().lower() == "pi":
            if name != "pi":
                raise PolicyError("a custom plugin shadows Pi; restore its native name before using the guided Pi workspace")
            if mode == "safe" and agent.get("env"):
                raise PolicyError("custom Pi plugin environment is unchanged and cannot be verified for Safe mode; open Pi directly")
            found.append(agent.get("command"))
    if len(found) > 1 or mode == "safe" and found and found[0] not in ("pi", PI_COMMAND):
        raise PolicyError("custom Pi plugin is unchanged; use the shipped Pi command or open Pi directly for Safe mode")

def bounded_validate(ntm, path, project, home):
    environment = os.environ.copy()
    environment["HOME"] = home
    environment["NTM_CONFIG"] = str(path)
    process = subprocess.Popen([ntm, "--config", str(path), "--json", "config", "validate"],
                               cwd=project, env=environment, stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                               start_new_session=True)
    try:
        stdout, stderr = process.communicate(timeout=5)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        try:
            process.communicate(timeout=1)
        except subprocess.TimeoutExpired:
            process.stdout.close()
            process.stderr.close()
        raise PolicyError("NTM config validation timed out; no provider was started")
    try:
        report = json.loads(stdout)
    except (ValueError, UnicodeError) as error:
        raise PolicyError("NTM did not return a valid config-validation result; update NTM or run ntm config validate") from error
    if process.returncode or not isinstance(report, dict) or report.get("success", True) is not True or report.get("valid") is not True:
        # Config diagnostics can contain credentials or command text. Let the
        # native interactive command display them; do not echo them here.
        raise PolicyError("NTM rejected its configuration; run ntm config validate before starting agents")

def build_configuration(args, parser, source, binding, policy):
    data = parser.loads(source.decode("utf-8")) if source is not None else {}
    if not isinstance(data.get("agents", {}), dict):
        raise PolicyError("NTM agents configuration must be a table")
    agents = data.setdefault("agents", {})
    binaries = {}
    for entry in args.binary:
        provider, separator, binary = entry.partition("=")
        if not separator or provider not in MODULES or provider in binaries:
            raise PolicyError("invalid provider executable mapping")
        if binary:
            absolute(binary, "provider executable")
        binaries[provider] = binary
    mode, legacy = policy.mode, policy.checkpoint is None
    binding["legacy"] = legacy
    for provider, key in KEYS.items():
        configured = agents.get(key)
        if configured is None or configured == "":
            style, vibe = provider, provider in PERMISSIONS
        elif isinstance(configured, str):
            previous = existing_managed(configured)
            if previous and not previous["legacy"] and legacy and all(
                    previous[field] == binding[field] for field in ("state", "home", "user")):
                raise PolicyError("the previously configured installation checkpoint is missing; restore it before starting NTM")
            match = recognized(configured, provider)
            if match is None:
                if mode == "safe" and (provider in args.agent or binaries.get(provider)):
                    raise PolicyError("custom agents." + key + " is unchanged and cannot be verified for Safe mode; remove that override to use ACFS defaults, or open the agent directly")
                continue
            style, vibe = match
            if style == "agy-swarm" and args.operation.startswith("swarm-"):
                # A retained snapshot may be explicitly selected as source.
                # Its old guard is evidence, not today's launch authority;
                # swarm_plan will derive a fresh guard after common rewriting.
                style, vibe = "agy", False
        else:
            raise PolicyError("agents." + key + " must be a command string")
        actual_provider = STYLES[style][0]
        if provider in args.agent:
            require_provider(policy, actual_provider)
        current = dict(binding, provider=actual_provider, binary=binaries.get(actual_provider, ""),
                       style=style, vibe=vibe)
        agents[key] = managed_command(current)
    if "pi" in args.agent or mode == "safe" and binaries.get("pi"):
        selected_pi_is_safe(args.config_path, parser, mode)
    return data

def installation_directories(binding):
    """Keep launch PATH and explicit executable lookup in the same order."""
    home = Path(binding["home"])
    directories = [Path(binding["bin_dir"])]
    directories.extend(home / path for path in (
        ".local/bin", ".acfs/bin", ".bun/bin", ".cargo/bin", ".atuin/bin",
        ".opencode/bin", ".grok/bin", "go/bin", "bin"))
    directories.extend(Path(path) for path in (
        "/usr/local/bin", "/usr/local/sbin", "/usr/bin", "/bin",
        "/usr/sbin", "/sbin", "/snap/bin"))
    return list(dict.fromkeys(directories))


def installed_binary(binding, command):
    """Resolve target-account installs without consulting a caller's PATH."""
    for directory in installation_directories(binding):
        candidate = directory / command
        if candidate.is_file() and os.access(candidate, os.X_OK):
            # Keep package-manager symlinks so a later native update does not
            # strand the managed command on a removed versioned executable.
            return str(candidate)
    return ""


def resolve_launch(args):
    """Read one installation snapshot for direct and guided project handoffs.

    This operation neither requires NTM nor changes configuration. An existing
    checkpoint authorizes only its installed tool directories; caller PATH is
    a compatibility fallback only when there is no saved installation at all.
    """
    home = absolute(args.target_home, "target home")
    user = args.target_user
    if not re.fullmatch(r"[a-z_][a-z0-9_-]*[$]?", user):
        raise PolicyError("invalid target user")
    search = checkpoint_search(home)
    state = launch_checkpoint(home, args.state_file, search)
    binding = {"home": home, "user": user, "state": state, "legacy": True}
    policy = installation(binding, require_ntm=False, default_mode="safe")
    binding["bin_dir"] = policy.bin_dir
    runtime = absolute(str(Path(__file__).resolve().parents[2]), "ACFS runtime")
    directories = installation_directories(binding)
    # Anchor relative entries before the wizard changes into the new project.
    # Unmanaged helper commands may still use caller PATH after installed tools.
    directories.extend(Path(part or ".").absolute() for part in args.fallback_path.split(os.pathsep))
    path = os.pathsep.join(dict.fromkeys(str(directory) for directory in directories))
    if any(ord(character) < 32 or ord(character) == 127 for character in path):
        raise PolicyError("launch PATH contains control characters")
    records = ["legacy" if policy.modules is None else "scoped", policy.mode,
               home, user, state, policy.bin_dir, runtime, path]
    commands = dict(MODULES, ntm="stack.ntm", br="stack.beads_rust", bv="stack.beads_viewer")
    for provider, module in commands.items():
        binary = ""
        if policy.modules is None or module in policy.modules:
            command = "agy-locked" if provider == "agy" else provider
            binary = installed_binary(binding, command)
            if not binary and policy.checkpoint is None:
                fallback = shutil.which(command, path=args.fallback_path)
                if fallback:
                    binary = str(Path(fallback).absolute())
            if binary:
                absolute(binary, "installed executable")
        records.append(provider + "\t" + binary)
    records.extend("module\t" + module for module in sorted(policy.modules or ()))
    if (launch_checkpoint(home, args.state_file, search) != state
            or not unchanged_file(policy.checkpoint, read_regular(state, missing=policy.checkpoint is None))):
        raise PolicyError("installation checkpoint changed during launch resolution; retry")
    print("\n".join(records))

def audit_configuration(args, parser, source, binding, mode):
    """Inspect the commands NTM would use now, without reconciling them.

    A runnable NTM binary says nothing about its approval flags. Recognized
    explicit safe commands remain valid; arbitrary commands are left intact
    and reported as unverified. Never include their text in the health report.
    """
    report = {"schema": "acfs.ntm-policy-audit.v1", "mode": mode,
              "checked_providers": [], "unsafe_providers": [], "unverified_providers": [],
              "status": "skip"}
    if mode != "safe":
        return report
    data = parser.loads(source.decode("utf-8")) if source is not None else {}
    agents = data.get("agents", {})
    if not isinstance(agents, dict):
        raise PolicyError("NTM agents configuration must be a table")
    binaries = dict(entry.split("=", 1) for entry in args.binary)
    for provider, binary in binaries.items():
        if not binary:
            continue
        report["checked_providers"].append(provider)
        if provider == "pi":
            try:
                selected_pi_is_safe(args.config_path, parser, mode)
            except PolicyError:
                report["unverified_providers"].append(provider)
            continue
        command = agents.get(KEYS[provider])
        if command is None or command == "":
            # NTM's native defaults enable bypass for these providers. No
            # guided-launch rewrite runs when the user invokes ntm directly.
            if provider in PERMISSIONS or provider == "agy":
                report["unsafe_providers"].append(provider)
            continue
        if not isinstance(command, str):
            raise PolicyError("agents." + KEYS[provider] + " must be a command string")
        managed = existing_managed(command)
        if managed is not None:
            fields = ("home", "user", "state")
            if (recognized(command, provider) is None
                    or any(managed[key] != binding[key] for key in fields)):
                report["unsafe_providers"].append(provider)
                continue
            if "checkpoint_search" in managed and launch_checkpoint(
                    managed["home"], None, managed["checkpoint_search"]) != binding["state"]:
                report["unsafe_providers"].append(provider)
                continue
            # Legacy ACFS Gemini slots intentionally used agy-locked. Audit
            # that recognized bridge against its actual selected executable.
            bound_binary = binaries.get(managed["provider"], "")
            if (managed["runtime"] != binding["runtime"]
                    or managed["bin_dir"] != binding["bin_dir"]
                    or Path(managed["helper"]).resolve() != Path(__file__).resolve()
                    or Path(managed["python"]).resolve() != Path(sys.executable).resolve()
                    or not bound_binary or not managed["binary"] or not Path(managed["binary"]).is_file()
                    or not os.access(managed["binary"], os.X_OK)
                    or Path(managed["binary"]).resolve() != Path(bound_binary).resolve()):
                report["unverified_providers"].append(provider)
            continue
        match = recognized(command, provider)
        if match is None:
            report["unverified_providers"].append(provider)
            continue
        style, bypass = match
        actual_provider = STYLES[style][0]
        if bypass and (provider in PERMISSIONS or provider == "agy"):
            report["unsafe_providers"].append(provider)
        elif actual_provider != provider or provider == "agy":
            # agy-locked reads its own checkpoint; an unbound command cannot
            # attest to the custom checkpoint selected for this inspection.
            report["unverified_providers"].append(provider)
    for key in ("checked_providers", "unsafe_providers", "unverified_providers"):
        report[key].sort()
    if report["unsafe_providers"]:
        report["status"] = "fail"
    elif report["unverified_providers"]:
        report["status"] = "warn"
    elif report["checked_providers"]:
        report["status"] = "pass"
    return report

def configure(args):
    parser = toml_parser()
    original, explicit = config_path(args)
    args.config_path = original
    # Preserve dotfile-manager symlinks: update the verified regular target,
    # while NTM continues to use the original directory for state and plugins.
    target = Path(os.path.realpath(original))
    current = read_regular(target, missing=not explicit)
    source = current[0] if current else None
    if current and current[1].st_uid != os.geteuid():
        raise PolicyError("NTM config belongs to another account")
    binding = {
        "schema": 1, "home": args.target_home, "user": args.target_user,
        "state": args.state_file, "legacy": True, "provider": "claude",
        "runtime": str(Path(__file__).resolve().parents[2]),
        "bin_dir": str(Path(args.target_home) / ".local/bin"),
        "binary": "", "python": str(Path(sys.executable).absolute()),
        "helper": str(Path(__file__).resolve()), "style": "claude", "vibe": True,
    }
    if args.discover_state:
        search = checkpoint_search(args.target_home)
        if launch_checkpoint(args.target_home, None, search) != args.state_file:
            raise PolicyError("installation checkpoint changed; select the workspace again")
        binding["checkpoint_search"] = search
    validate_binding(binding)
    policy = installation(binding)
    saved = policy.checkpoint
    binding["bin_dir"] = policy.bin_dir
    if args.discover_binaries:
        # Validate the saved scope and account before inspecting executables.
        # This is also used during install/update, before any guided workspace
        # has run. Ordinary `ntm spawn` must use the same saved launch policy.
        if not unchanged_file(saved, read_regular(args.state_file, missing=saved is None)):
            raise PolicyError("installation checkpoint changed; retry NTM policy reconciliation")
        selected = policy.modules
        supplied = {entry.partition("=")[0] for entry in args.binary}
        for provider in MODULES:
            if provider not in supplied:
                command = "agy-locked" if provider == "agy" else provider
                # An independently installed, omitted provider is outside the
                # maintenance scope. Its custom command/plugin stays intact;
                # recognized defaults still receive an unbound scope guard.
                binary = installed_binary(binding, command) if selected is None or MODULES[provider] in selected else ""
                args.binary.append(provider + "=" + binary)
        args.ntm_binary = args.ntm_binary or installed_binary(binding, "ntm")
        if not args.ntm_binary:
            raise PolicyError("NTM requires its installed executable; run acfs doctor")
    if args.operation == "audit":
        report = audit_configuration(args, parser, source, binding, policy.mode)
        if (Path(os.path.realpath(original)) != target
                or not unchanged_file(current, read_regular(target, missing=current is None))
                or not unchanged_file(saved, read_regular(args.state_file, missing=saved is None))):
            raise PolicyError("NTM configuration or installation checkpoint changed during inspection")
        print(json.dumps(report, sort_keys=True))
        return 1 if report["status"] == "fail" else 0
    planned = build_configuration(args, parser, source, binding, policy)
    ntm = absolute(args.ntm_binary, "NTM executable")
    bounded_validate(ntm, original, args.project, args.target_home)
    if not unchanged_file(saved, read_regular(args.state_file, missing=saved is None)):
        raise PolicyError("installation checkpoint changed during NTM validation; retry setup")
    if args.operation == "check":
        return
    if source is not None and equivalent(parser.loads(source.decode("utf-8")), planned):
        print(original)
        return
    target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    lock_fd = os.open(str(target) + ".lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    with os.fdopen(lock_fd, "a+b") as lock:
        info = os.fstat(lock.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid():
            raise PolicyError("unsafe NTM configuration lock")
        deadline = time.monotonic() + 5
        while True:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise PolicyError("NTM configuration is busy; retry after its writer finishes")
                time.sleep(0.01)
        latest = read_regular(target, missing=source is None)
        if Path(os.path.realpath(original)) != target or not unchanged_file(current, latest):
            raise PolicyError("NTM config changed during setup; retry without overwriting the other edit")
        rendered = encode_toml(planned, parser)
        fd, stage = tempfile.mkstemp(prefix=original.name + ".acfs-policy-", suffix=".toml", dir=original.parent)
        with os.fdopen(fd, "wb") as output:
            output.write(rendered)
            output.flush()
            os.fsync(output.fileno())
        # Validate with NTM's own strict reader in the same state/plugin
        # directory before either replacing its config or creating a task.
        bounded_validate(ntm, Path(stage), args.project, args.target_home)
        if original.parent.resolve() != target.parent.resolve():
            # Keep the native validation beside the selected path so plugin
            # and state lookup stay authoritative, then stage the identical
            # bytes beside a symlink target for an atomic same-filesystem move.
            fd, stage = tempfile.mkstemp(prefix=target.name + ".acfs-policy-", suffix=".toml", dir=target.parent)
            with os.fdopen(fd, "wb") as output:
                output.write(rendered)
                output.flush()
                os.fsync(output.fileno())
        if source is not None:
            backup_fd, backup = tempfile.mkstemp(prefix=target.name + ".acfs-before-policy-", dir=target.parent)
            with os.fdopen(backup_fd, "wb") as output:
                output.write(source)
                output.flush()
                os.fsync(output.fileno())
            os.chown(stage, -1, current[1].st_gid)
            os.chmod(stage, stat.S_IMODE(current[1].st_mode))
            print("NTM original configuration retained at " + backup, file=sys.stderr)
        # Native NTM writers use this same resolved-path flock. Recheck other
        # editors as well; files written for diagnosis are deliberately retained.
        latest = read_regular(target, missing=source is None)
        if Path(os.path.realpath(original)) != target or not unchanged_file(current, latest):
            raise PolicyError("NTM config changed before replacement; original edit preserved")
        if not unchanged_file(saved, read_regular(args.state_file, missing=saved is None)):
            raise PolicyError("installation checkpoint changed before replacement; original config preserved")
        os.replace(stage, target)
    print(original)

def file_metadata(info):
    return {key: getattr(info, "st_" + key) for key in
            ("dev", "ino", "mode", "uid", "gid", "size", "mtime_ns")}

def content_identity(path, loaded):
    if loaded is None:
        return None
    return dict(path=str(path), sha256=hashlib.sha256(loaded[0]).hexdigest(),
                **file_metadata(loaded[1]))

def executable_identity(path):
    # Native CLIs can exceed the configuration reader's one-MiB limit. Hash
    # them incrementally and bound the read, without following a replaced link.
    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as stream:
        before = os.fstat(stream.fileno())
        if not stat.S_ISREG(before.st_mode) or not os.access(path, os.X_OK):
            raise PolicyError("provider executable is not a regular executable file")
        if before.st_size > 1024 * LIMIT:
            raise PolicyError("provider executable exceeds the one-GiB review limit")
        digest, prefix, deadline = hashlib.sha256(), b"", time.monotonic() + 5
        while True:
            part = stream.read(LIMIT)
            if not part:
                break
            if not prefix:
                prefix = part[:4096]
            digest.update(part)
            if time.monotonic() > deadline:
                raise PolicyError("provider executable review timed out")
        if file_metadata(before) != file_metadata(os.fstat(stream.fileno())):
            raise PolicyError("provider executable changed during review")
    return dict(path=str(path), sha256=digest.hexdigest(), **file_metadata(before)), prefix

def guarded_model(expected_sha256=None):
    guard = Path(__file__).resolve().with_name("agy_model_guard.sh")
    before = read_regular(guard)
    if expected_sha256 is not None and hashlib.sha256(before[0]).hexdigest() != expected_sha256:
        raise PolicyError("Antigravity model guard changed since review; preview again")
    try:
        result = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-p", "-c",
             'source "$1" || exit; printf "%s\\n" "$AGY_REQUIRED_MODEL"',
             "acfs-swarm-model", str(guard)],
            env={"PATH": "/usr/sbin:/usr/bin:/sbin:/bin"},
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
            stderr=subprocess.PIPE, timeout=5)
    except subprocess.TimeoutExpired as error:
        raise PolicyError("Antigravity model guard timed out") from error
    if not unchanged_file(before, read_regular(guard)):
        raise PolicyError("Antigravity model guard changed during review")
    model = result.stdout.decode("utf-8").removesuffix("\n")
    if result.returncode or not model or len(model) > 512 or any(ord(c) < 32 or ord(c) == 127 for c in model):
        raise PolicyError("Antigravity model guard did not return one required model")
    return model, content_identity(guard, before)

def swarm_encoding(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"),
                      ensure_ascii=True, allow_nan=False).encode("utf-8")

def verify_swarm_directory(path, fd):
    opened = os.fstat(fd)
    current = path.stat(follow_symlinks=False)
    if (not stat.S_ISDIR(opened.st_mode) or opened.st_uid != os.geteuid()
            or opened.st_mode & 0o022):
        raise PolicyError("swarm configuration directory must belong to this account and not be group/other writable")
    if path.resolve() != path or (current.st_dev, current.st_ino) != (opened.st_dev, opened.st_ino):
        raise PolicyError("swarm configuration directory changed during review")

@contextmanager
def swarm_directory(path, create=False):
    if create:
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        verify_swarm_directory(path, fd)
        yield fd
        verify_swarm_directory(path, fd)
    finally:
        os.close(fd)

def checkpoint_search(home):
    return {
        "ACFS_HOME": os.environ.get("ACFS_HOME") or str(Path(home) / ".acfs"),
        "ACFS_SYSTEM_STATE_FILE": os.environ.get("ACFS_SYSTEM_STATE_FILE") or "/var/lib/acfs/state.json",
    }


def launch_checkpoint(home, explicit, search):
    # The guided launcher and guarded swarm must bind the same account policy.
    # Only return a path here; read_regular separately binds the inode and bytes.
    state_lib = Path(__file__).resolve().with_name("state.sh")
    script = 'source "$1" --selection-only >/dev/null && state_get_launch_file "$2" "$3"'
    environment = {"PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "HOME": home, **search}
    try:
        selected = subprocess.run(["/bin/bash", "--noprofile", "--norc", "-p", "-c", script,
                                   "acfs-launch-policy", str(state_lib), home, explicit or ""],
                                  env=environment, stdin=subprocess.DEVNULL,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=5)
    except subprocess.TimeoutExpired as error:
        raise PolicyError("installation checkpoint discovery timed out") from error
    if selected.returncode:
        raise PolicyError("cannot resolve the installation checkpoint for this launch")
    return absolute(os.fsdecode(selected.stdout).removesuffix("\n"), "checkpoint")


def swarm_plan(args):
    providers = sorted(set(args.agent))
    if not providers or any(provider not in ("claude", "codex", "agy") for provider in providers):
        raise PolicyError("swarm policy requires the requested native agents")
    account = pwd.getpwuid(os.geteuid())
    home = absolute(args.target_home or os.environ.get("TARGET_HOME") or
                    os.environ.get("HOME") or account.pw_dir, "target home")
    user = args.target_user or os.environ.get("TARGET_USER") or account.pw_name
    specified_state = args.state_file or os.environ.get("ACFS_STATE_FILE")
    # Explicit paths remain pinned even when the user's default changes.
    # Automatic discovery retains its roots, never the future tmux environment.
    search = checkpoint_search(home)
    state = launch_checkpoint(home, specified_state, search)
    args.target_home = home
    original, explicit = config_path(args)
    target = Path(os.path.realpath(original))
    directory = original.parent.resolve()
    if directory.exists():
        with swarm_directory(directory):
            pass
    linked = original.is_symlink()
    current = read_regular(target, missing=not explicit and not linked)
    if current is not None and current[1].st_uid != os.geteuid():
        raise PolicyError("NTM config belongs to another account")
    source = current[0] if current else None
    parser = toml_parser()
    data = parser.loads(source.decode("utf-8")) if source is not None else {}
    if not isinstance(data.get("agents", {}), dict):
        raise PolicyError("NTM agents configuration must be a table")
    agents = data.setdefault("agents", {})
    for provider in providers:
        configured = agents.get(KEYS[provider])
        if configured not in (None, "") and (not isinstance(configured, str) or recognized(configured, provider) is None):
            raise PolicyError("custom agents." + KEYS[provider] + " is unchanged; restore a recognized native command before a guarded swarm launch")
    selected = installation({"home": home, "user": user, "state": state, "legacy": True})
    checkpoint = selected.checkpoint
    bin_dir = selected.bin_dir
    supplied = {}
    for entry in args.binary:
        provider, separator, binary = entry.partition("=")
        if not separator or provider not in providers or provider in supplied or not binary:
            raise PolicyError("invalid requested-provider executable mapping")
        supplied[provider] = absolute(binary, "provider executable")
    helper = Path(__file__).resolve()
    binding = {
        "schema": 1, "home": home, "user": user, "state": state,
        "legacy": checkpoint is None, "runtime": str(helper.parents[2]),
        "bin_dir": bin_dir, "provider": providers[0], "binary": "",
        "python": str(Path(sys.executable).absolute()), "helper": str(helper),
        "style": providers[0], "vibe": False,
    }
    if not specified_state or checkpoint is None:
        binding["checkpoint_search"] = search
    validate_binding(binding)
    # A mixed request cannot borrow one provider's authorization. Validate all
    # selected providers before inspecting executables or invoking NTM.
    for provider in providers:
        require_provider(selected, provider)
    binaries = {}
    for provider in providers:
        command = "agy-locked" if provider == "agy" else provider
        installed = Path(bin_dir) / command
        binary = supplied.get(provider) or (str(installed)
            if installed.is_file() and os.access(installed, os.X_OK) else shutil.which(command))
        if not binary:
            raise PolicyError(provider + " requires its installed executable; run acfs doctor")
        # Package managers install native CLIs through symlinks. Bind the
        # reviewed regular target instead of repeating PATH lookup in a pane.
        binary = str(Path(absolute(os.path.abspath(binary), "provider executable")).resolve(strict=True))
        binaries[provider], _ = executable_identity(Path(binary))
    configuration_args = argparse.Namespace(**vars(args))
    configuration_args.config_path = original
    configuration_args.binary = [provider + "=" + identity["path"] for provider, identity in binaries.items()]
    data = build_configuration(configuration_args, parser, source, binding, selected)
    agents = data["agents"]
    bindings = {provider: existing_managed(agents[KEYS[provider]]) for provider in providers}
    if any(value is None for value in bindings.values()):
        raise PolicyError("requested swarm commands could not be bound to the installation policy")
    binding = bindings["agy" if "agy" in providers else providers[0]]
    helper_identity = content_identity(helper, read_regular(helper))
    antigravity = {}
    if "agy" in providers:
        binary = binding["binary"]
        wrapper = binaries["agy"]
        wrapper_source = helper.with_name("agy_locked.py")
        wrapper_code = content_identity(wrapper_source, read_regular(wrapper_source))
        if wrapper["sha256"] != wrapper_code["sha256"]:
            raise PolicyError("agy-locked does not match the installed ACFS wrapper; run acfs update")
        native = None
        for candidate in (Path(binary).parent / "agy-real", Path(bin_dir) / "agy-real",
                          Path(home) / ".local/bin/agy-real"):
            if not candidate.is_symlink() and candidate.is_file() and os.access(candidate, os.X_OK):
                identity, prefix = executable_identity(candidate)
                if b"acfs-agy-locked-launcher-v1" not in prefix and b"Launch Antigravity CLI with ACFS pinned defaults" not in prefix:
                    native = identity
                    break
        if native is None:
            raise PolicyError("Antigravity requires a native agy-real executable; run acfs update")
        model, guard = guarded_model()
        binding.update(style="agy-swarm", vibe=False, swarm={
            "model": model, "helper_sha256": helper_identity["sha256"],
            "guard_sha256": guard["sha256"], "wrapper_sha256": wrapper["sha256"],
            "native": native["path"], "native_sha256": native["sha256"],
        })
        if not isinstance(data.get("models", {}), dict):
            raise PolicyError("NTM models configuration must be a table")
        # Keep NTM's pane metadata consistent with the in-pane model guard.
        data.setdefault("models", {})["default_antigravity"] = model
        agents["antigravity"] = managed_command(binding)
        antigravity = {"model": model, "effort": "xhigh", "guard": guard,
                       "wrapper_source": wrapper_code, "wrapper": wrapper, "native": native}
    rendered = encode_toml(data, parser)
    ntm = Path(absolute(args.ntm_binary, "NTM executable")).resolve(strict=True)
    ntm_identity, _ = executable_identity(ntm)
    policy = {
        "project": absolute(args.project, "project"), "binding": binding,
        "providers": providers, "bindings": bindings, "binaries": binaries,
        "mode": selected.mode, **antigravity,
        "source": {"path": str(original), "resolved_path": str(target),
                   "directory": str(directory),
                   "link": dict(target=os.readlink(original), **file_metadata(original.lstat())) if linked else None,
                   "file": content_identity(target, current)},
        "state": content_identity(Path(state), checkpoint),
        "helper": helper_identity,
        "ntm": ntm_identity, "ntm_binary": args.ntm_binary,
        "snapshot_bytes_sha256": hashlib.sha256(rendered).hexdigest(),
    }
    digest = hashlib.sha256(swarm_encoding({"schema": SWARM_SCHEMA, "policy": policy})).hexdigest()
    report = {"schema": SWARM_SCHEMA, "sha256": digest, "policy": policy,
              "config_path": str(directory / (".acfs-swarm-" + digest + ".toml")),
              "preview_config_path": str(original) if current is not None else None}
    # A selection/config edit observed while collecting the evidence must not
    # become a review of old bytes with a new policy or executable identity.
    if Path(os.path.realpath(original)) != target or not unchanged_file(current, read_regular(target, missing=current is None)):
        raise PolicyError("NTM config changed during swarm review")
    if (launch_checkpoint(home, specified_state, search) != state
            or not unchanged_file(checkpoint, read_regular(state, missing=checkpoint is None))):
        raise PolicyError("installation checkpoint changed during swarm review")
    return report, rendered

def verify_swarm_snapshot(report, rendered, directory_fd):
    snapshot = Path(report["config_path"])
    loaded = read_regular(snapshot.name, dir_fd=directory_fd)
    if loaded[0] != rendered or loaded[1].st_uid != os.geteuid() or stat.S_IMODE(loaded[1].st_mode) != 0o600 or loaded[1].st_nlink != 1:
        raise PolicyError("retained swarm configuration changed or is not private; it was not overwritten")

def swarm_policy(args):
    report, rendered = swarm_plan(args)
    if args.operation != "swarm-plan":
        if args.expect_sha256 != report["sha256"]:
            raise PolicyError("Agent launch policy changed since review; preview again")
        snapshot = Path(report["config_path"])
        with swarm_directory(snapshot.parent, create=args.operation == "swarm-materialize") as directory_fd:
            if args.operation == "swarm-materialize":
                try:
                    fd = os.open(snapshot.name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                                 0o600, dir_fd=directory_fd)
                except FileExistsError:
                    pass
                else:
                    with os.fdopen(fd, "wb") as output:
                        os.fchmod(output.fileno(), 0o600)
                        output.write(rendered)
                        output.flush()
                        os.fsync(output.fileno())
                    os.fsync(directory_fd)
                verify_swarm_directory(snapshot.parent, directory_fd)
                verify_swarm_snapshot(report, rendered, directory_fd)
                bounded_validate(args.ntm_binary, snapshot, args.project, report["policy"]["binding"]["home"])
            verify_swarm_snapshot(report, rendered, directory_fd)
            current, _ = swarm_plan(args)
            if current != report:
                raise PolicyError("Agent launch policy changed before spawn; preserve the retained snapshot and preview again")
    print(json.dumps(report, sort_keys=True))

def launch(args):
    binding = json.loads(args.binding)
    validate_binding(binding)
    provider = binding["provider"]
    if "checkpoint_search" in binding:
        current = launch_checkpoint(binding["home"], None, binding["checkpoint_search"])
        if current != binding["state"]:
            raise PolicyError("the active installation checkpoint changed; review the launch again")
    policy = installation(binding)
    require_provider(policy, provider)
    binary = binding["binary"]
    if not binary or not Path(binary).is_file() or not os.access(binary, os.X_OK):
        raise PolicyError(provider + " has no configured executable; run acfs newproj again after installing it")
    argv = args.arguments
    if argv[:1] == ["--"]:
        argv = argv[1:]
    permissions = []
    if binding["vibe"] and policy.mode == "vibe" and provider in PERMISSIONS:
        permissions = [PERMISSIONS[provider]]
    environment = {key: value for key, value in os.environ.items()
                   if key not in PROJECT_ENV and not re.fullmatch(r"GIT_CONFIG_(?:KEY|VALUE)_[0-9]+", key)}
    environment.update(HOME=binding["home"], TARGET_HOME=binding["home"],
                       TARGET_USER=binding["user"], ACFS_STATE_FILE=binding["state"],
                       USER=binding["user"], LOGNAME=binding["user"],
                       ACFS_HOME=binding["runtime"], ACFS_BIN_DIR=binding["bin_dir"])
    if provider == "agy":
        environment["ACFS_BIN_DIR"] = str(Path(binary).parent)
        if binding["style"] == "agy-swarm":
            # Apply the pin inside the pane, after account/checkpoint selection.
            # NTM's client environment is not authoritative for an old tmux server.
            expected = binding["swarm"]
            helper = Path(__file__).resolve()
            for path, digest in ((helper, expected["helper_sha256"]),
                                 (Path(binary), expected["wrapper_sha256"]),
                                 (helper.with_name("agy_locked.py"), expected["wrapper_sha256"])):
                if hashlib.sha256(read_regular(path)[0]).hexdigest() != digest:
                    raise PolicyError("guarded Antigravity launcher changed since review; preview again")
            native, _ = executable_identity(Path(expected["native"]))
            if native["sha256"] != expected["native_sha256"]:
                raise PolicyError("native Antigravity executable changed since review; preview again")
            model, _ = guarded_model(expected["guard_sha256"])
            if model != expected["model"]:
                raise PolicyError("Antigravity required model changed since review; preview again")
            environment["ACFS_BIN_DIR"] = str(Path(expected["native"]).parent)
            environment.update(ACFS_AGY_MODEL=model, ACFS_AGY_EFFORT="xhigh")
    os.execve(binary, [binary, *permissions, *argv], environment)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="operation", required=True)
    commands.add_parser("parser")
    command = commands.add_parser("resolve-launch")
    command.add_argument("--target-home", required=True)
    command.add_argument("--target-user", required=True)
    command.add_argument("--state-file")
    command.add_argument("--fallback-path", default=os.environ.get("PATH", ""))
    for operation in ("check", "configure", "audit"):
        command = commands.add_parser(operation)
        command.add_argument("--project", required=True)
        command.add_argument("--state-file", required=True)
        command.add_argument("--discover-state", action="store_true")
        command.add_argument("--target-home", required=True)
        command.add_argument("--target-user", required=True)
        command.add_argument("--ntm-binary", default="")
        command.add_argument("--discover-binaries", action="store_true", default=operation == "audit",
                             help="bind installed commands in the target account's tool directories")
        command.add_argument("--binary", action="append", default=[])
        command.add_argument("--agent", choices=tuple(MODULES), action="append", default=[])
    for operation in ("swarm-plan", "swarm-materialize", "swarm-verify"):
        command = commands.add_parser(operation)
        command.add_argument("--project", required=True)
        command.add_argument("--ntm-binary", required=True)
        command.add_argument("--state-file")
        command.add_argument("--target-home")
        command.add_argument("--target-user")
        command.add_argument("--binary", action="append", default=[])
        command.add_argument("--agent", choices=("claude", "codex", "agy"), action="append", required=True)
        if operation != "swarm-plan":
            command.add_argument("--expect-sha256", required=True)
    command = commands.add_parser("launch")
    command.add_argument("--binding", required=True)
    command.add_argument("arguments", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    try:
        if args.operation == "parser":
            toml_parser()
        elif args.operation == "resolve-launch":
            resolve_launch(args)
        elif args.operation == "launch":
            launch(args)
        elif args.operation.startswith("swarm-"):
            swarm_policy(args)
        else:
            result = configure(args)
            if result is not None:
                return result
    except (PolicyError, OSError, ValueError, UnicodeError, KeyError) as error:
        print("ACFS NTM policy: " + str(error), file=sys.stderr)
        return 1
    return 0

if __name__ == "__main__":
    raise SystemExit(main())

