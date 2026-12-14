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
    /// Other photos chosen for the prints underneath the stack; the stills are used when empty.
    var backPhotos: [UIImage] = []
    /// Colors and font chosen in Edit Widget.
    var theme = FrameTheme()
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
        // A square picture in a real instant-film frame, with a wide strip at the bottom.
        let cardWidth = min(box.width, box.height / 1.145)
        let border = cardWidth * 0.055
        let slot = CGRect(x: border, y: border, width: cardWidth - border * 2, height: cardWidth - border * 2)
        let card = CGSize(width: cardWidth, height: slot.maxY + cardWidth * 0.2)
        return FramedCard(card: card, slot: slot, paper: .polaroid, light: "polaroid-\(seed % 2 == 1 ? 1 : 2)",
                          decor: decor, rendering: rendering, seed: seed, theme: theme, photo: photo)
            .rotationEffect(.degrees(angle))
            .position(x: box.midX, y: box.midY)
    }

    // MARK: Photo stack

    @ViewBuilder
    private func photoStack(size: CGSize, unit: CGFloat) -> some View {
        let box = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.13, dy: size.height * 0.13)
        // Prints come in two shapes: 3:2 across, or 3:4 standing up.
        let across = photoAspect >= 1
        let slotAspect: CGFloat = across ? 1.5 : 0.75
        let cardWidth = min(box.width, box.height / (0.91 / slotAspect + 0.09))
        let border = cardWidth * 0.045
        let slot = CGRect(x: border, y: border, width: cardWidth - border * 2,
                          height: (cardWidth - border * 2) / slotAspect)
        let card = CGSize(width: cardWidth, height: slot.maxY + border)
        let shape = across ? "land" : "port"
        // On wide widgets the photos underneath fan out to the sides.
        let spread = size.width > size.height * 1.6 ? size.width * 0.17 / unit : 0
        let backs: [(angle: Double, dx: CGFloat, dy: CGFloat)] = [(8, 5 + spread, -3), (-6, -6 - spread, 2)]
        ZStack {
            ForEach(0..<backs.count, id: \.self) { index in
                let back = backs[index]
                FramedCard(card: card, slot: slot, paper: .old, light: "old-\(shape)", decor: .none,
                           rendering: rendering, seed: UInt64(10 + index), photo: oldPhoto(index))
                    .rotationEffect(.degrees(back.angle))
                    .position(x: box.midX + back.dx * unit, y: box.midY + back.dy * unit)
            }
            FramedCard(card: card, slot: slot, paper: .print, light: "print-\(shape)", decor: .none,
                       rendering: rendering, seed: 3, theme: theme, photo: photo(0))
                .rotationEffect(.degrees(-1.5))
                .position(x: box.midX, y: box.midY)
        }
    }

    /// A faded, sepia copy of one of the frames, for the photos underneath.
    @ViewBuilder
    private func oldPhoto(_ index: Int) -> some View {
        if index < backPhotos.count {
            // A photo of its own, a little faded with age.
            Image(uiImage: backPhotos[index])
                .resizable()
                .widgetAccentedRenderingMode(rendering)
                .scaledToFill()
                .saturation(0.75)
                .colorMultiply(Color(red: 1, green: 0.96, blue: 0.9))
        } else if stills.isEmpty {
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

    /// The strip's size, where each picture goes on it, and the scale of the rendered strip
    /// (whose pictures are 100 points wide).
    static func filmGeometry(size: CGSize, count: Int) -> (strip: CGSize, cells: [CGRect], scale: CGFloat) {
        let n = CGFloat(count)
        // Cells are 3:2 with a gap of 4% of their width; the sprocket bands add 48% to the height.
        let byWidth = size.width * 1.2 / (n + 0.04 * (n + 1))
        let byHeight = size.height * 0.8 / 1.48 * 1.5
        let cellWidth = min(byWidth, byHeight)
        let cellHeight = cellWidth / 1.5, gap = cellWidth * 0.04, band = cellHeight * 0.24
        let cells = (0..<count).map { index in
            CGRect(x: gap + CGFloat(index) * (cellWidth + gap), y: band, width: cellWidth, height: cellHeight)
        }
        let strip = CGSize(width: n * cellWidth + (n + 1) * gap, height: cellHeight + band * 2)
        return (strip, cells, cellWidth / 100)
    }

    @ViewBuilder
    private func filmStrip(size: CGSize, unit: CGFloat) -> some View {
        let count = style.cellCount(for: size)
        let angle: Double = size.width <= size.height * 1.6 ? -8 : -3
        let geometry = Self.filmGeometry(size: size, count: count)
        let strip = geometry.strip, cells = geometry.cells
        let pad = 14 * geometry.scale  // the render's room for the shadow
        let canvas = CGSize(width: strip.width + pad * 2, height: strip.height + pad * 2)
        ZStack(alignment: .topLeading) {
            RenderedLayer(name: "film-\(count)-under", size: canvas, rendering: rendering)
            ForEach(0..<count, id: \.self) { index in
                photo(index)
                    .frame(width: cells[index].width, height: cells[index].height)
                    .clipped()
                    .offset(x: pad + cells[index].minX, y: pad + cells[index].minY)
            }
            RenderedLayer(name: "film-\(count)-over", size: canvas, rendering: rendering)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .rotationEffect(.degrees(angle))
        .position(x: size.width / 2, y: size.height / 2)
    }

    // MARK: Camera

    @ViewBuilder
    private func camera(size: CGSize, unit: CGFloat) -> some View {
        let layout = CameraLayout(size: size)
        ZStack(alignment: .topLeading) {
            RenderedLayer(name: layout.name + "-under", size: layout.image.size, rendering: rendering)
                .colorMultiply(theme.color.tint ?? .white)
                .offset(x: layout.image.minX, y: layout.image.minY)
            photo(0)
                .frame(width: layout.lcd.width, height: layout.lcd.height)
                .clipped()
                .offset(x: layout.lcd.minX, y: layout.lcd.minY)
            RenderedLayer(name: layout.name + "-over", size: layout.image.size, rendering: rendering)
                .offset(x: layout.image.minX, y: layout.image.minY)
            if layout.hasDecor {
                // Stickers keep their own colors when the body is tinted.
                RenderedLayer(name: layout.name + "-decor", size: layout.image.size, rendering: rendering)
                    .offset(x: layout.image.minX, y: layout.image.minY)
            }
            Image(size: size) { context in
                CameraLayout.screenInfo(in: &context, layout: layout, font: theme.font)
            }
            .widgetAccentedRenderingMode(rendering)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

// MARK: - Rendered images

/// One of the images rendered in Blender (Shared/Renders), stretched to the size given.
struct RenderedLayer: View {
    let name: String
    let size: CGSize
    var rendering: WidgetAccentedRenderingMode = .fullColor

    var body: some View {
        if let image = RenderCache.image(name, fitting: size) {
            Image(uiImage: image)
                .resizable()
                .widgetAccentedRenderingMode(rendering)
                .frame(width: size.width, height: size.height)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Cards

enum CardPaper { case polaroid, print, old }
enum CardDecor { case none, topTape, cornerTapes, pin }

/// One paper card: the paper and the picture, the rendered light, curl and shadow over
/// them, then tape or a pin.
struct FramedCard<Photo: View>: View {
    let card: CGSize
    /// Where the picture sits, in card coordinates.
    let slot: CGRect
    let paper: CardPaper
    /// The rendered light for this card, the same shape as it.
    let light: String
    let decor: CardDecor
    let rendering: WidgetAccentedRenderingMode
    let seed: UInt64
    var theme = FrameTheme()
    let photo: Photo

    var body: some View {
        // Room around the card for its shadow and for tape that hangs over the edge; the
        // renders have the same room.
        let pad = card.width * 0.16
        let canvas = CGSize(width: card.width + pad * 2, height: card.height + pad * 2)
        let rect = CGRect(origin: CGPoint(x: pad, y: pad), size: card)
        let photoRect = slot.offsetBy(dx: pad, dy: pad)
        ZStack(alignment: .topLeading) {
            Image(size: canvas) { context in
                FramePainter.paper(in: &context, rect: rect, kind: paper, seed: seed, color: theme.color)
                // The caption, written on the wide strip under an instant photo.
                if paper == .polaroid, !theme.caption.isEmpty, let font = theme.font.font(card.width * 0.075) {
                    let strip = CGRect(x: rect.minX, y: photoRect.maxY, width: rect.width, height: rect.maxY - photoRect.maxY)
                    context.draw(Text(theme.caption).font(font).foregroundColor(theme.color.ink.opacity(0.85)),
                                 in: strip.insetBy(dx: card.width * 0.08, dy: strip.height * 0.22))
                }
            }
            .widgetAccentedRenderingMode(rendering)
            photo
                .frame(width: slot.width, height: slot.height)
                .clipped()
                .offset(x: photoRect.minX, y: photoRect.minY)
            RenderedLayer(name: light, size: canvas, rendering: rendering)
            CardDecorView(decor: decor, card: rect, canvas: canvas, seed: seed, rendering: rendering, tint: theme.color.tint)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
    }
}

/// Tape or a push pin, rendered in Blender, over a card.
struct CardDecorView: View {
    let decor: CardDecor
    let card: CGRect
    let canvas: CGSize
    let seed: UInt64
    let rendering: WidgetAccentedRenderingMode
    var tint: Color?

    var body: some View {
        let w = card.width
        let jitter = Self.jitter(seed)
        ZStack {
            switch decor {
            case .none:
                EmptyView()
            case .topTape:
                tape("tape-1", length: w * 0.44, at: CGPoint(x: card.midX + w * jitter.shift, y: card.minY + w * 0.01),
                     degrees: jitter.top)
            case .cornerTapes:
                tape("tape-2", length: w * 0.34, at: CGPoint(x: card.minX + w * 0.05, y: card.minY + w * 0.05),
                     degrees: -45 + jitter.left)
                tape("tape-1", length: w * 0.34, at: CGPoint(x: card.maxX - w * 0.05, y: card.minY + w * 0.05),
                     degrees: 45 + jitter.right)
            case .pin:
                // The render is 8 base radii across, with the point in the middle.
                let r = w * 0.08
                RenderedLayer(name: "pin", size: CGSize(width: r * 8, height: r * 8), rendering: rendering)
                    .position(x: card.midX, y: card.minY + w * 0.035)
            }
        }
        .frame(width: canvas.width, height: canvas.height)
    }

    /// Small differences from card to card in where the tape goes and how it lies.
    private static func jitter(_ seed: UInt64) -> (shift: CGFloat, top: CGFloat, left: CGFloat, right: CGFloat) {
        var random = SeededRandom(seed &+ 77)
        return (random.next(-0.06...0.06), random.next(-7...(-3)), random.next(-4.5...4.5), random.next(-4.5...4.5))
    }

    /// The tape render is 150 x 44 points of tape with 10 points of room all round.
    private func tape(_ name: String, length: CGFloat, at center: CGPoint, degrees: CGFloat) -> some View {
        let k = length / 150
        return RenderedLayer(name: name, size: CGSize(width: 170 * k, height: 64 * k), rendering: rendering)
            .colorMultiply(tint ?? .white)
            .rotationEffect(.degrees(Double(degrees)))
            .position(center)
    }
}

/// Cork board background, rendered in Blender.
struct CorkBoard: View {
    var body: some View {
        if let image = RenderCache.image("cork.jpg") {
            Image(uiImage: image)
                .resizable()
                .widgetAccentedRenderingMode(.fullColor)
                .scaledToFill()
        } else {
            Color(red: 0.55, green: 0.38, blue: 0.22)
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

    /// The paper's own color: white for instant film and prints, aged cream with spots for
    /// old prints. Light, curl and shadow come from the render laid over it.
    static func paper(in context: inout GraphicsContext, rect: CGRect, kind: CardPaper, seed: UInt64,
                      color: ThemeColor = .original) {
        let path = kind == .old
            ? deckleEdge(rect, step: rect.width * 0.03)
            : Path(roundedRect: rect, cornerRadius: rect.width * 0.01)
        var (top, bottom): (Color, Color) = switch kind {
        case .polaroid: (Color(red: 0.985, green: 0.98, blue: 0.965), Color(red: 0.965, green: 0.96, blue: 0.945))
        case .print: (Color(red: 0.98, green: 0.975, blue: 0.965), Color(red: 0.96, green: 0.955, blue: 0.945))
        case .old: (Color(red: 0.91, green: 0.85, blue: 0.72), Color(red: 0.84, green: 0.76, blue: 0.6))
        }
        if kind != .old, let chosen = color.paper { (top, bottom) = chosen }
        context.fill(path, with: .linearGradient(Gradient(colors: [top, bottom]),
                                                 startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                                 endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        if kind == .old {
            var random = SeededRandom(seed)
            var spots = context
            spots.clip(to: path)
            for _ in 0..<4 {
                let center = CGPoint(x: rect.minX + random.next() * rect.width, y: rect.minY + random.next() * rect.height)
                let r = rect.width * random.next(0.06...0.16)
                spots.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                           with: .radialGradient(Gradient(colors: [Color(red: 0.55, green: 0.38, blue: 0.18).opacity(0.16), .clear]),
                                                 center: center, startRadius: 0, endRadius: r))
            }
        }
    }

    /// The wavy cut edge of old photo prints: shallow scallops cut into the rectangle.
    static func deckleEdge(_ rect: CGRect, step: CGFloat) -> Path {
        var path = Path()
        let depth = step * 0.3
        func edge(from a: CGPoint, to b: CGPoint, inward: CGVector) {
            let length = hypot(b.x - a.x, b.y - a.y)
            let count = max(2, Int(length / step))
            for index in 0..<count {
                let t0 = CGFloat(index) / CGFloat(count), t1 = CGFloat(index + 1) / CGFloat(count)
                let p1 = CGPoint(x: a.x + (b.x - a.x) * t1, y: a.y + (b.y - a.y) * t1)
                let mid = (t0 + t1) / 2
                let control = CGPoint(x: a.x + (b.x - a.x) * mid + inward.dx * depth,
                                      y: a.y + (b.y - a.y) * mid + inward.dy * depth)
                path.addQuadCurve(to: p1, control: control)
            }
        }
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        edge(from: CGPoint(x: rect.minX, y: rect.minY), to: CGPoint(x: rect.maxX, y: rect.minY), inward: CGVector(dx: 0, dy: 1))
        edge(from: CGPoint(x: rect.maxX, y: rect.minY), to: CGPoint(x: rect.maxX, y: rect.maxY), inward: CGVector(dx: -1, dy: 0))
        edge(from: CGPoint(x: rect.maxX, y: rect.maxY), to: CGPoint(x: rect.minX, y: rect.maxY), inward: CGVector(dx: 0, dy: -1))
        edge(from: CGPoint(x: rect.minX, y: rect.maxY), to: CGPoint(x: rect.minX, y: rect.minY), inward: CGVector(dx: 1, dy: 0))
        path.closeSubpath()
        return path
    }
}

// MARK: - Camera

/// Where the rendered camera back goes in the widget, and its screen. Each widget size has
/// its own camera: a squarish one for small, a long slim one for medium, a swivel-lens one
/// for large.
struct CameraLayout {
    let name: String
    /// The whole render, shadow room included.
    let image: CGRect
    let lcd: CGRect
    let unit: CGFloat
    /// The medium camera has stickers in a layer of their own.
    let hasDecor: Bool

    init(size: CGSize) {
        unit = min(size.width, size.height) / 170
        // Body size, the render's room around it, and the screen as fractions of the body,
        // all from the renders (Tools/blender/job_cameras.py).
        let body: CGSize, pad: CGFloat, screen: [CGFloat]
        if size.width > size.height * 1.4 {
            name = "camera-medium"; body = CGSize(width: 360, height: 132); pad = 13.92
            screen = [0.3, 0.16667, 0.32778, 0.62121]
        } else if min(size.width, size.height) > 250 {
            name = "camera-large"; body = CGSize(width: 340, height: 284); pad = 23.04
            screen = [0.08235, 0.47887, 0.41176, 0.3662]
        } else {
            name = "camera-small"; body = CGSize(width: 300, height: 290); pad = 23.4
            screen = [0.11333, 0.4, 0.42667, 0.35862]
        }
        hasDecor = name == "camera-medium"
        let full = CGSize(width: body.width + pad * 2, height: body.height + pad * 2)
        // The body fills the widget less a small margin; the shadow room may run past it.
        let scale = min(size.width * 0.94 / body.width, size.height * 0.94 / body.height)
        let origin = CGPoint(x: (size.width - full.width * scale) / 2, y: (size.height - full.height * scale) / 2)
        image = CGRect(origin: origin, size: CGSize(width: full.width * scale, height: full.height * scale))
        lcd = CGRect(x: origin.x + (pad + screen[0] * body.width) * scale,
                     y: origin.y + (pad + screen[1] * body.height) * scale,
                     width: screen[2] * body.width * scale, height: screen[3] * body.height * scale)
        unitOnScreen = lcd.height / 60
    }

    /// Text size on the screen, which is much smaller on some cameras than others.
    let unitOnScreen: CGFloat

    /// Playback details on the screen, like a camera reviewing a shot.
    static func screenInfo(in context: inout GraphicsContext, layout: CameraLayout, font chosen: ThemeFont = .original) {
        let u = layout.unitOnScreen, lcd = layout.lcd
        let font = chosen.font(6 * u, bold: true) ?? Font.system(size: 6 * u, weight: .semibold, design: .rounded)
        let shadowed = Color.white.opacity(0.9)
        var text = context
        text.addFilter(.shadow(color: .black.opacity(0.7), radius: 1 * u))
        text.draw(Text("▶ 100-0142").font(font).foregroundColor(shadowed),
                  at: CGPoint(x: lcd.minX + 4 * u, y: lcd.minY + 6 * u), anchor: .leading)
        text.draw(Text("1/125  F4.0  ISO 200").font(font).foregroundColor(shadowed),
                  at: CGPoint(x: lcd.minX + 4 * u, y: lcd.maxY - 6 * u), anchor: .leading)
    }
}
