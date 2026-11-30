import AVFoundation
import Foundation
import Testing

@testable import SonidoKit

/// Hits the real plex.tv and dev server. Skipped unless run through `scripts/test-live.sh`,
/// which loads `PLEX_TOKEN` from dev.env. Read-only.
@Suite("Live server", .enabled(if: ProcessInfo.processInfo.environment["PLEX_TOKEN"] != nil))
struct LiveServerTests {
    let token = ProcessInfo.processInfo.environment["PLEX_TOKEN"] ?? ""
    let http = PlexHTTP(
        transport: URLSession.shared, clientInfo: PlexClientInfo(identifier: "sonido-dev", deviceName: "Sonido tests"))

    @Test func discoversAndConnectsToOwnedServer() async throws {
        let discovery = ServerDiscovery(http: http)
        let started = ContinuousClock.now
        let connection = try await discovery.connect(to: discovery.ownedServer(accountToken: token))
        let elapsed = ContinuousClock.now - started
        print("connected to \(connection.name) via \(connection.baseURL.host() ?? "?") in \(elapsed)")
        // The LAN address comes from dev.env (the repo is public), e.g. 192.168.1.5 → "192-168-1-5.<hash>.plex.direct".
        let lan =
            (ProcessInfo.processInfo.environment["PLEX_LAN_URL"] ?? "")
            .replacing(/^[a-z]+:\/\//, with: "").split(separator: ":").first.map(String.init) ?? ""
        #expect(!lan.isEmpty)
        #expect(connection.baseURL.host()?.hasPrefix(lan.replacing(".", with: "-")) == true)
        #expect(elapsed < .seconds(3))
    }

    @Test func loadsFavoritesFromRealServer() async throws {
        let discovery = ServerDiscovery(http: http)
        let connection = try await discovery.connect(to: discovery.ownedServer(accountToken: token))
        let client = PlexClient(
            baseURL: connection.baseURL, token: connection.accessToken, clientInfo: http.clientInfo)
        let section = try #require(
            try await client.musicSections().first { !MusicSection.excludedTitles.contains($0.title) })
        let favorites = try await client.favorites(in: section)
        print("\(section.title): \(favorites.count) favorites, first: \(favorites.first?.title ?? "-")")
        #expect(!favorites.isEmpty)
        #expect(favorites.allSatisfy { $0.isFavorite && $0.streamPath != nil })
    }

    @Test func searchesTheRealLibrary() async throws {
        let discovery = ServerDiscovery(http: http)
        let connection = try await discovery.connect(to: discovery.ownedServer(accountToken: token))
        let client = PlexClient(baseURL: connection.baseURL, token: connection.accessToken, clientInfo: http.clientInfo)
        let section = try #require(
            try await client.musicSections().first { !MusicSection.excludedTitles.contains($0.title) })
        let favorite = try #require(try await client.favorites(in: section).first)
        let word = try #require(favorite.title.split(separator: " ").map(String.init).max { $0.count < $1.count })
        let results = try await client.search(word, in: section)
        print(
            "search \"\(word)\": \(results.tracks.count) tracks, \(results.artists.count) artists, \(results.albums.count) albums"
        )
        // Plex doesn't promise the favorite itself (its word matching can return only the album),
        // but a word from a real title must find something, and every track must be playable.
        #expect(!results.isEmpty)
        #expect(results.tracks.allSatisfy { $0.streamPath != nil })
    }

    @Test func searchesARealRecordLabel() async throws {
        let discovery = ServerDiscovery(http: http)
        let connection = try await discovery.connect(to: discovery.ownedServer(accountToken: token))
        let client = PlexClient(baseURL: connection.baseURL, token: connection.accessToken, clientInfo: http.clientInfo)
        let section = try #require(
            try await client.musicSections().first { !MusicSection.excludedTitles.contains($0.title) })
        let label = try #require(try await client.labelNames(in: section).first { $0.first?.isLetter == true })
        let results = try await client.search(label, in: section)
        print("label \"\(label)\": \(results.labels.map { "\($0.name) (\($0.albums.count))" })")
        // The label itself ranks first, and has at least the album it came from.
        #expect(results.labels.first?.name == label)
        #expect(results.labels.first?.albums.isEmpty == false)
    }

    @Test func libraryListsAndPlaylists() async throws {
        let discovery = ServerDiscovery(http: http)
        let connection = try await discovery.connect(to: discovery.ownedServer(accountToken: token))
        let client = PlexClient(baseURL: connection.baseURL, token: connection.accessToken, clientInfo: http.clientInfo)
        let section = try #require(
            try await client.musicSections().first { !MusicSection.excludedTitles.contains($0.title) })

        let playlists = try await client.playlists()
        print("playlists: \(playlists.map(\.title))")
        #expect(!playlists.isEmpty)
        let first = try #require(playlists.first)
        let tracks = try await client.tracks(ofPlaylist: first)
        #expect(!tracks.isEmpty)
        #expect(tracks.allSatisfy { $0.streamPath != nil })

        let artists = try await client.artists(in: section, sort: .title)
        print("artists: \(artists.items.count) of \(artists.total)")
        #expect(artists.items.count == artists.total)
        let recent = try await client.tracks(in: section, sort: .recentlyAdded, limit: 20)
        #expect(recent.items.count == 20)
        #expect(recent.total > 20)
    }

    @Test func loudnessRampsOfARealTrack() async throws {
        let (client, tracks) = try await LivePlaybackTests().favorites()
        let track = try #require(tracks.first)
        let ramps = try #require(try await client.loudnessRamps(for: track))
        #expect(!ramps.start.isEmpty && !ramps.end.isEmpty)
    }
}

/// Streams real files from the dev server through the real AVQueuePlayer (muted).
/// Doesn't report anything to Plex, so play counts are untouched.
@MainActor
@Suite("Live playback", .serialized, .enabled(if: ProcessInfo.processInfo.environment["PLEX_TOKEN"] != nil))
struct LivePlaybackTests {
    final class Recorder: AudioPlayerDelegate {
        var advanced = 0
        var finished = 0
        var failed = 0
        var maxElapsed: TimeInterval = 0
        var sawPlaying = false
        var outgoingElapsed: [TimeInterval] = []
        func playerDidAdvanceToNext(outgoingIsPlaying: Bool) { advanced += 1 }
        func playerDidFinishOutgoingItem(elapsed: TimeInterval) { outgoingElapsed.append(elapsed) }
        func playerDidFinishQueue() { finished += 1 }
        func playerDidUpdate(elapsed: TimeInterval) { maxElapsed = max(maxElapsed, elapsed) }
        func playerDidChange(isPlaying: Bool, isBuffering: Bool) { if isPlaying && !isBuffering { sawPlaying = true } }
        func playerDidFailCurrentItem() { failed += 1 }
    }

    func favorites() async throws -> (PlexClient, [Track]) {
        let token = ProcessInfo.processInfo.environment["PLEX_TOKEN"] ?? ""
        let http = PlexHTTP(
            transport: URLSession.shared,
            clientInfo: PlexClientInfo(identifier: "sonido-dev", deviceName: "Sonido tests"))
        let discovery = ServerDiscovery(http: http)
        let connection = try await discovery.connect(to: discovery.ownedServer(accountToken: token))
        let client = PlexClient(baseURL: connection.baseURL, token: connection.accessToken, clientInfo: http.clientInfo)
        let section = try #require(
            try await client.musicSections().first { !MusicSection.excludedTitles.contains($0.title) })
        return (client, try await client.favorites(in: section))
    }

    func waitUntil(_ timeout: Duration = .seconds(15), _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(100)) }
    }

    @Test func streamsAndAdvancesToPreloadedTrack() async throws {
        let (client, tracks) = try await favorites()
        let first = try #require(tracks.first)
        let second = try #require(tracks.dropFirst().first)
        let player = AVQueueAudioPlayer()
        player.isMuted = true
        let recorder = Recorder()
        player.delegate = recorder

        player.load(
            current: try #require(client.streamURL(for: first)), next: client.streamURL(for: second), transition: nil,
            autoplay: true)
        await waitUntil { recorder.sawPlaying && recorder.maxElapsed > 0.5 }
        #expect(recorder.sawPlaying, "never started playing")
        #expect(recorder.failed == 0)

        // Jump to 2 s before the end: the preloaded second track should take over by itself.
        player.seek(to: first.duration - 2)
        await waitUntil { recorder.advanced > 0 }
        #expect(recorder.advanced == 1, "did not advance to the preloaded track")
        #expect(recorder.finished == 0)
        player.pause()
    }

    @Test func crossfadesIntoTheNextTrackBeforeTheEnd() async throws {
        let (client, tracks) = try await favorites()
        let first = try #require(tracks.first)
        let second = try #require(tracks.dropFirst().first)
        let player = AVQueueAudioPlayer()
        player.isMuted = true
        let recorder = Recorder()
        player.delegate = recorder

        player.load(
            current: try #require(client.streamURL(for: first)), next: client.streamURL(for: second),
            transition: TrackTransition(overlap: 2), autoplay: true)
        await waitUntil { recorder.sawPlaying && recorder.maxElapsed > 0.5 }
        #expect(recorder.failed == 0)

        // 5 s before the end with a 2 s overlap: the next track takes over about 3 s later,
        // while the first one still has about 2 s to go.
        player.seek(to: first.duration - 5)
        let seeked = ContinuousClock.now
        await waitUntil { recorder.advanced > 0 }
        let took = ContinuousClock.now - seeked
        #expect(recorder.advanced == 1, "did not cross-fade into the next track")
        #expect(took > .seconds(2) && took < .seconds(4.5), "took \(took)")
        #expect(recorder.finished == 0)
        player.pause()
    }
}

extension ServerDiscovery {
    /// The dev account's own server.
    func ownedServer(accountToken: String) async throws -> PlexServer {
        try #require(try await servers(accountToken: accountToken).first(where: \.isOwned))
    }
}

/// The real player, no server needed.
@MainActor
@Suite("AVQueueAudioPlayer")
struct AVQueueAudioPlayerTests {
    static func audioFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 96_000)!
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData![0].initialize(repeating: 0, count: Int(buffer.frameLength))
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        return url
    }

    static func decks(of player: AVQueueAudioPlayer) -> [AVQueuePlayer] {
        Mirror(reflecting: player).children.first { $0.label == "decks" }!.value as! [AVQueuePlayer]
    }

    @Test func incomingStartupFailureDoesNotFadeOutPlayableAudio() async throws {
        let url = try Self.audioFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let player = AVQueueAudioPlayer()
        player.isMuted = true
        defer { player.pause() }
        player.load(
            current: url, next: URL(fileURLWithPath: "/nonexistent/sonido-next.caf"),
            transition: .init(overlap: 4), autoplay: true)
        await LivePlaybackTests().waitUntil(.seconds(5)) { player.currentTime > 0.1 }
        #expect(player.currentTime > 0.1)
        player.seek(to: 8)
        try await Task.sleep(for: .seconds(1))
        let outgoing = Self.decks(of: player)[0]
        #expect(outgoing.volume == 1)
        #expect(outgoing.timeControlStatus == .playing)
        #expect(outgoing.currentItem != nil)
    }

    @Test func readyIncomingAudioStillCrossfades() async throws {
        let url = try Self.audioFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let player = AVQueueAudioPlayer()
        let recorder = LivePlaybackTests.Recorder()
        player.delegate = recorder
        player.isMuted = true
        defer { player.pause() }
        player.load(current: url, next: url, transition: .init(overlap: 2), autoplay: true)
        await LivePlaybackTests().waitUntil(.seconds(5)) { player.currentTime > 0.1 }
        player.seek(to: 10)
        let decks = Self.decks(of: player)
        await LivePlaybackTests().waitUntil(.seconds(5)) { decks[0].volume < 0.9 && decks[1].volume > 0.1 }
        #expect(decks[0].volume < 0.9)
        #expect(decks[1].volume > 0.1)
        await LivePlaybackTests().waitUntil(.seconds(5)) { decks[0].currentItem == nil }
        #expect(decks[0].currentItem == nil)
        #expect(decks[1].volume == 1)
        #expect(player.currentTime > 0)
        #expect(recorder.outgoingElapsed.count == 1)
        #expect(try #require(recorder.outgoingElapsed.first) > 11.5)
    }

    @Test func retriesAFailedItemOnceThenReportsIt() async {
        let player = AVQueueAudioPlayer()
        player.isMuted = true
        let recorder = LivePlaybackTests.Recorder()
        player.delegate = recorder
        player.load(
            current: URL(fileURLWithPath: "/nonexistent/sonido-test.mp3"), next: nil, transition: nil, autoplay: true)
        await LivePlaybackTests().waitUntil(.seconds(5)) { recorder.failed > 0 }
        try? await Task.sleep(for: .seconds(1))  // a second report would arrive by now
        #expect(recorder.failed == 1)
    }

    @Test func interruptedFadeReportsOnlyAudioAlreadyPlayed() async throws {
        let url = try Self.audioFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let player = AVQueueAudioPlayer()
        let recorder = LivePlaybackTests.Recorder()
        player.delegate = recorder
        player.isMuted = true
        defer { player.pause() }
        player.load(current: url, next: url, transition: .init(overlap: 4), autoplay: true)
        await LivePlaybackTests().waitUntil(.seconds(5)) { player.currentTime > 0.1 }
        player.seek(to: 8)
        await LivePlaybackTests().waitUntil(.seconds(5)) { Self.decks(of: player)[1].currentTime().seconds > 0.2 }
        #expect(recorder.outgoingElapsed.isEmpty)
        player.pause()
        #expect(recorder.outgoingElapsed.count == 1)
        let position = try #require(recorder.outgoingElapsed.first)
        #expect(position >= 8 && position < 10)
    }

    @Test(arguments: [false, true])
    func repeatedTrackGetsItsOwnRetry(crossfade: Bool) async throws {
        let url = try Self.audioFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let player = AVQueueAudioPlayer()
        let recorder = LivePlaybackTests.Recorder()
        player.delegate = recorder
        player.isMuted = true
        defer { player.pause() }
        player.load(current: url, next: url, transition: crossfade ? .init(overlap: 2) : nil, autoplay: true)
        let decks = Self.decks(of: player)
        await LivePlaybackTests().waitUntil(.seconds(5)) { player.currentTime > 0.1 }
        let first = try #require(decks[0].currentItem)
        NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification, object: first)
        await LivePlaybackTests().waitUntil(.seconds(5)) {
            decks[0].currentItem !== first && decks[0].timeControlStatus == .playing
        }
        #expect(decks[0].currentItem !== first)
        #expect(recorder.failed == 0)
        player.seek(to: crossfade ? 10 : 11.8)
        await LivePlaybackTests().waitUntil(.seconds(5)) { recorder.advanced == 1 }
        #expect(recorder.advanced == 1)
        let incoming = decks[crossfade ? 1 : 0]
        let second = try #require(incoming.currentItem)
        NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification, object: second)
        await LivePlaybackTests().waitUntil(.seconds(5)) { incoming.currentItem !== second }
        #expect(incoming.currentItem !== second)
        #expect(recorder.failed == 0)
        let retried = try #require(incoming.currentItem)
        NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification, object: retried)
        #expect(recorder.failed == 1)
    }
}
