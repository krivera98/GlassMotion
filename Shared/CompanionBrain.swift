import Foundation

/// What the companion does and says at a moment: the most pressing thing first (an event
/// about to start, a reminder that's due, being hungry), otherwise it takes turns with the
/// weather, what's next and how your list looks, changing every 15 minutes.
enum CompanionBrain {
    struct Moment: Equatable {
        var animation: CompanionAnimation
        var text: String
        /// Something it should get your attention for.
        var urgent = false
    }

    static let topicLength: TimeInterval = 15 * 60

    static func moment(at date: Date, state: CompanionState, agenda: CompanionAgenda.Snapshot,
                       weather: CompanionWeather.Report?, asleep: Bool) -> Moment {
        if let reaction = state.activeReaction(at: date) {
            return Moment(animation: reaction, text: state.reactionText ?? "")
        }
        if asleep {
            // Still wakes for something about to start.
            if let soon = startingSoon(agenda, at: date, within: 30 * 60) {
                return Moment(animation: .alert, text: "\(soon.title) \(inMinutes(soon.date, from: date))!", urgent: true)
            }
            return Moment(animation: .sleep, text: "Zzz…")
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

        var topics: [Moment] = []
        if let weather { topics.append(weatherMoment(weather)) }
        if let next = nextEvent(agenda, after: date) {
            topics.append(Moment(animation: .think, text: "Next: \(next.title) \(when(next, from: date))"))
        }
        let today = todayList(agenda, at: date)
        if today.count > 1 {
            topics.append(Moment(animation: .think, text: "\(today.count) things on your list today"))
        } else if let one = today.first {
            topics.append(Moment(animation: .think, text: "On your list: \(one.title)"))
        } else if let todo = agenda.reminders.first {
            topics.append(Moment(animation: .think, text: "To-do: \(todo.title)"))
        }
        topics.append(greeting(at: date, state: state))
        let slot = Int(floor(date.timeIntervalSinceReferenceDate / topicLength)) + state.topicOffset
        return topics[((slot % topics.count) + topics.count) % topics.count]
    }

    private static func weatherMoment(_ weather: CompanionWeather.Report) -> Moment {
        var text = weather.summary
        let animation: CompanionAnimation
        switch weather.sky {
        case .rain, .storm:
            animation = .rain
        case .snow:
            animation = .cold
        default:
            animation = weather.isCold ? .cold : (weather.isDay && (weather.sky == .clear || weather.isHot) ? .sun : .idle)
        }
        if weather.rainChance >= 50 && weather.sky != .rain && weather.sky != .storm {
            text += ". Take an umbrella!"
        } else if weather.isCold {
            text += ". Bundle up!"
        }
        return Moment(animation: animation, text: text)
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
