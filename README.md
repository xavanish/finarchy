# Finarchy

**A native Jellyfin client for the Omarchy bar.** Browse movies and shows, pick up where you left off, and watch in a window that follows your active Omarchy theme.

**v0.2.9 · Work in progress** · [User guide](docs/user-guide.md) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)

![Finarchy Home with Continue watching, libraries, and Next Up in a fictional demo library](docs/screenshots/home.png)

| Movie details | Player |
| --- | --- |
| [![Finarchy movie details with artwork and playback options](docs/screenshots/details.png)](docs/screenshots/details.png) | [![Finarchy playing a demo clip with subtitles and playback controls](docs/screenshots/player.png)](docs/screenshots/player.png) |

## What you can do

- **Make Home your own.** Reorder rows such as Continue Watching, Next Up, Favorites, and recommendations. Browse your libraries, search for a title, or open the bell to see newly added media.
- **Browse beyond the first twelve posters.** Use the arrows beside Recently added to explore an entire movie or series library. Each row loads more titles as you go.
- **Spotlight.** See original title logos and automatically framed backdrops. Finarchy compares Jellyfin artwork locally, then lets you play, open details or follow a trailer link from Home.
- **Keep watching.** Use **Resume** to pick up where you stopped, or jump between TV episodes with **Previous episode** and **Next episode**. **Next Up** appears at the credits when Jellyfin provides a marker, or near the end otherwise. You can cancel the countdown or turn autoplay off in Settings.
- **Watch your way.** Go fullscreen, switch audio tracks, turn on subtitles, or skip an intro or recap when Jellyfin marks it. Finarchy plays the original file by default. You can ask Jellyfin to convert it to a 1080p, 720p, or 480p stream when needed.
- **Advanced player (staging).** With `mpv` (tested on 0.42) and `python` installed on Arch, choose **Advanced · mpv ↗** on a movie or episode. This uses Direct Play regardless of the quality selector. The video opens separately; Finarchy remains your remote for tracks, three-band EQ, subtitle scale and delay, decoding, HDR signaling and interpolation. Settings apply to this playback only. In mpv use Space, arrows, M, F and Q to pause, seek or adjust volume, mute, toggle fullscreen and stop.
- **Subtitle priority.** In Settings → Subtitles, choose your languages in order and prefer external or embedded subtitles within each language. Manual choices and Off still work.
- **Keep servers separate.** Save up to five Jellyfin connections, each with its own login. Jellyfin administrators can also manage selected user, library, plugin, and task settings.

## Install

You’ll need an **Omarchy desktop** and access to a **Jellyfin server**. Finarchy has been tested on Omarchy 4.5 with Qt 6.12 and Jellyfin 12.4.

### Add Plugin (Linux x86‑64)

In Omarchy’s **Add Plugin** menu, enter `https://github.com/xavanish/finarchy.git`, or run:

```sh
omarchy plugin add https://github.com/xavanish/finarchy.git --enable
```

The [Jellyfin helper](prebuilt/README.md) is bundled, so no Rust build or separate download is needed. Playback uses Qt Multimedia with FFmpeg (`qt6-multimedia-ffmpeg` on Arch).

The optional advanced player uses a private pipe, not your personal mpv configuration. Finarchy still reports watch progress. Hardware decoding falls back to software. Display resampling adapts to the current refresh rate without changing desktop modes. **Cadence** lets mpv adjust playback speed by up to 1% (default) or 5% to match the display, for example 24 fps at 50 Hz. Interpolation needs active display sync. HDR depends on the source, GPU, compositor and monitor. A colorspace hint is not confirmation of HDR output. Use regular Play for HLS, automatic reconnect, intro skipping and the integrated fullscreen HUD.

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

**To update:** Finish playback and downloads, save any edits, and close Finarchy. If you used Add Plugin, run `omarchy plugin update io.github.xavanish.finarchy`, then `omarchy restart shell`. For a source install, pull the changes, run `make install`, then restart the shell.

**To remove:** If you used Add Plugin, run `omarchy plugin remove io.github.xavanish.finarchy`. For a source install, run `make unlink` from your checkout. Your saved accounts and settings stay in place.

## Good to know

Finarchy is a work in progress, and we’ll keep maintaining and improving it. Some video and subtitle formats may not work, and the administration screens cover only part of Jellyfin’s web dashboard. See the [user guide](docs/user-guide.md) for what’s supported.

Finarchy doesn’t save your password. It remembers your sign-in on this computer and sends watch progress to Jellyfin so you can resume on another device. Don’t share copied stream links or unedited logs; they can contain information that gives someone access to your session.

## Help and contributions

Feedback, bug reports, and pull requests are welcome. Tell us what works well or [open an issue](https://github.com/xavanish/finarchy/issues) for something you’d like to see improved. If you’d like to send a pull request, see the [contributing guide](CONTRIBUTING.md).

The screenshots show a fictional demo library. Finarchy is an independent project and isn’t affiliated with Jellyfin.
