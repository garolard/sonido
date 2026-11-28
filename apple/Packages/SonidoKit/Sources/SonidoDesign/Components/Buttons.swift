import SonidoKit
import SwiftUI

/// The screen's main action: a white capsule with dark content and a glow in the room colour.
public struct PrimaryCapsuleButtonStyle: ButtonStyle {
    let height: CGFloat
    let padding: CGFloat

    /// `padding` is the space either side of the label; rows short of room pass `Spacing.sm`.
    public init(height: CGFloat = Sizes.capsule, padding: CGFloat = Spacing.lg) {
        self.height = height
        self.padding = padding
    }

    public func makeBody(configuration: Configuration) -> some View {
        CapsuleButton(configuration: configuration, height: height, padding: padding, prominent: true)
    }
}

/// Secondary actions: a 12% capsule with a hairline. On tvOS it turns white when focused.
public struct SecondaryCapsuleButtonStyle: ButtonStyle {
    let height: CGFloat
    let padding: CGFloat

    /// `padding` is the space either side of the label; rows short of room pass `Spacing.sm`.
    public init(height: CGFloat = Sizes.capsule, padding: CGFloat = Spacing.lg) {
        self.height = height
        self.padding = padding
    }

    public func makeBody(configuration: Configuration) -> some View {
        CapsuleButton(configuration: configuration, height: height, padding: padding, prominent: false)
    }
}

private struct CapsuleButton: View {
    let configuration: ButtonStyleConfiguration
    let height: CGFloat
    let padding: CGFloat
    let prominent: Bool

    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let palette = tint?.palette ?? .fallback
        let filled = prominent || isFocused
        configuration.label
            .sonidoText(.body, .semibold)
            .lineLimit(1)
            .foregroundStyle(filled ? palette.groundColor : SonidoColor.textPrimary)
            .padding(.horizontal, padding)
            .frame(minHeight: height)
            .background {
                Capsule().fill(filled ? SonidoColor.textPrimary : SonidoColor.fillSubtle)
            }
            .overlay {
                if filled {
                    Capsule().strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.8), .clear], startPoint: .top, endPoint: .center),
                        lineWidth: 1)
                } else {
                    Capsule().strokeBorder(SonidoColor.hairline, lineWidth: 1)
                }
            }
            .sonidoShadow(.glowPrimary, tint: prominent ? palette.accentColor : .clear)
            .scaleEffect(configuration.isPressed ? 0.96 : (isFocused ? 1.06 : 1))
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Capsule())
            .animation(Motion.press, value: configuration.isPressed)
            .animation(Motion.focus, value: isFocused)
    }
}

/// Round icon buttons: transport, close, queue, and the big white play button (`prominent`).
public struct IconButtonStyle: ButtonStyle {
    public enum Fill: Sendable {
        case none
        case subtle
        case prominent
    }

    let size: CGFloat
    let fill: Fill
    let isActive: Bool

    public init(size: CGFloat = Sizes.tapTarget, fill: Fill = .subtle, isActive: Bool = true) {
        self.size = size
        self.fill = fill
        self.isActive = isActive
    }

    public func makeBody(configuration: Configuration) -> some View {
        IconButton(configuration: configuration, size: size, fill: fill, isActive: isActive)
    }
}

private struct IconButton: View {
    let configuration: ButtonStyleConfiguration
    let size: CGFloat
    let fill: IconButtonStyle.Fill
    let isActive: Bool

    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        let palette = tint?.palette ?? .fallback
        let prominent = fill == .prominent || isFocused
        configuration.label
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(
                prominent ? palette.groundColor : (isActive ? SonidoColor.textPrimary : SonidoColor.textTertiary)
            )
            .frame(width: size, height: size)
            .background {
                switch (prominent, fill) {
                case (true, _): Circle().fill(SonidoColor.textPrimary)
                case (false, .subtle): Circle().fill(isActive ? SonidoColor.fillSelected : SonidoColor.fillSubtle)
                default: Color.clear
                }
            }
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : (isFocused ? 1.1 : 1))
            .animation(Motion.press, value: configuration.isPressed)
            .animation(Motion.focus, value: isFocused)
    }
}

extension ButtonStyle where Self == PrimaryCapsuleButtonStyle {
    public static var sonidoPrimary: Self { PrimaryCapsuleButtonStyle() }
    public static func sonidoPrimary(height: CGFloat = Sizes.capsule, padding: CGFloat = Spacing.lg) -> Self {
        PrimaryCapsuleButtonStyle(height: height, padding: padding)
    }
}

extension ButtonStyle where Self == SecondaryCapsuleButtonStyle {
    public static var sonidoSecondary: Self { SecondaryCapsuleButtonStyle() }
    public static func sonidoSecondary(height: CGFloat = Sizes.capsule, padding: CGFloat = Spacing.lg) -> Self {
        SecondaryCapsuleButtonStyle(height: height, padding: padding)
    }
}

extension ButtonStyle where Self == IconButtonStyle {
    public static func sonidoIcon(
        size: CGFloat = Sizes.tapTarget, fill: IconButtonStyle.Fill = .subtle, isActive: Bool = true
    ) -> Self {
        IconButtonStyle(size: size, fill: fill, isActive: isActive)
    }
}

#Preview {
    VStack(spacing: Spacing.md) {
        HStack(spacing: Spacing.xs) {
            Button("Play", systemImage: "play.fill") {}.buttonStyle(.sonidoPrimary)
            Button("Shuffle", systemImage: "shuffle") {}.buttonStyle(.sonidoSecondary)
        }
        HStack(spacing: Spacing.md) {
            Button {} label: { Image(systemName: "shuffle") }.buttonStyle(.sonidoIcon(isActive: false))
            Button {} label: { Image(systemName: "pause.fill") }.buttonStyle(.sonidoIcon(size: Sizes.play, fill: .prominent))
            Button {} label: { Image(systemName: "forward.fill") }.buttonStyle(.sonidoIcon(size: Sizes.transport, fill: .none))
        }
    }
    .padding(Spacing.xl)
    .background(AmbientBackground())
}
