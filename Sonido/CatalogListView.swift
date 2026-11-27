import SonidoDesign
import SonidoKit
import SwiftUI

/// A "See all" list. A plain `List` restyled to the room (SwiftUI's section index only exists on
/// `List`), with a sort menu and, on A–Z sorts, lettered sections and the index.
struct CatalogListView<Item: Identifiable & Sendable, Sort: RawRepresentable & CaseIterable & Hashable & Sendable, Header: View, Row: View>:
    View
where Sort.RawValue == String, Item.ID: Sendable, Sort.AllCases: RandomAccessCollection {
    let title: String
    let countLabel: (Int) -> String
    let sortLabel: (Sort) -> String
    @State private var store: CatalogListStore<Item, Sort>
    @ViewBuilder let header: () -> Header
    @ViewBuilder let row: (Item) -> Row

    init(
        title: String, store: CatalogListStore<Item, Sort>, countLabel: @escaping (Int) -> String,
        sortLabel: @escaping (Sort) -> String, @ViewBuilder header: @escaping () -> Header,
        @ViewBuilder row: @escaping (Item) -> Row
    ) {
        self.title = title
        self.countLabel = countLabel
        self.sortLabel = sortLabel
        _store = State(initialValue: store)
        self.header = header
        self.row = row
    }

    var body: some View {
        @Bindable var store = store
        List {
            VStack(alignment: .leading, spacing: Spacing.md) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(title)
                            .sonidoText(.display)
                            .accessibilityAddTraits(.isHeader)
                        if store.state == .loaded {
                            Text(countLabel(store.items.count))
                                .font(.sonido(.caption).monospacedDigit())
                                .foregroundStyle(SonidoColor.textTertiary)
                        }
                    }
                    Spacer()
                    Menu {
                        Picker("Sort", selection: $store.sort) {
                            ForEach(Sort.allCases, id: \.self) { Text(sortLabel($0)).tag($0) }
                        }
                    } label: {
                        Chip(sortLabel(store.sort), systemImage: "chevron.down")
                            .frame(minHeight: Sizes.tapTarget)
                    }
                    .accessibilityLabel("Sort: \(sortLabel(store.sort))")
                }
                header()
            }
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, Spacing.md)
            .clearListRow()

            if store.isAlphabetical {
                ForEach(store.sections) { section in
                    Section {
                        ForEach(section.items) { row($0).clearListRow() }
                    } header: {
                        Text(section.letter)
                            .sonidoText(.caption, .semibold)
                            .foregroundStyle(SonidoColor.textTertiary)
                            .padding(.horizontal, Spacing.xs)
                    }
                    .sectionIndexLabel(section.letter)
                }
            } else {
                ForEach(store.items) { row($0).clearListRow() }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .listSectionIndexVisibility(.visible)
        .tint(SonidoColor.textPrimary)  // the A–Z index; pink is only for hearts
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { stateOverlay }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
        .task { if store.state == .idle { await store.refresh() } }
    }

    @ViewBuilder private var stateOverlay: some View {
        if store.items.isEmpty {
            switch store.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                MessageView(systemImage: "exclamationmark.triangle", title: "Couldn't load \(title.lowercased())", message: error.message) {
                    Button("Try Again") { Task { await store.refresh() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                MessageView(systemImage: "music.note", title: "Nothing here yet", message: "Your library has no \(title.lowercased()).") {}
            }
        }
    }
}

extension View {
    /// A `List` row with no stock chrome: no background, no separator, our own insets.
    func clearListRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: Spacing.md, bottom: 0, trailing: Spacing.md))
    }
}

/// Artwork, title and an optional second line, for artist and album lists.
struct CatalogRow: View {
    let title: String
    var subtitle: String? = nil
    let artworkPath: String?

    var body: some View {
        HStack(spacing: Spacing.md) {
            ArtworkView(path: artworkPath, size: .small, shape: .rounded(Radius.artRow))
                .frame(width: Sizes.rowArt, height: Sizes.rowArt)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title).sonidoText(.body, .semibold)
                if let subtitle {
                    Text(subtitle)
                        .sonidoText(.caption)
                        .foregroundStyle(SonidoColor.textTertiary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.xs)
        .frame(minHeight: Sizes.row)
        .contentShape(.rect)
    }
}

struct ArtistListView: View {
    let store: CatalogListStore<Artist, ArtistSort>

    var body: some View {
        CatalogListView(
            title: "Artists", store: store, countLabel: { "\($0) artists" }, sortLabel: { $0.label }
        ) {
            EmptyView()
        } row: { artist in
            NavigationLink(value: Route.artist(artist)) {
                CatalogRow(title: artist.title, artworkPath: artist.artworkPath)
            }
        }
    }
}

struct AlbumListView: View {
    let store: CatalogListStore<Album, AlbumSort>

    var body: some View {
        CatalogListView(
            title: "Albums", store: store, countLabel: { "\($0) albums" }, sortLabel: { $0.label }
        ) {
            EmptyView()
        } row: { album in
            NavigationLink(value: Route.album(album)) {
                CatalogRow(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath)
            }
        }
    }
}

/// Every track. Tapping one plays the whole list, in the current sort, from there.
struct AllTracksView: View {
    let store: CatalogListStore<Track, TrackSort>
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        CatalogListView(
            title: "All tracks", store: store, countLabel: { $0.trackCount }, sortLabel: { $0.label }
        ) {
            if !store.items.isEmpty {
                PlayShuffleButtons(tracks: store.items, source: "All tracks")
            }
        } row: { track in
            TrackRow(track: track) {
                engine.play(store.items, at: store.position(of: track) ?? 0, from: "All tracks")
            }
        }
    }
}

/// Every playlist, as a two-column grid of tiles.
struct PlaylistGridView: View {
    @Environment(LibraryStore.self) private var library

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                Text("Playlists")
                    .sonidoText(.display)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Spacing.xs)
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: Spacing.md), GridItem(.flexible(), spacing: Spacing.md)],
                    spacing: Spacing.lg
                ) {
                    ForEach(library.playlists.items) { playlist in
                        NavigationLink(value: Route.playlist(playlist)) {
                            Tile(
                                title: playlist.title, subtitle: playlist.detailLine(), artworkPath: playlist.artworkPath,
                                badge: playlist.isSmart ? "Smart" : nil)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Spacing.xs)
            }
            .padding(.horizontal, Spacing.md)
            .padding(.top, Spacing.md)
            .padding(.bottom, Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }
}
