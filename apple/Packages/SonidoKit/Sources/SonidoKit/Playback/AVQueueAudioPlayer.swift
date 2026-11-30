import AVFoundation
import Foundation

/// `AudioPlayer` on top of AVQueuePlayer, which plays the preloaded next item without a gap.
@MainActor
public final class AVQueueAudioPlayer: AudioPlayer {
    public weak var delegate: (any AudioPlayerDelegate)?

    private let player = AVQueuePlayer()
    private var currentItem: AVPlayerItem?
    private var nextItem: AVPlayerItem?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var notificationTokens: [NSObjectProtocol] = []

    public init() {
        player.actionAtItemEnd = .advance

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { @Sendable [weak self] time in
            MainActor.assumeIsolated { self?.delegate?.playerDidUpdate(elapsed: time.seconds.isFinite ? time.seconds : 0) }
        }

        // KVO can fire on any thread: the closure must be @Sendable (not main-actor isolated)
        // and hop to the main actor itself.
        statusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.reportStatus() }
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
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        notificationTokens.forEach(NotificationCenter.default.removeObserver)
    }

    public func load(current: URL, next: URL?, transition: TrackTransition?, autoplay: Bool) {
        player.removeAllItems()
        let item = Self.item(for: current)
        currentItem = item
        observeStatus(of: item)
        player.insert(item, after: nil)
        nextItem = nil
        replaceNext(next, transition: transition)
        if autoplay { player.play() } else { player.pause() }
    }

    public func replaceNext(_ url: URL?, transition: TrackTransition?) {
        if let nextItem { player.remove(nextItem) }
        nextItem = nil
        guard let url, let currentItem else { return }
        let item = Self.item(for: url)
        if player.canInsert(item, after: currentItem) {
            player.insert(item, after: currentItem)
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
        get { player.isMuted }
        set { player.isMuted = newValue }
    }

    public var currentTime: TimeInterval {
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(0, seconds) : 0
    }

    public func play() { player.play() }
    public func pause() { player.pause() }

    public func seek(to seconds: TimeInterval) {
        player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func itemDidEnd(_ item: ObjectIdentifier?) {
        guard let currentItem, item == ObjectIdentifier(currentItem) else { return }
        if let nextItem {
            self.currentItem = nextItem
            self.nextItem = nil
            observeStatus(of: nextItem)
            delegate?.playerDidAdvanceToNext()
        } else {
            self.currentItem = nil
            delegate?.playerDidFinishQueue()
        }
    }

    private func itemDidFail(_ item: ObjectIdentifier?) {
        guard let currentItem, item == ObjectIdentifier(currentItem) else { return }
        delegate?.playerDidFailCurrentItem()
    }

    private func observeStatus(of item: AVPlayerItem) {
        itemStatusObservation = item.observe(\.status, options: [.new]) { @Sendable [weak self] item, _ in
            let failed = item.status == .failed
            let id = ObjectIdentifier(item)
            Task { @MainActor in if failed { self?.itemDidFail(id) } }
        }
    }

    private func reportStatus() {
        let status = player.timeControlStatus
        delegate?.playerDidChange(isPlaying: status != .paused, isBuffering: status == .waitingToPlayAtSpecifiedRate)
    }
}
