import SonidoDesign
import SonidoKit
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.phase {
        case .launching, .connecting:
            ProgressView()
                .controlSize(.large)
                .tint(SonidoColor.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { AmbientBackground() }
        case .setup:
            // Placeholder until the pickers land.
            ProgressView()
                .tint(SonidoColor.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { AmbientBackground() }
        case .signedOut, .awaitingCode:
            SignInView()
        case .offline(let error):
            OfflineView(error: error)
        case .ready(let session):
            MainView(session: session)
                .environment(session.favorites)
                .environment(session.search)
                .environment(session.library)
                .environment(session.lyrics)
                .environment(session.engine)
                .environment(session.ambient)
                .environment(session.downloads)
                .environment(session.connectivity)
                .environment(\.artworkLoader, session.artwork)
        }
    }
}

private struct OfflineView: View {
    let error: PlexError
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Spacing.lg) {
            Image(systemName: "wifi.exclamationmark")
                .font(.sonido(.display))
                .foregroundStyle(SonidoColor.textSecondary)
            VStack(spacing: Spacing.xs) {
                Text("Server unavailable").sonidoText(.display)
                Text(error.message)
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            VStack(spacing: Spacing.sm) {
                Button("Try Again") { Task { await model.start() } }
                    .buttonStyle(.sonidoPrimary(height: Sizes.capsuleLarge))
                Button("Sign Out", role: .destructive) { model.signOut() }
                    .buttonStyle(.sonidoSecondary)
            }
        }
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
    }
}
