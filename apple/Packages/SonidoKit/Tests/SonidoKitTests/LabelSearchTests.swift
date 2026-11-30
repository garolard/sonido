import Foundation
import Testing

@testable import SonidoKit

@Suite("PlexClient label search")
struct LabelSearchTests {
    let music = MusicSection(id: "3", title: "Música")

    /// The real label list of the dev library (`/library/sections/3/studio?type=9`).
    static let labels: [String] = {
        let data = (try? Fixture.data("library-labels")) ?? Data()
        return (try? JSONDecoder().decode(PlexResponse<PlexTagDTO>.self, from: data).container.items.map(\.title)) ?? []
    }()

    // MARK: Matching

    @Test(arguments: ["sony music", "Music Sony", "SONY MUSIC"])
    func everyWordInAnyOrder(query: String) {
        #expect(
            Set(PlexClient.matchingLabels(query, in: Self.labels)) == [
                "Sony Music", "Sony Music | Latin", "Sony BMG Music Entertainment", "Sony Urban Music",
            ])
    }

    @Test func theExactLabelComesFirst() {
        #expect(PlexClient.matchingLabels("sony music", in: Self.labels).first == "Sony Music")
    }

    @Test func wordsMatchFromTheirStartOnly() {
        // "Arcade" contains "rca" but no word of it starts with it.
        #expect(PlexClient.matchingLabels("rca", in: Self.labels) == ["RCA"])
    }

    @Test func accentsAreIgnored() {
        #expect(PlexClient.matchingLabels("cutucupla", in: Self.labels) == ["Cutucuplá Records"])
    }

    @Test func exactFirstThenStartingWithTheWordThenTheRest() {
        let labels = ["CBS/Sony", "Sony Music", "Sony", "Ace Sony"]
        #expect(PlexClient.matchingLabels("sony", in: labels) == ["Sony", "Sony Music", "Ace Sony", "CBS/Sony"])
    }

    @Test func cappedAtFive() {
        let found = PlexClient.matchingLabels("records", in: Self.labels)
        #expect(found.count == PlexClient.labelLimit)
    }

    @Test(arguments: ["zzzz", "", " ( ) "])
    func nothingMatches(query: String) {
        #expect(PlexClient.matchingLabels(query, in: Self.labels).isEmpty)
    }

    // MARK: Search

    @Test func searchGroupsAlbumsByExactLabelNewestFirst() async throws {
        let transport = StubTransport([
            .ok(try Fixture.data("hubs-search")), .ok(try Fixture.data("library-labels")),
            .ok(try Fixture.data("albums-by-label")),
        ])
        let results = try await PlexClient.stubbed(transport).search("sony", in: music)

        #expect(
            results.labels.map(\.name) == [
                "Sony BMG Music Entertainment", "Sony Music", "Sony Music | Latin", "Sony Urban Music", "CBS/Sony",
            ])
        let latin = try #require(results.labels.first { $0.name == "Sony Music | Latin" })
        #expect(latin.albums.map(\.title) == ["Me EnRD", "Desde Otro Malecón", "¿Dónde Nos Quedamos?"])
        #expect(results.labels.flatMap(\.albums).allSatisfy { $0.artworkPath != nil && !$0.artist.isEmpty })
        // The hubs are still there.
        #expect(results.tracks.count == 3)

        let request = try #require(transport.recorded.last)
        #expect(request.url?.path == "/library/sections/3/all")
        #expect(request.queryValue("type") == "9")
        #expect(
            request.queryValue("studio")
                == "Sony BMG Music Entertainment,Sony Music,Sony Music | Latin,Sony Urban Music,CBS/Sony")
        #expect(request.queryValue("sort") == "year:desc")
        #expect(transport.recorded[1].url?.path == "/library/sections/3/studio")
        #expect(transport.recorded[1].queryValue("type") == "9")
    }

    @Test func albumsOfLabelsThatOnlyContainTheNameAreDropped() async throws {
        // Plex's `studio=RCA` also returns the album on "Arcade".
        let transport = StubTransport([
            .ok(try Fixture.data("hubs-search")), .ok(try Fixture.data("library-labels")),
            .ok(try Fixture.data("albums-by-label")),
        ])
        let results = try await PlexClient.stubbed(transport).search("rca", in: music)
        #expect(results.labels.map(\.name) == ["RCA"])
        #expect(results.labels.first?.albums.count == 5)
    }

    @Test func labelListIsFetchedOnce() async throws {
        let transport = StubTransport([
            .ok(try Fixture.data("hubs-search")), .ok(try Fixture.data("library-labels")),
            .ok(try Fixture.data("albums-by-label")),
            .ok(try Fixture.data("hubs-search")), .ok(try Fixture.data("albums-by-label")),
        ])
        let client = PlexClient.stubbed(transport)
        _ = try await client.search("sony", in: music)
        let again = try await client.search("rca", in: music)
        #expect(transport.recorded.map { $0.url?.path ?? "" }.filter { $0.hasSuffix("/studio") }.count == 1)
        #expect(again.labels.map(\.name) == ["RCA"])
    }

    @Test func noMatchingLabelSendsNoAlbumRequest() async throws {
        let transport = StubTransport([.ok(try Fixture.data("hubs-search")), .ok(try Fixture.data("library-labels"))])
        let results = try await PlexClient.stubbed(transport).search("blue", in: music)
        #expect(results.labels.isEmpty)
        #expect(transport.recorded.count == 2)
    }

    @Test func aFailedLabelLookupStillShowsTheOtherResults() async throws {
        let transport = StubTransport([.ok(try Fixture.data("hubs-search")), .status(500)])
        let results = try await PlexClient.stubbed(transport).search("sony", in: music)
        #expect(results.labels.isEmpty)
        #expect(results.tracks.count == 3)
    }

    @Test func aLabelWithACommaSendsWhatComesBeforeIt() async throws {
        let transport = StubTransport([
            .ok(try Fixture.data("hubs-search")), .ok(try Fixture.data("library-labels")),
            .ok(try Fixture.data("albums-by-label")),
        ])
        _ = try await PlexClient.stubbed(transport).search("chappell", in: music)
        #expect(transport.recorded.last?.queryValue("studio") == "Warner/Chappell Music")
    }

    @Test func albumsDecodeTheirLabel() throws {
        let response = try JSONDecoder().decode(
            PlexResponse<PlexDirectoryItemDTO>.self, from: try Fixture.data("albums-by-label"))
        #expect(response.container.items.allSatisfy { $0.studio != nil })
    }
}
