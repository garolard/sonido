import SonidoDesign
import SonidoKit
import SwiftUI

/// An album or a playlist on Apple TV: artwork on the left; title, Play and Shuffle and the track
/// list on the right. Selecting a track plays the list from there.
struct TVTrackListScreen: View {
    let kind: String
    let title: String
    let artworkPath: String?
    let showsArtist: Bool
    /// The line under the title, given the loaded track count (nil while loading).
    let detail: (Int?) -> String
    let openNowPlaying: () -> Void
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @FocusState private var focus: TVDetailFocus?

    init(
        kind: String, title: String, artworkPath: String?, showsArtist: Bool, tracks: TrackListStore,
        openNowPlaying: @escaping () -> Void, detail: @escaping (Int?) -> String
    ) {
        self.kind = kind
        self.title = title
        self.artworkPath = artworkPath
        self.showsArtist = showsArtist
        self.detail = detail
        self.openNowPlaying = openNowPlaying
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.xxxl) {
            ArtworkView(path: artworkPath, size: .large, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.albumArt, height: Sizes.albumArt)
                .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(kind)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                Text(title)
                    .sonidoText(.displayHero)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(detail(tracks.state == .loaded ? tracks.tracks.count : nil))
                    .font(.sonido(.body).monospacedDigit())
                    .foregroundStyle(SonidoColor.textSecondary)
                TVPlayShuffleButtons(tracks: tracks.tracks, source: title, focus: $focus, openNowPlaying: openNowPlaying)
                    .padding(.vertical, Spacing.lg)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Spacing.xxs) {
                        ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                            Button {
                                engine.play(tracks.tracks, at: index, from: title)
                                openNowPlaying()
                            } label: {
                                TVTrackRowLabel(
                                    number: index + 1, track: track, showsArtist: showsArtist,
                                    isCurrent: engine.currentTrack?.id == track.id, isFavorite: favorites.isFavorite(track))
                            }
                            .buttonStyle(TVListRowStyle())
                            .focused($focus, equals: .track(track.id))
                            .accessibilityLabel("\(index + 1). \(track.title)")
                            .tvTrackMenu(track)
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
}

struct TVAlbumView: View {
    let album: Album
    let tracks: TrackListStore
    let openNowPlaying: () -> Void

    var body: some View {
        TVTrackListScreen(
            kind: "Album", title: album.title, artworkPath: album.artworkPath, showsArtist: false, tracks: tracks,
            openNowPlaying: openNowPlaying
        ) { count in
            count.map { "\(album.byline) · \($0.trackCount)" } ?? album.byline
        }
    }
}

struct TVPlaylistView: View {
    let playlist: Playlist
    let tracks: TrackListStore
    let openNowPlaying: () -> Void

    var body: some View {
        TVTrackListScreen(
            kind: playlist.isSmart ? "Smart playlist" : "Playlist", title: playlist.title,
            artworkPath: playlist.artworkPath, showsArtist: true, tracks: tracks, openNowPlaying: openNowPlaying
        ) { count in
            playlist.detailLine(trackCount: count)
        }
    }
}

/// Number (or waveform while playing), title, optional artist, heart and duration.
struct TVTrackRowLabel: View {
    let number: Int?
    let track: Track
    let showsArtist: Bool
    let isCurrent: Bool
    let isFavorite: Bool
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack(spacing: Spacing.md) {
            if number != nil || isCurrent {
                Group {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                    } else if let number {
                        Text("\(number)")
                    }
                }
                .font(.sonido(.body).monospacedDigit())
                .opacity(0.7)
                .frame(width: Spacing.xl, alignment: .leading)
            }
            Text(track.title)
                .sonidoText(.body, .semibold)
                .lineLimit(1)
            Spacer(minLength: Spacing.md)
            if showsArtist {
                Text(track.artist)
                    .sonidoText(.caption)
                    .lineLimit(1)
                    .opacity(0.7)
            }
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
struct TVListRowStyle: ButtonStyle {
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

extension View {
    /// Long-press menu: Play Next, Add to Queue, heart or unheart.
    func tvTrackMenu(_ track: Track) -> some View {
        modifier(TVTrackMenu(track: track))
    }
}

private struct TVTrackMenu: ViewModifier {
    let track: Track
    @Environment(FavoritesStore.self) private var favorites

    func body(content: Content) -> some View {
        content.contextMenu {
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
