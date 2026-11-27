import Accessibility
import SonidoDesign
import SonidoKit
import SwiftUI
import UIKit

/// A timed lyric column. The platform screens supply the viewport, playback clock, and seek action.
struct LyricsScroller: View {
    let lyrics: Lyrics
    let style: LyricsStyle
    let isPlaying: Bool
    let currentTime: () -> TimeInterval
    let seek: ((TimeInterval) -> Void)?

    @State private var rowFrames: [Int: CGRect] = [:]
    @State private var manualOffset: CGFloat?
    @State private var dragOrigin: CGFloat?
    @State private var browsedIndex: Int?
    @State private var resumeTask: Task<Void, Never>?
    @State private var voiceOverEnabled = UIAccessibility.isVoiceOverRunning
    @AccessibilityFocusState(for: .voiceOver) private var voiceOverLine: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !isPlaying)) { context in
            let time = currentTime()
            let activeIndex = lyrics.lineIndex(at: time)
            GeometryReader { geometry in
                let anchor = geometry.size.height * style.anchor
                let activeID = activeIndex.map { lyrics.lines[$0].id } ?? lyrics.lines.first?.id
                let followOffset = anchor - (activeID.flatMap { rowFrames[$0]?.minY } ?? 0)
                let offset = manualOffset ?? followOffset
                // Keep the accessibility tree stable while VoiceOver moves between lines.
                let crossfades = reduceMotion && manualOffset == nil && !voiceOverEnabled
                let fadeID = crossfades ? activeIndex : nil
                let column = VStack(alignment: .leading, spacing: style.lineSpacing) {
                    ForEach(lyrics.lines.indices, id: \.self) { index in
                        let line = lyrics.lines[index]
                        let distance = index - (activeIndex ?? 0)
                        let isActive = index == activeIndex
                        let frame = rowFrames[line.id] ?? .zero
                        let isNearViewport =
                            frame.maxY + offset >= -Spacing.huge
                            && frame.minY + offset <= geometry.size.height + Spacing.huge

                        interactiveRow(line, isActive: isActive) {
                            LyricRow(
                                line: line, style: style, distance: distance, time: isActive ? time : nil,
                                breathTime: isActive && line.isGap && isPlaying ? context.date : nil,
                                isManual: manualOffset != nil, isNearViewport: isNearViewport,
                                reduceMotion: reduceMotion
                            )
                            .equatable()
                            .frame(maxWidth: .infinity, minHeight: Sizes.tapTarget, alignment: .leading)
                            .background {
                                if index == browsedIndex {
                                    RoundedRectangle(cornerRadius: Radius.artRow).fill(SonidoColor.fillSelected)
                                }
                            }
                        }
                        .animation(reduceMotion && voiceOverEnabled ? Motion.lyricsFade : nil, value: isActive)
                        .offset(y: offset)
                        .animation(followAnimation(distance: distance), value: activeIndex)
                        .padding(0)  // Measure the layout position outside the visual offset.
                        .onGeometryChange(for: CGRect.self) {
                            $0.frame(in: .named("lyricRows"))
                        } action: {
                            rowFrames[line.id] = $0
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .coordinateSpace(.named("lyricRows"))
                .contentShape(.rect)
                .id(fadeID)
                .transition(.opacity)
                .animation(crossfades ? Motion.lyricsFade : nil, value: fadeID)
                manualScroll(
                    column, followOffset: followOffset, anchor: anchor,
                    activeIndex: activeIndex ?? 0, viewport: geometry.size
                )
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Lyrics")
                .accessibilityScrollAction { edge in
                    switch edge {
                    case .top: browse(relativeTo: activeIndex ?? 0, step: -1, anchor: anchor)
                    case .bottom: browse(relativeTo: activeIndex ?? 0, step: 1, anchor: anchor)
                    default: break
                    }
                }
            }
            .clipped()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0), .init(color: .white, location: 0.08),
                        .init(color: .white, location: 0.88), .init(color: .clear, location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .contentShape(.rect)
            .onChange(of: activeIndex) { _, index in
                guard voiceOverLine != nil, let index else { return }
                var announcement = AttributedString(spokenText(for: lyrics.lines[index]))
                announcement.accessibilitySpeechAnnouncementPriority = .low
                AccessibilityNotification.Announcement(announcement).post()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.voiceOverStatusDidChangeNotification)) {
            _ in
            voiceOverEnabled = UIAccessibility.isVoiceOverRunning
        }
        .onDisappear { resumeTask?.cancel() }
    }

    private func followAnimation(distance: Int) -> Animation? {
        guard !reduceMotion, manualOffset == nil else { return nil }
        return Motion.lyricsSpring.delay(Double(min(abs(distance), 5)) * Motion.lyricsStagger)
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

    @ViewBuilder private func manualScroll(
        _ column: some View, followOffset: CGFloat, anchor: CGFloat, activeIndex: Int, viewport: CGSize
    ) -> some View {
        #if os(iOS)
            let lastTop = lyrics.lines.last.flatMap { rowFrames[$0.id]?.minY } ?? 0
            column.gesture(
                DragGesture(minimumDistance: Spacing.xs)
                    .onChanged { value in
                        if dragOrigin == nil {
                            resumeTask?.cancel()
                            dragOrigin = manualOffset ?? followOffset
                        }
                        let position = (dragOrigin ?? followOffset) + value.translation.height
                        manualOffset = min(max(position, anchor - lastTop), anchor)
                    }
                    .onEnded { value in
                        let position = (dragOrigin ?? followOffset) + value.translation.height
                        dragOrigin = nil
                        if !reduceMotion {
                            let momentum = (value.predictedEndTranslation.height - value.translation.height) * 0.4
                            withAnimation(Motion.lyricsSpring) {
                                manualOffset = min(max(position + momentum, anchor - lastTop), anchor)
                            }
                        }
                        resume(after: Motion.lyricsResume)
                    })
        #elseif os(tvOS)
            column
                .overlay(alignment: .topLeading) {
                    if seek != nil {
                        Button {
                            let index = browsedIndex ?? activeIndex
                            if lyrics.lines.indices.contains(index) { play(from: lyrics.lines[index]) }
                        } label: {
                            Color.clear
                                .frame(width: viewport.width, height: viewport.height)
                                .contentShape(.rect)
                        }
                        .buttonStyle(TVTransparentButtonStyle())
                        .focusEffectDisabled()
                        .accessibilityHidden(true)
                        .onMoveCommand { direction in
                            switch direction {
                            case .up: browse(relativeTo: activeIndex, step: -1, anchor: anchor)
                            case .down: browse(relativeTo: activeIndex, step: 1, anchor: anchor)
                            default: break
                            }
                        }
                    }
                }
        #endif
    }

    private func browse(relativeTo activeIndex: Int, step: Int, anchor: CGFloat) {
        let index = min(max((browsedIndex ?? activeIndex) + step, 0), lyrics.lines.count - 1)
        guard lyrics.lines.indices.contains(index), let frame = rowFrames[lyrics.lines[index].id] else { return }
        withAnimation(reduceMotion ? nil : Motion.lyricsSpring) {
            browsedIndex = index
            manualOffset = anchor - frame.minY
        }
        resume(after: Motion.lyricsResume)
    }

    private func resume(after delay: Duration) {
        resumeTask?.cancel()
        resumeTask = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : Motion.lyricsSpring) {
                manualOffset = nil
                browsedIndex = nil
            }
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
        .opacity(opacity)
        .blur(radius: isManual || !isNearViewport ? 0 : style.blurStep * CGFloat(min(abs(distance), 4)))
        .scaleEffect(time != nil && !reduceMotion && !isManual ? 1.02 : 1, anchor: .leading)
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }
}
