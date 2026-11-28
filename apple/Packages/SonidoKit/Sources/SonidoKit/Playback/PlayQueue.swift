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

/// One item in the queue. The same track can be queued twice (Add to Queue), so entries, not
/// tracks, are what the queue orders and what lists show.
public struct QueueEntry: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let track: Track

    public init(id: UUID = UUID(), track: Track) {
        self.id = id
        self.track = track
    }
}

/// The play queue: what's playing, what plays next, shuffle, repeat and the user's edits.
/// Pure value logic (no audio) so it can be tested exhaustively.
public struct PlayQueue: Sendable, Equatable {
    /// Entries in the order they were given (the source list, e.g. favorites), plus anything
    /// added since. Restored when shuffle goes off, unless the user edited the queue.
    private var original: [QueueEntry] = []
    /// Entries in play order.
    public private(set) var entries: [QueueEntry] = []
    /// Position in `entries` of the current entry. `nil` when the queue is empty.
    public private(set) var position: Int?
    public var repeatMode: RepeatMode = .off
    public private(set) var isShuffled = false
    /// The user reordered, removed or added entries: turning shuffle off keeps their order.
    public private(set) var isEdited = false
    /// Where the queue came from ("Favorites", a playlist or album name…). Nil for a lone track.
    public private(set) var sourceTitle: String?

    /// "Previous" within this many seconds of a track's start goes to the previous track;
    /// later than that it restarts the current one.
    public static let restartThreshold: TimeInterval = 3

    public init() {}

    /// Tracks in the order they were given.
    public var source: [Track] { original.map(\.track) }

    /// Tracks in play order.
    public var tracks: [Track] { entries.map(\.track) }

    public var current: Track? { currentEntry?.track }

    public var currentEntry: QueueEntry? { position.map { entries[$0] } }

    /// What's left after the current entry, in play order (what Up Next shows; no repeat wrap).
    public var upcomingEntries: [QueueEntry] {
        guard let position else { return [] }
        return Array(entries[(position + 1)...])
    }

    public var isEmpty: Bool { entries.isEmpty }

    // MARK: Starting

    /// Starts playing `tracks`.
    /// - `index`: the track the user picked. `nil` = start from the top (or a random track when shuffled).
    /// - When shuffled, the picked track plays first and the rest follow in random order.
    public mutating func start(
        _ tracks: [Track], at index: Int? = nil, shuffled: Bool, from sourceTitle: String? = nil,
        using generator: inout some RandomNumberGenerator
    ) {
        original = tracks.map { QueueEntry(track: $0) }
        isShuffled = shuffled
        isEdited = false
        self.sourceTitle = sourceTitle
        guard !tracks.isEmpty else {
            entries = []
            position = nil
            return
        }
        let first = index.map { min(max($0, 0), tracks.count - 1) }
        if shuffled {
            let lead = first ?? Int.random(in: 0..<tracks.count, using: &generator)
            entries = [original[lead]] + original.indices.filter { $0 != lead }.shuffled(using: &generator).map { original[$0] }
            position = 0
        } else {
            entries = original
            position = first ?? 0
        }
    }

    public mutating func start(_ tracks: [Track], at index: Int? = nil, shuffled: Bool, from sourceTitle: String? = nil) {
        var generator = SystemRandomNumberGenerator()
        start(tracks, at: index, shuffled: shuffled, from: sourceTitle, using: &generator)
    }

    // MARK: Moving through

    /// The user pressed "next". Repeat-one doesn't trap the user on a track.
    /// Returns the new current track, or `nil` at the end of the queue (playback should stop;
    /// the queue stays on the last track).
    @discardableResult
    public mutating func next() -> Track? {
        guard let position else { return nil }
        if position + 1 < entries.count {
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
            self.position = entries.count - 1
        } else {
            return .restart
        }
        return current.map(PreviousAction.play) ?? .restart
    }

    /// Plays the entry at `index` in play order.
    @discardableResult
    public mutating func jump(to index: Int) -> Track? {
        guard entries.indices.contains(index) else { return nil }
        position = index
        return current
    }

    // MARK: Shuffle and repeat

    /// Turns shuffle on or off without interrupting the current track: on, the current entry
    /// stays first and everything else is shuffled; off, the original order comes back and the
    /// queue continues from the current entry's original place. After the user edited the queue,
    /// off keeps their order instead.
    public mutating func toggleShuffle(using generator: inout some RandomNumberGenerator) {
        isShuffled.toggle()
        guard let position else { return }
        let current = entries[position]
        if isShuffled {
            let pool = isEdited ? entries : original
            entries = [current] + pool.filter { $0.id != current.id }.shuffled(using: &generator)
            self.position = 0
        } else if !isEdited {
            entries = original
            self.position = original.firstIndex { $0.id == current.id } ?? 0
        }
    }

    public mutating func toggleShuffle() {
        var generator = SystemRandomNumberGenerator()
        toggleShuffle(using: &generator)
    }

    public mutating func cycleRepeat() {
        repeatMode = repeatMode.next
    }

    // MARK: Editing (Up Next)

    /// Inserts `tracks` right after the current entry. On an empty queue they become the queue.
    public mutating func playNext(_ tracks: [Track]) {
        insert(tracks) { entries, new, position in entries.insert(contentsOf: new, at: position + 1) }
    }

    /// Appends `tracks` after the last entry. On an empty queue they become the queue.
    public mutating func addToQueue(_ tracks: [Track]) {
        insert(tracks) { entries, new, _ in entries.append(contentsOf: new) }
    }

    /// Moves upcoming entries; offsets are within `upcomingEntries` (as a List's `onMove` gives them).
    public mutating func moveUpcoming(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard let position, !offsets.isEmpty else { return }
        var upcoming = upcomingEntries
        let moving = offsets.compactMap { upcoming.indices.contains($0) ? upcoming[$0] : nil }
        upcoming = upcoming.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let target = min(destination - offsets.filter { $0 < destination }.count, upcoming.count)
        upcoming.insert(contentsOf: moving, at: max(target, 0))
        entries = Array(entries[...position]) + upcoming
        isEdited = true
    }

    /// Removes upcoming entries; offsets are within `upcomingEntries`.
    public mutating func removeUpcoming(atOffsets offsets: IndexSet) {
        guard let position else { return }
        let removed = Set(offsets.compactMap { upcomingEntries.indices.contains($0) ? upcomingEntries[$0].id : nil })
        guard !removed.isEmpty else { return }
        entries = Array(entries[...position]) + upcomingEntries.filter { !removed.contains($0.id) }
        original.removeAll { removed.contains($0.id) }
        isEdited = true
    }

    /// Removes everything after the current entry.
    public mutating func clearUpcoming() {
        guard let position, position + 1 < entries.count else { return }
        let removed = Set(upcomingEntries.map(\.id))
        entries = Array(entries[...position])
        original.removeAll { removed.contains($0.id) }
        isEdited = true
    }

    private mutating func insert(
        _ tracks: [Track], into place: (inout [QueueEntry], [QueueEntry], Int) -> Void
    ) {
        guard !tracks.isEmpty else { return }
        let new = tracks.map { QueueEntry(track: $0) }
        guard let position else {
            original = new
            entries = new
            self.position = 0
            isEdited = false
            sourceTitle = nil
            return
        }
        place(&entries, new, position)
        original.append(contentsOf: new)
        isEdited = true
    }

    // MARK: Lookahead

    /// The entries that will play after the current one if nothing is touched, honouring repeat.
    /// Feeds the player's preloading (gapless playback).
    public func upcoming(entries count: Int) -> [QueueEntry] {
        guard let position, count > 0 else { return [] }
        switch repeatMode {
        case .one:
            return Array(repeating: entries[position], count: count)
        case .off:
            return Array(entries[(position + 1)...].prefix(count))
        case .all:
            return (1...count).map { entries[(position + $0) % entries.count] }
        }
    }

    /// `upcoming(entries:)` as tracks.
    public func upcoming(_ count: Int) -> [Track] {
        upcoming(entries: count).map(\.track)
    }
}
