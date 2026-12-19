import Foundation

/// The companion's visits to Dayboard on the Roku TV (Mini-Projects, roku-alarm-clock).
///
/// The phone and the TV can't talk directly, so the Dayboard wake helper on the home server
/// is in between. Whenever a companion widget or the app refreshes:
/// 1. It asks the helper whether Dayboard is open on the TV (`GET /companion`). While it is,
///    the TV is one of the companion's rooms, so it wanders over now and then.
/// 2. It sends the helper the plan for the next three hours (`POST /companion`): for each
///    change, which room it's in, what it's doing (the animation's frames and their speed),
///    what it says, and the move in between. The helper hands the plan to the TV with
///    Dayboard's next sync, and the TV plays it: walking onto the Home page, standing on the
///    cards, saying things, walking off to the room it's going to.
///
/// Only the companion's own plan is sent (its name, rooms and what it says, which can
/// mention your next event or reminder), and only to your own server.
enum CompanionTV {
    /// The plan reaches this far ahead.
    static let span: TimeInterval = 3 * 3600

    /// The helper's address, from what was typed: "192.168.1.20", "192.168.1.20:8787" or a
    /// whole URL.
    static func helper(_ state: CompanionState) -> URL? {
        guard var text = state.dayboardURL?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard var parts = URLComponents(string: text), parts.host?.isEmpty == false else { return nil }
        if parts.port == nil { parts.port = 8787 }
        parts.path = ""
        return parts.url
    }

    /// Whether Dayboard is open on the TV, from the helper (nil when it can't be reached).
    static func dayboardOpen(_ state: CompanionState) async -> Bool? {
        guard let base = helper(state) else { return nil }
        var request = URLRequest(url: base.appendingPathComponent("companion"))
        request.timeoutInterval = 3
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let reply = try? JSONDecoder().decode(Status.self, from: data) else { return nil }
        return reply.tvOpen
    }

    private struct Status: Decodable { var tvOpen: Bool }

    /// Asks the helper, and keeps the answer. Returns the state as it is now.
    @discardableResult
    static func check() async -> CompanionState {
        var state = CompanionStore.load()
        guard helper(state) != nil, let open = await dayboardOpen(state) else { return state }
        let seen: Date? = open ? .now : nil
        if (seen == nil) != (state.tvSeen == nil) || open {
            state = CompanionStore.load()
            state.tvSeen = seen
            CompanionStore.save(state, reload: false)
        }
        return state
    }

    // MARK: The plan

    struct Plan: Codable {
        var name: String
        var sent: Int
        var segments: [Segment]
    }

    struct Segment: Codable {
        /// From (seconds since 1970).
        var at: Int
        var room: String
        /// "on the TV", "in the Kitchen"
        var phrase: String
        var asleep: Bool
        /// The animation's frames: companion-<art>-<frame>.png, each up for `ft` seconds.
        var art: String
        var frames: [Int]
        var ft: Double
        var text: String
        /// "in" walking in from the left, "out" walking off to the right, or "".
        var walk: String
        /// The move in between (standing up, sitting down…), as [art, frame] pairs, each up
        /// for CompanionTransition.frameTime.
        var lead: [[String]]
    }

    /// The plan for the next `span`.
    @MainActor
    static func plan(state: CompanionState, rooms: [CompanionRoom], agenda: CompanionAgenda.Snapshot,
                     weather: CompanionWeather.Report?, now: Date = .now) -> Plan {
        var segments: [Segment] = []
        var previous: (room: CompanionRoom, animation: CompanionAnimation)?
        for date in CompanionBrain.times(from: now, span: span, rooms: rooms, state: state, agenda: agenda).prefix(80) {
            let stay = CompanionSchedule.stay(at: date, rooms: rooms, state: state)
            let moment = CompanionBrain.moment(at: date, state: state, agenda: agenda, weather: weather, stay: stay)
            let names = CompanionFrames.names(moment.animation)
            var lead: [[String]] = []
            if let previous, previous.room == .tv, stay.room == .tv {
                lead = CompanionTransition.frames(from: previous.animation, to: moment.animation).compactMap(split)
            }
            var walk = ""
            if moment.animation == .walk {
                walk = date >= stay.start && date < stay.start.addingTimeInterval(CompanionBrain.walkIn) ? "in" : "out"
            }
            let parts = names.compactMap(split)
            segments.append(Segment(
                at: Int(date.timeIntervalSince1970), room: stay.room.rawValue, phrase: stay.room.phrase,
                asleep: stay.asleep, art: parts.first?[0] ?? moment.animation.art.name,
                frames: parts.compactMap { Int($0[1]) }, ft: moment.animation.frameTime,
                text: moment.text, walk: walk, lead: lead))
            previous = (stay.room, moment.animation)
        }
        return Plan(name: state.name, sent: Int(now.timeIntervalSince1970), segments: segments)
    }

    /// "companion-standup-3" -> ["standup", "3"]
    private static func split(_ name: String) -> [String]? {
        let parts = name.split(separator: "-")
        guard parts.count == 3, parts[0] == "companion" else { return nil }
        return [String(parts[1]), String(parts[2])]
    }

    /// Sends the plan to the helper (quietly does nothing when it can't be reached).
    static func send(state: CompanionState, rooms: [CompanionRoom], agenda: CompanionAgenda.Snapshot,
                     weather: CompanionWeather.Report?) async {
        guard let base = helper(state) else { return }
        let plan = await plan(state: state, rooms: rooms, agenda: agenda, weather: weather)
        guard let body = try? JSONEncoder().encode(plan) else { return }
        var request = URLRequest(url: base.appendingPathComponent("companion"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 4
        _ = try? await URLSession.shared.data(for: request)
    }
}
