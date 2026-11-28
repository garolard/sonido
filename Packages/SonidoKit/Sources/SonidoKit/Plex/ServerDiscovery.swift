import Foundation

/// The server Sonido talks to, as chosen and saved after sign-in.
public struct ServerConnection: Codable, Sendable, Equatable {
    public let name: String
    public let machineIdentifier: String
    public let baseURL: URL
    /// Server access token (from plex.tv resources). Used for every server request.
    public let accessToken: String

    public init(name: String, machineIdentifier: String, baseURL: URL, accessToken: String) {
        self.name = name
        self.machineIdentifier = machineIdentifier
        self.baseURL = baseURL
        self.accessToken = accessToken
    }
}

struct PlexResourceDTO: Decodable, Sendable {
    let name: String
    let clientIdentifier: String
    let provides: String
    let owned: Bool?
    /// The owner's username, for servers shared with this account.
    let sourceTitle: String?
    /// Whether plex.tv hears from the server right now. Can lag behind reality.
    let presence: Bool?
    let lastSeenAt: String?
    let accessToken: String?
    let connections: [Connection]?

    struct Connection: Decodable, Sendable {
        let `protocol`: String
        let address: String
        let port: Int
        let uri: String
        let local: Bool
        let relay: Bool
    }

    var isServer: Bool { provides.split(separator: ",").contains("server") }
}

struct PlexIdentityDTO: Decodable {
    let container: Container
    struct Container: Decodable { let machineIdentifier: String }
    enum CodingKeys: String, CodingKey { case container = "MediaContainer" }
}

/// A Plex Media Server the account can use: its own, or one shared with it.
public struct PlexServer: Identifiable, Hashable, Sendable {
    /// The server's machine identifier.
    public let id: String
    public let name: String
    /// Who shared it; nil for the account's own servers.
    public let owner: String?
    public let isOwned: Bool
    /// plex.tv's last word on whether the server is up. It can be stale, so offline servers
    /// may still be tried.
    public let isOnline: Bool
    public let lastSeen: Date?
    let resource: PlexResourceDTO

    init(_ resource: PlexResourceDTO) {
        self.resource = resource
        id = resource.clientIdentifier
        name = resource.name
        owner = resource.sourceTitle
        isOwned = resource.owned == true
        isOnline = resource.presence ?? false
        lastSeen = resource.lastSeenAt.flatMap { try? Date($0, strategy: .iso8601) }
    }

    /// For tests and previews: a server with no addresses.
    public init(id: String, name: String, owner: String? = nil, isOnline: Bool = true, lastSeen: Date? = nil) {
        self.init(
            PlexResourceDTO(
                name: name, clientIdentifier: id, provides: "server", owned: owner == nil, sourceTitle: owner,
                presence: isOnline, lastSeenAt: lastSeen.map { $0.formatted(.iso8601) }, accessToken: nil,
                connections: nil))
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.owner == rhs.owner && lhs.isOnline == rhs.isOnline
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Finds the user's servers via plex.tv and picks the best address that actually answers.
struct ServerDiscovery: Sendable {
    let http: PlexHTTP
    var plexTV = URL(string: "https://plex.tv")!
    var probeTimeout: TimeInterval = 4

    /// A server address to try, best first: local HTTPS → local HTTP → remote → relay.
    struct Candidate: Equatable, Sendable {
        let url: URL
        let rank: Int
    }

    /// Every server the account can use: its own first, then shared ones, each group by name.
    func servers(accountToken: String) async throws(PlexError) -> [PlexServer] {
        let url = try plexTV.plexURL(
            path: "/api/v2/resources",
            query: [URLQueryItem(name: "includeHttps", value: "1"), URLQueryItem(name: "includeRelay", value: "1")])
        let resources = try await http.decode([PlexResourceDTO].self, from: http.request(.get, url, token: accountToken))
        return resources.filter(\.isServer).map(PlexServer.init).sorted {
            if $0.isOwned != $1.isOwned { return $0.isOwned }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// The server with this machine identifier as plex.tv lists it now (its addresses may have
    /// changed). `.noServer` when the account can't use it any more.
    func server(id: String, accountToken: String) async throws(PlexError) -> PlexServer {
        guard let server = try await servers(accountToken: accountToken).first(where: { $0.id == id }) else {
            throw .noServer
        }
        return server
    }

    static func candidates(for server: PlexResourceDTO) -> [Candidate] {
        var result: [Candidate] = []
        for connection in server.connections ?? [] {
            guard let uri = URL(string: connection.uri) else { continue }
            if connection.relay {
                result.append(Candidate(url: uri, rank: 3))
            } else if connection.local {
                result.append(Candidate(url: uri, rank: 0))
                // Plain-HTTP fallback in case plex.direct DNS is blocked by the router.
                if let plain = URL(string: "http://\(connection.address):\(connection.port)") {
                    result.append(Candidate(url: plain, rank: 1))
                }
            } else {
                result.append(Candidate(url: uri, rank: 2))
            }
        }
        return result.sorted { $0.rank < $1.rank }
    }

    /// Probes every candidate in parallel and returns the best-ranked one that answers as the
    /// right server. Returns as soon as no pending candidate could beat the best answer so far.
    func connect(to server: PlexServer) async throws(PlexError) -> ServerConnection {
        let server = server.resource
        guard let token = server.accessToken else { throw .unauthorized }
        let candidates = Self.candidates(for: server)
        let best = await withTaskGroup(of: (Candidate, Bool).self) { group -> Candidate? in
            for candidate in candidates {
                group.addTask {
                    (candidate, await probe(candidate.url, token: token, expecting: server.clientIdentifier))
                }
            }
            var pending = candidates
            var best: Candidate?
            for await (candidate, ok) in group {
                pending.removeAll { $0 == candidate }
                if ok, best.map({ candidate.rank < $0.rank }) ?? true { best = candidate }
                if let best, pending.allSatisfy({ $0.rank >= best.rank }) {
                    group.cancelAll()
                    return best
                }
            }
            return best
        }
        guard let best else { throw .serverUnreachable }
        return ServerConnection(
            name: server.name, machineIdentifier: server.clientIdentifier, baseURL: best.url, accessToken: token)
    }

    /// True if `url` answers `/identity` as the server we expect.
    func probe(_ url: URL, token: String, expecting machineIdentifier: String) async -> Bool {
        guard let identityURL = try? url.plexURL(path: "/identity") else { return false }
        let request = http.request(.get, identityURL, token: token, timeout: probeTimeout)
        guard let identity = try? await http.decode(PlexIdentityDTO.self, from: request) else { return false }
        return identity.container.machineIdentifier == machineIdentifier
    }
}
