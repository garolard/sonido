# Sonido for Android

The Android and Android TV port (Kotlin, Jetpack Compose, Material 3 Expressive themed with the
Ambient design language in `docs/design.md`). Both apps open an empty Ambient room for now.

Layout, mirroring `apple/`:

| Module | Mirrors | What |
|---|---|---|
| `core/` | `SonidoKit` | Plex client, models, playback, downloads, palette. No Android UI, JVM tests. |
| `design/` | `SonidoDesign` | Compose theme, tokens, `AmbientBackground`, components. |
| `app/` | `Sonido` | Phone and tablet app. |
| `tv/` | `SonidoTV` | Android TV app, focus-first, separate screens. |

Build and test from the repo root: `scripts/build.sh android`, `scripts/test.sh android`.
Requires Android SDK Platform 37.1 (compileSdk), JDK 17+. minSdk 31 (Android 12, the oldest
Android TV release we reach). The TV app shares the phone app's package and ships on Play's TV track.
