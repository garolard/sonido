<p align="center"><img alt="Sonido Icon" src="https://github.com/garolard/sonido/blob/main/apple/Sonido/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png?raw=true" width="128" />
<hr />
<a href="https://altstore.io/source/github.com/garolard/sonido/releases/latest/download/altstore-source.json?app=com.devs4fun.sonido" style="display: inline-block;">
    <img src="https://github.com/garolard/sonido/blob/main/screenshots/DownloadBadge_light.png" alt="Download on AltStore" style="width: 245px; height: 82px; vertical-align: middle; object-fit: contain;" />
</a>
</p>

# Sonido

Sonido is a native music player for Plex. It gives your Plex music library a focused home on
iPhone, iPad, and Apple TV, with favorites, browsing, search, lyrics, and playback controls. Sonido
is for music only; it does not expose Plex movies, shows, or photos.

## Screenshots

| iPhone · Plex sign-in | Apple TV · Plex sign-in |
| --- | --- |
| <img src="screenshots/ios-sign-in.png" alt="Sonido on iPhone" width="280"> | <img src="screenshots/tvos-sign-in.png" alt="Sonido on Apple TV" width="640"> |

## What can it do now?

- Sign in with Plex, then choose one Plex server and one music library.
- View and play Plex Favorites. Changes to favorites sync with Plex.
- Browse recently added tracks, playlists, artists, albums, and the full track list.
- Search tracks, artists, albums, and playlists, with recent searches.
- Play music in the background with a queue, Up Next, shuffle, repeat, seeking, and system media
  controls.
- View Plex lyrics, including synced lyrics. If Plex has no lyrics, Sonido can look them up on
  LRCLIB.
- On iPhone and iPad, download Favorites, albums, and playlists for offline listening. Favorites
  and plays made offline sync to Plex when the server is reachable again.
- Use an artwork-tinted interface on iOS and a remote-friendly, focus-based experience on Apple TV.
  Apple TV Now Playing can move into an ambient display with lyrics when available.

Offline downloads are available on iPhone and iPad; Apple TV does not support downloads. Track
radio is not implemented yet.

## What it _can't_ do (yet)?
* Playlist management (create, modify or delete, only through Favoriting a track)
* Single track download for offline playback
* Radio Mixes/Sonic Analysis

## Platforms

| Platform | Support | Minimum OS target |
| --- | --- | --- |
| iPhone | Yes | iOS 27.2 |
| iPad | Yes | iPadOS 27.2 |
| Apple TV | Yes | tvOS 27.2 |

## Build

Requires Xcode 27.2 or later.

```sh
scripts/build.sh ios    # iOS Simulator
scripts/build.sh tv     # tvOS Simulator
scripts/build.sh apple  # both Apple app targets
```

Run the SonidoKit tests with:

```sh
scripts/test.sh apple
```
