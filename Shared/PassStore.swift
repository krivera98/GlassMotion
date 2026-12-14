import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// The last film logged, for the movie ticket.
struct MovieTicket: Codable, Equatable {
    var title = ""
    var year = ""
    var director = ""
    /// 0–5 in halves; nil when not rated.
    var rating: Double?
    var watched = Date()
    /// The review or film page, for the QR code.
    var link = ""
    var posterURL = ""
    var ticketNumber = ""
    /// Letterboxd username, when it comes from there.
    var letterboxdUser = ""
    /// The Jellyfin server and user, when it comes from there (optional so older saves load).
    var jellyfin: JellyfinAccount?

    var stars: String {
        guard let rating else { return "" }
        let full = Int(rating)
        return String(repeating: "★", count: full) + (rating - Double(full) >= 0.5 ? "½" : "")
    }
}

struct JellyfinAccount: Codable, Equatable {
    var server = ""
    var serverName = ""
    var userID = ""
    var userName = ""
}

/// A signed-in Fable account (the tokens are in the Keychain).
struct FableAccount: Codable, Equatable {
    var email = ""
    var userID = ""
}

/// A reading record: the book being read now, how far along it is and when it should be
/// finished, and the books finished before it.
struct LibraryCard: Codable, Equatable {
    struct Entry: Codable, Equatable, Identifiable {
        var id = UUID()
        var date = Date()
        var text = ""
    }

    /// A page reached on a day, to work out how fast the book is going.
    struct ProgressPoint: Codable, Equatable {
        var date = Date()
        var page = 0
    }

    var title = ""
    var author = ""
    /// The reader's name.
    var borrower = ""
    /// The reader's own goal for finishing, used until there is a reading pace to go by.
    var dueDate = Calendar.current.date(byAdding: .day, value: 21, to: .now) ?? .now
    /// Books finished, newest first.
    var history: [Entry] = []
    var goodreadsUser = ""
    /// Where the books come from.
    var source: ReadingSource = .none
    var pagesRead = 0
    var totalPages = 0
    var started = Date()
    var progressLog: [ProgressPoint] = []
    /// Share links of the reader's public Fable lists.
    var fableReading = ""
    var fableFinished = ""
    /// Signed in to Fable instead of sharing list links.
    var fableAccount: FableAccount?
    /// Fable's id for the book being read, to send progress back.
    var fableBookID = ""

    init() {}

    /// Pages a day: from the pages logged over time, or since starting the book.
    var pace: Double? {
        let points = progressLog.sorted { $0.date < $1.date }
        if let first = points.first, let last = points.last, last.page > first.page {
            let days = last.date.timeIntervalSince(first.date) / 86400
            if days >= 0.75 { return Double(last.page - first.page) / days }
        }
        let days = Date.now.timeIntervalSince(started) / 86400
        if pagesRead > 0, days >= 1 { return Double(pagesRead) / days }
        return nil
    }

    /// When the book should be finished at the current pace, or the reader's goal.
    func finishDate(now: Date = .now) -> Date {
        if let pace, pace > 0, totalPages > pagesRead {
            return now.addingTimeInterval(Double(totalPages - pagesRead) / pace * 86400)
        }
        return dueDate
    }

    func daysLeft(now: Date = .now) -> Int {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: finishDate(now: now))).day ?? 0
        return max(0, days)
    }

    var percent: Int? {
        totalPages > 0 ? min(100, Int((Double(pagesRead) / Double(totalPages) * 100).rounded())) : nil
    }

    /// "p. 212 of 480 · 9 days left"
    func progressText(now: Date = .now) -> String {
        var parts: [String] = []
        if totalPages > 0 { parts.append("p. \(pagesRead) of \(totalPages)") }
        let days = daysLeft(now: now)
        parts.append(days == 0 ? "finish today" : days == 1 ? "1 day left" : "\(days) days left")
        return parts.joined(separator: " · ")
    }

    /// Saves where the reader is now, for the pace.
    mutating func logProgress(on date: Date = .now) {
        let calendar = Calendar.current
        progressLog.removeAll { calendar.isDate($0.date, inSameDayAs: date) }
        progressLog.append(ProgressPoint(date: date, page: pagesRead))
        progressLog = Array(progressLog.sorted { $0.date < $1.date }.suffix(30))
    }

    /// A new book: the one being read goes to the finished list.
    mutating func startBook(title newTitle: String, author newAuthor: String, pages: Int, now: Date = .now) {
        if !title.isEmpty, !history.contains(where: { $0.text == title }) {
            history.insert(Entry(date: now, text: title), at: 0)
        }
        title = newTitle
        author = newAuthor
        totalPages = pages
        pagesRead = 0
        started = now
        progressLog = []
    }

    private enum CodingKeys: String, CodingKey {
        case title, author, borrower, dueDate, history, goodreadsUser, source, pagesRead, totalPages, started, progressLog,
             fableReading, fableFinished, fableAccount, fableBookID
    }

    // Cards saved by older versions lack the newer fields.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        borrower = try c.decodeIfPresent(String.self, forKey: .borrower) ?? ""
        dueDate = try c.decodeIfPresent(Date.self, forKey: .dueDate) ?? dueDate
        history = try c.decodeIfPresent([Entry].self, forKey: .history) ?? []
        goodreadsUser = try c.decodeIfPresent(String.self, forKey: .goodreadsUser) ?? ""
        pagesRead = try c.decodeIfPresent(Int.self, forKey: .pagesRead) ?? 0
        totalPages = try c.decodeIfPresent(Int.self, forKey: .totalPages) ?? 0
        started = try c.decodeIfPresent(Date.self, forKey: .started) ?? .now
        progressLog = try c.decodeIfPresent([ProgressPoint].self, forKey: .progressLog) ?? []
        fableReading = try c.decodeIfPresent(String.self, forKey: .fableReading) ?? ""
        fableFinished = try c.decodeIfPresent(String.self, forKey: .fableFinished) ?? ""
        fableAccount = try c.decodeIfPresent(FableAccount.self, forKey: .fableAccount)
        fableBookID = try c.decodeIfPresent(String.self, forKey: .fableBookID) ?? ""
        source = try c.decodeIfPresent(ReadingSource.self, forKey: .source)
            ?? (!fableReading.isEmpty || !fableFinished.isEmpty ? .fable : !goodreadsUser.isEmpty ? .goodreads : .none)
    }
}

enum ReadingSource: String, Codable, CaseIterable, Identifiable {
    case fable, goodreads, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fable: "Fable"
        case .goodreads: "Goodreads"
        case .none: "Type It In"
        }
    }
}

extension LibraryCard {
    var isConnected: Bool {
        switch source {
        case .fable: fableAccount != nil || !fableReading.isEmpty || !fableFinished.isEmpty
        case .goodreads: !goodreadsUser.isEmpty
        case .none: false
        }
    }
    var isEmpty: Bool { title.isEmpty && history.isEmpty }
}

extension MovieTicket {
    var isEmpty: Bool { title.isEmpty }
}

extension BoardingPass {
    var isEmpty: Bool { flight.isEmpty && from.isEmpty && to.isEmpty }
}

struct BoardingPass: Codable, Equatable {
    var passenger = ""
    var airline = ""
    var flight = ""
    var from = ""
    var fromCity = ""
    var to = ""
    var toCity = ""
    var departure = Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now
    var gate = ""
    var seat = ""
    var group = ""
    var travelClass = ""
    var confirmation = ""
    var countdownStart = Date()

    init() {}

    var boarding: Date { departure.addingTimeInterval(-40 * 60) }

    func progress(at date: Date) -> Double {
        let total = departure.timeIntervalSince(countdownStart)
        guard total > 0 else { return 1 }
        return min(1, max(0, date.timeIntervalSince(countdownStart) / total))
    }

    private enum CodingKeys: String, CodingKey {
        case passenger, airline, flight, from, fromCity, to, toCity, departure, gate, seat, group, travelClass,
             confirmation, countdownStart
    }

    // Passes saved by older versions lack the newer fields.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String { try c.decodeIfPresent(String.self, forKey: key) ?? "" }
        passenger = try text(.passenger)
        airline = try text(.airline)
        flight = try text(.flight)
        from = try text(.from)
        fromCity = try text(.fromCity)
        to = try text(.to)
        toCity = try text(.toCity)
        departure = try c.decodeIfPresent(Date.self, forKey: .departure) ?? departure
        gate = try text(.gate)
        seat = try text(.seat)
        group = try text(.group)
        travelClass = try text(.travelClass)
        confirmation = try text(.confirmation)
        countdownStart = try c.decodeIfPresent(Date.self, forKey: .countdownStart) ?? .now
    }
}

struct SavedPasses: Codable, Equatable {
    var movie = MovieTicket()
    var library = LibraryCard()
    var flight = BoardingPass()
    // Optional so passes saved before styles existed still load.
    var movieLook: PassStyle?
    var libraryLook: PassStyle?
    var flightLook: PassStyle?

    var movieStyle: PassStyle {
        get { movieLook ?? .movie }
        set { movieLook = newValue }
    }
    var libraryStyle: PassStyle {
        get { libraryLook ?? .library }
        set { libraryLook = newValue }
    }
    var flightStyle: PassStyle {
        get { flightLook ?? .flight }
        set { flightLook = newValue }
    }
}

/// Passes live in the App Group container next to the media, so the widget can draw them.
enum PassStore {
    private static var folder: URL? {
        guard let root = MediaStore.groupContainerURL else { return nil }
        let url = root.appendingPathComponent("Passes", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func load() -> SavedPasses {
        guard let url = folder?.appendingPathComponent("passes.json"),
              let data = try? Data(contentsOf: url),
              let passes = try? JSONDecoder().decode(SavedPasses.self, from: data) else { return SavedPasses() }
        return passes
    }

    static func save(_ passes: SavedPasses) {
        guard let url = folder?.appendingPathComponent("passes.json"),
              let data = try? JSONEncoder().encode(passes) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static var posterURL: URL? { folder?.appendingPathComponent("poster.jpg") }

    /// The poster is drawn at most about 150 x 225 points, on the large ticket.
    static let posterMaxPixels = 900

    static func poster() -> UIImage? {
        posterURL.flatMap { ImageLoading.decode($0, maxPixelSide: posterMaxPixels) }
    }

    static func savePoster(_ image: UIImage?) {
        guard let url = posterURL else { return }
        // Saved no bigger than it's drawn: a photo from the library can be 12 megapixels.
        if let data = image.map(shrunk)?.jpegData(compressionQuality: 0.85) {
            try? data.write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

private func shrunk(_ image: UIImage) -> UIImage {
    let long = max(image.size.width, image.size.height) * image.scale
    let limit = CGFloat(PassStore.posterMaxPixels)
    guard long > limit else { return image }
    let k = limit / long
    let size = CGSize(width: (image.size.width * image.scale * k).rounded(), height: (image.size.height * image.scale * k).rounded())
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
        image.draw(in: CGRect(origin: .zero, size: size))
    }
}

/// QR codes and barcodes for the stubs.
enum PassCodes {
    static func qrCode(_ text: String) -> UIImage? {
        guard !text.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    /// Bar widths (1–3) for a barcode-looking stripe, the same every time for the same text.
    static func bars(for text: String, count: Int = 46) -> [Int] {
        var state: UInt64 = 1469598103934665603
        for byte in text.utf8 { state = (state ^ UInt64(byte)) &* 1099511628211 }
        return (0..<count).map { _ in
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return Int(state % 3) + 1
        }
    }
}
