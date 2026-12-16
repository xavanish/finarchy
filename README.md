# Finarchy

**A native Jellyfin client for the Omarchy bar.** Browse movies and shows, pick up where you left off, and watch in a window that follows your active Omarchy theme.

**v0.3.0 · Work in progress** · [User guide](docs/user-guide.md) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)

![Spotlight featuring The Last Horizon above Continue watching and My libraries](docs/screenshots/home.webp)

## What’s new in 0.3.0

Pick a film from **Spotlight**, invite friends with **Watch Together**, or save it for the train. If the film isn’t in your library yet, you can request it through **Seerr**.

| Choose how to watch | Tune playback |
| --- | --- |
| [![Movie details with Save offline, Watch Together and Advanced playback](docs/screenshots/details.webp)](docs/screenshots/details.webp) | [![Embedded mpv settings over a mountain lake, with HDR, equalizer and subtitle controls](docs/screenshots/advanced.webp)](docs/screenshots/advanced.webp) |
| **Take movies and episodes offline** | **Join a SyncPlay group** |
| [![Downloads with a transfer in progress and two offline films](docs/screenshots/downloads.webp)](docs/screenshots/downloads.webp) | [![Watch Together showing two groups and participants](docs/screenshots/together.webp)](docs/screenshots/together.webp) |
| **Browse Seerr requests** | **Play with subtitles** |
| [![Seerr trending titles, availability and request controls](docs/screenshots/requests.webp)](docs/screenshots/requests.webp) | [![Default player with subtitles and playback controls](docs/screenshots/player.png)](docs/screenshots/player.png) |

[Full 0.3.0 changelog](CHANGELOG.md) · [Install](#install) · [Update](#update-or-remove)

## What you can do

- **Make Home your own.** Reorder rows such as Continue Watching, Next Up, Favorites, and recommendations. Browse your libraries, search for a title, or open the bell to see newly added media.
- **Browse beyond the first twelve posters.** Use the arrows beside Recently added to explore an entire movie or series library. Each row loads more titles as you go.
- **Spotlight.** See original title logos and automatically framed backdrops. Finarchy compares Jellyfin artwork locally, then lets you play, open details or follow a trailer link from Home.
- **Keep watching.** Use **Resume** to pick up where you stopped, or jump between TV episodes with **Previous episode** and **Next episode**. **Next Up** appears at the credits when Jellyfin provides a marker, or near the end otherwise. You can cancel the countdown or turn autoplay off in Settings.
- **Watch your way.** Go fullscreen, switch audio tracks, turn on subtitles, or skip an intro or recap when Jellyfin marks it. Finarchy plays the original file by default. You can ask Jellyfin to convert it to a 1080p, 720p, or 480p stream when needed.
- **Advanced player (optional).** After [building the module](#install), choose **Advanced · mpv** on a movie or episode to Direct Play inside Finarchy. Open **Settings** over the video for tracks, three-band EQ, subtitle scale and delay, decoding, HDR tone mapping and interpolation. Settings apply to this playback only. Use Space to pause, arrows to seek or adjust volume, M to mute, F or double-click for fullscreen and Q to stop.
- **Subtitle priority.** In Settings → Subtitles, choose your languages in order and prefer external or embedded subtitles within each language. Manual choices and Off still work.
- **Media requests.** Open **Home → Requests** to search Seerr, request movies or seasons and track their status. Seerr request managers can approve or decline pending requests.
- **Watch Together.** Use Jellyfin SyncPlay to share playback with others on the same server.
- **Offline mode.** Save movies and episodes to this device and sync watch progress after reconnecting.
- **Keep servers separate.** Save up to five Jellyfin connections, each with its own login. Jellyfin administrators can also manage selected user, library, plugin, and task settings.

## Offline mode

1. With a saved Jellyfin account that allows downloads, open a movie or episode, select subtitles and choose **Save offline**. Wait for **Ready offline** before disconnecting. Cancel or retry interrupted transfers from scratch.
2. Stay signed in. Open **Home → Downloads** even if Home cannot refresh. Choose **Play offline**, **Resume offline** or **From start**. The built-in player needs to support the original file; there is no offline transcoding. Embedded tracks are included, plus the selected external text subtitle when available.
3. Finarchy saves progress locally and tries to sync after playback, on reopening and about once a minute while idle. This requires Jellyfin’s item user-data API. Use **Sync now** to retry. If another device changed the position, compare both and confirm which one to keep.

Copies are private to the local OS user and grouped by server and account under `$XDG_DATA_HOME/finarchy` (normally `~/.local/share/finarchy`). They are not encrypted. Sync pending progress, then choose **Remove** to free space before signing out. Removing a copy leaves the server original intact.

## Watch Together

1. Open a movie or episode, choose **Watch Together**, name your group and select **Start group**. Playback starts from the beginning. Pause if you want to wait for friends.
2. On another device signed in to the same Jellyfin server, choose **Watch Together** between **Profile** and **Close** in the header, then **Join**. Participants need access to the title and SyncPlay permissions. Reverse proxies must support Jellyfin’s `/socket` WebSocket.
3. Use the built-in player to pause, play or seek for everyone. Audio tracks, volume and subtitles are personal. **Leave group** ends only your participation and saves your position.

This version uses Direct Play for a single movie or episode. Group playback disables automatic Next Up, quality changes and local reconnect. If the connection drops or the group changes titles, rejoin from Home. The optional mpv player runs separately from SyncPlay.

## Connecting Seerr (optional)

With Python 3 installed, enter the base URL of your configured Seerr server, for example `https://seerr.example.org` (not `/api/v1`). HTTP is supported only on `127.0.0.1` and `[::1]`. Choose Jellyfin username or local Seerr email and sign in. These credentials go directly to the Seerr address you enter; Finarchy doesn't reuse your saved Jellyfin token or require an administrator API key. **Disconnect** drops the local session. Switching Finarchy accounts or restarting the shell also clears it.

Requests use the server's standard non-4K settings, permissions, quotas and automatic approval rules. Enable **Alerts** to check your 50 most recently updated requests every two minutes while the Finarchy window is open and playback is idle. The first check establishes a baseline. New availability appears in Finarchy, not as a system notification. Use **Refresh** for current status. If a submission loses its connection, check **My requests** before trying again.

## Install

You’ll need an **Omarchy desktop** and access to a **Jellyfin server**. Finarchy has been tested on Omarchy 4.5 with Qt 6.12 and Jellyfin 12.4.

### Add Plugin (Linux x86‑64)

In Omarchy’s **Add Plugin** menu, enter `https://github.com/xavanish/finarchy.git`, or run:

```sh
omarchy plugin add https://github.com/xavanish/finarchy.git --enable
```

The [Jellyfin helper](prebuilt/README.md) is bundled for Linux x86‑64, including SyncPlay and Offline Mode. Playback uses Qt Multimedia with FFmpeg (`qt6-multimedia-ffmpeg` on Arch).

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

Finarchy doesn’t save your password. It remembers your sign-in on this computer and sends watch progress to Jellyfin so you can resume on another device. Don’t share copied stream links or unedited logs; they can contain information that gives someone access to your session.

## Help and contributions

Feedback, bug reports, and pull requests are welcome. Tell us what works well or [open an issue](https://github.com/xavanish/finarchy/issues) for something you’d like to see improved. If you’d like to send a pull request, see the [contributing guide](CONTRIBUTING.md).

The screenshots show a fictional demo library with [photography from Unsplash](docs/screenshots/credits.md). Finarchy is an independent project and isn’t affiliated with Jellyfin.
