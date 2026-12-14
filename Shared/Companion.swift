import Foundation
import WidgetKit

// MARK: - Rooms

/// Each companion widget is a room. With two or more, the companion walks between them.
enum CompanionRoom: String, Codable, CaseIterable, Identifiable {
    case livingRoom, bedroom, kitchen, office, garden, hallway

    var id: String { rawValue }

    var title: String {
        switch self {
        case .livingRoom: "Living Room"
        case .bedroom: "Bedroom"
        case .kitchen: "Kitchen"
        case .office: "Office"
        case .garden: "Garden"
        case .hallway: "Hallway"
        }
    }

    /// "in the Kitchen", "in the Garden"
    var phrase: String { "in the \(title)" }
}

// MARK: - Animations

/// What the companion is doing. Each has its own animation: a placeholder drawn in code
/// until the real art is added as companion-<name>-<frame>.png (see docs/companion.md).
enum CompanionAnimation: String, Codable, CaseIterable {
    case idle, walk, sleep, wave, happy, eat, hungry, alert, rain, sun, cold, think

    /// Seconds for one loop of the animation.
    var period: Double {
        switch self {
        case .walk: 0.8
        case .happy, .alert: 1.0
        case .wave, .eat: 1.2
        case .cold: 0.6
        case .sleep: 3.0
        default: 2.4
        }
    }
}

// MARK: - State

/// Everything about the companion that lasts: its name, how it's feeling, and what was
/// last done with it. Kept in the App Group, shared by the app and every widget.
struct CompanionState: Codable, Equatable {
    var name = "Pip"
    var born = Date()
    var lastFed = Date()
    /// 0 (sad) to 1 (very happy), at `moodDate`; it drifts back toward 0.6 over hours.
    var mood = 0.7
    var moodDate = Date()
    /// A short reaction to a tap (happy, eat…) and when it ends.
    var reaction: CompanionAnimation?
    var reactionUntil: Date?
    var reactionText: String?
    /// Called to a room: it stays there until `visitUntil`.
    var visitRoom: CompanionRoom?
    var visitUntil: Date?
    /// Moves on to the next thing it has to say.
    var topicOffset = 0
    /// The rooms of the companion widgets on the Home Screen, as last seen.
    var rooms: [CompanionRoom] = []
    /// The wake helper on the home server, for Dayboard on the TV (optional).
    var dayboardURL: String?

    /// Hours since it last ate.
    func hunger(at date: Date) -> Double { date.timeIntervalSince(lastFed) / 3600 }

    func isHungry(at date: Date) -> Bool { hunger(at: date) >= 8 }

    func mood(at date: Date) -> Double {
        let hours = max(0, date.timeIntervalSince(moodDate) / 3600)
        // Halfway back to 0.6 every 6 hours, and a little lower while hungry.
        let settled = 0.6 + (mood - 0.6) * pow(0.5, hours / 6)
        return max(0, min(1, settled - (isHungry(at: date) ? 0.2 : 0)))
    }

    func activeReaction(at date: Date) -> CompanionAnimation? {
        guard let reaction, let until = reactionUntil, until > date else { return nil }
        return reaction
    }
}

enum CompanionStore {
    private static var url: URL {
        MediaStore.rootURL.deletingLastPathComponent().appendingPathComponent("companion.json")
    }

    static func load() -> CompanionState {
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(CompanionState.self, from: data) else { return CompanionState() }
        return state
    }

    static func save(_ state: CompanionState, reload: Bool = true) {
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: url, options: .atomic) }
        if reload { WidgetCenter.shared.reloadAllTimelines() }
    }

    static func update(reload: Bool = true, _ change: (inout CompanionState) -> Void) {
        var state = load()
        change(&state)
        save(state, reload: reload)
    }
}

// MARK: - Taps

enum CompanionAction: String {
    case pet, feed, next, call

    func perform(room: CompanionRoom?) {
        let now = Date()
        CompanionStore.update { state in
            switch self {
            case .pet:
                state.mood = min(1, state.mood(at: now) + 0.15)
                state.moodDate = now
                state.reaction = .happy
                state.reactionText = ["♥", "Hehe!", "That tickles!", "♥ ♥"].randomElement()
                state.reactionUntil = now.addingTimeInterval(45)
            case .feed:
                let wasHungry = state.isHungry(at: now)
                state.lastFed = now
                state.mood = min(1, state.mood(at: now) + (wasHungry ? 0.25 : 0.05))
                state.moodDate = now
                state.reaction = .eat
                state.reactionText = wasHungry ? "Yum, thank you!" : "Just a snack…"
                state.reactionUntil = now.addingTimeInterval(45)
            case .next:
                state.topicOffset += 1
            case .call:
                guard let room else { return }
                state.visitRoom = room
                state.visitUntil = now.addingTimeInterval(CompanionSchedule.visitLength)
                state.reaction = .wave
                state.reactionText = "You called?"
                state.reactionUntil = now.addingTimeInterval(45)
            }
        }
    }
}

// MARK: - Where it is

/// Where the companion is at any time, worked out the same way in every widget, so they
/// agree without talking to each other: time is cut into stays, and each stay is in a room
/// picked from the companion widgets on the Home Screen.
enum CompanionSchedule {
    /// How long it stays in a room.
    static let stay: TimeInterval = 30 * 60
    /// How long it stays when called.
    static let visitLength: TimeInterval = 30 * 60

    struct Stay: Equatable {
        var room: CompanionRoom
        var start: Date
        var end: Date
        /// Asleep for the night.
        var asleep: Bool
    }

    /// Night: 11 PM to 7 AM. It sleeps in the bedroom when there is one, otherwise where it is.
    static func isNight(_ date: Date) -> Bool {
        let hour = Calendar.current.component(.hour, from: date)
        return hour >= 23 || hour < 7
    }

    /// The stay at `date`.
    static func stay(at date: Date, rooms: [CompanionRoom], state: CompanionState) -> Stay {
        let rooms = Array(Set(rooms)).sorted { $0.rawValue < $1.rawValue }
        guard !rooms.isEmpty else {
            return Stay(room: .livingRoom, start: date, end: date.addingTimeInterval(stay), asleep: isNight(date))
        }
        if let room = state.visitRoom, let until = state.visitUntil, until > date, rooms.contains(room) {
            return Stay(room: room, start: date, end: until, asleep: false)
        }
        let slot = floor(date.timeIntervalSinceReferenceDate / stay)
        let start = Date(timeIntervalSinceReferenceDate: slot * stay)
        var end = start.addingTimeInterval(stay)
        // A visit ending partway through cuts the stay short, so the change happens then.
        if let until = state.visitUntil, until > date, until < end { end = until }
        if isNight(date) {
            let room = rooms.contains(.bedroom) ? .bedroom : room(for: Int(slot), in: rooms)
            return Stay(room: room, start: start, end: end, asleep: true)
        }
        return Stay(room: room(for: Int(slot), in: rooms), start: start, end: end, asleep: false)
    }

    /// The room for stay number `slot`: picked by a fixed shuffle, never the same room twice
    /// in a row when there are two or more.
    private static func room(for slot: Int, in rooms: [CompanionRoom]) -> CompanionRoom {
        guard rooms.count > 1 else { return rooms[0] }
        func pick(_ k: Int) -> Int { Int(mix(UInt64(bitPattern: Int64(k))) % UInt64(rooms.count)) }
        let previous = pick(slot - 1)
        var index = pick(slot)
        if index == previous { index = (index + 1) % rooms.count }
        return rooms[index]
    }

    private static func mix(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// The times in `from...to` at which the companion changes room or wakes or sleeps.
    static func changes(from: Date, to: Date, rooms: [CompanionRoom], state: CompanionState) -> [Date] {
        var dates: [Date] = []
        var t = from
        while t < to {
            let next = stay(at: t, rooms: rooms, state: state).end
            guard next > t else { break }
            if next < to { dates.append(next) }
            t = next
        }
        return dates
    }
}
