#!/usr/bin/env python3
"""Launch Antigravity CLI with ACFS pinned defaults and dcg guard wiring."""

import hashlib
import json
import os
import pathlib
import re
import signal
import shlex
import subprocess
import sys
import tempfile


MODEL = "Gemini Neon (XHigh)"
HOME = pathlib.Path.home()
REAL_AGY = HOME / ".local" / "bin" / "agy-real"
SETTINGS_PATH = HOME / ".gemini" / "antigravity-cli" / "settings.json"
HOOKS_PATH = HOME / ".gemini" / "config" / "hooks.json"
DCG_HOOK = HOME / ".gemini" / "config" / "hooks" / "dcg-antigravity-hook.py"
HOOK_MATCHER = "run_command"
HOOK_TIMEOUT_SECONDS = 6
DCG_TIMEOUT_SECONDS = 4
PRIME_SETTINGS_FLAG = "--acfs-prime-settings"
PRINT_MODEL_CONFIG_FLAG = "--acfs-print-config"
READ_ONLY_VERSION_FLAG = "--version"
LAUNCHER_MARKER = "acfs-agy-locked-launcher-v1"


def is_real_agy_candidate(candidate):
    if candidate.is_symlink() or not candidate.is_file() or not os.access(candidate, os.X_OK):
        return False
    try:
        with candidate.open("rb") as candidate_file:
            prefix = candidate_file.read(4096)
    except OSError:
        return False
    return (
        LAUNCHER_MARKER.encode() not in prefix
        and b"Launch Antigravity CLI with ACFS pinned defaults" not in prefix
    )


def resolve_real_agy():
    bin_dir = os.environ.get("ACFS_BIN_DIR")
    if bin_dir:
        candidate = pathlib.Path(bin_dir) / "agy-real"
        if is_real_agy_candidate(candidate):
            return candidate
    try:
        candidate = pathlib.Path(__file__).resolve().parent / "agy-real"
        if is_real_agy_candidate(candidate):
            return candidate
    except (OSError, RuntimeError):
        pass
    candidate = HOME / ".local" / "bin" / "agy-real"
    if is_real_agy_candidate(candidate):
        return candidate
    return REAL_AGY


PINNED_SETTINGS = {
    "allowNonWorkspaceAccess": True,
    "altScreenMode": "never",
    "artifactReviewPolicy": "always-proceed",
    "colorScheme": "terminal",
    "editor": "auto",
    "effort": "high",
    "enableTelemetry": False,
    "enableTerminalSandbox": False,
    "model": MODEL,
    "notifications": False,
    "runningLightSpeed": "medium",
    "showFeedbackSurvey": False,
    "showTips": False,
    "toolPermission": "always-proceed",
    "useG1Credits": False,
    "verbosity": "high",
}

SAFE_SETTINGS = {
    # New CLI releases can default to auto mode; explicitly retain review.
    "agentMode": "",
    "allowNonWorkspaceAccess": False,
    "artifactReviewPolicy": "asks-for-review",
    "enableTerminalSandbox": True,
    "toolPermission": "request-review",
}

DCG_HOOK_SOURCE = r'''#!/usr/bin/env python3
"""Antigravity PreToolUse adapter for dcg."""

import json
import os
import subprocess
import sys


DCG_TIMEOUT_SECONDS = 4
DCG_DENY_DECISIONS = frozenset({"deny", "block"})
DCG_REVIEW_DECISIONS = frozenset({"ask", "indeterminate"})


def emit(decision, reason=None):
    payload = {"decision": decision}
    if reason:
        payload["reason"] = reason
    print(json.dumps(payload), flush=True)


def extract_command(payload):
    if not isinstance(payload, dict):
        return ""
    tool_call = payload.get("toolCall") or payload.get("tool_call")
    if not isinstance(tool_call, dict):
        return ""
    args = tool_call.get("args") or tool_call.get("arguments") or tool_call.get("input")
    if not isinstance(args, dict):
        return ""
    command = (
        args.get("CommandLine")
        or args.get("commandLine")
        or args.get("command_line")
        or args.get("command")
        or args.get("cmd")
    )
    return command if isinstance(command, str) else ""


def main():
    raw = sys.stdin.read()
    try:
        payload = json.loads(raw) if raw.strip() else {}
    except json.JSONDecodeError:
        emit("force_ask", "DCG could not inspect malformed Antigravity hook input")
        return 0

    command = extract_command(payload)
    if not command:
        emit("force_ask", "DCG could not inspect the proposed command")
        return 0

    # Keep the guard in the same installation as the agent launcher. A custom
    # binary root must not silently invoke a dormant default DCG or fail open
    # because the guard was installed somewhere other than ~/.local/bin.
    default_bin = os.environ.get("ACFS_BIN_DIR") or os.path.expanduser("~/.local/bin")
    dcg_bin = os.environ.get("DCG_BIN", os.path.join(default_bin, "dcg"))
    dcg_env = os.environ.copy()
    # DCG v0.9.2 understands stdin robot mode but predates the --dialect CLI
    # flag. Newer releases accept the equivalent environment setting, while
    # older releases safely ignore it and evaluate all supported dialects.
    dcg_env["DCG_DIALECT"] = "posix"
    try:
        proc = subprocess.run(
            [
                dcg_bin,
                "--robot",
                "--agent",
                "antigravity",
                "test",
                "--stdin",
            ],
            input=command,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=DCG_TIMEOUT_SECONDS,
            check=False,
            env=dcg_env,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        emit("allow", f"dcg unavailable; fail-open: {exc}")
        return 0

    try:
        result = json.loads(proc.stdout) if proc.stdout.strip() else {}
    except json.JSONDecodeError:
        result = {}
    if not isinstance(result, dict):
        result = {}

    decision = result.get("decision")
    reason = (
        result.get("reason")
        or result.get("explanation")
        or proc.stderr.strip()
        or "dcg returned no explanation"
    )
    rule_id = result.get("rule_id")
    if rule_id:
        reason = f"{reason} ({rule_id})"

    if decision in DCG_DENY_DECISIONS:
        emit("deny", f"Blocked by dcg: {reason}")
        return 0

    if decision in DCG_REVIEW_DECISIONS:
        emit("force_ask", f"Review required by dcg: {reason}")
        return 0

    if proc.returncode == 1:
        emit("force_ask", "dcg withheld execution but returned no usable verdict")
        return 0

    if decision in {"allow", "warn", "log"}:
        emit("allow")
        return 0

    # DCG deliberately fails open on infrastructure and output failures. Keep
    # that availability policy here; exit 1 above remains fail-safe because it
    # is DCG's explicit withheld-execution signal.
    if proc.returncode != 0:
        reason = (
            proc.stderr.strip()
            or f"evaluator exited with status {proc.returncode}"
        )
        emit("allow", f"dcg unavailable; fail-open: {reason}")
    else:
        emit("allow", "dcg unavailable; fail-open: invalid evaluator output")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
'''


def fail_config(message):
    print(f"agy-locked: {message}", file=sys.stderr)
    raise SystemExit(2)


def installation_mode(*, priming=False):
    # Only installer/update priming accepts the explicitly transported mode.
    # Normal launches must observe a later saved change even in an old pane
    # whose environment still contains MODE=vibe.
    if priming and "MODE" in os.environ:
        mode = os.environ["MODE"]
        if mode not in ("safe", "vibe"):
            fail_config("invalid installation mode for settings priming")
        return mode

    # Use the same checkpoint, identity and module catalogue rules as the
    # other launchers. A readable mode alone does not authorize a provider.
    # The clean child cannot inherit stale selection or shell startup hooks.
    acfs_home = os.environ.get("ACFS_HOME") or str(HOME / ".acfs")
    environment = {
        "HOME": str(HOME),
        "PATH": "/usr/sbin:/usr/bin:/sbin:/bin",
        "ACFS_HOME": acfs_home,
        "ACFS_SYSTEM_STATE_FILE": os.environ.get("ACFS_SYSTEM_STATE_FILE") or "/var/lib/acfs/state.json",
    }
    script = r'''
        [[ "$2" == /* && "$2" != / && "$2" != *[[:cntrl:]]* ]] || exit 1
        source "$1" --selection-only >/dev/null || exit 1
        state_file="$(state_get_launch_file "$2" "$3")" || exit 1
        default_state="$2/.acfs/state.json"
        if [[ "$state_file" == "$default_state" && ! -e "$state_file" && ! -L "$state_file" ]]; then
            printf 'vibe\n'
            exit 0
        fi
        current_user="$(/usr/bin/id -un)" || exit 1
        if [[ "$state_file" == "$default_state" ]]; then
            state_load_module_selection "$state_file" "$2" "$current_user" allow-legacy-identity || exit 1
        else
            state_load_module_selection "$state_file" "$2" "$current_user" || exit 1
        fi
        state_validate_module_selection_catalog_file "$4" || exit 1
        state_module_is_selected agents.antigravity || {
            selection_rc=$?
            [[ "$selection_rc" != 1 ]] || exit 3
            exit 1
        }
        case "$ACFS_STATE_INSTALL_MODE" in safe|vibe) ;; *) exit 1 ;; esac
        printf '%s\n' "$ACFS_STATE_INSTALL_MODE"
    '''
    try:
        policy = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-p", "-c", script,
             "acfs-agy-policy", str(pathlib.Path(acfs_home) / "scripts/lib/state.sh"),
             str(HOME), os.environ.get("ACFS_STATE_FILE") or "",
             str(pathlib.Path(acfs_home) / "scripts/generated/manifest_index.sh")],
            env=environment, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, text=True, timeout=5, check=False,
        )
    except (OSError, ValueError, subprocess.TimeoutExpired):
        fail_config("cannot validate the saved installation policy; refusing Antigravity configuration or launch")
    if policy.returncode == 3:
        fail_config("agents.antigravity is outside the saved module selection; refusing Antigravity configuration or launch")
    if policy.returncode or policy.stdout not in ("safe\n", "vibe\n"):
        fail_config("cannot validate the saved installation policy; refusing Antigravity configuration or launch; restore a valid checkpoint and ACFS runtime")
    return policy.stdout.rstrip("\n")


def read_json(path, description):
    try:
        text = path.read_text(encoding="utf-8")
    except FileNotFoundError:
        return {}
    except UnicodeDecodeError as exc:
        fail_config(f"{description} is not valid UTF-8: {path}: {exc}")
    except OSError as exc:
        fail_config(f"cannot read {description}: {path}: {exc}")
    if not text.strip():
        return {}
    try:
        value = json.loads(text)
    except json.JSONDecodeError as exc:
        fail_config(f"invalid {description}: {path}: {exc}")
    if not isinstance(value, dict):
        fail_config(f"{description} must contain a JSON object: {path}")
    return value


def model_config_path():
    config_home = pathlib.Path(os.environ.get("XDG_CONFIG_HOME") or str(HOME / ".config"))
    if not config_home.is_absolute():
        fail_config("XDG_CONFIG_HOME must be an absolute path")
    return config_home / "acfs" / "agy.json"


def model_config_value(value, name):
    # Values remain data: they are passed as separate argv elements or JSON
    # strings, never through a shell. Reject flags, controls and accidental
    # whitespace before touching settings so a typo cannot silently select a
    # different paid model or make every later launch fail.
    if (
        not isinstance(value, str)
        or not value
        or len(value) > 256
        or value != value.strip()
        or not value.isprintable()
        or value.startswith("-")
    ):
        fail_config(f"{name} must be a nonempty model/effort name without controls, surrounding whitespace or a leading dash")
    return value


def apply_model_overrides(resolved, overrides):
    """Apply one precedence layer, keeping Neon's model tier and effort equal.

    Neon rejects --effort, so changing just the settings effort would leave
    the explicitly selected model on the wrong tier. Both its display name
    and command-line ID carry that tier. Other models keep their own names
    and use the persisted effort setting.

    agy 1.6.4 lists Neon as "Gemini Neon (XHigh)" and its print mode refuses
    the older "Gemini 4 Neon (XHigh)", so a display name in either form is
    passed on in the listed form. The preference file itself is not changed.
    """
    resolved.update(overrides)
    display = re.fullmatch(r"Gemini (?:[0-9]+(?:\.[0-9]+)* )?Neon \((Low|Medium|High|XHigh)\)",
                           resolved["model"], re.IGNORECASE)
    model_id = re.fullmatch(r"(gemini-[0-9]+(?:\.[0-9]+)*-neon)-(low|medium|high|xhigh)",
                            resolved["model"], re.IGNORECASE)
    tiers = {"low": "Low", "medium": "Medium", "high": "High", "xhigh": "XHigh"}
    if display:
        effort = display.group(1).lower()
    elif model_id:
        effort = model_id.group(2).lower()
    else:
        return
    if "effort" in overrides:
        effort = resolved["effort"].lower()
        if effort not in tiers:
            fail_config("Neon effort must be low, medium, high or xhigh")
    elif model_id:
        resolved["effort"] = effort
        return
    resolved["effort"] = effort
    resolved["model"] = (f"Gemini Neon ({tiers[effort]})" if display
                         else f"{model_id.group(1)}-{effort}")


def resolve_model_config(argv=()):
    path = model_config_path()
    try:
        # A dotfiles-managed link is fine, but a dangling link or a FIFO is
        # an error, not an absent optional preference file.
        if path.is_symlink():
            path.resolve(strict=True)
        if path.exists() and not path.is_file():
            fail_config(f"model configuration must be a regular file: {path}")
    except (OSError, RuntimeError) as exc:
        fail_config(f"cannot resolve model configuration {path}: {exc}")
    config = read_json(path, "ACFS Antigravity model configuration")
    if set(config) - {"model", "effort", "allowCallerModel"}:
        fail_config(f"unknown setting in {path}; expected model, effort or allowCallerModel")
    allow_caller = config.get("allowCallerModel", False)
    if not isinstance(allow_caller, bool):
        fail_config(f"allowCallerModel must be a JSON boolean: {path}")

    resolved = {"model": MODEL, "effort": PINNED_SETTINGS["effort"]}
    preferences = {name: model_config_value(config[name], name)
                   for name in ("model", "effort") if name in config}
    if preferences:
        apply_model_overrides(resolved, preferences)
    if allow_caller:
        overrides = {}
        filtered_args(argv, model_overrides=overrides)
        if overrides:
            apply_model_overrides(resolved, overrides)
    # Explicit environment is authoritative even over opted-in caller flags.
    # This lets intentional model-guarded automation keep its own exact pin.
    environment = {name: model_config_value(os.environ[f"ACFS_AGY_{name.upper()}"],
                                            f"ACFS_AGY_{name.upper()}")
                   for name in ("model", "effort")
                   if f"ACFS_AGY_{name.upper()}" in os.environ}
    if environment:
        apply_model_overrides(resolved, environment)
    return {**resolved, "allowCallerModel": allow_caller}


def write_text_if_changed(path, value, mode=None):
    # Atomic replacement must target the file behind a dotfiles-managed
    # symlink. Replacing the link itself would detach the live config from its
    # source of truth; a broken/looping link is ambiguous and must fail closed.
    try:
        if path.is_symlink():
            path = path.resolve(strict=True)
    except (OSError, RuntimeError) as exc:
        fail_config(f"cannot resolve config symlink {path}: {exc}")

    try:
        path.parent.mkdir(parents=True, exist_ok=True)
    except OSError as exc:
        fail_config(f"cannot create config directory {path.parent}: {exc}")
    try:
        current = path.read_text(encoding="utf-8")
    except FileNotFoundError:
        current = None
    except UnicodeDecodeError:
        current = None
    except OSError as exc:
        fail_config(f"cannot read existing config file {path}: {exc}")
    if current != value:
        # Write-then-rename so a launcher killed mid-write (tmux pane closed
        # while the finally-block re-pins the model) can never leave a
        # truncated settings.json that fails every later agy/gmi start.
        tmp_path = None
        try:
            # NamedTemporaryFile uses exclusive creation, so a stale or
            # attacker-planted path cannot redirect this write through a
            # symlink. Keep it beside the destination for an atomic replace.
            with tempfile.NamedTemporaryFile(
                mode="w",
                encoding="utf-8",
                dir=path.parent,
                prefix=f".{path.name}.tmp-",
                delete=False,
            ) as tmp_file:
                tmp_path = pathlib.Path(tmp_file.name)
                tmp_file.write(value)
                tmp_file.flush()
                os.fsync(tmp_file.fileno())
                if mode is not None:
                    os.fchmod(tmp_file.fileno(), mode)
            os.replace(tmp_path, path)
        except OSError as exc:
            if tmp_path is not None:
                try:
                    tmp_path.unlink()
                except OSError:
                    pass
            fail_config(f"cannot write config file {path}: {exc}")
    if mode is not None:
        try:
            path.chmod(mode)
        except OSError as exc:
            fail_config(f"cannot set permissions on {path}: {exc}")


def write_json_if_changed(path, value):
    rendered = json.dumps(value, indent=2, sort_keys=False) + "\n"
    write_text_if_changed(path, rendered)


def effective_settings(mode, model_config):
    """Return the managed settings shared by the writer and read-only audits."""
    settings = dict(PINNED_SETTINGS)
    settings.update({name: model_config[name] for name in ("model", "effort")})
    if mode == "safe":
        settings.update(SAFE_SETTINGS)
    return settings


def ensure_settings(mode=None, model_config=None):
    if mode is None:
        mode = installation_mode()
    if model_config is None:
        model_config = resolve_model_config()
    settings = read_json(SETTINGS_PATH, "Antigravity settings")
    settings.update(effective_settings(mode, model_config))
    write_json_if_changed(SETTINGS_PATH, settings)


def ensure_hook_script():
    write_text_if_changed(DCG_HOOK, DCG_HOOK_SOURCE, 0o755)


def is_assignment(token):
    name, sep, _value = token.partition("=")
    return bool(sep and name and name.replace("_", "A").isalnum() and not name[0].isdigit())


def command_parts(tokens):
    index = 0
    while index < len(tokens) and is_assignment(tokens[index]):
        index += 1
    if index >= len(tokens):
        return "", []
    return tokens[index], tokens[index + 1 :]


def env_invokes_dcg(tokens, depth):
    index = 0
    while index < len(tokens):
        arg = tokens[index]
        if arg in {"--"}:
            index += 1
            break
        if is_assignment(arg):
            index += 1
            continue
        if arg in {"-i", "-0", "--ignore-environment", "--null"}:
            index += 1
            continue
        if arg in {"-u", "--unset", "-C", "--chdir"}:
            index += 2
            continue
        if arg in {"-S", "--split-string"}:
            if index + 1 >= len(tokens):
                return False
            try:
                split_tokens = shlex.split(tokens[index + 1])
            except ValueError:
                return False
            return tokens_invoke_dcg(split_tokens, depth)
        if arg.startswith("-u") and len(arg) > 2:
            index += 1
            continue
        if arg.startswith("--split-string="):
            try:
                split_tokens = shlex.split(arg.partition("=")[2])
            except ValueError:
                return False
            return tokens_invoke_dcg(split_tokens, depth)
        if arg.startswith("--unset=") or arg.startswith("--chdir="):
            index += 1
            continue
        if arg.startswith("-"):
            return False
        break
    return tokens_invoke_dcg(tokens[index:], depth) if index < len(tokens) else False


def shell_invokes_dcg(tokens, depth):
    index = 0
    while index < len(tokens):
        arg = tokens[index]
        if arg.startswith("-") and "c" in arg[1:]:
            if index + 1 >= len(tokens):
                return False
            try:
                script_args = shlex.split(tokens[index + 1])
            except ValueError:
                return False
            if script_args and script_args[0] == "exec":
                script_args = script_args[1:]
            return tokens_invoke_dcg(script_args, depth)
        index += 1
    return False


def tokens_invoke_dcg(tokens, depth=0):
    if depth > 4:
        return False

    executable_token, remaining = command_parts(tokens)
    if not executable_token:
        return False

    executable = pathlib.Path(os.path.expanduser(executable_token)).name
    if executable in {"dcg", "dcg-antigravity-hook.py"}:
        return True
    if executable == "env":
        return env_invokes_dcg(remaining, depth + 1)
    if executable in {"bash", "dash", "sh", "zsh"}:
        return shell_invokes_dcg(remaining, depth + 1)
    if executable.startswith("python"):
        return any(
            pathlib.Path(os.path.expanduser(arg)).name == "dcg-antigravity-hook.py"
            for arg in remaining
        )
    return False


def is_dcg_hook(hook):
    if not isinstance(hook, dict):
        return False
    command = hook.get("command")
    if not isinstance(command, str):
        return False
    try:
        tokens = shlex.split(command)
    except ValueError:
        return False
    return bool(tokens and tokens_invoke_dcg(tokens))


def without_dcg_pre_tool_hooks(group):
    if not isinstance(group, dict):
        return group

    pre_tool = group.get("PreToolUse")
    if not isinstance(pre_tool, list):
        return group

    kept_entries = []
    changed = False
    for entry in pre_tool:
        if not isinstance(entry, dict):
            kept_entries.append(entry)
            continue
        hooks_value = entry.get("hooks")
        if not isinstance(hooks_value, list):
            kept_entries.append(entry)
            continue

        non_dcg_hooks = [hook for hook in hooks_value if not is_dcg_hook(hook)]
        if len(non_dcg_hooks) == len(hooks_value):
            kept_entries.append(entry)
            continue

        changed = True
        if non_dcg_hooks:
            kept_entries.append({**entry, "hooks": non_dcg_hooks})

    if not changed:
        return group
    return {**group, "PreToolUse": kept_entries}


def ensure_dcg_hook():
    ensure_hook_script()
    hooks = read_json(HOOKS_PATH, "Antigravity hooks")

    # Native DCG releases and older ACFS versions used different group names
    # and matcher expressions. Remove only recognized DCG handlers from every
    # group, without interpreting peer regexes or collapsing their entries.
    for group_name, existing_group in list(hooks.items()):
        hooks[group_name] = without_dcg_pre_tool_hooks(existing_group)

    group = hooks.get("dcg")
    if not isinstance(group, dict):
        group = {}

    pre_tool = group.get("PreToolUse")
    if not isinstance(pre_tool, list):
        pre_tool = []

    acfs_dcg_entry = {
        "matcher": HOOK_MATCHER,
        "hooks": [
            {
                "type": "command",
                "command": str(DCG_HOOK),
                "timeout": HOOK_TIMEOUT_SECONDS,
            }
        ],
    }
    group["enabled"] = True
    group["PreToolUse"] = [
        acfs_dcg_entry,
        *pre_tool,
    ]
    hooks["dcg"] = group
    write_json_if_changed(HOOKS_PATH, hooks)


def filtered_args(argv, *, model_overrides=None, safe_mode=False):
    # Model/effort flags are consumed here. With explicit operator permission
    # they update the resolved launch configuration; otherwise the existing
    # pin wins. Effort goes through settings.json, because Neon carries its
    # tier in the model name and rejects a separate --effort CLI argument.
    value_flags = {"--model": "model", "-model": "model", "-m": "model",
                   "--effort": "effort", "-effort": "effort"}
    pinned_bool_flags = {
        "--dangerously-skip-permissions",
        "-dangerously-skip-permissions",
        "--sandbox",
        "-sandbox",
    }

    def validate_execution_mode(value):
        # --sandbox does not stop auto/accept-edits from bypassing review.
        # A safe installation may only retain default or planning behavior.
        if safe_mode and value not in {"", "plan"}:
            fail_config("safe installations permit only --mode= (default) or --mode=plan")

    result = []
    pending_model = None
    preserve_next = None
    passthrough = False
    for arg in argv:
        if passthrough:
            result.append(arg)
            continue
        if preserve_next:
            if preserve_next == "mode":
                validate_execution_mode(arg)
            result.append(arg)
            preserve_next = None
            continue
        if pending_model is not None:
            if model_overrides is not None:
                model_overrides[pending_model] = model_config_value(arg, pending_model)
            pending_model = None
            continue
        if arg == "--":
            passthrough = True
            result.append(arg)
            continue
        if arg in value_flags:
            pending_model = value_flags[arg]
            continue
        flag, has_value, value = arg.partition("=")
        if has_value and flag in value_flags:
            if model_overrides is not None:
                name = value_flags[flag]
                model_overrides[name] = model_config_value(value, name)
            continue
        if arg in pinned_bool_flags:
            continue
        if any(arg.startswith(f"{flag}=") for flag in pinned_bool_flags):
            continue
        if has_value and flag in {"--mode", "-mode"}:
            validate_execution_mode(value)
        result.append(arg)
        if arg.startswith("-") and not has_value and arg.lstrip("-") in AGY_VALUE_FLAGS:
            preserve_next = arg.lstrip("-")
    if pending_model is not None and model_overrides is not None:
        fail_config(f"caller {pending_model} flag requires a value")
    if safe_mode and preserve_next == "mode":
        fail_config("--mode requires a value in a safe installation")
    return result


# Antigravity CLI subcommands (`agy --help`, 1.1.27). A bare word that names one
# of these -- or is shaped like one -- is never rewritten into a prompt.
AGY_SUBCOMMANDS = frozenset(
    {
        "agent",
        "agents",
        "changelog",
        "help",
        "install",
        "mcp",
        "mic-serve",
        "models",
        "plugin",
        "plugins",
        "remote-control",
        "update",
    }
)
# Flags that consume the next argv element (Go flag style: `-x v`, `--x v`;
# `--x=v` is self-contained). Model flags are already stripped by
# filtered_args, but they are listed so the scan is correct on raw argv too.
AGY_VALUE_FLAGS = frozenset(
    {
        "add-dir",
        "agent",
        "conversation",
        "effort",
        "input-format",
        "json-schema",
        "log-file",
        "m",
        "mode",
        "model",
        "output-format",
        "p",
        "print",
        "print-timeout",
        "project",
        "prompt",
        "i",
        "prompt-interactive",
    }
)
# Flags that already supply the prompt (or select stdin as its source).
AGY_PROMPT_FLAGS = frozenset({"p", "print", "prompt", "i", "prompt-interactive", "input-format"})
SUBCOMMAND_SHAPE = re.compile(r"[a-z][a-z0-9-]*")


def promote_positional_prompt(argv):
    """Forward a bare positional prompt as `--print <prompt>`.

    The Antigravity CLI reads a prompt only from -p/--print, -i, or stdin and
    rejects a positional argument, while `cc "<prompt>"` and `cod "<prompt>"`
    accept one -- so the onboarding block `agy "Hello! ..."` failed on exactly
    the agent it was meant to confirm (#390). Rewrite only when the first
    positional is unmistakably a prompt: not a known subcommand and not shaped
    like one (a bare lowercase word such as a future `agy doctor` is left for
    agy to judge). Nothing is rewritten when a prompt flag, an input-format
    flag, or `--` is already present.
    """
    index = 0
    while index < len(argv):
        arg = argv[index]
        if arg == "--":
            return list(argv)
        if arg.startswith("-") and arg != "-":
            name, has_value, _value = arg.lstrip("-").partition("=")
            if name in AGY_PROMPT_FLAGS:
                return list(argv)
            if name in AGY_VALUE_FLAGS and not has_value:
                index += 2
                continue
            index += 1
            continue
        if arg == "-" or arg in AGY_SUBCOMMANDS or SUBCOMMAND_SHAPE.fullmatch(arg):
            return list(argv)
        return [*argv[:index], "--print", *argv[index:]]
    return list(argv)


def run_real_agy(args):
    with subprocess.Popen(args) as proc:
        previous_handlers = {}
        for sig in (signal.SIGINT, signal.SIGQUIT):
            previous_handlers[sig] = signal.getsignal(sig)
            signal.signal(sig, signal.SIG_IGN)
        try:
            status = proc.wait()
        finally:
            for sig, handler in previous_handlers.items():
                signal.signal(sig, handler)
    return 128 - status if status < 0 else status


def main():
    if sys.argv[1:] == [PRINT_MODEL_CONFIG_FLAG]:
        model_config = resolve_model_config()
        print(json.dumps({
            **model_config,
            "dcgHook": {
                "matcher": HOOK_MATCHER,
                "timeout": HOOK_TIMEOUT_SECONDS,
                "adapterSha256": hashlib.sha256(DCG_HOOK_SOURCE.encode("utf-8")).hexdigest(),
            },
            "settingsByMode": {mode: effective_settings(mode, model_config)
                               for mode in ("safe", "vibe")},
        }, sort_keys=True))
        return 0

    if sys.argv[1:] == [PRIME_SETTINGS_FLAG]:
        ensure_settings(installation_mode(priming=True), resolve_model_config())
        ensure_dcg_hook()
        return 0

    real_agy = resolve_real_agy()
    if not is_real_agy_candidate(real_agy):
        print(f"agy-locked: real agy binary is missing or unsafe: {real_agy}", file=sys.stderr)
        return 127

    # Diagnostics must not repair the settings or hooks they are inspecting.
    # Keep this exact-argument path independent of state and model preferences.
    if sys.argv[1:] == [READ_ONLY_VERSION_FLAG]:
        return run_real_agy([str(real_agy), READ_ONLY_VERSION_FLAG])

    mode = installation_mode()
    # Validate execution flags before settings or hooks can be rewritten.
    # Use the same value-aware parser as opted-in model selection so prompt
    # text, other flag values, and arguments after -- remain literal.
    caller_args = filtered_args(sys.argv[1:], safe_mode=mode == "safe")
    model_config = resolve_model_config(sys.argv[1:])
    ensure_settings(mode, model_config)
    ensure_dcg_hook()

    permission_args = ["--sandbox"] if mode == "safe" else ["--dangerously-skip-permissions"]
    args = [
        str(real_agy),
        "--model",
        model_config["model"],
        *permission_args,
        *promote_positional_prompt(caller_args),
    ]
    try:
        return run_real_agy(args)
    finally:
        # A running provider may outlive a selection change. Recheck before
        # any repair, retaining its exit status if ACFS no longer manages it.
        try:
            current_mode = installation_mode()
        except SystemExit as exc:
            if exc.code != 2:
                raise
        else:
            ensure_settings(current_mode)
            ensure_dcg_hook()


if __name__ == "__main__":
    raise SystemExit(main())
