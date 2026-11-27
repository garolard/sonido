import SonidoDesign
import SonidoKit
import SwiftUI

struct TVFavoritesView: View {
    let serverName: String
    let openNowPlaying: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.scenePhase) private var scenePhase
    @State private var focusTint: AmbientTint
    @State private var heroTrackID: Track.ID?
    @FocusState private var focus: Focus?

    enum Focus: Hashable {
        case play
        case shuffle
        case nowPlaying
        case track(Track.ID)
    }

    init(serverName: String, palettes: PaletteStore, openNowPlaying: @escaping () -> Void) {
        self.serverName = serverName
        self.openNowPlaying = openNowPlaying
        _focusTint = State(initialValue: AmbientTint(store: palettes))
    }

    private var heroTrack: Track? {
        heroTrackID.flatMap { id in favorites.tracks.first { $0.id == id } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar
            Spacer(minLength: Spacing.xxl)
            hero
            if !favorites.tracks.isEmpty {
                tiles.padding(.top, Spacing.lg)
            }
        }
        .padding(.top, Spacing.screenTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { background }
        .overlay { stateOverlay }
        .defaultFocus($focus, .play)
        .onChange(of: favorites.tracks.isEmpty) { _, isEmpty in
            // Play is disabled while loading, so focus first lands elsewhere; move it once
            // there's something to play.
            if !isEmpty { focus = .play }
        }
        .onChange(of: focus) { _, newValue in
            guard case .track(let id) = newValue else { return }
            heroTrackID = id
            focusTint.follow(path: favorites.tracks.first { $0.id == id }?.artworkPath)
        }
        .task { if favorites.state == .idle { await favorites.refresh() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await favorites.refresh() } }
        }
    }

    /// The room follows the focused tile; before any tile was focused, the playing track.
    @ViewBuilder private var background: some View {
        if heroTrackID != nil {
            AmbientBackground(palette: focusTint.palette, animation: Motion.focusTint)
        } else {
            AmbientBackground()
        }
    }

    private var topBar: some View {
        HStack(spacing: Spacing.md) {
            Button {
                engine.play(favorites.tracks)
                openNowPlaying()
            } label: {
                Label("Play", systemImage: "play.fill")
            }
            .buttonStyle(.sonidoPrimary)
            .focused($focus, equals: .play)
            Button {
                engine.play(favorites.tracks, shuffled: true)
                openNowPlaying()
            } label: {
                Label("Shuffle", systemImage: "shuffle")
            }
            .buttonStyle(.sonidoSecondary)
            .focused($focus, equals: .shuffle)
            Spacer()
            if let current = engine.currentTrack {
                Button(action: openNowPlaying) {
                    HStack(spacing: Spacing.sm) {
                        ArtworkView(path: current.artworkPath, size: .small, shape: .round)
                            .frame(width: Sizes.miniRing, height: Sizes.miniRing)
                        Text(current.title).lineLimit(1)
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                    }
                }
                .buttonStyle(.sonidoSecondary(height: Sizes.capsuleLarge))
                .focused($focus, equals: .nowPlaying)
                .accessibilityLabel("Now playing: \(current.title)")
            }
            Menu {
                Button("Sign Out", role: .destructive) { model.signOut() }
            } label: {
                Label(serverName, systemImage: "server.rack")
            }
            .menuStyle(.button)
            .buttonStyle(.sonidoSecondary)
        }
        .disabled(favorites.tracks.isEmpty && engine.currentTrack == nil)
        .padding(.horizontal, Spacing.screen)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(favorites.tracks.isEmpty ? serverName : "\(favorites.tracks.count) favorites")
                .sonidoText(.caption)
                .foregroundStyle(SonidoColor.textSecondary)
            Text(heroTrack?.title ?? "Favorites")
                .sonidoText(.displayHero)
                .lineLimit(1)
            if let heroTrack {
                Text([heroTrack.artist, heroTrack.album].filter { !$0.isEmpty }.joined(separator: " · "))
                    .sonidoText(.title)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .lineLimit(1)
                Text("Press to play · hold for options")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                    .padding(.top, Spacing.xs)
            }
        }
        .padding(.horizontal, Spacing.screen)
        .animation(Motion.focusTint, value: heroTrackID)
    }

    private var tiles: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .bottom, spacing: Spacing.tileGap) {
                ForEach(Array(favorites.tracks.enumerated()), id: \.element.id) { index, track in
                    TVFocusTile(track: track, isCurrent: engine.currentTrack?.id == track.id) {
                        engine.play(favorites.tracks, at: index)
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
            .padding(.top, Spacing.huge)  // room for the focus lift
            .padding(.bottom, Spacing.xxl)
        }
        .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
        .scrollClipDisabled()
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private var stateOverlay: some View {
        if favorites.tracks.isEmpty {
            switch favorites.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                VStack(spacing: Spacing.md) {
                    Text("Couldn't load favorites").sonidoText(.title, .semibold)
                    Text(error.message)
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Button("Try Again") { Task { await favorites.refresh() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                VStack(spacing: Spacing.md) {
                    Image(systemName: "heart")
                        .font(.sonido(.display))
                        .foregroundStyle(SonidoColor.heart)
                    Text("No favorites yet").sonidoText(.title, .semibold)
                    Text("Heart songs in Sonido or any Plex app and they'll show up here.")
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                }
            }
        }
    }
}
