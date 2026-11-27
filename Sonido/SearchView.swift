import SonidoDesign
import SonidoKit
import SwiftUI

/// The Search tab: recent searches while the field is empty, then tracks, artists and albums.
/// Tapping a track plays only that track; results never become a queue. The search field lives
/// in the navigation bar, so the bar must stay visible (transparent) here.
struct SearchView: View {
    @Environment(SearchStore.self) private var search
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @State private var path: [SearchRoute] = []

    var body: some View {
        @Bindable var search = search
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if search.trimmedQuery.isEmpty {
                        recents
                    } else {
                        results
                    }
                }
                .padding(.horizontal, Spacing.md)
                .padding(.bottom, Spacing.xxl)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .foregroundStyle(SonidoColor.textPrimary)
            .background { AmbientBackground() }
            .overlay { stateOverlay }
            .safeAreaInset(edge: .top) { errorBanner }
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: SearchRoute.self) { route in
                switch route {
                case .artist(let artist): ArtistView(artist: artist, tracks: library.trackList(for: artist))
                case .album(let album): AlbumView(album: album, tracks: library.trackList(for: album))
                }
            }
        }
        .searchable(text: $search.query, prompt: "Artists, songs, albums")
    }

    // MARK: Recents

    @ViewBuilder private var recents: some View {
        let items = search.recents.items
        if items.isEmpty {
            Text("Find any artist, song or album in your library.")
                .sonidoText(.body)
                .foregroundStyle(SonidoColor.textSecondary)
                .padding(.horizontal, Spacing.xs)
                .padding(.top, Spacing.md)
        } else {
            HStack {
                Text("Recent")
                    .sonidoText(.title, .semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Clear") { search.recents.clear() }
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .frame(minHeight: Sizes.tapTarget)
                    .accessibilityLabel("Clear recent searches")
            }
            .padding(.horizontal, Spacing.xs)
            .padding(.top, Spacing.md)
            ForEach(items, id: \.self) { query in
                Button {
                    search.query = query
                } label: {
                    HStack(spacing: Spacing.sm) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(SonidoColor.textTertiary)
                        Text(query).lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.left")
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                    .sonidoText(.title)
                    .frame(minHeight: Sizes.capsule)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(SonidoColor.hairline).frame(height: 1)
                }
                .padding(.horizontal, Spacing.xs)
                .accessibilityLabel("Search for \(query)")
            }
        }
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        let results = search.results
        if !results.tracks.isEmpty {
            sectionHeader("Tracks")
            ForEach(results.tracks) { track in
                TrackRow(track: track, accessory: .heart) {
                    search.didSelectResult()
                    engine.play([track])
                }
            }
        }
        if !results.artists.isEmpty {
            sectionHeader("Artists")
            tileRow {
                ForEach(results.artists) { artist in
                    Button {
                        open(.artist(artist))
                    } label: {
                        ResultTile(title: artist.title, subtitle: nil, artworkPath: artist.artworkPath, size: Sizes.artistTile)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(artist.title), artist")
                }
            }
        }
        if !results.albums.isEmpty {
            sectionHeader("Albums")
            tileRow {
                ForEach(results.albums) { album in
                    Button {
                        open(.album(album))
                    } label: {
                        ResultTile(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath, size: Sizes.albumTile)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(album.title), album by \(album.artist)")
                }
            }
        }
    }

    private func open(_ route: SearchRoute) {
        search.didSelectResult()
        path.append(route)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .sonidoText(.title, .semibold)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, Spacing.xs)
            .padding(.top, Spacing.lg)
            .padding(.bottom, Spacing.xs)
    }

    /// A horizontal row that scrolls edge to edge, its first tile on the screen margin.
    private func tileRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Spacing.md) { content() }
        }
        .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
        .scrollIndicators(.hidden)
        .padding(.horizontal, -Spacing.md)
    }

    // MARK: States

    @ViewBuilder private var stateOverlay: some View {
        if !search.trimmedQuery.isEmpty, search.results.isEmpty {
            switch search.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                MessageView(systemImage: "exclamationmark.triangle", title: "Couldn't search", message: error.message) {
                    Button("Try Again") { search.retry() }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                MessageView(
                    systemImage: "magnifyingglass", title: "No results for “\(search.resultsQuery)”",
                    message: "Try another spelling, or fewer words."
                ) {}
            }
        }
    }

    @ViewBuilder private var errorBanner: some View {
        if case .failed(let error) = search.state, !search.results.isEmpty {
            Label(error.message, systemImage: "wifi.exclamationmark")
                .sonidoText(.caption)
                .foregroundStyle(SonidoColor.textPrimary)
                .padding(.horizontal, Spacing.sm)
                .padding(.vertical, Spacing.xs)
                .glassCapsule()
                .padding(.horizontal, Spacing.md)
        }
    }
}

/// An artist or album in a results row: rounded-square artwork, title, optional second line.
private struct ResultTile: View {
    let title: String
    let subtitle: String?
    let artworkPath: String?
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            ArtworkView(path: artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: size, height: size)
                .padding(.bottom, Spacing.xxs)
            Text(title)
                .sonidoText(.caption, .semibold)
                .lineLimit(1)
            if let subtitle {
                Text(subtitle)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(width: size, alignment: .leading)
        .contentShape(.rect)
    }
}

#Preview("Search tab") {
    let client = PlexClient(
        baseURL: URL(string: "http://127.0.0.1:32400")!, token: "",
        clientInfo: PlexClientInfo(identifier: "preview", deviceName: "Preview"))
    let recents = {
        let recents = RecentSearches(defaults: UserDefaults(suiteName: "SearchViewPreview")!)
        recents.clear()
        ["low tenants", "nocturnes", "bossa nova"].reversed().forEach(recents.add)
        return recents
    }()
    TabView(selection: .constant(1)) {
        Tab("Favorites", systemImage: "heart.fill", value: 0) { Color.clear }
        Tab("Search", systemImage: "magnifyingglass", value: 1, role: .search) { SearchView() }
    }
    .environment(SearchStore(library: client, recents: recents))
    .environment(LibraryStore(library: client))
    .environment(FavoritesStore(library: client))
    .environment(PlaybackEngine(player: AVQueueAudioPlayer()) { _ in nil })
}
