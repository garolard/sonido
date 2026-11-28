import SonidoKit
import SwiftUI

/// A switch in the Ambient language: on is a white capsule with a dark knob (like the primary
/// action), off is a 16% capsule with a white knob. The label sits on the left.
public struct SonidoToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        SonidoToggle(configuration: configuration)
    }
}

private struct SonidoToggle: View {
    let configuration: ToggleStyleConfiguration

    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let palette = tint?.palette ?? .fallback
        let isOn = configuration.isOn
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: Spacing.md) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)
                Capsule()
                    .fill(isOn ? SonidoColor.textPrimary : SonidoColor.fillSelected)
                    .overlay { Capsule().strokeBorder(SonidoColor.hairline, lineWidth: 1) }
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle()
                            .fill(isOn ? palette.groundColor : SonidoColor.textPrimary)
                            .padding(Spacing.xxs)
                    }
                    .frame(width: Sizes.toggleWidth, height: Sizes.toggleHeight)
                    .animation(Motion.press, value: isOn)
            }
            .frame(minHeight: Sizes.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

extension ToggleStyle where Self == SonidoToggleStyle {
    public static var sonido: Self { SonidoToggleStyle() }
}
