import SwiftUI

/// Progress around playing artwork. Display only (seeking uses the linear scrubber).
public struct ProgressRing: View {
    let progress: Double
    let lineWidth: CGFloat
    let tint: Color

    public init(progress: Double, lineWidth: CGFloat = Sizes.ringWidth, tint: Color = SonidoColor.textPrimary) {
        self.progress = progress
        self.lineWidth = lineWidth
        self.tint = tint
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

#Preview {
    ProgressRing(progress: 0.38)
        .frame(width: 320, height: 320)
        .padding()
        .background(AmbientBackground())
}
