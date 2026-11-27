# Plan: Offline playback (iOS)

> `/plan → /generate → /implement`. One commit per step below.

## Context

Offline playback is the next v1 item in `docs/vision.md`. The scenario is **airplane mode**: open
the app with no network at all, browse what was downloaded, play it with lyrics and artwork, heart
tracks, and have it all reach Plex when the network is back.

Decisions made with the user:
1. **iOS only.** tvOS gets nothing (an Apple TV sits on the home network, and tvOS may purge local
   files anyway). No download UI, no download code paths on tvOS.
2. **Nothing downloads on its own.** The user pins what they want offline with a download button.
   Favorites gets one; so do playlists and albums.
3. **A Settings screen** arrives now with two switches: *Download over cellular* (wired) and
   *LRCLIB lyrics* (switch and stored value only; wiring it is a separate commit, out of scope).
4. **Launching offline is required** (airplane mode), not a later phase.

## Findings

- **One seam for audio.** `PlaybackEngine` takes `urlForTrack`; `LibrarySession` passes
  `client.streamURL(for:)`. Returning a `file://` URL for downloaded tracks is all playback needs.
  `AVQueueAudioPlayer` plays file URLs as is (gapless preload included). When `urlForTrack` returns
  nil, `loadCurrent` already treats the track as failed and skips it, so offline, tracks that
  aren't downloaded skip by themselves (and the "every track failed" stop still applies).
- **The file is the Part.** `Media[0].Part[0].key` (`/library/parts/17574/1762362122/file.m4a`) is
  the original file. The library is AAC/MP3, so it's stored as is: no transcoding. `Part.size` is
  in every listing (fixture: 8,559,281 bytes), so sizes are known before downloading. The middle
  number in the key changes when the file changes, which marks stale downloads.
- **Today's caches don't last.** Artwork lives in `URLCache` (purgeable), LRCLIB answers in
  `Caches/` (purgeable), Plex lyrics aren't kept at all. Downloads need their own copies.
- **No server means no app today.** `AppModel.start()` → `restoreSession()` throws → `.offline`,
  a dead-end retry screen. The saved `ServerConnection` (Keychain) is still there, though, so a
  `PlexClient` can be built without the network.
- **Stores already sit behind `LibraryService`.** `FavoritesStore`, `LibraryStore`, `SearchStore`
  take `any LibraryService`. An offline implementation backed by the downloads gives offline
  browsing with unchanged stores.
- **Writes that need the server:** `setFavorite` (hearts) and `PlaybackReporter` (timeline, which
  is how Plex counts plays). Both need a pending queue offline.
- `LibrarySession` and `AppModel` are in `Shared/`. iOS-only behaviour comes in as a parameter
  from `SonidoApp` (no `#if os` in shared code).

## Behaviour

### Pins
- A **pin** is a collection the user chose to keep offline: **Favorites**, a **playlist**, an
  **album**. A pin follows its collection: refreshing it online (pull to refresh, opening the
  screen, app foregrounding) downloads newly added tracks and drops removed ones. Hearting a track
  while Favorites is pinned downloads it; unhearting removes it unless another pin holds it.
- A track file is kept while at least one pin holds it; when none does, it's deleted.
- Unpinning asks first ("Remove Download? 132 tracks, 1.1 GB"), then deletes what no other pin holds.

### Downloads
- Background `URLSession` (downloads continue with the app suspended; SwiftUI's
  `.backgroundTask(.urlSession(…))` hands the session back on relaunch). A few at a time, in pin
  order. Token in the `X-Plex-Token` header, never in a stored URL.
- Each downloaded track also stores: its metadata (`Track` becomes `Codable`), artwork at the sizes
  the app uses (`ArtworkSize.small`/`.medium`, plus `.large` for Now Playing), and its lyrics
  (whatever the lyrics chain finds: Plex sidecar / Plex Pass / LRCLIB, or "none").
- **Cellular:** off by default. With it off, downloads wait for Wi-Fi (`allowsCellularAccess` per
  request); the pin shows "Waiting for Wi-Fi". Low Data Mode is respected the same way.
- Files: `Application Support/Downloads/<serverID>/` with a JSON manifest, excluded from iCloud
  backup. Keyed by server + track id, so another server never sees them.
- Failures retry on the next refresh; a file whose Part key changed is downloaded again.

### Playing
- `urlForTrack`: the local file if downloaded, else the stream URL when online, else nil (skip).
- Artwork and lyrics: local copy first, then network.
- Online, downloaded tracks still play from disk (faster start, no data used).

### Offline mode
- **Launch:** saved server can't be reached and there are downloads → open the app in offline
  mode instead of the dead-end screen (no downloads → today's offline screen, unchanged).
- **Browsing offline:** Favorites shows the downloaded favorites; Library shows the pinned
  playlists and albums and "All downloaded tracks"; Search searches downloaded tracks locally.
  Artists shelf is hidden offline (we don't keep artist records).
- **Hearts offline:** applied locally at once, queued on disk, sent to Plex when back (last
  action per track wins). The heart toast says "will sync to Plex" instead of "synced to Plex".
- **Plays offline:** timeline reports are dropped; a track played to the end (or past 90%) is
  queued as a scrobble and sent when back, so play counts stay right.
- **Coming back online:** `NWPathMonitor` sees a path → probe the server (rediscover if the address
  changed) → flush the pending queue → switch the stores back to Plex and refresh. Playback isn't
  interrupted: the engine and queue survive the switch.
- An offline indicator: a tertiary "Offline · 312 downloaded tracks" line where Favorites shows the
  server name today, and the same on Library.

### Settings (iOS)
- Opened from the account menu in the Favorites header ("Settings", above Sign Out). A `GlassSheet`
  over the room, built from the design tokens (no default `Form` styling):
  - **Downloads:** "Download over cellular" switch; storage used ("1.4 GB · 160 tracks");
    "Remove All Downloads" (asks first).
  - **Lyrics:** "Look up missing lyrics on LRCLIB" switch: stored only, no effect yet.
  - Sign Out stays in the account menu.
- `AppSettings` (SonidoKit, `@Observable`, `UserDefaults`): `downloadsOverCellular = false`,
  `lrclibEnabled = true` (today's behaviour).

### UI pieces
- **`DownloadButton`** (SonidoDesign): an icon capsule (`.sonidoIcon`) beside Play / Shuffle / "…"
  on Favorites, playlists and albums. States: `arrow.down` (not pinned) → small `ProgressRing`
  with count (downloading) → `arrow.down.circle.fill` (done) → `wifi.slash`-style "waiting" hint.
  Tapping a pinned button asks to remove. Not shown on artist pages or search results.
- **`TrackRow`**: a small tertiary `arrow.down.circle.fill` before the duration on downloaded
  tracks. Offline, tracks that aren't downloaded are dimmed (tertiary) and tapping them does nothing.
- Colours, sizes and fonts only from SonidoDesign tokens; the pink accent is not used for downloads.

## Architecture

```
SonidoKit
├── Settings/   AppSettings (@Observable, UserDefaults)
├── Downloads/  DownloadManifest (Codable: pins, tracks, files, lyrics, artwork paths)
│               DownloadStore (@Observable @MainActor facade: pin/unpin, states, localURL(for:))
│               DownloadEngine (actor: reconcile pins → jobs, GC, file moves)
│               DownloadTransport protocol + BackgroundDownloader (URLSession background config)
├── Offline/    Connectivity (NWPathMonitor + server probe → .online / .offline)
│               OfflineLibrary: LibraryService (reads the manifest; search is local)
│               RoutingLibrary: LibraryService (Plex when online, OfflineLibrary when not)
│               PendingActions (actor, on disk: hearts, scrobbles; flushed on reconnect)
├── Models/     Track: Codable, + partKey/fileSize (decoded from the existing fixtures)
├── Plex/       PlexClient.scrobble(trackID:), downloadRequest(for:) (header token)
├── Artwork/    ArtworkLoader: local-first lookup hook
└── Lyrics/     DownloadedLyricsService wraps the chain: local copy first
SonidoDesign    DownloadButton, TrackRow downloaded mark / unavailable style
Shared/         AppModel: offline launch path; LibrarySession takes `downloads: DownloadStore?`
                (nil on tvOS) and builds RoutingLibrary/urlForTrack from it
Sonido/         SettingsSheet, download buttons on FavoritesView / PlaylistView / AlbumView,
                offline lines, `.backgroundTask(.urlSession)` in SonidoApp
```

`SonidoApp` creates `AppModel(…, offline: .enabled)`, `SonidoTVApp` leaves it off. Everything in
`Downloads/` and `Offline/` is UI-free and tested on macOS with a fake transport and a temp dir.

## Steps

### 1. Settings screen
- `AppSettings` in SonidoKit (+ tests: defaults, persistence). `SettingsSheet` on iOS from the
  account menu with both switches; storage row shows "No downloads" for now. LRCLIB switch stored
  only.

### 2. Kit: model and manifest
- `Track: Codable`, `partKey` and `fileSize` from `Part` (decoded from existing fixtures; no new
  ones). `DownloadManifest` and `DownloadEngine.reconcile` (pins → wanted tracks → downloads to
  start / files to delete), stale Part detection, file layout, backup exclusion. Tests with a temp
  dir.

### 3. Kit: downloader
- `DownloadTransport` + `BackgroundDownloader` (background session, header token, cellular per
  request, resume after relaunch). Downloads the file, artwork sizes and lyrics per track.
  `DownloadStore` facade with per-pin progress. Tests with a fake transport: progress, failure
  then retry, cancel on unpin, cellular flag on requests.

### 4. App: download buttons and playing from disk
- `DownloadButton`, `TrackRow` mark, buttons on Favorites / playlists / albums, Settings storage
  row and Remove All, `urlForTrack` / artwork / lyrics local-first, `.backgroundTask` wiring.
  tvOS builds unchanged.

### 5. Kit: offline library and pending actions
- `Connectivity`, `OfflineLibrary`, `RoutingLibrary`, `PendingActions`, `PlexClient.scrobble`.
  Reporter queues scrobbles offline; `FavoritesStore` queues hearts. Tests: routing switches,
  local search, pending flush order, last heart wins, scrobble threshold.

### 6. App: offline launch and reconnect
- `AppModel` offline launch, offline lines, dimmed rows, toast wording, reconnect switch without
  stopping playback.

### 7. Docs
- `docs/vision.md` priorities, `docs/plex-api/README.md` (parts download, scrobble),
  `docs/design.md` (`DownloadButton`, `SettingsSheet`, offline states).

## To verify while implementing
- `GET <Part.key>` with the token in the **header** (not the query) returns the file. Read-only,
  check with `scripts/plex.sh`-style `curl -I`.
- `/:/scrobble?identifier=com.plexapp.plugins.library&key=<ratingKey>` marks a play. It's a write,
  so check it once on a throwaway track with the user's OK, not in automated live tests.
- Background session events arrive through SwiftUI's `.backgroundTask(.urlSession)` on iOS 27.

## Device test checklist
- Pin Favorites on Wi-Fi: progress on the button, marks appear row by row; storage in Settings.
- Cellular off, Wi-Fi off: pin waits ("Waiting for Wi-Fi"); turn cellular on in Settings → starts.
- Lock the phone mid-download: it keeps going; reopen: state is right.
- Heart a new track with Favorites pinned → it downloads. Unheart → file goes (unless a pinned
  playlist has it).
- **Airplane mode, cold launch:** app opens offline; Favorites, pinned playlists/albums, search
  over downloads; play with artwork, ambient colours and lyrics; non-downloaded rows dimmed.
- Heart and play a track to the end offline → back online: heart and play count show in Plex.
- Go online mid-track: playback continues, stores switch to the server.
- Remove All Downloads: storage back to zero, no orphan files.
- tvOS: builds and behaves as before.

## Resolved questions
1. **Pins follow their collection** (yes): a pin marks a collection, so adds and removals in it
   are downloaded / deleted on the next refresh.
2. **Collections only** for v1: Favorites, playlists, albums. No single-track pins.
3. **No storage limit** for v1: Settings shows usage and Remove All Downloads.

Out of scope: tvOS, single-track pins, a storage limit, automatic/smart caching of streamed
tracks, downloading the queue ahead, transcoded (smaller) downloads, wiring the LRCLIB switch,
artist pins, radio.
