"""One private Seerr session per Finarchy account. JSON lines over inherited pipes."""
import http.client
import json
import re
import sys
from http.cookies import SimpleCookie
from urllib.parse import unquote, urlencode, urlsplit


class Problem(Exception):
    pass


class Expired(Problem):
    pass


def number(value):
    if type(value) is not int or not 0 < value < 2**31:
        raise Problem("Invalid media or request number.")
    return value


def label(value):
    return " ".join(str(value or "").split())[:180]


def origin(address):
    parts = urlsplit(address.strip())
    if (not parts.hostname or parts.username is not None or parts.query or parts.fragment
            or not re.fullmatch(r"[a-zA-Z0-9._:\[\]-]+", parts.netloc)
            or not re.fullmatch(r"[/a-zA-Z0-9_-]*", parts.path)):
        raise Problem("Enter your Seerr base URL without credentials or query parameters.")
    if parts.scheme != "https":
        if parts.scheme != "http" or parts.hostname not in ("127.0.0.1", "::1"):
            raise Problem("Use HTTPS, or HTTP on 127.0.0.1 or [::1] only.")
    return parts


def status(row):
    media = row["media"]
    suffix = "4k" if row.get("is4k") else ""
    state = row["status"]
    if state == 2 and media.get("downloadStatus" + suffix):
        return "Downloading"
    if state in (2, 5) and media.get("status" + suffix) == 5:
        return "Available"
    return {1: "Pending", 2: "Approved", 3: "Declined", 4: "Failed",
            5: "Available"}.get(state, "Unknown")


class Session:
    def __init__(self, data):
        self.base = origin(data["address"])
        self.cookies = {}
        self.titles = {}
        self.watching = {}
        self.pending = {}
        self.selection = None
        self.api("/status", checkUpdateAvailable="false")  # Seed CSRF cookies.
        local = data["method"] == "local"
        self.api("/auth/local" if local else "/auth/jellyfin", {
            "email" if local else "username": data["login"], "password": data["password"]})
        me = self.api("/auth/me")
        self.user = number(me["id"])
        self.permissions = int(me.get("permissions", 0))
        self.manager = bool(self.permissions & (2 | 16))
        self.name = label(me.get("displayName") or me.get("username")) or f"User {self.user}"

    def api(self, path, body=None, **query):
        # http.client never follows redirects. Only this fixed origin receives cookies.
        transport = http.client.HTTPSConnection if self.base.scheme == "https" else http.client.HTTPConnection
        conn = transport(self.base.hostname, self.base.port, timeout=8)
        route = self.base.path.rstrip("/") + "/api/v1" + path
        if query:
            route += "?" + urlencode(query)
        headers = {"Accept": "application/json", "Content-Type": "application/json",
                   "Cookie": "; ".join(k + "=" + v for k, v in self.cookies.items())}
        if "XSRF-TOKEN" in self.cookies:
            headers["X-XSRF-TOKEN"] = unquote(self.cookies["XSRF-TOKEN"])
        try:
            conn.request("GET" if body is None else "POST", route,
                         None if body is None else json.dumps(body), headers)
            response = conn.getresponse()
            for entry in response.headers.get_all("Set-Cookie", []):
                for key, cookie in SimpleCookie(entry).items():
                    if key in ("connect.sid", "_csrf", "XSRF-TOKEN"):
                        self.cookies[key] = cookie.coded_value
            if response.status == 401:
                raise Expired("Seerr needs a new sign-in.")
            if not 200 <= response.status < 300:
                raise Problem({403: "Seerr denied access. Check sign-in and permissions.",
                               409: "Request changed or already exists. Refresh the list.",
                               429: "Seerr rate limit reached. Try again later."}.get(
                                   response.status, f"Seerr returned HTTP {response.status}. Check the URL, quota and request status."))
            raw = response.read(2_000_001)
            if len(raw) > 2_000_000:
                raise Problem("Seerr response too large.")
            return json.loads(raw) if raw else {}
        finally:
            conn.close()

    def title(self, kind, mid, item=None):
        if kind not in ("movie", "tv"):
            raise Problem("Unsupported media type.")
        key = (kind, number(mid))
        if item is None and key not in self.titles:
            item = self.api(f"/{kind}/{mid}")
        if item:
            if len(self.titles) >= 300:
                self.titles.pop(next(iter(self.titles)))
            self.titles[key] = label(item.get("title") or item.get("name")) or f"TMDB #{mid}"
        return self.titles[key]

    def discover(self, mode, page, query):
        paths = {"trending": "trending", "movies": "movies", "shows": "tv",
                 "upcoming": "movies/upcoming", "comingTV": "tv/upcoming"}
        if mode == "search":
            result = self.api("/search", query=query.strip()[:200], page=page)
        else:
            options = {"sortBy": "popularity.desc"} if mode in ("movies", "shows") else {}
            result = self.api("/discover/" + paths[mode], page=page, **options)
        rows = []
        for item in result["results"][:40]:
            kind = item.get("mediaType") or ("movie" if mode in ("movies", "upcoming") else "tv")
            if kind not in ("movie", "tv"):
                continue
            mid = number(item["id"])
            info = item.get("mediaInfo") or {}
            state = info.get("status")
            allowed = self.permissions & (2 | 32 | (262144 if kind == "movie" else 524288))
            blocked = state in (5, 6) or (kind == "movie" and state in (2, 3))
            rows.append(dict(kind=kind, mid=mid, title=self.title(kind, mid, item),
                             year=label(item.get("releaseDate") or item.get("firstAirDate"))[:4],
                             overview=label(item.get("overview")), canRequest=bool(allowed and not blocked),
                             status={2: "Pending", 3: "Processing", 4: "Partially available",
                                     5: "Available", 6: "Blocked"}.get(state, "")))
        return dict(rows=rows, more=page < result["totalPages"])

    def requests(self, queue, page):
        if queue and not self.manager:
            raise Problem("Seerr request management permission required.")
        params = {"filter": "pending"} if queue else {"requestedBy": self.user}
        result = self.api("/request", take=8, skip=(page-1)*8, **params)
        rows = []
        self.pending.clear()
        for row in result["results"][:8]:
            owner = row["requestedBy"]
            if not queue and owner["id"] != self.user:
                continue
            rid, kind, mid = number(row["id"]), row["type"], number(row["media"]["tmdbId"])
            title = self.title(kind, mid)
            seasons = [str(s["seasonNumber"]) for s in row.get("seasons") or []]
            detail = "Seasons " + ", ".join(seasons) if seasons else ""
            if row.get("is4k"):
                detail += " · 4K"
            if queue and row["status"] == 1:
                self.pending[rid] = (row.get("updatedAt"), owner["id"], kind, bool(row.get("is4k")))
            rows.append(dict(rid=rid, kind=kind, title=title, status=status(row),
                             overview=label(detail), canManage=rid in self.pending,
                             owner=label(owner.get("displayName") or owner.get("username"))))
        return dict(rows=rows, more=page < result["pageInfo"]["pages"])

    def updates(self):
        changes = []
        result = self.api("/request", take=50, skip=0, requestedBy=self.user, sort="modified")
        for row in result["results"][:50]:
            if row["requestedBy"]["id"] != self.user:
                continue
            rid = number(row["id"])
            available = status(row) == "Available"
            if available and self.watching.get(rid) is False:
                changes.append(self.title(row["type"], row["media"]["tmdbId"]))
            self.watching[rid] = available
        return {"available": changes}

    def dispatch(self, data):
        op = data["op"]
        if op == "updates":
            return self.updates()
        if op == "browse":
            self.selection = None
            mode, page = data["mode"], number(data["page"])
            if mode in ("mine", "queue"):
                return self.requests(mode == "queue", page)
            return self.discover(mode, page, data.get("query", ""))
        if op == "select":
            self.selection = None
            kind, mid = data["kind"], number(data["mid"])
            if (kind, mid) not in self.titles:
                raise Problem("Refresh the results first.")
            item = self.api(f"/{kind}/{mid}")
            info = item.get("mediaInfo") or {}
            if info.get("status") in (5, 6) or (kind == "movie" and info.get("status") in (2, 3)):
                raise Problem("This title is no longer requestable. Refresh the results.")
            taken = {s["seasonNumber"] for s in info.get("seasons") or [] if s.get("status") in (2, 3, 5)}
            choices = [number(s["seasonNumber"]) for s in item.get("seasons") or []
                       if s.get("seasonNumber") and s["seasonNumber"] not in taken]
            self.selection = kind, mid, choices
            return dict(title=self.title(kind, mid, item), seasons=choices, kind=kind)
        if op == "request" and self.selection:
            kind, mid, choices = self.selection
            self.selection = None
            if not self.permissions & (2 | 32 | (262144 if kind == "movie" else 524288)):
                raise Problem("Request permission required.")
            body = dict(mediaType=kind, mediaId=mid, is4k=False)
            if kind == "tv":
                seasons = data["seasons"]
                if seasons != "all" and (not seasons or any(number(s) not in choices for s in seasons)):
                    raise Problem("Select an available season.")
                body["seasons"] = seasons
            result = self.api("/request", body)
            self.watching[number(result["id"])] = False
            return {"message": "Request submitted."}
        if op in ("approve", "decline") and self.manager:
            rid = number(data["rid"])
            if rid not in self.pending:
                raise Problem("Refresh the pending queue first.")
            previous = self.pending.pop(rid)
            fresh = self.api(f"/request/{rid}")
            current = (fresh.get("updatedAt"), fresh["requestedBy"]["id"], fresh["type"], bool(fresh.get("is4k")))
            if fresh["status"] != 1 or current != previous:
                raise Problem("Request changed. Review the pending queue again.")
            self.api(f"/request/{rid}/{op}", {})
            return {"message": "Request approved." if op == "approve" else "Request declined."}
        raise Problem("Action unavailable. Refresh and check your Seerr permissions.")


def main():
    session = None
    for line in sys.stdin:
        try:
            data = json.loads(line)
            if data["op"] == "login":
                session = None
                session = Session(data)
                reply = dict(manager=session.manager, name=session.name)
            elif session:
                reply = session.dispatch(data)
            else:
                raise Expired("Sign in to Seerr first.")
        except Expired as exc:
            session = None
            reply = {"error": str(exc)}
        except Problem as exc:
            reply = {"error": str(exc)}
        except (ValueError, KeyError, TypeError, AttributeError, OSError, http.client.HTTPException):
            reply = {"error": "Could not read Seerr’s response. Check the address and connection."}
        finally:
            data = line = None
        print(json.dumps(dict(reply, connected=session is not None)), flush=True)


if __name__ == "__main__":
    main()
