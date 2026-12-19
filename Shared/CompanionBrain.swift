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
    /// How long it walks in for when it arrives in a room.
    static let walkIn: TimeInterval = 75

    /// The times in `now...now + span` when what it does or says can change: it moves
    /// (with the walk out before and in after), a topic changes, a reaction or song ends,
    /// and every 5 minutes in the last hour before an event.
    static func times(from now: Date, span: TimeInterval, rooms: [CompanionRoom], state: CompanionState,
                      agenda: CompanionAgenda.Snapshot) -> [Date] {
        var times: Set<Date> = [now]
        for change in CompanionSchedule.changes(from: now, to: now.addingTimeInterval(span), rooms: rooms, state: state) {
            times.insert(change)
            times.insert(change.addingTimeInterval(-walkIn))
            times.insert(change.addingTimeInterval(walkIn))
        }
        if let track = state.listening, track.until > now { times.insert(track.until) }
        var topic = Date(timeIntervalSinceReferenceDate:
            (floor(now.timeIntervalSinceReferenceDate / topicLength) + 1) * topicLength)
        while topic < now.addingTimeInterval(span) {
            times.insert(topic)
            topic.addTimeInterval(topicLength)
        }
        if let until = state.reactionUntil, until > now { times.insert(until) }
        for event in agenda.events {
            guard let start = event.date, !event.allDay, start > now, start < now.addingTimeInterval(span) else { continue }
            for minutes in stride(from: 60, through: 0, by: -5) {
                let t = start.addingTimeInterval(-Double(minutes) * 60)
                if t > now { times.insert(t) }
            }
        }
        return times.filter { $0 >= now && $0 < now.addingTimeInterval(span) }.sorted()
    }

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
        // Just walked in from another room.
        if stay.travels && stay.beats == 0 && date.timeIntervalSince(stay.start) < CompanionBrain.walkIn && date >= stay.start {
            return Moment(animation: .walk, text: pick(["Hi! I'm here now.", "What's going on in here?", "Coming through!"], 40))
        }
        // About to go to another room: it walks out.
        if stay.travels && stay.end.timeIntervalSince(date) <= CompanionBrain.walkIn && stay.end > date {
            return Moment(animation: .walk, text: pick(["Be right back!", "Off to see what's next door.", "See you!"], 48))
        }
        // You're listening to music: it listens along.
        if let track = state.listening, track.until > date {
            return Moment(animation: .music, text: roll(41) < 0.6 ? track.line : pick(["Good song!", "♪ ♫ ♪", "I like this one."], 42))
        }
        if state.isStarving(at: date) {
            return Moment(animation: .angry, text: pick(["I'm STARVING! Feed me!", "Hey! Food. Now.", "Did you forget about me?!"], 43))
        }
        if state.isHungry(at: date) {
            return Moment(animation: .hungry, text: pick(["I'm hungry… feed me?", "My tummy is rumbling…", "Is it snack time?"], 44))
        }
        // A reminder left undone for hours: it gets cross now and then.
        if let late = agenda.reminders.first(where: { reminder in
            guard let when = reminder.date else { return false }
            let overdue = date.timeIntervalSince(when)
            return overdue >= 3 * 3600 && overdue < 3 * 86400
        }), roll(45) < 0.4 {
            return Moment(animation: .angry, text: "You still haven't done: \(late.title)!")
        }

        let topic = topicText(at: date, state: state, agenda: agenda, weather: weather)
        let personality = state.personality
        let mood = state.mood(at: date)

        // Left alone so long it's sulking: it turns its back.
        if state.isSulking(at: date) && roll(46) < 0.7 {
            return Moment(animation: .ignoring, text: pick(["Hmph.", "I'm not talking to you.", "Fine. Ignore me.",
                                                            "…", "Nobody pets me anymore."], 47))
        }
        // Left alone too long, after a while in the same room: bored. (It wanders off soon.)
        if state.isBored(at: date) && stay.beats >= 1 && roll(32) < 0.25 {
            return Moment(animation: .stroll, text: pick(["Pacing around…", "Just walking in circles.", "La la la…"], 49))
        }
        if state.isBored(at: date) && stay.beats >= 1 && roll(32) < 0.65 {
            return Moment(animation: .bored, text: pick(["I'm bored…", "Nothing to do…", "Play with me?",
                                                         "Maybe I'll go see another room.", "Hmm… so quiet."], 33))
        }
        if state.isBored(at: date) && stay.beats >= 1 && roll(32) < 0.8 {
            return Moment(animation: .lounge, text: pick(["Just sitting here…", "Hands in my pocket. Waiting.", "Anyone?"], 50))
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
            animation = roll(37) < 0.25 + 0.4 * personality.laziness ? .lazy : roll(51) < 0.4 ? .lounge : .idle
            if animation == .lazy { lines = ["So comfy…", "Doing nothing. On purpose."] }
            if animation == .lounge { lines = ["Chilling on the floor.", "Comfy spot."] }
        case .bedroom:
            animation = roll(37) < 0.5 + 0.3 * personality.laziness ? .lazy : roll(51) < 0.4 ? .lounge : .idle
            if animation == .lazy { lines = ["Just resting my eyes…", "Lazy day…"] }
            if animation == .lounge { lines = ["Sitting on the rug.", "Cozy in here."] }
        case .garden:
            if let weather, weather.isDay, weather.sky == .clear || weather.sky == .cloudy {
                animation = weather.sky == .clear ? .sun : .idle
                lines = ["Fresh air!", "Look at the sky!"]
            } else {
                animation = .idle
            }
        case .hallway:
            animation = roll(37) < 0.3 ? .lazy : .idle
        case .tv:
            animation = roll(37) < 0.35 ? .lounge : roll(51) < 0.3 ? .happy : .idle
            lines = animation == .lounge ? ["Comfy spot by the TV."] : ["Hi from the TV!", "Big screen, big me!"]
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
