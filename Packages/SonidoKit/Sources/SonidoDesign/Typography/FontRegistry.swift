import CoreText
import Foundation

/// PostScript names of the bundled fonts. Syne is a variable font (its ExtraBold named
/// instance resolves by name on every platform); Inter ships as static Regular and SemiBold
/// files because iOS doesn't resolve the variable font's SemiBold instance by name.
enum FontName {
    static let display = "Syne-ExtraBold"
    static let regular = "Inter-Regular"
    static let semibold = "Inter-SemiBold"
}

/// Makes the bundled Syne and Inter fonts available to the process. `UIAppFonts` can't see
/// fonts inside a package bundle, so each app calls this once at launch.
public enum FontRegistry {
    /// Safe to call more than once; registration happens the first time.
    public static func registerBundledFonts() {
        _ = registered
    }

    /// Whether every font file was found in the bundle.
    static var isRegistered: Bool { registered }

    private static let registered: Bool = {
        let urls = files.compactMap { name in
            Bundle.module.url(forResource: name, withExtension: "ttf")
                ?? Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
        }
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return urls.count == files.count
    }()

    private static let files = ["Syne", "Inter-Regular", "Inter-SemiBold"]
}
