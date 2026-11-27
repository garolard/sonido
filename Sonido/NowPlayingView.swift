import AVKit
import SonidoDesign
import SonidoKit
import SwiftUI

struct NowPlayingView: View {
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        if let track = engine.currentTrack {
            VStack(spacing: 28) {
                Spacer(minLength: 8)
                ArtworkView(path: track.artworkPath, size: .medium, shape: .rounded(14))
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                    .scaleEffect(engine.isPlaying ? 1 : 0.84)
                    .animation(.spring(duration: 0.45, bounce: 0.3), value: engine.isPlaying)
                    .padding(.horizontal, 8)

                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title).font(.title2.bold())
                        Text(track.artist).font(.title3).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer()
                    HeartButton(track: track).font(.title2)
                }

                Scrubber()
                TransportControls()
                Spacer(minLength: 0)
                BottomControls()
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { ArtworkBackdrop(path: track.artworkPath) }
            .environment(\.colorScheme, .dark)
            .presentationDragIndicator(.visible)
        }
    }
}

/// Blurred, saturated artwork filling the screen behind Now Playing.
private struct ArtworkBackdrop: View {
    let path: String?

    var body: some View {
        ArtworkView(path: path, size: .small, shape: .rounded(0))
            .scaleEffect(2.2)
            .blur(radius: 50)
            .saturation(1.5)
            .overlay(Color.black.opacity(0.4))
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.6), value: path)
    }
}

private struct Scrubber: View {
    @Environment(PlaybackEngine.self) private var engine
    @State private var dragValue: Double?

    var body: some View {
        let duration = max(engine.duration, 1)
        let position = dragValue ?? engine.elapsed
        VStack(spacing: 6) {
            Slider(
                value: Binding(get: { position }, set: { dragValue = $0 }),
                in: 0...duration
            ) { editing in
                if !editing, let dragValue {
                    engine.seek(to: dragValue)
                    self.dragValue = nil
                }
            }
            .tint(.white)
            HStack {
                Text(position.playbackTime)
                Spacer()
                Text("-" + (duration - position).playbackTime)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

private struct TransportControls: View {
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack {
            Spacer()
            Button { engine.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: 34))
            }
            .accessibilityLabel("Previous")
            Spacer()
            Button { engine.togglePlayPause() } label: {
                ZStack {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 54))
                        .contentTransition(.symbolEffect(.replace))
                        .opacity(engine.isBuffering ? 0.25 : 1)
                    if engine.isBuffering { ProgressView().controlSize(.large) }
                }
                .frame(width: 80, height: 80)
            }
            .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")
            Spacer()
            Button { engine.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 34))
            }
            .accessibilityLabel("Next")
            Spacer()
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: engine.currentTrack?.id)
    }
}

private struct BottomControls: View {
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack {
            Button { engine.toggleShuffle() } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(engine.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .accessibilityLabel(engine.isShuffled ? "Shuffle on" : "Shuffle off")
            Spacer()
            RoutePicker().frame(width: 44, height: 44)
            Spacer()
            Button { engine.cycleRepeat() } label: {
                Image(systemName: engine.repeatMode == .one ? "repeat.1" : "repeat")
                    .foregroundStyle(engine.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(repeatLabel)
        }
        .buttonStyle(.plain)
        .font(.title3)
        .frame(height: 44)
    }
}

extension BottomControls {
    fileprivate var repeatLabel: String {
        switch engine.repeatMode {
        case .off: "Repeat off"
        case .all: "Repeat all"
        case .one: "Repeat one"
        }
    }
}

/// AirPlay / Bluetooth output picker.
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .secondaryLabel
        view.activeTintColor = .tintColor
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
