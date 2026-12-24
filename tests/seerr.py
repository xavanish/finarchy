"""Loopback-only Seerr fixture for tests/ui-check."""
import json
from datetime import date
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
        show = dict(id=19, name="Echo Ridge", mediaType="tv", voteAverage=8.36,
                    firstAirDate="2025-11-02",overview="Two strangers follow a signal through the mountains.",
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
        if path == "/settings/public" and not cookie and not post:
            result = dict(initialized=True, mediaServerType=2, mediaServerLogin=True, localLogin=False)
        elif path == "/status":
            result = {}
        elif path == "/auth/jellyfin" and data == {"username": "demo", "password": "sample"}:
            result = account
        elif "connect.sid=test-session" not in cookie:
            return self.send_error(401)
        elif path == "/auth/me":
            result = account
        elif path in ("/discover/trending", "/discover/movies", "/discover/tv",
                      "/discover/movies/upcoming", "/discover/tv/upcoming"):
            titles = ["The Long Ascent","Northern Lights","Midnight Atlas","Driftwood","Under the Ice",
                      "Rooftop Season","Cloud City","On the Way","Still Waters","The Crossing"]
            movies = [dict(id=100+i, title=title,mediaType="movie",releaseDate="2026-03-16",voteAverage=7.6,
                           overview="A winter expedition retraces an abandoned mountain route. An unexpected discovery changes the journey home.",
                           mediaInfo=dict(status=[5,2,3,6,1][i%5],jellyfinMediaId="c"*32)) for i,title in enumerate(titles)]
            entries = [show]+movies if path.endswith("trending") else [show] if "/tv" in path else movies
            if path.endswith("/upcoming"):
                year = date.today().year + 1
                entries = ([dict(show, firstAirDate=f"{year}-01-03")] if "/tv" in path else
                           [dict(movies[0],releaseDate=f"{year}-01-04")])
            result = dict(totalPages=2,results=entries if query.get("page")==["1"] else [entries[-1]])
        elif path == "/tv/19/recommendations":
            result = dict(totalPages=1, results=[show,dict(id=20,name="Beyond the Ridge")])
        elif path == "/search" and query.get("query") == ["TV & film"]:
            result = dict(totalPages=2, results=[show, dict(id=4, mediaType="person")])
        elif path == "/search" and query.get("query") == ["Echo & Ridge"]:
            movie = dict(id=19, mediaType="movie", title="Echo Ridge", releaseDate="2026-01-08", voteAverage=7.8)
            local = dict(id=20, mediaType="movie", title="Echoes", mediaInfo=dict(status=5))
            pending = dict(id=21, mediaType="movie", title="The Last Echo", mediaInfo=dict(status=2))
            result = dict(totalPages=2, results=[local, show, movie, pending, movie] if query.get("page")==["1"] else [pending])
        elif path == "/search" and query.get("query") == ["Expired"]:
            return self.send_error(401)
        elif path == "/search" and query.get("query") == ["Outage"]:
            return self.send_error(503)
        elif path == "/search" and query.get("query") == ["Empty"]:
            result = dict(totalPages=0, results=[])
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
            if self.server.status == 2 and query.get("requestedBy") == ["23"]:
                if query.get("sort") == ["modified"]:
                    self.server.polls += 1
                if self.server.polls >= 5:
                    row["status"] = 5
                elif self.server.polls >= 2:
                    left = {2:375,3:250,4:0}[self.server.polls]
                    row["media"]["downloadStatus"] = [
                        dict(size=1000,sizeLeft=left,status="downloading",timeLeft="00:08:15",
                             episode=dict(seasonNumber=2),downloadId="fixture"),
                        dict(size=1000,sizeLeft=left,status="downloading",timeLeft="00:08:15",
                             episode=dict(seasonNumber=2),downloadId="fixture"),
                        dict(size=10000,sizeLeft=7000,status="downloading",episode=dict(seasonNumber=1))]
            empty = not self.server.status or (query.get("filter") and self.server.status != 1)
            result = dict(pageInfo=dict(pages=1), results=[] if empty else [row])
        elif path == "/request/11":
            if self.server.polls >= 5:
                row["status"] = 5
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
        server.polls = 0
        Path(sys.argv[1]).write_text(f"{server.server_port}\n")
        server.serve_forever()
