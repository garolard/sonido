import SonidoDesign
import SonidoKit
import SwiftUI

/// What a screen can keep offline: Favorites, a playlist or an album, with its current tracks.
struct DownloadableCollection {
    let pin: DownloadPin
    let title: String
    let artworkPath: String?
    let tracks: [Track]
}

/// The download button of a collection screen: pins on tap, asks before removing. Hidden where
/// there are no downloads (no store in the environment).
struct DownloadPinButton: View {
    let collection: DownloadableCollection
    @Environment(DownloadStore.self) private var downloads: DownloadStore?
    @State private var confirmsRemoval = false

    var body: some View {
        if let downloads {
            DownloadButton(state: downloads.state(of: collection.pin), progress: downloads.fraction(of: collection.pin)) {
                if downloads.state(of: collection.pin) == .notPinned {
                    Task {
                        await downloads.pin(
                            collection.pin, title: collection.title, artworkPath: collection.artworkPath,
                            tracks: collection.tracks)
                    }
                } else {
                    confirmsRemoval = true
                }
            }
            .confirmationDialog("Remove Download?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
                Button("Remove Download", role: .destructive) {
                    Task { await downloads.unpin(collection.pin) }
                }
            } message: {
                Text(removalMessage(downloads))
            }
        }
    }

    private func removalMessage(_ downloads: DownloadStore) -> String {
        let (count, bytes) = downloads.downloadedSize(of: collection.pin)
        guard count > 0 else { return "\(collection.title) won't be kept on this iPhone any more." }
        return "\(collection.title) won't be kept on this iPhone any more (\(count.trackCount), "
            + "\(bytes.formatted(.byteCount(style: .file)))). Tracks another download keeps stay."
    }
}

/// A small mark on rows whose track is on the device.
struct DownloadedMark: View {
    let track: Track
    @Environment(DownloadStore.self) private var downloads: DownloadStore?

    var body: some View {
        if downloads?.isDownloaded(track) == true {
            Image(systemName: "arrow.down.circle.fill")
                .font(.sonido(.caption))
                .foregroundStyle(SonidoColor.textTertiary)
                .accessibilityLabel("Downloaded")
        }
    }
}
