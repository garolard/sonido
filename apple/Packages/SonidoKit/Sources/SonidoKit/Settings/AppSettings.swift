import Foundation
import Observation

/// The user's choices from the Settings screen, kept in `UserDefaults`.
@Observable
@MainActor
public final class AppSettings {
    /// Downloads may use cellular data. Off: they wait for Wi-Fi.
    public var downloadsOverCellular: Bool {
        didSet { defaults.set(downloadsOverCellular, forKey: Key.downloadsOverCellular) }
    }

    /// Tracks Plex has no lyrics for are looked up on LRCLIB.
    public var lrclibEnabled: Bool {
        didSet { defaults.set(lrclibEnabled, forKey: Key.lrclibEnabled) }
    }

    /// How one track hands over to the next.
    public var transitionMode: TransitionMode {
        didSet { defaults.set(transitionMode.rawValue, forKey: Key.transitionMode) }
    }

    /// Seconds the tracks overlap in `.crossfade`, within `crossfadeRange`.
    public var crossfadeDuration: TimeInterval {
        didSet { defaults.set(crossfadeDuration, forKey: Key.crossfadeDuration) }
    }

    public static let crossfadeRange: ClosedRange<TimeInterval> = 1...12

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let downloadsOverCellular = "settings.downloadsOverCellular"
        static let lrclibEnabled = "settings.lrclibEnabled"
        static let transitionMode = "settings.transitionMode"
        static let crossfadeDuration = "settings.crossfadeDuration"
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        downloadsOverCellular = defaults.object(forKey: Key.downloadsOverCellular) as? Bool ?? false
        lrclibEnabled = defaults.object(forKey: Key.lrclibEnabled) as? Bool ?? true
        transitionMode = defaults.string(forKey: Key.transitionMode).flatMap(TransitionMode.init) ?? .off
        let duration = defaults.object(forKey: Key.crossfadeDuration) as? Double ?? 6
        crossfadeDuration = min(max(duration, Self.crossfadeRange.lowerBound), Self.crossfadeRange.upperBound)
    }
}
