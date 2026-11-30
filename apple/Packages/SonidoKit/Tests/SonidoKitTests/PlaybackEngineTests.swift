import Foundation
import Testing
@testable import SonidoKit

@MainActor
@Suite("Playback engine")
struct PlaybackEngineTests {
    let player = FakeAudioPlayer()
    let engine: PlaybackEngine
    var events: [PlaybackEvent] { eventLog.events }
    private let eventLog = EventLog()

    final class EventLog {
        var events: [PlaybackEvent] = []
    }

    static let tracks = PlayQueueTests.tracks  // ids "0"..."5", streamPath "/<id>"

    init() {
        engine = PlaybackEngine(player: player) { track in
            track.streamPath.flatMap { URL(string: "http://server\($0)") }
        }
        let log = eventLog
        engine.addObserver { log.events.append($0) }
    }

    @Test func playLoadsPickedTrackAndPreloadsNext() {
        engine.play(Self.tracks, at: 2)
        #expect(player.calls == [.load(current: "2", next: "3", autoplay: true)])
        #expect(engine.currentTrack?.id == "2")
        #expect(events.last == .trackChanged(from: nil, previousElapsed: 0, to: Self.tracks[2]))
    }

    @Test func naturalAdvanceMovesQueueAndPreloadsFollowing() {
        engine.play(Self.tracks, at: 2)
        player.clearCalls()
        player.finishCurrentItem()
        #expect(engine.currentTrack?.id == "3")
        #expect(player.calls == [.replaceNext("4")])
        #expect(engine.elapsed == 0)
    }

    @Test func gaplessChainPlaysWholeQueueThenStopsOnLastTrack() {
        engine.play(Self.tracks)
        for _ in 0..<5 { player.finishCurrentItem() }
        #expect(engine.currentTrack?.id == "5")
        #expect(player.next == nil)  // nothing after the last track
        player.clearCalls()
        player.finishCurrentItem()
        // End of queue: stays on the last track, reloaded paused at the start.
        #expect(engine.currentTrack?.id == "5")
        #expect(player.calls == [.load(current: "5", next: nil, autoplay: false)])
        #expect(!engine.isPlaying)
    }

    @Test func repeatAllPreloadsFirstTrackAtEnd() {
        engine.play(Self.tracks, at: 4)
        engine.cycleRepeat()  // all
        player.finishCurrentItem()  // now on 5
        #expect(player.next == "0")
        player.finishCurrentItem()
        #expect(engine.currentTrack?.id == "0")
    }

    @Test func repeatOnePreloadsSameTrack() {
        engine.play(Self.tracks, at: 1)
        engine.cycleRepeat()
        engine.cycleRepeat()  // one
        #expect(engine.repeatMode == .one)
        #expect(player.next == "1")
        player.finishCurrentItem()
        #expect(engine.currentTrack?.id == "1")
        #expect(player.next == "1")
    }

    @Test func togglingShuffleKeepsCurrentAndOnlySwapsPreload() {
        engine.play(Self.tracks, at: 3)
        player.clearCalls()
        engine.toggleShuffle()
        #expect(engine.isShuffled)
        #expect(engine.currentTrack?.id == "3")
        #expect(player.calls.count == 1)
        guard case .replaceNext(let next) = player.calls.first else {
            Issue.record("expected only a preload swap")
            return
        }
        #expect(next == engine.queue.upcoming(1).first?.id)
    }

    @Test func nextLoadsFollowingTrack() {
        engine.play(Self.tracks, at: 0)
        player.clearCalls()
        engine.next()
        #expect(player.calls == [.load(current: "1", next: "2", autoplay: true)])
        #expect(events.last == .trackChanged(from: Self.tracks[0], previousElapsed: 0, to: Self.tracks[1]))
    }

    @Test func nextOnLastTrackStops() {
        engine.play(Self.tracks, at: 5)
        player.clearCalls()
        engine.next()
        #expect(player.calls == [.load(current: "5", next: nil, autoplay: false)])
        #expect(engine.currentTrack?.id == "5")
    }

    @Test func previousEarlyGoesBackLateRestarts() {
        engine.play(Self.tracks, at: 3)
        engine.playerDidUpdate(elapsed: 10)
        player.clearCalls()
        engine.previous()
        #expect(player.calls == [.seek(0)])
        #expect(engine.currentTrack?.id == "3")

        engine.playerDidUpdate(elapsed: 1)
        player.clearCalls()
        engine.previous()
        #expect(player.calls == [.load(current: "2", next: "3", autoplay: true)])
    }

    @Test func seekClampsToTrackAndEmits() {
        engine.play(Self.tracks)
        engine.seek(to: 999)
        #expect(engine.elapsed == 200)
        #expect(player.calls.last == .seek(200))
        #expect(events.last == .seeked(to: 200))
        engine.seek(to: -5)
        #expect(engine.elapsed == 0)
    }

    @Test func playStateFollowsPlayer() {
        engine.play(Self.tracks)
        engine.playerDidChange(isPlaying: true, isBuffering: false)
        #expect(engine.isPlaying)
        #expect(events.last == .playStateChanged(isPlaying: true))
        engine.playerDidChange(isPlaying: true, isBuffering: true)
        #expect(engine.isBuffering)
        #expect(events.last == .playStateChanged(isPlaying: true))  // no duplicate event
        engine.togglePlayPause()
        #expect(player.calls.last == .pause)
    }

    @Test func failedTrackIsSkipped() {
        engine.play(Self.tracks, at: 1)
        player.clearCalls()
        engine.playerDidFailCurrentItem()
        #expect(engine.currentTrack?.id == "2")
        #expect(player.calls == [.load(current: "2", next: "3", autoplay: true)])
    }

    @Test func wholeQueueFailingStopsInsteadOfLoopingForever() {
        engine.play(Self.tracks)
        engine.cycleRepeat()  // all: skipping could wrap forever
        for _ in 0..<20 { engine.playerDidFailCurrentItem() }
        #expect(!engine.isPlaying)
        #expect(player.calls.last?.isPausedLoad == true)
        #expect(player.calls.filter { if case .load = $0 { true } else { false } }.count == Self.tracks.count + 1)  // each track tried once, then a paused reload

        // The user pressing next starts trying again.
        player.clearCalls()
        engine.next()
        #expect(player.calls.first.map { if case .load(_, _, true) = $0 { true } else { false } } == true)
    }

    @Test func realPlaybackResetsFailureCount() {
        engine.play(Self.tracks)
        engine.cycleRepeat()  // all
        // Alternate fail / play successfully: never gives up.
        for _ in 0..<20 {
            engine.playerDidFailCurrentItem()
            engine.playerDidChange(isPlaying: true, isBuffering: false)
        }
        #expect(player.calls.last.map { if case .load(_, _, true) = $0 { true } else { false } } == true)
    }

    @Test func trackWithoutStreamIsSkipped() {
        var tracks = Self.tracks
        tracks[1] = Track(id: "x", title: "No file", artist: "A", album: "B", duration: 1,
                          artworkPath: nil, streamPath: nil, isFavorite: true)
        engine.play(tracks, at: 1)
        #expect(engine.currentTrack?.id == "2")
        #expect(player.current == "2")
    }

    @Test func emptyQueueDoesNothing() {
        engine.play([])
        #expect(engine.currentTrack == nil)
        engine.resume()
        engine.next()
        #expect(!player.calls.contains(.play))
    }
}

extension FakeAudioPlayer.Call {
    var isPausedLoad: Bool {
        if case .load(_, _, false) = self { return true }
        return false
    }
}

@MainActor
@Suite("Playback engine Up Next")
struct PlaybackEngineUpNextTests {
    let player = FakeAudioPlayer()
    let engine: PlaybackEngine
    static let tracks = PlayQueueTests.tracks  // ids "0"..."5", streamPath "/<id>"

    init() {
        engine = PlaybackEngine(player: player) { track in
            track.streamPath.flatMap { URL(string: "http://server\($0)") }
        }
    }

    @Test func playRecordsTheSource() {
        engine.play(Self.tracks, at: 1, from: "Coffee Table Jazz")
        #expect(engine.sourceTitle == "Coffee Table Jazz")
        #expect(engine.upNext.map(\.track.id) == ["2", "3", "4", "5"])
    }

    @Test func playNextSwapsThePreloadedTrack() {
        engine.play(Self.tracks, at: 1)
        player.clearCalls()
        engine.playNext([Self.tracks[4]])
        #expect(player.calls == [.replaceNext("4")])
        #expect(engine.currentTrack?.id == "1")  // keeps playing
    }

    @Test func editsFurtherDownDoNotTouchThePreloadedTrack() {
        engine.play(Self.tracks, at: 1)
        player.clearCalls()
        engine.addToQueue([Self.tracks[0]])
        engine.moveUpNext(fromOffsets: [3], toOffset: 1)
        engine.removeUpNext(atOffsets: [2])
        #expect(player.calls.isEmpty)  // "2" is still next
    }

    @Test func removingOrMovingTheNextTrackSwapsIt() {
        engine.play(Self.tracks, at: 1)
        player.clearCalls()
        engine.removeUpNext(atOffsets: [0])
        #expect(player.calls == [.replaceNext("3")])
        player.clearCalls()
        engine.moveUpNext(fromOffsets: [2], toOffset: 0)
        #expect(player.calls == [.replaceNext("5")])
    }

    @Test func clearingLeavesNothingPreloaded() {
        engine.play(Self.tracks, at: 1)
        player.clearCalls()
        engine.clearUpNext()
        #expect(player.calls == [.replaceNext(nil)])
        #expect(engine.upNext.isEmpty)
    }

    @Test func queueingWithNothingPlayingStartsPlayback() {
        engine.addToQueue([Self.tracks[3]])
        #expect(player.calls == [.load(current: "3", next: nil, autoplay: true)])
        #expect(engine.currentTrack?.id == "3")
    }

    @Test func jumpToUpNextPlaysThatEntry() {
        engine.play(Self.tracks, at: 0)
        player.clearCalls()
        engine.jump(toUpNext: 2)
        #expect(engine.currentTrack?.id == "3")
        #expect(player.calls == [.load(current: "3", next: "4", autoplay: true)])
    }

    @Test func naturalAdvanceAfterPlayNextPlaysTheInsertedTrack() {
        engine.play(Self.tracks, at: 1)
        engine.playNext([Self.tracks[5]])
        player.finishCurrentItem()
        #expect(engine.currentTrack?.id == "5")
        #expect(engine.upNext.first?.track.id == "2")
    }
}
