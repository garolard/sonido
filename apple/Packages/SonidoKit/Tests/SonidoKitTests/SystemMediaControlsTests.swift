import Foundation
import MediaPlayer
import Testing

@testable import SonidoKit

@MainActor
@Suite(.serialized)
struct SystemMediaControlsTests {
    @Test func stoppedSessionCannotReplaceTheNewSessionsNowPlayingInfo() {
        let old = PlaybackEngine(player: FakeAudioPlayer()) { _ in URL(string: "https://example.test/old") }
        var controls: SystemMediaControls? = SystemMediaControls(engine: old)
        old.play([PlayQueueTests.tracks[0]])
        #expect(
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyExternalContentIdentifier]
                as? String == "0")
        controls?.stop()
        #expect(MPNowPlayingInfoCenter.default().nowPlayingInfo == nil)

        let current = PlaybackEngine(player: FakeAudioPlayer()) { _ in URL(string: "https://example.test/new") }
        let currentControls = SystemMediaControls(engine: current)
        defer { currentControls.stop() }
        current.play([PlayQueueTests.tracks[1]])
        old.seek(to: 20)
        controls?.stop()
        controls = nil
        #expect(
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyExternalContentIdentifier]
                as? String == "1")
    }
}
