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
    let library: LibraryStore
    /// The playing track's lyrics, fetched on track change.
    let lyrics: LyricsStore
    let engine: PlaybackEngine
    let artwork: ArtworkLoader
    let palettes: PaletteStore
    /// Offline downloads; nil where they don't exist (tvOS).
    let downloads: DownloadStore?
    /// The room, following the playing track.
    let ambient: AmbientTint
    private let reporter: PlaybackReporter
    private let mediaControls: SystemMediaControls
    private let nowPlayingArtwork: NowPlayingArtworkBridge
    private let audioSession: AudioSessionController

    init(server: ServerConnection, client: PlexClient, settings: AppSettings, downloader: BackgroundDownloader?) {
        self.server = server
        self.client = client
        favorites = FavoritesStore(library: client)
        search = SearchStore(library: client, recents: RecentSearches())
        library = LibraryStore(library: client)
        let lyricsChain = FallbackLyricsService(
            plex: client,
            lrclib: LRCLIBClient(
                configuration: .init(appID: Bundle.main.object(forInfoDictionaryKey: "LRCLIBAppID") as? String)),
            cache: LRCLIBCache(), server: server.machineIdentifier)
        let downloads = downloader.map { downloader in
            DownloadStore(
                engine: DownloadEngine(directory: DownloadEngine.defaultDirectory(server: server.machineIdentifier)),
                transport: downloader, extras: PlexDownloadExtras(client: client, lyrics: lyricsChain),
                allowsCellular: { settings.downloadsOverCellular }
            ) { client.downloadRequest(for: $0) }
        }
        self.downloads = downloads
        lyrics = LyricsStore(
            service: downloads.map { DownloadedLyricsService(downloads: $0, fallback: lyricsChain) } ?? lyricsChain)
        // Downloaded tracks play from the device, everything else streams.
        engine = PlaybackEngine(player: AVQueueAudioPlayer()) { downloads?.localURL(for: $0) ?? client.streamURL(for: $0) }
        artwork = ArtworkLoader {
            downloads?.artworkFile(path: $0, size: $1) ?? client.artworkURL(path: $0, size: $1)
        }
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
