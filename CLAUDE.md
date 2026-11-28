# Sonido

The best iOS + tvOS music client for Plex. **Music only**: never add movies, TV shows, photos,
Live TV or any other non-music Plex feature, not even "for completeness".

Product vision and priorities: `docs/vision.md`. Plex API notes: `docs/plex-api/README.md`.

## Layout

| Path | What |
|---|---|
| `apple/Sonido.xcodeproj` | Xcode project for both Apple apps. |
| `apple/Sonido/` | iOS/iPadOS app target. Thin SwiftUI layer only. |
| `apple/SonidoTV/` | tvOS app target. Thin SwiftUI layer, focus-engine-first UX. |
| `apple/Shared/` | App-layer code compiled into both Apple targets. |
| `apple/Config/` | `AppInfo.plist`, AltStore source template. |
| `apple/Packages/SonidoKit/` | Local Swift package. `SonidoKit` target: Plex client, models, playback, cache, palette extraction; all logic lives here. `SonidoDesign` target: the SwiftUI design system (tokens, fonts, components). |
| `android/` | Android + Android TV port (Gradle, Kotlin/Compose): `core` (UI-free, = SonidoKit), `design` (= SonidoDesign), `app`, `tv`. See `android/README.md`. |
| `Config/` | Cross-platform dev config: `Secrets.example.env`, fixture redaction map. |
| `docs/` | Vision, API notes, design language (`docs/design.md`). |
| `plans/{feature}/` | `/plan` → `plan.md`, `/generate` → `implementation.md`. |
| `scripts/` | Build/test/format/Plex helpers (below); `scripts/apple/` holds Apple-only release scripts. |

## Commands

```bash
scripts/build.sh [ios|tv|apple|android|all]   # simulator builds, no signing, trimmed output
scripts/test.sh [apple|android|all] [args]     # apple: SonidoKit via `swift test` on macOS (fast)
scripts/test-live.sh            # read-only live tests against plex.tv + dev server (dev.env)
scripts/format.sh [apple|android|all]          # swift-format + canonicalise project.xcproj
scripts/plex.sh <path> [name]   # GET against dev Plex server (dev.env); name → saves test fixture
```

`all` (the default) covers every platform that exists; Android joins once `android/gradlew` does.
Run `scripts/test.sh apple` after SonidoKit changes and `scripts/build.sh apple` after app/project changes.

## Architecture rules

- **SonidoKit is UI-free**: no `SwiftUI`/`UIKit` imports. It must build and test on macOS.
- **SonidoDesign** is the shared SwiftUI design system: tokens, fonts, `AmbientBackground` and
  components. SwiftUI only, no UIKit (it builds on macOS), no app state or Plex calls.
- App targets hold views and view state only. Shared view logic belongs in SonidoKit
  (`@Observable` models are fine there via `Observation`).
- iOS and tvOS get separate views. Don't scatter `#if os(tvOS)` through shared views;
  if two screens diverge, make two screens.
- Swift 6 language mode, strict concurrency. App targets default to `MainActor` isolation;
  SonidoKit does not. Networking/decoding off the main actor, use `actor`s for shared mutable state.
- No third-party dependencies without asking first.
- Tests use Swift Testing (`import Testing`, `@Test`, `#expect`), not XCTest.
- Android mirrors these rules: `:core` has no Android/Compose imports and tests on the JVM
  (JUnit Jupiter, same test names as the Swift tests); `:design` is Compose only; `app`/`tv` are
  separate screens. Material 3 Expressive supplies structure and motion only: no dynamic colour,
  the colour scheme is mapped from the Ambient tokens.
- Decode against **real** fixtures captured from the server (`scripts/plex.sh`), not handwritten JSON.

## Design language: "Ambient"

Full spec and token tables: `docs/design.md`. Read it before building or changing any view.
Non-negotiables:

- **The artwork is the room.** Backgrounds come from an `AmbientPalette` extracted from the current
  artwork (tvOS browse: the focused item), rendered as slow-sliding flat geometric slabs over a dark `ground`.
  Fallback ground `#0D1B24`. No brand colour fills, no stock system look (no default `List`/`Form`
  styling, no plain grouped backgrounds).
- **Colour:** text `#F3F7F8` at 100 / 85 / 68% opacity (primary / secondary / tertiary). Fills are
  that white at 12% (subtle) and 16% (selected). Hairlines are white at 12%. The only accent is heart
  pink `#FF8FA3`, used **only** for favorites. Keep text ≥ 4.5:1: darken the palette, never the text.
- **Type:** Syne ExtraBold for display only, Inter Regular/SemiBold for everything else. Sizes
  iOS 32/17/15/13, tvOS 84(72)/28/22/18 via `Font.custom(_:size:relativeTo:)`. Times and counts
  use `.monospacedDigit()`.
- **Spacing:** 8-pt grid (4, 8, 12, 16, 24, 32, 48, 64, 80). iOS margin 24, tvOS margin 80.
- **Shape:** artwork that is playing is a **circle**, other artwork is a rounded square (12 in rows,
  24 tiles, 28 tvOS). Controls, chips, mini player and tabs are capsules. Sheets 32.
- **Hierarchy:** the primary action is a white capsule with dark content. Secondary actions are
  12% capsules. Glass (`.ultraThinMaterial`) only on floating layers: mini player, transport, sheets,
  toasts.
- **Shadows** are tinted from the palette, never black/grey. Tap targets ≥ 44 pt. SF Symbols,
  semibold.
- **Hearting a track is the peak moment:** spring pop, particles, pink ring glow, toast with Undo,
  haptic. Respect Reduce Motion.
- Never hardcode colours, sizes or fonts in views: use the tokens and components from
  `SonidoDesign`. Use the component names from `docs/design.md` (`AmbientBackground`,
  `ArtworkView`, `ProgressRing`, `MiniPlayer`, `TrackRow`, …).

## Secrets

- Plex URL/token live in `dev.env` at repo root (gitignored; template `Config/Secrets.example.env`).
- Never commit tokens, never write them into source, fixtures or docs. `plex.sh` redacts them in fixtures.
- **The repo is public.** Fixtures go through `scripts/redact-fixture.py` (token, machine ids, UUIDs,
  server name, other users, public/LAN IPs, media file paths). Real→fake pairs are kept in the
  gitignored `Config/fixture-redactions.local.txt` so fakes stay consistent across fixtures.

## Xcode project file (Xcode 27 text format)

`apple/Sonido.xcodeproj/project.xcproj` is a JSON-like text file. Paths in it are relative to `apple/`.
Edit it directly, then run `xcrun xcprojformatter --update apple/Sonido.xcodeproj`. The formatter **silently drops unknown keys**,
so check your change survived it. Verified shapes:

- Folder synced into a target: `{ "kind": "folder", "path": "X", "target-membership": [ "Target" ] }` in `files`.
- Local package (top level): `"packages": [ { "kind": "local", "path": "Packages/SonidoKit" } ]`.
- Link a package product (per target):
  `"package-product-members": [ { "product-name": "SonidoKit", "build-phase": { "build-phase": "frameworks" } } ]`.
- Remote packages use `"kind": "remote"` and require a `"repository"` key.

## Platform

- Deployment target iOS/tvOS 27.2, Xcode 27.2, Swift 6.4.
- Background audio (`UIBackgroundModes = audio`) is enabled on both targets.
