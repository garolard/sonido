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
    @Environment(Connectivity.self) private var connectivity: Connectivity?
    @Environment(AppModel.self) private var model
    @State private var confirmsRemoval = false

    /// Downloads wait: no network at all, or only cellular with cellular downloads off.
    private var isWaitingForWiFi: Bool {
        guard let connectivity else { return false }
        return !connectivity.hasNetwork || (connectivity.isExpensive && !model.settings.downloadsOverCellular)
    }

    var body: some View {
        if let downloads {
            DownloadButton(
                state: downloads.state(of: collection.pin), progress: downloads.fraction(of: collection.pin),
                isWaiting: isWaitingForWiFi
            ) {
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

/// Offline, a track that isn't on the device can't play: its row fades and doesn't respond.
private struct UnavailableOffline: ViewModifier {
    let track: Track
    @Environment(Connectivity.self) private var connectivity: Connectivity?
    @Environment(DownloadStore.self) private var downloads: DownloadStore?

    func body(content: Content) -> some View {
        let unavailable = connectivity?.isOnline == false && downloads?.isDownloaded(track) != true
        content
            .disabled(unavailable)
            .opacity(unavailable ? SonidoColor.unavailable : 1)
            .accessibilityHint(unavailable ? "Not downloaded. Plays when online." : "")
    }
}

extension View {
    func unavailableOffline(_ track: Track) -> some View {
        modifier(UnavailableOffline(track: track))
    }
}

/// "Offline · 312 downloaded tracks", in place of the server name while the server is away.
struct OfflineLine {
    static func text(_ downloads: DownloadStore?) -> String {
        let count = downloads?.downloadedCount ?? 0
        return "Offline · \(count == 1 ? "1 downloaded track" : "\(count) downloaded tracks")"
    }
}
