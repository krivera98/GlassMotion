import EventKit
import Foundation
import UIKit

enum PassFeedError: LocalizedError {
    case badName
    case nothingFound(String)
    case calendarDenied

    var errorDescription: String? {
        switch self {
        case .badName: "Check the name or link and try again."
        case .nothingFound(let what): "Couldn't find \(what)."
        case .calendarDenied: "GlassMotion can't read your calendar. Allow it in Settings > Apps > GlassMotion > Calendars."
        }
    }
}

/// A tiny RSS reader: each <item> as a dictionary of element name (with its prefix, such as
/// "letterboxd:filmTitle") to text.
final class RSSItems: NSObject, XMLParserDelegate {
    private(set) var items: [[String: String]] = []
    private var current: [String: String]?
    private var text = ""

    static func parse(_ data: Data) -> [[String: String]] {
        let reader = RSSItems()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.items
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "item" { current = [:] }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        if elementName == "item" {
            if let current { items.append(current) }
            current = nil
        } else if current != nil {
            current?[elementName] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = ""
    }
}

enum PassFeeds {
    private static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone) GlassMotion", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 404 { throw PassFeedError.badName }
        return data
    }

    private static func day(_ text: String?) -> Date? {
        guard let text else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: String(text.prefix(10)))
    }

    private static func rfc822(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE MMM dd HH:mm:ss Z yyyy"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    // MARK: Letterboxd

    /// The latest diary entry from a Letterboxd profile's public RSS feed. Accepts a
    /// username or a profile link.
    static func letterboxd(_ input: String) async throws -> (MovieTicket, UIImage?) {
        var user = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = user.range(of: "letterboxd.com/") {
            user = String(user[range.upperBound...]).split(separator: "/").first.map(String.init) ?? ""
        }
        user = user.trimmingCharacters(in: CharacterSet(charactersIn: "@/ "))
        guard !user.isEmpty, let url = URL(string: "https://letterboxd.com/\(user)/rss/") else { throw PassFeedError.badName }

        let items = RSSItems.parse(try await fetch(url))
        guard let item = items.first(where: { $0["letterboxd:filmTitle"] != nil }) else {
            throw PassFeedError.nothingFound("a logged film on that profile")
        }
        var ticket = MovieTicket()
        ticket.letterboxdUser = user
        ticket.title = item["letterboxd:filmTitle"] ?? ""
        ticket.year = item["letterboxd:filmYear"] ?? ""
        ticket.rating = item["letterboxd:memberRating"].flatMap(Double.init)
        ticket.watched = day(item["letterboxd:watchedDate"]) ?? rfc822(item["pubDate"]) ?? .now
        ticket.link = item["link"] ?? ""
        // A ticket number from the entry's id, so it stays the same for the same entry.
        let digits = (item["guid"] ?? ticket.link).filter(\.isNumber)
        ticket.ticketNumber = String(digits.suffix(7)).isEmpty ? "0000001" : String(digits.suffix(7))
        let description = item["description"] ?? ""
        if let range = description.range(of: #"<img src="([^"]+)""#, options: .regularExpression) {
            ticket.posterURL = String(description[range]).replacingOccurrences(of: "<img src=\"", with: "")
                .replacingOccurrences(of: "\"", with: "")
        }
        return (ticket, await image(ticket.posterURL))
    }

    static func image(_ link: String) async -> UIImage? {
        guard let url = URL(string: link), let data = try? await fetch(url) else { return nil }
        return UIImage(data: data)
    }

    // MARK: Fable

    struct FableBook: Equatable {
        var id = ""
        var title = ""
        var author = ""
        var pages = 0
        var currentPage: Int?
        var added: Date?
    }

    private static let uuidPattern = #"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"#

    private static func uuids(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: uuidPattern) else { return [] }
        var found: [String] = []
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let range = Range(match.range, in: text), !found.contains(String(text[range]).lowercased()) {
                found.append(String(text[range]).lowercased())
            }
        }
        return found
    }

    /// The user and list ids behind a Fable list link: from the link itself when it holds
    /// both, otherwise from the list's web page.
    static func fableIDs(_ link: String) async throws -> (user: String, list: String) {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        let inLink = uuids(in: trimmed)
        if inLink.count >= 2 { return (inLink[0], inLink[1]) }
        guard let url = URL(string: trimmed.hasPrefix("http") ? trimmed : "https://" + trimmed) else {
            throw PassFeedError.badName
        }
        let html = String(decoding: try await fetch(url), as: UTF8.self)
        func after(_ key: String) -> String? {
            html.range(of: key + #"/?"# + uuidPattern, options: .regularExpression)
                .map { uuids(in: String(html[$0])).first ?? "" }
        }
        guard let user = after("users") ?? after("user_id\\?\":\\?\"") else {
            throw PassFeedError.nothingFound("that Fable list (is it shared with Everyone?)")
        }
        guard let list = inLink.first ?? after("book_lists") ?? after("list_id\\?\":\\?\"") else {
            throw PassFeedError.nothingFound("that Fable list (is it shared with Everyone?)")
        }
        return (user, list)
    }

    /// The books on a public Fable list. Fable has no official API: this reads the same
    /// endpoint its website uses, so it can stop working if Fable changes it.
    static func fableList(_ link: String) async throws -> [FableBook] {
        let ids = try await fableIDs(link)
        var books: [FableBook] = []
        var next = URL(string: "https://api.fable.co/api/v2/users/\(ids.user)/book_lists/\(ids.list)/books?limit=100&offset=0")
        var pages = 0
        while let url = next, pages < 5 {
            pages += 1
            var request = URLRequest(url: url)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("https://fable.co", forHTTPHeaderField: "Origin")
            request.setValue("https://fable.co/", forHTTPHeaderField: "Referer")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw PassFeedError.nothingFound("that Fable list (is it shared with Everyone?)")
            }
            let json = try JSONSerialization.jsonObject(with: data)
            let entries: [[String: Any]]
            if let list = json as? [[String: Any]] {
                entries = list
                next = nil
            } else if let page = json as? [String: Any] {
                entries = page["results"] as? [[String: Any]] ?? []
                next = (page["next"] as? String).flatMap(URL.init(string:))
            } else {
                entries = []
                next = nil
            }
            books += fableBooks(entries)
        }
        return books
    }

    /// Books from a page of a Fable list, whichever shape the entries come in.
    static func fableBooks(_ entries: [[String: Any]]) -> [FableBook] {
        entries.compactMap { entry -> FableBook? in
            let book = entry["book"] as? [String: Any] ?? entry
            var found = FableBook()
            found.id = (book["id"] ?? entry["book_id"]).map { "\($0)" } ?? ""
            found.title = book["title"] as? String ?? ""
            if let authors = book["authors"] as? [Any] {
                found.author = authors.compactMap { ($0 as? [String: Any])?["name"] as? String ?? $0 as? String }
                    .joined(separator: ", ")
            }
            found.pages = number(book["page_count"]) ?? number(entry["page_count"]) ?? 0
            found.currentPage = number(entry["current_page"]) ?? number(book["current_page"])
            if found.currentPage == nil, found.pages > 0,
               let progress = double(entry["reading_progress"]) ?? double(book["reading_progress"]) {
                // A fraction (0.42) or a percent (42).
                let fraction = progress > 1 ? progress / 100 : progress
                found.currentPage = Int((fraction * Double(found.pages)).rounded())
            }
            found.added = (entry["created_at"] as? String ?? entry["added_at"] as? String).flatMap(isoDate)
            return found.title.isEmpty ? nil : found
        }
    }

    private static func number(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? Double { return Int(value) }
        if let value = value as? String { return Int(value) }
        return nil
    }

    private static func double(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? Int { return Double(value) }
        if let value = value as? String { return Double(value) }
        return nil
    }

    private static func isoDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text) ?? day(text)
    }

    /// Brings the card up to date from the reader's Fable lists: a new book on Currently
    /// Reading starts a new record, and finished books fill the history.
    static func fable(_ card: LibraryCard) async throws -> LibraryCard {
        if let account = card.fableAccount { return try await FableAccountAPI.update(card, account: account) }
        var updated = card
        if !card.fableReading.isEmpty {
            let reading = try await fableList(card.fableReading)
            guard let current = reading.first else {
                throw PassFeedError.nothingFound("a book on your Currently Reading list")
            }
            if current.title != card.title {
                updated.startBook(title: current.title, author: current.author, pages: current.pages,
                                  now: current.added ?? .now)
            } else if updated.totalPages == 0 {
                updated.totalPages = current.pages
            }
            if let page = current.currentPage, page != updated.pagesRead {
                updated.pagesRead = page
                updated.logProgress()
            }
        }
        if !card.fableFinished.isEmpty {
            let finished = try await fableList(card.fableFinished)
            let known = Dictionary(card.history.map { ($0.text, $0) }, uniquingKeysWith: { a, _ in a })
            updated.history = finished.filter { $0.title != updated.title }.prefix(12).map { book in
                known[book.title] ?? LibraryCard.Entry(date: book.added ?? .now, text: book.title)
            }
        }
        return updated
    }

    // MARK: Goodreads

    /// The number in a Goodreads profile link ("goodreads.com/user/show/12345-alex"), or
    /// the number itself.
    static func goodreadsID(_ input: String) -> String? {
        if let range = input.range(of: #"/(user/show|review/list|user/updates_rss|review/list_rss)/\d+"#, options: .regularExpression) {
            return String(input[range]).filter(\.isNumber)
        }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.allSatisfy(\.isNumber) ? trimmed : nil
    }

    /// Brings the card up to date from a public Goodreads profile: Currently Reading for the
    /// book now, Read for the finished ones, and status updates ("on page 212 of 480") for
    /// the page.
    static func goodreads(_ card: LibraryCard) async throws -> LibraryCard {
        guard let id = goodreadsID(card.goodreadsUser) else { throw PassFeedError.badName }
        func shelf(_ name: String) async throws -> [[String: String]] {
            guard let url = URL(string: "https://www.goodreads.com/review/list_rss/\(id)?shelf=\(name)&per_page=50") else { return [] }
            return RSSItems.parse(try await fetch(url))
        }
        let reading = try await shelf("currently-reading")
        let read = try await shelf("read")
        guard !reading.isEmpty || !read.isEmpty else {
            throw PassFeedError.nothingFound("any books on that profile (is it public?)")
        }
        var updated = card
        updated.goodreadsUser = id
        if let current = reading.first, let title = current["title"], !title.isEmpty {
            let pages = Int(current["num_pages"] ?? "") ?? 0
            if title != card.title {
                updated.startBook(title: title, author: current["author_name"] ?? "", pages: pages,
                                  now: rfc822(current["user_date_added"]) ?? .now)
            } else if updated.totalPages == 0 {
                updated.totalPages = pages
            }
            // The latest status update for this book.
            if let url = URL(string: "https://www.goodreads.com/user/updates_rss/\(id)"),
               let data = try? await fetch(url) {
                for item in RSSItems.parse(data) {
                    let text = (item["title"] ?? "") + " " + (item["description"] ?? "")
                    guard text.localizedCaseInsensitiveContains(title.prefix(30)) else { continue }
                    if let match = firstMatch(#"on page \d+ of \d+"#, in: text) {
                        let numbers = match.split(separator: " ").compactMap { Int($0) }
                        if numbers.count == 2 {
                            updated.pagesRead = numbers[0]
                            if numbers[1] > 0 { updated.totalPages = numbers[1] }
                        }
                    } else if let match = firstMatch(#"\d+% done"#, in: text), let percent = Int(match.filter(\.isNumber)),
                              updated.totalPages > 0 {
                        updated.pagesRead = updated.totalPages * percent / 100
                    } else {
                        continue
                    }
                    if updated.pagesRead != card.pagesRead || title != card.title { updated.logProgress() }
                    break
                }
            }
        }
        let known = Dictionary(card.history.map { ($0.text, $0) }, uniquingKeysWith: { a, _ in a })
        let finished = read.compactMap { item -> LibraryCard.Entry? in
            guard let title = item["title"], !title.isEmpty, title != updated.title else { return nil }
            return known[title] ?? LibraryCard.Entry(date: rfc822(item["user_read_at"]) ?? rfc822(item["user_date_added"]) ?? .now,
                                                     text: title)
        }
        if !finished.isEmpty {
            updated.history = Array(finished.sorted { $0.date > $1.date }.prefix(12))
        }
        return updated
    }

    /// Whichever service the card is connected to.
    static func library(_ card: LibraryCard) async throws -> LibraryCard {
        switch card.source {
        case .fable: try await fable(card)
        case .goodreads: try await goodreads(card)
        case .none: card
        }
    }

    // MARK: Calendar

    /// The next flight in the calendar: an event in the next six months whose title or
    /// notes look like a flight ("Flight to Austin (AA 1234)", "UA 88 SFO → NRT", ...).
    static func nextFlight(passenger: String) async throws -> BoardingPass {
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw PassFeedError.calendarDenied }
        let end = Calendar.current.date(byAdding: .month, value: 6, to: .now) ?? .now
        let events = store.events(matching: store.predicateForEvents(withStart: .now, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }
        for event in events {
            let title = event.title ?? ""
            let location = event.location ?? ""
            let notes = event.notes ?? ""
            let text = [title, location, notes].joined(separator: "\n")
            let flightNumber = firstMatch(#"\b([A-Z]{2}|[A-Z]\d|\d[A-Z])\s?(\d{1,4})\b"#, in: title)
                ?? firstMatch(#"\b([A-Z]{2}|[A-Z]\d|\d[A-Z])\s?(\d{1,4})\b"#, in: notes)
            let looksLikeFlight = title.range(of: "flight|✈|vuelo|vol ", options: [.regularExpression, .caseInsensitive]) != nil
            guard looksLikeFlight || (flightNumber != nil && airports(in: text).count >= 2) else { continue }

            var pass = BoardingPass()
            pass.passenger = passenger
            pass.departure = event.startDate
            pass.countdownStart = .now
            pass.flight = flightNumber.map { $0.replacingOccurrences(of: " ", with: "") } ?? ""
            // Origin usually sits in the location ("Dallas DFW"), the destination in the title.
            let codes = airports(in: location) + airports(in: title) + airports(in: notes)
            var unique: [String] = []
            for code in codes where !unique.contains(code) { unique.append(code) }
            pass.from = unique.first ?? ""
            pass.to = unique.dropFirst().first ?? ""
            if let city = firstMatch(#"(?i)flight to ([^(\n]+)"#, in: title) {
                pass.toCity = city.replacingOccurrences(of: "Flight to ", with: "", options: .caseInsensitive)
                    .trimmingCharacters(in: .whitespaces)
            }
            pass.fromCity = location.replacingOccurrences(of: pass.from, with: "").trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            pass.seat = firstMatch(#"(?i)seat:?\s*\d{1,2}[A-K]"#, in: notes)
                .flatMap { firstMatch(#"\d{1,2}[A-Ka-k]"#, in: $0) }?.uppercased() ?? ""
            pass.gate = firstMatch(#"(?i)gate:?\s*[A-Z]?\d{1,3}[A-Z]?"#, in: notes)
                .flatMap { firstMatch(#"[A-Z]?\d{1,3}[A-Z]?$"#, in: $0) } ?? ""
            return pass
        }
        throw PassFeedError.nothingFound("a flight in your calendar for the next six months")
    }

    private static let notAirports: Set<String> = ["THE", "AND", "FOR", "YOU", "ARE", "PNR", "REF", "UTC", "GMT", "EST", "PST", "CST", "MST", "EDT", "PDT", "CDT", "MDT", "CET", "BST", "SEAT", "VIA", "NON", "TBD", "ETA", "ETD"]

    static func airports(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\b[A-Z]{3}\b"#) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
            .filter { !notAirports.contains($0) }
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        text.range(of: pattern, options: .regularExpression).map { String(text[$0]) }
    }
}
