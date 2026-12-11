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

/// Sky widget style: what the app's map widget designer saved, or a choice for this widget.
enum SkyLookChoice: String, AppEnum {
    case app, color, glass

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Style"
    static let caseDisplayRepresentations: [SkyLookChoice: DisplayRepresentation] = [
        .app: "As set in the app",
        .color: "Color",
        .glass: "Glass",
    ]
}

enum SkyLabelChoice: String, AppEnum {
    case app, on, off

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Labels"
    static let caseDisplayRepresentations: [SkyLabelChoice: DisplayRepresentation] = [
        .app: "As set in the app",
        .on: "On",
        .off: "Off",
    ]
}

/// Options for the Sky Above You widget. By default it follows the settings saved in the
/// app (Sky tab > Map Widget).
struct SkyWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Sky Map Options"
    static let description = IntentDescription("Choose how the sky map looks, or keep what you set in the app.")

    @Parameter(title: "Style", default: .app)
    var look: SkyLookChoice

    @Parameter(title: "Labels", default: .app)
    var labels: SkyLabelChoice

    /// The settings to draw with: the app's, with this widget's choices on top.
    var resolved: SkyWidgetSettings {
        var settings = SkyWidgetSettings.load()
        switch look {
        case .color: settings.glass = false
        case .glass: settings.glass = true
        case .app: break
        }
        switch labels {
        case .on: settings.showLabels = true
        case .off: settings.showLabels = false
        case .app: break
        }
        return settings
    }
}

/// The frame around the picture (see PhotoFrames.swift).
enum MediaFrameChoice: String, AppEnum {
    case plain, tapedPolaroid, pinnedPolaroid, photoStack, filmStrip, camera

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Frame"
    static let caseDisplayRepresentations: [MediaFrameChoice: DisplayRepresentation] = [
        .plain: "None",
        .tapedPolaroid: "Taped Polaroid",
        .pinnedPolaroid: "Pinned Polaroid",
        .photoStack: "Photo Stack",
        .filmStrip: "Film Strip",
        .camera: "Camera",
    ]

    var style: PhotoFrameStyle { PhotoFrameStyle(rawValue: rawValue) ?? .plain }
}

/// What's behind a framed picture. On a Clear or Tinted Home Screen iOS takes it away, so
/// the frame sits right on the glass.
enum FrameBackdropChoice: String, AppEnum {
    case dark, light, cork

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Background"
    static let caseDisplayRepresentations: [FrameBackdropChoice: DisplayRepresentation] = [
        .dark: "Dark",
        .light: "Light",
        .cork: "Cork Board",
    ]

    var backdrop: FrameBackdrop { FrameBackdrop(rawValue: rawValue) ?? .dark }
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

    @Parameter(title: "Frame", default: .plain)
    var frame: MediaFrameChoice

    @Parameter(title: "Background", default: .dark)
    var backdrop: FrameBackdropChoice
}
