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
