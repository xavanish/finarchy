#!/usr/bin/env python3
"""Prepare a generated 31-minute fixture in an explicitly approved existing lab.

No production credentials, media or global Docker operations. Does not start playback.
"""
import json
import os
from pathlib import Path
import subprocess
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET

os.umask(0o077)
root = Path.home() / ".local/share/finarchy-validation-lab"
assert json.loads((root / ".finarchy-lab").read_text())["project"] == "finarchy-validation-lab"
credentials = json.loads((root / "credentials.json").read_text())
assert credentials["url"] == "http://127.0.0.1:18096"
container = json.loads(subprocess.check_output(["docker", "inspect", "finarchy-validation-lab-jellyfin-1"]))[0]
assert container["Config"]["Labels"]["com.docker.compose.project"] == "finarchy-validation-lab"
assert all(Path(m["Source"]).parent == root for m in container["Mounts"] if m["Type"] == "bind")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        raise RuntimeError("lab redirects are not allowed")


opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())


def api(path, method="GET"):
    request = urllib.request.Request(credentials["url"] + path, method=method, headers={
        "Authorization": 'MediaBrowser Token="' + credentials["admin"]["token"] + '"'})
    with opener.open(request, timeout=30) as response:
        raw = response.read(2 * 1024 * 1024)
    return json.loads(raw) if raw else None


assert api("/System/Info/Public")["Id"] == credentials["serverId"]
folder = root / "media/Movies/Finarchy Lab Endurance (2026)"
video = folder / "Finarchy Lab Endurance.mp4"
if not folder.exists():
    folder.mkdir(mode=0o700)
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-nostdin", "-stream_loop", "-1", "-i",
                    str(root / "media/Movies/Finarchy Lab Orbit (2026)/Finarchy Lab Orbit.mp4"),
                    "-t", "1860", "-map", "0", "-c", "copy", "-movflags", "+faststart", str(video)], check=True)
    metadata = ET.Element("movie")
    ET.SubElement(metadata, "title").text = "Finarchy Lab Endurance"
    ET.SubElement(metadata, "year").text = "2026"
    ET.ElementTree(metadata).write(folder / "movie.nfo", encoding="utf-8")
    for language, first, second in [
        ("eng", "Finarchy generated subtitle test.", "Absolute timeline at two minutes."),
        ("ell", "Δοκιμή ελληνικών υποτίτλων.", "Δύο λεπτά δοκιμής."),
    ]:
        (folder / f"Finarchy Lab Endurance.{language}.srt").write_text(
            f"1\n00:00:01,000 --> 00:00:05,000\n{first}\n\n"
            f"2\n00:01:58,000 --> 00:02:05,000\n{second}\n", encoding="utf-8")
    # Scope-check all roots before requesting this tiny generated lab's scan.
    folders = api("/Library/VirtualFolders")
    assert {p for f in folders for p in f["Locations"]} == {"/media/Movies", "/media/Shows"}
    api("/Library/Refresh", "POST")
else:
    assert video.is_file(), "partial existing fixture; inspect it instead of overwriting"
for attempt in range(90):
    items = api("/Users/" + credentials["viewer"]["userId"] +
                "/Items?Recursive=true&IncludeItemTypes=Movie,Episode&Limit=30")["Items"]
    movie = next((i for i in items if i["Name"] == "Finarchy Lab Endurance"), None)
    episodes = sorted([i for i in items if i["Type"] == "Episode"], key=lambda i: i["IndexNumber"])
    if movie and len(episodes) == 2:
        break
    time.sleep(1)
else:
    raise RuntimeError("lab fixture scan did not finish")
(root / "operations/playback-items.json").write_text(json.dumps({
    "movieId": movie["Id"], "episode1": episodes[0]["Id"], "episode2": episodes[1]["Id"],
    "serverId": credentials["serverId"]}, indent=2) + "\n")
print("Prepared generated31-minute fixture and two episodes. No playback started.")
