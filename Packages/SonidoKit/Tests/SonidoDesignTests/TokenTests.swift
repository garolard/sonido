import Testing
@testable import SonidoDesign

@Suite("Design tokens")
struct TokenTests {
    @Test func spacingIsOnTheFourPointGrid() {
        for value in Spacing.scale {
            #expect(value.truncatingRemainder(dividingBy: 4) == 0, "\(value) is off-grid")
        }
    }

    /// Four sizes on iOS (and macOS, where `swift test` runs); tvOS adds the hero and ambient sizes.
    @Test func typeScaleMatchesThePlatform() {
        let sizes = Set(SonidoTextStyle.allCases.map(\.size))
        #if os(tvOS)
        #expect(sizes == [84, 72, 36, 28, 22, 18])
        #else
        #expect(sizes == [32, 17, 15, 13])
        #endif
    }

    @Test func onlyDisplayStylesAreTracked() {
        #expect(SonidoTextStyle.display.tracking < 0)
        #expect(SonidoTextStyle.body.tracking == 0)
    }
}
