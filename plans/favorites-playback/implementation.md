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
