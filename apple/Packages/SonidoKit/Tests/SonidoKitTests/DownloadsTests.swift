import Foundation
import Testing

@testable import SonidoKit

private func track(_ id: String, part: String? = nil, size: Int64 = 1_000) -> Track {
    Track(
        id: id, title: "Track \(id)", artist: "Artist", album: "Album", duration: 200, artworkPath: "/thumb/\(id)",
        streamPath: part ?? "/library/parts/\(id)/1/file.m4a", isFavorite: false, fileSize: size)
}

@Suite("Download manifest")
struct DownloadManifestTests {
    @Test func pinningMakesTracksPendingInPinOrderEachOnce() {
        var manifest = DownloadManifest()
        _ = manifest.setCollection(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1"), track("2")])
        _ = manifest.setCollection(
            .playlist(id: "p"), title: "Mix", artworkPath: nil, tracks: [track("2"), track("3")])
        #expect(manifest.pending.map(\.id) == ["1", "2", "3"])
        #expect(manifest.isPinned(.favorites))
        #expect(manifest.collection(.playlist(id: "p"))?.trackIDs == ["2", "3"])
    }

    @Test func tracksWithoutAFileAreNeverPending() {
        var manifest = DownloadManifest()
        let noFile = Track(
            id: "9", title: "", artist: "", album: "", duration: 0, artworkPath: nil, streamPath: nil,
            isFavorite: false)
        _ = manifest.setCollection(.favorites, title: "Favorites", artworkPath: nil, tracks: [noFile])
        #expect(manifest.pending.isEmpty)
    }

    @Test func downloadedTracksLeavePendingAndCountTowardStorage() {
        var manifest = DownloadManifest()
        _ = manifest.setCollection(
            .favorites, title: "Favorites", artworkPath: nil, tracks: [track("1", size: 300), track("2", size: 500)])
        let accepted = manifest.markDownloaded("1", file: "1.m4a", part: "/library/parts/1/1/file.m4a")
        #expect(accepted)
        #expect(manifest.pending.map(\.id) == ["2"])
        #expect(manifest.downloadedBytes == 300)
        #expect(manifest.downloadedCount == 1)
    }

    @Test func refreshFollowsTheCollection() {
        var manifest = DownloadManifest()
        _ = manifest.setCollection(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1"), track("2")])
        _ = manifest.markDownloaded("1", file: "1.m4a", part: "/library/parts/1/1/file.m4a")
        _ = manifest.markDownloaded("2", file: "2.m4a", part: "/library/parts/2/1/file.m4a")

        // "1" was unhearted, "3" hearted.
        let freed = manifest.setCollection(
            .favorites, title: "Favorites", artworkPath: nil, tracks: [track("3"), track("2")])
        #expect(freed == ["1.m4a"])
        #expect(manifest.entries["1"] == nil)
        #expect(manifest.pending.map(\.id) == ["3"])
        #expect(manifest.collection(.favorites)?.trackIDs == ["3", "2"])
    }

    @Test func aTrackStaysWhileAnotherPinHoldsIt() {
        var manifest = DownloadManifest()
        _ = manifest.setCollection(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        _ = manifest.setCollection(.album(id: "a"), title: "Album", artworkPath: nil, tracks: [track("1")])
        _ = manifest.markDownloaded("1", file: "1.m4a", part: "/library/parts/1/1/file.m4a")

        let keptByAlbum = manifest.removeCollection(.favorites)
        #expect(keptByAlbum.isEmpty)
        #expect(manifest.entries["1"]?.isDownloaded == true)
        let freed = manifest.removeCollection(.album(id: "a"))
        #expect(freed == ["1.m4a"])
        #expect(manifest.entries.isEmpty)
    }

    @Test func aChangedFileOnTheServerIsDownloadedAgain() {
        var manifest = DownloadManifest()
        _ = manifest.setCollection(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        _ = manifest.markDownloaded("1", file: "1.m4a", part: "/library/parts/1/1/file.m4a")

        let freed = manifest.setCollection(
            .favorites, title: "Favorites", artworkPath: nil, tracks: [track("1", part: "/library/parts/1/2/file.m4a")])
        #expect(freed == ["1.m4a"])
        #expect(manifest.pending.map(\.streamPath) == ["/library/parts/1/2/file.m4a"])
    }

    @Test func finishedDownloadsForStaleOrUnwantedTracksAreRejected() {
        var manifest = DownloadManifest()
        _ = manifest.setCollection(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        let stale = manifest.markDownloaded("1", file: "1.m4a", part: "/library/parts/1/0/file.m4a")
        let unwanted = manifest.markDownloaded("7", file: "7.m4a", part: "/library/parts/7/1/file.m4a")
        #expect(!stale && !unwanted)
    }

    @Test func removeAllFreesEveryFile() {
        var manifest = DownloadManifest()
        _ = manifest.setCollection(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1"), track("2")])
        _ = manifest.markDownloaded("1", file: "1.m4a", part: "/library/parts/1/1/file.m4a")
        let freed = manifest.removeAll()
        #expect(freed == ["1.m4a"])
        #expect(manifest.collections.isEmpty && manifest.entries.isEmpty)
    }
}

@Suite("Download engine")
struct DownloadEngineTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "DownloadEngineTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// 1,000 bytes by default: the size the test tracks list.
    private func temporaryFile(_ contents: String = String(repeating: "a", count: 1_000)) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data(contents.utf8).write(to: url)
        return url
    }

    @Test(arguments: [false, true])
    func lateCompletionsCannotOverwriteSavedAudio(stalePart: Bool) async throws {
        let engine = DownloadEngine(directory: directory)
        let item = track("1")
        try await engine.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [item])
        try await engine.store("1", part: item.streamPath!, from: temporaryFile("original"))
        let before = await engine.snapshot
        let late = try temporaryFile("late")
        #expect(try await !engine.store("1", part: stalePart ? "/old/file.m4a" : item.streamPath!, from: late))
        #expect(await engine.snapshot == before)
        #expect(try String(contentsOf: directory.appending(path: "1.m4a"), encoding: .utf8) == "original")
        #expect(!FileManager.default.fileExists(atPath: late.path))
    }

    @Test(arguments: ["pin", "unpin", "removeAll", "audio", "extras"])
    func failedPersistenceLeavesTheManifestAndExistingAudioIntact(operation: String) async throws {
        let engine = DownloadEngine(directory: directory)
        try await engine.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1"), track("2")])
        try await engine.store("1", part: track("1").streamPath!, from: temporaryFile())
        let before = await engine.snapshot
        let manifest = directory.appending(path: "manifest.json")
        let backup = directory.appending(path: "backup.json")
        try FileManager.default.moveItem(at: manifest, to: backup)
        try FileManager.default.createDirectory(at: manifest, withIntermediateDirectories: false)
        do {
            switch operation {
            case "pin": try await engine.pin(.favorites, title: "Changed", artworkPath: nil, tracks: [track("2")])
            case "unpin": try await engine.unpin(.favorites)
            case "removeAll": try await engine.removeAll()
            case "audio": try await engine.store("2", part: track("2").streamPath!, from: temporaryFile())
            default: try await engine.storeExtras("1", lyrics: nil, artwork: [])
            }
            Issue.record("Expected a filesystem error")
        } catch {}
        #expect(await engine.snapshot == before)
        #expect(exists("1.m4a"))
        try FileManager.default.removeItem(at: manifest)
        try FileManager.default.moveItem(at: backup, to: manifest)
        #expect(await DownloadEngine(directory: directory).snapshot == before)
    }

    private func exists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: name).path)
    }

    @Test func fileNamesComeFromTheTrackAndThePartExtension() {
        #expect(
            DownloadEngine.fileName(trackID: "10661", part: "/library/parts/12728/1735069902/file.mp3") == "10661.mp3")
        #expect(DownloadEngine.fileName(trackID: "../x", part: "/library/parts/1/2/file") == "x")
    }

    @Test func storeMovesTheFileInAndUnpinDeletesIt() async throws {
        let engine = DownloadEngine(directory: directory)
        let pending = try await engine.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        #expect(pending.map(\.id) == ["1"])

        let temporary = try temporaryFile()
        #expect(try await engine.store("1", part: "/library/parts/1/1/file.m4a", from: temporary))
        #expect(exists("1.m4a"))
        #expect(!FileManager.default.fileExists(atPath: temporary.path))
        #expect(await engine.fileURL(for: "1") == directory.appending(path: "1.m4a"))
        #expect(await engine.pending.isEmpty)

        try await engine.unpin(.favorites)
        #expect(!exists("1.m4a"))
        #expect(await engine.fileURL(for: "1") == nil)
    }

    @Test func aDownloadNobodyWantsAnyMoreIsDiscarded() async throws {
        let engine = DownloadEngine(directory: directory)
        try await engine.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        try await engine.unpin(.favorites)
        #expect(try await !engine.store("1", part: "/library/parts/1/1/file.m4a", from: temporaryFile()))
        #expect(!exists("1.m4a"))
    }

    @Test func theManifestSurvivesARelaunch() async throws {
        let engine = DownloadEngine(directory: directory)
        try await engine.pin(.album(id: "a"), title: "Aries", artworkPath: "/a", tracks: [track("1"), track("2")])
        try await engine.store("1", part: "/library/parts/1/1/file.m4a", from: temporaryFile())

        let relaunched = DownloadEngine(directory: directory)
        let manifest = await relaunched.snapshot
        #expect(manifest.collection(.album(id: "a"))?.title == "Aries")
        #expect(manifest.entries["1"]?.isDownloaded == true)
        #expect(await relaunched.pending.map(\.id) == ["2"])
    }

    @Test func aFileMissingOnDiskBecomesPendingAgain() async throws {
        let engine = DownloadEngine(directory: directory)
        try await engine.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        try await engine.store("1", part: "/library/parts/1/1/file.m4a", from: temporaryFile())
        try FileManager.default.removeItem(at: directory.appending(path: "1.m4a"))

        let relaunched = DownloadEngine(directory: directory)
        #expect(await relaunched.pending.map(\.id) == ["1"])
    }

    @Test func removeAllEmptiesTheFolder() async throws {
        let engine = DownloadEngine(directory: directory)
        try await engine.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1"), track("2")])
        try await engine.store("1", part: "/library/parts/1/1/file.m4a", from: temporaryFile())
        try await engine.store("2", part: "/library/parts/2/1/file.m4a", from: temporaryFile())
        try await engine.removeAll()
        let left = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(left == ["manifest.json"])
    }

    @Test func theFolderIsExcludedFromBackup() async throws {
        let engine = DownloadEngine(directory: directory)
        try await engine.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [])
        let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func storageCountsTheFileOnDiskNotTheListedSize() async throws {
        let engine = DownloadEngine(directory: directory)
        // Plex lists more than it serves (embedded data it leaves out).
        try await engine.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1", size: 1_200)])
        #expect(try await engine.store("1", part: "/library/parts/1/1/file.m4a", from: temporaryFile()))
        #expect(await engine.snapshot.downloadedBytes == 1_000)
        // It survives a relaunch.
        #expect(await DownloadEngine(directory: directory).snapshot.downloadedBytes == 1_000)
    }

    /// The file is 1,000 bytes. Headers as the dev server sends them.
    @Test(arguments: [
        (200, ["Content-Length": "1000"], true),
        (200, ["Content-Length": "1200"], false),
        (200, [:], true),
        (206, ["Content-Range": "bytes 400-999/1000", "Content-Length": "600"], true),
        (206, ["Content-Range": "bytes 400-999/2000", "Content-Length": "600"], false),
        (206, ["Content-Length": "600"], false),
    ])
    func aTransferCountsOnlyWhenTheFileIsWhole(status: Int, headers: [String: String], whole: Bool) throws {
        let file = try temporaryFile()
        let response = HTTPURLResponse(
            url: URL(string: "https://nas.example/library/parts/1/1/file.m4a")!, statusCode: status, httpVersion: nil,
            headerFields: headers)
        #expect(BackgroundDownloader.isWholeFile(file, response: response) == whole)
    }
}
