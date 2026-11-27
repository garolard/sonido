import SonidoKit

/// Screens pushed from Search.
enum SearchRoute: Hashable {
    case artist(Artist)
    case album(Album)
}

extension Int {
    /// "1 track", "12 tracks".
    var trackCount: String { self == 1 ? "1 track" : "\(self) tracks" }
}

extension Album {
    /// "Low Tenants · 2019".
    var byline: String {
        [artist, year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
