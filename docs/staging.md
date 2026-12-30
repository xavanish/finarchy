# Settings and advanced subtitles · `0.7.0-stage.2`

In Settings, press **Ctrl+F**, type a few words, use ↑/↓ and Enter to jump
to a result. Escape clears the search. Try “Greek priority”, “cache” and
“second subtitle”. Selecting a result never saves a draft. Cancel a section
switch to keep your edits. Review the changes with **Save preferences**.
Device settings apply to the current server and account on this computer.
Shared preferences can affect other Jellyfin clients.

The staging branch includes the Linux x86‑64 helper. A local `make install`
override takes precedence. Rebuild optional mpv with `make advanced`.

In Details, choose **Preview subtitles** and a text track to read up to three
cues without changing the saved selection. **Find and manage subtitles** opens
Jellyfin's editor for the original edition when you have permission. Select a
language, search configured providers, then confirm a download to the server.

Under **Settings → Subtitles**, **Prefer forced subtitles** works with language
priority. The first matching language wins, then forced preference and source
preference. Manual choices including Off take precedence. **Repair Greek subtitle
encoding** tries Windows-1253 for Greek-tagged text delivered as legacy bytes
or wrapped in Latin-1. It cannot recover text already replaced with question
marks. It leaves server files and native decoder tracks alone.

Choose a primary track, then open **Playback settings** (Qt) or **Settings**
(mpv) for a second online text track. It appears opposite the primary captions.
Adjust either delay by 100 ms up to ±5 seconds. The primary also has one-second
steps. Native Qt captions use decoder timing. Second-track choices last only
for this playback session; offline playback retains its single saved track.
