import Foundation
import Observation

/// What the pickers need from the session: `SessionService`, or a stub in tests and previews.
public protocol ServerSetupService: Sendable {
    func servers() async throws(PlexError) -> [PlexServer]
    func connect(to server: PlexServer) async throws(PlexError) -> ServerConnection
    func musicSections(on server: ServerConnection) async throws(PlexError) -> [MusicSection]
}

extension SessionService: ServerSetupService {}

/// Choosing a server, then one of its music libraries. Used right after sign-in (where single
/// choices are made without asking) and from Settings (where every list shows).
@Observable
@MainActor
public final class ServerSetupModel {
    public enum Step: Equatable {
        case loadingServers
        case servers([PlexServer])
        case loadingLibraries
        case libraries(ServerConnection, [MusicSection])
        /// The server answered but has no music library (other than hidden ones).
        case noMusicLibrary(ServerConnection)
        /// Loading a list failed; `retry()` tries again.
        case failed(PlexError)
    }

    /// Where the flow starts.
    public enum Entry: Sendable {
        case servers
        /// The libraries of the current server (Settings › Library).
        case libraries
    }

    public private(set) var step: Step
    /// The server being connected to; its row shows a spinner.
    public private(set) var connectingID: String?
    /// Why a server couldn't be used, by server id.
    public private(set) var serverErrors: [String: PlexError] = [:]

    /// The server and library in use when the flow was opened from Settings.
    public let currentServer: ServerConnection?
    public let currentSection: MusicSection?
    /// Right after sign-in: one server or one library is used without asking.
    public let skipsSingleChoices: Bool

    @ObservationIgnored private let service: any ServerSetupService
    @ObservationIgnored private let entry: Entry
    @ObservationIgnored private let onFinish: @MainActor (ServerConnection, MusicSection) -> Void
    @ObservationIgnored private var servers: [PlexServer]?

    public init(
        service: any ServerSetupService, entry: Entry = .servers, currentServer: ServerConnection? = nil,
        currentSection: MusicSection? = nil, skipsSingleChoices: Bool,
        onFinish: @escaping @MainActor (ServerConnection, MusicSection) -> Void
    ) {
        self.service = service
        self.entry = currentServer == nil ? .servers : entry
        self.currentServer = currentServer
        self.currentSection = currentSection
        self.skipsSingleChoices = skipsSingleChoices
        self.onFinish = onFinish
        step = self.entry == .servers ? .loadingServers : .loadingLibraries
    }

    /// Loads the first list.
    public func start() async {
        switch entry {
        case .servers: await loadServers()
        case .libraries: await openLibraries(of: currentServer!)
        }
    }

    /// After `.failed`.
    public func retry() async {
        await start()
    }

    /// Connects to the server and moves on to its libraries. A server that can't be reached
    /// stays in the list with its error.
    public func select(_ server: PlexServer) async {
        guard connectingID == nil else { return }
        connectingID = server.id
        serverErrors[server.id] = nil
        defer { connectingID = nil }
        do {
            let connection = try await service.connect(to: server)
            try await showLibraries(of: connection)
        } catch {
            serverErrors[server.id] = error
            step = .servers(servers ?? [server])
        }
    }

    public func select(_ section: MusicSection) {
        guard case .libraries(let connection, _) = step else { return }
        onFinish(connection, section)
    }

    /// Whether the account has other servers to go back to.
    public var canGoBackToServers: Bool {
        (servers?.count ?? 2) > 1
    }

    public func backToServers() async {
        if let servers {
            step = .servers(servers)
        } else {
            await loadServers()
        }
    }

    public func isCurrent(_ server: PlexServer) -> Bool {
        server.id == currentServer?.machineIdentifier
    }

    public func isCurrent(_ section: MusicSection, on connection: ServerConnection) -> Bool {
        connection.machineIdentifier == currentServer?.machineIdentifier && section.id == currentSection?.id
    }

    /// Picking `section` would move to another library of the server in use. Downloads are kept
    /// per server, so a downloaded Favorites would follow the new library's favorites.
    public func switchesLibraryOnSameServer(to section: MusicSection, on connection: ServerConnection) -> Bool {
        guard let currentSection, connection.machineIdentifier == currentServer?.machineIdentifier else { return false }
        return section.id != currentSection.id
    }

    private func loadServers() async {
        step = .loadingServers
        do {
            let list = try await service.servers()
            servers = list
            if list.isEmpty {
                step = .failed(.noServer)
            } else if skipsSingleChoices, list.count == 1 {
                step = .servers(list)
                await select(list[0])
            } else {
                step = .servers(list)
            }
        } catch {
            step = .failed(error)
        }
    }

    private func openLibraries(of connection: ServerConnection) async {
        step = .loadingLibraries
        do {
            try await showLibraries(of: connection)
        } catch {
            step = .failed(error)
        }
    }

    private func showLibraries(of connection: ServerConnection) async throws(PlexError) {
        let sections = try await service.musicSections(on: connection)
        if sections.isEmpty {
            step = .noMusicLibrary(connection)
        } else if skipsSingleChoices, sections.count == 1 {
            step = .libraries(connection, sections)
            onFinish(connection, sections[0])
        } else {
            step = .libraries(connection, sections)
        }
    }
}
