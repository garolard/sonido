import SonidoDesign
import SonidoKit
import SwiftUI

/// Play (white) and Shuffle (12%) for a list of tracks, and a "…" menu to queue them all.
struct PlayShuffleButtons: View {
    let tracks: [Track]
    /// The list's name ("Favorites", an album…), for "Playing from" and the queue toast.
    var source: String? = nil
    /// Set on screens that can be kept offline.
    var download: DownloadableCollection? = nil
    /// The "…" queue menu (Favorites leaves it out).
    var showsMore = true
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        // Four controls don't fit a 6.1" phone with roomy capsules: tighten them, then drop the
        // icons, rather than wrap "Shuffle" onto two lines.
        ViewThatFits(in: .horizontal) {
            row(padding: Spacing.lg, icons: true)
            row(padding: Spacing.sm, icons: true)
            row(padding: Spacing.sm, icons: false)
        }
        .padding(.horizontal, Spacing.xs)
    }

    private func row(padding: CGFloat, icons: Bool) -> some View {
        HStack(spacing: Spacing.xs) {
            Button {
                engine.play(tracks, from: source)
            } label: {
                label("Play", systemImage: "play.fill", icon: icons)
            }
            .buttonStyle(.sonidoPrimary(padding: padding))
            Button {
                engine.play(tracks, shuffled: true, from: source)
            } label: {
                label("Shuffle", systemImage: "shuffle", icon: icons)
            }
            .buttonStyle(.sonidoSecondary(padding: padding))
            if let download {
                DownloadPinButton(collection: download)
            }
            if showsMore {
                Menu {
                    QueueMenuItems(tracks: tracks, name: source ?? tracks.count.trackCount)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .buttonStyle(.sonidoIcon(size: Sizes.capsule))
                .accessibilityLabel("More")
            }
        }
    }

    @ViewBuilder private func label(_ title: String, systemImage: String, icon: Bool) -> some View {
        if icon {
            Label(title, systemImage: systemImage).frame(maxWidth: .infinity)
        } else {
            Text(title).frame(maxWidth: .infinity)
        }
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
