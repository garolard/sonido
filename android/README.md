# Sonido for Android

Placeholder for the Android and Android TV port (Kotlin, Jetpack Compose, Material 3 Expressive
themed with the Ambient design language in `docs/design.md`). Nothing here yet.

Planned layout, mirroring `apple/`:

| Module | Mirrors | What |
|---|---|---|
| `core/` | `SonidoKit` | Plex client, models, playback, downloads, palette. No Android UI, JVM tests. |
| `design/` | `SonidoDesign` | Compose theme, tokens, `AmbientBackground`, components. |
| `app/` | `Sonido` | Phone and tablet app. |
| `tv/` | `SonidoTV` | Android TV app, focus-first, separate screens. |
