import SwiftUI

/// Fonts a pass can use. iOS's own, plus open-license ones bundled in Shared/Fonts.
enum PassFont: String, Codable, CaseIterable, Identifiable {
    case classic, condensed, rounded, wide, futura, didot, copperplate
    case typewriter, oldTypewriter
    case brush, script, handwritten, marker

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: "Classic Sans"
        case .condensed: "Condensed"
        case .rounded: "Rounded"
        case .wide: "Wide"
        case .futura: "Futura"
        case .didot: "Didot"
        case .copperplate: "Copperplate"
        case .typewriter: "Typewriter"
        case .oldTypewriter: "Inky Typewriter"
        case .brush: "Ink Brush"
        case .script: "Fine Script"
        case .handwritten: "Handwritten"
        case .marker: "Felt Pen"
        }
    }

    /// Scripts run small and wide faces large, so sizes are evened out.
    private var sizeFactor: CGFloat {
        switch self {
        case .script: 1.55
        case .brush: 1.35
        case .handwritten: 0.8
        case .wide: 0.78
        case .copperplate: 0.95
        case .oldTypewriter: 1.05
        default: 1
        }
    }

    func font(_ size: CGFloat, bold: Bool = false) -> Font {
        let s = size * sizeFactor
        switch self {
        case .classic: return .system(size: s, weight: bold ? .heavy : .semibold)
        case .condensed: return .system(size: s, weight: bold ? .heavy : .semibold).width(.condensed)
        case .rounded: return .system(size: s, weight: bold ? .heavy : .semibold, design: .rounded)
        case .wide: return .custom(bold ? "Syncopate-Bold" : "Syncopate-Regular", fixedSize: s)
        case .futura: return .custom(bold ? "Futura-Bold" : "Futura-Medium", fixedSize: s)
        case .didot: return .custom(bold ? "Didot-Bold" : "Didot", fixedSize: s)
        case .copperplate: return .custom(bold ? "Copperplate-Bold" : "Copperplate", fixedSize: s)
        case .typewriter: return .custom(bold ? "AmericanTypewriter-Bold" : "AmericanTypewriter", fixedSize: s)
        case .oldTypewriter: return .custom("SpecialElite-Regular", fixedSize: s)
        case .brush: return .custom("NanumBrush", fixedSize: s)
        case .script: return .custom("MrsSaintDelafield-Regular", fixedSize: s)
        case .handwritten: return .custom("HomemadeApple-Regular", fixedSize: s)
        case .marker: return .custom("BradleyHandITCTT-Bold", fixedSize: s)
        }
    }

    /// Scripts read poorly in capitals.
    var allowsCapitals: Bool { ![.script, .brush, .handwritten, .marker].contains(self) }
}

/// Paper, ink and accent colors for a pass.
enum PassPalette: String, Codable, CaseIterable, Identifiable {
    case noir, ivory, manila, airline, forest, blush, sky, burgundy, mint, ink, lavender

    var id: String { rawValue }

    var title: String {
        switch self {
        case .noir: "Noir"
        case .ivory: "Ivory"
        case .manila: "Manila"
        case .airline: "Airline"
        case .forest: "Forest"
        case .blush: "Blush"
        case .sky: "Sky"
        case .burgundy: "Burgundy"
        case .mint: "Mint"
        case .ink: "Ink Blue"
        case .lavender: "Lavender"
        }
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    /// Top and bottom of the paper.
    var paper: (Color, Color) {
        switch self {
        case .noir: (Self.rgb(0.13, 0.13, 0.14), Self.rgb(0.06, 0.06, 0.07))
        case .ivory: (Self.rgb(0.98, 0.96, 0.92), Self.rgb(0.92, 0.89, 0.83))
        case .manila: (Self.rgb(0.96, 0.92, 0.81), Self.rgb(0.89, 0.82, 0.67))
        case .airline: (Self.rgb(0.995, 0.995, 0.99), Self.rgb(0.93, 0.93, 0.92))
        case .forest: (Self.rgb(0.13, 0.22, 0.17), Self.rgb(0.07, 0.14, 0.1))
        case .blush: (Self.rgb(0.98, 0.9, 0.88), Self.rgb(0.93, 0.8, 0.78))
        case .sky: (Self.rgb(0.9, 0.95, 0.99), Self.rgb(0.8, 0.88, 0.95))
        case .burgundy: (Self.rgb(0.36, 0.08, 0.12), Self.rgb(0.22, 0.04, 0.07))
        case .mint: (Self.rgb(0.88, 0.96, 0.92), Self.rgb(0.78, 0.9, 0.84))
        case .ink: (Self.rgb(0.1, 0.14, 0.3), Self.rgb(0.05, 0.08, 0.19))
        case .lavender: (Self.rgb(0.93, 0.9, 0.99), Self.rgb(0.84, 0.8, 0.96))
        }
    }

    var ink: Color {
        switch self {
        case .noir, .forest, .burgundy, .ink: Self.rgb(0.95, 0.92, 0.85)
        case .manila: Self.rgb(0.16, 0.13, 0.1)
        case .blush: Self.rgb(0.3, 0.12, 0.15)
        case .sky: Self.rgb(0.07, 0.15, 0.3)
        case .mint: Self.rgb(0.08, 0.22, 0.16)
        case .lavender: Self.rgb(0.2, 0.14, 0.34)
        default: Self.rgb(0.12, 0.12, 0.12)
        }
    }

    var accent: Color {
        switch self {
        case .noir: Self.rgb(0.93, 0.33, 0.24)
        case .ivory, .manila: Self.rgb(0.72, 0.17, 0.13)
        case .airline: Self.rgb(0.06, 0.25, 0.58)
        case .forest, .burgundy, .ink: Self.rgb(0.86, 0.7, 0.4)
        case .blush: Self.rgb(0.78, 0.3, 0.4)
        case .sky: Self.rgb(0.1, 0.4, 0.8)
        case .mint: Self.rgb(0.1, 0.5, 0.38)
        case .lavender: Self.rgb(0.45, 0.3, 0.75)
        }
    }

    var isDark: Bool { [.noir, .forest, .burgundy, .ink].contains(self) }
}

/// How one pass looks: colors and three fonts that can be mixed and matched.
struct PassStyle: Codable, Equatable {
    var palette: PassPalette
    var titleFont: PassFont
    var textFont: PassFont
    var handFont: PassFont
    /// A custom accent color, as red, green, blue (0–1); nil uses the palette's.
    var accentRGB: [Double]?

    var paperTop: Color { palette.paper.0 }
    var paperBottom: Color { palette.paper.1 }
    var ink: Color { palette.ink }
    var muted: Color { palette.ink.opacity(0.55) }
    var accent: Color {
        guard let rgb = accentRGB, rgb.count == 3 else { return palette.accent }
        return Color(red: rgb[0], green: rgb[1], blue: rgb[2])
    }

    static let movie = PassStyle(palette: .noir, titleFont: .condensed, textFont: .classic, handFont: .brush)
    static let library = PassStyle(palette: .manila, titleFont: .oldTypewriter, textFont: .classic, handFont: .brush)
    static let flight = PassStyle(palette: .airline, titleFont: .rounded, textFont: .classic, handFont: .handwritten)
}
