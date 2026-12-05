#!/usr/bin/env bash
# ============================================================
# ACFS newproj - Create a new project with full ACFS tooling
# Creates a project with git, beads (br), Claude settings, and AGENTS.md
# Supports both CLI mode and interactive TUI wizard mode
# ============================================================

# Reviewed bootstrap is self-contained: no TUI initialization or configuration
# writes occur while planning. Python's standard library supplies JSON and
# no-follow, exclusive filesystem operations for the apply boundary.
newproj_reviewed_main() {
    if ! command -v python3 >/dev/null 2>&1; then
        printf '%s\n' 'Error: reviewed project bootstrap requires python3.' >&2
        return 1
    fi
    # Python reads its program from stdin; preserve the caller's terminal for
    # the explicit guided workflow instead of accepting a pipe as consent.
    # Replace this direct CLI process so PID-targeted termination reaches the
    # supervisor that owns the checkpoint and any detached tool process group.
    exec python3 -I - "$@" 3<&0 <<'ACFS_BOOTSTRAP_PY'
import argparse
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import selectors
import shutil
import signal
import stat
import subprocess
import sys
import time
import uuid

SCHEMA = "acfs.project-bootstrap.v1"
FEATURES = ("git", "beads", "readme", "gitignore", "agents", "starter", "ci", "prompt", "agent-mail")
PRESET = ("git", "readme", "gitignore", "agents", "starter", "ci", "prompt")
DIR_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
CANCELLATION_SIGNALS = (signal.SIGHUP, signal.SIGINT, signal.SIGTERM)
pending_signal = None
starting_tool = False


class BootstrapCancelled(KeyboardInterrupt):
    def __init__(self, signum):
        self.signum = signum


def cancel_bootstrap(signum, frame):
    global pending_signal
    pending_signal = signum
    # A repeated signal must not interrupt child-group termination or the
    # durable failure checkpoint. The command exits after this cleanup.
    for cancellation_signal in CANCELLATION_SIGNALS:
        signal.signal(cancellation_signal, signal.SIG_IGN)
    if not starting_tool:
        raise BootstrapCancelled(signum)


def canonical(value):
    return json.dumps(value, sort_keys=True, ensure_ascii=True, separators=(",", ":"))


def digest(value):
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def identity(info):
    return {"device": info.st_dev, "inode": info.st_ino}


def templates(name, stack, features):
    files = {}
    if stack == "python":
        command = ["python3", "-B", "-m", "unittest", "discover", "-s", "tests", "-v"]
        starter = {
            "src/__init__.py": "",
            "src/app.py": 'def greet(name: str) -> str:\n    """Return a greeting for a non-empty name."""\n    name = name.strip()\n    if not name:\n        raise ValueError("name must not be empty")\n    return f"Hello, {name}!"\n',
            "tests/test_app.py": 'import unittest\n\nfrom src.app import greet\n\n\nclass GreetingTests(unittest.TestCase):\n    def test_greeting(self):\n        self.assertEqual(greet("world"), "Hello, world!")\n\n    def test_whitespace(self):\n        self.assertEqual(greet("  Ada  "), "Hello, Ada!")\n\n    def test_empty_name(self):\n        with self.assertRaises(ValueError):\n            greet("  ")\n\n\nif __name__ == "__main__":\n    unittest.main()\n',
        }
    else:
        command = ["bun", "test"]
        starter = {
            "package.json": json.dumps({"name": name.lower(), "version": "0.1.0", "private": True, "type": "module", "scripts": {"test": "bun test"}}, indent=2) + "\n",
            "src/app.ts": 'export function greet(name: string): string {\n  const normalized = name.trim();\n  if (!normalized) throw new Error("name must not be empty");\n  return `Hello, ${normalized}!`;\n}\n',
            "tests/app.test.ts": 'import { expect, test } from "bun:test";\nimport { greet } from "../src/app";\n\ntest("greets a name", () => expect(greet("world")).toBe("Hello, world!"));\ntest("trims whitespace", () => expect(greet("  Ada  ")).toBe("Hello, Ada!"));\ntest("rejects empty names", () => expect(() => greet("  ")).toThrow());\n',
        }
    check = " ".join(command)
    if "starter" in features:
        files.update(starter)
    if "readme" in features:
        files["README.md"] = f"# {name}\n\nCreated from a reviewed ACFS bootstrap plan.\n\n" + (
            f"## Verify the starter\n\n```sh\n{check}\n```\n\nThe starter has no third-party dependencies. Install the {stack} runtime\nwith ACFS before running it; bootstrap does not install packages or call models.\n\n" if "starter" in features else ""
        ) + "## First change\n\nDescribe the first useful feature before asking an agent to implement it.\nReview the diff and run checks before committing. No remote is configured.\n"
    if "gitignore" in features:
        files[".gitignore"] = ".env\n.env.*\n!.env.example\n*.log\n__pycache__/\n*.pyc\n.venv/\nnode_modules/\ndist/\ncoverage/\n.claude/settings.local.json\n/.acfs/bootstrap-state.json\n/.acfs/bootstrap-state.tmp-*\n"
    if "agents" in features:
        files["AGENTS.md"] = f"# AGENTS.md — {name}\n\n## Working agreement\n\nRead the README and inspect existing code before editing.\nDo not delete files, overwrite user work, reset Git history, publish, or push\nwithout explicit permission. Never add credentials to code, prompts, or logs.\nDo not enable permission-bypass flags or change global agent settings.\nKeep changes small enough to review and report which checks actually ran.\n" + (
            f"\n## Verification\n\nRun `{check}` from the project root. Keep the starter checks passing.\n" if "starter" in features else ""
        ) + ("\nUse Bun for JavaScript/TypeScript; do not introduce npm/yarn/pnpm lockfiles.\n" if stack == "typescript" else "\nPrefer the Python standard library until a dependency is justified.\n")
    if "ci" in features:
        files["scripts/check.sh"] = '#!/usr/bin/env sh\nset -eu\ncd "$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"\nexec ' + check + '\n'
    if "prompt" in features:
        files["FIRST_AGENT_PROMPT.md"] = "# First agent task\n\n" + (
            "Read AGENTS.md and README.md, then inspect the starter code and tests.\n" if "agents" in features and "readme" in features else "Inspect the project files and any existing project policy before editing.\n"
        ) + (
            f"Run `{check}` and report the result without installing anything.\n" if "starter" in features else "Identify available checks and explain how to run them.\n"
        ) + "Ask me what useful feature to build next, propose one bounded change and\nits tests, and wait for my approval before changing code. Do not delete,\ncommit, push, invoke other agents, change authentication, or run network\ncommands. Never include credentials or machine-specific secrets in output.\n"
    if "beads" in features:
        if "AGENTS.md" in files:
            files["AGENTS.md"] += "\n## Coordination\n\nUse `br ready --json` to find work and `br update ID --status in_progress`\nto claim it. Create the first bead only after agreeing on its scope.\nUse `br close ID --reason \"Completed\"` after verification, and\n`br sync --flush-only` before reviewing and committing `.beads/` changes.\nDo not edit `.beads/*.jsonl` directly.\n"
        if "FIRST_AGENT_PROMPT.md" in files:
            files["FIRST_AGENT_PROMPT.md"] += "\nRead `br ready --json` before proposing work. Do not create or claim a bead\nuntil I approve the scope; an empty board is expected for a new project.\n"
    return files, [command] if "starter" in features else []


def mail_settings(value):
    """Validate destinations without reading credentials or contacting a server."""
    import ipaddress
    from urllib.parse import urlsplit
    if type(value) is not dict or set(value) != {"url", "token_env"}:
        raise ValueError("Agent Mail requires an explicit endpoint and optional token environment name")
    url, token_env = value["url"], value["token_env"]
    if type(url) is not str or not url.isascii() or any(c.isspace() or ord(c) < 32 or ord(c) == 127 for c in url):
        raise ValueError("invalid Agent Mail endpoint")
    parsed = urlsplit(url)
    if (parsed.scheme not in ("http", "https") or not parsed.hostname
            or parsed.username is not None or parsed.password is not None
            or parsed.query or parsed.fragment or "?" in url or "#" in url
            or any(c in url for c in ('\\', '$', '{', '}', '"', "'", '`'))
            or not re.fullmatch(r"/[A-Za-z0-9_./-]*/", parsed.path)):
        raise ValueError("Agent Mail endpoint must be an HTTP(S) URL ending in /, without credentials, query, or fragment")
    if parsed.port is not None and not 1 <= parsed.port <= 65535:
        raise ValueError("invalid Agent Mail port")
    try:
        loopback = ipaddress.ip_address(parsed.hostname).is_loopback
    except ValueError:
        loopback = False
    if parsed.scheme == "http" and not loopback:
        raise ValueError("unencrypted Agent Mail requires a literal loopback address; use HTTPS elsewhere")
    if token_env is not None and (type(token_env) is not str or not re.fullmatch(r"[A-Z_][A-Z0-9_]{0,127}", token_env)):
        raise ValueError("Agent Mail token environment name must contain uppercase letters, digits or underscores")
    if not loopback and token_env is None:
        raise ValueError("remote Agent Mail requires --agent-mail-token-env")
    return {"url": url, "token_env": token_env}


def mail_token(settings):
    name = settings["token_env"]
    if name is None:
        return None
    token = os.environ.get(name, "")
    if not token or len(token) > 8192 or not re.fullmatch(r"[!-~]+", token):
        raise ValueError("Agent Mail token environment variable is missing or invalid")
    return token


def ensure_mail_project(command, token):
    """Use Agent Mail's stateless JSON HTTP API, not shell/curl or proxy env."""
    import http.client
    import signal
    import ssl
    from urllib.parse import urlsplit

    def expired(signum, frame):
        raise TimeoutError("Agent Mail request deadline exceeded")

    parsed = urlsplit(command["url"])
    headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    if token is not None:
        headers["Authorization"] = "Bearer " + token
    body = canonical({"jsonrpc": "2.0", "id": "acfs-project", "method": "tools/call",
                      "params": {"name": "ensure_project", "arguments": command["arguments"]}})
    connection = (http.client.HTTPSConnection(parsed.hostname, parsed.port, timeout=5, context=ssl.create_default_context())
                  if parsed.scheme == "https" else http.client.HTTPConnection(parsed.hostname, parsed.port, timeout=5))
    # Socket timeouts alone do not stop a peer that sends one byte at a time.
    # This entrypoint is a Unix main process (the apply path already uses flock).
    previous = signal.signal(signal.SIGALRM, expired)
    signal.setitimer(signal.ITIMER_REAL, 10)
    try:
        connection.request("POST", parsed.path, body.encode("utf-8"), headers)
        response = connection.getresponse()
        if response.status != 200:
            # Do not follow redirects or echo untrusted bodies (which may contain tokens).
            raise ValueError("Agent Mail HTTP request failed (status " + str(response.status) + "); check the reviewed endpoint and authentication")
        if response.getheader("Content-Type", "").split(";", 1)[0].strip().lower() != "application/json":
            raise ValueError("Agent Mail endpoint must provide the stateless JSON API")
        data = response.read(65537)
        if len(data) > 65536:
            raise ValueError("Agent Mail response exceeds 64 KiB")
        try:
            envelope = json.loads(data, object_pairs_hook=unique_object)
            if (type(envelope) is not dict or envelope.get("jsonrpc") != "2.0"
                    or envelope.get("id") != "acfs-project" or "error" in envelope):
                raise ValueError()
            result = envelope["result"]
            if type(result) is not dict or result.get("isError", False) is not False:
                raise ValueError()
            structured = result.get("structuredContent")
            content = result.get("content", [])
            if type(content) is not list:
                raise ValueError()
            texts = [entry["text"] for entry in content if type(entry) is dict and entry.get("type") == "text"]
            if len(texts) > 1:
                raise ValueError()
            payload = json.loads(texts[0], object_pairs_hook=unique_object) if texts else structured
            if structured is not None and payload != structured:
                raise ValueError()
            if type(payload) is not dict or payload.get("human_key") != command["arguments"]["human_key"]:
                raise ValueError()
        except (KeyError, ValueError, TypeError, UnicodeError):
            raise ValueError("Agent Mail did not confirm registration of the reviewed project") from None
    except (OSError, http.client.HTTPException):
        raise ValueError("Agent Mail connection failed; check the service, TLS and authentication, then resume the same plan") from None
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, previous)
        connection.close()


def mail_bridge_source():
    """A project-local transport for clients without bearer-env interpolation."""
    return r'''#!/usr/bin/env python3
"""Forward Agent Mail MCP over stdio without storing bearer credentials.

Supports JSON and POST-response SSE notifications/results, with no redirects,
proxies, automatic replay, server-initiated requests, or background GET streams.
Launch with Python isolated mode; credentials are read only at process startup.
"""
import argparse
import http.client
import ipaddress
import json
import math
import os
import re
import signal
import ssl
import sys
from urllib.parse import urlsplit

MAX_BYTES = 8 * 1024 * 1024


class TransportError(Exception):
    pass


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise TransportError("invalid JSON-RPC message")
        result[key] = value
    return result


def invalid_constant(value):
    raise TransportError("invalid JSON-RPC message")


def finite_number(value):
    number = float(value)
    if not math.isfinite(number):
        raise TransportError("invalid JSON-RPC number")
    return number


def message_from(data):
    try:
        message = json.loads(data, object_pairs_hook=unique_object,
                             parse_constant=invalid_constant, parse_float=finite_number)
    except (ValueError, UnicodeError, RecursionError):
        raise TransportError("invalid JSON-RPC message") from None
    if type(message) is not dict or message.get("jsonrpc") != "2.0":
        raise TransportError("invalid JSON-RPC message")
    if "id" in message and type(message["id"]) not in (int, str):
        raise TransportError("invalid JSON-RPC request ID")
    if "method" in message:
        if (type(message["method"]) is not str or not message["method"]
                or "result" in message or "error" in message
                or ("params" in message and type(message["params"]) not in (dict, list))):
            raise TransportError("invalid JSON-RPC request")
    elif "id" not in message or ("result" in message) == ("error" in message):
        raise TransportError("invalid JSON-RPC response")
    if "error" in message:
        error = message["error"]
        if (type(error) is not dict or type(error.get("code")) is not int
                or type(error.get("message")) is not str):
            raise TransportError("invalid JSON-RPC error")
    return message


def emit(message):
    sys.stdout.write(json.dumps(message, ensure_ascii=True, allow_nan=False,
                                separators=(",", ":")) + "\n")
    sys.stdout.flush()


def connection_settings(url, token_env):
    # Keep this boundary aligned with newproj's mail_settings/mail_token.
    if not url.isascii() or any(c.isspace() or ord(c) < 32 or ord(c) == 127 for c in url):
        raise TransportError("invalid Agent Mail endpoint")
    try:
        parsed = urlsplit(url)
        if (parsed.scheme not in ("http", "https") or not parsed.hostname
                or parsed.username is not None or parsed.password is not None
                or parsed.query or parsed.fragment or "?" in url or "#" in url
                or any(c in url for c in ('\\', '$', '{', '}', '"', "'", '`'))
                or not re.fullmatch(r"/[A-Za-z0-9_./-]*/", parsed.path)
                or (parsed.port is not None and not 1 <= parsed.port <= 65535)):
            raise ValueError()
    except ValueError:
        raise TransportError("invalid Agent Mail endpoint") from None
    try:
        loopback = ipaddress.ip_address(parsed.hostname).is_loopback
    except ValueError:
        loopback = False
    if parsed.scheme == "http" and not loopback:
        raise TransportError("Agent Mail requires HTTPS outside literal loopback addresses")
    if token_env is not None and not re.fullmatch(r"[A-Z_][A-Z0-9_]{0,127}", token_env):
        raise TransportError("invalid Agent Mail token environment name")
    if not loopback and token_env is None:
        raise TransportError("remote Agent Mail requires an explicit token environment name")
    token = os.environ.get(token_env, "") if token_env else None
    if token is not None and (not token or len(token) > 8192 or not re.fullmatch(r"[!-~]+", token)):
        raise TransportError("Agent Mail token environment variable is missing or invalid")
    return parsed, token


class Bridge:
    def __init__(self, endpoint, token, timeout):
        self.endpoint = endpoint
        self.token = token
        self.timeout = timeout
        self.session = None
        self.protocol = None

    def accept_response(self, message, request, session):
        if ("method" in message or "id" not in message
                or type(message["id"]) is not type(request["id"])
                or message["id"] != request["id"]):
            raise TransportError("Agent Mail returned a mismatched response")
        if request["method"] == "initialize" and "result" in message:
            result = message["result"]
            version = result.get("protocolVersion") if type(result) is dict else None
            if type(version) is not str or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", version):
                raise TransportError("Agent Mail returned an invalid protocol version")
            if session is not None and (not session or len(session) > 1024
                                        or not re.fullmatch(r"[!-~]+", session)):
                raise TransportError("Agent Mail returned an invalid session ID")
            self.protocol = version
            self.session = session
        emit(message)

    def read_sse(self, response, request, session):
        total, data, event = 0, [], ""
        while True:
            line = response.readline(MAX_BYTES - total + 1)
            total += len(line)
            if total > MAX_BYTES:
                raise TransportError("Agent Mail response exceeds 8 MiB")
            if not line:
                raise TransportError("Agent Mail response stream ended before its result; reconnect before retrying")
            try:
                line = line.decode("utf-8").rstrip("\r\n")
            except UnicodeError:
                raise TransportError("invalid Agent Mail event stream") from None
            if not line:
                payload = "\n".join(data)
                if payload:
                    if event not in ("", "message"):
                        raise TransportError("unsupported Agent Mail event stream")
                    message = message_from(payload)
                    if "method" in message:
                        if "id" in message:
                            raise TransportError("Agent Mail bridge does not support server-initiated requests")
                        emit(message)
                    else:
                        self.accept_response(message, request, session)
                        return
                data, event = [], ""
            elif not line.startswith(":"):
                field, _, value = line.partition(":")
                if value.startswith(" "):
                    value = value[1:]
                if field == "data":
                    data.append(value)
                elif field == "event":
                    event = value

    def exchange(self, message):
        def expired(signum, frame):
            raise TransportError("Agent Mail request deadline exceeded; reconnect before retrying")

        request = "method" in message and "id" in message
        if message.get("method") == "initialize":
            self.session, self.protocol = None, None
        headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
        if self.token is not None:
            headers["Authorization"] = "Bearer " + self.token
        if self.session is not None:
            headers["MCP-Session-Id"] = self.session
        if self.protocol is not None:
            headers["MCP-Protocol-Version"] = self.protocol
        endpoint = self.endpoint
        connection = None
        previous = signal.signal(signal.SIGALRM, expired)
        signal.setitimer(signal.ITIMER_REAL, self.timeout)
        try:
            # Trust-store loading can block too, so it belongs inside the same
            # absolute deadline as DNS, connect, headers and response reads.
            connection = (http.client.HTTPSConnection(endpoint.hostname, endpoint.port,
                          timeout=min(self.timeout, 10), context=ssl.create_default_context())
                          if endpoint.scheme == "https" else http.client.HTTPConnection(
                              endpoint.hostname, endpoint.port, timeout=min(self.timeout, 10)))
            body = json.dumps(message, ensure_ascii=True, allow_nan=False,
                              separators=(",", ":")).encode("utf-8")
            connection.request("POST", endpoint.path, body, headers)
            response = connection.getresponse()
            if not request and response.status == 202:
                return
            if response.status != 200 or not request:
                raise TransportError("Agent Mail HTTP request failed (status " + str(response.status)
                                     + "); check the endpoint, session and authentication")
            content_type = response.getheader("Content-Type", "").split(";", 1)[0].strip().lower()
            session = response.getheader("MCP-Session-Id")
            if content_type == "application/json":
                data = response.read(MAX_BYTES + 1)
                if len(data) > MAX_BYTES:
                    raise TransportError("Agent Mail response exceeds 8 MiB")
                self.accept_response(message_from(data), message, session)
            elif content_type == "text/event-stream":
                self.read_sse(response, message, session)
            else:
                raise TransportError("Agent Mail returned an unsupported response type")
        except (OSError, http.client.HTTPException):
            raise TransportError("Agent Mail connection failed; check the service, TLS and authentication") from None
        finally:
            signal.setitimer(signal.ITIMER_REAL, 0)
            signal.signal(signal.SIGALRM, previous)
            if connection is not None:
                connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", required=True)
    parser.add_argument("--token-env")
    parser.add_argument("--timeout-seconds", type=float, default=30,
                        help="absolute deadline per HTTP request (default: 30; maximum: 120)")
    args = parser.parse_args()
    try:
        if not math.isfinite(args.timeout_seconds) or not 0 < args.timeout_seconds <= 120:
            raise TransportError("invalid Agent Mail request deadline")
        endpoint, token = connection_settings(args.url, args.token_env)
        bridge = Bridge(endpoint, token, args.timeout_seconds)
        while True:
            raw = sys.stdin.buffer.readline(MAX_BYTES + 1)
            if not raw:
                return 0
            if len(raw) > MAX_BYTES:
                raise TransportError("Agent Mail input exceeds 8 MiB")
            message = message_from(raw)
            try:
                bridge.exchange(message)
            except TransportError as error:
                if "method" in message and "id" in message:
                    emit({"jsonrpc": "2.0", "id": message["id"],
                          "error": {"code": -32000, "message": str(error)}})
                raise
    except TransportError as error:
        print("Agent Mail bridge: " + str(error), file=sys.stderr)
        return 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(1)
'''


MAIL_CLIENTS = ("claude", "codex", "agy", "gemini")


def mail_clients(value):
    """Canonical, explicit selection; never infer installed clients from PATH."""
    if (type(value) is not list or not value
            or any(type(client) is not str or client not in MAIL_CLIENTS for client in value)
            or len(set(value)) != len(value)):
        raise ValueError("Agent Mail clients must be a non-empty, unique selection of claude,codex,agy,gemini")
    return [client for client in MAIL_CLIENTS if client in value]


def mail_client_files(settings, clients, has_policy, directory):
    """Render native project configuration, not global activation or shell commands."""
    files = {}
    connection_files = []
    instructions = ["## Connect the selected clients\n\n",
                    "Start each client from this project root after reviewing its configuration.\n",
                    "Keep the selected token variable in the launching terminal's environment.\n",
                    "Approve project trust and MCP connections yourself; bootstrap does not\n",
                    "approve tools, change sandbox settings, log in, or launch a model.\n\n"]
    headers = ({"Authorization": "Bearer ${" + settings["token_env"] + "}"}
               if settings["token_env"] else {})
    if "claude" in clients:
        server = {"type": "http", "url": settings["url"]}
        if headers:
            server["headers"] = headers
        files[".mcp.json"] = json.dumps({"mcpServers": {"mcp-agent-mail": server}}, indent=2) + "\n"
        connection_files.append(".mcp.json")
        if has_policy:
            files["CLAUDE.md"] = "@AGENTS.md\n"
        instructions.append("### Claude Code\n\nRun `claude`, approve the project-local `.mcp.json`, and use `/mcp` to\nconfirm `mcp-agent-mail` connected. ")
        instructions.append("`CLAUDE.md` imports the shared `AGENTS.md`;\ncheck `/context` to verify the instructions loaded.\n\n" if has_policy else "Read the project policy before starting work.\n\n")
    if "codex" in clients:
        # The validated endpoint and environment name are ASCII. JSON basic
        # string escaping is also valid TOML for this restricted input domain.
        content = "[mcp_servers.mcp-agent-mail]\nurl = " + json.dumps(settings["url"]) + "\n"
        if settings["token_env"]:
            content += "bearer_token_env_var = " + json.dumps(settings["token_env"]) + "\n"
        files[".codex/config.toml"] = content
        connection_files.append(".codex/config.toml")
        instructions.append("### Codex\n\nRun `codex` and explicitly trust this project after review. Codex loads\n`.codex/config.toml` only for trusted projects. Use `/mcp` to verify\n`mcp-agent-mail`; `codex mcp list` inspects configuration, not server health.\n")
        if has_policy:
            instructions.append("Codex reads the shared `AGENTS.md` from the project.\n")
        instructions.append("Do not use `codex mcp add` for this setup: it can change user configuration.\n\n")
    if "agy" in clients:
        # Antigravity uses workspace MCP configuration, not Gemini settings.
        # Its native HTTP headers do not expand ambient environment variables.
        # Keep credentials in the launching process and bridge only when needed.
        if settings["token_env"]:
            bridge = ".agents/agent_mail_mcp.py"
            files[bridge] = mail_bridge_source()
            connection_files.append(bridge)
            server = {"command": "python3", "args": [
                "-I", str(Path(directory) / bridge), "--url", settings["url"],
                "--token-env", settings["token_env"]]}
        else:
            server = {"serverUrl": settings["url"]}
        files[".agents/mcp_config.json"] = json.dumps(
            {"mcpServers": {"mcp-agent-mail": server}}, indent=2) + "\n"
        connection_files.append(".agents/mcp_config.json")
        instructions.append("### Antigravity CLI\n\nRun `command agy` from this project root, review the workspace connection\nfrom `.agents/mcp_config.json`, and use `/mcp` to check `mcp-agent-mail`.\nBootstrap does not grant MCP permissions or launch Antigravity.\n")
        if settings["token_env"]:
            instructions.append("The project-local Python 3 transport reads the selected token variable\nonly when Antigravity starts it. It connects to the existing HTTP service;\nit does not start another Agent Mail server or write credentials to disk.\n")
        if has_policy:
            instructions.append("Read the shared `AGENTS.md` and `AGENT_MAIL.md` before starting work.\n")
        instructions.append("Antigravity must already be installed; selecting it does not install it.\n\n")
    if "gemini" in clients:
        server = {"httpUrl": settings["url"], "trust": False}
        if headers:
            server["headers"] = headers
        config = {"mcpServers": {"mcp-agent-mail": server}}
        if has_policy:
            # Retain Gemini's native instruction discovery as well as AGENTS.
            config["context"] = {"fileName": ["AGENTS.md", "GEMINI.md"]}
        files[".gemini/settings.json"] = json.dumps(config, indent=2) + "\n"
        connection_files.append(".gemini/settings.json")
        instructions.append("### Gemini CLI\n\nRun `gemini`, review project trust, and use `/mcp` to verify the HTTP\nconnection from `.gemini/settings.json`. Tool confirmations remain enabled.\n")
        if has_policy:
            instructions.append("Use `/memory show` to confirm the shared `AGENTS.md` instructions loaded.\n")
        instructions.append("Gemini is optional; selecting its configuration does not install it.\n\n")
    return files, connection_files, "".join(instructions)


def github_settings(value):
    if type(value) is not dict or set(value) != {"repository", "visibility"}:
        raise ValueError("GitHub requires an explicit visibility and --github-repo OWNER/REPO")
    repository, visibility = value["repository"], value["visibility"]
    if (type(repository) is not str
            or not re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?/[A-Za-z0-9_.-]{1,100}", repository)
            or repository.split("/")[1] in (".", "..") or repository.endswith(".git")):
        raise ValueError("--github-repo must be OWNER/REPO on github.com, without a URL or .git suffix")
    if visibility not in ("private", "public"):
        raise ValueError("GitHub visibility must be explicitly private or public")
    return {"repository": repository, "visibility": visibility}


def ru_settings(value):
    if type(value) is not dict or set(value) != {"config_dir", "state_dir"}:
        raise ValueError("invalid repo_updater destinations")
    for directory in value.values():
        if (type(directory) is not str or not directory.startswith("/") or directory == "/"
                or str(Path(directory)) != directory or ".." in Path(directory).parts
                or any(ord(c) < 32 or ord(c) == 127 for c in directory)):
            raise ValueError("repo_updater destinations must be canonical absolute directories")
    return dict(value)


def selected_ru_settings():
    # Freeze user-config destinations in the reviewed plan, never at apply time.
    def destination(override, xdg, fallback):
        base = os.environ.get(override)
        if not base:
            base = str(Path(os.environ.get(xdg) or str(Path.home() / fallback)) / "ru")
        expanded = Path(base).expanduser()
        if not expanded.is_absolute():
            raise ValueError(override + " / " + xdg + " must be absolute when selecting --ru")
        return str(expanded.resolve())
    return ru_settings({"config_dir": destination("RU_CONFIG_DIR", "XDG_CONFIG_HOME", ".config"),
                        "state_dir": destination("RU_STATE_DIR", "XDG_STATE_HOME", ".local/state")})


def make_plan(name, directory, stack, features, target, agent_mail=None, agent_mail_clients=None,
              github=None, repo_updater=None):
    if not isinstance(name, str) or not re.fullmatch(r"[A-Za-z][A-Za-z0-9_-]{0,63}", name):
        raise ValueError("project name must start with a letter and contain at most 64 letters, digits, _ or -")
    if stack not in ("python", "typescript"):
        raise ValueError("stack must be python or typescript")
    if not isinstance(features, list) or not features or any(type(f) is not str or f not in FEATURES for f in features):
        raise ValueError("select an explicit preset or a non-empty --with feature list")
    if len(set(features)) != len(features):
        raise ValueError("features must not contain duplicates")
    features = [f for f in FEATURES if f in features]
    if "beads" in features and "git" not in features:
        raise ValueError("beads requires explicitly selecting git too")
    if "ci" in features and "starter" not in features:
        raise ValueError("ci requires explicitly selecting starter too")
    if ("agent-mail" in features) != (agent_mail is not None):
        raise ValueError("select Agent Mail with --agent-mail URL; do not supply connection options without selecting it")
    if agent_mail is not None:
        agent_mail = mail_settings(agent_mail)
    if agent_mail_clients is not None:
        if agent_mail is None:
            raise ValueError("--agent-mail-clients requires --agent-mail URL")
        agent_mail_clients = mail_clients(agent_mail_clients)
    if github is not None:
        github = github_settings(github)
        if "git" not in features:
            raise ValueError("GitHub publication requires explicitly selecting git too")
    if repo_updater is not None:
        if github is None:
            raise ValueError("--ru requires --github and --github-repo")
        repo_updater = ru_settings(repo_updater)
    if not isinstance(directory, str) or not directory.startswith("/") or any(ord(c) < 32 for c in directory):
        raise ValueError("project directory must be an absolute path without control characters")
    if str(Path(directory)) != directory or ".." in Path(directory).parts or directory == "/":
        raise ValueError("project directory must be canonical, not a filesystem root")
    if type(target) is not dict or set(target) != {"parent", "directory"}:
        raise ValueError("invalid target snapshot")
    for item in (target["parent"], target["directory"]):
        if item is not None and (type(item) is not dict or set(item) != {"device", "inode"} or any(type(v) is not int or v < 0 for v in item.values())):
            raise ValueError("invalid target identity")
    if target["parent"] is None:
        raise ValueError("missing parent identity")
    files, checks = templates(name, stack, features)
    if agent_mail is not None:
        if agent_mail_clients is None:
            server = {"type": "http", "url": agent_mail["url"]}
            if agent_mail["token_env"]:
                server["headers"] = {"Authorization": "Bearer ${" + agent_mail["token_env"] + "}"}
            files[".mcp.json"] = json.dumps({"mcpServers": {"mcp-agent-mail": server}}, indent=2) + "\n"
            # Keep machine-specific connection details out of commits even when
            # gitignore was not otherwise selected. No credential values are stored.
            files[".gitignore"] = files.get(".gitignore", "") + "/.mcp.json\n"
            connection_instructions = (
                "The project-local `.mcp.json` connects Claude Code after you approve its MCP\n"
                "server prompt. Other clients need their own reviewed connection configuration.\n\n")
        else:
            client_files, connection_files, connection_instructions = mail_client_files(
                agent_mail, agent_mail_clients, "AGENTS.md" in files, directory)
            files.update(client_files)
            files[".gitignore"] = files.get(".gitignore", "") + "".join(
                "/" + path + "\n" for path in connection_files)
        files["AGENT_MAIL.md"] = (
            "# Project coordination with Agent Mail\n\n"
            "Bootstrap registers this project's canonical absolute path with the reviewed\n"
            "Agent Mail service. It does not create a shared agent identity or launch agents.\n"
            + connection_instructions
            + ("Export `" + agent_mail["token_env"] + "` in the terminal that launches the client.\n"
               "Never paste its value into files, commands recorded in history, or prompts.\n\n" if agent_mail["token_env"] else "")
            + "## Every agent session\n\n"
            "1. Read project policy. Use the absolute project root as `project_key`.\n"
            "2. Call `register_agent` with that key and your actual program/model. Let the\n"
            "   server generate a unique name; retain its registration token privately.\n"
            "   Do not share identities or put registration tokens in repository files.\n"
            "3. Call `fetch_inbox` for that identity and check for coordination messages.\n"
            "4. After the human approves the task, reserve only the files needed with\n"
            "   `file_reservation_paths`. Respect conflicts; do not force takeover.\n"
            "5. Use the Bead ID as the message `thread_id` when Beads is enabled. Report\n"
            "   progress and verification, then release reservations when finished.\n\n"
            "Registration tokens belong only in the MCP client's private state. The\n"
            "initial session registration and inbox check are allowed; sending messages,\n"
            "reserving files, or editing code still requires an approved work scope.\n"
        )
        if "AGENTS.md" in files:
            files["AGENTS.md"] += "\n## Agent Mail\n\nRead AGENT_MAIL.md and register a distinct identity for each agent session.\n"
        if "FIRST_AGENT_PROMPT.md" in files:
            files["FIRST_AGENT_PROMPT.md"] += "\nAgent Mail exception to the network restriction above: read AGENT_MAIL.md,\nregister this session through the configured MCP server, and check its inbox.\nDo not send messages or reserve files until the task scope is approved.\n"
    if github is not None:
        url = "https://github.com/" + github["repository"]
        if "README.md" in files:
            files["README.md"] = files["README.md"].replace(
                "No remote is configured.", "The reviewed bootstrap publishes the initial files to\n"
                + url + " (" + github["visibility"] + ") on branch `main`.\n"
                "This authorization covers initial publication only; future pushes require permission.")
        # Even a minimal --with selection keeps recovery state out of future commits.
        ignores = files.get(".gitignore", "")
        for path in ("/.acfs/bootstrap-state.json", "/.acfs/bootstrap-state.tmp-*"):
            if path not in ignores.splitlines():
                ignores += path + "\n"
        files[".gitignore"] = ignores
    plan = {
        "schema": SCHEMA,
        "project": {"name": name, "directory": directory, "stack": stack},
        "features": features,
        "target": target,
        "files": [{"path": path, "content": content, "sha256": digest(content), "mode": "0755" if path == "scripts/check.sh" else "0644"} for path, content in sorted(files.items())],
        "commands": ([{"id": "git-init", "argv": ["git", "init", "--template=", "--initial-branch=main", "."], "writes": [".git/"]}] if "git" in features else []) + ([{"id": "beads-init", "argv": ["br", "init"], "verify_argv": ["br", "ready", "--json"], "writes": [".beads/"]}] if "beads" in features else []),
        "state_file": ".acfs/bootstrap-state.json",
        "verification_commands": checks,
        "effects": {"network": False, "model_calls": False, "global_settings": False, "commit": False, "push": False},
    }
    if agent_mail is not None:
        plan["agent_mail"] = agent_mail
        plan["effects"]["network"] = True
        plan["commands"].append({"id": "agent-mail-project", "transport": "agent-mail-http",
                                 "url": agent_mail["url"], "token_env": agent_mail["token_env"],
                                 "tool": "ensure_project", "arguments": {"human_key": directory},
                                 "writes": ["Agent Mail project namespace on the reviewed service"]})
    if agent_mail_clients is not None:
        plan["agent_mail_clients"] = agent_mail_clients
    if github is not None:
        plan["github"] = github
        private_files = {".mcp.json", ".claude/settings.json", ".claude/settings.local.json",
                         ".codex/config.toml", ".gemini/settings.json",
                         ".agents/mcp_config.json", ".agents/agent_mail_mcp.py"}
        publication_files = sorted(set(files) - private_files)
        plan["publication"] = {
            "url": url, "remote": "origin", "branch": "main", "files": publication_files,
            "excluded_files": sorted(set(files) & private_files),
            "commit_identity": "authenticated GitHub login and its GitHub noreply email",
            "scope": "one initial commit of these exact planned files; no later commits, tags or force push",
        }
        plan["effects"].update({"network": True, "commit": True, "push": True,
                                "github_repository": "create " + github["visibility"] + " " + github["repository"]})
        plan["commands"].extend([
            {"id": "github-commit", "transport": "git-plumbing", "files": publication_files,
             "writes": [".git/objects/", ".git/index", ".git/refs/heads/main"]},
            {"id": "github-create", "transport": "github-cli", "repository": github["repository"],
             "visibility": github["visibility"], "writes": [url]},
            {"id": "github-push", "transport": "git", "destination": url + ".git",
             "refspec": "RECORDED_INITIAL_COMMIT:refs/heads/main", "force": False,
             "writes": [".git/config (origin)", url + "/tree/main"]},
        ])
    if repo_updater is not None:
        if any(Path(path).is_relative_to(Path(directory)) for path in repo_updater.values()):
            raise ValueError("repo_updater configuration and state must be outside the new project")
        plan["repo_updater"] = repo_updater
        plan["effects"]["global_settings"] = True
        plan["commands"].append({
            "id": "ru-register", "argv": ["ru", "add", "--non-interactive"]
            + (["--private"] if github["visibility"] == "private" else []) + [github["repository"]],
            "verify_argv": ["ru", "list", "--" + github["visibility"], "--json"],
            "environment": {"RU_CONFIG_DIR": repo_updater["config_dir"], "RU_STATE_DIR": repo_updater["state_dir"]},
            "writes": [repo_updater["config_dir"] + "/ (config and repos.d/)", repo_updater["state_dir"] + "/ (state and logs)"],
            "note": "Register repository identity only; ru sync uses its existing projects directory and layout. No sync runs here.",
        })
    plan["plan_id"] = digest(canonical(plan))
    return plan


def open_directory(path):
    # Walk without following symlinks, including ancestor components.
    fd = os.open("/", DIR_FLAGS)
    try:
        for part in Path(path).parts[1:]:
            next_fd = os.open(part, DIR_FLAGS, dir_fd=fd)
            os.close(fd)
            fd = next_fd
        return fd
    except BaseException:
        os.close(fd)
        raise


class ProjectLocationChanged(ValueError):
    pass


def check_project_location(directory, parent, root):
    # Held descriptors protect writes to the original objects, but do not
    # prove that the reviewed path still names them after another command.
    # Rewalk without links before further effects and before claiming success.
    visible_parent = visible_root = None
    message = "project directory moved, was replaced, or is no longer accessible; restore its reviewed location before resuming"
    try:
        visible_parent = open_directory(str(Path(directory).parent))
        visible_root = os.open(Path(directory).name, DIR_FLAGS, dir_fd=visible_parent)
        if (identity(os.fstat(visible_parent)) != identity(os.fstat(parent))
                or identity(os.fstat(visible_root)) != identity(os.fstat(root))):
            raise ProjectLocationChanged(message)
    except OSError:
        raise ProjectLocationChanged(message) from None
    finally:
        if visible_root is not None:
            os.close(visible_root)
        if visible_parent is not None:
            os.close(visible_parent)


def target_snapshot(directory):
    parent = open_directory(str(Path(directory).parent))
    try:
        try:
            target = os.open(Path(directory).name, DIR_FLAGS, dir_fd=parent)
        except FileNotFoundError:
            current = None
        else:
            try:
                if os.listdir(target):
                    raise ValueError("project directory is not empty; choose a new directory")
                current = identity(os.fstat(target))
            finally:
                os.close(target)
        return {"parent": identity(os.fstat(parent)), "directory": current}
    finally:
        os.close(parent)


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate JSON field in plan")
        result[key] = value
    return result


def read_plan(path):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "r", encoding="utf-8") as stream:
        if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
            raise ValueError("plan must be a regular JSON file")
        text = stream.read(1024 * 1024 + 1)
    if len(text) > 1024 * 1024:
        raise ValueError("plan exceeds 1 MiB")
    value = json.loads(text, object_pairs_hook=unique_object)
    if type(value) is not dict or type(value.get("project")) is not dict:
        raise ValueError("invalid bootstrap plan")
    project = value["project"]
    expected = make_plan(project.get("name"), project.get("directory"), project.get("stack"), value.get("features"), value.get("target"), value.get("agent_mail"), value.get("agent_mail_clients"), value.get("github"), value.get("repo_updater"))
    if value != expected:
        raise ValueError("plan differs from this ACFS version's templates; regenerate and review it")
    return value


@contextmanager
def staged_file(directory_fd, content, mode):
    name = "bootstrap-state.tmp-" + uuid.uuid4().hex
    fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=directory_fd)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            stream.write(content)
            stream.flush()
            os.fchmod(stream.fileno(), mode)
            os.fsync(stream.fileno())
        yield name
    finally:
        try:
            os.unlink(name, dir_fd=directory_fd)
        except FileNotFoundError:
            pass  # save_state moved the completed file into place.


def write_new(directory_fd, name, content, mode, *, staging_dir=None):
    staging_dir = directory_fd if staging_dir is None else staging_dir
    with staged_file(staging_dir, content, mode) as temporary:
        # Publish only complete bytes. Unlike rename, link refuses to replace
        # a user file that appeared while the content was being written.
        os.link(temporary, name, src_dir_fd=staging_dir, dst_dir_fd=directory_fd, follow_symlinks=False)


def read_regular(directory_fd, name, limit=1024 * 1024):
    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory_fd)
    with os.fdopen(fd, "rb") as stream:
        if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
            raise ValueError("bootstrap input must be a regular file: " + name)
        data = stream.read(limit + 1)
        if len(data) > limit:
            raise ValueError("bootstrap input is too large: " + name)
        return data


def file_parent(root, path, create=False):
    fd = os.dup(root)
    try:
        for part in path.split("/")[:-1]:
            if create:
                try:
                    os.mkdir(part, 0o755, dir_fd=fd)
                except FileExistsError:
                    pass
            next_fd = os.open(part, DIR_FLAGS, dir_fd=fd)
            os.close(fd)
            fd = next_fd
        return fd
    except BaseException:
        os.close(fd)
        raise


def check_existing_files(root, plan):
    # Check the complete selection before writing any missing file. A resume
    # must never overwrite edits made while the bootstrap was interrupted.
    for entry in plan["files"]:
        try:
            parent = file_parent(root, entry["path"])
        except FileNotFoundError:
            continue
        try:
            try:
                data = read_regular(parent, entry["path"].split("/")[-1])
            except FileNotFoundError:
                continue
            if data != entry["content"].encode("utf-8"):
                raise ValueError("planned file was edited; refusing to overwrite: " + entry["path"])
        finally:
            os.close(parent)


def check_tool_tree(root, name):
    # git/br may traverse their own metadata: reject pre-existing links and
    # special files there rather than letting a resume redirect their writes.
    try:
        fd = os.open(name, DIR_FLAGS, dir_fd=root)
    except FileNotFoundError:
        return False
    try:
        for child in os.listdir(fd):
            info = os.stat(child, dir_fd=fd, follow_symlinks=False)
            if stat.S_ISDIR(info.st_mode):
                check_tool_tree(fd, child)
            elif not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                raise ValueError("unsafe tool metadata; review it before resuming")
        return True
    finally:
        os.close(fd)


def save_state(state_dir, state):
    with staged_file(state_dir, canonical(state) + "\n", 0o600) as temporary:
        os.replace(temporary, "bootstrap-state.json", src_dir_fd=state_dir, dst_dir_fd=state_dir)
    os.fsync(state_dir)


def capture_tool(executable, arguments, env, *, data=None, cwd=None, check=True):
    global starting_tool
    # All argv are fixed by regenerated templates, never evaluated as shell.
    process = None
    try:
        # Defer a cancellation only until Popen gives us the child's identity;
        # otherwise a signal in the spawn window can orphan a mutating tool.
        starting_tool = True
        try:
            process = subprocess.Popen([executable, *arguments], env=env, cwd=cwd,
                                       stdin=subprocess.PIPE if data is not None else subprocess.DEVNULL,
                                       stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True)
        finally:
            starting_tool = False
        if pending_signal is not None:
            raise BootstrapCancelled(pending_signal)
        # communicate() buffers everything before returning, so a noisy tool
        # could exhaust the VPS before its response-size check or deadline.
        # Pump input and output together: Git can write before reading all its
        # input, and either pipe can otherwise deadlock a sequential writer.
        # stderr deliberately remains a non-buffering private sink.
        output = bytearray()
        response_limit = 1024 * 1024
        deadline = time.monotonic() + 30
        pending_input = memoryview(data if data is not None else b"")
        with selectors.DefaultSelector() as streams:
            os.set_blocking(process.stdout.fileno(), False)
            streams.register(process.stdout, selectors.EVENT_READ)
            if process.stdin is not None:
                if pending_input:
                    os.set_blocking(process.stdin.fileno(), False)
                    streams.register(process.stdin, selectors.EVENT_WRITE)
                else:
                    process.stdin.close()
            while streams.get_map():
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise subprocess.TimeoutExpired(process.args, 30)
                for key, _ in streams.select(remaining):
                    if key.fileobj is process.stdin:
                        try:
                            written = os.write(key.fd, pending_input[:65536])
                            pending_input = pending_input[written:]
                        except BlockingIOError:
                            continue
                        except BrokenPipeError:
                            # Match communicate(): an early stdin close is
                            # judged by the tool's exit status and response.
                            pending_input = pending_input[:0]
                        if not pending_input:
                            streams.unregister(key.fileobj)
                            key.fileobj.close()
                    else:
                        try:
                            chunk = os.read(key.fd, min(65536, response_limit + 1 - len(output)))
                        except BlockingIOError:
                            continue
                        if not chunk:
                            streams.unregister(key.fileobj)
                            key.fileobj.close()
                            continue
                        output.extend(chunk)
                        if len(output) > response_limit:
                            raise ValueError(Path(executable).name + " response exceeds 1 MiB")
            # Closing stdout is not completion: the same absolute deadline
            # also bounds a tool that keeps running after closing its pipes.
            try:
                process.wait(timeout=max(0, deadline - time.monotonic()))
            except subprocess.TimeoutExpired:
                raise subprocess.TimeoutExpired(process.args, 30) from None
        # A failed leader can leave descendants whose stdio is redirected.
        # Raise inside the cleanup boundary so they cannot keep mutating the
        # retained project after the failure checkpoint is published.
        if check and process.returncode:
            raise ValueError(f"{Path(executable).name} failed (exit {process.returncode}); partial project retained")
    except BaseException:
        if process is not None:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()
        if pending_signal is not None:
            raise BootstrapCancelled(pending_signal) from None
        raise
    finally:
        if process is not None:
            for stream in (process.stdin, process.stdout):
                if stream is not None:
                    stream.close()
    return process.returncode, bytes(output)


def run_tool(executable, arguments, env):
    capture_tool(executable, arguments, env)


def tool_environment():
    env = {k: v for k, v in os.environ.items() if not k.startswith(("GIT_", "BEADS_", "BR_"))
           and k not in ("BD_DB", "BD_DATABASE", "GH_REPO", "GH_DEBUG", "GH_FORCE_TTY", "GH_HTTP_UNIX_SOCKET")}
    env.update({"GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull,
                "GIT_CONFIG_SYSTEM": os.devnull, "GIT_TERMINAL_PROMPT": "0", "GIT_NO_REPLACE_OBJECTS": "1",
                "GH_HOST": "github.com", "GH_PROMPT_DISABLED": "1"})
    return env


def resolve_tools(plan, state):
    completed = state["completed_commands"] if state else []
    required = set()
    for command in plan["commands"]:
        if command["id"] in completed:
            continue
        if command["id"].startswith("github-") or command["id"] == "ru-register":
            required.update(("git", "gh"))
        if "argv" in command:
            required.add(command["argv"][0])
    executables = {}
    for name in sorted(required):
        executable = shutil.which(name)
        if not executable:
            raise ValueError("required executable is missing: " + name)
        executables[name] = os.path.abspath(executable)
    if "ru-register" not in completed and "repo_updater" in plan:
        check_ru_destinations(plan)
    return executables


def check_ru_destinations(plan):
    # ru writes these conventional paths itself. Reject changed symlinks and
    # special/hardlinked files before handing the reviewed destinations to it.
    settings = plan["repo_updater"]
    for directory in (settings["config_dir"], settings["config_dir"] + "/repos.d",
                      settings["state_dir"], settings["state_dir"] + "/logs"):
        try:
            fd = open_directory(directory)
        except FileNotFoundError:
            continue
        os.close(fd)
    for path in (settings["config_dir"] + "/config", settings["config_dir"] + "/repos.d/public.txt",
                 settings["config_dir"] + "/repos.d/private.txt"):
        try:
            parent = open_directory(str(Path(path).parent))
        except FileNotFoundError:
            continue
        try:
            try:
                info = os.stat(Path(path).name, dir_fd=parent, follow_symlinks=False)
            except FileNotFoundError:
                continue
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                raise ValueError("unsafe repo_updater configuration; review its files before applying")
        finally:
            os.close(parent)


def github_request(executables, env, endpoint, *arguments):
    code, raw = capture_tool(executables["gh"],
                             ["api", "--hostname", "github.com", "--include", endpoint, *arguments], env, check=False)
    header, separator, body = raw.replace(b"\r\n", b"\n").partition(b"\n\n")
    match = re.match(rb"HTTP/[0-9.]+ ([0-9]{3})(?: |\n|$)", header)
    if not separator or not match:
        raise ValueError("GitHub did not return an HTTP status; check authentication and connectivity, then retry")
    status = int(match[1])
    if code and status < 400:
        raise ValueError("GitHub request failed before its result could be confirmed")
    return status, body


def repository_identity(raw, plan):
    try:
        value = json.loads(raw, object_pairs_hook=unique_object)
        if (type(value) is not dict or type(value.get("id")) is not int or value["id"] <= 0
                or type(value.get("full_name")) is not str
                or value["full_name"].lower() != plan["github"]["repository"].lower()
                or value.get("visibility") != plan["github"]["visibility"]
                or type(value.get("private")) is not bool
                or value["private"] != (plan["github"]["visibility"] == "private")):
            raise ValueError()
        return value["id"]
    except (ValueError, TypeError, UnicodeError):
        raise ValueError("GitHub repository identity or visibility differs from the reviewed plan") from None


def check_git_configuration(root, plan, executables, env):
    if not check_tool_tree(root, ".git"):
        raise ValueError("Git metadata is missing; review the partial project")
    git_dir = os.open(".git", DIR_FLAGS, dir_fd=root)
    try:
        config = read_regular(git_dir, "config")
        for path in ("commondir", "objects/info/alternates", "objects/info/http-alternates", "info/grafts", "shallow"):
            try:
                os.stat(path, dir_fd=git_dir, follow_symlinks=False)
            except FileNotFoundError:
                continue
            raise ValueError("Git metadata changed; refusing repository indirection on resume")
        try:
            hooks = os.open("hooks", DIR_FLAGS, dir_fd=git_dir)
        except FileNotFoundError:
            pass
        else:
            try:
                if os.listdir(hooks):
                    raise ValueError("Git hooks were added; review them before resuming publication")
            finally:
                os.close(hooks)
    finally:
        os.close(git_dir)
    # Parse data without loading target-repository includes, aliases or helpers.
    _, raw = capture_tool(executables["git"], ["config", "--file", "-", "--no-includes", "--null", "--list"],
                          env, data=config, cwd="/")
    url = plan["publication"]["url"] + ".git"
    allowed = {"core.repositoryformatversion": {"0"}, "core.filemode": {"true", "false"},
               "core.bare": {"false"}, "core.logallrefupdates": {"true"},
               "core.ignorecase": {"true", "false"}, "core.precomposeunicode": {"true", "false"},
               "remote.origin.url": {url}, "remote.origin.fetch": {"+refs/heads/*:refs/remotes/origin/*"},
               "branch.main.remote": {"origin"}, "branch.main.merge": {"refs/heads/main"}}
    seen = set()
    for entry in raw.decode("utf-8").split("\0"):
        if not entry:
            continue
        key, _, value = entry.partition("\n")
        if key in seen or value not in allowed.get(key, set()):
            raise ValueError("local Git configuration changed; refusing unreviewed remotes, push URLs or helpers")
        seen.add(key)


def git_capture(executables, env, *arguments, data=None, check=True):
    return capture_tool(executables["git"], ["--no-replace-objects", "-c", "core.hooksPath=/dev/null",
                        "-c", "commit.gpgsign=false", *arguments], env, data=data, check=check)


def initial_commit(plan, state, state_dir, executables, env, actor):
    # Construct blobs/trees from the reviewed bytes, never `git add .`. This
    # avoids filters, extra staged files, private client configs and user work.
    nodes = {}
    index_entries = []
    for entry in plan["files"]:
        if entry["path"] not in plan["publication"]["files"]:
            continue
        _, raw = git_capture(executables, env, "hash-object", "-w", "--stdin", data=entry["content"].encode("utf-8"))
        blob = raw.decode().strip()
        if not re.fullmatch(r"[0-9a-f]{40}", blob):
            raise ValueError("Git did not return a valid blob identity")
        mode = "100755" if entry["mode"] == "0755" else "100644"
        index_entries.append((mode + " " + blob + " 0\t" + entry["path"]).encode())
        node = nodes
        parts = entry["path"].split("/")
        for part in parts[:-1]:
            node = node.setdefault(part, {})
        node[parts[-1]] = (mode, blob)

    def tree(node):
        records = []
        for name, value in sorted(node.items()):
            if isinstance(value, dict):
                records.append("040000 tree " + tree(value) + "\t" + name)
            else:
                records.append(value[0] + " blob " + value[1] + "\t" + name)
        _, raw = git_capture(executables, env, "mktree", "-z", data=("\0".join(records) + "\0").encode())
        result = raw.decode().strip()
        if not re.fullmatch(r"[0-9a-f]{40}", result):
            raise ValueError("Git did not return a valid tree identity")
        return result

    expected_tree = tree(nodes)
    _, branch = git_capture(executables, env, "symbolic-ref", "HEAD")
    if branch.strip() != b"refs/heads/main":
        raise ValueError("local branch changed; only the reviewed initial main commit may be published")
    _, index = git_capture(executables, env, "ls-files", "--stage", "-z")
    if index and sorted(index.rstrip(b"\0").split(b"\0")) != sorted(index_entries):
        raise ValueError("Git index contains unreviewed changes; nothing will be committed or pushed")
    code, head = git_capture(executables, env, "rev-parse", "--verify", "HEAD", check=False)
    head = head.decode().strip() if code == 0 else None
    commit = state["github"]["commit"]
    if head is not None and head != commit:
        raise ValueError("local HEAD changed; refusing to publish a different commit")
    if commit is None:
        commit_env = dict(env)
        email = str(actor["id"]) + "+" + actor["login"] + "@users.noreply.github.com"
        for role in ("AUTHOR", "COMMITTER"):
            commit_env["GIT_" + role + "_NAME"] = actor["login"]
            commit_env["GIT_" + role + "_EMAIL"] = email
        message = "Initial project from ACFS\n\nBootstrap-plan: " + plan["plan_id"] + "\n"
        _, raw = git_capture(executables, commit_env, "commit-tree", expected_tree, data=message.encode())
        commit = raw.decode().strip()
        if not re.fullmatch(r"[0-9a-f]{40}", commit):
            raise ValueError("Git did not return a valid commit identity")
        state["github"]["commit"] = commit
        # Persist the object identity before installing the ref, so a crash
        # cannot turn a later user's HEAD into the authorized publication.
        save_state(state_dir, state)
    _, actual_tree = git_capture(executables, env, "rev-parse", commit + "^{tree}")
    _, ancestry = git_capture(executables, env, "rev-list", "--parents", "-n", "1", commit)
    if actual_tree.decode().strip() != expected_tree or ancestry.decode().strip() != commit:
        raise ValueError("recorded initial commit no longer matches the reviewed files")
    if head is None:
        git_capture(executables, env, "update-ref", "refs/heads/main", commit, "0" * 40)
    if not index:
        git_capture(executables, env, "read-tree", expected_tree)


def publication_preflight(plan, state, executables, env):
    if "github" not in plan or all(c["id"] in (state or {}).get("completed_commands", [])
                                   for c in plan["commands"]):
        return None
    progress = state["github"] if state else {"create_attempted": False, "repository_id": None}
    if progress["create_attempted"] and progress["repository_id"] is None:
        raise ValueError("GitHub creation outcome is uncertain for " + plan["publication"]["url"]
                         + "; no repository ID was checkpointed. Inspect GitHub and finish manually; automatic adoption is refused")
    try:
        run_tool(executables["gh"], ["auth", "status", "--active", "--hostname", "github.com"], env)
    except ValueError:
        raise ValueError("GitHub authentication failed; run gh auth login --hostname github.com, then retry the reviewed plan") from None
    _, raw = capture_tool(executables["gh"], ["api", "--hostname", "github.com", "user"], env)
    actor = json.loads(raw, object_pairs_hook=unique_object)
    if (type(actor) is not dict or type(actor.get("id")) is not int or actor["id"] <= 0
            or type(actor.get("login")) is not str or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]{0,38}", actor["login"])):
        raise ValueError("GitHub did not identify the authenticated account")
    owner = plan["github"]["repository"].split("/")[0]
    if progress["repository_id"] is None and owner.lower() != actor["login"].lower():
        _, raw = capture_tool(executables["gh"], ["api", "--hostname", "github.com", "users/" + owner], env)
        account = json.loads(raw, object_pairs_hook=unique_object)
        if type(account) is not dict or account.get("type") != "Organization":
            raise ValueError("destination owner must be the authenticated user or an organization they can create repositories in")
    status, raw = github_request(executables, env, "repos/" + plan["github"]["repository"])
    if progress["repository_id"] is None:
        if status == 200:
            raise ValueError("GitHub repository already exists: " + plan["publication"]["url"] + "; choose a new name and review a new plan")
        if status != 404:
            raise ValueError("GitHub name-conflict check failed (HTTP " + str(status) + "); absence was not established")
    elif status != 200 or repository_identity(raw, plan) != progress["repository_id"]:
        raise ValueError("GitHub repository identity or visibility changed; refusing to publish or register it")
    return actor


def create_github_repository(plan, state, state_dir, executables, env, actor):
    owner, name = plan["github"]["repository"].split("/")
    endpoint = "user/repos" if owner.lower() == actor["login"].lower() else "orgs/" + owner + "/repos"
    state["github"]["create_attempted"] = True
    save_state(state_dir, state)
    status, raw = github_request(executables, env, endpoint, "--method", "POST", "--raw-field", "name=" + name,
                                 "--field", "private=" + ("true" if plan["github"]["visibility"] == "private" else "false"),
                                 "--field", "auto_init=false")
    if status != 201:
        # A rejected request can be retried; an interrupted response or server
        # failure is ambiguous and must never adopt somebody else's repository.
        if 400 <= status < 500 and status != 408:
            state["github"]["create_attempted"] = False
            save_state(state_dir, state)
        raise ValueError("GitHub repository creation was not confirmed (HTTP " + str(status) + ")")
    state["github"]["repository_id"] = repository_identity(raw, plan)
    save_state(state_dir, state)


def publish_initial_commit(plan, state, executables, env):
    import shlex
    commit = state["github"]["commit"]
    _, head = git_capture(executables, env, "rev-parse", "HEAD")
    _, branch = git_capture(executables, env, "symbolic-ref", "HEAD")
    if head.decode().strip() != commit or branch.strip() != b"refs/heads/main":
        raise ValueError("local HEAD changed; refusing to publish a different commit")
    status, raw = github_request(executables, env, "repos/" + plan["github"]["repository"])
    if status != 200 or repository_identity(raw, plan) != state["github"]["repository_id"]:
        raise ValueError("GitHub repository identity changed before push")
    url = plan["publication"]["url"] + ".git"
    _, remotes = git_capture(executables, env, "remote")
    if not remotes.strip():
        git_capture(executables, env, "remote", "add", "origin", url)
    for arguments in (("remote", "get-url", "--all", "origin"), ("remote", "get-url", "--push", "--all", "origin")):
        _, actual = git_capture(executables, env, *arguments)
        if actual.decode().splitlines() != [url]:
            raise ValueError("origin or its push URL differs from the reviewed GitHub destination")
    # Use gh's existing authentication without writing global Git settings.
    options = ["-c", "credential.helper=", "-c", "credential.https://github.com.helper=!"
               + shlex.quote(executables["gh"]) + " auth git-credential",
               "-c", "http.followRedirects=false", "-c", "protocol.allow=never",
               "-c", "protocol.https.allow=always", "-c", "push.followTags=false",
               "-c", "push.gpgSign=false", "-c", "push.recurseSubmodules=no"]
    _, remote_head = git_capture(executables, env, *options, "ls-remote", "--heads", "origin", "refs/heads/main")
    if remote_head:
        if remote_head.decode().splitlines() != [commit + "\trefs/heads/main"]:
            raise ValueError("remote main already has a different commit; no force push will be attempted")
    else:
        git_capture(executables, env, *options, "push", "--no-force", "--no-follow-tags", "origin", commit + ":refs/heads/main")
    git_capture(executables, env, "config", "--local", "branch.main.remote", "origin")
    git_capture(executables, env, "config", "--local", "branch.main.merge", "refs/heads/main")


def register_ru(plan, command, executables, env):
    check_ru_destinations(plan)
    ru_env = {**env, **command["environment"]}
    run_tool(executables["ru"], command["argv"][1:], ru_env)
    _, raw = capture_tool(executables["ru"], command["verify_argv"][1:], ru_env)
    result = json.loads(raw, object_pairs_hook=unique_object)
    repos = result.get("data", {}).get("repos") if type(result) is dict and type(result.get("data")) is dict else None
    expected = plan["github"]["repository"].lower()
    if type(repos) is not list or not any(type(repo) is dict and type(repo.get("repo")) is str
                                          and repo["repo"].lower() == expected for repo in repos):
        raise ValueError("ru did not confirm registration in the reviewed " + plan["github"]["visibility"]
                         + " list; check list permissions and any existing registration in the other list")


def external_progress(plan, state):
    if "github" not in plan or state is None:
        return {}
    progress = state["github"]
    return {"github": {"url": plan["publication"]["url"], "visibility": plan["github"]["visibility"],
                       "repository_id": progress["repository_id"], "initial_commit": progress["commit"],
                       "creation": "created" if progress["repository_id"] else ("uncertain" if progress["create_attempted"] else "not created"),
                       "published": "github-push" in state["completed_commands"],
                       "publication_status": "confirmed" if "github-push" in state["completed_commands"] else "unconfirmed; resume checks remote main before retrying"},
            "repo_updater": {"requested": "repo_updater" in plan, "registered": "ru-register" in state["completed_commands"],
                             "destinations": plan.get("repo_updater")}}


def apply(plan, resume=False):
    import fcntl
    directory = plan["project"]["directory"]
    parent = open_directory(str(Path(directory).parent))
    root = state_dir = None
    state = None
    touched = False
    token = None
    env = tool_environment()
    executables = None
    actor = None
    try:
        if identity(os.fstat(parent)) != plan["target"]["parent"]:
            raise ValueError("parent directory changed after review; regenerate the plan")
        name = Path(directory).name
        if plan["target"]["directory"] is None and not resume:
            # Preflight before any mutation, including creation of the root.
            executables = resolve_tools(plan, None)
            if "agent_mail" in plan:
                token = mail_token(plan["agent_mail"])
            actor = publication_preflight(plan, None, executables, env)
            os.mkdir(name, 0o700, dir_fd=parent)
            touched = True
        root = os.open(name, DIR_FLAGS, dir_fd=parent)
        fcntl.flock(root, fcntl.LOCK_EX | fcntl.LOCK_NB)
        root_identity = identity(os.fstat(root))
        if plan["target"]["directory"] is not None and root_identity != plan["target"]["directory"]:
            raise ValueError("project directory changed after review; regenerate the plan")
        if resume:
            state_dir = os.open(".acfs", DIR_FLAGS, dir_fd=root)
            state = json.loads(read_regular(state_dir, "bootstrap-state.json"), object_pairs_hook=unique_object)
            fields = {"schema", "plan_id", "directory_identity", "status", "completed_files", "completed_commands"}
            if "github" in plan:
                fields.add("github")
            if type(state) is not dict or set(state) != fields:
                raise ValueError("invalid bootstrap checkpoint")
            if state["schema"] != SCHEMA or state["plan_id"] != plan["plan_id"] or state["directory_identity"] != root_identity:
                raise ValueError("checkpoint does not belong to this plan and project")
            if state["status"] not in ("applying", "failed", "complete"):
                raise ValueError("invalid checkpoint status")
            for field, expected in (("completed_files", [f["path"] for f in plan["files"]]), ("completed_commands", [c["id"] for c in plan["commands"]])):
                completed = state[field]
                if type(completed) is not list or completed != expected[:len(completed)]:
                    raise ValueError("invalid checkpoint progress")
            if "github" in plan:
                progress = state["github"]
                if (type(progress) is not dict or set(progress) != {"create_attempted", "repository_id", "commit"}
                        or type(progress["create_attempted"]) is not bool
                        or (progress["repository_id"] is not None
                            and (type(progress["repository_id"]) is not int or progress["repository_id"] <= 0))
                        or (progress["commit"] is not None
                            and (type(progress["commit"]) is not str or not re.fullmatch(r"[0-9a-f]{40}", progress["commit"])))
                        or (progress["repository_id"] is not None and (not progress["create_attempted"] or progress["commit"] is None))
                        or ("github-commit" in state["completed_commands"] and progress["commit"] is None)
                        or ("github-create" in state["completed_commands"] and progress["repository_id"] is None)):
                    raise ValueError("invalid GitHub checkpoint progress")
            # From here the checkpoint is bound to this reviewed project. A
            # failed retry must still report partial success without new files.
            touched = True
            check_existing_files(root, plan)
            for feature, metadata in (("git", ".git"), ("beads", ".beads")):
                if feature in plan["features"]:
                    exists = check_tool_tree(root, metadata)
                    if feature + "-init" in state["completed_commands"] and not exists:
                        raise ValueError("completed tool metadata is missing: " + metadata)
        elif os.listdir(root):
            raise ValueError("project directory is no longer empty; use --resume only for a reviewed interrupted bootstrap")
        # Resolve missing work now; completed commands need not be installed
        # again just to verify or resume file-only work.
        if executables is None:
            executables = resolve_tools(plan, state)
        for command in plan["commands"]:
            if state is not None and command["id"] in state["completed_commands"]:
                continue
            if command["id"] == "agent-mail-project":
                token = mail_token(plan["agent_mail"])
        os.fchdir(root)
        if "github" in plan and "git" in executables and check_tool_tree(root, ".git"):
            check_git_configuration(root, plan, executables, env)
        if actor is None:
            actor = publication_preflight(plan, state, executables, env)
        check_project_location(directory, parent, root)
        if state is None:
            os.mkdir(".acfs", 0o700, dir_fd=root)
            state_dir = os.open(".acfs", DIR_FLAGS, dir_fd=root)
            state = {"schema": SCHEMA, "plan_id": plan["plan_id"], "directory_identity": root_identity,
                     "status": "applying", "completed_files": [], "completed_commands": []}
            if "github" in plan:
                state["github"] = {"create_attempted": False, "repository_id": None, "commit": None}
            write_new(state_dir, "bootstrap-state.json", canonical(state) + "\n", 0o600)
            os.fsync(state_dir)
            touched = True
        for entry in plan["files"]:
            check_project_location(directory, parent, root)
            fd = file_parent(root, entry["path"], create=True)
            try:
                leaf = entry["path"].split("/")[-1]
                try:
                    existing = read_regular(fd, leaf) if resume else None
                except FileNotFoundError:
                    existing = None
                if existing is None:
                    write_new(fd, leaf, entry["content"], int(entry["mode"], 8), staging_dir=state_dir)
                    os.fsync(fd)
                    touched = True
                elif existing != entry["content"].encode("utf-8"):
                    raise ValueError("planned file already exists or changed: " + entry["path"])
                if entry["path"] not in state["completed_files"]:
                    state["completed_files"].append(entry["path"])
                    save_state(state_dir, state)
            finally:
                os.close(fd)
        check_project_location(directory, parent, root)
        if actor is not None and "github-commit" in state["completed_commands"]:
            initial_commit(plan, state, state_dir, executables, env, actor)
        for command in plan["commands"]:
            if command["id"] in state["completed_commands"]:
                continue
            check_project_location(directory, parent, root)
            if command["id"] == "agent-mail-project":
                ensure_mail_project(command, token)
            elif command["id"] in ("github-commit", "github-create", "github-push", "ru-register"):
                check_git_configuration(root, plan, executables, env)
                if command["id"] == "github-commit":
                    initial_commit(plan, state, state_dir, executables, env, actor)
                elif command["id"] == "github-create":
                    if state["github"]["repository_id"] is None:
                        create_github_repository(plan, state, state_dir, executables, env, actor)
                elif command["id"] == "github-push":
                    publish_initial_commit(plan, state, executables, env)
                else:
                    register_ru(plan, command, executables, env)
            else:
                executable = executables[command["argv"][0]]
                # br init may have succeeded just before a crash prevented the
                # checkpoint write. Probe it rather than initializing twice.
                if command["id"] == "beads-init" and check_tool_tree(root, ".beads"):
                    run_tool(executable, ["ready", "--json"], env)
                else:
                    run_tool(executable, command["argv"][1:], env)
                metadata = ".beads" if command["id"] == "beads-init" else ".git"
                if not check_tool_tree(root, metadata):
                    raise ValueError("tool exited successfully without creating " + metadata)
                if command["id"] == "beads-init":
                    run_tool(executable, ["ready", "--json"], env)
            state["completed_commands"].append(command["id"])
            save_state(state_dir, state)
            check_project_location(directory, parent, root)
        check_project_location(directory, parent, root)
        state["status"] = "complete"
        save_state(state_dir, state)
        return {"status": "resumed" if resume else "created", "plan_id": plan["plan_id"], "directory": directory,
                "created_files": state["completed_files"], "completed_commands": state["completed_commands"],
                "verification_commands": plan["verification_commands"],
                **external_progress(plan, state),
                "note": ("Initial publication completed. Review the files and run the verification commands. Future pushes require new authorization."
                         if "github" in plan else "Review the files and run the verification commands. No agent, commit, or push was started.")}
    except BaseException as error:
        if state is not None and touched:
            state["status"] = "failed"
            try:
                save_state(state_dir, state)
            except (OSError, ValueError):
                pass  # Preserve the original error and the last durable checkpoint.
        if touched:
            if isinstance(error, ProjectLocationChanged):
                print("Partial project retained in the original directory; nothing was removed. The reviewed path no longer safely identifies it: " + directory + ". Restore the original directory before retrying the saved plan with --resume.", file=sys.stderr)
            else:
                print("Partial project retained at " + directory + "; nothing was removed. Review it, then retry the same plan with --apply PLAN.json --yes --resume.", file=sys.stderr)
            if "github" in plan and state is not None and type(state.get("github")) is dict:
                print(json.dumps({"status": "partial", "directory": directory, **external_progress(plan, state)}), file=sys.stderr)
        raise
    finally:
        if state_dir is not None:
            os.close(state_dir)
        if root is not None:
            os.close(root)
        os.close(parent)


class GuidedCancelled(Exception):
    pass


def guided():
    """Guide a human through the SAME plan/apply boundary as the JSON CLI."""
    import shlex

    if not os.isatty(3) or not sys.stderr.isatty():
        raise ValueError("--guided requires terminal input and stderr; use --plan / --apply for automation")
    os.set_inheritable(3, False)

    def show(message):
        print(message, file=sys.stderr, flush=True)

    def display(value):
        return json.dumps(value, ensure_ascii=True)

    with os.fdopen(os.dup(3), "r", encoding="utf-8") as terminal:
        def ask(label, default=None, choices=None):
            while True:
                suffix = " [" + default + "]" if default is not None else ""
                print(label + suffix + ": ", end="", file=sys.stderr, flush=True)
                line = terminal.readline(4098)
                if not line:
                    raise GuidedCancelled()
                if not line.endswith("\n") or len(line) > 4097:
                    raise ValueError("guided answer is too long")
                answer = line.strip() or default or ""
                if any(ord(c) < 32 or ord(c) == 127 for c in answer):
                    raise ValueError("guided answers cannot contain control characters")
                if choices is None or answer in choices:
                    return answer
                show("Choose one of: " + ", ".join(choices))

        show("ACFS first project — review before creating anything\n")
        show("This creates starter code, tests, project instructions and a local Git repository.")
        show("It does not install packages or launch agents. Local-only creation is the default.")
        show("GitHub creation/push and repo_updater registration require explicit selections below.")
        show("Beads and Agent Mail are optional. Press Ctrl-C to cancel.\n")
        name = ask("Project name")
        if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_-]{0,63}", name):
            raise ValueError("project name must start with a letter and contain at most 64 letters, digits, _ or -")
        default_directory = str(Path(os.environ.get("ACFS_PROJECTS_DIR", "/data/projects")) / name)
        # Escape displayed defaults as well as answers: environment paths are
        # not permission to render terminal control sequences.
        show("Suggested destination: " + display(default_directory))
        raw = Path(ask("Project directory (Enter uses the suggestion)") or default_directory).expanduser()
        directory = str(raw.parent.resolve(strict=True) / raw.name)
        if any(ord(c) < 32 or ord(c) == 127 for c in directory):
            raise ValueError("project directory cannot contain control characters")
        stack = ask("Starter language: python or typescript", "python", ("python", "typescript"))
        features = list(PRESET)
        if ask("Initialize Beads task tracking? yes/no", "no", ("yes", "no")) == "yes":
            features.append("beads")
        settings = clients = None
        if ask("Connect an existing Agent Mail service? yes/no", "no", ("yes", "no")) == "yes":
            show("Use the actual service URL, ending in /. Remote connections require HTTPS.")
            url = ask("Agent Mail URL")
            show("Enter only an environment variable NAME, never the credential value.")
            token_env = ask("Token variable (or none for unauthenticated loopback)", "AGENT_MAIL_TOKEN")
            settings = mail_settings({"url": url, "token_env": None if token_env == "none" else token_env})
            clients = mail_clients(ask("Clients: comma-separated claude,codex,agy,gemini", "claude,codex").split(","))
            features.append("agent-mail")
        github = repo_updater = None
        visibility = ask("GitHub publication: none/private/public", "none", ("none", "private", "public"))
        if visibility != "none":
            show("This will create a NEW " + visibility + " repository on github.com and push one reviewed initial commit.")
            if visibility == "public":
                show("PUBLIC: anyone will be able to read the published files.")
            github = github_settings({"repository": ask("GitHub destination OWNER/REPO"), "visibility": visibility})
            if ask("Register this repository with ru? yes/no", "no", ("yes", "no")) == "yes":
                repo_updater = selected_ru_settings()
        plan = make_plan(name, directory, stack, features, target_snapshot(directory), settings, clients, github, repo_updater)
        suggested_plan = str(Path(directory).parent / ("." + name + "-acfs-plan.json"))
        show("Suggested recovery plan: " + display(suggested_plan))
        raw_plan = Path(ask("Plan file (Enter uses the suggestion)") or suggested_plan).expanduser()
        plan_path = str(raw_plan.parent.resolve(strict=True) / raw_plan.name)
        if any(ord(c) < 32 or ord(c) == 127 for c in plan_path):
            raise ValueError("plan filename cannot contain control characters")
        if Path(plan_path).is_relative_to(Path(directory)):
            raise ValueError("save the plan outside the project so it remains available for recovery")
        plan_parent = open_directory(str(Path(plan_path).parent))
        try:
            leaf = Path(plan_path).name
            try:
                os.stat(leaf, dir_fd=plan_parent, follow_symlinks=False)
            except FileNotFoundError:
                pass
            else:
                raise ValueError("plan file already exists; choose another filename, nothing was overwritten")
            show("\nREVIEW — nothing has been written")
            show("Project: " + display(directory) + " (" + stack + ")")
            show("Features: " + ", ".join(plan["features"]))
            show("Files to create:")
            for entry in plan["files"]:
                show("  " + entry["mode"] + " " + display(entry["path"]) + " sha256=" + entry["sha256"])
            show("Commands / remote operations:")
            for command in plan["commands"]:
                show("  " + display(command))
            show("Private checkpoint: " + display(plan["state_file"]))
            show("Private recovery plan (0600): " + display(plan_path))
            show("Network access: " + ("YES — only the reviewed service operations" if plan["effects"]["network"] else "no"))
            if github is not None:
                show("GitHub: " + github["visibility"].upper() + " " + plan["publication"]["url"] + " / branch main")
                show("Initial commit and push: YES — only " + display(plan["publication"]["files"]))
                show("Excluded private connection files: " + display(plan["publication"]["excluded_files"]))
            if repo_updater is not None:
                show("User ru configuration/state writes: " + display(repo_updater))
                show("ru registers the identity; its existing clone directory/layout stays in effect. No sync runs.")
            show("Verification commands (not run by create): " + display(plan["verification_commands"]))
            show("Type details to inspect the exact file contents and full JSON plan.")
            while True:
                decision = ask("Action: details / create / save / cancel", "cancel", ("details", "create", "save", "cancel"))
                if decision != "details":
                    break
                show(json.dumps(plan, indent=2, ensure_ascii=True))
            if decision == "cancel":
                return {"status": "cancelled", "note": "Nothing was written or executed."}
            # Recheck the target after the review pause, before writing even the
            # plan. Apply checks again under its existing exclusive lock.
            if target_snapshot(directory) != plan["target"]:
                raise ValueError("project destination changed during review; restart the guide")
            current_plan_parent = open_directory(str(Path(plan_path).parent))
            try:
                if identity(os.fstat(current_plan_parent)) != identity(os.fstat(plan_parent)):
                    raise ValueError("plan directory changed during review; restart the guide")
            finally:
                os.close(current_plan_parent)
            if decision == "create":
                resolve_tools(plan, None)
                for command in plan["commands"]:
                    if command["id"] == "agent-mail-project":
                        mail_token(plan["agent_mail"])
            # Exclusive creation: a concurrent file, symlink or existing plan
            # is never replaced. A failed save prevents project creation.
            write_new(plan_parent, leaf, json.dumps(plan, indent=2, ensure_ascii=True) + "\n", 0o600)
            os.fsync(plan_parent)
        finally:
            os.close(plan_parent)
        show("\nSaved recovery plan: " + display(plan_path))
        apply_command = "acfs newproj --apply " + shlex.quote(plan_path) + " --yes"
        show("Apply later: " + apply_command)
        show("After an interrupted apply: " + apply_command + " --resume")
        if decision == "save":
            return {"status": "planned", "plan_id": plan["plan_id"], "plan_file": plan_path,
                    "note": "Only the private plan was saved; the project was not created."}
        result = apply(plan)
        result["plan_file"] = plan_path
        show("\nProject created. Next, run the starter checks:")
        show("  cd " + shlex.quote(directory))
        show("  sh scripts/check.sh")
        show("Then read FIRST_AGENT_PROMPT.md before starting your chosen agent.")
        return result


def main():
    parser = argparse.ArgumentParser(prog="acfs newproj", description="Review a deterministic first-project plan, then explicitly apply it.")
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--plan", metavar="NAME")
    action.add_argument("--apply", metavar="PLAN_JSON")
    action.add_argument("--guided", action="store_true", help="interactively review and create a first project")
    parser.add_argument("directory", nargs="?")
    parser.add_argument("--stack", choices=("python", "typescript"))
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--preset", choices=("first-project",))
    selection.add_argument("--with", dest="features", metavar=",".join(FEATURES))
    parser.add_argument("--yes", action="store_true", help="authorize only the reviewed apply operation")
    parser.add_argument("--resume", action="store_true", help="resume this exact reviewed plan without replacing edited files")
    parser.add_argument("--beads", action="store_true", help="also select local Beads initialization (requires git)")
    parser.add_argument("--agent-mail", metavar="URL", help="also register the project on this Agent Mail service and configure project-local Claude MCP")
    parser.add_argument("--agent-mail-token-env", metavar="NAME", help="read authentication only from this environment variable at apply/client launch")
    parser.add_argument("--agent-mail-clients", metavar="claude,codex,agy,gemini", help="explicit project-local client selection; omitted preserves the existing Claude-only plan")
    parser.add_argument("--github", choices=("private", "public"), help="explicitly authorize a new GitHub repository and initial publication in this plan")
    parser.add_argument("--github-repo", metavar="OWNER/REPO", help="exact new repository destination on github.com (required with --github)")
    parser.add_argument("--ru", action="store_true", help="register the published repository with repo_updater (requires --github)")
    args = parser.parse_args()
    if args.guided:
        if any((args.directory, args.stack, args.preset, args.features, args.yes, args.resume,
                args.beads, args.agent_mail, args.agent_mail_token_env, args.agent_mail_clients is not None,
                args.github is not None, args.github_repo is not None, args.ru)):
            parser.error("use --guided alone; select and approve its options in the terminal")
        result = guided()
    elif args.apply:
        if not args.yes or any((args.directory, args.stack, args.preset, args.features, args.beads, args.agent_mail, args.agent_mail_token_env, args.agent_mail_clients is not None,
                                args.github is not None, args.github_repo is not None, args.ru)):
            parser.error("use --apply PLAN_JSON --yes without plan overrides")
        result = apply(read_plan(args.apply), args.resume)
    else:
        if args.yes or args.resume:
            parser.error("--yes and --resume apply only to --apply")
        if not args.preset and not args.features:
            parser.error("select --preset first-project or --with FEATURES explicitly")
        if args.agent_mail_clients is not None and not args.agent_mail:
            parser.error("--agent-mail-clients requires --agent-mail URL")
        if args.agent_mail_token_env and not args.agent_mail:
            parser.error("--agent-mail-token-env requires --agent-mail URL")
        if (args.github is None) != (args.github_repo is None):
            parser.error("--github private|public and --github-repo OWNER/REPO must be selected together")
        if args.ru and args.github is None:
            parser.error("--ru requires --github and --github-repo")
        # Resolve parents once for a portable reviewable absolute destination;
        # apply still walks the resulting path without following symlinks.
        raw = Path(args.directory or str(Path(os.environ.get("ACFS_PROJECTS_DIR", "/data/projects")) / args.plan)).expanduser()
        directory = str(raw.parent.resolve(strict=True) / raw.name)
        features = (list(PRESET) if args.preset else args.features.split(",")) + (["beads"] if args.beads else [])
        if args.agent_mail and "agent-mail" not in features:
            features.append("agent-mail")
        result = make_plan(args.plan, directory, args.stack or "python", features, target_snapshot(directory),
                           {"url": args.agent_mail, "token_env": args.agent_mail_token_env} if args.agent_mail else None,
                           args.agent_mail_clients.split(",") if args.agent_mail_clients is not None else None,
                           {"repository": args.github_repo, "visibility": args.github} if args.github is not None else None,
                           selected_ru_settings() if args.ru else None)
    print(json.dumps(result, indent=2, ensure_ascii=True))


for cancellation_signal in CANCELLATION_SIGNALS:
    signal.signal(cancellation_signal, cancel_bootstrap)
try:
    main()
except (GuidedCancelled, KeyboardInterrupt) as error:
    print(json.dumps({"status": "cancelled", "note": "No additional operations will run; retain any saved plan for recovery."}), file=sys.stderr)
    sys.exit(128 + error.signum if isinstance(error, BootstrapCancelled) else 130)
except (OSError, ValueError, TypeError, subprocess.SubprocessError) as error:
    print(json.dumps({"status": "failed", "error": str(error)}), file=sys.stderr)
    sys.exit(1)
ACFS_BOOTSTRAP_PY
}

if [[ "${BASH_SOURCE[0]}" == "$0" && ( "${1:-}" == "--plan" || "${1:-}" == "--apply" || "${1:-}" == "--guided" ) ]]; then
    newproj_reviewed_main "$@"
    exit $?
fi

set -e

# Get script directory for sourcing other modules
NEWPROJ_SCRIPT_DIR="${NEWPROJ_SCRIPT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
# shellcheck source=newproj_errors.sh
source "$NEWPROJ_SCRIPT_DIR/newproj_errors.sh"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
NC='\033[0m'

# Track what was created for summary
declare -ga CREATED_ITEMS=()

# Holds the project directory from the moment it is created (or an empty
# pre-existing one starts being populated) until setup completes. Under
# `set -e` any failed step aborts the script mid-way; the EXIT trap uses
# this to tell the user a partial project was left behind instead of dying
# silently. Cleared right before the success summary.
NEWPROJ_PARTIAL_DIR=""

_newproj_report_partial_on_exit() {
    local rc=$?
    if (( rc != 0 )) && [[ -n "${NEWPROJ_PARTIAL_DIR:-}" ]]; then
        local retained_dir
        # Bash can cache the old pathname after another process renames cwd.
        retained_dir=$(python3 -I -c 'import os; print(os.getcwd())' 2>/dev/null) || retained_dir="$NEWPROJ_PARTIAL_DIR"
        {
            echo ""
            echo -e "${RED}newproj failed (exit $rc) before project setup finished.${NC}"
            echo -e "${YELLOW}Partial project left at: ${retained_dir}${NC}"
            if [[ ${#CREATED_ITEMS[@]} -gt 0 ]]; then
                echo -e "${YELLOW}Created before the failure:${NC}"
                local item
                for item in "${CREATED_ITEMS[@]}"; do
                    echo "  - $item"
                done
            fi
            echo -e "${YELLOW}Nothing was removed automatically. Review the directory, delete it if unwanted, then re-run newproj.${NC}"
        } >&2
    fi
}

# Keep CLI creation on the same directory throughout setup, including across
# external git/br calls. The working directory retains the original inode;
# inspect the requested path without following any linked ancestor before
# using it again. Only explicit bootstrap directories may be created here.
newproj_cli_directory() {
    if ! command -v python3 >/dev/null 2>&1; then
        printf '%s\n' 'Error: safe project creation requires python3.' >&2
        return 1
    fi
    python3 -I - "$@" <<'ACFS_NEWPROJ_DIRECTORY_PY'
from contextlib import ExitStack
import os
import sys


path, action, *expected = sys.argv[1:]
try:
    if not path.startswith("/") or action not in ("prepare", "verify", "commands"):
        raise ValueError("invalid project directory request")
    parts = path.split("/")
    if not parts[-1]:
        raise ValueError("project path must name a directory")
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    with ExitStack() as handles:
        def opened(name, parent=None):
            fd = os.open(name, flags, dir_fd=parent)
            handles.callback(os.close, fd)
            return fd

        parent = opened("/")
        for part in parts[1:-1]:
            if part not in ("", "."):
                parent = opened(part, parent)
        if action == "prepare":
            try:
                os.mkdir(parts[-1], 0o755, dir_fd=parent)
            except FileExistsError:
                pass
        root = opened(parts[-1], parent)
        info = os.fstat(root)
        identity = str(info.st_dev) + ":" + str(info.st_ino)
        if action == "prepare":
            if os.listdir(root):
                raise ValueError("project directory is no longer empty")
            print(identity)
        else:
            current = os.stat(".")
            if expected != [identity] or (current.st_dev, current.st_ino) != (info.st_dev, info.st_ino):
                raise ValueError("project directory moved or was replaced; original files were retained")
            if action == "commands":
                for part in (".claude", "commands"):
                    try:
                        os.mkdir(part, 0o755, dir_fd=root)
                    except FileExistsError:
                        pass
                    root = opened(part, root)
except (OSError, ValueError) as error:
    print("Error: cannot safely use project directory: " + str(error), file=sys.stderr)
    sys.exit(1)
ACFS_NEWPROJ_DIRECTORY_PY
}

# ============================================================
# Environment Detection
# ============================================================

# Check if running in a CI environment
is_ci_environment() {
    [[ -n "${CI:-}" ]] || \
    [[ -n "${GITHUB_ACTIONS:-}" ]] || \
    [[ -n "${GITLAB_CI:-}" ]] || \
    [[ -n "${JENKINS_URL:-}" ]] || \
    [[ -n "${TRAVIS:-}" ]] || \
    [[ -n "${CIRCLECI:-}" ]] || \
    [[ "${TERM:-}" == "dumb" ]]
}

# Check if stdin is a TTY (not piped)
is_stdin_tty() {
    [[ -t 0 ]]
}

# Check if stdout is a TTY
is_stdout_tty() {
    [[ -t 1 ]]
}

# Get terminal dimensions
get_terminal_size() {
    local cols lines
    cols=$(tput cols 2>/dev/null || echo 0)
    lines=$(tput lines 2>/dev/null || echo 0)
    echo "$cols $lines"
}

# Check if terminal meets minimum size requirements
check_terminal_size() {
    local min_cols="${1:-60}"
    local min_lines="${2:-15}"

    local size
    size=$(get_terminal_size)
    local cols="${size%% *}"
    local lines="${size##* }"

    if [[ "$cols" -lt "$min_cols" ]] || [[ "$lines" -lt "$min_lines" ]]; then
        echo "Terminal too small: ${cols}x${lines} (minimum: ${min_cols}x${min_lines})"
        return 1
    fi
    return 0
}

# Check if TUI module is available
check_tui_available() {
    local screens_module="$NEWPROJ_SCRIPT_DIR/newproj_screens.sh"
    if [[ ! -f "$screens_module" ]]; then
        echo "TUI module not found: $screens_module"
        return 1
    fi
    return 0
}

print_help() {
    echo "Usage: acfs newproj [options] <project-name> [directory]"
    echo "       acfs newproj --interactive"
    echo ""
    echo "Create a new project with ACFS tooling (git, br, claude settings, AGENTS.md)"
    echo ""
    echo "Arguments:"
    echo "  project-name    Name of the project (required in CLI mode)"
    echo "  directory       Directory path (default: /data/projects/<project-name>)"
    echo ""
    echo "Interactive mode:"
    echo "  -i, --interactive   Launch TUI wizard for guided project setup"
    echo "                      (recommended for first-time users)"
    echo ""
    echo "Reviewed bootstrap (Python 3, no automatic agent calls):"
    echo "  --guided             Choose, review, save and create your first project"
    echo "  --plan NAME [DIR] --preset first-project --stack python|typescript"
    echo "                      Print a reviewable JSON plan; creates nothing"
    echo "  --plan NAME [DIR] --with git,readme,gitignore,agents,starter,ci,prompt"
    echo "                      Include only explicitly selected features"
    echo "  --apply PLAN.json --yes  Apply reviewed files without overwriting work"
    echo ""
    echo "  --beads               Include local Beads initialization in a plan"
    echo "  --apply PLAN.json --yes --resume  Continue an interrupted bootstrap"
    echo "  --agent-mail URL        Opt into project registration and Claude MCP setup"
    echo "  --agent-mail-token-env NAME  Read authentication from this variable, never store it"
    echo "  --agent-mail-clients claude,codex,agy,gemini  Configure only the selected clients"
    echo "  --github private|public --github-repo OWNER/REPO"
    echo "                        Plan creation of a new GitHub repository and initial push"
    echo "  --ru                  Also register the published repository with repo_updater"
    echo "                        Local-only is the default; --apply PLAN.json --yes authorizes the reviewed effects"
    echo ""
    echo "CLI mode options:"
    echo "  --no-br         Skip beads (br) initialization"
    echo "  --no-claude     Skip Claude settings creation"
    echo "  --no-agents     Skip AGENTS.md template creation"
    echo "  -h, --help      Show this help message"
    echo ""
    echo "Examples:"
    echo "  acfs newproj myapp                       # CLI mode"
    echo "  acfs newproj myapp /home/user/projects/myapp  # CLI mode with explicit project dir"
    echo "  acfs newproj --interactive               # TUI wizard"
    echo "  acfs newproj -i                          # TUI wizard (short form)"
    echo "  acfs newproj -i myapp                    # TUI with pre-filled name"
}

# Create AGENTS.md template with ACFS tooling instructions
# Generic sections are included; project-specific sections have placeholders
create_agents_template() {
    local project_name="$1"
    local template=""

    template=$(cat << 'AGENTS_EOF'
# AGENTS.md — PROJECT_NAME_PLACEHOLDER

This file was generated by `acfs newproj` as a starting template.

If you used the interactive wizard, toolchain and Docker workflow sections
may be included based on detected tech stack. In CLI mode, this template is
generic - edit or add sections as needed.

To regenerate with different options, move this file aside and re-run:
  acfs newproj --interactive

---

## RULE 1 – ABSOLUTE (DO NOT EVER VIOLATE THIS)

You may NOT delete any file or directory unless I explicitly give the exact command **in this session**.

- This includes files you just created (tests, tmp files, scripts, etc.).
- You do not get to decide that something is "safe" to remove.
- If you think something should be removed, stop and ask. You must receive clear written approval **before** any deletion command is even proposed.

Treat "never delete files without permission" as a hard invariant.

---

## IRREVERSIBLE GIT & FILESYSTEM ACTIONS

Absolutely forbidden unless I give the **exact command and explicit approval** in the same message:

- `git reset --hard`
- `git clean -fd`
- `rm -rf`
- Any command that can delete or overwrite code/data

Rules:

1. If you are not 100% sure what a command will delete, do not propose or run it. Ask first.
2. Prefer safe tools: `git status`, `git diff`, `git stash`, copying to backups, etc.
3. After approval, restate the command verbatim, list what it will affect, and wait for confirmation.
4. When a destructive command is run, record in your response:
   - The exact user text authorizing it
   - The command run
   - When you ran it

If that audit trail is missing, then you must act as if the operation never happened.

---

## Node / JS Toolchain

- Use **bun** for everything JS/TS.
- ❌ Never use `npm`, `yarn`, or `pnpm`.
- Lockfiles: only `bun.lock`. Do not introduce any other lockfile.
- Target **latest Node.js**. No need to support old Node versions.
- **Note:** `bun install -g <pkg>` is valid syntax (alias for `bun add -g`). Do not "fix" it.

---

## Project Architecture

<!-- CUSTOMIZE: Describe your project's architecture here -->

### Components

<!-- CUSTOMIZE: List your project's main components/domains -->

Example structure:
- **A) Backend API** — Framework, database, main responsibilities
- **B) Frontend** — Framework, UI library, key patterns
- **C) Shared** — Common utilities, types, constants

---

## Repo Layout

<!-- CUSTOMIZE: Document your actual directory structure -->

```
PROJECT_NAME_PLACEHOLDER/
├── README.md
├── AGENTS.md
├── .beads/                        # Issue tracking (br)
├── .claude/                       # Claude Code settings
│
└── src/                           # Your source code
```

---

## Generated Files — NEVER Edit Manually

<!-- CUSTOMIZE: If you have generated files, document them here -->

**Current state:** There are no generated files in this repo.

If/when you add generated artifacts:
- **Rule:** Never hand-edit generated outputs.
- **Convention:** Put generated outputs in a clearly labeled directory and document the generator command.

---

## Code Editing Discipline

- Do **not** run scripts that bulk-modify code (codemods, invented one-off scripts, giant `sed`/regex refactors).
- Large mechanical changes: break into smaller, explicit edits and review diffs.
- Subtle/complex changes: edit by hand, file-by-file, with careful reasoning.

---

## Backwards Compatibility & File Sprawl

We optimize for a clean architecture now, not backwards compatibility.

- No "compat shims" or "v2" file clones.
- When changing behavior, migrate callers and remove old code.
- New files are only for genuinely new domains that don't fit existing modules.
- The bar for adding files is very high.

---

## Console Output

- Prefer **structured, minimal logs** (avoid spammy debug output).
- Treat user-facing UX as UI-first; logs are for operators/debugging.

---

## MCP Agent Mail — Multi-Agent Coordination

Agent Mail is available as an MCP server for coordinating work across agents.

What Agent Mail gives:
- Identities, inbox/outbox, searchable threads.
- Advisory file reservations (leases) to avoid agents clobbering each other.
- Persistent artifacts in git (human-auditable).

Core patterns:

1. **Same repo**
   - Register identity:
     - `ensure_project` then `register_agent` with the repo's absolute path as `project_key`.
   - Reserve files before editing:
     - `file_reservation_paths(project_key, agent_name, ["src/**"], ttl_seconds=3600, exclusive=true)`.
   - Communicate:
     - `send_message(..., thread_id="FEAT-123")`.
     - `fetch_inbox`, then `acknowledge_message`.
   - Fast reads:
     - `resource://inbox/{Agent}?project=<abs-path>&limit=20`.
     - `resource://thread/{id}?project=<abs-path>&include_bodies=true`.

2. **Macros vs granular:**
   - Prefer macros when speed is more important than fine-grained control:
     - `macro_start_session`, `macro_prepare_thread`, `macro_file_reservation_cycle`, `macro_contact_handshake`.
   - Use granular tools when you need explicit behavior.

Common pitfalls:
- "from_agent not registered" → call `register_agent` with correct `project_key`.
- `FILE_RESERVATION_CONFLICT` → adjust patterns, wait for expiry, or use non-exclusive reservation.

---

## Landing the Plane (Session Completion)

**When ending a work session**, you MUST complete ALL steps below. Work is NOT complete until `git push` succeeds.

**MANDATORY WORKFLOW:**

1. **File issues for remaining work** - Create issues for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **PUSH TO REMOTE** - This is MANDATORY:
   ```bash
   git pull --rebase
   br sync --flush-only
   git add .beads/
   git commit -m "Update beads"
   git push
   git status  # MUST show "up to date with origin"
   ```
5. **Clean up** - Clear stashes, prune remote branches
6. **Verify** - All changes committed AND pushed
7. **Hand off** - Provide context for next session

**CRITICAL RULES:**
- Work is NOT complete until `git push` succeeds
- NEVER stop before pushing - that leaves work stranded locally
- NEVER say "ready to push when you are" - YOU must push
- If push fails, resolve and retry until it succeeds

---

<!-- br-agent-instructions-v1 -->
## Issue Tracking with br (Beads)

All issue tracking goes through **Beads**. No other TODO systems.

Key invariants:

- `.beads/` is authoritative state and **must always be committed** with code changes.
- Do not edit `.beads/*.jsonl` directly; only via `br`.

### Basics

Check ready work:

```bash
br ready --json
```

Create issues:

```bash
br create --title="Issue title" --type=bug --priority=1 --json
br create --title="Issue title" --type=task --priority=1 --deps discovered-from:br-123 --json
```

Update:

```bash
br update br-42 --status in_progress --json
br update br-42 --priority 1 --json
```

Complete:

```bash
br close br-42 --reason "Completed" --json
```

Types: `bug`, `feature`, `task`, `epic`, `chore`

Priorities: `0` critical, `1` high, `2` medium (default), `3` low, `4` backlog

Agent workflow:

1. `br ready` to find unblocked work.
2. Claim: `br update <id> --status in_progress`.
3. Implement + test.
4. If you discover new work, create a new bead with `discovered-from:<parent-id>`.
5. Close when done.
6. Commit `.beads/` in the same commit as code changes.

Never:
- Use markdown TODO lists.
- Use other trackers.
- Duplicate tracking.
<!-- end-br-agent-instructions -->

---

## Using bv as an AI sidecar

bv is a graph-aware triage engine for Beads projects. Use robot flags for deterministic outputs.

**⚠️ CRITICAL: Use ONLY `--robot-*` flags. Bare `bv` launches an interactive TUI that blocks your session.**

```bash
bv --robot-triage        # THE MEGA-COMMAND: start here
bv --robot-next          # Just the single top pick + claim command
bv --robot-plan          # Parallel execution tracks
bv --robot-insights      # Full graph metrics
```

Use bv instead of parsing beads.jsonl—it computes PageRank, critical paths, cycles, and parallel tracks deterministically.

---

## cass — Cross-Agent Search

`cass` indexes prior agent conversations so we can reuse solved problems.

**Rules:** Never run bare `cass` (TUI). Always use `--robot` or `--json`.

```bash
cass health
cass search "authentication error" --robot --limit 5
cass view /path/to/session.jsonl -n 42 --json
```

Treat cass as a way to avoid re-solving problems other agents already handled.

---

## Memory System: cass-memory

Before starting complex tasks, retrieve relevant context:

```bash
cm context "<task description>" --json
```

This returns:
- **relevantBullets**: Rules that may help with your task
- **antiPatterns**: Pitfalls to avoid
- **historySnippets**: Past sessions that solved similar problems

Protocol:
1. **START**: Run `cm context "<task>" --json` before non-trivial work
2. **WORK**: Reference rule IDs when following them
3. **END**: Just finish your work. Learning happens automatically.

---

## UBS Quick Reference

**Golden Rule:** `ubs <changed-files>` before every commit. Exit 0 = safe. Exit >0 = fix & re-run.

```bash
ubs file.ts file2.py                    # Specific files (< 1s) — USE THIS
ubs $(git diff --name-only --cached)    # Staged files — before commit
ubs .                                   # Whole project
```

**Speed Critical:** Scope to changed files. `ubs src/file.ts` (< 1s) vs `ubs .` (30s).

**Bug Severity:**
- **Critical** (always fix): Null safety, XSS/injection, async/await, memory leaks
- **Important** (production): Type narrowing, division-by-zero, resource leaks
- **Contextual** (judgment): TODO/FIXME, console logs
AGENTS_EOF
)

    try_write_file AGENTS.md "${template//PROJECT_NAME_PLACEHOLDER/$project_name}"$'\n'
}

# ============================================================
# Interactive Mode
# ============================================================

# Run the interactive TUI wizard
# Usage: run_interactive_mode [prefill_name] [prefill_dir]
run_interactive_mode() {
    local prefill_name="${1:-}"
    local prefill_dir="${2:-}"

    # Pre-flight checks for interactive mode
    echo -e "${CYAN}Checking interactive mode requirements...${NC}"

    # Check 1: CI environment
    if is_ci_environment; then
        echo -e "${RED}Error: Interactive mode cannot run in CI environment${NC}" >&2
        echo -e "${YELLOW}Detected CI environment variables or TERM=dumb${NC}" >&2
        echo -e "${YELLOW}Use CLI mode instead: acfs newproj <project-name>${NC}" >&2
        return 1
    fi

    # Check 2: TTY requirement
    if ! is_stdin_tty; then
        echo -e "${RED}Error: Interactive mode requires a terminal (stdin is not a TTY)${NC}" >&2
        echo -e "${YELLOW}Cannot run in piped input mode${NC}" >&2
        echo -e "${YELLOW}Use CLI mode instead: acfs newproj <project-name>${NC}" >&2
        return 1
    fi

    if ! is_stdout_tty; then
        echo -e "${RED}Error: Interactive mode requires a terminal (stdout is not a TTY)${NC}" >&2
        echo -e "${YELLOW}Cannot run with redirected output${NC}" >&2
        echo -e "${YELLOW}Use CLI mode instead: acfs newproj <project-name>${NC}" >&2
        return 1
    fi

    # Check 3: Terminal size
    local size_error
    size_error=$(check_terminal_size 60 15) || {
        echo -e "${RED}Error: $size_error${NC}" >&2
        echo -e "${YELLOW}Please resize your terminal and try again${NC}" >&2
        return 1
    }

    # Check 4: TUI module availability
    local tui_error
    tui_error=$(check_tui_available) || {
        echo -e "${RED}Error: $tui_error${NC}" >&2
        echo -e "${YELLOW}The TUI wizard module may not be installed correctly${NC}" >&2
        echo -e "${YELLOW}Try reinstalling ACFS or use CLI mode${NC}" >&2
        return 1
    }

    echo -e "${GREEN}All checks passed, launching wizard...${NC}"
    echo ""

    # Source the screens module
    source "$NEWPROJ_SCRIPT_DIR/newproj_screens.sh"

    if [[ -z "${ACFS_SESSION_LOG:-}" ]]; then
        init_logging
    fi

    # Pre-fill state if arguments provided
    if [[ -n "$prefill_name" ]]; then
        echo -e "${CYAN}Pre-filling project name: $prefill_name${NC}"
        state_set "project_name" "$prefill_name"
    fi

    if [[ -n "$prefill_dir" ]]; then
        echo -e "${CYAN}Pre-filling project directory: $prefill_dir${NC}"
        state_set "project_dir" "$prefill_dir"
    fi

    # Run the wizard
    if run_wizard; then
        return 0
    else
        # Wizard was cancelled or failed
        echo ""
        echo -e "${YELLOW}Wizard cancelled or failed${NC}"
        return 1
    fi
}

main() {
    local project_name=""
    local project_dir=""
    local skip_br=false
    local skip_claude=false
    local skip_agents=false
    local interactive_mode=false
    local git_initialized=false
    local directory_identity=""
    local generated_content=""
    local -a initial_commit_paths=()

    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                print_help
                exit 0
                ;;
            -i|--interactive)
                interactive_mode=true
                shift
                ;;
            --no-br)
                skip_br=true
                shift
                ;;
            --no-claude)
                skip_claude=true
                shift
                ;;
            --no-agents)
                skip_agents=true
                shift
                ;;
            -*)
                echo -e "${RED}Unknown option: $1${NC}" >&2
                print_help
                exit 1
                ;;
            *)
                if [[ -z "$project_name" ]]; then
                    project_name="$1"
                elif [[ -z "$project_dir" ]]; then
                    project_dir="$1"
                else
                    echo -e "${RED}Too many arguments${NC}" >&2
                    print_help
                    exit 1
                fi
                shift
                ;;
        esac
    done

    # Handle interactive mode
    if [[ "$interactive_mode" == "true" ]]; then
        if [[ -n "$project_name" ]]; then
            local validation_error=""
            validation_error=$(validate_project_name "$project_name" 2>&1) || {
                echo -e "${RED}Error: $validation_error${NC}" >&2
                return 1
            }
        fi
        run_interactive_mode "$project_name" "$project_dir"
        return $?
    fi

    # Validate project name
    if [[ -z "$project_name" ]]; then
        echo -e "${RED}Error: Project name is required${NC}" >&2
        print_help
        exit 1
    fi

    local validation_error=""
    validation_error=$(validate_project_name "$project_name" 2>&1) || {
        echo -e "${RED}Error: $validation_error${NC}" >&2
        exit 1
    }

    # Set default directory
    # SAFEGUARD: When running in test environment, ALWAYS use /tmp to prevent pollution
    if [[ -n "${BATS_TEST_NAME:-}" || -n "${ACFS_TEST_MODE:-}" ]]; then
        if [[ -z "$project_dir" ]]; then
            project_dir="/tmp/acfs-test-$$/$project_name"
            echo -e "${YELLOW}Test mode detected: redirecting to $project_dir${NC}" >&2
        fi
    elif [[ -z "$project_dir" ]]; then
        # Honor ACFS_PROJECTS_DIR so the non-interactive CLI matches the
        # interactive wizard (screen_directory.sh::get_default_projects_dir),
        # defaulting to the canonical /data/projects when it is unset.
        project_dir="${ACFS_PROJECTS_DIR:-/data/projects}/$project_name"
    fi

    if declare -f normalize_path &>/dev/null; then
        local resolved_project_dir=""
        resolved_project_dir=$(normalize_path "$project_dir") || true
        if [[ -n "$resolved_project_dir" ]]; then
            project_dir="$resolved_project_dir"
        fi
    fi

    # Match the wizard flow: allow only a brand-new path or an existing empty directory.
    if [[ -e "$project_dir" ]]; then
        if [[ ! -d "$project_dir" ]]; then
            echo -e "${RED}Error: Path exists but is not a directory: $project_dir${NC}" >&2
            exit 1
        fi

        if [[ ! -r "$project_dir" || ! -x "$project_dir" ]]; then
            echo -e "${RED}Error: Cannot inspect existing directory: $project_dir${NC}" >&2
            exit 1
        fi

        if [[ ! -w "$project_dir" ]]; then
            echo -e "${RED}Error: Cannot write to existing directory: $project_dir${NC}" >&2
            exit 1
        fi

        local first_entry=""
        # "$dir/." so a symlinked target directory is inspected, not the link
        # (find -P on a bare symlink start point yields nothing => "empty").
        first_entry=$(find "$project_dir/." -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null) || {
            echo -e "${RED}Error: Cannot inspect existing directory: $project_dir${NC}" >&2
            exit 1
        }

        if [[ -n "$first_entry" ]]; then
            echo -e "${RED}Error: Directory already exists and is not empty: $project_dir${NC}" >&2
            echo -e "${YELLOW}Choose a new directory or move the existing contents first${NC}" >&2
            exit 1
        fi

        echo -e "${YELLOW}Warning: Directory $project_dir already exists but is empty${NC}"
    else
        local parent_dir=""
        parent_dir=$(dirname "$project_dir")
        if [[ ! -d "$parent_dir" ]]; then
            echo -e "${RED}Error: Parent directory does not exist: $parent_dir${NC}" >&2
            exit 1
        fi

        if [[ ! -w "$parent_dir" || ! -x "$parent_dir" ]]; then
            echo -e "${RED}Error: Cannot create entries in parent directory: $parent_dir${NC}" >&2
            exit 1
        fi
    fi

    echo -e "${CYAN}Creating project: $project_name${NC}"
    echo -e "${CYAN}Directory: $project_dir${NC}"
    echo ""

    # Create or reopen only an empty, unlinked directory. The earlier checks
    # are user-facing diagnostics, not permission to follow a later symlink.
    directory_identity=$(newproj_cli_directory "$project_dir" prepare) || return $?
    cd -- "$project_dir" || {
        echo -e "${RED}Error: Failed to enter project directory: $project_dir${NC}" >&2
        return 1
    }
    # From here on a failure leaves a partially-populated project.
    NEWPROJ_PARTIAL_DIR="$project_dir"
    # The shared writer tracks created paths for the TUI; CLI failures always
    # retain those paths and must never arm the legacy rollback mechanism.
    suspend_project_creation_cleanup || return $?
    newproj_cli_directory "$project_dir" verify "$directory_identity" || return $?

    # Initialize git if not already
    if [[ ! -d .git ]]; then
        echo -e "${GREEN}Initializing git repository...${NC}"
        newproj_run_project_command git init -b main || return $?
        newproj_cli_directory "$project_dir" verify "$directory_identity" || return $?
        git_initialized=true
        CREATED_ITEMS+=("Git repository")

        # Create README
        try_write_file README.md "# $project_name"$'\n' || return $?
        initial_commit_paths+=("README.md")
        CREATED_ITEMS+=("README.md")

        # Create universal .gitignore (patterns that apply to ALL project types)
        generated_content=$(cat << 'EOF'
# OS/Editor artifacts
.DS_Store
Thumbs.db
*~
*.swp
*.swo
.idea/
.vscode/
*.sublime-*

# Environment/secrets (never commit these)
.env
.env.*
!.env.example

# Logs
*.log
logs/
npm-debug.log*
yarn-debug.log*
yarn-error.log*

# Build artifacts (add project-specific patterns below)
dist/
build/
*.pyc
__pycache__/
node_modules/
.venv/
venv/

# Local AI agent settings
.claude/settings.local.json
EOF
        )
        try_write_file .gitignore "$generated_content"$'\n' || return $?
        initial_commit_paths+=(".gitignore")
        CREATED_ITEMS+=(".gitignore")

        # Create universal .ubsignore (patterns for UBS bug scanner)
        generated_content=$(cat << 'EOF'
# UBS ignore globs (keep bug scanner focused on source code)
# Patterns are evaluated relative to the project root.

# Dependencies / vendored (never scan third-party code)
node_modules/
**/node_modules/

# Python virtual environments
.venv/
venv/
.tox/

# Build outputs (scan source, not artifacts)
dist/
build/
.next/
out/
target/
*.egg-info/

# Test artifacts
coverage/
.coverage
htmlcov/
.pytest_cache/
playwright-report/
test-results/

# IDE/Editor
.idea/
.vscode/

# Package manager caches
.npm/
.pnpm-store/
.yarn/
EOF
        )
        try_write_file .ubsignore "$generated_content"$'\n' || return $?
        initial_commit_paths+=(".ubsignore")
        CREATED_ITEMS+=(".ubsignore")
    else
        echo -e "${CYAN}Git already initialized, skipping${NC}"
    fi

    # Initialize beads (br) if available and not skipped
    if [[ "$skip_br" == "false" ]]; then
        if command -v br &>/dev/null; then
            if [[ ! -d .beads ]]; then
                echo -e "${GREEN}Initializing beads (br)...${NC}"
                newproj_cli_directory "$project_dir" verify "$directory_identity" || return $?
                newproj_run_project_command br init || return $?
                newproj_cli_directory "$project_dir" verify "$directory_identity" || return $?
                # Only known shareable br outputs belong to this bootstrap.
                # Never sweep the directory: it also holds private databases
                # and may acquire unrelated work while initialization runs.
                local beads_path
                for beads_path in .beads/.gitignore .beads/config.yaml .beads/metadata.json \
                    .beads/issues.jsonl .beads/README.md; do
                    if [[ -f "$beads_path" && ! -L "$beads_path" ]]; then
                        initial_commit_paths+=("$beads_path")
                    fi
                done
                CREATED_ITEMS+=("Beads tracking (.beads/)")
            else
                echo -e "${CYAN}Beads already initialized, skipping${NC}"
            fi
        else
            echo -e "${YELLOW}Warning: br not found, skipping beads initialization${NC}"
            echo -e "${YELLOW}Install with: curl -fsSL https://agent-flywheel.com/install | bash -s -- --yes --only stack.beads_rust${NC}"
        fi
    fi

    # Create Claude settings if not skipped
    if [[ "$skip_claude" == "false" ]]; then
        newproj_cli_directory "$project_dir" commands "$directory_identity" || return $?
        local settings_path
        for settings_path in .claude/settings.local.json .claude/settings.toml; do
            if [[ -L "$settings_path" || ( -e "$settings_path" && ! -f "$settings_path" ) ]]; then
                printf 'Error: refusing unsafe existing Claude settings: %s\n' "$settings_path" >&2
                return 1
            fi
        done

        if [[ ! -f .claude/settings.local.json ]] && [[ ! -f .claude/settings.toml ]]; then
            echo -e "${GREEN}Creating Claude settings...${NC}"
            generated_content=$(newproj_claude_settings) || return $?
            try_write_file .claude/settings.local.json "$generated_content"$'\n' || return $?
            initial_commit_paths+=(".claude/settings.local.json")
            CREATED_ITEMS+=("Claude settings (.claude/settings.local.json)")
        else
            echo -e "${CYAN}Claude settings already exist, skipping${NC}"
        fi
    fi

    # Create AGENTS.md template if not skipped
    if [[ "$skip_agents" == "false" ]]; then
        newproj_cli_directory "$project_dir" verify "$directory_identity" || return $?
        if [[ -L AGENTS.md || ( -e AGENTS.md && ! -f AGENTS.md ) ]]; then
            printf '%s\n' 'Error: refusing unsafe existing AGENTS.md.' >&2
            return 1
        fi
        if [[ ! -f AGENTS.md ]]; then
            echo -e "${GREEN}Creating AGENTS.md template...${NC}"
            create_agents_template "$project_name" || return $?
            initial_commit_paths+=("AGENTS.md")
            CREATED_ITEMS+=("AGENTS.md (template)")
        else
            echo -e "${CYAN}AGENTS.md already exists, skipping${NC}"
        fi
    fi

    newproj_cli_directory "$project_dir" verify "$directory_identity" || return $?
    if [[ "$git_initialized" == "true" ]]; then
        local -a commit_paths=()
        local initial_path ignore_status diff_status
        for initial_path in "${initial_commit_paths[@]}"; do
            # Explicit paths otherwise make git add fail for ignored files
            # (in particular the intentionally local Claude settings).
            if newproj_run_project_command git check-ignore -q -- "$initial_path"; then
                continue
            else
                ignore_status=$?
                if [[ "$ignore_status" -ne 1 ]]; then
                    return "$ignore_status"
                fi
            fi
            newproj_run_project_command git add -- "$initial_path" || return $?
            commit_paths+=("$initial_path")
        done

        # Check if git user is configured before committing
        if newproj_run_project_command git config user.name &>/dev/null && \
            newproj_run_project_command git config user.email &>/dev/null; then
            if [[ ${#commit_paths[@]} -gt 0 ]]; then
                if newproj_run_project_command git diff --cached --quiet --ignore-submodules -- "${commit_paths[@]}"; then
                    : # No generated changes to commit.
                else
                    diff_status=$?
                    if [[ "$diff_status" -ne 1 ]]; then
                        return "$diff_status"
                    fi
                    # --only leaves any unrelated, already-staged work in
                    # the index instead of including it in our first commit.
                    newproj_run_project_command git commit --only -m "Initial commit" -- "${commit_paths[@]}" || return $?
                fi
            fi
        else
            echo -e "${YELLOW}Warning: Git user not configured, skipping initial commit${NC}"
            echo -e "${YELLOW}Run: git config --global user.name \"Your Name\"${NC}"
            echo -e "${YELLOW}     git config --global user.email \"you@example.com\"${NC}"
        fi
    fi

    newproj_cli_directory "$project_dir" verify "$directory_identity" || return $?
    # Print summary of what was created
    echo ""
    if [[ ${#CREATED_ITEMS[@]} -gt 0 ]]; then
        echo -e "${GREEN}Created:${NC}"
        for item in "${CREATED_ITEMS[@]}"; do
            echo -e "  ${GREEN}✓${NC} $item"
        done
    fi

    echo ""
    suspend_project_creation_cleanup || return $?
    NEWPROJ_PARTIAL_DIR=""
    echo -e "${GREEN}Project $project_name ready at $project_dir${NC}"
    echo ""
    echo "Next steps:"
    echo "  cd $project_dir"
    if [[ "$skip_agents" == "false" ]] && [[ -f AGENTS.md ]]; then
        echo "  # Edit AGENTS.md to customize for your project"
    fi
    if [[ "$skip_br" == "false" ]] && command -v br &>/dev/null; then
        echo "  br ready                    # Check for work"
        echo "  br create --title=\"...\"    # Create tasks"
    fi
    # Share the success screen's scoped provider guidance without initializing
    # the TUI or launching a process in non-interactive project creation.
    if [[ -r "$NEWPROJ_SCRIPT_DIR/newproj_screens/screen_success.sh" ]]; then
        # shellcheck source=newproj_screens/screen_success.sh
        source "$NEWPROJ_SCRIPT_DIR/newproj_screens/screen_success.sh"
        if ! newproj_print_agent_next_steps; then
            echo "  acfs doctor                 # Repair agent launch configuration"
        fi
    else
        echo "  acfs doctor                 # Check available coding agents"
    fi
}

# Only run main if script is executed directly, not sourced
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    # Only the executed script owns the EXIT trap; a sourcing caller (tests)
    # must not have its shell's traps replaced.
    trap _newproj_report_partial_on_exit EXIT
    main "$@"
fi
