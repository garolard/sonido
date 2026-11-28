import Foundation
import Testing

@testable import SonidoKit

@Suite("App settings")
@MainActor
struct AppSettingsTests {
    private func freshDefaults() -> UserDefaults {
        let name = "AppSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func defaultsAreWifiOnlyAndLRCLIBOn() {
        let settings = AppSettings(defaults: freshDefaults())
        #expect(settings.downloadsOverCellular == false)
        #expect(settings.lrclibEnabled == true)
    }

    @Test func changesSurviveARelaunch() {
        let defaults = freshDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.downloadsOverCellular = true
        settings.lrclibEnabled = false

        let relaunched = AppSettings(defaults: defaults)
        #expect(relaunched.downloadsOverCellular == true)
        #expect(relaunched.lrclibEnabled == false)
    }
}
