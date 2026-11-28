import SonidoDesign
import SonidoKit
import SwiftUI

/// Pushes a screen on the current tab's navigation stack.
struct OpenRouteAction {
    let open: @MainActor (Route) -> Void
    @MainActor func callAsFunction(_ route: Route) { open(route) }
}

/// Shows Now Playing (full screen).
struct OpenNowPlayingAction {
    let open: @MainActor () -> Void
    @MainActor func callAsFunction() { open() }
}

extension EnvironmentValues {
    @Entry var openRoute = OpenRouteAction { _ in }
    @Entry var openNowPlaying = OpenNowPlayingAction {}
}

/// The screen for a `Route` on Apple TV, wherever it's pushed from (Library or Search).
struct TVRouteDestination: View {
    let route: Route
    @Environment(LibraryStore.self) private var library
    @Environment(\.openNowPlaying) private var openNowPlaying

    var body: some View {
        switch route {
        case .artist(let artist):
            TVArtistView(artist: artist, tracks: library.trackList(for: artist), openNowPlaying: { openNowPlaying() })
        case .album(let album):
            TVAlbumView(album: album, tracks: library.trackList(for: album), openNowPlaying: { openNowPlaying() })
        case .playlist(let playlist):
            TVPlaylistView(playlist: playlist, tracks: library.trackList(for: playlist), openNowPlaying: { openNowPlaying() })
        case .allPlaylists: TVPlaylistGridView()
        case .allArtists: TVArtistGridView(store: library.allArtists())
        case .allAlbums: TVAlbumGridView(store: library.allAlbums())
        case .allTracks: TVAllTracksView(store: library.allTracks())
        }
    }
}

extension View {
    /// Registers every `Route` screen on the enclosing `NavigationStack`.
    func tvRouteDestinations() -> some View {
        navigationDestination(for: Route.self) { TVRouteDestination(route: $0) }
    }
}

/// A titled, horizontally scrolling row of focus tiles (Library, Search).
struct TVShelf<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .sonidoText(.body, .semibold)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Spacing.screen)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .bottom, spacing: Spacing.tileGap) { content }
                    .padding(.top, Spacing.xl)  // room for the focus lift
                    .padding(.bottom, Spacing.md)
            }
            .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
        }
    }
}

/// The last tile of a shelf: opens the full list.
struct TVSeeAllTile: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { SeeAllLabel() }
            .buttonStyle(SeeAllStyle())
            .accessibilityLabel("See all")
    }

    private struct SeeAllStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1)
        }
    }

    private struct SeeAllLabel: View {
        @Environment(\.isFocused) private var isFocused
        @Environment(AmbientTint.self) private var tint: AmbientTint?

        var body: some View {
            VStack(spacing: Spacing.xs) {
                Image(systemName: "chevron.right").font(.sonido(.title, .semibold))
                Text("See all").sonidoText(.caption, .semibold)
            }
            .foregroundStyle(isFocused ? (tint?.palette ?? .fallback).groundColor : SonidoColor.textPrimary)
            .frame(width: Sizes.tile, height: Sizes.tile)
            .background {
                RoundedRectangle(cornerRadius: Radius.artTile, style: .continuous)
                    .fill(isFocused ? SonidoColor.textPrimary : SonidoColor.fillSubtle)
            }
            .scaleEffect(isFocused ? Sizes.tileFocused / Sizes.tile : 1, anchor: .bottom)
            .animation(Motion.focus, value: isFocused)
        }
    }
}
