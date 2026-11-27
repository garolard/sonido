import Foundation

/// Lyrics saved with a download first (they work offline, and skip the network), then `fallback`.
public struct DownloadedLyricsService: LyricsService {
    private let downloads: DownloadStore
    private let fallback: any LyricsService

    public init(downloads: DownloadStore, fallback: any LyricsService) {
        self.downloads = downloads
        self.fallback = fallback
    }

    public func lyrics(for track: Track) async throws(PlexError) -> Lyrics? {
        if let saved = await downloads.savedLyrics(for: track) { return saved }
        return try await fallback.lyrics(for: track)
    }
}
