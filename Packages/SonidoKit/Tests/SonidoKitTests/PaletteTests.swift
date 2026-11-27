import CoreGraphics
import Foundation
import Testing
@testable import SonidoKit

/// Synthetic artwork: horizontal bands of solid colour, each taking a share of the height.
enum TestArtwork {
    static func bands(_ bands: [(UInt32, Double)], side: Int = 64) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        var y = 0.0
        for (hex, share) in bands {
            let c = RGBA(hex: hex)
            context.setFillColor(CGColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1))
            let height = share * Double(side)
            context.fill(CGRect(x: 0, y: y, width: Double(side), height: height))
            y += height
        }
        return context.makeImage()!
    }

    static func solid(_ hex: UInt32) -> CGImage { bands([(hex, 1)]) }
}

@Suite("Ambient palette")
struct PaletteTests {
    static let teal: UInt32 = 0x0F6E68
    static let peach: UInt32 = 0xF2B8A0

    static func isFinite(_ c: RGBA) -> Bool {
        [c.red, c.green, c.blue].allSatisfy { $0.isFinite && (0...1).contains($0) }
    }

    static func allFinite(_ p: AmbientPalette) -> Bool {
        [p.ground, p.primary.color, p.secondary.color, p.deep.color].allSatisfy(isFinite)
    }

    @Test func okLabRoundTrips() {
        for hex: UInt32 in [0x000000, 0xFFFFFF, 0x0F6E68, 0xFF8FA3, 0xE8C547, 0x1B2A4A] {
            let color = RGBA(hex: hex)
            let back = OKLab(color).rgba
            #expect(abs(back.red - color.red) < 1e-6)
            #expect(abs(back.green - color.green) < 1e-6)
            #expect(abs(back.blue - color.blue) < 1e-6)
        }
    }

    @Test func contrastMatchesWCAG() {
        let ratio = RGBA(hex: 0xFFFFFF).contrast(with: RGBA(hex: 0x000000))
        #expect(abs(ratio - 21) < 0.01)
    }

    @Test func fallbackIsReadable() {
        #expect(AmbientPalette.fallback.passesContrast)
    }

    @Test func solidCoverBecomesTheDominantColour() {
        let palette = PaletteExtractor.extract(from: TestArtwork.solid(Self.teal))
        #expect(OKLab(palette.primary.color).distance(to: OKLab(RGBA(hex: Self.teal))) < 0.03)
        #expect(palette.passesContrast)
    }

    @Test func twoToneCoverPicksBothColours() {
        let palette = PaletteExtractor.extract(from: TestArtwork.bands([(Self.teal, 0.7), (Self.peach, 0.3)]))
        #expect(OKLab(palette.primary.color).distance(to: OKLab(RGBA(hex: Self.teal))) < 0.05)
        #expect(OKLab(palette.secondary.color).distance(to: OKLab(RGBA(hex: Self.peach))) < 0.08)
    }

    @Test func blackAndWhiteCoverStaysDarkAndFinite() {
        let palette = PaletteExtractor.extract(from: TestArtwork.bands([(0x000000, 0.5), (0xFFFFFF, 0.5)]))
        #expect(Self.allFinite(palette))
        #expect(palette.ground.luminance < 0.03)
        #expect(palette.passesContrast)
    }

    @Test func brightCoverIsDarkenedUntilReadable() {
        let palette = PaletteExtractor.extract(from: TestArtwork.solid(0xFFE14D))
        #expect(palette.passesContrast)
        #expect(AmbientPalette.textPrimary.contrast(with: palette.lightestPoint) >= 4.5)
    }

    @Test func extractionIsDeterministic() {
        let image = TestArtwork.bands([(Self.teal, 0.5), (Self.peach, 0.3), (0x1B2A4A, 0.2)])
        #expect(PaletteExtractor.extract(from: image) == PaletteExtractor.extract(from: image))
    }

    @Test func realArtworkGivesAReadablePalette() throws {
        let data = try Fixture.data("artwork-120", extension: "jpg")
        let image = try #require(ArtworkLoader.decode(data))
        let palette = PaletteExtractor.extract(from: image)
        #expect(Self.allFinite(palette))
        #expect(palette.passesContrast)
    }
}

/// Counts how often the store asks for artwork.
actor ImageRequests {
    private(set) var count = 0
    func record() { count += 1 }
}

@Suite("Palette store")
struct PaletteStoreTests {
    @Test func concurrentRequestsShareOneExtraction() async {
        let requests = ImageRequests()
        let image = TestArtwork.solid(0x0F6E68)
        let store = PaletteStore { _ in
            await requests.record()
            try? await Task.sleep(for: .milliseconds(50))
            return image
        }
        async let a = store.palette(for: "/thumb/1")
        async let b = store.palette(for: "/thumb/1")
        async let c = store.palette(for: "/thumb/1")
        let palettes = await [a, b, c]
        #expect(Set(palettes).count == 1)
        #expect(await requests.count == 1)

        _ = await store.palette(for: "/thumb/1")
        #expect(await requests.count == 1)  // cached
    }

    @Test func noPathMeansFallback() async {
        let store = PaletteStore { _ in nil }
        #expect(await store.palette(for: nil) == .fallback)
    }

    @Test func failedArtworkIsRetried() async {
        let requests = ImageRequests()
        let store = PaletteStore { _ in
            await requests.record()
            return nil
        }
        #expect(await store.palette(for: "/thumb/2") == .fallback)
        #expect(await store.palette(for: "/thumb/2") == .fallback)
        #expect(await requests.count == 2)
    }
}
