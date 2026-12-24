"""Offline checks for the Seerr helper's account and mutation boundaries."""
import json
import os
import runpy
import subprocess
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch


module = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/seerr.py"))
Session, Problem = module["Session"], module["Problem"]
Profile = module["Profile"]
Personal = module["Personal"]


class SeerrTests(unittest.TestCase):
    def setUp(self):
        mock = patch.object(Session, "api")
        self.addCleanup(mock.stop)
        self.api = mock.start()
        self.api.side_effect = [{}, {}, dict(id=3, permissions=262144)]
        self.session = Session(dict(address="https://seerr.example.invalid", method="local",
                                    login="viewer@example.invalid", password="fixture"))
        self.assertEqual(self.api.call_args_list[1].args[0], "/auth/local")
        self.api.reset_mock(side_effect=True)

    def test_lists_only_store_ids_scoped_to_account_origin_and_verified_user(self):
        s = self.session
        s.titles["movie", 7] = "Private title"
        s.titles["tv", 7] = "Private show"
        with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, XDG_DATA_HOME=home):
            profile = Profile("a"*64)
            s.personal = Personal(s, Profile(""))
            s.dispatch(dict(op="personal", list="favorites", kind="movie", mid=7))
            self.assertFalse(list(Path(home).iterdir()))
            s.personal = Personal(s, profile)
            for kind in ("movie", "tv"):
                s.dispatch(dict(op="personal", list="watchlist", kind=kind, mid=7))
            self.assertEqual(Personal(s, profile).data["watchlist"], [("tv",7), ("movie",7)])
            self.assertEqual(s.personal.path.stat().st_mode & 0o777, 0o600)
            self.assertNotIn("Private", s.personal.path.read_text())
            self.assertFalse(Personal(s, Profile("b"*64)).data["watchlist"])
            with patch.object(s, "user", 5):
                self.assertFalse(Personal(s, profile).data["watchlist"])
            with patch.object(s, "base", module["origin"]("https://other.invalid")):
                self.assertFalse(Personal(s, profile).data["watchlist"])
            with patch("os.replace", side_effect=OSError):
                with self.assertRaises(Problem):
                    s.dispatch(dict(op="personal", list="watchlist", kind="movie", mid=7))
            self.assertEqual(len(s.personal.data["watchlist"]), 2)
        self.api.assert_not_called()

    def test_custom_feeds_are_validated_and_hidden_rows_are_not_fetched(self):
        for feeds in ([], ["unknown"], ["movies","movies"], "movies"):
            with self.assertRaises(Problem):
                self.session.dispatch(dict(op="personal", list="feeds", feeds=feeds))
        self.session.dispatch(dict(op="personal", list="feeds", feeds=["comingTV"]))
        self.api.return_value = dict(results=[], totalPages=1)
        self.assertEqual(len(self.session.catalog()["shelves"]), 1)
        self.api.assert_called_once_with("/discover/tv/upcoming", page=1)

    def test_list_paging_handles_missing_ids_and_expiry(self):
        self.session.personal.data["watchlist"] = [("movie",i) for i in range(1,10)]
        self.api.return_value = dict(id=19, title="Wrong title")
        page = self.session.personal_page("watchlist", 2)
        self.api.assert_called_once_with("/movie/9")
        self.assertTrue(page["partial"] and page["rows"][0]["unavailable"])
        self.assertFalse(page["more"])
        self.session.dispatch(dict(op="personal", list="watchlist", kind="movie", mid=9))
        self.api.side_effect = module["Expired"]("expired")
        with self.assertRaises(module["Expired"]):
            self.session.personal_page("watchlist", 1)

    def test_recommendations_only_on_demand_with_bounded_read_only_queries(self):
        s = self.session
        self.assertFalse(s.personal_page("picks", 1)["rows"])
        self.api.assert_not_called()
        s.personal.data.update(favorites=[("movie",1)], watchlist=[("movie",i) for i in range(1,8)])
        self.api.return_value = dict(results=[dict(id=2), dict(id=99, title="New"), dict(id=100,mediaInfo=dict(status=6))], totalPages=1)
        self.assertEqual([r["mid"] for r in s.personal_page("picks", 1)["rows"]], [99])
        self.assertEqual(sorted(c.args for c in self.api.call_args_list),
                         [(f"/movie/{i}/recommendations",) for i in (1,2,3)])

    def test_calendar_skips_bad_dates_and_keeps_good_feed(self):
        def fetch(path, page):
            if path == "/discover/tv/upcoming":
                raise TimeoutError
            return dict(results=[dict(id=i, releaseDate=d) for i,d in enumerate(
                ["2001-01-03","2099-02-31","2099","2099-04-04","2099-01-01"],1)],totalPages=2)
        self.api.side_effect = fetch
        result = self.session.personal_page("calendar", 1)
        self.assertTrue(result["partial"])
        self.assertEqual([r["mid"] for r in result["rows"]], [5,4])

    def test_title_search_is_bounded_read_only_and_preserves_review(self):
        self.session.selection = ("tv", 5, [3])
        for invalid in [None, "", "   ", "a\nb", "x"*201]:
            with self.assertRaises(Problem):
                self.session.dispatch(dict(op="titleSearch", query=invalid))
        self.api.assert_not_called()
        self.api.return_value = dict(totalPages=2, results=[
            dict(id=19, mediaType="person"), dict(id=20, name="Missing type"),
            dict(id=19, mediaType="movie", title="Film"), dict(id=19, mediaType="tv", name="Series")])
        page=self.session.dispatch(dict(op="titleSearch",query="  Αθήνα & TV  "))
        self.api.assert_called_once_with("/search",query="Αθήνα & TV",page=1)
        self.assertEqual([(i["kind"],i["canRequest"]) for i in page["rows"]],[("movie",True),("tv",False)])
        self.assertTrue(page["more"])
        self.assertEqual(self.session.selection, ("tv", 5, [3]))

    def test_address_rejected_before_credentials(self):
        for address in ("http://example.org", "https://a:b@example.org", "https://example.org/?token=test",
                        "https://localhost/login/", "https://example.org/sub/api/v1",
                        "https://example.org:90000", "http://100.64.0.1:5055", "https://example.org/\nlogin"):
            with self.assertRaises(Problem):
                Session(dict(address=address))
        self.api.assert_not_called()

    def test_probe_is_public_only_and_preserves_subpaths(self):
        probe = Session(dict(op="probe", address="https://example.org/seerr/"))
        self.api.return_value = dict(initialized=True, mediaServerType=2, mediaServerLogin=True, localLogin=True)
        self.assertEqual(probe.probe(), dict(address="https://example.org/seerr", local=True, jellyfin=True))
        self.api.assert_called_once_with("/settings/public")
        self.assertFalse(probe.cookies)
        self.api.return_value["mediaServerType"] = 1
        self.assertFalse(probe.probe()["jellyfin"])
        self.api.return_value["localLogin"] = False
        with self.assertRaises(Problem):
            probe.probe()

    def test_session_keyring_and_profile_isolation(self):
        self.session.cookies = {"connect.sid": "fixture-cookie", "_csrf": "csrf-fixture"}
        with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, XDG_DATA_HOME=home), \
                patch("subprocess.run") as run:
            profile = Profile("a"*64)
            self.assertFalse(profile.remember(self.session, dict(method="local", remember=True, artwork=False)))
            self.assertEqual(profile.path.stat().st_mode & 0o777, 0o600)
            self.assertEqual(json.loads(profile.path.read_text()), {
                "address":"https://seerr.example.invalid", "method":"local", "saved":True, "artwork":False})
            self.assertEqual(run.call_args.args[0][1], "store")
            self.assertNotIn("fixture-cookie", str(run.call_args.args))
            stored = run.call_args.kwargs["input"]
            self.assertEqual(json.loads(stored), dict(address=profile.address, user=3, sid="fixture-cookie"))
            self.assertFalse(Profile("b"*64).address)
            run.return_value.stdout = stored
            self.api.side_effect = [{}, dict(id=3, permissions=32)]
            reopened = Profile("a"*64)
            self.assertFalse(reopened.artwork)
            restored = reopened.restore()
            self.assertEqual(restored.cookies, {"connect.sid":"fixture-cookie"})
            self.assertEqual(restored.permissions, 32)
            self.assertEqual([c.args[0] for c in self.api.call_args_list], ["/status", "/auth/me"])
            self.api.side_effect = [{}, dict(id=4, permissions=2)]
            with self.assertRaises(module["Expired"]):
                reopened.restore()
            self.api.reset_mock()
            reopened.address = "https://different.example.invalid"
            with self.assertRaises(Problem):
                reopened.restore()
            self.api.assert_not_called()
            profile.forget()
            self.assertEqual(run.call_args.args[0][1], "clear")
            self.assertFalse(Profile("a"*64).saved)

    def test_no_keyring_fallback_and_no_temporary_storage(self):
        self.session.cookies["connect.sid"] = "mock-cookie"
        with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, XDG_DATA_HOME=home), \
                patch("subprocess.run", side_effect=subprocess.TimeoutExpired("secret-tool", 7)) as run:
            data = dict(method="jellyfin", remember=True)
            Profile("").remember(self.session, data)
            self.assertFalse(list(Path(home).iterdir()))
            profile = Profile("a"*64)
            profile.remember(self.session, dict(method="jellyfin", remember=False))
            run.assert_not_called()
            self.assertIn("keyring", profile.remember(self.session, data))
            self.assertFalse(Profile("a"*64).saved)
            self.assertNotIn("mock-cookie", profile.path.read_text())
            self.session.base = module["origin"]("http://127.0.0.1:5055")
            self.assertIn("HTTPS", profile.remember(self.session, data))
            self.assertEqual(run.call_count, 1)

    def test_cold_titles_use_bounded_parallel_reads_and_cache(self):
        barrier = threading.Barrier(4, timeout=3)
        def lookup(path):
            barrier.wait()
            return dict(title="Title "+path[-1])
        self.api.side_effect = lookup
        entries = [dict(type="movie", media=dict(tmdbId=i)) for i in range(1, 9)]
        self.session.request_titles(entries)
        self.session.request_titles(entries)
        self.assertEqual(self.api.call_count, 8)
        self.assertEqual(self.session.title("movie", 7), "Title 7")
        self.session.request_titles([dict(type="tv", media=dict(tmdbId=9, name="Inline title"))])
        self.assertEqual(self.session.title("tv", 9), "Inline title")

    def test_artwork_and_metadata_are_bounded(self):
        item = dict(posterPath="/poster-12.jpg", backdropPath="/wide.png", voteAverage=8.24,
                    overview="  text   "*1200, releaseDate="2026-02-20")
        card = module["visuals"](item, {"jellyfinMediaId":"f"*32})
        self.assertEqual((card["poster"],card["backdrop"],card["rating"],card["year"]),
                         ("/poster-12.jpg","/wide.png","8.2","2026"))
        self.assertEqual(len(card["synopsis"]),1000)
        for path in ["/../bad.png", "https://example.invalid/x.png", "//cdn/test.jpg",
                     "/x.svg", "/x.jpg?secret", "/x.jpg#frag", "/"+("q"*101)+".jpg", 3]:
            invalid=module["visuals"](dict(posterPath=path,voteAverage=11),dict(jellyfinMediaId="/other"))
            self.assertFalse(invalid["poster"] or invalid["jellyfinId"] or invalid["rating"])

    def test_catalog_partial_failure_and_expiry(self):
        def fetch(path, **kw):
            if path=="/discover/tv/upcoming":
                raise Problem("Unavailable")
            return dict(results=[dict(id=67,mediaType="movie",title="Ocean",posterPath="/poster.jpg",
                                      mediaInfo=dict(status=5))],totalPages=3)
        self.api.side_effect=fetch
        feeds=self.session.dispatch(dict(op="browse",page=1,mode="discover"))["shelves"]
        self.assertEqual([f["mode"] for f in feeds], ["trending","movies","shows","upcoming","comingTV"])
        self.assertTrue(feeds[-1]["failed"])
        self.assertFalse(feeds[0]["rows"][0]["canRequest"])
        self.assertEqual(feeds[1]["rows"][0]["status"],"Available")
        self.api.side_effect=module["Expired"]("expired")
        with self.assertRaises(module["Expired"]):
            self.session.catalog()

    def test_request_poster_and_identity_reuse(self):
        item=dict(id=14,title="Demo",mediaType="movie",posterPath="/safe.jpg",voteAverage=7.29)
        self.session.discovery_rows("movies",1,dict(results=[item],totalPages=1))
        self.api.return_value=dict(pageInfo=dict(pages=1),results=[dict(id=4,type="movie",
            requestedBy=dict(id=3),media=dict(tmdbId=14,status=5,jellyfinMediaId="a"*32),status=5)])
        card=self.session.requests(False,1)["rows"][0]
        self.assertEqual((card["poster"],card["rating"],card["mid"],card["jellyfinId"]),("/safe.jpg","7.3",14,"a"*32))
        self.assertEqual(self.api.call_count,1)

    def test_viewer_cannot_manage_or_request_tv(self):
        self.session.selection = ("tv", 8, [1])
        for data in (dict(op="browse", mode="queue", page=1), dict(op="approve", rid=7),
                     dict(op="decline", rid=7), dict(op="request", seasons="all")):
            with self.assertRaises(Problem):
                self.session.dispatch(data)
        self.api.assert_not_called()

    def test_movie_confirmation_consumed_once(self):
        self.session.selection = ("movie", 42, [])
        self.api.return_value = {"id": 8}
        self.session.dispatch({"op": "request"})
        with self.assertRaises(Problem):
            self.session.dispatch({"op": "request"})
        self.api.assert_called_once_with("/request", dict(mediaType="movie", mediaId=42, is4k=False))

    def test_all_seasons_and_invalid_selection(self):
        self.session.permissions = 32
        self.session.selection = ("tv", 9, [2])
        with self.assertRaises(Problem):
            self.session.dispatch(dict(op="request", seasons=[1]))
        self.session.selection = ("tv", 9, [2])
        self.api.side_effect = [dict(seasons=[dict(seasonNumber=2),dict(seasonNumber=3)]), {"id": 10}]
        self.session.dispatch(dict(op="request", seasons="all"))
        self.api.assert_called_with("/request", dict(mediaType="tv", mediaId=9, seasons=[2], is4k=False))

    def test_empty_or_changed_seasons_never_submitted(self):
        self.session.permissions = 32
        self.session.titles[("tv", 9)] = "Fixture"
        self.api.return_value = dict(seasons=[dict(seasonNumber=n) for n in (0,1,2)],
            mediaInfo=dict(status=4, seasons=[dict(seasonNumber=1,status=5),dict(seasonNumber=2,status=2)]))
        with self.assertRaises(Problem):
            self.session.dispatch(dict(op="select", kind="tv", mid=9))
        for choices in ([], [2]):
            self.session.selection = ("tv", 9, choices)
            with self.assertRaises(Problem):
                self.session.dispatch(dict(op="request", seasons="all"))
        self.assertEqual([c.args for c in self.api.call_args_list], [("/tv/9",), ("/tv/9",)])

    def test_title_outage_keeps_other_cards_and_retries_without_masking_expiry(self):
        self.session.manager = True
        rows = [dict(id=i, type="movie", requestedBy=dict(id=3), status=1, media=dict(tmdbId=i))
                for i in (7, 8)]
        def fetch(path, **kw):
            if path == "/request":
                return dict(pageInfo=dict(pages=1), results=rows)
            if path == "/movie/7":
                raise Problem("Unavailable")
            return dict(title="Other")
        self.api.side_effect = fetch
        first, second = self.session.requests(True, 1)["rows"]
        self.assertEqual((first["title"], first["canManage"]), ("Request #7", False))
        self.assertEqual((second["title"], second["canManage"]), ("Other", True))
        self.api.side_effect = [fetch("/request"), module["Expired"]("expired")]
        with self.assertRaises(module["Expired"]):
            self.session.requests(True, 1)
        self.api.side_effect = [fetch("/request"), dict(title="Recovered")]
        self.assertTrue(self.session.requests(True, 1)["rows"][0]["canManage"])

    def test_review_changed_before_approval(self):
        self.session.manager = True
        row = dict(id=7, status=1, updatedAt="old", requestedBy=dict(id=3), type="tv",
                   media=dict(tmdbId=15, name="Series"), seasons=[dict(seasonNumber=2)])
        self.session.request_titles([row])
        self.session.request_card(row, True)
        self.api.return_value = dict(row, updatedAt="changed")
        with self.assertRaises(Problem):
            self.session.dispatch(dict(op="approve", rid=7))
        self.api.assert_called_once_with("/request/7")
        for change in (dict(id=8), dict(media=dict(tmdbId=16)), dict(seasons=[dict(seasonNumber=3)])):
            self.session.request_card(row, True)
            self.api.return_value = dict(row, **change)
            with self.assertRaises(Problem):
                self.session.dispatch(dict(op="approve", rid=7))
        self.assertTrue(all(call.args == ("/request/7",) for call in self.api.call_args_list))
        self.session.request_card(row, True)
        self.api.return_value = row
        self.session.dispatch(dict(op="decline", rid=7))
        self.api.assert_called_with("/request/7/decline", {})

    def test_transfers_weight_bytes_and_filter_packs_seasons_and_quality(self):
        track = module["tracking"]
        first = dict(downloadId="private-id",title="private-release",status="downloading",
                     size=100,sizeLeft=25,timeLeft="00:02:03",episode=dict(seasonNumber=2))
        second = dict(first,downloadId="other",size=300,sizeLeft=175,timeLeft="1.02:03:04.0")
        unrelated = dict(first,downloadId="wrong",episode=dict(seasonNumber=1),size=20000)
        media = dict(status=3,status4k=3,downloadStatus=[first,first,second,unrelated,dict(first,episode=None)],
                     downloadStatus4k=[dict(second,sizeLeft=0)])
        row = dict(status=2,type="tv",media=media,seasons=[dict(seasonNumber=2)])
        self.assertEqual(track(row),dict(status="Downloading",percent=50,eta=93784,transfers=2))
        self.assertNotIn("private",json.dumps(track(row)))
        high = dict(row,is4k=True)
        self.assertEqual(track(high),dict(status="Awaiting import",percent=100,eta=None,transfers=1))
        media["status4k"]=5
        self.assertEqual(track(high)["status"],"Available")
        self.assertIsNone(track(high)["percent"])
        self.assertEqual(track(row)["status"],"Downloading")
        self.assertEqual(track(dict(row,seasons=[dict(seasonNumber=5)]))["status"],"Approved")
        self.assertEqual(track(dict(row,seasons=[]))["status"],"Approved")

    def test_unreliable_download_values_never_invent_progress_or_availability(self):
        track=module["tracking"]
        job=dict(size=1000,sizeLeft=1,timeLeft="00:00:08",status="downloading")
        media=dict(status=3,downloadStatus=[job])
        row=dict(status=2,type="movie",media=media)
        self.assertEqual(track(row)["percent"],99)
        for size,left in [(0,0),(-2,1),(4,5),(100,-1),(None,10),("100",25),(True,0),(2**62,0)]:
            media["downloadStatus"]=[dict(job,size=size,sizeLeft=left,timeLeft="untrusted")]
            self.assertIsNone(track(row)["percent"])
            self.assertIsNone(track(row)["eta"])
        for phase,label in [("queued","Queued"),("paused","Paused"),("warning","Needs attention"),("completed","Awaiting import")]:
            media["downloadStatus"]=[dict(job,status=phase)]
            self.assertEqual(track(row)["status"],label)
            self.assertIsNone(track(row)["eta"])
        for phase,label in [(1,"Pending"),(3,"Declined"),(4,"Failed")]:
            self.assertEqual(track(dict(row,status=phase))["status"],label)
        media["status"]=7
        self.assertEqual(track(dict(row,status=5))["status"],"Deleted")

    def test_poll_remembers_milestones_not_percentage_and_can_rebaseline(self):
        media=dict(tmdbId=19,status=3)
        row=dict(id=11,status=1,type="movie",requestedBy=dict(id=3),media=media)
        self.api.return_value=dict(results=[row])
        self.session.titles[("movie",19)]="Echo"
        def changes():
            return [r["status"] for r in self.session.updates()["changes"]]
        self.assertEqual(changes(),[])
        self.api.assert_called_once_with("/request",take=50,skip=0,requestedBy=3,sort="modified")
        row["status"]=2
        self.assertEqual(changes(),["Approved"])
        media["downloadStatus"]=[dict(size=1000,sizeLeft=450,status="downloading")]
        self.assertEqual(changes(),["Downloading"])
        media["downloadStatus"][0]["sizeLeft"]=25
        self.assertEqual(changes(),[])
        media["downloadStatus"][0]["sizeLeft"]=0
        self.assertEqual(changes(),["Awaiting import"])
        media["downloadStatus"]=[]
        self.assertEqual(changes(),[])
        row["status"]=4
        self.assertEqual(changes(),["Failed"])
        row["status"]=5
        self.assertEqual(self.session.updates(True)["changes"],[])
        self.assertEqual(changes(),[])
        self.assertEqual(self.api.call_count,9)

    def test_unread_detail_requires_same_owner_type_request_and_media(self):
        data=dict(op="track",rid=13,mid=29,kind="movie")
        row=dict(id=13,status=5,media=dict(tmdbId=29,title="Example"),type="movie",requestedBy=dict(id=3))
        self.session.manager=True
        for patch in [dict(requestedBy=dict(id=4)),dict(id=12),dict(type="tv"),dict(media=dict(tmdbId=15))]:
            self.api.return_value=dict(row,**patch)
            with self.assertRaises(Problem):
                self.session.dispatch(data)
        self.api.return_value=row
        result=self.session.dispatch(data)["rows"][0]
        self.assertEqual(result["title"],"Example")
        self.assertFalse(result["canManage"])
        self.assertTrue(all(call.args==("/request/13",) for call in self.api.call_args_list))

    def test_availability_is_personal_and_not_repeated(self):
        media = dict(tmdbId=19, status=3, downloadStatus=[{"progress": 10}])
        row = dict(id=11, status=2, type="movie", requestedBy=dict(id=3), media=media)
        self.assertEqual(module["status"](row), "Downloading")
        self.api.return_value = dict(results=[row, dict(row, id=12, requestedBy=dict(id=4))])
        self.session.titles[("movie", 19)] = "Test movie"
        self.assertEqual(self.session.updates()["available"], [])
        row["status"] = 5
        self.assertEqual(self.session.updates()["available"], ["Test movie"])
        self.assertEqual(self.session.updates()["available"], [])
        self.assertNotIn(12, self.session.watching)


if __name__ == "__main__":
    unittest.main()
