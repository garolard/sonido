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
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if !favorites.tracks.isEmpty {
                    playButtons
                        .padding(.top, Spacing.md)
                        .padding(.bottom, Spacing.lg)
                    ForEach(Array(favorites.tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track) { engine.play(favorites.tracks, at: index) }
                    }
                }
            }
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { stateOverlay }
        .safeAreaInset(edge: .top) { errorBanner }
        .toolbarVisibility(.hidden, for: .navigationBar)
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

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                Text(countLine)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                Spacer()
                accountMenu
            }
            Text("Favorites")
                .sonidoText(.display)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, Spacing.xs)
        .padding(.top, Spacing.screenTop)
    }

    private var countLine: String {
        favorites.tracks.isEmpty ? serverName : "\(favorites.tracks.count) favorites · \(serverName)"
    }

    private var playButtons: some View {
        HStack(spacing: Spacing.xs) {
            Button {
                engine.play(favorites.tracks)
            } label: {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.sonidoPrimary)
            Button {
                engine.play(favorites.tracks, shuffled: true)
            } label: {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.sonidoSecondary)
        }
        .padding(.horizontal, Spacing.xs)
    }

    private var accountMenu: some View {
        Menu {
            Section(serverName) {
                Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                    model.signOut()
                }
            }
        } label: {
            Image(systemName: "person.crop.circle")
        }
        .menuStyle(.button)
        .buttonStyle(.sonidoIcon())
        .accessibilityLabel("Account")
    }

    @ViewBuilder private var stateOverlay: some View {
        if favorites.tracks.isEmpty {
            switch favorites.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                MessageView(systemImage: "exclamationmark.triangle", title: "Couldn't load favorites", message: error.message) {
                    Button("Try Again") { Task { await favorites.refresh() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                MessageView(
                    systemImage: "heart", title: "No favorites yet",
                    message: "Tap the heart on Now Playing, or in any Plex app, and the track shows up here.",
                    iconColor: SonidoColor.heart
                ) {}
            }
        }
    }

    @ViewBuilder private var errorBanner: some View {
        if case .failed(let error) = favorites.state, !favorites.tracks.isEmpty {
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

/// Centred icon, title, message and optional actions for empty and error states.
private struct MessageView<Actions: View>: View {
    let systemImage: String
    let title: String
    let message: String
    var iconColor: Color = SonidoColor.textSecondary
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: systemImage)
                .font(.sonido(.display))
                .foregroundStyle(iconColor)
            VStack(spacing: Spacing.xs) {
                Text(title).sonidoText(.title, .semibold)
                Text(message)
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            actions
        }
        .padding(Spacing.xl)
    }
}

struct TrackRow: View {
    let track: Track
    let play: () -> Void
    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine

    private var isCurrent: Bool { engine.currentTrack?.id == track.id }

    var body: some View {
        Button(action: play) {
            HStack(spacing: Spacing.md) {
                ArtworkView(path: track.artworkPath, size: .small, shape: isCurrent ? .round : .rounded(Radius.artRow))
                    .frame(width: Sizes.rowArt, height: Sizes.rowArt)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(track.title).sonidoText(.body, .semibold)
                    Text(track.artist)
                        .sonidoText(.caption)
                        .foregroundStyle(SonidoColor.textTertiary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if isCurrent {
                    Image(systemName: "waveform")
                        .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                        .accessibilityLabel("Now playing")
                }
                Text(track.duration.playbackTime)
                    .font(.sonido(.caption).monospacedDigit())
                    .foregroundStyle(SonidoColor.textTertiary)
            }
            .padding(.horizontal, Spacing.xs)
            .frame(minHeight: Sizes.row)
            .background {
                if isCurrent {
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(SonidoColor.fillSelected)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(.spring(duration: 0.4), value: isCurrent)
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
