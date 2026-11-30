import Foundation

@testable import SonidoKit

/// Records what the engine asks the player to do; tests drive "the track ended" etc. by hand.
@MainActor
final class FakeAudioPlayer: AudioPlayer {
    weak var delegate: (any AudioPlayerDelegate)?

    enum Call: Equatable {
        case load(current: String, next: String?, autoplay: Bool)
        case replaceNext(String?)
        case play, pause
        case seek(TimeInterval)
    }

    private(set) var calls: [Call] = []
    var currentTime: TimeInterval = 0
    var onSeek: (() -> Void)?
    private(set) var current: String?
    private(set) var next: String?
    /// How the preloaded item takes over, as last given.
    private(set) var transition: TrackTransition?

    func load(current: URL, next: URL?, transition: TrackTransition?, autoplay: Bool) {
        self.current = current.lastPathComponent
        self.next = next?.lastPathComponent
        self.transition = transition
        calls.append(.load(current: current.lastPathComponent, next: next?.lastPathComponent, autoplay: autoplay))
    }

    func replaceNext(_ url: URL?, transition: TrackTransition?) {
        next = url?.lastPathComponent
        self.transition = transition
        calls.append(.replaceNext(url?.lastPathComponent))
    }

    func play() { calls.append(.play) }
    func pause() { calls.append(.pause) }
    func seek(to seconds: TimeInterval) {
        calls.append(.seek(seconds))
        onSeek?()
    }

    func clearCalls() { calls = [] }

    // MARK: Simulated player behaviour

    /// The current item played to the end; mimics AVQueuePlayer moving to the preloaded item.
    func finishCurrentItem(outgoingIsPlaying: Bool = false) {
        if let next {
            current = next
            self.next = nil
            delegate?.playerDidAdvanceToNext(outgoingIsPlaying: outgoingIsPlaying)
        } else {
            current = nil
            delegate?.playerDidFinishQueue()
        }
    }
}
