import Foundation
import Observation
import SonidoKit

/// App-wide state: signed out, signing in, connecting, or ready with a library session.
@Observable
@MainActor
final class AppModel {
    enum Phase {
        case launching
        case signedOut
        /// Showing a code; waiting for the user to enter it at plex.tv/link.
        case awaitingCode(PlexPIN)
        case connecting
        case ready(LibrarySession)
        /// Signed in, but the server can't be reached right now.
        case offline(PlexError)
    }

    private(set) var phase: Phase = .launching
    /// Shown on the sign-in screen when something went wrong.
    private(set) var signInError: PlexError?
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
                // Until the pickers arrive: saved before libraries were saved, take the first.
                if sessionService.account.musicSection == nil {
                    guard let section = try await sessionService.musicSections(on: server).first else {
                        throw .noMusicLibrary
                    }
                    sessionService.choose(server: server, section: section)
                }
                becomeReady(with: server)
            } else {
                phase = .signedOut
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
                    // Until the pickers arrive: the first server and library.
                    guard let first = try await sessionService.servers().first else { throw PlexError.noServer }
                    let server = try await sessionService.connect(to: first)
                    guard let section = try await sessionService.musicSections(on: server).first else {
                        throw PlexError.noMusicLibrary
                    }
                    sessionService.choose(server: server, section: section)
                    becomeReady(with: server)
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
        session?.tearDown()
        sessionService.signOut()
        phase = .signedOut
    }

    private func becomeReady(with server: ServerConnection, offline: Bool = false) {
        guard let section = sessionService.account.musicSection else { return }
        signInError = nil
        let sessionService = sessionService
        phase = .ready(
            LibrarySession(
                server: server, section: section, client: sessionService.client(for: server), settings: settings, downloader: downloader,
                startsOffline: offline
            ) {
                try? await sessionService.restoreSession()
            })
    }
}
