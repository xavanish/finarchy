#!/usr/bin/env python3
"""Offline fail-closed checks; no server, saved profile, credential or GUI access."""
import copy
import unittest

from resumed_identity import verify_resumed_identity


class ResumedIdentityTests(unittest.TestCase):
    def setUp(self):
        self.expected = dict(serverId="1" * 32, userId="2" * 32, userName="viewer",
                             deviceId="disposable-device", credentialSha256="a" * 64)
        self.device = dict(UserId="2" * 32, DeviceId="disposable-device", AppName="Finarchy",
                           AppVersion="0.2.5", credentialSha256="a" * 64)
        self.observed = dict(serverId="1" * 32, deviceId="disposable-device", status=200,
                             invalidTokenStatus=401, credentialSha256="a" * 64,
                             credentialStore="secret-service", noPasswordOrNewLogin=True,
                             readOnlyEndpoints=["/System/Info/Public", "/Users/Me"],
                             me=dict(Id="2" * 32, Name="viewer",
                                     Policy=dict(IsAdministrator=False, IsDisabled=False)))

    def verify(self):
        verify_resumed_identity(self.observed, self.expected, self.device)

    def test_positive_saved_credential(self):
        self.verify()

    def test_empty_activity_cache_is_not_credential_failure(self):
        self.observed["sessions"] = []
        self.verify()

    def test_private_fallback_is_supported(self):
        self.observed["credentialStore"] = "private-fallback"
        self.verify()

    def test_guid_aliases_do_not_change_principal(self):
        self.observed["me"]["Id"] = "22222222-2222-2222-2222-222222222222"
        self.verify()

    def test_rejects_wrong_or_incomplete_evidence(self):
        mutations = {
            "server": lambda o: o.update(serverId="3" * 32),
            "device": lambda o: o.update(deviceId="other-device"),
            "principal": lambda o: o["me"].update(Id="3" * 32),
            "name": lambda o: o["me"].update(Name="other-viewer"),
            "admin": lambda o: o["me"]["Policy"].update(IsAdministrator=True),
            "disabled": lambda o: o["me"]["Policy"].update(IsDisabled=True),
            "missing-role": lambda o: o["me"]["Policy"].pop("IsAdministrator"),
            "nonboolean-role": lambda o: o["me"]["Policy"].update(IsAdministrator=0),
            "stale-response": lambda o: o.update(status=401),
            "missing-principal": lambda o: o.pop("me"),
            "malformed-id": lambda o: o["me"].update(Id="not-a-guid"),
            "changed-credential": lambda o: o.update(credentialSha256="b" * 64),
            "malformed-digest": lambda o: o.update(credentialSha256="not-a-digest"),
            "weak-negative-control": lambda o: o.update(invalidTokenStatus=200),
            "missing-negative-control": lambda o: o.pop("invalidTokenStatus"),
            "new-login": lambda o: o.update(noPasswordOrNewLogin=False),
            "unknown-store": lambda o: o.update(credentialStore="imported-token"),
            "invalid-store-type": lambda o: o.update(credentialStore=[]),
            "wrong-endpoint": lambda o: o.update(readOnlyEndpoints=["/Users/example"]),
            "raw-token": lambda o: o.update(token="must-not-be-accepted"),
            "nested-raw-token": lambda o: o["me"].update(AccessToken="must-not-be-accepted"),
        }
        baseline = copy.deepcopy(self.observed)
        for name, mutate in mutations.items():
            with self.subTest(name=name):
                self.observed = copy.deepcopy(baseline)
                mutate(self.observed)
                with self.assertRaises(ValueError):
                    self.verify()

    def test_activity_record_cannot_replace_valid_authentication(self):
        self.observed["sessions"] = [{"Client": "Finarchy"}]
        self.observed["status"] = 401
        with self.assertRaises(ValueError):
            self.verify()

    def test_registered_credential_must_also_match(self):
        for key, value in [("credentialSha256", "b" * 64), ("UserId", "3" * 32),
                           ("DeviceId", "other-device"), ("AppName", "Other"),
                           ("AppVersion", "0.0.0")]:
            with self.subTest(key=key):
                before = copy.deepcopy(self.device)
                self.device[key] = value
                with self.assertRaises(ValueError):
                    self.verify()
                self.device = before

    def test_missing_expected_fingerprint_is_not_learned_from_response(self):
        self.expected.pop("credentialSha256")
        with self.assertRaises(ValueError):
            self.verify()

    def test_errors_do_not_echo_private_evidence(self):
        self.observed["me"]["Name"] = "private-principal-name"
        with self.assertRaises(ValueError) as caught:
            self.verify()
        self.assertNotIn("private-principal-name", str(caught.exception))
        self.assertNotIn("a" * 64, str(caught.exception))


if __name__ == "__main__":
    unittest.main()
