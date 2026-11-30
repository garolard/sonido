import SonidoKit
import SwiftUI

/// The screen for a `Route`, wherever it's pushed from (Library or Search).
struct RouteDestination: View {
    let route: Route
    @Environment(LibraryStore.self) private var library

    var body: some View {
        switch route {
        case .artist(let artist): ArtistView(artist: artist, tracks: library.trackList(for: artist))
        case .album(let album): AlbumView(album: album, tracks: library.trackList(for: album))
        case .playlist(let playlist): PlaylistView(playlist: playlist, tracks: library.trackList(for: playlist))
        case .allPlaylists: PlaylistGridView()
        case .allArtists: ArtistListView(store: library.allArtists())
        case .allAlbums: AlbumListView(store: library.allAlbums())
        case .allTracks: AllTracksView(store: library.allTracks())
        }
    }
}

extension View {
    /// Registers every `Route` screen on the enclosing `NavigationStack`.
    func routeDestinations() -> some View {
        navigationDestination(for: Route.self) { RouteDestination(route: $0) }
    }
}
