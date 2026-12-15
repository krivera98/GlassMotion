import AppIntents
import WidgetKit

/// A tap on the companion widget: pet it, feed it, hear the next thing, or call it to
/// this room.
struct CompanionActionIntent: AppIntent {
    static let title: LocalizedStringResource = "Companion Tap"
    static let isDiscoverable = false

    @Parameter(title: "Action") var action: String
    @Parameter(title: "Room") var room: String

    init() {}

    init(_ action: CompanionAction, room: CompanionRoom) {
        self.action = action.rawValue
        self.room = room.rawValue
    }

    func perform() async throws -> some IntentResult {
        CompanionAction(rawValue: action)?.perform(room: CompanionRoom(rawValue: room))
        return .result()
    }
}

/// Ticks a reminder or to-do off from the widget.
struct CompanionCompleteIntent: AppIntent {
    static let title: LocalizedStringResource = "Tick Off Reminder"
    static let isDiscoverable = false

    @Parameter(title: "Reminder") var reminder: String

    init() {}

    init(reminder: String) {
        self.reminder = reminder
    }

    func perform() async throws -> some IntentResult {
        CompanionAgenda.complete(reminder)
        CompanionStore.update { state in
            state.reaction = .celebrate
            state.reactionText = "Nice, one done!"
            state.reactionUntil = Date().addingTimeInterval(CompanionStore.reactionLength)
            state.lastInteraction = Date()
        }
        return .result()
    }
}

/// Opening the app's Companion tab, to ask it to add something.
enum CompanionLink {
    static let ask = URL(string: "glassmotion://companion?do=ask")!
    static let open = URL(string: "glassmotion://companion")!

    static func isCompanion(_ url: URL) -> Bool { url.scheme == "glassmotion" && url.host == "companion" }
    static func wantsAsk(_ url: URL) -> Bool { url.query?.contains("do=ask") == true }
}
