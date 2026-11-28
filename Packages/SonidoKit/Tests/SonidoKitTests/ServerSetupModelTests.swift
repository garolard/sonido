import Foundation
import Synchronization
import Testing
@testable import SonidoKit

/// Answers from fixed lists; servers named in `unreachable` fail to connect.
final class StubSetupService: ServerSetupService {
    let serverList: Result<[PlexServer], PlexError>
    let sections: [String: [MusicSection]]
    let unreachable: Set<String>
    private let calls = Mutex<[String]>([])

    init(
        servers: Result<[PlexServer], PlexError>, sections: [String: [MusicSection]] = [:],
        unreachable: Set<String> = []
    ) {
        serverList = servers
        self.sections = sections
        self.unreachable = unreachable
    }

    var recorded: [String] { calls.withLock { $0 } }

    func servers() async throws(PlexError) -> [PlexServer] {
        calls.withLock { $0.append("servers") }
        return try serverList.get()
    }

    func connect(to server: PlexServer) async throws(PlexError) -> ServerConnection {
        calls.withLock { $0.append("connect \(server.id)") }
        if unreachable.contains(server.id) { throw .serverUnreachable }
        return ServerSetupModelTests.connection(server.id)
    }

    func musicSections(on server: ServerConnection) async throws(PlexError) -> [MusicSection] {
        calls.withLock { $0.append("sections \(server.machineIdentifier)") }
        return sections[server.machineIdentifier] ?? []
    }
}

@MainActor
@Suite("Server setup")
struct ServerSetupModelTests {
    static let nas = PlexServer(id: "nas", name: "Home NAS")
    static let shared = PlexServer(id: "shared", name: "Shared Server", owner: "friend-user")
    static let musica = MusicSection(id: "3", title: "Música")
    static let vinyl = MusicSection(id: "7", title: "Vinyl rips")

    nonisolated static func connection(_ id: String) -> ServerConnection {
        ServerConnection(name: id, machineIdentifier: id, baseURL: URL(string: "https://\(id).plex.direct")!, accessToken: "t")
    }

    /// The model and what it finished with, if anything.
    final class Finished {
        var value: (ServerConnection, MusicSection)?
    }

    static func model(
        _ service: StubSetupService, entry: ServerSetupModel.Entry = .servers, current: (String, MusicSection)? = nil,
        skips: Bool = true
    ) -> (ServerSetupModel, Finished) {
        let finished = Finished()
        let model = ServerSetupModel(
            service: service, entry: entry, currentServer: current.map { connection($0.0) },
            currentSection: current?.1, skipsSingleChoices: skips
        ) { finished.value = ($0, $1) }
        return (model, finished)
    }

    @Test func oneServerAndOneLibraryNeedNoTaps() async {
        let service = StubSetupService(servers: .success([Self.nas]), sections: ["nas": [Self.musica]])
        let (model, finished) = Self.model(service)
        await model.start()
        #expect(finished.value?.0.machineIdentifier == "nas")
        #expect(finished.value?.1 == Self.musica)
        #expect(service.recorded == ["servers", "connect nas", "sections nas"])
    }

    @Test func twoServersShowTheListThenOneLibraryFinishes() async {
        let service = StubSetupService(servers: .success([Self.nas, Self.shared]), sections: ["shared": [Self.musica]])
        let (model, finished) = Self.model(service)
        await model.start()
        #expect(model.step == .servers([Self.nas, Self.shared]))
        #expect(finished.value == nil)
        await model.select(Self.shared)
        #expect(finished.value?.0.machineIdentifier == "shared")
        #expect(model.connectingID == nil)
    }

    @Test func twoLibrariesShowTheList() async {
        let service = StubSetupService(servers: .success([Self.nas]), sections: ["nas": [Self.musica, Self.vinyl]])
        let (model, finished) = Self.model(service)
        await model.start()
        #expect(model.step == .libraries(Self.connection("nas"), [Self.musica, Self.vinyl]))
        #expect(!model.canGoBackToServers)
        model.select(Self.vinyl)
        #expect(finished.value?.1 == Self.vinyl)
    }

    @Test func anUnreachableServerStaysInTheListWithItsError() async {
        let service = StubSetupService(
            servers: .success([Self.nas, Self.shared]), sections: ["nas": [Self.musica]], unreachable: ["shared"])
        let (model, finished) = Self.model(service)
        await model.start()
        await model.select(Self.shared)
        #expect(model.step == .servers([Self.nas, Self.shared]))
        #expect(model.serverErrors["shared"] == .serverUnreachable)
        #expect(finished.value == nil)
        await model.select(Self.nas)
        #expect(finished.value?.0.machineIdentifier == "nas")
    }

    @Test func aSingleUnreachableServerIsShownRatherThanSkipped() async {
        let service = StubSetupService(servers: .success([Self.nas]), unreachable: ["nas"])
        let (model, _) = Self.model(service)
        await model.start()
        #expect(model.step == .servers([Self.nas]))
        #expect(model.serverErrors["nas"] == .serverUnreachable)
    }

    @Test func noMusicLibraryAndBackToServers() async {
        let service = StubSetupService(servers: .success([Self.nas, Self.shared]), sections: ["nas": [Self.musica]])
        let (model, _) = Self.model(service)
        await model.start()
        await model.select(Self.shared)
        #expect(model.step == .noMusicLibrary(Self.connection("shared")))
        #expect(model.canGoBackToServers)
        await model.backToServers()
        #expect(model.step == .servers([Self.nas, Self.shared]))
        #expect(service.recorded.filter { $0 == "servers" }.count == 1)  // not loaded again
    }

    @Test func noServersFails() async {
        let (model, _) = Self.model(StubSetupService(servers: .success([])))
        await model.start()
        #expect(model.step == .failed(.noServer))
    }

    @Test func failedLoadCanBeRetried() async {
        let (model, _) = Self.model(StubSetupService(servers: .failure(.unreachable)))
        await model.start()
        #expect(model.step == .failed(.unreachable))
        await model.retry()
        #expect(model.step == .failed(.unreachable))
    }

    @Test func fromSettingsEveryListShowsAndTheCurrentChoiceIsMarked() async {
        let service = StubSetupService(servers: .success([Self.nas]), sections: ["nas": [Self.musica]])
        let (model, finished) = Self.model(service, current: ("nas", Self.musica), skips: false)
        await model.start()
        #expect(model.step == .servers([Self.nas]))
        #expect(model.isCurrent(Self.nas))
        #expect(!model.isCurrent(Self.shared))
        await model.select(Self.nas)
        #expect(model.step == .libraries(Self.connection("nas"), [Self.musica]))
        #expect(model.isCurrent(Self.musica, on: Self.connection("nas")))
        #expect(!model.isCurrent(Self.musica, on: Self.connection("shared")))
        #expect(finished.value == nil)
    }

    @Test func settingsLibraryStartsAtTheCurrentServersLibraries() async {
        let service = StubSetupService(servers: .success([Self.nas]), sections: ["nas": [Self.musica, Self.vinyl]])
        let (model, _) = Self.model(service, entry: .libraries, current: ("nas", Self.musica), skips: false)
        #expect(model.step == .loadingLibraries)
        await model.start()
        #expect(model.step == .libraries(Self.connection("nas"), [Self.musica, Self.vinyl]))
        #expect(service.recorded == ["sections nas"])
        #expect(model.canGoBackToServers)  // servers not loaded yet: might be more than one
    }

    @Test func libraryEntryWithoutACurrentServerStartsAtServers() async {
        let (model, _) = Self.model(StubSetupService(servers: .success([Self.nas])), entry: .libraries)
        #expect(model.step == .loadingServers)
    }

    @Test func switchingLibrariesOnTheSameServerIsDetected() {
        let (model, _) = Self.model(StubSetupService(servers: .success([])), current: ("nas", Self.musica), skips: false)
        #expect(model.switchesLibraryOnSameServer(to: Self.vinyl, on: Self.connection("nas")))
        #expect(!model.switchesLibraryOnSameServer(to: Self.musica, on: Self.connection("nas")))
        #expect(!model.switchesLibraryOnSameServer(to: Self.vinyl, on: Self.connection("shared")))
    }
}
