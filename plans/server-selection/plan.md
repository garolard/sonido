# Plan: Server and library selection

> `/plan → /generate → /implement`. One commit per step below.

## Context

Today sign-in goes straight from the plex.tv code to the first **owned** server and its first
music library (`MusicSection.primary`). Nothing can be chosen, and shared servers are never seen.
This adds a short setup flow between sign-in and Favorites: **pick a server, then pick a music
library**. It's a detour from the vision's v1 scope ("Out: multiple servers"). Sonido still uses one
server and one library at a time. What's new is that the user chooses which.

Decisions made with the user:
1. **One library at a time.** No merging of sections. Each store keeps working on one `MusicSection`.
2. **Owned and shared servers** are listed. Shared ones are labelled with their owner.
3. **Single choices are skipped.** One server → connect to it without asking. One music library
   (after hiding Audiobooks) → use it without asking. The common case stays zero-tap.
4. **Changeable later.** iOS Settings and the tvOS account menu get Server and Library entries
   that open the same pickers.

## Findings

- **plex.tv already returns shared servers.** `/api/v2/resources` (fixture `plextv-resources.json`)
  has the owned NAS (`owned: true`, `sourceTitle: null`) and a shared server (`owned: false`,
  `sourceTitle: "friend-user"`, its own `accessToken`), plus a Plexamp client to ignore
  (`provides` has no `server`). `presence` and `lastSeenAt` say whether a server is online right now.
  `ServerDiscovery.ownedServer` keeps the first owned server and drops everything else.
- **Connecting already works for any server.** `ServerDiscovery.connect(to:)` uses the resource's
  own `accessToken` and connections, so it works for shared servers unchanged.
- **Reconnecting assumes the owned server.** `SessionService.restoreSession()` falls back to
  `ownedServer` when the saved address stops answering, and so does the `reconnect` closure in
  `LibrarySession`. With a shared server picked, that would quietly move the user to the wrong server.
  It has to look up the saved `machineIdentifier` instead.
- **The library is chosen in four places.** `FavoritesStore`, `LibraryStore` and `SearchStore`
  each run their own `resolveSection()` → `MusicSection.primary(in:)`, and `RoutingLibrary`
  swaps the `MusicSection.offline` stand-in for `primary` once online. A saved section passed in at
  init replaces all four, and the `.offline` stand-in goes away: `OfflineLibrary` ignores the
  section argument anyway, and the saved section exists even when launching in airplane mode.
- **Nothing saves the library.** `AccountStore` keeps the client id, account token and
  `ServerConnection` (Keychain). The chosen section needs to be saved next to them, and cleared
  when the server changes or on sign-out.
- **Sections fixture:** `sections.json` has two `artist` sections, `Audiolibros` (excluded by
  `MusicSection.excludedTitles`) and `Música`. On the dev server the library step is therefore
  skipped. The server step shows, because the account has two servers.
- **Downloads and pending actions are per server** (`DownloadEngine.defaultDirectory(server:)`,
  `PendingActions.defaultFile(server:)`), so switching servers keeps each server's downloads apart.
  They are *not* per library: see Risks.
- `AppModel` and `LibrarySession` live in `Shared/`. The pickers' logic belongs in SonidoKit
  (an `@Observable` model, testable on macOS). iOS and tvOS get separate views.

## Behaviour

### Flow
1. Sign in with the code, as today.
2. **Servers.** Sonido loads the account's servers (owned first, then shared, each group by
   name). With exactly one, it connects to it directly. Otherwise the server picker shows.
3. Tapping a server connects (probes its addresses; a spinner shows on that row). If none of its
   addresses answer, the row shows "Couldn't reach this server" and the list stays.
4. **Libraries.** Sonido loads the server's music libraries, without the excluded ones. With
   exactly one, it's used directly. With none, the screen says "No music library on this server",
   with a way back to Servers when there's more than one server. Otherwise the library picker shows.
5. Picking a library saves server + library and opens Favorites.

### Server picker
- Title (display): **Choose a server**. Subtitle: "Sonido plays from one server at a time."
- A row per server: a `server.rack` icon tile, the name, and a detail line:
  "Your server · Online", "Shared by friend-user · Online", or "… · Last seen 3 days ago" when
  `presence` is false. Offline servers can still be tapped (`presence` can be stale).
- The current server (when opened from Settings) has a checkmark.
- A secondary **Sign Out** button at the bottom during first setup. From Settings, it's **Cancel**.

### Library picker
- Title: **Choose a library**. Subtitle: the server name.
- A row per music library: a `music.note.house` icon tile and the title. Checkmark on the current one.
- Back to Servers when the account has more than one server. Cancel from Settings.
- **Downloads warning (iOS, from Settings only):** when Favorites is pinned and the user picks a
  *different* library on the *same* server, a confirmation asks first: "Change Library?
  Downloaded favorites from Música will be removed. Downloaded playlists and albums stay."
  Buttons: *Change Library* (destructive) and *Cancel*. There's no warning on tvOS (no downloads),
  on a server switch (downloads are per server), or when Favorites isn't pinned.

### Changing later
- **iOS:** `SettingsSheet` gets a first card, **Plex**, with two rows, *Server* (current name)
  and *Library* (current title), each with a chevron. Tapping opens the picker full screen at
  that step (Library goes straight to the library picker for the current server).
- **tvOS:** the account `Menu` in `TVFavoritesView` gets *Change Server* and *Change Library*
  above Sign Out.
- The current session keeps playing while the picker is open. Cancel goes back to it unchanged.
  Choosing the same server and library also changes nothing. Any other choice tears the session
  down (playback stops) and builds a new one, as sign-out does today.

### Launch
- Saved server + library → as today (probe the saved address, else ask plex.tv for **that**
  server by `machineIdentifier`).
- Saved server but no library (installs from before this change): run the library step. On the
  dev server it auto-picks Música, so upgrading is invisible.
- The saved server no longer appears on plex.tv (unshared, removed): clear it and show the server
  picker.
- Offline launch with downloads: unchanged, using the saved library.

## Design

Ambient rules apply (see `docs/design.md`). Nothing new in SonidoDesign beyond reusing tokens:
- Background `AmbientBackground(palette: .fallback)` (no artwork yet), as `SignInView`.
- Rows go in the same token-built card as `SettingsSheet` (12% fill, hairline border,
  `Radius.card`), not a `List`. Row height ≥ `Sizes.tapTarget`. Icon tile: rounded square
  `Radius.row` at 12% fill, SF Symbol semibold, secondary text colour. Name `.body .semibold`,
  detail `.caption` tertiary. Trailing: spinner while connecting, else a checkmark for the
  current choice, else a tertiary chevron.
- Errors under the row as `.caption` secondary with `exclamationmark.triangle`. No pink anywhere
  (pink is favorites only).
- tvOS: full-width focusable rows (the `sonidoSecondary` capsule style), tvOS margin 80, display
  title at the tvOS display size. Focus starts on the current choice, or the first row.
- VoiceOver: each row reads "Home NAS, your server, online, selected".

## Steps

1. **Kit: list servers.** `ServerDiscovery.servers(accountToken:)` returns every server resource
   (owned and shared, sorted owned-first then by name). New public `PlexServer` (id =
   `clientIdentifier`, name, `owner: String?` from `sourceTitle`, `isOwned`, `isOnline` from
   `presence`, `lastSeen`) wraps the DTO for the UI. `server(id:accountToken:)` finds one by
   machine id, or throws `.noServer`. `ownedServer` is removed. Tests: the resources fixture gives
   [Home NAS (owned), Shared Server (friend-user)], with the Plexamp client dropped. Lookup by id
   works for the shared one. `noServer` message becomes "No Plex servers on this account."
2. **Kit: save the library, split sign-in.** `MusicSection: Codable`. `AccountStore.musicSection`
   (Keychain, cleared by `signOut` and whenever `server` is set to a different machine id).
   `SessionService`: `completeSignIn` saves the token only. New `servers()`,
   `connect(to: PlexServer)`, `musicSections(on: ServerConnection)` (filters `excludedTitles`) and
   `choose(server:section:)` (saves both). `restoreSession()` looks up the saved machine id
   instead of `ownedServer`, and returns the saved section too (it may be nil).
   `isSignedIn` = token present. Tests with the in-memory store and stub transport.
3. **Kit: `ServerSetupModel`.** `@Observable @MainActor` state for the two pickers, used by both
   apps. States `loadingServers → servers([PlexServer]) → connecting(id) → loadingLibraries →
   libraries(ServerConnection, [MusicSection]) → finished(ServerConnection, MusicSection)`, plus
   per-row errors and a `noMusicLibrary` state. It can start at either step (Settings › Library
   starts at libraries for the current connection), applies the skip-single-choice rules, and
   knows `canGoBackToServers`. It marks the current server and library. Tests drive it with a stub
   `SessionService` seam (protocol for the four calls): skip rules, unreachable row, no library,
   back navigation, start at libraries.
4. **Kit: stores take the section.** `FavoritesStore`, `LibraryStore`, `SearchStore` take a
   `MusicSection` at init. `resolveSection()` is removed from each, along with
   `MusicSection.primary` and `.offline`. `RoutingLibrary` drops its section swap. Existing store
   and offline tests are updated to pass a section.
5. **Shared: AppModel phases.** New phase `.setup(ServerSetupModel)` between sign-in and
   `.ready`. `start()` and `beginSignIn()` go to setup when the server or library is missing.
   `LibrarySession` takes the `MusicSection`, and its `reconnect` uses the saved machine id.
   `AppModel.changeServer()` / `changeLibrary()` return a `ServerSetupModel` for a presented
   picker, and `apply(_ finished:)` swaps the session unless nothing changed. `scripts/build.sh all`.
6. **iOS: pickers.** `ServerSetupView` (one view switching on the model's state:
   `ServerPickerList`, `LibraryPickerList`, loading, no-library message) used by `RootView` for
   `.setup` and by `SettingsSheet`'s new **Plex** card through `.fullScreenCover`. It includes the
   library-switch downloads warning (`DownloadStore` reports whether Favorites is pinned).
   **STOP (UI), screenshots on the simulator.**
7. **tvOS: pickers.** `TVServerSetupView` with the same states, focus-first rows. `TVRootView`
   handles `.setup`. *Change Server* / *Change Library* in the `TVFavoritesView` menu present it
   full screen. **STOP (UI), screenshots on the simulator.**
8. **Docs.** `docs/design.md` (Components: `ServerSetupView`, `SettingsSheet`'s Plex card),
   `docs/vision.md` (v1 scope: choose one server and one library; still no multi-server merging),
   `docs/plex-api/README.md` (resources: owned vs shared, `sourceTitle`, `presence`).

## Risks and open points

- **Downloads after a library switch on the same server.** Downloads are per server, not per
  library. A pinned Favorites follows the *new* library's favorites, so the old library's favorite
  downloads would be deleted at the next refresh. Playlists are server-wide and albums keep their
  ids, so those pins survive. **Decided:** accept this and warn in the library picker (see
  Behaviour). Per-library download folders only if someone asks for them later.
- **Shared servers reached only through relay** are slow but work, since `connect` already ranks
  relay last.
- **A library deleted on the server** while saved: requests fail with `http(404)`. Out of scope
  for now (Sign Out or Settings › Library recovers).
- tvOS has no downloads, so no warning there.
