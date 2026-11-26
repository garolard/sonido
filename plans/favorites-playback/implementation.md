# Implementation: favorites-playback

Source plan: `plans/favorites-playback/plan.md`. Each step's section is generated right before it runs, so it can use what earlier steps found. Check items off as they're done.

---

## Step 1: Project wiring

**Decision (differs slightly from plan):** the plan said to add the ATS local-networking exception *only if needed*, checked on the simulator. That check needs the connection code from step 3. So the exception goes in now, since it's harmless and always accepted on the App Store. Step 3 re-checks plain-HTTP LAN loading with and without it, and removes the exception if it isn't needed.

- [x] 1.1 Create `Shared/` (app-layer code compiled into both targets) with a placeholder `Shared/SharedPlaceholder.swift`:
  ```swift
  // App-layer code shared by the iOS and tvOS targets lives in this folder.
  // (AppModel, ArtworkView, NowPlayingBridge arrive in step 7.)
  enum SharedAppCode {}
  ```
- [x] 1.2 `Sonido.xcodeproj/project.xcproj`, in `files`, after the SonidoTV folder:
  ```
  { "kind": "folder", "path": "Shared", "target-membership": [ "Sonido", "SonidoTV" ] },
  ```
- [x] 1.3 Create `Config/AppInfo.plist` (partial Info.plist, merged with the generated one). It lives outside the synced folders so it isn't copied as a resource:
  ```xml
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0">
  <dict>
      <key>NSAppTransportSecurity</key>
      <dict>
          <key>NSAllowsLocalNetworking</key>
          <true/>
      </dict>
  </dict>
  </plist>
  ```
- [x] 1.4 Build settings on **both** targets:
  ```
  "INFOPLIST_FILE": "Config/AppInfo.plist",
  "INFOPLIST_KEY_NSLocalNetworkUsageDescription": "Sonido connects to your Plex server on your local network to play your music.",
  ```
- [x] 1.5 `xcrun xcprojformatter --update Sonido.xcodeproj`, then confirm the `Shared` folder entry and both new settings survived.
- [x] 1.6 `scripts/build.sh all` succeeds. Check that the built `Info.plist` of both apps contains `NSAppTransportSecurity` and `NSLocalNetworkUsageDescription` (`plutil -p`).

**STOP & COMMIT**: `chore: shared app folder, local network + ATS plist keys`

> Done: both apps build, both Info.plists contain the keys, and `SharedPlaceholder.o` is compiled for both targets.

---

## Step 2: Plex networking and models (SonidoKit)

**Checked against the server before writing code:**
- The favorites rule is Plex's own ❤️ Tracks smart-playlist rule, `track.userRating>>=4`, where `>>=` means *strictly greater than*. `userRating>>=4&sort=lastRatedAt:desc` returns exactly the 13 ❤️ Tracks. (The plan's `>>=8` guess dropped the track rated 8.)
- `PUT /:/rate … rating=10` hearts a track and `rating=-1` clears it, both 200. Tested on "Ricochet" (unrated → 10 → unrated).

**Note:** the code lives in the files below instead of being pasted here as well. The tests are the executable spec.

- [x] 2.1 `Sources/SonidoKit/Plex/PlexError.swift`: `PlexError` (unauthorized, unreachable, http(statusCode), decoding, invalidURL).
- [x] 2.2 `Plex/PlexClientInfo.swift`: `X-Plex-*` headers + `Accept: application/json`. The identifier and device name are injected (the identifier is stored in step 3, the device name comes from UIDevice in the app layer, since SonidoKit has no UIKit).
- [x] 2.3 `Plex/PlexHTTP.swift`: `HTTPTransport` protocol (URLSession conforms; tests stub it), request building, typed-throws `send`/`decode` with error mapping. `URL.plexURL(path:query:)` resolves Plex keys and appends query items.
- [x] 2.4 `Models/PlexDTO.swift`: `PlexResponse`/`PlexContainer` (items come from `Metadata` or `Directory`), `PlexSectionDTO`, `PlexTrackDTO`. All internal.
- [x] 2.5 `Models/Track.swift`: public `Track`. Artist is `originalTitle ?? grandparentTitle` (the track artist wins). Artwork falls back track → album → artist. `isFavorite = userRating > 4`.
- [x] 2.6 `Models/MusicSection.swift`: `MusicSection.primary(in:)` skips `Audiolibros`/`Audiobooks`.
- [x] 2.7 `Plex/PlexClient.swift`: actor with `musicSections()`, `favorites(in:)` (pages of 200, stops on an empty page), `setFavorite(_:trackID:)`, and nonisolated `streamURL(for:)` / `artworkURL(path:size:)` (token in the query, since AVPlayer can't send headers).
- [x] 2.8 Tests (`Tests/SonidoKitTests/`): fixture decoding, Track mapping (artwork fallback, track artist, no media, favorite threshold), client request shape (path, filter encoding `userRating%3E%3E=4`, headers), paging across 3 pages, stopping on an empty page, rate PUT, error mapping, URL builders. Helpers: `Support/Fixtures.swift` (loads real fixtures, slices them for paging) and `Support/StubTransport.swift`.
- [x] 2.9 `docs/plex-api/README.md` updated (favorites rule, `>>=` semantics, rate verified).

Result: `scripts/test.sh` → 16 tests pass, 0 warnings in a clean build. `scripts/build.sh all` → both apps build.

**STOP & COMMIT**: `feat(kit): Plex client, models and favorites API`

---

## Step 3: Sign-in and server discovery (SonidoKit)

**Checked against plex.tv first:**
- `POST /api/v2/pins` returns `{id, code (4 chars), expiresIn: 900, expiresAt (ISO 8601), authToken: null}`. Polling `GET /api/v2/pins/{id}` returns the same shape, with `authToken` set once the code is linked.
- `/api/v2/resources` lists 3 devices: **Home NAS** (owned server), **Shared Server** (a server shared with the user, not owned) and an iPhone client. The NAS advertises 9 HTTPS `plex.direct` connections: 7 local (most are Docker/VPN interfaces that never answer), 1 remote and 1 relay.
- The `plex.direct` LAN address answers in ~14 ms, so the router doesn't block it (no DNS-rebinding protection). `httpsRequired: false`, so a plain-HTTP fallback is allowed.

- [x] 3.1 `PlexError` gains `pinExpired`, `noServer`, `serverUnreachable`, `cancelled`. `PlexHTTP` maps cancellation separately and takes a per-request timeout and a custom decoder.
- [x] 3.2 `Plex/PlexAuth.swift`: `PlexPIN`, `createPIN()`, `waitForToken(_:)`. It polls every 2 s and stops on: token received, expiry (checked locally, and a 404 from plex.tv), or cancellation. Network blips are tolerated. Clock and sleep are injectable.
- [x] 3.3 `Plex/ServerDiscovery.swift`: `ownedServer(accountToken:)` (first owned server), `candidates(for:)` ranked local HTTPS 0 → local plain HTTP 1 (built from address:port) → remote 2 → relay 3. `connect(to:)` probes all of them in parallel against `/identity` (4 s timeout) and requires a matching `machineIdentifier`. It returns as soon as no pending candidate could beat the best answer so far, so the dead Docker addresses don't hold it up.
- [x] 3.4 `Account/SecureStore.swift`: `SecureStore` protocol, `KeychainStore` (accessible after first unlock, so background playback works while locked), `InMemorySecureStore` (tests and previews).
- [x] 3.5 `Account/AccountStore.swift`: client identifier (created once, survives sign-out), account token, saved `ServerConnection`.
- [x] 3.6 `Account/SessionService.swift`: the app-facing API. `startSignIn()`, `completeSignIn(_:)` (token → server → save), `restoreSession()` (reuse the saved address if it answers, otherwise rediscover and save), `signOut()`, `client(for:)`.
- [x] 3.7 Fixtures (redacted: tokens, the plex.direct hash, every public IP replaced with documentation-range addresses): `plextv-pin-created`, `plextv-pin-pending`, `plextv-resources`, `identity`.
- [x] 3.8 Tests: PIN create/poll/blip/expiry/404/cancel; owned-server selection; candidate ranking; connecting to the LAN address; local preferred over remote; plain-HTTP fallback; rejecting a different server; account storage; restore (no session, saved address still answering, rediscovery); full sign-in.
- [x] 3.9 **Addition:** `LiveServerTests` + `scripts/test-live.sh` run read-only checks against the real plex.tv and NAS (skipped in `scripts/test.sh`). Live result: connected to the NAS via the LAN `plex.direct` address in 0.66 s and loaded 13 favorites.
- [ ] 3.10 **Deferred to step 7:** the ATS check (does plain-HTTP LAN loading need `NSAllowsLocalNetworking`?) needs the app running in the simulator. It doesn't block anything, because the HTTPS address works on this network.

Result: 37 tests (35 run, 2 live skipped) pass, 0 warnings, both apps build.

**STOP & COMMIT**: `feat(kit): Plex PIN sign-in, server discovery, keychain account`

---

## Step 4: Play queue logic (SonidoKit, pure)

- [x] 4.1 `Sources/SonidoKit/Playback/PlayQueue.swift`:
  - `RepeatMode` (off → all → one → off) and `PreviousAction` (`.restart` / `.play(Track)`).
  - `PlayQueue` keeps the `source` list plus an `order` (indices into it) and a `position`. Because shuffle is stored as a permutation, turning it off restores the exact original order, even with duplicate tracks.
  - `start(_:at:shuffled:)`: the picked track plays first; the rest are shuffled when shuffle is on. With no pick and shuffle on, it starts on a random track. Out-of-range picks are clamped.
  - `next()`: user skip. Repeat-one doesn't trap the user; at the end with repeat off it returns `nil` and stays on the last track.
  - `advanceAfterFinish()`: natural end. Repeat-one replays the track.
  - `previous(elapsed:)`: restarts the track if more than 3 s in, otherwise goes back. At the start it wraps with repeat-all, otherwise restarts.
  - `toggleShuffle()`: the current track keeps playing. On: it moves to the front with the rest shuffled. Off: original order, continuing from its original place.
  - `upcoming(_:)`: the next tracks if nothing is touched, honouring repeat. This feeds gapless preloading.
  - `jump(to:)`, `cycleRepeat()`. Injectable RNG for deterministic tests.
- [x] 4.2 `Tests/SonidoKitTests/PlayQueueTests.swift` (19 tests) covers empty queue, start/clamp, shuffled start (20 seeds), next/finish under every repeat mode, previous (threshold, start of queue), shuffle on/off round-trip, repeat cycle, upcoming, jump. Plus the **invariant test**: across every repeat mode × start position, `upcoming(1)` always equals what `advanceAfterFinish()` then plays. The engine's gapless preloading depends on that.

Result: 56 tests pass, 0 warnings, both apps build.

**STOP & COMMIT**: `feat(kit): play queue with shuffle and repeat`

---

## Step 5: Playback engine (SonidoKit)

**Checked live first: changes the plan.** Plex counts a play from timeline reports alone. `playing` → `stopped` near the end incremented Ricochet's `viewCount` 1 → 2 with no scrobble call. So there is **no `/:/scrobble`**; adding it would count every play twice. The reporter only sends timelines.

**SDK change:** iOS/tvOS 27 deprecate `AVAudioSession.interruptionNotification`. Interruptions use the new `didBecomeInactiveNotification` (pause) and `resumptionRecommendationNotification` (`.shouldResume` → resume) instead.

- [x] 5.1 `Playback/AudioPlayer.swift`: the `AudioPlayer` / `AudioPlayerDelegate` seam. One current item and one preloaded next item.
- [x] 5.2 `Playback/AVQueueAudioPlayer.swift`: AVQueuePlayer (`actionAtItemEnd = .advance`). `load` replaces everything; `replaceNext` swaps only the preloaded item. A 0.5 s time observer, `timeControlStatus` KVO → playing/buffering, end/failure notifications matched against the current item, and item status KVO for load failures.
- [x] 5.3 `Playback/PlaybackEngine.swift` (@Observable, @MainActor) owns the `PlayQueue`.
  - Commands: `play(_:at:shuffled:)`, `togglePlayPause`, `resume`, `pause`, `next`, `previous`, `jump(to:)`, `seek(to:)` (clamped), `toggleShuffle`, `cycleRepeat`. Shuffle and repeat changes only swap the preload; they never interrupt the current track.
  - At the end of the queue (or next on the last track with repeat off) it stays on the last track, reloaded paused at 0.
  - Failed or unplayable tracks are skipped. After the whole queue fails it gives up and ignores further failures until the user acts. That was a bug the tests caught: the paused reload could fail and restart the loop. Actual playback resets the failure count.
  - Emits `PlaybackEvent`s (trackChanged / playStateChanged / seeked / tick) to observers.
- [x] 5.4 `Playback/PlaybackReporter.swift`: `PlaybackReportSink` (PlexClient conforms through the new `reportTimeline(trackID:state:elapsed:duration:)`). On a track change it reports `stopped` for the old track and `playing`/`paused` for the new one. It also reports on play/pause and seeks, and throttles ticks to every 10 s while playing. Sends are chained so they arrive in order. Errors are ignored.
- [x] 5.5 `Playback/SystemMediaControls.swift`: MPRemoteCommandCenter (play, pause, toggle, next, previous, scrub) → engine. MPNowPlayingInfoCenter is updated on every non-tick event (the system extrapolates elapsed time). `setArtwork(_:for:)` is the hook for the app layer.
- [x] 5.6 `Playback/AudioSessionController.swift` (iOS/tvOS): `.playback` category with the `.longFormAudio` policy. Activated when playback starts. Handles interruptions with the new API, and pauses when headphones are unplugged (`oldDeviceUnavailable`).
- [x] 5.7 Tests: `PlaybackEngineTests` (16, fake player covering load+preload, the gapless chain across the whole queue, repeat all/one preloads, shuffle swapping only the preload, next/previous/seek, play state, skipping failures, giving up and recovering, tracks with no stream, empty queue), `PlaybackReporterTests` (4), and a timeline request test.
- [x] 5.8 **Addition:** a live `LivePlaybackTests` run streams a real favorite through the real `AVQueueAudioPlayer`, muted. Seeking to 2 s before the end makes the preloaded second track take over on its own (passed in 3.9 s). Nothing is reported to Plex.

Result: 75 tests pass (plus 3 live tests, skipped in the normal run, all passing via `scripts/test-live.sh`), 0 warnings (package, iOS, tvOS).

**STOP & COMMIT**: `feat(kit): playback engine, Plex reporting, lock-screen controls`

---

## Step 6: Favorites store and artwork (SonidoKit)

**Design change from plan:** the plan's "optimistic toggle with per-track overrides" left stale hearts. After you unheart a song and the list refreshes, Now Playing (which holds an older `Track` copy) would still show it hearted. The store now keeps **`favoriteIDs: Set<String>`** as the single source of truth for every heart in the app. That works because the favorites request returns *all* hearted tracks in the library.

- [x] 6.1 `PlexError.noMusicLibrary`. `Library/LibraryService.swift`: protocol (musicSections, favorites, setFavorite) with PlexClient conforming, plus `LoadState` (idle/loading/loaded/failed).
- [x] 6.2 `Library/FavoritesStore.swift` (@Observable, @MainActor):
  - `refresh()`: resolves the music section once, then loads. It shows `.loading` only when the list is empty, so pull-to-refresh keeps the rows on screen. On failure it keeps the existing rows and sets `.failed`.
  - `isFavorite(_:)` reads `favoriteIDs`.
  - `toggleFavorite(_:)` updates the heart immediately, calls Plex, and rolls back and sets `toggleError` on failure. Unhearted rows stay until the next refresh.
- [x] 6.3 `Artwork/ArtworkLoader.swift` (actor): size buckets small 160 / medium 600 / large 1200 px. In-memory `NSCache` of decoded `CGImage`s (300 items), an on-disk `URLCache` (200 MB, `Caches/Artwork`) through `ArtworkLoader.cachingSession`, and shared in-flight downloads. Decoding happens immediately off the main thread (`kCGImageSourceShouldCacheImmediately`). Failures return `nil` and aren't cached.
- [x] 6.4 Fixture `artwork-120.jpg` (real 120×120 server artwork, 4 KB).
- [x] 6.5 Tests: `FavoritesStoreTests` (10: load real favorites, empty, no music library, section resolved once, failed refresh keeps rows, unheart keeps the row, rollback, stale copies follow the server, track hearted elsewhere, heart outside the list) and `ArtworkLoaderTests` (5: decodes real JPEG, memory cache, 10 concurrent requests → 1 download, nil/broken/404 → nil, failures not cached).

Result: 90 tests pass (plus 3 live tests, skipped), 0 warnings, both apps build.

**STOP & COMMIT**: `feat(kit): favorites store and artwork loader`

---

## Step 7: iOS app

- [x] 7.1 `Shared/` (both targets):
  - `AppModel`: phases launching / signedOut / awaitingCode(PIN) / connecting / ready(LibrarySession) / offline(error). Expired codes are replaced automatically, and a 401 on launch signs out.
  - `LibrarySession`: builds the client, favorites store, engine, artwork loader, reporter, system controls, audio session and lock-screen artwork bridge.
  - `NowPlayingArtworkBridge`: loads medium artwork on track change and sets it on `MPMediaItemArtwork`.
  - `ArtworkView` (+ `\.artworkLoader` environment), `TimeInterval.playbackTime`, `PlexError.message`.
- [x] 7.2 `Sonido/` (iOS):
  - `SonidoApp`, `RootView` (phase switch, offline screen with retry and sign out).
  - `SignInView`: big code, Open plex.tv/link, Copy, waiting spinner, Cancel.
  - `MainView`: TabView with a Favorites tab, `tabViewBottomAccessory(isEnabled:)` mini player, a zoom transition into the Now Playing sheet, and the tab bar minimizing on scroll.
  - `FavoritesView`: Play and Shuffle buttons, rows with artwork, a playing indicator and a heart. Pull to refresh, refresh when returning to the app, empty/error/loading states, error banner, toggle-error alert, and an account menu with Sign Out.
  - `MiniPlayer`: hides artist and Next in the inline, minimized placement.
  - `NowPlayingView`: blurred-artwork backdrop, artwork that shrinks when paused, title/artist with heart, scrubber (seeks on release), transport controls with a buffering spinner, shuffle, AirPlay picker, repeat.
- [x] 7.3 Accent colour (coral, `#FF5E57` / `#FF756B` in dark mode) on both targets, plus `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME` (missing from the template).
- [x] 7.4 Builds clean (iOS + tvOS). The sign-in screen renders on the iPhone 18 Pro simulator (iOS 27.2).
- [x] 7.5 Manual checks: the user signed in with a real plex.tv/link code and played songs. **Bug found:** tapping a song stopped the debugger at `BUG IN CLIENT OF LIBDISPATCH: Block was expected to execute on queue [com.apple.main-thread]`. Swift 6's runtime isolation check fired because closures created on the main actor were called by system frameworks on background threads. The trigger was the `MPMediaItemArtwork` request handler. Fix: that handler is built in a `nonisolated static` function with an `@Sendable` closure. The same hardening went into every framework callback: KVO observers (`timeControlStatus`, item status) and notification observers are `@Sendable` and hop to the main actor; remote-command handlers are `@Sendable` and hop to the main actor if they ever arrive off it; `AVAudioSession.setActive` moved off the main thread (the log flagged its IPC). After the fix the user confirmed it "works smoothly".
- [x] 7.5b The Favorites screen, checked by screenshot, showed non-square artwork overflowing its row. `ArtworkView` now uses a square `Color.clear` frame with the image as a cropped overlay.
- [x] 7.5c `scripts/build.sh` now ad-hoc signs simulator builds (`CODE_SIGN_IDENTITY=-`). Unsigned builds can't use the Keychain, so reinstalling one looked like being signed out.
- [x] 7.6 ATS check: a temporary in-app probe loaded `http://192.168.0.10:32400/identity`, and it returned **200 both with and without** `NSAllowsLocalNetworking`. ATS doesn't block raw-IP loads. **Kept the key anyway** until it's confirmed on a real device, since simulator ATS behaviour isn't guaranteed to match. The probe was removed.

**STOP & COMMIT**: `feat(ios): sign-in, favorites, mini player and now playing`

---

## Step 8: tvOS app

- [x] 8.1 `SonidoTVApp`, `TVRootView` (same `AppModel` phases as iOS, offline screen).
- [x] 8.2 `TVSignInView`: huge code and "plex.tv/link". **Addition:** the TV requests a code as soon as it opens (no "Sign in" button press on a TV), so the user only types the code on their phone. Verified: linked from a browser without touching the simulator.
- [x] 8.3 `TVFavoritesView`:
  - Sidebar: title, song count, Play, Shuffle, a Now Playing shortcut while something plays, and the server menu with Sign Out.
  - List rows: artwork, title/artist, playing indicator, duration, heart. Long-press context menu to heart or unheart.
  - Blurred backdrop of the playing track; refresh when returning to the app.
  - **Fix found by screenshot:** the remote started on the server menu, because Play is disabled while loading. Focus now moves to Play once favorites load.
- [x] 8.4 `TVNowPlayingView` (full screen):
  - Large artwork over a blurred backdrop, title/artist/album, progress.
  - Controls: previous, play/pause, next, shuffle, repeat, heart. Default focus is play/pause.
  - After 10 s idle while playing it switches to **ambient mode**: controls fade, artwork grows, and an invisible focusable layer makes the first click or swipe only wake the controls. In ambient mode left/right skip tracks without waking.
  - The remote's Play/Pause button works in both modes. Pausing keeps the controls visible.
- [x] 8.5 `TVMainView`: Favorites in a NavigationStack and Now Playing as a full-screen cover. Coming back to the app while music plays opens Now Playing directly.
- [x] 8.6 Verified on the Apple TV 4K simulator (tvOS 27.2): real sign-in, favorites layout and focus (screenshots), and the user tested playback, controls, ambient mode and navigation with the remote ("works great"). Logs show no isolation traps. The only faults are UIKit's internal animation debug assertions.

Result: 90 tests pass (plus 3 live), 0 warnings, both apps build.

**STOP & COMMIT**: `feat(tvos): sign-in, favorites and ambient now playing`

---

## Milestone status

Done: every plan step (1–8). Verification checklist from `plan.md`:
- ✅ Tests and builds clean. ✅ Sign-in → server → 13 favorites with artwork (iOS + tvOS). ✅ Playback, next/previous, seek, shuffle, repeat. ✅ Heart and unheart sync with Plex (store + live `rate` check). ✅ Plays counted in Plex (live timeline check). ✅ Stays signed in across relaunch.
- ⏳ Still open: lock screen and Control Center with artwork checked on a **real** iPhone; gapless listening by ear; real devices (iPhone on the LAN with the Local Network prompt, Apple TV). These need a signing team, and ATS gets confirmed there (see 7.6).
