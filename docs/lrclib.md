# LRCLIB (lyrics fallback)

[LRCLIB](https://lrclib.net) is a free, open lyrics database. Sonido asks it only when Plex has no
lyrics for the playing track (no sidecar `.lrc`, no Plex Pass lyrics). Docs:
https://lrclib.net/docs.txt. Code: `SonidoKit/Lyrics/LRCLIBClient.swift`,
`FallbackLyricsService.swift`. Fixtures: `lrclib-get.json` (real response, lyrics trimmed to three
lines since the repo is public), `lrclib-not-found.json`.

## Findings (checked live)

- `GET https://lrclib.net/api/get?track_name=&artist_name=&album_name=&duration=`. `duration` is
  in seconds (1–3600). LRCLIB matches only within **±2 s** of its record, so Plex's duration keeps
  wrong-song matches rare. The album is optional but helps.
- 200 → `{ id, trackName, artistName, albumName, duration, instrumental, hasWordSync,
  plainLyrics, syncedLyrics, lyricsfile }`. `syncedLyrics` is standard line-timed LRC, read by
  `LRCParser` as line-synced. Both lyrics fields are `null` for instrumentals.
- 404 → `{"name":"TrackNotFound",…}`. LRCLIB queues the song for its background fetcher, so it
  may turn up later.
- Malformed queries answer `text/plain`, not JSON.

## Being a good client

- **Identification (required):** `User-Agent: Sonido v<version> (https://github.com/garolard/sonido)`.
- **Registered app:** `Lrclib-App-Id`, from the developer portal (https://lrclib.net/developers).
  The client-side App ID is public by design and ships in `apple/Config/AppInfo.plist` (`LRCLIBAppID`).
  Limits are roughly 180 requests a minute per IP and 6,000 a minute app-wide (90 per IP
  unregistered, 45 for unidentified clients).
- **429 / 503** carry `Retry-After`, which must be honoured: the client sends nothing until it
  passes (60 s when the header is missing).
- One request per track change, only for the playing track; no batch lookups.

## Cache

`Caches/Lyrics/LRCLIB/<server machine id>/<track id>.json`. Found lyrics are kept for good. "Not
found" and instrumentals are asked again after 7 days. Network errors and back-off aren't cached.
Plex is still asked first on every play, so a `.lrc` added to the NAS later wins.

## Switch

Settings › Lyrics › "Look up missing lyrics on LRCLIB" (iOS, on by default; `AppSettings.lrclibEnabled`).
Off, nothing is sent to lrclib.net and no LRCLIB lyrics are shown: not cached answers, and not
copies saved with a download (`Lyrics.source == .lrclib`). They come back when it's turned on again.
Plex is unaffected. Changing it reloads the playing track's lyrics (`LyricsStore.reload()`).
A download saved with "no lyrics" isn't final: online, the chain is asked again (the switch may
have been off, or a `.lrc` was added since). Offline that stays "none". tvOS has no Settings
screen, so it uses the default (on).
