import SonidoDesign
import SonidoKit
import SwiftUI

/// The Search tab on Apple TV: the system search field and keyboard on top, then rows of
/// tracks, artists and albums. Selecting a track plays only that track.
struct TVSearchView: View {
    let openNowPlaying: () -> Void
    @Environment(SearchStore.self) private var search
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @State private var path: [Route] = []
    @State private var focusTint: AmbientTint
    @State private var followsFocus = false
    @FocusState private var focus: Focus?

    enum Focus: Hashable {
        case track(Track.ID)
        case artist(Artist.ID)
        case album(Album.ID)
    }

    init(palettes: PaletteStore, openNowPlaying: @escaping () -> Void) {
        self.openNowPlaying = openNowPlaying
        _focusTint = State(initialValue: AmbientTint(store: palettes))
    }

    var body: some View {
        @Bindable var search = search
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    if search.trimmedQuery.isEmpty {
                        recents
                    } else {
                        results
                    }
                }
                .padding(.bottom, Spacing.xxl)
            }
            .scrollClipDisabled()
            .foregroundStyle(SonidoColor.textPrimary)
            .background { background }
            .overlay { stateOverlay }
            .onChange(of: focus) { _, newValue in
                guard let newValue else { return }
                followsFocus = true
                focusTint.follow(path: artworkPath(for: newValue))
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .artist(let artist):
                    TVArtistView(artist: artist, tracks: library.trackList(for: artist), openNowPlaying: openNowPlaying)
                case .album(let album):
                    TVAlbumView(album: album, tracks: library.trackList(for: album), openNowPlaying: openNowPlaying)
                default:
                    EmptyView()  // Library routes arrive on tvOS in the next step.
                }
            }
        }
        // On the NavigationStack (as on iOS): attached inside it, tvOS showed the keyboard but
        // never wrote into the field.
        .searchable(text: $search.query, prompt: "Artists, songs, albums")
    }

    /// The room follows the focused result (palette only; the shapes change per track);
    /// before any result was focused, the playing track.
    @ViewBuilder private var background: some View {
        if followsFocus {
            AmbientBackground(palette: focusTint.palette, animation: Motion.focusTint)
        } else {
            AmbientBackground()
        }
    }

    // MARK: Recents

    @ViewBuilder private var recents: some View {
        let items = search.recents.items
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text("Recent")
                    .sonidoText(.body, .semibold)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal) {
                    HStack(spacing: Spacing.md) {
                        ForEach(items, id: \.self) { query in
                            Button {
                                search.query = query
                            } label: {
                                Label(query, systemImage: "clock.arrow.circlepath")
                            }
                            .buttonStyle(.sonidoSecondary)
                            .accessibilityLabel("Search for \(query)")
                        }
                        Button("Clear") { search.recents.clear() }
                            .buttonStyle(.sonidoSecondary)
                            .accessibilityLabel("Clear recent searches")
                    }
                    .padding(.vertical, Spacing.md)
                }
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.xl)
        }
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        let results = search.results
        if !results.tracks.isEmpty {
            row("Tracks") {
                ForEach(results.tracks) { track in
                    TVFocusTile(
                        title: track.title, subtitle: track.artist, artworkPath: track.artworkPath,
                        isCurrent: engine.currentTrack?.id == track.id
                    ) {
                        search.didSelectResult()
                        engine.play([track])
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
        }
        if !results.artists.isEmpty {
            row("Artists") {
                ForEach(results.artists) { artist in
                    TVFocusTile(title: artist.title, artworkPath: artist.artworkPath) { open(.artist(artist)) }
                        .focused($focus, equals: .artist(artist.id))
                }
            }
        }
        if !results.albums.isEmpty {
            row("Albums") {
                ForEach(results.albums) { album in
                    TVFocusTile(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath) {
                        open(.album(album))
                    }
                    .focused($focus, equals: .album(album.id))
                }
            }
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .sonidoText(.body, .semibold)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Spacing.screen)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .bottom, spacing: Spacing.tileGap) { content() }
                    .padding(.top, Spacing.xl)  // room for the focus lift
                    .padding(.bottom, Spacing.md)
            }
            .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
        }
    }

    private func open(_ route: Route) {
        search.didSelectResult()
        path.append(route)
    }

    private func artworkPath(for focus: Focus) -> String? {
        let results = search.results
        switch focus {
        case .track(let id): return results.tracks.first { $0.id == id }?.artworkPath
        case .artist(let id): return results.artists.first { $0.id == id }?.artworkPath
        case .album(let id): return results.albums.first { $0.id == id }?.artworkPath
        }
    }

    // MARK: States

    @ViewBuilder private var stateOverlay: some View {
        if !search.trimmedQuery.isEmpty, search.results.isEmpty {
            switch search.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                VStack(spacing: Spacing.md) {
                    Text("Couldn't search").sonidoText(.title, .semibold)
                    Text(error.message)
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Button("Try Again") { search.retry() }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                VStack(spacing: Spacing.md) {
                    Text("No results for “\(search.resultsQuery)”").sonidoText(.title, .semibold)
                    Text("Try another spelling, or fewer words.")
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                }
            }
        }
    }
}
