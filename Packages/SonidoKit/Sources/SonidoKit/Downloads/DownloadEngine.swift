import Foundation

public enum DownloadError: Error, Sendable, Equatable {
    /// Reading or writing the downloads folder failed.
    case fileSystem(String)
}

/// Owns one server's downloads folder: the manifest (`manifest.json`) and the audio files next to
/// it, named `<trackID>.<ext>`. The folder is excluded from iCloud backup (it can be downloaded
/// again). Applies `DownloadManifest`'s rules and deletes the files they free.
public actor DownloadEngine {
    public nonisolated let directory: URL
    private var manifest: DownloadManifest

    private static let manifestName = "manifest.json"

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
        let obsolete = manifest.setCollection(pin, title: title, artworkPath: artworkPath, tracks: tracks)
        try save()
        delete(obsolete)
        return manifest.pending
    }

    public func unpin(_ pin: DownloadPin) throws(DownloadError) {
        let obsolete = manifest.removeCollection(pin)
        try save()
        delete(obsolete)
    }

    /// Unpins everything and deletes every file.
    public func removeAll() throws(DownloadError) {
        let obsolete = manifest.removeAll()
        try save()
        delete(obsolete)
    }

    /// Moves a finished download (`temporary`, e.g. a URLSession download location) into the
    /// folder. Returns false, deleting it, if the track isn't wanted any more.
    @discardableResult
    public func store(_ trackID: String, part: String, from temporary: URL) throws(DownloadError) -> Bool {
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
        guard manifest.markDownloaded(trackID, file: name, part: part) else {
            try? fileManager.removeItem(at: destination)
            return false
        }
        try save()
        return true
    }

    /// The downloaded file of a track, if there is one.
    public func fileURL(for trackID: String) -> URL? {
        manifest.entries[trackID]?.file.map { directory.appending(path: $0) }
    }

    /// `<trackID>.<ext of the Part key>` (`/library/parts/1/2/file.m4a` → `10661.m4a`).
    static func fileName(trackID: String, part: String) -> String {
        let ext = URL(string: part)?.pathExtension ?? ""
        let safeID = String(trackID.filter { $0.isLetter || $0.isNumber })
        return ext.isEmpty ? safeID : "\(safeID).\(ext)"
    }

    private func save() throws(DownloadError) {
        do {
            try prepareDirectory()
            let data = try JSONEncoder().encode(manifest)
            try data.write(to: directory.appending(path: Self.manifestName), options: .atomic)
        } catch {
            throw .fileSystem(String(describing: error))
        }
    }

    private func delete(_ files: [String]) {
        for file in files {
            try? FileManager.default.removeItem(at: directory.appending(path: file))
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
