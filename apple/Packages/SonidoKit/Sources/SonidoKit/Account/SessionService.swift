import Foundation

/// Sign-in, sign-out and reconnecting on launch. The app layer drives this from its UI.
public struct SessionService: Sendable {
    public let account: AccountStore
    let auth: PlexAuth
    let discovery: ServerDiscovery

    public init(account: AccountStore, deviceName: String, transport: any HTTPTransport = URLSession.shared) {
        let http = PlexHTTP(
            transport: transport,
            clientInfo: PlexClientInfo(identifier: account.clientIdentifier, deviceName: deviceName))
        self.init(account: account, auth: PlexAuth(http: http), discovery: ServerDiscovery(http: http))
    }

    init(account: AccountStore, auth: PlexAuth, discovery: ServerDiscovery) {
        self.account = account
        self.auth = auth
        self.discovery = discovery
    }

    public var clientInfo: PlexClientInfo { auth.http.clientInfo }

    /// Step 1 of sign-in: a code to show the user.
    public func startSignIn() async throws(PlexError) -> PlexPIN {
        try await auth.createPIN()
    }

    /// Step 2: waits for the code to be entered and saves the account token. The server and
    /// library are chosen next.
    public func completeSignIn(_ pin: PlexPIN) async throws(PlexError) {
        account.accountToken = try await auth.waitForToken(pin)
    }

    /// Every server the account can use, its own first.
    public func servers() async throws(PlexError) -> [PlexServer] {
        guard let token = account.accountToken else { throw .unauthorized }
        return try await discovery.servers(accountToken: token)
    }

    /// Finds an address of `server` that answers. Saves nothing.
    public func connect(to server: PlexServer) async throws(PlexError) -> ServerConnection {
        try await discovery.connect(to: server)
    }

    /// The server's music libraries, without the ones that aren't music (Audiobooks).
    public func musicSections(on server: ServerConnection) async throws(PlexError) -> [MusicSection] {
        try await client(for: server).musicSections().filter { !MusicSection.excludedTitles.contains($0.title) }
    }

    /// Saves the server and library to use from now on.
    public func choose(server: ServerConnection, section: MusicSection) {
        account.server = server
        account.musicSection = section
    }

    /// On launch and when reconnecting: reuse the saved address if it still answers, otherwise
    /// ask plex.tv where that same server is now (its IP may have changed). `nil` when there's
    /// no saved server, or the account can't use it any more (then it's forgotten, so the user
    /// picks again).
    public func restoreSession() async throws(PlexError) -> ServerConnection? {
        guard let token = account.accountToken, let saved = account.server else { return nil }
        if await discovery.probe(saved.baseURL, token: saved.accessToken, expecting: saved.machineIdentifier) {
            return saved
        }
        let server: PlexServer
        do {
            server = try await discovery.server(id: saved.machineIdentifier, accountToken: token)
        } catch .noServer {
            account.server = nil
            return nil
        }
        let fresh = try await discovery.connect(to: server)
        account.server = fresh
        return fresh
    }

    public func signOut() {
        account.signOut()
    }

    /// A client for the connected server.
    public func client(for server: ServerConnection) -> PlexClient {
        PlexClient(
            baseURL: server.baseURL, token: server.accessToken, clientInfo: clientInfo,
            transport: auth.http.transport)
    }
}
