import SwiftUI

/// Lets a screen react when a track gets hearted (e.g. the ring glows pink).
public struct HeartCelebration: Sendable {
    let action: @MainActor @Sendable () -> Void

    public init(_ action: @escaping @MainActor @Sendable () -> Void) {
        self.action = action
    }

    @MainActor func callAsFunction() { action() }
}

extension EnvironmentValues {
    @Entry public var heartCelebration: HeartCelebration? = nil
}

/// The favorite toggle. Hearting is the app's peak moment: the heart pops, particles burst,
/// a success haptic plays and the environment's `heartCelebration` runs.
public struct HeartButton: View {
    public enum Style: Sendable {
        /// Pink glyph, no background (rows, tvOS).
        case plain
        /// Pink disc with a dark glyph (Now Playing).
        case filled
    }

    let isFavorite: Bool
    let style: Style
    let size: CGFloat
    let action: () -> Void

    @State private var burst = 0
    @Environment(\.heartCelebration) private var celebrate
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(isFavorite: Bool, style: Style = .plain, size: CGFloat = Sizes.tapTarget, action: @escaping () -> Void) {
        self.isFavorite = isFavorite
        self.style = style
        self.size = size
        self.action = action
    }

    public var body: some View {
        let still = reduceMotion
        Button {
            let becomesFavorite = !isFavorite
            action()
            if becomesFavorite {
                burst += 1
                celebrate?()
            }
        } label: {
            ZStack {
                if !reduceMotion {
                    HeartBurst(trigger: burst, size: size)
                }
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(glyphColor)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: size, height: size)
                    .background {
                        if style == .filled {
                            Circle().fill(isFavorite ? SonidoColor.heart : SonidoColor.fillSubtle)
                        }
                    }
                    .keyframeAnimator(initialValue: 1.0, trigger: burst) { content, scale in
                        content.scaleEffect(still ? 1 : scale)
                    } keyframes: { _ in
                        SpringKeyframe(1.25, duration: 0.15)
                        SpringKeyframe(1.0, spring: Motion.heartSpring)
                    }
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: burst)
        .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
    }

    private var glyphColor: Color {
        switch style {
        case .plain: isFavorite ? SonidoColor.heart : SonidoColor.textPrimary
        case .filled: isFavorite ? SonidoColor.groundFallback : SonidoColor.textPrimary
        }
    }
}

/// Five dots flying out of the heart for half a second.
struct HeartBurst: View {
    let trigger: Int
    let size: CGFloat

    var body: some View {
        Color.clear
            .frame(width: size, height: size)
            .keyframeAnimator(initialValue: 0.0, trigger: trigger) { content, progress in
                content.overlay {
                    Canvas { context, canvas in
                        guard progress > 0, progress < 1 else { return }
                        let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                        context.opacity = 1 - progress
                        for i in 0..<5 {
                            let angle = Double(i) / 5 * 2 * .pi - .pi / 2
                            let distance = size * (0.35 + 0.45 * progress)
                            let radius = size * (i.isMultiple(of: 2) ? 0.08 : 0.055)
                            let point = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
                            let dot = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                            context.fill(dot, with: .color(i.isMultiple(of: 2) ? SonidoColor.heart : SonidoColor.heartSoftText))
                        }
                    }
                    .frame(width: size * 2.2, height: size * 2.2)
                    .allowsHitTesting(false)
                }
            } keyframes: { _ in
                LinearKeyframe(1.0, duration: 0.5)
            }
            .accessibilityHidden(true)
    }
}

#Preview {
    @Previewable @State var favorite = false
    HStack(spacing: Spacing.xl) {
        HeartButton(isFavorite: favorite) { favorite.toggle() }
        HeartButton(isFavorite: favorite, style: .filled, size: Sizes.transport) { favorite.toggle() }
    }
    .padding(Spacing.xxl)
    .background(AmbientBackground(palette: .previewPlum))
}
