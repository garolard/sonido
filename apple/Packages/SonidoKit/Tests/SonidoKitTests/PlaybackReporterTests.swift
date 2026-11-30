import Foundation
import Testing

@testable import SonidoKit

actor RecordingSink: PlaybackReportSink {
    struct Report: Equatable {
        let trackID: String
        let state: PlaybackReportState
        let elapsed: TimeInterval
    }
    private(set) var reports: [Report] = []

    func reportTimeline(
        trackID: String, state: PlaybackReportState, elapsed: TimeInterval, duration: TimeInterval
    ) async throws(PlexError) {
        reports.append(Report(trackID: trackID, state: state, elapsed: elapsed))
    }
}

@MainActor
@Suite("Plex playback reporting")
struct PlaybackReporterTests {
    final class Clock { var now = Date(timeIntervalSince1970: 1_000) }

    let sink = RecordingSink()
    let clock = Clock()
    let reporter: PlaybackReporter
    let a = PlayQueueTests.tracks[0]
    let b = PlayQueueTests.tracks[1]

    init() {
        let clock = clock
        reporter = PlaybackReporter(sink: sink, interval: 10, now: { clock.now })
    }

    func reports() async -> [RecordingSink.Report] {
        await reporter.flush()
        return await sink.reports
    }

    @Test func trackChangeStopsOldAndStartsNew() async {
        reporter.handle(.playStateChanged(isPlaying: true))
        reporter.handle(.trackChanged(from: nil, previousElapsed: 0, to: a))
        reporter.handle(.trackChanged(from: a, previousElapsed: 198, to: b))
        #expect(
            await reports() == [
                .init(trackID: "0", state: .playing, elapsed: 0),
                .init(trackID: "0", state: .stopped, elapsed: 198),
                .init(trackID: "1", state: .playing, elapsed: 0),
            ])
    }

    @Test func outgoingCompletionDoesNotResetTheIncomingPosition() async {
        reporter.handle(.trackChanged(from: nil, previousElapsed: 0, to: a))
        reporter.handle(.trackChanged(from: a, previousElapsed: 160, to: b, outgoingIsPlaying: true))
        #expect(await reports().contains { $0.trackID == a.id && $0.state == .stopped } == false)
        reporter.handle(.tick(elapsed: 12))
        reporter.handle(.outgoingPlaybackEnded(track: a, elapsed: 199))
        reporter.handle(.playStateChanged(isPlaying: false))
        #expect(
            Array(await reports().suffix(2)) == [
                .init(trackID: a.id, state: .stopped, elapsed: 199),
                .init(trackID: b.id, state: .paused, elapsed: 12),
            ])
    }

    @Test func seekThatStartsACrossfadeReportsThePositionOnTheOutgoingTrack() async {
        let player = FakeAudioPlayer()
        let engine = PlaybackEngine(player: player) { _ in URL(string: "https://example.test/track") }
        reporter.attach(to: engine)
        engine.play([a, b])
        engine.playerDidChange(isPlaying: true, isBuffering: false)
        player.onSeek = { [weak player] in player?.finishCurrentItem(outgoingIsPlaying: true) }
        engine.seek(to: 198)
        let sent = await reports()
        #expect(sent.contains(.init(trackID: a.id, state: .playing, elapsed: 198)))
        #expect(!sent.contains(.init(trackID: b.id, state: .playing, elapsed: 198)))
        #expect(sent.last == .init(trackID: b.id, state: .playing, elapsed: 0))
        #expect(engine.currentTrack == b)
        #expect(engine.elapsed == 0)
    }

    @Test func ticksAreThrottledToInterval() async {
        reporter.handle(.trackChanged(from: nil, previousElapsed: 0, to: a))
        reporter.handle(.playStateChanged(isPlaying: true))  // report at t=1000
        for second in 1...25 {
            clock.now = Date(timeIntervalSince1970: 1_000 + Double(second))
            reporter.handle(.tick(elapsed: Double(second)))
        }
        let playing = await reports().filter { $0.state == .playing }.map(\.elapsed)
        #expect(playing == [0, 10, 20])
    }

    @Test func noTicksWhilePaused() async {
        reporter.handle(.trackChanged(from: nil, previousElapsed: 0, to: a))
        clock.now = Date(timeIntervalSince1970: 2_000)
        reporter.handle(.tick(elapsed: 50))
        #expect(await reports() == [.init(trackID: "0", state: .paused, elapsed: 0)])
    }

    @Test func pauseAndSeekReportPosition() async {
        reporter.handle(.trackChanged(from: nil, previousElapsed: 0, to: a))
        reporter.handle(.playStateChanged(isPlaying: true))
        reporter.handle(.tick(elapsed: 5))
        reporter.handle(.playStateChanged(isPlaying: false))
        reporter.handle(.seeked(to: 120))
        let tail = Array(await reports().suffix(2))
        #expect(
            tail == [
                .init(trackID: "0", state: .paused, elapsed: 5),
                .init(trackID: "0", state: .paused, elapsed: 120),
            ])
    }
}
