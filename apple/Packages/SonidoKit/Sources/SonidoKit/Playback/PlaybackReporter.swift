import Foundation

public enum PlaybackReportState: String, Sendable {
    case playing, paused, stopped
}

/// Where progress reports go. `PlexClient` is the real one.
public protocol PlaybackReportSink: Sendable {
    func reportTimeline(
        trackID: String, state: PlaybackReportState, elapsed: TimeInterval, duration: TimeInterval
    ) async throws(PlexError)
}

extension PlexClient: PlaybackReportSink {}

/// Keeps Plex's play counts and "Recently Played" in sync: reports on track changes, play/pause,
/// seeks, and every `interval` seconds while playing. Failures are ignored (never blocks playback).
/// Offline nothing is sent; a track played through (`playedThreshold` of it or more) is queued
/// in `scrobbles` instead, as is one whose last report found the server gone.
@MainActor
public final class PlaybackReporter {
    /// How much of a track counts as a play.
    public static let playedThreshold = 0.9

    private let sink: any PlaybackReportSink
    private let scrobbles: (any ScrobbleQueue)?
    private let isOnline: @MainActor () -> Bool
    private let interval: TimeInterval
    private let now: () -> Date
    private var current: Track?
    private var isPlaying = false
    private var elapsed: TimeInterval = 0
    private var lastReport = Date.distantPast
    /// Sends are chained so reports reach Plex in order.
    private var lastSend: Task<Void, Never>?

    public init(
        sink: any PlaybackReportSink, scrobbles: (any ScrobbleQueue)? = nil,
        isOnline: @escaping @MainActor () -> Bool = { true }, interval: TimeInterval = 10,
        now: @escaping () -> Date = Date.init
    ) {
        self.sink = sink
        self.scrobbles = scrobbles
        self.isOnline = isOnline
        self.interval = interval
        self.now = now
    }

    /// Subscribes to `engine`'s events.
    public func attach(to engine: PlaybackEngine) {
        engine.addObserver { [weak self] in self?.handle($0) }
    }

    func handle(_ event: PlaybackEvent) {
        switch event {
        case .trackChanged(let from, let previousElapsed, let to, let outgoingIsPlaying):
            if let from, !outgoingIsPlaying {
                send(from, .stopped, at: previousElapsed, finished: Self.wasPlayed(from, at: previousElapsed))
            }
            current = to
            elapsed = 0
            if let to { send(to, isPlaying ? .playing : .paused, at: 0) }
        case .outgoingPlaybackEnded(let track, let position):
            send(track, .stopped, at: position, finished: Self.wasPlayed(track, at: position))
        case .playbackEnded(let track, let position):
            send(track, .stopped, at: position, finished: Self.wasPlayed(track, at: position))
            elapsed = 0
        case .playStateChanged(let playing):
            isPlaying = playing
            if let current { send(current, playing ? .playing : .paused, at: elapsed) }
        case .seeked(let position):
            elapsed = position
            if let current { send(current, isPlaying ? .playing : .paused, at: position) }
        case .tick(let position):
            elapsed = position
            if let current, isPlaying, now().timeIntervalSince(lastReport) >= interval {
                send(current, .playing, at: position)
            }
        }
    }

    /// Waits for every report sent so far (tests).
    func flush() async { await lastSend?.value }

    static func wasPlayed(_ track: Track, at elapsed: TimeInterval) -> Bool {
        track.duration > 0 && elapsed >= track.duration * playedThreshold
    }

    /// `finished`: the report ends a play that should count, so it's queued if it can't be sent.
    private func send(_ track: Track, _ state: PlaybackReportState, at elapsed: TimeInterval, finished: Bool = false) {
        lastReport = now()
        let sink = sink
        let scrobbles = scrobbles
        let previous = lastSend
        guard isOnline() else {
            guard finished, let scrobbles else { return }
            lastSend = Task {
                await previous?.value
                await scrobbles.scrobble(trackID: track.id)
            }
            return
        }
        lastSend = Task {
            await previous?.value
            do throws(PlexError) {
                try await sink.reportTimeline(
                    trackID: track.id, state: state, elapsed: elapsed, duration: track.duration)
            } catch {
                if error == .unreachable, finished { await scrobbles?.scrobble(trackID: track.id) }
            }
        }
    }
}
