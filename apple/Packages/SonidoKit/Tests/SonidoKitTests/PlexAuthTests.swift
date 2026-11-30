import Foundation
import Testing
@testable import SonidoKit

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}

@Suite("Plex PIN sign-in")
struct PlexAuthTests {
    static let info = PlexClientInfo(identifier: "test-client", deviceName: "Test")

    /// The real "pending" poll response with an auth token filled in, as plex.tv sends it once linked.
    static func linkedPIN() throws -> Data {
        var json = try JSONSerialization.jsonObject(with: Fixture.data("plextv-pin-pending")) as! [String: Any]
        json["authToken"] = "account-token"
        return try JSONSerialization.data(withJSONObject: json)
    }

    static func auth(_ transport: any HTTPTransport, now: Date = .distantPast, sleeps: Counter? = nil) -> PlexAuth {
        var auth = PlexAuth(http: PlexHTTP(transport: transport, clientInfo: info))
        auth.now = { now }
        auth.sleep = { _ in sleeps?.increment() }
        return auth
    }

    static func pin() -> PlexPIN { PlexPIN(id: 1, code: "ABCD", expiresAt: .distantFuture) }

    @Test func createPINDecodesRealResponse() async throws {
        let transport = StubTransport([.ok(try Fixture.data("plextv-pin-created"))])
        let pin = try await Self.auth(transport).createPIN()
        #expect(pin.code.count == 4)
        #expect(pin.expiresAt > Date(timeIntervalSince1970: 1_700_000_000))
        let request = try #require(transport.recorded.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://plex.tv/api/v2/pins")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Client-Identifier") == "test-client")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == nil)
    }

    @Test func pollsUntilLinked() async throws {
        let pending = try Fixture.data("plextv-pin-pending")
        let transport = StubTransport([.ok(pending), .ok(pending), .ok(try Self.linkedPIN())])
        let sleeps = Counter()
        let token = try await Self.auth(transport, sleeps: sleeps).waitForToken(Self.pin())
        #expect(token == "account-token")
        #expect(transport.recorded.count == 3)
        #expect(sleeps.value == 2)
        #expect(transport.recorded.allSatisfy { $0.url?.path == "/api/v2/pins/1" })
    }

    @Test func keepsWaitingThroughNetworkBlips() async throws {
        let transport = StubTransport([.failure(.notConnectedToInternet), .ok(try Self.linkedPIN())])
        #expect(try await Self.auth(transport).waitForToken(Self.pin()) == "account-token")
    }

    @Test func expiredPINStopsWithoutPolling() async throws {
        let transport = StubTransport([])
        let expired = PlexPIN(id: 1, code: "ABCD", expiresAt: Date(timeIntervalSince1970: 0))
        await #expect(throws: PlexError.pinExpired) {
            try await Self.auth(transport, now: Date()).waitForToken(expired)
        }
        #expect(transport.recorded.isEmpty)
    }

    @Test func forgottenPINIsExpired() async throws {
        await #expect(throws: PlexError.pinExpired) {
            try await Self.auth(StubTransport([.status(404)])).waitForToken(Self.pin())
        }
    }

    @Test func cancellingStopsPolling() async throws {
        let pending = try Fixture.data("plextv-pin-pending")
        var auth = Self.auth(StubTransport(Array(repeating: .ok(pending), count: 10)))
        auth.sleep = { _ in throw CancellationError() }
        await #expect(throws: PlexError.cancelled) { try await auth.waitForToken(Self.pin()) }
    }
}
