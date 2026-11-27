import SonidoDesign
import SonidoKit
import SwiftUI

struct TVRootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.phase {
        case .launching, .connecting:
            ProgressView()
        case .signedOut, .awaitingCode:
            TVSignInView()
        case .offline(let error):
            ContentUnavailableView {
                Label("Server unavailable", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error.message)
            } actions: {
                Button("Try Again") { Task { await model.start() } }
                Button("Sign Out", role: .destructive) { model.signOut() }
            }
        case .ready(let session):
            TVMainView(session: session)
                .environment(session.favorites)
                .environment(session.engine)
                .environment(\.artworkLoader, session.artwork)
        }
    }
}
