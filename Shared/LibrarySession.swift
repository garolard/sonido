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
        library = LibraryStore(library: client)
        lyrics = LyricsStore(
            service: FallbackLyricsService(
                plex: client,
                lrclib: LRCLIBClient(
                    configuration: .init(appID: Bundle.main.object(forInfoDictionaryKey: "LRCLIBAppID") as? String)),
                cache: LRCLIBCache(), server: server.machineIdentifier))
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
