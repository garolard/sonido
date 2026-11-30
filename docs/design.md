# Sonido design language: "Ambient"

**The artwork becomes the room.** Every screen is lit by the colours of what's playing (or, on
tvOS, what's focused). The chrome stays quiet: off-white text, glass capsules, one accent that
only ever means "favorite". Sonido should feel native in how it behaves (gestures, focus engine,
Dynamic Type, materials) but never look like a stock Apple app.

Reference mockups (canvas, row "B+"): https://claude.ai/artifact/4StKmWoshzp9Qf2AWFfREU

## Principles

1. **Content is the colour.** No brand colour fills the UI. The background comes from the artwork.
   With no artwork, use `ground.fallback`.
2. **One accent, one meaning.** Heart pink is used only for favorites: the heart, the ring
   while it celebrates, the favorites tab. Never for generic CTAs.
3. **Round means playing.** Artwork is a circle when it's the current track (Now Playing, mini
   player, the playing row). Everywhere else it's a rounded square.
4. **Glass floats, nothing else.** Material is only for things over content: the mini player,
   the transport capsule, sheets, toasts. Cards and rows are never glass.
5. **Primary action is white.** The main action on a screen is a solid `text.primary` capsule with
   `ground` content (Play, Pause, Play radio). Secondary actions are `fill.subtle` capsules.
6. **Thumb zone.** Transport, the mini player, tabs and the screen's primary CTA live in the
   bottom third on iPhone.
7. **Never an empty screen.** Search shows your recent searches (saved when you pick a result).
   Empty favorites explain how to heart a track.
8. **Celebrate the heart.** Hearting a track is the app's peak moment and gets the strongest
   feedback (see Motion).

## Colour

### Fixed tokens

| Token | Value | Use |
|---|---|---|
| `ground.fallback` | `#0D1B24` | Background when there's no artwork palette |
| `text.primary` | `#F3F7F8` | Titles, primary text, icons, primary button fill |
| `text.secondary` | `text.primary` @ 85% | Artist lines, labels on glass |
| `text.tertiary` | `text.primary` @ 68% | Durations, metadata, inactive icons |
| `fill.subtle` | `text.primary` @ 12% | Secondary capsule buttons, chips, icon buttons |
| `fill.selected` | `text.primary` @ 16% | Selected tab, playing row, selected chip |
| `stroke.hairline` | `#FFFFFF` @ 12% | 1 pt border on glass and secondary capsules |
| `glass.tint` | `ground` @ 55–72% over `.ultraThinMaterial` | Mini player, transport, sheets |
| `heart` | `#FF8FA3` | Favorite accent on dark |
| `heart.soft` | `#FF8FA3` @ 18% fill, `#FFC2CD` text | Favorites chip |
| `heart.onLight` | `#D6336C` | Heart on light surfaces (toast) |
| `toast.surface` | `text.primary` @ 94% | Toast background; content uses `ground` |
| `unavailable` | row @ 40% | Offline, a track that isn't downloaded: the whole row fades and doesn't respond |

Secondary and tertiary text are opacities, not separate greys, so they pick up the room's tint.

### Ambient palette (derived per artwork)

SonidoKit extracts an `AmbientPalette` from each artwork: `dominant`, `secondary`, `deep`
(the darkest strong colour). It is cached with the artwork.

| Role | Derivation | Mockup example (teal art) |
|---|---|---|
| `ground` | `dominant` in OKLCH, L clamped to 0.16–0.20, chroma ≤ 0.05 | `#0D1B24` |
| `field.primary` | `dominant`, opacity 0.6–0.85 | `#0F6E68` |
| `field.secondary` | `secondary`, opacity 0.25–0.45 | `#F2B8A0` |
| `field.deep` | `deep`, opacity 0.9 | `#1B2A4A` |

Rendering: large, flat, hard-edged slanted slabs of the fields (composited opaque over `ground`),
sliding past each other in opposite directions (main shape ≈ 14 s per slide, eased, back and
forth, ~14% of the width each way). Every new track morphs the shapes into the next set
(slanted bands → rectangular blocks → triangles → wedges), springing over ≈ 1.4 s as the colours
crossfade. Think Zune, not lava lamp: no gradients, no blur. It is cheap on purpose, since
only the slabs' translation changes per frame, which matters on Apple TV. Palette changes animate
the slab colours in place. (The mockups predate this and show blurred circles.)

**Contrast guard:** `text.primary` must keep ≥ 4.5:1 against the lightest point of the background
and `text.tertiary` ≥ 4.5:1 against `ground`. If a palette fails, darken the fields until it
passes. Never lighten the text.

Shadows are tinted: use `ground` darkened (or `dominant` for glows), never pure black or grey.

## Typography

Two families, used in strict roles:
- **Syne ExtraBold (800):** display only (screen titles, the track title on Now Playing).
  Tracking −2%.
- **Inter Regular (400) / SemiBold (600):** everything else. No other weights.

Fonts are bundled (both SIL OFL) and use `Font.custom(_:size:relativeTo:)` so Dynamic Type
works. Numbers (times, counts) always use `.monospacedDigit()`.

| Token | iOS | tvOS | Family / weight | Relative to |
|---|---|---|---|---|
| `display` | 32 | 84 (Now Playing) / 72 (browse hero) | Syne 800 | `.largeTitle` |
| `title` | 17 | 28 | Inter 600 (400 for artist line) | `.headline` |
| `body` | 15 | 22 | Inter 600 for row titles, 400 otherwise | `.subheadline` |
| `caption` | 13 | 18 | Inter 400 / 600 | `.footnote` |

Only these sizes, max 4 per screen, no in-between values. tvOS ambient mode uses title 36 /
artist 22. Lyrics use the dedicated scale below.

## Spacing and layout

8-point grid: **4 · 8 · 12 · 16 · 24 · 32 · 48 · 64 · 80**. Nothing off-grid.

| Token | iOS | tvOS |
|---|---|---|
| Screen margin | 24 (list containers 16 + 8 row inset) | 80 horizontal, 48 top |
| Related gap (title → subtitle) | 4–8 | 8 |
| Group gap (block → block) | 24–32 | 48–72 |
| Row height | 64 | — |
| Tile gap | — | 40 |

Rule: if items inside a group are N apart, groups are at least 2N apart.

## Shape

| Token | Value |
|---|---|
| `radius.art.row` | 12 (48 pt art in rows) |
| `radius.art.tile` | 24 iOS / 28 tvOS |
| `radius.card` | 24 (mood tiles, info cards) |
| `radius.sheet` | 32 (top corners) |
| Capsules | Fully rounded: buttons, chips, mini player, transport, toast, tabs |
| Playing art | Circle |

## Sizes

| Element | iOS | tvOS |
|---|---|---|
| Min tap target | 44 × 44 | focus engine |
| Primary play/pause | 72 circle | — (remote) |
| Transport prev/next | 56 | — |
| Secondary icon button | 44–48 | — |
| Capsule button height | 48 (56 for the screen CTA) | 48 tabs |
| Chip height | 32 (36 tappable) | — |
| Toggle (`SonidoToggleStyle`) | 52 × 32 capsule | — |
| Mini player | 72 high, 56 art with 3 pt ring | — |
| Now Playing art | 272 circle inside a 320 ring (4 pt) | 380 circle inside a 440 ring (5 pt) |
| Row art | 48 | — |
| Browse tile | 2-col grid on iOS | 180, focused 220 |
| Search tiles | artist 104, album 140 | `Browse tile` |
| Artist / album header art | 128 / 192 | 240 / 320 |
| Tab bar | Floating, 64 × 44 capsules, icon only | Top capsule tabs, text |

## Elevation

| Token | Spec |
|---|---|
| `shadow.art` | y 32, blur 64, `ground` darkened, 55% |
| `shadow.float` | y 16, blur 40, `ground` darkened, 60% (mini player, toast) |
| `glow.primary` | y 8–12, blur 24–32, `dominant` @ 35–55% (primary CTA) |
| `glow.heart` | blur 48, spread 4, `heart` @ 55% (ring while celebrating) |
| `highlight.inner` | 1 pt top inner line, white @ 80% (primary and heart buttons) |
| tvOS focus | scale 1.0 → 1.22 (180 → 220), `shadow.art` + 4 pt `text.primary` @ 90% ring |

## Iconography

SF Symbols, semibold, rounded caps where a variant exists. `heart.fill` only for favorited
state. Icons are `text.primary` (active) or `text.tertiary` (inactive). Nothing coloured except
the heart.

## Motion

| Moment | Spec |
|---|---|
| Track change | Palette crossfades over 1.2 s, ease-in-out. Art morphs via `matchedGeometryEffect` |
| Heart (peak) | Button spring (response 0.35, damping 0.5) to 1.08×; 5 particles burst out (0.5 s); ring turns `heart` + `glow.heart` for 1.5 s; toast "Favorite #N · synced to Plex" with Undo, 3 s; success haptic |
| Mini player → Now Playing | Art grows from 56 circle to 272 circle (matched geometry) |
| Ring progress | Continuous, linear, no easing |
| tvOS focus | System focus spring; background re-tints to the focused tile's palette over 0.6 s |
| tvOS ambient mode | After 30 s idle the chrome fades out (0.8 s), leaving only art, title and a progress line. Any remote input brings it back |
| Reduce Motion | No particles, no drift, no art morph; palettes crossfade only |

## Lyrics

- **iOS.** The white lyrics button sits to the left of Up Next when the playing track has lyrics. The full-screen view has a compact track header with circular art and a close
  button. The bottom glass transport shows elapsed and remaining time, previous, play/pause, and next.
- **tvOS.** A lyrics control opens the split view. The playing record and progress ring sit on
  the left, with the lyrics on the right. Press up or down to browse timed lines and Select to
  play from the highlighted line. Back returns to Now Playing. Ambient mode uses the same layout
  when lyrics are available and keeps the usual artwork layout for tracks without lyrics.
- **Type.** Inter SemiBold at 32 pt on iOS and 46 pt on the 720 pt tvOS artboard. Backing vocals
  and plain lyrics use 20 pt on iOS and 28 pt on the tvOS artboard. The tvOS layout scales to
  the viewport, and the type follows Dynamic Type.
- **Timing.** The active line sits around the upper third. Sung words are white, the current
  word fills left to right, and upcoming words remain at 38% opacity. Line-synced lyrics
  highlight the whole line. Backing vocals keep their parentheses and use the smaller type,
  underneath the lead when their timing overlaps. Instrumental gaps fill three breathing dots.
  Plain lyrics scroll with an unsynced note.
- **Source.** Lyrics from LRCLIB end with a tertiary caption, "Lyrics from LRCLIB". Plex lyrics
  (sidecar files, Plex Pass) carry no note.
- **Motion and access.** Following the song, the column jumps to the new line and every row
  springs back into place on `Motion.lyricsSpring`, each `Motion.lyricsStagger` later than the
  one above (from the line just sung, over `Motion.lyricsCascade` lines), so lines slide one after
  another. Emphasis changes follow the same cascade. Manual browsing sharpens the
  text, and auto-follow resumes after three seconds. With Reduce Motion, the scroll position
  updates immediately, lyric emphasis fades, and the active line and dots stay at a steady size.
  VoiceOver exposes each line and announces the current line only while VoiceOver focus is on
  the lyrics.

## Components (names to use in code)

`AmbientBackground` · `ArtworkView(shape: .round | .rounded)` · `ProgressRing` ·
`MiniPlayer` · `TransportCapsule` · `PrimaryCapsuleButton` · `SecondaryCapsuleButton` ·
`Chip` · `TrackRow(accessory: .duration | .heart)` · `Toast` · `MoodTile` · `GlassSheet` ·
`TVFocusTile` (tracks, artists, albums, playlists) · `Tile` (iOS shelves and grids, optional
"Smart" badge) · `CatalogListView` (see-all lists: a plain `List` restyled to the room, the only
way to get the system A–Z index; white index, never pink) · `TVShelf` + `TVSeeAllTile` (tvOS rows).
Screens: `LibraryView` (shelves: Recently added, Playlists, Artists, Albums, All tracks),
`PlaylistView`, `ArtistListView`, `AlbumListView`, `AllTracksView`, `PlaylistGridView`,
`SearchView`, `ArtistView`, `AlbumView` and their `TV…` counterparts (`TVGrid` for see-all).
Library lists play from the tapped track; Search plays only the tapped track.
Search results run Tracks, Playlists, Artists, Albums, then **Labels**: record labels matching the
query, each a label-name heading and a row of its album tiles (tvOS: one shelf per label), opening
the album screen. Labels are online only.
Queue: `UpNextCapsule` (under the transport on iOS Now Playing: next track, opens the queue) ·
`UpNextSheet` (now playing, Shuffle/Repeat capsules white when on, "Up next from …" with Clear,
restyled `List` rows: tap to jump, long-press drag to reorder, swipe to remove; glass over the
room) · `QueueMenuItems` (Play Next / Add to Queue in every long-press menu and the "…" menu of
whole lists, confirmed by a toast) · tvOS: the Up Next row sits just below Now Playing's first
screen (press down), `tvTrackMenu` for long-press. "Playing from …" names the queue's source.
Offline (iOS only): `DownloadButton` is an icon capsule after Play / Shuffle (before "…") on
Favorites, playlists and albums, never on artists or search. It shows `arrow.down`, then a thin
`ProgressRing` that fills with bytes received (with `wifi.slash` inside while downloads wait for
Wi-Fi), then `checkmark`. Tapping a pinned one asks "Remove Download?" with its size. It's white,
never pink. `DownloadedMark` is a small tertiary `arrow.down.circle.fill` before a row's
duration. While the server is away, an "Offline · 312 downloaded tracks" caption replaces
Favorites' count line and sits above "Library", and tracks that aren't downloaded fade
(`unavailable`). The heart toast then says "will sync to Plex". `PlayShuffleButtons` tightens its
capsules, then drops their icons, rather than wrap a label onto two lines.
`ServerSetupView` / `TVServerSetupView` (after sign-in, and from Settings / the tvOS account menu
with Cancel) choose a server, then a music library, over the fallback room: a display title, then
rows in a token card (iOS) or full-width capsules (tvOS) with a `server.rack` /
`music.note.house` icon tile, the name, a tertiary detail ("Your server · Online", "Shared by
friend-user · Last seen 3 days ago"), and a spinner while connecting, a checkmark on the current
choice or a chevron. Switching libraries on the same server while Favorites is downloaded asks
first ("Change Library?").
`SettingsView` (iOS, account menu › Settings) is a pushed screen over `AmbientBackground` with a
display title and token-built cards, not a `Form`: Plex (Server and Library rows that open
`ServerSetupView`), Playback (Off / Crossfade / Smart as `Chip`s with the chosen mode explained
underneath; with Crossfade, a 1–12 s `Slider` tinted `textPrimary`, never heart pink), Downloads
("Download over cellular" `SonidoToggleStyle` switch, storage used, Remove All Downloads) and
Lyrics (the LRCLIB switch). `TVSettingsView` (tvOS account menu › Settings) has the same
sections, minus Downloads, as rows of secondary capsule buttons (focus turns them white; the
current choice carries a checkmark); the crossfade length is picked from 2 / 4 / 6 / 8 / 10 / 12 s.

## Where it lives

- **SonidoKit (UI-free):** `RGBA`, OKLab maths, contrast, `AmbientPalette` and its extraction
  from artwork (CoreGraphics), `PaletteStore` (cache).
- **SonidoDesign (SwiftUI, no UIKit):** fonts and their registration, every token
  (`SonidoColor`, `Font.sonido`, `Spacing`, `Radius`, `Sizes`, `Elevation`, `Motion`, `LyricsStyle`),
  `AmbientTint`, `AmbientBackground` and the components. Both apps link it.
- **App targets:** screens only, built from SonidoDesign. Platform-only pieces (`TVFocusTile`,
  the AirPlay picker) stay in their app target.
