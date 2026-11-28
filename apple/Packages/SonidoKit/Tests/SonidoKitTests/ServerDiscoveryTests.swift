import Foundation
import Testing
@testable import SonidoKit

@Suite("Server discovery")
struct ServerDiscoveryTests {
    static let nasID = "a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1"
    static let lanHTTPS = "https://192-168-0-10.0123456789abcdef0123456789abcdef.plex.direct:32400"

    static func discovery(_ transport: any HTTPTransport) -> ServerDiscovery {
        ServerDiscovery(http: PlexHTTP(transport: transport, clientInfo: PlexAuthTests.info))
    }

    static func nas() async throws -> PlexServer {
        try await discovery(StubTransport([.ok(try Fixture.data("plextv-resources"))]))
            .server(id: nasID, accountToken: "account-token")
    }

    /// Answers `/identity` as the NAS for the given hosts and fails everything else.
    static func answering(_ hosts: Set<String>, identity: Data) -> RoutingTransport {
        RoutingTransport { request in
            guard request.url?.path == "/identity", let host = request.url?.host() else { return .status(404) }
            return hosts.contains(host) ? .ok(identity) : .failure(.timedOut)
        }
    }

    @Test func listsOwnedThenSharedServersButNoClients() async throws {
        let transport = StubTransport([.ok(try Fixture.data("plextv-resources"))])
        let servers = try await Self.discovery(transport).servers(accountToken: "account-token")
        #expect(servers.map(\.name) == ["Home NAS", "Shared Server"])  // the Plexamp client is left out
        #expect(servers.map(\.isOwned) == [true, false])
        #expect(servers.map(\.owner) == [nil, "friend-user"])
        #expect(servers.allSatisfy { $0.isOnline })
        #expect(servers[0].id == Self.nasID)
        #expect(servers[0].lastSeen == (try Date("2026-11-25T21:20:30Z", strategy: .iso8601)))
        let request = try #require(transport.recorded.first)
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == "account-token")
        #expect(request.queryValue("includeHttps") == "1")
    }

    @Test func findsASharedServerByID() async throws {
        let transport = StubTransport([.ok(try Fixture.data("plextv-resources"))])
        let server = try await Self.discovery(transport)
            .server(id: "b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2", accountToken: "t")
        #expect(server.name == "Shared Server")
        #expect(server.resource.accessToken != nil)
    }

    @Test func noServerWithThatID() async throws {
        await #expect(throws: PlexError.noServer) {
            try await Self.discovery(StubTransport([.ok(try Fixture.data("plextv-resources"))]))
                .server(id: "gone", accountToken: "t")
        }
    }

    @Test func candidatesAreRankedLocalHTTPSFirstRelayLast() async throws {
        let candidates = ServerDiscovery.candidates(for: try await Self.nas().resource)
        #expect(candidates.map(\.rank) == candidates.map(\.rank).sorted())
        #expect(candidates.first?.url.scheme == "https")
        #expect(candidates.contains { $0.url.absoluteString == "http://192.168.0.10:32400" && $0.rank == 1 })
        #expect(candidates.last?.rank == 3)
        #expect(candidates.filter { $0.rank == 2 }.count == 1)  // the single remote, non-relay address
    }

    @Test func connectsToTheLANAddressThatAnswers() async throws {
        let transport = Self.answering(["192-168-0-10.0123456789abcdef0123456789abcdef.plex.direct"],
                                       identity: try Fixture.data("identity"))
        let connection = try await Self.discovery(transport).connect(to: try await Self.nas())
        #expect(connection.baseURL.absoluteString == Self.lanHTTPS)
        #expect(connection.machineIdentifier == Self.nasID)
        #expect(connection.accessToken == "REDACTED-accessToken")
        #expect(connection.name == "Home NAS")
    }

    @Test func prefersLocalEvenWhenRemoteAlsoAnswers() async throws {
        let transport = Self.answering(
            ["192-168-0-10.0123456789abcdef0123456789abcdef.plex.direct",
             "198-51-100-20.0123456789abcdef0123456789abcdef.plex.direct"],
            identity: try Fixture.data("identity"))
        #expect(try await Self.discovery(transport).connect(to: try await Self.nas()).baseURL.absoluteString == Self.lanHTTPS)
    }

    @Test func fallsBackToPlainHTTPWhenPlexDirectIsBlocked() async throws {
        let transport = Self.answering(["192.168.0.10"], identity: try Fixture.data("identity"))
        #expect(try await Self.discovery(transport).connect(to: try await Self.nas()).baseURL.absoluteString
            == "http://192.168.0.10:32400")
    }

    @Test func ignoresAServerThatIsntOurs() async throws {
        // Something answers on the LAN IP, but it's a different Plex server.
        var json = try JSONSerialization.jsonObject(with: Fixture.data("identity")) as! [String: Any]
        var container = json["MediaContainer"] as! [String: Any]
        container["machineIdentifier"] = "someone-else"
        json["MediaContainer"] = container
        let transport = Self.answering(["192.168.0.10"], identity: try JSONSerialization.data(withJSONObject: json))
        await #expect(throws: PlexError.serverUnreachable) {
            try await Self.discovery(transport).connect(to: try await Self.nas())
        }
    }
}
