import Foundation

/// How one track hands over to the next.
public enum TransitionMode: String, CaseIterable, Sendable {
    /// Gapless, back to back.
    case off
    /// A fixed overlap the user picks.
    case crossfade
    /// Overlap follows the music (Plex loudness analysis); album tracks in order stay gapless.
    case smart
}

/// The next track starts `overlap` seconds before the current one ends; the two cross with
/// equal-power fades.
public struct TrackTransition: Sendable, Equatable {
    public let overlap: TimeInterval

    public init(overlap: TimeInterval) {
        self.overlap = overlap
    }
}

/// Decides the transition between two tracks. Pure, so every rule is tested. Nil = gapless.
public enum TransitionPlanner {
    /// Smart overlap bounds and the overlap used when there's no loudness analysis. Tune by ear.
    public static let smartRange: ClosedRange<TimeInterval> = 0.5...10
    public static let smartFallback: TimeInterval = 3

    public static func transition(
        mode: TransitionMode, crossfade: TimeInterval, from current: Track, to next: Track?,
        rampsFrom: LoudnessRamps?, rampsTo: LoudnessRamps?
    ) -> TrackTransition? {
        guard let next else { return nil }
        let overlap: TimeInterval
        switch mode {
        case .off:
            return nil
        case .crossfade:
            overlap = crossfade
        case .smart:
            if followsOnAlbum(current, next) { return nil }
            if let rampsFrom, let rampsTo {
                let quiet = rampsFrom.quietOutro + rampsTo.quietIntro
                overlap = min(max(quiet, smartRange.lowerBound), smartRange.upperBound)
            } else {
                overlap = smartFallback
            }
        }
        // Never overlap more than half of either track (a short interlude would vanish).
        let shortest = [current.duration, next.duration].filter { $0 > 0 }.min() ?? overlap * 2
        let capped = min(overlap, shortest / 2)
        return capped > 0 ? TrackTransition(overlap: capped) : nil
    }

    /// `next` is the track right after `current` on the same album (next number, or the first
    /// track of the next disc): the album's own transition plays, gapless.
    static func followsOnAlbum(_ current: Track, _ next: Track) -> Bool {
        guard let album = current.albumID, album == next.albumID,
            let number = current.trackNumber, let nextNumber = next.trackNumber
        else { return false }
        let disc = current.discNumber ?? 1, nextDisc = next.discNumber ?? 1
        return (nextDisc == disc && nextNumber == number + 1) || (nextDisc == disc + 1 && nextNumber == 1)
    }
}
