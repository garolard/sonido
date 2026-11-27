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
    @FocusState private var focusedButton: SidebarButton?

    enum SidebarButton: Hashable { case play }

    var body: some View {
        HStack(alignment: .top, spacing: 80) {
            sidebar
                .frame(width: 520)
            content
        }
        .padding(.horizontal, 80)
        .background { backdrop }
        .defaultFocus($focusedButton, .play)
        .onChange(of: favorites.tracks.isEmpty) { _, isEmpty in
            // Play is disabled while loading, so focus first lands elsewhere; move it once
            // there's something to play.
            if !isEmpty { focusedButton = .play }
        }
        .task { if favorites.state == .idle { await favorites.refresh() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await favorites.refresh() } }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text("Favorites")
                .font(.system(size: 76, weight: .bold))
            if !favorites.tracks.isEmpty {
                Text("\(favorites.tracks.count) songs")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 20) {
                Button {
                    engine.play(favorites.tracks)
                    openNowPlaying()
                } label: {
                    Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity, alignment: .leading)
                }
                .focused($focusedButton, equals: .play)
                Button {
                    engine.play(favorites.tracks, shuffled: true)
                    openNowPlaying()
                } label: {
                    Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity, alignment: .leading)
                }
                if let current = engine.currentTrack {
                    Button(action: openNowPlaying) {
                        HStack(spacing: 16) {
                            ArtworkView(path: current.artworkPath, size: .small, shape: .rounded(6))
                                .frame(width: 56, height: 56)
                            VStack(alignment: .leading) {
                                Text("Now Playing").font(.caption).foregroundStyle(.secondary)
                                Text(current.title).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .disabled(favorites.tracks.isEmpty)
            Spacer()
            Menu {
                Button("Sign Out", role: .destructive) { model.signOut() }
            } label: {
                Label(serverName, systemImage: "server.rack")
                    .font(.callout)
            }
        }
        .padding(.top, 60)
    }

    @ViewBuilder private var content: some View {
        if favorites.tracks.isEmpty {
            Group {
                switch favorites.state {
                case .idle, .loading:
                    ProgressView()
                case .failed(let error):
                    ContentUnavailableView {
                        Label("Couldn't load favorites", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error.message)
                    } actions: {
                        Button("Try Again") { Task { await favorites.refresh() } }
                    }
                case .loaded:
                    ContentUnavailableView(
                        "No favorites yet", systemImage: "heart",
                        description: Text("Heart songs in Sonido or any Plex app and they'll show up here."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(Array(favorites.tracks.enumerated()), id: \.element.id) { index, track in
                    TVTrackRow(track: track) {
                        engine.play(favorites.tracks, at: index)
                        openNowPlaying()
                    }
                }
            }
        }
    }

    /// The playing track's artwork, blurred, behind everything.
    private var backdrop: some View {
        ArtworkView(path: engine.currentTrack?.artworkPath, size: .small, shape: .rounded(0))
            .scaleEffect(1.6)
            .blur(radius: 80)
            .saturation(1.4)
            .opacity(engine.currentTrack == nil ? 0 : 0.5)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.8), value: engine.currentTrack?.id)
    }
}

private struct TVTrackRow: View {
    let track: Track
    let play: () -> Void
    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        let isCurrent = engine.currentTrack?.id == track.id
        let isFavorite = favorites.isFavorite(track)
        Button(action: play) {
            HStack(spacing: 24) {
                ArtworkView(path: track.artworkPath, size: .small, shape: .rounded(8))
                    .frame(width: 80, height: 80)
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .fontWeight(isCurrent ? .bold : .regular)
                    Text(track.artist)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer()
                if isCurrent {
                    Image(systemName: "waveform")
                        .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                }
                Text(track.duration.playbackTime)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .foregroundStyle(isFavorite ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
        }
        .contextMenu {
            Button(isFavorite ? "Remove from Favorites" : "Add to Favorites",
                   systemImage: isFavorite ? "heart.slash" : "heart") {
                Task { await favorites.toggleFavorite(track) }
            }
        }
    }
}
