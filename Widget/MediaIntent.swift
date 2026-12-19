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

/// A bulletin board made in the app.
struct BoardEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Board"
    static let defaultQuery = BoardQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(_ board: Board) {
        id = board.id
        name = board.name
    }
}

struct BoardQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [BoardEntity] {
        identifiers.compactMap { BoardStore.load($0) }.map(BoardEntity.init)
    }

    func suggestedEntities() async throws -> [BoardEntity] {
        BoardStore.all().map(BoardEntity.init)
    }

    func defaultResult() async -> BoardEntity? {
        BoardStore.all().first.map(BoardEntity.init)
    }
}

/// Whether the board's cork and frame show, or only what's pinned to it, floating on the glass.
enum BoardBackdropChoice: String, AppEnum {
    case board, none

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Background"
    static let caseDisplayRepresentations: [BoardBackdropChoice: DisplayRepresentation] = [
        .board: "Cork and Frame",
        .none: "Just the Pinned Things",
    ]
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

/// The sky map settings to draw with: the app's (Sky tab > Map Widget), with this widget's
/// choices on top.
func resolvedSkySettings(look: SkyLookChoice, labels: SkyLabelChoice) -> SkyWidgetSettings {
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

extension CompanionRoom: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Room"
    static let caseDisplayRepresentations: [CompanionRoom: DisplayRepresentation] = [
        .livingRoom: "Living Room",
        .bedroom: "Bedroom",
        .kitchen: "Kitchen",
        .office: "Office",
        .garden: "Garden",
        .hallway: "Hallway",
        .tv: "TV (Dayboard)",
    ]
}

/// What the widget shows.
enum WidgetContent: String, AppEnum {
    case media, sky, pass, board, lights, dimmer, companion

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Show"
    static let caseDisplayRepresentations: [WidgetContent: DisplayRepresentation] = [
        .media: "Photo, GIF or Video",
        .board: "Bulletin Board",
        .lights: "Light Switches",
        .dimmer: "Light Dimmer",
        .companion: "Companion",
        .sky: "Sky Map",
        .pass: "Pass",
    ]
}

enum ColorChoice: String, AppEnum {
    case original, white, black, pink, mint, blue, yellow, lavender

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Colors"
    static let caseDisplayRepresentations: [ColorChoice: DisplayRepresentation] = [
        .original: "Original",
        .white: "White",
        .black: "Black",
        .pink: "Pink",
        .mint: "Mint",
        .blue: "Blue",
        .yellow: "Yellow",
        .lavender: "Lavender",
    ]

    var theme: ThemeColor { ThemeColor(rawValue: rawValue) ?? .original }
}

enum FontChoice: String, AppEnum {
    case original, rounded, serif, typewriter, handwritten, wide

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Font"
    static let caseDisplayRepresentations: [FontChoice: DisplayRepresentation] = [
        .original: "Original",
        .rounded: "Rounded",
        .serif: "Serif",
        .typewriter: "Typewriter",
        .handwritten: "Handwritten",
        .wide: "Wide",
    ]

    var theme: ThemeFont { ThemeFont(rawValue: rawValue) ?? .original }
}

/// The one GlassMotion widget: add it in any size, then Edit Widget chooses what it shows
/// (a photo, GIF or video, the sky map, or a pass) and how it looks. Named SelectMediaIntent
/// because that's what it was, so widgets already on the Home Screen keep their settings.
struct SelectMediaIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "GlassMotion"
    static let description = IntentDescription("Choose what this widget shows and how it looks.")

    @Parameter(title: "Show", default: .media)
    var content: WidgetContent

    @Parameter(title: "Media")
    var media: MediaEntity?

    @Parameter(title: "Frame", default: .plain)
    var frame: MediaFrameChoice

    @Parameter(title: "Second Photo")
    var media2: MediaEntity?

    @Parameter(title: "Third Photo")
    var media3: MediaEntity?

    @Parameter(title: "Sizing", default: .fill)
    var sizing: MediaSizing

    @Parameter(title: "Animate", default: true)
    var animate: Bool

    @Parameter(title: "Pass", default: .movie)
    var pass: PassKindChoice

    @Parameter(title: "Board")
    var board: BoardEntity?

    @Parameter(title: "Board Background", default: .board)
    var boardBackdrop: BoardBackdropChoice

    @Parameter(title: "Room", default: .livingRoom)
    var companionRoom: CompanionRoom

    @Parameter(title: "First Switch", default: 1, inclusiveRange: (1, 12))
    var firstSwitch: Int

    @Parameter(title: "Light")
    var dimmerLight: LightSwitchEntity?

    @Parameter(title: "Map Style", default: .app)
    var skyLook: SkyLookChoice

    @Parameter(title: "Labels", default: .app)
    var labels: SkyLabelChoice

    @Parameter(title: "Style", default: .color)
    var look: WidgetLook

    @Parameter(title: "Background", default: .dark)
    var backdrop: FrameBackdropChoice

    @Parameter(title: "Colors", default: .original)
    var colors: ColorChoice

    @Parameter(title: "Font", default: .original)
    var font: FontChoice

    static var parameterSummary: some ParameterSummary {
        Switch(\.$content) {
            Case(.sky) {
                Summary("Show \(\.$content)") {
                    \.$skyLook
                    \.$labels
                    \.$colors
                    \.$font
                }
            }
            Case(.board) {
                Summary("Show \(\.$content)") {
                    \.$board
                    \.$boardBackdrop
                    \.$look
                    \.$colors
                    \.$font
                }
            }
            Case(.companion) {
                Summary("Show \(\.$content)") {
                    \.$companionRoom
                }
            }
            Case(.lights) {
                Summary("Show \(\.$content)") {
                    \.$firstSwitch
                    \.$look
                    \.$colors
                    \.$font
                }
            }
            Case(.dimmer) {
                Summary("Show \(\.$content)") {
                    \.$dimmerLight
                    \.$look
                    \.$colors
                    \.$font
                }
            }
            Case(.pass) {
                Summary("Show \(\.$content)") {
                    \.$pass
                    \.$look
                    \.$backdrop
                    \.$colors
                    \.$font
                }
            }
            DefaultCase {
                When(\.$frame, .equalTo, .plain) {
                    Summary("Show \(\.$content)") {
                        \.$media
                        \.$frame
                        \.$sizing
                        \.$animate
                        \.$look
                    }
                } otherwise: {
                    Summary("Show \(\.$content)") {
                        \.$media
                        \.$frame
                        \.$media2
                        \.$media3
                        \.$animate
                        \.$look
                        \.$backdrop
                        \.$colors
                        \.$font
                    }
                }
            }
        }
    }
}
