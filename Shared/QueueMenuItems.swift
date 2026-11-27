import SonidoDesign
import SonidoKit
import SwiftUI

/// Play Next and Add to Queue for one or more tracks, confirmed by a toast.
struct QueueMenuItems: View {
    let tracks: [Track]
    /// What the toast names: a track title, or the list's name.
    let name: String
    @Environment(PlaybackEngine.self) private var engine
    @Environment(ToastCenter.self) private var toasts: ToastCenter?

    var body: some View {
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
            engine.playNext(tracks)
            toasts?.show(ToastMessage("Playing next", detail: name, systemImage: "text.line.first.and.arrowtriangle.forward"))
        }
        Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
            engine.addToQueue(tracks)
            toasts?.show(ToastMessage("Added to queue", detail: name, systemImage: "text.line.last.and.arrowtriangle.forward"))
        }
    }
}
