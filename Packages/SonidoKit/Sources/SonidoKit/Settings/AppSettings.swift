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

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let downloadsOverCellular = "settings.downloadsOverCellular"
        static let lrclibEnabled = "settings.lrclibEnabled"
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        downloadsOverCellular = defaults.object(forKey: Key.downloadsOverCellular) as? Bool ?? false
        lrclibEnabled = defaults.object(forKey: Key.lrclibEnabled) as? Bool ?? true
    }
}
