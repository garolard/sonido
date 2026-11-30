import SonidoDesign
import SonidoKit
import SwiftUI

struct TVLyricsView: View {
    let track: Track
    let lyrics: Lyrics?
    let isInteractive: Bool
    @Environment(PlaybackEngine.self) private var engine
    @Environment(AmbientTint.self) private var tint: AmbientTint?

    var body: some View {
        GeometryReader { geometry in
            let scale = geometry.size.height / Sizes.lyricsReferenceHeight
            HStack(spacing: Spacing.huge * scale) {
                record(scale: scale)
                lyricsColumn(style: LyricsStyle.tv.scaled(by: scale))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Spacing.screen)
        }
        .background {
            (tint?.palette ?? .fallback).groundColor
                .opacity(SonidoColor.lyricsVeil)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
    }

    private func record(scale: CGFloat) -> some View {
        let progress = engine.duration > 0 ? engine.elapsed / engine.duration : 0
        return VStack(alignment: .leading, spacing: Spacing.md) {
            ZStack {
                ProgressRing(progress: progress)
                    .animation(.linear(duration: 0.5), value: progress)
                ArtworkView(path: track.artworkPath, size: .large, shape: .round)
                    .frame(width: Sizes.lyricsArt * scale, height: Sizes.lyricsArt * scale)
                    .sonidoShadow(.art, tint: (tint?.palette ?? .fallback).shadowColor)
            }
            .frame(width: Sizes.lyricsRing * scale, height: Sizes.lyricsRing * scale)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(track.title).sonidoText(.title, .semibold)
                Text(track.artist)
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(width: Sizes.lyricsMetadata * scale, alignment: .leading)
    }

    @ViewBuilder private func lyricsColumn(style: LyricsStyle) -> some View {
        if let lyrics {
            if lyrics.isSynced {
                let pausedTime = engine.isPlaying ? nil : engine.elapsed
                let seek: ((TimeInterval) -> Void)? = isInteractive ? { time in playFromLine(time) } : nil
                LyricsScroller(
                    lyrics: lyrics, style: style, isPlaying: engine.isPlaying,
                    currentTime: { pausedTime ?? engine.currentTime },
                    seek: seek
                )
            } else {
                PlainLyricsView(lyrics: lyrics, style: style, allowsLineFocus: isInteractive)
                    .padding(.vertical, Spacing.screenTop)
            }
        } else {
            ProgressView("Loading lyrics")
                .tint(SonidoColor.textPrimary)
                .sonidoText(.body)
        }
    }

    private func playFromLine(_ time: TimeInterval) {
        engine.seek(to: time)
        if !engine.isPlaying { engine.resume() }
    }
}
