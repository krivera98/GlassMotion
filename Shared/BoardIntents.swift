import AppIntents
import WidgetKit

/// A tap on something pinned to a board in the widget.
struct BoardTapIntent: AppIntent {
    static let title: LocalizedStringResource = "Tap Board Item"
    static let isDiscoverable = false

    @Parameter(title: "Board") var board: String
    @Parameter(title: "Item") var item: String
    @Parameter(title: "Shape") var shape: String
    /// A checklist line, or -1 for the item itself.
    @Parameter(title: "Line") var line: Int

    init() {}

    init(board: UUID, item: UUID, shape: BoardShape, line: Int = -1) {
        self.board = board.uuidString
        self.item = item.uuidString
        self.shape = shape.rawValue
        self.line = line
    }

    func perform() async throws -> some IntentResult {
        guard let boardID = UUID(uuidString: board), let itemID = UUID(uuidString: item) else { return .result() }
        if line >= 0 {
            BoardStore.toggle(board: boardID, item: itemID, line: line)
        } else {
            BoardStore.tap(board: boardID, item: itemID, shape: BoardShape(rawValue: shape) ?? .large)
        }
        return .result()
    }
}

/// A tap on a board's frame: the top thing goes to the bottom of the pile.
struct BoardCycleIntent: AppIntent {
    static let title: LocalizedStringResource = "Leaf Through Board"
    static let isDiscoverable = false

    @Parameter(title: "Board") var board: String
    @Parameter(title: "Shape") var shape: String

    init() {}

    init(board: UUID, shape: BoardShape) {
        self.board = board.uuidString
        self.shape = shape.rawValue
    }

    func perform() async throws -> some IntentResult {
        if let boardID = UUID(uuidString: board) {
            BoardStore.cycle(board: boardID, shape: BoardShape(rawValue: shape) ?? .large)
        }
        return .result()
    }
}
