import Foundation
import Synchronization

/// The library the stores use: Plex while it's reachable, the offline library when not. A Plex
/// call that finds the server gone is answered offline instead (a heart is queued, not lost)
/// and reported through `onUnreachable`, so connectivity can look again.
public final class RoutingLibrary: LibraryService {
    private struct State {
        var isOnline: Bool
        /// The real library, standing in for `MusicSection.offline` once the server is back.
        var section: MusicSection?
    }

    private let online: any LibraryService
    private let offline: any LibraryService
    private let onUnreachable: @Sendable () -> Void
    private let state: Mutex<State>

    public init(
        online: any LibraryService, offline: any LibraryService, isOnline: Bool = true,
        onUnreachable: @escaping @Sendable () -> Void = {}
    ) {
        self.online = online
        self.offline = offline
        self.onUnreachable = onUnreachable
        state = Mutex(State(isOnline: isOnline))
    }

    public var isOnline: Bool { state.withLock(\.isOnline) }

    public func setOnline(_ isOnline: Bool) {
        state.withLock { $0.isOnline = isOnline }
    }

    public func musicSections() async throws(PlexError) -> [MusicSection] {
        try await route { library throws(PlexError) in try await library.musicSections() }
    }

    public func favorites(in section: MusicSection) async throws(PlexError) -> [Track] {
        try await route(section) { library, section throws(PlexError) in try await library.favorites(in: section) }
    }

    public func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError) {
        try await route { library throws(PlexError) in try await library.setFavorite(isFavorite, trackID: trackID) }
    }

    public func search(_ query: String, in section: MusicSection, limit: Int) async throws(PlexError) -> SearchResults {
        try await route(section) { library, section throws(PlexError) in try await library.search(query, in: section, limit: limit) }
    }

    public func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track] {
        try await route(section) { library, section throws(PlexError) in try await library.tracks(ofArtist: artist, in: section) }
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
        try await route(section) { library, section throws(PlexError) in try await library.tracks(in: section, sort: sort, limit: limit) }
    }

    public func artists(in section: MusicSection, sort: ArtistSort, limit: Int?) async throws(PlexError)
        -> CatalogPage<Artist>
    {
        try await route(section) { library, section throws(PlexError) in try await library.artists(in: section, sort: sort, limit: limit) }
    }

    public func albums(in section: MusicSection, sort: AlbumSort, limit: Int?) async throws(PlexError)
        -> CatalogPage<Album>
    {
        try await route(section) { library, section throws(PlexError) in try await library.albums(in: section, sort: sort, limit: limit) }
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

    /// A call that takes a library section: online, the offline stand-in becomes the real one.
    private func route<T>(_ section: MusicSection, _ call: (any LibraryService, MusicSection) async throws(PlexError) -> T)
        async throws(PlexError) -> T
    {
        guard isOnline else { return try await call(offline, section) }
        do {
            return try await call(online, try await realSection(for: section))
        } catch .unreachable {
            serverWentAway()
            return try await call(offline, section)
        }
    }

    private func realSection(for section: MusicSection) async throws(PlexError) -> MusicSection {
        guard section == .offline else { return section }
        if let known = state.withLock(\.section) { return known }
        guard let primary = MusicSection.primary(in: try await online.musicSections()) else { throw .noMusicLibrary }
        state.withLock { $0.section = primary }
        return primary
    }

    private func serverWentAway() {
        setOnline(false)
        onUnreachable()
    }
}
