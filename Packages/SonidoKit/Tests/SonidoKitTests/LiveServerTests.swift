import Foundation
import Testing
@testable import SonidoKit

/// Hits the real plex.tv and dev server. Skipped unless run through `scripts/test-live.sh`,
/// which loads `PLEX_TOKEN` from dev.env. Read-only.
@Suite("Live server", .enabled(if: ProcessInfo.processInfo.environment["PLEX_TOKEN"] != nil))
struct LiveServerTests {
    let token = ProcessInfo.processInfo.environment["PLEX_TOKEN"] ?? ""
    let http = PlexHTTP(
        transport: URLSession.shared, clientInfo: PlexClientInfo(identifier: "sonido-dev", deviceName: "Sonido tests"))

    @Test func discoversAndConnectsToOwnedServer() async throws {
        let discovery = ServerDiscovery(http: http)
        let started = ContinuousClock.now
        let connection = try await discovery.connect(to: discovery.ownedServer(accountToken: token))
        let elapsed = ContinuousClock.now - started
        print("connected to \(connection.name) via \(connection.baseURL.host() ?? "?") in \(elapsed)")
        #expect(connection.baseURL.host()?.hasPrefix("192-168-0-10") == true)
        #expect(elapsed < .seconds(3))
    }

    @Test func loadsFavoritesFromRealServer() async throws {
        let discovery = ServerDiscovery(http: http)
        let connection = try await discovery.connect(to: discovery.ownedServer(accountToken: token))
        let client = PlexClient(
            baseURL: connection.baseURL, token: connection.accessToken, clientInfo: http.clientInfo)
        let section = try #require(MusicSection.primary(in: try await client.musicSections()))
        let favorites = try await client.favorites(in: section)
        print("\(section.title): \(favorites.count) favorites, first: \(favorites.first?.title ?? "-")")
        #expect(!favorites.isEmpty)
        #expect(favorites.allSatisfy { $0.isFavorite && $0.streamPath != nil })
    }
}
