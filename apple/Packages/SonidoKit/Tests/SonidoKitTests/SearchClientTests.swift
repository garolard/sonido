import Foundation
import Testing
@testable import SonidoKit

@Suite("PlexClient search")
struct SearchClientTests {
    let music = MusicSection(id: "3", title: "Música")

    @Test func searchKeepsOnlyMusicHubsFromTheMusicLibrary() async throws {
        // Real response for "blue": also has a show, movies, genres and actors from other libraries.
        let transport = StubTransport([.ok(try Fixture.data("hubs-search"))])
        let results = try await PlexClient.stubbed(transport).search("blue", in: music)

        #expect(results.artists.map(\.title) == ["Blue Öyster Cult"])
        #expect(results.albums.map(\.title) == ["The Dream Of The Blue Turtles", "Agents of Fortune"])
        #expect(results.albums.map(\.artist) == ["Sting", "Blue Öyster Cult"])
        #expect(results.albums.first?.year == 1985)
        #expect(results.tracks.count == 3)
        #expect(results.tracks.prefix(2).map(\.title) == ["Bitten Tongue Blues", "Empty Room Blues"])
        #expect(results.tracks.allSatisfy { $0.streamPath != nil })
        #expect(results.artists.allSatisfy { $0.artworkPath != nil })
    }

    @Test func searchDropsMusicHubItemsFromOtherLibraries() async throws {
        let transport = StubTransport([.ok(try Fixture.data("hubs-search"))])
        let results = try await PlexClient.stubbed(transport).search("blue", in: MusicSection(id: "5", title: "Audiolibros"))
        #expect(results.isEmpty)
    }

    @Test func searchRequest() async throws {
        let transport = StubTransport([.ok(try Fixture.data("hubs-search"))])
        _ = try await PlexClient.stubbed(transport).search("blue", in: music, limit: 7)
        let request = try #require(transport.recorded.first)
        #expect(request.url?.path == "/hubs/search")
        #expect(request.queryValue("query") == "blue")
        #expect(request.queryValue("limit") == "7")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == "test-token")
    }

    @Test(arguments: ["rock & roll", "c++", "¿Dónde=?", "a#b"])
    func searchQueryRoundTripsSpecialCharacters(query: String) async throws {
        let transport = StubTransport([.ok(try Fixture.data("hubs-search"))])
        _ = try await PlexClient.stubbed(transport).search(query, in: music)
        let request = try #require(transport.recorded.first)
        #expect(request.queryValue("query") == query)
        // `+` must be escaped: servers read a bare `+` in a query as a space.
        #expect(request.url?.absoluteString.contains("+") == false)
    }

    @Test(arguments: [("suave (live", "suave live"), ("\"night bus\"", "night bus"), ("Bang(kok)", "Bang kok")])
    func searchStripsCharactersThatBreakPlexSearch(query: String, sent: String) async throws {
        let transport = StubTransport([.ok(try Fixture.data("hubs-search"))])
        _ = try await PlexClient.stubbed(transport).search(query, in: music)
        #expect(transport.recorded.first?.queryValue("query") == sent)
    }

    @Test func searchOfOnlyStrippedCharactersSendsNothing() async throws {
        let transport = StubTransport([])
        let results = try await PlexClient.stubbed(transport).search("( \" )", in: music)
        #expect(results.isEmpty)
        #expect(transport.recorded.isEmpty)
    }

    @Test func artistTracksAreMostPlayedFirstAndPaged() async throws {
        let transport = StubTransport([.ok(try Fixture.data("artist-tracks"))])
        let artist = Artist(id: "10651", title: "Luis Miguel", artworkPath: nil)
        let tracks = try await PlexClient.stubbed(transport).tracks(ofArtist: artist, in: music)
        #expect(tracks.count == 12)
        #expect(tracks.allSatisfy { $0.streamPath != nil })

        let request = try #require(transport.recorded.first)
        #expect(request.url?.path == "/library/sections/3/all")
        #expect(request.queryValue("type") == "10")
        #expect(request.queryValue("artist.id") == "10651")
        #expect(request.queryValue("sort") == "viewCount:desc")
        #expect(request.queryValue("X-Plex-Container-Start") == "0")
    }

    @Test func albumTracksInAlbumOrder() async throws {
        let transport = StubTransport([.ok(try Fixture.data("album-children"))])
        let album = Album(id: "10652", title: "Aries", artist: "Luis Miguel", year: 1993, artworkPath: nil)
        let tracks = try await PlexClient.stubbed(transport).tracks(ofAlbum: album)
        #expect(tracks.count == 10)
        #expect(tracks.first?.title == "Suave")
        #expect(transport.recorded.first?.url?.path == "/library/metadata/10652/children")
    }
}
