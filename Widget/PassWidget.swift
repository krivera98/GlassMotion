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

struct PassWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Pass"
    static let description = IntentDescription("Pick the ticket, card or boarding pass to show. Fill them in on the app's Pass tab.")

    @Parameter(title: "Pass", default: .movie)
    var pass: PassKindChoice

    @Parameter(title: "Style", default: .color)
    var look: WidgetLook

    @Parameter(title: "Background", default: .dark)
    var backdrop: FrameBackdropChoice
}

struct PassWidget: Widget {
    let kind = "PassWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: PassWidgetIntent.self, provider: PassProvider()) { entry in
            PassWidgetView(entry: entry)
        }
        .configurationDisplayName("Pass")
        .description("Your last film as a movie ticket, your book as a library card, or your next flight as a boarding pass.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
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
}

struct PassProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PassEntry {
        PassEntry(date: .now, kind: .movie, card: nil, flight: BoardingPass())
    }

    func snapshot(for configuration: PassWidgetIntent, in context: Context) async -> PassEntry {
        await entries(for: configuration, family: context.family, count: 1).first ?? placeholder(in: context)
    }

    func timeline(for configuration: PassWidgetIntent, in context: Context) async -> Timeline<PassEntry> {
        if configuration.pass == .flight {
            // The plane moves a little every 15 minutes; the countdown text runs by itself.
            let list = await entries(for: configuration, family: context.family, count: 24)
            return Timeline(entries: list, policy: .after(list.last?.date.addingTimeInterval(900) ?? .now))
        }
        let list = await entries(for: configuration, family: context.family, count: 1)
        return Timeline(entries: list, policy: .after(.now.addingTimeInterval(6 * 3600)))
    }

    private func entries(for configuration: PassWidgetIntent, family: WidgetFamily, count: Int) async -> [PassEntry] {
        let passes = PassStore.load()
        let poster = PassStore.poster()
        let size: PassSize = switch family {
        case .systemSmall: .small
        case .systemLarge, .systemExtraLarge: .large
        default: .medium
        }
        let card = await MainActor.run { () -> UIImage? in
            let view: AnyView
            switch configuration.pass {
            case .movie: view = AnyView(MovieTicketCard(ticket: passes.movie, poster: poster, style: passes.movieStyle, size: size))
            case .library: view = AnyView(LibraryCardView(card: passes.library, style: passes.libraryStyle, size: size))
            case .flight: view = AnyView(BoardingPassCard(pass: passes.flight, style: passes.flightStyle, showLive: false, size: size))
            }
            // Drawn with room around it for the shadow.
            let renderer = ImageRenderer(content: view
                .frame(width: size.size.width, height: size.size.height)
                .padding(PassEntry.shadowRoom))
            renderer.scale = 3
            return renderer.uiImage
        }
        let start = Date.now
        return (0..<count).map { index in
            PassEntry(date: start.addingTimeInterval(Double(index) * 900), kind: configuration.pass, size: size, card: card,
                      flight: passes.flight, flightStyle: passes.flightStyle,
                      look: configuration.look, backdrop: configuration.backdrop.backdrop)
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
                    PassPlane(style: entry.flightStyle)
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
