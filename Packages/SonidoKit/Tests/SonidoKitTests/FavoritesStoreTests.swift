import Foundation
import Testing
@testable import SonidoKit

@MainActor
@Suite("Favorites store")
struct FavoritesStoreTests {
    @Test func loadsRealFavorites() async throws {
        let store = FavoritesStore(library: StubLibrary(favorites: .success(try StubLibrary.realFavorites())))
        #expect(store.state == .idle)
        await store.refresh()
        #expect(store.state == .loaded)
        #expect(store.tracks.count == 13)
        #expect(!store.isEmpty)
    }

    @Test func favoriteCountFollowsToggles() async throws {
        let tracks = try StubLibrary.realFavorites()
        let library = StubLibrary(favorites: .success(Array(tracks.dropFirst())))
        let store = FavoritesStore(library: library)
        await store.refresh()
        let before = store.favoriteCount
        await store.toggleFavorite(tracks[0])
        #expect(store.favoriteCount == before + 1)

        await library.failToggles(with: .unreachable)
        await store.toggleFavorite(tracks[1])
        #expect(store.favoriteCount == before + 1)  // rolled back
    }

    @Test func emptyLibrary() async {
        let store = FavoritesStore(library: StubLibrary(favorites: .success([])))
        await store.refresh()
        #expect(store.isEmpty)
    }

    @Test func noMusicLibrary() async {
        let library = StubLibrary(favorites: .success([]))
        await library.set(sections: .success([MusicSection(id: "5", title: "Audiolibros")]))
        let store = FavoritesStore(library: library)
        await store.refresh()
        #expect(store.state == .failed(.noMusicLibrary))
    }

    @Test func sectionIsResolvedOnce() async throws {
        let library = StubLibrary(favorites: .success(try StubLibrary.realFavorites()))
        let store = FavoritesStore(library: library)
        await store.refresh()
        await store.refresh()
        #expect(await library.sectionCalls == 1)
    }

    @Test func failedRefreshKeepsExistingRows() async throws {
        let library = StubLibrary(favorites: .success(try StubLibrary.realFavorites()))
        let store = FavoritesStore(library: library)
        await store.refresh()
        await library.set(favorites: .failure(.unreachable))
        await store.refresh()
        #expect(store.state == .failed(.unreachable))
        #expect(store.tracks.count == 13)
    }

    @Test func unheartFlipsImmediatelyAndKeepsRow() async throws {
        let library = StubLibrary(favorites: .success(try StubLibrary.realFavorites()))
        let store = FavoritesStore(library: library)
        await store.refresh()
        let track = store.tracks[2]
        await store.toggleFavorite(track)
        #expect(!store.isFavorite(track))
        #expect(store.tracks.contains(track))  // row stays until next refresh
        let calls = await library.setFavoriteCalls
        #expect(calls.count == 1 && calls[0].0 == false && calls[0].1 == track.id)
    }

    @Test func failedToggleRollsBack() async throws {
        let library = StubLibrary(favorites: .success(try StubLibrary.realFavorites()))
        await library.failToggles(with: .unreachable)
        let store = FavoritesStore(library: library)
        await store.refresh()
        let track = store.tracks[0]
        await store.toggleFavorite(track)
        #expect(store.isFavorite(track))
        #expect(store.toggleError == .unreachable)
    }

    @Test func refreshDropsUnheartedAndStaleCopiesFollowTheServer() async throws {
        let all = try StubLibrary.realFavorites()
        let library = StubLibrary(favorites: .success(all))
        let store = FavoritesStore(library: library)
        await store.refresh()
        await store.toggleFavorite(all[0])
        await library.set(favorites: .success(Array(all.dropFirst())))
        await store.refresh()
        #expect(store.tracks.count == 12)
        // The queue/Now Playing still hold the old copy (isFavorite == true); hearts follow the server.
        #expect(all[0].isFavorite)
        #expect(!store.isFavorite(all[0]))
    }

    @Test func trackHeartedElsewhereShowsAfterRefresh() async throws {
        let all = try StubLibrary.realFavorites()
        let library = StubLibrary(favorites: .success(Array(all.dropFirst())))
        let store = FavoritesStore(library: library)
        await store.refresh()
        #expect(!store.isFavorite(all[0]))
        await library.set(favorites: .success(all))  // hearted in Plexamp meanwhile
        await store.refresh()
        #expect(store.isFavorite(all[0]))
    }

    @Test func heartingATrackOutsideTheList() async {
        let store = FavoritesStore(library: StubLibrary(favorites: .success([])))
        let stranger = PlayQueueTests.tracks[0].with(isFavorite: false)
        await store.toggleFavorite(stranger)
        #expect(store.isFavorite(stranger))
    }
}

extension Track {
    func with(isFavorite: Bool) -> Track {
        var copy = self
        copy.isFavorite = isFavorite
        return copy
    }
}
