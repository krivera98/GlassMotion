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

    var stars: String {
        guard let rating else { return "" }
        let full = Int(rating)
        return String(repeating: "★", count: full) + (rating - Double(full) >= 0.5 ? "½" : "")
    }
}

/// The book being read, and the ones before it, for the library card.
struct LibraryCard: Codable, Equatable {
    struct Entry: Codable, Equatable, Identifiable {
        var id = UUID()
        var date = Date()
        var text = ""
    }

    var title = ""
    var author = ""
    var borrower = ""
    var dueDate = Calendar.current.date(byAdding: .day, value: 21, to: .now) ?? .now
    /// Earlier reads: when, and which book.
    var history: [Entry] = []
    /// Goodreads user id, when it comes from there.
    var goodreadsUser = ""
}

/// The next flight, for the boarding pass.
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
    /// When the countdown started: the plane leaves the origin then and lands on the
    /// destination at departure.
    var countdownStart = Date()

    var boarding: Date { departure.addingTimeInterval(-40 * 60) }

    func progress(at date: Date) -> Double {
        let total = departure.timeIntervalSince(countdownStart)
        guard total > 0 else { return 1 }
        return min(1, max(0, date.timeIntervalSince(countdownStart) / total))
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

    static func poster() -> UIImage? {
        posterURL.flatMap { UIImage(contentsOfFile: $0.path) }
    }

    static func savePoster(_ image: UIImage?) {
        guard let url = posterURL else { return }
        if let data = image?.jpegData(compressionQuality: 0.85) {
            try? data.write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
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
