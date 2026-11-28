import Foundation
import Testing
@testable import SonidoKit

/// Serves the real artwork fixture, slowly, counting requests.
final class ArtworkTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    let body: Data
    let status: Int

    init(body: Data, status: Int = 200) {
        self.body = body
        self.status = status
    }

    var requests: Int { lock.withLock { count } }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lock.withLock { count += 1 }
        try await Task.sleep(for: .milliseconds(50))
        return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

@Suite("Artwork loader")
struct ArtworkLoaderTests {
    static func loader(_ transport: ArtworkTransport) -> ArtworkLoader {
        ArtworkLoader(transport: transport) { path, size in URL(string: "http://server/photo?size=\(size)&url=\(path)") }
    }

    @Test func decodesRealArtwork() async throws {
        let transport = ArtworkTransport(body: try Fixture.data("artwork-120", extension: "jpg"))
        let image = await Self.loader(transport).image(path: "/thumb/1", size: .small)
        #expect(image?.width == 120)
        #expect(image?.height == 120)
    }

    @Test func memoryCacheAvoidsSecondDownload() async throws {
        let transport = ArtworkTransport(body: try Fixture.data("artwork-120", extension: "jpg"))
        let loader = Self.loader(transport)
        _ = await loader.image(path: "/thumb/1", size: .small)
        _ = await loader.image(path: "/thumb/1", size: .small)
        #expect(transport.requests == 1)
        _ = await loader.image(path: "/thumb/1", size: .medium)  // different size, different image
        #expect(transport.requests == 2)
    }

    @Test func concurrentRequestsShareOneDownload() async throws {
        let transport = ArtworkTransport(body: try Fixture.data("artwork-120", extension: "jpg"))
        let loader = Self.loader(transport)
        let images = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<10 { group.addTask { await loader.image(path: "/thumb/1", size: .small) != nil } }
            return await group.reduce(into: [Bool]()) { $0.append($1) }
        }
        #expect(images.allSatisfy { $0 })
        #expect(transport.requests == 1)
    }

    @Test func missingOrBrokenArtworkIsNil() async throws {
        #expect(await Self.loader(ArtworkTransport(body: Data())).image(path: nil, size: .small) == nil)
        #expect(await Self.loader(ArtworkTransport(body: Data("not an image".utf8))).image(path: "/x", size: .small) == nil)
        let notFound = ArtworkTransport(body: try Fixture.data("artwork-120", extension: "jpg"), status: 404)
        #expect(await Self.loader(notFound).image(path: "/x", size: .small) == nil)
    }

    @Test func failuresAreNotCached() async throws {
        let transport = ArtworkTransport(body: Data("broken".utf8))
        let loader = Self.loader(transport)
        _ = await loader.image(path: "/x", size: .small)
        _ = await loader.image(path: "/x", size: .small)
        #expect(transport.requests == 2)  // retried, not stuck on a cached failure
    }
}
