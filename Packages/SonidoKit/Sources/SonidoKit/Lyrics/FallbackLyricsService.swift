import Foundation

/// Plex first (a sidecar `.lrc`, then Plex Pass), LRCLIB only when Plex has no lyrics. A Plex
/// failure stays a failure: the server may just be asleep, and Plex is the source we trust most.
/// Plex is asked on every play, so a `.lrc` added later wins over a cached LRCLIB copy.
/// With LRCLIB switched off in Settings, nothing is sent to lrclib.net and cached answers aren't
/// used either: Plex is the only source.
public struct FallbackLyricsService: LyricsService {
    private let plex: any LyricsService
    private let lrclib: LRCLIBClient
    private let cache: LRCLIBCache
    /// The server's machine identifier: track ids are only unique per server.
    private let server: String
    private let lrclibEnabled: @Sendable () async -> Bool

    public init(
        plex: any LyricsService, lrclib: LRCLIBClient, cache: LRCLIBCache, server: String,
        lrclibEnabled: @escaping @Sendable () async -> Bool = { true }
    ) {
        self.lrclibEnabled = lrclibEnabled
        self.plex = plex
        self.lrclib = lrclib
        self.cache = cache
        self.server = server
    }

    public func lyrics(for track: Track) async throws(PlexError) -> Lyrics? {
        if let lyrics = try await plex.lyrics(for: track) { return lyrics }
        guard await lrclibEnabled() else { return nil }
        // LRCLIB needs a title, an artist and a duration in 1...3600 s to match anything.
        guard !track.title.isEmpty, !track.artist.isEmpty, (1...3600).contains(track.duration) else { return nil }

        let answer: LRCLIBAnswer
        if let cached = await cache.answer(server: server, trackID: track.id) {
            answer = cached
        } else {
            do throws(LRCLIBError) {
                answer = try await lrclib.lookup(
                    title: track.title, artist: track.artist, album: track.album, duration: track.duration)
            } catch .cancelled {
                throw .cancelled
            } catch {
                // Offline, busy or broken: not cached, so the next play asks again.
                throw .unreachable
            }
            await cache.store(answer, server: server, trackID: track.id)
        }
        guard case .lyrics(let text) = answer else { return nil }
        var lyrics = LRCParser.parse(text)
        lyrics.source = .lrclib
        return lyrics.lines.isEmpty ? nil : lyrics
    }
}
