import Foundation
@testable import SonidoKit

/// Library stub backed by the real fixtures. Searches can be held mid-flight to test ordering.
actor StubLibrary: LibraryService {
    var favoritesResult: Result<[Track], PlexError>
    var sectionsResult: Result<[MusicSection], PlexError> = .success([MusicSection(id: "3", title: "Música")])
    var setFavoriteError: PlexError?
    private(set) var setFavoriteCalls: [(Bool, String)] = []
    private(set) var sectionCalls = 0

    var searchResults: [String: Result<SearchResults, PlexError>] = [:]
    private(set) var searchCalls: [String] = []
    private var heldQueries: Set<String> = []
    private var held: [String: CheckedContinuation<Void, Never>] = [:]

    var trackListResult: Result<[Track], PlexError> = .success([])
    private(set) var artistCalls: [String] = []
    private(set) var albumCalls: [String] = []
    private(set) var playlistCalls: [String] = []

    var playlistsResult: Result<[Playlist], PlexError> = .success([])
    var tracksPage: Result<CatalogPage<Track>, PlexError> = .success(CatalogPage(items: [], total: 0))
    var artistsPage: Result<CatalogPage<Artist>, PlexError> = .success(CatalogPage(items: [], total: 0))
    var albumsPage: Result<CatalogPage<Album>, PlexError> = .success(CatalogPage(items: [], total: 0))
    /// Every listing request, e.g. "tracks recentlyAdded 20", "artists title all".
    private(set) var listingCalls: [String] = []

    init(favorites: Result<[Track], PlexError> = .success([])) { favoritesResult = favorites }

    static func realFavorites() throws -> [Track] {
        try JSONDecoder().decode(PlexResponse<PlexTrackDTO>.self, from: Fixture.data("favorites-items"))
            .container.items.map(Track.init)
    }

    func musicSections() async throws(PlexError) -> [MusicSection] {
        sectionCalls += 1
        return try sectionsResult.get()
    }
    func favorites(in section: MusicSection) async throws(PlexError) -> [Track] { try favoritesResult.get() }
    func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError) {
        setFavoriteCalls.append((isFavorite, trackID))
        if let setFavoriteError { throw setFavoriteError }
    }

    func search(_ query: String, in section: MusicSection, limit: Int) async throws(PlexError) -> SearchResults {
        searchCalls.append(query)
        if heldQueries.contains(query) {
            await withCheckedContinuation { held[query] = $0 }
        }
        return try (searchResults[query] ?? .success(.empty)).get()
    }

    func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track] {
        artistCalls.append(artist.id)
        return try trackListResult.get()
    }

    func tracks(ofAlbum album: Album) async throws(PlexError) -> [Track] {
        albumCalls.append(album.id)
        return try trackListResult.get()
    }

    func playlists() async throws(PlexError) -> [Playlist] { try playlistsResult.get() }

    func tracks(ofPlaylist playlist: Playlist) async throws(PlexError) -> [Track] {
        playlistCalls.append(playlist.id)
        return try trackListResult.get()
    }

    func tracks(in section: MusicSection, sort: TrackSort, limit: Int?) async throws(PlexError) -> CatalogPage<Track> {
        listingCalls.append("tracks \(sort) \(limit.map(String.init) ?? "all")")
        return try tracksPage.get()
    }

    func artists(in section: MusicSection, sort: ArtistSort, limit: Int?) async throws(PlexError) -> CatalogPage<Artist> {
        listingCalls.append("artists \(sort) \(limit.map(String.init) ?? "all")")
        return try artistsPage.get()
    }

    func albums(in section: MusicSection, sort: AlbumSort, limit: Int?) async throws(PlexError) -> CatalogPage<Album> {
        listingCalls.append("albums \(sort) \(limit.map(String.init) ?? "all")")
        return try albumsPage.get()
    }

    func set(playlists: Result<[Playlist], PlexError>) { playlistsResult = playlists }
    func set(tracksPage: Result<CatalogPage<Track>, PlexError>) { self.tracksPage = tracksPage }
    func set(artistsPage: Result<CatalogPage<Artist>, PlexError>) { self.artistsPage = artistsPage }
    func set(albumsPage: Result<CatalogPage<Album>, PlexError>) { self.albumsPage = albumsPage }

    func set(favorites: Result<[Track], PlexError>) { favoritesResult = favorites }
    func set(sections: Result<[MusicSection], PlexError>) { sectionsResult = sections }
    func failToggles(with error: PlexError?) { setFavoriteError = error }
    func set(search query: String, _ result: Result<SearchResults, PlexError>) { searchResults[query] = result }
    func set(trackList: Result<[Track], PlexError>) { trackListResult = trackList }

    /// The next search for `query` waits until `release(query)`.
    func hold(_ query: String) { heldQueries.insert(query) }
    func isHolding(_ query: String) -> Bool { held[query] != nil }
    func release(_ query: String) {
        heldQueries.remove(query)
        held.removeValue(forKey: query)?.resume()
    }
}
