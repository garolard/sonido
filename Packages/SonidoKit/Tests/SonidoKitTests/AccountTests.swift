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
        account.server = Self.saved
        #expect(account.isSignedIn)
        account.signOut()
        #expect(!account.isSignedIn)
        #expect(account.accountToken == nil)
        #expect(account.server == nil)
        #expect(account.clientIdentifier == id)
    }

    @Test func serverRoundTrips() {
        let account = AccountStore(store: InMemorySecureStore())
        account.server = Self.saved
        #expect(account.server == Self.saved)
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

    @Test func completeSignInSavesTokenAndServer() async throws {
        let account = AccountStore(store: InMemorySecureStore())
        let resources = try Fixture.data("plextv-resources")
        let identity = try Fixture.data("identity")
        let linked = try PlexAuthTests.linkedPIN()
        let transport = RoutingTransport { request in
            switch (request.url?.host(), request.url?.path) {
            case ("plex.tv", "/api/v2/pins/1"): .ok(linked)
            case ("plex.tv", "/api/v2/resources"): .ok(resources)
            case ("192-168-0-10.0123456789abcdef0123456789abcdef.plex.direct", "/identity"): .ok(identity)
            default: .failure(.timedOut)
            }
        }
        let server = try await Self.session(account, transport).completeSignIn(PlexAuthTests.pin())
        #expect(server.baseURL.absoluteString == ServerDiscoveryTests.lanHTTPS)
        #expect(account.accountToken == "account-token")
        #expect(account.server == server)
        #expect(account.isSignedIn)
    }
}
