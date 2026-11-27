import Foundation
import Observation

/// The Favorites screen's data: the hearted tracks and heart toggling from anywhere in the app.
@Observable
@MainActor
public final class FavoritesStore {
    /// Favorites as last loaded, most recently hearted first. Unhearting doesn't remove a row
    /// until the next refresh, so the list never jumps under the user's finger.
    public private(set) var tracks: [Track] = []
    public private(set) var state: LoadState = .idle
    /// Set when a heart toggle failed and was rolled back; the UI can show it briefly.
    public var toggleError: PlexError?

    /// Every hearted track id. The single source of truth for hearts anywhere in the app,
    /// since the queue and Now Playing hold older copies of `Track`. Complete because the
    /// favorites request returns every hearted track in the library.
    private var favoriteIDs: Set<String> = []
    @ObservationIgnored private var section: MusicSection?
    @ObservationIgnored private let library: any LibraryService

    public init(library: any LibraryService) {
        self.library = library
    }

    public var isEmpty: Bool { state == .loaded && tracks.isEmpty }

    /// Loads (or reloads) favorites. Existing rows stay on screen while refreshing.
    public func refresh() async {
        if tracks.isEmpty { state = .loading }
        do {
            let section = try await resolveSection()
            let fresh = try await library.favorites(in: section)
            tracks = fresh
            favoriteIDs = Set(fresh.map(\.id))
            state = .loaded
        } catch {
            state = .failed(error)
        }
    }

    public func isFavorite(_ track: Track) -> Bool {
        favoriteIDs.contains(track.id)
    }

    /// How many tracks are hearted right now, including hearts made since the last refresh.
    public var favoriteCount: Int { favoriteIDs.count }

    /// Flips the heart immediately, then tells Plex; rolls back if Plex says no.
    public func toggleFavorite(_ track: Track) async {
        let newValue = !isFavorite(track)
        setLocal(newValue, track.id)
        do {
            try await library.setFavorite(newValue, trackID: track.id)
        } catch {
            setLocal(!newValue, track.id)
            toggleError = error
        }
    }

    private func setLocal(_ isFavorite: Bool, _ id: String) {
        if isFavorite { favoriteIDs.insert(id) } else { favoriteIDs.remove(id) }
    }

    private func resolveSection() async throws(PlexError) -> MusicSection {
        if let section { return section }
        guard let primary = MusicSection.primary(in: try await library.musicSections()) else {
            throw .noMusicLibrary
        }
        section = primary
        return primary
    }
}
