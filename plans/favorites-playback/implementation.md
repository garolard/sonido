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
