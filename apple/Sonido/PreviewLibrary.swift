#if DEBUG
import Foundation
import SonidoDesign
import SonidoKit
import SwiftUI

/// Made-up library for SwiftUI previews (no server, no artwork).
struct PreviewLibrary: LibraryService {
    static let names = [
        "Ana Torroja", "Aaliyah", "ABC", "Blue Öyster Cult", "Bossa Rio", "Copper Lane", "Duna & The Coast", "Ilse Arden",
        "June Okafor", "Kito Mars", "Low Tenants", "Marlo Vey", "Velvet Index", "2Step",
    ]

    static func track(_ index: Int) -> Track {
        Track(
            id: "t\(index)", title: ["Night Bus", "Copper Sky", "Slow Tides", "Paper Moons", "Salt & Static"][index % 5],
            artist: names[index % names.count], album: "Album \(index)", duration: 200 + Double(index * 7),
            artworkPath: nil, streamPath: nil, isFavorite: index % 3 == 0)
    }

    static let section = MusicSection(id: "1", title: "Music")

    func favorites(in section: MusicSection) async throws(PlexError) -> [Track] { (0..<5).map(Self.track) }
    func setFavorite(_ isFavorite: Bool, trackID: String) async throws(PlexError) {}
    func search(_ query: String, in section: MusicSection, limit: Int) async throws(PlexError) -> SearchResults { .empty }
    func tracks(ofArtist artist: Artist, in section: MusicSection) async throws(PlexError) -> [Track] { (0..<8).map(Self.track) }
    func tracks(ofAlbum album: Album) async throws(PlexError) -> [Track] { (0..<8).map(Self.track) }
    func tracks(ofPlaylist playlist: Playlist) async throws(PlexError) -> [Track] { (0..<8).map(Self.track) }

    func playlists() async throws(PlexError) -> [Playlist] {
        [
            Playlist(id: "p1", title: "Coffee Table Jazz", isSmart: false, trackCount: 29, duration: 8100, artworkPath: nil),
            Playlist(id: "p2", title: "Peaceful Guitar", isSmart: false, trackCount: 147, duration: 23008, artworkPath: nil),
            Playlist(id: "p3", title: "Fresh ❤️", isSmart: true, trackCount: 9, duration: 1873, artworkPath: nil),
        ]
    }

    func tracks(in section: MusicSection, sort: TrackSort, limit: Int?) async throws(PlexError) -> CatalogPage<Track> {
        CatalogPage(items: (0..<(limit ?? 30)).map(Self.track), total: 981)
    }

    func artists(in section: MusicSection, sort: ArtistSort, limit: Int?) async throws(PlexError) -> CatalogPage<Artist> {
        let artists = Self.names.enumerated().map { Artist(id: "a\($0)", title: $1, artworkPath: nil) }
        return CatalogPage(items: Array(artists.prefix(limit ?? artists.count)), total: artists.count)
    }

    func albums(in section: MusicSection, sort: AlbumSort, limit: Int?) async throws(PlexError) -> CatalogPage<Album> {
        let albums = Self.names.enumerated().map {
            Album(id: "al\($0)", title: "Songs for \($1)", artist: $1, year: 2000 + $0, artworkPath: nil)
        }
        return CatalogPage(items: Array(albums.prefix(limit ?? albums.count)), total: albums.count)
    }
}

/// Plays nothing; reports "playing" so previews look live.
final class SilentPlayer: AudioPlayer {
    weak var delegate: (any AudioPlayerDelegate)?
    func load(current: URL, next: URL?, transition: TrackTransition?, autoplay: Bool) {
        started = Date()
        if autoplay { delegate?.playerDidChange(isPlaying: true, isBuffering: false) }
    }
    func replaceNext(_ url: URL?, transition: TrackTransition?) {}
    func play() { delegate?.playerDidChange(isPlaying: true, isBuffering: false) }
    func pause() { delegate?.playerDidChange(isPlaying: false, isBuffering: false) }
    func seek(to seconds: TimeInterval) {}
    /// Time since the preview started playing, so lyrics previews move.
    var currentTime: TimeInterval { started.map { Date().timeIntervalSince($0) } ?? 0 }
    private var started: Date?
}

extension PlaybackEngine {
    /// An engine already playing a made-up playlist, with something added via Play Next.
    @MainActor static func preview() -> PlaybackEngine {
        let engine = PlaybackEngine(player: SilentPlayer()) { _ in URL(string: "https://example.invalid/track") }
        engine.play((0..<9).map(PreviewLibrary.track), at: 1, from: "Coffee Table Jazz")
        engine.playNext([PreviewLibrary.track(12)])
        return engine
    }
}

extension View {
    /// The stores a library screen reads, backed by `PreviewLibrary`.
    func previewLibraryEnvironment() -> some View {
        let library = PreviewLibrary()
        return
            self
            .environment(LibraryStore(library: library, section: PreviewLibrary.section, defaults: UserDefaults(suiteName: "SonidoPreview")!))
            .environment(FavoritesStore(library: library, section: PreviewLibrary.section))
            .environment(PlaybackEngine(player: AVQueueAudioPlayer()) { _ in nil })
    }
}

#Preview("Library") {
    TabView(selection: .constant(1)) {
        Tab("Favorites", systemImage: "heart.fill", value: 0) { Color.clear }
        Tab("Library", systemImage: "square.stack.fill", value: 1) { LibraryView() }
    }
    .previewLibraryEnvironment()
}

#Preview("Up Next sheet") {
    UpNextSheet()
        .background { AmbientBackground() }
        .environment(PlaybackEngine.preview())  // inner wins over the helper's idle engine
        .previewLibraryEnvironment()
}

#Preview("Now Playing") {
    NowPlayingView()
        .environment(PlaybackEngine.preview())  // inner wins over the helper's idle engine
        .previewLibraryEnvironment()
}

#Preview("All artists") {
    NavigationStack {
        ArtistListView(store: LibraryStore(library: PreviewLibrary(), section: PreviewLibrary.section, defaults: UserDefaults(suiteName: "SonidoPreviewArtists")!).allArtists())
    }
    .previewLibraryEnvironment()
}
#endif
