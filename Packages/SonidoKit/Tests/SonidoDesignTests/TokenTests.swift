import Testing
@testable import SonidoDesign

@Suite("Design tokens")
struct TokenTests {
    @Test func spacingIsOnTheFourPointGrid() {
        for value in Spacing.scale {
            #expect(value.truncatingRemainder(dividingBy: 4) == 0, "\(value) is off-grid")
        }
    }

    /// `swift test` runs on macOS, which uses the iOS scale.
    @Test func phoneTypeScaleHasFourSizes() {
        let sizes = Set(SonidoTextStyle.allCases.map(\.size))
        #expect(sizes == [32, 17, 15, 13])
    }

    @Test func onlyDisplayStylesAreTracked() {
        #expect(SonidoTextStyle.display.tracking < 0)
        #expect(SonidoTextStyle.body.tracking == 0)
    }
}
