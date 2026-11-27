import Foundation

/// A track's lyrics, parsed from LRC (or plain text).
public struct Lyrics: Sendable, Hashable, Codable {
    public enum Kind: Sendable, Hashable, Codable {
        /// Every word has its own time (enhanced LRC): words fill as they're sung.
        case wordSynced
        /// Lines have times: the whole line lights up.
        case lineSynced
        /// No times: shown as text.
        case plain
    }

    /// Where the lyrics came from: the Plex server (a sidecar `.lrc` or Plex Pass), or LRCLIB.
    public enum Source: Sendable, Hashable, Codable {
        case plex
        case lrclib
    }

    public let kind: Kind
    /// Main lines in time order (gaps included). Backing vocals hang off their main line.
    public let lines: [LyricLine]
    public var source: Source

    public init(kind: Kind, lines: [LyricLine], source: Source = .plex) {
        self.kind = kind
        self.lines = lines
        self.source = source
    }

    public var isSynced: Bool { kind != .plain }
}

public struct LyricWord: Sendable, Hashable, Codable {
    public let start: TimeInterval
    public let text: String

    public init(start: TimeInterval, text: String) {
        self.start = start
        self.text = text
    }
}

public struct LyricLine: Sendable, Hashable, Identifiable, Codable {
    /// Position among the lyrics' main lines.
    public let id: Int
    public let start: TimeInterval
    /// When the line is over: its own end tag, else the next line's start.
    public let end: TimeInterval
    public let text: String
    /// Empty for line-synced and plain lyrics.
    public let words: [LyricWord]
    /// Backing vocals sung over this line (lines in parentheses), shown smaller underneath.
    public let backing: [LyricLine]
    /// A backing line that didn't overlap a main line, so it stands on its own (still small).
    public let isBacking: Bool

    /// The longest a single word keeps filling: a pause before the next word isn't stretched.
    public static let maxWordFill: TimeInterval = 1.5

    public init(
        id: Int, start: TimeInterval, end: TimeInterval, text: String, words: [LyricWord] = [],
        backing: [LyricLine] = [], isBacking: Bool = false
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
        self.words = words
        self.backing = backing
        self.isBacking = isBacking
    }

    /// An instrumental gap: shown as three dots.
    public var isGap: Bool { text.isEmpty }

    /// How far through the line `time` is, 0…1 (gap dots, line-synced highlight).
    public func progress(at time: TimeInterval) -> Double {
        guard end > start else { return time >= start ? 1 : 0 }
        return min(max((time - start) / (end - start), 0), 1)
    }

    /// Word fill at `time`: how many words are fully sung, and how far into the next one (0…1).
    /// A word fills from its start to the next word's start (or the line's end), capped at
    /// `maxWordFill`.
    public func fill(at time: TimeInterval) -> (sung: Int, progress: Double) {
        guard let current = words.lastIndex(where: { $0.start <= time }) else { return (0, 0) }
        let start = words[current].start
        let next = current + 1 < words.count ? words[current + 1].start : end
        let finish = min(next, end, start + Self.maxWordFill)
        let progress = finish > start ? min(max((time - start) / (finish - start), 0), 1) : 1
        return progress >= 1 ? (current + 1, 0) : (current, progress)
    }
}

extension Lyrics {
    /// Index in `lines` of the line being sung at `time` (a gap counts), or nil before the first.
    public func lineIndex(at time: TimeInterval) -> Int? {
        guard isSynced else { return nil }
        // Lines are sorted by start: binary search for the last one that has started.
        var low = 0, high = lines.count - 1, found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].start <= time {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return found
    }
}
