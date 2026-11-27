import SonidoDesign
import SonidoKit
import SwiftUI

/// A browse tile (track, artist or album): artwork that lifts (×1.22), gets a white ring and a
/// tinted shadow when focused.
struct TVFocusTile: View {
    let title: String
    let subtitle: String?
    let artworkPath: String?
    let isCurrent: Bool
    let action: () -> Void

    init(title: String, subtitle: String? = nil, artworkPath: String?, isCurrent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.artworkPath = artworkPath
        self.isCurrent = isCurrent
        self.action = action
    }

    init(track: Track, isCurrent: Bool, action: @escaping () -> Void) {
        self.init(title: track.title, artworkPath: track.artworkPath, isCurrent: isCurrent, action: action)
    }

    var body: some View {
        Button(action: action) {
            TileLabel(title: title, subtitle: subtitle, artworkPath: artworkPath, isCurrent: isCurrent)
        }
        .buttonStyle(TVFocusTileStyle())
        .accessibilityLabel([title, subtitle].compactMap { $0 }.joined(separator: ", "))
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
    let title: String
    let subtitle: String?
    let artworkPath: String?
    let isCurrent: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        let palette = tint?.palette ?? .fallback
        VStack(alignment: .leading, spacing: Spacing.md) {
            ArtworkView(path: artworkPath, size: .medium, shape: .rounded(Radius.artTile))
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
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title)
                    .sonidoText(.caption, .semibold)
                    .foregroundStyle(isFocused ? SonidoColor.textPrimary : SonidoColor.textTertiary)
                if let subtitle {
                    Text(subtitle)
                        .sonidoText(.caption)
                        .foregroundStyle(SonidoColor.textTertiary)
                }
            }
            .lineLimit(1)
            .frame(width: Sizes.tile, alignment: .leading)
        }
        .opacity(isFocused ? 1 : 0.75)
        .animation(Motion.focus, value: isFocused)
    }
}
