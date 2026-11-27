import CoreText
import Foundation

/// PostScript names of the bundled fonts. Both files are variable fonts; these are their
/// named instances, which CoreText resolves by name once the file is registered.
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

    /// Whether both font files were found in the bundle.
    static var isRegistered: Bool { registered }

    private static let registered: Bool = {
        let urls = ["Syne", "Inter"].compactMap { name in
            Bundle.module.url(forResource: name, withExtension: "ttf")
                ?? Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
        }
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return urls.count == 2
    }()
}
