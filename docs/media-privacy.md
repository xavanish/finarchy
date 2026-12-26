# Media privacy and playback compatibility in Finarchy 0.4.1

Use the matching 0.4.1 helper. In a source checkout run `make install`
before enabling the plugin. A local `bin/finarchy` overrides the bundle.

The helper listens on a random IPv4 loopback port. It authenticates to
Jellyfin in request headers, refuses redirects, signs individual artwork
paths and maps playback URLs to the active session. Anyone on this computer
who obtains a valid URL can access that specific resource until it expires.
Keep logs private and configure proxies to bypass `127.0.0.1`.

## Acceptance checks

- Check posters, inherited series artwork, notifications and image management.
  Change accounts and confirm that previous artwork references expire.
- Copy a Jellyfin link and open it in a signed-out browser. The browser
  should require sign-in. The link still discloses the server and item ID.
- Test direct playback, seeking and resume in Qt and optional mpv. Check
  a quality change, audio selection and stopping. Confirm progress sync.
- Check the server’s H.264/AAC MPEG-TS transcode. Encrypted playlists,
  external renditions and media redirects are unsupported. If a custom
  server requires these, use Direct Play where possible.
- Run `make test` with temporary profiles and the isolated scenarios in
  [Testing](testing.md). No live account or media changes are needed.
