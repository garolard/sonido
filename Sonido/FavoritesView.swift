import SonidoDesign
import SonidoKit
import SwiftUI

struct FavoritesView: View {
    let serverName: String
    @Environment(AppModel.self) private var model
    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        List {
            if !favorites.tracks.isEmpty {
                playButtons
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
                ForEach(Array(favorites.tracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track) { engine.play(favorites.tracks, at: index) }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Favorites")
        .toolbar { accountMenu }
        .overlay { stateOverlay }
        .safeAreaInset(edge: .top) { errorBanner }
        .refreshable { await favorites.refresh() }
        .task { if favorites.state == .idle { await favorites.refresh() } }
        .onChange(of: scenePhase) { _, phase in
            // Pick up hearts made in other Plex apps while we were away.
            if phase == .active { Task { await favorites.refresh() } }
        }
        .alert(
            "Couldn't update favorite",
            isPresented: Binding(get: { favorites.toggleError != nil }, set: { if !$0 { favorites.toggleError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(favorites.toggleError?.message ?? "")
        }
    }

    private var playButtons: some View {
        HStack(spacing: 12) {
            Button {
                engine.play(favorites.tracks)
            } label: {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            Button {
                engine.play(favorites.tracks, shuffled: true)
            } label: {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .font(.headline)
    }

    @ViewBuilder private var stateOverlay: some View {
        if favorites.tracks.isEmpty {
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
    }

    @ViewBuilder private var errorBanner: some View {
        if case .failed(let error) = favorites.state, !favorites.tracks.isEmpty {
            Label(error.message, systemImage: "wifi.exclamationmark")
                .font(.footnote)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassEffect()
                .padding(.horizontal)
        }
    }

    private var accountMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Section(serverName) {
                    Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        model.signOut()
                    }
                }
            } label: {
                Image(systemName: "person.crop.circle")
            }
        }
    }
}

struct TrackRow: View {
    let track: Track
    let play: () -> Void
    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine

    private var isCurrent: Bool { engine.currentTrack?.id == track.id }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: play) {
                HStack(spacing: 12) {
                    ArtworkView(path: track.artworkPath, size: .small, shape: .rounded(6))
                        .frame(width: 48, height: 48)
                        .overlay {
                            if isCurrent {
                                RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.35))
                                Image(systemName: "waveform")
                                    .foregroundStyle(.white)
                                    .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                            }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.body.weight(isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        Text(track.artist)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            HeartButton(track: track)
        }
        .padding(.vertical, 2)
    }
}

struct HeartButton: View {
    let track: Track
    @Environment(FavoritesStore.self) private var favorites

    var body: some View {
        let isFavorite = favorites.isFavorite(track)
        Button {
            Task { await favorites.toggleFavorite(track) }
        } label: {
            Image(systemName: isFavorite ? "heart.fill" : "heart")
                .foregroundStyle(isFavorite ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isFavorite)
        .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
    }
}
