import SwiftUI

/// Timing tokens (`docs/design.md` › Motion).
public enum Motion {
    /// Palette crossfade when the track changes.
    public static let tint = Animation.easeInOut(duration: 1.2)
    /// tvOS: palette follows the focused tile.
    public static let focusTint = Animation.easeInOut(duration: 0.6)
    /// tvOS ambient mode chrome fade.
    public static let chromeFade = Animation.easeInOut(duration: 0.8)
    public static let press = Animation.spring(duration: 0.2)
    public static let focus = Animation.spring(duration: 0.3)
    /// Heart pop.
    public static let heartSpring = Spring(response: 0.35, dampingRatio: 0.5)
    /// Ring glows pink this long after hearting.
    public static let celebration: Duration = .milliseconds(1500)
    public static let toastDuration: Duration = .seconds(3)
    /// tvOS Now Playing: idle time before ambient mode.
    public static let ambientIdle: Duration = .seconds(30)
    /// One slide of the ambient background's main shape; the others use multiples of it.
    public static let driftPeriod: TimeInterval = 14
    /// The ambient background's shapes morphing into the next set on a new track.
    public static let morph = Animation.spring(duration: 1.4, bounce: 0.15)
    /// Lyrics sliding to the next line: Apple Music's soft, slightly springy glide.
    public static let lyricsSpring = Animation.spring(duration: 0.7, bounce: 0.12)
    /// Each line starts its slide this much later than the one above it (the cascade).
    public static let lyricsStagger: TimeInterval = 0.06
    /// How many lines the cascade spreads over; lines further down move with the last one.
    public static let lyricsCascade = 8
    public static let lyricsFade = Animation.easeInOut(duration: 0.2)
    /// After scrolling the lyrics by hand, they follow the song again after this long.
    public static let lyricsResume: Duration = .seconds(3)
}
