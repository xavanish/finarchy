# Contributing

Finarchy is a Rust backend and native QML UI running in the Omarchy shell. Use focused changes and preserve existing playback-save, draft, account, and administrator safeguards. See the [backend protocol](docs/protocol.md) and [testing guide](docs/testing.md).

## Build from source

You’ll need Git, Make, Rust/Cargo, a C compiler, `jq`, `qmake6`, and Qt Multimedia with FFmpeg (`qt6-multimedia-ffmpeg` on Arch). From a terminal:

```sh
git clone https://github.com/xavanish/finarchy.git &&
cd finarchy &&
make check &&
make install &&
make link
```

`make check` lists missing prerequisites. `make install` builds the helper and `make link` adds the checkout to Omarchy. If you manage Rust with mise, prefix `make check` and `make install` with `mise exec rust@stable --`.

Run `make test` for the isolated backend and installer suite. To check a UI change, use the relevant `tests/ui-check` scenario on a supported Omarchy desktop. Run `omarchy plugin validate .` to check the plugin structure.

## Reporting a problem

Include the Finarchy commit or version, Omarchy/Quickshell/Qt versions, Jellyfin version, expected behavior, and steps to reproduce. For playback, include the container, codecs, subtitle type, and whether you used Direct or an explicit HLS preset.

Review screenshots and redact logs before posting. Do not share server addresses, names of private media, account information, authenticated URLs, credentials, config, or playback journals.
