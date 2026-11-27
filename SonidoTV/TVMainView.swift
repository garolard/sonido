import SonidoDesign
import SonidoKit
import SwiftUI

struct TVMainView: View {
    let session: LibrarySession
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsNowPlaying = false
    /// Confirms queue actions (Play Next, Add to Queue) from any tab.
    @State private var toasts = ToastCenter()

    var body: some View {
        TabView {
            Tab("Favorites", systemImage: "heart.fill") {
                NavigationStack {
                    TVFavoritesView(serverName: session.server.name, palettes: session.palettes) { showsNowPlaying = true }
                }
            }
            Tab("Library", systemImage: "square.stack.fill") {
                TVLibraryView(palettes: session.palettes)
            }
            Tab("Search", systemImage: "magnifyingglass", role: .search) {
                TVSearchView(palettes: session.palettes) { showsNowPlaying = true }
            }
        }
        .environment(\.openNowPlaying, OpenNowPlayingAction { showsNowPlaying = true })
        .environment(toasts)
        .toastHost(toasts)
        .fullScreenCover(isPresented: $showsNowPlaying) {
            TVNowPlayingView()
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back to the app while music plays: go straight to Now Playing.
            if phase == .active, engine.isPlaying { showsNowPlaying = true }
        }
        .onChange(of: engine.currentTrack, initial: true) { _, track in
            session.ambient.follow(path: track?.artworkPath, item: track?.id)
            session.lyrics.follow(track)
        }
    }
}
