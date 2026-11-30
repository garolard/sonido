import SonidoDesign
import SonidoKit
import SwiftUI

/// An album's tracks in album order. Play and Shuffle queue the whole album.
struct AlbumView: View {
    let album: Album
    let tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        CollectionTrackListView(
            title: album.title, artworkPath: album.artworkPath, pin: .album(id: album.id), tracks: tracks,
            emptyMessage: "This album has no tracks in your library.",
            detail: { count in count.map { "\(album.byline) · \($0.trackCount)" } ?? album.byline }
        ) { index, track, loaded in
            AlbumTrackRow(number: index + 1, track: track) {
                engine.play(loaded, at: index, from: album.title)
            }
        }
    }
}

/// A numbered album track: number (or waveform while playing), title, duration and a heart.
private struct AlbumTrackRow: View {
    let number: Int
    let track: Track
    let play: () -> Void

    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine

    private var isCurrent: Bool { engine.currentTrack?.id == track.id }

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Button(action: play) {
                HStack(spacing: Spacing.sm) {
                    Group {
                        if isCurrent {
                            Image(systemName: "waveform")
                                .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                        } else {
                            Text("\(number)")
                        }
                    }
                    .font(.sonido(.body).monospacedDigit())
                    .foregroundStyle(SonidoColor.textTertiary)
                    .frame(width: Spacing.lg)
                    Text(track.title)
                        .sonidoText(.body, .semibold)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    DownloadedMark(track: track)
                    Text(track.duration.playbackTime)
                        .font(.sonido(.caption).monospacedDigit())
                        .foregroundStyle(SonidoColor.textTertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .unavailableOffline(track)
            .accessibilityLabel("\(number). \(track.title)")
            HeartButton(isFavorite: favorites.isFavorite(track)) {
                Task { await favorites.toggleFavorite(track) }
            }
            .accessibilityLabel(favorites.isFavorite(track) ? "Remove from Favorites" : "Add to Favorites")
        }
        .padding(.horizontal, Spacing.xs)
        .frame(minHeight: Sizes.capsuleLarge)
        .background {
            if isCurrent {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(SonidoColor.fillSelected)
            }
        }
        .animation(.spring(duration: 0.4), value: isCurrent)
        .contextMenu {
            QueueMenuItems(tracks: [track], name: track.title)
        }
    }
}
