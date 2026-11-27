import Accessibility
import SonidoDesign
import SonidoKit
import SwiftUI

/// A timed lyric column. The platform screens supply the viewport, playback clock, and seek action.
struct LyricsScroller: View {
    let lyrics: Lyrics
    let style: LyricsStyle
    let isPlaying: Bool
    let currentTime: () -> TimeInterval
    let seek: ((TimeInterval) -> Void)?

    @State private var isManuallyBrowsing = false
    @State private var browsedIndex: Int?
    @State private var resumeTask: Task<Void, Never>?
    /// Each row's top in the column, for the cascade below.
    @State private var rowTops: [Int: CGFloat] = [:]
    /// Following the song, the column jumps to the new line at once and every row is pushed back by
    /// this much, then springs home with its own delay: lines slide one after another, not as a block.
    @State private var followShift: CGFloat = 0
    @State private var followTarget = 0
    @AccessibilityFocusState(for: .voiceOver) private var voiceOverLine: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(paused: !isPlaying)) { context in
                let time = currentTime()
                let activeIndex = lyrics.lineIndex(at: time)
                let visibleDistance = Int(ceil(geometry.size.height / (Sizes.tapTarget + style.lineSpacing)))
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: style.lineSpacing) {
                            ForEach(lyrics.lines.indices, id: \.self) { index in
                                let line = lyrics.lines[index]
                                let distance = index - (activeIndex ?? 0)
                                let isActive = index == activeIndex
                                interactiveRow(line, isActive: isActive) {
                                    LyricRow(
                                        line: line, style: style, distance: distance, time: isActive ? time : nil,
                                        breathTime: isActive && line.isGap && isPlaying ? context.date : nil,
                                        isManual: isManuallyBrowsing, isNearViewport: abs(distance) <= visibleDistance,
                                        reduceMotion: reduceMotion,
                                        appearanceAnimation: appearanceAnimation(distance: distance)
                                    )
                                    .equatable()
                                    .frame(maxWidth: .infinity, minHeight: Sizes.tapTarget, alignment: .leading)
                                    .background {
                                        if index == browsedIndex {
                                            RoundedRectangle(cornerRadius: Radius.artRow).fill(SonidoColor.fillSelected)
                                        }
                                    }
                                }
                                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.column)).minY } action: {
                                    rowTops[index] = $0
                                }
                                .offset(y: followShift)
                                .animation(Motion.lyricsSpring.delay(cascadeDelay(index)), value: followShift)
                                .id(index)
                            }
                            LyricsSourceNote(source: lyrics.source)
                        }
                        .coordinateSpace(.named(Self.column))
                        .padding(.top, geometry.size.height * style.anchor)
                        .padding(.bottom, geometry.size.height * (1 - style.anchor))
                    }
                    .scrollIndicators(.hidden)
                    .onScrollPhaseChange { oldPhase, newPhase in
                        if newPhase == .interacting {
                            resumeTask?.cancel()
                            isManuallyBrowsing = true
                        } else if newPhase == .idle, oldPhase == .interacting || oldPhase == .decelerating {
                            resume(after: Motion.lyricsResume)
                        }
                    }
                    .onChange(of: activeIndex, initial: true) { previous, index in
                        if !isManuallyBrowsing {
                            if previous != index, !reduceMotion {
                                follow(from: previous ?? 0, to: index ?? 0, using: scroll, height: geometry.size.height)
                            } else {
                                scrollTo(index ?? 0, using: scroll, animated: previous != index)
                            }
                        }
                        if previous != index, voiceOverLine != nil, let index {
                            var announcement = AttributedString(spokenText(for: lyrics.lines[index]))
                            announcement.accessibilitySpeechAnnouncementPriority = .low
                            AccessibilityNotification.Announcement(announcement).post()
                        }
                    }
                    .onChange(of: isManuallyBrowsing) { _, isBrowsing in
                        if !isBrowsing { scrollTo(activeIndex ?? 0, using: scroll) }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Lyrics")
                    .accessibilityScrollAction { edge in
                        switch edge {
                        case .top: browse(relativeTo: activeIndex ?? 0, step: -1, using: scroll)
                        case .bottom: browse(relativeTo: activeIndex ?? 0, step: 1, using: scroll)
                        default: break
                        }
                    }
                    .overlay {
                        remoteBrowsing(activeIndex: activeIndex ?? 0, scroll: scroll)
                    }
                }
            }
        }
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0), .init(color: .white, location: 0.08),
                    .init(color: .white, location: 0.88), .init(color: .clear, location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
        }
        .onDisappear { resumeTask?.cancel() }
    }

    private static let column = "lyricsColumn"

    private func appearanceAnimation(distance: Int) -> Animation? {
        if isManuallyBrowsing { return nil }
        if reduceMotion { return Motion.lyricsFade }
        return Motion.lyricsSpring.delay(cascadeDelay(followTarget + distance))
    }

    /// The line before the new one leaves first, then the new line, then each line below it.
    private func cascadeDelay(_ index: Int) -> TimeInterval {
        Double(min(max(index - followTarget + 1, 0), Motion.lyricsCascade)) * Motion.lyricsStagger
    }

    /// Moves the column to `index` at once and lets each row catch up on its own spring.
    private func follow(from previous: Int, to index: Int, using scroll: ScrollViewProxy, height: CGFloat) {
        guard lyrics.lines.indices.contains(index) else { return }
        let travel = (rowTops[index] ?? 0) - (rowTops[previous] ?? 0)
        var jump = Transaction()
        jump.disablesAnimations = true
        withTransaction(jump) {
            followTarget = index
            followShift = min(max(travel, -height), height)
            scroll.scrollTo(index, anchor: UnitPoint(x: 0, y: style.anchor))
        }
        Task { followShift = 0 }
    }

    private func scrollTo(_ index: Int, using scroll: ScrollViewProxy, animated: Bool = true) {
        guard lyrics.lines.indices.contains(index) else { return }
        let anchor = UnitPoint(x: 0, y: style.anchor)
        withAnimation(animated && !reduceMotion ? Motion.lyricsSpring : nil) {
            scroll.scrollTo(index, anchor: anchor)
        }
    }

    private func play(from line: LyricLine) {
        seek?(line.start)
        resume(after: .zero)
    }

    @ViewBuilder private func interactiveRow(_ line: LyricLine, isActive: Bool, @ViewBuilder content: () -> some View)
        -> some View
    {
        let row = content()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenText(for: line))
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .accessibilityFocused($voiceOverLine, equals: line.id)
        if seek != nil {
            row
                .contentShape(.rect)
                .onTapGesture { play(from: line) }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Plays from this line")
                .accessibilityAction { play(from: line) }
        } else {
            row
        }
    }

    private func spokenText(for line: LyricLine) -> String {
        if line.isGap { return String(localized: "Instrumental") }
        if line.backing.isEmpty { return line.text }
        return ([line.text] + line.backing.map(\.text)).joined(separator: " ")
    }

    @ViewBuilder private func remoteBrowsing(activeIndex: Int, scroll: ScrollViewProxy) -> some View {
        #if os(tvOS)
            if seek != nil {
                Button {
                    let index = browsedIndex ?? activeIndex
                    if lyrics.lines.indices.contains(index) { play(from: lyrics.lines[index]) }
                } label: {
                    Color.clear.contentShape(.rect)
                }
                .buttonStyle(TVTransparentButtonStyle())
                .focusEffectDisabled()
                .accessibilityHidden(true)
                .onMoveCommand { direction in
                    switch direction {
                    case .up: browse(relativeTo: activeIndex, step: -1, using: scroll)
                    case .down: browse(relativeTo: activeIndex, step: 1, using: scroll)
                    default: break
                    }
                }
            }
        #endif
    }

    private func browse(relativeTo activeIndex: Int, step: Int, using scroll: ScrollViewProxy) {
        let index = min(max((browsedIndex ?? activeIndex) + step, 0), lyrics.lines.count - 1)
        guard lyrics.lines.indices.contains(index) else { return }
        isManuallyBrowsing = true
        browsedIndex = index
        scrollTo(index, using: scroll)
        resume(after: Motion.lyricsResume)
    }

    private func resume(after delay: Duration) {
        resumeTask?.cancel()
        resumeTask = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            isManuallyBrowsing = false
            browsedIndex = nil
        }
    }

}

/// Only the active row receives frame-by-frame timing, so inactive text is reused.
private struct LyricRow: View, Equatable {
    let line: LyricLine
    let style: LyricsStyle
    let distance: Int
    let time: TimeInterval?
    let breathTime: Date?
    let isManual: Bool
    let isNearViewport: Bool
    let reduceMotion: Bool
    let appearanceAnimation: Animation?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if line.isGap {
                gapDots
            } else {
                lyricText(line, font: line.isBacking ? style.backingFont : style.font)
                ForEach(line.backing.indices, id: \.self) { index in
                    lyricText(line.backing[index], font: style.backingFont)
                        .opacity(0.72)
                }
            }
        }
        .animation(appearanceAnimation) { row in
            row
                .opacity(opacity)
                .blur(radius: isManual || !isNearViewport ? 0 : style.blurStep * CGFloat(min(abs(distance), 4)))
                .scaleEffect(x: time != nil && !reduceMotion && !isManual ? 1.02 : 1, y: 1, anchor: .leading)
        }
    }

    private var opacity: Double {
        if time != nil { return 1 }
        if isManual { return 0.85 }
        switch abs(distance) {
        case 0, 1: return 0.38
        case 2: return 0.3
        default: return 0.22
        }
    }

    private func lyricText(_ line: LyricLine, font: Font) -> some View {
        let fill = !isManual ? time.map(line.fill(at:)) : nil
        let text = line.words.isEmpty ? Text(line.text) : timedText(line.words)
        return
            text
            .font(font)
            .foregroundStyle(SonidoColor.textPrimary)
            .textRenderer(WordFill(sung: fill?.sung, progress: fill?.progress ?? 0))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func timedText(_ words: [LyricWord]) -> Text {
        words.enumerated().reduce(Text(verbatim: "")) { text, item in
            let word = Text(verbatim: item.element.text).customAttribute(TimedWord(index: item.offset))
            return item.offset == 0 ? word : Text("\(text) \(word)")
        }
    }

    private var gapDots: some View {
        let progress = time.map(line.progress(at:)) ?? 0
        let phase = breathTime?.timeIntervalSinceReferenceDate ?? 0
        let scale = breathTime != nil && !reduceMotion ? 1 + 0.08 * sin(phase * 2 * .pi / 2.4) : 1
        return HStack(spacing: style.dotSize * 0.7) {
            ForEach(0..<3) { index in
                let share = min(max(progress * 3 - Double(index), 0), 1)
                Circle()
                    .fill(SonidoColor.textPrimary.opacity(0.3 + 0.7 * share))
                    .frame(width: style.dotSize, height: style.dotSize)
            }
        }
        .scaleEffect(scale, anchor: .leading)
        .padding(.vertical, style.dotSize * 0.5)
    }
}

private struct TimedWord: TextAttribute {
    let index: Int
}

/// Draws within SwiftUI's text layout so active and inactive lines wrap identically.
private struct WordFill: TextRenderer {
    let sung: Int?
    let progress: Double

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let sung, let word = run[TimedWord.self], word.index >= sung else {
                    context.draw(run)
                    continue
                }
                var base = context
                base.opacity *= 0.38
                base.draw(run)
                guard word.index == sung, progress > 0 else { continue }
                var highlight = context
                let bounds = run.typographicBounds.rect
                let mask = CGRect(
                    x: bounds.minX - 1, y: bounds.minY - 4,
                    width: bounds.width * progress + 1, height: bounds.height + 8
                )
                highlight.clip(to: Path(mask))
                highlight.draw(run)
            }
        }
    }
}

struct PlainLyricsView: View {
    let lyrics: Lyrics
    let style: LyricsStyle
    var allowsLineFocus = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Chip("Lyrics aren't synced for this track")
                    .padding(.bottom, Spacing.sm)
                ForEach(lyrics.lines) { line in
                    if line.text.isEmpty {
                        Spacer().frame(height: Spacing.md)
                    } else {
                        Text(line.text)
                            .font(style.backingFont)
                            .foregroundStyle(SonidoColor.textSecondary)
                            .focusable(allowsLineFocus)
                    }
                }
                LyricsSourceNote(source: lyrics.source)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }
}

/// Credits LRCLIB under its lyrics; Plex lyrics (the user's own files, Plex Pass) need no note.
private struct LyricsSourceNote: View {
    let source: Lyrics.Source

    var body: some View {
        if source == .lrclib {
            Text("Lyrics from LRCLIB")
                .sonidoText(.caption)
                .foregroundStyle(SonidoColor.textTertiary)
                .padding(.top, Spacing.lg)
        }
    }
}
