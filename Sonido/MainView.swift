import SonidoDesign
import SonidoKit
import SwiftUI

struct MainView: View {
    let session: LibrarySession
    @Environment(PlaybackEngine.self) private var engine
    @State private var showsNowPlaying = false
    /// Confirms queue actions (Play Next, Add to Queue) from any tab.
    @State private var toasts = ToastCenter()
    @Namespace private var transition

    var body: some View {
        TabView {
            Tab("Favorites", systemImage: "heart.fill") {
                NavigationStack {
                    FavoritesView(serverName: session.server.name)
                }
            }
            Tab("Library", systemImage: "square.stack.fill") {
                LibraryView()
            }
            Tab("Search", systemImage: "magnifyingglass", role: .search) {
                SearchView()
            }
        }
        .environment(toasts)
        .toastHost(toasts)
        .tint(SonidoColor.heart)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: engine.currentTrack != nil) {
            MiniPlayer { showsNowPlaying = true }
                .matchedTransitionSource(id: "nowPlaying", in: transition)
        }
        .sheet(isPresented: $showsNowPlaying) {
            NowPlayingView()
                .navigationTransition(.zoom(sourceID: "nowPlaying", in: transition))
        }
        .onChange(of: engine.currentTrack, initial: true) { _, track in
            session.ambient.follow(path: track?.artworkPath, item: track?.id)
            session.lyrics.follow(track)
        }
    }
}
