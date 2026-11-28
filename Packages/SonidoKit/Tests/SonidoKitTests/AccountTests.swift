import Foundation
import Testing
@testable import SonidoKit

@Suite("Account and session")
struct AccountTests {
    static let saved = ServerConnection(
        name: "Home NAS", machineIdentifier: ServerDiscoveryTests.nasID,
        baseURL: URL(string: "https://old-address.plex.direct:32400")!, accessToken: "server-token")

    @Test func clientIdentifierIsStableAndSurvivesSignOut() {
        let account = AccountStore(store: InMemorySecureStore())
        let id = account.clientIdentifier
        #expect(account.clientIdentifier == id)
        account.accountToken = "t"
        #expect(account.isSignedIn)
        account.server = Self.saved
        account.musicSection = Self.musica
        account.signOut()
        #expect(!account.isSignedIn)
        #expect(account.accountToken == nil)
        #expect(account.server == nil)
        #expect(account.musicSection == nil)
        #expect(account.clientIdentifier == id)
    }

    static let musica = MusicSection(id: "3", title: "Música")

    @Test func serverAndLibraryRoundTrip() {
        let account = AccountStore(store: InMemorySecureStore())
        account.server = Self.saved
        account.musicSection = Self.musica
        #expect(account.server == Self.saved)
        #expect(account.musicSection == Self.musica)
    }

    @Test func aNewAddressKeepsTheLibraryAnotherServerForgetsIt() {
        let account = AccountStore(store: InMemorySecureStore())
        account.server = Self.saved
        account.musicSection = Self.musica
        account.server = ServerConnection(
            name: "Home NAS", machineIdentifier: ServerDiscoveryTests.nasID,
            baseURL: URL(string: "http://192.168.0.10:32400")!, accessToken: "server-token")
        #expect(account.musicSection == Self.musica)
        account.server = ServerConnection(
            name: "Shared Server", machineIdentifier: "b2", baseURL: URL(string: "https://b2.plex.direct")!,
            accessToken: "other")
        #expect(account.musicSection == nil)
    }

    static func session(_ account: AccountStore, _ transport: any HTTPTransport) -> SessionService {
        SessionService(account: account, deviceName: "Test", transport: transport)
    }

    @Test func restoreWithoutSignInIsNil() async throws {
        let transport = StubTransport([])
        #expect(try await Self.session(AccountStore(store: InMemorySecureStore()), transport).restoreSession() == nil)
        #expect(transport.recorded.isEmpty)
    }

    @Test func restoreReusesSavedAddressWhenItAnswers() async throws {
        let account = AccountStore(store: InMemorySecureStore())
        account.accountToken = "account-token"
        account.server = Self.saved
        let transport = ServerDiscoveryTests.answering(["old-address.plex.direct"], identity: try Fixture.data("identity"))
        #expect(try await Self.session(account, transport).restoreSession() == Self.saved)
        #expect(transport.recorded.count == 1)  // only the identity probe, no plex.tv call
    }

    @Test func restoreRediscoversWhenSavedAddressIsGone() async throws {
        let account = AccountStore(store: InMemorySecureStore())
        account.accountToken = "account-token"
        account.server = Self.saved
        let resources = try Fixture.data("plextv-resources")
        let identity = try Fixture.data("identity")
        let transport = RoutingTransport { request in
            switch (request.url?.host(), request.url?.path) {
            case ("plex.tv", "/api/v2/resources"): .ok(resources)
            case ("192.168.0.10", "/identity"): .ok(identity)
            default: .failure(.timedOut)
            }
        }
        let restored = try await Self.session(account, transport).restoreSession()
        #expect(restored?.baseURL.absoluteString == "http://192.168.0.10:32400")
        #expect(account.server == restored)
    }

    @Test func restoreFindsASharedServerByIDNotTheOwnedOne() async throws {
        let account = AccountStore(store: InMemorySecureStore())
        account.accountToken = "account-token"
        account.server = ServerConnection(
            name: "Shared Server", machineIdentifier: "b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2",
            baseURL: URL(string: "https://gone.plex.direct:32400")!, accessToken: "server-token")
        account.musicSection = Self.musica
        let resources = try Fixture.data("plextv-resources")
        var identity = try JSONSerialization.jsonObject(with: Fixture.data("identity")) as! [String: Any]
        var container = identity["MediaContainer"] as! [String: Any]
        container["machineIdentifier"] = "b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2"
        identity["MediaContainer"] = container
        let sharedIdentity = try JSONSerialization.data(withJSONObject: identity)
        let transport = RoutingTransport { request in
            switch (request.url?.host(), request.url?.path) {
            case ("plex.tv", "/api/v2/resources"): return .ok(resources)
            case (let host?, "/identity") where host != "gone.plex.direct": return .ok(sharedIdentity)
            default: return .failure(.timedOut)
            }
        }
        let restored = try await Self.session(account, transport).restoreSession()
        #expect(restored?.name == "Shared Server")
        #expect(account.server == restored)
        #expect(account.musicSection == Self.musica)  // same server, new address
    }

    @Test func restoreForgetsAServerTheAccountLost() async throws {
        let account = AccountStore(store: InMemorySecureStore())
        account.accountToken = "account-token"
        account.server = ServerConnection(
            name: "Unshared", machineIdentifier: "zz", baseURL: URL(string: "https://gone.plex.direct")!,
            accessToken: "server-token")
        account.musicSection = Self.musica
        let resources = try Fixture.data("plextv-resources")
        let transport = RoutingTransport { request in
            request.url?.host() == "plex.tv" ? .ok(resources) : .failure(.timedOut)
        }
        #expect(try await Self.session(account, transport).restoreSession() == nil)
        #expect(account.server == nil)
        #expect(account.musicSection == nil)
        #expect(account.isSignedIn)
    }

    @Test func completeSignInSavesOnlyTheToken() async throws {
        let account = AccountStore(store: InMemorySecureStore())
        let linked = try PlexAuthTests.linkedPIN()
        let transport = RoutingTransport { request in
            request.url?.path == "/api/v2/pins/1" ? .ok(linked) : .failure(.timedOut)
        }
        try await Self.session(account, transport).completeSignIn(PlexAuthTests.pin())
        #expect(account.accountToken == "account-token")
        #expect(account.server == nil)
        #expect(account.isSignedIn)
    }

    @Test func listsServersConnectsAndChooses() async throws {
        let account = AccountStore(store: InMemorySecureStore())
        account.accountToken = "account-token"
        let resources = try Fixture.data("plextv-resources")
        let identity = try Fixture.data("identity")
        let sections = try Fixture.data("sections")
        let transport = RoutingTransport { request in
            switch (request.url?.host(), request.url?.path) {
            case ("plex.tv", "/api/v2/resources"): .ok(resources)
            case ("192-168-0-10.0123456789abcdef0123456789abcdef.plex.direct", "/identity"): .ok(identity)
            case ("192-168-0-10.0123456789abcdef0123456789abcdef.plex.direct", "/library/sections"): .ok(sections)
            default: .failure(.timedOut)
            }
        }
        let session = Self.session(account, transport)
        let servers = try await session.servers()
        #expect(servers.map(\.name) == ["Home NAS", "Shared Server"])
        let server = try await session.connect(to: servers[0])
        #expect(server.baseURL.absoluteString == ServerDiscoveryTests.lanHTTPS)
        #expect(account.server == nil)  // connecting saves nothing
        let libraries = try await session.musicSections(on: server)
        #expect(libraries == [Self.musica])  // Audiolibros is hidden
        session.choose(server: server, section: libraries[0])
        #expect(account.server == server)
        #expect(account.musicSection == Self.musica)
    }
}
