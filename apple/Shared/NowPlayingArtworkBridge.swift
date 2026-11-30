import MediaPlayer
import SonidoKit
import UIKit

/// Puts the current track's artwork on the lock screen / Control Center / Apple TV
/// Now Playing. Lives in the app layer because MPMediaItemArtwork needs a UIImage.
@MainActor
final class NowPlayingArtworkBridge {
    private let artwork: ArtworkLoader
    private let controls: SystemMediaControls
    private var loadTask: Task<Void, Never>?

    init(engine: PlaybackEngine, artwork: ArtworkLoader, controls: SystemMediaControls) {
        self.artwork = artwork
        self.controls = controls
        engine.addObserver { [weak self] event in
            if case .trackChanged(_, _, let track, _) = event { self?.load(for: track) }
        }
    }

    private func load(for track: Track?) {
        loadTask?.cancel()
        guard let track else { return }
        loadTask = Task { [artwork, controls] in
            guard let cgImage = await artwork.image(path: track.artworkPath, size: .medium), !Task.isCancelled else {
                return
            }
            controls.setArtwork(Self.makeArtwork(UIImage(cgImage: cgImage)), for: track.id)
        }
    }

    /// MediaPlayer calls the request handler on a background thread, so it must not inherit
    /// main-actor isolation (Swift 6 traps when an isolated closure runs off the main thread).
    private nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }
}
