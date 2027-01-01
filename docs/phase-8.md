# Phase 8 review · local stage.6 · 2026-12-31

## Permissions and desktop integration

The Dashboard, Users, Libraries, Plugins and Scheduled tasks now share an
administrator check. The user ID must match the configured account and any
reported server ID must match the saved server identity when known. A
present disabled flag must be boolean false. The same identity checks apply
to profile reads and changes. The account reader requires HTTP 200.
The existing confirmation and stale-edit checks still apply.

PiP checks the compositor address, window flags, bounded coordinates and
positive dimensions before dispatch. Qt sequences are accepted for position
and size. The native fixture uses a generated clip and a disposable window.

## Dependency review

OSV's batch API reported RUSTSEC-2026-0649, -0650 and -0659 for serde_json,
RUSTSEC-2026-0592 for url and a maintenance warning (RUSTSEC-2026-0543)
for chrono. The lockfile now uses serde_json 1.0.158, url 2.5.9 and time
0.3.55. A repeat query for all 106 locked crates.io package/version pairs
returned no matches. This check covers published advisories for those
versions. System Qt, FFmpeg and mpv packages are outside its scope.
Refresh third-party notices when building a distributable bundle.

## Measurements

Use the release helper in an isolated test profile:

```sh
export FINARCHY_TEST_BIN="$PWD/target/release/finarchy"
python3 tests/performance.py
python3 tests/offline_performance.py
```

With nine synthetic libraries and 40 ms delay per request, median Home
time was 164.2 ms before and 164.5 ms after the changes. Details was
41.1 and 41.0 ms respectively. Both runs used one upstream request for ten
tagged artwork reads and peaked at three concurrent requests.

With 250 generated saved titles and no active jobs, the median of 21 calls
was 6.159 ms for `list` and 0.022 ms for `transfers` in the same build.
Compact JSON results were 61,440 and 40 bytes. Active jobs add a row per
transfer. A full list still runs on completion, reopening and explicit
refresh. These measurements isolate catalog overhead; actual download
throughput and live playback remain for owner testing.
