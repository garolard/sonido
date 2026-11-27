# Implementation: design-system

Generated from `plans/design-system/plan.md`. Follow the steps in order. Every `#### \`path\``
heading is followed by the **complete** file content (new file or full replacement). Edits to
existing files that aren't full replacements are described inline. Stop at every
**STOP & COMMIT**.

Notes found while generating (they differ slightly from the plan):
- Fonts: Syne ships as the variable TTF (its `Syne-ExtraBold` named instance resolves by name
  everywhere). Inter ships as **static** `Inter-Regular.ttf` + `Inter-SemiBold.ttf` from the
  rsms/inter v4.1 release: on iOS the variable Inter's SemiBold instance doesn't resolve by name
  (found in step 5 by running the font tests on the iOS simulator; macOS resolved it).
- k-means is seeded by lightness quantiles rather than k-means++ with a seed: it's
  deterministic with no RNG.
- `FavoritesStore` gains `favoriteCount` (step 5) for the "Favorite #N" toast, because `tracks`
  doesn't change when you heart something.
- The iOS mini player lives in the system tab accessory, so it uses a 40 pt ring (`Sizes.miniRing`)
  instead of the 72 pt floating capsule from the mockups.
- `Spacing.tileGap = 40` (tvOS tile gap from the spec) is added to the tokens.

---

## Step 1: Package target, fonts and wiring

- [x] Replace `Packages/SonidoKit/Package.swift` (below).
- [x] Copy the fonts and licences (downloaded from google/fonts `main`) into
      `Packages/SonidoKit/Sources/SonidoDesign/Fonts/`: `Syne.ttf` (from google/fonts
      `ofl/syne/Syne[wght].ttf`), `Inter-Regular.ttf` + `Inter-SemiBold.ttf` (rsms/inter v4.1
      release, `extras/ttf/`), `Syne-OFL.txt`, `Inter-OFL.txt`.
- [x] Add `FontRegistry.swift` and `FontRegistryTests.swift` (below).
- [x] `Sonido.xcodeproj/project.xcproj`: in **both** targets' `package-product-members`, add
      `{ "product-name": "SonidoDesign", "build-phase": { "build-phase": "frameworks" } }` after the
      SonidoKit entry. Run `xcrun xcprojformatter --update Sonido.xcodeproj` and check that both
      entries survived.
- [x] `Sonido/SonidoApp.swift` and `SonidoTV/SonidoTVApp.swift`: `import SonidoDesign` and add
      `init() { FontRegistry.registerBundledFonts() }`.
- [x] `CLAUDE.md`: in the Layout table, change the SonidoKit row to mention both targets. Under
      Architecture rules, add the SonidoDesign rule. In the design section, replace "values in
      SonidoKit, no SwiftUI there" with the new split (text below).
- [x] `docs/design.md` › "Where it lives": replace with the final split (text below).
- [x] `scripts/test.sh` passes, and so does `scripts/build.sh all`.

#### `Packages/SonidoKit/Package.swift`
```swift
// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SonidoKit",
    platforms: [
        .iOS("27.0"),
        .tvOS("27.0"),
        .macOS("27.0"), // lets `swift test` run natively on the Mac, no simulator
    ],
    products: [
        .library(name: "SonidoKit", targets: ["SonidoKit"]),
        .library(name: "SonidoDesign", targets: ["SonidoDesign"]),
    ],
    targets: [
        .target(name: "SonidoKit"),
        // SwiftUI design system ("Ambient", docs/design.md). No UIKit: it must build on macOS.
        .target(
            name: "SonidoDesign",
            dependencies: ["SonidoKit"],
            resources: [.process("Fonts")]
        ),
        .testTarget(
            name: "SonidoKitTests",
            dependencies: ["SonidoKit"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "SonidoDesignTests",
            dependencies: ["SonidoDesign"]
        ),
    ]
)
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Typography/FontRegistry.swift`
```swift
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
```

#### `Packages/SonidoKit/Tests/SonidoDesignTests/FontRegistryTests.swift`
```swift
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
```

**CLAUDE.md edits**

Layout table: replace the SonidoKit row with
```
| `Packages/SonidoKit/` | Local Swift package. `SonidoKit` target: Plex client, models, playback, cache, palette extraction; all logic lives here. `SonidoDesign` target: the SwiftUI design system (tokens, fonts, components). |
```
Architecture rules: after the "SonidoKit is UI-free" bullet add
```
- **SonidoDesign** is the shared SwiftUI design system: tokens, fonts, `AmbientBackground` and
  components. SwiftUI only, no UIKit (it builds on macOS), no app state or Plex calls.
```
Design language section: replace the last bullet's "use the design tokens (values in SonidoKit, no
SwiftUI there)" with "use the tokens and components from `SonidoDesign`".

**docs/design.md › Where it lives**: replace the section body with
```
- **SonidoKit (UI-free):** `RGBA`, OKLab maths, contrast, `AmbientPalette` and its extraction
  from artwork (CoreGraphics), `PaletteStore` (cache).
- **SonidoDesign (SwiftUI, no UIKit):** fonts and their registration, every token
  (`SonidoColor`, `Font.sonido`, `Spacing`, `Radius`, `Sizes`, `Elevation`, `Motion`),
  `AmbientTint`, `AmbientBackground` and the components. Both apps link it.
- **App targets:** screens only, built from SonidoDesign. Platform-only pieces (`TVFocusTile`,
  the AirPlay picker) stay in their app target.
```

**STOP & COMMIT**: `feat(design): SonidoDesign target with bundled Syne and Inter`

---

## Step 2: Tokens (SonidoDesign)

- [x] Add the five token files and `TokenTests.swift` (below).
- [x] `scripts/test.sh` passes.

#### `Packages/SonidoKit/Sources/SonidoDesign/Tokens/SonidoColor.swift`
```swift
import SwiftUI

/// Fixed colour tokens (`docs/design.md` › Colour). Room colours come from `AmbientPalette`.
public enum SonidoColor {
    public static let textPrimary = Color(hex: 0xF3F7F8)
    /// Opacities rather than greys, so secondary text picks up the room's tint.
    public static let textSecondary = textPrimary.opacity(0.85)
    public static let textTertiary = textPrimary.opacity(0.68)
    public static let fillSubtle = textPrimary.opacity(0.12)
    public static let fillSelected = textPrimary.opacity(0.16)
    public static let hairline = Color.white.opacity(0.12)
    /// The only accent. Favorites only.
    public static let heart = Color(hex: 0xFF8FA3)
    public static let heartSoftFill = heart.opacity(0.18)
    public static let heartSoftText = Color(hex: 0xFFC2CD)
    public static let heartOnLight = Color(hex: 0xD6336C)
    public static let toastSurface = textPrimary.opacity(0.94)
    public static let groundFallback = Color(hex: 0x0D1B24)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Tokens/Typography.swift`
```swift
import SwiftUI

/// The type scale (`docs/design.md` › Typography). Display styles are Syne ExtraBold, the
/// rest Inter. Sizes follow Dynamic Type via `relativeTo`.
public enum SonidoTextStyle: Sendable, CaseIterable {
    case display
    /// tvOS browse hero (72). Same as `display` on iOS.
    case displayHero
    /// tvOS ambient mode title (36). Same as `title` on iOS.
    case ambientTitle
    case title
    case body
    case caption
}

public enum SonidoTextWeight: Sendable {
    case regular
    case semibold
}

extension SonidoTextStyle {
    /// Point size on the current platform. The only platform switch in the type scale.
    public var size: CGFloat {
        #if os(tvOS)
        switch self {
        case .display: 84
        case .displayHero: 72
        case .ambientTitle: 36
        case .title: 28
        case .body: 22
        case .caption: 18
        }
        #else
        switch self {
        case .display, .displayHero: 32
        case .ambientTitle, .title: 17
        case .body: 15
        case .caption: 13
        }
        #endif
    }

    var isDisplay: Bool {
        switch self {
        case .display, .displayHero, .ambientTitle: true
        case .title, .body, .caption: false
        }
    }

    var relativeTo: Font.TextStyle {
        switch self {
        case .display, .displayHero, .ambientTitle: .largeTitle
        case .title: .headline
        case .body: .subheadline
        case .caption: .footnote
        }
    }

    /// −2% tracking for Syne, none for Inter.
    var tracking: CGFloat { isDisplay ? -0.02 * size : 0 }
}

extension Font {
    /// A Sonido font. Display styles ignore `weight` (always Syne ExtraBold).
    public static func sonido(_ style: SonidoTextStyle, _ weight: SonidoTextWeight = .regular) -> Font {
        let name =
            style.isDisplay
            ? FontName.display
            : (weight == .semibold ? FontName.semibold : FontName.regular)
        return .custom(name, size: style.size, relativeTo: style.relativeTo)
    }
}

extension View {
    /// Font plus the style's tracking. Prefer this over `.font(.sonido(…))` for text.
    public func sonidoText(_ style: SonidoTextStyle, _ weight: SonidoTextWeight = .regular) -> some View {
        font(.sonido(style, weight)).tracking(style.tracking)
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Tokens/Layout.swift`
```swift
import CoreGraphics

/// 8-point grid (`docs/design.md` › Spacing).
public enum Spacing {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 24
    public static let xl: CGFloat = 32
    public static let xxl: CGFloat = 48
    public static let xxxl: CGFloat = 64
    public static let huge: CGFloat = 80
    /// Gap between tvOS browse tiles.
    public static let tileGap: CGFloat = 40

    #if os(tvOS)
    public static let screen: CGFloat = 80
    public static let screenTop: CGFloat = 48
    #else
    public static let screen: CGFloat = 24
    public static let screenTop: CGFloat = 16
    #endif

    static let scale: [CGFloat] = [xxs, xs, sm, md, lg, xl, xxl, xxxl, huge, tileGap, screen, screenTop]
}

/// Corner radii (`docs/design.md` › Shape). Playing artwork is a circle, not a radius.
public enum Radius {
    public static let artRow: CGFloat = 12
    #if os(tvOS)
    public static let artTile: CGFloat = 28
    #else
    public static let artTile: CGFloat = 24
    #endif
    public static let card: CGFloat = 24
    public static let sheet: CGFloat = 32
}

/// Component sizes (`docs/design.md` › Sizes).
public enum Sizes {
    public static let tapTarget: CGFloat = 44
    public static let row: CGFloat = 64
    public static let rowArt: CGFloat = 48
    public static let iconButton: CGFloat = 48
    public static let transport: CGFloat = 56
    public static let play: CGFloat = 72
    public static let capsule: CGFloat = 48
    public static let capsuleLarge: CGFloat = 56
    public static let chip: CGFloat = 32
    /// Mini player artwork + ring inside the system tab accessory.
    public static let miniRing: CGFloat = 40
    public static let tile: CGFloat = 180
    public static let tileFocused: CGFloat = 220

    #if os(tvOS)
    public static let nowPlayingArt: CGFloat = 380
    public static let nowPlayingRing: CGFloat = 440
    public static let ringWidth: CGFloat = 5
    public static let spindle: CGFloat = 40
    #else
    public static let nowPlayingArt: CGFloat = 272
    public static let nowPlayingRing: CGFloat = 320
    public static let ringWidth: CGFloat = 4
    public static let spindle: CGFloat = 28
    #endif
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Tokens/Elevation.swift`
```swift
import SwiftUI

/// Tinted shadows and glows (`docs/design.md` › Elevation). Never black: pass the palette's
/// `shadowColor` (or `accentColor` for glows).
public enum Elevation: Sendable {
    case art
    case float
    case glowPrimary
    case glowHeart

    var radius: CGFloat {
        switch self {
        case .art: 32
        case .float: 20
        case .glowPrimary: 14
        case .glowHeart: 24
        }
    }

    var y: CGFloat {
        switch self {
        case .art: 32
        case .float: 16
        case .glowPrimary: 10
        case .glowHeart: 0
        }
    }

    var opacity: Double {
        switch self {
        case .art: 0.55
        case .float: 0.6
        case .glowPrimary: 0.45
        case .glowHeart: 0.55
        }
    }
}

extension View {
    public func sonidoShadow(_ elevation: Elevation, tint: Color) -> some View {
        shadow(color: tint.opacity(elevation.opacity), radius: elevation.radius, y: elevation.y)
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Tokens/Motion.swift`
```swift
import SwiftUI

/// Timing tokens (`docs/design.md` › Motion).
public enum Motion {
    /// Palette crossfade when the track changes.
    public static let tint = Animation.easeInOut(duration: 1.2)
    /// tvOS: palette follows the focused tile.
    public static let focusTint = Animation.easeInOut(duration: 0.6)
    /// tvOS ambient mode chrome fade.
    public static let chromeFade = Animation.easeInOut(duration: 0.8)
    public static let press = Animation.spring(duration: 0.2)
    public static let focus = Animation.spring(duration: 0.3)
    /// Heart pop.
    public static let heartSpring = Spring(response: 0.35, dampingRatio: 0.5)
    /// Ring glows pink this long after hearting.
    public static let celebration: Duration = .milliseconds(1500)
    public static let toastDuration: Duration = .seconds(3)
    /// tvOS Now Playing: idle time before ambient mode.
    public static let ambientIdle: Duration = .seconds(30)
    /// One full drift cycle of the ambient mesh.
    public static let driftPeriod: TimeInterval = 20
}
```

#### `Packages/SonidoKit/Tests/SonidoDesignTests/TokenTests.swift`
```swift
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
```

**STOP & COMMIT**: `feat(design): colour, type, spacing, elevation and motion tokens`

---

## Step 3: Ambient palette (SonidoKit)

- [x] Add the four `Ambient/` files and `PaletteTests.swift` (below).
- [x] `scripts/test.sh` passes.

#### `Packages/SonidoKit/Sources/SonidoKit/Ambient/RGBA.swift`
```swift
import Foundation

/// An sRGB colour with components 0…1. UI-free, so palettes can be computed and tested anywhere.
public struct RGBA: Sendable, Hashable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// This colour at `opacity` composited over `background`. The result is opaque.
    public func over(_ background: RGBA, opacity: Double) -> RGBA {
        RGBA(
            red: red * opacity + background.red * (1 - opacity),
            green: green * opacity + background.green * (1 - opacity),
            blue: blue * opacity + background.blue * (1 - opacity)
        )
    }

    /// WCAG relative luminance.
    public var luminance: Double {
        0.2126 * Self.linear(red) + 0.7152 * Self.linear(green) + 0.0722 * Self.linear(blue)
    }

    /// WCAG contrast ratio, 1…21.
    public func contrast(with other: RGBA) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// The same hue with OKLab lightness moved by `delta` (negative darkens).
    public func adjustingLightness(by delta: Double) -> RGBA {
        var lab = OKLab(self)
        lab.l = min(max(lab.l + delta, 0), 1)
        return lab.rgba
    }

    static func linear(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    static func gamma(_ c: Double) -> Double {
        let value = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
        return min(max(value, 0), 1)
    }
}

/// OKLab (Björn Ottosson), a perceptual colour space: distances match how different colours look.
struct OKLab: Sendable, Hashable {
    var l: Double
    var a: Double
    var b: Double

    init(l: Double, a: Double, b: Double) {
        self.l = l
        self.a = a
        self.b = b
    }

    init(lightness: Double, chroma: Double, hue: Double) {
        self.init(l: lightness, a: chroma * cos(hue), b: chroma * sin(hue))
    }

    init(_ color: RGBA) {
        let r = RGBA.linear(color.red), g = RGBA.linear(color.green), bl = RGBA.linear(color.blue)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bl)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bl)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bl)
        self.init(
            l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }

    var rgba: RGBA {
        let l = pow(self.l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(self.l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(self.l - 0.0894841775 * a - 1.2914855480 * b, 3)
        return RGBA(
            red: RGBA.gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            green: RGBA.gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            blue: RGBA.gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
        )
    }

    var chroma: Double { (a * a + b * b).squareRoot() }
    var hue: Double { atan2(b, a) }

    func distance(to other: OKLab) -> Double {
        let (dl, da, db) = (l - other.l, a - other.a, b - other.b)
        return (dl * dl + da * da + db * db).squareRoot()
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoKit/Ambient/AmbientPalette.swift`
```swift
import Foundation

/// The colours of the "room" behind a screen, derived from artwork (`docs/design.md` ›
/// Ambient palette). Fields are drawn composited over `ground`.
public struct AmbientPalette: Sendable, Hashable {
    public struct Field: Sendable, Hashable {
        public var color: RGBA
        public var opacity: Double

        public init(color: RGBA, opacity: Double) {
            self.color = color
            self.opacity = opacity
        }
    }

    public var ground: RGBA
    public var primary: Field
    public var secondary: Field
    public var deep: Field

    public static let textPrimary = RGBA(hex: 0xF3F7F8)
    public static let tertiaryOpacity = 0.68
    public static let minimumContrast = 4.5

    /// Used as is (no contrast guard). For the fallback and previews.
    public init(ground: RGBA, primary: Field, secondary: Field, deep: Field) {
        self.ground = ground
        self.primary = primary
        self.secondary = secondary
        self.deep = deep
    }

    /// Derives the room from three artwork colours, then darkens the fields until text is
    /// readable everywhere. The text is never lightened.
    public init(dominant: RGBA, secondary: RGBA, deep: RGBA) {
        let lab = OKLab(dominant)
        let ground = OKLab(
            lightness: min(max(lab.l, 0.16), 0.20),
            chroma: min(lab.chroma, 0.05),
            hue: lab.hue
        ).rgba
        self.init(
            ground: ground,
            primary: Field(color: dominant, opacity: 0.75),
            secondary: Field(color: secondary, opacity: 0.35),
            deep: Field(color: deep, opacity: 0.9)
        )
        var steps = 0
        while !passesContrast, steps < 25 {
            self.primary.color = self.primary.color.adjustingLightness(by: -0.04)
            self.secondary.color = self.secondary.color.adjustingLightness(by: -0.04)
            self.deep.color = self.deep.color.adjustingLightness(by: -0.04)
            if tertiaryText.contrast(with: self.ground) < Self.minimumContrast {
                self.ground = self.ground.adjustingLightness(by: -0.02)
            }
            steps += 1
        }
    }

    /// The teal room from the mockups. Used when there's no artwork.
    public static let fallback = AmbientPalette(
        ground: RGBA(hex: 0x0D1B24),
        primary: Field(color: RGBA(hex: 0x0F6E68), opacity: 0.7),
        secondary: Field(color: RGBA(hex: 0xF2B8A0), opacity: 0.35),
        deep: Field(color: RGBA(hex: 0x1B2A4A), opacity: 0.9)
    )

    /// A field as it appears on screen: composited over the ground.
    public func composite(_ field: Field) -> RGBA {
        field.color.over(ground, opacity: field.opacity)
    }

    /// The brightest colour the background can show. The mesh only interpolates between these.
    public var lightestPoint: RGBA {
        [ground, composite(primary), composite(secondary), composite(deep)]
            .max { $0.luminance < $1.luminance } ?? ground
    }

    /// Tertiary text as it appears on the ground.
    public var tertiaryText: RGBA {
        Self.textPrimary.over(ground, opacity: Self.tertiaryOpacity)
    }

    /// Primary text ≥ 4.5:1 everywhere, and tertiary text ≥ 4.5:1 on the ground.
    public var passesContrast: Bool {
        Self.textPrimary.contrast(with: lightestPoint) >= Self.minimumContrast
            && tertiaryText.contrast(with: ground) >= Self.minimumContrast
    }

    /// Tinted shadow colour: the ground, much darker.
    public var shadow: RGBA {
        ground.adjustingLightness(by: -0.12)
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoKit/Ambient/PaletteExtractor.swift`
```swift
import CoreGraphics
import Foundation

/// Artwork → `AmbientPalette`. Shrinks the image to 32×32, clusters the pixels in OKLab
/// (k-means, k = 5) and picks the dominant, secondary and deep colours.
public enum PaletteExtractor {
    static let side = 32
    static let clusterCount = 5
    static let iterations = 8

    struct Cluster: Equatable {
        var center: OKLab
        var count: Int
    }

    public static func extract(from image: CGImage) -> AmbientPalette {
        let pixels = samples(of: image)
        guard !pixels.isEmpty else { return .fallback }
        return palette(from: kMeans(pixels), total: pixels.count)
    }

    static func samples(of image: CGImage) -> [OKLab] {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                    bytesPerRow: side * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }
        return stride(from: 0, to: bytes.count, by: 4).map { i in
            OKLab(RGBA(red: Double(bytes[i]) / 255, green: Double(bytes[i + 1]) / 255, blue: Double(bytes[i + 2]) / 255))
        }
    }

    /// Deterministic: initial centres are evenly spaced lightness quantiles.
    static func kMeans(_ points: [OKLab]) -> [Cluster] {
        let k = min(clusterCount, points.count)
        let sorted = points.sorted { $0.l < $1.l }
        var centers = (0..<k).map { sorted[(2 * $0 + 1) * sorted.count / (2 * k)] }
        var assignment = [Int](repeating: 0, count: points.count)

        for _ in 0..<iterations {
            for (i, point) in points.enumerated() {
                assignment[i] = nearest(point, in: centers)
            }
            var sums = [(l: Double, a: Double, b: Double, n: Int)](repeating: (0, 0, 0, 0), count: k)
            for (i, point) in points.enumerated() {
                let c = assignment[i]
                sums[c].l += point.l
                sums[c].a += point.a
                sums[c].b += point.b
                sums[c].n += 1
            }
            for c in 0..<k where sums[c].n > 0 {
                let n = Double(sums[c].n)
                centers[c] = OKLab(l: sums[c].l / n, a: sums[c].a / n, b: sums[c].b / n)
            }
        }

        var counts = [Int](repeating: 0, count: k)
        for c in assignment { counts[c] += 1 }
        return (0..<k).compactMap { counts[$0] > 0 ? Cluster(center: centers[$0], count: counts[$0]) : nil }
    }

    static func nearest(_ point: OKLab, in centers: [OKLab]) -> Int {
        var best = 0
        var bestDistance = Double.infinity
        for (i, center) in centers.enumerated() {
            let d = point.distance(to: center)
            if d < bestDistance {
                best = i
                bestDistance = d
            }
        }
        return best
    }

    static func palette(from clusters: [Cluster], total: Int) -> AmbientPalette {
        let byCount = clusters.sorted { $0.count > $1.count }
        guard let largest = byCount.first else { return .fallback }
        let dominant = byCount.first { $0.center.chroma >= 0.03 } ?? largest

        let minimumShare = Int((Double(total) * 0.08).rounded(.up))
        let secondary =
            byCount
            .filter { $0 != dominant && $0.count >= minimumShare }
            .max { $0.center.distance(to: dominant.center) < $1.center.distance(to: dominant.center) }?
            .center
            ?? OKLab(l: min(dominant.center.l + 0.2, 1), a: dominant.center.a, b: dominant.center.b)

        let deep =
            clusters
            .filter { $0.center.chroma >= 0.02 }
            .min { $0.center.l < $1.center.l }?
            .center
            ?? OKLab(l: dominant.center.l / 2, a: dominant.center.a, b: dominant.center.b)

        return AmbientPalette(dominant: dominant.center.rgba, secondary: secondary.rgba, deep: deep.rgba)
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoKit/Ambient/PaletteStore.swift`
```swift
import CoreGraphics
import Foundation

/// Artwork path → palette, cached in memory. Concurrent requests for the same artwork share
/// one extraction. Extraction runs off the actor (it's pure CPU work).
public actor PaletteStore {
    public typealias ImageSource = @Sendable (_ path: String) async -> CGImage?

    private let source: ImageSource
    private let limit: Int
    private var cache: [String: AmbientPalette] = [:]
    private var order: [String] = []
    private var inFlight: [String: Task<AmbientPalette?, Never>] = [:]

    public init(limit: Int = 300, source: @escaping ImageSource) {
        self.limit = limit
        self.source = source
    }

    /// Palettes from the small artwork the lists already load.
    public init(artwork: ArtworkLoader) {
        self.init { await artwork.image(path: $0, size: .small) }
    }

    /// `.fallback` when there's no artwork or it couldn't be loaded. Failures aren't cached,
    /// so the next request tries again.
    public func palette(for path: String?) async -> AmbientPalette {
        guard let path else { return .fallback }
        if let cached = cache[path] { return cached }
        if let task = inFlight[path] { return await task.value ?? .fallback }

        let task = Task.detached(priority: .utility) { [source] () -> AmbientPalette? in
            guard let image = await source(path) else { return nil }
            return PaletteExtractor.extract(from: image)
        }
        inFlight[path] = task
        let palette = await task.value
        inFlight[path] = nil
        guard let palette else { return .fallback }
        remember(palette, for: path)
        return palette
    }

    private func remember(_ palette: AmbientPalette, for path: String) {
        if cache.updateValue(palette, forKey: path) == nil { order.append(path) }
        while order.count > limit {
            cache[order.removeFirst()] = nil
        }
    }
}
```

#### `Packages/SonidoKit/Tests/SonidoKitTests/PaletteTests.swift`
```swift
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
```

**STOP & COMMIT**: `feat(kit): ambient palette extraction from artwork`

---

## Step 4: Ambient rendering and components (SonidoDesign)

- [x] Add every file below.
- [x] Delete `Shared/ArtworkView.swift` (it moves to SonidoDesign).
- [x] Keep the apps building. In every app file that uses `ArtworkView` or `\.artworkLoader`
      (`Sonido/RootView`, `FavoritesView`, `MiniPlayer`, `NowPlayingView`; `SonidoTV/TVRootView`,
      `TVFavoritesView`, `TVNowPlayingView`), add `import SonidoDesign` and replace
      `cornerRadius: N)` with `shape: .rounded(N))` in `ArtworkView(…)` calls. Steps 5–6 rewrite
      these screens.
- [x] `scripts/test.sh` and `scripts/build.sh all` pass.

#### `Packages/SonidoKit/Sources/SonidoDesign/Ambient/AmbientPalette+SwiftUI.swift`
```swift
import SonidoKit
import SwiftUI

extension Color {
    public init(_ rgba: RGBA) {
        self.init(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: rgba.alpha)
    }
}

extension AmbientPalette {
    public var groundColor: Color { Color(ground) }
    /// For glows behind primary actions.
    public var accentColor: Color { Color(primary.color) }
    /// For tinted shadows (`Elevation`).
    public var shadowColor: Color { Color(shadow) }

    /// The 3×3 mesh colours, composited over the ground (row by row, top-left first).
    var meshColors: [Color] {
        let g = Color(ground)
        let p = Color(composite(primary))
        let s = Color(composite(secondary))
        let d = Color(composite(deep))
        return [p, p, d, p, s, g, g, d, g]
    }

    /// Example rooms for previews.
    static let previewPlum = AmbientPalette(
        dominant: RGBA(hex: 0x6B2D5C), secondary: RGBA(hex: 0xF06543), deep: RGBA(hex: 0x1A0F1C))
    static let previewYellow = AmbientPalette(
        dominant: RGBA(hex: 0xE8C547), secondary: RGBA(hex: 0x2B4D6E), deep: RGBA(hex: 0x40291B))
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Ambient/AmbientTint.swift`
```swift
import Observation
import SonidoKit

/// The current room. Follows an artwork path (the playing track, or the focused tile on
/// tvOS) and publishes its palette. Views animate the change (`Motion.tint`).
@Observable
@MainActor
public final class AmbientTint {
    public private(set) var palette: AmbientPalette
    public private(set) var path: String?

    @ObservationIgnored private let store: PaletteStore?
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(store: PaletteStore?, palette: AmbientPalette = .fallback) {
        self.store = store
        self.palette = palette
    }

    /// No artwork (or nothing playing) goes back to the fallback room.
    public func follow(path: String?) {
        guard path != self.path else { return }
        self.path = path
        task?.cancel()
        guard let store, let path else {
            palette = .fallback
            return
        }
        task = Task { [weak self] in
            let next = await store.palette(for: path)
            guard !Task.isCancelled, let self, self.path == path else { return }
            self.palette = next
        }
    }

    /// Waits for the pending palette (tests).
    func settle() async {
        await task?.value
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Ambient/AmbientBackground.swift`
```swift
import SonidoKit
import SwiftUI

/// The room: the palette's ground with a slowly drifting 3×3 mesh of the artwork colours.
/// Reads the environment's `AmbientTint` unless a palette is given. Fills the safe area.
public struct AmbientBackground: View {
    private let palette: AmbientPalette?
    private let animation: Animation
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(palette: AmbientPalette? = nil, animation: Animation = Motion.tint) {
        self.palette = palette
        self.animation = animation
    }

    public var body: some View {
        let current = palette ?? tint?.palette ?? .fallback
        ZStack {
            Color(current.ground)
            AmbientMesh(palette: current, drifts: !reduceMotion)
                .id(current)
                .transition(.opacity)
        }
        .animation(animation, value: current)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct AmbientMesh: View {
    let palette: AmbientPalette
    let drifts: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !drifts || scenePhase != .active)) { context in
            let phase = drifts ? context.date.timeIntervalSinceReferenceDate / Motion.driftPeriod * 2 * .pi : 0
            MeshGradient(width: 3, height: 3, points: Self.points(phase: phase), colors: palette.meshColors)
        }
    }

    /// Corners stay put; edge midpoints and the centre drift slightly.
    static func points(phase: Double) -> [SIMD2<Float>] {
        let s = Float(sin(phase))
        let c = Float(cos(phase))
        return [
            [0, 0], [0.5 + 0.1 * s, 0], [1, 0],
            [0, 0.5 + 0.08 * c], [0.5 + 0.12 * s, 0.5 + 0.1 * c], [1, 0.5 - 0.08 * s],
            [0, 1], [0.5 - 0.1 * c, 1], [1, 1],
        ]
    }
}

#Preview("Rooms") {
    HStack(spacing: 0) {
        AmbientBackground(palette: .fallback)
        AmbientBackground(palette: .previewPlum)
        AmbientBackground(palette: .previewYellow)
    }
    .frame(width: 600, height: 400)
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Components/ArtworkView.swift`
```swift
import SonidoKit
import SwiftUI

public enum ArtworkShape: Hashable, Sendable {
    /// Playing artwork.
    case round
    case rounded(CGFloat)
}

/// Square artwork with a placeholder while loading or when there's none. Changing `shape`
/// animates between round and rounded.
public struct ArtworkView: View {
    let path: String?
    let size: ArtworkSize
    let shape: ArtworkShape

    @Environment(\.artworkLoader) private var loader
    @State private var image: CGImage?

    public init(path: String?, size: ArtworkSize = .small, shape: ArtworkShape = .rounded(Radius.artRow)) {
        self.path = path
        self.size = size
        self.shape = shape
    }

    public var body: some View {
        // A square frame first, then the image filling it: non-square artwork is cropped to
        // the centre instead of pushing the layout out of shape.
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    placeholder
                }
            }
            .clipShape(ArtworkClip(shape: shape))
            .task(id: path) {
                let loaded = await loader?.image(path: path, size: size)
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }

    private var placeholder: some View {
        Rectangle()
            .fill(SonidoColor.fillSubtle)
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: 100))
                    .minimumScaleFactor(0.05)
                    .padding(Spacing.sm)
                    .foregroundStyle(SonidoColor.textTertiary)
            }
    }
}

/// Rounded rect ⇄ circle, animatable.
struct ArtworkClip: Shape {
    var roundness: CGFloat
    var cornerRadius: CGFloat

    init(shape: ArtworkShape) {
        switch shape {
        case .round:
            roundness = 1
            cornerRadius = 0
        case .rounded(let radius):
            roundness = 0
            cornerRadius = radius
        }
    }

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(roundness, cornerRadius) }
        set {
            roundness = newValue.first
            cornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let half = min(rect.width, rect.height) / 2
        let radius = cornerRadius + (half - cornerRadius) * roundness
        return Path(roundedRect: rect, cornerRadius: min(radius, half), style: .continuous)
    }
}

extension EnvironmentValues {
    @Entry public var artworkLoader: ArtworkLoader?
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Components/ProgressRing.swift`
```swift
import SwiftUI

/// Progress around playing artwork. Display only (seeking uses the linear scrubber).
public struct ProgressRing: View {
    let progress: Double
    let lineWidth: CGFloat
    let tint: Color

    public init(progress: Double, lineWidth: CGFloat = Sizes.ringWidth, tint: Color = SonidoColor.textPrimary) {
        self.progress = progress
        self.lineWidth = lineWidth
        self.tint = tint
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

#Preview {
    ProgressRing(progress: 0.38)
        .frame(width: 320, height: 320)
        .padding()
        .background(AmbientBackground())
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Components/Buttons.swift`
```swift
import SonidoKit
import SwiftUI

/// The screen's main action: a white capsule with dark content and a glow in the room colour.
public struct PrimaryCapsuleButtonStyle: ButtonStyle {
    let height: CGFloat

    public init(height: CGFloat = Sizes.capsule) {
        self.height = height
    }

    public func makeBody(configuration: Configuration) -> some View {
        CapsuleButton(configuration: configuration, height: height, prominent: true)
    }
}

/// Secondary actions: a 12% capsule with a hairline. On tvOS it turns white when focused.
public struct SecondaryCapsuleButtonStyle: ButtonStyle {
    let height: CGFloat

    public init(height: CGFloat = Sizes.capsule) {
        self.height = height
    }

    public func makeBody(configuration: Configuration) -> some View {
        CapsuleButton(configuration: configuration, height: height, prominent: false)
    }
}

private struct CapsuleButton: View {
    let configuration: ButtonStyleConfiguration
    let height: CGFloat
    let prominent: Bool

    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let palette = tint?.palette ?? .fallback
        let filled = prominent || isFocused
        configuration.label
            .sonidoText(.body, .semibold)
            .foregroundStyle(filled ? palette.groundColor : SonidoColor.textPrimary)
            .padding(.horizontal, Spacing.lg)
            .frame(minHeight: height)
            .background {
                Capsule().fill(filled ? SonidoColor.textPrimary : SonidoColor.fillSubtle)
            }
            .overlay {
                if filled {
                    Capsule().strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.8), .clear], startPoint: .top, endPoint: .center),
                        lineWidth: 1)
                } else {
                    Capsule().strokeBorder(SonidoColor.hairline, lineWidth: 1)
                }
            }
            .sonidoShadow(.glowPrimary, tint: prominent ? palette.accentColor : .clear)
            .scaleEffect(configuration.isPressed ? 0.96 : (isFocused ? 1.06 : 1))
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Capsule())
            .animation(Motion.press, value: configuration.isPressed)
            .animation(Motion.focus, value: isFocused)
    }
}

/// Round icon buttons: transport, close, queue, and the big white play button (`prominent`).
public struct IconButtonStyle: ButtonStyle {
    public enum Fill: Sendable {
        case none
        case subtle
        case prominent
    }

    let size: CGFloat
    let fill: Fill
    let isActive: Bool

    public init(size: CGFloat = Sizes.tapTarget, fill: Fill = .subtle, isActive: Bool = true) {
        self.size = size
        self.fill = fill
        self.isActive = isActive
    }

    public func makeBody(configuration: Configuration) -> some View {
        IconButton(configuration: configuration, size: size, fill: fill, isActive: isActive)
    }
}

private struct IconButton: View {
    let configuration: ButtonStyleConfiguration
    let size: CGFloat
    let fill: IconButtonStyle.Fill
    let isActive: Bool

    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        let palette = tint?.palette ?? .fallback
        let prominent = fill == .prominent || isFocused
        configuration.label
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(
                prominent ? palette.groundColor : (isActive ? SonidoColor.textPrimary : SonidoColor.textTertiary)
            )
            .frame(width: size, height: size)
            .background {
                switch (prominent, fill) {
                case (true, _): Circle().fill(SonidoColor.textPrimary)
                case (false, .subtle): Circle().fill(isActive ? SonidoColor.fillSelected : SonidoColor.fillSubtle)
                default: Color.clear
                }
            }
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : (isFocused ? 1.1 : 1))
            .animation(Motion.press, value: configuration.isPressed)
            .animation(Motion.focus, value: isFocused)
    }
}

extension ButtonStyle where Self == PrimaryCapsuleButtonStyle {
    public static var sonidoPrimary: Self { PrimaryCapsuleButtonStyle() }
    public static func sonidoPrimary(height: CGFloat) -> Self { PrimaryCapsuleButtonStyle(height: height) }
}

extension ButtonStyle where Self == SecondaryCapsuleButtonStyle {
    public static var sonidoSecondary: Self { SecondaryCapsuleButtonStyle() }
    public static func sonidoSecondary(height: CGFloat) -> Self { SecondaryCapsuleButtonStyle(height: height) }
}

extension ButtonStyle where Self == IconButtonStyle {
    public static func sonidoIcon(
        size: CGFloat = Sizes.tapTarget, fill: IconButtonStyle.Fill = .subtle, isActive: Bool = true
    ) -> Self {
        IconButtonStyle(size: size, fill: fill, isActive: isActive)
    }
}

#Preview {
    VStack(spacing: Spacing.md) {
        HStack(spacing: Spacing.xs) {
            Button("Play", systemImage: "play.fill") {}.buttonStyle(.sonidoPrimary)
            Button("Shuffle", systemImage: "shuffle") {}.buttonStyle(.sonidoSecondary)
        }
        HStack(spacing: Spacing.md) {
            Button {} label: { Image(systemName: "shuffle") }.buttonStyle(.sonidoIcon(isActive: false))
            Button {} label: { Image(systemName: "pause.fill") }.buttonStyle(.sonidoIcon(size: Sizes.play, fill: .prominent))
            Button {} label: { Image(systemName: "forward.fill") }.buttonStyle(.sonidoIcon(size: Sizes.transport, fill: .none))
        }
    }
    .padding(Spacing.xl)
    .background(AmbientBackground())
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Components/Chip.swift`
```swift
import SwiftUI

/// A small capsule label (radio ingredients, filters, recents). Wrap in a `Button` to make it
/// tappable.
public struct Chip: View {
    let title: String
    let systemImage: String?
    let isSelected: Bool
    let isHeart: Bool

    public init(_ title: String, systemImage: String? = nil, isSelected: Bool = false, heart: Bool = false) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.isHeart = heart
    }

    public var body: some View {
        HStack(spacing: Spacing.xxs) {
            if let systemImage {
                Image(systemName: systemImage).imageScale(.small)
            }
            Text(title)
        }
        .sonidoText(.caption, .semibold)
        .foregroundStyle(isHeart ? SonidoColor.heartSoftText : SonidoColor.textPrimary)
        .padding(.horizontal, Spacing.sm)
        .frame(minHeight: Sizes.chip)
        .background {
            Capsule().fill(
                isHeart ? SonidoColor.heartSoftFill : (isSelected ? SonidoColor.fillSelected : SonidoColor.fillSubtle))
        }
    }
}

#Preview {
    HStack {
        Chip("Dream pop")
        Chip("Mellow", isSelected: true)
        Chip("Favorites", systemImage: "heart.fill", heart: true)
    }
    .padding()
    .background(AmbientBackground())
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Components/Glass.swift`
```swift
import SonidoKit
import SwiftUI

extension View {
    /// Glass for layers floating over content: mini player, transport, toasts.
    public func glassCapsule() -> some View {
        modifier(GlassModifier(shape: Capsule()))
    }

    /// Glass in any insettable shape (sheets: `UnevenRoundedRectangle` with `Radius.sheet`).
    public func glassBackground<S: InsettableShape>(_ shape: S) -> some View {
        modifier(GlassModifier(shape: shape))
    }
}

struct GlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(AmbientTint.self) private var tint: AmbientTint?

    func body(content: Content) -> some View {
        let palette = tint?.palette ?? .fallback
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(palette.groundColor.opacity(0.55))
                }
            }
            .overlay { shape.strokeBorder(SonidoColor.hairline, lineWidth: 1) }
            .sonidoShadow(.float, tint: palette.shadowColor)
    }
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Components/HeartButton.swift`
```swift
import SwiftUI

/// Lets a screen react when a track gets hearted (e.g. the ring glows pink).
public struct HeartCelebration: Sendable {
    let action: @MainActor @Sendable () -> Void

    public init(_ action: @escaping @MainActor @Sendable () -> Void) {
        self.action = action
    }

    @MainActor func callAsFunction() { action() }
}

extension EnvironmentValues {
    @Entry public var heartCelebration: HeartCelebration? = nil
}

/// The favorite toggle. Hearting is the app's peak moment: the heart pops, particles burst,
/// a success haptic plays and the environment's `heartCelebration` runs.
public struct HeartButton: View {
    public enum Style: Sendable {
        /// Pink glyph, no background (rows, tvOS).
        case plain
        /// Pink disc with a dark glyph (Now Playing).
        case filled
    }

    let isFavorite: Bool
    let style: Style
    let size: CGFloat
    let action: () -> Void

    @State private var burst = 0
    @Environment(\.heartCelebration) private var celebrate
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(isFavorite: Bool, style: Style = .plain, size: CGFloat = Sizes.tapTarget, action: @escaping () -> Void) {
        self.isFavorite = isFavorite
        self.style = style
        self.size = size
        self.action = action
    }

    public var body: some View {
        let still = reduceMotion
        Button {
            let becomesFavorite = !isFavorite
            action()
            if becomesFavorite {
                burst += 1
                celebrate?()
            }
        } label: {
            ZStack {
                if !reduceMotion {
                    HeartBurst(trigger: burst, size: size)
                }
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(glyphColor)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: size, height: size)
                    .background {
                        if style == .filled {
                            Circle().fill(isFavorite ? SonidoColor.heart : SonidoColor.fillSubtle)
                        }
                    }
                    .keyframeAnimator(initialValue: 1.0, trigger: burst) { content, scale in
                        content.scaleEffect(still ? 1 : scale)
                    } keyframes: { _ in
                        SpringKeyframe(1.25, duration: 0.15)
                        SpringKeyframe(1.0, spring: Motion.heartSpring)
                    }
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: burst)
        .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
    }

    private var glyphColor: Color {
        switch style {
        case .plain: isFavorite ? SonidoColor.heart : SonidoColor.textPrimary
        case .filled: isFavorite ? SonidoColor.groundFallback : SonidoColor.textPrimary
        }
    }
}

/// Five dots flying out of the heart for half a second.
struct HeartBurst: View {
    let trigger: Int
    let size: CGFloat

    var body: some View {
        Color.clear
            .frame(width: size, height: size)
            .keyframeAnimator(initialValue: 0.0, trigger: trigger) { content, progress in
                content.overlay {
                    Canvas { context, canvas in
                        guard progress > 0, progress < 1 else { return }
                        let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                        context.opacity = 1 - progress
                        for i in 0..<5 {
                            let angle = Double(i) / 5 * 2 * .pi - .pi / 2
                            let distance = size * (0.35 + 0.45 * progress)
                            let radius = size * (i.isMultiple(of: 2) ? 0.08 : 0.055)
                            let point = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
                            let dot = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                            context.fill(dot, with: .color(i.isMultiple(of: 2) ? SonidoColor.heart : SonidoColor.heartSoftText))
                        }
                    }
                    .frame(width: size * 2.2, height: size * 2.2)
                    .allowsHitTesting(false)
                }
            } keyframes: { _ in
                LinearKeyframe(1.0, duration: 0.5)
            }
            .accessibilityHidden(true)
    }
}

#Preview {
    @Previewable @State var favorite = false
    HStack(spacing: Spacing.xl) {
        HeartButton(isFavorite: favorite) { favorite.toggle() }
        HeartButton(isFavorite: favorite, style: .filled, size: Sizes.transport) { favorite.toggle() }
    }
    .padding(Spacing.xxl)
    .background(AmbientBackground(palette: .previewPlum))
}
```

#### `Packages/SonidoKit/Sources/SonidoDesign/Components/Toast.swift`
```swift
import Observation
import SwiftUI

public struct ToastMessage: Identifiable, Equatable {
    public let id = UUID()
    public var text: String
    public var detail: String?
    public var systemImage: String?
    public var actionTitle: String?
    public var action: (@MainActor () -> Void)?

    public init(
        _ text: String, detail: String? = nil, systemImage: String? = nil, actionTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        self.text = text
        self.detail = detail
        self.systemImage = systemImage
        self.actionTitle = actionTitle
        self.action = action
    }

    public static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool { lhs.id == rhs.id }
}

/// One toast at a time, dismissed after `Motion.toastDuration`. Announced to VoiceOver.
@Observable
@MainActor
public final class ToastCenter {
    public private(set) var current: ToastMessage?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    public init() {}

    public func show(_ message: ToastMessage) {
        current = message
        AccessibilityNotification.Announcement(message.text).post()
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: Motion.toastDuration)
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }

    public func dismiss() {
        dismissTask?.cancel()
        current = nil
    }
}

extension View {
    /// Shows the centre's toasts at the bottom of this view.
    public func toastHost(_ center: ToastCenter) -> some View {
        overlay(alignment: .bottom) { ToastOverlay(center: center) }
    }
}

struct ToastOverlay: View {
    let center: ToastCenter

    var body: some View {
        ZStack {
            if let message = center.current {
                ToastView(message: message) { center.dismiss() }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: center.current)
        .padding(.bottom, Spacing.xl)
    }
}

struct ToastView: View {
    let message: ToastMessage
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: Spacing.xs) {
            if let systemImage = message.systemImage {
                Image(systemName: systemImage).foregroundStyle(SonidoColor.heartOnLight)
            }
            Text(message.text).sonidoText(.body, .semibold)
            if let detail = message.detail {
                Text(detail)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.groundFallback.opacity(0.7))
            }
            if let title = message.actionTitle, let action = message.action {
                Button(title) {
                    action()
                    dismiss()
                }
                .sonidoText(.caption, .semibold)
                .padding(.horizontal, Spacing.sm)
                .frame(minHeight: Sizes.chip)
                .background(Capsule().fill(SonidoColor.groundFallback.opacity(0.08)))
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(SonidoColor.groundFallback)
        .padding(.leading, Spacing.md)
        .padding(.trailing, message.action == nil ? Spacing.md : Spacing.xs)
        .frame(minHeight: Sizes.capsule)
        .background(Capsule().fill(SonidoColor.toastSurface))
        .sonidoShadow(.float, tint: SonidoColor.groundFallback)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ToastView(
        message: ToastMessage("Favorite #38", detail: "synced to Plex", systemImage: "heart.fill", actionTitle: "Undo") {}
    ) {}
    .padding(Spacing.xl)
    .background(AmbientBackground(palette: .previewPlum))
}
```

#### `Packages/SonidoKit/Tests/SonidoDesignTests/AmbientTintTests.swift`
```swift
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
}
```

**STOP & COMMIT**: `feat(design): ambient background, artwork, ring, buttons, heart and toast`

---

## Step 5: iOS restyle

- [x] `FavoritesStore`: add `favoriteCount` (below) and a test in `FavoritesStoreTests`:
      hearting a non-favorite track increases `favoriteCount` by one; a failed toggle restores it.
- [x] `Shared/LibrarySession.swift`: add the palette store and ambient tint (below).
- [x] Replace the iOS files below.
- [x] `scripts/test.sh` and `scripts/build.sh ios` pass.
- [x] Simulator screenshots of Favorites, mini player and Now Playing (and the heart toast),
      compared against B2-Home, B-NowPlaying and B2-Hearted.

**`FavoritesStore.swift`**: after `isFavorite(_:)` add
```swift
    /// How many tracks are hearted right now, including hearts made since the last refresh.
    public var favoriteCount: Int { favoriteIDs.count }
```

**`FavoritesStoreTests.swift`**: add
```swift
    @Test func favoriteCountFollowsToggles() async throws {
        let tracks = try StubLibrary.realFavorites()
        let library = StubLibrary(favorites: .success(Array(tracks.dropFirst())))
        let store = FavoritesStore(library: library)
        await store.refresh()
        let before = store.favoriteCount
        await store.toggleFavorite(tracks[0])
        #expect(store.favoriteCount == before + 1)

        await library.failToggles(with: .unreachable)
        await store.toggleFavorite(tracks[1])
        #expect(store.favoriteCount == before + 1)  // rolled back
    }
```

#### `Shared/LibrarySession.swift`
```swift
import Foundation
import SonidoDesign
import SonidoKit

/// Everything that exists while signed in to a server. Built once per connection.
@MainActor
final class LibrarySession {
    let server: ServerConnection
    let client: PlexClient
    let favorites: FavoritesStore
    let engine: PlaybackEngine
    let artwork: ArtworkLoader
    let palettes: PaletteStore
    /// The room, following the playing track.
    let ambient: AmbientTint
    private let reporter: PlaybackReporter
    private let mediaControls: SystemMediaControls
    private let nowPlayingArtwork: NowPlayingArtworkBridge
    private let audioSession: AudioSessionController

    init(server: ServerConnection, client: PlexClient) {
        self.server = server
        self.client = client
        favorites = FavoritesStore(library: client)
        engine = PlaybackEngine(player: AVQueueAudioPlayer()) { client.streamURL(for: $0) }
        artwork = ArtworkLoader { client.artworkURL(path: $0, size: $1) }
        palettes = PaletteStore(artwork: artwork)
        ambient = AmbientTint(store: palettes)
        reporter = PlaybackReporter(sink: client)
        reporter.attach(to: engine)
        mediaControls = SystemMediaControls(engine: engine)
        nowPlayingArtwork = NowPlayingArtworkBridge(engine: engine, artwork: artwork, controls: mediaControls)
        audioSession = AudioSessionController(engine: engine)
    }

    func tearDown() {
        engine.pause()
    }
}
```

#### `Sonido/SonidoApp.swift`
```swift
import SonidoDesign
import SwiftUI
import UIKit

@main
struct SonidoApp: App {
    @State private var model = AppModel(deviceName: UIDevice.current.name)

    init() {
        FontRegistry.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .task { await model.start() }
        }
    }
}
```

#### `Sonido/RootView.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.phase {
        case .launching, .connecting:
            ProgressView()
                .controlSize(.large)
                .tint(SonidoColor.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { AmbientBackground() }
        case .signedOut, .awaitingCode:
            SignInView()
        case .offline(let error):
            OfflineView(error: error)
        case .ready(let session):
            MainView(session: session)
                .environment(session.favorites)
                .environment(session.engine)
                .environment(session.ambient)
                .environment(\.artworkLoader, session.artwork)
        }
    }
}

private struct OfflineView: View {
    let error: PlexError
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Spacing.lg) {
            Image(systemName: "wifi.exclamationmark")
                .font(.sonido(.display))
                .foregroundStyle(SonidoColor.textSecondary)
            VStack(spacing: Spacing.xs) {
                Text("Server unavailable").sonidoText(.display)
                Text(error.message)
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            VStack(spacing: Spacing.sm) {
                Button("Try Again") { Task { await model.start() } }
                    .buttonStyle(.sonidoPrimary(height: Sizes.capsuleLarge))
                Button("Sign Out", role: .destructive) { model.signOut() }
                    .buttonStyle(.sonidoSecondary)
            }
        }
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
    }
}
```

#### `Sonido/MainView.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI

struct MainView: View {
    let session: LibrarySession
    @Environment(PlaybackEngine.self) private var engine
    @State private var showsNowPlaying = false
    @Namespace private var transition

    var body: some View {
        TabView {
            Tab("Favorites", systemImage: "heart.fill") {
                NavigationStack {
                    FavoritesView(serverName: session.server.name)
                }
            }
        }
        .tint(SonidoColor.heart)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: engine.currentTrack != nil) {
            MiniPlayer { showsNowPlaying = true }
                .matchedTransitionSource(id: "nowPlaying", in: transition)
        }
        .sheet(isPresented: $showsNowPlaying) {
            NowPlayingView()
                .navigationTransition(.zoom(sourceID: "nowPlaying", in: transition))
        }
        .onChange(of: engine.currentTrack?.artworkPath, initial: true) { _, path in
            session.ambient.follow(path: path)
        }
    }
}
```

#### `Sonido/FavoritesView.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI

struct FavoritesView: View {
    let serverName: String
    @Environment(AppModel.self) private var model
    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if !favorites.tracks.isEmpty {
                    playButtons
                        .padding(.top, Spacing.md)
                        .padding(.bottom, Spacing.lg)
                    ForEach(Array(favorites.tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track) { engine.play(favorites.tracks, at: index) }
                    }
                }
            }
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
        .overlay { stateOverlay }
        .safeAreaInset(edge: .top) { errorBanner }
        .toolbarVisibility(.hidden, for: .navigationBar)
        .refreshable { await favorites.refresh() }
        .task { if favorites.state == .idle { await favorites.refresh() } }
        .onChange(of: scenePhase) { _, phase in
            // Pick up hearts made in other Plex apps while we were away.
            if phase == .active { Task { await favorites.refresh() } }
        }
        .alert(
            "Couldn't update favorite",
            isPresented: Binding(get: { favorites.toggleError != nil }, set: { if !$0 { favorites.toggleError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(favorites.toggleError?.message ?? "")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                Text(countLine)
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                Spacer()
                accountMenu
            }
            Text("Favorites")
                .sonidoText(.display)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, Spacing.xs)
        .padding(.top, Spacing.screenTop)
    }

    private var countLine: String {
        favorites.tracks.isEmpty ? serverName : "\(favorites.tracks.count) favorites · \(serverName)"
    }

    private var playButtons: some View {
        HStack(spacing: Spacing.xs) {
            Button {
                engine.play(favorites.tracks)
            } label: {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.sonidoPrimary)
            Button {
                engine.play(favorites.tracks, shuffled: true)
            } label: {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.sonidoSecondary)
        }
        .padding(.horizontal, Spacing.xs)
    }

    private var accountMenu: some View {
        Menu {
            Section(serverName) {
                Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                    model.signOut()
                }
            }
        } label: {
            Image(systemName: "person.crop.circle")
        }
        .menuStyle(.button)
        .buttonStyle(.sonidoIcon())
        .accessibilityLabel("Account")
    }

    @ViewBuilder private var stateOverlay: some View {
        if favorites.tracks.isEmpty {
            switch favorites.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                MessageView(systemImage: "exclamationmark.triangle", title: "Couldn't load favorites", message: error.message) {
                    Button("Try Again") { Task { await favorites.refresh() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                MessageView(
                    systemImage: "heart", title: "No favorites yet",
                    message: "Tap the heart on Now Playing, or in any Plex app, and the track shows up here.",
                    iconColor: SonidoColor.heart
                ) {}
            }
        }
    }

    @ViewBuilder private var errorBanner: some View {
        if case .failed(let error) = favorites.state, !favorites.tracks.isEmpty {
            Label(error.message, systemImage: "wifi.exclamationmark")
                .sonidoText(.caption)
                .foregroundStyle(SonidoColor.textPrimary)
                .padding(.horizontal, Spacing.sm)
                .padding(.vertical, Spacing.xs)
                .glassCapsule()
                .padding(.horizontal, Spacing.md)
        }
    }
}

/// Centred icon, title, message and optional actions for empty and error states.
private struct MessageView<Actions: View>: View {
    let systemImage: String
    let title: String
    let message: String
    var iconColor: Color = SonidoColor.textSecondary
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: systemImage)
                .font(.sonido(.display))
                .foregroundStyle(iconColor)
            VStack(spacing: Spacing.xs) {
                Text(title).sonidoText(.title, .semibold)
                Text(message)
                    .sonidoText(.body)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            actions
        }
        .padding(Spacing.xl)
    }
}

struct TrackRow: View {
    let track: Track
    let play: () -> Void
    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine

    private var isCurrent: Bool { engine.currentTrack?.id == track.id }

    var body: some View {
        Button(action: play) {
            HStack(spacing: Spacing.md) {
                ArtworkView(path: track.artworkPath, size: .small, shape: isCurrent ? .round : .rounded(Radius.artRow))
                    .frame(width: Sizes.rowArt, height: Sizes.rowArt)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(track.title).sonidoText(.body, .semibold)
                    Text(track.artist)
                        .sonidoText(.caption)
                        .foregroundStyle(SonidoColor.textTertiary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if isCurrent {
                    Image(systemName: "waveform")
                        .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                        .accessibilityLabel("Now playing")
                }
                Text(track.duration.playbackTime)
                    .font(.sonido(.caption).monospacedDigit())
                    .foregroundStyle(SonidoColor.textTertiary)
            }
            .padding(.horizontal, Spacing.xs)
            .frame(minHeight: Sizes.row)
            .background {
                if isCurrent {
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(SonidoColor.fillSelected)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(.spring(duration: 0.4), value: isCurrent)
        .contextMenu {
            let isFavorite = favorites.isFavorite(track)
            Button(
                isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: isFavorite ? "heart.slash" : "heart"
            ) {
                Task { await favorites.toggleFavorite(track) }
            }
        }
    }
}
```

#### `Sonido/MiniPlayer.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// Player in the tab bar accessory: round artwork inside a progress ring. Tap to open Now Playing.
struct MiniPlayer: View {
    let open: () -> Void
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        if let track = engine.currentTrack {
            HStack(spacing: Spacing.sm) {
                ZStack {
                    ProgressRing(progress: engine.duration > 0 ? engine.elapsed / engine.duration : 0, lineWidth: 2)
                    ArtworkView(path: track.artworkPath, size: .small, shape: .round)
                        .padding(Spacing.xxs)
                }
                .frame(width: Sizes.miniRing, height: Sizes.miniRing)
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title).sonidoText(.body, .semibold)
                    if placement != .inline {
                        Text(track.artist)
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textTertiary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    engine.togglePlayPause()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.sonidoIcon(fill: .none))
                .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")
                if placement != .inline {
                    Button {
                        engine.next()
                    } label: {
                        Image(systemName: "forward.fill")
                    }
                    .buttonStyle(.sonidoIcon(fill: .none))
                    .accessibilityLabel("Next")
                }
            }
            .foregroundStyle(SonidoColor.textPrimary)
            .padding(.horizontal, Spacing.sm)
            .contentShape(.rect)
            .onTapGesture(perform: open)
        }
    }
}
```

#### `Sonido/NowPlayingView.swift`
```swift
import AVKit
import SonidoDesign
import SonidoKit
import SwiftUI

struct NowPlayingView: View {
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(\.dismiss) private var dismiss
    @State private var toasts = ToastCenter()
    @State private var celebrating = false

    var body: some View {
        if let track = engine.currentTrack {
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: Spacing.md)
                artwork(track)
                Spacer(minLength: Spacing.lg)
                titleRow(track)
                Scrubber()
                    .padding(.top, Spacing.md)
                TransportCapsule()
                    .padding(.top, Spacing.md)
                Spacer(minLength: Spacing.md)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(SonidoColor.textPrimary)
            .background { AmbientBackground() }
            .toastHost(toasts)
            .environment(\.heartCelebration, HeartCelebration { celebrate() })
            .presentationDragIndicator(.hidden)
        }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.sonidoIcon())
                .accessibilityLabel("Close")
            Spacer()
            Text("Playing from Favorites")
                .sonidoText(.caption, .semibold)
                .foregroundStyle(SonidoColor.textSecondary)
            Spacer()
            RoutePicker()
                .frame(width: Sizes.tapTarget, height: Sizes.tapTarget)
                .background(Circle().fill(SonidoColor.fillSubtle))
        }
        .padding(.top, Spacing.md)
    }

    private func artwork(_ track: Track) -> some View {
        let palette = tint?.palette ?? .fallback
        let progress = engine.duration > 0 ? engine.elapsed / engine.duration : 0
        return ZStack {
            ProgressRing(progress: progress, tint: celebrating ? SonidoColor.heart : SonidoColor.textPrimary)
                .sonidoShadow(.glowHeart, tint: celebrating ? SonidoColor.heart : .clear)
                .animation(.linear(duration: 0.5), value: progress)
            ArtworkView(path: track.artworkPath, size: .medium, shape: .round)
                .frame(width: Sizes.nowPlayingArt, height: Sizes.nowPlayingArt)
                .sonidoShadow(.art, tint: palette.shadowColor)
            Circle()
                .fill(palette.groundColor)
                .frame(width: Sizes.spindle, height: Sizes.spindle)
                .overlay(Circle().stroke(SonidoColor.textPrimary.opacity(0.25), lineWidth: 6))
                .accessibilityHidden(true)
        }
        .frame(width: Sizes.nowPlayingRing, height: Sizes.nowPlayingRing)
        .scaleEffect(engine.isPlaying ? 1 : 0.92)
        .animation(.spring(duration: 0.45, bounce: 0.3), value: engine.isPlaying)
        .animation(.easeInOut(duration: 0.4), value: celebrating)
    }

    private func titleRow(_ track: Track) -> some View {
        HStack(alignment: .center, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(track.title)
                    .sonidoText(.display)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text(track.artist)
                    .sonidoText(.title)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            HeartButton(isFavorite: favorites.isFavorite(track), style: .filled, size: Sizes.transport) {
                toggleFavorite(track)
            }
        }
    }

    private func toggleFavorite(_ track: Track) {
        let becomesFavorite = !favorites.isFavorite(track)
        Task {
            await favorites.toggleFavorite(track)
            guard becomesFavorite, favorites.isFavorite(track) else { return }
            toasts.show(
                ToastMessage(
                    "Favorite #\(favorites.favoriteCount)", detail: "synced to Plex", systemImage: "heart.fill",
                    actionTitle: "Undo"
                ) {
                    Task { await favorites.toggleFavorite(track) }
                })
        }
    }

    private func celebrate() {
        celebrating = true
        Task {
            try? await Task.sleep(for: Motion.celebration)
            celebrating = false
        }
    }
}

/// Thin linear scrubber under the title. The ring is display only.
private struct Scrubber: View {
    @Environment(PlaybackEngine.self) private var engine
    @State private var dragValue: Double?

    var body: some View {
        let duration = max(engine.duration, 1)
        let position = dragValue ?? min(engine.elapsed, duration)
        let thumb: CGFloat = dragValue == nil ? 10 : 20
        VStack(spacing: Spacing.xxs) {
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(SonidoColor.fillSelected).frame(height: 4)
                    Capsule().fill(SonidoColor.textPrimary).frame(width: width * position / duration, height: 4)
                    Circle()
                        .fill(SonidoColor.textPrimary)
                        .frame(width: thumb, height: thumb)
                        .offset(x: width * position / duration - thumb / 2)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragValue = min(max(value.location.x / width, 0), 1) * duration
                        }
                        .onEnded { _ in
                            if let dragValue { engine.seek(to: dragValue) }
                            dragValue = nil
                        }
                )
            }
            .frame(height: Sizes.tapTarget)
            .animation(.spring(duration: 0.2), value: dragValue == nil)
            HStack {
                Text(position.playbackTime)
                Spacer()
                Text("-" + (duration - position).playbackTime)
            }
            .font(.sonido(.caption).monospacedDigit())
            .foregroundStyle(SonidoColor.textTertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue("\(position.playbackTime) of \(duration.playbackTime)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: engine.seek(to: min(position + 10, duration))
            case .decrement: engine.seek(to: max(position - 10, 0))
            @unknown default: break
            }
        }
    }
}

/// shuffle · previous · play/pause · next · repeat, in a glass capsule.
private struct TransportCapsule: View {
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        HStack(spacing: 0) {
            Button { engine.toggleShuffle() } label: { Image(systemName: "shuffle") }
                .buttonStyle(.sonidoIcon(fill: engine.isShuffled ? .subtle : .none, isActive: engine.isShuffled))
                .accessibilityLabel(engine.isShuffled ? "Shuffle on" : "Shuffle off")
            Spacer(minLength: 0)
            Button { engine.previous() } label: { Image(systemName: "backward.fill") }
                .buttonStyle(.sonidoIcon(size: Sizes.transport, fill: .none))
                .accessibilityLabel("Previous")
            Spacer(minLength: 0)
            Button { engine.togglePlayPause() } label: {
                ZStack {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace))
                        .opacity(engine.isBuffering ? 0.25 : 1)
                    if engine.isBuffering { ProgressView() }
                }
            }
            .buttonStyle(.sonidoIcon(size: Sizes.play, fill: .prominent))
            .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")
            Spacer(minLength: 0)
            Button { engine.next() } label: { Image(systemName: "forward.fill") }
                .buttonStyle(.sonidoIcon(size: Sizes.transport, fill: .none))
                .accessibilityLabel("Next")
            Spacer(minLength: 0)
            Button { engine.cycleRepeat() } label: {
                Image(systemName: engine.repeatMode == .one ? "repeat.1" : "repeat")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.sonidoIcon(fill: engine.repeatMode == .off ? .none : .subtle, isActive: engine.repeatMode != .off))
            .accessibilityLabel(repeatLabel)
        }
        .padding(.horizontal, Spacing.sm)
        .padding(.vertical, Spacing.xs)
        .glassCapsule()
        .sensoryFeedback(.impact(weight: .light), trigger: engine.currentTrack?.id)
    }

    private var repeatLabel: String {
        switch engine.repeatMode {
        case .off: "Repeat off"
        case .all: "Repeat all"
        case .one: "Repeat one"
        }
    }
}

/// AirPlay / Bluetooth output picker.
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor(SonidoColor.textSecondary)
        view.activeTintColor = UIColor(SonidoColor.textPrimary)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
```

#### `Sonido/SignInView.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI
import UIKit

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var copied = false

    var body: some View {
        VStack(spacing: Spacing.xl) {
            Spacer()
            VStack(spacing: Spacing.sm) {
                Image(systemName: "waveform")
                    .font(.sonido(.display))
                    .imageScale(.large)
                Text("Sonido").sonidoText(.display)
                Text("Your Plex music, simply.")
                    .sonidoText(.title)
                    .foregroundStyle(SonidoColor.textSecondary)
            }

            if case .awaitingCode(let pin) = model.phase {
                codePanel(pin)
            } else {
                VStack(spacing: Spacing.sm) {
                    if let error = model.signInError {
                        Label(error.message, systemImage: "exclamationmark.triangle")
                            .sonidoText(.body)
                            .foregroundStyle(SonidoColor.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    Button("Sign in with Plex") { model.beginSignIn() }
                        .buttonStyle(.sonidoPrimary(height: Sizes.capsuleLarge))
                }
            }
            Spacer()
        }
        .padding(Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground(palette: .fallback) }
        .animation(.default, value: isAwaitingCode)
    }

    private var isAwaitingCode: Bool {
        if case .awaitingCode = model.phase { true } else { false }
    }

    private func codePanel(_ pin: PlexPIN) -> some View {
        VStack(spacing: Spacing.lg) {
            Text("Go to **plex.tv/link** and enter this code")
                .sonidoText(.body)
                .foregroundStyle(SonidoColor.textSecondary)
                .multilineTextAlignment(.center)
            Text(pin.code)
                .font(.sonido(.display))
                .tracking(Spacing.xs)
                .textSelection(.enabled)
                .accessibilityLabel(pin.code.map(String.init).joined(separator: " "))
            HStack(spacing: Spacing.sm) {
                Link(destination: PlexPIN.linkURL) {
                    Label("Open plex.tv/link", systemImage: "safari")
                }
                .buttonStyle(.sonidoPrimary)
                Button {
                    UIPasteboard.general.string = pin.code
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.sonidoSecondary)
            }
            HStack(spacing: Spacing.xs) {
                ProgressView().tint(SonidoColor.textPrimary)
                Text("Waiting for you to enter the code…")
                    .foregroundStyle(SonidoColor.textTertiary)
            }
            .sonidoText(.caption)
            Button("Cancel", role: .cancel) { model.cancelSignIn() }
                .buttonStyle(.sonidoSecondary)
        }
        .onChange(of: pin.code) { copied = false }
    }
}
```

**STOP & COMMIT**: `feat(ios): Ambient restyle of favorites, mini player, now playing and sign-in`

---

## Step 6: tvOS restyle

- [x] Replace the tvOS files below and add `SonidoTV/TVFocusTile.swift`.
- [x] `scripts/build.sh all` passes.
- [x] tvOS simulator screenshots: Favorites with a focused tile, Now Playing, ambient mode
      (compared against B2-TVFavorites, B-TV and B2-TVAmbient).

#### `SonidoTV/SonidoTVApp.swift`
```swift
import SonidoDesign
import SwiftUI
import UIKit

@main
struct SonidoTVApp: App {
    @State private var model = AppModel(deviceName: UIDevice.current.name)

    init() {
        FontRegistry.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            TVRootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .task { await model.start() }
        }
    }
}
```

#### `SonidoTV/TVRootView.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI

struct TVRootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.phase {
        case .launching, .connecting:
            ProgressView()
                .tint(SonidoColor.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { AmbientBackground() }
        case .signedOut, .awaitingCode:
            TVSignInView()
        case .offline(let error):
            TVOfflineView(error: error)
        case .ready(let session):
            TVMainView(session: session)
                .environment(session.favorites)
                .environment(session.engine)
                .environment(session.ambient)
                .environment(\.artworkLoader, session.artwork)
        }
    }
}

private struct TVOfflineView: View {
    let error: PlexError
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            Image(systemName: "wifi.exclamationmark")
                .font(.sonido(.display))
                .foregroundStyle(SonidoColor.textSecondary)
            Text("Server unavailable").sonidoText(.displayHero)
            Text(error.message)
                .sonidoText(.title)
                .foregroundStyle(SonidoColor.textSecondary)
            HStack(spacing: Spacing.md) {
                Button("Try Again") { Task { await model.start() } }
                    .buttonStyle(.sonidoPrimary)
                Button("Sign Out", role: .destructive) { model.signOut() }
                    .buttonStyle(.sonidoSecondary)
            }
            .padding(.top, Spacing.lg)
        }
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground() }
    }
}
```

#### `SonidoTV/TVMainView.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI

struct TVMainView: View {
    let session: LibrarySession
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsNowPlaying = false

    var body: some View {
        NavigationStack {
            TVFavoritesView(serverName: session.server.name, palettes: session.palettes) { showsNowPlaying = true }
        }
        .fullScreenCover(isPresented: $showsNowPlaying) {
            TVNowPlayingView()
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back to the app while music plays: go straight to Now Playing.
            if phase == .active, engine.isPlaying { showsNowPlaying = true }
        }
        .onChange(of: engine.currentTrack?.artworkPath, initial: true) { _, path in
            session.ambient.follow(path: path)
        }
    }
}
```

#### `SonidoTV/TVFocusTile.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// A favorites tile: artwork that lifts (×1.22), gets a white ring and a tinted shadow when focused.
struct TVFocusTile: View {
    let track: Track
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TileLabel(track: track, isCurrent: isCurrent)
        }
        .buttonStyle(TVFocusTileStyle())
    }
}

private struct TVFocusTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

private struct TileLabel: View {
    let track: Track
    let isCurrent: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        let palette = tint?.palette ?? .fallback
        VStack(alignment: .leading, spacing: Spacing.md) {
            ArtworkView(path: track.artworkPath, size: .medium, shape: .rounded(Radius.artTile))
                .frame(width: Sizes.tile, height: Sizes.tile)
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.artTile, style: .continuous)
                        .strokeBorder(SonidoColor.textPrimary.opacity(0.9), lineWidth: 4)
                        .opacity(isFocused ? 1 : 0)
                }
                .overlay(alignment: .bottomLeading) {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                            .sonidoText(.caption, .semibold)
                            .padding(Spacing.xs)
                            .background(Capsule().fill(palette.groundColor))
                            .padding(Spacing.sm)
                            .accessibilityLabel("Now playing")
                    }
                }
                .sonidoShadow(.art, tint: isFocused ? palette.shadowColor : .clear)
                .scaleEffect(isFocused ? Sizes.tileFocused / Sizes.tile : 1, anchor: .bottom)
            Text(track.title)
                .sonidoText(.caption, .semibold)
                .foregroundStyle(isFocused ? SonidoColor.textPrimary : SonidoColor.textTertiary)
                .lineLimit(1)
                .frame(width: Sizes.tile, alignment: .leading)
        }
        .opacity(isFocused ? 1 : 0.75)
        .animation(Motion.focus, value: isFocused)
    }
}
```

#### `SonidoTV/TVFavoritesView.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI

struct TVFavoritesView: View {
    let serverName: String
    let openNowPlaying: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(FavoritesStore.self) private var favorites
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.scenePhase) private var scenePhase
    @State private var focusTint: AmbientTint
    @State private var heroTrackID: Track.ID?
    @FocusState private var focus: Focus?

    enum Focus: Hashable {
        case play
        case shuffle
        case nowPlaying
        case track(Track.ID)
    }

    init(serverName: String, palettes: PaletteStore, openNowPlaying: @escaping () -> Void) {
        self.serverName = serverName
        self.openNowPlaying = openNowPlaying
        _focusTint = State(initialValue: AmbientTint(store: palettes))
    }

    private var heroTrack: Track? {
        heroTrackID.flatMap { id in favorites.tracks.first { $0.id == id } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar
            Spacer(minLength: Spacing.xxl)
            hero
            if !favorites.tracks.isEmpty {
                tiles.padding(.top, Spacing.lg)
            }
        }
        .padding(.top, Spacing.screenTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { background }
        .overlay { stateOverlay }
        .defaultFocus($focus, .play)
        .onChange(of: favorites.tracks.isEmpty) { _, isEmpty in
            // Play is disabled while loading, so focus first lands elsewhere; move it once
            // there's something to play.
            if !isEmpty { focus = .play }
        }
        .onChange(of: focus) { _, newValue in
            guard case .track(let id) = newValue else { return }
            heroTrackID = id
            focusTint.follow(path: favorites.tracks.first { $0.id == id }?.artworkPath)
        }
        .task { if favorites.state == .idle { await favorites.refresh() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await favorites.refresh() } }
        }
    }

    /// The room follows the focused tile; before any tile was focused, the playing track.
    @ViewBuilder private var background: some View {
        if heroTrackID != nil {
            AmbientBackground(palette: focusTint.palette, animation: Motion.focusTint)
        } else {
            AmbientBackground()
        }
    }

    private var topBar: some View {
        HStack(spacing: Spacing.md) {
            Button {
                engine.play(favorites.tracks)
                openNowPlaying()
            } label: {
                Label("Play", systemImage: "play.fill")
            }
            .buttonStyle(.sonidoPrimary)
            .focused($focus, equals: .play)
            Button {
                engine.play(favorites.tracks, shuffled: true)
                openNowPlaying()
            } label: {
                Label("Shuffle", systemImage: "shuffle")
            }
            .buttonStyle(.sonidoSecondary)
            .focused($focus, equals: .shuffle)
            Spacer()
            if let current = engine.currentTrack {
                Button(action: openNowPlaying) {
                    HStack(spacing: Spacing.sm) {
                        ArtworkView(path: current.artworkPath, size: .small, shape: .round)
                            .frame(width: Sizes.miniRing, height: Sizes.miniRing)
                        Text(current.title).lineLimit(1)
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                    }
                }
                .buttonStyle(.sonidoSecondary(height: Sizes.capsuleLarge))
                .focused($focus, equals: .nowPlaying)
                .accessibilityLabel("Now playing: \(current.title)")
            }
            Menu {
                Button("Sign Out", role: .destructive) { model.signOut() }
            } label: {
                Label(serverName, systemImage: "server.rack")
            }
            .menuStyle(.button)
            .buttonStyle(.sonidoSecondary)
        }
        .disabled(favorites.tracks.isEmpty && engine.currentTrack == nil)
        .padding(.horizontal, Spacing.screen)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(favorites.tracks.isEmpty ? serverName : "\(favorites.tracks.count) favorites")
                .sonidoText(.caption)
                .foregroundStyle(SonidoColor.textSecondary)
            Text(heroTrack?.title ?? "Favorites")
                .sonidoText(.displayHero)
                .lineLimit(1)
            if let heroTrack {
                Text([heroTrack.artist, heroTrack.album].filter { !$0.isEmpty }.joined(separator: " · "))
                    .sonidoText(.title)
                    .foregroundStyle(SonidoColor.textSecondary)
                    .lineLimit(1)
                Text("Press to play · hold for options")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textTertiary)
                    .padding(.top, Spacing.xs)
            }
        }
        .padding(.horizontal, Spacing.screen)
        .animation(Motion.focusTint, value: heroTrackID)
    }

    private var tiles: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .bottom, spacing: Spacing.tileGap) {
                ForEach(Array(favorites.tracks.enumerated()), id: \.element.id) { index, track in
                    TVFocusTile(track: track, isCurrent: engine.currentTrack?.id == track.id) {
                        engine.play(favorites.tracks, at: index)
                        openNowPlaying()
                    }
                    .focused($focus, equals: .track(track.id))
                    .contextMenu {
                        let isFavorite = favorites.isFavorite(track)
                        Button(
                            isFavorite ? "Remove from Favorites" : "Add to Favorites",
                            systemImage: isFavorite ? "heart.slash" : "heart"
                        ) {
                            Task { await favorites.toggleFavorite(track) }
                        }
                    }
                }
            }
            .padding(.top, Spacing.huge)  // room for the focus lift
            .padding(.bottom, Spacing.xxl)
        }
        .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
        .scrollClipDisabled()
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private var stateOverlay: some View {
        if favorites.tracks.isEmpty {
            switch favorites.state {
            case .idle, .loading:
                ProgressView().tint(SonidoColor.textPrimary)
            case .failed(let error):
                VStack(spacing: Spacing.md) {
                    Text("Couldn't load favorites").sonidoText(.title, .semibold)
                    Text(error.message)
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Button("Try Again") { Task { await favorites.refresh() } }
                        .buttonStyle(.sonidoSecondary)
                }
            case .loaded:
                VStack(spacing: Spacing.md) {
                    Image(systemName: "heart")
                        .font(.sonido(.display))
                        .foregroundStyle(SonidoColor.heart)
                    Text("No favorites yet").sonidoText(.title, .semibold)
                    Text("Heart songs in Sonido or any Plex app and they'll show up here.")
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textSecondary)
                }
            }
        }
    }
}
```

#### `SonidoTV/TVNowPlayingView.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI

/// Full-screen Now Playing. After `Motion.ambientIdle` without remote input it fades into
/// ambient mode (artwork, title and a progress line); any input brings the controls back.
struct TVNowPlayingView: View {
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AmbientTint.self) private var tint: AmbientTint?
    @State private var isAmbient = false
    @State private var lastInput = Date()
    @State private var celebrating = false
    @State private var toasts = ToastCenter()

    var body: some View {
        ZStack {
            AmbientBackground()
            if let track = engine.currentTrack {
                if isAmbient {
                    ambientLayout(track).transition(.opacity)
                } else {
                    fullLayout(track).transition(.opacity)
                }
            } else {
                Text("Nothing playing").sonidoText(.title)
            }

            if isAmbient {
                // Invisible, focusable layer: the first click or swipe only wakes the controls.
                Button(action: registerInput) { Color.clear }
                    .buttonStyle(AmbientButtonStyle())
                    .ignoresSafeArea()
            }
        }
        .foregroundStyle(SonidoColor.textPrimary)
        .toastHost(toasts)
        .animation(Motion.chromeFade, value: isAmbient)
        .onPlayPauseCommand {
            engine.togglePlayPause()
            if !isAmbient { registerInput() }
        }
        .onMoveCommand { direction in
            // In ambient mode left/right skip without waking; up/down wake the controls.
            guard isAmbient else { return registerInput() }
            switch direction {
            case .left: engine.previous()
            case .right: engine.next()
            default: registerInput()
            }
        }
        .task(id: lastInput) {
            try? await Task.sleep(for: Motion.ambientIdle)
            if !Task.isCancelled, engine.isPlaying { isAmbient = true }
        }
        .onChange(of: engine.isPlaying) { _, playing in
            if !playing { registerInput() }  // paused: keep controls visible
        }
    }

    private func registerInput() {
        isAmbient = false
        lastInput = Date()
    }

    private var progress: Double {
        engine.duration > 0 ? engine.elapsed / engine.duration : 0
    }

    private var upNext: Track? {
        let queue = engine.queue
        guard let position = queue.position, position + 1 < queue.tracks.count else { return nil }
        return queue.tracks[position + 1]
    }

    private func fullLayout(_ track: Track) -> some View {
        HStack(spacing: Spacing.huge) {
            record(track)
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text("Playing from Favorites")
                    .sonidoText(.caption)
                    .foregroundStyle(SonidoColor.textSecondary)
                Text(track.title)
                    .sonidoText(.display)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                Text(track.artist)
                    .sonidoText(.title)
                    .foregroundStyle(SonidoColor.textSecondary)
                if !track.album.isEmpty {
                    Text(track.album)
                        .sonidoText(.body)
                        .foregroundStyle(SonidoColor.textTertiary)
                }
                TVProgress()
                    .padding(.top, Spacing.xl)
                TVControls(onInput: registerInput, onFavorited: favorited)
                    .padding(.top, Spacing.lg)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Spacing.huge)
    }

    private func record(_ track: Track) -> some View {
        let palette = tint?.palette ?? .fallback
        return ZStack {
            ProgressRing(progress: progress, tint: celebrating ? SonidoColor.heart : SonidoColor.textPrimary)
                .sonidoShadow(.glowHeart, tint: celebrating ? SonidoColor.heart : .clear)
                .animation(.linear(duration: 0.5), value: progress)
            ArtworkView(path: track.artworkPath, size: .large, shape: .round)
                .frame(width: Sizes.nowPlayingArt, height: Sizes.nowPlayingArt)
                .sonidoShadow(.art, tint: palette.shadowColor)
            Circle()
                .fill(palette.groundColor)
                .frame(width: Sizes.spindle, height: Sizes.spindle)
                .overlay(Circle().stroke(SonidoColor.textPrimary.opacity(0.25), lineWidth: Spacing.xs))
                .accessibilityHidden(true)
        }
        .frame(width: Sizes.nowPlayingRing, height: Sizes.nowPlayingRing)
        .animation(.easeInOut(duration: 0.4), value: celebrating)
    }

    private func ambientLayout(_ track: Track) -> some View {
        let palette = tint?.palette ?? .fallback
        return ZStack {
            ZStack {
                Circle()
                    .stroke(SonidoColor.textPrimary.opacity(0.05), lineWidth: 1)
                    .frame(width: Sizes.nowPlayingRing * 1.75, height: Sizes.nowPlayingRing * 1.75)
                Circle()
                    .stroke(SonidoColor.textPrimary.opacity(0.08), lineWidth: 1)
                    .frame(width: Sizes.nowPlayingRing * 1.2, height: Sizes.nowPlayingRing * 1.2)
                ArtworkView(path: track.artworkPath, size: .large, shape: .round)
                    .frame(width: Sizes.nowPlayingArt, height: Sizes.nowPlayingArt)
                    .sonidoShadow(.art, tint: palette.shadowColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: -Spacing.xxl)

            VStack(alignment: .leading, spacing: Spacing.md) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(track.title).sonidoText(.ambientTitle)
                        Text(track.artist)
                            .sonidoText(.body)
                            .foregroundStyle(SonidoColor.textSecondary)
                    }
                    Spacer()
                    if let upNext {
                        Text("Next · \(upNext.title)")
                            .sonidoText(.caption)
                            .foregroundStyle(SonidoColor.textSecondary)
                    }
                }
                ProgressLine(progress: progress)
            }
            .padding(.horizontal, Spacing.huge)
            .padding(.bottom, Spacing.xxl)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func favorited() {
        celebrating = true
        Task {
            try? await Task.sleep(for: Motion.celebration)
            celebrating = false
        }
        toasts.show(ToastMessage("Favorite #\(favorites.favoriteCount)", detail: "synced to Plex", systemImage: "heart.fill"))
    }
}

private struct AmbientButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect)
    }
}

private struct ProgressLine: View {
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(SonidoColor.fillSelected)
                Capsule()
                    .fill(SonidoColor.textPrimary)
                    .frame(width: geometry.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: Spacing.xxs)
        .animation(.linear(duration: 0.5), value: progress)
        .accessibilityHidden(true)
    }
}

private struct TVProgress: View {
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        let duration = max(engine.duration, 1)
        VStack(spacing: Spacing.sm) {
            ProgressLine(progress: engine.elapsed / duration)
            HStack {
                Text(engine.elapsed.playbackTime)
                Spacer()
                Text("-" + (duration - engine.elapsed).playbackTime)
            }
            .font(.sonido(.body).monospacedDigit())
            .foregroundStyle(SonidoColor.textTertiary)
        }
    }
}

private struct TVControls: View {
    let onInput: () -> Void
    let onFavorited: () -> Void
    @Environment(PlaybackEngine.self) private var engine
    @Environment(FavoritesStore.self) private var favorites
    @FocusState private var focused: Control?

    enum Control: Hashable { case previous, playPause, next, shuffle, repeatMode, heart }

    var body: some View {
        HStack(spacing: Spacing.lg) {
            control(.previous, "backward.fill", label: "Previous") { engine.previous() }
            control(
                .playPause, engine.isPlaying ? "pause.fill" : "play.fill", label: engine.isPlaying ? "Pause" : "Play",
                fill: .prominent
            ) {
                engine.togglePlayPause()
            }
            control(.next, "forward.fill", label: "Next") { engine.next() }
            Spacer().frame(width: Spacing.xl)
            control(.shuffle, "shuffle", label: "Shuffle", isActive: engine.isShuffled) { engine.toggleShuffle() }
            control(
                .repeatMode, engine.repeatMode == .one ? "repeat.1" : "repeat", label: "Repeat",
                isActive: engine.repeatMode != .off
            ) { engine.cycleRepeat() }
            if let track = engine.currentTrack {
                let isFavorite = favorites.isFavorite(track)
                Button {
                    onInput()
                    Task {
                        await favorites.toggleFavorite(track)
                        if !isFavorite, favorites.isFavorite(track) { onFavorited() }
                    }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(isFavorite ? SonidoColor.heart : SonidoColor.textPrimary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.sonidoIcon(size: Sizes.transport))
                .focused($focused, equals: .heart)
                .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
            }
        }
        .defaultFocus($focused, .playPause)
        .onChange(of: focused) { onInput() }
    }

    private func control(
        _ id: Control, _ symbol: String, label: String, isActive: Bool = true, fill: IconButtonStyle.Fill = .subtle,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            onInput()
        } label: {
            Image(systemName: symbol).contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.sonidoIcon(size: fill == .prominent ? Sizes.play : Sizes.transport, fill: fill, isActive: isActive))
        .focused($focused, equals: id)
        .accessibilityLabel(label)
    }
}
```

#### `SonidoTV/TVSignInView.swift`
```swift
import SonidoDesign
import SonidoKit
import SwiftUI

struct TVSignInView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Spacing.huge) {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                Image(systemName: "waveform")
                    .font(.sonido(.display))
                    .imageScale(.large)
                Text("Sonido").sonidoText(.display)
                Text("Your Plex music, simply.")
                    .sonidoText(.title)
                    .foregroundStyle(SonidoColor.textSecondary)
            }

            VStack(alignment: .leading, spacing: Spacing.lg) {
                if case .awaitingCode(let pin) = model.phase {
                    Text("On your phone or computer, go to")
                        .sonidoText(.title)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Text("plex.tv/link").sonidoText(.displayHero)
                    Text("and enter this code:")
                        .sonidoText(.title)
                        .foregroundStyle(SonidoColor.textSecondary)
                    Text(pin.code)
                        .font(.sonido(.display))
                        .tracking(Spacing.lg)
                        .padding(.vertical, Spacing.md)
                    HStack(spacing: Spacing.md) {
                        ProgressView().tint(SonidoColor.textPrimary)
                        Text("Waiting for the code…").foregroundStyle(SonidoColor.textTertiary)
                    }
                    .sonidoText(.body)
                    Button("Cancel") { model.cancelSignIn() }
                        .buttonStyle(.sonidoSecondary)
                } else {
                    if let error = model.signInError {
                        Label(error.message, systemImage: "exclamationmark.triangle")
                            .sonidoText(.body)
                            .foregroundStyle(SonidoColor.textSecondary)
                    }
                    Button("Sign in with Plex") { model.beginSignIn() }
                        .buttonStyle(.sonidoPrimary(height: Sizes.capsuleLarge))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Spacing.huge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(SonidoColor.textPrimary)
        .background { AmbientBackground(palette: .fallback) }
        .task {
            // On TV, show a code right away instead of making the user press a button first.
            if case .signedOut = model.phase, model.signInError == nil { model.beginSignIn() }
        }
    }
}
```

**STOP & COMMIT**: `feat(tvos): Ambient restyle of favorites, now playing, ambient mode and sign-in`

---

## Final verification (after step 6)

- [x] `scripts/test.sh` and `scripts/build.sh all` pass with no warnings.
- [x] `grep -rnE 'Color\(red:|\.font\(\.system\(|Color\.black|\.padding\([0-9]' Sonido SonidoTV Shared`
      finds nothing.
- [ ] Simulator checks from the plan's Verification section (real artwork including a very bright
      and a near-black cover, largest Dynamic Type, VoiceOver labels, Reduce Motion).
