import SwiftUI

/// Fixed colour tokens (`docs/design.md` › Colour). Room colours come from `AmbientPalette`.
public enum SonidoColor {
    public static let textPrimary = Color(hex: 0xF3F7F8)
    /// Opacities rather than greys, so secondary text picks up the room's tint.
    public static let textSecondary = textPrimary.opacity(0.85)
    public static let textTertiary = textPrimary.opacity(0.68)
    public static let fillSubtle = textPrimary.opacity(0.12)
    public static let fillSelected = textPrimary.opacity(0.16)
    public static let lyricsVeil: Double = 0.4
    /// Rows that can't play right now (offline and not downloaded): the whole row fades.
    public static let unavailable: Double = 0.4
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
