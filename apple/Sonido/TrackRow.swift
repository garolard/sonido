import SonidoDesign
import SonidoKit
import SwiftUI

/// A track in a list. The playing track gets round artwork, a waveform and a selected fill.
struct TrackRow: View {
    enum Accessory {
        /// Favorites: the duration (hearts are implied).
        case duration
        /// Search, artist: a heart to toggle in place.
        case heart
    }

    let track: Track
    /// Second line; the artist by default (an artist's own screen shows the album instead).
    var subtitle: String? = nil
    var accessory: Accessory = .duration
    let play: () -> Void

    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine

    private var isCurrent: Bool { engine.currentTrack?.id == track.id }

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Button(action: play) {
                HStack(spacing: Spacing.md) {
                    ArtworkView(path: track.artworkPath, size: .small, shape: isCurrent ? .round : .rounded(Radius.artRow))
                        .frame(width: Sizes.rowArt, height: Sizes.rowArt)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(track.title).sonidoText(.body, .semibold)
                        Text(subtitle ?? track.artist)
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    if isCurrent {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                            .accessibilityLabel("Now playing")
                    }
                    DownloadedMark(track: track)
                    if accessory == .duration {
                        Text(track.duration.playbackTime)
                            .font(.sonido(.caption).monospacedDigit())
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(track.title), \(subtitle ?? track.artist)")
            .unavailableOffline(track)
            if accessory == .heart {
                HeartButton(isFavorite: favorites.isFavorite(track)) {
                    Task { await favorites.toggleFavorite(track) }
                }
                .accessibilityLabel(favorites.isFavorite(track) ? "Remove from Favorites" : "Add to Favorites")
            }
        }
        .padding(.horizontal, Spacing.xs)
        .frame(minHeight: Sizes.row)
        .background {
            if isCurrent {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(SonidoColor.fillSelected)
            }
        }
        .animation(.spring(duration: 0.4), value: isCurrent)
        .contextMenu {
            QueueMenuItems(tracks: [track], name: track.title)
            Divider()
            let isFavorite = favorites.isFavorite(track)
            Button(
                isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: isFavorite ? "heart.slash" : "heart"
            ) {
                Task { await favorites.toggleFavorite(track) }
            }
        }
    }
}
