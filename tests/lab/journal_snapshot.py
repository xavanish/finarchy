#!/usr/bin/env python3
"""Snapshot only the current native lab run's journal; never a production profile.

The native runner supplies HOME/XDG. Raw records stay private for owned-session
cleanup after a successful Discard test; stdout contains counts/hash/positions only.
"""
import hashlib
import json
import os
from pathlib import Path
import stat

os.umask(0o077)
home = Path.home().resolve()
if home.name != "home" or home.parent.parent.name != "runs":
    raise RuntimeError("not an isolated native lab home")
root = home.parent.parent.parent
if json.loads((root / ".finarchy-lab").read_text())["project"] != "finarchy-validation-lab":
    raise RuntimeError("missing lab ownership marker")
base = Path(os.environ["XDG_DATA_HOME"]).resolve()
if base != home / "data":
    raise RuntimeError("unexpected data directory")
prefix = os.environ.get("FINARCHY_LAB_AUDIT_PREFIX", "discard")
if prefix not in ("discard", "expired"):
    raise RuntimeError("unexpected audit context")
config = json.loads((home / "config/finarchy/config.json").read_text())
files = sorted((base / "finarchy").glob("playback-*.json"))
digest = hashlib.sha256()
records = []
for path in files:
    if path.is_symlink() or not path.is_file() or path.stat().st_size > 512 * 1024:
        raise RuntimeError("unsafe test journal")
    if stat.S_IMODE(path.stat().st_mode) != 0o600:
        raise RuntimeError("test journal is not private")
    data = path.read_bytes()
    digest.update(path.name.encode()); digest.update(data)
    for record in json.loads(data):
        if record["server"] != config["server"].rstrip("/") or record["user_id"] != config["userId"]:
            raise RuntimeError("journal belongs to another account or route")
        records.append(record)
# Preserve the run-owned IDs before Discard removes the journal. No tokens copied.
if records:
    owned = home.parent / (prefix + "-owned-records.private.json")
    if not owned.exists():
        with owned.open("x") as out:
            json.dump(records, out)
summary = {"files": len(files), "records": len(records), "digest": digest.hexdigest(),
           "positionsMs": [r["sample"]["position_ms"] for r in records], "private": True}
with (home.parent / (prefix + "-audit-snapshots.private.jsonl")).open("a") as out:
    out.write(json.dumps(summary) + "\n")
print(json.dumps(summary))
