import SwiftUI
import WidgetKit

// MARK: - State

/// What the board widget is in the middle of. Widgets can't show real pop-ups, so the board
/// keeps this, and the widget draws the menu for it on its next redraw. It lapses after a
/// couple of minutes so a forgotten menu doesn't stay open.
struct BoardInteraction: Codable, Equatable {
    enum Mode: String, Codable {
        /// A spot on the board was tapped: Note, Drawing, Decoration.
        case menu
        /// Choosing a decoration to put at that spot.
        case decorations
        /// Something on the board was tapped: move, spin, edit…
        case selected
        /// Tap where the picked thing should go.
        case moving
        /// Asking before taking something off the board.
        case confirmRemove
    }

    var mode: Mode
    var shape: BoardShape
    var item: UUID?
    /// The spot tapped, as a fraction of the area inside the frame.
    var x = 0.5
    var y = 0.5
    var since = Date()

    static let lifetime: TimeInterval = 150

    var isFresh: Bool { Date().timeIntervalSince(since) < Self.lifetime }

    /// The interaction to draw on a widget of this shape, if there is one.
    static func active(on board: Board, shape: BoardShape) -> BoardInteraction? {
        guard let interaction = board.interaction, interaction.isFresh, interaction.shape == shape else { return nil }
        if let item = interaction.item, board.item(item) == nil { return nil }
        return interaction
    }
}

/// Everything a tap on the board widget can do, written as a short code so it fits in an
/// App Intent parameter.
enum BoardAction: Equatable {
    case spot(Double, Double)
    case item(UUID)
    case line(UUID, Int)
    case cycle
    case decorations
    case decoration(String)
    case cancel
    case back
    case move
    case moveTo(Double, Double)
    case spin(Double)
    case front
    case next
    case remove
    case confirmRemove

    var code: String {
        switch self {
        case .spot(let x, let y): "spot:\(x):\(y)"
        case .item(let id): "item:\(id.uuidString)"
        case .line(let id, let line): "line:\(id.uuidString):\(line)"
        case .cycle: "cycle"
        case .decorations: "decorations"
        case .decoration(let name): "decoration:\(name)"
        case .cancel: "cancel"
        case .back: "back"
        case .move: "move"
        case .moveTo(let x, let y): "to:\(x):\(y)"
        case .spin(let degrees): "spin:\(degrees)"
        case .front: "front"
        case .next: "next"
        case .remove: "remove"
        case .confirmRemove: "removeYes"
        }
    }

    init?(code: String) {
        let parts = code.split(separator: ":", maxSplits: 2).map(String.init)
        func number(_ index: Int) -> Double? { parts[safe: index].flatMap(Double.init) }
        switch parts.first {
        case "spot": guard let x = number(1), let y = number(2) else { return nil }; self = .spot(x, y)
        case "item": guard let id = parts[safe: 1].flatMap(UUID.init) else { return nil }; self = .item(id)
        case "line":
            guard let id = parts[safe: 1].flatMap(UUID.init), let line = parts[safe: 2].flatMap(Int.init) else { return nil }
            self = .line(id, line)
        case "cycle": self = .cycle
        case "decorations": self = .decorations
        case "decoration":
            // Names can hold a colon ("asset:ribbon"), so take everything after the first.
            guard let name = code.split(separator: ":", maxSplits: 1).last, code.contains(":") else { return nil }
            self = .decoration(String(name))
        case "cancel": self = .cancel
        case "back": self = .back
        case "move": self = .move
        case "to": guard let x = number(1), let y = number(2) else { return nil }; self = .moveTo(x, y)
        case "spin": guard let degrees = number(1) else { return nil }; self = .spin(degrees)
        case "front": self = .front
        case "next": self = .next
        case "remove": self = .remove
        case "removeYes": self = .confirmRemove
        default: return nil
        }
    }
}

/// Links from the widget into the app, for what needs a keyboard or a pencil.
enum BoardLink {
    static func newItem(_ kind: BoardItem.Kind, board: UUID, shape: BoardShape, x: Double, y: Double) -> URL {
        url(["id": board.uuidString, "shape": shape.rawValue, "do": kind.rawValue,
             "x": String(format: "%.3f", x), "y": String(format: "%.3f", y)])
    }

    static func edit(_ item: UUID, board: UUID, shape: BoardShape) -> URL {
        url(["id": board.uuidString, "shape": shape.rawValue, "do": "edit", "item": item.uuidString])
    }

    private static func url(_ query: [String: String]) -> URL {
        var components = URLComponents()
        components.scheme = "glassmotion"
        components.host = "board"
        components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.url ?? URL(string: "glassmotion://board")!
    }

    /// What a link asks for.
    struct Request: Hashable {
        let board: UUID
        let shape: BoardShape
        /// A kind of item to add, or nil to edit `item`.
        let add: BoardItem.Kind?
        let item: UUID?
        let x: Double
        let y: Double
    }

    static func request(from url: URL) -> Request? {
        guard url.scheme == "glassmotion", url.host == "board",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard let board = value("id").flatMap(UUID.init) else { return nil }
        let action = value("do") ?? "edit"
        return Request(board: board, shape: value("shape").flatMap(BoardShape.init) ?? .large,
                       add: action == "edit" ? nil : BoardItem.Kind(rawValue: action),
                       item: value("item").flatMap(UUID.init),
                       x: value("x").flatMap(Double.init) ?? 0.5, y: value("y").flatMap(Double.init) ?? 0.5)
    }
}

// MARK: - Doing it

extension BoardStore {
    static func perform(_ action: BoardAction, board id: UUID, shape: BoardShape) {
        guard var board = load(id) else { return }
        var interaction = BoardInteraction.active(on: board, shape: shape)
        let picked = interaction?.item

        switch action {
        case .spot(let x, let y):
            interaction = BoardInteraction(mode: .menu, shape: shape, x: x, y: y)
        case .item(let item):
            interaction = BoardInteraction(mode: .selected, shape: shape, item: item)
        case .line(let item, let line):
            if let index = board.items.firstIndex(where: { $0.id == item }) {
                if let at = board.items[index].done.firstIndex(of: line) {
                    board.items[index].done.remove(at: at)
                } else {
                    board.items[index].done.append(line)
                }
            }
        case .cycle:
            if let top = board.stacked(on: shape).last?.item { board.sendToBack(top.id, on: shape) }
            interaction = nil
        case .decorations:
            interaction?.mode = .decorations
        case .decoration(let name):
            var item = BoardItem(kind: .decoration)
            item.decoration = name
            board.add(item)
            var placement = board.placement(of: item, on: shape)
            placement.x = interaction?.x ?? 0.5
            placement.y = interaction?.y ?? 0.5
            placement.angle = 0
            board.setPlacement(placement, of: item.id, on: shape)
            // Picked straight away, so it can be spun or moved.
            interaction = BoardInteraction(mode: .selected, shape: shape, item: item.id)
        case .cancel:
            interaction = nil
        case .back:
            interaction?.mode = .menu
        case .move:
            interaction?.mode = .moving
        case .moveTo(let x, let y):
            if let picked, let item = board.item(picked) {
                var placement = board.placement(of: item, on: shape)
                placement.x = x
                placement.y = y
                board.setPlacement(placement, of: picked, on: shape)
                board.bringToFront(picked, on: shape)
            }
            interaction?.mode = .selected
        case .spin(let degrees):
            if let picked, let item = board.item(picked) {
                var placement = board.placement(of: item, on: shape)
                placement.angle = (placement.angle + degrees).truncatingRemainder(dividingBy: 360)
                board.setPlacement(placement, of: picked, on: shape)
            }
        case .front:
            if let picked { board.bringToFront(picked, on: shape) }
        case .next:
            if let picked, let index = board.items.firstIndex(where: { $0.id == picked }), !board.items[index].photos.isEmpty {
                board.items[index].shown = (board.items[index].shown + 1) % board.items[index].photos.count
            }
        case .remove:
            interaction?.mode = .confirmRemove
        case .confirmRemove:
            if let picked { board.remove(picked) }
            interaction = nil
        }
        interaction?.since = Date()
        board.interaction = interaction
        save(board, reload: false)
    }
}

// MARK: - Layout

/// The invisible grid over the board in the widget: tapping any empty spot opens the menu
/// there, and while moving something each cell is a place it can go.
enum BoardGrid {
    static func cells(in inner: CGRect) -> [(rect: CGRect, x: Double, y: Double)] {
        let columns = max(4, Int(inner.width / 36))
        let rows = max(3, Int(inner.height / 36))
        let w = inner.width / CGFloat(columns), h = inner.height / CGFloat(rows)
        return (0..<rows).flatMap { row in
            (0..<columns).map { column in
                let rect = CGRect(x: inner.minX + CGFloat(column) * w, y: inner.minY + CGFloat(row) * h, width: w, height: h)
                return (rect, Double((CGFloat(column) + 0.5) / CGFloat(columns)), Double((CGFloat(row) + 0.5) / CGFloat(rows)))
            }
        }
    }
}

struct BoardControl: Identifiable {
    enum Kind {
        case button(symbol: String, title: String, destructive: Bool)
        case decoration(String)
        /// A place to move something to.
        case target
    }

    let id: Int
    let rect: CGRect
    let kind: Kind
    var action: BoardAction?
    /// Opens the app instead (for typing and drawing).
    var link: URL?
}

/// The menu, toolbar or picker the widget shows for an interaction: where each panel and
/// button goes. The same layout is drawn into the widget's picture and laid over it as
/// tap targets.
struct BoardOverlayLayout {
    var panels: [(rect: CGRect, title: String?)] = []
    var controls: [BoardControl] = []
    /// The picked item's outline.
    var highlight: (center: CGPoint, size: CGSize, angle: Double)?
    /// Where the menu was opened.
    var marker: CGPoint?
    var banner: String?
    var bannerRect: CGRect?

    static let button: CGFloat = 40
    static let gap: CGFloat = 3
    static let pad: CGFloat = 7

    static func make(board: Board, shape: BoardShape, size: CGSize, interaction: BoardInteraction) -> BoardOverlayLayout {
        var layout = BoardOverlayLayout()
        let geometry = BoardGeometry(size: size, frame: board.frame)
        let inner = geometry.inner
        let spot = CGPoint(x: inner.minX + inner.width * interaction.x, y: inner.minY + inner.height * interaction.y)
        let item = interaction.item.flatMap { board.item($0) }
        let itemFrame = item.map { geometry.frame(of: $0, board.placement(of: $0, on: shape)) }

        switch interaction.mode {
        case .menu:
            layout.marker = spot
            let buttons: [(String, String, BoardAction?, URL?)] = [
                ("note.text", "Note", nil, BoardLink.newItem(.note, board: board.id, shape: shape, x: interaction.x, y: interaction.y)),
                ("scribble.variable", "Drawing", nil, BoardLink.newItem(.drawing, board: board.id, shape: shape, x: interaction.x, y: interaction.y)),
                ("sparkles", "Decor", .decorations, nil),
                ("xmark", "Close", .cancel, nil),
            ]
            layout.addRow(buttons, near: spot, avoiding: nil, in: size)

        case .decorations:
            layout.marker = spot
            let entries = BoardDecorations.all
            let perRow = max(3, min(entries.count, Int((size.width - 24 - pad * 2) / (button + gap))))
            let rowsFit = max(1, Int((size.height - 24 - pad * 3 - 16 - button) / (button + gap)))
            let shown = Array(entries.prefix(perRow * rowsFit))
            let rows = Int(ceil(Double(shown.count) / Double(perRow)))
            let width = CGFloat(perRow) * button + CGFloat(perRow - 1) * gap + pad * 2
            let height = 16 + CGFloat(rows) * (button + gap) + button + pad * 2
            let panel = CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
            layout.panels.append((panel, "Add a decoration"))
            for (index, entry) in shown.enumerated() {
                let rect = CGRect(x: panel.minX + pad + CGFloat(index % perRow) * (button + gap),
                                  y: panel.minY + pad + 16 + CGFloat(index / perRow) * (button + gap),
                                  width: button, height: button)
                layout.controls.append(BoardControl(id: layout.controls.count, rect: rect, kind: .decoration(entry.id),
                                                    action: .decoration(entry.id)))
            }
            let back = CGRect(x: panel.minX + pad, y: panel.maxY - pad - button, width: panel.width - pad * 2, height: button)
            layout.controls.append(BoardControl(id: layout.controls.count, rect: back,
                                                kind: .button(symbol: "chevron.left", title: "Back", destructive: false),
                                                action: .back))

        case .selected:
            guard let item, let itemFrame else { break }
            layout.highlight = itemFrame
            var buttons: [(String, String, BoardAction?, URL?)] = []
            if item.kind == .note || item.kind == .drawing || item.kind == .card || item.kind == .swatch || item.kind == .ticket {
                buttons.append(("pencil", "Edit", nil, BoardLink.edit(item.id, board: board.id, shape: shape)))
            }
            buttons.append(("arrow.up.and.down.and.arrow.left.and.right", "Move", .move, nil))
            buttons.append(("arrow.counterclockwise", "Spin", .spin(-15), nil))
            buttons.append(("arrow.clockwise", "Spin", .spin(15), nil))
            buttons.append(("square.3.layers.3d.top.filled", "Front", .front, nil))
            if item.photos.count > 1 && item.kind != .strip {
                buttons.append(("photo.stack", "Next", .next, nil))
            }
            buttons.append(("trash", "Remove", .remove, nil))
            buttons.append(("checkmark", "Done", .cancel, nil))
            layout.addBar(buttons, avoiding: itemFrame.center, in: size)

        case .moving:
            guard let itemFrame else { break }
            layout.highlight = itemFrame
            layout.banner = "Tap where it should go"
            let banner = CGRect(x: 8, y: 8, width: size.width - 16, height: 30)
            layout.bannerRect = banner
            layout.controls.append(BoardControl(id: 0, rect: CGRect(x: banner.maxX - 64, y: banner.minY, width: 64, height: banner.height),
                                                kind: .button(symbol: "xmark", title: "Cancel", destructive: false),
                                                action: .cancel))
            for cell in BoardGrid.cells(in: inner) where !cell.rect.intersects(banner) {
                layout.controls.append(BoardControl(id: layout.controls.count, rect: cell.rect, kind: .target,
                                                    action: .moveTo(cell.x, cell.y)))
            }

        case .confirmRemove:
            if let itemFrame { layout.highlight = itemFrame }
            let buttons: [(String, String, BoardAction?, URL?)] = [
                ("trash", "Remove", .confirmRemove, nil),
                ("arrow.uturn.backward", "Keep", .item(interaction.item ?? UUID()), nil),
            ]
            let width = 2 * button * 1.5 + gap + pad * 2
            let panel = CGRect(x: (size.width - width) / 2, y: (size.height - (button + 16 + pad * 2)) / 2,
                               width: width, height: button + 16 + pad * 2)
            layout.panels.append((panel, "Take it off the board?"))
            for (index, entry) in buttons.enumerated() {
                let rect = CGRect(x: panel.minX + pad + CGFloat(index) * (button * 1.5 + gap), y: panel.minY + pad + 16,
                                  width: button * 1.5, height: button)
                layout.controls.append(BoardControl(id: index, rect: rect,
                                                    kind: .button(symbol: entry.0, title: entry.1, destructive: index == 0),
                                                    action: entry.2))
            }
        }
        return layout
    }

    /// A small panel of buttons beside a spot, above it if there's room.
    private mutating func addRow(_ buttons: [(String, String, BoardAction?, URL?)], near spot: CGPoint, avoiding: CGPoint?, in size: CGSize) {
        let b = Self.button, gap = Self.gap, pad = Self.pad
        let perRow = max(2, min(buttons.count, Int((size.width - 12 - pad * 2 + gap) / (b + gap))))
        let rows = Int(ceil(Double(buttons.count) / Double(perRow)))
        let width = CGFloat(perRow) * b + CGFloat(perRow - 1) * gap + pad * 2
        let height = CGFloat(rows) * b + CGFloat(rows - 1) * gap + pad * 2
        var y = spot.y - height - 12
        if y < 6 { y = min(size.height - height - 6, spot.y + 12) }
        let x = min(max(6, spot.x - width / 2), size.width - width - 6)
        let panel = CGRect(x: x, y: y, width: width, height: height)
        panels.append((panel, nil))
        place(buttons, in: panel, perRow: perRow)
    }

    /// A toolbar along the top or bottom edge, away from the picked item.
    private mutating func addBar(_ buttons: [(String, String, BoardAction?, URL?)], avoiding center: CGPoint, in size: CGSize) {
        let b = Self.button, gap = Self.gap, pad = Self.pad
        let perRow = max(2, min(buttons.count, Int((size.width - 12 - pad * 2 + gap) / (b + gap))))
        let rows = Int(ceil(Double(buttons.count) / Double(perRow)))
        let width = CGFloat(perRow) * b + CGFloat(perRow - 1) * gap + pad * 2
        let height = CGFloat(rows) * b + CGFloat(rows - 1) * gap + pad * 2
        let top = center.y > size.height * 0.55
        let panel = CGRect(x: (size.width - width) / 2, y: top ? 8 : size.height - height - 8, width: width, height: height)
        panels.append((panel, nil))
        place(buttons, in: panel, perRow: perRow)
    }

    private mutating func place(_ buttons: [(String, String, BoardAction?, URL?)], in panel: CGRect, perRow: Int) {
        let b = Self.button, gap = Self.gap, pad = Self.pad
        for (index, entry) in buttons.enumerated() {
            let row = index / perRow, column = index % perRow
            let inRow = min(perRow, buttons.count - row * perRow)
            // Centre a short last row.
            let rowWidth = CGFloat(inRow) * b + CGFloat(inRow - 1) * gap
            let x = panel.minX + (panel.width - rowWidth) / 2 + CGFloat(column) * (b + gap)
            let rect = CGRect(x: x, y: panel.minY + pad + CGFloat(row) * (b + gap), width: b, height: b)
            controls.append(BoardControl(id: controls.count, rect: rect,
                                         kind: .button(symbol: entry.0, title: entry.1, destructive: entry.1 == "Remove"),
                                         action: entry.2, link: entry.3))
        }
    }
}

// MARK: - Drawing it

/// The menu, toolbar or picker, drawn over the board.
struct BoardOverlayView: View {
    let layout: BoardOverlayLayout
    let size: CGSize

    private let paper = Color(red: 0.99, green: 0.985, blue: 0.97)
    private let ink = Color(red: 0.16, green: 0.15, blue: 0.2)

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let highlight = layout.highlight {
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 2.2, dash: [5, 3.5]))
                    .shadow(color: .black.opacity(0.6), radius: 1.5)
                    .frame(width: highlight.size.width + 10, height: highlight.size.height + 10)
                    .rotationEffect(.degrees(highlight.angle))
                    .position(highlight.center)
            }
            if let marker = layout.marker {
                Circle()
                    .fill(Color.white)
                    .overlay(Image(systemName: "plus").font(.system(size: 9, weight: .heavy)).foregroundStyle(ink))
                    .frame(width: 16, height: 16)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                    .position(marker)
            }
            ForEach(layout.controls.filter { if case .target = $0.kind { return true } else { return false } }) { control in
                Circle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 6, height: 6)
                    .shadow(color: .black.opacity(0.6), radius: 1.2)
                    .position(x: control.rect.midX, y: control.rect.midY)
            }
            if let bannerRect = layout.bannerRect, let banner = layout.banner {
                RoundedRectangle(cornerRadius: bannerRect.height / 2)
                    .fill(paper)
                    .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
                    .frame(width: bannerRect.width, height: bannerRect.height)
                    .offset(x: bannerRect.minX, y: bannerRect.minY)
                Text(banner)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                    .frame(width: bannerRect.width - 70, height: bannerRect.height, alignment: .leading)
                    .offset(x: bannerRect.minX + 12, y: bannerRect.minY)
            }
            ForEach(0..<layout.panels.count, id: \.self) { index in
                let panel = layout.panels[index]
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(paper)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.4), radius: 7, y: 3)
                    .frame(width: panel.rect.width, height: panel.rect.height)
                    .offset(x: panel.rect.minX, y: panel.rect.minY)
                if let title = panel.title {
                    Text(title)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(ink.opacity(0.75))
                        .frame(width: panel.rect.width, height: 16)
                        .offset(x: panel.rect.minX, y: panel.rect.minY + BoardOverlayLayout.pad - 1)
                }
            }
            ForEach(layout.controls) { control in
                controlView(control)
                    .frame(width: control.rect.width, height: control.rect.height)
                    .offset(x: control.rect.minX, y: control.rect.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    @ViewBuilder
    private func controlView(_ control: BoardControl) -> some View {
        switch control.kind {
        case .button(let symbol, let title, let destructive):
            let tint = destructive ? Color(red: 0.85, green: 0.2, blue: 0.22) : ink
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(height: 18)
                Text(title)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.05)))
        case .decoration(let id):
            BoardDecorations.view(id, size: fitted(BoardDecorations.size(of: id), in: control.rect.size.width * 0.78),
                                  cutout: nil, rendering: .fullColor)
                .frame(width: control.rect.width, height: control.rect.height)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.05)))
        case .target:
            EmptyView()
        }
    }

    private func fitted(_ size: CGSize, in side: CGFloat) -> CGSize {
        let k = side / max(size.width, size.height, 1)
        return CGSize(width: size.width * k, height: size.height * k)
    }
}
