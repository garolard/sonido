import Foundation
import Observation

/// A loadable list of tracks: an artist's or an album's. Existing rows stay on screen while
/// refreshing, like Favorites.
@Observable
@MainActor
public final class TrackListStore {
    public private(set) var tracks: [Track] = []
    public private(set) var state: LoadState = .idle

    @ObservationIgnored private let load: @MainActor () async throws(PlexError) -> [Track]

    public init(load: @escaping @MainActor () async throws(PlexError) -> [Track]) {
        self.load = load
    }

    public func refresh() async {
        if tracks.isEmpty { state = .loading }
        do {
            tracks = try await load()
            state = .loaded
        } catch {
            state = .failed(error)
        }
    }
}
