import Foundation
import Testing
@testable import SonidoKit

@Suite("PlexClient library")
struct LibraryClientTests {
    let music = MusicSection(id: "3", title: "Música")

    /// Answers the playlist list and each smart playlist's detail by URL path.
    static func playlistServer() throws -> RoutingTransport {
        let list = try Fixture.data("playlists")
        let favorites = try Fixture.data("playlist-favorites-detail")
        let fresh = try Fixture.data("playlist-fresh-detail")
        return RoutingTransport { request in
            switch request.url?.path {
            case "/playlists": .ok(list)
            case "/playlists/3158": .ok(favorites)
            case "/playlists/3162": .ok(fresh)
            default: .ok(fresh)  // other smart playlists: a non-hearts rule
            }
        }
    }

    static func client(_ transport: any HTTPTransport) -> PlexClient {
        PlexClient(
            baseURL: URL(string: "http://192.168.1.10:32400")!, token: "test-token",
            clientInfo: PlexClientInfo(identifier: "test-client", deviceName: "Test Device"), transport: transport)
    }

    @Test func playlistsDropFavoritesAndEmptyOnesRegularFirst() async throws {
        let playlists = try await Self.client(Self.playlistServer()).playlists()
        let titles = playlists.map(\.title)
        #expect(!titles.contains("❤️ Tracks"))
        #expect(!titles.contains("Recently Added"))  // smart, 0 tracks
        #expect(titles.contains("Fresh ❤️"))  // hearts + a date rule: a different playlist
        #expect(titles.count == 14)
        let firstSmart = try #require(playlists.firstIndex { $0.isSmart })
        #expect(playlists[firstSmart...].allSatisfy { $0.isSmart })
        #expect(playlists.allSatisfy { $0.artworkPath != nil && $0.trackCount > 0 })
    }

    @Test func playlistArtworkPrefersItsOwnImageOverTheMosaic() async throws {
        let playlists = try await Self.client(Self.playlistServer()).playlists()
        let custom = try #require(playlists.first { $0.title == "94.7 Zmooth R&B" })
        #expect(custom.artworkPath?.hasPrefix("/library/metadata/") == true)
        let mosaic = try #require(playlists.first { $0.title == "Coffee Table Jazz" })
        #expect(mosaic.artworkPath?.contains("/composite/") == true)
        #expect(custom.duration > 0)
    }

    @Test func favoritesRuleNeedsTheHeartRuleAlone() throws {
        let hearts =
            "library://x/directory//library/sections/3/all?type=10&track.userRating%3E%3E=4&group=guid&having=min(album.originallyAvailableAt)&sort=track.lastRatedAt"
        let fresh =
            "library://x/directory//library/sections/3/all?type=10&track.lastViewedAt%3C%3C=-1mon&track.userRating%3E%3E=4&sort=lastViewedAt"
        let realHearts =
            "library://x/directory/%2Flibrary%2Fsections%2F3%2Fall%3Ftype%3D10%26track.userRating%253E%253E%3D4%26group%3Dguid%26having%3Dmin(album.originallyAvailableAt)%26sort%3Dtrack.lastRatedAt"
        #expect(Playlist.isFavoritesRule(hearts))
        #expect(Playlist.isFavoritesRule(realHearts))
        #expect(!Playlist.isFavoritesRule(fresh))
        #expect(!Playlist.isFavoritesRule(nil))
        #expect(!Playlist.isFavoritesRule("library://x/directory//library/sections/3/all?type=10"))
    }

    @Test func listingWithLimitAsksForOnePage() async throws {
        let transport = StubTransport([.ok(try Fixture.data("library-tracks"))])
        let page = try await PlexClient.stubbed(transport).tracks(in: music, sort: .recentlyAdded, limit: 20)
        #expect(page.items.count == 20)
        #expect(page.total == 981)
        #expect(transport.recorded.count == 1)
        let request = try #require(transport.recorded.first)
        #expect(request.url?.path == "/library/sections/3/all")
        #expect(request.queryValue("type") == "10")
        #expect(request.queryValue("sort") == "addedAt:desc")
        #expect(request.queryValue("X-Plex-Container-Start") == "0")
        #expect(request.queryValue("X-Plex-Container-Size") == "20")
    }

    @Test func artistsAndAlbumsListings() async throws {
        let transport = StubTransport([.ok(try Fixture.data("library-artists")), .ok(try Fixture.data("library-albums"))])
        let client = PlexClient.stubbed(transport)
        let artists = try await client.artists(in: music, sort: .mostPlayed, limit: 20)
        let albums = try await client.albums(in: music, sort: .recentlyAdded, limit: 20)
        #expect(artists.items.count == 20)
        #expect(artists.total == 556)
        #expect(albums.items.count == 20)
        #expect(albums.total == 741)
        #expect(albums.items.allSatisfy { !$0.artist.isEmpty })
        #expect(transport.recorded.map { $0.queryValue("type") } == ["8", "9"])
        #expect(transport.recorded.map { $0.queryValue("sort") } == ["viewCount:desc", "addedAt:desc"])
    }

    @Test func fullListingPagesUntilTheTotal() async throws {
        let transport = StubTransport([
            .ok(try Fixture.slicing("library-tracks", 0..<10, totalSize: 15)),
            .ok(try Fixture.slicing("library-tracks", 10..<15, totalSize: 15)),
        ])
        let page = try await PlexClient.stubbed(transport).tracks(in: music, sort: .title)
        #expect(page.items.count == 15)
        #expect(transport.recorded.map { $0.queryValue("X-Plex-Container-Start") } == ["0", "10"])
        #expect(transport.recorded.first?.queryValue("sort") == "titleSort")
    }

    @Test func playlistTracks() async throws {
        let transport = StubTransport([.ok(try Fixture.data("favorites-items"))])
        let playlist = Playlist(id: "3158", title: "Mix", isSmart: false, trackCount: 13, duration: 0, artworkPath: nil)
        let tracks = try await PlexClient.stubbed(transport).tracks(ofPlaylist: playlist)
        #expect(tracks.count == 13)
        #expect(transport.recorded.first?.url?.path == "/playlists/3158/items")
    }

    @Test func searchReturnsAudioPlaylists() async throws {
        let transport = StubTransport([.ok(try Fixture.data("hubs-search-playlist"))])
        let results = try await PlexClient.stubbed(transport).search("jazz", in: music)
        #expect(results.playlists.map(\.title) == ["Coffee Table Jazz"])
        #expect(!results.tracks.isEmpty)
    }
}
