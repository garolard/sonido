import Foundation

public enum DownloadError: Error, Sendable, Equatable {
    /// Reading or writing the downloads folder failed.
    case fileSystem(String)
}

/// Owns one server's downloads folder: the manifest (`manifest.json`), the audio files next to
/// it (`<trackID>.<ext>`), and copies of their artwork (`artwork/`) and lyrics (`lyrics/`). The folder is excluded from iCloud backup (it can be downloaded
/// again). Applies `DownloadManifest`'s rules and deletes the files they free.
public actor DownloadEngine {
    public nonisolated let directory: URL
    private var manifest: DownloadManifest

    private static let manifestName = "manifest.json"
    private static let artworkFolder = "artwork"
    private static let lyricsFolder = "lyrics"

    /// One artwork image saved with a download.
    public struct ArtworkCopy: Sendable {
        public let path: String
        public let size: Int
        public let data: Data

        public init(path: String, size: Int, data: Data) {
            self.path = path
            self.size = size
            self.data = data
        }
    }

    /// A lyrics copy; `lyrics` nil means the track has none (so offline doesn't look for any).
    private struct StoredLyrics: Codable {
        let lyrics: Lyrics?
    }

    /// `Application Support/Downloads/<server>`: kept by the system, unlike Caches.
    public static func defaultDirectory(server: String) -> URL {
        URL.applicationSupportDirectory
            .appending(path: "Downloads", directoryHint: .isDirectory)
            .appending(path: server, directoryHint: .isDirectory)
    }

    /// Loads the manifest left by an earlier launch, if any. Files the manifest lists but the
    /// disk doesn't have become pending again.
    public init(directory: URL) {
        self.directory = directory
        let url = directory.appending(path: Self.manifestName)
        var manifest =
            (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(DownloadManifest.self, from: $0) }
            ?? DownloadManifest()
        for (id, entry) in manifest.entries {
            if let file = entry.file, !FileManager.default.fileExists(atPath: directory.appending(path: file).path) {
                manifest.markMissing(id)
            }
        }
        self.manifest = manifest
    }

    public var snapshot: DownloadManifest { manifest }

    public var pending: [Track] { manifest.pending }

    /// Pins (or refreshes) a collection with its current tracks. Returns what's left to download.
    @discardableResult
    public func pin(_ pin: DownloadPin, title: String, artworkPath: String?, tracks: [Track]) throws(DownloadError)
        -> [Track]
    {
        var updated = manifest
        let obsolete = updated.setCollection(pin, title: title, artworkPath: artworkPath, tracks: tracks)
        try save(updated)
        delete(obsolete)
        return manifest.pending
    }

    public var pendingExtras: [Track] { manifest.pendingExtras }

    public func unpin(_ pin: DownloadPin) throws(DownloadError) {
        var updated = manifest
        let obsolete = updated.removeCollection(pin)
        try save(updated)
        delete(obsolete)
    }

    /// Unpins everything and deletes every file.
    public func removeAll() throws(DownloadError) {
        var updated = manifest
        let obsolete = updated.removeAll()
        try save(updated)
        delete(obsolete)
    }

    /// Moves a finished download (`temporary`, e.g. a URLSession download location) into the
    /// folder. Returns false, deleting it, if the track isn't wanted any more.
    @discardableResult
    public func store(_ trackID: String, part: String, from temporary: URL) throws(DownloadError) -> Bool {
        // A stale or duplicate completion must never replace an already valid audio file.
        guard let entry = manifest.entries[trackID], entry.track.streamPath == part, !entry.isDownloaded else {
            try? FileManager.default.removeItem(at: temporary)
            return false
        }
        let name = Self.fileName(trackID: trackID, part: part)
        let destination = directory.appending(path: name)
        let fileManager = FileManager.default
        do {
            try prepareDirectory()
            if fileManager.fileExists(atPath: destination.path) { try fileManager.removeItem(at: destination) }
            try fileManager.moveItem(at: temporary, to: destination)
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw .fileSystem(String(describing: error))
        }
        let bytes = (try? destination.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
        var updated = manifest
        guard updated.markDownloaded(trackID, file: name, part: part, bytes: bytes) else {
            try? fileManager.removeItem(at: destination)
            return false
        }
        do throws(DownloadError) { try save(updated) } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
        return true
    }

    /// Saves a downloaded track's lyrics (nil: it has none) and artwork, and marks it complete.
    public func storeExtras(_ trackID: String, lyrics: Lyrics?, artwork: [ArtworkCopy]) throws(DownloadError) {
        guard manifest.entries[trackID]?.isDownloaded == true else { return }
        do {
            let lyricsDirectory = directory.appending(path: Self.lyricsFolder, directoryHint: .isDirectory)
            let artworkDirectory = directory.appending(path: Self.artworkFolder, directoryHint: .isDirectory)
            try prepareDirectory()
            try FileManager.default.createDirectory(at: lyricsDirectory, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(StoredLyrics(lyrics: lyrics))
                .write(to: lyricsDirectory.appending(path: "\(Self.safe(trackID)).json"), options: .atomic)
            for copy in artwork {
                try copy.data.write(
                    to: artworkDirectory.appending(path: Self.artworkName(path: copy.path, size: copy.size)),
                    options: .atomic)
            }
        } catch {
            throw .fileSystem(String(describing: error))
        }
        var updated = manifest
        updated.markExtrasSaved(trackID)
        try save(updated)
    }

    /// The saved lyrics of a downloaded track: nil when there's no copy, `.some(nil)` when the
    /// track has no lyrics.
    public func lyrics(for trackID: String) -> Lyrics?? {
        let url = directory.appending(path: Self.lyricsFolder).appending(path: "\(Self.safe(trackID)).json")
        guard let data = try? Data(contentsOf: url),
            let stored = try? JSONDecoder().decode(StoredLyrics.self, from: data)
        else { return nil }
        return .some(stored.lyrics)
    }

    /// A saved artwork image, if there is one. Synchronous, so the artwork loader can check it
    /// before going to the network.
    public nonisolated func artworkFile(path: String, size: Int) -> URL? {
        let url = directory.appending(path: Self.artworkFolder).appending(
            path: Self.artworkName(path: path, size: size))
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The downloaded file of a track, if there is one.
    public func fileURL(for trackID: String) -> URL? {
        manifest.entries[trackID]?.file.map { directory.appending(path: $0) }
    }

    /// `<trackID>.<ext of the Part key>` (`/library/parts/1/2/file.m4a` → `10661.m4a`).
    static func fileName(trackID: String, part: String) -> String {
        let ext = URL(string: part)?.pathExtension ?? ""
        let safeID = safe(trackID)
        return ext.isEmpty ? safeID : "\(safeID).\(ext)"
    }

    /// `/library/metadata/1/thumb/2`, 600 → `_library_metadata_1_thumb_2-600.jpg`.
    static func artworkName(path: String, size: Int) -> String {
        "\(artworkStem(path))-\(size).jpg"
    }

    private static func artworkStem(_ path: String) -> String {
        String(path.map { $0.isLetter || $0.isNumber ? $0 : "_" })
    }

    /// Ids become file names: keep them to a harmless alphabet.
    private static func safe(_ id: String) -> String {
        String(id.filter { $0.isLetter || $0.isNumber })
    }

    private func save(_ updated: DownloadManifest) throws(DownloadError) {
        do {
            try prepareDirectory()
            let data = try JSONEncoder().encode(updated)
            try data.write(to: directory.appending(path: Self.manifestName), options: .atomic)
            manifest = updated
        } catch {
            throw .fileSystem(String(describing: error))
        }
    }

    /// Deletes freed audio files, then the artwork and lyrics copies nothing uses any more.
    private func delete(_ files: [String]) {
        let fileManager = FileManager.default
        for file in files {
            try? fileManager.removeItem(at: directory.appending(path: file))
        }
        let lyricsDirectory = directory.appending(path: Self.lyricsFolder, directoryHint: .isDirectory)
        let keptLyrics = Set(manifest.entries.keys.map { "\(Self.safe($0)).json" })
        for name in (try? fileManager.contentsOfDirectory(atPath: lyricsDirectory.path)) ?? []
        where !keptLyrics.contains(name) {
            try? fileManager.removeItem(at: lyricsDirectory.appending(path: name))
        }
        let artworkDirectory = directory.appending(path: Self.artworkFolder, directoryHint: .isDirectory)
        let keptStems = Set(manifest.artworkPaths.map(Self.artworkStem))
        for name in (try? fileManager.contentsOfDirectory(atPath: artworkDirectory.path)) ?? [] {
            let stem = name.split(separator: "-").dropLast().joined(separator: "-")
            if !keptStems.contains(stem) { try? fileManager.removeItem(at: artworkDirectory.appending(path: name)) }
        }
    }

    private func prepareDirectory() throws {
        guard !FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = directory
        try url.setResourceValues(values)
    }
}
