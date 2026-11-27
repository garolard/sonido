import Foundation

/// Lyrics saved with a download first (they work offline, and skip the network), then `fallback`.
/// A saved LRCLIB copy is hidden while LRCLIB is switched off. A saved "no lyrics" isn't final:
/// the track may have been downloaded with LRCLIB off, or gained a `.lrc` since, so `fallback`
/// is asked, and if it can't be reached (offline) the answer stays "none".
public struct DownloadedLyricsService: LyricsService {
    private let downloads: DownloadStore
    private let fallback: any LyricsService
    private let lrclibEnabled: @Sendable () async -> Bool

    public init(
        downloads: DownloadStore, fallback: any LyricsService,
        lrclibEnabled: @escaping @Sendable () async -> Bool = { true }
    ) {
        self.downloads = downloads
        self.fallback = fallback
        self.lrclibEnabled = lrclibEnabled
    }

    public func lyrics(for track: Track) async throws(PlexError) -> Lyrics? {
        switch await downloads.savedLyrics(for: track) {
        case .some(.some(let saved)):
            if saved.source == .lrclib, !(await lrclibEnabled()) { return nil }
            return saved
        case .some(.none):
            do throws(PlexError) {
                return try await fallback.lyrics(for: track)
            } catch .cancelled {
                throw .cancelled
            } catch {
                return nil
            }
        case .none:
            return try await fallback.lyrics(for: track)
        }
    }
}
