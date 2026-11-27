import Foundation

/// What the engine needs from an audio player: one current item plus one preloaded next item
/// (that's what makes track changes gapless). The real one wraps AVQueuePlayer; tests use a fake.
@MainActor
public protocol AudioPlayer: AnyObject {
    var delegate: (any AudioPlayerDelegate)? { get set }
    /// Replaces everything: `current` starts (or waits paused), `next` is preloaded behind it.
    func load(current: URL, next: URL?, autoplay: Bool)
    /// Swaps the preloaded item without touching the one playing.
    func replaceNext(_ url: URL?)
    func play()
    func pause()
    func seek(to seconds: TimeInterval)
    /// Exact position of the current item right now (the delegate's updates come every 0.5 s,
    /// too coarse for word-by-word lyrics).
    var currentTime: TimeInterval { get }
}

@MainActor
public protocol AudioPlayerDelegate: AnyObject {
    /// The current item ended and the preloaded one is now playing.
    func playerDidAdvanceToNext()
    /// The current item ended with nothing preloaded.
    func playerDidFinishQueue()
    func playerDidUpdate(elapsed: TimeInterval)
    func playerDidChange(isPlaying: Bool, isBuffering: Bool)
    /// The current item can't be played (bad URL, server error, unsupported file).
    func playerDidFailCurrentItem()
}
