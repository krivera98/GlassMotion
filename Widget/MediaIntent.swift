import AppIntents
import WidgetKit

/// A saved GIF/video/photo, as it appears in the widget's Edit Widget menu.
struct MediaEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Media"
    static let defaultQuery = MediaQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(_ item: MediaItem) {
        id = item.id
        name = item.name
    }
}

struct MediaQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [MediaEntity] {
        identifiers.compactMap { MediaStore.item(id: $0) }.map(MediaEntity.init)
    }

    func suggestedEntities() async throws -> [MediaEntity] {
        MediaStore.allItems().map(MediaEntity.init)
    }

    func defaultResult() async -> MediaEntity? {
        MediaStore.allItems().first.map(MediaEntity.init)
    }
}

enum MediaSizing: String, AppEnum {
    case fill
    case fit

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Sizing"
    static let caseDisplayRepresentations: [MediaSizing: DisplayRepresentation] = [
        .fill: "Fill the widget",
        .fit: "Show the whole picture",
    ]
}

struct SelectMediaIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Media"
    static let description = IntentDescription("Pick the GIF, video or photo this widget shows.")

    @Parameter(title: "Media")
    var media: MediaEntity?

    @Parameter(title: "Sizing", default: .fill)
    var sizing: MediaSizing

    @Parameter(title: "Animate", default: true)
    var animate: Bool
}
