import Foundation

/// Where pending actions go once the server is back. `PlexClient` is the real one.
public protocol PendingActionsSink: Sendable {
    func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError)
    func scrobble(trackID: String) async throws(PlexError)
}

extension PlexClient: PendingActionsSink {}

/// Something that remembers a play to report later (the reporter, offline).
public protocol ScrobbleQueue: Sendable {
    func scrobble(trackID: String) async
}

/// What the user did while the server was out of reach: hearts and finished plays, kept on disk
/// and sent to Plex when it's back. For hearts the last action per track wins; plays are all
/// kept, so play counts stay right.
public actor PendingActions: ScrobbleQueue {
    public struct Heart: Codable, Sendable, Equatable {
        public let trackID: String
        public let isFavorite: Bool
    }

    public struct Scrobble: Codable, Sendable, Equatable {
        public let trackID: String
        public let date: Date
    }

    private struct Stored: Codable {
        var hearts: [Heart] = []
        var scrobbles: [Scrobble] = []
    }

    private let file: URL
    private let now: @Sendable () -> Date
    private var flushing = false
    private var stored: Stored

    public init(file: URL, now: @escaping @Sendable () -> Date = Date.init) {
        self.file = file
        self.now = now
        stored = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
    }

    /// `pending.json` in a server's downloads folder.
    public static func defaultFile(server machineIdentifier: String) -> URL {
        DownloadEngine.defaultDirectory(server: machineIdentifier).appending(path: "pending.json")
    }

    /// Hearts in the order they were last changed, oldest first.
    public var hearts: [Heart] { stored.hearts }
    public var scrobbles: [Scrobble] { stored.scrobbles }
    public var isEmpty: Bool { stored.hearts.isEmpty && stored.scrobbles.isEmpty }

    public func setFavorite(_ isFavorite: Bool, trackID: String) {
        stored.hearts.removeAll { $0.trackID == trackID }
        stored.hearts.append(Heart(trackID: trackID, isFavorite: isFavorite))
        save()
    }

    public func scrobble(trackID: String) {
        stored.scrobbles.append(Scrobble(trackID: trackID, date: now()))
        save()
    }

    /// Sends hearts, then plays, oldest first, forgetting each once Plex has it. Stops while the
    /// server is out of reach (or the token is refused) and keeps the rest for next time; an
    /// action Plex rejects otherwise (a track deleted meanwhile) is dropped. Returns whether
    /// everything went.
    @discardableResult
    public func flush(to sink: any PendingActionsSink) async -> Bool {
        guard !flushing else { return false }
        flushing = true
        defer { flushing = false }
        while let heart = stored.hearts.first {
            do throws(PlexError) {
                try await sink.setFavorite(heart.isFavorite, trackID: heart.trackID)
            } catch {
                if Self.isWorthKeeping(error) { return false }
            }
            // A newer heart for the same track may have arrived while this one was in flight.
            if stored.hearts.first == heart { stored.hearts.removeFirst() }
            save()
        }
        while let scrobble = stored.scrobbles.first {
            do throws(PlexError) {
                try await sink.scrobble(trackID: scrobble.trackID)
            } catch {
                if Self.isWorthKeeping(error) { return false }
            }
            if stored.scrobbles.first == scrobble { stored.scrobbles.removeFirst() }
            save()
        }
        return true
    }

    private static func isWorthKeeping(_ error: PlexError) -> Bool {
        switch error {
        case .unreachable, .cancelled, .unauthorized: true
        case .http(let status): status == 408 || status == 429 || status >= 500
        default: false
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(stored).write(to: file, options: .atomic)
        } catch {
            // Kept in memory; written with the next change.
        }
    }
}
