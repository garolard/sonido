import SonidoDesign
import SonidoKit
import SwiftUI
import UIKit

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var copied = false

    var body: some View {
        VStack(spacing: Spacing.xl) {
            Spacer()
            VStack(spacing: Spacing.sm) {
                Image(systemName: "waveform")
                    .font(.sonido(.display))
                    .imageScale(.large)
                Text("Sonido").sonidoText(.display)
                Text("Your Plex music, simply.")
                    .sonidoText(.title)
                    .foregroundStyle(SonidoColor.textSecondary)
            }

            if case .awaitingCode(let pin) = model.phase {
                codePanel(pin)
            } else {
                VStack(spacing: Spacing.sm) {
                    if let error = model.signInError {
                        Label(error.message, systemImage: "exclamationmark.triangle")
                            .sonidoText(.body)
                            .foregroundStyle(SonidoColor.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    Button("Sign in with Plex") { model.beginSignIn() }
                        .buttonStyle(.sonidoPrimary(height: Sizes.capsuleLarge))
                }
            }
            Spacer()
        }
        .padding(Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground(palette: .fallback) }
        .animation(.default, value: isAwaitingCode)
    }

    private var isAwaitingCode: Bool {
        if case .awaitingCode = model.phase { true } else { false }
    }

    private func codePanel(_ pin: PlexPIN) -> some View {
        VStack(spacing: Spacing.lg) {
            Text("Go to **plex.tv/link** and enter this code")
                .sonidoText(.body)
                .foregroundStyle(SonidoColor.textSecondary)
                .multilineTextAlignment(.center)
            Text(pin.code)
                .font(.sonido(.display))
                .tracking(Spacing.xs)
                .textSelection(.enabled)
                .accessibilityLabel(pin.code.map(String.init).joined(separator: " "))
            HStack(spacing: Spacing.sm) {
                Link(destination: PlexPIN.linkURL) {
                    Label("Open plex.tv/link", systemImage: "safari")
                }
                .buttonStyle(.sonidoPrimary)
                Button {
                    UIPasteboard.general.string = pin.code
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.sonidoSecondary)
            }
            HStack(spacing: Spacing.xs) {
                ProgressView().tint(SonidoColor.textPrimary)
                Text("Waiting for you to enter the code…")
                    .foregroundStyle(SonidoColor.textTertiary)
            }
            .sonidoText(.caption)
            Button("Cancel", role: .cancel) { model.cancelSignIn() }
                .buttonStyle(.sonidoSecondary)
        }
        .onChange(of: pin.code) { copied = false }
    }
}
