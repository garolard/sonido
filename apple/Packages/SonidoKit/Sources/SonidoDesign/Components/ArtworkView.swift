import SonidoKit
import SwiftUI

public enum ArtworkShape: Hashable, Sendable {
    /// Playing artwork.
    case round
    case rounded(CGFloat)
}

/// Square artwork with a placeholder while loading or when there's none. Changing `shape`
/// animates between round and rounded.
public struct ArtworkView: View {
    let path: String?
    let size: ArtworkSize
    let shape: ArtworkShape

    @Environment(\.artworkLoader) private var loader
    @State private var image: CGImage?

    public init(path: String?, size: ArtworkSize = .small, shape: ArtworkShape = .rounded(Radius.artRow)) {
        self.path = path
        self.size = size
        self.shape = shape
    }

    public var body: some View {
        // A square frame first, then the image filling it: non-square artwork is cropped to
        // the centre instead of pushing the layout out of shape.
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    placeholder
                }
            }
            .clipShape(ArtworkClip(shape: shape))
            .task(id: path) {
                let loaded = await loader?.image(path: path, size: size)
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }

    private var placeholder: some View {
        Rectangle()
            .fill(SonidoColor.fillSubtle)
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: 100))
                    .minimumScaleFactor(0.05)
                    .padding(Spacing.sm)
                    .foregroundStyle(SonidoColor.textTertiary)
            }
    }
}

/// Rounded rect ⇄ circle, animatable.
struct ArtworkClip: Shape {
    var roundness: CGFloat
    var cornerRadius: CGFloat

    init(shape: ArtworkShape) {
        switch shape {
        case .round:
            roundness = 1
            cornerRadius = 0
        case .rounded(let radius):
            roundness = 0
            cornerRadius = radius
        }
    }

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(roundness, cornerRadius) }
        set {
            roundness = newValue.first
            cornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let half = min(rect.width, rect.height) / 2
        let radius = cornerRadius + (half - cornerRadius) * roundness
        return Path(roundedRect: rect, cornerRadius: min(radius, half), style: .continuous)
    }
}

extension EnvironmentValues {
    @Entry public var artworkLoader: ArtworkLoader?
}
