import Foundation

/// A collection the user keeps offline. It follows the collection: refreshing the pin with the
/// collection's current tracks downloads what was added and drops what was removed.
public enum DownloadPin: Hashable, Sendable, Codable {
    case favorites
    case playlist(id: String)
    case album(id: String)
}

/// What is pinned and what is (or will be) on disk, for one server. Plain data: the pin and
/// clean-up rules live here so they're testable without files; `DownloadEngine` does the I/O.
/// Mutations return the file names that are no longer needed, for the caller to delete.
public struct DownloadManifest: Codable, Sendable, Equatable {
    public struct Collection: Codable, Sendable, Equatable {
        public let pin: DownloadPin
        public var title: String
        public var artworkPath: String?
        /// The collection's tracks in its own order, as last refreshed.
        public var trackIDs: [String]
    }

    public struct Entry: Codable, Sendable, Equatable {
        /// Metadata as last seen online, for browsing offline.
        public var track: Track
        /// File name in the downloads folder once downloaded; nil while waiting.
        public var file: String?
        /// The Part key the file came from. Plex changes it when the file on the server changes.
        public var downloadedPart: String?
        /// The file's size on disk. Plex's listed Part size is larger than what it serves.
        public var bytes: Int64?
        /// Artwork and lyrics copies are on disk too.
        public var extrasSaved = false

        public var isDownloaded: Bool { file != nil }
        /// Bytes on disk; older entries without a recorded size fall back to the listed one.
        public var size: Int64 { bytes ?? track.fileSize ?? 0 }
    }

    /// In the order they were pinned (downloads go in this order too).
    public private(set) var collections: [Collection] = []
    /// Every track some pin holds, by track id.
    public private(set) var entries: [String: Entry] = [:]

    public init() {}

    public func collection(_ pin: DownloadPin) -> Collection? {
        collections.first { $0.pin == pin }
    }

    public func isPinned(_ pin: DownloadPin) -> Bool { collection(pin) != nil }

    /// Tracks that should be downloaded and aren't yet, in pin order, each once. Tracks without
    /// a playable file are left out.
    public var pending: [Track] {
        var seen: Set<String> = []
        return collections.flatMap(\.trackIDs).compactMap { id in
            guard seen.insert(id).inserted, let entry = entries[id], !entry.isDownloaded,
                entry.track.streamPath != nil
            else { return nil }
            return entry.track
        }
    }

    /// Downloaded tracks whose artwork and lyrics copies are still missing.
    public var pendingExtras: [Track] {
        collections.flatMap(\.trackIDs).uniqued().compactMap { id in
            guard let entry = entries[id], entry.isDownloaded, !entry.extrasSaved else { return nil }
            return entry.track
        }
    }

    /// Artwork paths some pin still shows (tracks and collections).
    public var artworkPaths: Set<String> {
        Set(entries.values.compactMap(\.track.artworkPath) + collections.compactMap(\.artworkPath))
    }

    /// Bytes on disk, from Plex's file sizes.
    public var downloadedBytes: Int64 {
        entries.values.filter(\.isDownloaded).reduce(0) { $0 + $1.size }
    }

    public var downloadedCount: Int { entries.values.count(where: \.isDownloaded) }

    /// Pins `pin` (or refreshes it) with the collection's current tracks. A track whose Part key
    /// changed since it was downloaded is downloaded again.
    public mutating func setCollection(
        _ pin: DownloadPin, title: String, artworkPath: String?, tracks: [Track]
    ) -> [String] {
        var obsolete: [String] = []
        for track in tracks {
            if var entry = entries[track.id] {
                if let file = entry.file, entry.downloadedPart != track.streamPath {
                    obsolete.append(file)
                    entry.file = nil
                    entry.downloadedPart = nil
                    entry.bytes = nil
                    entry.extrasSaved = false
                }
                entry.track = track
                entries[track.id] = entry
            } else {
                entries[track.id] = Entry(track: track)
            }
        }
        let collection = Collection(pin: pin, title: title, artworkPath: artworkPath, trackIDs: tracks.map(\.id))
        if let index = collections.firstIndex(where: { $0.pin == pin }) {
            collections[index] = collection
        } else {
            collections.append(collection)
        }
        return obsolete + dropUnpinned()
    }

    public mutating func removeCollection(_ pin: DownloadPin) -> [String] {
        collections.removeAll { $0.pin == pin }
        return dropUnpinned()
    }

    public mutating func removeAll() -> [String] {
        collections = []
        return dropUnpinned()
    }

    /// Records a finished download. Ignored if no pin wants the track any more, or if the
    /// track's file changed on the server while it was downloading (it'll be fetched again).
    public mutating func markDownloaded(_ trackID: String, file: String, part: String, bytes: Int64? = nil) -> Bool {
        guard var entry = entries[trackID], entry.track.streamPath == part else { return false }
        entry.file = file
        entry.downloadedPart = part
        entry.bytes = bytes
        entries[trackID] = entry
        return true
    }

    public mutating func markExtrasSaved(_ trackID: String) {
        guard entries[trackID]?.isDownloaded == true else { return }
        entries[trackID]?.extrasSaved = true
    }

    /// Forgets the file of a track (it went missing on disk); the track becomes pending again.
    public mutating func markMissing(_ trackID: String) {
        entries[trackID]?.file = nil
        entries[trackID]?.downloadedPart = nil
        entries[trackID]?.bytes = nil
        entries[trackID]?.extrasSaved = false
    }

    /// Removes entries no pin holds and returns their files.
    private mutating func dropUnpinned() -> [String] {
        let wanted = Set(collections.flatMap(\.trackIDs))
        let unwanted = entries.keys.filter { !wanted.contains($0) }
        var files: [String] = []
        for id in unwanted {
            if let file = entries.removeValue(forKey: id)?.file { files.append(file) }
        }
        return files
    }
}

extension Array where Element: Hashable {
    /// Keeps the first of each element, in order.
    func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
