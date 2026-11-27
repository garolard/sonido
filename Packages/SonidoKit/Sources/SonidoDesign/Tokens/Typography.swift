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
