import Foundation
import Testing
@testable import SonidoKit

/// Deterministic RNG so shuffles are reproducible.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

@Suite("Play queue")
struct PlayQueueTests {
    static let tracks = (0..<6).map {
        Track(id: "\($0)", title: "T\($0)", artist: "A", album: "B", duration: 200,
              artworkPath: nil, streamPath: "/\($0)", isFavorite: true)
    }

    func queue(at index: Int? = nil, shuffled: Bool = false, repeat mode: RepeatMode = .off, seed: UInt64 = 1)
        -> PlayQueue
    {
        var queue = PlayQueue()
        var rng = SeededGenerator(seed: seed)
        queue.start(Self.tracks, at: index, shuffled: shuffled, using: &rng)
        queue.repeatMode = mode
        return queue
    }

    func ids(_ tracks: [Track]) -> [String] { tracks.map(\.id) }

    // MARK: start

    @Test func emptyQueue() {
        var queue = PlayQueue()
        queue.start([], shuffled: true)
        #expect(queue.isEmpty)
        #expect(queue.current == nil)
        #expect(queue.next() == nil)
        #expect(queue.previous(elapsed: 0) == .restart)
        #expect(queue.upcoming(3).isEmpty)
    }

    @Test func startsAtTopOrPickedTrack() {
        #expect(queue().current?.id == "0")
        #expect(queue(at: 3).current?.id == "3")
        #expect(queue(at: 99).current?.id == "5")  // clamped
    }

    @Test func shuffledStartPlaysPickedTrackFirstAndKeepsEveryTrack() {
        for seed in 1...20 as ClosedRange<UInt64> {
            let queue = queue(at: 4, shuffled: true, seed: seed)
            #expect(queue.current?.id == "4")
            #expect(queue.position == 0)
            #expect(Set(ids(queue.tracks)) == Set(ids(Self.tracks)))
            #expect(queue.tracks.count == Self.tracks.count)
        }
    }

    @Test func shuffleButtonStartsAnywhere() {
        let firsts = Set((1...30 as ClosedRange<UInt64>).compactMap { queue(shuffled: true, seed: $0).current?.id })
        #expect(firsts.count > 1)
    }

    // MARK: next / finish

    @Test func nextWalksThenStopsWithRepeatOff() {
        var queue = queue(at: 4)
        #expect(queue.next()?.id == "5")
        #expect(queue.next() == nil)
        #expect(queue.current?.id == "5")  // stays on the last track
    }

    @Test func nextWrapsWithRepeatAll() {
        var queue = queue(at: 5, repeat: .all)
        #expect(queue.next()?.id == "0")
    }

    @Test func nextLeavesRepeatOneTrack() {
        var queue = queue(at: 2, repeat: .one)
        #expect(queue.next()?.id == "3")
    }

    @Test func finishingRepeatsOnlyInRepeatOne() {
        var one = queue(at: 2, repeat: .one)
        #expect(one.advanceAfterFinish()?.id == "2")
        var all = queue(at: 5, repeat: .all)
        #expect(all.advanceAfterFinish()?.id == "0")
        var off = queue(at: 5)
        #expect(off.advanceAfterFinish() == nil)
    }

    @Test func repeatOneAtEndOfQueueWrapsOnSkip() {
        var queue = queue(at: 5, repeat: .one)
        #expect(queue.next()?.id == "0")
    }

    // MARK: previous

    @Test func previousRestartsAfterThreshold() {
        var queue = queue(at: 3)
        #expect(queue.previous(elapsed: 3.5) == .restart)
        #expect(queue.current?.id == "3")
    }

    @Test func previousGoesBackEarlyInTrack() {
        var queue = queue(at: 3)
        #expect(queue.previous(elapsed: 1) == .play(Self.tracks[2]))
        #expect(queue.current?.id == "2")
        #expect(queue.previous(elapsed: PlayQueue.restartThreshold) == .play(Self.tracks[1]))
    }

    @Test func previousAtStart() {
        var off = queue(at: 0)
        #expect(off.previous(elapsed: 0) == .restart)
        var all = queue(at: 0, repeat: .all)
        #expect(all.previous(elapsed: 0) == .play(Self.tracks[5]))
    }

    // MARK: shuffle toggling

    @Test func shuffleOnKeepsCurrentTrackPlaying() {
        var queue = queue(at: 3)
        var rng = SeededGenerator(seed: 7)
        queue.toggleShuffle(using: &rng)
        #expect(queue.isShuffled)
        #expect(queue.current?.id == "3")
        #expect(queue.position == 0)
        #expect(Set(ids(queue.tracks)) == Set(ids(Self.tracks)))
    }

    @Test func shuffleOffRestoresOriginalOrderFromCurrentTrack() {
        var queue = queue(at: 1, shuffled: true, seed: 3)
        queue.next()
        queue.next()
        let playing = queue.current!
        var rng = SeededGenerator(seed: 9)
        queue.toggleShuffle(using: &rng)
        #expect(!queue.isShuffled)
        #expect(queue.current == playing)
        #expect(ids(queue.tracks) == ids(Self.tracks))
        #expect(queue.position == Int(playing.id))
    }

    @Test func shuffleOnEmptyQueueOnlyFlipsFlag() {
        var queue = PlayQueue()
        queue.toggleShuffle()
        #expect(queue.isShuffled)
        #expect(queue.current == nil)
    }

    // MARK: repeat

    @Test func repeatCyclesOffAllOne() {
        var queue = queue()
        queue.cycleRepeat()
        #expect(queue.repeatMode == .all)
        queue.cycleRepeat()
        #expect(queue.repeatMode == .one)
        queue.cycleRepeat()
        #expect(queue.repeatMode == .off)
    }

    // MARK: upcoming (preloading)

    @Test func upcomingHonoursRepeat() {
        #expect(ids(queue(at: 4).upcoming(3)) == ["5"])
        #expect(ids(queue(at: 5).upcoming(2)) == [])
        #expect(ids(queue(at: 4, repeat: .all).upcoming(3)) == ["5", "0", "1"])
        #expect(ids(queue(at: 4, repeat: .one).upcoming(2)) == ["4", "4"])
        #expect(queue().upcoming(0).isEmpty)
    }

    @Test func upcomingMatchesWhatFinishingActuallyPlays() {
        // Invariant the engine relies on: the preloaded next item is what plays after a finish.
        for mode in RepeatMode.allCases {
            for start in 0..<Self.tracks.count {
                var queue = queue(at: start, shuffled: true, repeat: mode, seed: UInt64(start + 1))
                for _ in 0..<10 {
                    let expected = queue.upcoming(1).first
                    let played = queue.advanceAfterFinish()
                    #expect(played == expected, "mode \(mode), start \(start)")
                    if played == nil { break }
                }
            }
        }
    }

    // MARK: jump

    @Test func jumpToIndex() {
        var queue = queue()
        #expect(queue.jump(to: 4)?.id == "4")
        #expect(queue.jump(to: 10) == nil)
        #expect(queue.current?.id == "4")
    }
}
