import Foundation
import Observation

/// One row of the Library home.
public struct Shelf<Item: Sendable>: Sendable {
    public var items: [Item] = []
    public var state: LoadState = .idle

    public init() {}
}

/// The Library home (shelves) and the factories for every list you can open from it or from
/// Search: an artist's, album's or playlist's tracks and the see-all lists.
@Observable
@MainActor
public final class LibraryStore {
    public private(set) var recentTracks = Shelf<Track>()
    public private(set) var playlists = Shelf<Playlist>()
    public private(set) var topArtists = Shelf<Artist>()
    public private(set) var recentAlbums = Shelf<Album>()
    /// Every track in the library ("All tracks (981)"), known once the shelves load.
    public private(set) var trackCount: Int?

    @ObservationIgnored private let library: any LibraryService
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var section: MusicSection?

    /// Items per shelf.
    public static let shelfSize = 20

    public init(library: any LibraryService, defaults: UserDefaults = .standard) {
        self.library = library
        self.defaults = defaults
    }

    /// Nothing has been asked for yet.
    public var isIdle: Bool { recentTracks.state == .idle }

    /// Every shelf failed and none has anything to show.
    public var failure: PlexError? {
        let states = [recentTracks.state, playlists.state, topArtists.state, recentAlbums.state]
        let errors = states.compactMap { state -> PlexError? in
            if case .failed(let error) = state { return error }
            return nil
        }
        let empty = recentTracks.items.isEmpty && playlists.items.isEmpty && topArtists.items.isEmpty
            && recentAlbums.items.isEmpty
        return errors.count == states.count && empty ? errors.first : nil
    }

    /// Loads every shelf at once. Each row succeeds or fails on its own, and rows already on
    /// screen stay there while refreshing.
    public func refresh() async {
        markLoading()
        let section: MusicSection
        do {
            section = try await resolveSection()
        } catch {
            fail(with: error)
            return
        }
        let library = library
        let size = Self.shelfSize
        async let tracks = Self.result { () async throws(PlexError) in
            try await library.tracks(in: section, sort: .recentlyAdded, limit: size)
        }
        async let playlists = Self.result { () async throws(PlexError) in try await library.playlists() }
        async let artists = Self.result { () async throws(PlexError) in
            try await library.artists(in: section, sort: .mostPlayed, limit: size)
        }
        async let albums = Self.result { () async throws(PlexError) in
            try await library.albums(in: section, sort: .recentlyAdded, limit: size)
        }

        let tracksResult = await tracks
        if case .success(let page) = tracksResult { trackCount = page.total }
        apply(tracksResult.map(\.items), to: &recentTracks)
        apply(await playlists, to: &self.playlists)
        apply((await artists).map(\.items), to: &topArtists)
        apply((await albums).map(\.items), to: &recentAlbums)
    }

    // MARK: Lists

    /// An artist's tracks, most played first.
    public func trackList(for artist: Artist) -> TrackListStore {
        TrackListStore { [library] () async throws(PlexError) -> [Track] in
            try await library.tracks(ofArtist: artist, in: self.resolveSection())
        }
    }

    /// An album's tracks, in album order.
    public func trackList(for album: Album) -> TrackListStore {
        TrackListStore { [library] () async throws(PlexError) -> [Track] in
            try await library.tracks(ofAlbum: album)
        }
    }

    /// A playlist's tracks, in playlist order.
    public func trackList(for playlist: Playlist) -> TrackListStore {
        TrackListStore { [library] () async throws(PlexError) -> [Track] in
            try await library.tracks(ofPlaylist: playlist)
        }
    }

    /// Every artist. A–Z by default.
    public func allArtists() -> CatalogListStore<Artist, ArtistSort> {
        CatalogListStore(
            defaultSort: .title, alphabetical: [.title], title: \.title, defaults: defaults,
            key: "librarySort.artists"
        ) { [library] (sort: ArtistSort) async throws(PlexError) -> [Artist] in
            try await library.artists(in: self.resolveSection(), sort: sort, limit: nil).items
        }
    }

    /// Every album. Recently added by default.
    public func allAlbums() -> CatalogListStore<Album, AlbumSort> {
        CatalogListStore(
            defaultSort: .recentlyAdded, alphabetical: [.title], title: \.title, defaults: defaults,
            key: "librarySort.albums"
        ) { [library] (sort: AlbumSort) async throws(PlexError) -> [Album] in
            try await library.albums(in: self.resolveSection(), sort: sort, limit: nil).items
        }
    }

    /// Every track. Recently added by default.
    public func allTracks() -> CatalogListStore<Track, TrackSort> {
        CatalogListStore(
            defaultSort: .recentlyAdded, alphabetical: [.title], title: \.title, defaults: defaults,
            key: "librarySort.tracks"
        ) { [library] (sort: TrackSort) async throws(PlexError) -> [Track] in
            try await library.tracks(in: self.resolveSection(), sort: sort, limit: nil).items
        }
    }

    // MARK: Private

    private func markLoading() {
        if recentTracks.items.isEmpty { recentTracks.state = .loading }
        if playlists.items.isEmpty { playlists.state = .loading }
        if topArtists.items.isEmpty { topArtists.state = .loading }
        if recentAlbums.items.isEmpty { recentAlbums.state = .loading }
    }

    private func fail(with error: PlexError) {
        recentTracks.state = .failed(error)
        playlists.state = .failed(error)
        topArtists.state = .failed(error)
        recentAlbums.state = .failed(error)
    }

    private func apply<Item>(_ result: Result<[Item], PlexError>, to shelf: inout Shelf<Item>) {
        switch result {
        case .success(let items):
            shelf.items = items
            shelf.state = .loaded
        case .failure(let error):
            shelf.state = .failed(error)
        }
    }

    private nonisolated static func result<T: Sendable>(
        _ operation: @Sendable () async throws(PlexError) -> T
    ) async -> Result<T, PlexError> {
        do {
            return .success(try await operation())
        } catch {
            return .failure(error)
        }
    }

    func resolveSection() async throws(PlexError) -> MusicSection {
        if let section { return section }
        guard let primary = MusicSection.primary(in: try await library.musicSections()) else {
            throw .noMusicLibrary
        }
        section = primary
        return primary
    }
}
