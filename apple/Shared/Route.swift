import Foundation
import SonidoKit

/// Screens pushed from Library and Search.
enum Route: Hashable {
    case artist(Artist)
    case album(Album)
    case playlist(Playlist)
    case allPlaylists
    case allArtists
    case allAlbums
    case allTracks
}

extension Int {
    /// "1 track", "12 tracks".
    var trackCount: String { self == 1 ? "1 track" : "\(self) tracks" }
}

extension TimeInterval {
    /// "2 h 15 min", "45 min".
    var longDuration: String {
        let minutes = Int((self / 60).rounded())
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}

extension Album {
    /// "Low Tenants · 2019".
    var byline: String {
        [artist, year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension Playlist {
    /// "29 tracks · 2 h 15 min".
    func detailLine(trackCount: Int? = nil) -> String {
        let count = (trackCount ?? self.trackCount).trackCount
        return duration > 0 ? "\(count) · \(duration.longDuration)" : count
    }
}

extension TrackSort {
    var label: String {
        switch self {
        case .recentlyAdded: "Recently added"
        case .title: "A–Z"
        case .mostPlayed: "Most played"
        }
    }
}

extension ArtistSort {
    var label: String {
        switch self {
        case .title: "A–Z"
        case .mostPlayed: "Most played"
        }
    }
}

extension AlbumSort {
    var label: String {
        switch self {
        case .title: "A–Z"
        case .recentlyAdded: "Recently added"
        }
    }
}

extension TransitionMode {
    var label: String {
        switch self {
        case .off: "Off"
        case .crossfade: "Crossfade"
        case .smart: "Smart"
        }
    }

    /// What the mode does, under the picker.
    var detail: String {
        switch self {
        case .off: "Tracks play back to back, without gaps."
        case .crossfade: "Each track fades into the next."
        case .smart: "Fades where the music gets quiet. Albums played in order stay gapless."
        }
    }
}
