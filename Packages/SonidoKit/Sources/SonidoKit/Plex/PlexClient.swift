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
