import Compression
import Foundation
import PDFKit
import SwiftUI
import UIKit
import Vision
import VisionKit

/// Fills a boarding pass from the real one: its barcode (the IATA "BCBP" code every
/// boarding pass carries), an Apple Wallet pass file, a screenshot or a PDF.
enum BoardingPassImport {
    /// What was read. Anything nil was not on the pass.
    struct Found {
        var passenger: String?
        var airline: String?
        var flight: String?
        var from: String?
        var fromCity: String?
        var to: String?
        var toCity: String?
        var day: DateComponents?
        var departure: Date?
        var boarding: Date?
        var gate: String?
        var seat: String?
        var group: String?
        var travelClass: String?
        var confirmation: String?

        var isEmpty: Bool { flight == nil && from == nil && to == nil && seat == nil && passenger == nil }

        /// Laid over what is already on the pass; the barcode fills the gaps the text left.
        mutating func merge(_ other: Found) {
            passenger = passenger ?? other.passenger
            airline = airline ?? other.airline
            flight = flight ?? other.flight
            from = from ?? other.from
            fromCity = fromCity ?? other.fromCity
            to = to ?? other.to
            toCity = toCity ?? other.toCity
            day = day ?? other.day
            departure = departure ?? other.departure
            boarding = boarding ?? other.boarding
            gate = gate ?? other.gate
            seat = seat ?? other.seat
            group = group ?? other.group
            travelClass = travelClass ?? other.travelClass
            confirmation = confirmation ?? other.confirmation
        }

        func apply(to pass: BoardingPass) -> BoardingPass {
            var pass = pass
            if let passenger { pass.passenger = passenger }
            if let airline { pass.airline = airline }
            if let flight { pass.flight = flight }
            if let from, from != pass.from { pass.from = from; pass.fromCity = fromCity ?? "" }
            if let fromCity { pass.fromCity = fromCity }
            if let to, to != pass.to { pass.to = to; pass.toCity = toCity ?? "" }
            if let toCity { pass.toCity = toCity }
            if let gate { pass.gate = gate }
            if let seat { pass.seat = seat }
            if let group { pass.group = group }
            if let travelClass { pass.travelClass = travelClass }
            if let confirmation { pass.confirmation = confirmation }
            if let departure {
                pass.departure = departure
            } else if let boarding {
                pass.departure = boarding.addingTimeInterval(40 * 60)
            } else if let day {
                // The barcode has the day but not the time: keep the time already set.
                let calendar = Calendar.current
                var parts = day
                let time = calendar.dateComponents([.hour, .minute], from: pass.departure)
                parts.hour = time.hour
                parts.minute = time.minute
                if let date = calendar.date(from: parts) { pass.departure = date }
            }
            if pass.countdownStart >= pass.departure { pass.countdownStart = .now }
            return pass
        }
    }

    enum ImportError: LocalizedError {
        case unreadable
        var errorDescription: String? {
            "Couldn't find boarding pass details in that. Try a clear screenshot that shows the barcode, or the Wallet pass."
        }
    }

    // MARK: Barcode (IATA Resolution 792)

    /// "M1DOE/JANE MS          EABC123 SFONRTUA 0837 123Y014A0042 100" and so on: fixed
    /// columns for name, booking code, airports, airline, flight, day of the year, cabin
    /// and seat. The barcode never has the time or the gate.
    static func parseBCBP(_ raw: String) -> Found? {
        let text = Array(raw)
        guard text.count >= 58, text[0] == "M" else { return nil }
        func field(_ start: Int, _ length: Int) -> String {
            String(text[start..<min(text.count, start + length)]).trimmingCharacters(in: .whitespaces)
        }
        var found = Found()
        let name = field(2, 20)
        if !name.isEmpty {
            let parts = name.split(separator: "/", maxSplits: 1).map(String.init)
            var given = parts.count > 1 ? parts[1] : ""
            for title in [" MR", " MRS", " MS", " MISS", " MSTR", " DR", " MX"] where given.hasSuffix(title) {
                given = String(given.dropLast(title.count))
            }
            let full = [given, parts.first ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            found.passenger = full.capitalized
        }
        let code = field(23, 7)
        if !code.isEmpty { found.confirmation = code }
        let from = field(30, 3), to = field(33, 3)
        if from.count == 3 { found.from = from }
        if to.count == 3 { found.to = to }
        let carrier = field(36, 3)
        let number = field(39, 5).trimmingCharacters(in: CharacterSet(charactersIn: "0"))
        if !carrier.isEmpty, !number.isEmpty { found.flight = carrier + number }
        if let julian = Int(field(44, 3)), (1...366).contains(julian) { found.day = dayOfYear(julian) }
        let cabin = field(47, 1)
        if !cabin.isEmpty { found.travelClass = className(cabin) }
        let seat = field(48, 4)
        if !seat.isEmpty {
            let digits = seat.prefix { $0.isNumber }
            let row = Int(digits).map(String.init) ?? String(digits)
            found.seat = row + seat.dropFirst(digits.count)
        }
        return found
    }

    /// The next time that day of the year comes round (boarding passes are for the
    /// coming days, so a day already past means next year).
    private static func dayOfYear(_ day: Int) -> DateComponents? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let year = calendar.component(.year, from: today)
        for candidate in [year, year + 1] {
            guard let start = calendar.date(from: DateComponents(year: candidate, month: 1, day: 1)),
                  let date = calendar.date(byAdding: .day, value: day - 1, to: start) else { continue }
            if date >= calendar.date(byAdding: .day, value: -2, to: today) ?? today {
                return calendar.dateComponents([.year, .month, .day], from: date)
            }
        }
        return nil
    }

    /// The cabin letter on the barcode, as the class printed on the pass.
    static func className(_ code: String) -> String {
        switch code.uppercased() {
        case "F", "A", "P": "First"
        case "J", "C", "D", "I", "Z", "R": "Business"
        case "W", "E": "Premium Economy"
        default: "Economy"
        }
    }

    // MARK: Apple Wallet (.pkpass)

    static func readWalletPass(_ data: Data) throws -> Found {
        guard let json = try? ZipReader.file(named: "pass.json", in: data),
              let pass = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else {
            throw ImportError.unreadable
        }
        var found = Found()
        if let organization = pass["organizationName"] as? String { found.airline = organization }
        if let relevant = pass["relevantDate"] as? String { found.departure = isoDate(relevant) }
        let style = pass["boardingPass"] as? [String: Any] ?? [:]
        var fields: [(key: String, label: String, value: String, date: Date?)] = []
        for group in ["headerFields", "primaryFields", "secondaryFields", "auxiliaryFields", "backFields"] {
            for field in style[group] as? [[String: Any]] ?? [] {
                let value: String
                if let text = field["value"] as? String { value = text } else if let number = field["value"] as? NSNumber {
                    value = number.stringValue
                } else { continue }
                let date = field["dateStyle"] != nil || field["timeStyle"] != nil ? isoDate(value) : nil
                fields.append(((field["key"] as? String ?? "").lowercased(),
                               (field["label"] as? String ?? "").lowercased(),
                               value.trimmingCharacters(in: .whitespacesAndNewlines), date))
            }
        }
        // Origin and destination are the first two primary fields: code as the value, city as the label.
        let primary = (style["primaryFields"] as? [[String: Any]] ?? []).compactMap { field -> (String, String)? in
            guard let value = field["value"] as? String else { return nil }
            return (value, field["label"] as? String ?? "")
        }
        if primary.count >= 2 {
            if primary[0].0.count == 3 { found.from = primary[0].0.uppercased(); found.fromCity = cleanCity(primary[0].1) }
            if primary[1].0.count == 3 { found.to = primary[1].0.uppercased(); found.toCity = cleanCity(primary[1].1) }
        }
        func value(_ words: [String], exclude: [String] = []) -> (String, Date?)? {
            fields.first { field in
                let name = field.key + " " + field.label
                return words.contains { name.contains($0) } && !exclude.contains { name.contains($0) }
            }.map { ($0.value, $0.date) }
        }
        if let gate = value(["gate"], exclude: ["close", "time"])?.0 { found.gate = gate }
        if let seat = value(["seat"])?.0 { found.seat = seat }
        if let group = value(["group", "zone", "boarding pos", "sequence"], exclude: ["time"])?.0 { found.group = group }
        if let cabin = value(["class", "cabin", "fare"])?.0 { found.travelClass = cabin.count == 1 ? className(cabin) : cabin.capitalized }
        if let flight = value(["flight"], exclude: ["time", "date"])?.0 { found.flight = flight.replacingOccurrences(of: " ", with: "") }
        if let passenger = value(["passenger", "name", "traveler", "traveller"])?.0 { found.passenger = passenger.capitalized }
        if let code = value(["confirmation", "record", "pnr", "booking"])?.0 { found.confirmation = code }
        if let departs = value(["depart"], exclude: ["gate", "terminal"]) {
            found.departure = departs.1 ?? found.departure
        }
        if let boards = value(["boarding"], exclude: ["group", "zone", "pos"])?.1 { found.boarding = boards }
        // The barcode fills in whatever the pass's fields left out.
        let barcodes = (pass["barcodes"] as? [[String: Any]] ?? []) + [pass["barcode"] as? [String: Any]].compactMap { $0 }
        if let message = barcodes.compactMap({ $0["message"] as? String }).first, let code = parseBCBP(message) {
            found.merge(code)
        }
        guard !found.isEmpty else { throw ImportError.unreadable }
        return found
    }

    private static func cleanCity(_ label: String) -> String? {
        let city = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let generic = ["from", "to", "origin", "destination", "depart", "arrive", "departure", "arrival"]
        return city.isEmpty || generic.contains(city.lowercased()) ? nil : city.capitalized
    }

    private static func isoDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds],
                                                       [.withFullDate, .withTime, .withColonSeparatorInTime, .withTimeZone]] {
            formatter.formatOptions = options
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    // MARK: Screenshots, photos and PDFs

    static func read(image: UIImage) async throws -> Found {
        guard let cgImage = image.cgImage ?? image.ciImage.flatMap({ CIContext().createCGImage($0, from: $0.extent) }) else {
            throw ImportError.unreadable
        }
        let barcodes = VNDetectBarcodesRequest()
        barcodes.symbologies = [.pdf417, .aztec, .qr, .dataMatrix]
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        try handler.perform([barcodes, text])

        let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        var found = readText(lines)
        if let code = (barcodes.results ?? []).compactMap(\.payloadStringValue).compactMap(parseBCBP).first {
            found.merge(code)
        }
        guard !found.isEmpty else { throw ImportError.unreadable }
        return found
    }

    static func read(pdf data: Data) async throws -> Found {
        guard let document = PDFDocument(data: data) else { throw ImportError.unreadable }
        var lastError: Error = ImportError.unreadable
        for index in 0..<min(document.pageCount, 3) {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale = 2400 / max(bounds.width, bounds.height)
            let image = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
            do {
                var found = try await read(image: image)
                if let text = page.string { found.merge(readText(text.components(separatedBy: .newlines))) }
                return found
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// The labeled values printed on a pass ("GATE B22", "Boarding 7:45 PM", "Zone 3").
    /// Values sit next to their label or on the line below it.
    static func readText(_ lines: [String]) -> Found {
        var found = Found()
        let clean = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        func after(_ label: String, _ value: String) -> String? {
            for (index, line) in clean.enumerated() {
                guard line.range(of: label, options: [.regularExpression, .caseInsensitive]) != nil else { continue }
                let sameLine = line.replacingOccurrences(of: label, with: " ", options: [.regularExpression, .caseInsensitive])
                if let match = sameLine.range(of: value, options: .regularExpression) { return String(sameLine[match]) }
                if index + 1 < clean.count, let match = clean[index + 1].range(of: "^" + value, options: .regularExpression) {
                    return String(clean[index + 1][match])
                }
            }
            return nil
        }
        found.gate = after(#"\bgate\b"#, #"\b[A-Z]?\d{1,3}[A-Z]?\b"#)
        found.seat = after(#"\bseat\b"#, #"\b\d{1,2}[A-K]\b"#)
        found.group = after(#"\b(group|zone|boarding group)\b"#, #"\b([A-Z]?\d{1,2}|[A-Z])\b"#)
        if let cabin = after(#"\b(class|cabin)\b"#, #"(?i)\b(first|business|premium economy|premium|economy|main cabin|coach|[A-Z])\b"#) {
            found.travelClass = cabin.count == 1 ? className(cabin) : cabin.capitalized
        } else {
            for line in clean {
                if let range = line.range(of: #"(?i)\b(first class|business class|premium economy|economy|main cabin)\b"#,
                                          options: .regularExpression) {
                    found.travelClass = String(line[range]).capitalized
                    break
                }
            }
        }
        found.confirmation = after(#"\b(confirmation|record locator|booking ref(erence)?|pnr)\b"#, #"\b[A-Z0-9]{6}\b"#)
        found.flight = after(#"\bflight\b"#, #"\b([A-Z]{2}|[A-Z]\d|\d[A-Z])\s?\d{1,4}\b"#)?.replacingOccurrences(of: " ", with: "")
        let time = #"\b\d{1,2}[:.]\d{2}\s?([AaPp]\.?[Mm]\.?)?"#
        found.boarding = after(#"\bboard(ing|s)?\b(?!.*(group|zone|pass))"#, time).flatMap(clock)
        found.departure = after(#"\b(depart(ure|s)?|dep)\b"#, time).flatMap(clock)
        return found
    }

    /// A printed time today (the day comes from the barcode when there is one).
    private static func clock(_ text: String) -> Date? {
        let normalized = text.replacingOccurrences(of: ".", with: ":").replacingOccurrences(of: " ", with: "")
            .uppercased().replacingOccurrences(of: "A:M:", with: "AM").replacingOccurrences(of: "P:M:", with: "PM")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["h:mma", "H:mm"] {
            formatter.dateFormat = format
            if let time = formatter.date(from: normalized) {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                return Calendar.current.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: .now)
            }
        }
        return nil
    }

    /// The day from the barcode with the printed time, when both were found.
    static func combine(_ found: Found) -> Found {
        var found = found
        let calendar = Calendar.current
        for key in [\Found.departure, \Found.boarding] {
            guard let day = found.day, let time = found[keyPath: key] else { continue }
            var parts = day
            let clock = calendar.dateComponents([.hour, .minute], from: time)
            parts.hour = clock.hour
            parts.minute = clock.minute
            found[keyPath: key] = calendar.date(from: parts)
        }
        return found
    }

    /// Reads any file the user picks.
    static func read(file url: URL) async throws -> Found {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        switch url.pathExtension.lowercased() {
        case "pkpass": return try readWalletPass(data)
        case "pdf": return combine(try await read(pdf: data))
        default:
            guard let image = UIImage(data: data) else { throw ImportError.unreadable }
            return combine(try await read(image: image))
        }
    }
}

/// Just enough ZIP to pull one file out of a Wallet pass.
enum ZipReader {
    static func file(named name: String, in data: Data) throws -> Data {
        let bytes = [UInt8](data)
        func u16(_ at: Int) -> Int { at + 1 < bytes.count ? Int(bytes[at]) | Int(bytes[at + 1]) << 8 : 0 }
        func u32(_ at: Int) -> Int { u16(at) | u16(at + 2) << 16 }
        // The end-of-central-directory record, near the end.
        var end = -1
        var index = bytes.count - 22
        while index >= max(0, bytes.count - 65_557) {
            if u32(index) == 0x0605_4b50 { end = index; break }
            index -= 1
        }
        guard end >= 0 else { throw BoardingPassImport.ImportError.unreadable }
        var entry = u32(end + 16)
        for _ in 0..<u16(end + 10) {
            guard u32(entry) == 0x0201_4b50 else { break }
            let method = u16(entry + 10)
            let compressed = u32(entry + 20)
            let size = u32(entry + 24)
            let nameLength = u16(entry + 28), extra = u16(entry + 30), comment = u16(entry + 32)
            let local = u32(entry + 42)
            let entryName = String(decoding: bytes[(entry + 46)..<min(bytes.count, entry + 46 + nameLength)], as: UTF8.self)
            if entryName == name {
                let start = local + 30 + u16(local + 26) + u16(local + 28)
                guard start + compressed <= bytes.count else { break }
                let body = Data(bytes[start..<(start + compressed)])
                if method == 0 { return body }
                guard method == 8 else { break }
                return try inflate(body, size: size)
            }
            entry += 46 + nameLength + extra + comment
        }
        throw BoardingPassImport.ImportError.unreadable
    }

    /// Raw deflate, which is what Compression's zlib setting reads.
    private static func inflate(_ data: Data, size: Int) throws -> Data {
        var output = Data(count: max(size, 1))
        let written = output.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { input in
                compression_decode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, size,
                                          input.bindMemory(to: UInt8.self).baseAddress!, data.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw BoardingPassImport.ImportError.unreadable }
        return output
    }
}

/// The camera, looking for the barcode on a boarding pass (paper, or the airline app on
/// another phone).
struct BoardingPassScanner: UIViewControllerRepresentable {
    let onFound: (BoardingPassImport.Found) -> Void

    static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.pdf417, .aztec, .qr, .dataMatrix])],
                                                qualityLevel: .accurate, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onFound: (BoardingPassImport.Found) -> Void
        private var done = false

        init(onFound: @escaping (BoardingPassImport.Found) -> Void) { self.onFound = onFound }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in allItems {
                if case .barcode(let code) = item, let text = code.payloadStringValue,
                   let found = BoardingPassImport.parseBCBP(text) {
                    done = true
                    scanner.stopScanning()
                    onFound(found)
                    return
                }
            }
        }
    }
}
