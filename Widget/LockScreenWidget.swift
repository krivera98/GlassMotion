import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Settings

/// What a Lock Screen widget shows.
enum LockContent: String, AppEnum {
    case media, sky, pass

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Show"
    static let caseDisplayRepresentations: [LockContent: DisplayRepresentation] = [
        .media: "Photo, GIF or Video",
        .sky: "Sky Map",
        .pass: "Pass",
    ]
}

struct LockScreenIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "GlassMotion Lock Screen"
    static let description = IntentDescription("A GIF or video, the sky above you, or a pass, on the Lock Screen.")

    @Parameter(title: "Show", default: .media)
    var content: LockContent

    @Parameter(title: "Media")
    var media: MediaEntity?

    @Parameter(title: "Animate", default: true)
    var animate: Bool

    @Parameter(title: "Pass", default: .flight)
    var pass: PassKindChoice

    static var parameterSummary: some ParameterSummary {
        Switch(\.$content) {
            Case(.media) {
                Summary("Show \(\.$content)") {
                    \.$media
                    \.$animate
                }
            }
            Case(.pass) {
                Summary("Show \(\.$content)") {
                    \.$pass
                }
            }
            DefaultCase {
                Summary("Show \(\.$content)")
            }
        }
    }
}

// MARK: - Widget

struct LockScreenWidget: Widget {
    let kind = "GlassMotionLockWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: LockScreenIntent.self, provider: LockProvider()) { entry in
            LockWidgetView(entry: entry)
        }
        .configurationDisplayName("GlassMotion")
        .description("A GIF or video, the sky map, or a pass. Touch and hold it and choose Edit Widget to pick.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

enum LockEntryContent {
    case media(item: MediaItem?, frames: [UIImage], animate: Bool)
    case sky(SkyScene?)
    case pass(PassKindChoice, SavedPasses)
}

struct LockEntry: TimelineEntry {
    let date: Date
    let content: LockEntryContent
}

struct LockProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LockEntry {
        LockEntry(date: .now, content: .sky(SkyTimeline.placeholder().scene))
    }

    func snapshot(for configuration: LockScreenIntent, in context: Context) async -> LockEntry {
        await timeline(for: configuration, in: context).entries.first ?? placeholder(in: context)
    }

    func timeline(for configuration: LockScreenIntent, in context: Context) async -> Timeline<LockEntry> {
        switch configuration.content {
        case .media:
            let item = configuration.media.flatMap { MediaStore.item(id: $0.id) } ?? MediaStore.allItems().first
            let frames = item.map { Self.smallFrames(for: $0, family: context.family) } ?? []
            return Timeline(entries: [LockEntry(date: .now, content: .media(item: item, frames: frames,
                                                                             animate: configuration.animate))],
                            policy: .never)
        case .sky:
            let settings = SkyWidgetSettings.load()
            let list = await SkyTimeline.entries(settings, color: .original, font: .original)
            return Timeline(entries: list.map { LockEntry(date: $0.date, content: .sky($0.scene)) },
                            policy: .after(.now.addingTimeInterval(SkyTimeline.refresh)))
        case .pass:
            let passes = PassStore.load()
            if configuration.pass == .flight {
                // The countdown text runs by itself; the gauge steps every 15 minutes.
                let start = Date.now
                let list = (0..<24).map {
                    LockEntry(date: start.addingTimeInterval(Double($0) * 900), content: .pass(.flight, passes))
                }
                return Timeline(entries: list, policy: .after(start.addingTimeInterval(24 * 900)))
            }
            return Timeline(entries: [LockEntry(date: .now, content: .pass(configuration.pass, passes))],
                            policy: .after(.now.addingTimeInterval(3 * 3600)))
        }
    }

    /// Lock Screen widgets get little memory: the frames, small, and at most 30 of them.
    private static func smallFrames(for item: MediaItem, family: WidgetFamily) -> [UIImage] {
        let all = MediaStore.loadFrames(for: item)
        guard !all.isEmpty else { return [] }
        let step = max(1, Int((Double(all.count) / 30).rounded(.up)))
        let picked = stride(from: 0, to: all.count, by: step).map { all[$0] }
        let side: CGFloat = family == .accessoryRectangular ? 170 : 80
        return picked.map { $0.lockThumbnail(fitting: side) }
    }
}

extension UIImage {
    /// The image at most `side` points on its short side (so it can fill), at 2x.
    func lockThumbnail(fitting side: CGFloat) -> UIImage {
        let short = min(size.width, size.height)
        guard short > side * 2 else { return self }
        let k = side * 2 / short
        let target = CGSize(width: (size.width * k).rounded(), height: (size.height * k).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

// MARK: - Views

struct LockWidgetView: View {
    let entry: LockEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .containerBackground(for: .widget) { Color.clear }
    }

    @ViewBuilder
    private var content: some View {
        switch entry.content {
        case .media(let item, let frames, let animate):
            LockMediaView(item: item, frames: frames, animate: animate, family: family)
        case .sky(let scene):
            LockSkyView(scene: scene, family: family)
        case .pass(let kind, let passes):
            LockPassView(kind: kind, passes: passes, date: entry.date, family: family)
        }
    }
}

/// A GIF, video or photo, round or in a rounded rectangle. The Lock Screen shows it in
/// one tint, like everything there.
struct LockMediaView: View {
    let item: MediaItem?
    let frames: [UIImage]
    let animate: Bool
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(item?.name ?? "GlassMotion", systemImage: item?.isAnimated == true ? "play.rectangle" : "photo")
        default:
            Group {
                if frames.isEmpty {
                    ZStack {
                        AccessoryWidgetBackground()
                        Image(systemName: "photo.stack").font(.title3)
                    }
                } else if animate, frames.count > 1, let item, item.isAnimated, ClockHandRotation.isAvailable {
                    AnimatedFramesView(frames: frames, period: item.duration, fill: true)
                } else {
                    FrameView(image: frames[0], fill: true)
                }
            }
            .clipShape(family == .accessoryCircular
                       ? AnyShape(Circle())
                       : AnyShape(RoundedRectangle(cornerRadius: 12, style: .continuous)))
        }
    }
}

/// The sky map: the whole dome in the circle; the dome and what's up beside it in the
/// rectangle; the Moon and the planets up in the line of text.
struct LockSkyView: View {
    let scene: SkyScene?
    let family: WidgetFamily

    private var planetsUp: [String] {
        guard let scene else { return [] }
        return scene.markers.filter { $0.kind == .planet && $0.position.altitude > 0 }.map(\.name)
    }

    private var moonSymbol: String {
        guard let moon = scene?.moon else { return "moon.stars" }
        switch moon.phaseName {
        case "New Moon": return "moonphase.new.moon"
        case "Full Moon": return "moonphase.full.moon"
        case "First Quarter": return "moonphase.first.quarter"
        case "Last Quarter": return "moonphase.last.quarter"
        case "Waxing Crescent": return "moonphase.waxing.crescent"
        case "Waning Crescent": return "moonphase.waning.crescent"
        case "Waxing Gibbous": return "moonphase.waxing.gibbous"
        default: return "moonphase.waning.gibbous"
        }
    }

    var body: some View {
        if let scene {
            switch family {
            case .accessoryInline:
                Label(planetsUp.isEmpty ? (scene.moon?.phaseName ?? "Sky")
                      : planetsUp.prefix(3).joined(separator: ", ") + " up",
                      systemImage: moonSymbol)
            case .accessoryCircular:
                SkyMapImage(scene: scene, showLabels: false, glass: true)
                    .clipShape(Circle())
            default:
                HStack(spacing: 8) {
                    SkyMapImage(scene: scene, showLabels: false, glass: true)
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        if let moon = scene.moon {
                            Label(moon.phaseName, systemImage: moonSymbol)
                                .font(.headline)
                                .widgetAccentable()
                            Text("\(Int((moon.illumination * 100).rounded()))% lit · \(moon.isUp ? "up now" : "set")")
                                .font(.caption)
                        }
                        Text(planetsUp.isEmpty ? "No planets up" : planetsUp.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
            }
        } else {
            switch family {
            case .accessoryInline: Label("Open GlassMotion › Sky", systemImage: "location")
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "location.circle").font(.title3)
                }
            }
        }
    }
}

/// The passes, as Lock Screen gauges and text.
struct LockPassView: View {
    let kind: PassKindChoice
    let passes: SavedPasses
    let date: Date
    let family: WidgetFamily

    var body: some View {
        switch kind {
        case .flight: flight
        case .library: library
        case .movie: movie
        }
    }

    // MARK: Boarding pass

    private var flightPass: BoardingPass { passes.flight }

    private var route: String {
        let from = flightPass.from.isEmpty ? "—" : flightPass.from
        let to = flightPass.to.isEmpty ? "—" : flightPass.to
        return "\(from) → \(to)"
    }

    /// "3d", "5h", "40m", or "now".
    private var shortCountdown: String {
        let seconds = flightPass.departure.timeIntervalSince(date)
        if seconds <= 0 { return "now" }
        if seconds >= 86400 * 2 { return "\(Int(seconds / 86400))d" }
        if seconds >= 3600 { return "\(Int(seconds / 3600))h" }
        return "\(max(1, Int(seconds / 60)))m"
    }

    @ViewBuilder
    private var flight: some View {
        switch family {
        case .accessoryInline:
            if flightPass.departure > date {
                Text("\(Image(systemName: "airplane")) \(flightPass.to.isEmpty ? "Flight" : flightPass.to) in \(flightPass.departure, style: .relative)")
            } else {
                Label("\(route) · boarding", systemImage: "airplane")
            }
        case .accessoryCircular:
            Gauge(value: flightPass.progress(at: date)) {
                Image(systemName: "airplane")
            } currentValueLabel: {
                Text(shortCountdown)
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
        default:
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(route).font(.headline).widgetAccentable()
                    Spacer(minLength: 4)
                    Image(systemName: "airplane")
                }
                Text([flightPass.flight, flightPass.gate.isEmpty ? "" : "Gate \(flightPass.gate)",
                      flightPass.seat.isEmpty ? "" : "Seat \(flightPass.seat)"]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .lineLimit(1)
                Gauge(value: flightPass.progress(at: date)) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                if flightPass.departure > date {
                    Text("Departs \(flightPass.departure, style: .relative)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Boarding").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Library card

    private var card: LibraryCard { passes.library }

    private var libraryProgress: Double {
        card.totalPages > 0 ? min(1, Double(card.pagesRead) / Double(card.totalPages)) : 0
    }

    @ViewBuilder
    private var library: some View {
        switch family {
        case .accessoryInline:
            Label(card.title.isEmpty ? "No book yet" : "\(card.title) · \(card.progressText(now: date))",
                  systemImage: "book")
        case .accessoryCircular:
            Gauge(value: libraryProgress) {
                Image(systemName: "book")
            } currentValueLabel: {
                Text(card.percent.map { "\($0)%" } ?? "\(card.daysLeft(now: date))d")
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
        default:
            VStack(alignment: .leading, spacing: 2) {
                Text(card.title.isEmpty ? "No book yet" : card.title)
                    .font(.headline)
                    .lineLimit(1)
                    .widgetAccentable()
                if !card.author.isEmpty {
                    Text(card.author).font(.caption).lineLimit(1)
                }
                Gauge(value: libraryProgress) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                Text(card.progressText(now: date))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: Movie ticket

    private var ticket: MovieTicket { passes.movie }

    @ViewBuilder
    private var movie: some View {
        switch family {
        case .accessoryInline:
            Label(ticket.title.isEmpty ? "No film yet" : "\(ticket.title) \(ticket.stars)", systemImage: "ticket")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "film").font(.caption)
                    if let rating = ticket.rating {
                        Text(rating.formatted(.number.precision(.fractionLength(0...1))))
                            .font(.system(.title3, design: .rounded).bold())
                        Image(systemName: "star.fill").font(.system(size: 7))
                    } else {
                        Text(ticket.title.isEmpty ? "—" : String(ticket.title.prefix(10)))
                            .font(.caption2)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                }
                .widgetAccentable()
            }
        default:
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(ticket.title.isEmpty ? "No film yet" : ticket.title)
                        .font(.headline)
                        .lineLimit(1)
                        .widgetAccentable()
                    Spacer(minLength: 4)
                    Image(systemName: "ticket")
                }
                Text([ticket.year, ticket.director].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .lineLimit(1)
                if !ticket.stars.isEmpty {
                    Text(ticket.stars).font(.caption)
                }
                Text("Watched \(ticket.watched.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
