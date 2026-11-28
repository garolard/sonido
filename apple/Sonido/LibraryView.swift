import SonidoDesign
import SonidoKit
import SwiftUI

/// The Library tab: shelves of recently added tracks, playlists, most played artists and recent
/// albums, each opening its full list, then all tracks.
struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @Environment(Connectivity.self) private var connectivity: Connectivity?
    @Environment(DownloadStore.self) private var downloads: DownloadStore?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        if connectivity?.isOnline == false {
                            Text(OfflineLine.text(downloads))
                                .sonidoText(.caption)
                                .foregroundStyle(SonidoColor.textTertiary)
                        }
                        Text("Library")
                            .sonidoText(.display)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .padding(.horizontal, Spacing.xs)
                    .padding(.top, Spacing.screenTop)
                    recentShelf
                    playlistShelf
                    artistShelf
                    albumShelf
                    allTracks
                }
                .padding(.horizontal, Spacing.md)
                .padding(.bottom, Spacing.xxl)
            }
            .scrollIndicators(.hidden)
            .foregroundStyle(SonidoColor.textPrimary)
            .background { AmbientBackground() }
            .overlay { stateOverlay }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .refreshable { await library.refresh() }
            .task { if library.isIdle { await library.refresh() } }
            .routeDestinations()
        }
    }

    // MARK: Shelves

    @ViewBuilder private var recentShelf: some View {
        let tracks = library.recentTracks.items
        if !tracks.isEmpty {
            shelf("Recently added", seeAll: .allTracks) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    Button {
                        engine.play(tracks, at: index, from: "Recently added")
                    } label: {
                        Tile(title: track.title, subtitle: track.artist, artworkPath: track.artworkPath, size: Sizes.albumTile)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { QueueMenuItems(tracks: [track], name: track.title) }
                }
            }
        }
    }

    @ViewBuilder private var playlistShelf: some View {
        let playlists = library.playlists.items
        if !playlists.isEmpty {
            shelf("Playlists", seeAll: .allPlaylists) {
                ForEach(playlists) { playlist in
                    NavigationLink(value: Route.playlist(playlist)) {
                        Tile(
                            title: playlist.title, subtitle: playlist.trackCount.trackCount,
                            artworkPath: playlist.artworkPath, size: Sizes.albumTile, badge: playlist.isSmart ? "Smart" : nil)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var artistShelf: some View {
        let artists = library.topArtists.items
        if !artists.isEmpty {
            shelf("Artists", seeAll: .allArtists) {
                ForEach(artists) { artist in
                    NavigationLink(value: Route.artist(artist)) {
                        Tile(title: artist.title, artworkPath: artist.artworkPath, size: Sizes.artistTile)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var albumShelf: some View {
        let albums = library.recentAlbums.items
        if !albums.isEmpty {
            shelf("Albums", seeAll: .allAlbums) {
                ForEach(albums) { album in
                    NavigationLink(value: Route.album(album)) {
                        Tile(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath, size: Sizes.albumTile)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var allTracks: some View {
        if let count = library.trackCount {
            NavigationLink(value: Route.allTracks) {
                HStack {
                    Text("All tracks").sonidoText(.body, .semibold)
                    Spacer()
                    Text("\(count)")
                        .font(.sonido(.body).monospacedDigit())
                        .foregroundStyle(SonidoColor.textTertiary)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(SonidoColor.textTertiary)
                }
                .padding(.horizontal, Spacing.lg)
                .frame(minHeight: Sizes.capsuleLarge)
                .background(Capsule().fill(SonidoColor.fillSubtle))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, Spacing.xl)
            .accessibilityLabel("All tracks, \(count)")
        }
    }

    private func shelf<Content: View>(_ title: String, seeAll: Route, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text(title)
                    .sonidoText(.title, .semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink(value: seeAll) { Text("See all") }
                    .buttonStyle(.sonidoSecondary(height: Sizes.chip))
                    .accessibilityLabel("See all \(title.lowercased())")
            }
            .padding(.horizontal, Spacing.xs)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Spacing.md) { content() }
            }
            .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
            .scrollIndicators(.hidden)
            .padding(.horizontal, -Spacing.md)
        }
        .padding(.top, Spacing.lg)
    }

    // MARK: States

    @ViewBuilder private var stateOverlay: some View {
        if let error = library.failure {
            MessageView(systemImage: "exclamationmark.triangle", title: "Couldn't load your library", message: error.message) {
                Button("Try Again") { Task { await library.refresh() } }
                    .buttonStyle(.sonidoSecondary)
            }
        } else if library.recentTracks.items.isEmpty, library.playlists.items.isEmpty,
            library.recentTracks.state == .loading || library.isIdle
        {
            ProgressView().tint(SonidoColor.textPrimary)
        }
    }
}
