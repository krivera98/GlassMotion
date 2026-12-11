import SwiftUI
import WidgetKit

/// Frames drawn around the picture in the GIF & Video widget.
enum PhotoFrameStyle: String, CaseIterable, Identifiable {
    case plain, tapedPolaroid, pinnedPolaroid, photoStack, filmStrip, camera

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plain: "No Frame"
        case .tapedPolaroid: "Taped Polaroid"
        case .pinnedPolaroid: "Pinned Polaroid"
        case .photoStack: "Photo Stack"
        case .filmStrip: "Film Strip"
        case .camera: "Camera"
        }
    }

    /// How many copies of the picture the frame shows at this size (polaroids side by side,
    /// film cells). Each copy plays its animation from a different point.
    func cellCount(for size: CGSize) -> Int {
        let wide = size.width > size.height * 1.6
        switch self {
        case .tapedPolaroid, .pinnedPolaroid: return wide ? 2 : 1
        case .filmStrip: return wide ? 3 : 2
        default: return 1
        }
    }
}

/// What shows behind a framed picture on the Default Home Screen. On a Clear or Tinted
/// Home Screen iOS removes it and the frame sits right on the glass.
enum FrameBackdrop: String, CaseIterable, Identifiable {
    case dark, light, cork

    var id: String { rawValue }

    @ViewBuilder
    var view: some View {
        switch self {
        case .dark: Color(white: 0.09)
        case .light: Color(red: 0.93, green: 0.91, blue: 0.87)
        case .cork: CorkBoard()
        }
    }
}

/// A picture in a frame. `photo(cell)` gives the picture for each copy the frame shows;
/// `stills` are used, faded, for the old photos at the back of the stack.
struct PhotoFrameView<Photo: View>: View {
    let style: PhotoFrameStyle
    /// Width / height of the picture.
    let photoAspect: CGFloat
    var rendering: WidgetAccentedRenderingMode = .fullColor
    var stills: [UIImage] = []
    @ViewBuilder let photo: (Int) -> Photo

    var body: some View {
        GeometryReader { geometry in
            content(size: geometry.size)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    @ViewBuilder
    private func content(size: CGSize) -> some View {
        let unit = min(size.width, size.height) / 170
        switch style {
        case .plain:
            photo(0)
        case .tapedPolaroid, .pinnedPolaroid:
            let count = style.cellCount(for: size)
            let width = size.width / CGFloat(count)
            ZStack {
                ForEach(0..<count, id: \.self) { cell in
                    let box = CGRect(x: width * CGFloat(cell), y: 0, width: width, height: size.height)
                        .insetBy(dx: 14 * unit, dy: 16 * unit)
                        .offsetBy(dx: 0, dy: 3 * unit)
                    let angles: [Double] = style == .pinnedPolaroid ? [4, -3.5] : [-3, 3.5]
                    let decor: CardDecor = style == .pinnedPolaroid ? .pin
                        : (cell % 2 == 0 ? .topTape : .cornerTapes)
                    polaroid(box: box, angle: angles[cell % 2], decor: decor, seed: UInt64(cell + 1), photo: photo(cell))
                }
            }
        case .photoStack:
            photoStack(size: size, unit: unit)
        case .filmStrip:
            filmStrip(size: size, unit: unit)
        case .camera:
            camera(size: size, unit: unit)
        }
    }

    // MARK: Polaroids

    private func polaroid(box: CGRect, angle: Double, decor: CardDecor, seed: UInt64, photo: Photo) -> some View {
        let slotAspect = min(1.25, max(0.8, photoAspect))
        let cardWidth = min(box.width, box.height / (0.89 / slotAspect + 0.255))
        let border = cardWidth * 0.055
        let slot = CGRect(x: border, y: border, width: cardWidth - border * 2,
                          height: (cardWidth - border * 2) / slotAspect)
        let card = CGSize(width: cardWidth, height: slot.maxY + cardWidth * 0.2)
        return FramedCard(card: card, slot: slot, paper: .polaroid, decor: decor,
                          rendering: rendering, seed: seed, photo: photo)
            .rotationEffect(.degrees(angle))
            .position(x: box.midX, y: box.midY)
    }

    // MARK: Photo stack

    @ViewBuilder
    private func photoStack(size: CGSize, unit: CGFloat) -> some View {
        let box = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.13, dy: size.height * 0.13)
        let slotAspect = min(1.7, max(0.7, photoAspect))
        let cardWidth = min(box.width, box.height / (0.91 / slotAspect + 0.09))
        let border = cardWidth * 0.045
        let slot = CGRect(x: border, y: border, width: cardWidth - border * 2,
                          height: (cardWidth - border * 2) / slotAspect)
        let card = CGSize(width: cardWidth, height: slot.maxY + border)
        // On wide widgets the photos underneath fan out to the sides.
        let spread = size.width > size.height * 1.6 ? size.width * 0.17 / unit : 0
        let backs: [(angle: Double, dx: CGFloat, dy: CGFloat)] = [(8, 5 + spread, -3), (-6, -6 - spread, 2)]
        ZStack {
            ForEach(0..<backs.count, id: \.self) { index in
                let back = backs[index]
                FramedCard(card: card, slot: slot, paper: .old, decor: .none, rendering: rendering,
                           seed: UInt64(10 + index), photo: oldPhoto(index))
                    .rotationEffect(.degrees(back.angle))
                    .position(x: box.midX + back.dx * unit, y: box.midY + back.dy * unit)
            }
            FramedCard(card: card, slot: slot, paper: .print, decor: .none, rendering: rendering,
                       seed: 3, photo: photo(0))
                .rotationEffect(.degrees(-1.5))
                .position(x: box.midX, y: box.midY)
        }
    }

    /// A faded, sepia copy of one of the frames, for the photos underneath.
    @ViewBuilder
    private func oldPhoto(_ index: Int) -> some View {
        if stills.isEmpty {
            Color(red: 0.6, green: 0.5, blue: 0.38)
        } else {
            let image = stills[min(stills.count - 1, (index + 1) * stills.count / 3)]
            Image(uiImage: image)
                .resizable()
                .widgetAccentedRenderingMode(rendering)
                .scaledToFill()
                .grayscale(1)
                .colorMultiply(Color(red: 1, green: 0.88, blue: 0.7))
                .opacity(0.8)
        }
    }

    // MARK: Film strip

    /// The strip's size, where each picture goes on it, and the width of the sprocket bands.
    private static func filmGeometry(size: CGSize, count: Int) -> (strip: CGSize, cells: [CGRect], band: CGFloat) {
        var length = size.width * 1.2
        var gap = length * 0.02
        var cellWidth = (length - gap * CGFloat(count + 1)) / CGFloat(count)
        var cellHeight = cellWidth / 1.5
        let maxHeight = size.height * 0.8
        if cellHeight * 1.48 > maxHeight {
            // Too tall: shrink the cells, and the strip no longer runs off the sides.
            cellHeight = maxHeight / 1.48
            cellWidth = cellHeight * 1.5
            gap = cellWidth * 0.04
            length = cellWidth * CGFloat(count) + gap * CGFloat(count + 1)
        }
        let band = cellHeight * 0.24
        let cells = (0..<count).map { index in
            CGRect(x: gap + CGFloat(index) * (cellWidth + gap), y: band, width: cellWidth, height: cellHeight)
        }
        return (CGSize(width: length, height: cellHeight + band * 2), cells, band)
    }

    @ViewBuilder
    private func filmStrip(size: CGSize, unit: CGFloat) -> some View {
        let count = style.cellCount(for: size)
        let angle: Double = size.width <= size.height * 1.6 ? -8 : -3
        let geometry = Self.filmGeometry(size: size, count: count)
        let strip = geometry.strip, cells = geometry.cells, finalBand = geometry.band
        ZStack(alignment: .topLeading) {
            Image(size: strip) { context in
                FramePainter.filmStrip(in: &context, size: strip, cells: cells, band: finalBand)
            }
            .widgetAccentedRenderingMode(rendering)
            ForEach(0..<count, id: \.self) { index in
                photo(index)
                    .frame(width: cells[index].width, height: cells[index].height)
                    .clipped()
                    .offset(x: cells[index].minX, y: cells[index].minY)
            }
            Image(size: strip) { context in
                for cell in cells { FramePainter.gloss(in: &context, rect: cell, strength: 0.6) }
            }
            .widgetAccentedRenderingMode(rendering)
        }
        .frame(width: strip.width, height: strip.height, alignment: .topLeading)
        .compositingGroup()
        .shadow(color: .black.opacity(0.5), radius: 1, y: 1)
        .shadow(color: .black.opacity(0.35), radius: 6 * unit, y: 4 * unit)
        .rotationEffect(.degrees(angle))
        .position(x: size.width / 2, y: size.height / 2)
    }

    // MARK: Camera

    @ViewBuilder
    private func camera(size: CGSize, unit: CGFloat) -> some View {
        let layout = FramePainter.CameraLayout(size: size)
        ZStack(alignment: .topLeading) {
            Image(size: size) { context in
                FramePainter.cameraBody(in: &context, layout: layout)
            }
            .widgetAccentedRenderingMode(rendering)
            photo(0)
                .frame(width: layout.lcd.width, height: layout.lcd.height)
                .clipped()
                .offset(x: layout.lcd.minX, y: layout.lcd.minY)
            Image(size: size) { context in
                FramePainter.gloss(in: &context, rect: layout.lcd, strength: 1)
                FramePainter.cameraScreenInfo(in: &context, layout: layout)
            }
            .widgetAccentedRenderingMode(rendering)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

// MARK: - Cards

enum CardPaper { case polaroid, print, old }
enum CardDecor { case none, topTape, cornerTapes, pin }

/// One paper card: shadow and paper under the picture, tape or a pin over it.
struct FramedCard<Photo: View>: View {
    let card: CGSize
    /// Where the picture sits, in card coordinates.
    let slot: CGRect
    let paper: CardPaper
    let decor: CardDecor
    let rendering: WidgetAccentedRenderingMode
    let seed: UInt64
    let photo: Photo

    var body: some View {
        // Room around the card for its shadow and for tape that hangs over the edge.
        let pad = card.width * 0.16
        let canvas = CGSize(width: card.width + pad * 2, height: card.height + pad * 2)
        let rect = CGRect(origin: CGPoint(x: pad, y: pad), size: card)
        let photoRect = slot.offsetBy(dx: pad, dy: pad)
        ZStack(alignment: .topLeading) {
            Image(size: canvas) { context in
                FramePainter.paper(in: &context, rect: rect, kind: paper, seed: seed)
            }
            .widgetAccentedRenderingMode(rendering)
            photo
                .frame(width: slot.width, height: slot.height)
                .clipped()
                .offset(x: photoRect.minX, y: photoRect.minY)
            Image(size: canvas) { context in
                FramePainter.gloss(in: &context, rect: photoRect, strength: paper == .old ? 0.4 : 1)
                FramePainter.decor(decor, in: &context, card: rect, seed: seed)
            }
            .widgetAccentedRenderingMode(rendering)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
    }
}

/// Cork board background, drawn once at the widget's size.
struct CorkBoard: View {
    var body: some View {
        GeometryReader { geometry in
            Image(size: geometry.size) { context in
                FramePainter.cork(in: &context, size: geometry.size)
            }
            .widgetAccentedRenderingMode(.fullColor)
        }
    }
}

// MARK: - Drawing

/// Small repeatable random numbers, so tape edges and paper grain look the same every time.
struct SeededRandom {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> CGFloat {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return CGFloat(state % 10_000) / 10_000
    }
    mutating func next(_ range: ClosedRange<CGFloat>) -> CGFloat {
        range.lowerBound + (range.upperBound - range.lowerBound) * next()
    }
}

enum FramePainter {
    // MARK: Paper

    static func paper(in context: inout GraphicsContext, rect: CGRect, kind: CardPaper, seed: UInt64) {
        let path = kind == .old
            ? deckleEdge(rect, step: rect.width * 0.03)
            : Path(roundedRect: rect, cornerRadius: rect.width * 0.01)
        let (top, bottom): (Color, Color) = switch kind {
        case .polaroid: (Color(red: 0.99, green: 0.985, blue: 0.97), Color(red: 0.92, green: 0.915, blue: 0.9))
        case .print: (Color(red: 0.98, green: 0.975, blue: 0.96), Color(red: 0.9, green: 0.89, blue: 0.87))
        case .old: (Color(red: 0.93, green: 0.87, blue: 0.74), Color(red: 0.8, green: 0.71, blue: 0.55))
        }
        let w = rect.width
        // Shadows. The bottom right corner is lifted off the surface a little, so its
        // shadow falls farther and softer; where the card lies flat it is tight and dark.
        var lifted = Path()
        lifted.move(to: CGPoint(x: rect.minX + w * 0.02, y: rect.minY + w * 0.03))
        lifted.addLine(to: CGPoint(x: rect.maxX + w * 0.01, y: rect.minY + w * 0.03))
        lifted.addLine(to: CGPoint(x: rect.maxX + w * 0.045, y: rect.maxY + w * 0.06))
        lifted.addLine(to: CGPoint(x: rect.minX + w * 0.01, y: rect.maxY + w * 0.035))
        lifted.closeSubpath()
        var soft = context
        soft.addFilter(.blur(radius: w * 0.04))
        soft.fill(lifted, with: .color(.black.opacity(0.42)))
        var contact = context
        contact.addFilter(.blur(radius: max(0.6, w * 0.006)))
        contact.fill(path.applying(CGAffineTransform(translationX: w * 0.002, y: w * 0.006)), with: .color(.black.opacity(0.45)))
        // The paper's thickness, seen along the bottom and right edges.
        context.fill(path.applying(CGAffineTransform(translationX: 0.5, y: 0.8)),
                     with: .color(Color(red: 0.55, green: 0.53, blue: 0.5)))
        context.fill(path, with: .linearGradient(Gradient(colors: [top, bottom]),
                                                 startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                                 endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        // Paper grain, and age spots on old photos.
        var random = SeededRandom(seed)
        let dots = Int(rect.width * rect.height / 90)
        for _ in 0..<dots {
            let x = rect.minX + random.next() * rect.width, y = rect.minY + random.next() * rect.height
            let r = random.next(0.2...0.6)
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color((random.next() > 0.5 ? Color.black : .white).opacity(0.05)))
        }
        if kind == .old {
            for _ in 0..<4 {
                let center = CGPoint(x: rect.minX + random.next() * rect.width, y: rect.minY + random.next() * rect.height)
                let r = rect.width * random.next(0.06...0.16)
                context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                             with: .radialGradient(Gradient(colors: [Color(red: 0.55, green: 0.38, blue: 0.18).opacity(0.18), .clear]),
                                                   center: center, startRadius: 0, endRadius: r))
            }
        }
        // The card curls a touch: light along the top, a soft shade toward the lifted corner.
        var curl = context
        curl.clip(to: path)
        curl.fill(Path(rect.insetBy(dx: -2, dy: -2)), with: .linearGradient(
            Gradient(stops: [.init(color: .white.opacity(0.35), location: 0),
                             .init(color: .clear, location: 0.35),
                             .init(color: .clear, location: 0.7),
                             .init(color: .black.opacity(0.08), location: 0.92),
                             .init(color: .white.opacity(0.12), location: 1)]),
            startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        // A thin light edge, as paper catches the light.
        context.stroke(path, with: .linearGradient(Gradient(colors: [.white.opacity(0.8), .white.opacity(0.1)]),
                                                   startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                                   endPoint: CGPoint(x: rect.maxX, y: rect.maxY)), lineWidth: 0.6)
    }

    /// The wavy cut edge of old photo prints.
    static func deckleEdge(_ rect: CGRect, step: CGFloat) -> Path {
        var path = Path()
        let depth = step * 0.3
        func edge(from a: CGPoint, to b: CGPoint, outward: CGVector) {
            let length = hypot(b.x - a.x, b.y - a.y)
            let count = max(2, Int(length / step))
            for index in 0..<count {
                let t0 = CGFloat(index) / CGFloat(count), t1 = CGFloat(index + 1) / CGFloat(count)
                let p1 = CGPoint(x: a.x + (b.x - a.x) * t1, y: a.y + (b.y - a.y) * t1)
                let mid = (t0 + t1) / 2
                let control = CGPoint(x: a.x + (b.x - a.x) * mid + outward.dx * depth,
                                      y: a.y + (b.y - a.y) * mid + outward.dy * depth)
                path.addQuadCurve(to: p1, control: control)
            }
        }
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        edge(from: CGPoint(x: rect.minX, y: rect.minY), to: CGPoint(x: rect.maxX, y: rect.minY), outward: CGVector(dx: 0, dy: -1))
        edge(from: CGPoint(x: rect.maxX, y: rect.minY), to: CGPoint(x: rect.maxX, y: rect.maxY), outward: CGVector(dx: 1, dy: 0))
        edge(from: CGPoint(x: rect.maxX, y: rect.maxY), to: CGPoint(x: rect.minX, y: rect.maxY), outward: CGVector(dx: 0, dy: 1))
        edge(from: CGPoint(x: rect.minX, y: rect.maxY), to: CGPoint(x: rect.minX, y: rect.minY), outward: CGVector(dx: -1, dy: 0))
        path.closeSubpath()
        return path
    }

    /// A print's surface over a picture: set into the paper (shadow along the top and left
    /// inside edges), with a sheen and a soft reflection across it.
    static func gloss(in context: inout GraphicsContext, rect: CGRect, strength: Double) {
        var inside = context
        inside.clip(to: Path(rect))
        let depth = max(1.5, min(rect.width, rect.height) * 0.035)
        inside.fill(Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: depth)), with: .linearGradient(
            Gradient(colors: [.black.opacity(0.28 * strength), .clear]),
            startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.minY + depth)))
        inside.fill(Path(CGRect(x: rect.minX, y: rect.minY, width: depth, height: rect.height)), with: .linearGradient(
            Gradient(colors: [.black.opacity(0.18 * strength), .clear]),
            startPoint: CGPoint(x: rect.minX, y: 0), endPoint: CGPoint(x: rect.minX + depth, y: 0)))
        inside.fill(Path(rect), with: .linearGradient(
            Gradient(stops: [
                .init(color: .white.opacity(0.18 * strength), location: 0),
                .init(color: .white.opacity(0.04 * strength), location: 0.3),
                .init(color: .clear, location: 0.42),
                .init(color: .white.opacity(0.1 * strength), location: 0.5),
                .init(color: .clear, location: 0.6),
                .init(color: .white.opacity(0.05 * strength), location: 1),
            ]),
            startPoint: CGPoint(x: rect.minX, y: rect.minY),
            endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        context.stroke(Path(rect.insetBy(dx: 0.25, dy: 0.25)), with: .color(.black.opacity(0.22 * strength)), lineWidth: 0.5)
    }

    // MARK: Tape and pins

    static func decor(_ decor: CardDecor, in context: inout GraphicsContext, card: CGRect, seed: UInt64) {
        var random = SeededRandom(seed &+ 77)
        switch decor {
        case .none:
            break
        case .topTape:
            tape(in: &context, center: CGPoint(x: card.midX + card.width * random.next(-0.06...0.06), y: card.minY + card.width * 0.01),
                 length: card.width * 0.44, thickness: card.width * 0.13,
                 angle: random.next(-7...(-3)) * .pi / 180, random: &random)
        case .cornerTapes:
            let length = card.width * 0.34, thickness = card.width * 0.11
            tape(in: &context, center: CGPoint(x: card.minX + card.width * 0.05, y: card.minY + card.width * 0.05),
                 length: length, thickness: thickness, angle: -.pi / 4 + random.next(-0.08...0.08), random: &random)
            tape(in: &context, center: CGPoint(x: card.maxX - card.width * 0.05, y: card.minY + card.width * 0.05),
                 length: length, thickness: thickness, angle: .pi / 4 + random.next(-0.08...0.08), random: &random)
        case .pin:
            pin(in: &context, at: CGPoint(x: card.midX, y: card.minY + card.width * 0.035), radius: card.width * 0.08)
        }
    }

    /// A strip of paper masking tape: see-through, torn at both ends, with fibers.
    static func tape(in context: inout GraphicsContext, center: CGPoint, length: CGFloat, thickness: CGFloat,
                     angle: CGFloat, random: inout SeededRandom) {
        let halfL = length / 2, halfT = thickness / 2
        var path = Path()
        let teeth = 7
        path.move(to: CGPoint(x: -halfL, y: -halfT))
        path.addLine(to: CGPoint(x: halfL, y: -halfT))
        for index in 1...teeth {  // right end, torn
            let y = -halfT + thickness * CGFloat(index) / CGFloat(teeth)
            path.addLine(to: CGPoint(x: halfL + random.next(-1...1) * thickness * 0.09, y: y))
        }
        path.addLine(to: CGPoint(x: -halfL, y: halfT))
        for index in 1..<teeth {  // left end, torn
            let y = halfT - thickness * CGFloat(index) / CGFloat(teeth)
            path.addLine(to: CGPoint(x: -halfL + random.next(-1...1) * thickness * 0.09, y: y))
        }
        path.closeSubpath()
        let transform = CGAffineTransform(rotationAngle: angle)
            .concatenating(CGAffineTransform(translationX: center.x, y: center.y))
        let placed = path.applying(transform)

        var shadow = context
        shadow.addFilter(.shadow(color: .black.opacity(0.22), radius: thickness * 0.06, x: 0, y: thickness * 0.04))
        shadow.fill(placed, with: .color(Color(red: 0.95, green: 0.92, blue: 0.82).opacity(0.62)))
        var inside = context
        inside.clip(to: placed)
        // Fibers along the tape, and a crease or two.
        for _ in 0..<10 {
            let y = random.next(-halfT...halfT)
            var line = Path()
            line.move(to: CGPoint(x: -halfL, y: y))
            line.addLine(to: CGPoint(x: halfL, y: y + random.next(-1...1) * thickness * 0.1))
            inside.stroke(line.applying(transform), with: .color(.white.opacity(0.12)), lineWidth: 0.4)
        }
        for _ in 0..<2 {
            let x = random.next(-halfL...halfL)
            var crease = Path()
            crease.move(to: CGPoint(x: x, y: -halfT))
            crease.addLine(to: CGPoint(x: x + random.next(-1...1) * thickness * 0.5, y: halfT))
            inside.stroke(crease.applying(transform), with: .color(.white.opacity(0.25)), lineWidth: 0.6)
            inside.stroke(crease.applying(transform.translatedBy(x: 0.7, y: 0)), with: .color(.black.opacity(0.06)), lineWidth: 0.5)
        }
        inside.fill(placed, with: .linearGradient(
            Gradient(colors: [.white.opacity(0.22), .clear, .white.opacity(0.08)]),
            startPoint: CGPoint(x: center.x, y: center.y - halfT), endPoint: CGPoint(x: center.x, y: center.y + halfT)))
    }

    /// A blue push pin, seen a little from the side: its shadow and the needle's on the
    /// paper, a wide base, the grip, and a glossy cap.
    static func pin(in context: inout GraphicsContext, at point: CGPoint, radius r: CGFloat) {
        let dark = Color(red: 0.03, green: 0.11, blue: 0.4)
        let mid = Color(red: 0.12, green: 0.38, blue: 0.9)
        let light = Color(red: 0.6, green: 0.78, blue: 1)
        // Shadows: the pin leans toward the viewer, so its shadow falls down and right.
        var blurred = context
        blurred.addFilter(.blur(radius: r * 0.3))
        var needle = Path()
        needle.move(to: point)
        needle.addLine(to: CGPoint(x: point.x + r * 1.1, y: point.y + r * 1.2))
        blurred.stroke(needle, with: .color(.black.opacity(0.3)), lineWidth: r * 0.2)
        blurred.fill(Path(ellipseIn: CGRect(x: point.x - r * 0.75, y: point.y - r * 0.45, width: r * 2, height: r * 1.3)),
                     with: .color(.black.opacity(0.38)))
        // Base: a wide flat disc on the paper.
        let base = CGRect(x: point.x - r, y: point.y - r * 0.55, width: r * 2, height: r * 1.1)
        context.fill(Path(ellipseIn: base), with: .linearGradient(
            Gradient(colors: [mid, dark]), startPoint: CGPoint(x: base.minX, y: base.minY), endPoint: CGPoint(x: base.maxX, y: base.maxY)))
        context.fill(Path(ellipseIn: base.insetBy(dx: r * 0.1, dy: r * 0.1).offsetBy(dx: 0, dy: -r * 0.08)),
                     with: .color(mid.opacity(0.7)))
        // Grip: a short cylinder.
        let gripWidth = r * 1.1, gripTop = point.y - r * 1.05
        let grip = CGRect(x: point.x - gripWidth / 2, y: gripTop, width: gripWidth, height: r * 0.95)
        context.fill(Path(grip), with: .linearGradient(
            Gradient(colors: [dark, mid, light.opacity(0.9), mid, dark]),
            startPoint: CGPoint(x: grip.minX, y: 0), endPoint: CGPoint(x: grip.maxX, y: 0)))
        context.fill(Path(ellipseIn: CGRect(x: grip.minX, y: grip.maxY - r * 0.2, width: gripWidth, height: r * 0.4)),
                     with: .color(dark.opacity(0.9)))
        // Cap.
        let cap = CGRect(x: point.x - r * 0.78, y: gripTop - r * 0.42, width: r * 1.56, height: r * 0.84)
        context.fill(Path(ellipseIn: cap.offsetBy(dx: 0, dy: r * 0.12)), with: .color(dark))
        context.fill(Path(ellipseIn: cap), with: .radialGradient(
            Gradient(colors: [light, mid, dark]),
            center: CGPoint(x: cap.midX - r * 0.25, y: cap.midY - r * 0.15), startRadius: 0, endRadius: r))
        context.fill(Path(ellipseIn: CGRect(x: cap.minX + r * 0.3, y: cap.minY + r * 0.12, width: r * 0.55, height: r * 0.22)),
                     with: .color(.white.opacity(0.8)))
    }

    // MARK: Film

    static func filmStrip(in context: inout GraphicsContext, size: CGSize, cells: [CGRect], band: CGFloat) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(Path(rect), with: .linearGradient(
            Gradient(colors: [Color(red: 0.16, green: 0.1, blue: 0.05), Color(red: 0.07, green: 0.05, blue: 0.03),
                              Color(red: 0.16, green: 0.1, blue: 0.05)]),
            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))
        // Sprocket holes, punched through so the background shows.
        let holeHeight = band * 0.36, holeWidth = band * 0.48, spacing = band * 0.95
        var holes = Path()
        var x = spacing * 0.3
        while x < size.width {
            for y in [band * 0.12, size.height - band * 0.12 - holeHeight] {
                holes.addRoundedRect(in: CGRect(x: x, y: y, width: holeWidth, height: holeHeight),
                                     cornerSize: CGSize(width: holeHeight * 0.25, height: holeHeight * 0.25))
            }
            x += spacing
        }
        var punch = context
        punch.blendMode = .clear
        punch.fill(holes, with: .color(.black))
        // Acetate: amber at the edges where light comes through, and a sheen across it.
        var film = context
        film.clip(to: Path(rect).subtracting(holes))
        film.fill(Path(rect), with: .linearGradient(
            Gradient(stops: [.init(color: Color(red: 0.55, green: 0.28, blue: 0.08).opacity(0.35), location: 0),
                             .init(color: .clear, location: 0.2),
                             .init(color: .clear, location: 0.8),
                             .init(color: Color(red: 0.55, green: 0.28, blue: 0.08).opacity(0.35), location: 1)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        film.fill(Path(rect), with: .linearGradient(
            Gradient(stops: [.init(color: .clear, location: 0.3),
                             .init(color: .white.opacity(0.1), location: 0.45),
                             .init(color: .clear, location: 0.6)]),
            startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
        // Edge printing between the holes and the pictures.
        let font = Font.system(size: max(3, band * 0.24), weight: .semibold, design: .monospaced)
        let ink = Color(red: 1, green: 0.62, blue: 0.22).opacity(0.85)
        for (index, cell) in cells.enumerated() {
            let number = 14 + index
            context.draw(Text("\(number)").font(font).foregroundColor(ink),
                         at: CGPoint(x: cell.minX + band * 0.3, y: size.height - band * 0.73), anchor: .leading)
            context.draw(Text("▸\(number)A").font(font).foregroundColor(ink),
                         at: CGPoint(x: cell.midX, y: size.height - band * 0.73), anchor: .leading)
            if index == 0 {
                context.draw(Text("SAFETY FILM 400").font(font).foregroundColor(ink.opacity(0.8)),
                             at: CGPoint(x: cell.minX + band * 0.3, y: band * 0.73), anchor: .leading)
            }
            context.fill(Path(cell), with: .color(.black))
        }
    }

    // MARK: Camera

    struct CameraLayout {
        let body: CGRect
        let screen: CGRect
        let lcd: CGRect
        let unit: CGFloat

        init(size: CGSize) {
            let m = min(size.width, size.height)
            unit = m / 170
            body = CGRect(origin: .zero, size: size).insetBy(dx: m * 0.045, dy: m * 0.045)
            let wide = body.width > body.height * 1.4
            screen = CGRect(x: body.minX + body.width * 0.06, y: body.minY + body.height * 0.21,
                            width: body.width * (wide ? 0.6 : 0.62), height: body.height * 0.71)
            lcd = screen.insetBy(dx: m * 0.03, dy: m * 0.03)
        }
    }

    /// The back of a generic digital camera: no brand, just the parts that make it read as one.
    static func cameraBody(in context: inout GraphicsContext, layout: CameraLayout) {
        let body = layout.body, u = layout.unit
        let shape = Path(roundedRect: body, cornerRadius: min(body.width, body.height) * 0.11)
        var shadow = context
        shadow.addFilter(.shadow(color: .black.opacity(0.5), radius: 5 * u, x: 0, y: 3 * u))
        shadow.fill(shape, with: .color(Color(white: 0.12)))
        context.fill(shape, with: .linearGradient(
            Gradient(colors: [Color(white: 0.24), Color(white: 0.13), Color(white: 0.09)]),
            startPoint: CGPoint(x: body.minX, y: body.minY), endPoint: CGPoint(x: body.minX, y: body.maxY)))
        // Leather-like grain.
        var random = SeededRandom(42)
        var grain = context
        grain.clip(to: shape)
        for _ in 0..<Int(body.width * body.height / 14) {
            let x = body.minX + random.next() * body.width, y = body.minY + random.next() * body.height
            let r = random.next(0.3...0.8) * u
            grain.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                       with: .color((random.next() > 0.5 ? Color.black : .white).opacity(0.05)))
        }
        context.stroke(shape, with: .linearGradient(Gradient(colors: [.white.opacity(0.28), .clear, .black.opacity(0.4)]),
                                                     startPoint: CGPoint(x: body.minX, y: body.minY),
                                                     endPoint: CGPoint(x: body.minX, y: body.maxY)),
                       lineWidth: 1 * u)

        // Screen bezel.
        let bezel = Path(roundedRect: layout.screen, cornerRadius: 4 * u)
        context.fill(bezel, with: .color(Color(white: 0.03)))
        context.stroke(bezel, with: .color(Color(white: 0.32)), lineWidth: 0.6 * u)

        // Viewfinder eyepiece, top left.
        let eye = CGRect(x: layout.screen.minX + layout.screen.width * 0.06, y: body.minY + body.height * 0.035,
                         width: layout.screen.width * 0.3, height: body.height * 0.14)
        context.fill(Path(roundedRect: eye, cornerRadius: eye.height * 0.3), with: .color(Color(white: 0.05)))
        let glass = eye.insetBy(dx: eye.width * 0.22, dy: eye.height * 0.22)
        context.fill(Path(roundedRect: glass, cornerRadius: glass.height * 0.2), with: .linearGradient(
            Gradient(colors: [Color(red: 0.2, green: 0.24, blue: 0.32), Color(red: 0.03, green: 0.04, blue: 0.06)]),
            startPoint: CGPoint(x: glass.minX, y: glass.minY), endPoint: CGPoint(x: glass.maxX, y: glass.maxY)))

        let label = Color.white.opacity(0.72)
        let small = Font.system(size: 6.5 * u, weight: .semibold, design: .rounded)
        context.draw(Text("MENU").font(small).foregroundColor(label),
                     at: CGPoint(x: eye.maxX + 10 * u, y: eye.midY), anchor: .leading)
        context.draw(Text("INFO").font(small).foregroundColor(label),
                     at: CGPoint(x: eye.maxX + 32 * u, y: eye.midY), anchor: .leading)

        // Controls on the right: a dial with a four-way pad, and a few buttons.
        let columnX = (layout.screen.maxX + body.maxX) / 2
        let room = body.maxX - layout.screen.maxX
        let dialRadius = min(room * 0.36, body.height * 0.2)
        let dialCenter = CGPoint(x: columnX, y: body.minY + body.height * 0.56)
        let dial = Path(ellipseIn: CGRect(x: dialCenter.x - dialRadius, y: dialCenter.y - dialRadius,
                                          width: dialRadius * 2, height: dialRadius * 2))
        // The dial sits in a recess and is brushed metal, catching light round its rim.
        var dialShadow = context
        dialShadow.addFilter(.blur(radius: 1.5 * u))
        dialShadow.fill(dial.applying(CGAffineTransform(translationX: 0, y: 1.2 * u)), with: .color(.black.opacity(0.7)))
        context.fill(dial, with: .conicGradient(
            Gradient(colors: [Color(white: 0.32), Color(white: 0.14), Color(white: 0.38), Color(white: 0.12),
                              Color(white: 0.3), Color(white: 0.15), Color(white: 0.32)]),
            center: dialCenter))
        context.fill(dial, with: .radialGradient(Gradient(colors: [.clear, .black.opacity(0.35)]),
                                                 center: dialCenter, startRadius: dialRadius * 0.5, endRadius: dialRadius))
        context.stroke(dial, with: .linearGradient(Gradient(colors: [.white.opacity(0.35), .black.opacity(0.4)]),
                                                   startPoint: CGPoint(x: dialCenter.x, y: dialCenter.y - dialRadius),
                                                   endPoint: CGPoint(x: dialCenter.x, y: dialCenter.y + dialRadius)),
                       lineWidth: 0.7 * u)
        for tick in 0..<36 {
            let a = CGFloat(tick) / 36 * 2 * .pi
            var line = Path()
            line.move(to: CGPoint(x: dialCenter.x + cos(a) * dialRadius * 0.86, y: dialCenter.y + sin(a) * dialRadius * 0.86))
            line.addLine(to: CGPoint(x: dialCenter.x + cos(a) * dialRadius * 0.98, y: dialCenter.y + sin(a) * dialRadius * 0.98))
            context.stroke(line, with: .color(.black.opacity(0.5)), lineWidth: 0.5 * u)
        }
        let set = dialRadius * 0.38
        context.fill(Path(ellipseIn: CGRect(x: dialCenter.x - set, y: dialCenter.y - set, width: set * 2, height: set * 2)),
                     with: .color(Color(white: 0.2)))
        context.stroke(Path(ellipseIn: CGRect(x: dialCenter.x - set, y: dialCenter.y - set, width: set * 2, height: set * 2)),
                       with: .color(.white.opacity(0.15)), lineWidth: 0.5 * u)
        context.draw(Text("SET").font(.system(size: max(3, set * 0.55), weight: .bold, design: .rounded)).foregroundColor(label),
                     at: dialCenter)
        for index in 0..<4 {  // the pad's arrows
            let a = CGFloat(index) * .pi / 2
            let c = CGPoint(x: dialCenter.x + cos(a) * dialRadius * 0.62, y: dialCenter.y + sin(a) * dialRadius * 0.62)
            let s = dialRadius * 0.1
            var arrow = Path()
            arrow.move(to: CGPoint(x: c.x + cos(a) * s, y: c.y + sin(a) * s))
            arrow.addLine(to: CGPoint(x: c.x + cos(a + 2.2) * s, y: c.y + sin(a + 2.2) * s))
            arrow.addLine(to: CGPoint(x: c.x + cos(a - 2.2) * s, y: c.y + sin(a - 2.2) * s))
            arrow.closeSubpath()
            context.fill(arrow, with: .color(label))
        }
        let buttonRadius = min(room * 0.12, body.height * 0.06)
        let buttons: [(String, CGPoint)] = [
            ("Q", CGPoint(x: columnX - dialRadius * 0.6, y: body.minY + body.height * 0.2)),
            ("AF", CGPoint(x: columnX + dialRadius * 0.6, y: body.minY + body.height * 0.2)),
            ("▶", CGPoint(x: columnX - dialRadius * 0.6, y: body.minY + body.height * 0.88)),
            ("✕", CGPoint(x: columnX + dialRadius * 0.6, y: body.minY + body.height * 0.88)),
        ]
        for (title, center) in buttons {
            let circle = Path(ellipseIn: CGRect(x: center.x - buttonRadius, y: center.y - buttonRadius,
                                                width: buttonRadius * 2, height: buttonRadius * 2))
            // Raised buttons: a shadow under each, a domed face and a bright top rim.
            var under = context
            under.addFilter(.blur(radius: 1 * u))
            under.fill(circle.applying(CGAffineTransform(translationX: 0, y: 1 * u)), with: .color(.black.opacity(0.75)))
            context.fill(circle, with: .radialGradient(Gradient(colors: [Color(white: 0.34), Color(white: 0.16), Color(white: 0.08)]),
                                                       center: CGPoint(x: center.x - buttonRadius * 0.3, y: center.y - buttonRadius * 0.4),
                                                       startRadius: 0, endRadius: buttonRadius * 1.5))
            context.stroke(circle, with: .linearGradient(Gradient(colors: [.white.opacity(0.4), .clear]),
                                                         startPoint: CGPoint(x: center.x, y: center.y - buttonRadius),
                                                         endPoint: CGPoint(x: center.x, y: center.y + buttonRadius)),
                           lineWidth: 0.6 * u)
            context.draw(Text(title).font(.system(size: max(3, buttonRadius * 0.9), weight: .bold, design: .rounded))
                .foregroundColor(label), at: center)
        }
        // The access lamp.
        let lamp = CGPoint(x: body.maxX - room * 0.16, y: body.minY + body.height * 0.06)
        context.fill(Path(ellipseIn: CGRect(x: lamp.x - 1.4 * u, y: lamp.y - 1.4 * u, width: 2.8 * u, height: 2.8 * u)),
                     with: .color(Color(red: 1, green: 0.25, blue: 0.2).opacity(0.9)))
    }

    /// Playback details on the screen, like a camera reviewing a shot.
    static func cameraScreenInfo(in context: inout GraphicsContext, layout: CameraLayout) {
        let u = layout.unit, lcd = layout.lcd
        let font = Font.system(size: 6 * u, weight: .semibold, design: .rounded)
        let shadowed = Color.white.opacity(0.9)
        var text = context
        text.addFilter(.shadow(color: .black.opacity(0.7), radius: 1 * u))
        text.draw(Text("▶ 100-0142").font(font).foregroundColor(shadowed),
                  at: CGPoint(x: lcd.minX + 4 * u, y: lcd.minY + 6 * u), anchor: .leading)
        text.draw(Text("1/125  F4.0  ISO 200").font(font).foregroundColor(shadowed),
                  at: CGPoint(x: lcd.minX + 4 * u, y: lcd.maxY - 6 * u), anchor: .leading)
    }

    // MARK: Cork

    static func cork(in context: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(Path(rect), with: .color(Color(red: 0.72, green: 0.53, blue: 0.34)))
        var random = SeededRandom(7)
        for _ in 0..<Int(size.width * size.height / 6) {
            let x = random.next() * size.width, y = random.next() * size.height
            let r = random.next(0.3...1.4)
            let dark = random.next() > 0.45
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color((dark ? Color(red: 0.38, green: 0.24, blue: 0.12) : Color(red: 0.9, green: 0.74, blue: 0.52))
                            .opacity(random.next(0.15...0.45))))
        }
        context.fill(Path(rect), with: .radialGradient(Gradient(colors: [.clear, .black.opacity(0.25)]),
                                                       center: CGPoint(x: size.width / 2, y: size.height / 2),
                                                       startRadius: min(size.width, size.height) * 0.3,
                                                       endRadius: max(size.width, size.height) * 0.75))
    }
}
