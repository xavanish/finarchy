"""Loopback-only Seerr fixture for tests/ui-check."""
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        url = urlsplit(self.path)
        path = url.path.removeprefix("/api/v1")
        query = parse_qs(url.query)
        show = dict(id=19, name="Example series", mediaType="tv",
                    seasons=[dict(seasonNumber=n) for n in (0, 1, 2)],
                    mediaInfo=dict(seasons=[dict(seasonNumber=1, status=5)]))
        account = dict(id=23, displayName="Viewer", permissions=2)
        row = dict(id=11, type="tv", requestedBy=account, status=self.server.status,
                   media=dict(tmdbId=19, status=3), seasons=[dict(seasonNumber=2)])
        cookie = self.headers.get("Cookie", "")
        post = self.command == "POST"
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"]))) if post else {}
        if post and (self.headers.get("X-XSRF-TOKEN") != "fixture" or "_csrf=csrf" not in cookie):
            return self.send_error(403)
        if path == "/status":
            result = {}
        elif path == "/auth/jellyfin" and data == {"username": "demo", "password": "sample"}:
            result = account
        elif "connect.sid=test-session" not in cookie:
            return self.send_error(401)
        elif path == "/auth/me":
            result = account
        elif path == "/discover/trending" or (path == "/search" and query.get("query") == ["TV & film"]):
            result = dict(totalPages=2, results=[show, dict(id=4, mediaType="person")])
        elif path == "/tv/19":
            result = show
        elif path == "/request" and post:
            if self.server.status or data != dict(mediaType="tv", mediaId=19, seasons=[2], is4k=False):
                return self.send_error(409)
            self.server.status = 1
            result = dict(id=11)
        elif path == "/request":
            if query.get("requestedBy") != ["23"] and query.get("filter") != ["pending"]:
                return self.send_error(403)
            if self.server.status == 2 and query.get("sort") == ["modified"]:
                row["status"] = 5
            empty = not self.server.status or (query.get("filter") and self.server.status != 1)
            result = dict(pageInfo=dict(pages=1), results=[] if empty else [row])
        elif path == "/request/11":
            result = row
        elif path == "/request/11/approve" and post and self.server.status == 1:
            self.server.status = 2
            result = {}
        else:
            return self.send_error(404)
        self.send_response(200)
        if path == "/status":
            self.send_header("Set-Cookie", "_csrf=csrf; HttpOnly")
            self.send_header("Set-Cookie", "XSRF-TOKEN=fixture")
        if path == "/auth/jellyfin":
            self.send_header("Set-Cookie", "connect.sid=test-session; HttpOnly")
        self.end_headers()
        self.wfile.write(json.dumps(result).encode())

    do_POST = do_GET


if __name__ == "__main__":
    with HTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.status = 0
        Path(sys.argv[1]).write_text(f"{server.server_port}\n")
        server.serve_forever()
