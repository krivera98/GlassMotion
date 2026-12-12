import AppIntents
import WidgetKit

/// Any tap on the bulletin board widget: a spot on the board, something pinned to it, or a
/// button in the menu the widget is showing. What it does is in BoardStore.perform.
struct BoardActionIntent: AppIntent {
    static let title: LocalizedStringResource = "Bulletin Board Tap"
    static let isDiscoverable = false

    @Parameter(title: "Board") var board: String
    @Parameter(title: "Shape") var shape: String
    @Parameter(title: "Action") var action: String

    init() {}

    init(board: UUID, shape: BoardShape, action: BoardAction) {
        self.board = board.uuidString
        self.shape = shape.rawValue
        self.action = action.code
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: board), let action = BoardAction(code: action) {
            BoardStore.perform(action, board: id, shape: BoardShape(rawValue: shape) ?? .large)
        }
        return .result()
    }
}
