import SwiftUI
import WidgetKit

// MARK: - The companion

/// Frames of one animation: the pixel art in Shared/Renders (companion-<art>-0.png,
/// -1.png …, see docs/companion.md), or a placeholder drawn in code if the art is missing.
enum CompanionFrames {
    static let placeholderFrames = 6
    @MainActor private static var cache: [String: [UIImage]] = [:]

    /// How many frames each piece of art has, counted once.
    private static let fileCounts: [String: Int] = {
        var counts: [String: Int] = [:]
        for name in Set(CompanionAnimation.allCases.map(\.art.name)) {
            var count = 0
            while Bundle.main.url(forResource: "companion-\(name)-\(count)", withExtension: "png") != nil { count += 1 }
            counts[name] = count
        }
        return counts
    }()

    /// The art's file names for an animation, in order (empty when there's no art).
    static func names(_ animation: CompanionAnimation) -> [String] {
        let art = animation.art
        let count = fileCounts[art.name] ?? 0
        guard count > 0 else { return [] }
        return (art.frames ?? Array(0..<count)).filter { $0 < count }.map { "companion-\(art.name)-\($0)" }
    }

    /// How many art frames there are for an animation (0 when there's no art yet).
    static func artCount(_ animation: CompanionAnimation) -> Int { names(animation).count }

    /// Frames by file name, `side` points square.
    @MainActor
    static func images(_ names: [String], side: CGFloat) -> [UIImage] {
        names.compactMap { RenderCache.image($0, fitting: CGSize(width: side, height: side)) }
    }

    /// The frames, `side` points square.
    @MainActor
    static func frames(_ animation: CompanionAnimation, side: CGFloat, scale: CGFloat = 2) -> [UIImage] {
        let key = "\(animation.rawValue)@\(Int(side))x\(scale)"
        if let cached = cache[key] { return cached }
        let names = names(animation)
        let images: [UIImage]
        if !names.isEmpty {
            images = names.compactMap { RenderCache.image($0, fitting: CGSize(width: side, height: side)) }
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

/// The companion moving, in the app (where SwiftUI animation runs). When the animation
/// changes it plays the move in between first (standing up, sitting down…).
struct CompanionLive: View {
    let animation: CompanionAnimation
    @State private var clip: [String] = []
    @State private var clipStart = Date.distantPast

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let names = CompanionFrames.names(animation)
            let into = context.date.timeIntervalSince(clipStart)
            let step = Int(into / CompanionTransition.frameTime)
            if into >= 0, step < clip.count, let image = RenderCache.image(clip[step]) {
                Image(uiImage: image).resizable().scaledToFit()
            } else if !names.isEmpty, let image = RenderCache.image(names[Int(t / animation.frameTime) % names.count]) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                CompanionFigure(animation: animation, phase: (t / animation.period).truncatingRemainder(dividingBy: 1))
            }
        }
        .onChange(of: animation) { old, new in
            clip = CompanionTransition.frames(from: old, to: new)
            clipStart = .now
        }
    }
}

// MARK: - Rooms

/// A room for the companion, in its pixel style: the wall, the floor, a window, the room's
/// furniture, and whatever it has put up. Uses room-<name>.png (and room-<name>-night.png)
/// instead when that art is added.
struct CompanionRoomView: View {
    let room: CompanionRoom
    var night = false
    var decor: [CompanionDecor] = []

    private var wall: (Color, Color) {
        switch room {
        case .livingRoom: (Color(red: 0.96, green: 0.88, blue: 0.78), Color(red: 0.92, green: 0.82, blue: 0.7))
        case .bedroom: (Color(red: 0.84, green: 0.83, blue: 0.95), Color(red: 0.77, green: 0.76, blue: 0.9))
        case .kitchen: (Color(red: 0.88, green: 0.95, blue: 0.88), Color(red: 0.8, green: 0.9, blue: 0.8))
        case .office: (Color(red: 0.86, green: 0.91, blue: 0.97), Color(red: 0.78, green: 0.85, blue: 0.94))
        case .garden: (Color(red: 0.62, green: 0.82, blue: 0.97), Color(red: 0.8, green: 0.92, blue: 0.99))
        case .hallway: (Color(red: 0.95, green: 0.91, blue: 0.83), Color(red: 0.89, green: 0.84, blue: 0.74))
        case .tv: (Color(red: 0.24, green: 0.2, blue: 0.3), Color(red: 0.2, green: 0.17, blue: 0.26))
        }
    }

    private var floor: (Color, Color) {
        room == .garden
            ? (Color(red: 0.47, green: 0.72, blue: 0.38), Color(red: 0.4, green: 0.64, blue: 0.33))
            : (Color(red: 0.76, green: 0.58, blue: 0.42), Color(red: 0.68, green: 0.5, blue: 0.36))
    }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            // One pixel of the room is about one pixel of the companion.
            let p = max(1.5, (h / 64).rounded(.down))
            let floorY = (h * 0.8 / p).rounded() * p
            let art = "room-\(room.rawValue)\(night ? "-night" : "")"
            ZStack(alignment: .topLeading) {
                if let image = RenderCache.image(art, fitting: proxy.size) ?? (night ? nil : RenderCache.image("room-\(room.rawValue)", fitting: proxy.size)) {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: w, height: h).clipped()
                } else {
                    drawnRoom(w: w, h: h, p: p, floorY: floorY)
                }
                ForEach(decor) { thing in
                    decoration(thing, w: w, h: h, p: p, floorY: floorY)
                }
                if night { Color(red: 0.05, green: 0.06, blue: 0.2).opacity(room == .garden ? 0.55 : 0.3) }
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }

    @ViewBuilder
    private func drawnRoom(w: CGFloat, h: CGFloat, p: CGFloat, floorY: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            wall.0
            if room != .garden {
                // Wallpaper stripes, two pixels wide.
                HStack(spacing: p * 6) {
                    ForEach(0..<Int(w / (p * 8)) + 1, id: \.self) { _ in
                        Rectangle().fill(wall.1).frame(width: p * 2)
                    }
                }
                .frame(width: w, height: floorY, alignment: .leading)
                .offset(x: p * 3)
                // The window.
                let ww = (w * 0.22 / p).rounded() * p, wh = (h * 0.3 / p).rounded() * p
                ZStack {
                    Rectangle().fill(night ? Color(red: 0.12, green: 0.14, blue: 0.34) : Color(red: 0.62, green: 0.84, blue: 0.98))
                    if night {
                        Rectangle().fill(Color(red: 1, green: 0.94, blue: 0.66)).frame(width: p * 3, height: p * 3)
                            .offset(x: ww * 0.25, y: -wh * 0.25)
                    } else {
                        Rectangle().fill(Color.white.opacity(0.9)).frame(width: p * 6, height: p * 2)
                            .offset(x: -ww * 0.15, y: -wh * 0.2)
                    }
                    Rectangle().fill(Color.white).frame(width: p)
                    Rectangle().fill(Color.white).frame(height: p)
                }
                .frame(width: ww, height: wh)
                .border(Color.white, width: p)
                .offset(x: (w * 0.64 / p).rounded() * p, y: (h * 0.1 / p).rounded() * p)
            } else {
                // A fence along the back.
                VStack(spacing: 0) {
                    Rectangle().fill(Color(red: 0.95, green: 0.9, blue: 0.8)).frame(height: p * 2)
                    Spacer().frame(height: p * 3)
                    Rectangle().fill(Color(red: 0.95, green: 0.9, blue: 0.8)).frame(height: p * 2)
                }
                .frame(width: w)
                .offset(y: floorY - p * 10)
                Rectangle().fill(Color(red: 1, green: 0.88, blue: 0.4)).frame(width: p * 6, height: p * 6)
                    .offset(x: w - p * 14, y: p * 5)
            }
            // The floor: boards (or grass), with a line where it meets the wall.
            VStack(spacing: 0) {
                Rectangle().fill(room == .garden ? floor.1 : Color(red: 0.55, green: 0.4, blue: 0.3)).frame(height: p)
                ForEach(0..<Int((h - floorY) / (p * 4)) + 1, id: \.self) { row in
                    Rectangle().fill(row % 2 == 0 ? floor.0 : floor.1).frame(height: p * 4)
                }
            }
            .frame(width: w, height: h - floorY, alignment: .top)
            .clipped()
            .offset(y: floorY)
            // The furniture, standing on the floor on the right.
            let furniture = room.furniture
            PixelArtView(art: furniture, pixel: p)
                .offset(x: w - CGFloat(furniture.width) * p - p * 4,
                        y: floorY - CGFloat(furniture.height) * p + p * 2)
        }
        .frame(width: w, height: h)
    }

    private func decoration(_ thing: CompanionDecor, w: CGFloat, h: CGFloat, p: CGFloat, floorY: CGFloat) -> some View {
        let spot = CompanionDecorSlot.all[min(thing.slot, CompanionDecorSlot.all.count - 1)]
        let art = thing.item.art
        let aw = CGFloat(art.width) * p, ah = CGFloat(art.height) * p
        let x: CGFloat, y: CGFloat
        switch spot.place {
        case .wall: (x, y) = (w * spot.x - aw / 2, h * spot.y - ah / 2)
        case .ceiling: (x, y) = (w * spot.x - aw / 2, p)
        case .floor:
            // Left corner, or just left of the furniture.
            x = spot.x < 0.5 ? p * 2 : w - CGFloat(room.furniture.width) * p - p * 6 - aw
            y = floorY - ah + p * 2
        case .rug: (x, y) = (w * spot.x - aw / 2, floorY + p * 3)
        }
        return PixelArtView(art: art, pixel: p)
            .offset(x: (x / p).rounded() * p, y: (y / p).rounded() * p)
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
