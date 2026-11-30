import Foundation
import Observation
import os

/// Where a downloaded track's artwork and lyrics copies come from.
public protocol DownloadExtrasSource: Sendable {
    /// A square JPEG of `path`, `size` pixels per side, or nil if it couldn't be fetched.
    func artwork(path: String, size: Int) async -> Data?
    func lyrics(for track: Track) async throws(PlexError) -> Lyrics?
}

/// The real extras: Plex's artwork transcoder and the app's lyrics chain.
public struct PlexDownloadExtras: DownloadExtrasSource {
    private let client: PlexClient
    private let lyricsService: any LyricsService
    private let transport: any HTTPTransport

    public init(client: PlexClient, lyrics: any LyricsService, transport: any HTTPTransport = URLSession.shared) {
        self.client = client
        self.lyricsService = lyrics
        self.transport = transport
    }

    public func artwork(path: String, size: Int) async -> Data? {
        guard let url = client.artworkURL(path: path, size: size),
            let (data, response) = try? await transport.data(for: URLRequest(url: url)),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return data
    }

    public func lyrics(for track: Track) async throws(PlexError) -> Lyrics? {
        try await lyricsService.lyrics(for: track)
    }
}

/// Offline downloads for the UI: pins, their progress, and which tracks are on disk. Keeps a few
/// transfers going at a time, in pin order; after each audio file it saves the track's artwork
/// and lyrics. A failed track is retried a few times with a growing pause, then waits for
/// `resume()` (app foregrounded, pin refreshed).
@Observable
@MainActor
public final class DownloadStore {
    public enum PinState: Equatable, Sendable {
        case notPinned
        case downloading(done: Int, total: Int)
        case downloaded(total: Int)
    }

    /// What's pinned and on disk, as of the last change.
    public private(set) var manifest = DownloadManifest()
    /// Fraction received per track being downloaded.
    public var persistenceError: DownloadError?
    public private(set) var progress: [Track.ID: Double] = [:]
    /// Whether `refresh` follows collections. Off while offline: the lists screens show then come
    /// from the downloads themselves, and following them would drop what isn't downloaded yet.
    @ObservationIgnored public var followsCollections = true

    @ObservationIgnored private var stopped = false
    @ObservationIgnored private let engine: DownloadEngine
    @ObservationIgnored private let transport: any DownloadTransport
    @ObservationIgnored private let request: @Sendable (Track) -> URLRequest?
    @ObservationIgnored private let extras: any DownloadExtrasSource
    @ObservationIgnored private let allowsCellular: @MainActor () -> Bool
    @ObservationIgnored private let maxTransfers: Int
    /// Transfers started (or adopted after a relaunch), by transport id.
    @ObservationIgnored private var inFlight: [String: Track] = [:]
    /// Tracks waiting out a failure: not started again until their retry (or `resume()`).
    @ObservationIgnored private var failed: Set<Track.ID> = []
    /// Failures in a row per track, for the retry pause.
    @ObservationIgnored private var attempts: [Track.ID: Int] = [:]
    @ObservationIgnored private let retryDelay: @Sendable (Int) -> Duration
    @ObservationIgnored private var savingExtras: [Track.ID: Task<Void, Never>] = [:]
    /// Events and commands run one after another, so the manifest never races itself.
    @ObservationIgnored private var work: Task<Void, Never>?

    public static let artworkSizes = ArtworkSize.allCases.map(\.rawValue)
    /// Automatic retries per track before it waits for `resume()`.
    public static let maxRetries = 4

    /// 15 s, 30 s, 1 min, 2 min.
    public static let defaultRetryDelay: @Sendable (Int) -> Duration = { attempt in
        .seconds(15 * (1 << min(attempt - 1, 4)))
    }

    private static let log = Logger(subsystem: "com.sonido", category: "downloads")

    public init(
        engine: DownloadEngine, transport: any DownloadTransport, extras: any DownloadExtrasSource,
        allowsCellular: @escaping @MainActor () -> Bool, maxTransfers: Int = 3,
        retryDelay: @escaping @Sendable (Int) -> Duration = DownloadStore.defaultRetryDelay,
        request: @escaping @Sendable (Track) -> URLRequest?
    ) {
        self.retryDelay = retryDelay
        self.engine = engine
        self.transport = transport
        self.extras = extras
        self.allowsCellular = allowsCellular
        self.maxTransfers = maxTransfers
        self.request = request
        transport.setHandler { [weak self] event in
            guard let self else {
                if case .finished(_, let file) = event { try? FileManager.default.removeItem(at: file) }
                return
            }
            await self.receive(event)
        }
        enqueue { store in await store.load() }
    }

    // MARK: Reading

    public func state(of pin: DownloadPin) -> PinState {
        guard let collection = manifest.collection(pin) else { return .notPinned }
        let playable = collection.trackIDs.filter { manifest.entries[$0]?.track.streamPath != nil }
        let done = playable.count { manifest.entries[$0]?.isDownloaded == true }
        return done == playable.count
            ? .downloaded(total: playable.count) : .downloading(done: done, total: playable.count)
    }

    /// How far a pin is, counting the part of each track already received (for the ring).
    public func fraction(of pin: DownloadPin) -> Double {
        guard let collection = manifest.collection(pin) else { return 0 }
        let playable = collection.trackIDs.filter { manifest.entries[$0]?.track.streamPath != nil }
        guard !playable.isEmpty else { return 1 }
        let received = playable.reduce(0.0) { sum, id in
            sum + (manifest.entries[id]?.isDownloaded == true ? 1 : (progress[id] ?? 0))
        }
        return received / Double(playable.count)
    }

    /// What a pin has on disk (for "Remove Download?"). Tracks another pin also holds count too.
    public func downloadedSize(of pin: DownloadPin) -> (count: Int, bytes: Int64) {
        let entries = (manifest.collection(pin)?.trackIDs ?? []).uniqued().compactMap { manifest.entries[$0] }
            .filter(\.isDownloaded)
        return (entries.count, entries.reduce(0) { $0 + $1.size })
    }

    public func isDownloaded(_ track: Track) -> Bool {
        manifest.entries[track.id]?.isDownloaded == true
    }

    /// The downloaded file, if there is one (plays instead of streaming).
    public func localURL(for track: Track) -> URL? {
        manifest.entries[track.id]?.file.map { engine.directory.appending(path: $0) }
    }

    /// A saved artwork image (synchronous, for the artwork loader).
    public nonisolated func artworkFile(path: String, size: Int) -> URL? {
        engine.artworkFile(path: path, size: size)
    }

    /// Saved lyrics: nil when there's no copy, `.some(nil)` when the track has none.
    public func savedLyrics(for track: Track) async -> Lyrics?? {
        await engine.lyrics(for: track.id)
    }

    public var downloadedBytes: Int64 { manifest.downloadedBytes }
    public var downloadedCount: Int { manifest.downloadedCount }
    public var isEmpty: Bool { manifest.collections.isEmpty }

    // MARK: Commands

    /// Pins a collection with its current tracks and starts downloading.
    public func pin(_ pin: DownloadPin, title: String, artworkPath: String?, tracks: [Track]) async {
        await run { store in
            do throws(DownloadError) {
                try await store.engine.pin(pin, title: title, artworkPath: artworkPath, tracks: tracks)
            } catch {
                store.persistenceError = error
                return
            }
            await store.reload()
            await store.cancelUnwanted()
            store.clearFailures()
            await store.schedule()
        }
    }

    /// The collection was loaded again: follow it if it's pinned (adds download, removals go).
    public func refresh(_ pin: DownloadPin, title: String, artworkPath: String?, tracks: [Track]) async {
        guard followsCollections, manifest.isPinned(pin) else { return }
        await self.pin(pin, title: title, artworkPath: artworkPath, tracks: tracks)
    }

    public func unpin(_ pin: DownloadPin) async {
        await run { store in
            do throws(DownloadError) { try await store.engine.unpin(pin) } catch {
                store.persistenceError = error
                return
            }
            await store.reload()
            await store.cancelUnwanted()
            await store.schedule()
        }
    }

    public func removeAll() async {
        await run { store in
            do throws(DownloadError) { try await store.engine.removeAll() } catch {
                store.persistenceError = error
                return
            }
            await store.reload()
            await store.cancelUnwanted()
        }
    }

    /// Retries what failed and fills free transfer slots.
    public func resume() async {
        await run { store in
            store.clearFailures()
            await store.schedule()
        }
    }

    /// The cellular switch changed: restart transfers with the new rule.
    public func networkRulesChanged() async {
        await run { store in
            for id in store.inFlight.keys { await store.transport.cancel(id: id) }
            store.inFlight = [:]
            store.progress = [:]
            await store.schedule()
        }
    }

    // MARK: Internals

    func receive(_ event: DownloadEvent) async {
        if case .progress(let id, let received, let expected) = event {
            if let track = inFlight[id], expected > 0 { progress[track.id] = Double(received) / Double(expected) }
            return
        }
        await run { store in await store.handle(event) }
        if stopped, case .finished(_, let file) = event { try? FileManager.default.removeItem(at: file) }
    }

    private func handle(_ event: DownloadEvent) async {
        guard !stopped else {
            if case .finished(_, let file) = event { try? FileManager.default.removeItem(at: file) }
            return
        }
        switch event {
        case .progress:
            break
        case .finished(let id, let file):
            guard let (trackID, part) = parseOwned(id) else {
                try? FileManager.default.removeItem(at: file)
                return
            }
            inFlight[id] = nil
            progress[trackID] = nil
            do throws(DownloadError) {
                if try await engine.store(trackID, part: part, from: file) { attempts[trackID] = nil }
            } catch {
                try? FileManager.default.removeItem(at: file)
                persistenceError = error
                noteFailure(trackID, what: "store (\(error))")
            }
            await reload()
        case .failed(let id):
            // A cancelled transfer was already forgotten; anything else is a real failure.
            guard let track = inFlight.removeValue(forKey: id) else { return }
            let trackID = track.id
            progress[trackID] = nil
            noteFailure(trackID, what: "download")
        }
        await schedule()
    }

    private func load() async {
        await reload()
        for id in await transport.runningIDs() {
            if let (trackID, part) = parseOwned(id), let track = manifest.entries[trackID]?.track,
                track.streamPath == part
            {
                inFlight[id] = track
            } else {
                await transport.cancel(id: id)
            }
        }
        await schedule()
    }

    private func reload() async {
        manifest = await engine.snapshot
    }

    /// Fills free transfer slots with pending tracks, then saves missing extras.
    private func schedule() async {
        guard !stopped else { return }
        let busy = Set(inFlight.values.map(\.id))
        for track in manifest.pending where inFlight.count < maxTransfers {
            guard !busy.contains(track.id), !failed.contains(track.id), var request = request(track),
                let part = track.streamPath
            else { continue }
            let cellular = allowsCellular()
            request.allowsCellularAccess = cellular
            request.allowsExpensiveNetworkAccess = cellular
            request.allowsConstrainedNetworkAccess = cellular
            let id = Self.id(directory: engine.directory, trackID: track.id, part: part)
            inFlight[id] = track
            progress[track.id] = 0
            await transport.start(request, id: id)
        }
        // One extras job at a time also shares album artwork through the saved files.
        if savingExtras.isEmpty, let track = manifest.pendingExtras.first(where: { !failed.contains($0.id) }) {
            savingExtras[track.id] = Task { await self.saveExtras(track) }
        }
    }

    /// Artwork and lyrics for one downloaded track. Runs beside the transfers (it's small), not
    /// in the work queue. Lyrics are required (a failure retries later); missing artwork isn't.
    private func saveExtras(_ track: Track) async {
        defer {
            savingExtras[track.id] = nil
            enqueue { store in await store.schedule() }
        }
        let lyrics: Lyrics?
        do throws(PlexError) {
            lyrics = try await extras.lyrics(for: track)
        } catch {
            noteFailure(track.id, what: "lyrics (\(error))")
            return
        }
        var artwork: [DownloadEngine.ArtworkCopy] = []
        let paths = [track.artworkPath].compactMap { $0 }
        for path in paths {
            for size in Self.artworkSizes {
                if engine.artworkFile(path: path, size: size) != nil { continue }
                if let data = await extras.artwork(path: path, size: size) {
                    artwork.append(.init(path: path, size: size, data: data))
                }
            }
        }
        await run { store in
            do throws(DownloadError) {
                try await store.engine.storeExtras(track.id, lyrics: lyrics, artwork: artwork)
            } catch {
                store.persistenceError = error
                store.noteFailure(track.id, what: "save extras")
            }
            await store.reload()
        }
    }

    /// Holds a failed track back, and retries it after a pause unless it failed too often.
    private func noteFailure(_ trackID: Track.ID, what: String) {
        let attempt = (attempts[trackID] ?? 0) + 1
        attempts[trackID] = attempt
        failed.insert(trackID)
        Self.log.error("\(what, privacy: .public) failed for track \(trackID, privacy: .public), attempt \(attempt)")
        guard attempt <= Self.maxRetries else { return }
        let delay = retryDelay(attempt)
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            await self?.run { store in
                // A resume or pin in the meantime already let it go.
                guard store.attempts[trackID] == attempt, store.failed.remove(trackID) != nil else { return }
                await store.schedule()
            }
        }
    }

    private func clearFailures() {
        failed = []
        attempts = [:]
    }

    /// Stops transfers for tracks no pin wants any more.
    private func cancelUnwanted() async {
        for (id, track) in inFlight where manifest.entries[track.id] == nil {
            inFlight[id] = nil
            progress[track.id] = nil
            await transport.cancel(id: id)
        }
    }

    private func run(_ operation: @escaping @MainActor (DownloadStore) async -> Void) async {
        enqueue(operation)
        await work?.value
    }

    private func enqueue(_ operation: @escaping @MainActor (DownloadStore) async -> Void) {
        let previous = work
        work = Task { [weak self] in
            await previous?.value
            guard let self, !self.stopped else { return }
            await operation(self)
        }
    }

    /// Waits for queued work (tests).
    func settle() async {
        repeat {
            await work?.value
            for task in Array(savingExtras.values) { await task.value }
            await Task.yield()
        } while !savingExtras.isEmpty
    }

    /// Stop the old store before another session takes over its transport.
    public func stop(cancelTransfers: Bool = true) {
        stopped = true
        for task in savingExtras.values { task.cancel() }
        let ids = Array(inFlight.keys)
        inFlight = [:]
        let transport = transport
        if cancelTransfers { Task { for id in ids { await transport.cancel(id: id) } } }
    }

    private func parseOwned(_ id: String) -> (trackID: String, part: String)? {
        let prefix = Self.owner(engine.directory) + " "
        guard id.hasPrefix(prefix) else { return nil }
        return Self.parse(String(id.dropFirst(prefix.count)))
    }

    private static func owner(_ directory: URL) -> String {
        Data(directory.standardizedFileURL.path.utf8).base64EncodedString()
    }

    /// Transfer ids carry the Part key, so a relaunch knows what an adopted transfer is.
    static func id(directory: URL, trackID: String, part: String) -> String { "\(owner(directory)) \(trackID) \(part)" }

    static func parse(_ id: String) -> (trackID: String, part: String) {
        let pieces = id.split(separator: " ", maxSplits: 1)
        return (String(pieces.first ?? ""), pieces.count > 1 ? String(pieces[1]) : "")
    }
}
