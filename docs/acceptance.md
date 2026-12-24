# Finarchy 0.4.0 acceptance checks

## Source build

From the source directory, run `make check`
and `make install` to build `bin/finarchy`. Use `make advanced` if you want
embedded mpv. See [build prerequisites](../CONTRIBUTING.md#build-from-source).
An installed development copy takes precedence over a bundled executable.

## Final acceptance

- On a saved account, verify separate subtitle and volume choices on two
  episodes, including after stopping, reopening and resuming from Home.
- Confirm Home shows the correct Spotlight logo and backdrop when available.
  A missing image should leave the title and controls usable. Keep diagnostic
  logs private; other playback and artwork URLs may carry credentials.
- Check the Seerr scenarios below on a trusted account. Test real requests,
  approvals or playback only when deliberately intended.
- Before promotion, verify a fresh source build, the matching public Linux
  helper and its provenance, and a clean installation without a local override.
  Verify the submitted commit separately from any Marketplace catalog version.

## Seerr personalization

![Fictional movie and series release calendar](screenshots/calendar-stage.webp)

Save a title to both lists, remove it from one and check **For you**. Use **Calendar** to open a dated premiere. In **Customize**, move a row up and hide another, then save. Sign in again with the same account to check persistence. Temporary connections retain no lists after disconnect.

## Desktop notifications

Turn on **Alerts** in Requests, open **Alert settings** and enable desktop notifications. Status is hidden by default. Background checks need a separate opt-in. Click an alert to open the request. Confirm that playback stays idle and that switching accounts resets consent.

`python3 tests/desktop-alerts.py` uses a private D-Bus session, a synthetic notification service, real `notify-send` and the loopback Seerr fixture. Requires PyGObject, `dbus-run-session` and `libnotify`.

## Seerr download tracking and alerts

![Transfer progress for a fictional series](screenshots/tracking-stage.webp)

In **Requests → My requests**, select a title and turn on **Alerts**. Check the percentage and time estimate when Seerr supplies queue details. A completed transfer can still be waiting for import. Open the bell after a status change and select the request to check its current state. Only **Play now** starts playback. [Sample bell notification](screenshots/alerts-stage.webp).

`FINARCHY_TEST_SCENARIO=requests tests/ui-check` uses a local fixture for approval, season filtering, transfer progress, import, availability, notification reads and account changes. `python3 -B tests/test_seerr.py` covers weighted transfers, quality variants, malformed sizes and personal ownership.

## Unified search

![Combined Jellyfin and Seerr search with fictional titles](screenshots/search-stage.webp)

Search from the top bar, then select **Include Seerr**. Check a movie that is already in your library, a missing title and a series with missing seasons. Library posters should still open Jellyfin details. Select a Seerr poster to review the title and **Results** to return. **See all on Seerr** includes matches omitted from the combined grid. Close and reopen Finarchy to check that main searches are private to Jellyfin again. Run `FINARCHY_TEST_SCENARIO=unified-search tests/ui-check` for isolated failure, paging and account-switch checks.

## Seerr discovery

![Seerr discovery with fictional titles](screenshots/seerr-stage.webp)

Open **Requests → Discover** and try the featured arrows, a poster in a lower row, **Back**, **See all**, and a search. Resize the window and check that every action stays reachable. **Play now** checks the current account’s library first. If you have multiple editions or a missing provider ID, use Jellyfin search to pick a copy. [Demo artwork credits](screenshots/credits.md).

## Playback and account checks

Set different levels on two videos, stop and reopen each. Check that temporary mute leaves the chosen volume intact and that both players use the same level for the same title.

Use the matching 0.4.0 Rust helper. Older helpers lack playback memory, the Seerr account scope, `seerrMatch` and TMDB IDs in library search.

Open **Home → Requests**, enter your trusted HTTPS Seerr address, and use **Test connection**. Check the Jellyfin username and available account types. After sign-in, reopening Finarchy should restore the address. With **Remember me** enabled, check **Use saved session** after a shell restart. **Disconnect** removes the saved session. Use the isolated `FINARCHY_TEST_SCENARIO=requests tests/ui-check` fixture for requests and approvals.

Choose a subtitle in Details or during playback, stop, and resume the same movie or episode from Home. Check again after restarting Finarchy. The choice should override language priority for this title only. Choose Off to keep subtitles off. Temporary connections do not save choices.
