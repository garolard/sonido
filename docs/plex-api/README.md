# Plex API notes

Living reference for the parts of the Plex Media Server API Sonido uses.
Music only: library type `artist` (sectionType 8). Ignore movie/show/photo endpoints.

## References
- Official docs: https://developer.plex.tv/pms/
- Community OpenAPI spec: https://github.com/LukeHagar/plex-api-spec

## Conventions
- Always send `Accept: application/json` (default is XML).
- Required headers: `X-Plex-Token`, `X-Plex-Client-Identifier` (stable per install), `X-Plex-Product`, `X-Plex-Version`, `X-Plex-Platform`, `X-Plex-Device-Name`.
- Real responses captured from the dev server live in `Packages/SonidoKit/Tests/SonidoKitTests/Fixtures/` (via `scripts/plex.sh <path> <name>`), with tokens redacted.

## Endpoints (fill in as we verify them against the real server)
| Purpose | Endpoint | Verified |
|---|---|---|
| Music libraries | `GET /library/sections` (filter `type == "artist"`) | ☐ |
| Artists | `GET /library/sections/{id}/all?type=8` | ☐ |
| Albums | `GET /library/sections/{id}/all?type=9` | ☐ |
| Tracks of album | `GET /library/metadata/{albumId}/children` | ☐ |
| Playlists | `GET /playlists?playlistType=audio` | ☐ |
| Artwork | `GET /photo/:/transcode?url=…&width=…&height=…` | ☐ |
| Stream | `Part.key` direct play, or `/music/:/transcode/universal/start.m3u8` | ☐ |
| Scrobble / progress | `/:/scrobble`, `/:/timeline` | ☐ |
| Auth (PIN flow) | `POST https://plex.tv/api/v2/pins`, poll `GET /api/v2/pins/{id}` | ☐ |
| Server discovery | `GET https://plex.tv/api/v2/resources?includeHttps=1` | ☐ |
