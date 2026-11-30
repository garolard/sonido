import SonidoDesign
import SonidoKit
import SwiftUI

/// Full-screen Now Playing. After `Motion.ambientIdle` without remote input it fades into
/// ambient mode, with the current track's lyrics when available.
struct TVNowPlayingView: View {
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(LyricsStore.self) private var lyricsStore: LyricsStore?
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @State private var isAmbient = false
    @State private var showsLyrics = false
    @State private var lastInput = Date()
    @State private var celebrating = false
    @State private var toasts = ToastCenter()
    @FocusState private var upNextFocus: QueueEntry.ID?

    var body: some View {
        let exitLyrics: (() -> Void)? = showsLyrics ? { closeLyrics() } : nil
        ZStack {
            AmbientBackground()
            if let track = engine.currentTrack {
                if displaysLyrics {
                    TVLyricsView(track: track, lyrics: currentLyrics, isInteractive: showsLyrics)
                        .id(track.id)
                        .onExitCommand(perform: exitLyrics)
                        .transition(.opacity)
                } else if isAmbient {
                    ambientLayout(track).transition(.opacity)
                } else {
                    fullScreen(track).transition(.opacity)
                }
            } else {
                Text("Nothing playing").sonidoText(.title)
            }

            if isAmbient {
                // Invisible, focusable layer: the first click or swipe only wakes the controls.
                Button(action: registerInput) { Color.clear }
                    .buttonStyle(TVTransparentButtonStyle())
                    .accessibilityLabel("Show playback controls")
                    .ignoresSafeArea()
            }
        }
        .foregroundStyle(SonidoColor.textPrimary)
        .toastHost(toasts)
        .animation(Motion.chromeFade, value: isAmbient)
        .animation(Motion.chromeFade, value: displaysLyrics)
        .onPlayPauseCommand {
            engine.togglePlayPause()
            if !isAmbient { registerInput() }
        }
        .onMoveCommand { direction in
            // In ambient mode left/right skip without waking; up/down wake the controls.
            guard !showsLyrics else { return }
            guard isAmbient else { return registerInput() }
            switch direction {
            case .left: engine.previous()
            case .right: engine.next()
            default: registerInput()
            }
        }
        .task(id: lastInput) {
            try? await Task.sleep(for: Motion.ambientIdle)
            if !Task.isCancelled, engine.isPlaying, !showsLyrics { isAmbient = true }
        }
        .onChange(of: engine.isPlaying) { _, playing in
            if !playing { registerInput() }
        }
        .onChange(of: engine.currentTrack?.id) { _, trackID in
            if trackID == nil { closeLyrics() }
        }
        .onChange(of: lyricsStore?.state) { _, state in
            guard showsLyrics else { return }
            switch state {
            case .none?, .failed?: closeLyrics()
            default: break
            }
        }
    }

    private var currentLyrics: Lyrics? {
        guard lyricsStore?.trackID == engine.currentTrack?.id else { return nil }
        return lyricsStore?.lyrics
    }

    private var displaysLyrics: Bool { showsLyrics || (isAmbient && currentLyrics != nil) }

    private func closeLyrics() {
        showsLyrics = false
        registerInput()
    }

    private func registerInput() {
        isAmbient = false
        lastInput = Date()
    }

    private var progress: Double {
        engine.duration > 0 ? engine.elapsed / engine.duration : 0
    }

    private var upNext: Track? {
        let queue = engine.queue
        guard let position = queue.position, position + 1 < queue.tracks.count else { return nil }
        return queue.tracks[position + 1]
    }

    private func fullLayout(_ track: Track) -> some View {
        HStack(spacing: Spacing.huge) {
            record(track)
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(engine.sourceTitle.map { "Playing from \($0)" } ?? "Now playing")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textSecondary)
                Text(track.title)
                    .sonidoText(.display)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                Text(track.artist)
                    .sonidoText(.title)
                    .foregroundStyle(SonidoColor.textSecondary)
                if !track.album.isEmpty {
                    Text(track.album)
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textTertiary)
                }
                TVProgress()
                    .padding(.top, Spacing.xl)
                TVControls(
                    hasLyrics: currentLyrics != nil,
                    onInput: { if !isAmbient { registerInput() } },
                    onFavorited: favorited,
                    onLyrics: { showsLyrics = true }
                )
                .padding(.top, Spacing.lg)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Spacing.huge)
    }

    /// The full layout fills the screen; the Up Next row waits just below it. Pressing down moves
    /// focus into the row and the scroll view brings it up; pressing up goes back.
    private func fullScreen(_ track: Track) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                fullLayout(track)
                    .containerRelativeFrame(.vertical)
                upNextShelf
            }
        }
        .scrollClipDisabled()
        .scrollIndicators(.hidden)
        .onChange(of: upNextFocus) { _, entry in
            if entry != nil, !isAmbient { registerInput() }
        }
    }

    @ViewBuilder private var upNextShelf: some View {
        let upNext = engine.upNext
        if !upNext.isEmpty {
            TVShelf(title: engine.sourceTitle.map { "Up next from \($0)" } ?? "Up next") {
                ForEach(Array(upNext.enumerated()), id: \.element.id) { offset, entry in
                    TVFocusTile(title: entry.track.title, subtitle: entry.track.artist, artworkPath: entry.track.artworkPath) {
                        engine.jump(toUpNext: offset)
                        registerInput()
                    }
                    .focused($upNextFocus, equals: entry.id)
                }
            }
            .padding(.bottom, Spacing.huge)
        }
    }

    private func record(_ track: Track) -> some View {
        let palette = tint?.palette ?? .fallback
        return ZStack {
            ProgressRing(progress: progress, tint: celebrating ? SonidoColor.heart : SonidoColor.textPrimary)
                .sonidoShadow(.glowHeart, tint: celebrating ? SonidoColor.heart : .clear)
                .animation(.linear(duration: 0.5), value: progress)
            ArtworkView(path: track.artworkPath, size: .large, shape: .round)
                .frame(width: Sizes.nowPlayingArt, height: Sizes.nowPlayingArt)
                .sonidoShadow(.art, tint: palette.shadowColor)
        }
        .frame(width: Sizes.nowPlayingRing, height: Sizes.nowPlayingRing)
        .animation(.easeInOut(duration: 0.4), value: celebrating)
    }

    private func ambientLayout(_ track: Track) -> some View {
        let palette = tint?.palette ?? .fallback
        return ZStack {
            ZStack {
                Circle()
                    .stroke(SonidoColor.textPrimary.opacity(0.05), lineWidth: 1)
                    .frame(width: Sizes.nowPlayingRing * 1.75, height: Sizes.nowPlayingRing * 1.75)
                Circle()
                    .stroke(SonidoColor.textPrimary.opacity(0.08), lineWidth: 1)
                    .frame(width: Sizes.nowPlayingRing * 1.2, height: Sizes.nowPlayingRing * 1.2)
                ArtworkView(path: track.artworkPath, size: .large, shape: .round)
                    .frame(width: Sizes.nowPlayingArt, height: Sizes.nowPlayingArt)
                    .sonidoShadow(.art, tint: palette.shadowColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: -Spacing.xxl)

            VStack(alignment: .leading, spacing: Spacing.md) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(track.title).sonidoText(.ambientTitle)
                        Text(track.artist)
                            .sonidoText(.body)
                            .foregroundStyle(SonidoColor.textSecondary)
                    }
                    Spacer()
                    if let upNext {
                        Text("Next · \(upNext.title)")
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textSecondary)
                    }
                }
                ProgressLine(progress: progress)
            }
            .padding(.horizontal, Spacing.huge)
            .padding(.bottom, Spacing.xxl)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func favorited() {
        celebrating = true
        Task {
            try? await Task.sleep(for: Motion.celebration)
            celebrating = false
        }
        toasts.show(ToastMessage("Favorite #\(favorites.favoriteCount)", detail: "synced to Plex", systemImage: "heart.fill"))
    }
}

struct TVTransparentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect)
    }
}

private struct ProgressLine: View {
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(SonidoColor.fillSelected)
                Capsule()
                    .fill(SonidoColor.textPrimary)
                    .frame(width: geometry.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: Spacing.xxs)
        .animation(.linear(duration: 0.5), value: progress)
        .accessibilityHidden(true)
    }
}

private struct TVProgress: View {
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        let duration = max(engine.duration, 1)
        VStack(spacing: Spacing.sm) {
            ProgressLine(progress: engine.elapsed / duration)
            HStack {
                Text(engine.elapsed.playbackTime)
                Spacer()
                Text("-" + (duration - engine.elapsed).playbackTime)
            }
            .font(.sonido(.body).monospacedDigit())
            .foregroundStyle(SonidoColor.textTertiary)
        }
    }
}

private struct TVControls: View {
    let hasLyrics: Bool
    let onInput: () -> Void
    let onFavorited: () -> Void
    let onLyrics: () -> Void
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @FocusState private var focused: Control?

    enum Control: Hashable { case previous, playPause, next, lyrics, shuffle, repeatMode, heart }

    var body: some View {
        HStack(spacing: Spacing.lg) {
            control(.previous, "backward.fill", label: "Previous") { engine.previous() }
            control(
                .playPause, engine.isPlaying ? "pause.fill" : "play.fill", label: engine.isPlaying ? "Pause" : "Play",
                fill: .prominent
            ) {
                engine.togglePlayPause()
            }
            control(.next, "forward.fill", label: "Next") { engine.next() }
            Spacer().frame(width: Spacing.xl)
            if hasLyrics { control(.lyrics, "quote.bubble", label: "Lyrics", action: onLyrics) }
            control(.shuffle, "shuffle", label: "Shuffle", isActive: engine.isShuffled) { engine.toggleShuffle() }
            control(
                .repeatMode, engine.repeatMode == .one ? "repeat.1" : "repeat", label: "Repeat",
                isActive: engine.repeatMode != .off
            ) { engine.cycleRepeat() }
            if let track = engine.currentTrack {
                let isFavorite = favorites.isFavorite(track)
                Button {
                    onInput()
                    Task {
                        await favorites.toggleFavorite(track)
                        if !isFavorite, favorites.isFavorite(track) { onFavorited() }
                    }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(isFavorite ? SonidoColor.heart : SonidoColor.textPrimary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.sonidoIcon(size: Sizes.transport))
                .focused($focused, equals: .heart)
                .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
            }
        }
        .defaultFocus($focused, .playPause)
        .onChange(of: focused) { _, control in
            if control != nil { onInput() }
        }
    }

    private func control(
        _ id: Control, _ symbol: String, label: String, isActive: Bool = true, fill: IconButtonStyle.Fill = .subtle,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            onInput()
        } label: {
            Image(systemName: symbol).contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.sonidoIcon(size: fill == .prominent ? Sizes.play : Sizes.transport, fill: fill, isActive: isActive))
        .focused($focused, equals: id)
        .accessibilityLabel(label)
    }
}
