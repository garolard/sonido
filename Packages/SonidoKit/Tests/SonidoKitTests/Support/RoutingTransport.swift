import Foundation
import SonidoKit

/// Answers each request from a closure, so tests can respond per URL (e.g. per server address).
final class RoutingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [URLRequest] = []
    private let route: @Sendable (URLRequest) -> StubTransport.Reply

    init(_ route: @escaping @Sendable (URLRequest) -> StubTransport.Reply) { self.route = route }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lock.withLock { log.append(request) }
        switch route(request) {
        case .failure(let code): throw URLError(code)
        case .ok(let data):
            return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        case .status(let code):
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
    }

    var recorded: [URLRequest] { lock.withLock { log } }
}
