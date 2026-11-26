import Foundation

/// Every failure that can come out of talking to Plex, in a form the UI can act on.
public enum PlexError: Error, Equatable, Sendable {
    /// Token missing, expired or revoked (HTTP 401). The user has to sign in again.
    case unauthorized
    /// The server couldn't be reached (offline, wrong address, timeout).
    case unreachable
    /// Any other non-2xx response.
    case http(statusCode: Int)
    /// The response wasn't in the shape we expected.
    case decoding(String)
    /// A URL couldn't be built from the given parts.
    case invalidURL
}
