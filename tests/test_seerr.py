"""Offline checks for the Seerr helper's account and mutation boundaries."""
import runpy
import unittest
from pathlib import Path
from unittest.mock import patch


module = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/seerr.py"))
Session, Problem = module["Session"], module["Problem"]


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

    def test_address_rejected_before_credentials(self):
        for address in ("http://example.org", "https://a:b@example.org", "https://example.org/?token=test"):
            with self.assertRaises(Problem):
                Session(dict(address=address))
        self.api.assert_not_called()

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
        self.api.return_value = {"id": 10}
        self.session.dispatch(dict(op="request", seasons="all"))
        self.api.assert_called_once_with("/request", dict(mediaType="tv", mediaId=9, seasons="all", is4k=False))

    def test_review_changed_before_approval(self):
        self.session.manager = True
        self.session.pending[7] = ("old", 3, "movie", False)
        self.api.return_value = dict(status=1, updatedAt="changed", requestedBy=dict(id=3), type="movie")
        with self.assertRaises(Problem):
            self.session.dispatch(dict(op="approve", rid=7))
        self.api.assert_called_once_with("/request/7")
        self.session.pending[7] = ("changed", 3, "movie", False)
        self.session.dispatch(dict(op="decline", rid=7))
        self.api.assert_called_with("/request/7/decline", {})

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
