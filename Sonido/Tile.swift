import SonidoDesign
import SonidoKit
import SwiftUI

/// A browse tile: rounded-square artwork, a title and an optional second line and badge.
/// With no `size`, it fills the width it's given (grids).
struct Tile: View {
    let title: String
    var subtitle: String? = nil
    let artworkPath: String?
    var size: CGFloat? = nil
    var badge: String? = nil

    @Environment(AmbientTint.self) private var tint: AmbientTint?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            ArtworkView(path: artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: size, height: size)
                .overlay(alignment: .bottomLeading) {
                    if let badge {
                        Label(badge, systemImage: "sparkles")
                            .sonidoText(.caption, .semibold)
                            .padding(.horizontal, Spacing.xs)
                            .padding(.vertical, Spacing.xxs)
                            .background(Capsule().fill((tint?.palette ?? .fallback).groundColor.opacity(0.72)))
                            .padding(Spacing.xs)
                    }
                }
                .padding(.bottom, Spacing.xxs)
            Text(title)
                .sonidoText(.caption, .semibold)
                .lineLimit(1)
            if let subtitle {
                Text(subtitle)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(width: size, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
