#!/usr/bin/env python3
"""Authorized real-Jellyfin recovery checks; disposable lab/profile/history ONLY.

Own loopback fault proxy; never stops Docker, the shared relay, or host networking.
Scripted playback samples exercise server reporting, NOT native media decoding/UI.
All credentials, URLs and RPC transcripts remain in the private lab run directory.
"""
import contextlib
import http.server
import json
import os
from pathlib import Path
import queue
import subprocess
import threading
import time
import urllib.error
import urllib.request

os.umask(0o077)
REPO = Path(__file__).resolve().parents[2]
ROOT = Path.home() / ".local/share/finarchy-validation-lab"


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


require(json.loads((ROOT / ".finarchy-lab").read_text())["project"] == "finarchy-validation-lab", "missing lab marker")
creds = json.loads((ROOT / "credentials.json").read_text())
require(creds["url"] == "http://127.0.0.1:18096", "wrong lab URL")
container = json.loads(subprocess.check_output(["docker", "inspect", "finarchy-validation-lab-jellyfin-1"]))[0]
require(container["Config"]["Labels"]["com.docker.compose.project"] == "finarchy-validation-lab", "wrong Docker project")
require(container["State"]["Running"] and container["HostConfig"]["ReadonlyRootfs"], "unsafe container state")
require(set(container["NetworkSettings"]["Networks"]) == {"finarchy-validation-lab_sandbox"}, "wrong lab network")
require(all(Path(m["Source"]).parent == ROOT for m in container["Mounts"] if m["Type"] == "bind"), "foreign mount")
net = json.loads(subprocess.check_output(["docker", "network", "inspect", "finarchy-validation-lab_sandbox"]))[0]
require(net["Internal"], "lab network is not isolated")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())


def request(path, body=None, token=None):
    headers = {"Content-Type": "application/json", "Accept-Encoding": "identity"}
    if token:
        headers["Authorization"] = 'MediaBrowser Token="' + token + '"'
    req = urllib.request.Request(creds["url"] + path, data=None if body is None else json.dumps(body).encode(), headers=headers)
    with opener.open(req, timeout=20) as response:
        data = response.read(4 * 1024 * 1024 + 1)
    require(len(data) <= 4 * 1024 * 1024, "lab response too large")
    return json.loads(data) if data else None


require(request("/System/Info/Public")["Id"] == creds["serverId"], "wrong live server identity")
items = json.loads((ROOT / "operations/playback-items.json").read_text())
require(items["serverId"] == creds["serverId"], "wrong fixture identity")
MOVIE = items["movieId"]
work = ROOT / "runs" / (time.strftime("%Y%m%d-%H%M%S") + "-recovery")
work.mkdir(parents=True)
faults = {}
hits = {}
lock = threading.Lock()


class Proxy(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        self.forward()

    def do_POST(self):
        self.forward()

    def forward(self):
        try:
            require(self.path.startswith("/") and not self.path.startswith("//"), "invalid proxy path")
            length = int(self.headers.get("Content-Length", "0"))
            require(0 <= length <= 2 * 1024 * 1024, "oversized request")
            body = self.rfile.read(length) if length else None
            route = self.path.split("?", 1)[0]
            with lock:
                mode = faults.get(route)
                if mode:
                    hits[(route, mode)] = hits.get((route, mode), 0) + 1
            if mode == "reject":
                self.send_response(503); self.send_header("Content-Length", "0"); self.end_headers(); return
            headers = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "connection", "transfer-encoding", "content-length")}
            req = urllib.request.Request(creds["url"] + self.path, data=body, headers=headers, method=self.command)
            try:
                upstream = opener.open(req, timeout=20)
            except urllib.error.HTTPError as error:
                upstream = error
            with upstream:
                data = upstream.read(4 * 1024 * 1024 + 1)
                require(len(data) <= 4 * 1024 * 1024, "oversized proxy response")
                if mode == "drop_after":
                    self.close_connection = True
                    return
                status = upstream.status if not 300 <= upstream.status < 400 else 502
                self.send_response(status)
                for key, value in upstream.headers.items():
                    if key.lower() not in ("content-length", "connection", "transfer-encoding", "location"):
                        self.send_header(key, value)
                self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
        except (OSError, RuntimeError, ValueError):
            self.close_connection = True


proxy = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Proxy)
threading.Thread(target=proxy.serve_forever, daemon=True).start()
ADDRESS = "http://127.0.0.1:" + str(proxy.server_port)
PROGRESS = "/Sessions/Playing/Progress"
STOP = "/Sessions/Playing/Stopped"
checks = []
clients = []


def check(ok, label):
    require(ok, label)
    checks.append(label)
    print("PASS: " + label, flush=True)


def fault(route, mode=None):
    with lock:
        if mode:
            faults[route] = mode
        else:
            faults.pop(route, None)


def wait(predicate, label, timeout=20):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(.12)
    raise RuntimeError("Timed out: " + label)


class Client:
    def __init__(self, name):
        self.home = work / name
        self.home.mkdir()
        guard = self.home / "guards"
        guard.mkdir()
        secret = guard / "secret-tool"
        secret.write_text("#!/bin/sh\nexit 1\n"); secret.chmod(0o700)
        self.env = {**os.environ, "HOME": str(self.home), "XDG_CONFIG_HOME": str(self.home / "config"),
                    "XDG_DATA_HOME": str(self.home / "data"), "XDG_CACHE_HOME": str(self.home / "cache"),
                    "PATH": str(guard) + ":" + os.environ["PATH"], "FINARCHY_WATCH_PROGRESS": "1"}
        for key in ("DBUS_SESSION_BUS_ADDRESS", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy"):
            self.env.pop(key, None)
        self.serial = 0
        self.events = []
        self.active = None
        self.last = None
        self.log = (self.home / "rpc.private.jsonl").open("a")
        self.err = (self.home / "backend.private.log").open("a")
        clients.append(self)
        self.launch()
        self.login()

    def launch(self):
        self.messages = queue.Queue()
        self.process = subprocess.Popen([str(REPO / "target/release/finarchy")], stdin=subprocess.PIPE,
                                        stdout=subprocess.PIPE, stderr=self.err, text=True, env=self.env)
        process, messages = self.process, self.messages
        def reader():
            for line in process.stdout:
                self.log.write(line); self.log.flush()
                messages.put(json.loads(line))
        self.reader = threading.Thread(target=reader, daemon=True)
        self.reader.start()

    def rpc(self, method, params=None, allow_error=False):
        self.serial += 1
        ident = str(self.serial)
        self.process.stdin.write(json.dumps({"jsonrpc": "2.0", "id": ident, "method": method, "params": params or {}}) + "\n")
        self.process.stdin.flush()
        deadline = time.monotonic() + 35
        while True:
            message = self.messages.get(timeout=max(.01, deadline - time.monotonic()))
            if message.get("id") != ident:
                self.events.append(message); continue
            if allow_error:
                return message
            require("error" not in message, "RPC failed: " + method)
            return message["result"]

    def login(self):
        self.rpc("login", {"server": ADDRESS, "user": creds["viewer"]["username"], "password": creds["viewer"]["password"]})
        config = json.loads((self.home / "config/finarchy/config.json").read_text())
        require(config["server"] == ADDRESS and config["serverId"] == creds["serverId"], "login escaped lab")

    def status(self):
        return self.rpc("status")["playbackSync"]

    def position(self):
        return self.rpc("details", {"itemId": MOVIE})["userData"]["PlaybackPositionTicks"] // 10000

    def records(self):
        return [r for p in (self.home / "data/finarchy").glob("playback-*.json") for r in json.loads(p.read_text())]

    def start(self, position, paused=False):
        play = self.rpc("play", {"itemId": MOVIE, "fromStart": True, "quality": "direct"})
        self.active = play
        self.last = {"playSessionId": play["playSessionId"], "positionMs": position, "durationMs": 1860000,
                     "paused": paused, "muted": True, "volume": 0, "canSeek": True, "subtitleIndex": -1}
        self.rpc("playback", {**self.last, "action": "start"})
        wait(lambda: any(r["id"] == play["playSessionId"] and r["started"] for r in self.records()), "real start acknowledgment")
        self.progress(position, paused)
        wait(lambda: self.position() == position, "initial checkpoint saved")
        return play

    def progress(self, position, paused=False):
        self.last.update(positionMs=position, paused=paused)
        self.rpc("playback", {**self.last, "action": "progress"})

    def stop(self, position, paused=False):
        self.last.update(positionMs=position, paused=paused)
        self.rpc("stop", self.last)
        self.active = None

    def clean(self):
        sync = self.status()
        return sync["pending"] == 0 and sync["recovery"] == 0

    def restart(self):
        require(self.active is None, "do not restart an active client")
        self.process.stdin.close(); self.process.wait(timeout=15); self.reader.join(timeout=2)
        self.process.stdout.close(); self.launch()

    def token(self):
        paths = list((self.home / "data/finarchy").glob("token*"))
        require(len(paths) == 1, "unexpected credential storage")
        return paths[0].read_text().strip()

    def close(self):
        if self.process.poll() is None:
            if self.active:
                with contextlib.suppress(Exception):
                    self.stop(self.last["positionMs"], self.last["paused"])
            self.process.stdin.close()
            try:
                self.process.wait(timeout=15)
            except subprocess.TimeoutExpired:
                self.process.terminate(); self.process.wait(timeout=5)
            self.reader.join(timeout=2); self.process.stdout.close()
        self.log.close(); self.err.close()


failure = None
try:
    a, b = Client("client-a"), Client("client-b")
    ids = [json.loads((c.home / "config/finarchy/config.json").read_text())["deviceId"] for c in (a, b)]
    check(ids[0] != ids[1], "two independent disposable client device identities")

    a.start(131000)
    fault(PROGRESS, "reject"); a.progress(164000)
    def progress_error():
        a.status()
        return any(m.get("method") == "playback.sync" and m.get("params", {}).get("error") for m in a.events)
    wait(progress_error, "progress failure warning")
    check(a.position() == 131000 and a.records()[0]["sample"]["position_ms"] == 164000,
          "blocked progress raises an error and preserves the newest local checkpoint")
    fault(PROGRESS)
    wait(lambda: a.position() == 164000, "automatic progress retry after reconnect")
    a.stop(169000); wait(a.clean, "healthy final stop")
    check(a.position() == 169000, "active-session progress automatically reconnects and final save succeeds")

    a.start(221000); fault(STOP, "reject"); a.stop(259000)
    wait(lambda: a.status()["recovery"] == 1, "failed stop held")
    check(a.position() == 221000 and a.records()[0]["sample"]["position_ms"] == 259000,
          "failed final save is held locally rather than silently lost")
    fault(STOP); a.restart(); time.sleep(1)
    check(a.status()["recovery"] == 1 and a.position() == 221000,
          "reopening preserves recovery and does not silently replay the old final save")
    a.rpc("playback", {"action": "retry", "confirmed": True}); wait(a.clean, "explicit retry")
    check(a.position() == 259000 and not a.records(), "explicit retry saves the exact held position and clears its journal")

    a.start(331000); fault(STOP, "drop_after"); a.stop(369000)
    wait(lambda: a.status()["recovery"] == 1, "lost acknowledgment held")
    check(a.position() == 369000, "lost stop acknowledgment stays uncertain even though real server committed it")
    fault(STOP); a.restart()
    check("error" in a.rpc("playback", {"action": "retry"}, allow_error=True), "recovery without explicit confirmation is rejected")
    a.rpc("playback", {"action": "retry", "confirmed": True}); wait(a.clean, "uncertain save retry")
    check(a.position() == 369000, "confirmed uncertain-save retry does not regress or duplicate the saved position")

    a.start(401000, paused=True); b.start(531000); b.stop(539000); wait(b.clean, "other device stop")
    a.stop(401000, paused=True); wait(a.clean, "paused stale stop")
    check(a.position() == 539000, "closing an older paused session does not roll back another device's newer progress")

    old = a.start(641000)
    old_source = a.records()[0]["media_source_id"]
    fault(STOP, "reject"); a.stop(651000)
    wait(lambda: a.status()["recovery"] == 1, "obsolete save held")
    fault(STOP); b.start(731000); b.stop(739000); wait(b.clean, "newer other-device save")
    a.restart(); time.sleep(1)
    check(a.position() == 739000 and a.status()["recovery"] == 1, "reopened obsolete recovery does not overwrite newer other-device progress")
    a.rpc("playback", {"action": "discard", "confirmed": True})
    check(a.position() == 739000 and a.clean(), "explicit discard leaves newer server progress untouched")
    # Release only our orphaned lab session, without rewriting watched data.
    request(STOP, {"ItemId": MOVIE, "MediaSourceId": old_source, "PlaySessionId": old["playSessionId"], "Failed": True}, a.token())
    check(a.position() == 739000, "test-owned orphan session cleanup does not change watch progress")

    a.start(841000)
    request("/Sessions/Logout", {}, a.token())
    previous_events = len(a.events)
    a.progress(847000)
    def expired_error():
        a.status()
        return any("expired" in m.get("params", {}).get("error", "") for m in a.events[previous_events:])
    wait(expired_error, "expired token warning")
    a.stop(859000); wait(lambda: a.status()["recovery"] == 1, "expired stop held")
    check(a.records()[0]["sample"]["position_ms"] == 859000, "revoked test token produces an explicit error and retains final local progress")
    a.login()
    check(a.status()["recovery"] == 1 and a.position() == 841000, "signing back in does not silently replay recovered progress")
    a.rpc("playback", {"action": "retry", "confirmed": True}); wait(a.clean, "recovery after sign-in")
    check(a.position() == 859000, "explicit recovery succeeds after signing back in with a fresh test token")
except (Exception, KeyboardInterrupt) as error:
    failure = type(error).__name__ + ": " + str(error) if isinstance(error, RuntimeError) else type(error).__name__
finally:
    with lock:
        faults.clear()
    for client in clients:
        with contextlib.suppress(Exception):
            client.close()
    proxy.shutdown(); proxy.server_close()
    report = {"checks": checks, "failure": failure, "scope": "real disposable Jellyfin/backend, scripted samples; not native decoding/UI", "productionTouched": False}
    (work / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))
    print("Private evidence directory:", work)
raise SystemExit(1 if failure else 0)
