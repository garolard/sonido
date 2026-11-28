import SonidoDesign
import SonidoKit
import SwiftUI

/// A see-all grid on Apple TV: "Library" caption, a big title, an optional sort and the tiles.
struct TVGrid<Accessory: View, Content: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Library")
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textTertiary)
                        Text(title)
                            .sonidoText(.displayHero)
                            .accessibilityAddTraits(.isHeader)
                        if let subtitle {
                            Text(subtitle)
                                .font(.sonido(.body).monospacedDigit())
                                .foregroundStyle(SonidoColor.textSecondary)
                        }
                    }
                    Spacer()
                    accessory
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: Sizes.tile, maximum: Sizes.tile), spacing: Spacing.tileGap)],
                    alignment: .leading, spacing: Spacing.xxl
                ) {
                    content
                }
                .padding(.top, Spacing.lg)  // room for the focus lift
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.xl)
        }
        .scrollClipDisabled()
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
    }
}

/// A sort picker shown as a secondary capsule.
struct TVSortMenu<Sort: Hashable & CaseIterable>: View where Sort.AllCases: RandomAccessCollection {
    @Binding var sort: Sort
    let label: (Sort) -> String

    var body: some View {
        Menu {
            Picker("Sort", selection: $sort) {
                ForEach(Sort.allCases, id: \.self) { Text(label($0)).tag($0) }
            }
        } label: {
            Label(label(sort), systemImage: "arrow.up.arrow.down")
        }
        .menuStyle(.button)
        .buttonStyle(.sonidoSecondary)
        .accessibilityLabel("Sort: \(label(sort))")
    }
}

/// Loading and error states for a see-all list.
struct TVCatalogOverlay: View {
    let isEmpty: Bool
    let state: LoadState
    let retry: () async -> Void

    var body: some View {
        if isEmpty {
            switch state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                VStack(spacing: Spacing.md) {
                    Text("Couldn't load this list").sonidoText(.title, .semibold)
                    Text(error.message)
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Button("Try Again") { Task { await retry() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                Text("Nothing here yet.").sonidoText(.title, .semibold)
            }
        }
    }
}

struct TVArtistGridView: View {
    @State private var store: CatalogListStore<Artist, ArtistSort>
    @Environment(\.openRoute) private var openRoute

    init(store: CatalogListStore<Artist, ArtistSort>) {
        _store = State(initialValue: store)
    }

    var body: some View {
        @Bindable var store = store
        TVGrid(title: "Artists", subtitle: store.state == .loaded ? "\(store.items.count) artists" : nil) {
            TVSortMenu(sort: $store.sort) { $0.label }
        } content: {
            ForEach(store.items) { artist in
                TVFocusTile(title: artist.title, artworkPath: artist.artworkPath) { openRoute(.artist(artist)) }
            }
        }
        .overlay { TVCatalogOverlay(isEmpty: store.items.isEmpty, state: store.state) { await store.refresh() } }
        .task { if store.state == .idle { await store.refresh() } }
    }
}

struct TVAlbumGridView: View {
    @State private var store: CatalogListStore<Album, AlbumSort>
    @Environment(\.openRoute) private var openRoute

    init(store: CatalogListStore<Album, AlbumSort>) {
        _store = State(initialValue: store)
    }

    var body: some View {
        @Bindable var store = store
        TVGrid(title: "Albums", subtitle: store.state == .loaded ? "\(store.items.count) albums" : nil) {
            TVSortMenu(sort: $store.sort) { $0.label }
        } content: {
            ForEach(store.items) { album in
                TVFocusTile(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath) {
                    openRoute(.album(album))
                }
            }
        }
        .overlay { TVCatalogOverlay(isEmpty: store.items.isEmpty, state: store.state) { await store.refresh() } }
        .task { if store.state == .idle { await store.refresh() } }
    }
}

struct TVPlaylistGridView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.openRoute) private var openRoute

    var body: some View {
        TVGrid(title: "Playlists", subtitle: "\(library.playlists.items.count) playlists") {
            EmptyView()
        } content: {
            ForEach(library.playlists.items) { playlist in
                TVFocusTile(title: playlist.title, subtitle: playlist.tvSubtitle, artworkPath: playlist.artworkPath) {
                    openRoute(.playlist(playlist))
                }
            }
        }
    }
}

/// Every track, as a focusable list with a sort. Selecting one plays the list from there.
struct TVAllTracksView: View {
    @State private var store: CatalogListStore<Track, TrackSort>
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(\.openNowPlaying) private var openNowPlaying
    @FocusState private var focus: TVDetailFocus?

    init(store: CatalogListStore<Track, TrackSort>) {
        _store = State(initialValue: store)
    }

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Library")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("All tracks")
                            .sonidoText(.displayHero)
                            .accessibilityAddTraits(.isHeader)
                        if store.state == .loaded {
                            Text(store.items.count.trackCount)
                                .font(.sonido(.body).monospacedDigit())
                                .foregroundStyle(SonidoColor.textSecondary)
                        }
                    }
                    Spacer()
                    TVSortMenu(sort: $store.sort) { $0.label }
                }
                TVPlayShuffleButtons(tracks: store.items, source: "All tracks", focus: $focus, openNowPlaying: { openNowPlaying() })
                    .padding(.vertical, Spacing.lg)
                LazyVStack(alignment: .leading, spacing: Spacing.xxs) {
                    ForEach(Array(store.items.enumerated()), id: \.element.id) { index, track in
                        Button {
                            engine.play(store.items, at: index, from: "All tracks")
                            openNowPlaying()
                        } label: {
                            TVTrackRowLabel(
                                number: nil, track: track, showsArtist: true,
                                isCurrent: engine.currentTrack?.id == track.id, isFavorite: favorites.isFavorite(track))
                        }
                        .buttonStyle(TVListRowStyle())
                        .focused($focus, equals: .track(track.id))
                        .accessibilityLabel("\(track.title), \(track.artist)")
                        .tvTrackMenu(track)
                    }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.xl)
        }
        .scrollClipDisabled()
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { TVCatalogOverlay(isEmpty: store.items.isEmpty, state: store.state) { await store.refresh() } }
        .defaultFocus($focus, .play)
        .task { if store.state == .idle { await store.refresh() } }
    }
}
