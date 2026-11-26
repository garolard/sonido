import Foundation
import MediaPlayer

/// Lock screen, Control Center, headphone buttons and the Siri Remote: publishes Now Playing
/// info and routes remote commands to the engine. Artwork comes from the app layer
/// (`setArtwork`), since building an `MPMediaItemArtwork` needs a platform image type.
@MainActor
public final class SystemMediaControls {
    private let engine: PlaybackEngine
    private var artwork: (trackID: String, artwork: MPMediaItemArtwork)?

    public init(engine: PlaybackEngine) {
        self.engine = engine
        registerCommands()
        engine.addObserver { [weak self] event in
            if case .tick = event { return }  // the system extrapolates elapsed time from the rate
            self?.update()
        }
    }

    public func setArtwork(_ artwork: MPMediaItemArtwork?, for trackID: String) {
        self.artwork = artwork.map { (trackID, $0) }
        update()
    }

    private func registerCommands() {
        let center = MPRemoteCommandCenter.shared()
        // Handlers are @Sendable: MediaPlayer doesn't promise which thread calls them.
        center.playCommand.addTarget { @Sendable [weak self] _ in self?.run { $0.resume() } ?? .commandFailed }
        center.pauseCommand.addTarget { @Sendable [weak self] _ in self?.run { $0.pause() } ?? .commandFailed }
        center.togglePlayPauseCommand.addTarget { @Sendable [weak self] _ in self?.run { $0.togglePlayPause() } ?? .commandFailed }
        center.nextTrackCommand.addTarget { @Sendable [weak self] _ in self?.run { $0.next() } ?? .commandFailed }
        center.previousTrackCommand.addTarget { @Sendable [weak self] _ in self?.run { $0.previous() } ?? .commandFailed }
        center.changePlaybackPositionCommand.addTarget { @Sendable [weak self] event in
            guard let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else {
                return .commandFailed
            }
            return self?.run { $0.seek(to: position) } ?? .commandFailed
        }
    }

    /// Runs a command on the main actor. Handlers normally arrive on the main thread; if one
    /// doesn't, hop there instead of trapping.
    private nonisolated func run(_ action: @escaping @MainActor @Sendable (PlaybackEngine) -> Void)
        -> MPRemoteCommandHandlerStatus
    {
        guard Thread.isMainThread else {
            Task { @MainActor in self.perform(action) }
            return .success
        }
        return MainActor.assumeIsolated { perform(action) }
    }

    private func perform(_ action: @MainActor (PlaybackEngine) -> Void) -> MPRemoteCommandHandlerStatus {
        guard engine.currentTrack != nil else { return .noActionableNowPlayingItem }
        action(engine)
        return .success
    }

    private func update() {
        let center = MPNowPlayingInfoCenter.default()
        guard let track = engine.currentTrack else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: track.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: engine.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: engine.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyExternalContentIdentifier: track.id,
        ]
        if let artwork, artwork.trackID == track.id {
            info[MPMediaItemPropertyArtwork] = artwork.artwork
        }
        center.nowPlayingInfo = info
        center.playbackState = engine.isPlaying ? .playing : .paused
    }
}
