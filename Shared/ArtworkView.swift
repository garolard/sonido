import SonidoKit
import SwiftUI

/// Square artwork with a placeholder while loading or when there's none.
struct ArtworkView: View {
    let path: String?
    var size: ArtworkSize = .small
    var cornerRadius: CGFloat = 6

    @Environment(\.artworkLoader) private var loader
    @State private var image: CGImage?

    var body: some View {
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
            .clipShape(.rect(cornerRadius: cornerRadius))
        .task(id: path) {
            let loaded = await loader?.image(path: path, size: size)
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        }
    }

    private var placeholder: some View {
        Rectangle()
            .fill(.quaternary)
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: 100))
                    .minimumScaleFactor(0.05)
                    .padding(12)
                    .foregroundStyle(.secondary)
            }
    }
}

extension EnvironmentValues {
    @Entry var artworkLoader: ArtworkLoader?
}
