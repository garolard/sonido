import SwiftUI

/// Type and layout for the lyrics artboards.
public struct LyricsStyle: Equatable, Sendable {
    public let size: CGFloat
    public let backingSize: CGFloat
    public let lineSpacing: CGFloat
    public let anchor: CGFloat
    public let blurStep: CGFloat
    public let dotSize: CGFloat

    public static let phone = LyricsStyle(
        size: 32, backingSize: 20, lineSpacing: 22, anchor: 0.3, blurStep: 0.6, dotSize: 14
    )
    public static let tv = LyricsStyle(
        size: 46, backingSize: 28, lineSpacing: 28, anchor: 0.36, blurStep: 0.8, dotSize: 22
    )

    public var font: Font { .custom(FontName.semibold, size: size, relativeTo: .title) }
    public var backingFont: Font { .custom(FontName.semibold, size: backingSize, relativeTo: .title3) }

    public func scaled(by factor: CGFloat) -> Self {
        Self(
            size: size * factor, backingSize: backingSize * factor, lineSpacing: lineSpacing * factor,
            anchor: anchor, blurStep: blurStep * factor, dotSize: dotSize * factor
        )
    }
}
