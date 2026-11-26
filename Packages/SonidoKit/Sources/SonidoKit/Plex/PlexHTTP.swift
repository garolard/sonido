import Foundation

/// The network seam: production uses `URLSession`, tests use a stub.
public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: HTTPTransport {}

/// Builds Plex requests (headers, token), sends them and maps failures to `PlexError`.
struct PlexHTTP: Sendable {
    let transport: any HTTPTransport
    let clientInfo: PlexClientInfo

    enum Method: String { case get = "GET", post = "POST", put = "PUT" }

    func request(_ method: Method, _ url: URL, token: String?) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.timeoutInterval = 15
        for (field, value) in clientInfo.headers(token: token) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        return request
    }

    /// Sends the request and returns the body of a 2xx response.
    @discardableResult
    func send(_ request: URLRequest) async throws(PlexError) -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch {
            throw .unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw .unreachable }
        switch http.statusCode {
        case 200..<300: return data
        case 401: throw .unauthorized
        default: throw .http(statusCode: http.statusCode)
        }
    }

    func decode<T: Decodable>(_ type: T.Type, from request: URLRequest) async throws(PlexError) -> T {
        let data = try await send(request)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw .decoding(String(describing: error))
        }
    }
}

extension URL {
    /// Resolves a Plex path (which may already carry a query, e.g. a `key`) against a server
    /// base URL and appends extra query items.
    func plexURL(path: String, query: [URLQueryItem] = []) throws(PlexError) -> URL {
        guard let resolved = URL(string: path, relativeTo: self)?.absoluteURL,
            var components = URLComponents(url: resolved, resolvingAgainstBaseURL: false)
        else { throw .invalidURL }
        if !query.isEmpty {
            components.queryItems = (components.queryItems ?? []) + query
        }
        guard let url = components.url else { throw .invalidURL }
        return url
    }
}
