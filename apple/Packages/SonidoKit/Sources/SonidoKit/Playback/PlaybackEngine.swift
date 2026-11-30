import Foundation
import Observation

/// Something that happened in playback, for observers that aren't the UI
/// (lock-screen info, Plex progress reports).
public enum PlaybackEvent: Sendable, Equatable {
    /// The current track changed. `previousElapsed` is how far the old one got.
    case trackChanged(from: Track?, previousElapsed: TimeInterval, to: Track?)
    case playbackEnded(track: Track, elapsed: TimeInterval)
    case playStateChanged(isPlaying: Bool)
    case seeked(to: TimeInterval)
    /// Periodic position update (~every 0.5 s while playing).
    case tick(elapsed: TimeInterval)
}

/// Plays a `PlayQueue` through an `AudioPlayer`. All the UI reads state from here.
@Observable
@MainActor
public final class PlaybackEngine {
    public private(set) var queue = PlayQueue()
    public private(set) var isPlaying = false
    public private(set) var isBuffering = false
    public private(set) var elapsed: TimeInterval = 0

    public var currentTrack: Track? { queue.current }
    public var duration: TimeInterval { currentTrack?.duration ?? 0 }
    public var repeatMode: RepeatMode { queue.repeatMode }
    public var isShuffled: Bool { queue.isShuffled }
    /// Where the queue came from, for "Playing from …" (nil for a lone track).
    public var sourceTitle: String? { queue.sourceTitle }
    /// The exact playback position now, read from the player (lyrics read it every frame).
    public var currentTime: TimeInterval { currentTrack == nil ? 0 : player.currentTime }
    /// What plays after the current track, in order (Up Next).
    public var upNext: [QueueEntry] { queue.upcomingEntries }

    @ObservationIgnored private let player: any AudioPlayer
    @ObservationIgnored private let urlForTrack: (Track) -> URL?
    @ObservationIgnored private var observers: [(PlaybackEvent) -> Void] = []
    /// Tracks that failed in a row; stops skipping when the whole queue is unplayable.
    @ObservationIgnored private var consecutiveFailures = 0
    /// Set when every track failed: further failures are ignored until the user acts,
    /// so a paused, unplayable item can't restart the skipping loop.
    @ObservationIgnored private var gaveUp = false
    /// The entry the player has preloaded as next, so edits only swap it when it changes.
    @ObservationIgnored private var preloadedEntryID: UUID?

    public init(player: any AudioPlayer, urlForTrack: @escaping (Track) -> URL?) {
        self.player = player
        self.urlForTrack = urlForTrack
        player.delegate = self
    }

    public func addObserver(_ observer: @escaping (PlaybackEvent) -> Void) {
        observers.append(observer)
    }

    // MARK: Commands

    /// Starts `tracks` at `index` (the tapped track), optionally shuffled. `source` names the list
    /// ("Favorites", a playlist…) for "Playing from …" and Up Next.
    public func play(_ tracks: [Track], at index: Int? = nil, shuffled: Bool = false, from source: String? = nil) {
        resetFailures()
        let previous = currentTrack
        let previousElapsed = elapsed
        queue.start(tracks, at: index, shuffled: shuffled, from: source)
        loadCurrent(autoplay: true, previous: previous, previousElapsed: previousElapsed)
    }

    // MARK: Up Next

    /// Plays `tracks` right after the current one. With nothing playing, plays them now.
    public func playNext(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        guard currentTrack != nil else { return play(tracks) }
        queue.playNext(tracks)
        preloadIfChanged()
    }

    /// Adds `tracks` at the end of the queue. With nothing playing, plays them now.
    public func addToQueue(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        guard currentTrack != nil else { return play(tracks) }
        queue.addToQueue(tracks)
        preloadIfChanged()
    }

    /// Offsets are within `upNext`.
    public func moveUpNext(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        queue.moveUpcoming(fromOffsets: offsets, toOffset: destination)
        preloadIfChanged()
    }

    /// Offsets are within `upNext`.
    public func removeUpNext(atOffsets offsets: IndexSet) {
        queue.removeUpcoming(atOffsets: offsets)
        preloadIfChanged()
    }

    public func clearUpNext() {
        queue.clearUpcoming()
        preloadIfChanged()
    }

    /// Plays the entry at `offset` in `upNext`.
    public func jump(toUpNext offset: Int) {
        guard let position = queue.position else { return }
        jump(to: position + 1 + offset)
    }

    public func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    public func resume() {
        guard currentTrack != nil else { return }
        player.play()
    }

    public func pause() {
        player.pause()
    }

    public func next() {
        resetFailures()
        skipForward()
    }

    private func skipForward() {
        let previous = currentTrack
        let previousElapsed = elapsed
        if queue.next() != nil {
            loadCurrent(autoplay: true, previous: previous, previousElapsed: previousElapsed)
        } else {
            stopAtStartOfCurrent()
        }
    }

    public func previous() {
        resetFailures()
        let previous = currentTrack
        let previousElapsed = elapsed
        switch queue.previous(elapsed: elapsed) {
        case .restart: seek(to: 0)
        case .play: loadCurrent(autoplay: true, previous: previous, previousElapsed: previousElapsed)
        }
    }

    /// Plays the track at `index` in play order.
    public func jump(to index: Int) {
        resetFailures()
        let previous = currentTrack
        let previousElapsed = elapsed
        guard queue.jump(to: index) != nil else { return }
        loadCurrent(autoplay: true, previous: previous, previousElapsed: previousElapsed)
    }

    public func seek(to seconds: TimeInterval) {
        let target = min(max(0, seconds), duration)
        elapsed = target
        player.seek(to: target)
        emit(.seeked(to: target))
    }

    public func toggleShuffle() {
        queue.toggleShuffle()
        preloadNext()
    }

    public func cycleRepeat() {
        queue.cycleRepeat()
        preloadNext()
    }

    // MARK: Internals

    private func loadCurrent(autoplay: Bool, previous: Track?, previousElapsed: TimeInterval) {
        elapsed = 0
        if let track = currentTrack, let url = urlForTrack(track) {
            player.load(current: url, next: nextURL(), autoplay: autoplay)
        } else if currentTrack != nil {
            // No playable file for this track: treat it as a failure and move on.
            emit(.trackChanged(from: previous, previousElapsed: previousElapsed, to: currentTrack))
            playerDidFailCurrentItem()
            return
        } else {
            player.pause()
        }
        emit(.trackChanged(from: previous, previousElapsed: previousElapsed, to: currentTrack))
    }

    private func nextURL() -> URL? {
        let next = queue.upcoming(entries: 1).first
        preloadedEntryID = next?.id
        return next.flatMap { urlForTrack($0.track) }
    }

    private func preloadNext() {
        guard currentTrack != nil else { return }
        player.replaceNext(nextURL())
    }

    /// After an Up Next edit: swap the preloaded item only if what plays next changed, so gapless
    /// playback isn't disturbed by edits further down the queue.
    private func preloadIfChanged() {
        guard queue.upcoming(entries: 1).first?.id != preloadedEntryID else { return }
        preloadNext()
    }

    /// End of queue: stay on the last track, paused at the start, ready to play again.
    private func stopAtStartOfCurrent() {
        if let track = currentTrack { emit(.playbackEnded(track: track, elapsed: elapsed)) }
        elapsed = 0
        if let track = currentTrack, let url = urlForTrack(track) {
            preloadedEntryID = nil
            player.load(current: url, next: nil, autoplay: false)
        }
        isPlaying = false
        emit(.playStateChanged(isPlaying: false))
    }

    private func resetFailures() {
        consecutiveFailures = 0
        gaveUp = false
    }

    private func emit(_ event: PlaybackEvent) {
        for observer in observers { observer(event) }
    }
}

extension PlaybackEngine: AudioPlayerDelegate {
    public func playerDidAdvanceToNext() {
        let previous = currentTrack
        let previousElapsed = elapsed
        queue.advanceAfterFinish()
        elapsed = 0
        emit(.trackChanged(from: previous, previousElapsed: previousElapsed, to: currentTrack))
        preloadNext()
    }

    public func playerDidFinishQueue() {
        let previous = currentTrack
        let previousElapsed = elapsed
        if queue.advanceAfterFinish() != nil {
            // Shouldn't happen (the next item was preloaded), but recover by loading it.
            loadCurrent(autoplay: true, previous: previous, previousElapsed: previousElapsed)
        } else {
            stopAtStartOfCurrent()
        }
    }

    public func playerDidUpdate(elapsed: TimeInterval) {
        self.elapsed = min(elapsed, max(duration, elapsed))
        emit(.tick(elapsed: elapsed))
    }

    public func playerDidChange(isPlaying: Bool, isBuffering: Bool) {
        self.isBuffering = isBuffering
        if isPlaying && !isBuffering { consecutiveFailures = 0 }  // audio is actually coming out
        guard isPlaying != self.isPlaying else { return }
        self.isPlaying = isPlaying
        emit(.playStateChanged(isPlaying: isPlaying))
    }

    public func playerDidFailCurrentItem() {
        guard !gaveUp else { return }
        consecutiveFailures += 1
        guard consecutiveFailures < max(queue.tracks.count, 1) else {
            gaveUp = true
            stopAtStartOfCurrent()
            return
        }
        skipForward()
    }
}
