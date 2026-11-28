# Sonido App

## Why
The goal of Sonido is to repleace Plexamp as a muic client for Plex. Initially is a pet project for personal use in iPhone and Apple TV mainly.
Plexamp in iOS it's difficult to navigate mainly, its main screen is convoluted with items I rarely use and the amount of taps to reach a desired 
album or artist it's too much for me. I'd like to have something easier to navigate like Apple Music, focusing on the content itself rather than 
the whole music library.

## How I listen
- **Favorites first.** Main use: open my favorites and play from that short list, almost on loop, the way I use Apple Music's Favorites. Search and browsing matter, but come second.
  - In Plex, a favorite = a track rated 5 stars (the ❤️ in Plexamp). It syncs with every Plex client. No importing from Apple Music. I'll build the list up by hearting tracks in Sonido.
- **Radio from a track.** Start a temporary queue of similar tracks from any song. The server (QNAP NAS) can't run Plex sonic analysis, so Sonido builds its own radio: it scores the local library by artist, Plex's similar artists, genre, style, mood, era and favorites, then builds a varied queue that tops itself up as it plays. Works offline. **Not urgent.** Comes after favorites playback.
- **Apple TV = background music.** Start something and leave it playing. Now Playing has to look good from the couch; browsing comes second.

## Priorities
1. **First milestone:** open the app, see Favorites, tap to play, and have it feel good (artwork, Now Playing, background audio, lock screen and Control Center controls). iPhone first, Apple TV right after.
2. Browse/search, Up Next, and lyrics are implemented on iPhone and Apple TV. Lyrics include
   word-by-word playback when Plex has enhanced LRC and appear automatically in Apple TV ambient mode.
   Tracks Plex has no lyrics for fall back to LRCLIB (line-synced or plain).
3. **Offline playback (iPhone)** is implemented. The download button on Favorites, a playlist or an
   album keeps that collection on the phone. A pin follows its collection, and there is no
   automatic caching. With no server (airplane mode), the app opens with the downloads, and
   hearts and plays made offline reach Plex when it's back. Settings has "Download over
   cellular" (off by default), storage used and Remove All Downloads. Apple TV has no downloads.
   Radio is next.

## v1 scope
- In: favorites, browse/search, track radio, offline playback, synced and plain lyrics.
- Choosing: after sign-in the user picks one server (their own or one shared with them) and one of
  its music libraries; single choices are made without asking. Both can be changed in Settings.
- Out: CarPlay, playing from several servers or libraries at once, the Audiobooks library (hidden),
  any non-music Plex content.

## Library facts (dev server)
- Music library "Música": ~556 artists / 741 albums / 981 tracks. Mostly individual tracks rather than full albums, on purpose. Don't build an album-centric UI.
- Formats: AAC and MP3 (lossy). Direct play, no transcoding needed.
