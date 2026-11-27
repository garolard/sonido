import SonidoDesign
import SonidoKit
import SwiftUI

struct TVSignInView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Spacing.huge) {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                Image(systemName: "waveform")
                    .font(.sonido(.display))
                    .imageScale(.large)
                Text("Sonido").sonidoText(.display)
                Text("Your Plex music, simply.")
                    .sonidoText(.title)
                    .foregroundStyle(SonidoColor.textSecondary)
            }

            VStack(alignment: .leading, spacing: Spacing.lg) {
                if case .awaitingCode(let pin) = model.phase {
                    Text("On your phone or computer, go to")
                        .sonidoText(.title)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Text("plex.tv/link").sonidoText(.displayHero)
                    Text("and enter this code:")
                        .sonidoText(.title)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Text(pin.code)
                        .font(.sonido(.display))
                        .tracking(Spacing.lg)
                        .padding(.vertical, Spacing.md)
                    HStack(spacing: Spacing.md) {
                        ProgressView().tint(SonidoColor.textPrimary)
                        Text("Waiting for the code…").foregroundStyle(SonidoColor.textTertiary)
                    }
                    .sonidoText(.body)
                    Button("Cancel") { model.cancelSignIn() }
                        .buttonStyle(.sonidoSecondary)
                } else {
                    if let error = model.signInError {
                        Label(error.message, systemImage: "exclamationmark.triangle")
                            .sonidoText(.body)
                            .foregroundStyle(SonidoColor.textSecondary)
                    }
                    Button("Sign in with Plex") { model.beginSignIn() }
                        .buttonStyle(.sonidoPrimary(height: Sizes.capsuleLarge))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Spacing.huge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground(palette: .fallback) }
        .task {
            // On TV, show a code right away instead of making the user press a button first.
            if case .signedOut = model.phase, model.signInError == nil { model.beginSignIn() }
        }
    }
}
