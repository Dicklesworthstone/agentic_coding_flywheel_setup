"""Exercise the generated credential bridge as a real isolated stdio process."""
import ast
import contextlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import ssl
import subprocess
import sys
import tempfile
import threading
import time
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/lib/newproj.sh"
TOKEN_ENV = "ACFS_TEST_MAIL_BRIDGE_TOKEN"
TOKEN = "private-transport-test-credential"


class AgentMailBridgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        embedded = SCRIPT.read_text().split("<<'ACFS_BOOTSTRAP_PY'\n", 1)[1].split("\nACFS_BOOTSTRAP_PY\n", 1)[0]
        function = next(node for node in ast.parse(embedded).body
                        if isinstance(node, ast.FunctionDef) and node.name == "mail_bridge_source")
        cls.source = ast.literal_eval(next(node for node in function.body if isinstance(node, ast.Return)).value)

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="acfs-agy-transport-")
        self.addCleanup(self.temporary.cleanup)
        self.base = Path(self.temporary.name)
        self.bridge = self.base / "project with spaces" / ".agents" / "agent_mail_mcp.py"
        self.bridge.parent.mkdir(parents=True)
        self.bridge.write_text(self.source)

    @staticmethod
    def request(identifier=1, method="tools/list", params=None):
        message = {"jsonrpc": "2.0", "id": identifier, "method": method}
        if params is not None:
            message["params"] = params
        return message

    @staticmethod
    def reply(handler, payload=None, status=200, content_type="application/json", headers=None):
        body = payload if isinstance(payload, bytes) else (json.dumps(payload).encode() if payload is not None else b"")
        handler.send_response(status)
        handler.send_header("Content-Type", content_type)
        handler.send_header("Content-Length", str(len(body)))
        for name, value in (headers or {}).items():
            handler.send_header(name, value)
        handler.end_headers()
        handler.wfile.write(body)
        handler.wfile.flush()

    @contextlib.contextmanager
    def service(self, respond=None, tls=None):
        calls = []
        test = self

        class Handler(BaseHTTPRequestHandler):
            def do_POST(self):
                message = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                calls.append({"message": message, "headers": dict(self.headers), "path": self.path})
                try:
                    if respond:
                        respond(self, message)
                    elif "method" not in message or "id" not in message:
                        test.reply(self, status=202)
                    else:
                        test.reply(self, {"jsonrpc": "2.0", "id": message["id"], "result": {"tools": []}})
                except (BrokenPipeError, ConnectionResetError):
                    pass

            def do_GET(self):
                calls.append({"method": "GET", "path": self.path})
                test.reply(self, status=405)

            def log_message(self, *args):
                pass

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        if tls:
            server.socket = tls.wrap_socket(server.socket, server_side=True)
        thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True)
        thread.start()
        try:
            yield ("https" if tls else "http") + "://127.0.0.1:%s/mcp/" % server.server_port, calls
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=2)

    def run_bridge(self, url, messages=None, *, token_env=TOKEN_ENV, env=None, options=(), raw=None):
        environment = os.environ.copy()
        environment[TOKEN_ENV] = TOKEN
        for name, value in (env or {}).items():
            if value is None:
                environment.pop(name, None)
            else:
                environment[name] = value
        command = [sys.executable, "-I", str(self.bridge), "--url", url]
        if token_env is not None:
            command += ["--token-env", token_env]
        command += list(options)
        input_text = raw if raw is not None else "".join(json.dumps(message) + "\n" for message in (messages or [self.request()]))
        result = subprocess.run(command, input=input_text, capture_output=True, text=True,
                                env=environment, cwd=self.bridge.parent, timeout=8)
        output = [json.loads(line) for line in result.stdout.splitlines()]
        self.assertNotIn(TOKEN, result.stdout + result.stderr)
        self.assertNotIn("Traceback", result.stderr)
        return result, output

    def test_json_handshake_preserves_ids_session_protocol_and_notifications(self):
        def respond(handler, message):
            if message.get("method") == "initialize":
                self.reply(handler, {"jsonrpc": "2.0", "id": message["id"], "result": {
                    "protocolVersion": "2025-11-25", "capabilities": {},
                    "serverInfo": {"name": "inert-agent-mail", "version": "test"}}},
                    headers={"MCP-Session-Id": "private-session-7"})
            elif "method" not in message or "id" not in message:
                self.reply(handler, status=202)
            elif message["id"] == "tool-error":
                self.reply(handler, {"jsonrpc": "2.0", "id": message["id"],
                                     "error": {"code": -32602, "message": "unknown project"}})
            else:
                self.reply(handler, {"jsonrpc": "2.0", "id": message["id"], "result": {"tools": []}})

        messages = [self.request(0, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {}}),
                    {"jsonrpc": "2.0", "method": "notifications/initialized"},
                    self.request("0001"), self.request(9007199254740993), self.request("tool-error"),
                    {"jsonrpc": "2.0", "id": "server-ack", "result": {}}]
        with self.service(respond) as (url, calls):
            result, output = self.run_bridge(url, messages)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([m["id"] for m in output], [0, "0001", 9007199254740993, "tool-error"])
        self.assertEqual([call["message"] for call in calls], messages)
        self.assertEqual(output[-1]["error"]["code"], -32602)
        for index, call in enumerate(calls):
            self.assertEqual(call["path"], "/mcp/")
            self.assertEqual(call["headers"]["Authorization"], "Bearer " + TOKEN)
            self.assertEqual(call["headers"]["Accept"], "application/json, text/event-stream")
            self.assertEqual(call["headers"].get("MCP-Session-Id"), "private-session-7" if index else None)
            self.assertEqual(call["headers"].get("MCP-Protocol-Version"), "2025-11-25" if index else None)

    def test_sse_notifications_and_multiline_result_finish_without_waiting_for_eof(self):
        release = threading.Event()
        notification = {"jsonrpc": "2.0", "method": "notifications/progress", "params": {"progress": 1}}
        expected = {"jsonrpc": "2.0", "id": "sse", "result": {"tools": []}}
        body = (": keepalive\r\nid: first\r\ndata:\r\n\r\n"
                "event: message\r\ndata: " + json.dumps(notification) + "\r\n\r\n"
                "data: {\r\ndata: \"jsonrpc\":\"2.0\",\"id\":\"sse\",\r\n"
                "data: \"result\":{\"tools\":[]}}\r\n\r\n").encode()

        def respond(handler, message):
            handler.send_response(200)
            handler.send_header("Content-Type", "text/event-stream; charset=utf-8")
            handler.send_header("Content-Length", str(len(body) + 1024))
            handler.end_headers()
            handler.wfile.write(body)
            handler.wfile.flush()
            release.wait(3)

        try:
            with self.service(respond) as (url, calls):
                result, output = self.run_bridge(url, [self.request("sse")], options=("--timeout-seconds", "1"))
                release.set()
        finally:
            release.set()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output, [notification, expected])
        self.assertEqual(len(calls), 1)

    def test_missing_invalid_credentials_and_names_never_reach_service(self):
        with self.service() as (url, calls):
            for token in (None, "", "has space", "newline\nsecret", "x" * 8193):
                with self.subTest(token_length=None if token is None else len(token)):
                    result, output = self.run_bridge(url, env={TOKEN_ENV: token})
                    self.assertNotEqual(result.returncode, 0)
                    self.assertEqual(output, [])
                    self.assertIn("missing or invalid", result.stderr)
            for name in ("lowercase", "A-B", "A" * 129):
                result, output = self.run_bridge(url, token_env=name)
                self.assertNotEqual(result.returncode, 0)
            self.assertEqual(calls, [])

    def test_ambient_proxies_and_credentials_are_not_used(self):
        with self.service() as (url, calls):
            result, output = self.run_bridge(url, token_env=None, env={
                "http_proxy": "http://127.0.0.1:1", "HTTP_PROXY": "http://127.0.0.1:1",
                "HTTPS_PROXY": "http://127.0.0.1:1", "ALL_PROXY": "http://127.0.0.1:1",
                "NO_PROXY": "", "AGENT_MAIL_TOKEN": "ambient-secret", "HTTP_BEARER_TOKEN": "ambient-secret"})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("Authorization", calls[0]["headers"])
        self.assertEqual(output[0]["result"], {"tools": []})

    def test_http_errors_and_redirects_are_sanitized_without_replay(self):
        for status in (307, 401, 404, 500):
            with self.subTest(status=status):
                def respond(handler, message):
                    self.reply(handler, (TOKEN + " private-error-body").encode(), status=status,
                               headers={"Location": "/redirected/"})

                with self.service(respond) as (url, calls):
                    result, output = self.run_bridge(url, [self.request("original"), self.request("later")])
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(len(calls), 1)
                self.assertEqual(calls[0]["path"], "/mcp/")
                self.assertEqual(output[0]["id"], "original")
                self.assertIn(str(status), output[0]["error"]["message"])
                self.assertNotIn("private-error-body", result.stdout + result.stderr)

    def test_invalid_or_mismatched_server_responses_are_not_forwarded(self):
        responses = [b"not-json " + TOKEN.encode(), b"[]", b'{"jsonrpc":"2.0","id":1,"result":NaN}',
                     b'{"jsonrpc":"2.0","id":1,"result":1e999}',
                     b'{"jsonrpc":"2.0","id":1,"id":1,"result":{}}',
                     {"jsonrpc": "2.0", "id": "1", "result": {}},
                     {"jsonrpc": "2.0", "id": True, "result": {}},
                     {"jsonrpc": "2.0", "id": 1, "result": {}, "error": {}},
                     {"jsonrpc": "2.0", "id": 1, "error": TOKEN}]
        for payload in responses:
            with self.subTest(payload_type=type(payload).__name__):
                with self.service(lambda h, m: self.reply(h, payload)) as (url, calls):
                    result, output = self.run_bridge(url)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(len(output), 1)
                self.assertEqual(output[0]["id"], 1)
                self.assertEqual(output[0]["error"]["code"], -32000)

    def test_server_requests_and_incomplete_streams_fail_without_replay(self):
        payloads = [(b'data: {"jsonrpc":"2.0","id":"server","method":"sampling/createMessage"}\n\n',
                     "server-initiated"),
                    (b": keepalive\n\n", "ended before its result")]
        for payload, reason in payloads:
            with self.subTest(reason=reason):
                with self.service(lambda h, m: self.reply(h, payload, content_type="text/event-stream")) as (url, calls):
                    result, output = self.run_bridge(url)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(len(calls), 1)
                self.assertEqual(output[0]["id"], 1)
                self.assertIn(reason, output[0]["error"]["message"])

    def test_both_response_formats_have_a_body_limit(self):
        for content_type in ("application/json", "text/event-stream"):
            with self.subTest(content_type=content_type):
                with self.service(lambda h, m: self.reply(h, b" " * (8 * 1024 * 1024 + 1),
                                                        content_type=content_type)) as (url, calls):
                    result, output = self.run_bridge(url)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("exceeds 8 MiB", output[0]["error"]["message"])

    def test_absolute_deadline_stops_slow_headers_and_slow_body(self):
        for headers in (True, False):
            stopped = threading.Event()

            def respond(handler, message):
                if headers:
                    payload = b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n"
                else:
                    handler.send_response(200)
                    handler.send_header("Content-Type", "application/json")
                    handler.send_header("Content-Length", "999")
                    handler.end_headers()
                    payload = b'{"jsonrpc":"2.0","id":1,"result":{}}'
                for byte in payload:
                    handler.connection.sendall(bytes([byte]))
                    if stopped.wait(0.03):
                        return

            try:
                with self.subTest(headers=headers), self.service(respond) as (url, calls):
                    started = time.monotonic()
                    result, output = self.run_bridge(url, options=("--timeout-seconds", "0.25"))
                    stopped.set()
                    self.assertLess(time.monotonic() - started, 2)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("deadline exceeded", output[0]["error"]["message"])
                    self.assertEqual(len(calls), 1)
            finally:
                stopped.set()

    def test_absolute_deadline_also_covers_tls_trust_store_loading(self):
        certificate_pipe = self.base / "blocked-ca.pem"
        os.mkfifo(certificate_pipe)
        with self.service() as (url, calls):
            started = time.monotonic()
            result, output = self.run_bridge(url.replace("http://", "https://"),
                                            env={"SSL_CERT_FILE": str(certificate_pipe)},
                                            options=("--timeout-seconds", "0.1"))
        self.assertLess(time.monotonic() - started, 2)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(calls, [])
        self.assertIn("deadline exceeded", output[0]["error"]["message"])

    def test_unsafe_endpoints_fail_before_network(self):
        with self.service() as (url, calls):
            for invalid in (url + "?token=secret", url + "#secret", url.replace("127.0.0.1", "user:secret@127.0.0.1"),
                            url.replace("127.0.0.1", "localhost"), url + "\n", url + "${SECRET}/", url[:-1],
                            "http://remote.example/mcp/", "https://127.0.0.1:99999/mcp/"):
                with self.subTest(url_kind=invalid.split(":", 1)[0]):
                    result, output = self.run_bridge(invalid)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertEqual(output, [])
            self.assertEqual(calls, [])

    def test_https_verifies_certificate_and_uses_trusted_ca(self):
        openssl = shutil.which("openssl")
        if not openssl:
            self.skipTest("OpenSSL is required to create an ephemeral localhost TLS certificate")
        cert, key = self.base / "server.crt", self.base / "server.key"
        created = subprocess.run([openssl, "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                                  "-subj", "/CN=127.0.0.1", "-addext", "subjectAltName=IP:127.0.0.1",
                                  "-keyout", str(key), "-out", str(cert)], capture_output=True, timeout=10)
        self.assertEqual(created.returncode, 0, created.stderr.decode())
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert, key)
        with self.service(tls=context) as (url, calls):
            rejected, output = self.run_bridge(url, env={"SSL_CERT_FILE": None, "SSL_CERT_DIR": None})
            self.assertNotEqual(rejected.returncode, 0)
            self.assertEqual(calls, [])
            accepted, output = self.run_bridge(url, env={"SSL_CERT_FILE": str(cert)})
            self.assertEqual(accepted.returncode, 0, accepted.stderr)
            self.assertEqual(len(calls), 1)

    def test_isolated_launch_ignores_project_and_pythonpath_shadowing(self):
        (self.bridge.parent / "json.py").write_text('raise RuntimeError("project-shadow-loaded")\n')
        with self.service() as (url, calls):
            result, output = self.run_bridge(url, env={"PYTHONPATH": str(self.bridge.parent)})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("project-shadow-loaded", result.stderr)
        self.assertEqual(len(calls), 1)


if __name__ == "__main__":
    unittest.main()
