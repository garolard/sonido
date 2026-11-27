import Foundation
import Testing
@testable import SonidoKit

@MainActor
@Suite("Search store")
struct SearchStoreTests {
    static func realResults() throws -> SearchResults {
        let favorites = try StubLibrary.realFavorites()
        return SearchResults(
            tracks: Array(favorites.prefix(3)),
            artists: [Artist(id: "10651", title: "Luis Miguel", artworkPath: nil)],
            albums: [])
    }

    /// A store whose debounce doesn't wait, with recents in a throwaway defaults suite.
    static func makeStore(_ library: StubLibrary) -> SearchStore {
        let defaults = UserDefaults(suiteName: "SearchStoreTests-\(UUID().uuidString)")!
        return SearchStore(library: library, recents: RecentSearches(defaults: defaults), sleep: { _ in })
    }

    /// Lets queued main-actor tasks run.
    static func drain() async {
        for _ in 0..<20 { await Task.yield() }
    }

    @Test func keystrokesCoalesceIntoOneSearch() async throws {
        let library = StubLibrary()
        await library.set(search: "night", .success(try Self.realResults()))
        let store = Self.makeStore(library)

        store.query = "n"
        store.query = "ni"
        store.query = "nig"
        store.query = "night"
        await store.settle()

        #expect(await library.searchCalls == ["night"])
        #expect(store.state == .loaded)
        #expect(store.resultsQuery == "night")
        #expect(store.results.tracks.count == 3)
    }

    @Test func aSlowOldResponseNeverOverwritesANewerOne() async throws {
        let library = StubLibrary()
        await library.set(search: "lu", .success(SearchResults(artists: [Artist(id: "1", title: "Old", artworkPath: nil)])))
        await library.set(search: "luis", .success(try Self.realResults()))
        await library.hold("lu")
        let store = Self.makeStore(library)

        store.query = "lu"
        while await !library.isHolding("lu") { await Task.yield() }
        store.query = "luis"
        await store.settle()
        await library.release("lu")
        await Self.drain()

        #expect(store.resultsQuery == "luis")
        #expect(store.results.artists.map(\.title) == ["Luis Miguel"])
    }

    @Test func emptyQueryGoesBackToIdleAndClearsResults() async throws {
        let library = StubLibrary()
        await library.set(search: "night", .success(try Self.realResults()))
        let store = Self.makeStore(library)
        store.query = "night"
        await store.settle()

        store.query = "   "
        #expect(store.state == .idle)
        #expect(store.results.isEmpty)
        #expect(await library.searchCalls == ["night"])
    }

    @Test func queryIsTrimmed() async throws {
        let library = StubLibrary()
        let store = Self.makeStore(library)
        store.query = "  night "
        await store.settle()
        #expect(await library.searchCalls == ["night"])
    }

    @Test func failureKeepsPreviousResultsOnScreen() async throws {
        let library = StubLibrary()
        await library.set(search: "night", .success(try Self.realResults()))
        await library.set(search: "nightx", .failure(.unreachable))
        let store = Self.makeStore(library)
        store.query = "night"
        await store.settle()

        store.query = "nightx"
        await store.settle()
        #expect(store.state == .failed(.unreachable))
        #expect(store.results.tracks.count == 3)

        await library.set(search: "nightx", .success(.empty))
        store.retry()
        await store.settle()
        #expect(store.hasNoResults)
    }

    @Test func recentsAreRecordedOnlyWhenAResultIsSelected() async throws {
        let library = StubLibrary()
        let store = Self.makeStore(library)
        store.query = "night"
        await store.settle()
        #expect(store.recents.items.isEmpty)

        store.didSelectResult()
        #expect(store.recents.items == ["night"])
    }

    @Test func noMusicLibraryFails() async throws {
        let library = StubLibrary()
        await library.set(sections: .success([]))
        let store = Self.makeStore(library)
        store.query = "night"
        await store.settle()
        #expect(store.state == .failed(.noMusicLibrary))
    }

    @Test func trackListsLoadFromTheLibrary() async throws {
        let library = StubLibrary()
        let tracks = try StubLibrary.realFavorites()
        await library.set(trackList: .success(tracks))
        let store = Self.makeStore(library)

        let artist = store.trackList(for: Artist(id: "10651", title: "Luis Miguel", artworkPath: nil))
        await artist.refresh()
        #expect(artist.state == .loaded)
        #expect(artist.tracks.count == tracks.count)
        #expect(await library.artistCalls == ["10651"])

        await library.set(trackList: .failure(.unreachable))
        let album = store.trackList(for: Album(id: "10652", title: "Aries", artist: "Luis Miguel", year: 1993, artworkPath: nil))
        await album.refresh()
        #expect(album.state == .failed(.unreachable))
        #expect(await library.albumCalls == ["10652"])
    }
}

@MainActor
@Suite("Recent searches")
struct RecentSearchesTests {
    static func defaults() -> UserDefaults {
        UserDefaults(suiteName: "RecentSearchesTests-\(UUID().uuidString)")!
    }

    @Test func newestFirstDeduplicatedAndCapped() {
        let recents = RecentSearches(defaults: Self.defaults())
        for query in ["uno", "dos", "Dónde", "tres"] { recents.add(query) }
        recents.add("donde")
        #expect(recents.items == ["donde", "tres", "dos", "uno"])

        for i in 0..<20 { recents.add("q\(i)") }
        #expect(recents.items.count == RecentSearches.limit)
        #expect(recents.items.first == "q19")
    }

    @Test func blankIsIgnoredAndClearEmpties() {
        let recents = RecentSearches(defaults: Self.defaults())
        recents.add("   ")
        #expect(recents.items.isEmpty)
        recents.add("night")
        recents.clear()
        #expect(recents.items.isEmpty)
    }

    @Test func persistsAcrossInstances() {
        let defaults = Self.defaults()
        RecentSearches(defaults: defaults).add("night")
        #expect(RecentSearches(defaults: defaults).items == ["night"])
    }
}
