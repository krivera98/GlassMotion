import SwiftUI
import WidgetKit

// MARK: - The companion

/// Frames of one animation. Uses the real art when it's in the app
/// (companion-<animation>-0.png, -1.png …, see docs/companion.md); until then, a
/// placeholder drawn in code.
enum CompanionFrames {
    static let placeholderFrames = 6
    @MainActor private static var cache: [String: [UIImage]] = [:]

    /// How many art frames there are for an animation (0 when there's no art yet).
    static func artCount(_ animation: CompanionAnimation) -> Int {
        var count = 0
        while Bundle.main.url(forResource: "companion-\(animation.rawValue)-\(count)", withExtension: "png") != nil {
            count += 1
        }
        return count
    }

    /// The frames, `side` points square.
    @MainActor
    static func frames(_ animation: CompanionAnimation, side: CGFloat, scale: CGFloat = 2) -> [UIImage] {
        let key = "\(animation.rawValue)@\(Int(side))x\(scale)"
        if let cached = cache[key] { return cached }
        let art = artCount(animation)
        let images: [UIImage]
        if art > 0 {
            images = (0..<art).compactMap {
                RenderCache.image("companion-\(animation.rawValue)-\($0)", fitting: CGSize(width: side, height: side))
            }
        } else {
            images = (0..<placeholderFrames).compactMap { index in
                let renderer = ImageRenderer(content: CompanionFigure(animation: animation,
                                                                       phase: Double(index) / Double(placeholderFrames))
                    .frame(width: side, height: side))
                renderer.scale = scale
                return renderer.uiImage
            }
        }
        cache[key] = images
        return images
    }
}

/// The placeholder companion: a round little creature, posed for each animation at
/// `phase` (0 to 1) through its loop.
struct CompanionFigure: View {
    let animation: CompanionAnimation
    var phase: Double = 0

    private let body1 = Color(red: 0.62, green: 0.86, blue: 0.78)
    private let body2 = Color(red: 0.42, green: 0.72, blue: 0.66)
    private let ink = Color(red: 0.16, green: 0.18, blue: 0.24)

    private var wave: Double { sin(phase * 2 * .pi) }

    var body: some View {
        GeometryReader { proxy in
            let s = min(proxy.size.width, proxy.size.height) / 100
            ZStack {
                props(s, front: false)
                creature(s)
                    .offset(x: shiverX * s, y: bobY * s)
                    .rotationEffect(.degrees(animation == .walk ? 5 * wave : 0), anchor: .bottom)
                props(s, front: true)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private var bobY: Double {
        switch animation {
        case .idle, .think, .sun: 1.5 * wave
        case .walk: -abs(wave) * 4
        case .happy: -abs(sin(phase * 2 * .pi)) * 14
        case .alert: -abs(sin(phase * 4 * .pi)) * 4
        case .eat: 3 * max(0, wave)
        case .hungry: 2 + wave
        case .sleep: 3
        default: 0
        }
    }

    private var shiverX: Double { animation == .cold ? 1.5 * sin(phase * 8 * .pi) : 0 }

    private func creature(_ s: CGFloat) -> some View {
        let breathe = animation == .sleep ? 1 + 0.03 * wave : 1
        return ZStack {
            // Ears.
            ForEach([-1.0, 1.0], id: \.self) { side in
                Ellipse().fill(body2)
                    .frame(width: 16 * s, height: 22 * s)
                    .rotationEffect(.degrees(side * 25))
                    .offset(x: side * 22 * s, y: -30 * s)
            }
            // Feet.
            ForEach([-1.0, 1.0], id: \.self) { side in
                Ellipse().fill(body2)
                    .frame(width: 18 * s, height: 10 * s)
                    .offset(x: side * 14 * s,
                            y: (34 - (animation == .walk ? max(0, side * wave) * 5 : 0)) * s)
            }
            // Body and belly.
            Ellipse()
                .fill(LinearGradient(colors: [body1, body2], startPoint: .top, endPoint: .bottom))
                .frame(width: 66 * s, height: 64 * s * breathe)
                .offset(y: 4 * s)
            Ellipse().fill(Color.white.opacity(0.35))
                .frame(width: 38 * s, height: 30 * s)
                .offset(y: 16 * s)
            // Arm, waving.
            if animation == .wave {
                Capsule().fill(body2)
                    .frame(width: 10 * s, height: 24 * s)
                    .offset(y: -10 * s)
                    .rotationEffect(.degrees(-30 + 30 * wave), anchor: .bottom)
                    .offset(x: 32 * s, y: -6 * s)
            }
            face(s)
                .offset(y: animation == .eat ? 4 * max(0, wave) * s : 0)
        }
    }

    @ViewBuilder
    private func face(_ s: CGFloat) -> some View {
        let closed = animation == .sleep || animation == .happy
        let blink = (animation == .idle || animation == .think) && phase > 0.82 && phase < 0.95
        ZStack {
            ForEach([-1.0, 1.0], id: \.self) { side in
                Group {
                    if closed || blink {
                        Capsule().fill(ink).frame(width: 9 * s, height: 2.4 * s)
                            .rotationEffect(.degrees(animation == .happy ? side * -20 : 0))
                    } else {
                        Ellipse().fill(ink)
                            .frame(width: 7 * s, height: (animation == .alert ? 11 : animation == .hungry ? 5 : 9) * s)
                            .overlay(Circle().fill(.white).frame(width: 2.4 * s).offset(x: 1.2 * s, y: -2 * s))
                    }
                }
                .offset(x: side * 12 * s, y: -6 * s)
                // Cheeks.
                Ellipse().fill(Color.pink.opacity(0.45))
                    .frame(width: 9 * s, height: 5 * s)
                    .offset(x: side * 20 * s, y: 3 * s)
            }
            // Mouth.
            if animation == .eat {
                Ellipse().fill(ink).frame(width: 7 * s, height: (3 + 4 * max(0, wave)) * s).offset(y: 5 * s)
            } else if animation == .alert || animation == .cold {
                Ellipse().fill(ink).frame(width: 5 * s, height: 6 * s).offset(y: 6 * s)
            } else if animation == .hungry || animation == .sleep {
                Capsule().fill(ink).frame(width: 6 * s, height: 1.8 * s).offset(y: 6 * s)
            } else {
                Smile().stroke(ink, style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))
                    .frame(width: 10 * s, height: 4 * s).offset(y: 5 * s)
            }
            if animation == .sun {
                // Sunglasses.
                HStack(spacing: 4 * s) {
                    RoundedRectangle(cornerRadius: 3 * s).fill(ink).frame(width: 14 * s, height: 9 * s)
                    RoundedRectangle(cornerRadius: 3 * s).fill(ink).frame(width: 14 * s, height: 9 * s)
                }
                .offset(y: -6 * s)
            }
        }
    }

    @ViewBuilder
    private func props(_ s: CGFloat, front: Bool) -> some View {
        switch (animation, front) {
        case (.sleep, true):
            ForEach(0..<3, id: \.self) { index in
                let t = (phase + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                Text("z")
                    .font(.system(size: (9 + 6 * t) * s, weight: .heavy, design: .rounded))
                    .foregroundStyle(ink.opacity(1 - t))
                    .offset(x: (22 + 14 * t) * s, y: (-24 - 26 * t) * s)
            }
        case (.happy, true):
            ForEach(0..<2, id: \.self) { index in
                let t = (phase + Double(index) / 2).truncatingRemainder(dividingBy: 1)
                Image(systemName: "heart.fill")
                    .font(.system(size: 10 * s))
                    .foregroundStyle(Color.pink.opacity(1 - t))
                    .offset(x: (index == 0 ? -30 : 30) * s, y: (-20 - 24 * t) * s)
            }
        case (.alert, true):
            Text("!")
                .font(.system(size: 22 * s, weight: .black, design: .rounded))
                .foregroundStyle(Color.orange)
                .offset(x: 30 * s, y: (-36 - 3 * abs(wave)) * s)
        case (.think, true):
            HStack(spacing: 3 * s) {
                ForEach(0..<3, id: \.self) { index in
                    Circle().fill(ink.opacity(Int(phase * 3) >= index ? 0.8 : 0.2)).frame(width: 5 * s)
                }
            }
            .offset(x: 30 * s, y: -34 * s)
        case (.rain, true):
            Image(systemName: "umbrella.fill")
                .font(.system(size: 46 * s))
                .foregroundStyle(Color(red: 0.95, green: 0.42, blue: 0.45))
                .offset(x: -4 * s, y: -40 * s)
        case (.rain, false):
            ForEach(0..<6, id: \.self) { index in
                let t = (phase + Double(index) / 6).truncatingRemainder(dividingBy: 1)
                Capsule().fill(Color.blue.opacity(0.5))
                    .frame(width: 2 * s, height: 7 * s)
                    .offset(x: CGFloat(index * 17 - 42) * s, y: (-46 + 80 * t) * s)
            }
        case (.cold, true):
            Capsule().fill(Color(red: 0.85, green: 0.25, blue: 0.3))
                .frame(width: 50 * s, height: 9 * s)
                .offset(y: 15 * s)
            Image(systemName: "snowflake")
                .font(.system(size: 12 * s))
                .foregroundStyle(Color.blue.opacity(0.6))
                .offset(x: -34 * s, y: (-34 + 6 * wave) * s)
        case (.sun, false):
            Image(systemName: "sun.max.fill")
                .font(.system(size: 22 * s))
                .foregroundStyle(Color.yellow)
                .rotationEffect(.degrees(phase * 90))
                .offset(x: 34 * s, y: -36 * s)
        case (.eat, true), (.hungry, true):
            ZStack {
                Ellipse().fill(Color(red: 0.92, green: 0.5, blue: 0.35)).frame(width: 30 * s, height: 10 * s)
                if animation == .eat {
                    Circle().fill(Color(red: 0.6, green: 0.38, blue: 0.2)).frame(width: 6 * s).offset(x: -6 * s, y: -4 * s)
                    Circle().fill(Color(red: 0.6, green: 0.38, blue: 0.2)).frame(width: 6 * s).offset(x: 4 * s, y: -5 * s)
                }
            }
            .offset(x: 28 * s, y: 38 * s)
        default:
            EmptyView()
        }
    }
}

private struct Smile: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.maxY * 1.6))
        return path
    }
}

/// The companion moving, in the app (where SwiftUI animation runs).
struct CompanionLive: View {
    let animation: CompanionAnimation

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let phase = (t / animation.period).truncatingRemainder(dividingBy: 1)
            let art = CompanionFrames.artCount(animation)
            if art > 0, let image = RenderCache.image("companion-\(animation.rawValue)-\(Int(phase * Double(art)) % art)") {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                CompanionFigure(animation: animation, phase: phase)
            }
        }
    }
}

// MARK: - Rooms

/// A room for the companion: the wall, the floor, a window and a piece of furniture.
/// Uses room-<name>.png (and room-<name>-night.png) when the art is added.
struct CompanionRoomView: View {
    let room: CompanionRoom
    var night = false

    private var wall: (Color, Color) {
        switch room {
        case .livingRoom: (Color(red: 0.98, green: 0.9, blue: 0.8), Color(red: 0.95, green: 0.83, blue: 0.7))
        case .bedroom: (Color(red: 0.86, green: 0.85, blue: 0.97), Color(red: 0.76, green: 0.75, blue: 0.92))
        case .kitchen: (Color(red: 0.9, green: 0.97, blue: 0.9), Color(red: 0.8, green: 0.92, blue: 0.82))
        case .office: (Color(red: 0.88, green: 0.93, blue: 0.98), Color(red: 0.78, green: 0.86, blue: 0.95))
        case .garden: (Color(red: 0.72, green: 0.87, blue: 0.98), Color(red: 0.86, green: 0.95, blue: 0.99))
        case .hallway: (Color(red: 0.96, green: 0.93, blue: 0.86), Color(red: 0.9, green: 0.86, blue: 0.77))
        }
    }

    private var floor: Color {
        room == .garden ? Color(red: 0.5, green: 0.75, blue: 0.4) : Color(red: 0.78, green: 0.62, blue: 0.46)
    }

    private var furniture: String {
        switch room {
        case .livingRoom: "sofa.fill"
        case .bedroom: "bed.double.fill"
        case .kitchen: "refrigerator.fill"
        case .office: "desktopcomputer"
        case .garden: "tree.fill"
        case .hallway: "door.left.hand.closed"
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let art = "room-\(room.rawValue)\(night ? "-night" : "")"
            if let image = RenderCache.image(art, fitting: proxy.size) ?? (night ? nil : RenderCache.image("room-\(room.rawValue)", fitting: proxy.size)) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: w, height: h).clipped()
            } else {
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [wall.0, wall.1], startPoint: .top, endPoint: .bottom)
                    if room != .garden {
                        // The window.
                        RoundedRectangle(cornerRadius: 6)
                            .fill(night
                                  ? LinearGradient(colors: [Color(red: 0.1, green: 0.12, blue: 0.3), Color(red: 0.2, green: 0.2, blue: 0.45)], startPoint: .top, endPoint: .bottom)
                                  : LinearGradient(colors: [Color(red: 0.55, green: 0.8, blue: 0.98), Color(red: 0.85, green: 0.94, blue: 1)], startPoint: .top, endPoint: .bottom))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white, lineWidth: 4))
                            .overlay(Rectangle().fill(Color.white).frame(width: 3))
                            .overlay(alignment: .topTrailing) {
                                if night {
                                    Image(systemName: "moon.fill").foregroundStyle(Color.yellow.opacity(0.85))
                                        .font(.system(size: h * 0.07)).padding(6)
                                }
                            }
                            .frame(width: w * 0.24, height: h * 0.3)
                            .offset(x: w * 0.7, y: h * 0.12)
                    } else if night {
                        Color(red: 0.08, green: 0.1, blue: 0.25).opacity(0.85)
                    }
                    Image(systemName: furniture)
                        .resizable().scaledToFit()
                        .foregroundStyle(Color.black.opacity(0.12))
                        .frame(width: w * 0.3, height: h * 0.3)
                        .offset(x: w * 0.66, y: h * 0.48)
                    // The floor.
                    Rectangle().fill(floor)
                        .frame(width: w, height: h * 0.2)
                        .offset(y: h * 0.8)
                    if night && room != .garden {
                        Color.black.opacity(0.28)
                    }
                }
                .frame(width: w, height: h)
            }
        }
    }
}

// MARK: - Speech bubble

struct CompanionBubble: View {
    let text: String
    var urgent = false
    var fontSize: CGFloat = 13

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .semibold, design: .rounded))
            .foregroundStyle(Color(red: 0.16, green: 0.18, blue: 0.24))
            .multilineTextAlignment(.leading)
            .lineLimit(3)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.94))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(urgent ? Color.orange : Color.black.opacity(0.08), lineWidth: urgent ? 2 : 1))
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
            )
    }
}
