import SonidoDesign
import SonidoKit
import SwiftUI

/// The queue, from Now Playing: what's playing, Shuffle and Repeat, then what's up next. Tap a
/// row to jump to it, long-press and drag to reorder, swipe to remove.
struct UpNextSheet: View {
    @Environment(PlaybackEngine.self) private var engine
    @Environment(AmbientTint.self) private var tint: AmbientTint?

    var body: some View {
        let upNext = engine.upNext
        List {
            if let track = engine.currentTrack {
                nowPlaying(track).clearListRow()
            }
            modes.clearListRow()
            header(count: upNext.count).clearListRow()
            ForEach(Array(upNext.enumerated()), id: \.element.id) { offset, entry in
                UpNextRow(entry: entry, position: offset + 1, count: upNext.count) {
                    engine.jump(toUpNext: offset)
                }
                .clearListRow()
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        engine.removeUpNext(atOffsets: [offset])
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
                .accessibilityAction(named: "Play next") { engine.moveUpNext(fromOffsets: [offset], toOffset: 0) }
                .accessibilityAction(named: "Remove") { engine.removeUpNext(atOffsets: [offset]) }
            }
            .onMove { engine.moveUpNext(fromOffsets: $0, toOffset: $1) }
            if upNext.isEmpty {
                empty.clearListRow()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .foregroundStyle(SonidoColor.textPrimary)
        .tint(SonidoColor.textPrimary)
        .padding(.top, Spacing.md)
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(Radius.sheet)
        .presentationBackground {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill((tint?.palette ?? .fallback).groundColor.opacity(0.72))
            }
        }
    }

    private func nowPlaying(_ track: Track) -> some View {
        HStack(spacing: Spacing.md) {
            ArtworkView(path: track.artworkPath, size: .small, shape: .round)
                .frame(width: Sizes.transport, height: Sizes.transport)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("Now playing")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                Text(track.title).sonidoText(.title, .semibold)
                Text(track.artist)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "waveform")
                .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.xs)
        .padding(.vertical, Spacing.sm)
        .accessibilityElement(children: .combine)
    }

    private var modes: some View {
        HStack(spacing: Spacing.xs) {
            modeButton("Shuffle", systemImage: "shuffle", isOn: engine.isShuffled) { engine.toggleShuffle() }
            modeButton(
                engine.repeatMode == .one ? "Repeat one" : "Repeat",
                systemImage: engine.repeatMode == .one ? "repeat.1" : "repeat", isOn: engine.repeatMode != .off
            ) { engine.cycleRepeat() }
        }
        .padding(.horizontal, Spacing.xs)
    }

    /// White when on (like the primary action), 12% when off.
    @ViewBuilder
    private func modeButton(_ title: String, systemImage: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        let label = Label(title, systemImage: systemImage).frame(maxWidth: .infinity)
        if isOn {
            Button(action: action) { label }
                .buttonStyle(.sonidoPrimary)
                .accessibilityValue("On")
        } else {
            Button(action: action) { label }
                .buttonStyle(.sonidoSecondary)
                .accessibilityValue("Off")
        }
    }

    private func header(count: Int) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("Up next")
                    .sonidoText(.title, .semibold)
                    .accessibilityAddTraits(.isHeader)
                if count > 0 {
                    Text([engine.sourceTitle.map { "from \($0)" }, count.trackCount].compactMap { $0 }.joined(separator: " · "))
                        .font(.sonido(.caption).monospacedDigit())
                        .foregroundStyle(SonidoColor.textTertiary)
                }
            }
            Spacer()
            if count > 0 {
                Button("Clear") { engine.clearUpNext() }
                    .buttonStyle(.sonidoSecondary(height: Sizes.chip))
                    .accessibilityLabel("Clear up next")
            }
        }
        .padding(.horizontal, Spacing.xs)
        .padding(.top, Spacing.lg)
        .padding(.bottom, Spacing.xs)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text("Nothing up next").sonidoText(.body, .semibold)
            Text("Long-press any track and choose Play Next or Add to Queue.")
                .sonidoText(.caption)
                .foregroundStyle(SonidoColor.textSecondary)
        }
        .padding(.horizontal, Spacing.xs)
        .padding(.vertical, Spacing.md)
    }
}

/// An upcoming entry: artwork, title, artist and a drag-handle glyph (drag works anywhere on the
/// row with a long press).
private struct UpNextRow: View {
    let entry: QueueEntry
    let position: Int
    let count: Int
    let play: () -> Void

    var body: some View {
        Button(action: play) {
            HStack(spacing: Spacing.md) {
                ArtworkView(path: entry.track.artworkPath, size: .small, shape: .rounded(Radius.artRow))
                    .frame(width: Sizes.rowArt, height: Sizes.rowArt)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(entry.track.title).sonidoText(.body, .semibold)
                    Text(entry.track.artist)
                        .sonidoText(.caption)
                        .foregroundStyle(SonidoColor.textTertiary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(SonidoColor.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Spacing.xs)
            .frame(minHeight: Sizes.row)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(entry.track.title), \(entry.track.artist), \(position) of \(count)")
        .accessibilityHint("Plays this track now")
    }
}

/// "Up next · Copper Sky · June Okafor" under the transport. Opens the Up Next sheet; hidden
/// when nothing is up next.
struct UpNextCapsule: View {
    let open: () -> Void
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        if let next = engine.upNext.first?.track {
            Button(action: open) {
                HStack(spacing: Spacing.sm) {
                    ArtworkView(path: next.artworkPath, size: .small, shape: .rounded(Radius.artRow))
                        .frame(width: Sizes.miniRing, height: Sizes.miniRing)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Up next")
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textTertiary)
                        Text("\(next.title) · \(next.artist)")
                            .sonidoText(.body, .semibold)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "list.bullet")
                        .foregroundStyle(SonidoColor.textSecondary)
                }
                .padding(.leading, Spacing.xs)
                .padding(.trailing, Spacing.md)
                .frame(minHeight: Sizes.capsuleLarge)
                .background(Capsule().fill(SonidoColor.fillSubtle))
                .overlay(Capsule().strokeBorder(SonidoColor.hairline, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Up next: \(next.title) by \(next.artist)")
            .accessibilityHint("Shows the queue")
        }
    }
}

/// Play Next and Add to Queue for one or more tracks, confirmed by a toast.
struct QueueMenuItems: View {
    let tracks: [Track]
    /// What the toast names: a track title, or the list's name.
    let name: String
    @Environment(PlaybackEngine.self) private var engine
    @Environment(ToastCenter.self) private var toasts: ToastCenter?

    var body: some View {
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
            engine.playNext(tracks)
            toasts?.show(ToastMessage("Playing next", detail: name, systemImage: "text.line.first.and.arrowtriangle.forward"))
        }
        Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
            engine.addToQueue(tracks)
            toasts?.show(ToastMessage("Added to queue", detail: name, systemImage: "text.line.last.and.arrowtriangle.forward"))
        }
    }
}
