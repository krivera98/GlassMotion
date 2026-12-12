import Foundation
import ImageIO
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Shapes

/// The widget shapes a board is laid out for. Each keeps its own arrangement, because a
/// note that sits nicely on a square board would hang off a wide one.
enum BoardShape: String, Codable, CaseIterable, Identifiable {
    case small, medium, large, wide, tall

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .wide: "Extra Large (iPad)"
        case .tall: "Extra Large"
        }
    }

    var shortTitle: String {
        switch self {
        case .small: "S"
        case .medium: "M"
        case .large: "L"
        case .wide: "iPad XL"
        case .tall: "XL"
        }
    }

    /// The widget's size in points on a large iPhone; other phones differ a little, and
    /// everything is placed as a fraction of the board, so it still fits.
    var canvas: CGSize {
        switch self {
        case .small: CGSize(width: 170, height: 170)
        case .medium: CGSize(width: 364, height: 170)
        case .large: CGSize(width: 364, height: 382)
        case .wide: CGSize(width: 715, height: 330)
        // iOS 27's extra large widget on iPhone: four columns by six rows, a whole page.
        case .tall: CGSize(width: 364, height: 594)
        }
    }

    /// The shape for a widget of this size.
    static func matching(_ size: CGSize) -> BoardShape {
        let aspect = size.width / max(size.height, 1)
        if aspect > 1.6 { return size.width > 520 ? .wide : .medium }
        if aspect < 0.8 { return .tall }
        return min(size.width, size.height) < 250 ? .small : .large
    }
}

// MARK: - Items

/// Paper colors for sticky notes.
enum NotePaper: String, Codable, CaseIterable, Identifiable {
    case yellow, pink, blue, mint, orange, lilac, white, kraft

    var id: String { rawValue }

    var title: String { rawValue == "kraft" ? "Kraft" : rawValue.capitalized }

    var color: Color {
        switch self {
        case .yellow: Color(red: 1, green: 0.93, blue: 0.55)
        case .pink: Color(red: 1, green: 0.78, blue: 0.84)
        case .blue: Color(red: 0.73, green: 0.87, blue: 1)
        case .mint: Color(red: 0.75, green: 0.95, blue: 0.82)
        case .orange: Color(red: 1, green: 0.8, blue: 0.55)
        case .lilac: Color(red: 0.86, green: 0.8, blue: 1)
        case .white: Color(red: 0.99, green: 0.985, blue: 0.97)
        case .kraft: Color(red: 0.8, green: 0.68, blue: 0.5)
        }
    }

    var ink: Color { Color(red: 0.12, green: 0.12, blue: 0.2) }
}

/// Handwriting and type for notes and cards.
enum NoteHand: String, Codable, CaseIterable, Identifiable {
    case marker, handwritten, script, brush, typewriter, serif, sans

    var id: String { rawValue }

    var title: String {
        switch self {
        case .marker: "Felt Pen"
        case .handwritten: "Handwritten"
        case .script: "Script"
        case .brush: "Brush"
        case .typewriter: "Typewriter"
        case .serif: "Serif"
        case .sans: "Rounded"
        }
    }

    var passFont: PassFont {
        switch self {
        case .marker: .marker
        case .handwritten: .handwritten
        case .script: .script
        case .brush: .brush
        case .typewriter: .oldTypewriter
        case .serif: .didot
        case .sans: .rounded
        }
    }

    func font(_ size: CGFloat) -> Font { passFont.font(size) }

    /// The handwriting closest to a font chosen in Edit Widget.
    init?(_ theme: ThemeFont) {
        switch theme {
        case .original: return nil
        case .rounded: self = .sans
        case .serif: self = .serif
        case .typewriter: self = .typewriter
        case .handwritten: self = .handwritten
        case .wide: self = .sans
        }
    }
}

/// Real paper for notes and drawings, photographed (see mockups/): each comes with its own
/// pin or tape, so nothing else holds it up.
enum PaperTemplate: String, Codable, CaseIterable, Identifiable {
    case sticky, card, kraft, index, strip

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sticky: "Taped Sticky Note"
        case .card: "Pinned Card"
        case .kraft: "Kraft Paper"
        case .index: "Index Card"
        case .strip: "Torn Strip"
        }
    }

    var imageName: String { "paper-\(rawValue).png" }

    /// Width on a large widget.
    var width: CGFloat {
        switch self {
        case .sticky: 92
        case .card: 94
        case .kraft: 98
        case .index: 128
        case .strip: 134
        }
    }

    /// Where writing goes, as fractions of the picture, clear of the pin or tape.
    var textArea: CGRect {
        switch self {
        case .sticky: CGRect(x: 0.1, y: 0.24, width: 0.8, height: 0.6)
        case .card: CGRect(x: 0.1, y: 0.14, width: 0.78, height: 0.74)
        case .kraft: CGRect(x: 0.14, y: 0.2, width: 0.72, height: 0.66)
        case .index: CGRect(x: 0.11, y: 0.24, width: 0.8, height: 0.66)
        case .strip: CGRect(x: 0.07, y: 0.32, width: 0.86, height: 0.52)
        }
    }

    var ink: Color {
        self == .kraft ? Color(red: 0.2, green: 0.12, blue: 0.06) : Color(red: 0.12, green: 0.12, blue: 0.2)
    }

    /// Width / height of the picture.
    var aspect: CGFloat {
        guard let image = UIImage(named: imageName), image.size.height > 0 else { return 1 }
        return image.size.width / image.size.height
    }
}

/// What holds an item to the board.
enum BoardAttachment: String, Codable, CaseIterable, Identifiable {
    case pin, tack, tape, clip, none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pin: "Push Pin"
        case .tack: "Gold Tack"
        case .tape: "Tape"
        case .clip: "Binder Clip"
        case .none: "Nothing"
        }
    }
}

struct BoardItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case instant, print, strip, note, drawing, card, swatch, ticket, decoration

        var id: String { rawValue }

        var title: String {
            switch self {
            case .instant: "Instant Photo"
            case .print: "Photo Print"
            case .strip: "Photo Booth Strip"
            case .note: "Sticky Note"
            case .drawing: "Drawing"
            case .card: "Card"
            case .swatch: "Paint Chip"
            case .ticket: "Ticket Stub"
            case .decoration: "Decoration"
            }
        }

        var symbol: String {
            switch self {
            case .instant: "photo"
            case .print: "photo.on.rectangle"
            case .strip: "rectangle.split.1x2"
            case .note: "note.text"
            case .drawing: "scribble.variable"
            case .card: "text.quote"
            case .swatch: "paintpalette"
            case .ticket: "ticket"
            case .decoration: "sparkles"
            }
        }

        var takesPhotos: Bool { self == .instant || self == .print || self == .strip }
        var takesText: Bool { self == .note || self == .card || self == .swatch || self == .ticket || self == .instant }

        var defaultAttachment: BoardAttachment {
            switch self {
            case .instant: .tape
            case .print: .pin
            case .strip: .tack
            case .note: .none
            case .drawing: .tape
            case .card: .tack
            case .swatch: .tack
            case .ticket: .pin
            case .decoration: .none
            }
        }
    }

    var id = UUID()
    var kind: Kind
    /// Photo file names in the board's folder: one for prints, up to four for a strip.
    var photos: [String] = []
    /// Which photo shows; tapping a print on top of the pile moves to the next.
    var shown = 0
    /// Note text, a card's words, a paint chip's name, a ticket's lines, a photo's caption.
    var text = ""
    var paper: NotePaper = .yellow
    var hand: NoteHand = .marker
    /// Each line of a note is a box to tick in the widget.
    var checklist = false
    /// Lines ticked off.
    var done: [Int] = []
    var attachment: BoardAttachment = .none
    /// The decoration's name in the catalogue (see BoardDecorations).
    var decoration = ""
    /// Black and white, like a photo booth.
    var mono = false
    /// Standing up rather than across, for prints.
    var portrait = false
    /// A paint chip's color, as red, green, blue.
    var rgb: [Double] = [0.55, 0.68, 0.84]
    /// Ruled lines on a card.
    var lined = false
    /// A real paper for a note or drawing (PaperTemplate); nil for plain colored paper.
    var style: String?

    var template: PaperTemplate? {
        guard kind == .note || kind == .drawing else { return nil }
        return style.flatMap(PaperTemplate.init)
    }

    init(kind: Kind) {
        self.kind = kind
        attachment = kind.defaultAttachment
    }

    var lines: [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    var swatchColor: Color {
        Color(red: rgb[safe: 0] ?? 0.5, green: rgb[safe: 1] ?? 0.5, blue: rgb[safe: 2] ?? 0.5)
    }

    /// The item's size on a large widget, before its own scale.
    var baseSize: CGSize {
        if let template {
            return CGSize(width: template.width, height: template.width / template.aspect)
        }
        return switch kind {
        case .instant: CGSize(width: 92, height: 92 * 1.145)
        case .print: portrait ? CGSize(width: 84, height: 84 * 1.303) : CGSize(width: 120, height: 120 * 0.697)
        case .strip: BoardItem.stripSize(width: 44, count: max(photos.count, 1))
        case .note: CGSize(width: 86, height: 86)
        case .drawing: CGSize(width: 96, height: 96)
        case .card: CGSize(width: 124, height: 82)
        case .swatch: CGSize(width: 62, height: 92)
        case .ticket: CGSize(width: 118, height: 50)
        case .decoration: BoardDecorations.size(of: decoration)
        }
    }

    /// A photo booth strip: frames stacked with thin gaps and a deeper margin at the foot.
    static func stripSize(width: CGFloat, count: Int) -> CGSize {
        let layout = stripCells(width: width, count: count)
        return CGSize(width: width, height: (layout.last?.maxY ?? 0) + width * 0.2)
    }

    static func stripCells(width: CGFloat, count: Int) -> [CGRect] {
        let n = max(1, min(count, 4))
        let rows = max(n, 3)
        let side = width * 0.07
        let cell = CGSize(width: width - side * 2, height: (width - side * 2) * 0.82)
        return (0..<rows).map { row in
            CGRect(x: side, y: side + CGFloat(row) * (cell.height + side * 0.8), width: cell.width, height: cell.height)
        }
    }

    /// Where writing goes on the note, in its own coordinates.
    func writingArea(in size: CGSize) -> CGRect {
        if let area = template?.textArea {
            return CGRect(x: area.minX * size.width, y: area.minY * size.height,
                          width: area.width * size.width, height: area.height * size.height)
        }
        return CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.1, dy: size.height * 0.1)
    }

    /// Where each line of a checklist sits on the note, in the note's own coordinates.
    func noteRows(in size: CGSize) -> [CGRect] {
        let count = max(lines.count, 1)
        let area = writingArea(in: size)
        let rowHeight = area.height / CGFloat(max(count, 4))
        return (0..<count).map { row in
            CGRect(x: area.minX, y: area.minY + rowHeight * CGFloat(row), width: area.width, height: rowHeight)
        }
    }
}

/// Where an item sits on one shape of board: its center as a fraction of the board, its
/// tilt, its size and how high in the pile it is.
struct BoardPlacement: Codable, Equatable {
    var x: Double
    var y: Double
    var angle: Double
    var scale: Double = 1
    var z: Int
}

// MARK: - Boards

enum BoardSurface: String, Codable, CaseIterable, Identifiable {
    case cork, darkCork, linen, felt

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cork: "Cork"
        case .darkCork: "Dark Cork"
        case .linen: "Linen"
        case .felt: "Grey Felt"
        }
    }
}

enum BoardFrame: String, Codable, CaseIterable, Identifiable {
    case natural, oak, walnut, white, black, none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .natural: "Natural Cork Board"
        case .oak: "Light Oak"
        case .walnut: "Walnut"
        case .white: "White"
        case .black: "Black"
        case .none: "No Frame"
        }
    }

    /// Light and dark of the wood or paint.
    var colors: (Color, Color) {
        switch self {
        case .oak, .natural: (Color(red: 0.86, green: 0.72, blue: 0.53), Color(red: 0.7, green: 0.53, blue: 0.34))
        case .walnut: (Color(red: 0.55, green: 0.37, blue: 0.23), Color(red: 0.36, green: 0.22, blue: 0.13))
        case .white: (Color(red: 0.97, green: 0.96, blue: 0.94), Color(red: 0.86, green: 0.85, blue: 0.83))
        case .black: (Color(red: 0.22, green: 0.21, blue: 0.21), Color(red: 0.08, green: 0.08, blue: 0.08))
        case .none: (.clear, .clear)
        }
    }
}

struct Board: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "My Board"
    var surface: BoardSurface = .cork
    var frame: BoardFrame = .natural
    var items: [BoardItem] = []
    /// For each shape, where each item sits, by item id.
    var layouts: [String: [String: BoardPlacement]] = [:]
    /// What the widget is in the middle of: a menu open, something picked, something moving.
    var interaction: BoardInteraction?

    func item(_ id: UUID) -> BoardItem? { items.first { $0.id == id } }

    func placement(of item: BoardItem, on shape: BoardShape) -> BoardPlacement {
        layouts[shape.rawValue]?[item.id.uuidString] ?? autoPlacement(of: item, on: shape)
    }

    mutating func setPlacement(_ placement: BoardPlacement, of id: UUID, on shape: BoardShape) {
        layouts[shape.rawValue, default: [:]][id.uuidString] = placement
    }

    /// Items from the bottom of the pile to the top.
    func stacked(on shape: BoardShape) -> [(item: BoardItem, placement: BoardPlacement)] {
        items.map { ($0, placement(of: $0, on: shape)) }
            .enumerated()
            .sorted { ($0.element.1.z, $0.offset) < ($1.element.1.z, $1.offset) }
            .map(\.element)
    }

    var topZ: Int { layouts.values.flatMap(\.values).map(\.z).max() ?? items.count }

    mutating func bringToFront(_ id: UUID, on shape: BoardShape) {
        guard let item = item(id) else { return }
        var placement = placement(of: item, on: shape)
        let top = stacked(on: shape).last?.placement.z ?? 0
        placement.z = top + 1
        setPlacement(placement, of: id, on: shape)
    }

    mutating func sendToBack(_ id: UUID, on shape: BoardShape) {
        guard let item = item(id) else { return }
        var placement = placement(of: item, on: shape)
        let bottom = stacked(on: shape).first?.placement.z ?? 0
        placement.z = bottom - 1
        setPlacement(placement, of: id, on: shape)
    }

    /// Adds an item to every shape, on top, somewhere it doesn't cover much.
    mutating func add(_ item: BoardItem) {
        items.append(item)
        for shape in BoardShape.allCases {
            var placement = freeSpot(for: item, on: shape)
            placement.z = (stacked(on: shape).map(\.placement.z).max() ?? 0) + 1
            setPlacement(placement, of: item.id, on: shape)
        }
    }

    mutating func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        for key in layouts.keys { layouts[key]?[id.uuidString] = nil }
    }

    /// Lays every item out again for one shape: photos and notes in loose rows, decorations
    /// scattered over the top.
    mutating func arrange(_ shape: BoardShape, seed: UInt64 = 1) {
        layouts[shape.rawValue] = [:]
        var random = SeededRandom(seed &* 31 &+ 7)
        let paper = items.filter { $0.kind != .decoration }
        let decor = items.filter { $0.kind == .decoration }
        let aspect = shape.canvas.width / shape.canvas.height
        let columns = max(1, Int((sqrt(Double(paper.count) * Double(aspect))).rounded()))
        let rows = max(1, Int(ceil(Double(paper.count) / Double(columns))))
        for (index, item) in paper.enumerated() {
            let column = index % columns, row = index / columns
            let x = (Double(column) + 0.5) / Double(columns) + Double(random.next(-0.06...0.06))
            let y = (Double(row) + 0.5) / Double(rows) + Double(random.next(-0.05...0.05))
            let angle = Double(random.next(-7...7))
            setPlacement(BoardPlacement(x: x.clamped(0.12, 0.88), y: y.clamped(0.14, 0.86), angle: angle,
                                        scale: fitScale(item, on: shape, columns: columns, rows: rows),
                                        z: index), of: item.id, on: shape)
        }
        for (index, item) in decor.enumerated() {
            setPlacement(BoardPlacement(x: Double(random.next(0.1...0.9)), y: Double(random.next(0.1...0.9)),
                                        angle: Double(random.next(-20...20)), scale: 1,
                                        z: paper.count + index), of: item.id, on: shape)
        }
    }

    /// Shrinks items that would be too big for their share of a crowded board.
    private func fitScale(_ item: BoardItem, on shape: BoardShape, columns: Int, rows: Int) -> Double {
        let unit = BoardGeometry.unit(for: shape.canvas)
        let size = item.baseSize
        let cell = CGSize(width: shape.canvas.width / CGFloat(columns), height: shape.canvas.height / CGFloat(rows))
        let fit = min(cell.width * 1.25 / (size.width * unit), cell.height * 1.25 / (size.height * unit))
        return Double(min(1, max(0.55, fit)))
    }

    /// Where a new item would go: the spot that overlaps the least with what's there.
    private func freeSpot(for item: BoardItem, on shape: BoardShape) -> BoardPlacement {
        var random = SeededRandom(UInt64(abs(item.id.hashValue % 100_000)) &+ UInt64(shape.canvas.width))
        let others = stacked(on: shape).filter { $0.item.id != item.id }
        let unit = BoardGeometry.unit(for: shape.canvas)
        let half = CGSize(width: item.baseSize.width * unit / shape.canvas.width / 2,
                          height: item.baseSize.height * unit / shape.canvas.height / 2)
        var best = (x: 0.5, y: 0.5, cost: Double.infinity)
        for _ in 0..<40 {
            let x = Double(random.next(min(0.5, half.width + 0.04)...max(0.5, 1 - half.width - 0.04)))
            let y = Double(random.next(min(0.5, half.height + 0.04)...max(0.5, 1 - half.height - 0.04)))
            var cost = 0.0
            for other in others {
                let o = other.item.baseSize
                let ow = Double(o.width * unit / shape.canvas.width / 2) * other.placement.scale
                let oh = Double(o.height * unit / shape.canvas.height / 2) * other.placement.scale
                let dx = max(0, min(x + half.width, other.placement.x + ow) - max(x - half.width, other.placement.x - ow))
                let dy = max(0, min(y + half.height, other.placement.y + oh) - max(y - half.height, other.placement.y - oh))
                cost += dx * dy
            }
            if cost < best.cost { best = (x, y, cost) }
        }
        let angle = item.kind == .decoration ? Double(random.next(-20...20)) : Double(random.next(-6...6))
        return BoardPlacement(x: best.x, y: best.y, angle: angle, scale: 1, z: 0)
    }

    private func autoPlacement(of item: BoardItem, on shape: BoardShape) -> BoardPlacement {
        var copy = self
        copy.arrange(shape)
        return copy.layouts[shape.rawValue]?[item.id.uuidString] ?? BoardPlacement(x: 0.5, y: 0.5, angle: 0, z: 0)
    }

    /// What a new board starts with, so it never looks empty.
    static func starter(named name: String = "My Board") -> Board {
        var board = Board(name: name)
        var hello = BoardItem(kind: .note)
        hello.text = "tap the board\nto add a note"
        hello.style = PaperTemplate.sticky.rawValue
        var list = BoardItem(kind: .note)
        list.text = "film camera\nflowers\ncall mom"
        list.paper = .pink
        list.hand = .handwritten
        list.checklist = true
        list.style = PaperTemplate.index.rawValue
        var chip = BoardItem(kind: .swatch)
        chip.text = "Distant Shore"
        chip.rgb = [0.62, 0.74, 0.88]
        var card = BoardItem(kind: .card)
        card.text = "“the days are long\nbut the years are short”"
        card.hand = .serif
        var daisy = BoardItem(kind: .decoration)
        daisy.decoration = "asset:daisy"
        var stamp = BoardItem(kind: .decoration)
        stamp.decoration = "asset:butterfly-stamp"
        for item in [hello, list, chip, card, daisy, stamp] { board.items.append(item) }
        for shape in BoardShape.allCases { board.arrange(shape) }
        return board
    }
}

// MARK: - Geometry

/// Where things go on a board of a given size: the frame, the area inside it, and each
/// item's center, size and tilt. The widget, its tap targets and the app's editor all use it.
struct BoardGeometry {
    let size: CGSize
    let border: CGFloat
    let inner: CGRect
    let unit: CGFloat

    init(size: CGSize, frame: BoardFrame) {
        self.size = size
        border = frame == .none ? 0 : max(5, min(size.width, size.height) * (frame == .natural ? 0.04 : 0.045))
        inner = CGRect(origin: .zero, size: size).insetBy(dx: border, dy: border)
        unit = Self.unit(for: size)
    }

    /// Items are drawn at the size they'd be on a large widget, scaled by the board's area.
    static func unit(for size: CGSize) -> CGFloat {
        sqrt(size.width * size.height / (364 * 382))
    }

    func frame(of item: BoardItem, _ placement: BoardPlacement) -> (center: CGPoint, size: CGSize, angle: Double) {
        let base = item.baseSize
        let k = unit * CGFloat(placement.scale)
        return (CGPoint(x: inner.minX + inner.width * placement.x, y: inner.minY + inner.height * placement.y),
                CGSize(width: base.width * k, height: base.height * k), placement.angle)
    }
}

// MARK: - Store

/// Boards live in the App Group next to the media: Boards/<id>/board.json and its photos.
enum BoardStore {
    static var rootURL: URL {
        let base = MediaStore.groupContainerURL
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Boards", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func folder(for id: UUID) -> URL {
        let url = rootURL.appendingPathComponent(id.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func all() -> [Board] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return folders.compactMap { folder -> (Board, Date)? in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("board.json")),
                  let board = try? JSONDecoder().decode(Board.self, from: data) else { return nil }
            let created = (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return (board, created)
        }
        .sorted { $0.1 < $1.1 }
        .map(\.0)
    }

    static func load(_ id: UUID) -> Board? {
        guard let data = try? Data(contentsOf: folder(for: id).appendingPathComponent("board.json")) else { return nil }
        return try? JSONDecoder().decode(Board.self, from: data)
    }

    static func save(_ board: Board, reload: Bool = true) {
        guard let data = try? JSONEncoder().encode(board) else { return }
        try? data.write(to: folder(for: board.id).appendingPathComponent("board.json"), options: .atomic)
        removeUnusedPhotos(of: board)
        if reload { WidgetCenter.shared.reloadTimelines(ofKind: "GlassMotionWidget") }
    }

    static func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: rootURL.appendingPathComponent(id.uuidString, isDirectory: true))
        WidgetCenter.shared.reloadTimelines(ofKind: "GlassMotionWidget")
    }

    /// Saves a photo for a board, no bigger than the widget will ever need, and returns its name.
    static func addPhoto(_ image: UIImage, to board: UUID) -> String? {
        let name = UUID().uuidString + ".jpg"
        let resized = image.resizedToFit(1200)
        guard let data = resized.jpegData(compressionQuality: 0.85) else { return nil }
        do {
            try data.write(to: folder(for: board).appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    /// A transparent picture to use as a decoration (a sticker cut out in Photos, say).
    static func addCutout(_ image: UIImage, to board: UUID) -> String? {
        let name = UUID().uuidString + ".png"
        guard let data = image.resizedToFit(700).pngData() else { return nil }
        do {
            try data.write(to: folder(for: board).appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    /// Any other file for a board (a drawing's strokes, say); returns its name.
    static func addFile(_ data: Data, extension ext: String, to board: UUID) -> String? {
        let name = UUID().uuidString + "." + ext
        do {
            try data.write(to: folder(for: board).appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    static func fileData(_ name: String, board: UUID) -> Data? {
        try? Data(contentsOf: folder(for: board).appendingPathComponent(name))
    }

    /// A board photo, decoded only as large as it will be drawn, to keep the widget within
    /// its memory allowance.
    static func photo(_ name: String, board: UUID, maxPixels: CGFloat) -> UIImage? {
        let url = folder(for: board).appendingPathComponent(name)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, Int(maxPixels)),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    private static func removeUnusedPhotos(of board: Board) {
        let used = Set(board.items.flatMap(\.photos))
        let folder = folder(for: board.id)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where file != "board.json" && !used.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }
}

// MARK: - Helpers

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

extension Double {
    func clamped(_ low: Double, _ high: Double) -> Double { Swift.min(high, Swift.max(low, self)) }
}

extension UIImage {
    /// This image no larger than `longSide` pixels on its long side.
    func resizedToFit(_ longSide: CGFloat) -> UIImage {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let k = longSide / max(pixels.width, pixels.height)
        guard k < 1 else { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let target = CGSize(width: (pixels.width * k).rounded(), height: (pixels.height * k).rounded())
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
