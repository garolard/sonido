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
        case .signedOut, .awaitingCode:
            SignInView()
        case .offline(let error):
            ContentUnavailableView {
                Label("Server unavailable", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error.message)
            } actions: {
                Button("Try Again") { Task { await model.start() } }
                    .buttonStyle(.borderedProminent)
                Button("Sign Out", role: .destructive) { model.signOut() }
            }
        case .ready(let session):
            MainView(session: session)
                .environment(session.favorites)
                .environment(session.engine)
                .environment(\.artworkLoader, session.artwork)
        }
    }
}
