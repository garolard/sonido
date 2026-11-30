import Foundation
import Testing

@testable import SonidoKit

@Suite("Loudness ramps")
struct LoudnessTests {
    private static let track = Track(
        id: "10661", title: "Suave", artist: "Luis Miguel", album: "Aries", duration: 289.645,
        artworkPath: nil, streamPath: nil, isFavorite: false)

    @Test func clientFetchesRampsFromTheTrackDetail() async throws {
        let transport = StubTransport([.ok(try Fixture.data("track-loudness"))])
        let ramps = try #require(try await PlexClient.stubbed(transport).loudnessRamps(for: Self.track))
        #expect(ramps.start.first == .init(db: -51, seconds: 0))
        #expect(ramps.start.last == .init(db: 6.65, seconds: 74.4))
        #expect(ramps.end.count == 14)
        let request = try #require(transport.recorded.first)
        #expect(request.url?.path() == "/library/metadata/10661")
        #expect(request.queryValue("includeLoudnessRamps") == "1")
    }

    @Test func unanalysedTrackHasNoRamps() async throws {
        // The plain detail has loudness but no ramps.
        let transport = StubTransport([.ok(try Fixture.data("track-detail"))])
        #expect(try await PlexClient.stubbed(transport).loudnessRamps(for: Self.track) == nil)
    }

    @Test func quietSpansOfARealTrack() async throws {
        let transport = StubTransport([.ok(try Fixture.data("track-loudness"))])
        let ramps = try #require(try await PlexClient.stubbed(transport).loudnessRamps(for: Self.track))
        #expect(ramps.quietIntro == 3.2)
        #expect(ramps.quietOutro == 7.5)
    }

    @Test func loudFromTheFirstPointMeansNoQuietSpan() throws {
        let ramps = try #require(LoudnessRamps(startRamp: "-3.00 0.00;", endRamp: "-1.00 0.10;"))
        #expect(ramps.quietIntro == 0)
        #expect(ramps.quietOutro == 0.1)
    }

    @Test func malformedOrMissingRampsAreNil() {
        #expect(LoudnessRamps(startRamp: nil, endRamp: "-1.00 0.10;") == nil)
        #expect(LoudnessRamps(startRamp: "", endRamp: "-1.00 0.10;") == nil)
        #expect(LoudnessRamps(startRamp: "-1.00;", endRamp: "-1.00 0.10;") == nil)
        #expect(LoudnessRamps(startRamp: "loud 1.0;", endRamp: "-1.00 0.10;") == nil)
    }

    @Test func listedTracksKnowTheirPlaceOnTheAlbum() throws {
        let response = try JSONDecoder().decode(
            PlexResponse<PlexTrackDTO>.self, from: Fixture.data("album-children"))
        let tracks = response.container.items.map(Track.init)
        #expect(tracks[0].albumID == "10652")
        #expect(tracks[0].trackNumber == 1)
        #expect(tracks[0].discNumber == 1)
        #expect(tracks[1].trackNumber == 2)
    }

    @Test func tracksSavedBeforeAlbumFieldsStillDecode() throws {
        let old = #"""
            {"id":"1","title":"T","artist":"A","album":"B","duration":10,"isFavorite":false}
            """#
        let track = try JSONDecoder().decode(Track.self, from: Data(old.utf8))
        #expect(track.albumID == nil)
        #expect(track.trackNumber == nil)
    }
}
