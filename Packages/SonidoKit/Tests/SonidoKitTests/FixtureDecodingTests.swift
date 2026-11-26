import Foundation
import Testing
@testable import SonidoKit

@Suite("Real fixtures decode")
struct FixtureDecodingTests {
    @Test(arguments: ["favorites-items", "favorite-tracks-filter", "track-detail"])
    func trackFixturesDecode(name: String) throws {
        let response = try JSONDecoder().decode(PlexResponse<PlexTrackDTO>.self, from: Fixture.data(name))
        #expect(!response.container.items.isEmpty)
        for track in response.container.items.map(Track.init) {
            #expect(!track.title.isEmpty)
            #expect(track.streamPath != nil)
            #expect(track.duration > 0)
        }
    }

    @Test func sectionsDecode() throws {
        let response = try JSONDecoder().decode(PlexResponse<PlexSectionDTO>.self, from: Fixture.data("sections"))
        #expect(response.container.items.count == 6)
    }

    @Test func favoritesFixtureAreAllFavorites() throws {
        let response = try JSONDecoder().decode(
            PlexResponse<PlexTrackDTO>.self, from: Fixture.data("favorites-items"))
        let tracks = response.container.items.map(Track.init)
        #expect(tracks.count == 13)
        #expect(tracks.allSatisfy { $0.isFavorite })
    }
}
