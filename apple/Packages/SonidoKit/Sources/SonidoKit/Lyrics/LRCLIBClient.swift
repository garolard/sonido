import Foundation

/// What LRCLIB knows about a track: its lyrics (LRC, or plain text), or nothing (not in the
/// database, or an instrumental). Codable so the on-device cache can keep it.
public enum LRCLIBAnswer: Codable, Sendable, Equatable {
    case lyrics(String)
    case none
}

public enum LRCLIBError: Error, Sendable, Equatable {
    /// LRCLIB asked us to wait (429 / 503 with `Retry-After`); nothing is sent until then.
    case busy(until: Date)
    case unreachable
    case http(statusCode: Int)
    case decoding
    case cancelled
}

/// The free, open lyrics database at https://lrclib.net (docs: https://lrclib.net/docs.txt). The last
/// lyrics fallback, after a sidecar `.lrc` and Plex Pass. One request per track, only for the track
/// that's playing; `Retry-After` is honoured, as the docs require.
public actor LRCLIBClient {
    public struct Configuration: Sendable, Equatable {
        /// Registered client-side app id (`Lrclib-App-Id`): public by design, raises the rate limits.
        public var appID: String?
        /// Required: the app's name, version and project link.
        public var userAgent: String
        public var baseURL: URL

        public init(
            appID: String?,
            userAgent: String = "Sonido v\(SonidoKit.version) (https://github.com/garolard/sonido)",
            baseURL: URL = URL(string: "https://lrclib.net")!
        ) {
            self.appID = appID.flatMap { $0.isEmpty ? nil : $0 }
            self.userAgent = userAgent
            self.baseURL = baseURL
        }
    }

    /// Used when LRCLIB says to wait but not for how long.
    static let defaultRetryAfter: TimeInterval = 60

    private let configuration: Configuration
    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date
    private var quietUntil: Date?

    public init(
        configuration: Configuration, transport: any HTTPTransport = URLSession.shared,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.configuration = configuration
        self.transport = transport
        self.now = now
    }

    /// `GET /api/get`. LRCLIB matches only when `duration` is within ±2 s of its record, which
    /// keeps wrong-song matches rare. Prefers synced lyrics; instrumentals have none.
    public func lookup(title: String, artist: String, album: String, duration: TimeInterval)
        async throws(LRCLIBError) -> LRCLIBAnswer
    {
        if let quietUntil, now() < quietUntil { throw .busy(until: quietUntil) }
        quietUntil = nil

        let request = try makeRequest(title: title, artist: artist, album: album, duration: duration)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch is CancellationError {
            throw .cancelled
        } catch let error as URLError where error.code == .cancelled {
            throw .cancelled
        } catch {
            throw .unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw .unreachable }
        switch http.statusCode {
        case 200:
            guard let record = try? JSONDecoder().decode(Record.self, from: data) else { throw .decoding }
            return record.answer
        case 404:
            return .none
        case 429, 503:
            let seconds = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            let until = now().addingTimeInterval(seconds ?? Self.defaultRetryAfter)
            quietUntil = until
            throw .busy(until: until)
        default:
            throw .http(statusCode: http.statusCode)
        }
    }

    private func makeRequest(title: String, artist: String, album: String, duration: TimeInterval)
        throws(LRCLIBError) -> URLRequest
    {
        guard
            var components = URLComponents(
                url: configuration.baseURL.appending(path: "api/get"), resolvingAgainstBaseURL: false)
        else { throw .decoding }
        var query = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        if !album.isEmpty { query.append(URLQueryItem(name: "album_name", value: album)) }
        query.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        components.queryItems = query
        // URLComponents leaves `+` alone, and servers read it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
        guard let url = components.url else { throw .decoding }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue(configuration.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let appID = configuration.appID { request.setValue(appID, forHTTPHeaderField: "Lrclib-App-Id") }
        return request
    }

    private struct Record: Decodable {
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?

        var answer: LRCLIBAnswer {
            if instrumental == true { return .none }
            for text in [syncedLyrics, plainLyrics] {
                if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .lyrics(text) }
            }
            return .none
        }
    }
}

/// LRCLIB answers kept on the device (Caches), per server and track. Found lyrics are kept for good;
/// "nothing" is asked again after `noneLifetime`, since LRCLIB fetches missing songs in the background.
public actor LRCLIBCache {
    public static let noneLifetime: TimeInterval = 7 * 24 * 60 * 60

    private struct Entry: Codable {
        let answer: LRCLIBAnswer
        let checked: Date
    }

    private let directory: URL?
    private let now: @Sendable () -> Date

    /// `directory` nil → Caches/Lyrics/LRCLIB.
    public init(directory: URL? = nil, now: @escaping @Sendable () -> Date = Date.init) {
        self.directory =
            directory
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "Lyrics/LRCLIB", directoryHint: .isDirectory)
        self.now = now
    }

    public func answer(server: String, trackID: String) -> LRCLIBAnswer? {
        guard let url = file(server: server, trackID: trackID), let data = try? Data(contentsOf: url),
            let entry = try? JSONDecoder().decode(Entry.self, from: data)
        else { return nil }
        if entry.answer == .none, now().timeIntervalSince(entry.checked) > Self.noneLifetime { return nil }
        return entry.answer
    }

    public func store(_ answer: LRCLIBAnswer, server: String, trackID: String) {
        guard let url = file(server: server, trackID: trackID),
            let data = try? JSONEncoder().encode(Entry(answer: answer, checked: now()))
        else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    var directoryForTests: URL? { directory }

    private func file(server: String, trackID: String) -> URL? {
        guard let directory, let server = Self.safe(server), let trackID = Self.safe(trackID) else { return nil }
        return directory.appending(path: server, directoryHint: .isDirectory).appending(path: "\(trackID).json")
    }

    /// Ids become path components: keep them to a harmless alphabet.
    private static func safe(_ id: String) -> String? {
        let cleaned = id.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return cleaned.isEmpty ? nil : cleaned
    }
}
