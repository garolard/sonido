import SonidoDesign
import SonidoKit
import SwiftUI

/// Full-screen Now Playing. After a while without remote input it fades into an ambient
/// "background music" look (artwork and title only); any input brings the controls back.
struct TVNowPlayingView: View {
    @Environment(PlaybackEngine.self) private var engine
    @State private var isAmbient = false
    @State private var lastInput = Date()

    static let idleDelay: TimeInterval = 10

    var body: some View {
        ZStack {
            backdrop
            if let track = engine.currentTrack {
                HStack(spacing: 100) {
                    ArtworkView(path: track.artworkPath, size: .large, shape: .rounded(20))
                        .frame(width: isAmbient ? 720 : 620, height: isAmbient ? 720 : 620)
                        .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
                    VStack(alignment: .leading, spacing: 20) {
                        Text(track.title)
                            .font(.system(size: isAmbient ? 64 : 56, weight: .bold))
                            .lineLimit(2)
                        Text(track.artist)
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        if !track.album.isEmpty {
                            Text(track.album)
                                .font(.title3)
                                .foregroundStyle(.tertiary)
                        }
                        TVProgress()
                            .padding(.top, 30)
                        if !isAmbient {
                            TVControls(onInput: registerInput)
                                .padding(.top, 20)
                                .transition(.opacity)
                        }
                    }
                    .frame(maxWidth: 900, alignment: .leading)
                }
                .padding(100)
            } else {
                Text("Nothing playing").font(.title)
            }

            if isAmbient {
                // Invisible, focusable layer: the first click or swipe only wakes the controls.
                Button(action: registerInput) { Color.clear }
                    .buttonStyle(AmbientButtonStyle())
                    .ignoresSafeArea()
            }
        }
        .animation(.easeInOut(duration: 0.8), value: isAmbient)
        .onPlayPauseCommand {
            engine.togglePlayPause()
            if !isAmbient { registerInput() }
        }
        .onMoveCommand { direction in
            // In ambient mode left/right skip without waking; up/down wake the controls.
            guard isAmbient else { return registerInput() }
            switch direction {
            case .left: engine.previous()
            case .right: engine.next()
            default: registerInput()
            }
        }
        .task(id: lastInput) {
            try? await Task.sleep(for: .seconds(Self.idleDelay))
            if !Task.isCancelled, engine.isPlaying { isAmbient = true }
        }
        .onChange(of: engine.isPlaying) { _, playing in
            if !playing { registerInput() }  // paused: keep controls visible
        }
    }

    private func registerInput() {
        isAmbient = false
        lastInput = Date()
    }

    private var backdrop: some View {
        ArtworkView(path: engine.currentTrack?.artworkPath, size: .small, shape: .rounded(0))
            .scaleEffect(1.6)
            .blur(radius: 90)
            .saturation(1.5)
            .overlay(Color.black.opacity(isAmbient ? 0.55 : 0.4))
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 1), value: engine.currentTrack?.id)
    }
}

private struct AmbientButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect)
    }
}

private struct TVProgress: View {
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        let duration = max(engine.duration, 1)
        VStack(spacing: 10) {
            ProgressView(value: min(engine.elapsed, duration), total: duration)
                .tint(.white)
            HStack {
                Text(engine.elapsed.playbackTime)
                Spacer()
                Text("-" + (duration - engine.elapsed).playbackTime)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

private struct TVControls: View {
    let onInput: () -> Void
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @FocusState private var focused: Control?

    enum Control: Hashable { case previous, playPause, next, shuffle, repeatMode, heart }

    var body: some View {
        HStack(spacing: 28) {
            control(.previous, "backward.fill", label: "Previous") { engine.previous() }
            control(.playPause, engine.isPlaying ? "pause.fill" : "play.fill", label: engine.isPlaying ? "Pause" : "Play") {
                engine.togglePlayPause()
            }
            control(.next, "forward.fill", label: "Next") { engine.next() }
            Spacer().frame(width: 40)
            control(.shuffle, "shuffle", label: "Shuffle", active: engine.isShuffled) { engine.toggleShuffle() }
            control(
                .repeatMode, engine.repeatMode == .one ? "repeat.1" : "repeat", label: "Repeat",
                active: engine.repeatMode != .off
            ) { engine.cycleRepeat() }
            if let track = engine.currentTrack {
                let isFavorite = favorites.isFavorite(track)
                control(.heart, isFavorite ? "heart.fill" : "heart", label: "Favorite", active: isFavorite) {
                    Task { await favorites.toggleFavorite(track) }
                }
            }
        }
        .defaultFocus($focused, .playPause)
        .onChange(of: focused) { onInput() }
    }

    private func control(
        _ id: Control, _ symbol: String, label: String, active: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            onInput()
        } label: {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 60, height: 60)
        }
        .buttonBorderShape(.circle)
        .focused($focused, equals: id)
        .accessibilityLabel(label)
    }
}
