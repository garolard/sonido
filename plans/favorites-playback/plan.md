# Plan: favorites-playback

> Once approved, this file is copied to `plans/favorites-playback/plan.md` (the user's `/plan → /generate → /implement` workflow). `/generate` then turns it into `implementation.md` with STOP & COMMIT markers at the end of each step below.

## Context

This is the first usable milestone of Sonido, per `docs/vision.md`: open the app, see **Favorites**, tap to play, and have it **feel good**. That means artwork, Now Playing, background audio, lock screen and Control Center controls, on iPhone and Apple TV (where it's mostly background music).

Decisions already made with the user:
- **Real Plex sign-in** (PIN code at plex.tv/link), not a dev token in the build.
- **Apple TV in the same milestone.**
- Favorite = a track with a Plex `userRating` (the heart in Plexamp). Out of scope: browse, search, offline, radio, lyrics, CarPlay, multiple servers, the Audiobooks library.

Current state: empty shell apps (`Sonido/`, `SonidoTV/`) linking the `Packages/SonidoKit` placeholder. There's no existing code to reuse. Real server responses are in `Packages/SonidoKit/Tests/SonidoKitTests/Fixtures/` and verified endpoints are in `docs/plex-api/README.md`. The rules in `CLAUDE.md` apply: SonidoKit has no SwiftUI/UIKit, Swift 6, Swift Testing, no third-party dependencies.

## Architecture

```
SonidoKit (UI-free, tested on macOS)
├── Plex/      PlexHeaders · PlexHTTP · PlexAuth (PIN) · ServerDiscovery · PlexClient (actor)
├── Models/    Plex DTOs (internal, Decodable) → public Track, ServerConnection
├── Account/   AccountStore (Keychain: plex.tv token, chosen server, client id)
├── Library/   FavoritesStore (@Observable @MainActor)
├── Playback/  PlayQueue (pure struct) · PlaybackEngine (@Observable @MainActor, AVQueuePlayer) · PlexReporter (timeline/scrobble)
└── Artwork/   ArtworkLoader (actor, disk+memory cache, returns Data/CGImage via ImageIO)

Shared/   (app-layer code compiled into BOTH app targets)
├── AppModel        composition root: builds the stores, handles signed-in vs signed-out
├── ArtworkView     SwiftUI image backed by ArtworkLoader
└── NowPlayingBridge  MPNowPlayingInfoCenter artwork (needs UIImage, so it lives in the app layer)

Sonido/ (iOS)     SignInView · FavoritesView · MiniPlayer · NowPlayingView
SonidoTV/ (tvOS)  SignInView · FavoritesView · NowPlayingView (full-screen)
```

## Steps

### 1. Project wiring
- Add a `Shared/` folder synced into both targets: `{ "kind": "folder", "path": "Shared", "target-membership": [ "Sonido", "SonidoTV" ] }`. Run it through `xcprojformatter` to confirm the key survives.
- Info.plist keys on both targets: `INFOPLIST_KEY_NSLocalNetworkUsageDescription` (iOS asks permission before talking to the LAN server).
- ATS: use the HTTPS `*.plex.direct` connections from Plex's server list as the primary route. **Check on the simulator** whether plain-HTTP LAN IP fallback needs an ATS exception (`NSAllowsLocalNetworking` through a partial `Info.plist`). Add one only if it does.
- Commit.

### 2. Plex networking and models (SonidoKit)
- `PlexHeaders`: `X-Plex-Client-Identifier` (UUID, created once and stored), Product `Sonido`, Version, Platform (iOS/tvOS), Device name, `Accept: application/json`.
- `PlexHTTP`: thin async wrapper over `URLSession`. It builds requests with headers and token, decodes the `MediaContainer`, and maps HTTP errors to a `PlexError` enum (unauthorized, unreachable, decoding, http(code)).
- DTOs, `Decodable` against the real fixtures: `MediaContainer<Metadata>`, `PlexTrackDTO` (ratingKey, title, grandparentTitle, parentTitle, duration, thumb/parentThumb/grandparentThumb, userRating, Media[0].Part[0].key), `PlexSectionDTO`.
- Public domain `Track`: id, title, artist, album, duration, artworkPath (thumb → parentThumb → grandparentThumb), streamPath, isFavorite. Mapping is done in one place.
- `PlexClient` (actor, bound to one server URL and token):
  - `musicSections()`: filter `type == "artist"`, exclude the Audiobooks library. For now that means picking the "Música" section. Rule: the first music section whose title isn't in an exclude list. A real library picker is out of scope.
  - `favorites(section:)`: `GET /library/sections/{id}/all?type=10&userRating>>=…`, paged with `X-Plex-Container-Start/Size`. **Check the filter operator against the server:** `userRating>>=8` returned 12 tracks while ❤️ Tracks holds 13, one of them rated 8, so `>>=` looks like "strictly greater than". Pick the threshold that matches ❤️ Tracks exactly and record it in `docs/plex-api/README.md`.
  - `setFavorite(_:on:)`: `PUT /:/rate?key=…&identifier=com.plexapp.plugins.library&rating=10|-1`. Check it live once, then update the API notes.
  - `streamURL(for:)`, `artworkURL(path:size:)` (photo transcode, verified).
- Tests: decode every fixture. Check the Track mapping (artwork fallback, missing fields), favorites request building, paging, and that the Audiobooks section is excluded.
- Commit.

### 3. Sign-in and server discovery (SonidoKit)
- `PlexAuth`: `POST https://plex.tv/api/v2/pins` returns {id, code}. Poll `GET /api/v2/pins/{id}` every 2s until `authToken` arrives, the PIN expires (then offer a new code), or the user cancels (Task cancellation).
- `ServerDiscovery`: `GET https://plex.tv/api/v2/resources?includeHttps=1&includeRelay=1` → servers (`provides` contains `server`) → owned server → its `accessToken` and `connections`. Race `GET /identity` against every connection with a short timeout. Prefer local HTTPS, then local HTTP, then remote, and relay last. One server only: if there are several, take the first owned one.
- `AccountStore`: Keychain-backed (works on tvOS). Stores the plex.tv token, server machineId, chosen URI and server access token. `signOut()` wipes it. On launch, re-check the saved connection and re-run discovery if it fails (the IP may have changed).
- Capture real `pins` and `resources` responses as fixtures (redacted: tokens, public IPs). Tests: PIN state machine with a stubbed HTTP layer, connection ranking, Keychain round-trip (in-memory implementation behind a protocol for tests).
- Commit.

### 4. Play queue logic (SonidoKit, pure)
- `PlayQueue` struct: `tracks`, `currentIndex`, `repeatMode` (off/all/one), `isShuffled`, holding the original order so shuffle can be turned off without losing your place.
- Operations: `start(tracks, at:, shuffled:)`, `next()`, `previous(elapsed:)` (restart the track if more than 3s in), `toggleShuffle()` (the current track stays current), `cycleRepeat()`, `upcoming(count:)` (feeds the player's preloading).
- Thorough unit tests here: this is where queue bugs hide.
- Commit.

### 5. Playback engine (SonidoKit)
- `PlaybackEngine` (@Observable, @MainActor) owns an `AVQueuePlayer` and a `PlayQueue`.
  - Keeps the current and next item loaded in the `AVQueuePlayer` so there's no gap between tracks. Rebuilds the items on skip, shuffle or repeat changes.
  - Published state: `currentTrack`, `isPlaying`, `elapsed`/`duration` (periodic time observer, ~0.5s), `isBuffering`, `repeatMode`, `isShuffled`.
  - Commands: play(tracks, at:, shuffled:), togglePlayPause, next, previous, seek(to:).
- Audio session (`#if os(iOS) || os(tvOS)`): `.playback` category. Handles interruptions (pause, resume if the system says to) and route changes (pause when headphones are unplugged).
- `MPRemoteCommandCenter`: play, pause, toggle, next, previous, change playback position. `MPNowPlayingInfoCenter` text fields and timing are set here. Artwork is added by `NowPlayingBridge` in the app layer.
- `PlexReporter`: `/:/timeline` on state changes and every ~10s while playing; `/:/scrobble` past 90% of a track, so play counts and Recently Played stay correct in Plex. Failures are logged and ignored.
- Tests: engine against a fake player protocol (item preloading after next/prev/repeat-one, end-of-queue behaviour) and the reporter's thresholds.
- Commit.

### 6. Favorites store and artwork (SonidoKit)
- `FavoritesStore` (@Observable, @MainActor): `state` (loading / loaded([Track]) / empty / failed(PlexError)), `refresh()`, `toggleFavorite(track)`. Toggling updates the UI immediately and reverts if the server call fails. Unhearting keeps the row until the next refresh, so the list doesn't jump under your finger.
- `ArtworkLoader` (actor): requests a size bucket (e.g. 120/600/1200 px), uses a `URLCache` disk cache (~200 MB) plus an in-memory cache of decoded `CGImage`, and merges duplicate in-flight requests.
- Tests: store state transitions and the revert when toggling fails (stubbed client).
- Commit.

### 7. iOS app
- `AppModel` in `Shared/`: decides between signed-out (SignIn) and signed-in (main UI). Creates PlexClient, FavoritesStore and PlaybackEngine after sign-in. `NowPlayingBridge` watches the engine and pushes artwork into `MPNowPlayingInfoCenter`.
- `SignInView`: large code, "Open plex.tv/link" button, copy code, spinner while waiting, error and retry.
- Main UI is a `TabView` with a single **Favorites** tab for now (Search and Library slot in later). The mini player uses `.tabViewBottomAccessory`, Apple Music style: artwork, title and artist, play/pause and next. Tapping it opens Now Playing.
- `FavoritesView`: Play and Shuffle buttons at the top. List rows show a 48pt artwork thumbnail, title, artist and a heart. The playing track shows an animated indicator. Pull to refresh. Empty and error states.
- `NowPlayingView` (sheet): large artwork, blurred-artwork background, title/artist, scrubber with elapsed and remaining time, previous / play-pause / next, shuffle and repeat, heart, and an AirPlay route picker (`AVRoutePickerView` wrapped for SwiftUI).
- Settings: a Sign out action in a minimal menu.
- Commit.

### 8. tvOS app
- `SignInView`: very large code and the "plex.tv/link" instruction. It's the same `PlexAuth` flow, which works well with the remote.
- `FavoritesView`: a focusable list or grid of tracks with Play / Shuffle at the top, and a focus effect on rows. Selecting a row plays from that track.
- `NowPlayingView`: full-screen blurred artwork, large artwork, title/artist, progress bar. Play/pause through `onPlayPauseCommand`, left/right through `onMoveCommand` for previous/next, Menu goes back. Controls fade out after ~10s idle to give a "background music" look; any remote input brings them back.
- The app opens straight to Now Playing if something is already playing.
- Commit.

## Verification
- `scripts/test.sh`: every SonidoKit test passes (fixture decoding, queue, engine with fake player, store, auth state machine).
- `scripts/build.sh all`: both targets build with no warnings under Swift 6 strict concurrency.
- iOS simulator (iPhone 18 Pro, iOS 27.2), checked by hand and with screenshots:
  1. Sign in with a code at plex.tv/link → the app finds the server → the 13 favorites appear with artwork.
  2. Play → audio plays. Next/previous, seek, shuffle and repeat behave as expected. The track change at the end of a song has no audible gap.
  3. Lock screen and Control Center show the title, artwork and working controls. Audio continues in the background.
  4. Heart and unheart a track → the change shows up in Plex web / Plexamp.
  5. Play a track past 90% → its play count goes up in Plex.
  6. Kill and relaunch → still signed in. Sign out → back to the code screen.
- tvOS simulator (once the download finishes): the same flow with the remote, Now Playing controls fade out, and playback continues after leaving the app.
- On real devices at the end: the iPhone on the LAN (local network permission prompt appears) and the Apple TV.

## Risks to watch
- **`plex.direct` DNS** can be blocked by router DNS-rebinding protection. That's why there's a plain-HTTP LAN fallback (step 1 ATS check).
- **No gap between tracks** with `AVQueuePlayer` only works if the next item is already loaded. Re-check after every queue mutation.
- **The favorites filter operator** (`>>=`) is still unverified. Step 2 settles it against the real server.
