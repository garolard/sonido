import Foundation

/// Plex's loudness analysis of how a track starts and ends (`startRamp` / `endRamp` on the audio
/// stream). Each point says the level first reaches `db` (relative to the track's loudness) after
/// `seconds`: from the start for `start`, counted back from the end for `end`.
/// Smart transitions use them to fade where the music is already quiet.
public struct LoudnessRamps: Sendable, Equatable {
    public struct Point: Sendable, Equatable {
        public let db: Double
        public let seconds: TimeInterval
    }

    public let start: [Point]
    public let end: [Point]

    /// Below this the music counts as quiet (an intro building up, an outro fading away).
    /// Tune by ear.
    public static let quietThreshold = -20.0

    public init(start: [Point], end: [Point]) {
        self.start = start
        self.end = end
    }

    /// Parses Plex's `"-51.00 0.00;-32.86 1.00;…;"`. Nil when either ramp is missing or malformed.
    public init?(startRamp: String?, endRamp: String?) {
        guard let start = startRamp.flatMap(Self.parse), let end = endRamp.flatMap(Self.parse) else { return nil }
        self.init(start: start, end: end)
    }

    /// Seconds from the start until the track is no longer quiet.
    public var quietIntro: TimeInterval { Self.quietSpan(start) }
    /// Seconds before the end where the track goes quiet for good.
    public var quietOutro: TimeInterval { Self.quietSpan(end) }

    private static func quietSpan(_ ramp: [Point]) -> TimeInterval {
        ramp.first { $0.db >= quietThreshold }?.seconds ?? 0
    }

    private static func parse(_ ramp: String) -> [Point]? {
        let points = ramp.split(separator: ";").map { pair -> Point? in
            let parts = pair.split(separator: " ")
            guard parts.count == 2, let db = Double(parts[0]), let seconds = Double(parts[1]) else { return nil }
            return Point(db: db, seconds: seconds)
        }
        guard !points.isEmpty, !points.contains(nil) else { return nil }
        return points.compactMap { $0 }
    }
}
