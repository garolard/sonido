import Foundation

public struct Track: Identifiable, Hashable, Sendable, Codable {
    /// Plex `ratingKey`.
    public let id: String
    public let title: String
    public let artist: String
    public let album: String
    public let duration: TimeInterval
    /// Server path of the best available artwork (track → album → artist).
    public let artworkPath: String?
    /// Server path of the playable file (`Media[0].Part[0].key`).
    public let streamPath: String?
    /// Bytes of the playable file (`Part.size`), when Plex says.
    public let fileSize: Int64?
    public var isFavorite: Bool
    /// Album `ratingKey`, track and disc number: tell whether two tracks follow each other on an
    /// album (Smart transitions keep those gapless). Optional so older download manifests decode.
    public let albumID: String?
    public let trackNumber: Int?
    public let discNumber: Int?

    public init(
        id: String, title: String, artist: String, album: String, duration: TimeInterval,
        artworkPath: String?, streamPath: String?, isFavorite: Bool, fileSize: Int64? = nil,
        albumID: String? = nil, trackNumber: Int? = nil, discNumber: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artworkPath = artworkPath
        self.streamPath = streamPath
        self.fileSize = fileSize
        self.isFavorite = isFavorite
        self.albumID = albumID
        self.trackNumber = trackNumber
        self.discNumber = discNumber
    }
}

/// Plex's own ❤️ Tracks rule: `userRating >>= 4`, i.e. more than 2 stars (ratings go 0–10).
let favoriteRatingThreshold = 4.0

extension Track {
    init(_ dto: PlexTrackDTO) {
        self.init(
            id: dto.ratingKey,
            title: dto.title,
            artist: dto.originalTitle ?? dto.grandparentTitle ?? "",
            album: dto.parentTitle ?? "",
            duration: TimeInterval(dto.duration ?? 0) / 1000,
            artworkPath: dto.thumb ?? dto.parentThumb ?? dto.grandparentThumb,
            streamPath: dto.media?.first?.part?.first?.key,
            isFavorite: (dto.userRating ?? 0) > favoriteRatingThreshold,
            fileSize: dto.media?.first?.part?.first?.size,
            albumID: dto.parentRatingKey,
            trackNumber: dto.index,
            discNumber: dto.parentIndex
        )
    }
}
