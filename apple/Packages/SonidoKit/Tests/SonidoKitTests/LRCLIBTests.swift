import Foundation
import Testing

@testable import SonidoKit

/// A clock tests can move.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSinceReferenceDate: 800_000_000)
    var now: Date { lock.withLock { date } }
    func advance(_ seconds: TimeInterval) { lock.withLock { date += seconds } }
}

@Suite("LRCLIB")
struct LRCLIBTests {
    static func client(_ transport: StubTransport, clock: TestClock = TestClock(), appID: String? = "test-app")
        -> LRCLIBClient
    {
        LRCLIBClient(configuration: .init(appID: appID), transport: transport, now: { clock.now })
    }

    /// The real `/api/get` record ("Still Alive", lyrics cut to three lines), edited.
    static func record(_ edit: (inout [String: Any]) -> Void = { _ in }) throws -> Data {
        var json = try JSONSerialization.jsonObject(with: Fixture.data("lrclib-get")) as! [String: Any]
        edit(&json)
        return try JSONSerialization.data(withJSONObject: json)
    }

    static func lookup(_ client: LRCLIBClient) async throws(LRCLIBError) -> LRCLIBAnswer {
        try await client.lookup(title: "Still Alive", artist: "Jonathan Coulton", album: "Portal", duration: 176.48)
    }

    @Test func asksWithTheTrackAndIdentifiesTheApp() async throws {
        let transport = StubTransport([.ok(try Self.record())])
        _ = try await Self.lookup(Self.client(transport))
        let request = try #require(transport.recorded.first)
        #expect(request.url?.host() == "lrclib.net")
        #expect(request.url?.path() == "/api/get")
        #expect(request.queryValue("track_name") == "Still Alive")
        #expect(request.queryValue("artist_name") == "Jonathan Coulton")
        #expect(request.queryValue("album_name") == "Portal")
        #expect(request.queryValue("duration") == "176")
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("Sonido v") == true)
        #expect(request.value(forHTTPHeaderField: "Lrclib-App-Id") == "test-app")
    }

    @Test func anonymousWithoutAnAppID() async throws {
        let transport = StubTransport([.ok(try Self.record())])
        _ = try await Self.lookup(Self.client(transport, appID: ""))
        #expect(transport.recorded.first?.value(forHTTPHeaderField: "Lrclib-App-Id") == nil)
    }

    @Test func prefersSyncedLyrics() async throws {
        let answer = try await Self.lookup(Self.client(StubTransport([.ok(try Self.record())])))
        guard case .lyrics(let text) = answer else {
            Issue.record("no lyrics")
            return
        }
        let lyrics = LRCParser.parse(text)
        #expect(lyrics.kind == .lineSynced)
        #expect(lyrics.lines.map(\.text) == ["This was a triumph", "I'm making a note here", "Huge success"])
    }

    @Test func fallsBackToPlainLyrics() async throws {
        let data = try Self.record { $0["syncedLyrics"] = NSNull() }
        let answer = try await Self.lookup(Self.client(StubTransport([.ok(data)])))
        guard case .lyrics(let text) = answer else {
            Issue.record("no lyrics")
            return
        }
        #expect(LRCParser.parse(text).kind == .plain)
    }

    @Test func instrumentalsHaveNoLyrics() async throws {
        let data = try Self.record {
            $0["instrumental"] = true
            $0["syncedLyrics"] = NSNull()
            $0["plainLyrics"] = NSNull()
        }
        #expect(try await Self.lookup(Self.client(StubTransport([.ok(data)]))) == .none)
    }

    @Test func notFoundIsNoLyrics() async throws {
        let body = try Fixture.data("lrclib-not-found")
        let transport = StubTransport([.response(404, headers: ["Content-Type": "application/json"], body: body)])
        #expect(try await Self.lookup(Self.client(transport)) == .none)
    }

    @Test func honoursRetryAfter() async throws {
        let clock = TestClock()
        let transport = StubTransport([
            .response(429, headers: ["Retry-After": "30"], body: Data()), .ok(try Self.record()),
        ])
        let client = Self.client(transport, clock: clock)
        await #expect(throws: LRCLIBError.busy(until: clock.now + 30)) { try await Self.lookup(client) }
        clock.advance(10)
        await #expect(throws: LRCLIBError.busy(until: clock.now + 20)) { try await Self.lookup(client) }
        #expect(transport.recorded.count == 1)  // stayed quiet
        clock.advance(21)
        #expect(try await Self.lookup(client) != .none)
        #expect(transport.recorded.count == 2)
    }

    @Test func networkFailuresAreErrors() async {
        await #expect(throws: LRCLIBError.unreachable) {
            try await Self.lookup(Self.client(StubTransport([.failure(.notConnectedToInternet)])))
        }
    }
}

@Suite("LRCLIB cache")
struct LRCLIBCacheTests {
    static func directory() -> URL {
        FileManager.default.temporaryDirectory.appending(
            path: "lrclib-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    @Test func keepsLyricsPerServerAndTrack() async {
        let cache = LRCLIBCache(directory: Self.directory())
        await cache.store(.lyrics("[00:01.00]Hi"), server: "server-a", trackID: "42")
        #expect(await cache.answer(server: "server-a", trackID: "42") == .lyrics("[00:01.00]Hi"))
        #expect(await cache.answer(server: "server-b", trackID: "42") == nil)
        #expect(await cache.answer(server: "server-a", trackID: "43") == nil)
        // Survives a relaunch (a new cache on the same folder).
        let reopened = LRCLIBCache(directory: await cache.directoryForTests)
        #expect(await reopened.answer(server: "server-a", trackID: "42") == .lyrics("[00:01.00]Hi"))
    }

    @Test func nothingFoundIsAskedAgainAfterAWeek() async {
        let clock = TestClock()
        let cache = LRCLIBCache(directory: Self.directory(), now: { clock.now })
        await cache.store(.none, server: "s", trackID: "1")
        await cache.store(.lyrics("x"), server: "s", trackID: "2")
        clock.advance(LRCLIBCache.noneLifetime - 60)
        #expect(await cache.answer(server: "s", trackID: "1") == LRCLIBAnswer.none)
        clock.advance(120)
        #expect(await cache.answer(server: "s", trackID: "1") == nil)
        #expect(await cache.answer(server: "s", trackID: "2") == .lyrics("x"))  // found lyrics stay
    }
}

@Suite("Lyrics fallback")
struct FallbackLyricsTests {
    static let track = Track(
        id: "77", title: "Still Alive", artist: "Jonathan Coulton", album: "Portal", duration: 176.48,
        artworkPath: nil, streamPath: nil, isFavorite: false)

    static func service(plex: StubLyrics, lrclib transport: StubTransport, cache: LRCLIBCache? = nil)
        -> FallbackLyricsService
    {
        FallbackLyricsService(
            plex: plex, lrclib: LRCLIBTests.client(transport), cache: cache ?? LRCLIBCache(directory: LRCLIBCacheTests.directory()),
            server: "server-a")
    }

    @Test func plexWins() async throws {
        let plex = StubLyrics()
        await plex.set("77", .success(LRCParser.parse("[00:01.00]From the NAS")))
        let transport = StubTransport([])
        let lyrics = try await Self.service(plex: plex, lrclib: transport).lyrics(for: Self.track)
        #expect(lyrics?.source == .plex)
        #expect(transport.recorded.isEmpty)
    }

    @Test func lrclibWhenPlexHasNone() async throws {
        let transport = StubTransport([.ok(try LRCLIBTests.record())])
        let lyrics = try #require(try await Self.service(plex: StubLyrics(), lrclib: transport).lyrics(for: Self.track))
        #expect(lyrics.source == .lrclib)
        #expect(lyrics.kind == .lineSynced)
        #expect(lyrics.lines.first?.text == "This was a triumph")
    }

    @Test func switchedOffNothingGoesToLRCLIBAndTheCacheIsntUsed() async throws {
        let cache = LRCLIBCache(directory: LRCLIBCacheTests.directory())
        await cache.store(.lyrics("[00:01.00]Cached"), server: "server-a", trackID: "77")
        let transport = StubTransport([.ok(try LRCLIBTests.record())])
        let service = FallbackLyricsService(
            plex: StubLyrics(), lrclib: LRCLIBTests.client(transport), cache: cache, server: "server-a",
            lrclibEnabled: { false })
        #expect(try await service.lyrics(for: Self.track) == nil)
        #expect(transport.recorded.isEmpty)
    }

    @Test func switchedOffPlexStillWins() async throws {
        let plex = StubLyrics()
        await plex.set("77", .success(LRCParser.parse("[00:01.00]From the NAS")))
        let service = FallbackLyricsService(
            plex: plex, lrclib: LRCLIBTests.client(StubTransport([])),
            cache: LRCLIBCache(directory: LRCLIBCacheTests.directory()), server: "server-a", lrclibEnabled: { false })
        #expect(try await service.lyrics(for: Self.track)?.lines.first?.text == "From the NAS")
    }

    @Test func plexFailureDoesNotAskLRCLIB() async {
        let plex = StubLyrics()
        await plex.set("77", .failure(.unreachable))
        let transport = StubTransport([])
        await #expect(throws: PlexError.unreachable) {
            try await Self.service(plex: plex, lrclib: transport).lyrics(for: Self.track)
        }
        #expect(transport.recorded.isEmpty)
    }

    @Test func theCacheSkipsTheNetwork() async throws {
        let cache = LRCLIBCache(directory: LRCLIBCacheTests.directory())
        let first = StubTransport([.ok(try LRCLIBTests.record())])
        _ = try await Self.service(plex: StubLyrics(), lrclib: first, cache: cache).lyrics(for: Self.track)
        let second = StubTransport([])
        let lyrics = try await Self.service(plex: StubLyrics(), lrclib: second, cache: cache).lyrics(for: Self.track)
        #expect(lyrics?.source == .lrclib)
        #expect(second.recorded.isEmpty)
    }

    @Test func missesAreCachedFailuresAreNot() async throws {
        let cache = LRCLIBCache(directory: LRCLIBCacheTests.directory())
        let offline = StubTransport([.failure(.notConnectedToInternet)])
        await #expect(throws: PlexError.unreachable) {
            try await Self.service(plex: StubLyrics(), lrclib: offline, cache: cache).lyrics(for: Self.track)
        }
        #expect(await cache.answer(server: "server-a", trackID: "77") == nil)

        let missing = StubTransport([.status(404)])
        #expect(try await Self.service(plex: StubLyrics(), lrclib: missing, cache: cache).lyrics(for: Self.track) == nil)
        #expect(await cache.answer(server: "server-a", trackID: "77") == LRCLIBAnswer.none)
    }

    @Test func tracksLRCLIBCannotMatchAreNotLookedUp() async throws {
        let transport = StubTransport([])
        let untitled = Track(
            id: "78", title: "Intro", artist: "", album: "", duration: 30, artworkPath: nil, streamPath: nil, isFavorite: false)
        #expect(try await Self.service(plex: StubLyrics(), lrclib: transport).lyrics(for: untitled) == nil)
        #expect(transport.recorded.isEmpty)
    }
}
