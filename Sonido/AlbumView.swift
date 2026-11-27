import SonidoDesign
import SonidoKit
import SwiftUI

/// An album's tracks in album order. Play and Shuffle queue the whole album.
struct AlbumView: View {
    let album: Album
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(AmbientTint.self) private var tint: AmbientTint?

    init(album: Album, tracks: TrackListStore) {
        self.album = album
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if !tracks.tracks.isEmpty {
                    PlayShuffleButtons(tracks: tracks.tracks, source: album.title)
                        .padding(.top, Spacing.lg)
                        .padding(.bottom, Spacing.md)
                    ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                        AlbumTrackRow(number: index + 1, track: track) {
                            engine.play(tracks.tracks, at: index, from: album.title)
                        }
                    }
                }
            }
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { TrackListOverlay(store: tracks, emptyMessage: "This album has no tracks in your library.") }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await tracks.refresh() }
        .task { if tracks.state == .idle { await tracks.refresh() } }
    }

    private var header: some View {
        VStack(spacing: Spacing.xs) {
            ArtworkView(path: album.artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.albumArt, height: Sizes.albumArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)
                .padding(.bottom, Spacing.md)
            Text(album.title)
                .sonidoText(.display)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(detailLine)
                .font(.sonido(.body).monospacedDigit())
                .foregroundStyle(SonidoColor.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.md)
    }

    private var detailLine: String {
        tracks.state == .loaded ? "\(album.byline) · \(tracks.tracks.count.trackCount)" : album.byline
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
                    Text(track.duration.playbackTime)
                        .font(.sonido(.caption).monospacedDigit())
                        .foregroundStyle(SonidoColor.textTertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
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
