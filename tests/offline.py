"""Loopback fixture. Reject Jellyfin requests between download and reconnection."""
import json
import sys
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

work = Path(sys.argv[1])
home = Path(tempfile.mkdtemp(dir=work))
profile = home / "finarchy"
profile.mkdir()
data = dict(PlaybackPositionTicks=10000000, Played=False)


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        if (work / "disconnected").exists() and not (work / "connected").exists():
            return self.send_error(503)
        if self.path == "/Users/Me":
            result = dict(Id="abcdef", Policy=dict(EnableMediaPlayback=True, EnableContentDownloading=True))
        elif self.path == "/Users/abcdef/Items/abc":
            result = dict(Id="abc", Name="Synthetic", Type="Movie", MediaType="Video",
                          CanDownload=True, RunTimeTicks=60000000, UserData=data)
        elif self.path == "/Items/abc/Download":
            (work / "disconnected").touch()
            return self.reply((work / "sample.mp4").read_bytes(), "video/mp4")
        elif self.path == "/UserItems/abc/UserData":
            result = data
        else:
            result = dict(Items=[])
        self.reply(json.dumps(result).encode(), "application/json")

    def do_POST(self):
        assert self.path == "/UserItems/abc/UserData" and (work / "connected").exists()
        data.update(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
        assert data["PlaybackPositionTicks"] > 15000000 or data["Played"]
        print("SYNCED", flush=True)
        self.do_GET()

    def reply(self, body, mime):
        self.send_response(200)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


server = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
(profile / "config.json").write_text(json.dumps(dict(server=f"http://127.0.0.1:{server.server_port}",
                                                   userName="Test", userId="abcdef")))
(profile / "token").write_text("test-token")
for flag in ("connected", "disconnected"):
    (work / flag).unlink(missing_ok=True)
wrapper = work / "backend"
wrapper.write_text(f'''#!/bin/sh
exec /usr/bin/env -i HOME="{home}" PATH="{home}" XDG_CONFIG_HOME="{home}" XDG_DATA_HOME="{home}" "$FINARCHY_TEST_BIN"
''')
wrapper.chmod(0o700)
server.serve_forever()
