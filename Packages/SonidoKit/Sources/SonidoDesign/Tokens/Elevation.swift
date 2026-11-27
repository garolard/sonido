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
