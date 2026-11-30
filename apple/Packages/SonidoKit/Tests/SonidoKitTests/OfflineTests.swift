import Foundation
import Synchronization
import Testing

@testable import SonidoKit

private func track(_ id: String, title: String? = nil, artist: String = "Artist", album: String = "Album") -> Track {
    Track(
        id: id, title: title ?? "Track \(id)", artist: artist, album: album, duration: 200, artworkPath: nil,
        streamPath: "/library/parts/\(id)/1/file.m4a", isFavorite: false, fileSize: 100)
}

private func temporaryFile() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "OfflineTests-\(UUID().uuidString).json")
}

/// Records what reaches Plex; `failing` makes the next calls fail with that error.
private actor RecordingPendingSink: PendingActionsSink {
    private(set) var calls: [String] = []
    var failures: [String: PlexError] = [:]

    func fail(_ trackID: String, with error: PlexError?) { failures[trackID] = error }

    func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError) {
        if let error = failures[trackID] { throw error }
        calls.append("\(isFavorite ? "heart" : "unheart") \(trackID)")
    }

    func scrobble(trackID: String) async throws(PlexError) {
        if let error = failures[trackID] { throw error }
        calls.append("scrobble \(trackID)")
    }
}

private actor DelayedPendingSink: PendingActionsSink {
    var calls: [String] = []
    private var release: CheckedContinuation<Void, Never>?
    private var started: CheckedContinuation<Void, Never>?

    func waitForSend() async {
        if !calls.isEmpty { return }
        await withCheckedContinuation { started = $0 }
    }

    func finishSend() {
        release?.resume()
        release = nil
    }

    func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError) {
        calls.append("heart \(trackID)")
        await pause()
    }

    func scrobble(trackID: String) async throws(PlexError) {
        calls.append("play \(trackID)")
        await pause()
    }

    private func pause() async {
        await withCheckedContinuation { continuation in
            release = continuation
            started?.resume()
            started = nil
        }
    }
}

@Suite("Pending actions")
struct PendingActionsTests {
    @Test(arguments: [408, 429, 500, 503])
    func temporaryHTTPFailuresKeepHeartsAndPlays(status: Int) async {
        let pending = PendingActions(file: temporaryFile())
        let sink = RecordingPendingSink()
        await pending.setFavorite(true, trackID: "1")
        await pending.scrobble(trackID: "2")
        await sink.fail("1", with: .http(statusCode: status))
        #expect(await !pending.flush(to: sink))
        #expect(await pending.hearts.count == 1)
        await sink.fail("1", with: nil)
        await sink.fail("2", with: .http(statusCode: status))
        #expect(await !pending.flush(to: sink))
        #expect(await pending.scrobbles.count == 1)
        await sink.fail("2", with: nil)
        #expect(await pending.flush(to: sink))
        #expect(await sink.calls == ["heart 1", "scrobble 2"])
    }

    @Test(arguments: [false, true])
    func overlappingFlushesSendEachActionOnce(heart: Bool) async {
        let pending = PendingActions(file: temporaryFile())
        if heart { await pending.setFavorite(true, trackID: "1") } else { await pending.scrobble(trackID: "1") }
        let sink = DelayedPendingSink()
        let first = Task { await pending.flush(to: sink) }
        await sink.waitForSend()
        #expect(await !pending.flush(to: sink))
        #expect(await sink.calls.count == 1)
        await sink.finishSend()
        #expect(await first.value)
        #expect(await pending.isEmpty)
        #expect(await pending.flush(to: sink))
        #expect(await sink.calls.count == 1)
    }

    @Test func theLastHeartPerTrackWins() async {
        let pending = PendingActions(file: temporaryFile())
        await pending.setFavorite(true, trackID: "1")
        await pending.setFavorite(true, trackID: "2")
        await pending.setFavorite(false, trackID: "1")
        #expect(
            await pending.hearts == [.init(trackID: "2", isFavorite: true), .init(trackID: "1", isFavorite: false)])
    }

    @Test func flushSendsHeartsThenPlaysOldestFirst() async {
        let pending = PendingActions(file: temporaryFile())
        await pending.scrobble(trackID: "3")
        await pending.setFavorite(true, trackID: "1")
        await pending.scrobble(trackID: "3")
        await pending.setFavorite(false, trackID: "2")
        let sink = RecordingPendingSink()
        #expect(await pending.flush(to: sink))
        #expect(await sink.calls == ["heart 1", "unheart 2", "scrobble 3", "scrobble 3"])
        #expect(await pending.isEmpty)
    }

    @Test func anUnreachableServerKeepsTheRestForLater() async {
        let pending = PendingActions(file: temporaryFile())
        await pending.setFavorite(true, trackID: "1")
        await pending.setFavorite(true, trackID: "2")
        await pending.scrobble(trackID: "3")
        let sink = RecordingPendingSink()
        await sink.fail("2", with: .unreachable)
        #expect(await !pending.flush(to: sink))
        #expect(await sink.calls == ["heart 1"])
        #expect(await pending.hearts.map(\.trackID) == ["2"])
        #expect(await pending.scrobbles.map(\.trackID) == ["3"])

        await sink.fail("2", with: nil)
        #expect(await pending.flush(to: sink))
        #expect(await sink.calls == ["heart 1", "heart 2", "scrobble 3"])
    }

    @Test func anActionPlexRejectsIsDropped() async {
        let pending = PendingActions(file: temporaryFile())
        await pending.scrobble(trackID: "gone")
        await pending.scrobble(trackID: "1")
        let sink = RecordingPendingSink()
        await sink.fail("gone", with: .http(statusCode: 404))
        #expect(await pending.flush(to: sink))
        #expect(await sink.calls == ["scrobble 1"])
        #expect(await pending.isEmpty)
    }

    @Test func actionsSurviveARelaunch() async {
        let file = temporaryFile()
        let pending = PendingActions(file: file)
        await pending.setFavorite(true, trackID: "1")
        await pending.scrobble(trackID: "2")
        let reopened = PendingActions(file: file)
        #expect(await reopened.hearts.map(\.trackID) == ["1"])
        #expect(await reopened.scrobbles.map(\.trackID) == ["2"])
    }
}

@Suite("Offline library")
struct OfflineLibraryTests {
    /// Favorites 1, 2 (2 still downloading); album "a" with 3, 4 (4 still downloading); playlist "p" with 1, 5.
    private func manifest() -> DownloadManifest {
        var manifest = DownloadManifest()
        _ = manifest.setCollection(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("1"), track("2")])
        _ = manifest.setCollection(
            .album(id: "a"), title: "Señales", artworkPath: "/art/a",
            tracks: [
                track("3", title: "Canción Última", artist: "Bomba Estéreo", album: "Señales"),
                track("4", artist: "Bomba Estéreo", album: "Señales"),
            ])
        _ = manifest.setCollection(
            .playlist(id: "p"), title: "Road Trip", artworkPath: nil, tracks: [track("1"), track("5")])
        for id in ["1", "3", "5"] {
            _ = manifest.markDownloaded(id, file: "\(id).m4a", part: "/library/parts/\(id)/1/file.m4a")
        }
        return manifest
    }

    private func library(pending: PendingActions = PendingActions(file: temporaryFile())) -> OfflineLibrary {
        let manifest = manifest()
        return OfflineLibrary(manifest: { manifest }, pending: pending)
    }

    @Test func favoritesAreTheDownloadedOnesWithOfflineHeartsApplied() async throws {
        let pending = PendingActions(file: temporaryFile())
        let library = library(pending: pending)
        #expect(try await library.favorites(in: .musica).map(\.id) == ["1"])

        // Hearting a downloaded track puts it first; unhearting takes it out.
        try await library.setFavorite(true, trackID: "5")
        #expect(try await library.favorites(in: .musica).map(\.id) == ["5", "1"])
        try await library.setFavorite(false, trackID: "1")
        let favorites = try await library.favorites(in: .musica)
        #expect(favorites.map(\.id) == ["5"])
        #expect(favorites.allSatisfy { $0.isFavorite })
        #expect(await pending.hearts.count == 2)
    }

    @Test func searchMatchesEveryWordIgnoringCaseAndAccents() async throws {
        let library = library()
        let results = try await library.search("cancion bomba", in: .musica, limit: 10)
        #expect(results.tracks.map(\.id) == ["3"])
        #expect(results.albums.isEmpty)
        // Only downloaded tracks: track 4 is on the album but not on the device.
        #expect(try await library.search("estereo", in: .musica, limit: 10).tracks.map(\.id) == ["3"])
        #expect(try await library.search("señales", in: .musica, limit: 10).albums.map(\.id) == ["a"])
        #expect(try await library.search("road", in: .musica, limit: 10).playlists.map(\.id) == ["p"])
        #expect(try await library.search("  ", in: .musica, limit: 10) == .empty)
    }

    @Test func pinnedCollectionsListEveryTrackSoTheScreenCanDimTheMissingOnes() async throws {
        let library = library()
        let album = Album(id: "a", title: "Señales", artist: "Bomba Estéreo", year: nil, artworkPath: nil)
        #expect(try await library.tracks(ofAlbum: album).map(\.id) == ["3", "4"])
        let playlists = try await library.playlists()
        #expect(playlists.map(\.id) == ["p"])
        #expect(playlists.first?.trackCount == 2)
        #expect(try await library.tracks(ofPlaylist: playlists[0]).map(\.id) == ["1", "5"])
        #expect(try await library.albums(in: .musica, sort: .title, limit: nil).items.first?.artist == "Bomba Estéreo")
    }

    @Test func allTracksAreTheDownloadedOnesEachOnce() async throws {
        let page = try await library().tracks(in: .musica, sort: .recentlyAdded, limit: nil)
        #expect(page.items.map(\.id) == ["1", "3", "5"])
        #expect(try await library().artists(in: .musica, sort: .title, limit: nil).total == 0)
    }
}

@Suite("Routing library")
struct RoutingLibraryTests {
    private let offlineTracks = [track("offline")]

    private func offline() -> OfflineLibrary {
        var manifest = DownloadManifest()
        _ = manifest.setCollection(.favorites, title: "Favorites", artworkPath: nil, tracks: [track("offline")])
        _ = manifest.markDownloaded("offline", file: "offline.m4a", part: "/library/parts/offline/1/file.m4a")
        return OfflineLibrary(manifest: { [manifest] in manifest }, pending: PendingActions(file: temporaryFile()))
    }

    @Test func followsTheConnection() async throws {
        let online = StubLibrary(favorites: .success([track("online")]))
        let routing = RoutingLibrary(online: online, offline: offline())
        #expect(try await routing.favorites(in: .musica).map(\.id) == ["online"])
        routing.setOnline(false)
        #expect(try await routing.favorites(in: .musica).map(\.id) == ["offline"])
    }

    @Test func aServerThatWentAwayIsAnsweredOfflineAndReported() async throws {
        let online = StubLibrary(favorites: .failure(.unreachable))
        let reported = Mutex(0)
        let routing = RoutingLibrary(online: online, offline: offline()) { reported.withLock { $0 += 1 } }
        #expect(try await routing.favorites(in: .musica).map(\.id) == ["offline"])
        #expect(!routing.isOnline)
        #expect(reported.withLock { $0 } == 1)
    }

    @Test func otherErrorsStillReachTheStore() async {
        let online = StubLibrary(favorites: .failure(.unauthorized))
        let routing = RoutingLibrary(online: online, offline: offline())
        await #expect(throws: PlexError.unauthorized) { try await routing.favorites(in: .musica) }
        #expect(routing.isOnline)
    }

    @Test func heartsMadeWhileTheServerIsGoneAreQueued() async throws {
        let online = StubLibrary()
        await online.failToggles(with: .unreachable)
        let pending = PendingActions(file: temporaryFile())
        let routing = RoutingLibrary(
            online: online, offline: OfflineLibrary(manifest: { DownloadManifest() }, pending: pending))
        try await routing.setFavorite(true, trackID: "1")
        #expect(await pending.hearts == [.init(trackID: "1", isFavorite: true)])
    }
}

@MainActor
@Suite("Offline plays")
struct OfflinePlaysTests {
    @Test(arguments: [50.0, 60.0])
    func crossfadeCountsTheOutgoingAudioUntilItStops(position: TimeInterval) async {
        let track = TransitionPlannerTests.track("short", duration: 60)
        let player = FakeAudioPlayer()
        let engine = PlaybackEngine(player: player) { _ in URL(string: "https://example.test/track") }
        reporter.attach(to: engine)
        engine.play([track, b])
        engine.playerDidUpdate(elapsed: 48)
        player.finishCurrentItem(outgoingIsPlaying: true)
        await reporter.flush()
        #expect(await pending.isEmpty)
        engine.playerDidUpdate(elapsed: 10)
        engine.playerDidFinishOutgoingItem(elapsed: position)
        await reporter.flush()
        #expect(await pending.scrobbles.map(\.trackID) == (position == 60 ? [track.id] : []))
        #expect(engine.elapsed == 10)
        // A second completion cannot count the same play twice.
        engine.playerDidFinishOutgoingItem(elapsed: position)
        await reporter.flush()
        #expect(await pending.scrobbles.count == (position == 60 ? 1 : 0))
    }

    final class Flag { var isOnline = false }

    let sink = RecordingSink()
    let flag = Flag()
    let pending = PendingActions(file: temporaryFile())
    let reporter: PlaybackReporter
    let a = PlayQueueTests.tracks[0]  // 200 s
    let b = PlayQueueTests.tracks[1]

    init() {
        let flag = flag
        reporter = PlaybackReporter(sink: sink, scrobbles: pending, isOnline: { flag.isOnline })
    }

    @Test(arguments: [false, true])
    func finalTrackReportsExactlyOnePlayAndCanBeReplayed(online: Bool) async {
        flag.isOnline = online
        let player = FakeAudioPlayer()
        let engine = PlaybackEngine(player: player) { _ in URL(string: "https://example.test/track") }
        reporter.attach(to: engine)
        engine.play([a])
        engine.playerDidChange(isPlaying: true, isBuffering: false)
        engine.playerDidUpdate(elapsed: a.duration)
        player.finishCurrentItem()
        await reporter.flush()
        #expect(engine.elapsed == 0)
        #expect(!engine.isPlaying)
        if online {
            #expect(await sink.reports.filter { $0.state == .stopped }.count == 1)
            #expect(await pending.isEmpty)
        } else {
            #expect(await pending.scrobbles.map(\.trackID) == [a.id])
        }
        engine.resume()
        engine.playerDidChange(isPlaying: true, isBuffering: false)
        engine.playerDidUpdate(elapsed: a.duration)
        player.finishCurrentItem()
        await reporter.flush()
        if !online { #expect(await pending.scrobbles.map(\.trackID) == [a.id, a.id]) }
    }

    @Test func offlineNothingIsSentAndOnlyFinishedPlaysAreQueued() async {
        reporter.handle(.playStateChanged(isPlaying: true))
        reporter.handle(.trackChanged(from: nil, previousElapsed: 0, to: a))
        reporter.handle(.trackChanged(from: a, previousElapsed: 179, to: b))  // under 90%: skipped
        reporter.handle(.trackChanged(from: b, previousElapsed: 180, to: a))  // 90%: a play
        reporter.handle(.trackChanged(from: a, previousElapsed: 200, to: nil))
        await reporter.flush()
        #expect(await sink.reports.isEmpty)
        #expect(await pending.scrobbles.map(\.trackID) == ["1", "0"])
    }

    @Test func onlinePlaysAreLeftToTheTimeline() async {
        flag.isOnline = true
        reporter.handle(.trackChanged(from: nil, previousElapsed: 0, to: a))
        reporter.handle(.trackChanged(from: a, previousElapsed: 200, to: nil))
        await reporter.flush()
        #expect(await sink.reports.count == 2)
        #expect(await pending.isEmpty)
    }

    @Test func aFinishedPlayWhoseReportFindsTheServerGoneIsQueued() async {
        flag.isOnline = true
        let failing = PlaybackReporter(sink: UnreachableSink(), scrobbles: pending, isOnline: { true })
        failing.handle(.trackChanged(from: nil, previousElapsed: 0, to: a))
        failing.handle(.trackChanged(from: a, previousElapsed: 30, to: b))
        failing.handle(.trackChanged(from: b, previousElapsed: 199, to: nil))
        await failing.flush()
        #expect(await pending.scrobbles.map(\.trackID) == ["1"])
    }
}

private struct UnreachableSink: PlaybackReportSink {
    func reportTimeline(
        trackID: String, state: PlaybackReportState, elapsed: TimeInterval, duration: TimeInterval
    ) async throws(PlexError) {
        throw .unreachable
    }
}

@MainActor
@Suite("Connectivity")
struct ConnectivityTests {
    /// Probe answers, one per call; the last one repeats.
    final class Probe: Sendable {
        let answers: Mutex<[Bool]>
        let calls = Mutex(0)
        init(_ answers: [Bool]) { self.answers = Mutex(answers) }

        func callAsFunction() -> Bool {
            calls.withLock { $0 += 1 }
            return answers.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }
        }
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func anOnlineLaunchFlushesActionsSavedBeforeRelaunch() async {
        let file = temporaryFile()
        let previous = PendingActions(file: file)
        await previous.setFavorite(true, trackID: "1")
        await previous.scrobble(trackID: "2")
        let pending = PendingActions(file: file)
        let sink = RecordingPendingSink()
        let (paths, _) = AsyncStream.makeStream(of: Connectivity.Path.self)
        let connectivity = Connectivity(isOnline: true, paths: paths) { true }
        var sync: Task<Void, Never>?
        connectivity.addObserver { online in
            if online { sync = Task { await pending.flush(to: sink) } }
        }
        await sync?.value
        #expect(await sink.calls == ["heart 1", "scrobble 2"])
        #expect(await pending.isEmpty)
        await connectivity.check()
        #expect(await sink.calls.count == 2)
        connectivity.stop()
    }

    @Test func aPathIsOnlyOnlineOnceTheServerAnswers() async {
        let (paths, continuation) = AsyncStream.makeStream(of: Connectivity.Path.self)
        let probe = Probe([false, true])
        let connectivity = Connectivity(isOnline: false, paths: paths, retryInterval: .milliseconds(10)) { probe() }
        var changes: [Bool] = []
        connectivity.addObserver { changes.append($0) }
        connectivity.start()

        continuation.yield(.init(isSatisfied: true))
        // First probe fails (server on another network), the retry finds it.
        await waitUntil { connectivity.isOnline }
        #expect(connectivity.isOnline)
        #expect(probe.calls.withLock { $0 } == 2)

        continuation.yield(.init(isSatisfied: false))
        await waitUntil { !connectivity.isOnline }
        #expect(!connectivity.isOnline)
        #expect(!connectivity.hasNetwork)
        #expect(changes == [false, true, false])
        connectivity.stop()
    }

    @Test func aRequestThatFindsTheServerGoneGoesOfflineAndKeepsLooking() async {
        let (paths, _) = AsyncStream.makeStream(of: Connectivity.Path.self)
        let probe = Probe([false, true])
        let connectivity = Connectivity(isOnline: true, paths: paths, retryInterval: .milliseconds(10)) { probe() }
        connectivity.serverUnreachable()
        #expect(!connectivity.isOnline)
        await waitUntil { connectivity.isOnline }
        #expect(connectivity.isOnline)
        connectivity.stop()
    }
}

@Suite("Scrobble request")
struct ScrobbleRequestTests {
    @Test func aClientCanMoveWithoutBeingRebuilt() throws {
        let client = PlexClient.stubbed(StubTransport([]))
        let track = PlayQueueTests.tracks[0]
        client.move(to: URL(string: "https://remote.example:32400")!)
        #expect(client.streamURL(for: track)?.host() == "remote.example")
    }

    @Test func scrobbleMarksTheTrackPlayed() async throws {
        let transport = StubTransport([.ok(Data())])
        try await PlexClient.stubbed(transport).scrobble(trackID: "10661")
        let request = try #require(transport.recorded.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/:/scrobble")
        #expect(request.queryValue("key") == "10661")
        #expect(request.queryValue("identifier") == "com.plexapp.plugins.library")
    }
}
