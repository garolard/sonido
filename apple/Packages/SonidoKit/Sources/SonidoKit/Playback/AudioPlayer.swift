import Foundation

/// What the engine needs from an audio player: one current item plus one preloaded next item
/// (that's what makes track changes gapless). The real one wraps AVQueuePlayer; tests use a fake.
@MainActor
public protocol AudioPlayer: AnyObject {
    var delegate: (any AudioPlayerDelegate)? { get set }
    /// Replaces everything: `current` starts (or waits paused), `next` is preloaded behind it.
    /// `transition` says how `next` takes over (nil: gapless).
    func load(current: URL, next: URL?, transition: TrackTransition?, autoplay: Bool)
    /// Swaps the preloaded item (and its transition) without touching the one playing.
    func replaceNext(_ url: URL?, transition: TrackTransition?)
    func play()
    func pause()
    func seek(to seconds: TimeInterval)
    /// Exact position of the current item right now (the delegate's updates come every 0.5 s,
    /// too coarse for word-by-word lyrics).
    var currentTime: TimeInterval { get }
}

@MainActor
public protocol AudioPlayerDelegate: AnyObject {
    /// The preloaded item took over: the current one ended, or a crossfade into it began.
    func playerDidAdvanceToNext(outgoingIsPlaying: Bool)
    /// The overlapping outgoing item stopped, naturally or because playback was interrupted.
    func playerDidFinishOutgoingItem(elapsed: TimeInterval)
    /// The current item ended with nothing preloaded.
    func playerDidFinishQueue()
    func playerDidUpdate(elapsed: TimeInterval)
    func playerDidChange(isPlaying: Bool, isBuffering: Bool)
    /// The current item can't be played (bad URL, server error, unsupported file).
    func playerDidFailCurrentItem()
}
