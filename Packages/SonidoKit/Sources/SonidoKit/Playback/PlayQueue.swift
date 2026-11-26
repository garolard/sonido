import Foundation

public enum RepeatMode: Sendable, CaseIterable {
    case off, all, one

    /// The order the repeat button cycles through: off → all → one → off.
    public var next: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

/// What playing "previous" should do.
public enum PreviousAction: Equatable, Sendable {
    /// Seek the current track back to 0.
    case restart
    /// Play this track instead (the queue already moved to it).
    case play(Track)
}

/// The play queue: what's playing, what plays next, shuffle and repeat.
/// Pure value logic (no audio) so it can be tested exhaustively.
public struct PlayQueue: Sendable, Equatable {
    /// Tracks in the order they were given (the source list, e.g. favorites).
    public private(set) var source: [Track] = []
    /// Play order as indices into `source`. Identity when not shuffled.
    private var order: [Int] = []
    /// Position in `order` of the current track. `nil` when the queue is empty.
    public private(set) var position: Int?
    public var repeatMode: RepeatMode = .off
    public private(set) var isShuffled = false

    /// "Previous" within this many seconds of a track's start goes to the previous track;
    /// later than that it restarts the current one.
    public static let restartThreshold: TimeInterval = 3

    public init() {}

    /// Tracks in play order.
    public var tracks: [Track] { order.map { source[$0] } }

    public var current: Track? { position.map { source[order[$0]] } }

    public var isEmpty: Bool { source.isEmpty }

    /// Starts playing `tracks`.
    /// - `index`: the track the user picked. `nil` = start from the top (or a random track when shuffled).
    /// - When shuffled, the picked track plays first and the rest follow in random order.
    public mutating func start(
        _ tracks: [Track], at index: Int? = nil, shuffled: Bool,
        using generator: inout some RandomNumberGenerator
    ) {
        source = tracks
        isShuffled = shuffled
        guard !tracks.isEmpty else {
            order = []
            position = nil
            return
        }
        let first = index.map { min(max($0, 0), tracks.count - 1) }
        if shuffled {
            let lead = first ?? Int.random(in: 0..<tracks.count, using: &generator)
            order = [lead] + tracks.indices.filter { $0 != lead }.shuffled(using: &generator)
            position = 0
        } else {
            order = Array(tracks.indices)
            position = first ?? 0
        }
    }

    public mutating func start(_ tracks: [Track], at index: Int? = nil, shuffled: Bool) {
        var generator = SystemRandomNumberGenerator()
        start(tracks, at: index, shuffled: shuffled, using: &generator)
    }

    /// The user pressed "next". Repeat-one doesn't trap the user on a track.
    /// Returns the new current track, or `nil` at the end of the queue (playback should stop;
    /// the queue stays on the last track).
    @discardableResult
    public mutating func next() -> Track? {
        guard let position else { return nil }
        if position + 1 < order.count {
            self.position = position + 1
        } else if repeatMode == .off {
            return nil
        } else {
            self.position = 0
        }
        return current
    }

    /// The current track finished on its own. Repeat-one plays it again.
    @discardableResult
    public mutating func advanceAfterFinish() -> Track? {
        if repeatMode == .one { return current }
        return next()
    }

    /// The user pressed "previous" `elapsed` seconds into the current track.
    public mutating func previous(elapsed: TimeInterval) -> PreviousAction {
        guard let position, elapsed <= Self.restartThreshold else { return .restart }
        if position > 0 {
            self.position = position - 1
        } else if repeatMode == .all {
            self.position = order.count - 1
        } else {
            return .restart
        }
        return current.map(PreviousAction.play) ?? .restart
    }

    /// Plays the track at `index` in play order (e.g. tapped in an Up Next list).
    @discardableResult
    public mutating func jump(to index: Int) -> Track? {
        guard order.indices.contains(index) else { return nil }
        position = index
        return current
    }

    /// Turns shuffle on or off without interrupting the current track: on, the current track
    /// stays first and everything else is shuffled; off, the original order comes back and the
    /// queue continues from the current track's original place.
    public mutating func toggleShuffle(using generator: inout some RandomNumberGenerator) {
        isShuffled.toggle()
        guard let position else { return }
        let currentSource = order[position]
        if isShuffled {
            order = [currentSource] + source.indices.filter { $0 != currentSource }.shuffled(using: &generator)
            self.position = 0
        } else {
            order = Array(source.indices)
            self.position = currentSource
        }
    }

    public mutating func toggleShuffle() {
        var generator = SystemRandomNumberGenerator()
        toggleShuffle(using: &generator)
    }

    public mutating func cycleRepeat() {
        repeatMode = repeatMode.next
    }

    /// The tracks that will play after the current one if nothing is touched, honouring repeat.
    /// Feeds the player's preloading (gapless playback).
    public func upcoming(_ count: Int) -> [Track] {
        guard let position, count > 0 else { return [] }
        switch repeatMode {
        case .one:
            return Array(repeating: source[order[position]], count: count)
        case .off:
            return order[(position + 1)...].prefix(count).map { source[$0] }
        case .all:
            return (1...count).map { source[order[(position + $0) % order.count]] }
        }
    }
}
