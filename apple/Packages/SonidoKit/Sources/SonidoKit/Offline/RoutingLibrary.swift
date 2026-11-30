import Foundation
import Synchronization

/// The library the stores use: Plex while it's reachable, the offline library when not. A Plex
/// call that finds the server gone is answered offline instead (a heart is queued, not lost)
/// and reported through `onUnreachable`, so connectivity can look again.
public final class RoutingLibrary: LibraryService {
    private let online: any LibraryService
    private let offline: any LibraryService
    private let onUnreachable: @Sendable () -> Void
    private let onlineFlag: Mutex<Bool>

    public init(
        online: any LibraryService, offline: any LibraryService, isOnline: Bool = true,
        onUnreachable: @escaping @Sendable () -> Void = {}
    ) {
        self.online = online
        self.offline = offline
        self.onUnreachable = onUnreachable
        onlineFlag = Mutex(isOnline)
    }

    public var isOnline: Bool { onlineFlag.withLock { $0 } }

    public func setOnline(_ isOnline: Bool) {
        onlineFlag.withLock { $0 = isOnline }
    }

    public func favorites(in section: MusicSection) async throws(PlexError) -> [Track] {
        try await route { library throws(PlexError) in try await library.favorites(in: section) }
    }

    public func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError) {
        try await route { library throws(PlexError) in try await library.setFavorite(isFavorite, trackID: trackID) }
    }

    public func search(_ query: String, in section: MusicSection, limit: Int) async throws(PlexError) -> SearchResults {
        try await route { library throws(PlexError) in try await library.search(query, in: section, limit: limit) }
    }

    public func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track] {
        try await route { library throws(PlexError) in try await library.tracks(ofArtist: artist, in: section) }
    }

    public func tracks(ofAlbum album: Album) async throws(PlexError) -> [Track] {
        try await route { library throws(PlexError) in try await library.tracks(ofAlbum: album) }
    }

    public func playlists() async throws(PlexError) -> [Playlist] {
        try await route { library throws(PlexError) in try await library.playlists() }
    }

    public func tracks(ofPlaylist playlist: Playlist) async throws(PlexError) -> [Track] {
        try await route { library throws(PlexError) in try await library.tracks(ofPlaylist: playlist) }
    }

    public func tracks(in section: MusicSection, sort: TrackSort, limit: Int?) async throws(PlexError)
        -> CatalogPage<Track>
    {
        try await route { library throws(PlexError) in try await library.tracks(in: section, sort: sort, limit: limit) }
    }

    public func artists(in section: MusicSection, sort: ArtistSort, limit: Int?) async throws(PlexError)
        -> CatalogPage<Artist>
    {
        try await route { library throws(PlexError) in try await library.artists(in: section, sort: sort, limit: limit) }
    }

    public func albums(in section: MusicSection, sort: AlbumSort, limit: Int?) async throws(PlexError)
        -> CatalogPage<Album>
    {
        try await route { library throws(PlexError) in try await library.albums(in: section, sort: sort, limit: limit) }
    }

    // MARK: Routing

    private func route<T>(_ call: (any LibraryService) async throws(PlexError) -> T) async throws(PlexError) -> T {
        guard isOnline else { return try await call(offline) }
        do {
            return try await call(online)
        } catch .unreachable {
            serverWentAway()
            return try await call(offline)
        }
    }

    private func serverWentAway() {
        setOnline(false)
        onUnreachable()
    }
}
