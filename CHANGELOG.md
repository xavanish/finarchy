# Changelog

## 0.7.0-stage.2 — Settings and menus

- Search device and account preferences with Ctrl+F and jump to a control.
- Review changes before saving and find both subtitle selectors together.
- Play or resume from poster menus, with deletion separated at the end.

## 0.7.0-stage.1 — Advanced subtitles

- Preview text cues and access Jellyfin subtitle providers from Details.
- Pair a second online text track with the primary track and adjust timing separately.
- Add optional Greek encoding repair and forced-track priority.

## 0.6.0 — Smarter Home

- Prioritize unfinished titles, blend recommendations across recent watches and personalize Spotlight.
- Add independently configurable Continue a Series, Recently Released and Rediscover rows.

## 0.5.0 — Intelligent playback, cinematic details & performance

- Remember audio, text subtitle size and delay per movie or episode. Add series-specific intro and credits controls and playback diagnostics.
- Add optional startup quality selection with **Auto** and extend Qt connection recovery to finite HLS streams.
- Add full-width backdrops, original logos, attributed ratings, related titles and cast and crew filmographies from the signed-in library.
- Select video editions, preview local trailers without watch reports, and browse seasons and episodes in responsive progress grids.
- Load Home libraries concurrently and show Continue Watching and Next Up early. Add adaptive image sizing, a private account-scoped artwork cache and **Settings → Performance** controls.

## 0.4.2 — Download storage protection

- Limit each offline video and original-file download to 32 GiB. Check the destination filesystem before and during writes to keep 2 GiB available to the user.
- Stop if space cannot be verified or falls below the reserve. Discard incomplete transfers and preserve existing files.

## 0.4.1 — Media privacy

26 December 2026. Rebuild local helper overrides with `make install` before restarting the shell.

- The helper fetches Jellyfin artwork, direct streams and HLS media with header authentication. Players receive local references that expire on account changes or playback stop.
- **Copy Jellyfin Link** replaces **Copy Stream URL**. The clipboard receives a web link without a session token. The recipient needs access to the server.
- Local playback supports byte-range seeking and rejects redirects, altered image references and unrelated HLS destinations.

## 0.4.0 — Discovery & Personalization

Released 24 December 2026. Source installations must rebuild the helper with `make install`.

- Spotlight loads its logo, backdrop and fallback artwork through the backend. Jellyfin credentials stay out of Spotlight image URLs and Qt image warnings.
- Save Seerr watchlists and favorites locally, browse recommendations and upcoming releases, and customize the order and visibility of discovery rows.
- Choose **Requests → Alerts → Alert settings** for private desktop notifications, availability-only alerts and optional checks while the window is closed. Click a notification to view the request.
- Closing combined search details during paging clears the old query. A failed title lookup leaves other requests visible. Approvals recheck the title and seasons, and unread alerts follow resumed downloads.
- Resume from Home with the last subtitle you picked in Details, the default player or Advanced mpv, including Off. Choices stay on this device, separate by server, saved account and movie or episode. Offline playback uses the choice when available.
- Match the track after a library rescan rather than trusting its old number. If it’s missing, fall back to normal subtitle preferences.
- Remember the volume you set for each movie or episode across restarts, including offline playback and Advanced mpv. Setting the slider to zero saves silence. Muting temporarily leaves the saved level alone.
- Test a Seerr address before signing in, see supported login methods and start with your Jellyfin username filled in. A failed sign-in clears the password and keeps the address and username.
- Remember the last successful Seerr address and login method per saved Jellyfin account. Optionally keep the HTTPS session in your desktop keyring and reconnect with **Use saved session**.
- Load missing request titles in parallel. **All eligible seasons** now lists the exact seasons and checks them again before submitting. An empty selection cannot be submitted.
- Browse Seerr in a full-window catalog with a featured title, horizontal discovery rows, paged poster grids, ratings, release dates and color-coded request statuses. You can turn off direct TMDB artwork on the sign-in form.
- Choose **Play now** on available titles. Finarchy checks the current Jellyfin library for a matching media type and TMDB ID before starting playback.
- Select **Include Seerr** in main search to see additional movies and series beside Jellyfin results. The combined grid labels each source and keeps matching library titles first. **See all on Seerr** opens the full search, including more pages and missing-season requests. This option resets when Finarchy closes or you change accounts.
- Track Seerr transfers in **My requests**, with progress bars, estimated time remaining and a separate **Awaiting import** status. Enable **Alerts** for automatic checks and personal request updates in Finarchy’s bell.

## 0.3.0 — Cinematic Home, shared playback and offline viewing

Released 16 December 2026. **Play** and **Resume** still use Qt Multimedia. The optional embedded mpv player requires a local build; see the [installation instructions](README.md#install).

### Subtitle preferences

- Set a language order under **Settings → Subtitles** and optionally prefer external tracks within each language. Manual choices, including Off, take precedence. Preferences are local to the account and server.

### Cinematic Home — Spotlight

- Discover up to six recently added movies and shows in a wide Home banner. Spotlight takes turns across libraries, groups episodes by series, skips duplicate titles and Live TV, and respects hidden Recently added rows.
- See original Jellyfin title logos, backdrops and a short synopsis alongside the year, rating, runtime and genres when available. Titles appear as text when a logo is missing.
- Watch backdrops gently zoom and crossfade every 12 seconds. Spotlight checks up to three previews locally for faces and contrast to help keep subjects in frame. It remembers framing choices and fits the full image in compact layouts or when analysis is unavailable.
- Choose **Play**, **Resume** or **Details** directly from the banner. **Trailer ↗** opens an available trailer externally when you select it.
- Browse with the on-screen arrows or Left and Right keys. Pause the slideshow for the session, or let it pause automatically while you hover, focus the banner, scroll it out of view or switch windows. Spotlight respects reduced motion.
- Turn off **Show cinematic Spotlight on Home** in the widget settings to return to a compact Home.
- Find **Watch Together** between **Profile** and **Close** in the header. **Requests** and **Downloads** sit together at the right of Home. The round **?** button shows a **Shortcuts** tooltip and opens keyboard help.

### Advanced player

- Choose **Advanced · mpv** to watch the original stream inside Finarchy. The player opens while Jellyfin checks the session. See playback controls over the video, double-click for fullscreen and open **Settings** only when needed. **Play** and **Resume** still use the default player.
- Use automatic GPU decoding with software fallback, or switch to CPU decoding. Choose automatic or Hable HDR tone mapping for the Qt surface.
- Match playback to the current display refresh rate with adjustable speed limits (±1% or ±5%) and optional frame interpolation. Display sync does not change the monitor’s refresh rate.
- See the active decoder, video frame rate, display refresh rate, sync mode and color transfer information during playback.
- Switch audio tracks, adjust bass, mids and treble with a three-band equalizer, and change subtitle tracks, size and timing while watching.
- Resume from your Jellyfin watch position and sync progress back to Jellyfin when you stop or close Finarchy.

### Seerr media requests

- Open **Requests** on Home and sign in to a trusted Seerr server with a Jellyfin or local Seerr account. The optional Python 3 helper keeps your session in memory and clears it when you disconnect or switch accounts.
- Search for movies and series or browse trending, popular and upcoming titles. Review and submit a movie, an entire series or selected seasons.
- Track requests in **My requests**. Enable **Alerts** for in-app availability notices while Finarchy is open.
- Review pending requests and confirm approvals or declines with Seerr’s request management permission.

### Watch Together — Jellyfin SyncPlay

- Start a named group from movie or episode details. Join an existing group from **Watch Together** in the header and see who is watching.
- Share play, pause and seeking in the built-in Direct Play player. Finarchy checks the server clock, waits for playback readiness and corrects drift. Audio, volume and subtitle choices stay local.
- Leave without stopping playback for everyone else. Each device uses its own Jellyfin watch progress. This first version follows one title at a time; rejoin if the group changes titles.

### Offline mode

- Choose **Save offline** on a permitted movie or episode. **Home → Downloads** shows transfer progress, cancellation, storage used and removal for the current saved account.
- Play or resume the original file in the built-in player without a connection. Embedded tracks stay with the video; Finarchy also tries to save the selected external text subtitle.
- Watch positions and completion survive restarts and sync automatically when Jellyfin is reachable. If another device changed progress, compare both positions and choose **Keep local** or **Keep Jellyfin**.

## 0.2.9 — Full Home rows and Direct Play recovery

- Reopen an interrupted Direct Play stream once from its last confirmed position. If the reconnect fails, Finarchy saves the position and offers Resume.
- Browse entire movie and series libraries with the Recently added arrows. Wide screens fill automatically, and additional pages keep existing posters in place.
- Load more Continue watching, Next Up, Favorites and Unwatched items as you browse.
- Align Home row ordering with the settings toggles and fix fullscreen button hover and password-field spacing.

## 0.2.8.1 — Private HTTP confirmation and app controls

- Ask **Yes** or **No** before allowing an unencrypted connection to a private literal IP. Approval is saved for that server address only. HTTPS remains the default.
- Add **Restart Finarchy** and **Quit Finarchy** to the bar icon menu. Both act on Finarchy and its helper without restarting Omarchy. **Reload** refreshes Home and server branding.

## 0.2.8 — Marketplace candidate

- Require HTTPS for sign-in and saved sessions on network addresses. HTTP remains available for literal loopback IPs, and an HTTPS session cannot switch to an HTTP alias.
- Bundle the verified Linux x86‑64 helper for one-step installation through Omarchy’s **Add Plugin** flow.
- Add **Previous episode** and **Next episode** to the player. They follow Jellyfin’s order across seasons and save the current playback position before switching.
- Reorganize keyboard shortcuts into Navigation and Playback with keycaps and the active Omarchy popup palette. Open or close with `?`, or dismiss with `Esc` or `Enter`.

## 0.2.7 — Public source preview

- Personalized Home rows, one-click Resume, recommendations, favorites, and Next Up.
- Skip Intro and Skip Recap where Jellyfin provides markers; credits-aware Next Up with a five-second fallback and guarded autoplay.
- Native player with configurable seeks, audio and subtitle selection, HLS presets, and watch-progress recovery.
- Up to five saved server connections, a new-media inbox, and permission-gated server administration.
- Locked source builds, a verified prebuilt installation option, and an enable check that can confirm success after a missing Omarchy reply.

The source is available as an experimental preview. Public prebuilt releases are not yet available.
