import Foundation

/// The library calls the stores need. `PlexClient` is the real one; tests stub it.
public protocol LibraryService: Sendable {
    func musicSections() async throws(PlexError) -> [MusicSection]
    func favorites(in section: MusicSection) async throws(PlexError) -> [Track]
    func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError)
}

extension PlexClient: LibraryService {}

public enum LoadState: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case failed(PlexError)
}
