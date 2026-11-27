# Implementation: library

Generated from `plans/library/plan.md` and the Library mockups on the design canvas
(https://claude.ai/artifact/4StKmWoshzp9Qf2AWFfREU, "Library" section). Every `#### \`path\``
heading is followed by the **complete** file content as committed; smaller edits are described
inline. Each step ended with a **STOP & COMMIT** (all done, one commit per step).

Notes found while implementing (they refine the plan):
- **❤️ Tracks is recognised by its rule, not its title.** The playlist list has no rule; the
  detail (`GET /playlists/{id}`) does, in `content`, a URI percent-encoded **twice** (`?` → `%3F`,
  `>>` → `%253E%253E`). It's ❤️ Tracks when the only filter is `track.userRating>>=4` (Fresh ❤️
  adds a date filter). One detail request per smart playlist, cached in `PlexClient`.
- Plex paging needs both `X-Plex-Container-Start` and `-Size`; the generic `listing` helper
  replaces the old track-only paging loop (favorites, artist and album tracks unchanged).
- The artist/album/playlist track-list factories moved from `SearchStore` to `LibraryStore`, so
  Search and Library open the same screens through one `Route` (was `SearchRoute`) and one
  destination view per platform.
- iOS see-all lists are a plain `List` restyled (no backgrounds, separators or stock insets)
  because `.sectionIndexLabel` / `.listSectionIndexVisibility` only exist on `List`. The index is
  tinted white: it picked up the pink accent at first. Rows that are `NavigationLink`s keep the
  system disclosure chevron.
- A preview-only `PreviewLibrary` (DEBUG) backs `#Preview`s of the Library home and the A–Z list,
  used to check the layout without a server.
- tvOS: albums and playlists share `TVTrackListScreen`; navigation and Now Playing reach pushed
  screens through `openRoute` / `openNowPlaying` environment actions (structs, since plain
  closures in the environment invalidate views on every update).

---

## Step 1: Kit: playlists, library listings, playlists in search

- [x] Fixtures via `scripts/plex.sh` (auto-redacted): `playlists`, `playlist-favorites-detail`
      (`/playlists/3158`), `playlist-fresh-detail` (`/playlists/3162`), `library-artists`,
      `library-albums`, `library-tracks` (Start 0, Size 20), `hubs-search-playlist` (`jazz`).
- [x] Files below; `docs/plex-api/README.md` endpoints and findings (paging, recentlyAdded
      returns albums, ❤️ Tracks rule, playlist hub has no section).
- [x] `scripts/test.sh` and `scripts/build.sh all` pass.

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

/// A Plex audio playlist.
public struct Playlist: Identifiable, Hashable, Sendable {
    /// Plex `ratingKey`.
    public let id: String
    public let title: String
    /// A Plex smart playlist (a saved filter, e.g. "Recently Played").
    public let isSmart: Bool
    public let trackCount: Int
    public let duration: TimeInterval
    /// The playlist's own image, else Plex's mosaic of its tracks.
    public let artworkPath: String?

    public init(id: String, title: String, isSmart: Bool, trackCount: Int, duration: TimeInterval, artworkPath: String?) {
        self.id = id
        self.title = title
        self.isSmart = isSmart
        self.trackCount = trackCount
        self.duration = duration
        self.artworkPath = artworkPath
    }
}

/// One search, music only. Each list keeps Plex's relevance order.
public struct SearchResults: Hashable, Sendable {
    public var tracks: [Track]
    public var playlists: [Playlist]
    public var artists: [Artist]
    public var albums: [Album]

    public init(tracks: [Track] = [], playlists: [Playlist] = [], artists: [Artist] = [], albums: [Album] = []) {
        self.tracks = tracks
        self.playlists = playlists
        self.artists = artists
        self.albums = albums
    }

    public static let empty = SearchResults()

    public var isEmpty: Bool { tracks.isEmpty && playlists.isEmpty && artists.isEmpty && albums.isEmpty }
}

/// Some or all of a library listing, with the library's total.
public struct CatalogPage<Item: Sendable>: Sendable {
    public let items: [Item]
    public let total: Int

    public init(items: [Item], total: Int) {
        self.items = items
        self.total = total
    }
}

/// How a list of tracks is ordered.
public enum TrackSort: String, CaseIterable, Sendable {
    case recentlyAdded, title, mostPlayed
}

public enum ArtistSort: String, CaseIterable, Sendable {
    case title, mostPlayed
}

public enum AlbumSort: String, CaseIterable, Sendable {
    case title, recentlyAdded
}

extension TrackSort {
    var plexValue: String {
        switch self {
        case .recentlyAdded: "addedAt:desc"
        case .title: "titleSort"
        case .mostPlayed: "viewCount:desc"
        }
    }
}

extension ArtistSort {
    var plexValue: String {
        switch self {
        case .title: "titleSort"
        case .mostPlayed: "viewCount:desc"
        }
    }
}

extension AlbumSort {
    var plexValue: String {
        switch self {
        case .title: "titleSort"
        case .recentlyAdded: "addedAt:desc"
        }
    }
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

extension Playlist {
    init(_ dto: PlexPlaylistDTO) {
        self.init(
            id: dto.ratingKey, title: dto.title, isSmart: dto.smart ?? false, trackCount: dto.leafCount ?? 0,
            duration: TimeInterval(dto.duration ?? 0) / 1000, artworkPath: dto.thumb ?? dto.composite)
    }

    /// Whether a smart playlist's rule (its `content` URI) is exactly Plex's ❤️ Tracks: the heart
    /// rule and nothing else. "Fresh ❤️" adds a date filter, so it isn't. Checked by rule rather
    /// than by title, which Plex may translate.
    static func isFavoritesRule(_ content: String?) -> Bool {
        // Plex encodes the whole path once more (`?` → %3F, `&` → %26, `>>` → %253E%253E).
        guard let content = content.map({ $0.removingPercentEncoding ?? $0 }), let mark = content.firstIndex(of: "?")
        else { return false }
        let structural: Set<String> = ["type", "group", "having", "sort"]
        let filters = content[content.index(after: mark)...].split(separator: "&").compactMap { pair -> (String, String)? in
            let decoded = String(pair).removingPercentEncoding ?? String(pair)
            guard let equals = decoded.firstIndex(of: "=") else { return nil }
            return (String(decoded[..<equals]), String(decoded[decoded.index(after: equals)...]))
        }
        .filter { !structural.contains($0.0) }
        return filters.count == 1 && filters[0].0 == "track.userRating>>"
            && filters[0].1 == String(Int(favoriteRatingThreshold))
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

/// A playlist (`/playlists`, its detail, the search hub).
struct PlexPlaylistDTO: Decodable {
    let ratingKey: String
    let title: String
    let smart: Bool?
    let playlistType: String?
    let leafCount: Int?
    let duration: Int?
    let thumb: String?
    let composite: String?
    /// Smart playlists' rule, only on the detail request.
    let content: String?

    var isAudioWithTracks: Bool { (playlistType ?? "audio") == "audio" && (leafCount ?? 0) > 0 }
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
    let playlists: [PlexPlaylistDTO]

    enum CodingKeys: String, CodingKey {
        case type
        case metadata = "Metadata"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        tracks = type == "track" ? try c.decodeIfPresent([PlexTrackDTO].self, forKey: .metadata) ?? [] : []
        directories =
            ["artist", "album"].contains(type)
            ? try c.decodeIfPresent([PlexDirectoryItemDTO].self, forKey: .metadata) ?? [] : []
        playlists = type == "playlist" ? try c.decodeIfPresent([PlexPlaylistDTO].self, forKey: .metadata) ?? [] : []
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
    /// Smart playlist id → whether it's Plex's ❤️ Tracks (needs a detail request, so cached).
    private var favoritesPlaylists: [String: Bool] = [:]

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
        try await listing(
            PlexTrackDTO.self, path: "/library/sections/\(section.id)/all",
            query: [
                URLQueryItem(name: "type", value: "10"),
                URLQueryItem(name: "userRating>>", value: String(Int(favoriteRatingThreshold))),
                URLQueryItem(name: "sort", value: "lastRatedAt:desc"),
            ]
        ).items.map(Track.init)
    }

    /// Searches artists, albums and tracks in `section`. Plex matches words in titles,
    /// ignoring accents and case, and tolerates small typos. Its search spans every library
    /// (movies, shows…), so everything outside the music hubs and `section` is dropped here.
    public func search(_ query: String, in section: MusicSection, limit: Int = 20) async throws(PlexError)
        -> SearchResults
    {
        let terms = Self.searchTerms(query)
        guard !terms.isEmpty else { return .empty }
        let url = try baseURL.plexURL(
            path: "/hubs/search",
            query: [
                URLQueryItem(name: "query", value: terms),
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
            case "playlist":
                // Playlists aren't in a library section: keep audio ones.
                results.playlists += try await keptPlaylists(hub.playlists)
            default:
                continue
            }
        }
        return results
    }

    /// Plex hands the query to a full-text search: an unbalanced `(`, `)` or `"` makes it fail
    /// with HTTP 500 (checked live: "(Bangkok", "su\"ave"). It only matches words anyway, so
    /// those characters become spaces.
    static func searchTerms(_ query: String) -> String {
        String(query.map { "()\"".contains($0) ? " " : $0 })
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
    }

    /// Audio playlists, regular ones first, without Plex's ❤️ Tracks (the Favorites tab is that)
    /// and without empty ones.
    public func playlists() async throws(PlexError) -> [Playlist] {
        let url = try baseURL.plexURL(path: "/playlists", query: [URLQueryItem(name: "playlistType", value: "audio")])
        let dtos = try await http.decode(PlexResponse<PlexPlaylistDTO>.self, from: http.request(.get, url, token: token))
            .container.items
        let kept = try await keptPlaylists(dtos)
        return kept.filter { !$0.isSmart } + kept.filter(\.isSmart)
    }

    /// The tracks of `playlist`, in playlist order.
    public func tracks(ofPlaylist playlist: Playlist) async throws(PlexError) -> [Track] {
        try await listing(PlexTrackDTO.self, path: "/playlists/\(playlist.id)/items", query: []).items.map(Track.init)
    }

    /// Tracks in `section`; `limit` fetches just the first items (shelves), nil fetches all.
    public func tracks(in section: MusicSection, sort: TrackSort, limit: Int? = nil) async throws(PlexError)
        -> CatalogPage<Track>
    {
        let page = try await listing(
            PlexTrackDTO.self, path: "/library/sections/\(section.id)/all",
            query: [URLQueryItem(name: "type", value: "10"), URLQueryItem(name: "sort", value: sort.plexValue)],
            limit: limit)
        return CatalogPage(items: page.items.map(Track.init), total: page.total)
    }

    public func artists(in section: MusicSection, sort: ArtistSort, limit: Int? = nil) async throws(PlexError)
        -> CatalogPage<Artist>
    {
        let page = try await listing(
            PlexDirectoryItemDTO.self, path: "/library/sections/\(section.id)/all",
            query: [URLQueryItem(name: "type", value: "8"), URLQueryItem(name: "sort", value: sort.plexValue)],
            limit: limit)
        return CatalogPage(items: page.items.map(Artist.init), total: page.total)
    }

    public func albums(in section: MusicSection, sort: AlbumSort, limit: Int? = nil) async throws(PlexError)
        -> CatalogPage<Album>
    {
        let page = try await listing(
            PlexDirectoryItemDTO.self, path: "/library/sections/\(section.id)/all",
            query: [URLQueryItem(name: "type", value: "9"), URLQueryItem(name: "sort", value: sort.plexValue)],
            limit: limit)
        return CatalogPage(items: page.items.map(Album.init), total: page.total)
    }

    /// Every track by `artist` in `section`, most played first (the library is track-centric,
    /// so plays matter more than album order).
    public func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track] {
        try await listing(
            PlexTrackDTO.self, path: "/library/sections/\(section.id)/all",
            query: [
                URLQueryItem(name: "type", value: "10"),
                URLQueryItem(name: "artist.id", value: artist.id),
                URLQueryItem(name: "sort", value: "viewCount:desc"),
            ]
        ).items.map(Track.init)
    }

    /// The tracks of `album`, in album order.
    public func tracks(ofAlbum album: Album) async throws(PlexError) -> [Track] {
        try await listing(PlexTrackDTO.self, path: "/library/metadata/\(album.id)/children", query: []).items.map(Track.init)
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

    /// Audio playlists with tracks, minus ❤️ Tracks.
    private func keptPlaylists(_ dtos: [PlexPlaylistDTO]) async throws(PlexError) -> [Playlist] {
        var kept: [Playlist] = []
        for dto in dtos where dto.isAudioWithTracks {
            if dto.smart == true, try await isFavoritesPlaylist(dto.ratingKey) { continue }
            kept.append(Playlist(dto))
        }
        return kept
    }

    private func isFavoritesPlaylist(_ id: String) async throws(PlexError) -> Bool {
        if let known = favoritesPlaylists[id] { return known }
        let url = try baseURL.plexURL(path: "/playlists/\(id)")
        let detail = try await http.decode(PlexResponse<PlexPlaylistDTO>.self, from: http.request(.get, url, token: token))
        let isFavorites = Playlist.isFavoritesRule(detail.container.items.first?.content)
        favoritesPlaylists[id] = isFavorites
        return isFavorites
    }

    /// Fetches a listing page by page: all of it, or the first `limit` items. Plex needs both
    /// `X-Plex-Container-Start` and `-Size` to page (Size alone is ignored).
    private func listing<DTO: Decodable>(
        _ type: DTO.Type, path: String, query: [URLQueryItem], limit: Int? = nil
    ) async throws(PlexError) -> (items: [DTO], total: Int) {
        var items: [DTO] = []
        while true {
            let size = min(Self.pageSize, (limit ?? .max) - items.count)
            let url = try baseURL.plexURL(
                path: path,
                query: query + [
                    URLQueryItem(name: "X-Plex-Container-Start", value: String(items.count)),
                    URLQueryItem(name: "X-Plex-Container-Size", value: String(size)),
                ])
            let page = try await http.decode(PlexResponse<DTO>.self, from: http.request(.get, url, token: token)).container
            items += page.items
            let total = page.totalSize ?? items.count
            if page.items.isEmpty || items.count >= total || items.count >= (limit ?? .max) {
                return (items, total)
            }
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
    func playlists() async throws(PlexError) -> [Playlist]
    func tracks(ofPlaylist playlist: Playlist) async throws(PlexError) -> [Track]
    func tracks(in section: MusicSection, sort: TrackSort, limit: Int?) async throws(PlexError) -> CatalogPage<Track>
    func artists(in section: MusicSection, sort: ArtistSort, limit: Int?) async throws(PlexError) -> CatalogPage<Artist>
    func albums(in section: MusicSection, sort: AlbumSort, limit: Int?) async throws(PlexError) -> CatalogPage<Album>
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
    private(set) var playlistCalls: [String] = []

    var playlistsResult: Result<[Playlist], PlexError> = .success([])
    var tracksPage: Result<CatalogPage<Track>, PlexError> = .success(CatalogPage(items: [], total: 0))
    var artistsPage: Result<CatalogPage<Artist>, PlexError> = .success(CatalogPage(items: [], total: 0))
    var albumsPage: Result<CatalogPage<Album>, PlexError> = .success(CatalogPage(items: [], total: 0))
    /// Every listing request, e.g. "tracks recentlyAdded 20", "artists title all".
    private(set) var listingCalls: [String] = []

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

    func playlists() async throws(PlexError) -> [Playlist] { try playlistsResult.get() }

    func tracks(ofPlaylist playlist: Playlist) async throws(PlexError) -> [Track] {
        playlistCalls.append(playlist.id)
        return try trackListResult.get()
    }

    func tracks(in section: MusicSection, sort: TrackSort, limit: Int?) async throws(PlexError) -> CatalogPage<Track> {
        listingCalls.append("tracks \(sort) \(limit.map(String.init) ?? "all")")
        return try tracksPage.get()
    }

    func artists(in section: MusicSection, sort: ArtistSort, limit: Int?) async throws(PlexError) -> CatalogPage<Artist> {
        listingCalls.append("artists \(sort) \(limit.map(String.init) ?? "all")")
        return try artistsPage.get()
    }

    func albums(in section: MusicSection, sort: AlbumSort, limit: Int?) async throws(PlexError) -> CatalogPage<Album> {
        listingCalls.append("albums \(sort) \(limit.map(String.init) ?? "all")")
        return try albumsPage.get()
    }

    func set(playlists: Result<[Playlist], PlexError>) { playlistsResult = playlists }
    func set(tracksPage: Result<CatalogPage<Track>, PlexError>) { self.tracksPage = tracksPage }
    func set(artistsPage: Result<CatalogPage<Artist>, PlexError>) { self.artistsPage = artistsPage }
    func set(albumsPage: Result<CatalogPage<Album>, PlexError>) { self.albumsPage = albumsPage }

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

#### `Packages/SonidoKit/Tests/SonidoKitTests/LibraryClientTests.swift`

```swift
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
```

**STOP & COMMIT** ✅ `2c4b459 feat(kit): playlists, library listings, playlists in search`

---

## Step 2: Kit: LibraryStore and CatalogListStore

- [x] Files below. Remove `trackList(for:)` (artist, album) from `SearchStore` and its test.
- [x] `Shared/LibrarySession.swift`: `let library: LibraryStore` = `LibraryStore(library: client)`;
      both root views add `.environment(session.library)`; both search views take track lists from
      `LibraryStore` (and the iOS search preview injects one).
- [x] `scripts/test.sh` and `scripts/build.sh all` pass.

#### `Packages/SonidoKit/Sources/SonidoKit/Library/LibraryStore.swift`

```swift
import Foundation
import Observation

/// One row of the Library home.
public struct Shelf<Item: Sendable>: Sendable {
    public var items: [Item] = []
    public var state: LoadState = .idle

    public init() {}
}

/// The Library home (shelves) and the factories for every list you can open from it or from
/// Search: an artist's, album's or playlist's tracks and the see-all lists.
@Observable
@MainActor
public final class LibraryStore {
    public private(set) var recentTracks = Shelf<Track>()
    public private(set) var playlists = Shelf<Playlist>()
    public private(set) var topArtists = Shelf<Artist>()
    public private(set) var recentAlbums = Shelf<Album>()
    /// Every track in the library ("All tracks (981)"), known once the shelves load.
    public private(set) var trackCount: Int?

    @ObservationIgnored private let library: any LibraryService
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var section: MusicSection?

    /// Items per shelf.
    public static let shelfSize = 20

    public init(library: any LibraryService, defaults: UserDefaults = .standard) {
        self.library = library
        self.defaults = defaults
    }

    /// Nothing has been asked for yet.
    public var isIdle: Bool { recentTracks.state == .idle }

    /// Every shelf failed and none has anything to show.
    public var failure: PlexError? {
        let states = [recentTracks.state, playlists.state, topArtists.state, recentAlbums.state]
        let errors = states.compactMap { state -> PlexError? in
            if case .failed(let error) = state { return error }
            return nil
        }
        let empty = recentTracks.items.isEmpty && playlists.items.isEmpty && topArtists.items.isEmpty
            && recentAlbums.items.isEmpty
        return errors.count == states.count && empty ? errors.first : nil
    }

    /// Loads every shelf at once. Each row succeeds or fails on its own, and rows already on
    /// screen stay there while refreshing.
    public func refresh() async {
        markLoading()
        let section: MusicSection
        do {
            section = try await resolveSection()
        } catch {
            fail(with: error)
            return
        }
        let library = library
        let size = Self.shelfSize
        async let tracks = Self.result { () async throws(PlexError) in
            try await library.tracks(in: section, sort: .recentlyAdded, limit: size)
        }
        async let playlists = Self.result { () async throws(PlexError) in try await library.playlists() }
        async let artists = Self.result { () async throws(PlexError) in
            try await library.artists(in: section, sort: .mostPlayed, limit: size)
        }
        async let albums = Self.result { () async throws(PlexError) in
            try await library.albums(in: section, sort: .recentlyAdded, limit: size)
        }

        let tracksResult = await tracks
        if case .success(let page) = tracksResult { trackCount = page.total }
        apply(tracksResult.map(\.items), to: &recentTracks)
        apply(await playlists, to: &self.playlists)
        apply((await artists).map(\.items), to: &topArtists)
        apply((await albums).map(\.items), to: &recentAlbums)
    }

    // MARK: Lists

    /// An artist's tracks, most played first.
    public func trackList(for artist: Artist) -> TrackListStore {
        TrackListStore { [library] () async throws(PlexError) -> [Track] in
            try await library.tracks(ofArtist: artist, in: self.resolveSection())
        }
    }

    /// An album's tracks, in album order.
    public func trackList(for album: Album) -> TrackListStore {
        TrackListStore { [library] () async throws(PlexError) -> [Track] in
            try await library.tracks(ofAlbum: album)
        }
    }

    /// A playlist's tracks, in playlist order.
    public func trackList(for playlist: Playlist) -> TrackListStore {
        TrackListStore { [library] () async throws(PlexError) -> [Track] in
            try await library.tracks(ofPlaylist: playlist)
        }
    }

    /// Every artist. A–Z by default.
    public func allArtists() -> CatalogListStore<Artist, ArtistSort> {
        CatalogListStore(
            defaultSort: .title, alphabetical: [.title], title: \.title, defaults: defaults,
            key: "librarySort.artists"
        ) { [library] (sort: ArtistSort) async throws(PlexError) -> [Artist] in
            try await library.artists(in: self.resolveSection(), sort: sort, limit: nil).items
        }
    }

    /// Every album. Recently added by default.
    public func allAlbums() -> CatalogListStore<Album, AlbumSort> {
        CatalogListStore(
            defaultSort: .recentlyAdded, alphabetical: [.title], title: \.title, defaults: defaults,
            key: "librarySort.albums"
        ) { [library] (sort: AlbumSort) async throws(PlexError) -> [Album] in
            try await library.albums(in: self.resolveSection(), sort: sort, limit: nil).items
        }
    }

    /// Every track. Recently added by default.
    public func allTracks() -> CatalogListStore<Track, TrackSort> {
        CatalogListStore(
            defaultSort: .recentlyAdded, alphabetical: [.title], title: \.title, defaults: defaults,
            key: "librarySort.tracks"
        ) { [library] (sort: TrackSort) async throws(PlexError) -> [Track] in
            try await library.tracks(in: self.resolveSection(), sort: sort, limit: nil).items
        }
    }

    // MARK: Private

    private func markLoading() {
        if recentTracks.items.isEmpty { recentTracks.state = .loading }
        if playlists.items.isEmpty { playlists.state = .loading }
        if topArtists.items.isEmpty { topArtists.state = .loading }
        if recentAlbums.items.isEmpty { recentAlbums.state = .loading }
    }

    private func fail(with error: PlexError) {
        recentTracks.state = .failed(error)
        playlists.state = .failed(error)
        topArtists.state = .failed(error)
        recentAlbums.state = .failed(error)
    }

    private func apply<Item>(_ result: Result<[Item], PlexError>, to shelf: inout Shelf<Item>) {
        switch result {
        case .success(let items):
            shelf.items = items
            shelf.state = .loaded
        case .failure(let error):
            shelf.state = .failed(error)
        }
    }

    private nonisolated static func result<T: Sendable>(
        _ operation: @Sendable () async throws(PlexError) -> T
    ) async -> Result<T, PlexError> {
        do {
            return .success(try await operation())
        } catch {
            return .failure(error)
        }
    }

    func resolveSection() async throws(PlexError) -> MusicSection {
        if let section { return section }
        guard let primary = MusicSection.primary(in: try await library.musicSections()) else {
            throw .noMusicLibrary
        }
        section = primary
        return primary
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoKit/Library/CatalogListStore.swift`

```swift
import Foundation
import Observation

/// Items under one letter of an A–Z list.
public struct CatalogSection<Item: Identifiable & Sendable>: Identifiable, Sendable {
    /// "A"…"Z", or "#" for digits, symbols and empty titles.
    public let letter: String
    public let items: [Item]
    public var id: String { letter }
}

/// A full, sorted library list (all artists, albums or tracks) for a "See all" screen. Loads
/// every page, remembers the chosen sort, and groups A–Z sorts into lettered sections.
@Observable
@MainActor
public final class CatalogListStore<Item: Identifiable & Sendable, Sort: RawRepresentable & CaseIterable & Hashable & Sendable>
where Sort.RawValue == String, Item.ID: Sendable {
    public private(set) var items: [Item] = []
    public private(set) var state: LoadState = .idle
    /// A–Z sections, when the sort is alphabetical; empty otherwise.
    public private(set) var sections: [CatalogSection<Item>] = []
    /// Changing it reloads the list and is remembered.
    public var sort: Sort {
        didSet {
            guard sort != oldValue else { return }
            defaults.set(sort.rawValue, forKey: key)
            task?.cancel()
            task = Task { await refresh() }
        }
    }

    @ObservationIgnored private let alphabetical: Set<Sort>
    @ObservationIgnored private let title: @Sendable (Item) -> String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String
    @ObservationIgnored private let load: @MainActor (Sort) async throws(PlexError) -> [Item]
    @ObservationIgnored private var positions: [Item.ID: Int] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(
        defaultSort: Sort, alphabetical: Set<Sort>, title: @escaping @Sendable (Item) -> String,
        defaults: UserDefaults, key: String,
        load: @escaping @MainActor (Sort) async throws(PlexError) -> [Item]
    ) {
        self.alphabetical = alphabetical
        self.title = title
        self.defaults = defaults
        self.key = key
        self.load = load
        sort = defaults.string(forKey: key).flatMap(Sort.init(rawValue:)) ?? defaultSort
    }

    /// The current sort groups items under letters (and gets an A–Z index).
    public var isAlphabetical: Bool { alphabetical.contains(sort) }

    /// Where `item` is in `items` (to play the list from it).
    public func position(of item: Item) -> Int? { positions[item.id] }

    public func refresh() async {
        if items.isEmpty { state = .loading }
        let sort = sort
        do {
            let loaded = try await load(sort)
            guard sort == self.sort else { return }  // the sort changed meanwhile
            items = loaded
            positions = Dictionary(loaded.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
            sections = isAlphabetical ? Self.sections(loaded, title: title) : []
            state = .loaded
        } catch {
            guard sort == self.sort else { return }
            state = .failed(error)
        }
    }

    /// Groups by first letter, accents folded ("Á" under A), A–Z then "#". Keeps the server's
    /// order inside each letter.
    nonisolated static func sections(_ items: [Item], title: (Item) -> String) -> [CatalogSection<Item>] {
        var groups: [String: [Item]] = [:]
        for item in items {
            groups[letter(for: title(item)), default: []].append(item)
        }
        let letters = groups.keys.sorted { lhs, rhs in
            lhs == "#" ? false : rhs == "#" ? true : lhs < rhs
        }
        return letters.map { CatalogSection(letter: $0, items: groups[$0] ?? []) }
    }

    nonisolated static func letter(for title: String) -> String {
        guard let first = title.trimmingCharacters(in: .whitespaces).first else { return "#" }
        let folded = String(first).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).uppercased()
        guard folded.count == 1, let scalar = folded.unicodeScalars.first, ("A"..."Z").contains(Character(scalar))
        else { return "#" }
        return folded
    }

    /// Waits for a sort change's reload (tests).
    func settle() async {
        await task?.value
    }
}
```

#### `Packages/SonidoKit/Tests/SonidoKitTests/LibraryStoreTests.swift`

```swift
import Foundation
import Testing
@testable import SonidoKit

@MainActor
@Suite("Library store")
struct LibraryStoreTests {
    static func defaults() -> UserDefaults {
        UserDefaults(suiteName: "LibraryStoreTests-\(UUID().uuidString)")!
    }

    static let playlist = Playlist(id: "1", title: "Mix", isSmart: false, trackCount: 3, duration: 600, artworkPath: nil)

    @Test func shelvesLoadTogetherWithTheTrackCount() async throws {
        let library = StubLibrary()
        let tracks = try StubLibrary.realFavorites()
        await library.set(tracksPage: .success(CatalogPage(items: tracks, total: 981)))
        await library.set(playlists: .success([Self.playlist]))
        await library.set(artistsPage: .success(CatalogPage(items: [Artist(id: "a", title: "A", artworkPath: nil)], total: 556)))
        let store = LibraryStore(library: library, defaults: Self.defaults())
        #expect(store.isIdle)

        await store.refresh()
        #expect(store.recentTracks.items.count == tracks.count)
        #expect(store.trackCount == 981)
        #expect(store.playlists.items == [Self.playlist])
        #expect(store.topArtists.items.count == 1)
        #expect(store.recentAlbums.state == .loaded)
        #expect(store.failure == nil)
        #expect(
            Set(await library.listingCalls) == ["tracks recentlyAdded 20", "artists mostPlayed 20", "albums recentlyAdded 20"])
    }

    @Test func oneFailingShelfDoesNotBlankTheOthers() async throws {
        let library = StubLibrary()
        await library.set(playlists: .failure(.unreachable))
        await library.set(artistsPage: .success(CatalogPage(items: [Artist(id: "a", title: "A", artworkPath: nil)], total: 1)))
        let store = LibraryStore(library: library, defaults: Self.defaults())
        await store.refresh()
        #expect(store.playlists.state == .failed(.unreachable))
        #expect(store.topArtists.state == .loaded)
        #expect(store.failure == nil)
    }

    @Test func everythingFailingIsAFailure() async throws {
        let library = StubLibrary()
        await library.set(sections: .failure(.unreachable))
        let store = LibraryStore(library: library, defaults: Self.defaults())
        await store.refresh()
        #expect(store.failure == .unreachable)
    }

    @Test func trackListsLoadFromTheLibrary() async throws {
        let library = StubLibrary()
        let tracks = try StubLibrary.realFavorites()
        await library.set(trackList: .success(tracks))
        let store = LibraryStore(library: library, defaults: Self.defaults())

        let artist = store.trackList(for: Artist(id: "10651", title: "Luis Miguel", artworkPath: nil))
        await artist.refresh()
        #expect(artist.tracks.count == tracks.count)
        #expect(await library.artistCalls == ["10651"])

        let playlist = store.trackList(for: Self.playlist)
        await playlist.refresh()
        #expect(await library.playlistCalls == ["1"])

        await library.set(trackList: .failure(.unreachable))
        let album = store.trackList(for: Album(id: "10652", title: "Aries", artist: "Luis Miguel", year: 1993, artworkPath: nil))
        await album.refresh()
        #expect(album.state == .failed(.unreachable))
        #expect(await library.albumCalls == ["10652"])
    }

    @Test func seeAllListsRememberTheirSort() async throws {
        let library = StubLibrary()
        let artists = ["Ana", "Ábside", "bossa", "Zeta", "2Pac", ""].enumerated().map {
            Artist(id: String($0), title: $1, artworkPath: nil)
        }
        await library.set(artistsPage: .success(CatalogPage(items: artists, total: artists.count)))
        let defaults = Self.defaults()
        let store = LibraryStore(library: library, defaults: defaults)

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
        #expect(LibraryStore(library: library, defaults: Self.defaults()).allArtists().sort == .title)
    }

    @Test func defaultSorts() {
        let store = LibraryStore(library: StubLibrary(), defaults: Self.defaults())
        #expect(store.allAlbums().sort == .recentlyAdded)
        #expect(store.allTracks().sort == .recentlyAdded)
    }
}
```

**STOP & COMMIT** ✅ `410bcda feat(kit): library shelves and see-all lists`

---

## Step 3: iOS: Library tab

- [x] `Shared/SearchRoute.swift` → `Shared/Route.swift` (below). Files below.
- [x] `Sonido/MainView.swift`: `Tab("Library", systemImage: "square.stack.fill") { LibraryView() }`
      between Favorites and Search.
- [x] `Sonido/SearchView.swift`: `Route`, `.routeDestinations()`, a Playlists row after Tracks,
      `Tile` replaces the private `ResultTile`.
- [x] `SonidoTV/TVSearchView.swift`: `SearchRoute` → `Route` (placeholder `default:` until step 4).
- [x] Previews of the Library home and the A–Z list rendered (dark) and checked.

#### `Shared/Route.swift`

```swift
import Foundation
import SonidoKit

/// Screens pushed from Library and Search.
enum Route: Hashable {
    case artist(Artist)
    case album(Album)
    case playlist(Playlist)
    case allPlaylists
    case allArtists
    case allAlbums
    case allTracks
}

extension Int {
    /// "1 track", "12 tracks".
    var trackCount: String { self == 1 ? "1 track" : "\(self) tracks" }
}

extension TimeInterval {
    /// "2 h 15 min", "45 min".
    var longDuration: String {
        let minutes = Int((self / 60).rounded())
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}

extension Album {
    /// "Low Tenants · 2019".
    var byline: String {
        [artist, year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension Playlist {
    /// "29 tracks · 2 h 15 min".
    func detailLine(trackCount: Int? = nil) -> String {
        let count = (trackCount ?? self.trackCount).trackCount
        return duration > 0 ? "\(count) · \(duration.longDuration)" : count
    }
}

extension TrackSort {
    var label: String {
        switch self {
        case .recentlyAdded: "Recently added"
        case .title: "A–Z"
        case .mostPlayed: "Most played"
        }
    }
}

extension ArtistSort {
    var label: String {
        switch self {
        case .title: "A–Z"
        case .mostPlayed: "Most played"
        }
    }
}

extension AlbumSort {
    var label: String {
        switch self {
        case .title: "A–Z"
        case .recentlyAdded: "Recently added"
        }
    }
}
```

#### `Sonido/Tile.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// A browse tile: rounded-square artwork, a title and an optional second line and badge.
/// With no `size`, it fills the width it's given (grids).
struct Tile: View {
    let title: String
    var subtitle: String? = nil
    let artworkPath: String?
    var size: CGFloat? = nil
    var badge: String? = nil

    @Environment(AmbientTint.self) private var tint: AmbientTint?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            ArtworkView(path: artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: size, height: size)
                .overlay(alignment: .bottomLeading) {
                    if let badge {
                        Label(badge, systemImage: "sparkles")
                            .sonidoText(.caption, .semibold)
                            .padding(.horizontal, Spacing.xs)
                            .padding(.vertical, Spacing.xxs)
                            .background(Capsule().fill((tint?.palette ?? .fallback).groundColor.opacity(0.72)))
                            .padding(Spacing.xs)
                    }
                }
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
        .accessibilityElement(children: .combine)
    }
}
```

#### `Sonido/RouteDestination.swift`

```swift
import SonidoKit
import SwiftUI

/// The screen for a `Route`, wherever it's pushed from (Library or Search).
struct RouteDestination: View {
    let route: Route
    @Environment(LibraryStore.self) private var library

    var body: some View {
        switch route {
        case .artist(let artist): ArtistView(artist: artist, tracks: library.trackList(for: artist))
        case .album(let album): AlbumView(album: album, tracks: library.trackList(for: album))
        case .playlist(let playlist): PlaylistView(playlist: playlist, tracks: library.trackList(for: playlist))
        case .allPlaylists: PlaylistGridView()
        case .allArtists: ArtistListView(store: library.allArtists())
        case .allAlbums: AlbumListView(store: library.allAlbums())
        case .allTracks: AllTracksView(store: library.allTracks())
        }
    }
}

extension View {
    /// Registers every `Route` screen on the enclosing `NavigationStack`.
    func routeDestinations() -> some View {
        navigationDestination(for: Route.self) { RouteDestination(route: $0) }
    }
}
```

#### `Sonido/LibraryView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// The Library tab: shelves of recently added tracks, playlists, most played artists and recent
/// albums, each opening its full list, then all tracks.
struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("Library")
                        .sonidoText(.display)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, Spacing.xs)
                        .padding(.top, Spacing.screenTop)
                    recentShelf
                    playlistShelf
                    artistShelf
                    albumShelf
                    allTracks
                }
                .padding(.horizontal, Spacing.md)
                .padding(.bottom, Spacing.xxl)
            }
            .scrollIndicators(.hidden)
            .foregroundStyle(SonidoColor.textPrimary)
            .background { AmbientBackground() }
            .overlay { stateOverlay }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .refreshable { await library.refresh() }
            .task { if library.isIdle { await library.refresh() } }
            .routeDestinations()
        }
    }

    // MARK: Shelves

    @ViewBuilder private var recentShelf: some View {
        let tracks = library.recentTracks.items
        if !tracks.isEmpty {
            shelf("Recently added", seeAll: .allTracks) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    Button {
                        engine.play(tracks, at: index)
                    } label: {
                        Tile(title: track.title, subtitle: track.artist, artworkPath: track.artworkPath, size: Sizes.albumTile)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var playlistShelf: some View {
        let playlists = library.playlists.items
        if !playlists.isEmpty {
            shelf("Playlists", seeAll: .allPlaylists) {
                ForEach(playlists) { playlist in
                    NavigationLink(value: Route.playlist(playlist)) {
                        Tile(
                            title: playlist.title, subtitle: playlist.trackCount.trackCount,
                            artworkPath: playlist.artworkPath, size: Sizes.albumTile, badge: playlist.isSmart ? "Smart" : nil)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var artistShelf: some View {
        let artists = library.topArtists.items
        if !artists.isEmpty {
            shelf("Artists", seeAll: .allArtists) {
                ForEach(artists) { artist in
                    NavigationLink(value: Route.artist(artist)) {
                        Tile(title: artist.title, artworkPath: artist.artworkPath, size: Sizes.artistTile)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var albumShelf: some View {
        let albums = library.recentAlbums.items
        if !albums.isEmpty {
            shelf("Albums", seeAll: .allAlbums) {
                ForEach(albums) { album in
                    NavigationLink(value: Route.album(album)) {
                        Tile(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath, size: Sizes.albumTile)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var allTracks: some View {
        if let count = library.trackCount {
            NavigationLink(value: Route.allTracks) {
                HStack {
                    Text("All tracks").sonidoText(.body, .semibold)
                    Spacer()
                    Text("\(count)")
                        .font(.sonido(.body).monospacedDigit())
                        .foregroundStyle(SonidoColor.textTertiary)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(SonidoColor.textTertiary)
                }
                .padding(.horizontal, Spacing.lg)
                .frame(minHeight: Sizes.capsuleLarge)
                .background(Capsule().fill(SonidoColor.fillSubtle))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, Spacing.xl)
            .accessibilityLabel("All tracks, \(count)")
        }
    }

    private func shelf<Content: View>(_ title: String, seeAll: Route, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text(title)
                    .sonidoText(.title, .semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink(value: seeAll) { Text("See all") }
                    .buttonStyle(.sonidoSecondary(height: Sizes.chip))
                    .accessibilityLabel("See all \(title.lowercased())")
            }
            .padding(.horizontal, Spacing.xs)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Spacing.md) { content() }
            }
            .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
            .scrollIndicators(.hidden)
            .padding(.horizontal, -Spacing.md)
        }
        .padding(.top, Spacing.lg)
    }

    // MARK: States

    @ViewBuilder private var stateOverlay: some View {
        if let error = library.failure {
            MessageView(systemImage: "exclamationmark.triangle", title: "Couldn't load your library", message: error.message) {
                Button("Try Again") { Task { await library.refresh() } }
                    .buttonStyle(.sonidoSecondary)
            }
        } else if library.recentTracks.items.isEmpty, library.playlists.items.isEmpty,
            library.recentTracks.state == .loading || library.isIdle
        {
            ProgressView().tint(SonidoColor.textPrimary)
        }
    }
}
```

#### `Sonido/PlaylistView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// A playlist's tracks in playlist order. Tapping a track plays the playlist from there.
struct PlaylistView: View {
    let playlist: Playlist
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(AmbientTint.self) private var tint: AmbientTint?

    init(playlist: Playlist, tracks: TrackListStore) {
        self.playlist = playlist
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
                        TrackRow(track: track, accessory: .heart) {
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
        .overlay { TrackListOverlay(store: tracks, emptyMessage: "This playlist is empty.") }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await tracks.refresh() }
        .task { if tracks.state == .idle { await tracks.refresh() } }
    }

    private var header: some View {
        VStack(spacing: Spacing.xs) {
            ArtworkView(path: playlist.artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.albumArt, height: Sizes.albumArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)
                .padding(.bottom, Spacing.md)
            Text(playlist.title)
                .sonidoText(.display)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(playlist.detailLine(trackCount: tracks.state == .loaded ? tracks.tracks.count : nil))
                .font(.sonido(.body).monospacedDigit())
                .foregroundStyle(SonidoColor.textSecondary)
            if playlist.isSmart {
                Chip("Smart playlist", systemImage: "sparkles")
                    .padding(.top, Spacing.xxs)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.md)
    }
}
```

#### `Sonido/CatalogListView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// A "See all" list. A plain `List` restyled to the room (SwiftUI's section index only exists on
/// `List`), with a sort menu and, on A–Z sorts, lettered sections and the index.
struct CatalogListView<Item: Identifiable & Sendable, Sort: RawRepresentable & CaseIterable & Hashable & Sendable, Header: View, Row: View>:
    View
where Sort.RawValue == String, Item.ID: Sendable, Sort.AllCases: RandomAccessCollection {
    let title: String
    let countLabel: (Int) -> String
    let sortLabel: (Sort) -> String
    @State private var store: CatalogListStore<Item, Sort>
    @ViewBuilder let header: () -> Header
    @ViewBuilder let row: (Item) -> Row

    init(
        title: String, store: CatalogListStore<Item, Sort>, countLabel: @escaping (Int) -> String,
        sortLabel: @escaping (Sort) -> String, @ViewBuilder header: @escaping () -> Header,
        @ViewBuilder row: @escaping (Item) -> Row
    ) {
        self.title = title
        self.countLabel = countLabel
        self.sortLabel = sortLabel
        _store = State(initialValue: store)
        self.header = header
        self.row = row
    }

    var body: some View {
        @Bindable var store = store
        List {
            VStack(alignment: .leading, spacing: Spacing.md) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(title)
                            .sonidoText(.display)
                            .accessibilityAddTraits(.isHeader)
                        if store.state == .loaded {
                            Text(countLabel(store.items.count))
                                .font(.sonido(.caption).monospacedDigit())
                                .foregroundStyle(SonidoColor.textTertiary)
                        }
                    }
                    Spacer()
                    Menu {
                        Picker("Sort", selection: $store.sort) {
                            ForEach(Sort.allCases, id: \.self) { Text(sortLabel($0)).tag($0) }
                        }
                    } label: {
                        Chip(sortLabel(store.sort), systemImage: "chevron.down")
                            .frame(minHeight: Sizes.tapTarget)
                    }
                    .accessibilityLabel("Sort: \(sortLabel(store.sort))")
                }
                header()
            }
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, Spacing.md)
            .clearListRow()

            if store.isAlphabetical {
                ForEach(store.sections) { section in
                    Section {
                        ForEach(section.items) { row($0).clearListRow() }
                    } header: {
                        Text(section.letter)
                            .sonidoText(.caption, .semibold)
                            .foregroundStyle(SonidoColor.textTertiary)
                            .padding(.horizontal, Spacing.xs)
                    }
                    .sectionIndexLabel(section.letter)
                }
            } else {
                ForEach(store.items) { row($0).clearListRow() }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .listSectionIndexVisibility(.visible)
        .tint(SonidoColor.textPrimary)  // the A–Z index; pink is only for hearts
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { stateOverlay }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
        .task { if store.state == .idle { await store.refresh() } }
    }

    @ViewBuilder private var stateOverlay: some View {
        if store.items.isEmpty {
            switch store.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                MessageView(systemImage: "exclamationmark.triangle", title: "Couldn't load \(title.lowercased())", message: error.message) {
                    Button("Try Again") { Task { await store.refresh() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                MessageView(systemImage: "music.note", title: "Nothing here yet", message: "Your library has no \(title.lowercased()).") {}
            }
        }
    }
}

extension View {
    /// A `List` row with no stock chrome: no background, no separator, our own insets.
    func clearListRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: Spacing.md, bottom: 0, trailing: Spacing.md))
    }
}

/// Artwork, title and an optional second line, for artist and album lists.
struct CatalogRow: View {
    let title: String
    var subtitle: String? = nil
    let artworkPath: String?

    var body: some View {
        HStack(spacing: Spacing.md) {
            ArtworkView(path: artworkPath, size: .small, shape: .rounded(Radius.artRow))
                .frame(width: Sizes.rowArt, height: Sizes.rowArt)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title).sonidoText(.body, .semibold)
                if let subtitle {
                    Text(subtitle)
                        .sonidoText(.caption)
                        .foregroundStyle(SonidoColor.textTertiary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.xs)
        .frame(minHeight: Sizes.row)
        .contentShape(.rect)
    }
}

struct ArtistListView: View {
    let store: CatalogListStore<Artist, ArtistSort>

    var body: some View {
        CatalogListView(
            title: "Artists", store: store, countLabel: { "\($0) artists" }, sortLabel: { $0.label }
        ) {
            EmptyView()
        } row: { artist in
            NavigationLink(value: Route.artist(artist)) {
                CatalogRow(title: artist.title, artworkPath: artist.artworkPath)
            }
        }
    }
}

struct AlbumListView: View {
    let store: CatalogListStore<Album, AlbumSort>

    var body: some View {
        CatalogListView(
            title: "Albums", store: store, countLabel: { "\($0) albums" }, sortLabel: { $0.label }
        ) {
            EmptyView()
        } row: { album in
            NavigationLink(value: Route.album(album)) {
                CatalogRow(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath)
            }
        }
    }
}

/// Every track. Tapping one plays the whole list, in the current sort, from there.
struct AllTracksView: View {
    let store: CatalogListStore<Track, TrackSort>
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        CatalogListView(
            title: "All tracks", store: store, countLabel: { $0.trackCount }, sortLabel: { $0.label }
        ) {
            if !store.items.isEmpty {
                PlayShuffleButtons(tracks: store.items)
            }
        } row: { track in
            TrackRow(track: track) {
                engine.play(store.items, at: store.position(of: track) ?? 0)
            }
        }
    }
}

/// Every playlist, as a two-column grid of tiles.
struct PlaylistGridView: View {
    @Environment(LibraryStore.self) private var library

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                Text("Playlists")
                    .sonidoText(.display)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Spacing.xs)
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: Spacing.md), GridItem(.flexible(), spacing: Spacing.md)],
                    spacing: Spacing.lg
                ) {
                    ForEach(library.playlists.items) { playlist in
                        NavigationLink(value: Route.playlist(playlist)) {
                            Tile(
                                title: playlist.title, subtitle: playlist.detailLine(), artworkPath: playlist.artworkPath,
                                badge: playlist.isSmart ? "Smart" : nil)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Spacing.xs)
            }
            .padding(.horizontal, Spacing.md)
            .padding(.top, Spacing.md)
            .padding(.bottom, Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }
}
```

#### `Sonido/PreviewLibrary.swift`

```swift
#if DEBUG
import Foundation
import SonidoKit
import SwiftUI

/// Made-up library for SwiftUI previews (no server, no artwork).
struct PreviewLibrary: LibraryService {
    static let names = [
        "Ana Torroja", "Aaliyah", "ABC", "Blue Öyster Cult", "Bossa Rio", "Copper Lane", "Duna & The Coast", "Ilse Arden",
        "June Okafor", "Kito Mars", "Low Tenants", "Marlo Vey", "Velvet Index", "2Step",
    ]

    static func track(_ index: Int) -> Track {
        Track(
            id: "t\(index)", title: ["Night Bus", "Copper Sky", "Slow Tides", "Paper Moons", "Salt & Static"][index % 5],
            artist: names[index % names.count], album: "Album \(index)", duration: 200 + Double(index * 7),
            artworkPath: nil, streamPath: nil, isFavorite: index % 3 == 0)
    }

    func musicSections() async throws(PlexError) -> [MusicSection] { [MusicSection(id: "1", title: "Music")] }
    func favorites(in section: MusicSection) async throws(PlexError) -> [Track] { (0..<5).map(Self.track) }
    func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError) {}
    func search(_ query: String, in section: MusicSection, limit: Int) async throws(PlexError) -> SearchResults { .empty }
    func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track] { (0..<8).map(Self.track) }
    func tracks(ofAlbum album: Album) async throws(PlexError) -> [Track] { (0..<8).map(Self.track) }
    func tracks(ofPlaylist playlist: Playlist) async throws(PlexError) -> [Track] { (0..<8).map(Self.track) }

    func playlists() async throws(PlexError) -> [Playlist] {
        [
            Playlist(id: "p1", title: "Coffee Table Jazz", isSmart: false, trackCount: 29, duration: 8100, artworkPath: nil),
            Playlist(id: "p2", title: "Peaceful Guitar", isSmart: false, trackCount: 147, duration: 23008, artworkPath: nil),
            Playlist(id: "p3", title: "Fresh ❤️", isSmart: true, trackCount: 9, duration: 1873, artworkPath: nil),
        ]
    }

    func tracks(in section: MusicSection, sort: TrackSort, limit: Int?) async throws(PlexError) -> CatalogPage<Track> {
        CatalogPage(items: (0..<(limit ?? 30)).map(Self.track), total: 981)
    }

    func artists(in section: MusicSection, sort: ArtistSort, limit: Int?) async throws(PlexError) -> CatalogPage<Artist> {
        let artists = Self.names.enumerated().map { Artist(id: "a\($0)", title: $1, artworkPath: nil) }
        return CatalogPage(items: Array(artists.prefix(limit ?? artists.count)), total: artists.count)
    }

    func albums(in section: MusicSection, sort: AlbumSort, limit: Int?) async throws(PlexError) -> CatalogPage<Album> {
        let albums = Self.names.enumerated().map {
            Album(id: "al\($0)", title: "Songs for \($1)", artist: $1, year: 2000 + $0, artworkPath: nil)
        }
        return CatalogPage(items: Array(albums.prefix(limit ?? albums.count)), total: albums.count)
    }
}

extension View {
    /// The stores a library screen reads, backed by `PreviewLibrary`.
    func previewLibraryEnvironment() -> some View {
        let library = PreviewLibrary()
        return
            self
            .environment(LibraryStore(library: library, defaults: UserDefaults(suiteName: "SonidoPreview")!))
            .environment(FavoritesStore(library: library))
            .environment(PlaybackEngine(player: AVQueueAudioPlayer()) { _ in nil })
    }
}

#Preview("Library") {
    TabView(selection: .constant(1)) {
        Tab("Favorites", systemImage: "heart.fill", value: 0) { Color.clear }
        Tab("Library", systemImage: "square.stack.fill", value: 1) { LibraryView() }
    }
    .previewLibraryEnvironment()
}

#Preview("All artists") {
    NavigationStack {
        ArtistListView(store: LibraryStore(library: PreviewLibrary(), defaults: UserDefaults(suiteName: "SonidoPreviewArtists")!).allArtists())
    }
    .previewLibraryEnvironment()
}
#endif
```

**STOP & COMMIT** ✅ `ed25e6f feat(ios): library tab with shelves, playlists and see-all lists`

---

## Step 4: tvOS: Library tab

- [x] `SonidoTV/TVAlbumView.swift` → `SonidoTV/TVTrackListScreen.swift` (below, with
      `TVAlbumView` and `TVPlaylistView` as thin wrappers). Files below.
- [x] `SonidoTV/TVMainView.swift`: Library tab between Favorites and Search;
      `.environment(\.openNowPlaying, OpenNowPlayingAction { showsNowPlaying = true })`.
- [x] `SonidoTV/TVSearchView.swift`: `TVShelf` rows, a Playlists row, `.tvRouteDestinations()`.
- [x] `scripts/build.sh all` passes with no warnings.
- [ ] tvOS screenshots: not possible here (simulator signed out, focus needs the remote). Check
      on the Apple TV.

#### `SonidoTV/TVTrackListScreen.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// An album or a playlist on Apple TV: artwork on the left; title, Play and Shuffle and the track
/// list on the right. Selecting a track plays the list from there.
struct TVTrackListScreen: View {
    let kind: String
    let title: String
    let artworkPath: String?
    let showsArtist: Bool
    /// The line under the title, given the loaded track count (nil while loading).
    let detail: (Int?) -> String
    let openNowPlaying: () -> Void
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @FocusState private var focus: TVDetailFocus?

    init(
        kind: String, title: String, artworkPath: String?, showsArtist: Bool, tracks: TrackListStore,
        openNowPlaying: @escaping () -> Void, detail: @escaping (Int?) -> String
    ) {
        self.kind = kind
        self.title = title
        self.artworkPath = artworkPath
        self.showsArtist = showsArtist
        self.detail = detail
        self.openNowPlaying = openNowPlaying
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.xxxl) {
            ArtworkView(path: artworkPath, size: .large, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.albumArt, height: Sizes.albumArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(kind)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                Text(title)
                    .sonidoText(.displayHero)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(detail(tracks.state == .loaded ? tracks.tracks.count : nil))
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
                                TVTrackRowLabel(
                                    number: index + 1, track: track, showsArtist: showsArtist,
                                    isCurrent: engine.currentTrack?.id == track.id, isFavorite: favorites.isFavorite(track))
                            }
                            .buttonStyle(TVListRowStyle())
                            .focused($focus, equals: .track(track.id))
                            .accessibilityLabel("\(index + 1). \(track.title)")
                            .tvFavoriteMenu(track)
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
}

struct TVAlbumView: View {
    let album: Album
    let tracks: TrackListStore
    let openNowPlaying: () -> Void

    var body: some View {
        TVTrackListScreen(
            kind: "Album", title: album.title, artworkPath: album.artworkPath, showsArtist: false, tracks: tracks,
            openNowPlaying: openNowPlaying
        ) { count in
            count.map { "\(album.byline) · \($0.trackCount)" } ?? album.byline
        }
    }
}

struct TVPlaylistView: View {
    let playlist: Playlist
    let tracks: TrackListStore
    let openNowPlaying: () -> Void

    var body: some View {
        TVTrackListScreen(
            kind: playlist.isSmart ? "Smart playlist" : "Playlist", title: playlist.title,
            artworkPath: playlist.artworkPath, showsArtist: true, tracks: tracks, openNowPlaying: openNowPlaying
        ) { count in
            playlist.detailLine(trackCount: count)
        }
    }
}

/// Number (or waveform while playing), title, optional artist, heart and duration.
struct TVTrackRowLabel: View {
    let number: Int?
    let track: Track
    let showsArtist: Bool
    let isCurrent: Bool
    let isFavorite: Bool
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack(spacing: Spacing.md) {
            if number != nil || isCurrent {
                Group {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                    } else if let number {
                        Text("\(number)")
                    }
                }
                .font(.sonido(.body).monospacedDigit())
                .opacity(0.7)
                .frame(width: Spacing.xl, alignment: .leading)
            }
            Text(track.title)
                .sonidoText(.body, .semibold)
                .lineLimit(1)
            Spacer(minLength: Spacing.md)
            if showsArtist {
                Text(track.artist)
                    .sonidoText(.caption)
                    .lineLimit(1)
                    .opacity(0.7)
            }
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
struct TVListRowStyle: ButtonStyle {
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

extension View {
    /// Long-press menu to heart or unheart a track.
    func tvFavoriteMenu(_ track: Track) -> some View {
        modifier(TVFavoriteMenu(track: track))
    }
}

private struct TVFavoriteMenu: ViewModifier {
    let track: Track
    @Environment(FavoritesStore.self) private var favorites

    func body(content: Content) -> some View {
        content.contextMenu {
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

#### `SonidoTV/TVLibraryNavigation.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// Pushes a screen on the current tab's navigation stack.
struct OpenRouteAction {
    let open: @MainActor (Route) -> Void
    @MainActor func callAsFunction(_ route: Route) { open(route) }
}

/// Shows Now Playing (full screen).
struct OpenNowPlayingAction {
    let open: @MainActor () -> Void
    @MainActor func callAsFunction() { open() }
}

extension EnvironmentValues {
    @Entry var openRoute = OpenRouteAction { _ in }
    @Entry var openNowPlaying = OpenNowPlayingAction {}
}

/// The screen for a `Route` on Apple TV, wherever it's pushed from (Library or Search).
struct TVRouteDestination: View {
    let route: Route
    @Environment(LibraryStore.self) private var library
    @Environment(\.openNowPlaying) private var openNowPlaying

    var body: some View {
        switch route {
        case .artist(let artist):
            TVArtistView(artist: artist, tracks: library.trackList(for: artist), openNowPlaying: { openNowPlaying() })
        case .album(let album):
            TVAlbumView(album: album, tracks: library.trackList(for: album), openNowPlaying: { openNowPlaying() })
        case .playlist(let playlist):
            TVPlaylistView(playlist: playlist, tracks: library.trackList(for: playlist), openNowPlaying: { openNowPlaying() })
        case .allPlaylists: TVPlaylistGridView()
        case .allArtists: TVArtistGridView(store: library.allArtists())
        case .allAlbums: TVAlbumGridView(store: library.allAlbums())
        case .allTracks: TVAllTracksView(store: library.allTracks())
        }
    }
}

extension View {
    /// Registers every `Route` screen on the enclosing `NavigationStack`.
    func tvRouteDestinations() -> some View {
        navigationDestination(for: Route.self) { TVRouteDestination(route: $0) }
    }
}

/// A titled, horizontally scrolling row of focus tiles (Library, Search).
struct TVShelf<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .sonidoText(.body, .semibold)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Spacing.screen)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .bottom, spacing: Spacing.tileGap) { content }
                    .padding(.top, Spacing.xl)  // room for the focus lift
                    .padding(.bottom, Spacing.md)
            }
            .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
        }
    }
}

/// The last tile of a shelf: opens the full list.
struct TVSeeAllTile: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { SeeAllLabel() }
            .buttonStyle(SeeAllStyle())
            .accessibilityLabel("See all")
    }

    private struct SeeAllStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1)
        }
    }

    private struct SeeAllLabel: View {
        @Environment(\.isFocused) private var isFocused
        @Environment(AmbientTint.self) private var tint: AmbientTint?

        var body: some View {
            VStack(spacing: Spacing.xs) {
                Image(systemName: "chevron.right").font(.sonido(.title, .semibold))
                Text("See all").sonidoText(.caption, .semibold)
            }
            .foregroundStyle(isFocused ? (tint?.palette ?? .fallback).groundColor : SonidoColor.textPrimary)
            .frame(width: Sizes.tile, height: Sizes.tile)
            .background {
                RoundedRectangle(cornerRadius: Radius.artTile, style: .continuous)
                    .fill(isFocused ? SonidoColor.textPrimary : SonidoColor.fillSubtle)
            }
            .scaleEffect(isFocused ? Sizes.tileFocused / Sizes.tile : 1, anchor: .bottom)
            .animation(Motion.focus, value: isFocused)
        }
    }
}
```

#### `SonidoTV/TVLibraryView.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// The Library tab on Apple TV: rows of recently added tracks, playlists, most played artists and
/// recent albums, each ending in "See all", then all tracks. The room follows the focused tile.
struct TVLibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.openNowPlaying) private var openNowPlaying
    @State private var path: [Route] = []
    @State private var focusTint: AmbientTint
    @State private var followsFocus = false
    @FocusState private var focus: Focus?

    enum Focus: Hashable {
        case track(Track.ID)
        case playlist(Playlist.ID)
        case artist(Artist.ID)
        case album(Album.ID)
    }

    init(palettes: PaletteStore) {
        _focusTint = State(initialValue: AmbientTint(store: palettes))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    recentShelf
                    playlistShelf
                    artistShelf
                    albumShelf
                    if let count = library.trackCount {
                        Button("All tracks · \(count)") { path.append(.allTracks) }
                            .buttonStyle(.sonidoSecondary(height: Sizes.capsuleLarge))
                            .padding(.horizontal, Spacing.screen)
                    }
                }
                .padding(.vertical, Spacing.xl)
            }
            .scrollClipDisabled()
            .foregroundStyle(SonidoColor.textPrimary)
            .background { background }
            .overlay { stateOverlay }
            .onChange(of: focus) { _, newValue in
                guard let newValue else { return }
                followsFocus = true
                focusTint.follow(path: artworkPath(for: newValue))
            }
            .task { if library.isIdle { await library.refresh() } }
            .tvRouteDestinations()
        }
        .environment(\.openRoute, OpenRouteAction { path.append($0) })
    }

    @ViewBuilder private var background: some View {
        if followsFocus {
            AmbientBackground(palette: focusTint.palette, animation: Motion.focusTint)
        } else {
            AmbientBackground()
        }
    }

    // MARK: Shelves

    @ViewBuilder private var recentShelf: some View {
        let tracks = library.recentTracks.items
        if !tracks.isEmpty {
            TVShelf(title: "Recently added") {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    TVFocusTile(
                        title: track.title, subtitle: track.artist, artworkPath: track.artworkPath,
                        isCurrent: engine.currentTrack?.id == track.id
                    ) {
                        engine.play(tracks, at: index)
                        openNowPlaying()
                    }
                    .focused($focus, equals: .track(track.id))
                    .tvFavoriteMenu(track)
                }
                TVSeeAllTile { path.append(.allTracks) }
            }
        }
    }

    @ViewBuilder private var playlistShelf: some View {
        let playlists = library.playlists.items
        if !playlists.isEmpty {
            TVShelf(title: "Playlists") {
                ForEach(playlists) { playlist in
                    TVFocusTile(title: playlist.title, subtitle: playlist.tvSubtitle, artworkPath: playlist.artworkPath) {
                        path.append(.playlist(playlist))
                    }
                    .focused($focus, equals: .playlist(playlist.id))
                }
                TVSeeAllTile { path.append(.allPlaylists) }
            }
        }
    }

    @ViewBuilder private var artistShelf: some View {
        let artists = library.topArtists.items
        if !artists.isEmpty {
            TVShelf(title: "Artists") {
                ForEach(artists) { artist in
                    TVFocusTile(title: artist.title, artworkPath: artist.artworkPath) { path.append(.artist(artist)) }
                        .focused($focus, equals: .artist(artist.id))
                }
                TVSeeAllTile { path.append(.allArtists) }
            }
        }
    }

    @ViewBuilder private var albumShelf: some View {
        let albums = library.recentAlbums.items
        if !albums.isEmpty {
            TVShelf(title: "Albums") {
                ForEach(albums) { album in
                    TVFocusTile(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath) {
                        path.append(.album(album))
                    }
                    .focused($focus, equals: .album(album.id))
                }
                TVSeeAllTile { path.append(.allAlbums) }
            }
        }
    }

    private func artworkPath(for focus: Focus) -> String? {
        switch focus {
        case .track(let id): library.recentTracks.items.first { $0.id == id }?.artworkPath
        case .playlist(let id): library.playlists.items.first { $0.id == id }?.artworkPath
        case .artist(let id): library.topArtists.items.first { $0.id == id }?.artworkPath
        case .album(let id): library.recentAlbums.items.first { $0.id == id }?.artworkPath
        }
    }

    // MARK: States

    @ViewBuilder private var stateOverlay: some View {
        if let error = library.failure {
            VStack(spacing: Spacing.md) {
                Text("Couldn't load your library").sonidoText(.title, .semibold)
                Text(error.message)
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
                Button("Try Again") { Task { await library.refresh() } }
                    .buttonStyle(.sonidoSecondary)
            }
        } else if library.recentTracks.items.isEmpty, library.playlists.items.isEmpty,
            library.recentTracks.state == .loading || library.isIdle
        {
            ProgressView().tint(SonidoColor.textPrimary)
        }
    }
}

extension Playlist {
    /// "Smart · 9 tracks" or "29 tracks".
    var tvSubtitle: String {
        isSmart ? "Smart · \(trackCount.trackCount)" : trackCount.trackCount
    }
}
```

#### `SonidoTV/TVCatalogViews.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// A see-all grid on Apple TV: "Library" caption, a big title, an optional sort and the tiles.
struct TVGrid<Accessory: View, Content: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Library")
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textTertiary)
                        Text(title)
                            .sonidoText(.displayHero)
                            .accessibilityAddTraits(.isHeader)
                        if let subtitle {
                            Text(subtitle)
                                .font(.sonido(.body).monospacedDigit())
                                .foregroundStyle(SonidoColor.textSecondary)
                        }
                    }
                    Spacer()
                    accessory
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: Sizes.tile, maximum: Sizes.tile), spacing: Spacing.tileGap)],
                    alignment: .leading, spacing: Spacing.xxl
                ) {
                    content
                }
                .padding(.top, Spacing.lg)  // room for the focus lift
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.xl)
        }
        .scrollClipDisabled()
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
    }
}

/// A sort picker shown as a secondary capsule.
struct TVSortMenu<Sort: Hashable & CaseIterable>: View where Sort.AllCases: RandomAccessCollection {
    @Binding var sort: Sort
    let label: (Sort) -> String

    var body: some View {
        Menu {
            Picker("Sort", selection: $sort) {
                ForEach(Sort.allCases, id: \.self) { Text(label($0)).tag($0) }
            }
        } label: {
            Label(label(sort), systemImage: "arrow.up.arrow.down")
        }
        .menuStyle(.button)
        .buttonStyle(.sonidoSecondary)
        .accessibilityLabel("Sort: \(label(sort))")
    }
}

/// Loading and error states for a see-all list.
struct TVCatalogOverlay: View {
    let isEmpty: Bool
    let state: LoadState
    let retry: () async -> Void

    var body: some View {
        if isEmpty {
            switch state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                VStack(spacing: Spacing.md) {
                    Text("Couldn't load this list").sonidoText(.title, .semibold)
                    Text(error.message)
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Button("Try Again") { Task { await retry() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                Text("Nothing here yet.").sonidoText(.title, .semibold)
            }
        }
    }
}

struct TVArtistGridView: View {
    @State private var store: CatalogListStore<Artist, ArtistSort>
    @Environment(\.openRoute) private var openRoute

    init(store: CatalogListStore<Artist, ArtistSort>) {
        _store = State(initialValue: store)
    }

    var body: some View {
        @Bindable var store = store
        TVGrid(title: "Artists", subtitle: store.state == .loaded ? "\(store.items.count) artists" : nil) {
            TVSortMenu(sort: $store.sort) { $0.label }
        } content: {
            ForEach(store.items) { artist in
                TVFocusTile(title: artist.title, artworkPath: artist.artworkPath) { openRoute(.artist(artist)) }
            }
        }
        .overlay { TVCatalogOverlay(isEmpty: store.items.isEmpty, state: store.state) { await store.refresh() } }
        .task { if store.state == .idle { await store.refresh() } }
    }
}

struct TVAlbumGridView: View {
    @State private var store: CatalogListStore<Album, AlbumSort>
    @Environment(\.openRoute) private var openRoute

    init(store: CatalogListStore<Album, AlbumSort>) {
        _store = State(initialValue: store)
    }

    var body: some View {
        @Bindable var store = store
        TVGrid(title: "Albums", subtitle: store.state == .loaded ? "\(store.items.count) albums" : nil) {
            TVSortMenu(sort: $store.sort) { $0.label }
        } content: {
            ForEach(store.items) { album in
                TVFocusTile(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath) {
                    openRoute(.album(album))
                }
            }
        }
        .overlay { TVCatalogOverlay(isEmpty: store.items.isEmpty, state: store.state) { await store.refresh() } }
        .task { if store.state == .idle { await store.refresh() } }
    }
}

struct TVPlaylistGridView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.openRoute) private var openRoute

    var body: some View {
        TVGrid(title: "Playlists", subtitle: "\(library.playlists.items.count) playlists") {
            EmptyView()
        } content: {
            ForEach(library.playlists.items) { playlist in
                TVFocusTile(title: playlist.title, subtitle: playlist.tvSubtitle, artworkPath: playlist.artworkPath) {
                    openRoute(.playlist(playlist))
                }
            }
        }
    }
}

/// Every track, as a focusable list with a sort. Selecting one plays the list from there.
struct TVAllTracksView: View {
    @State private var store: CatalogListStore<Track, TrackSort>
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(\.openNowPlaying) private var openNowPlaying
    @FocusState private var focus: TVDetailFocus?

    init(store: CatalogListStore<Track, TrackSort>) {
        _store = State(initialValue: store)
    }

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Library")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("All tracks")
                            .sonidoText(.displayHero)
                            .accessibilityAddTraits(.isHeader)
                        if store.state == .loaded {
                            Text(store.items.count.trackCount)
                                .font(.sonido(.body).monospacedDigit())
                                .foregroundStyle(SonidoColor.textSecondary)
                        }
                    }
                    Spacer()
                    TVSortMenu(sort: $store.sort) { $0.label }
                }
                TVPlayShuffleButtons(tracks: store.items, focus: $focus, openNowPlaying: { openNowPlaying() })
                    .padding(.vertical, Spacing.lg)
                LazyVStack(alignment: .leading, spacing: Spacing.xxs) {
                    ForEach(Array(store.items.enumerated()), id: \.element.id) { index, track in
                        Button {
                            engine.play(store.items, at: index)
                            openNowPlaying()
                        } label: {
                            TVTrackRowLabel(
                                number: nil, track: track, showsArtist: true,
                                isCurrent: engine.currentTrack?.id == track.id, isFavorite: favorites.isFavorite(track))
                        }
                        .buttonStyle(TVListRowStyle())
                        .focused($focus, equals: .track(track.id))
                        .accessibilityLabel("\(track.title), \(track.artist)")
                        .tvFavoriteMenu(track)
                    }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.xl)
        }
        .scrollClipDisabled()
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { TVCatalogOverlay(isEmpty: store.items.isEmpty, state: store.state) { await store.refresh() } }
        .defaultFocus($focus, .play)
        .task { if store.state == .idle { await store.refresh() } }
    }
}
```

**STOP & COMMIT** ✅ `86b1dcd feat(tvos): library tab with shelves, grids and playlists`

---

## Step 5: Polish and docs

- [x] `docs/design.md` › Components: Library components and screens. `docs/vision.md`: browse and
      search done.
- [x] `LiveServerTests`: `libraryListsAndPlaylists` (playlists without ❤️ Tracks, the first one's
      tracks playable, all artists page fully, a 20-track shelf page).
- [x] `scripts/test.sh`, `scripts/test-live.sh`, `scripts/build.sh all` pass.

**STOP & COMMIT** ✅ `docs(library): design and API notes, live library test`
