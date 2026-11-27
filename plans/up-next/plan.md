# Plan: up-next

> `/plan → /generate → /implement`. `/generate` turns this into `implementation.md` with a
> STOP & COMMIT marker at the end of each step below.

## Context

Favorites, Search and Library all queue whole lists now, so the queue matters, but you can't see
or change it: there's no queue view on either platform, and the queue model (`PlayQueue`) only
supports start, next/previous, jump, shuffle and repeat. The original design has an Up Next sheet
("B+ · Up Next sheet" on the canvas). Next on the roadmap after this: lyrics, offline, radio.

Decisions made with the user:
1. **Full control on iPhone**: an Up Next sheet from Now Playing (tap to jump, drag to reorder,
   swipe to remove, Clear), plus **Play Next** and **Add to Queue** in every track's long-press
   menu (Favorites, Library, Search, artist, album, playlist).
2. **Apple TV**: view and jump (an Up Next row on Now Playing) plus Play Next / Add to Queue in
   long-press menus. No reordering with the remote.
3. **Edits survive shuffle off**: after you reorder, remove or add, turning shuffle off keeps your
   order (it only stops shuffling), like Apple Music. Without edits, shuffle off restores the
   source order as today.
4. **No radio toggle** (the mockup's "Keep going with radio") until radio exists.

## Today's queue (SonidoKit/Playback)

- `PlayQueue` (pure value, well tested): `source: [Track]`, `order: [Int]` (indices into
  `source`), `position`, `repeatMode`, `isShuffled`; `start`, `next`, `advanceAfterFinish`,
  `previous`, `jump(to:)`, `toggleShuffle`, `cycleRepeat`, `upcoming(_:)` (feeds gapless
  preloading).
- `PlaybackEngine` plays it through `AVQueueAudioPlayer`, preloading the next item for gapless
  playback; `preloadNext()` must run after anything changes what plays next.
- A track can't appear twice today. With Add to Queue it can, so list rows need their own ids.

## Design

### Queue model
- `QueueEntry { id: UUID, track: Track }`: the unit of the queue, so the same track can be
  queued twice and SwiftUI rows stay stable while dragging.
- `PlayQueue` keeps `entries` in **play order** plus `original` (source order) for un-shuffling,
  and an `isEdited` flag. `tracks`, `current`, `upcoming(_:)` keep their meaning.
- New operations (all keep the current track playing):
  - `playNext(_ tracks)`: insert right after the current entry. Empty queue: becomes the queue.
  - `addToQueue(_ tracks)`: append after the last entry. Empty queue: becomes the queue.
  - `moveUpcoming(fromOffsets:toOffset:)`, `removeUpcoming(atOffsets:)`, `clearUpcoming()`:
    offsets are within the upcoming list (what the sheet shows).
  - Any of these sets `isEdited`; `toggleShuffle` off with `isEdited` keeps the order,
    on shuffles only what's upcoming.
- `sourceTitle: String?` on `start` ("Favorites", a playlist or album name, an artist, "All
  tracks", "Recently added"; nil for a single track from Search). Shown as "Up next from …".
- Repeat: `upcoming` already wraps for repeat-all; the sheet shows the remaining entries only
  (not the wrapped repeat).

### Engine
- `PlaybackEngine.play(_:at:shuffled:from:)`, `playNext(_:)`, `addToQueue(_:)`,
  `moveUpcoming`, `removeUpcoming`, `clearUpcoming`, `jump(toUpcoming:)`. Every edit calls
  `preloadNext()` so gapless playback picks up the new next track. Play Next / Add to Queue with
  nothing playing starts playback.
- Every existing `engine.play(...)` call passes its source title.

### iOS
- **Now Playing**: an **"Up next" capsule** under the transport (next track's art, "Up next",
  "Copper Sky · June Okafor", queue glyph) opens **UpNextSheet** (sheet, `Radius.sheet`, glass
  over the room, medium/large detents). Hidden when nothing is up next. The top line "Playing
  from …" shows the queue's real source (it says "Favorites" for everything today).
- **UpNextSheet** (mockup layout, current room look): now-playing row (round art), Shuffle and
  Repeat capsules (same state as the transport), "Up next from Favorites" + **Clear**, then the
  upcoming entries as a restyled `List` (like the A–Z lists) with `.onMove` drag handles,
  swipe-to-remove and tap-to-jump. Empty: "Nothing up next" with a hint to use Play Next.
- **Long-press menus**: `TrackRow`, album rows and the recently-added tiles get **Play Next** and
  **Add to Queue** above the existing heart item. Artist/album/playlist headers get a "…" menu
  with the same two for the whole list. A short `Toast` confirms ("Playing next", "Added to
  queue").

### tvOS
- **TVNowPlayingView**: pressing down on the remote reveals an **Up Next** row of `TVFocusTile`s
  under the controls (current one marked); selecting one jumps to it. Up or Menu hides it.
  Ambient mode is unchanged (input wakes the controls first).
- **Long-press menus** (`tvFavoriteMenu` becomes `tvTrackMenu`): Play Next, Add to Queue, heart.

## Steps

### 1. Kit: editable queue
- `QueueEntry`, `PlayQueue` rewrite to entries + original order + `isEdited` + `sourceTitle`,
  keeping every existing behaviour (all current `PlayQueueTests` must pass unchanged).
- New tests: play next/add to queue (empty and non-empty, duplicates), move/remove/clear only
  touch upcoming, edits survive shuffle off, shuffle on after edits keeps the current entry
  first, repeat-all wrap with edits, `upcoming` after each edit.
- `PlaybackEngine` commands + `preloadNext()` after every edit; tests with `FakeAudioPlayer`
  that `replaceNext` gets the new next URL after play next / move / remove / clear.

### 2. iOS: Up Next sheet and queue menus
- "Up next" capsule on Now Playing, real "Playing from …", `UpNextSheet`, menus on rows/tiles/headers, toast; every
  `engine.play` passes a source title.

### 3. tvOS: Up Next row and queue menus
- Up Next row on Now Playing (down to show, up/Menu to hide), `tvTrackMenu` everywhere tracks
  appear.

### 4. Polish and docs
- Accessibility: rows announce position ("2 of 14"), drag handles labelled, VoiceOver
  move/delete actions via the list's built-in support.
- `docs/design.md`: `UpNextSheet`, menus; `docs/vision.md`. `scripts/test.sh`,
  `scripts/build.sh all`.

## Risks to watch
- **Gapless after edits**: if the next track changes while the player has already preloaded the
  old one, `replaceNext` must swap it; if the current track is about to end, a race could play the
  old next. Test the boundary in step 1 and on device.
- **List editing styles**: `.onMove` needs edit mode or the iOS 26 always-on drag in plain lists;
  the restyled `List` must keep drag handles visible and legible over the room.
- **Sheet over Now Playing**: Now Playing is itself a sheet on iOS (zoom from the mini player);
  a sheet on a sheet must keep the ambient background behind it.
- **tvOS focus**: revealing the Up Next row must not steal focus from the transport until the
  user presses down.

## Resolved decisions
5. **Mockups** are on the canvas ("Up Next — see and shape the queue"): Now Playing with the
   "Up next" capsule, the sheet, the sheet mid-edit (drag + swipe to remove), the long-press menu
   with its toast, Apple TV Now Playing with the Up Next row, and the Apple TV long-press menu.
   They're the reference to compare the build against.

Out of scope: radio / autoplay when the queue ends, saving the queue as a playlist, syncing the
queue with Plex's server play queues (Plexamp-style handoff), history of played tracks.
