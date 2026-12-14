# Changelog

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
