import SwiftUI

/// Every pass is laid out at the medium widget's size and scaled to fit wherever it goes.
enum PassLayout {
    static let size = CGSize(width: 364, height: 170)
}

/// Shows a fixed-size pass scaled to fit its space, centered.
struct ScaledPass<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / PassLayout.size.width,
                            geometry.size.height / PassLayout.size.height)
            content
                .frame(width: PassLayout.size.width, height: PassLayout.size.height)
                .scaleEffect(scale)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }
}

// MARK: - Paper

/// A ticket: rounded corners, half-circle notches where the stub tears off, and a line of
/// punched holes between them.
struct TicketShape: Shape {
    var notchX: CGFloat?
    var notchRadius: CGFloat = 9
    var cornerRadius: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        let card = Path(roundedRect: rect, cornerRadius: cornerRadius)
        guard let notchX else { return card }
        var holes = Path()
        holes.addEllipse(in: CGRect(x: rect.minX + notchX - notchRadius, y: rect.minY - notchRadius,
                                    width: notchRadius * 2, height: notchRadius * 2))
        holes.addEllipse(in: CGRect(x: rect.minX + notchX - notchRadius, y: rect.maxY - notchRadius,
                                    width: notchRadius * 2, height: notchRadius * 2))
        var y = rect.minY + notchRadius + 5
        while y < rect.maxY - notchRadius - 4 {
            holes.addEllipse(in: CGRect(x: rect.minX + notchX - 1.1, y: y - 1.1, width: 2.2, height: 2.2))
            y += 5
        }
        return card.subtracting(holes)
    }
}

/// Grain, fibers, light falling across, worn edges, and if asked a stain or a fold.
struct PaperFinish: View {
    var seed: UInt64
    var dark: Bool
    var stains = false
    var crease = false

    var body: some View {
        Canvas { context, size in
            var random = SeededRandom(seed)
            let rect = CGRect(origin: .zero, size: size)
            // Grain.
            for _ in 0..<Int(size.width * size.height / 6) {
                let x = random.next() * size.width, y = random.next() * size.height
                let light = random.next() > 0.5
                context.fill(Path(CGRect(x: x, y: y, width: 0.7, height: 0.7)),
                             with: .color((light ? Color.white : .black).opacity(random.next(0.03...(dark ? 0.1 : 0.07)))))
            }
            // Fibers.
            for _ in 0..<45 {
                let start = CGPoint(x: random.next() * size.width, y: random.next() * size.height)
                let angle = random.next() * .pi * 2, length = random.next(3...11)
                var fiber = Path()
                fiber.move(to: start)
                fiber.addQuadCurve(to: CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length),
                                   control: CGPoint(x: start.x + cos(angle + 0.6) * length * 0.5,
                                                    y: start.y + sin(angle + 0.6) * length * 0.5))
                context.stroke(fiber, with: .color((dark ? Color.white : .black).opacity(0.06)), lineWidth: 0.35)
            }
            if stains {
                for _ in 0..<3 {
                    let center = CGPoint(x: random.next() * size.width, y: random.next() * size.height)
                    let r = random.next(14...40)
                    context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                                 with: .radialGradient(Gradient(colors: [Color(red: 0.55, green: 0.38, blue: 0.18).opacity(0.13), .clear]),
                                                       center: center, startRadius: 0, endRadius: r))
                }
                // A faint mug ring.
                let ring = CGPoint(x: size.width * random.next(0.6...0.9), y: size.height * random.next(0.5...0.9))
                let r = random.next(22...30)
                context.stroke(Path(ellipseIn: CGRect(x: ring.x - r, y: ring.y - r, width: r * 2, height: r * 2)),
                               with: .color(Color(red: 0.5, green: 0.33, blue: 0.15).opacity(0.1)), lineWidth: 1.6)
            }
            if crease {
                var fold = Path()
                fold.move(to: CGPoint(x: size.width * 0.63, y: 0))
                fold.addLine(to: CGPoint(x: size.width * 0.58, y: size.height))
                context.stroke(fold, with: .color(.white.opacity(dark ? 0.08 : 0.5)), lineWidth: 0.9)
                context.stroke(fold.applying(CGAffineTransform(translationX: 0.9, y: 0)),
                               with: .color(.black.opacity(0.07)), lineWidth: 0.9)
                // Paper either side of the fold catches the light differently.
                var far = Path()
                far.move(to: CGPoint(x: size.width * 0.63, y: 0))
                far.addLine(to: CGPoint(x: size.width, y: 0))
                far.addLine(to: CGPoint(x: size.width, y: size.height))
                far.addLine(to: CGPoint(x: size.width * 0.58, y: size.height))
                far.closeSubpath()
                context.fill(far, with: .color(.black.opacity(0.03)))
            }
            // Light from the top left, shade toward the bottom right.
            context.fill(Path(rect), with: .linearGradient(
                Gradient(stops: [.init(color: .white.opacity(dark ? 0.07 : 0.16), location: 0),
                                 .init(color: .clear, location: 0.45),
                                 .init(color: .black.opacity(dark ? 0.18 : 0.08), location: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            // Worn edges.
            context.fill(Path(rect), with: .radialGradient(
                Gradient(colors: [.clear, .clear, .black.opacity(dark ? 0.25 : 0.1)]),
                center: CGPoint(x: size.width / 2, y: size.height / 2),
                startRadius: 0, endRadius: max(size.width, size.height) * 0.62))
        }
        .allowsHitTesting(false)
    }
}

/// A piece of paper in the shape given: color, finish, a lit edge and shadows under it.
struct PassSurface<S: Shape>: View {
    let shape: S
    let style: PassStyle
    var seed: UInt64 = 1
    var stains = false
    var crease = false

    var body: some View {
        let dark = style.palette.isDark
        ZStack {
            shape.fill(LinearGradient(colors: [style.paperTop, style.paperBottom],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            PaperFinish(seed: seed, dark: dark, stains: stains, crease: crease)
                .clipShape(shape)
            shape.stroke(LinearGradient(colors: [.white.opacity(dark ? 0.2 : 0.8), .clear, .black.opacity(dark ? 0.5 : 0.18)],
                                        startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.25), radius: 0.8, y: 0.8)
        .shadow(color: .black.opacity(0.3), radius: 9, x: 0, y: 7)
    }
}

/// Rubber-stamp ink: blotchy, with gaps where the stamp didn't touch.
struct StampTexture: View {
    var seed: UInt64

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            var random = SeededRandom(seed)
            context.blendMode = .clear
            for _ in 0..<Int(size.width * size.height / 7) {
                let x = random.next() * size.width, y = random.next() * size.height
                let r = random.next(0.2...0.8)
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                             with: .color(.black.opacity(random.next(0.3...1))))
            }
        }
    }
}

extension View {
    /// Printed ink: pressed slightly into the paper.
    func printed(dark: Bool) -> some View {
        shadow(color: dark ? .black.opacity(0.6) : .white.opacity(0.7), radius: 0, x: 0, y: dark ? -0.5 : 0.6)
    }
}

private struct FieldLabel: View {
    let title: String
    let value: String
    let style: PassStyle
    var valueColor: Color?
    var valueSize: CGFloat = 11

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(style.textFont.font(6))
                .kerning(0.8)
                .foregroundStyle(style.muted)
            Text(value.isEmpty ? "—" : value)
                .font(style.textFont.font(valueSize, bold: true))
                .foregroundStyle(valueColor ?? style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .printed(dark: style.palette.isDark)
    }
}

// MARK: - Movie ticket

struct MovieTicketCard: View {
    let ticket: MovieTicket
    let poster: UIImage?
    var style: PassStyle = .movie

    private let stubX: CGFloat = 278

    var body: some View {
        let dark = style.palette.isDark
        ZStack(alignment: .topLeading) {
            PassSurface(shape: TicketShape(notchX: stubX), style: style, seed: 11)

            // Details.
            VStack(alignment: .leading, spacing: 5) {
                Text("ADMIT ONE")
                    .font(style.textFont.font(7, bold: true))
                    .kerning(2)
                    .foregroundStyle(style.accent)
                Text(title)
                    .font(style.titleFont.font(20, bold: true))
                    .foregroundStyle(style.ink)
                    .lineLimit(3)
                    .minimumScaleFactor(0.45)
                Text([ticket.year, ticket.director].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(style.textFont.font(8))
                    .foregroundStyle(style.muted)
                Spacer(minLength: 0)
                HStack(spacing: 14) {
                    FieldLabel(title: "WATCHED", value: ticket.watched.formatted(.dateTime.day().month(.abbreviated).year()),
                               style: style, valueSize: 10)
                    FieldLabel(title: "RATED", value: ticket.stars, style: style, valueColor: style.accent, valueSize: 10)
                }
            }
            .printed(dark: dark)
            .padding(.vertical, 14)
            .frame(width: 142, height: PassLayout.size.height, alignment: .topLeading)
            .offset(x: 16)

            // Poster, printed in a thin frame.
            Group {
                if let poster {
                    Image(uiImage: poster).resizable().scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(colors: [Color(white: 0.25), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
                        Image(systemName: "film").font(.system(size: 26)).foregroundStyle(.white.opacity(0.4))
                    }
                }
            }
            .frame(width: 96, height: 144)
            .overlay(LinearGradient(colors: [.white.opacity(0.22), .clear, .clear, .white.opacity(0.06)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(style.ink.opacity(0.2), lineWidth: 0.6))
            .shadow(color: .black.opacity(dark ? 0.6 : 0.3), radius: 4, y: 2)
            .offset(x: 168, y: 13)

            // Stub.
            VStack(spacing: 6) {
                Text("TICKET")
                    .font(style.textFont.font(7, bold: true)).kerning(2)
                    .foregroundStyle(style.muted)
                Text("Nº \(ticket.ticketNumber.isEmpty ? "000001" : ticket.ticketNumber)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(style.ink)
                    .minimumScaleFactor(0.6)
                Text(ticket.stars.isEmpty ? "—" : ticket.stars)
                    .font(.system(size: 10))
                    .foregroundStyle(style.accent)
                Spacer(minLength: 0)
                if let qr = PassCodes.qrCode(ticket.link.isEmpty ? ticket.title : ticket.link) {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 56, height: 56)
                        .blendMode(.multiply)
                        .padding(4)
                        .background(dark ? style.ink : Color.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 3))
                        .compositingGroup()
                }
            }
            .printed(dark: dark)
            .padding(.vertical, 14)
            .frame(width: PassLayout.size.width - stubX, height: PassLayout.size.height)
            .offset(x: stubX)
        }
        .frame(width: PassLayout.size.width, height: PassLayout.size.height, alignment: .topLeading)
    }

    private var title: String {
        let name = ticket.title.isEmpty ? "Your last film" : ticket.title
        return style.titleFont.allowsCapitals ? name.uppercased() : name
    }
}

// MARK: - Library card

struct LibraryCardView: View {
    let card: LibraryCard
    var style: PassStyle = .library

    private var rule: Color { style.ink.opacity(0.28) }
    private var dueInk: Color {
        style.palette.isDark ? style.accent : Color(red: 0.42, green: 0.2, blue: 0.55)
    }

    private var rows: [(date: Date?, text: String, isDue: Bool)] {
        var rows: [(Date?, String, Bool)] = [(card.dueDate, card.borrower, true)]
        rows += card.history.prefix(3).map { entry -> (Date?, String, Bool) in (entry.date, entry.text, false) }
        while rows.count < 4 { rows.append((nil, "", false)) }
        return rows.map { (date: $0.0, text: $0.1, isDue: $0.2) }
    }

    var body: some View {
        let dark = style.palette.isDark
        ZStack(alignment: .topLeading) {
            PassSurface(shape: RoundedRectangle(cornerRadius: 5), style: style, seed: 23, stains: true)
            VStack(alignment: .leading, spacing: 0) {
                typedLine(label: "TITLE", value: card.title.isEmpty ? "What you're reading" : card.title)
                typedLine(label: "AUTHOR", value: card.author)
                    .padding(.bottom, 6)
                // The table.
                HStack(spacing: 0) {
                    Text("DUE DATE").frame(width: 96)
                    Rectangle().fill(style.accent).frame(width: 1)
                    Text("BORROWER'S NAME").frame(maxWidth: .infinity)
                }
                .font(style.textFont.font(7.5, bold: true)).kerning(1)
                .foregroundStyle(style.accent)
                .frame(height: 16)
                .overlay(alignment: .bottom) { Rectangle().fill(style.accent).frame(height: 1) }
                .overlay(alignment: .top) { Rectangle().fill(style.accent).frame(height: 1) }
                .printed(dark: dark)
                ForEach(rows.indices, id: \.self) { index in
                    let row = rows[index]
                    HStack(spacing: 0) {
                        Group {
                            if let date = row.date {
                                Text(date.formatted(.dateTime.month(.abbreviated).day().year()).uppercased())
                                    .font(.custom("Courier-Bold", size: 9.5))
                                    .foregroundStyle((row.isDue ? dueInk : style.accent).opacity(0.85))
                                    .padding(.horizontal, 3)
                                    .overlay(RoundedRectangle(cornerRadius: 2)
                                        .stroke((row.isDue ? dueInk : style.accent).opacity(0.6), lineWidth: 0.8))
                                    .mask(StampTexture(seed: UInt64(index + 3)))
                                    .rotationEffect(.degrees(index % 2 == 0 ? -2.5 : 1.5))
                            } else {
                                Color.clear
                            }
                        }
                        .frame(width: 96)
                        Rectangle().fill(style.accent.opacity(0.7)).frame(width: 1)
                        Text(row.text)
                            .font(style.handFont.font(12))
                            .foregroundStyle(handInk.opacity(row.isDue ? 1 : 0.8))
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                            .padding(.leading, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 19)
                    .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 0.7) }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 9)
        }
        .frame(width: PassLayout.size.width, height: PassLayout.size.height, alignment: .topLeading)
    }

    /// Fountain-pen blue on light cards, the card's ink on dark ones.
    private var handInk: Color {
        style.palette.isDark ? style.ink : Color(red: 0.1, green: 0.17, blue: 0.45)
    }

    private func typedLine(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(style.textFont.font(7.5, bold: true)).kerning(1)
                .foregroundStyle(style.accent)
                .frame(width: 44, alignment: .leading)
            Text(value)
                .font(style.titleFont.font(12))
                .foregroundStyle(style.ink.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 0.7).offset(y: 3) }
        }
        .printed(dark: style.palette.isDark)
        .frame(height: 22)
    }
}

// MARK: - Boarding pass

struct BoardingPassCard: View {
    let pass: BoardingPass
    var style: PassStyle = .flight
    /// When false, the plane and the countdown are left out (the widget draws them on top so
    /// they keep moving).
    var showLive = true
    var now = Date()

    static let stubX: CGFloat = 268
    static let routeStart = CGPoint(x: 92, y: 66)
    static let routeEnd = CGPoint(x: 176, y: 66)
    /// Where the countdown sits on the card, for the widget's live overlay.
    static let countdownOrigin = CGPoint(x: stubX + 12, y: 84)

    static func planePoint(progress: Double) -> CGPoint {
        CGPoint(x: routeStart.x + (routeEnd.x - routeStart.x) * progress, y: routeStart.y)
    }

    var body: some View {
        let dark = style.palette.isDark
        let shape = TicketShape(notchX: Self.stubX)
        ZStack(alignment: .topLeading) {
            PassSurface(shape: shape, style: style, seed: 37, crease: true)
            // The colored band across the top, printed on the paper.
            ZStack {
                shape.fill(style.accent.opacity(0.95))
                PaperFinish(seed: 38, dark: true).opacity(0.6)
            }
            .mask(alignment: .top) { Rectangle().frame(height: 32) }
            .clipShape(shape)
            HStack {
                Text("BOARDING PASS")
                    .font(style.titleFont.font(10, bold: true)).kerning(2)
                Spacer()
                Text(style.textFont.allowsCapitals ? pass.airline.uppercased() : pass.airline)
                    .font(style.textFont.font(8, bold: true)).kerning(1)
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .printed(dark: true)
            .frame(width: Self.stubX - 32, height: 32)
            .offset(x: 16)
            Image(systemName: "airplane")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: PassLayout.size.width - Self.stubX, height: 32)
                .offset(x: Self.stubX)

            // Route.
            airport(code: pass.from, city: pass.fromCity, alignment: .leading)
                .frame(width: 80, alignment: .leading)
                .offset(x: 16, y: 40)
            airport(code: pass.to, city: pass.toCity, alignment: .trailing)
                .frame(width: 80, alignment: .trailing)
                .offset(x: Self.stubX - 16 - 80, y: 40)
            Path { path in
                path.move(to: Self.routeStart)
                path.addLine(to: Self.routeEnd)
            }
            .stroke(style.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [0.1, 4]))
            Circle().fill(style.accent).frame(width: 5, height: 5).position(Self.routeStart)
            Circle().stroke(style.accent, lineWidth: 1.2).frame(width: 5, height: 5).position(Self.routeEnd)
            if showLive {
                PassPlane(style: style).position(Self.planePoint(progress: pass.progress(at: now)))
            }

            // Details.
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top, spacing: 0) {
                    FieldLabel(title: "PASSENGER", value: style.textFont.allowsCapitals ? pass.passenger.uppercased() : pass.passenger, style: style)
                        .frame(width: 110, alignment: .leading)
                    FieldLabel(title: "FLIGHT", value: pass.flight, style: style)
                        .frame(width: 60, alignment: .leading)
                    FieldLabel(title: "DATE", value: pass.departure.formatted(.dateTime.day().month(.abbreviated)).uppercased(), style: style)
                }
                HStack(alignment: .top, spacing: 0) {
                    FieldLabel(title: "BOARDING", value: pass.boarding.formatted(date: .omitted, time: .shortened),
                               style: style, valueColor: style.accent)
                        .frame(width: 70, alignment: .leading)
                    FieldLabel(title: "DEPARTS", value: pass.departure.formatted(date: .omitted, time: .shortened), style: style)
                        .frame(width: 70, alignment: .leading)
                    FieldLabel(title: "GATE", value: pass.gate, style: style)
                        .frame(width: 40, alignment: .leading)
                    FieldLabel(title: "SEAT", value: pass.seat, style: style)
                }
            }
            .frame(width: Self.stubX - 32, alignment: .leading)
            .offset(x: 16, y: 96)

            // Stub.
            HStack(spacing: 10) {
                FieldLabel(title: "FLIGHT", value: pass.flight, style: style, valueSize: 10)
                FieldLabel(title: "SEAT", value: pass.seat, style: style, valueSize: 10)
            }
            .frame(width: PassLayout.size.width - Self.stubX - 24, alignment: .leading)
            .offset(x: Self.stubX + 12, y: 40)
            Text("DEPARTS IN")
                .font(style.textFont.font(6)).kerning(0.8)
                .foregroundStyle(style.muted)
                .offset(x: Self.stubX + 12, y: Self.countdownOrigin.y - 9)
            if showLive {
                PassCountdown(departure: pass.departure, now: now, style: style)
                    .offset(x: Self.countdownOrigin.x, y: Self.countdownOrigin.y)
            }
            Barcode(text: pass.flight + pass.passenger + pass.seat, color: style.ink)
                .frame(width: PassLayout.size.width - Self.stubX - 24, height: 34)
                .opacity(dark ? 0.9 : 0.85)
                .offset(x: Self.stubX + 12, y: 122)
        }
        .frame(width: PassLayout.size.width, height: PassLayout.size.height, alignment: .topLeading)
    }

    private func airport(code: String, city: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(code.isEmpty ? "———" : code.uppercased())
                .font(style.titleFont.font(28, bold: true))
                .foregroundStyle(style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(city)
                .font(style.textFont.font(7.5))
                .foregroundStyle(style.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .printed(dark: style.palette.isDark)
    }
}

struct PassPlane: View {
    var style: PassStyle = .flight

    var body: some View {
        Image(systemName: "airplane")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(style.accent)
            .shadow(color: .black.opacity(0.2), radius: 0.5, y: 0.5)
            .background(Circle().fill(style.paperTop).frame(width: 20, height: 20))
    }
}

struct PassCountdown: View {
    let departure: Date
    var now = Date()
    var style: PassStyle = .flight

    var body: some View {
        Group {
            if departure > now {
                Text(departure, style: .relative)
            } else {
                Text("Departed")
            }
        }
        .font(style.textFont.font(11, bold: true))
        .foregroundStyle(style.accent)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: PassLayout.size.width - BoardingPassCard.stubX - 24, height: 14, alignment: .leading)
    }
}

struct Barcode: View {
    let text: String
    var color: Color = Color(white: 0.12)

    var body: some View {
        Canvas { context, size in
            let bars = PassCodes.bars(for: text)
            // Bars and gaps take turns.
            let unit = size.width / CGFloat(bars.reduce(0, +))
            var x: CGFloat = 0
            for (index, width) in bars.enumerated() {
                let w = CGFloat(width) * unit
                if index % 2 == 0 {
                    context.fill(Path(CGRect(x: x, y: 0, width: w, height: size.height)), with: .color(color))
                }
                x += w
            }
        }
    }
}
