import AppIntents
import SwiftUI
import WidgetKit

struct LightTarget: Identifiable {
    let id: UUID
    let rect: CGRect
}

struct LightsEntry: TimelineEntry {
    let date: Date
    /// The plates, levers and labels as one picture, so they keep their colors on a Clear or
    /// Tinted Home Screen.
    let image: UIImage?
    /// Tap targets, one per switch that has a bulb.
    let targets: [LightTarget]
    /// Shown instead of the plates before anything is set up.
    var message: String?
    var look: WidgetLook = .color
    var wall: FrameBackdrop = .light
}

enum LightsTimeline {
    /// How often the levers catch up with bulbs switched some other way.
    static let refresh: TimeInterval = 15 * 60

    static func entry(size: CGSize, first: Int, look: WidgetLook, wall: FrameBackdrop,
                      color: ThemeColor, font: ThemeFont, fetch: Bool) async -> LightsEntry {
        let panel = fetch ? await LightStore.refreshStates() : LightStore.load()
        return await MainActor.run {
            render(panel, size: size, first: first, look: look, wall: wall, color: color, font: font)
        }
    }

    @MainActor
    private static func render(_ panel: LightPanel, size: CGSize, first: Int, look: WidgetLook, wall: FrameBackdrop,
                               color: ThemeColor, font: ThemeFont) -> LightsEntry {
        let size = size.width > 0 ? size : CGSize(width: 364, height: 170)
        let layout = LightPanelLayout(size: size)
        let start = max(0, min(first - 1, max(0, panel.switches.count - 1)))
        let shown = Array(panel.switches.dropFirst(start).prefix(layout.count))
        // Empty places on the panel are blank switches, always off.
        let switches: [(label: String, on: Bool)] = (0..<layout.count).map { index in
            guard index < shown.count else { return ("", false) }
            let item = shown[index]
            return (item.label, item.deviceID.map { panel.states[$0] ?? false } ?? false)
        }
        let view = LightPanelView(size: size, switches: switches, tint: color.tint,
                                  hand: font == .original ? .marker : NoteHand(font))
        let renderer = ImageRenderer(content: view)
        renderer.scale = size.width > 500 || size.height > 500 ? 2.5 : 3
        let targets = shown.enumerated().compactMap { index, item -> LightTarget? in
            guard item.deviceID != nil, let column = layout.column(index) else { return nil }
            return LightTarget(id: item.id, rect: column)
        }
        let message: String? = if !panel.isConnected {
            "Open GlassMotion › Lights to connect your bulbs"
        } else if panel.switches.isEmpty {
            "Add switches in GlassMotion › Lights"
        } else {
            nil
        }
        return LightsEntry(date: .now, image: renderer.uiImage, targets: targets, message: message,
                           look: look, wall: wall)
    }
}

struct LightsWidgetView: View {
    let entry: LightsEntry

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                if let image = entry.image {
                    Image(uiImage: image)
                        .resizable()
                        .widgetAccentedRenderingMode(entry.look.imageRendering)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                ForEach(entry.targets) { target in
                    Button(intent: LightToggleIntent(switchID: target.id)) {
                        Color.white.opacity(0.001)
                            .frame(width: target.rect.width, height: target.rect.height)
                    }
                    .buttonStyle(.plain)
                    .position(x: target.rect.midX, y: target.rect.midY)
                }
                if let message = entry.message {
                    Text(message)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: Capsule())
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
                        .padding(.bottom, 6)
                }
            }
        }
        .containerBackground(for: .widget) {
            entry.wall.view
        }
    }
}
