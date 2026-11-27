import SonidoDesign
import SonidoKit
import SwiftUI

/// An album on Apple TV: artwork on the left; title, Play and Shuffle and the track list on the right.
struct TVAlbumView: View {
    let album: Album
    let openNowPlaying: () -> Void
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @FocusState private var focus: TVDetailFocus?

    init(album: Album, tracks: TrackListStore, openNowPlaying: @escaping () -> Void) {
        self.album = album
        self.openNowPlaying = openNowPlaying
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.xxxl) {
            ArtworkView(path: album.artworkPath, size: .large, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.albumArt, height: Sizes.albumArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Album")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                Text(album.title)
                    .sonidoText(.displayHero)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(detailLine)
                    .font(.sonido(.body).monospacedDigit())
                    .foregroundStyle(SonidoColor.textSecondary)
                TVPlayShuffleButtons(tracks: tracks.tracks, focus: $focus, openNowPlaying: openNowPlaying)
                    .padding(.vertical, Spacing.lg)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Spacing.xxs) {
                        ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                            Button {
                                engine.play(tracks.tracks, at: index)
                                openNowPlaying()
                            } label: {
                                TVAlbumRowLabel(
                                    number: index + 1, track: track, isCurrent: engine.currentTrack?.id == track.id,
                                    isFavorite: favorites.isFavorite(track))
                            }
                            .buttonStyle(TVListRowStyle())
                            .focused($focus, equals: .track(track.id))
                            .accessibilityLabel("\(index + 1). \(track.title)")
                            .contextMenu {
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
                    .padding(.vertical, Spacing.xs)
                }
                .scrollClipDisabled()
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.screenTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { TVTrackListOverlay(store: tracks) }
        .defaultFocus($focus, .play)
        .onChange(of: tracks.tracks.isEmpty) { _, isEmpty in
            if !isEmpty { focus = .play }
        }
        .task { if tracks.state == .idle { await tracks.refresh() } }
    }

    private var detailLine: String {
        tracks.state == .loaded ? "\(album.byline) · \(tracks.tracks.count.trackCount)" : album.byline
    }
}

private struct TVAlbumRowLabel: View {
    let number: Int
    let track: Track
    let isCurrent: Bool
    let isFavorite: Bool
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack(spacing: Spacing.md) {
            Group {
                if isCurrent {
                    Image(systemName: "waveform")
                        .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                } else {
                    Text("\(number)")
                }
            }
            .font(.sonido(.body).monospacedDigit())
            .opacity(0.7)
            .frame(width: Spacing.xl, alignment: .leading)
            Text(track.title)
                .sonidoText(.body, .semibold)
                .lineLimit(1)
            Spacer(minLength: Spacing.md)
            if isFavorite {
                Image(systemName: "heart.fill")
                    .foregroundStyle(SonidoColor.heart)
                    .accessibilityLabel("Favorite")
            }
            Text(track.duration.playbackTime)
                .font(.sonido(.caption).monospacedDigit())
                .opacity(0.7)
        }
    }
}

/// A list row that turns into a white capsule with dark text when focused.
private struct TVListRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration)
    }

    private struct RowBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused
        @Environment(AmbientTint.self) private var tint: AmbientTint?

        var body: some View {
            let palette = tint?.palette ?? .fallback
            configuration.label
                .foregroundStyle(isFocused ? palette.groundColor : SonidoColor.textPrimary)
                .padding(.horizontal, Spacing.lg)
                .frame(minHeight: Sizes.capsuleLarge)
                .background {
                    Capsule().fill(isFocused ? SonidoColor.textPrimary : .clear)
                }
                .sonidoShadow(.float, tint: isFocused ? palette.shadowColor : .clear)
                .scaleEffect(configuration.isPressed ? 0.98 : (isFocused ? 1.03 : 1))
                .animation(Motion.press, value: configuration.isPressed)
                .animation(Motion.focus, value: isFocused)
        }
    }
}
