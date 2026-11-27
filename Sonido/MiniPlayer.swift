import SonidoDesign
import SonidoKit
import SwiftUI

/// Apple Music-style player in the tab bar accessory. Tap to open Now Playing.
struct MiniPlayer: View {
    let open: () -> Void
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        if let track = engine.currentTrack {
            HStack(spacing: 10) {
                ArtworkView(path: track.artworkPath, size: .small, shape: .rounded(4))
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title).font(.subheadline.weight(.medium))
                    if placement != .inline {
                        Text(track.artist).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    engine.togglePlayPause()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")
                if placement != .inline {
                    Button {
                        engine.next()
                    } label: {
                        Image(systemName: "forward.fill").frame(width: 36, height: 36)
                    }
                    .accessibilityLabel("Next")
                }
            }
            .buttonStyle(.plain)
            .font(.title3)
            .padding(.horizontal, 12)
            .contentShape(.rect)
            .onTapGesture(perform: open)
        }
    }
}
