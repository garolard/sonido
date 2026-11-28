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
}
