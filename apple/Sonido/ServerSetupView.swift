import SonidoDesign
import SonidoKit
import SwiftUI

/// Choosing a server, then one of its music libraries: right after sign-in (`RootView`) and
/// from Settings (full screen, with Cancel). Rows sit in token cards over the fallback room,
/// since there's no artwork yet.
struct ServerSetupView: View {
    let setup: ServerSetupModel
    /// From Settings: a Cancel button instead of Sign Out.
    var onCancel: (() -> Void)?
    /// Favorites is downloaded: switching libraries on the same server warns first.
    var favoritesPinned = false

    @Environment(AppModel.self) private var model
    @State private var pendingSwitch: PendingSwitch?

    /// A library pick waiting for the downloads warning.
    private struct PendingSwitch {
        let connection: ServerConnection
        let section: MusicSection
    }

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.xl)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground(palette: .fallback) }
        .task { await setup.start() }
        .animation(.default, value: stepKind)
        .confirmationDialog(
            "Change Library?",
            isPresented: Binding(get: { pendingSwitch != nil }, set: { if !$0 { pendingSwitch = nil } }),
            titleVisibility: .visible,
            presenting: pendingSwitch
        ) { pending in
            Button("Change Library", role: .destructive) { setup.select(pending.section) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(
                "Downloaded favorites from \(setup.currentSection?.title ?? "this library") will be removed. "
                    + "Downloaded playlists and albums stay.")
        }
    }

    // MARK: Steps

    @ViewBuilder private var content: some View {
        switch setup.step {
        case .loadingServers:
            loading("Choose a server", subtitle: "Finding your servers…")
        case .loadingLibraries:
            loading("Choose a library", subtitle: setup.currentServer?.name ?? "")
        case .servers(let servers):
            serverList(servers)
        case .libraries(let connection, let sections):
            libraryList(connection, sections)
        case .noMusicLibrary(let connection):
            message(
                systemImage: "music.note.house", title: "No music library",
                text: "\(connection.name) has no music library.", retries: false)
        case .failed(let error):
            message(
                systemImage: "wifi.exclamationmark", title: "Couldn't load your servers", text: error.message,
                retries: true)
        }
    }

    private func loading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            header(title, subtitle: subtitle)
            ProgressView()
                .controlSize(.large)
                .tint(SonidoColor.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.top, Spacing.xxl)
        }
    }

    private func serverList(_ servers: [PlexServer]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            header("Choose a server", subtitle: "Sonido plays from one server at a time.")
            card {
                ForEach(Array(servers.enumerated()), id: \.element.id) { index, server in
                    if index > 0 { divider }
                    serverRow(server)
                }
            }
            footer
        }
    }

    private func libraryList(_ connection: ServerConnection, _ sections: [MusicSection]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            if setup.canGoBackToServers { backButton }
            header("Choose a library", subtitle: connection.name)
            card {
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    if index > 0 { divider }
                    SetupRow(
                        systemImage: "music.note.house", title: section.title, detail: nil,
                        trailing: setup.isCurrent(section, on: connection) ? .current : .chevron
                    ) {
                        pick(section, on: connection)
                    }
                }
            }
            footer
        }
    }

    private func message(systemImage: String, title: String, text: String, retries: Bool) -> some View {
        MessageView(systemImage: systemImage, title: title, message: text) {
            VStack(spacing: Spacing.sm) {
                if retries {
                    Button("Try Again") { Task { await setup.retry() } }
                        .buttonStyle(.sonidoPrimary(height: Sizes.capsuleLarge))
                } else if setup.canGoBackToServers {
                    Button("Other Servers") { Task { await setup.backToServers() } }
                        .buttonStyle(.sonidoPrimary(height: Sizes.capsuleLarge))
                }
                leaveButton
            }
            .padding(.top, Spacing.sm)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.xxl)
    }

    // MARK: Rows

    private func serverRow(_ server: PlexServer) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SetupRow(
                systemImage: "server.rack", title: server.name, detail: detail(for: server),
                trailing: setup.connectingID == server.id ? .connecting : setup.isCurrent(server) ? .current : .chevron
            ) {
                Task { await setup.select(server) }
            }
            .disabled(setup.connectingID != nil)
            if let error = setup.serverErrors[server.id] {
                Label(error == .serverUnreachable ? "Couldn't reach this server." : error.message,
                      systemImage: "exclamationmark.triangle")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .padding(.leading, Sizes.rowArt + Spacing.sm)
                    .padding(.bottom, Spacing.sm)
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

    private func pick(_ section: MusicSection, on connection: ServerConnection) {
        if favoritesPinned, setup.switchesLibraryOnSameServer(to: section, on: connection) {
            pendingSwitch = PendingSwitch(connection: connection, section: section)
        } else {
            setup.select(section)
        }
    }

    // MARK: Pieces

    private func header(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .sonidoText(.display)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .sonidoText(.body)
                .foregroundStyle(SonidoColor.textSecondary)
        }
    }

    private var backButton: some View {
        Button {
            Task { await setup.backToServers() }
        } label: {
            Label("Servers", systemImage: "chevron.left")
        }
        .buttonStyle(.sonidoSecondary(height: Sizes.chip))
    }

    private var footer: some View {
        leaveButton.frame(maxWidth: .infinity)
    }

    /// Sign Out during first setup, Cancel from Settings.
    @ViewBuilder private var leaveButton: some View {
        if let onCancel {
            Button("Cancel", action: onCancel)
                .buttonStyle(.sonidoSecondary)
        } else {
            Button("Sign Out", role: .destructive) { model.signOut() }
                .buttonStyle(.sonidoSecondary)
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.xs)
        .background {
            RoundedRectangle(cornerRadius: Radius.card).fill(SonidoColor.fillSubtle)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card).strokeBorder(SonidoColor.hairline, lineWidth: 1)
        }
    }

    private var divider: some View {
        Rectangle().fill(SonidoColor.hairline).frame(height: 1)
    }

    /// For the step-change animation.
    private var stepKind: Int {
        switch setup.step {
        case .loadingServers: 0
        case .servers: 1
        case .loadingLibraries: 2
        case .libraries: 3
        case .noMusicLibrary: 4
        case .failed: 5
        }
    }
}

/// A tappable server or library: icon tile, name, optional detail, and a trailing mark.
private struct SetupRow: View {
    enum Trailing {
        case chevron
        case current
        case connecting
    }

    let systemImage: String
    let title: String
    let detail: String?
    let trailing: Trailing
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.sm) {
                Image(systemName: systemImage)
                    .font(.sonido(.title, .semibold))
                    .foregroundStyle(SonidoColor.textSecondary)
                    .frame(width: Sizes.rowArt, height: Sizes.rowArt)
                    .background {
                        RoundedRectangle(cornerRadius: Radius.artRow).fill(SonidoColor.fillSubtle)
                    }
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(title).sonidoText(.body, .semibold)
                    if let detail {
                        Text(detail)
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                }
                Spacer(minLength: 0)
                trailingMark
            }
            .frame(minHeight: Sizes.row)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(trailing == .current ? .isSelected : [])
    }

    @ViewBuilder private var trailingMark: some View {
        switch trailing {
        case .chevron:
            Image(systemName: "chevron.right")
                .font(.sonido(.caption, .semibold))
                .foregroundStyle(SonidoColor.textTertiary)
        case .current:
            Image(systemName: "checkmark")
                .font(.sonido(.body, .semibold))
                .accessibilityLabel("Selected")
        case .connecting:
            ProgressView()
                .tint(SonidoColor.textPrimary)
                .accessibilityLabel("Connecting")
        }
    }
}

#Preview("Servers") {
    ServerSetupView(
        setup: ServerSetupModel(
            service: PreviewSetupService(), skipsSingleChoices: false, onFinish: { _, _ in }))
        .environment(AppModel(deviceName: "Preview", account: AccountStore(store: InMemorySecureStore())))
}

/// Two servers (one shared and offline), each with two libraries.
private struct PreviewSetupService: ServerSetupService {
    func servers() async throws(PlexError) -> [PlexServer] {
        [
            PlexServer(id: "nas", name: "Home NAS"),
            PlexServer(
                id: "friend", name: "Shared Server", owner: "friend-user", isOnline: false,
                lastSeen: .now.addingTimeInterval(-3 * 86_400)),
        ]
    }

    func connect(to server: PlexServer) async throws(PlexError) -> ServerConnection {
        ServerConnection(
            name: server.name, machineIdentifier: server.id, baseURL: URL(string: "http://127.0.0.1:32400")!,
            accessToken: "")
    }

    func musicSections(on server: ServerConnection) async throws(PlexError) -> [MusicSection] {
        [MusicSection(id: "3", title: "Música"), MusicSection(id: "7", title: "Vinyl rips")]
    }
}
