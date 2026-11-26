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
    let media: [Media]?

    enum CodingKeys: String, CodingKey {
        case ratingKey, title, originalTitle, grandparentTitle, parentTitle, duration
        case thumb, parentThumb, grandparentThumb, userRating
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
