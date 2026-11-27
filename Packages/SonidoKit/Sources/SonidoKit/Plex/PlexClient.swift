import Foundation
import Synchronization

/// Talks to one Plex Media Server with one access token.
public actor PlexClient {
    /// Where the server is. It can move (a new IP, home LAN vs remote) without a new client,
    /// so a reconnect doesn't rebuild the session and stop playback.
    public nonisolated var baseURL: URL { base.withLock { $0 } }
    private nonisolated let base: Mutex<URL>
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
        self.base = Mutex(baseURL)
        self.token = token
        self.http = PlexHTTP(transport: transport, clientInfo: clientInfo)
    }

    /// The server answers at a new address from now on.
    public nonisolated func move(to baseURL: URL) {
        base.withLock { $0 = baseURL }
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

    /// The track's lyrics, or nil when it has none. Plex lists them as `streamType 4` streams on
    /// the track's detail: a sidecar `.lrc`/`.txt` next to the audio, or Plex Pass (LyricFind).
    /// Timed (`lrc`) wins over plain text. The file is fetched raw: asking for JSON makes Plex
    /// split the lines and truncate times, and leaves word tags in the text.
    public func lyrics(for track: Track) async throws(PlexError) -> Lyrics? {
        let url = try baseURL.plexURL(path: "/library/metadata/\(track.id)")
        let detail = try await http.decode(PlexResponse<PlexTrackDTO>.self, from: http.request(.get, url, token: token))
            .container.items.first
        let streams = (detail?.media ?? []).flatMap { $0.part ?? [] }.flatMap { $0.streams ?? [] }
            .filter { $0.streamType == 4 && $0.key != nil }
        guard let key = (streams.first { $0.codec == "lrc" } ?? streams.first)?.key else { return nil }
        var request = http.request(.get, try baseURL.plexURL(path: key), token: token)
        request.setValue("text/plain", forHTTPHeaderField: "Accept")
        let lyrics = LRCParser.parse(String(decoding: try await http.send(request), as: UTF8.self))
        return lyrics.lines.isEmpty ? nil : lyrics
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

    /// Marks a track played (play count, last played), for plays made offline. Online plays
    /// don't need it: the timeline's playing → stopped near the end already counts them.
    public func scrobble(trackID: String) async throws(PlexError) {
        let url = try baseURL.plexURL(
            path: "/:/scrobble",
            query: [
                URLQueryItem(name: "key", value: trackID),
                URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
            ])
        try await http.send(http.request(.get, url, token: token))
    }

    /// Whether the server answers at all (`/identity`), within a few seconds.
    public func isReachable(timeout: TimeInterval = 5) async -> Bool {
        guard let url = try? baseURL.plexURL(path: "/identity") else { return false }
        return (try? await http.send(http.request(.get, url, token: token, timeout: timeout))) != nil
    }

    /// Reports playback progress. Plex counts the play by itself once a track reaches the end
    /// (checked live: playing → stopped near the end increments `viewCount`), so there's no
    /// scrobble call online; sending one would double-count.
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

    /// Download of a track's original file (`Part.key`) for offline use. The token goes in a
    /// header, so it's never part of a URL a background session keeps (checked live: 206 with
    /// the header, 401 without).
    public nonisolated func downloadRequest(for track: Track) -> URLRequest? {
        guard let path = track.streamPath, let url = try? baseURL.plexURL(path: path) else { return nil }
        var request = http.request(.get, url, token: token, timeout: 60)
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        return request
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
