import SwiftUI

/// The three widget sizes a pass comes in, each with its own layout.
enum PassSize: String, CaseIterable, Identifiable, Codable {
    case small, medium, large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }

    /// The size the pass is laid out at; it is scaled to fit wherever it goes.
    var size: CGSize {
        switch self {
        case .small: CGSize(width: 158, height: 158)
        case .medium: CGSize(width: 364, height: 170)
        case .large: CGSize(width: 340, height: 356)
        }
    }

    /// Added to the names of the paper renders; the medium ones have none.
    var suffix: String { self == .medium ? "" : "-" + rawValue }
}

enum PassLayout {
    static let size = PassSize.medium.size
}

/// Shows a fixed-size pass scaled to fit its space, centered.
struct ScaledPass<Content: View>: View {
    var size: CGSize = PassLayout.size
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / size.width, geometry.size.height / size.height)
            content
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }
}

// MARK: - Paper

/// A ticket: rounded corners, half-circle notches where the stub tears off, and a line of
/// punched holes between them. The stub is to the right (`notchX`) or below (`notchY`).
/// With `tornLeft`, the left edge is ragged where it was torn from a longer ticket.
struct TicketShape: Shape {
    var notchX: CGFloat?
    var notchY: CGFloat?
    var notchRadius: CGFloat = 9
    var cornerRadius: CGFloat = 12
    var tornLeft = false

    /// How far in the torn edge reaches at each step down it (the renders use the same).
    static func tear(_ index: Int) -> CGFloat {
        let i = Double(index)
        return CGFloat(1.6 + 1.1 * sin(i * 2.7) + 0.7 * sin(i * 5.3 + 1) + 0.4 * sin(i * 11.1))
    }
    static let tearStep: CGFloat = 2.5

    func path(in rect: CGRect) -> Path {
        var card: Path
        if tornLeft {
            card = Path()
            let r = cornerRadius
            let steps = Int(rect.height / Self.tearStep)
            card.move(to: CGPoint(x: rect.minX + Self.tear(0), y: rect.minY))
            card.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
            card.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + r), radius: r)
            card.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
            card.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - r, y: rect.maxY), radius: r)
            card.addLine(to: CGPoint(x: rect.minX + Self.tear(steps), y: rect.maxY))
            for index in stride(from: steps - 1, through: 0, by: -1) {
                card.addLine(to: CGPoint(x: rect.minX + Self.tear(index), y: rect.minY + CGFloat(index) * rect.height / CGFloat(steps)))
            }
            card.closeSubpath()
        } else {
            card = Path(roundedRect: rect, cornerRadius: cornerRadius)
        }
        var holes = Path()
        if let notchX {
            holes.addEllipse(in: CGRect(x: rect.minX + notchX - notchRadius, y: rect.minY - notchRadius,
                                        width: notchRadius * 2, height: notchRadius * 2))
            holes.addEllipse(in: CGRect(x: rect.minX + notchX - notchRadius, y: rect.maxY - notchRadius,
                                        width: notchRadius * 2, height: notchRadius * 2))
            var y = rect.minY + notchRadius + 5
            while y < rect.maxY - notchRadius - 4 {
                holes.addEllipse(in: CGRect(x: rect.minX + notchX - 1.1, y: y - 1.1, width: 2.2, height: 2.2))
                y += 5
            }
        }
        if let notchY {
            holes.addEllipse(in: CGRect(x: rect.minX - notchRadius, y: rect.minY + notchY - notchRadius,
                                        width: notchRadius * 2, height: notchRadius * 2))
            holes.addEllipse(in: CGRect(x: rect.maxX - notchRadius, y: rect.minY + notchY - notchRadius,
                                        width: notchRadius * 2, height: notchRadius * 2))
            var x = rect.minX + notchRadius + 5
            while x < rect.maxX - notchRadius - 4 {
                holes.addEllipse(in: CGRect(x: x - 1.1, y: rect.minY + notchY - 1.1, width: 2.2, height: 2.2))
                x += 5
            }
        }
        return notchX == nil && notchY == nil ? card : card.subtracting(holes)
    }
}

/// Coffee stains and a faint mug ring, for well-used cards.
struct PaperStains: View {
    var seed: UInt64

    var body: some View {
        Canvas { context, size in
            var random = SeededRandom(seed)
            for _ in 0..<3 {
                let center = CGPoint(x: random.next() * size.width, y: random.next() * size.height)
                let r = random.next(14...40)
                context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                             with: .radialGradient(Gradient(colors: [Color(red: 0.55, green: 0.38, blue: 0.18).opacity(0.13), .clear]),
                                                   center: center, startRadius: 0, endRadius: r))
            }
            let ring = CGPoint(x: size.width * random.next(0.6...0.9), y: size.height * random.next(0.5...0.9))
            let r = random.next(22...30)
            context.stroke(Path(ellipseIn: CGRect(x: ring.x - r, y: ring.y - r, width: r * 2, height: r * 2)),
                           with: .color(Color(red: 0.5, green: 0.33, blue: 0.15).opacity(0.1)), lineWidth: 1.6)
        }
        .allowsHitTesting(false)
    }
}

/// The paper's color, and stains if asked. Its light, texture, curl and shadow come from
/// a render laid on top with `.paperLight`.
struct PassSurface<S: Shape>: View {
    let shape: S
    let style: PassStyle
    var seed: UInt64 = 1
    var stains = false

    var body: some View {
        ZStack {
            shape.fill(LinearGradient(colors: [style.paperTop, style.paperBottom],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            if stains {
                PaperStains(seed: seed).clipShape(shape)
            }
        }
    }
}

/// Light and shadow rendered in Blender for a sheet of paper lying on a table: its curl,
/// fibers, folds and shadow, as an image to lay over the sheet once it is printed. Black
/// where it is in shade, white where it shines, so it works over any color.
struct PaperLight: View {
    let name: String
    let size: CGSize
    /// How far the image reaches past the sheet on each side, for the shadow.
    var pad: CGFloat = 12

    var body: some View {
        if let image = RenderCache.image(name, fitting: CGSize(width: size.width + pad * 2, height: size.height + pad * 2)) {
            Image(uiImage: image)
                .resizable()
                .frame(width: size.width + pad * 2, height: size.height + pad * 2)
                .offset(x: -pad, y: -pad)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    /// Lays a rendered light-and-shadow image over a sheet of the given size.
    func paperLight(_ name: String, size: CGSize, pad: CGFloat = 12) -> some View {
        overlay(alignment: .topLeading) { PaperLight(name: name, size: size, pad: pad) }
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
    /// Printed ink: a touch of the paper shows through it.
    func printed(dark: Bool) -> some View {
        opacity(dark ? 0.95 : 0.92)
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
                .font(style.textFont.font(max(6, valueSize * 0.52)))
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
    var size: PassSize = .medium

    private let stubX: CGFloat = 278

    var body: some View {
        switch size {
        case .small: small
        case .medium: medium
        case .large: large
        }
    }

    private var dark: Bool { style.palette.isDark }
    private var number: String { ticket.ticketNumber.isEmpty ? "000001" : ticket.ticketNumber }
    private var credits: String { [ticket.year, ticket.director].filter { !$0.isEmpty }.joined(separator: " · ") }
    private var watched: String { ticket.watched.formatted(.dateTime.day().month(.abbreviated).year()) }

    /// The poster, printed on the ticket in a thin frame.
    private func posterView(width: CGFloat, height: CGFloat) -> some View {
        Group {
            if let poster {
                Image(uiImage: poster).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.25), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "film").font(.system(size: width * 0.27)).foregroundStyle(.white.opacity(0.4))
                }
            }
        }
        .frame(width: width, height: height)
        .opacity(0.96)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(style.ink.opacity(0.2), lineWidth: 0.6))
    }

    @ViewBuilder
    private func qr(_ side: CGFloat) -> some View {
        if let qr = PassCodes.qrCode(ticket.link.isEmpty ? ticket.title : ticket.link) {
            Image(uiImage: qr)
                .interpolation(.none)
                .resizable()
                .frame(width: side, height: side)
                .blendMode(.multiply)
                .padding(side * 0.07)
                .background(dark ? style.ink : Color.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 3))
                .compositingGroup()
        }
    }

    // MARK: Small: a stub torn off a longer ticket.

    private var small: some View {
        let size = PassSize.small.size
        return ZStack(alignment: .topLeading) {
            PassSurface(shape: TicketShape(cornerRadius: 10, tornLeft: true), style: style)
            VStack(alignment: .leading, spacing: 4) {
                Text("ADMIT ONE")
                    .font(style.textFont.font(6.5, bold: true)).kerning(2)
                    .foregroundStyle(style.accent)
                Text(title)
                    .font(style.titleFont.font(17, bold: true))
                    .foregroundStyle(style.ink)
                    .lineLimit(3)
                    .minimumScaleFactor(0.45)
                Text(credits)
                    .font(style.textFont.font(7))
                    .foregroundStyle(style.muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ticket.stars.isEmpty ? "—" : ticket.stars)
                            .font(.system(size: 11))
                            .foregroundStyle(style.accent)
                        Text(watched)
                            .font(style.textFont.font(7.5, bold: true))
                            .foregroundStyle(style.ink)
                    }
                    Spacer(minLength: 4)
                    Text("Nº \(number)")
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(style.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .printed(dark: dark)
            .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 12)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .paperLight("pass-movie-small", size: size)
    }

    // MARK: Large: a tall ticket with the stub along the bottom.

    private var large: some View {
        let size = PassSize.large.size
        let stubY: CGFloat = 262
        return ZStack(alignment: .topLeading) {
            PassSurface(shape: TicketShape(notchY: stubY), style: style)
            posterView(width: 132, height: 198)
                .offset(x: 16, y: 16)
            VStack(alignment: .leading, spacing: 6) {
                Text("ADMIT ONE")
                    .font(style.textFont.font(7.5, bold: true)).kerning(2)
                    .foregroundStyle(style.accent)
                Text(title)
                    .font(style.titleFont.font(24, bold: true))
                    .foregroundStyle(style.ink)
                    .lineLimit(4)
                    .minimumScaleFactor(0.45)
                Spacer(minLength: 0)
                FieldLabel(title: "WATCHED", value: watched, style: style)
                FieldLabel(title: "RATED", value: ticket.stars, style: style, valueColor: style.accent, valueSize: 13)
            }
            .printed(dark: dark)
            .frame(width: size.width - 164 - 16, height: 198, alignment: .topLeading)
            .offset(x: 164, y: 16)
            HStack(alignment: .top, spacing: 18) {
                FieldLabel(title: "DIRECTED BY", value: ticket.director, style: style, valueSize: 10)
                    .frame(width: 132, alignment: .leading)
                FieldLabel(title: "YEAR", value: ticket.year, style: style, valueSize: 10)
                FieldLabel(title: "TICKET", value: "Nº " + number, style: style, valueSize: 10)
            }
            .offset(x: 16, y: 226)
            // Stub.
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ADMIT ONE")
                        .font(style.titleFont.font(15, bold: true)).kerning(1)
                        .foregroundStyle(style.ink)
                    Text(ticket.stars.isEmpty ? "—" : ticket.stars)
                        .font(.system(size: 12))
                        .foregroundStyle(style.accent)
                    Text("Nº \(number)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(style.muted)
                }
                .printed(dark: dark)
                Spacer()
                qr(62)
            }
            .padding(.horizontal, 18)
            .frame(width: size.width, height: size.height - stubY)
            .offset(y: stubY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .paperLight("pass-movie-large", size: size)
    }

    // MARK: Medium

    private var medium: some View {
        ZStack(alignment: .topLeading) {
            PassSurface(shape: TicketShape(notchX: stubX), style: style)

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
            .opacity(0.96)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(style.ink.opacity(0.2), lineWidth: 0.6))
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
        .paperLight("pass-movie", size: PassLayout.size)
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
    var size: PassSize = .medium
    var now = Date()

    private var rule: Color { style.ink.opacity(0.28) }
    private var dueInk: Color {
        style.palette.isDark ? style.accent : Color(red: 0.42, green: 0.2, blue: 0.55)
    }

    private func rows(_ count: Int) -> [(date: Date?, text: String, isDue: Bool)] {
        // The book being read, stamped with when it should be finished; then books finished.
        var rows: [(Date?, String, Bool)] = [(card.finishDate(now: now), card.progressText(now: now), true)]
        rows += card.history.prefix(count - 1).map { entry -> (Date?, String, Bool) in (entry.date, entry.text, false) }
        while rows.count < count { rows.append((nil, "", false)) }
        return rows.map { (date: $0.0, text: $0.1, isDue: $0.2) }
    }

    private var dark: Bool { style.palette.isDark }
    private var bookTitle: String { card.title.isEmpty ? "What you're reading" : card.title }

    var body: some View {
        switch size {
        case .small: small
        case .medium: lined(rowCount: 4, rowHeight: 19, dateWidth: 96, handSize: 12)
        case .large: lined(rowCount: 9, rowHeight: 26, dateWidth: 104, handSize: 14)
        }
    }

    // MARK: Small: the date-due slip, one big stamp.

    private var small: some View {
        let size = PassSize.small.size
        return ZStack(alignment: .topLeading) {
            PassSurface(shape: RoundedRectangle(cornerRadius: 5), style: style, seed: 29, stains: true)
            VStack(alignment: .leading, spacing: 6) {
                Text(bookTitle)
                    .font(style.titleFont.font(10.5))
                    .foregroundStyle(style.ink.opacity(0.9))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .printed(dark: dark)
                Text("DATE DUE")
                    .font(style.textFont.font(7.5, bold: true)).kerning(1.5)
                    .foregroundStyle(style.accent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 15)
                    .overlay(alignment: .top) { Rectangle().fill(style.accent).frame(height: 1) }
                    .overlay(alignment: .bottom) { Rectangle().fill(style.accent).frame(height: 1) }
                    .printed(dark: dark)
                Spacer(minLength: 0)
                Text(card.finishDate(now: now).formatted(.dateTime.month(.abbreviated).day().year()).uppercased())
                    .font(.custom("Courier-Bold", size: 15))
                    .foregroundStyle(dueInk.opacity(0.85))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(dueInk.opacity(0.6), lineWidth: 1.2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .mask(StampTexture(seed: 5))
                    .rotationEffect(.degrees(-4))
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                Text(card.progressText(now: now))
                    .font(style.handFont.font(12))
                    .foregroundStyle(handInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 0.7).offset(y: 2) }
            }
            .padding(12)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .paperLight("pass-library-small", size: size)
    }

    // MARK: Medium and large: the book card, with a line for each time it went out.

    private func lined(rowCount: Int, rowHeight: CGFloat, dateWidth: CGFloat, handSize: CGFloat) -> some View {
        let size = self.size.size
        let rows = rows(rowCount)
        return ZStack(alignment: .topLeading) {
            PassSurface(shape: RoundedRectangle(cornerRadius: 5), style: style, seed: 23, stains: true)
            VStack(alignment: .leading, spacing: 0) {
                typedLine(label: "TITLE", value: bookTitle)
                typedLine(label: "AUTHOR", value: card.author)
                if self.size == .large {
                    typedLine(label: "READER", value: card.borrower)
                }
                Spacer().frame(height: 6)
                // The table.
                HStack(spacing: 0) {
                    Text("DUE DATE").frame(width: dateWidth)
                    Rectangle().fill(style.accent).frame(width: 1)
                    Text("READING RECORD").frame(maxWidth: .infinity)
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
                        .frame(width: dateWidth)
                        Rectangle().fill(style.accent.opacity(0.7)).frame(width: 1)
                        Text(row.text)
                            .font(style.handFont.font(handSize))
                            .foregroundStyle(handInk.opacity(row.isDue ? 1 : 0.8))
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                            // Finished books are crossed off in pen.
                            .overlay {
                                if !row.isDue && !row.text.isEmpty {
                                    PenStrike(seed: index)
                                        .stroke(handInk.opacity(0.85),
                                                style: StrokeStyle(lineWidth: max(1, handSize * 0.085), lineCap: .round, lineJoin: .round))
                                        .padding(.horizontal, -2)
                                }
                            }
                            .padding(.leading, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: rowHeight)
                    .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 0.7) }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 9)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .paperLight("pass-library" + self.size.suffix, size: size)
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

/// A quick line through a word, the way a finished book gets crossed off a list: a little
/// slanted and bowed, sometimes gone over twice.
struct PenStrike: Shape {
    var seed: Int

    func path(in rect: CGRect) -> Path {
        var state = UInt64(truncatingIfNeeded: seed &* 2_654_435_761 &+ 97)
        func random() -> CGFloat {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return CGFloat(state % 1000) / 1000
        }
        let h = rect.height
        var path = Path()
        let startY = rect.minY + h * (0.5 + random() * 0.16)
        let endY = rect.minY + h * (0.4 + random() * 0.16)
        path.move(to: CGPoint(x: rect.minX, y: startY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: endY),
                          control: CGPoint(x: rect.midX, y: (startY + endY) / 2 + h * (random() - 0.5) * 0.18))
        if random() > 0.45 {
            // Back across, a touch lower.
            path.addQuadCurve(to: CGPoint(x: rect.minX + rect.width * (0.05 + random() * 0.12), y: startY + h * 0.05),
                              control: CGPoint(x: rect.midX, y: (startY + endY) / 2 + h * (0.04 + random() * 0.08)))
        }
        return path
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
    var size: PassSize = .medium

    static let stubX: CGFloat = 268

    /// Where the moving parts go on each size, for the card and the widget's live overlay.
    struct Live {
        let routeStart: CGPoint
        let routeEnd: CGPoint
        let countdownOrigin: CGPoint
        let countdownWidth: CGFloat
        let countdownSize: CGFloat

        func planePoint(progress: Double) -> CGPoint {
            CGPoint(x: routeStart.x + (routeEnd.x - routeStart.x) * progress, y: routeStart.y)
        }

        static func of(_ size: PassSize) -> Live {
            switch size {
            case .small:
                // Tucked in a passport: no countdown text, the plane is the countdown.
                Live(routeStart: CGPoint(x: 26, y: 70), routeEnd: CGPoint(x: 132, y: 70),
                     countdownOrigin: .zero, countdownWidth: 0, countdownSize: 0)
            case .medium:
                Live(routeStart: CGPoint(x: 92, y: 66), routeEnd: CGPoint(x: 176, y: 66),
                     countdownOrigin: CGPoint(x: stubX + 12, y: 84),
                     countdownWidth: PassSize.medium.size.width - stubX - 24, countdownSize: 11)
            case .large:
                Live(routeStart: CGPoint(x: 116, y: 70), routeEnd: CGPoint(x: 224, y: 70),
                     countdownOrigin: CGPoint(x: 16, y: 276), countdownWidth: 190, countdownSize: 17)
            }
        }
    }

    private var live: Live { .of(size) }
    private var travelClass: String {
        style.textFont.allowsCapitals ? pass.travelClass.uppercased() : pass.travelClass
    }
    private var dark: Bool { style.palette.isDark }
    private var airline: String { style.textFont.allowsCapitals ? pass.airline.uppercased() : pass.airline }

    var body: some View {
        switch size {
        case .small: small
        case .medium: medium
        case .large: large
        }
    }

    /// The colored band across the top, printed on the paper, with the title in it.
    private func band<S: Shape>(_ shape: S, height: CGFloat, titleSize: CGFloat, width: CGFloat, showAirline: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            shape.fill(style.accent.opacity(0.95))
                .mask(alignment: .top) { Rectangle().frame(height: height) }
                .clipShape(shape)
            HStack {
                Text("BOARDING PASS")
                    .font(style.titleFont.font(titleSize, bold: true)).kerning(2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 6)
                if showAirline {
                    Text(airline)
                        .font(style.textFont.font(titleSize * 0.8, bold: true)).kerning(1)
                        .lineLimit(1)
                } else {
                    Image(systemName: "airplane").font(.system(size: titleSize, weight: .bold))
                }
            }
            .foregroundStyle(.white)
            .printed(dark: true)
            .padding(.horizontal, 12)
            .frame(width: width, height: height)
        }
    }

    private func route(dot: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: live.routeStart)
                path.addLine(to: live.routeEnd)
            }
            .stroke(style.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [0.1, 4]))
            Circle().fill(style.accent).frame(width: dot, height: dot).position(live.routeStart)
            Circle().stroke(style.accent, lineWidth: 1.2).frame(width: dot, height: dot).position(live.routeEnd)
            if showLive {
                PassPlane(style: style).position(live.planePoint(progress: pass.progress(at: now)))
            }
        }
    }

    private func countdown(label: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Text("DEPARTS IN")
                .font(style.textFont.font(label)).kerning(0.8)
                .foregroundStyle(style.muted)
                .offset(x: live.countdownOrigin.x, y: live.countdownOrigin.y - label * 1.5)
            if showLive {
                PassCountdown(departure: pass.departure, now: now, style: style,
                              width: live.countdownWidth, fontSize: live.countdownSize)
                    .offset(x: live.countdownOrigin.x, y: live.countdownOrigin.y)
            }
        }
    }

    // MARK: Small: tucked into a passport, only its top showing; the plane is the countdown.

    /// Where the pass and the passport sit on the small layout.
    static let passportPass = CGRect(x: 10, y: 4, width: 138, height: 130)
    static let passport = CGRect(x: 3, y: 82, width: 152, height: 214)

    private var small: some View {
        let size = PassSize.small.size
        let sheet = Self.passportPass
        let shape = RoundedRectangle(cornerRadius: 8)
        return ZStack(alignment: .topLeading) {
            // The pass.
            ZStack(alignment: .topLeading) {
                PassSurface(shape: shape, style: style)
                band(shape, height: 20, titleSize: 7, width: sheet.width, showAirline: false)
                HStack(alignment: .top) {
                    airport(code: pass.from, city: pass.fromCity, alignment: .leading, size: 22)
                    Spacer(minLength: 4)
                    airport(code: pass.to, city: pass.toCity, alignment: .trailing, size: 22)
                }
                .frame(width: sheet.width - 20)
                .offset(x: 10, y: 22)
            }
            .frame(width: sheet.width, height: sheet.height, alignment: .topLeading)
            .paperLight("pass-flight-passport", size: sheet.size)
            .offset(x: sheet.minX, y: sheet.minY)
            route(dot: 4)
            // The passport over it, running off the bottom.
            PaperLight(name: "passport", size: Self.passport.size, pad: 14)
                .offset(x: Self.passport.minX, y: Self.passport.minY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Large: everything, the stub along the bottom.

    private var large: some View {
        let size = PassSize.large.size
        let stubY: CGFloat = 248
        let shape = TicketShape(notchY: stubY)
        let fieldWidth = (size.width - 32) / 4
        return ZStack(alignment: .topLeading) {
            PassSurface(shape: shape, style: style)
            band(shape, height: 36, titleSize: 11, width: size.width, showAirline: true)
            HStack(alignment: .top) {
                airport(code: pass.from, city: pass.fromCity, alignment: .leading, size: 38)
                    .frame(width: 92, alignment: .leading)
                Spacer()
                airport(code: pass.to, city: pass.toCity, alignment: .trailing, size: 38)
                    .frame(width: 92, alignment: .trailing)
            }
            .frame(width: size.width - 32)
            .offset(x: 16, y: 44)
            route(dot: 6)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 0) {
                    FieldLabel(title: "PASSENGER", value: style.textFont.allowsCapitals ? pass.passenger.uppercased() : pass.passenger,
                               style: style, valueSize: 13)
                        .frame(width: fieldWidth * 2, alignment: .leading)
                    FieldLabel(title: "FLIGHT", value: pass.flight, style: style, valueSize: 13)
                        .frame(width: fieldWidth, alignment: .leading)
                    FieldLabel(title: "DATE", value: pass.departure.formatted(.dateTime.day().month(.abbreviated)).uppercased(),
                               style: style, valueSize: 13)
                }
                HStack(alignment: .top, spacing: 0) {
                    FieldLabel(title: "BOARDING", value: pass.boarding.formatted(date: .omitted, time: .shortened),
                               style: style, valueColor: style.accent, valueSize: 13)
                        .frame(width: fieldWidth, alignment: .leading)
                    FieldLabel(title: "DEPARTS", value: pass.departure.formatted(date: .omitted, time: .shortened),
                               style: style, valueSize: 13)
                        .frame(width: fieldWidth, alignment: .leading)
                    FieldLabel(title: "GATE", value: pass.gate, style: style, valueSize: 13)
                        .frame(width: fieldWidth, alignment: .leading)
                    FieldLabel(title: "SEAT", value: pass.seat, style: style, valueSize: 13)
                }
                HStack(alignment: .top, spacing: 0) {
                    FieldLabel(title: "GROUP", value: pass.group, style: style, valueSize: 13)
                        .frame(width: fieldWidth, alignment: .leading)
                    FieldLabel(title: "GATE CLOSES",
                               value: pass.departure.addingTimeInterval(-15 * 60).formatted(date: .omitted, time: .shortened),
                               style: style, valueSize: 13)
                        .frame(width: fieldWidth * 2, alignment: .leading)
                    FieldLabel(title: "CLASS", value: travelClass, style: style, valueSize: 13)
                }
            }
            .frame(width: size.width - 32, alignment: .leading)
            .offset(x: 16, y: 108)
            // Stub.
            countdown(label: 6.5)
            HStack(spacing: 14) {
                FieldLabel(title: "FLIGHT", value: pass.flight, style: style, valueSize: 11)
                FieldLabel(title: "SEAT", value: pass.seat, style: style, valueSize: 11)
            }
            .frame(width: 110, alignment: .trailing)
            .offset(x: size.width - 16 - 110, y: 262)
            Barcode(text: pass.flight + pass.passenger + pass.seat, color: style.ink)
                .frame(width: size.width - 32, height: 44)
                .opacity(dark ? 0.9 : 0.85)
                .offset(x: 16, y: 300)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .paperLight("pass-flight-large", size: size)
    }

    // MARK: Medium

    @ViewBuilder
    private var medium: some View {
        let shape = TicketShape(notchX: Self.stubX)
        ZStack(alignment: .topLeading) {
            PassSurface(shape: shape, style: style)
            // The colored band across the top, printed on the paper.
            shape.fill(style.accent.opacity(0.95))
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
            route(dot: 5)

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
                FieldLabel(title: "CLASS", value: travelClass, style: style, valueSize: 10)
                FieldLabel(title: "SEAT", value: pass.seat, style: style, valueSize: 10)
            }
            .frame(width: PassLayout.size.width - Self.stubX - 24, alignment: .leading)
            .offset(x: Self.stubX + 12, y: 40)
            countdown(label: 6)
            Barcode(text: pass.flight + pass.passenger + pass.seat, color: style.ink)
                .frame(width: PassLayout.size.width - Self.stubX - 24, height: 34)
                .opacity(dark ? 0.9 : 0.85)
                .offset(x: Self.stubX + 12, y: 122)
        }
        .frame(width: PassLayout.size.width, height: PassLayout.size.height, alignment: .topLeading)
        .paperLight("pass-flight", size: PassLayout.size)
    }

    private func airport(code: String, city: String, alignment: HorizontalAlignment, size: CGFloat = 28) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(code.isEmpty ? "———" : code.uppercased())
                .font(style.titleFont.font(size, bold: true))
                .foregroundStyle(style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(city)
                .font(style.textFont.font(max(6.5, size * 0.27)))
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
    var width: CGFloat = PassLayout.size.width - BoardingPassCard.stubX - 24
    var fontSize: CGFloat = 11

    var body: some View {
        Group {
            if departure > now {
                Text(departure, style: .relative)
            } else {
                Text("Departed")
            }
        }
        .font(style.textFont.font(fontSize, bold: true))
        .foregroundStyle(style.accent)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: width, height: fontSize * 1.3, alignment: .leading)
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
