"""Validate metadata-only evidence for the disposable viewer's resumed credential.

/Sessions is an in-memory activity cache, not a credential-validity predicate.
This verifier performs no I/O and must never receive raw passwords or tokens.
The live operator probe obtains /Users/Me with the guest's existing credential,
exports its digest only, and checks an altered credential is rejected. The server
record is selected by the expected device, never by enumerating credentials.
"""
from __future__ import annotations

import hmac
import re
from collections.abc import Mapping


def _require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def _has_raw_credentials(value: object) -> bool:
    if isinstance(value, Mapping):
        return any(str(k).lower() in {"password", "token", "accesstoken"}
                   or _has_raw_credentials(v) for k, v in value.items())
    if isinstance(value, list):
        return any(_has_raw_credentials(v) for v in value)
    return False


def _guid(value: object) -> str:
    _require(isinstance(value, str), "Missing identity identifier.")
    _require(bool(re.fullmatch(r"(?:[0-9a-fA-F]{32}|[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12})", value)),
             "Malformed identity identifier.")
    return value.replace("-", "").lower()


def _fingerprint(value: object) -> str:
    _require(isinstance(value, str) and bool(re.fullmatch(r"[0-9a-f]{64}", value)),
             "Missing or malformed credential digest.")
    return value


def verify_resumed_identity(observed: Mapping, expected: Mapping, server_device: Mapping) -> None:
    """Fail closed on wrong principal/device/server/credential or weak controls.

    `expected` comes from the saved fixture, not the current response. The separate
    server_device attestation contains metadata and a digest, never AccessToken.
    Matching source/running binaries, profile bytes, UI and server baselines are
    separate required checks; this function does not claim to perform those.
    """
    for record in (observed, expected, server_device):
        _require(isinstance(record, Mapping), "Invalid identity evidence.")
        _require(not _has_raw_credentials(record), "Raw credentials are not accepted as evidence.")
    _require(observed.get("status") == 200, "Saved credential did not authenticate.")
    _require(observed.get("invalidTokenStatus") == 401, "Invalid-credential control was not rejected.")
    _require(observed.get("noPasswordOrNewLogin") is True, "Fresh-login evidence cannot prove persistence.")
    _require(observed.get("readOnlyEndpoints") == ["/System/Info/Public", "/Users/Me"],
             "Unexpected authentication-probe endpoints.")
    _require(isinstance(observed.get("credentialStore"), str)
             and observed.get("credentialStore") in {"private-fallback", "secret-service"},
             "Unknown saved credential source.")
    _require(_guid(observed.get("serverId")) == _guid(expected.get("serverId")), "Wrong server.")
    device = expected.get("deviceId")
    _require(isinstance(device, str) and bool(re.fullmatch(r"[A-Za-z0-9_-]{1,128}", device)),
             "Invalid expected device.")
    _require(observed.get("deviceId") == server_device.get("DeviceId") == device, "Wrong device.")
    me = observed.get("me")
    _require(isinstance(me, Mapping), "Missing authenticated principal.")
    _require(_guid(me.get("Id")) == _guid(expected.get("userId")) == _guid(server_device.get("UserId")),
             "Wrong authenticated account.")
    name = expected.get("userName")
    _require(isinstance(name, str) and bool(name) and me.get("Name") == name, "Wrong authenticated name.")
    policy = me.get("Policy")
    _require(isinstance(policy, Mapping) and policy.get("IsAdministrator") is False
             and policy.get("IsDisabled") is False, "Expected an enabled non-administrator.")
    _require(server_device.get("AppName") == "Finarchy" and server_device.get("AppVersion") == "0.2.5",
             "Wrong registered client/version.")
    actual = _fingerprint(observed.get("credentialSha256"))
    _require(hmac.compare_digest(actual, _fingerprint(expected.get("credentialSha256")))
             and hmac.compare_digest(actual, _fingerprint(server_device.get("credentialSha256"))),
             "Saved credential changed or does not match its registered device.")
