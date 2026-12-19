import Foundation
import WidgetKit

// MARK: - Rooms

/// Each companion widget is a room. With two or more, the companion walks between them.
enum CompanionRoom: String, Codable, CaseIterable, Identifiable {
    case livingRoom, bedroom, kitchen, office, garden, hallway
    /// Dayboard on the Roku TV: a room only while it's open there (see CompanionTV).
    case tv

    var id: String { rawValue }

    var title: String {
        switch self {
        case .livingRoom: "Living Room"
        case .bedroom: "Bedroom"
        case .kitchen: "Kitchen"
        case .office: "Office"
        case .garden: "Garden"
        case .hallway: "Hallway"
        case .tv: "TV"
        }
    }

    /// "in the Kitchen", "in the Garden", "on the TV"
    var phrase: String { self == .tv ? "on the TV" : "in the \(title)" }
}

// MARK: - Animations

/// What the companion is doing. Each plays frames of the pixel art in Shared/Renders
/// (companion-<art>-<frame>.png, see docs/companion.md). The ones without their own art
/// yet borrow the closest one.
enum CompanionAnimation: String, Codable, CaseIterable {
    // With their own art.
    case idle, typing, sleep, snooze, storm, rain, cold, heat, hot, windy, sun, happy, bored, lazy,
         celebrate, coffee, pets, hungry, ignoring, angry, walk, stroll, music, lounge
    // Still borrowing art.
    case wave, eat, alert, think

    /// The art it plays, and which of its frames.
    var art: (name: String, frames: [Int]?) {
        switch self {
        case .sleep: ("snooze", [0, 1])          // just the Zz, until the alarm goes
        case .think: ("idle", nil)
        case .wave, .alert: ("happy", nil)
        case .eat: ("coffee", nil)
        case .lounge: ("pocket", [2, 3, 4, 5])   // the first two are it sitting up
        default: (rawValue, nil)
        }
    }

    /// Seconds each frame stays up.
    var frameTime: Double {
        switch self {
        case .sleep: 0.9
        case .typing: 0.16
        case .walk: 0.1
        case .stroll: 0.13
        case .pets, .angry: 0.25
        case .ignoring: 0.45
        case .music: 0.3
        case .bored, .lazy: 0.5
        case .lounge: 0.45
        case .celebrate, .happy, .alert, .wave: 0.22
        case .snooze: 0.4
        case .storm, .rain, .cold, .windy: 0.28
        default: 0.34
        }
    }

    /// Seconds for one loop of the animation.
    var period: Double { frameTime * Double(max(1, CompanionFrames.artCount(self))) }

    /// How it's holding itself, for the moves in between (see `CompanionTransition`).
    var pose: CompanionPose {
        switch self {
        case .typing: .desk
        case .sleep, .snooze: .asleep
        case .bored: .lying
        case .coffee, .eat: .coffee
        case .heat, .hot: .drink
        case .music: .headphones
        case .lounge: .lounge
        default: .standing
        }
    }
}

enum CompanionPose { case standing, desk, asleep, lying, coffee, drink, headphones, lounge }

/// The moves in between two animations: standing up from the laptop, waking up, lying
/// down, sitting down with a coffee, putting the headphones on… Each pose is left by
/// getting up to standing and entered from standing, so any two join up.
enum CompanionTransition {
    static let frameTime = 0.17

    private static func art(_ name: String, _ frames: [Int]) -> [String] { frames.map { "companion-\(name)-\($0)" } }
    private static let all = [0, 1, 2, 3, 4, 5], back = [5, 4, 3, 2, 1, 0]

    /// From a pose to standing.
    private static func leave(_ pose: CompanionPose) -> [String] {
        switch pose {
        case .standing: []
        case .desk: art("standup", all)
        case .asleep: art("wakeup", all)
        case .lying: art("liedown", back)
        case .coffee: art("sitcoffee", back)
        case .drink: art("sitdrink", back)
        case .headphones: art("headphonesoff", all)
        case .lounge: art("wakeup", [4, 5])
        }
    }

    /// From standing to a pose.
    private static func enter(_ pose: CompanionPose) -> [String] {
        switch pose {
        case .standing: []
        case .desk: art("standup", back)
        case .asleep: art("lieasleep", all)
        case .lying: art("liedown", all)
        case .coffee: art("sitcoffee", all)
        case .drink: art("sitdrink", all)
        case .headphones: art("headphoneson", all)
        case .lounge: art("wakeup", [5, 4])
        }
    }

    /// The frames (art names) that take it from one animation to the next; empty when it
    /// can go straight on.
    static func frames(from: CompanionAnimation, to: CompanionAnimation) -> [String] {
        let a = from.pose, b = to.pose
        guard a != b else { return [] }
        // Lying on the floor bored, it just sits up.
        if a == .lying && b == .lounge { return art("pocket", [0, 1]) }
        let names = leave(a) + enter(b)
        // Only when the art is there.
        return names.allSatisfy { Bundle.main.url(forResource: $0, withExtension: "png") != nil } ? names : []
    }

    static func duration(from: CompanionAnimation, to: CompanionAnimation) -> TimeInterval {
        Double(frames(from: from, to: to).count) * frameTime
    }

    /// The first frame boundary at or after `date`, counting from midnight: widget frame
    /// loops turn with the clock from midnight, so a clip lined up here starts on its first frame.
    static func aligned(_ date: Date) -> Date {
        let midnight = Calendar.current.startOfDay(for: date)
        let steps = (date.timeIntervalSince(midnight) / frameTime - 0.001).rounded(.up)
        return midnight.addingTimeInterval(steps * frameTime)
    }

    /// The loop phase that puts frame 0 up at `date` (one from `aligned`), for a clip of
    /// `count` frames of `frameTime` each.
    static func phase(at date: Date, count: Int) -> Int {
        let steps = Int((date.timeIntervalSince(Calendar.current.startOfDay(for: date)) / frameTime).rounded())
        return (count - steps % count) % count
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
    /// The last time you did something with it (pet, feed, call, asked it something). It
    /// gets bored and restless when left alone too long.
    var lastInteraction: Date?
    /// What it has put up in each room, by room name.
    var decor: [String: [CompanionDecor]]?
    var lastDecorated: Date?
    /// What you're listening to, as last seen (Spotify, or a Shortcuts automation).
    var listening: CompanionMusic.Track?
    /// The Spotify app (client) ID you made, for it to see what's playing.
    var spotifyClientID: String?
    /// Souvenirs from places you go: on or off, what it has brought back, and how often
    /// each city has come up (the most frequent is home; a new one gets a postcard).
    var souvenirsOn: Bool?
    var souvenirs: [CompanionSouvenir]?
    var cityVisits: [String: Int]?
    /// The last time the wake helper said Dayboard was open on the TV.
    var tvSeen: Date?

    /// Dayboard is open on the TV (as last heard): the TV is one of its rooms.
    func tvIsOpen(at date: Date) -> Bool {
        guard dayboardURL?.isEmpty == false, let seen = tvSeen else { return false }
        return date.timeIntervalSince(seen) < 20 * 60
    }

    var personality: CompanionPersonality { CompanionPersonality(seed: born) }

    /// Hours since you last did something with it.
    func alone(at date: Date) -> Double {
        max(0, date.timeIntervalSince(lastInteraction ?? born) / 3600)
    }

    /// Bored: left alone longer than it likes.
    func isBored(at date: Date) -> Bool { alone(at: date) >= personality.patience }

    /// Left alone so long it's sulking: it turns its back on you.
    func isSulking(at date: Date) -> Bool { alone(at: date) >= personality.patience * 2 }

    /// Hungry long enough to be cross about it.
    func isStarving(at date: Date) -> Bool { hunger(at: date) >= 16 }

    func isListening(at date: Date) -> Bool { (listening?.until ?? .distantPast) > date }

    func decor(in room: CompanionRoom) -> [CompanionDecor] { decor?[room.rawValue] ?? [] }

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
    /// How long a reaction to a tap shows.
    static let reactionLength: TimeInterval = 120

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
            let sulking = state.isSulking(at: now)
            if self != .next { state.lastInteraction = now }
            switch self {
            case .pet:
                state.mood = min(1, state.mood(at: now) + (sulking ? 0.05 : 0.15))
                state.moodDate = now
                if sulking {
                    // Left alone too long: it doesn't forgive you straight away.
                    state.reaction = .ignoring
                    state.reactionText = ["Oh, NOW you remember me?", "Hmph.", "…I'm still mad."].randomElement()
                } else {
                    state.reaction = .pets
                    state.reactionText = ["♥", "Hehe!", "That tickles!", "♥ ♥"].randomElement()
                }
                state.reactionUntil = now.addingTimeInterval(CompanionStore.reactionLength)
            case .feed:
                let wasHungry = state.isHungry(at: now)
                state.lastFed = now
                state.mood = min(1, state.mood(at: now) + (wasHungry ? 0.25 : 0.05))
                state.moodDate = now
                state.reaction = wasHungry ? .celebrate : .eat
                state.reactionText = wasHungry ? "Yum, thank you!" : "Just a snack…"
                state.reactionUntil = now.addingTimeInterval(CompanionStore.reactionLength)
            case .next:
                state.topicOffset += 1
            case .call:
                guard let room else { return }
                state.visitRoom = room
                state.visitUntil = now.addingTimeInterval(CompanionSchedule.visitLength)
                state.reaction = .wave
                state.reactionText = "You called?"
                state.reactionUntil = now.addingTimeInterval(CompanionStore.reactionLength)
            }
        }
    }
}

// MARK: - Personality

/// Its character, fixed from the moment it was born: how long it can be left alone before
/// it gets bored, how much it wanders, how much it lazes about, and how much it decorates.
struct CompanionPersonality {
    /// Hours alone before boredom sets in.
    let patience: Double
    /// 0...1: how often it wanders to another room.
    let curiosity: Double
    /// 0...1: how much it lies around.
    let laziness: Double
    /// 0...1: how often it rearranges and decorates.
    let tidiness: Double

    init(seed: Date) {
        var x = UInt64(bitPattern: Int64(seed.timeIntervalSinceReferenceDate))
        func next() -> Double {
            x = CompanionSchedule.mix(x)
            return Double(x % 10_000) / 10_000
        }
        patience = 2 + 2.5 * next()
        curiosity = next()
        laziness = next()
        tidiness = next()
    }

    /// "curious, lazy and a bit messy"
    var words: [String] {
        [curiosity > 0.6 ? "curious" : curiosity < 0.3 ? "a homebody" : "easygoing",
         laziness > 0.6 ? "lazy" : laziness < 0.3 ? "busy" : "relaxed",
         tidiness > 0.6 ? "loves to decorate" : tidiness < 0.3 ? "a bit messy" : "tidy enough",
         patience < 2.8 ? "gets bored quickly" : "patient"]
    }
}

// MARK: - Where it is

/// Where the companion is at any time, worked out the same way in every widget, so they
/// agree without talking to each other. Time is cut into 15-minute beats; at the start of
/// some beats it wanders to another room (more often when it's curious or bored), and it
/// never stays put more than two hours.
enum CompanionSchedule {
    static let beat: TimeInterval = 15 * 60
    /// How long it stays when called.
    static let visitLength: TimeInterval = 30 * 60
    /// The longest it stays in one room.
    static let longestStay = 8

    struct Stay: Equatable {
        var room: CompanionRoom
        var start: Date
        var end: Date
        /// Asleep for the night.
        var asleep: Bool
        /// Beats it has been in this room.
        var beats: Int = 0
        /// It walks in at the start and out at the end (not with only one room, or asleep).
        var travels = false
    }

    /// Night: 11 PM to 7 AM. It sleeps in the bedroom when there is one, otherwise where it is.
    static func isNight(_ date: Date) -> Bool {
        let hour = Calendar.current.component(.hour, from: date)
        return hour >= 23 || hour < 7
    }

    static func beatIndex(_ date: Date) -> Int { Int(floor(date.timeIntervalSinceReferenceDate / beat)) }
    static func beatStart(_ index: Int) -> Date { Date(timeIntervalSinceReferenceDate: Double(index) * beat) }

    /// A number 0..<1 fixed for each beat (and a salt), so every widget picks the same.
    static func roll(_ index: Int, _ salt: UInt64 = 0) -> Double {
        Double(mix(UInt64(bitPattern: Int64(index)) &+ salt &* 0x5851_F42D_4C95_7F2D) % 10_000) / 10_000
    }

    /// Whether it moves at the start of beat `index`.
    private static func moves(_ index: Int, state: CompanionState) -> Bool {
        if index % longestStay == 0 { return true }
        let personality = state.personality
        var chance = 0.15 + 0.25 * personality.curiosity
        if state.isBored(at: beatStart(index)) { chance += 0.35 }
        return roll(index, 1) < chance
    }

    /// The first beat of the stay that holds beat `index`.
    private static func stayStart(_ index: Int, state: CompanionState) -> Int {
        var i = index
        while !moves(i, state: state) { i -= 1 }
        return i
    }

    /// The stay at `date`.
    static func stay(at date: Date, rooms: [CompanionRoom], state: CompanionState) -> Stay {
        let rooms = Array(Set(rooms)).sorted { $0.rawValue < $1.rawValue }
        let index = beatIndex(date)
        let beatEnd = beatStart(index + 1)
        guard !rooms.isEmpty else {
            return Stay(room: .livingRoom, start: beatStart(index), end: beatEnd, asleep: isNight(date))
        }
        if let room = state.visitRoom, let until = state.visitUntil, until > date, rooms.contains(room) {
            let start = until.addingTimeInterval(-visitLength)
            return Stay(room: room, start: start, end: until, asleep: false,
                        beats: max(0, Int(date.timeIntervalSince(start) / beat)), travels: rooms.count > 1)
        }
        if isNight(date) {
            // The night's room, picked once for the night.
            let night = Int(floor((date.timeIntervalSinceReferenceDate + 3600) / 86400))
            // It doesn't sleep on the TV.
            let beds = rooms.count > 1 ? rooms.filter { $0 != .tv } : rooms
            let room = beds.contains(.bedroom) ? .bedroom : beds[Int(roll(night, 2) * Double(beds.count))]
            return Stay(room: room, start: beatStart(index), end: beatEnd, asleep: true)
        }
        let first = stayStart(index, state: state)
        var last = index + 1
        while last - first < longestStay && !moves(last, state: state) { last += 1 }
        var end = beatStart(last)
        // A visit ending partway through cuts the stay short, so the change happens then.
        if let until = state.visitUntil, until > date, until < end { end = until }
        return Stay(room: room(forStay: first, in: rooms, state: state), start: beatStart(first), end: end,
                    asleep: false, beats: index - first, travels: rooms.count > 1)
    }

    /// The room for the stay starting at beat `first`: never the same as the stay before.
    private static func room(forStay first: Int, in rooms: [CompanionRoom], state: CompanionState) -> CompanionRoom {
        guard rooms.count > 1 else { return rooms[0] }
        func pick(_ k: Int) -> Int { Int(roll(k, 3) * Double(rooms.count)) }
        let previous = pick(stayStart(first - 1, state: state))
        var index = pick(first)
        if index == previous { index = (index + 1) % rooms.count }
        return rooms[index]
    }

    static func mix(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// The times in `from...to` at which the companion changes room or wakes or sleeps.
    static func changes(from: Date, to: Date, rooms: [CompanionRoom], state: CompanionState) -> [Date] {
        var dates: [Date] = []
        var previous = stay(at: from, rooms: rooms, state: state)
        var t = beatStart(beatIndex(from) + 1)
        if let until = state.visitUntil, until > from, until < to { dates.append(until) }
        while t < to {
            let now = stay(at: t, rooms: rooms, state: state)
            if now.room != previous.room || now.asleep != previous.asleep { dates.append(t) }
            previous = now
            t = beatStart(beatIndex(t) + 1)
        }
        return dates
    }
}
