import AVKit
import SonidoDesign
import SonidoKit
import SwiftUI

struct NowPlayingView: View {
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(Connectivity.self) private var connectivity: Connectivity?
    @Environment(LyricsStore.self) private var lyrics: LyricsStore?
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.dismiss) private var dismiss
    @State private var toasts = ToastCenter()
    @State private var celebrating = false
    @State private var showsUpNext = false
    @State private var showsLyrics = false

    var body: some View {
        if let track = engine.currentTrack {
            let hasLyrics = lyrics?.trackID == track.id && lyrics?.hasLyrics == true
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: Spacing.md)
                artwork(track)
                Spacer(minLength: Spacing.lg)
                titleRow(track)
                Scrubber()
                    .padding(.top, Spacing.md)
                TransportCapsule()
                    .padding(.top, Spacing.md)
                if hasLyrics || !engine.upNext.isEmpty {
                    HStack(spacing: Spacing.xs) {
                        if hasLyrics {
                            Button {
                                showsLyrics = true
                            } label: {
                                Image(systemName: "quote.bubble")
                            }
                            .buttonStyle(.sonidoIcon(size: Sizes.capsuleLarge, fill: .prominent))
                            .accessibilityLabel("Lyrics")
                        }
                        UpNextCapsule { showsUpNext = true }
                        if engine.upNext.isEmpty { Spacer(minLength: 0) }
                    }
                    .padding(.top, Spacing.md)
                }
                Spacer(minLength: Spacing.md)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(SonidoColor.textPrimary)
            .background { AmbientBackground() }
            .toastHost(toasts)
            .environment(\.heartCelebration, HeartCelebration { celebrate() })
            .presentationDragIndicator(.hidden)
            .sheet(isPresented: $showsUpNext) { UpNextSheet() }
            .fullScreenCover(isPresented: $showsLyrics) {
                if let lyrics { LyricsView(store: lyrics) }
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.sonidoIcon())
                .accessibilityLabel("Close")
            Spacer()
            Text(engine.sourceTitle.map { "Playing from \($0)" } ?? "Now playing")
                .sonidoText(.caption, .semibold)
                .foregroundStyle(SonidoColor.textSecondary)
            Spacer()
            RoutePicker()
                .frame(width: Sizes.tapTarget, height: Sizes.tapTarget)
                .background(Circle().fill(SonidoColor.fillSubtle))
        }
        .padding(.top, Spacing.md)
    }

    private func artwork(_ track: Track) -> some View {
        let palette = tint?.palette ?? .fallback
        let progress = engine.duration > 0 ? engine.elapsed / engine.duration : 0
        return ZStack {
            ProgressRing(progress: progress, tint: celebrating ? SonidoColor.heart : SonidoColor.textPrimary)
                .sonidoShadow(.glowHeart, tint: celebrating ? SonidoColor.heart : .clear)
                .animation(.linear(duration: 0.5), value: progress)
            ArtworkView(path: track.artworkPath, size: .medium, shape: .round)
                .frame(width: Sizes.nowPlayingArt, height: Sizes.nowPlayingArt)
                .sonidoShadow(.art, tint: palette.shadowColor)
        }
        .frame(width: Sizes.nowPlayingRing, height: Sizes.nowPlayingRing)
        .scaleEffect(engine.isPlaying ? 1 : 0.92)
        .animation(.spring(duration: 0.45, bounce: 0.3), value: engine.isPlaying)
        .animation(.easeInOut(duration: 0.4), value: celebrating)
    }

    private func titleRow(_ track: Track) -> some View {
        HStack(alignment: .center, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(track.title)
                    .sonidoText(.display)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text(track.artist)
                    .sonidoText(.title)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            HeartButton(isFavorite: favorites.isFavorite(track), style: .filled, size: Sizes.transport) {
                toggleFavorite(track)
            }
        }
    }

    private func toggleFavorite(_ track: Track) {
        let becomesFavorite = !favorites.isFavorite(track)
        Task {
            await favorites.toggleFavorite(track)
            guard becomesFavorite, favorites.isFavorite(track) else { return }
            toasts.show(
                ToastMessage(
                    "Favorite #\(favorites.favoriteCount)",
                    detail: connectivity?.isOnline == false ? "will sync to Plex" : "synced to Plex",
                    systemImage: "heart.fill",
                    actionTitle: "Undo"
                ) {
                    Task { await favorites.toggleFavorite(track) }
                })
        }
    }

    private func celebrate() {
        celebrating = true
        Task {
            try? await Task.sleep(for: Motion.celebration)
            celebrating = false
        }
    }
}

/// Thin linear scrubber under the title. The ring is display only.
private struct Scrubber: View {
    @Environment(PlaybackEngine.self) private var engine
    @State private var dragValue: Double?

    var body: some View {
        let duration = max(engine.duration, 1)
        let position = dragValue ?? min(engine.elapsed, duration)
        let thumb: CGFloat = dragValue == nil ? 10 : 20
        VStack(spacing: Spacing.xxs) {
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(SonidoColor.fillSelected).frame(height: 4)
                    Capsule().fill(SonidoColor.textPrimary).frame(width: width * position / duration, height: 4)
                    Circle()
                        .fill(SonidoColor.textPrimary)
                        .frame(width: thumb, height: thumb)
                        .offset(x: width * position / duration - thumb / 2)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragValue = min(max(value.location.x / width, 0), 1) * duration
                        }
                        .onEnded { _ in
                            if let dragValue { engine.seek(to: dragValue) }
                            dragValue = nil
                        }
                )
            }
            .frame(height: Sizes.tapTarget)
            .animation(.spring(duration: 0.2), value: dragValue == nil)
            HStack {
                Text(position.playbackTime)
                Spacer()
                Text("-" + (duration - position).playbackTime)
            }
            .font(.sonido(.caption).monospacedDigit())
            .foregroundStyle(SonidoColor.textTertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue("\(position.playbackTime) of \(duration.playbackTime)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: engine.seek(to: min(position + 10, duration))
            case .decrement: engine.seek(to: max(position - 10, 0))
            @unknown default: break
            }
        }
    }
}

/// shuffle · previous · play/pause · next · repeat, in a glass capsule.
private struct TransportCapsule: View {
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack(spacing: 0) {
            Button { engine.toggleShuffle() } label: { Image(systemName: "shuffle") }
                .buttonStyle(.sonidoIcon(fill: engine.isShuffled ? .subtle : .none, isActive: engine.isShuffled))
                .accessibilityLabel(engine.isShuffled ? "Shuffle on" : "Shuffle off")
            Spacer(minLength: 0)
            Button { engine.previous() } label: { Image(systemName: "backward.fill") }
                .buttonStyle(.sonidoIcon(size: Sizes.transport, fill: .none))
                .accessibilityLabel("Previous")
            Spacer(minLength: 0)
            Button { engine.togglePlayPause() } label: {
                ZStack {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace))
                        .opacity(engine.isBuffering ? 0.25 : 1)
                    if engine.isBuffering { ProgressView() }
                }
            }
            .buttonStyle(.sonidoIcon(size: Sizes.play, fill: .prominent))
            .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")
            Spacer(minLength: 0)
            Button { engine.next() } label: { Image(systemName: "forward.fill") }
                .buttonStyle(.sonidoIcon(size: Sizes.transport, fill: .none))
                .accessibilityLabel("Next")
            Spacer(minLength: 0)
            Button { engine.cycleRepeat() } label: {
                Image(systemName: engine.repeatMode == .one ? "repeat.1" : "repeat")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.sonidoIcon(fill: engine.repeatMode == .off ? .none : .subtle, isActive: engine.repeatMode != .off))
            .accessibilityLabel(repeatLabel)
        }
        .padding(.horizontal, Spacing.sm)
        .padding(.vertical, Spacing.xs)
        .glassCapsule()
        .sensoryFeedback(.impact(weight: .light), trigger: engine.currentTrack?.id)
    }

    private var repeatLabel: String {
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
        view.tintColor = UIColor(SonidoColor.textSecondary)
        view.activeTintColor = UIColor(SonidoColor.textPrimary)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
