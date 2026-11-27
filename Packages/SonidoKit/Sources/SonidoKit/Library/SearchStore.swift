import Foundation
import Observation

/// The Search screen's data. The view writes `query` on every keystroke; the store waits for a
/// short pause, searches, and only ever shows the answer to the latest query.
@Observable
@MainActor
public final class SearchStore {
    /// What's in the search field. Setting it schedules a search.
    public var query = "" {
        didSet { if query != oldValue { schedule() } }
    }
    /// The latest results. Kept on screen while a newer query loads or fails.
    public private(set) var results: SearchResults = .empty
    /// The query `results` answer ("No results for …").
    public private(set) var resultsQuery = ""
    public private(set) var state: LoadState = .idle
    public let recents: RecentSearches

    @ObservationIgnored private let library: any LibraryService
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var section: MusicSection?

    /// Results per kind (tracks, artists, albums).
    static let limit = 20

    public init(
        library: any LibraryService,
        recents: RecentSearches,
        debounce: Duration = .milliseconds(250),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.library = library
        self.recents = recents
        self.debounce = debounce
        self.sleep = sleep
    }

    /// `query` without surrounding spaces; empty means "show recents".
    public var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Nothing matched the latest finished search.
    public var hasNoResults: Bool { state == .loaded && results.isEmpty && !trimmedQuery.isEmpty }

    /// The user acted on a result (played a track, opened an artist or album): that is the
    /// signal of a good search, so the query becomes a recent search. Never on keystrokes.
    public func didSelectResult() {
        recents.add(trimmedQuery)
    }

    /// Runs the current query again right away (after a failure).
    public func retry() {
        schedule(immediately: true)
    }

    /// Tracks of an artist from the results, for the artist screen.
    public func trackList(for artist: Artist) -> TrackListStore {
        TrackListStore { [library] () async throws(PlexError) -> [Track] in
            try await library.tracks(ofArtist: artist, in: self.resolveSection())
        }
    }

    /// Tracks of an album from the results, for the album screen.
    public func trackList(for album: Album) -> TrackListStore {
        TrackListStore { [library] () async throws(PlexError) -> [Track] in
            try await library.tracks(ofAlbum: album)
        }
    }

    private func schedule(immediately: Bool = false) {
        task?.cancel()
        let query = trimmedQuery
        guard !query.isEmpty else {
            results = .empty
            resultsQuery = ""
            state = .idle
            return
        }
        if results.isEmpty { state = .loading }
        task = Task { [weak self, debounce, sleep] in
            do {
                if !immediately { try await sleep(debounce) }
                try Task.checkCancellation()
            } catch {
                return
            }
            await self?.run(query)
        }
    }

    private func run(_ query: String) async {
        do {
            let found = try await library.search(query, in: resolveSection(), limit: Self.limit)
            guard isCurrent(query) else { return }
            results = found
            resultsQuery = query
            state = .loaded
        } catch {
            guard isCurrent(query) else { return }
            state = .failed(error)
        }
    }

    /// A response may only land if nobody typed since it was asked for.
    private func isCurrent(_ query: String) -> Bool {
        !Task.isCancelled && trimmedQuery == query
    }

    private func resolveSection() async throws(PlexError) -> MusicSection {
        if let section { return section }
        guard let primary = MusicSection.primary(in: try await library.musicSections()) else {
            throw .noMusicLibrary
        }
        section = primary
        return primary
    }

    /// Waits for the pending search (tests).
    func settle() async {
        await task?.value
    }
}
