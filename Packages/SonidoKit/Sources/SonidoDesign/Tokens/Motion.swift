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
    /// One full drift cycle of the ambient mesh.
    public static let driftPeriod: TimeInterval = 20
}
