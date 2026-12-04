# Contributing

Finarchy is a Rust backend and native QML UI running in the Omarchy shell. Use focused changes and preserve existing playback-save, draft, account, and administrator safeguards. See the [backend protocol](docs/protocol.md) and [testing guide](docs/testing.md).

Run `make test` for the isolated backend and installer suite. To check a UI change, use the relevant `tests/ui-check` scenario on a supported Omarchy desktop. Run `omarchy plugin validate .` to check the plugin structure.

## Reporting a problem

Include the Finarchy commit or version, Omarchy/Quickshell/Qt versions, Jellyfin version, expected behavior, and steps to reproduce. For playback, include the container, codecs, subtitle type, and whether you used Direct or an explicit HLS preset.

Review screenshots and redact logs before posting. Do not share server addresses, names of private media, account information, authenticated URLs, credentials, config, or playback journals.
