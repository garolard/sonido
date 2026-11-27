import SonidoDesign
import SonidoKit
import SwiftUI

/// Player in the tab bar accessory: round artwork inside a progress ring. Tap to open Now Playing.
struct MiniPlayer: View {
    let open: () -> Void
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        if let track = engine.currentTrack {
            HStack(spacing: Spacing.sm) {
                ZStack {
                    ProgressRing(progress: engine.duration > 0 ? engine.elapsed / engine.duration : 0, lineWidth: 2)
                    ArtworkView(path: track.artworkPath, size: .small, shape: .round)
                        .padding(Spacing.xxs)
                }
                .frame(width: Sizes.miniRing, height: Sizes.miniRing)
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title).sonidoText(.body, .semibold)
                    if placement != .inline {
                        Text(track.artist)
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    engine.togglePlayPause()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.sonidoIcon(fill: .none))
                .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")
                if placement != .inline {
                    Button {
                        engine.next()
                    } label: {
                        Image(systemName: "forward.fill")
                    }
                    .buttonStyle(.sonidoIcon(fill: .none))
                    .accessibilityLabel("Next")
                }
            }
            .foregroundStyle(SonidoColor.textPrimary)
            .padding(.horizontal, Spacing.sm)
            .contentShape(.rect)
            .onTapGesture(perform: open)
        }
    }
}
