# Finarchy

**A native Jellyfin client for the Omarchy bar.** Browse movies and shows, pick up where you left off, and watch in a window that follows your active Omarchy theme.

**v0.7.0 · [Offline 2.0](docs/user-guide.md#offline-trips)** · [Playback compatibility](docs/media-privacy.md) · [User guide](docs/user-guide.md) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)

Finarchy keeps Jellyfin credentials out of player and library artwork URLs. **Copy Jellyfin Link** copies a web link that requires the recipient’s own Jellyfin access.

![Spotlight featuring The Last Horizon above Continue watching and My libraries](docs/screenshots/home.webp)

## What’s new in 0.7.0

Choose **Save episodes…** on a season to queue several episodes. In **Downloads**, try **Trip planner** for a time-limited selection of unfinished videos or **Watched and synced** to review local storage.

Open **Home → My viewing** for a 7-, 30- or 90-day summary of movies, episodes, active days, title runtime, genres and series. Finarchy calculates each summary locally from Jellyfin’s last-played dates and clears it when you close the panel.

Middle-click the Finarchy icon to pause or resume solo playback. Right-click for progress and seek controls. **All settings → Controls** offers private bar labels, Wayland idle inhibition and desktop media controls. MPRIS requires `python-gobject` and advertises the generic title **Finarchy**.

Phase 11 adds solo playback speeds from 0.5× to 2×, timestamp jumps, timed pause and A–B repeat in Qt and embedded mpv. Press **L** three times to mark the start, repeat the section, then clear it.

Open **Pick for tonight** on Home to narrow unwatched movies by mood, runtime, genre and actor. Turn on recent watches for a personalized explanation.

Hover over the timeline to preview a scene or open **Chapters** to jump to it. Try **Ambient video lighting** under Playback or **Autoplay muted local trailers** under Display. Both are optional.

Download progress updates skip rescanning saved titles. Profile and administrator operations check that the returned identity still matches the signed-in account. See the [review and benchmarks](docs/phase-8.md).

Administrators can open **Profile → Dashboard** to inspect playback methods, see why Jellyfin is transcoding, and review recent warnings, scan issues and pending restarts.

During solo playback on Hyprland, press **Ctrl+P** or choose **PiP** to pin the player across workspaces. Right-click the Finarchy bar icon to play/pause, mute or toggle the mini player.

Queue movies and episodes from Details. **Downloads** shows free space, average speed, estimated time left and saved subtitles. Search by title, sort by size or duration, and filter for watched videos or items needing attention.

Press **Ctrl+F** in Settings to find controls by name or search for “Greek”, “captions” or “cache”. Review changes before saving. Poster menus now start with Play or Resume.

## What’s new in 0.6.0

Open **Settings → Home** to arrange Recently Released, Rediscover and Continue a Series, or turn off personalized Spotlight picks.

## Playback, details and performance

- **Cinematic details.** Show full-width backdrops, original title logos and attributed ratings. Explore cast and crew filmographies, related titles, available editions, local trailer previews and responsive season and episode grids.
- **Intelligent playback.** Remember audio, subtitle size and delay per movie or episode. Use optional **Auto** quality, automatic intro and credits skips for a series, playback diagnostics and Qt reconnect for finite HLS streams.
- **Faster Home.** Load libraries concurrently, show Continue Watching and Next Up early, and reuse a private account-scoped artwork cache with adaptive image sizing. Tune it in **Settings → Performance**.

### Requests with Seerr

In **Home → Requests**, browse Seerr, save titles to your watchlist and track downloads. To include Seerr in a library search, select **Include Seerr** after submitting a title.

| [Browse Seerr](#connecting-seerr-optional) | [Search both services](#search-jellyfin-and-seerr-together) |
| --- | --- |
| [![Seerr discovery](docs/screenshots/seerr-stage.webp)](docs/screenshots/seerr-stage.webp) | [![Combined results](docs/screenshots/search-stage.webp)](docs/screenshots/search-stage.webp) |
| [Track transfers](#track-seerr-requests) | [Personalize discovery](#personalize-seerr) |
| [![Request progress](docs/screenshots/tracking-stage.webp)](docs/screenshots/tracking-stage.webp) | [![Release calendar](docs/screenshots/calendar-stage.webp)](docs/screenshots/calendar-stage.webp) |

**Upgrading from source?** Run `make install` in your updated checkout before restarting the shell. A locally installed helper takes precedence over the bundled version.

## Playback and library features

Pick a film from **Spotlight**, invite friends with **Watch Together**, or save it for the train. If the film isn’t in your library yet, you can request it through **Seerr**.

| Choose how to watch | Tune playback |
| --- | --- |
| [![Movie details with Save offline, Watch Together and Advanced playback](docs/screenshots/details.webp)](docs/screenshots/details.webp) | [![Embedded mpv settings over a mountain lake, with HDR, equalizer and subtitle controls](docs/screenshots/advanced.webp)](docs/screenshots/advanced.webp) |
| **Take movies and episodes offline** | **Join a SyncPlay group** |
| [![Downloads with a transfer in progress and two offline films](docs/screenshots/downloads.webp)](docs/screenshots/downloads.webp) | [![Watch Together showing two groups and participants](docs/screenshots/together.webp)](docs/screenshots/together.webp) |
| **Review Seerr notifications** | **Play with subtitles** |
| [![Seerr request notifications](docs/screenshots/alerts-stage.webp)](docs/screenshots/alerts-stage.webp) | [![Default player with subtitles and playback controls](docs/screenshots/player.png)](docs/screenshots/player.png) |

[Full changelog](CHANGELOG.md) · [Install](#install) · [Update](#update-or-remove)

## What you can do

- **Remember playback volume.** Adjust a movie or episode once and Finarchy restores its level on this device for your saved account. Mute is temporary; setting the slider to zero saves zero.

- **Make Home your own.** Reorder rows such as Continue Watching, Next Up, Favorites, and recommendations. Browse your libraries, search for a title, or open the bell to see newly added media.
- **Browse beyond the first twelve posters.** Use the arrows beside Recently added to explore an entire movie or series library. Each row loads more titles as you go.
- **Spotlight.** See original title logos and automatically framed backdrops. Finarchy compares Jellyfin artwork locally, then lets you play, open details or follow a trailer link from Home.
- **Keep watching.** Use **Resume** to pick up where you stopped, or jump between TV episodes with **Previous episode** and **Next episode**. **Next Up** appears at the credits when Jellyfin provides a marker, or near the end otherwise. You can cancel the countdown or turn autoplay off in Settings.
- **Watch your way.** Go fullscreen, switch audio tracks, turn on subtitles, or skip an intro or recap when Jellyfin marks it. Finarchy plays the original file by default. You can ask Jellyfin to convert it to a 1080p, 720p, or 480p stream when needed.
- **Advanced player (optional).** After [building the module](#install), choose **Advanced · mpv** on a movie or episode to Direct Play inside Finarchy. Open **Settings** for tracks, subtitle size and delay, diagnostics and series skips. EQ, decoding, HDR tone mapping and interpolation apply to this playback only. Use Space to pause, arrows to seek or adjust volume, M to mute, F or double-click for fullscreen and Q to stop.
- **Subtitle priority.** In Settings → Subtitles, choose your languages in order and prefer external or embedded subtitles within each language. Finarchy remembers manual choices, including Off, for that movie or episode on this device and account. If the track disappears, the normal preference applies.
- **Media requests.** Open **Home → Requests** to search Seerr, request movies or seasons and track their status. Seerr request managers can approve or decline pending requests.
- **Watch Together.** Use Jellyfin SyncPlay to share playback with others on the same server.
- **Offline mode.** Save movies and episodes to this device and sync watch progress after reconnecting.
- **Keep servers separate.** Save up to five Jellyfin connections, each with its own login. Jellyfin administrators can also manage selected user, library, plugin, and task settings.

## Offline mode

**Save offline** and **Download** limit each video to 32 GiB. Finarchy checks available space on the destination drive before transferring data and before each write of up to 256 KiB. It aims to leave 2 GiB free, with additional room for offline metadata and subtitles. If space runs low or cannot be checked, Finarchy stops, removes the partial copy and leaves existing files intact. Other applications can still use the drive during a transfer.

1. With a saved Jellyfin account that allows downloads, open a movie or episode, select subtitles and choose **Save offline**. Wait for **Ready offline** before disconnecting. Cancel or retry interrupted transfers from scratch.
2. Stay signed in. Open **Home → Downloads** even if Home cannot refresh. Choose **Play offline**, **Resume offline** or **From start**. The built-in player needs to support the original file; there is no offline transcoding. Embedded tracks are included, plus the selected external text subtitle when available.
3. Finarchy saves progress locally and tries to sync after playback, on reopening and about once a minute while idle. This requires Jellyfin’s item user-data API. Use **Sync now** to retry. If another device changed the position, compare both and confirm which one to keep.

Copies are private to the local OS user and grouped by server and account under `$XDG_DATA_HOME/finarchy` (normally `~/.local/share/finarchy`). They are not encrypted. Sync pending progress, then choose **Remove** to free space before signing out. Removing a copy leaves the server original intact.

## Watch Together

1. Open a movie or episode, choose **Watch Together**, name your group and select **Start group**. Playback starts from the beginning. Pause if you want to wait for friends.
2. On another device signed in to the same Jellyfin server, choose **Watch Together** between **Profile** and **Close** in the header, then **Join**. Participants need access to the title and SyncPlay permissions. Reverse proxies must support Jellyfin’s `/socket` WebSocket.
3. Use the built-in player to pause, play or seek for everyone. Audio tracks, volume and subtitles are personal. **Leave group** ends only your participation and saves your position.

This version uses Direct Play for a single movie or episode. Group playback disables automatic Next Up, quality changes and local reconnect. If the connection drops or the group changes titles, rejoin from Home. The optional mpv player runs separately from SyncPlay.

## Search Jellyfin and Seerr together

Submit a movie or series title in the top search bar. Main search starts with Jellyfin only. Select **Include Seerr** on the results page to also send that title and future submitted searches to Seerr. Sign in or choose **Use saved session** if prompted. Turn the option off at any time. It resets when you close Finarchy, change accounts or disconnect from Seerr.

Jellyfin posters come first and keep their usual playback controls. The grid adds titles from the first Seerr page, skipping matches with the same media type and TMDB ID among loaded library results. Select a Seerr poster to check availability or review a request. **See all on Seerr** shows every match, including titles already in your library, and lets you page through more results. This is also where you can request missing seasons of a series you already have.

**Media type** filters both sources in the combined grid. Sorting and watch status apply to Jellyfin. If one server fails, you can retry it while browsing results from the other.

## Connecting Seerr (optional)

1. With Python 3 installed, open **Home → Requests**. Enter the HTTPS address of a Seerr server you trust, for example `https://seerr.example.org`. Leave off `/login` and `/api/v1`. HTTP works only on `127.0.0.1` and `[::1]`.
2. Select **Test connection** to check the server’s public settings without credentials. Choose **Jellyfin** (your username is filled in) or **Seerr local** (your email). Posters and backdrops load directly from `image.tmdb.org` by default. Turn off **Show posters and backdrops** before signing in to use text cards instead. This preference is saved per saved Jellyfin account. Credentials go directly to the Seerr address. Finarchy never saves the password or reuses your Jellyfin token.
3. After successful sign-in, Finarchy remembers the address and method for this saved Jellyfin account. The session normally lasts until you disconnect, change accounts or restart the shell. **Remember me** optionally stores an HTTPS session in the desktop keyring using `secret-tool`. On your next visit choose **Use saved session**. If it has expired, sign in again. Temporary connections save nothing.

**Disconnect** or **Forget saved session** removes the local keyring entry and keeps the server address. If your keyring is unavailable, Finarchy reports the problem and never writes a session cookie to its preferences. When requesting TV, **All eligible seasons** submits only the season numbers shown for review. If a selected season becomes unavailable, review the series again.

**Discover** shows trending, popular and upcoming movies and series. Select a poster for details or **See all** for a paged grid. **Back** returns to the row you were browsing. **Play now** checks for a matching movie or series in your Jellyfin account using its TMDB ID. A series uses the usual resume or next episode behavior. Availability in Seerr does not guarantee access in Jellyfin.

Requests use the server's standard non-4K settings, permissions, quotas and automatic approval rules. If a submission loses its connection, check **My requests** before trying again.

### Personalize Seerr

Open **Requests** and select **+ Watchlist** or **☆ Favorite** on a movie or series, including upcoming titles. Select the same button again to remove it. Each list holds up to 200 titles. These actions change only your local lists. They do not submit requests or change Jellyfin favorites.

- **For you** asks Seerr for recommendations when you open it. It uses up to three recently saved favorites, filling any remaining slots from your watchlist. Already saved titles are excluded.
- **Calendar** combines the first two pages of upcoming movies and series premieres from each Seerr feed. It lists dates from today onward, with a star beside favorites. Dates can change and don't indicate library availability.
- **Customize** lets you hide, restore and reorder discovery rows. Choose **Save rows** to apply your layout. The first populated row supplies featured titles.

Finarchy stores media types, TMDB IDs and discovery settings on this device for the current Jellyfin account, Seerr address and Seerr user. Temporary accounts keep them for the session only.

### Track Seerr requests

Open **Requests → My requests** and select a title. Finarchy shows the percentage and estimated time remaining when Seerr reports them. The percentage covers the transfers currently in the server queue. For TV, only transfers identified with a requested season count. **Awaiting import** means the transfer finished and the title is still waiting for library confirmation. Use **Refresh** for a fresh reading.

Turn on **Alerts** to watch the 50 most recently updated personal requests. The first check is silent. Finarchy checks every 30 seconds in **My requests** and request details, or every two minutes elsewhere. Checks pause during playback and request review. Closing the window pauses checks by default.

The bell shows one unread update per request, including approvals, download starts, failures and availability. Select it to fetch current details. Opening an update never starts playback. **Mark all read** clears both Jellyfin and Seerr notifications. Seerr alerts stay in memory inside Finarchy and clear when you disable alerts, end the session or change accounts.

### Desktop notifications

With **Alerts** on, open **Alert settings** and enable **Desktop notifications**. This uses `notify-send` from `libnotify`. Desktop alerts hide titles, account names and status by default. Turn off **Hide request status** to include the status, or turn on **Only when available** to skip intermediate desktop alerts.

Click a notification to open the current request details. If several requests change together, one notification opens an available title first. The bell lists the remaining updates. Desktop delivery depends on your notification service and Do Not Disturb settings.

Enable **Check while the window is closed** separately to keep checking every two minutes with the current session. Exiting Finarchy, disconnecting, switching accounts or restarting the shell ends monitoring. These choices last for the current session and never restore a saved login automatically.

## Install

You’ll need an **Omarchy desktop** and access to a **Jellyfin server**. Finarchy has been tested on Omarchy 4.5 with Qt 6.12 and Jellyfin 12.4.

### Add Plugin (Linux x86‑64)

In Omarchy’s **Add Plugin** menu, enter `https://github.com/xavanish/finarchy.git`, or run:

```sh
omarchy plugin add https://github.com/xavanish/finarchy.git --enable
```

Finarchy includes the [Jellyfin helper](prebuilt/README.md) for Linux x86‑64. Playback uses Qt Multimedia with FFmpeg (`qt6-multimedia-ffmpeg` on Arch).

### Optional embedded mpv player

Install `mpv`, `qt6-base`, `qt6-declarative`, `pkgconf`, `gcc` and `make`. With Qt Quick’s OpenGL renderer, build the module in the installed plugin directory:

```sh
make -C "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/io.github.xavanish.finarchy" advanced
```

Rebuild after incompatible Qt or libmpv upgrades. The default player doesn’t load this module.

Finarchy uses libmpv without personal mpv configuration or scripts and reports watch progress to Jellyfin. Hardware decoding falls back to software. **Cadence** limits speed adjustments to 1% or 5% when matching the display. Interpolation needs active display sync. Qt owns display output; the embedded player tone maps HDR video instead of signaling a separate HDR window. Use regular Play for HLS, automatic reconnect and intro skipping.

### Build from source

For development or systems that can’t use the Linux x86‑64 bundle, see the [source setup instructions](CONTRIBUTING.md).

## Open Finarchy

Click the **Finarchy** icon in the Omarchy bar. Enter the same **server address** you use to open Jellyfin in your browser, then enter your Jellyfin username and password.

Use **HTTPS** whenever your server offers it. Built-in loopback HTTP (`127.0.0.1` or `[::1]`) is for Jellyfin running on the same machine. For an HTTP-only server on a private network, enter its literal IP address with `http://`. When you press **Sign in**, choose **Yes** on the unencrypted connection warning to allow HTTP for that address and continue. HTTP does not protect your password or session on the network.

| Shortcut | What it does |
| --- | --- |
| `Space` | Play or pause |
| `←` / `→` | Seek backward or forward |
| `S` | Skip the intro or recap when offered |
| `Esc` | Leave fullscreen or go back |
| `?` | Open or close the shortcut guide |

You can also open the guide with **Shortcuts** on Home, or close it with **Esc** or **Enter**.

## Update or remove

**To update:** Finish playback and downloads, save any edits, and close Finarchy. For Add Plugin installs:

```sh
omarchy plugin update io.github.xavanish.finarchy && omarchy restart shell
```

For a source install, pull the changes, run `make install`, then restart the shell.

**To remove:** If you used Add Plugin, run `omarchy plugin remove io.github.xavanish.finarchy`. For a source install, run `make unlink` from your checkout. Your saved accounts and settings stay in place.

## Good to know

Finarchy is a work in progress, and we’ll keep maintaining and improving it. Some video and subtitle formats may not work, and the administration screens cover only part of Jellyfin’s web dashboard. See the [user guide](docs/user-guide.md) for what’s supported.

Finarchy doesn’t save your password. It remembers your sign-in on this computer and sends watch progress to Jellyfin so you can resume on another device. Keep logs private. Local media URLs can grant temporary access to an image or the current stream on this computer. Jellyfin web links reveal the server address and item ID.

## Help and contributions

Feedback, bug reports, and pull requests are welcome. Tell us what works well or [open an issue](https://github.com/xavanish/finarchy/issues) for something you’d like to see improved. If you’d like to send a pull request, see the [contributing guide](CONTRIBUTING.md).

The screenshots show a fictional demo library with [photography from Unsplash](docs/screenshots/credits.md). Finarchy is an independent project and isn’t affiliated with Jellyfin.
