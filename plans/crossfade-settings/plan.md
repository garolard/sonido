# Plan: crossfade-settings

> `/plan → /generate → /implement`. On approval this file is saved as
> `plans/crossfade-settings/plan.md`; `/generate` turns it into `implementation.md` with a
> STOP & COMMIT marker per step.

## Context

Sonido plays back to back with no gaps through a single `AVQueuePlayer`
(`SonidoKit/Playback/AVQueueAudioPlayer.swift`), which can't overlap two tracks. The user wants
three transition modes on **iOS and tvOS**:

1. **Off**: gapless, exactly as today (default).
2. **Crossfade**: a fixed overlap the user picks (1–12 s).
3. **Smart**: like Plexamp's *Sweet Fades*. The overlap follows the music, based on Plex's
   loudness analysis, and tracks that follow each other on the same album stay gapless. No
   beat-matching or time-stretching.

The settings move out of the sheet into a **dedicated pushed Settings screen** on both
platforms. tvOS gains one; today it only has the account menu.

Decisions already made with the user: tvOS gets the same features and settings screen. Smart
mode without beat-matching is fine for now.

## API findings (verified live, read-only)

| Purpose | Endpoint | Notes |
|---|---|---|
| Loudness ramps | `GET /library/metadata/{id}?includeLoudnessRamps=1` | The audio `Stream` (`streamType` 2) in `Media[0].Part[0].Stream` gains `startRamp` and `endRamp`. |
| Not in lists | `/children`, playlist items, `/all` | No `Stream` data, even with `includeLoudnessRamps=1` / `includeStreams=1`, so ramps need **one detail request per track**. |
| Album continuity | list endpoints | Tracks already carry `parentRatingKey` (album), `index` (track no.) and `parentIndex` (disc). |

Ramp format, from track 10661 "Suave":
`startRamp = "-51.00 0.00;-32.86 1.00;…;-17.36 3.20;…;0.27 17.20;6.65 74.40;"`
This is a list of `dB seconds` pairs: the level (dB relative to the track's loudness) first
reaches `dB` at `seconds` from the start. `endRamp` works the same way, counted back from the
end (`-19.31 7.50` = still below −19 dB in the last 7.5 s, which means a fade-out). Reading it
as "relative to track loudness" is an inference: the values cross 0 dB once the song's body
starts. Check it by ear in step 3.

## Design

### Model (SonidoKit)
- `Track` gains `albumID: String?` (`parentRatingKey`), `trackNumber: Int?` (`index`) and
  `discNumber: Int?` (`parentIndex`). They are optional, so download manifests saved before this
  change still decode (synthesized `decodeIfPresent`). `PlexTrackDTO` gains these keys.
- `LoudnessRamps` (`Playback/LoudnessRamps.swift`): `start` and `end` as `[(db: Double,
  seconds: Double)]` parsed from the ramp strings. `quietIntro` and `quietOutro` give the seconds
  until the level first reaches `Self.quietThreshold` (−20 dB, a named constant to tune).
- `PlexClient.loudnessRamps(for: Track.ID) async throws(PlexError) -> LoudnessRamps?` uses the
  endpoint above. It returns nil when the server has no analysis for the track.

### Settings (`Settings/AppSettings.swift`)
- `public enum TransitionMode: String { case off, crossfade, smart }` → `transitionMode`
  (default `.off`) and `crossfadeDuration: TimeInterval` (default 6, range 1…12). Both are saved
  in `UserDefaults` with the existing `didSet` pattern.

### Planner (pure, `Playback/TransitionPlanner.swift`)
`static func transition(mode:crossfade:from:to:rampsFrom:rampsTo:) -> Transition?`, where
`Transition { overlap: TimeInterval }` means the next track starts `overlap` seconds before the
current one ends and the two cross with equal-power fades.
- `.off`, or no next track → `nil` (gapless).
- `.crossfade` → `crossfadeDuration`, capped at half of the shorter track.
- `.smart`:
  - Same `albumID` and the next track is the album's next track (same disc and `trackNumber + 1`,
    or the next disc and track 1) → `nil` (gapless).
  - Both ramps known → `clamp(quietOutro(current) + quietIntro(next), 0.5…10)`.
  - Otherwise → `smartFallback` (3 s).
  - The constants are named so they can be tuned by ear.

### Engine (`PlaybackEngine`)
- Two init parameters with defaults, so existing tests and call sites don't change:
  `transitionSettings: @MainActor () -> (TransitionMode, TimeInterval) = { (.off, 0) }` and
  `loudness: (@Sendable (Track) async -> LoudnessRamps?)? = nil`.
- `nextURL()` call sites also compute the `Transition` for the current → next pair, using
  cached ramps. In smart mode with ramps missing, the engine starts a `Task` that fetches both
  tracks' ramps into `rampCache: [Track.ID: LoudnessRamps?]`.
  `// shortcut: unbounded per-session cache, small structs; bound it if sessions get huge.`
  When the fetch returns and `preloadedEntryID` hasn't changed, it calls `player.replaceNext`
  again with the better transition.
- `public func transitionSettingsChanged()` → `preloadNext()`. The settings screens call it from
  `onChange`, the same pattern as `downloads.networkRulesChanged()`.
- Manual skip, previous, jump and seek still cut straight away (no fade).

### Player
- The `AudioPlayer` protocol becomes `load(current:next:transition:autoplay:)` and
  `replaceNext(_:transition:)`.
- `AVQueueAudioPlayer` gets **two decks** (two `AVQueuePlayer`s):
  - `transition == nil` → the next item goes into the active deck's queue (today's gapless path,
    unchanged).
  - With a transition → the next item waits paused on the standby deck at volume 0. Once the
    current item's duration is known (status `.readyToPlay`), a boundary time observer fires at
    `duration − overlap`. Then:
    1. the standby deck plays;
    2. a ~30 Hz timer ramps both volumes (equal power: cos/sin);
    3. the decks swap and `delegate.playerDidAdvanceToNext()` fires right away, so UI, lyrics,
       Now Playing and the Plex reporter move to the new track;
    4. at the end of the ramp the old deck is paused and emptied. Its end-of-item notification
       is already ignored by the existing `currentItem` guard.
  - Periodic time and `timeControlStatus` observers sit on both decks; events from the deck that
    isn't active are ignored.
  - `pause`, `seek`, `load` and `replaceNext` during a fade finish it at once: the old deck stops
    and the new one goes to full volume.
    `// shortcut: pausing mid-fade ends the fade; resume it if users notice.`
  - `isMuted` covers both decks.
- `LibrarySession` passes `settings` and `client.loudnessRamps`. Online only: the closure returns
  nil offline, and downloaded tracks then use the fallback.

### Settings screens
- **iOS**: `SettingsSheet.swift` → `SettingsView.swift`. `FavoritesView` pushes it with
  `.navigationDestination(isPresented: $showsSettings)` (the Favorites tab already has a
  `NavigationStack`; no `Route` case is needed).
  - Background: `AmbientBackground()`.
  - Chrome like `CollectionTrackListView` (hidden bar background, inline title, system back).
  - Heading: `.display` "Settings".
  - Removed: Done button, presentation detents and corner radius, glass background.
  - Sections: Plex, **Playback**, Downloads, Lyrics. Existing `section`/`label`/`choiceRow`
    helpers are kept.
  - Playback section:
    - Three `Chip`s (Off / Crossfade / Smart, `isSelected`) inside `Button`s, with a caption
      under them describing the chosen mode.
    - With Crossfade, a `Slider` (1…12, step 1) plus a monospaced-digit "6 s" label, tinted
      `textPrimary` (the tab view's tint is heart pink, which is reserved for favorites).
- **tvOS**: new `TVSettingsView.swift`, pushed from a new "Settings" item in the
  `TVFavoritesView` account menu. Change Server, Change Library and Sign Out stay in the menu.
  - Layout: tvOS margins and type, `AmbientBackground`.
  - Sections: Plex (current server and library as buttons that call `model.changeServer()` /
    `changeLibrary()`), Playback (mode chips; tvOS has no `Slider`, so duration chips
    2 / 4 / 6 / 8 / 10 / 12 s), Lyrics (LRCLIB toggle). There's no Downloads section because
    tvOS has no downloader.
  - Focusable buttons wrapping `Chip`; the focus look comes from the existing secondary button
    styles.
- Both screens: `onChange` of mode or duration → `engine.transitionSettingsChanged()`.

## Steps

### 1. Kit: loudness ramps and album position (commit when green)
- Fixture via `scripts/plex.sh "/library/metadata/10661?includeLoudnessRamps=1" track-loudness`
  (auto-redacted; check the output).
- `PlexTrackDTO` / `Track` album fields; DTO `Stream` with `streamType`, `startRamp`, `endRamp`;
  `LoudnessRamps` parsing; `PlexClient.loudnessRamps(for:)`.
- Tests (Swift Testing):
  - parse the fixture's ramps;
  - `quietIntro`/`quietOutro` for "Suave" (3.2 s / 7.5 s at −20 dB);
  - a malformed or missing ramp → nil;
  - the request carries `includeLoudnessRamps=1`;
  - `album-children.json` tracks decode `albumID` / `trackNumber` / `discNumber`;
  - an old manifest `Track` JSON without those keys still decodes.
- `scripts/test.sh apple`.

### 2. Kit: settings, planner, engine (commit when green)
- `AppSettings.transitionMode` / `crossfadeDuration`; `Transition`; `TransitionPlanner`;
  engine parameters, ramp cache and `transitionSettingsChanged()`.
- `AudioPlayer` protocol signature change. `AVQueueAudioPlayer` accepts and ignores the
  transition for now. `FakeAudioPlayer` records `lastTransition` (existing `Call` cases stay, so
  current tests don't change).
- Tests:
  - planner: off; crossfade (and capped on short tracks); smart album continuity (next track,
    next disc, out-of-order same album → crossfades); smart with ramps; smart fallback.
  - engine: preload passes the planned transition; the ramps fetch upgrades it only when the
    preloaded entry is unchanged; changing settings re-preloads.
  - settings persist round-trip.
- `scripts/test.sh apple`.

### 3. Kit: two-deck crossfading player (STOP: listen)
- Two decks in `AVQueueAudioPlayer` as designed. `LibrarySession` wiring.
- `LiveServerTests`: muted, two real tracks with a 2 s transition, seek to 5 s before the end →
  `playerDidAdvanceToNext` arrives about 2 s before the first item's end; with `nil` the
  gapless path still advances.
- `scripts/test.sh apple`, `scripts/test-live.sh`, `scripts/build.sh apple`. The user listens
  on device in each mode (temporarily set from defaults if the UI isn't in yet) and tunes the
  constants.

### 4. iOS: Settings screen (STOP: UI check)
- `SettingsView` as designed; delete `SettingsSheet`; update `FavoritesView`.
- `scripts/build.sh ios`; simulator screenshots of the screen in each mode.

### 5. tvOS: Settings screen (STOP: UI check)
- `TVSettingsView` and the menu item in `TVFavoritesView`.
- `scripts/build.sh tv`; simulator screenshot.

### 6. Docs
- `docs/plex-api/README.md`: loudness ramps row and the findings above.
- `docs/design.md`: replace the `SettingsSheet` entry (line ~234) with the pushed
  `SettingsView` / `TVSettingsView`, and describe the Playback section.
- `scripts/format.sh apple`, `scripts/test.sh apple`, `scripts/build.sh apple`.

## Critical files
- `apple/Packages/SonidoKit/Sources/SonidoKit/Playback/{AudioPlayer,AVQueueAudioPlayer,PlaybackEngine}.swift`
  (+ new `LoudnessRamps.swift`, `TransitionPlanner.swift`)
- `apple/Packages/SonidoKit/Sources/SonidoKit/Models/{Track,PlexDTO}.swift`,
  `Plex/PlexClient.swift`, `Settings/AppSettings.swift`
- `apple/Packages/SonidoKit/Tests/SonidoKitTests/Support/FakeAudioPlayer.swift`,
  `PlaybackEngineTests.swift`, `LiveServerTests.swift`
- `apple/Shared/LibrarySession.swift`
- `apple/Sonido/{SettingsSheet→SettingsView,FavoritesView}.swift`,
  `apple/SonidoTV/{TVSettingsView(new),TVFavoritesView}.swift`

## Verification
- Unit: `scripts/test.sh apple`. Live: `scripts/test-live.sh`. Builds: `scripts/build.sh apple`.
- By ear on device:
  - **Off**: an album still plays gapless.
  - **Crossfade 6 s**: two playlist tracks overlap for about 6 s with no dip in volume.
  - **Smart**: a playlist crossing artists fades where the outro gets quiet; an album played in
    order stays gapless.
  - In all modes: skipping cuts straight away, pausing mid-fade then resuming plays the new
    track, the lock screen and lyrics follow the new track, and the Plex dashboard shows the new
    track.
- Background: lock the screen during a crossfade; it completes.

## Risks
- **Ramp meaning is inferred**, not documented by Plex. The thresholds are named constants;
  tune them by ear in step 3.
- One extra detail request per track in smart mode (online only). Offline, downloads use the
  3 s fallback. Storing ramps in the download manifest is a possible follow-up.
- Two players double the buffering only during the overlap window. Without a transition the
  standby deck stays empty.
- The boundary observer depends on `AVPlayerItem.duration`; VBR files without the precise timing
  option might start the fade slightly off (the option is already set).
- Advancing at the start of the fade means the Plex "played" threshold (90%) sees the outgoing
  track at `duration − overlap`. That's fine for overlaps ≤ 10 % of the track; a 12 s crossfade
  on a sub-2-minute track might not count as played. Accepted.
