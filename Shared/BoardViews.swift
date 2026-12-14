import SwiftUI
import WidgetKit

/// A whole bulletin board: the surface, everything pinned to it in order, and the frame
/// over the edges so things tuck under it. The widget draws this into a picture; the app's
/// editor draws it live.
struct BoardView: View {
    let board: Board
    let shape: BoardShape
    /// Photos for an item, already loaded at a sensible size.
    let photos: (BoardItem) -> [UIImage]
    /// From Edit Widget: a color for the frame and a font for every note.
    var frameTint: Color?
    var hand: NoteHand?
    var rendering: WidgetAccentedRenderingMode = .fullColor
    /// Hide the frame and surface (for a Clear Home Screen, where only the pinned things show).
    var bare = false

    var body: some View {
        GeometryReader { proxy in
            let geometry = BoardGeometry(size: proxy.size, frame: board.frame)
            ZStack(alignment: .topLeading) {
                if !bare && board.frame == .natural {
                    NaturalBoardView(size: proxy.size, border: geometry.border)
                } else if !bare {
                    BoardSurfaceView(surface: board.surface, seed: board.id.hashValue)
                        .frame(width: geometry.inner.width, height: geometry.inner.height)
                        .clipped()
                        .offset(x: geometry.inner.minX, y: geometry.inner.minY)
                    // The frame's shadow falling on the board.
                    if board.frame != .none {
                        Rectangle()
                            .strokeBorder(Color.black.opacity(0.35), lineWidth: geometry.border * 0.5)
                            .blur(radius: geometry.border * 0.35)
                            .frame(width: geometry.inner.width, height: geometry.inner.height)
                            .clipped()
                            .offset(x: geometry.inner.minX, y: geometry.inner.minY)
                    }
                }
                ForEach(board.stacked(on: shape), id: \.item.id) { entry in
                    let frame = geometry.frame(of: entry.item, entry.placement)
                    BoardItemView(item: entry.item, size: frame.size, unit: geometry.unit * CGFloat(entry.placement.scale),
                                  photos: photos(entry.item), hand: hand, rendering: rendering)
                        .frame(width: frame.size.width, height: frame.size.height)
                        .rotationEffect(.degrees(frame.angle))
                        .position(frame.center)
                }
                if !bare && board.frame == .natural {
                    NaturalBoardView(size: proxy.size, border: geometry.border)
                        .colorMultiply(frameTint ?? .white)
                        .mask(FrameMask(border: geometry.border).fill(style: FillStyle(eoFill: true)))
                } else if !bare && board.frame != .none {
                    BoardFrameView(frame: board.frame, border: geometry.border, tint: frameTint, seed: board.id.hashValue)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .clipped()
        }
    }
}

// MARK: - Surface and frame

/// The photographed cork board (mockups/), its frame kept at the edges and its cork stretched
/// to fill any widget shape.
struct NaturalBoardView: View {
    let size: CGSize
    let border: CGFloat

    /// The frame in the picture is about 42 pixels wide; a little more is kept unstretched.
    private static let frameInImage: CGFloat = 42
    private static let cap: CGFloat = 48

    var body: some View {
        if let image = RenderCache.image("board-cork.jpg") {
            let k = border / Self.frameInImage
            Image(uiImage: image)
                .resizable(capInsets: EdgeInsets(top: Self.cap, leading: Self.cap, bottom: Self.cap, trailing: Self.cap),
                           resizingMode: .stretch)
                .widgetAccentedRenderingMode(.fullColor)
                .frame(width: size.width / k, height: size.height / k)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .allowsHitTesting(false)
        } else {
            CorkBoard()
        }
    }
}

/// The ring a frame covers, to cut the frame out of the board picture.
struct FrameMask: Shape {
    let border: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRect(rect.insetBy(dx: border, dy: border))
        return path
    }
}

struct BoardSurfaceView: View {
    let surface: BoardSurface
    let seed: Int

    var body: some View {
        switch surface {
        case .cork:
            CorkBoard()
        case .darkCork:
            CorkBoard().colorMultiply(Color(red: 0.62, green: 0.55, blue: 0.5))
        case .linen:
            woven(base: Color(red: 0.93, green: 0.9, blue: 0.84), thread: Color(red: 0.8, green: 0.75, blue: 0.66))
        case .felt:
            speckled(base: Color(red: 0.55, green: 0.56, blue: 0.58))
        }
    }

    /// Fine crossing threads.
    private func woven(base: Color, thread: Color) -> some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            var random = SeededRandom(UInt64(abs(seed % 10_000)) + 3)
            var y: CGFloat = 0
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.6)),
                             with: .color(thread.opacity(Double(random.next(0.15...0.45)))))
                y += random.next(1.4...2.6)
            }
            var x: CGFloat = 0
            while x < size.width {
                context.fill(Path(CGRect(x: x, y: 0, width: 0.6, height: size.height)),
                             with: .color(thread.opacity(Double(random.next(0.1...0.35)))))
                x += random.next(1.4...2.6)
            }
        }
    }

    /// Felt: a soft color with flecks.
    private func speckled(base: Color) -> some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            var random = SeededRandom(UInt64(abs(seed % 10_000)) + 5)
            for _ in 0..<Int(size.width * size.height / 14) {
                let point = CGPoint(x: random.next() * size.width, y: random.next() * size.height)
                let light = random.next() > 0.5
                context.fill(Path(ellipseIn: CGRect(x: point.x, y: point.y, width: 1.1, height: 1.1)),
                             with: .color((light ? Color.white : Color.black).opacity(Double(random.next(0.04...0.12)))))
            }
        }
    }
}

/// A picture frame around the board: four mitred rails with wood grain or paint, lit from
/// the top left.
struct BoardFrameView: View {
    let frame: BoardFrame
    let border: CGFloat
    var tint: Color?
    let seed: Int

    var body: some View {
        Canvas { context, size in
            let outer = CGRect(origin: .zero, size: size)
            let inner = outer.insetBy(dx: border, dy: border)
            let (light, dark) = frame.colors
            let rails: [(Path, CGPoint, CGPoint, Bool)] = [
                (rail(outer.minX, outer.minY, outer.maxX, outer.minY, inner.maxX, inner.minY, inner.minX, inner.minY),
                 CGPoint(x: 0, y: outer.minY), CGPoint(x: 0, y: inner.minY), true),
                (rail(outer.minX, outer.maxY, outer.maxX, outer.maxY, inner.maxX, inner.maxY, inner.minX, inner.maxY),
                 CGPoint(x: 0, y: inner.maxY), CGPoint(x: 0, y: outer.maxY), true),
                (rail(outer.minX, outer.minY, outer.minX, outer.maxY, inner.minX, inner.maxY, inner.minX, inner.minY),
                 CGPoint(x: outer.minX, y: 0), CGPoint(x: inner.minX, y: 0), false),
                (rail(outer.maxX, outer.minY, outer.maxX, outer.maxY, inner.maxX, inner.maxY, inner.maxX, inner.minY),
                 CGPoint(x: inner.maxX, y: 0), CGPoint(x: outer.maxX, y: 0), false),
            ]
            for (index, (path, from, to, across)) in rails.enumerated() {
                // Each rail is rounded over: light on its outer edge, darker where it meets the board.
                let shade = index == 0 || index == 2 ? 0.0 : 0.12
                context.fill(path, with: .linearGradient(
                    Gradient(stops: [.init(color: light, location: 0), .init(color: light, location: 0.35),
                                     .init(color: dark, location: 1)]),
                    startPoint: index == 1 || index == 3 ? to : from, endPoint: index == 1 || index == 3 ? from : to))
                context.fill(path, with: .color(.black.opacity(shade)))
                if frame == .oak || frame == .walnut {
                    grain(in: &context, clip: path, across: across, rect: path.boundingRect, dark: dark, salt: index)
                }
            }
            // A crisp line at the outer edge and where the frame meets the board.
            context.stroke(Path(outer.insetBy(dx: 0.5, dy: 0.5)), with: .color(.black.opacity(0.25)), lineWidth: 1)
            context.stroke(Path(inner), with: .color(.black.opacity(0.35)), lineWidth: 1)
            context.stroke(Path(outer.insetBy(dx: 1.5, dy: 1.5)), with: .color(.white.opacity(0.22)), lineWidth: 0.8)
            // Mitre joins.
            for (a, b) in [(outer.origin, inner.origin),
                           (CGPoint(x: outer.maxX, y: outer.minY), CGPoint(x: inner.maxX, y: inner.minY)),
                           (CGPoint(x: outer.minX, y: outer.maxY), CGPoint(x: inner.minX, y: inner.maxY)),
                           (CGPoint(x: outer.maxX, y: outer.maxY), CGPoint(x: inner.maxX, y: inner.maxY))] {
                var join = Path()
                join.move(to: a)
                join.addLine(to: b)
                context.stroke(join, with: .color(.black.opacity(0.3)), lineWidth: 0.7)
            }
        }
        .colorMultiply(tint ?? .white)
        .allowsHitTesting(false)
    }

    private func rail(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat,
                      _ x3: CGFloat, _ y3: CGFloat, _ x4: CGFloat, _ y4: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: x1, y: y1))
        path.addLine(to: CGPoint(x: x2, y: y2))
        path.addLine(to: CGPoint(x: x3, y: y3))
        path.addLine(to: CGPoint(x: x4, y: y4))
        path.closeSubpath()
        return path
    }

    /// Wavy grain running along the rail.
    private func grain(in context: inout GraphicsContext, clip: Path, across: Bool, rect: CGRect, dark: Color, salt: Int) {
        var random = SeededRandom(UInt64(abs(seed % 10_000)) &+ UInt64(salt * 97 + 11))
        context.drawLayer { layer in
            layer.clip(to: clip)
            let thickness = across ? rect.height : rect.width
            let length = across ? rect.width : rect.height
            var offset: CGFloat = 0
            while offset < thickness {
                var line = Path()
                let wave = random.next(0.2...1.2), phase = random.next(0...6)
                let steps = 24
                for step in 0...steps {
                    let t = CGFloat(step) / CGFloat(steps) * length
                    let d = offset + sin(t / length * 9 + phase) * wave
                    let point = across ? CGPoint(x: rect.minX + t, y: rect.minY + d) : CGPoint(x: rect.minX + d, y: rect.minY + t)
                    step == 0 ? line.move(to: point) : line.addLine(to: point)
                }
                layer.stroke(line, with: .color(dark.opacity(Double(random.next(0.12...0.35)))),
                             lineWidth: random.next(0.3...0.9))
                offset += random.next(0.8...2.2)
            }
        }
    }
}

// MARK: - Items

struct BoardItemView: View {
    let item: BoardItem
    let size: CGSize
    /// Points per point on a large widget, for things like pins that don't grow with the item.
    let unit: CGFloat
    let photos: [UIImage]
    var hand: NoteHand?
    var rendering: WidgetAccentedRenderingMode = .fullColor

    private var seed: UInt64 { UInt64(abs(item.id.hashValue % 100_000)) }
    private var writingHand: NoteHand { hand ?? item.hand }

    var body: some View {
        ZStack {
            content
            AttachmentView(attachment: item.attachment, size: size, unit: unit, seed: seed, rendering: rendering)
        }
        .frame(width: size.width, height: size.height)
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .instant: instant
        case .print: printed
        case .strip: strip
        case .note: note
        case .drawing: drawing
        case .card: card
        case .swatch: swatch
        case .ticket: ticket
        case .decoration: BoardDecorations.view(item.decoration, size: size, cutout: photos.first, rendering: rendering)
        }
    }

    private func picture(_ index: Int) -> some View {
        Group {
            if photos.isEmpty {
                LinearGradient(colors: [Color(white: 0.75), Color(white: 0.55)], startPoint: .top, endPoint: .bottom)
                    .overlay(Image(systemName: "photo").font(.system(size: size.width * 0.18)).foregroundStyle(.white.opacity(0.8)))
            } else {
                Image(uiImage: photos[index % photos.count])
                    .resizable()
                    .widgetAccentedRenderingMode(rendering)
                    .scaledToFill()
                    .grayscale(item.mono ? 1 : 0)
            }
        }
    }

    private var instant: some View {
        let w = size.width, border = w * 0.055
        let slot = CGRect(x: border, y: border, width: w - border * 2, height: w - border * 2)
        let caption = item.text.isEmpty ? FrameTheme() : FrameTheme(font: .handwritten, caption: item.text)
        return FramedCard(card: size, slot: slot, paper: .polaroid, light: "polaroid-\(seed % 2 + 1)", decor: .none,
                          rendering: rendering, seed: seed, theme: caption, photo: picture(item.shown))
    }

    private var printed: some View {
        let w = size.width, border = w * 0.045
        let slot = CGRect(x: border, y: border, width: w - border * 2, height: size.height - border * 2)
        return FramedCard(card: size, slot: slot, paper: .print, light: item.portrait ? "print-port" : "print-land",
                          decor: .none, rendering: rendering, seed: seed, photo: picture(item.shown))
    }

    private var strip: some View {
        let cells = BoardItem.stripCells(width: size.width, count: item.photos.count)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color(white: item.mono ? 0.97 : 0.99))
            ForEach(0..<cells.count, id: \.self) { index in
                picture(index)
                    .frame(width: cells[index].width, height: cells[index].height)
                    .clipped()
                    .offset(x: cells[index].minX, y: cells[index].minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .paperShadow(unit)
    }

    // MARK: Paper

    private var ink: Color { item.template?.ink ?? item.paper.ink }

    @ViewBuilder
    private var note: some View {
        if let template = item.template {
            // Real paper: its pin or tape and its shadow are in the picture.
            ZStack(alignment: .topLeading) {
                RenderedLayer(name: template.imageName, size: size, rendering: rendering)
                writing
            }
            .frame(width: size.width, height: size.height)
        } else {
            ZStack(alignment: .topLeading) {
                Rectangle().fill(item.paper.color)
                // The sticky band at the top catches the light differently, and the bottom lifts.
                LinearGradient(colors: [.black.opacity(0.06), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.22))
                LinearGradient(colors: [.clear, .black.opacity(0.1)], startPoint: UnitPoint(x: 0.5, y: 0.7), endPoint: .bottom)
                writing
            }
            .frame(width: size.width, height: size.height)
            .paperShadow(unit, lifted: true)
        }
    }

    @ViewBuilder
    private var writing: some View {
        if item.checklist {
            checklist
        } else {
            let area = item.writingArea(in: size)
            Text(item.text)
                .font(writingHand.font(min(area.width * 0.18, size.width * 0.15)))
                .foregroundStyle(ink.opacity(0.88))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.35)
                .frame(width: area.width, height: area.height)
                .offset(x: area.minX, y: area.minY)
        }
    }

    private var checklist: some View {
        let rows = item.noteRows(in: size)
        let lines = item.lines
        return ZStack(alignment: .topLeading) {
            ForEach(0..<rows.count, id: \.self) { index in
                let row = rows[index]
                let done = item.done.contains(index)
                let box = row.height * 0.5
                HStack(spacing: box * 0.45) {
                    ZStack {
                        RoundedRectangle(cornerRadius: box * 0.15)
                            .stroke(ink.opacity(0.75), lineWidth: max(0.8, box * 0.1))
                        if done {
                            Image(systemName: "checkmark")
                                .font(.system(size: box * 1.05, weight: .bold))
                                .foregroundStyle(ink.opacity(0.85))
                                .offset(x: box * 0.12, y: -box * 0.12)
                        }
                    }
                    .frame(width: box, height: box)
                    Text(lines[safe: index] ?? "")
                        .font(writingHand.font(min(row.height * 0.62, size.width * 0.13)))
                        .foregroundStyle(ink.opacity(done ? 0.5 : 0.88))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .overlay {
                            if done {
                                PenStrike(seed: index + Int(seed % 1000))
                                    .stroke(ink.opacity(0.8), style: StrokeStyle(lineWidth: max(1, row.height * 0.08), lineCap: .round))
                            }
                        }
                    Spacer(minLength: 0)
                }
                .frame(width: row.width, height: row.height)
                .offset(x: row.minX, y: row.minY)
            }
        }
    }

    /// A drawing on a sheet of note paper.
    @ViewBuilder
    private var drawing: some View {
        if let template = item.template {
            let area = item.writingArea(in: size)
            ZStack(alignment: .topLeading) {
                RenderedLayer(name: template.imageName, size: size, rendering: rendering)
                if let picture = photos.first {
                    Image(uiImage: picture)
                        .resizable()
                        .widgetAccentedRenderingMode(rendering)
                        .scaledToFit()
                        .frame(width: area.width, height: area.height)
                        .offset(x: area.minX, y: area.minY)
                }
            }
            .frame(width: size.width, height: size.height)
        } else {
            plainDrawing
        }
    }

    private var plainDrawing: some View {
        ZStack {
            Rectangle().fill(item.paper.color)
            LinearGradient(colors: [.clear, .black.opacity(0.08)], startPoint: UnitPoint(x: 0.5, y: 0.7), endPoint: .bottom)
            if let picture = photos.first {
                Image(uiImage: picture)
                    .resizable()
                    .widgetAccentedRenderingMode(rendering)
                    .scaledToFit()
                    .padding(size.width * 0.04)
            } else {
                Image(systemName: "scribble.variable")
                    .font(.system(size: size.width * 0.3))
                    .foregroundStyle(item.paper.ink.opacity(0.35))
            }
        }
        .frame(width: size.width, height: size.height)
        .paperShadow(unit, lifted: true)
    }

    private var card: some View {
        ZStack {
            Rectangle().fill(Color(red: 0.985, green: 0.98, blue: 0.965))
            if item.lined {
                Canvas { context, canvas in
                    let gap = canvas.height / 7
                    var y = gap * 1.6
                    while y < canvas.height - 2 {
                        context.fill(Path(CGRect(x: 0, y: y, width: canvas.width, height: 0.6)),
                                     with: .color(Color(red: 0.45, green: 0.62, blue: 0.85).opacity(0.6)))
                        y += gap
                    }
                    context.fill(Path(CGRect(x: 0, y: gap * 1.6 - gap * 0.55, width: canvas.width, height: 0.7)),
                                 with: .color(Color(red: 0.9, green: 0.35, blue: 0.4).opacity(0.7)))
                }
            }
            Text(item.text)
                .font(writingHand.font(size.height * 0.15))
                .foregroundStyle(Color(red: 0.12, green: 0.12, blue: 0.14))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.35)
                .padding(.horizontal, size.width * 0.08)
                .padding(.vertical, size.height * 0.1)
        }
        .frame(width: size.width, height: size.height)
        .paperShadow(unit)
    }

    private var swatch: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(item.swatchColor)
                .frame(height: size.height * 0.74)
            VStack(alignment: .leading, spacing: size.height * 0.01) {
                Text(item.text.isEmpty ? "COLOR" : item.text.uppercased())
                    .font(.system(size: size.height * 0.065, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(String(format: "%03d", Int(item.rgb.reduce(0, +) * 97) % 1000))
                    .font(.system(size: size.height * 0.055))
            }
            .foregroundStyle(Color(white: 0.2))
            .padding(.horizontal, size.width * 0.07)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .background(Color(white: 0.98))
        .frame(width: size.width, height: size.height)
        .paperShadow(unit)
    }

    private var ticket: some View {
        let lines = item.lines
        let stub = size.width * 0.74
        let shape = TicketShape(notchX: stub, notchRadius: size.height * 0.09, cornerRadius: size.height * 0.06)
        return ZStack(alignment: .leading) {
            shape.fill(Color(red: 0.97, green: 0.94, blue: 0.86), style: FillStyle(eoFill: true))
            VStack(alignment: .leading, spacing: size.height * 0.04) {
                Text((lines.first ?? "").uppercased())
                    .font(.system(size: size.height * 0.2, weight: .heavy, design: .serif))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                Text(lines.dropFirst().joined(separator: " · "))
                    .font(.system(size: size.height * 0.12, weight: .medium, design: .monospaced))
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
            }
            .foregroundStyle(Color(red: 0.45, green: 0.12, blue: 0.14))
            .frame(width: stub - size.width * 0.1, alignment: .leading)
            .padding(.leading, size.width * 0.06)
            Text("ADMIT ONE")
                .font(.system(size: size.height * 0.11, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(red: 0.45, green: 0.12, blue: 0.14).opacity(0.8))
                .fixedSize()
                .rotationEffect(.degrees(-90))
                .position(x: stub + (size.width - stub) / 2, y: size.height / 2)
        }
        .frame(width: size.width, height: size.height)
        .compositingGroup()
        .paperShadow(unit)
    }
}

private extension View {
    /// The soft shadow of paper lying on cork; sticky notes lift a little more at the bottom.
    func paperShadow(_ unit: CGFloat, lifted: Bool = false) -> some View {
        shadow(color: .black.opacity(lifted ? 0.32 : 0.28), radius: (lifted ? 3 : 2) * unit,
               x: 0.8 * unit, y: (lifted ? 2.6 : 1.6) * unit)
    }
}

// MARK: - Attachments

struct AttachmentView: View {
    let attachment: BoardAttachment
    let size: CGSize
    let unit: CGFloat
    let seed: UInt64
    var rendering: WidgetAccentedRenderingMode = .fullColor

    var body: some View {
        let top = CGPoint(x: size.width / 2, y: min(size.height * 0.08, 7 * unit))
        ZStack {
            switch attachment {
            case .none:
                EmptyView()
            case .pin:
                // The render is 8 head radii across with the point in the middle.
                let r = 6.5 * unit
                RenderedLayer(name: "pin", size: CGSize(width: r * 8, height: r * 8), rendering: rendering)
                    .position(top)
            case .tack:
                let d = 11 * unit
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 1, green: 0.95, blue: 0.75), Color(red: 0.85, green: 0.68, blue: 0.3),
                                                  Color(red: 0.5, green: 0.36, blue: 0.12)],
                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.6))
                    .overlay(Circle().stroke(Color(red: 0.4, green: 0.28, blue: 0.1).opacity(0.6), lineWidth: 0.5))
                    .frame(width: d, height: d)
                    .shadow(color: .black.opacity(0.45), radius: 1.2 * unit, x: 1.2 * unit, y: 1.6 * unit)
                    .position(top)
            case .tape:
                let length = min(size.width * 0.5, 60 * unit)
                let k = length / 150
                let jitter = Double(seed % 17) - 8
                RenderedLayer(name: seed % 2 == 0 ? "tape-1" : "tape-2", size: CGSize(width: 170 * k, height: 64 * k), rendering: rendering)
                    .rotationEffect(.degrees(jitter))
                    .position(x: size.width / 2, y: 2 * unit)
            case .clip:
                BinderClip(unit: unit)
                    .position(x: size.width / 2, y: 1 * unit)
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

/// A black binder clip with its two wire handles folded up.
struct BinderClip: View {
    let unit: CGFloat

    var body: some View {
        let w = 26 * unit, h = 14 * unit
        ZStack {
            // Handles.
            Path { path in
                path.move(to: CGPoint(x: w * 0.28, y: h * 0.5))
                path.addLine(to: CGPoint(x: w * 0.2, y: -h * 0.7))
                path.addLine(to: CGPoint(x: w * 0.8, y: -h * 0.7))
                path.addLine(to: CGPoint(x: w * 0.72, y: h * 0.5))
            }
            .stroke(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.55)], startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: 1.4 * unit, lineCap: .round, lineJoin: .round))
            // Body.
            Path { path in
                path.move(to: CGPoint(x: w * 0.06, y: h))
                path.addLine(to: CGPoint(x: w * 0.16, y: h * 0.2))
                path.addLine(to: CGPoint(x: w * 0.84, y: h * 0.2))
                path.addLine(to: CGPoint(x: w * 0.94, y: h))
                path.closeSubpath()
            }
            .fill(LinearGradient(colors: [Color(white: 0.32), Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
            Rectangle()
                .fill(Color.white.opacity(0.25))
                .frame(width: w * 0.62, height: 0.8 * unit)
                .position(x: w / 2, y: h * 0.32)
        }
        .frame(width: w, height: h)
        .shadow(color: .black.opacity(0.4), radius: 1.5 * unit, x: 1 * unit, y: 2 * unit)
    }
}
