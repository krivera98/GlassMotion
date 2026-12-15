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

/// What a dimmable bulb is set to, and what it can do, as Home Assistant reports it.
struct LightLevel: Codable, Equatable {
    /// 0...1; kept from when it was last on (Home Assistant forgets it while off).
    var brightness: Double?
    var kelvin: Double?
    var minKelvin: Double = 2000
    var maxKelvin: Double = 6500
    /// 0...360 and 0...100.
    var hue: Double?
    var saturation: Double?
    /// "white" or "color": which of the two the bulb is showing.
    var mode: String?
    var dims = true
    var warms = false
    var colors = false

    /// 0 at the cool end, 1 at the warm end.
    var warmth: Double? {
        guard let kelvin, maxKelvin > minKelvin else { return nil }
        return min(1, max(0, (maxKelvin - kelvin) / (maxKelvin - minKelvin)))
    }

    func kelvin(forWarmth warmth: Double) -> Double {
        (maxKelvin - warmth * (maxKelvin - minKelvin)).rounded()
    }

    /// Keeps what an off bulb doesn't report.
    func merged(into old: LightLevel?) -> LightLevel {
        var level = self
        level.brightness = brightness ?? old?.brightness
        level.kelvin = kelvin ?? old?.kelvin
        level.hue = hue ?? old?.hue
        level.saturation = saturation ?? old?.saturation
        level.mode = mode ?? old?.mode
        return level
    }
}

/// The three sliders.
enum LightSetting: String, Codable, CaseIterable {
    case brightness, warmth, color

    var title: String {
        switch self {
        case .brightness: "Brightness"
        case .warmth: "White"
        case .color: "Color"
        }
    }
}

/// Where the bulbs are run from.
enum LightHub: String, Codable, CaseIterable, Identifiable {
    /// Your own Home Assistant server: bulbs flashed with OpenBeken or Tasmota, or anything
    /// else it controls. No cloud.
    case homeAssistant
    /// Tuya's cloud, for bulbs still on their factory software (Merkury, Geeni, Smart Life).
    case tuya

    var id: String { rawValue }
    var title: String { self == .homeAssistant ? "Home Assistant" : "Tuya Cloud" }
}

struct LightPanel: Codable {
    /// Optional so panels saved before Home Assistant was offered still load (as Tuya).
    var hub: LightHub?
    /// Home Assistant's address, e.g. http://192.168.1.20:8123.
    var homeAssistantURL: String?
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
    /// What went wrong the last time a switch or slider was used on the widget: the widget
    /// shows this one, not errors from its own background refreshes.
    var tapError: String?
    /// Brightness, white and color of each dimmable bulb.
    var levels: [String: LightLevel]? = [:]
    /// When the bulbs were last asked, so several widgets reloading together ask once.
    var refreshed: Date?

    var activeHub: LightHub { hub ?? .tuya }

    var isConnected: Bool {
        switch activeHub {
        case .tuya: !accessID.isEmpty && SharedSecrets.get(LightStore.secretKey) != nil
        case .homeAssistant: !(homeAssistantURL ?? "").isEmpty && SharedSecrets.get(LightStore.homeAssistantKey) != nil
        }
    }

    /// The client for the hub in use.
    func client() throws -> any LightHubClient {
        switch activeHub {
        case .tuya: try TuyaClient(panel: self)
        case .homeAssistant: try HomeAssistantClient(panel: self)
        }
    }

    func device(_ id: String?) -> LightDevice? { devices.first { $0.id == id } }
}

enum LightStore {
    static let secretKey = "tuya.secret"
    static let homeAssistantKey = "homeassistant.token"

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
        if reload { WidgetCenter.shared.reloadAllTimelines() }
    }

    static var secretsFolder: URL { folder }

    /// Fetches every bulb's on/off and keeps it. Returns the panel with what was learned.
    @discardableResult
    static func refreshStates(maxAge: TimeInterval = 0) async -> LightPanel {
        var panel = load()
        guard panel.isConnected else { return panel }
        if let last = panel.refreshed, Date.now.timeIntervalSince(last) < maxAge { return panel }
        let ids = Array(Set(panel.switches.compactMap(\.deviceID)))
        guard !ids.isEmpty else { return panel }
        do {
            let client = try panel.client()
            var levels: [String: LightLevel] = [:]
            let states = try await client.states(of: ids, codes: &panel.codes, levels: &levels)
            for (id, on) in states {
                let recent = panel.toggled?[id].map { Date.now.timeIntervalSince($0) < 20 } ?? false
                if !recent { panel.states[id] = on }
            }
            for (id, level) in levels {
                let recent = panel.toggled?[id].map { Date.now.timeIntervalSince($0) < 20 } ?? false
                if !recent { panel.levels = (panel.levels ?? [:]).merging([id: level.merged(into: panel.levels?[id])]) { _, new in new } }
            }
            panel.lastError = nil
            panel.tapError = nil
        } catch {
            panel.lastError = error.localizedDescription
        }
        panel.refreshed = .now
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
        var failure: String?
        do {
            try await panel.client().set(device, code: panel.codes[device], on: on)
        } catch {
            failure = error.localizedDescription
        }
        saveOutcome(failure, reload: false)
        if failure == nil { companionNotices(on: on, label: item.label) }
    }

    /// Sets a bulb's brightness, white or color, `value` going 0...1 along the slider.
    /// The bulb comes on if it was off.
    static func adjust(_ switchID: UUID, _ setting: LightSetting, to value: Double) async {
        var panel = load()
        guard let item = panel.switches.first(where: { $0.id == switchID }), let device = item.deviceID else { return }
        let value = min(1, max(0, value))
        var level = panel.levels?[device] ?? LightLevel()
        switch setting {
        case .brightness: level.brightness = value
        case .warmth: level.kelvin = level.kelvin(forWarmth: value); level.mode = "white"
        case .color: level.hue = value * 360; level.saturation = 100; level.mode = "color"
        }
        panel.levels = (panel.levels ?? [:]).merging([device: level]) { _, new in new }
        panel.states[device] = true
        panel.toggled = (panel.toggled ?? [:]).merging([device: .now]) { _, new in new }
        save(panel, reload: false)
        var failure: String?
        do {
            try await panel.client().adjust(device, setting, to: value, level: level)
        } catch {
            failure = error.localizedDescription
        }
        saveOutcome(failure, reload: true)
    }

    /// The companion reacts to the lights going on or off.
    private static func companionNotices(on: Bool, label: String) {
        let hour = Calendar.current.component(.hour, from: .now)
        CompanionStore.update { state in
            guard state.activeReaction(at: .now) == nil else { return }
            if on {
                state.reaction = .happy
                state.reactionText = ["Ooh, light!", "That's better!", "Let there be light ✿"].randomElement()
            } else if hour >= 21 || hour < 5 {
                state.reaction = .lazy
                state.reactionText = "Lights out… bedtime?"
            } else {
                state.reaction = .angry
                state.reactionText = "Hey! Who turned off the lights?"
            }
            state.reactionUntil = Date().addingTimeInterval(CompanionStore.reactionLength)
        }
    }

    /// Keeps the state set before asking the bulb, whatever happened, and saves the error.
    /// When the error comes or goes the widget is redrawn, so it says what went wrong.
    private static func saveOutcome(_ failure: String?, reload: Bool) {
        var latest = load()
        let changed = latest.tapError != failure
        latest.lastError = failure
        latest.tapError = failure
        save(latest, reload: reload || changed)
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

/// What the switches need from a hub.
protocol LightHubClient {
    /// Every light and switch the hub has.
    func devices() async throws -> [LightDevice]
    /// On or off for each device; `codes` keeps whatever the hub needs to switch it.
    /// `levels` gets the brightness and colors of bulbs that have them.
    func states(of ids: [String], codes: inout [String: String], levels: inout [String: LightLevel]) async throws -> [String: Bool]
    func set(_ id: String, code: String?, on: Bool) async throws
    func adjust(_ id: String, _ setting: LightSetting, to value: Double, level: LightLevel) async throws
}

extension LightHubClient {
    func adjust(_ id: String, _ setting: LightSetting, to value: Double, level: LightLevel) async throws {
        throw HomeAssistantClient.Failure(message: "Brightness and color work with Home Assistant.")
    }
}

extension TuyaClient: LightHubClient {
    func states(of ids: [String], codes: inout [String: String], levels: inout [String: LightLevel]) async throws -> [String: Bool] {
        var out: [String: Bool] = [:]
        for (id, values) in try await status(of: ids) {
            if let code = Self.switchCode(in: values) {
                codes[id] = code
                if let on = values[code] as? Bool { out[id] = on }
            }
        }
        return out
    }

    func set(_ id: String, code: String?, on: Bool) async throws {
        try await set(id, code: code ?? "switch_led", on: on)
    }
}

/// Home Assistant's REST API, with a long-lived access token (Profile › Security in Home
/// Assistant). Device ids are entity ids, like light.bedroom.
struct HomeAssistantClient: LightHubClient {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    let base: URL
    let token: String

    init(panel: LightPanel) throws {
        guard let token = SharedSecrets.get(LightStore.homeAssistantKey) else {
            throw Failure(message: "Not connected to Home Assistant yet.")
        }
        try self.init(address: panel.homeAssistantURL ?? "", token: token)
    }

    init(address: String, token: String) throws {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let typedScheme = text.contains("://")
        if !typedScheme { text = "http://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard var parts = URLComponents(string: text), parts.host?.isEmpty == false else {
            throw Failure(message: "That Home Assistant address doesn't look right.")
        }
        // A bare address like 192.168.1.20 means Home Assistant's own port, not the web's 80.
        // An address typed with http:// or https:// is taken as it is (a proxy, Nabu Casa).
        if !typedScheme, parts.port == nil { parts.port = 8123 }
        guard let url = parts.url else {
            throw Failure(message: "That Home Assistant address doesn't look right.")
        }
        base = url
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Domains whose entities can be switched on and off.
    static let switchable: Set<String> = ["light", "switch", "fan", "input_boolean"]

    private func send(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> Any {
        var request = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: 10)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw Failure(message: "Couldn't reach Home Assistant at \(base.absoluteString). Away from home, it needs Tailscale (or your own remote access) turned on.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw Failure(message: "Home Assistant didn't accept the token.") }
        guard (200..<300).contains(status) else { throw Failure(message: "Home Assistant said \(status).") }
        return data.isEmpty ? [:] : try JSONSerialization.jsonObject(with: data)
    }

    func devices() async throws -> [LightDevice] {
        let list = try await send("GET", "api/states") as? [[String: Any]] ?? []
        return list.compactMap { entity -> LightDevice? in
            guard let id = entity["entity_id"] as? String,
                  let domain = id.split(separator: ".").first.map(String.init),
                  Self.switchable.contains(domain) else { return nil }
            let attributes = entity["attributes"] as? [String: Any] ?? [:]
            let name = attributes["friendly_name"] as? String ?? id
            let state = entity["state"] as? String ?? ""
            return LightDevice(id: id, name: name, category: domain, online: state != "unavailable")
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func states(of ids: [String], codes: inout [String: String], levels: inout [String: LightLevel]) async throws -> [String: Bool] {
        let wanted = Set(ids)
        let list = try await send("GET", "api/states") as? [[String: Any]] ?? []
        var out: [String: Bool] = [:]
        for entity in list {
            guard let id = entity["entity_id"] as? String, wanted.contains(id),
                  let state = entity["state"] as? String else { continue }
            if state == "on" || state == "off" { out[id] = state == "on" }
            if id.hasPrefix("light."), let attributes = entity["attributes"] as? [String: Any] {
                levels[id] = Self.level(attributes)
            }
        }
        return out
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    /// A light's attributes: brightness 0...255, color_temp_kelvin, hs_color, and the color
    /// modes it supports (onoff, brightness, color_temp, hs, rgb, rgbw, rgbww, xy, white).
    static func level(_ attributes: [String: Any]) -> LightLevel {
        var level = LightLevel()
        let modes = Set(attributes["supported_color_modes"] as? [String] ?? [])
        level.dims = !modes.isSubset(of: ["onoff"])
        level.warms = modes.contains("color_temp")
        level.colors = !modes.isDisjoint(with: ["hs", "rgb", "rgbw", "rgbww", "xy"])
        level.brightness = number(attributes["brightness"]).map { $0 / 255 }
        level.kelvin = number(attributes["color_temp_kelvin"])
        if let low = number(attributes["min_color_temp_kelvin"]), let high = number(attributes["max_color_temp_kelvin"]), high > low {
            level.minKelvin = low
            level.maxKelvin = high
        }
        if let hs = attributes["hs_color"] as? [Any], hs.count == 2 {
            level.hue = number(hs[0])
            level.saturation = number(hs[1])
        }
        if let mode = attributes["color_mode"] as? String {
            level.mode = mode == "color_temp" || mode == "white" ? "white"
                : ["hs", "rgb", "rgbw", "rgbww", "xy"].contains(mode) ? "color" : nil
        }
        return level
    }

    func adjust(_ id: String, _ setting: LightSetting, to value: Double, level: LightLevel) async throws {
        guard id.hasPrefix("light.") else {
            throw Failure(message: "Only lights can be dimmed; this one is a \(id.split(separator: ".").first ?? "switch").")
        }
        var body: [String: Any] = ["entity_id": id]
        switch setting {
        case .brightness: body["brightness_pct"] = max(1, Int((value * 100).rounded()))
        case .warmth: body["color_temp_kelvin"] = Int(level.kelvin(forWarmth: value))
        case .color: body["hs_color"] = [(value * 360).rounded(), 100]
        }
        _ = try await send("POST", "api/services/light/turn_on", body: body)
    }

    func set(_ id: String, code: String?, on: Bool) async throws {
        let domain = id.split(separator: ".").first.map(String.init) ?? "homeassistant"
        _ = try await send("POST", "api/services/\(domain)/\(on ? "turn_on" : "turn_off")", body: ["entity_id": id])
    }
}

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
/// LiveActivityIntent: from the widget, iOS runs this in the app's own process (started in
/// the background), which may use the home network. The widget's process can't reach a
/// server on the home network, so the switch did nothing there.
struct LightToggleIntent: SetValueIntent, LiveActivityIntent {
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

/// A tap along one of the dimmer widget's sliders. Runs in the app, like the switch.
struct LightAdjustIntent: AppIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Set Light Level"
    static let isDiscoverable = false

    @Parameter(title: "Switch") var switchID: String
    @Parameter(title: "Setting") var setting: String
    @Parameter(title: "Value") var value: Double

    init() {}

    init(switchID: UUID, setting: LightSetting, value: Double) {
        self.switchID = switchID.uuidString
        self.setting = setting.rawValue
        self.value = value
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: switchID), let setting = LightSetting(rawValue: setting) {
            await LightStore.adjust(id, setting, to: value)
        }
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
