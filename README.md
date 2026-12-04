# Finarchy

**Watch your Jellyfin movies and shows on Omarchy.** Finarchy opens from the bar, follows your Omarchy theme, and plays videos in its own window.

**v0.2.7 · Experimental preview** · [User guide](docs/user-guide.md) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)

![Finarchy Home with Continue watching, libraries, and Next Up in a fictional demo library](docs/screenshots/home.png)

[Movie details](docs/screenshots/details.png) · [Player with captions](docs/screenshots/player.png)

## What you can do

- **Find something to watch.** Browse your libraries, search for movies and shows, and arrange the rows on Home.
- **Pick up where you left off.** Use **Resume** or see the next episode in **Next Up**. You can turn autoplay off in Settings.
- **Make playback yours.** Watch fullscreen, choose audio and subtitles, and skip intros or recaps when your server provides markers. Direct playback is the default; choose a lower quality if your connection needs it.
- **Switch servers.** Save up to five Jellyfin servers, each with its own login. If you’re an administrator, you can also manage users, libraries, plugins, and scheduled tasks.

## Install

Finarchy needs an Omarchy desktop and a Jellyfin account. **For now, you’ll need to build it yourself.** Omarchy’s **Add Plugin** command does not do that step, and there is no public ready-to-run download yet.

The setup uses Git, Make, Rust/Cargo, a C compiler, `jq`, `qmake6`, and Qt Multimedia with FFmpeg (`qt6-multimedia-ffmpeg` on Arch). Finarchy was tested on Omarchy 4.5 with Jellyfin 12.4.

Open a terminal and run these commands in order. If one fails, stop and check its message before continuing.

```sh
git clone https://github.com/xavanish/finarchy.git
cd finarchy
make check
make install
make link
```

Once setup finishes, click the **Finarchy** icon in the Omarchy bar. Enter your **Jellyfin server address**, username, and password. Use the same address you use to open Jellyfin in your browser.

If you use mise to manage Rust, put `mise exec rust@stable --` before `make check` and `make install`.

## Update or remove

**To update:** Finish playback and downloads, save any edits, and close Finarchy. In the folder you installed it from, run `git pull --ff-only`, then `make install`. If both succeed, run `omarchy restart shell` to load the update.

**To remove:** Run `make unlink` from the same folder. It disables the plugin and leaves your saved accounts and settings in place.

## Good to know

Finarchy is still experimental. Some video and subtitle formats may not work, and the administration screens cover only part of what you can do in Jellyfin’s web dashboard.

Finarchy doesn’t save your password. It remembers your sign-in on this computer and sends watch progress to Jellyfin so you can resume on another device. Don’t share copied stream links or unedited logs; they can contain information that gives someone access to your session.

## Help

- [User guide](docs/user-guide.md)
- [Report a problem](https://github.com/xavanish/finarchy/issues)
- [Development and testing](CONTRIBUTING.md)

The screenshots show a fictional demo library. Finarchy is an independent project and isn’t affiliated with Jellyfin.
