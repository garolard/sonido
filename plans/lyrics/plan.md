# Plan: lyrics

> `/plan → /generate → /implement`. `/generate` turns this into `implementation.md` with a
> STOP & COMMIT marker at the end of each step below.

## Context

Lyrics is the next roadmap item after Up Next. For the user it's a signature feature: synced
lyrics that look and move like Apple Music's. Few tracks have lyrics today; the user is adding
`.lrc` files (e.g. with LRCGET from LRCLIB, or hand-made enhanced LRC like the Student Discount
test file). Mockups: design canvas, section "Lyrics — synced, word by word, Apple Music-grade".

Decisions made with the user:
1. **Look as mocked** (Inter SemiBold, current line full white with word fill, other lines dimmed
   and blurred by distance, backing vocals smaller); revisit after a real-device test.
2. **Now Playing stays clean.** Lyrics only appear when the user opens them (iOS: a white lyrics
   button left of the Up next capsule).
3. **Apple TV:** a lyrics button in the controls, and ambient mode shows lyrics automatically when
   the track has them.
4. **Behaves like Apple Music:** tap a line to play from there; scrolling by hand pauses
   auto-follow, which resumes after a few seconds.
5. **Apple's spring for every movement:** lines slide to the next one on a spring (nearby lines
   follow with a slight stagger), never jump.

## API findings (verified live, read-only)

- A sidecar `.lrc` next to the audio appears, after a metadata refresh, as a `Stream` with
  `streamType 4`, `codec lrc`, `provider com.plexapp.agents.localmedia`, `key /library/streams/{id}`
  on the track's `Media[].Part[]` (`GET /library/metadata/{id}`). Plain-text lyrics are `codec txt`.
- `GET /library/streams/{id}` **without** an Accept header returns the file byte-identical
  (enhanced word tags intact). It's labelled `text/html`: read it as UTF-8 regardless.
- With `Accept: application/json` Plex parses lines but leaves `<mm:ss.mmm>` word tags inside the
  text and truncates times by ~10 ms. **Don't use it.**
- The library has "Prefer local metadata" and "Find Lyrics" on (Plex Pass lyrics may also appear as
  `codec txt`/`lrc` streams from another provider; handled the same way).

## LRC support (parser, SonidoKit, pure)

- Line timestamps `[mm:ss.xx]` and `[mm:ss.xxx]` (centiseconds or milliseconds), several per line
  (`[00:12.00][01:05.00]chorus` repeats a line), `[offset:±ms]`, metadata tags ignored
  (`[ti:]`, `[ar:]`, `[length:]`, `[re:]`, `[ve:]`, `[la:]`).
- Enhanced word tags `<mm:ss.xxx>word`, with a trailing tag marking the line's end.
- An empty timed line = an instrumental gap (dots) until the next line.
- A line wholly in parentheses `(…)` = backing vocal: attached under the previous main line when
  it overlaps it, otherwise its own small line.
- No timestamps at all (or `codec txt`) = plain lyrics.
- Result: `Lyrics { kind: .wordSynced | .lineSynced | .plain, lines: [LyricLine] }`,
  `LyricLine { start, end, text, words: [LyricWord(start, text)], backing: [LyricLine], isGap }`.
- **Word fill timing:** a word fills from its start to the next word's start (or the line's end),
  capped at ~1.5 s so a pause isn't stretched. The test file's per-word end times are unreliable
  (96 of 386 words under 60 ms), so ends aren't used.
- Fixture: the Student Discount LRC (the user's own track; real, enhanced, with gaps), plus small
  real-shaped LRCs for centiseconds, repeated timestamps and plain text.

## Timing

- The engine reports elapsed time every 0.5 s: too coarse for word fill. Add
  `AudioPlayer.currentTime` (AVPlayer's `currentTime()`), and the lyrics view drives a
  `TimelineView(.animation)` that reads it each frame while visible. Nothing runs when lyrics are
  closed.
- `LyricsTimeline.position(at: t)` → current line index, current word index and its fill progress,
  gap progress. Pure and tested.

## Architecture

```
SonidoKit
├── Lyrics/   LRCParser · Lyrics, LyricLine, LyricWord · LyricsTimeline
├── Plex/     PlexClient.lyrics(for: Track) (detail → lyrics stream → raw file)
├── Library/  LyricsStore (@Observable): lyrics for the current track, cached per track id,
│             prefetched on track change; state none / loading / loaded / failed
└── Playback/ AudioPlayer.currentTime, PlaybackEngine.currentTime
SonidoDesign  Tokens only (the views differ per platform): Motion.lyricsSpring,
              Motion.lyricsStagger, the lyrics type sizes
Sonido/       LyricsView (iOS) · Now Playing lyrics button
SonidoTV/     TVLyricsView · lyrics control · ambient mode shows lyrics
```

**Lyrics view (both platforms):**
- Lines laid out in a column whose vertical offset puts the current line at about a third of the
  height; changing line animates the offset with `Motion.lyricsSpring` (Apple-like, ~0.6 s, light
  damping), each line's own offset delayed by `distance × lyricsStagger` for the cascade.
- Opacity and blur by distance from the current line (current 1.0/0; ±1 0.38/0.6; ±2 0.3/1.2…);
  the current line scales up slightly.
- Word fill: each word drawn twice (dim + bright masked to the fill progress), so the fill moves
  smoothly inside a word. Line-synced lyrics light the whole line.
- Gap: three dots that fill over the gap and breathe.
- Manual scroll (drag) shows every line sharp and pauses auto-follow; 3 s after the last touch it
  springs back to the current line. Tapping a line seeks to its start.
- Reduce Motion: no stagger, no scale, a quick crossfade between lines instead of the spring.
- VoiceOver: the lyrics are a list of lines; the current line is announced as it changes only
  while VoiceOver focus is on the lyrics.

## Steps

### 1. Kit: LRC parser, model, timeline
- Parser and timeline with tests on the real fixture (61 lines, 386 words, gaps), centiseconds,
  repeated timestamps, offsets, parentheses backing, plain text, malformed lines skipped.

### 2. Kit: fetching lyrics and precise time
- `PlexClient.lyrics(for:)` (fixture: the track detail with its lyrics stream; the raw LRC),
  `LyricsStore` (cache, prefetch on track change, no-lyrics state), `currentTime` on the player
  and engine.

### 3. iOS: lyrics view
- Lyrics button on Now Playing (hidden when the track has no lyrics), `LyricsView` with header and
  compact transport as mocked, spring scroll with stagger, word fill, gaps, manual scroll and tap
  to seek, plain-text fallback.

### 4. tvOS: lyrics control and ambient lyrics
- Lyrics button in `TVControls`, `TVLyricsView` (art left, lyrics right), ambient mode switches to
  lyrics when available.

### 5. Polish and docs
- Reduce Motion, VoiceOver, `docs/design.md` (lyrics), `docs/plex-api/README.md` (lyrics stream
  findings), `docs/vision.md`; device test checklist (the look per decision 1).

## Device test checklist

- **iPhone.** Play an enhanced LRC track, open Lyrics from Now Playing, and compare the verse,
  chorus, and instrumental break to the mockups. Tap an earlier and a later line. Scroll while
  music plays and check that following resumes about three seconds after the last drag.
- **Apple TV.** Open Lyrics with the remote, browse lines, press Select to seek, then press
  Back. Wait 30 seconds in Now Playing and check that ambient mode shows lyrics. Wake the
  controls and try the same flow with a track that has no lyrics.
- **Both platforms.** Compare the highlight to the audio before and after seeking. Verify
  line-synced and plain streams, a lyrics-to-no-lyrics track change, and pause/resume.
- **Accessibility.** Enable Reduce Motion to check the fade, stationary dots, and steady
  line size. With VoiceOver, focus lyrics and listen for line announcements, move focus to
  a playback control, and verify that announcements stop. Check iPhone at large text sizes.
- **Performance.** Watch a long, word-timed track on Apple TV for dropped frames while
  following, browsing, and entering ambient mode.

## Risks to watch
- **Frame-accurate time**: AVPlayer's `currentTime()` on the main actor each frame is cheap, but
  check it stays in sync after seeks and with the MP3 encoder padding (~24 ms here).
- **Blur cost**: per-line blur on a long list each frame; blur only the visible window and cache
  static lines, check on the Apple TV.
- **Automatic draft timings**: the user's file is unaudited; show what's there, no guessing.
- **Plex lyrics from other providers** (Plex Pass) may be line-synced only or plain: they just get
  the matching kind.

## Open questions (before /generate)
1. **Committing the test fixture**: the Student Discount LRC holds the full lyrics of the user's
   own song and the repo is public. Commit it as a test fixture *(recommended: it's the best real
   test)*, or keep it local and use a short excerpt?

Out of scope: editing lyrics, fetching lyrics from LRCLIB inside the app, translations,
karaoke/sing-along mode, lyrics sharing cards.
