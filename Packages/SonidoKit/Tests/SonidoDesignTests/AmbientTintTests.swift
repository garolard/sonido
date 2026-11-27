import CoreGraphics
import SonidoKit
import Testing
@testable import SonidoDesign

@MainActor
@Suite("Ambient tint")
struct AmbientTintTests {
    static func solid(_ hex: UInt32) -> CGImage {
        let c = RGBA(hex: hex)
        let context = CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }

    @Test func followsTheArtworkPalette() async {
        let image = Self.solid(0x6B2D5C)
        let tint = AmbientTint(store: PaletteStore { _ in image })
        tint.follow(path: "/thumb/9")
        await tint.settle()
        #expect(tint.palette == PaletteExtractor.extract(from: image))
        #expect(tint.palette != .fallback)
    }

    @Test func noArtworkGoesBackToFallback() async {
        let image = Self.solid(0x6B2D5C)
        let tint = AmbientTint(store: PaletteStore { _ in image })
        tint.follow(path: "/thumb/9")
        await tint.settle()
        tint.follow(path: nil)
        #expect(tint.palette == .fallback)
    }

    @Test func newTrackChangesTheShapes() {
        let tint = AmbientTint(store: nil)
        tint.follow(path: "/thumb/1", item: "a")
        #expect(tint.variation == 0)
        tint.follow(path: "/thumb/1", item: "a")
        #expect(tint.variation == 0)
        tint.follow(path: "/thumb/1", item: "b")  // same album art, next track
        #expect(tint.variation == 1)
        tint.follow(path: nil)
        #expect(tint.variation == 1)
    }
}
