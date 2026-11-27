import SonidoKit
import SwiftUI

/// The room: the palette's ground with large, flat, hard-edged shapes of the artwork colours
/// sliding past each other. Reads the environment's `AmbientTint` unless a palette is given.
/// Fills the safe area.
///
/// Every new track (`AmbientTint.variation`) morphs the shapes into the next set (bands →
/// blocks → triangles → wedges), while the colours crossfade to the new palette.
///
/// Cheap to draw on purpose (tvOS): three solid four-point paths whose only per-frame change is
/// a translation; no gradients or blur.
public struct AmbientBackground: View {
    private let palette: AmbientPalette?
    private let variation: Int?
    private let animation: Animation
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(palette: AmbientPalette? = nil, variation: Int? = nil, animation: Animation = Motion.tint) {
        self.palette = palette
        self.variation = variation
        self.animation = animation
    }

    public var body: some View {
        let current = palette ?? tint?.palette ?? .fallback
        let shapes = AmbientShapes.sets[(variation ?? tint?.variation ?? 0) % AmbientShapes.sets.count]
        AmbientShapesView(palette: current, shapes: shapes, drifts: !reduceMotion)
            .animation(animation, value: current)
            .animation(reduceMotion ? animation : Motion.morph, value: shapes)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

struct AmbientShapesView: View {
    let palette: AmbientPalette
    let shapes: AmbientShapes
    let drifts: Bool
    @State private var drifted = false

    var body: some View {
        let colors = palette.slabColors
        GeometryReader { geo in
            ZStack {
                Color(palette.ground)
                layer(shapes.deep, color: colors.deep, drift: Self.deepDrift, in: geo.size)
                layer(shapes.primary, color: colors.primary, drift: Self.primaryDrift, in: geo.size)
                layer(shapes.secondary, color: colors.secondary, drift: Self.secondaryDrift, in: geo.size)
            }
        }
        .clipped()
        .onAppear { drifted = drifts }
        .onChange(of: drifts) { _, value in drifted = value }
    }

    private func layer(_ quad: QuadPoints, color: Color, drift: Drift, in size: CGSize) -> some View {
        let sign: CGFloat = drifted ? 1 : -1
        return Quad(points: quad)
            .fill(color)
            .offset(x: size.width * drift.x * sign, y: size.height * drift.y * sign)
            .animation(
                drifts ? .easeInOut(duration: Motion.driftPeriod * drift.period).repeatForever(autoreverses: true) : .default,
                value: drifted
            )
    }

    /// How far a shape slides each way (fractions of the container) and how slowly (× `Motion.driftPeriod`).
    struct Drift {
        var x: CGFloat
        var y: CGFloat
        var period: Double
    }

    // Opposite directions and unrelated periods keep the motion from looping visibly.
    static let primaryDrift = Drift(x: 0.14, y: 0.04, period: 1)
    static let deepDrift = Drift(x: -0.1, y: -0.05, period: 1.35)
    static let secondaryDrift = Drift(x: -0.2, y: 0.03, period: 0.8)
}

/// One set of the three shapes, as four corners each in unit space (0…1 across the container,
/// may overhang). Corners go clockwise from top-left in every set so morphs stay untangled;
/// a triangle repeats its last corner.
struct AmbientShapes: Hashable {
    var primary: QuadPoints
    var deep: QuadPoints
    var secondary: QuadPoints

    static let bands = AmbientShapes(
        primary: QuadPoints(0.0, -0.05, 1.05, -0.05, 0.75, 0.45, -0.35, 0.45),
        deep: QuadPoints(0.25, 0.52, 1.35, 0.52, 1.1, 1.12, -0.05, 1.12),
        secondary: QuadPoints(0.8, 0.4, 1.3, 0.4, 1.1, 0.5, 0.4, 0.5)
    )
    static let blocks = AmbientShapes(
        primary: QuadPoints(-0.15, -0.05, 0.78, -0.05, 0.78, 0.46, -0.15, 0.46),
        deep: QuadPoints(0.22, 0.56, 1.2, 0.56, 1.2, 1.1, 0.22, 1.1),
        secondary: QuadPoints(0.55, 0.36, 1.15, 0.36, 1.15, 0.5, 0.55, 0.5)
    )
    static let triangles = AmbientShapes(
        primary: QuadPoints(-0.25, -0.1, 1.15, -0.1, -0.25, 0.72, -0.25, 0.72),
        deep: QuadPoints(1.25, 0.28, 1.25, 1.12, -0.05, 1.12, -0.05, 1.12),
        secondary: QuadPoints(0.3, 0.44, 1.15, 0.3, 0.85, 0.58, 0.85, 0.58)
    )
    static let wedges = AmbientShapes(
        primary: QuadPoints(-0.1, -0.05, 1.1, -0.05, 0.8, 0.38, 0.05, 0.5),
        deep: QuadPoints(0.35, 0.62, 1.2, 0.48, 1.2, 1.1, -0.1, 1.1),
        secondary: QuadPoints(-0.1, 0.6, 0.65, 0.33, 0.75, 0.41, 0.0, 0.7)
    )

    static let sets = [bands, blocks, triangles, wedges]
}

/// Four animatable corners, so one shape can morph into another.
struct QuadPoints: VectorArithmetic, Hashable {
    var values: SIMD8<Double>

    init(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x3: Double, _ y3: Double) {
        values = SIMD8(x0, y0, x1, y1, x2, y2, x3, y3)
    }

    private init(values: SIMD8<Double>) { self.values = values }

    static var zero: QuadPoints { QuadPoints(values: .zero) }
    static func + (lhs: QuadPoints, rhs: QuadPoints) -> QuadPoints { QuadPoints(values: lhs.values + rhs.values) }
    static func - (lhs: QuadPoints, rhs: QuadPoints) -> QuadPoints { QuadPoints(values: lhs.values - rhs.values) }
    mutating func scale(by rhs: Double) { values *= rhs }
    var magnitudeSquared: Double { (values * values).sum() }
}

/// A filled four-corner shape in unit space, scaled to the rect it's drawn in.
struct Quad: Shape {
    var points: QuadPoints

    var animatableData: QuadPoints {
        get { points }
        set { points = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let v = points.values
        func corner(_ i: Int) -> CGPoint {
            CGPoint(x: rect.minX + v[i * 2] * rect.width, y: rect.minY + v[i * 2 + 1] * rect.height)
        }
        var path = Path()
        path.move(to: corner(0))
        for i in 1..<4 { path.addLine(to: corner(i)) }
        path.closeSubpath()
        return path
    }
}

#Preview("Shape sets") {
    HStack(spacing: 0) {
        AmbientBackground(palette: .fallback, variation: 0)
        AmbientBackground(palette: .previewPlum, variation: 1)
        AmbientBackground(palette: .previewYellow, variation: 2)
        AmbientBackground(palette: .fallback, variation: 3)
    }
    .frame(width: 800, height: 400)
}
