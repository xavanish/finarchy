# Backend protocol

One JSON object per line, both ways.

```jsonc
{"jsonrpc":"2.0","id":"1","method":"status","params":{}}
{"jsonrpc":"2.0","id":"1","result":{"configured":true,"server":"http://example.invalid:8096"}}
{"jsonrpc":"2.0","method":"playback.changed","params":{"playing":false}}
```

Methods: `status`, `login`, `logout`, `continue`, `home`, `library`, `details`,
`play`, `subtitle`, `rememberSubtitle`, `rememberVolume`, `stop`, `userData`, `itemAction`, `account`, `dashboard`, `users`, `libraries`, `plugins`, `tasks`, `profile`, `connections`, `search`, `seerrMatch`, `inbox`, `server`, `branding`, `nextup`, `playback`, `episodeNeighbors`, `offline`.

- `status` includes `seerrScope`, an opaque local preference namespace for a saved
  account. The separate `scripts/seerr.py` process owns its own authenticated
  session. The Jellyfin token is never used for Seerr.
- `rememberSubtitle`: `itemId`, `index` (−1 means Off), and the active
  `playSessionId` or the matching Details `track`. `rememberVolume` requires
  `playSessionId` and integer `volume` (0–100). Both store per-item local choices.
- `seerrMatch`: `kind` (`movie` or `tv`), TMDB `mid`, `title` and optional
  `jellyfinId` hint. Read-only match against the signed-in library. The caller
  separately initiates playback after the match succeeds.

- `offline`: `action:"list"` returns `items` and `transfers` for the current
  saved account, plus `freeBytes`. `action:"transfers"` returns only
  `transfers` and `freeBytes`, without enumerating saved titles. The UI
  discards progress replies from a previous account or superseded list.
  Other actions require `itemId`. `download` accepts an optional
  `subtitleIndex` and display `title`; `cancel` requests cancellation.
  The season selector uses `offlineSeason` and optional `offlineNumber`
  from child entries. It sends `expectedServer`, `expectedUser` and
  `expectedSeason` with each `download`, omitting `subtitleIndex` to
  resolve the track per episode. The worker rechecks membership against
  the fresh item and rejects missing or virtual episodes before transfer.
  `play` accepts `fromStart` and returns a local file session with `offline:true`.
  Its `playback`, `subtitle` and `stop` calls use local data. `sync` compares
  pending progress to Jellyfin before updating. `keepLocal` and `keepServer`
  resolve conflicts; both and `remove` require `confirmed:true`.
  Download and sync jobs return `started:true` and emit `offline.changed`
  with `server`, `user`, `itemId`, `action`, `message` and `error` on completion.

- `shutdown`: exits the helper through its normal cleanup path. It refuses to
  exit with an active player session or download. The frontend waits for the
  process to exit before starting a replacement.

- `connections`: `get`, confirmed `add`/`edit`/`remove`, and cancellable asynchronous
  `select` → `commit`/`cancel`; connection IDs are opaque, never credentials.
  Edit takes `id`, `name`, `url`, `expectedName`, `expectedUrl`; a changed address
  clears that entry's old login instead of forwarding it to the new destination.
- `search`: `query` plus optional zero-based `start`, `sort`, `descending`, `filter`,
  `type` (all/movies/shows only); 60 Movie/Series results, a 200-character query limit and fresh
  account validation. `nextStart` advances past the raw page before deduplication.
  A validated `tmdbId` is included where available for combined search.
- `inbox`: `get`, `refresh`, `read` (`id`) or `readAll`. These only change local
  private notification state, never Jellyfin user data or preferences.
- `home`: returns libraries, Continue watching and a bounded `nextUp` episode list
  from the current user's `/Shows/NextUp` endpoint. The request disables resumable
  and rewatching entries; invalid, played, partially played and duplicate-series
  results are omitted. Next Up endpoint failure is reported separately in
  `nextUpError`, preserving the rest of Home. `newEpisode` marks recent
  premieres or additions in that list. Continue watching sorts each page by
  unfinished status and last play time without exposing the timestamp.
- `recommendations`: uses the signed-in account and local row preferences.
  Returns `favorites`, `unwatched`, `released`, `rediscover`, `recommended`
  and `because` previews plus `becauseTitle`, optional `recommendationNote`
  and per-row `errors`. Disabled categories skip their queries. The Home
  editor accepts a complete eleven-row order and preserves older eight-row
  layouts. See [Personalized Home](user-guide.md#personalized-home) for date windows and visibility.

- `branding`: read-only signed-in server name and optional bounded inline PNG logo.
  It uses only public endpoints without forwarding the saved authentication token;
  no custom CSS, external logo URL or private branding payload is returned.
  `logoUnavailable:true` distinguishes transient failure from confirmed absence;
  `logo` may contain the private identity/route/account-scoped last-good PNG copy.
  An empty logo without that flag means supported artwork was removed/absent.
  The optional cache contains bounded PNG bytes/name/identity, never request URLs,
  CSS or credentials; malformed JSON, future-version, symlink and oversized cache
  destinations are not overwritten.

- Legacy compatibility only (not exposed in the current UI): `server` takes
  `action` (`get`, `save`, `switch`, `commit`, `cancel`). Save takes
  `local` and `remote` addresses. Switch takes `kind` (`local` or `remote`) and a
  unique `operation` string; it asynchronously validates without changing config.
  Commit/cancel take that same operation ID. Only a still-current, validated
  operation can commit. Returns credential-free settings, a prepared result, or
  updated status, preserving the authenticated account.

- `dashboard`: no parameters loads the bounded administrator overview.
  `{action:"scanStatus"}` reads the unique enabled scheduled task whose stable key is
  `RefreshLibrary`; it returns only `available`, allowlisted `state`, finite
  0–100 `progress` (or null), and a small sanitized `lastResult`. Missing/ambiguous
  task identity is unavailable, never guessed. The read rechecks active-admin
  permission and never starts a task. `{action:"scanAll",confirmed:true}` is the
  explicit client-intent flag sent by the single-click Dashboard action (not a
  confirmation dialog); the backend rechecks fresh administrator permission
  immediately before one `POST /Library/Refresh`. Missing intent and unknown actions
  are rejected. Success means the scan request was accepted, not completed; no retry
  is issued automatically. Overview reads return allowlisted `server`, `sessions`,
  `sessionTotal`, `playback`, `activity`, and `activityTotal` fields.
  `server.pendingRestart` is nullable. `playback` counts all sessions before
  the 100-card cap. `outputBitrate` sums reported bits per second across
  `ratedTranscodes` active sessions. Each card includes `method` and nullable
  `transcode` with bounded dimensions, bitrate, track copy flags and grouped
  reasons. Only an explicit Transcode play method enables these details.
- `libraries`: administrator-only `action` (`list`, `get`, `create`, `name.save`,
  `options.save`, `path.add`, `path.remove`, `scan`, `remove`). Reads run on bounded
  workers; writes remain ordered on the command loop. Mutations require `confirmed`.
  Existing-library operations take a `libraryId` UUID and the loaded `expected`
  name/type/paths snapshot. Create takes `name`, `collectionType`, `paths`; rename
  takes `name`; path operations take `path`. Options saves take `changes` and
  `expectedOptions`; removal additionally requires `confirmName`. Scan uses only
  the selected library's `/Items/{id}/Refresh`, without force-replacement flags.
- `tasks`: active-administrator `action` (`list`, `get`, `run`, `cancel`, `schedule.save`).
  List/get run on bounded read workers; writes are ordered and require `confirmed`.
  Get/mutations take `taskId`; run/cancel require `executionRevision`; schedule saves
  require `scheduleRevision` and an explicit `triggers` array. Clearing all existing
  triggers also requires `clearSchedules:true` and `confirmName`. No run-all/delete/
  server-restart action. Status means accepted/requested, never assumed complete.
- `plugins`: active-administrator `action` (`list`, `catalog`, `install`, `update`,
  `uninstall`). Reads use bounded workers; writes are ordered and require `confirmed`.
  Install/update takes `pluginId`, `version`, `revision` from the selected catalog release;
  uninstall uses the installed-version revision and additionally `confirmName`.
  Source/repository/installed state is revalidated server-side. No restart/configuration/
  enable/disable/repository-write endpoint is exposed.
- `users`: administrator-only `action` (`list`, `get`, `create`, `name.save`,
  `policy.save`, `password.set`, `password.remove`, `delete`). Reads run on bounded
  workers; writes remain ordered on the command loop. Targeted actions take a
  `userId` UUID. Mutations require `confirmed: true`; existing-account changes also
  require the loaded `expectedName`. Create/rename take `name`; create/password.set
  take `password` and `confirmPassword`. Policy saves take `changes` and `expected`.
  Password removal additionally requires `removePassword: true`; deletion requires
  `confirmName` matching the fresh account name. No arbitrary stored-configuration
  or authentication-provider editing is accepted.
- `account`: no parameters; returns the current account name, administrator flag,
  and credential-free profile/settings URLs (plus a dashboard URL for admins).
- `profile`: `action` (`get`, `image.upload`, `image.delete`, `password.change`,
  `password.reset`, `policy.save`, `configuration.save`). Mutations require `confirmed: true`; uploads take a local
  `path`, password changes take `currentPassword`, `newPassword`, `confirmPassword`,
  and resets additionally require `removePassword: true`. Administrator-only
  `policy.save` takes a `changes` object and the loaded `expected` policy. It
  rechecks the account, validates an allowlisted patch, detects changed edited
  fields, and merges into the fresh server policy so unrelated fields survive.
  `configuration.save` takes a non-empty allowlisted `changes` patch and loaded
  `expected` preferences, rechecks self identity and preference-access permission,
  detects edited-field conflicts, and merges into the fresh configuration.
  Arbitrary user IDs, self-demotion/disabling, authentication-provider edits,
  server-managed login counters, and password-related configuration edits are not accepted.
- `library`: `parentId`, optional `start`/`sort`/`descending`/`filter`/`type`; fixed
  60-item pages, total/start/pageSize result, fresh account identity checks.
- `details`: `itemId` to fetch metadata, stream descriptions, and child items.
  With `spotlight:true`, returns display metadata, optional framing and bounded
  inline JPEG and PNG artwork. The helper uses authenticated requests without
  redirects for these images. Only composition geometry is cached on disk.
- `viewingInsights`: accepts only `{}`. Verifies the configured account and
  playback access, then reads up to 250 watched movies and episodes in
  descending `DatePlayed` order (4 MiB limit). Returns `limited` and three
  `periods` (7, 30 and 90 UTC days). `activity` runs oldest to newest;
  `recent` uses relative day offsets. Excludes undated and future plays,
  virtual and missing items. Duplicate IDs count once using the latest date.
  Returned title IDs and names are private. Do not persist or log them.
- `tonight`: requires exactly `{personalize: boolean}`. Checks the current
  account and playback permission. Samples up to 48 unwatched movies and,
  when requested, compares them with up to 16 recently played movies.
  Returns ranked `items`, `hasHistory` and `historyFailed`. History failures
  leave favorites and ratings available. Each movie list is limited to 4 MiB.
- `play`: `itemId`, optional `title`, `fromStart`, `subtitleIndex`, `audioIndex`,
  `quality`, `startPaused`, `startVolume`; non-direct quality requires `confirmed`.
  `expectedSeriesId` rechecks that a target selected by episode navigation still
  belongs to the same show before starting playback.
  Resume position is freshly read from Jellyfin. Series/season IDs are resolved to
  a playable episode. Online playback returns a temporary loopback URL scoped
  to this playback. Stop invalidates it. Offline playback uses a local file.
  Jellyfin artwork references are signed for one exact path and account.
  Online `timeline` uses up to 128 primary-edition chapters (`ms`, `name`,
  optional `image`) and one optional `trickplay` manifest matching the media
  source. Sheet URLs use the signed artwork relay. Dimensions, grid, interval
  and sheet count are bounded. The player requests images on demand.
  Treat both kinds of local reference as sensitive; never persist or log them.
- `nextup`: read-only `itemId` for the current episode; returns the next accessible
  same-series episode or null. It never starts playback.
- `episodeNeighbors`: read-only `playSessionId` for the active episode. Returns
  `previous` and `next` in Jellyfin’s series order, or null at either boundary.
- `playback`: session-scoped player progress events and local recovery actions.
  Samples accept optional numeric `playbackRate` (0.5–2 inclusive). Missing
  values and older checkpoints default to 1.0. Jellyfin receives `PlaybackRate`
  separately from `PositionTicks`; never scale a seek or checkpoint by speed.
  The desktop bridge runs separately during opted-in solo playback.
  `ui/DesktopPlayback.qml` sends only elapsed and total milliseconds, pause,
  speed, effective volume and seekability to `scripts/mpris.py`. The helper
  exposes `org.mpris.MediaPlayer2.Finarchy` with a random track path and
  microsecond positions. Only Play, Pause, PlayPause, Stop and bounded seeks
  are actionable. The player rejects replies from a replaced session.
  See `src/playback.rs` and `src/main.rs::playback_update` for the authoritative
  payload allowlist. Do not replay recovered progress without explicit approval.
- `stop`: stops only the local session; preserves exact sampled progress and gates
  subsequent playback on final-save acknowledgment.
- `subtitle`: active `itemId` and track `index`; returns bounded, plain-text cues.
- `userData`: `itemId`, `kind` (`favorite` or `played`), and boolean `enabled`.
- `itemAction`: `itemId` and `action` (`menu`, `info`, `link`, `collection.list`,
  `collection.add`, `playlist.list`, `playlist.add`, `metadata.get`, `metadata.save`,
  `images.get/search/set/upload/delete/reorder`, `subtitles.get/search/download/upload/delete`,
  `identify.search/apply`, `refresh`, `delete`, or `download`). Mutations require
  `confirmed: true`; every request rechecks the current account and item permissions.
  Downloads report completion using a `task.finished` notification.


See [user guide](user-guide.md) for behavior and [CONTRIBUTING](../CONTRIBUTING.md)
for validation and safety rules. The backend source/tests are authoritative; this
is an internal protocol, not a compatibility promise for third-party clients.
