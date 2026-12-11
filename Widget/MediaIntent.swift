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

/// Color keeps the picture's colors on a Clear or Tinted (Liquid Glass) Home Screen; Glass
/// lets iOS tint it like the rest of the Home Screen. Both look the same on the Default
/// Home Screen, where widgets can't be see-through.
enum WidgetLook: String, AppEnum {
    case color
    case glass

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Style"
    static let caseDisplayRepresentations: [WidgetLook: DisplayRepresentation] = [
        .color: "Color",
        .glass: "Glass",
    ]

    /// How images draw on a Clear or Tinted Home Screen.
    var imageRendering: WidgetAccentedRenderingMode {
        self == .glass ? .accentedDesaturated : .fullColor
    }
}

/// Options for the Sky Above You widget.
struct SkyWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Sky Map Options"
    static let description = IntentDescription("Choose how the sky map looks.")

    @Parameter(title: "Style", default: .color)
    var look: WidgetLook

    @Parameter(title: "Labels", default: true)
    var showLabels: Bool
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

    @Parameter(title: "Style", default: .color)
    var look: WidgetLook
}
