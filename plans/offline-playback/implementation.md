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
