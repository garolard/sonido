import SonidoDesign
import SonidoKit
import SwiftUI

struct TVRootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.phase {
        case .launching, .connecting:
            ProgressView()
                .tint(SonidoColor.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { AmbientBackground() }
        case .setup(let setup):
            TVServerSetupView(setup: setup)
                .id(ObjectIdentifier(setup))
        case .signedOut, .awaitingCode:
            TVSignInView()
        case .offline(let error):
            TVOfflineView(error: error)
        case .ready(let session):
            TVMainView(session: session)
                .environment(session.favorites)
                .environment(session.search)
                .environment(session.library)
                .environment(session.lyrics)
                .environment(session.engine)
                .environment(session.ambient)
                .environment(\.artworkLoader, session.artwork)
                // Change Server / Change Library from the account menu.
                .fullScreenCover(
                    isPresented: Binding(get: { model.presentedSetup != nil }, set: { if !$0 { model.cancelSetup() } })
                ) {
                    if let setup = model.presentedSetup {
                        TVServerSetupView(setup: setup, onCancel: model.cancelSetup)
                            .id(ObjectIdentifier(setup))
                    }
                }
        }
    }
}

private struct TVOfflineView: View {
    let error: PlexError
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            Image(systemName: "wifi.exclamationmark")
                .font(.sonido(.display))
                .foregroundStyle(SonidoColor.textSecondary)
            Text("Server unavailable").sonidoText(.displayHero)
            Text(error.message)
                .sonidoText(.title)
                .foregroundStyle(SonidoColor.textSecondary)
            HStack(spacing: Spacing.md) {
                Button("Try Again") { Task { await model.start() } }
                    .buttonStyle(.sonidoPrimary)
                Button("Sign Out", role: .destructive) { model.signOut() }
                    .buttonStyle(.sonidoSecondary)
            }
            .padding(.top, Spacing.lg)
        }
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
    }
}
