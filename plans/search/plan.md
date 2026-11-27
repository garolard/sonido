# Plan: search

> `/plan → /generate → /implement`. `/generate` turns this into `implementation.md` with a
> STOP & COMMIT marker at the end of each step below.

## Context

Milestone 1 (favorites, playback, Now Playing, background audio, lock screen) is done and verified
on a real iPhone and Apple TV. Priority 2 in `docs/vision.md` is browse/search; the user chose
**Search first, Library after**.

Constraints that shape this feature:
- **Track-centric library** (`docs/vision.md`): ~981 tracks, 556 artists, 741 albums, mostly
  loose tracks. Results lead with **tracks**; albums are secondary. No album-centric UI.
- Music only: Plex search also returns movies, shows, episodes, actors… Those must never appear.
- Rules from `CLAUDE.md`: logic in SonidoKit (UI-free, tested on macOS), separate iOS and tvOS
  views, Ambient design language (`docs/design.md`), real fixtures, Swift Testing, no dependencies.

## API findings (verified live against the dev server, read-only)

| Purpose | Endpoint | Notes |
|---|---|---|
| Search | `GET /hubs/search?query={q}&limit={n}` | One hub per type: `artist`, `album`, `track`, `playlist`, plus `movie`, `show`, `episode`, `actor`, `photo`, `genre`… **`sectionId` is ignored** (returned movies/episodes from other libraries), so filter hubs to `artist`/`album`/`track` and items to `librarySectionID == music section`. ~0.3 s. |
| | | Accent- and case-insensitive (`que` → "Y Qué"), tolerates typos (`mississipi` → "Mississippi Queen"), matches **words in titles only**: `luis miguel` returns the artist but none of his tracks. |
| | | Track items carry `Media[].Part[].key`, `userRating`, thumbs, so they decode with the existing `PlexTrackDTO` and play directly. |
| Artist's tracks | `GET /library/sections/{id}/all?type=10&artist.id={artistId}&sort=viewCount:desc` | Most played first; suits the track-centric library. (`/library/metadata/{id}/allLeaves` also works, album order.) |
| Album's tracks | `GET /library/metadata/{albumId}/children` | Album order. |
| Not usable | `GET /library/sections/{id}/search?type=10&query=…` | Returns 0 results. |

## Architecture

```
SonidoKit
├── Models/   Artist, Album (public, Identifiable, Hashable, Sendable)
│             PlexHubDTO, PlexDirectoryItemDTO (internal)
├── Plex/     PlexClient.search(_:in:limit:) → SearchResults { tracks, artists, albums }
│             PlexClient.tracks(ofArtist:in:), tracks(ofAlbum:)
├── Library/  LibraryService (+ the three calls) · SearchStore (@Observable @MainActor)
│             RecentSearches (UserDefaults-backed, injected)
Sonido/       SearchView · ArtistView · AlbumView · TrackRow (moved out of FavoritesView.swift)
SonidoTV/     TVSearchView · TVArtistView · TVAlbumView · TVMainView gains a top TabView
```

**SearchStore** (the only logic with real behaviour, fully unit-tested):
- `query` is set by the view on every keystroke. Trimmed; empty → idle (shows recents).
- Debounce 250 ms, cancel the in-flight search on a new keystroke, drop stale responses
  (only the latest query may write `results`).
- `state: LoadState` reused; failure keeps the previous results on screen with a banner,
  like Favorites.
- Recording a recent search happens when the user **acts** on a result (plays a track, opens an
  artist/album), not on every keystroke. Keeps the last 8, most recent first, de-duplicated
  case-insensitively.
- Hearts come from `FavoritesStore.isFavorite` as everywhere else (single source of truth).

## Steps

### 1. Kit: search, artist and album tracks
- Capture fixtures with `scripts/plex.sh` (now auto-redacted): `hubs-search.json` (a query that
  hits all three music hubs plus non-music hubs, e.g. `que`), `artist-tracks.json`,
  `album-children.json`.
- DTOs: `PlexHubDTO { type, hubIdentifier, items }` where items decode per hub type; directory
  items (artist/album) need `ratingKey, title, thumb, parentTitle, year, librarySectionID`.
- `Artist { id, title, artworkPath }`, `Album { id, title, artist, year, artworkPath }`.
- `PlexClient.search` filters hubs to music types and items to the music section; keeps Plex's
  relevance order inside each hub. `limit` default 20.
- Extend `LibraryService` + the test stub.
- Tests (fixtures): non-music hubs and other sections are dropped; tracks decode with stream
  paths; artist/album lists decode; query is percent-encoded (`¿Dónde`, spaces, `&`).
- Update `docs/plex-api/README.md` endpoint table and findings.

### 2. Kit: SearchStore + RecentSearches
- As described above, with an injectable clock/sleep for the debounce so tests don't wait.
- Tests: debounce coalesces keystrokes into one request; a slow old response never overwrites a
  newer one; empty query → idle with recents; failure keeps old results; recents order, cap and
  case-insensitive de-dup.

### 3. iOS: Search tab, artist and album screens
- `MainView`: `Tab(role: .search)` (the system search tab, bottom-trailing) next to Favorites.
- `SearchView` on `AmbientBackground`, `.searchable` bound to `SearchStore.query`:
  - Idle: "Recent" list with clear button; nothing else (no suggestions in v1).
  - Results, in this order: **Tracks** (`TrackRow`; tapping plays **only that track**,
    `engine.play([track])`, never a queue built from mixed search results), **Artists**
    (horizontal row of round-cornered tiles), **Albums** (horizontal row of tiles). Empty
    sections hidden. (When Library adds playlists, they go between Tracks and Artists.)
  - No results: message with the query. Loading: keep old results, subtle progress.
- `ArtistView` / `AlbumView`: header artwork + title (Syne display), Play (white capsule) and
  Shuffle (12% capsule), then `TrackRow`s. Artist = most played first.
- Move `TrackRow` to `Sonido/TrackRow.swift` unchanged (reused by search, artist, album, and
  later Library).
- Tokens and components only, per `docs/design.md`.

### 4. tvOS: top tabs, search, artist and album screens
- `TVMainView` becomes a `TabView` with **Favorites** and **Search**: the native tvOS top tab
  bar, like other Apple TV apps (no custom tab chrome).
  Now Playing full-screen cover and scene-phase behaviour unchanged.
- `TVSearchView`: `.searchable` (system tvOS keyboard grid on top), results as focusable rows of
  `TVFocusTile`s: Tracks, Artists, Albums. Selecting a track plays only that track, as on iOS. Focused tile drives the room's palette like Favorites
  (palette only, shapes stay; see `AmbientTint.variation`).
- `TVArtistView` / `TVAlbumView`: hero + Play/Shuffle + track tiles.

### 5. Polish and docs
- Accessibility labels for results ("Suave, Luis Miguel, track"), Dynamic Type on iOS.
- `docs/design.md`: add Search, Artist, Album screens to the screen list.
- `scripts/build.sh all`, `scripts/test.sh`, `scripts/test-live.sh` (add one live search test).

## Risks to watch
- **Word-only matching**: searching an artist's name won't list their tracks directly. The artist
  tile is the path; if it feels wrong in use, a follow-up can add `title=` substring matching
  (`/library/sections/{id}/all?type=10&title=`, verified substring + accent-insensitive).
- **Large libraries**: `limit` caps each hub; no paging in v1 ("Show all" is a follow-up).
- **tvOS `.searchable` inside a `TabView`** has historically had focus quirks; check early on the
  simulator and on the real Apple TV.
- **iOS search tab + bottom accessory (mini player)**: confirm they coexist with the Liquid Glass
  tab bar.

## Resolved decisions
1. **Tapping a track in results plays only that track.** Search results can mix unrelated things,
   so they never become a queue. (Artist and album screens do queue their own track lists.)
2. **Artist and album screens are in this feature**, kept minimal; Library reuses them later.
3. **tvOS uses the native top tab bar** (Favorites | Search), like other Apple TV apps.
4. **Recent searches are local and recorded only when a result is selected** (track played,
   artist or album opened): that is the signal of a good search. Never on keystrokes.
5. **No playlists in results for now.** When Library lands they go after Tracks, before Artists.

Out of scope: Library tab, playlists, search suggestions/autocomplete, paging, Up Next, radio.
