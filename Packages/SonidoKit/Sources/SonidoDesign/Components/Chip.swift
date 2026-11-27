import SwiftUI

/// A small capsule label (radio ingredients, filters, recents). Wrap in a `Button` to make it
/// tappable.
public struct Chip: View {
    let title: String
    let systemImage: String?
    let isSelected: Bool
    let isHeart: Bool

    public init(_ title: String, systemImage: String? = nil, isSelected: Bool = false, heart: Bool = false) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.isHeart = heart
    }

    public var body: some View {
        HStack(spacing: Spacing.xxs) {
            if let systemImage {
                Image(systemName: systemImage).imageScale(.small)
            }
            Text(title)
        }
        .sonidoText(.caption, .semibold)
        .foregroundStyle(isHeart ? SonidoColor.heartSoftText : SonidoColor.textPrimary)
        .padding(.horizontal, Spacing.sm)
        .frame(minHeight: Sizes.chip)
        .background {
            Capsule().fill(
                isHeart ? SonidoColor.heartSoftFill : (isSelected ? SonidoColor.fillSelected : SonidoColor.fillSubtle))
        }
    }
}

#Preview {
    HStack {
        Chip("Dream pop")
        Chip("Mellow", isSelected: true)
        Chip("Favorites", systemImage: "heart.fill", heart: true)
    }
    .padding()
    .background(AmbientBackground())
}
