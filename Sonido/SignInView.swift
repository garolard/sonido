import SonidoKit
import SwiftUI
import UIKit

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var copied = false

    var body: some View {
        VStack(spacing: 32) {
            Spacer()
            VStack(spacing: 12) {
                Image(systemName: "waveform")
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(.tint)
                Text("Sonido")
                    .font(.largeTitle.bold())
                Text("Your Plex music, simply.")
                    .foregroundStyle(.secondary)
            }

            if case .awaitingCode(let pin) = model.phase {
                codePanel(pin)
            } else {
                VStack(spacing: 12) {
                    if let error = model.signInError {
                        Text(error.message)
                            .font(.callout)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                    Button("Sign in with Plex") { model.beginSignIn() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
            Spacer()
        }
        .padding(32)
        .animation(.default, value: isAwaitingCode)
    }

    private var isAwaitingCode: Bool {
        if case .awaitingCode = model.phase { true } else { false }
    }

    private func codePanel(_ pin: PlexPIN) -> some View {
        VStack(spacing: 20) {
            Text("Go to **plex.tv/link** and enter this code")
                .multilineTextAlignment(.center)
            Text(pin.code)
                .font(.system(size: 56, weight: .bold, design: .monospaced))
                .tracking(10)
                .textSelection(.enabled)
                .accessibilityLabel(pin.code.map(String.init).joined(separator: " "))
            HStack(spacing: 12) {
                Link(destination: PlexPIN.linkURL) {
                    Label("Open plex.tv/link", systemImage: "safari")
                }
                .buttonStyle(.borderedProminent)
                Button {
                    UIPasteboard.general.string = pin.code
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
            }
            HStack(spacing: 8) {
                ProgressView()
                Text("Waiting for you to enter the code…")
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
            Button("Cancel", role: .cancel) { model.cancelSignIn() }
                .font(.footnote)
        }
        .onChange(of: pin.code) { copied = false }
    }
}
