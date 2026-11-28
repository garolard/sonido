import Foundation

/// A sign-in code the user enters at plex.tv/link.
public struct PlexPIN: Sendable, Equatable {
    public let id: Int
    /// The 4-character code to show on screen.
    public let code: String
    public let expiresAt: Date

    public init(id: Int, code: String, expiresAt: Date) {
        self.id = id
        self.code = code
        self.expiresAt = expiresAt
    }

    public static let linkURL = URL(string: "https://plex.tv/link")!
}

struct PlexPINDTO: Decodable {
    let id: Int
    let code: String
    let expiresAt: Date
    let authToken: String?
}

/// Plex's PIN ("link code") sign-in: no password ever touches the app.
struct PlexAuth: Sendable {
    let http: PlexHTTP
    var plexTV = URL(string: "https://plex.tv")!
    var pollInterval: Duration = .seconds(2)
    var now: @Sendable () -> Date = { Date() }
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    func createPIN() async throws(PlexError) -> PlexPIN {
        let url = try plexTV.plexURL(path: "/api/v2/pins")
        let dto = try await http.decode(
            PlexPINDTO.self, from: http.request(.post, url, token: nil), decoder: Self.decoder)
        return PlexPIN(id: dto.id, code: dto.code, expiresAt: dto.expiresAt)
    }

    /// Polls until the user enters the code (returns the account token), the code expires,
    /// or the surrounding task is cancelled.
    func waitForToken(_ pin: PlexPIN) async throws(PlexError) -> String {
        let url = try plexTV.plexURL(path: "/api/v2/pins/\(pin.id)")
        while true {
            if Task.isCancelled { throw .cancelled }
            if now() >= pin.expiresAt { throw .pinExpired }
            let dto: PlexPINDTO
            do {
                dto = try await http.decode(
                    PlexPINDTO.self, from: http.request(.get, url, token: nil), decoder: Self.decoder)
            } catch .unreachable {
                // A dropped poll isn't fatal: keep waiting until the code expires.
                try await pause()
                continue
            } catch .http(statusCode: 404) {
                throw .pinExpired  // plex.tv forgets expired PINs
            }
            if let token = dto.authToken, !token.isEmpty { return token }
            try await pause()
        }
    }

    private func pause() async throws(PlexError) {
        do { try await sleep(pollInterval) } catch { throw .cancelled }
    }
}
