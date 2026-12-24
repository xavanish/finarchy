# Testing Finarchy

See the [0.4.0 acceptance checks](acceptance.md) for the playback and Seerr scenarios.

`make test` builds the locked release backend and runs unit, mock Jellyfin, connection/discovery, setup, metadata, and selected identity checks. It does not install the backend, open a real saved session, or restart Omarchy. Python 3.11 or newer is required for the metadata checks.

```sh
cargo fmt --check
cargo clippy --locked --all-targets -- -D warnings
make test
```

## UI

The UI harness needs Quickshell, Omarchy's installed shell modules, Qt Multimedia and FFmpeg:

```sh
FINARCHY_TEST_SCENARIO=requests tests/ui-check
FINARCHY_TEST_SCENARIO=unified-search tests/ui-check
FINARCHY_TEST_SCENARIO=spotlight tests/ui-check
FINARCHY_TEST_SCENARIO=subtitle-memory tests/ui-check
FINARCHY_TEST_SCENARIO=episode-navigation tests/ui-check
python3 tests/desktop-alerts.py
FINARCHY_TEST_SCENARIO=home-personalization tests/ui-check
FINARCHY_TEST_SCENARIO=offline tests/ui-check
make advanced
FINARCHY_TEST_SCENARIO=advanced tests/ui-check
FINARCHY_TEST_SCENARIO=streaming FINARCHY_TEST_PLATFORM=wayland tests/ui-check
```

The Seerr scenarios use a loopback fixture. The desktop test uses a private
D-Bus session and a synthetic notification service with `notify-send` and
PyGObject. The Spotlight tests check authenticated backend reads and inline
artwork rendering, including invalid or missing images.

The advanced scenario starts Sway with a private headless Wayland output for
OpenGL. It checks pixels from the embedded surface, fullscreen, the settings
overlay, playback controls and progress using a generated clip and null audio.

The offline scenario uses the release helper from `make test`, an isolated profile
and a generated movie. The loopback fixture rejects requests after the download.
The test plays the local file, stops, checks for pending progress and restores
the fixture to verify automatic synchronization on reopening.

Other scenarios include `ui`, `fullscreen`, `theme`, `branding`, `poster-indicators`, and `dashboard-scan`. Offscreen uses a stand-in surface for the layer-shell panel and does not prove native video rendering. Wayland tests open a temporary window. Some broad native runs have shown focus and timing sensitivity.

## Jellyfin and the desktop

GitHub Actions covers backend and installer checks. It does not certify playback or live administrator mutations. The experimental candidate was also tested in a clean Omarchy 4.5 VM against disposable Jellyfin: install without Cargo, sign-in, direct playback, subtitles, exact stop/resume, and removal. An initial summon timed out even though the window opened.

For further live tests, use a separate Jellyfin instance and generated media. See the [lab notes](../tests/lab/README.md). Never use your real account or library as a mutation fixture.
