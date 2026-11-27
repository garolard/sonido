# Plan: design-system

> `/plan` output. `/generate` turns this into `implementation.md` with STOP & COMMIT markers at the
> end of each step below.

## Context

Sonido's design language "Ambient" is specified in `docs/design.md` (tokens, components, motion)
and summarised in `CLAUDE.md`. Mockups: https://claude.ai/artifact/4StKmWoshzp9Qf2AWFfREU (row B+).
This plan builds that system as code and restyles the screens that already exist. It adds no
new features.

Decisions already made with the user:
- **A separate `SonidoDesign` target in the same package**, shared by iOS and tvOS. It may import
  SwiftUI. SonidoKit stays UI-free.
- **Bundle Syne and Inter** (both SIL OFL) in the package.

Current state (commit `2589661`):
- `Packages/SonidoKit`: a single target. `ArtworkLoader` returns `CGImage` for `.small/.medium/.large`.
- `Shared/` (compiled into both apps): `ArtworkView` (rounded square with a placeholder, loader
  read from the environment), `AppModel`, `Formatting`, `NowPlayingArtworkBridge`.
- iOS: `MainView` (system `TabView` + `.tabViewBottomAccessory` mini player + zoom sheet),
  `FavoritesView` (system `List`, `TrackRow`, `HeartButton`), `NowPlayingView` (blurred-artwork
  backdrop, system `Slider`), `SignInView`.
- tvOS: `TVFavoritesView` (sidebar + `List`), `TVNowPlayingView` (fades to an ambient look after
  10 s idle), `TVSignInView`.

Out of scope: Search, Library, Radio, the Up Next sheet, a custom tab bar (see open questions).

## Architecture

```
Packages/SonidoKit/
├── Sources/SonidoKit/           (UI-free, unchanged rules)
│   └── Ambient/
│       ├── OKLab.swift          sRGB ⇄ OKLab/OKLCH, relative luminance, contrast ratio
│       ├── AmbientPalette.swift dominant / secondary / deep + derived ground and fields (plain RGBA)
│       ├── PaletteExtractor.swift  CGImage → AmbientPalette (downsample + k-means in OKLab)
│       └── PaletteStore.swift   actor: artwork path → palette, memory cache, shares in-flight work
└── Sources/SonidoDesign/        (NEW: SwiftUI, no UIKit, builds on macOS too)
    ├── Fonts/                   Syne, Inter (.ttf) + OFL.txt; FontRegistry (CTFontManager)
    ├── Tokens/                  SonidoColor, SonidoFont (type scale per platform), Spacing,
    │                            Radius, Sizes, Elevation, Motion
    ├── Ambient/                 AmbientBackground (MeshGradient), AmbientTint (environment +
    │                            crossfade), Color(RGBA) bridge
    └── Components/              ArtworkView (moved from Shared, shape: .round/.rounded),
                                 ProgressRing, PrimaryCapsuleButtonStyle,
                                 SecondaryCapsuleButtonStyle, Chip, GlassCapsule modifier,
                                 HeartButton (+ celebration), Toast + .toastHost()
```

Dependency direction: `SonidoDesign → SonidoKit`. App targets link both. View modules read tokens
only (no literal colours, sizes or fonts in views).

## Steps

### 1. Package target, fonts and wiring
- `Package.swift`: add product + target `SonidoDesign` (depends on `SonidoKit`,
  `resources: [.process("Fonts")]`) and a `SonidoDesignTests` test target.
- Fonts: get the variable TTFs from the google/fonts repo (`ofl/syne/Syne[wght].ttf`,
  `ofl/inter/Inter[opsz,wght].ttf`) and their `OFL.txt` into `Sources/SonidoDesign/Fonts/`.
  **Check** that `Font.custom("Inter", size:relativeTo:).weight(.semibold)` picks the variable
  weight on iOS/tvOS 27. If it doesn't, switch to the static Regular/SemiBold/ExtraBold files.
- `FontRegistry.registerBundledFonts()`: `CTFontManagerRegisterFontURLs` over the `.ttf`s in
  `Bundle.module`. Idempotent. Called once from `SonidoApp`/`SonidoTVApp` `init`. (`UIAppFonts`
  can't see package bundles.)
- `project.xcproj`: add a `SonidoDesign` entry to `package-product-members` on both targets, run
  `xcprojformatter`, check that it survived.
- Docs: in `CLAUDE.md`, add `SonidoDesign` to the Layout table and add the architecture rule
  "SonidoDesign: SwiftUI design system, no UIKit, must build on macOS, no app state". In
  `docs/design.md` "Where it lives": tokens and components in SonidoDesign, palette extraction in
  SonidoKit.
- Test: a font registration test (the families resolve via `CTFontCreateWithName` on macOS).
  Run `scripts/test.sh` and `scripts/build.sh all`.
- Commit.

### 2. Tokens (SonidoDesign)
- `SonidoColor`: every fixed token from `docs/design.md` (text.primary/secondary/tertiary as
  opacities, fill.subtle/selected, stroke.hairline, heart, heart.soft, heart.onLight,
  toast.surface, ground.fallback).
- `SonidoFont`: `display`, `title`, `body`, `caption`, each a `Font.custom(…, relativeTo:)`.
  The iOS/tvOS sizes are chosen in this one file (the only `#if os(tvOS)` in the target), plus
  `displayHero` (tvOS 72) and `ambientTitle` (tvOS 36). Titles get Syne with −2% tracking via a
  `.sonidoDisplay()` modifier.
- `Spacing` (4…80), `Radius` (artRow 12, artTile 24/28, card 24, sheet 32), `Sizes` (tap 44, row
  64, rowArt 48, miniPlayer 72, play 72, transport 56, capsule 48/56, chip 32), `Elevation`
  (art, float, glow.primary, glow.heart as view modifiers that take a tint), `Motion` (tint 1.2 s,
  focus tint 0.6 s, heart spring, ambient idle 30 s, chrome fade 0.8 s).
- Tests: every `Spacing` value is a multiple of 4; the text opacities give ≥ 4.5:1 on
  `ground.fallback` (uses the SonidoKit contrast helper from step 3, so write those tests with step 3).
- Commit.

### 3. Ambient palette (SonidoKit)
- `RGBA` (Sendable, Hashable, 0…1 doubles) and an `OKLab`/`OKLCH` conversion. `contrastRatio(a, b)`
  uses WCAG relative luminance.
- `PaletteExtractor.extract(from: CGImage) -> AmbientPalette`:
  1. Draw into a 32×32 sRGB `CGContext` (no alpha).
  2. k-means (k = 5, fixed seed so it's deterministic, 8 iterations) in OKLab.
  3. `dominant` = the largest cluster with chroma ≥ 0.03 (else the largest).
     `secondary` = the cluster farthest in hue/lightness from dominant with ≥ 8% of pixels.
     `deep` = the darkest cluster with chroma ≥ 0.02.
  4. Derive `ground` (dominant, L clamped to 0.16–0.20, chroma ≤ 0.05) and the field colours and
     opacities from the table in `docs/design.md`.
  5. Contrast guard: estimate the lightest background point (ground blended with fields at their
     opacities). While `text.primary` < 4.5:1 or `text.tertiary` < 4.5:1 on ground, lower the
     field lightness.
- `AmbientPalette.fallback` (teal mockup values, ground `#0D1B24`).
- `PaletteStore` (actor): `palette(for path: String?) async -> AmbientPalette`. Uses
  `ArtworkLoader.image(path:size: .small)`, keeps up to 300 palettes in memory, shares in-flight
  work for the same path.
- Tests (synthetic `CGImage`s built in the test, not fixtures: these aren't server responses):
  solid colour → dominant ≈ that colour; two-tone 70/30 → dominant/secondary are correct;
  black/white → falls back gracefully (no NaN, ground stays dark); a very bright yellow cover
  still passes the contrast guard; same image → same palette (deterministic); `PaletteStore`
  shares concurrent calls (counting stub loader).
- Commit.

### 4. Ambient rendering and components (SonidoDesign)
- `Color(_ rgba: RGBA)` bridge.
- `AmbientTint` (`@Observable @MainActor`): `palette`, `set(path:)` resolves through `PaletteStore`
  and swaps with `Motion.tint`. Exposed through `.environment`. One per screen context: the app
  root follows `engine.currentTrack`, tvOS browse follows focus.
- `AmbientBackground`: `ground` + a 3×3 `MeshGradient` placing `field.primary`/`secondary`/`deep` at
  off-centre points. `TimelineView(.animation)` drifts the inner points (~20 s cycle). Static
  when `accessibilityReduceMotion` is on. Palette changes animate (mesh colours interpolate).
- `ArtworkView` moves from `Shared/` to SonidoDesign (public, with the `artworkLoader`
  environment key). New `shape: .round | .rounded(Radius)`, transitions animated so
  `matchedGeometryEffect` can morph round ⇄ square. The placeholder uses tokens.
- `ProgressRing(progress:, lineWidth:, tint:)`: background track at 18%, round cap, linear.
- Button styles: `PrimaryCapsuleButtonStyle` (white fill, ground content, inner highlight,
  `glow.primary` in the palette's dominant colour, pressed scale 0.96) and
  `SecondaryCapsuleButtonStyle` (fill.subtle + hairline). `Chip` (32 high, optional icon, selected
  state, heart variant). `.glassCapsule()` = `.ultraThinMaterial` + ground tint + hairline +
  `Elevation.float`.
- `HeartButton(isFavorite:, action:)`: on unfavorited → favorited it pops (spring to 1.08), bursts
  5 particles (Canvas, 0.5 s), plays `.sensoryFeedback(.success)`, and posts a celebration
  through the environment so the screen's `ProgressRing` can glow pink for 1.5 s. Reduce Motion:
  no particles or scale.
- `Toast` + `.toastHost()` modifier: a capsule at the bottom, toast.surface, auto-dismiss after
  3 s, optional action (Undo). Uses `role`/`accessibilityAddTraits(.updatesFrequently)` and
  posts a VoiceOver announcement.
- `#Preview`s for each component against 3 palettes (teal, plum, bright yellow).
- Tests: `AmbientTint` swaps the palette after `set(path:)` (stub store). Everything else is visual.
- Commit.

### 5. iOS restyle
- `SonidoApp`: register fonts. The root sets `.preferredColorScheme(.dark)`, owns an `AmbientTint`
  that follows `engine.currentTrack?.artworkPath` and injects it.
- `MainView`: keep the system `TabView` + `.tabViewBottomAccessory` (resolved decision 1). Every
  tab's content sits on `AmbientBackground`. Tab tint = `heart` for Favorites.
- `MiniPlayer`: round art inside a 3 pt `ProgressRing`, title/artist in `body`/`caption`, glyphs
  from tokens. Keep the zoom transition source.
- `FavoritesView`: `ScrollView` + `LazyVStack` (or a `List` with `.listStyle(.plain)`, hidden
  scroll background and custom rows, whichever keeps swipe-to-unheart; decide in `/generate`).
  Caption line ("N favorites"), display title, Play (primary) + Shuffle (secondary) capsules,
  "Recently hearted" section label, `TrackRow` restyled (48 art radius 12; the playing row gets
  round art, fill.selected and an animated bars symbol). Empty state: copy + "heart a track from
  Now Playing" hint. The error state uses tokens.
- `NowPlayingView`: `AmbientBackground` replaces `ArtworkBackdrop`. 272 round art inside a 320
  `ProgressRing` (4 pt) with a spindle dot. The ring is display only. Seeking uses a thin linear
  scrubber under the title (resolved decision 2). Display title + heart (`HeartButton`) on one
  row, times in `caption` with monospaced digits, transport in `.glassCapsule()` (shuffle · prev ·
  72 play/pause · next · repeat), AirPlay picker as a 44 secondary icon. The heart celebration
  shows the toast "Favorite #N · synced to Plex" with Undo (calls `toggleFavorite` again).
- `SignInView`: `AmbientBackground(.fallback)`, display title, code in `display` with monospaced
  digits, primary capsule "Open plex.tv/link".
- Verify on the iPhone simulator with screenshots against the mockups (B2-Home, B-NowPlaying,
  B2-Hearted).
- Commit.

### 6. tvOS restyle
- `SonidoTVApp`: register fonts and add the root `AmbientTint` (same as iOS).
- `TVFavoritesView`: top capsule tabs area (Favorites only for now), now-playing pill top right
  (round 40 art + bars), hero block (caption "N favorites", `displayHero` title of the
  **focused** track, artist · album line, hint "Press to play · hold for options"), then a
  horizontal `LazyHStack` of `TVFocusTile`s (180 → 220 focused, radius 28, `Elevation.art` + 4 pt
  ring). A browse-local `AmbientTint` follows the focused tile (`Motion.focusTint`). Play/Shuffle
  stay as the first two focusable capsules. The context menu (favorite toggle) stays.
- `TVFocusTile` lives in `SonidoTV/` (tvOS-only).
- `TVNowPlayingView`: `AmbientBackground`, 380 round art inside a 440 ring (5 pt), display 84 title,
  artist 28, times 22, up-next pill. Ambient mode: idle delay → `Motion.ambientIdle` (30 s),
  chrome fades, art centred, `ambientTitle` + progress line bottom (matches B2-TVAmbient). The
  existing remote handling is kept.
- `TVSignInView`: same treatment as iOS at tvOS sizes.
- Verify on the tvOS simulator with screenshots (B2-TVFavorites, B-TV, B2-TVAmbient).
- Commit.

## Verification
- `scripts/test.sh`: palette extraction, contrast guard, PaletteStore sharing, AmbientTint,
  token invariants, and font registration all pass. Existing tests still pass.
- `scripts/build.sh all`: no warnings under Swift 6 strict concurrency. `swift build` on macOS
  builds `SonidoDesign` (proves no UIKit crept in).
- `grep` the app targets for `Color(red:`, `.font(.system(`, `Color.black`, `.padding(<literal>)`.
  Only token usages should remain.
- Simulators: screenshots of each restyled screen next to its mockup. Check with real artwork
  from the dev server: at least one very bright and one near-black cover, to see the contrast
  guard work.
- Accessibility: largest Dynamic Type size on Favorites and Now Playing (no clipping of the
  display title; rows grow), VoiceOver labels on every icon button, Reduce Motion (no drift,
  no particles).

## Risks to watch
- **Variable fonts + `Font.custom` weight selection** may not map `.semibold` → wght 600.
  Fall back to static instances (step 1 check).
- **MeshGradient cost** on Apple TV running for hours: keep the `TimelineView` cadence low
  (e.g. `.periodic(by: 1/30)`), pause the drift when the scene is not active.
- **Palette extraction on the main thread**: it must stay inside `PaletteStore` (actor). Only the
  final `RGBA` values cross to the UI.
- **System `TabView` look** may clash with the ambient background (Liquid Glass tab bar). That's
  acceptable until Search and Library land (resolved decision 1).
- **One-row tvOS Favorites** may hide too much of the list from the couch. Check it on a real
  Apple TV (resolved decision 3).

## Resolved decisions
1. **Tab bar:** keep the system `TabView` + bottom accessory. Revisit custom capsule tabs when
   Search and Library land.
2. **Scrubbing:** the ring on Now Playing is **display only**. Seeking uses a thin linear scrubber
   under the title (custom-styled with tokens: 4 pt track, `text.primary` fill, thumb grows while
   dragging). Ring scrubbing may be revisited later.
3. **tvOS Favorites:** a single horizontal tile row. Re-evaluate after testing on a real Apple TV.
