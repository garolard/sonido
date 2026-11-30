import SonidoDesign
import SonidoKit
import SwiftUI

/// Shared collection loading, download following and layout; each screen supplies its rows.
struct CollectionTrackListView<Row: View>: View {
    let title: String
    let artworkPath: String?
    let pin: DownloadPin
    @State var tracks: TrackListStore
    let emptyMessage: String
    var badge: String? = nil
    let detail: (Int?) -> String
    @ViewBuilder let row: (Int, Track, [Track]) -> Row
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(DownloadStore.self) private var downloads: DownloadStore?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if !tracks.tracks.isEmpty {
                    PlayShuffleButtons(
                        tracks: tracks.tracks, source: title,
                        download: DownloadableCollection(
                            pin: pin, title: title, artworkPath: artworkPath, tracks: tracks.tracks)
                    )
                    .padding(.top, Spacing.lg)
                    .padding(.bottom, Spacing.md)
                    ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                        row(index, track, tracks.tracks)
                    }
                }
            }
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { TrackListOverlay(store: tracks, emptyMessage: emptyMessage) }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await tracks.refresh() }
        .task { if tracks.state == .idle { await tracks.refresh() } }
        .onChange(of: tracks.tracks) { _, fresh in
            Task { await downloads?.refresh(pin, title: title, artworkPath: artworkPath, tracks: fresh) }
        }
    }

    private var header: some View {
        VStack(spacing: Spacing.xs) {
            ArtworkView(path: artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.albumArt, height: Sizes.albumArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)
                .padding(.bottom, Spacing.md)
            Text(title)
                .sonidoText(.display)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(detail(tracks.state == .loaded ? tracks.tracks.count : nil))
                .font(.sonido(.body).monospacedDigit())
                .foregroundStyle(SonidoColor.textSecondary)
                .multilineTextAlignment(.center)
            if let badge {
                Chip(badge, systemImage: "sparkles")
                    .padding(.top, Spacing.xxs)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.md)
    }
}
