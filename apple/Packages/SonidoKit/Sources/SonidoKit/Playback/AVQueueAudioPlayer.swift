import AVFoundation
import Foundation

/// `AudioPlayer` on two AVQueuePlayer "decks". Without a transition the next item waits in the
/// active deck's queue and follows without a gap. With one, it starts on the other deck
/// `overlap` seconds before the current item ends and the two cross-fade.
@MainActor
public final class AVQueueAudioPlayer: AudioPlayer {
    public weak var delegate: (any AudioPlayerDelegate)?

    private let decks = [AVQueuePlayer(), AVQueuePlayer()]
    private var activeIndex = 0
    private var active: AVQueuePlayer { decks[activeIndex] }
    private var standby: AVQueuePlayer { decks[1 - activeIndex] }

    private var currentItem: AVPlayerItem?
    /// In the active deck's queue (gapless), or not on a deck yet (`nextTransition` set): Plex
    /// answers 503 or drops the connection when an item left prerolled on a paused second player
    /// starts, so it goes on the standby deck only as the fade begins (it fades in from silence,
    /// so its start-up time isn't heard).
    private var nextItem: AVPlayerItem?
    private var nextTransition: TrackTransition?

    private struct Fade {
        let outgoing: AVQueuePlayer
        let outgoingItem: AVPlayerItem
        var start: TimeInterval?
        var duration: TimeInterval
        let timer: Timer
    }
    private var fade: Fade?
    /// A `replaceNext` that arrived during a fade (the standby deck is still fading out).
    private var pendingNext: (url: URL?, transition: TrackTransition?)?
    private var boundary: (deck: AVQueuePlayer, token: Any)?
    /// Playing or paused, as asked: a retried item resumes the same way.
    private var wantsToPlay = false
    /// The URL already retried once (see `itemDidFail`).
    private var retriedURL: URL?

    private var timeObservers: [Any] = []
    private var statusObservations: [NSKeyValueObservation] = []
    private var itemStatusObservation: NSKeyValueObservation?
    private var notificationTokens: [NSObjectProtocol] = []

    public init() {
        for deck in decks {
            deck.actionAtItemEnd = .advance
            timeObservers.append(
                deck.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) {
                    @Sendable [weak self, weak deck] time in
                    MainActor.assumeIsolated {
                        guard let self, deck === self.active else { return }
                        self.delegate?.playerDidUpdate(elapsed: time.seconds.isFinite ? time.seconds : 0)
                    }
                })
            // KVO can fire on any thread: the closure must be @Sendable (not main-actor isolated)
            // and hop to the main actor itself.
            statusObservations.append(
                deck.observe(\.timeControlStatus, options: [.initial, .new]) { @Sendable [weak self] _, _ in
                    Task { @MainActor in self?.reportStatus() }
                })
        }

        let center = NotificationCenter.default
        notificationTokens.append(
            center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) {
                @Sendable [weak self] note in
                let item = (note.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated { self?.itemDidEnd(item) }
            })
        notificationTokens.append(
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main) {
                @Sendable [weak self] note in
                let item = (note.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated { self?.itemDidFail(item) }
            })
    }

    isolated deinit {
        fade?.timer.invalidate()
        if let boundary { boundary.deck.removeTimeObserver(boundary.token) }
        for (deck, observer) in zip(decks, timeObservers) { deck.removeTimeObserver(observer) }
        notificationTokens.forEach(NotificationCenter.default.removeObserver)
    }

    public func load(current: URL, next: URL?, transition: TrackTransition?, autoplay: Bool) {
        pendingNext = nil
        finishFade()
        removeBoundary()
        standby.removeAllItems()
        active.removeAllItems()
        active.volume = 1
        let item = Self.item(for: current)
        currentItem = item
        observeStatus(of: item)
        active.insert(item, after: nil)
        nextItem = nil
        nextTransition = nil
        retriedURL = nil
        replaceNext(next, transition: transition)
        wantsToPlay = autoplay
        if autoplay { active.play() } else { active.pause() }
    }

    public func replaceNext(_ url: URL?, transition: TrackTransition?) {
        guard fade == nil else {
            pendingNext = (url, transition)
            return
        }
        removeBoundary()
        if let nextItem {
            if nextTransition == nil { active.remove(nextItem) }
        }
        nextItem = nil
        nextTransition = nil
        guard let url, let currentItem else { return }
        let item = Self.item(for: url)
        if let transition {
            nextItem = item
            nextTransition = transition
            scheduleCrossfade()
        } else if active.canInsert(item, after: currentItem) {
            active.insert(item, after: currentItem)
            nextItem = item
        }
    }

    /// Precise timing: VBR MP3s otherwise seek through their coarse Xing table (100 points), so the
    /// audio lands up to a second away from the reported time and synced lyrics drift after a seek.
    private static func item(for url: URL) -> AVPlayerItem {
        AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]))
    }

    /// Live tests run muted.
    var isMuted: Bool {
        get { active.isMuted }
        set { decks.forEach { $0.isMuted = newValue } }
    }

    public var currentTime: TimeInterval {
        let seconds = active.currentTime().seconds
        return seconds.isFinite ? max(0, seconds) : 0
    }

    public func play() {
        wantsToPlay = true
        active.play()
        scheduleCrossfade()  // paused past the crossfade point (seeked there): start it now
    }

    // shortcut: pausing mid-fade ends the fade (new track at full volume); resume it if users notice.
    public func pause() {
        wantsToPlay = false
        finishFade()
        active.pause()
    }

    public func seek(to seconds: TimeInterval) {
        finishFade()
        let target = max(0, seconds)
        active.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        scheduleCrossfade(from: target)
    }

    // MARK: Crossfade

    /// Arms the crossfade for the preloaded item, or starts it now if playback is already past
    /// its start (`from`: the position, when the player hasn't caught up with a seek yet).
    private func scheduleCrossfade(from position: TimeInterval? = nil) {
        removeBoundary()
        guard fade == nil, let transition = nextTransition, nextItem != nil, let currentItem,
            currentItem.status == .readyToPlay
        else { return }
        let duration = currentItem.duration.seconds
        guard duration.isFinite, duration > 0 else { return }
        let start = max(0, duration - transition.overlap)
        let now = position ?? currentTime
        if now >= start {
            // Only while playing: a paused player starts it from `play()`.
            if active.rate > 0 { beginCrossfade(over: min(transition.overlap, max(0, duration - now))) }
            return
        }
        let deck = active
        let token = deck.addBoundaryTimeObserver(
            forTimes: [NSValue(time: CMTime(seconds: start, preferredTimescale: 600))], queue: .main
        ) { @Sendable [weak self] in
            MainActor.assumeIsolated { self?.boundaryReached() }
        }
        boundary = (deck, token)
    }

    private func boundaryReached() {
        guard let transition = nextTransition, let duration = currentItem?.duration.seconds, duration.isFinite
        else { return }
        beginCrossfade(over: min(transition.overlap, max(0, duration - currentTime)))
    }

    private func removeBoundary() {
        guard let boundary else { return }
        boundary.deck.removeTimeObserver(boundary.token)
        self.boundary = nil
    }

    /// The standby deck takes over: it starts silent and rises while the old deck falls.
    private func beginCrossfade(over duration: TimeInterval) {
        guard fade == nil, let nextItem, nextTransition != nil, let outgoingItem = currentItem else { return }
        removeBoundary()
        let outgoing = active
        activeIndex = 1 - activeIndex
        currentItem = nextItem
        retriedURL = nil
        self.nextItem = nil
        nextTransition = nil
        observeStatus(of: nextItem)
        active.volume = 0
        active.insert(nextItem, after: nil)
        active.play()
        if duration > 0 {
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { @Sendable [weak self] _ in
                MainActor.assumeIsolated { self?.stepFade() }
            }
            RunLoop.main.add(timer, forMode: .common)
            fade = Fade(outgoing: outgoing, outgoingItem: outgoingItem, duration: duration, timer: timer)
        } else {
            Self.stop(outgoing)
            active.volume = 1
        }
        reportStatus()
        delegate?.playerDidAdvanceToNext(outgoingIsPlaying: fade != nil)
    }

    private func stepFade() {
        guard var fade else { return }
        guard let outgoingItem = fade.outgoing.currentItem else { return finishFade() }
        if fade.start == nil {
            guard active.timeControlStatus == .playing else { return }
            // Startup consumes some of the overlap; fade only over the audio that's left.
            let remaining = outgoingItem.duration.seconds - fade.outgoing.currentTime().seconds
            guard remaining.isFinite, remaining > 0 else { return finishFade() }
            fade.duration = min(fade.duration, remaining)
            fade.start = currentTime
            self.fade = fade
        }
        let progress = max(0, currentTime - (fade.start ?? currentTime)) / fade.duration
        guard progress < 1 else { return finishFade() }
        // Equal power: the sum of the two stays as loud as one track.
        fade.outgoing.volume = Float(cos(progress * .pi / 2))
        active.volume = Float(sin(progress * .pi / 2))
    }

    /// Ends a fade now: the old deck stops and empties, the new one plays at full volume.
    private func finishFade() {
        guard let fade else { return }
        fade.timer.invalidate()
        self.fade = nil
        let position =
            fade.outgoing.currentItem == nil
            ? fade.outgoingItem.duration.seconds : fade.outgoingItem.currentTime().seconds
        Self.stop(fade.outgoing)
        active.volume = 1
        delegate?.playerDidFinishOutgoingItem(elapsed: position.isFinite ? position : 0)
        if let pending = pendingNext {
            pendingNext = nil
            replaceNext(pending.url, transition: pending.transition)
        }
    }

    private static func stop(_ deck: AVQueuePlayer) {
        deck.pause()
        deck.removeAllItems()
    }

    // MARK: Events

    private func itemDidEnd(_ item: ObjectIdentifier?) {
        guard let currentItem, item == ObjectIdentifier(currentItem) else { return }
        if nextTransition != nil {
            // The crossfade point was missed (duration unknown): hand over without a fade.
            beginCrossfade(over: 0)
        } else if let nextItem {
            self.currentItem = nextItem
            retriedURL = nil
            self.nextItem = nil
            observeStatus(of: nextItem)
            delegate?.playerDidAdvanceToNext(outgoingIsPlaying: false)
        } else {
            self.currentItem = nil
            delegate?.playerDidFinishQueue()
        }
    }

    /// Retries once before giving up: Plex ends a client's stream sessions when it gets the
    /// previous track's "stopped" report, which can kill the next track's request just as it
    /// starts (seen in the server log at a cross-fade).
    private func itemDidFail(_ item: ObjectIdentifier?) {
        guard let currentItem, item == ObjectIdentifier(currentItem) else { return }
        guard let url = (currentItem.asset as? AVURLAsset)?.url, url != retriedURL else {
            delegate?.playerDidFailCurrentItem()
            return
        }
        retriedURL = url
        let position = currentItem.currentTime()
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))  // let Plex finish the report first
            self?.retry(currentItem, url: url, at: position)
        }
    }

    /// A fresh item for `url` replaces the failed one, where it was, on the same deck.
    private func retry(_ failed: AVPlayerItem, url: URL, at position: CMTime) {
        guard failed === currentItem else { return }
        let item = Self.item(for: url)
        currentItem = item
        observeStatus(of: item)
        active.removeAllItems()
        active.insert(item, after: nil)
        if let nextItem, nextTransition == nil {
            if active.canInsert(nextItem, after: item) {
                active.insert(nextItem, after: item)
            } else {
                self.nextItem = nil  // the engine's next replaceNext preloads it again
            }
        }
        if position.seconds.isFinite, position.seconds > 0 {
            active.seek(to: position, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        if wantsToPlay || fade != nil { active.play() }
    }

    private func itemDidBecomeReady(_ item: ObjectIdentifier) {
        guard let currentItem, item == ObjectIdentifier(currentItem) else { return }
        scheduleCrossfade()  // its duration is known now
    }

    private func observeStatus(of item: AVPlayerItem) {
        itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] item, _ in
            let status = item.status
            let id = ObjectIdentifier(item)
            Task { @MainActor in
                if status == .failed { self?.itemDidFail(id) }
                if status == .readyToPlay { self?.itemDidBecomeReady(id) }
            }
        }
    }

    private func reportStatus() {
        let status = active.timeControlStatus
        delegate?.playerDidChange(isPlaying: status != .paused, isBuffering: status == .waitingToPlayAtSpecifiedRate)
    }
}
