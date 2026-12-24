"""One private Seerr session per Finarchy account. JSON lines over inherited pipes."""
import concurrent.futures
import copy
import datetime
import hashlib
import http.client
import json
import os
import re
import ssl
import stat
import subprocess
import sys
import tempfile
from http.cookies import SimpleCookie
from pathlib import Path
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
    address = address.strip()
    try:
        parts = urlsplit(address)
        port = parts.port
    except ValueError:
        raise Problem("Check the Seerr address and port.") from None
    if (not parts.hostname or parts.username is not None or parts.query or parts.fragment
            or len(address) > 512 or port == 0 or parts.netloc.endswith(":")
            or not re.fullmatch(r"[!-~]+", address)
            or not re.fullmatch(r"[a-zA-Z0-9._:\[\]-]+", parts.netloc)
            or not re.fullmatch(r"[/a-zA-Z0-9_-]*", parts.path) or "//" in parts.path):
        raise Problem("Enter your Seerr base URL without credentials or query parameters.")
    if parts.scheme != "https":
        if parts.scheme != "http" or parts.hostname not in ("127.0.0.1", "::1"):
            raise Problem("Enter the HTTPS address of your Seerr server. HTTP only works on 127.0.0.1 or [::1].")
    path = parts.path.rstrip("/")
    if path.endswith(("/login", "/api/v1")):
        raise Problem("Remove /login or /api/v1 from the end of the Seerr address.")
    return parts._replace(path=path)


class Profile:
    """Only non-secret preferences go on disk. A temporary account has no scope."""
    def __init__(self, scope):
        self.scope = scope if re.fullmatch("[0-9a-f]{64}", scope) else ""
        self.address = ""
        self.method = "jellyfin"
        self.saved = False
        self.artwork = True
        if not self.scope:
            return
        home = Path(os.environ.get("XDG_DATA_HOME", ""))
        if not home.is_absolute():
            home = Path.home() / ".local/share"
        self.path = home / "finarchy" / "seerr" / (self.scope + ".json")
        try:
            meta = self.path.lstat()
            if not stat.S_ISREG(meta.st_mode) or meta.st_size > 2048:
                raise ValueError
            data = json.loads(self.path.read_bytes())
            self.address = origin(data["address"]).geturl()
            self.method = "local" if data.get("method") == "local" else "jellyfin"
            self.saved = data.get("saved") is True and self.address.startswith("https://")
            self.artwork = data.get("artwork", True) is True
        except FileNotFoundError:
            pass
        except (OSError, ValueError, KeyError, TypeError, AttributeError, Problem):
            raise Problem("Cannot load Seerr preferences. Sign in for this session only.") from None

    def info(self):
        return dict(address=self.address, method=self.method, saved=self.saved, artwork=self.artwork)

    def write(self):
        self.path.parent.mkdir(parents=True, mode=0o700, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=self.path.parent, delete=False) as f:
            try:
                f.write(json.dumps(self.info()).encode())
                f.flush()
                os.replace(f.name, self.path)
            finally:
                Path(f.name).unlink(missing_ok=True)

    def secret(self, action, payload=None):
        if not self.scope:
            raise Problem("Temporary accounts cannot save Seerr sessions.")
        command = ["/usr/bin/secret-tool", action]
        if action == "store":
            command.append("--label=Finarchy Seerr session")
        command.extend(["application", "finarchy-seerr", "account", self.scope])
        try:
            result = subprocess.run(command, input=json.dumps(payload).encode() if payload else b"",
                                    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                    timeout=7, check=True)
            if action == "lookup":
                return json.loads(result.stdout)
        except (OSError, ValueError, subprocess.SubprocessError):
            raise Problem("Could not access the Seerr session in your desktop keyring.") from None

    def forget(self):
        if self.saved:
            self.secret("clear")
            self.saved = False
            try:
                self.write()
            except OSError:
                raise Problem("Session removed. Could not update Seerr preferences on disk.") from None

    def restore(self):
        if not self.saved or origin(self.address).scheme != "https":
            raise Problem("Sign in to Seerr first.")
        entry = self.secret("lookup")
        if entry["address"] != self.address:
            raise Problem("Saved Seerr address changed. Forget the session and sign in again.")
        return Session(dict(address=self.address), entry)

    def remember(self, session, data):
        if not self.scope:
            return ""
        try:
            self.forget()
            self.address = session.base.geturl()
            self.method = data["method"]
            self.artwork = data.get("artwork", True) is True
            self.write()
            if data.get("remember") is True:
                sid = session.cookies.get("connect.sid")
                if session.base.scheme != "https" or not sid:
                    return "Session was not saved. Remember me requires HTTPS and a Seerr session cookie."
                self.saved = True
                try:
                    self.write()
                    self.secret("store", dict(address=self.address, user=session.user, sid=sid))
                except (Problem, OSError):
                    self.saved = False
                    self.write()
                    raise
        except Problem as exc:
            return f"{exc} Session preferences were not updated."
        except OSError:
            return "Could not save Seerr preferences on this device."
        return ""


FEEDS = ("trending", "movies", "shows", "upcoming", "comingTV")
LISTS = ("watchlist", "favorites")


class Personal:
    """Local preferences for one Jellyfin scope, Seerr origin and verified user."""
    def __init__(self, session, profile=None):
        self.path = None
        self.data = dict(watchlist=[], favorites=[], feeds=list(FEEDS))
        if not profile or not profile.scope:
            return
        key = json.dumps([profile.scope, session.base.geturl(), session.user]).encode()
        self.path = profile.path.with_name("lists-" + hashlib.sha256(key).hexdigest() + ".json")
        try:
            meta = self.path.lstat()
            if not stat.S_ISREG(meta.st_mode) or meta.st_size > 32768:
                raise ValueError
            data = json.loads(self.path.read_bytes())
            feeds = self.validate_feeds(data["feeds"])
            lists = {}
            for name in LISTS:
                items = data[name]
                if not isinstance(items, list) or len(items) > 200:
                    raise ValueError
                lists[name] = []
                for kind, mid in items:
                    if kind not in ("tv", "movie"):
                        raise ValueError
                    lists[name].append((kind, number(mid)))
            self.data = dict(feeds=feeds, **lists)
        except FileNotFoundError:
            pass

    @staticmethod
    def validate_feeds(feeds):
        if (not isinstance(feeds, list) or not feeds or any(f not in FEEDS for f in feeds)
                or len(set(feeds)) != len(feeds)):
            raise Problem("Choose at least one discovery row.")
        return feeds

    def change(self, session, data):
        name = data["list"]
        if name == "feeds":
            value = self.validate_feeds(data["feeds"])
        elif name in LISTS:
            key = data["kind"], number(data["mid"])
            value = self.data[name].copy()
            if key in value:
                value.remove(key)
            elif key not in session.titles:
                raise Problem("Refresh the results first.")
            elif len(value) >= 200:
                raise Problem("This list has 200 titles. Remove one before adding more.")
            else:
                value.insert(0, key)
        else:
            raise Problem("Unknown list.")
        updated = {**self.data, name: value}
        if self.path:
            try:
                self.path.parent.mkdir(parents=True, mode=0o700, exist_ok=True)
                with tempfile.NamedTemporaryFile(dir=self.path.parent, delete=False) as f:
                    try:
                        f.write(json.dumps(updated).encode())
                        f.flush()
                        os.replace(f.name, self.path)
                    finally:
                        Path(f.name).unlink(missing_ok=True)
            except OSError:
                raise Problem("Could not save your lists on this device.") from None
        self.data = updated
        return dict(personal=updated, changed=name)


def visuals(item, media):
    def artwork(key):
        path = item.get(key)
        return path if isinstance(path, str) and re.fullmatch(r"/[A-Za-z0-9_-]{1,100}\.(jpg|png|webp)", path) else ""

    date = label(item.get("releaseDate") or item.get("firstAirDate"))
    if not re.fullmatch(r"\d{4}(-\d{2}-\d{2})?", date):
        date = ""
    score = item.get("voteAverage")
    rating = f"{score:.1f}" if type(score) in (float, int) and 0 < score <= 10 else ""
    jellyfin = media.get("jellyfinMediaId")
    return dict(poster=artwork("posterPath"), backdrop=artwork("backdropPath"),
                year=date[:4], date=date, rating=rating,
                synopsis=" ".join(str(item.get("overview") or "").split())[:1000],
                jellyfinId=jellyfin if isinstance(jellyfin, str) and re.fullmatch(r"[a-fA-F0-9-]{32,36}", jellyfin) else "")


def eta_seconds(raw):
    # Servarr uses a TimeSpan, including an optional day component.
    if not isinstance(raw, str):
        return None
    match = re.fullmatch(r"(?:(\d{1,2})\.)?(\d{1,3}):([0-5]\d):([0-5]\d)(?:\.\d{1,7})?", raw)
    if not match:
        return None
    days, hours, minutes, seconds = (int(v or 0) for v in match.groups())
    value = ((days * 24 + hours) * 60 + minutes) * 60 + seconds
    return value if 0 < value <= 30 * 86400 else None


def transfer(row, suffix):
    """Reduce only this request's queue to safe display values. Never expose release names or IDs."""
    entries = row["media"].get("downloadStatus" + suffix)
    if not isinstance(entries, list) or not entries or len(entries) > 500:
        return None
    seasons = {s["seasonNumber"] for s in row.get("seasons") or []
               if isinstance(s, dict) and type(s.get("seasonNumber")) is int}
    if row["type"] == "tv" and not seasons:
        return None  # Seerr's queue is series-wide, never assume a season.
    jobs = {}
    for i, item in enumerate(entries):
        if not isinstance(item, dict) or not item or item.get("mediaType", row["type"]) != row["type"]:
            continue
        if row["type"] == "tv":
            episode = item.get("episode")
            if (not isinstance(episode, dict) or type(episode.get("seasonNumber")) is not int
                    or episode["seasonNumber"] not in seasons):
                continue
        # A season pack can appear once per episode in Sonarr.
        key = item.get("downloadId")
        key = key if isinstance(key, str) and key else i
        jobs.setdefault(key, item)
    if not jobs:
        return None
    states = {str(item.get("status", "")).lower() for item in jobs.values()}
    total = left = 0
    valid = True
    times = []
    for item in jobs.values():
        size, remaining = item.get("size"), item.get("sizeLeft")
        if (type(size) is int and type(remaining) is int
                and 0 <= remaining <= size and 0 < size < 2**53):
            total += size
            left += remaining
        else:
            valid = False
        if remaining != 0:
            times.append(eta_seconds(item.get("timeLeft")))
    percent = (total-left)*100//total if valid else None
    phase = "Downloading"
    if states & {"failed", "warning", "error"}:
        phase = "Needs attention"
    elif percent == 100 or states <= {"completed", "importpending", "importing"}:
        phase = "Awaiting import"
    elif "paused" in states and "downloading" not in states:
        phase = "Paused"
    elif states <= {"queued", "pending", "delay", "completed"}:
        phase = "Queued"
    eta = max(times) if phase == "Downloading" and times and all(times) else None
    return dict(status=phase, percent=percent, eta=eta, transfers=len(jobs))


def tracking(row):
    media = row["media"]
    suffix = "4k" if row.get("is4k") else ""
    state = row["status"]
    availability = media.get("status" + suffix)
    if state in (2, 5) and availability in (6, 7):
        phase = "Blocked" if availability == 6 else "Deleted"
    elif state == 5 or (state == 2 and availability == 5):
        phase = "Available"
    elif state == 2:
        active = transfer(row, suffix)
        if active:
            return active
        phase = "Approved"
    else:
        phase = {1: "Pending", 3: "Declined", 4: "Failed"}.get(state, "Unknown")
    return dict(status=phase, percent=None, eta=None, transfers=0)


def review_identity(row):
    return (number(row["id"]), row.get("updatedAt"), number(row["requestedBy"]["id"]),
            row["type"], number(row["media"]["tmdbId"]), bool(row.get("is4k")),
            tuple(sorted(number(s["seasonNumber"]) for s in row.get("seasons") or [])))


def status(row):
    return tracking(row)["status"]


class Session:
    def __init__(self, data, saved=None):
        self.base = origin(data["address"])
        self.cookies = {}
        self.titles = {}
        self.cards = {}
        self.watching = {}
        self.pending = {}
        self.selection = None
        self.personal = Personal(self)
        if data.get("op") == "probe":
            return
        if saved:
            self.cookies["connect.sid"] = saved["sid"]
        self.api("/status", checkUpdateAvailable="false")  # Seed fresh CSRF cookies.
        if not saved:
            local = data["method"] == "local"
            self.api("/auth/local" if local else "/auth/jellyfin", {
                "email" if local else "username": data["login"], "password": data["password"]})
        me = self.api("/auth/me")
        self.user = number(me["id"])
        if saved and self.user != saved["user"]:
            raise Expired("The saved Seerr account changed. Sign in again.")
        self.permissions = int(me.get("permissions", 0))
        self.manager = bool(self.permissions & (2 | 16))
        self.name = label(me.get("displayName") or me.get("username")) or f"User {self.user}"

    def probe(self):
        public = self.api("/settings/public")
        if public.get("initialized") is not True:
            raise Problem("Seerr setup is incomplete. Check the server address.")
        local = public.get("localLogin") is True
        jellyfin = public.get("mediaServerLogin") is True and public.get("mediaServerType") == 2
        if not (local or jellyfin):
            raise Problem("This server has no supported sign-in method enabled.")
        return dict(local=local, jellyfin=jellyfin, address=self.base.geturl())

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
            if response.status in (401, 403) and path in ("/auth/local", "/auth/jellyfin"):
                raise Problem("Sign-in failed. Check the account type, username or email, and password.")
            if response.status == 401:
                raise Expired("Seerr needs a new sign-in.")
            if 300 <= response.status < 400 or (response.status == 404 and path in ("/status", "/settings/public")):
                raise Problem("Check the Seerr base address. Redirects are not followed.")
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
            if key not in self.titles and len(self.titles) >= 300:
                oldest = next(iter(self.titles))
                self.titles.pop(oldest)
                self.cards.pop(oldest, None)
            self.titles[key] = label(item.get("title") or item.get("name")) or f"TMDB #{mid}"
            self.cards[key] = visuals(item, item.get("mediaInfo") or {})
        return self.titles[key]

    def request_titles(self, rows):
        missing = {}
        for row in rows:
            media = row["media"]
            kind, mid = row["type"], number(media["tmdbId"])
            if kind not in ("movie", "tv"):
                raise Problem("Unsupported media type.")
            if media.get("title") or media.get("name"):
                self.title(kind, mid, media)
            elif (kind, mid) not in self.titles:
                missing[kind, mid] = None

        def lookup(key):
            # Concurrent reads use independent cookie jars; only the main thread updates the cache.
            reader = copy.copy(self)
            reader.cookies = self.cookies.copy()
            return reader.api(f"/{key[0]}/{key[1]}")

        if missing:
            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                futures = {key: pool.submit(lookup, key) for key in missing}
                for key, future in futures.items():
                    try:
                        item = future.result()
                        if item.get("title") or item.get("name"):
                            self.title(*key, item)
                    except Expired:
                        raise
                    except (Problem, ValueError, KeyError, TypeError, AttributeError, OSError, http.client.HTTPException):
                        # Leave failures uncached so the next refresh can retry.
                        continue

    def discovery_page(self, mode, page, query):
        paths = {"trending": "trending", "movies": "movies", "shows": "tv",
                 "upcoming": "movies/upcoming", "comingTV": "tv/upcoming"}
        if mode == "search":
            return self.api("/search", query=query.strip()[:200], page=page)
        options = {"sortBy": "popularity.desc"} if mode in ("movies", "shows") else {}
        return self.api("/discover/" + paths[mode], page=page, **options)

    def catalog(self):
        def fetch(mode):
            reader = copy.copy(self)
            reader.cookies = self.cookies.copy()
            return reader.discovery_page(mode, 1, "")

        shelves = []
        modes = self.personal.data["feeds"]
        # Isolate failed feeds. Parsing and session cache updates stay serial.
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
            pages = {mode: pool.submit(fetch, mode) for mode in modes}
            for mode, future in pages.items():
                try:
                    shelves.append(dict(mode=mode, **self.discovery_rows(mode, 1, future.result())))
                except Expired:
                    raise
                except (Problem, ValueError, KeyError, TypeError, AttributeError, OSError, http.client.HTTPException):
                    shelves.append(dict(mode=mode, rows=[], more=False, failed=True))
        return dict(shelves=shelves)

    def personal_page(self, mode, page):
        lists = self.personal.data
        saved = list(dict.fromkeys(lists["favorites"] + lists["watchlist"]))
        more = False
        if mode in LISTS:
            keys = lists[mode][(page-1)*8:page*8]
            more = len(lists[mode]) > page*8
        elif mode == "calendar":
            keys = [(feed, n) for feed in ("upcoming", "comingTV") for n in (1, 2)]
        else:
            keys = saved[:3]

        def fetch(key):
            kind, mid = key
            reader = copy.copy(self)
            reader.cookies = self.cookies.copy()
            if mode == "calendar":
                return reader.discovery_page(kind, mid, "")
            if mode == "picks":
                return reader.api(f"/{kind}/{mid}/recommendations", page=1)
            item = reader.api(f"/{kind}/{mid}")
            if number(item["id"]) != mid:
                raise Problem("Title changed.")
            if item.get("mediaType", kind) != kind:
                raise Problem("Title changed.")
            return dict(results=[item], totalPages=1)

        rows, seen = [], set()
        failed = False
        today = datetime.date.today()
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            jobs = {key: pool.submit(fetch, key) for key in keys}
            for (kind, mid), job in jobs.items():
                try:
                    feed = {"movie":"movies", "tv":"shows"}.get(kind, kind)
                    cards = self.discovery_rows(feed, 1, job.result())["rows"]
                    if mode in LISTS and (not cards or cards[0]["kind"] != kind):
                        raise Problem("Unavailable title.")
                except Expired:
                    raise
                except (Problem, ValueError, KeyError, TypeError, AttributeError, OSError, http.client.HTTPException):
                    failed = True
                    if mode in LISTS:
                        rows.append(dict(kind=kind, mid=mid, title=f"TMDB #{mid}", status="Unavailable",
                                         unavailable=True, **visuals({}, {})))
                    continue
                for card in cards:
                    identity = card["kind"], card["mid"]
                    if identity in seen or (mode == "picks" and (identity in saved or card["status"] == "Blocked")):
                        continue
                    if mode == "calendar":
                        try:
                            if datetime.date.fromisoformat(card["date"]) < today:
                                continue
                        except ValueError:
                            continue
                    rows.append(card)
                    seen.add(identity)
        if mode == "calendar":
            rows.sort(key=lambda card: (card["date"], card["title"]))
        return dict(rows=rows, more=more, partial=failed)

    def discovery_rows(self, mode, page, result):
        rows = []
        for item in result["results"][:40]:
            kind = item.get("mediaType")
            if not kind and mode in ("movies", "upcoming", "shows", "comingTV"):
                kind = "movie" if mode in ("movies", "upcoming") else "tv"
            if kind not in ("movie", "tv"):
                continue
            mid = number(item["id"])
            info = item.get("mediaInfo") or {}
            state = info.get("status")
            allowed = self.permissions & (2 | 32 | (262144 if kind == "movie" else 524288))
            blocked = state in (5, 6) or (kind == "movie" and state in (2, 3))
            title = self.title(kind, mid, item)
            rows.append(dict(kind=kind, mid=mid, title=title, **self.cards[kind, mid],
                             canRequest=bool(allowed and not blocked),
                             status={2: "Pending", 3: "Processing", 4: "Partially available",
                                     5: "Available", 6: "Blocked"}.get(state, "")))
        return dict(rows=rows, more=page < result["totalPages"])

    def request_card(self, row, queue=False):
        owner = row["requestedBy"]
        rid, kind, mid = number(row["id"]), row["type"], number(row["media"]["tmdbId"])
        title = self.titles.get((kind, mid), f"Request #{rid}")
        seasons = [str(number(s["seasonNumber"])) for s in row.get("seasons") or [] if s.get("seasonNumber")]
        detail = ("Season " if len(seasons) == 1 else "Seasons ") + ", ".join(seasons) if seasons else ""
        if row.get("is4k"):
            detail = (detail + " · " if detail else "") + "4K"
        if queue and row["status"] == 1 and (kind, mid) in self.titles:
            self.pending[rid] = review_identity(row)
        card = self.cards.get((kind, mid), {}).copy()
        media = row["media"]
        if row.get("is4k"):
            media = {"jellyfinMediaId": media.get("jellyfinMediaId4k")}
        card["jellyfinId"] = visuals({}, media)["jellyfinId"] or ("" if row.get("is4k") else card.get("jellyfinId", ""))
        return dict(rid=rid, kind=kind, mid=mid, title=title, **tracking(row), **card,
                    overview=label(detail), canManage=queue and rid in self.pending,
                    owner=label(owner.get("displayName") or owner.get("username")))

    def requests(self, queue, page):
        if queue and not self.manager:
            raise Problem("Seerr request management permission required.")
        params = {"filter": "pending"} if queue else {"requestedBy": self.user}
        result = self.api("/request", take=8, skip=(page-1)*8, **params)
        self.pending.clear()
        entries = [r for r in result["results"][:8] if queue or number(r["requestedBy"]["id"]) == self.user]
        self.request_titles(entries)
        rows = [self.request_card(row, queue) for row in entries]
        return dict(rows=rows, more=page < result["pageInfo"]["pages"])

    def updates(self, baseline=False):
        if baseline:
            self.watching.clear()
        result = self.api("/request", take=50, skip=0, requestedBy=self.user, sort="modified")
        snapshots, changes, missing = [], [], []
        seen = self.watching.copy()
        for row in result["results"][:50]:
            if number(row["requestedBy"]["id"]) != self.user or row["type"] not in ("movie", "tv"):
                continue
            rid, kind, mid = number(row["id"]), row["type"], number(row["media"]["tmdbId"])
            snapshot = dict(rid=rid, kind=kind, mid=mid, **tracking(row))
            snapshots.append(snapshot)
            identity = (kind, mid, bool(row.get("is4k")))
            old_identity, old_statuses = seen.pop(rid, (None, set()))
            phase = snapshot["status"]
            if identity != old_identity:
                old_statuses = set()
            elif (phase not in old_statuses and phase not in ("Pending", "Unknown")
                  and (phase != "Approved" or old_statuses <= {"Pending", "Unknown"})):
                changes.append(snapshot.copy())
                if (kind, mid) not in self.titles:
                    missing.append(row)
            seen[rid] = identity, old_statuses | {phase}
        # One bounded batch for newly changed, uncached titles. A metadata outage
        # must not lose status updates, or invalidate a valid request session.
        if missing:
            self.request_titles(missing[:4])
        for item in changes:
            item["title"] = self.titles.get((item["kind"], item["mid"]), f"Request #{item['rid']}")
        self.watching = dict(list(seen.items())[-200:])
        return dict(snapshots=snapshots, changes=changes,
                    available=[item["title"] for item in changes if item["status"] == "Available"])

    @staticmethod
    def available_seasons(item):
        info = item.get("mediaInfo") or {}
        if info.get("status") in (5, 6):
            return []
        taken = {s["seasonNumber"] for s in info.get("seasons") or [] if s.get("status") in (2, 3, 5, 6)}
        return [number(s["seasonNumber"]) for s in item.get("seasons") or []
                if s.get("seasonNumber") and s["seasonNumber"] not in taken]

    def dispatch(self, data):
        op = data["op"]
        if op == "personal":
            return self.personal.change(self, data)
        if op == "updates":
            return self.updates(data.get("baseline") is True)
        if op == "track":
            rid = number(data["rid"])
            row = self.api(f"/request/{rid}")
            if (number(row["id"]) != rid or number(row["requestedBy"]["id"]) != self.user
                    or row["type"] != data["kind"] or number(row["media"]["tmdbId"]) != number(data["mid"])):
                raise Problem("Request changed or no longer belongs to this account.")
            self.request_titles([row])
            return dict(rows=[self.request_card(row)], more=False)
        if op == "titleSearch":
            # Main search shares the session, never the catalog's selection or queue.
            term = data.get("query")
            if (not isinstance(term, str) or not term.strip() or len(term) > 200
                    or any(ord(c) < 32 or 127 <= ord(c) <= 159 for c in term)):
                raise Problem("Use a search of 1 to 200 characters.")
            return self.discovery_rows("search", 1, self.discovery_page("search", 1, term))
        if op == "browse":
            self.selection = None
            mode, page = data["mode"], number(data["page"])
            if mode == "discover":
                return self.catalog()
            if mode in (*LISTS, "calendar", "picks"):
                return self.personal_page(mode, page)
            if mode in ("mine", "queue"):
                return self.requests(mode == "queue", page)
            return self.discovery_rows(mode, page, self.discovery_page(mode, page, data.get("query", "")))
        if op == "select":
            self.selection = None
            kind, mid = data["kind"], number(data["mid"])
            if (kind, mid) not in self.titles:
                raise Problem("Refresh the results first.")
            item = self.api(f"/{kind}/{mid}")
            info = item.get("mediaInfo") or {}
            if info.get("status") in (5, 6) or (kind == "movie" and info.get("status") in (2, 3)):
                raise Problem("This title is no longer requestable. Refresh the results.")
            choices = self.available_seasons(item) if kind == "tv" else []
            if kind == "tv" and not choices:
                raise Problem("No seasons are available to request. Refresh the results.")
            self.selection = kind, mid, choices
            return dict(title=self.title(kind, mid, item), seasons=choices, kind=kind)
        if op == "request" and self.selection:
            kind, mid, choices = self.selection
            self.selection = None
            if not self.permissions & (2 | 32 | (262144 if kind == "movie" else 524288)):
                raise Problem("Request permission required.")
            body = dict(mediaType=kind, mediaId=mid, is4k=False)
            if kind == "tv":
                seasons = choices if data["seasons"] == "all" else data["seasons"]
                if (not isinstance(seasons, list) or not seasons
                        or any(number(s) not in choices for s in seasons) or len(set(seasons)) != len(seasons)):
                    raise Problem("Select an available season.")
                current = self.available_seasons(self.api(f"/tv/{mid}"))
                if not set(seasons).issubset(current):
                    raise Problem("Season availability changed. Review the series again.")
                body["seasons"] = seasons
            result = self.api("/request", body)
            self.watching[number(result["id"])] = (kind, mid, False), {"Pending"}
            return {"message": "Request submitted."}
        if op in ("approve", "decline") and self.manager:
            rid = number(data["rid"])
            if rid not in self.pending:
                raise Problem("Refresh the pending queue first.")
            previous = self.pending.pop(rid)
            fresh = self.api(f"/request/{rid}")
            if fresh["status"] != 1 or review_identity(fresh) != previous:
                raise Problem("Request changed. Review the pending queue again.")
            self.api(f"/request/{rid}/{op}", {})
            return {"message": "Request approved." if op == "approve" else "Request declined."}
        raise Problem("Action unavailable. Refresh and check your Seerr permissions.")


def main():
    session = None
    profile = Profile("")
    for line in sys.stdin:
        try:
            data = json.loads(line)
            op = data["op"]
            if op == "profile":
                session = None
                profile = Profile("")
                profile = Profile(data.get("scope", ""))
                reply = dict(profile=profile.info())
            elif op == "probe":
                reply = Session(data).probe()
            elif op in ("login", "restore"):
                session = None
                session = profile.restore() if op == "restore" else Session(data)
                warning = profile.remember(session, data) if op == "login" else ""
                if op == "restore" and profile.artwork != data.get("artwork", True):
                    profile.artwork = data.get("artwork", True) is True
                    try:
                        profile.write()
                    except OSError:
                        warning = "Could not save your artwork preference."
                try:
                    session.personal = Personal(session, profile)
                except (OSError, ValueError, TypeError, KeyError, Problem):
                    warning = (warning + " Lists unavailable. Changes last for this session only.").strip()
                reply = dict(manager=session.manager, name=session.name, address=session.base.geturl(),
                             personal=session.personal.data, listsPersistent=bool(session.personal.path),
                             warning=warning, savedAddress=profile.address if profile.saved else "")
            elif op == "forget":
                session = None
                profile.forget()
                reply = dict(saved=False)
            elif session:
                reply = session.dispatch(data)
            else:
                raise Expired("Sign in to Seerr first.")
        except Expired as exc:
            session = None
            reply = {"error": str(exc)}
        except Problem as exc:
            reply = {"error": str(exc)}
        except ssl.SSLCertVerificationError:
            reply = {"error": "The HTTPS certificate could not be verified. Check the server name and certificate."}
        except TimeoutError:
            reply = {"error": "Seerr timed out. Check your connection and try again."}
        except (ValueError, KeyError, TypeError, AttributeError, OSError, http.client.HTTPException):
            reply = {"error": "Could not read Seerr’s response. Check the address and connection."}
        finally:
            data = line = None
        print(json.dumps(dict(reply, connected=session is not None)), flush=True)


if __name__ == "__main__":
    main()
