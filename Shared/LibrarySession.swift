import Foundation
import SonidoKit

/// Everything that exists while signed in to a server. Built once per connection.
@MainActor
final class LibrarySession {
    let server: ServerConnection
    let client: PlexClient
    let favorites: FavoritesStore
    let engine: PlaybackEngine
    let artwork: ArtworkLoader
    private let reporter: PlaybackReporter
    private let mediaControls: SystemMediaControls
    private let nowPlayingArtwork: NowPlayingArtworkBridge
    private let audioSession: AudioSessionController

    init(server: ServerConnection, client: PlexClient) {
        self.server = server
        self.client = client
        favorites = FavoritesStore(library: client)
        engine = PlaybackEngine(player: AVQueueAudioPlayer()) { client.streamURL(for: $0) }
        artwork = ArtworkLoader { client.artworkURL(path: $0, size: $1) }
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
