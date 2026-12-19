import SwiftUI
import WidgetKit

@main
struct GlassMotionWidgetBundle: WidgetBundle {
    var body: some Widget {
        GlassMotionWidget()
        LockScreenWidget()
    }
}

/// The one widget: add it in any size, then Edit Widget picks what it shows.
struct GlassMotionWidget: Widget {
    let kind = "GlassMotionWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectMediaIntent.self, provider: GlassProvider()) { entry in
            GlassWidgetView(entry: entry)
        }
        .configurationDisplayName("GlassMotion")
        .description("A photo, GIF or video in a frame, a bulletin board, light switches and a dimmer for your smart bulbs, your companion, the sky above you, or a pass. Touch and hold it and choose Edit Widget to pick.")
        .supportedFamilies(Self.families)
        // Edge to edge: no padding around the picture.
        .contentMarginsDisabled()
    }
}

extension GlassMotionWidget {
    /// The sizes offered when adding the widget. iOS 27 adds an extra large size on iPhone,
    /// a whole Home Screen page standing up. The build's SDK predates it and marks it as
    /// visionOS only, so it's reached through its raw value, and only on iOS 27 or later.
    static var families: [WidgetFamily] {
        var families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge]
        if #available(iOS 27.0, *), let portrait = WidgetFamily(rawValue: 4),
           String(describing: portrait).contains("Portrait") {
            families.append(portrait)
        }
        return families
    }
}

enum GlassEntryContent {
    case media(MediaEntry)
    case sky(SkyEntry)
    case pass(PassEntry)
    case board(BoardEntry)
    case lights(LightsEntry)
    case dimmer(DimmerEntry)
    case companion(CompanionEntry)
}

struct GlassEntry: TimelineEntry {
    let date: Date
    let content: GlassEntryContent
}

struct GlassWidgetView: View {
    let entry: GlassEntry

    var body: some View {
        switch entry.content {
        case .media(let media): MediaWidgetView(entry: media)
        case .sky(let sky): SkyWidgetView(entry: sky)
        case .pass(let pass): PassWidgetView(entry: pass)
        case .board(let board): BoardWidgetView(entry: board)
        case .lights(let lights): LightsWidgetView(entry: lights)
        case .dimmer(let dimmer): DimmerWidgetView(entry: dimmer)
        case .companion(let companion): CompanionWidgetView(entry: companion)
        }
    }
}

struct GlassProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GlassEntry {
        GlassEntry(date: .now, content: .media(MediaEntry(date: .now, item: nil, frames: [], animate: false, fill: true)))
    }

    func snapshot(for configuration: SelectMediaIntent, in context: Context) async -> GlassEntry {
        switch configuration.content {
        case .media:
            return GlassEntry(date: .now, content: .media(MediaTimeline.entry(for: configuration, size: context.displaySize)))
        case .sky:
            let settings = resolvedSkySettings(look: configuration.skyLook, labels: configuration.labels)
            return GlassEntry(date: .now, content: .sky(SkyTimeline.snapshot(settings, color: configuration.colors.theme,
                                                                              font: configuration.font.theme)))
        case .pass:
            let entry = await passEntries(configuration, family: context.family, count: 1).first ?? PassTimeline.placeholder()
            return GlassEntry(date: .now, content: .pass(entry))
        case .board:
            return GlassEntry(date: .now, content: .board(await boardEntry(configuration, context)))
        case .lights:
            return GlassEntry(date: .now, content: .lights(await lightsEntry(configuration, context, fetch: false)))
        case .dimmer:
            return GlassEntry(date: .now, content: .dimmer(await dimmerEntry(configuration, fetch: false)))
        case .companion:
            let list = await CompanionTimeline.entries(room: configuration.companionRoom, size: context.displaySize,
                                                       look: configuration.look, preview: true)
            return GlassEntry(date: .now, content: .companion(list[0]))
        }
    }

    func timeline(for configuration: SelectMediaIntent, in context: Context) async -> Timeline<GlassEntry> {
        switch configuration.content {
        case .media:
            // One entry is enough: the animation runs by itself (see AnimatedFramesView).
            // The app reloads the widget when media is added, renamed or deleted.
            return Timeline(entries: [GlassEntry(date: .now, content: .media(MediaTimeline.entry(for: configuration, size: context.displaySize)))],
                            policy: .never)
        case .sky:
            let settings = resolvedSkySettings(look: configuration.skyLook, labels: configuration.labels)
            let list = await SkyTimeline.entries(settings, color: configuration.colors.theme, font: configuration.font.theme)
            return Timeline(entries: list.map { GlassEntry(date: $0.date, content: .sky($0)) },
                            policy: .after(Date.now.addingTimeInterval(SkyTimeline.refresh)))
        case .pass:
            if configuration.pass == .flight {
                // The plane moves a little every 15 minutes; the countdown text runs by itself.
                let list = await passEntries(configuration, family: context.family, count: 24)
                return Timeline(entries: list.map { GlassEntry(date: $0.date, content: .pass($0)) },
                                policy: .after(list.last?.date.addingTimeInterval(900) ?? .now))
            }
            let list = await passEntries(configuration, family: context.family, count: 1)
            return Timeline(entries: list.map { GlassEntry(date: $0.date, content: .pass($0)) },
                            policy: .after(.now.addingTimeInterval(6 * 3600)))
        case .board:
            // Redrawn when the app saves the board or something on it is tapped, and when an
            // open menu lapses.
            let entry = await boardEntry(configuration, context)
            return Timeline(entries: [GlassEntry(date: .now, content: .board(entry))],
                            policy: entry.expires.map { .after($0) } ?? .never)
        case .lights:
            // After a tap the lever shows the new position straight away; the bulbs are asked
            // again every so often in case they were switched some other way.
            let entry = await lightsEntry(configuration, context, fetch: !context.isPreview)
            return Timeline(entries: [GlassEntry(date: .now, content: .lights(entry))],
                            policy: .after(.now.addingTimeInterval(LightsTimeline.refresh)))
        case .dimmer:
            let entry = await dimmerEntry(configuration, fetch: !context.isPreview)
            return Timeline(entries: [GlassEntry(date: .now, content: .dimmer(entry))],
                            policy: .after(.now.addingTimeInterval(LightsTimeline.refresh)))
        case .companion:
            // Entries for each move, topic and countdown over the next two hours; the walk
            // between rooms is the change from one entry to the next.
            let list = await CompanionTimeline.entries(room: configuration.companionRoom, size: context.displaySize,
                                                       look: configuration.look, preview: context.isPreview)
            var next = list.last.map { max($0.date, .now.addingTimeInterval(900)) } ?? .now.addingTimeInterval(3600)
            // When it can see what's playing, look again when the song ends, or every half hour.
            if CompanionMusic.canCheck {
                let state = CompanionStore.load()
                let check = state.isListening(at: .now) ? min(state.listening!.until, .now.addingTimeInterval(600))
                                                        : .now.addingTimeInterval(1800)
                next = min(next, max(check, .now.addingTimeInterval(120)))
            }
            // With Dayboard, look every half hour for the TV being turned on or off.
            if CompanionTV.helper(CompanionStore.load()) != nil {
                next = min(next, .now.addingTimeInterval(1800))
            }
            return Timeline(entries: list.map { GlassEntry(date: $0.date, content: .companion($0)) },
                            policy: .after(next))
        }
    }

    private func lightsEntry(_ configuration: SelectMediaIntent, _ context: Context, fetch: Bool) async -> LightsEntry {
        await LightsTimeline.entry(size: context.displaySize, first: configuration.firstSwitch, look: configuration.look,
                                   color: configuration.colors.theme,
                                   font: configuration.font.theme, fetch: fetch)
    }

    private func dimmerEntry(_ configuration: SelectMediaIntent, fetch: Bool) async -> DimmerEntry {
        await DimmerTimeline.entry(light: configuration.dimmerLight, look: configuration.look,
                                   color: configuration.colors.theme, font: configuration.font.theme, fetch: fetch)
    }

    private func boardEntry(_ configuration: SelectMediaIntent, _ context: Context) async -> BoardEntry {
        await BoardTimeline.entry(board: configuration.board, size: context.displaySize, look: configuration.look,
                                  bare: configuration.boardBackdrop == .none, color: configuration.colors.theme,
                                  font: configuration.font.theme)
    }

    private func passEntries(_ configuration: SelectMediaIntent, family: WidgetFamily, count: Int) async -> [PassEntry] {
        await PassTimeline.entries(kind: configuration.pass, family: family, look: configuration.look,
                                   backdrop: configuration.backdrop.backdrop, color: configuration.colors.theme,
                                   font: configuration.font.theme, count: count)
    }
}

/// One picture the widget can show: the item and its frames.
struct MediaClip {
    let item: MediaItem
    let frames: [UIImage]
}

struct MediaEntry: TimelineEntry {
    let date: Date
    let item: MediaItem?
    let frames: [UIImage]
    let animate: Bool
    let fill: Bool
    var look: WidgetLook = .color
    var frame: PhotoFrameStyle = .plain
    var backdrop: FrameBackdrop = .dark
    /// The second and third photos chosen for frames that hold more than one.
    var extras: [MediaClip] = []
    var theme = FrameTheme()
    /// Shown when there is nothing to display, to tell a missing App Group from an empty library.
    var diagnostics: String = ""
}

enum MediaTimeline {
    static func entry(for configuration: SelectMediaIntent, size: CGSize) -> MediaEntry {
        MediaStore.leaveNote(from: "widget")
        let item = configuration.media.flatMap { MediaStore.item(id: $0.id) }
            ?? MediaStore.allItems().first
        // The second and third photos only show in frames that hold more than one.
        let extraItems = configuration.frame == .plain ? [] : [configuration.media2, configuration.media3]
            .compactMap { $0.flatMap { MediaStore.item(id: $0.id) } }
        let size = size.width > 0 ? size : CGSize(width: 364, height: 382)
        let loaded = MediaStore.widgetFrames(for: [item].compactMap { $0 } + extraItems, size: size)
        let frames = item == nil ? [] : loaded.first ?? []
        let extras = zip(extraItems, loaded.dropFirst(item == nil ? 0 : 1)).compactMap { extra, frames -> MediaClip? in
            frames.isEmpty ? nil : MediaClip(item: extra, frames: frames)
        }
        return MediaEntry(
            date: .now,
            item: item,
            frames: frames,
            animate: configuration.animate,
            fill: configuration.sizing == .fill,
            look: configuration.look,
            frame: configuration.frame.style,
            backdrop: configuration.backdrop.backdrop,
            extras: extras,
            theme: FrameTheme(color: configuration.colors.theme, font: configuration.font.theme, caption: item?.name ?? ""),
            diagnostics: diagnostics()
        )
    }

    private static func diagnostics() -> String {
        let group = AppGroup.identifier ?? "no App Group"
        let app = MediaStore.noteDate(from: "app") == nil ? "app not seen" : "app seen"
        return "\(group)\n\(AppGroup.resolved.source.rawValue) · \(app)"
    }
}

struct MediaWidgetView: View {
    let entry: MediaEntry

    var body: some View {
        content
            // In tinted and clear (Liquid Glass) modes iOS removes this background and
            // shows glass instead; the picture itself stays, in full color. With a frame,
            // that leaves the frame floating on the glass.
            .containerBackground(for: .widget) {
                if entry.frame == .plain || entry.frames.isEmpty {
                    Color.black
                } else {
                    entry.backdrop.view
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if entry.frames.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "photo.stack")
                    .font(.title2)
                Text("Add a GIF or video in GlassMotion")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                if !entry.diagnostics.isEmpty {
                    Text(entry.diagnostics)
                        .font(.system(size: 8).monospaced())
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.5)
                }
            }
            .padding()
        } else if entry.frame == .plain {
            picture(cell: 0, of: 1, fill: entry.fill)
        } else {
            GeometryReader { geometry in
                let cells = entry.frame.cellCount(for: geometry.size)
                PhotoFrameView(style: entry.frame, photoAspect: photoAspect,
                               rendering: entry.look.imageRendering, stills: entry.frames,
                               backPhotos: entry.extras.compactMap(\.frames.first), theme: entry.theme) { cell in
                    // Inside a frame the picture always fills its opening.
                    picture(cell: cell, of: cells, fill: true)
                }
            }
        }
    }

    private var photoAspect: CGFloat {
        guard let item = entry.item, item.pixelHeight > 0 else { return 1 }
        return CGFloat(item.pixelWidth) / CGFloat(item.pixelHeight)
    }

    /// The picture for copy `cell` of `count`: the first photo, then the second and third
    /// when chosen, round again if there are more copies. Copies of the same picture start at
    /// a different point in the loop (or, when still, show a different frame).
    @ViewBuilder
    private func picture(cell: Int, of count: Int, fill: Bool) -> some View {
        let extras: [(item: MediaItem?, frames: [UIImage])] = entry.frame == .photoStack ? []
            : entry.extras.map { clip -> (item: MediaItem?, frames: [UIImage]) in (clip.item, clip.frames) }
        let clips: [(item: MediaItem?, frames: [UIImage])] = [(entry.item, entry.frames)] + extras
        let clip = clips[cell % clips.count]
        let round = cell / clips.count, rounds = max(1, (count + clips.count - 1) / clips.count)
        let offset = clip.frames.count * round / rounds
        if entry.animate, clip.frames.count > 1, let item = clip.item, item.isAnimated,
           ClockHandRotation.isAvailable {
            AnimatedFramesView(frames: clip.frames, period: item.duration, fill: fill, look: entry.look, phase: offset)
        } else {
            FrameView(image: clip.frames[min(offset, clip.frames.count - 1)], fill: fill, look: entry.look)
        }
    }
}

/// One frame, sized to the widget.
struct FrameView: View {
    let image: UIImage
    let fill: Bool
    var look: WidgetLook = .color

    var body: some View {
        GeometryReader { geometry in
            Image(uiImage: image)
                .resizable()
                // The key line for Liquid Glass: with .fullColor (the Color style) the
                // picture keeps its colors on a Clear or Tinted Home Screen; the Glass
                // style lets iOS tint it like the other widgets.
                .widgetAccentedRenderingMode(look.imageRendering)
                .aspectRatio(contentMode: fill ? .fill : .fit)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
        }
    }
}
