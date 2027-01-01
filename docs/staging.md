# Finarchy 0.7.0 feature checks

## Offline 2.0

Open season details → **Save episodes…** and review your selection before
queuing it. In **Home → Downloads**, change **All downloads** to **Trip
planner** or **Watched and synced**. See the [user guide](user-guide.md#offline-trips).

Run `FINARCHY_TEST_SCENARIO=trip tests/ui-check` for selection, queue
limits, account changes and planning. The `offline` scenario uses generated
media with a local server to check saving, playback and progress sync.

## Personal Media Intelligence · local Phase 13

Open **Home → My viewing** and switch between 7, 30 and 90 days. Hover
over the chart for a daily count. Use **Details** to revisit a title.
The [user guide](user-guide.md#personalized-home) explains how the totals work.

Run `FINARCHY_TEST_SCENARIO=viewing tests/ui-check` for the synthetic panel
and `FINARCHY_TEST_BIN="$PWD/target/release/finarchy" python3 tests/protocol.py -k viewing_insights`
for account, data quality and privacy checks.

## Deep Omarchy Integration · local Phase 12

In **All settings → Controls**, try **Desktop media controls (MPRIS)**,
**Keep screen awake during playback** and **Hide titles and account details
in the bar**. All three default to off. Right-click the bar icon to check
progress and seek; middle-click to pause or resume.

Run `FINARCHY_TEST_SCENARIO=desktop tests/ui-check` for an isolated D-Bus
and generated Qt clip. Add `FINARCHY_TEST_DESKTOP_MPV=1` after `make advanced`
for embedded mpv. These tests require `dbus-run-session` and `python-gobject`.

## Advanced Playback Engine · local Phase 11

In **Playback settings** (Qt) or **Settings** (mpv),
change speed while paused, jump to a timestamp, then resume. On Direct Play,
press **L** to set A and again at least one second later to repeat. Check that
PiP retains the session, a manual seek clears repeat, and a new title starts
at normal speed. Watch Together keeps its synchronized controls.

## Intelligent Recommendations · `0.7.0-stage.8`

Try **Home → Pick for tonight**. Compare the default order with **Use recent watches**.
Check that changing filters works without refreshing, and that closing the picker
clears the selection. Personalization defaults to off under **All settings → Home**.

## Cinematic Experience 2.0 · `0.7.0-stage.7`

Hover over the timeline in either player to see the timestamp and available
Jellyfin thumbnails. **Chapters** opens a list with keyboard navigation.
Finarchy uses existing metadata; it never schedules extraction.

Under **All settings → Display**, control page transitions and opt into
muted local trailers. Under **Playback**, try ambient lighting or disable
thumbnail requests. Ambient lighting and automatic trailers default to off.
The [user guide](user-guide.md) explains availability and limits.

## Performance and security review

Progress updates now read active transfers and available storage separately
from saved titles. Account checks cover all five administrator pages and
the current profile. See the [Phase 8 review](phase-8.md) for measurements,
dependency changes and remaining manual checks.

## Server Intelligence

In **Profile → Dashboard**, choose **Refresh** for a timestamped playback
snapshot. Filter devices by playback state and inspect **Transcoding** for
reported conversion reasons, dimensions and output bitrate. **Issues only**
filters recent activity. Pending restarts and scan problems appear as advice.
The new features use existing reads and never initiate maintenance.

## Picture-in-picture and desktop controls

In solo playback choose **PiP** or press **Ctrl+P**. Finarchy uses Hyprland
to float and pin its own window in the bottom-right corner of the current
monitor. Use your normal window manager shortcuts to move and resize it.
The same player continues with its subtitles, position, audio and volume.
Hover for controls. **Restore**, **Escape**, a double-click or **Ctrl+P**
returns to the regular layout. Entering PiP leaves fullscreen. **Stop** ends
playback. Next Up and progress recovery also return to the regular layout.

Right-click the Finarchy bar icon for **Play / pause**, **Mute / unmute**
and **Toggle mini player**. These controls are only for solo playback.
No global shortcuts, server settings or permanent window rules are added.

## Enhanced downloads

Select **Save offline** on a movie or episode. Close Downloads to add another
title. Finarchy downloads one video at a time and keeps your subtitle choice
for each title. Enable Greek encoding repair before downloading to apply it
to the selected external text track. Existing copies stay unchanged.

**Pause queue** holds upcoming transfers. The active transfer finishes.
Choose **Download next** to move an item to the front, or remove a waiting
item. New transfers wait during playback. **Cancel** removes an active
partial file. **Retry from start** checks Jellyfin permissions again.
The waiting list and failures are session-only. Switching accounts or
servers clears them. Completed downloads remain private to the saved account.

Use **Watched and synced** and **Largest first** to find space to reclaim.
Removal requires confirmation. Sync pending progress before removing a copy.
Free space is a snapshot; the 2 GiB reserve and 32 GiB per-video limit
still apply during transfer. Speed includes preparation time.

## Settings and advanced subtitles

In Settings, press **Ctrl+F**, type a few words, use ↑/↓ and Enter to jump
to a result. Escape clears the search. Try “Greek priority”, “cache” and
“second subtitle”. Selecting a result never saves a draft. Cancel a section
switch to keep your edits. Review the changes with **Save preferences**.
Device settings apply to the current server and account on this computer.
Shared preferences can affect other Jellyfin clients.

For source installs run `make install`. Rebuild optional mpv with `make advanced`.

In Details, choose **Preview subtitles** and a text track to read up to three
cues without changing the saved selection. **Find and manage subtitles** opens
Jellyfin's editor for the original edition when you have permission. Select a
language, search configured providers, then confirm a download to the server.

Under **Settings → Subtitles**, **Prefer forced subtitles** works with language
priority. The first matching language wins, then forced preference and source
preference. Manual choices including Off take precedence. **Repair Greek subtitle
encoding** tries Windows-1253 for Greek-tagged text delivered as legacy bytes
or wrapped in Latin-1. It cannot recover text already replaced with question
marks. It leaves server files and native decoder tracks alone.

Choose a primary track, then open **Playback settings** (Qt) or **Settings**
(mpv) for a second online text track. It appears opposite the primary captions.
Adjust either delay by 100 ms up to ±5 seconds. The primary also has one-second
steps. Native Qt captions use decoder timing. Second-track choices last only
for this playback session; offline playback retains its single saved track.
