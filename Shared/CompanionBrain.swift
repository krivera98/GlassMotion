import Foundation

/// What the companion does and says at a moment. The most pressing thing first (an event
/// about to start, a reminder that's due, being hungry); then its mood: bored when left
/// alone too long, lazy when low; then the weather, which it acts out (cold, rain, heat…);
/// otherwise whatever suits the room and the time of day. What it says takes turns with
/// the weather, what's next and how your list looks, changing every 15 minutes.
enum CompanionBrain {
    struct Moment: Equatable {
        var animation: CompanionAnimation
        var text: String
        /// Something it should get your attention for.
        var urgent = false
    }

    static let topicLength: TimeInterval = CompanionSchedule.beat

    static func moment(at date: Date, state: CompanionState, agenda: CompanionAgenda.Snapshot,
                       weather: CompanionWeather.Report?, stay: CompanionSchedule.Stay) -> Moment {
        let beat = CompanionSchedule.beatIndex(date)
        func roll(_ salt: UInt64) -> Double { CompanionSchedule.roll(beat, salt) }
        func pick(_ lines: [String], _ salt: UInt64) -> String { lines[Int(roll(salt) * Double(lines.count))] }

        if let reaction = state.activeReaction(at: date) {
            return Moment(animation: reaction, text: state.reactionText ?? "")
        }
        if stay.asleep {
            // The alarm wakes it for something about to start.
            if let soon = startingSoon(agenda, at: date, within: 30 * 60) {
                return Moment(animation: .snooze, text: "\(soon.title) \(inMinutes(soon.date, from: date))!", urgent: true)
            }
            return Moment(animation: .sleep, text: "Zzz…")
        }
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: date)
        // The first quarter hour of the morning: hitting snooze.
        if hour == 7 && calendar.component(.minute, from: date) < 15 {
            return Moment(animation: .snooze, text: pick(["Five more minutes…", "Is it morning already?", "Mmh… good morning."], 31))
        }
        if let soon = startingSoon(agenda, at: date, within: 60 * 60) {
            return Moment(animation: .alert, text: "\(soon.title) \(inMinutes(soon.date, from: date))!", urgent: true)
        }
        if let due = agenda.reminders.first(where: { reminder in
            guard let when = reminder.date else { return false }
            return when <= date && date.timeIntervalSince(when) < 3 * 3600
        }) {
            return Moment(animation: .alert, text: "Don't forget: \(due.title)", urgent: true)
        }
        if state.isHungry(at: date) {
            return Moment(animation: .hungry, text: "I'm hungry… feed me?")
        }

        let topic = topicText(at: date, state: state, agenda: agenda, weather: weather)
        let personality = state.personality
        let mood = state.mood(at: date)

        // Left alone too long, after a while in the same room: bored. (It wanders off soon.)
        if state.isBored(at: date) && stay.beats >= 1 && roll(32) < 0.65 {
            return Moment(animation: .bored, text: pick(["I'm bored…", "Nothing to do…", "Play with me?",
                                                         "Maybe I'll go see another room.", "Hmm… so quiet."], 33))
        }
        if mood < 0.35 {
            return Moment(animation: .lazy, text: "Pet me? I'm a bit lonely.")
        }
        // The weather, acted out: most of the time indoors, always outdoors.
        if let weather, let animation = weatherAnimation(weather, beat: beat),
           stay.room == .garden || roll(34) < 0.55 {
            return Moment(animation: animation, text: weatherText(weather))
        }
        if mood > 0.85 && roll(35) < 0.3 {
            return Moment(animation: .happy, text: pick(["What a nice day!", "I'm in a great mood!", "Hehe ♥"], 36))
        }
        // Whatever suits the room.
        let animation: CompanionAnimation
        var lines: [String] = []
        switch stay.room {
        case .office:
            animation = roll(37) < 0.8 ? .typing : .coffee
            lines = animation == .typing ? ["Typing away…", "Organizing your list…", "Very important work."] : ["Coffee break ☕"]
        case .kitchen:
            if hour >= 6 && hour < 11 || roll(37) < 0.4 {
                animation = .coffee
                lines = ["Coffee time ☕", "Mmm, coffee.", "Sip…"]
            } else {
                animation = .idle
            }
        case .livingRoom:
            animation = roll(37) < 0.25 + 0.4 * personality.laziness ? .lazy : .idle
            if animation == .lazy { lines = ["So comfy…", "Doing nothing. On purpose."] }
        case .bedroom:
            animation = roll(37) < 0.5 + 0.3 * personality.laziness ? .lazy : .idle
            if animation == .lazy { lines = ["Just resting my eyes…", "Lazy day…"] }
        case .garden:
            if let weather, weather.isDay, weather.sky == .clear || weather.sky == .cloudy {
                animation = weather.sky == .clear ? .sun : .idle
                lines = ["Fresh air!", "Look at the sky!"]
            } else {
                animation = .idle
            }
        case .hallway:
            animation = roll(37) < 0.3 ? .lazy : .idle
        }
        let text = !lines.isEmpty && roll(38) < 0.4 ? pick(lines, 39) : topic
        return Moment(animation: animation, text: text)
    }

    /// The animation for notable weather, or nil when there's nothing to act out.
    static func weatherAnimation(_ weather: CompanionWeather.Report, beat: Int) -> CompanionAnimation? {
        switch weather.sky {
        case .storm: return .storm
        case .rain: return .rain
        case .snow: return .cold
        default: break
        }
        if weather.isCold { return .cold }
        if weather.isHot { return beat % 2 == 0 ? .heat : .hot }
        if weather.isWindy { return .windy }
        if weather.sky == .clear && weather.isDay { return .sun }
        return nil
    }

    private static func weatherText(_ weather: CompanionWeather.Report) -> String {
        var text = weather.summary
        if weather.rainChance >= 50 && weather.sky != .rain && weather.sky != .storm {
            text += ". Take an umbrella!"
        } else if weather.isCold {
            text += ". Bundle up!"
        } else if weather.isHot {
            text += ". Stay cool!"
        } else if weather.isWindy {
            text += ". Hold on to your hat!"
        }
        return text
    }

    /// What it talks about this quarter hour: the weather, what's next, your list, or hello.
    private static func topicText(at date: Date, state: CompanionState, agenda: CompanionAgenda.Snapshot,
                                  weather: CompanionWeather.Report?) -> String {
        var topics: [String] = []
        if let weather { topics.append(weatherText(weather)) }
        if let next = nextEvent(agenda, after: date) {
            topics.append("Next: \(next.title) \(when(next, from: date))")
        }
        let today = todayList(agenda, at: date)
        if today.count > 1 {
            topics.append("\(today.count) things on your list today")
        } else if let one = today.first {
            topics.append("On your list: \(one.title)")
        } else if let todo = agenda.reminders.first {
            topics.append("To-do: \(todo.title)")
        }
        topics.append(greeting(at: date, state: state).text)
        let slot = Int(floor(date.timeIntervalSinceReferenceDate / topicLength)) + state.topicOffset
        return topics[((slot % topics.count) + topics.count) % topics.count]
    }

    private static func greeting(at date: Date, state: CompanionState) -> Moment {
        let hour = Calendar.current.component(.hour, from: date)
        let mood = state.mood(at: date)
        if mood < 0.35 { return Moment(animation: .idle, text: "Pet me? I'm a bit lonely.") }
        switch hour {
        case 5..<12: return Moment(animation: .wave, text: "Good morning!")
        case 12..<17: return Moment(animation: .idle, text: "Having a good day?")
        case 17..<22: return Moment(animation: .wave, text: "Good evening!")
        default: return Moment(animation: .idle, text: "It's getting late…")
        }
    }

    private static func startingSoon(_ agenda: CompanionAgenda.Snapshot, at date: Date,
                                     within: TimeInterval) -> CompanionAgenda.Item? {
        agenda.events.first { event in
            guard !event.allDay, let start = event.date else { return false }
            return start > date.addingTimeInterval(-5 * 60) && start <= date.addingTimeInterval(within)
        }
    }

    private static func nextEvent(_ agenda: CompanionAgenda.Snapshot, after date: Date) -> CompanionAgenda.Item? {
        agenda.events.first { event in
            guard let start = event.date else { return false }
            return event.allDay ? Calendar.current.isDate(start, inSameDayAs: date) || start > date : start > date
        }
    }

    /// Open reminders due today or before.
    static func todayList(_ agenda: CompanionAgenda.Snapshot, at date: Date) -> [CompanionAgenda.Item] {
        let end = Calendar.current.startOfDay(for: date).addingTimeInterval(86400)
        return agenda.reminders.filter { ($0.date ?? .distantFuture) < end }
    }

    static func inMinutes(_ start: Date?, from date: Date) -> String {
        guard let start else { return "soon" }
        let minutes = Int((start.timeIntervalSince(date) / 60).rounded())
        if minutes <= 0 { return "now" }
        if minutes == 1 { return "in 1 min" }
        return "in \(minutes) min"
    }

    /// "at 1:30 PM", "tomorrow at 9 AM", "today", "tomorrow"
    static func when(_ item: CompanionAgenda.Item, from date: Date) -> String {
        guard let start = item.date else { return "" }
        let calendar = Calendar.current
        let day = calendar.isDate(start, inSameDayAs: date) ? "" : calendar.isDateInTomorrow(start) ? "tomorrow " : start.formatted(.dateTime.weekday(.wide)) + " "
        if item.allDay { return day.isEmpty ? "today" : day.trimmingCharacters(in: .whitespaces) }
        return "\(day)at \(start.formatted(.dateTime.hour().minute()))"
    }
}
