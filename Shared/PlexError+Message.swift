import SonidoKit

extension PlexError {
    /// What to tell the user.
    var message: String {
        switch self {
        case .unauthorized: "Your Plex sign-in expired. Please sign in again."
        case .unreachable, .serverUnreachable: "Can't reach your Plex server. Check that it's on and you're on the same network."
        case .noServer: "This Plex account doesn't have a server of its own."
        case .noMusicLibrary: "Your Plex server has no music library."
        case .pinExpired: "The code expired. Here's a new one."
        case .http(let code): "Plex returned an error (\(code))."
        case .decoding, .invalidURL: "Plex sent something unexpected."
        case .cancelled: "Cancelled."
        }
    }
}
