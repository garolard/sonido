import Foundation
import Testing
@testable import SonidoKit

@Suite("PlexClient")
struct PlexClientTests {
    @Test func musicSectionsKeepsOnlyMusicAndPrimarySkipsAudiobooks() async throws {
        let client = PlexClient.stubbed(StubTransport([.ok(try Fixture.data("sections"))]))
        let sections = try await client.musicSections()
        #expect(Set(sections.map(\.title)) == ["Música", "Audiolibros"])
        #expect(MusicSection.primary(in: sections) == MusicSection(id: "3", title: "Música"))
    }

    @Test func favoritesRequestUsesPlexHeartRule() async throws {
        let transport = StubTransport([.ok(try Fixture.data("favorites-items"))])
        let tracks = try await PlexClient.stubbed(transport).favorites(in: MusicSection(id: "3", title: "Música"))
        #expect(tracks.count == 13)

        let request = try #require(transport.recorded.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/library/sections/3/all")
        #expect(request.queryValue("type") == "10")
        #expect(request.queryValue("userRating>>") == "4")
        #expect(request.queryValue("sort") == "lastRatedAt:desc")
        #expect(request.url?.absoluteString.contains("userRating%3E%3E=4") == true)
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == "test-token")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Client-Identifier") == "test-client")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test func favoritesFetchesEveryPage() async throws {
        let transport = StubTransport([
            .ok(try Fixture.slicing("favorites-items", 0..<5, totalSize: 13)),
            .ok(try Fixture.slicing("favorites-items", 5..<10, totalSize: 13)),
            .ok(try Fixture.slicing("favorites-items", 10..<13, totalSize: 13)),
        ])
        let tracks = try await PlexClient.stubbed(transport).favorites(in: MusicSection(id: "3", title: "Música"))
        #expect(tracks.count == 13)
        #expect(transport.recorded.map { $0.queryValue("X-Plex-Container-Start") } == ["0", "5", "10"])
    }

    @Test func favoritesStopsOnEmptyPage() async throws {
        // Server claims more items than it returns: must not loop forever.
        let transport = StubTransport([
            .ok(try Fixture.slicing("favorites-items", 0..<3, totalSize: 50)),
            .ok(try Fixture.slicing("favorites-items", 0..<0, totalSize: 50)),
        ])
        let tracks = try await PlexClient.stubbed(transport).favorites(in: MusicSection(id: "3", title: "Música"))
        #expect(tracks.count == 3)
    }

    @Test(arguments: [(true, "10"), (false, "-1")])
    func setFavoriteSendsRating(isFavorite: Bool, rating: String) async throws {
        let transport = StubTransport([.ok(Data())])
        try await PlexClient.stubbed(transport).setFavorite(isFavorite, trackID: "10661")
        let request = try #require(transport.recorded.first)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path == "/:/rate")
        #expect(request.queryValue("key") == "10661")
        #expect(request.queryValue("identifier") == "com.plexapp.plugins.library")
        #expect(request.queryValue("rating") == rating)
    }

    @Test func errorsAreMapped() async throws {
        let section = MusicSection(id: "3", title: "Música")
        await #expect(throws: PlexError.unauthorized) {
            try await PlexClient.stubbed(StubTransport([.status(401)])).favorites(in: section)
        }
        await #expect(throws: PlexError.http(statusCode: 500)) {
            try await PlexClient.stubbed(StubTransport([.status(500)])).favorites(in: section)
        }
        await #expect(throws: PlexError.unreachable) {
            try await PlexClient.stubbed(StubTransport([.failure(.timedOut)])).favorites(in: section)
        }
        await #expect(throws: PlexError.self) {
            try await PlexClient.stubbed(StubTransport([.ok(Data("<xml/>".utf8))])).favorites(in: section)
        }
    }

    @Test func streamAndArtworkURLs() throws {
        let client = PlexClient.stubbed(StubTransport([]))
        let track = Track(
            id: "1", title: "T", artist: "A", album: "B", duration: 1,
            artworkPath: "/library/metadata/10652/thumb/1793761300",
            streamPath: "/library/parts/12728/1735069902/file.mp3", isFavorite: true)

        let stream = try #require(client.streamURL(for: track))
        #expect(stream.absoluteString == "http://192.168.1.10:32400/library/parts/12728/1735069902/file.mp3?X-Plex-Token=test-token")

        let art = try #require(client.artworkURL(path: track.artworkPath!, size: 600))
        let components = try #require(URLComponents(url: art, resolvingAgainstBaseURL: false))
        #expect(components.path == "/photo/:/transcode")
        #expect(components.queryItems?.first { $0.name == "url" }?.value == "/library/metadata/10652/thumb/1793761300")
        #expect(components.queryItems?.first { $0.name == "width" }?.value == "600")
    }

    @Test func noStreamPathMeansNoURL() {
        let client = PlexClient.stubbed(StubTransport([]))
        let track = Track(
            id: "1", title: "T", artist: "A", album: "B", duration: 1, artworkPath: nil, streamPath: nil,
            isFavorite: false)
        #expect(client.streamURL(for: track) == nil)
    }
}

@Suite("PlexClient timeline")
struct PlexClientTimelineTests {
    @Test func timelineSendsMillisecondsAndState() async throws {
        let transport = StubTransport([.ok(Data())])
        try await PlexClient.stubbed(transport).reportTimeline(
            trackID: "10661", state: .playing, elapsed: 12.5, duration: 289.645)
        let request = try #require(transport.recorded.first)
        #expect(request.url?.path == "/:/timeline")
        #expect(request.queryValue("ratingKey") == "10661")
        #expect(request.queryValue("key") == "/library/metadata/10661")
        #expect(request.queryValue("state") == "playing")
        #expect(request.queryValue("time") == "12500")
        #expect(request.queryValue("duration") == "289645")
    }
}
