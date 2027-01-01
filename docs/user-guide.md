# Finarchy user guide

**New in 0.4.0:** [Seerr setup](../README.md#connecting-seerr-optional) · [Watchlist and calendar](../README.md#personalize-seerr) · [Download tracking](../README.md#track-seerr-requests) · [Desktop notifications](../README.md#desktop-notifications)

[Offline mode](../README.md#offline-mode) · [Watch Together](../README.md#watch-together) · [Advanced player](../README.md#optional-embedded-mpv-player)

### Offline trips

From a season, choose **Save episodes…**. Select individual episodes or
use **Select unwatched** to fill available slots from the loaded season.
Review the list, then press **Queue**. Finarchy orders episodes by number
when available and skips copies already saved or queued. The session queue
holds 24 titles including active and failed jobs. Keep the shell running.
Downloads use the original edition and each episode’s subtitle preferences.
Use individual episode details to pick a specific track. A saved account
and Jellyfin download permission are required. Wait for **Ready offline**.

In **Home → Downloads**, change **All downloads** to **Trip planner**.
Choose 30–360 minutes and optionally require a saved subtitle track.
The planner considers unfinished videos in the selected sort order, skipping
any that exceed the remaining time. It uses your local position at 1×.
Copies with unknown length, missing files, active sync or conflicting
progress are excluded. Search narrows the plan. Start each title manually.

**Watched and synced** shows the video size of the matching completed
copies. Pending progress, conflicts and active sync exclude a copy from
this review. **Remove** still requires confirmation for each local copy.

### Personalized Home

**My viewing** summarizes your signed-in account. Choose 7, 30 or 90 UTC
calendar days, including today. Hover over the chart for a daily count.
The panel ranks up to five genres and five series, and lists up to 12 recent
titles. **Details** opens the selected movie or episode without starting it.

Jellyfin supplies up to 250 recently played movies and episodes marked
watched. Each title counts once, on its latest valid play date. An episode
counts toward its series when a series ID and name are available. Titles
can belong to multiple genres. **Title runtime** adds known lengths, so a
rewatch, partial play or a change of playback speed can make your actual
viewing time different. The panel flags missing lengths and the sample cap.

Opening or refreshing the panel reads your own Jellyfin history. Date
filters use the same snapshot. Closing the panel or switching accounts clears
it. Finarchy saves no separate history for this feature.

Open **Pick for tonight** for a sample of up to 48 unwatched movies.
**Another pick** cycles through matches. **New sample** asks Jellyfin for
a fresh selection, which may overlap. Only **Play** starts the movie.
Mood uses English genre tags. For localized metadata, try the genre list.
Runtime limits exclude unknown lengths, and actor search covers up to
12 credited actors per movie. Filters run locally within this sample.

Favorites get a boost and community ratings break ties. **Use recent watches**
asks Jellyfin for up to 16 recently played movies. Finarchy compares genres
and actors on this device and explains matches with the three closest films.
It saves no additional viewing history and contacts no outside recommendation
service. Closing clears the picks. Set the default under **All settings → Home**.

**Spotlight** features up to six movies and series with landscape artwork.
It mixes recently added titles across libraries with up to two suggestions
from visible recommendation rows. Turn off **Include suggested titles in
Spotlight** under **Settings → Home** to show recent additions only. Use **‹** / **›** to
browse, **Play** or **Resume** to watch, or **Details** to inspect a title.
**Trailer ↗** opens a Jellyfin-provided web link only when you click it.
On narrow windows, look for the trailer in Details.

For the current title, Finarchy compares up to three small backdrop previews
from your Jellyfin server. Local face detection and image contrast guide the
crop as the window changes size. The detector can miss faces, especially in
illustrations and profiles. Unavailable previews and compact layouts use the
full image. The original title logo appears when available, otherwise the
title is shown as text.

No external image service is involved. The helper caches up to 128 framing
results in `spotlight-v1.json` in Finarchy's local data folder, keyed by a
hash of server, account, title, image index and artwork tag. This cache holds
numbers, not pictures or login credentials. New artwork tags trigger fresh
analysis.

The banner advances every 12 seconds while Home is active and the pointer
is away from the banner. Use **Ⅱ** to pause motion for this session. Omarchy's
reduced-motion setting disables automatic movement. For a compact Home, turn
off **Show cinematic Spotlight on Home** in the Finarchy bar widget settings.
Hiding Recently added in Profile also hides Spotlight for that account.

Home can show **Recommended for you**, **Because you watched…**, **Your
favorites**, and **Unwatched movies**, alongside libraries, Continue watching,
Next Up and Recently added. Recommendations use up to two recently watched
titles and Jellyfin's similar-title results, exclude watched or duplicate
suggestions, and use only the signed-in account's accessible library.
No viewing history is sent to an external AI service.

**Continue a Series** highlights episodes added or premiered in the past
30 days from the first page of Next Up. **Recently Released** uses premiere
dates from the past 90 days. **Rediscover** offers completed movies and
series last watched at least 180 days ago. These rows appear when eligible
titles have dates. Continue watching sorts unfinished videos first within
each page, starting with the most recently played.

In **Profile → Home**, use the switches to enable rows and **Move up / Move
down** to arrange them, then save. Order and visibility belong to this
device, server and account; they do not change Jellyfin or other clients.
Recently added library rows move as one group. Profiles without history get
an explanation rather than fabricated suggestions. Unavailable optional
categories do not prevent ordinary Home content from loading.

**Continue watching** starts with a compact **Resume** card when a title is in
progress. It shows the episode number and time remaining when Jellyfin provides
them. Selecting Resume checks the latest server position. The card stays with
the row when you move or hide it. Select **Shortcuts** on Home or press **?**
outside text fields for a quick reference.

Administration → Libraries shows each library's cover. Select a library and
choose **Edit images…** to view, upload, replace or remove its artwork using
the image editor. Save or discard other library edits first. Image changes
require confirmation and administrator access; opening the editor changes
nothing and does not start a scan.

[README](../README.md) · [Testing](testing.md) · [Protocol](protocol.md)

Finarchy is a work in progress. Try write operations on a disposable Jellyfin server
before relying on its administration tools for an important library.

The home screen shows all accessible libraries (including empty ones), a Continue
watching row, Jellyfin's user-specific **Next Up** episodes, and a Recently added row
per non-Live-TV library. Next Up follows Continue watching in either row layout,
remains available when Continue watching is hidden, and never starts playback or
changes watched state by loading. Live TV is excluded
from Recently Added for every Finarchy account, without changing anyone's stored
Jellyfin preferences; it remains accessible under My libraries. Channel/program
items are also filtered out of latest-item responses. Click a library to browse its
folders, series, and seasons. Library browsing uses 60-item pages with a virtualized
poster grid, sorting and filters instead of the former 200-item cutoff.

Use **‹** and **›** beside each Recently added heading to browse the full
library. The row starts with Jellyfin’s grouped latest items, then fills in
older titles by date added. Wide windows load more posters automatically.
Continue watching, Next Up, Favorites and Unwatched also load more as you
browse. If a request fails, press **›** to retry from the same position.

Click a movie, series, season, or episode to open its Jellyfin-style details page:
full-width backdrop, original title logo, year, runtime, attributed ratings, synopsis, tags, directors,
writers, studios, genres, cast, provider links, and technical video/audio information.
**More like this** shows related titles from the signed-in library, and selecting a
cast or crew member lists their other titles. Series and season pages show responsive
grids of up to 12 episodes at a time with preserved scroll and progress. When multiple
media sources exist, **Edition** appears and refreshes streams, duration and subtitle
choices for regular and Advanced playback. Local trailers play inside Finarchy on
request without watch reporting; external trailer links open in your browser.
With **Display → Autoplay muted local trailers** enabled, opening a movie
with a local trailer starts a silent banner preview after three seconds.
It runs for up to 30 seconds. **Stop muted preview**, scrolling away, losing
window focus or starting playback ends it. The **Trailer** button opens
the regular player with sound. Finarchy never autoplays external links.

Community and critic scores keep their Jellyfin labels, and third-party ratings such
as IMDb, TMDB or Rotten Tomatoes require explicitly attributed metadata; Finarchy
makes no automatic third-party rating requests. Series and seasons show their children. Play/resume, favorite, and watched actions
are available here; favorite and watched changes are sent to Jellyfin only when
explicitly clicked. Playable posters also have a centered **▶** button that
highlights on hover and starts/resumes playback directly, without opening details.
Clicking elsewhere on the poster still opens details; the three-dot menu remains
separate. **Season posters also have the same centred Play button**: it resolves
that season's first available episode and starts it from the beginning, including
when it was already watched or partially played. **TV-show posters also have the
centred Play button**, including the genuine series result in title-only search:
it resumes the most recently played unfinished episode, otherwise uses Jellyfin's
Next Up, with a first-available-unwatched fallback for a new show. The selected
episode is fetched again for fresh progress and series identity before playback.
If no unfinished or unwatched episode exists, the same poster click starts the
show's first available episode from zero—**no extra confirmation dialog**.
Unfinished rewatches resume their saved position even if Jellyfin retains the
watched flag. Playback failures are also visible on search/library pages.
Library collections and other generic folders remain navigation-only.
Season artwork tries the season's own primary-image endpoint
before inherited series artwork, even when a list response omits the season image
tag; missing/broken season artwork still falls back to the series poster.

Artwork comes from the same Jellyfin image API as the web client, including image
tags for cache invalidation and inherited series/season artwork. Continue Watching
uses landscape thumbnails, with a fallback chain when an image is missing.
Recently Added and library media grids always use portrait poster cards, including
episodes with inherited series posters; an episode's type no longer changes the
card's orientation. Home/library and details pages use faster local scrolling
(120 scaled pixels per wheel notch and a 1.5× touchpad pixel-delta multiplier),
without changing desktop-wide settings or sideways poster-row gestures.

Hover over the seek bar for a timestamp. When available, Finarchy shows
the chapter name and Jellyfin trickplay thumbnail or chapter image. Select
**Chapters** and click a row or use Up/Down and Enter to jump without
changing pause state. Escape closes the list. Chapter and trickplay data
depend on the selected online edition; offline copies retain time-only seeking.

### Solo playback controls

Open **Playback settings** in Qt or **Settings** in Advanced playback.
The controls apply to this session, including PiP. A new session, including
a quality change that reopens the player, starts with the defaults.

- **Speed:** use `[` and `]` for 0.25× steps between 0.5× and 2×.
  Press `\` for normal speed. Resume positions stay on the media timeline.
- **Jump to time:** enter `8:15` or `1:08:15` and press Enter. The video
  must support seeking. Jumping while paused keeps it paused.
- **Section repeat:** on seekable Direct Play or offline video, press `L`
  to mark A, then `L` at B to repeat, then `L` to stop repeating.
  Choose B at least one second after A and half a second before the end.
  A manual seek clears an active loop. Automatic marker skips are suspended
  during repeat. Transcoded streams do not offer section repeat.
- **Timed pause:** select 5–90 minutes and click **Pause in …**. The clock
  continues while paused. Expiry never resumes or stops a paused video.
  The timer ends with this session and does not prevent next-episode autoplay
  if the video finishes first. Use **Cancel** to remove the timer.

Watch Together keeps control of the shared timeline.

Playback uses Qt Multimedia with direct play by default. Controls: Space to pause/play,
Left/Right and the rewind/fast-forward buttons to seek **15 seconds** by default
(custom distances remain available in Profile → Controls), and a **top-left arrow overlay** to stop and return
to browsing. The **bottom-right rectangular fullscreen icon overlay** expands the
same native window and hides the browsing header; its restore icon or Escape
returns to windowed playback without stopping. Double-clicking the video also
toggles fullscreen without pausing or resuming. Both icons have tooltips and
accessible names. In fullscreen, the title, transport, both navigation icons and
cursor fade after three seconds without activity, including while paused or with
the pointer resting on a control. Mouse/touchpad movement, any key, clicks and
scrolling reveal them and restart the timeout. Hover metadata/cursor changes alone
do not count as movement. Idle audio, subtitle and quality popups close with the HUD. Subtitles
remain visible while the HUD is hidden, and video fills the former control area.
Fullscreen notices and progress/recovery banners fade with the HUD and reappear
on input; their messages and recovery state are retained, never silently cleared.
During solo playback on Hyprland, choose **PiP** or press **Ctrl+P** to
pin the player across workspaces. This works in the Qt and embedded mpv
players. Move or resize it with your normal window manager controls.
Use **Restore**, **Escape**, **Ctrl+P** or a double-click to return to the
regular window without interrupting playback. **Stop** returns to browsing.
Next Up and progress recovery also restore the regular window.

Escape in the regular window still stops and returns to browsing. Stopping playback or
closing the window clears fullscreen for the next session. Two-finger
vertical scrolling over the video adjusts Finarchy's playback volume: fingers up
increase it, fingers down decrease it (including with natural scrolling enabled).
A brief percentage overlay confirms the change. Mouse-wheel notches adjust volume
by 5%; horizontal gestures are ignored, and volume stays within 0–100%. This does
not change system volume or browsing scroll behavior. Closing the
window or signing out stops playback. Codec support depends on Qt Multimedia.

The **Audio** dropdown labels source tracks by display title or language/codec/channel
count and maps sparse Jellyfin stream indexes to Qt's embedded-audio indexes.
Direct-play audio changes retain the source, session, paused state and position;
external audio is not offered as a native track. Transcoded output maps its selected
single audio track back to the original source index. Changing transcoded audio or
quality saves the exact final position before opening a replacement session, retaining
pause, volume and subtitle selection.

Finarchy remembers manually selected audio for the resolved movie or episode.
**Playback settings** also remembers subtitle size and delay and shows stream
diagnostics. Changes use 100 ms steps up to ±5 seconds and follow the title on
this device and account; temporary accounts do not save them. Qt native embedded
captions use the decoder’s styling and timing.

The **Quality** selector on details and inside playback offers **Direct play (default)**,
**1080p up to 8 Mb/s**, **720p up to 4 Mb/s**, **480p up to 1.5 Mb/s** and **Auto**.
Auto measures speed at startup when possible and permits conversion. It uses
Direct Play if the speed test is unavailable. The fixed resolution presets
explicitly request server-side H.264/AAC HLS (up to stereo), require fresh
account transcoding permissions, and respect a lower account bitrate limit. There
is no automatic fallback or surprise transcode. Choices are temporary for the active
account, reset on account/server change, and carry into the next episode. These
presets require finite on-demand video, not live streams. HLS starts at timeline zero;
Qt seeks to absolute resume/seek positions, keeping captions and progress aligned.
Playback-info requests are bounded/no-redirect, and returned HLS destinations must
match the configured server/base path and requested item before credentials are used.
Stopping/closing reports only this playback session; Jellyfin manages idle HLS encoder
expiry. Finarchy does not issue a global encoding kill or promise immediate encoder
termination. A transcode stopped before its first decoded frame sends only a failed
Stopped event without a position—never an unseen-media history update.

If an actively playing HLS stream's clock stops advancing for roughly ten one-second
checks, Finarchy shows **Playback stalled**, even if Qt still reports Playing.
After roughly twelve seconds of stalled playback, Qt tries reopening an established
solo stream at the last confirmed position. A persistent failure requires manual resume.
Intentional pause and initial paused-picture preparation are not treated as stalls.

When Jellyfin provides a valid intro or recap marker, the player offers **Skip intro**
or **Skip recap** (also **S**). Manual skips preserve pause state. For solo online
episodes, you can separately enable automatic intro and credits skips per series.

While watching a TV episode, use **Previous episode** or **Next episode** in the
player controls to move through Jellyfin’s episode order. A button is unavailable
when there is no episode in that direction. Finarchy saves the current position
before switching and keeps your fullscreen, quality, volume, and mute settings.
The controls don’t appear for standalone movies.

**Next Up** appears as a compact bottom-right card when Jellyfin's credits marker
starts, or **five seconds before the episode ends** if no marker is available.
It prefetches the next accessible episode without replacing or stopping Player.
A small poster preview uses series artwork first, then available episode artwork,
with a stable placeholder if no image is available.
It stays visible independently of the normal three-second HUD fade. By default,
the eighteenth local control, **Profile → All settings → Playback → Automatically
play the next episode**, enables a cancellable **15-second countdown** starting when
the preview appears and continuing across natural episode end. Turn that setting off
to keep Next Up manual. Automatic playback waits for both the countdown and the
final progress save;
it never skips a paused/buffering unfinished episode. Play next can be clicked
explicitly before the end and still saves the exact final position before advancing. Shared Jellyfin
stored autoplay preferences do not enable it. Pending/failed/recovered progress,
closing the window, navigation, cancellation or an account/server change prevents
advancement; stale discovery/play replies cannot reopen cancelled playback. Next
playback uses fresh server resume data and source track defaults, not copied sparse
indexes from the preceding file. Native fullscreen is retained across the transition.

Playback saves watch position to Jellyfin by default: start, pause/seek, periodic
progress and the exact final stop position are reported asynchronously. Resume reads
fresh server progress instead of trusting a cached poster. An immediate Resume waits
for the previous stop to finish saving. Failed saves are surfaced with local recovery
controls; checkpoints recovered after a crash require explicit Retry or Discard so
newer progress from another device is not silently overwritten. Unsynced or
recovered progress appears in a centered, opaque, theme-accented
card; long messages scroll within the window. Retry/Discard retain their explicit
confirmations and are disabled during playback. Ordinary successful-save work uses
the quieter bottom status instead. Fullscreen warnings still follow HUD visibility.
For diagnostics only,
`FINARCHY_WATCH_PROGRESS=0` disables watch-history reporting; explicitly requested
transcodes still receive failed-stop session cleanup without a watch position.

By default, Finarchy restores Jellyfin's account-specific subtitle track when
opening details or starting from a poster. This includes remembered choices
when enabled in Jellyfin. Explicitly selecting Off overrides that default.
Missing or removed tracks fall back to Off.

To choose a different order just in Finarchy, open **Settings → Subtitles**,
enable **Use language priority**, and enter language codes separated by commas.
With `ell, eng` and **Prefer external subtitles** on, the order is external
Greek → embedded Greek → external English → embedded English → Off. Turn off
**Prefer external subtitles** to try embedded tracks first within each language.
Click **Save preferences** and reopen the title. Turn off **Use language
priority** to restore Jellyfin's defaults.

Use the language tags Jellyfin reports, preferably three-letter codes. Greek
`el`, `gre` and `ell` match each other, as do English `en` and `eng`.
Only tracks already listed by Jellyfin are considered. Untagged tracks and
external image subtitles are skipped by automatic selection. You can still
choose a track or **Off** manually. Each new episode uses its own tracks.

The player clock displays `hh:mm:ss - hh:mm:ss` (elapsed and total), followed
by the estimated finish time in 24-hour `HH:mm` format. The estimate updates
after seeking or pausing and is omitted when the duration is unknown.

The Subtitles dropdown is available on the details page and inside the player,
including an Off option. Text subtitles (external or embedded SRT/ASS/WebVTT and
other formats Jellyfin can convert) are retrieved from Jellyfin as WebVTT and
synchronized to the player's position, including after seeking. Language, codec,
forced, and hearing-impaired labels come from Jellyfin. Text formatting is reduced
to plain text. Embedded image-based tracks depend on Qt's native codec support;
external image-based subtitles are not supported and show an explicit error.

- **UI**: QML, inside the Omarchy shell (`ui/`)
- **Backend**: Rust, one process, JSON lines over stdin/stdout (`src/`)
- **Auth**: Jellyfin user + password, token kept in the Secret Service

## Home navigation

The connected server's **name and logo** in the top-left form a clickable,
keyboard-accessible Home button. Before branding loads, or without a server name,
it falls back to **Finarchy**. Without a usable server logo, the header always
shows the bundled Finarchy logo beside **Finarchy**, even if a server name is known. The window title and bar tooltip follow the server,
but the **bar/tray icon always uses the Finarchy logo**, overriding server artwork
only in the bar/tray. Left-click toggles the window; **right-click** opens a themed
menu with **Reload**, **Restart Finarchy**, and **Quit Finarchy**. Reload returns
to Home and refreshes data and server branding. Restart starts a fresh Finarchy
helper and opens the window. Quit closes the window and stops the helper; click
the bar icon to start Finarchy again. Restart and Quit keep the desktop shell
running and refuse to interrupt downloads. The actions respect pending saves,
unsaved edits, and playback confirmation. Escape dismisses the menu; Up/Down
and Enter support keyboard selection. During solo playback, middle-click the
icon to pause or resume. Right-click for elapsed time, speed, mute, PiP and
seek controls. Back and Forward follow your configured distances. These
controls are hidden during Watch Together.

Under **All settings → Controls**, three optional switches apply to this device
and account:

- **Desktop media controls (MPRIS)** lets Omarchy and other session-bus apps
  play, pause, seek and stop the current solo video. Apps can see timing,
  playback state, speed and volume. The title is always **Finarchy**. No artwork,
  server address or account details are shared. Media key routing depends on
  the desktop and other active players. Requires `python-gobject` on Arch.
- **Keep screen awake during playback** requests idle inhibition for the
  video window on Wayland. Pause or stop to release it. Your compositor
  decides how to handle hidden windows.
- **Hide titles and account details in the bar** replaces the title, server
  and username with **Finarchy** in the bar. Progress remains visible.

These settings default to off. No keybindings or system idle settings change.

The application's plugin/launcher identity remains Finarchy. It returns to the main library home screen from details, folder browsing,
profile, dashboard, Users, Libraries, Plugins, and Scheduled tasks, clearing the old navigation stack and
refreshing home data read-only. Server artwork has no rectangular hover/focus
background or border; keyboard focus gently dims the logo instead. Text/fallback
Home buttons retain their normal themed feedback. In compact headers it becomes a **⌂** Home button.
Unsaved editor changes prompt before leaving; canceling preserves drafts. During
playback, Home asks before stopping the local player. Pending saves are not
interrupted. Home navigation is available to normal users as well as administrators.

Branding is fetched independently on signed-in account/route activation and manual
Reload/Refresh, without blocking library loading. A missing logo retries on reopening.
Temporary failures have at most three backoff retries while the window is open;
there is no periodic branding poll or closed-window retry. Names use Jellyfin's public
server information. A direct PNG wordmark in the familiar
`.pageTitleWithDefaultLogo` background rule is read from public branding CSS;
CSS itself and imported stylesheets are never executed or fetched. A temporary
failure keeps the previous logo or a bounded private last-good PNG copy scoped to
that server identity, route and account. Explicitly removed/unsupported artwork
clears that copy; identity mismatches never use it. Missing artwork without a usable
copy falls back to the Finarchy name and bundled logo (`ui/assets/finarchy-logo.png`). This local asset is independent of server
branding and requires no network request.
Logo reads are unauthenticated, redirect-rejecting, size/time/dimension bounded;
external artwork requires HTTPS and public resolved addresses. Only embedded PNG
data reaches QML, not raw external URLs. Late old-route/sign-out replies are ignored.
Reload also retries a failed image decode when its source data is unchanged; valid
artwork stays visible while a replacement is being decoded.

## Multiple Jellyfin servers

**Server ▾ → Manage servers…** adds/removes up to **five named connections**, each
with one Jellyfin address (including a reverse-proxy base path) and a
separately remembered login. The menu selects one active server, identified by a
**current** label rather than checkboxes. The active entry also uses the live theme's
accent colour, bold text and a subtle accent-tinted background. **Edit**, beside **Remove**, changes an
entry's name/address. Renaming preserves its login. Changing its address clears
only that entry's saved login and requires signing in again; no credential is sent
to the edited address. Stop playback before changing the active entry's address.
Edit checks the original name/address so a stale editor cannot overwrite a newer
change. Editing an inactive entry leaves the active server's login untouched. The old Local/Tailscale
toggle is no longer exposed; a remote/Tailscale URL can simply be a saved entry.
An existing installation appears as one initial connection using its active
address and current login, not two entries for its former aliases.

HTTPS is the default for other machines. Loopback HTTP (`127.0.0.1` or
`[::1]`) works without an exception when Jellyfin is on the same machine.
For an HTTP-only server on a private network, enter its literal IP with
`http://`. Finarchy asks you to confirm before signing in or saving that
address in **Server → Manage servers**. Choose **Yes** to allow HTTP for
that address only, or **No** to cancel. Public IPs and hostnames still require
HTTPS. HTTP does not protect the password or session on the network. Changing
the address or its HTTP permission clears the saved login. Finarchy never falls
back from HTTPS to HTTP.

Sign in once per connection. Credentials stay in the Secret Service, with private
0600 files as fallback; they are not stored in the connection list or returned to
QML. Signing out forgets only the selected connection's login, not other servers.
The sign-out action is at the **bottom of Profile ▾**, never a separate header button.
Removing a connection asks for confirmation, forgets its saved login, and never
removes anything on the server. If a verified saved destination rejects its token
with HTTP 401, selecting it opens its sign-in form without removing it or borrowing
another entry's credential. Cancellation still preserves the original connection.
Stop playback before removal. Removing the active
or last connection returns to sign-in. Adding a saved entry does not contact it.

New sign-ins use a persistent opaque per-connection device identity (including
Local and Remote addresses for the same Jellyfin), rather than sharing one login
device across all entries. Existing tokens retain their old device identity until
re-login. If a saved server's sign-in form shows the wrong address, enter the
correct address and your credentials. This connects for the current session
without changing the saved address or login. Use **Edit** in the server list
to make the address permanent. A temporary sign-in uses default local
preferences and ends when you sign out, choose a saved connection, or restart
the shell. If the saved server's identity is known, the temporary address must
lead to that same Jellyfin server.
Saved rows are authoritative rather than merged with stale active configuration.
Connection writers use a non-blocking cross-process lock, and sign-in rechecks the
saved-list revision before storing credentials. A concurrent list change refuses
the sign-in write instead of replacing another entry. Partial/error status replies
never erase the server menu; an explicit empty list still clears it normally.

Selecting an authenticated connection checks its public identity before sending
that connection's own token, then verifies the account. A failure keeps the active
connection, except an expired login intentionally opens the selected sign-in form;
a changed server identity never receives the saved token. Redirects
are refused. Connection checks run off the command loop, with a maximum of eight
finishing checks. **Cancel** immediately abandons selection; late responses cannot
activate it. Cancellation crossing a commit also restores the previous credential.
Server selection is available while signed out. Settings/editor protections remain;
selecting another server during playback asks before stopping the local player.

Connections, local preferences and inbox state are separated by the relevant
connection/server/account identity; server changes invalidate old UI replies.

## Search, pagination, sorting and filtering

Search starts with Jellyfin. [Include Seerr](../README.md#search-jellyfin-and-seerr-together)
shares submitted titles with Seerr until disabled, disconnected, or the window
or account changes. Movie and series filters apply to both sources. Sorting
and watch state apply to your library. Opening a Seerr result lets you review
the title before making a request.

The centred header field searches **movie and TV-show titles only** visible to the
selected Jellyfin account. Episode/season names are excluded server-side before
pagination and defensively filtered from responses. A same-named pilot episode is
not a second series result. Search filters offer All types, Movies and TV shows;
episode filtering remains available in library browsing and notifications are unchanged. Type up to 200 characters and press Enter or click the
search icon. Once a valid search is submitted, the input clears automatically;
the query stays with the results for paging/retry. Canceled draft/navigation
confirmation keeps typed text. Results use the existing poster, details, menu and direct-play
controls; **Load more results** fetches the next 60-item page. Empty/error/retry
states are explicit. A new query or account/server change invalidates old replies.
Searching from an editor protects unsaved drafts; searching during playback asks
before stopping. Narrow windows put the full-width field on a second header row.
Search and folder browsing both show Omarchy's live themed sorting/filter dropdowns
permanently on wide windows, without a redundant Sort / filter button. Narrow windows
retain that disclosure button to avoid crowding the poster grid. Sort by Name, Date added, Release year, Community rating or
Runtime, ascending/descending. Filter All/Unwatched/Watched/Favorites/In progress
and All types/Movies/Shows/Episodes. **Reset filters** restores name/ascending/all.
These are fresh Jellyfin queries, not sorting just the currently loaded cards.

Folders use **Previous page / Next page** with at most 60 items retained at once,
explicit counts, Refresh, errors and Retry. There is no longer a 200-item browsing
cutoff. Back restores the parent folder's page and criteria. Default folder browse
preserves the hierarchy; selecting watch/type filters searches media recursively
within that folder. Marking a poster watched or unwatched, changing its favorite
status, or refreshing the current page keeps your scroll position. Changing the
page, folder, or filters starts the grid at the top. Narrow windows collapse the controls behind Sort / filter to
leave room for posters. Details pages retain their existing bounded 200-child
preview; this is separate from paginated library browsing.

Search retains **Load more results** and deduplicates overlapping pages; its next
request advances by the server's page offset, not the number of retained cards.
Changing criteria returns to page one and discards old replies. Switching server/
account clears criteria, pages and results. Requests allow only fixed sort/filter
enums, 60-item pages and offsets up to 10 million; oversized responses are refused.

Episode cards—including those inside a season—show **S03E01 · Episode name** in
the title line **below** the artwork, not as a poster overlay. The series name is
retained as the secondary line. Codes use the server's season and episode numbers,
padded to at least two digits. Specials keep season zero; missing numbering metadata
does not invent a code. The episode-name prefix remains visible independently of
the year/secondary-label setting.

## New-media notifications

The outlined bell and red unread badge open a native **in-app-only inbox** for new
movies, shows and episodes. Only unread entries are shown. Selecting an entry
marks it read and opens details; it does not start playback. Entries include small
poster previews; missing/broken artwork falls back without hiding the title or episode information. Images
load only for visible inbox rows while the popup is open. Mark all read is available.
There are no desktop
notifications, sounds or polling while the Finarchy window is closed.

The first successful check establishes a baseline without announcing the existing
library. Subsequent checks run every **two minutes while the window is open**,
on opening/refreshing Home, and when opening the bell. Reopening catches up by
Jellyfin's DateCreated ordering; this is polling, not a real-time push guarantee.
A changed account-policy snapshot clears cached titles and establishes a new
baseline, rather than retaining items that might no longer be accessible.

Inbox/read state persists privately per server/account without tokens or artwork
URLs. Only bounded artwork identities/tags are saved; authenticated image URLs
are rebuilt for the current connection, including after token changes. Older
notifications without artwork metadata can still try their item's primary image.
History retains **200 entries**; a check scans at most **500 recent items**.
Large catch-ups show a limitation notice, not a promise of exhaustive delivery.
Items backdated earlier than the stored DateCreated watermark may not be detected.
Network/permission failures do not advance the saved cursor or overwrite the file.
Corrupt, unsupported-version or symlink stores are not overwritten.

## Profile, settings, and server dashboard

Profile and administration share a theme-aware settings workspace. The sidebar
separates **Your account**, preferences **On this device**, and **Server
administration**. The last group contains **Dashboard**, **Users**, **Libraries**,
**Plugins**, and **Scheduled tasks**. Narrow windows use the ☰
navigation drawer instead. Only the active page/editor is instantiated; switching
sections goes through the existing unsaved-change and pending-save guards.
Normal users have no administration sidebar entries or routes.

The account page keeps technical details collapsed. Settings use plain-text,
sans-serif labels, framed sections, and explicit Refresh actions. The sidebar,
panels, and action colors update with your Omarchy theme. The Save/Discard card stays
visible while edited profile preferences or permissions are pending. Settings
use two cards per row when there is room and reflow to a single column when the
window narrows, without clearing edits. Multiline settings keep a full row. The Dashboard
puts **Devices** near the top, with recent activity alongside on wider windows
and stacked on narrower ones. Playing and paused sessions appear before idle
ones. Cards show who’s watching, on which client, and what’s playing, along with
artwork and progress when available. Idle cards show the last activity if Jellyfin
reports it. Use **Refresh** to update the read-only snapshot; the device cards do
not control anyone's playback. Expand the preview to see all returned sessions
(up to 100). Playing and paused counts cover only that snapshot.
Window close now also protects profile drafts. Leave profile/administration before
switching server or signing out; Sign out is always the last account-menu action.

The original synthetic design study remains runnable through `design/preview` from the repository root;
production uses the real Service and existing editors, never the mock data.
The integrated redesign has baseline regression coverage, not completion of the
separately planned heavy manual/end-to-end testing stage. Performance impact has
not yet been formally benchmarked.

Use **Profile ▾ → My profile** for the native profile page, inside the existing
Finarchy window. It loads only when opened, with no web engine or browser handoff.

- Account name/ID, server identity/address, login/activity timestamps, password
  status, and the other account fields supplied by Jellyfin.
- Add/replace/delete your profile picture through a native file picker. PNG,
  JPEG, GIF, and WebP are accepted, with a 10 MiB upload limit; SVG is not accepted.
- Masked current/new/confirmation password fields. Changes require confirmation,
  and fields clear on submission or leaving the page. Current-password verification
  also applies to administrator self-changes. Other sessions may be signed out by
  Jellyfin after a password change; the current token is normally retained.
- Jellyfin's reset/remove-password control is available for eligible non-admin
  accounts. It explicitly warns that this removes the password, not sends email.
- **Permissions** is editable for administrators and read-only for other accounts.
  Native switches, numeric limits, and SyncPlay selection cover common settings;
  advanced restriction lists and access schedules use validated JSON arrays.
  Save requires confirmation; Discard restores the loaded values. Changes apply
  only to the signed-in account. Your own admin/disabled flags, authentication
  provider IDs, and server-managed failed-login count remain protected here.
- **Stored preferences** has native read/write controls for supported audio/subtitle
  language codes (for example `ell`/`eng`), subtitle mode, audio/subtitle selection
  memory, autoplay, missing/played/collection display and library-view ID lists.
  Save requires confirmation; Discard and navigation prompts protect drafts.
  Password-related, unsupported and unrecognized settings remain read-only.
  These are Jellyfin account preferences used by compatible clients—not a claim
  that Finarchy's player currently applies every setting.
  Saves recheck the current account and preference-access permission, merge edited
  fields into the fresh server configuration, and reject conflicts on changed
  values. An uncertain/failed save requires a successful Refresh before retrying;
  unrelated and unknown server settings are preserved.

Unsaved password or permission changes prompt before Back/tab changes/refresh. Mutations recheck
`/Users/Me`, require confirmation, and can only target the authenticated account.
Opening the page never changes account settings. Sensitive authentication fields
are not returned to the UI, and passwords are never persisted or logged.

**Profile ▾ → Dashboard** opens a native administrator overview
inside Finarchy: server name/version/OS/architecture, up to 100 connected sessions
with playing/paused/idle status, and the latest 20 activity entries. Overview data
refresh is explicit; only the read-only scan status polls while this Dashboard is
open. Connected sessions are not necessarily playing. Every refresh checks fresh
administrator permissions before loading and
again before returning data. Failed refreshes clear old data; Back, close, sign-out,
and route/account changes invalidate pending replies. Tokens, connection endpoints,
server filesystem paths, and detailed activity/error payloads are not exposed.

**Playback snapshot** counts all reported sessions. Playing totals separate
Direct Play, Direct Stream, transcoding and unknown methods. Paused sessions
have their own count. **Transcoding** filters the first 100 device cards to
active transcodes. Each card shows available audio and video conversion
details and recognized reasons. Output bitrate sums only reported values;
it cannot measure actual network traffic or CPU load.

**Issues only** shows warnings and errors among the latest 20 activity
entries. Check the snapshot time and refresh before planning maintenance,
since scan status can change independently of playback. Restart and scan
advice never starts a task or restarts Jellyfin.

**Scan all libraries** is a single-click action that immediately sends one
full-library scan request; there is no confirmation dialog or automatic retry.
Jellyfin processes scans asynchronously. While the Dashboard is open for an active
administrator, Finarchy reads the exact `RefreshLibrary` scheduled-task status every
two seconds and shows Jellyfin's reported percentage when available, or an
indeterminate bar when a scan is running without a percentage. If that task is absent
or ambiguous, progress is unavailable rather than guessed. The status read is
read-only; only the one explicit button action sends a scan request. Acceptance is
not completion, and Finarchy does not claim another actor's scan as its own. Only
verified administrators can see the Dashboard, which is accessible
from the account menu on every page, including My profile, Users, Libraries, Plugins,
and Scheduled tasks.
Normal users do not see a disabled/grey dashboard entry. Unsaved editor changes
prompt before navigation; canceling preserves the draft. During playback, opening
an account page asks before stopping Finarchy's local player; canceling leaves it
playing. Other users' streams are not affected. Opening the account menu only
rechecks permissions; it does not close editors or discard drafts.

The overview has native **Users**, **Libraries**, **Plugins**, and **Scheduled tasks**
sections (see below). General server settings and stream controls are not implemented
natively yet. The shared navigation redesign is integrated; heavier end-to-end
and regression testing remains a separate next stage. Opening these sections never changes settings
or sends playback/session commands.

**Profile ▾ → All settings** now opens native Display settings in the same guarded
workspace, without launching a browser. The six personal sections are available to
normal users too; Dashboard remains administrator-only.

### Finarchy-only settings

- **Display:** poster size, release-year/episode labels, cinematic page transitions
  and muted local trailer autoplay. The welcome panel uses your display name
  while the initial library loads and adds no startup delay.
- **Home:** show/hide My libraries, Continue watching and Recently added; optionally
  place Continue watching first. Next Up is independent of those visibility settings.
  Hiding every section while Next Up is empty shows a recovery hint. Live TV
  remains excluded from Recently Added regardless of these switches.
- **Playback:** **Seek and chapter thumbnails** controls timeline image requests.
  **Ambient video lighting** adds a narrow frame sampled from the playing video,
  reducing the video area slightly. It requires GPU rendering and turns off in PiP.
  Other options include starting volume (0–100%), Fit/Fill video framing and device/account-local
  next-episode autoplay (on by default; saved opt-out is respected). Fill crops edges;
  the starting level applies when a movie or episode has no saved volume.
  Setting a volume, including zero, saves it for that title. During playback, click the speaker
  icon to mute/unmute without changing the selected volume. Autoplay waits for the
  final save and a cancellable 15-second countdown.
- **Subtitles:** choosing a track or Off in Details or a player overrides language
  priority for that movie or episode. If the track disappears, Finarchy falls
  back to your preferences. Volume and subtitle choices are local to the saved
  account and device. Temporary connections do not save them. Settings include
  language order, external or embedded preference, plain-text size (12–48), White/Yellow/Cyan/Green color, background,
  bold and top/bottom position, with a synthetic live draft preview. This is not
  image-subtitle, full ASS or burn-in support.
- **Controls:** Left/Right seek distances (1–120 seconds each), video volume-wheel
  enablement and click-to-pause. Space and Escape retain their existing actions.
  No global desktop shortcut changes or gamepad support are implied.
- **Performance:** adjust the Home request limit (1–4, default 3), adaptive image
  quality, lazy artwork loading, background refresh and playback priority. Enable
  diagnostics and **Show cache statistics** for a local snapshot. The relay caches
  compressed, tagged artwork for up to 15 minutes, using 128 MiB of memory and up to
  500 MiB of temporary disk overflow by default. Overflow preserves 2 GiB free and
  is disabled for temporary accounts. Switching accounts, changing routes or exiting
  drops the relay cache. **Clear artwork cache** leaves downloads and watch data
  intact.

These controls affect Finarchy, not the browser or other Jellyfin clients.
They persist on this device, scoped by known server identity (address when unknown)
and account, in a hashed `settings-*.json` under Finarchy's data directory. Reads
are bounded to 64 KiB; saves validate typed allowlists and fresh expected values,
write a private 0600 file atomically, and refuse to replace corrupt/unsupported
files. Reads do not create preference files. No Jellyfin preference write is sent.

The editor requires explicit confirmation, protects drafts on navigation/close,
locks pending writes and requires a successful Refresh after uncertain results.
Server/account changes invalidate old callbacks and reset cached local settings.
Normal users may edit these device-local controls even when shared account
preferences are locked; a disabled/expired account cannot save through the profile
API. Interface themes, fonts and motion continue to follow Omarchy.

**Shared account preferences** remains the separate existing Jellyfin-backed
editor, clearly labeled with its cross-client effects and native-player limitations.
It is reachable from Home/Playback/Subtitles as well as the sidebar. Browser CSS,
web themes, Cast and browser codec workarounds are intentionally not copied. This
is a working native settings subset, not full Jellyfin web-feature parity.

## Native administrator Users

Open **Profile ▾ → Dashboard → Users**. Administrators can:

- Browse a responsive, alphabetically ordered grid of avatar cards with role,
  enabled/disabled status, a “You” label and recent activity. Search names and filter
  administrator/enabled/disabled accounts; narrow windows use one card per row.
  Missing or failed pictures fall back to initials. Names are always plain text.
- Open an account with its avatar, readable login/activity timestamps and account ID.
  Settings-style cards separate account details, password/security, permissions and
  deletion. A persistent unsaved-changes footer keeps discard available; destructive
  actions remain separate from normal editing.
- Create an account with a non-empty initial password; Jellyfin's default policy
  applies, so review the new account's permissions afterward.
- Rename accounts and edit the same validated policy controls used in My profile,
  including administrator status, enabling/disabling, playback/download access,
  library/device restrictions, parental limits, session limits, and schedules.
  Library names/UUIDs are listed as a reference; advanced allowlists use JSON arrays.
- Set another account's password or explicitly remove it. Removal may permit
  passwordless login; neither operation is a reset-email flow.
- Delete another account with a warning and exact account-name confirmation.
  Account history/preferences are lost; media files are not deleted.

Every mutation requires confirmation. The backend rechecks the active administrator
before fetching targets and immediately before writes. It validates target UUIDs,
checks fresh target identity/name, merges policy patches into fresh policies, and
rejects conflicts on edited fields. Authentication providers and login-failure
counters remain protected. Self-deletion, self-disable/demotion, and administrator
password bypass for the signed-in account are blocked; use My profile for your
own password with current-password verification. Existing account pictures are
not changed by Users operations.

Back, refresh, account selection, creation, and window close prompt before losing
drafts. The account menu remains available; navigation to My profile or Server
dashboard uses the editor's discard guard. Server switching/sign-out are disabled
while Users is open; leave with Back first. Password fields are masked and cleared before submission
or leaving. A failed/uncertain mutation requires an explicit refresh before any
further submission; no automatic write retries occur. Late replies after closing,
selecting a different account, or changing routes/accounts are ignored.

User list responses are limited to 1 MiB and 500 users (larger lists fail explicitly;
no pagination yet). Avatar thumbnails use separate read-only administrator RPCs:
four concurrent requests, 10-second timeout, no redirects, at most 1 MiB per PNG
and 2048×2048 source dimensions (Qt renders at 192×192). Jellyfin's `/UserImage`
endpoint does not support thumbnail-size parameters. Only bounded inline data enters a
128-entry / 8 MiB encoded-data memory cache; caches/late replies are invalidated on
refresh, close or account/route change.
There are no raw remote image URLs or credentials in QML avatar sources.

## Native administrator Libraries

Open **Profile ▾ → Dashboard → Libraries**. Administrators can:

- Browse library artwork tiles with centered names, content types and folder counts.
  Select a tile to see configured server folders and reported refresh status.
  The grid reflows on narrow windows. Refresh is explicit; no background polling is added.
- Create a library with a content type and 1–64 absolute server/container folders
  (one path per line), then review Jellyfin's default settings before scanning.
- Rename libraries and add/remove individual server-folder paths. Folder removal
  can make indexed content disappear from that library; it does not delete files.
- Edit 26 common options: monitoring, enabled state, embedded metadata, chapter/
  trickplay extraction, saving metadata/subtitles/lyrics/trickplay beside media,
  subtitle behavior/languages, metadata language/country, season-zero title, and
  automatic metadata refresh interval. File-writing and workload implications are
  explained in the save confirmation.
- Explicitly request a refresh for the selected library only, without forcing
  replacement of all metadata/images. This is an asynchronous request, not proof
  of completion. Reported status can be checked with Refresh.
- Remove a library from Jellyfin with exact-name confirmation. Library configuration
  and indexed entries are affected; media files are not deleted.

All mutations require confirmation and a fresh active administrator. Existing-library
changes validate the selected UUID and compare the loaded name/type/folder snapshot
against the fresh server list. Edited options additionally use expected-value conflict
checks; unedited options, provider configuration and PathInfos are preserved from the
fresh library configuration. Names and query parameters are encoded safely; paths must
be absolute server paths, not URLs, parent traversals or filesystem roots. No local
filesystem picker is used to pretend that desktop paths are server paths.

If Jellyfin temporarily omits a library ID, that entry stays visible with
**Waiting for server ID** and is read-only. Other libraries remain usable. Refresh
the list after the server resolves the ID; Finarchy neither invents an ID nor
starts a scan automatically. A successful rename returns to the reconciled list.
After an uncertain rename, explicit confirmed Refresh also returns to that list
without resubmitting the change.

Back, selection, creation, refresh, window close, and account-page navigation
guard unsaved drafts. The account menu remains available; server switching/sign-out
are disabled until leaving the editor. An uncertain
mutation requires explicit reload before another submission. Stale replies after
navigation/route/account changes are ignored. There is no global scan endpoint or
media-file deletion endpoint in this feature. Create/rename/path/remove requests send
`refreshLibrary=false`; scan is a separate deliberate action. The home view is reloaded
read-only after configuration changes.

This is not yet full web-library-editor parity: existing content type, provider
selection/order, per-media-type provider settings, network-path mappings, and server
directory browsing are not editable here. Lists are limited to 500 libraries, 64 paths
per library and 2 MiB responses. Mutations and scans are covered by isolated
synthetic mocks. Disposable-lab checks additionally verify pending-ID handling,
native folder changes/typed removal and backend stale-edit/permission refusals;
broad live-server certification remains pending. Production library configuration
and media are never development mutation fixtures.

## Native administrator Plugins

Open **Profile ▾ → Dashboard → Plugins**. Administrators can:

- List installed plugin versions, descriptions, IDs, statuses and uninstall eligibility.
  Bundled/protected plugins cannot be uninstalled. Pending restarts and the server's
  reported count of in-progress installations are shown; Refresh is explicit.
- Browse/filter the catalog from Jellyfin's existing configured repositories, view
  authors/categories/descriptions and select individual versions with repository
  name/host, declared minimum ABI, publication timestamp and plain-text changelog.
- Install a selected release or update an installed plugin to a newer selected version.
  Both require a server-code trust warning and explicit confirmation. Only HTTPS
  package/repository sources in an enabled configured repository are accepted.
- Uninstall one exact installed version with a warning and exact plugin-name confirmation.

Every read and mutation checks fresh active-administrator permission, including a
second check before returning data or writing. Install/update re-fetches server
version, installed state, catalog and configured repositories. SHA-256 revision
fingerprints detect changes to the chosen release/source/checksum/metadata or
installed versions since selection; the write pins the UUID, version and fresh
repository URL. Supplied arbitrary repository URLs are not used. These are preflight
conflict checks, not an atomic transaction or independent archive authenticity check;
Jellyfin downloads/installs the code and makes the final compatibility decision.
A declared minimum ABI being met does **not** guarantee compatibility. Unknown ABI/
version formats, pending install/deletion states, downgrades and reinstalls are blocked.

No archive or remote catalog artwork is fetched by Finarchy. Raw repository/archive
URLs (which might contain credentials), plugin configuration and server paths are not
returned to QML. Server text is plain text. Networking rejects redirects, has 30-second
request timeouts and an 8 MiB response limit. Lists cap at 500 installed versions,
1000 packages, 256 releases per package, 10000 releases total and 500 repositories;
larger inputs fail explicitly rather than silently hiding entries.

Pending writes block navigation/close. Closing, changing tabs or changing routes/accounts
invalidates late replies. An uncertain write requires an explicit refresh before another
submission; writes are never retried automatically. Success means the server accepted
the request, not proof the plugin is already active. Some changes need a Jellyfin restart:
**Finarchy never requests a server restart**, and no restart button is provided.
Plugin configuration, repository management and enable/disable controls are not yet
implemented. No media deletion or library scan is requested by these actions.

## Native administrator Scheduled tasks

Open **Profile ▾ → Dashboard → Scheduled tasks**. Administrators can:

- Browse visible, enabled tasks grouped by Jellyfin category, or filter by name
  or category. Rows show last-run time, duration and result when reported, plus
  progress for running tasks. Select a row to open its details without running
  anything. Details include the description, ID, and start/end times in UTC.
  Refresh is explicit; no polling.
- Request a run for one idle task, or request cancellation of one running task, with
  a separate confirmation. Requests are not presented as completed executions or
  immediate cancellation. Cancellation does not undo work already performed.
- Edit an idle task's daily, weekly, interval and server-startup triggers using native
  controls. Daily/weekly clock times are **Jellyfin server-local time**, not desktop
  time. Interval and maximum runtime inputs use whole seconds. Intervals must be
  60 seconds–365 days; runtime is 1 second–365 days, or 0 for no limit.
- Add/remove up to 64 triggers and confirm replacement of the schedule. Removing
  every trigger additionally requires typing the exact task name; manual runs remain
  possible. Saving may make the task eligible immediately according to Jellyfin's
  scheduler; Finarchy sends no separate run request during a schedule save.

Opening/selecting/refreshing tasks is read-only. Tasks themselves can scan media,
modify/delete task-managed data, update plugins or impose substantial server load;
read the description and confirmation before running or scheduling one. Finarchy
only exposes selected-task run/cancel and trigger-update endpoints—not a bulk run,
media-delete, system-restart or arbitrary server-command endpoint. Task/plugin code
may have its own effects. Development never runs real tasks as fixtures.

Every action checks fresh active-admin permissions before fetching and before returning
or writing. Jellyfin's own visible/enabled filter is rechecked before targeting a task;
IDs and fresh list/detail identities must match. Execution revisions detect changed
identity/state/last execution, but allow progress to advance before cancellation.
Schedule revisions detect changes to identity or raw triggers. These are preflight
conflict checks, not atomic transactions with other administrator clients. Unknown
trigger types/fields, sub-second values and out-of-range existing schedules make the
**whole schedule read-only**, preserving settings Finarchy cannot safely represent.

Task schedules have unsaved-change guards for Back/selection/refresh/close/account/Home
navigation. Run/cancel cannot discard a schedule draft. Pending writes block navigation;
uncertain results require a **successful** explicit refresh before another change.
Late reads after navigation or route/account changes are ignored. Errors/stacks from
last execution may contain secrets/paths, so only status/times and an error-present
indicator are returned. Server text is plain text. Requests reject redirects, time out
at 20 seconds and cap responses at 2 MiB / 500 tasks; unsupported identities fail safely.

## Poster menus

Every media poster has a three-dot button; right-clicking the card opens the same
menu. Actions are fetched on demand using the current account's permissions and
the item's capabilities, matching Jellyfin's menu:

- Add to collection or playlist (existing destination or create new)
- Download the original file through a native save dialog
- Copy Jellyfin Link (opens the title in Jellyfin Web; requires the recipient’s own access and reveals the server address and item ID)
- Delete media, with a separate permanent-deletion confirmation
- Edit metadata (common fields plus an advanced JSON editor for provider IDs,
  cast/crew, studios, locks, and the other editable metadata fields)
- Edit images: category cards with **🔍 Choose Image** beside **Delete Image**, even
  for categories without artwork. Choose Image opens provider results for that exact
  category, with upload and URL alternatives; there is no image-type dropdown.
  Selecting an image still requires confirmation. Deletion and multi-image ordering
  remain available; stale results from earlier categories are ignored.
- Edit subtitles (existing tracks, provider search/download, local uploads with
  language/forced/hearing-impaired flags, and deletion of external subtitle files)
- Identify using title/year or provider IDs, then explicitly apply a result
- Media Info
- Refresh metadata, with optional replacement of existing metadata/images

Administrative actions are hidden when the account/item cannot use them. Merely
opening a menu/editor never changes server content. Server mutations require an
explicit action and backend confirmation; deletion and replacement flows also
show a confirmation dialog. Unsaved metadata edits prompt before discarding.
Search availability depends on the providers configured on your Jellyfin server.

Downloads write a hidden temporary file beside the chosen destination and only
publish the complete file atomically. They continue when the app window closes;
keep the shell running until a download finishes. No original media is changed
unless you explicitly confirm an editing/deletion action.
