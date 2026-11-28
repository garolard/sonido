import Foundation

extension TimeInterval {
    /// "3:07", "1:02:03".
    var playbackTime: String {
        let total = Int(max(0, self.isFinite ? self : 0).rounded(.down))
        let hours = total / 3600, minutes = (total % 3600) / 60, seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}

