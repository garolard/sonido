import Foundation
import Synchronization
import Testing

@testable import SonidoKit

final class FakeDownloadTransport: DownloadTransport {
    private struct State {
        var handler: (@Sendable (DownloadEvent) async -> Void)?
        var started: [(request: URLRequest, id: String)] = []
        var cancelled: [String] = []
        var running: Set<String> = []
    }

    private let state = Mutex(State())

    init(running: Set<String> = []) {
        state.withLock { $0.running = running }
    }

    var started: [(request: URLRequest, id: String)] { state.withLock { $0.started } }
    var startedIDs: [String] { started.map(\.id) }
    var cancelled: [String] { state.withLock { $0.cancelled } }

    func setHandler(_ handler: @escaping @Sendable (DownloadEvent) async -> Void) {
        state.withLock { $0.handler = handler }
    }

    func start(_ request: URLRequest, id: String) async {
        state.withLock {
            $0.started.append((request, id))
            $0.running.insert(id)
        }
    }

    func cancel(id: String) async {
        state.withLock {
            $0.cancelled.append(id)
            $0.running.remove(id)
        }
    }

    func runningIDs() async -> Set<String> { state.withLock { $0.running } }

    func emit(_ event: DownloadEvent) async {
        let handler = state.withLock { $0.handler }
        await handler?(event)
    }

    /// Finishes transfer `id` with a small temporary file.
    func finish(_ id: String) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data(count: 100).write(to: file)  // the size the test tracks list
        state.withLock { _ = $0.running.remove(id) }
        await emit(.finished(id: id, file: file))
    }
}

struct FakeExtras: DownloadExtrasSource {
    var lyricsFail = false

    func artwork(path: String, size: Int) async -> Data? { Data("jpeg \(path) \(size)".utf8) }

    func lyrics(for track: Track) async throws(PlexError) -> Lyrics? {
        if lyricsFail { throw .unreachable }
        switch track.id {
        case "1": return LRCParser.parse("[00:01.00] Hola")
        case "3":
            var lyrics = LRCParser.parse("[00:01.00] From LRCLIB")
            lyrics.source = .lrclib
            return lyrics
        default: return nil
        }
    }
}

private actor CountingExtras: DownloadExtrasSource {
    private(set) var active = 0
    private(set) var peak = 0
    private(set) var artworkRequests = 0
    func artwork(path: String, size: Int) async -> Data? {
        artworkRequests += 1
        return Data("image".utf8)
    }
    func lyrics(for track: Track) async throws(PlexError) -> Lyrics? {
        active += 1
        peak = max(peak, active)
        // Give other jobs a chance to start, exposing unbounded scheduling.
        for _ in 0..<20 { await Task.yield() }
        active -= 1
        return nil
    }
}

@Suite("Download store")
@MainActor
struct DownloadStoreTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "DownloadStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    private func track(_ id: String) -> Track {
        Track(
            id: id, title: "Track \(id)", artist: "Artist", album: "Album", duration: 200, artworkPath: "/art/\(id)",
            streamPath: "/library/parts/\(id)/1/file.m4a", isFavorite: false, fileSize: 100)
    }

    private func id(_ trackID: String) -> String {
        DownloadStore.id(directory: directory, trackID: trackID, part: "/library/parts/\(trackID)/1/file.m4a")
    }

    private func makeStore(
        transport: FakeDownloadTransport, extras: FakeExtras = FakeExtras(), cellular: Bool = false,
        maxTransfers: Int = 2, retryDelay: Duration = .seconds(3600)
    ) async -> DownloadStore {
        let store = DownloadStore(
            engine: DownloadEngine(directory: directory), transport: transport, extras: extras,
            allowsCellular: { cellular }, maxTransfers: maxTransfers, retryDelay: { _ in retryDelay }
        ) { track in
            var request = URLRequest(url: URL(string: "https://nas.example\(track.streamPath ?? "")")!)
            request.setValue("token", forHTTPHeaderField: "X-Plex-Token")
            return request
        }
        await store.settle()
        return store
    }

    @Test func bulkExtrasAreBoundedAndSharedArtworkIsFetchedOnce() async throws {
        let engine = DownloadEngine(directory: directory)
        let tracks = (1...12).map { value in
            Track(
                id: String(value), title: "Track", artist: "Artist", album: "Album", duration: 200,
                artworkPath: "/shared-album", streamPath: "/parts/\(value).m4a", isFavorite: false)
        }
        try await engine.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: tracks)
        for item in tracks {
            let temporary = directory.appending(path: UUID().uuidString)
            try Data(count: 100).write(to: temporary)
            try await engine.store(item.id, part: item.streamPath!, from: temporary)
        }
        let extras = CountingExtras()
        let store = DownloadStore(
            engine: engine, transport: FakeDownloadTransport(), extras: extras, allowsCellular: { false }
        ) {
            _ in nil
        }
        await store.settle()
        #expect(await extras.peak == 1)
        #expect(await extras.artworkRequests == DownloadStore.artworkSizes.count)
        #expect(store.manifest.pendingExtras.isEmpty)
    }

    @Test func failedPinIsVisibleAndDoesNotStartTransfers() async throws {
        try Data().write(to: directory)
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        #expect(store.persistenceError != nil)
        #expect(store.isEmpty)
        #expect(transport.startedIDs.isEmpty)
    }

    @Test func pinningStartsAFewTransfersInPinOrder() async {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: ["1", "2", "3"].map(track))
        await store.settle()
        #expect(transport.startedIDs == [id("1"), id("2")])
        #expect(store.state(of: .favorites) == .downloading(done: 0, total: 3))
        #expect(transport.started[0].request.value(forHTTPHeaderField: "X-Plex-Token") == "token")
    }

    @Test func finishedTransfersAreStoredWithTheirExtrasAndTheNextStarts() async throws {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: ["1", "2", "3"].map(track))
        await store.settle()

        try await transport.finish(id("1"))
        await store.settle()
        #expect(store.isDownloaded(track("1")))
        #expect(store.localURL(for: track("1")).map { FileManager.default.fileExists(atPath: $0.path) } == true)
        #expect(transport.startedIDs.last == id("3"))
        #expect(store.state(of: .favorites) == .downloading(done: 1, total: 3))

        #expect(store.manifest.entries["1"]?.extrasSaved == true)
        #expect(await store.savedLyrics(for: track("1"))??.lines.first?.text == "Hola")
        for size in DownloadStore.artworkSizes {
            #expect(store.artworkFile(path: "/art/1", size: size) != nil)
        }

        try await transport.finish(id("2"))
        try await transport.finish(id("3"))
        await store.settle()
        #expect(store.state(of: .favorites) == .downloaded(total: 3))
        // A track with no lyrics remembers that, so offline doesn't look for any.
        #expect(await store.savedLyrics(for: track("2")) == .some(nil))
    }

    @Test func aFailedTrackWaitsForResume() async {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport, maxTransfers: 1)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: ["1", "2"].map(track))
        await store.settle()

        await transport.emit(.failed(id: id("1")))
        await store.settle()
        #expect(transport.startedIDs == [id("1"), id("2")])

        try? await transport.finish(id("2"))
        await store.settle()
        #expect(transport.startedIDs.count == 2)

        await store.resume()
        await store.settle()
        #expect(transport.startedIDs == [id("1"), id("2"), id("1")])
    }

    @Test func aFailedTrackIsRetriedAFewTimesOnItsOwn() async {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport, maxTransfers: 1, retryDelay: .milliseconds(1))
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        await store.settle()

        for attempt in 1...(DownloadStore.maxRetries + 1) {
            await transport.emit(.failed(id: id("1")))
            let expected = min(attempt, DownloadStore.maxRetries) + 1
            for _ in 0..<50 where transport.startedIDs.count < expected {
                try? await Task.sleep(for: .milliseconds(5))
                await store.settle()
            }
            #expect(transport.startedIDs.count == expected)
        }
        // Out of retries: it waits for the app to come back.
        await store.resume()
        await store.settle()
        #expect(transport.startedIDs.count == DownloadStore.maxRetries + 2)
    }

    @Test func theRingCountsPartlyReceivedTracks() async {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: ["1", "2"].map(track))
        await store.settle()
        #expect(store.fraction(of: .favorites) == 0)

        await transport.emit(.progress(id: id("1"), received: 50, expected: 100))
        await store.settle()
        #expect(store.fraction(of: .favorites) == 0.25)
    }

    @Test func offlineListsDontReshapePins() async {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: ["1", "2"].map(track))
        await store.settle()
        store.followsCollections = false
        // Offline, Favorites lists only what's downloaded.
        await store.refresh(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        await store.settle()
        #expect(store.manifest.collection(.favorites)?.trackIDs == ["1", "2"])
    }

    @Test func unpinningCancelsItsTransfersAndDeletesFiles() async throws {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport)
        await store.pin(.album(id: "a"), title: "Aries", artworkPath: nil, tracks: ["1", "2"].map(track))
        await store.settle()
        try await transport.finish(id("1"))
        await store.settle()
        let file = try #require(store.localURL(for: track("1")))

        await store.unpin(.album(id: "a"))
        await store.settle()
        #expect(transport.cancelled == [id("2")])
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(store.state(of: .album(id: "a")) == .notPinned)
        #expect(store.isEmpty)
    }

    @Test func refreshFollowsOnlyPinnedCollections() async {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport)
        await store.refresh(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        await store.settle()
        #expect(transport.startedIDs.isEmpty)

        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        await store.refresh(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("2")])
        await store.settle()
        #expect(transport.cancelled == [id("1")])
        #expect(transport.startedIDs == [id("1"), id("2")])
    }

    @Test func cellularFollowsTheSetting() async {
        let wifiOnly = FakeDownloadTransport()
        let store = await makeStore(transport: wifiOnly, cellular: false)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        await store.settle()
        let request = wifiOnly.started[0].request
        #expect(!request.allowsCellularAccess && !request.allowsExpensiveNetworkAccess)
        #expect(!request.allowsConstrainedNetworkAccess)

        let cellular = FakeDownloadTransport()
        let other = DownloadStoreTests()
        let cellularStore = await other.makeStore(transport: cellular, cellular: true)
        await cellularStore.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        await cellularStore.settle()
        #expect(cellular.started[0].request.allowsCellularAccess)
    }

    @Test func aChangedRuleRestartsTransfers() async {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport, maxTransfers: 1)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        await store.networkRulesChanged()
        await store.settle()
        #expect(transport.cancelled == [id("1")])
        #expect(transport.startedIDs == [id("1"), id("1")])
    }

    @Test func transfersRunningAfterARelaunchAreAdopted() async throws {
        let first = FakeDownloadTransport()
        let store = await makeStore(transport: first)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: ["1", "2"].map(track))
        await store.settle()

        // Relaunch: both transfers are still running in the background session.
        let relaunched = FakeDownloadTransport(running: [id("1"), id("2")])
        let again = await makeStore(transport: relaunched)
        #expect(relaunched.startedIDs.isEmpty)
        try await relaunched.finish(id("1"))
        await again.settle()
        #expect(again.isDownloaded(track("1")))
    }

    @Test func extrasFailuresAreRetriedOnResume() async throws {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport, extras: FakeExtras(lyricsFail: true))
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        await store.settle()
        try await transport.finish(id("1"))
        await store.settle()
        #expect(store.isDownloaded(track("1")))
        #expect(store.manifest.entries["1"]?.extrasSaved == false)
        #expect(store.manifest.pendingExtras.map(\.id) == ["1"])
    }

    @Test func removeAllEmptiesEverything() async throws {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        await store.pin(.playlist(id: "p"), title: "Mix", artworkPath: nil, tracks: [track("2")])
        await store.settle()
        try await transport.finish(id("1"))
        await store.settle()
        #expect(store.downloadedBytes == 100)

        await store.removeAll()
        await store.settle()
        #expect(store.isEmpty && store.downloadedCount == 0)
        #expect(store.artworkFile(path: "/art/1", size: ArtworkSize.small.rawValue) == nil)
        #expect(transport.cancelled == [id("2")])
    }

    @Test func switchingServersRejectsOldTransfersEvenWithIdenticalTracks() async throws {
        let transport = FakeDownloadTransport()
        let old = await makeStore(transport: transport)
        await old.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        let oldID = id("1")
        old.stop()
        let other = DownloadStoreTests()
        let current = await other.makeStore(transport: transport)
        await current.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        try await transport.finish(oldID)
        await current.settle()
        #expect(!current.isDownloaded(track("1")))
        #expect(transport.startedIDs.last != oldID)
        try await transport.finish(other.id("1"))
        await current.settle()
        #expect(current.isDownloaded(track("1")))
    }

    @Test func switchingLibrariesOnTheSameServerKeepsRunningTransfers() async throws {
        let transport = FakeDownloadTransport()
        let old = await makeStore(transport: transport)
        await old.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1")])
        old.stop(cancelTransfers: false)
        let current = await makeStore(transport: transport)
        #expect(transport.startedIDs == [id("1")])
        #expect(transport.cancelled.isEmpty)
        try await transport.finish(id("1"))
        await current.settle()
        #expect(current.isDownloaded(track("1")))
    }

    @Test func stoppedStoresDiscardLateFilesAndCannotRestartDownloads() async throws {
        let transport = FakeDownloadTransport()
        let store = await makeStore(transport: transport)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1"), track("2")])
        store.stop()
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data(count: 100).write(to: file)
        await transport.emit(.finished(id: id("1"), file: file))
        await store.resume()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(!store.isDownloaded(track("1")))
        #expect(transport.startedIDs.count == 2)
    }

    @Test func legacyTransfersAreCancelledRatherThanAdopted() async {
        let legacy = "1 /library/parts/1/1/file.m4a"
        let transport = FakeDownloadTransport(running: [legacy])
        _ = await makeStore(transport: transport)
        #expect(transport.cancelled == [legacy])
    }

    @Test func transferIDsRoundTrip() {
        let id = DownloadStore.id(
            directory: directory, trackID: "10661", part: "/library/parts/12728/1735069902/file.mp3")
        #expect(id.hasSuffix("10661 /library/parts/12728/1735069902/file.mp3"))
    }
}

@Suite("Downloaded copies in use")
@MainActor
struct DownloadedCopiesTests {
    @Test func artworkSavedOnTheDeviceIsReadFromDisk() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
        try Fixture.data("artwork-120", extension: "jpg").write(to: file)
        let transport = ArtworkTransport(body: Data())
        let loader = ArtworkLoader(transport: transport) { _, _ in file }
        let image = await loader.image(path: "/thumb/1", size: .small)
        #expect(image?.width == 120)
        #expect(transport.requests == 0)
    }

    @Test func savedLyricsWinOverTheNetwork() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DownloadedCopiesTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let transport = FakeDownloadTransport()
        let store = DownloadStore(
            engine: DownloadEngine(directory: directory), transport: transport, extras: FakeExtras(),
            allowsCellular: { true }
        ) { _ in URLRequest(url: URL(string: "https://nas.example/x")!) }
        let one = Track(
            id: "1", title: "One", artist: "A", album: "B", duration: 60, artworkPath: nil,
            streamPath: "/library/parts/1/1/file.m4a", isFavorite: false)
        let two = Track(
            id: "2", title: "Two", artist: "A", album: "B", duration: 60, artworkPath: nil,
            streamPath: "/library/parts/2/1/file.m4a", isFavorite: false)
        let three = Track(
            id: "3", title: "Three", artist: "A", album: "B", duration: 60, artworkPath: nil,
            streamPath: "/library/parts/3/1/file.m4a", isFavorite: false)
        await store.pin(.favorites, title: "Favorites", artworkPath: nil, tracks: [one, two, three])
        for id in ["1", "2", "3"] {
            try await transport.finish(
                DownloadStore.id(directory: directory, trackID: id, part: "/library/parts/\(id)/1/file.m4a"))
        }
        await store.settle()

        let network = StubLyrics()
        await network.set("1", .success(LRCParser.parse("[00:01.00]From the network")))
        await network.set("2", .success(LRCParser.parse("[00:01.00]A new .lrc")))
        let lrclibOn = Mutex(true)
        let service = DownloadedLyricsService(downloads: store, fallback: network) { lrclibOn.withLock { $0 } }
        #expect(try await service.lyrics(for: one)?.lines.first?.text == "Hola")
        #expect(try await service.lyrics(for: three)?.source == .lrclib)
        #expect(await network.requests.isEmpty)

        // Saved as "no lyrics": asked again (a .lrc may have appeared)…
        #expect(try await service.lyrics(for: two)?.lines.first?.text == "A new .lrc")
        // …but offline that stays "none", not an error.
        await network.set("2", .failure(.unreachable))
        #expect(try await service.lyrics(for: two) == nil)

        // LRCLIB switched off: its saved copy is hidden; Plex's stays.
        lrclibOn.withLock { $0 = false }
        #expect(try await service.lyrics(for: three) == nil)
        #expect(try await service.lyrics(for: one)?.lines.first?.text == "Hola")
    }
}
