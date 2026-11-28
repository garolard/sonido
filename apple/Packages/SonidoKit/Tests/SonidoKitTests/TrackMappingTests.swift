import Foundation
import Testing
@testable import SonidoKit

@Suite("Track mapping")
struct TrackMappingTests {
    private func dto(_ overrides: [String: Any]) throws -> PlexTrackDTO {
        // Start from a real track and override fields.
        let json = try JSONSerialization.jsonObject(with: Fixture.data("track-detail")) as! [String: Any]
        var track = ((json["MediaContainer"] as! [String: Any])["Metadata"] as! [[String: Any]])[0]
        for (key, value) in overrides {
            if value is NSNull { track.removeValue(forKey: key) } else { track[key] = value }
        }
        return try JSONDecoder().decode(PlexTrackDTO.self, from: JSONSerialization.data(withJSONObject: track))
    }

    @Test func mapsRealTrack() throws {
        let track = Track(try dto([:]))
        #expect(track.id == "10661")
        #expect(track.title == "Suave")
        #expect(track.artist == "Luis Miguel")
        #expect(track.album == "Aries")
        #expect(abs(track.duration - 289.645) < 0.001)
        #expect(track.streamPath == "/library/parts/12728/1735069902/file.mp3")
        #expect(track.fileSize == 11_705_086)
    }

    @Test func artworkFallsBackTrackAlbumArtist() throws {
        #expect(Track(try dto(["thumb": "/t"])).artworkPath == "/t")
        #expect(Track(try dto(["thumb": NSNull(), "parentThumb": "/p"])).artworkPath == "/p")
        #expect(
            Track(try dto(["thumb": NSNull(), "parentThumb": NSNull(), "grandparentThumb": "/g"])).artworkPath
                == "/g")
        #expect(
            Track(try dto(["thumb": NSNull(), "parentThumb": NSNull(), "grandparentThumb": NSNull()])).artworkPath
                == nil)
    }

    @Test func trackArtistWinsOverAlbumArtist() throws {
        #expect(Track(try dto(["originalTitle": "Guest Artist"])).artist == "Guest Artist")
    }

    @Test func missingMediaMeansNoStream() throws {
        #expect(Track(try dto(["Media": NSNull()])).streamPath == nil)
    }

    @Test(arguments: [(nil, false), (2.0, false), (4.0, false), (6.0, true), (8.0, true), (10.0, true)] as [(Double?, Bool)])
    func favoriteThresholdMatchesPlex(rating: Double?, expected: Bool) throws {
        let track = Track(try dto(["userRating": rating.map { $0 as Any } ?? NSNull()]))
        #expect(track.isFavorite == expected)
    }
}
