# Plan: records-label-search

> `/plan → /generate → /implement`. On approval this file is saved as
> `plans/records-label-search/plan.md`; `/generate` turns it into `implementation.md` with a
> STOP & COMMIT marker per step.

## Context

QOL for Search: typing a record label ("Sony Music", "Jive") should show a **Labels** section
with the albums released on matching labels. In Plex the record label is the **album's `studio`**
field (UI: "Record Label"); tracks have none, and all tracks of an album share it. So results are
**albums**, grouped by label, and tapping one opens the existing album screen (`Route.album` →
`AlbumView` / `TVAlbumView`). No new screens.

Decisions already made with the user:
1. An album can appear in both **Albums** and **Labels** (they answer different questions).
2. **Online only.** `OfflineLibrary.search` is unchanged and returns no labels.
3. **Apple only.** No Android work.

## API findings (verified live, read-only, section 3 "Música": 741 albums, 119 labels)

| Purpose | Endpoint | Notes |
|---|---|---|
| All labels | `GET /library/sections/{id}/studio?type=9` | `Directory[] {key, title}`. Use `title` (`key` is double-percent-encoded). |
| Albums by label | `GET /library/sections/{id}/all?type=9&studio=<v1>,<v2>` | Each value is a **case-insensitive substring** match, comma = OR. Not accent-insensitive (`Cutucupla` → 0), word order matters (`Music Sony` → 0). `RCA` also returns `Arcade`, so filter client-side on the exact `studio`. Album items carry `studio`. |
| Don't use | `studio==X` | Inconsistent (`studio==RCA` → 0). |
| Not a label | `label` filter | Plex user tags, unrelated to record labels. |
| Not in search | `/hubs/search` | No studio/label hub. |

One label contains a comma ("Warner/Chappell Music, Inc."): send only the part before the first
comma (substring match still finds it), then match exactly client-side.

## Design

**Matching (client-side, against the cached label list):** fold query and label
(`OfflineLibrary.fold`: case + diacritic insensitive), split both into words on
non-alphanumerics. A label matches when **every query word is a prefix of some label word**, any
order. So "sony music" / "music sony" → Sony Music, Sony Music | Latin; "rca" → RCA, not Arcade;
"cutucupla" → Cutucuplá Records; "cbs" → CBS, CBS/Sony.
Rank: exact folded match, then labels whose first word matches the first query word, then the
rest; alphabetical within each. Keep the top **5** labels.

**Request flow inside `PlexClient.search`** (sequential, so stubbed tests are deterministic):
1. `/hubs/search` as today.
2. Label list, fetched once and cached in the client (like `favoritesPlaylists`).
3. If any label matched: one albums request with `studio=<matched values>` and `sort=year:desc`
   (verify this sort live in step 1; fall back to `titleSort`), first page only (`limit: 200`).
   Keep albums whose `studio` is exactly a matched label, group them in label rank order, cap
   each group at `limit`, drop empty groups.

Labels are **best-effort**: a failure in steps 2–3 yields no Labels section instead of failing a
search whose hubs already answered (comment why). A failure in step 1 throws as today, so
`RoutingLibrary` still falls back offline on `.unreachable`.

**Model** (`Models/Catalog.swift`):
```swift
public struct LabelResult: Identifiable, Hashable, Sendable {
    public let name: String
    public let albums: [Album]
    public var id: String { name }
}
// SearchResults gains `labels: [LabelResult] = []` (init default), included in `isEmpty`.
```
`Album` itself is unchanged. `PlexDirectoryItemDTO` gains `studio: String?`.
`LibraryService`, `RoutingLibrary`, `OfflineLibrary`, `StubLibrary`, `PreviewLibrary`: no
signature changes (default `labels: []`).

## Steps

### 1. Kit: label search (commit when green)
- Fixtures via `scripts/plex.sh` (auto-redacted; check the output):
  `library-labels.json` ← `/library/sections/3/studio?type=9`;
  `albums-by-label.json` ← `/library/sections/3/all?type=9&studio=Sony,RCA&sort=year:desc`
  (includes the Arcade false positive and several Sony labels).
- `PlexDirectoryItemDTO.studio`, `LabelResult`, `SearchResults.labels`.
- `PlexClient`: `labelNames(in:)` (cached), static `matchingLabels(_ query:, in labels:)`
  (pure, the matching + ranking + cap above), the albums request and grouping in `search`.
  Reuse `searchTerms`, `listing`, `OfflineLibrary.fold`.
- Tests (`SearchClientTests`, Swift Testing):
  - `matchingLabels`: "sony music" and "music sony" → Sony Music, Sony Music | Latin; "rca" → RCA
    only; "cutucupla" → Cutucuplá Records; exact match ranks first; cap of 5; no match → [].
  - search with `[hubs-search, library-labels, albums-by-label]`: Labels grouped by exact label,
    Arcade dropped, albums decode with artwork; request has `type=9`, the `studio` values, sort.
  - second search reuses the cached list (2 requests, no label-list call).
  - no matching label → no albums request; label request failing → normal results, no labels.
  - comma label sends only the part before the comma.
- `docs/plex-api/README.md`: rows for the label list and `studio` filter, findings above.
- `scripts/test.sh apple`.

### 2. iOS: Labels section (STOP: UI check)
- `apple/Sonido/SearchView.swift`: after Albums, `sectionHeader("Labels")`, then per label a
  secondary-text label name (`.sonidoText(.body, .semibold)`, `textSecondary`) and a `tileRow` of
  album `Tile`s identical to the Albums row, opening `.album(album)` via `open` (records the
  recent search). Accessibility: "\(album.title), album by \(album.artist), \(label)".
- Search prompt: "Artists, songs, albums, labels" (iOS and tvOS).
- `scripts/build.sh ios`, simulator screenshot searching "sony".

### 3. tvOS: Labels shelves (STOP: UI check)
- `apple/SonidoTV/TVSearchView.swift`: after Albums, one `TVShelf` per label (title = label
  name, preceded by a "Labels" heading), `TVFocusTile`s opening `.album`.
- New `Focus.labelAlbum(label: String, id: Album.ID)` so an album in both Albums and Labels
  doesn't share a focus value; `artworkPath(for:)` handles it.
- `scripts/build.sh tv`, simulator screenshot.

### 4. Live check and docs
- `LiveServerTests`: search the first word of a real label from the label list, expect a
  non-empty `labels` whose albums all carry that label.
- `docs/design.md`: mention the Labels section in the Search screen entry.
- `scripts/test.sh apple`, `scripts/test-live.sh`, `scripts/build.sh apple`.

## Verification
- Unit: `scripts/test.sh apple` (fixture-driven tests above).
- Live: `scripts/test-live.sh`.
- Manual (simulator, iOS + tvOS): "sony" → Labels with CBS/Sony, Sony BMG…, Sony Music…;
  "rca" → RCA without Arcade; "jive" → R. Kelly albums; tapping an album opens the album screen
  and plays; offline → no Labels section, search otherwise unchanged.

## Risks
- Short queries ("re") match many labels ("Records"); the cap of 5 and ranking keep it tidy.
- Label list is cached for the session; labels edited in Plex appear after reconnect.
- Albums request is one extra ~0.3 s round-trip when a label matches (sequential by design).
