import SonidoKit
import SwiftUI

struct TVSignInView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 120) {
            VStack(alignment: .leading, spacing: 24) {
                Image(systemName: "waveform")
                    .font(.system(size: 120, weight: .semibold))
                    .foregroundStyle(.tint)
                Text("Sonido")
                    .font(.system(size: 96, weight: .bold))
                Text("Your Plex music, simply.")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 40) {
                if case .awaitingCode(let pin) = model.phase {
                    Text("On your phone or computer, go to")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("plex.tv/link")
                        .font(.system(size: 64, weight: .semibold))
                    Text("and enter this code:")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(pin.code)
                        .font(.system(size: 140, weight: .bold, design: .monospaced))
                        .tracking(24)
                        .foregroundStyle(.tint)
                    HStack(spacing: 16) {
                        ProgressView()
                        Text("Waiting for the code…").foregroundStyle(.secondary)
                    }
                    Button("Cancel") { model.cancelSignIn() }
                } else {
                    if let error = model.signInError {
                        Text(error.message)
                            .foregroundStyle(.red)
                    }
                    Button("Sign in with Plex") { model.beginSignIn() }
                }
            }
            .frame(minWidth: 700, alignment: .leading)
        }
        .padding(80)
        .task {
            // On TV, show a code right away instead of making the user press a button first.
            if case .signedOut = model.phase, model.signInError == nil { model.beginSignIn() }
        }
    }
}
