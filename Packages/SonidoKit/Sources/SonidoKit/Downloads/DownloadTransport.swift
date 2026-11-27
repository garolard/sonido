import Foundation
import Synchronization

/// Something a download transfer reports.
public enum DownloadEvent: Sendable, Equatable {
    case progress(id: String, received: Int64, expected: Int64)
    /// `file` is the finished download, moved somewhere the receiver now owns.
    case finished(id: String, file: URL)
    case failed(id: String)
}

/// Moves files over the network for `DownloadStore`. The real one is a background `URLSession`
/// (`BackgroundDownloader`); tests use a fake.
public protocol DownloadTransport: Sendable {
    /// Where events go. Set once by the store that owns the transfers.
    func setHandler(_ handler: @escaping @Sendable (DownloadEvent) async -> Void)
    /// Starts a transfer. `id` comes back in its events, also after a relaunch.
    func start(_ request: URLRequest, id: String) async
    func cancel(id: String) async
    /// Transfers still going (they survive app relaunches).
    func runningIDs() async -> Set<String>
}

/// Downloads with a background `URLSession`: transfers continue while the app is suspended, and
/// the system relaunches the app to hand over finished files. One per app (one session per
/// identifier), so it outlives library sessions.
public final class BackgroundDownloader: NSObject, DownloadTransport, URLSessionDownloadDelegate {
    public static let sessionIdentifier = "com.sonido.downloads"

    private struct State {
        var handler: (@Sendable (DownloadEvent) async -> Void)?
        var backgroundEventsDone: [CheckedContinuation<Void, Never>] = []
        /// The session finished its events before anyone waited.
        var finishedEarly = false
    }

    private let state = Mutex(State())
    private let staging: URL
    private nonisolated(unsafe) var session: URLSession!

    public init(identifier: String = BackgroundDownloader.sessionIdentifier) {
        staging = FileManager.default.temporaryDirectory.appending(path: "SonidoDownloads", directoryHint: .isDirectory)
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.httpMaximumConnectionsPerHost = 3
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    public func setHandler(_ handler: @escaping @Sendable (DownloadEvent) async -> Void) {
        state.withLock { $0.handler = handler }
    }

    public func start(_ request: URLRequest, id: String) async {
        let task = session.downloadTask(with: request)
        task.taskDescription = id
        task.resume()
    }

    public func cancel(id: String) async {
        for task in await session.allTasks where task.taskDescription == id {
            task.cancel()
        }
    }

    public func runningIDs() async -> Set<String> {
        Set(await session.allTasks.filter { $0.state == .running || $0.state == .suspended }.compactMap(\.taskDescription))
    }

    /// For SwiftUI's `.backgroundTask(.urlSession(…))`: returns once the session has delivered
    /// every event the system relaunched the app for.
    public func waitForBackgroundEvents() async {
        await withCheckedContinuation { continuation in
            let done = state.withLock { state in
                if state.finishedEarly {
                    state.finishedEarly = false
                    return true
                }
                state.backgroundEventsDone.append(continuation)
                return false
            }
            if done { continuation.resume() }
        }
    }

    private func emit(_ event: DownloadEvent) {
        guard let handler = state.withLock({ $0.handler }) else { return }
        Task { await handler(event) }
    }

    // MARK: URLSessionDownloadDelegate

    public func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        guard let id = downloadTask.taskDescription else { return }
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else {
            emit(.failed(id: id))
            return
        }
        // The file at `location` is deleted when this returns: move it first.
        let destination = staging.appending(path: UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: destination)
            emit(.finished(id: id, file: destination))
        } catch {
            emit(.failed(id: id))
        }
    }

    public func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard let id = downloadTask.taskDescription else { return }
        emit(.progress(id: id, received: totalBytesWritten, expected: totalBytesExpectedToWrite))
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard error != nil, let id = task.taskDescription else { return }
        emit(.failed(id: id))
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let waiting = state.withLock { state in
            defer { state.backgroundEventsDone = [] }
            state.finishedEarly = state.backgroundEventsDone.isEmpty
            return state.backgroundEventsDone
        }
        for continuation in waiting { continuation.resume() }
    }
}
