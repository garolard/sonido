# Plan: LRCLIB lyrics fallback

> `/plan → /generate → /implement`. One commit per step below.

## Context

Lyrics are done and device-tested. Many tracks still have none: no `.lrc` next to the audio on the
NAS, and Plex Pass (LyricFind) doesn't know every song. LRCLIB (https://lrclib.net) is a free, open
lyrics database (the one LRCGET uses) with synced LRC for a lot of music. It becomes the last
fallback: **local `.lrc` → Plex Pass → LRCLIB**.

Decisions made with the user:
1. **On by default**, no switch for now (single user). A Settings page comes later.
2. **Cached on device** across launches, so a looked-up song works offline and isn't asked twice.
3. **Registered client app**: the App ID is in Automic Vault as `LRCLIB_APP_ID`.
4. **No mockups**: the only visible change is a small source line under the lyrics.

## API findings (docs at https://lrclib.net/docs.txt; checked live, read-only)

- `GET https://lrclib.net/api/get?track_name=&artist_name=&album_name=&duration=` (seconds,
  1–3600). LRCLIB matches only when the duration is within **±2 s**, so Plex's exact duration makes
  wrong-song matches unlikely. Album is optional but recommended.
- 200 → `{ id, trackName, artistName, albumName, duration, instrumental, hasWordSync,
  plainLyrics, syncedLyrics, lyricsfile }`. `syncedLyrics` is standard LRC (`[00:04.17] line`):
  our `LRCParser` reads it as line-synced. `plainLyrics` / `syncedLyrics` are `null` for
  instrumentals. Checked live with "Still Alive" (Jonathan Coulton): 200, synced, `hasWordSync false`.
- 404 → `{"name":"TrackNotFound",…}`. LRCLIB then queues the song for its background fetcher, so it
  may exist later (checked live).
- **Identification (required):** `User-Agent: Sonido v0.1.0 (https://github.com/garolard/sonido)`.
  **Registered client-side app:** `Lrclib-App-Id: <id>` (a public ID, not a secret, per the docs;
  checked live: accepted, no 401). Limits ~180 req/min per IP plus ~6,000/min app-wide.
- **429** carries `Retry-After`, which clients **must** honour (else a temporary ban); 503 also
  sends `Retry-After` (usually 1 s). Send requests one at a time. Malformed queries answer
  `text/plain`, not JSON.

## Behaviour

- `LyricsStore` asks Plex first (unchanged). Only when Plex has **no** lyrics stream does it ask
  LRCLIB. A Plex failure stays a failure (no LRCLIB call: the server might just be asleep).
- Prefer `syncedLyrics`; else `plainLyrics`; `instrumental` → no lyrics.
- Only the current track is looked up (the existing prefetch on track change); no batch fetching,
  so we stay far under any limit. No retries in a loop.
- **Disk cache** (`Caches/Lyrics/LRCLIB/<server>/<trackID>.json`), keyed by server and track id:
  - found: the raw LRC/plain text + LRCLIB id, kept for good;
  - not found / instrumental: remembered for **7 days**, then asked again (LRCLIB may have fetched
    it meanwhile);
  - network errors and 429/503 aren't cached. After a 429/503 the client stays quiet until
    `Retry-After` passes.
  - Plex is still asked first on every play, so a `.lrc` added to the NAS later wins over the
    cached LRCLIB copy.
- **Source label**: `Lyrics.source` (`.plex` / `.lrclib`). The lyrics view shows a small
  tertiary "Lyrics from LRCLIB" line under the last line (iOS and tvOS), nothing for Plex.

## Architecture

```
SonidoKit
├── Lyrics/  LRCLIBClient (actor: URLSession, User-Agent + App-Id, Retry-After back-off)
│            LRCLIBCache (actor, files in Caches) · Lyrics.source
│            FallbackLyricsService: Plex → LRCLIB (conforms to LyricsService)
└── Library/ LyricsStore unchanged (an LRCLIB failure surfaces as PlexError.unreachable, not cached)
Shared/      LibrarySession builds the fallback service; LyricsScroller / PlainLyricsView get the
             source line
```

The App ID reaches SonidoKit through `LRCLIBClient.Configuration(appID:userAgent:)`, built in the
app from `Bundle.main` (Info.plist key `LRCLIBAppID`). Empty or missing → anonymous, still
identified by User-Agent.

## Steps

### 1. Kit: LRCLIB client and cache
- `LRCLIBClient.lyrics(title:artist:album:duration:)` → found / notFound / instrumental, with
  `Retry-After` handling. Fixtures: a real `/api/get` 200 (lyrics trimmed to a few lines, since the
  repo is public) and the real 404 body. Tests: request (query, headers), decoding, synced vs plain
  vs instrumental, 404, 429 back-off.
- `LRCLIBCache` with tests (round trip, 7-day expiry of "not found", per-server keys).

### 2. Kit + apps: fallback chain, source label, App ID
- `FallbackLyricsService`, `Lyrics.source`, `LibrarySession` wiring, the App ID in the Info.plist,
  the "Lyrics from LRCLIB" line on both platforms. Tests: Plex wins, Plex none → LRCLIB, Plex
  failure → no LRCLIB call, cache hit skips the network.

### 3. Docs
- `docs/plex-api/README.md` (lyrics fallback), `docs/vision.md`, a short `docs/lrclib.md` with the
  API findings above.

## Device test checklist
- A track with a local `.lrc`: unchanged, no source line.
- A track Plex has no lyrics for but LRCLIB does: lyrics button appears, line-synced, "Lyrics from
  LRCLIB" at the end. Seek and tap a line: in time (LRCLIB timings vary by upload).
- Play it again in airplane mode (Plex reachable on LAN): lyrics come from the cache.
- A track nobody has: no button, and a second play doesn't call LRCLIB (check the log).

## Open question (before implementing)
1. **Where the App ID lives.** LRCLIB documents the client-side App ID as **public** (it ships
   inside the app anyway; anyone can read it from the binary). Options:
   - **Commit it** in `Config/AppInfo.plist` *(recommended: simplest; every build, including
     a fresh clone, uses the registered limits)*;
   - or keep it out of git in the already-gitignored `Config/Secrets.xcconfig`, fed into the
     Info.plist by a build setting (fresh clones build anonymous).

Out of scope: a Settings switch (later), publishing lyrics to LRCLIB, `/api/search` fuzzy
matching when the duration doesn't match, word-synced LRCLIB `lyricsfile` parsing.
