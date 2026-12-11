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
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct PassEntry: TimelineEntry {
    let date: Date
    let kind: PassKindChoice
    /// The pass drawn as a picture, so it keeps its colors on a Clear or Tinted Home Screen.
    /// For the boarding pass, without the plane and countdown, which go on top.
    let card: UIImage?
    let flight: BoardingPass
    var look: WidgetLook = .color
    var backdrop: FrameBackdrop = .dark
}

struct PassProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PassEntry {
        PassEntry(date: .now, kind: .movie, card: nil, flight: BoardingPass())
    }

    func snapshot(for configuration: PassWidgetIntent, in context: Context) async -> PassEntry {
        await entries(for: configuration, count: 1).first ?? placeholder(in: context)
    }

    func timeline(for configuration: PassWidgetIntent, in context: Context) async -> Timeline<PassEntry> {
        if configuration.pass == .flight {
            // The plane moves a little every 15 minutes; the countdown text runs by itself.
            let list = await entries(for: configuration, count: 24)
            return Timeline(entries: list, policy: .after(list.last?.date.addingTimeInterval(900) ?? .now))
        }
        let list = await entries(for: configuration, count: 1)
        return Timeline(entries: list, policy: .after(.now.addingTimeInterval(6 * 3600)))
    }

    private func entries(for configuration: PassWidgetIntent, count: Int) async -> [PassEntry] {
        let passes = PassStore.load()
        let poster = PassStore.poster()
        let card = await MainActor.run { () -> UIImage? in
            let view: AnyView
            switch configuration.pass {
            case .movie: view = AnyView(MovieTicketCard(ticket: passes.movie, poster: poster))
            case .library: view = AnyView(LibraryCardView(card: passes.library))
            case .flight: view = AnyView(BoardingPassCard(pass: passes.flight, showLive: false))
            }
            let renderer = ImageRenderer(content: view.frame(width: PassLayout.size.width, height: PassLayout.size.height))
            renderer.scale = 3
            return renderer.uiImage
        }
        let start = Date.now
        return (0..<count).map { index in
            PassEntry(date: start.addingTimeInterval(Double(index) * 900), kind: configuration.pass, card: card,
                      flight: passes.flight, look: configuration.look, backdrop: configuration.backdrop.backdrop)
        }
    }
}

struct PassWidgetView: View {
    let entry: PassEntry

    var body: some View {
        ScaledPass {
            ZStack(alignment: .topLeading) {
                if let card = entry.card {
                    Image(uiImage: card)
                        .resizable()
                        .widgetAccentedRenderingMode(entry.look.imageRendering)
                        .frame(width: PassLayout.size.width, height: PassLayout.size.height)
                }
                if entry.kind == .flight {
                    PassPlane()
                        .position(BoardingPassCard.planePoint(progress: entry.flight.progress(at: entry.date)))
                    PassCountdown(departure: entry.flight.departure, now: entry.date)
                        .offset(x: BoardingPassCard.countdownOrigin.x, y: BoardingPassCard.countdownOrigin.y)
                }
            }
            .frame(width: PassLayout.size.width, height: PassLayout.size.height, alignment: .topLeading)
        }
        .padding(6)
        .containerBackground(for: .widget) { entry.backdrop.view }
    }
}
