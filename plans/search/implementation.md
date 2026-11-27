# Implementation: search

Generated from `plans/search/plan.md` and the Search mockups on the design canvas
(https://claude.ai/artifact/4StKmWoshzp9Qf2AWFfREU, "Search — the shipped room" section). Follow the
steps in order. Every `#### \`path\`` heading is followed by the **complete** file content (new
file or full replacement). Edits that aren't full replacements are described inline. Stop at
every **STOP & COMMIT**.

Notes found while generating (they refine the plan):
- `hubs-search.json` is captured for the query **"blue"**: it hits all three music hubs (1 artist,
  2 albums, 3 tracks) plus a show, movies, genres and actors from other libraries, and includes a
  real track with an empty title and no artwork.
- `URLComponents` escapes `&`, `=`, `#` and accents in query values but **not `+`**, which Plex
  would read as a space ("c++" → "c  "). `plexURL` now escapes `+` for every request.
- Plex sends `librarySectionID` as a number on search results and omits it on library listings,
  so `PlexTrackDTO` gains an optional `librarySectionID: Int?`.
- Favorites' paging loop becomes a private `allTracks(path:query:)`, shared with the artist and
  album listings. The favorites request is unchanged (its tests cover it).
- A small `TrackListStore` (SonidoKit) backs the artist and album screens; `SearchStore` hands
  them out so they share its resolved music section.
- iOS rows in Search and on the artist screen show a heart button (as in the mockups) instead of
  the duration, so `TrackRow` gains `subtitle` and `accessory`. The row is now an `HStack` of a
  play button and the heart, because a button can't live inside another button's label.
- The mockups' custom "‹ Search" back capsule is the system back button: on pushed screens the
  navigation bar stays (transparent background), which is the native behaviour.
- The plan's "TrackRow moved unchanged" becomes "moved and extended"; Favorites keeps using it
  exactly as before (defaults: artist subtitle, duration accessory).
- Fixed after step 5 (found on device): the iOS search field didn't show, because the Search
  root hid its navigation bar and `.searchable` lives there. The bar now stays (transparent), the
  field sits at the top of the screen (not in the tab bar as in the mockup: with a
  `NavigationStack` inside `Tab(role: .search)`, iOS 27 places it in the navigation bar), and the
  separate "Search" display title is gone since the field heads the screen. `SearchView` has a
  `#Preview` of the tab to check this.

---

## Step 1: Kit: search, artist and album tracks

- [x] Capture the fixtures (auto-redacted by `scripts/redact-fixture.py`):
      `scripts/plex.sh "/hubs/search?query=blue&limit=20" hubs-search`,
      `scripts/plex.sh "/library/sections/3/all?type=10&artist.id=10651&sort=viewCount:desc" artist-tracks`,
      `scripts/plex.sh "/library/metadata/10652/children" album-children`.
- [x] Add `Models/Catalog.swift`; replace `Models/PlexDTO.swift`, `Plex/PlexClient.swift` and
      `Library/LibraryService.swift` (below).
- [x] `Plex/PlexHTTP.swift` › `plexURL`: right after
      `components.queryItems = (components.queryItems ?? []) + query`, add
      ```swift
      // URLComponents leaves `+` alone, and servers read it as a space.
      components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
      ```
- [x] Tests: move `StubLibrary` out of `FavoritesStoreTests.swift` into
      `Support/StubLibrary.swift` (below, extended for search) and delete it from
      `FavoritesStoreTests.swift` (the actor and its doc comment at the top of the file). Add
      `SearchClientTests.swift` (below).
- [x] `docs/plex-api/README.md`: add these rows to the endpoint table (after "Artist detail"),
      and the finding below to Findings.
      ```
      | Search | `GET /hubs/search?query={q}&limit={n}` → one hub per type. `sectionId` is **ignored** (returns movies, shows, actors… from every library): keep hubs `artist`/`album`/`track` and items with `librarySectionID` = the music section. Word matching on titles, accent/case-insensitive, typo-tolerant | ✅ `hubs-search.json` |
      | Artist's tracks | `GET /library/sections/{id}/all?type=10&artist.id={artistId}&sort=viewCount:desc` | ✅ `artist-tracks.json` |
      | Album's tracks | `GET /library/metadata/{albumId}/children` (album order) | ✅ `album-children.json` |
      | ~~Section search~~ | `GET /library/sections/{id}/search?type=10&query=…` returns nothing: don't use | ✅ |
      ```
      Finding: "- Search matches words in titles only: searching an artist's name returns the
      artist but none of their tracks (open the artist). `+` in a query must be sent as `%2B`."
- [x] `scripts/test.sh` passes.

#### `Packages/SonidoKit/Sources/SonidoKit/Models/Catalog.swift`

```swift
import Foundation

/// A Plex artist.
public struct Artist: Identifiable, Hashable, Sendable {
    /// Plex `ratingKey`.
    public let id: String
    public let title: String
    public let artworkPath: String?

    public init(id: String, title: String, artworkPath: String?) {
        self.id = id
        self.title = title
        self.artworkPath = artworkPath
    }
}

/// A Plex album. The library is track-centric, so albums are a secondary way in.
public struct Album: Identifiable, Hashable, Sendable {
    /// Plex `ratingKey`.
    public let id: String
    public let title: String
    /// The album artist (Plex `parentTitle`).
    public let artist: String
    public let year: Int?
    public let artworkPath: String?

    public init(id: String, title: String, artist: String, year: Int?, artworkPath: String?) {
        self.id = id
        self.title = title
        self.artist = artist
        self.year = year
        self.artworkPath = artworkPath
    }
}

/// One search, music only. Each list keeps Plex's relevance order.
public struct SearchResults: Hashable, Sendable {
    public var tracks: [Track]
    public var artists: [Artist]
    public var albums: [Album]

    public init(tracks: [Track] = [], artists: [Artist] = [], albums: [Album] = []) {
        self.tracks = tracks
        self.artists = artists
        self.albums = albums
    }

    public static let empty = SearchResults()

    public var isEmpty: Bool { tracks.isEmpty && artists.isEmpty && albums.isEmpty }
}

extension Artist {
    init(_ dto: PlexDirectoryItemDTO) {
        self.init(id: dto.ratingKey, title: dto.title, artworkPath: dto.thumb)
    }
}

extension Album {
    init(_ dto: PlexDirectoryItemDTO) {
        self.init(
            id: dto.ratingKey, title: dto.title, artist: dto.parentTitle ?? "", year: dto.year,
            artworkPath: dto.thumb ?? dto.parentThumb)
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoKit/Models/PlexDTO.swift`

```swift
import Foundation

// Wire types for Plex JSON. Internal: the rest of the app only sees domain models.

struct PlexResponse<Item: Decodable>: Decodable {
    let container: PlexContainer<Item>
    enum CodingKeys: String, CodingKey { case container = "MediaContainer" }
}

struct PlexContainer<Item: Decodable>: Decodable {
    let size: Int?
    let totalSize: Int?
    /// Plex puts items under `Metadata` (tracks, playlists) or `Directory` (sections).
    let items: [Item]

    enum CodingKeys: String, CodingKey {
        case size, totalSize
        case metadata = "Metadata"
        case directory = "Directory"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        size = try c.decodeIfPresent(Int.self, forKey: .size)
        totalSize = try c.decodeIfPresent(Int.self, forKey: .totalSize)
        items =
            try c.decodeIfPresent([Item].self, forKey: .metadata)
            ?? c.decodeIfPresent([Item].self, forKey: .directory)
            ?? []
    }
}

struct PlexSectionDTO: Decodable {
    let key: String
    let type: String
    let title: String
}

struct PlexTrackDTO: Decodable {
    let ratingKey: String
    let title: String
    /// Track-level artist; Plex sets it when it differs from the album artist (features, compilations).
    let originalTitle: String?
    let grandparentTitle: String?
    let parentTitle: String?
    let duration: Int?
    let thumb: String?
    let parentThumb: String?
    let grandparentThumb: String?
    let userRating: Double?
    /// Set on search results (which span every library); absent on library listings.
    let librarySectionID: Int?
    let media: [Media]?

    enum CodingKeys: String, CodingKey {
        case ratingKey, title, originalTitle, grandparentTitle, parentTitle, duration
        case thumb, parentThumb, grandparentThumb, userRating, librarySectionID
        case media = "Media"
    }

    struct Media: Decodable {
        let part: [Part]?
        enum CodingKeys: String, CodingKey { case part = "Part" }
    }

    struct Part: Decodable {
        let key: String
    }
}

/// An artist or album item (search hubs, library listings).
struct PlexDirectoryItemDTO: Decodable {
    let ratingKey: String
    let title: String
    /// Album artist, on albums.
    let parentTitle: String?
    let year: Int?
    let thumb: String?
    let parentThumb: String?
    let librarySectionID: Int?
}

/// `GET /hubs/search`: one hub per result type, across **every** library on the server
/// (`sectionId` is ignored). Only the music hubs are decoded; the rest (movies, shows, actors,
/// photos…) have other shapes and are skipped.
struct PlexHubSearchResponse: Decodable {
    let hubs: [PlexHubDTO]

    private enum Outer: String, CodingKey { case container = "MediaContainer" }
    private enum Inner: String, CodingKey { case hub = "Hub" }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Outer.self)
            .nestedContainer(keyedBy: Inner.self, forKey: .container)
        hubs = try container.decodeIfPresent([PlexHubDTO].self, forKey: .hub) ?? []
    }
}

struct PlexHubDTO: Decodable {
    let type: String
    let tracks: [PlexTrackDTO]
    let directories: [PlexDirectoryItemDTO]

    enum CodingKeys: String, CodingKey {
        case type
        case metadata = "Metadata"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        switch type {
        case "track":
            tracks = try c.decodeIfPresent([PlexTrackDTO].self, forKey: .metadata) ?? []
            directories = []
        case "artist", "album":
            tracks = []
            directories = try c.decodeIfPresent([PlexDirectoryItemDTO].self, forKey: .metadata) ?? []
        default:
            tracks = []
            directories = []
        }
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoKit/Plex/PlexClient.swift`

```swift
import Foundation

/// Talks to one Plex Media Server with one access token.
public actor PlexClient {
    public nonisolated let baseURL: URL
    private nonisolated let token: String
    private let http: PlexHTTP

    /// Items per page when listing; Plex handles a few hundred comfortably.
    static let pageSize = 200

    public init(
        baseURL: URL, token: String, clientInfo: PlexClientInfo,
        transport: any HTTPTransport = URLSession.shared
    ) {
        self.baseURL = baseURL
        self.token = token
        self.http = PlexHTTP(transport: transport, clientInfo: clientInfo)
    }

    /// All music-type libraries on the server.
    public func musicSections() async throws(PlexError) -> [MusicSection] {
        let url = try baseURL.plexURL(path: "/library/sections")
        let response = try await http.decode(
            PlexResponse<PlexSectionDTO>.self, from: http.request(.get, url, token: token))
        return response.container.items
            .filter { $0.type == "artist" }
            .map { MusicSection(id: $0.key, title: $0.title) }
    }

    /// Favorite tracks in a library, most recently hearted first. Fetches every page.
    public func favorites(in section: MusicSection) async throws(PlexError) -> [Track] {
        try await allTracks(
            path: "/library/sections/\(section.id)/all",
            query: [
                URLQueryItem(name: "type", value: "10"),
                URLQueryItem(name: "userRating>>", value: String(Int(favoriteRatingThreshold))),
                URLQueryItem(name: "sort", value: "lastRatedAt:desc"),
            ])
    }

    /// Searches artists, albums and tracks in `section`. Plex matches words in titles,
    /// ignoring accents and case, and tolerates small typos. Its search spans every library
    /// (movies, shows…), so everything outside the music hubs and `section` is dropped here.
    public func search(_ query: String, in section: MusicSection, limit: Int = 20) async throws(PlexError)
        -> SearchResults
    {
        let url = try baseURL.plexURL(
            path: "/hubs/search",
            query: [
                URLQueryItem(name: "query", value: query),
                URLQueryItem(name: "limit", value: String(limit)),
            ])
        let hubs = try await http.decode(PlexHubSearchResponse.self, from: http.request(.get, url, token: token)).hubs
        let sectionID = Int(section.id)
        func inSection(_ id: Int?) -> Bool { id == sectionID }

        var results = SearchResults()
        for hub in hubs {
            switch hub.type {
            case "track":
                results.tracks += hub.tracks.filter { inSection($0.librarySectionID) }.map(Track.init)
            case "artist":
                results.artists += hub.directories.filter { inSection($0.librarySectionID) }.map(Artist.init)
            case "album":
                results.albums += hub.directories.filter { inSection($0.librarySectionID) }.map(Album.init)
            default:
                continue
            }
        }
        return results
    }

    /// Every track by `artist` in `section`, most played first (the library is track-centric,
    /// so plays matter more than album order).
    public func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track] {
        try await allTracks(
            path: "/library/sections/\(section.id)/all",
            query: [
                URLQueryItem(name: "type", value: "10"),
                URLQueryItem(name: "artist.id", value: artist.id),
                URLQueryItem(name: "sort", value: "viewCount:desc"),
            ])
    }

    /// The tracks of `album`, in album order.
    public func tracks(ofAlbum album: Album) async throws(PlexError) -> [Track] {
        try await allTracks(path: "/library/metadata/\(album.id)/children", query: [])
    }

    /// Hearts (5 stars) or clears the rating of a track. Syncs with every Plex client.
    public func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError) {
        let url = try baseURL.plexURL(
            path: "/:/rate",
            query: [
                URLQueryItem(name: "key", value: trackID),
                URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
                URLQueryItem(name: "rating", value: isFavorite ? "10" : "-1"),
            ])
        try await http.send(http.request(.put, url, token: token))
    }

    /// Reports playback progress. Plex counts the play by itself once a track reaches the end
    /// (checked live: playing → stopped near the end increments `viewCount`), so there's no
    /// separate scrobble call; sending one would double-count.
    public func reportTimeline(
        trackID: String, state: PlaybackReportState, elapsed: TimeInterval, duration: TimeInterval
    ) async throws(PlexError) {
        let url = try baseURL.plexURL(
            path: "/:/timeline",
            query: [
                URLQueryItem(name: "ratingKey", value: trackID),
                URLQueryItem(name: "key", value: "/library/metadata/\(trackID)"),
                URLQueryItem(name: "state", value: state.rawValue),
                URLQueryItem(name: "time", value: String(Int(elapsed * 1000))),
                URLQueryItem(name: "duration", value: String(Int(duration * 1000))),
            ])
        try await http.send(http.request(.get, url, token: token))
    }

    /// Direct-play URL for a track. The token rides in the query because AVPlayer can't add headers.
    public nonisolated func streamURL(for track: Track) -> URL? {
        guard let path = track.streamPath else { return nil }
        return try? baseURL.plexURL(path: path, query: [URLQueryItem(name: "X-Plex-Token", value: token)])
    }

    /// Server-resized square JPEG of `path` (a `thumb`), `size` pixels per side.
    public nonisolated func artworkURL(path: String, size: Int) -> URL? {
        try? baseURL.plexURL(
            path: "/photo/:/transcode",
            query: [
                URLQueryItem(name: "width", value: String(size)),
                URLQueryItem(name: "height", value: String(size)),
                URLQueryItem(name: "minSize", value: "1"),
                URLQueryItem(name: "upscale", value: "1"),
                URLQueryItem(name: "url", value: path),
                URLQueryItem(name: "X-Plex-Token", value: token),
            ])
    }

    /// Fetches every page of a track listing.
    private func allTracks(path: String, query: [URLQueryItem]) async throws(PlexError) -> [Track] {
        var tracks: [Track] = []
        while true {
            let url = try baseURL.plexURL(
                path: path,
                query: query + [
                    URLQueryItem(name: "X-Plex-Container-Start", value: String(tracks.count)),
                    URLQueryItem(name: "X-Plex-Container-Size", value: String(Self.pageSize)),
                ])
            let page = try await http.decode(
                PlexResponse<PlexTrackDTO>.self, from: http.request(.get, url, token: token)
            ).container
            tracks += page.items.map(Track.init)
            let total = page.totalSize ?? tracks.count
            if page.items.isEmpty || tracks.count >= total { return tracks }
        }
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoKit/Library/LibraryService.swift`

```swift
import Foundation

/// The library calls the stores need. `PlexClient` is the real one; tests stub it.
public protocol LibraryService: Sendable {
    func musicSections() async throws(PlexError) -> [MusicSection]
    func favorites(in section: MusicSection) async throws(PlexError) -> [Track]
    func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError)
    func search(_ query: String, in section: MusicSection, limit: Int) async throws(PlexError) -> SearchResults
    func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track]
    func tracks(ofAlbum album: Album) async throws(PlexError) -> [Track]
}

extension PlexClient: LibraryService {}

public enum LoadState: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case failed(PlexError)
}
```

#### `Packages/SonidoKit/Tests/SonidoKitTests/Support/StubLibrary.swift`

```swift
import Foundation
@testable import SonidoKit

/// Library stub backed by the real fixtures. Searches can be held mid-flight to test ordering.
actor StubLibrary: LibraryService {
    var favoritesResult: Result<[Track], PlexError>
    var sectionsResult: Result<[MusicSection], PlexError> = .success([MusicSection(id: "3", title: "Música")])
    var setFavoriteError: PlexError?
    private(set) var setFavoriteCalls: [(Bool, String)] = []
    private(set) var sectionCalls = 0

    var searchResults: [String: Result<SearchResults, PlexError>] = [:]
    private(set) var searchCalls: [String] = []
    private var heldQueries: Set<String> = []
    private var held: [String: CheckedContinuation<Void, Never>] = [:]

    var trackListResult: Result<[Track], PlexError> = .success([])
    private(set) var artistCalls: [String] = []
    private(set) var albumCalls: [String] = []

    init(favorites: Result<[Track], PlexError> = .success([])) { favoritesResult = favorites }

    static func realFavorites() throws -> [Track] {
        try JSONDecoder().decode(PlexResponse<PlexTrackDTO>.self, from: Fixture.data("favorites-items"))
            .container.items.map(Track.init)
    }

    func musicSections() async throws(PlexError) -> [MusicSection] {
        sectionCalls += 1
        return try sectionsResult.get()
    }
    func favorites(in section: MusicSection) async throws(PlexError) -> [Track] { try favoritesResult.get() }
    func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError) {
        setFavoriteCalls.append((isFavorite, trackID))
        if let setFavoriteError { throw setFavoriteError }
    }

    func search(_ query: String, in section: MusicSection, limit: Int) async throws(PlexError) -> SearchResults {
        searchCalls.append(query)
        if heldQueries.contains(query) {
            await withCheckedContinuation { held[query] = $0 }
        }
        return try (searchResults[query] ?? .success(.empty)).get()
    }

    func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track] {
        artistCalls.append(artist.id)
        return try trackListResult.get()
    }

    func tracks(ofAlbum album: Album) async throws(PlexError) -> [Track] {
        albumCalls.append(album.id)
        return try trackListResult.get()
    }

    func set(favorites: Result<[Track], PlexError>) { favoritesResult = favorites }
    func set(sections: Result<[MusicSection], PlexError>) { sectionsResult = sections }
    func failToggles(with error: PlexError?) { setFavoriteError = error }
    func set(search query: String, _ result: Result<SearchResults, PlexError>) { searchResults[query] = result }
    func set(trackList: Result<[Track], PlexError>) { trackListResult = trackList }

    /// The next search for `query` waits until `release(query)`.
    func hold(_ query: String) { heldQueries.insert(query) }
    func isHolding(_ query: String) -> Bool { held[query] != nil }
    func release(_ query: String) {
        heldQueries.remove(query)
        held.removeValue(forKey: query)?.resume()
    }
}
```

#### `Packages/SonidoKit/Tests/SonidoKitTests/SearchClientTests.swift`

```swift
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
```

**STOP & COMMIT**: `feat(kit): Plex search, artist and album tracks`

---

## Step 2: Kit: SearchStore, RecentSearches, TrackListStore

- [x] Add the three files and `SearchStoreTests.swift` (below).
- [x] `scripts/test.sh` passes.

#### `Packages/SonidoKit/Sources/SonidoKit/Library/SearchStore.swift`

```swift
import Foundation
import Observation

/// The Search screen's data. The view writes `query` on every keystroke; the store waits for a
/// short pause, searches, and only ever shows the answer to the latest query.
@Observable
@MainActor
public final class SearchStore {
    /// What's in the search field. Setting it schedules a search.
    public var query = "" {
        didSet { if query != oldValue { schedule() } }
    }
    /// The latest results. Kept on screen while a newer query loads or fails.
    public private(set) var results: SearchResults = .empty
    /// The query `results` answer ("No results for …").
    public private(set) var resultsQuery = ""
    public private(set) var state: LoadState = .idle
    public let recents: RecentSearches

    @ObservationIgnored private let library: any LibraryService
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var section: MusicSection?

    /// Results per kind (tracks, artists, albums).
    static let limit = 20

    public init(
        library: any LibraryService,
        recents: RecentSearches,
        debounce: Duration = .milliseconds(250),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.library = library
        self.recents = recents
        self.debounce = debounce
        self.sleep = sleep
    }

    /// `query` without surrounding spaces; empty means "show recents".
    public var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Nothing matched the latest finished search.
    public var hasNoResults: Bool { state == .loaded && results.isEmpty && !trimmedQuery.isEmpty }

    /// The user acted on a result (played a track, opened an artist or album): that is the
    /// signal of a good search, so the query becomes a recent search. Never on keystrokes.
    public func didSelectResult() {
        recents.add(trimmedQuery)
    }

    /// Runs the current query again right away (after a failure).
    public func retry() {
        schedule(immediately: true)
    }

    /// Tracks of an artist from the results, for the artist screen.
    public func trackList(for artist: Artist) -> TrackListStore {
        TrackListStore { [library] () async throws(PlexError) -> [Track] in
            try await library.tracks(ofArtist: artist, in: self.resolveSection())
        }
    }

    /// Tracks of an album from the results, for the album screen.
    public func trackList(for album: Album) -> TrackListStore {
        TrackListStore { [library] () async throws(PlexError) -> [Track] in
            try await library.tracks(ofAlbum: album)
        }
    }

    private func schedule(immediately: Bool = false) {
        task?.cancel()
        let query = trimmedQuery
        guard !query.isEmpty else {
            results = .empty
            resultsQuery = ""
            state = .idle
            return
        }
        if results.isEmpty { state = .loading }
        task = Task { [weak self, debounce, sleep] in
            do {
                if !immediately { try await sleep(debounce) }
                try Task.checkCancellation()
            } catch {
                return
            }
            await self?.run(query)
        }
    }

    private func run(_ query: String) async {
        do {
            let found = try await library.search(query, in: resolveSection(), limit: Self.limit)
            guard isCurrent(query) else { return }
            results = found
            resultsQuery = query
            state = .loaded
        } catch {
            guard isCurrent(query) else { return }
            state = .failed(error)
        }
    }

    /// A response may only land if nobody typed since it was asked for.
    private func isCurrent(_ query: String) -> Bool {
        !Task.isCancelled && trimmedQuery == query
    }

    private func resolveSection() async throws(PlexError) -> MusicSection {
        if let section { return section }
        guard let primary = MusicSection.primary(in: try await library.musicSections()) else {
            throw .noMusicLibrary
        }
        section = primary
        return primary
    }

    /// Waits for the pending search (tests).
    func settle() async {
        await task?.value
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoKit/Library/RecentSearches.swift`

```swift
import Foundation
import Observation

/// Searches that led somewhere, newest first. Kept on this device only.
@Observable
@MainActor
public final class RecentSearches {
    public private(set) var items: [String]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String

    public static let limit = 8

    public init(defaults: UserDefaults = .standard, key: String = "recentSearches") {
        self.defaults = defaults
        self.key = key
        items = defaults.stringArray(forKey: key) ?? []
    }

    /// Moves `query` to the top. The same search typed differently ("Dónde", "donde") is one entry,
    /// shown as last typed.
    public func add(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        items.removeAll { $0.compare(query, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        items.insert(query, at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        defaults.set(items, forKey: key)
    }

    public func clear() {
        items = []
        defaults.removeObject(forKey: key)
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoKit/Library/TrackListStore.swift`

```swift
import Foundation
import Observation

/// A loadable list of tracks: an artist's or an album's. Existing rows stay on screen while
/// refreshing, like Favorites.
@Observable
@MainActor
public final class TrackListStore {
    public private(set) var tracks: [Track] = []
    public private(set) var state: LoadState = .idle

    @ObservationIgnored private let load: @MainActor () async throws(PlexError) -> [Track]

    public init(load: @escaping @MainActor () async throws(PlexError) -> [Track]) {
        self.load = load
    }

    public func refresh() async {
        if tracks.isEmpty { state = .loading }
        do {
            tracks = try await load()
            state = .loaded
        } catch {
            state = .failed(error)
        }
    }
}
```

#### `Packages/SonidoKit/Tests/SonidoKitTests/SearchStoreTests.swift`

```swift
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
```

**STOP & COMMIT**: `feat(kit): search-as-you-type store and recent searches`

---

## Step 3: iOS: Search tab, artist and album screens

- [x] `SonidoDesign/Tokens/Layout.swift` › `Sizes`, append inside the enum:
      ```swift
      /// iOS search result tiles.
      public static let artistTile: CGFloat = 104
      public static let albumTile: CGFloat = 140
      #if os(tvOS)
      public static let artistArt: CGFloat = 240
      public static let albumArt: CGFloat = 320
      #else
      public static let artistArt: CGFloat = 128
      public static let albumArt: CGFloat = 192
      #endif
      ```
- [x] Replace `Shared/LibrarySession.swift`; add `Shared/SearchRoute.swift` (below).
- [x] `Sonido/RootView.swift` and `SonidoTV/TVRootView.swift`: add `.environment(session.search)`
      after `.environment(session.favorites)`.
- [x] `Sonido/FavoritesView.swift`: delete the private `MessageView` and `TrackRow` (they move to
      their own files below; `MessageView` becomes internal).
- [x] Add `Sonido/MessageView.swift`, `Sonido/TrackRow.swift`, `Sonido/TrackListSupport.swift`,
      `Sonido/SearchView.swift`, `Sonido/ArtistView.swift`, `Sonido/AlbumView.swift`; replace
      `Sonido/MainView.swift` (below).
- [x] `scripts/test.sh` and `scripts/build.sh ios` pass.
- [x] Simulator screenshot at launch: Favorites unchanged, the system tab bar shows Favorites and
      Search (iOS draws the search tab inside the same glass capsule). Search, artist and album
      screens need taps: checked on device by the user.

#### `Shared/LibrarySession.swift`

```swift
import Foundation
import SonidoDesign
import SonidoKit

/// Everything that exists while signed in to a server. Built once per connection.
@MainActor
final class LibrarySession {
    let server: ServerConnection
    let client: PlexClient
    let favorites: FavoritesStore
    let search: SearchStore
    let engine: PlaybackEngine
    let artwork: ArtworkLoader
    let palettes: PaletteStore
    /// The room, following the playing track.
    let ambient: AmbientTint
    private let reporter: PlaybackReporter
    private let mediaControls: SystemMediaControls
    private let nowPlayingArtwork: NowPlayingArtworkBridge
    private let audioSession: AudioSessionController

    init(server: ServerConnection, client: PlexClient) {
        self.server = server
        self.client = client
        favorites = FavoritesStore(library: client)
        search = SearchStore(library: client, recents: RecentSearches())
        engine = PlaybackEngine(player: AVQueueAudioPlayer()) { client.streamURL(for: $0) }
        artwork = ArtworkLoader { client.artworkURL(path: $0, size: $1) }
        palettes = PaletteStore(artwork: artwork)
        ambient = AmbientTint(store: palettes)
        reporter = PlaybackReporter(sink: client)
        reporter.attach(to: engine)
        mediaControls = SystemMediaControls(engine: engine)
        nowPlayingArtwork = NowPlayingArtworkBridge(engine: engine, artwork: artwork, controls: mediaControls)
        audioSession = AudioSessionController(engine: engine)
    }

    func tearDown() {
        engine.pause()
    }
}
```

#### `Shared/SearchRoute.swift`

```swift
import SonidoKit

/// Screens pushed from Search.
enum SearchRoute: Hashable {
    case artist(Artist)
    case album(Album)
}

extension Int {
    /// "1 track", "12 tracks".
    var trackCount: String { self == 1 ? "1 track" : "\(self) tracks" }
}

extension Album {
    /// "Low Tenants · 2019".
    var byline: String {
        [artist, year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
```

#### `Sonido/MessageView.swift`

```swift
import SonidoDesign
import SwiftUI

/// Centred icon, title, message and optional actions for empty and error states.
struct MessageView<Actions: View>: View {
    let systemImage: String
    let title: String
    let message: String
    var iconColor: Color = SonidoColor.textSecondary
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: systemImage)
                .font(.sonido(.display))
                .foregroundStyle(iconColor)
            VStack(spacing: Spacing.xs) {
                Text(title).sonidoText(.title, .semibold)
                Text(message)
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            actions
        }
        .padding(Spacing.xl)
    }
}
```

#### `Sonido/TrackRow.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// A track in a list. The playing track gets round artwork, a waveform and a selected fill.
struct TrackRow: View {
    enum Accessory {
        /// Favorites: the duration (hearts are implied).
        case duration
        /// Search, artist: a heart to toggle in place.
        case heart
    }

    let track: Track
    /// Second line; the artist by default (an artist's own screen shows the album instead).
    var subtitle: String? = nil
    var accessory: Accessory = .duration
    let play: () -> Void

    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine

    private var isCurrent: Bool { engine.currentTrack?.id == track.id }

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Button(action: play) {
                HStack(spacing: Spacing.md) {
                    ArtworkView(path: track.artworkPath, size: .small, shape: isCurrent ? .round : .rounded(Radius.artRow))
                        .frame(width: Sizes.rowArt, height: Sizes.rowArt)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(track.title).sonidoText(.body, .semibold)
                        Text(subtitle ?? track.artist)
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    if isCurrent {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                            .accessibilityLabel("Now playing")
                    }
                    if accessory == .duration {
                        Text(track.duration.playbackTime)
                            .font(.sonido(.caption).monospacedDigit())
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(track.title), \(subtitle ?? track.artist)")
            if accessory == .heart {
                HeartButton(isFavorite: favorites.isFavorite(track)) {
                    Task { await favorites.toggleFavorite(track) }
                }
                .accessibilityLabel(favorites.isFavorite(track) ? "Remove from Favorites" : "Add to Favorites")
            }
        }
        .padding(.horizontal, Spacing.xs)
        .frame(minHeight: Sizes.row)
        .background {
            if isCurrent {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(SonidoColor.fillSelected)
            }
        }
        .animation(.spring(duration: 0.4), value: isCurrent)
        .contextMenu {
            let isFavorite = favorites.isFavorite(track)
            Button(
                isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: isFavorite ? "heart.slash" : "heart"
            ) {
                Task { await favorites.toggleFavorite(track) }
            }
        }
    }
}
```

#### `Sonido/TrackListSupport.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// Play (white) and Shuffle (12%) for a list of tracks.
struct PlayShuffleButtons: View {
    let tracks: [Track]
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Button {
                engine.play(tracks)
            } label: {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.sonidoPrimary)
            Button {
                engine.play(tracks, shuffled: true)
            } label: {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.sonidoSecondary)
        }
        .padding(.horizontal, Spacing.xs)
    }
}

/// Loading, error and empty states for an artist's or an album's tracks.
struct TrackListOverlay: View {
    let store: TrackListStore
    let emptyMessage: String

    var body: some View {
        if store.tracks.isEmpty {
            switch store.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                MessageView(systemImage: "exclamationmark.triangle", title: "Couldn't load tracks", message: error.message) {
                    Button("Try Again") { Task { await store.refresh() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                MessageView(systemImage: "music.note", title: "No tracks", message: emptyMessage) {}
            }
        }
    }
}
```

#### `Sonido/SearchView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// The Search tab: recent searches while the field is empty, then tracks, artists and albums.
/// Tapping a track plays only that track; results never become a queue.
struct SearchView: View {
    @Environment(SearchStore.self) private var search
    @Environment(PlaybackEngine.self) private var engine
    @State private var path: [SearchRoute] = []

    var body: some View {
        @Bindable var search = search
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("Search")
                        .sonidoText(.display)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, Spacing.xs)
                        .padding(.top, Spacing.screenTop)
                    if search.trimmedQuery.isEmpty {
                        recents
                    } else {
                        results
                    }
                }
                .padding(.horizontal, Spacing.md)
                .padding(.bottom, Spacing.xxl)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .foregroundStyle(SonidoColor.textPrimary)
            .background { AmbientBackground() }
            .overlay { stateOverlay }
            .safeAreaInset(edge: .top) { errorBanner }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: SearchRoute.self) { route in
                switch route {
                case .artist(let artist): ArtistView(artist: artist, tracks: search.trackList(for: artist))
                case .album(let album): AlbumView(album: album, tracks: search.trackList(for: album))
                }
            }
        }
        .searchable(text: $search.query, prompt: "Artists, songs, albums")
    }

    // MARK: Recents

    @ViewBuilder private var recents: some View {
        let items = search.recents.items
        if items.isEmpty {
            Text("Find any artist, song or album in your library.")
                .sonidoText(.body)
                .foregroundStyle(SonidoColor.textSecondary)
                .padding(.horizontal, Spacing.xs)
                .padding(.top, Spacing.md)
        } else {
            HStack {
                Text("Recent")
                    .sonidoText(.title, .semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Clear") { search.recents.clear() }
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .frame(minHeight: Sizes.tapTarget)
                    .accessibilityLabel("Clear recent searches")
            }
            .padding(.horizontal, Spacing.xs)
            .padding(.top, Spacing.xl)
            ForEach(items, id: \.self) { query in
                Button {
                    search.query = query
                } label: {
                    HStack(spacing: Spacing.sm) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(SonidoColor.textTertiary)
                        Text(query).lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.left")
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                    .sonidoText(.title)
                    .frame(minHeight: Sizes.capsule)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(SonidoColor.hairline).frame(height: 1)
                }
                .padding(.horizontal, Spacing.xs)
                .accessibilityLabel("Search for \(query)")
            }
        }
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        let results = search.results
        if !results.tracks.isEmpty {
            sectionHeader("Tracks")
            ForEach(results.tracks) { track in
                TrackRow(track: track, accessory: .heart) {
                    search.didSelectResult()
                    engine.play([track])
                }
            }
        }
        if !results.artists.isEmpty {
            sectionHeader("Artists")
            tileRow {
                ForEach(results.artists) { artist in
                    Button {
                        open(.artist(artist))
                    } label: {
                        ResultTile(title: artist.title, subtitle: nil, artworkPath: artist.artworkPath, size: Sizes.artistTile)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(artist.title), artist")
                }
            }
        }
        if !results.albums.isEmpty {
            sectionHeader("Albums")
            tileRow {
                ForEach(results.albums) { album in
                    Button {
                        open(.album(album))
                    } label: {
                        ResultTile(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath, size: Sizes.albumTile)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(album.title), album by \(album.artist)")
                }
            }
        }
    }

    private func open(_ route: SearchRoute) {
        search.didSelectResult()
        path.append(route)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .sonidoText(.title, .semibold)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, Spacing.xs)
            .padding(.top, Spacing.lg)
            .padding(.bottom, Spacing.xs)
    }

    /// A horizontal row that scrolls edge to edge, its first tile on the screen margin.
    private func tileRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Spacing.md) { content() }
        }
        .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
        .scrollIndicators(.hidden)
        .padding(.horizontal, -Spacing.md)
    }

    // MARK: States

    @ViewBuilder private var stateOverlay: some View {
        if !search.trimmedQuery.isEmpty, search.results.isEmpty {
            switch search.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                MessageView(systemImage: "exclamationmark.triangle", title: "Couldn't search", message: error.message) {
                    Button("Try Again") { search.retry() }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                MessageView(
                    systemImage: "magnifyingglass", title: "No results for “\(search.resultsQuery)”",
                    message: "Try another spelling, or fewer words."
                ) {}
            }
        }
    }

    @ViewBuilder private var errorBanner: some View {
        if case .failed(let error) = search.state, !search.results.isEmpty {
            Label(error.message, systemImage: "wifi.exclamationmark")
                .sonidoText(.caption)
                .foregroundStyle(SonidoColor.textPrimary)
                .padding(.horizontal, Spacing.sm)
                .padding(.vertical, Spacing.xs)
                .glassCapsule()
                .padding(.horizontal, Spacing.md)
        }
    }
}

/// An artist or album in a results row: rounded-square artwork, title, optional second line.
private struct ResultTile: View {
    let title: String
    let subtitle: String?
    let artworkPath: String?
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            ArtworkView(path: artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: size, height: size)
                .padding(.bottom, Spacing.xxs)
            Text(title)
                .sonidoText(.caption, .semibold)
                .lineLimit(1)
            if let subtitle {
                Text(subtitle)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(width: size, alignment: .leading)
        .contentShape(.rect)
    }
}
```

#### `Sonido/ArtistView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// An artist's tracks, most played first. Play and Shuffle queue the whole list.
struct ArtistView: View {
    let artist: Artist
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(AmbientTint.self) private var tint: AmbientTint?

    init(artist: Artist, tracks: TrackListStore) {
        self.artist = artist
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if !tracks.tracks.isEmpty {
                    PlayShuffleButtons(tracks: tracks.tracks)
                        .padding(.top, Spacing.lg)
                        .padding(.bottom, Spacing.md)
                    ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, subtitle: track.album, accessory: .heart) {
                            engine.play(tracks.tracks, at: index)
                        }
                    }
                }
            }
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { TrackListOverlay(store: tracks, emptyMessage: "No tracks by \(artist.title) in this library.") }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await tracks.refresh() }
        .task { if tracks.state == .idle { await tracks.refresh() } }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: Spacing.md) {
            ArtworkView(path: artist.artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.artistArt, height: Sizes.artistArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("Artist")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                Text(artist.title)
                    .sonidoText(.display)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                if tracks.state == .loaded {
                    Text("\(tracks.tracks.count.trackCount) · most played first")
                        .font(.sonido(.caption).monospacedDigit())
                        .foregroundStyle(SonidoColor.textSecondary)
                }
            }
        }
        .padding(.horizontal, Spacing.xs)
        .padding(.top, Spacing.md)
    }
}
```

#### `Sonido/AlbumView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// An album's tracks in album order. Play and Shuffle queue the whole album.
struct AlbumView: View {
    let album: Album
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(AmbientTint.self) private var tint: AmbientTint?

    init(album: Album, tracks: TrackListStore) {
        self.album = album
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if !tracks.tracks.isEmpty {
                    PlayShuffleButtons(tracks: tracks.tracks)
                        .padding(.top, Spacing.lg)
                        .padding(.bottom, Spacing.md)
                    ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                        AlbumTrackRow(number: index + 1, track: track) {
                            engine.play(tracks.tracks, at: index)
                        }
                    }
                }
            }
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { TrackListOverlay(store: tracks, emptyMessage: "This album has no tracks in your library.") }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await tracks.refresh() }
        .task { if tracks.state == .idle { await tracks.refresh() } }
    }

    private var header: some View {
        VStack(spacing: Spacing.xs) {
            ArtworkView(path: album.artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.albumArt, height: Sizes.albumArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)
                .padding(.bottom, Spacing.md)
            Text(album.title)
                .sonidoText(.display)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(detailLine)
                .font(.sonido(.body).monospacedDigit())
                .foregroundStyle(SonidoColor.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.md)
    }

    private var detailLine: String {
        tracks.state == .loaded ? "\(album.byline) · \(tracks.tracks.count.trackCount)" : album.byline
    }
}

/// A numbered album track: number (or waveform while playing), title, duration and a heart.
private struct AlbumTrackRow: View {
    let number: Int
    let track: Track
    let play: () -> Void

    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine

    private var isCurrent: Bool { engine.currentTrack?.id == track.id }

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Button(action: play) {
                HStack(spacing: Spacing.sm) {
                    Group {
                        if isCurrent {
                            Image(systemName: "waveform")
                                .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                        } else {
                            Text("\(number)")
                        }
                    }
                    .font(.sonido(.body).monospacedDigit())
                    .foregroundStyle(SonidoColor.textTertiary)
                    .frame(width: Spacing.lg)
                    Text(track.title)
                        .sonidoText(.body, .semibold)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(track.duration.playbackTime)
                        .font(.sonido(.caption).monospacedDigit())
                        .foregroundStyle(SonidoColor.textTertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(number). \(track.title)")
            HeartButton(isFavorite: favorites.isFavorite(track)) {
                Task { await favorites.toggleFavorite(track) }
            }
            .accessibilityLabel(favorites.isFavorite(track) ? "Remove from Favorites" : "Add to Favorites")
        }
        .padding(.horizontal, Spacing.xs)
        .frame(minHeight: Sizes.capsuleLarge)
        .background {
            if isCurrent {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(SonidoColor.fillSelected)
            }
        }
        .animation(.spring(duration: 0.4), value: isCurrent)
    }
}
```

#### `Sonido/MainView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

struct MainView: View {
    let session: LibrarySession
    @Environment(PlaybackEngine.self) private var engine
    @State private var showsNowPlaying = false
    @Namespace private var transition

    var body: some View {
        TabView {
            Tab("Favorites", systemImage: "heart.fill") {
                NavigationStack {
                    FavoritesView(serverName: session.server.name)
                }
            }
            Tab("Search", systemImage: "magnifyingglass", role: .search) {
                SearchView()
            }
        }
        .tint(SonidoColor.heart)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: engine.currentTrack != nil) {
            MiniPlayer { showsNowPlaying = true }
                .matchedTransitionSource(id: "nowPlaying", in: transition)
        }
        .sheet(isPresented: $showsNowPlaying) {
            NowPlayingView()
                .navigationTransition(.zoom(sourceID: "nowPlaying", in: transition))
        }
        .onChange(of: engine.currentTrack, initial: true) { _, track in
            session.ambient.follow(path: track?.artworkPath, item: track?.id)
        }
    }
}
```

**STOP & COMMIT**: `feat(ios): search tab with artist and album screens`

---

## Step 4: tvOS: top tabs, search, artist and album screens

- [x] Replace `SonidoTV/TVMainView.swift` and `SonidoTV/TVFocusTile.swift`; add
      `SonidoTV/TVSearchView.swift`, `SonidoTV/TVArtistView.swift`, `SonidoTV/TVAlbumView.swift`
      (below). `TVFavoritesView` keeps calling `TVFocusTile(track:isCurrent:action:)` unchanged.
- [x] `scripts/build.sh all` passes.
- [ ] (Not possible here: the tvOS simulator is signed out after the bundle id change, and focus needs the remote. Check on the Apple TV.) tvOS simulator screenshots: Favorites under the new top tab bar (check its top bar isn't
      covered), Search with results and a focused tile, an artist, an album with a focused row.

#### `SonidoTV/TVMainView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

struct TVMainView: View {
    let session: LibrarySession
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsNowPlaying = false

    var body: some View {
        TabView {
            Tab("Favorites", systemImage: "heart.fill") {
                NavigationStack {
                    TVFavoritesView(serverName: session.server.name, palettes: session.palettes) { showsNowPlaying = true }
                }
            }
            Tab("Search", systemImage: "magnifyingglass", role: .search) {
                TVSearchView(palettes: session.palettes) { showsNowPlaying = true }
            }
        }
        .fullScreenCover(isPresented: $showsNowPlaying) {
            TVNowPlayingView()
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back to the app while music plays: go straight to Now Playing.
            if phase == .active, engine.isPlaying { showsNowPlaying = true }
        }
        .onChange(of: engine.currentTrack, initial: true) { _, track in
            session.ambient.follow(path: track?.artworkPath, item: track?.id)
        }
    }
}
```

#### `SonidoTV/TVFocusTile.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// A browse tile (track, artist or album): artwork that lifts (×1.22), gets a white ring and a
/// tinted shadow when focused.
struct TVFocusTile: View {
    let title: String
    let subtitle: String?
    let artworkPath: String?
    let isCurrent: Bool
    let action: () -> Void

    init(title: String, subtitle: String? = nil, artworkPath: String?, isCurrent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.artworkPath = artworkPath
        self.isCurrent = isCurrent
        self.action = action
    }

    init(track: Track, isCurrent: Bool, action: @escaping () -> Void) {
        self.init(title: track.title, artworkPath: track.artworkPath, isCurrent: isCurrent, action: action)
    }

    var body: some View {
        Button(action: action) {
            TileLabel(title: title, subtitle: subtitle, artworkPath: artworkPath, isCurrent: isCurrent)
        }
        .buttonStyle(TVFocusTileStyle())
        .accessibilityLabel([title, subtitle].compactMap { $0 }.joined(separator: ", "))
    }
}

private struct TVFocusTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

private struct TileLabel: View {
    let title: String
    let subtitle: String?
    let artworkPath: String?
    let isCurrent: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        let palette = tint?.palette ?? .fallback
        VStack(alignment: .leading, spacing: Spacing.md) {
            ArtworkView(path: artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.tile, height: Sizes.tile)
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.artTile, style: .continuous)
                        .strokeBorder(SonidoColor.textPrimary.opacity(0.9), lineWidth: 4)
                        .opacity(isFocused ? 1 : 0)
                }
                .overlay(alignment: .bottomLeading) {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                            .sonidoText(.caption, .semibold)
                            .padding(Spacing.xs)
                            .background(Capsule().fill(palette.groundColor))
                            .padding(Spacing.sm)
                            .accessibilityLabel("Now playing")
                    }
                }
                .sonidoShadow(.art, tint: isFocused ? palette.shadowColor : .clear)
                .scaleEffect(isFocused ? Sizes.tileFocused / Sizes.tile : 1, anchor: .bottom)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title)
                    .sonidoText(.caption, .semibold)
                    .foregroundStyle(isFocused ? SonidoColor.textPrimary : SonidoColor.textTertiary)
                if let subtitle {
                    Text(subtitle)
                        .sonidoText(.caption)
                        .foregroundStyle(SonidoColor.textTertiary)
                }
            }
            .lineLimit(1)
            .frame(width: Sizes.tile, alignment: .leading)
        }
        .opacity(isFocused ? 1 : 0.75)
        .animation(Motion.focus, value: isFocused)
    }
}
```

#### `SonidoTV/TVSearchView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// The Search tab on Apple TV: the system search field and keyboard on top, then rows of
/// tracks, artists and albums. Selecting a track plays only that track.
struct TVSearchView: View {
    let openNowPlaying: () -> Void
    @Environment(SearchStore.self) private var search
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @State private var path: [SearchRoute] = []
    @State private var focusTint: AmbientTint
    @State private var followsFocus = false
    @FocusState private var focus: Focus?

    enum Focus: Hashable {
        case track(Track.ID)
        case artist(Artist.ID)
        case album(Album.ID)
    }

    init(palettes: PaletteStore, openNowPlaying: @escaping () -> Void) {
        self.openNowPlaying = openNowPlaying
        _focusTint = State(initialValue: AmbientTint(store: palettes))
    }

    var body: some View {
        @Bindable var search = search
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    if search.trimmedQuery.isEmpty {
                        recents
                    } else {
                        results
                    }
                }
                .padding(.bottom, Spacing.xxl)
            }
            .scrollClipDisabled()
            .foregroundStyle(SonidoColor.textPrimary)
            .background { background }
            .overlay { stateOverlay }
            .searchable(text: $search.query, prompt: "Artists, songs, albums")
            .onChange(of: focus) { _, newValue in
                guard let newValue else { return }
                followsFocus = true
                focusTint.follow(path: artworkPath(for: newValue))
            }
            .navigationDestination(for: SearchRoute.self) { route in
                switch route {
                case .artist(let artist):
                    TVArtistView(artist: artist, tracks: search.trackList(for: artist), openNowPlaying: openNowPlaying)
                case .album(let album):
                    TVAlbumView(album: album, tracks: search.trackList(for: album), openNowPlaying: openNowPlaying)
                }
            }
        }
    }

    /// The room follows the focused result (palette only; the shapes change per track);
    /// before any result was focused, the playing track.
    @ViewBuilder private var background: some View {
        if followsFocus {
            AmbientBackground(palette: focusTint.palette, animation: Motion.focusTint)
        } else {
            AmbientBackground()
        }
    }

    // MARK: Recents

    @ViewBuilder private var recents: some View {
        let items = search.recents.items
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text("Recent")
                    .sonidoText(.body, .semibold)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal) {
                    HStack(spacing: Spacing.md) {
                        ForEach(items, id: \.self) { query in
                            Button {
                                search.query = query
                            } label: {
                                Label(query, systemImage: "clock.arrow.circlepath")
                            }
                            .buttonStyle(.sonidoSecondary)
                            .accessibilityLabel("Search for \(query)")
                        }
                        Button("Clear") { search.recents.clear() }
                            .buttonStyle(.sonidoSecondary)
                            .accessibilityLabel("Clear recent searches")
                    }
                    .padding(.vertical, Spacing.md)
                }
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.xl)
        }
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        let results = search.results
        if !results.tracks.isEmpty {
            row("Tracks") {
                ForEach(results.tracks) { track in
                    TVFocusTile(
                        title: track.title, subtitle: track.artist, artworkPath: track.artworkPath,
                        isCurrent: engine.currentTrack?.id == track.id
                    ) {
                        search.didSelectResult()
                        engine.play([track])
                        openNowPlaying()
                    }
                    .focused($focus, equals: .track(track.id))
                    .contextMenu {
                        let isFavorite = favorites.isFavorite(track)
                        Button(
                            isFavorite ? "Remove from Favorites" : "Add to Favorites",
                            systemImage: isFavorite ? "heart.slash" : "heart"
                        ) {
                            Task { await favorites.toggleFavorite(track) }
                        }
                    }
                }
            }
        }
        if !results.artists.isEmpty {
            row("Artists") {
                ForEach(results.artists) { artist in
                    TVFocusTile(title: artist.title, artworkPath: artist.artworkPath) { open(.artist(artist)) }
                        .focused($focus, equals: .artist(artist.id))
                }
            }
        }
        if !results.albums.isEmpty {
            row("Albums") {
                ForEach(results.albums) { album in
                    TVFocusTile(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath) {
                        open(.album(album))
                    }
                    .focused($focus, equals: .album(album.id))
                }
            }
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .sonidoText(.body, .semibold)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Spacing.screen)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .bottom, spacing: Spacing.tileGap) { content() }
                    .padding(.top, Spacing.xl)  // room for the focus lift
                    .padding(.bottom, Spacing.md)
            }
            .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
        }
    }

    private func open(_ route: SearchRoute) {
        search.didSelectResult()
        path.append(route)
    }

    private func artworkPath(for focus: Focus) -> String? {
        let results = search.results
        switch focus {
        case .track(let id): return results.tracks.first { $0.id == id }?.artworkPath
        case .artist(let id): return results.artists.first { $0.id == id }?.artworkPath
        case .album(let id): return results.albums.first { $0.id == id }?.artworkPath
        }
    }

    // MARK: States

    @ViewBuilder private var stateOverlay: some View {
        if !search.trimmedQuery.isEmpty, search.results.isEmpty {
            switch search.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                VStack(spacing: Spacing.md) {
                    Text("Couldn't search").sonidoText(.title, .semibold)
                    Text(error.message)
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Button("Try Again") { search.retry() }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                VStack(spacing: Spacing.md) {
                    Text("No results for “\(search.resultsQuery)”").sonidoText(.title, .semibold)
                    Text("Try another spelling, or fewer words.")
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                }
            }
        }
    }
}
```

#### `SonidoTV/TVArtistView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// An artist on Apple TV: name, Play and Shuffle, artwork, then a row of their tracks.
struct TVArtistView: View {
    let artist: Artist
    let openNowPlaying: () -> Void
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @FocusState private var focus: TVDetailFocus?

    init(artist: Artist, tracks: TrackListStore, openNowPlaying: @escaping () -> Void) {
        self.artist = artist
        self.openNowPlaying = openNowPlaying
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: Spacing.xxl) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Artist")
                        .sonidoText(.caption)
                        .foregroundStyle(SonidoColor.textTertiary)
                    Text(artist.title)
                        .sonidoText(.displayHero)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    if tracks.state == .loaded {
                        Text("\(tracks.tracks.count.trackCount) · most played first")
                            .font(.sonido(.body).monospacedDigit())
                            .foregroundStyle(SonidoColor.textSecondary)
                    }
                    TVPlayShuffleButtons(tracks: tracks.tracks, focus: $focus, openNowPlaying: openNowPlaying)
                        .padding(.top, Spacing.lg)
                }
                Spacer(minLength: 0)
                ArtworkView(path: artist.artworkPath, size: .large, shape: .rounded(Radius.artTile))
                    .frame(width: Sizes.artistArt, height: Sizes.artistArt)
                    .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)
            }
            .padding(.horizontal, Spacing.screen)

            if !tracks.tracks.isEmpty {
                Text("Tracks")
                    .sonidoText(.body, .semibold)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Spacing.screen)
                    .padding(.top, Spacing.xl)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .bottom, spacing: Spacing.tileGap) {
                        ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                            TVFocusTile(track: track, isCurrent: engine.currentTrack?.id == track.id) {
                                engine.play(tracks.tracks, at: index)
                                openNowPlaying()
                            }
                            .focused($focus, equals: .track(track.id))
                            .contextMenu {
                                let isFavorite = favorites.isFavorite(track)
                                Button(
                                    isFavorite ? "Remove from Favorites" : "Add to Favorites",
                                    systemImage: isFavorite ? "heart.slash" : "heart"
                                ) {
                                    Task { await favorites.toggleFavorite(track) }
                                }
                            }
                        }
                    }
                    .padding(.top, Spacing.xl)  // room for the focus lift
                    .padding(.bottom, Spacing.xxl)
                }
                .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
            }
        }
        .padding(.top, Spacing.screenTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { TVTrackListOverlay(store: tracks) }
        .defaultFocus($focus, .play)
        .onChange(of: tracks.tracks.isEmpty) { _, isEmpty in
            // Play is disabled while loading, so focus lands elsewhere first.
            if !isEmpty { focus = .play }
        }
        .task { if tracks.state == .idle { await tracks.refresh() } }
    }
}

/// Focus targets on the artist and album screens.
enum TVDetailFocus: Hashable {
    case play
    case shuffle
    case track(Track.ID)
}

/// Play (white) and Shuffle for a list of tracks; both open Now Playing.
struct TVPlayShuffleButtons: View {
    let tracks: [Track]
    var focus: FocusState<TVDetailFocus?>.Binding
    let openNowPlaying: () -> Void
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack(spacing: Spacing.md) {
            Button {
                engine.play(tracks)
                openNowPlaying()
            } label: {
                Label("Play", systemImage: "play.fill")
            }
            .buttonStyle(.sonidoPrimary)
            .focused(focus, equals: .play)
            Button {
                engine.play(tracks, shuffled: true)
                openNowPlaying()
            } label: {
                Label("Shuffle", systemImage: "shuffle")
            }
            .buttonStyle(.sonidoSecondary)
            .focused(focus, equals: .shuffle)
        }
        .disabled(tracks.isEmpty)
    }
}

/// Loading, error and empty states for an artist's or an album's tracks.
struct TVTrackListOverlay: View {
    let store: TrackListStore

    var body: some View {
        if store.tracks.isEmpty {
            switch store.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                VStack(spacing: Spacing.md) {
                    Text("Couldn't load tracks").sonidoText(.title, .semibold)
                    Text(error.message)
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Button("Try Again") { Task { await store.refresh() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                Text("No tracks in this library.")
                    .sonidoText(.title, .semibold)
            }
        }
    }
}
```

#### `SonidoTV/TVAlbumView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// An album on Apple TV: artwork on the left; title, Play and Shuffle and the track list on the right.
struct TVAlbumView: View {
    let album: Album
    let openNowPlaying: () -> Void
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @FocusState private var focus: TVDetailFocus?

    init(album: Album, tracks: TrackListStore, openNowPlaying: @escaping () -> Void) {
        self.album = album
        self.openNowPlaying = openNowPlaying
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.xxxl) {
            ArtworkView(path: album.artworkPath, size: .large, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.albumArt, height: Sizes.albumArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Album")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                Text(album.title)
                    .sonidoText(.displayHero)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(detailLine)
                    .font(.sonido(.body).monospacedDigit())
                    .foregroundStyle(SonidoColor.textSecondary)
                TVPlayShuffleButtons(tracks: tracks.tracks, focus: $focus, openNowPlaying: openNowPlaying)
                    .padding(.vertical, Spacing.lg)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Spacing.xxs) {
                        ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                            Button {
                                engine.play(tracks.tracks, at: index)
                                openNowPlaying()
                            } label: {
                                TVAlbumRowLabel(
                                    number: index + 1, track: track, isCurrent: engine.currentTrack?.id == track.id,
                                    isFavorite: favorites.isFavorite(track))
                            }
                            .buttonStyle(TVListRowStyle())
                            .focused($focus, equals: .track(track.id))
                            .accessibilityLabel("\(index + 1). \(track.title)")
                            .contextMenu {
                                let isFavorite = favorites.isFavorite(track)
                                Button(
                                    isFavorite ? "Remove from Favorites" : "Add to Favorites",
                                    systemImage: isFavorite ? "heart.slash" : "heart"
                                ) {
                                    Task { await favorites.toggleFavorite(track) }
                                }
                            }
                        }
                    }
                    .padding(.vertical, Spacing.xs)
                }
                .scrollClipDisabled()
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.screenTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { TVTrackListOverlay(store: tracks) }
        .defaultFocus($focus, .play)
        .onChange(of: tracks.tracks.isEmpty) { _, isEmpty in
            if !isEmpty { focus = .play }
        }
        .task { if tracks.state == .idle { await tracks.refresh() } }
    }

    private var detailLine: String {
        tracks.state == .loaded ? "\(album.byline) · \(tracks.tracks.count.trackCount)" : album.byline
    }
}

private struct TVAlbumRowLabel: View {
    let number: Int
    let track: Track
    let isCurrent: Bool
    let isFavorite: Bool
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack(spacing: Spacing.md) {
            Group {
                if isCurrent {
                    Image(systemName: "waveform")
                        .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                } else {
                    Text("\(number)")
                }
            }
            .font(.sonido(.body).monospacedDigit())
            .opacity(0.7)
            .frame(width: Spacing.xl, alignment: .leading)
            Text(track.title)
                .sonidoText(.body, .semibold)
                .lineLimit(1)
            Spacer(minLength: Spacing.md)
            if isFavorite {
                Image(systemName: "heart.fill")
                    .foregroundStyle(SonidoColor.heart)
                    .accessibilityLabel("Favorite")
            }
            Text(track.duration.playbackTime)
                .font(.sonido(.caption).monospacedDigit())
                .opacity(0.7)
        }
    }
}

/// A list row that turns into a white capsule with dark text when focused.
private struct TVListRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration)
    }

    private struct RowBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused
        @Environment(AmbientTint.self) private var tint: AmbientTint?

        var body: some View {
            let palette = tint?.palette ?? .fallback
            configuration.label
                .foregroundStyle(isFocused ? palette.groundColor : SonidoColor.textPrimary)
                .padding(.horizontal, Spacing.lg)
                .frame(minHeight: Sizes.capsuleLarge)
                .background {
                    Capsule().fill(isFocused ? SonidoColor.textPrimary : .clear)
                }
                .sonidoShadow(.float, tint: isFocused ? palette.shadowColor : .clear)
                .scaleEffect(configuration.isPressed ? 0.98 : (isFocused ? 1.03 : 1))
                .animation(Motion.press, value: configuration.isPressed)
                .animation(Motion.focus, value: isFocused)
        }
    }
}
```

**STOP & COMMIT**: `feat(tvos): search tab with artist and album screens`

---

## Step 5: Polish and docs

- [x] `docs/design.md` › Principles 7: replace "Search shows recents, moods and \"haven't played in
      a while\"." with "Search shows your recent searches (saved when you pick a result)."
- [x] `docs/design.md` › Sizes table: add rows "Search tiles (iOS) | artist 104, album 140 |
      tvOS uses `tile`" and "Artist / album header art | 128 / 192 | 240 / 320".
- [x] `docs/design.md` › Components: add `TrackRow` accessories (duration, heart), `TVFocusTile`
      (tracks, artists, albums) and the screen names `SearchView`, `ArtistView`, `AlbumView`
      (+ `TV…`).
- [x] `LiveServerTests.swift` › `LiveServerTests`: add
      ```swift
      @Test func searchesTheRealLibrary() async throws {
          let discovery = ServerDiscovery(http: http)
          let connection = try await discovery.connect(to: discovery.ownedServer(accountToken: token))
          let client = PlexClient(baseURL: connection.baseURL, token: connection.accessToken, clientInfo: http.clientInfo)
          let section = try #require(MusicSection.primary(in: try await client.musicSections()))
          let favorite = try #require(try await client.favorites(in: section).first)
          let word = try #require(favorite.title.split(separator: " ").map(String.init).max { $0.count < $1.count })
          let results = try await client.search(word, in: section)
          print("search \"\(word)\": \(results.tracks.count) tracks, \(results.artists.count) artists, \(results.albums.count) albums")
          // Plex doesn't promise the favorite itself (its word matching can return only the album),
          // but a word from a real title must find something, and every track must be playable.
          #expect(!results.isEmpty)
          #expect(results.tracks.allSatisfy { $0.streamPath != nil })
      }
      ```
- [x] Found by the live test: Plex search returns **HTTP 500** for an unbalanced `(`, `)` or `"`
      ("(Bangkok", "su\"ave", "a (b"; balanced "(Bangkok)" and other symbols are fine). Add
      `PlexClient.searchTerms(_:)` (those characters → spaces, empty → no request) with two tests
      in `SearchClientTests`, and note it in `docs/plex-api/README.md` › Findings.
- [x] `scripts/test.sh`, `scripts/test-live.sh` and `scripts/build.sh all` pass with no warnings.
- [x] `grep -rnE 'Color\(red:|\.font\(\.system\(|Color\.black|\.padding\([0-9]' Sonido SonidoTV Shared`
      finds nothing new.

**STOP & COMMIT**: `docs(search): design and API notes, live search test`
