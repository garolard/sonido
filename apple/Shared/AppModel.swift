import Foundation
import Observation
import SonidoKit

/// App-wide state: signed out, signing in, connecting, choosing a server and library, or ready
/// with a library session.
@Observable
@MainActor
final class AppModel {
    enum Phase {
        case launching
        case signedOut
        /// Showing a code; waiting for the user to enter it at plex.tv/link.
        case awaitingCode(PlexPIN)
        case connecting
        /// Signed in; choosing the server and music library to play from.
        case setup(ServerSetupModel)
        case ready(LibrarySession)
        /// Signed in, but the server can't be reached right now.
        case offline(PlexError)
    }

    private(set) var phase: Phase = .launching
    /// Shown on the sign-in screen when something went wrong.
    private(set) var signInError: PlexError?
    /// The pickers opened from Settings over a running session (`changeServer`, `changeLibrary`).
    var presentedSetup: ServerSetupModel?
    /// The Settings screen's choices; outlive sign-out and server changes.
    let settings = AppSettings()

    /// Offline downloads (iOS only): one background session for the app's whole life.
    let downloader: BackgroundDownloader?

    @ObservationIgnored private let sessionService: SessionService
    @ObservationIgnored private var signInTask: Task<Void, Never>?

    init(deviceName: String, account: AccountStore = AccountStore(), offlineDownloads: Bool = false) {
        sessionService = SessionService(account: account, deviceName: deviceName)
        downloader = offlineDownloads ? BackgroundDownloader() : nil
    }

    var session: LibrarySession? {
        if case .ready(let session) = phase { session } else { nil }
    }

    /// On launch (and from the offline screen's retry button).
    func start() async {
        if !sessionService.account.isSignedIn {
            phase = .signedOut
            return
        }
        phase = .connecting
        do throws(PlexError) {
            if let server = try await sessionService.restoreSession() {
                if sessionService.account.musicSection == nil {
                    // Saved before libraries were: choose one (usually without asking).
                    beginSetup(at: .libraries, of: server)
                } else {
                    becomeReady(with: server)
                }
            } else {
                // No saved server, or the account lost it.
                beginSetup()
            }
        } catch .unauthorized {
            sessionService.signOut()
            phase = .signedOut
        } catch {
            // No server, but music on the device (airplane mode): open with the downloads.
            if let saved = sessionService.account.server, sessionService.account.musicSection != nil,
                await hasDownloads(for: saved)
            {
                becomeReady(with: saved, offline: true)
            } else {
                phase = .offline(error)
            }
        }
    }

    private func hasDownloads(for server: ServerConnection) async -> Bool {
        guard downloader != nil else { return false }
        let engine = DownloadEngine(directory: DownloadEngine.defaultDirectory(server: server.machineIdentifier))
        return await engine.snapshot.downloadedCount > 0
    }

    /// Gets a code, shows it, and waits. A new code is fetched automatically when one expires.
    func beginSignIn() {
        signInTask?.cancel()
        signInError = nil
        signInTask = Task {
            while !Task.isCancelled {
                do {
                    let pin = try await sessionService.startSignIn()
                    phase = .awaitingCode(pin)
                    try await sessionService.completeSignIn(pin)
                    beginSetup()
                    return
                } catch PlexError.pinExpired {
                    continue
                } catch PlexError.cancelled {
                    return
                } catch {
                    signInError = error as? PlexError ?? .unreachable
                    phase = .signedOut
                    return
                }
            }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
        phase = .signedOut
    }

    func signOut() {
        presentedSetup = nil
        session?.tearDown()
        sessionService.signOut()
        phase = .signedOut
    }

    /// Right after sign-in: single choices are made without asking. The view starts the model.
    private func beginSetup(at entry: ServerSetupModel.Entry = .servers, of server: ServerConnection? = nil) {
        let sessionService = sessionService
        phase = .setup(
            ServerSetupModel(service: sessionService, entry: entry, currentServer: server, skipsSingleChoices: true) {
                [weak self] server, section in
                sessionService.choose(server: server, section: section)
                self?.becomeReady(with: server)
            })
    }

    // MARK: Changing server or library (Settings)

    /// Opens the server picker over the running session.
    func changeServer() {
        presentSetup(at: .servers)
    }

    /// Opens the current server's library picker over the running session.
    func changeLibrary() {
        presentSetup(at: .libraries)
    }

    /// Closes the picker; the session carries on unchanged.
    func cancelSetup() {
        presentedSetup = nil
    }

    private func presentSetup(at entry: ServerSetupModel.Entry) {
        guard let session else { return }
        presentedSetup = ServerSetupModel(
            service: sessionService, entry: entry, currentServer: session.server, currentSection: session.section,
            skipsSingleChoices: false
        ) { [weak self] server, section in
            self?.switchTo(server, section)
        }
    }

    /// The same server and library change nothing. Anything else replaces the session
    /// (playback stops), as signing in again would.
    private func switchTo(_ server: ServerConnection, _ section: MusicSection) {
        presentedSetup = nil
        if let session, session.server.machineIdentifier == server.machineIdentifier, session.section == section {
            return
        }
        session?.tearDown(keepingDownloads: session?.server.machineIdentifier == server.machineIdentifier)
        sessionService.choose(server: server, section: section)
        becomeReady(with: server)
    }

    private func becomeReady(with server: ServerConnection, offline: Bool = false) {
        guard let section = sessionService.account.musicSection else { return }
        signInError = nil
        let sessionService = sessionService
        phase = .ready(
            LibrarySession(
                server: server, section: section, client: sessionService.client(for: server), settings: settings,
                downloader: downloader,
                startsOffline: offline
            ) {
                try? await sessionService.restoreSession()
            })
    }
}
