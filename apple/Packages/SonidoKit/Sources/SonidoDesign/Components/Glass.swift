import SonidoKit
import SwiftUI

extension View {
    /// Glass for layers floating over content: mini player, transport, toasts.
    public func glassCapsule() -> some View {
        modifier(GlassModifier(shape: Capsule()))
    }

    /// Glass in any insettable shape (sheets: `UnevenRoundedRectangle` with `Radius.sheet`).
    public func glassBackground<S: InsettableShape>(_ shape: S) -> some View {
        modifier(GlassModifier(shape: shape))
    }
}

struct GlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(AmbientTint.self) private var tint: AmbientTint?

    func body(content: Content) -> some View {
        let palette = tint?.palette ?? .fallback
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(palette.groundColor.opacity(0.55))
                }
            }
            .overlay { shape.strokeBorder(SonidoColor.hairline, lineWidth: 1) }
            .sonidoShadow(.float, tint: palette.shadowColor)
    }
}
