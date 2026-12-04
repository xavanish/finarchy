# Finarchy

**Your Jellyfin library, right from the Omarchy bar.** Browse movies and shows, pick up where you left off, and watch in a window that follows your Omarchy theme.

**v0.2.7 · Experimental preview** · [User guide](docs/user-guide.md) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)

![Finarchy Home with Continue watching, libraries, and Next Up in a fictional demo library](docs/screenshots/home.png)

| Movie details | Player |
| --- | --- |
| [![Finarchy movie details with artwork and playback options](docs/screenshots/details.png)](docs/screenshots/details.png) | [![Finarchy playing a demo clip with subtitles and playback controls](docs/screenshots/player.png)](docs/screenshots/player.png) |

## What you can do

- **Make Home your own.** Reorder rows such as Continue Watching, Next Up, Favorites, and recommendations. Browse your libraries, search for a title, or open the bell to see newly added media.
- **Keep watching.** Use **Resume** to pick up where you stopped. For TV shows, **Next Up** appears at the credits when Jellyfin provides a marker, or near the end otherwise. You can cancel the countdown or turn autoplay off in Settings.
- **Watch your way.** Go fullscreen, switch audio tracks, turn on subtitles, or skip an intro or recap when Jellyfin marks it. Finarchy plays the original file by default. You can ask Jellyfin to convert it to a 1080p, 720p, or 480p stream when needed.
- **Keep servers separate.** Save up to five Jellyfin connections, each with its own login. Jellyfin administrators can also manage selected user, library, plugin, and task settings.

## Install

You’ll need an **Omarchy desktop** and access to a **Jellyfin server**. Finarchy has been tested on Omarchy 4.5 with Qt 6.12 and Jellyfin 12.4.

**This preview needs manual setup.** Omarchy’s **Add Plugin** command downloads the plugin files, but Finarchy also needs a small helper program to connect to Jellyfin. There’s no public ready-to-run download yet, so the steps below build that helper.

You’ll need Git, Make, Rust/Cargo, a C compiler, `jq`, `qmake6`, and Qt Multimedia with FFmpeg (`qt6-multimedia-ffmpeg` on Arch). In a terminal, run:

```sh
git clone https://github.com/xavanish/finarchy.git &&
cd finarchy &&
make check &&
make install &&
make link
```

`make check` tells you if anything is missing. `make install` builds the helper, and `make link` adds Finarchy to Omarchy. None of these commands installs system packages. If you manage Rust with mise, run the `make check` and `make install` commands with `mise exec rust@stable --` in front.

## Open Finarchy

Click the **Finarchy** icon in the Omarchy bar. Enter the same **server address** you use to open Jellyfin in your browser, then enter your Jellyfin username and password.

| Shortcut | What it does |
| --- | --- |
| `Space` | Play or pause |
| `←` / `→` | Seek backward or forward |
| `S` | Skip the intro or recap when offered |
| `Esc` | Leave fullscreen or go back |
| `?` | Show the shortcut guide |

You can also open the guide with **Shortcuts** on Home.

## Update or remove

**To update:** Finish playback and downloads, save any edits, and close Finarchy. In the folder you installed it from, run `git pull --ff-only`, then `make install`. If both succeed, run `omarchy restart shell` to load the update.

**To remove:** Run `make unlink` from the same folder. It disables the plugin and leaves your saved accounts and settings in place.

## Good to know

Finarchy is still experimental. Some video and subtitle formats may not work, and the administration screens cover only part of Jellyfin’s web dashboard. See the [user guide](docs/user-guide.md) for what’s supported.

Finarchy doesn’t save your password. It remembers your sign-in on this computer and sends watch progress to Jellyfin so you can resume on another device. Don’t share copied stream links or unedited logs; they can contain information that gives someone access to your session.

## Help

- [User guide](docs/user-guide.md)
- [Report a problem](https://github.com/xavanish/finarchy/issues)
- [Development and testing](CONTRIBUTING.md)

The screenshots show a fictional demo library. Finarchy is an independent project and isn’t affiliated with Jellyfin.
