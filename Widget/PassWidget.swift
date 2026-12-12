import AppIntents
import SwiftUI
import WidgetKit

enum PassKindChoice: String, AppEnum {
    case movie, library, flight

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Pass"
    static let caseDisplayRepresentations: [PassKindChoice: DisplayRepresentation] = [
        .movie: "Movie Ticket",
        .library: "Library Card",
        .flight: "Boarding Pass",
    ]
}

struct PassEntry: TimelineEntry {
    static let shadowRoom: CGFloat = 12
    let date: Date
    let kind: PassKindChoice
    var size: PassSize = .medium
    /// The pass drawn as a picture, so it keeps its colors on a Clear or Tinted Home Screen.
    /// For the boarding pass, without the plane and countdown, which go on top.
    let card: UIImage?
    let flight: BoardingPass
    var flightStyle: PassStyle = .flight
    var look: WidgetLook = .color
    var backdrop: FrameBackdrop = .dark
    /// The plane, drawn as a picture too, so it keeps its colors on a Clear or Tinted
    /// Home Screen (drawn live it turned white on white there).
    var plane: UIImage?
}

/// The pass widget's timeline.
enum PassTimeline {
    static func placeholder() -> PassEntry {
        PassEntry(date: .now, kind: .movie, card: nil, flight: BoardingPass())
    }

    /// One entry, or for the boarding pass one every 15 minutes so the plane moves.
    static func entries(kind: PassKindChoice, family: WidgetFamily, look: WidgetLook, backdrop: FrameBackdrop,
                        color: ThemeColor, font: ThemeFont, count: Int) async -> [PassEntry] {
        let passes = PassStore.load()
        let poster = PassStore.poster()
        let size: PassSize = switch family {
        case .systemSmall: .small
        case .systemLarge, .systemExtraLarge: .large
        case .systemMedium: .medium
        // iOS 27's tall extra large size.
        default: family.rawValue == 4 ? .large : .medium
        }
        let movieStyle = passes.movieStyle.themed(color, font)
        let libraryStyle = passes.libraryStyle.themed(color, font)
        let flightStyle = passes.flightStyle.themed(color, font)
        let (card, plane) = await MainActor.run { () -> (UIImage?, UIImage?) in
            let view: AnyView
            switch kind {
            case .movie: view = AnyView(MovieTicketCard(ticket: passes.movie, poster: poster, style: movieStyle, size: size))
            case .library: view = AnyView(LibraryCardView(card: passes.library, style: libraryStyle, size: size))
            case .flight: view = AnyView(BoardingPassCard(pass: passes.flight, style: flightStyle, showLive: false, size: size))
            }
            // Drawn with room around it for the shadow.
            let renderer = ImageRenderer(content: view
                .frame(width: size.size.width, height: size.size.height)
                .padding(PassEntry.shadowRoom))
            renderer.scale = 3
            var plane: UIImage?
            if kind == .flight {
                let planeRenderer = ImageRenderer(content: PassPlane(style: flightStyle).frame(width: 24, height: 24))
                planeRenderer.scale = 3
                plane = planeRenderer.uiImage
            }
            return (renderer.uiImage, plane)
        }
        let start = Date.now
        return (0..<count).map { index in
            PassEntry(date: start.addingTimeInterval(Double(index) * 900), kind: kind, size: size, card: card,
                      flight: passes.flight, flightStyle: flightStyle,
                      look: look, backdrop: backdrop, plane: plane)
        }
    }
}

struct PassWidgetView: View {
    let entry: PassEntry

    var body: some View {
        let size = entry.size.size
        let live = BoardingPassCard.Live.of(entry.size)
        ScaledPass(size: size) {
            ZStack(alignment: .topLeading) {
                if let card = entry.card {
                    Image(uiImage: card)
                        .resizable()
                        .widgetAccentedRenderingMode(entry.look.imageRendering)
                        .frame(width: size.width + PassEntry.shadowRoom * 2,
                               height: size.height + PassEntry.shadowRoom * 2)
                        .offset(x: -PassEntry.shadowRoom, y: -PassEntry.shadowRoom)
                }
                if entry.kind == .flight {
                    Group {
                        if let plane = entry.plane {
                            Image(uiImage: plane)
                                .resizable()
                                .widgetAccentedRenderingMode(entry.look.imageRendering)
                                .frame(width: 24, height: 24)
                        } else {
                            PassPlane(style: entry.flightStyle)
                        }
                    }
                    .position(live.planePoint(progress: entry.flight.progress(at: entry.date)))
                    if entry.size != .small {
                        PassCountdown(departure: entry.flight.departure, now: entry.date, style: entry.flightStyle,
                                      width: live.countdownWidth, fontSize: live.countdownSize)
                            .offset(x: live.countdownOrigin.x, y: live.countdownOrigin.y)
                    }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        // The passport runs off the bottom of the small widget, so that one fills it.
        .padding(entry.kind == .flight && entry.size == .small ? 0 : 8)
        .containerBackground(for: .widget) { entry.backdrop.view }
    }
}
