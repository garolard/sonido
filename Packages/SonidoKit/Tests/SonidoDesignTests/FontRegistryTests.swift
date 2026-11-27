import CoreText
import Foundation
import Testing
@testable import SonidoDesign

@Suite("Bundled fonts")
struct FontRegistryTests {
    init() { FontRegistry.registerBundledFonts() }

    @Test func everyFontFileIsInTheBundle() {
        #expect(FontRegistry.isRegistered)
    }

    @Test(arguments: [
        (FontName.display, "Syne", 800.0),
        (FontName.regular, "Inter", 400.0),
        (FontName.semibold, "Inter", 600.0),
    ])
    func namedInstanceResolves(name: String, family: String, weight: Double) {
        let font = CTFontCreateWithName(name as CFString, 17, nil)
        // The exact PostScript name proves CoreText didn't fall back to another font.
        #expect(CTFontCopyPostScriptName(font) as String == name)
        #expect(CTFontCopyFamilyName(font) as String == family)
        #expect(Self.weight(of: font) == weight)
    }

    /// Weight from the variable `wght` axis (Syne) or the OS/2 table's weight class (static Inter).
    static func weight(of font: CTFont) -> Double {
        let wght = 0x7767_6874  // 'wght'
        if let variation = CTFontCopyVariation(font) as? [AnyHashable: Any] {
            for (key, value) in variation {
                let tag = (key.base as? NSNumber)?.intValue ?? (key.base as? Int)
                if tag == wght, let number = value as? NSNumber { return number.doubleValue }
            }
        }
        guard let os2 = CTFontCopyTable(font, CTFontTableTag(kCTFontTableOS2), []) as Data?, os2.count >= 6
        else { return 400 }
        return Double(UInt16(os2[4]) << 8 | UInt16(os2[5]))  // usWeightClass
    }
}
