import Foundation
import Network
import Observation

/// Whether the server can be reached. A network path alone isn't enough (the server may be on a
/// home network the phone has left), so each time a path appears the server is probed, and
/// probed again every `retryInterval` while there's a path but no server.
@Observable
@MainActor
public final class Connectivity {
    public private(set) var isOnline: Bool
    /// A network path exists (Wi-Fi or cellular), whether or not the server answers.
    public private(set) var hasNetwork = true
    /// The network is cellular or otherwise expensive (downloads may wait for Wi-Fi).
    public private(set) var isExpensive = false

    public struct Path: Sendable, Equatable {
        public let isSatisfied: Bool
        public let isExpensive: Bool

        public init(isSatisfied: Bool, isExpensive: Bool = false) {
            self.isSatisfied = isSatisfied
            self.isExpensive = isExpensive
        }
    }

    @ObservationIgnored private let paths: AsyncStream<Path>
    @ObservationIgnored private let probe: @Sendable () async -> Bool
    @ObservationIgnored private let retryInterval: Duration
    @ObservationIgnored private var observers: [@MainActor (Bool) -> Void] = []
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var retrying: Task<Void, Never>?
    @ObservationIgnored private var checking: Task<Void, Never>?

    public init(
        isOnline: Bool, paths: AsyncStream<Path> = Connectivity.systemPaths(),
        retryInterval: Duration = .seconds(30), probe: @escaping @Sendable () async -> Bool
    ) {
        self.isOnline = isOnline
        self.paths = paths
        self.retryInterval = retryInterval
        self.probe = probe
    }

    /// Called immediately with the current state, then whenever `isOnline` changes.
    public func addObserver(_ observer: @escaping @MainActor (Bool) -> Void) {
        observers.append(observer)
        observer(isOnline)
    }

    /// Starts following the network. Call once.
    public func start() {
        guard watching == nil else { return }
        let paths = paths
        watching = Task { [weak self] in
            for await path in paths {
                guard let self else { return }
                self.pathChanged(path)
            }
        }
    }

    public func stop() {
        watching?.cancel()
        retrying?.cancel()
        checking?.cancel()
        watching = nil
    }

    /// A request found the server gone: go offline now and keep looking for it.
    public func serverUnreachable() {
        set(false)
        if hasNetwork { retryUntilOnline() }
    }

    /// Probes the server now (the app came to the front, the user pulled to refresh…).
    public func check() async {
        guard hasNetwork else { return set(false) }
        if let checking { return await checking.value }
        let probe = probe
        let task = Task { [weak self] in
            let reachable = await probe()
            guard let self, !Task.isCancelled else { return }
            self.set(reachable && self.hasNetwork)
            if !reachable { self.retryUntilOnline() }
        }
        checking = task
        await task.value
        checking = nil
    }

    private func pathChanged(_ path: Path) {
        hasNetwork = path.isSatisfied
        isExpensive = path.isExpensive
        if path.isSatisfied {
            Task { await check() }
        } else {
            retrying?.cancel()
            retrying = nil
            set(false)
        }
    }

    private func retryUntilOnline() {
        guard retrying == nil else { return }
        let interval = retryInterval
        retrying = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard let self, !Task.isCancelled, self.hasNetwork, !self.isOnline else { break }
                await self.check()
            }
            self?.retrying = nil
        }
    }

    private func set(_ online: Bool) {
        guard online != isOnline else { return }
        isOnline = online
        for observer in observers { observer(online) }
    }

    /// The device's network path, from `NWPathMonitor`.
    public nonisolated static func systemPaths() -> AsyncStream<Path> {
        AsyncStream { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                continuation.yield(Path(isSatisfied: path.status == .satisfied, isExpensive: path.isExpensive))
            }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "com.sonido.connectivity"))
        }
    }
}
