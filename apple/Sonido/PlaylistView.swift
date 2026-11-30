import SonidoDesign
import SonidoKit
import SwiftUI

/// A playlist's tracks in playlist order. Tapping a track plays the playlist from there.
struct PlaylistView: View {
    let playlist: Playlist
    let tracks: TrackListStore
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        CollectionTrackListView(
            title: playlist.title, artworkPath: playlist.artworkPath, pin: .playlist(id: playlist.id), tracks: tracks,
            emptyMessage: "This playlist is empty.", badge: playlist.isSmart ? "Smart playlist" : nil,
            detail: { playlist.detailLine(trackCount: $0) }
        ) { index, track, loaded in
            TrackRow(track: track, accessory: .heart) {
                engine.play(loaded, at: index, from: playlist.title)
            }
        }
    }
}
