import AppIntents
import CryptoKit
import Foundation
import Security
import SwiftUI
import WidgetKit

// MARK: - Settings

/// Tuya's data centres. Merkury (Mercury) bulbs, set up in the Geeni or Smart Life app, are
/// Tuya devices; the region is the one the Tuya cloud project was made in.
enum TuyaRegion: String, Codable, CaseIterable, Identifiable {
    case us, usEast, eu, euWest, china, india

    var id: String { rawValue }

    var title: String {
        switch self {
        case .us: "Western America"
        case .usEast: "Eastern America"
        case .eu: "Central Europe"
        case .euWest: "Western Europe"
        case .china: "China"
        case .india: "India"
        }
    }

    var host: String {
        switch self {
        case .us: "openapi.tuyaus.com"
        case .usEast: "openapi-ueaz.tuyaus.com"
        case .eu: "openapi.tuyaeu.com"
        case .euWest: "openapi-weaz.tuyaeu.com"
        case .china: "openapi.tuyacn.com"
        case .india: "openapi.tuyain.com"
        }
    }
}

/// A bulb (or plug) found in the Tuya account.
struct LightDevice: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var category: String
    var online: Bool
}

/// One switch on the panel: which bulb it works and what's written on its label.
struct LightSwitch: Codable, Identifiable, Equatable {
    var id = UUID()
    var deviceID: String?
    var label = ""
}

struct LightPanel: Codable {
    var accessID = ""
    var region: TuyaRegion = .us
    var switches: [LightSwitch] = []
    /// Every bulb in the account, as last fetched.
    var devices: [LightDevice] = []
    /// Last known on/off for each bulb.
    var states: [String: Bool] = [:]
    /// The code that switches each bulb (switch_led for bulbs, switch_1 for plugs…).
    var codes: [String: String] = [:]
    /// When each bulb was last switched from here: the cloud can take a few seconds to
    /// report the new state, so a refresh just after leaves it alone.
    var toggled: [String: Date]? = [:]
    var lastError: String?

    var isConnected: Bool { !accessID.isEmpty && SharedSecrets.get(LightStore.secretKey) != nil }

    func device(_ id: String?) -> LightDevice? { devices.first { $0.id == id } }
}

enum LightStore {
    static let secretKey = "tuya.secret"

    private static var folder: URL {
        let base = MediaStore.groupContainerURL
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Lights", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func load() -> LightPanel {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("panel.json")),
              let panel = try? JSONDecoder().decode(LightPanel.self, from: data) else { return LightPanel() }
        return panel
    }

    static func save(_ panel: LightPanel, reload: Bool = true) {
        guard let data = try? JSONEncoder().encode(panel) else { return }
        try? data.write(to: folder.appendingPathComponent("panel.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        if reload { WidgetCenter.shared.reloadTimelines(ofKind: "GlassMotionWidget") }
    }

    static var secretsFolder: URL { folder }

    /// Fetches every bulb's on/off and keeps it. Returns the panel with what was learned.
    @discardableResult
    static func refreshStates() async -> LightPanel {
        var panel = load()
        guard panel.isConnected else { return panel }
        let ids = Array(Set(panel.switches.compactMap(\.deviceID)))
        guard !ids.isEmpty else { return panel }
        do {
            let client = try TuyaClient(panel: panel)
            let status = try await client.status(of: ids)
            for (id, values) in status {
                if let code = TuyaClient.switchCode(in: values) {
                    panel.codes[id] = code
                    let recent = panel.toggled?[id].map { Date.now.timeIntervalSince($0) < 20 } ?? false
                    if let on = values[code] as? Bool, !recent { panel.states[id] = on }
                }
            }
            panel.lastError = nil
        } catch {
            panel.lastError = error.localizedDescription
        }
        save(panel, reload: false)
        return panel
    }

    /// Flips a switch's bulb. The new state is kept even if the bulb doesn't answer, so the
    /// lever moves at once; the next refresh puts it right.
    static func toggle(_ switchID: UUID) async {
        let panel = load()
        guard let item = panel.switches.first(where: { $0.id == switchID }), let device = item.deviceID else { return }
        await set(switchID, on: !(panel.states[device] ?? false))
    }

    /// Turns a switch's bulb on or off.
    static func set(_ switchID: UUID, on: Bool) async {
        var panel = load()
        guard let item = panel.switches.first(where: { $0.id == switchID }), let device = item.deviceID else { return }
        panel.states[device] = on
        panel.toggled = (panel.toggled ?? [:]).merging([device: .now]) { _, new in new }
        save(panel, reload: false)
        do {
            let client = try TuyaClient(panel: panel)
            try await client.set(device, code: panel.codes[device] ?? "switch_led", on: on)
            panel.lastError = nil
        } catch {
            panel.lastError = error.localizedDescription
        }
        // Keep the state set above, whatever happened, but save the error.
        var latest = load()
        latest.lastError = panel.lastError
        save(latest, reload: false)
    }
}

// MARK: - Secrets shared with the widget

/// The Tuya access secret, kept in the Keychain under the App Group so the widget can sign
/// its requests too. If the signing profile doesn't allow that, it falls back to a
/// protected file in the App Group.
enum SharedSecrets {
    private static let service = "GlassMotion.shared"

    private static func query(_ key: String) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: key]
        if let group = AppGroup.identifier { query[kSecAttrAccessGroup as String] = group }
        return query
    }

    private static func fileURL(_ key: String) -> URL {
        LightStore.secretsFolder.appendingPathComponent(".\(key)")
    }

    static func set(_ value: String?, for key: String) {
        SecItemDelete(query(key) as CFDictionary)
        try? FileManager.default.removeItem(at: fileURL(key))
        guard let value, !value.isEmpty else { return }
        var item = query(key)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(item as CFDictionary, nil) != errSecSuccess {
            try? Data(value.utf8).write(to: fileURL(key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    static func get(_ key: String) -> String? {
        var item = query(key)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        if SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data {
            return String(data: data, encoding: .utf8)
        }
        return (try? Data(contentsOf: fileURL(key))).flatMap { String(data: $0, encoding: .utf8) }
    }
}

// MARK: - Tuya cloud

/// Tuya's cloud API (developer.tuya.com), with the person's own cloud project: requests are
/// signed with HMAC-SHA256 of the client id, token, time and request.
struct TuyaClient {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    let clientID: String
    let secret: String
    let host: String

    init(panel: LightPanel) throws {
        guard !panel.accessID.isEmpty, let secret = SharedSecrets.get(LightStore.secretKey) else {
            throw Failure(message: "Not connected to Tuya yet.")
        }
        clientID = panel.accessID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        host = panel.region.host
    }

    init(accessID: String, secret: String, region: TuyaRegion) {
        clientID = accessID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        host = region.host
    }

    /// Codes that switch a light or plug on and off, most likely first.
    static func switchCode(in values: [String: Any]) -> String? {
        ["switch_led", "switch_1", "switch", "led_switch"].first { values[$0] is Bool }
    }

    // MARK: Token

    private static var cachedToken: (client: String, token: String, expires: Date)?

    private func token() async throws -> String {
        if let cached = Self.cachedToken, cached.client == clientID, cached.expires > .now.addingTimeInterval(60) {
            return cached.token
        }
        // The widget runs in a separate process: keep the token in the App Group too.
        let tokenFile = LightStore.secretsFolder.appendingPathComponent(".token")
        if let data = try? Data(contentsOf: tokenFile),
           let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           saved["client"] as? String == clientID, let token = saved["token"] as? String,
           let expires = saved["expires"] as? Double, expires > Date.now.timeIntervalSince1970 + 60 {
            Self.cachedToken = (clientID, token, Date(timeIntervalSince1970: expires))
            return token
        }
        let result = try await send("GET", "/v1.0/token?grant_type=1", token: nil)
        guard let dict = result as? [String: Any], let token = dict["access_token"] as? String else {
            throw Failure(message: "Tuya didn't send a token.")
        }
        let seconds = (dict["expire_time"] as? Double) ?? 3600
        let expires = Date.now.addingTimeInterval(seconds)
        Self.cachedToken = (clientID, token, expires)
        let saved: [String: Any] = ["client": clientID, "token": token, "expires": expires.timeIntervalSince1970]
        if let data = try? JSONSerialization.data(withJSONObject: saved) {
            try? data.write(to: tokenFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        return token
    }

    private func call(_ method: String, _ pathAndQuery: String, body: [String: Any]? = nil) async throws -> Any {
        do {
            return try await send(method, pathAndQuery, token: try await token(), body: body)
        } catch let failure as Failure where failure.message.contains("token") {
            // Expired or replaced: get a new one and try once more.
            Self.cachedToken = nil
            try? FileManager.default.removeItem(at: LightStore.secretsFolder.appendingPathComponent(".token"))
            return try await send(method, pathAndQuery, token: try await token(), body: body)
        }
    }

    private func send(_ method: String, _ pathAndQuery: String, token: String?, body: [String: Any]? = nil) async throws -> Any {
        guard let url = URL(string: "https://\(host)\(pathAndQuery)") else { throw Failure(message: "Bad address.") }
        let bodyData = try body.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data()
        let time = String(Int64(Date.now.timeIntervalSince1970 * 1000))
        let contentHash = SHA256.hash(data: bodyData).map { String(format: "%02x", $0) }.joined()
        let stringToSign = "\(method)\n\(contentHash)\n\n\(pathAndQuery)"
        let message = clientID + (token ?? "") + time + stringToSign
        let key = SymmetricKey(data: Data(secret.utf8))
        let sign = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)
            .map { String(format: "%02X", $0) }.joined()

        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = method
        request.setValue(clientID, forHTTPHeaderField: "client_id")
        request.setValue(sign, forHTTPHeaderField: "sign")
        request.setValue(time, forHTTPHeaderField: "t")
        request.setValue("HMAC-SHA256", forHTTPHeaderField: "sign_method")
        if let token { request.setValue(token, forHTTPHeaderField: "access_token") }
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = bodyData
        }
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(message: "Tuya sent something unexpected.")
        }
        guard json["success"] as? Bool == true else {
            let code = json["code"].map { "\($0)" } ?? "?"
            throw Failure(message: "Tuya said: \(json["msg"] as? String ?? "error") (\(code))")
        }
        return json["result"] ?? [:]
    }

    // MARK: Calls

    /// Every device in the app accounts linked to the cloud project.
    func devices() async throws -> [LightDevice] {
        var found: [LightDevice] = []
        var lastRow = ""
        do {
            for _ in 0..<10 {
                let query = lastRow.isEmpty ? "size=100" : "last_row_key=\(lastRow)&size=100"
                let result = try await call("GET", "/v1.0/iot-01/associated-users/devices?\(query)")
                guard let dict = result as? [String: Any] else { break }
                let list = dict["devices"] as? [[String: Any]] ?? []
                found += list.compactMap(Self.device)
                guard dict["has_more"] as? Bool == true, let next = dict["last_row_key"] as? String, !next.isEmpty else { break }
                lastRow = next
            }
        } catch {
            // Newer projects list devices here instead.
            let result = try await call("GET", "/v2.0/cloud/thing/device?page_size=20")
            found = (result as? [[String: Any]] ?? []).compactMap(Self.device)
        }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func device(_ dict: [String: Any]) -> LightDevice? {
        guard let id = dict["id"] as? String else { return nil }
        let name = (dict["customName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? dict["name"] as? String ?? id
        let online = (dict["online"] as? Bool) ?? (dict["isOnline"] as? Bool) ?? true
        return LightDevice(id: id, name: name, category: dict["category"] as? String ?? "", online: online)
    }

    /// Each device's data points, by code.
    func status(of ids: [String]) async throws -> [String: [String: Any]] {
        guard !ids.isEmpty else { return [:] }
        let result = try await call("GET", "/v1.0/iot-03/devices/status?device_ids=\(ids.joined(separator: ","))")
        var out: [String: [String: Any]] = [:]
        for entry in result as? [[String: Any]] ?? [] {
            guard let id = entry["id"] as? String else { continue }
            var values: [String: Any] = [:]
            for point in entry["status"] as? [[String: Any]] ?? [] {
                if let code = point["code"] as? String { values[code] = point["value"] }
            }
            out[id] = values
        }
        return out
    }

    func set(_ id: String, code: String, on: Bool) async throws {
        _ = try await call("POST", "/v1.0/iot-03/devices/\(id)/commands",
                           body: ["commands": [["code": code, "value": on]]])
    }
}

// MARK: - Tapping a switch

/// Sets a switch from the widget. A toggle's intent: the widget moves the lever as soon as
/// it's tapped, then this runs.
struct LightToggleIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Flip Light Switch"
    static let isDiscoverable = false

    @Parameter(title: "Switch") var switchID: String
    @Parameter(title: "On") var value: Bool

    init() {}

    init(switchID: UUID) {
        self.switchID = switchID.uuidString
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: switchID) { await LightStore.set(id, on: value) }
        return .result()
    }
}

// MARK: - Drawing the panel

/// The panel is the whole widget: one plate per size, rendered at the size's usual points,
/// with the switches in a grid.
struct LightPanelLayout {
    /// The lever sprites are 44 x 84 points, the pivot in the middle.
    static let leverSize = CGSize(width: 44, height: 84)

    let shape: BoardShape
    let size: CGSize
    /// The plate as rendered, in points.
    let design: CGSize
    let columns: Int
    let rows: Int

    init(size: CGSize) {
        shape = .matching(size)
        self.size = size
        switch shape {
        case .small: (design, columns, rows) = (CGSize(width: 170, height: 170), 1, 1)
        case .medium: (design, columns, rows) = (CGSize(width: 364, height: 170), 3, 1)
        case .large: (design, columns, rows) = (CGSize(width: 364, height: 382), 3, 2)
        case .tall: (design, columns, rows) = (CGSize(width: 364, height: 594), 3, 3)
        case .wide: (design, columns, rows) = (CGSize(width: 715, height: 330), 3, 2)
        }
    }

    var count: Int { columns * rows }
    var imageName: String { "lights-\(shape.rawValue)-none" }
    private var sx: CGFloat { size.width / design.width }
    private var sy: CGFloat { size.height / design.height }
    /// Points in the widget per point of the render, for things that keep their shape.
    var scale: CGFloat { min(sx, sy) }

    /// Where switch `index`'s lever pivots, in widget points (matches job_panels.py).
    func pivot(_ index: Int) -> CGPoint {
        let spacing = min(design.width / CGFloat(columns), 104)
        let row = index / columns, column = index % columns
        let x = design.width / 2 + (CGFloat(column) - CGFloat(columns - 1) / 2) * spacing
        let y = design.height * (CGFloat(row) + 0.5) / CGFloat(rows) - 8
        return CGPoint(x: x * sx, y: y * sy)
    }

    /// The tap area round a switch.
    func target(_ index: Int) -> CGRect {
        let p = pivot(index)
        let w = min(design.width / CGFloat(columns), 104) * sx, h = 108 * scale
        return CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h)
    }

    func label(_ index: Int) -> CGPoint {
        let p = pivot(index)
        return CGPoint(x: p.x, y: p.y + 54 * scale)
    }

    var leverFrame: CGSize {
        CGSize(width: Self.leverSize.width * scale, height: Self.leverSize.height * scale)
    }
}

/// The color of the plate, for the widget's background.
let lightPlateColor = Color(red: 0.92, green: 0.915, blue: 0.895)

/// The plate and the handwritten tape labels; with `levers`, the levers too (the widget
/// draws its own levers, so they can move).
struct LightPanelView: View {
    let size: CGSize
    /// For each switch: its label and whether it's on.
    let switches: [(label: String, on: Bool)]
    var tint: Color?
    var hand: NoteHand = .marker
    var rendering: WidgetAccentedRenderingMode = .fullColor
    var levers = true

    var body: some View {
        let layout = LightPanelLayout(size: size)
        ZStack(alignment: .topLeading) {
            RenderedLayer(name: layout.imageName, size: size, rendering: rendering)
                .colorMultiply(tint ?? .white)
            ForEach(0..<layout.count, id: \.self) { index in
                let item = index < switches.count ? switches[index] : (label: "", on: false)
                if levers {
                    LeverImage(on: item.on, layout: layout, tint: tint, rendering: rendering)
                        .position(layout.pivot(index))
                }
                if !item.label.isEmpty {
                    label(item.label, at: layout.label(index), scale: layout.scale, index: index)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// A strip of masking tape under the switch, written on in pen.
    private func label(_ text: String, at point: CGPoint, scale k: CGFloat, index: Int) -> some View {
        let tape = CGSize(width: 62 * k, height: 18 * k)
        let tilt = [-2.5, 1.8, -1.2, 2.6, -2.0, 1.1, -2.8, 2.2, -0.8][index % 9]
        return ZStack {
            // The tape render has a little room round the tape for its shadow.
            RenderedLayer(name: index % 2 == 0 ? "tape-1" : "tape-2",
                          size: CGSize(width: tape.width * 1.15, height: tape.width * 1.15 * 128 / 340), rendering: rendering)
            Text(text)
                .font(hand.font(10 * k))
                .foregroundStyle(Color(red: 0.12, green: 0.12, blue: 0.2).opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .frame(width: tape.width * 0.9, height: tape.height)
        }
        .rotationEffect(.degrees(tilt))
        .position(point)
    }
}

/// One toggle lever, up or down, with its shadow.
struct LeverImage: View {
    let on: Bool
    let layout: LightPanelLayout
    var tint: Color?
    var rendering: WidgetAccentedRenderingMode = .fullColor

    var body: some View {
        RenderedLayer(name: on ? "lever-up" : "lever-down", size: layout.leverFrame, rendering: rendering)
            .colorMultiply(tint ?? .white)
    }
}

/// Flipping: the old lever folds into the slot as the new one swings out of it.
struct LeverFlip: ViewModifier {
    let folded: Bool
    func body(content: Content) -> some View {
        content
            .scaleEffect(x: 1, y: folded ? 0.08 : 1, anchor: .center)
            .opacity(folded ? 0.4 : 1)
    }
}

extension AnyTransition {
    static var leverFlip: AnyTransition {
        .modifier(active: LeverFlip(folded: true), identity: LeverFlip(folded: false))
    }
}

/// A lever the widget's Toggle draws: it flips the moment it's tapped.
struct LeverToggleStyle: ToggleStyle {
    let layout: LightPanelLayout
    let target: CGSize
    var tint: Color?
    var rendering: WidgetAccentedRenderingMode = .fullColor

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            ZStack {
                Color.white.opacity(0.001)
                if configuration.isOn {
                    LeverImage(on: true, layout: layout, tint: tint, rendering: rendering)
                        .transition(.leverFlip)
                } else {
                    LeverImage(on: false, layout: layout, tint: tint, rendering: rendering)
                        .transition(.leverFlip)
                }
            }
            .frame(width: target.width, height: target.height)
            .animation(.spring(duration: 0.3, bounce: 0.35), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .medium), trigger: configuration.isOn)
    }
}
