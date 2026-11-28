import Foundation
import Observation

/// Where lyrics come from. `PlexClient` is the real one; tests stub it.
public protocol LyricsService: Sendable {
    func lyrics(for track: Track) async throws(PlexError) -> Lyrics?
}

extension PlexClient: LyricsService {}

/// The playing track's lyrics. Fetched when the track changes (so the lyrics button can appear
/// at once), cached per track. A track without lyrics is remembered too; a failure isn't, so it's
/// retried next time the track plays.
@Observable
@MainActor
public final class LyricsStore {
    public enum State: Equatable, Sendable {
        case idle
        case loading
        case loaded(Lyrics)
        /// The track has no lyrics.
        case none
        case failed(PlexError)
    }

    public private(set) var state: State = .idle
    public private(set) var trackID: Track.ID?

    @ObservationIgnored private let service: any LyricsService
    @ObservationIgnored private var cache: [Track.ID: Lyrics?] = [:]
    @ObservationIgnored private var track: Track?
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(service: any LyricsService) {
        self.service = service
    }

    public var lyrics: Lyrics? {
        if case .loaded(let lyrics) = state { return lyrics }
        return nil
    }

    /// Show the lyrics affordance (button, ambient lyrics).
    public var hasLyrics: Bool { lyrics != nil }

    public func follow(_ track: Track?) {
        guard track?.id != trackID else { return }
        trackID = track?.id
        self.track = track
        task?.cancel()
        guard let track else {
            state = .idle
            return
        }
        if let cached = cache[track.id] {
            state = cached.map(State.loaded) ?? .none
            return
        }
        state = .loading
        task = Task { [weak self, service] in
            do throws(PlexError) {
                let lyrics = try await service.lyrics(for: track)
                guard let self, !Task.isCancelled, self.trackID == track.id else { return }
                self.cache[track.id] = .some(lyrics)
                self.state = lyrics.map(State.loaded) ?? .none
            } catch {
                guard let self, !Task.isCancelled, self.trackID == track.id else { return }
                self.state = .failed(error)
            }
        }
    }

    /// Forgets every answer and fetches the playing track's again: where lyrics may come from
    /// changed (the LRCLIB switch).
    public func reload() {
        cache = [:]
        let current = track
        trackID = nil
        follow(current)
    }

    /// Waits for the pending fetch (tests).
    func settle() async {
        await task?.value
    }
}
