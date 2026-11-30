import SonidoDesign
import SonidoKit
import SwiftUI

/// An artist's tracks, most played first. Play and Shuffle queue the whole list.
struct ArtistView: View {
    let artist: Artist
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(AmbientTint.self) private var tint: AmbientTint?

    init(artist: Artist, tracks: TrackListStore) {
        self.artist = artist
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if !tracks.tracks.isEmpty {
                    PlayShuffleButtons(tracks: tracks.tracks, source: artist.title)
                        .padding(.top, Spacing.lg)
                        .padding(.bottom, Spacing.md)
                    ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, subtitle: track.album, accessory: .heart) {
                            engine.play(tracks.tracks, at: index, from: artist.title)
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
        .overlay { TrackListOverlay(store: tracks, emptyMessage: "No tracks by \(artist.title) in this library.") }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await tracks.refresh() }
        .task { if tracks.state == .idle { await tracks.refresh() } }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: Spacing.md) {
            ArtworkView(path: artist.artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.artistArt, height: Sizes.artistArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("Artist")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                Text(artist.title)
                    .sonidoText(.display)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                if tracks.state == .loaded {
                    Text("\(tracks.tracks.count.trackCount) · most played first")
                        .font(.sonido(.caption).monospacedDigit())
                        .foregroundStyle(SonidoColor.textSecondary)
                }
            }
        }
        .padding(.horizontal, Spacing.xs)
        .padding(.top, Spacing.md)
    }
}
