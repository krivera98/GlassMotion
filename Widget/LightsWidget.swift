import AppIntents
import SwiftUI
import WidgetKit

/// One switch on the widget.
struct LightSlot: Identifiable {
    let index: Int
    /// The switch, when it works a bulb; blank switches don't move.
    let switchID: UUID?
    let on: Bool
    var id: Int { index }
}

struct LightsEntry: TimelineEntry {
    let date: Date
    /// The plate and labels as one picture; the levers are drawn over it so they can move.
    let image: UIImage?
    let slots: [LightSlot]
    /// Shown over the plate before anything is set up.
    var message: String?
    var look: WidgetLook = .color
    var tint: Color?
}

enum LightsTimeline {
    /// How often the levers catch up with bulbs switched some other way.
    static let refresh: TimeInterval = 30 * 60

    static func entry(size: CGSize, first: Int, look: WidgetLook,
                      color: ThemeColor, font: ThemeFont, fetch: Bool) async -> LightsEntry {
        let panel = fetch ? await LightStore.refreshStates(maxAge: 120) : LightStore.load()
        return await MainActor.run {
            render(panel, size: size, first: first, look: look, color: color, font: font)
        }
    }

    @MainActor
    private static func render(_ panel: LightPanel, size: CGSize, first: Int, look: WidgetLook,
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
                                  hand: NoteHand(font) ?? .marker, levers: false)
        let renderer = ImageRenderer(content: view)
        renderer.scale = size.width > 500 || size.height > 500 ? 2.5 : 3
        let slots = (0..<layout.count).map { index in
            let item = index < shown.count ? shown[index] : nil
            return LightSlot(index: index, switchID: item?.deviceID == nil ? nil : item?.id, on: switches[index].on)
        }
        let message: String? = if !panel.isConnected {
            "Open GlassMotion › Lights to connect your bulbs"
        } else if panel.switches.isEmpty {
            "Add switches in GlassMotion › Lights"
        } else if let error = panel.lastError {
            error
        } else {
            nil
        }
        return LightsEntry(date: .now, image: renderer.uiImage, slots: slots, message: message,
                           look: look, tint: color.tint)
    }
}

struct LightsWidgetView: View {
    let entry: LightsEntry

    var body: some View {
        GeometryReader { proxy in
            let layout = LightPanelLayout(size: proxy.size)
            let rendering = entry.look.imageRendering
            ZStack(alignment: .topLeading) {
                if let image = entry.image {
                    Image(uiImage: image)
                        .resizable()
                        .widgetAccentedRenderingMode(rendering)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                ForEach(entry.slots) { slot in
                    let target = layout.target(slot.index)
                    if let id = slot.switchID {
                        // A toggle, not a button: iOS moves the lever the moment it's tapped,
                        // before the bulb has answered.
                        Toggle(isOn: slot.on, intent: LightToggleIntent(switchID: id)) {
                            EmptyView()
                        }
                        .toggleStyle(LeverToggleStyle(layout: layout, target: target.size,
                                                      tint: entry.tint, rendering: rendering))
                        .position(x: target.midX, y: target.midY)
                    } else {
                        LeverImage(on: false, layout: layout, tint: entry.tint, rendering: rendering)
                            .position(layout.pivot(slot.index))
                    }
                }
                if let message = entry.message {
                    Text(message)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: Capsule())
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                        .padding(.top, 6)
                }
            }
        }
        // The plate is the whole widget. On a Clear or Tinted Home Screen iOS takes this away
        // and the plate picture stays.
        .containerBackground(for: .widget) {
            lightPlateColor.colorMultiply(entry.tint ?? .white)
        }
    }
}
