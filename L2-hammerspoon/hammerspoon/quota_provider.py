"""One query per invocation. Only normalized windows, aliases and error codes leave here."""
import base64
import contextlib
import datetime
import fcntl
import json
import os
import re
import secrets
import signal
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

BIN = Path.home() / ".local/bin"
SSH = [
    "/usr/bin/ssh", "-nT", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes",
    "-oUpdateHostKeys=no", "-oConnectTimeout=5", "-oServerAliveInterval=10",
    "-oServerAliveCountMax=2", "-oControlPath=none", "-oClearAllForwardings=yes",
    "-oForwardAgent=no", "-oPermitLocalCommand=no", "--",
]
DRAIN = 3
INIT_TIMEOUT = 30
RPC_TIMEOUT = 10
USAGE_TIMEOUT = 30
OPENCODE_USAGE_URL = "https://opencode.ai/inference/go/v1/usage"
OPENCODE_USAGE_TIMEOUT = 15
OPENCODE_SERVER_TIMEOUT = 15
OPENCODE_PROVIDER_MAX_BYTES = 4 * 1024 * 1024
OPENCODE_FALLBACK = Path.home() / ".opencode/bin/opencode"
LOOPBACK = ".".join(("127", "0", "0", "1"))
ALIASES = {"alpha": "A1", "beta": "B1", "gamma": "G1"}


class Failure(Exception):
    """The argument must be a fixed, non-sensitive error code."""


def require(condition):
    if not condition:
        raise Failure("schema")


def remote_host():
    host = os.environ.get("QUOTA_REMOTE_HOST", "").strip()
    if not host or any(char.isspace() for char in host):
        raise Failure("missing")
    return host


def denied(message):
    return re.search(r"(?i)\b(401|403|429|unauthenticated|unauthorized|forbidden|denied|"
                     r"not (?:logged|signed) in|log[ -]?in|sign[ -]?in|auth(?:entication)? "
                     r"(?:required|failed|expired)|invalid_grant|permission_denied|"
                     r"requires? (?:chatgpt )?authentication|invalid credentials|not authenticated|"
                     r"too many requests|rate limit exceeded|access refused)\b", message)


def signal_group(pid, sig):
    try:
        os.killpg(pid, sig)
    except (ProcessLookupError, PermissionError):
        return False
    return True


def group_exists(pid):
    try:
        os.killpg(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


def drain(proc, failed, cancelled=None):
    cancelled = cancelled or (lambda: False)
    # EOF is the normal stdio shutdown. On failure give the whole group TERM first.
    terminated = failed or cancelled()
    if terminated:
        signal_group(proc.pid, signal.SIGTERM)
    deadline = time.monotonic() + DRAIN
    while True:
        if not terminated and cancelled():
            terminated = True
            signal_group(proc.pid, signal.SIGTERM)
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            break
        try:
            proc.communicate(timeout=min(0.05, remaining))
            break
        except subprocess.TimeoutExpired:
            continue
    # A child can close its pipes and outlive the leader.
    while time.monotonic() < deadline:
        if not terminated and cancelled():
            terminated = True
            signal_group(proc.pid, signal.SIGTERM)
        if not group_exists(proc.pid):
            break
        time.sleep(0.05)
    if terminated or group_exists(proc.pid):
        if not signal_group(proc.pid, signal.SIGKILL) and proc.poll() is None:
            with contextlib.suppress(ProcessLookupError, PermissionError):
                proc.kill()
    proc.wait()


@contextlib.contextmanager
def child(argv, rpc=False, quiet=False, env=None):
    # Defer cancellation while Popen establishes the process group and while reaping.
    cancelled = False

    def cancel(*_):
        nonlocal cancelled
        cancelled = True

    def interrupt(*_):
        raise Failure("cancelled")

    previous = signal.signal(signal.SIGTERM, cancel)
    try:
        with subprocess.Popen(argv, start_new_session=True, cwd=Path.home(), env=env,
                              stdin=subprocess.PIPE if rpc else subprocess.DEVNULL,
                              stdout=subprocess.DEVNULL if quiet else subprocess.PIPE,
                              stderr=subprocess.DEVNULL if rpc or quiet else subprocess.PIPE) as proc:
            failed = True
            try:
                signal.signal(signal.SIGTERM, interrupt)
                if cancelled:
                    interrupt()
                yield proc
                failed = False
            finally:
                signal.signal(signal.SIGTERM, cancel)
                signal.setitimer(signal.ITIMER_REAL, 0)
                drain(proc, failed or cancelled, lambda: cancelled)
        if cancelled:
            raise Failure("cancelled")
    finally:
        signal.signal(signal.SIGTERM, previous)


def rpc_call(proc, request_id, method, params, timeout):
    def expired(*_):
        raise Failure("init_timeout" if request_id == 1 else "rpc_timeout")

    previous = signal.signal(signal.SIGALRM, expired)
    try:
        signal.setitimer(signal.ITIMER_REAL, timeout)
        msg = {"id": request_id, "method": method, "params": params}
        proc.stdin.write(json.dumps(msg).encode() + b"\n")
        proc.stdin.flush()
        while True:
            line = proc.stdout.readline(1024 * 1024)
            if not line:
                raise Failure("exit")
            reply = json.loads(line)
            if reply.get("id") != request_id:
                continue
            if reply.get("error") is not None:
                raise Failure("denied" if denied(json.dumps(reply["error"])) else "rpc")
            require(isinstance(reply["result"], dict))
            return reply["result"]
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, previous)


def window(kind, percent, reset, group=None):
    require(type(percent) in (int, float) and 0 <= percent <= 100)
    require(reset is None or (type(reset) is int and 0 < reset < 2**34))
    data = dict(kind=kind, remaining=percent)
    if reset is not None:
        data["reset"] = reset
    if group:
        data["group"] = group
    return data


def parse_codex(result):
    limits = result["rateLimits"]
    windows = []
    kinds = {300: "session", 10080: "weekly", 43200: "monthly"}
    for key in ("primary", "secondary"):
        item = limits.get(key)
        if item is None:
            continue
        kind = kinds[item["windowDurationMins"]]
        require(type(item["usedPercent"]) in (int, float))
        windows.append(window(kind, 100 - item["usedPercent"], item.get("resetsAt")))
    require(windows and len({w["kind"] for w in windows}) == len(windows))
    return {"windows": windows}


def codex():
    home = Path(os.environ.get("CODEX_HOME") or ".codex")
    home = Path.home() / home  # Resolve relative homes like the CLI launched below.
    # Lock the directory inode itself. No lock file to race, clean up or leave behind.
    fd = os.open(home, os.O_RDONLY | os.O_DIRECTORY)
    try:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Failure("busy")
        with child([BIN / "codex", "app-server", "--listen", "stdio://"], rpc=True) as proc:
            rpc_call(proc, 1, "initialize", {"clientInfo": {"name": "quota_menu", "version": "1"}},
                     INIT_TIMEOUT)
            proc.stdin.write(b'{"method":"initialized","params":{}}\n')
            result = rpc_call(proc, 2, "account/rateLimits/read", {}, RPC_TIMEOUT)
            return parse_codex(result)
    finally:
        os.close(fd)


def parse_time(value):
    require(isinstance(value, str))
    # Python 3.9 only accepts 3 or 6 fractional digits. We display whole seconds.
    value = re.sub(r"(?<=:\d\d)\.\d+(?=Z$|[+-]\d\d:\d\d$)", "", value)
    timestamp = datetime.datetime.fromisoformat(value.replace("Z", "+00:00"))
    require(timestamp.tzinfo is not None)
    return int(timestamp.timestamp())


def parse_agy(report):
    if report.get("status") != "SUCCESS":
        raise Failure("denied" if denied(json.dumps(report)) else "usage")
    require(report["command"]["name"] == "usage")
    groups = report["command"]["data"]["groups"]
    windows = []
    seen = set()
    for group in groups:
        label = {"gemini models": "gemini", "claude and gpt models": "third"}[group["name"].lower()]
        for bucket in group["buckets"]:
            kind = {"weekly": "weekly", "5h": "session"}[bucket["window"]]
            require((label, kind) not in seen)
            seen.add((label, kind))
            require(type(bucket.get("disabled", False)) is bool)
            if bucket.get("disabled"):
                continue
            fraction = bucket["remaining_fraction"]
            require(type(fraction) in (float, int))
            reset = bucket.get("reset_time")
            if reset is not None:
                reset = parse_time(reset)
            windows.append(window(kind, fraction * 100, reset, label))
    require(windows and len(seen) == 4)
    return windows


def parse_opencode(result):
    require(isinstance(result, dict))
    usage = result["usage"]
    require(isinstance(usage, dict))
    windows = []
    for source, kind in (("rolling", "session"), ("weekly", "weekly"), ("monthly", "monthly")):
        meter = usage[source]
        require(isinstance(meter, dict))
        meter_status = meter.get("status")
        require(meter_status in ("ok", "rate-limited"))
        percent = meter["percent"]
        require(type(percent) is int and 0 <= percent <= 100)
        remaining = 0 if meter_status == "rate-limited" else 100 - percent
        windows.append(window(kind, remaining, parse_time(meter["resetsAt"])))
    return {"windows": windows}


def valid_key(value):
    return (isinstance(value, str) and 0 < len(value) <= 512
            and not any(char.isspace() or ord(char) < 33 or ord(char) == 127 for char in value))


def opencode_binary():
    for path in (BIN / "opencode", OPENCODE_FALLBACK):
        if path.is_file() and os.access(path, os.X_OK):
            return path
    raise Failure("missing")


def free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind((LOOPBACK, 0))
        return sock.getsockname()[1]


class NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if fp is not None:
            with contextlib.suppress(Exception):
                fp.close()
        raise Failure("rpc")


LOCAL_OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirectHandler())
REMOTE_OPENER = urllib.request.build_opener(NoRedirectHandler())


def local_json(url, timeout, failure, max_bytes=65536, headers=None):
    request = urllib.request.Request(url, headers=headers or {})
    try:
        with LOCAL_OPENER.open(request, timeout=timeout) as response:
            if response.status != 200:
                raise Failure(failure)
            raw = response.read(max_bytes + 1)
    except Failure:
        raise
    except (socket.timeout, TimeoutError):
        raise Failure("timeout")
    except (urllib.error.HTTPError, urllib.error.URLError, OSError):
        raise Failure(failure)
    if len(raw) > max_bytes:
        raise Failure("schema")
    try:
        return json.loads(raw)
    except ValueError:
        raise Failure("schema")


def wait_opencode(proc, port, headers=None):
    url = f"http://{LOOPBACK}:{port}/global/health"
    deadline = time.monotonic() + OPENCODE_SERVER_TIMEOUT
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            raise Failure("exit")
        request = urllib.request.Request(url, headers=headers or {})
        try:
            with LOCAL_OPENER.open(request, timeout=1) as response:
                if response.status == 200:
                    data = json.loads(response.read(4096))
                    if isinstance(data, dict) and data.get("healthy") is True:
                        return
        except Failure:
            raise
        except Exception:
            pass
        time.sleep(0.1)
    raise Failure("timeout")


def stop_server(proc):
    if proc.poll() is None:
        signal_group(proc.pid, signal.SIGTERM)
        try:
            proc.wait(timeout=1)
        except subprocess.TimeoutExpired:
            pass
    if proc.poll() is None:
        signal_group(proc.pid, signal.SIGKILL)
        with contextlib.suppress(subprocess.TimeoutExpired):
            proc.wait(timeout=1)
    if proc.poll() is None:
        with contextlib.suppress(OSError):
            proc.kill()
        with contextlib.suppress(subprocess.TimeoutExpired):
            proc.wait(timeout=1)


def opencode_provider_key(payload):
    require(isinstance(payload, dict))
    providers = payload.get("providers")
    require(isinstance(providers, list))
    for provider in providers:
        if not isinstance(provider, dict) or provider.get("id") != "opencode-go":
            continue
        key = provider.get("key")
        if not key and isinstance(provider.get("options"), dict):
            key = provider["options"].get("apiKey")
        if valid_key(key):
            return key
        raise Failure("denied")
    raise Failure("denied")


def opencode_local_key():
    binary = opencode_binary()
    port = free_port()
    password = secrets.token_urlsafe(32)
    env = os.environ.copy()
    env["OPENCODE_SERVER_USERNAME"] = "opencode"
    env["OPENCODE_SERVER_PASSWORD"] = password
    token = base64.b64encode(f"opencode:{password}".encode("utf-8")).decode("ascii")
    headers = {"Authorization": "Basic " + token}
    argv = [str(binary), "serve", "--pure", "--hostname", LOOPBACK, "--port", str(port)]
    with child(argv, quiet=True, env=env) as proc:
        try:
            wait_opencode(proc, port, headers=headers)
            payload = local_json(f"http://{LOOPBACK}:{port}/config/providers", 5, "exit",
                                 OPENCODE_PROVIDER_MAX_BYTES, headers=headers)
        finally:
            stop_server(proc)
    return opencode_provider_key(payload)


def opencode_key():
    env_key = os.environ.get("OPENCODE_API_KEY", "").strip()
    if env_key:
        if not valid_key(env_key):
            raise Failure("denied")
        return env_key
    return opencode_local_key()


def opencode_usage(token):
    request = urllib.request.Request(OPENCODE_USAGE_URL, headers={
        "Authorization": "Bearer " + token,
        "Accept": "application/json",
        "User-Agent": "quota-menu/1",
    })
    try:
        with REMOTE_OPENER.open(request, timeout=OPENCODE_USAGE_TIMEOUT) as response:
            if response.status != 200:
                raise Failure("rpc")
            raw = response.read(262145)
    except Failure:
        raise
    except urllib.error.HTTPError as exc:
        code = exc.code
        with contextlib.suppress(Exception):
            exc.close()
        if code == 401:
            raise Failure("denied")
        if code == 403:
            raise Failure("entitlement")
        raise Failure("rpc")
    except (socket.timeout, TimeoutError):
        raise Failure("rpc_timeout")
    except urllib.error.URLError as exc:
        if isinstance(exc.reason, (socket.timeout, TimeoutError)):
            raise Failure("rpc_timeout")
        raise Failure("exit")
    except OSError:
        raise Failure("exit")
    if len(raw) > 262144:
        raise Failure("schema")
    try:
        return parse_opencode(json.loads(raw))
    except ValueError:
        raise Failure("schema")


def opencode():
    return opencode_usage(opencode_key())


def agy_command(remote, args, timeout):
    timeout_error = {"--version": "version_timeout", "login": "login_timeout"}.get(args[0], "timeout")
    if remote:
        # Cold starts on the remote host can exceed five seconds even for --version.
        if args[0] != "usage":
            timeout = 15
        # Fixed arguments only. Bound the remote CLI even if SSH disconnects.
        argv = SSH + [remote_host(),
            f"AGY_CLI_DISABLE_AUTO_UPDATE=true timeout -k 3s {timeout}s agy " + " ".join(args)]
    else:
        argv = [BIN / "agy", *args]
    with child(argv) as proc:
        try:
            out, err = proc.communicate(timeout=timeout + (6 if remote else 0))
        except subprocess.TimeoutExpired:
            raise Failure(timeout_error)
        if proc.returncode:
            if remote and proc.returncode == 255:
                raise Failure("ssh_auth" if denied(err.decode(errors="ignore")) else "ssh")
            if proc.returncode in (124, 137):
                raise Failure(timeout_error)
            if proc.returncode == 127:
                raise Failure("missing")
            if args[0] == "login" or denied((out + err).decode(errors="ignore")):
                raise Failure("denied")
            raise Failure("usage")
        return out.decode().strip()


def agy(remote):
    os.environ["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
    version = agy_command(remote, ["--version"], 5)
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or tuple(map(int, version.split("."))) < (1, 5, 30):
        raise Failure("version")

    def account():
        status = agy_command(remote, ["login", "--status"], 5)
        match = re.fullmatch(r"Signed in as ([\w.+-]+@[\w.-]+\.[a-zA-Z]+)(?: \([\w -]+\))?\.?", status)
        if match:
            return match[1].lower()
        if denied(status):
            raise Failure("denied")
        return None

    before = account()
    if not before:
        raise Failure("denied")
    raw = agy_command(remote, ["usage", "--output-format", "json"], USAGE_TIMEOUT)
    try:
        report = json.loads(raw)
    except ValueError:
        raise Failure("denied" if denied(raw) else "schema")
    windows = parse_agy(report)
    after = account()
    if not after:
        raise Failure("denied")
    if before != after:
        raise Failure("changed")
    alias = ALIASES.get(before.split("@")[0]) if before.endswith("@gmail.com") else None
    return {"windows": windows, "account": alias} if alias else {"windows": windows}


def collect(source):
    try:
        if source == "codex":
            return codex()
        if source in ("agy", "remote"):
            return agy(source == "remote")
        if source == "opencode":
            return opencode()
        raise Failure("missing")
    except Failure as exc:
        return {"error": str(exc)}
    except (KeyError, IndexError, TypeError, AttributeError, ValueError, OverflowError):
        return {"error": "schema"}
    except FileNotFoundError:
        return {"error": "missing"}
    except Exception:
        return {"error": "exit"}


if __name__ == "__main__":
    print(json.dumps(collect(sys.argv[1]), allow_nan=False))
