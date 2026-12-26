#!/usr/bin/env bash
# test_agy_install.sh — unit/contract tests for the agy (Antigravity CLI) install
# integration (bead bd-47kjh.5.4). Asserts the installer step exists + is
# checksum-gated, the manifest is drift-free, and config/docs reference agy.
#
# Run: bash tests/unit/test_agy_install.sh
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$REPO_ROOT" || exit

PASS=0 FAIL=0
ok()   { printf '  ✓ PASS: %s\n' "$1"; PASS=$((PASS+1)); }
no()   { printf '  ✗ FAIL: %s\n' "$1"; FAIL=$((FAIL+1)); }
check(){ if eval "$2"; then ok "$1"; else no "$1"; fi; }

resolver_refuses_launcher_copy() {
  python3 - <<'PY'
import os
import pathlib
import sys
import tempfile

sys.path.insert(0, "scripts/lib")
import agy_locked

with tempfile.TemporaryDirectory() as temp_dir:
    root = pathlib.Path(temp_dir)
    bin_dir = root / "bin"
    bin_dir.mkdir()
    launcher_copy = bin_dir / "agy-real"
    launcher_copy.write_text(
        "#!/usr/bin/env python3\n"
        "LAUNCHER_MARKER = 'acfs-agy-locked-launcher-v1'\n",
        encoding="utf-8",
    )
    launcher_copy.chmod(0o755)

    os.environ["ACFS_BIN_DIR"] = str(bin_dir)
    agy_locked.HOME = root
    agy_locked.REAL_AGY = root / ".local" / "bin" / "agy-real"
    agy_locked.__file__ = str(root / "agy")

    assert not agy_locked.is_real_agy_candidate(launcher_copy)
    assert agy_locked.resolve_real_agy() == agy_locked.REAL_AGY
PY
}

dcg_adapter_contract() {
  python3 - <<'PY'
import contextlib
import io
import json
import os
import subprocess
import sys
import types

sys.path.insert(0, "scripts/lib")
import agy_locked

namespace = {"__name__": "acfs_dcg_hook_contract"}
exec(compile(agy_locked.DCG_HOOK_SOURCE, "<dcg-hook-contract>", "exec"), namespace)

real_run = namespace["subprocess"].run
real_stdin = sys.stdin
old_dcg_bin = os.environ.get("DCG_BIN")
old_marker = os.environ.get("ACFS_DCG_TEST_MARKER")
os.environ["DCG_BIN"] = "/contract/dcg"
os.environ["ACFS_DCG_TEST_MARKER"] = "preserved"


def invoke(raw, stdout="{}", returncode=0, stderr="", raises=None):
    calls = []

    def fake_run(argv, **kwargs):
        calls.append((list(argv), dict(kwargs)))
        if raises is not None:
            raise raises
        return types.SimpleNamespace(
            stdout=stdout,
            stderr=stderr,
            returncode=returncode,
        )

    namespace["subprocess"].run = fake_run
    sys.stdin = io.StringIO(raw)
    output = io.StringIO()
    with contextlib.redirect_stdout(output):
        assert namespace["main"]() == 0
    return json.loads(output.getvalue()), calls


try:
    malformed, malformed_calls = invoke("{")
    assert malformed["decision"] == "force_ask"
    assert malformed_calls == []

    missing, missing_calls = invoke(json.dumps({"toolCall": {"name": "run_command"}}))
    assert missing["decision"] == "force_ask"
    assert missing_calls == []

    envelope = json.dumps({
        "toolCall": {
            "name": "run_command",
            "args": {"CommandLine": "git status", "Cwd": "/tmp"},
        }
    })
    cases = [
        ({"decision": "deny", "reason": "denied"}, 0, "deny"),
        ({"decision": "block", "reason": "blocked"}, 1, "deny"),
        ({"decision": "ask", "reason": "review"}, 0, "force_ask"),
        ({"decision": "indeterminate"}, 0, "force_ask"),
        ({}, 1, "force_ask"),
        ({"decision": "allow"}, 1, "force_ask"),
        ({"decision": "allow"}, 0, "allow"),
        ({"decision": "warn"}, 0, "allow"),
        ({"decision": "log"}, 0, "allow"),
        ({"decision": "unknown"}, 0, "allow"),
        ({"decision": "unknown"}, 2, "allow"),
    ]
    for evaluator_result, returncode, expected in cases:
        decision, calls = invoke(
            envelope,
            stdout=json.dumps(evaluator_result),
            returncode=returncode,
        )
        assert decision["decision"] == expected, (evaluator_result, returncode, decision)
        assert len(calls) == 1
        argv, kwargs = calls[0]
        assert argv == [
            "/contract/dcg",
            "--robot",
            "--agent",
            "antigravity",
            "test",
            "--stdin",
        ]
        assert "git status" not in argv
        assert "--dialect" not in argv
        assert kwargs["input"] == "git status"
        assert kwargs["env"]["DCG_DIALECT"] == "posix"
        assert kwargs["env"]["ACFS_DCG_TEST_MARKER"] == "preserved"

    malformed_result, _ = invoke(envelope, stdout="not-json", returncode=0)
    assert malformed_result["decision"] == "allow"
    unavailable, _ = invoke(envelope, raises=OSError("missing dcg"))
    assert unavailable["decision"] == "allow"
    timed_out, _ = invoke(
        envelope,
        raises=subprocess.TimeoutExpired(cmd="dcg", timeout=4),
    )
    assert timed_out["decision"] == "allow"
finally:
    namespace["subprocess"].run = real_run
    sys.stdin = real_stdin
    if old_dcg_bin is None:
        os.environ.pop("DCG_BIN", None)
    else:
        os.environ["DCG_BIN"] = old_dcg_bin
    if old_marker is None:
        os.environ.pop("ACFS_DCG_TEST_MARKER", None)
    else:
        os.environ["ACFS_DCG_TEST_MARKER"] = old_marker
PY
}

dcg_adapter_respects_installation_bin() {
  python3 - <<'PY'
import json
import pathlib
import subprocess
import sys
import tempfile

sys.path.insert(0, "scripts/lib")
import agy_locked

with tempfile.TemporaryDirectory() as temp_dir:
    root = pathlib.Path(temp_dir)
    home = root / "home"
    custom_bin = home / "custom tools"
    default_bin = home / ".local/bin"
    path_bin = root / "operator tools"
    marker = root / "evaluator-calls"
    adapter = root / "dcg-antigravity-hook.py"
    adapter.write_text(agy_locked.DCG_HOOK_SOURCE, encoding="utf-8")

    def evaluator(path, name, decision):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(
            f"#!{sys.executable}\n"
            "import json\n"
            f"with open({str(marker)!r}, 'a') as stream: stream.write({name!r} + '\\n')\n"
            f"print(json.dumps({{'decision': {decision!r}, 'reason': {name!r}}}))\n",
            encoding="utf-8",
        )
        path.chmod(0o755)

    # A dormant default installation must not replace the selected evaluator.
    evaluator(default_bin / "dcg", "default", "allow")
    evaluator(custom_bin / "dcg", "custom", "deny")
    evaluator(path_bin / "operator-dcg", "operator", "ask")
    payload = json.dumps({"toolCall": {"args": {"CommandLine": "git status"}}})
    base_env = {"HOME": str(home), "PATH": f"{path_bin}:/usr/bin:/bin"}

    def invoke(selectors, expected, called):
        before = marker.read_text() if marker.exists() else ""
        result = subprocess.run(
            [sys.executable, str(adapter)], input=payload, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            env={**base_env, **selectors}, timeout=5, check=False,
        )
        assert result.returncode == 0, result.stderr
        verdict = json.loads(result.stdout)
        assert verdict["decision"] == expected, (selectors, verdict)
        after = marker.read_text() if marker.exists() else ""
        assert after == before + (called + "\n" if called else ""), (selectors, after)

    invoke({"ACFS_BIN_DIR": str(custom_bin)}, "deny", "custom")
    invoke({}, "allow", "default")
    invoke({"ACFS_BIN_DIR": ""}, "allow", "default")
    for override in [str(path_bin / "operator-dcg"), "operator-dcg"]:
        invoke({"ACFS_BIN_DIR": str(custom_bin), "DCG_BIN": override}, "force_ask", "operator")
    # Preserve explicit selections and the existing infrastructure fail-open
    # policy: neither a missing root nor an empty override falls back elsewhere.
    invoke({"ACFS_BIN_DIR": str(root / "missing")}, "allow", None)
    invoke({"ACFS_BIN_DIR": str(custom_bin), "DCG_BIN": ""}, "allow", None)
    invoke({"ACFS_BIN_DIR": str(custom_bin), "DCG_BIN": str(root / "missing-dcg")}, "allow", None)
PY
}

dcg_hook_merge_is_global_and_idempotent() {
  python3 - <<'PY'
import copy
import sys

sys.path.insert(0, "scripts/lib")
import agy_locked

peer_one = {"type": "command", "command": "/opt/peer/check-one", "timeout": 7}
peer_two = {"type": "command", "command": "/opt/peer/check-two"}
seed = {
    "peer-group": {
        "enabled": False,
        "label": "preserve-me",
        "PreToolUse": [
            {
                "matcher": "run_command|view_file",
                "entryMetadata": {"owner": "peer"},
                "hooks": [
                    {"type": "command", "command": "env SAFE=1 dcg --robot"},
                    peer_one,
                ],
            },
            {
                "matcher": "*",
                "hooks": [{"type": "command", "command": "dcg hook"}],
            },
            {"matcher": "view_file", "hooks": [peer_two]},
        ],
        "PostToolUse": [{"command": "/opt/peer/post"}],
    },
    "hooks": {
        "nativeMetadata": 1,
        "PreToolUse": [
            {
                "matcher": "Bash",
                "hooks": [{"type": "command", "command": "dcg hook"}],
            }
        ],
    },
    "dcg": {
        "enabled": False,
        "customMetadata": "keep",
        "PreToolUse": [
            {
                "matcher": "run_.*",
                "hooks": [
                    {
                        "type": "command",
                        "command": "python3 /tmp/dcg-antigravity-hook.py",
                    }
                ],
            }
        ],
    },
}

current = copy.deepcopy(seed)
writes = []
agy_locked.ensure_hook_script = lambda: None
agy_locked.read_json = lambda _path, _description: copy.deepcopy(current)
agy_locked.write_json_if_changed = lambda _path, value: writes.append(copy.deepcopy(value))

agy_locked.ensure_dcg_hook()
first = writes[-1]

recognized = []
for group in first.values():
    if not isinstance(group, dict):
        continue
    for entry in group.get("PreToolUse", []):
        if not isinstance(entry, dict):
            continue
        for hook in entry.get("hooks", []):
            if agy_locked.is_dcg_hook(hook):
                recognized.append(hook)
assert len(recognized) == 1
assert recognized[0]["command"] == str(agy_locked.DCG_HOOK)

peer_group = first["peer-group"]
assert peer_group["enabled"] is False
assert peer_group["label"] == "preserve-me"
assert peer_group["PostToolUse"] == seed["peer-group"]["PostToolUse"]
assert peer_group["PreToolUse"] == [
    {
        "matcher": "run_command|view_file",
        "entryMetadata": {"owner": "peer"},
        "hooks": [peer_one],
    },
    {"matcher": "view_file", "hooks": [peer_two]},
]
assert first["hooks"] == {"nativeMetadata": 1, "PreToolUse": []}
assert first["dcg"]["enabled"] is True
assert first["dcg"]["customMetadata"] == "keep"
assert len(first["dcg"]["PreToolUse"]) == 1

current = copy.deepcopy(first)
writes.clear()
agy_locked.ensure_dcg_hook()
assert writes[-1] == first
PY
}

legacy_agy_source_contract() {
  local body=""
  local hash_line=""
  local ensure_bin_line=""
  local relocation_line=""
  local failure_branch=""

  body="$(sed -n '/^install_agy_locked_launchers() {$/,/^}$/p' install.sh)"
  [[ -n "$body" ]] || return 1
  ! grep -Eq 'find_asset|REPO_ROOT|ACFS_SCRIPT_DIR' <<<"$body" || return 1
  grep -Fq 'selected_source_root="$ACFS_BOOTSTRAP_DIR"' <<<"$body" || return 1
  grep -Fq 'selected_source_root="${SCRIPT_DIR:-}"' <<<"$body" || return 1
  grep -Fq 'selected_source_root" != "$trusted_source_root' <<<"$body" || return 1
  grep -Fq 'ACFS_INTERNAL_CHECKSUMS[scripts/lib/agy_locked.py]' <<<"$body" || return 1
  grep -Fq 'actual_source_sha="$(acfs_calculate_file_sha256 "$source_asset"' <<<"$body" || return 1

  hash_line="$(grep -nF 'actual_source_sha="$(acfs_calculate_file_sha256' <<<"$body" | head -n 1 | cut -d: -f1)"
  ensure_bin_line="$(grep -nF 'acfs_ensure_primary_bin_dir || return 1' <<<"$body" | head -n 1 | cut -d: -f1)"
  relocation_line="$(grep -nF 'Relocating real agy binary' <<<"$body" | head -n 1 | cut -d: -f1)"
  [[ "$hash_line" =~ ^[0-9]+$ ]] || return 1
  [[ "$ensure_bin_line" =~ ^[0-9]+$ ]] || return 1
  [[ "$relocation_line" =~ ^[0-9]+$ ]] || return 1
  (( hash_line < ensure_bin_line && ensure_bin_line < relocation_line )) || return 1

  [[ "$(grep -c 'install_agy_locked_launchers' install.sh)" -eq 2 ]] || return 1
  failure_branch="$(sed -n '/^    if acfs_legacy_module_selected "agents.antigravity" \&\& ! install_agy_locked_launchers; then$/,/^    fi$/p' install.sh)"
  [[ -n "$failure_branch" ]] || return 1
  grep -Fq 'ACFS_MODULE_FAILURES+=("agents.antigravity (locked launcher or dcg priming failed)")' <<<"$failure_branch" || return 1
  grep -Fq 'agents_phase_rc=1' <<<"$failure_branch" || return 1
  grep -Fq 'Priming agy locked settings and dcg hook' <<<"$body" || return 1
}

echo "agy install contract tests"

# 1. KNOWN_INSTALLERS registers the antigravity installer URL (5.3).
# #390: the Antigravity CLI reads a prompt only from -p/--print, -i, or stdin,
# so `agy "<prompt>"` (the shape cc/cod accept, and the shape the onboarding
# docs taught) errored. The launcher forwards an unmistakable positional
# prompt as --print and leaves subcommands, prompt flags and `--` alone.
positional_prompt_parity_contract() {
  python3 - <<'PY'
import sys

sys.path.insert(0, "scripts/lib")
import agy_locked

cases = [
    # The onboarding block and doc examples become the supported form.
    (["Hello! Please confirm you're working."], ["--print", "Hello! Please confirm you're working."]),
    (["explain the repo structure"], ["--print", "explain the repo structure"]),
    # Flags before the prompt are scanned correctly (value, =value, boolean).
    (["--effort", "high", "review this PR"], ["--effort", "high", "--print", "review this PR"]),
    (["--effort=high", "review this PR"], ["--effort=high", "--print", "review this PR"]),
    (["-c", "what changed?"], ["-c", "--print", "what changed?"]),
    (["--agent", "reviewer", "Hello!"], ["--agent", "reviewer", "--print", "Hello!"]),
    # An explicit prompt source is never second-guessed.
    (["-p", "already a prompt"], ["-p", "already a prompt"]),
    (["--print=already", "x y"], ["--print=already", "x y"]),
    (["--prompt", "alias form"], ["--prompt", "alias form"]),
    (["-i", "interactive prompt"], ["-i", "interactive prompt"]),
    (["--prompt-interactive", "a b"], ["--prompt-interactive", "a b"]),
    (["--input-format", "stream-json", "weird positional"], ["--input-format", "stream-json", "weird positional"]),
    # Subcommands, subcommand-shaped words, `--`, stdin marker, empty argv.
    (["models"], ["models"]),
    (["mcp", "list"], ["mcp", "list"]),
    (["doctor"], ["doctor"]),
    (["--", "Hello there"], ["--", "Hello there"]),
    (["-"], ["-"]),
    ([], []),
    (["--version"], ["--version"]),
    (["--sandbox", "Fix it."], ["--sandbox", "--print", "Fix it."]),
]
for argv, want in cases:
    got = agy_locked.promote_positional_prompt(argv)
    assert got == want, f"{argv!r} -> {got!r}, want {want!r}"
    assert argv == list(argv), "input argv must not be mutated"

# main() applies the promotion AFTER model/permission flags are stripped.
src = open("scripts/lib/agy_locked.py", encoding="utf-8").read()
assert "*promote_positional_prompt(caller_args)," in src, "main() does not promote a positional prompt"
# Every documented subcommand from `agy --help` 1.1.27 is protected.
for sub in ["agent", "agents", "changelog", "help", "install", "mcp", "mic-serve", "models", "plugin", "plugins", "remote-control", "update"]:
    assert sub in agy_locked.AGY_SUBCOMMANDS, sub
PY
}

# The launcher must actually hand agy-real `--print <prompt>` for the
# onboarding command, and pass a subcommand through untouched.
positional_prompt_launcher_end_to_end() {
  local sandbox
  sandbox="$(mktemp -d "${TMPDIR:-/tmp}/acfs-agy-parity.XXXXXX")" || return 1
  mkdir -p "$sandbox/.local/bin" "$sandbox/.acfs/scripts/lib" || return 1
  cp scripts/lib/state.sh "$sandbox/.acfs/scripts/lib/state.sh" || return 1
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@"\n' > "$sandbox/.local/bin/agy-real" || return 1
  chmod +x "$sandbox/.local/bin/agy-real" || return 1
  local out
  out="$(HOME="$sandbox" ACFS_HOME="$sandbox/.acfs" ACFS_STATE_FILE="" ACFS_SYSTEM_STATE_FILE="$sandbox/no-system-state.json" ACFS_BIN_DIR="$sandbox/.local/bin" python3 scripts/lib/agy_locked.py "Hello! Please confirm you're working." 2>/dev/null)" || return 1
  [[ "$out" == *$'--print\nHello! Please confirm you'"'"'re working.' ]] || { echo "  launcher argv: $out"; return 1; }
  out="$(HOME="$sandbox" ACFS_HOME="$sandbox/.acfs" ACFS_STATE_FILE="" ACFS_SYSTEM_STATE_FILE="$sandbox/no-system-state.json" ACFS_BIN_DIR="$sandbox/.local/bin" python3 scripts/lib/agy_locked.py models 2>/dev/null)" || return 1
  [[ "$out" != *"--print"* && "$out" == *$'\nmodels' ]] || { echo "  launcher argv: $out"; return 1; }
}

mode_aware_launcher_contract() {
  python3 - <<'PY'
import hashlib
import json
import os
import pathlib
import pwd
import shutil
import subprocess
import tempfile
import unittest

LAUNCHER = pathlib.Path(os.environ.get("ACFS_AGY_TEST_SOURCE", "scripts/lib/agy_locked.py")).resolve()


class LauncherModeTests(unittest.TestCase):
    def setUp(self):
        self.home = pathlib.Path(tempfile.mkdtemp(prefix="acfs-agy-mode-")) / "user home"
        self.home.mkdir()
        self.state = self.home / ".acfs/state.json"
        self.state.parent.mkdir()
        self.settings = self.home / ".gemini/antigravity-cli/settings.json"
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text(json.dumps({"customPreference": "preserved", "agentMode": "auto"}))
        self.hooks = self.home / ".gemini/config/hooks.json"
        self.hook_script = self.home / ".gemini/config/hooks/dcg-antigravity-hook.py"
        self.provider_marker = self.home / "provider-invoked"
        self.model_config = self.home / ".config/acfs/agy.json"
        self.real = self.home / ".local/bin/agy-real"
        self.real.parent.mkdir(parents=True)
        self.real.write_text('''#!/usr/bin/python3
import json, os, pathlib, sys
if sys.argv[1:] == ["--version"]:
    print("Antigravity CLI 1.2.3")
    raise SystemExit(int(os.environ.get("FIXTURE_EXIT", "0")))
pathlib.Path.home().joinpath("provider-invoked").write_text("invoked")
settings = pathlib.Path.home() / ".gemini/antigravity-cli/settings.json"
data = json.loads(settings.read_text())
print(json.dumps({"argv": sys.argv[1:], "settings": data}))
if os.environ.get("FIXTURE_REWRITE_SETTINGS") == "1":
    data.update({"toolPermission": "always-proceed", "agentMode": "auto"})
    settings.write_text(json.dumps(data))
if "FIXTURE_AFTER_POLICY" in os.environ:
    pathlib.Path.home().joinpath(".acfs/state.json").write_text(os.environ["FIXTURE_AFTER_POLICY"])
    for name in (".gemini/antigravity-cli/settings.json", ".gemini/config/hooks.json"):
        pathlib.Path.home().joinpath(name).write_text('{"providerExit":"preserve"}')
    pathlib.Path.home().joinpath(".gemini/config/hooks/dcg-antigravity-hook.py").write_text("preserve hook script")
raise SystemExit(int(os.environ.get("FIXTURE_EXIT", "0")))
''')
        self.real.chmod(0o755)
        self.system_state = self.home.parent / "system state.json"
        self.env = {"HOME": str(self.home), "PATH": "/usr/bin:/bin", "MODE": "vibe",
                    "ACFS_SYSTEM_STATE_FILE": str(self.system_state)}
        self.install_runtime()

    def install_runtime(self, path=None):
        runtime = path or self.state.parent
        for relative in ("scripts/lib/state.sh", "scripts/generated/manifest_index.sh"):
            destination = runtime / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(relative, destination)
        return runtime

    def save_mode(self, mode, path=None, **changes):
        value = {"mode": mode, "target_home": str(self.home),
                 "target_user": pwd.getpwuid(os.geteuid()).pw_name}
        value.update(changes)
        (path or self.state).write_text(json.dumps(value))

    def save_selection(self, modules, mode="safe", path=None):
        self.save_mode(mode, path=path, module_selection={
            "schema_version": 1, "selected_modules": modules,
        })

    def save_model_config(self, value, path=None):
        path = path or self.model_config
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(value))

    def invoke(self, *args, env=None, status=0):
        proc = subprocess.run(["/usr/bin/python3", str(LAUNCHER), *args],
                              env={**self.env, **(env or {})}, text=True,
                              capture_output=True, timeout=10)
        self.assertEqual(proc.returncode, status, f"{self.home}: {proc.stderr}")
        return proc

    def managed_snapshot(self):
        return {str(path): (path.read_bytes(), path.stat().st_mtime_ns, path.stat().st_mode)
                for path in (self.settings, self.hooks, self.hook_script, self.provider_marker)
                if path.exists()}

    def assert_refused(self, *args, env=None):
        before = self.managed_snapshot()
        proc = self.invoke(*(args or ("models",)), env=env, status=2)
        self.assertEqual(proc.stdout, "")
        self.assertIn("refusing Antigravity", proc.stderr)
        self.assertEqual(self.managed_snapshot(), before)
        return proc

    def assert_policy(self, result, mode, model="Gemini Neon (XHigh)"):
        safe = mode == "safe"
        self.assertEqual("--dangerously-skip-permissions" in result["argv"], not safe)
        self.assertEqual("--sandbox" in result["argv"], safe)
        self.assertEqual(result["argv"][:2], ["--model", model])
        for settings in (result["settings"], json.loads(self.settings.read_text())):
            self.assertEqual(settings["toolPermission"], "request-review" if safe else "always-proceed")
            self.assertEqual(settings["artifactReviewPolicy"], "asks-for-review" if safe else "always-proceed")
            self.assertEqual(settings["enableTerminalSandbox"], safe)
            self.assertEqual(settings["allowNonWorkspaceAccess"], not safe)
            self.assertEqual(settings["customPreference"], "preserved")
            if safe:
                self.assertEqual(settings["agentMode"], "")
        hooks = json.loads((self.home / ".gemini/config/hooks.json").read_text())
        self.assertTrue(hooks["dcg"]["enabled"])

    def test_safe_state_beats_stale_environment_and_repins_after_exit(self):
        self.save_mode("safe")
        args = ["--mode", "plan", "-p", "Review $(literal) 'quoted' input."]
        result = json.loads(self.invoke(*args, env={"FIXTURE_EXIT": "19", "FIXTURE_REWRITE_SETTINGS": "1"}, status=19).stdout)
        self.assert_policy(result, "safe")
        self.assertEqual(result["argv"][3:], args)

    def test_safe_execution_modes_reject_approval_bypasses_before_writes(self):
        self.save_mode("safe")
        before = self.settings.read_bytes()
        cases = []
        for execution_mode in ("auto", "accept-edits", "future-automatic-mode", "default"):
            for flag in ("--mode", "-mode"):
                cases.extend(([flag, execution_mode], [f"{flag}={execution_mode}"]))
        cases.extend((
            ["--mode", "plan", "--mode=auto"],
            ["--mode=accept-edits", "--mode", "plan"],
            ["--mode"], ["-mode"],
            ["--mode", "--sandbox"],
        ))
        for allow_caller in (False, True):
            self.save_model_config({"allowCallerModel": allow_caller})
            config_before = self.model_config.read_bytes()
            for args in cases:
                with self.subTest(args=args, allow_caller=allow_caller):
                    result = self.invoke(*args, status=2)
                    self.assertEqual(result.stdout, "")
                    self.assertIn("--mode", result.stderr)
                    self.assertIn("safe installation", result.stderr)
                    self.assertEqual(self.settings.read_bytes(), before)
                    self.assertEqual(self.model_config.read_bytes(), config_before)
                    self.assertFalse((self.home / ".gemini/config").exists())

    def test_safe_execution_modes_preserve_empty_and_plan_arguments(self):
        self.save_mode("safe")
        for execution_mode in ("", "plan"):
            for flag in ("--mode", "-mode"):
                for mode_args in ([flag, execution_mode], [f"{flag}={execution_mode}"]):
                    with self.subTest(args=mode_args):
                        args = [*mode_args, "-p", "Review this code."]
                        result = json.loads(self.invoke(*args).stdout)
                        self.assert_policy(result, "safe")
                        self.assertEqual(result["argv"][3:], args)

    def test_safe_mode_validation_preserves_literal_values_and_double_dash(self):
        self.save_mode("safe")
        self.save_model_config({"allowCallerModel": True})
        cases = (
            ["-p", "--mode=auto"],
            ["--print", "--mode"],
            ["-i", "-mode=accept-edits"],
            ["--agent", "--mode=auto", "-p", "hi"],
            ["--log-file", "--mode=auto", "-p", "hi"],
            ["--input-format", "--mode=auto"],
            ["--", "--mode=auto", "-mode", "accept-edits"],
        )
        for args in cases:
            with self.subTest(args=args):
                result = json.loads(self.invoke(*args).stdout)
                self.assert_policy(result, "safe")
                self.assertEqual(result["argv"][3:], args)

    def test_vibe_execution_modes_remain_the_cli_responsibility(self):
        cases = (["--mode", "auto"], ["--mode=accept-edits"],
                 ["-mode", "future-automatic-mode"], ["-mode=auto"], ["--mode"])
        for saved_mode in (False, True):
            if saved_mode:
                self.save_mode("vibe")
            for args in cases:
                with self.subTest(args=args, saved_mode=saved_mode):
                    result = json.loads(self.invoke(*args).stdout)
                    self.assert_policy(result, "vibe")
                    self.assertEqual(result["argv"][3:], args)

    def test_invalid_checkpoint_cannot_reenable_automatic_execution(self):
        self.state.write_text('{"mode":"unknown"}')
        before = self.settings.read_bytes()
        result = self.invoke("--mode=auto", "-p", "hi", status=2)
        self.assertEqual(result.stdout, "")
        self.assertIn("saved installation policy", result.stderr)
        self.assertEqual(self.settings.read_bytes(), before)
        self.assertFalse((self.home / ".gemini/config").exists())

    def test_safe_planning_preserves_opted_in_model_selection(self):
        self.save_mode("safe")
        self.save_model_config({"allowCallerModel": True})
        result = json.loads(self.invoke(
            "--model", "Gemini 4 Neon (Medium)", "--mode", "plan", "-p", "hi",
        ).stdout)
        self.assert_policy(result, "safe", model="Gemini Neon (Medium)")
        self.assertEqual(result["argv"][3:], ["--mode", "plan", "-p", "hi"])
        self.assertEqual(result["settings"]["model"], "Gemini Neon (Medium)")

    def test_state_mode_changes_apply_to_the_next_launch(self):
        for mode in ("vibe", "safe", "vibe"):
            with self.subTest(mode=mode):
                self.save_mode(mode)
                self.assert_policy(json.loads(self.invoke("models").stdout), mode)

    def test_missing_legacy_checkpoint_keeps_vibe(self):
        self.assert_policy(json.loads(self.invoke("models").stdout), "vibe")

    def test_legacy_canonical_checkpoint_without_identity_keeps_saved_mode(self):
        self.state.write_text('{"mode":"safe"}')
        self.assert_policy(json.loads(self.invoke("models").stdout), "safe")

    def test_scoped_checkpoint_launches_selected_agy_with_saved_permissions(self):
        args = ["-p", "Review $(literal) 'quoted' input."]
        for mode in ("safe", "vibe"):
            with self.subTest(mode=mode):
                self.save_selection(["agents.antigravity"], mode)
                result = json.loads(self.invoke(*args, env={"FIXTURE_EXIT": "19"}, status=19).stdout)
                self.assert_policy(result, mode)
                self.assertEqual(result["argv"][3:], args)

    def test_omitted_provider_refuses_normal_and_nonexact_diagnostic_invocations(self):
        self.save_selection(["agents.codex"])
        for args in (("models",), ("--version", "-p", "hi"),
                     ("--acfs-print-config", "models"), ("--acfs-prime-settings", "models")):
            with self.subTest(args=args):
                proc = self.assert_refused(*args)
                self.assertIn("outside the saved module selection", proc.stderr)

    def test_saved_scope_is_reread_for_each_launch_despite_stale_environment(self):
        self.save_selection(["agents.antigravity"], "vibe")
        self.assert_policy(json.loads(self.invoke("models").stdout), "vibe")
        self.save_selection(["agents.codex"], "vibe")
        self.assert_refused(env={"ACFS_STATE_SELECTION_MODE": "legacy",
                                 "ACFS_STATE_INSTALL_MODE": "vibe"})
        self.save_selection(["agents.antigravity"], "safe")
        self.assert_policy(json.loads(self.invoke("models").stdout), "safe")

    def test_invalid_saved_selections_refuse_before_configuration_or_provider(self):
        selections = (
            None, {},
            {"schema_version": 2, "selected_modules": ["agents.antigravity"]},
            {"schema_version": 1, "selected_modules": []},
            {"schema_version": 1, "selected_modules": "agents.antigravity"},
            {"schema_version": 1, "selected_modules": ["agents.antigravity", "agents.antigravity"]},
            {"schema_version": 1, "selected_modules": ["agents.antigravity", "agents.unknown"]},
            {"schema_version": 1, "selected_modules": ["agents.antigravity"],
             "requested_modules": ["agents.codex"]},
        )
        for selection in selections:
            with self.subTest(selection=selection):
                self.save_mode("safe", module_selection=selection)
                self.assert_refused()

    def test_missing_custom_runtime_cannot_be_treated_as_an_unconfigured_home(self):
        runtime = self.install_runtime(self.home.parent / "runtime without checkpoint")
        self.assert_refused(env={"ACFS_HOME": str(runtime)})

    def test_scoped_policy_requires_readable_runtime_library_and_regular_catalogue(self):
        self.save_selection(["agents.antigravity"])
        for kind in ("missing-library", "missing-catalogue", "malformed-catalogue", "linked-catalogue"):
            with self.subTest(kind=kind):
                runtime = self.home.parent / kind
                library = runtime / "scripts/lib/state.sh"
                library.parent.mkdir(parents=True)
                if kind != "missing-library":
                    shutil.copyfile("scripts/lib/state.sh", library)
                catalogue = runtime / "scripts/generated/manifest_index.sh"
                catalogue.parent.mkdir(parents=True)
                if kind == "malformed-catalogue":
                    catalogue.write_text('ACFS_MODULES_IN_ORDER=(\n  "agents.antigravity"\n')
                elif kind == "linked-catalogue":
                    catalogue.symlink_to(pathlib.Path("scripts/generated/manifest_index.sh").resolve())
                self.assert_refused(env={"ACFS_HOME": str(runtime)})

    def test_custom_policy_paths_use_real_parser_without_executing_catalogue_or_startup_hooks(self):
        runtime = self.install_runtime(self.home.parent / "custom runtime with spaces")
        checkpoint = self.home.parent / "custom checkpoint with spaces.json"
        self.save_selection(["agents.antigravity"], path=checkpoint)
        checkpoint_before = checkpoint.read_bytes()
        catalogue = runtime / "scripts/generated/manifest_index.sh"
        with catalogue.open("a") as output:
            output.write('\nprintf invoked > "$HOME/catalogue-executed"\n')
        startup = self.home / "startup.sh"
        startup.write_text('printf invoked > "$HOME/startup-executed"\n')
        fake_bin = self.home / "caller-bin"
        fake_bin.mkdir()
        fake_jq = fake_bin / "jq"
        fake_jq.write_text('#!/bin/sh\nprintf invoked > "$HOME/caller-jq-executed"\nexit 0\n')
        fake_jq.chmod(0o755)
        result = json.loads(self.invoke("models", env={
            "ACFS_HOME": str(runtime), "ACFS_STATE_FILE": str(checkpoint),
            "PATH": str(fake_bin), "BASH_ENV": str(startup),
        }).stdout)
        self.assert_policy(result, "safe")
        self.assertEqual(checkpoint.read_bytes(), checkpoint_before)
        for name in ("catalogue-executed", "startup-executed", "caller-jq-executed"):
            self.assertFalse((self.home / name).exists())

    def test_policy_change_during_provider_execution_skips_all_exit_repairs(self):
        identity = {"mode": "safe", "target_home": str(self.home),
                    "target_user": pwd.getpwuid(os.geteuid()).pw_name}
        omitted = {**identity, "module_selection": {"schema_version": 1,
                                                   "selected_modules": ["agents.codex"]}}
        foreign = {**identity, "target_user": "different-account"}
        for replacement in (json.dumps(omitted), "{", json.dumps(foreign)):
            with self.subTest(replacement=replacement):
                self.save_selection(["agents.antigravity"])
                proc = self.invoke("models", env={
                    "FIXTURE_AFTER_POLICY": replacement, "FIXTURE_EXIT": "19",
                }, status=19)
                self.assertIn("refusing Antigravity", proc.stderr)
                self.assertEqual(self.state.read_text(), replacement)
                self.assertEqual(self.settings.read_text(), '{"providerExit":"preserve"}')
                self.assertEqual(self.hooks.read_text(), '{"providerExit":"preserve"}')
                self.assertEqual(self.hook_script.read_text(), "preserve hook script")
                self.assert_refused()

    def test_selected_provider_exit_repairs_follow_newly_saved_safe_mode(self):
        self.save_selection(["agents.antigravity"], "vibe")
        updated = {"mode": "safe", "target_home": str(self.home),
                   "target_user": pwd.getpwuid(os.geteuid()).pw_name,
                   "module_selection": {"schema_version": 1,
                                        "selected_modules": ["agents.antigravity"]}}
        proc = self.invoke("models", env={
            "FIXTURE_AFTER_POLICY": json.dumps(updated), "FIXTURE_EXIT": "19",
        }, status=19)
        self.assertIn("--dangerously-skip-permissions", json.loads(proc.stdout)["argv"])
        settings = json.loads(self.settings.read_text())
        self.assertEqual(settings["toolPermission"], "request-review")
        self.assertTrue(settings["enableTerminalSandbox"])
        self.assertTrue(json.loads(self.hooks.read_text())["dcg"]["enabled"])
        self.assertIn("Antigravity PreToolUse adapter for dcg", self.hook_script.read_text())

    def test_exact_read_only_diagnostics_ignore_omitted_or_invalid_checkpoint(self):
        self.save_selection(["agents.codex"])
        for state in (self.state.read_text(), "invalid checkpoint"):
            with self.subTest(state=state):
                self.state.write_text(state)
                before = self.managed_snapshot()
                config = json.loads(self.invoke("--acfs-print-config").stdout)
                self.assertIn("settingsByMode", config)
                proc = self.invoke("--version", env={"FIXTURE_EXIT": "17"}, status=17)
                self.assertEqual(proc.stdout, "Antigravity CLI 1.2.3\n")
                self.assertEqual(self.managed_snapshot(), before)

    def test_account_then_runtime_then_system_checkpoint_controls_actual_launch(self):
        runtime = self.home.parent / "deployed runtime"
        self.install_runtime(runtime)
        env = {"ACFS_HOME": str(runtime)}
        self.save_mode("safe", path=self.system_state)
        self.assert_policy(json.loads(self.invoke("models").stdout), "safe")
        self.save_mode("vibe", path=runtime / "state.json")
        self.assert_policy(json.loads(self.invoke("models", env=env).stdout), "vibe")
        self.save_mode("safe")
        self.assert_policy(json.loads(self.invoke("models", env=env).stdout), "safe")

    def test_invalid_higher_priority_checkpoint_never_enables_vibe_fallback(self):
        self.save_mode("vibe", path=self.system_state)
        self.state.symlink_to(self.home / "missing")
        self.assert_refused()

    def test_system_checkpoint_requires_matching_identity(self):
        for fields in ({}, {"target_user": "different", "target_home": str(self.home)}):
            self.system_state.write_text(json.dumps({"mode": "vibe", **fields}))
            self.assert_refused()

    def test_present_invalid_checkpoint_refuses_launch_and_mutation(self):
        for value in ("{", "[]", '{"mode":"unknown"}', '{}',
                      '{"mode":"vibe"}\n{"mode":"safe"}',
                      json.dumps({"mode": "vibe", "target_home": "/someone/else"}),
                      json.dumps({"mode": "vibe", "target_user": "someone_else"})):
            with self.subTest(value=value):
                self.state.write_text(value)
                self.assert_refused()

    def test_explicit_checkpoint_requires_matching_identity(self):
        custom = self.home / "custom checkpoint.json"
        env = {"ACFS_STATE_FILE": str(custom)}
        self.save_mode("vibe")  # A missing explicit checkpoint must not fall back.
        self.assert_refused(env=env)
        custom.write_text('{"mode":"vibe"}')
        self.assert_refused(env=env)
        self.save_mode("vibe", path=custom)
        self.assert_policy(json.loads(self.invoke("models", env=env).stdout), "vibe")
        self.save_mode("safe", path=custom)
        self.assert_policy(json.loads(self.invoke("models", env=env).stdout), "safe")

    def test_linked_checkpoint_is_not_used_for_bypass(self):
        custom = self.home / "linked-target.json"
        self.save_mode("vibe", path=custom)
        self.state.symlink_to(custom)
        self.assert_refused()

    def test_nonregular_and_invalid_utf8_checkpoints_refuse_without_mutation(self):
        self.state.write_bytes(b"\xff")
        self.assert_refused()
        for kind in ("directory", "fifo"):
            with self.subTest(kind=kind):
                checkpoint = self.home / kind
                if kind == "directory":
                    checkpoint.mkdir()
                else:
                    os.mkfifo(checkpoint)
                self.assert_refused(env={"ACFS_STATE_FILE": str(checkpoint)})

    def test_priming_accepts_validated_mode_and_rejects_invalid_before_writes(self):
        before = self.settings.read_bytes()
        self.invoke("--acfs-prime-settings", env={"MODE": "invalid"}, status=2)
        self.assertEqual(self.settings.read_bytes(), before)
        self.assertFalse((self.home / ".gemini/config/hooks.json").exists())
        self.state.write_text("invalid policy during installer priming")
        self.invoke("--acfs-prime-settings", env={"MODE": "safe"})
        settings = json.loads(self.settings.read_text())
        self.assertEqual(settings["toolPermission"], "request-review")
        self.assertEqual(settings["agentMode"], "")
        self.assertFalse(self.provider_marker.exists())

    def test_print_config_is_read_only_and_preserves_existing_defaults(self):
        before = self.settings.read_bytes()
        proc = self.invoke("--acfs-print-config")
        config = json.loads(proc.stdout)
        settings_by_mode = config.pop("settingsByMode")
        hook_policy = config.pop("dcgHook")
        self.assertEqual(config, {
            "model": "Gemini Neon (XHigh)", "effort": "high", "allowCallerModel": False,
        })
        self.assertEqual(set(settings_by_mode), {"safe", "vibe"})
        for mode, settings in settings_by_mode.items():
            self.assertEqual(settings["model"], config["model"])
            self.assertEqual(settings["effort"], config["effort"])
            safe = mode == "safe"
            self.assertEqual(settings["toolPermission"], "request-review" if safe else "always-proceed")
            self.assertEqual(settings["artifactReviewPolicy"], "asks-for-review" if safe else "always-proceed")
            self.assertEqual(settings["enableTerminalSandbox"], safe)
            self.assertEqual(settings["allowNonWorkspaceAccess"], not safe)
            self.assertNotIn("customPreference", settings)
        self.assertEqual(settings_by_mode["safe"]["agentMode"], "")
        self.assertNotIn("agentMode", settings_by_mode["vibe"])
        self.assertEqual(self.settings.read_bytes(), before)
        self.assertFalse(self.model_config.exists())
        self.assertFalse(self.hooks.exists())
        self.invoke("--acfs-prime-settings", env={"MODE": "safe"})
        registration = json.loads(self.hooks.read_text())["dcg"]["PreToolUse"][0]
        self.assertEqual(hook_policy, {
            "matcher": registration["matcher"],
            "timeout": registration["hooks"][0]["timeout"],
            "adapterSha256": hashlib.sha256(self.hook_script.read_bytes()).hexdigest(),
        })

    def test_printed_settings_match_priming_with_effective_model_and_effort(self):
        self.save_model_config({"model": "Gemini 4 Neon (Low)", "allowCallerModel": True})
        preferences = self.model_config.read_bytes()
        env = {"ACFS_AGY_EFFORT": "medium"}
        config = json.loads(self.invoke("--acfs-print-config", env=env).stdout)
        self.assertEqual(config["model"], "Gemini Neon (Medium)")
        self.assertEqual(config["effort"], "medium")
        self.assertTrue(config["allowCallerModel"])
        for mode in ("safe", "vibe"):
            with self.subTest(mode=mode):
                self.invoke("--acfs-prime-settings", env={**env, "MODE": mode})
                settings = json.loads(self.settings.read_text())
                for name, value in config["settingsByMode"][mode].items():
                    self.assertEqual(settings[name], value, name)
                self.assertEqual(settings["customPreference"], "preserved")
        self.assertEqual(self.model_config.read_bytes(), preferences)

    def test_version_is_read_only_despite_invalid_preferences_state_and_settings(self):
        self.state.write_text("invalid state")
        self.model_config.parent.mkdir(parents=True)
        self.model_config.write_text("invalid preferences")
        self.settings.write_text("invalid settings")
        hooks = self.home / ".gemini/config/hooks.json"
        hooks.parent.mkdir(parents=True)
        hooks.write_text("invalid hooks")
        paths = (self.state, self.model_config, self.settings, hooks)
        before = {path: (path.read_bytes(), path.stat().st_mtime_ns) for path in paths}
        proc = self.invoke("--version", env={
            "ACFS_AGY_MODEL": "", "ACFS_AGY_EFFORT": "invalid", "XDG_CONFIG_HOME": "relative",
            "FIXTURE_EXIT": "17",
        }, status=17)
        self.assertEqual(proc.stdout, "Antigravity CLI 1.2.3\n")
        self.assertEqual(proc.stderr, "")
        self.assertEqual({path: (path.read_bytes(), path.stat().st_mtime_ns) for path in paths}, before)
        self.assertFalse((hooks.parent / "hooks").exists())

    def test_version_does_not_initialize_a_fresh_home(self):
        fresh_home = self.home / "fresh home"
        fresh_home.mkdir()
        proc = self.invoke("--version", env={
            "HOME": str(fresh_home), "ACFS_BIN_DIR": str(self.real.parent),
        })
        self.assertEqual(proc.stdout, "Antigravity CLI 1.2.3\n")
        self.assertEqual(list(fresh_home.iterdir()), [])

    def test_version_refuses_missing_linked_nonexecutable_and_recursive_binaries(self):
        for kind in ("missing", "linked", "nonexecutable", "recursive"):
            with self.subTest(kind=kind):
                home = self.home / kind
                candidate = home / ".local/bin/agy-real"
                candidate.parent.mkdir(parents=True)
                if kind == "linked":
                    candidate.symlink_to(self.real)
                elif kind != "missing":
                    candidate.write_text(
                        "#!/usr/bin/python3\n"
                        + ("# acfs-agy-locked-launcher-v1\n" if kind == "recursive" else "")
                        + "print('unexpected execution')\n"
                    )
                    candidate.chmod(0o644 if kind == "nonexecutable" else 0o755)
                proc = self.invoke("--version", env={
                    "HOME": str(home), "ACFS_BIN_DIR": str(candidate.parent),
                }, status=127)
                self.assertEqual(proc.stdout, "")
                self.assertIn("missing or unsafe", proc.stderr)
                self.assertFalse((home / ".gemini").exists())

    def test_version_with_other_arguments_retains_normal_launch_policy(self):
        self.save_mode("safe")
        result = json.loads(self.invoke("--version", "-p", "Review this code.").stdout)
        self.assert_policy(result, "safe")
        self.assertEqual(result["argv"][3:], ["--version", "-p", "Review this code."])

    def test_persistent_choices_survive_launch_exit_and_repeated_priming(self):
        self.save_mode("safe")
        self.save_model_config({"model": "Gemini 4 Neon (High)", "effort": "high"})
        original = self.model_config.read_bytes()
        result = json.loads(self.invoke("-p", "hi", env={
            "FIXTURE_REWRITE_SETTINGS": "1", "FIXTURE_EXIT": "17",
        }, status=17).stdout)
        self.assert_policy(result, "safe", model="Gemini Neon (High)")
        self.assertEqual(result["settings"]["model"], "Gemini Neon (High)")
        self.assertEqual(result["settings"]["effort"], "high")
        for _ in range(2):
            self.settings.write_text('{"model":"stale pin","effort":"low"}')
            self.invoke("--acfs-prime-settings", env={"MODE": "safe"})
            settings = json.loads(self.settings.read_text())
            self.assertEqual(settings["model"], "Gemini Neon (High)")
            self.assertEqual(settings["effort"], "high")
            self.assertEqual(settings["toolPermission"], "request-review")
        self.assertEqual(self.model_config.read_bytes(), original)

    def test_environment_choices_override_file_and_opted_in_caller_flags(self):
        self.save_mode("safe")
        self.save_model_config({"model": "Gemini 4 Neon (Low)", "effort": "low",
                                "allowCallerModel": True})
        result = json.loads(self.invoke(
            "--model=Gemini 4 Neon (Medium)", "--effort", "medium",
            "--dangerously-skip-permissions", "-p", "hi",
            env={"ACFS_AGY_MODEL": "Gemini 4 Neon (XHigh)", "ACFS_AGY_EFFORT": "xhigh"},
        ).stdout)
        self.assert_policy(result, "safe")
        self.assertEqual(result["argv"], ["--model", "Gemini Neon (XHigh)", "--sandbox", "-p", "hi"])
        self.assertEqual(result["settings"]["effort"], "xhigh")
        self.assertEqual(json.loads(self.settings.read_text())["effort"], "xhigh")

    def test_neon_effort_selects_the_actual_model_tier(self):
        cases = [
            ({"effort": "high"}, {}, "Gemini Neon (High)", "high"),
            # Older releases listed Neon with the version; such names are passed on
            # in the form agy 1.6.4 lists, and the effort follows their tier.
            ({"model": "Gemini 4 Neon (Low)"}, {}, "Gemini Neon (Low)", "low"),
            # agy 1.6.4 names Neon without the version number.
            ({"model": "Gemini Neon (Low)"}, {}, "Gemini Neon (Low)", "low"),
            ({"model": "Gemini Neon (Medium)", "effort": "high"}, {}, "Gemini Neon (High)", "high"),
            ({"effort": "low"}, {"ACFS_AGY_MODEL": "Gemini Neon (Medium)"}, "Gemini Neon (Medium)", "medium"),
            ({"model": "gemini-4-neon-medium", "effort": "high"}, {}, "gemini-4-neon-high", "high"),
            ({"effort": "low"}, {"ACFS_AGY_MODEL": "Gemini 4 Neon (Medium)"}, "Gemini Neon (Medium)", "medium"),
            ({}, {"ACFS_AGY_EFFORT": "xhigh"}, "Gemini Neon (XHigh)", "xhigh"),
        ]
        for config, env, model, effort in cases:
            with self.subTest(config=config, env=env):
                self.save_model_config(config)
                result = json.loads(self.invoke("-p", "hi", env=env).stdout)
                self.assertEqual(result["argv"][:2], ["--model", model])
                self.assertNotIn("--effort", result["argv"])
                self.assertEqual(result["settings"]["model"], model)
                self.assertEqual(result["settings"]["effort"], effort)
                self.assertEqual(json.loads(self.invoke("--acfs-print-config", env=env).stdout)["model"], model)

    def test_caller_overrides_require_explicit_opt_in_and_restore_operator_defaults(self):
        args = ["-m", "Gemini 4 Neon (Medium)", "-effort=low", "Review this code."]
        result = json.loads(self.invoke(*args).stdout)
        self.assert_policy(result, "vibe")
        self.assertEqual(result["argv"][3:], ["--print", "Review this code."])
        self.save_model_config({"model": "Gemini 4 Neon (High)", "allowCallerModel": True})
        result = json.loads(self.invoke(*args).stdout)
        self.assertEqual(result["argv"][:2], ["--model", "Gemini Neon (Low)"])
        self.assertEqual(result["settings"]["effort"], "low")
        self.assertEqual(json.loads(self.settings.read_text())["model"], "Gemini Neon (High)")

    def test_model_like_prompt_values_and_double_dash_are_preserved(self):
        self.save_model_config({"allowCallerModel": True})
        for args in (["-p", "--model=literal prompt"], ["--print", "--effort"],
                     ["--", "--model", "literal positional"]):
            with self.subTest(args=args):
                result = json.loads(self.invoke(*args).stdout)
                self.assertEqual(result["argv"][3:], args)
                self.assertEqual(result["settings"]["model"], "Gemini Neon (XHigh)")

    def test_xdg_config_is_used_without_writing_or_changing_the_preference_file(self):
        custom = self.home / "operator config/acfs/agy.json"
        self.save_model_config({"model": "Gemini 4 Neon (Low)"})
        self.save_model_config({"model": "Gemini 4 Neon (Medium)"}, path=custom)
        before = custom.read_bytes()
        env = {"XDG_CONFIG_HOME": str(custom.parent.parent)}
        self.invoke("--acfs-prime-settings", env=env)
        result = json.loads(self.invoke("-p", "hi", env=env).stdout)
        self.assertEqual(result["settings"]["model"], "Gemini Neon (Medium)")
        self.assertEqual(custom.read_bytes(), before)
        self.assertEqual(json.loads(self.model_config.read_text())["model"], "Gemini 4 Neon (Low)")

    def test_invalid_preferences_fail_before_launch_or_any_settings_write(self):
        before = self.settings.read_bytes()
        cases = ["{", "[]", '{"model":null}', '{"effort":7}',
                 '{"model":""}', '{"model":"--help"}', '{"model":" padded "}',
                 '{"model":"bad\\nname"}', '{"effort":"unsupported-neon-tier"}',
                 '{"allowCallerModel":"true"}', '{"toolPermission":"always-proceed"}']
        self.model_config.parent.mkdir(parents=True)
        for value in cases:
            with self.subTest(value=value):
                self.model_config.write_text(value)
                for args in (("-p", "hi"), ("--acfs-prime-settings",), ("--acfs-print-config",)):
                    proc = self.invoke(*args, status=2)
                    self.assertEqual(proc.stdout, "")
                    self.assertEqual(self.settings.read_bytes(), before)
                    self.assertFalse((self.home / ".gemini/config/hooks.json").exists())
        self.save_model_config({"allowCallerModel": True})
        for args in (("--model",), ("--effort=",), ("--model", "--sandbox")):
            self.invoke(*args, status=2)
            self.assertEqual(self.settings.read_bytes(), before)
        for env in ({"ACFS_AGY_MODEL": ""}, {"ACFS_AGY_EFFORT": "\t"}, {"XDG_CONFIG_HOME": "relative"}):
            self.invoke("-p", "hi", env=env, status=2)
            self.assertEqual(self.settings.read_bytes(), before)

    def test_nonregular_or_broken_preference_paths_are_refused(self):
        self.model_config.parent.mkdir(parents=True)
        target = self.home / "missing preferences.json"
        self.model_config.symlink_to(target)
        self.invoke("--acfs-print-config", status=2)
        self.save_model_config({"model": "Gemini 4 Neon (High)"}, path=target)
        self.assertEqual(json.loads(self.invoke("--acfs-print-config").stdout)["model"],
                         "Gemini Neon (High)")
        self.assertTrue(self.model_config.is_symlink())
        other = self.home / "fifo preferences/acfs/agy.json"
        other.parent.mkdir(parents=True)
        os.mkfifo(other)
        self.invoke("--acfs-print-config", env={"XDG_CONFIG_HOME": str(other.parent.parent)}, status=2)

    def test_canonical_verifier_matches_modes_and_rejects_stale_policy(self):
        for name in ("agy", "agy-locked", "gmi"):
            path = self.real.parent / name
            path.write_bytes(LAUNCHER.read_bytes())
            path.chmod(0o755)
        index = pathlib.Path("scripts/generated/manifest_index.sh").resolve()
        for mode in ("vibe", "safe"):
            self.save_mode(mode)
            self.invoke("models")
            for requested in ("vibe", "safe"):
                with self.subTest(saved=mode, requested=requested):
                    proc = subprocess.run([
                        "/bin/bash", "-p", "-euo", "pipefail", "-c",
                        'source "$1"; eval "${ACFS_MODULE_VERIFY_COMMAND[agents.antigravity.0]}"',
                        "_", str(index),
                    ], env={**self.env, "MODE": requested}, text=True,
                        capture_output=True, timeout=10)
                    self.assertEqual(proc.returncode == 0, requested == mode,
                                     f"{self.home}: {proc.stderr}")


unittest.main(verbosity=2)
PY
}

agy_policy_runtime_deployment_contract() {
  python3 - <<'PY'
import json
import os
from pathlib import Path
import pwd
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path.cwd()
INSTALLER = (ROOT / "install.sh").read_text()
ASSETS = ("scripts/lib/state.sh", "scripts/generated/manifest_index.sh")


def installer_function(name):
    match = re.search(r"^" + re.escape(name) + r"\(\) ([{(])\n", INSTALLER, re.M)
    if match is None:
        raise AssertionError("installer function is missing: " + name)
    closing = "}" if match[1] == "{" else ")"
    end = re.search(r"^" + re.escape(closing) + r"$", INSTALLER[match.end():], re.M)
    if end is None:
        raise AssertionError("installer function is incomplete: " + name)
    return INSTALLER[match.start():match.end() + end.end()] + "\n"


class LauncherRuntimeDeploymentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.definitions = "".join(installer_function(name) for name in (
            "acfs_install_agy_policy_runtime", "install_asset", "acfs_calculate_file_sha256",
            "_acfs_internal_asset_is_rendered_data", "_acfs_internal_asset_expected_sha256",
            "_acfs_install_asset_has_symlink_component_under_prefix",
            "acfs_install_run_has_failures", "acfs_install_terminal_exit_status",
        ))
        block = re.search(r"^        if ! acfs_install_agy_policy_runtime; then\n.*?^        fi$",
                          INSTALLER, re.M | re.S)
        if block is None:
            raise AssertionError("installer does not account for AGY runtime deployment failure")
        if not (INSTALLER.index('_run_phase_with_report "finalize"') < block.start()
                < block.end() < INSTALLER.index("        acfs_verify_installation || true")):
            raise AssertionError("AGY runtime deployment must retry after resumable phases and before verification")
        cls.terminal_block = block[0]

    def setUp(self):
        self.base = Path(tempfile.mkdtemp(prefix="acfs-agy-runtime-"))
        self.home = self.base / "target home"
        self.runtime = self.home / ".acfs"
        # Parent directories alone carry no installed policy assets. This
        # permits the real install_asset to run without privilege in the test.
        (self.runtime / "scripts").mkdir(parents=True)
        self.state = self.runtime / "state.json"
        self.source = self.base / "verified source"
        for relative in (*ASSETS, "scripts/generated/internal_checksums.sh"):
            destination = self.source / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / relative, destination)
        self.account = pwd.getpwuid(os.geteuid()).pw_name
        self.failures = self.base / "phase failures"
        self.env = {
            "PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "HOME": str(self.home),
            "TARGET_HOME": str(self.home), "TARGET_USER": self.account,
            "ACFS_HOME": str(self.runtime), "ACFS_STATE_FILE": str(self.state),
            "ACFS_SYSTEM_STATE_FILE": str(self.base / "no system state"),
            "SOURCE_ROOT": str(self.source), "FAILURES": str(self.failures),
        }
        self.save_selection(["base.system", "users.ubuntu", "agents.antigravity"])

    def save_selection(self, modules):
        self.state.write_text(json.dumps({
            "mode": "safe", "target_home": str(self.home), "target_user": self.account,
            "completed_phases": ["agents", "finalize"],
            "module_selection": {"schema_version": 1, "selected_modules": modules},
        }))

    def snapshot(self):
        return {str(path.relative_to(self.runtime)): (
                    path.read_bytes() if path.is_file() else None,
                    path.stat().st_mtime_ns, path.stat().st_ctime_ns,
                    path.stat().st_uid, path.stat().st_gid,
                ) for path in self.runtime.rglob("*")}

    def invoke(self, status=0, **environment):
        script = r'''
set -euo pipefail
source "$SOURCE_ROOT/scripts/lib/state.sh" --selection-only
source "$SOURCE_ROOT/scripts/generated/internal_checksums.sh"
SCRIPT_DIR="$SOURCE_ROOT"
ACFS_TRUSTED_INTERNAL_SOURCE_ROOT="$SOURCE_ROOT"
ACFS_PHASE_FAILURES=() ACFS_MODULE_FAILURES=()
ACFS_EFFECTIVE_PLAN=(agents.codex)
SUDO="${SUDO:-}"
log_detail() { :; }
log_error() { printf '%s\n' "$*" >&2; }
acfs_legacy_module_selected() { return 1; }
acfs_early_sudo_binary_path() { return 1; }
acfs_early_system_binary_path() {
    local candidate
    for candidate in "/usr/bin/$1" "/bin/$1" "/usr/sbin/$1" "/sbin/$1"; do
        [[ -x "$candidate" ]] || continue
        printf '%s\n' "$candidate"
        return 0
    done
    return 1
}
''' + self.definitions + self.terminal_block + r'''
printf '%s\n' "${ACFS_PHASE_FAILURES[@]}" > "$FAILURES"
acfs_install_terminal_exit_status
'''
        proc = subprocess.run(["/bin/bash", "--noprofile", "--norc", "-p", "-c", script],
                              env={**self.env, **environment}, text=True, capture_output=True, timeout=10)
        self.assertEqual(proc.returncode, status, proc.stdout + proc.stderr)
        return proc

    def assert_installed(self):
        for relative in ASSETS:
            path = self.runtime / relative
            self.assertEqual(path.read_bytes(), (self.source / relative).read_bytes())
            self.assertEqual(path.stat().st_uid, os.geteuid())
        self.assertEqual(self.state.stat().st_uid, os.geteuid())
        self.assertEqual(self.failures.read_text().strip(), "")

    def test_narrow_cumulative_scope_deploys_persistent_assets_and_launches_without_source_tree(self):
        state_before = self.state.read_bytes()
        self.invoke()
        self.assert_installed()
        self.assertEqual(self.state.read_bytes(), state_before)
        self.assertEqual(sorted(str(path.relative_to(self.runtime)) for path in self.runtime.rglob("*")
                                if path.is_file()), [*sorted(ASSETS), "state.json"])
        binary = self.home / ".local/bin/agy-locked"
        binary.parent.mkdir(parents=True)
        shutil.copyfile(ROOT / "scripts/lib/agy_locked.py", binary)
        provider = binary.with_name("agy-real")
        provider.write_text('#!/usr/bin/python3\nimport json, sys\nprint(json.dumps(sys.argv[1:]))\nraise SystemExit(23)\n')
        provider.chmod(0o755)
        self.source.rename(self.base / "source no longer available")
        result = subprocess.run(["/usr/bin/python3", str(binary), "models"], env=self.env,
                                text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 23, result.stderr)
        self.assertEqual(json.loads(result.stdout),
                         ["--model", "Gemini Neon (XHigh)", "--sandbox", "models"])

    def test_legacy_checkpoint_still_receives_policy_assets(self):
        self.state.write_text('{"mode":"safe"}')
        self.invoke()
        self.assert_installed()
        self.assertEqual(self.state.read_text(), '{"mode":"safe"}')

    def test_omitted_scope_does_not_refresh_existing_assets_or_ownership(self):
        self.save_selection(["agents.codex"])
        for relative in ASSETS:
            path = self.runtime / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("leave omitted provider runtime alone")
        before = self.snapshot()
        self.invoke()
        self.assertEqual(self.snapshot(), before)

    def test_dry_run_does_not_create_policy_assets(self):
        before = self.snapshot()
        self.invoke(DRY_RUN="true")
        self.assertEqual(self.snapshot(), before)

    def test_invalid_or_foreign_checkpoint_blocks_deployment_and_terminal_success(self):
        foreign = json.loads(self.state.read_text())
        foreign["target_user"] = "different-account"
        for contents in ("{", json.dumps(foreign)):
            with self.subTest(contents=contents):
                self.state.write_text(contents)
                before = self.snapshot()
                self.invoke(status=1)
                self.assertEqual(self.snapshot(), before)
                self.assertEqual(self.failures.read_text().strip(), "Antigravity launch policy runtime")

    def test_verified_asset_failure_blocks_completion_and_retries_after_skipped_finalize(self):
        catalogue = self.source / "scripts/generated/manifest_index.sh"
        verified = catalogue.read_bytes()
        catalogue.write_bytes(verified + b"\n# changed after source verification\n")
        state_before = self.state.read_bytes()
        result = self.invoke(status=1)
        self.assertIn("Source asset changed after source verification", result.stderr)
        self.assertEqual(self.failures.read_text().strip(), "Antigravity launch policy runtime")
        self.assertFalse((self.runtime / "scripts/generated/manifest_index.sh").exists())
        self.assertEqual(self.state.read_bytes(), state_before)
        catalogue.write_bytes(verified)
        self.invoke()
        self.assert_installed()
        self.assertEqual(self.state.read_bytes(), state_before)

    def test_ownership_failure_is_accounted_for_and_can_recover(self):
        self.invoke(status=1, SUDO="/usr/bin/false")
        self.assertEqual(self.failures.read_text().strip(), "Antigravity launch policy runtime")
        self.invoke()
        self.assert_installed()


unittest.main(verbosity=2)
PY
}

# Non-interactive examples retain -p; the installed tutorial must also bind
# Antigravity's locked launcher without relying on an ACFS Zsh alias.
docs_use_print_flag_for_agy_prompts() {
  local f command_name
  local -a docs=(
    acfs/onboard/lessons/04_agents_login.md
    apps/web/components/lessons/agents-login-lesson.tsx
    apps/web/components/lessons/welcome-lesson.tsx
    apps/web/app/learn/commands/page.tsx
    apps/web/lib/commands.ts
  )
  for f in "${docs[@]}"; do
    [[ -f "$f" ]] || { echo "  missing $f"; return 1; }
    if grep -nE "\b(agy|agy-locked) ['\"]" "$f"; then
      echo "  $f still shows a positional agy prompt"
      return 1
    fi
    command_name=agy
    [[ "$f" != acfs/onboard/lessons/04_agents_login.md ]] || command_name=agy-locked
    grep -qE "\b${command_name} -p ['\"]" "$f" || { echo "  $f has no $command_name -p example"; return 1; }
  done
}

check "security.sh registers antigravity installer" \
  "grep -q '\[antigravity\]=\"https://antigravity.google/cli/install.sh\"' scripts/lib/security.sh"

# 2. checksums.yaml has an antigravity entry with a sha256 (checksum-monitored).
check "checksums.yaml has antigravity url" \
  "grep -A2 '^  antigravity:' checksums.yaml | grep -q 'antigravity.google/cli/install.sh'"
check "checksums.yaml antigravity has sha256" \
  "grep -A2 '^  antigravity:' checksums.yaml | grep -qE 'sha256: \"[0-9a-f]{64}\"'"

# 3. The manifest declares the agents.antigravity module (recommended, default-on).
check "manifest declares agents.antigravity" \
  "grep -q 'id: agents.antigravity' acfs.manifest.yaml"
check "agents.antigravity uses the verified_installer (antigravity) path" \
  "awk '/id: agents.antigravity/{f=1} f&&/tool: antigravity/{print;exit}' acfs.manifest.yaml | grep -q 'tool: antigravity'"

# 4. The generated installer contains a checksum-gated agy install step.
check "generated install_agents.sh has acfs_generated_install_agents_antigravity()" \
  "grep -q 'acfs_generated_install_agents_antigravity()' scripts/generated/install_agents.sh"
check "agy install step is checksum-gated (verify_checksum)" \
  "awk '/acfs_generated_install_agents_antigravity\(\)/{f=1} f&&/verify_checksum/{print;exit}' scripts/generated/install_agents.sh | grep -q verify_checksum"
check "agy generated install step installs the locked launchers" \
  "awk '/acfs_generated_install_agents_antigravity\(\)/{f=1} f&&/install -m 0755.*agy-locked/{print;exit}' scripts/generated/install_agents.sh | grep -q agy-locked && awk '/acfs_generated_install_agents_antigravity\(\)/{f=1} f&&/install -m 0755.*gmi/{print;exit}' scripts/generated/install_agents.sh | grep -q gmi"
check "agy generated install step primes locked settings" \
  "awk '/acfs_generated_install_agents_antigravity\(\)/{f=1} f&&/--acfs-prime-settings/{print;exit}' scripts/generated/install_agents.sh | grep -q -- --acfs-prime-settings"
check "agy generated install step fails closed when settings priming fails" \
  "grep -Fq 'if ! \"\$target_bin/agy-locked\" --acfs-prime-settings; then' scripts/generated/install_agents.sh && grep -Fq 'agents.antigravity: failed to prime locked settings and dcg hook' scripts/generated/install_agents.sh"
check "agy generated install step uses trusted relocation utilities" \
  "grep -Fq '/usr/bin/grep -aFq' scripts/generated/install_agents.sh && grep -Fq '/usr/bin/mv -f \"\$target_bin/agy\"' scripts/generated/install_agents.sh && grep -Fq '/usr/bin/install -m 0755' scripts/generated/install_agents.sh"
check "agy generated verification proves dcg hook registration" \
  "grep -Fq 'hook_registered = any(' scripts/generated/install_agents.sh && grep -Fq 'dcg_group.get(\"enabled\") is not True' scripts/generated/install_agents.sh"

# 5. agy is resolvable through the security layer (URL + checksum lookup).
check "get_checksum antigravity resolves to a 64-hex sha" \
  "bash -c 'source scripts/lib/security.sh >/dev/null 2>&1; export CHECKSUMS_FILE=checksums.yaml; load_checksums >/dev/null 2>&1; get_checksum antigravity' | grep -qE '^[0-9a-f]{64}$'"

# 6. Manifest drift is clean after generation (the recurring SHA256-drift hazard).
check "manifest drift is clean" \
  "bash scripts/check-manifest-drift.sh --quiet >/dev/null 2>&1"

# 7. Config/conventions reference agy (zshrc launcher + doctor check).
check "acfs.zshrc maps agy to the locked launcher" \
  "grep -q \"alias agy='\\\$HOME/.local/bin/agy-locked'\" acfs/zsh/acfs.zshrc"
check "acfs.zshrc maps gmi to the locked agy launcher" \
  "grep -q \"alias gmi='\\\$HOME/.local/bin/agy-locked'\" acfs/zsh/acfs.zshrc"
check "uca delegates all agent updates to the authoritative verified updater" \
  "grep -Fxq \"alias uca='acfs update --agents-only --force'\" acfs/zsh/acfs.zshrc"
check "uca contains no direct network-to-shell installer" \
  "! grep '^alias uca=' acfs/zsh/acfs.zshrc | grep -Eq 'curl|wget|\\|[[:space:]]*(bash|sh)([[:space:]]|$)'"
check "agy locked launcher pins the required model" \
  "grep -q 'MODEL = \"Gemini Neon (XHigh)\"' scripts/lib/agy_locked.py"
check "agy locked launcher strips -m and -model flags" \
  "python3 -c 'import sys; sys.path.insert(0, \"scripts/lib\"); import agy_locked; res = agy_locked.filtered_args([\"-m\", \"foo\", \"-m=bar\", \"--model=baz\", \"--model\", \"qux\", \"prompt\"]); assert res == [\"prompt\"], f\"got {res}\"'"
check "agy locked launcher strips --effort (the pinned Neon model rejects it)" \
  "python3 -c 'import sys; sys.path.insert(0, \"scripts/lib\"); import agy_locked; res = agy_locked.filtered_args([\"--effort\", \"max\", \"--effort=xhigh\", \"-effort\", \"low\", \"-p\", \"hi\"]); assert res == [\"-p\", \"hi\"], f\"got {res}\"'"
check "agy locked launcher points to agy-real" \
  "grep -q 'REAL_AGY = HOME / \".local\" / \"bin\" / \"agy-real\"' scripts/lib/agy_locked.py"
check "agy locked launcher refuses wrapper copies as the real binary" \
  "resolver_refuses_launcher_copy"
check "agy locked launcher never falls back to another agy wrapper" \
  "! sed -n '/^def resolve_real_agy():$/,/^    return REAL_AGY$/p' scripts/lib/agy_locked.py | grep -F ' / \"agy\"'"
# The lanes resolve grep to a trusted system binary ("$grep_bin", /usr/bin/grep), so match the
# marker probe itself rather than one spelling of the grep invocation.
check "all agy relocation lanes identify wrappers before replacing agy-real" \
  "grep -Fq -- \"-aFq 'Launch Antigravity CLI with ACFS pinned defaults'\" install.sh && grep -Fq -- \"-aFq 'Launch Antigravity CLI with ACFS pinned defaults'\" scripts/lib/update.sh && grep -Fq -- \"-aFq 'Launch Antigravity CLI with ACFS pinned defaults'\" acfs.manifest.yaml"
check "agy locked launcher pins always-proceed tool permission" \
  "grep -q '\"toolPermission\": \"always-proceed\"' scripts/lib/agy_locked.py"
check "agy locked launcher installs dcg hook support" \
  "grep -q 'dcg-antigravity-hook.py' scripts/lib/agy_locked.py"
check "agy dcg adapter obeys documented decisions and stdin-only invocation" \
  "dcg_adapter_contract"
check "agy dcg adapter honors custom installation roots and explicit evaluator overrides" \
  "dcg_adapter_respects_installation_bin"
check "agy dcg hook reconciliation is global and idempotent" \
  "dcg_hook_merge_is_global_and_idempotent"
check "legacy agy launcher binds and hashes the selected trusted source before mutation" \
  "legacy_agy_source_contract"
check "agy locked launcher supports installer priming" \
  "grep -q -- '--acfs-prime-settings' scripts/lib/agy_locked.py"
check "agy locked launcher only treats priming as an exact invocation" \
  "grep -Fq 'sys.argv[1:] == [PRIME_SETTINGS_FLAG]' scripts/lib/agy_locked.py"
check "agy locked launcher is valid Python" \
  "python3 -m py_compile scripts/lib/agy_locked.py"
check "agy locked launcher forwards a bare positional prompt as --print (#390)" \
  "positional_prompt_parity_contract"
check "agy locked launcher hands agy-real --print for the onboarding command and passes subcommands through" \
  "positional_prompt_launcher_end_to_end"
check "agy locked launcher enforces saved scope, mode, identity and trusted priming" \
  "mode_aware_launcher_contract"
check "narrow Antigravity installs deploy verified launch policy and retry failures before completion" \
  "agy_policy_runtime_deployment_contract"
check "onboarding and web docs teach agy -p, the form that works without the wrapper" \
  "docs_use_print_flag_for_agy_prompts"
check "agents-only update does not fail on missing Bun when Codex is absent" \
  "grep -q 'not installed; Bun not installed either' scripts/lib/update.sh"
check "doctor checks for the agy alias" \
  "grep -q 'agent.alias.agy' scripts/lib/doctor.sh"

# 8. The shared e2e harness exists and self-tests clean (bd-47kjh.12).
check "agy e2e harness self-test passes" \
  "bash scripts/lib/agy_e2e_harness.sh --self-test >/dev/null 2>&1"

echo ""
echo "agy install contract: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
