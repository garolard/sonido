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

/// A Plex audio playlist.
public struct Playlist: Identifiable, Hashable, Sendable {
    /// Plex `ratingKey`.
    public let id: String
    public let title: String
    /// A Plex smart playlist (a saved filter, e.g. "Recently Played").
    public let isSmart: Bool
    public let trackCount: Int
    public let duration: TimeInterval
    /// The playlist's own image, else Plex's mosaic of its tracks.
    public let artworkPath: String?

    public init(id: String, title: String, isSmart: Bool, trackCount: Int, duration: TimeInterval, artworkPath: String?) {
        self.id = id
        self.title = title
        self.isSmart = isSmart
        self.trackCount = trackCount
        self.duration = duration
        self.artworkPath = artworkPath
    }
}

/// One search, music only. Each list keeps Plex's relevance order.
public struct SearchResults: Hashable, Sendable {
    public var tracks: [Track]
    public var playlists: [Playlist]
    public var artists: [Artist]
    public var albums: [Album]
    /// Record labels matching the query, with their albums. Online only.
    public var labels: [LabelResult]

    public init(
        tracks: [Track] = [], playlists: [Playlist] = [], artists: [Artist] = [], albums: [Album] = [],
        labels: [LabelResult] = []
    ) {
        self.tracks = tracks
        self.playlists = playlists
        self.artists = artists
        self.albums = albums
        self.labels = labels
    }

    public static let empty = SearchResults()

    public var isEmpty: Bool {
        tracks.isEmpty && playlists.isEmpty && artists.isEmpty && albums.isEmpty && labels.isEmpty
    }
}

/// A record label (Plex's album `studio`) and the albums released on it, newest first.
public struct LabelResult: Identifiable, Hashable, Sendable {
    public let name: String
    public let albums: [Album]
    public var id: String { name }

    public init(name: String, albums: [Album]) {
        self.name = name
        self.albums = albums
    }
}

/// Some or all of a library listing, with the library's total.
public struct CatalogPage<Item: Sendable>: Sendable {
    public let items: [Item]
    public let total: Int

    public init(items: [Item], total: Int) {
        self.items = items
        self.total = total
    }
}

/// How a list of tracks is ordered.
public enum TrackSort: String, CaseIterable, Sendable {
    case recentlyAdded, title, mostPlayed
}

public enum ArtistSort: String, CaseIterable, Sendable {
    case title, mostPlayed
}

public enum AlbumSort: String, CaseIterable, Sendable {
    case title, recentlyAdded
}

extension TrackSort {
    var plexValue: String {
        switch self {
        case .recentlyAdded: "addedAt:desc"
        case .title: "titleSort"
        case .mostPlayed: "viewCount:desc"
        }
    }
}

extension ArtistSort {
    var plexValue: String {
        switch self {
        case .title: "titleSort"
        case .mostPlayed: "viewCount:desc"
        }
    }
}

extension AlbumSort {
    var plexValue: String {
        switch self {
        case .title: "titleSort"
        case .recentlyAdded: "addedAt:desc"
        }
    }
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

extension Playlist {
    init(_ dto: PlexPlaylistDTO) {
        self.init(
            id: dto.ratingKey, title: dto.title, isSmart: dto.smart ?? false, trackCount: dto.leafCount ?? 0,
            duration: TimeInterval(dto.duration ?? 0) / 1000, artworkPath: dto.thumb ?? dto.composite)
    }

    /// Whether a smart playlist's rule (its `content` URI) is exactly Plex's ❤️ Tracks: the heart
    /// rule and nothing else. "Fresh ❤️" adds a date filter, so it isn't. Checked by rule rather
    /// than by title, which Plex may translate.
    static func isFavoritesRule(_ content: String?) -> Bool {
        // Plex encodes the whole path once more (`?` → %3F, `&` → %26, `>>` → %253E%253E).
        guard let content = content.map({ $0.removingPercentEncoding ?? $0 }), let mark = content.firstIndex(of: "?")
        else { return false }
        let structural: Set<String> = ["type", "group", "having", "sort"]
        let filters = content[content.index(after: mark)...].split(separator: "&").compactMap { pair -> (String, String)? in
            let decoded = String(pair).removingPercentEncoding ?? String(pair)
            guard let equals = decoded.firstIndex(of: "=") else { return nil }
            return (String(decoded[..<equals]), String(decoded[decoded.index(after: equals)...]))
        }
        .filter { !structural.contains($0.0) }
        return filters.count == 1 && filters[0].0 == "track.userRating>>"
            && filters[0].1 == String(Int(favoriteRatingThreshold))
    }
}
