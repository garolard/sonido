# Implementation: offline-playback

Generated from `plans/offline-playback/plan.md`, step by step as it is built. New files are listed
with their path (complete content is in the commit); smaller edits are described inline. One
commit per step.

Notes found while implementing (they refine the plan):
- Settings live on `AppModel` (`let settings = AppSettings()`), not on `LibrarySession`: they
  outlive sign-out and server changes, and the downloader (step 3) reads the cellular switch from
  there. Views reach them through the `AppModel` environment, no extra injection.
- Switches use a new `SonidoToggleStyle` (`.toggleStyle(.sonido)`) in SonidoDesign: on is a white
  capsule with a dark knob (the primary-action language), off is 16% with a white knob. No stock
  green switch. VoiceOver gets a real toggle through `accessibilityRepresentation`.
- `scripts/format.sh` reformats ~60 files the repo never formatted (`#if` indentation, long
  signatures). That churn is kept out of feature commits.

---

## Step 1: Settings screen

- [x] `Packages/SonidoKit/Sources/SonidoKit/Settings/AppSettings.swift`: `@Observable @MainActor`,
      `UserDefaults`-backed. `downloadsOverCellular` (default `false`), `lrclibEnabled` (default
      `true`, stored only: not read by the lyrics chain yet, separate commit).
- [x] `Packages/SonidoKit/Tests/SonidoKitTests/AppSettingsTests.swift`: defaults, persistence
      across instances (throwaway `UserDefaults` suite).
- [x] `Packages/SonidoKit/Sources/SonidoDesign/Components/SonidoToggle.swift`: `SonidoToggleStyle`.
- [x] `Tokens/Layout.swift`: `Sizes.toggleWidth = 52`, `Sizes.toggleHeight = 32`.
- [x] `Sonido/SettingsSheet.swift`: glass sheet (same background as `UpNextSheet`), "Settings"
      header with Done, two cards: **Downloads** (Download over cellular; Storage: "No downloads"
      until step 4) and **Lyrics** (Look up missing lyrics on LRCLIB).
- [x] `Sonido/FavoritesView.swift`: "Settings" (gearshape) at the top of the account menu,
      `@State showsSettings`, `.sheet { SettingsSheet() }`.
- [x] `Shared/AppModel.swift`: `let settings = AppSettings()`.
- [x] `scripts/test.sh` (191 tests) and `scripts/build.sh all` pass. Checked on device by the
      user.

**STOP & COMMIT** ✅ `01a9d33 feat(ios): settings screen with download and lyrics switches`

---

## Step 2: Kit: model and manifest

- [x] `Track`: `Codable`, new `fileSize: Int64?` (last init parameter, default nil, so existing
      call sites are unchanged), mapped from `Part.size` (`PlexTrackDTO.Part.size`). Checked
      against the real `track-detail` fixture (11,705,086 bytes); no new fixtures.
- [x] `Packages/SonidoKit/Sources/SonidoKit/Downloads/DownloadManifest.swift`: `DownloadPin`
      (`.favorites`, `.playlist(id:)`, `.album(id:)`) and `DownloadManifest`, plain data with the
      rules: `setCollection` (pin or refresh; follows the collection; a changed Part key means
      download again), `removeCollection`, `removeAll`, `markDownloaded` (rejects unwanted or
      stale downloads), `markMissing`, `pending` (pin order, each track once, only tracks with a
      file), `downloadedBytes`, `downloadedCount`. Every mutation returns the file names it frees.
- [x] `Packages/SonidoKit/Sources/SonidoKit/Downloads/DownloadEngine.swift`: actor over one
      server's folder (`Application Support/Downloads/<server>/`, excluded from backup):
      `manifest.json` plus `<trackID>.<ext>` files. `pin`, `unpin`, `removeAll`, `store` (moves a
      finished temp file in), `fileURL(for:)`, `snapshot`, `pending`. On load, files missing from
      disk become pending again.
- [x] `Packages/SonidoKit/Tests/SonidoKitTests/DownloadsTests.swift`: "Download manifest" (8) and
      "Download engine" (7, temp folder): pin order, follow the collection, shared tracks kept,
      stale Part re-download, rejected late downloads, relaunch, missing files, Remove All,
      backup exclusion.
- [x] `scripts/test.sh` (206 tests) and `scripts/build.sh all` pass.

Notes:
- Lyrics and artwork copies aren't in the manifest yet; step 3 adds them with the downloader.
- `#expect` can't wrap a mutating call; tests bind the result first.

**STOP & COMMIT** `feat(kit): download manifest, pins and on-disk store`

---

## Step 3: Kit: downloader

- [x] Checked live (read-only, first 1 KB): `GET <Part.key>` with `X-Plex-Token` as a **header**
      → 206 `audio/mpeg`; without it → 401. Background downloads never carry the token in a URL.
- [x] `PlexClient.downloadRequest(for:)`: Part URL, Plex headers + token header, 60 s timeout.
- [x] `Lyrics` (and `Kind`, `Source`, `LyricLine`, `LyricWord`): `Codable`, for the saved copies.
- [x] `DownloadManifest.Entry.extrasSaved`, `pendingExtras`, `markExtrasSaved`, `artworkPaths`.
- [x] `DownloadEngine`: `storeExtras` (lyrics → `lyrics/<id>.json`, `nil` = "has none";
      artwork → `artwork/<path>-<size>.jpg`), `lyrics(for:)`, `artworkFile(path:size:)`
      (nonisolated, synchronous), and clean-up of copies nothing references.
- [x] `Downloads/DownloadTransport.swift`: `DownloadEvent`, `DownloadTransport`, and
      `BackgroundDownloader` (background `URLSession`, task id in `taskDescription`, finished
      files moved to a staging folder before the delegate returns, non-200 = failure,
      `waitForBackgroundEvents()` for SwiftUI's `.backgroundTask(.urlSession)`). One per app.
- [x] `Downloads/DownloadStore.swift`: `@Observable @MainActor`. `pin`, `refresh` (only if
      pinned), `unpin`, `removeAll`, `resume`, `networkRulesChanged`; `state(of:)`
      (`notPinned` / `downloading(done:total:)` / `downloaded(total:)`), `isDownloaded`,
      `localURL(for:)`, `artworkFile`, `savedLyrics`, `downloadedBytes`/`Count`. Up to 3
      transfers in pin order; commands and events run one at a time on a work queue. Transfer ids
      are `"<trackID> <Part key>"` so a relaunch adopts running transfers. Cellular off →
      `allowsCellularAccess`, `allowsExpensiveNetworkAccess` and `allowsConstrainedNetworkAccess`
      all false on each request. `PlexDownloadExtras`: artwork from Plex's transcoder at every
      `ArtworkSize`, lyrics from the app's lyrics chain.
- [x] `DownloadStoreTests.swift` (11, fake transport + fake extras): pin order and slot limit,
      finished → stored with lyrics + artwork → next starts, failure waits for `resume`, unpin
      cancels and deletes, refresh only follows pinned, cellular flags, rule change restarts,
      relaunch adoption, extras retry, Remove All, transfer ids.
- [x] `scripts/test.sh` (217 tests; download suites 5× in a row) and `scripts/build.sh all` pass.

Notes:
- Lyrics copies are required (a lyrics failure retries the extras later); missing artwork isn't.
- Per-request cellular flags on a background session: on the device test list.

**STOP & COMMIT** ✅ `feat(kit): background downloader and download store`

---

## Step 4: App: download buttons and playing from disk

- [x] Wiring: `AppModel(…, offlineDownloads:)` owns the one `BackgroundDownloader` (iOS passes
      `true`, tvOS keeps the default `false`: no downloader, no store, no buttons).
      `LibrarySession(server:client:settings:downloader:)` builds `downloads: DownloadStore?`
      (folder per server machine id, `client.downloadRequest`, `PlexDownloadExtras` with the
      lyrics chain, cellular from `AppSettings`). `RootView` puts it in the environment (optional).
- [x] Playing from disk: `urlForTrack` = local file ?? stream URL. `ArtworkLoader`'s URL builder
      returns the saved file when there is one, and the loader reads `file://` URLs from disk.
      `DownloadedLyricsService` (kit) answers from the saved copy, else the lyrics chain.
- [x] `BackgroundDownloader` keeps finished/failed events that arrive before a store listens (a
      background relaunch) and delivers them on `setHandler`. `SonidoApp` adds
      `.backgroundTask(.urlSession(BackgroundDownloader.sessionIdentifier))`.
- [x] `SonidoDesign/Components/DownloadButton.swift`: icon capsule (`.sonidoIcon(size: .capsule)`):
      `arrow.down` → half-width `ProgressRing` around a small arrow (done / total) → `checkmark`.
      VoiceOver: "Download" / "Remove Download", value "Downloading, 3 of 10" / "Downloaded".
- [x] `Sonido/DownloadPinButton.swift`: `DownloadableCollection`, `DownloadPinButton` (pins on
      tap; pinned → "Remove Download?" dialog with count and size), `DownloadedMark`
      (`arrow.down.circle.fill`, tertiary).
- [x] Buttons: Favorites (after Play / Shuffle), playlists and albums (`PlayShuffleButtons`'
      new `download:` parameter, before "…"). Not on artist pages or search.
- [x] Following collections: `MainView` refreshes the Favorites pin whenever `favorites.tracks`
      reloads (pull, opening, foregrounding); `AlbumView` / `PlaylistView` on `tracks` reload.
      `MainView` calls `downloads.resume()` when the app becomes active.
- [x] `TrackRow` and album rows show `DownloadedMark` before the duration.
- [x] Settings: storage line ("1.4 GB · 160 tracks", monospaced digits), "Remove All Downloads"
      row with a confirmation, cellular switch → `networkRulesChanged()`.
- [x] `DownloadStore.downloadedSize(of:)` for the removal dialog.
- [x] Tests: "Downloaded copies in use" (artwork read from disk without a request; saved lyrics,
      including "none", win over the network). `scripts/test.sh` (219) and `scripts/build.sh all`
      pass.

Notes (refine the plan):
- Hearting a track while Favorites is pinned downloads it at the next Favorites refresh (pull,
      foreground), not instantly: `FavoritesStore.tracks` only changes on refresh so the list
      doesn't jump.
- Saved lyrics win over Plex for downloaded tracks (fast and offline-safe); a `.lrc` added on
      the NAS later reaches a downloaded track only after re-download. Step 5 can prefer the
      network when online.
- "Waiting for Wi-Fi" needs the network path: it comes with `Connectivity` in step 5.

After the first device test:
- The ring looked stuck: it only moved when a whole track finished. It now counts bytes received
  (`DownloadStore.fraction(of:)`).
- Failed tracks waited for the app to come to the front again. They now retry by themselves
  (15 s, 30 s, 1 min, 2 min), then wait for `resume()`. Failures are logged (`com.sonido`,
  category `downloads`) with the URL error or HTTP status.
- On a 6.1" phone, Play / Shuffle / Download / … wrapped "Shuffle" onto two lines. Capsule labels
  are one line now, and `PlayShuffleButtons` tightens the capsules, then drops the icons, when the
  row doesn't fit. Favorites uses the same row (without "…").
- Second device run: some transfers "failed" with HTTP 206. A background session resumes an
  interrupted transfer with a Range request and ends on 206, though the file is whole. 206 is
  accepted when the file is as long as `Content-Range` says. Lyrics failures log their error.
- Third device run: "store failed" for most tracks. Plex serves music files **smaller than the
  Part's listed `size`** (checked on the dev server: 7,586,073 listed, 6,466,224 served, with a
  matching `Content-Length`), so the size check against `Part.size` refused good files. The
  check is now against the response: `Content-Length` on a 200, the `Content-Range` total on a
  206. The manifest records each file's real size, for the storage line.

✅ **STOP & COMMIT** `feat(ios): download buttons, play downloads from disk`

## Step 5: Kit: offline library and pending actions

New in `SonidoKit/Offline/`:
- `PendingActions` (actor, `pending.json` in the server's downloads folder): hearts (last per
  track wins) and plays made offline. `flush(to:)` sends hearts, then plays, oldest first; it
  stops and keeps the rest while the server is unreachable (or the token is refused), and drops
  an action Plex rejects otherwise (a track deleted meanwhile). `PlexClient` is the sink.
- `OfflineLibrary: LibraryService`, read from the manifest:
  - Favorites: the downloaded favorites, with hearts made offline applied (new ones first).
  - Pinned playlists and albums, listing every track of a pin, downloaded or not, so step 6
    can dim the missing ones.
  - Search: every word, ignoring case and accents, over downloaded tracks, plus pinned
    playlists and albums.
  - "All tracks" is the downloaded ones. No artists.
  - Hearts go to `PendingActions`.
- `RoutingLibrary: LibraryService`: Plex when online, offline otherwise. A Plex call that
  throws `.unreachable` is answered offline instead (so a heart is queued, not lost), turns
  routing offline and calls `onUnreachable`. `MusicSection.offline` stands in for the library
  offline, and is swapped for the real one (fetched once) when back.
- `Connectivity` (`@Observable @MainActor`): `NWPathMonitor` path → probe the server. Online
  only when the probe answers. While there's a path but no server, it probes every 30 s.
  `serverUnreachable()` (from routing) goes offline at once and keeps looking. `check()` probes
  on demand. Observers hear every change. It also exposes `hasNetwork` and `isExpensive` for
  "Waiting for Wi-Fi".
- `PlexClient.scrobble(trackID:)` (`GET /:/scrobble?key=&identifier=com.plexapp.plugins.library`)
  and `isReachable()` (`/identity`, 5 s).
- `PlaybackReporter(sink:scrobbles:isOnline:)`: offline it sends nothing, and a track played
  ≥ 90% is queued as a scrobble. Online, a finished track's `stopped` report that finds the
  server gone is queued too. Online plays still count through the timeline only, no
  double count.

Differences from the plan:
- `FavoritesStore` is unchanged. Hearts are queued by the routing (offline, or a Plex call
  that finds the server gone), so the store never sees an error to roll back.
- Scrobble checked live with the user's OK, on "Student Discount (Bangkok Night)": HTTP 200,
  `viewCount` 63 → 64 and `lastViewedAt` updated. One call, one play.

Tests: "Pending actions" (5), "Offline library" (4), "Routing library" (5), "Offline plays" (3),
"Connectivity" (2), "Scrobble request" (1). 243 pass, both apps build.

✅ **COMMIT** `feat(kit): offline library, routing, connectivity and pending actions`

## Step 6: App: offline launch and reconnect

- `AppModel.start()`: when the server can't be found (`restoreSession` fails, not 401) and the
  saved server has downloaded tracks, open the session with `startsOffline: true` instead of
  the offline screen. Without downloads, the offline screen is unchanged.
- `LibrarySession` (iOS, where there's a downloader):
  - **Stores:** `FavoritesStore`, `SearchStore` and `LibraryStore` use a `RoutingLibrary`
    (Plex ↔ `OfflineLibrary`).
  - **Connectivity:** probes with `reconnect`, which is `SessionService.restoreSession()`: the
    saved address, else plex.tv. When the server comes back at a new address,
    `PlexClient.move(to:)` swaps it in place. The session, engine and queue survive, so
    playback isn't interrupted.
  - **On a change:** routing switches, and pins stop or resume following their collections.
    Back online, `PendingActions` are flushed before Favorites and Library reload, so they
    show the offline hearts, then downloads resume.
  - **Playback:** offline, `urlForTrack` gives nil for tracks that aren't downloaded (skipped
    at once, no stream timeout). The reporter gets `scrobbles: pending` and `isOnline` from
    the routing.
  - **Foreground:** `becameActive()` (from `MainView` on `.active`) probes at once when
    offline.
  - tvOS: no downloader, so no connectivity or routing. Unchanged.
- `DownloadStore.followsCollections`: off while offline. Offline lists come from the downloads,
  and following them would drop favorites that aren't downloaded yet.
- `PlexClient.baseURL` is behind a `Mutex`, with `move(to:)`.
- UI:
  - **Offline line:** "Offline · 312 downloaded tracks", in place of Favorites' count/server
    line and above "Library".
  - **Unavailable rows:** offline, a `TrackRow` / `AlbumTrackRow` whose track isn't downloaded
    fades to `SonidoColor.unavailable` (0.4, a new token) and doesn't respond. Hearts still
    work and are queued.
  - **Heart toast:** "will sync to Plex" while offline.
  - **Waiting for Wi-Fi:** `DownloadButton(isWaiting:)` shows `wifi.slash` inside the ring
    when there's no network, or only cellular with cellular downloads off.
  - The Artists shelf hides by itself offline (empty).
- Tests: `followsCollections` off keeps the pin as it was; a moved client streams from the new
  host. 245 pass, both apps build.

✅ **STOP & COMMIT** `feat(ios): offline launch, offline browsing and reconnect`

## Step 7: Docs

- `docs/vision.md`: offline playback added to the priorities as done (iPhone only, manual pins).
- `docs/plex-api/README.md`: timeline, scrobble (checked live), the original file download (token
  header, 200/206 headers) and `/identity`. Findings: `Part.size` isn't the size served, a changed
  `Part.key` means a changed file, and resumed background transfers end in 206.
- `docs/design.md`: the `unavailable` token, the toggle size, `DownloadButton`,
  `DownloadedMark`, the offline caption and faded rows, the offline heart toast,
  `PlayShuffleButtons` fitting, and `SettingsSheet`.

Device test (user, iPhone): pinned Favorites downloaded; cold launch in airplane mode opened
Favorites and played; search returned only downloaded matches; turning airplane mode off went
back to Plex search with playback still running.

✅ **COMMIT** `docs: offline playback`
