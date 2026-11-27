import Foundation

/// The library calls the stores need. `PlexClient` is the real one; tests stub it.
public protocol LibraryService: Sendable {
    func musicSections() async throws(PlexError) -> [MusicSection]
    func favorites(in section: MusicSection) async throws(PlexError) -> [Track]
    func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError)
    func search(_ query: String, in section: MusicSection, limit: Int) async throws(PlexError) -> SearchResults
    func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track]
    func tracks(ofAlbum album: Album) async throws(PlexError) -> [Track]
    func playlists() async throws(PlexError) -> [Playlist]
    func tracks(ofPlaylist playlist: Playlist) async throws(PlexError) -> [Track]
    func tracks(in section: MusicSection, sort: TrackSort, limit: Int?) async throws(PlexError) -> CatalogPage<Track>
    func artists(in section: MusicSection, sort: ArtistSort, limit: Int?) async throws(PlexError) -> CatalogPage<Artist>
    func albums(in section: MusicSection, sort: AlbumSort, limit: Int?) async throws(PlexError) -> CatalogPage<Album>
}

extension PlexClient: LibraryService {}

public enum LoadState: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case failed(PlexError)
}
