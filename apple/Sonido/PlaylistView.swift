import SonidoDesign
import SonidoKit
import SwiftUI

/// A playlist's tracks in playlist order. Tapping a track plays the playlist from there.
struct PlaylistView: View {
    let playlist: Playlist
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(DownloadStore.self) private var downloads: DownloadStore?

    init(playlist: Playlist, tracks: TrackListStore) {
        self.playlist = playlist
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if !tracks.tracks.isEmpty {
                    PlayShuffleButtons(tracks: tracks.tracks, source: playlist.title, download: downloadable)
                        .padding(.top, Spacing.lg)
                        .padding(.bottom, Spacing.md)
                    ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, accessory: .heart) {
                            engine.play(tracks.tracks, at: index, from: playlist.title)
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
        .overlay { TrackListOverlay(store: tracks, emptyMessage: "This playlist is empty.") }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await tracks.refresh() }
        .task { if tracks.state == .idle { await tracks.refresh() } }
        .onChange(of: tracks.tracks) { _, fresh in
            // A pinned playlist follows its edits.
            Task {
                await downloads?.refresh(
                    .playlist(id: playlist.id), title: playlist.title, artworkPath: playlist.artworkPath, tracks: fresh)
            }
        }
    }

    private var downloadable: DownloadableCollection {
        DownloadableCollection(
            pin: .playlist(id: playlist.id), title: playlist.title, artworkPath: playlist.artworkPath,
            tracks: tracks.tracks)
    }

    private var header: some View {
        VStack(spacing: Spacing.xs) {
            ArtworkView(path: playlist.artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.albumArt, height: Sizes.albumArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)
                .padding(.bottom, Spacing.md)
            Text(playlist.title)
                .sonidoText(.display)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(playlist.detailLine(trackCount: tracks.state == .loaded ? tracks.tracks.count : nil))
                .font(.sonido(.body).monospacedDigit())
                .foregroundStyle(SonidoColor.textSecondary)
            if playlist.isSmart {
                Chip("Smart playlist", systemImage: "sparkles")
                    .padding(.top, Spacing.xxs)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.md)
    }
}
