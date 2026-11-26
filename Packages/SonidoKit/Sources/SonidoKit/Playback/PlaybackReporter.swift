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
@MainActor
public final class PlaybackReporter {
    private let sink: any PlaybackReportSink
    private let interval: TimeInterval
    private let now: () -> Date
    private var current: Track?
    private var isPlaying = false
    private var elapsed: TimeInterval = 0
    private var lastReport = Date.distantPast
    /// Sends are chained so reports reach Plex in order.
    private var lastSend: Task<Void, Never>?

    public init(sink: any PlaybackReportSink, interval: TimeInterval = 10, now: @escaping () -> Date = Date.init) {
        self.sink = sink
        self.interval = interval
        self.now = now
    }

    /// Subscribes to `engine`'s events.
    public func attach(to engine: PlaybackEngine) {
        engine.addObserver { [weak self] in self?.handle($0) }
    }

    func handle(_ event: PlaybackEvent) {
        switch event {
        case .trackChanged(let from, let previousElapsed, let to):
            if let from { send(from, .stopped, at: previousElapsed) }
            current = to
            elapsed = 0
            if let to { send(to, isPlaying ? .playing : .paused, at: 0) }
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

    private func send(_ track: Track, _ state: PlaybackReportState, at elapsed: TimeInterval) {
        lastReport = now()
        let sink = sink
        let previous = lastSend
        lastSend = Task {
            await previous?.value
            try? await sink.reportTimeline(trackID: track.id, state: state, elapsed: elapsed, duration: track.duration)
        }
    }
}
