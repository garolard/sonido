import Observation
import SonidoKit

/// The current room. Follows an artwork path (the playing track, or the focused tile on
/// tvOS) and publishes its palette. Views animate the change (`Motion.tint`).
@Observable
@MainActor
public final class AmbientTint {
    public private(set) var palette: AmbientPalette
    public private(set) var path: String?
    /// Goes up by one each time the followed item (the playing track) changes, so the
    /// background can change its shapes per track, even within one album.
    public private(set) var variation = 0

    @ObservationIgnored private var item: String?

    @ObservationIgnored private let store: PaletteStore?
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(store: PaletteStore?, palette: AmbientPalette = .fallback) {
        self.store = store
        self.palette = palette
    }

    /// No artwork (or nothing playing) goes back to the fallback room. A new non-nil `item`
    /// (a track id) bumps `variation`; nil leaves it alone (tvOS focus browsing).
    public func follow(path: String?, item: String? = nil) {
        if let item, item != self.item {
            if self.item != nil { variation += 1 }
            self.item = item
        }
        guard path != self.path else { return }
        self.path = path
        task?.cancel()
        guard let store, let path else {
            palette = .fallback
            return
        }
        task = Task { [weak self] in
            let next = await store.palette(for: path)
            guard !Task.isCancelled, let self, self.path == path else { return }
            self.palette = next
        }
    }

    /// Waits for the pending palette (tests).
    func settle() async {
        await task?.value
    }
}
