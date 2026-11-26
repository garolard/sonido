#if os(iOS) || os(tvOS)
    import AVFoundation
    import Foundation

    /// Background audio: the `.playback` session, interruptions (calls, Siri) and route changes
    /// (unplugging headphones pauses, like every music app).
    @MainActor
    public final class AudioSessionController {
        private let engine: PlaybackEngine
        private var tokens: [NSObjectProtocol] = []

        public init(engine: PlaybackEngine) {
            self.engine = engine
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, policy: .longFormAudio)

            engine.addObserver { event in
                // setActive does IPC; keep it off the main thread.
                if case .playStateChanged(true) = event {
                    Task.detached { try? AVAudioSession.sharedInstance().setActive(true) }
                }
            }

            let center = NotificationCenter.default
            // iOS/tvOS 27 interruption API: the session going inactive means another app
            // (a call, Siri, an alarm) took the audio; the system then recommends whether to resume.
            tokens.append(
                center.addObserver(forName: AVAudioSession.didBecomeInactiveNotification, object: session, queue: .main) {
                    @Sendable [weak self] _ in
                    MainActor.assumeIsolated { self?.engine.pause() }
                })
            tokens.append(
                center.addObserver(
                    forName: AVAudioSession.resumptionRecommendationNotification, object: session, queue: .main
                ) { @Sendable [weak self] note in
                    let context = note.userInfo?[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext
                    let shouldResume = context?.recommendation == .shouldResume
                    MainActor.assumeIsolated { if shouldResume { self?.engine.resume() } }
                })
            tokens.append(
                center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) {
                    @Sendable [weak self] note in
                    let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                        .flatMap(AVAudioSession.RouteChangeReason.init)
                    MainActor.assumeIsolated {
                        if reason == .oldDeviceUnavailable { self?.engine.pause() }
                    }
                })
        }

        isolated deinit {
            tokens.forEach(NotificationCenter.default.removeObserver)
        }
    }
#endif
