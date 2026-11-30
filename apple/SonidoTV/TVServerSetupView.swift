import SonidoDesign
import SonidoKit
import SwiftUI

/// Choosing a server, then one of its music libraries, on Apple TV: right after sign-in
/// (`TVRootView`) and from the account menu (full screen, with Cancel). Title on the left,
/// focusable capsule rows on the right, like the sign-in screen.
struct TVServerSetupView: View {
    let setup: ServerSetupModel
    /// From the account menu: Cancel instead of Sign Out.
    var onCancel: (() -> Void)?

    @Environment(AppModel.self) private var model
    @FocusState private var focus: String?

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.huge) {
            header
                .frame(width: 640, alignment: .leading)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Spacing.huge)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground(palette: .fallback) }
        .task { await setup.start() }
        .onChange(of: setup.step) { focus = initialFocus }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            Image(systemName: isLibraryStep ? "music.note.house" : "server.rack")
                .font(.sonido(.display))
                .foregroundStyle(SonidoColor.textSecondary)
            Text(title).sonidoText(.displayHero)
            Text(subtitle)
                .sonidoText(.title)
                .foregroundStyle(SonidoColor.textSecondary)
        }
    }

    private var isLibraryStep: Bool {
        switch setup.step {
        case .loadingLibraries, .libraries, .noMusicLibrary: true
        default: false
        }
    }

    private var title: String {
        switch setup.step {
        case .loadingServers, .servers: "Choose a server"
        case .loadingLibraries, .libraries: "Choose a library"
        case .noMusicLibrary: "No music library"
        case .failed: "Couldn't load your servers"
        }
    }

    private var subtitle: String {
        switch setup.step {
        case .loadingServers, .servers: "Sonido plays from one server at a time."
        case .loadingLibraries: setup.currentServer?.name ?? ""
        case .libraries(let connection, _): connection.name
        case .noMusicLibrary(let connection): "\(connection.name) has no music library."
        case .failed(let error): error.message
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            switch setup.step {
            case .loadingServers, .loadingLibraries:
                ProgressView().tint(SonidoColor.textPrimary)
            case .servers(let servers):
                ForEach(servers) { serverRow($0) }
            case .libraries(let connection, let sections):
                ForEach(sections) { section in
                    TVSetupRow(
                        systemImage: "music.note.house", title: section.title, detail: nil,
                        isCurrent: setup.isCurrent(section, on: connection), isConnecting: false
                    ) {
                        setup.select(section)
                    }
                    .focused($focus, equals: section.id)
                }
            case .noMusicLibrary:
                EmptyView()
            case .failed:
                Button("Try Again") { Task { await setup.retry() } }
                    .buttonStyle(.sonidoPrimary(height: Sizes.capsuleLarge))
                    .focused($focus, equals: Self.retryID)
            }
            actions.padding(.top, Spacing.lg)
        }
        .focusSection()
        .defaultFocus($focus, initialFocus)
    }

    private func serverRow(_ server: PlexServer) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            TVSetupRow(
                systemImage: "server.rack", title: server.name, detail: detail(for: server),
                isCurrent: setup.isCurrent(server), isConnecting: setup.connectingID == server.id
            ) {
                Task { await setup.select(server) }
            }
            .focused($focus, equals: server.id)
            .disabled(setup.connectingID != nil && setup.connectingID != server.id)
            if let error = setup.serverErrors[server.id] {
                Label(error == .serverUnreachable ? "Couldn't reach this server." : error.message,
                      systemImage: "exclamationmark.triangle")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .padding(.leading, Spacing.lg)
            }
        }
    }

    /// "Your server · Online", "Shared by friend-user · Last seen 3 days ago".
    private func detail(for server: PlexServer) -> String {
        let owner = server.owner.map { "Shared by \($0)" } ?? "Your server"
        let status: String
        if server.isOnline {
            status = "Online"
        } else if let lastSeen = server.lastSeen {
            status = "Last seen \(lastSeen.formatted(.relative(presentation: .named)))"
        } else {
            status = "Offline"
        }
        return "\(owner) · \(status)"
    }

    private var actions: some View {
        HStack(spacing: Spacing.md) {
            if isLibraryStep, setup.canGoBackToServers {
                Button {
                    Task { await setup.backToServers() }
                } label: {
                    Label("Other Servers", systemImage: "chevron.left")
                }
                .buttonStyle(.sonidoSecondary)
                .focused($focus, equals: Self.backID)
            }
            if let onCancel {
                Button("Cancel", action: onCancel)
                    .buttonStyle(.sonidoSecondary)
            } else {
                Button("Sign Out", role: .destructive) { model.signOut() }
                    .buttonStyle(.sonidoSecondary)
            }
        }
    }

    // MARK: Focus

    private static let retryID = "setup.retry"
    private static let backID = "setup.back"

    /// The current choice, else the first row (or the step's main button).
    private var initialFocus: String? {
        switch setup.step {
        case .servers(let servers):
            (servers.first(where: setup.isCurrent) ?? servers.first)?.id
        case .libraries(let connection, let sections):
            (sections.first { setup.isCurrent($0, on: connection) } ?? sections.first)?.id
        case .noMusicLibrary:
            setup.canGoBackToServers ? Self.backID : nil
        case .failed:
            Self.retryID
        case .loadingServers, .loadingLibraries:
            nil
        }
    }
}

/// A server or library: a full-width capsule that turns white when focused.
private struct TVSetupRow: View {
    let systemImage: String
    let title: String
    let detail: String?
    let isCurrent: Bool
    let isConnecting: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                Image(systemName: systemImage)
                    .font(.sonido(.title, .semibold))
                    .frame(width: Sizes.rowArt)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(title).sonidoText(.body, .semibold)
                    if let detail {
                        // Opacity rather than a colour: the capsule's label colour flips on focus.
                        Text(detail)
                            .sonidoText(.caption)
                            .opacity(0.68)
                    }
                }
                Spacer(minLength: Spacing.lg)
                if isConnecting {
                    ProgressView()
                } else if isCurrent {
                    Image(systemName: "checkmark")
                        .font(.sonido(.body, .semibold))
                        .accessibilityLabel("Selected")
                }
            }
            .padding(.vertical, Spacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.sonidoSecondary(height: Sizes.row + Spacing.lg))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
