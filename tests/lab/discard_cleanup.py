"""Release only the completed Discard test's own orphaned lab session.

No progress replay, no PositionTicks, and no cleanup on failed tests. Full returned
UserData must remain unchanged, not just resume position. Credentials stay private.
"""
import json
from pathlib import Path
import re
import urllib.request
import urllib.parse
import uuid


def cleanup_owned_discard(home: Path, work: Path, upstream, server, server_id, movie, opener):
    def require(ok, label):
        if not ok:
            raise RuntimeError(label)

    require(upstream == "http://127.0.0.1:18096" and home.parent == work, "wrong cleanup scope")
    config = json.loads((home / "config/finarchy/config.json").read_text())
    require(config["server"] == server and config["serverId"] == server_id, "wrong saved test profile")
    require(not list((home / "data/finarchy").glob("playback-*.json")), "test still has a persisted checkpoint")
    snapshots = [json.loads(s) for s in (work / "discard-audit-snapshots.private.jsonl").read_text().splitlines()]
    require([s["records"] for s in snapshots] == [1, 1, 0], "missing native journal audits")
    require(snapshots[0]["digest"] == snapshots[1]["digest"], "Cancel changed the checkpoint")
    records = json.loads((work / "discard-owned-records.private.json").read_text())
    require(len(records) == 1, "unexpected cleanup record count")
    record = records[0]
    require(record["server"] == server.rstrip("/") and record["user_id"] == config["userId"] and record["item_id"] == movie,
            "record belongs to another route/account/item")
    for key in ("user_id", "item_id", "media_source_id", "id"):
        require(isinstance(record[key], str) and re.fullmatch(r"[A-Za-z0-9_-]{1,128}", record[key]), "invalid owned session identifier")
    paths = list((home / "data/finarchy").glob("token*"))
    require(len(paths) == 1 and paths[0].is_file() and not paths[0].is_symlink() and paths[0].stat().st_size <= 16384,
            "unexpected test credential storage")
    token = paths[0].read_text().strip()

    def request(path, body=None, authenticated=True):
        headers = {"Content-Type": "application/json", "Accept-Encoding": "identity"}
        if authenticated:
            headers["Authorization"] = 'MediaBrowser Token="' + token + '"'
        req = urllib.request.Request(upstream + path, data=None if body is None else json.dumps(body).encode(), headers=headers)
        with opener.open(req, timeout=15) as response:
            data = response.read(512 * 1024 + 1)
        require(len(data) <= 512 * 1024, "oversized cleanup response")
        return json.loads(data) if data else None

    require(request("/System/Info/Public", authenticated=False)["Id"] == server_id, "live server identity changed")
    path = "/Users/" + config["userId"] + "/Items/" + movie
    before = request(path)["UserData"]
    session_path = "/Sessions?" + urllib.parse.urlencode({"DeviceId": config["deviceId"]})
    def own_sessions():
        return [s for s in request(session_path) if s.get("DeviceId") == config["deviceId"]]
    sessions = own_sessions()
    require(len(sessions) == 1 and sessions[0].get("NowPlayingItem"), "owned session was not observable before cleanup")
    require(uuid.UUID(sessions[0]["NowPlayingItem"]["Id"]) == uuid.UUID(movie), "owned device is playing another item")
    request("/Sessions/Playing/Stopped", {"ItemId": movie, "MediaSourceId": record["media_source_id"],
                                          "PlaySessionId": record["id"], "Failed": True})
    require(all(not s.get("NowPlayingItem") for s in own_sessions()), "owned server session is still playing after cleanup")
    require(request(path)["UserData"] == before, "owned-session cleanup changed watch history")
    return {"ownedSessionsReleased": 1, "serverWatchDataUnchanged": True, "persistedRecordsRemaining": 0,
            "ownedSessionPlayingBefore": True, "ownedSessionPlayingAfter": False}
