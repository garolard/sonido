import Foundation
import SonidoKit

/// Records requests and answers them in order from a script of canned responses.
final class StubTransport: HTTPTransport, @unchecked Sendable {
    enum Reply {
        case ok(Data)
        case status(Int)
        case failure(URLError.Code)
        /// Any status with headers and a body (e.g. 429 with `Retry-After`).
        case response(Int, headers: [String: String], body: Data)
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private(set) var requests: [URLRequest] = []

    init(_ replies: [Reply]) { self.replies = replies }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let reply: Reply = lock.withLock {
            requests.append(request)
            return replies.isEmpty ? .status(500) : replies.removeFirst()
        }
        return try reply.answer(request)
    }

    var recorded: [URLRequest] { lock.withLock { requests } }
}

extension StubTransport.Reply {
    func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
        func http(_ status: Int, _ headers: [String: String]? = nil) -> URLResponse {
            HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
        }
        switch self {
        case .failure(let code): throw URLError(code)
        case .ok(let data): return (data, http(200))
        case .status(let code): return (Data(), http(code))
        case .response(let code, let headers, let body): return (body, http(code, headers))
        }
    }
}

extension URLRequest {
    func queryValue(_ name: String) -> String? {
        URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }
}

extension PlexClient {
    static func stubbed(_ transport: StubTransport) -> PlexClient {
        PlexClient(
            baseURL: URL(string: "http://192.168.1.10:32400")!,
            token: "test-token",
            clientInfo: PlexClientInfo(identifier: "test-client", deviceName: "Test Device"),
            transport: transport)
    }
}
