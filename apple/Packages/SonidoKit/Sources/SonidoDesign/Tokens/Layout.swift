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
    /// `SonidoToggleStyle`'s capsule.
    public static let toggleWidth: CGFloat = 52
    public static let toggleHeight: CGFloat = 32
    public static let lyricsPlay: CGFloat = 52
    /// Mini player artwork + ring inside the system tab accessory.
    public static let miniRing: CGFloat = 40
    public static let tile: CGFloat = 180
    public static let tileFocused: CGFloat = 220
    /// iOS search result tiles.
    public static let artistTile: CGFloat = 104
    public static let albumTile: CGFloat = 140
    #if os(tvOS)
    public static let artistArt: CGFloat = 240
    public static let albumArt: CGFloat = 320
    #else
    public static let artistArt: CGFloat = 128
    public static let albumArt: CGFloat = 192
    #endif

    #if os(tvOS)
    public static let nowPlayingArt: CGFloat = 380
    public static let nowPlayingRing: CGFloat = 440
    public static let ringWidth: CGFloat = 5
    public static let lyricsArt: CGFloat = 252
    public static let lyricsRing: CGFloat = 300
    public static let lyricsMetadata: CGFloat = 360
    public static let lyricsReferenceHeight: CGFloat = 720
    #else
    public static let nowPlayingArt: CGFloat = 272
    public static let nowPlayingRing: CGFloat = 320
    public static let ringWidth: CGFloat = 4
    #endif
}
