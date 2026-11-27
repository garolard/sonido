import SonidoDesign
import SonidoKit
import SwiftUI

/// A favorites tile: artwork that lifts (×1.22), gets a white ring and a tinted shadow when focused.
struct TVFocusTile: View {
    let track: Track
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TileLabel(track: track, isCurrent: isCurrent)
        }
        .buttonStyle(TVFocusTileStyle())
    }
}

private struct TVFocusTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

private struct TileLabel: View {
    let track: Track
    let isCurrent: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        let palette = tint?.palette ?? .fallback
        VStack(alignment: .leading, spacing: Spacing.md) {
            ArtworkView(path: track.artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.tile, height: Sizes.tile)
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.artTile, style: .continuous)
                        .strokeBorder(SonidoColor.textPrimary.opacity(0.9), lineWidth: 4)
                        .opacity(isFocused ? 1 : 0)
                }
                .overlay(alignment: .bottomLeading) {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                            .sonidoText(.caption, .semibold)
                            .padding(Spacing.xs)
                            .background(Capsule().fill(palette.groundColor))
                            .padding(Spacing.sm)
                            .accessibilityLabel("Now playing")
                    }
                }
                .sonidoShadow(.art, tint: isFocused ? palette.shadowColor : .clear)
                .scaleEffect(isFocused ? Sizes.tileFocused / Sizes.tile : 1, anchor: .bottom)
            Text(track.title)
                .sonidoText(.caption, .semibold)
                .foregroundStyle(isFocused ? SonidoColor.textPrimary : SonidoColor.textTertiary)
                .lineLimit(1)
                .frame(width: Sizes.tile, alignment: .leading)
        }
        .opacity(isFocused ? 1 : 0.75)
        .animation(Motion.focus, value: isFocused)
    }
}
