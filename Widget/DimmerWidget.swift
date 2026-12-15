import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Choosing the light

/// A switch from the Lights tab, for the dimmer widget's Edit Widget menu.
struct LightSwitchEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Light"
    static let defaultQuery = LightSwitchQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ item: LightSwitch, panel: LightPanel) {
        id = item.id.uuidString
        let label = item.label.trimmingCharacters(in: .whitespaces)
        name = label.isEmpty ? (panel.device(item.deviceID)?.name ?? "Light") : label
    }
}

struct LightSwitchQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [LightSwitchEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [LightSwitchEntity] {
        let panel = LightStore.load()
        return panel.switches.filter { $0.deviceID != nil }.map { LightSwitchEntity($0, panel: panel) }
    }

    func defaultResult() async -> LightSwitchEntity? {
        try? await suggestedEntities().first
    }
}

// MARK: - Timeline

struct DimmerEntry: TimelineEntry {
    let date: Date
    var switchID: UUID?
    var label = ""
    var on = false
    var level: LightLevel?
    /// Which sliders this bulb has.
    var settings: [LightSetting] = []
    var message: String?
    var look: WidgetLook = .color
    var tint: Color?
    var hand: NoteHand = .marker
}

enum DimmerTimeline {
    static func entry(light: LightSwitchEntity?, look: WidgetLook, color: ThemeColor, font: ThemeFont,
                      fetch: Bool) async -> DimmerEntry {
        let panel = fetch ? await LightStore.refreshStates(maxAge: 120) : LightStore.load()
        var entry = DimmerEntry(date: .now, look: look, tint: color.tint, hand: NoteHand(font) ?? .marker)
        let item = light.flatMap { chosen in panel.switches.first { $0.id.uuidString == chosen.id } }
            ?? panel.switches.first { $0.deviceID?.hasPrefix("light.") == true }
            ?? panel.switches.first { $0.deviceID != nil }
        guard panel.isConnected else {
            entry.message = "Open GlassMotion › Lights to connect your bulbs"
            entry.settings = LightSetting.allCases
            return entry
        }
        guard let item, let device = item.deviceID else {
            entry.message = "Add a light in GlassMotion › Lights"
            entry.settings = LightSetting.allCases
            return entry
        }
        let level = panel.levels?[device]
        entry.switchID = item.id
        entry.label = LightSwitchEntity(item, panel: panel).name
        entry.on = panel.states[device] ?? false
        entry.level = level
        if panel.activeHub != .homeAssistant || !device.hasPrefix("light.") {
            entry.message = panel.activeHub == .homeAssistant ? "This one only switches on and off" : "Dimming needs Home Assistant"
        } else if let level {
            entry.settings = LightSetting.allCases.filter {
                switch $0 {
                case .brightness: level.dims
                case .warmth: level.warms
                case .color: level.colors
                }
            }
        } else {
            entry.settings = LightSetting.allCases
        }
        if entry.message == nil { entry.message = panel.tapError }
        return entry
    }
}

// MARK: - Drawing

/// A dimmer plate: the light's taped label, a small on/off rocker, and a fader for each of
/// brightness, white and color. Widgets can't drag, so each fader is a row of tap spots and
/// the knob jumps to the one tapped.
struct DimmerWidgetView: View {
    let entry: DimmerEntry

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let k = min(size.width / 170, size.height / 170, 1.6)
            let pad = 14 * k
            VStack(alignment: .leading, spacing: 0) {
                header(k: k)
                    .frame(height: 30 * k)
                Spacer(minLength: 4 * k)
                VStack(spacing: 6 * k) {
                    ForEach(entry.settings, id: \.self) { setting in
                        FaderRow(setting: setting, entry: entry, k: k)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .padding(pad)
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .bottom) {
                if let message = entry.message {
                    Text(message)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(6)
                }
            }
        }
        .containerBackground(for: .widget) {
            lightPlateColor.colorMultiply(entry.tint ?? .white)
        }
    }

    private func header(k: CGFloat) -> some View {
        HStack(spacing: 6 * k) {
            ZStack {
                RenderedLayer(name: "tape-1", size: CGSize(width: 86 * k, height: 86 * k * 128 / 340),
                              rendering: entry.look.imageRendering)
                Text(entry.label.isEmpty ? "Light" : entry.label)
                    .font(entry.hand.font(12 * k))
                    .foregroundStyle(Color(red: 0.12, green: 0.12, blue: 0.2).opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .frame(width: 70 * k)
            }
            .rotationEffect(.degrees(-2))
            Spacer(minLength: 0)
            if let id = entry.switchID {
                Toggle(isOn: entry.on, intent: LightToggleIntent(switchID: id)) { EmptyView() }
                    .toggleStyle(RockerToggleStyle(k: k))
            } else {
                RockerToggleStyle.Rocker(on: false, k: k)
            }
        }
    }
}

/// One fader: a groove with the setting's colors, a cap that sits at the current value, and
/// tap spots along it.
private struct FaderRow: View {
    let setting: LightSetting
    let entry: DimmerEntry
    let k: CGFloat

    /// Where the cap sits, 0...1, or nil to park it at the start.
    private var value: Double? {
        guard let level = entry.level else { return nil }
        switch setting {
        case .brightness: return entry.on ? level.brightness : 0
        case .warmth: return level.warmth
        case .color: return level.hue.map { $0 / 360 }
        }
    }

    /// Whether this is what the bulb is showing: white and color take turns.
    private var active: Bool {
        guard entry.on else { return setting == .brightness }
        switch setting {
        case .brightness: return true
        case .warmth: return entry.level?.mode != "color"
        case .color: return entry.level?.mode == "color"
        }
    }

    private var groove: LinearGradient {
        let colors: [Color] = switch setting {
        case .brightness: [Color(white: 0.25), Color(red: 1, green: 0.93, blue: 0.75)]
        case .warmth: [Color(red: 0.82, green: 0.9, blue: 1), .white, Color(red: 1, green: 0.72, blue: 0.38)]
        case .color: stride(from: 0.0, through: 1.0, by: 1.0 / 6).map { Color(hue: $0, saturation: 0.85, brightness: 1) }
        }
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    private var caption: String {
        switch setting {
        case .brightness: "BRIGHTNESS"
        case .warmth: "COOL · WARM"
        case .color: "COLOR"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3 * k) {
            Text(caption)
                .font(.system(size: 7 * k, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color.black.opacity(0.38))
            GeometryReader { proxy in
                let width = proxy.size.width, height = proxy.size.height
                let spots = max(5, min(12, Int(width / (26 * k))))
                let cap = CGSize(width: 12 * k, height: min(height, 24 * k))
                let track = cap.height * 0.42
                let fraction = value ?? 0
                ZStack(alignment: .leading) {
                    // The slot cut in the plate, with the colors showing through.
                    Capsule()
                        .fill(groove)
                        .opacity(active ? 1 : 0.45)
                        .frame(height: track)
                        .overlay(Capsule().stroke(Color.black.opacity(0.35), lineWidth: 0.8))
                        .overlay(
                            Capsule().stroke(Color.black.opacity(0.25), lineWidth: 2)
                                .blur(radius: 1.2).offset(y: 0.8).clipShape(Capsule())
                        )
                        .frame(maxHeight: .infinity)
                    // The fader cap.
                    FaderCap(size: cap, k: k)
                        .offset(x: (width - cap.width) * fraction)
                        .opacity(active ? 1 : 0.7)
                        .animation(.spring(duration: 0.35, bounce: 0.2), value: fraction)
                    if let id = entry.switchID {
                        HStack(spacing: 0) {
                            ForEach(0..<spots, id: \.self) { spot in
                                Button(intent: LightAdjustIntent(switchID: id, setting: setting,
                                                                 value: Self.value(spot: spot, of: spots, setting: setting))) {
                                    Color.white.opacity(0.001)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    /// The value a tap spot sets: the ends of the fader are the ends of the range, except
    /// brightness, which keeps a glimmer rather than going dark (the rocker does that).
    static func value(spot: Int, of spots: Int, setting: LightSetting) -> Double {
        let t = Double(spot) / Double(max(1, spots - 1))
        switch setting {
        case .brightness: return 0.05 + 0.95 * t
        // The last color spot would be red again; stop short of it.
        case .color: return t * Double(spots - 1) / Double(spots)
        case .warmth: return t
        }
    }
}

/// A slider knob: a ridged plastic cap with a line across it.
private struct FaderCap: View {
    let size: CGSize
    let k: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 3 * k, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.8)], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 3 * k, style: .continuous).stroke(Color.black.opacity(0.25), lineWidth: 0.7))
            .overlay(Rectangle().fill(Color.black.opacity(0.45)).frame(width: 1.2 * k).padding(.vertical, 4 * k))
            .shadow(color: .black.opacity(0.3), radius: 1.5 * k, y: 1.2 * k)
            .frame(width: size.width, height: size.height)
    }
}

/// The on/off rocker in the dimmer's corner; flips the moment it's tapped.
struct RockerToggleStyle: ToggleStyle {
    let k: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Rocker(on: configuration.isOn, k: k)
                .animation(.spring(duration: 0.3, bounce: 0.3), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .medium), trigger: configuration.isOn)
    }

    struct Rocker: View {
        let on: Bool
        let k: CGFloat

        var body: some View {
            let size = CGSize(width: 44 * k, height: 24 * k)
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule()
                    .fill(on ? Color(red: 1, green: 0.84, blue: 0.45) : Color(white: 0.55))
                    .overlay(Capsule().stroke(Color.black.opacity(0.3), lineWidth: 0.8))
                    .overlay(
                        Capsule().stroke(Color.black.opacity(0.3), lineWidth: 2)
                            .blur(radius: 1.5).offset(y: 1).clipShape(Capsule())
                    )
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.99), Color(white: 0.82)], startPoint: .top, endPoint: .bottom))
                    .overlay(
                        Image(systemName: "power")
                            .font(.system(size: 9 * k, weight: .bold))
                            .foregroundStyle(on ? Color.orange : Color.gray)
                    )
                    .shadow(color: .black.opacity(0.3), radius: 1.5 * k, y: 1 * k)
                    .padding(2.5 * k)
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
        }
    }
}
