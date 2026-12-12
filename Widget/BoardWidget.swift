import AppIntents
import SwiftUI
import WidgetKit

/// A tap target over one item on the board, in widget coordinates.
struct BoardHotspot: Identifiable {
    let id: UUID
    let center: CGPoint
    let size: CGSize
    let angle: Double
    /// Checklist lines, in the item's own coordinates.
    let rows: [CGRect]
}

struct BoardEntry: TimelineEntry {
    let date: Date
    let boardID: UUID?
    let shape: BoardShape
    /// The whole board, and any menu open on it, drawn as one picture, so it keeps its
    /// colors on a Clear or Tinted Home Screen.
    let image: UIImage?
    let hotspots: [BoardHotspot]
    /// The frame's width, for the tap target around the edge; 0 with no frame.
    let border: CGFloat
    /// The area inside the frame, where a tap on an empty spot opens the menu.
    var inner: CGRect = .zero
    /// The buttons of the menu, toolbar or picker that's open, if one is.
    var controls: [BoardControl] = []
    var menuOpen = false
    /// When an open menu lapses.
    var expires: Date?
    var look: WidgetLook = .color
}

enum BoardTimeline {
    static func placeholder(size: CGSize) -> BoardEntry {
        BoardEntry(date: .now, boardID: nil, shape: .matching(size), image: nil, hotspots: [], border: 0)
    }

    static func entry(board choice: BoardEntity?, size: CGSize, look: WidgetLook, bare: Bool,
                      color: ThemeColor, font: ThemeFont) async -> BoardEntry {
        let board = choice.flatMap { BoardStore.load($0.id) } ?? BoardStore.all().first ?? {
            // The first time, the widget starts a board so there's something to tap.
            let starter = Board.starter()
            BoardStore.save(starter, reload: false)
            return starter
        }()
        return await MainActor.run {
            render(board, size: size, look: look, bare: bare, color: color, font: font)
        }
    }

    @MainActor
    private static func render(_ board: Board, size: CGSize, look: WidgetLook, bare: Bool,
                               color: ThemeColor, font: ThemeFont) -> BoardEntry {
        let size = size.width > 0 ? size : CGSize(width: 364, height: 382)
        let shape = BoardShape.matching(size)
        let geometry = BoardGeometry(size: size, frame: board.frame)
        let scale: CGFloat = size.width > 500 || size.height > 500 ? 2.5 : 3
        var photos: [UUID: [UIImage]] = [:]
        var hotspots: [BoardHotspot] = []
        for (item, placement) in board.stacked(on: shape) {
            let frame = geometry.frame(of: item, placement)
            let pixels = max(frame.size.width, frame.size.height) * scale
            // Prints show one photo at a time, so only that one is loaded.
            let names = item.kind == .strip || item.photos.isEmpty
                ? item.photos : [item.photos[item.shown % item.photos.count]]
            photos[item.id] = names.compactMap { BoardStore.photo($0, board: board.id, maxPixels: pixels) }
            let rows = item.kind == .note && item.checklist ? item.noteRows(in: frame.size) : []
            hotspots.append(BoardHotspot(id: item.id, center: frame.center, size: frame.size, angle: frame.angle, rows: rows))
        }
        let interaction = BoardInteraction.active(on: board, shape: shape)
        let overlay = interaction.map { BoardOverlayLayout.make(board: board, shape: shape, size: size, interaction: $0) }
        let view = ZStack(alignment: .topLeading) {
            BoardView(board: board, shape: shape, photos: { photos[$0.id] ?? [] },
                      frameTint: color.tint, hand: NoteHand(font), bare: bare)
            if let overlay {
                BoardOverlayView(layout: overlay, size: size)
            }
        }
        .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return BoardEntry(date: .now, boardID: board.id, shape: shape, image: renderer.uiImage, hotspots: hotspots,
                          border: bare ? 0 : geometry.border, inner: geometry.inner,
                          controls: overlay?.controls ?? [], menuOpen: interaction != nil,
                          expires: interaction.map { $0.since.addingTimeInterval(BoardInteraction.lifetime + 1) },
                          look: look)
    }
}

struct BoardWidgetView: View {
    let entry: BoardEntry

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                if let image = entry.image {
                    Image(uiImage: image)
                        .resizable()
                        .widgetAccentedRenderingMode(entry.look.imageRendering)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                    CorkBoard()
                }
                if let board = entry.boardID {
                    if entry.menuOpen {
                        menuTargets(board: board, size: proxy.size)
                    } else {
                        boardTargets(board: board, size: proxy.size)
                    }
                }
            }
        }
        .containerBackground(for: .widget) {
            Color(red: 0.55, green: 0.4, blue: 0.26)
        }
    }

    // MARK: Nothing open

    /// Empty spots open the menu; things on the board get picked; checklist lines tick; the
    /// frame sends the top thing to the back.
    @ViewBuilder
    private func boardTargets(board: UUID, size: CGSize) -> some View {
        if entry.border > 0 {
            target(.cycle, board: board)
                .contentShape(FrameRing(border: entry.border), eoFill: true)
                .frame(width: size.width, height: size.height)
        }
        ForEach(Array(BoardGrid.cells(in: entry.inner).enumerated()), id: \.offset) { _, cell in
            target(.spot(cell.x, cell.y), board: board)
                .frame(width: cell.rect.width, height: cell.rect.height)
                .offset(x: cell.rect.minX, y: cell.rect.minY)
        }
        ForEach(entry.hotspots) { spot in
            ZStack(alignment: .topLeading) {
                target(.item(spot.id), board: board)
                ForEach(0..<spot.rows.count, id: \.self) { line in
                    let row = spot.rows[line]
                    target(.line(spot.id, line), board: board)
                        .frame(width: row.width, height: row.height)
                        .offset(x: row.minX, y: row.minY)
                }
            }
            .frame(width: spot.size.width, height: spot.size.height, alignment: .topLeading)
            .rotationEffect(.degrees(spot.angle))
            .position(spot.center)
        }
    }

    // MARK: A menu open

    /// The open menu's buttons; a tap anywhere else closes it.
    @ViewBuilder
    private func menuTargets(board: UUID, size: CGSize) -> some View {
        target(.cancel, board: board)
            .frame(width: size.width, height: size.height)
        ForEach(entry.controls) { control in
            Group {
                if let link = control.link {
                    // Links don't work in the small size; an intent that opens it does.
                    if entry.shape == .small {
                        Button(intent: OpenURLIntent(link)) {
                            Rectangle().fill(Color.white.opacity(0.001))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Link(destination: link) {
                            Rectangle().fill(Color.white.opacity(0.001))
                        }
                    }
                } else if let action = control.action {
                    target(action, board: board)
                }
            }
            .frame(width: control.rect.width, height: control.rect.height)
            .offset(x: control.rect.minX, y: control.rect.minY)
        }
    }

    private func target(_ action: BoardAction, board: UUID) -> some View {
        Button(intent: BoardActionIntent(board: board, shape: entry.shape, action: action)) {
            Rectangle().fill(Color.white.opacity(0.001))
        }
        .buttonStyle(.plain)
    }
}

/// The frame around the board, as a ring, for its tap target.
struct FrameRing: Shape {
    let border: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRect(rect.insetBy(dx: border, dy: border))
        return path
    }
}
