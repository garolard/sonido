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

    /// Step 2: waits for the code to be entered, finds the server and saves everything.
    public func completeSignIn(_ pin: PlexPIN) async throws(PlexError) -> ServerConnection {
        let token = try await auth.waitForToken(pin)
        let server = try await discovery.connect(to: ownedServer(accountToken: token))
        account.accountToken = token
        account.server = server
        return server
    }

    /// On launch: reuse the saved address if it still answers, otherwise ask plex.tv again
    /// (the server's IP may have changed). `nil` means the user has to sign in.
    public func restoreSession() async throws(PlexError) -> ServerConnection? {
        guard let token = account.accountToken, let saved = account.server else { return nil }
        if await discovery.probe(saved.baseURL, token: saved.accessToken, expecting: saved.machineIdentifier) {
            return saved
        }
        let server = try await ownedServer(accountToken: token)
        let fresh = try await discovery.connect(to: server)
        account.server = fresh
        return fresh
    }

    private func ownedServer(accountToken: String) async throws(PlexError) -> PlexServer {
        guard let server = try await discovery.servers(accountToken: accountToken).first(where: \.isOwned) else {
            throw .noServer
        }
        return server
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
