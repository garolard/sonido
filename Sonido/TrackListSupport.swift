import SonidoDesign
import SonidoKit
import SwiftUI

/// Play (white) and Shuffle (12%) for a list of tracks, and a "…" menu to queue them all.
struct PlayShuffleButtons: View {
    let tracks: [Track]
    /// The list's name ("Favorites", an album…), for "Playing from" and the queue toast.
    var source: String? = nil
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Button {
                engine.play(tracks, from: source)
            } label: {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.sonidoPrimary)
            Button {
                engine.play(tracks, shuffled: true, from: source)
            } label: {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.sonidoSecondary)
            Menu {
                QueueMenuItems(tracks: tracks, name: source ?? tracks.count.trackCount)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.button)
            .buttonStyle(.sonidoIcon(size: Sizes.capsule))
            .accessibilityLabel("More")
        }
        .padding(.horizontal, Spacing.xs)
    }
}

/// Loading, error and empty states for an artist's or an album's tracks.
struct TrackListOverlay: View {
    let store: TrackListStore
    let emptyMessage: String

    var body: some View {
        if store.tracks.isEmpty {
            switch store.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                MessageView(systemImage: "exclamationmark.triangle", title: "Couldn't load tracks", message: error.message) {
                    Button("Try Again") { Task { await store.refresh() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                MessageView(systemImage: "music.note", title: "No tracks", message: emptyMessage) {}
            }
        }
    }
}
