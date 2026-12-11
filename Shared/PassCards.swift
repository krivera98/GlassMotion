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

/// A ticket: rounded corners and two half-circle notches where the stub tears off.
struct TicketShape: Shape {
    var notchX: CGFloat
    var notchRadius: CGFloat = 9
    var cornerRadius: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        var notches = Path()
        notches.addEllipse(in: CGRect(x: rect.minX + notchX - notchRadius, y: rect.minY - notchRadius,
                                      width: notchRadius * 2, height: notchRadius * 2))
        notches.addEllipse(in: CGRect(x: rect.minX + notchX - notchRadius, y: rect.maxY - notchRadius,
                                      width: notchRadius * 2, height: notchRadius * 2))
        return Path(roundedRect: rect, cornerRadius: cornerRadius).subtracting(notches)
    }
}

/// The tear line between a ticket and its stub.
struct Perforation: View {
    var color: Color
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 12))
            path.addLine(to: CGPoint(x: 0, y: PassLayout.size.height - 12))
        }
        .stroke(color, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        .frame(width: 1, height: PassLayout.size.height)
    }
}

private struct FieldLabel: View {
    let title: String
    let value: String
    var color: Color
    var valueColor: Color
    var valueSize: CGFloat = 11

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 6, weight: .semibold))
                .kerning(0.8)
                .foregroundStyle(color)
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: valueSize, weight: .semibold, design: .rounded))
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

// MARK: - Movie ticket

struct MovieTicketCard: View {
    let ticket: MovieTicket
    let poster: UIImage?

    private let paper = Color(red: 0.07, green: 0.07, blue: 0.08)
    private let ink = Color(red: 0.95, green: 0.92, blue: 0.85)
    private let accent = Color(red: 0.93, green: 0.33, blue: 0.24)
    private let stubX: CGFloat = 278

    var body: some View {
        ZStack(alignment: .topLeading) {
            TicketShape(notchX: stubX)
                .fill(LinearGradient(colors: [Color(red: 0.12, green: 0.12, blue: 0.13), paper],
                                     startPoint: .top, endPoint: .bottom))

            // Details.
            VStack(alignment: .leading, spacing: 5) {
                Text("ADMIT ONE")
                    .font(.system(size: 7, weight: .bold))
                    .kerning(2)
                    .foregroundStyle(accent)
                Text(ticket.title.isEmpty ? "Your last film" : ticket.title.uppercased())
                    .font(.system(size: 20, weight: .heavy).width(.condensed))
                    .foregroundStyle(ink)
                    .lineLimit(3)
                    .minimumScaleFactor(0.5)
                Text([ticket.year, ticket.director].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(ink.opacity(0.6))
                Spacer(minLength: 0)
                HStack(spacing: 14) {
                    FieldLabel(title: "WATCHED", value: ticket.watched.formatted(.dateTime.day().month(.abbreviated).year()),
                               color: ink.opacity(0.5), valueColor: ink, valueSize: 10)
                    FieldLabel(title: "RATED", value: ticket.stars, color: ink.opacity(0.5), valueColor: accent, valueSize: 10)
                }
            }
            .padding(.vertical, 14)
            .frame(width: 140, height: PassLayout.size.height, alignment: .topLeading)
            .offset(x: 16)

            // Poster.
            Group {
                if let poster {
                    Image(uiImage: poster).resizable().scaledToFill()
                } else {
                    ZStack {
                        Color(white: 0.18)
                        Image(systemName: "film").font(.system(size: 26)).foregroundStyle(ink.opacity(0.4))
                    }
                }
            }
            .frame(width: 96, height: 144)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(ink.opacity(0.15), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.6), radius: 6, y: 3)
            .offset(x: 166, y: 13)

            Perforation(color: ink.opacity(0.3)).offset(x: stubX)

            // Stub.
            VStack(spacing: 6) {
                Text("TICKET")
                    .font(.system(size: 7, weight: .bold)).kerning(2)
                    .foregroundStyle(ink.opacity(0.5))
                Text("Nº \(ticket.ticketNumber.isEmpty ? "000001" : ticket.ticketNumber)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(ink)
                    .minimumScaleFactor(0.6)
                Text(ticket.stars.isEmpty ? "—" : ticket.stars)
                    .font(.system(size: 10))
                    .foregroundStyle(accent)
                Spacer(minLength: 0)
                if let qr = PassCodes.qrCode(ticket.link.isEmpty ? ticket.title : ticket.link) {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 56, height: 56)
                        .padding(4)
                        .background(ink, in: RoundedRectangle(cornerRadius: 3))
                }
            }
            .padding(.vertical, 14)
            .frame(width: PassLayout.size.width - stubX, height: PassLayout.size.height)
            .offset(x: stubX)
        }
        .frame(width: PassLayout.size.width, height: PassLayout.size.height, alignment: .topLeading)
    }
}

// MARK: - Library card

struct LibraryCardView: View {
    let card: LibraryCard

    private let paper = Color(red: 0.96, green: 0.92, blue: 0.81)
    private let red = Color(red: 0.72, green: 0.17, blue: 0.13)
    private let rule = Color(red: 0.55, green: 0.42, blue: 0.3).opacity(0.45)
    private let stamp = Color(red: 0.42, green: 0.2, blue: 0.55)
    private let pen = Color(red: 0.1, green: 0.17, blue: 0.45)

    private var rows: [(date: Date?, text: String, isDue: Bool)] {
        var rows: [(Date?, String, Bool)] = [(card.dueDate, card.borrower, true)]
        rows += card.history.prefix(3).map { entry -> (Date?, String, Bool) in (entry.date, entry.text, false) }
        while rows.count < 4 { rows.append((nil, "", false)) }
        return rows.map { (date: $0.0, text: $0.1, isDue: $0.2) }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6)
                .fill(LinearGradient(colors: [paper, Color(red: 0.91, green: 0.85, blue: 0.71)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(alignment: .leading, spacing: 0) {
                typedLine(label: "TITLE", value: card.title.isEmpty ? "What you're reading" : card.title)
                typedLine(label: "AUTHOR", value: card.author)
                    .padding(.bottom, 6)
                // The table.
                HStack(spacing: 0) {
                    Text("DUE DATE").frame(width: 96)
                    Rectangle().fill(red).frame(width: 1)
                    Text("BORROWER'S NAME").frame(maxWidth: .infinity)
                }
                .font(.system(size: 7.5, weight: .bold)).kerning(1)
                .foregroundStyle(red)
                .frame(height: 16)
                .overlay(alignment: .bottom) { Rectangle().fill(red).frame(height: 1) }
                .overlay(alignment: .top) { Rectangle().fill(red).frame(height: 1) }
                ForEach(rows.indices, id: \.self) { index in
                    let row = rows[index]
                    HStack(spacing: 0) {
                        Group {
                            if let date = row.date {
                                Text(date.formatted(.dateTime.month(.abbreviated).day().year()).uppercased())
                                    .font(.custom("Courier-Bold", size: 9.5))
                                    .foregroundStyle((row.isDue ? stamp : red).opacity(0.85))
                                    .rotationEffect(.degrees(index % 2 == 0 ? -2.5 : 1.5))
                            } else {
                                Color.clear
                            }
                        }
                        .frame(width: 96)
                        Rectangle().fill(red.opacity(0.7)).frame(width: 1)
                        Text(row.text)
                            .font(.custom("BradleyHandITCTT-Bold", size: 12))
                            .foregroundStyle(pen.opacity(row.isDue ? 1 : 0.8))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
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
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func typedLine(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 7.5, weight: .bold)).kerning(1)
                .foregroundStyle(red)
                .frame(width: 44, alignment: .leading)
            Text(value)
                .font(.custom("AmericanTypewriter", size: 12))
                .foregroundStyle(Color(white: 0.15))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 0.7).offset(y: 3) }
        }
        .frame(height: 22)
    }
}

// MARK: - Boarding pass

struct BoardingPassCard: View {
    let pass: BoardingPass
    /// When false, the plane and the countdown are left out (the widget draws them on top so
    /// they keep moving).
    var showLive = true
    var now = Date()

    static let band = Color(red: 0.06, green: 0.25, blue: 0.58)
    static let stubX: CGFloat = 268
    static let routeStart = CGPoint(x: 92, y: 66)
    static let routeEnd = CGPoint(x: 176, y: 66)

    static func planePoint(progress: Double) -> CGPoint {
        CGPoint(x: routeStart.x + (routeEnd.x - routeStart.x) * progress, y: routeStart.y)
    }

    private let ink = Color(white: 0.12)
    private let label = Color(white: 0.5)

    var body: some View {
        ZStack(alignment: .topLeading) {
            TicketShape(notchX: Self.stubX)
                .fill(Color(red: 0.99, green: 0.99, blue: 0.98))
            // The colored band across the top.
            TicketShape(notchX: Self.stubX)
                .fill(Self.band)
                .frame(height: PassLayout.size.height)
                .mask(alignment: .top) { Rectangle().frame(height: 32) }
            HStack {
                Text("BOARDING PASS")
                    .font(.system(size: 10, weight: .heavy)).kerning(2)
                Spacer()
                Text(pass.airline.uppercased())
                    .font(.system(size: 8, weight: .semibold)).kerning(1)
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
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
            .stroke(Self.band.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [0.1, 4]))
            Circle().fill(Self.band).frame(width: 5, height: 5).position(Self.routeStart)
            Circle().stroke(Self.band, lineWidth: 1.2).frame(width: 5, height: 5).position(Self.routeEnd)
            if showLive {
                PassPlane().position(Self.planePoint(progress: pass.progress(at: now)))
            }

            // Details.
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top, spacing: 0) {
                    FieldLabel(title: "PASSENGER", value: pass.passenger.uppercased(), color: label, valueColor: ink)
                        .frame(width: 110, alignment: .leading)
                    FieldLabel(title: "FLIGHT", value: pass.flight, color: label, valueColor: ink)
                        .frame(width: 60, alignment: .leading)
                    FieldLabel(title: "DATE", value: pass.departure.formatted(.dateTime.day().month(.abbreviated)).uppercased(),
                               color: label, valueColor: ink)
                }
                HStack(alignment: .top, spacing: 0) {
                    FieldLabel(title: "BOARDING", value: pass.boarding.formatted(date: .omitted, time: .shortened),
                               color: label, valueColor: Self.band)
                        .frame(width: 70, alignment: .leading)
                    FieldLabel(title: "DEPARTS", value: pass.departure.formatted(date: .omitted, time: .shortened),
                               color: label, valueColor: ink)
                        .frame(width: 70, alignment: .leading)
                    FieldLabel(title: "GATE", value: pass.gate, color: label, valueColor: ink)
                        .frame(width: 40, alignment: .leading)
                    FieldLabel(title: "SEAT", value: pass.seat, color: label, valueColor: ink)
                }
            }
            .frame(width: Self.stubX - 32, alignment: .leading)
            .offset(x: 16, y: 96)

            Perforation(color: label.opacity(0.6)).offset(x: Self.stubX)

            // Stub.
            HStack(spacing: 10) {
                FieldLabel(title: "FLIGHT", value: pass.flight, color: label, valueColor: ink, valueSize: 10)
                FieldLabel(title: "SEAT", value: pass.seat, color: label, valueColor: ink, valueSize: 10)
            }
            .frame(width: PassLayout.size.width - Self.stubX - 24, alignment: .leading)
            .offset(x: Self.stubX + 12, y: 40)
            Text("DEPARTS IN")
                .font(.system(size: 6, weight: .semibold)).kerning(0.8)
                .foregroundStyle(label)
                .offset(x: Self.stubX + 12, y: Self.countdownOrigin.y - 9)
            if showLive {
                PassCountdown(departure: pass.departure, now: now)
                    .offset(x: Self.countdownOrigin.x, y: Self.countdownOrigin.y)
            }
            Barcode(text: pass.flight + pass.passenger + pass.seat)
                .frame(width: PassLayout.size.width - Self.stubX - 24, height: 34)
                .offset(x: Self.stubX + 12, y: 122)
        }
        .frame(width: PassLayout.size.width, height: PassLayout.size.height, alignment: .topLeading)
    }

    /// Where the countdown sits on the card, for the widget's live overlay.
    static let countdownOrigin = CGPoint(x: stubX + 12, y: 84)

    private func airport(code: String, city: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(code.isEmpty ? "———" : code.uppercased())
                .font(.system(size: 28, weight: .heavy, design: .rounded))
                .foregroundStyle(ink)
            Text(city)
                .font(.system(size: 7.5, weight: .medium))
                .foregroundStyle(label)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

struct PassPlane: View {
    var body: some View {
        Image(systemName: "airplane")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(BoardingPassCard.band)
            .background(Circle().fill(Color(red: 0.99, green: 0.99, blue: 0.98)).frame(width: 20, height: 20))
    }
}

struct PassCountdown: View {
    let departure: Date
    var now = Date()

    var body: some View {
        Group {
            if departure > now {
                Text(departure, style: .relative)
            } else {
                Text("Departed")
            }
        }
        .font(.system(size: 11, weight: .bold, design: .rounded))
        .foregroundStyle(BoardingPassCard.band)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: PassLayout.size.width - BoardingPassCard.stubX - 24, height: 14, alignment: .leading)
    }
}

struct Barcode: View {
    let text: String

    var body: some View {
        Canvas { context, size in
            let bars = PassCodes.bars(for: text)
            // Bars and gaps take turns.
            let unit = size.width / CGFloat(bars.reduce(0, +))
            var x: CGFloat = 0
            for (index, width) in bars.enumerated() {
                let w = CGFloat(width) * unit
                if index % 2 == 0 {
                    context.fill(Path(CGRect(x: x, y: 0, width: w, height: size.height)), with: .color(Color(white: 0.12)))
                }
                x += w
            }
        }
    }
}
