import SwiftUI
import WidgetKit

/// Small things to put on a board. Any picture named `decor-<name>.png` in Shared/Renders
/// joins the list by itself (cut out from the photos in mockups/, with a transparent
/// background); a few simple ones are drawn here too. People can also use their own
/// cut-out picture.
enum BoardDecorations {
    struct Entry: Identifiable, Hashable {
        let id: String
        let title: String
    }

    /// A decoration made from the person's own picture (its file is the item's first photo).
    static let cutout = "cutout"

    static let drawn: [Entry] = [
        Entry(id: "heart", title: "Heart Sticker"),
        Entry(id: "star", title: "Felt Star"),
        Entry(id: "bow", title: "Ribbon Bow"),
        Entry(id: "pearls", title: "Pearl String"),
        Entry(id: "sparkle", title: "Sparkle"),
    ]

    /// Pictures in the bundle named decor-*.png, as "asset:<name>".
    static let assets: [Entry] = {
        let paths = Bundle.main.paths(forResourcesOfType: "png", inDirectory: nil)
        return paths.map { ($0 as NSString).lastPathComponent }
            .filter { $0.hasPrefix("decor-") && !$0.contains("@") }
            .map { String($0.dropFirst(6).dropLast(4)) }
            .sorted()
            .map { Entry(id: "asset:\($0)", title: $0.replacingOccurrences(of: "-", with: " ").capitalized) }
    }()

    static var all: [Entry] { assets + drawn }

    private static func image(for id: String) -> UIImage? {
        guard id.hasPrefix("asset:") else { return nil }
        return RenderCache.image("decor-\(id.dropFirst(6)).png", fitting: CGSize(width: 110, height: 110))
    }

    /// How long the long side of each picture is on a large widget; others are 64 points.
    private static let lengths: [String: CGFloat] = [
        "asset:cross-necklace": 104, "asset:bead-necklace": 100, "asset:eucalyptus": 86, "asset:daisy": 80,
        "asset:cat-stamp": 50, "asset:butterfly-stamp": 50, "asset:pressed-leaves": 92,
    ]

    /// Size on a large widget: pictures keep their shape.
    static func size(of id: String) -> CGSize {
        if let image = image(for: id), image.size.width > 0, image.size.height > 0 {
            let k = (lengths[id] ?? 64) / max(image.size.width, image.size.height)
            return CGSize(width: image.size.width * k, height: image.size.height * k)
        }
        switch id {
        case "bow": return CGSize(width: 62, height: 52)
        case "pearls": return CGSize(width: 120, height: 40)
        case "flower": return CGSize(width: 46, height: 62)
        case "sparkle": return CGSize(width: 30, height: 30)
        case cutout: return CGSize(width: 70, height: 70)
        default: return CGSize(width: 44, height: 42)
        }
    }

    @ViewBuilder
    static func view(_ id: String, size: CGSize, cutout picture: UIImage?, rendering: WidgetAccentedRenderingMode) -> some View {
        if id == cutout, let picture {
            Image(uiImage: picture)
                .resizable()
                .widgetAccentedRenderingMode(rendering)
                .scaledToFit()
                .shadow(color: .black.opacity(0.35), radius: size.width * 0.03, x: size.width * 0.01, y: size.width * 0.03)
        } else if let image = image(for: id) {
            Image(uiImage: image)
                .resizable()
                .widgetAccentedRenderingMode(rendering)
                .scaledToFit()
        } else {
            DrawnDecoration(id: id, size: size)
        }
    }
}

/// Stand-ins for the decorations, drawn with shapes.
struct DrawnDecoration: View {
    let id: String
    let size: CGSize

    var body: some View {
        let s = min(size.width, size.height)
        Group {
            switch id {
            case "heart":
                HeartShape()
                    .fill(LinearGradient(colors: [Color(red: 0.95, green: 0.25, blue: 0.3), Color(red: 0.75, green: 0.1, blue: 0.18)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(HeartShape().stroke(.white, lineWidth: s * 0.08))
                    .shadow(color: .black.opacity(0.35), radius: s * 0.04, x: s * 0.02, y: s * 0.05)
            case "star":
                StarShape(points: 5, inner: 0.48)
                    .fill(Color(red: 0.5, green: 0.07, blue: 0.12))
                    .overlay(StarShape(points: 5, inner: 0.48).stroke(Color(red: 0.36, green: 0.04, blue: 0.08), style: StrokeStyle(lineWidth: s * 0.03, dash: [s * 0.03, s * 0.025])).padding(s * 0.05))
                    .shadow(color: .black.opacity(0.35), radius: s * 0.04, x: s * 0.02, y: s * 0.05)
            case "bow":
                bow(s)
            case "pearls":
                pearls
            case "flower":
                flowers(s)
            case "sparkle":
                StarShape(points: 4, inner: 0.28)
                    .fill(LinearGradient(colors: [.white, Color(red: 0.85, green: 0.88, blue: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: .black.opacity(0.3), radius: s * 0.05, x: s * 0.02, y: s * 0.04)
            default:
                Circle().fill(Color.white.opacity(0.6))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func bow(_ s: CGFloat) -> some View {
        let ribbon = LinearGradient(colors: [Color(white: 0.2), Color(white: 0.04)], startPoint: .top, endPoint: .bottom)
        return ZStack {
            // Tails.
            Path { path in
                path.move(to: CGPoint(x: size.width * 0.48, y: size.height * 0.45))
                path.addLine(to: CGPoint(x: size.width * 0.3, y: size.height))
                path.addLine(to: CGPoint(x: size.width * 0.4, y: size.height * 0.95))
                path.addLine(to: CGPoint(x: size.width * 0.52, y: size.height * 0.5))
                path.addLine(to: CGPoint(x: size.width * 0.62, y: size.height * 0.97))
                path.addLine(to: CGPoint(x: size.width * 0.72, y: size.height * 0.92))
                path.addLine(to: CGPoint(x: size.width * 0.54, y: size.height * 0.44))
            }
            .fill(ribbon)
            // Loops.
            Ellipse().fill(ribbon)
                .frame(width: size.width * 0.42, height: size.height * 0.38)
                .rotationEffect(.degrees(-18))
                .position(x: size.width * 0.28, y: size.height * 0.32)
            Ellipse().fill(ribbon)
                .frame(width: size.width * 0.42, height: size.height * 0.38)
                .rotationEffect(.degrees(18))
                .position(x: size.width * 0.72, y: size.height * 0.32)
            Ellipse().fill(Color(white: 0.3))
                .frame(width: size.width * 0.16, height: size.height * 0.22)
                .position(x: size.width * 0.5, y: size.height * 0.38)
        }
        .shadow(color: .black.opacity(0.4), radius: s * 0.04, x: s * 0.02, y: s * 0.05)
    }

    private var pearls: some View {
        let count = 11
        let d = size.width / CGFloat(count) * 0.95
        return ZStack {
            ForEach(0..<count, id: \.self) { index in
                let t = CGFloat(index) / CGFloat(count - 1)
                Circle()
                    .fill(RadialGradient(colors: [.white, Color(red: 0.93, green: 0.9, blue: 0.84), Color(red: 0.72, green: 0.68, blue: 0.62)],
                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.6))
                    .frame(width: d, height: d)
                    .shadow(color: .black.opacity(0.35), radius: d * 0.12, x: d * 0.06, y: d * 0.12)
                    .position(x: d / 2 + t * (size.width - d), y: d / 2 + sin(t * .pi) * (size.height - d))
            }
        }
    }

    private func flowers(_ s: CGFloat) -> some View {
        ZStack {
            // Stems.
            ForEach(0..<3, id: \.self) { index in
                Path { path in
                    path.move(to: CGPoint(x: size.width * 0.5, y: size.height))
                    path.addQuadCurve(to: CGPoint(x: size.width * (0.3 + 0.2 * CGFloat(index)), y: size.height * 0.3),
                                      control: CGPoint(x: size.width * 0.5, y: size.height * 0.6))
                }
                .stroke(Color(red: 0.4, green: 0.55, blue: 0.3), lineWidth: s * 0.04)
            }
            ForEach(0..<9, id: \.self) { index in
                let angle = Double(index) * 0.7
                Circle()
                    .fill(Color(red: 0.98, green: 0.97, blue: 0.9))
                    .overlay(Circle().fill(Color(red: 0.95, green: 0.85, blue: 0.5)).scaleEffect(0.35))
                    .frame(width: s * 0.26, height: s * 0.26)
                    .position(x: size.width * 0.5 + CGFloat(cos(angle)) * s * 0.28 * CGFloat(index % 3 + 1) / 3,
                              y: size.height * 0.3 + CGFloat(sin(angle)) * s * 0.2 * CGFloat(index % 3 + 1) / 3)
            }
        }
        .shadow(color: .black.opacity(0.3), radius: s * 0.03, x: s * 0.02, y: s * 0.04)
    }
}

struct HeartShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY - h * 0.04))
        path.addCurve(to: CGPoint(x: rect.minX + w * 0.04, y: rect.minY + h * 0.32),
                      control1: CGPoint(x: rect.minX + w * 0.3, y: rect.maxY - h * 0.25),
                      control2: CGPoint(x: rect.minX, y: rect.minY + h * 0.55))
        path.addArc(center: CGPoint(x: rect.minX + w * 0.27, y: rect.minY + h * 0.28), radius: w * 0.235,
                    startAngle: .degrees(170), endAngle: .degrees(-20), clockwise: false)
        path.addArc(center: CGPoint(x: rect.maxX - w * 0.27, y: rect.minY + h * 0.28), radius: w * 0.235,
                    startAngle: .degrees(200), endAngle: .degrees(10), clockwise: false)
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY - h * 0.04),
                      control1: CGPoint(x: rect.maxX, y: rect.minY + h * 0.55),
                      control2: CGPoint(x: rect.maxX - w * 0.3, y: rect.maxY - h * 0.25))
        path.closeSubpath()
        return path
    }
}

struct StarShape: Shape {
    var points: Int
    /// The inner corners' distance from the middle, as a fraction of the outer.
    var inner: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        var path = Path()
        for index in 0..<(points * 2) {
            let radius = index % 2 == 0 ? outer : outer * inner
            let angle = Double(index) * .pi / Double(points) - .pi / 2
            let point = CGPoint(x: center.x + CGFloat(cos(angle)) * radius, y: center.y + CGFloat(sin(angle)) * radius)
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}
