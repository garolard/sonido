import Foundation

/// A Plex artist.
public struct Artist: Identifiable, Hashable, Sendable {
    /// Plex `ratingKey`.
    public let id: String
    public let title: String
    public let artworkPath: String?

    public init(id: String, title: String, artworkPath: String?) {
        self.id = id
        self.title = title
        self.artworkPath = artworkPath
    }
}

/// A Plex album. The library is track-centric, so albums are a secondary way in.
public struct Album: Identifiable, Hashable, Sendable {
    /// Plex `ratingKey`.
    public let id: String
    public let title: String
    /// The album artist (Plex `parentTitle`).
    public let artist: String
    public let year: Int?
    public let artworkPath: String?

    public init(id: String, title: String, artist: String, year: Int?, artworkPath: String?) {
        self.id = id
        self.title = title
        self.artist = artist
        self.year = year
        self.artworkPath = artworkPath
    }
}

/// One search, music only. Each list keeps Plex's relevance order.
public struct SearchResults: Hashable, Sendable {
    public var tracks: [Track]
    public var artists: [Artist]
    public var albums: [Album]

    public init(tracks: [Track] = [], artists: [Artist] = [], albums: [Album] = []) {
        self.tracks = tracks
        self.artists = artists
        self.albums = albums
    }

    public static let empty = SearchResults()

    public var isEmpty: Bool { tracks.isEmpty && artists.isEmpty && albums.isEmpty }
}

extension Artist {
    init(_ dto: PlexDirectoryItemDTO) {
        self.init(id: dto.ratingKey, title: dto.title, artworkPath: dto.thumb)
    }
}

extension Album {
    init(_ dto: PlexDirectoryItemDTO) {
        self.init(
            id: dto.ratingKey, title: dto.title, artist: dto.parentTitle ?? "", year: dto.year,
            artworkPath: dto.thumb ?? dto.parentThumb)
    }
}
