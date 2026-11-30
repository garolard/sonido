# Plex API notes

Living reference for the parts of the Plex Media Server API Sonido uses.
Music only: library type `artist` (sectionType 8). Ignore movie/show/photo endpoints.

## References
- Official docs: https://developer.plex.tv/pms/
- Community OpenAPI spec: https://github.com/LukeHagar/plex-api-spec

## Conventions
- Send `Accept: application/json` for metadata. Request lyric stream files with
  `Accept: text/plain` to get their original contents.
- Required headers: `X-Plex-Token`, `X-Plex-Client-Identifier` (stable per install), `X-Plex-Product`, `X-Plex-Version`, `X-Plex-Platform`, `X-Plex-Device-Name`.
- Real responses captured from the dev server live in `Packages/SonidoKit/Tests/SonidoKitTests/Fixtures/` (via `scripts/plex.sh <path> <name>`), redacted by `scripts/redact-fixture.py` (tokens, ids, names, addresses, file paths).

## Endpoints (fill in as we verify them against the real server)
| Purpose | Endpoint | Verified |
|---|---|---|
| Music libraries | `GET /library/sections` (filter `type == "artist"`, then hide titles in `MusicSection.excludedTitles`, e.g. "Audiolibros" id 5; the user picks among the rest, "Música" id 3 on the dev server) | ✅ `sections.json` |
| Artists | `GET /library/sections/{id}/all?type=8&sort=titleSort` (or `viewCount:desc`); 556 | ✅ `library-artists.json` |
| Albums | `GET /library/sections/{id}/all?type=9&sort=titleSort` (or `addedAt:desc`); 741 | ✅ `library-albums.json` |
| Tracks | `GET /library/sections/{id}/all?type=10&sort=addedAt:desc` (or `titleSort`, `viewCount:desc`); 981 | ✅ `library-tracks.json` |
| Tracks of album | `GET /library/metadata/{albumId}/children` | ☐ |
| Playlists | `GET /playlists?playlistType=audio` → `smart`, `leafCount`, `duration`, `thumb` (own image, optional) or `composite` (mosaic) | ✅ `playlists.json` |
| Playlist detail | `GET /playlists/{id}`: smart playlists carry their rule in `content` (double percent-encoded URI) | ✅ `playlist-favorites-detail.json`, `playlist-fresh-detail.json` |
| Playlist tracks | `GET /playlists/{id}/items` | ✅ `favorites-items.json` |
| Artwork | `GET /photo/:/transcode?width=600&height=600&minSize=1&upscale=1&url=<thumb path>` → JPEG | ✅ |
| Stream | `Media[0].Part[0].key` direct play (`?X-Plex-Token=`), supports HTTP Range (206) | ✅ |
| Favorites (smart playlist) | `GET /playlists/{❤️ Tracks id}/items` (Plex's built-in "❤️ Tracks") | ✅ `favorites-items.json` |
| Favorites (filter) | `GET /library/sections/3/all?type=10&userRating>>=4&sort=lastRatedAt:desc`. This is Plex's own ❤️ Tracks rule (`>>=` means strictly greater than), and it returns exactly the 13 tracks | ✅ |
| Set/clear favorite | `PUT /:/rate?key={ratingKey}&identifier=com.plexapp.plugins.library&rating=10` (`-1` clears) → 200. Tested live: rating set, then restored | ✅ |
| Track detail | `GET /library/metadata/{id}` (Genre, Mood, Media/Part) | ✅ `track-detail.json` |
| Loudness ramps | `GET /library/metadata/{id}?includeLoudnessRamps=1`: the audio stream (`streamType` 2) gains `startRamp` / `endRamp`, `"dB seconds;"` pairs (the level first reaches `dB` at `seconds` from the start, or back from the end). Detail only: list endpoints carry no streams, even with this flag | ✅ `track-loudness.json` |
| Lyric stream | `GET /library/streams/{id}`, using a `streamType: 4` key from track detail | ✅ `lyrics-track-detail.json`, `lyrics-student-discount.lrc` |
| Artist detail | `GET /library/metadata/{id}?includeStations=1&includeRelated=1` (Similar, Style, Stations) | ✅ `artist-detail.json` |
| Search | `GET /hubs/search?query={q}&limit={n}` → one hub per type. `sectionId` is **ignored** (returns movies, shows, actors… from every library): keep hubs `artist`/`album`/`track` and items with `librarySectionID` = the music section. Word matching on titles, accent/case-insensitive, typo-tolerant | ✅ `hubs-search.json` |
| Artist's tracks | `GET /library/sections/{id}/all?type=10&artist.id={artistId}&sort=viewCount:desc` | ✅ `artist-tracks.json` |
| Album's tracks | `GET /library/metadata/{albumId}/children` (album order) | ✅ `album-children.json` |
| Record labels | `GET /library/sections/{id}/studio?type=9` → `Directory[] {key, title}`. A label is the album's `studio` (UI: "Record Label"); tracks have none. Use `title` (`key` is double-percent-encoded). Includes a `[no label]` placeholder | ✅ `library-labels.json` |
| Albums by label | `GET /library/sections/{id}/all?type=9&studio={a},{b}&sort=year:desc`. Each value is a case-insensitive **substring** (`RCA` also returns "Arcade"), comma = OR; not accent-insensitive, word order matters. `studio==` is unreliable (`studio==RCA` → 0): match exactly client-side | ✅ `albums-by-label.json` |
| ~~Section search~~ | `GET /library/sections/{id}/search?type=10&query=…` returns nothing: don't use | ✅ |
| Progress | `GET /:/timeline?ratingKey=&key=/library/metadata/{id}&state=playing\|paused\|stopped&time=&duration=` (ms). playing → stopped near the end increments `viewCount` by itself | ✅ |
| Scrobble | `GET /:/scrobble?key={ratingKey}&identifier=com.plexapp.plugins.library` → 200, `viewCount` +1, `lastViewedAt` now. Only for plays made offline: online plays are counted by the timeline, so scrobbling them too would double-count. Tested live once, with the user's OK | ✅ |
| Download original file | `GET <Part.key>` (`/library/parts/{id}/{updatedAt}/file.m4a`) with `X-Plex-Token` as a **header** (never in the URL a background session keeps): 200 with `Content-Length`; `Range` gives 206 with `Content-Range: bytes a-b/total`. No token: 401 | ✅ |
| Reachability | `GET /identity` (5 s timeout) | ✅ |
| Auth (PIN flow) | `POST https://plex.tv/api/v2/pins`, poll `GET /api/v2/pins/{id}` | ☐ |
| Server discovery | `GET https://plex.tv/api/v2/resources?includeHttps=1&includeRelay=1` → every device; servers have `server` in `provides`. Each server has its own `accessToken` and `connections` | ✅ `plextv-resources.json` |

## Findings
- Resources list **shared servers** too: `owned: false`, `sourceTitle` = the owner's username, and an
  `accessToken` for that server. Owned servers have `owned: true` and `sourceTitle: null`.
  `presence` says whether plex.tv hears from the server now (it lags, so an absent server may
  still answer); `lastSeenAt` is ISO 8601. Clients such as Plexamp are listed too (no `server` in
  `provides`). Sonido saves the chosen server's `clientIdentifier` (= `/identity`
  `machineIdentifier`) and looks it up by that when its saved address stops answering.
- Server: Plex Media Server 1.43.5 on a QNAP NAS (QTS 5.2.8), Plex Pass active. **No sonic analysis** on this server (`/library/metadata/{id}/nearest` returns 404).
- Favorite = `userRating > 4` (Plex's ❤️ Tracks rule: `track.userRating>>=4`, sorted by `lastRatedAt`). Hearting sets 10, unhearting sends -1. Use the filter, not the smart playlist: it doesn't depend on the playlist's title or id.
- Filter operators: `>>=` is **strictly greater than** (`userRating>>=8` excludes 8).
- Audio: AAC and MP3 only (lossy). Direct play everywhere.
- Coverage (list endpoint, 981 tracks): thumb 948, parentYear 936, Genre 164, Mood 0. Mood only appears on detail requests.
- Artist radio (`Stations` on the artist, played via `POST /playQueues?type=audio&uri=server://{machineId}/com.plexapp.plugins.library{stationKey}`) returned only 1 track. Not useful.
- Search matches words in titles only: searching an artist's name returns the artist but none of their tracks (open the artist). `+` in a query must be sent as `%2B`. An unbalanced `(`, `)` or `"` in the query makes it fail with HTTP 500 (strip them; balanced parentheses and other symbols are fine).
- Paging needs **both** `X-Plex-Container-Start` and `X-Plex-Container-Size`; `Size` alone is ignored (the whole list comes back).
- `GET /library/sections/{id}/recentlyAdded` returns albums, not tracks: use `type=10&sort=addedAt:desc` for recent tracks.
- Plex's built-in ❤️ Tracks is the smart playlist whose rule is only `track.userRating>>=4` (Fresh ❤️ adds a date filter). Sonido hides it from playlists, since the Favorites tab is that list.
- `/hubs/search` has no label hub: Sonido matches the query against the label list itself (every word starts a label word, any order, accent-insensitive), then fetches those labels' albums with `studio=`. The `label` filter is Plex's user tags, not record labels.
- Search's `playlist` hub items have no `librarySectionID`; filter on `playlistType == "audio"`.
- Responses are paged with `X-Plex-Container-Start` / `X-Plex-Container-Size`. Use `Size=0` to get just `totalSize`.
- After a metadata refresh, a local `.lrc` or `.txt` sidecar appears in
  `Media[].Part[].Stream[]` on the track detail. Sonido prefers codec `lrc` and supports
  lyrics streams from other Plex providers.
- Decode the raw response as UTF-8 even when Plex labels it `text/html`. An
  `application/json` request makes Plex parse the lines, lose timestamp precision, and
  leave enhanced LRC word tags embedded in the text.
- When the track detail has no lyrics stream, Sonido falls back to LRCLIB (not a Plex API):
  see `docs/lrclib.md`.
- `Part.size` is **not** the size Plex serves for music. Downloads come out smaller (dev server:
  7,586,073 listed, 6,466,224 served, with a matching `Content-Length`), probably because it
  leaves out embedded data. Check a download against the response's `Content-Length` (or the
  `Content-Range` total), never against `Part.size`, and count storage from the file on disk.
- `Part.key` changes when the file on the server changes (its `updatedAt` is in the path), so a
  downloaded track whose key differs is downloaded again.
- A background `URLSession` that resumes an interrupted transfer finishes with **206**. The
  file is whole when its size matches the `Content-Range` total.
- Loudness ramps drive Smart transitions: quiet intro/outro = seconds until the ramp first reaches
  −20 dB (read as relative to the track's loudness, an inference: values cross 0 dB once the song's
  body starts). List items carry `parentRatingKey` (album), `index` (track) and `parentIndex` (disc),
  which keep an album played in order gapless.
- A `/:/timeline` **stopped** report ends every stream session this token has open ("Terminated
  session … Client stopped playback"), including a request for the next track that has only just
  started: it fails (503, or the connection drops). Seen at cross-fades, where the next track starts
  as the previous one is reported stopped; the player retries such an item once.
