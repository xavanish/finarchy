# Finarchy

**A native Jellyfin client for the Omarchy shell.** Browse your library, resume watching, and play media in the same theme-aware window.

**v0.2.7 · Experimental preview** · [User guide](docs/user-guide.md) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)

![Finarchy Home with Continue watching, libraries, and Next Up in a fictional demo library](docs/screenshots/home.png)

[Movie details](docs/screenshots/details.png) · [Player with captions](docs/screenshots/player.png)

## What it does

- **Browse and resume:** Reorder your Home rows, resume from your last position, or find the next episode. Search movie and TV-show titles and browse paged libraries.
- **Watch in the same window:** Native fullscreen, audio and subtitle selection, and direct playback by default. Choose an HLS quality preset when you want Jellyfin to transcode.
- **Skip ahead:** Skip intros or recaps when Jellyfin provides markers. Next Up uses the credits marker when available, and autoplay waits for the episode to finish and progress to save.
- **Manage connections:** Save up to five Jellyfin servers with separate logins. Permission-gated tools cover selected user, library, plugin, and scheduled-task operations.

## Install

**Manual setup is required.** Omarchy’s generic plugin installer can clone the source but does not build Finarchy’s Rust backend. Use the source steps below. A prebuilt backend installer exists, but public release binaries are not available yet.

### Requirements

- Omarchy with its plugin-capable shell, Quickshell/Qt Quick, and Qt Multimedia with its FFmpeg backend. On Arch, the media backend package is `qt6-multimedia-ffmpeg`.
- Git, Make, stable Rust/Cargo, a C compiler/linker, `jq`, and `qmake6` for the setup checks.
- A Jellyfin server and account. Secret Service support (`secret-tool`, provided by `libsecret` on Arch) is recommended for token storage.

The desktop install, sign-in, and direct playback were tested on **Omarchy 4.5**, Quickshell 0.3.2, Qt 6.12, and Jellyfin 12.4. This is an observed configuration, not a minimum-version guarantee.

### Install from source

```sh
git clone https://github.com/xavanish/finarchy.git
cd finarchy
make check
make install
make link
```

Click the **Finarchy** icon in the Omarchy bar to open the sign-in form. You can also use `omarchy-shell shell summon io.github.xavanish.finarchy '{}'`. If the summon command times out, check whether the window has already opened before retrying.

If you manage Rust through mise, run the build commands with `mise exec rust@stable --`, for example `mise exec rust@stable -- make install`. The installer does not install system packages or restart the shell. If linking reports uncertain state, check Omarchy’s plugin inventory before attempting another enable.

### Update or remove

To update, close Finarchy after playback, downloads, pending saves and drafts are settled. From the existing checkout, fetch and check out the source you want, then run `make install` again. Restart the Omarchy shell to load matching UI and backend code. The same procedure with the previous matching source is the rollback path.

To uninstall, run `make unlink` from the linked checkout. It disables Finarchy, removes its plugin link, and leaves saved accounts, settings, and playback recovery intact.

## Limitations

Finarchy is experimental. Codec and subtitle support depend on Qt Multimedia; external image subtitles and full ASS styling are unavailable. Transcoding is opt-in. The native administration tools cover selected operations and should be tested on a disposable Jellyfin instance before use on an important library.

Passwords are not saved. Session tokens use Secret Service when available and a private-file fallback otherwise. Watch progress is reported to Jellyfin by default. Do not share copied stream URLs or unredacted logs: they may contain a session token.

## Documentation

- [User guide](docs/user-guide.md)
- [Contributing and reporting problems](CONTRIBUTING.md)
- [Testing and validation scope](docs/testing.md)
- [Backend protocol](docs/protocol.md)

Screenshots depict fictional titles, generated artwork, and a local demo clip. Finarchy is independent of the Jellyfin project.
