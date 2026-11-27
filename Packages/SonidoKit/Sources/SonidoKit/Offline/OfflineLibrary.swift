import Foundation

extension MusicSection {
    /// Stands in for the library while offline (the real one may never have been loaded).
    /// `RoutingLibrary` swaps it for the real one when the server is back.
    public static let offline = MusicSection(id: "offline", title: "Downloads")
}

/// The library as far as the device knows it: what's downloaded, from the download manifest.
/// Favorites are the downloaded favorites (with hearts made offline applied), Library is the
/// pinned playlists and albums, and search looks through downloaded tracks. Artists aren't kept.
/// Hearts go to `PendingActions`, to be sent when the server is back.
public struct OfflineLibrary: LibraryService {
    private let manifest: @Sendable () async -> DownloadManifest
    private let pending: PendingActions

    public init(manifest: @escaping @Sendable () async -> DownloadManifest, pending: PendingActions) {
        self.manifest = manifest
        self.pending = pending
    }

    public init(engine: DownloadEngine, pending: PendingActions) {
        self.init(manifest: { await engine.snapshot }, pending: pending)
    }

    public func musicSections() async throws(PlexError) -> [MusicSection] {
        [.offline]
    }

    /// Downloaded favorites, hearts made offline first (newest first), unhearted ones left out.
    public func favorites(in section: MusicSection) async throws(PlexError) -> [Track] {
        let manifest = await manifest()
        let hearts = await pending.hearts
        let unhearted = Set(hearts.filter { !$0.isFavorite }.map(\.trackID))
        let hearted = hearts.filter(\.isFavorite).reversed().map(\.trackID)
        let pinned = manifest.collection(.favorites)?.trackIDs ?? []
        return (hearted + pinned).uniqued()
            .filter { !unhearted.contains($0) }
            .compactMap { manifest.entries[$0] }
            .filter(\.isDownloaded)
            .map { entry in
                var track = entry.track
                track.isFavorite = true
                return track
            }
    }

    public func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError) {
        await pending.setFavorite(isFavorite, trackID: trackID)
    }

    /// Every word of `query` in a downloaded track's title, artist or album (ignoring case and
    /// accents); pinned playlists and albums by title.
    public func search(_ query: String, in section: MusicSection, limit: Int) async throws(PlexError) -> SearchResults {
        let words = Self.fold(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return .empty }
        let manifest = await manifest()
        func matches(_ text: String) -> Bool {
            let folded = Self.fold(text)
            return words.allSatisfy { folded.contains($0) }
        }
        let tracks = Self.downloadedTracks(manifest).filter { matches("\($0.title) \($0.artist) \($0.album)") }
        return SearchResults(
            tracks: Array(tracks.prefix(limit)),
            playlists: Array(Self.playlists(manifest).filter { matches($0.title) }.prefix(limit)),
            artists: [],
            albums: Array(Self.albums(manifest).filter { matches("\($0.title) \($0.artist)") }.prefix(limit)))
    }

    public func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track] {
        let name = Self.fold(artist.title)
        return Self.downloadedTracks(await manifest()).filter { Self.fold($0.artist) == name }
    }

    /// A pinned album's tracks (also those not downloaded yet: the screen dims them), else the
    /// downloaded tracks from an album of that title.
    public func tracks(ofAlbum album: Album) async throws(PlexError) -> [Track] {
        let manifest = await manifest()
        if let collection = manifest.collection(.album(id: album.id)) {
            return Self.tracks(of: collection, in: manifest)
        }
        let title = Self.fold(album.title)
        return Self.downloadedTracks(manifest).filter { Self.fold($0.album) == title }
    }

    public func playlists() async throws(PlexError) -> [Playlist] {
        Self.playlists(await manifest())
    }

    public func tracks(ofPlaylist playlist: Playlist) async throws(PlexError) -> [Track] {
        let manifest = await manifest()
        return manifest.collection(.playlist(id: playlist.id)).map { Self.tracks(of: $0, in: manifest) } ?? []
    }

    /// Downloaded tracks, in pin order (there are no added dates or play counts offline), or by title.
    public func tracks(in section: MusicSection, sort: TrackSort, limit: Int?) async throws(PlexError)
        -> CatalogPage<Track>
    {
        var tracks = Self.downloadedTracks(await manifest())
        if sort == .title { tracks.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
        return CatalogPage(items: limit.map { Array(tracks.prefix($0)) } ?? tracks, total: tracks.count)
    }

    /// Artist records aren't kept offline.
    public func artists(in section: MusicSection, sort: ArtistSort, limit: Int?) async throws(PlexError)
        -> CatalogPage<Artist>
    {
        CatalogPage(items: [], total: 0)
    }

    public func albums(in section: MusicSection, sort: AlbumSort, limit: Int?) async throws(PlexError)
        -> CatalogPage<Album>
    {
        var albums = Self.albums(await manifest())
        if sort == .title { albums.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
        return CatalogPage(items: limit.map { Array(albums.prefix($0)) } ?? albums, total: albums.count)
    }

    // MARK: Reading the manifest

    /// Every downloaded track, each once, in pin order.
    static func downloadedTracks(_ manifest: DownloadManifest) -> [Track] {
        manifest.collections.flatMap(\.trackIDs).uniqued()
            .compactMap { manifest.entries[$0] }
            .filter(\.isDownloaded)
            .map(\.track)
    }

    private static func tracks(of collection: DownloadManifest.Collection, in manifest: DownloadManifest) -> [Track] {
        collection.trackIDs.compactMap { manifest.entries[$0]?.track }
    }

    private static func playlists(_ manifest: DownloadManifest) -> [Playlist] {
        manifest.collections.compactMap { collection in
            guard case .playlist(let id) = collection.pin else { return nil }
            let tracks = Self.tracks(of: collection, in: manifest)
            return Playlist(
                id: id, title: collection.title, isSmart: false, trackCount: tracks.count,
                duration: tracks.reduce(0) { $0 + $1.duration }, artworkPath: collection.artworkPath)
        }
    }

    private static func albums(_ manifest: DownloadManifest) -> [Album] {
        manifest.collections.compactMap { collection in
            guard case .album(let id) = collection.pin else { return nil }
            let artist = Self.tracks(of: collection, in: manifest).first?.artist ?? ""
            return Album(id: id, title: collection.title, artist: artist, year: nil, artworkPath: collection.artworkPath)
        }
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
