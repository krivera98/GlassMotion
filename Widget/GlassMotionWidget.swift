import SwiftUI
import WidgetKit

@main
struct GlassMotionWidgetBundle: WidgetBundle {
    var body: some Widget {
        GlassMotionWidget()
        SkyMapWidget()
        PassWidget()
    }
}

struct GlassMotionWidget: Widget {
    let kind = "GlassMotionWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectMediaIntent.self, provider: MediaProvider()) { entry in
            MediaWidgetView(entry: entry)
        }
        .configurationDisplayName("GIF & Video")
        .description("Shows a GIF, short video or photo from GlassMotion.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        // Edge to edge: no padding around the picture.
        .contentMarginsDisabled()
    }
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
    /// Shown when there is nothing to display, to tell a missing App Group from an empty library.
    var diagnostics: String = ""
}

struct MediaProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MediaEntry {
        MediaEntry(date: .now, item: nil, frames: [], animate: false, fill: true)
    }

    func snapshot(for configuration: SelectMediaIntent, in context: Context) async -> MediaEntry {
        entry(for: configuration)
    }

    func timeline(for configuration: SelectMediaIntent, in context: Context) async -> Timeline<MediaEntry> {
        // One entry is enough: the animation runs by itself (see AnimatedFramesView).
        // The app reloads the widget when media is added, renamed or deleted.
        Timeline(entries: [entry(for: configuration)], policy: .never)
    }

    private func entry(for configuration: SelectMediaIntent) -> MediaEntry {
        MediaStore.leaveNote(from: "widget")
        let item = configuration.media.flatMap { MediaStore.item(id: $0.id) }
            ?? MediaStore.allItems().first
        let frames = item.map { MediaStore.loadFrames(for: $0) } ?? []
        return MediaEntry(
            date: .now,
            item: item,
            frames: frames,
            animate: configuration.animate,
            fill: configuration.sizing == .fill,
            look: configuration.look,
            frame: configuration.frame.style,
            backdrop: configuration.backdrop.backdrop,
            diagnostics: diagnostics()
        )
    }

    private func diagnostics() -> String {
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
                               rendering: entry.look.imageRendering, stills: entry.frames) { cell in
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

    /// The picture, playing if it can. Copy `cell` of `count` starts at a different point
    /// in the loop (or, when still, shows a different frame).
    @ViewBuilder
    private func picture(cell: Int, of count: Int, fill: Bool) -> some View {
        let offset = entry.frames.count * cell / max(1, count)
        if entry.animate, entry.frames.count > 1, let item = entry.item, item.isAnimated,
           ClockHandRotation.isAvailable {
            AnimatedFramesView(frames: entry.frames, period: item.duration, fill: fill, look: entry.look, phase: offset)
        } else {
            FrameView(image: entry.frames[min(offset, entry.frames.count - 1)], fill: fill, look: entry.look)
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
