import SonidoDesign
import SonidoKit
import SwiftUI

/// An artist on Apple TV: name, Play and Shuffle, artwork, then a row of their tracks.
struct TVArtistView: View {
    let artist: Artist
    let openNowPlaying: () -> Void
    @State private var tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @FocusState private var focus: TVDetailFocus?

    init(artist: Artist, tracks: TrackListStore, openNowPlaying: @escaping () -> Void) {
        self.artist = artist
        self.openNowPlaying = openNowPlaying
        _tracks = State(initialValue: tracks)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: Spacing.xxl) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Artist")
                        .sonidoText(.caption)
                        .foregroundStyle(SonidoColor.textTertiary)
                    Text(artist.title)
                        .sonidoText(.displayHero)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    if tracks.state == .loaded {
                        Text("\(tracks.tracks.count.trackCount) · most played first")
                            .font(.sonido(.body).monospacedDigit())
                            .foregroundStyle(SonidoColor.textSecondary)
                    }
                    TVPlayShuffleButtons(tracks: tracks.tracks, focus: $focus, openNowPlaying: openNowPlaying)
                        .padding(.top, Spacing.lg)
                }
                Spacer(minLength: 0)
                ArtworkView(path: artist.artworkPath, size: .large, shape: .rounded(Radius.artTile))
                    .frame(width: Sizes.artistArt, height: Sizes.artistArt)
                    .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)
            }
            .padding(.horizontal, Spacing.screen)

            if !tracks.tracks.isEmpty {
                Text("Tracks")
                    .sonidoText(.body, .semibold)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Spacing.screen)
                    .padding(.top, Spacing.xl)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .bottom, spacing: Spacing.tileGap) {
                        ForEach(Array(tracks.tracks.enumerated()), id: \.element.id) { index, track in
                            TVFocusTile(track: track, isCurrent: engine.currentTrack?.id == track.id) {
                                engine.play(tracks.tracks, at: index)
                                openNowPlaying()
                            }
                            .focused($focus, equals: .track(track.id))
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
                    .padding(.top, Spacing.xl)  // room for the focus lift
                    .padding(.bottom, Spacing.xxl)
                }
                .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
            }
        }
        .padding(.top, Spacing.screenTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { TVTrackListOverlay(store: tracks) }
        .defaultFocus($focus, .play)
        .onChange(of: tracks.tracks.isEmpty) { _, isEmpty in
            // Play is disabled while loading, so focus lands elsewhere first.
            if !isEmpty { focus = .play }
        }
        .task { if tracks.state == .idle { await tracks.refresh() } }
    }
}

/// Focus targets on the artist and album screens.
enum TVDetailFocus: Hashable {
    case play
    case shuffle
    case track(Track.ID)
}

/// Play (white) and Shuffle for a list of tracks; both open Now Playing.
struct TVPlayShuffleButtons: View {
    let tracks: [Track]
    var focus: FocusState<TVDetailFocus?>.Binding
    let openNowPlaying: () -> Void
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack(spacing: Spacing.md) {
            Button {
                engine.play(tracks)
                openNowPlaying()
            } label: {
                Label("Play", systemImage: "play.fill")
            }
            .buttonStyle(.sonidoPrimary)
            .focused(focus, equals: .play)
            Button {
                engine.play(tracks, shuffled: true)
                openNowPlaying()
            } label: {
                Label("Shuffle", systemImage: "shuffle")
            }
            .buttonStyle(.sonidoSecondary)
            .focused(focus, equals: .shuffle)
        }
        .disabled(tracks.isEmpty)
    }
}

/// Loading, error and empty states for an artist's or an album's tracks.
struct TVTrackListOverlay: View {
    let store: TrackListStore

    var body: some View {
        if store.tracks.isEmpty {
            switch store.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                VStack(spacing: Spacing.md) {
                    Text("Couldn't load tracks").sonidoText(.title, .semibold)
                    Text(error.message)
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Button("Try Again") { Task { await store.refresh() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                Text("No tracks in this library.")
                    .sonidoText(.title, .semibold)
            }
        }
    }
}
