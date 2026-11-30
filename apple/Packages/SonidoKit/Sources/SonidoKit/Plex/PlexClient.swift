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
    /// Section id → its record labels, fetched once (search matches every query against them).
    private var labels: [String: [String]] = [:]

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

    /// Searches artists, albums, tracks and playlists in `section`, plus the albums of matching
    /// record labels. Plex matches words in titles, ignoring accents and case, and tolerates small
    /// typos. Its search spans every library (movies, shows…), so everything outside the music
    /// hubs and `section` is dropped here.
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
        // Best effort: the hubs already answered, so a label lookup that fails leaves the Labels
        // section out instead of failing the whole search.
        results.labels = (try? await labelResults(terms, in: section, limit: limit)) ?? []
        return results
    }

    /// Most labels a search shows.
    static let labelLimit = 5

    /// Albums of the labels matching `query`, grouped by label in match order, newest first.
    /// `/hubs/search` doesn't look at labels, so they're matched here against the label list.
    /// Plex's `studio` filter matches a substring (case-insensitive, comma = OR): "RCA" also
    /// brings "Arcade", so only albums whose label is exactly a matched one are kept.
    private func labelResults(_ query: String, in section: MusicSection, limit: Int) async throws(PlexError)
        -> [LabelResult]
    {
        let matched = Self.matchingLabels(query, in: try await labelNames(in: section))
        guard !matched.isEmpty else { return [] }
        // A comma inside a label would split the OR: send what comes before it (still a substring).
        let values = matched.map { label in
            label.split(separator: ",", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? label
        }
        let albums = try await listing(
            PlexDirectoryItemDTO.self, path: "/library/sections/\(section.id)/all",
            query: [
                URLQueryItem(name: "type", value: "9"),
                URLQueryItem(name: "studio", value: values.uniqued().joined(separator: ",")),
                URLQueryItem(name: "sort", value: "year:desc"),
            ],
            limit: Self.pageSize
        ).items
        return matched.compactMap { label in
            let found = albums.filter { $0.studio == label }.prefix(limit).map(Album.init)
            return found.isEmpty ? nil : LabelResult(name: label, albums: Array(found))
        }
    }

    /// The record labels in `section` (Plex's album `studio`), minus the "[no label]" placeholder.
    func labelNames(in section: MusicSection) async throws(PlexError) -> [String] {
        if let known = labels[section.id] { return known }
        let url = try baseURL.plexURL(
            path: "/library/sections/\(section.id)/studio", query: [URLQueryItem(name: "type", value: "9")])
        let names = try await http.decode(PlexResponse<PlexTagDTO>.self, from: http.request(.get, url, token: token))
            .container.items.map(\.title)
            .filter { $0.compare("[no label]", options: .caseInsensitive) != .orderedSame }
        labels[section.id] = names
        return names
    }

    /// Labels where every word of `query` starts a word of the label, in any order, ignoring case
    /// and accents ("rca" finds RCA but not Arcade, "music sony" finds Sony Music). Exact matches
    /// first, then labels starting with the first word, then the rest; A–Z within each; capped.
    static func matchingLabels(_ query: String, in labels: [String]) -> [String] {
        let wanted = labelWords(query)
        guard let first = wanted.first else { return [] }
        func rank(_ words: [String]) -> Int {
            if words == wanted { return 0 }
            return words.first?.hasPrefix(first) == true ? 1 : 2
        }
        let matches = labels.compactMap { label -> (label: String, rank: Int)? in
            let words = labelWords(label)
            guard wanted.allSatisfy({ word in words.contains { $0.hasPrefix(word) } }) else { return nil }
            return (label, rank(words))
        }
        return
            matches
            .sorted {
                $0.rank != $1.rank
                    ? $0.rank < $1.rank : $0.label.localizedStandardCompare($1.label) == .orderedAscending
            }
            .prefix(labelLimit)
            .map(\.label)
    }

    private static func labelWords(_ text: String) -> [String] {
        OfflineLibrary.fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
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
        let dtos = try await http.decode(
            PlexResponse<PlexPlaylistDTO>.self, from: http.request(.get, url, token: token)
        )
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
        try await listing(PlexTrackDTO.self, path: "/library/metadata/\(album.id)/children", query: []).items.map(
            Track.init)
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

    /// How the track starts and ends, from Plex's loudness analysis. Nil when the server hasn't
    /// analysed it. Only the detail request carries streams, so this is one request per track.
    public func loudnessRamps(for track: Track) async throws(PlexError) -> LoudnessRamps? {
        let url = try baseURL.plexURL(
            path: "/library/metadata/\(track.id)", query: [URLQueryItem(name: "includeLoudnessRamps", value: "1")])
        let detail = try await http.decode(PlexResponse<PlexTrackDTO>.self, from: http.request(.get, url, token: token))
            .container.items.first
        let audio = (detail?.media ?? []).flatMap { $0.part ?? [] }.flatMap { $0.streams ?? [] }
            .first { $0.streamType == 2 }
        return LoudnessRamps(startRamp: audio?.startRamp, endRamp: audio?.endRamp)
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
        let detail = try await http.decode(
            PlexResponse<PlexPlaylistDTO>.self, from: http.request(.get, url, token: token))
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
            let page = try await http.decode(PlexResponse<DTO>.self, from: http.request(.get, url, token: token))
                .container
            items += page.items
            let total = page.totalSize ?? items.count
            if page.items.isEmpty || items.count >= total || items.count >= (limit ?? .max) {
                return (items, total)
            }
        }
    }
}
