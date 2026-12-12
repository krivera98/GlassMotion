import SwiftUI

/// A small set of colors any widget can be dressed in, chosen in Edit Widget. Each kind of
/// widget reads it its own way: paper and camera bodies for frames, the palette for passes,
/// the dome's metal for the sky map.
enum ThemeColor: String, CaseIterable, Codable {
    case original, white, black, pink, mint, blue, yellow, lavender

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    /// Photo paper, top and bottom; nil keeps the original white.
    var paper: (Color, Color)? {
        switch self {
        case .original: nil
        case .white: (Self.rgb(0.995, 0.995, 0.995), Self.rgb(0.975, 0.975, 0.975))
        case .black: (Self.rgb(0.14, 0.14, 0.15), Self.rgb(0.08, 0.08, 0.09))
        case .pink: (Self.rgb(0.99, 0.86, 0.9), Self.rgb(0.96, 0.79, 0.85))
        case .mint: (Self.rgb(0.85, 0.96, 0.9), Self.rgb(0.77, 0.92, 0.85))
        case .blue: (Self.rgb(0.84, 0.91, 0.99), Self.rgb(0.75, 0.85, 0.97))
        case .yellow: (Self.rgb(0.99, 0.95, 0.74), Self.rgb(0.97, 0.9, 0.62))
        case .lavender: (Self.rgb(0.9, 0.87, 0.99), Self.rgb(0.83, 0.79, 0.97))
        }
    }

    /// Ink on that paper.
    var ink: Color {
        self == .black ? Self.rgb(0.93, 0.92, 0.9) : Self.rgb(0.14, 0.15, 0.2)
    }

    /// Multiplied over silver camera bodies and tape; nil leaves them as rendered.
    var tint: Color? {
        switch self {
        case .original, .white: nil
        case .black: Self.rgb(0.3, 0.3, 0.33)
        case .pink: Self.rgb(1, 0.76, 0.85)
        case .mint: Self.rgb(0.72, 0.96, 0.85)
        case .blue: Self.rgb(0.7, 0.84, 1)
        case .yellow: Self.rgb(1, 0.92, 0.58)
        case .lavender: Self.rgb(0.84, 0.77, 1)
        }
    }

    /// The pass palette this color stands for; nil keeps the pass's own.
    var palette: PassPalette? {
        switch self {
        case .original: nil
        case .white: .airline
        case .black: .noir
        case .pink: .blush
        case .mint: .mint
        case .blue: .sky
        case .yellow: .manila
        case .lavender: .lavender
        }
    }

    /// The sky dome's metal, as red, green, blue.
    var metal: (Double, Double, Double) {
        switch self {
        case .original: (0.62, 0.52, 0.38)
        case .white: (0.86, 0.86, 0.88)
        case .black: (0.24, 0.24, 0.26)
        case .pink: (0.84, 0.58, 0.58)
        case .mint: (0.46, 0.7, 0.6)
        case .blue: (0.5, 0.64, 0.84)
        case .yellow: (0.88, 0.72, 0.36)
        case .lavender: (0.68, 0.6, 0.86)
        }
    }
}

/// A small set of fonts any widget can use.
enum ThemeFont: String, CaseIterable, Codable {
    case original, rounded, serif, typewriter, handwritten, wide

    var passFont: PassFont? {
        switch self {
        case .original: nil
        case .rounded: .rounded
        case .serif: .didot
        case .typewriter: .oldTypewriter
        case .handwritten: .handwritten
        case .wide: .wide
        }
    }

    /// The font at a size, or nil for the original.
    func font(_ size: CGFloat, bold: Bool = false) -> Font? {
        passFont?.font(size, bold: bold)
    }
}

/// How a framed photo is dressed.
struct FrameTheme {
    var color: ThemeColor = .original
    var font: ThemeFont = .original
    /// Written on the polaroid's bottom strip when a font is chosen.
    var caption = ""
}

extension PassStyle {
    /// This style with a widget's color and font choices on top.
    func themed(_ color: ThemeColor, _ font: ThemeFont) -> PassStyle {
        var style = self
        if let palette = color.palette {
            style.palette = palette
            style.accentRGB = nil
        }
        if let passFont = font.passFont {
            style.titleFont = passFont
            if font == .handwritten {
                style.handFont = .handwritten
            } else {
                style.textFont = passFont == .wide ? .classic : passFont
            }
        }
        return style
    }
}
