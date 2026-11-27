import CoreText
import Foundation
import Testing
@testable import SonidoDesign

@Suite("Bundled fonts")
struct FontRegistryTests {
    init() { FontRegistry.registerBundledFonts() }

    @Test func bothFontFilesAreInTheBundle() {
        #expect(FontRegistry.isRegistered)
    }

    @Test(arguments: [
        (FontName.display, "Syne", 800.0),
        (FontName.regular, "Inter", 400.0),
        (FontName.semibold, "Inter", 600.0),
    ])
    func namedInstanceResolves(name: String, family: String, weight: Double) {
        let font = CTFontCreateWithName(name as CFString, 17, nil)
        #expect(CTFontCopyFamilyName(font) as String == family)
        #expect(Self.weightAxis(of: font) == weight)
    }

    /// The `wght` variation value; instances at the default weight (400) don't report it.
    static func weightAxis(of font: CTFont) -> Double {
        let wght = 0x7767_6874  // 'wght'
        guard let variation = CTFontCopyVariation(font) as? [AnyHashable: Any] else { return 400 }
        for (key, value) in variation {
            let tag = (key.base as? NSNumber)?.intValue ?? (key.base as? Int)
            if tag == wght { return (value as? NSNumber)?.doubleValue ?? 400 }
        }
        return 400
    }
}
