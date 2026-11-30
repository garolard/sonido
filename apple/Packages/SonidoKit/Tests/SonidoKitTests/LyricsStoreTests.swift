import Foundation
import Testing
@testable import SonidoKit

@Suite("Lyrics from Plex")
struct LyricsClientTests {
    static let track = Track(
        id: "16703", title: "Student Discount (Bangkok Night)", artist: "", album: "", duration: 241,
        artworkPath: nil, streamPath: nil, isFavorite: false)

    /// Answers the track detail and the raw lyrics file by path; records every request.
    static func server(detail: Data) throws -> RoutingTransport {
        let lrc = try Fixture.data("lyrics-student-discount", extension: "lrc")
        return RoutingTransport { request in
            request.url?.path.hasPrefix("/library/streams/") == true ? .ok(lrc) : .ok(detail)
        }
    }

    static func client(_ transport: RoutingTransport) -> PlexClient {
        PlexClient(
            baseURL: URL(string: "http://192.168.1.10:32400")!, token: "test-token",
            clientInfo: PlexClientInfo(identifier: "test-client", deviceName: "Test Device"), transport: transport)
    }

    @Test func fetchesTheSidecarRaw() async throws {
        let transport = try Self.server(detail: Fixture.data("lyrics-track-detail"))
        let lyrics = try #require(try await Self.client(transport).lyrics(for: Self.track))
        #expect(lyrics.kind == .wordSynced)
        let request = try #require(transport.recorded.last)
        #expect(request.url?.path == "/library/streams/35637")
        #expect(request.value(forHTTPHeaderField: "Accept") == "text/plain")  // JSON would mangle it
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == "test-token")
    }

    @Test func prefersTimedLyricsOverPlainText() async throws {
        // "Suave": Plex Pass (LyricFind) lyrics as both LRC (21360) and TXT (21361).
        let transport = try Self.server(detail: Fixture.data("track-detail"))
        _ = try await Self.client(transport).lyrics(for: Self.track)
        #expect(transport.recorded.last?.url?.path == "/library/streams/21360")
    }

    @Test func noLyricsStreamMeansNoLyrics() async throws {
        var json = try JSONSerialization.jsonObject(with: Fixture.data("lyrics-track-detail")) as! [String: Any]
        var container = json["MediaContainer"] as! [String: Any]
        var metadata = container["Metadata"] as! [[String: Any]]
        var media = metadata[0]["Media"] as! [[String: Any]]
        var part = (media[0]["Part"] as! [[String: Any]])[0]
        part["Stream"] = (part["Stream"] as! [[String: Any]]).filter { $0["streamType"] as? Int != 4 }
        media[0]["Part"] = [part]
        metadata[0]["Media"] = media
        container["Metadata"] = metadata
        json["MediaContainer"] = container
        let transport = try Self.server(detail: JSONSerialization.data(withJSONObject: json))
        #expect(try await Self.client(transport).lyrics(for: Self.track) == nil)
        #expect(transport.recorded.count == 1)  // didn't ask for a file
    }
}

/// Lyrics service stub: answers per track id, counts requests.
actor StubLyrics: LyricsService {
    var answers: [String: Result<Lyrics?, PlexError>] = [:]
    private(set) var requests: [String] = []

    func lyrics(for track: Track) async throws(PlexError) -> Lyrics? {
        requests.append(track.id)
        return try (answers[track.id] ?? .success(nil)).get()
    }

    func set(_ id: String, _ answer: Result<Lyrics?, PlexError>) { answers[id] = answer }
}

@MainActor
@Suite("Lyrics store")
struct LyricsStoreTests {
    static func track(_ id: String) -> Track {
        Track(id: id, title: id, artist: "", album: "", duration: 60, artworkPath: nil, streamPath: nil, isFavorite: false)
    }

    static let lyrics = LRCParser.parse("[00:01.00]Hello\n[00:03.00]World")

    @Test func reloadForgetsAnswersAndFetchesThePlayingTrackAgain() async {
        let service = StubLyrics()
        await service.set("a", .success(Self.lyrics))
        let store = LyricsStore(service: service)
        store.follow(Self.track("a"))
        await store.settle()
        #expect(store.hasLyrics)

        await service.set("a", .success(nil))  // e.g. LRCLIB switched off
        store.reload()
        await store.settle()
        #expect(store.state == .none)
        #expect(await service.requests == ["a", "a"])
    }

    @Test func followsTheTrackAndCaches() async {
        let service = StubLyrics()
        await service.set("a", .success(Self.lyrics))
        let store = LyricsStore(service: service)

        store.follow(Self.track("a"))
        #expect(store.state == .loading)
        await store.settle()
        #expect(store.hasLyrics)

        store.follow(Self.track("b"))  // no lyrics
        await store.settle()
        #expect(store.state == .none)

        store.follow(Self.track("a"))
        #expect(store.lyrics == Self.lyrics)  // from the cache, at once
        store.follow(Self.track("b"))
        #expect(store.state == .none)  // "no lyrics" is cached too
        #expect(await service.requests == ["a", "b"])
    }

    @Test func failuresAreRetriedNextTime() async {
        let service = StubLyrics()
        await service.set("a", .failure(.unreachable))
        let store = LyricsStore(service: service)
        store.follow(Self.track("a"))
        await store.settle()
        #expect(store.state == .failed(.unreachable))

        await service.set("a", .success(Self.lyrics))
        store.follow(nil)
        #expect(store.state == .idle)
        store.follow(Self.track("a"))
        await store.settle()
        #expect(store.hasLyrics)
        #expect(await service.requests == ["a", "a"])
    }
}
