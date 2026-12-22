"""Offline fixtures. No installed provider or SSH is invoked."""
import base64
import fcntl
import io
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from unittest.mock import patch
import urllib.error

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "hammerspoon"))
import quota_provider as q


class QuotaTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for fixture in (patch.dict(os.environ, CODEX_HOME=tmp.name, QUOTA_REMOTE_HOST=""),
                        patch.object(q, "BIN", self.root), patch.object(q, "DRAIN", .15)):
            fixture.start()
            self.addCleanup(fixture.stop)

    def fake(self, script, name="codex"):
        path = self.root / name
        path.write_text(f"#!{sys.executable}\n" + """
import json, os, sys, signal, time
from pathlib import Path
root = Path(__file__).parent
def read():
    return json.loads(input())
def send(**response):
    print(json.dumps(response), flush=True)
""" + script)
        path.chmod(0o700)

    def test_stdio(self):
        self.fake("""
assert sys.argv[1:] == ["app-server", "--listen", "stdio://"]
assert read()["method"] == "initialize"
send(method="notification")
send(id=1, result={})
assert read()["method"] == "initialized"
assert read()["method"] == "account/rateLimits/read"
send(id=8, error={"code": 403})
send(id=2, result={"accountId": "PRIVATE", "rateLimits": {
    "primary": {"windowDurationMins": 10080, "usedPercent": 93, "resetsAt": 1797901234},
    "secondary": None}})
assert sys.stdin.read() == ""
(root / "eof").touch()
""")
        self.assertEqual(q.collect("codex"), {"windows": [
            dict(kind="weekly", remaining=7, reset=1797901234)]})
        self.assertTrue((self.root / "eof").exists())

    def test_two_windows(self):
        result = {"rateLimits": {
            "primary": {"windowDurationMins": 300, "usedPercent": 17},
            "secondary": {"windowDurationMins": 10080, "usedPercent": 100}}}
        self.assertEqual([w["remaining"] for w in q.parse_codex(result)["windows"]], [83, 0])
        result["rateLimits"]["primary"]["usedPercent"] = 102
        with self.assertRaises(q.Failure):
            q.parse_codex(result)

    def test_rpc_null_error(self):
        self.fake("""
read()
send(id=1, result={}, error=None)
""")
        with q.child([self.root / "codex"], rpc=True) as proc:
            self.assertEqual(q.rpc_call(proc, 1, "initialize", {}, 3), {})

    def test_busy(self):
        fd = os.open(self.root, os.O_RDONLY)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX)
            self.assertEqual(q.collect("codex"), {"error": "busy"})
        finally:
            os.close(fd)

    def test_bad_json_and_denial(self):
        for script, failure in [
            ('print("PRIVATE")', "schema"),
            ('send(id=1, error={"code": 403, "message": "PRIVATE"})', "denied"),
            ('send(id=1, error={"message": "requires ChatGPT authentication"})', "denied"),
            ('send(id=1, error={"message": "PRIVATE"})', "rpc"),
        ]:
            self.fake(script)
            self.assertEqual(q.collect("codex"), {"error": failure})

    def test_init_timeout(self):
        self.fake("time.sleep(15)")
        with patch.object(q, "INIT_TIMEOUT", .2):
            self.assertEqual(q.collect("codex"), {"error": "init_timeout"})

    def assert_gone(self):
        pid = int((self.root / "pid").read_text())
        self.assert_group_gone(pid)
        with self.assertRaises(ChildProcessError):
            os.waitpid(pid, os.WNOHANG)

    def assert_group_gone(self, pid):
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            try:
                os.killpg(pid, 0)
            except ProcessLookupError:
                return
            except PermissionError:
                pass
            time.sleep(.01)
        self.fail(f"process group {pid} still exists")

    def assert_pid_gone(self, pid):
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                return
            except PermissionError:
                pass
            time.sleep(.01)
        self.fail(f"process {pid} still exists")

    def test_rpc_timeout_kills_group_and_reaps(self):
        self.fake("""
signal.signal(signal.SIGTERM, signal.SIG_IGN)
(root / "pid").write_text(str(os.getpid()))
read()
send(id=1, result={})
read()
read()
time.sleep(15)
""")
        with patch.object(q, "RPC_TIMEOUT", .2), patch.object(os, "killpg", wraps=os.killpg) as send:
            self.assertEqual(q.collect("codex"), {"error": "rpc_timeout"})
            self.assertEqual([c.args[1] for c in send.call_args_list if c.args[1]],
                             [signal.SIGTERM, signal.SIGKILL])
        self.assert_gone()

    def test_drain_reaps_group_after_leader_exits(self):
        self.fake("""
import subprocess
child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(15)"],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
(root / "pid").write_text(str(os.getpid()))
(root / "grandchild").write_text(str(child.pid))
""")
        with subprocess.Popen([self.root / "codex"], start_new_session=True) as proc:
            try:
                self.assertEqual(proc.wait(timeout=4), 0)
                pid = int((self.root / "grandchild").read_text())
                self.assertEqual(os.getpgid(pid), proc.pid)
                q.drain(proc, failed=False)
                # The orphan's new parent reaps it asynchronously.
                deadline = time.monotonic() + 3
                while time.monotonic() < deadline:
                    try:
                        os.killpg(proc.pid, 0)
                    except ProcessLookupError:
                        break
                    except PermissionError:
                        pass
                    time.sleep(.01)
                else:
                    self.fail(f"process group {proc.pid} still exists")
                self.assert_gone()
                self.assert_pid_gone(pid)
            finally:
                q.signal_group(proc.pid, signal.SIGKILL)

    def test_group_permission_error(self):
        with subprocess.Popen([sys.executable, "-c", "import time; time.sleep(15)"],
                              start_new_session=True) as proc:
            with patch.object(os, "killpg", side_effect=PermissionError):
                q.drain(proc, failed=True)
            self.assertEqual(proc.returncode, -signal.SIGKILL)

    def test_cancel_wrapper(self):
        self.fake("""
(root / "pid").write_text(str(os.getpid()))
time.sleep(15)
""")
        script = "import quota_provider as q; q.DRAIN=.1; q.BIN=q.Path(q.os.environ['CODEX_HOME']); print(q.collect('codex'))"
        with subprocess.Popen([sys.executable, "-B", "-c", script], stdout=subprocess.PIPE,
                              cwd=Path(q.__file__).parent) as wrapper:
            try:
                deadline = time.monotonic() + 4
                while not (self.root / "pid").exists() and time.monotonic() < deadline:
                    time.sleep(.01)
                wrapper.terminate()
                self.assertIn(b"cancelled", wrapper.communicate(timeout=4)[0])
            finally:
                if wrapper.poll() is None:
                    wrapper.kill()
        self.assert_gone()

        # Cancellation during cleanup must reap the group and stop later commands.
        self.fake("""
import subprocess
with open(root / "calls.log", "a") as handle:
    handle.write(" ".join(sys.argv[1:]) + "\\n")
if sys.argv[1:] == ["--version"]:
    print("1.6.0", flush=True)
    grand = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(15)"],
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    (root / "leader").write_text(str(os.getpid()))
    (root / "grandchild").write_text(str(grand.pid))
    sys.exit(0)
print("unexpected")
""", "agy")
        script = ("import quota_provider as q; q.DRAIN=1.5; q.BIN=q.Path(q.os.environ['CODEX_HOME']); "
                  "print(q.collect('agy'))")
        with subprocess.Popen([sys.executable, "-B", "-c", script], stdout=subprocess.PIPE,
                              cwd=Path(q.__file__).parent) as wrapper:
            try:
                deadline = time.monotonic() + 4
                while time.monotonic() < deadline:
                    if (self.root / "leader").exists() and (self.root / "grandchild").exists():
                        try:
                            os.kill(int((self.root / "leader").read_text()), 0)
                        except ProcessLookupError:
                            break
                        except PermissionError:
                            pass
                    time.sleep(.01)
                self.assertTrue((self.root / "grandchild").exists())
                wrapper.terminate()
                self.assertIn(b"cancelled", wrapper.communicate(timeout=4)[0])
            finally:
                if wrapper.poll() is None:
                    wrapper.kill()
        leader = int((self.root / "leader").read_text())
        grandchild = int((self.root / "grandchild").read_text())
        self.assert_group_gone(leader)
        self.assert_pid_gone(grandchild)
        self.assertEqual((self.root / "calls.log").read_text().splitlines(), ["--version"])

    @staticmethod
    def report():
        return {"status": "SUCCESS", "command": {"name": "usage", "data": {"groups": [
            {"name": name, "buckets": [
                {"window": "weekly", "remaining_fraction": 0, "reset_time": "2026-12-24T08:28:36Z"},
                {"window": "5h", "remaining_fraction": .81, "disabled": i == 1}]}
            for i, name in enumerate(("Gemini Models", "Claude and GPT models"))]}}}

    def test_aliases_and_redaction(self):
        for handle, alias in [("AlPhA", "A1"), ("beta", "B1"), ("gamma", "G1"),
                              ("unknown", None), ("alpha+extra", None)]:
            status = "Signed in as " + handle + "@" + "gmail.com (Google OAuth)."
            with patch.object(q, "agy_command", side_effect=["1.5.30", status, json.dumps(self.report()), status]):
                data = q.collect("remote")
                self.assertEqual(data.get("account"), alias)
                self.assertNotIn("@", json.dumps(data))
                self.assertEqual([w["remaining"] for w in data["windows"]], [0, 81, 0])
                self.assertEqual(data["windows"][0]["reset"], 1798100916)

    def test_fractional_resets(self):
        for digits in ("1", "12", "123", "1234", "12345", "123456", "123456789"):
            for clock, zone in (("08:28:36", "Z"), ("16:28:36", "+08:00")):
                report = self.report()
                bucket = report["command"]["data"]["groups"][0]["buckets"][0]
                bucket["reset_time"] = f"2026-12-24T{clock}.{digits}{zone}"
                self.assertEqual(q.parse_agy(report)[0]["reset"], 1798100916)

    def test_status_before_denial_keywords(self):
        status = "Signed in as " + "login.denied" + "@" + "example.org (Google OAuth)."
        with patch.object(q, "agy_command", side_effect=["1.6.0", status, json.dumps(self.report()), status]):
            self.assertEqual(q.collect("agy"), {"windows": q.parse_agy(self.report())})
        with patch.object(q, "agy_command", side_effect=["1.6.0", "Not signed in"]):
            self.assertEqual(q.collect("agy"), {"error": "denied"})

    def test_version_and_changed_identity(self):
        with patch.object(q, "agy_command", side_effect=["1.5.29"]):
            self.assertEqual(q.collect("agy"), {"error": "version"})
        with patch.object(q, "agy_command", side_effect=[
                "1.6.0", "Signed in as a" + "@" + "example.org", json.dumps(self.report()), "Signed in as b" + "@" + "example.org"]):
            self.assertEqual(q.collect("agy"), {"error": "changed"})
        with patch.object(q, "agy_command", side_effect=["1.6.0", "unrecognized", json.dumps(self.report())]):
            self.assertEqual(q.collect("agy"), {"error": "denied"})
        with patch.object(q, "agy_command", side_effect=[
                "1.6.0", "Signed in as alpha" + "@" + "gmail.com", json.dumps(self.report()), "unrecognized"]):
            self.assertEqual(q.collect("agy"), {"error": "denied"})

    def test_schema(self):
        status = "Signed in as alpha" + "@" + "gmail.com"
        for change in [{"window": "new"}, {"remaining_fraction": 1.1}, {"reset_time": "bad"},
                       {"remaining_fraction": None}, {"disabled": "false"}]:
            report = self.report()
            report["command"]["data"]["groups"][0]["buckets"][0].update(change)
            with patch.object(q, "agy_command", side_effect=["1.6.0", status, json.dumps(report), status]):
                self.assertEqual(q.collect("agy"), {"error": "schema"})

    def test_login_required(self):
        self.fake("""
if sys.argv[1] == "--version": print("1.6.0")
elif sys.argv[1:] == ["login", "--status"]: sys.exit(1)
else: (root / "unexpected").touch()
""", "agy")
        self.assertEqual(q.collect("agy"), {"error": "denied"})
        self.assertFalse((self.root / "unexpected").exists())

    def test_usage_timeout(self):
        self.fake("""
import subprocess
with open(root / "calls.log", "a") as handle:
    handle.write(" ".join(sys.argv[1:]) + "\\n")
if sys.argv[1] == "--version":
    print("1.6.0")
elif sys.argv[1:] == ["login", "--status"]:
    print("Signed in as " + "alpha" + "@" + "gmail.com")
elif sys.argv[1:] == ["usage", "--output-format", "json"]:
    (root / "pid").write_text(str(os.getpid()))
    grand = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(15)"],
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    (root / "grandchild").write_text(str(grand.pid))
    time.sleep(15)
else:
    (root / "unexpected").touch()
""", "agy")
        with patch.object(q, "USAGE_TIMEOUT", .2):
            self.assertEqual(q.collect("agy"), {"error": "timeout"})
        self.assert_gone()
        self.assert_pid_gone(int((self.root / "grandchild").read_text()))
        self.assertEqual((self.root / "calls.log").read_text().splitlines(), [
            "--version", "login --status", "usage --output-format json"])

    def test_ssh(self):
        with patch.object(q, "child") as child:
            self.assertEqual(q.collect("remote"), {"error": "missing"})
            child.assert_not_called()
        with patch.dict(os.environ, QUOTA_REMOTE_HOST="   "):
            with patch.object(q, "child") as child:
                self.assertEqual(q.collect("remote"), {"error": "missing"})
                child.assert_not_called()
        with patch.dict(os.environ, QUOTA_REMOTE_HOST="remote-host"):
            with patch.object(q, "child") as child:
                proc = child.return_value.__enter__.return_value
                proc.communicate.return_value = (b"", b"Permission denied PRIVATE")
                proc.returncode = 255
                self.assertEqual(q.collect("remote"), {"error": "ssh_auth"})
                argv = child.call_args.args[0]
                for arg in ("-nT", "-oStrictHostKeyChecking=yes", "-oBatchMode=yes",
                            "-oConnectTimeout=5", "-oServerAliveInterval=10", "remote-host"):
                    self.assertIn(arg, argv)
                self.assertIn("timeout -k 3s 15s agy --version", argv[-1])
                proc.returncode = 124
                self.assertEqual(q.collect("remote"), {"error": "version_timeout"})
                with self.assertRaisesRegex(q.Failure, "^timeout$"):
                    q.agy_command(True, ["usage", "--output-format", "json"], q.USAGE_TIMEOUT)
                self.assertIn("timeout -k 3s 30s agy usage", child.call_args.args[0][-1])

    @staticmethod
    def opencode_payload(rolling=25, weekly=40, monthly=60, weekly_status="ok"):
        return {"usage": {
            "rolling": {"status": "ok", "percent": rolling, "resetsAt": "2026-06-01T10:00:00.000Z"},
            "weekly": {"status": weekly_status, "percent": weekly, "resetsAt": "2026-06-08T00:00:00.000Z"},
            "monthly": {"status": "ok", "percent": monthly, "resetsAt": "2026-07-01T00:00:00.000Z"},
        }}

    def test_opencode_parse_and_schema(self):
        parsed = q.parse_opencode(self.opencode_payload(rolling=25, weekly=100, monthly=0, weekly_status="rate-limited"))
        self.assertEqual(parsed, {"windows": [
            {"kind": "session", "remaining": 75, "reset": 1780308000},
            {"kind": "weekly", "remaining": 0, "reset": 1780876800},
            {"kind": "monthly", "remaining": 100, "reset": 1782864000},
        ]})
        rate_limited_partial = q.parse_opencode(
            self.opencode_payload(rolling=10, weekly=40, monthly=50, weekly_status="rate-limited"))
        self.assertEqual([w["remaining"] for w in rate_limited_partial["windows"]], [90, 0, 50])
        for bad in (
            {},
            {"usage": {}},
            {"usage": {**self.opencode_payload()["usage"], "rolling": {
                "status": "unknown", "percent": 1, "resetsAt": "2026-06-01T10:00:00.000Z"}}},
            {"usage": {**self.opencode_payload()["usage"], "weekly": {
                "status": "ok", "percent": 101, "resetsAt": "2026-06-08T00:00:00.000Z"}}},
            {"usage": {**self.opencode_payload()["usage"], "weekly": {
                "status": "ok", "percent": 10.5, "resetsAt": "2026-06-08T00:00:00.000Z"}}},
            {"usage": {**self.opencode_payload()["usage"], "monthly": {
                "status": "ok", "percent": True, "resetsAt": "2026-07-01T00:00:00.000Z"}}},
            {"usage": {**self.opencode_payload()["usage"], "monthly": {
                "status": "ok", "percent": False, "resetsAt": "2026-07-01T00:00:00.000Z"}}},
            {"usage": {**self.opencode_payload()["usage"], "monthly": {
                "status": "ok", "percent": -1, "resetsAt": "2026-07-01T00:00:00.000Z"}}},
            {"usage": {**self.opencode_payload()["usage"], "monthly": {
                "status": "ok", "percent": 10, "resetsAt": "bad"}}},
        ):
            with patch.object(q, "opencode_key", return_value="FIXTURE_KEY"), \
                    patch.object(q, "opencode_usage", side_effect=lambda _: q.parse_opencode(bad)):
                self.assertEqual(q.collect("opencode"), {"error": "schema"})

    def test_opencode_provider_key(self):
        self.assertEqual(
            q.opencode_provider_key({"providers": [
                {"id": "other", "key": "IGNORED"},
                {"id": "opencode-go", "key": "KEY_TOP"},
            ]}),
            "KEY_TOP",
        )
        self.assertEqual(
            q.opencode_provider_key({"providers": [
                {"id": "opencode-go", "options": {"apiKey": "KEY_OPT"}},
            ]}),
            "KEY_OPT",
        )
        for bad in (
            {"providers": []},
            {"providers": [{"id": "opencode-go", "key": ""}]},
            {"providers": [{"id": "opencode-go", "key": "bad key"}]},
        ):
            with self.assertRaisesRegex(q.Failure, "^denied$"):
                q.opencode_provider_key(bad)
        for bad_schema in ({}, {"all": []}):
            with self.assertRaisesRegex(q.Failure, "^schema$"):
                q.opencode_provider_key(bad_schema)

    def test_opencode_local_key_auth_and_large_payload(self):
        fixture_value = "SYNTHETIC_KEY_VALUE"
        body = json.dumps({
            "providers": [{
                "id": "opencode-go",
                "key": fixture_value,
                "padding": "x" * (128 * 1024),
            }],
            "default": {},
        }).encode()
        seen_requests = []
        auth_holder = {}

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                auth_header = self.headers.get("Authorization")
                expected = auth_holder.get("expected")
                matched = bool(expected) and auth_header == expected
                seen_requests.append((self.path, matched))
                if not matched:
                    self.send_response(401)
                    self.end_headers()
                    return
                if self.path == "/global/health":
                    out = b'{"healthy": true}'
                elif self.path == "/config/providers":
                    out = body
                else:
                    self.send_response(404)
                    self.end_headers()
                    return
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(out)))
                self.end_headers()
                self.wfile.write(out)

            def log_message(self, *_):
                pass

        server = HTTPServer((q.LOOPBACK, 0), Handler)
        port = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.shutdown)
        self.addCleanup(server.server_close)
        self.fake("time.sleep(15)", "opencode")

        real_child = q.child

        def capturing_child(argv, rpc=False, quiet=False, env=None):
            username = (env or {}).get("OPENCODE_SERVER_USERNAME", "")
            pw = (env or {}).get("OPENCODE_SERVER_PASSWORD", "")
            self.assertEqual(username, "opencode")
            self.assertGreaterEqual(len(pw), 32)
            self.assertNotIn(pw, " ".join(str(part) for part in argv))
            auth_holder["expected"] = "Basic " + base64.b64encode(
                f"{username}:{pw}".encode("utf-8")
            ).decode("ascii")
            return real_child(argv, rpc=rpc, quiet=quiet, env=env)

        with patch.dict(os.environ, {"OPENCODE_API_KEY": ""}), \
                patch.object(q, "free_port", return_value=port), \
                patch.object(q, "child", side_effect=capturing_child):
            self.assertEqual(q.opencode_key(), fixture_value)
        self.assertEqual(seen_requests, [
            ("/global/health", True),
            ("/config/providers", True),
        ])
        # Unauthenticated request to the same server must be rejected.
        with self.assertRaisesRegex(q.Failure, "^exit$"):
            q.local_json(f"http://{q.LOOPBACK}:{port}/config/providers", 5, "exit", q.OPENCODE_PROVIDER_MAX_BYTES)
        # Oversized payload still fails with schema.
        with patch.dict(os.environ, {"OPENCODE_API_KEY": ""}), \
                patch.object(q, "free_port", return_value=port), \
                patch.object(q, "child", side_effect=capturing_child), \
                patch.object(q, "OPENCODE_PROVIDER_MAX_BYTES", 65536):
            self.assertEqual(q.collect("opencode"), {"error": "schema"})

    def test_opencode_rejects_cross_origin_redirects(self):
        target_hits = []

        class TargetHandler(BaseHTTPRequestHandler):
            def do_GET(self):
                target_hits.append((self.path, self.headers.get("Authorization")))
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"{}")

            def log_message(self, *_):
                pass

        target = HTTPServer((q.LOOPBACK, 0), TargetHandler)
        target_url = f"http://{q.LOOPBACK}:{target.server_address[1]}/leak"
        threading.Thread(target=target.serve_forever, daemon=True).start()
        self.addCleanup(target.shutdown)
        self.addCleanup(target.server_close)

        class RedirectHandler(BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(302)
                self.send_header("Location", target_url)
                self.end_headers()

            def log_message(self, *_):
                pass

        redirector = HTTPServer((q.LOOPBACK, 0), RedirectHandler)
        redirect_url = f"http://{q.LOOPBACK}:{redirector.server_address[1]}/start"
        threading.Thread(target=redirector.serve_forever, daemon=True).start()
        self.addCleanup(redirector.shutdown)
        self.addCleanup(redirector.server_close)

        with self.assertRaisesRegex(q.Failure, "^rpc$"):
            q.local_json(redirect_url, 5, "exit", headers={"Authorization": "Basic ZHVtbXk="})
        with patch.object(q, "OPENCODE_USAGE_URL", redirect_url):
            with self.assertRaisesRegex(q.Failure, "^rpc$"):
                q.opencode_usage("FIXTURE_BEARER")
        self.assertEqual(target_hits, [])

    def test_opencode_cancel_during_cleanup_skips_remote_usage(self):
        self.fake("time.sleep(15)", "opencode")
        real_drain = q.drain
        drain_failed = []

        def cancel_in_drain(proc, failed, cancelled=None):
            drain_failed.append(failed)
            os.kill(os.getpid(), signal.SIGTERM)
            return real_drain(proc, failed, cancelled)

        with patch.dict(os.environ, {"OPENCODE_API_KEY": ""}), \
                patch.object(q, "wait_opencode", return_value=None), \
                patch.object(q, "local_json", return_value={"providers": [{"id": "opencode-go", "key": "FIXTURE"}]}), \
                patch.object(q, "drain", side_effect=cancel_in_drain), \
                patch.object(q, "opencode_usage") as mock_usage:
            self.assertEqual(q.collect("opencode"), {"error": "cancelled"})
            self.assertEqual(drain_failed, [False])
            mock_usage.assert_not_called()

    def test_opencode_env_key_and_usage_errors_redact_marker(self):
        fixture_value = "PRIVATE_OPENCODE_MARKER"

        class FakeResp:
            def __init__(self, payload, status=200):
                self.status = status
                self._payload = payload

            def read(self, n=-1):
                return self._payload if n < 0 else self._payload[:n]

            def __enter__(self):
                return self

            def __exit__(self, *_):
                return False

        def http_err(code):
            return urllib.error.HTTPError(
                q.OPENCODE_USAGE_URL, code, fixture_value, {}, io.BytesIO(fixture_value.encode()))

        with patch.dict(os.environ, {"OPENCODE_API_KEY": fixture_value}):
            with patch.object(q.REMOTE_OPENER, "open",
                              return_value=FakeResp(json.dumps(self.opencode_payload()).encode())) as mock_open:
                res = q.collect("opencode")
                self.assertEqual([w["remaining"] for w in res["windows"]], [75, 60, 40])
                self.assertNotIn(fixture_value, json.dumps(res))
                req = mock_open.call_args.args[0]
                self.assertEqual(req.full_url, q.OPENCODE_USAGE_URL)
                self.assertEqual(req.get_header("Authorization"), "Bearer " + fixture_value)

            for side_effect, expected in (
                (http_err(401), "denied"),
                (http_err(403), "entitlement"),
                (http_err(429), "rpc"),
                (http_err(503), "rpc"),
                (q.Failure("rpc"), "rpc"),
                (socket.timeout(fixture_value), "rpc_timeout"),
                (urllib.error.URLError(socket.timeout(fixture_value)), "rpc_timeout"),
                (urllib.error.URLError(fixture_value), "exit"),
                (OSError(fixture_value), "exit"),
            ):
                with patch.object(q.REMOTE_OPENER, "open", side_effect=side_effect):
                    res = q.collect("opencode")
                    self.assertEqual(res, {"error": expected})
                    self.assertNotIn(fixture_value, json.dumps(res))

            for payload in (
                b"not-json " + fixture_value.encode(),
                b"x" * 262145,
            ):
                with patch.object(q.REMOTE_OPENER, "open", return_value=FakeResp(payload)):
                    res = q.collect("opencode")
                    self.assertEqual(res, {"error": "schema"})
                    self.assertNotIn(fixture_value, json.dumps(res))

        with patch.dict(os.environ, {"OPENCODE_API_KEY": "bad key"}):
            self.assertEqual(q.collect("opencode"), {"error": "denied"})


if __name__ == "__main__":
    unittest.main()
