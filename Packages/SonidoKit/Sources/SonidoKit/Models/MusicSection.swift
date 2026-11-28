import Foundation

/// A Plex music library ("artist" section).
public struct MusicSection: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    /// Music-type libraries that aren't music (vision: the Audiobooks library is hidden).
    public static let excludedTitles: Set<String> = ["Audiolibros", "Audiobooks"]

    /// The library Sonido plays from. Single library for now; a picker is out of scope.
    public static func primary(in sections: [MusicSection]) -> MusicSection? {
        sections.first { !excludedTitles.contains($0.title) }
    }
}
