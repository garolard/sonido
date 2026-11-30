import Foundation
import SonidoDesign
import SonidoKit

/// Everything that exists while signed in to a server. Built once per connection.
@MainActor
final class LibrarySession {
    let server: ServerConnection
    /// The music library chosen in setup.
    let section: MusicSection
    let client: PlexClient
    let favorites: FavoritesStore
    let search: SearchStore
    let library: LibraryStore
    /// The playing track's lyrics, fetched on track change.
    let lyrics: LyricsStore
    let engine: PlaybackEngine
    let artwork: ArtworkLoader
    let palettes: PaletteStore
    /// Offline downloads; nil where they don't exist (tvOS).
    let downloads: DownloadStore?
    /// Whether the server answers; nil where there's no offline mode (tvOS: always online).
    let connectivity: Connectivity?
    /// Hearts and plays made offline, sent when the server is back.
    private let pending: PendingActions?
    /// Plex or the downloads, following `connectivity`.
    private let routing: RoutingLibrary?
    /// The room, following the playing track.
    let ambient: AmbientTint
    private let reporter: PlaybackReporter
    private let mediaControls: SystemMediaControls
    private let nowPlayingArtwork: NowPlayingArtworkBridge
    private let audioSession: AudioSessionController

    /// `startsOffline`: the server didn't answer at launch, but there are downloads to play.
    /// `reconnect` finds the server again (the saved address, else plex.tv), or nil.
    init(
        server: ServerConnection, section: MusicSection, client: PlexClient, settings: AppSettings,
        downloader: BackgroundDownloader?,
        startsOffline: Bool = false, reconnect: @escaping @Sendable () async -> ServerConnection? = { nil }
    ) {
        self.server = server
        self.section = section
        self.client = client
        let downloadEngine = downloader.map { _ in
            DownloadEngine(directory: DownloadEngine.defaultDirectory(server: server.machineIdentifier))
        }
        let pending = downloader.map { _ in
            PendingActions(file: PendingActions.defaultFile(server: server.machineIdentifier))
        }
        let connectivity = downloader.map { _ in
            Connectivity(isOnline: !startsOffline) {
                // The saved address, else wherever plex.tv says the server is now.
                guard let found = await reconnect() else { return false }
                if found.baseURL != client.baseURL { client.move(to: found.baseURL) }
                return true
            }
        }
        let routing = zip(downloadEngine, pending).map { engine, pending in
            RoutingLibrary(
                online: client, offline: OfflineLibrary(engine: engine, pending: pending), isOnline: !startsOffline
            ) {
                Task { @MainActor in connectivity?.serverUnreachable() }
            }
        }
        self.pending = pending
        self.connectivity = connectivity
        self.routing = routing
        let library: any LibraryService = routing ?? client
        favorites = FavoritesStore(library: library, section: section)
        search = SearchStore(library: library, section: section, recents: RecentSearches())
        self.library = LibraryStore(library: library, section: section)
        // Read when a lookup happens, so the Settings switch applies from the next track on.
        let lrclibEnabled: @Sendable () async -> Bool = { await MainActor.run { settings.lrclibEnabled } }
        let lyricsChain = FallbackLyricsService(
            plex: client,
            lrclib: LRCLIBClient(
                configuration: .init(appID: Bundle.main.object(forInfoDictionaryKey: "LRCLIBAppID") as? String)),
            cache: LRCLIBCache(), server: server.machineIdentifier, lrclibEnabled: lrclibEnabled)
        let downloads = zip(downloader, downloadEngine).map { downloader, engine in
            DownloadStore(
                engine: engine, transport: downloader, extras: PlexDownloadExtras(client: client, lyrics: lyricsChain),
                allowsCellular: { settings.downloadsOverCellular }
            ) { client.downloadRequest(for: $0) }
        }
        self.downloads = downloads
        downloads?.followsCollections = !startsOffline
        lyrics = LyricsStore(
            service: downloads.map {
                DownloadedLyricsService(downloads: $0, fallback: lyricsChain, lrclibEnabled: lrclibEnabled)
            } ?? lyricsChain)
        // Downloaded tracks play from the device, everything else streams; offline, tracks that
        // aren't downloaded are skipped.
        engine = PlaybackEngine(
            player: AVQueueAudioPlayer(),
            transitionSettings: { (settings.transitionMode, settings.crossfadeDuration) },
            loudness: { track in
                // Offline there's no analysis to fetch: throwing isn't cached, so it's asked again later.
                guard routing?.isOnline != false else { throw PlexError.unreachable }
                return try await client.loudnessRamps(for: track)
            }
        ) { track in
            downloads?.localURL(for: track) ?? (routing?.isOnline == false ? nil : client.streamURL(for: track))
        }
        artwork = ArtworkLoader {
            downloads?.artworkFile(path: $0, size: $1) ?? client.artworkURL(path: $0, size: $1)
        }
        palettes = PaletteStore(artwork: artwork)
        ambient = AmbientTint(store: palettes)
        reporter = PlaybackReporter(sink: client, scrobbles: pending, isOnline: { routing?.isOnline ?? true })
        reporter.attach(to: engine)
        mediaControls = SystemMediaControls(engine: engine)
        nowPlayingArtwork = NowPlayingArtworkBridge(engine: engine, artwork: artwork, controls: mediaControls)
        audioSession = AudioSessionController(engine: engine)
        connectivity?.addObserver { [weak self] isOnline in self?.connectionChanged(isOnline) }
        connectivity?.start()
    }

    /// The server came or went. Playback carries on either way: only the library's source
    /// changes. Back online, what was done offline goes to Plex before the lists reload, so
    /// they show it.
    private func connectionChanged(_ isOnline: Bool) {
        routing?.setOnline(isOnline)
        downloads?.followsCollections = isOnline
        let client = client
        Task {
            if isOnline {
                await pending?.flush(to: client)
                await downloads?.resume()
            }
            await favorites.refresh()
            await library.refresh()
        }
    }

    /// The app came to the front: offline, look for the server now rather than at the next retry.
    func becameActive() async {
        if connectivity?.isOnline == false { await connectivity?.check() }
    }

    func tearDown(keepingDownloads: Bool = false) {
        downloads?.stop(cancelTransfers: !keepingDownloads)
        connectivity?.stop()
        engine.pause()
        mediaControls.stop()
    }
}

/// Both values, or nil.
private func zip<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a, let b else { return nil }
    return (a, b)
}
