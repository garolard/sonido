import Foundation
import Testing

@testable import SonidoKit

@Suite("TrackTransition planner")
struct TransitionPlannerTests {
    static func track(
        _ id: String, album: String? = "a1", number: Int? = nil, disc: Int? = 1, duration: TimeInterval = 200
    ) -> Track {
        Track(
            id: id, title: id, artist: "A", album: "B", duration: duration, artworkPath: nil, streamPath: "/\(id)",
            isFavorite: false, albumID: album, trackNumber: number, discNumber: disc)
    }

    /// Quiet for 3 s at the start and 5 s at the end.
    static let ramps = LoudnessRamps(startRamp: "-40.00 0.00;-10.00 3.00;", endRamp: "-40.00 0.10;-10.00 5.00;")

    func plan(
        _ mode: TransitionMode, crossfade: TimeInterval = 6, _ current: Track, _ next: Track?,
        ramps: (LoudnessRamps?, LoudnessRamps?) = (nil, nil)
    ) -> TrackTransition? {
        TransitionPlanner.transition(
            mode: mode, crossfade: crossfade, from: current, to: next, rampsFrom: ramps.0, rampsTo: ramps.1)
    }

    @Test func offIsGapless() {
        #expect(plan(.off, Self.track("1"), Self.track("2")) == nil)
    }

    @Test func nothingNextIsGapless() {
        #expect(plan(.crossfade, Self.track("1"), nil) == nil)
    }

    @Test func crossfadeUsesThePickedDuration() {
        #expect(plan(.crossfade, crossfade: 8, Self.track("1", number: 1), Self.track("2", number: 2)) == .init(overlap: 8))
    }

    @Test func crossfadeIsCappedAtHalfTheShorterTrack() {
        #expect(plan(.crossfade, crossfade: 12, Self.track("1"), Self.track("2", duration: 10)) == .init(overlap: 5))
    }

    @Test func smartKeepsAnAlbumInOrderGapless() {
        #expect(plan(.smart, Self.track("1", number: 3), Self.track("2", number: 4)) == nil)
        // First track of the next disc.
        #expect(plan(.smart, Self.track("1", number: 12), Self.track("2", number: 1, disc: 2)) == nil)
    }

    @Test func smartCrossfadesOutOfOrderOrAcrossAlbums() {
        #expect(plan(.smart, Self.track("1", number: 3), Self.track("2", number: 7)) != nil)
        #expect(plan(.smart, Self.track("1", number: 3), Self.track("2", album: "a2", number: 4)) != nil)
        #expect(plan(.smart, Self.track("1", album: nil, number: 3), Self.track("2", album: nil, number: 4)) != nil)
    }

    @Test func smartFollowsTheQuietParts() {
        let transition = plan(.smart, Self.track("1"), Self.track("2", album: "a2"), ramps: (Self.ramps, Self.ramps))
        #expect(transition == .init(overlap: 8))  // 5 s quiet outro + 3 s quiet intro
    }

    @Test func smartStaysInRange() {
        let loud = LoudnessRamps(startRamp: "0.00 0.00;", endRamp: "0.00 0.00;")
        #expect(plan(.smart, Self.track("1"), Self.track("2", album: "a2"), ramps: (loud, loud)) == .init(overlap: 0.5))
        let long = LoudnessRamps(startRamp: "-40.00 0.00;0.00 20.00;", endRamp: "-40.00 0.00;0.00 20.00;")
        #expect(plan(.smart, Self.track("1"), Self.track("2", album: "a2"), ramps: (long, long)) == .init(overlap: 10))
    }

    @Test func smartWithoutAnalysisUsesTheFallback() {
        let transition = plan(.smart, Self.track("1"), Self.track("2", album: "a2"), ramps: (Self.ramps, nil))
        #expect(transition == .init(overlap: TransitionPlanner.smartFallback))
    }
}

@MainActor
@Suite("Playback engine transitions")
struct PlaybackEngineTransitionTests {
    final class Box {
        var mode = TransitionMode.crossfade
        var crossfade: TimeInterval = 6
    }

    actor LoudnessLog {
        var asked: [Track.ID] = []
        func ask(_ id: Track.ID) { asked.append(id) }
    }

    let player = FakeAudioPlayer()
    let settings = Box()
    static let tracks = (0..<4).map { TransitionPlannerTests.track("\($0)", album: "album\($0)") }

    func engine(loudness: (@Sendable (Track) async throws -> LoudnessRamps?)? = nil) -> PlaybackEngine {
        let settings = settings
        return PlaybackEngine(
            player: player, transitionSettings: { (settings.mode, settings.crossfade) }, loudness: loudness
        ) { track in track.streamPath.flatMap { URL(string: "http://server\($0)") } }
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { await Task.yield() }
    }

    @Test func preloadCarriesThePlannedTransition() {
        let engine = engine()
        engine.play(Self.tracks)
        #expect(player.next == "1")
        #expect(player.transition == .init(overlap: 6))
        player.finishCurrentItem()
        #expect(player.next == "2")
        #expect(player.transition == .init(overlap: 6))
    }

    @Test func offPreloadsGapless() {
        settings.mode = .off
        let engine = engine()
        engine.play(Self.tracks)
        #expect(player.transition == nil)
    }

    @Test func changingSettingsReplansThePreloadedTrack() {
        let engine = engine()
        engine.play(Self.tracks)
        player.clearCalls()
        settings.crossfade = 10
        engine.transitionSettingsChanged()
        #expect(player.calls == [.replaceNext("1")])
        #expect(player.transition == .init(overlap: 10))
        // Unchanged settings don't disturb the preloaded item.
        player.clearCalls()
        engine.transitionSettingsChanged()
        #expect(player.calls.isEmpty)
    }

    @Test func smartUpgradesOnceLoudnessArrives() async {
        settings.mode = .smart
        let log = LoudnessLog()
        let engine = engine { track in
            await log.ask(track.id)
            return TransitionPlannerTests.ramps
        }
        engine.play(Self.tracks)
        #expect(player.transition == .init(overlap: TransitionPlanner.smartFallback))
        await waitUntil { player.transition == .init(overlap: 8) }
        #expect(player.transition == .init(overlap: 8))
        #expect(player.next == "1")
        #expect(await log.asked == ["0", "1"])
    }

    @Test func lateLoudnessDoesNotTouchANewerPreload() async {
        settings.mode = .smart
        let gate = AsyncStream<Void>.makeStream()
        let engine = engine { _ in
            for await _ in gate.stream { break }
            return TransitionPlannerTests.ramps
        }
        engine.play(Self.tracks)
        engine.clearUpNext()  // nothing preloaded any more
        player.clearCalls()
        gate.continuation.yield()
        gate.continuation.yield()
        gate.continuation.finish()
        for _ in 0..<200 { await Task.yield() }
        #expect(player.calls.isEmpty)
    }

    @Test func failedLoudnessIsNotRetriedInALoop() async {
        settings.mode = .smart
        let log = LoudnessLog()
        let engine = engine { track in
            await log.ask(track.id)
            throw PlexError.unreachable
        }
        engine.play(Self.tracks)
        for _ in 0..<200 { await Task.yield() }
        #expect(await log.asked == ["0", "1"])
        #expect(player.transition == .init(overlap: TransitionPlanner.smartFallback))
    }
}
