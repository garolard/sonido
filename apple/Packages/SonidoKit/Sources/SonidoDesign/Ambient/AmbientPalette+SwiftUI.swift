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

    /// The background slab colours, composited over the ground (opaque, so overlapping
    /// slabs never make a colour the contrast guard didn't check).
    var slabColors: (primary: Color, secondary: Color, deep: Color) {
        (Color(composite(primary)), Color(composite(secondary)), Color(composite(deep)))
    }

    /// Example rooms for previews.
    static let previewPlum = AmbientPalette(
        dominant: RGBA(hex: 0x6B2D5C), secondary: RGBA(hex: 0xF06543), deep: RGBA(hex: 0x1A0F1C))
    static let previewYellow = AmbientPalette(
        dominant: RGBA(hex: 0xE8C547), secondary: RGBA(hex: 0x2B4D6E), deep: RGBA(hex: 0x40291B))
}
