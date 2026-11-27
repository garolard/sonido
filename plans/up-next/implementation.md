# Implementation: up-next

Generated from `plans/up-next/plan.md` and the Up Next mockups on the design canvas
(https://claude.ai/artifact/4StKmWoshzp9Qf2AWFfREU, "Up Next — see and shape the queue"). Every
`#### \`path\`` heading is followed by the **complete** file content as committed; smaller edits
are described inline. One commit per step.

Notes found while implementing (they refine the plan):
- `PlayQueue` keeps its public API (`source`, `tracks`, `current`, `position`, `upcoming(_:)`),
  so all 19 existing queue tests pass unchanged; entries replace the index-based `order`.
- List-style moves are implemented in SonidoKit by hand: `Array.move(fromOffsets:toOffset:)`
  comes from SwiftUI, which SonidoKit can't import.
- The engine remembers which entry it preloaded and only calls `replaceNext` when an edit changes
  what plays next (edits further down don't touch the player). Stopping at the end clears it.
- iOS: the plan's queue button became the "Up next" capsule from the mockup; Now Playing's top
  line was hardcoded "Playing from Favorites" and now uses the queue's source.
- iOS reordering uses `List.onMove` without edit mode (long-press drag anywhere on the row), so
  no red delete circles appear; the handle glyph is a hint. Removing uses a swipe action labelled
  "Remove"; VoiceOver gets "Play next" and "Remove" actions.
- `QueueMenuItems` lives in `Shared/` (both apps); each app hosts one `ToastCenter` at the tab
  level for queue confirmations.
- tvOS: rather than custom remote handling, Now Playing is a vertical scroll whose first screen is
  the existing layout (`containerRelativeFrame(.vertical)`) with the Up Next row below it; the
  focus engine scrolls it in on down and back on up. Focus changes in the row count as input for
  ambient mode.
- Process: the step 2 commit first went in with a broken build (a missing `import SonidoDesign`
  in the preview helpers; piping the build into `tail` hid its failure). Fixed and amended before
  pushing; builds are now checked for `BUILD FAILED` explicitly before committing.

---

## Step 1: Kit: editable queue

- [x] Files below (queue, engine, new tests appended to `PlayQueueTests.swift` and
      `PlaybackEngineTests.swift`: "Play queue editing", "Playback engine Up Next").
- [x] `scripts/test.sh` (158 tests) and `scripts/build.sh all` pass.

#### `Packages/SonidoKit/Sources/SonidoKit/Playback/PlayQueue.swift`

```swift
import Foundation

public enum RepeatMode: Sendable, CaseIterable {
    case off, all, one

    /// The order the repeat button cycles through: off → all → one → off.
    public var next: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

/// What playing "previous" should do.
public enum PreviousAction: Equatable, Sendable {
    /// Seek the current track back to 0.
    case restart
    /// Play this track instead (the queue already moved to it).
    case play(Track)
}

/// One item in the queue. The same track can be queued twice (Add to Queue), so entries, not
/// tracks, are what the queue orders and what lists show.
public struct QueueEntry: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let track: Track

    public init(id: UUID = UUID(), track: Track) {
        self.id = id
        self.track = track
    }
}

/// The play queue: what's playing, what plays next, shuffle, repeat and the user's edits.
/// Pure value logic (no audio) so it can be tested exhaustively.
public struct PlayQueue: Sendable, Equatable {
    /// Entries in the order they were given (the source list, e.g. favorites), plus anything
    /// added since. Restored when shuffle goes off, unless the user edited the queue.
    private var original: [QueueEntry] = []
    /// Entries in play order.
    public private(set) var entries: [QueueEntry] = []
    /// Position in `entries` of the current entry. `nil` when the queue is empty.
    public private(set) var position: Int?
    public var repeatMode: RepeatMode = .off
    public private(set) var isShuffled = false
    /// The user reordered, removed or added entries: turning shuffle off keeps their order.
    public private(set) var isEdited = false
    /// Where the queue came from ("Favorites", a playlist or album name…). Nil for a lone track.
    public private(set) var sourceTitle: String?

    /// "Previous" within this many seconds of a track's start goes to the previous track;
    /// later than that it restarts the current one.
    public static let restartThreshold: TimeInterval = 3

    public init() {}

    /// Tracks in the order they were given.
    public var source: [Track] { original.map(\.track) }

    /// Tracks in play order.
    public var tracks: [Track] { entries.map(\.track) }

    public var current: Track? { currentEntry?.track }

    public var currentEntry: QueueEntry? { position.map { entries[$0] } }

    /// What's left after the current entry, in play order (what Up Next shows; no repeat wrap).
    public var upcomingEntries: [QueueEntry] {
        guard let position else { return [] }
        return Array(entries[(position + 1)...])
    }

    public var isEmpty: Bool { entries.isEmpty }

    // MARK: Starting

    /// Starts playing `tracks`.
    /// - `index`: the track the user picked. `nil` = start from the top (or a random track when shuffled).
    /// - When shuffled, the picked track plays first and the rest follow in random order.
    public mutating func start(
        _ tracks: [Track], at index: Int? = nil, shuffled: Bool, from sourceTitle: String? = nil,
        using generator: inout some RandomNumberGenerator
    ) {
        original = tracks.map { QueueEntry(track: $0) }
        isShuffled = shuffled
        isEdited = false
        self.sourceTitle = sourceTitle
        guard !tracks.isEmpty else {
            entries = []
            position = nil
            return
        }
        let first = index.map { min(max($0, 0), tracks.count - 1) }
        if shuffled {
            let lead = first ?? Int.random(in: 0..<tracks.count, using: &generator)
            entries = [original[lead]] + original.indices.filter { $0 != lead }.shuffled(using: &generator).map { original[$0] }
            position = 0
        } else {
            entries = original
            position = first ?? 0
        }
    }

    public mutating func start(_ tracks: [Track], at index: Int? = nil, shuffled: Bool, from sourceTitle: String? = nil) {
        var generator = SystemRandomNumberGenerator()
        start(tracks, at: index, shuffled: shuffled, from: sourceTitle, using: &generator)
    }

    // MARK: Moving through

    /// The user pressed "next". Repeat-one doesn't trap the user on a track.
    /// Returns the new current track, or `nil` at the end of the queue (playback should stop;
    /// the queue stays on the last track).
    @discardableResult
    public mutating func next() -> Track? {
        guard let position else { return nil }
        if position + 1 < entries.count {
            self.position = position + 1
        } else if repeatMode == .off {
            return nil
        } else {
            self.position = 0
        }
        return current
    }

    /// The current track finished on its own. Repeat-one plays it again.
    @discardableResult
    public mutating func advanceAfterFinish() -> Track? {
        if repeatMode == .one { return current }
        return next()
    }

    /// The user pressed "previous" `elapsed` seconds into the current track.
    public mutating func previous(elapsed: TimeInterval) -> PreviousAction {
        guard let position, elapsed <= Self.restartThreshold else { return .restart }
        if position > 0 {
            self.position = position - 1
        } else if repeatMode == .all {
            self.position = entries.count - 1
        } else {
            return .restart
        }
        return current.map(PreviousAction.play) ?? .restart
    }

    /// Plays the entry at `index` in play order.
    @discardableResult
    public mutating func jump(to index: Int) -> Track? {
        guard entries.indices.contains(index) else { return nil }
        position = index
        return current
    }

    // MARK: Shuffle and repeat

    /// Turns shuffle on or off without interrupting the current track: on, the current entry
    /// stays first and everything else is shuffled; off, the original order comes back and the
    /// queue continues from the current entry's original place. After the user edited the queue,
    /// off keeps their order instead.
    public mutating func toggleShuffle(using generator: inout some RandomNumberGenerator) {
        isShuffled.toggle()
        guard let position else { return }
        let current = entries[position]
        if isShuffled {
            let pool = isEdited ? entries : original
            entries = [current] + pool.filter { $0.id != current.id }.shuffled(using: &generator)
            self.position = 0
        } else if !isEdited {
            entries = original
            self.position = original.firstIndex { $0.id == current.id } ?? 0
        }
    }

    public mutating func toggleShuffle() {
        var generator = SystemRandomNumberGenerator()
        toggleShuffle(using: &generator)
    }

    public mutating func cycleRepeat() {
        repeatMode = repeatMode.next
    }

    // MARK: Editing (Up Next)

    /// Inserts `tracks` right after the current entry. On an empty queue they become the queue.
    public mutating func playNext(_ tracks: [Track]) {
        insert(tracks) { entries, new, position in entries.insert(contentsOf: new, at: position + 1) }
    }

    /// Appends `tracks` after the last entry. On an empty queue they become the queue.
    public mutating func addToQueue(_ tracks: [Track]) {
        insert(tracks) { entries, new, _ in entries.append(contentsOf: new) }
    }

    /// Moves upcoming entries; offsets are within `upcomingEntries` (as a List's `onMove` gives them).
    public mutating func moveUpcoming(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard let position, !offsets.isEmpty else { return }
        var upcoming = upcomingEntries
        let moving = offsets.compactMap { upcoming.indices.contains($0) ? upcoming[$0] : nil }
        upcoming = upcoming.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let target = min(destination - offsets.filter { $0 < destination }.count, upcoming.count)
        upcoming.insert(contentsOf: moving, at: max(target, 0))
        entries = Array(entries[...position]) + upcoming
        isEdited = true
    }

    /// Removes upcoming entries; offsets are within `upcomingEntries`.
    public mutating func removeUpcoming(atOffsets offsets: IndexSet) {
        guard let position else { return }
        let removed = Set(offsets.compactMap { upcomingEntries.indices.contains($0) ? upcomingEntries[$0].id : nil })
        guard !removed.isEmpty else { return }
        entries = Array(entries[...position]) + upcomingEntries.filter { !removed.contains($0.id) }
        original.removeAll { removed.contains($0.id) }
        isEdited = true
    }

    /// Removes everything after the current entry.
    public mutating func clearUpcoming() {
        guard let position, position + 1 < entries.count else { return }
        let removed = Set(upcomingEntries.map(\.id))
        entries = Array(entries[...position])
        original.removeAll { removed.contains($0.id) }
        isEdited = true
    }

    private mutating func insert(
        _ tracks: [Track], into place: (inout [QueueEntry], [QueueEntry], Int) -> Void
    ) {
        guard !tracks.isEmpty else { return }
        let new = tracks.map { QueueEntry(track: $0) }
        guard let position else {
            original = new
            entries = new
            self.position = 0
            isEdited = false
            sourceTitle = nil
            return
        }
        place(&entries, new, position)
        original.append(contentsOf: new)
        isEdited = true
    }

    // MARK: Lookahead

    /// The entries that will play after the current one if nothing is touched, honouring repeat.
    /// Feeds the player's preloading (gapless playback).
    public func upcoming(entries count: Int) -> [QueueEntry] {
        guard let position, count > 0 else { return [] }
        switch repeatMode {
        case .one:
            return Array(repeating: entries[position], count: count)
        case .off:
            return Array(entries[(position + 1)...].prefix(count))
        case .all:
            return (1...count).map { entries[(position + $0) % entries.count] }
        }
    }

    /// `upcoming(entries:)` as tracks.
    public func upcoming(_ count: Int) -> [Track] {
        upcoming(entries: count).map(\.track)
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoKit/Playback/PlaybackEngine.swift`

```swift
import Foundation
import Observation

/// Something that happened in playback, for observers that aren't the UI
/// (lock-screen info, Plex progress reports).
public enum PlaybackEvent: Sendable, Equatable {
    /// The current track changed. `previousElapsed` is how far the old one got.
    case trackChanged(from: Track?, previousElapsed: TimeInterval, to: Track?)
    case playStateChanged(isPlaying: Bool)
    case seeked(to: TimeInterval)
    /// Periodic position update (~every 0.5 s while playing).
    case tick(elapsed: TimeInterval)
}

/// Plays a `PlayQueue` through an `AudioPlayer`. All the UI reads state from here.
@Observable
@MainActor
public final class PlaybackEngine {
    public private(set) var queue = PlayQueue()
    public private(set) var isPlaying = false
    public private(set) var isBuffering = false
    public private(set) var elapsed: TimeInterval = 0

    public var currentTrack: Track? { queue.current }
    public var duration: TimeInterval { currentTrack?.duration ?? 0 }
    public var repeatMode: RepeatMode { queue.repeatMode }
    public var isShuffled: Bool { queue.isShuffled }
    /// Where the queue came from, for "Playing from …" (nil for a lone track).
    public var sourceTitle: String? { queue.sourceTitle }
    /// What plays after the current track, in order (Up Next).
    public var upNext: [QueueEntry] { queue.upcomingEntries }

    @ObservationIgnored private let player: any AudioPlayer
    @ObservationIgnored private let urlForTrack: (Track) -> URL?
    @ObservationIgnored private var observers: [(PlaybackEvent) -> Void] = []
    /// Tracks that failed in a row; stops skipping when the whole queue is unplayable.
    @ObservationIgnored private var consecutiveFailures = 0
    /// Set when every track failed: further failures are ignored until the user acts,
    /// so a paused, unplayable item can't restart the skipping loop.
    @ObservationIgnored private var gaveUp = false
    /// The entry the player has preloaded as next, so edits only swap it when it changes.
    @ObservationIgnored private var preloadedEntryID: UUID?

    public init(player: any AudioPlayer, urlForTrack: @escaping (Track) -> URL?) {
        self.player = player
        self.urlForTrack = urlForTrack
        player.delegate = self
    }

    public func addObserver(_ observer: @escaping (PlaybackEvent) -> Void) {
        observers.append(observer)
    }

    // MARK: Commands

    /// Starts `tracks` at `index` (the tapped track), optionally shuffled. `source` names the list
    /// ("Favorites", a playlist…) for "Playing from …" and Up Next.
    public func play(_ tracks: [Track], at index: Int? = nil, shuffled: Bool = false, from source: String? = nil) {
        resetFailures()
        let previous = currentTrack
        let previousElapsed = elapsed
        queue.start(tracks, at: index, shuffled: shuffled, from: source)
        loadCurrent(autoplay: true, previous: previous, previousElapsed: previousElapsed)
    }

    // MARK: Up Next

    /// Plays `tracks` right after the current one. With nothing playing, plays them now.
    public func playNext(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        guard currentTrack != nil else { return play(tracks) }
        queue.playNext(tracks)
        preloadIfChanged()
    }

    /// Adds `tracks` at the end of the queue. With nothing playing, plays them now.
    public func addToQueue(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        guard currentTrack != nil else { return play(tracks) }
        queue.addToQueue(tracks)
        preloadIfChanged()
    }

    /// Offsets are within `upNext`.
    public func moveUpNext(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        queue.moveUpcoming(fromOffsets: offsets, toOffset: destination)
        preloadIfChanged()
    }

    /// Offsets are within `upNext`.
    public func removeUpNext(atOffsets offsets: IndexSet) {
        queue.removeUpcoming(atOffsets: offsets)
        preloadIfChanged()
    }

    public func clearUpNext() {
        queue.clearUpcoming()
        preloadIfChanged()
    }

    /// Plays the entry at `offset` in `upNext`.
    public func jump(toUpNext offset: Int) {
        guard let position = queue.position else { return }
        jump(to: position + 1 + offset)
    }

    public func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    public func resume() {
        guard currentTrack != nil else { return }
        player.play()
    }

    public func pause() {
        player.pause()
    }

    public func next() {
        resetFailures()
        skipForward()
    }

    private func skipForward() {
        let previous = currentTrack
        let previousElapsed = elapsed
        if queue.next() != nil {
            loadCurrent(autoplay: true, previous: previous, previousElapsed: previousElapsed)
        } else {
            stopAtStartOfCurrent()
        }
    }

    public func previous() {
        resetFailures()
        let previous = currentTrack
        let previousElapsed = elapsed
        switch queue.previous(elapsed: elapsed) {
        case .restart: seek(to: 0)
        case .play: loadCurrent(autoplay: true, previous: previous, previousElapsed: previousElapsed)
        }
    }

    /// Plays the track at `index` in play order.
    public func jump(to index: Int) {
        resetFailures()
        let previous = currentTrack
        let previousElapsed = elapsed
        guard queue.jump(to: index) != nil else { return }
        loadCurrent(autoplay: true, previous: previous, previousElapsed: previousElapsed)
    }

    public func seek(to seconds: TimeInterval) {
        let target = min(max(0, seconds), duration)
        elapsed = target
        player.seek(to: target)
        emit(.seeked(to: target))
    }

    public func toggleShuffle() {
        queue.toggleShuffle()
        preloadNext()
    }

    public func cycleRepeat() {
        queue.cycleRepeat()
        preloadNext()
    }

    // MARK: Internals

    private func loadCurrent(autoplay: Bool, previous: Track?, previousElapsed: TimeInterval) {
        elapsed = 0
        if let track = currentTrack, let url = urlForTrack(track) {
            player.load(current: url, next: nextURL(), autoplay: autoplay)
        } else if currentTrack != nil {
            // No playable file for this track: treat it as a failure and move on.
            emit(.trackChanged(from: previous, previousElapsed: previousElapsed, to: currentTrack))
            playerDidFailCurrentItem()
            return
        } else {
            player.pause()
        }
        emit(.trackChanged(from: previous, previousElapsed: previousElapsed, to: currentTrack))
    }

    private func nextURL() -> URL? {
        let next = queue.upcoming(entries: 1).first
        preloadedEntryID = next?.id
        return next.flatMap { urlForTrack($0.track) }
    }

    private func preloadNext() {
        guard currentTrack != nil else { return }
        player.replaceNext(nextURL())
    }

    /// After an Up Next edit: swap the preloaded item only if what plays next changed, so gapless
    /// playback isn't disturbed by edits further down the queue.
    private func preloadIfChanged() {
        guard queue.upcoming(entries: 1).first?.id != preloadedEntryID else { return }
        preloadNext()
    }

    /// End of queue: stay on the last track, paused at the start, ready to play again.
    private func stopAtStartOfCurrent() {
        elapsed = 0
        if let track = currentTrack, let url = urlForTrack(track) {
            preloadedEntryID = nil
            player.load(current: url, next: nil, autoplay: false)
        }
        isPlaying = false
        emit(.playStateChanged(isPlaying: false))
    }

    private func resetFailures() {
        consecutiveFailures = 0
        gaveUp = false
    }

    private func emit(_ event: PlaybackEvent) {
        for observer in observers { observer(event) }
    }
}

extension PlaybackEngine: AudioPlayerDelegate {
    public func playerDidAdvanceToNext() {
        let previous = currentTrack
        let previousElapsed = elapsed
        queue.advanceAfterFinish()
        elapsed = 0
        emit(.trackChanged(from: previous, previousElapsed: previousElapsed, to: currentTrack))
        preloadNext()
    }

    public func playerDidFinishQueue() {
        let previous = currentTrack
        let previousElapsed = elapsed
        if queue.advanceAfterFinish() != nil {
            // Shouldn't happen (the next item was preloaded), but recover by loading it.
            loadCurrent(autoplay: true, previous: previous, previousElapsed: previousElapsed)
        } else {
            stopAtStartOfCurrent()
        }
    }

    public func playerDidUpdate(elapsed: TimeInterval) {
        self.elapsed = min(elapsed, max(duration, elapsed))
        emit(.tick(elapsed: elapsed))
    }

    public func playerDidChange(isPlaying: Bool, isBuffering: Bool) {
        self.isBuffering = isBuffering
        if isPlaying && !isBuffering { consecutiveFailures = 0 }  // audio is actually coming out
        guard isPlaying != self.isPlaying else { return }
        self.isPlaying = isPlaying
        emit(.playStateChanged(isPlaying: isPlaying))
    }

    public func playerDidFailCurrentItem() {
        guard !gaveUp else { return }
        consecutiveFailures += 1
        guard consecutiveFailures < max(queue.tracks.count, 1) else {
            gaveUp = true
            stopAtStartOfCurrent()
            return
        }
        skipForward()
    }
}
```

**STOP & COMMIT** ✅ `e0be244 feat(kit): editable play queue for Up Next`

---

## Step 2: iOS: Up Next sheet and queue menus

- [x] Files below. `NowPlayingView`: real "Playing from …", `UpNextCapsule` under the transport,
      `.sheet { UpNextSheet() }`. `MainView`: one `ToastCenter` in the environment + `toastHost`.
- [x] `TrackRow` and album rows: `QueueMenuItems` in the long-press menu; recently-added tiles too.
      `PlayShuffleButtons` gains `source` and a "…" menu. Every `engine.play` passes its source
      ("Favorites", "Recently added", "All tracks", playlist/album/artist title; none from Search).
- [x] `PreviewLibrary.swift`: `SilentPlayer`, `PlaybackEngine.preview()`, previews of the sheet and
      Now Playing (not rendered here: Xcode's active scheme was the TV app).
- [x] `scripts/build.sh all` passes.

#### `Sonido/UpNextSheet.swift`

```swift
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
```

#### `Shared/QueueMenuItems.swift`

```swift
import SonidoDesign
import SonidoKit
import SwiftUI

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
```

**STOP & COMMIT** ✅ `6732a2b feat(ios): Up Next sheet, queue menus and the real source`

---

## Step 3: tvOS: Up Next row and queue menus

- [x] `TVNowPlayingView`: real source, `fullScreen(_:)` (full layout + Up Next `TVShelf` below the
      fold), `upNextFocus` counts as input.
- [x] `tvFavoriteMenu` → `tvTrackMenu` (Play Next, Add to Queue, heart), replacing the inline
      heart-only menus in Search, Favorites and the artist screen. `TVMainView` hosts the toasts.
      Every TV `engine.play` passes its source; `TVPlayShuffleButtons` gains `source`.
- [x] `scripts/build.sh all` passes. Not checked on screen (TV simulator signed out).

**STOP & COMMIT** ✅ `a3ddc20 feat(tvos): Up Next row and queue menus`

---

## Step 4: Polish and docs

- [x] Accessibility in steps 2–3 (row positions "n of N", named actions, hints).
- [x] `docs/design.md` › Components: queue components; `docs/vision.md`: Up Next done, lyrics next.

**STOP & COMMIT** ✅ `docs(up-next): design notes and implementation record`
