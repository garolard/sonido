import Foundation

// Wire types for Plex JSON. Internal: the rest of the app only sees domain models.

struct PlexResponse<Item: Decodable>: Decodable {
    let container: PlexContainer<Item>
    enum CodingKeys: String, CodingKey { case container = "MediaContainer" }
}

struct PlexContainer<Item: Decodable>: Decodable {
    let size: Int?
    let totalSize: Int?
    /// Plex puts items under `Metadata` (tracks, playlists) or `Directory` (sections).
    let items: [Item]

    enum CodingKeys: String, CodingKey {
        case size, totalSize
        case metadata = "Metadata"
        case directory = "Directory"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        size = try c.decodeIfPresent(Int.self, forKey: .size)
        totalSize = try c.decodeIfPresent(Int.self, forKey: .totalSize)
        items =
            try c.decodeIfPresent([Item].self, forKey: .metadata)
            ?? c.decodeIfPresent([Item].self, forKey: .directory)
            ?? []
    }
}

struct PlexSectionDTO: Decodable {
    let key: String
    let type: String
    let title: String
}

struct PlexTrackDTO: Decodable {
    let ratingKey: String
    let title: String
    /// Track-level artist; Plex sets it when it differs from the album artist (features, compilations).
    let originalTitle: String?
    let grandparentTitle: String?
    let parentTitle: String?
    let duration: Int?
    let thumb: String?
    let parentThumb: String?
    let grandparentThumb: String?
    let userRating: Double?
    /// Set on search results (which span every library); absent on library listings.
    let librarySectionID: Int?
    let media: [Media]?

    enum CodingKeys: String, CodingKey {
        case ratingKey, title, originalTitle, grandparentTitle, parentTitle, duration
        case thumb, parentThumb, grandparentThumb, userRating, librarySectionID
        case media = "Media"
    }

    struct Media: Decodable {
        let part: [Part]?
        enum CodingKeys: String, CodingKey { case part = "Part" }
    }

    struct Part: Decodable {
        let key: String
    }
}

/// An artist or album item (search hubs, library listings).
struct PlexDirectoryItemDTO: Decodable {
    let ratingKey: String
    let title: String
    /// Album artist, on albums.
    let parentTitle: String?
    let year: Int?
    let thumb: String?
    let parentThumb: String?
    let librarySectionID: Int?
}

/// `GET /hubs/search`: one hub per result type, across **every** library on the server
/// (`sectionId` is ignored). Only the music hubs are decoded; the rest (movies, shows, actors,
/// photos…) have other shapes and are skipped.
struct PlexHubSearchResponse: Decodable {
    let hubs: [PlexHubDTO]

    private enum Outer: String, CodingKey { case container = "MediaContainer" }
    private enum Inner: String, CodingKey { case hub = "Hub" }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Outer.self)
            .nestedContainer(keyedBy: Inner.self, forKey: .container)
        hubs = try container.decodeIfPresent([PlexHubDTO].self, forKey: .hub) ?? []
    }
}

struct PlexHubDTO: Decodable {
    let type: String
    let tracks: [PlexTrackDTO]
    let directories: [PlexDirectoryItemDTO]

    enum CodingKeys: String, CodingKey {
        case type
        case metadata = "Metadata"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        switch type {
        case "track":
            tracks = try c.decodeIfPresent([PlexTrackDTO].self, forKey: .metadata) ?? []
            directories = []
        case "artist", "album":
            tracks = []
            directories = try c.decodeIfPresent([PlexDirectoryItemDTO].self, forKey: .metadata) ?? []
        default:
            tracks = []
            directories = []
        }
    }
}
