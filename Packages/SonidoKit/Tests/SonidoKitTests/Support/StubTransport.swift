import Foundation
import SonidoKit

/// Records requests and answers them in order from a script of canned responses.
final class StubTransport: HTTPTransport, @unchecked Sendable {
    enum Reply {
        case ok(Data)
        case status(Int)
        case failure(URLError.Code)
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
        switch reply {
        case .failure(let code):
            throw URLError(code)
        case .ok(let data):
            return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        case .status(let code):
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
    }

    var recorded: [URLRequest] { lock.withLock { requests } }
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
