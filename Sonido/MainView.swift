import SonidoKit
import SwiftUI

struct MainView: View {
    let session: LibrarySession
    @Environment(PlaybackEngine.self) private var engine
    @State private var showsNowPlaying = false
    @Namespace private var transition

    var body: some View {
        TabView {
            Tab("Favorites", systemImage: "heart.fill") {
                NavigationStack {
                    FavoritesView(serverName: session.server.name)
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: engine.currentTrack != nil) {
            MiniPlayer { showsNowPlaying = true }
                .matchedTransitionSource(id: "nowPlaying", in: transition)
        }
        .sheet(isPresented: $showsNowPlaying) {
            NowPlayingView()
                .navigationTransition(.zoom(sourceID: "nowPlaying", in: transition))
        }
    }
}
