import SonidoDesign
import SonidoKit
import SwiftUI

struct MainView: View {
    let session: LibrarySession
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.scenePhase) private var scenePhase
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
        .alert(
            "Couldn't save downloads",
            isPresented: Binding(
                get: { session.downloads?.persistenceError != nil },
                set: { if !$0 { session.downloads?.persistenceError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check the available storage on your device and try again.")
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
        .onChange(of: session.favorites.tracks) { _, fresh in
            // Pinned Favorites follow hearts: refreshed on pull, on opening and on foregrounding.
            Task { await session.downloads?.refresh(.favorites, title: "Favorites", artworkPath: nil, tracks: fresh) }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await session.becameActive()
                await session.downloads?.resume()
            }
        }
        .onChange(of: engine.currentTrack, initial: true) { _, track in
            session.ambient.follow(path: track?.artworkPath, item: track?.id)
            session.lyrics.follow(track)
        }
    }
}
