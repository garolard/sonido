import SonidoDesign
import SonidoKit
import SwiftUI

struct LyricsView: View {
    let store: LyricsStore
    @Environment(PlaybackEngine.self) private var engine
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: Spacing.lg) {
            if let track = engine.currentTrack {
                header(track)
                    .padding(.horizontal, Spacing.screen)
                lyrics(for: track)
                    .padding(.horizontal, Spacing.screen)
                    .frame(maxHeight: .infinity)
                LyricsTransport()
                    .padding(.horizontal, Spacing.md)
            }
        }
        .padding(.bottom, Spacing.xs)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(SonidoColor.textPrimary)
        .background {
            ZStack {
                AmbientBackground()
                (tint?.palette ?? .fallback).groundColor
                    .opacity(SonidoColor.lyricsVeil)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: engine.currentTrack?.id) { _, id in
            if id == nil { dismiss() }
        }
        .onChange(of: store.state) { _, state in
            switch state {
            case .none, .failed: dismiss()
            default: break
            }
        }
    }

    private func header(_ track: Track) -> some View {
        HStack(spacing: Spacing.sm) {
            ArtworkView(path: track.artworkPath, size: .small, shape: .round)
                .frame(width: Sizes.tapTarget, height: Sizes.tapTarget)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(track.title)
                    .sonidoText(.body, .semibold)
                    .minimumScaleFactor(0.85)
                Text(track.artist)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.sonidoIcon())
            .accessibilityLabel("Close lyrics")
        }
    }

    @ViewBuilder private func lyrics(for track: Track) -> some View {
        if store.trackID == track.id, let lyrics = store.lyrics {
            if lyrics.isSynced {
                let pausedTime = engine.isPlaying ? nil : engine.elapsed
                LyricsScroller(
                    lyrics: lyrics, style: .phone, isPlaying: engine.isPlaying,
                    currentTime: { pausedTime ?? engine.currentTime },
                    seek: { time in
                        engine.seek(to: time)
                        if !engine.isPlaying { engine.resume() }
                    }
                )
                .id(track.id)
            } else {
                PlainLyricsView(lyrics: lyrics, style: .phone)
                    .id(track.id)
            }
        } else {
            ProgressView("Loading lyrics")
                .tint(SonidoColor.textPrimary)
                .sonidoText(.caption)
                .frame(maxWidth: .infinity)
        }
    }
}

private struct LyricsTransport: View {
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        let progress = engine.duration > 0 ? min(max(engine.elapsed / engine.duration, 0), 1) : 0
        VStack(spacing: Spacing.xs) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(SonidoColor.fillSelected)
                    Capsule().fill(SonidoColor.textPrimary)
                        .frame(width: geometry.size.width * progress)
                }
            }
            .frame(height: Spacing.xxs)
            .accessibilityHidden(true)
            HStack {
                Text(engine.elapsed.playbackTime)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Elapsed time")
                    .accessibilityValue(engine.elapsed.playbackTime)
                Button {
                    engine.previous()
                } label: {
                    Image(systemName: "backward.end.fill")
                }
                .buttonStyle(.sonidoIcon(fill: .none))
                .accessibilityLabel("Previous")
                Button {
                    engine.togglePlayPause()
                } label: {
                    ZStack {
                        Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                            .contentTransition(.symbolEffect(.replace))
                            .opacity(engine.isBuffering ? 0.25 : 1)
                        if engine.isBuffering { ProgressView() }
                    }
                }
                .buttonStyle(.sonidoIcon(size: Sizes.lyricsPlay, fill: .prominent))
                .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")
                Button {
                    engine.next()
                } label: {
                    Image(systemName: "forward.end.fill")
                }
                .buttonStyle(.sonidoIcon(fill: .none))
                .accessibilityLabel("Next")
                Text("-" + max(engine.duration - engine.elapsed, 0).playbackTime)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityLabel("Remaining time")
                    .accessibilityValue(max(engine.duration - engine.elapsed, 0).playbackTime)
            }
            .font(.sonido(.caption).monospacedDigit())
            .foregroundStyle(SonidoColor.textTertiary)
        }
        .padding(.horizontal, Spacing.md)
        .padding(.top, Spacing.sm)
        .padding(.bottom, Spacing.xs)
        .glassBackground(RoundedRectangle(cornerRadius: Radius.sheet))
    }
}
