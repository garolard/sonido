import Foundation
import Testing

@testable import SonidoKit

@MainActor
@Suite("Library store")
struct LibraryStoreTests {
    static func defaults() -> UserDefaults {
        UserDefaults(suiteName: "LibraryStoreTests-\(UUID().uuidString)")!
    }

    static let playlist = Playlist(
        id: "1", title: "Mix", isSmart: false, trackCount: 3, duration: 600, artworkPath: nil)

    @Test func shelvesLoadTogetherWithTheTrackCount() async throws {
        let library = StubLibrary()
        let tracks = try StubLibrary.realFavorites()
        await library.set(tracksPage: .success(CatalogPage(items: tracks, total: 981)))
        await library.set(playlists: .success([Self.playlist]))
        await library.set(
            artistsPage: .success(CatalogPage(items: [Artist(id: "a", title: "A", artworkPath: nil)], total: 556)))
        let store = LibraryStore(library: library, section: .musica, defaults: Self.defaults())
        #expect(store.isIdle)

        await store.refresh()
        #expect(store.recentTracks.items.count == tracks.count)
        #expect(store.trackCount == 981)
        #expect(store.playlists.items == [Self.playlist])
        #expect(store.topArtists.items.count == 1)
        #expect(store.recentAlbums.state == .loaded)
        #expect(store.failure == nil)
        #expect(
            Set(await library.listingCalls) == [
                "tracks recentlyAdded 20", "artists mostPlayed 20", "albums recentlyAdded 20",
            ])
    }

    @Test func oneFailingShelfDoesNotBlankTheOthers() async throws {
        let library = StubLibrary()
        await library.set(playlists: .failure(.unreachable))
        await library.set(
            artistsPage: .success(CatalogPage(items: [Artist(id: "a", title: "A", artworkPath: nil)], total: 1)))
        let store = LibraryStore(library: library, section: .musica, defaults: Self.defaults())
        await store.refresh()
        #expect(store.playlists.state == .failed(.unreachable))
        #expect(store.topArtists.state == .loaded)
        #expect(store.failure == nil)
    }

    @Test func everythingFailingIsAFailure() async throws {
        let library = StubLibrary()
        await library.set(tracksPage: .failure(.unreachable))
        await library.set(playlists: .failure(.unreachable))
        await library.set(artistsPage: .failure(.unreachable))
        await library.set(albumsPage: .failure(.unreachable))
        let store = LibraryStore(library: library, section: .musica, defaults: Self.defaults())
        await store.refresh()
        #expect(store.failure == .unreachable)
    }

    @Test func trackListsLoadFromTheLibrary() async throws {
        let library = StubLibrary()
        let tracks = try StubLibrary.realFavorites()
        await library.set(trackList: .success(tracks))
        let store = LibraryStore(library: library, section: .musica, defaults: Self.defaults())

        let artist = store.trackList(for: Artist(id: "10651", title: "Luis Miguel", artworkPath: nil))
        await artist.refresh()
        #expect(artist.tracks.count == tracks.count)
        #expect(await library.artistCalls == ["10651"])

        let playlist = store.trackList(for: Self.playlist)
        await playlist.refresh()
        #expect(await library.playlistCalls == ["1"])

        await library.set(trackList: .failure(.unreachable))
        let album = store.trackList(
            for: Album(id: "10652", title: "Aries", artist: "Luis Miguel", year: 1993, artworkPath: nil))
        await album.refresh()
        #expect(album.state == .failed(.unreachable))
        #expect(await library.albumCalls == ["10652"])
    }

    @Test(arguments: [false, true])
    func collectionRefreshKeepsRowsOnFailureAndPlaysTheRefreshedOrder(isAlbum: Bool) async throws {
        let library = StubLibrary()
        let initial = Array(PlayQueueTests.tracks.prefix(3))
        await library.set(trackList: .success(initial))
        let libraryStore = LibraryStore(library: library, section: .musica, defaults: Self.defaults())
        let store =
            isAlbum
            ? libraryStore.trackList(
                for: Album(id: "album", title: "Album", artist: "Artist", year: nil, artworkPath: nil))
            : libraryStore.trackList(for: Self.playlist)
        await store.refresh()
        #expect(store.tracks == initial)
        await library.set(trackList: .failure(.unreachable))
        await store.refresh()
        #expect(store.tracks == initial)
        #expect(store.state == .failed(.unreachable))
        let refreshed = Array(initial.reversed())
        await library.set(trackList: .success(refreshed))
        await store.refresh()
        #expect(store.state == .loaded)
        let engine = PlaybackEngine(player: FakeAudioPlayer()) { _ in URL(string: "https://example.test/audio") }
        engine.play(store.tracks, at: 1, from: "Collection")
        #expect(engine.currentTrack == refreshed[1])
        #expect(engine.upNext.map(\.track) == [refreshed[2]])
        await library.set(trackList: .success([]))
        await store.refresh()
        #expect(store.tracks.isEmpty && store.state == .loaded)
    }

    @Test func seeAllListsRememberTheirSort() async throws {
        let library = StubLibrary()
        let artists = ["Ana", "Ábside", "bossa", "Zeta", "2Pac", ""].enumerated().map {
            Artist(id: String($0), title: $1, artworkPath: nil)
        }
        await library.set(artistsPage: .success(CatalogPage(items: artists, total: artists.count)))
        let defaults = Self.defaults()
        let store = LibraryStore(library: library, section: .musica, defaults: defaults)

        let list = store.allArtists()
        #expect(list.sort == .title)
        await list.refresh()
        #expect(list.isAlphabetical)
        #expect(list.sections.map(\.letter) == ["A", "B", "Z", "#"])
        #expect(list.sections.first?.items.map(\.title) == ["Ana", "Ábside"])
        #expect(list.sections.last?.items.count == 2)
        #expect(list.position(of: artists[3]) == 3)

        list.sort = .mostPlayed
        await list.settle()
        #expect(!list.isAlphabetical)
        #expect(list.sections.isEmpty)
        #expect(await library.listingCalls.suffix(2) == ["artists title all", "artists mostPlayed all"])

        #expect(store.allArtists().sort == .mostPlayed)  // remembered
        #expect(LibraryStore(library: library, section: .musica, defaults: Self.defaults()).allArtists().sort == .title)
    }

    @Test func defaultSorts() {
        let store = LibraryStore(library: StubLibrary(), section: .musica, defaults: Self.defaults())
        #expect(store.allAlbums().sort == .recentlyAdded)
        #expect(store.allTracks().sort == .recentlyAdded)
    }
}
