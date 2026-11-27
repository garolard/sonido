# Plan: library

> `/plan → /generate → /implement`. `/generate` turns this into `implementation.md` with a
> STOP & COMMIT marker at the end of each step below.

## Context

Favorites, playback, Now Playing and Search are done and verified on iPhone and Apple TV.
Library is the rest of priority 2 in `docs/vision.md` (browse). Search already built the artist
and album screens, `TrackListStore`, `TVFocusTile` for any item and the result rows; Library
reuses all of them.

Decisions made with the user:
1. **Shelves home**: one scrolling page with a Recently added row, then Playlists, Artists and
   Albums rows, each with **See all** to a full list, and an **All tracks (N)** entry. No genres
   (only 164 of 981 tracks have one).
2. **Playlists**: every audio playlist except Plex's **❤️ Tracks** (the Favorites tab already is
   that). Smart playlists get a small badge. Empty playlists are hidden.
3. **Tapping a track in a library list plays that list from there** (like Favorites, artist,
   album). Search keeps playing only the tapped track.
4. **Playlists join Search results** in this feature, between Tracks and Artists.

Constraints: track-centric library (no album-centric UI), music only, `CLAUDE.md` rules (logic in
SonidoKit, separate iOS/tvOS views, Ambient design, real fixtures, Swift Testing).

## API findings (verified live against the dev server, read-only)

| Purpose | Endpoint | Notes |
|---|---|---|
| Audio playlists | `GET /playlists?playlistType=audio` | 16: 5 smart (❤️ Tracks, All Music, Fresh ❤️, Recently Added, Recently Played), 11 regular. `leafCount` = tracks, `duration` ms, `smart`. Artwork: `thumb` (custom, 8 of 16) else `composite` (Plex mosaic). "Recently Added" has 0 tracks. |
| Playlist tracks | `GET /playlists/{id}/items` | Already decoded (`favorites-items.json`); paged like any listing. |
| Tracks | `GET /library/sections/{id}/all?type=10&sort=…` | 981. Sorts: `addedAt:desc`, `titleSort`, `viewCount:desc`. Paging needs `X-Plex-Container-Start` **and** `-Size` (Size alone is ignored). 3 real tracks have empty titles. |
| Artists | `…/all?type=8&sort=titleSort` / `viewCount:desc` | 556. Most played works well ("Realish" 378 plays). |
| Albums | `…/all?type=9&sort=titleSort` / `addedAt:desc` | 741, mostly one-track albums. |
| Recently added (Plex) | `GET /library/sections/{id}/recentlyAdded` | Returns **albums**, not tracks: use `type=10&sort=addedAt:desc` instead for the tracks row. |
| A–Z index | `GET /library/sections/{id}/firstCharacter?type=…` | Counts per letter; not needed if lists load fully (computed locally). |
| Search playlists | `/hubs/search` hub `playlist` | Items have `playlistType` and **no** `librarySectionID`: keep `playlistType == "audio"`, drop ❤️ Tracks. |

## Architecture

```
SonidoKit
├── Models/   Playlist { id, title, isSmart, trackCount, duration, artworkPath }
│             SearchResults gains `playlists`
├── Plex/     PlexClient.playlists() · tracks(ofPlaylist:) · tracks(in:sort:limit:)
│             artists(in:sort:limit:) · albums(in:sort:limit:)  (generic paged listing)
├── Library/  LibraryService (+ those calls) · LibraryStore (@Observable: the shelves)
│             CatalogListStore<Item> (@Observable: a full sorted list + A–Z sections)
│             TrackListStore reused for playlists
Shared/       Route (was SearchRoute): artist, album, playlist, allArtists, allAlbums,
              allPlaylists, allTracks
Sonido/       LibraryView (shelves) · PlaylistView · ArtistListView · AlbumListView ·
              PlaylistListView · AllTracksView · MainView: Favorites | Library | Search
SonidoTV/     TVLibraryView (rows) · TVPlaylistView · TVGridView (see-all grids) ·
              TVAllTracksView · TVMainView: Favorites | Library | Search
```

**Shelves (LibraryStore)**, loaded concurrently, each row independent so one failure doesn't
blank the page:
- **Recently added**: 20 tracks, `addedAt:desc`. Tapping one plays this row from there.
- **Playlists**: all (filtered), Plex order with regular playlists first, smart ones after.
- **Artists**: 20 most played (`viewCount:desc`). See all → A–Z.
- **Albums**: 20 recently added (`addedAt:desc`). See all → A–Z.
- **All tracks (981)**: the count comes with the first page of the tracks list.

**See-all lists (CatalogListStore)**: load every page (≤ ~1000 items here; 200 per page), keep a
sort option, and derive A–Z sections locally (`#` for digits/symbols, diacritics folded so "Á" is
under A). Sorts: Artists A–Z (default) / Most played; Albums A–Z / Recently added (default);
Tracks Recently added (default) / A–Z / Most played; Playlists fixed order. The chosen sort per
list is remembered (UserDefaults, like recents).

**❤️ Tracks detection**: smart playlist whose title is exactly "❤️ Tracks" (Plex's built-in,
same title on this Spanish-language server). Step 1 checks whether the playlist JSON carries a
more robust marker (e.g. its smart filter `content` being only the heart rule) and uses that if so.

## Steps

### 1. Kit: playlists, library listings, playlists in search
- Fixtures via `scripts/plex.sh` (auto-redacted): `playlists.json` (recapture),
  `library-artists.json` (`type=8&sort=viewCount:desc`, Start 0 Size 20),
  `library-albums.json` (`type=9&sort=addedAt:desc`, Start 0 Size 20),
  `library-tracks.json` (`type=10&sort=addedAt:desc`, Start 0 Size 20),
  `hubs-search-playlist.json` (a query that hits the playlist hub, e.g. `jazz`).
- `Playlist` model + DTO; generalise the paged loop to any item type
  (`allItems<DTO>(path:query:limit:)`), keeping `favorites` and search untouched.
- `PlexClient.playlists()` drops ❤️ Tracks and empty playlists, regular before smart.
- `PlexClient.search` adds `playlists` (audio only, no ❤️ Tracks).
- Tests on the fixtures: filtering and order, artwork fallback (`thumb` → `composite`), sorts and
  paging parameters, `limit` stops after one page, search playlist hub.
- `docs/plex-api/README.md`: endpoints and findings above.

### 2. Kit: LibraryStore and CatalogListStore
- `LibraryStore`: shelves with per-row state; `refresh()` reloads all rows concurrently; existing
  rows stay on screen while refreshing (like Favorites).
- `CatalogListStore<Item>`: full list, sort option (persisted), `sections: [(letter, [Item])]`.
- Tests: one failing row doesn't fail the others; A–Z sectioning (accents, digits, empty titles
  under `#`, "The" kept as is since Plex's `titleSort` already handles articles); sort change
  reloads and is remembered.

### 3. iOS: Library tab
- `MainView`: Favorites | Library | Search (search stays last, system position).
- `LibraryView` on `AmbientBackground`: Syne "Library" title, the four shelves as horizontal tile
  rows (playlists/albums: rounded tiles; artists: rounded tiles like Search; recently added:
  track tiles with title + artist), "See all" capsule on each header, then an "All tracks"
  row with the count.
- `PlaylistView`: header art + title + "N tracks · 1 h 23 min" (+ "Smart playlist" chip),
  Play/Shuffle, `TrackRow`s (tap plays the playlist from that track).
- See-all lists: `ArtistListView`, `AlbumListView`, `PlaylistListView`, `AllTracksView` with a
  sort menu in the toolbar and an A–Z index on A–Z sorts.
- `Route` replaces `SearchRoute`; Search gains a Playlists row (between Tracks and Artists)
  opening `PlaylistView`. Artist/album screens reused unchanged.

### 4. tvOS: Library tab
- `TVMainView`: Favorites | Library | Search.
- `TVLibraryView`: shelves as focusable tile rows; the room follows the focused tile (like Search);
  each row ends with a "See all" tile.
- `TVGridView` for see-all (playlists, artists, albums) as a 5-column tile grid with a sort
  button; `TVAllTracksView` as a list like the album screen.
- `TVPlaylistView` like `TVAlbumView`. Search gains a Playlists row.

### 5. Polish and docs
- Accessibility labels for tiles and rows, Dynamic Type on iOS, empty/error states per shelf.
- `docs/design.md`: Library, Playlist and list screens; `docs/vision.md` priorities updated.
- Live test: playlists load and the first one's tracks are playable; library lists page fully.
- `scripts/test.sh`, `scripts/test-live.sh`, `scripts/build.sh all`.

## Risks to watch
- **❤️ Tracks detection by title** could break on another server language; step 1 looks for a
  better marker.
- **A–Z index on iOS**: SwiftUI's section index only exists on `List`, so the see-all lists are
  a restyled plain `List`. Check the index stays legible over the ambient background.
- **981-row lists**: `LazyVStack`/`List` handle it; loading all pages up front is ~5 requests.
  Fine here; bigger libraries would want lazy paging (follow-up).
- **tvOS top tab bar with three tabs + the Favorites top row**: re-check overlap on device.
- **Playlists' composite artwork** is a server-made mosaic; check it looks right in tiles.

## Resolved decisions
1. **Mockups first**: Library screens (iPhone + Apple TV) go on the design canvas, and the Search
   mockups gain the Playlists row, before `/generate`.
2. **A–Z index on iOS**: a restyled plain `List` (hidden backgrounds, our rows, no separators or
   stock chrome) with the system section index.

Out of scope: genres, editing playlists, creating playlists, offline, radio, multiple libraries.
