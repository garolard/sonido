import SonidoDesign
import SonidoKit
import SwiftUI

/// The Library tab on Apple TV: rows of recently added tracks, playlists, most played artists and
/// recent albums, each ending in "See all", then all tracks. The room follows the focused tile.
struct TVLibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.openNowPlaying) private var openNowPlaying
    @State private var path: [Route] = []
    @State private var focusTint: AmbientTint
    @State private var followsFocus = false
    @FocusState private var focus: Focus?

    enum Focus: Hashable {
        case track(Track.ID)
        case playlist(Playlist.ID)
        case artist(Artist.ID)
        case album(Album.ID)
    }

    init(palettes: PaletteStore) {
        _focusTint = State(initialValue: AmbientTint(store: palettes))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    recentShelf
                    playlistShelf
                    artistShelf
                    albumShelf
                    if let count = library.trackCount {
                        Button("All tracks · \(count)") { path.append(.allTracks) }
                            .buttonStyle(.sonidoSecondary(height: Sizes.capsuleLarge))
                            .padding(.horizontal, Spacing.screen)
                    }
                }
                .padding(.vertical, Spacing.xl)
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
            .task { if library.isIdle { await library.refresh() } }
            .tvRouteDestinations()
        }
        .environment(\.openRoute, OpenRouteAction { path.append($0) })
    }

    @ViewBuilder private var background: some View {
        if followsFocus {
            AmbientBackground(palette: focusTint.palette, animation: Motion.focusTint)
        } else {
            AmbientBackground()
        }
    }

    // MARK: Shelves

    @ViewBuilder private var recentShelf: some View {
        let tracks = library.recentTracks.items
        if !tracks.isEmpty {
            TVShelf(title: "Recently added") {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    TVFocusTile(
                        title: track.title, subtitle: track.artist, artworkPath: track.artworkPath,
                        isCurrent: engine.currentTrack?.id == track.id
                    ) {
                        engine.play(tracks, at: index, from: "Recently added")
                        openNowPlaying()
                    }
                    .focused($focus, equals: .track(track.id))
                    .tvTrackMenu(track)
                }
                TVSeeAllTile { path.append(.allTracks) }
            }
        }
    }

    @ViewBuilder private var playlistShelf: some View {
        let playlists = library.playlists.items
        if !playlists.isEmpty {
            TVShelf(title: "Playlists") {
                ForEach(playlists) { playlist in
                    TVFocusTile(title: playlist.title, subtitle: playlist.tvSubtitle, artworkPath: playlist.artworkPath) {
                        path.append(.playlist(playlist))
                    }
                    .focused($focus, equals: .playlist(playlist.id))
                }
                TVSeeAllTile { path.append(.allPlaylists) }
            }
        }
    }

    @ViewBuilder private var artistShelf: some View {
        let artists = library.topArtists.items
        if !artists.isEmpty {
            TVShelf(title: "Artists") {
                ForEach(artists) { artist in
                    TVFocusTile(title: artist.title, artworkPath: artist.artworkPath) { path.append(.artist(artist)) }
                        .focused($focus, equals: .artist(artist.id))
                }
                TVSeeAllTile { path.append(.allArtists) }
            }
        }
    }

    @ViewBuilder private var albumShelf: some View {
        let albums = library.recentAlbums.items
        if !albums.isEmpty {
            TVShelf(title: "Albums") {
                ForEach(albums) { album in
                    TVFocusTile(title: album.title, subtitle: album.byline, artworkPath: album.artworkPath) {
                        path.append(.album(album))
                    }
                    .focused($focus, equals: .album(album.id))
                }
                TVSeeAllTile { path.append(.allAlbums) }
            }
        }
    }

    private func artworkPath(for focus: Focus) -> String? {
        switch focus {
        case .track(let id): library.recentTracks.items.first { $0.id == id }?.artworkPath
        case .playlist(let id): library.playlists.items.first { $0.id == id }?.artworkPath
        case .artist(let id): library.topArtists.items.first { $0.id == id }?.artworkPath
        case .album(let id): library.recentAlbums.items.first { $0.id == id }?.artworkPath
        }
    }

    // MARK: States

    @ViewBuilder private var stateOverlay: some View {
        if let error = library.failure {
            VStack(spacing: Spacing.md) {
                Text("Couldn't load your library").sonidoText(.title, .semibold)
                Text(error.message)
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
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

extension Playlist {
    /// "Smart · 9 tracks" or "29 tracks".
    var tvSubtitle: String {
        isSmart ? "Smart · \(trackCount.trackCount)" : trackCount.trackCount
    }
}
