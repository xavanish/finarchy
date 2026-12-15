"""Loopback Jellyfin SyncPlay fixture with two independent device identities."""
import base64
import hashlib
import json
import struct
import sys
import threading
from datetime import datetime, timezone, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


GROUP = "a" * 32
ITEM = "b" * 32
ENTRY = "c" * 32
lock = threading.Lock()
sockets = {}
members = []
ready = set()
position = 0


def utc(delay=0):
    return (datetime.now(timezone.utc) + timedelta(seconds=2+delay)).isoformat().replace("+00:00", "Z")


def broadcast(users, message, **data):
    encoded = json.dumps(dict(MessageType=message, Data=dict(GroupId=GROUP, **data))).encode()
    header = bytes([129, len(encoded)]) if len(encoded) < 126 else struct.pack("!BBH", 129, 126, len(encoded))
    for user in users:
        sockets[user].sendall(header + encoded)


def group():
    return dict(GroupId=GROUP, GroupName="Movie night", Participants=members, State="Paused")


def queue(users):
    broadcast(users, "SyncPlayGroupUpdate", Type="PlayQueue", Data=dict(
        Playlist=[dict(ItemId=ITEM, PlaylistItemId=ENTRY)], PlayingItemIndex=0, StartPositionTicks=position))


def command(action, item=ENTRY):
    broadcast(members, "SyncPlayCommand", PlaylistItemId=item, Command=action,
              EmittedAt=utc(), When=utc(0.25), PositionTicks=position)


class Fixture(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def do_GET(self):
        auth = self.headers.get("Authorization", "")
        who = next((name for name in ("host", "guest") if f'Token="{name}-test"' in auth), None)
        if not who or f'DeviceId="{who}"' not in auth or "?" in self.path:
            return self.send_error(403)
        if self.path == "/socket":
            key = self.headers["Sec-WebSocket-Key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
            self.send_response(101)
            self.send_header("Upgrade", "websocket")
            self.send_header("Connection", "Upgrade")
            self.send_header("Sec-WebSocket-Accept", base64.b64encode(hashlib.sha1(key.encode()).digest()).decode())
            sockets[who] = self.connection
            self.end_headers()
            broadcast([who], "ForceKeepAlive")
            self.close_connection = True
            while self.connection.recv(4096):
                pass
            return
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"]))) if self.command == "POST" else {}
        with lock:
            result = self.route(who, data)
        body = json.dumps(result).encode() if result is not None else b""
        self.send_response(200 if body else 204)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    do_POST = do_GET

    def route(self, who, data):
        global position
        print(who, self.path, flush=True)
        if self.path == "/GetUtcTime":
            return dict(RequestReceptionTime=utc(), ResponseTransmissionTime=utc())
        action = self.path.removeprefix("/SyncPlay/")
        if action == "List":
            return [group()] if members else []
        if action in ("New", "Join"):
            if action == "Join":
                assert data["GroupId"] == GROUP
                broadcast(members, "SyncPlayGroupUpdate", Type="UserJoined", Data=who)
            else:
                assert data["GroupName"] == "Movie night"
            members.append(who)
            broadcast([who], "SyncPlayGroupUpdate", Type="GroupJoined", Data=group())
            if action == "Join":
                queue([who])
            else:
                return group()
        elif action == "SetNewQueue":
            assert data["PlayingQueue"] == [ITEM] and data["StartPositionTicks"] == 0
            queue(members)
        elif action == "Ready":
            assert data["PlaylistItemId"] == ENTRY
            assert abs((datetime.fromisoformat(data["When"]) - datetime.fromisoformat(utc())).total_seconds()) < 1
            assert abs(data["PositionTicks"] - position) < 5000000
            ready.add(who)
            if len(ready) == 2:
                command("Unpause")
                command("Pause", "e"*32)  # unrelated queue entry: must be ignored
        elif action == "Pause":
            position = 15000000
            command("Pause")
        elif action == "Seek":
            position = data["PositionTicks"]
            ready.clear()
            command("Seek")
        elif action == "Unpause":
            command("Unpause")
        elif action == "Leave":
            members.remove(who)
            broadcast(members, "SyncPlayGroupUpdate", Type="UserLeft", Data=who)
            if not members:
                print("BOTH_LEFT", flush=True)
        else:
            assert action in ("Buffering", "Ping")


with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
    work = Path(sys.argv[1])
    for user in ("host", "guest"):
        folder = work / user / "finarchy"
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "config.json").write_text(json.dumps(dict(server=f"http://127.0.0.1:{server.server_port}",
                                                               userId="abc", userName=user, deviceId=user)))
        (folder / "token").write_text(user+"-test")
    (work / "sync-ready").write_text("ok")
    server.serve_forever()
