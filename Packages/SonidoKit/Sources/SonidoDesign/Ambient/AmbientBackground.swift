import SonidoKit
import SwiftUI

/// The room: the palette's ground with a slowly drifting 3×3 mesh of the artwork colours.
/// Reads the environment's `AmbientTint` unless a palette is given. Fills the safe area.
public struct AmbientBackground: View {
    private let palette: AmbientPalette?
    private let animation: Animation
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(palette: AmbientPalette? = nil, animation: Animation = Motion.tint) {
        self.palette = palette
        self.animation = animation
    }

    public var body: some View {
        let current = palette ?? tint?.palette ?? .fallback
        ZStack {
            Color(current.ground)
            AmbientMesh(palette: current, drifts: !reduceMotion)
                .id(current)
                .transition(.opacity)
        }
        .animation(animation, value: current)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct AmbientMesh: View {
    let palette: AmbientPalette
    let drifts: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !drifts || scenePhase != .active)) { context in
            let phase = drifts ? context.date.timeIntervalSinceReferenceDate / Motion.driftPeriod * 2 * .pi : 0
            MeshGradient(width: 3, height: 3, points: Self.points(phase: phase), colors: palette.meshColors)
        }
    }

    /// Corners stay put; edge midpoints and the centre drift slightly.
    static func points(phase: Double) -> [SIMD2<Float>] {
        let s = Float(sin(phase))
        let c = Float(cos(phase))
        return [
            [0, 0], [0.5 + 0.1 * s, 0], [1, 0],
            [0, 0.5 + 0.08 * c], [0.5 + 0.12 * s, 0.5 + 0.1 * c], [1, 0.5 - 0.08 * s],
            [0, 1], [0.5 - 0.1 * c, 1], [1, 1],
        ]
    }
}

#Preview("Rooms") {
    HStack(spacing: 0) {
        AmbientBackground(palette: .fallback)
        AmbientBackground(palette: .previewPlum)
        AmbientBackground(palette: .previewYellow)
    }
    .frame(width: 600, height: 400)
}
