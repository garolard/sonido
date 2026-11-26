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
        var tracks: [Track] = []
        while true {
            let url = try baseURL.plexURL(
                path: "/library/sections/\(section.id)/all",
                query: [
                    URLQueryItem(name: "type", value: "10"),
                    URLQueryItem(name: "userRating>>", value: String(Int(favoriteRatingThreshold))),
                    URLQueryItem(name: "sort", value: "lastRatedAt:desc"),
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
}
