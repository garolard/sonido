import SonidoDesign
import SwiftUI

/// Centred icon, title, message and optional actions for empty and error states.
struct MessageView<Actions: View>: View {
    let systemImage: String
    let title: String
    let message: String
    var iconColor: Color = SonidoColor.textSecondary
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: systemImage)
                .font(.sonido(.display))
                .foregroundStyle(iconColor)
            VStack(spacing: Spacing.xs) {
                Text(title).sonidoText(.title, .semibold)
                Text(message)
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            actions
        }
        .padding(Spacing.xl)
    }
}
