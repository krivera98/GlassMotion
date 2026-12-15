import EventKit
import Foundation

// MARK: - Calendar, reminders and to-dos

/// Upcoming events and open reminders, read from the iPhone's Calendar and Reminders
/// (EventKit). Works in the widget too once the app has been allowed full access. A copy
/// is kept in the App Group for when it can't be read.
enum CompanionAgenda {
    struct Item: Codable, Identifiable, Equatable {
        enum Kind: String, Codable { case event, reminder }
        var id: String
        var kind: Kind
        var title: String
        /// Start of the event, or when the reminder is due (nil for a plain to-do).
        var date: Date?
        var allDay = false
        var location: String?
    }

    struct Snapshot: Codable, Equatable {
        var events: [Item] = []
        var reminders: [Item] = []
        var date = Date()
    }

    static var canReadEvents: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static var canReadReminders: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    private static var cacheURL: URL {
        MediaStore.rootURL.deletingLastPathComponent().appendingPathComponent("companion-agenda.json")
    }

    static func cached() -> Snapshot {
        guard let data = try? Data(contentsOf: cacheURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return Snapshot() }
        return snapshot
    }

    /// Events from now to the end of tomorrow, and open reminders: overdue and today's
    /// first, then later ones, then to-dos with no date.
    static func load(now: Date = .now) async -> Snapshot {
        guard canReadEvents || canReadReminders else { return cached() }
        let store = EKEventStore()
        var snapshot = Snapshot(date: now)
        if canReadEvents {
            let calendar = Calendar.current
            let end = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) ?? now
            let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-3600), end: end, calendars: nil)
            snapshot.events = store.events(matching: predicate)
                .filter { $0.endDate > now }
                .sorted { $0.startDate < $1.startDate }
                .prefix(12)
                .map { Item(id: $0.eventIdentifier ?? UUID().uuidString, kind: .event, title: $0.title ?? "Event",
                            date: $0.startDate, allDay: $0.isAllDay, location: $0.location) }
        }
        if canReadReminders {
            let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
            let items: [Item] = await withCheckedContinuation { continuation in
                store.fetchReminders(matching: predicate) { reminders in
                    let items = (reminders ?? []).map { reminder in
                        Item(id: reminder.calendarItemIdentifier, kind: .reminder, title: reminder.title ?? "Reminder",
                             date: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) })
                    }
                    continuation.resume(returning: items)
                }
            }
            snapshot.reminders = Array(items.sorted { a, b in
                switch (a.date, b.date) {
                case let (x?, y?): return x < y
                case (.some, nil): return true
                case (nil, .some): return false
                case (nil, nil): return a.title < b.title
                }
            }.prefix(20))
        }
        if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: cacheURL, options: .atomic) }
        return snapshot
    }

    /// Ticks a reminder off.
    static func complete(_ id: String) {
        guard canReadReminders else { return }
        let store = EKEventStore()
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        reminder.isCompleted = true
        try? store.save(reminder, commit: true)
        var cache = cached()
        cache.reminders.removeAll { $0.id == id }
        if let data = try? JSONEncoder().encode(cache) { try? data.write(to: cacheURL, options: .atomic) }
    }
}

// MARK: - Weather

/// The weather where you are, from Open-Meteo (free, no account or key), at the location
/// the Sky tab saved. Kept for 30 minutes.
enum CompanionWeather {
    enum Sky: String, Codable { case clear, cloudy, fog, rain, snow, storm }

    struct Report: Codable, Equatable {
        var temperature: Double
        var high: Double
        var low: Double
        var sky: Sky
        var isDay: Bool
        /// Highest chance of rain in the next 6 hours, 0–100.
        var rainChance: Int
        var fahrenheit: Bool
        var fetched: Date
        /// km/h; missing in reports saved before it was asked for.
        var wind: Double?

        var degrees: String { "\(Int(temperature.rounded()))°" }
        var isCold: Bool { fahrenheit ? temperature < 45 : temperature < 7 }
        var isHot: Bool { fahrenheit ? temperature > 85 : temperature > 29 }
        var isWindy: Bool { (wind ?? 0) >= 30 }

        var summary: String {
            let words: String = switch sky {
            case .clear: isDay ? "sunny" : "clear"
            case .cloudy: "cloudy"
            case .fog: "foggy"
            case .rain: "rainy"
            case .snow: "snowing"
            case .storm: "stormy"
            }
            return "\(degrees) and \(words)"
        }
    }

    private static var cacheURL: URL {
        MediaStore.rootURL.deletingLastPathComponent().appendingPathComponent("companion-weather.json")
    }

    static func cached() -> Report? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode(Report.self, from: data)
    }

    static func current(maxAge: TimeInterval = 30 * 60) async -> Report? {
        let saved = cached()
        if let saved, Date().timeIntervalSince(saved.fetched) < maxAge { return saved }
        guard let observer = SkyStore.savedObserver() else { return saved }
        let fahrenheit = Locale.current.measurementSystem == .us
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.3f", observer.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.3f", observer.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day,wind_speed_10m"),
            URLQueryItem(name: "wind_speed_unit", value: "kmh"),
            URLQueryItem(name: "hourly", value: "precipitation_probability"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "forecast_hours", value: "6"),
        ]
        guard let url = parts.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = json["current"] as? [String: Any],
              let temperature = current["temperature_2m"] as? Double else { return saved }
        let daily = json["daily"] as? [String: Any]
        let hourly = json["hourly"] as? [String: Any]
        let code = current["weather_code"] as? Int ?? 0
        let report = Report(
            temperature: temperature,
            high: (daily?["temperature_2m_max"] as? [Double])?.first ?? temperature,
            low: (daily?["temperature_2m_min"] as? [Double])?.first ?? temperature,
            sky: sky(code),
            isDay: (current["is_day"] as? Int ?? 1) == 1,
            rainChance: ((hourly?["precipitation_probability"] as? [Any])?.compactMap { $0 as? Int }.max()) ?? 0,
            fahrenheit: fahrenheit,
            fetched: Date(),
            wind: current["wind_speed_10m"] as? Double)
        if let data = try? JSONEncoder().encode(report) { try? data.write(to: cacheURL, options: .atomic) }
        return report
    }

    /// WMO weather codes.
    private static func sky(_ code: Int) -> Sky {
        switch code {
        case 0, 1: .clear
        case 2, 3: .cloudy
        case 45, 48: .fog
        case 51...67, 80...82: .rain
        case 71...77, 85, 86: .snow
        case 95...99: .storm
        default: .cloudy
        }
    }
}

// MARK: - Asking it to add something

/// "Remind me to call mom tomorrow at 5", "Dentist Friday 3pm", "buy milk": turned into a
/// reminder, an event or a to-do.
struct CompanionCommand: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case reminder, event, todo
        var id: String { rawValue }
        var title: String {
            switch self {
            case .reminder: "Reminder"
            case .event: "Event"
            case .todo: "To-Do"
            }
        }
    }

    var kind: Kind
    var title: String
    var date: Date?
    /// Whether a time of day was given (otherwise the date is a whole day).
    var hasTime: Bool
    var duration: TimeInterval = 3600

    private static let eventWords = ["meeting", "appointment", "dinner", "lunch", "breakfast", "party", "event",
                                     "call with", "date with", "doctor", "dentist", "class", "game", "concert",
                                     "flight", "interview", "birthday", "schedule", "book "]

    static func parse(_ text: String, now: Date = .now) -> CompanionCommand? {
        var words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        let lower = words.lowercased()

        // The date and time, if any.
        var date: Date?
        var hasTime = false
        var duration: TimeInterval = 3600
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
           let match = detector.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)),
           let found = match.date, let range = Range(match.range, in: words) {
            date = found
            if match.duration > 0 { duration = match.duration }
            let phrase = words[range].lowercased()
            hasTime = phrase.contains(":") || phrase.range(of: #"\d\s*(am|pm|a\.m|p\.m)"#, options: .regularExpression) != nil
                || ["noon", "midnight", "morning", "afternoon", "evening", "tonight", " at "].contains { phrase.contains($0) }
            words.removeSubrange(range)
        }

        let kind: Kind
        if lower.hasPrefix("remind") || lower.contains("remind me") {
            kind = .reminder
        } else if lower.hasPrefix("todo") || lower.hasPrefix("to-do") || lower.hasPrefix("to do")
                    || lower.contains("to my list") || lower.contains("to the list") {
            kind = .todo
        } else if date != nil && eventWords.contains(where: { lower.contains($0) }) {
            kind = .event
        } else if date != nil {
            kind = .reminder
        } else {
            kind = .todo
        }

        // What's left is the title, without the asking words.
        var title = words
        for prefix in ["remind me to ", "remind me that ", "remind me about ", "remind me ", "please ",
                       "add a reminder to ", "add reminder to ", "add an event ", "add event ", "schedule ",
                       "add to my list ", "add ", "to-do ", "todo ", "to do ", "new event ", "create "] {
            if title.lowercased().hasPrefix(prefix) { title = String(title.dropFirst(prefix.count)) }
        }
        for suffix in [" to my list", " to the list", " to my to-do list", " to my todo list"] {
            if title.lowercased().hasSuffix(suffix) { title = String(title.dropLast(suffix.count)) }
        }
        title = title.replacingOccurrences(of: #"\s+(on|at|for|by|in)\s*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !title.isEmpty else { return nil }
        title = title.prefix(1).uppercased() + title.dropFirst()
        if !hasTime, let day = date { date = Calendar.current.startOfDay(for: day) }
        return CompanionCommand(kind: kind, title: title, date: date, hasTime: hasTime, duration: duration)
    }

    /// "Reminder: Call mom, tomorrow at 5:00 PM"
    var summary: String {
        var text = "\(kind.title): \(title)"
        if let date {
            let style: Date.FormatStyle = hasTime ? .dateTime.weekday(.wide).hour().minute() : .dateTime.weekday(.wide).month().day()
            text += ", \(date.formatted(style))"
        }
        return text
    }

    enum Failure: LocalizedError {
        case noAccess(String)
        case needsDate
        var errorDescription: String? {
            switch self {
            case .noAccess(let what): "GlassMotion needs full access to \(what). Allow it in the Companion tab."
            case .needsDate: "An event needs a day (and a time). Say when, or make it a reminder."
            }
        }
    }

    /// Adds it to Calendar or Reminders.
    func save() throws {
        let store = EKEventStore()
        switch kind {
        case .event:
            guard CompanionAgenda.canReadEvents else { throw Failure.noAccess("your calendar") }
            guard let date else { throw Failure.needsDate }
            let event = EKEvent(eventStore: store)
            event.title = title
            event.startDate = date
            event.isAllDay = !hasTime
            event.endDate = hasTime ? date.addingTimeInterval(duration) : date.addingTimeInterval(86400)
            event.calendar = store.defaultCalendarForNewEvents
            try store.save(event, span: .thisEvent, commit: true)
        case .reminder, .todo:
            guard CompanionAgenda.canReadReminders else { throw Failure.noAccess("your reminders") }
            let reminder = EKReminder(eventStore: store)
            reminder.title = title
            reminder.calendar = store.defaultCalendarForNewReminders()
            if let date, kind == .reminder {
                let parts: Set<Calendar.Component> = hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
                reminder.dueDateComponents = Calendar.current.dateComponents(parts, from: date)
                if hasTime { reminder.addAlarm(EKAlarm(absoluteDate: date)) }
            }
            try store.save(reminder, commit: true)
        }
    }
}
