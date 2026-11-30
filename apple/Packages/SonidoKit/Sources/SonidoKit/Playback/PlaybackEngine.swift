import Foundation
import Observation

/// Something that happened in playback, for observers that aren't the UI
/// (lock-screen info, Plex progress reports).
public enum PlaybackEvent: Sendable, Equatable {
    /// The current track changed. `previousElapsed` is how far the old one got.
    case trackChanged(from: Track?, previousElapsed: TimeInterval, to: Track?, outgoingIsPlaying: Bool = false)
    case outgoingPlaybackEnded(track: Track, elapsed: TimeInterval)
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
    /// How the preloaded entry takes over, so a new plan only swaps it when it differs.
    @ObservationIgnored private var preloadedTransition: TrackTransition?
    @ObservationIgnored private var outgoingTrack: Track?
    @ObservationIgnored private let transitionSettings: @MainActor () -> (mode: TransitionMode, crossfade: TimeInterval)
    @ObservationIgnored private let loudness: (@Sendable (Track) async throws -> LoudnessRamps?)?
    /// Loudness analysis per track; a stored nil means the server has none.
    // shortcut: unbounded per-session cache of small structs; bound it if sessions get huge.
    @ObservationIgnored private var rampCache: [Track.ID: LoudnessRamps?] = [:]
    @ObservationIgnored private var rampRequests: Set<Track.ID> = []

    /// `transitionSettings` is read at every preload. `loudness` feeds Smart transitions; a throw
    /// (offline, server error) isn't cached, so it's asked again later.
    public init(
        player: any AudioPlayer,
        transitionSettings: @escaping @MainActor () -> (mode: TransitionMode, crossfade: TimeInterval) = {
            (.off, 0)
        },
        loudness: (@Sendable (Track) async throws -> LoudnessRamps?)? = nil,
        urlForTrack: @escaping (Track) -> URL?
    ) {
        self.player = player
        self.transitionSettings = transitionSettings
        self.loudness = loudness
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

    /// The transition settings changed: the preloaded track takes over the new way.
    public func transitionSettingsChanged() {
        refreshTransition()
    }

    // MARK: Internals

    private func loadCurrent(autoplay: Bool, previous: Track?, previousElapsed: TimeInterval) {
        elapsed = 0
        if let track = currentTrack, let url = urlForTrack(track) {
            let next = preparedNext()
            player.load(current: url, next: next.url, transition: next.transition, autoplay: autoplay)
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

    /// What plays next and how it takes over, remembered so later changes only swap it when needed.
    private func preparedNext() -> (url: URL?, transition: TrackTransition?) {
        let next = queue.upcoming(entries: 1).first
        preloadedEntryID = next?.id
        let url = next.flatMap { urlForTrack($0.track) }
        preloadedTransition = url == nil ? nil : next.flatMap { transition(to: $0.track) }
        return (url, preloadedTransition)
    }

    private func preloadNext() {
        guard currentTrack != nil else { return }
        let next = preparedNext()
        player.replaceNext(next.url, transition: next.transition)
    }

    /// `fetching: false` after a fetch, so a failing one (offline) isn't retried in a loop.
    private func transition(to next: Track, fetching: Bool = true) -> TrackTransition? {
        guard let current = currentTrack else { return nil }
        let settings = transitionSettings()
        if settings.mode == .smart, fetching { fetchRamps(for: [current, next]) }
        return TransitionPlanner.transition(
            mode: settings.mode, crossfade: settings.crossfade, from: current, to: next,
            rampsFrom: rampCache[current.id] ?? nil, rampsTo: rampCache[next.id] ?? nil)
    }

    /// Asks for the loudness analysis Smart transitions need, then replans the preloaded one.
    private func fetchRamps(for tracks: [Track]) {
        guard let loudness else { return }
        let missing = tracks.filter { rampCache[$0.id] == nil && !rampRequests.contains($0.id) }
        guard !missing.isEmpty else { return }
        rampRequests.formUnion(missing.map(\.id))
        Task { [weak self] in
            for track in missing {
                let ramps: LoudnessRamps??
                do { ramps = .some(try await loudness(track)) } catch { ramps = nil }
                guard let self else { return }
                rampRequests.remove(track.id)
                if let ramps { rampCache.updateValue(ramps, forKey: track.id) }
            }
            self?.refreshTransition(fetching: false)
        }
    }

    /// Replans how the preloaded entry takes over; swaps it only if the plan changed.
    private func refreshTransition(fetching: Bool = true) {
        guard currentTrack != nil, let next = queue.upcoming(entries: 1).first, next.id == preloadedEntryID,
            let url = urlForTrack(next.track)
        else { return }
        let planned = transition(to: next.track, fetching: fetching)
        guard planned != preloadedTransition else { return }
        preloadedTransition = planned
        player.replaceNext(url, transition: planned)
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
            preloadedTransition = nil
            player.load(current: url, next: nil, transition: nil, autoplay: false)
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
    public func playerDidAdvanceToNext(outgoingIsPlaying: Bool) {
        let previous = currentTrack
        let previousElapsed = elapsed
        if outgoingIsPlaying { outgoingTrack = previous }
        queue.advanceAfterFinish()
        elapsed = 0
        emit(
            .trackChanged(
                from: previous, previousElapsed: previousElapsed, to: currentTrack, outgoingIsPlaying: outgoingIsPlaying
            ))
        preloadNext()
    }

    public func playerDidFinishOutgoingItem(elapsed: TimeInterval) {
        guard let track = outgoingTrack else { return }
        outgoingTrack = nil
        emit(.outgoingPlaybackEnded(track: track, elapsed: elapsed))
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
